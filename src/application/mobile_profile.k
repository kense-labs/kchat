namespace mobile_profile;

import std;
import src.domain.message;
import src.application.chat_state;
import src.infrastructure.async_net;

struct NicknameChange {
    owner: u8[..128] = "",
    original: u8[..128] = "",
    draft: u8[..128] = "",
    auth_seq: i64 = 0,
    seq: i64 = 0,
}

fn valid_size(size_bytes: i64) -> bool
    ensures exact: result == (size_bytes > 0 && size_bytes <= 64)
{
    return size_bytes > 0 && size_bytes <= 64;
}

fn accepts(pending: i64, reply: i64, active: bool, same_user: bool, same_login: bool) -> bool
    ensures exact: result == (pending > 0 && pending == reply && active && same_user && same_login)
    ensures no_stale: (same_login && same_user) || !result
{
    return pending > 0 && pending == reply && active && same_user && same_login;
}

fn current(change: const NicknameChange&, st: const chat_state::KChatState&, generation: i64) -> bool {
    return st.session.active && change.auth_seq == generation && change.owner.len > 0 &&
        change.owner[..] == st.session.user_id[..];
}

fn submit(change: NicknameChange&, st: chat_state::KChatState&, w: async_net::Worker&) {
    if !st.session.active || change.seq != 0 || st.session.user_id.len == 0 { return; }
    let name = trim(st.in_nick[..]);
    if !valid_size(name.len) {
        chat_state::notify_toast(st,message::tr(st.zh,"Use 1–64 bytes for your nickname","请输入 1 至 64 字节的昵称"));
        return;
    }
    if st.demo {
        chat_state::set128(st.session.nickname,name);
        st.in_nick = st.session.nickname;
        return;
    }
    if !async_net::request_nickname(w,chat_state::make_api(st),name) {
        chat_state::notify_toast(st,message::tr(st.zh,"Could not save nickname. Retry.","昵称保存失败，请重试"));
        return;
    }
    change = NicknameChange { owner:st.session.user_id,original:st.session.nickname,draft:st.in_nick,
        auth_seq:w.auth_seq,seq:w.nickname_seq,.. };
}

fn receive(change: NicknameChange&, st: chat_state::KChatState&, generation: i64, reply: const async_net::NetResp&) -> bool {
    if reply.kind != async_net::RESP_NICKNAME || !reply.done || !accepts(change.seq,reply.seq,st.session.active,
        change.owner[..] == st.session.user_id[..],reply.auth_seq == generation && change.auth_seq == generation) { return false; }
    let pending = change;
    change = NicknameChange { .. };
    if !reply.ok || pending.original[..] != st.session.nickname[..] {
        chat_state::notify_toast(st,message::tr(st.zh,"Nickname not confirmed. Retry.","未确认昵称更新，请重试"));
        return false;
    }
    chat_state::set128(st.session.nickname,trim(pending.draft[..]));
    // Preserve edits made after the request was submitted.
    if st.in_nick[..] == pending.draft[..] { st.in_nick = st.session.nickname; }
    chat_state::notify_toast(st,message::tr(st.zh,"Nickname saved","昵称已更新"));
    return true;
}
