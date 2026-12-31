// KChat Server Interfaces Layer: Admin Management Service (:9004, /admin/api/*).

namespace admin_gateway;

import std;
import os;
import json;
import kboot_ddd;
import kboot_http;
import kboot_orm;
import server.domain.types;
import server.domain.admin_policy;
import server.domain.admin_page;
import server.infrastructure.admin_directory;
import server.infrastructure.admin_metrics;
import server.infrastructure.admin_mutations;
import server.domain.interceptor;
import server.infrastructure.interceptors;
import server.interfaces.admin_console;
import server.application.admission_service;
import server.interfaces.admission_http;
import server.domain.json_codec;
import server.domain.token;
import server.infrastructure.id_gen;
import server.infrastructure.chat_repo;
import server.infrastructure.admission_repo;
import server.infrastructure.ext_repo;
import server.application.auth_service;
import server.interfaces.http_envelope;
import server.interfaces.api_gateway;

fn check_admin_auth(db: const kboot_orm::Db&, req: const kboot_http::Request&,
                    account_out: u8[>..]&) -> bool {
    var auth = trim(kboot_http::req_header(req, "Authorization"));
    if auth.len == 0 {
        let cookies = kboot_http::req_header(req, "Cookie");
        let marker = "kchat_admin=";
        let at = find(cookies, marker);
        if at >= 0 {
            let start = at + marker.len;
            let end = find(cookies[start..], ";");
            auth = trim(if end < 0 { cookies[start..] } else { cookies[start..start + end] });
        }
    }
    let nonce = trim(kboot_http::req_header(req, "x-kchat-nonce"));
    let ts = trim(kboot_http::req_header(req, "x-kchat-timestamp"));
    let sig = trim(kboot_http::req_header(req, "x-kchat-signature"));
    return auth_service::verify_admin_credentials(db, auth, nonce, ts, sig, account_out);
}

fn format_app_info_json(db: const kboot_orm::Db&, a: const types::AppInfo&, out: u8[>..]&) {
    let cur_users = chat_repo::count_app_users(db, a.app_key[..]);
    out.push('{');
    json_codec::jb_i64(out, "app_type", a.app_type, false);
    json_codec::jb_str(out, "app_name", a.app_name[..], true);
    json_codec::jb_i64(out, "created_time", a.created_time, true);
    json_codec::jb_i64(out, "updated_time", a.updated_time, true);
    json_codec::jb_str(out, "app_key", a.app_key[..], true);
    json_codec::jb_str(out, "app_secret", a.app_secret[..], true);
    json_codec::jb_i64(out, "app_status", a.app_status, true);
    json_codec::jb_str(out, "alias", a.alias[..], true);
    json_codec::jb_str(out, "ws_url", a.ws_url[..], true);
    json_codec::jb_str(out, "api_url", a.api_url[..], true);
    json_codec::jb_str(out, "app_url", a.app_url[..], true);
    json_codec::jb_i64(out, "max_user_count", a.max_user_count, true);
    json_codec::jb_i64(out, "cur_user_count", cur_users, true);
    json_codec::jb_raw(out, "config_fields", "{}", true);
    json_codec::jb_i64(out, "expired_time", 0, true);
    out.push('}');
}

fn read_page(req: const kboot_http::Request&, resp: kboot_http::Response&, page: admin_page::Page&, reviews: bool = false) -> bool {
    var size: u8[>..] = [];
    var cursor: u8[>..] = [];
    if kboot_http::req_query(req, "limit", size) { page.size = json_codec::parse_i64_or(size[..], -1); }
    if kboot_http::req_query(req, "offset", cursor) && cursor.len > 0 {
        if reviews && cursor[0] == 'r' {
            page.pending = false;
            page.before_id = json_codec::parse_i64_or(cursor[1..], -1);
        } else {
            page.before_id = json_codec::parse_i64_or(cursor[..], -1);
        }
    }
    if admin_page::accepts(page.size, page.before_id) { return true; }
    http_envelope::err_json(resp, 400, 17001, "invalid list limit or cursor");
    return false;
}

