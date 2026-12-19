// Pure-K ConnectManager HTTP + JuggleChat WebIM Gateway (:9003).
// Serves: WebSocket /im & /imbot, /health, /version, /metrics, /internal/*, /jim/*,
// and unchanged WebIM SPA static files from web/webim/.

namespace jim_gateway;

import std;
import os;
import json;
import kboot_ddd;
import kboot_http;
import kboot_orm;
import .crypto_im;
import .json_util;
import .store;
import .ext_store;
import .ws_hub;
import .navigator;

fn serve_webim_spa(req: const kboot_http::Request&, resp: kboot_http::Response&) {
    let p = req.path[..];
    if p != "/" {
        let rel = if p.len > 1 { p[1..] } else { "index.html" };
        if kboot_http::serve_static_file(req, resp, "web/webim", rel, "public, max-age=86400") {
            return;
        }
    }
    if !kboot_http::serve_static_file(req, resp, "web/webim", "index.html", "no-cache") {
        kboot_http::resp_text(resp, 404, "webim frontend web/webim/index.html not found");
    }
}

fn find_user_by_login(db: const kboot_orm::Db&, app_key: const u8[:],
                      account: const u8[:], phone: const u8[:], email: const u8[:],
                      out: store::UserRecord&) -> bool {
    var sql: u8[>..] = [];
    var key: u8[>..] = [];
    if account.len > 0 {
        sql.append("SELECT user_id FROM users WHERE app_key = ? AND login_account = ? LIMIT 1");
        key.append(account);
    } else if phone.len > 0 {
        sql.append("SELECT user_id FROM users WHERE app_key = ? AND phone = ? LIMIT 1");
        key.append(phone);
    } else if email.len > 0 {
        sql.append("SELECT user_id FROM users WHERE app_key = ? AND email = ? LIMIT 1");
        key.append(email);
    } else {
        return false;
    }
    let st, e = kboot_orm::db_prepare(db, sql[..]);
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, key[..]);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    var uid: u8[>..] = [];
    store::col_str(st, 0, uid);
    return store::find_user(db, app_key, uid[..], out);
}

