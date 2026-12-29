// KChat Client Interface Layer: Universal Text Selection & Copy Engine.
// Supports drag-to-select, double/triple-click, visual selection highlights, I-Beam cursor,
// and Cmd/Ctrl+C copying across the composer, single-line inputs, chat messages, multi-line
// code blocks, chat history results, profile/wallet fields, announcements, and modals.

namespace text_select;

import std;
import kgpui;
import src.application.chat_state;
import src.application.kcode_workbench;
import src.interfaces.composer;
import src.interfaces.theme;
import src.interfaces.ui;
import src.interfaces.kcode_work_ui;

root struct State {
    active:            bool     = false,
    dragging:          bool     = false,
    dragging_composer: bool     = false,
    drag_moved:        bool     = false,
    down_x:            f32      = 0.0,
    down_y:            f32      = 0.0,
    anchor_node:       i64      = 0,
    anchor_off:        i64      = 0,
    focus_node:        i64      = 0,
    focus_off:         i64      = 0,
    field_all:         i32      = 0,
    last_click_ms:     i64      = 0,
    last_click_x:      f32      = -1000.0,
    last_click_y:      f32      = -1000.0,
    click_count:       i32      = 0,
    selected_text:     u8[>..]  = [],
}

// Focus changes can interrupt a press before its release reaches the app.
// End that gesture without discarding the selection or double-click history.
fn cancel_drag_flag(flag: bool&)
    ensures released: !flag
{
    flag = false;
}

fn cancel_drag(s: State&) {
    cancel_drag_flag(s.dragging);
    cancel_drag_flag(s.dragging_composer);
    cancel_drag_flag(s.drag_moved);
}

fn clear(s: State&) {
    s.active = false;
    cancel_drag(s);
    s.anchor_node = 0;
    s.anchor_off = 0;
    s.focus_node = 0;
    s.focus_off = 0;
    s.field_all = 0;
    s.selected_text.clear();
}

fn is_code_line_id(id: i64) -> bool {
    if id >= 25610000 && id < 26600000 { return true; }
    // Work page markdown code blocks (primary/secondary panes), file viewer code lines, diff lines, terminal lines
    if (id >= 19300000 && id < 19400000) || (id >= 19800000 && id < 19900000) { return true; }
    if id >= 19550000 && id < 19560000 && (id - 19550000) % 3 == 2 { return true; }
    if id >= 19600000 && id < 19610000 { return true; }
    if id >= 195100 && id < 195300 { return true; }
    return false;
}

fn code_block_key(id: i64) -> i64 {
    if id >= 25610000 && id < 26600000 { return (id - 25610000) / 32; }
    if id >= 19300000 && id < 19400000 { return 1000000 + (id - 19300000) / 40; }
    if id >= 19800000 && id < 19900000 { return 2000000 + (id - 19800000) / 40; }
    if id >= 19550000 && id < 19560000 { return 3000000; }
    if id >= 19600000 && id < 19610000 { return 3000001; }
    if id >= 195100 && id < 195300 { return 3000002; }
    return 0;
}

fn is_input_action(action: i64) -> bool {
    return action >= kchat_ui::ACT_FIELD_BASE && action < kchat_ui::ACT_FIELD_BASE + 90;
}

fn is_modal_node(id: i64) -> bool {
    return (id >= 27000 && id < 29000) || (id >= 6400000000 && id < 6500000000);
}

