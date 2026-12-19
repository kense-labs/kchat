// Pure-K Server API Gateway (:9001, /apigateway/*).

namespace api_gateway;

import std;
import json;
import kboot_ddd;
import kboot_http;
import kboot_orm;
import .crypto_im;
import .json_util;
import .store;
import .ext_store;

fn notify_ws_push(ws_port: i32, app_key: const u8[:], sender_id: const u8[:],
                  target_id: const u8[:], ch_type: i32, msg_id: const u8[:],
                  recipients_nl: const u8[:]) {
    if ws_port <= 0 || recipients_nl.len == 0 { return; }
    var body: u8[>..] = [];
    body.push('{');
    json_util::jb_str(body, "app_key", app_key, false);
    json_util::jb_str(body, "sender_id", sender_id, true);
    json_util::jb_str(body, "target_id", target_id, true);
    json_util::jb_i64(body, "channel_type", ch_type, true);
    json_util::jb_str(body, "msg_id", msg_id, true);
    json_util::jb_str(body, "recipients", recipients_nl, true);
    body.push('}');
    var rh: u8[>..] = [];
    var rb: u8[>..] = [];
    let _ = kboot_http::client_request("127.0.0.1", ws_port, "POST", "/internal/push",
        "application/json", "", body[..], 1500, rh, rb);
}

fn notify_ws_kick(ws_port: i32, app_key: const u8[:], user_id: const u8[:], ext: const u8[:]) {
    if ws_port <= 0 { return; }
    var body: u8[>..] = [];
    body.push('{');
    json_util::jb_str(body, "app_key", app_key, false);
    json_util::jb_str(body, "user_id", user_id, true);
    json_util::jb_str(body, "ext", ext, true);
    body.push('}');
    var rh: u8[>..] = [];
    var rb: u8[>..] = [];
    let _ = kboot_http::client_request("127.0.0.1", ws_port, "POST", "/internal/kick",
        "application/json", "", body[..], 1500, rh, rb);
}

fn query_ws_online(ws_port: i32, app_key: const u8[:], req_body: const u8[:], out: u8[>..]&) -> bool {
    if ws_port <= 0 { return false; }
    var rh: u8[>..] = [];
    var extra: u8[>..] = [];
    format(extra, "appkey: ", app_key, "\r\n");
    let st = kboot_http::client_request("127.0.0.1", ws_port, "POST", "/internal/online",
        "application/json", extra[..], req_body, 1500, rh, out);
    return st == 200;
}

fn verify_signature(db: const kboot_orm::Db&, req: const kboot_http::Request&, resp: kboot_http::Response&,
                    app_out: store::AppInfo&) -> bool {
    var rid: u8[>..] = [];
    rid.append("api_");
    crypto_im::rand_alnum(11, rid);
    kboot_http::resp_set_header(resp, "request-id", rid[..]);

    let appkey = trim(kboot_http::req_header(req, "appkey"));
    let nonce = trim(kboot_http::req_header(req, "nonce"));
    let ts_str = trim(kboot_http::req_header(req, "timestamp"));
    let sig = trim(kboot_http::req_header(req, "signature"));

    if appkey.len == 0 { json_util::err_json(resp, 400, 10001, "appkey required"); return false; }
    if nonce.len == 0 { json_util::err_json(resp, 400, 10002, "nonce required"); return false; }
    if ts_str.len == 0 { json_util::err_json(resp, 400, 10003, "timestamp required"); return false; }
    if sig.len == 0 { json_util::err_json(resp, 400, 10004, "signature required"); return false; }

    if !store::find_app_by_key(db, appkey, app_out) {
        json_util::err_json(resp, 400, 10005, "app not existed");
        return false;
    }

    var raw: u8[>..] = [];
    format(raw, app_out.app_secret[..], nonce, ts_str);
    var expected: u8[>..] = [];
    crypto_im::sha1_hex(raw[..], expected);
    var sig_lower: u8[>..] = [];
    for c in sig { sig_lower.push(kboot_http::ascii_lower(c)); }
    if !crypto_im::const_time_eq(expected[..], sig_lower[..]) {
        json_util::err_json(resp, 403, 10006, "signature fail");
        return false;
    }
    return true;
}