fn handle_internal(hub: ws_hub::ImWsHub&, db: const kboot_orm::Db&,
                   req: const kboot_http::Request&, resp: kboot_http::Response&) {
    let p = req.path[..];
    let body = req.body[..];

    if p == "/internal/push" {
        var ak: u8[>..] = []; var mid: u8[>..] = []; var recips: u8[>..] = [];
        let _ = json_util::body_str(body, "app_key", ak);
        let _ = json_util::body_str(body, "msg_id", mid);
        let _ = json_util::body_str(body, "recipients", recips);
        var delivered: i64 = 0;
        if ak.len > 0 && mid.len > 0 && recips.len > 0 {
            var pos: i64 = 0;
            var down_pb: u8[>..] = [];
            while pos < recips.len {
                let nl = find(recips[pos..], "\n");
                let end = if nl < 0 { recips.len } else { pos + nl };
                let ruid = recips[pos..end];
                if ruid.len > 0 && store::load_latest_msg_down_pb(db, ak[..], ruid, mid[..], down_pb) {
                    delivered += ws_hub::push_down_msg(hub, ak[..], ruid, "", down_pb[..]);
                }
                if nl < 0 { break; }
                pos = end + 1;
            }
        }
        var out: u8[>..] = [];
        format(out, "{\"code\":0,\"delivered\":", delivered, "}");
        kboot_http::resp_json(resp, 200, out[..]);
        return;
    }

    if p == "/internal/kick" {
        var ak: u8[>..] = []; var uid: u8[>..] = []; var ext: u8[>..] = [];
        let _ = json_util::body_str(body, "app_key", ak);
        let _ = json_util::body_str(body, "user_id", uid);
        json_util::body_str_def(body, "ext", "", ext);
        let k = if ak.len > 0 && uid.len > 0 { ws_hub::kick_user(hub, ak[..], uid[..], ext[..]) } else { 0 };
        var out: u8[>..] = [];
        format(out, "{\"code\":0,\"kicked\":", k, "}");
        kboot_http::resp_json(resp, 200, out[..]);
        return;
    }

    if p == "/internal/online" {
        let ak = trim(kboot_http::req_header(req, "appkey"));
        var uids_nl: u8[>..] = [];
        json_util::body_str_array_nl(body, "user_ids", uids_nl);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        var first = true;
        var pos: i64 = 0;
        var devs: u8[>..] = [];
        while ak.len > 0 && pos < uids_nl.len {
            let nl = find(uids_nl[pos..], "\n");
            let end = if nl < 0 { uids_nl.len } else { pos + nl };
            let uid = uids_nl[pos..end];
            if uid.len > 0 {
                if !first { out.push(','); }
                first = false;
                devs.clear();
                let onl = ws_hub::format_user_online_devices_json(hub, ak, uid, devs);
                out.push('{');
                json_util::jb_str(out, "user_id", uid, false);
                json_util::jb_bool(out, "is_online", onl, true);
                json_util::jb_raw(out, "devices", devs[..], true);
                out.push('}');
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        out.append("]}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    json_util::err_json(resp, 404, 10000, "not found");
}

fn verify_jim_auth(auth: const u8[:], appkey: const u8[:], secure_key: const u8[:], uid_out: u8[>..]&) -> bool {
    var tok = crypto_im::ImToken { .. };
    if !crypto_im::parse_im_token(auth, secure_key, tok) || tok.app_key[..] != appkey {
        return false;
    }
    uid_out.append(tok.user_id[..]);
    return uid_out.len > 0;
}

fn dispatch_jim(hub: ws_hub::ImWsHub&, db: const kboot_orm::Db&,
                req: const kboot_http::Request&, resp: kboot_http::Response&) {
    var rid: u8[>..] = [];
    crypto_im::rand_alnum(11, rid);
    kboot_http::resp_set_header(resp, "request-id", rid[..]);

    let p = req.path[..];
    let sub = if p.len > 4 { p[4..] } else { "" };
    let now = kboot_ddd::now_ms();
    let body = req.body[..];

    if sub == "/serverinfos" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var no: u8[>..] = []; let _ = kboot_http::req_query(req, "no", no);
        var app = store::AppInfo { .. };
        var found = false;
        if ak.len > 0 { found = store::find_app_by_key(db, ak[..], app); }
        else if no.len > 0 { found = store::find_app_by_alias(db, no[..], app); }
        if !found {
            json_util::ok_json(resp, "{\"server_info\":\"\"}");
            return;
        }
        var plain: u8[>..] = [];
        plain.push('{');
        json_util::jb_str(plain, "app_key", app.app_key[..], false);
        plain.append(",\"im_servers\":[");
        if app.ws_url.len > 0 { json::format_string(plain, app.ws_url[..]); }
        plain.append("],\"app_servers\":[");
        if app.app_url.len > 0 { json::format_string(plain, app.app_url[..]); }
        plain.append("]}");
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "server_info_plain", plain[..], false);
        data.push('}');
        json_util::ok_json(resp, data[..]);
        return;
    }

    let appkey = trim(kboot_http::req_header(req, "appkey"));
    if appkey.len == 0 {
        json_util::err_json(resp, 400, 18001, "appkey required");
        return;
    }
    var app = store::AppInfo { .. };
    if !store::find_app_by_key(db, appkey, app) {
        json_util::err_json(resp, 400, 18002, "app not existed");
        return;
    }

    // ---- Auth: Register & Login ----
    if sub == "/register" {
        var acc: u8[>..] = []; var phone: u8[>..] = []; var email: u8[>..] = []; var pass: u8[>..] = [];
        json_util::body_str_def(body, "account", "", acc);
        json_util::body_str_def(body, "phone", "", phone);
        json_util::body_str_def(body, "email", "", email);
        json_util::body_str_def(body, "password", "", pass);
        if pass.len == 0 || (acc.len == 0 && phone.len == 0 && email.len == 0) {
            json_util::err_json(resp, 400, 18003, "req body illegal");
            return;
        }
        var existing = store::UserRecord { .. };
        if find_user_by_login(db, appkey, acc[..], phone[..], email[..], existing) {
            json_util::err_json(resp, 200, 18008, "user existed");
            return;
        }
        var uid: u8[>..] = []; crypto_im::rand_alnum(11, uid);
        var nick: u8[>..] = [];
        if acc.len > 0 { nick.append(acc[..]); }
        else if phone.len > 0 { nick.append(phone[..]); }
        else { nick.append(email[..]); }
        var ph: u8[>..] = []; crypto_im::sha1_hex(pass[..], ph);

        let st, e = kboot_orm::db_prepare(db,
            "INSERT INTO users(app_key, user_id, nickname, user_portrait, user_type, phone, email, login_account, login_pass, created_time, updated_time) VALUES(?, ?, ?, '', 0, ?, ?, ?, ?, ?, ?)");
        if !e.is_ok() { json_util::err_json(resp, 500, 18000, "db error"); return; }
        let _ = kboot_orm::sqlite_bind_text(st, 1, appkey);
        let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 3, nick[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 4, phone[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 5, email[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 6, acc[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 7, ph[..]);
        let _ = kboot_orm::sqlite_bind_int(st, 8, now);
        let _ = kboot_orm::sqlite_bind_int(st, 9, now);
        let _ = kboot_orm::sqlite_step(st);
        kboot_orm::sqlite_finalize(st);

        var tok: u8[>..] = [];
        let _ = crypto_im::generate_im_token(appkey, uid[..], "", now, 0, app.app_secure_key[..], tok);
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "user_id", uid[..], false);
        json_util::jb_str(data, "nickname", nick[..], true);
        json_util::jb_str(data, "avatar", "", true);
        json_util::jb_str(data, "authorization", tok[..], true);
        json_util::jb_str(data, "im_token", tok[..], true);
        data.push('}');
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/login" || sub == "/sms_login" || sub == "/sms/login" || sub == "/email/login" {
        var acc: u8[>..] = []; var phone: u8[>..] = []; var email: u8[>..] = []; var pass: u8[>..] = [];
        json_util::body_str_def(body, "account", "", acc);
        json_util::body_str_def(body, "phone", "", phone);
        json_util::body_str_def(body, "email", "", email);
        json_util::body_str_def(body, "password", "", pass);
        var u = store::UserRecord { .. };
        if sub == "/login" {
            if !find_user_by_login(db, appkey, acc[..], phone[..], email[..], u) {
                json_util::err_json(resp, 200, 18007, "user not exist");
                return;
            }
            var ph: u8[>..] = []; crypto_im::sha1_hex(pass[..], ph);
            if u.login_pass[..] != ph[..] {
                json_util::err_json(resp, 200, 18009, "wrong password");
                return;
            }
        } else {
            if !find_user_by_login(db, appkey, "", phone[..], email[..], u) {
                var uid: u8[>..] = []; crypto_im::rand_alnum(11, uid);
                let nick = if phone.len > 0 { phone[..] } else { email[..] };
                let st, e = kboot_orm::db_prepare(db,
                    "INSERT INTO users(app_key, user_id, nickname, user_portrait, user_type, phone, email, login_account, login_pass, created_time, updated_time) VALUES(?, ?, ?, '', 0, ?, ?, '', '', ?, ?)");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
                    let _ = kboot_orm::sqlite_bind_text(st, 3, nick); let _ = kboot_orm::sqlite_bind_text(st, 4, phone[..]);
                    let _ = kboot_orm::sqlite_bind_text(st, 5, email[..]); let _ = kboot_orm::sqlite_bind_int(st, 6, now);
                    let _ = kboot_orm::sqlite_bind_int(st, 7, now); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
                let _ = store::find_user(db, appkey, uid[..], u);
            }
        }
        var tok: u8[>..] = [];
        let _ = crypto_im::generate_im_token(appkey, u.user_id[..], "", now, u.user_type, app.app_secure_key[..], tok);
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "user_id", u.user_id[..], false);
        json_util::jb_str(data, "nickname", u.nickname[..], true);
        json_util::jb_str(data, "avatar", u.user_portrait[..], true);
        json_util::jb_str(data, "authorization", tok[..], true);
        json_util::jb_str(data, "im_token", tok[..], true);
        data.push('}');
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/sms/send" || sub == "/email/send" {
        json_util::ok_null(resp);
        return;
    }

    if sub == "/login/qrcode" {
        var qid: u8[>..] = []; crypto_im::rand_alnum(16, qid);
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "id", qid[..], false);
        json_util::jb_str(data, "qr_code", "", true);
        data.push('}');
        json_util::ok_json(resp, data[..]);
        return;
    }
    if sub == "/login/qrcode/check" {
        json_util::err_json(resp, 200, 18020, "waiting");
        return;
    }

    // ---- Authenticated /jim/* Routes ----
    let auth = trim(kboot_http::req_header(req, "Authorization"));
    if auth.len == 0 {
        json_util::err_json(resp, 401, 18004, "not login");
        return;
    }
    var me_buf: u8[>..] = [];
    if !verify_jim_auth(auth, appkey, app.app_secure_key[..], me_buf) {
        json_util::err_json(resp, 401, 18004, "not login");
        return;
    }
    let me = me_buf[..];

    if sub == "/syncconfs" {
        json_util::ok_json(resp, "{\"rtc\":{},\"file\":{},\"sms_enable\":false,\"email_enable\":false}");
        return;
    }

    if sub == "/users/info" {
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        if uid.len == 0 { uid.append(me); }
        var u = store::UserRecord { .. };
        if !store::find_user(db, appkey, uid[..], u) {
            json_util::err_json(resp, 200, 18007, "user not exist");
            return;
        }
        var data: u8[>..] = [];
        store::format_user_obj_json(u, data);
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/users/update" {
        var nick: u8[>..] = []; var av: u8[>..] = [];
        json_util::body_str_def(body, "nickname", "", nick);
        json_util::body_str_def(body, "avatar", "", av);
        let _ = store::upsert_user(db, appkey, me, nick[..], av[..], 0, "{}");
        json_util::ok_null(resp);
        return;
    }

    if sub == "/users/search" {
        var kw: u8[>..] = []; var ph: u8[>..] = [];
        json_util::body_str_def(body, "keyword", "", kw);
        json_util::body_str_def(body, "phone", "", ph);
        var pat: u8[>..] = [];
        if kw.len > 0 { format(pat, "%", kw[..], "%"); }
        else if ph.len > 0 { format(pat, "%", ph[..], "%"); }
        else { pat.append("%"); }
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db,
            "SELECT user_id, nickname, user_portrait, user_type, phone, email, login_account, status, created_time, updated_time FROM users WHERE app_key = ? AND (user_id LIKE ? OR nickname LIKE ? OR login_account LIKE ? OR phone LIKE ?) LIMIT 50");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, appkey);
            let _ = kboot_orm::sqlite_bind_text(st, 2, pat[..]);
            let _ = kboot_orm::sqlite_bind_text(st, 3, pat[..]);
            let _ = kboot_orm::sqlite_bind_text(st, 4, pat[..]);
            let _ = kboot_orm::sqlite_bind_text(st, 5, pat[..]);
            var u = store::UserRecord { .. };
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, u.user_id); store::col_str(st, 1, u.nickname);
                store::col_str(st, 2, u.user_portrait); u.user_type = kboot_orm::sqlite_col_int(st, 3) as! i32;
                store::col_str(st, 4, u.phone); store::col_str(st, 5, u.email);
                store::col_str(st, 6, u.login_account); u.status = kboot_orm::sqlite_col_int(st, 7) as! i32;
                u.created_time = kboot_orm::sqlite_col_int(st, 8); u.updated_time = kboot_orm::sqlite_col_int(st, 9);
                store::format_user_obj_json(u, out);
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/users/onlinestatus" {
        var uids_nl: u8[>..] = []; json_util::body_str_array_nl(body, "user_ids", uids_nl);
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
                json_util::jb_str(out, "user_id", uid, false);
                json_util::jb_bool(out, "is_online", ws_hub::is_user_online(hub, appkey, uid), true);
                out.push('}');
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        out.append("]}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    // ---- Friends ----
    if sub == "/friends/list" {
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT friend_id FROM friends WHERE app_key = ? AND user_id = ? LIMIT 500");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, me);
            var fid: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                store::col_str(st, 0, fid);
                var fu = store::UserRecord { .. };
                if store::find_user(db, appkey, fid[..], fu) {
                    if !first { out.push(','); }
                    first = false;
                    store::format_user_obj_json(fu, out);
                }
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/friends/apply" {
        var fid: u8[>..] = []; let _ = json_util::body_str(body, "friend_id", fid);
        if fid.len > 0 {
            let st1, e1 = kboot_orm::db_prepare(db, "INSERT OR REPLACE INTO friend_applications(app_key, sponsor_id, recipient_id, status, apply_time) VALUES(?, ?, ?, 1, ?)");
            if e1.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st1, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st1, 2, me);
                let _ = kboot_orm::sqlite_bind_text(st1, 3, fid[..]); let _ = kboot_orm::sqlite_bind_int(st1, 4, now);
                let _ = kboot_orm::sqlite_step(st1); kboot_orm::sqlite_finalize(st1);
            }
            let st2, e2 = kboot_orm::db_prepare(db, "INSERT OR IGNORE INTO friends(app_key, user_id, friend_id, created_time, updated_time) VALUES(?, ?, ?, ?, ?)");
            if e2.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st2, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st2, 2, me);
                let _ = kboot_orm::sqlite_bind_text(st2, 3, fid[..]); let _ = kboot_orm::sqlite_bind_int(st2, 4, now);
                let _ = kboot_orm::sqlite_bind_int(st2, 5, now); let _ = kboot_orm::sqlite_step(st2); kboot_orm::sqlite_finalize(st2);
            }
            let st3, e3 = kboot_orm::db_prepare(db, "INSERT OR IGNORE INTO friends(app_key, user_id, friend_id, created_time, updated_time) VALUES(?, ?, ?, ?, ?)");
            if e3.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st3, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st3, 2, fid[..]);
                let _ = kboot_orm::sqlite_bind_text(st3, 3, me); let _ = kboot_orm::sqlite_bind_int(st3, 4, now);
                let _ = kboot_orm::sqlite_bind_int(st3, 5, now); let _ = kboot_orm::sqlite_step(st3); kboot_orm::sqlite_finalize(st3);
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/friends/confirm" {
        var sid: u8[>..] = []; let _ = json_util::body_str(body, "sponsor_id", sid);
        let agree = json_util::body_bool(body, "is_agree", true);
        if sid.len > 0 && agree {
            let st1, e1 = kboot_orm::db_prepare(db, "INSERT OR IGNORE INTO friends(app_key, user_id, friend_id, created_time, updated_time) VALUES(?, ?, ?, ?, ?)");
            if e1.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st1, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st1, 2, me);
                let _ = kboot_orm::sqlite_bind_text(st1, 3, sid[..]); let _ = kboot_orm::sqlite_bind_int(st1, 4, now);
                let _ = kboot_orm::sqlite_bind_int(st1, 5, now); let _ = kboot_orm::sqlite_step(st1); kboot_orm::sqlite_finalize(st1);
            }
            let st2, e2 = kboot_orm::db_prepare(db, "INSERT OR IGNORE INTO friends(app_key, user_id, friend_id, created_time, updated_time) VALUES(?, ?, ?, ?, ?)");
            if e2.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st2, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st2, 2, sid[..]);
                let _ = kboot_orm::sqlite_bind_text(st2, 3, me); let _ = kboot_orm::sqlite_bind_int(st2, 4, now);
                let _ = kboot_orm::sqlite_bind_int(st2, 5, now); let _ = kboot_orm::sqlite_step(st2); kboot_orm::sqlite_finalize(st2);
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/friends/del" {
        var fids_nl: u8[>..] = []; json_util::body_str_array_nl(body, "friend_ids", fids_nl);
        var pos: i64 = 0;
        while pos < fids_nl.len {
            let nl = find(fids_nl[pos..], "\n");
            let end = if nl < 0 { fids_nl.len } else { pos + nl };
            let fid = fids_nl[pos..end];
            if fid.len > 0 {
                let st, e = kboot_orm::db_prepare(db, "DELETE FROM friends WHERE app_key = ? AND ((user_id = ? AND friend_id = ?) OR (user_id = ? AND friend_id = ?))");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, me);
                    let _ = kboot_orm::sqlite_bind_text(st, 3, fid); let _ = kboot_orm::sqlite_bind_text(st, 4, fid);
                    let _ = kboot_orm::sqlite_bind_text(st, 5, me); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/friends/applications" || sub == "/friends/myapplications" || sub == "/friends/mypendingapplications" {
        json_util::ok_json(resp, "{\"items\":[]}");
        return;
    }

    // ---- Groups ----
    if sub == "/groups/add" || sub == "/groups/create" {
        var gid: u8[>..] = []; json_util::body_str_def(body, "group_id", "", gid);
        if gid.len == 0 { crypto_im::rand_alnum(12, gid); }
        var gname: u8[>..] = []; json_util::body_str_def(body, "group_name", "Group", gname);
        var gport: u8[>..] = []; json_util::body_str_def(body, "group_portrait", "", gport);
        let _ = store::upsert_group(db, appkey, gid[..], gname[..], gport[..], me);
        let _ = store::add_group_member(db, appkey, gid[..], me, 2);
        var mems_nl: u8[>..] = []; json_util::body_str_array_nl(body, "member_ids", mems_nl);
        var pos: i64 = 0;
        while pos < mems_nl.len {
            let nl = find(mems_nl[pos..], "\n");
            let end = if nl < 0 { mems_nl.len } else { pos + nl };
            let mid = mems_nl[pos..end];
            if mid.len > 0 { let _ = store::add_group_member(db, appkey, gid[..], mid, 0); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        var g = store::GroupRecord { .. };
        let _ = store::find_group(db, appkey, gid[..], g);
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "group_id", g.group_id[..], false);
        json_util::jb_str(data, "group_name", g.group_name[..], true);
        json_util::jb_str(data, "group_portrait", g.group_portrait[..], true);
        json_util::jb_i64(data, "member_count", g.member_count, true);
        data.push('}');
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/groups/info" {
        var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
        var g = store::GroupRecord { .. };
        if !store::find_group(db, appkey, gid[..], g) {
            json_util::err_json(resp, 200, 13001, "group not exist");
            return;
        }
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "group_id", g.group_id[..], false);
        json_util::jb_str(data, "group_name", g.group_name[..], true);
        json_util::jb_str(data, "group_portrait", g.group_portrait[..], true);
        json_util::jb_i64(data, "member_count", g.member_count, true);
        json_util::jb_i64(data, "my_role", if g.owner_id[..] == me { 2 } else { 0 }, true);
        data.push('}');
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/groups/mygroups" || sub == "/groups/mygroups/search" {
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db,
            "SELECT g.group_id, g.group_name, g.group_portrait, (SELECT COUNT(1) FROM group_members m2 WHERE m2.app_key = g.app_key AND m2.group_id = g.group_id) FROM groups g JOIN group_members m ON m.app_key = g.app_key AND m.group_id = g.group_id WHERE m.app_key = ? AND m.member_id = ? LIMIT 200");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, me);
            var gid: u8[>..] = []; var gn: u8[>..] = []; var gp: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, gid); store::col_str(st, 1, gn); store::col_str(st, 2, gp);
                out.push('{');
                json_util::jb_str(out, "group_id", gid[..], false);
                json_util::jb_str(out, "group_name", gn[..], true);
                json_util::jb_str(out, "group_portrait", gp[..], true);
                json_util::jb_i64(out, "member_count", kboot_orm::sqlite_col_int(st, 3), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/groups/members/list" {
        var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT member_id, role FROM group_members WHERE app_key = ? AND group_id = ? LIMIT 500");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, gid[..]);
            var mid: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                store::col_str(st, 0, mid);
                var mu = store::UserRecord { .. };
                if !store::find_user(db, appkey, mid[..], mu) { mu.user_id.append(mid[..]); mu.nickname.append(mid[..]); }
                if !first { out.push(','); }
                first = false;
                store::format_user_obj_json(mu, out);
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/groups/members/add" || sub == "/groups/invite" {
        var gid: u8[>..] = []; let _ = json_util::body_str(body, "group_id", gid);
        var mems_nl: u8[>..] = []; json_util::body_str_array_nl(body, "member_ids", mems_nl);
        var pos: i64 = 0;
        while gid.len > 0 && pos < mems_nl.len {
            let nl = find(mems_nl[pos..], "\n");
            let end = if nl < 0 { mems_nl.len } else { pos + nl };
            let mid = mems_nl[pos..end];
            if mid.len > 0 { let _ = store::add_group_member(db, appkey, gid[..], mid, 0); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/groups/quit" {
        var gid: u8[>..] = []; let _ = json_util::body_str(body, "group_id", gid);
        if gid.len > 0 { store::del_group_member(db, appkey, gid[..], me); }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/groups/dissolve" {
        var gid: u8[>..] = []; let _ = json_util::body_str(body, "group_id", gid);
        if gid.len > 0 { store::dissolve_group(db, appkey, gid[..]); }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/messages/recall" {
        var mid: u8[>..] = [];
        if json_util::body_str(body, "msg_id", mid) && mid.len > 0 { let _ = store::recall_message(db, appkey, mid[..]); }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/messages/del" {
        var mids_nl: u8[>..] = []; json_util::body_obj_field_array_nl(body, "msgs", "msg_id", mids_nl);
        var pos: i64 = 0;
        while pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 { store::delete_message(db, appkey, mid); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/groups/setgrpannouncement" || sub == "/groups/getgrpannouncement" {
        if sub == "/groups/getgrpannouncement" {
            var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
            var g = store::GroupRecord { .. };
            let _ = store::find_group(db, appkey, gid[..], g);
            var out: u8[>..] = [];
            out.push('{');
            json_util::jb_str(out, "group_id", gid[..], false);
            json_util::jb_str(out, "content", g.announcement[..], true);
            out.push('}');
            json_util::ok_json(resp, out[..]);
            return;
        }
        var gid: u8[>..] = []; var content: u8[>..] = [];
        let _ = json_util::body_str(body, "group_id", gid);
        json_util::body_str_def(body, "content", "", content);
        if gid.len > 0 {
            let st, e = kboot_orm::db_prepare(db, "UPDATE groups SET announcement = ?, updated_time = ? WHERE app_key = ? AND group_id = ?");
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, content[..]); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                let _ = kboot_orm::sqlite_bind_text(st, 3, appkey); let _ = kboot_orm::sqlite_bind_text(st, 4, gid[..]);
                let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/groups/management/setmute" {
        var gid: u8[>..] = []; let _ = json_util::body_str(body, "group_id", gid);
        let is_mute = json_util::body_i64(body, "is_mute", 0);
        if gid.len > 0 {
            let st, e = kboot_orm::db_prepare(db, "UPDATE groups SET is_mute = ?, updated_time = ? WHERE app_key = ? AND group_id = ?");
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_int(st, 1, is_mute); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                let _ = kboot_orm::sqlite_bind_text(st, 3, appkey); let _ = kboot_orm::sqlite_bind_text(st, 4, gid[..]);
                let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/groups/management/administrators/add" || sub == "/groups/management/administrators/del" {
        var gid: u8[>..] = []; let _ = json_util::body_str(body, "group_id", gid);
        var mids_nl: u8[>..] = []; json_util::body_str_array_nl(body, "admin_ids", mids_nl);
        let role: i64 = if ends_with(sub, "/add") { 1 } else { 0 };
        var pos: i64 = 0;
        while gid.len > 0 && pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 {
                let st, e = kboot_orm::db_prepare(db, "UPDATE group_members SET role = ?, updated_time = ? WHERE app_key = ? AND group_id = ? AND member_id = ?");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_int(st, 1, role); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                    let _ = kboot_orm::sqlite_bind_text(st, 3, appkey); let _ = kboot_orm::sqlite_bind_text(st, 4, gid[..]);
                    let _ = kboot_orm::sqlite_bind_text(st, 5, mid); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/friends/setdisplayname" {
        var fid: u8[>..] = []; var dn: u8[>..] = [];
        let _ = json_util::body_str(body, "friend_id", fid);
        json_util::body_str_def(body, "friend_display_name", "", dn);
        if fid.len > 0 {
            let st, e = kboot_orm::db_prepare(db, "UPDATE friends SET display_name = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND friend_id = ?");
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, dn[..]); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                let _ = kboot_orm::sqlite_bind_text(st, 3, appkey); let _ = kboot_orm::sqlite_bind_text(st, 4, me);
                let _ = kboot_orm::sqlite_bind_text(st, 5, fid[..]); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/users/updpass" {
        var oldp: u8[>..] = []; var newp: u8[>..] = [];
        let _ = json_util::body_str(body, "password", oldp);
        let _ = json_util::body_str(body, "new_password", newp);
        if newp.len > 0 {
            var oldh: u8[>..] = []; crypto_im::sha1_hex(oldp[..], oldh);
            var newh: u8[>..] = []; crypto_im::sha1_hex(newp[..], newh);
            let st, e = kboot_orm::db_prepare(db, "UPDATE users SET login_pass = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND login_pass = ?");
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, newh[..]); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                let _ = kboot_orm::sqlite_bind_text(st, 3, appkey); let _ = kboot_orm::sqlite_bind_text(st, 4, me);
                let _ = kboot_orm::sqlite_bind_text(st, 5, oldh[..]); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/converconfs/get" || sub == "/converconfs/set" {
        if sub == "/converconfs/set" {
            var tid: u8[>..] = []; let _ = json_util::body_str(body, "target_id", tid);
            let ctype = json_util::body_i64(body, "channel_type", 1);
            if tid.len > 0 {
                let st, e = kboot_orm::db_prepare(db, "INSERT OR REPLACE INTO conver_confs(app_key, user_id, target_id, channel_type, conf_json, updated_time) VALUES(?, ?, ?, ?, ?, ?)");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, me);
                    let _ = kboot_orm::sqlite_bind_text(st, 3, tid[..]); let _ = kboot_orm::sqlite_bind_int(st, 4, ctype);
                    let _ = kboot_orm::sqlite_bind_text(st, 5, body); let _ = kboot_orm::sqlite_bind_int(st, 6, now);
                    let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
            }
            json_util::ok_null(resp);
            return;
        }
        var tid: u8[>..] = []; let _ = kboot_http::req_query(req, "target_id", tid);
        let st, e = kboot_orm::db_prepare(db, "SELECT conf_json FROM conver_confs WHERE app_key = ? AND user_id = ? AND target_id = ? LIMIT 1");
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, me);
            let _ = kboot_orm::sqlite_bind_text(st, 3, tid[..]);
            if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                var cj: u8[>..] = []; store::col_str(st, 0, cj);
                kboot_orm::sqlite_finalize(st);
                json_util::ok_json(resp, cj[..]);
                return;
            }
            kboot_orm::sqlite_finalize(st);
        }
        json_util::ok_json(resp, "{}");
        return;
    }

    if sub == "/feedbacks/add" {
        var content: u8[>..] = []; json_util::body_str_def(body, "content", "", content);
        if content.len > 0 {
            let st, e = kboot_orm::db_prepare(db, "INSERT INTO feedbacks(app_key, user_id, content, created_time) VALUES(?, ?, ?, ?)");
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, appkey); let _ = kboot_orm::sqlite_bind_text(st, 2, me);
                let _ = kboot_orm::sqlite_bind_text(st, 3, content[..]); let _ = kboot_orm::sqlite_bind_int(st, 4, now);
                let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/applications/list" {
        var out: u8[>..] = []; out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT app_id, app_name, app_icon, app_url, app_order FROM applications WHERE app_key = ? ORDER BY app_order ASC");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, appkey);
            var aid: u8[>..] = []; var an: u8[>..] = []; var ai: u8[>..] = []; var au: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, aid); store::col_str(st, 1, an); store::col_str(st, 2, ai); store::col_str(st, 3, au);
                out.push('{');
                json_util::jb_str(out, "app_id", aid[..], false);
                json_util::jb_str(out, "app_name", an[..], true);
                json_util::jb_str(out, "app_icon", ai[..], true);
                json_util::jb_str(out, "app_url", au[..], true);
                json_util::jb_i64(out, "app_order", kboot_orm::sqlite_col_int(st, 4), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("]}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/file_cred" {
        var fid: u8[>..] = []; crypto_im::rand_alnum(16, fid);
        var out: u8[>..] = [];
        out.push('{');
        json_util::jb_str(out, "oss_type", "local", false);
        json_util::jb_str(out, "upload_url", str("/files/upload?id=", fid[..]), true);
        json_util::jb_str(out, "download_url", str("/files/", fid[..]), true);
        out.push('}');
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/telegrambots/list" || sub == "/users/blockusers/list" || starts_with(sub, "/groups/my") || starts_with(sub, "/groups/grp") {
        json_util::ok_json(resp, "{\"items\":[]}");
        return;
    }

    json_util::ok_null(resp);
}

fn dispatch(hub: ws_hub::ImWsHub&, db: const kboot_orm::Db&, ws_port: i32,
            req: const kboot_http::Request&, resp: kboot_http::Response&) {
    json_util::cors_headers(req, resp);
    if req.method[..] == "OPTIONS" {
        kboot_http::resp_empty(resp, 204);
        return;
    }
    let p = req.path[..];
    if p == "/im" || p == "/imbot" {
        if !ws_hub::accept_upgrade(hub, req, resp) {
            kboot_http::resp_text(resp, 400, "websocket upgrade required");
        }
        return;
    }
    if p == "/health" || p == "/healthz" {
        kboot_http::resp_json(resp, 200, "{\"status\":\"ok\",\"service\":\"connectmanager\"}");
        return;
    }
    if p == "/version" {
        kboot_http::resp_json(resp, 200, "{\"version\":\"2.0.0-k\"}");
        return;
    }
    if p == "/metrics" {
        var out: u8[>..] = [];
        format(out, "{\"active_connections\":", ws_hub::active_count(hub), ",\"total_connections\":", hub.total_conn, ",\"total_messages\":", hub.total_msgs, "}");
        kboot_http::resp_json(resp, 200, out[..]);
        return;
    }
    if starts_with(p, "/navigator/") {
        navigator::dispatch(db, ws_port, req, resp);
        return;
    }
    if starts_with(p, "/files/upload") && req.method[..] == "POST" {
        var fid: u8[>..] = [];
        if !kboot_http::req_query(req, "id", fid) || fid.len == 0 { crypto_im::rand_alnum(16, fid); }
        if find(fid[..], "/") >= 0 || find(fid[..], "\\") >= 0 || find(fid[..], "..") >= 0 {
            json_util::err_json(resp, 400, 15001, "invalid file id");
            return;
        }
        let _ = make_dir_all("data/files");
        var fpath: u8[>..] = []; format(fpath, "data/files/", fid[..]);
        if write_file(fpath[..], req.body[..]) {
            var out: u8[>..] = [];
            out.push('{');
            json_util::jb_str(out, "file_id", fid[..], false);
            json_util::jb_str(out, "url", str("/files/", fid[..]), true);
            json_util::jb_i64(out, "size", req.body.len, true);
            out.push('}');
            json_util::ok_json(resp, out[..]);
        } else {
            json_util::err_json(resp, 500, 15000, "file write failed");
        }
        return;
    }
    if starts_with(p, "/files/") && req.method[..] == "GET" {
        let rel = p[7..];
        if !kboot_http::serve_static_file(req, resp, "data/files", rel, "public, max-age=86400") {
            kboot_http::resp_empty(resp, 404);
        }
        return;
    }
    if starts_with(p, "/internal/") {
        handle_internal(hub, db, req, resp);
        return;
    }
    if starts_with(p, "/jim/") {
        dispatch_jim(hub, db, req, resp);
        return;
    }
    serve_webim_spa(req, resp);
}