// Identifies text elements where drag-to-select & copy should work naturally without hijacking buttons/tabs/avatars.
// Industry best practice: I-Beam & selection only on inputs, chat messages, code blocks, quotes, history/archive/favorites,
// and copyable identity/technical values (ID, wallet, gateway URL, notice, release notes) — never static UI chrome or headings.
fn is_selectable_record(rec: const kgpui::ElementRecord&, bounds: kgpui::Rect, text: const u8[:], dpi: f32) -> bool {
    if text.len == 0 { return false; }
    let _ = bounds;
    let _ = dpi;
    let id = rec.element.id;
    let act = rec.element.action;
    if id == 241 || id == 244 || id == 19241 || id == kcode_work_ui::SCROLL_CHAT_INPUT { return false; } // Multi-line composers handled directly
    if is_input_action(act) { return true; }
    if is_code_line_id(id) { return true; }
    // Work page transcript prose, user bubbles, tool inputs/outputs, thinking/errors, and K toolchain output
    if (id >= 19200000 && id < 19250000) || (id >= 19700000 && id < 19750000) { return true; }
    if id >= 19400000 && id < 20000000 {
        let m = (id - 19400000) % 16;
        if m == 1 || m == 3 || m == 8 || m == 9 { return true; }
    }
    if id == 19820 { return true; }
    // Chat message bubbles (base+1), mixed pre/post bubbles, quote/merged text, and chat history snippets
    if id >= 100000 && id < 20000000 && ((id - 100000) % 16 == 1 || (id - 100000) % 16 == 2 || (id - 100000) % 16 == 4) { return true; }
    if id >= 21750000 && id < 21780000 { return true; } // translated message text card
    if id >= 24950000 && id < 25200000 { return true; } // quote preview & merged card title/excerpt
    if id >= 25395000 && id < 25400000 { return true; } // post-code-block text bubble
    if id >= 6400000000 && id < 6500000000 && ((id - 6400000000) % 16 == 5 || (id - 6400000000) % 16 == 8) { return true; } // chat history sender & excerpt
    // Favorites modal cards (28700+16*i+4) & merged archive modal rows (28890+i)
    if id >= 28700 && id < 28800 && (id - 28700) % 16 == 4 { return true; }
    if id >= 28890 && id < 28950 { return true; }
    // Copyable profile/identity/technical data: profile popover (29603/29606/29608/29609), contact profile (324/325/328/3259),
    // group notice (271/2286), settings account/wallet/gateway/notes (5013/5014/5081/52502/525212/29509), attachment filename (28008)
    if id == 29603 || id == 29606 || id == 29608 || id == 29609 ||
       id == 324 || id == 325 || id == 328 || id == 3259 ||
       id == 271 || id == 2286 || id == 28008 ||
       id == 5013 || id == 5014 || id == 5081 || id == 52502 || id == 525212 || id == 29509 {
        return true;
    }
    return false;
}

fn approx_grapheme_w(g: const u8[:], fsz: f32, mono: bool) -> f32 {
    if g.len == 0 { return 0.0; }
    if g[0] >= 128 { return fsz; }
    if mono { return fsz * 0.60; }
    if g[0] == ' ' { return fsz * 0.28; }
    if g[0] == 'i' || g[0] == 'l' || g[0] == 'I' || g[0] == '.' || g[0] == ',' || g[0] == ':' || g[0] == ';' || g[0] == '!' {
        return fsz * 0.30;
    }
    if g[0] == 'm' || g[0] == 'w' || g[0] == 'M' || g[0] == 'W' { return fsz * 0.80; }
    return fsz * 0.55;
}

fn text_inner_rect(el: const kgpui::Element&, bounds: kgpui::Rect) -> kgpui::Rect {
    return el.style.content_box(bounds);
}

