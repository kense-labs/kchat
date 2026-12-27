namespace mobile_unread;

import std;
import src.application.chat_state;
import src.domain.message;
import src.infrastructure.ws_client;

// Snapshot on entry. The conversation's live unread count can be cleared
// before its history arrives, or grow while the reader stays above the tail.
struct Boundary {
    count: i64 = 0,
    floor_seq: i64 = 0,
    tail: u8[..128] = "",
    first: u8[..128] = "",
    first_seq: i64 = 0,
    index: i64 = -1,
    scanned: i64 = -1,
    cursor: i64 = -1,
    epoch: i64 = -1,
    seeking: bool = false,
    pages: i32 = 0,
    requested: i64 = -1,
    visited: bool = false,
}

fn incoming(sent: bool, recalled: bool, system: bool, context: bool, seq: i64, floor_seq: i64, demo: bool) -> bool
    ensures exact: result == (!sent && !recalled && !system && !context && (seq > floor_seq || (demo && seq == 0)))
{
    return !sent && !recalled && !system && !context && (seq > floor_seq || (demo && seq == 0));
}

fn may_page(cursor: i64, floor_seq: i64, last: i64, pages: i32) -> bool
    ensures exact: result == (cursor > 1 && cursor > floor_seq && (last < 0 || cursor < last) && pages > 0 && pages <= 4)
    ensures progress: !result || last < 0 || cursor < last
{
    return cursor > 1 && cursor > floor_seq && (last < 0 || cursor < last) && pages > 0 && pages <= 4;
}

fn begin(b: Boundary&, st: const chat_state::KChatState&) {
    b = Boundary { .. };
    if !st.has_active_conv || st.finding || st.unread_divider_count <= 0 { return; }
    b.count = st.unread_divider_count;
    b.epoch = st.view_epoch;
    for c in st.conversations {
        if c.channel_type == st.active_ch_type && c.target_id[..] == st.active_target[..] {
            b.floor_seq = c.read_seq;
            b.tail = c.latest_id;
            break;
        }
    }
}

fn eligible(st: const chat_state::KChatState&, b: const Boundary&, m: const chat_state::ChatMessage&) -> bool {
    return m.msg_id.len > 0 && chat_state::in_current_chat(st,m) &&
        incoming(m.is_send,m.is_recalled,m.msg_type[..] == message::MSG_SYS,m.context_only,m.msg_seq,b.floor_seq,st.demo);
}

// Only scan a new history window once. Once resolved, follow the ID across
// prepends and advance past a recalled row without pulling in older messages.
fn resolve(b: Boundary&, st: const chat_state::KChatState&) -> i64 {
    if b.count <= 0 || !st.has_active_conv || st.finding || st.context_open || st.mention_seek.kind > 0 { return -1; }
    if b.epoch != st.view_epoch {
        b.seeking = false;
        if st.unread_divider_count <= 0 { b = Boundary { .. }; return -1; }
        b.epoch = st.view_epoch;
        b.scanned = -1;
    }
    if b.index >= 0 && b.index < st.messages.len && st.messages[b.index].msg_id[..] == b.first[..] &&
       eligible(st,b,st.messages[b.index]) { return b.index; }
    if st.history_busy { return -1; }
    if b.index < 0 && b.scanned == st.messages.len && b.cursor == st.history_before { return -1; }
    b.index = -1;
    b.scanned = st.messages.len;
    b.cursor = st.history_before;
    var started = b.tail.len == 0;
    var left = b.count;
    var candidate: i64 = -1;
    for pos in st.messages.len {
        let i = st.messages.len-1-pos;
        if !chat_state::in_current_chat(st,st.messages[i]) || st.messages[i].context_only { continue; }
        if b.first_seq > 0 {
            if st.messages[i].msg_seq < b.first_seq { continue; }
            if eligible(st,b,st.messages[i]) { candidate = i; }
            if st.messages[i].msg_id[..] == b.first[..] { break; }
            continue;
        }
        if !started && st.messages[i].msg_id[..] == b.tail[..] { started = true; }
        if !started || !eligible(st,b,st.messages[i]) { continue; }
        candidate = i;
        left -= 1;
        if left == 0 { break; }
    }
    if left > 0 && st.history_before > 1 && st.history_before > b.floor_seq &&
       (b.first_seq == 0 || st.history_before > b.first_seq) { return -1; }
    if candidate >= 0 {
        b.index = candidate;
        b.first = st.messages[candidate].msg_id;
        b.first_seq = st.messages[candidate].msg_seq;
    }
    return candidate;
}

fn toggle(b: Boundary&) {
    b.seeking = !b.seeking && b.count > 0;
    b.pages = 4;
    b.requested = -1;
}

fn tick(b: Boundary&, st: chat_state::KChatState&, ws: ws_client::WsClient&, jump: u8[..128]&) {
    if !b.seeking { return; }
    if !st.has_active_conv || st.view_epoch != b.epoch || st.context_open || st.finding ||
       st.mention_seek.kind > 0 || st.located.len > 0 || jump.len > 0 { b.seeking = false; return; }
    if st.history_busy { return; }
    if resolve(b,st) >= 0 {
        jump = b.first;
        b.visited = true;
        b.seeking = false;
        return;
    }
    if may_page(st.history_before,b.floor_seq,b.requested,b.pages) && chat_state::request_history(st,ws,true,true) {
        b.requested = st.history_before;
        b.pages = chat_state::remaining_pages(b.pages);
        return;
    }
    b.seeking = false;
    if st.history_before <= 1 || st.history_before <= b.floor_seq { b.visited = true; }
    chat_state::notify_toast(st,if b.visited { message::tr(st.zh,"Message unavailable","消息已不可用") }
        else { message::tr(st.zh,"Tap to continue loading","点击继续加载更早消息") });
}
