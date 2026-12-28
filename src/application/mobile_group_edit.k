namespace mobile_group_edit;
import std;
import src.application.chat_state;
import src.infrastructure.async_net;

const GROUP_ALIAS: i32 = async_net::REQ_GROUP_ALIAS;
const GROUP_NOTICE: i32 = async_net::REQ_GROUP_NOTICE;
const GROUP_TITLE: i32 = async_net::REQ_GROUP_TITLE;
const GROUP_MUTE: i32 = async_net::REQ_GROUP_MUTE;

struct Editor {
    owner: u8[..128] = "",
    group: u8[..128] = "",
    generation: i64 = 0,
    kind: i32 = 0,
    original: u8[..512] = "",
    draft: u8[..2048] = "",
    seq: i64 = 0,
    overflow: bool = false,
    failed: bool = false,
    follow: bool = false,
    scroll: i32 = 0,
}

fn allowed(kind: i32, role: i32, member: bool) -> bool
    ensures alias: kind != GROUP_ALIAS || result == member
    ensures managed: kind < GROUP_NOTICE || kind > GROUP_MUTE || result == (member && (role == 1 || role == 2))
    ensures known: !result || (kind >= GROUP_ALIAS && kind <= GROUP_MUTE)
{
    if kind == GROUP_ALIAS { return member; }
    return member && kind >= GROUP_NOTICE && kind <= GROUP_MUTE && role >= 1 && role <= 2;
}

fn fits(kind: i32, size: i64) -> bool
    ensures alias: kind != GROUP_ALIAS || result == (size >= 0 && size <= 48)
    ensures announcement: kind != GROUP_NOTICE || result == (size >= 0 && size <= 512)
    ensures title: kind != GROUP_TITLE || result == (size > 0 && size <= 64)
    ensures mute: kind != GROUP_MUTE || result == (size == 1)
    ensures known: !result || (kind >= GROUP_ALIAS && kind <= GROUP_MUTE)
{
    if kind == GROUP_TITLE { return size >= 1 && size <= 64; }
    if kind == GROUP_MUTE { return size == 1; }
    if kind == GROUP_NOTICE { return size >= 0 && size <= 512; }
    return kind == GROUP_ALIAS && size >= 0 && size <= 48;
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

fn saved(st: const chat_state::KChatState&, kind: i32) -> const u8[:] {
    if kind == GROUP_TITLE { return st.active_title[..]; }
    if kind == GROUP_MUTE { return if st.group_silent { "1" } else { "0" }; }
    if kind == GROUP_NOTICE { return st.group_announce[..]; }
    return chat_state::group_member_alias(st,st.session.user_id[..]);
}

fn begin(e: Editor&, st: const chat_state::KChatState&, kind: i32, generation: i64) -> bool {
    if e.seq != 0 { return false; }
    var next = Editor { owner:st.session.user_id, group:st.active_target, kind:kind, generation:generation, .. };
    if !current(next,st,generation) || member_index(st) < 0 { return false; }
    if kind != GROUP_NOTICE && !allowed(kind,st.group_role,true) { return false; }
    next.original.append(saved(st,kind));
    if kind == GROUP_MUTE { next.draft.append(if st.group_silent { "0" } else { "1" }); }
    else { next.draft.append(next.original[..]); }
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
    if e.overflow || !fits(e.kind,value.len) { return false; }
    if e.kind == GROUP_MUTE { return value == "0" || value == "1"; }
    for b in value {
        if b < 32 && !(e.kind == GROUP_NOTICE && (b == 10 || b == 13 || b == 9)) { return false; }
    }
    return true;
}

fn can_save(e: const Editor&, st: const chat_state::KChatState&, text: const u8[:]) -> bool {
    let value = trim(text);
    return may_save(allowed(e.kind,st.group_role,member_index(st) >= 0),saved(st,e.kind) == e.original[..],
        value != e.original[..],valid(e,value),e.seq);
}

fn set_title(st: chat_state::KChatState&, group: const u8[:], name: const u8[:]) {
    if st.has_active_conv && st.active_ch_type == 2 && st.active_target[..] == group { chat_state::set128(st.active_title,name); }
    let gi = chat_state::group_index(st,group);
    if gi >= 0 { chat_state::set128(st.groups[gi].group_name,name); }
    for i in st.conversations.len {
        if st.conversations[i].channel_type == 2 && st.conversations[i].target_id[..] == group {
            chat_state::set128(st.conversations[i].title,name);
        }
    }
}

fn apply(e: const Editor&, st: chat_state::KChatState&) {
    let value = trim(e.draft[..]);
    if e.kind == GROUP_TITLE {
        set_title(st,e.group[..],value);
    } else if e.kind == GROUP_MUTE {
        st.group_silent = value == "1";
        let gi = chat_state::group_index(st,e.group[..]);
        if gi >= 0 { st.groups[gi].is_mute = st.group_silent; }
    } else if e.kind == GROUP_NOTICE {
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
        r.arg1[..] == e.group[..],r.int_a == e.kind) { return false; }
    e.seq = 0;
    e.failed = !r.ok;
    if r.ok { apply(e,st); }
    return r.ok;
}
