// KChat Server Interfaces Layer: Server-to-Server API Service (:9001, /kchat/api/*).

namespace api_gateway;

import std;
import json;
import kboot_ddd;
import kboot_http;
import kboot_orm;
import kense_plugin_protocol;
import server.domain.types;
import server.domain.admin_policy;
import server.application.admission_service;
import server.interfaces.admission_http;
import server.domain.json_codec;
import server.infrastructure.id_gen;
import server.infrastructure.chat_repo;
import server.infrastructure.ext_repo;
import server.infrastructure.api_repo;
import server.application.auth_service;
import server.domain.admin_policy;
import server.application.admission_service;
import server.interfaces.admission_http;
import server.interfaces.http_envelope;

fn notify_ws_push(ws_port: i32, app_key: const u8[:], sender_id: const u8[:],
                  target_id: const u8[:], ch_type: i32, msg_id: const u8[:],
                  recipients_nl: const u8[:]) {
    if ws_port <= 0 || recipients_nl.len == 0 { return; }
    var body: u8[>..] = [];
    body.push('{');
    json_codec::jb_str(body, "app_key", app_key, false);
    json_codec::jb_str(body, "sender_id", sender_id, true);
    json_codec::jb_str(body, "target_id", target_id, true);
    json_codec::jb_i64(body, "channel_type", ch_type, true);
    json_codec::jb_str(body, "msg_id", msg_id, true);
    json_codec::jb_str(body, "recipients", recipients_nl, true);
    body.push('}');
    var rh: u8[>..] = [];
    var rb: u8[>..] = [];
    var isec: u8[>..] = [];
    id_gen::internal_api_secret(isec);
    var ihdr: u8[>..] = [];
    format(ihdr, "X-KChat-Internal-Secret: ", isec[..], "\r\n");
    let _ = kboot_http::client_request("127.0.0.1", ws_port, "POST", "/kchat/internal/push",
        "application/json", ihdr[..], body[..], 1500, rh, rb);
}

fn notify_ws_kick(ws_port: i32, app_key: const u8[:], user_id: const u8[:], ext: const u8[:]) {
    if ws_port <= 0 { return; }
    var body: u8[>..] = [];
    body.push('{');
    json_codec::jb_str(body, "app_key", app_key, false);
    json_codec::jb_str(body, "user_id", user_id, true);
    json_codec::jb_str(body, "ext", ext, true);
    body.push('}');
    var rh: u8[>..] = [];
    var rb: u8[>..] = [];
    var isec: u8[>..] = [];
    id_gen::internal_api_secret(isec);
    var ihdr: u8[>..] = [];
    format(ihdr, "X-KChat-Internal-Secret: ", isec[..], "\r\n");
    let _ = kboot_http::client_request("127.0.0.1", ws_port, "POST", "/kchat/internal/kick",
        "application/json", ihdr[..], body[..], 1500, rh, rb);
}

fn query_ws_online(ws_port: i32, app_key: const u8[:], req_body: const u8[:], out: u8[>..]&) -> bool {
    if ws_port <= 0 { return false; }
    var rh: u8[>..] = [];
    var isec: u8[>..] = [];
    id_gen::internal_api_secret(isec);
    var extra: u8[>..] = [];
    format(extra, "x-kchat-app: ", app_key, "\r\nX-KChat-Internal-Secret: ", isec[..], "\r\n");
    let st = kboot_http::client_request("127.0.0.1", ws_port, "POST", "/kchat/internal/online",
        "application/json", extra[..], req_body, 1500, rh, out);
    return st == 200;
}

