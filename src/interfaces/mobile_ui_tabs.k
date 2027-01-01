// KChat Mobile Interface Layer: Primary 3-Tab Views (Chats, Contacts, Me).
// WeChat Mobile spatial rhythm (centered header, swipe-left actions, colored Contacts tiles,
// edge-to-edge Me sections) rendered in KChat Desktop's Kense OS Zeron palette.

namespace mobile_ui_tabs;

import std;
import src.domain.message;
import src.domain.mobile_nav;
import src.domain.mobile_motion;
import src.domain.release_info;
import src.domain.translator;
import src.application.chat_state;
import src.application.update_status;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_host;
import src.interfaces.mobile_theme;

// A manual reminder has no message count. Muted chats also use a dot.
fn has_unread(count: i64, tagged: bool) -> bool
    ensures exact: result == (count > 0 || tagged)
{
    return count > 0 || tagged;
}

fn unread_dot(count: i64, tagged: bool, muted: bool) -> bool
    ensures exact: result == ((count > 0 || tagged) && (muted || count <= 0))
{
    return if count > 0 { muted } else { tagged };
}

fn filter_matches(filter: i32, unread: bool, group: bool, pinned: bool) -> bool
    ensures all_rows: filter != 0 || result
    ensures unread_only: filter != 1 || result == unread
    ensures group_only: filter != 2 || result == group
    ensures pinned_only: filter != 3 || result == pinned
    ensures valid: !result || (filter >= 0 && filter <= 3)
{
    return filter == chat_state::FILTER_ALL ||
        (filter == chat_state::FILTER_UNREAD && unread) ||
        (filter == chat_state::FILTER_GROUPS && group) ||
        (filter == chat_state::FILTER_PINNED && pinned);
}

// Keep the inbox selection separate from the global search scope.
fn select_chat_filter(ui: mobile_theme::MobileUiState&, filter: i32) {
    if filter < chat_state::FILTER_ALL || filter > chat_state::FILTER_PINNED { return; }
    ui.chat_filter = filter;
    ui.conv_scroll_y = 0;
    ui.scroll_vel = 0;
    ui.swipe_conv_idx = -1;
    ui.swipe_row = chat_state::Removal { .. };
    ui.swipe_offset = 0;
    ui.motion.swipe_cached_idx = -1;
    ui.motion.swipe_x_cur = 0;
    ui.motion.swipe_x_vel = 0;
}

fn conv_matches_filter(st: const chat_state::KChatState&, c: const chat_state::ConversationItem&, flt: i32, q: const u8[:]) -> bool {
    if !filter_matches(flt, has_unread(c.unread_count, c.unread_tag), c.channel_type == 2, c.is_top) { return false; }
    if q.len > 0 {
        let rt = chat_state::resolve_conv_title(st, c.target_id[..], c.channel_type, c.title[..]);
        if chat_state::matches_ci(rt, q) || chat_state::matches_ci(c.preview[..], q) || chat_state::matches_ci(c.target_id[..], q) { return true; }
        if c.channel_type == 1 {
            let fi = chat_state::friend_index(st, c.target_id[..]);
            if fi >= 0 && (chat_state::matches_ci(st.friends[fi].nickname[..], q) || chat_state::matches_ci(st.friends[fi].account[..], q)) { return true; }
        }
        return false;
    }
    return true;
}

fn find_draft_for(st: const chat_state::KChatState&, target: const u8[:], ch: i32) -> i64 {
    for i in st.drafts.len {
        if st.drafts[i].channel == ch && st.drafts[i].target[..] == target && st.drafts[i].text.len > 0 {
            return i as i64;
        }
    }
    return -1;
}

fn preview_width(width: i32, muted: bool) -> i32
    ensures nonnegative: result >= 0
    ensures fits_row: result == 0 || result <= width
    ensures reserve_bell: !muted || width <= 26 || result == width - 26
    ensures reserve_gap: muted || width <= 8 || result == width - 8
    ensures narrow: width > 8 && (!muted || width > 26) || result == 0
{
    let inset: i32 = if muted { 26 } else { 8 };
    return if width <= inset { 0 } else { width - inset };
}

fn preview_tag_width(width: i32, measured: i32) -> i32
    requires available: width >= 0
    ensures inside: result >= 0 && result <= width
    ensures absent: measured > 0 || result == 0
    ensures separate: measured <= 0 || measured >= width - 2 || result == measured + 2
    ensures clipped: measured <= 0 || measured < width - 2 || result == width
{
    if measured <= 0 { return 0; }
    return if measured >= width - 2 { width } else { measured + 2 };
}

fn draw_preview(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&, tx: i32, y: i32,
                tw: i32, muted: bool, rtl: bool, tag: const u8[:], tag_color: u32, text: const u8[:]) {
    let width = preview_width(tw, muted);
    if width == 0 { return; }
    let x = if rtl { tx + (tw - width) } else { tx };
    var measured: i32 = 0;
    var height: i32 = 0;
    if tag.len > 0 { mobile_host::measure_text(tag, 13, 500, 120, measured, height); }
    let tag_w = preview_tag_width(width, measured);
    let body_w = width - tag_w;
    if tag_w > 0 {
        mobile_kmob::text(fb, if rtl { x + body_w } else { x }, y, tag_w, 19, tag, 13, 500, tag_color,
            if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, rtl, true);
    }
    if body_w > 0 && text.len > 0 {
        let body_x = if rtl { x } else { x + tag_w };
        let body_rtl = rtl || message::has_rtl_script(text);
        mobile_kmob::clip_push(fb, body_x, y, body_w, 19);
        mobile_kmob::text(fb, body_x, y, body_w, 19, text, 13, 400, p.muted,
            if body_rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, body_rtl, true);
        mobile_kmob::clip_pop(fb);
    }
}

// =========================================================================
// Tab 1: Chats (WeChat Inbox + Swipe Actions + Draft / Mention Prefixes)
// =========================================================================

