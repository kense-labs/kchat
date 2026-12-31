namespace settings_delivery;

import std;
import src.application.chat_state;
import src.domain.settings_sync;
import src.domain.retry;
import src.domain.message;
import src.infrastructure.async_net;

fn retry(st: chat_state::KChatState&, now_ms: i64) {
    let delay = retry::retry_delay_ms(st.settings_request.delay_ms);
    if st.settings_request.delay_ms == 0 && st.settings_sync_dirty {
        chat_state::notify_toast(st, message::tr(st.zh, "Settings sync failed. Retrying…", "设置同步失败，将自动重试"));
    }
    st.settings_request = settings_sync::Pending {
        retry_ms: retry::after_ms(now_ms, delay), delay_ms: delay, ..
    };
}

// Keep local changes authoritative until the exact submitted payload is
// acknowledged. Refresh requests may coalesce while a write is pending.
fn pump(st: chat_state::KChatState&, worker: async_net::Worker&, now_ms: i64) {
    if !st.session.active || st.demo { return; }
    if st.settings_request.seq > 0 {
        if now_ms >= st.settings_request.deadline_ms { retry(st, now_ms); }
        return;
    }
    let push = st.settings_sync_dirty;
    if (!push && !st.async_settings_pull_pending) || now_ms < st.settings_request.retry_ms { return; }
    var payload: u8[>..] = [];
    if push { chat_state::build_settings_payload(st, payload); }
    let sent = if push {
        payload.len <= 512 && async_net::request_sync_settings(worker, st.session.server_url[..],
            st.session.app_key[..], st.session.authorization[..], payload[..])
    } else {
        async_net::request_settings_pull(worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..])
    };
    if !sent { retry(st, now_ms); return; }
    st.settings_request.seq = worker.settings_seq;
    st.settings_request.auth_seq = worker.auth_seq;
    st.settings_request.push = push;
    st.settings_request.snapshot.clear();
    st.settings_request.snapshot.append(payload[..]);
    st.settings_request.deadline_ms = retry::after_ms(now_ms, 20000);
}

// Only a successful, current pull updates the caller's saved preferences.
fn receive(st: chat_state::KChatState&, worker: const async_net::Worker&,
           reply: const async_net::NetResp&, now_ms: i64) -> bool {
    let pending = st.settings_request;
    let expected = if pending.push { async_net::RESP_SYNC_SETTINGS } else { async_net::RESP_SETTINGS_PULL };
    if !settings_sync::matches(st.session.active && !st.demo, worker.auth_seq, pending.auth_seq, reply.auth_seq,
                              pending.seq, reply.seq, reply.kind == expected && reply.done) { return false; }
    var applied = false;
    if pending.push {
        var current: u8[>..] = [];
        chat_state::build_settings_payload(st, current);
        st.settings_sync_dirty = settings_sync::needs_push(reply.ok, pending.snapshot[..] == current[..]);
        if !reply.ok { retry(st, now_ms); return false; }
    } else if !st.settings_sync_dirty {
        if !settings_sync::can_apply_pull(reply.ok, st.settings_sync_dirty) ||
           !chat_state::try_apply_settings_pull(st, reply.text[..]) { retry(st, now_ms); return false; }
        applied = true;
    }
    st.async_settings_pull_pending = false;
    st.settings_request = settings_sync::Pending { .. };
    return applied;
}