// Maps pointer (x, y) in drawable pixels to an exact UTF-8 byte offset inside `text`.
fn byte_offset_at(ui: const kgpui::Elements&, rec: const kgpui::ElementRecord&, bounds: kgpui::Rect,
                  text: const u8[:], x: f32, y: f32) -> i64 {
    if text.len == 0 { return 0; }
    let p = rec.paragraph;
    let inner = text_inner_rect(rec.element, bounds);
    let align_left = rec.element.alignment == kgpui::TextAlign.Left;
    let align_right = rec.element.alignment == kgpui::TextAlign.Right;
    if p.count <= 0 {
        // Single-line (unwrapped) element: compute grapheme advance from font size.
        let fsz = if rec.element.font_size > 0.0 { rec.element.font_size } else { 14.0 };
        var total_w: f32 = 0.0;
        var pos: i64 = 0;
        while pos < text.len {
            let nxt = kgpui::next_grapheme(text, pos);
            total_w += approx_grapheme_w(text[pos..nxt], fsz, rec.element.mono);
            pos = nxt;
        }
        var left = inner.x;
        if !align_left && !align_right && inner.w > total_w { left += (inner.w - total_w) * 0.5; }
        else if align_right && inner.w > total_w { left += inner.w - total_w; }
        var at: i64 = 0;
        while at < text.len {
            let nxt = kgpui::next_grapheme(text, at);
            let cw = approx_grapheme_w(text[at..nxt], fsz, rec.element.mono);
            if x < left + cw * 0.5 { return at; }
            left += cw;
            at = nxt;
        }
        return text.len;
    }
    let h = if rec.element.leading > 0.0 { rec.element.leading } else if p.height > 0.0 { p.height } else { 18.0 };
    let wrap = rec.element.space == kgpui::WhiteSpace.Normal;
    let rows = if wrap { p.wrapped_lines(ui.metrics, inner.w) } else { 1 };
    var top = inner.y + (inner.h - h * rows) * 0.5;
    if top < inner.y { top = inner.y; }
    var start: i64 = 0;
    while start <= p.count {
        var end = p.count;
        var next = p.count + 1;
        if wrap {
            let re, rn = composer::row_end(ui, p, inner.w, start);
            end = re; next = rn;
        }
        if y < top + h || next > p.count {
            var line_w: f32 = 0.0;
            for k in start..end { line_w += ui.metrics[p.start + k].width; }
            var left = inner.x;
            if !align_left && !align_right && inner.w > line_w {
                left += (inner.w - line_w) * 0.5;
            } else if align_right && inner.w > line_w {
                left += inner.w - line_w;
            }
            var j = start;
            while j < end {
                let cw = ui.metrics[p.start + j].width;
                if x < left + cw * 0.5 { break; }
                left += cw;
                j += 1;
            }
            var at: i64 = 0;
            for _ in j {
                if at >= text.len { break; }
                at = kgpui::next_grapheme(text, at);
            }
            return at;
        }
        start = next;
        top += h;
    }
    return text.len;
}

// Finds the topmost selectable text node under (x, y) in drawable pixels.
fn hit_selectable(ui: const kgpui::Elements&, tree: const kgpui::Tree&, x: f32, y: f32,
                  dpi: f32, any_modal: bool) -> i64 {
    var i = ui.records.len - 1;
    while i >= 0 {
        let rec = ui.records[i];
        let id = rec.element.id;
        if any_modal != is_modal_node(id) { i -= 1; continue; }
        let n = tree.nodes[i];
        let vis = kgpui::intersection(n.bounds, n.mask);
        if vis.w <= 0.0 || vis.h <= 0.0 || x < vis.x || x > vis.x + vis.w || y < vis.y || y > vis.y + vis.h {
            i -= 1;
            continue;
        }
        let text = ui.bytes[rec.text..rec.name];
        if is_selectable_record(rec, n.bounds, text, dpi) {
            return i;
        }
        i -= 1;
    }
    return -1;
}

fn find_record_by_id(ui: const kgpui::Elements&, id: i64) -> i64 {
    if id == 0 { return -1; }
    for i in ui.records.len {
        if ui.records[i].element.id == id { return i; }
    }
    return -1;
}

// Appends slice `src` to `out`, normalizing leading NBSP (0xC2 0xA0) from code blocks back to ASCII space.
fn append_clean_copy(out: u8[>..]&, src: const u8[:]) {
    var i: i64 = 0;
    while i < src.len {
        if i + 1 < src.len && src[i] == 0xc2 && src[i + 1] == 0xa0 {
            out.push(' ');
            i += 2;
        } else {
            out.push(src[i]);
            i += 1;
        }
    }
}

