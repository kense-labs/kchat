namespace mobile_group_edit;
import std;
import src.application.chat_state;
import src.infrastructure.async_net;

struct Editor {
    owner: u8[..128] = "",
    group: u8[..128] = "",
    generation: i64 = 0,
    notice: bool = false,
    original: u8[..512] = "",
    draft: u8[..2048] = "",
    seq: i64 = 0,
    overflow: bool = false,
    failed: bool = false,
    follow: bool = false,
    scroll: i32 = 0,
}

fn allowed(notice: bool, role: i32, member: bool) -> bool
    ensures exact: result == (member && (!notice || role == 1 || role == 2))
{
    return member && (!notice || (role >= 1 && role <= 2));
}

fn fits(notice: bool, size: i64) -> bool
    ensures alias: notice || result == (size >= 0 && size <= 48)
    ensures announcement: !notice || result == (size >= 0 && size <= 512)
{
    if size < 0 { return false; }
    if notice { return size <= 512; }
    return size <= 48;
}

fn may_save(permitted: bool, unchanged_remote: bool, changed: bool, valid: bool, pending: i64) -> bool
    ensures exact: result == (permitted && unchanged_remote && changed && valid && pending == 0)
{
    return pending == 0 && permitted && unchanged_remote && changed && valid;
}

fn accepts(seq: i64, reply: i64, context: bool, group: bool, kind: bool) -> bool
    ensures exact: result == (seq > 0 && seq == reply && context && group && kind)
{
    return seq > 0 && seq == reply && context && group && kind;
}

fn member_index(st: const chat_state::KChatState&) -> i64 {
    for i in st.group_members.len {
        if st.group_members[i].user_id[..] == st.session.user_id[..] { return i; }
    }
    return -1;
}

fn current(e: const Editor&, st: const chat_state::KChatState&, generation: i64) -> bool {
    return st.session.active && st.has_active_conv && st.active_ch_type == 2 && e.generation == generation &&
        e.owner.len > 0 && e.owner[..] == st.session.user_id[..] && e.group.len > 0 && e.group[..] == st.active_target[..];
}

fn saved(st: const chat_state::KChatState&, notice: bool) -> const u8[:] {
    if notice { return st.group_announce[..]; }
    return chat_state::group_member_alias(st,st.session.user_id[..]);
}

fn begin(e: Editor&, st: const chat_state::KChatState&, notice: bool, generation: i64) -> bool {
    if e.seq != 0 { return false; }
    var next = Editor { owner:st.session.user_id, group:st.active_target, notice:notice, generation:generation, .. };
    if !current(next,st,generation) || member_index(st) < 0 { return false; }
    next.original.append(saved(st,notice));
    next.draft.append(next.original[..]);
    e = next;
    return true;
}

fn insert(e: Editor&, text: const u8[:]) {
    if text.len == 0 || e.seq != 0 { return; }
    e.follow = true;
    e.failed = false;
    if text.len > 2048-e.draft.len { e.overflow = true; return; }
    e.draft.append(text);
}

fn valid(e: const Editor&, value: const u8[:]) -> bool {
    if e.overflow || !fits(e.notice,value.len) { return false; }
    for b in value {
        if b < 32 && !(e.notice && (b == 10 || b == 13 || b == 9)) { return false; }
    }
    return true;
}

fn can_save(e: const Editor&, st: const chat_state::KChatState&, text: const u8[:]) -> bool {
    let value = trim(text);
    return may_save(allowed(e.notice,st.group_role,member_index(st) >= 0),saved(st,e.notice) == e.original[..],
        value != e.original[..],valid(e,value),e.seq);
}

fn apply(e: const Editor&, st: chat_state::KChatState&) {
    let value = trim(e.draft[..]);
    if e.notice {
        chat_state::set512(st.group_announce,value);
        st.in_announcement = st.group_announce;
    } else {
        let i = member_index(st);
        if i >= 0 { chat_state::set128(st.group_members[i].display_name,value); }
    }
    if !st.demo { st.async_group_sync_target = e.group; }
}

fn receive(e: Editor&, st: chat_state::KChatState&, generation: i64, r: const async_net::NetResp&) -> bool {
    if r.kind != async_net::RESP_GROUP_EDIT || !accepts(e.seq,r.seq,current(e,st,generation),
        r.arg1[..] == e.group[..],r.flag_a == e.notice) { return false; }
    e.seq = 0;
    e.failed = !r.ok;
    if r.ok { apply(e,st); }
    return r.ok;
}