fn render_chats_tab(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                    st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let mgn: i32 = 16;
    let hh: i32 = 48;

    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.surface);

    // Centered Zeron Header: KChat(N) + Search + Circle-Plus
    let hy = ui.safe_top;
    mobile_kmob::rect(fb, 0, 0, ui.w, hy + hh, 0, p.bar);
    mobile_kmob::line(fb, 0, hy + hh - 1, ui.w, hy + hh - 1, 6, p.divider);

    let total_un = chat_state::total_unread(st);
    var hdr_title: u8[>..] = [];
    hdr_title.append("KChat");
    if total_un > 0 {
        hdr_title.push('(');
        format(hdr_title, total_un);
        hdr_title.push(')');
    }
    mobile_kmob::text(fb, 84, hy, ui.w - 168, hh, hdr_title[..], 17, 600, p.strong, mobile_kmob::ALIGN_CENTER, true, false, true);

    let plus_cx = if rtl { 28 } else { ui.w - 28 };
    let srch_cx = if rtl { 70 } else { ui.w - 70 };
    mobile_theme::draw_search_icon(fb, srch_cx, hy + hh / 2, p.strong);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_SEARCH, 0, srch_cx - 20, hy, 40, hh, mobile_kmob::ROLE_BUTTON, "hdr_search", "Search");
    mobile_theme::draw_circle_plus_icon(fb, plus_cx, hy + hh / 2, p.strong);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_QUICK_MENU, 0, plus_cx - 20, hy, 40, hh, mobile_kmob::ROLE_BUTTON, "hdr_plus", "Actions");

    var y = hy + hh;
    let slot = ui.w / 4;
    for j in 4 {
        let filter = j as! i32;
        let pos = if rtl { 3 - filter } else { filter };
        let x = pos * slot;
        let w = if pos == 3 { ui.w - x } else { slot };
        let selected = ui.chat_filter == filter;
        let label = if filter == chat_state::FILTER_ALL { message::tr(zh,"All","全部") }
            else if filter == chat_state::FILTER_UNREAD { message::tr(zh,"Unread","未读") }
            else if filter == chat_state::FILTER_GROUPS { message::tr(zh,"Groups","群聊") }
            else { message::tr(zh,"Pinned","置顶") };
        if selected { mobile_kmob::rect(fb,x+4,y+7,w-8,34,17,p.tonal); }
        mobile_kmob::text(fb,x,y,w,48,label,14,if selected { 600 } else { 400 },
            if selected { p.primary_fg } else { p.muted },mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_CONV_FILTER,filter,x,y,w,48,mobile_kmob::ROLE_TAB,
            if selected { "inbox_selected" } else { "inbox_filter" },label);
    }
    y += 48;


    // Slim non-intrusive status strip (offline preview / connecting)
    if st.demo || !st.ws_connected {
        mobile_kmob::rect(fb, 0, y, ui.w, 36, 0, p.bg);
        var banner_buf: u8[>..] = [];
        if st.demo {
            banner_buf.append(message::tr(zh, "Offline Preview · Tap to configure gateway", "离线预览模式 · 点击配置服务网关"));
        } else if ui.redial_busy {
            banner_buf.append(message::tr(zh, "Reconnecting…", "正在重连…"));
        } else if st.ws_last_error.len > 0 {
            banner_buf.append(message::tr(zh, "Offline · ", "已断开 · "));
            banner_buf.append(st.ws_last_error[..]);
        } else {
            banner_buf.append(message::tr(zh, "Offline · Tap to reconnect", "网络已断开 · 点击立即重连"));
        }
        let banner_txt = banner_buf[..];
        let ic_x = if rtl { ui.w - 26 } else { 26 };
        mobile_theme::draw_server_icon(fb, ic_x, y + 18, p.muted);
        mobile_kmob::text(fb, 46, y, ui.w - 82, 36, banner_txt, 12, 400, p.muted, if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, rtl, true);
        if st.demo || !ui.redial_busy {
            mobile_theme::draw_chevron_small(fb, if rtl { 20 } else { ui.w - 20 }, y + 18, p.faint, false);
            mobile_kmob::add_hit(fb, if st.demo { mobile_theme::ACT_OPEN_SERVER_CFG } else { mobile_theme::ACT_RECONNECT },
                0, 0, y, ui.w, 36, mobile_kmob::ROLE_BUTTON, "chats_banner", banner_txt);
        }
        mobile_kmob::line(fb, 0, y + 35, ui.w, y + 35, 6, p.divider);
        y += 36;
    }

    let tab_y = ui.h - 56 - ui.safe_bottom;
    let list_h = if tab_y > y { tab_y - y } else { 0 };
    let row_h = mobile_nav::conversation_row_height(st.compact_density);

    var visible_cnt: i32 = 0;
    for i in st.conversations.len {
        if conv_matches_filter(st, st.conversations[i], ui.chat_filter, "") { visible_cnt += 1; }
    }
    let content_h = visible_cnt * row_h + 8;
    ui.conv_scroll_max = if content_h > list_h { content_h - list_h } else { 0 };
    ui.conv_scroll_y = mobile_nav::clamp_scroll(ui.conv_scroll_y, ui.conv_scroll_max);

    let saved_top = fb.hit_top;
    let saved_bottom = fb.hit_bottom;
    fb.hit_top = y;
    fb.hit_bottom = tab_y;
    mobile_kmob::clip_push(fb, 0, y, ui.w, list_h, 0);
    if visible_cnt == 0 {
        let empty = if ui.chat_filter == chat_state::FILTER_UNREAD { message::tr(zh,"No unread chats","暂无未读会话") }
            else if ui.chat_filter == chat_state::FILTER_GROUPS { message::tr(zh,"No group chats","暂无群聊") }
            else if ui.chat_filter == chat_state::FILTER_PINNED { message::tr(zh,"No pinned chats","暂无置顶会话") }
            else { message::tr(zh,"No conversations yet","暂无聊天") };
        mobile_kmob::text(fb, 32, y + list_h / 3, ui.w - 64, 24, empty, 15, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    } else {
        var row_idx: i32 = 0;
        var tbuf: u8[>..] = [];
        var preview_line: u8[>..] = [];
        for i in st.conversations.len {
            let c = st.conversations[i];
            if !conv_matches_filter(st, c, ui.chat_filter, "") { continue; }
            let ry = y + row_idx * row_h - ui.conv_scroll_y;
            row_idx += 1;
            if ry + row_h >= y && ry <= tab_y {
                let sw_idx = if ui.motion.last_tick_ms == 0 { ui.swipe_conv_idx }
                    else if ui.swipe_conv_idx >= 0 { ui.swipe_conv_idx }
                    else { ui.motion.swipe_cached_idx };
                let sw_raw = if ui.motion.last_tick_ms == 0 { ui.swipe_offset } else { ui.motion.swipe_x_cur };
                let is_swiped = (sw_idx == (i as! i32) && sw_raw > 0);
                let shift: i32 = if is_swiped { mobile_nav::clamp_swipe_reveal(sw_raw, 240) } else { 0 };

                // Revealed WeChat Swipe-Left Action Buttons (Pin / Read / Mute / Delete)
                if shift > 8 {
                    let bw: i32 = 60;
                    let ax0 = ui.w - 240;
                    let lbl_pin = if c.is_top { message::tr(zh, "Unpin", "取消置顶") } else { message::tr(zh, "Pin", "置顶") };
                    let lbl_unr = if has_unread(c.unread_count, c.unread_tag) { message::tr(zh, "Read", "已读") } else { message::tr(zh, "Unread", "未读") };
                    let lbl_mut = if c.undisturb { message::tr(zh, "Sound", "提醒") } else { message::tr(zh, "Mute", "免打扰") };
                    let lbl_del = message::tr(zh, "Delete", "删除");

                    mobile_kmob::rect(fb, ax0, ry, bw, row_h, 0, mobile_kmob::rgba(0x404040));
                    mobile_kmob::text(fb, ax0, ry, bw, row_h, lbl_pin, 11, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_CONV_PIN, i as! i32, ax0, ry, bw, row_h, mobile_kmob::ROLE_BUTTON, "sw_pin", lbl_pin);

                    mobile_kmob::rect(fb, ax0 + bw, ry, bw, row_h, 0, p.primary);
                    mobile_kmob::text(fb, ax0 + bw, ry, bw, row_h, lbl_unr, 12, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_CONV_UNREAD, i as! i32, ax0 + bw, ry, bw, row_h, mobile_kmob::ROLE_BUTTON, "sw_unr", lbl_unr);

                    mobile_kmob::rect(fb, ax0 + bw * 2, ry, bw, row_h, 0, mobile_kmob::rgba(0xb45309));
                    mobile_kmob::text(fb, ax0 + bw * 2, ry, bw, row_h, lbl_mut, 12, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_CONV_MUTE, i as! i32, ax0 + bw * 2, ry, bw, row_h, mobile_kmob::ROLE_BUTTON, "sw_mut", lbl_mut);

                    mobile_kmob::rect(fb, ax0 + bw * 3, ry, bw, row_h, 0, mobile_kmob::rgba(0xdc2626));
                    mobile_kmob::text(fb, ax0 + bw * 3, ry, bw, row_h, lbl_del, 12, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_CONV_DELETE, i as! i32, ax0 + bw * 3, ry, bw, row_h, mobile_kmob::ROLE_BUTTON, "sw_del", lbl_del);
                }

                let row_x = -shift;
                let row_bg = if mobile_theme::is_pressed(ui, mobile_theme::ACT_OPEN_CONV, i as! i32) { p.tonal_pressed }
                    else if c.is_top { p.pinned }
                    else { p.surface };
                mobile_kmob::rect(fb, row_x, ry, ui.w, row_h, 0, row_bg);

                let av_sz: i32 = 48;
                let av_x = row_x + (if rtl { ui.w - mgn - av_sz } else { mgn });
                let av_y = ry + (row_h - av_sz) / 2;
                let tname = chat_state::resolve_conv_title(st, c.target_id[..], c.channel_type, c.title[..]);
                mobile_theme::draw_avatar(fb, p, st, ui, av_x, av_y, av_sz, c.target_id[..], tname, c.channel_type == 2);

                // Unread badge perched cleanly on top-right corner of squircle avatar
                if has_unread(c.unread_count, c.unread_tag) {
                    if unread_dot(c.unread_count, c.unread_tag, c.undisturb) {
                        let bx = if rtl { av_x - 3 } else { av_x + av_sz - 5 };
                        mobile_kmob::rect(fb, bx, av_y - 3, 10, 10, 5, p.danger);
                    } else {
                        var ub: u8[>..] = [];
                        if c.unread_count > 99 { ub.append("99+"); } else { format(ub, c.unread_count); }
                        let bw: i32 = if ub.len >= 3 { 26 } else if ub.len == 2 { 20 } else { 18 };
                        let bx = if rtl { av_x - 6 } else { av_x + av_sz - bw / 2 - 4 };
                        mobile_kmob::rect(fb, bx, av_y - 6, bw, 18, 9, p.danger);
                        mobile_kmob::text(fb, bx, av_y - 6, bw, 18, ub[..], 11, 700, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
                    }
                }

                let tx: i32 = row_x + (if rtl { mgn } else { mgn + av_sz + 12 });
                let tw: i32 = ui.w - mgn * 2 - av_sz - 12;
                let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };

                tbuf.clear();
                if c.sort_time > 0 { chat_state::format_time_short(c.sort_time, tbuf); }
                let tm_x = row_x + (if rtl { mgn } else { ui.w - mgn - 56 });
                if tbuf.len > 0 && tw >= 56 {
                    mobile_kmob::text(fb, tm_x, av_y + 3, 56, 18, tbuf[..], 12, 400, p.faint, if rtl { mobile_kmob::ALIGN_LEFT } else { mobile_kmob::ALIGN_RIGHT }, true, false, true);
                }

                let title_pt = mobile_theme::scaled_pt(16, st.font_size_level);
                if tw > 60 {
                    mobile_kmob::text(fb, if rtl { tx + 60 } else { tx }, av_y + 2, tw - 60, 22, tname, title_pt, 500, p.strong, al, true, rtl, true);
                }

                // Preview line with red [草稿] / amber [有人@我] prefix + right mute bell
                let dr_i = find_draft_for(st, c.target_id[..], c.channel_type);
                let current_draft = st.has_active_conv && c.channel_type == st.active_ch_type &&
                    c.target_id[..] == st.active_target[..] && st.in_composer.len > 0;
                let drafting = current_draft || dr_i >= 0;
                let tag = if drafting { message::tr(zh, "[Draft] ", "[草稿] ") }
                    else if c.mentioned { message::tr(zh, "[@You] ", "[有人@我] ") } else { "" };
                let raw = if current_draft { st.in_composer[..] }
                    else if dr_i >= 0 { st.drafts[dr_i].text[..] }
                    else if c.preview.len > 0 || c.mentioned { c.preview[..] }
                    else { message::tr(zh, "Start chatting", "开始聊天") };
                message::single_line_preview(raw, preview_line, raw.len);
                draw_preview(fb, p, tx, av_y + 29, tw, c.undisturb, rtl, trim(tag),
                    if drafting { p.danger } else { p.amber }, preview_line[..]);

                if c.undisturb {
                    mobile_theme::draw_mute_bell_icon(fb, row_x + (if rtl { mgn + 8 } else { ui.w - mgn - 8 }), av_y + 38, p.faint);
                }

                let div_l = row_x + (if rtl { 0 } else { mgn + av_sz + 12 });
                let div_r = row_x + (if rtl { ui.w - mgn - av_sz - 12 } else { ui.w });
                mobile_kmob::line(fb, div_l, ry + row_h - 1, div_r, ry + row_h - 1, 6, p.divider);
                if shift == 0 {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_CONV, i as! i32, 0, ry, ui.w, row_h, mobile_kmob::ROLE_BUTTON, "conv_row", tname);
                } else {
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_SHEET, 0, 0, ry, ui.w - 240, row_h, mobile_kmob::ROLE_BUTTON, "conv_unswipe", tname);
                }
            }
        }
    }
    mobile_kmob::clip_pop(fb);
    fb.hit_top = saved_top;
    fb.hit_bottom = saved_bottom;
    mobile_theme::draw_bottom_tabs(fb, p, st, ui);

    // Iconic WeChat Dark Floating Top-Right '+' Popover Menu (Tip-Anchored Scale + Fade!)
    let qp: i32 = if ui.motion.last_tick_ms == 0 {
        if ui.quick_menu_open { 1000 } else { 0 }
    } else {
        ui.motion.quick_menu_p
    };
    if qp > 0 {
        let e = mobile_motion::ease_ios_decel(qp);
        let a_u8 = mobile_motion::scale_alpha_u8(255, mobile_motion::ease_smooth(qp));
        let sc = 820 + (180 * e) / 1000;
        let saved_hits = fb.accept_hits;
        if !ui.quick_menu_open { fb.accept_hits = false; }
        mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_SHEET, 0, 0, 0, ui.w, ui.h, mobile_kmob::ROLE_REGION, "qm_scrim", "Close");
        let pw: i32 = 178;
        let px = if rtl { 10 } else { ui.w - pw - 10 };
        let py = hy + hh + 7;
        let ph: i32 = 250;
        if a_u8 > 0 {
            mobile_kmob::layer_begin(fb, px - 24, py - 24, pw + 48, ph + 48, a_u8);
            mobile_kmob::layer_scale_pivot(fb, plus_cx, py - 4, sc);
            mobile_kmob::shadow(fb, px + 2, py + 4, pw - 4, ph - 4, 8, 16, mobile_kmob::rgba(0x000000, 68));
            mobile_kmob::triangle(fb, plus_cx - 6, py - 6, 12, 7, 5, p.popover);
            mobile_kmob::rect(fb, px, py, pw, ph, 8, p.popover, p.divider, 1);
            let qlabels: const u8[:][5] = [
                message::tr(zh, "Scan", "扫一扫"),
                message::tr(zh, "New Group", "发起群聊"),
                message::tr(zh, "Add Friend", "添加朋友"),
                message::tr(zh, "My QR Code", "我的二维码"),
                message::tr(zh, "Sync Messages", "刷新同步")
            ];
            let qacts: i32[5] = [
                mobile_theme::ACT_OPEN_QR_SCAN,
                mobile_theme::ACT_OPEN_CREATE_GRP,
                mobile_theme::ACT_OPEN_ADD_FRIEND,
                mobile_theme::ACT_OPEN_QR_CARD,
                mobile_theme::ACT_REFRESH
            ];
            for qi in 5 {
                let ry = py + (qi as! i32) * 50;
                let qic_x = if rtl { px + pw - 26 } else { px + 24 };
                if qi == 0 { mobile_theme::draw_scan_frame_icon(fb, qic_x, ry + 25, 0xffffffff); }
                else if qi == 1 { mobile_theme::draw_group_chat_icon(fb, qic_x, ry + 25, 0xffffffff); }
                else if qi == 2 { mobile_theme::draw_add_friend_icon(fb, qic_x, ry + 25, 0xffffffff); }
                else if qi == 3 { mobile_theme::draw_qr_icon(fb, qic_x, ry + 25, 0xffffffff); }
                else { mobile_theme::draw_sync_icon(fb, qic_x, ry + 25, 0xffffffff); }
                mobile_kmob::text(fb, if rtl { px + 14 } else { px + 48 }, ry, pw - 62, 50, qlabels[qi], 15, 400, 0xffffffff, if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, rtl, true);
                if qi < 4 { mobile_kmob::line(fb, if rtl { px + 14 } else { px + 48 }, ry + 49, if rtl { px + pw - 48 } else { px + pw - 12 }, ry + 49, 6, mobile_kmob::rgba(0xffffff, 24)); }
                mobile_kmob::add_hit(fb, qacts[qi], 0, px, ry, pw, 50, mobile_kmob::ROLE_BUTTON, "qm_item", qlabels[qi]);
            }
            mobile_kmob::layer_end(fb);
        }
        fb.accept_hits = saved_hits;
    }
}