// Rebuilds `s.selected_text` from the current (anchor_node, anchor_off) .. (focus_node, focus_off) range.
fn rebuild_selected_text(s: State&, ui: const kgpui::Elements&) {
    s.selected_text.clear();
    if !s.active || s.anchor_node == 0 || s.focus_node == 0 { return; }
    let ai = find_record_by_id(ui, s.anchor_node);
    let fi = find_record_by_id(ui, s.focus_node);
    if ai < 0 || fi < 0 { return; }

    if ai == fi {
        let rec = ui.records[ai];
        let txt = ui.bytes[rec.text..rec.name];
        var lo = if s.anchor_off < s.focus_off { s.anchor_off } else { s.focus_off };
        var hi = if s.anchor_off < s.focus_off { s.focus_off } else { s.anchor_off };
        if lo < 0 { lo = 0; }
        if hi > txt.len { hi = txt.len; }
        if lo < hi { append_clean_copy(s.selected_text, txt[lo..hi]); }
        return;
    }

    // Multi-line selection within the same fenced CodeBlock
    if is_code_line_id(s.anchor_node) && is_code_line_id(s.focus_node) &&
       code_block_key(s.anchor_node) == code_block_key(s.focus_node) {
        let lo_i = if ai < fi { ai } else { fi };
        let hi_i = if ai < fi { fi } else { ai };
        let lo_off = if ai < fi { s.anchor_off } else { s.focus_off };
        let hi_off = if ai < fi { s.focus_off } else { s.anchor_off };
        let blk = code_block_key(s.anchor_node);
        for idx in lo_i..(hi_i + 1) {
            let rec = ui.records[idx];
            if !is_code_line_id(rec.element.id) || code_block_key(rec.element.id) != blk { continue; }
            let txt = ui.bytes[rec.text..rec.name];
            if idx > lo_i { s.selected_text.push('\n'); }
            var a: i64 = if idx == lo_i { lo_off } else { 0 };
            var b: i64 = if idx == hi_i { hi_off } else { txt.len };
            if a < 0 { a = 0; }
            if b > txt.len { b = txt.len; }
            if a < b { append_clean_copy(s.selected_text, txt[a..b]); }
        }
    }
}

fn select_word_at(text: const u8[:], pos: i64) -> i64, i64 {
    if text.len == 0 { return 0, 0; }
    var a = if pos > text.len { text.len } else { pos };
    var b = a;
    if a == text.len && a > 0 { a = composer::previous(text, a); b = text.len; }
    if a < text.len && composer::is_word_sep(text[a]) {
        return a, kgpui::next_grapheme(text, a);
    }
    while a > 0 {
        let prev = composer::previous(text, a);
        if prev < a && !composer::is_word_sep(text[prev]) { a = prev; } else { break; }
    }
    while b < text.len && !composer::is_word_sep(text[b]) {
        b = kgpui::next_grapheme(text, b);
    }
    return a, b;
}

// Selects all text inside the active single-line input field (Cmd/Ctrl+A).
fn select_all_field(s: State&, ui: const kgpui::Elements&, field: i32) -> bool {
    if field <= 0 { return false; }
    for i in ui.records.len {
        let rec = ui.records[i];
        if rec.element.action != kchat_ui::ACT_FIELD_BASE + field || rec.element.id == 244 || rec.element.id == 241 { continue; }
        let txt = ui.bytes[rec.text..rec.name];
        if txt.len == 0 { clear(s); return false; }
        s.active = true;
        s.dragging = false;
        s.anchor_node = rec.element.id;
        s.anchor_off = 0;
        s.focus_node = rec.element.id;
        s.focus_off = txt.len;
        s.field_all = field;
        rebuild_selected_text(s, ui);
        return s.selected_text.len > 0;
    }
    return false;
}

