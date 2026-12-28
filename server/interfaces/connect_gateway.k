// KChat Server Interfaces Layer: Connect & Client API Gateway (:9003, /kchat/ws, /kchat/v1/*, /kchat/files/*).

namespace connect_gateway;

import std;
import os;
import json;
import kboot_ddd;
import kboot_http;
import kboot_orm;
import kboot_realtime;
import server.domain.types;
import server.domain.json_codec;
import server.domain.token;
import server.domain.eth_wallet;
import server.domain.wallet_link;
import server.infrastructure.wallet_repo;
import server.interfaces.wallet_console;
import server.infrastructure.id_gen;
import server.infrastructure.chat_repo;
import server.infrastructure.directory_cache;
import server.infrastructure.ext_repo;
import server.infrastructure.ws_hub;
import server.infrastructure.update_proxy;
import server.infrastructure.activity_proxy;
import server.infrastructure.kfs_store;
import server.application.auth_service;
import server.domain.admin_policy;
import server.application.admission_service;
import server.interfaces.admission_http;
import server.application.messaging_service;
import server.interfaces.http_envelope;
import server.interfaces.nav_gateway;

struct RateBucket {
    key_hash: u64 = 0,
    window_start: i64 = 0,
    count: i32 = 0,
}

var RATE_BUCKETS: RateBucket[64] = [RateBucket { .. }; 64];

fn fnv1a_u64(s: const u8[:]) -> u64 {
    var h: u64 = 14695981039346656037;
    for b in s {
        h = (h ^ b) * 1099511628211;
    }
    return if h == 0 { 1 } else { h };
}

fn rate_limit_max() -> i32 {
    var v: u8[>..] = [];
    if env("KCHAT_RATE_LIMIT_MAX", v) && v.len > 0 {
        let n, ok = parse_int(v[..]);
        if ok { return n as! i32; }
    }
    return 120;
}

fn rate_limit_allow(scope: const u8[:], identity: const u8[:], now_ms: i64) -> bool {
    let lim = rate_limit_max();
    if lim <= 0 { return true; }
    var key: u8[>..] = [];
    format(key, scope, ":", identity);
    let h = fnv1a_u64(key[..]);
    let start_slot = (h % 64) as! i64;
    var empty_slot: i64 = -1;
    var oldest_slot: i64 = start_slot;
    var oldest_ts: i64 = RATE_BUCKETS[start_slot].window_start;
    for off in 64 {
        let i = (start_slot + off) % 64;
        if RATE_BUCKETS[i].key_hash == h {
            if now_ms - RATE_BUCKETS[i].window_start >= 60000 {
                RATE_BUCKETS[i].window_start = now_ms;
                RATE_BUCKETS[i].count = 1;
                return true;
            }
            if RATE_BUCKETS[i].count >= lim { return false; }
            RATE_BUCKETS[i].count += 1;
            return true;
        }
        if RATE_BUCKETS[i].key_hash == 0 && empty_slot < 0 { empty_slot = i; }
        if RATE_BUCKETS[i].window_start < oldest_ts {
            oldest_ts = RATE_BUCKETS[i].window_start;
            oldest_slot = i;
        }
    }
    let idx = if empty_slot >= 0 { empty_slot } else { oldest_slot };
    RATE_BUCKETS[idx].key_hash = h;
    RATE_BUCKETS[idx].window_start = now_ms;
    RATE_BUCKETS[idx].count = 1;
    return true;
}

fn count_nl_items(nl: const u8[:]) -> i64 {
    if nl.len == 0 { return 0; }
    var n: i64 = 0;
    var pos: i64 = 0;
    while pos < nl.len {
        let idx = find(nl[pos..], "\n");
        let end = if idx < 0 { nl.len } else { pos + idx };
        if end > pos { n += 1; }
        if idx < 0 { break; }
        pos = end + 1;
    }
    return n;
}