fn contact_section_bucket(name: const u8[:]) -> u8 {
    if name.len == 0 { return '#'; }
    let c = name[0];
    if c >= 'a' && c <= 'z' { return (c - 32) as! u8; }
    if c >= 'A' && c <= 'Z' { return c; }
    return '#';
}

// =========================================================================
// Tab 2: Contacts (WeChat Function Tiles + A-Z Section + Profile Card Entry)
// =========================================================================

fn str_less_ci(a: const u8[:], b: const u8[:]) -> bool {
    let lim = if a.len < b.len { a.len } else { b.len };
    for i in lim {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca = ca + 32; }
        if cb >= 'A' && cb <= 'Z' { cb = cb + 32; }
        if ca != cb { return ca < cb; }
    }
    return a.len < b.len;
}

fn render_contacts_tab(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                       st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let mgn: i32 = 16;
    let hh: i32 = 48;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };

    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);

    let sub_view = st.contacts_tab != chat_state::TAB_FRIENDS;
    let htitle = if st.contacts_tab == chat_state::TAB_GROUPS {
        message::tr(zh, "Group Chats", "群聊")
    } else if st.contacts_tab == chat_state::TAB_REQUESTS {
        message::tr(zh, "New Friends", "新的朋友")
    } else {
        message::tr(zh, "Contacts", "通讯录")
    };
    let y0 = mobile_theme::draw_nav_header(fb, p, ui, htitle, rtl, sub_view, mobile_theme::ACT_CONTACTS_TAB_BASE, chat_state::TAB_FRIENDS);

    if !sub_view {
        let hy = ui.safe_top;
        let add_cx = if rtl { 28 } else { ui.w - 28 };
        let srch_cx = if rtl { 70 } else { ui.w - 70 };
        mobile_theme::draw_search_icon(fb, srch_cx, hy + hh / 2, p.strong);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_SEARCH, 0, srch_cx - 20, hy, 40, hh, mobile_kmob::ROLE_BUTTON, "ct_search", "Search");
        mobile_theme::draw_add_friend_icon(fb, add_cx, hy + hh / 2, p.strong);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_ADD_FRIEND, 0, add_cx - 20, hy, 40, hh, mobile_kmob::ROLE_BUTTON, "ct_add", "Add");
    }

    let tab_y = ui.h - 56 - ui.safe_bottom;
    let list_h = if tab_y > y0 { tab_y - y0 } else { 0 };
    let row_h: i32 = 56;
    let csub_anim = ui.motion.contacts_sub_p < 1000;
    let c_saved_top = fb.hit_top;
    let c_saved_bot = fb.hit_bottom;
    fb.hit_top = y0;
    fb.hit_bottom = tab_y;
    mobile_kmob::clip_push(fb, 0, y0, ui.w, list_h, 0);
    if csub_anim {
        let ce = mobile_motion::ease_ios_decel(ui.motion.contacts_sub_p);
        let cdir: i32 = if ui.motion.contacts_sub_to != chat_state::TAB_FRIENDS { 1 } else { -1 };
        let rtl_c: i32 = if rtl { -1 } else { 1 };
        let cdx = cdir * rtl_c * ((36 * (1000 - ce)) / 1000);
        let ca = mobile_motion::scale_alpha_u8(255, ce);
        mobile_kmob::layer_begin(fb, 0, y0, ui.w, list_h, if ca < 16 { 16 } else { ca });
        mobile_kmob::layer_translate(fb, cdx, 0);
    }

    if st.contacts_tab == chat_state::TAB_GROUPS {
        ui.list_scroll_max = if (st.groups.len as! i32) * row_h > list_h { (st.groups.len as! i32) * row_h - list_h } else { 0 };
        ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);
        if st.groups.len == 0 {
            mobile_kmob::text(fb, 32, y0 + list_h / 3, ui.w - 64, 24, message::tr(zh, "No group chats", "暂无群聊"), 15, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        } else {
            for i in st.groups.len {
                let g = st.groups[i];
                let ry = y0 + (i as! i32) * row_h - ui.list_scroll_y;
                if ry + row_h >= y0 && ry <= tab_y {
                    mobile_kmob::rect(fb, 0, ry, ui.w, row_h, 0, p.surface);
                    let ax = if rtl { ui.w - mgn - 40 } else { mgn };
                    let gname = if g.group_name.len > 0 { g.group_name[..] } else { g.group_id[..] };
                    mobile_theme::draw_avatar(fb, p, st, ui, ax, ry + 8, 40, g.group_id[..], gname, true);
                    let tx: i32 = if rtl { mgn } else { mgn + 52 };
                    mobile_kmob::text(fb, tx, ry, ui.w - mgn * 2 - 52, row_h, gname, 16, 400, p.strong, al, true, rtl, true);
                    mobile_kmob::line(fb, tx, ry + row_h - 1, ui.w, ry + row_h - 1, 6, p.divider);
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_GROUP_CHAT, i as! i32, 0, ry, ui.w, row_h, mobile_kmob::ROLE_BUTTON, "grp_row", gname);
                }
            }
        }
    } else if st.contacts_tab == chat_state::TAB_REQUESTS {
        let height: i32 = 72;
        let overflow = (st.requests.len as! i32) * height - list_h;
        ui.list_scroll_max = if overflow > 0 { overflow } else { 0 };
        ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y,ui.list_scroll_max);
        let old_top = fb.hit_top;
        let old_bottom = fb.hit_bottom;
        fb.hit_top = y0;
        fb.hit_bottom = tab_y;
        if st.requests.len == 0 {
            let empty = message::tr(zh,"No friend requests","暂无好友申请");
            mobile_kmob::text(fb,32,y0+list_h/3,ui.w-64,24,empty,15,400,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);
            mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,32,y0+list_h/3,ui.w-64,24,"req_empty",empty);
        }
        for i in st.requests.len {
            let ry = y0 + (i as! i32)*height - ui.list_scroll_y;
            if ry+height <= y0 || ry >= tab_y { continue; }
            let r = st.requests[i];
            let nm = chat_state::resolve_user_name(st,r.user_id[..],r.nickname[..],false);
            let note = if r.outgoing { message::tr(zh,"Pending approval","等待对方验证") }
                else if r.greeting.len > 0 { r.greeting[..] } else { message::tr(zh,"Friend request","请求添加你为好友") };
            let side: i32 = if r.outgoing { 100 } else { 148 };
            let tx = if rtl { side } else { 68 };
            let tw = ui.w-68-side;
            mobile_kmob::rect(fb,0,ry,ui.w,height,0,p.surface);
            mobile_theme::draw_avatar(fb,p,st,ui,if rtl { ui.w-56 } else { 16 },ry+16,40,r.user_id[..],nm,false);
            mobile_kmob::text(fb,tx,ry+11,tw,24,nm,16,500,p.strong,al,true,rtl,true);
            mobile_kmob::text(fb,tx,ry+37,tw,22,note,13,400,p.muted,al,true,rtl,true);
            mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,tx,ry+11,tw,24,"req_name",nm);
            mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,tx,ry+37,tw,22,"req_note",note);
            let ready = ui.contact_change.seq == 0;
            let w: i32 = if r.outgoing { 84 } else { 64 };
            let x = if rtl { 12 } else { ui.w-12-w };
            let label = if r.outgoing { message::tr(zh,"Withdraw","撤回") } else { message::tr(zh,"Decline","拒绝") };
            mobile_kmob::rect(fb,x,ry+19,w,34,7,p.tonal);
            mobile_kmob::text(fb,x,ry+19,w,34,label,13,500,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);
            if ready {
                mobile_kmob::add_hit(fb,if r.outgoing { mobile_theme::ACT_CANCEL_REQ } else { mobile_theme::ACT_REJECT_REQ },
                    i as! i32,x,ry+12,w,48,mobile_kmob::ROLE_BUTTON,if r.outgoing { "req_cancel" } else { "req_no" },label);
            }
            if !r.outgoing {
                let ax = if rtl { 82 } else { ui.w-146 };
                let ok = message::tr(zh,"Accept","接受");
                mobile_kmob::rect(fb,ax,ry+19,64,34,7,if ready { p.primary } else { p.muted });
                mobile_kmob::text(fb,ax,ry+19,64,34,ok,13,600,if ready { p.primary_on } else { 0xffffffff },mobile_kmob::ALIGN_CENTER,true,rtl,true);
                if ready { mobile_kmob::add_hit(fb,mobile_theme::ACT_ACCEPT_REQ,i as! i32,ax,ry+12,64,48,mobile_kmob::ROLE_BUTTON,"req_ok",ok); }
            }
            mobile_kmob::line(fb,0,ry+71,ui.w,ry+71,6,p.divider);
        }
        fb.hit_top = old_top;
        fb.hit_bottom = old_bottom;
    } else {
        // 3 Function Entry Tiles: New Friends / Group Chats / Blocked List
        var sec_cnt: i32 = 0;
        var prev_b: u8 = 0;
        // Build sorted friend indices by A-Z bucket then resolved name so section headers never duplicate.
        var f_order: i64[>..] = [];
        for i in st.friends.len { f_order.push(i); }
        for a in f_order.len {
            for b in a + 1..f_order.len {
                let fa = st.friends[f_order[a]];
                let fb_i = st.friends[f_order[b]];
                let na = chat_state::resolve_user_name(st, fa.user_id[..], fa.nickname[..], false);
                let nb = chat_state::resolve_user_name(st, fb_i.user_id[..], fb_i.nickname[..], false);
                let ba = contact_section_bucket(na);
                let bb = contact_section_bucket(nb);
                let ka: u8 = if ba == '#' { 127 } else { ba };
                let kb: u8 = if bb == '#' { 127 } else { bb };
                if kb < ka || (kb == ka && str_less_ci(nb, na)) {
                    let tmp = f_order[a];
                    f_order[a] = f_order[b];
                    f_order[b] = tmp;
                }
            }
        }
        var sec_cnt: i32 = 0;
        var prev_b: u8 = 0;
        for oi in f_order.len {
            let f = st.friends[f_order[oi]];
            let b = contact_section_bucket(chat_state::resolve_user_name(st, f.user_id[..], f.nickname[..], false));
            if oi == 0 || b != prev_b { sec_cnt += 1; prev_b = b; }
        }
        if st.friends.len == 0 { sec_cnt = 1; }
        let top_h: i32 = row_h * 3 + sec_cnt * 28;
        let total_h = top_h + (st.friends.len as! i32) * row_h + 44;
        ui.list_scroll_max = if total_h > list_h { total_h - list_h } else { 0 };
        ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);
        var ry = y0 - ui.list_scroll_y;

        let ax1 = if rtl { ui.w - mgn - 40 } else { mgn };
        let tx1 = if rtl { mgn } else { mgn + 52 };

        // 1. 新的朋友 (KStack monochrome badge)
        if ry + row_h >= y0 && ry <= tab_y {
            mobile_kmob::rect(fb, 0, ry, ui.w, row_h, 0, p.surface);
            mobile_kmob::rect(fb, ax1, ry + 8, 40, 40, 8, p.primary);
            mobile_theme::draw_add_friend_icon(fb, ax1 + 20, ry + 28, p.primary_on);
            let nf_l = message::tr(zh, "New Friends", "新的朋友");
            mobile_kmob::text(fb, tx1, ry, ui.w - mgn * 2 - 80, row_h, nf_l, 16, 400, p.strong, al, true, rtl, true);
            let req_n = chat_state::incoming_count(st);
            if req_n > 0 {
                var rb: u8[>..] = [];
                format(rb, req_n);
                let rx = if rtl { mgn + 8 } else { ui.w - mgn - 20 };
                mobile_kmob::rect(fb, rx, ry + 19, 18, 18, 9, p.danger);
                mobile_kmob::text(fb, rx, ry + 19, 18, 18, rb[..], 11, 700, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
            }
            mobile_kmob::line(fb, tx1, ry + row_h - 1, ui.w, ry + row_h - 1, 6, p.divider);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_CONTACTS_TAB_BASE + 2, chat_state::TAB_REQUESTS, 0, ry, ui.w, row_h, mobile_kmob::ROLE_BUTTON, "ct_new_fr", nf_l);
        }
        ry += row_h;

        // 2. 群聊
        if ry + row_h >= y0 && ry <= tab_y {
            mobile_kmob::rect(fb, 0, ry, ui.w, row_h, 0, p.surface);
            mobile_kmob::rect(fb, ax1, ry + 8, 40, 40, 8, p.tonal);
            mobile_theme::draw_tab_icon(fb, 1, ax1 + 20, ry + 28, p.strong, true);
            let gc_l = message::tr(zh, "Group Chats", "群聊");
            mobile_kmob::text(fb, tx1, ry, ui.w - mgn * 2 - 80, row_h, gc_l, 16, 400, p.strong, al, true, rtl, true);
            if st.groups.len > 0 {
                var gb: u8[>..] = [];
                format(gb, st.groups.len);
                mobile_kmob::text(fb, if rtl { mgn } else { ui.w - mgn - 40 }, ry, 40, row_h, gb[..], 13, 400, p.faint, if rtl { mobile_kmob::ALIGN_LEFT } else { mobile_kmob::ALIGN_RIGHT }, true, false, true);
            }
            mobile_kmob::line(fb, tx1, ry + row_h - 1, ui.w, ry + row_h - 1, 6, p.divider);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_CONTACTS_TAB_BASE + 1, chat_state::TAB_GROUPS, 0, ry, ui.w, row_h, mobile_kmob::ROLE_BUTTON, "ct_groups", gc_l);
        }
        ry += row_h;

        // 3. 黑名单
        if ry + row_h >= y0 && ry <= tab_y {
            mobile_kmob::rect(fb, 0, ry, ui.w, row_h, 0, p.surface);
            mobile_kmob::rect(fb, ax1, ry + 8, 40, 40, 8, p.tonal);
            mobile_theme::draw_shield_icon(fb, ax1 + 20, ry + 28, p.strong);
            let bl_l = message::tr(zh, "Blocked Users", "通讯录黑名单");
            mobile_kmob::text(fb, tx1, ry, ui.w - mgn * 2 - 80, row_h, bl_l, 16, 400, p.strong, al, true, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_BLOCKED, 0, 0, ry, ui.w, row_h, mobile_kmob::ROLE_BUTTON, "ct_blocked", bl_l);
        }
        ry += row_h;

        if st.friends.len == 0 {
            mobile_kmob::rect(fb, 0, ry, ui.w, 28, 0, p.bg);
            mobile_kmob::text(fb, mgn, ry, ui.w - mgn * 2, 28, message::tr(zh, "Contacts", "好友"), 12, 500, p.muted, al, true, rtl, true);
            ry += 28;
            mobile_kmob::text(fb, 32, ry + 40, ui.w - 64, 24, message::tr(zh, "No contacts yet", "暂无联系人"), 15, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        } else {
            var last_bucket: u8 = 0;
            for oi in f_order.len {
                let i = f_order[oi];
                let f = st.friends[i];
                let nm = chat_state::resolve_user_name(st, f.user_id[..], f.nickname[..], false);
                let bucket = contact_section_bucket(nm);
                if oi == 0 || bucket != last_bucket {
                    last_bucket = bucket;
                    if ry + 28 >= y0 && ry <= tab_y {
                        var bhdr: u8[1] = [bucket];
                        mobile_kmob::rect(fb, 0, ry, ui.w, 28, 0, p.bg);
                        mobile_kmob::text(fb, mgn, ry, ui.w - mgn * 2, 28, bhdr[..], 12, 600, p.muted, al, true, false, true);
                    }
                    ry += 28;
                }
                if ry + row_h >= y0 && ry <= tab_y {
                    mobile_kmob::rect(fb, 0, ry, ui.w, row_h, 0, if mobile_theme::is_pressed(ui, mobile_theme::ACT_OPEN_FRIEND_CHAT, i as! i32) { p.tonal_pressed } else { p.surface });
                    let ax = if rtl { ui.w - mgn - 40 } else { mgn };
                    mobile_theme::draw_avatar(fb, p, st, ui, ax, ry + 8, 40, f.user_id[..], nm, false);
                    let tx: i32 = if rtl { mgn } else { mgn + 52 };
                    mobile_kmob::text(fb, tx, ry, ui.w - mgn * 2 - 52, row_h, nm, 16, 400, p.strong, al, true, rtl, true);
                    let same_next = (oi + 1 < f_order.len) &&
                        (contact_section_bucket(chat_state::resolve_user_name(st, st.friends[f_order[oi + 1]].user_id[..], st.friends[f_order[oi + 1]].nickname[..], false)) == bucket);
                    if same_next {
                        mobile_kmob::line(fb, tx, ry + row_h - 1, ui.w, ry + row_h - 1, 6, p.divider);
                    }
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_FRIEND_CHAT, i as! i32, 0, ry, ui.w, row_h, mobile_kmob::ROLE_BUTTON, "fr_row", nm);
                }
                ry += row_h;
            }
            var cnt_s: u8[>..] = [];
            format(cnt_s, st.friends.len);
            cnt_s.append(message::tr(zh, " contact(s)", " 位朋友"));
            mobile_kmob::text(fb, 0, ry + 14, ui.w, 24, cnt_s[..], 13, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        }
    }
    if csub_anim { mobile_kmob::layer_end(fb); }
    mobile_kmob::clip_pop(fb);
    fb.hit_top = c_saved_top;
    fb.hit_bottom = c_saved_bot;
    mobile_theme::draw_bottom_tabs(fb, p, st, ui);
}