// Handles left mouse down in drawable pixels (x, y). Returns true if composer or text selection changed.
fn on_mouse_down(s: State&, st: chat_state::KChatState&, ui: const kgpui::Elements&, tree: const kgpui::Tree&,
                 x: f32, y: f32, dpi: f32, now_ms: i64, shift: bool, any_modal: bool, active_field: i32&) -> bool {
    let same_spot = (now_ms - s.last_click_ms < 420) && abs(x - s.last_click_x) < 10.0 * dpi && abs(y - s.last_click_y) < 10.0 * dpi;
    s.click_count = if same_spot { s.click_count + 1 } else { 1 };
    if s.click_count > 3 { s.click_count = 1; }
    s.last_click_ms = now_ms;
    s.last_click_x = x;
    s.last_click_y = y;

    // 1) Check Composer (241) first when no modal covers it
    if !any_modal && st.session.active && st.nav == chat_state::NAV_CHATS && st.has_active_conv {
        for i in ui.records.len {
            if ui.records[i].element.id != 241 { continue; }
            let n = tree.nodes[i];
            let vis = kgpui::intersection(n.bounds, n.mask);
            if vis.w > 0.0 && vis.h > 0.0 && x >= vis.x && x <= vis.x + vis.w && y >= vis.y && y <= vis.y + vis.h {
                clear(s);
                active_field = kchat_ui::FLD_COMPOSER;
                if s.click_count == 3 {
                    composer::select_all(st);
                } else if s.click_count == 2 && st.in_composer.len > 0 {
                    composer::hit(st, ui, tree, x, y, false);
                    let pos = chat_state::cursor_at(st);
                    let wa, wb = select_word_at(st.in_composer[..], pos);
                    composer::place(st, wa, false);
                    composer::place(st, wb, true);
                } else {
                    composer::hit(st, ui, tree, x, y, shift);
                    s.dragging_composer = true;
                }
                return true;
            }
            break;
        }
    }

    // 1b) Check Work multi-line composer (19241) when on NAV_KCODE
    if !any_modal && st.session.active && st.nav == chat_state::NAV_KCODE {
        for i in ui.records.len {
            if ui.records[i].element.id != 19241 { continue; }
            let n = tree.nodes[i];
            let vis = kgpui::intersection(n.bounds, n.mask);
            if vis.w > 0.0 && vis.h > 0.0 && x >= vis.x && x <= vis.x + vis.w && y >= vis.y && y <= vis.y + vis.h {
                clear(s);
                active_field = kcode_work_ui::FLD_CHAT_INPUT;
                if s.click_count == 3 {
                    kcode_work_ui::chat_select_all(kcode_workbench::g_wb);
                } else if s.click_count == 2 && kcode_workbench::g_wb.chat_input.len > 0 {
                    kcode_work_ui::chat_hit(kcode_workbench::g_wb, ui, tree, x, y, false);
                    let pos = kcode_workbench::chat_cursor_at(kcode_workbench::g_wb);
                    let wa, wb = select_word_at(kcode_workbench::g_wb.chat_input[..], pos);
                    kcode_work_ui::chat_place_cursor(kcode_workbench::g_wb, wa, false);
                    kcode_work_ui::chat_place_cursor(kcode_workbench::g_wb, wb, true);
                } else {
                    kcode_work_ui::chat_hit(kcode_workbench::g_wb, ui, tree, x, y, shift);
                    s.dragging_composer = true;
                }
                return true;
            }
            break;
        }
    }

    // 2) Check any selectable text element (messages, code lines, inputs, history, profiles, wallets)
    let hit = hit_selectable(ui, tree, x, y, dpi, any_modal);
    if hit < 0 {
        if s.active || s.dragging {
            clear(s);
            return true;
        }
        return false;
    }

    let rec = ui.records[hit];
    let txt = ui.bytes[rec.text..rec.name];
    let off = byte_offset_at(ui, rec, tree.nodes[hit].bounds, txt, x, y);

    if s.click_count == 3 {
        s.active = true;
        s.dragging = false;
        s.drag_moved = true;
        s.anchor_node = rec.element.id;
        s.anchor_off = 0;
        s.focus_node = rec.element.id;
        s.focus_off = txt.len;
        s.field_all = if is_input_action(rec.element.action) { (rec.element.action - kchat_ui::ACT_FIELD_BASE) as! i32 } else { 0 };
        rebuild_selected_text(s, ui);
        return true;
    }
    if s.click_count == 2 {
        let wa, wb = select_word_at(txt, off);
        if wa < wb {
            s.active = true;
            s.dragging = false;
            s.drag_moved = true;
            s.anchor_node = rec.element.id;
            s.anchor_off = wa;
            s.focus_node = rec.element.id;
            s.focus_off = wb;
            s.field_all = 0;
            rebuild_selected_text(s, ui);
            return true;
        }
    }

    let had_sel = s.active;
    s.active = false;
    s.dragging = true;
    s.drag_moved = false;
    s.down_x = x;
    s.down_y = y;
    s.anchor_node = rec.element.id;
    s.anchor_off = off;
    s.focus_node = rec.element.id;
    s.focus_off = off;
    s.field_all = 0;
    s.selected_text.clear();
    return had_sel;
}

