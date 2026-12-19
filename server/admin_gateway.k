// Pure-K Admin Gateway (:8090, /admingateway/* + unchanged Vue Admin Console SPA from web/admin).

namespace admin_gateway;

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

fn serve_admin_spa(req: const kboot_http::Request&, resp: kboot_http::Response&) {
    let p = req.path[..];
    if starts_with(p, "/assets/") {
        let rel = p[1..];
        if kboot_http::serve_static_file(req, resp, "web/admin", rel, "public, max-age=86400") {
            return;
        }
        kboot_http::resp_empty(resp, 404);
        return;
    }
    if p != "/" && p != "/login" && p != "/dashboard" && find(p, ".") >= 0 {
        let rel = if p.len > 1 { p[1..] } else { "index.html" };
        if kboot_http::serve_static_file(req, resp, "web/admin", rel, "public, max-age=3600") {
            return;
        }
        kboot_http::resp_empty(resp, 404);
        return;
    }
    if !kboot_http::serve_static_file(req, resp, "web/admin", "index.html", "no-cache") {
        kboot_http::resp_text(resp, 404, "admin frontend web/admin/index.html not found");
    }
}

fn check_admin_auth(db: const kboot_orm::Db&, req: const kboot_http::Request&,
                    account_out: u8[>..]&) -> bool {
    let sig = trim(kboot_http::req_header(req, "signature"));
    var env_sec: u8[>..] = [];
    if sig.len > 0 && env("ADMIN_SECRET", env_sec) && env_sec.len > 0 {
        let nonce = trim(kboot_http::req_header(req, "nonce"));
        let ts = trim(kboot_http::req_header(req, "timestamp"));
        var raw: u8[>..] = [];
        format(raw, env_sec[..], nonce, ts);
        var exp: u8[>..] = [];
        crypto_im::sha1_hex(raw[..], exp);
        if kboot_http::eq_fold(exp[..], sig) {
            account_out.append("admin");
            return true;
        }
        return false;
    }

    let auth = trim(kboot_http::req_header(req, "Authorization"));
    let now_sec = kboot_ddd::now_ms() / 1000;
    if auth.len == 0 || !crypto_im::verify_admin_jwt(auth, now_sec, account_out) {
        return false;
    }

    let st, e = kboot_orm::db_prepare(db, "SELECT state FROM accounts WHERE account = ? LIMIT 1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, account_out[..]);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_col_int(st, 0) != 0 {
        return false;
    }
    return true;
}

fn format_app_info_json(db: const kboot_orm::Db&, a: const store::AppInfo&, out: u8[>..]&) {
    let cur_users = store::count_app_users(db, a.app_key[..]);
    out.push('{');
    json_util::jb_i64(out, "app_type", a.app_type, false);
    json_util::jb_str(out, "app_name", a.app_name[..], true);
    json_util::jb_i64(out, "created_time", a.created_time, true);
    json_util::jb_i64(out, "updated_time", a.updated_time, true);
    json_util::jb_str(out, "app_key", a.app_key[..], true);
    json_util::jb_str(out, "app_secret", a.app_secret[..], true);
    json_util::jb_i64(out, "app_status", a.app_status, true);
    json_util::jb_str(out, "alias", a.alias[..], true);
    json_util::jb_str(out, "ws_url", a.ws_url[..], true);
    json_util::jb_str(out, "api_url", a.api_url[..], true);
    json_util::jb_str(out, "app_url", a.app_url[..], true);
    json_util::jb_i64(out, "max_user_count", a.max_user_count, true);
    json_util::jb_i64(out, "cur_user_count", cur_users, true);
    json_util::jb_raw(out, "config_fields", "{}", true);
    json_util::jb_i64(out, "expired_time", 0, true);
    out.push('}');
}