// =========================================================================
// Tab 3: Me (WeChat Profile Hub + Favorites + Sessions + Clean Grouped Settings)
// =========================================================================

fn draw_me_row(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&, ui: const mobile_theme::MobileUiState&,
               y: i32, icon_kind: i32, icon_col: u32, label: const u8[:], value: const u8[:],
               act: i32, arg: i32, rtl: bool, show_div: bool) {
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    let ic_x = if rtl { ui.w - 28 } else { 28 };
    if icon_kind == 0 { mobile_theme::draw_star_icon(fb, ic_x, y + 27, icon_col); }
    else if icon_kind == 1 { mobile_theme::draw_devices_icon(fb, ic_x, y + 27, icon_col); }
    else if icon_kind == 2 { mobile_theme::draw_gear_icon(fb, ic_x, y + 27, icon_col); }
    else if icon_kind == 3 { mobile_theme::draw_translate_icon(fb, ic_x, y + 27, icon_col); }
    else if icon_kind == 4 { mobile_theme::draw_bell_icon(fb, ic_x, y + 27, icon_col); }
    else if icon_kind == 5 { mobile_theme::draw_server_icon(fb, ic_x, y + 27, icon_col); }
    else if icon_kind == 7 { mobile_theme::draw_tab_icon(fb,0,ic_x,y + 27,icon_col,false); }
    else { mobile_theme::draw_info_icon(fb, ic_x, y + 27, icon_col); }

    mobile_kmob::text(fb, if rtl { 120 } else { 52 }, y, ui.w - 172, 54, label, 16, 400, p.strong, al, true, rtl, true);
    if value.len > 0 {
        mobile_kmob::text(fb, if rtl { 36 } else { ui.w - 154 }, y, 120, 54, value, 13, 400, p.muted, if rtl { mobile_kmob::ALIGN_LEFT } else { mobile_kmob::ALIGN_RIGHT }, true, rtl, true);
    }
    if act != mobile_theme::ACT_NONE {
        mobile_theme::draw_chevron_small(fb, if rtl { 20 } else { ui.w - 20 }, y + 27, p.faint, false);
        mobile_kmob::add_hit(fb, act, arg, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "me_row", label);
    }
    if show_div {
        mobile_kmob::line(fb, if rtl { 0 } else { 52 }, y + 53, if rtl { ui.w - 52 } else { ui.w }, y + 53, 6, p.divider);
    }
}

