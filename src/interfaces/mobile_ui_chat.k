// KChat Mobile Interface Layer: Flagship Chat Room (WeChat Ergonomics × KChat Zeron Features).
// Supports: All message types (Text/Quote/Image+Progress/File/Voice/LinkCard/MergedCard),
// both-side squircle avatars (tap->Profile), seamless bubble pointers, Reaction pills, inline
// free translation, Pre-Send Live Translation Bar, @Mention picker, Multi-Select bar,
// Hold-to-Talk 3-zone voice overlay, Unicode emoji searchable grid, 8-tile '+' drawer,
// and WeChat-style long-press quick-action popover with 6 instant Reactions.

namespace mobile_ui_chat;

import std;
import src.domain.message;
import src.domain.crypto_pay;
import src.domain.json_codec;
import src.domain.emoji_catalog;
import src.domain.translator;
import src.domain.chat_links;
import src.domain.mobile_nav;
import src.domain.mobile_motion;
import src.application.mobile_media;
import src.application.mobile_delivery;
import src.application.chat_state;
import src.application.mobile_unread;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_host;
import src.interfaces.mobile_theme;

fn is_emoji_only_msg(raw: const u8[:]) -> bool
    ensures raw.len > 0 || !result
{
    if raw.len == 0 || raw.len > 36 { return false; }
    var pos: i64 = 0;
    var cnt: i64 = 0;
    while pos < raw.len {
        let b = raw[pos];
        if b == ' ' || b == '\t' || b == '\r' || b == '\n' { pos += 1; continue; }
        // Emoji UTF-8 lead bytes: 3-byte symbols (0xE2) or 4-byte SMP pictographs (0xF0)
        if b == 0xf0 && pos + 4 <= raw.len {
            pos += 4;
            cnt += 1;
        } else if b == 0xe2 && pos + 3 <= raw.len {
            pos += 3;
            cnt += 1;
        } else {
            return false;
        }
        // Skip variation selector (EF B8 8F) or ZWJ (E2 80 8D) + joined emoji
        while pos + 3 <= raw.len && raw[pos] == 0xef && raw[pos + 1] == 0xb8 && (raw[pos + 2] == 0x8f || raw[pos + 2] == 0x8e) {
            pos += 3;
        }
        if cnt > 3 { return false; }
    }
    return cnt >= 1;
}

fn find_translation(st: const chat_state::KChatState&, mid: const u8[:]) -> i64 {
    for i in st.translations.len {
        if st.translations[i].msg_key[..] == mid && !st.translations[i].hidden { return i as i64; }
    }
    return -1;
}

struct TextRun {
    start: i64 = 0,
    end: i64 = 0,
    height: i32 = 0,
    link: bool = false,
}

fn add_text_run(ui: mobile_theme::MobileUiState&, runs: TextRun[>..]&, mi: i32, disp: const u8[:],
                start: i64, end: i64, link: bool, pt: i32, width: i32, mw: i32&, mh: i32&) {
    if end <= start { return; }
    let text = trim(disp[start..end]);
    if text.len == 0 { return; }
    var w: i32 = 0;
    var h: i32 = 0;
    let icon: i32 = if link { 18 } else { 0 };
    measure_message(ui, (mi % 64 + ((start % 64) as! i32)) % 64, text, pt, width - icon, w, h);
    if link && h < 28 { h = 28; }
    if w + icon > mw { mw = w + icon; }
    mh += h;
    runs.push(TextRun { start: start, end: end, height: h, link: link });
}

fn is_audio_file(name: const u8[:]) -> bool {
    return ends_with(name, ".m4a") || ends_with(name, ".wav") || ends_with(name, ".ogg") || ends_with(name, ".mp3");
}

// Industry-best-practice clipped shimmer bar: soft 3-band feathered highlight glides smoothly
// inside rounded skeleton elements without bleeding outside rounded corners.
fn draw_skeleton_bar(fb: mobile_kmob::FrameBuilder&, x: i32, y: i32, w: i32, h: i32, rad: i32,
                     base_col: u32, sheen_rgb: u32, sweep_milli: i32, reduced_motion: bool) {
    if w <= 0 || h <= 0 { return; }
    mobile_kmob::rect(fb, x, y, w, h, rad, base_col);
    if reduced_motion { return; }
    let band_w = if w / 2 > 44 { w / 2 } else { 44 };
    let sx = x + ((w * sweep_milli) / 1000) - band_w / 2;
    let wing = band_w / 4;
    let core_w = band_w - wing * 2;
    let c_soft = mobile_kmob::rgba(sheen_rgb, 34);
    let c_mid  = mobile_kmob::rgba(sheen_rgb, 68);
    mobile_kmob::clip_push(fb, x, y, w, h, rad);
    mobile_kmob::rect(fb, sx, y, band_w, h, 0, c_soft);
    mobile_kmob::rect(fb, sx + wing, y, core_w, h, 0, c_mid);
    mobile_kmob::clip_pop(fb);
}

// Realistic chat message shimmer skeleton row matching exact real avatar & bubble geometry.
fn draw_chat_skeleton_row(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&, dark: bool,
                          ui: const mobile_theme::MobileUiState&, y: i32, row_idx: i32,
                          is_send: bool, bub_w: i32, line_cnt: i32, is_group: bool, rtl: bool,
                          reduced_motion: bool) -> i32 {
    let av_sz: i32 = 40;
    let align_right = if rtl { !is_send } else { is_send };
    let av_x = if align_right { ui.w - 12 - av_sz } else { 12 };
    let bx = if align_right { ui.w - 12 - av_sz - 10 - bub_w } else { 12 + av_sz + 10 };

    let pulse = mobile_motion::ease_smooth(mobile_motion::skeleton_shimmer_milli(mobile_motion::skeleton_clock_phase(ui.now_ms, row_idx, 130), reduced_motion));
    let sweep = mobile_motion::skeleton_sweep_milli(mobile_motion::skeleton_clock_phase(ui.now_ms, row_idx, 110));

    let av_base = mobile_motion::lerp_rgba(p.tonal, p.tonal_pressed, pulse);
    let bub_bg = if is_send {
        mobile_motion::lerp_rgba(p.tonal, p.tonal_pressed, pulse)
    } else {
        if dark { mobile_motion::lerp_rgba(p.surface, p.tonal, pulse) } else { p.surface }
    };
    let bar_base = if is_send { p.tonal_pressed } else { p.tonal };
    let sheen_rgb: u32 = if dark { 0xffffff } else { 0xffffff };

    var by = y + 4;
    // 40x40dp squircle avatar skeleton
    draw_skeleton_bar(fb, av_x, by, av_sz, av_sz, 8, av_base, sheen_rgb, sweep, reduced_motion);

    // Optional group sender name placeholder above incoming bubble
    let show_sender = !is_send && is_group;
    if show_sender {
        let sx_lbl = if align_right { bx + bub_w - 64 } else { bx + 2 };
        draw_skeleton_bar(fb, sx_lbl, by + 2, 62, 10, 5, av_base, sheen_rgb, sweep, reduced_motion);
        by += 18;
    }

    let bub_h: i32 = if line_cnt >= 2 { 60 } else { 42 };
    if !is_send && !dark {
        mobile_kmob::shadow(fb, bx + 1, by + 2, bub_w - 2, bub_h - 2, 10, 4, p.bubble_shadow);
    }
    if align_right { mobile_kmob::triangle(fb, bx + bub_w - 1, by + 13, 7, 12, 4, bub_bg); }
    else { mobile_kmob::triangle(fb, bx - 6, by + 13, 7, 12, 3, bub_bg); }
    mobile_kmob::rect(fb, bx, by, bub_w, bub_h, 10, bub_bg);

    // Interior shimmering text-line silhouettes
    let inner_w = if bub_w > 28 { bub_w - 24 } else { 20 };
    if line_cnt >= 2 {
        draw_skeleton_bar(fb, bx + 12, by + 13, inner_w, 12, 6, bar_base, sheen_rgb, sweep, reduced_motion);
        let l2_w = (inner_w * 68) / 100;
        let l2_x = if rtl { bx + 12 + (inner_w - l2_w) } else { bx + 12 };
        draw_skeleton_bar(fb, l2_x, by + 34, l2_w, 12, 6, bar_base, sheen_rgb, sweep, reduced_motion);
    } else {
        draw_skeleton_bar(fb, bx + 12, by + 15, inner_w, 12, 6, bar_base, sheen_rgb, sweep, reduced_motion);
    }
    return bub_h + (if show_sender { 18 } else { 0 }) + 16;
}

fn measure_message(ui: mobile_theme::MobileUiState&, index: i32, text: const u8[:],
                   font_pt: i32, width: i32, out_w: i32&, out_h: i32&) {
    if text.len > 512 || text.len == 0 || index < 0 {
        mobile_host::measure_text(text, font_pt, 400, width, out_w, out_h);
        return;
    }
    if ui.chat_measures.len == 0 { ui.chat_measures.resize(256, mobile_theme::ChatMeasure { .. }); }
    let slot = ((index * 31) + (text.len as! i32)) & 255;
    if ui.chat_measures[slot].width == width && ui.chat_measures[slot].font_pt == font_pt &&
       ui.chat_measures[slot].text[..] == text {
        out_w = ui.chat_measures[slot].measured_w;
        out_h = ui.chat_measures[slot].measured_h;
        return;
    }
    mobile_host::measure_text(text, font_pt, 400, width, out_w, out_h);
    ui.chat_measures[slot].text.clear();
    ui.chat_measures[slot].text.append(text);
    ui.chat_measures[slot].width = width;
    ui.chat_measures[slot].font_pt = font_pt;
    ui.chat_measures[slot].measured_w = out_w;
    ui.chat_measures[slot].measured_h = out_h;
}