// Handles mouse drag in drawable pixels (x, y). Returns true if selection updated.
fn on_mouse_move(s: State&, st: chat_state::KChatState&, ui: const kgpui::Elements&, tree: const kgpui::Tree&,
                 x: f32, y: f32, dpi: f32, any_modal: bool) -> bool {
    if s.dragging_composer {
        if st.nav == chat_state::NAV_KCODE {
            let before_c = kcode_workbench::g_wb.chat_cursor;
            let before_a = kcode_workbench::g_wb.chat_anchor;
            kcode_work_ui::chat_hit(kcode_workbench::g_wb, ui, tree, x, y, true);
            return kcode_workbench::g_wb.chat_cursor != before_c || kcode_workbench::g_wb.chat_anchor != before_a;
        }
        let before_c = st.draft_cursor;
        let before_a = st.draft_anchor;
        composer::hit(st, ui, tree, x, y, true);
        return st.draft_cursor != before_c || st.draft_anchor != before_a;
    }
    if !s.dragging || s.anchor_node == 0 { return false; }
    if !s.drag_moved && abs(x - s.down_x) < 4.0 * dpi && abs(y - s.down_y) < 4.0 * dpi {
        return false;
    }
    s.drag_moved = true;
    s.active = true;

    // Prefer keeping selection inside the same code block when dragging vertically across code lines
    var target_idx = find_record_by_id(ui, s.anchor_node);
    if is_code_line_id(s.anchor_node) {
        let hit = hit_selectable(ui, tree, x, y, dpi, any_modal);
        if hit >= 0 && is_code_line_id(ui.records[hit].element.id) &&
           code_block_key(ui.records[hit].element.id) == code_block_key(s.anchor_node) {
            target_idx = hit;
        }
    }
    if target_idx < 0 { return false; }
    let rec = ui.records[target_idx];
    let txt = ui.bytes[rec.text..rec.name];
    let new_off = byte_offset_at(ui, rec, tree.nodes[target_idx].bounds, txt, x, y);
    if s.focus_node == rec.element.id && s.focus_off == new_off { return false; }
    s.focus_node = rec.element.id;
    s.focus_off = new_off;
    rebuild_selected_text(s, ui);
    return true;
}

fn suppress_drag_release(dragging: bool, dragging_composer: bool, drag_moved: bool) -> bool
    ensures next_click_allowed: dragging || dragging_composer || !result
    ensures composer_consumed: !dragging_composer || result
    ensures text_consumed_only_after_motion: dragging_composer || result == (dragging && drag_moved)
{
    return (dragging && drag_moved) || dragging_composer;
}

// Handles left mouse up. Returns true if click should be suppressed because a drag-selection occurred.
fn on_mouse_up(s: State&) -> bool {
    let suppress = suppress_drag_release(s.dragging, s.dragging_composer, s.drag_moved);
    cancel_drag(s);
    if s.active && s.selected_text.len == 0 {
        clear(s);
    }
    return suppress;
}

fn wants_ibeam(ui: const kgpui::Elements&, tree: const kgpui::Tree&, x: f32, y: f32, dpi: f32, any_modal: bool) -> bool {
    if !any_modal {
        for i in ui.records.len {
            if ui.records[i].element.id == 241 || ui.records[i].element.id == 19241 {
                let vis = kgpui::intersection(tree.nodes[i].bounds, tree.nodes[i].mask);
                if vis.w > 0.0 && vis.h > 0.0 && x >= vis.x && x <= vis.x + vis.w && y >= vis.y && y <= vis.y + vis.h {
                    return true;
                }
            }
        }
    }
    return hit_selectable(ui, tree, x, y, dpi, any_modal) >= 0;
}

// Converts UTF-8 byte offset inside `text` to grapheme cluster index.
fn byte_to_cluster(text: const u8[:], byte_off: i64) -> i64 {
    var at: i64 = 0;
    var idx: i64 = 0;
    while at < byte_off && at < text.len {
        at = kgpui::next_grapheme(text, at);
        idx += 1;
    }
    return idx;
}