fn dispatch(db: const kboot_orm::Db&, api_port: i32, ws_port: i32,
            req: const kboot_http::Request&, resp: kboot_http::Response&) {
    json_util::cors_headers(req, resp);
    if req.method[..] == "OPTIONS" {
        kboot_http::resp_empty(resp, 204);
        return;
    }
    let p = req.path[..];
    if p == "/health" || p == "/healthz" {
        kboot_http::resp_json(resp, 200, "{\"status\":\"ok\",\"service\":\"admingateway\"}");
        return;
    }
    if !starts_with(p, "/admingateway") {
        serve_admin_spa(req, resp);
        return;
    }

    var rid: u8[>..] = [];
    rid.append("admin_");
    crypto_im::rand_alnum(11, rid);
    kboot_http::resp_set_header(resp, "request-id", rid[..]);

    let sub = if p.len > 13 { p[13..] } else { "" };
    let now = kboot_ddd::now_ms();
    let body = req.body[..];

    // ---- Unauthenticated Login ----
    if sub == "/login" && req.method[..] == "POST" {
        var acc: u8[>..] = []; var pass: u8[>..] = [];
        let _ = json_util::body_str(body, "account", acc);
        let _ = json_util::body_str(body, "password", pass);
        if acc.len == 0 || pass.len == 0 {
            json_util::err_json(resp, 400, 17001, "param illegal");
            return;
        }
        var ph: u8[>..] = [];
        crypto_im::sha1_hex(pass[..], ph);
        let st, e = kboot_orm::db_prepare(db, "SELECT state, role_type FROM accounts WHERE account = ? AND password = ? LIMIT 1");
        if !e.is_ok() { json_util::err_json(resp, 200, 17002, "login failed"); return; }
        defer kboot_orm::sqlite_finalize(st);
        let _ = kboot_orm::sqlite_bind_text(st, 1, acc[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 2, ph[..]);
        if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW {
            json_util::err_json(resp, 200, 17002, "login failed");
            return;
        }
        let state = kboot_orm::sqlite_col_int(st, 0);
        let role_type = kboot_orm::sqlite_col_int(st, 1);
        if state != 0 {
            json_util::err_json(resp, 200, 17004, "account forbidden");
            return;
        }
        var tok: u8[>..] = [];
        let _ = crypto_im::sign_admin_jwt(acc[..], now / 1000, tok);
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "account", acc[..], false);
        json_util::jb_str(data, "authorization", tok[..], true);
        json_util::jb_str(data, "env", "private", true);
        json_util::jb_i64(data, "role_type", role_type, true);
        json_util::jb_bool(data, "is_commercial", false, true);
        data.push('}');
        json_util::ok_json(resp, data[..]);
        return;
    }

    // ---- Authenticated Admin Routes ----
    var cur_account: u8[>..] = [];
    if !check_admin_auth(db, req, cur_account) {
        json_util::err_json(resp, 401, 17003, "auth failed");
        return;
    }

    if sub == "/common/address" {
        json_util::ok_json(resp, "{\"original\":null,\"proxy\":null}");
        return;
    }

    if sub == "/imapiagent" {
        var method: u8[>..] = []; var akey: u8[>..] = []; var path: u8[>..] = []; var rbody: u8[>..] = [];
        json_util::body_str_def(body, "method", "GET", method);
        let _ = json_util::body_str(body, "app_key", akey);
        let _ = json_util::body_str(body, "path", path);
        json_util::body_str_def(body, "body", "", rbody);
        var app = store::AppInfo { .. };
        if !store::find_app_by_key(db, akey[..], app) {
            json_util::err_json(resp, 403, 17001, "app not found");
            return;
        }
        var nonce: u8[>..] = []; crypto_im::rand_alnum(12, nonce);
        var ts_s: u8[>..] = []; format(ts_s, now);
        var raw_sig: u8[>..] = []; format(raw_sig, app.app_secret[..], nonce[..], ts_s[..]);
        var sig: u8[>..] = []; crypto_im::sha1_hex(raw_sig[..], sig);
        var hdrs: u8[>..] = [];
        format(hdrs, "appkey: ", akey[..], "\r\nnonce: ", nonce[..], "\r\ntimestamp: ", ts_s[..], "\r\nsignature: ", sig[..], "\r\n");
        var target: u8[>..] = [];
        if starts_with(path[..], "/apigateway") { target.append(path[..]); }
        else { format(target, "/apigateway", path[..]); }
        var rh: u8[>..] = []; var rb: u8[>..] = [];
        let code = kboot_http::client_request("127.0.0.1", api_port, method[..], target[..],
            "application/json", hdrs[..], rbody[..], 3000, rh, rb);
        if code > 0 && rb.len > 0 {
            kboot_http::resp_json(resp, code, rb[..]);
        } else {
            json_util::err_json(resp, 502, 17000, "api gateway unavailable");
        }
        return;
    }

    // ---- Accounts ----
    if sub == "/accounts/list" {
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT account, state, role_type, parent_account, created_time, updated_time FROM accounts ORDER BY id DESC LIMIT 100");
        var first = true;
        if e.is_ok() {
            var a: u8[>..] = []; var pa: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, a); store::col_str(st, 3, pa);
                out.push('{');
                json_util::jb_str(out, "account", a[..], false);
                json_util::jb_i64(out, "state", kboot_orm::sqlite_col_int(st, 1), true);
                json_util::jb_i64(out, "role_type", kboot_orm::sqlite_col_int(st, 2), true);
                json_util::jb_str(out, "parent_account", pa[..], true);
                json_util::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 4), true);
                json_util::jb_i64(out, "updated_time", kboot_orm::sqlite_col_int(st, 5), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"has_more\":false,\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/accounts/add" {
        var acc: u8[>..] = []; var pass: u8[>..] = [];
        let _ = json_util::body_str(body, "account", acc);
        let _ = json_util::body_str(body, "password", pass);
        let rt = json_util::body_i64(body, "role_type", 1);
        if acc.len == 0 || pass.len == 0 { json_util::err_json(resp, 400, 17001, "param illegal"); return; }
        var ph: u8[>..] = []; crypto_im::sha1_hex(pass[..], ph);
        let st, e = kboot_orm::db_prepare(db, "INSERT INTO accounts(account, password, state, role_type, parent_account, created_time, updated_time) VALUES(?, ?, 0, ?, ?, ?, ?)");
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, acc[..]); let _ = kboot_orm::sqlite_bind_text(st, 2, ph[..]);
            let _ = kboot_orm::sqlite_bind_int(st, 3, rt); let _ = kboot_orm::sqlite_bind_text(st, 4, cur_account[..]);
            let _ = kboot_orm::sqlite_bind_int(st, 5, now); let _ = kboot_orm::sqlite_bind_int(st, 6, now);
            let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/accounts/updpass" {
        var acc: u8[>..] = []; var pass: u8[>..] = []; var npass: u8[>..] = [];
        let _ = json_util::body_str(body, "account", acc);
        let _ = json_util::body_str(body, "password", pass);
        let _ = json_util::body_str(body, "new_password", npass);
        if acc.len == 0 || npass.len == 0 { json_util::err_json(resp, 400, 17001, "param illegal"); return; }
        var oldh: u8[>..] = []; crypto_im::sha1_hex(pass[..], oldh);
        var newh: u8[>..] = []; crypto_im::sha1_hex(npass[..], newh);
        let st, e = kboot_orm::db_prepare(db, "UPDATE accounts SET password = ?, updated_time = ? WHERE account = ? AND password = ?");
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, newh[..]); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
            let _ = kboot_orm::sqlite_bind_text(st, 3, acc[..]); let _ = kboot_orm::sqlite_bind_text(st, 4, oldh[..]);
            let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/accounts/delete" || sub == "/accounts/disable" {
        var accs_nl: u8[>..] = [];
        json_util::body_str_array_nl(body, "accounts", accs_nl);
        let is_dis = json_util::body_i64(body, "is_disable", 1);
        var pos: i64 = 0;
        while pos < accs_nl.len {
            let nl = find(accs_nl[pos..], "\n");
            let end = if nl < 0 { accs_nl.len } else { pos + nl };
            let a = accs_nl[pos..end];
            if a.len > 0 && a != "admin" {
                if sub == "/accounts/delete" {
                    let st, e = kboot_orm::db_prepare(db, "DELETE FROM accounts WHERE account = ?");
                    if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, a); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
                } else {
                    let st, e = kboot_orm::db_prepare(db, "UPDATE accounts SET state = ?, updated_time = ? WHERE account = ?");
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_int(st, 1, is_dis); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                        let _ = kboot_orm::sqlite_bind_text(st, 3, a); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                    }
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    // ---- Apps ----
    if sub == "/apps/create" {
        var ak: u8[>..] = []; var aname: u8[>..] = []; var asec: u8[>..] = [];
        json_util::body_str_def(body, "app_key", "", ak);
        json_util::body_str_def(body, "app_name", "New App", aname);
        json_util::body_str_def(body, "app_secret", "", asec);
        let atype = json_util::body_i64(body, "app_type", 0) as! i32;
        var created = store::AppInfo { .. };
        let rc = store::create_app(db, ak[..], aname[..], asec[..], atype, created);
        if rc != 0 {
            json_util::err_json(resp, 200, rc, "create app failed");
            return;
        }
        var data: u8[>..] = [];
        format_app_info_json(db, created, data);
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/apps/list" {
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT app_key, app_type, app_name, max_user_count, created_time FROM apps ORDER BY id DESC LIMIT 100");
        var first = true;
        if e.is_ok() {
            var ak: u8[>..] = []; var an: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, ak); store::col_str(st, 2, an);
                let ucnt = store::count_app_users(db, ak[..]);
                out.push('{');
                json_util::jb_str(out, "app_key", ak[..], false);
                json_util::jb_i64(out, "app_type", kboot_orm::sqlite_col_int(st, 1), true);
                json_util::jb_str(out, "app_name", an[..], true);
                json_util::jb_i64(out, "max_user_count", kboot_orm::sqlite_col_int(st, 3), true);
                json_util::jb_i64(out, "cur_user_count", ucnt, true);
                json_util::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 4), true);
                json_util::jb_i64(out, "ended_time", 0, true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"has_more\":false,\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/info" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var a = store::AppInfo { .. };
        if !store::find_app_by_key(db, ak[..], a) {
            json_util::ok_null(resp);
            return;
        }
        var data: u8[>..] = [];
        format_app_info_json(db, a, data);
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/apps/alias/set" || sub == "/apps/wsurl/set" || sub == "/apps/appurl/set" || sub == "/apps/apiurl/set" {
        var ak: u8[>..] = []; var val: u8[>..] = [];
        let _ = json_util::body_str(body, "app_key", ak);
        if sub == "/apps/alias/set" { let _ = json_util::body_str(body, "alias", val); }
        else { let _ = json_util::body_str(body, "url", val); }
        let sql = if sub == "/apps/alias/set" { "UPDATE apps SET alias = ?, updated_time = ? WHERE app_key = ?" }
                  else if sub == "/apps/wsurl/set" { "UPDATE apps SET ws_url = ?, updated_time = ? WHERE app_key = ?" }
                  else if sub == "/apps/appurl/set" { "UPDATE apps SET app_url = ?, updated_time = ? WHERE app_key = ?" }
                  else { "UPDATE apps SET api_url = ?, updated_time = ? WHERE app_key = ?" };
        let st, e = kboot_orm::db_prepare(db, sql);
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, val[..]);
            let _ = kboot_orm::sqlite_bind_int(st, 2, now);
            let _ = kboot_orm::sqlite_bind_text(st, 3, ak[..]);
            let _ = kboot_orm::sqlite_step(st);
            kboot_orm::sqlite_finalize(st);
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/apps/configs/get" || sub == "/apps/configs/set" {
        var ak: u8[>..] = []; let _ = json_util::body_str(body, "app_key", ak);
        if sub == "/apps/configs/set" {
            let _ = store::set_app_config(db, ak[..], "configs", body);
            json_util::ok_null(resp);
        } else {
            var v: u8[>..] = [];
            if store::get_app_config(db, ak[..], "configs", v) && v.len > 0 {
                json_util::ok_json(resp, v[..]);
            } else {
                json_util::ok_json(resp, "{\"configs\":{}}");
            }
        }
        return;
    }

    // ---- Users / Bots ----
    if sub == "/apps/users/list" || sub == "/apps/bots/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var uid_q: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid_q);
        let want_bot = sub == "/apps/bots/list";
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let sql = if want_bot {
            "SELECT user_id, nickname, user_portrait, user_type, phone, email, login_account, status, created_time, updated_time FROM users WHERE app_key = ? AND user_type = 1 ORDER BY id DESC LIMIT 100"
        } else if uid_q.len > 0 {
            "SELECT user_id, nickname, user_portrait, user_type, phone, email, login_account, status, created_time, updated_time FROM users WHERE app_key = ? AND user_id = ? ORDER BY id DESC LIMIT 100"
        } else {
            "SELECT user_id, nickname, user_portrait, user_type, phone, email, login_account, status, created_time, updated_time FROM users WHERE app_key = ? AND user_type != 1 ORDER BY id DESC LIMIT 100"
        };
        let st, e = kboot_orm::db_prepare(db, sql);
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]);
            if !want_bot && uid_q.len > 0 { let _ = kboot_orm::sqlite_bind_text(st, 2, uid_q[..]); }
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

    if sub == "/apps/users/ban" || sub == "/apps/users/unban" {
        var ak: u8[>..] = []; let _ = json_util::body_str(body, "app_key", ak);
        var uids_nl: u8[>..] = []; json_util::body_obj_field_array_nl(body, "items", "user_id", uids_nl);
        var pos: i64 = 0;
        while ak.len > 0 && pos < uids_nl.len {
            let nl = find(uids_nl[pos..], "\n");
            let end = if nl < 0 { uids_nl.len } else { pos + nl };
            let uid = uids_nl[pos..end];
            if uid.len > 0 {
                if sub == "/apps/users/ban" {
                    let st, e = kboot_orm::db_prepare(db, "INSERT OR REPLACE INTO ban_users(app_key, user_id, end_time, scope_key, created_time) VALUES(?, ?, 0, 'default', ?)");
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]); let _ = kboot_orm::sqlite_bind_text(st, 2, uid);
                        let _ = kboot_orm::sqlite_bind_int(st, 3, now); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                    }
                    let st2, e2 = kboot_orm::db_prepare(db, "UPDATE users SET status = 1 WHERE app_key = ? AND user_id = ?");
                    if e2.is_ok() { let _ = kboot_orm::sqlite_bind_text(st2, 1, ak[..]); let _ = kboot_orm::sqlite_bind_text(st2, 2, uid); let _ = kboot_orm::sqlite_step(st2); kboot_orm::sqlite_finalize(st2); }
                    if ws_port > 0 {
                        var kb: u8[>..] = []; kb.push('{');
                        json_util::jb_str(kb, "app_key", ak[..], false);
                        json_util::jb_str(kb, "user_id", uid, true);
                        json_util::jb_str(kb, "ext", "banned", true);
                        kb.push('}');
                        var rh: u8[>..] = []; var rb: u8[>..] = [];
                        let _ = kboot_http::client_request("127.0.0.1", ws_port, "POST", "/internal/kick", "application/json", "", kb[..], 1500, rh, rb);
                    }
                } else {
                    let st, e = kboot_orm::db_prepare(db, "DELETE FROM ban_users WHERE app_key = ? AND user_id = ?");
                    if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]); let _ = kboot_orm::sqlite_bind_text(st, 2, uid); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
                    let st2, e2 = kboot_orm::db_prepare(db, "UPDATE users SET status = 0 WHERE app_key = ? AND user_id = ?");
                    if e2.is_ok() { let _ = kboot_orm::sqlite_bind_text(st2, 1, ak[..]); let _ = kboot_orm::sqlite_bind_text(st2, 2, uid); let _ = kboot_orm::sqlite_step(st2); kboot_orm::sqlite_finalize(st2); }
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/apps/bots/add" || sub == "/apps/bots/update" {
        var ak: u8[>..] = []; var bid: u8[>..] = []; var nick: u8[>..] = []; var av: u8[>..] = [];
        let _ = json_util::body_str(body, "app_key", ak);
        if !json_util::body_str(body, "bot_id", bid) { let _ = json_util::body_str(body, "user_id", bid); }
        json_util::body_str_def(body, "nickname", bid[..], nick);
        json_util::body_str_def(body, "avatar", "", av);
        if ak.len > 0 && bid.len > 0 {
            let _ = store::upsert_user(db, ak[..], bid[..], nick[..], av[..], 1, "{}");
        }
        json_util::ok_null(resp);
        return;
    }

    // ---- Groups ----
    if sub == "/apps/groups/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT group_id, group_name, group_portrait, created_time, (SELECT COUNT(1) FROM group_members m WHERE m.app_key = groups.app_key AND m.group_id = groups.group_id) FROM groups WHERE app_key = ? ORDER BY id DESC LIMIT 100");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]);
            var gid: u8[>..] = []; var gn: u8[>..] = []; var gp: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, gid); store::col_str(st, 1, gn); store::col_str(st, 2, gp);
                out.push('{');
                json_util::jb_str(out, "group_id", gid[..], false);
                json_util::jb_str(out, "group_name", gn[..], true);
                json_util::jb_str(out, "group_portrait", gp[..], true);
                json_util::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 3), true);
                json_util::jb_i64(out, "member_count", kboot_orm::sqlite_col_int(st, 4), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/groups/dissolve" {
        var ak: u8[>..] = []; let _ = json_util::body_str(body, "app_key", ak);
        var gids_nl: u8[>..] = []; json_util::body_str_array_nl(body, "group_ids", gids_nl);
        var pos: i64 = 0;
        while ak.len > 0 && pos < gids_nl.len {
            let nl = find(gids_nl[pos..], "\n");
            let end = if nl < 0 { gids_nl.len } else { pos + nl };
            let gid = gids_nl[pos..end];
            if gid.len > 0 { store::dissolve_group(db, ak[..], gid); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    // ---- Conversations & History Messages ----
    if sub == "/apps/convers/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT sender_id, target_id, channel_type, MAX(msg_time) as t FROM messages WHERE app_key = ? AND is_delete = 0 GROUP BY conver_id, channel_type ORDER BY t DESC LIMIT 50");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]);
            var sid: u8[>..] = []; var tid: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, sid); store::col_str(st, 1, tid);
                let ct = kboot_orm::sqlite_col_int(st, 2);
                let t = kboot_orm::sqlite_col_int(st, 3);
                var su = store::UserRecord { .. };
                if !store::find_user(db, ak[..], sid[..], su) { su.user_id.append(sid[..]); su.nickname.append(sid[..]); }
                out.push('{');
                json_util::jb_i64(out, "channel_type", ct, false);
                json_util::jb_i64(out, "time", t, true);
                out.append(",\"sender\":"); store::format_user_obj_json(su, out);
                if ct == 2 {
                    var g = store::GroupRecord { .. };
                    let _ = store::find_group(db, ak[..], tid[..], g);
                    out.append(",\"group\":{");
                    json_util::jb_str(out, "group_id", tid[..], false);
                    json_util::jb_str(out, "group_name", g.group_name[..], true);
                    json_util::jb_i64(out, "member_count", g.member_count, true);
                    out.push('}');
                } else {
                    var ru = store::UserRecord { .. };
                    if !store::find_user(db, ak[..], tid[..], ru) { ru.user_id.append(tid[..]); ru.nickname.append(tid[..]); }
                    out.append(",\"receiver\":"); store::format_user_obj_json(ru, out);
                }
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("]}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/historymsgs/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var fid: u8[>..] = []; let _ = kboot_http::req_query(req, "from_id", fid);
        var tid: u8[>..] = []; let _ = kboot_http::req_query(req, "target_id", tid);
        var ct_s: u8[>..] = []; let _ = kboot_http::req_query(req, "channel_type", ct_s);
        let ctype = json_util::parse_i64_or(ct_s[..], 1) as! i32;
        var conv_id: u8[>..] = [];
        store::make_conver_id(fid[..], tid[..], ctype, conv_id);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT sender_id, msg_id, msg_time, msg_type, msg_content FROM messages WHERE app_key = ? AND conver_id = ? AND channel_type = ? AND is_delete = 0 ORDER BY msg_time DESC LIMIT 50");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]);
            let _ = kboot_orm::sqlite_bind_text(st, 2, conv_id[..]);
            let _ = kboot_orm::sqlite_bind_int(st, 3, ctype);
            var sid: u8[>..] = []; var mid: u8[>..] = []; var mt: u8[>..] = []; var mc: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, sid); store::col_str(st, 1, mid);
                let mtime = kboot_orm::sqlite_col_int(st, 2);
                store::col_str(st, 3, mt); store::col_str(st, 4, mc);
                var su = store::UserRecord { .. };
                if !store::find_user(db, ak[..], sid[..], su) { su.user_id.append(sid[..]); su.nickname.append(sid[..]); }
                out.push('{');
                out.append("\"sender\":"); store::format_user_obj_json(su, out);
                json_util::jb_str(out, "msg_id", mid[..], true);
                json_util::jb_i64(out, "msg_time", mtime, true);
                json_util::jb_str(out, "msg_type", mt[..], true);
                json_util::jb_str(out, "msg_content", mc[..], true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("]}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/historymsgs/recall" {
        var ak: u8[>..] = []; var mid: u8[>..] = [];
        let _ = json_util::body_str(body, "app_key", ak);
        let _ = json_util::body_str(body, "msg_id", mid);
        if ak.len > 0 && mid.len > 0 { let _ = store::recall_message(db, ak[..], mid[..]); }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/apps/historymsgs/del" {
        var ak: u8[>..] = []; let _ = json_util::body_str(body, "app_key", ak);
        var mids_nl: u8[>..] = []; json_util::body_obj_field_array_nl(body, "msgs", "msg_id", mids_nl);
        var pos: i64 = 0;
        while ak.len > 0 && pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 { store::delete_message(db, ak[..], mid); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    // ---- Sensitive Words ----
    if sub == "/apps/sensitivewords/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT id, word, word_type FROM sensitive_words WHERE app_key = ? ORDER BY id DESC LIMIT 200");
        var cnt: i64 = 0;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]);
            var w: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if cnt > 0 { out.push(','); }
                store::col_str(st, 1, w);
                out.push('{');
                json_util::jb_i64(out, "id", kboot_orm::sqlite_col_int(st, 0), false);
                json_util::jb_str(out, "word", w[..], true);
                json_util::jb_i64(out, "word_type", kboot_orm::sqlite_col_int(st, 2), true);
                out.push('}');
                cnt += 1;
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"total\":");
        format(out, cnt);
        out.push('}');
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/sensitivewords/add" {
        var ak: u8[>..] = []; var w: u8[>..] = [];
        let _ = json_util::body_str(body, "app_key", ak);
        let _ = json_util::body_str(body, "word", w);
        let wt = json_util::body_i64(body, "word_type", 1);
        if ak.len > 0 && w.len > 0 {
            let st, e = kboot_orm::db_prepare(db, "INSERT OR REPLACE INTO sensitive_words(app_key, word, word_type, created_time) VALUES(?, ?, ?, ?)");
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]); let _ = kboot_orm::sqlite_bind_text(st, 2, w[..]);
                let _ = kboot_orm::sqlite_bind_int(st, 3, wt); let _ = kboot_orm::sqlite_bind_int(st, 4, now);
                let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
            }
        } else if ak.len > 0 {
            var words_nl: u8[>..] = [];
            json_util::body_obj_field_array_nl(body, "words", "word", words_nl);
            var pos: i64 = 0;
            while pos < words_nl.len {
                let nl = find(words_nl[pos..], "\n");
                let end = if nl < 0 { words_nl.len } else { pos + nl };
                let ww = words_nl[pos..end];
                if ww.len > 0 {
                    let st, e = kboot_orm::db_prepare(db, "INSERT OR REPLACE INTO sensitive_words(app_key, word, word_type, created_time) VALUES(?, ?, ?, ?)");
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]); let _ = kboot_orm::sqlite_bind_text(st, 2, ww);
                        let _ = kboot_orm::sqlite_bind_int(st, 3, wt); let _ = kboot_orm::sqlite_bind_int(st, 4, now);
                        let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                    }
                }
                if nl < 0 { break; }
                pos = end + 1;
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/apps/sensitivewords/delete" {
        var ak: u8[>..] = []; let _ = json_util::body_str(body, "app_key", ak);
        var ws_nl: u8[>..] = []; json_util::body_str_array_nl(body, "words", ws_nl);
        var pos: i64 = 0;
        while ak.len > 0 && pos < ws_nl.len {
            let nl = find(ws_nl[pos..], "\n");
            let end = if nl < 0 { ws_nl.len } else { pos + nl };
            let w = ws_nl[pos..end];
            if w.len > 0 {
                let st, e = kboot_orm::db_prepare(db, "DELETE FROM sensitive_words WHERE app_key = ? AND word = ?");
                if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]); let _ = kboot_orm::sqlite_bind_text(st, 2, w); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/apps/eventsubconfig/set" || sub == "/apps/eventsubconfig/get" {
        if sub == "/apps/eventsubconfig/set" {
            var ak: u8[>..] = []; let _ = json_util::body_str(body, "app_key", ak);
            if ak.len > 0 { let _ = store::set_app_config(db, ak[..], "event_sub_config", body); }
            json_util::ok_null(resp);
        } else {
            var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
            var v: u8[>..] = [];
            if store::get_app_config(db, ak[..], "event_sub_config", v) && v.len > 0 {
                json_util::ok_json(resp, v[..]);
            } else {
                json_util::ok_json(resp, "{\"event_sub_url\":\"\",\"event_sub_auth\":\"\"}");
            }
        }
        return;
    }

    if starts_with(sub, "/apps/statistic/") {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        let stype = if sub == "/apps/statistic/msg" || sub == "/apps/statistic/msgrealtime" { "msg" }
                    else if sub == "/apps/statistic/userreg" { "userreg" }
                    else if sub == "/apps/statistic/useractivity" { "useractivity" }
                    else { "connect" };
        var out: u8[>..] = [];
        ext_store::query_stats_json(db, ak[..], stype, out);
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/serverlogs/userconnect" || sub == "/apps/serverlogs/connect" || sub == "/apps/serverlogs/business" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        var sess: u8[>..] = []; let _ = kboot_http::req_query(req, "session", sess);
        let kind = if sub == "/apps/serverlogs/userconnect" { "userconnect" } else if sub == "/apps/serverlogs/connect" { "connect" } else { "business" };
        var out: u8[>..] = [];
        ext_store::query_connect_logs_json(db, ak[..], kind, uid[..], sess[..], out);
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/interceptors/add" || sub == "/apps/interceptors/update" || sub == "/apps/interceptors/delete" || sub == "/apps/interceptors/list" {
        if sub == "/apps/interceptors/list" {
            var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
            var out: u8[>..] = []; out.append("{\"items\":[");
            let st, e = kboot_orm::db_prepare(db, "SELECT id, name, sort, is_async, request_url, interceptor_type, conf_json FROM interceptors WHERE app_key = ? ORDER BY sort ASC, id ASC");
            var first = true;
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]);
                var nm: u8[>..] = []; var url: u8[>..] = []; var cf: u8[>..] = [];
                while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                    if !first { out.push(','); }
                    first = false;
                    store::col_str(st, 1, nm); store::col_str(st, 4, url); store::col_str(st, 6, cf);
                    out.push('{');
                    json_util::jb_i64(out, "id", kboot_orm::sqlite_col_int(st, 0), false);
                    json_util::jb_str(out, "name", nm[..], true);
                    json_util::jb_i64(out, "sort", kboot_orm::sqlite_col_int(st, 2), true);
                    json_util::jb_i64(out, "is_async", kboot_orm::sqlite_col_int(st, 3), true);
                    json_util::jb_str(out, "request_url", url[..], true);
                    json_util::jb_i64(out, "interceptor_type", kboot_orm::sqlite_col_int(st, 5), true);
                    json_util::jb_str(out, "conf", cf[..], true);
                    out.push('}');
                }
                kboot_orm::sqlite_finalize(st);
            }
            out.append("]}");
            json_util::ok_json(resp, out[..]);
            return;
        }
        var ak: u8[>..] = []; let _ = json_util::body_str(body, "app_key", ak);
        if sub == "/apps/interceptors/add" {
            var nm: u8[>..] = []; var url: u8[>..] = [];
            json_util::body_str_def(body, "name", "rule", nm);
            json_util::body_str_def(body, "request_url", "", url);
            let itype = json_util::body_i64(body, "interceptor_type", 1);
            let sort = json_util::body_i64(body, "sort", 0);
            let st, e = kboot_orm::db_prepare(db, "INSERT INTO interceptors(app_key, name, sort, is_async, request_url, interceptor_type, conf_json, created_time) VALUES(?, ?, ?, 0, ?, ?, ?, ?)");
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]); let _ = kboot_orm::sqlite_bind_text(st, 2, nm[..]);
                let _ = kboot_orm::sqlite_bind_int(st, 3, sort); let _ = kboot_orm::sqlite_bind_text(st, 4, url[..]);
                let _ = kboot_orm::sqlite_bind_int(st, 5, itype); let _ = kboot_orm::sqlite_bind_text(st, 6, body);
                let _ = kboot_orm::sqlite_bind_int(st, 7, now); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
            }
        } else if sub == "/apps/interceptors/delete" {
            let iid = json_util::body_i64(body, "id", 0);
            if iid > 0 {
                let st, e = kboot_orm::db_prepare(db, "DELETE FROM interceptors WHERE app_key = ? AND id = ?");
                if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]); let _ = kboot_orm::sqlite_bind_int(st, 2, iid); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/apps/applications/add" || sub == "/apps/applications/update" || sub == "/apps/applications/delete" || sub == "/apps/applications/list" {
        if sub == "/apps/applications/list" {
            var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
            var out: u8[>..] = []; out.append("{\"items\":[");
            let st, e = kboot_orm::db_prepare(db, "SELECT app_id, app_name, app_icon, app_url, app_order FROM applications WHERE app_key = ? ORDER BY app_order ASC, id ASC");
            var first = true;
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]);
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
        var ak: u8[>..] = []; var aid: u8[>..] = []; var an: u8[>..] = []; var ai: u8[>..] = []; var au: u8[>..] = [];
        let _ = json_util::body_str(body, "app_key", ak);
        json_util::body_str_def(body, "app_id", "", aid);
        if aid.len == 0 { crypto_im::rand_alnum(10, aid); }
        json_util::body_str_def(body, "app_name", "", an);
        json_util::body_str_def(body, "app_icon", "", ai);
        json_util::body_str_def(body, "app_url", "", au);
        let ord = json_util::body_i64(body, "app_order", 0);
        if sub == "/apps/applications/add" || sub == "/apps/applications/update" {
            let st, e = kboot_orm::db_prepare(db, "INSERT OR REPLACE INTO applications(app_key, app_id, app_name, app_icon, app_url, app_order, created_time) VALUES(?, ?, ?, ?, ?, ?, ?)");
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]); let _ = kboot_orm::sqlite_bind_text(st, 2, aid[..]);
                let _ = kboot_orm::sqlite_bind_text(st, 3, an[..]); let _ = kboot_orm::sqlite_bind_text(st, 4, ai[..]);
                let _ = kboot_orm::sqlite_bind_text(st, 5, au[..]); let _ = kboot_orm::sqlite_bind_int(st, 6, ord);
                let _ = kboot_orm::sqlite_bind_int(st, 7, now); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
            }
        } else {
            var aids_nl: u8[>..] = []; json_util::body_str_array_nl(body, "app_ids", aids_nl);
            var pos: i64 = 0;
            while pos < aids_nl.len {
                let nl = find(aids_nl[pos..], "\n");
                let end = if nl < 0 { aids_nl.len } else { pos + nl };
                let id_s = aids_nl[pos..end];
                if id_s.len > 0 {
                    let st, e = kboot_orm::db_prepare(db, "DELETE FROM applications WHERE app_key = ? AND app_id = ?");
                    if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]); let _ = kboot_orm::sqlite_bind_text(st, 2, id_s); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
                }
                if nl < 0 { break; }
                pos = end + 1;
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/apps/monitor/performance/nodes" {
        var out: u8[>..] = [];
        format(out, "{\"items\":[{\"node_name\":\"im-k-node-1\",\"host\":\"127.0.0.1\",\"ws_port\":", ws_port, "}]}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if starts_with(sub, "/apps/monitor/performance/") || starts_with(sub, "/apps/clientlogs/") {
        json_util::ok_json(resp, "{\"items\":[]}");
        return;
    }

    if ends_with(sub, "/set") || ends_with(sub, "/upload") {
        var ak: u8[>..] = []; let _ = json_util::body_str(body, "app_key", ak);
        if ak.len > 0 { let _ = store::set_app_config(db, ak[..], sub, body); }
        json_util::ok_null(resp);
        return;
    }
    if ends_with(sub, "/get") || ends_with(sub, "/list") {
        if ends_with(sub, "/list") { json_util::ok_json(resp, "{\"items\":[]}"); }
        else { json_util::ok_json(resp, "{}"); }
        return;
    }

    json_util::ok_null(resp);
}
