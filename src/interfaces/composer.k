// Desktop editing commands operate on whole graphemes. The application
// stores byte offsets so a mention and its recipient can move together.
namespace composer;
import kgpui;
import src.application.chat_state;

struct UndoSnap {
    text: u8[..2048] = "",
    cursor: i64 = -1,
}

root struct UndoRing {
    items: UndoSnap[16] = [UndoSnap { .. }; 16],
    len: i64 = 0,
    pos: i64 = 0,
}

fn undo_reset(u: UndoRing&) {
    u.len = 0;
    u.pos = 0;
}

fn undo_push(u: UndoRing&, text: const u8[:], cursor: i64) {
    if u.pos > 0 && u.items[u.pos - 1].text[..] == text { return; }
    if u.pos >= 16 {
        for i in 1..16 { u.items[i - 1] = u.items[i]; }
        u.pos = 15;
    }
    var sn = UndoSnap { cursor: cursor, .. };
    let n = if text.len > 2048 { 2048 } else { text.len };
    sn.text.append(text[..n]);
    u.items[u.pos] = sn;
    u.pos += 1;
    u.len = u.pos;
}

fn undo_apply(u: UndoRing&, st: chat_state::KChatState&, redo: bool) -> bool {
    if !redo {
        if u.pos <= 0 { return false; }
        if u.pos == u.len && (u.len == 0 || u.items[u.pos - 1].text[..] != st.in_composer[..]) {
            undo_push(u, st.in_composer[..], st.draft_cursor);
        }
        if u.pos <= 1 { return false; }
        u.pos -= 1;
        let sn = u.items[u.pos - 1];
        let _ = chat_state::replace_draft(st, 0, st.in_composer.len, sn.text[..]);
        st.draft_cursor = sn.cursor;
        snap(st);
        return true;
    }
    if u.pos >= u.len { return false; }
    let sn = u.items[u.pos];
    u.pos += 1;
    let _ = chat_state::replace_draft(st, 0, st.in_composer.len, sn.text[..]);
    st.draft_cursor = sn.cursor;
    snap(st);
    return true;
}

fn is_word_sep(b: u8) -> bool {
    return b == ' ' || b == '\t' || b == '\n' || b == '.' || b == ',' || b == ';' || b == ':' || b == '/' || b == '-' || b == '(' || b == ')' || b == '!' || b == '?';
}

fn word_prev(text: const u8[:], end: i64) -> i64 {
    var p = end;
    while p > 0 {
        let prev = previous(text, p);
        if prev < p && is_word_sep(text[prev]) { p = prev; } else { break; }
    }
    while p > 0 {
        let prev = previous(text, p);
        if prev < p && !is_word_sep(text[prev]) { p = prev; } else { break; }
    }
    return p;
}

fn word_next(text: const u8[:], start: i64) -> i64 {
    var p = start;
    while p < text.len && is_word_sep(text[p]) { p = kgpui::next_grapheme(text, p); }
    while p < text.len && !is_word_sep(text[p]) { p = kgpui::next_grapheme(text, p); }
    return p;
}

fn move_word(st: chat_state::KChatState&, forward: bool, extend: bool) {
    let pos = chat_state::cursor_at(st);
    let target = if forward { word_next(st.in_composer[..], pos) } else { word_prev(st.in_composer[..], pos) };
    place(st, target, extend);
}

fn erase_word(st: chat_state::KChatState&) -> bool {
    let a, b = chat_state::draft_range(st);
    var left = a;
    let right = b;
    if left == right { left = word_prev(st.in_composer[..], left); }
    if left == right || !chat_state::replace_draft(st, left, right, "") { return false; }
    if st.mention_start >= left { st.mention_start = -1; }
    st.mention_cursor = 0;
    snap(st);
    return true;
}

fn snap(st: chat_state::KChatState&) {
    if st.draft_cursor < 0 { return; }
    var at: i64 = 0;
    while at < st.draft_cursor && at < st.in_composer.len {
        at = kgpui::next_grapheme(st.in_composer[..],at);
    }
    st.draft_cursor = if at >= st.in_composer.len { -1 } else { at };
}

fn previous(text: const u8[:], end: i64) -> i64 {
    var at: i64 = 0;
    while at < end {
        let next = kgpui::next_grapheme(text,at);
        if next >= end { break; }
        at = next;
    }
    return at;
}

fn place(st: chat_state::KChatState&, pos: i64, extend: bool) {
    if extend && st.draft_anchor < 0 { st.draft_anchor = chat_state::cursor_at(st); }
    if !extend || st.draft_anchor == pos { st.draft_anchor = -1; }
    st.draft_cursor = if pos >= st.in_composer.len { -1 } else { pos };
    st.mention_start = -1;
}

fn select_all(st: chat_state::KChatState&) {
    place(st,0,false);
    place(st,st.in_composer.len,true);
}

fn move_cursor(st: chat_state::KChatState&, forward: bool, edge: bool, extend: bool) {
    let left,right = chat_state::draft_range(st);
    let pos = chat_state::cursor_at(st);
    if edge { place(st,if forward { st.in_composer.len } else { 0 },extend); }
    else if !extend && left < right { place(st,if forward { right } else { left },false); }
    else if !forward { place(st,previous(st.in_composer[..],pos),extend); }
    else if pos < st.in_composer.len { place(st,kgpui::next_grapheme(st.in_composer[..],pos),extend); }
}