fn draw_emoji_picker(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                     ui: mobile_theme::MobileUiState&, ey: i32, zh: bool, rtl: bool) {
    let bottom = mobile_nav::keyboard_top(ui.h, ui.safe_bottom, ui.kb_height);
    let ef = ui.focused_field == mobile_theme::MFLD_EMOJI_SEARCH;
    var query: u8[>..] = [];
    query.append(ui.emoji_query[..]);
    if ef { query.append(ui.ime_composing[..]); }
    let group = if query.len > 0 { 0 } else { ui.emoji_group };
    if ui.emoji_cached_group != group || ui.emoji_cached_query[..] != query[..] {
        let _ = emoji_catalog::search(query[..], ui.emoji_hits, emoji_catalog::COUNT, group);
        ui.emoji_cached_group = group;
        ui.emoji_cached_query.clear();
        ui.emoji_cached_query.append(query[..]);
        ui.emoji_page_scroll = 0;
    }
    let reacting = ui.emoji_target.len > 0;
    let hint = if reacting { message::tr(zh, "Search reactions", "搜索表情回应消息") }
        else { message::tr(zh, "Search emoji", "搜索表情，如 笑哭 / fire") };
    mobile_kmob::rect(fb, 12, ey + 8, ui.w - 68, 36, 12, p.surface, if ef { p.primary } else { 0 }, if ef { 1 } else { 0 });
    mobile_theme::draw_search_icon(fb, 29, ey + 26, p.faint);
    mobile_kmob::text(fb, 46, ey + 8, ui.w - 112, 36, if query.len > 0 { query[..] } else { hint }, 14, 400, if query.len > 0 { p.strong } else { p.faint }, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_EMOJI_SEARCH, 12, ey + 2, ui.w - 68, 48, mobile_kmob::ROLE_TEXT_INPUT, "em_search", if query.len > 0 { query[..] } else { hint });
    let close = reacting || query.len > 0 || ef;
    mobile_kmob::text(fb, ui.w - 52, ey + 2, 48, 48, if close { "×" } else { "⌫" }, 21, 500, p.strong, mobile_kmob::ALIGN_CENTER, true, false, true);
    let label = if query.len > 0 { message::tr(zh,"Clear","清空搜索") } else if close { message::tr(zh,"Close","关闭") } else { message::tr(zh,"Backspace","退格") };
    mobile_kmob::add_hit(fb, mobile_theme::ACT_EMOJI_BACKSPACE, 0, ui.w - 52, ey + 2, 48, 48, mobile_kmob::ROLE_BUTTON, "em_bs", label);
    let tabs: const u8[:][10] = ["#", "😀", "👋", "🐻", "🍎", "🚗", "⚽", "💡", "🔣", "🏁"];
    let tab_w = (ui.w - 10) / 10;
    for ti in 10 {
        let i = ti as! i32;
        let x = 5 + tab_w * i;
        if group == i { mobile_kmob::rect(fb, x, ey + 53, tab_w, 34, 10, p.primary_bg); }
        mobile_kmob::text(fb, x, ey + 50, tab_w, 40, tabs[i], 18, 600, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, false, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_EMOJI_GROUP, i, x, ey + 50, tab_w, 40, mobile_kmob::ROLE_BUTTON, "em_group", tabs[i]);
    }
    let top = ey + 94;
    ui.emoji_grid_top = top;
    if bottom <= top { return; }
    let cols: i32 = if ui.w >= 352 { 7 } else { 6 };
    let cw = (ui.w - 16) / cols;
    let height = bottom - top;
    let cnt = ui.emoji_hits.len as! i32;
    let excess = ((cnt + cols - 1) / cols) * 48 - height;
    ui.emoji_scroll_max = if excess > 0 { excess } else { 0 };
    ui.emoji_page_scroll = emoji_catalog::clamp_scroll(ui.emoji_page_scroll, ui.emoji_scroll_max);
    if cnt == 0 {
        mobile_kmob::text(fb, 8, top, ui.w - 16, height, message::tr(zh,"No matching emoji","没有匹配的表情"), 14, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        return;
    }
    mobile_kmob::clip_push(fb, 0, top, ui.w, height);
    let first = ui.emoji_page_scroll / 48;
    for slot in ((height / 48 + 2) * cols) {
        let pos = first * cols + slot;
        if pos >= cnt { break; }
        let x = 8 + pos % cols * cw;
        let y = top + pos / cols * 48 - ui.emoji_page_scroll;
        if y >= bottom { break; }
        let idx = ui.emoji_hits[pos];
        let em = emoji_catalog::glyph_at(idx);
        mobile_kmob::text(fb, x, y, cw, 48, em, 24, 400, p.strong, mobile_kmob::ALIGN_CENTER, true, false, true);
        let y0 = if y < top { top } else { y };
        let y1 = if y + 48 > bottom { bottom } else { y + 48 };
        mobile_kmob::add_hit(fb, mobile_theme::ACT_INSERT_EMOJI, idx, x, y0, cw, y1 - y0, mobile_kmob::ROLE_BUTTON, "em_btn", em);
    }
    mobile_kmob::clip_pop(fb);
}

fn draw_attachment_strip(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                         st: const chat_state::KChatState&, ui: const mobile_theme::MobileUiState&, y: i32, count: i64) {
    let ord = mobile_media::selected(ui.attachment_ordinal,count);
    let idx = chat_state::draft_attachment_index(st,ord);
    if idx < 0 { return; }
    let item = st.draft_attachments[idx];
    let rtl = st.rtl;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    let icon_x = if rtl { ui.w-54 } else { 14 };
    let close_x = if rtl { 6 } else { ui.w-54 };
    let next_x = if rtl { 54 } else { ui.w-102 };
    let label_x: i32 = if rtl && count > 1 { 104 } else { 62 };
    let label_w = if count > 1 { ui.w-166 } else { ui.w-124 };
    mobile_kmob::rect(fb,8,y,ui.w-16,52,10,p.surface);
    let slot = mobile_nav::lru_find(ui.img_lru,item.client_uid[..]);
    if item.image && slot >= 0 && ui.img_lru.slots[slot].ready {
        mobile_kmob::image(fb,icon_x,y+6,40,40,6,ui.img_lru.slots[slot].image_id);
    } else {
        mobile_kmob::rect(fb,icon_x,y+6,40,40,6,p.tonal_pressed);
        mobile_theme::draw_plus_tile_icon(fb,if item.image { 0 } else { 2 },icon_x+20,y+26,p.primary_fg);
    }
    mobile_kmob::text(fb,label_x,y+4,label_w,22,item.name[..],14,500,p.strong,al,true,rtl,true);
    mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,label_x,y+4,label_w,22,"draft_file",item.name[..]);
    var detail: u8[>..] = [];
    if item.failed { detail.append(message::tr(st.zh,"Not confirmed","未确认发送")); }
    else if item.sending && item.id == st.draft_upload_id {
        if st.draft_publish_uid.len > 0 { detail.append(message::tr(st.zh,"Confirming…","等待确认…")); }
        else { detail.append(message::tr(st.zh,"Uploading ","上传中 ")); format(detail,st.att_upload_pct); detail.push('%'); }
    } else if item.sending { detail.append(message::tr(st.zh,"Queued","等待上传")); }
    else if item.size < 1024 { format(detail,item.size); detail.append(" B"); }
    else { format(detail,(item.size+1023)/1024); detail.append(" KiB"); }
    mobile_kmob::text(fb,label_x,y+26,label_w,21,detail[..],12,400,if item.failed { p.danger } else { p.muted },al,true,rtl,true);
    mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,label_x,y+26,label_w,21,"draft_status",detail[..]);
    if count > 1 {
        let pos = str(ord+1,"/",count);
        mobile_kmob::text(fb,next_x,y,34,52,pos[..],13,500,p.primary_fg,mobile_kmob::ALIGN_CENTER,true,false,true);
        mobile_theme::draw_chevron_small(fb,next_x+38,y+26,p.primary_fg,false);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_NEXT_ATTACHMENT,item.id as! i32,next_x,y,48,52,mobile_kmob::ROLE_BUTTON,"draft_next",message::tr(st.zh,"Next attachment","下一项"));
    }
    if !item.sending {
        let cx = close_x+24;
        mobile_kmob::line(fb,cx-6,y+20,cx+6,y+32,17,p.muted);
        mobile_kmob::line(fb,cx+6,y+20,cx-6,y+32,17,p.muted);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_REMOVE_ATTACHMENT,item.id as! i32,close_x,y,48,52,mobile_kmob::ROLE_BUTTON,"draft_remove",message::tr(st.zh,"Remove","移除"));
    }
}

fn remember_position(st: chat_state::KChatState&, ui: const mobile_theme::MobileUiState&) {
    if st.located.len > 0 || st.mention_seek.kind > 0 || st.finding || st.jump_pending || ui.jump_id.len > 0 ||
       ui.restoring_row || ui.chat_tail_channel != st.active_ch_type || ui.chat_tail_target[..] != st.active_target[..] { return; }
    chat_state::save_scroll(st,ui.chat_scroll_y,ui.reading_id[..],ui.reading_top);
}

fn enter_conversation(st: chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    mobile_unread::begin(ui.unread,st);
    ui.scroll_vel = 0;
    ui.chat_scroll_y = 0;
    ui.jump_id.clear();
    ui.chat_tail_id.clear();
    ui.reading_id.clear();
    ui.restoring_row = false;
    let restore = st.scroll_restore_pending && !st.finding && st.mention_seek.kind == 0;
    st.scroll_restore_pending = false;
    if !restore { return; }
    for pos in st.scroll_offsets {
        if pos.target[..] != st.active_target[..] || pos.channel != st.active_ch_type { continue; }
        if pos.offset_y > 2 { ui.chat_scroll_y = pos.offset_y as! i32; }
        ui.reading_id = pos.anchor_id;
        ui.reading_top = pos.anchor_top;
        ui.restoring_row = ui.reading_id.len > 0;
        break;
    }
}