fn dispatch(db: const kboot_orm::Db&, api_port: i32, ws_port: i32,
            req: const kboot_http::Request&, resp: kboot_http::Response&) {
    http_envelope::cors_headers(req, resp);
    if req.method[..] == "OPTIONS" {
        kboot_http::resp_empty(resp, 204);
        return;
    }
    let p = req.path[..];
    if p == "/health" || p == "/healthz" {
        kboot_http::resp_json(resp, 200, "{\"status\":\"ok\",\"service\":\"kchat-admin\"}");
        return;
    }
    let is_page = p == "/admin" || p == "/admin/";
    let is_icon = p == "/admin/kchat.png";
    let is_backdrop = p == "/admin/auth-bg.png";
    let is_asset = p == "/admin/console.js" || p == "/admin/console.css" || is_icon || is_backdrop;
    if !is_page && !is_asset && !starts_with(p, "/admin/api/") {
        http_envelope::err_json(resp, 404, 10000, "not found");
        return;
    }

    var rid: u8[>..] = [];
    rid.append("kchat_admin_");
    id_gen::rand_alnum(11, rid);
    kboot_http::resp_set_header(resp, "x-kchat-request-id", rid[..]);

    let sub = if !is_page && !is_asset { p[10..] } else { "" };
    let now = kboot_ddd::now_ms();
    let body = req.body[..];

    kboot_http::resp_set_header(resp, "Cache-Control", "no-store");
    kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
    if req.method[..] == "GET" && (is_page || is_asset) {
        kboot_http::resp_set_header(resp, "Content-Security-Policy", "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'");
        if is_page { kboot_http::resp_bytes(resp, 200, "text/html; charset=utf-8", admin_console::page()); }
        else if is_icon { kboot_http::resp_bytes(resp, 200, "image/png", embed_file("../../assets/kchat-flat-128.png")); }
        else if is_backdrop { kboot_http::resp_bytes(resp, 200, "image/png", embed_file("../../assets/auth-bg.png")); }
        else if p == "/admin/console.css" { kboot_http::resp_bytes(resp, 200, "text/css; charset=utf-8", admin_console::styles()); }
        else { kboot_http::resp_bytes(resp, 200, "text/javascript; charset=utf-8", admin_console::script()); }
        return;
    }

    // ---- Unauthenticated Login ----
    if sub == "/login" && req.method[..] == "POST" {
        var acc: u8[>..] = []; var pass: u8[>..] = [];
        let _ = json_codec::body_str(body, "account", acc);
        let _ = json_codec::body_str(body, "password", pass);
        if acc.len == 0 || pass.len == 0 {
            http_envelope::err_json(resp, 400, 17001, "param illegal");
            return;
        }
        var ph: u8[>..] = [];
        token::sha1_hex(pass[..], ph);
        let st, e = kboot_orm::db_prepare(db, "SELECT state, role_type FROM accounts WHERE account = ? AND password = ? LIMIT 1");
        if !e.is_ok() { http_envelope::err_json(resp, 200, 17002, "login failed"); return; }
        defer kboot_orm::sqlite_finalize(st);
        let _ = kboot_orm::sqlite_bind_text(st, 1, acc[..]);
        let _ = kboot_orm::sqlite_bind_text(st, 2, ph[..]);
        if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW {
            http_envelope::err_json(resp, 200, 17002, "login failed");
            return;
        }
        let state = kboot_orm::sqlite_col_int(st, 0);
        let role_type = kboot_orm::sqlite_col_int(st, 1);
        if state != 0 {
            http_envelope::err_json(resp, 200, 17004, "account forbidden");
            return;
        }
        var tok: u8[>..] = [];
        let _ = auth_service::sign_admin_token(acc[..], now / 1000, tok);
        kboot_http::resp_set_header(resp, "Set-Cookie", str("kchat_admin=", tok[..], "; Path=/admin; Max-Age=86400; HttpOnly; Secure; SameSite=Strict"));
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "account", acc[..], false);
        // The credential is HttpOnly. The browser receives identity metadata only.
        json_codec::jb_str(data, "env", "private", true);
        json_codec::jb_i64(data, "role_type", role_type, true);
        json_codec::jb_bool(data, "is_commercial", false, true);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }
    if sub == "/logout" && req.method[..] == "POST" {
        kboot_http::resp_set_header(resp, "Set-Cookie", "kchat_admin=; Path=/admin; Max-Age=0; HttpOnly; Secure; SameSite=Strict");
        http_envelope::ok_json(resp, "{}");
        return;
    }

    // ---- Authenticated Admin Routes ----
    var cur_account: u8[>..] = [];
    if !check_admin_auth(db, req, cur_account) {
        http_envelope::err_json(resp, 401, 17003, "auth failed");
        return;
    }

    if sub == "/session" && req.method[..] == "GET" {
        var role: i64 = 1;
        let st, e = kboot_orm::db_prepare(db, "SELECT role_type FROM accounts WHERE account = ? LIMIT 1");
        if e.is_ok() {
            defer kboot_orm::sqlite_finalize(st);
            let _ = kboot_orm::sqlite_bind_text(st, 1, cur_account[..]);
            if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW { role = kboot_orm::sqlite_col_int(st, 0); }
        }
        var data: u8[>..] = [];
        data.push('{'); json_codec::jb_str(data, "account", cur_account[..], false);
        json_codec::jb_i64(data, "role_type", role, true); data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/common/address" {
        http_envelope::ok_json(resp, "{\"original\":null,\"proxy\":null}");
        return;
    }

    if sub == "/imapiagent" {
        var method: u8[>..] = []; var akey: u8[>..] = []; var path: u8[>..] = []; var rbody: u8[>..] = [];
        json_codec::body_str_def(body, "method", "GET", method);
        let _ = json_codec::body_str(body, "app_key", akey);
        let _ = json_codec::body_str(body, "path", path);
        json_codec::body_str_def(body, "body", "", rbody);
        var app = types::AppInfo { .. };
        if !chat_repo::find_app_by_key(db, akey[..], app) {
            http_envelope::err_json(resp, 403, 17001, "app not found");
            return;
        }
        var nonce: u8[>..] = []; id_gen::rand_alnum(12, nonce);
        var ts_s: u8[>..] = []; format(ts_s, now);
        var raw_sig: u8[>..] = []; format(raw_sig, app.app_secret[..], nonce[..], ts_s[..]);
        var sig: u8[>..] = []; token::sha1_hex(raw_sig[..], sig);
        var hdrs: u8[>..] = [];
        format(hdrs, "x-kchat-app: ", akey[..], "\r\nx-kchat-nonce: ", nonce[..], "\r\nx-kchat-timestamp: ", ts_s[..], "\r\nx-kchat-signature: ", sig[..], "\r\n");
        var target: u8[>..] = [];
        if starts_with(path[..], "/kchat/api") { target.append(path[..]); }
        else { format(target, "/kchat/api", path[..]); }
        var rh: u8[>..] = []; var rb: u8[>..] = [];
        let code = kboot_http::client_request("127.0.0.1", api_port, method[..], target[..],
            "application/json", hdrs[..], rbody[..], 3000, rh, rb);
        if code > 0 && rb.len > 0 {
            kboot_http::resp_json(resp, code, rb[..]);
        } else {
            http_envelope::err_json(resp, 502, 17000, "api gateway unavailable");
        }
        return;
    }

    // ---- Accounts ----
    if sub == "/accounts/list" {
        var page = admin_page::Page { .. };
        if !read_page(req, resp, page) { return; }
        var out: u8[>..] = [];
        if !admin_directory::accounts(db, page, out) {
            http_envelope::err_json(resp, 503, 17000, "directory unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    var cur_role: i64 = -1;
    let policy_route = sub == "/apps/admission-policies" || sub == "/apps/registration-requests" || sub == "/apps/registration-requests/decisions";
    let change_rule = sub == "/apps/interceptors/add" || sub == "/apps/interceptors/update" || sub == "/apps/interceptors/delete";
    if policy_route || change_rule ||
       sub == "/accounts/add" || sub == "/accounts/delete" || sub == "/accounts/disable" {
        let rst, re = kboot_orm::db_prepare(db, "SELECT role_type FROM accounts WHERE account = ? LIMIT 1");
        if re.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(rst, 1, cur_account[..]);
            if kboot_orm::sqlite_step(rst) == kboot_orm::SQLITE_ROW { cur_role = kboot_orm::sqlite_col_int(rst, 0); }
            kboot_orm::sqlite_finalize(rst);
        }
        if !admin_policy::can_manage_accounts(cur_role) { http_envelope::err_json(resp, 403, 17005, "superadmin required"); return; }
    }

    if policy_route {
        var ak: u8[>..] = [];
        let _ = kboot_http::req_query(req, "appKey", ak);
        var login: i64 = 0; var mode: i64 = 0;
        if ak.len == 0 || !admission_repo::settings(db, ak[..], login, mode) {
            http_envelope::err_json(resp, 404, 17001, "application unavailable");
            return;
        }
        var out: u8[>..] = [];
        if sub == "/apps/admission-policies" && (req.method[..] == "GET" || req.method[..] == "POST") {
            if req.method[..] == "POST" {
                login = json_codec::body_i64(body, "loginEnabled", -1);
                mode = json_codec::body_i64(body, "registrationMode", -1);
                if !admin_policy::valid_settings(login, mode) {
                    http_envelope::err_json(resp, 400, 17001, "invalid admission policy");
                    return;
                }
                if !admission_repo::save(db, ak[..], login, mode, cur_account[..], now) {
                    http_envelope::err_json(resp, 503, 17000, "policy update failed");
                    return;
                }
            }
            out.push('{');
            json_codec::jb_i64(out, "loginEnabled", login, false);
            json_codec::jb_i64(out, "registrationMode", mode, true);
            out.push('}');
            http_envelope::ok_json(resp, out[..]);
        } else if sub == "/apps/registration-requests" && req.method[..] == "GET" {
            var page = admin_page::Page { .. };
            if !read_page(req, resp, page, true) { return; }
            if !admission_repo::requests(db, ak[..], page, out) {
                http_envelope::err_json(resp, 503, 17000, "review list unavailable");
                return;
            }
            http_envelope::ok_json(resp, out[..]);
        } else if sub == "/apps/registration-requests/decisions" && req.method[..] == "POST" {
            let request_id = json_codec::body_i64(body, "requestId", 0);
            let decision = json_codec::body_i64(body, "decision", 0);
            if request_id <= 0 || !admin_policy::review_allowed(cur_role, decision) {
                http_envelope::err_json(resp, 400, 17001, "invalid review");
                return;
            }
            if !admission_repo::decide(db, ak[..], request_id, decision, cur_account[..], now) {
                http_envelope::err_json(resp, 409, 17001, "request no longer pending");
                return;
            }
            http_envelope::ok_null(resp);
        } else { http_envelope::err_json(resp, 405, 17001, "method not allowed"); }
        return;
    }

    if sub == "/accounts/add" {
        var acc: u8[>..] = []; var pass: u8[>..] = [];
        let _ = json_codec::body_str(body, "account", acc);
        let _ = json_codec::body_str(body, "password", pass);
        let rt = json_codec::body_i64(body, "role_type", 1);
        if acc.len == 0 || pass.len == 0 { http_envelope::err_json(resp, 400, 17001, "param illegal"); return; }
        var ph: u8[>..] = []; token::sha1_hex(pass[..], ph);
        let st, e = kboot_orm::db_prepare(db, "INSERT INTO accounts(account, password, state, role_type, parent_account, created_time, updated_time) VALUES(?, ?, 0, ?, ?, ?, ?)");
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, acc[..]); let _ = kboot_orm::sqlite_bind_text(st, 2, ph[..]);
            let _ = kboot_orm::sqlite_bind_int(st, 3, rt); let _ = kboot_orm::sqlite_bind_text(st, 4, cur_account[..]);
            let _ = kboot_orm::sqlite_bind_int(st, 5, now); let _ = kboot_orm::sqlite_bind_int(st, 6, now);
            let inserted = kboot_orm::sqlite_step(st);
            kboot_orm::sqlite_finalize(st);
            if inserted != kboot_orm::SQLITE_DONE {
                http_envelope::err_json(resp, 409, 17001, "account creation failed");
                return;
            }
        } else {
            http_envelope::err_json(resp, 500, 17000, "account storage unavailable");
            return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/accounts/updpass" {
        var acc: u8[>..] = []; var pass: u8[>..] = []; var npass: u8[>..] = [];
        let _ = json_codec::body_str(body, "account", acc);
        let _ = json_codec::body_str(body, "password", pass);
        let _ = json_codec::body_str(body, "new_password", npass);
        if acc.len == 0 || npass.len == 0 { http_envelope::err_json(resp, 400, 17001, "param illegal"); return; }
        var oldh: u8[>..] = []; token::sha1_hex(pass[..], oldh);
        var newh: u8[>..] = []; token::sha1_hex(npass[..], newh);
        let st, e = kboot_orm::db_prepare(db, "UPDATE accounts SET password = ?, updated_time = ? WHERE account = ? AND password = ? RETURNING id");
        if !e.is_ok() { http_envelope::err_json(resp,503,17000,"account storage unavailable"); return; }
        defer kboot_orm::sqlite_finalize(st);
        if kboot_orm::sqlite_bind_text(st,1,newh[..]) != kboot_orm::SQLITE_OK ||
           kboot_orm::sqlite_bind_int(st,2,now) != kboot_orm::SQLITE_OK ||
           kboot_orm::sqlite_bind_text(st,3,acc[..]) != kboot_orm::SQLITE_OK ||
           kboot_orm::sqlite_bind_text(st,4,oldh[..]) != kboot_orm::SQLITE_OK ||
           !admin_mutations::changed(st) {
            http_envelope::err_json(resp,409,17001,"password change failed"); return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/accounts/delete" || sub == "/accounts/disable" {
        var accs_nl: u8[>..] = [];
        json_codec::body_str_array_nl(body, "accounts", accs_nl);
        let is_dis = json_codec::body_i64(body,"is_disable",1);
        let op = if sub == "/accounts/delete" { "remove_account" } else { "disable_account" };
        if !admin_mutations::batch(db,op,"",accs_nl[..],now,is_dis,cur_account[..],cur_role) {
            http_envelope::err_json(resp,409,17001,"account change failed"); return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    // ---- Apps ----
    if sub == "/apps/create" {
        var ak: u8[>..] = []; var aname: u8[>..] = []; var asec: u8[>..] = [];
        json_codec::body_str_def(body, "app_key", "", ak);
        json_codec::body_str_def(body, "app_name", "New App", aname);
        json_codec::body_str_def(body, "app_secret", "", asec);
        let atype = json_codec::body_i64(body, "app_type", 0) as! i32;
        var created = types::AppInfo { .. };
        let rc = chat_repo::create_app(db, ak[..], aname[..], asec[..], atype, created);
        if rc != 0 {
            http_envelope::err_json(resp, 200, rc, "create app failed");
            return;
        }
        var data: u8[>..] = [];
        format_app_info_json(db, created, data);
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/apps/list" {
        var page = admin_page::Page { .. };
        if !read_page(req, resp, page) { return; }
        var out: u8[>..] = [];
        if !admin_directory::apps(db, page, out) {
            http_envelope::err_json(resp, 503, 17000, "directory unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/info" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var a = types::AppInfo { .. };
        if !chat_repo::find_app_by_key(db, ak[..], a) {
            http_envelope::ok_null(resp);
            return;
        }
        var data: u8[>..] = [];
        format_app_info_json(db, a, data);
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/apps/alias/set" || sub == "/apps/wsurl/set" || sub == "/apps/appurl/set" || sub == "/apps/apiurl/set" {
        var ak: u8[>..] = []; var val: u8[>..] = [];
        let _ = json_codec::body_str(body, "app_key", ak);
        if sub == "/apps/alias/set" { let _ = json_codec::body_str(body, "alias", val); }
        else { let _ = json_codec::body_str(body, "url", val); }
        let sql = if sub == "/apps/alias/set" { "UPDATE apps SET alias = ?, updated_time = ? WHERE app_key = ? RETURNING app_key" }
                  else if sub == "/apps/wsurl/set" { "UPDATE apps SET ws_url = ?, updated_time = ? WHERE app_key = ? RETURNING app_key" }
                  else if sub == "/apps/appurl/set" { "UPDATE apps SET app_url = ?, updated_time = ? WHERE app_key = ? RETURNING app_key" }
                  else { "UPDATE apps SET api_url = ?, updated_time = ? WHERE app_key = ? RETURNING app_key" };
        let st, e = kboot_orm::db_prepare(db, sql);
        if !e.is_ok() { http_envelope::err_json(resp,503,17000,"application storage unavailable"); return; }
        defer kboot_orm::sqlite_finalize(st);
        if ak.len == 0 || kboot_orm::sqlite_bind_text(st,1,val[..]) != kboot_orm::SQLITE_OK ||
           kboot_orm::sqlite_bind_int(st,2,now) != kboot_orm::SQLITE_OK ||
           kboot_orm::sqlite_bind_text(st,3,ak[..]) != kboot_orm::SQLITE_OK || !admin_mutations::changed(st) {
            http_envelope::err_json(resp,409,17001,"application change failed"); return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/apps/configs/get" || sub == "/apps/configs/set" {
        var ak: u8[>..] = []; let _ = json_codec::body_str(body, "app_key", ak);
        if sub == "/apps/configs/get" && ak.len == 0 { let _ = kboot_http::req_query(req,"app_key",ak); }
        if ak.len == 0 { http_envelope::err_json(resp,400,17001,"app_key required"); return; }
        if sub == "/apps/configs/set" {
            if !chat_repo::set_app_config(db, ak[..], "configs", body) {
                http_envelope::err_json(resp,503,17000,"configuration unavailable");
                return;
            }
            http_envelope::ok_null(resp);
        } else {
            var v: u8[>..] = [];
            if chat_repo::get_app_config(db, ak[..], "configs", v) && v.len > 0 {
                http_envelope::ok_json(resp, v[..]);
            } else {
                http_envelope::ok_json(resp, "{\"configs\":{}}");
            }
        }
        return;
    }

    // ---- Users ----
    if sub == "/apps/users/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var uid_q: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid_q);
        var page = admin_page::Page { .. };
        if !read_page(req, resp, page) { return; }
        var out: u8[>..] = [];
        if !admin_directory::users(db, ak[..], uid_q[..], page, out) {
            http_envelope::err_json(resp, 503, 17000, "directory unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/users/ban" || sub == "/apps/users/unban" {
        var ak: u8[>..] = []; let _ = json_codec::body_str(body, "app_key", ak);
        var uids_nl: u8[>..] = [];
        json_codec::body_obj_field_array_nl(body,"items","user_id",uids_nl);
        let ban = sub == "/apps/users/ban";
        if !admin_mutations::batch(db,if ban { "ban" } else { "unban" },ak[..],uids_nl[..],now) {
            http_envelope::err_json(resp,409,17001,"user change failed"); return;
        }
        // Only kick after the database has committed the entire batch.
        var pos: i64 = 0;
        while ban && ws_port > 0 && pos < uids_nl.len {
            let nl = find(uids_nl[pos..],"\n");
            let end = if nl < 0 { uids_nl.len } else { pos+nl };
            api_gateway::notify_ws_kick(ws_port,ak[..],uids_nl[pos..end],"banned");
            if nl < 0 { break; }
            pos = end+1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    // ---- Groups ----
    if sub == "/apps/groups/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var page = admin_page::Page { .. };
        if !read_page(req, resp, page) { return; }
        var out: u8[>..] = [];
        if !admin_directory::groups(db, ak[..], page, out) {
            http_envelope::err_json(resp, 503, 17000, "directory unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/groups/dissolve" {
        var ak: u8[>..] = []; let _ = json_codec::body_str(body, "app_key", ak);
        var gids_nl: u8[>..] = [];
        json_codec::body_str_array_nl(body,"group_ids",gids_nl);
        if !admin_mutations::batch(db,"dissolve_group",ak[..],gids_nl[..],now) {
            http_envelope::err_json(resp,409,17001,"group dissolution failed"); return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    // ---- Conversations & History Messages ----
    if sub == "/apps/convers/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT MIN(sender_id), MIN(target_id), channel_type, MAX(msg_time) as t FROM messages WHERE app_key = ? AND is_delete = 0 GROUP BY conver_id, channel_type ORDER BY t DESC LIMIT 50");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]);
            var sid: u8[>..] = []; var tid: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                chat_repo::col_str(st, 0, sid); chat_repo::col_str(st, 1, tid);
                let ct = kboot_orm::sqlite_col_int(st, 2);
                let t = kboot_orm::sqlite_col_int(st, 3);
                var su = types::UserRecord { .. };
                if !chat_repo::find_user(db, ak[..], sid[..], su) { su.user_id.append(sid[..]); su.nickname.append(sid[..]); }
                out.push('{');
                json_codec::jb_i64(out, "channel_type", ct, false);
                json_codec::jb_i64(out, "time", t, true);
                out.append(",\"sender\":"); chat_repo::format_user_obj_json(su, out);
                if ct == 2 {
                    var g = types::GroupRecord { .. };
                    let _ = chat_repo::find_group(db, ak[..], tid[..], g);
                    out.append(",\"group\":{");
                    json_codec::jb_str(out, "group_id", tid[..], false);
                    json_codec::jb_str(out, "group_name", g.group_name[..], true);
                    json_codec::jb_i64(out, "member_count", g.member_count, true);
                    out.push('}');
                } else {
                    var ru = types::UserRecord { .. };
                    if !chat_repo::find_user(db, ak[..], tid[..], ru) { ru.user_id.append(tid[..]); ru.nickname.append(tid[..]); }
                    out.append(",\"receiver\":"); chat_repo::format_user_obj_json(ru, out);
                }
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("]}");
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/historymsgs/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var fid: u8[>..] = []; let _ = kboot_http::req_query(req, "from_id", fid);
        var tid: u8[>..] = []; let _ = kboot_http::req_query(req, "target_id", tid);
        var ct_s: u8[>..] = []; let _ = kboot_http::req_query(req, "channel_type", ct_s);
        let ctype = json_codec::parse_i64_or(ct_s[..], 1) as! i32;
        var conv_id: u8[>..] = [];
        types::make_conver_id(fid[..], tid[..], ctype, conv_id);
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
                chat_repo::col_str(st, 0, sid); chat_repo::col_str(st, 1, mid);
                let mtime = kboot_orm::sqlite_col_int(st, 2);
                chat_repo::col_str(st, 3, mt); chat_repo::col_str(st, 4, mc);
                var su = types::UserRecord { .. };
                if !chat_repo::find_user(db, ak[..], sid[..], su) { su.user_id.append(sid[..]); su.nickname.append(sid[..]); }
                out.push('{');
                out.append("\"sender\":"); chat_repo::format_user_obj_json(su, out);
                json_codec::jb_str(out, "msg_id", mid[..], true);
                json_codec::jb_i64(out, "msg_time", mtime, true);
                json_codec::jb_str(out, "msg_type", mt[..], true);
                json_codec::jb_str(out, "msg_content", mc[..], true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("]}");
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/historymsgs/recall" {
        var ak: u8[>..] = []; var mid: u8[>..] = [];
        let _ = json_codec::body_str(body, "app_key", ak);
        let _ = json_codec::body_str(body, "msg_id", mid);
        if ak.len == 0 || mid.len == 0 || !chat_repo::recall_message(db,ak[..],mid[..]) {
            http_envelope::err_json(resp,409,17001,"message recall failed"); return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/apps/historymsgs/del" {
        var ak: u8[>..] = []; let _ = json_codec::body_str(body, "app_key", ak);
        var mids_nl: u8[>..] = [];
        json_codec::body_obj_field_array_nl(body,"msgs","msg_id",mids_nl);
        if !admin_mutations::batch(db,"delete_message",ak[..],mids_nl[..],now) {
            http_envelope::err_json(resp,409,17001,"message deletion failed"); return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    // ---- Sensitive Words ----
    if sub == "/apps/sensitivewords/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var page = admin_page::Page { size: 200, .. };
        if !read_page(req, resp, page) { return; }
        var out: u8[>..] = [];
        if !admin_directory::words(db, ak[..], page, out) {
            http_envelope::err_json(resp, 503, 17000, "directory unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/sensitivewords/add" || sub == "/apps/sensitivewords/delete" {
        var ak: u8[>..] = []; var words: u8[>..] = [];
        let _ = json_codec::body_str(body,"app_key",ak);
        let adding = sub == "/apps/sensitivewords/add";
        if adding {
            let _ = json_codec::body_str(body,"word",words);
            if find(words[..],"\n") >= 0 { http_envelope::err_json(resp,400,17001,"invalid word"); return; }
            if words.len == 0 { json_codec::body_obj_field_array_nl(body,"words","word",words); }
        } else { json_codec::body_str_array_nl(body,"words",words); }
        let kind = json_codec::body_i64(body,"word_type",1);
        if !admin_mutations::batch(db,if adding { "set_word" } else { "delete_word" },ak[..],words[..],now,kind) {
            http_envelope::err_json(resp,409,17001,"word change failed"); return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/apps/eventsubconfig/set" || sub == "/apps/eventsubconfig/get" {
        if sub == "/apps/eventsubconfig/set" {
            var ak: u8[>..] = []; let _ = json_codec::body_str(body, "app_key", ak);
            if ak.len == 0 { http_envelope::err_json(resp,400,17001,"app_key required"); return; }
            if !chat_repo::set_app_config(db, ak[..], "event_sub_config", body) {
                http_envelope::err_json(resp,503,17000,"webhook configuration unavailable");
                return;
            }
            http_envelope::ok_null(resp);
        } else {
            var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
            var v: u8[>..] = [];
            if chat_repo::get_app_config(db, ak[..], "event_sub_config", v) && v.len > 0 {
                http_envelope::ok_json(resp, v[..]);
            } else {
                http_envelope::ok_json(resp, "{\"event_sub_url\":\"\",\"event_sub_auth\":\"\"}");
            }
        }
        return;
    }

    let stat_prefix = "/apps/statistic/";
    if starts_with(sub,stat_prefix) {
        let kind = sub[stat_prefix.len..];
        if admin_metrics::projection(kind).len == 0 {
            http_envelope::err_json(resp,404,10000,"statistic not found");
            return;
        }
        var ak: u8[>..] = [];
        if !kboot_http::req_query(req,"app_key",ak) || ak.len == 0 {
            http_envelope::err_json(resp,400,17001,"app_key required");
            return;
        }
        var out: u8[>..] = [];
        if !admin_metrics::statistics(db,ak[..],kind,now,out) {
            http_envelope::err_json(resp,503,17000,"statistics unavailable");
            return;
        }
        http_envelope::ok_json(resp,out[..]);
        return;
    }

    if sub == "/apps/serverlogs/userconnect" || sub == "/apps/serverlogs/connect" || sub == "/apps/serverlogs/business" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        var sess: u8[>..] = []; let _ = kboot_http::req_query(req, "session", sess);
        let kind = if sub == "/apps/serverlogs/userconnect" { "userconnect" } else if sub == "/apps/serverlogs/connect" { "connect" } else { "business" };
        var out: u8[>..] = [];
        if ak.len == 0 {
            http_envelope::err_json(resp,400,17001,"app_key required");
            return;
        }
        if !ext_repo::query_connect_logs_json(db, ak[..], kind, uid[..], sess[..], out) {
            http_envelope::err_json(resp,503,17000,"server logs unavailable");
            return;
        }
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if change_rule || sub == "/apps/interceptors/list" {
        var ak: u8[>..] = [];
        if change_rule {
            if req.method[..] != "POST" { http_envelope::err_json(resp,405,17001,"POST required"); return; }
            let _ = json_codec::body_str(body,"app_key",ak);
        } else {
            let _ = kboot_http::req_query(req,"app_key",ak);
        }
        if ak.len == 0 { http_envelope::err_json(resp,400,17001,"app_key required"); return; }
        var app = types::AppInfo { .. };
        if !chat_repo::find_app_by_key(db,ak[..],app) {
            http_envelope::err_json(resp,404,17001,"application unavailable"); return;
        }
        if !change_rule {
            var out: u8[>..] = [];
            if !interceptors::list_json(db,ak[..],out) {
                http_envelope::err_json(resp,503,17000,"interceptors unavailable"); return;
            }
            http_envelope::ok_json(resp,out[..]);
            return;
        }
        let adding = sub == "/apps/interceptors/add";
        let id = if adding { 0 } else { json_codec::body_i64(body,"id",0) };
        if !adding && id <= 0 { http_envelope::err_json(resp,400,17001,"interceptor id required"); return; }
        var status: i32 = 0;
        if sub == "/apps/interceptors/delete" {
            status = interceptors::remove(db,ak[..],id);
        } else {
            var name: u8[>..] = []; var url: u8[>..] = []; var keyword: u8[>..] = [];
            json_codec::body_str_def(body,"name","rule",name);
            json_codec::body_str_def(body,"request_url","",url);
            json_codec::body_str_def(body,"block_keyword","",keyword);
            let blanket = json_codec::body_bool(body,"block_all",false);
            if json_codec::body_i64(body,"interceptor_type",1) != 1 || url.len > 0 || json_codec::body_bool(body,"is_async",false) {
                http_envelope::err_json(resp,501,17001,"only local keyword and block-all rules are supported"); return;
            }
            if !interceptor::valid_rule(trim(name[..]).len,keyword.len,blanket) ||
               (keyword.len > 0 && trim(keyword[..]).len == 0) {
                http_envelope::err_json(resp,400,17001,"specify one block_keyword or block_all"); return;
            }
            status = interceptors::save(db,ak[..],id,name[..],json_codec::body_i64(body,"sort",0),body,now);
        }
        if status == interceptors::MISSING { http_envelope::err_json(resp,404,17001,"interceptor not found"); return; }
        if status != interceptors::SAVED { http_envelope::err_json(resp,503,17000,"interceptor change failed"); return; }
        http_envelope::ok_null(resp);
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
                    chat_repo::col_str(st, 0, aid); chat_repo::col_str(st, 1, an); chat_repo::col_str(st, 2, ai); chat_repo::col_str(st, 3, au);
                    out.push('{');
                    json_codec::jb_str(out, "app_id", aid[..], false);
                    json_codec::jb_str(out, "app_name", an[..], true);
                    json_codec::jb_str(out, "app_icon", ai[..], true);
                    json_codec::jb_str(out, "app_url", au[..], true);
                    json_codec::jb_i64(out, "app_order", kboot_orm::sqlite_col_int(st, 4), true);
                    out.push('}');
                }
                kboot_orm::sqlite_finalize(st);
            }
            out.append("]}");
            http_envelope::ok_json(resp, out[..]);
            return;
        }
        var ak: u8[>..] = []; var aid: u8[>..] = []; var an: u8[>..] = []; var ai: u8[>..] = []; var au: u8[>..] = [];
        let _ = json_codec::body_str(body, "app_key", ak);
        json_codec::body_str_def(body, "app_id", "", aid);
        if ak.len == 0 { http_envelope::err_json(resp,400,17001,"app_key required"); return; }
        if aid.len == 0 && sub == "/apps/applications/add" { id_gen::rand_alnum(10, aid); }
        json_codec::body_str_def(body, "app_name", "", an);
        json_codec::body_str_def(body, "app_icon", "", ai);
        json_codec::body_str_def(body, "app_url", "", au);
        let ord = json_codec::body_i64(body, "app_order", 0);
        if sub == "/apps/applications/add" || sub == "/apps/applications/update" {
            let adding = sub == "/apps/applications/add";
            if aid.len == 0 { http_envelope::err_json(resp,400,17001,"app_id required"); return; }
            let sql = if adding {
                "INSERT INTO applications(app_name,app_icon,app_url,app_order,app_key,app_id,created_time) VALUES(?,?,?,?,?,?,?) ON CONFLICT(app_key,app_id) DO UPDATE SET app_name=excluded.app_name,app_icon=excluded.app_icon,app_url=excluded.app_url,app_order=excluded.app_order RETURNING id"
            } else { "UPDATE applications SET app_name=?,app_icon=?,app_url=?,app_order=? WHERE app_key=? AND app_id=? RETURNING id" };
            let st,e = kboot_orm::db_prepare(db,sql);
            if !e.is_ok() { http_envelope::err_json(resp,503,17000,"application storage unavailable"); return; }
            defer kboot_orm::sqlite_finalize(st);
            if kboot_orm::sqlite_bind_text(st,1,an[..]) != kboot_orm::SQLITE_OK ||
               kboot_orm::sqlite_bind_text(st,2,ai[..]) != kboot_orm::SQLITE_OK ||
               kboot_orm::sqlite_bind_text(st,3,au[..]) != kboot_orm::SQLITE_OK ||
               kboot_orm::sqlite_bind_int(st,4,ord) != kboot_orm::SQLITE_OK ||
               kboot_orm::sqlite_bind_text(st,5,ak[..]) != kboot_orm::SQLITE_OK ||
               kboot_orm::sqlite_bind_text(st,6,aid[..]) != kboot_orm::SQLITE_OK ||
               (adding && kboot_orm::sqlite_bind_int(st,7,now) != kboot_orm::SQLITE_OK) ||
               !admin_mutations::changed(st) {
                http_envelope::err_json(resp,409,17001,"application change failed"); return;
            }
        } else {
            var ids: u8[>..] = [];
            json_codec::body_str_array_nl(body,"app_ids",ids);
            if !admin_mutations::batch(db,"delete_application",ak[..],ids[..],now) {
                http_envelope::err_json(resp,409,17001,"application deletion failed"); return;
            }
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/apps/feedbacks/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        var out: u8[>..] = []; out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT id, user_id, content, created_time FROM feedbacks WHERE app_key = ? ORDER BY created_time DESC LIMIT 100");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, ak[..]);
            var uid: u8[>..] = []; var ct: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                chat_repo::col_str(st, 1, uid); chat_repo::col_str(st, 2, ct);
                out.push('{');
                json_codec::jb_i64(out, "id", kboot_orm::sqlite_col_int(st, 0), false);
                json_codec::jb_str(out, "user_id", uid[..], true);
                json_codec::jb_str(out, "content", ct[..], true);
                json_codec::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 3), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("]}");
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/apps/monitor/performance/nodes" || sub == "/apps/monitor/performance/get" ||
       sub == "/apps/monitor/performance/list" {
        var node: u8[>..] = [];
        if kboot_http::req_query(req,"node_name",node) && node.len > 0 && node[..] != "kchat-connect" {
            http_envelope::err_json(resp,404,10000,"node not found");
            return;
        }
        var out: u8[>..] = [];
        if !admin_metrics::sample(ws_port,out) {
            http_envelope::err_json(resp,503,17000,"connect metrics unavailable");
            return;
        }
        http_envelope::ok_json(resp,out[..]);
        return;
    }

    if starts_with(sub,"/apps/clientlogs/") {
        http_envelope::err_json(resp,503,17000,"client log collection is not configured");
        return;
    }

    if sub == "/plugins/list" {
        var ak: u8[>..] = []; let _ = kboot_http::req_query(req, "app_key", ak);
        let key = if ak.len > 0 { ak[..] } else { types::DEFAULT_APP_KEY };
        var out: u8[>..] = [];
        ext_repo::list_plugins_json(db, key, out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/plugins/register" && req.method[..] == "POST" {
        var ak: u8[>..] = []; json_codec::body_str_def(body, "app_key", types::DEFAULT_APP_KEY, ak);
        var pid: u8[>..] = []; var nm: u8[>..] = []; var ep: u8[>..] = []; var bu: u8[>..] = [];
        let _ = json_codec::body_str(body, "plugin_id", pid);
        json_codec::body_str_def(body, "name", pid[..], nm);
        let _ = json_codec::body_str(body, "endpoint_url", ep);
        json_codec::body_str_def(body, "bot_user_id", "ktrade-bot", bu);
        let en = json_codec::body_bool(body, "enabled", true);
        if !ext_repo::upsert_plugin(db, ak[..], pid[..], nm[..], ep[..], body, en, bu[..]) {
            http_envelope::err_json(resp, 400, 17001, "invalid plugin_id or endpoint_url");
            return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/plugins/toggle" && req.method[..] == "POST" {
        var ak: u8[>..] = []; json_codec::body_str_def(body, "app_key", types::DEFAULT_APP_KEY, ak);
        var pid: u8[>..] = []; let _ = json_codec::body_str(body, "plugin_id", pid);
        let en = json_codec::body_bool(body, "enabled", true);
        if pid.len == 0 {
            http_envelope::err_json(resp, 400, 17001, "plugin_id required");
            return;
        }
        if !ext_repo::toggle_plugin(db,ak[..],pid[..],en) {
            http_envelope::err_json(resp,409,17001,"plugin change failed"); return;
        }
        http_envelope::ok_null(resp);
        return;
    }

    http_envelope::err_json(resp,404,10000,"not found");
}