fn handle_internal(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&,
                   req: const kboot_http::Request&, resp: kboot_http::Response&) {
    var expected_sec: u8[>..] = [];
    id_gen::internal_api_secret(expected_sec);
    let got_sec = trim(kboot_http::req_header(req, "X-KChat-Internal-Secret"));
    if got_sec.len == 0 || !token::const_time_eq(got_sec, expected_sec[..]) {
        http_envelope::err_json(resp, 403, 10006, "internal auth required");
        return;
    }
    let p = req.path[..];
    let body = req.body[..];

    if p == "/kchat/internal/push" {
        var ak: u8[>..] = []; var mid: u8[>..] = []; var recips: u8[>..] = [];
        let _ = json_codec::body_str(body, "app_key", ak);
        let _ = json_codec::body_str(body, "msg_id", mid);
        let _ = json_codec::body_str(body, "recipients", recips);
        let delivered = messaging_service::deliver_push(hub, db, ak[..], mid[..], recips[..]);
        var out: u8[>..] = [];
        format(out, "{\"code\":0,\"delivered\":", delivered, "}");
        kboot_http::resp_json(resp, 200, out[..]);
        return;
    }

    if p == "/kchat/internal/kick" {
        var ak: u8[>..] = []; var uid: u8[>..] = []; var ext: u8[>..] = [];
        let _ = json_codec::body_str(body, "app_key", ak);
        let _ = json_codec::body_str(body, "user_id", uid);
        json_codec::body_str_def(body, "ext", "", ext);
        let k = messaging_service::kick_sessions(hub, ak[..], uid[..], ext[..]);
        var out: u8[>..] = [];
        format(out, "{\"code\":0,\"kicked\":", k, "}");
        kboot_http::resp_json(resp, 200, out[..]);
        return;
    }

    if p == "/kchat/internal/online" {
        let ak = http_envelope::header_app(req);
        var uids_nl: u8[>..] = [];
        json_codec::body_str_array_nl(body, "user_ids", uids_nl);
        var out: u8[>..] = [];
        messaging_service::query_online_json(hub, ak, uids_nl[..], out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    http_envelope::err_json(resp, 404, 10000, "not found");
}

fn dispatch_client_api(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&,
                req: const kboot_http::Request&, resp: kboot_http::Response&) {
    var rid: u8[>..] = [];
    id_gen::rand_alnum(11, rid);
    kboot_http::resp_set_header(resp, "x-kchat-request-id", rid[..]);

    let p = req.path[..];
    let sub = if p.len > 9 { p[9..] } else { "" };
    let now = kboot_ddd::now_ms();
    let body = req.body[..];

    if sub == "/activity/feed" && req.method[..] == "GET" {
        let appkey = http_envelope::header_app(req);
        let auth = trim(kboot_http::req_header(req, "Authorization"));
        var source: u8[>..] = [];
        let _ = kboot_http::req_query(req, "source", source);
        if (source[..] != "github" && source[..] != "hn" && source[..] != "x") || appkey.len == 0 || auth.len == 0 {
            http_envelope::err_json(resp, 401, 18004, "not login");
            return;
        }
        var app = types::AppInfo { .. };
        var me_buf: u8[>..] = [];
        var sid: u8[>..] = [];
        if !chat_repo::find_app_by_key(db, appkey, app) ||
           !auth_service::verify_user_session(db, auth, appkey, app.app_secure_key[..], me_buf, sid) {
            http_envelope::err_json(resp, 401, 18004, "not login");
            return;
        }
        var data: u8[>..] = [];
        var ferr: u8[>..] = [];
        if !activity_proxy::read(hub.cache, source[..], data, ferr) {
            http_envelope::err_json(resp, 502, 18010, if ferr.len > 0 { ferr[..] } else { "activity unavailable" });
            return;
        }
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/serverinfos" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var no: u8[>..] = []; let _ = kboot_http::req_query(req, "no", no);
        var app = types::AppInfo { .. };
        var found = false;
        if ak.len > 0 { found = chat_repo::find_app_by_key(db, ak[..], app); }
        else if no.len > 0 { found = chat_repo::find_app_by_alias(db, no[..], app); }
        if !found {
            http_envelope::ok_json(resp, "{\"server_info\":\"\"}");
            return;
        }
        var pub_ws: u8[>..] = [];
        http_envelope::resolve_public_host(req, app.ws_url[..], 9000, pub_ws);
        var pub_api: u8[>..] = [];
        http_envelope::resolve_public_url(req, app.app_url[..], 9000, pub_api);
        var plain: u8[>..] = [];
        plain.push('{');
        json_codec::jb_str(plain, "app_key", app.app_key[..], false);
        plain.append(",\"ws_servers\":[");
        if pub_ws.len > 0 { json::format_string(plain, pub_ws[..]); }
        plain.append("],\"api_servers\":[");
        if pub_api.len > 0 { json::format_string(plain, pub_api[..]); }
        plain.append("]}");
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "server_info_plain", plain[..], false);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/auth/wallet/kchat.png" || sub == "/auth/wallet/auth-bg.png" {
        kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
        kboot_http::resp_set_header(resp, "Cache-Control", "public, max-age=3600");
        if sub == "/auth/wallet/kchat.png" {
            kboot_http::resp_bytes(resp, 200, "image/png", embed_file("../../assets/kchat-flat-128.png"));
        } else {
            kboot_http::resp_bytes(resp, 200, "image/png", embed_file("../../assets/auth-bg.png"));
        }
        return;
    }
    if sub == "/auth/wallet/ethers.js" {
        var bytes: u8[>..] = [];
        if !read_file("build/wallet/ethers.js", bytes) && !read_file("/app/build/wallet/ethers.js", bytes) {
            http_envelope::err_json(resp, 503, 18000, "wallet component unavailable");
            return;
        }
        kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
        kboot_http::resp_set_header(resp, "Cache-Control", "no-cache");
        kboot_http::resp_bytes(resp, 200, "text/javascript; charset=utf-8", bytes[..]);
        return;
    }
    if sub == "/auth/wallet/connect" {
        var cid: u8[>..] = [];
        let _ = kboot_http::req_query(req, "id", cid);
        var ak: u8[>..] = [];
        var msg: u8[>..] = [];
        var valid = false;
        if cid.len > 0 {
            let st, e = kboot_orm::db_prepare(db, "SELECT app_key, message FROM wallet_challenges WHERE challenge_id = ? AND status = 0 AND expires_time >= ? LIMIT 1");
            if e.is_ok() {
                defer kboot_orm::sqlite_finalize(st);
                let _ = kboot_orm::sqlite_bind_text(st, 1, cid[..]);
                let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                    chat_repo::col_str(st, 0, ak);
                    chat_repo::col_str(st, 1, msg);
                    valid = true;
                }
            }
        }
        var lang: u8[>..] = [];
        let _ = kboot_http::req_query(req, "lang", lang);
        let is_zh = lang[..] != "en";
        var html: u8[>..] = [];
        var nonce: u8[>..] = [];
        id_gen::rand_alnum(32, nonce);
        var device: u8[>..] = []; var platform: u8[>..] = []; var proof: u8[>..] = [];
        if valid && !wallet_repo::pairing(db, cid[..], ak[..], device, platform, proof) { valid = false; }
        wallet_console::render(cid[..], ak[..], msg[..], valid, is_zh, nonce[..], html, device[..], platform[..]);
        kboot_http::resp_set_header(resp, "Content-Security-Policy", str("default-src 'none'; base-uri 'none'; script-src 'nonce-", nonce[..], "'; style-src 'nonce-", nonce[..], "'; img-src 'self'; connect-src 'self'; form-action 'none'; frame-ancestors 'none'"));
        kboot_http::resp_set_header(resp, "Referrer-Policy", "no-referrer");
        kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
        kboot_http::resp_bytes(resp, 200, "text/html; charset=utf-8", html[..]);
        kboot_http::resp_set_header(resp, "Cache-Control", "no-store");
        return;
    }

    if sub == "/updates/latest" && req.method[..] == "GET" {
        var pub_base: u8[>..] = [];
        http_envelope::resolve_public_url(req, "", 9000, pub_base);
        var feed: u8[>..] = [];
        var uerr: u8[>..] = [];
        if !update_proxy::get_latest_feed_json(pub_base[..], feed, uerr) {
            http_envelope::err_json(resp, 502, 18502, if uerr.len > 0 { uerr[..] } else { "update feed unavailable" });
            return;
        }
        kboot_http::resp_json(resp, 200, feed[..]);
        kboot_http::resp_set_header(resp, "Cache-Control", "public, max-age=60");
        return;
    }

    if starts_with(sub, "/updates/assets/") && req.method[..] == "GET" {
        let rest = sub[16..];
        let sl = find(rest, "/");
        if sl <= 0 || sl + 1 >= rest.len {
            kboot_http::resp_empty(resp, 400);
            return;
        }
        let tag = rest[0..sl];
        let fname = rest[sl + 1..];
        var cdir: u8[>..] = [];
        var rel: u8[>..] = [];
        var uerr: u8[>..] = [];
        let st_code = update_proxy::ensure_asset_cached(tag, fname, cdir, rel, uerr);
        if st_code != 200 {
            http_envelope::err_json(resp, st_code, 18504, if uerr.len > 0 { uerr[..] } else { "update asset unavailable" });
            return;
        }
        if !kboot_http::serve_static_file(req, resp, cdir[..], rel[..], "public, max-age=86400") {
            kboot_http::resp_empty(resp, 404);
        }
        return;
    }

    let appkey = http_envelope::header_app(req);
    if appkey.len == 0 {
        http_envelope::err_json(resp, 400, 18001, "x-kchat-app required");
        return;
    }
    var app = types::AppInfo { .. };
    if !chat_repo::find_app_by_key(db, appkey, app) {
        http_envelope::err_json(resp, 400, 18002, "workspace not found");
        return;
    }

    // ---- Auth: KChat Wallet and MetaMask (EIP-191 personal_sign) ----
    if sub == "/auth/wallet/challenge" || sub == "/auth/wallet/poll" {
        let code = admission_service::login_status(db, appkey);
        if code != admin_policy::ALLOW { admission_http::deny(resp, code); return; }
    }
    if sub == "/auth/wallet/challenge" {
        let rl_id = trim(kboot_http::req_header(req, "X-Forwarded-For"));
        if !rate_limit_allow("wch", if rl_id.len > 0 { rl_id } else { appkey }, now) {
            http_envelope::err_json(resp, 429, 18029, "too many requests");
            return;
        }
        let purge, pe = kboot_orm::db_prepare(db, "DELETE FROM wallet_pairings WHERE expires_time < ?");
        if pe.is_ok() {
            let _ = kboot_orm::sqlite_bind_int(purge, 1, now);
            let _ = kboot_orm::sqlite_step(purge);
            kboot_orm::sqlite_finalize(purge);
        }
        // Lazy prune expired/consumed challenges
        let dst, de = kboot_orm::db_prepare(db, "DELETE FROM wallet_challenges WHERE expires_time < ? OR status = 2");
        if de.is_ok() {
            let _ = kboot_orm::sqlite_bind_int(dst, 1, now);
            let _ = kboot_orm::sqlite_step(dst);
            kboot_orm::sqlite_finalize(dst);
        }
        var cid: u8[>..] = [];
        var nonce: u8[>..] = [];
        var psec: u8[>..] = [];
        id_gen::rand_alnum(24, cid);
        id_gen::rand_alnum(24, nonce);
        id_gen::rand_alnum(24, psec);
        let ws_label = if app.alias.len > 0 { app.alias[..] } else { appkey };
        var msg: u8[>..] = [];
        msg.append("KChat Wallet Sign-In\nWorkspace: ");
        msg.append(ws_label);
        msg.append("\nNonce: ");
        msg.append(nonce[..]);
        msg.append("\nIssued At: ");
        format(msg, now);
        let exp = now + 300000;
        let st, e = kboot_orm::db_prepare(db,
            "INSERT INTO wallet_challenges(challenge_id, app_key, nonce, message, poll_secret, status, expires_time, created_time) VALUES(?, ?, ?, ?, ?, 0, ?, ?)");
        if !e.is_ok() { http_envelope::err_json(resp, 500, 18000, "db error"); return; }
        let _ = kboot_orm::sqlite_bind_text(st, 1, cid[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 2, appkey);
        let _ = kboot_orm::sqlite_bind_text(st, 3, nonce[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 4, msg[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 5, psec[..]);
        let _ = kboot_orm::sqlite_bind_int(st, 6, exp);
        let _ = kboot_orm::sqlite_bind_int(st, 7, now);
        let _ = kboot_orm::sqlite_step(st);
        kboot_orm::sqlite_finalize(st);

        var url: u8[>..] = [];
        http_envelope::resolve_public_url(req, app.app_url[..], 9000, url);
        url.append("/kchat/v1/auth/wallet/connect?id=");
        url.append(cid[..]);
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "challenge_id", cid[..], false);
        json_codec::jb_str(data, "poll_secret", psec[..], true);
        json_codec::jb_str(data, "nonce", nonce[..], true);
        json_codec::jb_str(data, "message", msg[..], true);
        json_codec::jb_str(data, "connect_url", url[..], true);
        json_codec::jb_i64(data, "expires_in", 300, true);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    let native_login = sub == "/auth/wallet/device-logins";
    let native_link = sub == "/auth/wallet/device-links";
    if sub == "/auth/wallet/verify" || sub == "/auth/wallet/links" || native_login || native_link {
        let linking = sub == "/auth/wallet/links" || native_link;
        let sign_in_only = json_codec::body_bool(body, "existingOnly", false);
        let create_account = native_login && json_codec::body_bool(body, "createAccount", false);
        kboot_http::resp_set_header(resp, "Cache-Control", "no-store");
        var cid: u8[>..] = [];
        var raw_addr: u8[>..] = [];
        var sig: u8[>..] = [];
        var dev_id: u8[>..] = [];
        var plat: u8[>..] = [];
        var lbl: u8[>..] = [];
        json_codec::body_str_def(body, "challenge_id", "", cid);
        json_codec::body_str_def(body, "address", "", raw_addr);
        json_codec::body_str_def(body, "signature", "", sig);
        json_codec::body_str_def(body, "device_id", "", dev_id);
        json_codec::body_str_def(body, "platform", "macos", plat);
        json_codec::body_str_def(body, "label", "KChat Desktop", lbl);
        var addr: u8[>..] = [];
        var paired: u8[>..] = []; var device_kind: u8[>..] = []; var device_sig: u8[>..] = [];
        if !wallet_repo::pairing(db, cid[..], appkey, paired, device_kind, device_sig) ||
           native_link != (paired.len > 0) {
            http_envelope::err_json(resp, 409, 18021, "wrong challenge type"); return;
        }
        if native_link {
            raw_addr.clear(); raw_addr.append(paired[..]); plat.clear(); plat.append(device_kind[..]); sig.clear(); sig.append(device_sig[..]);
        }
        if (native_link || native_login) && plat[..] != "desktop" && plat[..] != "android" {
            http_envelope::err_json(resp, 400, 18022, "unsupported platform"); return;
        }
        if !rate_limit_allow("wvf", if raw_addr.len > 0 { raw_addr[..] } else { appkey }, now) {
            http_envelope::err_json(resp, 429, 18029, "too many requests");
            return;
        }
        if cid.len == 0 || !eth_wallet::normalize_address(raw_addr[..], addr) || sig.len < 130 {
            http_envelope::err_json(resp, 400, 18022, "invalid wallet signature payload");
            return;
        }
        var msg: u8[>..] = [];
        var found = false;
        var secret: u8[>..] = []; var submitted: u8[>..] = [];
        if native_login { let _ = json_codec::body_str(body, "pollSecret", submitted); }
        let qst, qe = kboot_orm::db_prepare(db, "SELECT message,poll_secret FROM wallet_challenges WHERE challenge_id = ? AND app_key = ? AND status = 0 AND expires_time >= ? LIMIT 1");
        if qe.is_ok() {
            defer kboot_orm::sqlite_finalize(qst);
            let _ = kboot_orm::sqlite_bind_text(qst, 1, cid[..]);
            let _ = kboot_orm::sqlite_bind_text(qst, 2, appkey);
            let _ = kboot_orm::sqlite_bind_int(qst, 3, now);
            if kboot_orm::sqlite_step(qst) == kboot_orm::SQLITE_ROW {
                chat_repo::col_str(qst, 0, msg);
                if native_login { chat_repo::col_str(qst, 1, secret); }
                found = true;
            }
        }
        if !found {
            http_envelope::err_json(resp, 400, 18021, "challenge expired or already used");
            return;
        }
        let owns_challenge = secret.len > 0 && ct_eq(secret[..], submitted[..]);
        if native_login && !owns_challenge {
            http_envelope::err_json(resp, 403, 18021, "invalid device challenge"); return;
        }
        var source: u8[>..] = [];
        var proof: u8[>..] = [];
        var source_signed = false;
        if linking {
            var original: u8[>..] = []; var signature: u8[>..] = [];
            let _ = json_codec::body_str(body, "originalAddress", original);
            let _ = json_codec::body_str(body, "originalSignature", signature);
            if !eth_wallet::normalize_address(original[..], source) || source[..] == addr[..] {
                http_envelope::err_json(resp, 400, 18022, "two distinct addresses required");
                return;
            }
            if native_link { wallet_link::device_consent(msg[..], appkey, source[..], addr[..], plat[..], proof); }
            else { wallet_link::consent_message(msg[..], appkey, source[..], addr[..], proof); }
            source_signed = eth_wallet::verify_personal_sign(proof[..], source[..], signature[..]);
        } else { proof.append(msg[..]); }
        if native_link || native_login { wallet_link::device_message(msg[..], appkey, addr[..], plat[..], proof); }
        let target_signed = eth_wallet::verify_personal_sign(proof[..], addr[..], sig[..]);
        if !target_signed || (linking && !source_signed) {
            http_envelope::err_json(resp, 401, 18023, "wallet signature verification failed");
            return;
        }

        // Verify signatures outside the write lock. Enrollment, issuance and
        // claiming the still-live challenge must then commit together.
        if !kboot_orm::db_begin(db).is_ok() {
            http_envelope::err_json(resp, 500, 18000, "wallet login unavailable");
            return;
        }
        var committed = false;
        defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
        var u = types::UserRecord { .. };
        let owner = wallet_repo::resolve(db, appkey, addr[..], u);
        if owner < 0 { http_envelope::err_json(resp, 503, 18000, "wallet identity unavailable"); return; }
        if linking {
            var original_user = types::UserRecord { .. };
            let original_owner = wallet_repo::resolve(db, appkey, source[..], original_user);
            let primary = original_owner == 1 && auth_service::eq_fold(original_user.login_account[..], source[..]);
            let login = admission_service::login_status(db, appkey);
            if login != admin_policy::ALLOW { admission_http::deny(resp, login); return; }
            let banned = primary && chat_repo::is_user_banned(db, appkey, original_user.user_id[..]);
            if !wallet_link::may_link(source_signed, target_signed, primary, source[..] != addr[..], owner == 0, login == admin_policy::ALLOW, banned) {
                http_envelope::err_json(resp, 409, 18110, "cannot link these accounts");
                return;
            }
            if !chat_repo::find_user(db, appkey, original_user.user_id[..], u) { http_envelope::err_json(resp, 409, 18110, "original account unavailable"); return; }
            let reserved = if native_link { wallet_repo::add_device(db, appkey, addr[..], u.user_id[..], plat[..], now) }
                else { wallet_repo::reserve(db, appkey, addr[..], u.user_id[..], true, now) };
            if !reserved {
                http_envelope::err_json(resp, 409, 18110, "wallet already linked");
                return;
            }
        }
        if native_login && owner == 0 && !create_account {
            let policy = admission_service::login_status(db, appkey);
            if policy != admin_policy::ALLOW { admission_http::deny(resp, policy); return; }
            if !wallet_link::may_pair(target_signed, owns_challenge, owner == 0, policy == admin_policy::ALLOW) ||
               !wallet_repo::begin_pairing(db, cid[..], appkey, addr[..], plat[..], sig[..], submitted[..], now) {
                http_envelope::err_json(resp, 409, 18021, "cannot start pairing"); return;
            }
            committed = kboot_orm::db_commit(db).is_ok();
            if !committed { http_envelope::err_json(resp, 500, 18000, "pairing unavailable"); return; }
            http_envelope::ok_json(resp, "{\"status\":\"pairing\"}");
            return;
        }
        let member = linking || owner == 1;
        let enroll = wallet_link::may_create(member, linking, sign_in_only);
        if !member && !enroll {
            http_envelope::err_json(resp, 404, 18111, "no account linked to this wallet");
            return;
        }
        let entry = admission_service::check_entry(db, appkey, "wallet", addr[..], member, now);
        if entry != admin_policy::ALLOW {
            // Consume the signed challenge and let the polling client see the same decision.
            if entry == admin_policy::UNAVAILABLE { admission_http::deny(resp, entry); return; }
            let dst, de = kboot_orm::db_prepare(db,
                "UPDATE wallet_challenges SET status=? WHERE challenge_id=? AND app_key=? AND status=0 AND expires_time>? RETURNING challenge_id");
            if !de.is_ok() { admission_http::deny(resp, admin_policy::UNAVAILABLE); return; }
            let _ = kboot_orm::sqlite_bind_int(dst, 1, entry);
            let _ = kboot_orm::sqlite_bind_text(dst, 2, cid[..]);
            let _ = kboot_orm::sqlite_bind_text(dst, 3, appkey);
            let _ = kboot_orm::sqlite_bind_int(dst, 4, kboot_ddd::now_ms());
            let consumed = kboot_orm::sqlite_step(dst) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(dst) == kboot_orm::SQLITE_DONE;
            kboot_orm::sqlite_finalize(dst);
            if !consumed { http_envelope::err_json(resp, 409, 18021, "challenge expired or already used"); return; }
            committed = kboot_orm::db_commit(db).is_ok();
            admission_http::deny(resp, if committed { entry } else { admin_policy::UNAVAILABLE });
            return;
        }
        if enroll {
            var uid: u8[>..] = [];
            id_gen::rand_alnum(11, uid);
            var nick: u8[>..] = [];
            eth_wallet::short_address(addr[..], nick);
            let ist, ie = kboot_orm::db_prepare(db,
                "INSERT INTO users(app_key, user_id, nickname, user_portrait, user_type, phone, email, login_account, login_pass, created_time, updated_time) VALUES(?, ?, ?, '', 0, '', '', ?, '', ?, ?)");
            if !ie.is_ok() { http_envelope::err_json(resp, 500, 18000, "db error"); return; }
            let _ = kboot_orm::sqlite_bind_text(ist, 1, appkey);
            let _ = kboot_orm::sqlite_bind_text(ist, 2, uid[..]);
            let _ = kboot_orm::sqlite_bind_text(ist, 3, nick[..]);
            let _ = kboot_orm::sqlite_bind_text(ist, 4, addr[..]);
            let _ = kboot_orm::sqlite_bind_int(ist, 5, now);
            let _ = kboot_orm::sqlite_bind_int(ist, 6, now);
            let inserted = kboot_orm::sqlite_step(ist) == kboot_orm::SQLITE_DONE;
            kboot_orm::sqlite_finalize(ist);
            if !inserted || !wallet_repo::reserve(db, appkey, addr[..], uid[..], false, now) ||
               !chat_repo::find_user(db, appkey, uid[..], u) {
                http_envelope::err_json(resp, 500, 18000, "wallet registration failed");
                return;
            }
        }
        let account_banned = chat_repo::is_user_banned(db, appkey, u.user_id[..]);
        if account_banned {
            http_envelope::err_json(resp, 403, 11010, "user banned");
            return;
        }
        let primary_address = if linking { source[..] } else { addr[..] };
        let primary_signed = if linking { source_signed } else { target_signed };
        let is_original = auth_service::eq_fold(u.login_account[..], primary_address);
        if wallet_link::may_adopt_primary(member, is_original, primary_signed, account_banned) &&
           !wallet_repo::ensure_primary(db, appkey, primary_address, u.user_id[..], now) {
            http_envelope::err_json(resp, 409, 18110, "wallet identity conflict");
            return;
        }

        var tok: u8[>..] = [];
        var sid: u8[>..] = [];
        if !auth_service::issue_user_session(db, app, u.user_id[..], u.user_type, dev_id[..], plat[..], lbl[..], now, tok, sid) {
            http_envelope::err_json(resp, 500, 18000, "session issue failed");
            return;
        }

        let ust, ue = kboot_orm::db_prepare(db,
            "UPDATE wallet_challenges SET status = 1, wallet_address = ?, user_id = ?, auth_token = ? WHERE challenge_id = ? AND app_key = ? AND status = 0 AND expires_time > ? RETURNING challenge_id");
        if !ue.is_ok() { http_envelope::err_json(resp, 500, 18000, "db error"); return; }
        let _ = kboot_orm::sqlite_bind_text(ust, 1, addr[..]);
        let _ = kboot_orm::sqlite_bind_text(ust, 2, u.user_id[..]);
        let _ = kboot_orm::sqlite_bind_text(ust, 3, tok[..]);
        let _ = kboot_orm::sqlite_bind_text(ust, 4, cid[..]);
        let _ = kboot_orm::sqlite_bind_text(ust, 5, appkey);
        let _ = kboot_orm::sqlite_bind_int(ust, 6, kboot_ddd::now_ms());
        let claimed = kboot_orm::sqlite_step(ust) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(ust) == kboot_orm::SQLITE_DONE;
        kboot_orm::sqlite_finalize(ust);
        if !claimed {
            http_envelope::err_json(resp, 409, 18021, "challenge expired or already used");
            return;
        }
        committed = kboot_orm::db_commit(db).is_ok();
        if !committed {
            http_envelope::err_json(resp, 500, 18000, "wallet login commit failed");
            return;
        }

        if native_link || native_login {
            http_envelope::ok_json(resp, "{\"status\":\"authorized\"}");
            return;
        }
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "user_id", u.user_id[..], false);
        json_codec::jb_str(data, "nickname", u.nickname[..], true);
        json_codec::jb_str(data, "avatar", u.user_portrait[..], true);
        json_codec::jb_str(data, "address", addr[..], true);
        json_codec::jb_str(data, "authorization", tok[..], true);
        json_codec::jb_str(data, "kchat_token", tok[..], true);
        json_codec::jb_str(data, "session_id", sid[..], true);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/auth/wallet/poll" {
        var cid: u8[>..] = [];
        var psec: u8[>..] = [];
        let _ = kboot_http::req_query(req, "id", cid);
        let _ = kboot_http::req_query(req, "secret", psec);
        if cid.len == 0 || psec.len == 0 {
            http_envelope::err_json(resp, 400, 18021, "challenge id and poll secret required");
            return;
        }
        var status: i64 = -1;
        var exp: i64 = 0;
        let qst, qe = kboot_orm::db_prepare(db, "SELECT status, expires_time FROM wallet_challenges WHERE challenge_id = ? AND app_key = ? AND poll_secret = ? LIMIT 1");
        if qe.is_ok() {
            defer kboot_orm::sqlite_finalize(qst);
            let _ = kboot_orm::sqlite_bind_text(qst, 1, cid[..]);
            let _ = kboot_orm::sqlite_bind_text(qst, 2, appkey);
            let _ = kboot_orm::sqlite_bind_text(qst, 3, psec[..]);
            if kboot_orm::sqlite_step(qst) == kboot_orm::SQLITE_ROW {
                status = kboot_orm::sqlite_col_int(qst, 0);
                exp = kboot_orm::sqlite_col_int(qst, 1);
            }
        }
        if status < 0 {
            http_envelope::err_json(resp, 404, 18021, "challenge not found");
            return;
        }
        if status == 0 {
            if now > exp { http_envelope::ok_json(resp, "{\"status\":\"expired\"}"); }
            else { http_envelope::ok_json(resp, "{\"status\":\"pending\"}"); }
            return;
        }
        if status >= 18101 && status <= 18104 {
            admission_http::deny(resp, status as! i32);
            return;
        }
        if status == 2 {
            http_envelope::ok_json(resp, "{\"status\":\"consumed\"}");
            return;
        }
        var addr: u8[>..] = [];
        var uid: u8[>..] = [];
        var tok: u8[>..] = [];
        let cst, ce = kboot_orm::db_prepare(db,
            "UPDATE wallet_challenges SET status = 2 WHERE challenge_id = ? AND app_key = ? AND poll_secret = ? AND status = 1 RETURNING wallet_address, user_id, auth_token");
        var ok = false;
        if ce.is_ok() {
            defer kboot_orm::sqlite_finalize(cst);
            let _ = kboot_orm::sqlite_bind_text(cst, 1, cid[..]);
            let _ = kboot_orm::sqlite_bind_text(cst, 2, appkey);
            let _ = kboot_orm::sqlite_bind_text(cst, 3, psec[..]);
            if kboot_orm::sqlite_step(cst) == kboot_orm::SQLITE_ROW {
                chat_repo::col_str(cst, 0, addr);
                chat_repo::col_str(cst, 1, uid);
                chat_repo::col_str(cst, 2, tok);
                ok = kboot_orm::sqlite_step(cst) == kboot_orm::SQLITE_DONE;
            }
        }
        if !ok {
            http_envelope::ok_json(resp, "{\"status\":\"consumed\"}");
            return;
        }
        // Scrub plaintext auth_token from SQLite immediately after single-use claim
        let wst, we = kboot_orm::db_prepare(db, "UPDATE wallet_challenges SET auth_token = '' WHERE challenge_id = ? AND app_key = ?");
        if we.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(wst, 1, cid[..]);
            let _ = kboot_orm::sqlite_bind_text(wst, 2, appkey);
            let _ = kboot_orm::sqlite_step(wst);
            kboot_orm::sqlite_finalize(wst);
        }
        var pdev: u8[>..] = []; var plbl: u8[>..] = [];
        let _ = kboot_http::req_query(req, "device_id", pdev);
        let _ = kboot_http::req_query(req, "label", plbl);
        var platform: u8[>..] = [];
        let _ = kboot_http::req_query(req,"platform",platform);
        // Display metadata only. The verifying browser can be on a different device.
        if platform[..] == "android" { plbl.clear(); plbl.append("KChat Android"); }
        else { platform.clear(); }
        if pdev.len > 0 || plbl.len > 0 {
            var thash: u8[>..] = [];
            token::sha1_hex(tok[..], thash);
            let sdu, edu = kboot_orm::db_prepare(db,
                "UPDATE user_sessions SET device_id = CASE WHEN ? != '' THEN ? ELSE device_id END, label = CASE WHEN ? != '' THEN ? ELSE label END, platform = CASE WHEN ? != '' THEN ? ELSE platform END WHERE app_key = ? AND token_hash = ?");
            if edu.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(sdu, 1, pdev[..]);
                let _ = kboot_orm::sqlite_bind_text(sdu, 2, pdev[..]);
                let _ = kboot_orm::sqlite_bind_text(sdu, 3, plbl[..]);
                let _ = kboot_orm::sqlite_bind_text(sdu, 4, plbl[..]);
                let _ = kboot_orm::sqlite_bind_text(sdu, 5, platform[..]);
                let _ = kboot_orm::sqlite_bind_text(sdu, 6, platform[..]);
                let _ = kboot_orm::sqlite_bind_text(sdu, 7, appkey);
                let _ = kboot_orm::sqlite_bind_text(sdu, 8, thash[..]);
                let _ = kboot_orm::sqlite_step(sdu);
                kboot_orm::sqlite_finalize(sdu);
            }
        }
        var u = types::UserRecord { .. };
        let _ = chat_repo::find_user(db, appkey, uid[..], u);
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "status", "authorized", false);
        json_codec::jb_str(data, "user_id", u.user_id[..], true);
        json_codec::jb_str(data, "nickname", u.nickname[..], true);
        json_codec::jb_str(data, "avatar", u.user_portrait[..], true);
        json_codec::jb_str(data, "address", addr[..], true);
        json_codec::jb_str(data, "authorization", tok[..], true);
        json_codec::jb_str(data, "kchat_token", tok[..], true);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    // Legacy password/SMS/email/QR auth disabled: MetaMask wallet-only sign-in enforced.
    if sub == "/register" || sub == "/login" || sub == "/sms_login" || sub == "/sms/login" || sub == "/email/login" ||
       sub == "/sms/send" || sub == "/email/send" || sub == "/login/qrcode" || sub == "/login/qrcode/check" {
        http_envelope::err_json(resp, 403, 18020, "wallet login required: use MetaMask");
        return;
    }

    // ---- Authenticated /kchat/v1/* Routes ----
    let auth = trim(kboot_http::req_header(req, "Authorization"));
    if auth.len == 0 {
        http_envelope::err_json(resp, 401, 18004, "not login");
        return;
    }
    var me_buf: u8[>..] = [];
    var cur_sid: u8[>..] = [];
    if !auth_service::verify_user_session(db, auth, appkey, app.app_secure_key[..], me_buf, cur_sid) {
        http_envelope::err_json(resp, 401, 18004, "not login");
        return;
    }
    let me = me_buf[..];
    if chat_repo::is_user_banned(db, appkey, me) {
        http_envelope::err_json(resp, 403, 11010, "user banned");
        return;
    }

    if sub == "/syncconfs" {
        http_envelope::ok_json(resp, "{\"rtc\":{},\"file\":{},\"sms_enable\":false,\"email_enable\":false}");
        return;
    }

    if sub == "/users/info" {
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        if uid.len == 0 { uid.append(me); }
        var u = types::UserRecord { .. };
        if !chat_repo::find_user(db, appkey, uid[..], u) {
            http_envelope::err_json(resp, 200, 18007, "user not exist");
            return;
        }
        var data: u8[>..] = [];
        chat_repo::format_user_obj_json(u, data);
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/users/update" {
        var nick: u8[>..] = []; var av: u8[>..] = [];
        json_codec::body_str_def(body, "nickname", "", nick);
        json_codec::body_str_def(body, "avatar", "", av);
        let tnick = trim(nick[..]);
        if tnick.len > 64 || (tnick.len == 0 && av.len == 0) {
            http_envelope::err_json(resp, 400, 14001, "invalid profile payload");
            return;
        }
        var pixels: u8[>..] = [];
        if (av.len > 0 && (!starts_with(av[..],"portrait:") || !chat_repo::portrait_data(appkey,me,av[..],pixels))) ||
           !chat_repo::upsert_user(db, appkey, me, tnick, av[..], 0, "{}") {
            http_envelope::err_json(resp,200,14001,"profile unavailable");
            return;
        }
        let _ = ws_hub::push_down_msg(hub, appkey, me, "", "", "contacts_changed");
        let peers, peer_err = kboot_orm::db_prepare(db,
            "SELECT friend_id FROM friends WHERE app_key=? AND user_id=? UNION SELECT gm2.member_id FROM group_members gm1 JOIN group_members gm2 ON gm2.app_key=gm1.app_key AND gm2.group_id=gm1.group_id WHERE gm1.app_key=? AND gm1.member_id=? AND gm2.member_id<>?");
        if peer_err.is_ok() {
            defer kboot_orm::sqlite_finalize(peers);
            let _ = kboot_orm::sqlite_bind_text(peers,1,appkey);
            let _ = kboot_orm::sqlite_bind_text(peers,2,me);
            let _ = kboot_orm::sqlite_bind_text(peers,3,appkey);
            let _ = kboot_orm::sqlite_bind_text(peers,4,me);
            let _ = kboot_orm::sqlite_bind_text(peers,5,me);
            var peer: u8[>..] = [];
            while kboot_orm::sqlite_step(peers) == kboot_orm::SQLITE_ROW {
                chat_repo::col_str(peers,0,peer);
                let _ = ws_hub::push_down_msg(hub,appkey,peer[..],"","","contacts_changed");
            }
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/users/settings/get" {
        var sjson: u8[>..] = [];
        let _ = chat_repo::user_settings_get(db, appkey, me, sjson);
        var out: u8[>..] = [];
        out.push('{');
        json_codec::jb_raw(out, "settings", sjson[..], false);
        out.push('}');
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/users/settings/set" {
        if !chat_repo::user_settings_set(db, appkey, me, body) {
            http_envelope::err_json(resp, 200, 14001, "invalid settings json");
            return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/users/block" || sub == "/users/unblock" {
        var peer: u8[>..] = [];
        let _ = json_codec::body_str(body, "user_id", peer);
        let ok = if sub == "/users/block" { chat_repo::block_user(db, appkey, me, peer[..]) }
                 else { chat_repo::unblock_user(db, appkey, me, peer[..]) };
        if !ok {
            http_envelope::err_json(resp, 200, 14002, "block operation failed");
            return;
        }
        let _ = ws_hub::push_down_msg(hub, appkey, me, "", "", "contacts_changed");
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/users/blockusers/list" {
        var out: u8[>..] = [];
        if !chat_repo::list_blocked_users(db, appkey, me, out) {
            http_envelope::err_json(resp, 200, 14001, "block list unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/auth/logout" {
        var thash: u8[>..] = [];
        token::sha1_hex(auth, thash);
        if !chat_repo::revoke_session_by_hash(db, appkey, me, cur_sid[..], thash[..], now) {
            http_envelope::err_json(resp, 500, 18000, "session revocation failed");
            return;
        }
        let _ = ws_hub::kick_session(hub, db, appkey, me, cur_sid[..], false, "logout");
        if !ws_hub::is_user_online(hub, appkey, me) {
            ws_hub::notify_status_subscribers(hub, db, appkey, me, false);
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/auth/sessions" {
        var out: u8[>..] = [];
        if !chat_repo::list_user_sessions_json(db, appkey, me, cur_sid[..], out) {
            http_envelope::err_json(resp, 500, 18000, "sessions unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/auth/sessions/revoke" {
        var tsid: u8[>..] = [];
        json_codec::body_str_def(body, "session_id", "", tsid);
        let others_only = json_codec::body_bool(body, "others_only", false);
        if !others_only && tsid.len == 0 {
            http_envelope::err_json(resp, 400, 18001, "session_id or others_only required");
            return;
        }
        if !chat_repo::revoke_user_session(db, appkey, me, tsid[..], cur_sid[..], others_only) {
            http_envelope::err_json(resp, 200, 18004, "session not found");
            return;
        }
        let _ = ws_hub::kick_session(hub, db, appkey, me, if others_only { cur_sid[..] } else { tsid[..] }, others_only, "session_revoked");
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/auth/refresh" {
        var u = types::UserRecord { .. };
        var new_tok: u8[>..] = [];
        if !chat_repo::find_user(db, appkey, me, u) ||
           !token::generate_token(appkey, me, cur_sid[..], now, u.user_type, app.app_secure_key[..], new_tok) {
            http_envelope::err_json(resp, 500, 18000, "session refresh failed");
            return;
        }
        var old_hash: u8[>..] = [];
        var new_hash: u8[>..] = [];
        token::sha1_hex(auth, old_hash);
        token::sha1_hex(new_tok[..], new_hash);
        let exp = now + id_gen::token_ttl_ms();
        if !chat_repo::rotate_session_token(db, appkey, me, cur_sid[..], old_hash[..], new_hash[..], now, exp) {
            http_envelope::err_json(resp, 409, 18004, "session refresh conflict");
            return;
        }
        let _ = ws_hub::kick_session(hub, db, appkey, me, cur_sid[..], false, "session_refreshed");
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "authorization", new_tok[..], false);
        json_codec::jb_str(data, "kchat_token", new_tok[..], true);
        json_codec::jb_str(data, "session_id", cur_sid[..], true);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/users/search" {
        if !rate_limit_allow("usr", me, now) {
            http_envelope::err_json(resp, 429, 18029, "too many requests");
            return;
        }
        var kw: u8[>..] = []; var ph: u8[>..] = [];
        json_codec::body_str_def(body, "keyword", "", kw);
        json_codec::body_str_def(body, "phone", "", ph);
        var out: u8[>..] = [];
        if !chat_repo::search_contacts(db,appkey,if kw.len > 0 { trim(kw[..]) } else { trim(ph[..]) },out) {
            http_envelope::err_json(resp,200,14001,"contact search unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/users/onlinestatus" {
        var uids_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "user_ids", uids_nl);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        var first = true;
        var pos: i64 = 0;
        while pos < uids_nl.len {
            let nl = find(uids_nl[pos..], "\n");
            let end = if nl < 0 { uids_nl.len } else { pos + nl };
            let uid = uids_nl[pos..end];
            if uid.len > 0 {
                if !first { out.push(','); }
                first = false;
                out.push('{');
                json_codec::jb_str(out, "user_id", uid, false);
                json_codec::jb_bool(out, "is_online", ws_hub::is_user_online(hub, appkey, uid), true);
                out.push('}');
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        out.append("]}");
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    // ---- Friends ----
    if sub == "/friends/list" || sub == "/friends/applications" || sub == "/friends/myapplications" || sub == "/friends/mypendingapplications" {
        var out: u8[>..] = [];
        if !directory_cache::load(hub.cache,db,appkey,me,if sub == "/friends/list" { "friends" } else { "requests" },"",out) {
            http_envelope::err_json(resp,200,14001,"contact list unavailable");
            return;
        }
        http_envelope::ok_json(resp,out[..]);
        return;
    }
    if sub == "/friends/apply" || sub == "/friends/confirm" || sub == "/friends/setdisplayname" || sub == "/friends/cancel" {
        var peer: u8[>..] = [];
        let _ = json_codec::body_str(body,if sub == "/friends/confirm" { "sponsor_id" } else { "friend_id" },peer);
        var ok = false;
        if sub == "/friends/apply" {
            var greet: u8[>..] = [];
            json_codec::body_str_def(body, "greeting", "", greet);
            ok = chat_repo::request_contact(db,appkey,me,peer[..],trim(greet[..]));
        } else if sub == "/friends/cancel" {
            ok = chat_repo::cancel_contact_request(db,appkey,me,peer[..]);
        } else if sub == "/friends/confirm" {
            var nodes: json::Node[>..] = [];
            var decoded: u8[>..] = [];
            let root, parse_err = json::parse(body,nodes,decoded);
            let agree, valid = json::as_bool(json::member(root,"is_agree"));
            if parse_err.len == 0 && valid {
                ok = chat_repo::decide_contact(db,appkey,me,peer[..],agree);
            }
        } else {
            var note: u8[>..] = [];
            if json_codec::body_str(body,"friend_display_name",note) {
                ok = chat_repo::rename_contact(db,appkey,me,peer[..],trim(note[..]));
            }
        }
        if !ok {
            http_envelope::err_json(resp,200,14002,"contact request unavailable");
            return;
        }
        if sub != "/friends/setdisplayname" {
            let _ = ws_hub::push_down_msg(hub,appkey,peer[..],"","", "contacts_changed");
        }
        let _ = ws_hub::push_down_msg(hub,appkey,me,"","", "contacts_changed");
        http_envelope::ok_null(resp);
        return;
    }
    if sub == "/friends/del" {
        var ids: u8[>..] = [];
        json_codec::body_str_array_nl(body,"friend_ids",ids);
        var pos: i64 = 0;
        var removed = false;
        while pos < ids.len {
            let nl = find(ids[pos..],"\n");
            let end = if nl < 0 { ids.len } else { pos+nl };
            let peer = ids[pos..end];
            if peer.len > 0 && chat_repo::remove_contact(db,appkey,me,peer) {
                let _ = ws_hub::push_down_msg(hub,appkey,peer,"","", "contacts_changed");
                removed = true;
            }
            pos = end+1;
        }
        if !removed { http_envelope::err_json(resp,200,14002,"contact unavailable"); return; }
        let _ = ws_hub::push_down_msg(hub,appkey,me,"","", "contacts_changed");
        http_envelope::ok_null(resp);
        return;
    }

    // ---- Groups ----
    if sub == "/groups/add" || sub == "/groups/create" {
        var gid: u8[>..] = []; json_codec::body_str_def(body, "group_id", "", gid);
        if gid.len == 0 { id_gen::rand_alnum(12, gid); }
        var gname: u8[>..] = []; json_codec::body_str_def(body, "group_name", "Group", gname);
        let tgname = trim(gname[..]);
        if tgname.len == 0 || tgname.len > 64 {
            http_envelope::err_json(resp, 400, 13001, "invalid group name");
            return;
        }
        var gport: u8[>..] = []; json_codec::body_str_def(body, "group_portrait", "", gport);
        var mems_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "member_ids", mems_nl);
        if count_nl_items(mems_nl[..]) > 200 {
            http_envelope::err_json(resp, 400, 13001, "too many group members");
            return;
        }
        if gport.len > 0 && !chat_repo::copy_group_portrait(appkey, me, gid[..], gport[..]) {
            http_envelope::err_json(resp, 400, 13001, "invalid group portrait");
            return;
        }
        if !chat_repo::enroll_group(db, appkey, gid[..], me, true, tgname, gport[..], mems_nl[..]) {
            http_envelope::err_json(resp, 200, 13001, "group enrollment failed");
            return;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "created");
        ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, "group_created", "", tgname);
        var g = types::GroupRecord { .. };
        let _ = chat_repo::find_group(db, appkey, gid[..], g);
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "group_id", g.group_id[..], false);
        json_codec::jb_str(data, "group_name", g.group_name[..], true);
        json_codec::jb_str(data, "group_portrait", g.group_portrait[..], true);
        json_codec::jb_i64(data, "member_count", g.member_count, true);
        json_codec::jb_i64(data, "my_role", chat_repo::group_role(db, appkey, gid[..], me), true);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/groups/info" {
        var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
        let role = chat_repo::group_role(db, appkey, gid[..], me);
        if role < 0 {
            http_envelope::err_json(resp, 200, 13001, "group permission denied");
            return;
        }
        var g = types::GroupRecord { .. };
        if !chat_repo::find_group(db, appkey, gid[..], g) {
            http_envelope::err_json(resp, 200, 13001, "group not exist");
            return;
        }
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "group_id", g.group_id[..], false);
        json_codec::jb_str(data, "group_name", g.group_name[..], true);
        json_codec::jb_str(data, "group_portrait", g.group_portrait[..], true);
        json_codec::jb_str(data, "owner_id", g.owner_id[..], true);
        json_codec::jb_i64(data, "is_mute", g.is_mute, true);
        json_codec::jb_str(data, "announcement", g.announcement[..], true);
        json_codec::jb_i64(data, "member_count", g.member_count, true);
        json_codec::jb_i64(data, "my_role", role, true);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/groups/update" {
        var gid: u8[>..] = []; var gname: u8[>..] = []; var gport: u8[>..] = [];
        let _ = json_codec::body_str(body, "group_id", gid);
        json_codec::body_str_def(body, "group_name", "", gname);
        json_codec::body_str_def(body, "group_portrait", "", gport);
        let tgname = trim(gname[..]);
        if tgname.len > 64 || (tgname.len == 0 && gport.len == 0) {
            http_envelope::err_json(resp, 400, 13001, "invalid group update");
            return;
        }
        if chat_repo::group_role(db, appkey, gid[..], me) < 1 {
            http_envelope::err_json(resp, 200, 13001, "group permission denied");
            return;
        }
        if gport.len > 0 && (!starts_with(gport[..], "portrait:") || !chat_repo::copy_group_portrait(appkey, me, gid[..], gport[..])) {
            http_envelope::err_json(resp, 200, 13001, "invalid group portrait");
            return;
        }
        if !chat_repo::rename_group(db, appkey, gid[..], me, tgname, gport[..]) {
            http_envelope::err_json(resp, 200, 13001, "group permission denied");
            return;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "updated");
        if tgname.len > 0 { ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, "group_renamed", "", tgname); }
        if gport.len > 0 { ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, "group_avatar_updated", "", ""); }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/members/del" {
        var gid: u8[>..] = []; var target: u8[>..] = [];
        let _ = json_codec::body_str(body, "group_id", gid);
        json_codec::body_str_def(body, "member_id", "", target);
        var mems_nl: u8[>..] = [];
        if target.len > 0 { mems_nl.append(target[..]); }
        else { json_codec::body_str_array_nl(body, "member_ids", mems_nl); }
        var kicked_nl: u8[>..] = [];
        var pos: i64 = 0;
        while pos < mems_nl.len {
            let nl = find(mems_nl[pos..], "\n");
            let end = if nl < 0 { mems_nl.len } else { pos + nl };
            let uid = mems_nl[pos..end];
            if uid.len > 0 {
                if !chat_repo::kick_group_member(db, appkey, gid[..], me, uid) {
                    if kicked_nl.len == 0 {
                        http_envelope::err_json(resp, 200, 13001, "group permission denied");
                        return;
                    }
                } else {
                    if kicked_nl.len > 0 { kicked_nl.push('\n'); }
                    kicked_nl.append(uid);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        if kicked_nl.len == 0 {
            http_envelope::err_json(resp, 200, 13001, "group permission denied");
            return;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "kicked", kicked_nl[..]);
        var kpos: i64 = 0;
        while kpos < kicked_nl.len {
            let knl = find(kicked_nl[kpos..], "\n");
            let kend = if knl < 0 { kicked_nl.len } else { kpos + knl };
            let kuid = kicked_nl[kpos..kend];
            if kuid.len > 0 { ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, "member_kicked", kuid, ""); }
            if knl < 0 { break; }
            kpos = kend + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/mygroups" || sub == "/groups/mygroups/search" {
        var kw: u8[>..] = [];
        if sub == "/groups/mygroups/search" {
            let _ = kboot_http::req_query(req, "keyword", kw);
            if kw.len == 0 { json_codec::body_str_def(body, "keyword", "", kw); }
        }
        var out: u8[>..] = [];
        if !directory_cache::load(hub.cache,db,appkey,me,"groups",kw[..],out) {
            http_envelope::err_json(resp,200,14001,"group list unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/groups/members/list" {
        var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
        var kw: u8[>..] = []; let _ = kboot_http::req_query(req, "keyword", kw);
        if chat_repo::group_role(db, appkey, gid[..], me) < 0 {
            http_envelope::err_json(resp, 200, 13001, "group permission denied");
            return;
        }
        var out: u8[>..] = [];
        chat_repo::list_group_members_json(db, appkey, gid[..], trim(kw[..]), now, out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/groups/members/setdisplayname" {
        var gid: u8[>..] = []; var target: u8[>..] = []; var dname: u8[>..] = [];
        let _ = json_codec::body_str(body, "group_id", gid);
        json_codec::body_str_def(body, "member_id", "", target);
        json_codec::body_str_def(body, "display_name", "", dname);
        let t_uid = if target.len > 0 { target[..] } else { me };
        if !chat_repo::set_member_display_name(db, appkey, gid[..], me, t_uid, dname[..]) {
            http_envelope::err_json(resp, 200, 13001, "group display name denied");
            return;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "member_name");
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/management/setmembermute" {
        var gid: u8[>..] = []; var target: u8[>..] = [];
        let _ = json_codec::body_str(body, "group_id", gid);
        let _ = json_codec::body_str(body, "member_id", target);
        let is_mute = json_codec::body_i64(body, "is_mute", 1) as! i32;
        let dur_sec = json_codec::body_i64(body, "duration_sec", 0);
        let mute_until = if is_mute != 0 && dur_sec > 0 { now + dur_sec * 1000 } else { 0 };
        if !chat_repo::set_member_mute(db, appkey, gid[..], me, target[..], is_mute, mute_until) {
            http_envelope::err_json(resp, 200, 13001, "member mute denied");
            return;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "member_mute");
        var dur_s: u8[>..] = [];
        if is_mute != 0 && dur_sec > 0 { format(dur_s, dur_sec); }
        ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, if is_mute != 0 { "member_muted" } else { "member_unmuted" }, target[..], dur_s[..]);
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/members/add" || sub == "/groups/invite" {
        var gid: u8[>..] = []; let _ = json_codec::body_str(body, "group_id", gid);
        var mems_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "member_ids", mems_nl);
        if count_nl_items(mems_nl[..]) > 200 {
            http_envelope::err_json(resp, 400, 13001, "too many members");
            return;
        }
        if !chat_repo::enroll_group(db, appkey, gid[..], me, false, "", "", mems_nl[..]) {
            http_envelope::err_json(resp, 200, 13001, "group enrollment failed");
            return;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "invited");
        var ipos: i64 = 0;
        while ipos < mems_nl.len {
            let inl = find(mems_nl[ipos..], "\n");
            let iend = if inl < 0 { mems_nl.len } else { ipos + inl };
            let iuid = mems_nl[ipos..iend];
            if iuid.len > 0 && iuid != me { ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, "member_invited", iuid, ""); }
            if inl < 0 { break; }
            ipos = iend + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/quit" {
        var gid: u8[>..] = []; let _ = json_codec::body_str(body, "group_id", gid);
        if !chat_repo::leave_group(db, appkey, gid[..], me) {
            http_envelope::err_json(resp, 200, 13001, "group permission denied");
            return;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "left", me);
        ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, "member_left", me, "");
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/dissolve" {
        var gid: u8[>..] = []; let _ = json_codec::body_str(body, "group_id", gid);
        if chat_repo::group_role(db, appkey, gid[..], me) < 2 {
            http_envelope::err_json(resp, 200, 13001, "group permission denied");
            return;
        }
        var old_mems: u8[>..] = [];
        chat_repo::list_group_member_ids(db, appkey, gid[..], old_mems);
        if gid.len > 0 { chat_repo::dissolve_group(db, appkey, gid[..]); }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "dissolved", old_mems[..]);
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/management/chgowner" {
        var gid: u8[>..] = []; var target: u8[>..] = [];
        let _ = json_codec::body_str(body, "group_id", gid);
        let _ = json_codec::body_str(body, "owner_id", target);
        if !chat_repo::transfer_group_owner(db, appkey, gid[..], me, target[..]) {
            http_envelope::err_json(resp, 200, 13001, "group owner transfer denied");
            return;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "owner");
        ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, "owner_transferred", target[..], "");
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/messages/merge_forward" {
        var tid: u8[>..] = []; var title: u8[>..] = []; var mids_nl: u8[>..] = [];
        let _ = json_codec::body_str(body, "target_id", tid);
        let ct = json_codec::body_i64(body, "channel_type", 1) as! i32;
        json_codec::body_str_def(body, "title", "Chat History", title);
        json_codec::body_str_array_nl(body, "msg_ids", mids_nl);
        let cnt = count_nl_items(mids_nl[..]);
        if tid.len == 0 || (ct != 1 && ct != 2) || cnt <= 0 || cnt > 50 {
            http_envelope::err_json(resp, 400, 12001, "invalid merge_forward payload");
            return;
        }
        if ct == 2 {
            if chat_repo::group_role(db, appkey, tid[..], me) < 0 || ext_repo::is_group_send_muted(db, appkey, tid[..], me) {
                http_envelope::err_json(resp, 200, 13001, "group permission denied");
                return;
            }
        } else {
            var tu = types::UserRecord { .. };
            if !chat_repo::find_user(db, appkey, tid[..], tu) || chat_repo::is_user_blocked(db, appkey, tid[..], me) {
                http_envelope::err_json(resp, 200, 12001, "target unavailable");
                return;
            }
        }
        var previews: u8[>..] = [];
        previews.push('[');
        var pcount: i64 = 0;
        var valid_count: i64 = 0;
        var pos: i64 = 0;
        while pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let smid = mids_nl[pos..end];
            if smid.len > 0 {
                if !chat_repo::can_view_message(db, appkey, me, smid) {
                    http_envelope::err_json(resp, 200, 12001, "message not accessible");
                    return;
                }
                valid_count += 1;
                if pcount < 4 {
                    let stq, eq = kboot_orm::db_prepare(db,
                        "SELECT m.sender_id, COALESCE(u.nickname, m.sender_id), m.msg_type, m.msg_content FROM messages m LEFT JOIN users u ON u.app_key=m.app_key AND u.user_id=m.sender_id WHERE m.app_key=? AND m.msg_id=? LIMIT 1");
                    if eq.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(stq, 1, appkey);
                        let _ = kboot_orm::sqlite_bind_text(stq, 2, smid);
                        if kboot_orm::sqlite_step(stq) == kboot_orm::SQLITE_ROW {
                            var sname: u8[>..] = []; var mt: u8[>..] = []; var mc: u8[>..] = [];
                            chat_repo::col_str(stq, 1, sname);
                            chat_repo::col_str(stq, 2, mt);
                            chat_repo::col_str(stq, 3, mc);
                            var txt: u8[>..] = [];
                            if mt[..] == "kchat:text" { json_codec::body_str_def(mc[..], "content", "", txt); }
                            else if mt[..] == "kchat:img" { txt.append("[Image]"); }
                            else if mt[..] == "kchat:file" { txt.append("[File]"); }
                            else if mt[..] == "kchat:merge" { txt.append("[Chat History]"); }
                            else { txt.append("[Message]"); }
                            var line: u8[>..] = [];
                            format(line, sname[..], ": ", if txt.len > 48 { txt[..48] } else { txt[..] });
                            if pcount > 0 { previews.push(','); }
                            json::format_string(previews, line[..]);
                            pcount += 1;
                        }
                        kboot_orm::sqlite_finalize(stq);
                    }
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        previews.push(']');
        var mcontent: u8[>..] = [];
        mcontent.push('{');
        json_codec::jb_str(mcontent, "title", if title.len > 64 { title[..64] } else { title[..] }, false);
        json_codec::jb_i64(mcontent, "count", valid_count, true);
        json_codec::jb_raw(mcontent, "preview", previews[..], true);
        mcontent.push('}');
        var recips: u8[>..] = [];
        var sres = types::SentMsgResult { .. };
        if !chat_repo::send_message(db, appkey, me, tid[..], ct, types::MSG_MERGE, mcontent[..], 0, "", "", "", recips, sres) {
            http_envelope::err_json(resp, 500, 12001, "merge forward failed");
            return;
        }
        pos = 0;
        while pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let smid = mids_nl[pos..end];
            if smid.len > 0 {
                let sti, ei = kboot_orm::db_prepare(db,
                    "INSERT INTO merged_msgs(app_key, parent_msg_id, msg_id, msg_time, sender_id, target_id, channel_type, msg_type, msg_content) SELECT app_key, ?, msg_id, msg_time, sender_id, target_id, channel_type, msg_type, msg_content FROM messages WHERE app_key=? AND msg_id=? LIMIT 1");
                if ei.is_ok() {
                    let _ = kboot_orm::sqlite_bind_text(sti, 1, sres.msg_id[..]);
                    let _ = kboot_orm::sqlite_bind_text(sti, 2, appkey);
                    let _ = kboot_orm::sqlite_bind_text(sti, 3, smid);
                    let _ = kboot_orm::sqlite_step(sti);
                    kboot_orm::sqlite_finalize(sti);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        let _ = messaging_service::deliver_push(hub, db, appkey, sres.msg_id[..], recips[..]);
        var out: u8[>..] = [];
        out.push('{');
        json_codec::jb_str(out, "msg_id", sres.msg_id[..], false);
        json_codec::jb_i64(out, "msg_time", sres.msg_time, true);
        json_codec::jb_i64(out, "msg_seq", sres.msg_seq, true);
        out.push('}');
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/messages/recall" {
        var mid: u8[>..] = [];
        if !json_codec::body_str(body, "msg_id", mid) || !chat_repo::update_own_message(db, appkey, me, mid[..], true, "") {
            http_envelope::err_json(resp, 200, 12001, "cannot recall message");
            return;
        }
        ws_hub::push_update(hub, db, appkey, mid[..]);
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/messages/del" {
        var mids_nl: u8[>..] = []; json_codec::body_obj_field_array_nl(body, "msgs", "msg_id", mids_nl);
        var pos: i64 = 0;
        while pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 && !chat_repo::hide_message(db, appkey, me, mid) {
                http_envelope::err_json(resp, 200, 12001, "cannot remove message");
                return;
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/setgrpannouncement" || sub == "/groups/getgrpannouncement" {
        if sub == "/groups/getgrpannouncement" {
            var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
            if chat_repo::group_role(db, appkey, gid[..], me) < 0 {
                http_envelope::err_json(resp, 200, 13001, "group permission denied");
                return;
            }
            var g = types::GroupRecord { .. };
            let _ = chat_repo::find_group(db, appkey, gid[..], g);
            var out: u8[>..] = [];
            out.push('{');
            json_codec::jb_str(out, "group_id", gid[..], false);
            json_codec::jb_i64(out, "my_role", chat_repo::group_role(db, appkey, gid[..], me), true);
            json_codec::jb_i64(out, "is_mute", g.is_mute, true);
            json_codec::jb_str(out, "content", g.announcement[..], true);
            out.push('}');
            http_envelope::ok_json(resp, out[..]);
            return;
        }
        var gid: u8[>..] = []; var content: u8[>..] = [];
        let _ = json_codec::body_str(body, "group_id", gid);
        if chat_repo::group_role(db, appkey, gid[..], me) < 1 {
            http_envelope::err_json(resp, 200, 13001, "group permission denied");
            return;
        }
        json_codec::body_str_def(body, "content", "", content);
        if content.len > 512 {
            http_envelope::err_json(resp, 400, 13001, "announcement too long (max 512 bytes)");
            return;
        }
        let st, e = kboot_orm::db_prepare(db, "UPDATE groups SET announcement = ?, updated_time = ? WHERE app_key = ? AND group_id = ? AND EXISTS (SELECT 1 FROM group_members m WHERE m.app_key=groups.app_key AND m.group_id=groups.group_id AND m.member_id=? AND m.role>=1) RETURNING group_id");
        if !e.is_ok() {
            http_envelope::err_json(resp, 200, 13001, "notice unavailable");
            return;
        }
        defer kboot_orm::sqlite_finalize(st);
        let _ = kboot_orm::sqlite_bind_text(st, 1, content[..]);
        let _ = kboot_orm::sqlite_bind_int(st, 2, now);
        let _ = kboot_orm::sqlite_bind_text(st, 3, appkey);
        let _ = kboot_orm::sqlite_bind_text(st, 4, gid[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 5, me);
        if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE {
            http_envelope::err_json(resp, 200, 13001, "notice not saved");
            return;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "announcement");
        ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, if content.len > 0 { "announcement_updated" } else { "announcement_cleared" }, "", if content.len > 80 { content[..80] } else { content[..] });
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/management/setmute" {
        var gid: u8[>..] = []; let _ = json_codec::body_str(body, "group_id", gid);
        if chat_repo::group_role(db, appkey, gid[..], me) < 1 {
            http_envelope::err_json(resp, 200, 13001, "group permission denied");
            return;
        }
        let is_mute = json_codec::body_i64(body, "is_mute", 0);
        let st, e = kboot_orm::db_prepare(db, "UPDATE groups SET is_mute=?,updated_time=? WHERE app_key=? AND group_id=? AND EXISTS (SELECT 1 FROM group_members m WHERE m.app_key=groups.app_key AND m.group_id=groups.group_id AND m.member_id=? AND m.role>=1) RETURNING group_id");
        if !e.is_ok() { http_envelope::err_json(resp, 200, 13001, "group unavailable"); return; }
        defer kboot_orm::sqlite_finalize(st);
        let _ = kboot_orm::sqlite_bind_int(st, 1, is_mute);
        let _ = kboot_orm::sqlite_bind_int(st, 2, now);
        let _ = kboot_orm::sqlite_bind_text(st, 3, appkey);
        let _ = kboot_orm::sqlite_bind_text(st, 4, gid[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 5, me);
        if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE {
            http_envelope::err_json(resp, 200, 13001, "mute not saved");
            return;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "mute");
        ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, if is_mute != 0 { "group_muted" } else { "group_unmuted" }, "", "");
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/management/administrators/add" || sub == "/groups/management/administrators/del" {
        var gid: u8[>..] = []; let _ = json_codec::body_str(body, "group_id", gid);
        if chat_repo::group_role(db, appkey, gid[..], me) < 2 {
            http_envelope::err_json(resp, 200, 13001, "group permission denied");
            return;
        }
        var mids_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "admin_ids", mids_nl);
        let role: i64 = if ends_with(sub, "/add") { 1 } else { 0 };
        var pos: i64 = 0;
        while gid.len > 0 && pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 {
                let st, e = kboot_orm::db_prepare(db, "UPDATE group_members SET role = ?, updated_time = ? WHERE app_key = ? AND group_id = ? AND member_id = ? AND role < 2 RETURNING member_id");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_int(st, 1, role); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                    let _ = kboot_orm::sqlite_bind_text(st, 3, appkey); let _ = kboot_orm::sqlite_bind_text(st, 4, gid[..]);
                    let _ = kboot_orm::sqlite_bind_text(st, 5, mid);
                    let updated = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
                    kboot_orm::sqlite_finalize(st);
                    if !updated { http_envelope::err_json(resp, 200, 13001, "role not saved"); return; }
                    ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, if role == 1 { "admin_added" } else { "admin_removed" }, mid, "");
                } else {
                    http_envelope::err_json(resp, 200, 13001, "role unavailable");
                    return;
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        ws_hub::push_group_changed(hub, db, appkey, gid[..], "admin");
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/users/updpass" {
        http_envelope::err_json(resp, 403, 18020, "wallet login required: passwords disabled");
        return;
    }

    if sub == "/converconfs/get" || sub == "/converconfs/set" {
        if sub == "/converconfs/set" {
            if body.len > 16384 {
                http_envelope::err_json(resp, 400, 18001, "config payload too large");
                return;
            }
            var tid: u8[>..] = []; let _ = json_codec::body_str(body, "target_id", tid);
            let ctype = json_codec::body_i64(body, "channel_type", 1);
            if tid.len > 0 {
                let st, e = kboot_orm::db_prepare(db, "INSERT INTO conver_confs(app_key, user_id, target_id, channel_type, conf_json, updated_time) VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, user_id, target_id, channel_type) DO UPDATE SET conf_json = excluded.conf_json, updated_time = excluded.updated_time");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, me);
                    let _ = kboot_orm::sqlite_bind_text(st, 3, tid[..]); let _ = kboot_orm::sqlite_bind_int(st, 4, ctype);
                    let _ = kboot_orm::sqlite_bind_text(st, 5, body); let _ = kboot_orm::sqlite_bind_int(st, 6, now);
                    let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
            }
            http_envelope::ok_null(resp);
            return;
        }
        var tid: u8[>..] = []; let _ = kboot_http::req_query(req, "target_id", tid);
        var ctype_s: u8[>..] = []; let has_ct = kboot_http::req_query(req, "channel_type", ctype_s) && ctype_s.len > 0;
        let sql_cc = if has_ct {
            "SELECT conf_json FROM conver_confs WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ? LIMIT 1"
        } else {
            "SELECT conf_json FROM conver_confs WHERE app_key = ? AND user_id = ? AND target_id = ? LIMIT 1"
        };
        let st, e = kboot_orm::db_prepare(db, sql_cc);
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, me);
            let _ = kboot_orm::sqlite_bind_text(st, 3, tid[..]);
            if has_ct { let _ = kboot_orm::sqlite_bind_int(st, 4, if ctype_s[..] == "2" { 2 } else { 1 }); }
            if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                var cj: u8[>..] = []; chat_repo::col_str(st, 0, cj);
                kboot_orm::sqlite_finalize(st);
                http_envelope::ok_json(resp, cj[..]);
                return;
            }
            kboot_orm::sqlite_finalize(st);
        }
        http_envelope::ok_json(resp, "{}");
        return;
    }

    if sub == "/feedbacks/add" {
        var content: u8[>..] = []; json_codec::body_str_def(body, "content", "", content);
        let clean = trim(content[..]);
        if clean.len == 0 || clean.len > 2000 {
            http_envelope::err_json(resp, 400, 18001, "feedback content required (max 2000 bytes)");
            return;
        }
        let st, e = kboot_orm::db_prepare(db, "INSERT INTO feedbacks(app_key, user_id, content, created_time) VALUES(?, ?, ?, ?)");
        if !e.is_ok() { http_envelope::err_json(resp, 500, 18000, "db error"); return; }
        let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, me);
        let _ = kboot_orm::sqlite_bind_text(st, 3, clean); let _ = kboot_orm::sqlite_bind_int(st, 4, now);
        let rc = kboot_orm::sqlite_step(st);
        kboot_orm::sqlite_finalize(st);
        if rc != kboot_orm::SQLITE_DONE { http_envelope::err_json(resp, 500, 18000, "db error"); return; }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/applications/list" {
        var out: u8[>..] = [];
        if !directory_cache::load(hub.cache,db,appkey,me,"applications","",out) {
            http_envelope::err_json(resp,200,14001,"application list unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/attachments" && req.method[..] == "POST" {
        var key: u8[>..] = [];
        if !chat_repo::store_attachment(appkey, me, body, key) {
            http_envelope::err_json(resp, 400, 15000, "attachment unavailable");
            return;
        }
        var result: u8[>..] = [];
        result.push('{');
        json_codec::jb_str(result, "key", key[..], false);
        result.push('}');
        http_envelope::ok_json(resp, result[..]);
        return;
    }
    if sub == "/attachments" && req.method[..] == "GET" {
        var mid: u8[>..] = [];
        var bytes: u8[>..] = [];
        var mode: u8[>..] = [];
        let preview = kboot_http::req_query(req,"preview",mode) && mode[..] == "1";
        if !kboot_http::req_query(req, "msg_id", mid) ||
           !chat_repo::load_latest_msg_down_pb(db, appkey, me, mid[..], bytes, true, preview) {
            kboot_http::resp_empty(resp, 404);
            return;
        }
        kboot_http::resp_bytes(resp, 200, "application/octet-stream", bytes[..]);
        kboot_http::resp_set_header(resp, "Cache-Control", "private, no-store");
        return;
    }
    if sub == "/file_cred" {
        var fid: u8[>..] = []; id_gen::rand_alnum(16, fid);
        var out: u8[>..] = [];
        out.push('{');
        json_codec::jb_str(out, "oss_type", "local", false);
        json_codec::jb_str(out, "upload_url", str("/kchat/files/upload?id=", fid[..]), true);
        json_codec::jb_str(out, "download_url", str("/kchat/files/", fid[..]), true);
        out.push('}');
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/bots/list" {
        var out: u8[>..] = [];
        ext_repo::list_bots_json(db, appkey, out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/plugins/list" {
        var out: u8[>..] = [];
        ext_repo::list_plugins_json(db, appkey, out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/plugins/bind" {
        var pid: u8[>..] = []; var cid: u8[>..] = [];
        let _ = json_codec::body_str(body, "plugin_id", pid);
        let _ = json_codec::body_str(body, "channel_id", cid);
        let ctype = json_codec::body_i64(body, "channel_type", 2) as! i32;
        let en = json_codec::body_bool(body, "enabled", true);
        if pid.len == 0 || cid.len == 0 {
            http_envelope::err_json(resp, 400, 10007, "plugin_id and channel_id required");
            return;
        }
        let _ = ext_repo::set_plugin_binding(db, appkey, pid[..], cid[..], ctype, en);
        http_envelope::ok_null(resp);
        return;
    }

    if starts_with(sub, "/groups/my") || starts_with(sub, "/groups/grp") {
        http_envelope::ok_json(resp, "{\"items\":[]}");
        return;
    }

    http_envelope::err_json(resp, 404, 10000, "not found");
}

// kboot-http's canonical static-file check currently compares Windows paths
// containing `\\` with a `/` separator.  The authenticated file id has already
// been validated and looked up in `local_files`, so read that same file directly
// on Windows while retaining kboot-http's canonical helper on POSIX hosts.
fn serve_local_file_windows(rel: const u8[:], resp: kboot_http::Response&) -> bool {
    var host: u8[>..] = [];
    if !host_os(host) || host[..] != "windows" || rel.len == 0 { return false; }
    var path: u8[>..] = [];
    format(path, "data/files/", rel);
    var bytes: u8[>..] = [];
    if !read_file(path[..], bytes) { return false; }
    kboot_http::resp_bytes(resp, 200, "application/octet-stream", bytes[..]);
    kboot_http::resp_set_header(resp, "Cache-Control", "private, max-age=3600");
    return true;
}

fn dispatch(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&, ws_port: i32,
            req: const kboot_http::Request&, resp: kboot_http::Response&) {
    http_envelope::cors_headers(req, resp);
    if req.method[..] == "OPTIONS" {
        kboot_http::resp_empty(resp, 204);
        return;
    }
    let p = req.path[..];
    if p == "/kchat/ws" || p == "/kchat/ws/bot" {
        if !kboot_realtime::ws_upgrade_request(req, resp) {
            kboot_http::resp_text(resp, 400, "websocket upgrade required");
            return;
        }
        ws_hub::register_connection(hub, req.sock);
        return;
    }
    if p == "/health" || p == "/healthz" {
        kboot_http::resp_json(resp, 200, "{\"status\":\"ok\",\"service\":\"kchat-connect\"}");
        return;
    }
    if p == "/version" {
        kboot_http::resp_json(resp, 200, "{\"service\":\"kchat\",\"version\":\"0.2.26\"}");
        return;
    }
    if p == "/metrics" {
        var out: u8[>..] = [];
        format(out, "{\"active_connections\":", ws_hub::active_count(hub), ",\"total_connections\":", hub.total_conn, ",\"total_messages\":", hub.total_msgs, "}");
        kboot_http::resp_json(resp, 200, out[..]);
        return;
    }
    if starts_with(p, "/kchat/nav/") {
        nav_gateway::dispatch(db, ws_port, req, resp);
        return;
    }
    if starts_with(p, "/kchat/files/upload") && req.method[..] == "POST" {
        let appkey = http_envelope::header_app(req);
        let auth = trim(kboot_http::req_header(req, "Authorization"));
        var app = types::AppInfo { .. };
        var me_buf: u8[>..] = [];
        var f_sid: u8[>..] = [];
        if appkey.len == 0 || auth.len == 0 || !chat_repo::find_app_by_key(db, appkey, app) ||
           !auth_service::verify_user_session(db, auth, appkey, app.app_secure_key[..], me_buf, f_sid) {
            http_envelope::err_json(resp, 401, 18004, "not login");
            return;
        }
        if chat_repo::is_user_banned(db, appkey, me_buf[..]) {
            http_envelope::err_json(resp, 403, 11010, "user banned");
            return;
        }
        if req.body.len == 0 || req.body.len > 8388608 {
            http_envelope::err_json(resp, 400, 15002, "file size must be 1B..8MB");
            return;
        }
        var fid: u8[>..] = [];
        if !kboot_http::req_query(req, "id", fid) || fid.len == 0 { id_gen::rand_alnum(16, fid); }
        if fid.len > 64 || find(fid[..], "/") >= 0 || find(fid[..], "\\") >= 0 || find(fid[..], "..") >= 0 {
            http_envelope::err_json(resp, 400, 15001, "invalid file id");
            return;
        }
        var fpath: u8[>..] = []; format(fpath, "data/files/", fid[..]);
        if !kfs_store::using_kfs() && stat_kind(fpath[..], false) != 0 {
            http_envelope::err_json(resp, 409, 15003, "file already exists");
            return;
        }
        let stored = if kfs_store::using_kfs() { kfs_store::put_file(appkey, me_buf[..], fid[..], req.body[..]) }
                     else if kfs_store::enabled() { let _ = make_dir_all("data/files"); write_file(fpath[..], req.body[..]) }
                     else { false };
        if stored {
            let stf, ef = kboot_orm::db_prepare(db,
                "INSERT INTO local_files(file_id, app_key, uploader_id, size_bytes, created_time) VALUES(?, ?, ?, ?, ?) ON CONFLICT DO NOTHING");
            if ef.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(stf, 1, fid[..]);
                let _ = kboot_orm::sqlite_bind_text(stf, 2, appkey);
                let _ = kboot_orm::sqlite_bind_text(stf, 3, me_buf[..]);
                let _ = kboot_orm::sqlite_bind_int(stf, 4, req.body.len);
                let _ = kboot_orm::sqlite_bind_int(stf, 5, kboot_ddd::now_ms());
                let _ = kboot_orm::sqlite_step(stf);
                kboot_orm::sqlite_finalize(stf);
            }
            var out: u8[>..] = [];
            out.push('{');
            json_codec::jb_str(out, "file_id", fid[..], false);
            json_codec::jb_str(out, "url", str("/kchat/files/", fid[..]), true);
            json_codec::jb_i64(out, "size", req.body.len, true);
            out.push('}');
            http_envelope::ok_json(resp, out[..]);
        } else {
            http_envelope::err_json(resp, 500, 15000, "file write failed");
        }
        return;
    }
    if starts_with(p, "/kchat/files/") && req.method[..] == "GET" {
        let appkey = http_envelope::header_app(req);
        let auth = trim(kboot_http::req_header(req, "Authorization"));
        var app = types::AppInfo { .. };
        var me_buf: u8[>..] = [];
        var f_sid: u8[>..] = [];
        if appkey.len == 0 || auth.len == 0 || !chat_repo::find_app_by_key(db, appkey, app) ||
           !auth_service::verify_user_session(db, auth, appkey, app.app_secure_key[..], me_buf, f_sid) {
            http_envelope::err_json(resp, 401, 18004, "not login");
            return;
        }
        if chat_repo::is_user_banned(db, appkey, me_buf[..]) {
            http_envelope::err_json(resp, 403, 11010, "user banned");
            return;
        }
        let rel = p[13..];
        var allowed = false;
        var uploader: u8[>..] = [];
        let stf, ef = kboot_orm::db_prepare(db, "SELECT app_key, uploader_id FROM local_files WHERE file_id = ? LIMIT 1");
        if ef.is_ok() {
            defer kboot_orm::sqlite_finalize(stf);
            let _ = kboot_orm::sqlite_bind_text(stf, 1, rel);
            if kboot_orm::sqlite_step(stf) == kboot_orm::SQLITE_ROW {
                var owner_ak: u8[>..] = [];
                chat_repo::col_str(stf, 0, owner_ak);
                chat_repo::col_str(stf, 1, uploader);
                allowed = owner_ak[..] == appkey && uploader[..] == me_buf[..];
            }
        }
        var file_bytes: u8[>..] = [];
        let served_kfs = allowed && kfs_store::using_kfs() && kfs_store::get_file(appkey, uploader[..], rel, file_bytes);
        if served_kfs {
            kboot_http::resp_bytes(resp, 200, "application/octet-stream", file_bytes[..]);
            kboot_http::resp_set_header(resp, "Cache-Control", "private, max-age=3600");
        } else if !allowed || !kfs_store::enabled() {
            kboot_http::resp_empty(resp, 404);
        } else if kfs_store::using_kfs() {
            kboot_http::resp_empty(resp, 404);
        } else if !serve_local_file_windows(rel, resp) &&
                  !kboot_http::serve_static_file(req, resp, "data/files", rel, "private, max-age=3600") {
            kboot_http::resp_empty(resp, 404);
        }
        return;
    }
    if starts_with(p, "/kchat/internal/") {
        handle_internal(hub, db, req, resp);
        return;
    }
    if starts_with(p, "/kchat/v1/") {
        dispatch_client_api(hub, db, req, resp);
        return;
    }
    http_envelope::err_json(resp, 404, 10000, "not found");
}