fn verify_signature(db: const kboot_orm::Db&, req: const kboot_http::Request&, resp: kboot_http::Response&,
                    app_out: types::AppInfo&, session_uid_out: u8[>..]&) -> bool {
    session_uid_out.clear();
    var rid: u8[>..] = [];
    rid.append("kchat_api_");
    id_gen::rand_alnum(11, rid);
    kboot_http::resp_set_header(resp, "x-kchat-request-id", rid[..]);

    let app_key = http_envelope::header_app(req);
    let nonce = trim(kboot_http::req_header(req, "x-kchat-nonce"));
    let ts_str = trim(kboot_http::req_header(req, "x-kchat-timestamp"));
    let sig = trim(kboot_http::req_header(req, "x-kchat-signature"));

    // Desktop and mobile clients receive a user session token, while the
    // app-secret signing key remains server-side. Accept a valid session token
    // as the authenticated API path when signature headers are absent.
    if nonce.len == 0 || ts_str.len == 0 || sig.len == 0 {
        if app_key.len > 0 && chat_repo::find_app_by_key(db, app_key, app_out) {
            var auth = trim(kboot_http::req_header(req, "authorization"));
            if starts_with(auth, "Bearer ") { auth = auth[7..]; }
            var uid: u8[>..] = []; var sid: u8[>..] = [];
            if auth.len > 0 && auth_service::verify_user_session(db, auth[..], app_key, app_out.app_secure_key[..], uid, sid) {
                session_uid_out.append(uid[..]);
                return true;
            }
        }
    }

    var ecode: i32 = 0;
    var emsg: u8[>..] = [];
    if !auth_service::verify_api_signature(db, app_key, nonce, ts_str, sig, app_out, ecode, emsg) {
        let status: i32 = if ecode == 10006 { 403 } else { 400 };
        http_envelope::err_json(resp, status, ecode, emsg[..]);
        return false;
    }
    return true;
}