fn dispatch(db: const kboot_orm::Db&, ws_port: i32, req: const kboot_http::Request&, resp: kboot_http::Response&) {
    json_util::cors_headers(req, resp);
    if req.method[..] == "OPTIONS" {
        kboot_http::resp_empty(resp, 204);
        return;
    }
    let p = req.path[..];
    if p == "/health" || p == "/healthz" {
        kboot_http::resp_json(resp, 200, "{\"status\":\"ok\",\"service\":\"apigateway\"}");
        return;
    }
    if !starts_with(p, "/apigateway/") {
        json_util::err_json(resp, 404, 10000, "not found");
        return;
    }

    var app = store::AppInfo { .. };
    if !verify_signature(db, req, resp, app) { return; }

    let sub = p[11..];
    let app_key = app.app_key[..];
    let now = kboot_ddd::now_ms();
    let body = req.body[..];

    // ---- Users & Bots ----
    if sub == "/users/register" || sub == "/bots/register" {
        var uid: u8[>..] = [];
        if !json_util::body_str(body, "user_id", uid) || uid.len == 0 {
            json_util::err_json(resp, 400, 10007, "req body illegal");
            return;
        }
        var nick: u8[>..] = []; json_util::body_str_def(body, "nickname", uid[..], nick);
        var portrait: u8[>..] = []; json_util::body_str_def(body, "user_portrait", "", portrait);
        var utype: i32 = if sub == "/bots/register" { 1 } else if json_util::body_bool(body, "is_admin", false) { 2 } else { 0 };
        let _ = store::upsert_user(db, app_key, uid[..], nick[..], portrait[..], utype, "{}");
        ext_store::record_stat(db, app_key, "userreg", 0, 1);
        var tok: u8[>..] = [];
        let _ = crypto_im::generate_im_token(app_key, uid[..], "", now, utype, app.app_secure_key[..], tok);
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "user_id", uid[..], false);
        json_util::jb_str(data, "token", tok[..], true);
        data.push('}');
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/users/update" || sub == "/bots/update" {
        var uid: u8[>..] = [];
        if !json_util::body_str(body, "user_id", uid) || uid.len == 0 {
            json_util::err_json(resp, 400, 10007, "req body illegal");
            return;
        }
        var nick: u8[>..] = []; json_util::body_str_def(body, "nickname", "", nick);
        var portrait: u8[>..] = []; json_util::body_str_def(body, "user_portrait", "", portrait);
        let utype: i32 = if sub == "/bots/update" { 1 } else { 0 };
        let _ = store::upsert_user(db, app_key, uid[..], nick[..], portrait[..], utype, "{}");
        json_util::ok_null(resp);
        return;
    }

    if sub == "/users/info" {
        var uid: u8[>..] = [];
        let _ = kboot_http::req_query(req, "user_id", uid);
        if uid.len == 0 { json_util::err_json(resp, 400, 10010, "user_id required"); return; }
        var u = store::UserRecord { .. };
        if !store::find_user(db, app_key, uid[..], u) {
            json_util::err_json(resp, 200, 10102, "user not exist");
            return;
        }
        var data: u8[>..] = [];
        store::format_user_obj_json(u, data);
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/users/settings/set" {
        var uid: u8[>..] = [];
        if !json_util::body_str(body, "user_id", uid) || uid.len == 0 {
            json_util::err_json(resp, 400, 10007, "req body illegal"); return;
        }
        let st, e = kboot_orm::db_prepare(db, "UPDATE users SET settings = ?, updated_time = ? WHERE app_key = ? AND user_id = ?");
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, body);
            let _ = kboot_orm::sqlite_bind_int(st, 2, now);
            let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
            let _ = kboot_orm::sqlite_bind_text(st, 4, uid[..]);
            let _ = kboot_orm::sqlite_step(st);
            kboot_orm::sqlite_finalize(st);
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/users/settings/get" {
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "user_id", uid[..], false);
        json_util::jb_raw(data, "settings", "{}", true);
        data.push('}');
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/users/kick" {
        var uid: u8[>..] = []; var ext: u8[>..] = [];
        let _ = json_util::body_str(body, "user_id", uid);
        json_util::body_str_def(body, "ext", "", ext);
        if uid.len > 0 { notify_ws_kick(ws_port, app_key, uid[..], ext[..]); }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/users/onlinestatus/query" {
        var rb: u8[>..] = [];
        if query_ws_online(ws_port, app_key, body, rb) && rb.len > 0 {
            kboot_http::resp_json(resp, 200, rb[..]);
            return;
        }
        json_util::ok_json(resp, "{\"items\":[]}");
        return;
    }

    if sub == "/users/banusers/ban" || sub == "/users/banusers/unban" {
        var uids_nl: u8[>..] = [];
        json_util::body_obj_field_array_nl(body, "items", "user_id", uids_nl);
        var pos: i64 = 0;
        while pos < uids_nl.len {
            let nl = find(uids_nl[pos..], "\n");
            let end = if nl < 0 { uids_nl.len } else { pos + nl };
            let uid = uids_nl[pos..end];
            if uid.len > 0 {
                if sub == "/users/banusers/ban" {
                    let st, e = kboot_orm::db_prepare(db,
                        "INSERT INTO ban_users(app_key, user_id, end_time, scope_key, created_time) VALUES(?, ?, 0, 'default', ?) ON CONFLICT(app_key, user_id, scope_key) DO UPDATE SET end_time = excluded.end_time");
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
                        let _ = kboot_orm::sqlite_bind_text(st, 2, uid);
                        let _ = kboot_orm::sqlite_bind_int(st, 3, now);
                        let _ = kboot_orm::sqlite_step(st);
                        kboot_orm::sqlite_finalize(st);
                    }
                    let st2, e2 = kboot_orm::db_prepare(db, "UPDATE users SET status = 1 WHERE app_key = ? AND user_id = ?");
                    if e2.is_ok() { let _ = kboot_orm::sqlite_bind_text(st2, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st2, 2, uid); let _ = kboot_orm::sqlite_step(st2); kboot_orm::sqlite_finalize(st2); }
                    notify_ws_kick(ws_port, app_key, uid, "banned");
                } else {
                    let st, e = kboot_orm::db_prepare(db, "DELETE FROM ban_users WHERE app_key = ? AND user_id = ?");
                    if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
                    let st2, e2 = kboot_orm::db_prepare(db, "UPDATE users SET status = 0 WHERE app_key = ? AND user_id = ?");
                    if e2.is_ok() { let _ = kboot_orm::sqlite_bind_text(st2, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st2, 2, uid); let _ = kboot_orm::sqlite_step(st2); kboot_orm::sqlite_finalize(st2); }
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/users/banusers/query" {
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT user_id, end_time, scope_key, created_time FROM ban_users WHERE app_key = ? LIMIT 100");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
            var uid: u8[>..] = []; var sk: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, uid); store::col_str(st, 2, sk);
                out.push('{');
                json_util::jb_str(out, "user_id", uid[..], false);
                json_util::jb_i64(out, "end_time", kboot_orm::sqlite_col_int(st, 1), true);
                json_util::jb_str(out, "scope_key", sk[..], true);
                json_util::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 3), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/users/blockusers/block" || sub == "/users/blockusers/unblock" {
        var uid: u8[>..] = []; let _ = json_util::body_str(body, "user_id", uid);
        var blks_nl: u8[>..] = []; json_util::body_str_array_nl(body, "block_user_ids", blks_nl);
        var pos: i64 = 0;
        while uid.len > 0 && pos < blks_nl.len {
            let nl = find(blks_nl[pos..], "\n");
            let end = if nl < 0 { blks_nl.len } else { pos + nl };
            let buid = blks_nl[pos..end];
            if buid.len > 0 {
                if sub == "/users/blockusers/block" {
                    let st, e = kboot_orm::db_prepare(db, "INSERT OR IGNORE INTO block_users(app_key, user_id, block_user_id, created_time) VALUES(?, ?, ?, ?)");
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
                        let _ = kboot_orm::sqlite_bind_text(st, 3, buid); let _ = kboot_orm::sqlite_bind_int(st, 4, now);
                        let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                    }
                } else {
                    let st, e = kboot_orm::db_prepare(db, "DELETE FROM block_users WHERE app_key = ? AND user_id = ? AND block_user_id = ?");
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
                        let _ = kboot_orm::sqlite_bind_text(st, 3, buid); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                    }
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/users/blockusers/query" {
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        var out: u8[>..] = [];
        out.push('{');
        json_util::jb_str(out, "user_id", uid[..], false);
        out.append(",\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT block_user_id, created_time FROM block_users WHERE app_key = ? AND user_id = ? LIMIT 100");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
            var buid: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, buid);
                out.push('{');
                json_util::jb_str(out, "block_user_id", buid[..], false);
                json_util::jb_i64(out, "createed_time", kboot_orm::sqlite_col_int(st, 1), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    // ---- Messages ----
    if sub == "/messages/private/send" || sub == "/messages/system/send" || sub == "/messages/group/send" || sub == "/messages/broadcast/send" {
        var sender_id: u8[>..] = []; var msg_type: u8[>..] = []; var msg_content: u8[>..] = []; var req_mid: u8[>..] = [];
        let _ = json_util::body_str(body, "sender_id", sender_id);
        let _ = json_util::body_str(body, "msg_type", msg_type);
        let _ = json_util::body_str(body, "msg_content", msg_content);
        let _ = json_util::body_str(body, "msg_id", req_mid);
        if sender_id.len == 0 || msg_type.len == 0 || msg_content.len == 0 {
            json_util::err_json(resp, 400, 10007, "req body illegal");
            return;
        }
        let ch_type: i32 = if sub == "/messages/group/send" { 2 } else if sub == "/messages/system/send" { 4 } else if sub == "/messages/broadcast/send" { 6 } else { 1 };

        var targets: u8[>..] = [];
        var t1: u8[>..] = [];
        if json_util::body_str(body, "target_id", t1) && t1.len > 0 { targets.append(t1[..]); }
        var t2: u8[>..] = [];
        if json_util::body_str(body, "receiver_id", t2) && t2.len > 0 {
            if targets.len > 0 { targets.push('\n'); }
            targets.append(t2[..]);
        }
        var tarr: u8[>..] = [];
        json_util::body_str_array_nl(body, "target_ids", tarr);
        if tarr.len == 0 { json_util::body_str_array_nl(body, "receiver_ids", tarr); }
        if tarr.len > 0 {
            if targets.len > 0 { targets.push('\n'); }
            targets.append(tarr[..]);
        }
        if sub == "/messages/broadcast/send" && targets.len == 0 {
            targets.append("__broadcast__");
        }
        if targets.len == 0 {
            json_util::err_json(resp, 400, 10007, "target_id required");
            return;
        }

        var ret: u8[>..] = [];
        ret.push('[');
        var first = true;
        var pos: i64 = 0;
        var recips: u8[>..] = [];
        var sres = store::SentMsgResult { .. };
        while pos < targets.len {
            let nl = find(targets[pos..], "\n");
            let end = if nl < 0 { targets.len } else { pos + nl };
            let tid = targets[pos..end];
            if tid.len > 0 {
                let ok = store::send_message(db, app_key, sender_id[..], tid, ch_type, msg_type[..],
                    msg_content[..], 3, "", req_mid[..], "", recips, sres);
                if ok {
                    ext_store::record_stat(db, app_key, "msg", ch_type, 1);
                    var wh_pay: u8[>..] = [];
                    wh_pay.push('{');
                    json_util::jb_str(wh_pay, "msg_id", sres.msg_id[..], false);
                    json_util::jb_str(wh_pay, "sender_id", sender_id[..], true);
                    json_util::jb_str(wh_pay, "target_id", tid, true);
                    json_util::jb_i64(wh_pay, "channel_type", ch_type, true);
                    json_util::jb_str(wh_pay, "msg_type", msg_type[..], true);
                    wh_pay.push('}');
                    ext_store::deliver_event_webhook(db, app_key, "msg_send", wh_pay[..]);
                    notify_ws_push(ws_port, app_key, sender_id[..], tid, ch_type, sres.msg_id[..], recips[..]);
                    if !first { ret.push(','); }
                    first = false;
                    ret.push('{');
                    json_util::jb_str(ret, "target_id", tid, false);
                    json_util::jb_str(ret, "msg_id", sres.msg_id[..], true);
                    ret.push('}');
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        ret.push(']');
        json_util::ok_json(resp, ret[..]);
        return;
    }

    // ---- History Messages ----
    if sub == "/hismsgs/query" {
        var from_id: u8[>..] = []; let _ = kboot_http::req_query(req, "from_id", from_id);
        var target_id: u8[>..] = []; let _ = kboot_http::req_query(req, "target_id", target_id);
        var ct_s: u8[>..] = []; let _ = kboot_http::req_query(req, "channel_type", ct_s);
        var cnt_s: u8[>..] = []; let _ = kboot_http::req_query(req, "count", cnt_s);
        var start_s: u8[>..] = []; let _ = kboot_http::req_query(req, "start", start_s);
        var ord_s: u8[>..] = []; let _ = kboot_http::req_query(req, "order", ord_s);
        let ctype = json_util::parse_i64_or(ct_s[..], 1) as! i32;
        var lim = json_util::parse_i64_or(cnt_s[..], 20);
        if lim <= 0 || lim > 100 { lim = 20; }
        let start_t = json_util::parse_i64_or(start_s[..], 0);
        let is_pos = json_util::parse_i64_or(ord_s[..], 0) > 0;

        var conv_id: u8[>..] = [];
        store::make_conver_id(from_id[..], target_id[..], ctype, conv_id);
        let sql = if is_pos {
            "SELECT sender_id, target_id, channel_type, msg_id, msg_time, msg_type, msg_content FROM messages WHERE app_key = ? AND conver_id = ? AND channel_type = ? AND is_delete = 0 AND msg_time > ? ORDER BY msg_time ASC LIMIT ?"
        } else if start_t > 0 {
            "SELECT sender_id, target_id, channel_type, msg_id, msg_time, msg_type, msg_content FROM messages WHERE app_key = ? AND conver_id = ? AND channel_type = ? AND is_delete = 0 AND msg_time < ? ORDER BY msg_time DESC LIMIT ?"
        } else {
            "SELECT sender_id, target_id, channel_type, msg_id, msg_time, msg_type, msg_content FROM messages WHERE app_key = ? AND conver_id = ? AND channel_type = ? AND is_delete = 0 ORDER BY msg_time DESC LIMIT ?"
        };
        var out: u8[>..] = [];
        out.append("{\"msgs\":[");
        var n: i64 = 0;
        let st, e = kboot_orm::db_prepare(db, sql);
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
            let _ = kboot_orm::sqlite_bind_text(st, 2, conv_id[..]);
            let _ = kboot_orm::sqlite_bind_int(st, 3, ctype);
            if is_pos || start_t > 0 {
                let _ = kboot_orm::sqlite_bind_int(st, 4, start_t);
                let _ = kboot_orm::sqlite_bind_int(st, 5, lim);
            } else {
                let _ = kboot_orm::sqlite_bind_int(st, 4, lim);
            }
            var sid: u8[>..] = []; var tid: u8[>..] = []; var mid: u8[>..] = []; var mt: u8[>..] = []; var mc: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if n > 0 { out.push(','); }
                store::col_str(st, 0, sid); store::col_str(st, 1, tid);
                let ct = kboot_orm::sqlite_col_int(st, 2);
                store::col_str(st, 3, mid); let mtime = kboot_orm::sqlite_col_int(st, 4);
                store::col_str(st, 5, mt); store::col_str(st, 6, mc);
                out.push('{');
                json_util::jb_str(out, "sender_id", sid[..], false);
                json_util::jb_str(out, "target_id", tid[..], true);
                json_util::jb_str(out, "receiver_id", tid[..], true);
                json_util::jb_i64(out, "channel_type", ct, true);
                json_util::jb_str(out, "msg_id", mid[..], true);
                json_util::jb_i64(out, "msg_time", mtime, true);
                json_util::jb_str(out, "msg_type", mt[..], true);
                json_util::jb_str(out, "msg_content", mc[..], true);
                out.push('}');
                n += 1;
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"is_finished\":");
        out.append(if n < lim { "true" } else { "false" });
        out.push('}');
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/hismsgs/recall" {
        var mid: u8[>..] = [];
        if json_util::body_str(body, "msg_id", mid) && mid.len > 0 {
            let _ = store::recall_message(db, app_key, mid[..]);
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/hismsgs/modify" {
        var mid: u8[>..] = []; var mt: u8[>..] = []; var mc: u8[>..] = [];
        let _ = json_util::body_str(body, "msg_id", mid);
        json_util::body_str_def(body, "msg_type", "", mt);
        json_util::body_str_def(body, "msg_content", "", mc);
        if mid.len > 0 { let _ = store::modify_message(db, app_key, mid[..], mt[..], mc[..]); }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/hismsgs/del" {
        var mids_nl: u8[>..] = [];
        json_util::body_obj_field_array_nl(body, "msgs", "msg_id", mids_nl);
        var pos: i64 = 0;
        while pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 { store::delete_message(db, app_key, mid); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/hismsgs/clean" {
        var fid: u8[>..] = []; var tid: u8[>..] = [];
        let _ = json_util::body_str(body, "from_id", fid);
        let _ = json_util::body_str(body, "target_id", tid);
        let ctype = json_util::body_i64(body, "channel_type", 1) as! i32;
        var conv_id: u8[>..] = [];
        store::make_conver_id(fid[..], tid[..], ctype, conv_id);
        let st, e = kboot_orm::db_prepare(db, "UPDATE messages SET is_delete = 1 WHERE app_key = ? AND conver_id = ? AND channel_type = ?");
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
            let _ = kboot_orm::sqlite_bind_text(st, 2, conv_id[..]);
            let _ = kboot_orm::sqlite_bind_int(st, 3, ctype);
            let _ = kboot_orm::sqlite_step(st);
            kboot_orm::sqlite_finalize(st);
        }
        json_util::ok_null(resp);
        return;
    }

    // ---- Groups ----
    if sub == "/groups/add" || sub == "/groups/members/add" {
        var gid: u8[>..] = []; var gname: u8[>..] = []; var gport: u8[>..] = [];
        let _ = json_util::body_str(body, "group_id", gid);
        if gid.len == 0 { json_util::err_json(resp, 400, 10007, "group_id required"); return; }
        json_util::body_str_def(body, "group_name", "", gname);
        json_util::body_str_def(body, "group_portrait", "", gport);
        var mems_nl: u8[>..] = []; json_util::body_str_array_nl(body, "member_ids", mems_nl);
        var owner: u8[>..] = [];
        var pos: i64 = 0;
        while pos < mems_nl.len {
            let nl = find(mems_nl[pos..], "\n");
            let end = if nl < 0 { mems_nl.len } else { pos + nl };
            let mid = mems_nl[pos..end];
            if mid.len > 0 {
                if owner.len == 0 { owner.append(mid); }
                let _ = store::add_group_member(db, app_key, gid[..], mid, 0);
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        let _ = store::upsert_group(db, app_key, gid[..], gname[..], gport[..], owner[..]);
        json_util::ok_null(resp);
        return;
    }

    if sub == "/groups/update" {
        var gid: u8[>..] = []; var gname: u8[>..] = []; var gport: u8[>..] = [];
        let _ = json_util::body_str(body, "group_id", gid);
        json_util::body_str_def(body, "group_name", "", gname);
        json_util::body_str_def(body, "group_portrait", "", gport);
        if gid.len > 0 { let _ = store::upsert_group(db, app_key, gid[..], gname[..], gport[..], ""); }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/groups/del" {
        var gid: u8[>..] = [];
        if json_util::body_str(body, "group_id", gid) && gid.len > 0 {
            store::dissolve_group(db, app_key, gid[..]);
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/groups/info" {
        var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
        var g = store::GroupRecord { .. };
        if !store::find_group(db, app_key, gid[..], g) {
            json_util::err_json(resp, 200, 13001, "group not exist");
            return;
        }
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "group_id", g.group_id[..], false);
        json_util::jb_str(data, "group_name", g.group_name[..], true);
        json_util::jb_str(data, "group_portrait", g.group_portrait[..], true);
        json_util::jb_i64(data, "is_mute", g.is_mute, true);
        json_util::jb_i64(data, "member_count", g.member_count, true);
        json_util::jb_i64(data, "updated_time", g.updated_time, true);
        data.push('}');
        json_util::ok_json(resp, data[..]);
        return;
    }

    if sub == "/groups/members/del" {
        var gid: u8[>..] = []; let _ = json_util::body_str(body, "group_id", gid);
        var mems_nl: u8[>..] = []; json_util::body_str_array_nl(body, "member_ids", mems_nl);
        var pos: i64 = 0;
        while gid.len > 0 && pos < mems_nl.len {
            let nl = find(mems_nl[pos..], "\n");
            let end = if nl < 0 { mems_nl.len } else { pos + nl };
            let mid = mems_nl[pos..end];
            if mid.len > 0 { store::del_group_member(db, app_key, gid[..], mid); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/groups/members/query" {
        var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT member_id, is_mute, is_allow, display_name, created_time FROM group_members WHERE app_key = ? AND group_id = ? LIMIT 500");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, gid[..]);
            var mid: u8[>..] = []; var dname: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, mid); store::col_str(st, 3, dname);
                out.push('{');
                json_util::jb_str(out, "member_id", mid[..], false);
                json_util::jb_i64(out, "is_mute", kboot_orm::sqlite_col_int(st, 1), true);
                json_util::jb_i64(out, "is_allow", kboot_orm::sqlite_col_int(st, 2), true);
                json_util::jb_str(out, "grp_display_name", dname[..], true);
                json_util::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 4), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/groups/groupmute/set" {
        var gid: u8[>..] = []; let _ = json_util::body_str(body, "group_id", gid);
        let is_mute = json_util::body_i64(body, "is_mute", 0);
        if gid.len > 0 {
            let st, e = kboot_orm::db_prepare(db, "UPDATE groups SET is_mute = ?, updated_time = ? WHERE app_key = ? AND group_id = ?");
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_int(st, 1, is_mute); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                let _ = kboot_orm::sqlite_bind_text(st, 3, app_key); let _ = kboot_orm::sqlite_bind_text(st, 4, gid[..]);
                let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
            }
        }
        json_util::ok_null(resp);
        return;
    }

    // ---- Friends ----
    if sub == "/friends/add" || sub == "/friends/del" {
        var uid: u8[>..] = []; let _ = json_util::body_str(body, "user_id", uid);
        var fids_nl: u8[>..] = []; json_util::body_str_array_nl(body, "friend_ids", fids_nl);
        var pos: i64 = 0;
        while uid.len > 0 && pos < fids_nl.len {
            let nl = find(fids_nl[pos..], "\n");
            let end = if nl < 0 { fids_nl.len } else { pos + nl };
            let fid = fids_nl[pos..end];
            if fid.len > 0 {
                if sub == "/friends/add" {
                    let st, e = kboot_orm::db_prepare(db, "INSERT OR IGNORE INTO friends(app_key, user_id, friend_id, created_time, updated_time) VALUES(?, ?, ?, ?, ?)");
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
                        let _ = kboot_orm::sqlite_bind_text(st, 3, fid); let _ = kboot_orm::sqlite_bind_int(st, 4, now);
                        let _ = kboot_orm::sqlite_bind_int(st, 5, now); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                    }
                } else {
                    let st, e = kboot_orm::db_prepare(db, "DELETE FROM friends WHERE app_key = ? AND user_id = ? AND friend_id = ?");
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
                        let _ = kboot_orm::sqlite_bind_text(st, 3, fid); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                    }
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/friends/query" {
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT friend_id, display_name, order_tag FROM friends WHERE app_key = ? AND user_id = ? LIMIT 500");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
            var fid: u8[>..] = []; var dn: u8[>..] = []; var ot: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, fid); store::col_str(st, 1, dn); store::col_str(st, 2, ot);
                out.push('{');
                json_util::jb_str(out, "friend_id", fid[..], false);
                json_util::jb_str(out, "display_name", dn[..], true);
                json_util::jb_str(out, "order_tag", ot[..], true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    // ---- Sensitive Words ----
    if sub == "/sensitivewords/list" {
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT id, word, word_type FROM sensitive_words WHERE app_key = ? ORDER BY id DESC LIMIT 200");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
            var w: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 1, w);
                out.push('{');
                json_util::jb_i64(out, "id", kboot_orm::sqlite_col_int(st, 0), false);
                json_util::jb_str(out, "word", w[..], true);
                json_util::jb_i64(out, "word_type", kboot_orm::sqlite_col_int(st, 2), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"total\":0}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/sensitivewords/add" {
        var ws_nl: u8[>..] = []; json_util::body_obj_field_array_nl(body, "words", "word", ws_nl);
        var pos: i64 = 0;
        while pos < ws_nl.len {
            let nl = find(ws_nl[pos..], "\n");
            let end = if nl < 0 { ws_nl.len } else { pos + nl };
            let w = ws_nl[pos..end];
            if w.len > 0 {
                let st, e = kboot_orm::db_prepare(db, "INSERT OR REPLACE INTO sensitive_words(app_key, word, word_type, created_time) VALUES(?, ?, 1, ?)");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, w);
                    let _ = kboot_orm::sqlite_bind_int(st, 3, now); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/sensitivewords/del" {
        var ws_nl: u8[>..] = []; json_util::body_str_array_nl(body, "words", ws_nl);
        var pos: i64 = 0;
        while pos < ws_nl.len {
            let nl = find(ws_nl[pos..], "\n");
            let end = if nl < 0 { ws_nl.len } else { pos + nl };
            let w = ws_nl[pos..end];
            if w.len > 0 {
                let st, e = kboot_orm::db_prepare(db, "DELETE FROM sensitive_words WHERE app_key = ? AND word = ?");
                if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, w); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    // ---- Conversations & Global Convers ----
    if sub == "/convers/query" {
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT target_id, channel_type, sort_time, unread_count, is_top, undisturb_type FROM conversations WHERE app_key = ? AND user_id = ? AND is_delete = 0 ORDER BY is_top DESC, sort_time DESC LIMIT 100");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
            var tid: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, tid);
                out.push('{');
                json_util::jb_str(out, "user_id", uid[..], false);
                json_util::jb_str(out, "target_id", tid[..], true);
                json_util::jb_i64(out, "channel_type", kboot_orm::sqlite_col_int(st, 1), true);
                json_util::jb_i64(out, "sort_time", kboot_orm::sqlite_col_int(st, 2), true);
                json_util::jb_i64(out, "unread_count", kboot_orm::sqlite_col_int(st, 3), true);
                json_util::jb_i64(out, "is_top", kboot_orm::sqlite_col_int(st, 4), true);
                json_util::jb_i64(out, "undisturb_type", kboot_orm::sqlite_col_int(st, 5), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"is_finished\":true}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/globalconvers/query" {
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT sender_id, target_id, channel_type, MAX(msg_time) as t FROM messages WHERE app_key = ? AND is_delete = 0 GROUP BY conver_id, channel_type ORDER BY t DESC LIMIT 50");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
            var sid: u8[>..] = []; var tid: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, sid); store::col_str(st, 1, tid);
                out.push('{');
                json_util::jb_str(out, "user_id", sid[..], false);
                json_util::jb_str(out, "target_id", tid[..], true);
                json_util::jb_i64(out, "channel_type", kboot_orm::sqlite_col_int(st, 2), true);
                json_util::jb_i64(out, "time", kboot_orm::sqlite_col_int(st, 3), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"is_finished\":true}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    // ---- Extended Server API Routes ----
    if sub == "/messages/private/stream/send" {
        var fid: u8[>..] = []; var tid: u8[>..] = []; var mid: u8[>..] = []; var part: u8[>..] = [];
        let _ = json_util::body_str(body, "from_id", fid);
        let _ = json_util::body_str(body, "target_id", tid);
        let _ = json_util::body_str(body, "msg_id", mid);
        json_util::body_str_def(body, "partial_content", "", part);
        if fid.len == 0 || tid.len == 0 { json_util::err_json(resp, 400, 10007, "req body illegal"); return; }
        var recips: u8[>..] = []; var sres = store::SentMsgResult { .. };
        let ok = store::send_message(db, app_key, fid[..], tid[..], 1, "jg:stream", part[..], 3, "", mid[..], "", recips, sres);
        if ok { notify_ws_push(ws_port, app_key, fid[..], tid[..], 1, sres.msg_id[..], recips[..]); }
        var out: u8[>..] = [];
        out.push('{'); json_util::jb_str(out, "msg_id", sres.msg_id[..], false); out.push('}');
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/messages/markread" {
        var uid: u8[>..] = []; let _ = json_util::body_str(body, "user_id", uid);
        var mids_nl: u8[>..] = []; json_util::body_obj_field_array_nl(body, "msgs", "msg_id", mids_nl);
        var pos: i64 = 0;
        while uid.len > 0 && pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 { ext_store::record_msg_read(db, app_key, mid, uid[..]); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/hismsgs/import" {
        var sid: u8[>..] = []; var tid: u8[>..] = []; var mt: u8[>..] = []; var mc: u8[>..] = [];
        let _ = json_util::body_str(body, "sender_id", sid);
        if !json_util::body_str(body, "target_id", tid) { let _ = json_util::body_str(body, "receiver_id", tid); }
        json_util::body_str_def(body, "msg_type", "jg:text", mt);
        json_util::body_str_def(body, "msg_content", "", mc);
        let ctype = json_util::body_i64(body, "channel_type", 1) as! i32;
        var recips: u8[>..] = []; var sres = store::SentMsgResult { .. };
        if sid.len > 0 && tid.len > 0 {
            let _ = store::send_message(db, app_key, sid[..], tid[..], ctype, mt[..], mc[..], 3, "", "", "", recips, sres);
        }
        var out: u8[>..] = [];
        out.push('{'); json_util::jb_str(out, "msg_id", sres.msg_id[..], false); out.push('}');
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/private/globalmutemembers/add" || sub == "/private/globalmutemembers/del" ||
       sub == "/group/globalmutemembers/add" || sub == "/group/globalmutemembers/del" {
        let scope = if starts_with(sub, "/group/") { "group" } else { "private" };
        let is_add = ends_with(sub, "/add");
        var uids_nl: u8[>..] = []; json_util::body_str_array_nl(body, "user_ids", uids_nl);
        var pos: i64 = 0;
        while pos < uids_nl.len {
            let nl = find(uids_nl[pos..], "\n");
            let end = if nl < 0 { uids_nl.len } else { pos + nl };
            let uid = uids_nl[pos..end];
            if uid.len > 0 {
                if is_add {
                    let st, e = kboot_orm::db_prepare(db, "INSERT OR IGNORE INTO global_mute_members(app_key, scope, user_id, created_time) VALUES(?, ?, ?, ?)");
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, scope);
                        let _ = kboot_orm::sqlite_bind_text(st, 3, uid); let _ = kboot_orm::sqlite_bind_int(st, 4, now);
                        let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                    }
                } else {
                    let st, e = kboot_orm::db_prepare(db, "DELETE FROM global_mute_members WHERE app_key = ? AND scope = ? AND user_id = ?");
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, scope);
                        let _ = kboot_orm::sqlite_bind_text(st, 3, uid); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                    }
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/private/globalmutemembers/query" || sub == "/group/globalmutemembers/query" {
        let scope = if starts_with(sub, "/group/") { "group" } else { "private" };
        var out: u8[>..] = [];
        out.append("{\"items\":[");
        let st, e = kboot_orm::db_prepare(db, "SELECT user_id, created_time FROM global_mute_members WHERE app_key = ? AND scope = ? LIMIT 200");
        var first = true;
        if e.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, scope);
            var uid: u8[>..] = [];
            while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                if !first { out.push(','); }
                first = false;
                store::col_str(st, 0, uid);
                out.push('{');
                json_util::jb_str(out, "user_id", uid[..], false);
                json_util::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 1), true);
                out.push('}');
            }
            kboot_orm::sqlite_finalize(st);
        }
        out.append("],\"offset\":\"\"}");
        json_util::ok_json(resp, out[..]);
        return;
    }

    if sub == "/groups/groupmembermute/set" || sub == "/groups/groupmemberallow/set" {
        var gid: u8[>..] = []; let _ = json_util::body_str(body, "group_id", gid);
        let val = if sub == "/groups/groupmembermute/set" { json_util::body_i64(body, "is_mute", 1) } else { json_util::body_i64(body, "is_allow", 1) };
        var mids_nl: u8[>..] = []; json_util::body_str_array_nl(body, "member_ids", mids_nl);
        let sql = if sub == "/groups/groupmembermute/set" {
            "UPDATE group_members SET is_mute = ?, updated_time = ? WHERE app_key = ? AND group_id = ? AND member_id = ?"
        } else {
            "UPDATE group_members SET is_allow = ?, updated_time = ? WHERE app_key = ? AND group_id = ? AND member_id = ?"
        };
        var pos: i64 = 0;
        while gid.len > 0 && pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 {
                let st, e = kboot_orm::db_prepare(db, sql);
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_int(st, 1, val); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key); let _ = kboot_orm::sqlite_bind_text(st, 4, gid[..]);
                    let _ = kboot_orm::sqlite_bind_text(st, 5, mid); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/convers/top" || sub == "/convers/undisturb" || sub == "/convers/clearunread" || sub == "/convers/del" || sub == "/convers/add" {
        var uid: u8[>..] = []; let _ = json_util::body_str(body, "user_id", uid);
        var tid: u8[>..] = []; let _ = json_util::body_str(body, "target_id", tid);
        let ctype = json_util::body_i64(body, "channel_type", 1) as! i32;
        if uid.len > 0 && tid.len > 0 {
            if sub == "/convers/add" {
                store::upsert_conversation(db, app_key, uid[..], tid[..], ctype, "", "", 0, now, false);
            } else if sub == "/convers/top" {
                let is_top = if json_util::body_bool(body, "is_top", true) { 1 } else { 0 };
                let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET is_top = ?, top_updated_time = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_int(st, 1, is_top); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                    let _ = kboot_orm::sqlite_bind_int(st, 3, now); let _ = kboot_orm::sqlite_bind_text(st, 4, app_key);
                    let _ = kboot_orm::sqlite_bind_text(st, 5, uid[..]); let _ = kboot_orm::sqlite_bind_text(st, 6, tid[..]);
                    let _ = kboot_orm::sqlite_bind_int(st, 7, ctype); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
            } else if sub == "/convers/undisturb" {
                let ut = json_util::body_i64(body, "undisturb_type", 1);
                let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET undisturb_type = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_int(st, 1, ut); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key); let _ = kboot_orm::sqlite_bind_text(st, 4, uid[..]);
                    let _ = kboot_orm::sqlite_bind_text(st, 5, tid[..]); let _ = kboot_orm::sqlite_bind_int(st, 6, ctype);
                    let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
            } else if sub == "/convers/clearunread" {
                let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET unread_count = 0, unread_tag = 0, latest_read_index = latest_unread_index, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_int(st, 1, now); let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
                    let _ = kboot_orm::sqlite_bind_text(st, 3, uid[..]); let _ = kboot_orm::sqlite_bind_text(st, 4, tid[..]);
                    let _ = kboot_orm::sqlite_bind_int(st, 5, ctype); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
            } else if sub == "/convers/del" {
                let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET is_delete = 1, unread_count = 0, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
                if e.is_ok() {
                    let _ = kboot_orm::sqlite_bind_int(st, 1, now); let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
                    let _ = kboot_orm::sqlite_bind_text(st, 3, uid[..]); let _ = kboot_orm::sqlite_bind_text(st, 4, tid[..]);
                    let _ = kboot_orm::sqlite_bind_int(st, 5, ctype); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                }
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/usertags/add" || sub == "/usertags/del" || sub == "/usertags/clear" || sub == "/usertags/query" {
        if sub == "/usertags/query" {
            var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
            var out: u8[>..] = []; out.append("{\"user_id\":"); json::format_string(out, uid[..]); out.append(",\"tags\":[");
            let st, e = kboot_orm::db_prepare(db, "SELECT tag FROM user_tags WHERE app_key = ? AND user_id = ?");
            var first = true;
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
                var t: u8[>..] = [];
                while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                    if !first { out.push(','); }
                    first = false;
                    store::col_str(st, 0, t); json::format_string(out, t[..]);
                }
                kboot_orm::sqlite_finalize(st);
            }
            out.append("]}");
            json_util::ok_json(resp, out[..]);
            return;
        }
        var uid: u8[>..] = []; let _ = json_util::body_str(body, "user_id", uid);
        if sub == "/usertags/clear" && uid.len > 0 {
            let st, e = kboot_orm::db_prepare(db, "DELETE FROM user_tags WHERE app_key = ? AND user_id = ?");
            if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
            json_util::ok_null(resp);
            return;
        }
        var tags_nl: u8[>..] = []; json_util::body_str_array_nl(body, "tags", tags_nl);
        var pos: i64 = 0;
        while uid.len > 0 && pos < tags_nl.len {
            let nl = find(tags_nl[pos..], "\n");
            let end = if nl < 0 { tags_nl.len } else { pos + nl };
            let t = tags_nl[pos..end];
            if t.len > 0 {
                if sub == "/usertags/add" {
                    let st, e = kboot_orm::db_prepare(db, "INSERT OR IGNORE INTO user_tags(app_key, user_id, tag, created_time) VALUES(?, ?, ?, ?)");
                    if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]); let _ = kboot_orm::sqlite_bind_text(st, 3, t); let _ = kboot_orm::sqlite_bind_int(st, 4, now); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
                } else {
                    let st, e = kboot_orm::db_prepare(db, "DELETE FROM user_tags WHERE app_key = ? AND user_id = ? AND tag = ?");
                    if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]); let _ = kboot_orm::sqlite_bind_text(st, 3, t); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/friends/setdisplayname" {
        var uid: u8[>..] = []; var fid: u8[>..] = []; var dn: u8[>..] = [];
        let _ = json_util::body_str(body, "user_id", uid);
        let _ = json_util::body_str(body, "friend_id", fid);
        json_util::body_str_def(body, "friend_display_name", "", dn);
        if uid.len > 0 && fid.len > 0 {
            let st, e = kboot_orm::db_prepare(db, "UPDATE friends SET display_name = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND friend_id = ?");
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, dn[..]); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                let _ = kboot_orm::sqlite_bind_text(st, 3, app_key); let _ = kboot_orm::sqlite_bind_text(st, 4, uid[..]);
                let _ = kboot_orm::sqlite_bind_text(st, 5, fid[..]); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
            }
        }
        json_util::ok_null(resp);
        return;
    }

    if sub == "/binddevices/add" || sub == "/binddevices/del" || sub == "/binddevices/query" {
        if sub == "/binddevices/query" {
            var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
            var out: u8[>..] = []; out.append("{\"items\":[");
            let st, e = kboot_orm::db_prepare(db, "SELECT device_id, created_time FROM bind_devices WHERE app_key = ? AND user_id = ?");
            var first = true;
            if e.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]);
                var did: u8[>..] = [];
                while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                    if !first { out.push(','); }
                    first = false;
                    store::col_str(st, 0, did);
                    out.push('{'); json_util::jb_str(out, "device_id", did[..], false); json_util::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 1), true); out.push('}');
                }
                kboot_orm::sqlite_finalize(st);
            }
            out.append("]}");
            json_util::ok_json(resp, out[..]);
            return;
        }
        var uid: u8[>..] = []; let _ = json_util::body_str(body, "user_id", uid);
        var dids_nl: u8[>..] = []; json_util::body_str_array_nl(body, "device_ids", dids_nl);
        var pos: i64 = 0;
        while uid.len > 0 && pos < dids_nl.len {
            let nl = find(dids_nl[pos..], "\n");
            let end = if nl < 0 { dids_nl.len } else { pos + nl };
            let did = dids_nl[pos..end];
            if did.len > 0 {
                if sub == "/binddevices/add" {
                    let st, e = kboot_orm::db_prepare(db, "INSERT OR IGNORE INTO bind_devices(app_key, user_id, device_id, created_time) VALUES(?, ?, ?, ?)");
                    if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]); let _ = kboot_orm::sqlite_bind_text(st, 3, did); let _ = kboot_orm::sqlite_bind_int(st, 4, now); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
                } else {
                    let st, e = kboot_orm::db_prepare(db, "DELETE FROM bind_devices WHERE app_key = ? AND user_id = ? AND device_id = ?");
                    if e.is_ok() { let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, uid[..]); let _ = kboot_orm::sqlite_bind_text(st, 3, did); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st); }
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        json_util::ok_null(resp);
        return;
    }

    json_util::ok_null(resp);
}
