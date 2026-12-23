// KChat Server Infrastructure Layer: Real-Time Binary WebSocket Hub (KChatWsHub).

namespace ws_hub;

import std;
import json;
import net;
import net.ws;
import kboot_ddd;
import kboot_orm;
import kboot_realtime;
import server.domain.types;
import server.domain.protocol;
import server.domain.json_codec;
import server.domain.token;
import server.infrastructure.id_gen;
import server.infrastructure.db_dialect;
import server.infrastructure.chat_repo;
import server.infrastructure.ext_repo;

struct WsConn {
    active:         bool = false,
    connected:      bool = false,
    fd:             i64 = -1,
    has_obf:        bool = false,
    obf_code:       u8[8] = [0; 8],
    app_key:        u8[..63] = "",
    user_id:        u8[..127] = "",
    session_id:     u8[..31] = "",
    auth_sid:       u8[..63] = "",
    auth_expiry:    i64 = 0,
    device_id:      u8[..127] = "",
    platform:       u8[..31] = "",
    server_idx:     i32 = 0,
    last_active_ms: i64 = 0,
    last_ping_ms:   i64 = 0,
    rx_off:         i64 = 0,
    rx_len:         i64 = 0,
}

root struct KChatWsHub {
    conns:      WsConn[>..<] = [],
    rx_arena:   u8[>..] = [],
    total_msgs: i64 = 0,
    total_conn: i64 = 0,
}

fn active_count(hub: const KChatWsHub&) -> i64 {
    var n: i64 = 0;
    for i in hub.conns.len {
        if hub.conns[i].active && hub.conns[i].connected { n += 1; }
    }
    return n;
}

fn compact_rx_arena(hub: KChatWsHub&) {
    var next: u8[>..] = [];
    for i in hub.conns.len {
        if hub.conns[i].active && hub.conns[i].rx_len > 0 {
            let off = hub.conns[i].rx_off;
            let len = hub.conns[i].rx_len;
            let new_off = next.len;
            next.append(hub.rx_arena[off..off + len]);
            hub.conns[i].rx_off = new_off;
        } else {
            hub.conns[i].rx_off = 0;
            hub.conns[i].rx_len = 0;
        }
    }
    hub.rx_arena.clear();
    hub.rx_arena.append(next[..]);
}

fn close_slot(hub: KChatWsHub&, idx: i64) {
    if idx < 0 || idx >= hub.conns.len { return; }
    if hub.conns[idx].fd > 0 {
        net::close(hub.conns[idx].fd);
    }
    hub.conns[idx].active = false;
    hub.conns[idx].connected = false;
    hub.conns[idx].fd = -1;
    hub.conns[idx].rx_off = 0;
    hub.conns[idx].rx_len = 0;
}

fn close_all(hub: KChatWsHub&) {
    for i in hub.conns.len {
        if hub.conns[i].active || hub.conns[i].fd > 0 {
            close_slot(hub, i);
        }
    }
}

fn register_connection(hub: KChatWsHub&, sock_fd: i64) {
    let now = kboot_ddd::now_ms();
    var sess: u8[>..] = [];
    id_gen::rand_alnum(11, sess);

    var slot: i64 = -1;
    for i in hub.conns.len {
        if !hub.conns[i].active { slot = i; break; }
    }
    let conn = WsConn {
        active: true,
        connected: false,
        fd: sock_fd,
        has_obf: false,
        session_id: kboot_ddd::clip(sess[..], 31),
        last_active_ms: now,
        last_ping_ms: now,
        ..
    };
    if slot >= 0 {
        hub.conns[slot] = conn;
    } else {
        hub.conns.push(conn);
    }
    hub.total_conn += 1;
}

fn send_ws_binary(fd: i64, payload: const u8[:]) -> bool {
    if fd <= 0 { return false; }
    var frame: u8[>..] = [];
    let zmask: u8[4] = [0, 0, 0, 0];
    ws::encode_frame(ws::OP_BINARY, payload, true, false, zmask, frame);
    return net::write_all(fd, frame[..]);
}

fn send_im_msg(conn: const WsConn&, cmd: i32, qos: i32, body_pb: const u8[:]) -> bool {
    var wire: u8[>..] = [];
    protocol::encode_ws_msg(cmd, qos, body_pb, conn.has_obf, conn.obf_code, wire);
    return send_ws_binary(conn.fd, wire[..]);
}

fn is_user_online(hub: const KChatWsHub&, app_key: const u8[:], user_id: const u8[:]) -> bool {
    for i in hub.conns.len {
        if hub.conns[i].active && hub.conns[i].connected &&
           hub.conns[i].app_key[..] == app_key && hub.conns[i].user_id[..] == user_id {
            return true;
        }
    }
    return false;
}

fn format_user_online_devices_json(hub: const KChatWsHub&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) -> bool {
    var online = false;
    out.push('[');
    var first = true;
    for i in hub.conns.len {
        if hub.conns[i].active && hub.conns[i].connected &&
           hub.conns[i].app_key[..] == app_key && hub.conns[i].user_id[..] == user_id {
            online = true;
            if !first { out.push(','); }
            first = false;
            out.push('{');
            json_codec::jb_str(out, "device_id", hub.conns[i].device_id[..], false);
            json_codec::jb_str(out, "platform", hub.conns[i].platform[..], true);
            out.push('}');
        }
    }
    out.push(']');
    return online;
}

fn push_down_msg(hub: KChatWsHub&, app_key: const u8[:], user_id: const u8[:],
                 exclude_session: const u8[:], down_pb: const u8[:], topic: const u8[:] = "msg") -> i64 {
    let now = kboot_ddd::now_ms();
    var delivered: i64 = 0;
    var pub_pb: u8[>..] = [];
    for i in hub.conns.len {
        if !hub.conns[i].active || !hub.conns[i].connected { continue; }
        if hub.conns[i].app_key[..] != app_key || hub.conns[i].user_id[..] != user_id { continue; }
        if now >= hub.conns[i].auth_expiry { continue; }
        if exclude_session.len > 0 && hub.conns[i].session_id[..] == exclude_session { continue; }
        hub.conns[i].server_idx += 1;
        protocol::encode_publish_body(hub.conns[i].server_idx, topic, user_id, now, down_pb, pub_pb);
        if send_im_msg(hub.conns[i], protocol::CMD_PUBLISH, protocol::QOS_NEED_ACK, pub_pb[..]) {
            delivered += 1;
        } else {
            close_slot(hub, i);
        }
    }
    return delivered;
}

fn kick_user(hub: KChatWsHub&, app_key: const u8[:], user_id: const u8[:], ext: const u8[:]) -> i64 {
    let now = kboot_ddd::now_ms();
    var disc_pb: u8[>..] = [];
    protocol::put_i32(disc_pb, 1, 11011); // CONNECT_KICKED_OFF
    protocol::put_i64(disc_pb, 2, now);
    protocol::put_bytes(disc_pb, 3, ext);
    var kicked: i64 = 0;
    for i in hub.conns.len {
        if !hub.conns[i].active || !hub.conns[i].connected { continue; }
        if hub.conns[i].app_key[..] != app_key || hub.conns[i].user_id[..] != user_id { continue; }
        let _ = send_im_msg(hub.conns[i], protocol::CMD_DISCONNECT, protocol::QOS_NO_ACK, disc_pb[..]);
        close_slot(hub, i);
        kicked += 1;
    }
    return kicked;
}

fn kick_session(hub: KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                auth_sid: const u8[:], others_only: bool, ext: const u8[:]) -> i64 {
    let now = kboot_ddd::now_ms();
    var disc_pb: u8[>..] = [];
    protocol::put_i32(disc_pb, 1, 11011);
    protocol::put_i64(disc_pb, 2, now);
    protocol::put_bytes(disc_pb, 3, ext);
    var kicked: i64 = 0;
    for i in hub.conns.len {
        if !hub.conns[i].active || !hub.conns[i].connected { continue; }
        if hub.conns[i].app_key[..] != app_key || hub.conns[i].user_id[..] != user_id { continue; }
        let matched = if others_only { hub.conns[i].auth_sid[..] != auth_sid } else { auth_sid.len == 0 || hub.conns[i].auth_sid[..] == auth_sid };
        if !matched { continue; }
        let _ = send_im_msg(hub.conns[i], protocol::CMD_DISCONNECT, protocol::QOS_NO_ACK, disc_pb[..]);
        disconnect_slot(hub, db, i);
        kicked += 1;
    }
    return kicked;
}

// ---- Connect / Publish / Query protocol handlers ----

fn notify_status_subscribers(hub: KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:], uid: const u8[:], online: bool) {
    if app_key.len == 0 || uid.len == 0 { return; }
    var subs_nl: u8[>..] = [];
    ext_repo::list_status_subscribers(db, app_key, uid, subs_nl);
    if subs_nl.len == 0 { return; }
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "user_id", uid, false);
    json_codec::jb_bool(payload, "is_online", online, true);
    payload.push('}');
    var st_down: u8[>..] = [];
    protocol::encode_down_msg_pb(uid, 8, types::MSG_ONLINE, uid, "", 0,
        payload[..], kboot_ddd::now_ms(), 0, false, "", false, 0, 0, 0, "", "", "", st_down);
    var pos: i64 = 0;
    while pos < subs_nl.len {
        let nl = find(subs_nl[pos..], "\n");
        let end = if nl < 0 { subs_nl.len } else { pos + nl };
        let sub_u = subs_nl[pos..end];
        if sub_u.len > 0 && sub_u != uid { let _ = push_down_msg(hub, app_key, sub_u, "", st_down[..]); }
        if nl < 0 { break; }
        pos = end + 1;
    }
}

fn disconnect_slot(hub: KChatWsHub&, db: const kboot_orm::Db&, idx: i64) {
    if idx < 0 || idx >= hub.conns.len { return; }
    let was_conn = hub.conns[idx].connected;
    var ak: u8[>..] = [];
    var uid: u8[>..] = [];
    if was_conn {
        ak.append(hub.conns[idx].app_key[..]);
        uid.append(hub.conns[idx].user_id[..]);
    }
    close_slot(hub, idx);
    if was_conn && ak.len > 0 && uid.len > 0 && !is_user_online(hub, ak[..], uid[..]) {
        notify_status_subscribers(hub, db, ak[..], uid[..], false);
    }
}

