namespace mobile_mentions;

import std;
import src.domain.protocol;
import src.infrastructure.ws_client;
import src.application.chat_state;

struct Candidate {
    uid: u8[..128] = "",
    name: u8[..128] = "",
    nick: u8[..128] = "",
    alias: u8[..128] = "",
}

struct Picker {
    owner: u8[..128] = "",
    group: u8[..128] = "",
    start: i64 = -1,
    generation: i64 = -1,
    query: u8[..128] = "",
    rows: Candidate[>..] = [],
}

fn eligible(active: bool, group: bool, editing: bool, focused: bool, size: i64, marker: bool) -> bool
    ensures exact: result == (active && group && !editing && focused && size > 0 && size <= 2048 && marker)
{
    return active && group && !editing && focused && size > 0 && size <= 2048 && marker;
}

fn may_choose(all: bool, role: i32, known: bool, own: bool) -> bool
    ensures broadcast: !all || result == (role == 1 || role == 2)
    ensures direct: all || result == (known && !own)
{
    if all { return role == 1 || role == 2; }
    return known && !own;
}

fn marker(st: const chat_state::KChatState&) -> bool {
    let n = st.in_composer.len;
    if n == 0 || st.in_composer[n-1] != '@' { return false; }
    if n == 1 { return true; }
    let b = st.in_composer[n-2];
    return !((b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') ||
             b == '_' || b == '.' || b == '-' || b == '+' || b == '@');
}

fn close(p: Picker&) {
    p.rows.clear();
    p.owner.clear();
    p.group.clear();
    p.query.clear();
    p.start = -1;
    p.generation = -1;
}

fn begin(p: Picker&, st: const chat_state::KChatState&, generation: i64) -> bool {
    close(p);
    if !eligible(st.session.active,st.active_ch_type == 2,st.has_editing,st.has_active_conv,st.in_composer.len,marker(st)) { return false; }
    p.owner = st.session.user_id;
    p.group = st.active_target;
    p.start = st.in_composer.len-1;
    p.generation = generation;
    for u in st.group_members {
        if !may_choose(false,0,u.user_id.len > 0,u.user_id[..] == p.owner[..]) { continue; }
        var row = Candidate { uid:u.user_id, nick:u.nickname, alias:u.display_name, .. };
        let remark = chat_state::friend_remark(st,u.user_id[..]);
        let name = if remark.len > 0 { remark } else if u.display_name.len > 0 { u.display_name[..] }
            else if u.nickname.len > 0 { u.nickname[..] } else { u.user_id[..] };
        chat_state::set128(row.name,name);
        p.rows.push(row);
    }
    return true;
}

fn matches(row: const Candidate&, term: const u8[:]) -> bool {
    return chat_state::matches_ci(row.name[..],term) || chat_state::matches_ci(row.uid[..],term) ||
        chat_state::matches_ci(row.nick[..],term) || chat_state::matches_ci(row.alias[..],term);
}

fn choose(p: const Picker&, st: chat_state::KChatState&, generation: i64, index: i64) -> bool {
    if !st.session.active || !st.has_active_conv || st.active_ch_type != 2 || st.has_editing || p.start < 0 ||
       p.generation != generation || p.owner[..] != st.session.user_id[..] || p.group[..] != st.active_target[..] ||
       p.start != st.in_composer.len-1 || !marker(st) { return false; }
    if index == -1 {
        if !may_choose(true,st.group_role,false,false) { return false; }
        if !chat_state::replace_draft(st,p.start,st.in_composer.len,if st.zh { "@所有人 " } else { "@all " }) { return false; }
    } else {
        if index < 0 || index >= p.rows.len { return false; }
        let uid = p.rows[index].uid;
        if !may_choose(false,st.group_role,uid.len > 0,uid[..] == st.session.user_id[..]) { return false; }
        var member: i64 = -1;
        for i in st.group_members.len {
            if st.group_members[i].user_id[..] == uid[..] { member = i; break; }
        }
        if member < 0 { return false; }
        chat_state::reset_cursor(st);
        if !chat_state::insert_mention(st,member,p.start) { return false; }
    }
    st.drafts_dirty = true;
    return true;
}

fn latest(st: const chat_state::KChatState&, direct: bool, read_seq: i64 = -1) -> i64 {
    if !st.has_active_conv || st.active_ch_type != 2 { return -1; }
    for pos in st.messages.len {
        let i = st.messages.len-1-pos;
        let m = st.messages[i];
        if !chat_state::in_current_chat(st,m) || m.is_send || m.is_recalled || m.msg_id.len == 0 || m.context_only { continue; }
        let kind = chat_state::mentions_kind(m.raw_content[..],st.session.user_id[..]);
        if chat_state::mention_candidate(kind,if direct { 2 } else { 1 },true,false,m.msg_seq,read_seq) { return i; }
    }
    return -1;
}

fn is_wallet(value: const u8[:]) -> bool {
    if value.len != 42 || !starts_with(value,"0x") { return false; }
    for c in value[2..] {
        if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')) { return false; }
    }
    return true;
}

fn tick(st: chat_state::KChatState&, ws: ws_client::WsClient&, now: i64) {
    if st.mention_seek.kind == 0 || st.history_busy || st.mention_seek.pages == 0 && st.mention_seek.tag.len == 0 { return; }
    if st.mention_seek.tag.len > 0 {
        if now >= st.mention_seek.deadline {
            st.mention_seek.tag.clear();
            st.mention_seek.pages = 0;
        }
        return;
    }
    if st.mention_seek.before < 0 {
        let idx = latest(st,st.mention_seek.kind == 2,st.mention_seek.read_seq);
        if idx >= 0 {
            let mid = st.messages[idx].msg_id;
            chat_state::stop_mention_seek(st,false);
            chat_state::locate(st,ws,mid[..]);
            return;
        }
        st.mention_seek.before = st.history_before;
    }
    let cursor = st.mention_seek.before;
    if cursor <= 1 || cursor <= st.mention_seek.read_seq || st.demo {
        chat_state::stop_mention_seek(st,true);
        return;
    }
    var data: u8[>..] = [];
    protocol::enc_qry_hismsgs(st.active_target[..],2,0,chat_state::HISTORY_PAGE,data,cursor);
    st.search_serial += 1;
    let tag = str("mention:",st.view_epoch,":",st.search_serial);
    if !ws.connected || !ws_client::query(ws,tag,"qry_hismsgs","",data[..]) {
        st.mention_seek.pages = 0;
        return;
    }
    chat_state::set128(st.mention_seek.tag,tag);
    st.mention_seek.deadline = now+12000;
    st.mention_seek.pages = chat_state::remaining_pages(st.mention_seek.pages);
}
