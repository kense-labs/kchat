// A loopback transport exercises the real publish, frame parser and UI pump.
// Move deadlines instead of sleeping or changing the system clock.
import std;
import net;
import src.application.chat_state;
import src.domain.message;
import src.domain.outbox;
import src.domain.protocol;
import src.domain.link_preview;
import src.domain.translator;
import src.infrastructure.ws_client;
import tests.application.outbox;

fn read_publish(peer: i64, ws: const ws_client::WsClient&, uid: const u8[:], text: const u8[:]) -> i32 {
    var bytes: u8[>..] = [];
    var frame: u8[>..] = [];
    var consumed: i64 = 0;
    var opcode: u8 = 0;
    while !ws_client::try_decode_frame(bytes[..], consumed, opcode, frame) {
        assert(net::read(peer, bytes, 4096) > 0 && bytes.len < 8192);
    }
    assert(opcode == 2 && consumed == bytes.len);
    var envelope = protocol::WsFrame { .. };
    assert(protocol::decode_ws_msg(frame[..], true, ws.obf, envelope) && envelope.cmd == protocol::CMD_PUBLISH);
    var publication = protocol::PublishBody { .. };
    assert(protocol::decode_publish_body(envelope.body[..], publication));
    var expected: u8[>..] = [];
    protocol::encode_up_msg(message::MSG_TEXT, text, 3, uid, expected);
    assert(publication.target_id[..] == "peer" && publication.topic[..] == "p_msg" && publication.data[..] == expected[..]);
    return publication.index;
}

fn queue_frame(ws: ws_client::WsClient&, command: i32, index: i32, uid: const u8[:] = "",
               code: i32 = 0, mid: const u8[:] = "") {
    var body: u8[>..] = [];
    protocol::put_i32(body, 1, index);
    protocol::put_i32(body, 2, code);
    protocol::put_bytes(body, 3, mid);
    protocol::put_bytes(body, 7, uid);
    var frame: u8[>..] = [];
    protocol::encode_ws_msg(command, protocol::QOS_NO_ACK, body[..], true, ws.obf, frame);
    assert(frame.len < 126);
    ws.rx_buf.push(0x82);
    ws.rx_buf.push(frame.len as! u8);
    ws.rx_buf.append(frame[..]);
}

fn check_missing_ack() {
    let listener = net::listen_tcp("127.0.0.1", 0);
    assert(listener > 0);
    defer net::close(listener);
    var ws = ws_client::WsClient { connected: true, handshaken: true, nonblocking_tx: true, .. };
    ws.sock = net::connect_tcp("127.0.0.1", net::local_port(listener), 2000);
    assert(ws.sock > 0);
    defer ws_client::disconnect(ws);
    let peer = net::accept(listener, 2000);
    assert(peer > 0);
    defer net::close(peer);
    assert(net::set_timeout(peer, 2000, 2000));
    var st = chat_state::KChatState { ws_connected: true, .. };
    st.session = chat_state::Session { active: true, user_id: "me", .. };
    ws.last_ping_ms = ws_client::mono_ms();
    let text = "{\"content\":\"send once 📬\"}";
    assert(chat_state::publish_message(st, ws, "peer", 1, message::MSG_TEXT, text));
    let uid = st.outbox[0].client_uid;
    let first = read_publish(peer, ws, uid[..], text);
    assert(ws.pending_pub.len == 1 && ws.pending_pub[0].index == first);
    assert(ws.pending_pub[0].ack_deadline_ms >= ws.last_ping_ms + outbox::ACK_TIMEOUT_MS);
    // The user may already be editing a different message while this one
    // awaits delivery. Retrying must preserve both the payload and new draft.
    st.in_composer = "另一条草稿";
    assert(chat_state::open_draft_translation(st));
    var key: u8[>..] = [];
    translator::format_draft_key(st.draft_tr_seq, key);
    var latest = first;
    for delay in [1000, 2000, 4000, 8000, 16000, 30000, 30000] {
        // Unrelated query traffic keeps the event batch non-empty.
        ws.pending_pub[0].ack_deadline_ms = 1;
        queue_frame(ws, protocol::CMD_QUERY_ACK, 200);
        let before = ws_client::mono_ms();
        assert(chat_state::pump_ws(st, ws, 0));
        assert(ws.connected && ws.pending_pub.len == 0 && st.outbox.len == 1);
        assert(st.outbox[0].retry_delay_ms == delay && st.outbox[0].retry_at_ms >= before + delay);
        assert(st.messages.len == 1 && st.messages[0].uncertain && !st.messages[0].rejected);
        assert(!chat_state::retry_pending(st, ws, st.outbox[0].retry_at_ms - 1));
        st.outbox[0].retry_at_ms = 1;
        queue_frame(ws, protocol::CMD_QUERY_ACK, 201);
        assert(chat_state::pump_ws(st, ws, 0));
        let retry_index = read_publish(peer, ws, uid[..], text);
        assert(retry_index > latest && ws.pending_pub.len == 1 && ws.pending_pub[0].index == retry_index);
        assert(st.outbox[0].retry_at_ms == 0 && !st.messages[0].uncertain);
        latest = retry_index;
    }
    // A late failure must not retire the outstanding attempt. A late
    // success completes the original UID, including the current attempt.
    queue_frame(ws, protocol::CMD_PUBLISH_ACK, first, uid[..], 12005);
    queue_frame(ws, protocol::CMD_QUERY_ACK, 202);
    assert(chat_state::pump_ws(st, ws, 0) && ws.pending_pub.len == 1 && st.outbox.len == 1);
    assert(!st.messages[0].rejected && ws.pending_pub[0].index == latest);
    queue_frame(ws, protocol::CMD_PUBLISH_ACK, first, uid[..], 0, "delivered");
    assert(chat_state::pump_ws(st, ws, 0) && ws.pending_pub.len == 0 && st.outbox.len == 0);
    queue_frame(ws, protocol::CMD_PUBLISH_ACK, latest, uid[..], 12001);
    queue_frame(ws, protocol::CMD_PUBLISH_ACK, latest, uid[..], 0, "delivered");
    assert(chat_state::pump_ws(st, ws, 0));
    assert(st.messages.len == 1 && st.messages[0].msg_id[..] == "delivered" && !st.messages[0].rejected);
    let sent = st.messages[0].text;
    assert(sent[..] == "send once 📬" && link_preview::utf8_safe_prefix(sent[..], sent.len - 1) == sent.len - 4);
    assert(chat_state::apply_draft_translation_result(st, translator::parse_draft_seq(key[..]), true, "another draft", ""));
    assert(st.in_composer[..] == "另一条草稿" && st.draft_tr_text[..] == "another draft");
    assert(ws_client::publish(ws, "p_msg", "peer", message::MSG_FILE, "{}", 3, "attachment"));
    assert(ws.pending_pub.len == 1 && ws.pending_pub[0].ack_deadline_ms == 0);
}

fn main() {
    outbox_test::run();
    check_missing_ack();
    print("outbox ACK timeout and retry tests passed\n");
}