fn render_settings_tab(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                       st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };

    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);

    let tab_y = ui.h - 56 - ui.safe_bottom;
    let content_h: i32 = ui.safe_top + 132 + 5 * 8 + 10 * 54 + 16;
    ui.list_scroll_max = if content_h > tab_y { content_h - tab_y } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);

    let me_saved_top = fb.hit_top;
    let me_saved_bot = fb.hit_bottom;
    fb.hit_top = 0;
    fb.hit_bottom = tab_y;
    mobile_kmob::clip_push(fb, 0, 0, ui.w, tab_y, 0);
    var y = -ui.list_scroll_y;

    // 1. Full-Bleed White Profile Header (extends under status bar!)
    let prof_h: i32 = ui.safe_top + 132;
    mobile_kmob::rect(fb, 0, y, ui.w, prof_h, 0, p.surface);
    let my_name = if st.session.nickname.len > 0 { st.session.nickname[..] } else { st.session.user_id[..] };
    let av_y = y + ui.safe_top + 28;
    let av_x = if rtl { ui.w - 24 - 64 } else { 24 };
    mobile_theme::draw_avatar(fb, p, st, ui, av_x, av_y, 64, st.session.user_id[..], my_name, false);

    let px: i32 = if rtl { 24 } else { 104 };
    let pw = ui.w - 156;
    mobile_kmob::text(fb, px, av_y + 2, pw, 28, my_name, 22, 700, p.strong, al, true, rtl, true);

    var wlbl: u8[>..] = [];
    wlbl.append(message::tr(zh, "ID: ", "钱包号："));
    var wshort: u8[>..] = [];
    if st.session.wallet_address.len > 0 { mobile_theme::short_wallet(st.session.wallet_address[..], wshort); }
    else { wshort.append(st.session.user_id[..]); }
    wlbl.append(wshort[..]);
    mobile_kmob::text(fb, px, av_y + 34, pw, 20, wlbl[..], 13, 400, p.muted, al, true, rtl, true);

    // Tap QR icon -> Personal QR Card; tap Profile area -> Self Profile Edit
    let qx = if rtl { 46 } else { ui.w - 46 };
    mobile_theme::draw_qr_icon(fb, qx, av_y + 44, p.muted);
    mobile_theme::draw_chevron_small(fb, if rtl { 20 } else { ui.w - 20 }, av_y + 44, p.faint, false);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_PROFILE, -2, if rtl { 72 } else { 0 }, av_y - 4, ui.w - 72, 88, mobile_kmob::ROLE_BUTTON, "me_profile", my_name);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_QR_CARD, 0, qx - 24, av_y + 18, 56, 52, mobile_kmob::ROLE_BUTTON, "me_qr_btn", "QR");

    let st_pill = if st.demo { message::tr(zh, "+ Offline Preview", "+ 离线预览") }
        else if st.ws_connected { message::tr(zh, "+ Online", "+ 在线") }
        else { message::tr(zh, "+ Connecting", "+ 连接中") };
    var spw: i32 = 0; var sph: i32 = 0;
    mobile_host::measure_text(st_pill, 12, 400, 140, spw, sph);
    let pill_w: i32 = spw + 20;
    let pill_x = if rtl { ui.w - 104 - pill_w } else { px };
    mobile_kmob::rect(fb, pill_x, av_y + 62, pill_w, 24, 12, p.surface, p.divider, 1);
    mobile_kmob::text(fb, pill_x, av_y + 62, pill_w, 24, st_pill, 12, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    y += prof_h + 8;

    // 2. Band 0: WeChat-style Crypto Wallet Entry
    mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, p.surface);
    var usdt_val: u8[>..] = [];
    crypto_pay::format_minor(st.pay_avail[crypto_pay::ASSET_USDT], crypto_pay::ASSET_USDT, usdt_val);
    draw_me_row(fb, p, ui, y, 0, p.strong, message::tr(zh, "Wallet", "我的钱包"), str(usdt_val[..], " USDT"), mobile_theme::ACT_OPEN_WALLET_PAGE, 0, rtl, false);
    y += 54 + 8;

    // 2b. Band 1: Favorites & Active Sessions (WeChat Hub)
    mobile_kmob::rect(fb, 0, y, ui.w, 162, 0, p.surface);
    var fav_cnt: u8[>..] = [];
    if st.favorites.len > 0 { format(fav_cnt, st.favorites.len); }
    draw_me_row(fb, p, ui, y, 0, p.strong, message::tr(zh, "Favorites", "收藏"), fav_cnt[..], mobile_theme::ACT_OPEN_FAVORITES, 0, rtl, true);
    var ses_cnt: u8[>..] = [];
    if st.sessions.len > 0 { format(ses_cnt, st.sessions.len); }
    draw_me_row(fb, p, ui, y + 54, 1, p.strong, message::tr(zh, "Devices & Sessions", "登录设备管理"), ses_cnt[..], mobile_theme::ACT_OPEN_SESSIONS, 0, rtl, true);
    draw_me_row(fb, p, ui, y + 108, 7, p.strong, message::tr(zh, "Feedback", "意见反馈"), "", mobile_theme::ACT_OPEN_FEEDBACK, 0, rtl, false);
    y += 162 + 8;

    // 3. Band 2: Clean Grouped Preferences (Aligned with Desktop Settings Taxonomy!)
    mobile_kmob::rect(fb, 0, y, ui.w, 216, 0, p.surface);
    draw_me_row(fb, p, ui, y, 2, p.strong, message::tr(zh, "General & Appearance", "通用与外观"), mobile_theme::lang_short_label(st.lang), mobile_theme::ACT_OPEN_SETTINGS_SUB, 0, rtl, true);
    draw_me_row(fb, p, ui, y + 54, 3, p.strong, message::tr(zh, "Translation & Voice", "消息翻译与语音"), if st.zhipu_api_key.len > 0 { "GLM-4" } else { message::tr(zh, "Free", "免费内置") }, mobile_theme::ACT_OPEN_SETTINGS_SUB, 1, rtl, true);
    draw_me_row(fb, p, ui, y + 108, 4, p.strong, message::tr(zh, "Notifications & Privacy", "通知与隐私"), "", mobile_theme::ACT_OPEN_SETTINGS_SUB, 2, rtl, true);
    draw_me_row(fb, p, ui, y + 162, 5, p.strong, message::tr(zh, "Network & Storage", "网络与存储"), "", mobile_theme::ACT_OPEN_SETTINGS_SUB, 3, rtl, false);
    y += 216 + 8;

    // 4. Band 3: Quick Theme & 6 Zeron Accent Strip (instant 1-tap customization right on Me!)
    mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, p.surface);
    mobile_kmob::text(fb, if rtl { ui.w - 108 } else { 16 }, y, 92, 54, message::tr(zh, "Accent", "主题色"), 15, 400, p.strong, al, true, rtl, true);
    let acc_vals: i32[6] = [
        message::ACCENT_NEUTRAL, message::ACCENT_BLUE, message::ACCENT_VIOLET,
        message::ACCENT_TEAL, message::ACCENT_ROSE, message::ACCENT_AMBER
    ];
    let sw_area: i32 = 246;
    let sw_x0 = if rtl { 14 } else { ui.w - sw_area - 14 };
    let sw_sp = sw_area / 6;
    for ai in 6 {
        let ax = sw_x0 + (ai as! i32) * sw_sp + (sw_sp - 26) / 2;
        let col = mobile_kmob::rgba(mobile_theme::accent_hex(acc_vals[ai]));
        let act = st.accent == acc_vals[ai];
        mobile_kmob::rect(fb, ax, y + 14, 26, 26, 13, col, p.divider, 1);
        if act { mobile_theme::draw_check_icon(fb, ax + 13, y + 27, 0xffffffff, false); }
        mobile_kmob::add_hit(fb, mobile_theme::ACT_SET_ACCENT_BASE + (ai as! i32), acc_vals[ai], ax - 5, y + 6, 36, 42, mobile_kmob::ROLE_BUTTON, "set_accent", "Accent");
    }
    y += 54 + 8;

    // 5. Band 4: About & GitHub Releases Auto-Updater + Centered Log Out
    mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, p.surface);
    let has_upd = st.update_state == chat_state::UPD_AVAILABLE || st.update_state == chat_state::UPD_READY_RESTART || st.update_release.has_update;
    if has_upd && st.update_release.latest_version.len > 0 {
        draw_me_row(fb, p, ui, y, 6, p.strong, message::tr(zh, "About KChat", "关于 KChat"), "", mobile_theme::ACT_ABOUT, 0, rtl, false);
        let badge_txt = str(message::tr(zh, "New v", "新版本 v"), st.update_release.latest_version[..]);
        var btw: i32 = 0; var bth: i32 = 0;
        mobile_host::measure_text(badge_txt[..], 11, 600, 140, btw, bth);
        let pw_b: i32 = btw + 16;
        let bx_b: i32 = if rtl { 34 } else { ui.w - 34 - pw_b };
        mobile_kmob::rect(fb, bx_b, y + 16, pw_b, 22, 11, p.danger);
        mobile_kmob::text(fb, bx_b, y + 16, pw_b, 22, badge_txt[..], 11, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
    } else if st.update_state == update_status::PACKAGE_MISSING {
        let pending_lbl = str("v", st.update_release.latest_version[..], message::tr(zh," · No package"," · 暂无安装包"));
        draw_me_row(fb, p, ui, y, 6, p.muted, message::tr(zh, "About KChat", "关于 KChat"), pending_lbl[..], mobile_theme::ACT_ABOUT, 0, rtl, false);
    } else if st.update_state == chat_state::UPD_DOWNLOADING {
        let dl_lbl = str(message::tr(zh, "Updating ", "下载中 "), st.update_progress_pct, "%");
        draw_me_row(fb, p, ui, y, 6, p.strong, message::tr(zh, "About KChat", "关于 KChat"), dl_lbl[..], mobile_theme::ACT_ABOUT, 0, rtl, false);
    } else {
        let ver_lbl = str("v", release_info::APP_VERSION, " Pure-K");
        draw_me_row(fb, p, ui, y, 6, p.muted, message::tr(zh, "About KChat", "关于 KChat"), ver_lbl[..], mobile_theme::ACT_ABOUT, 0, rtl, false);
    }
    y += 54 + 8;

    let lo_lbl = message::tr(zh, "Log Out", "退出登录");
    mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, if mobile_theme::is_pressed(ui, mobile_theme::ACT_LOGOUT) { p.tonal_pressed } else { p.surface });
    mobile_kmob::text(fb, 0, y, ui.w, 54, lo_lbl, 16, 500, p.danger, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_LOGOUT, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "btn_logout", lo_lbl);

    mobile_kmob::clip_pop(fb);
    fb.hit_top = me_saved_top;
    fb.hit_bottom = me_saved_bot;
    mobile_theme::draw_bottom_tabs(fb, p, st, ui);
}

