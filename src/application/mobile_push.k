namespace mobile_push;

import std;
import src.domain.push_registration;
import src.domain.retry;
import src.application.chat_state;
import src.infrastructure.async_net;
import src.infrastructure.push_host;

fn sync_alert(dir: const u8[:], sound: bool, quiet: bool, mention_only: bool) -> bool {
    let alert = push_host::save_alert(dir, sound, quiet);
    let mentions = push_host::save_mention_only(dir, mention_only);
    return alert && mentions;
}

fn retire(reg: push_registration::Registration&, dir: const u8[:]) {
    if reg.available || push_host::flag(dir, "available") || push_host::flag(dir, "bound") {
        let _ = push_host::reset(dir);
    }
    reg = push_registration::Registration { .. };
}

fn toggle(reg: push_registration::Registration&, dir: const u8[:]) -> bool {
    if !reg.available || reg.owner.len != 64 { return false; }
    if reg.enabled {
        if !push_host::reset(dir) { return false; }
        reg.needs_delete = true;
    } else if !push_host::opt_in(dir, reg.owner[..]) { return false; }
    reg.enabled = !reg.enabled;
    reg.bound = false;
    reg.registration_id.clear();
    reg.poll_ms = 0;
    reg.delay_ms = 0;
    reg.request = 0;
    reg.token.clear();
    reg.pending.clear();
    return true;
}

fn backoff(reg: push_registration::Registration&, now: i64) {
    reg.delay_ms = retry::retry_delay_ms(reg.delay_ms);
    reg.poll_ms = retry::after_ms(now, reg.delay_ms);
    reg.status = "error";
    reg.request = 0;
    reg.pending.clear();
}

fn pump(reg: push_registration::Registration&, dir: const u8[:], st: const chat_state::KChatState&,
        worker: async_net::Worker&, now: i64) {
    if st.demo || dir.len == 0 { return; }
    if !st.session.active {
        if reg.available { retire(reg, dir); }
        return;
    }
    if !reg.available {
        if now < reg.poll_ms { return; }
        if !push_host::flag(dir, "available") { reg.poll_ms = retry::after_ms(now, 30000); return; }
        reg.available = true;
    }
    let owner = chat_state::outbox_scope(st);
    if owner.len != 64 { retire(reg, dir); return; }
    // Session or account changes must invalidate the previous binding even
    // when the normal token polling deadline has not arrived.
    if reg.owner[..] != owner[..] || reg.session != worker.auth_seq {
        reg = push_registration::Registration { available: true, owner: owner, session: worker.auth_seq, .. };
        reg.enabled = push_host::consented(dir, owner[..]);
        if !reg.enabled {
            if push_host::flag(dir, "consent") || push_host::flag(dir, "bound") { let _ = push_host::reset(dir); }
        } else {
            reg.needs_delete = push_host::flag(dir, "bound");
            if !push_host::clear_binding(dir) { backoff(reg, now); return; }
        }
    }
    if now < reg.poll_ms && !(reg.bound && st.notify_dnd) { return; }
    reg.poll_ms = retry::after_ms(now, 3000);
    if reg.request > 0 {
        if now >= reg.deadline_ms { backoff(reg, now); }
        return;
    }
    var bytes: u8[>..] = [];
    if reg.enabled {
        reg.status = "pending";
        if push_host::read(dir, "status", 32, bytes) {
            reg.status.clear(); reg.status.append(bytes[..]);
        }
    }
    bytes.clear();
    if reg.enabled && reg.status[..] == "ready" {
        let _ = push_host::read(dir, "token", 4096, bytes);
    }
    let send = push_registration::may_bind(st.session.active, reg.enabled, reg.status[..] == "ready",
        st.notify_dnd, bytes.len);
    if send && reg.bound && reg.token[..] == bytes[..] && push_host::flag(dir, "bound") &&
       push_host::matches_registration(dir, owner[..], bytes[..], reg.registration_id[..]) { return; }
    if reg.bound {
        reg.bound = false;
        reg.registration_id.clear();
        reg.token.clear();
        reg.needs_delete = true;
        if !push_host::clear_binding(dir) { backoff(reg, now); return; }
    }
    if !send {
        if !reg.needs_delete { return; }
        bytes.clear();
    }
    if !async_net::request_push_token(worker, st.session.server_url[..], st.session.app_key[..],
        st.session.authorization[..], dir, reg.owner[..], bytes[..]) { backoff(reg, now); return; }
    reg.request = worker.push_seq;
    reg.pending.clear();
    reg.pending.append(bytes[..]);
    reg.deadline_ms = retry::after_ms(now, 20000);
    if send { reg.needs_delete = true; }
}

fn receive(reg: push_registration::Registration&, dir: const u8[:], st: const chat_state::KChatState&,
           auth_seq: i64, resp: const async_net::NetResp&, now: i64) {
    if resp.kind != async_net::RESP_PUSH_TOKEN || !resp.done || reg.session != auth_seq ||
       !push_registration::current_reply(st.session.active, auth_seq, resp.auth_seq, reg.request, resp.seq) { return; }
    let owner = chat_state::outbox_scope(st);
    if owner.len != 64 || reg.owner[..] != owner[..] { return; }
    reg.request = 0;
    if !resp.ok { backoff(reg, now); return; }
    reg.poll_ms = 0;
    if reg.pending.len == 0 {
        reg.delay_ms = 0;
        reg.bound = false;
        reg.registration_id.clear();
        reg.needs_delete = false;
        reg.token.clear();
        return;
    }
    if reg.enabled && !st.notify_dnd {
        if !push_host::bind(dir, owner[..], reg.pending[..], resp.registration_id[..]) {
            backoff(reg, now);
            return;
        }
        reg.registration_id = resp.registration_id;
        reg.token = reg.pending;
        reg.bound = true;
        reg.needs_delete = false;
    }
    reg.delay_ms = 0;
    reg.pending.clear();
}