fn render_chat_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                      st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let dark = mobile_theme::effective_dark(st, ui);
    let body_pt = mobile_theme::scaled_pt(15, st.font_size_level);

    // The editor is a real multiline control. Measure the committed draft and
    // the current IME preedit before computing the dock layout so the dock and
    // message list move together instead of clipping the second line.
    var draft_text: u8[>..] = [];
    let left,right = chat_state::draft_range(st);
    let preedit = ui.focused_field == mobile_theme::MFLD_COMPOSER && ui.ime_composing.len > 0;
    let split = if preedit { left } else { chat_state::cursor_at(st) };
    draft_text.append(st.in_composer[..split]);
    if preedit { draft_text.append(ui.ime_composing[..]); }
    var draft_shown: u8[>..] = [];
    draft_shown.append(draft_text[..]);
    if ui.focused_field == mobile_theme::MFLD_COMPOSER || ui.emoji_sheet_open { draft_shown.append("▏"); }
    let tail = if preedit { right } else { split };
    draft_text.append(st.in_composer[tail..]);
    draft_shown.append(st.in_composer[tail..]);
    let draft_len = draft_text.len;
    let files = chat_state::draft_attachment_count(st);
    let busy = files > 0 && chat_state::draft_attachment_busy(st);
    let has_draft = draft_len > 0 || files > 0;
    let speech = chat_state::current_speech_limit(st,ui.now_ms);
    let muted = speech != 0;
    let send_w: i32 = if has_draft || muted { 56 } else { 32 };
    let slot4_x = ui.w - 10 - send_w;
    let em_cx = slot4_x - 22;
    let inp_x: i32 = 46;
    let inp_w = em_cx - 20 - inp_x;
    let text_pad: i32 = if draft_len > 0 { 34 } else { 10 };
    let text_max_w = if inp_w - 10 - text_pad > 32 { inp_w - 10 - text_pad } else { 32 };
    var measured_input_h: i32 = 0;
    if draft_shown.len > 0 && !ui.voice_mode {
        var measured_w: i32 = 0;
        mobile_host::measure_text(draft_shown[..], 15, 400, text_max_w, measured_w, measured_input_h);
    }
    let desired_h = mobile_nav::clamp_composer_input_height(measured_input_h);

    // Smooth spring-morphed contextual bar & tray height (zero jump when opening/closing trays or bars!)
    let anim_ready = ui.motion.last_tick_ms > 0;
    let rep_p: i32 = if anim_ready { ui.motion.reply_p } else if st.has_reply || st.has_editing { 1000 } else { 0 };
    let dtr_p: i32 = if anim_ready { ui.motion.draft_tr_p } else if st.draft_tr_open { 1000 } else { 0 };
    let men_p: i32 = if anim_ready { ui.motion.mention_p } else if ui.mention_bar_open && st.active_ch_type == 2 { 1000 } else { 0 };
    let target_tray_h: i32 = if ui.multi_select_mode { 0 }
        else if ui.plus_sheet_open { 236 + ui.safe_bottom }
        else if ui.emoji_sheet_open { mobile_theme::emoji_tray_height(ui) }
        else { ui.kb_height };
    let tray_h: i32 = if ui.kb_height > 0 && !ui.plus_sheet_open { target_tray_h } else if anim_ready && ui.motion.tray_h_inited {
        if ui.motion.tray_h_cur < 0 { 0 } else if ui.motion.tray_h_cur > 1200 { 1200 } else { ui.motion.tray_h_cur }
    } else {
        target_tray_h
    };
    // Reserve the typing row before optional strips in landscape and split screen.
    let bottom = mobile_nav::keyboard_top(ui.h, ui.safe_bottom, tray_h);
    let available = bottom - ui.safe_top - mobile_nav::HEADER_H_PT;
    let input_h = if available >= desired_h + 20 { desired_h }
        else if available >= mobile_nav::COMPOSER_MIN_PT { available - 20 }
        else { mobile_nav::COMPOSER_INPUT_MIN_PT };
    let space = mobile_nav::strip_room(available,input_h);
    let mute_h: i32 = if muted && space >= 28 { 28 } else { 0 };
    let strip = space-mute_h;
    let file_h: i32 = if files > 0 && strip >= 60 { 60 } else { 0 };
    let room = strip-file_h;
    let rep_h = if room >= 32 { (32 * mobile_motion::ease_ios_decel(rep_p)) / 1000 } else { 0 };
    let men_h = if room >= rep_h + 42 { (42 * mobile_motion::ease_ios_decel(men_p)) / 1000 } else { 0 };
    let dtr_h = if room >= rep_h + men_h + 86 { (86 * mobile_motion::ease_ios_decel(dtr_p)) / 1000 } else { 0 };
    let mut_comp = if ui.multi_select_mode { 58 } else { input_h + 20 + mute_h + file_h + rep_h + dtr_h + men_h };
    let lay = mobile_nav::compute_chat_layout(ui.h, ui.safe_top, bottom, mut_comp);
    // Opaque full-screen chat canvas guarantees zero bleed-through during Push/Pop/Edge-Swipe parallax
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);

    // 1. Centered Zeron Chat Header: < | Name (N) / Typing | •••
    let hh = lay.header_h;
    mobile_kmob::rect(fb, 0, 0, ui.w, lay.header_y + hh, 0, p.bar);
    mobile_kmob::line(fb, 0, lay.header_y + hh - 1, ui.w, lay.header_y + hh - 1, 6, p.divider);

    if ui.multi_select_mode {
        let c_lbl = message::tr(zh, "Cancel", "取消");
        mobile_kmob::text(fb, 12, lay.header_y, 64, hh, c_lbl, 15, 500, p.link, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_MULTI_EXIT, 0, 4, lay.header_y, 76, hh, mobile_kmob::ROLE_BUTTON, "multi_cancel", c_lbl);
        var mt: u8[>..] = [];
        format(mt, st.selected_mids.len);
        mt.append(message::tr(zh, " selected", " 条已选"));
        mobile_kmob::text(fb, 80, lay.header_y, ui.w - 160, hh, mt[..], 16, 600, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    } else {
        let bx_hdr = if rtl { ui.w - 46 } else { 4 };
        mobile_theme::draw_back_chevron(fb, bx_hdr + 20, lay.header_y + hh / 2, p.strong, rtl);
        let back_label = if st.lang == message::LANG_FA { "بازگشت" } else { message::tr(zh, "Back", "返回") };
        mobile_kmob::add_hit(fb, mobile_theme::ACT_CHAT_UP, 0, if rtl { ui.w - 48 } else { 0 }, lay.header_y, 48, hh, mobile_kmob::ROLE_BUTTON, "chat_back", back_label);

        var typing_s: u8[>..] = [];
        let is_typing = chat_state::typing_label_for(st, st.active_target[..], st.active_ch_type, ui.now_ms, typing_s);
        var hdr_name: u8[>..] = [];
        if is_typing && typing_s.len > 0 {
            hdr_name.append(typing_s[..]);
        } else {
            let ct = chat_state::resolve_conv_title(st, st.active_target[..], st.active_ch_type, st.active_title[..]);
            hdr_name.append(ct);
            if st.active_ch_type == 2 && st.group_members.len > 0 {
                hdr_name.append(" ("); format(hdr_name, st.group_members.len); hdr_name.push(')');
            }
        }
        let offline = !st.demo && !st.ws_connected;
        mobile_kmob::text(fb, 56, lay.header_y, ui.w - 112, if offline { hh - 16 } else { hh }, hdr_name[..], 17, 600, if is_typing { p.primary_fg } else { p.strong }, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        if offline {
            var status_buf: u8[>..] = [];
            if ui.redial_busy { status_buf.append(message::tr(zh,"Reconnecting…","正在重连…")); }
            else if st.ws_last_error.len > 0 {
                status_buf.append(message::tr(zh,"Tap to retry · ","点击重连 · "));
                status_buf.append(st.ws_last_error[..]);
            } else { status_buf.append(message::tr(zh,"Offline · Tap to retry","已断开 · 点击重连")); }
            let status = status_buf[..];
            mobile_kmob::text(fb,56,lay.header_y+hh-21,ui.w-112,18,status,11,500,p.link,mobile_kmob::ALIGN_CENTER,true,rtl,true);
            if !ui.redial_busy {
                mobile_kmob::add_hit(fb,mobile_theme::ACT_RECONNECT,0,56,lay.header_y,ui.w-112,hh,mobile_kmob::ROLE_BUTTON,"chat_reconnect",status);
            }
        }

        let more_cx = if rtl { 26 } else { ui.w - 26 };
        mobile_theme::draw_more_dots(fb, more_cx, lay.header_y + hh / 2, p.strong);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_CHAT_INFO, 0, more_cx - 20, lay.header_y, 40, hh, mobile_kmob::ROLE_BUTTON, "chat_info", "Info");
    }

    // Optional slim Pinned Notice / Group Announcement banner
    var list_y = lay.list_y;
    var list_h = lay.list_h;
    let has_notice = (st.top_msg_text.len > 0) || (st.active_ch_type == 2 && st.group_announce.len > 0);
    if has_notice && list_h > 80 {
        let notice_txt = if st.top_msg_text.len > 0 { st.top_msg_text[..] } else { st.group_announce[..] };
        let notice_pfx = if st.top_msg_text.len > 0 { message::tr(zh, "Pinned: ", "置顶：") } else { message::tr(zh, "Notice: ", "群公告：") };
        mobile_kmob::rect(fb, 0, list_y, ui.w, 32, 0, p.surface);
        mobile_kmob::text(fb, 14, list_y, ui.w - 28, 32, str(notice_pfx, notice_txt)[..], 12, 500, p.muted, if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, rtl, true);
        mobile_kmob::line(fb, 0, list_y + 31, ui.w, list_y + 31, 6, p.divider);
        mobile_kmob::add_hit(fb, if st.top_msg_id.len > 0 { mobile_theme::ACT_LOCATE_PIN } else { mobile_theme::ACT_OPEN_CHAT_INFO }, 0, 0, list_y, ui.w, 32, mobile_kmob::ROLE_BUTTON, "chat_notice", notice_txt);
        list_y += 32;
        list_h -= 32;
    }

    // Bottom-relative scrolling. Even a system row takes 30dp, so this
    // suffix covers the viewport plus overscan without truncating older pages.
    let divider = mobile_unread::resolve(ui.unread,st);
    var earlier = true;
    let seek = ui.jump_id.len > 0;
    let restore = !seek && ui.restoring_row;
    let wanted = if restore { ui.reading_id[..] } else { ui.jump_id[..] };
    let row_limit = mobile_nav::chat_row_limit(ui.chat_scroll_y, if list_h > 0 { list_h } else { 0 });
    var vis_idx: i32[>..] = [];
    var vis_cnt: i32 = 0;
    let msg_cnt: i32 = st.messages.len as! i32;
    var scan_i: i32 = msg_cnt - 1;
    var looking = seek || restore;
    let preserve = !restore && !seek && ui.chat_scroll_y > 2 && ui.chat_tail_id.len > 0 &&
        ui.chat_tail_channel == st.active_ch_type && ui.chat_tail_target[..] == st.active_target[..];
    // Include a batch arriving between two frames even if it exceeds the overscan.
    var remaining = row_limit;
    if preserve && st.messages.len > ui.chat_tail_count { remaining += st.messages.len - ui.chat_tail_count; }
    while scan_i >= 0 && (vis_cnt < remaining || looking) {
        let m = st.messages[scan_i];
        if m.channel_type == st.active_ch_type && m.conv_target[..] == st.active_target[..] {
            if st.context_gap && !m.context_only { scan_i -= 1; continue; }
            if looking && m.msg_id[..] == wanted {
                looking = false;
                remaining = vis_cnt + row_limit;
            }
            vis_idx.push(scan_i);
            vis_cnt += 1;
        }
        scan_i -= 1;
    }
    var li: i32 = 0; var ri: i32 = vis_cnt - 1;
    while li < ri {
        let tmp = vis_idx[li];
        vis_idx[li] = vis_idx[ri];
        vis_idx[ri] = tmp;
        li += 1; ri -= 1;
    }
    let span: i32 = vis_cnt;
    let av_sz: i32 = 40;
    let chk_pad: i32 = if ui.multi_select_mode { 32 } else { 0 };
    let max_bub_w: i32 = ui.w - (12 + av_sz + 10) * 2 - chk_pad;

    var row_hs: i32[>..] = [];
    row_hs.resize(span, 0);
    var bub_ws: i32[>..] = [];
    bub_ws.resize(span, 0);
    var bub_hs: i32[>..] = [];
    bub_hs.resize(span, 0);
    var show_time: bool[>..] = [];
    show_time.resize(span, false);
    var total_h: i32 = 16;
    var prev_ts: i64 = -1;
    var runs: TextRun[>..] = [];
    var run_base: i64[>..] = [];
    var previews: i64[>..] = [];
    previews.resize(span,-1);

    for idx in span {
        run_base.push(runs.len);
        let mi = vis_idx[idx];
        let m = st.messages[mi];
        if idx == 0 || (m.msg_time > 0 && prev_ts > 0 && (m.msg_time - prev_ts) >= 300000) {
            show_time[idx] = true;
            prev_ts = m.msg_time;
        }
        let time_extra: i32 = (if show_time[idx] { 34 } else { 0 }) + (if mi == divider { 28 } else { 0 });
        if m.is_recalled || m.msg_type[..] == message::MSG_SYS {
            row_hs[idx] = 30 + time_extra;
            total_h += row_hs[idx];
            continue;
        }
        let react_cnt = chat_state::count_reactions(st, m.msg_id[..]);
        let react_extra: i32 = if react_cnt > 0 { 26 } else { 0 };

        if m.msg_type[..] == message::MSG_IMG {
            bub_ws[idx] = if max_bub_w > 200 { 200 } else { max_bub_w };
            bub_hs[idx] = 156;
        } else if m.msg_type[..] == message::MSG_FILE && is_audio_file(m.file_name[..]) {
            bub_ws[idx] = 132;
            bub_hs[idx] = av_sz;
        } else if m.msg_type[..] == message::MSG_FILE {
            bub_ws[idx] = if max_bub_w > 228 { 228 } else { max_bub_w };
            bub_hs[idx] = 68;
        } else if m.msg_type[..] == message::MSG_MERGE {
            bub_ws[idx] = if max_bub_w > 236 { 236 } else { max_bub_w };
            bub_hs[idx] = 88;
        } else if m.msg_type[..] == message::MSG_TRANSFER || m.msg_type[..] == message::MSG_RED_PACKET {
            bub_ws[idx] = if max_bub_w > 236 { 236 } else { max_bub_w };
            bub_hs[idx] = 84;
        } else {
            let disp = if m.text.len > 0 { m.text[..] }
                else if m.file_name.len > 0 { m.file_name[..] }
                else { "[Message]" };
            var mw: i32 = 0; var mh: i32 = 0;
            var a: i64 = 0;
            var b: i64 = 0;
            var cursor: i64 = 0;
            if m.msg_type[..] == message::MSG_TEXT && m.text.len > 0 {
                while chat_links::next_link(disp,cursor,a,b) {
                    if cursor == 0 { previews[idx] = chat_state::find_link_preview(st, disp[a..b]); }
                    add_text_run(ui,runs,mi,disp,cursor,a,false,body_pt,max_bub_w-24,mw,mh);
                    // Keep closing punctuation visually attached, but outside the URL passed to Android.
                    var visual_end = b;
                    while visual_end < disp.len {
                        let c = disp[visual_end];
                        if c == '.' || c == ',' || c == '!' || c == '?' || c == ')' || c == ';' || c == 39 {
                            visual_end += 1;
                        } else if c >= 128 && chat_links::delimiter(disp,visual_end) {
                            visual_end += 3;
                        } else { break; }
                    }
                    add_text_run(ui,runs,mi,disp,a,visual_end,true,body_pt,max_bub_w-24,mw,mh);
                    cursor = visual_end;
                }
            }
            let eff_pt: i32 = if m.msg_type[..] == message::MSG_TEXT && !m.is_edited && is_emoji_only_msg(disp) { 26 } else { body_pt };
            if cursor == 0 {
                measure_message(ui, mi, disp, eff_pt, max_bub_w - 24, mw, mh);
            } else {
                add_text_run(ui,runs,mi,disp,cursor,disp.len,false,body_pt,max_bub_w-24,mw,mh);
            }
            var bw = mw + 24;
            if bw < 48 { bw = 48; }
            if bw > max_bub_w { bw = max_bub_w; }
            var bh = mh + 20;
            if bh < av_sz { bh = av_sz; }
            if m.reply_preview.len > 0 { bh += 30; if bw < 156 { bw = if max_bub_w < 156 { max_bub_w } else { 156 }; } }
            let ti = find_translation(st, m.msg_id[..]);
            if ti >= 0 && st.translations[ti].translated.len > 0 {
                var tw2: i32 = 0; var th2: i32 = 0;
                mobile_host::measure_text(st.translations[ti].translated[..], 13, 400, max_bub_w - 24, tw2, th2);
                bh += th2 + 30;
                if tw2 + 24 > bw { bw = if tw2 + 24 > max_bub_w { max_bub_w } else { tw2 + 24 }; }
            }
            if previews[idx] >= 0 {
                let lpi = previews[idx];
                if lpi >= 0 && st.link_previews[lpi].title.len > 0 {
                    bh += 62;
                    if bw < 216 { bw = if 216 > max_bub_w { max_bub_w } else { 216 }; }
                }
            }
            bub_ws[idx] = bw;
            bub_hs[idx] = bh;
        }
        let name_extra: i32 = if !m.is_send && st.active_ch_type == 2 { 18 } else { 0 };
        let status_h: i32 = if !ui.multi_select_mode && mobile_delivery::visible(m) { 48 } else { 0 };
        row_hs[idx] = status_h + bub_hs[idx] + name_extra + react_extra + (if m.is_edited { 18 } else { 0 }) + mobile_nav::message_spacing(st.compact_density) + time_extra;
        total_h += row_hs[idx];
    }

    run_base.push(runs.len);
    let loading_initial = (span == 0) && (st.history_busy || (!st.demo && !st.ws_connected));
    let loading_older = (span > 0) && st.history_busy;
    let top_skel_h: i32 = if loading_older { 132 } else if span > 0 && st.history_before > 0 { 36 } else { 0 };
    if top_skel_h > 0 { total_h += top_skel_h; }

    ui.chat_scroll_max = if total_h > list_h { total_h - list_h } else { 0 };
    if preserve && span > 0 && st.messages[vis_idx[span-1]].msg_id[..] != ui.chat_tail_id[..] {
        var appended: i32 = 0;
        for pos in span {
            let idx = span - 1 - pos;
            if st.messages[vis_idx[idx]].msg_id[..] == ui.chat_tail_id[..] {
                ui.chat_scroll_y = mobile_nav::anchored_scroll(ui.chat_scroll_y,appended,ui.chat_scroll_max);
                break;
            }
            appended += row_hs[idx];
        }
    }
    ui.chat_tail_count = st.messages.len;
    ui.chat_tail_target = st.active_target;
    ui.chat_tail_channel = st.active_ch_type;
    if span > 0 { ui.chat_tail_id = st.messages[vis_idx[span-1]].msg_id; }
    else { ui.chat_tail_id.clear(); }
    if (seek || restore) && !looking && list_h > 0 {
        // In a scrolling list the entire 16dp in total_h follows the last row.
        var below: i32 = 16;
        for pos in span {
            let idx = span - 1 - pos;
            if st.messages[vis_idx[idx]].msg_id[..] == wanted {
                ui.chat_scroll_y = if restore {
                    mobile_nav::restored_offset(below,row_hs[idx],ui.reading_top,list_h,ui.chat_scroll_max)
                } else if seek && vis_idx[idx] == divider && ui.unread.visited {
                    mobile_nav::restored_offset(below,row_hs[idx],8,list_h,ui.chat_scroll_max)
                } else { below + row_hs[idx] / 2 - list_h / 2 };
                break;
            }
            below += row_hs[idx];
        }
        ui.jump_id.clear();
    }
    if list_h > 0 && (!restore || !loading_initial) {
        ui.restoring_row = false;
        ui.reading_id.clear();
        ui.chat_scroll_y = mobile_nav::clamp_scroll(ui.chat_scroll_y, ui.chat_scroll_max);
    }

    fb.hit_top = list_y;
    fb.hit_bottom = list_y + list_h;
    mobile_kmob::clip_push(fb, 0, list_y, ui.w, list_h, 0);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_DISMISS_KB, 0, 0, list_y, ui.w, list_h, mobile_kmob::ROLE_REGION, "", "");

    if loading_initial {
        // Full-canvas Chat Shimmer Skeleton (6 natural alternating incoming/outgoing rows)
        let sk_y0 = list_y + 14;
        let sk_ph0 = mobile_motion::skeleton_clock_phase(ui.now_ms, 0, 0);
        let p_pill = mobile_motion::ease_smooth(mobile_motion::skeleton_shimmer_milli(sk_ph0, st.reduced_motion));
        let pill_col = if dark {
            mobile_motion::lerp_rgba(mobile_kmob::rgba(0x22242d), mobile_kmob::rgba(0x2c2f3b), p_pill)
        } else {
            mobile_motion::lerp_rgba(mobile_kmob::rgba(0xe5e8ef), mobile_kmob::rgba(0xeff2f7), p_pill)
        };
        draw_skeleton_bar(fb, (ui.w - 86) / 2, sk_y0, 86, 14, 7, pill_col, 0xffffff, mobile_motion::skeleton_sweep_milli(sk_ph0), st.reduced_motion);
        var sy = sk_y0 + 28;
        let sk_send: bool[6]  = [false, true, false, false, true, false];
        let sk_pct:  i32[6]   = [82, 54, 90, 48, 74, 66];
        let sk_line: i32[6]   = [2, 1, 2, 1, 2, 1];
        let is_grp = st.active_ch_type == 2;
        for si in 6 {
            if sy > list_y + list_h { break; }
            var bw = (max_bub_w * sk_pct[si]) / 100;
            if bw < 96 { bw = 96; }
            if bw > max_bub_w { bw = max_bub_w; }
            sy += draw_chat_skeleton_row(fb, p, dark, ui, sy, si as! i32, sk_send[si], bw, sk_line[si], is_grp, rtl, st.reduced_motion);
        }
    } else if span == 0 {
        mobile_kmob::text(fb, 32, list_y + list_h / 3, ui.w - 64, 24, message::tr(zh, "No messages yet · Say hello", "暂无消息 · 开始聊天吧"), 14, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    }

    var cy = if total_h < list_h {
        list_y + 8
    } else {
        list_y + list_h - total_h + ui.chat_scroll_y
    };

    // Paginated Load-Older Top Shimmer Skeleton (2 compact rows) or Load Earlier hint
    if loading_older {
        let bw1 = (max_bub_w * 72) / 100;
        let bw2 = (max_bub_w * 54) / 100;
        let h1 = draw_chat_skeleton_row(fb, p, dark, ui, cy, 0, false, if bw1 < 96 { 96 } else { bw1 }, 2, st.active_ch_type == 2, rtl, st.reduced_motion);
        let _ = draw_chat_skeleton_row(fb, p, dark, ui, cy + h1, 1, true, if bw2 < 88 { 88 } else { bw2 }, 1, st.active_ch_type == 2, rtl, st.reduced_motion);
        cy += top_skel_h;
    } else if top_skel_h > 0 {
        mobile_kmob::text(fb, 24, cy + 6, ui.w - 48, 22, message::tr(zh, "Pull down to load earlier messages", "下拉加载更早消息"), 12, 400, p.faint, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        cy += top_skel_h;
    }

    var tbuf: u8[>..] = [];
    let now_ref = if ui.now_ms > 0 { ui.now_ms } else { 1730000000000 };
    let my_name = if st.session.nickname.len > 0 { st.session.nickname[..] } else { "A" };

    for idx in span {
        let mi = vis_idx[idx];
        let m = st.messages[mi];
        let rh = row_hs[idx];
        if mi == divider { earlier = cy + (if show_time[idx] { 34 } else { 0 }) + 14 < list_y; }
        if list_h > 0 && cy + rh > list_y && cy < list_y + list_h {
            if ui.reading_id.len == 0 && m.msg_id.len > 0 {
                ui.reading_id = m.msg_id;
                ui.reading_top = cy - list_y;
            }
            if st.located.len > 0 && st.located[..] == m.msg_id[..] {
                mobile_kmob::rect(fb, 0, cy, ui.w, rh, 0, p.tonal);
            }
            var ycur = cy;
            if show_time[idx] {
                var d_full: u8[>..] = [];
                if m.msg_time > 0 {
                    let ds = chat_state::history_date(chat_state::history_day(m.msg_time), now_ref, zh);
                    d_full.append(ds[..]);
                    tbuf.clear();
                    chat_state::format_time_short(m.msg_time, tbuf);
                    if tbuf.len > 0 { d_full.push(' '); d_full.append(tbuf[..]); }
                } else {
                    d_full.append(message::tr(zh, "Just now", "刚刚"));
                }
                mobile_kmob::text(fb, 24, ycur + 7, ui.w - 48, 20, d_full[..], 12, 400, p.faint, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                ycur += 34;
            }
            if mi == divider {
                let label = message::tr(zh,"New messages","以下为新消息");
                let mid = ui.w / 2;
                if ui.w > 180 {
                    mobile_kmob::line(fb,24,ycur+14,mid-55,ycur+14,7,p.divider);
                    mobile_kmob::line(fb,mid+55,ycur+14,ui.w-24,ycur+14,7,p.divider);
                }
                mobile_kmob::text(fb,12,ycur,ui.w-24,28,label,12,500,p.link,mobile_kmob::ALIGN_CENTER,true,rtl,true);
                if fb.accept_hits && ycur >= list_y && ycur+28 <= list_y+list_h {
                    mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,12,ycur,ui.w-24,28,"chat_unread_divider",label);
                }
                ycur += 28;
            }

            if m.is_recalled || m.msg_type[..] == message::MSG_SYS {
                let stxt = if m.is_recalled { message::tr(zh, "Message recalled", "撤回了一条消息") } else { m.text[..] };
                mobile_kmob::text(fb, 24, ycur + 5, ui.w - 48, 20, stxt, 12, 400, p.faint, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                cy += rh;
                continue;
            }

            let bw = bub_ws[idx];
            let bub_h = bub_hs[idx];
            let align_right = if rtl { !m.is_send } else { m.is_send };
            let bx = if align_right { ui.w - 12 - av_sz - 10 - bw } else { 12 + chk_pad + av_sz + 10 };
            var by = ycur + 4;

            // Multi-select checkbox on left
            if ui.multi_select_mode {
                let sel = chat_state::is_msg_selected(st, m.msg_id[..]);
                mobile_kmob::rect(fb, 12, by + 10, 20, 20, 10, if sel { p.primary } else { p.surface }, if sel { p.primary } else { p.faint }, 1);
                if sel { mobile_theme::draw_check_icon(fb, 22, by + 20, p.primary_on, false); }
                mobile_kmob::add_hit(fb, mobile_theme::ACT_MSG_MULTI_TOGGLE, mi, 0, by, ui.w, bub_h + 8, mobile_kmob::ROLE_BUTTON, "msel", if m.text.len > 0 { m.text[..] } else { m.file_name[..] });
            }

            // Both-side top-aligned 40x40dp squircle avatar (tappable -> Profile Card!)
            let av_x = if align_right { ui.w - 12 - av_sz } else { 12 + chk_pad };
            if m.is_send {
                mobile_theme::draw_avatar(fb, p, st, ui, av_x, by, av_sz, st.session.user_id[..], my_name, false);
                if !ui.multi_select_mode {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_PROFILE, -2, av_x, by, av_sz, av_sz, mobile_kmob::ROLE_BUTTON, "av_self", my_name);
                }
            } else {
                let sname = chat_state::resolve_user_name(st, m.sender_id[..], m.sender_name[..], st.active_ch_type == 2);
                mobile_theme::draw_avatar(fb, p, st, ui, av_x, by, av_sz, m.sender_id[..], sname, false);
                if !ui.multi_select_mode {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_PROFILE, mi, av_x, by, av_sz, av_sz, mobile_kmob::ROLE_BUTTON, "av_peer", sname);
                }
            }

            if !m.is_send && st.active_ch_type == 2 {
                let sname = chat_state::resolve_user_name(st, m.sender_id[..], m.sender_name[..], true);
                mobile_kmob::text(fb, bx + 2, by, bw, 16, sname, 12, 400, p.muted, if align_right { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, rtl, true);
                by += 18;
            }

            let tap_act = if ui.multi_select_mode { mobile_theme::ACT_MSG_MULTI_TOGGLE }
                else if mobile_delivery::visible(m) { mobile_theme::ACT_RETRY_MSG } else { mobile_theme::ACT_DISMISS_KB };

            if m.msg_type[..] == message::MSG_IMG {
                let slot_i = mobile_nav::lru_find(ui.img_lru, m.msg_id[..]);
                mobile_kmob::rect(fb, bx, by, bw, bub_h, 10, p.surface);
                if slot_i >= 0 && ui.img_lru.slots[slot_i].ready && ui.img_lru.slots[slot_i].image_id > 0 {
                    mobile_kmob::image(fb, bx, by, bw, bub_h, 10, ui.img_lru.slots[slot_i].image_id, mobile_kmob::FIT_COVER);
                } else {
                    mobile_kmob::text(fb, bx, by, bw, bub_h, message::tr(zh, "Loading photo…", "图片加载中…"), 13, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                }
                // Live upload progress bar overlay when sending image
                if st.att_upload_pct > 0 && st.att_upload_pct < 100 && m.is_send && idx == span - 1 {
                    mobile_kmob::rect(fb, bx + 16, by + bub_h - 16, bw - 32, 6, 3, mobile_kmob::rgba(0x000000, 120));
                    let fill_w = ((bw - 32) * st.att_upload_pct) / 100;
                    mobile_kmob::rect(fb, bx + 16, by + bub_h - 16, fill_w, 6, 3, p.primary);
                }
                if !ui.multi_select_mode {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_IMAGE, mi, bx, by, bw, bub_h, mobile_kmob::ROLE_BUTTON, "msg_img", if m.file_name.len > 0 { m.file_name[..] } else { "Image" }, mobile_theme::ACT_MSG_ACTION_MENU);
                }
            } else if m.msg_type[..] == message::MSG_FILE && is_audio_file(m.file_name[..]) {
                let bfill = if m.is_send { p.bubble_out } else { p.bubble_in };
                let bcol = if m.is_send { p.bubble_out_ink } else { p.strong };
                if align_right { mobile_kmob::triangle(fb, bx + bw - 1, by + 13, 6, 12, 4, bfill); }
                else { mobile_kmob::triangle(fb, bx - 5, by + 13, 6, 12, 3, bfill); }
                mobile_kmob::rect(fb, bx, by, bw, bub_h, 10, bfill);
                let playing = ui.voice_playback.mid.len > 0 && ui.voice_playback.mid[..] == m.msg_id[..];
                mobile_theme::draw_voice_wave_icon(fb, bx + 22, by + bub_h / 2, bcol);
                let vlbl = if playing && ui.voice_playback.seq > 0 { message::tr(zh,"Loading…","加载中…") } else if playing { message::tr(zh, "Playing…", "播放中…") } else { message::tr(zh, "Voice clip", "语音消息") };
                mobile_kmob::text(fb, bx + 42, by, bw - 52, bub_h, vlbl, 14, 500, bcol, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                if !ui.multi_select_mode {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_PLAY_VOICE, mi, bx, by, bw, bub_h, mobile_kmob::ROLE_BUTTON, "msg_voice", vlbl, mobile_theme::ACT_MSG_ACTION_MENU);
                }
            } else if m.msg_type[..] == message::MSG_FILE {
                mobile_kmob::rect(fb, bx, by, bw, bub_h, 10, p.surface, p.divider, 1);
                let fnm = if m.file_name.len > 0 { m.file_name[..] } else { "file.bin" };
                mobile_kmob::rect(fb, bx + bw - 48, by + 14, 36, 40, 6, p.primary_bg);
                mobile_theme::draw_plus_tile_icon(fb, 2, bx + bw - 30, by + 34, p.primary_fg);
                mobile_kmob::text(fb, bx + 12, by + 12, bw - 68, 22, fnm, 14, 500, p.strong, mobile_kmob::ALIGN_LEFT, true, false, true);
                var sz_s: u8[>..] = [];
                message::format_bytes(m.file_size, sz_s);
                mobile_kmob::text(fb, bx + 12, by + 38, bw - 68, 18, sz_s[..], 12, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, false, true);
                if !ui.multi_select_mode {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_FILE_MSG, mi, bx, by, bw, bub_h, mobile_kmob::ROLE_BUTTON, "msg_file", fnm, mobile_theme::ACT_MSG_ACTION_MENU);
                }
            } else if m.msg_type[..] == message::MSG_MERGE {
                mobile_kmob::rect(fb, bx, by, bw, bub_h, 10, p.surface, p.divider, 1);
                let mtitle = if m.text.len > 0 { m.text[..] } else { message::tr(zh, "Chat History", "聊天记录") };
                mobile_kmob::text(fb, bx + 12, by + 10, bw - 24, 22, mtitle, 14, 600, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                mobile_kmob::text(fb, bx + 12, by + 34, bw - 24, 24, message::tr(zh, "Tap to view merged messages", "点击查看合并转发的聊天记录"), 12, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                mobile_kmob::line(fb, bx + 12, by + 64, bx + bw - 12, by + 64, 6, p.divider);
                mobile_kmob::text(fb, bx + 12, by + 66, bw - 24, 18, message::tr(zh, "Chat History", "聊天记录"), 11, 400, p.faint, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                if !ui.multi_select_mode {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_MERGED, mi, bx, by, bw, bub_h, mobile_kmob::ROLE_BUTTON, "msg_merge", mtitle, mobile_theme::ACT_MSG_ACTION_MENU);
                }
            } else if m.msg_type[..] == message::MSG_TRANSFER {
                var amt_txt: u8[>..] = [];
                var sym: u8[>..] = [];
                var memo: u8[>..] = [];
                let _ = json_codec::body_str(m.raw_content[..], "amount_text", amt_txt);
                let _ = json_codec::body_str(m.raw_content[..], "asset", sym);
                let _ = json_codec::body_str(m.raw_content[..], "memo", memo);
                let status = json_codec::body_i64(m.raw_content[..], "status", 0) as! i32;
                let settled = status != crypto_pay::TX_PENDING;
                let bg: u32 = if settled { 0xFCE1C3FF } else { 0xFA9D3BFF };
                mobile_kmob::rect(fb, bx, by, bw, bub_h, 10, bg);
                mobile_kmob::rect(fb, bx, by + 60, bw, 10, 0, p.surface);
                mobile_kmob::rect(fb, bx, by + 60, bw, 24, 10, p.surface);
                var title: u8[>..] = [];
                title.append(if amt_txt.len > 0 { amt_txt[..] } else { "0.00" });
                if sym.len > 0 { title.push(' '); title.append(sym[..]); }
                mobile_kmob::text(fb, bx + 14, by + 10, bw - 28, 22, title[..], 15, 600, 0xFFFFFFFF, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                let sub = if status == crypto_pay::TX_ACCEPTED { message::tr(zh, "Received", "已收款") }
                    else if status == crypto_pay::TX_DECLINED { message::tr(zh, "Returned", "已退回") }
                    else if status == crypto_pay::TX_EXPIRED { message::tr(zh, "Expired", "已过期退回") }
                    else if memo.len > 0 { memo[..] }
                    else { message::tr(zh, "Tap to confirm", "请收款") };
                mobile_kmob::text(fb, bx + 14, by + 34, bw - 28, 20, sub, 12, 400, 0xFFF4E6FF, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                mobile_kmob::text(fb, bx + 14, by + 62, bw - 28, 20, message::tr(zh, "KChat Transfer", "KChat 转账"), 11, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                if !ui.multi_select_mode {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_PAY_CARD, mi, bx, by, bw, bub_h, mobile_kmob::ROLE_BUTTON, "msg_tx", title[..], mobile_theme::ACT_MSG_ACTION_MENU);
                }
            } else if m.msg_type[..] == message::MSG_RED_PACKET {
                var greet: u8[>..] = [];
                let _ = json_codec::body_str(m.raw_content[..], "greeting", greet);
                let status = json_codec::body_i64(m.raw_content[..], "status", 0) as! i32;
                let done = status != crypto_pay::RP_OPEN;
                let bg: u32 = if done { 0xFCD6C8FF } else { 0xFA6B43FF };
                mobile_kmob::rect(fb, bx, by, bw, bub_h, 10, bg);
                mobile_kmob::rect(fb, bx, by + 60, bw, 10, 0, p.surface);
                mobile_kmob::rect(fb, bx, by + 60, bw, 24, 10, p.surface);
                let title = if greet.len > 0 { greet[..] } else { message::tr(zh, "Best Wishes!", "恭喜发财，大吉大利") };
                mobile_kmob::text(fb, bx + 14, by + 10, bw - 28, 22, title, 14, 600, 0xFFFFFFFF, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                let sub = if status == crypto_pay::RP_CLAIMED_OUT { message::tr(zh, "All claimed", "已被领完") }
                    else if status == crypto_pay::RP_EXPIRED { message::tr(zh, "Expired", "已过期") }
                    else { message::tr(zh, "Open Red Packet", "领取红包") };
                mobile_kmob::text(fb, bx + 14, by + 34, bw - 28, 20, sub, 12, 400, 0xFFECE6FF, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                mobile_kmob::text(fb, bx + 14, by + 62, bw - 28, 20, message::tr(zh, "KChat Red Packet", "KChat 红包"), 11, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                if !ui.multi_select_mode {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_PAY_CARD, mi, bx, by, bw, bub_h, mobile_kmob::ROLE_BUTTON, "msg_rp", title, mobile_theme::ACT_MSG_ACTION_MENU);
                }
            } else {
                let bfill = if m.is_send { p.bubble_out } else { p.bubble_in };
                let bcol = if m.is_send { p.bubble_out_ink } else { p.strong };

                // Seamless WeChat Speech Bubble Triangle Pointer + KChat Zeron Rounded Bubble
                if !m.is_send && !dark {
                    mobile_kmob::shadow(fb, bx + 1, by + 2, bw - 2, bub_h - 2, 10, 4, p.bubble_shadow);
                }
                if align_right { mobile_kmob::triangle(fb, bx + bw - 1, by + 13, 7, 12, 4, bfill); }
                else { mobile_kmob::triangle(fb, bx - 6, by + 13, 7, 12, 3, bfill); }
                mobile_kmob::rect(fb, bx, by, bw, bub_h, 10, bfill);

                var ty = by + 10;
                if m.reply_preview.len > 0 {
                    let rbg = if m.is_send { p.bubble_out_card } else { p.tonal };
                    let rfg = if m.is_send { p.bubble_out_muted } else { p.muted };
                    mobile_kmob::rect(fb, bx + 10, ty - 2, bw - 20, 24, 6, rbg);
                    mobile_kmob::text(fb, bx + 14, ty - 2, bw - 28, 24, m.reply_preview[..], 12, 400, rfg, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                    ty += 28;
                }

                let disp = if m.text.len > 0 { m.text[..] }
                    else if m.file_name.len > 0 { m.file_name[..] }
                    else { "[Message]" };
                let msg_rtl = rtl || message::has_rtl_script(disp);
                let ti = find_translation(st, m.msg_id[..]);
                let has_tr = ti >= 0 && st.translations[ti].translated.len > 0;
                let preview_idx = previews[idx];
                let has_lp = preview_idx >= 0 && st.link_previews[preview_idx].title.len > 0;
                let txt_vcenter = (m.reply_preview.len == 0 && !has_tr && !has_lp && bub_h == av_sz);
                if !ui.multi_select_mode {
                    mobile_kmob::add_hit(fb, tap_act, mi, bx, by, bw, bub_h, mobile_kmob::ROLE_BUTTON, "msg_bub", disp, mobile_theme::ACT_MSG_ACTION_MENU);
                }
                if !ui.multi_select_mode && m.quoted_id.len > 0 && m.reply_preview.len > 0 {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_LOCATE_QUOTE, mi, bx + 8, by + 4, bw - 16, 32, mobile_kmob::ROLE_BUTTON, "quote_jump", m.reply_preview[..], mobile_theme::ACT_MSG_ACTION_MENU);
                }
                let eff_pt: i32 = if m.msg_type[..] == message::MSG_TEXT && !m.is_edited && is_emoji_only_msg(disp) { 26 } else { body_pt };
                var first_link: i64 = -1;
                if run_base[idx] == run_base[idx+1] {
                    mobile_kmob::text(fb, bx + 12, if txt_vcenter { by } else { ty }, bw - 24, if txt_vcenter { bub_h } else { bub_h - (ty - by) - 6 }, disp, eff_pt, 400, bcol, if msg_rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, false, msg_rtl, txt_vcenter);
                } else {
                    var line_y = ty;
                    for ri in run_base[idx]..run_base[idx+1] {
                        let run = runs[ri];
                        let part = trim(disp[run.start..run.end]);
                        let icon: i32 = if run.link { 18 } else { 0 };
                        let ink = if run.link && !m.is_send { p.link } else { bcol };
                        if run.link {
                            if first_link < 0 { first_link = run.start; }
                            mobile_kmob::text(fb,bx+10,line_y,18,run.height,"↗",14,600,ink,mobile_kmob::ALIGN_LEFT,true,false,true);
                            if !ui.multi_select_mode {
                                let single = run_base[idx+1] == run_base[idx]+1 && !has_lp && !has_tr && m.reply_preview.len == 0;
                                mobile_kmob::add_hit(fb,mobile_theme::ACT_OPEN_LINK,mi,bx,if single { by } else { line_y },bw,
                                    if single { bub_h } else { run.height },mobile_kmob::ROLE_BUTTON,"msg_link",part,
                                    mobile_theme::ACT_MSG_ACTION_MENU,run.start);
                            }
                        }
                        let right = !run.link && msg_rtl;
                        mobile_kmob::text(fb,bx+12+icon,line_y,bw-24-icon,run.height,part,body_pt,400,ink,
                            if right { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT },false,right,true);
                        line_y += run.height;
                    }
                }

                // Inline Translation Block (matching Desktop "由免费翻译引擎提供支持")
                if has_tr {
                    let tr_txt = st.translations[ti].translated[..];
                    var tw2: i32 = 0; var th2: i32 = 0;
                    mobile_host::measure_text(tr_txt, 13, 400, bw - 24, tw2, th2);
                    let tr_y = by + bub_h - th2 - 22 - (if has_lp { 62 } else { 0 });
                    let div_c = if m.is_send { p.bubble_out_card } else { p.divider };
                    let tr_c = if m.is_send { p.bubble_out_ink } else { p.ink };
                    let sub_c = if m.is_send { p.bubble_out_muted } else { p.faint };
                    mobile_kmob::line(fb, bx + 12, tr_y - 5, bx + bw - 12, tr_y - 5, 6, div_c);
                    let tr_rtl = message::has_rtl_script(tr_txt);
                    mobile_kmob::text(fb, bx + 12, tr_y, bw - 24, th2 + 4, tr_txt, 13, 400, tr_c, if tr_rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, false, tr_rtl, false);
                    mobile_kmob::text(fb, bx + 12, tr_y + th2 + 4, bw - 24, 14, message::tr(zh, "Translated", "由免费翻译引擎提供支持"), 10, 400, sub_c, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                }

                // Inline Link Preview Card inside bubble bottom
                if has_lp {
                    let lp = st.link_previews[preview_idx];
                    let lpy = by + bub_h - 56;
                    mobile_kmob::rect(fb, bx + 10, lpy, bw - 20, 48, 8, if m.is_send { p.bubble_out_card } else { p.tonal });
                    mobile_kmob::text(fb, bx + 18, lpy + 6, bw - 36, 18, lp.title[..], 12, 600, bcol, mobile_kmob::ALIGN_LEFT, true, false, true);
                    mobile_kmob::text(fb, bx + 18, lpy + 26, bw - 36, 16, lp.domain[..], 11, 400, if m.is_send { p.bubble_out_muted } else { p.muted }, mobile_kmob::ALIGN_LEFT, true, false, true);
                    if !ui.multi_select_mode {
                        mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_LINK, mi, bx + 10, lpy, bw - 20, 48, mobile_kmob::ROLE_BUTTON, "msg_link_preview", lp.title[..], mobile_theme::ACT_MSG_ACTION_MENU, first_link);
                    }
                }

                if m.is_send {
                    if st.active_ch_type == 2 && m.msg_id.len > 0 && !ui.multi_select_mode {
                        let rx = if align_right { bx - 44 } else { bx + bw };
                        let label = if m.is_read { message::tr(zh,"Read","已读") } else { message::tr(zh,"Info","详情") };
                        mobile_kmob::text(fb, rx, by + bub_h - 20, 42, 18, label, 11, 500, p.link, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                        mobile_kmob::add_hit(fb, mobile_theme::ACT_MSG_DETAILS, mi, rx, by + bub_h - 38, 44, 40, mobile_kmob::ROLE_BUTTON, "msg_details", label);
                    } else if m.is_read {
                        let rx_lbl = if align_right { bx - 34 } else { bx + bw + 6 };
                        mobile_kmob::text(fb, rx_lbl, by + bub_h - 15, 28, 14, message::tr(zh, "Read", "已读"), 10, 400, p.faint, if align_right { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, rtl, true);
                    }
                }
            }

            if m.is_edited {
                let label_x = if align_right { bx + bw - 68 } else { bx };
                mobile_kmob::text(fb, label_x, by + bub_h + 2, 68, 16, message::tr(zh, "Edited", "已编辑"), 11, 400, p.muted, if align_right { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, rtl, true);
            }
            let tag_y = by + bub_h + (if m.is_edited { 18 } else { 0 });
            if !ui.multi_select_mode && mobile_delivery::visible(m) {
                let sx = if align_right { bx+bw-112 } else { bx };
                let sy = tag_y;
                let status = if m.rejected { message::tr(zh,"Send failed","发送失败") } else { message::tr(zh,"Pending","待发送") };
                let color = if m.rejected { p.danger } else { p.muted };
                mobile_kmob::rect(fb,sx,sy+6,112,36,18,p.surface);
                mobile_kmob::text(fb,sx,sy+6,112,36,status,14,600,color,mobile_kmob::ALIGN_CENTER,true,rtl,true);
                mobile_kmob::add_hit(fb,mobile_theme::ACT_RETRY_MSG,mi,sx,sy,112,48,mobile_kmob::ROLE_BUTTON,"msg_retry",status);
            }
            // Bubble Reactions Pills below bubble (deduplicated & aggregated `👍 N` style, below delivery status!)
            let rcnt = chat_state::count_reactions(st, m.msg_id[..]);
            if rcnt > 0 {
                let status_off: i32 = if !ui.multi_select_mode && mobile_delivery::visible(m) { 48 } else { 0 };
                let ry_p = tag_y + status_off + 4;
                var grp_idx: i64[3] = [-1, -1, -1];
                var grp_cnt: i32[3] = [0, 0, 0];
                var grp_mine: bool[3] = [false, false, false];
                var grp_n: i32 = 0;
                for ri_k in st.reactions.len {
                    if st.reactions[ri_k].msg_id[..] != m.msg_id[..] { continue; }
                    let em_k = st.reactions[ri_k].emoji[..];
                    var found_g: i32 = -1;
                    for gi in grp_n {
                        if st.reactions[grp_idx[gi]].emoji[..] == em_k { found_g = gi; break; }
                    }
                    if found_g >= 0 {
                        grp_cnt[found_g] += 1;
                        if st.reactions[ri_k].user_id[..] == st.session.user_id[..] { grp_mine[found_g] = true; }
                    } else if grp_n < 3 {
                        grp_idx[grp_n] = ri_k;
                        grp_cnt[grp_n] = 1;
                        grp_mine[grp_n] = st.reactions[ri_k].user_id[..] == st.session.user_id[..];
                        grp_n += 1;
                    }
                }
                let pill_count = grp_n + (if ui.multi_select_mode { 0 } else { 1 });
                let pills_w = pill_count * 46 - 4;
                var px_r = if align_right { bx + bw - pills_w } else { bx };
                for gi in grp_n {
                    let ri_k = grp_idx[gi];
                    let em_raw = st.reactions[ri_k].emoji[..];
                    let em_disp = if em_raw == "+1" { "👍" } else { em_raw };
                    let mine = grp_mine[gi];
                    var rl: u8[>..] = [];
                    rl.append(em_disp);
                    rl.push(' ');
                    format(rl, grp_cnt[gi]);
                    mobile_kmob::rect(fb, px_r, ry_p, 42, 22, 11, if mine { p.primary_bg } else { p.surface }, if mine { p.primary_fg } else { p.divider }, 1);
                    mobile_kmob::text(fb, px_r, ry_p, 42, 22, rl[..], 11, 500, if mine { p.primary_fg } else { p.ink }, mobile_kmob::ALIGN_CENTER, true, false, true);
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_REACTION_PILL, ri_k as! i32, px_r, ry_p, 42, 22, mobile_kmob::ROLE_BUTTON, "react_pill", em_disp);
                    px_r += 46;
                }
                if !ui.multi_select_mode {
                    mobile_kmob::text(fb, px_r, ry_p, 42, 22, message::tr(zh,"Info","详情"), 11, 500, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_MSG_DETAILS, mi, px_r, ry_p, 42, 30, mobile_kmob::ROLE_BUTTON, "reaction_details", message::tr(zh,"Details","回应详情"));
                }
            }
        }
        cy += rh;
    }
    mobile_kmob::clip_pop(fb);

    fb.hit_top = 0;
    fb.hit_bottom = fb.h;

    if ui.unread.count > 0 && !ui.unread.visited && (earlier || ui.unread.seeking) && list_h >= 132 &&
       !st.finding && !st.context_open && st.located.len == 0 && st.mention_seek.kind == 0 && !ui.multi_select_mode &&
       (divider >= 0 || ui.unread.seeking || (!st.history_busy && st.history_before > 1 && st.history_before > ui.unread.floor_seq)) {
        let label = if ui.unread.seeking { message::tr(zh,"Loading · Cancel","加载中 · 取消") }
            else { message::tr(zh,"First unread ↑","首条未读 ↑") };
        let x = if rtl { 10 } else { ui.w-142 };
        mobile_kmob::rect(fb,x,list_y+6,132,38,19,p.surface);
        mobile_kmob::text(fb,x,list_y+6,132,38,label,13,500,p.link,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_FIRST_UNREAD,0,x,list_y+3,132,44,mobile_kmob::ROLE_BUTTON,"chat_first_unread",label);
    }
    let unseen = chat_state::pending_count(st);
    if st.mention_seek.kind > 0 && list_h >= 60 {
        let more = st.mention_seek.pages == 0 && st.mention_seek.tag.len == 0;
        let label = if more { message::tr(zh,"Find earlier @","继续查找提醒") } else { message::tr(zh,"Finding @ · Cancel","查找提醒中 · 取消") };
        let x = if rtl { 10 } else { ui.w - 154 };
        mobile_kmob::rect(fb,x,lay.composer_y-46,144,38,19,p.surface);
        mobile_kmob::text(fb,x,lay.composer_y-46,144,38,label,13,500,p.link,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,if more { mobile_theme::ACT_MORE_MENTIONS } else { mobile_theme::ACT_SEARCH_LATEST },
            0,x,lay.composer_y-48,144,44,mobile_kmob::ROLE_BUTTON,"chat_mention_seek",label);
    } else if (st.located.len > 0 || ui.chat_scroll_y > 2 && (unseen > 0 || ui.chat_scroll_y >= list_h)) && list_h >= 60 {
        var caption: u8[>..] = [];
        if unseen > 0 {
            if unseen > 99 { caption.append("99+"); } else { format(caption,unseen); }
            caption.append(message::tr(zh," new ↓"," 条新消息 ↓"));
        } else { caption.append(message::tr(zh, "Latest ↓", "回到最新 ↓")); }
        let label = caption[..];
        let x = if rtl { 10 } else { ui.w - 114 };
        mobile_kmob::rect(fb, x, lay.composer_y - 46, 104, 38, 19, p.surface);
        mobile_kmob::text(fb, x, lay.composer_y - 46, 104, 38, label, 13, 500, p.link, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_SEARCH_LATEST, 0, x, lay.composer_y - 48, 104, 44, mobile_kmob::ROLE_BUTTON, "chat_latest", label);
    }

    // 3. Multi-Select Bottom Bar OR WeChat 4-Slot Composer + Pre-Send Translation Bar
    mobile_kmob::rect(fb, 0, lay.composer_y, ui.w, lay.composer_h + lay.bottom_pad, 0, p.bar);
    mobile_kmob::line(fb, 0, lay.composer_y, ui.w, lay.composer_y, 6, p.divider);

    if ui.multi_select_mode {
        let m_items: const u8[:][4] = [
            message::tr(zh, "Forward", "逐条转发"), message::tr(zh, "Merge", "合并转发"),
            message::tr(zh, "Favorite", "收藏"), message::tr(zh, "Delete", "删除")
        ];
        let m_acts: i32[4] = [mobile_theme::ACT_MULTI_FORWARD, mobile_theme::ACT_MULTI_MERGE_FWD,
            mobile_theme::ACT_MULTI_FAVORITE, mobile_theme::ACT_MULTI_DELETE];
        let icons: i32[4] = [mobile_theme::ACT_MSG_FORWARD,mobile_theme::ACT_MSG_COPY,
            mobile_theme::ACT_MSG_FAVORITE,mobile_theme::ACT_MSG_DELETE];
        let cell = ui.w / 4;
        for i in 4 {
            let ix = i as! i32;
            let x = (if rtl { 3-ix } else { ix }) * cell;
            let color = if st.selected_mids.len == 0 { p.faint } else if i == 3 { p.danger } else { p.strong };
            mobile_theme::draw_message_icon(fb,icons[i],x+cell/2,lay.composer_y+18,color,p.bar);
            mobile_kmob::text(fb,x,lay.composer_y+32,cell,21,m_items[i],12,500,color,mobile_kmob::ALIGN_CENTER,true,rtl,true);
            if st.selected_mids.len > 0 {
                mobile_kmob::add_hit(fb,m_acts[i],0,x,lay.composer_y,cell,58,mobile_kmob::ROLE_BUTTON,"mbar",m_items[i]);
            }
        }
        return;
    }

    var bar_y = lay.composer_y + 8;
    if mute_h > 0 {
        let label = chat_state::speech_label(speech,zh);
        mobile_kmob::text(fb,12,bar_y,ui.w-24,mute_h,label,13,500,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,12,bar_y,ui.w-24,mute_h,"speech_limit",label);
        bar_y += mute_h;
    }
    if file_h > 0 {
        draw_attachment_strip(fb,p,st,ui,bar_y,files);
        bar_y += file_h;
    }

    // @Mention Strip (group chat, animated expand + fade)
    if men_h > 0 && st.active_ch_type == 2 {
        let ma = mobile_motion::scale_alpha_u8(255, mobile_motion::ease_smooth(men_p));
        let saved_hm = fb.accept_hits;
        if !ui.mention_bar_open { fb.accept_hits = false; }
        if ma > 0 {
            mobile_kmob::layer_begin(fb, 0, bar_y - 2, ui.w, 40, ma);
            let label = message::tr(zh,"Choose a member","选择提醒的人");
            mobile_kmob::rect(fb,12,bar_y,ui.w-24,36,10,p.surface);
            mobile_kmob::text(fb,16,bar_y,ui.w-32,36,label,14,500,p.link,mobile_kmob::ALIGN_CENTER,true,rtl,true);
            mobile_kmob::add_hit(fb,mobile_theme::ACT_MENTIONS,0,12,bar_y,ui.w-24,38,mobile_kmob::ROLE_BUTTON,"at_open",label);
            mobile_kmob::layer_end(fb);
        }
        fb.accept_hits = saved_hm;
        bar_y += if men_h > 38 { 38 } else { men_h };
    }

    // Pre-Send Live Translation Preview Bar (animated expand + fade)
    if dtr_h > 0 {
        let da = mobile_motion::scale_alpha_u8(255, mobile_motion::ease_smooth(dtr_p));
        let saved_hd = fb.accept_hits;
        if !st.draft_tr_open { fb.accept_hits = false; }
        if da > 0 {
            mobile_kmob::layer_begin(fb, 0, bar_y - 2, ui.w, 86, da);
            mobile_kmob::rect(fb, 10, bar_y, ui.w - 20, 40, 8, p.surface, p.primary, 1);
            let t_lbl = if st.draft_tr_target == translator::TARGET_EN { "EN" }
                else if st.draft_tr_target == translator::TARGET_FA { "FA" }
                else { "中文" };
            mobile_kmob::rect(fb, 16, bar_y + 7, 36, 26, 6, p.primary_bg);
            mobile_kmob::text(fb, 16, bar_y + 7, 36, 26, t_lbl, 11, 700, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, false, true);
            let next_t = if st.draft_tr_target == translator::TARGET_EN { translator::TARGET_FA }
                else if st.draft_tr_target == translator::TARGET_FA { translator::TARGET_ZH }
                else { translator::TARGET_EN };
            mobile_kmob::add_hit(fb, mobile_theme::ACT_DRAFT_TR_TARGET, next_t, 14, bar_y + 4, 42, 32, mobile_kmob::ROLE_BUTTON, "tr_lang", t_lbl);

            let fresh = st.draft_tr_source[..] == trim(st.in_composer[..]) && ui.ime_composing.len == 0;
            let ready = fresh && st.draft_tr_status == translator::STATUS_READY && st.draft_tr_text.len > 0;
            let tr_preview = if ready { st.draft_tr_text[..] }
                else if fresh && st.draft_tr_status == translator::STATUS_FAILED { message::tr(zh,"Tap to retry","翻译失败，点击重试") }
                else { message::tr(zh,"Translating…","正在翻译…") };
            let fa = st.draft_tr_target == translator::TARGET_FA;
            mobile_kmob::text(fb,58,bar_y,ui.w-78,40,tr_preview,13,400,p.strong,if fa { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT },true,fa,true);
            if !ready && fresh && !st.draft_tr_pending {
                mobile_kmob::add_hit(fb,mobile_theme::ACT_DRAFT_TR_TARGET,st.draft_tr_target,58,bar_y,ui.w-78,40,mobile_kmob::ROLE_BUTTON,"tr_retry",tr_preview);
            }
            let actions: i32[3] = [mobile_theme::ACT_TRANSLATION_BILINGUAL,mobile_theme::ACT_TRANSLATION_REPLACE,mobile_theme::ACT_SEND_DRAFT_TR];
            let labels: const u8[:][3] = [
                if st.draft_tr_bilingual { message::tr(zh,"✓ Bilingual","✓ 双语") } else { message::tr(zh,"Bilingual","双语") },
                message::tr(zh,"Replace","替换原文"),
                if st.has_editing { message::tr(zh,"Save","保存译文") } else { message::tr(zh,"Send","发送译文") }
            ];
            let tw = (ui.w-20)/3;
            for i in 3 {
                let tx = 10 + tw*(i as! i32);
                let enabled = i == 0 || (ready && (i != 2 || !muted));
                mobile_kmob::text(fb,tx,bar_y+40,tw,40,labels[i],13,500,if enabled { p.link } else { p.faint },mobile_kmob::ALIGN_CENTER,true,rtl,true);
                if enabled { mobile_kmob::add_hit(fb,actions[i],0,tx,bar_y+40,tw,40,mobile_kmob::ROLE_BUTTON,"translation_action",labels[i]); }
            }
            mobile_kmob::layer_end(fb);
        }
        fb.accept_hits = saved_hd;
        bar_y += if dtr_h > 84 { 84 } else { dtr_h };
    }

    // Quote Reply Bar (animated expand + fade)
    if rep_h > 0 {
        let ra = mobile_motion::scale_alpha_u8(255, mobile_motion::ease_smooth(rep_p));
        let saved_hr = fb.accept_hits;
        if !st.has_reply && !st.has_editing { fb.accept_hits = false; }
        if ra > 0 {
            mobile_kmob::layer_begin(fb, 0, bar_y - 2, ui.w, 32, ra);
            mobile_kmob::rect(fb, 12, bar_y, ui.w - 24, 26, 6, p.tonal);
            let hint: u8[>..] = if st.has_editing { message::tr(zh, "Editing message", "正在编辑消息") }
                else { str(message::tr(zh, "Reply: ", "引用："), st.reply_preview[..]) };
            mobile_kmob::text(fb, 20, bar_y, ui.w - 64, 26, hint[..], 12, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
            mobile_kmob::text(fb, ui.w - 38, bar_y, 26, 26, "×", 16, 500, p.muted, mobile_kmob::ALIGN_CENTER, true, false, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_CANCEL_REPLY, 0, ui.w - 42, bar_y - 2, 34, 30, mobile_kmob::ROLE_BUTTON, "cancel_reply", "Cancel");
            mobile_kmob::layer_end(fb);
        }
        fb.accept_hits = saved_hr;
        bar_y += if rep_h > 30 { 30 } else { rep_h };
    }



    // Slot 1: Far-left Voice-Wave / Keyboard Toggle Icon
    let v_cx: i32 = 24;
    if has_draft && !ui.voice_mode && !st.has_editing {
        mobile_theme::draw_circle_plus_icon(fb,v_cx,bar_y+input_h/2,p.strong);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_TOGGLE_PLUS,0,4,bar_y-3,40,input_h+6,mobile_kmob::ROLE_BUTTON,"comp_plus","More");
    } else {
        if ui.voice_mode { mobile_theme::draw_keyboard_icon(fb,v_cx,bar_y+input_h/2,p.strong); }
        else { mobile_theme::draw_voice_wave_icon(fb,v_cx,bar_y+input_h/2,p.strong); }
        mobile_kmob::add_hit(fb,mobile_theme::ACT_TOGGLE_VOICE,0,4,bar_y-3,40,input_h+6,mobile_kmob::ROLE_BUTTON,"comp_voice_mode","Voice");
    }

    // Slot 3 & Slot 4 coordinates
    // Slot 2: White Input Box (with trailing inline '译' button when draft non-empty!) OR "按住 说话"
    if ui.voice_mode {
        let v_bg = if ui.voice_recording { p.tonal_pressed } else { p.surface };
        let v_lbl = if muted { chat_state::speech_label(speech,zh) } else if ui.voice_recording {
            message::tr(zh, "Release to Send", "松开 发送")
        } else {
            message::tr(zh, "Hold to Talk", "按住 说话")
        };
        mobile_kmob::rect(fb, inp_x, bar_y, inp_w, input_h, 8, v_bg);
        mobile_kmob::text(fb, inp_x, bar_y, inp_w, input_h, v_lbl, 15, 600, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        if !muted { mobile_kmob::add_hit(fb, mobile_theme::ACT_VOICE_REC_TOGGLE, 0, inp_x, bar_y, inp_w, input_h, mobile_kmob::ROLE_BUTTON, "comp_hold_talk", v_lbl); }
    } else {
        mobile_kmob::rect(fb, inp_x, bar_y, inp_w, input_h, 8, p.surface);
        let tr_pad = text_pad;
        let d_txt = draft_text[..];
        if draft_shown.len > 0 {
            let d_rtl = rtl || message::has_rtl_script(d_txt);
            let inner_h = input_h - 8;
            let text_y = bar_y + 4 + (if measured_input_h > inner_h { inner_h - measured_input_h } else { (inner_h - measured_input_h) / 2 });
            mobile_kmob::clip_push(fb, inp_x + 10, bar_y + 4, text_max_w, inner_h, 0);
            mobile_kmob::text(fb, inp_x + 10, text_y, text_max_w, measured_input_h, draft_shown[..], 15, 400, p.strong, if d_rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, false, d_rtl, false);
            mobile_kmob::clip_pop(fb);
        }
        if draft_len > 0 {
            // Inline Pre-Send Translate icon inside right edge of input box (only appears after typing!)
            let tr_cx = inp_x + inp_w - 17;
            mobile_theme::draw_translate_icon(fb, tr_cx, bar_y + input_h / 2, if st.draft_tr_open { p.primary_fg } else { p.muted });
            mobile_kmob::add_hit(fb, mobile_theme::ACT_TOGGLE_DRAFT_TR, 0, tr_cx - 16, bar_y, 32, input_h, mobile_kmob::ROLE_BUTTON, "comp_tr", "Translate");
        }
        mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_COMPOSER, inp_x, bar_y, inp_w - tr_pad, input_h, mobile_kmob::ROLE_TEXT_INPUT, "comp_input", d_txt, 0, -1, 2048);
    }

    // Slot 3: Emoji Smiley
    mobile_theme::draw_emoji_icon(fb, em_cx, bar_y + input_h / 2, if ui.emoji_sheet_open { p.primary_fg } else { p.strong });
    mobile_kmob::add_hit(fb, mobile_theme::ACT_TOGGLE_EMOJI, 0, em_cx - 18, bar_y - 3, 36, input_h + 6, mobile_kmob::ROLE_BUTTON, "comp_emoji", "Emoji");

    // Slot 4: Circle-Plus '⊕' <-> KChat Blue "发送" Button (Elastic scale + cross-fade morph!)
    let sp_btn: i32 = if anim_ready { ui.motion.send_btn_p } else if has_draft { 1000 } else { 0 };
    if muted && (has_draft || mute_h == 0) {
        let short_label = message::tr(zh,"Muted","禁言中");
        mobile_kmob::text(fb,slot4_x,bar_y,send_w,input_h,short_label,12,500,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        if mute_h == 0 { mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,slot4_x,bar_y,send_w,input_h,"speech_limit",chat_state::speech_label(speech,zh)); }
    } else if !muted && (has_draft || sp_btn > 500) {
        let s_lbl = if busy { "…" }
            else if files > 0 && file_h == 0 { message::tr(zh,"View","查看") }
            else if files > 0 && st.draft_attachments[chat_state::draft_attachment_index(st,0)].failed { message::tr(zh,"Retry","重试") }
            else if st.has_editing && st.pending_edit.len > 0 { message::tr(zh, "Saving", "保存中") }
            else if st.has_editing { message::tr(zh, "Save", "保存") } else { message::tr(zh, "Send", "发送") };
        let se = mobile_motion::ease_ios_decel(sp_btn);
        let ssc = 820 + (180 * se) / 1000;
        let sa_b = mobile_motion::scale_alpha_u8(255, se);
        if sa_b > 0 {
            mobile_kmob::layer_begin(fb, slot4_x - 6, bar_y - 2, send_w + 12, input_h + 4, sa_b);
            mobile_kmob::layer_scale_pivot(fb, slot4_x + send_w / 2, bar_y + input_h / 2, ssc);
            mobile_kmob::rect(fb, slot4_x, bar_y + 3, send_w, input_h - 6, 8, p.primary);
            mobile_kmob::text(fb, slot4_x, bar_y + 3, send_w, input_h - 6, s_lbl, 14, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
            mobile_kmob::layer_end(fb);
        }
        if !busy && has_draft {
            let act = if files > 0 && file_h == 0 { mobile_theme::ACT_BACK } else { mobile_theme::ACT_SEND_MSG };
            mobile_kmob::add_hit(fb,act,0,slot4_x-2,bar_y-2,send_w+4,input_h+4,mobile_kmob::ROLE_BUTTON,"comp_send",s_lbl);
        }
    } else {
        mobile_theme::draw_circle_plus_icon(fb, slot4_x + 16, bar_y + input_h / 2, if ui.plus_sheet_open { p.primary_fg } else { p.strong });
        mobile_kmob::add_hit(fb, mobile_theme::ACT_TOGGLE_PLUS, 0, slot4_x - 4, bar_y - 3, 40, input_h + 6, mobile_kmob::ROLE_BUTTON, "comp_plus", "More");
    }

    // 4. WeChat 8-Tile '+' Attachment Drawer (Spring-synced slide + cross-fade!)
    let pp: i32 = if anim_ready { ui.motion.plus_p } else if ui.plus_sheet_open { 1000 } else { 0 };
    if pp > 0 {
        let py = lay.composer_y + lay.composer_h;
        let pa = mobile_motion::scale_alpha_u8(255, mobile_motion::ease_smooth(pp));
        let saved_hp = fb.accept_hits;
        if !ui.plus_sheet_open { fb.accept_hits = false; }
        mobile_kmob::rect(fb, 0, py, ui.w, 236 + ui.safe_bottom, 0, p.bar);
        mobile_kmob::line(fb, 0, py, ui.w, py, 6, p.divider);
        if pa > 0 {
            mobile_kmob::layer_begin(fb, 0, py, ui.w, 236 + ui.safe_bottom, pa);
            let is_dm = st.active_ch_type != 2;
            let pitems: const u8[:][8] = [
                message::tr(zh, "Album", "相册"),
                message::tr(zh, "Camera", "拍摄"),
                message::tr(zh, "File", "文件"),
                message::tr(zh, "Voice", "语音消息"),
                message::tr(zh, "Red Packet", "红包"),
                if is_dm { message::tr(zh, "Transfer", "转账") } else { message::tr(zh, "Search", "查聊天记录") },
                message::tr(zh, "Translate", "实时翻译"),
                message::tr(zh, "Favorites", "我的收藏")
            ];
            let picons: i32[8] = [0, 1, 2, 3, 7, if is_dm { 8 } else { 6 }, 4, 5];
            let pacts: i32[8] = [
                mobile_theme::ACT_PICK_PHOTO,
                mobile_theme::ACT_PICK_CAMERA,
                mobile_theme::ACT_PICK_FILE,
                mobile_theme::ACT_TOGGLE_VOICE,
                mobile_theme::ACT_OPEN_SEND_RP,
                if is_dm { mobile_theme::ACT_OPEN_SEND_TX } else { mobile_theme::ACT_OPEN_SEARCH },
                mobile_theme::ACT_TOGGLE_DRAFT_TR,
                mobile_theme::ACT_OPEN_FAVORITES
            ];
            let col_w = (ui.w - 32) / 4;
            for pi in 8 {
                let col_i: i32 = (pi as! i32) % 4;
                let row_i: i32 = (pi as! i32) / 4;
                let cx = 16 + col_i * col_w + col_w / 2;
                let ty_tile = py + 18 + row_i * 102;
                mobile_kmob::rect(fb, cx - 28, ty_tile, 56, 56, 14, p.surface);
                mobile_theme::draw_plus_tile_icon(fb, picons[pi], cx, ty_tile + 28, p.strong);
                mobile_kmob::text(fb, cx - col_w / 2, ty_tile + 62, col_w, 18, pitems[pi], 12, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                mobile_kmob::add_hit(fb, pacts[pi], 0, cx - 32, ty_tile - 4, 64, 88, mobile_kmob::ROLE_BUTTON, "plus_act", pitems[pi]);
            }
            mobile_kmob::layer_end(fb);
        }
        fb.accept_hits = saved_hp;
    }

    // 5. 200-Emoji Searchable Picker Panel (Spring-synced slide + cross-fade!)
    let ep: i32 = if anim_ready { ui.motion.emoji_p } else if ui.emoji_sheet_open { 1000 } else { 0 };
    if ep > 0 {
        let ey = lay.composer_y + lay.composer_h;
        let ea = mobile_motion::scale_alpha_u8(255, mobile_motion::ease_smooth(ep));
        let saved_he = fb.accept_hits;
        if !ui.emoji_sheet_open { fb.accept_hits = false; }
        mobile_kmob::rect(fb, 0, ey, ui.w, mobile_theme::emoji_tray_height(ui), 0, p.bar);
        mobile_kmob::line(fb, 0, ey, ui.w, ey, 6, p.divider);
        if ea > 0 {
            mobile_kmob::layer_begin(fb, 0, ey, ui.w, mobile_theme::emoji_tray_height(ui), ea);
            draw_emoji_picker(fb, p, ui, ey, zh, rtl);
            mobile_kmob::layer_end(fb);
        }
        fb.accept_hits = saved_he;
    }

    // 6. Hold-to-Talk 3-Zone Voice Recording Overlay (Animated Scale-Pop + Spring Target Rings)
    let vp: i32 = if anim_ready { ui.motion.voice_ov_p } else if ui.voice_hold_zone != mobile_nav::VOICE_HOLD_IDLE { 1000 } else { 0 };
    if vp > 0 {
        let ve = mobile_motion::ease_ios_decel(vp);
        let vsa = mobile_motion::scale_alpha_u8(148, mobile_motion::ease_smooth(vp));
        let vca = mobile_motion::scale_alpha_u8(255, ve);
        let eff_zone = if ui.voice_hold_zone != mobile_nav::VOICE_HOLD_IDLE { ui.voice_hold_zone } else { ui.motion.voice_last_zone };
        let cancel_act = eff_zone == mobile_nav::VOICE_HOLD_CANCEL;
        let asr_act = eff_zone == mobile_nav::VOICE_HOLD_ASR;
        if vsa > 0 { mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, vsa as! u32)); }
        let card_col = if cancel_act { p.danger } else if asr_act { p.green } else { p.primary };
        let card_w: i32 = 196;
        let card_x = (ui.w - card_w) / 2;
        let card_y = ui.h / 2 - 90;
        if vca > 0 {
            mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, vca);
            mobile_kmob::layer_scale_pivot(fb, ui.w / 2, card_y + 48, 880 + (120 * ve) / 1000);
            mobile_kmob::rect(fb, card_x, card_y, card_w, 96, 18, card_col);
            let lv = if ui.voice_level > 8 { ui.voice_level } else { 22 };
            for bi in 9 {
                let dist = if bi < 4 { 4 - (bi as! i32) } else { (bi as! i32) - 4 };
                let bh = 12 + ((lv * (5 - dist)) / 10);
                let clamped_h = if bh > 44 { 44 } else { bh };
                let bx_w = card_x + 34 + (bi as! i32) * 15;
                mobile_kmob::rect(fb, bx_w, card_y + 48 - clamped_h / 2, 5, clamped_h, 3, 0xffffffff);
            }
            let hint_t = if cancel_act { message::tr(zh, "Release to cancel", "松开手指，取消发送") }
                else if asr_act { message::tr(zh, "Release to transcribe", "松开转文字并可翻译") }
                else { message::tr(zh, "Slide up to cancel · Right for text", "上滑取消 · 右滑转文字") };
            mobile_kmob::text(fb, card_x, card_y + 70, card_w, 22, str(ui.voice_seconds," / 60 s"), 14, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
            mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,24,card_y + 114,ui.w - 48,24,"voice_hint",hint_t);
            mobile_kmob::text(fb, 24, card_y + 114, ui.w - 48, 24, hint_t, 14, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, rtl, true);
            mobile_kmob::layer_end(fb);

            // Two circular action targets with live 1.0 -> 1.18 spring zoom & color lerp
            let zy = ui.h - ui.safe_bottom - 138;
            let cp = if anim_ready { ui.motion.voice_cancel_p } else if cancel_act { 1000 } else { 0 };
            let ap = if anim_ready { ui.motion.voice_asr_p } else if asr_act { 1000 } else { 0 };
            let c_sc = 1000 + (180 * mobile_motion::ease_ios_decel(cp)) / 1000;
            let a_sc = 1000 + (180 * mobile_motion::ease_ios_decel(ap)) / 1000;
            let c_col = mobile_motion::lerp_rgba(mobile_kmob::rgba(0xffffff, 48), p.danger, cp);
            let a_col = mobile_motion::lerp_rgba(mobile_kmob::rgba(0xffffff, 48), p.green, ap);

            mobile_kmob::layer_begin(fb, 34, zy - 20, 104, 104, vca);
            mobile_kmob::layer_scale_pivot(fb, 86, zy + 32, c_sc);
            mobile_kmob::rect(fb, 54, zy, 64, 64, 32, c_col);
            mobile_kmob::text(fb, 54, zy, 64, 64, "×", 26, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
            mobile_kmob::layer_end(fb);

            mobile_kmob::layer_begin(fb, ui.w - 138, zy - 20, 104, 104, vca);
            mobile_kmob::layer_scale_pivot(fb, ui.w - 86, zy + 32, a_sc);
            mobile_kmob::rect(fb, ui.w - 118, zy, 64, 64, 32, a_col);
            mobile_kmob::text(fb, ui.w - 118, zy, 64, 64, "文", 22, 700, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
            mobile_kmob::layer_end(fb);
        }
    }

    // 7. Long-Press Message Floating Action Menu (Slide-up + Staggered 6-Emoji Pop + Drag-Down!)
    let mp: i32 = if anim_ready { ui.motion.msg_menu_p } else if ui.msg_menu_idx >= 0 { 1000 } else { 0 };
    let menu_i = if ui.msg_menu_idx >= 0 { ui.msg_menu_idx } else { ui.motion.msg_menu_cached_idx };
    if mp > 0 && menu_i >= 0 && menu_i < (st.messages.len as! i32) {
        let m = st.messages[menu_i];
        let me = mobile_motion::ease_ios_decel(mp);
        let sh: i32 = mobile_theme::MSG_SHEET_HEIGHT + ui.safe_bottom;
        let drag_y = if ui.msg_menu_idx >= 0 && ui.motion.sheet_drag_y > 0 { ui.motion.sheet_drag_y } else { 0 };
        let drag_ratio = mobile_motion::clamp_milli((drag_y * 1000) / (if sh > 0 { sh } else { 248 }));
        let sa_base = mobile_motion::scale_alpha_u8(148, mobile_motion::ease_smooth(mp));
        let sa = mobile_motion::scale_alpha_u8(sa_base, 1000 - drag_ratio);
        let dy: i32 = (sh * (1000 - me)) / 1000 + drag_y;
        let saved_hm2 = fb.accept_hits;
        if ui.msg_menu_idx < 0 { fb.accept_hits = false; }

        if sa > 0 {
            mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, sa as! u32));
            mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_SHEET, 0, 0, 0, ui.w, ui.h, mobile_kmob::ROLE_REGION, "sheet_scrim", "Close");
        }

        let sy: i32 = ui.h - sh;
        mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
        mobile_kmob::layer_translate(fb, 0, dy);
        mobile_kmob::rect_asym(fb, 0, sy, ui.w, sh, 16, 16, 0, 0, p.surface);

        // Top Row: 6 Instant Emoji Reactions with crisp 16ms staggered pop-in
        let rcw = (ui.w - 24) / 7;
        for rqi in 6 {
            let rx = 12 + (rqi as! i32) * rcw;
            let rq = mobile_theme::quick_react_at(rqi as! i32);
            let stag_off = (rqi as! i32) * 55;
            let sp_raw = if mp <= stag_off { 0 } else { mobile_motion::clamp_milli(((mp - stag_off) * 1000) / (1000 - stag_off)) };
            let r_sc = 720 + (280 * mobile_motion::ease_ios_decel(sp_raw)) / 1000;
            if r_sc != 1000 {
                mobile_kmob::layer_begin(fb, rx, sy + 6, rcw, 56, 255);
                mobile_kmob::layer_scale_pivot(fb, rx + rcw / 2, sy + 34, r_sc);
                mobile_kmob::rect(fb, rx + 4, sy + 14, rcw - 8, 40, 20, p.tonal);
                mobile_kmob::text(fb, rx + 4, sy + 14, rcw - 8, 40, rq, 20, 400, p.strong, mobile_kmob::ALIGN_CENTER, true, false, true);
                mobile_kmob::layer_end(fb);
            } else {
                mobile_kmob::rect(fb, rx + 4, sy + 14, rcw - 8, 40, 20, p.tonal);
                mobile_kmob::text(fb, rx + 4, sy + 14, rcw - 8, 40, rq, 20, 400, p.strong, mobile_kmob::ALIGN_CENTER, true, false, true);
            }
            mobile_kmob::add_hit(fb, mobile_theme::ACT_MSG_REACT, menu_i * 16 + (rqi as! i32), rx, sy + 10, rcw, 48, mobile_kmob::ROLE_BUTTON, "qreact", rq);
        }
        let more_x = 12 + 6 * rcw;
        mobile_theme::draw_circle_plus_icon(fb, more_x + rcw / 2, sy + 34, p.primary_fg);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_REACTION_PICKER, menu_i, more_x, sy + 10, rcw, 48, mobile_kmob::ROLE_BUTTON, "react_more", message::tr(zh, "More reactions", "更多表情回应"));
        mobile_kmob::line(fb, 16, sy + 64, ui.w - 16, sy + 64, 6, p.divider);

        let editable = chat_state::can_edit_text(m);
        let albls: const u8[:][10] = [
            message::tr(zh, "Copy", "复制"),
            message::tr(zh, "Forward", "转发"),
            message::tr(zh, "Quote", "引用"),
            message::tr(zh, "Translate", "翻译"),
            if chat_state::favorite_index(st,m.msg_id[..]) >= 0 { message::tr(zh, "Unsave", "取消收藏") } else { message::tr(zh, "Favorite", "收藏") },
            message::tr(zh, "Select", "多选"),
            message::tr(zh, "Delete", "删除"),
            message::tr(zh, "Recall", "撤回"),
            message::tr(zh, "Edit", "编辑"),
            if st.top_msg_id[..] == m.msg_id[..] { message::tr(zh,"Unpin","取消置顶") } else { message::tr(zh,"Pin","置顶") }
        ];
        let aacts: i32[10] = [
            mobile_theme::ACT_MSG_COPY,
            mobile_theme::ACT_MSG_FORWARD,
            mobile_theme::ACT_MSG_REPLY,
            mobile_theme::ACT_MSG_TRANSLATE,
            mobile_theme::ACT_MSG_FAVORITE,
            mobile_theme::ACT_MSG_MULTI_START,
            mobile_theme::ACT_MSG_DELETE,
            mobile_theme::ACT_MSG_RECALL,
            mobile_theme::ACT_MSG_EDIT, mobile_theme::ACT_MSG_PIN
        ];
        let order: i32[10] = [0,8,1,2,3,4,9,5,6,7];
        var visible: i32[>..] = [];
        for item in order {
            if item == 8 && !editable { continue; }
            if item == 7 && (!m.is_send || m.msg_id.len == 0) { continue; }
            if item == 9 && !chat_state::may_pin(st.active_ch_type, st.group_role, m.msg_id.len > 0, m.is_recalled) { continue; }
            visible.push(item);
        }
        let cols: i32 = if visible.len > 8 { 5 } else { 4 };
        let gw4 = (ui.w - 24) / cols;
        for j in visible.len {
            let pos = j as! i32;
            let ai = visible[j];
            let col_i: i32 = pos % cols;
            let row_i: i32 = pos / cols;
            let ax = 12 + col_i * gw4;
            let ay = sy + 72 + row_i * 74;
            let is_red = ai == 6 || ai == 7;
            let fg = if is_red { p.danger } else { p.strong };
            let bg = if is_red { p.danger_bg } else { p.tonal };
            mobile_kmob::rect(fb, ax + gw4 / 2 - 21, ay, 42, 42, 13, bg);
            mobile_theme::draw_message_icon(fb, aacts[ai], ax + gw4 / 2, ay + 21, fg, bg);
            mobile_kmob::text(fb, ax, ay + 43, gw4, 22, albls[ai], 12, 500, fg, mobile_kmob::ALIGN_CENTER, true, rtl, true);
            mobile_kmob::add_hit(fb, aacts[ai], menu_i, ax, ay, gw4, 68, mobile_kmob::ROLE_BUTTON, "msg_act", albls[ai]);
        }

        let cy_c = sy + mobile_theme::MSG_SHEET_HEIGHT - 60;
        mobile_kmob::rect(fb, 0, cy_c, ui.w, 8, 0, p.bg);
        let c_lbl = message::tr(zh, "Cancel", "取消");
        mobile_kmob::text(fb, 0, cy_c + 8, ui.w, 50, c_lbl, 15, 500, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_SHEET, 0, 0, cy_c + 8, ui.w, 50, mobile_kmob::ROLE_BUTTON, "sheet_cancel", c_lbl);
        mobile_kmob::layer_end(fb);
        fb.accept_hits = saved_hm2;
    }
}
