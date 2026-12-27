namespace mobile_editor;

import std;
import src.application.chat_state;
import src.domain.emoji_catalog;

struct Session {
    serial: i32 = 0,
    active: bool = false,
    generation: i64 = -1,
    epoch: i64 = -1,
    owner: u8[..128] = "",
    target: u8[..128] = "",
    editing: u8[..128] = "",
    channel: i32 = 0,
}

fn next_serial(previous: i32) -> i32
    ensures positive: result > 0
    ensures distinct: result != previous
    ensures increment: previous < 0 || previous == 2147483647 || result == previous + 1
{
    if previous < 0 || previous == 2147483647 { return 1; }
    return previous+1;
}

fn valid_change(size: i64, left: i64, right: i64, inserted: i64) -> bool
    ensures exact: result == (size >= 0 && size <= 2048 && left >= 0 && left <= right && right <= size &&
        inserted >= 0 && inserted <= 2048 && size - (right-left) + inserted <= 2048)
    ensures bounded: !result || (size - (right-left) + inserted >= 0 && size - (right-left) + inserted <= 2048)
{
    if size < 0 || size > 2048 || left < 0 || left > right || right > size || inserted < 0 || inserted > 2048 { return false; }
    return size - (right-left) + inserted <= 2048;
}

fn begin(s: Session&, st: chat_state::KChatState&, generation: i64, preview: u8[..256]&, shown: const u8[:]) -> i32 {
    if !st.session.active || !st.has_active_conv || shown.len > 2048 { return 0; }
    let left,right = chat_state::draft_range(st);
    if preview.len > 0 {
        if !valid_change(st.in_composer.len,left,right,preview.len) ||
           shown != str(st.in_composer[..left],preview[..],st.in_composer[right..])[..] { return 0; }
        if !chat_state::replace_draft(st,left,right,preview[..]) { return 0; }
        preview.clear();
        st.drafts_dirty = true;
    } else if shown != st.in_composer[..] { return 0; }
    s = Session { serial:next_serial(s.serial),active:true,generation:generation,epoch:st.view_epoch,
        owner:st.session.user_id,target:st.active_target,editing:st.editing_msg_id,channel:st.active_ch_type };
    return s.serial;
}

fn current(s: const Session&, st: const chat_state::KChatState&, generation: i64) -> bool {
    return s.active && st.session.active && st.has_active_conv && s.generation == generation && s.epoch == st.view_epoch &&
        s.owner[..] == st.session.user_id[..] && s.target[..] == st.active_target[..] &&
        s.channel == st.active_ch_type && s.editing[..] == st.editing_msg_id[..];
}

fn boundary(text: const u8[:], at: i64) -> bool {
    return at >= 0 && at <= text.len && (at == text.len || (text[at] & 192) != 128);
}

// The host supplies UTF-8 byte offsets and the exact document it edited.
// Parse only the four numeric fields. Drafts may include colons and newlines.
fn apply(s: const Session&, st: chat_state::KChatState&, generation: i64, wire: const u8[:], selection: bool) -> bool {
    if !current(s,st,generation) { return false; }
    var parts: i64[4] = [0,0,0,0];
    var pos: i64 = 0;
    for i in 4 {
        let n = find(wire[pos..],":");
        if n < 1 || n > 10 { return false; }
        let v,ok = parse_int(wire[pos..pos+n]);
        if !ok || v < 0 { return false; }
        parts[i] = v;
        pos += n+1;
    }
    let left = parts[1];
    let right = parts[2];
    let size = st.in_composer.len;
    if parts[0] != s.serial || parts[3] != size || wire.len-pos < size || wire[pos..pos+size] != st.in_composer[..] ||
       !boundary(st.in_composer[..],left) || !boundary(st.in_composer[..],right) { return false; }
    let replacement = wire[pos+size..];
    if selection {
        if replacement.len > 0 { return false; }
        st.draft_anchor = if left == right { -1 } else { left };
        st.draft_cursor = if right == size { -1 } else { right };
        return true;
    }
    if !valid_change(size,left,right,replacement.len) { return false; }
    if st.in_composer[left..right] == replacement { return true; }
    if !chat_state::replace_draft(st,left,right,replacement) { return false; }
    st.drafts_dirty = true;
    return true;
}

fn insert(st: chat_state::KChatState&, text: const u8[:]) -> bool {
    let left,right = chat_state::draft_range(st);
    let n = chat_state::text_prefix(text,2048-st.in_composer.len+right-left);
    if n == 0 { return false; }
    return chat_state::replace_draft(st,left,right,text[..n]);
}

fn erase(st: chat_state::KChatState&, emoji: bool) -> bool {
    let left,right = chat_state::draft_range(st);
    if left < right { return chat_state::replace_draft(st,left,right,""); }
    if left == 0 { return false; }
    let n = if emoji { emoji_catalog::suffix_bytes(st.in_composer[..left]) } else { 0 };
    var start = if n > 0 { left-n } else { left-1 };
    while start > 0 && (st.in_composer[start] & 192) == 128 { start -= 1; }
    return chat_state::replace_draft(st,start,right,"");
}
