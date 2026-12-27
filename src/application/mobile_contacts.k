namespace mobile_contacts;
import std;
import src.application.chat_state;
import src.domain.message;
import src.infrastructure.api_client;
import src.infrastructure.async_net;

struct Change {
    owner: u8[..128] = "",
    server: u8[..512] = "",
    app: u8[..128] = "",
    target: u8[..128] = "",
    name: u8[..128] = "",
    greeting: u8[..128] = "",
    kind: i32 = 0,
    seq: i64 = 0,
}

// Keep the contract independent of imported constants (unsupported in builtin contracts).
// The dispatch below and the tests bind these operation codes to the network protocol.
fn permitted(kind: i32, pending: bool, outgoing: bool, friends: bool, blocked: bool) -> bool
    ensures cancel: kind != 26 || result == (pending && outgoing)
    ensures decide: (kind != 27 && kind != 28) || result == (pending && !outgoing)
    ensures apply: kind != 25 || result == (!friends && !pending && !blocked)
    ensures remove: kind != 29 || result == friends
    ensures block_user: kind != 30 || result == !blocked
    ensures unblock: kind != 31 || result == blocked
    ensures known: !result || (kind >= 25 && kind <= 31)
{
    if kind == 26 { return pending && outgoing; }
    if kind == 27 || kind == 28 { return pending && !outgoing; }
    if kind == 25 { return !friends && !pending && !blocked; }
    if kind == 29 { return friends; }
    if kind == 30 { return !blocked; }
    if kind == 31 { return blocked; }
    return false;
}

fn accepts(seq: i64, reply: i64, same_account: bool, same_target: bool, same_kind: bool) -> bool
    ensures exact: result == (seq > 0 && seq == reply && same_account && same_target && same_kind)
{
    return seq > 0 && seq == reply && same_account && same_target && same_kind;
}

fn current(c: const Change&, st: const chat_state::KChatState&) -> bool {
    return st.session.active && c.owner.len > 0 && c.owner[..] == st.session.user_id[..] &&
        c.server[..] == st.session.server_url[..] && c.app[..] == st.session.app_key[..];
}

fn available(st: const chat_state::KChatState&, kind: i32, uid: const u8[:]) -> bool {
    if !st.session.active || uid.len == 0 || uid.len > 128 || uid == st.session.user_id[..] { return false; }
    let i = chat_state::request_index(st,uid);
    return permitted(kind,i >= 0,i >= 0 && st.requests[i].outgoing,chat_state::friend_index(st,uid) >= 0,
        chat_state::is_blocked_user(st,uid));
}

fn select(c: Change&, st: const chat_state::KChatState&, kind: i32, uid: const u8[:], name: const u8[:], greeting: const u8[:] = "") -> bool {
    if c.seq != 0 || !available(st,kind,uid) || greeting.len > 128 { return false; }
    c = Change { owner:st.session.user_id, server:st.session.server_url, app:st.session.app_key, kind:kind, .. };
    c.target.append(uid);
    chat_state::set128(c.name,if name.len > 0 { name } else { uid });
    c.greeting.append(greeting);
    return true;
}

fn discard(c: Change&) {
    if c.seq == 0 { c = Change { .. }; }
}

fn remove_row(rows: api_client::UserItem[>..]&, i: i64) {
    if i < 0 || i >= rows.len { return; }
    for j in i+1..rows.len { rows[j-1] = rows[j]; }
    rows.pop();
}

fn finish(c: Change&, st: chat_state::KChatState&, ok: bool) {
    let k = c.kind;
    let uid = c.target;
    if !st.demo {
        if k == async_net::REQ_USER_BLOCK || k == async_net::REQ_USER_UNBLOCK { st.async_blocked_pending = true; }
        else { st.async_contacts_pending = true; }
    }
    if !ok {
        chat_state::notify_toast(st,message::tr(st.zh,"Could not confirm. Try again.","操作未确认，请刷新后重试"));
        c = Change { .. };
        return;
    }
    let ri = chat_state::request_index(st,uid[..]);
    let fi = chat_state::friend_index(st,uid[..]);
    var user = api_client::UserItem { user_id:uid, nickname:c.name, .. };
    if k == async_net::REQ_FRIEND_APPLY {
        if ri < 0 && fi < 0 { user.outgoing = true; user.greeting = c.greeting; st.requests.push(user); }
    } else if k == async_net::REQ_FRIEND_REMOVE {
        remove_row(st.friends,fi);
        st.online_sub_dirty = true;
    } else if k == async_net::REQ_USER_BLOCK {
        if !chat_state::is_blocked_user(st,uid[..]) {
            if fi >= 0 { user = st.friends[fi]; }
            st.blocked_users.push(user);
        }
    } else if k == async_net::REQ_USER_UNBLOCK {
        for i in st.blocked_users.len {
            if st.blocked_users[i].user_id[..] == uid[..] { remove_row(st.blocked_users,i); break; }
        }
    } else if ri >= 0 && st.requests[ri].outgoing == (k == async_net::REQ_FRIEND_CANCEL) {
        if k == async_net::REQ_FRIEND_ACCEPT && fi < 0 {
            st.friends.push(st.requests[ri]);
            st.online_sub_dirty = true;
        }
        remove_row(st.requests,ri);
    }
    let label = if k == async_net::REQ_FRIEND_APPLY { message::tr(st.zh,"Request sent","已发送好友申请") }
        else if k == async_net::REQ_FRIEND_CANCEL { message::tr(st.zh,"Request withdrawn","已撤回好友申请") }
        else if k == async_net::REQ_FRIEND_ACCEPT { message::tr(st.zh,"Friend added","已添加好友") }
        else if k == async_net::REQ_FRIEND_DECLINE { message::tr(st.zh,"Request declined","已拒绝好友申请") }
        else if k == async_net::REQ_FRIEND_REMOVE { message::tr(st.zh,"Contact removed","已删除好友") }
        else if k == async_net::REQ_USER_BLOCK { message::tr(st.zh,"Blocked","已加入黑名单") }
        else { message::tr(st.zh,"Unblocked","已移出黑名单") };
    chat_state::notify_toast(st,label);
    c = Change { .. };
}

fn submit(c: Change&, st: chat_state::KChatState&, w: async_net::Worker&) {
    if c.seq != 0 { return; }
    if !current(c,st) || !available(st,c.kind,c.target[..]) {
        discard(c);
        chat_state::notify_toast(st,message::tr(st.zh,"Contact changed","联系人状态已变化"));
        return;
    }
    if st.demo { finish(c,st,true); return; }
    if !async_net::request_contact_change(w,c.server[..],c.app[..],st.session.authorization[..],c.kind,c.target[..],c.greeting[..]) {
        finish(c,st,false);
        return;
    }
    c.seq = w.contact_change_seq;
}

fn receive(c: Change&, st: chat_state::KChatState&, r: const async_net::NetResp&) -> bool {
    if !accepts(c.seq,r.seq,current(c,st),r.arg1[..] == c.target[..],
        r.done && r.kind == async_net::RESP_CONTACT_CHANGE && r.int_a == c.kind) { return false; }
    finish(c,st,r.ok);
    return true;
}
