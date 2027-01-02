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
import server.interfaces.wallet_console;
import server.interfaces.web_console;
import server.infrastructure.id_gen;
import server.infrastructure.chat_repo;
import server.infrastructure.message_page;
import server.infrastructure.api_repo;
import server.infrastructure.directory_cache;
import server.infrastructure.ext_repo;
import server.infrastructure.ws_hub;
import server.infrastructure.update_proxy;
import server.infrastructure.kfs_store;
import server.domain.file_upload;
import server.domain.push_delivery;
import server.infrastructure.push_tokens;
import server.infrastructure.fcm;
import server.infrastructure.file_repo;
import server.application.auth_service;
import server.application.qr_login_service;
import server.application.wallet_login_service;
import server.domain.wallet_login;
import server.domain.admin_policy;
import server.application.admission_service;
import server.application.pay_service;
import server.domain.crypto_pay;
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

var QR_RATE_BUCKETS: RateBucket[1024] = [RateBucket { .. }; 1024];

fn qr_rate_allow(scope: const u8[:], identity: const u8[:], now_ms: i64, window_ms: i64, lim: i32) -> bool {
    if lim <= 0 { return true; }
    var key: u8[>..] = [];
    format(key, scope, ":", identity);
    let h = fnv1a_u64(key[..]);
    let start_slot = (h % 1024) as! i64;
    var empty_slot: i64 = -1;
    var oldest_slot: i64 = start_slot;
    var oldest_ts: i64 = QR_RATE_BUCKETS[start_slot].window_start;
    for off in 1024 {
        let i = (start_slot + off) % 1024;
        if QR_RATE_BUCKETS[i].key_hash == h {
            if now_ms - QR_RATE_BUCKETS[i].window_start >= window_ms {
                QR_RATE_BUCKETS[i].window_start = now_ms;
                QR_RATE_BUCKETS[i].count = 1;
                return true;
            }
            if QR_RATE_BUCKETS[i].count >= lim { return false; }
            QR_RATE_BUCKETS[i].count += 1;
            return true;
        }
        if QR_RATE_BUCKETS[i].key_hash == 0 && empty_slot < 0 { empty_slot = i; }
        if QR_RATE_BUCKETS[i].window_start < oldest_ts {
            oldest_ts = QR_RATE_BUCKETS[i].window_start;
            oldest_slot = i;
        }
    }
    let idx = if empty_slot >= 0 { empty_slot } else { oldest_slot };
    QR_RATE_BUCKETS[idx].key_hash = h;
    QR_RATE_BUCKETS[idx].window_start = now_ms;
    QR_RATE_BUCKETS[idx].count = 1;
    return true;
}

fn emit_wallet_reply(resp: kboot_http::Response&, reply: const wallet_login_service::Reply&) {
    if reply.admission {
        admission_http::deny(resp, reply.code);
        return;
    }
    if reply.code == 0 {
        http_envelope::ok_json(resp, reply.data[..]);
        return;
    }
    http_envelope::err_json(resp, reply.http_status, reply.code, reply.msg[..]);
}