fn handle_connect(hub: KChatWsHub&, db: const kboot_orm::Db&, idx: i64, body_bytes: const u8[:]) {
    var req = protocol::ConnectBody { .. };
    let now = kboot_ddd::now_ms();
    var ack_pb: u8[>..] = [];
    if !protocol::decode_connect_body(body_bytes, req) {
        protocol::encode_connect_ack(11017, "", hub.conns[idx].session_id[..], now, "pb decode fail", ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_CONNECT_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        close_slot(hub, idx);
        return;
    }
    if req.appkey.len == 0 {
        protocol::encode_connect_ack(11001, "", hub.conns[idx].session_id[..], now, "appkey required", ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_CONNECT_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        close_slot(hub, idx);
        return;
    }
    if req.token.len == 0 {
        protocol::encode_connect_ack(11002, "", hub.conns[idx].session_id[..], now, "token required", ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_CONNECT_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        close_slot(hub, idx);
        return;
    }
    var app = types::AppInfo { .. };
    if !chat_repo::find_app_by_key(db, req.appkey[..], app) {
        protocol::encode_connect_ack(11003, "", hub.conns[idx].session_id[..], now, "app not existed", ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_CONNECT_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        close_slot(hub, idx);
        return;
    }
    var tok = token::KChatToken { .. };
    let exp = chat_repo::authenticate_session(db, req.token[..], req.appkey[..], app.app_secure_key[..], now, tok);
    if exp <= now || tok.user_id.len > 127 || tok.device_id.len > 63 || req.appkey.len > 63 {
        protocol::encode_connect_ack(11005, "", hub.conns[idx].session_id[..], now, "token auth fail", ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_CONNECT_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        close_slot(hub, idx);
        return;
    }
    if chat_repo::is_user_banned(db, req.appkey[..], tok.user_id[..]) {
        protocol::encode_connect_ack(11010, tok.user_id[..], hub.conns[idx].session_id[..], now, "user banned", ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_CONNECT_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        close_slot(hub, idx);
        return;
    }

    hub.conns[idx].connected = true;
    hub.conns[idx].app_key = kboot_ddd::clip(req.appkey[..], 63);
    hub.conns[idx].user_id = kboot_ddd::clip(tok.user_id[..], 127);
    hub.conns[idx].auth_sid = kboot_ddd::clip(tok.device_id[..], 63);
    hub.conns[idx].auth_expiry = exp;
    hub.conns[idx].device_id = kboot_ddd::clip(req.device_id[..], 127);
    hub.conns[idx].platform = kboot_ddd::clip(req.platform[..], 31);

    ext_repo::record_stat(db, req.appkey[..], "connect", 0, 1);
    ext_repo::record_stat(db, req.appkey[..], "useractivity", 0, 1);
    ext_repo::record_connect_log(db, req.appkey[..], tok.user_id[..], hub.conns[idx].session_id[..],
        "userconnect", "connect", "connect", "", 0, "127.0.0.1", req.platform[..]);

    protocol::encode_connect_ack(0, tok.user_id[..], hub.conns[idx].session_id[..], now, "", ack_pb);
    let _ = send_im_msg(hub.conns[idx], protocol::CMD_CONNECT_ACK, protocol::QOS_NO_ACK, ack_pb[..]);

    // Notify online status subscribers
    notify_status_subscribers(hub, db, req.appkey[..], tok.user_id[..], true);
}

fn handle_publish(hub: KChatWsHub&, db: const kboot_orm::Db&, idx: i64, body_bytes: const u8[:]) {
    var pub_req = protocol::PublishBody { .. };
    let now = kboot_ddd::now_ms();
    var ack_pb: u8[>..] = [];
    if !protocol::decode_publish_body(body_bytes, pub_req) || pub_req.topic.len == 0 || pub_req.target_id.len == 0 {
        protocol::encode_publish_ack(pub_req.index, 11015, "", now, 0, 0, "", ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }
    var ch_type: i32 = 0;
    if pub_req.topic[..] == "p_msg" { ch_type = 1; }
    else if pub_req.topic[..] == "g_msg" { ch_type = 2; }
    else {
        protocol::encode_publish_ack(pub_req.index, 11013, "", now, 0, 0, "", ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }

    var up = protocol::UpMsg { .. };
    var valid_json = false;
    let up_ok = protocol::decode_up_msg(pub_req.data[..], up);
    if up_ok && up.msg_content.len > 0 && up.msg_content.len <= 4096 {
        var cnodes: json::Node[>..] = [];
        var cdec: u8[>..] = [];
        let _, cerr = json::parse(up.msg_content[..], cnodes, cdec);
        valid_json = cerr.len == 0;
    }
    if !up_ok || !valid_json ||
       (up.msg_type[..] != types::MSG_TEXT && up.msg_type[..] != types::MSG_IMG && up.msg_type[..] != types::MSG_FILE) {
        protocol::encode_publish_ack(pub_req.index, 12004, "", now, 0, 0, up.client_uid[..], ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }

    var app_key: u8[>..] = []; app_key.append(hub.conns[idx].app_key[..]);
    var sender_id: u8[>..] = []; sender_id.append(hub.conns[idx].user_id[..]);
    var sess_id: u8[>..] = []; sess_id.append(hub.conns[idx].session_id[..]);

    if chat_repo::is_user_banned(db, app_key[..], sender_id[..]) {
        protocol::encode_publish_ack(pub_req.index, 11010, "", now, 0, 0, up.client_uid[..], ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        disconnect_slot(hub, db, idx);
        return;
    }
    if chat_repo::check_sensitive_word(db, app_key[..], up.msg_content[..]) {
        protocol::encode_publish_ack(pub_req.index, 12007, "", now, 0, 0, up.client_uid[..], ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }
    if ext_repo::is_globally_muted(db, app_key[..], ch_type, sender_id[..]) {
        protocol::encode_publish_ack(pub_req.index, 12010, "", now, 0, 0, up.client_uid[..], ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }
    if ch_type == 2 && !chat_repo::is_member(db, app_key[..], pub_req.target_id[..], sender_id[..]) {
        protocol::encode_publish_ack(pub_req.index, 13001, "", now, 0, 0, up.client_uid[..], ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }
    if ch_type == 2 && ext_repo::is_group_send_muted(db, app_key[..], pub_req.target_id[..], sender_id[..]) {
        protocol::encode_publish_ack(pub_req.index, 13003, "", now, 0, 0, up.client_uid[..], ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }
    if ext_repo::check_interceptors(db, app_key[..], ch_type, up.msg_type[..], sender_id[..], pub_req.target_id[..], up.msg_content[..]) {
        protocol::encode_publish_ack(pub_req.index, 12007, "", now, 0, 0, up.client_uid[..], ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }
    if ch_type == 1 && chat_repo::is_user_blocked(db, app_key[..], pub_req.target_id[..], sender_id[..]) {
        protocol::encode_publish_ack(pub_req.index, 12005, "", now, 0, 0, up.client_uid[..], ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }
    if ch_type == 1 {
        var peer_rec = types::UserRecord { .. };
        if !chat_repo::find_user(db, app_key[..], pub_req.target_id[..], peer_rec) {
            protocol::encode_publish_ack(pub_req.index, 12002, "", now, 0, 0, up.client_uid[..], ack_pb);
            let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
            return;
        }
    }

    var recips: u8[>..] = [];
    var sres = types::SentMsgResult { .. };
    if !chat_repo::send_message(db, app_key[..], sender_id[..], pub_req.target_id[..], ch_type,
                            up.msg_type[..], up.msg_content[..], up.flags, up.client_uid[..],
                            "", up.sub_channel[..], recips, sres) {
        protocol::encode_publish_ack(pub_req.index, 12001, "", now, 0, 0, up.client_uid[..], ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }
    hub.total_msgs += 1;
    ext_repo::record_stat(db, app_key[..], "msg", ch_type, 1);
    ext_repo::record_connect_log(db, app_key[..], sender_id[..], sess_id[..],
        "connect", "user_pub", pub_req.topic[..], pub_req.target_id[..], 0, "", "");
    var wh_pay: u8[>..] = [];
    wh_pay.push('{');
    json_codec::jb_str(wh_pay, "msg_id", sres.msg_id[..], false);
    json_codec::jb_str(wh_pay, "sender_id", sender_id[..], true);
    json_codec::jb_str(wh_pay, "target_id", pub_req.target_id[..], true);
    json_codec::jb_i64(wh_pay, "channel_type", ch_type, true);
    json_codec::jb_str(wh_pay, "msg_type", up.msg_type[..], true);
    wh_pay.push('}');
    ext_repo::deliver_event_webhook(db, app_key[..], "msg_send", wh_pay[..]);

    // 1. Ack sender
    protocol::encode_publish_ack(pub_req.index, 0, sres.msg_id[..], sres.msg_time, sres.msg_seq,
                           sres.member_count, up.client_uid[..], ack_pb);
    let _ = send_im_msg(hub.conns[idx], protocol::CMD_PUBLISH_ACK, protocol::QOS_NO_ACK, ack_pb[..]);

    // 2. Push DownMsg to sender's other devices (sendbox sync)
    var sender_down: u8[>..] = [];
    chat_repo::encode_msg_row_down_pb(db, app_key[..], sender_id[..], sender_id[..], pub_req.target_id[..],
        ch_type, up.msg_type[..], sres.msg_id[..], sres.msg_seq, up.msg_content[..],
        sres.msg_time, up.flags, up.client_uid[..], false, sres.member_count, 0, sender_down);
    let _ = push_down_msg(hub, app_key[..], sender_id[..], sess_id[..], sender_down[..]);

    // 3. Push DownMsg to all online recipient(s)
    var pos: i64 = 0;
    var r_down: u8[>..] = [];
    while pos < recips.len {
        let nl = find(recips[pos..], "\n");
        let end = if nl < 0 { recips.len } else { pos + nl };
        let ruid = recips[pos..end];
        if ruid.len > 0 && ruid != sender_id[..] {
            chat_repo::encode_msg_row_down_pb(db, app_key[..], ruid, sender_id[..], pub_req.target_id[..],
                ch_type, up.msg_type[..], sres.msg_id[..], sres.msg_seq, up.msg_content[..],
                sres.msg_time, up.flags, up.client_uid[..], false, sres.member_count, 0, r_down);
            let _ = push_down_msg(hub, app_key[..], ruid, "", r_down[..]);
        }
        if nl < 0 { break; }
        pos = end + 1;
    }
}

// ---- Query Handlers (KChat RPC over WebSocket) ----

fn encode_conversation_pb(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                          target_id: const u8[:], ch_type: i32, sort_time: i64, unread_cnt: i64,
                          latest_msg_id: const u8[:], read_idx: i64, unread_idx: i64,
                          is_top: i32, top_time: i64, undisturb: i32, is_del: i32,
                          unread_tag: i32, sub_channel: const u8[:], out: u8[>..]&, mention_type: i32 = 0) {
    out.clear();
    protocol::put_bytes(out, 1, user_id);
    protocol::put_bytes(out, 2, target_id);
    protocol::put_i32(out, 3, ch_type);
    protocol::put_i64(out, 4, sort_time);
    protocol::put_i64(out, 5, unread_cnt);
    var msg_pb: u8[>..] = [];
    if chat_repo::load_latest_msg_down_pb(db, app_key, user_id, latest_msg_id, msg_pb) {
        protocol::put_bytes(out, 6, msg_pb[..]);
    }
    protocol::put_i64(out, 7, read_idx);
    protocol::put_i32(out, 9, is_top);
    protocol::put_i64(out, 10, top_time);
    protocol::put_i32(out, 11, undisturb);
    if ch_type == 2 {
        var gpb: u8[>..] = [];
        chat_repo::encode_group_pb_by_id(db, app_key, target_id, gpb);
        protocol::put_bytes(out, 13, gpb[..]);
    } else {
        var upb: u8[>..] = [];
        chat_repo::encode_user_pb_by_id(db, app_key, target_id, upb);
        protocol::put_bytes(out, 12, upb[..]);
    }
    protocol::put_i64(out, 14, sort_time);
    protocol::put_i32(out, 15, is_del);
    protocol::put_i64(out, 16, unread_idx);
    protocol::put_i32(out, 17, unread_tag);
    protocol::put_bytes(out, 21, sub_channel);
    if mention_type > 0 { protocol::put_i32(out, 22, mention_type); }
}

fn qry_conversations_pb(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                        start_time: i64, count: i32, only_top: bool, is_sync: bool, out: u8[>..]&) {
    out.clear();
    let lim: i64 = if count > 0 && count <= 200 { count } else { 50 };
    let sql = if only_top {
        "SELECT target_id, channel_type, sort_time, unread_count, latest_msg_id, latest_read_index, latest_unread_index, is_top, top_updated_time, undisturb_type, is_delete, unread_tag, sub_channel, mention_type FROM conversations WHERE app_key = ? AND user_id = ? AND is_delete = 0 AND is_top = 1 ORDER BY top_updated_time DESC LIMIT ?"
    } else if is_sync {
        "SELECT target_id, channel_type, sort_time, unread_count, latest_msg_id, latest_read_index, latest_unread_index, is_top, top_updated_time, undisturb_type, is_delete, unread_tag, sub_channel, mention_type FROM conversations WHERE app_key = ? AND user_id = ? AND updated_time > ? ORDER BY updated_time ASC LIMIT ?"
    } else if start_time > 0 {
        "SELECT target_id, channel_type, sort_time, unread_count, latest_msg_id, latest_read_index, latest_unread_index, is_top, top_updated_time, undisturb_type, is_delete, unread_tag, sub_channel, mention_type FROM conversations WHERE app_key = ? AND user_id = ? AND is_delete = 0 AND sort_time < ? ORDER BY is_top DESC, sort_time DESC LIMIT ?"
    } else {
        "SELECT target_id, channel_type, sort_time, unread_count, latest_msg_id, latest_read_index, latest_unread_index, is_top, top_updated_time, undisturb_type, is_delete, unread_tag, sub_channel, mention_type FROM conversations WHERE app_key = ? AND user_id = ? AND is_delete = 0 ORDER BY is_top DESC, sort_time DESC LIMIT ?"
    };
    let st, err = kboot_orm::db_prepare(db, sql);
    if !err.is_ok() {
        protocol::put_bool(out, 2, true);
        return;
    }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    if only_top || (!is_sync && start_time <= 0) {
        let _ = kboot_orm::sqlite_bind_int(st, 3, lim);
    } else {
        let _ = kboot_orm::sqlite_bind_int(st, 3, start_time);
        let _ = kboot_orm::sqlite_bind_int(st, 4, lim);
    }
    var n: i64 = 0;
    var tid: u8[>..] = [];
    var lmid: u8[>..] = [];
    var subc: u8[>..] = [];
    var cpb: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        chat_repo::col_str(st, 0, tid);
        let ctype = kboot_orm::sqlite_col_int(st, 1) as! i32;
        let stime = kboot_orm::sqlite_col_int(st, 2);
        let ucnt = kboot_orm::sqlite_col_int(st, 3);
        chat_repo::col_str(st, 4, lmid);
        let ridx = kboot_orm::sqlite_col_int(st, 5);
        let uidx = kboot_orm::sqlite_col_int(st, 6);
        let is_top = kboot_orm::sqlite_col_int(st, 7) as! i32;
        let top_t = kboot_orm::sqlite_col_int(st, 8);
        let undist = kboot_orm::sqlite_col_int(st, 9) as! i32;
        let is_del = kboot_orm::sqlite_col_int(st, 10) as! i32;
        let utag = kboot_orm::sqlite_col_int(st, 11) as! i32;
        chat_repo::col_str(st, 12, subc);
        let mtype = kboot_orm::sqlite_col_int(st, 13) as! i32;
        encode_conversation_pb(db, app_key, user_id, tid[..], ctype, stime, ucnt, lmid[..],
            ridx, uidx, is_top, top_t, undist, is_del, utag, subc[..], cpb, mtype);
        protocol::put_bytes(out, 1, cpb[..]);
        n += 1;
    }
    protocol::put_bool(out, 2, n < lim);
}

fn qry_hismsgs_pb(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                  target_id: const u8[:], ch_type: i32, start_time: i64, count: i32, order: i32, before_seq: i64, out: u8[>..]&,
                  search: bool = false, term: const u8[:] = "", category: i64 = 0, across: bool = false) -> bool {
    out.clear();
    let lim: i64 = if count > 0 && count <= 100 { count } else { 20 };
    var conver_id: u8[>..] = [];
    types::make_conver_id(user_id, target_id, ch_type, conver_id);

    let has_cursor = before_seq > 0 || order == 1 || start_time > 0;
    let order_sql = if before_seq > 0 { " AND msg_seq < ? ORDER BY msg_seq DESC LIMIT ?" }
        else if order == 1 { " AND msg_time > ? ORDER BY msg_time ASC, msg_seq ASC LIMIT ?" }
        else if start_time > 0 { " AND msg_time < ? ORDER BY msg_time DESC, msg_seq DESC LIMIT ?" }
        else { " ORDER BY msg_seq DESC LIMIT ?" };
    // Search only the displayed payload and the viewer's own contact alias.
    // Literal substring matching via db_dialect keeps wildcard characters literal.
    var filter: u8[>..] = [];
    if search {
        if category < 0 || category > 3 || term.len > 128 || (!across && ch_type != 1 && ch_type != 2) { return false; }
        if across && (trim(term).len == 0 || category != 0) { return false; }
        filter.append(" AND msg_type IN ('kchat:text','kchat:img','kchat:file') ");
        if category == 1 { filter.append(" AND msg_type='kchat:img' "); }
        if category == 2 { filter.append(" AND msg_type='kchat:file' "); }
        let body = db_dialect::msg_searchable_body_sql(db);
        if category == 3 {
            filter.append(" AND msg_type='kchat:text' AND (");
            db_dialect::contains_lower_sql(db, body, "'https://'", filter);
            filter.append(" OR ");
            db_dialect::contains_lower_sql(db, body, "'http://'", filter);
            filter.append(") ");
        }
        if across {
            filter.append(" AND ");
            db_dialect::contains_lower_sql(db, body, "lower(?)", filter);
            filter.push(' ');
        } else if term.len > 0 {
            filter.append(" AND (");
            db_dialect::contains_lower_sql(db, body, "lower(?)", filter);
            filter.append(" OR sender_id IN (SELECT u.user_id FROM users u WHERE u.app_key=? AND ");
            db_dialect::contains_ci_sql(db, "u.nickname", "?", filter);
            filter.append(") OR (m.channel_type=1 AND sender_id IN (SELECT f.friend_id FROM friends f WHERE f.app_key=? AND f.user_id=? AND ");
            db_dialect::contains_ci_sql(db, "f.display_name", "?", filter);
            filter.append("))) ");
        }
    }
    // Both paths enforce the same viewer-local deletion rules. For a sidebar
    // lookup walk only the viewer's current threads, using the sequence index
    // to stop after the newest visible match in each one.
    let visible = str(" AND m.is_delete=0 AND m.msg_seq > COALESCE((SELECT through_seq FROM history_clears h ",
        "WHERE h.app_key=m.app_key AND h.user_id=? AND h.conver_id=m.conver_id AND h.channel_type=m.channel_type),0) ",
        "AND NOT EXISTS (SELECT 1 FROM hidden_messages h WHERE h.app_key=m.app_key AND h.user_id=? AND h.msg_id=m.msg_id) ",filter[..]);
    var scope: u8[>..] = [];
    if across {
        scope.append(str("m.id IN (SELECT (SELECT m.id FROM messages m WHERE m.app_key=c.app_key AND m.channel_type=c.channel_type ",
            "AND m.conver_id=CASE WHEN c.channel_type=2 THEN c.target_id ELSE (CASE WHEN c.user_id<=c.target_id THEN c.user_id||':'||c.target_id ELSE c.target_id||':'||c.user_id END) END ",
            "AND m.sub_channel=c.sub_channel AND m.is_recall=0 ",
            "AND ((c.channel_type=1 AND ((m.sender_id=? AND m.target_id=c.target_id) OR (m.target_id=? AND m.sender_id=c.target_id))) ",
            "OR (c.channel_type=2 AND m.target_id=c.target_id)) ",visible[..]," ORDER BY m.msg_seq DESC LIMIT 1) ",
            "FROM conversations c WHERE c.app_key=? AND c.user_id=? AND c.is_delete=0 AND c.sub_channel='' ",
            "AND (c.channel_type=1 OR (c.channel_type=2 AND EXISTS (SELECT 1 FROM group_members g WHERE g.app_key=c.app_key ",
            "AND g.group_id=c.target_id AND g.member_id=? AND g.role>=0)))) ORDER BY m.msg_time DESC,m.id DESC LIMIT ?"));
    } else {
        scope.append(str("m.conver_id=? AND m.channel_type=? ",visible[..],order_sql));
    }
    let sql = str("SELECT sender_id, target_id, channel_type, msg_type, msg_id, msg_seq, msg_content, msg_time, flags, client_uid, CASE WHEN channel_type=2 AND sender_id!=? THEN (CASE WHEN EXISTS (SELECT 1 FROM user_msg_reads r WHERE r.app_key=m.app_key AND r.msg_id=m.msg_id AND r.user_id=?) THEN 1 ELSE 0 END) ELSE is_read END, member_count, read_count FROM messages m WHERE app_key=? AND ",scope[..]);
    let st, err = kboot_orm::db_prepare(db, sql[..]);
    if !err.is_ok() {
        return false;
    }
    defer kboot_orm::sqlite_finalize(st);
    var bi: i32 = 1;
    let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
    let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
    let _ = kboot_orm::sqlite_bind_text(st, bi, app_key); bi += 1;
    if across {
        let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
        let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
        let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
        let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
        if search {
            let _ = kboot_orm::sqlite_bind_text(st, bi, term); bi += 1;
        }
        let _ = kboot_orm::sqlite_bind_text(st, bi, app_key); bi += 1;
        let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
        let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
        let _ = kboot_orm::sqlite_bind_int(st, bi, lim);
    } else {
        let _ = kboot_orm::sqlite_bind_text(st, bi, conver_id[..]); bi += 1;
        let _ = kboot_orm::sqlite_bind_int(st, bi, ch_type); bi += 1;
        let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
        let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
        if search && term.len > 0 {
            let _ = kboot_orm::sqlite_bind_text(st, bi, term); bi += 1;
            let _ = kboot_orm::sqlite_bind_text(st, bi, app_key); bi += 1;
            let _ = kboot_orm::sqlite_bind_text(st, bi, term); bi += 1;
            let _ = kboot_orm::sqlite_bind_text(st, bi, app_key); bi += 1;
            let _ = kboot_orm::sqlite_bind_text(st, bi, user_id); bi += 1;
            let _ = kboot_orm::sqlite_bind_text(st, bi, term); bi += 1;
        }
        if has_cursor {
            let _ = kboot_orm::sqlite_bind_int(st, bi, if before_seq > 0 { before_seq } else { start_time }); bi += 1;
        }
        let _ = kboot_orm::sqlite_bind_int(st, bi, lim);
    }
    var n: i64 = 0;
    var max_t: i64 = start_time;
    var sid: u8[>..] = []; var tid: u8[>..] = []; var mtype: u8[>..] = [];
    var mid: u8[>..] = []; var mcontent: u8[>..] = []; var cuid: u8[>..] = [];
    var dpb: u8[>..] = [];
    while true {
        let step = kboot_orm::sqlite_step(st);
        if step == kboot_orm::SQLITE_DONE { break; }
        if step != kboot_orm::SQLITE_ROW { out.clear(); return false; }
        chat_repo::col_str(st, 0, sid);
        chat_repo::col_str(st, 1, tid);
        let ct = kboot_orm::sqlite_col_int(st, 2) as! i32;
        chat_repo::col_str(st, 3, mtype);
        chat_repo::col_str(st, 4, mid);
        let mseq = kboot_orm::sqlite_col_int(st, 5);
        chat_repo::col_str(st, 6, mcontent);
        let mtime = kboot_orm::sqlite_col_int(st, 7);
        let flags = kboot_orm::sqlite_col_int(st, 8) as! i32;
        chat_repo::col_str(st, 9, cuid);
        let is_read = kboot_orm::sqlite_col_int(st, 10) != 0;
        let mcnt = kboot_orm::sqlite_col_int(st, 11) as! i32;
        let rcnt = kboot_orm::sqlite_col_int(st, 12) as! i32;
        if mtime > max_t { max_t = mtime; }
        chat_repo::encode_msg_row_down_pb(db, app_key, user_id, sid[..], tid[..], ct, mtype[..], mid[..],
            mseq, mcontent[..], mtime, flags, cuid[..], is_read, mcnt, rcnt, dpb);
        protocol::put_bytes(out, 1, dpb[..]);
        n += 1;
    }
    protocol::put_i64(out, 2, max_t);
    protocol::put_bool(out, 3, n < lim);
    return true;
}

fn sync_msgs_pb(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                sync_time: i64, out: u8[>..]&) -> bool {
    out.clear();
    let st, err = kboot_orm::db_prepare(db,
        "SELECT m.sender_id, m.target_id, m.channel_type, m.msg_type, m.msg_id, m.msg_seq, m.msg_content, m.msg_time, m.flags, m.client_uid, CASE WHEN m.channel_type=2 AND m.sender_id!=? THEN (CASE WHEN EXISTS (SELECT 1 FROM user_msg_reads r WHERE r.app_key=m.app_key AND r.msg_id=m.msg_id AND r.user_id=?) THEN 1 ELSE 0 END) ELSE m.is_read END, m.member_count, m.read_count, m.updated_time FROM messages m WHERE m.app_key = ? AND m.is_delete = 0 AND (m.msg_time > ? OR m.updated_time > ?) AND NOT EXISTS (SELECT 1 FROM hidden_messages h WHERE h.app_key=m.app_key AND h.user_id=? AND h.msg_id=m.msg_id) AND NOT EXISTS (SELECT 1 FROM history_clears c WHERE c.app_key=m.app_key AND c.user_id=? AND c.conver_id=m.conver_id AND c.channel_type=m.channel_type AND c.through_seq>=m.msg_seq) AND ((m.channel_type != 2 AND (m.sender_id = ? OR m.target_id = ?)) OR (m.channel_type = 2 AND EXISTS (SELECT 1 FROM group_members gm WHERE gm.app_key = m.app_key AND gm.group_id = m.target_id AND gm.member_id = ?))) ORDER BY CASE WHEN m.updated_time > m.msg_time THEN m.updated_time ELSE m.msg_time END ASC LIMIT 100");
    if !err.is_ok() {
        return false;
    }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_int(st, 4, sync_time);
    let _ = kboot_orm::sqlite_bind_int(st, 5, sync_time);
    let _ = kboot_orm::sqlite_bind_text(st, 6, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 7, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 8, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 9, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 10, user_id);

    var n: i64 = 0;
    var max_t = sync_time;
    var sid: u8[>..] = []; var tid: u8[>..] = []; var mtype: u8[>..] = [];
    var mid: u8[>..] = []; var mcontent: u8[>..] = []; var cuid: u8[>..] = [];
    var dpb: u8[>..] = [];
    while true {
        let step = kboot_orm::sqlite_step(st);
        if step == kboot_orm::SQLITE_DONE { break; }
        if step != kboot_orm::SQLITE_ROW { out.clear(); return false; }
        chat_repo::col_str(st, 0, sid);
        chat_repo::col_str(st, 1, tid);
        let ct = kboot_orm::sqlite_col_int(st, 2) as! i32;
        chat_repo::col_str(st, 3, mtype);
        chat_repo::col_str(st, 4, mid);
        let mseq = kboot_orm::sqlite_col_int(st, 5);
        chat_repo::col_str(st, 6, mcontent);
        let mtime = kboot_orm::sqlite_col_int(st, 7);
        let flags = kboot_orm::sqlite_col_int(st, 8) as! i32;
        chat_repo::col_str(st, 9, cuid);
        let is_read = kboot_orm::sqlite_col_int(st, 10) != 0;
        let mcnt = kboot_orm::sqlite_col_int(st, 11) as! i32;
        let rcnt = kboot_orm::sqlite_col_int(st, 12) as! i32;
        let utime = kboot_orm::sqlite_col_int(st, 13);
        let eff_t = if utime > mtime { utime } else { mtime };
        if eff_t > max_t { max_t = eff_t; }
        chat_repo::encode_msg_row_down_pb(db, app_key, user_id, sid[..], tid[..], ct, mtype[..], mid[..],
            mseq, mcontent[..], mtime, flags, cuid[..], is_read, mcnt, rcnt, dpb);
        protocol::put_bytes(out, 1, dpb[..]);
        n += 1;
    }
    protocol::put_i64(out, 2, max_t);
    protocol::put_bool(out, 3, n < 100);
    return true;
}

// Deliver changes to the original participants, respecting each viewer's visibility.
fn push_update(hub: KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:], mid: const u8[:]) {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT sender_id FROM messages WHERE app_key=? AND msg_id=? UNION SELECT target_id FROM messages WHERE app_key=? AND msg_id=? AND channel_type!=2 UNION SELECT g.member_id FROM messages m JOIN group_members g ON g.app_key=m.app_key AND g.group_id=m.target_id WHERE m.app_key=? AND m.msg_id=? AND m.channel_type=2");
    if !err.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, mid);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 4, mid);
    let _ = kboot_orm::sqlite_bind_text(st, 5, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 6, mid);
    var uid: u8[>..] = [];
    var down: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        chat_repo::col_str(st, 0, uid);
        if is_user_online(hub, app_key, uid[..]) && chat_repo::load_latest_msg_down_pb(db, app_key, uid[..], mid, down) {
            let _ = push_down_msg(hub, app_key, uid[..], "", down[..], "msg_update");
        }
    }
}

fn push_group_changed(hub: KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:],
                      group_id: const u8[:], kind: const u8[:], extra_uids_nl: const u8[:] = "") {
    if app_key.len == 0 || group_id.len == 0 { return; }
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    json_codec::jb_str(payload, "kind", kind, true);
    payload.push('}');
    var sent_nl: u8[>..] = [];
    var cur_nl: u8[>..] = [];
    chat_repo::list_group_member_ids(db, app_key, group_id, cur_nl);
    for list_idx in 2 {
        let src = if list_idx == 0 { cur_nl[..] } else { extra_uids_nl };
        var pos: i64 = 0;
        while pos < src.len {
            let nl = find(src[pos..], "\n");
            let end = if nl < 0 { src.len } else { pos + nl };
            let uid = src[pos..end];
            if uid.len > 0 {
                var needle: u8[>..] = [];
                needle.push('\n'); needle.append(uid); needle.push('\n');
                if find(sent_nl[..], needle[..]) < 0 {
                    if sent_nl.len == 0 { sent_nl.push('\n'); }
                    sent_nl.append(uid); sent_nl.push('\n');
                    if is_user_online(hub, app_key, uid) {
                        let _ = push_down_msg(hub, app_key, uid, "", payload[..], "group_changed");
                    }
                }
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
    }
}

fn emit_group_sys(hub: KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:],
                  gid: const u8[:], actor_id: const u8[:], action: const u8[:],
                  target_id: const u8[:], detail: const u8[:]) {
    if app_key.len == 0 || gid.len == 0 || action.len == 0 { return; }
    var actor_name: u8[>..] = [];
    var u = types::UserRecord { .. };
    if actor_id.len > 0 && chat_repo::find_user(db, app_key, actor_id, u) && u.nickname.len > 0 {
        actor_name.append(u.nickname[..]);
    } else {
        actor_name.append(actor_id);
    }
    var target_name: u8[>..] = [];
    if target_id.len > 0 {
        var tu = types::UserRecord { .. };
        if chat_repo::find_user(db, app_key, target_id, tu) && tu.nickname.len > 0 {
            target_name.append(tu.nickname[..]);
        } else {
            target_name.append(target_id);
        }
    }
    var content: u8[>..] = [];
    content.push('{');
    json_codec::jb_str(content, "action", action, false);
    json_codec::jb_str(content, "actor_id", actor_id, true);
    json_codec::jb_str(content, "actor_name", actor_name[..], true);
    json_codec::jb_str(content, "target_id", target_id, true);
    json_codec::jb_str(content, "target_name", target_name[..], true);
    json_codec::jb_str(content, "detail", detail, true);
    content.push('}');
    var recips: u8[>..] = [];
    var sres = types::SentMsgResult { .. };
    if !chat_repo::send_message(db, app_key, actor_id, gid, 2, types::MSG_SYS, content[..], 0, "", "", "", recips, sres, false) {
        return;
    }
    var down: u8[>..] = [];
    if is_user_online(hub, app_key, actor_id) {
        chat_repo::encode_msg_row_down_pb(db, app_key, actor_id, actor_id, gid, 2, types::MSG_SYS,
            sres.msg_id[..], sres.msg_seq, content[..], sres.msg_time, 0, "", false, sres.member_count, 0, down);
        let _ = push_down_msg(hub, app_key, actor_id, "", down[..]);
    }
    var pos: i64 = 0;
    while pos < recips.len {
        let nl = find(recips[pos..], "\n");
        let end = if nl < 0 { recips.len } else { pos + nl };
        let ruid = recips[pos..end];
        if ruid.len > 0 && is_user_online(hub, app_key, ruid) {
            chat_repo::encode_msg_row_down_pb(db, app_key, ruid, actor_id, gid, 2, types::MSG_SYS,
                sres.msg_id[..], sres.msg_seq, content[..], sres.msg_time, 0, "", false, sres.member_count, 0, down);
            let _ = push_down_msg(hub, app_key, ruid, "", down[..]);
        }
        if nl < 0 { break; }
        pos = end + 1;
    }
}

fn push_conv_sync(hub: KChatWsHub&, app_key: const u8[:], user_id: const u8[:], exclude_session: const u8[:],
                  target_id: const u8[:], ch_type: i32, kind: const u8[:], flag: i64 = 0) {
    if app_key.len == 0 || user_id.len == 0 { return; }
    var p: u8[>..] = [];
    p.push('{');
    json_codec::jb_str(p, "target_id", target_id, false);
    json_codec::jb_i64(p, "channel_type", ch_type, true);
    json_codec::jb_str(p, "kind", kind, true);
    json_codec::jb_i64(p, "flag", flag, true);
    p.push('}');
    let _ = push_down_msg(hub, app_key, user_id, exclude_session, p[..], "conv_sync");
}

fn push_msg_meta(hub: KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:],
                 ch_type: i32, target_id: const u8[:], msg_id: const u8[:],
                 kind: const u8[:], key: const u8[:], val: const u8[:], actor_id: const u8[:]) {
    if app_key.len == 0 { return; }
    var actor_name: u8[>..] = [];
    var au = types::UserRecord { .. };
    if actor_id.len > 0 && chat_repo::find_user(db, app_key, actor_id, au) && au.nickname.len > 0 {
        actor_name.append(au.nickname[..]);
    } else {
        actor_name.append(actor_id);
    }
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_i64(payload, "channel_type", ch_type, false);
    json_codec::jb_str(payload, "target_id", target_id, true);
    json_codec::jb_str(payload, "msg_id", msg_id, true);
    json_codec::jb_str(payload, "kind", kind, true);
    json_codec::jb_str(payload, "key", key, true);
    json_codec::jb_str(payload, "value", val, true);
    json_codec::jb_str(payload, "actor_id", actor_id, true);
    json_codec::jb_str(payload, "actor_name", actor_name[..], true);
    payload.push('}');
    if ch_type == 2 {
        var mems: u8[>..] = [];
        chat_repo::list_group_member_ids(db, app_key, target_id, mems);
        var pos: i64 = 0;
        while pos < mems.len {
            let nl = find(mems[pos..], "\n");
            let end = if nl < 0 { mems.len } else { pos + nl };
            let uid = mems[pos..end];
            if uid.len > 0 && is_user_online(hub, app_key, uid) {
                let _ = push_down_msg(hub, app_key, uid, "", payload[..], "msg_meta");
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
        return;
    }
    if target_id.len > 0 && is_user_online(hub, app_key, target_id) {
        let _ = push_down_msg(hub, app_key, target_id, "", payload[..], "msg_meta");
    }
    if actor_id.len > 0 && actor_id != target_id && is_user_online(hub, app_key, actor_id) {
        let _ = push_down_msg(hub, app_key, actor_id, "", payload[..], "msg_meta");
    }
}

fn push_msg_meta_for_mid(hub: KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:],
                         msg_id: const u8[:], kind: const u8[:], key: const u8[:], val: const u8[:], actor_id: const u8[:]) {
    let st, err = kboot_orm::db_prepare(db, "SELECT sender_id, target_id, channel_type FROM messages WHERE app_key=? AND msg_id=? LIMIT 1");
    if !err.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return; }
    var sid: u8[>..] = []; chat_repo::col_str(st, 0, sid);
    var tid: u8[>..] = []; chat_repo::col_str(st, 1, tid);
    let ct = kboot_orm::sqlite_col_int(st, 2) as! i32;
    let peer = if ct == 2 { tid[..] } else if sid[..] == actor_id { tid[..] } else { sid[..] };
    push_msg_meta(hub, db, app_key, ct, peer, msg_id, kind, key, val, actor_id);
}

struct ReadReceipt {
    sender: u8[..128] = "",
    mid: u8[..128] = "",
    count: i32 = 0,
}

fn mark_read_batch(hub: KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:],
                   user_id: const u8[:], data: const u8[:]) -> bool {
    var sender: u8[>..] = [];
    var count: i32 = 0;
    var receipts: ReadReceipt[>..] = [];
    if !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    var pos: i64 = 0;
    while pos < data.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !protocol::read_tag(data[..], pos, fnm, wt) { return false; }
        if fnm == 3 && wt == protocol::WIRE_LEN {
            let msl, ok = protocol::read_len_slice(data[..], pos);
            if ok {
                var mp: i64 = 0;
                while mp < msl.len {
                    var f: i32 = 0; var w: i32 = 0;
                    if !protocol::read_tag(msl, mp, f, w) { return false; }
                    if f == 1 && w == protocol::WIRE_LEN {
                        let mid, mok = protocol::read_len_slice(msl, mp);
                        if mok && mid.len > 0 {
                            if !ext_repo::record_new_read(db, app_key, mid, user_id, sender, count) { return false; }
                            if sender.len > 0 {
                                if sender.len > 128 || mid.len > 128 { return false; }
                                var receipt = ReadReceipt { count: count, .. };
                                receipt.sender.append(sender[..]);
                                receipt.mid.append(mid);
                                receipts.push(receipt);
                            }
                        }
                    } else { if !protocol::skip_field(msl, mp, w) { return false; } }
                }
            }
        } else { if !protocol::skip_field(data[..], pos, wt) { return false; } }
    }
    if !kboot_orm::db_commit(db).is_ok() { return false; }
    committed = true;
    var batch: u8[>..] = [];
    var item: u8[>..] = [];
    for i in receipts.len {
        let r = receipts[i];
        item.clear();
        protocol::put_bytes(item, 5, r.mid[..]);
        protocol::put_bool(item, 15, true);
        protocol::put_i32(item, 22, r.count);
        protocol::put_bytes(batch, 1, item[..]);
        if i + 1 == receipts.len || receipts[i+1].sender[..] != r.sender[..] {
            let _ = push_down_msg(hub, app_key, r.sender[..], "", batch[..], "read_receipts");
            batch.clear();
        }
    }
    return true;
}

fn handle_query(hub: KChatWsHub&, db: const kboot_orm::Db&, idx: i64, body_bytes: const u8[:]) {
    var q = protocol::QueryBody { .. };
    let now = kboot_ddd::now_ms();
    var ack_pb: u8[>..] = [];
    if !protocol::decode_query_body(body_bytes, q) {
        protocol::encode_query_ack(q.index, 1, now, "", ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_QUERY_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    }
    var app_key: u8[>..] = []; app_key.append(hub.conns[idx].app_key[..]);
    var user_id: u8[>..] = []; user_id.append(hub.conns[idx].user_id[..]);
    var resp_data: u8[>..] = [];
    let topic = q.topic[..];
    var result_code: i32 = 0;

    if chat_repo::is_user_banned(db, app_key[..], user_id[..]) {
        protocol::encode_query_ack(q.index, 11010, now, "", ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_QUERY_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        disconnect_slot(hub, db, idx);
        return;
    }

    if topic == "qry_thumbnail" {
        if !chat_repo::load_latest_msg_down_pb(db,app_key[..],user_id[..],q.target_id[..],resp_data,true,true) { result_code = 1; }
    } else if topic == "qry_portrait" {
        var user = types::UserRecord { .. };
        if chat_repo::find_user(db, app_key[..], q.target_id[..], user) {
            if user.user_portrait[..] != q.data[..] || !chat_repo::portrait_data(app_key[..], q.target_id[..], q.data[..], resp_data) {
                result_code = 1;
            }
        } else {
            var grp = types::GroupRecord { .. };
            if !chat_repo::find_group(db, app_key[..], q.target_id[..], grp) || !chat_repo::is_member(db, app_key[..], q.target_id[..], user_id[..]) {
                result_code = 13001;
            } else if grp.group_portrait[..] != q.data[..] || !chat_repo::group_portrait_data(app_key[..], q.target_id[..], q.data[..], resp_data) {
                result_code = 1;
            }
        }
    } else if topic == "qry_convers" || topic == "sync_convers" || topic == "qry_top_convers" {
        var start_t: i64 = 0;
        var cnt: i32 = 50;
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_VARINT {
                let v, ok = protocol::read_varint(q.data[..], pos); if ok { start_t = v as! i64; }
            } else if fnm == 2 && wt == protocol::WIRE_VARINT {
                let v, ok = protocol::read_varint(q.data[..], pos); if ok { cnt = v as! i32; }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        qry_conversations_pb(db, app_key[..], user_id[..], start_t, cnt, topic == "qry_top_convers", topic == "sync_convers", resp_data);
    } else if topic == "qry_conver" {
        var tid: u8[>..] = []; var ctype: i32 = 1;
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN { let sl, ok = protocol::read_len_slice(q.data[..], pos); if ok { tid.append(sl); } }
            else if fnm == 2 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { ctype = v as! i32; } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        let st, err = kboot_orm::db_prepare(db,
            "SELECT sort_time, unread_count, latest_msg_id, latest_read_index, latest_unread_index, is_top, top_updated_time, undisturb_type, is_delete, unread_tag, sub_channel FROM conversations WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ? LIMIT 1");
        if err.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key[..]);
            let _ = kboot_orm::sqlite_bind_text(st, 2, user_id[..]);
            let _ = kboot_orm::sqlite_bind_text(st, 3, tid[..]);
            let _ = kboot_orm::sqlite_bind_int(st, 4, ctype);
            if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                var lmid: u8[>..] = []; chat_repo::col_str(st, 2, lmid);
                var subc: u8[>..] = []; chat_repo::col_str(st, 10, subc);
                encode_conversation_pb(db, app_key[..], user_id[..], tid[..], ctype,
                    kboot_orm::sqlite_col_int(st, 0), kboot_orm::sqlite_col_int(st, 1), lmid[..],
                    kboot_orm::sqlite_col_int(st, 3), kboot_orm::sqlite_col_int(st, 4),
                    kboot_orm::sqlite_col_int(st, 5) as! i32, kboot_orm::sqlite_col_int(st, 6),
                    kboot_orm::sqlite_col_int(st, 7) as! i32, kboot_orm::sqlite_col_int(st, 8) as! i32,
                    kboot_orm::sqlite_col_int(st, 9) as! i32, subc[..], resp_data);
            }
            kboot_orm::sqlite_finalize(st);
        }
    } else if topic == "qry_search_chats" {
        // The authenticated connection determines scope. No client-provided
        // account, group, SQL pattern or result limit is accepted.
        if q.data.len == 0 || q.data.len > 128 || trim(q.data[..]).len == 0 { result_code = 12001; }
        else if !qry_hismsgs_pb(db,app_key[..],user_id[..],"",0,0,50,0,0,resp_data,true,q.data[..],0,true) { result_code = 12001; }
    } else if topic == "qry_hismsgs" || topic == "qry_search_history" {
        var term: u8[>..] = [];
        var category: i64 = 0;
        var before_seq: i64 = 0;
        var tid: u8[>..] = []; var ctype: i32 = 1; var start_t: i64 = 0; var cnt: i32 = 20; var ord: i32 = 0;
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN { let sl, ok = protocol::read_len_slice(q.data[..], pos); if ok { tid.append(sl); } }
            else if fnm == 2 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { ctype = v as! i32; } }
            else if fnm == 3 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { start_t = v as! i64; } }
            else if fnm == 4 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { cnt = v as! i32; } }
            else if fnm == 5 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { ord = v as! i32; } }
            else if fnm == 6 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { before_seq = v as! i64; } }
            else if fnm == 7 && wt == protocol::WIRE_LEN { let sl,ok = protocol::read_len_slice(q.data[..],pos); if ok { term.append(sl); } }
            else if fnm == 8 && wt == protocol::WIRE_VARINT { let v,ok = protocol::read_varint(q.data[..],pos); if ok { category = v as! i64; } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        if tid.len == 0 || (ctype == 2 && !chat_repo::is_member(db, app_key[..], tid[..], user_id[..])) {
            result_code = 13001;
        } else {
            if !qry_hismsgs_pb(db, app_key[..], user_id[..], tid[..], ctype, start_t, cnt, ord, before_seq, resp_data,topic == "qry_search_history",term[..],category) { result_code = 12001; }
        }
    } else if topic == "sync_msgs" {
        var sync_t: i64 = 0;
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { sync_t = v as! i64; } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        if !sync_msgs_pb(db, app_key[..], user_id[..], sync_t, resp_data) { result_code = 12001; }
    } else if topic == "qry_total_unread_count" {
        let st, err = kboot_orm::db_prepare(db,
            "SELECT COALESCE(SUM(unread_count), 0) FROM conversations WHERE app_key = ? AND user_id = ? AND is_delete = 0 AND undisturb_type = 0");
        var total: i64 = 0;
        if err.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st, 1, app_key[..]);
            let _ = kboot_orm::sqlite_bind_text(st, 2, user_id[..]);
            if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW { total = kboot_orm::sqlite_col_int(st, 0); }
            kboot_orm::sqlite_finalize(st);
        }
        protocol::put_i64(resp_data, 1, total);
    } else if topic == "clear_total_unread" {
        let st, err = kboot_orm::db_prepare(db,
            "UPDATE conversations SET unread_count = 0, unread_tag = 0, latest_read_index = latest_unread_index, updated_time = ? WHERE app_key = ? AND user_id = ?");
        if err.is_ok() {
            let _ = kboot_orm::sqlite_bind_int(st, 1, now);
            let _ = kboot_orm::sqlite_bind_text(st, 2, app_key[..]);
            let _ = kboot_orm::sqlite_bind_text(st, 3, user_id[..]);
            let _ = kboot_orm::sqlite_step(st);
            kboot_orm::sqlite_finalize(st);
        }
    } else if topic == "clear_unread" || topic == "del_convers" || topic == "top_convers" || topic == "mark_unread" {
        // ConversationsReq / ClearUnreadReq: repeated Conversation conversations = 1
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN {
                let csl, ok = protocol::read_len_slice(q.data[..], pos);
                if ok {
                    var tid: u8[>..] = []; var ctype: i32 = 1; var is_top: i32 = 0; var utag: i32 = 0;
                    var cp: i64 = 0;
                    while cp < csl.len {
                        var cf: i32 = 0; var cw: i32 = 0;
                        if !protocol::read_tag(csl, cp, cf, cw) { break; }
                        if cf == 2 && cw == protocol::WIRE_LEN { let s, sok = protocol::read_len_slice(csl, cp); if sok { tid.append(s); } }
                        else if cf == 3 && cw == protocol::WIRE_VARINT { let v, vok = protocol::read_varint(csl, cp); if vok { ctype = v as! i32; } }
                        else if cf == 9 && cw == protocol::WIRE_VARINT { let v, vok = protocol::read_varint(csl, cp); if vok { is_top = v as! i32; } }
                        else if cf == 17 && cw == protocol::WIRE_VARINT { let v, vok = protocol::read_varint(csl, cp); if vok { utag = v as! i32; } }
                        else { if !protocol::skip_field(csl, cp, cw) { break; } }
                    }
                    if tid.len > 0 {
                        if topic == "clear_unread" {
                            let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET unread_count = 0, unread_tag = 0, mention_type = 0, latest_read_index = latest_unread_index, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
                            if e.is_ok() {
                                let _ = kboot_orm::sqlite_bind_int(st, 1, now); let _ = kboot_orm::sqlite_bind_text(st, 2, app_key[..]);
                                let _ = kboot_orm::sqlite_bind_text(st, 3, user_id[..]); let _ = kboot_orm::sqlite_bind_text(st, 4, tid[..]);
                                let _ = kboot_orm::sqlite_bind_int(st, 5, ctype); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                                push_conv_sync(hub, app_key[..], user_id[..], hub.conns[idx].session_id[..], tid[..], ctype, "clear_unread", 0);
                            }
                        } else if topic == "del_convers" {
                            let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET is_delete = 1, unread_count = 0, unread_tag = 0, mention_type = 0, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
                            if e.is_ok() {
                                let _ = kboot_orm::sqlite_bind_int(st, 1, now); let _ = kboot_orm::sqlite_bind_text(st, 2, app_key[..]);
                                let _ = kboot_orm::sqlite_bind_text(st, 3, user_id[..]); let _ = kboot_orm::sqlite_bind_text(st, 4, tid[..]);
                                let _ = kboot_orm::sqlite_bind_int(st, 5, ctype); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                                push_conv_sync(hub, app_key[..], user_id[..], hub.conns[idx].session_id[..], tid[..], ctype, "del_convers", 1);
                            }
                        } else if topic == "top_convers" {
                            let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET is_top = ?, top_updated_time = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
                            if e.is_ok() {
                                let _ = kboot_orm::sqlite_bind_int(st, 1, is_top); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                                let _ = kboot_orm::sqlite_bind_int(st, 3, now); let _ = kboot_orm::sqlite_bind_text(st, 4, app_key[..]);
                                let _ = kboot_orm::sqlite_bind_text(st, 5, user_id[..]); let _ = kboot_orm::sqlite_bind_text(st, 6, tid[..]);
                                let _ = kboot_orm::sqlite_bind_int(st, 7, ctype); let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                                push_conv_sync(hub, app_key[..], user_id[..], hub.conns[idx].session_id[..], tid[..], ctype, "top_convers", is_top);
                            }
                            protocol::put_i64(resp_data, 1, now);
                        } else if topic == "mark_unread" {
                            let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET unread_tag = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
                            if e.is_ok() {
                                let _ = kboot_orm::sqlite_bind_int(st, 1, utag); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                                let _ = kboot_orm::sqlite_bind_text(st, 3, app_key[..]); let _ = kboot_orm::sqlite_bind_text(st, 4, user_id[..]);
                                let _ = kboot_orm::sqlite_bind_text(st, 5, tid[..]); let _ = kboot_orm::sqlite_bind_int(st, 6, ctype);
                                let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                                push_conv_sync(hub, app_key[..], user_id[..], hub.conns[idx].session_id[..], tid[..], ctype, "mark_unread", utag);
                            }
                        }
                    }
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
    } else if topic == "undisturb_convers" {
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 2 && wt == protocol::WIRE_LEN {
                let isl, ok = protocol::read_len_slice(q.data[..], pos);
                if ok {
                    var tid: u8[>..] = []; var ctype: i32 = 1; var ut: i32 = 0;
                    var ip: i64 = 0;
                    while ip < isl.len {
                        var f: i32 = 0; var w: i32 = 0;
                        if !protocol::read_tag(isl, ip, f, w) { break; }
                        if f == 1 && w == protocol::WIRE_LEN { let s, sok = protocol::read_len_slice(isl, ip); if sok { tid.append(s); } }
                        else if f == 2 && w == protocol::WIRE_VARINT { let v, vok = protocol::read_varint(isl, ip); if vok { ctype = v as! i32; } }
                        else if f == 3 && w == protocol::WIRE_VARINT { let v, vok = protocol::read_varint(isl, ip); if vok { ut = v as! i32; } }
                        else { if !protocol::skip_field(isl, ip, w) { break; } }
                    }
                    if tid.len > 0 {
                        let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET undisturb_type = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
                        if e.is_ok() {
                            let _ = kboot_orm::sqlite_bind_int(st, 1, ut); let _ = kboot_orm::sqlite_bind_int(st, 2, now);
                            let _ = kboot_orm::sqlite_bind_text(st, 3, app_key[..]); let _ = kboot_orm::sqlite_bind_text(st, 4, user_id[..]);
                            let _ = kboot_orm::sqlite_bind_text(st, 5, tid[..]); let _ = kboot_orm::sqlite_bind_int(st, 6, ctype);
                            let _ = kboot_orm::sqlite_step(st); kboot_orm::sqlite_finalize(st);
                            push_conv_sync(hub, app_key[..], user_id[..], hub.conns[idx].session_id[..], tid[..], ctype, "undisturb", ut);
                        }
                    }
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
    } else if topic == "recall_msg" {
        var mid: u8[>..] = [];
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 3 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { mid.append(s); } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        var rec_ct: i32 = 1;
        var rec_tid: u8[>..] = [];
        let str_m, er_m = kboot_orm::db_prepare(db, "SELECT channel_type, target_id FROM messages WHERE app_key=? AND msg_id=? AND sender_id=? LIMIT 1");
        if er_m.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(str_m, 1, app_key[..]);
            let _ = kboot_orm::sqlite_bind_text(str_m, 2, mid[..]);
            let _ = kboot_orm::sqlite_bind_text(str_m, 3, user_id[..]);
            if kboot_orm::sqlite_step(str_m) == kboot_orm::SQLITE_ROW {
                rec_ct = kboot_orm::sqlite_col_int(str_m, 0) as! i32;
                chat_repo::col_str(str_m, 1, rec_tid);
            }
            kboot_orm::sqlite_finalize(str_m);
        }
        if rec_ct == 2 && rec_tid.len > 0 && !chat_repo::is_member(db, app_key[..], rec_tid[..], user_id[..]) {
            result_code = 13001;
        } else if !chat_repo::update_own_message(db, app_key[..], user_id[..], mid[..], true, "") {
            result_code = 12001;
        } else {
            push_update(hub, db, app_key[..], mid[..]);
        }
    } else if topic == "modify_msg" {
        var mid: u8[>..] = []; var mtype: u8[>..] = []; var mcontent: u8[>..] = [];
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 3 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { mid.append(s); } }
            else if fnm == 6 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { mcontent.append(s); } }
            else if fnm == 7 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { mtype.append(s); } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        var mod_ct: i32 = 1;
        var mod_tid: u8[>..] = [];
        let stm, em = kboot_orm::db_prepare(db, "SELECT channel_type, target_id FROM messages WHERE app_key=? AND msg_id=? AND sender_id=? LIMIT 1");
        if em.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(stm, 1, app_key[..]);
            let _ = kboot_orm::sqlite_bind_text(stm, 2, mid[..]);
            let _ = kboot_orm::sqlite_bind_text(stm, 3, user_id[..]);
            if kboot_orm::sqlite_step(stm) == kboot_orm::SQLITE_ROW {
                mod_ct = kboot_orm::sqlite_col_int(stm, 0) as! i32;
                chat_repo::col_str(stm, 1, mod_tid);
            }
            kboot_orm::sqlite_finalize(stm);
        }
        if mod_ct == 2 && mod_tid.len > 0 && !chat_repo::is_member(db, app_key[..], mod_tid[..], user_id[..]) {
            result_code = 13001;
        } else if mtype[..] != "kchat:text" || mcontent.len > 4096 ||
           ext_repo::is_globally_muted(db, app_key[..], mod_ct, user_id[..]) ||
           (mod_ct == 2 && ext_repo::is_group_send_muted(db, app_key[..], mod_tid[..], user_id[..])) ||
           (mod_ct == 1 && mod_tid.len > 0 && chat_repo::is_user_blocked(db, app_key[..], mod_tid[..], user_id[..])) ||
           chat_repo::check_sensitive_word(db, app_key[..], mcontent[..]) ||
           !chat_repo::update_own_message(db, app_key[..], user_id[..], mid[..], false, mcontent[..]) { result_code = 12001; }
        else { push_update(hub, db, app_key[..], mid[..]); }
    } else if topic == "del_msg" {
        var pos: i64 = 0;
        var del_cnt: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 4 && wt == protocol::WIRE_LEN {
                let msl, ok = protocol::read_len_slice(q.data[..], pos);
                if ok {
                    var mp: i64 = 0;
                    while mp < msl.len {
                        var f: i32 = 0; var w: i32 = 0;
                        if !protocol::read_tag(msl, mp, f, w) { break; }
                        if f == 1 && w == protocol::WIRE_LEN {
                            let mid, mok = protocol::read_len_slice(msl, mp);
                            if del_cnt >= 100 { result_code = 12004; break; }
                            del_cnt += 1;
                            if !mok || mid.len == 0 || !chat_repo::hide_message(db, app_key[..], user_id[..], mid) { result_code = 12001; }
                            else { push_conv_sync(hub, app_key[..], user_id[..], hub.conns[idx].session_id[..], mid, 0, "del_msg", 0); }
                        } else { if !protocol::skip_field(msl, mp, w) { break; } }
                    }
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
    } else if topic == "mark_read" {
        if !mark_read_batch(hub, db, app_key[..], user_id[..], q.data[..]) { result_code = 12001; }
    } else if topic == "qry_read_detail" {
        var tid: u8[>..] = []; var ctype: i32 = 2; var mid: u8[>..] = [];
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { tid.append(s); } }
            else if fnm == 2 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { ctype = v as! i32; } }
            else if fnm == 3 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { mid.append(s); } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        if (ctype == 2 && !chat_repo::is_member(db, app_key[..], tid[..], user_id[..])) ||
           !chat_repo::can_view_message(db, app_key[..], user_id[..], mid[..]) {
            result_code = 13001;
        } else {
            ext_repo::qry_read_detail_pb(db, app_key[..], tid[..], ctype, mid[..], resp_data);
        }
    } else if topic == "qry_hismsg_by_ids" {
        var pos: i64 = 0;
        var dpb: u8[>..] = [];
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 3 && wt == protocol::WIRE_LEN {
                let mid, ok = protocol::read_len_slice(q.data[..], pos);
                if ok && mid.len > 0 && chat_repo::load_latest_msg_down_pb(db, app_key[..], user_id[..], mid, dpb) {
                    protocol::put_bytes(resp_data, 1, dpb[..]);
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        protocol::put_bool(resp_data, 3, true);
    } else if topic == "clean_hismsg" {
        var tid: u8[>..] = []; var ctype: i32 = 1;
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { tid.append(s); } }
            else if fnm == 2 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { ctype = v as! i32; } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        if !chat_repo::clear_history(db, app_key[..], user_id[..], tid[..], ctype, now) { result_code = 12001; }
    } else if topic == "add_conver" {
        var tid: u8[>..] = []; var ctype: i32 = 1;
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 2 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { tid.append(s); } }
            else if fnm == 3 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { ctype = v as! i32; } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        if tid.len > 0 {
            var target_ok = false;
            if ctype == 2 {
                target_ok = chat_repo::is_member(db, app_key[..], tid[..], user_id[..]);
            } else {
                var tu = types::UserRecord { .. };
                target_ok = chat_repo::find_user(db, app_key[..], tid[..], tu);
            }
            if !target_ok {
                result_code = if ctype == 2 { 13001 } else { 12002 };
            } else {
                chat_repo::upsert_conversation(db, app_key[..], user_id[..], tid[..], ctype, "", "", 0, now, false);
                encode_conversation_pb(db, app_key[..], user_id[..], tid[..], ctype, now, 0, "", 0, 0, 0, 0, 0, 0, 0, "", resp_data);
            }
        }
    } else if topic == "msg_exset" || topic == "del_msg_exset" {
        var mid: u8[>..] = []; var ek: u8[>..] = []; var ev: u8[>..] = [];
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 3 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { mid.append(s); } }
            else if fnm == 4 && wt == protocol::WIRE_LEN {
                let esl, ok = protocol::read_len_slice(q.data[..], pos);
                if ok {
                    var ep: i64 = 0;
                    while ep < esl.len {
                        var ef: i32 = 0; var ew: i32 = 0;
                        if !protocol::read_tag(esl, ep, ef, ew) { break; }
                        if ef == 1 && ew == protocol::WIRE_LEN { let s, sok = protocol::read_len_slice(esl, ep); if sok { ek.append(s); } }
                        else if ef == 2 && ew == protocol::WIRE_LEN { let s, sok = protocol::read_len_slice(esl, ep); if sok { ev.append(s); } }
                        else { if !protocol::skip_field(esl, ep, ew) { break; } }
                    }
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        if mid.len > 0 && ek.len > 0 {
            if !chat_repo::can_view_message(db, app_key[..], user_id[..], mid[..]) {
                result_code = 13001;
            } else if topic == "msg_exset" {
                if !ext_repo::set_msg_ext(db, app_key[..], mid[..], ek[..], ev[..], user_id[..]) { result_code = 12004; }
                else { push_msg_meta_for_mid(hub, db, app_key[..], mid[..], "react_add", ek[..], ev[..], user_id[..]); }
            } else {
                if !ext_repo::del_msg_ext(db, app_key[..], mid[..], ek[..], user_id[..]) { result_code = 12004; }
                else { push_msg_meta_for_mid(hub, db, app_key[..], mid[..], "react_del", ek[..], "", user_id[..]); }
            }
        }
    } else if topic == "qry_msg_exset" {
        var pos: i64 = 0; var ipb: u8[>..] = [];
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 3 && wt == protocol::WIRE_LEN {
                let mid, ok = protocol::read_len_slice(q.data[..], pos);
                if ok && mid.len > 0 && chat_repo::can_view_message(db, app_key[..], user_id[..], mid) {
                    ext_repo::qry_msg_ext_for_id_pb(db, app_key[..], mid, ipb);
                    protocol::put_bytes(resp_data, 1, ipb[..]);
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
    } else if topic == "add_favorite_msgs" || topic == "del_favorite_msgs" {
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN {
                let isl, ok = protocol::read_len_slice(q.data[..], pos);
                if ok {
                    var ip: i64 = 0;
                    while ip < isl.len {
                        var f: i32 = 0; var w: i32 = 0;
                        if !protocol::read_tag(isl, ip, f, w) { break; }
                        if f == 4 && w == protocol::WIRE_LEN {
                            let mid, mok = protocol::read_len_slice(isl, ip);
                            if mok && mid.len > 0 {
                                if topic == "add_favorite_msgs" {
                                    if chat_repo::can_view_message(db, app_key[..], user_id[..], mid) {
                                        ext_repo::add_favorite_msg(db, app_key[..], user_id[..], mid);
                                    } else { result_code = 13001; }
                                }
                                else { ext_repo::del_favorite_msg(db, app_key[..], user_id[..], mid); }
                            }
                        } else { if !protocol::skip_field(isl, ip, w) { break; } }
                    }
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
    } else if topic == "qry_favorite_msgs" {
        var lim: i64 = 50;
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { lim = v as! i64; } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        ext_repo::qry_favorite_msgs_pb(db, app_key[..], user_id[..], lim, resp_data);
    } else if topic == "set_top_msg" || topic == "del_top_msg" || topic == "get_top_msg" {
        var tid: u8[>..] = []; var ctype: i32 = 1; var mid: u8[>..] = [];
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { tid.append(s); } }
            else if fnm == 2 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { ctype = v as! i32; } }
            else if fnm == 3 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { mid.append(s); } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        if ctype == 2 && !chat_repo::is_member(db, app_key[..], tid[..], user_id[..]) {
            result_code = 13001;
        } else if (topic == "set_top_msg" || topic == "del_top_msg") && ctype == 2 &&
                  chat_repo::group_role(db, app_key[..], tid[..], user_id[..]) < 1 {
            result_code = 13001;
        } else if topic == "set_top_msg" && tid.len > 0 && mid.len > 0 {
            if !chat_repo::can_view_message(db, app_key[..], user_id[..], mid[..]) ||
               !chat_repo::message_belongs_to_conver(db, app_key[..], user_id[..], tid[..], ctype, mid[..]) { result_code = 13001; }
            else {
                ext_repo::set_top_msg(db, app_key[..], user_id[..], tid[..], ctype, mid[..]);
                push_msg_meta(hub, db, app_key[..], ctype, tid[..], mid[..], "pin", "", "", user_id[..]);
            }
        } else if topic == "del_top_msg" && tid.len > 0 {
            ext_repo::del_top_msg(db, app_key[..], user_id[..], tid[..], ctype);
            push_msg_meta(hub, db, app_key[..], ctype, tid[..], "", "unpin", "", "", user_id[..]);
        } else if topic == "get_top_msg" && tid.len > 0 {
            ext_repo::get_top_msg_pb(db, app_key[..], user_id[..], tid[..], ctype, resp_data);
        }
    } else if topic == "typing" {
        var tid: u8[>..] = []; var ctype: i32 = 1;
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { tid.append(s); } }
            else if fnm == 2 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { ctype = v as! i32; } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        if tid.len > 0 {
            if ctype == 2 && !chat_repo::is_member(db, app_key[..], tid[..], user_id[..]) {
                result_code = 13001;
            } else {
                var sname: u8[>..] = [];
                if ctype == 2 && chat_repo::group_member_display_name(db, app_key[..], tid[..], user_id[..], sname) {
                } else {
                    var su = types::UserRecord { .. };
                    if chat_repo::find_user(db, app_key[..], user_id[..], su) && su.nickname.len > 0 { sname.append(su.nickname[..]); }
                    else { sname.append(user_id[..]); }
                }
                var tp: u8[>..] = [];
                tp.push('{');
                json_codec::jb_i64(tp, "channel_type", ctype, false);
                json_codec::jb_str(tp, "target_id", tid[..], true);
                json_codec::jb_str(tp, "sender_id", user_id[..], true);
                json_codec::jb_str(tp, "sender_name", sname[..], true);
                tp.push('}');
                if ctype == 2 {
                    var mems: u8[>..] = [];
                    chat_repo::list_group_member_ids(db, app_key[..], tid[..], mems);
                    var mpos: i64 = 0;
                    while mpos < mems.len {
                        let nl = find(mems[mpos..], "\n");
                        let end = if nl < 0 { mems.len } else { mpos + nl };
                        let ruid = mems[mpos..end];
                        if ruid.len > 0 && ruid != user_id[..] && is_user_online(hub, app_key[..], ruid) {
                            let _ = push_down_msg(hub, app_key[..], ruid, "", tp[..], "typing");
                        }
                        if nl < 0 { break; }
                        mpos = end + 1;
                    }
                } else if tid[..] != user_id[..] && !chat_repo::is_user_blocked(db, app_key[..], tid[..], user_id[..]) && is_user_online(hub, app_key[..], tid[..]) {
                    let _ = push_down_msg(hub, app_key[..], tid[..], "", tp[..], "typing");
                }
            }
        }
    } else if topic == "qry_merged_msgs" {
        let pmid = q.target_id[..];
        if pmid.len == 0 || !chat_repo::can_view_message(db, app_key[..], user_id[..], pmid) {
            result_code = 13001;
        } else {
            let st, em = kboot_orm::db_prepare(db,
                "SELECT sender_id, target_id, channel_type, msg_type, msg_id, msg_content, msg_time FROM merged_msgs WHERE app_key=? AND parent_msg_id=? ORDER BY id ASC LIMIT 100");
            if em.is_ok() {
                defer kboot_orm::sqlite_finalize(st);
                let _ = kboot_orm::sqlite_bind_text(st, 1, app_key[..]);
                let _ = kboot_orm::sqlite_bind_text(st, 2, pmid);
                var sid: u8[>..] = []; var tid2: u8[>..] = []; var mtype: u8[>..] = [];
                var mid: u8[>..] = []; var mcontent: u8[>..] = []; var dpb: u8[>..] = [];
                while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                    chat_repo::col_str(st, 0, sid);
                    chat_repo::col_str(st, 1, tid2);
                    let ct = kboot_orm::sqlite_col_int(st, 2) as! i32;
                    chat_repo::col_str(st, 3, mtype);
                    chat_repo::col_str(st, 4, mid);
                    chat_repo::col_str(st, 5, mcontent);
                    let mt = kboot_orm::sqlite_col_int(st, 6);
                    chat_repo::encode_msg_row_down_pb(db, app_key[..], user_id[..], sid[..], tid2[..], ct, mtype[..], mid[..],
                        0, mcontent[..], mt, 0, "", false, 0, 0, dpb);
                    protocol::put_bytes(resp_data, 1, dpb[..]);
                }
                protocol::put_bool(resp_data, 3, true);
            }
        }
    } else if topic == "create_user_conver_tags" || topic == "del_user_conver_tags" {
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN {
                let tsl, ok = protocol::read_len_slice(q.data[..], pos);
                if ok {
                    var tag: u8[>..] = []; var tname: u8[>..] = [];
                    var tp: i64 = 0;
                    while tp < tsl.len {
                        var f: i32 = 0; var w: i32 = 0;
                        if !protocol::read_tag(tsl, tp, f, w) { break; }
                        if f == 1 && w == protocol::WIRE_LEN { let s, sok = protocol::read_len_slice(tsl, tp); if sok { tag.append(s); } }
                        else if f == 2 && w == protocol::WIRE_LEN { let s, sok = protocol::read_len_slice(tsl, tp); if sok { tname.append(s); } }
                        else { if !protocol::skip_field(tsl, tp, w) { break; } }
                    }
                    if tag.len > 0 {
                        if topic == "create_user_conver_tags" { ext_repo::create_user_conver_tag(db, app_key[..], user_id[..], tag[..], tname[..]); }
                        else { ext_repo::del_user_conver_tag(db, app_key[..], user_id[..], tag[..]); }
                    }
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
    } else if topic == "qry_user_conver_tags" {
        ext_repo::qry_user_conver_tags_pb(db, app_key[..], user_id[..], resp_data);
    } else if topic == "tag_add_convers" || topic == "tag_del_convers" {
        var tag: u8[>..] = []; var tname: u8[>..] = [];
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { tag.append(s); } }
            else if fnm == 2 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { tname.append(s); } }
            else if fnm == 11 && wt == protocol::WIRE_LEN {
                let csl, ok = protocol::read_len_slice(q.data[..], pos);
                if ok && tag.len > 0 {
                    var tid: u8[>..] = []; var ctype: i32 = 1; var cp: i64 = 0;
                    while cp < csl.len {
                        var f: i32 = 0; var w: i32 = 0;
                        if !protocol::read_tag(csl, cp, f, w) { break; }
                        if f == 1 && w == protocol::WIRE_LEN { let s, sok = protocol::read_len_slice(csl, cp); if sok { tid.append(s); } }
                        else if f == 2 && w == protocol::WIRE_VARINT { let v, vok = protocol::read_varint(csl, cp); if vok { ctype = v as! i32; } }
                        else { if !protocol::skip_field(csl, cp, w) { break; } }
                    }
                    if tid.len > 0 {
                        if topic == "tag_add_convers" {
                            if tname.len > 0 { ext_repo::create_user_conver_tag(db, app_key[..], user_id[..], tag[..], tname[..]); }
                            ext_repo::tag_add_conver(db, app_key[..], user_id[..], tag[..], tid[..], ctype);
                        } else {
                            ext_repo::tag_del_conver(db, app_key[..], user_id[..], tag[..], tid[..], ctype);
                        }
                    }
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
    } else if topic == "sub_user_status" || topic == "unsub_user_status" {
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN {
                let tuid, ok = protocol::read_len_slice(q.data[..], pos);
                if ok && tuid.len > 0 {
                    if topic == "sub_user_status" { ext_repo::sub_user_status(db, app_key[..], user_id[..], tuid); }
                    else { ext_repo::unsub_user_status(db, app_key[..], user_id[..], tuid); }
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
    } else if topic == "qry_friend_infos" {
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN {
                let fid, ok = protocol::read_len_slice(q.data[..], pos);
                if ok && fid.len > 0 {
                    let st, e = kboot_orm::db_prepare(db, "SELECT display_name, updated_time FROM friends WHERE app_key = ? AND user_id = ? AND friend_id = ? LIMIT 1");
                    var is_f = false; var dn: u8[>..] = []; var ut: i64 = 0;
                    if e.is_ok() {
                        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key[..]);
                        let _ = kboot_orm::sqlite_bind_text(st, 2, user_id[..]);
                        let _ = kboot_orm::sqlite_bind_text(st, 3, fid);
                        if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
                            is_f = true; chat_repo::col_str(st, 0, dn); ut = kboot_orm::sqlite_col_int(st, 1);
                        }
                        kboot_orm::sqlite_finalize(st);
                    }
                    var fpb: u8[>..] = [];
                    protocol::put_bytes(fpb, 1, fid);
                    protocol::put_bool(fpb, 2, is_f);
                    protocol::put_bytes(fpb, 3, dn[..]);
                    protocol::put_i64(fpb, 4, ut);
                    protocol::put_bytes(resp_data, 1, fpb[..]);
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
    } else if topic == "rtc_create" || topic == "rtc_invite" || topic == "rtc_accept" || topic == "rtc_join" || topic == "rtc_hangup" || topic == "rtc_quit" || topic == "rtc_qry" {
        var rid: u8[>..] = []; rid.append(q.target_id[..]);
        var rtype: i32 = 0; var ext: u8[>..] = []; var target_u: u8[>..] = [];
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_VARINT { let v, ok = protocol::read_varint(q.data[..], pos); if ok { rtype = v as! i32; } }
            else if fnm == 2 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok && rid.len == 0 { rid.append(s); } }
            else if fnm == 3 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { target_u.append(s); } }
            else if fnm == 5 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { ext.append(s); } }
            else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
        var rcode: i32 = 0;
        if rid.len == 0 { rcode = 16010; }
        else if topic == "rtc_create" { rcode = ext_repo::rtc_create(db, app_key[..], rid[..], rtype, user_id[..], ext[..]); }
        else if topic == "rtc_invite" {
            rcode = ext_repo::rtc_invite(db, app_key[..], rid[..], user_id[..], target_u[..]);
        } else if topic == "rtc_accept" || topic == "rtc_join" {
            rcode = ext_repo::rtc_accept_or_join(db, app_key[..], rid[..], user_id[..]);
        } else if topic == "rtc_hangup" || topic == "rtc_quit" {
            rcode = ext_repo::rtc_leave_or_hangup(db, app_key[..], rid[..], user_id[..]);
        } else if topic == "rtc_qry" {
            if !ext_repo::rtc_is_member(db, app_key[..], rid[..], user_id[..]) { rcode = 16004; }
            else if !ext_repo::rtc_qry_pb(db, app_key[..], rid[..], resp_data) { rcode = 16001; }
        }
        protocol::encode_query_ack(q.index, rcode, now, resp_data[..], ack_pb);
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_QUERY_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
        return;
    } else if topic == "qry_user_info" {
        var target_uid: u8[>..] = [];
        target_uid.append(q.target_id[..]);
        if target_uid.len == 0 {
            var pos: i64 = 0;
            while pos < q.data.len {
                var fnm: i32 = 0; var wt: i32 = 0;
                if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
                if fnm == 1 && wt == protocol::WIRE_LEN { let s, ok = protocol::read_len_slice(q.data[..], pos); if ok { target_uid.append(s); } }
                else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
            }
        }
        chat_repo::encode_user_pb_by_id(db, app_key[..], target_uid[..], resp_data);
    } else if topic == "qry_group_info" {
        var target_gid: u8[>..] = [];
        target_gid.append(q.target_id[..]);
        if !chat_repo::is_member(db, app_key[..], target_gid[..], user_id[..]) { result_code = 13001; }
        else { chat_repo::encode_group_pb_by_id(db, app_key[..], target_gid[..], resp_data); }
    } else if topic == "qry_user_status" {
        // UserIdsReq -> UserOnlineStatusResp
        var pos: i64 = 0;
        while pos < q.data.len {
            var fnm: i32 = 0; var wt: i32 = 0;
            if !protocol::read_tag(q.data[..], pos, fnm, wt) { break; }
            if fnm == 1 && wt == protocol::WIRE_LEN {
                let uid, ok = protocol::read_len_slice(q.data[..], pos);
                if ok && uid.len > 0 {
                    var item: u8[>..] = [];
                    protocol::put_bytes(item, 1, uid);
                    protocol::put_bool(item, 2, is_user_online(hub, app_key[..], uid));
                    protocol::put_bytes(resp_data, 1, item[..]);
                }
            } else { if !protocol::skip_field(q.data[..], pos, wt) { break; } }
        }
    }
    protocol::encode_query_ack(q.index, result_code, now, resp_data[..], ack_pb);
    let _ = send_im_msg(hub.conns[idx], protocol::CMD_QUERY_ACK, protocol::QOS_NO_ACK, ack_pb[..]);
}

fn handle_im_frame(hub: KChatWsHub&, db: const kboot_orm::Db&, idx: i64, raw_payload: const u8[:]) {
    var msg = protocol::WsFrameMsg { .. };
    if !protocol::decode_ws_msg(raw_payload, msg) {
        close_slot(hub, idx);
        return;
    }

    var body: u8[>..] = [];
    if msg.cmd == protocol::CMD_CONNECT {
        if msg.payload.len > 0 {
            let code = protocol::calc_obf_code(msg.payload[..]);
            hub.conns[idx].has_obf = true;
            hub.conns[idx].obf_code = code;
            body.append(msg.payload[..]);
            protocol::apply_obf(code, body[..]);
        } else {
            body.append(msg.body[..]);
        }
        handle_connect(hub, db, idx, body[..]);
        return;
    }

    if !hub.conns[idx].connected || kboot_ddd::now_ms() >= hub.conns[idx].auth_expiry {
        disconnect_slot(hub, db, idx);
        return;
    }

    if msg.cmd == protocol::CMD_PING {
        let _ = send_im_msg(hub.conns[idx], protocol::CMD_PONG, protocol::QOS_NO_ACK, "");
        return;
    }
    if msg.cmd == protocol::CMD_DISCONNECT {
        disconnect_slot(hub, db, idx);
        return;
    }
    if msg.cmd == protocol::CMD_PUBLISH_ACK || msg.cmd == protocol::CMD_QUERY_CONFIRM {
        return;
    }

    if msg.payload.len > 0 && hub.conns[idx].has_obf {
        body.append(msg.payload[..]);
        protocol::apply_obf(hub.conns[idx].obf_code, body[..]);
    } else {
        body.append(msg.body[..]);
    }

    if msg.cmd == protocol::CMD_PUBLISH {
        handle_publish(hub, db, idx, body[..]);
    } else if msg.cmd == protocol::CMD_QUERY {
        handle_query(hub, db, idx, body[..]);
    }
}

// Non-blocking poll of all active WebSocket connections (called on every 5ms reactor tick).
fn poll_all(hub: KChatWsHub&, db: const kboot_orm::Db&, now_ms: i64) {
    var chunk: u8[>..] = [];
    var work: u8[>..] = [];
    var frame = ws::Frame { .. };
    var need_compact = false;

    for i in hub.conns.len {
        if !hub.conns[i].active { continue; }
        let fd = hub.conns[i].fd;
        if fd <= 0 || (hub.conns[i].connected && now_ms >= hub.conns[i].auth_expiry) {
            disconnect_slot(hub, db, i);
            need_compact = true;
            continue;
        }

        chunk.clear();
        let n = net::read_some(fd, chunk, 65536);
        if n == 0 || n == -1 {
            disconnect_slot(hub, db, i);
            need_compact = true;
            continue;
        }
        if n > 0 {
            hub.conns[i].last_active_ms = now_ms;
            work.clear();
            if hub.conns[i].rx_len > 0 {
                let off = hub.conns[i].rx_off;
                let len = hub.conns[i].rx_len;
                work.append(hub.rx_arena[off..off + len]);
                hub.conns[i].rx_off = 0;
                hub.conns[i].rx_len = 0;
                need_compact = true;
            }
            work.append(chunk[..]);

            var pos: i64 = 0;
            while pos < work.len && hub.conns[i].active {
                let rc = ws::decode_frame(work[pos..], 4194304, frame);
                if rc == 0 { break; }
                if rc < 0 {
                    disconnect_slot(hub, db, i);
                    break;
                }
                pos += frame.consumed;
                if frame.opcode == ws::OP_CLOSE {
                    var cl: u8[>..] = [];
                    kboot_realtime::ws_encode_close(1000, cl);
                    let _ = net::write_all(fd, cl[..]);
                    disconnect_slot(hub, db, i);
                    break;
                } else if frame.opcode == ws::OP_PING {
                    var pong: u8[>..] = [];
                    kboot_realtime::ws_encode_pong(frame.payload[..], pong);
                    let _ = net::write_all(fd, pong[..]);
                } else if frame.opcode == ws::OP_PONG {
                    hub.conns[i].last_active_ms = now_ms;
                } else if frame.opcode == ws::OP_BINARY || frame.opcode == ws::OP_TEXT {
                    handle_im_frame(hub, db, i, frame.payload[..]);
                }
            }
            if hub.conns[i].active && pos < work.len {
                let rem = work.len - pos;
                hub.conns[i].rx_off = hub.rx_arena.len;
                hub.conns[i].rx_len = rem;
                hub.rx_arena.append(work[pos..]);
            }
        } else if now_ms - hub.conns[i].last_active_ms > 300000 {
            // 5-minute idle timeout for KChat connections
            disconnect_slot(hub, db, i);
            need_compact = true;
        } else if now_ms - hub.conns[i].last_ping_ms > 25000 {
            hub.conns[i].last_ping_ms = now_ms;
            var ping_f: u8[>..] = [];
            kboot_realtime::ws_encode_frame(kboot_realtime::WS_OP_PING, "", ping_f);
            if !net::write_all(fd, ping_f[..]) {
                disconnect_slot(hub, db, i);
                need_compact = true;
            }
        }
    }
    if need_compact && hub.rx_arena.len > 65536 {
        compact_rx_arena(hub);
    }
}
