// Cold-start validation and the acknowledged mirror of session.json.
namespace mobile_recovery;

import std;
import src.application.chat_state;
import src.domain.retry;
import src.infrastructure.api_client;
import src.infrastructure.async_net;
import src.infrastructure.preferences;
import src.infrastructure.ws_client;

const IGNORED: i32 = 0;
const WAITING: i32 = 1;
const RESTORED: i32 = 2;
const REJECTED: i32 = 3;

struct Recovery {
    saved: preferences::SavedSession = preferences::SavedSession { .. },
    active: bool = false,
    auth_seq: i64 = 0,
    request: i64 = 0,
    deadline_ms: i64 = 0,
    due_ms: i64 = 0,
    delay_ms: i64 = 0,
}

struct Store {
    saved: preferences::SavedSession = preferences::SavedSession { .. },
    needs_clear: bool = false,
    clearing: bool = false,
    due_ms: i64 = 0,
    delay_ms: i64 = 0,
}

fn begin(r: Recovery&, saved: const preferences::SavedSession&, auth_seq: i64) -> bool {
    r = Recovery { .. };
    if saved.server_url.len == 0 || saved.server_url.len > 256 || chat_state::is_previous_gateway(saved.server_url[..]) ||
       saved.app_key.len == 0 || saved.user_id.len == 0 || saved.authorization.len == 0 || saved.kchat_token.len == 0 {
        return false;
    }
    r.saved = saved;
    r.active = true;
    r.auth_seq = auth_seq;
    return true;
}

fn eligible(active: bool, same_login: bool, signed_in: bool, manual: bool) -> bool
    ensures exact: result == (active && same_login && !signed_in && !manual)
    ensures no_override: !(signed_in || manual) || !result
{
    return active && same_login && !signed_in && !manual;
}

fn current(r: const Recovery&, st: const chat_state::KChatState&, auth_seq: i64) -> bool {
    return eligible(r.active, r.auth_seq == auth_seq, st.session.active || st.demo,
        st.device_form || st.wallet_pending || st.auth_start_pending);
}

fn accepts(session: i64, reply_session: i64, pending: i64, reply: i64, same_owner: bool, complete: bool) -> bool
    ensures exact: result == (session == reply_session && pending > 0 && pending == reply && same_owner && complete)
    ensures no_stale: !result || (same_owner && session == reply_session && pending == reply)
{
    return session == reply_session && pending > 0 && pending == reply && same_owner && complete;
}

fn backoff(r: Recovery&, now: i64) {
    r.request = 0;
    r.delay_ms = retry::retry_delay_ms(r.delay_ms);
    r.due_ms = retry::after_ms(now, r.delay_ms);
}

fn retry_now(r: Recovery&) {
    if r.active && r.request == 0 { r.due_ms = 0; }
}

fn pump(r: Recovery&, st: const chat_state::KChatState&, w: async_net::Worker&, now: i64) {
    if !r.active { return; }
    if !current(r, st, w.auth_seq) { r = Recovery { .. }; return; }
    if r.request > 0 {
        if now >= r.deadline_ms { backoff(r, now); }
        return;
    }
    if now < r.due_ms { return; }
    if !async_net::request_restore_session(w, r.saved.server_url[..], r.saved.app_key[..], r.saved.user_id[..],
        r.saved.authorization[..], r.saved.kchat_token[..]) { backoff(r, now); return; }
    r.request = w.restore_seq;
    r.deadline_ms = retry::after_ms(now, 30000);
}

fn receive(r: Recovery&, store: Store&, st: chat_state::KChatState&, ws: ws_client::WsClient&,
           auth_seq: i64, resp: const async_net::NetResp&, now: i64) -> i32 {
    if resp.kind != async_net::RESP_RESTORE_SESSION || !current(r, st, auth_seq) ||
       !accepts(r.auth_seq, resp.auth_seq, r.request, resp.seq,
           r.saved.server_url[..] == resp.server_url[..] && r.saved.user_id[..] == resp.arg1[..], resp.done) {
        return IGNORED;
    }
    if !resp.ok && !resp.flag_a { backoff(r, now); return WAITING; }
    // session.json was read successfully. Its contents remain authoritative
    // until a replacement or deletion actually reaches disk.
    store = Store { saved:r.saved, needs_clear:true, .. };
    r = Recovery { .. };
    if !resp.ok { return REJECTED; }

    var auth = api_client::AuthResult { user_id:store.saved.user_id, nickname:store.saved.nickname,
        avatar:store.saved.avatar, address:store.saved.wallet_address, authorization:store.saved.authorization,
        kchat_token:store.saved.kchat_token, .. };
    if resp.user.user_id[..] == auth.user_id[..] {
        if resp.user.nickname.len > 0 { auth.nickname = resp.user.nickname; }
        if resp.user.avatar.len > 0 { auth.avatar = resp.user.avatar; }
    }
    if st.in_server[..] == chat_state::DEFAULT_SERVER_URL { chat_state::set256(st.in_server, store.saved.server_url[..]); }
    let org = if store.saved.org_id.len > 0 { store.saved.org_id[..] } else { chat_state::DEFAULT_ROUTE };
    st.async_net_enabled = true;
    ws.nonblocking_tx = true;
    chat_state::activate_wallet_session(st, ws, store.saved.server_url[..], org, store.saved.app_key[..],
        store.saved.ws_host[..], auth, resp.arg2[..]);
    return RESTORED;
}

fn same_session(saved: const preferences::SavedSession&, s: const chat_state::Session&) -> bool {
    return s.user_id[..] == saved.user_id[..] && s.server_url[..] == saved.server_url[..] &&
        s.app_key[..] == saved.app_key[..] && s.org_id[..] == saved.org_id[..] &&
        s.authorization[..] == saved.authorization[..] && s.kchat_token[..] == saved.kchat_token[..] &&
        s.nickname[..] == saved.nickname[..] && s.avatar[..] == saved.avatar[..] &&
        s.wallet_address[..] == saved.wallet_address[..] && s.ws_host[..] == saved.ws_host[..];
}

fn should_flush(changed: bool, forced: bool, switched: bool, now: i64, due: i64) -> bool
    ensures exact: result == (changed && (forced || switched || now >= due))
    ensures wait: forced || switched || now >= due || !result
    ensures immediate: !changed || !switched || result
{
    return changed && (forced || switched || now >= due);
}

// Always export the current account on retry. Never replay an old snapshot or
// a pending delete after a successful sign-in to another account.
fn flush(store: Store&, st: const chat_state::KChatState&, dir: const u8[:], now: i64, force: bool = false) -> bool {
    if st.demo { return true; }
    let active = st.session.active;
    let changed = if active { store.delay_ms > 0 || !same_session(store.saved, st.session) } else { store.needs_clear };
    if !should_flush(changed, force, active == store.clearing, now, store.due_ms) { return true; }
    if active == store.clearing { store.delay_ms = 0; }
    store.clearing = !active;
    if active {
        store.needs_clear = true;
        var cur = preferences::SavedSession { .. };
        chat_state::export_session(st, cur);
        if preferences::save_session(dir, cur) {
            store = Store { saved:cur, needs_clear:true, .. };
            return true;
        }
    } else if preferences::clear_session(dir) {
        store = Store { .. };
        return true;
    }
    store.delay_ms = retry::retry_delay_ms(store.delay_ms);
    store.due_ms = retry::after_ms(now, store.delay_ms);
    return false;
}