// Paints translucent blue selection rectangles across wrapped lines for byte range [lo_b..hi_b].
fn paint_range_rects(scene: kgpui::Scene&, ui: const kgpui::Elements&, rec: const kgpui::ElementRecord&,
                     bounds: kgpui::Rect, clip: kgpui::Rect, text: const u8[:], lo_b: i64, hi_b: i64,
                     dark: bool, accent: i32) {
    if lo_b >= hi_b || text.len == 0 { return; }
    let p = rec.paragraph;
    let inner = text_inner_rect(rec.element, bounds);
    let align_left = rec.element.alignment == kgpui::TextAlign.Left;
    let align_right = rec.element.alignment == kgpui::TextAlign.Right;
    let ink = theme::accent_color(accent, dark);
    let op: f32 = if dark { 0.36 } else { 0.25 };

    if p.count <= 0 {
        let fsz = if rec.element.font_size > 0.0 { rec.element.font_size } else { 14.0 };
        var total_w: f32 = 0.0;
        var x0_off: f32 = 0.0;
        var x1_off: f32 = 0.0;
        var pos: i64 = 0;
        while pos < text.len {
            let nxt = kgpui::next_grapheme(text, pos);
            let cw = approx_grapheme_w(text[pos..nxt], fsz, rec.element.mono);
            if pos < lo_b { x0_off += cw; }
            if pos < hi_b { x1_off += cw; }
            total_w += cw;
            pos = nxt;
        }
        var left = inner.x;
        if !align_left && !align_right && inner.w > total_w { left += (inner.w - total_w) * 0.5; }
        else if align_right && inner.w > total_w { left += inner.w - total_w; }
        let h = if fsz * 1.35 < inner.h { fsz * 1.35 } else { inner.h };
        let top = inner.y + (inner.h - h) * 0.5;
        let rx0 = left + x0_off;
        var rx1 = left + x1_off;
        if rx1 > inner.x + inner.w { rx1 = inner.x + inner.w; }
        if rx1 > rx0 {
            scene.draw(clip, kgpui::Rect { rx0, top, rx1 - rx0, h }, ink, kgpui::Paint.Fill { 3.0 }, op);
        }
        return;
    }
    let c0 = byte_to_cluster(text, lo_b);
    let c1 = byte_to_cluster(text, hi_b);
    if c0 >= c1 { return; }
    let h = if rec.element.leading > 0.0 { rec.element.leading } else if p.height > 0.0 { p.height } else { 18.0 };
    let wrap = rec.element.space == kgpui::WhiteSpace.Normal;
    let rows = if wrap { p.wrapped_lines(ui.metrics, inner.w) } else { 1 };
    var top = inner.y + (inner.h - h * rows) * 0.5;
    if top < inner.y { top = inner.y; }

    var start: i64 = 0;
    while start < p.count {
        var end = p.count;
        var next = p.count + 1;
        if wrap {
            let re, rn = composer::row_end(ui, p, inner.w, start);
            end = re; next = rn;
        }
        let s0 = if c0 > start { c0 } else { start };
        let s1 = if c1 < end { c1 } else { end };
        if s0 < s1 {
            var line_w: f32 = 0.0;
            for k in start..end { line_w += ui.metrics[p.start + k].width; }
            var left = inner.x;
            if !align_left && !align_right && inner.w > line_w {
                left += (inner.w - line_w) * 0.5;
            } else if align_right && inner.w > line_w {
                left += inner.w - line_w;
            }
            var x0 = left;
            for k in start..s0 { x0 += ui.metrics[p.start + k].width; }
            var x1 = x0;
            for k in s0..s1 { x1 += ui.metrics[p.start + k].width; }
            if x1 > x0 {
                scene.draw(clip, kgpui::Rect { x0, top, x1 - x0, h }, ink, kgpui::Paint.Fill { 3.0 }, op);
            }
        }
        start = next;
        top += h;
    }
}

// Keep the paint call small. The debug compiler expands state fields into individual arguments.
struct HighlightContext {
    dark: bool,
    accent: i32,
    start: i64 = 0,
    end: i64 = 0,
    node_id: i64 = 241,
    clip_id: i64 = 244,
}

fn highlight_draft(active: bool, start: i64, end: i64, size: i64) -> bool
    ensures valid_selection: !result || (active && start >= 0 && start < end && end <= size)
    ensures selected_text_visible: !active || start < 0 || start >= end || end > size || result
{
    return active && start >= 0 && start < end && end <= size;
}

