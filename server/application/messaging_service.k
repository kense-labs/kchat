// KChat Server Application Layer: Real-Time Message Delivery & Session Orchestration.

namespace messaging_service;

import std;
import kboot_orm;
import server.domain.json_codec;
import server.infrastructure.chat_repo;
import server.infrastructure.ws_hub;

fn should_sync_sender(has_sender: bool, already_sent: bool, has_target: bool, can_view: bool) -> bool
    ensures result == (has_sender && !already_sent && has_target && can_view)
    ensures !already_sent || !result
    ensures (has_sender && has_target && can_view) || !result
{
    return has_sender && !already_sent && has_target && can_view;
}

fn deliver_push(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&,
                app_key: const u8[:], msg_id: const u8[:], recipients_nl: const u8[:]) -> i64 {
    var delivered: i64 = 0;
    if app_key.len == 0 || msg_id.len == 0 || hub.conns.len == 0 {
        return 0;
    }
    var sender_id: u8[>..] = [];
    var ch_type: i32 = 0;
    var pb_sender: u8[>..] = [];
    var pb_other: u8[>..] = [];
    if !chat_repo::load_msg_push_bundle(db, app_key, msg_id, sender_id, ch_type, pb_sender, pb_other) {
        return 0;
    }
    var sent_to_sender = false;
    var pos: i64 = 0;
    while pos < recipients_nl.len {
        let nl = find(recipients_nl[pos..], "\n");
        let end = if nl < 0 { recipients_nl.len } else { pos + nl };
        let ruid = recipients_nl[pos..end];
        if ruid.len > 0 {
            if ruid == sender_id[..] { sent_to_sender = true; }
            if ws_hub::has_push_target(hub, app_key, ruid) &&
               chat_repo::can_view_message(db, app_key, ruid, msg_id) {
                let payload = if ruid == sender_id[..] { pb_sender[..] } else { pb_other[..] };
                delivered += ws_hub::push_down_msg(hub, app_key, ruid, "", payload);
            }
        }
        if nl < 0 { break; }
        pos = end + 1;
    }
    // Always sync HTTP/server-originated sends back to the sender's own online devices (Desktop/Mobile).
    let has_sender = sender_id.len > 0;
    let sender_online = has_sender && ws_hub::has_push_target(hub, app_key, sender_id[..]);
    let sender_view = sender_online && chat_repo::can_view_message(db, app_key, sender_id[..], msg_id);
    if should_sync_sender(has_sender, sent_to_sender, sender_online, sender_view) {
        delivered += ws_hub::push_down_msg(hub, app_key, sender_id[..], "", pb_sender[..]);
    }
    return delivered;
}

fn kick_sessions(hub: ws_hub::KChatWsHub&, app_key: const u8[:], user_id: const u8[:], ext: const u8[:]) -> i64 {
    if app_key.len == 0 || user_id.len == 0 { return 0; }
    return ws_hub::kick_user(hub, app_key, user_id, ext);
}

fn query_online_json(hub: const ws_hub::KChatWsHub&, app_key: const u8[:],
                     user_ids_nl: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    var first = true;
    var pos: i64 = 0;
    var devs: u8[>..] = [];
    while app_key.len > 0 && pos < user_ids_nl.len {
        let nl = find(user_ids_nl[pos..], "\n");
        let end = if nl < 0 { user_ids_nl.len } else { pos + nl };
        let uid = user_ids_nl[pos..end];
        if uid.len > 0 {
            if !first { out.push(','); }
            first = false;
            devs.clear();
            let onl = ws_hub::format_user_online_devices_json(hub, app_key, uid, devs);
            out.push('{');
            json_codec::jb_str(out, "user_id", uid, false);
            json_codec::jb_bool(out, "is_online", onl, true);
            json_codec::jb_raw(out, "devices", devs[..], true);
            out.push('}');
        }
        if nl < 0 { break; }
        pos = end + 1;
    }
    out.append("]}");
}