fn dispatch(db: const kboot_orm::Db&, ws_port: i32, req: const kboot_http::Request&, resp: kboot_http::Response&) {
    http_envelope::cors_headers(req, resp);
    if req.method[..] == "OPTIONS" {
        kboot_http::resp_empty(resp, 204);
        return;
    }
    let p = req.path[..];
    if p == "/health" || p == "/healthz" {
        kboot_http::resp_json(resp, 200, "{\"status\":\"ok\",\"service\":\"kchat-api\"}");
        return;
    }
    if !starts_with(p, "/kchat/api/") {
        http_envelope::err_json(resp, 404, 10000, "not found");
        return;
    }

    var app = types::AppInfo { .. };
    var session_uid: u8[>..] = [];
    if !verify_signature(db, req, resp, app, session_uid) { return; }

    let sub = p[10..];
    let app_key = app.app_key[..];
    let now = kboot_ddd::now_ms();
    let body = req.body[..];

    // ---- Users & Bots ----
    if sub == "/users/register" || sub == "/bots/register" {
        var uid: u8[>..] = [];
        if !json_codec::body_str(body, "user_id", uid) || uid.len == 0 || uid.len > 127 {
            http_envelope::err_json(resp, 400, 10007, "req body illegal");
            return;
        }
        var nick: u8[>..] = []; json_codec::body_str_def(body, "nickname", uid[..], nick);
        var portrait: u8[>..] = []; json_codec::body_str_def(body, "user_portrait", "", portrait);
        var utype: i32 = if sub == "/bots/register" { 1 } else if json_codec::body_bool(body, "is_admin", false) { 2 } else { 0 };
        var tok: u8[>..] = [];
        var sid: u8[>..] = [];
        let registered = auth_service::register_api_user(db, app, uid[..], nick[..], portrait[..], utype, now, tok, sid);
        if registered == -1 { http_envelope::err_json(resp, 500, 18000, "registration unavailable"); return; }
        if registered == 0 { http_envelope::err_json(resp, 500, 18000, "registration failed"); return; }
        if registered != 1 { admission_http::deny(resp, registered); return; }
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "user_id", uid[..], false);
        json_codec::jb_str(data, "token", tok[..], true);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/users/update" || sub == "/bots/update" {
        var uid: u8[>..] = [];
        if !json_codec::body_str(body, "user_id", uid) || uid.len == 0 {
            http_envelope::err_json(resp, 400, 10007, "req body illegal");
            return;
        }
        var nick: u8[>..] = []; json_codec::body_str_def(body, "nickname", "", nick);
        var portrait: u8[>..] = []; json_codec::body_str_def(body, "user_portrait", "", portrait);
        let utype: i32 = if sub == "/bots/update" { 1 } else { 0 };
        var existing = types::UserRecord { .. };
        if !chat_repo::find_user(db, app_key, uid[..], existing) {
            http_envelope::err_json(resp, 404, 10102, "user not found");
            return;
        }
        let _ = chat_repo::upsert_user(db, app_key, uid[..], nick[..], portrait[..], utype, "{}");
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/users/info" {
        var uid: u8[>..] = [];
        let _ = kboot_http::req_query(req, "user_id", uid);
        if uid.len == 0 { http_envelope::err_json(resp, 400, 10010, "user_id required"); return; }
        var u = types::UserRecord { .. };
        if !chat_repo::find_user(db, app_key, uid[..], u) {
            http_envelope::err_json(resp, 200, 10102, "user not exist");
            return;
        }
        var data: u8[>..] = [];
        chat_repo::format_user_obj_json(u, data);
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/users/settings/set" {
        var uid: u8[>..] = [];
        if !json_codec::body_str(body, "user_id", uid) || uid.len == 0 {
            http_envelope::err_json(resp, 400, 10007, "req body illegal"); return;
        }
        api_repo::set_user_settings_raw(db, app_key, uid[..], body, now);
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/users/settings/get" {
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        var sjson: u8[>..] = [];
        let _ = chat_repo::user_settings_get(db, app_key, uid[..], sjson);
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "user_id", uid[..], false);
        json_codec::jb_raw(data, "settings", sjson[..], true);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/users/kick" {
        var uid: u8[>..] = []; var ext: u8[>..] = [];
        let _ = json_codec::body_str(body, "user_id", uid);
        json_codec::body_str_def(body, "ext", "", ext);
        if uid.len > 0 { notify_ws_kick(ws_port, app_key, uid[..], ext[..]); }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/users/onlinestatus/query" {
        var rb: u8[>..] = [];
        if query_ws_online(ws_port, app_key, body, rb) && rb.len > 0 {
            kboot_http::resp_json(resp, 200, rb[..]);
            return;
        }
        http_envelope::ok_json(resp, "{\"items\":[]}");
        return;
    }

    if sub == "/users/banusers/ban" || sub == "/users/banusers/unban" {
        var uids_nl: u8[>..] = [];
        json_codec::body_obj_field_array_nl(body, "items", "user_id", uids_nl);
        var pos: i64 = 0;
        while pos < uids_nl.len {
            let nl = find(uids_nl[pos..], "\n");
            let end = if nl < 0 { uids_nl.len } else { pos + nl };
            let uid = uids_nl[pos..end];
            if uid.len > 0 {
                if sub == "/users/banusers/ban" {
                    api_repo::ban_user(db, app_key, uid, now);
                    notify_ws_kick(ws_port, app_key, uid, "banned");
                } else {
                    api_repo::unban_user(db, app_key, uid);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/users/banusers/query" {
        var out: u8[>..] = [];
        api_repo::bans_json(db, app_key, out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/users/blockusers/block" || sub == "/users/blockusers/unblock" {
        var uid: u8[>..] = []; let _ = json_codec::body_str(body, "user_id", uid);
        var blks_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "block_user_ids", blks_nl);
        var pos: i64 = 0;
        while uid.len > 0 && pos < blks_nl.len {
            let nl = find(blks_nl[pos..], "\n");
            let end = if nl < 0 { blks_nl.len } else { pos + nl };
            let buid = blks_nl[pos..end];
            if buid.len > 0 {
                if sub == "/users/blockusers/block" {
                    api_repo::add_block(db, app_key, uid[..], buid, now);
                } else {
                    api_repo::del_block(db, app_key, uid[..], buid);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/users/blockusers/query" {
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        var out: u8[>..] = [];
        api_repo::blocks_json(db, app_key, uid[..], out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    // ---- Messages ----
    if sub == "/messages/private/send" || sub == "/messages/system/send" || sub == "/messages/group/send" || sub == "/messages/broadcast/send" {
        var sender_id: u8[>..] = []; var msg_type: u8[>..] = []; var msg_content: u8[>..] = []; var req_mid: u8[>..] = [];
        let _ = json_codec::body_str(body, "sender_id", sender_id);
        let _ = json_codec::body_str(body, "msg_type", msg_type);
        let _ = json_codec::body_str(body, "msg_content", msg_content);
        let _ = json_codec::body_str(body, "msg_id", req_mid);
        if sender_id.len == 0 || msg_type.len == 0 || msg_content.len == 0 {
            http_envelope::err_json(resp, 400, 10007, "req body illegal");
            return;
        }
        if msg_type[..] == types::MSG_CARD {
            var chk = kplugin::PluginCardEnvelope { .. };
            if !kplugin::decode_card_envelope(msg_content[..], chk) {
                http_envelope::err_json(resp, 400, 10007, "invalid kchat:card envelope");
                return;
            }
        }
        let ch_type: i32 = if sub == "/messages/group/send" { 2 } else if sub == "/messages/system/send" { 4 } else if sub == "/messages/broadcast/send" { 6 } else { 1 };

        var targets: u8[>..] = [];
        var t1: u8[>..] = [];
        if json_codec::body_str(body, "target_id", t1) && t1.len > 0 { targets.append(t1[..]); }
        var t2: u8[>..] = [];
        if json_codec::body_str(body, "receiver_id", t2) && t2.len > 0 {
            if targets.len > 0 { targets.push('\n'); }
            targets.append(t2[..]);
        }
        var tarr: u8[>..] = [];
        json_codec::body_str_array_nl(body, "target_ids", tarr);
        if tarr.len == 0 { json_codec::body_str_array_nl(body, "receiver_ids", tarr); }
        if tarr.len > 0 {
            if targets.len > 0 { targets.push('\n'); }
            targets.append(tarr[..]);
        }
        if sub == "/messages/broadcast/send" && targets.len == 0 {
            targets.append("__broadcast__");
        }
        if targets.len == 0 {
            http_envelope::err_json(resp, 400, 10007, "target_id required");
            return;
        }

        var ret: u8[>..] = [];
        ret.push('[');
        var first = true;
        var pos: i64 = 0;
        var recips: u8[>..] = [];
        var sres = types::SentMsgResult { .. };
        while pos < targets.len {
            let nl = find(targets[pos..], "\n");
            let end = if nl < 0 { targets.len } else { pos + nl };
            let tid = targets[pos..end];
            if tid.len > 0 {
                let ok = chat_repo::send_message(db, app_key, sender_id[..], tid, ch_type, msg_type[..],
                    msg_content[..], 3, "", req_mid[..], "", recips, sres);
                if ok {
                    ext_repo::record_stat(db, app_key, "msg", ch_type, 1);
                    ext_repo::record_connect_log(db,app_key,sender_id[..],"","business","message_sent",sub,tid,0,"","api");
                    ext_repo::enqueue_webhook(db, app_key, sres.msg_id[..], sender_id[..], tid, ch_type, msg_type[..]);
                    notify_ws_push(ws_port, app_key, sender_id[..], tid, ch_type, sres.msg_id[..], recips[..]);
                    if !first { ret.push(','); }
                    first = false;
                    ret.push('{');
                    json_codec::jb_str(ret, "target_id", tid, false);
                    json_codec::jb_str(ret, "msg_id", sres.msg_id[..], true);
                    ret.push('}');
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        ret.push(']');
        http_envelope::ok_json(resp, ret[..]);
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
        let ctype = json_codec::parse_i64_or(ct_s[..], 1) as! i32;
        var lim = json_codec::parse_i64_or(cnt_s[..], 20);
        if lim <= 0 || lim > 100 { lim = 20; }
        let start_t = json_codec::parse_i64_or(start_s[..], 0);
        let is_pos = json_codec::parse_i64_or(ord_s[..], 0) > 0;

        var conv_id: u8[>..] = [];
        types::make_conver_id(from_id[..], target_id[..], ctype, conv_id);
        var out: u8[>..] = [];
        api_repo::history_json(db, app_key, conv_id[..], ctype, start_t, lim, is_pos, out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/hismsgs/recall" {
        var mid: u8[>..] = [];
        if json_codec::body_str(body, "msg_id", mid) && mid.len > 0 {
            let _ = chat_repo::recall_message(db, app_key, mid[..]);
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/hismsgs/modify" {
        var mid: u8[>..] = []; var mt: u8[>..] = []; var mc: u8[>..] = [];
        let _ = json_codec::body_str(body, "msg_id", mid);
        json_codec::body_str_def(body, "msg_type", "", mt);
        json_codec::body_str_def(body, "msg_content", "", mc);
        if mid.len > 0 { let _ = chat_repo::modify_message(db, app_key, mid[..], mt[..], mc[..]); }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/hismsgs/del" {
        var mids_nl: u8[>..] = [];
        json_codec::body_obj_field_array_nl(body, "msgs", "msg_id", mids_nl);
        var pos: i64 = 0;
        while pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 { chat_repo::delete_message(db, app_key, mid); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/hismsgs/clean" {
        var fid: u8[>..] = []; var tid: u8[>..] = [];
        let _ = json_codec::body_str(body, "from_id", fid);
        let _ = json_codec::body_str(body, "target_id", tid);
        let ctype = json_codec::body_i64(body, "channel_type", 1) as! i32;
        var conv_id: u8[>..] = [];
        types::make_conver_id(fid[..], tid[..], ctype, conv_id);
        api_repo::clean_history(db, app_key, conv_id[..], ctype);
        http_envelope::ok_null(resp);
        return;
    }

    // ---- Groups ----
    if sub == "/groups/add" || sub == "/groups/members/add" {
        var gid: u8[>..] = []; var gname: u8[>..] = []; var gport: u8[>..] = [];
        let _ = json_codec::body_str(body, "group_id", gid);
        if gid.len == 0 { http_envelope::err_json(resp, 400, 10007, "group_id required"); return; }
        json_codec::body_str_def(body, "group_name", "", gname);
        json_codec::body_str_def(body, "group_portrait", "", gport);
        var mems_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "member_ids", mems_nl);
        var owner: u8[>..] = [];
        var pos: i64 = 0;
        while pos < mems_nl.len {
            let nl = find(mems_nl[pos..], "\n");
            let end = if nl < 0 { mems_nl.len } else { pos + nl };
            let mid = mems_nl[pos..end];
            if mid.len > 0 {
                let is_owner = owner.len == 0;
                if is_owner { owner.append(mid); }
                let _ = chat_repo::add_group_member(db, app_key, gid[..], mid, if is_owner { 2 } else { 0 });
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        let _ = chat_repo::upsert_group(db, app_key, gid[..], gname[..], gport[..], owner[..]);
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/update" {
        var gid: u8[>..] = []; var gname: u8[>..] = []; var gport: u8[>..] = [];
        let _ = json_codec::body_str(body, "group_id", gid);
        json_codec::body_str_def(body, "group_name", "", gname);
        json_codec::body_str_def(body, "group_portrait", "", gport);
        if gid.len > 0 { let _ = chat_repo::upsert_group(db, app_key, gid[..], gname[..], gport[..], ""); }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/del" {
        var gid: u8[>..] = [];
        if json_codec::body_str(body, "group_id", gid) && gid.len > 0 {
            chat_repo::dissolve_group(db, app_key, gid[..]);
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/info" {
        var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
        var g = types::GroupRecord { .. };
        if !chat_repo::find_group(db, app_key, gid[..], g) {
            http_envelope::err_json(resp, 200, 13001, "group not exist");
            return;
        }
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "group_id", g.group_id[..], false);
        json_codec::jb_str(data, "group_name", g.group_name[..], true);
        json_codec::jb_str(data, "group_portrait", g.group_portrait[..], true);
        json_codec::jb_i64(data, "is_mute", g.is_mute, true);
        json_codec::jb_i64(data, "member_count", g.member_count, true);
        json_codec::jb_i64(data, "updated_time", g.updated_time, true);
        data.push('}');
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if sub == "/groups/members/del" {
        var gid: u8[>..] = []; let _ = json_codec::body_str(body, "group_id", gid);
        var mems_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "member_ids", mems_nl);
        var pos: i64 = 0;
        while gid.len > 0 && pos < mems_nl.len {
            let nl = find(mems_nl[pos..], "\n");
            let end = if nl < 0 { mems_nl.len } else { pos + nl };
            let mid = mems_nl[pos..end];
            if mid.len > 0 { chat_repo::del_group_member(db, app_key, gid[..], mid); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/groups/members/query" {
        var gid: u8[>..] = []; let _ = kboot_http::req_query(req, "group_id", gid);
        var out: u8[>..] = [];
        api_repo::group_members_json(db, app_key, gid[..], out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/groups/groupmute/set" {
        var gid: u8[>..] = []; let _ = json_codec::body_str(body, "group_id", gid);
        let is_mute = json_codec::body_i64(body, "is_mute", 0);
        if gid.len > 0 {
            api_repo::set_group_mute(db, app_key, gid[..], is_mute, now);
        }
        http_envelope::ok_null(resp);
        return;
    }

    // ---- Friends ----
    if sub == "/friends/add" || sub == "/friends/del" {
        var uid: u8[>..] = []; let _ = json_codec::body_str(body, "user_id", uid);
        var fids_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "friend_ids", fids_nl);
        var pos: i64 = 0;
        while uid.len > 0 && pos < fids_nl.len {
            let nl = find(fids_nl[pos..], "\n");
            let end = if nl < 0 { fids_nl.len } else { pos + nl };
            let fid = fids_nl[pos..end];
            if fid.len > 0 {
                if sub == "/friends/add" {
                    api_repo::add_friend(db, app_key, uid[..], fid, now);
                } else {
                    api_repo::del_friend(db, app_key, uid[..], fid);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/friends/query" {
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        var out: u8[>..] = [];
        api_repo::friends_json(db, app_key, uid[..], out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    // ---- Sensitive Words ----
    if sub == "/sensitivewords/list" {
        var out: u8[>..] = [];
        api_repo::sensitive_words_json(db, app_key, out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/sensitivewords/add" {
        var ws_nl: u8[>..] = []; json_codec::body_obj_field_array_nl(body, "words", "word", ws_nl);
        var pos: i64 = 0;
        while pos < ws_nl.len {
            let nl = find(ws_nl[pos..], "\n");
            let end = if nl < 0 { ws_nl.len } else { pos + nl };
            let w = ws_nl[pos..end];
            if w.len > 0 {
                api_repo::add_sensitive_word(db, app_key, w, now);
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/sensitivewords/del" {
        var ws_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "words", ws_nl);
        var pos: i64 = 0;
        while pos < ws_nl.len {
            let nl = find(ws_nl[pos..], "\n");
            let end = if nl < 0 { ws_nl.len } else { pos + nl };
            let w = ws_nl[pos..end];
            if w.len > 0 {
                api_repo::del_sensitive_word(db, app_key, w);
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    // ---- Conversations & Global Convers ----
    if sub == "/convers/query" {
        var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
        var out: u8[>..] = [];
        api_repo::convers_json(db, app_key, uid[..], out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/globalconvers/query" {
        var out: u8[>..] = [];
        api_repo::global_convers_json(db, app_key, out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    // ---- Extended Server API Routes ----
    if sub == "/messages/private/stream/send" || sub == "/messages/group/stream/send" {
        var fid: u8[>..] = []; var tid: u8[>..] = []; var mid: u8[>..] = []; var part: u8[>..] = [];
        let _ = json_codec::body_str(body, "from_id", fid);
        let _ = json_codec::body_str(body, "target_id", tid);
        let _ = json_codec::body_str(body, "msg_id", mid);
        json_codec::body_str_def(body, "partial_content", "", part);
        if fid.len == 0 || tid.len == 0 { http_envelope::err_json(resp, 400, 10007, "req body illegal"); return; }
        let s_ch: i32 = if sub == "/messages/group/stream/send" { 2 } else { 1 };
        var recips: u8[>..] = []; var sres = types::SentMsgResult { .. };
        let ok = chat_repo::send_message(db, app_key, fid[..], tid[..], s_ch, types::MSG_STREAM, part[..], 3, "", mid[..], "", recips, sres);
        if ok { notify_ws_push(ws_port, app_key, fid[..], tid[..], s_ch, sres.msg_id[..], recips[..]); }
        var out: u8[>..] = [];
        out.push('{'); json_codec::jb_str(out, "msg_id", sres.msg_id[..], false); out.push('}');
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/messages/markread" {
        var uid: u8[>..] = []; let _ = json_codec::body_str(body, "user_id", uid);
        var mids_nl: u8[>..] = []; json_codec::body_obj_field_array_nl(body, "msgs", "msg_id", mids_nl);
        var pos: i64 = 0;
        while uid.len > 0 && pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 { ext_repo::record_msg_read(db, app_key, mid, uid[..]); }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/hismsgs/import" {
        var sid: u8[>..] = []; var tid: u8[>..] = []; var mt: u8[>..] = []; var mc: u8[>..] = [];
        let _ = json_codec::body_str(body, "sender_id", sid);
        if !json_codec::body_str(body, "target_id", tid) { let _ = json_codec::body_str(body, "receiver_id", tid); }
        json_codec::body_str_def(body, "msg_type", types::MSG_TEXT, mt);
        json_codec::body_str_def(body, "msg_content", "", mc);
        let ctype = json_codec::body_i64(body, "channel_type", 1) as! i32;
        var recips: u8[>..] = []; var sres = types::SentMsgResult { .. };
        if sid.len > 0 && tid.len > 0 {
            let _ = chat_repo::send_message(db, app_key, sid[..], tid[..], ctype, mt[..], mc[..], 3, "", "", "", recips, sres);
        }
        var out: u8[>..] = [];
        out.push('{'); json_codec::jb_str(out, "msg_id", sres.msg_id[..], false); out.push('}');
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/private/globalmutemembers/add" || sub == "/private/globalmutemembers/del" ||
       sub == "/group/globalmutemembers/add" || sub == "/group/globalmutemembers/del" {
        let scope = if starts_with(sub, "/group/") { "group" } else { "private" };
        let is_add = ends_with(sub, "/add");
        var uids_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "user_ids", uids_nl);
        var pos: i64 = 0;
        while pos < uids_nl.len {
            let nl = find(uids_nl[pos..], "\n");
            let end = if nl < 0 { uids_nl.len } else { pos + nl };
            let uid = uids_nl[pos..end];
            if uid.len > 0 {
                if is_add {
                    api_repo::add_global_mute(db, app_key, scope, uid, now);
                } else {
                    api_repo::del_global_mute(db, app_key, scope, uid);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/private/globalmutemembers/query" || sub == "/group/globalmutemembers/query" {
        let scope = if starts_with(sub, "/group/") { "group" } else { "private" };
        var out: u8[>..] = [];
        api_repo::global_mute_json(db, app_key, scope, out);
        http_envelope::ok_json(resp, out[..]);
        return;
    }

    if sub == "/groups/groupmembermute/set" || sub == "/groups/groupmemberallow/set" {
        var gid: u8[>..] = []; let _ = json_codec::body_str(body, "group_id", gid);
        let val = if sub == "/groups/groupmembermute/set" { json_codec::body_i64(body, "is_mute", 1) } else { json_codec::body_i64(body, "is_allow", 1) };
        var mids_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "member_ids", mids_nl);
        var pos: i64 = 0;
        while gid.len > 0 && pos < mids_nl.len {
            let nl = find(mids_nl[pos..], "\n");
            let end = if nl < 0 { mids_nl.len } else { pos + nl };
            let mid = mids_nl[pos..end];
            if mid.len > 0 {
                api_repo::set_member_flag(db, app_key, gid[..], mid, sub == "/groups/groupmembermute/set", val, now);
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/convers/top" || sub == "/convers/undisturb" || sub == "/convers/clearunread" || sub == "/convers/del" || sub == "/convers/add" {
        var uid: u8[>..] = []; let _ = json_codec::body_str(body, "user_id", uid);
        var tid: u8[>..] = []; let _ = json_codec::body_str(body, "target_id", tid);
        let ctype = json_codec::body_i64(body, "channel_type", 1) as! i32;
        if uid.len > 0 && tid.len > 0 {
            if sub == "/convers/add" {
                chat_repo::upsert_conversation(db, app_key, uid[..], tid[..], ctype, "", "", 0, now, false);
            } else if sub == "/convers/top" {
                let is_top = if json_codec::body_bool(body, "is_top", true) { 1 } else { 0 };
                api_repo::set_conver_top(db, app_key, uid[..], tid[..], ctype, is_top, now);
            } else if sub == "/convers/undisturb" {
                let ut = json_codec::body_i64(body, "undisturb_type", 1);
                api_repo::set_conver_undisturb(db, app_key, uid[..], tid[..], ctype, ut, now);
            } else if sub == "/convers/clearunread" {
                api_repo::clear_conver_unread(db, app_key, uid[..], tid[..], ctype, now);
            } else if sub == "/convers/del" {
                api_repo::hide_conver(db, app_key, uid[..], tid[..], ctype, now);
            }
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/usertags/add" || sub == "/usertags/del" || sub == "/usertags/clear" || sub == "/usertags/query" {
        if sub == "/usertags/query" {
            var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
            var out: u8[>..] = [];
            api_repo::user_tags_json(db, app_key, uid[..], out);
            http_envelope::ok_json(resp, out[..]);
            return;
        }
        var uid: u8[>..] = []; let _ = json_codec::body_str(body, "user_id", uid);
        if sub == "/usertags/clear" && uid.len > 0 {
            api_repo::clear_user_tags(db, app_key, uid[..]);
            http_envelope::ok_null(resp);
            return;
        }
        var tags_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "tags", tags_nl);
        var pos: i64 = 0;
        while uid.len > 0 && pos < tags_nl.len {
            let nl = find(tags_nl[pos..], "\n");
            let end = if nl < 0 { tags_nl.len } else { pos + nl };
            let t = tags_nl[pos..end];
            if t.len > 0 {
                if sub == "/usertags/add" {
                    api_repo::add_user_tag(db, app_key, uid[..], t, now);
                } else {
                    api_repo::del_user_tag(db, app_key, uid[..], t);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/friends/setdisplayname" {
        var uid: u8[>..] = []; var fid: u8[>..] = []; var dn: u8[>..] = [];
        let _ = json_codec::body_str(body, "user_id", uid);
        let _ = json_codec::body_str(body, "friend_id", fid);
        json_codec::body_str_def(body, "friend_display_name", "", dn);
        if uid.len > 0 && fid.len > 0 {
            api_repo::set_friend_display_name(db, app_key, uid[..], fid[..], dn[..], now);
        }
        http_envelope::ok_null(resp);
        return;
    }

    if sub == "/binddevices/add" || sub == "/binddevices/del" || sub == "/binddevices/query" {
        if sub == "/binddevices/query" {
            var uid: u8[>..] = []; let _ = kboot_http::req_query(req, "user_id", uid);
            var out: u8[>..] = [];
            api_repo::bind_devices_json(db, app_key, uid[..], out);
            http_envelope::ok_json(resp, out[..]);
            return;
        }
        var uid: u8[>..] = []; let _ = json_codec::body_str(body, "user_id", uid);
        var dids_nl: u8[>..] = []; json_codec::body_str_array_nl(body, "device_ids", dids_nl);
        var pos: i64 = 0;
        while uid.len > 0 && pos < dids_nl.len {
            let nl = find(dids_nl[pos..], "\n");
            let end = if nl < 0 { dids_nl.len } else { pos + nl };
            let did = dids_nl[pos..end];
            if did.len > 0 {
                if sub == "/binddevices/add" {
                    api_repo::add_bind_device(db, app_key, uid[..], did, now);
                } else {
                    api_repo::del_bind_device(db, app_key, uid[..], did);
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        http_envelope::ok_null(resp);
        return;
    }

    http_envelope::ok_null(resp);
}