fn highlight_context(st: const chat_state::KChatState&) -> HighlightContext {
    var ctx = HighlightContext { dark: st.dark, accent: st.accent, .. };
    if st.session.active && st.nav == chat_state::NAV_KCODE {
        let a, b = kcode_workbench::chat_draft_range(kcode_workbench::g_wb);
        if highlight_draft(true, a, b, kcode_workbench::g_wb.chat_input.len) {
            ctx.start = a;
            ctx.end = b;
            ctx.node_id = 19241;
            ctx.clip_id = kcode_work_ui::SCROLL_CHAT_INPUT;
        }
        return ctx;
    }
    let active = st.session.active && st.nav == chat_state::NAV_CHATS && st.has_active_conv;
    let a, b = chat_state::draft_range(st);
    if highlight_draft(active, a, b, st.in_composer.len) {
        ctx.start = a;
        ctx.end = b;
    }
    return ctx;
}

// Paints visual selection highlights for Composer (241 / 19241) and universal selected text.
fn paint_highlights(s: const State&, st: HighlightContext, scene: kgpui::Scene&,
                    ui: const kgpui::Elements&, tree: const kgpui::Tree&, modal_only: bool) {
    // 1) Composer visual selection highlight (in non-modal pass)
    if !modal_only && st.start < st.end {
        var clip_rect = kgpui::Rect { .. };
        var idx_node: i64 = -1;
        for i in ui.records.len {
            if ui.records[i].element.id == st.clip_id { clip_rect = tree.nodes[i].bounds; }
            if ui.records[i].element.id == st.node_id { idx_node = i; }
        }
        if idx_node >= 0 {
            if clip_rect.w <= 0.0 || clip_rect.h <= 0.0 { clip_rect = tree.nodes[idx_node].bounds; }
            let rec = ui.records[idx_node];
            let txt = ui.bytes[rec.text..rec.name];
            paint_range_rects(scene, ui, rec, tree.nodes[idx_node].bounds, clip_rect, txt, st.start, st.end, st.dark, st.accent);
        }
    }

    // 2) Universal selected text highlight (messages, code blocks, single-line inputs, history, profiles)
    if !s.active || s.anchor_node == 0 || s.focus_node == 0 { return; }
    if is_modal_node(s.anchor_node) != modal_only { return; }
    let ai = find_record_by_id(ui, s.anchor_node);
    let fi = find_record_by_id(ui, s.focus_node);
    if ai < 0 || fi < 0 { return; }

    if ai == fi {
        let rec = ui.records[ai];
        let txt = ui.bytes[rec.text..rec.name];
        let lo = if s.anchor_off < s.focus_off { s.anchor_off } else { s.focus_off };
        let hi = if s.anchor_off < s.focus_off { s.focus_off } else { s.anchor_off };
        let clip = kgpui::intersection(tree.nodes[ai].bounds, tree.nodes[ai].mask);
        paint_range_rects(scene, ui, rec, tree.nodes[ai].bounds, clip, txt, lo, hi, st.dark, st.accent);
        return;
    }

    if is_code_line_id(s.anchor_node) && is_code_line_id(s.focus_node) &&
       code_block_key(s.anchor_node) == code_block_key(s.focus_node) {
        let lo_i = if ai < fi { ai } else { fi };
        let hi_i = if ai < fi { fi } else { ai };
        let lo_off = if ai < fi { s.anchor_off } else { s.focus_off };
        let hi_off = if ai < fi { s.focus_off } else { s.anchor_off };
        let blk = code_block_key(s.anchor_node);
        for idx in lo_i..(hi_i + 1) {
            let rec = ui.records[idx];
            if !is_code_line_id(rec.element.id) || code_block_key(rec.element.id) != blk { continue; }
            let txt = ui.bytes[rec.text..rec.name];
            let a: i64 = if idx == lo_i { lo_off } else { 0 };
            let b: i64 = if idx == hi_i { hi_off } else { txt.len };
            let clip = kgpui::intersection(tree.nodes[idx].bounds, tree.nodes[idx].mask);
            paint_range_rects(scene, ui, rec, tree.nodes[idx].bounds, clip, txt, a, b, st.dark, st.accent);
        }
    }
}
