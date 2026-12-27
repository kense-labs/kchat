namespace mobile_devices;
import std;
import src.application.chat_state;
import src.infrastructure.api_client;
import src.infrastructure.async_net;

struct Page {
    owner: u8[..128] = "",
    server: u8[..512] = "",
    app: u8[..128] = "",
    current_id: u8[..64] = "",
    target: u8[..64] = "",
    others: bool = false,
    seq: i64 = 0,
    failed: bool = false,
    unconfirmed: bool = false,
    completed: bool = false,
}

fn can_choose(ready: bool, index: i64, count: i64, current_row: bool) -> bool
    ensures allowed: result == (ready && count > 1 && (index == -1 || (index >= 0 && index < count && !current_row)))
    ensures protected: index < 0 || !current_row || !result
{
    return ready && count > 1 && (index == -1 || (index >= 0 && index < count && !current_row));
}

fn accepts(pending: i64, reply: i64, same: bool) -> bool
    ensures exact: result == (pending > 0 && pending == reply && same)
{
    return pending > 0 && pending == reply && same;
}

fn confirmed(ack: bool, valid_list: bool, all: bool, count: i64, found: bool) -> bool
    ensures exact: result == (ack && valid_list && count > 0 && ((all && count == 1) || (!all && !found)))
{
    if !ack || !valid_list || count <= 0 { return false; }
    if all { return count == 1; }
    return !found;
}

fn current(p: const Page&, st: const chat_state::KChatState&) -> bool {
    return st.session.active && !st.demo && p.owner.len > 0 && p.owner[..] == st.session.user_id[..] &&
        p.app[..] == st.session.app_key[..] && p.server[..] == st.session.server_url[..];
}

fn current_index(rows: const api_client::SessionItem[:]) -> i64 {
    var index: i64 = -1;
    for i in rows.len {
        if rows[i].session_id.len == 0 { return -1; }
        if rows[i].is_current {
            if index >= 0 { return -1; }
            index = i;
        }
    }
    return index;
}

fn has_other(rows: const api_client::SessionItem[:], id: const u8[:]) -> bool {
    for row in rows {
        if !row.is_current && row.session_id[..] == id { return true; }
    }
    return false;
}

fn ready(p: const Page&, st: const chat_state::KChatState&) -> bool {
    if !current(p,st) || p.seq != 0 || p.failed || p.current_id.len == 0 { return false; }
    let i = current_index(st.sessions[..]);
    return i >= 0 && st.sessions[i].session_id[..] == p.current_id[..];
}

fn choose(p: Page&, st: const chat_state::KChatState&, index: i64) -> bool {
    let here = index >= 0 && index < st.sessions.len && (st.sessions[index].is_current ||
        st.sessions[index].session_id[..] == p.current_id[..]);
    if !can_choose(ready(p,st),index,st.sessions.len,here) { return false; }
    p.others = index == -1;
    p.target.clear();
    if index >= 0 { p.target = st.sessions[index].session_id; }
    return true;
}

fn cancel(p: Page&) {
    if p.seq != 0 { return; }
    p.target.clear();
    p.others = false;
}

fn request(p: Page&, st: chat_state::KChatState&, worker: async_net::Worker&, submit: bool) {
    if submit {
        if !ready(p,st) || st.sessions.len <= 1 || (!p.others &&
            (p.target[..] == p.current_id[..] || !has_other(st.sessions[..],p.target[..]))) { return; }
    } else {
        if current(p,st) && p.seq != 0 { return; }
        p = Page { owner: st.session.user_id, server: st.session.server_url, app: st.session.app_key, .. };
        st.sessions.clear();
        if !current(p,st) { return; }
    }
    p.completed = false;
    p.unconfirmed = false;
    if async_net::request_sessions(worker,p.server[..],p.app[..],st.session.authorization[..],p.target[..],p.others) {
        p.seq = worker.sessions_seq;
    } else {
        p.failed = true;
        cancel(p);
    }
}

fn receive(p: Page&, st: chat_state::KChatState&, staged: api_client::SessionItem[>..]&, r: const async_net::NetResp&) {
    if !accepts(p.seq,r.seq,r.kind == async_net::RESP_SESSION_ITEM && current(p,st)) { return; }
    if !r.done { staged.push(r.session); return; }
    let i = current_index(staged[..]);
    let valid = r.ok && i >= 0 && (p.current_id.len == 0 || staged[i].session_id[..] == p.current_id[..]);
    let changing = p.others || p.target.len > 0;
    p.completed = changing && confirmed(r.flag_a,valid,p.others,staged.len,has_other(staged[..],p.target[..]));
    p.unconfirmed = changing && !p.completed;
    p.failed = !valid;
    p.seq = 0;
    st.sessions.clear();
    if valid {
        p.current_id = staged[i].session_id;
        st.sessions.append(staged[..]);
    }
    staged.clear();
    cancel(p);
}