fn format_mb1(bytes: i64, out: u8[>..]&) {
    out.clear();
    if bytes <= 0 { out.append("0.0 MB"); return; }
    let tenths = (bytes * 10) / 1048576;
    let whole = tenths / 10;
    let frac = tenths % 10;
    format(out, whole);
    out.push('.');
    format(out, frac);
    out.append(" MB");
}

// Strip raw Markdown markers (#, *, `) and collapse newlines for clean 2-line mobile release summary
fn clean_notes_preview(src: const u8[:], out: u8[>..]&, max_bytes: i64) {
    out.clear();
    var prev_sp = true;
    var i: i64 = 0;
    while i < src.len && out.len < max_bytes {
        let c = src[i];
        if c == '#' || c == '*' || c == '`' || c == '\r' {
            i += 1;
            continue;
        }
        if c == '\n' {
            if out.len > 0 && !prev_sp {
                out.append(" · ");
                prev_sp = true;
            }
            i += 1;
            continue;
        }
        if c == '-' && prev_sp && i + 1 < src.len && src[i + 1] == ' ' {
            i += 2;
            continue;
        }
        if c == ' ' || c == '\t' {
            if !prev_sp { out.push(' '); prev_sp = true; }
            i += 1;
            continue;
        }
        // Keep full multi-byte UTF-8 sequence atomic so truncation never splits a character
        var seq: i64 = 1;
        if c >= 0xf0 { seq = 4; } else if c >= 0xe0 { seq = 3; } else if c >= 0xc0 { seq = 2; }
        if i + seq > src.len || out.len + seq > max_bytes { break; }
        for k in seq { out.push(src[i + k]); }
        prev_sp = false;
        i += seq;
    }
    if i < src.len && out.len > 4 { out.append("…"); }
}


