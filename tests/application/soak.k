// Acceptance rules shared by the live soak and deterministic event fixtures.
namespace soak;

import std;
import src.domain.message;
import src.infrastructure.ws_client;

fn reconnect_ok(ns: i64) -> bool
    ensures bounded: result == (ns > 0 && ns <= 5000000000)
{
    return ns > 0 && ns <= 5000000000;
}

fn complete(full: bool, delivered: i64, slow: i64, cycles: i64, elapsed_ms: i64) -> bool
    ensures full_run: !result || !full || (delivered == 8640 && cycles == 24 && elapsed_ms >= 86400000)
    ensures short_run: !result || full || (delivered == 30 && cycles == 3 && elapsed_ms >= 30000)
    ensures slow_limit: !result || (slow >= 0 && slow <= delivered / 20)
    ensures full_boundary: !full || delivered != 8640 || cycles != 24 || elapsed_ms < 86400000 || slow < 0 || slow > 432 || result
    ensures short_boundary: full || delivered != 30 || cycles != 3 || elapsed_ms < 30000 || slow < 0 || slow > 1 || result
{
    if slow < 0 || slow > delivered / 20 { return false; }
    if full { return delivered == 8640 && cycles == 24 && elapsed_ms >= 86400000; }
    return delivered == 30 && cycles == 3 && elapsed_ms >= 30000;
}

// Exactly one reply can be outstanding at a time. Validate every event,
// including those after a match. An idle poll expects no data or ACK.
fn inspect(events: const ws_client::WsEvent[:], expected: i32, matched: ws_client::WsEvent&) -> bool {
    matched.kind = 0;
    for ev in events {
        if ev.kind == ws_client::EV_DISCONNECTED || ev.kind == ws_client::EV_TEXT_TIMEOUT { return false; }
        if ev.kind == ws_client::EV_INCOMING_MSG && ev.down_msg.msg_type[..] == message::MSG_SYS { continue; }
        if ev.kind != ws_client::EV_CONNECTED && ev.kind != ws_client::EV_PUBLISH_ACK &&
           ev.kind != ws_client::EV_INCOMING_MSG { continue; }
        if ev.kind != expected || matched.kind != 0 { return false; }
        matched = ev;
    }
    return true;
}

struct MessageId {
    value: u8[..128] = "",
}

// The test starts with a fresh one-to-one conversation. The recipient's
// target_id is the opposite party (the sender), not the local reader.
fn record(ids: MessageId[>..]&, sender: const u8[:], uid: const u8[:], payload: const u8[:],
          ack: const ws_client::WsEvent&, incoming: const ws_client::WsEvent&) -> bool {
    if ids.len >= 8640 || ack.kind != ws_client::EV_PUBLISH_ACK || ack.code != 0 || ack.msg_id.len == 0 ||
       ack.msg_seq != ids.len + 1 || ack.client_uid[..] != uid || incoming.kind != ws_client::EV_INCOMING_MSG { return false; }
    let msg = incoming.down_msg;
    if msg.channel_type != 1 || msg.is_send || msg.sender_id[..] != sender || msg.target_id[..] != sender ||
       msg.msg_type[..] != message::MSG_TEXT || msg.msg_id[..] != ack.msg_id[..] || msg.msg_seq != ack.msg_seq ||
       msg.client_uid[..] != uid || msg.msg_content[..] != payload { return false; }
    for seen in ids { if seen.value[..] == ack.msg_id[..] { return false; } }
    ids.push(MessageId { value:ack.msg_id });
    return true;
}