fn emit_qr_reply(resp: kboot_http::Response&, reply: const qr_login_service::Reply&) {
    if reply.code == 0 {
        http_envelope::ok_json(resp, reply.data[..]);
        return;
    }
    http_envelope::err_json(resp, reply.http_status, reply.code, reply.msg[..]);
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

    if p == "/kchat/internal/session-status" {
        var ak: u8[>..] = []; var uid: u8[>..] = []; var sid: u8[>..] = [];
        if !json_codec::body_str(body,"appKey",ak) || !json_codec::body_str(body,"userId",uid) ||
           !json_codec::body_str(body,"sessionId",sid) || sid.len == 0 {
            http_envelope::err_json(resp,400,10007,"missing session");
            return;
        }
        let now = kboot_ddd::now_ms();
        for conn in hub.conns {
            if conn.auth_sid[..] == sid[..] && ws_hub::push_target(conn,ak[..],uid[..],"",now) {
                kboot_http::resp_json(resp,200,"{\"online\":true}");
                return;
            }
        }
        kboot_http::resp_json(resp,200,"{\"online\":false}");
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

var g_ethers_js_cache: u8[>..] = [];
var g_ethers_js_loaded: bool = false;

fn dispatch_client_api(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&,
                req: const kboot_http::Request&, resp: kboot_http::Response&) {
    var rid: u8[>..] = [];
    id_gen::rand_alnum(11, rid);
    kboot_http::resp_set_header(resp, "x-kchat-request-id", rid[..]);

    let p = req.path[..];
    let sub = if p.len > 9 { p[9..] } else { "" };
    let now = kboot_ddd::now_ms();
    let body = req.body[..];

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
        if !g_ethers_js_loaded {
            if read_file("build/wallet/ethers.js", g_ethers_js_cache) || read_file("/app/build/wallet/ethers.js", g_ethers_js_cache) {
                g_ethers_js_loaded = true;
            }
        }
        if !g_ethers_js_loaded || g_ethers_js_cache.len == 0 {
            http_envelope::err_json(resp, 503, 18000, "wallet component unavailable");
            return;
        }
        kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
        kboot_http::resp_set_header(resp, "Cache-Control", "public, max-age=86400");
        kboot_http::resp_bytes(resp, 200, "text/javascript; charset=utf-8", g_ethers_js_cache[..]);
        return;
    }
    if sub == "/auth/wallet/connect" {
        var cid: u8[>..] = [];
        let _ = kboot_http::req_query(req, "id", cid);
        var ak: u8[>..] = [];
        var msg: u8[>..] = [];
        let valid = wallet_login_service::load_connect(db, cid[..], now, ak, msg);
        var lang: u8[>..] = [];
        let _ = kboot_http::req_query(req, "lang", lang);
        let is_zh = lang[..] != "en";
        var html: u8[>..] = [];
        var nonce: u8[>..] = [];
        id_gen::rand_alnum(32, nonce);
        wallet_console::render(cid[..], ak[..], msg[..], valid, is_zh, nonce[..], html, "", "");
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
        var redir: u8[>..] = [];
        var uerr: u8[>..] = [];
        let st_code = update_proxy::resolve_asset_nonblocking(tag, fname, cdir, rel, redir, uerr);
        if st_code == 302 && redir.len > 0 {
            kboot_http::resp_set_header(resp, "Location", redir[..]);
            kboot_http::resp_set_header(resp, "Cache-Control", "no-store");
            kboot_http::resp_empty(resp, 302);
            return;
        }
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

    // ---- Auth: KChat Wallet (EIP-191 personal_sign) ----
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
        var url: u8[>..] = [];
        http_envelope::resolve_public_url(req, app.app_url[..], 9000, url);
        var reply = wallet_login_service::Reply { .. };
        wallet_login_service::create_challenge(db, app, url[..], now, reply);
        emit_wallet_reply(resp, reply);
        return;
    }

    let native_login = sub == "/auth/wallet/device-logins";
    if sub == "/auth/wallet/verify" || native_login {
        kboot_http::resp_set_header(resp, "Cache-Control", "no-store");
        var cid: u8[>..] = [];
        var raw_addr: u8[>..] = [];
        var sig: u8[>..] = [];
        var dev_id: u8[>..] = [];
        var plat: u8[>..] = [];
        var lbl: u8[>..] = [];
        var submitted: u8[>..] = [];
        json_codec::body_str_def(body, "challenge_id", "", cid);
        json_codec::body_str_def(body, "address", "", raw_addr);
        json_codec::body_str_def(body, "signature", "", sig);
        json_codec::body_str_def(body, "device_id", "", dev_id);
        json_codec::body_str_def(body, "platform", "macos", plat);
        json_codec::body_str_def(body, "label", "KChat Desktop", lbl);
        if native_login { let _ = json_codec::body_str(body, "pollSecret", submitted); }
        if native_login && !wallet_login::native_platform(plat[..]) {
            http_envelope::err_json(resp, 400, 18022, "unsupported platform"); return;
        }
        if !rate_limit_allow("wvf", if raw_addr.len > 0 { raw_addr[..] } else { appkey }, now) {
            http_envelope::err_json(resp, 429, 18029, "too many requests");
            return;
        }
        var reply = wallet_login_service::Reply { .. };
        wallet_login_service::verify(db, app, native_login, cid[..], raw_addr[..], sig[..],
                                     submitted[..], dev_id[..], plat[..], lbl[..], now, reply);
        emit_wallet_reply(resp, reply);
        return;
    }

    if sub == "/auth/wallet/poll" {
        kboot_http::resp_set_header(resp, "Cache-Control", "no-store");
        if req.method[..] != "POST" && req.method[..] != "GET" {
            http_envelope::err_json(resp, 405, 10007, "method not allowed");
            return;
        }
        var cid: u8[>..] = [];
        var psec: u8[>..] = [];
        var pdev: u8[>..] = [];
        var plbl: u8[>..] = [];
        var platform: u8[>..] = [];
        if req.method[..] == "POST" {
            json_codec::body_str_def(body, "challenge_id", "", cid);
            json_codec::body_str_def(body, "poll_secret", "", psec);
            json_codec::body_str_def(body, "device_id", "", pdev);
            json_codec::body_str_def(body, "label", "", plbl);
            json_codec::body_str_def(body, "platform", "", platform);
        } else {
            let _ = kboot_http::req_query(req, "id", cid);
            let _ = kboot_http::req_query(req, "secret", psec);
            let _ = kboot_http::req_query(req, "device_id", pdev);
            let _ = kboot_http::req_query(req, "label", plbl);
            let _ = kboot_http::req_query(req, "platform", platform);
        }
        var reply = wallet_login_service::Reply { .. };
        wallet_login_service::poll(db, app, cid[..], psec[..], pdev[..], plbl[..], platform[..], now, reply);
        emit_wallet_reply(resp, reply);
        return;
    }

    if sub == "/auth/qr-login/ticket" {
        if req.method[..] != "POST" {
            http_envelope::err_json(resp, 405, 10007, "method not allowed");
            return;
        }
        if !qr_rate_allow("qrt", req.remote_ip[..], now, 60000, 20) {
            http_envelope::err_json(resp, 429, 18029, "too many requests");
            return;
        }
        var device_name: u8[>..] = [];
        json_codec::body_str_def(body, "device_name", "", device_name);
        var origin: u8[>..] = [];
        http_envelope::resolve_public_url(req, app.app_url[..], 9000, origin);
        var reply = qr_login_service::Reply { .. };
        qr_login_service::create_ticket(db, app, device_name[..], origin[..], now, reply);
        emit_qr_reply(resp, reply);
        return;
    }
    if sub == "/auth/qr-login/poll" {
        if req.method[..] != "POST" {
            http_envelope::err_json(resp, 405, 10007, "method not allowed");
            return;
        }
        var ticket_id: u8[>..] = [];
        var poll_secret: u8[>..] = [];
        json_codec::body_str_def(body, "ticket_id", "", ticket_id);
        json_codec::body_str_def(body, "poll_secret", "", poll_secret);
        let cancel = json_codec::body_bool(body, "cancel", false);
        var poll_key: u8[>..] = [];
        format(poll_key, req.remote_ip[..], ":", ticket_id[..]);
        if !qr_rate_allow("qrp", poll_key[..], now, 1000, 3) {
            http_envelope::err_json(resp, 429, 18029, "too many requests");
            return;
        }
        var reply = qr_login_service::Reply { .. };
        qr_login_service::poll_ticket(db, app, ticket_id[..], poll_secret[..], cancel, now, reply);
        emit_qr_reply(resp, reply);
        return;
    }

    // Password/SMS/email/QR auth disabled: KChat Wallet sign-in is required.
    if sub == "/register" || sub == "/login" || sub == "/sms_login" || sub == "/sms/login" || sub == "/email/login" ||
       sub == "/sms/send" || sub == "/email/send" || sub == "/login/qrcode" || sub == "/login/qrcode/check" {
        http_envelope::err_json(resp, 403, 18020, "wallet login required: use KChat Wallet");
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

    if sub == "/auth/qr-login/scan" || sub == "/auth/qr-login/authorize" || sub == "/auth/qr-login/cancel" {
        if req.method[..] != "POST" {
            http_envelope::err_json(resp, 405, 10007, "method not allowed");
            return;
        }
        if !qr_rate_allow("qrm", me, now, 60000, 30) {
            http_envelope::err_json(resp, 429, 18029, "too many requests");
            return;
        }
        var ticket_id: u8[>..] = [];
        json_codec::body_str_def(body, "ticket_id", "", ticket_id);
        var reply = qr_login_service::Reply { .. };
        if sub == "/auth/qr-login/scan" {
            qr_login_service::scan_ticket(db, appkey, me, ticket_id[..], now, reply);
        } else if sub == "/auth/qr-login/authorize" {
            qr_login_service::authorize_ticket(db, appkey, me, cur_sid[..], ticket_id[..], now, reply);
        } else {
            qr_login_service::cancel_ticket(db, appkey, me, ticket_id[..], now, reply);
        }
        emit_qr_reply(resp, reply);
        return;
    }

    if starts_with(sub, "/pay/") {
        var preply = pay_service::Reply { .. };
        if sub == "/pay/wallet" {
            if req.method[..] != "GET" { http_envelope::err_json(resp, 405, 10007, "method not allowed"); return; }
            var wetag: u8[>..] = [];
            pay_service::get_wallet_etag(db, appkey, me, now, wetag, preply);
            if preply.http_status == 200 && wetag.len > 0 {
                kboot_http::resp_set_header(resp, "ETag", wetag[..]);
                kboot_http::resp_set_header(resp, "Cache-Control", "private, max-age=5");
                if trim(kboot_http::req_header(req, "If-None-Match")) == wetag[..] {
                    kboot_http::resp_empty(resp, 304);
                    return;
                }
            }
        } else if sub == "/pay/faucet" {
            if req.method[..] != "POST" { http_envelope::err_json(resp, 405, 10007, "method not allowed"); return; }
            var acode: u8[>..] = [];
            json_codec::body_str_def(body, "asset", "USDT", acode);
            let aid = server_pay::parse_asset(acode[..]);
            let amt = json_codec::body_i64(body, "amount_minor", 0);
            pay_service::faucet(db, appkey, me, aid, amt, now, preply);
        } else if sub == "/pay/transfers" {
            if req.method[..] != "POST" { http_envelope::err_json(resp, 405, 10007, "method not allowed"); return; }
            var rec_id: u8[>..] = [];
            var acode: u8[>..] = [];
            var memo: u8[>..] = [];
            var ctx_id: u8[>..] = [];
            var nonce: u8[>..] = [];
            var sig: u8[>..] = [];
            json_codec::body_str_def(body, "recipient_id", "", rec_id);
            json_codec::body_str_def(body, "asset", "USDT", acode);
            json_codec::body_str_def(body, "memo", "", memo);
            json_codec::body_str_def(body, "client_tx_id", "", ctx_id);
            json_codec::body_str_def(body, "nonce", "", nonce);
            json_codec::body_str_def(body, "signature", "", sig);
            let aid = server_pay::parse_asset(acode[..]);
            let amt = json_codec::body_i64(body, "amount_minor", 0);
            let ttl = json_codec::body_i64(body, "ttl_ms", 0);
            pay_service::create_transfer(hub, db, appkey, me, rec_id[..], aid, amt, memo[..], ctx_id[..], nonce[..], sig[..], ttl, now, preply);
        } else if starts_with(sub, "/pay/transfers/") {
            let tail = sub[15..];
            let sl = find(tail, "/");
            if sl < 0 {
                if req.method[..] != "GET" { http_envelope::err_json(resp, 405, 10007, "method not allowed"); return; }
                pay_service::get_transfer(db, appkey, me, tail, preply);
            } else {
                let tid = tail[..sl];
                let op = tail[sl + 1..];
                if req.method[..] != "POST" { http_envelope::err_json(resp, 405, 10007, "method not allowed"); return; }
                if op == "accept" { pay_service::settle_transfer(hub, db, appkey, tid, me, true, now, preply); }
                else if op == "decline" { pay_service::settle_transfer(hub, db, appkey, tid, me, false, now, preply); }
                else { http_envelope::err_json(resp, 404, 10007, "unknown transfer action"); return; }
            }
        } else if sub == "/pay/red-packets" {
            if req.method[..] != "POST" { http_envelope::err_json(resp, 405, 10007, "method not allowed"); return; }
            var tid: u8[>..] = [];
            var acode: u8[>..] = [];
            var greet: u8[>..] = [];
            var ctx_id: u8[>..] = [];
            var nonce: u8[>..] = [];
            var sig: u8[>..] = [];
            json_codec::body_str_def(body, "target_id", "", tid);
            json_codec::body_str_def(body, "asset", "USDT", acode);
            json_codec::body_str_def(body, "greeting", "", greet);
            json_codec::body_str_def(body, "client_tx_id", "", ctx_id);
            json_codec::body_str_def(body, "nonce", "", nonce);
            json_codec::body_str_def(body, "signature", "", sig);
            let ch = json_codec::body_i64(body, "channel_type", 1) as! i32;
            let kind = json_codec::body_i64(body, "kind", 0) as! i32;
            let aid = server_pay::parse_asset(acode[..]);
            let amt = json_codec::body_i64(body, "total_minor", 0);
            let cnt = json_codec::body_i64(body, "total_count", 1);
            let ttl = json_codec::body_i64(body, "ttl_ms", 0);
            pay_service::create_red_packet(hub, db, appkey, me, tid[..], ch, kind, aid, amt, cnt, greet[..], ctx_id[..], nonce[..], sig[..], ttl, now, preply);
        } else if starts_with(sub, "/pay/red-packets/") {
            let tail = sub[17..];
            let sl = find(tail, "/");
            if sl < 0 {
                if req.method[..] != "GET" { http_envelope::err_json(resp, 405, 10007, "method not allowed"); return; }
                pay_service::get_red_packet(db, appkey, me, tail, preply);
            } else {
                let pid = tail[..sl];
                let op = tail[sl + 1..];
                if req.method[..] != "POST" || op != "claim" { http_envelope::err_json(resp, 405, 10007, "method not allowed"); return; }
                pay_service::claim_red_packet(hub, db, appkey, pid, me, now, preply);
            }
        } else if sub == "/pay/sweep" {
            if req.method[..] != "POST" { http_envelope::err_json(resp, 405, 10007, "method not allowed"); return; }
            let n = pay_service::sweep_expired_for_app(hub, db, appkey, now);
            let d = str("{\"refunded\":", n, "}");
            http_envelope::ok_json(resp, d[..]);
            return;
        } else {
            http_envelope::err_json(resp, 404, 10007, "unknown pay route");
            return;
        }
        if preply.http_status == 200 {
            http_envelope::ok_json(resp, preply.data_json[..]);
        } else {
            http_envelope::err_json(resp, preply.http_status, preply.code, preply.msg[..]);
        }
        return;
    }

    if sub == "/push-tokens" {
        if req.method[..] == "DELETE" {
            if !push_tokens::unbind(db,appkey,me,cur_sid[..]) {
                http_envelope::err_json(resp,503,18000,"push token removal unavailable");
                return;
            }
        } else if req.method[..] == "POST" {
            var provider: u8[>..] = []; var platform: u8[>..] = []; var device_token: u8[>..] = [];
            if !json_codec::body_str(body,"provider",provider) || provider[..] != "fcm" ||
               !json_codec::body_str(body,"platform",platform) || (platform[..] != "android" && platform[..] != "ios") ||
               !json_codec::body_str(body,"token",device_token) || !push_delivery::valid_token(device_token[..]) {
                http_envelope::err_json(resp,400,10007,"invalid push registration");
                return;
            }
            var registered: u8[>..] = [];
            if !fcm::enabled() || !push_tokens::register(db,appkey,me,cur_sid[..],platform[..],device_token[..],registered) {
                http_envelope::err_json(resp,503,18000,"push registration unavailable");
                return;
            }
            let data = str("{\"registrationId\":\"",registered[..],"\"}");
            http_envelope::ok_json(resp,data[..]);
            return;
        } else {
            http_envelope::err_json(resp,405,10007,"method not allowed");
            return;
        }
        http_envelope::ok_null(resp);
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
        var peers_nl: u8[>..] = [];
        api_repo::contact_circle_nl(db, appkey, me, peers_nl);
        var peer_pos: i64 = 0;
        while peer_pos < peers_nl.len {
            let nl = find(peers_nl[peer_pos..], "\n");
            let end = if nl < 0 { peers_nl.len } else { peer_pos + nl };
            let peer = peers_nl[peer_pos..end];
            if peer.len > 0 { let _ = ws_hub::push_down_msg(hub, appkey, peer, "", "", "contacts_changed"); }
            if nl < 0 { break; }
            peer_pos = end + 1;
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
        push_tokens::clear_revoked(db,appkey,me);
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
        push_tokens::clear_revoked(db,appkey,me);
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
                    var sname: u8[>..] = []; var mt: u8[>..] = []; var mc: u8[>..] = [];
                    if api_repo::load_merge_preview(db, appkey, smid, sname, mt, mc) {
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
                api_repo::insert_merged_msg(db, appkey, sres.msg_id[..], smid);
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

    if sub == "/groups/setgrpannouncement" || sub == "/groups/getgrpannouncement" {
        if sub == "/groups/getgrpannouncement" {
            var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
            let my_role = chat_repo::group_role(db, appkey, gid[..], me);
            if my_role < 0 {
                http_envelope::err_json(resp, 200, 13001, "group permission denied");
                return;
            }
            var g = types::GroupRecord { .. };
            let _ = chat_repo::find_group(db, appkey, gid[..], g);
            var out: u8[>..] = [];
            out.push('{');
            json_codec::jb_str(out, "group_id", gid[..], false);
            json_codec::jb_i64(out, "my_role", my_role, true);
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
        let saved = api_repo::set_group_announcement(db, appkey, gid[..], me, content[..], now);
        if saved < 0 { http_envelope::err_json(resp, 200, 13001, "notice unavailable"); return; }
        if saved == 0 { http_envelope::err_json(resp, 200, 13001, "notice not saved"); return; }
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
        let saved = api_repo::set_group_mute_by_admin(db, appkey, gid[..], me, is_mute, now);
        if saved < 0 { http_envelope::err_json(resp, 200, 13001, "group unavailable"); return; }
        if saved == 0 { http_envelope::err_json(resp, 200, 13001, "mute not saved"); return; }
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
                let updated = api_repo::set_member_role(db, appkey, gid[..], mid, role, now);
                if updated < 0 { http_envelope::err_json(resp, 200, 13001, "role unavailable"); return; }
                if updated == 0 { http_envelope::err_json(resp, 200, 13001, "role not saved"); return; }
                ws_hub::emit_group_sys(hub, db, appkey, gid[..], me, if role == 1 { "admin_added" } else { "admin_removed" }, mid, "");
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

    if sub == "/feedbacks/add" {
        var content: u8[>..] = []; json_codec::body_str_def(body, "content", "", content);
        let clean = trim(content[..]);
        if clean.len == 0 || clean.len > 2000 {
            http_envelope::err_json(resp, 400, 18001, "feedback content required (max 2000 bytes)");
            return;
        }
        if !api_repo::add_feedback(db, appkey, me, clean, now) { http_envelope::err_json(resp, 500, 18000, "db error"); return; }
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

    if starts_with(sub, "/web/") {
        if sub == "/web/portrait" && req.method[..] == "GET" {
            var uid: u8[>..] = [];
            var pref: u8[>..] = [];
            var grp: u8[>..] = [];
            let _ = kboot_http::req_query(req, "uid", uid);
            let _ = kboot_http::req_query(req, "ref", pref);
            let _ = kboot_http::req_query(req, "group", grp);
            if uid.len == 0 || !starts_with(pref[..], "portrait:") {
                kboot_http::resp_empty(resp, 404);
                return;
            }
            var scope: u8[>..] = [];
            if grp[..] == "1" {
                format(scope, "grp:", uid[..]);
            } else {
                scope.append(uid[..]);
            }
            var pixels: u8[>..] = [];
            if !chat_repo::portrait_data(appkey, scope[..], pref[..], pixels) {
                kboot_http::resp_empty(resp, 404);
                return;
            }
            kboot_http::resp_set_header(resp, "Cache-Control", "private, max-age=86400");
            kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
            kboot_http::resp_bytes(resp, 200, "application/octet-stream", pixels[..]);
            return;
        }
        if sub == "/web/conversations" && req.method[..] == "GET" {
            var out: u8[>..] = [];
            message_page::query_conversations_json(db, appkey, me, 50, out);
            http_envelope::ok_json(resp, out[..]);
            return;
        }
        if sub == "/web/conversations/prefs" && req.method[..] == "POST" {
            var tid: u8[>..] = [];
            json_codec::body_str_def(body, "target_id", "", tid);
            let ch = json_codec::body_i64(body, "channel_type", 1) as! i32;
            if tid.len == 0 || (ch != 1 && ch != 2) {
                http_envelope::err_json(resp, 400, 10007, "target_id required");
                return;
            }
            let top_v = json_codec::body_i64(body, "is_top", -1);
            let mute_v = json_codec::body_i64(body, "is_muted", -1);
            if top_v == 0 || top_v == 1 {
                api_repo::set_conver_top(db, appkey, me, tid[..], ch, top_v, now);
                ws_hub::push_conv_sync(hub, appkey, me, "", tid[..], ch, "top_convers", top_v);
            }
            if mute_v == 0 || mute_v == 1 {
                api_repo::set_conver_undisturb(db, appkey, me, tid[..], ch, mute_v, now);
                ws_hub::push_conv_sync(hub, appkey, me, "", tid[..], ch, "undisturb", mute_v);
            }
            http_envelope::ok_null(resp);
            return;
        }
        if sub == "/web/messages" && req.method[..] == "GET" {
            var tid: u8[>..] = [];
            var cts: u8[>..] = [];
            var lims: u8[>..] = [];
            var clru: u8[>..] = [];
            var bseqs: u8[>..] = [];
            let _ = kboot_http::req_query(req, "target_id", tid);
            let _ = kboot_http::req_query(req, "channel_type", cts);
            let _ = kboot_http::req_query(req, "limit", lims);
            let _ = kboot_http::req_query(req, "clear_unread", clru);
            let _ = kboot_http::req_query(req, "before_seq", bseqs);
            let ch = json_codec::parse_i64_or(cts[..], 1) as! i32;
            let lim = json_codec::parse_i64_or(lims[..], 50) as! i32;
            let bseq = json_codec::parse_i64_or(bseqs[..], 0);
            if tid.len == 0 || (ch != 1 && ch != 2) {
                http_envelope::err_json(resp, 400, 10007, "target_id required");
                return;
            }
            if ch == 2 && !chat_repo::is_member(db, appkey, tid[..], me) {
                http_envelope::err_json(resp, 403, 13001, "not group member");
                return;
            }
            if clru[..] == "1" {
                api_repo::clear_conver_unread(db, appkey, me, tid[..], ch, now);
                ws_hub::push_conv_sync(hub, appkey, me, "", tid[..], ch, "clear_unread", 0);
            }
            var out: u8[>..] = [];
            message_page::query_messages_json(db, appkey, me, tid[..], ch, lim, out, bseq);
            http_envelope::ok_json(resp, out[..]);
            return;
        }
        if sub == "/web/messages/send" && req.method[..] == "POST" {
            var tid: u8[>..] = [];
            var text: u8[>..] = [];
            var mtype_in: u8[>..] = [];
            var raw_c: u8[>..] = [];
            json_codec::body_str_def(body, "target_id", "", tid);
            json_codec::body_str_def(body, "content", "", text);
            json_codec::body_str_def(body, "msg_type", "kchat:text", mtype_in);
            json_codec::body_str_def(body, "msg_content", "", raw_c);
            let ch = json_codec::body_i64(body, "channel_type", 1) as! i32;
            let is_media = mtype_in[..] == types::MSG_IMG || mtype_in[..] == types::MSG_FILE;
            let clean = trim(text[..]);
            if tid.len == 0 || (ch != 1 && ch != 2) ||
               (!is_media && (clean.len == 0 || clean.len > 3500)) ||
               (is_media && (raw_c.len == 0 || raw_c.len > 3500)) {
                http_envelope::err_json(resp, 400, 10007, "invalid message payload");
                return;
            }
            if ch == 2 && !chat_repo::is_member(db, appkey, tid[..], me) {
                http_envelope::err_json(resp, 403, 13001, "not group member");
                return;
            }
            if ch == 1 && chat_repo::is_user_blocked(db, appkey, tid[..], me) {
                http_envelope::err_json(resp, 403, 12005, "blocked");
                return;
            }
            var payload: u8[>..] = [];
            if is_media {
                payload.append(raw_c[..]);
            } else {
                payload.push('{');
                json_codec::jb_str(payload, "content", clean, false);
                payload.push('}');
            }
            let send_type = if is_media { mtype_in[..] } else { types::MSG_TEXT };
            var cuid: u8[>..] = [];
            cuid.append("web_");
            id_gen::rand_alnum(12, cuid);
            var recips: u8[>..] = [];
            var sres = types::SentMsgResult { .. };
            if !chat_repo::send_message(db, appkey, me, tid[..], ch, send_type,
                                        payload[..], 1, cuid[..], "", "", recips, sres) {
                http_envelope::err_json(resp, 500, 18000, "send failed");
                return;
            }
            let _ = messaging_service::deliver_push(hub, db, appkey, sres.msg_id[..], recips[..]);
            var out: u8[>..] = [];
            out.push('{');
            json_codec::jb_str(out, "msg_id", sres.msg_id[..], false);
            json_codec::jb_i64(out, "msg_seq", sres.msg_seq, true);
            json_codec::jb_i64(out, "msg_time", sres.msg_time, true);
            out.push('}');
            http_envelope::ok_json(resp, out[..]);
            return;
        }
        if sub == "/web/conversations/hide" && req.method[..] == "POST" {
            var tid: u8[>..] = [];
            json_codec::body_str_def(body, "target_id", "", tid);
            let ch = json_codec::body_i64(body, "channel_type", 1) as! i32;
            let sort_time = json_codec::body_i64(body, "sort_time", 0);
            if tid.len == 0 || (ch != 1 && ch != 2) || sort_time < 0 {
                http_envelope::err_json(resp, 400, 10007, "target_id required");
                return;
            }
            if !chat_repo::hide_conversation(db, appkey, me, tid[..], ch, "", sort_time, now) {
                http_envelope::err_json(resp, 409, 12001, "conversation changed");
                return;
            }
            ws_hub::push_conv_sync(hub, appkey, me, "", tid[..], ch, "del_convers", 1);
            http_envelope::ok_null(resp);
            return;
        }
        if sub == "/web/conversations/clear" && req.method[..] == "POST" {
            var tid: u8[>..] = [];
            json_codec::body_str_def(body, "target_id", "", tid);
            let ch = json_codec::body_i64(body, "channel_type", 1) as! i32;
            if tid.len == 0 || (ch != 1 && ch != 2) {
                http_envelope::err_json(resp, 400, 10007, "target_id required");
                return;
            }
            if !chat_repo::clear_history(db, appkey, me, tid[..], ch, now) {
                http_envelope::err_json(resp, 500, 18000, "clear failed");
                return;
            }
            ws_hub::push_conv_sync(hub, appkey, me, "", tid[..], ch, "clear_history", 0);
            http_envelope::ok_null(resp);
            return;
        }
        if sub == "/web/messages/delete" && req.method[..] == "POST" {
            var mid: u8[>..] = [];
            json_codec::body_str_def(body, "msg_id", "", mid);
            if mid.len == 0 {
                http_envelope::err_json(resp, 400, 10007, "msg_id required");
                return;
            }
            if !chat_repo::hide_message(db, appkey, me, mid[..]) {
                http_envelope::err_json(resp, 500, 18000, "delete failed");
                return;
            }
            ws_hub::push_conv_sync(hub, appkey, me, "", mid[..], 0, "del_msg", 0);
            http_envelope::ok_null(resp);
            return;
        }
        if sub == "/web/messages/recall" && req.method[..] == "POST" {
            var mid: u8[>..] = [];
            json_codec::body_str_def(body, "msg_id", "", mid);
            if mid.len == 0 {
                http_envelope::err_json(resp, 400, 10007, "msg_id required");
                return;
            }
            if !chat_repo::is_msg_sender(db, appkey, mid[..], me) {
                http_envelope::err_json(resp, 403, 13001, "only sender can recall");
                return;
            }
            if !chat_repo::recall_message(db, appkey, mid[..]) {
                http_envelope::err_json(resp, 500, 18000, "recall failed");
                return;
            }
            ws_hub::push_update(hub, db, appkey, mid[..]);
            http_envelope::ok_null(resp);
            return;
        }
        if sub == "/web/messages/edit" && req.method[..] == "POST" {
            var mid: u8[>..] = [];
            var text: u8[>..] = [];
            json_codec::body_str_def(body, "msg_id", "", mid);
            json_codec::body_str_def(body, "content", "", text);
            let clean = trim(text[..]);
            if mid.len == 0 || clean.len == 0 || clean.len > 3500 {
                http_envelope::err_json(resp, 400, 10007, "invalid edit payload");
                return;
            }
            if !chat_repo::is_msg_sender(db, appkey, mid[..], me) {
                http_envelope::err_json(resp, 403, 13001, "only sender can edit");
                return;
            }
            var payload: u8[>..] = [];
            payload.push('{');
            json_codec::jb_str(payload, "content", clean, false);
            json_codec::jb_bool(payload, "edited", true, true);
            payload.push('}');
            if !chat_repo::modify_message(db, appkey, mid[..], "", payload[..]) {
                http_envelope::err_json(resp, 500, 18000, "edit failed");
                return;
            }
            ws_hub::push_update(hub, db, appkey, mid[..]);
            http_envelope::ok_null(resp);
            return;
        }
        http_envelope::err_json(resp, 404, 10000, "unknown web route");
        return;
    }

    if sub == "/plugins/bind" {
        var pid: u8[>..] = []; var cid: u8[>..] = [];
        let _ = json_codec::body_str(body, "plugin_id", pid);
        let _ = json_codec::body_str(body, "channel_id", cid);
        let ctype = json_codec::body_i64(body, "channel_type", 2);
        let en = json_codec::body_bool(body, "enabled", true);
        if pid.len == 0 || cid.len == 0 || (ctype != 1 && ctype != 2) {
            http_envelope::err_json(resp, 400, 10007, "plugin_id and channel_id required");
            return;
        }
        let allowed = if ctype == 2 { chat_repo::group_role(db, appkey, cid[..], me) >= 1 } else { cid[..] == me };
        if !allowed {
            http_envelope::err_json(resp, 403, 18003, "forbidden");
            return;
        }
        if !ext_repo::set_plugin_binding(db, appkey, pid[..], cid[..], ctype as! i32, en) {
            http_envelope::err_json(resp, 503, 18000, "plugin binding unavailable");
            return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    http_envelope::err_json(resp, 404, 10000, "not found");
}

fn dispatch(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&, ws_port: i32,
            req: const kboot_http::Request&, resp: kboot_http::Response&) {
    http_envelope::cors_headers(req, resp);
    if req.method[..] == "OPTIONS" {
        kboot_http::resp_empty(resp, 204);
        return;
    }
    let p = req.path[..];
    if p == "/kchat/ws" {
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
        kboot_http::resp_json(resp, 200, "{\"service\":\"kchat\",\"version\":\"0.2.35\"}");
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
        if !kfs_store::valid_object_size(req.body.len) {
            http_envelope::err_json(resp, 400, 15002, "file size must be 1B..50MB");
            return;
        }
        var fid: u8[>..] = [];
        if !kboot_http::req_query(req, "id", fid) || fid.len == 0 { id_gen::rand_alnum(16, fid); }
        if !file_upload::valid_id(fid[..]) {
            http_envelope::err_json(resp, 400, 15001, "invalid file id");
            return;
        }
        let result = file_repo::upload(db, fid[..], appkey, me_buf[..], req.body[..]);
        if result == file_upload::CONFLICT {
            http_envelope::err_json(resp, 409, 15003, "file already exists");
            return;
        }
        if result != file_upload::PUBLISHED {
            http_envelope::err_json(resp, 503, 15000, "file upload unavailable");
            return;
        }
        var out: u8[>..] = [];
        out.push('{');
        json_codec::jb_str(out, "file_id", fid[..], false);
        json_codec::jb_str(out, "url", str("/kchat/files/", fid[..]), true);
        json_codec::jb_i64(out, "size", req.body.len, true);
        out.push('}');
        http_envelope::ok_json(resp, out[..]);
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
        let inm = trim(kboot_http::req_header(req, "If-None-Match"));
        var fast_etag: u8[>..] = [];
        let has_fast_etag = file_repo::peek_etag(db, rel, appkey, me_buf[..], fast_etag);
        if has_fast_etag && inm.len > 0 && inm == fast_etag[..] {
            kboot_http::resp_set_header(resp, "Cache-Control", "private, max-age=3600");
            kboot_http::resp_set_header(resp, "ETag", fast_etag[..]);
            kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
            kboot_http::resp_empty(resp, 304);
            return;
        }
        var file_bytes: u8[>..] = [];
        if !file_repo::download(db, rel, appkey, me_buf[..], file_bytes) {
            kboot_http::resp_empty(resp, 404);
            return;
        }
        kboot_http::resp_set_header(resp, "Cache-Control", "private, max-age=3600");
        kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
        if has_fast_etag {
            kboot_http::resp_set_header(resp, "ETag", fast_etag[..]);
        } else if kfs_store::using_local() {
            let etag = str("W/\"", file_bytes.len, "-", hash(file_bytes[..]), "\"");
            kboot_http::resp_set_header(resp, "ETag", etag[..]);
            if inm == etag[..] {
                kboot_http::resp_empty(resp, 304);
                return;
            }
        }
        if kfs_store::using_local() {
            if kboot_http::ends_with_fold(rel, ".svg") { kboot_http::resp_set_header(resp, "Content-Security-Policy", "sandbox"); }
            kboot_http::resp_bytes(resp, 200, kboot_http::mime_for_path(rel), file_bytes[..]);
        } else {
            kboot_http::resp_bytes(resp, 200, "application/octet-stream", file_bytes[..]);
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
    if web_console::try_serve(req, resp) {
        return;
    }
    http_envelope::err_json(resp, 404, 10000, "not found");
}