fn render_update_sheet(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                       st: const chat_state::KChatState&, ui: const mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    let up: i32 = if ui.motion.last_tick_ms == 0 {
        if ui.update_sheet_open { 1000 } else { 0 }
    } else {
        ui.motion.update_sheet_p
    };
    if up <= 0 { return; }
    let e = mobile_motion::ease_ios_decel(up);
    let sh: i32 = 344 + ui.safe_bottom;
    let drag_y = if ui.update_sheet_open && ui.motion.sheet_drag_y > 0 { ui.motion.sheet_drag_y } else { 0 };
    let drag_ratio = mobile_motion::clamp_milli((drag_y * 1000) / (if sh > 0 { sh } else { 344 }));
    let sa_base = mobile_motion::scale_alpha_u8(148, mobile_motion::ease_smooth(up));
    let sa = mobile_motion::scale_alpha_u8(sa_base, 1000 - drag_ratio);
    let dy: i32 = (sh * (1000 - e)) / 1000 + drag_y;
    let saved_hits = fb.accept_hits;
    if !ui.update_sheet_open { fb.accept_hits = false; }

    if sa > 0 {
        mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, sa as! u32));
        mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_SHEET, 0, 0, 0, ui.w, ui.h, mobile_kmob::ROLE_REGION, "upd_scrim", "Close");
    }

    let sy: i32 = ui.h - sh;
    mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
    mobile_kmob::layer_translate(fb, 0, dy);
    mobile_kmob::rect_asym(fb, 0, sy, ui.w, sh, 20, 20, 0, 0, p.surface);
    // Catch taps inside sheet so scrim does not dismiss accidentally
    mobile_kmob::add_hit(fb, mobile_theme::ACT_NONE, 0, 0, sy, ui.w, sh, mobile_kmob::ROLE_REGION, "upd_card", "Update Sheet");

    // Drag handle
    mobile_kmob::rect(fb, (ui.w - 38) / 2, sy + 10, 38, 4, 2, p.divider);

    // Header: Title + current version pill + close button
    let hy = sy + 24;
    let is_ios = mobile_host::is_ios_host();
    mobile_kmob::text(fb, 20, hy, ui.w - 84, 26, message::tr(zh, "KChat Updates", "KChat 版本与更新"), 18, 700, p.strong, al, true, rtl, true);
    let cur_meta = if is_ios {
        str("v", release_info::APP_VERSION, " · iOS iloader · Pure-K")
    } else {
        str("v", release_info::APP_VERSION, " · GitHub Releases · Pure-K")
    };
    mobile_kmob::text(fb, 20, hy + 26, ui.w - 84, 18, cur_meta[..], 12, 400, p.muted, al, true, rtl, true);

    let cx = if rtl { 16 } else { ui.w - 48 };
    mobile_kmob::rect(fb, cx, hy + 2, 32, 32, 16, p.tonal);
    mobile_kmob::text(fb, cx, hy + 2, 32, 32, "×", 18, 500, p.muted, mobile_kmob::ALIGN_CENTER, true, false, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_SHEET, 0, cx - 6, hy - 4, 44, 44, mobile_kmob::ROLE_BUTTON, "upd_close", "Close");

    // Status Card
    let cy = sy + 78;
    let cw = ui.w - 40;
    let ch: i32 = 132;
    mobile_kmob::rect(fb, 20, cy, cw, ch, 14, p.bg, p.divider, 1);

    let ustate = st.update_state;
    if ustate == chat_state::UPD_DOWNLOADING {
        let dl_head = str(message::tr(zh, "Downloading v", "正在下载 v"), st.update_release.latest_version[..], "…");
        mobile_kmob::text(fb, 36, cy + 16, cw - 32, 22, dl_head[..], 15, 600, p.strong, al, true, rtl, true);
        let pct = if st.update_progress_pct < 0 { 0 } else if st.update_progress_pct > 100 { 100 } else { st.update_progress_pct };
        let bar_w = cw - 32;
        mobile_kmob::rect(fb, 36, cy + 50, bar_w, 8, 4, p.divider);
        let fill_w = (bar_w * pct) / 100;
        if fill_w > 0 { mobile_kmob::rect(fb, 36, cy + 50, if fill_w < 8 { 8 } else { fill_w }, 8, 4, p.primary); }
        var dl_mb: u8[>..] = [];
        var tot_mb: u8[>..] = [];
        let eff_tot = if st.update_total_bytes > 0 { st.update_total_bytes } else { st.update_release.asset_size };
        format_mb1(st.update_downloaded_bytes, dl_mb);
        format_mb1(eff_tot, tot_mb);
        let prog_txt = if st.update_downloaded_bytes <= 0 {
            str(message::tr(zh, "Preparing manifest · ", "准备校验清单 · "), tot_mb[..])
        } else {
            str(pct, "%  ·  ", dl_mb[..], " / ", tot_mb[..])
        };
        mobile_kmob::text(fb, 36, cy + 68, cw - 32, 20, prog_txt[..], 13, 500, p.primary_fg, al, true, rtl, true);
        let sub_txt = if st.update_status_msg.len > 0 { st.update_status_msg[..] }
            else if is_ios { message::tr(zh, "Streaming IPA + SHA-256 integrity verification", "流式下载 IPA 并自动校验 SHA-256 完整性") }
            else { message::tr(zh, "Streaming APK + SHA-256 integrity verification", "流式下载 APK 并自动校验 SHA-256 完整性") };
        mobile_kmob::text(fb, 36, cy + 94, cw - 32, 20, sub_txt, 12, 400, p.muted, al, true, rtl, true);
    } else if ustate == chat_state::UPD_READY_RESTART {
        let rd_head = str("✓ ", message::tr(zh, "Verified v", "已校验就绪 v"), st.update_release.latest_version[..]);
        mobile_kmob::text(fb, 36, cy + 16, cw - 32, 24, rd_head[..], 16, 700, p.green, al, true, rtl, true);
        mobile_kmob::text(fb, 36, cy + 46, cw - 32, 20, st.update_release.asset_name[..], 13, 500, p.strong, al, true, false, true);
        let rd_sub = if is_ios {
            message::tr(zh, "SHA-256 verified. Share the IPA to Files, then install with iloader.", "SHA-256 校验通过。请将 IPA 导出到“文件”，再使用 iloader 安装。")
        } else {
            message::tr(zh, "SHA-256 verified. Tap below to launch the Android installer.", "SHA-256 校验通过，点击下方按钮启动系统安装器。")
        };
        mobile_kmob::text(fb, 36, cy + 72, cw - 32, 46, rd_sub, 12, 400, p.muted, al, false, rtl, false);
    } else if ustate == chat_state::UPD_AVAILABLE {
        var sz_mb: u8[>..] = [];
        format_mb1(st.update_release.asset_size, sz_mb);
        let av_head = str(message::tr(zh, "New version v", "发现新版本 v"), st.update_release.latest_version[..]);
        mobile_kmob::text(fb, 36, cy + 14, cw - 110, 24, av_head[..], 16, 700, p.strong, al, true, rtl, true);
        mobile_kmob::rect(fb, if rtl { 36 } else { 20 + cw - 82 }, cy + 14, 68, 22, 11, p.primary_bg);
        mobile_kmob::text(fb, if rtl { 36 } else { 20 + cw - 82 }, cy + 14, 68, 22, sz_mb[..], 11, 600, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, false, true);
        mobile_kmob::text(fb, 36, cy + 42, cw - 32, 18, st.update_release.asset_name[..], 12, 500, p.muted, al, true, false, true);
        var clean_notes: u8[>..] = [];
        if st.update_release.notes.len > 0 {
            clean_notes_preview(st.update_release.notes[..], clean_notes, 108);
        } else if is_ios {
            clean_notes.append(message::tr(zh, "iloader / SideStore compatible iOS IPA from GitHub Releases with SHA-256 verification.", "来自 GitHub Releases 的 iloader / SideStore 兼容 iOS IPA，支持 SHA-256 完整性校验。"));
        } else {
            clean_notes.append(message::tr(zh, "Signed Android APK from GitHub Releases with SHA-256 verification.", "来自 GitHub Releases 的官方签名 Android 安装包，支持 SHA-256 完整性校验。"));
        }
        mobile_kmob::text(fb, 36, cy + 66, cw - 32, 56, clean_notes[..], 12, 400, p.ink, al, false, rtl, false);
    } else if ustate == chat_state::UPD_CHECKING {
        mobile_kmob::text(fb, 36, cy + 34, cw - 32, 24, message::tr(zh, "Checking GitHub Releases…", "正在连接 GitHub Releases 检查更新…"), 15, 600, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::text(fb, 36, cy + 66, cw - 32, 20, "api.github.com/repos/kense-labs/kchat", 12, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, false, true);
    } else if ustate == update_status::PACKAGE_MISSING {
        let unavailable_head = str(message::tr(zh, "New version v", "发现新版本 v"), st.update_release.latest_version[..]);
        mobile_kmob::text(fb, 36, cy + 18, cw - 32, 24, unavailable_head[..], 15, 600, p.strong, al, true, rtl, true);
        mobile_kmob::text(fb, 36, cy + 48, cw - 32, 68, st.update_status_msg[..], 12, 400, p.muted, al, false, rtl, false);
    } else if ustate == chat_state::UPD_ERROR {
        mobile_kmob::text(fb, 36, cy + 18, cw - 32, 24, message::tr(zh, "Update failed", "更新失败"), 15, 600, p.danger, al, true, rtl, true);
        let emsg = if st.update_status_msg.len > 0 { st.update_status_msg[..] } else { message::tr(zh, "Please check network connection and retry.", "请检查网络连接后重试。") };
        mobile_kmob::text(fb, 36, cy + 48, cw - 32, 68, emsg, 12, 400, p.muted, al, false, rtl, false);
    } else {
        let ok_head = str("✓ ", message::tr(zh, "You're up to date (v", "已是最新版本 (v"), release_info::APP_VERSION, ")");
        mobile_kmob::text(fb, 36, cy + 38, cw - 32, 24, ok_head[..], 15, 600, p.green, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        let ok_sub = message::tr(zh, "Automatic background updates via GitHub Releases are active.", "已开启基于 GitHub Releases 的安全自动检测与校验更新。");
        mobile_kmob::text(fb, 36, cy + 70, cw - 32, 40, ok_sub, 12, 400, p.muted, mobile_kmob::ALIGN_CENTER, false, rtl, false);
    }

    // Primary CTA Button (check UPD_DOWNLOADING before UPD_AVAILABLE / has_update!)
    let by1 = cy + ch + 16;
    let show_recheck = (ustate == chat_state::UPD_READY_RESTART || ustate == chat_state::UPD_AVAILABLE);
    if ustate == chat_state::UPD_READY_RESTART {
        let lbl = if is_ios {
            str(message::tr(zh, "Share IPA v", "导出 IPA v"), st.update_release.latest_version[..])
        } else {
            str(message::tr(zh, "Install v", "立即安装 v"), st.update_release.latest_version[..])
        };
        mobile_kmob::rect(fb, 20, by1, cw, 46, 12, p.green);
        mobile_kmob::text(fb, 20, by1, cw, 46, lbl[..], 16, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_UPDATE_INSTALL, 0, 20, by1, cw, 46, mobile_kmob::ROLE_BUTTON, "upd_install", lbl[..]);
    } else if ustate == chat_state::UPD_DOWNLOADING {
        let lbl = str(message::tr(zh, "Downloading ", "下载校验中 "), st.update_progress_pct, "%…");
        mobile_kmob::rect(fb, 20, by1, cw, 46, 12, p.tonal);
        mobile_kmob::text(fb, 20, by1, cw, 46, lbl[..], 15, 600, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    } else if ustate == chat_state::UPD_AVAILABLE {
        let lbl = if is_ios {
            str(message::tr(zh, "Download IPA v", "下载校验 IPA v"), st.update_release.latest_version[..])
        } else {
            str(message::tr(zh, "Download & Install v", "立即下载更新 v"), st.update_release.latest_version[..])
        };
        let bg = if mobile_theme::is_pressed(ui, mobile_theme::ACT_UPDATE_DOWNLOAD) { p.primary_deep } else { p.primary };
        mobile_kmob::rect(fb, 20, by1, cw, 46, 12, bg);
        mobile_kmob::text(fb, 20, by1, cw, 46, lbl[..], 16, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_UPDATE_DOWNLOAD, 0, 20, by1, cw, 46, mobile_kmob::ROLE_BUTTON, "upd_download", lbl[..]);
    } else {
        let lbl = message::tr(zh, "Check for Updates", "检查新版本");
        let bg = if mobile_theme::is_pressed(ui, mobile_theme::ACT_UPDATE_CHECK) { p.primary_deep } else { p.primary };
        mobile_kmob::rect(fb, 20, by1, cw, 46, 12, bg);
        mobile_kmob::text(fb, 20, by1, cw, 46, lbl, 16, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_UPDATE_CHECK, 0, 20, by1, cw, 46, mobile_kmob::ROLE_BUTTON, "upd_check", lbl);
    }

    // Secondary row: Re-check + Open GitHub Releases (or single full-width Releases button when primary is Check)
    let by2 = by1 + 56;
    if show_recheck {
        let hw = (cw - 12) / 2;
        let r_lbl = message::tr(zh, "Recheck", "重新检查");
        mobile_kmob::rect(fb, 20, by2, hw, 40, 10, p.tonal);
        mobile_kmob::text(fb, 20, by2, hw, 40, r_lbl, 14, 500, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_UPDATE_CHECK, 0, 20, by2, hw, 40, mobile_kmob::ROLE_BUTTON, "upd_recheck", r_lbl);

        let w_lbl = message::tr(zh, "GitHub Releases", "打开 Releases");
        mobile_kmob::rect(fb, 20 + hw + 12, by2, hw, 40, 10, p.tonal);
        mobile_kmob::text(fb, 20 + hw + 12, by2, hw, 40, w_lbl, 14, 500, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_UPDATE_OPEN_WEB, 0, 20 + hw + 12, by2, hw, 40, mobile_kmob::ROLE_BUTTON, "upd_open_web", w_lbl);
    } else {
        let w_lbl = message::tr(zh, "Open GitHub Releases", "浏览器打开 GitHub Releases");
        mobile_kmob::rect(fb, 20, by2, cw, 40, 10, p.tonal);
        mobile_kmob::text(fb, 20, by2, cw, 40, w_lbl, 14, 500, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_UPDATE_OPEN_WEB, 0, 20, by2, cw, 40, mobile_kmob::ROLE_BUTTON, "upd_open_web", w_lbl);
    }
    mobile_kmob::layer_end(fb);
    fb.accept_hits = saved_hits;
}
