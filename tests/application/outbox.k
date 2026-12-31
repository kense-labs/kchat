namespace outbox_test;

import std;
import src.application.chat_state;
import src.domain.message;
import src.domain.outbox;
import src.infrastructure.preferences;
import src.infrastructure.ws_client;

fn check_deadlines() {
    var ws = ws_client::WsClient { .. };
    var events: ws_client::WsEvent[>..] = [];
    ws.pending_pub.push(ws_client::PendingTag { index: 1, value: "a", ack_deadline_ms: 100, .. });
    ws.pending_pub.push(ws_client::PendingTag { index: 2, value: "file", .. });
    ws.pending_pub.push(ws_client::PendingTag { index: 3, value: "b", ack_deadline_ms: 100, .. });
    ws.pending_pub.push(ws_client::PendingTag { index: 4, value: "c", ack_deadline_ms: 200, .. });
    ws_client::expire_text_acks(ws, 99, events);
    assert(events.len == 0 && ws.pending_pub.len == 4);
    ws_client::expire_text_acks(ws, 100, events);
    assert(events.len == 2 && events[0].kind == ws_client::EV_TEXT_TIMEOUT && events[0].client_uid[..] == "a");
    assert(events[1].client_uid[..] == "b" && ws.pending_pub.len == 2);
    assert(ws.pending_pub[0].value[..] == "file" && ws.pending_pub[1].ack_deadline_ms == 200);
    var uid: u8[>..] = [];
    assert(ws_client::take_pending(ws.pending_pub, 2, uid) && uid[..] == "file");
    assert(ws.pending_pub.len == 1 && ws.pending_pub[0].index == 4 && ws.pending_pub[0].ack_deadline_ms == 200);
    ws_client::expire_text_acks(ws, 200, events);
    ws_client::expire_text_acks(ws, 300, events);
    assert(events.len == 3 && events[2].client_uid[..] == "c" && ws.pending_pub.len == 0);
    assert(!outbox::accept_ack(false, 12001, false, true));
    assert(!outbox::accept_ack(false, 0, false, true));
    assert(!outbox::accept_ack(false, 0, true, false));
    assert(outbox::accept_ack(false, 0, true, true));
}

fn run() {
    check_deadlines();
    var st = chat_state::KChatState { .. };
    st.session = chat_state::Session { active: true, server_url: "https://one.test", org_id: "100001",
        app_key: "app", user_id: "me", .. };
    var saved = preferences::SavedOutbox { .. };
    saved.scope = chat_state::outbox_scope(st);
    saved.items.push(preferences::OutboxEntry { client_uid: "once", target_id: "peer",
        msg_type: "kchat:text", msg_content: "{\"content\":\"hello\"}", .. });
    var ws = ws_client::WsClient { .. };
    st.session.user_id = "other";
    assert(!chat_state::restore_outbox(st, saved));
    st.session.user_id = "me";
    st.session.org_id = "100002";
    assert(!chat_state::restore_outbox(st, saved));
    st.session.org_id = "100001";
    st.session.server_url = "https://two.test";
    assert(!chat_state::restore_outbox(st, saved));
    st.session.server_url = "https://one.test";
    st.session.app_key = "other";
    assert(!chat_state::restore_outbox(st, saved) && st.messages.len == 0 && st.outbox.len == 0);
    st.session.app_key = "app";
    assert(chat_state::restore_outbox(st, saved));
    assert(st.messages.len == 1 && st.outbox.len == 1 && st.messages[0].uncertain);
    var ack = ws_client::WsEvent { kind: ws_client::EV_PUBLISH_ACK, code: 12001, client_uid: "once", .. };
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.outbox.len == 1 && st.outbox[0].retry_delay_ms == 1000 && !st.messages[0].rejected);
    ack.code = 0;
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.outbox.len == 1 && st.outbox[0].retry_delay_ms == 2000 && st.messages[0].uncertain);
    ack.msg_id = "accepted";
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.outbox.len == 0 && st.outbox_dirty && !st.messages[0].uncertain && st.messages[0].msg_id[..] == "accepted");
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.messages.len == 1);
    assert(chat_state::publish_message(st, ws, "peer", 1, message::MSG_TEXT, "{\"content\":\"second\"}"));
    assert(st.outbox.len == 1);
    ack.client_uid = st.outbox[0].client_uid;
    ack.code = 12005;
    ack.msg_id.clear();
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.outbox.len == 0 && st.messages[1].rejected && !st.messages[1].uncertain);
    for i in 64 {
        assert(chat_state::track_text(st, str("full-", i), "peer", 1, "{}", i));
    }
    assert(!chat_state::track_text(st, "overflow", "peer", 1, "{}", 65));
    assert(chat_state::track_text(st, "full-1", "peer", 1, "{}", 1));
    assert(!chat_state::track_text(st, "full-1", "other", 1, "{}", 1));
    assert(st.outbox.len == 64);
}