fn erase(st: chat_state::KChatState&, forward: bool) -> bool {
    let a,b = chat_state::draft_range(st);
    var left = a;
    var right = b;
    if left == right {
        if !forward { left = previous(st.in_composer[..],left); }
        else if right < st.in_composer.len { right = kgpui::next_grapheme(st.in_composer[..],right); }
    }
    if left == right || !chat_state::replace_draft(st,left,right,"") { return false; }
    if st.mention_start >= left { st.mention_start = -1; }
    st.mention_cursor = 0;
    snap(st);
    return true;
}

fn cluster_index(st: const chat_state::KChatState&) -> i64 {
    if st.draft_cursor < 0 { return -1; }
    var at: i64 = 0;
    var index: i64 = 0;
    while at < chat_state::cursor_at(st) {
        at = kgpui::next_grapheme(st.in_composer[..],at);
        index += 1;
    }
    return index;
}

// Resolve line breaks using the exact same measured clusters as the renderer.
// A soft wrap can move earlier clusters to the next row, so finish each line
// before testing a mouse position or a caret.
fn row_end(ui: const kgpui::Elements&, p: kgpui::ParagraphMeasure, width: f32, start: i64) -> i64, i64 {
    var cursor = kgpui::RowCursor { start,start,start,0 };
    while cursor.index < p.count {
        let stop = cursor.advance_row(ui.metrics[p.start+cursor.index],width);
        if stop >= 0 { return stop,cursor.index; }
    }
    return p.count,p.count+1;
}

fn caret(ui: const kgpui::Elements&, p: kgpui::ParagraphMeasure, box: kgpui::Rect, index: i64, dpi: f32, rtl: bool = false) -> kgpui::Rect {
    let pos = if index < 0 || index > p.count { p.count } else { index };
    let h = if p.height > 0 { p.height } else { 18*dpi };
    let rows = if p.count > 0 { p.wrapped_lines(ui.metrics, box.w) } else { 1 };
    var start: i64 = 0;
    var y = box.y + (box.h - h * rows) / 2;
    while start <= p.count {
        let end,next = row_end(ui,p,box.w,start);
        if pos < next {
            var adv: f32 = 0.0;
            for i in start..pos { adv += ui.metrics[p.start+i].width; }
            var x = if rtl { box.x + box.w - adv - dpi } else { box.x + adv };
            if x < box.x { x = box.x; }
            if box.w > dpi && x > box.x + box.w - dpi { x = box.x + box.w - dpi; }
            return kgpui::Rect { x,y,dpi,h };
        }
        start = next;
        y += h;
    }
    let fallback_x = if rtl && box.w > dpi { box.x + box.w - dpi } else { box.x };
    return kgpui::Rect { fallback_x,y,dpi,h };
}

fn hit_position(text: const u8[:], ui: const kgpui::Elements&, tree: const kgpui::Tree&, x: f32, y: f32) -> i64 {
    for i in ui.records.len {
        if ui.records[i].element.id != 241 { continue; }
        let p = ui.records[i].paragraph;
        let rtl = ui.records[i].element.style.rtl;
        let box = tree.nodes[i].bounds;
        let h = if p.height > 0 { p.height } else { 18.0 };
        let rows = if p.count > 0 { p.wrapped_lines(ui.metrics, box.w) } else { 1 };
        var top = box.y + (box.h - h * rows) / 2;
        var start: i64 = 0;
        while start <= p.count {
            let end,next = row_end(ui,p,box.w,start);
            if y < top+h || next > p.count {
                var j = start;
                if rtl {
                    var right = box.x + box.w;
                    while j < end {
                        let w = ui.metrics[p.start+j].width;
                        if x > right - w/2 { break; }
                        right -= w;
                        j += 1;
                    }
                } else {
                    var left = box.x;
                    while j < end {
                        let w = ui.metrics[p.start+j].width;
                        if x < left+w/2 { break; }
                        left += w;
                        j += 1;
                    }
                }
                var at: i64 = 0;
                for k in j {
                    if at == text.len { break; }
                    at = kgpui::next_grapheme(text,at);
                }
                return at;
            }
            top += h;
            start = next;
        }
    }
    return -1;
}

fn hit(st: chat_state::KChatState&, ui: const kgpui::Elements&, tree: const kgpui::Tree&, x: f32, y: f32, extend: bool) {
    let at = hit_position(st.in_composer[..],ui,tree,x,y);
    if at >= 0 { place(st,at,extend); }
}

fn move_vertical(st: chat_state::KChatState&, ui: const kgpui::Elements&, tree: const kgpui::Tree&, down: bool, extend: bool, dpi: f32) -> bool {
    for i in ui.records.len {
        if ui.records[i].element.id != 241 { continue; }
        let p = ui.records[i].paragraph;
        let rtl = ui.records[i].element.style.rtl;
        let box = tree.nodes[i].bounds;
        if p.count == 0 { return false; }
        let idx = cluster_index(st);
        let cur = caret(ui, p, box, idx, dpi, rtl);
        let h = if p.height > 0 { p.height } else { 18*dpi };
        let rows = p.wrapped_lines(ui.metrics, box.w);
        if rows <= 1 { return false; }
        let top = box.y + (box.h - h * rows) / 2;
        let target_y = if down { cur.y + h * 1.5 } else { cur.y - h * 0.5 };
        if target_y < top || target_y >= top + h * rows { return false; }
        let before_c = st.draft_cursor;
        let before_a = st.draft_anchor;
        hit(st, ui, tree, cur.x + 1, target_y, extend);
        return st.draft_cursor != before_c || st.draft_anchor != before_a;
    }
    return false;
}
