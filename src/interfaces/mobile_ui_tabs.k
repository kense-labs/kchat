// KChat Mobile Interface Layer: Primary 3-Tab Views (Chats, Contacts, Me).
// WeChat Mobile spatial rhythm (centered header, swipe-left actions, colored Contacts tiles,
// edge-to-edge Me sections) rendered in KChat Desktop's Kense OS Zeron palette.

namespace mobile_ui_tabs;

import std;
import src.domain.message;
import src.domain.mobile_nav;
import src.domain.mobile_motion;
import src.domain.release_info;
import src.domain.activity;
import src.domain.translator;
import src.application.chat_state;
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
        let banner_txt = if st.demo {
            message::tr(zh, "Offline Preview · Tap to configure gateway", "离线预览模式 · 点击配置服务网关")
        } else if ui.redial_busy {
            message::tr(zh, "Reconnecting…", "正在重连…")
        } else {
            message::tr(zh, "Offline · Tap to reconnect", "网络已断开 · 点击立即重连")
        };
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
                        let bx = if rtl { av_x - 6 } else { av_x + av_sz - bw / 2 - 2 };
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
                if tbuf.len > 0 {
                    mobile_kmob::text(fb, tm_x, av_y + 3, 56, 18, tbuf[..], 12, 400, p.faint, if rtl { mobile_kmob::ALIGN_LEFT } else { mobile_kmob::ALIGN_RIGHT }, true, false, true);
                }

                let title_pt = mobile_theme::scaled_pt(16, st.font_size_level);
                mobile_kmob::text(fb, if rtl { tx + 58 } else { tx }, av_y + 2, tw - 60, 22, tname, title_pt, 500, p.strong, al, true, rtl, true);

                // Preview line with red [草稿] / amber [有人@我] prefix + right mute bell
                let dr_i = find_draft_for(st, c.target_id[..], c.channel_type);
                let prev_w = if c.undisturb { tw - 26 } else { tw - 8 };
                let current_draft = st.has_active_conv && c.channel_type == st.active_ch_type &&
                    c.target_id[..] == st.active_target[..] && st.in_composer.len > 0;
                if current_draft || dr_i >= 0 {
                    let dr_tag = message::tr(zh, "[Draft] ", "[草稿] ");
                    var dw: i32 = 0; var dh: i32 = 0;
                    mobile_host::measure_text(dr_tag, 13, 500, 80, dw, dh);
                    mobile_kmob::text(fb, tx, av_y + 29, dw + 4, 19, dr_tag, 13, 500, p.danger, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                    mobile_kmob::text(fb, tx + dw + 2, av_y + 29, prev_w - dw - 2, 19, if current_draft { st.in_composer[..] } else { st.drafts[dr_i].text[..] }, 13, 400, p.muted, al, true, rtl, true);
                } else if c.mentioned {
                    let mt_tag = message::tr(zh, "[@You] ", "[有人@我] ");
                    var mw: i32 = 0; var mh: i32 = 0;
                    mobile_host::measure_text(mt_tag, 13, 500, 90, mw, mh);
                    mobile_kmob::text(fb, tx, av_y + 29, mw + 4, 19, mt_tag, 13, 500, p.amber, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                    let pv = if c.preview.len > 0 { c.preview[..] } else { "" };
                    mobile_kmob::text(fb, tx + mw + 2, av_y + 29, prev_w - mw - 2, 19, pv, 13, 400, p.muted, al, true, rtl, true);
                } else {
                    let prev = if c.preview.len > 0 { c.preview[..] } else { message::tr(zh, "Start chatting", "开始聊天") };
                    let prev_rtl = rtl || message::has_rtl_script(prev);
                    mobile_kmob::text(fb, tx, av_y + 29, prev_w, 19, prev, 13, 400, p.muted, if prev_rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, prev_rtl, true);
                }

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
        let ph: i32 = 200;
        if a_u8 > 0 {
            mobile_kmob::layer_begin(fb, px - 24, py - 24, pw + 48, ph + 48, a_u8);
            mobile_kmob::layer_scale_pivot(fb, plus_cx, py - 4, sc);
            mobile_kmob::shadow(fb, px + 2, py + 4, pw - 4, ph - 4, 8, 16, mobile_kmob::rgba(0x000000, 68));
            mobile_kmob::triangle(fb, plus_cx - 6, py - 6, 12, 7, 5, p.popover);
            mobile_kmob::rect(fb, px, py, pw, ph, 8, p.popover, p.divider, 1);
            let qlabels: const u8[:][4] = [
                message::tr(zh, "New Group", "发起群聊"),
                message::tr(zh, "Add Friend", "添加朋友"),
                message::tr(zh, "My QR Code", "我的二维码"),
                message::tr(zh, "Sync Messages", "刷新同步")
            ];
            let qacts: i32[4] = [
                mobile_theme::ACT_OPEN_CREATE_GRP,
                mobile_theme::ACT_OPEN_ADD_FRIEND,
                mobile_theme::ACT_OPEN_QR_CARD,
                mobile_theme::ACT_REFRESH
            ];
            for qi in 4 {
                let ry = py + (qi as! i32) * 50;
                let qic_x = if rtl { px + pw - 26 } else { px + 24 };
                if qi == 0 { mobile_theme::draw_tab_icon(fb, 0, qic_x, ry + 25, 0xffffffff, false); }
                else if qi == 1 { mobile_theme::draw_add_friend_icon(fb, qic_x, ry + 25, 0xffffffff); }
                else if qi == 2 { mobile_theme::draw_qr_icon(fb, qic_x, ry + 25, 0xffffffff); }
                else { mobile_theme::draw_sync_icon(fb, qic_x, ry + 25, 0xffffffff); }
                mobile_kmob::text(fb, if rtl { px + 14 } else { px + 48 }, ry, pw - 62, 50, qlabels[qi], 15, 400, 0xffffffff, if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, rtl, true);
                if qi < 3 { mobile_kmob::line(fb, if rtl { px + 14 } else { px + 48 }, ry + 49, if rtl { px + pw - 48 } else { px + pw - 12 }, ry + 49, 6, mobile_kmob::rgba(0xffffff, 24)); }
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

    // 2. Band 1: Favorites & Active Sessions (WeChat Hub)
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

// =========================================================================
// Tab 3: Activity / Subscriptions (WeChat Official Account Feed × GitHub Trending × HN)
// =========================================================================

fn brand_image_id_for_source(src_k: i32) -> i32 {
    if src_k == activity::SRC_GITHUB { return mobile_kmob::BRAND_GH_IMAGE_ID; }
    if src_k == activity::SRC_HN { return mobile_kmob::BRAND_HN_IMAGE_ID; }
    if src_k == activity::SRC_X { return mobile_kmob::BRAND_X_IMAGE_ID; }
    return mobile_kmob::BRAND_ALL_IMAGE_ID;
}

fn draw_feed_brand_logo(fb: mobile_kmob::FrameBuilder&, x: i32, y: i32, sz: i32, src_k: i32) {
    mobile_kmob::image(fb, x, y, sz, sz, sz / 2, brand_image_id_for_source(src_k), mobile_kmob::FIT_CONTAIN);
}

fn render_activity_tab(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                       st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let dark = mobile_theme::effective_dark(st, ui);
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    let hh: i32 = 48;
    let hy = ui.safe_top;
    let tab_y = ui.h - 56 - ui.safe_bottom;
    let page_bg = p.bg;
    let card_bg = p.surface;
    let card_rim = p.divider;

    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, page_bg);

    // 1. Clean Centered WeChat-style Navigation Header
    mobile_kmob::rect(fb, 0, 0, ui.w, hy + hh, 0, p.bar);
    mobile_kmob::line(fb, 0, hy + hh - 1, ui.w, hy + hh - 1, 6, p.divider);
    mobile_kmob::text(fb, 68, hy, ui.w - 136, hh, message::tr(zh, "Subscriptions", "订阅动态"), 17, 600, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    let prefs_x = if rtl { ui.w - 28 } else { 28 };
    mobile_theme::draw_gear_icon(fb,prefs_x,hy+hh/2,p.strong);
    mobile_kmob::add_hit(fb,mobile_theme::ACT_OPEN_SETTINGS_SUB,4,prefs_x-22,hy,44,hh,mobile_kmob::ROLE_BUTTON,"feed_settings",message::tr(zh,"Feed settings","订阅设置"));
    let ref_cx = if rtl { 28 } else { ui.w - 28 };
    mobile_theme::draw_refresh_icon(fb, ref_cx, hy + hh / 2, if st.activity_loading { p.primary_fg } else { p.strong });
    mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_REFRESH, 0, ref_cx - 22, hy, 44, hh, mobile_kmob::ROLE_BUTTON, "act_refresh", message::tr(zh, "Refresh", "刷新"));

    var gh_cnt: i64 = 0;
    var hn_cnt: i64 = 0;
    var rss_cnt: i64 = 0;
    var x_cnt: i64 = 0;
    var bmk_cnt: i64 = 0;
    var unread_cnt: i64 = 0;
    var vis_cnt: i64 = 0;
    for it in st.activity_items {
        let sk = activity::source_kind(it.source[..]);
        if sk == activity::SRC_GITHUB { gh_cnt += 1; }
        else if sk == activity::SRC_HN { hn_cnt += 1; }
        else if sk == activity::SRC_X { x_cnt += 1; }
        else { rss_cnt += 1; }
        if it.is_bookmarked { bmk_cnt += 1; }
        if !it.is_read { unread_cnt += 1; }
        if activity::item_matches_view(st.activity_filter, st.activity_unread_only, it) { vis_cnt += 1; }
    }

    // 2. Horizontal Official Subscribed Platforms Strip (常看订阅号 — 5 WeChat-style tiles!)
    let strip_y = hy + hh;
    let strip_h: i32 = 84;
    mobile_kmob::rect(fb, 0, strip_y, ui.w, strip_h, 0, card_bg);
    mobile_kmob::line(fb, 0, strip_y + strip_h - 1, ui.w, strip_y + strip_h - 1, 6, p.divider);

    let slot_w: i32 = (ui.w - 10) / 5;
    let s_labels: const u8[:][5] = [
        message::tr(zh, "All", "全部"),
        "GitHub",
        "HN",
        message::tr(zh, "AI/RSS", "资讯"),
        message::tr(zh, "Saved", "收藏")
    ];
    let s_counts: i64[5] = [st.activity_items.len, gh_cnt, hn_cnt, rss_cnt, bmk_cnt];
    let s_filters: i32[5] = [activity::FILTER_ALL, activity::FILTER_GITHUB, activity::FILTER_HN, activity::FILTER_RSS, activity::FILTER_BOOKMARKED];
    let s_kinds: i32[5] = [activity::SRC_UNKNOWN, activity::SRC_GITHUB, activity::SRC_HN, activity::SRC_RSS, activity::SRC_UNKNOWN];
    let s_ids: const u8[:][5] = ["act_flt_all", "act_flt_gh", "act_flt_hn", "act_flt_rss", "act_flt_bmk"];

    for si in 5 {
        let s_pos: i32 = if rtl { 4 - (si as! i32) } else { si as! i32 };
        let sx = 5 + s_pos * slot_w;
        let active = st.activity_filter == s_filters[si];
        let acx = sx + slot_w / 2;
        let ring_col = if si == 2 { mobile_kmob::rgba(0xff6600) }
            else if si == 4 { mobile_kmob::rgba(0xd97706) }
            else { p.primary_fg };
        if active {
            mobile_kmob::rect(fb, acx - 21, strip_y + 8, 42, 42, 21, 0, ring_col, 2);
        }
        if si == 3 {
            mobile_kmob::rect(fb, acx - 18, strip_y + 11, 36, 36, 18, mobile_kmob::rgba(if dark { 0x3a3b42 } else { 0x27272a }));
            mobile_kmob::text(fb, acx - 18, strip_y + 11, 36, 36, "AI", 13, 700, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
        } else if si == 4 {
            mobile_kmob::rect(fb, acx - 18, strip_y + 11, 36, 36, 18, mobile_kmob::rgba(0xd97706, if dark { 56 } else { 32 }));
            mobile_kmob::text(fb, acx - 18, strip_y + 11, 36, 36, "★", 16, 700, mobile_kmob::rgba(0xd97706), mobile_kmob::ALIGN_CENTER, true, false, true);
        } else {
            draw_feed_brand_logo(fb, acx - 18, strip_y + 11, 36, s_kinds[si]);
        }
        let slbl = str(s_labels[si], " ", s_counts[si]);
        mobile_kmob::text(fb, sx, strip_y + 55, slot_w, 18, slbl[..], 10, if active { 600 } else { 400 }, if active { p.strong } else { p.muted }, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_FILTER, s_filters[si], sx, strip_y + 4, slot_w, strip_h - 8, mobile_kmob::ROLE_BUTTON, s_ids[si], slbl[..]);
    }

    // 2b. Compact Subscriptions Briefing Bar (unread count + average signal score + Unread toggle)
    let brief_y = strip_y + strip_h;
    let brief_h: i32 = 34;
    mobile_kmob::rect(fb, 0, brief_y, ui.w, brief_h, 0, page_bg);
    mobile_kmob::line(fb, 0, brief_y + brief_h - 1, ui.w, brief_y + brief_h - 1, 6, p.divider);
    let avg_sc = chat_state::activity_avg_score(st);
    var avg_buf: u8[>..] = [];
    if avg_sc > 0 { activity::format_horizon_score(avg_sc, avg_buf); }
    var brief_txt: u8[>..] = [];
    brief_txt.append(str(message::tr(zh, "Live · ", "订阅精选 · "), unread_cnt, message::tr(zh, " unread", " 未读")));
    if avg_buf.len > 0 { brief_txt.append(str(message::tr(zh, " · Avg ", " · 均分 "), avg_buf[..])); }
    let unr_w: i32 = if zh { 66 } else { 70 };
    let mrk_w: i32 = if unread_cnt > 0 { if zh { 60 } else { 66 } } else { 0 };
    let unr_x = if rtl { 12 } else { ui.w - 12 - unr_w };
    let mrk_x = if rtl { unr_x + unr_w + 6 } else { unr_x - mrk_w - 6 };
    let ctrl_tot = unr_w + (if mrk_w > 0 { mrk_w + 6 } else { 0 });
    let btxt_x = if rtl { 12 + ctrl_tot + 8 } else { 14 };
    mobile_kmob::text(fb, btxt_x, brief_y, ui.w - ctrl_tot - 32, brief_h, brief_txt[..], 11, 500, p.muted, al, true, rtl, true);
    if mrk_w > 0 {
        let mrk_lbl = message::tr(zh, "Read all", "全部已读");
        mobile_kmob::rect(fb, mrk_x, brief_y + 5, mrk_w, 24, 12, p.tonal);
        mobile_kmob::text(fb, mrk_x, brief_y + 5, mrk_w, 24, mrk_lbl, 10, 500, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_MARK_ALL_READ, 0, mrk_x - 2, brief_y, mrk_w + 4, brief_h, mobile_kmob::ROLE_BUTTON, "act_mark_all_read", mrk_lbl);
    }
    let unr_bg = if st.activity_unread_only { p.primary } else { p.tonal };
    let unr_fg = if st.activity_unread_only { p.primary_on } else { p.muted };
    let unr_lbl = message::tr(zh, "Unread", "仅看未读");
    mobile_kmob::rect(fb, unr_x, brief_y + 5, unr_w, 24, 12, unr_bg);
    mobile_kmob::text(fb, unr_x, brief_y + 5, unr_w, 24, unr_lbl, 10, 600, unr_fg, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_UNREAD_TOGGLE, 0, unr_x - 4, brief_y, unr_w + 8, brief_h, mobile_kmob::ROLE_BUTTON, "act_unread_toggle", unr_lbl);

    // 3. Scrollable Editorial Subscription Stream
    let list_y = brief_y + brief_h;
    let list_h = if tab_y > list_y { tab_y - list_y } else { 0 };
    let mgn: i32 = 12;
    let card_w = ui.w - mgn * 2;

    let act_saved_top = fb.hit_top;
    let act_saved_bot = fb.hit_bottom;
    fb.hit_top = list_y;
    fb.hit_bottom = tab_y;
    mobile_kmob::clip_push(fb, 0, list_y, ui.w, list_h, 0);
    if st.activity_loading && st.activity_items.len == 0 {
        ui.list_scroll_max = 0;
        let base_c = p.tonal;
        let hi_c = p.tonal_pressed;
        var cy = list_y + 12;
        for sk in 3 {
            let ph = mobile_motion::skeleton_clock_phase(ui.now_ms, sk as! i32, 130);
            let pm = mobile_motion::skeleton_shimmer_milli(ph, st.reduced_motion);
            let tone = mobile_motion::lerp_rgba(base_c, hi_c, mobile_motion::ease_smooth(pm));
            mobile_kmob::rect(fb, mgn, cy, card_w, 134, 14, card_bg, card_rim, 1);
            mobile_kmob::rect(fb, mgn + 14, cy + 14, 24, 24, 12, tone);
            mobile_kmob::rect(fb, mgn + 46, cy + 20, 108, 12, 6, tone);
            mobile_kmob::rect(fb, mgn + 14, cy + 52, card_w - 28, 16, 6, tone);
            mobile_kmob::rect(fb, mgn + 14, cy + 78, (card_w * 65) / 100, 12, 6, tone);
            mobile_kmob::rect(fb, mgn + 14, cy + 104, 96, 12, 6, tone);
            cy += 146;
        }
    } else if st.activity_items.len == 0 {
        ui.list_scroll_max = 0;
        let ey = list_y + 48;
        mobile_kmob::rect(fb, mgn, ey, card_w, 196, 14, card_bg, card_rim, 1);
        draw_feed_brand_logo(fb, (ui.w - 40) / 2, ey + 18, 40, activity::SRC_UNKNOWN);
        let etitle = if st.activity_error.len > 0 { message::tr(zh, "Could not load feed", "订阅动态加载失败") }
            else { message::tr(zh, "No activity yet", "暂时没有推送") };
        let esub = if st.activity_error.len > 0 { st.activity_error[..] }
            else { message::tr(zh, "Tap Refresh to fetch latest updates", "点击刷新获取最新推送") };
        mobile_kmob::text(fb, mgn + 20, ey + 66, card_w - 40, 24, etitle, 15, 600, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::text(fb, mgn + 20, ey + 94, card_w - 40, 34, esub, 12, 400, p.muted, mobile_kmob::ALIGN_CENTER, false, rtl, false);
        let bx = (ui.w - 132) / 2;
        mobile_kmob::rect(fb, bx, ey + 138, 132, 38, 10, p.primary);
        mobile_kmob::text(fb, bx, ey + 138, 132, 38, message::tr(zh, "Try again", "重试"), 14, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_REFRESH, 0, bx, ey + 138, 132, 38, mobile_kmob::ROLE_BUTTON, "act_retry", "Retry");
    } else if vis_cnt == 0 {
        ui.list_scroll_max = 0;
        let ey = list_y + 48;
        let empty_src = if st.activity_filter == activity::FILTER_GITHUB { activity::SRC_GITHUB }
            else if st.activity_filter == activity::FILTER_HN { activity::SRC_HN }
            else if st.activity_filter == activity::FILTER_X { activity::SRC_X }
            else { activity::SRC_UNKNOWN };
        mobile_kmob::rect(fb, mgn, ey, card_w, 192, 14, card_bg, card_rim, 1);
        draw_feed_brand_logo(fb, (ui.w - 40) / 2, ey + 18, 40, empty_src);
        mobile_kmob::text(fb, mgn + 20, ey + 66, card_w - 40, 24, message::tr(zh, "No matching articles", "该订阅号暂无推送"), 15, 600, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        let fsub = if st.activity_filter == activity::FILTER_X && st.activity_x_feed_url.len == 0 {
            message::tr(zh, "Connect an X feed URL in Sources to see X updates.", "配置 X 订阅源后即可查看动态。")
        } else {
            message::tr(zh, "Try selecting another subscribed source.", "请切换其他订阅号查看。")
        };
        mobile_kmob::text(fb, mgn + 20, ey + 94, card_w - 40, 32, fsub, 12, 400, p.muted, mobile_kmob::ALIGN_CENTER, false, rtl, false);
        let bx = (ui.w - 132) / 2;
        mobile_kmob::rect(fb, bx, ey + 136, 132, 36, 10, p.tonal);
        mobile_kmob::text(fb, bx, ey + 136, 132, 36, message::tr(zh, "Show all", "查看全部"), 14, 600, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_FILTER, 0, bx, ey + 136, 132, 36, mobile_kmob::ROLE_BUTTON, "act_show_all", "Show all");
    } else {
        var shown: i32 = 0;
        var cur_y: i32 = list_y + 12 - ui.list_scroll_y;
        var total_h: i32 = 24;
        var time_buf: u8[>..] = [];
        var extra_sum: u8[>..] = [];
        var repo_lbl: u8[>..] = [];
        var tr_key: u8[>..] = [];
        var delta_buf: u8[>..] = [];
        var hero_rk: u8[>..] = [];
        var score_buf: u8[>..] = [];

        for i in st.activity_items.len {
            let item = st.activity_items[i];
            if !activity::item_matches_view(st.activity_filter, st.activity_unread_only, item) { continue; }
            let src_k = activity::source_kind(item.source[..]);
            let acc_name = if item.source_name.len > 0 { item.source_name[..] } else { activity::source_account_name(src_k, zh, st.lang) };
            let prof_lbl = activity::profile_label(item.profile[..], zh, st.lang);
            if item.score > 0 { activity::format_horizon_score(item.score, score_buf); } else { score_buf.clear(); }
            activity::format_published(item.published[..], ui.now_ms, zh, st.lang, time_buf);
            let has_extra = activity::distinct_summary(item.title[..], item.summary[..], extra_sum);
            activity::extract_source_label(item.url[..], src_k, repo_lbl);
            let has_delta = activity::format_delta_badge(item, zh, st.lang, delta_buf);
            activity::item_translate_key(item, i, tr_key);
            let tr_idx = chat_state::find_translation(st, tr_key[..]);
            let tr_shown = tr_idx >= 0 && !st.translations[tr_idx].hidden &&
                (st.translations[tr_idx].status == translator::STATUS_LOADING ||
                 st.translations[tr_idx].status == translator::STATUS_READY ||
                 st.translations[tr_idx].status == translator::STATUS_FAILED);

            let is_hero = shown == 0;
            let title_avail_w = if is_hero { card_w - 56 } else { card_w - 28 };
            let title_fpt: i32 = if is_hero { 16 } else { 15 };
            var title_est_w: i32 = 0; var title_est_h: i32 = 0;
            mobile_nav::estimate_text_size_pt(item.title[..], title_fpt, title_avail_w, title_est_w, title_est_h);
            let title_h: i32 = if title_est_h > 28 { if is_hero { 44 } else { 42 } } else { 24 };
            var clipped_sum: u8[>..] = [];
            if has_extra { clean_notes_preview(extra_sum[..], clipped_sum, if is_hero { 92 } else { 104 }); }
            let desc_h: i32 = if has_extra { 38 } else { 0 };
            let body_h: i32 = if is_hero { 44 + title_h + (if has_extra { 6 + desc_h } else { 4 }) + 12 }
                else { 4 + title_h + (if has_extra { 5 + desc_h } else { 2 }) + 8 };
            let tr_h: i32 = if tr_shown { 66 } else { 0 };
            let card_h: i32 = 46 + body_h + tr_h + 42;
            let lang_col = mobile_kmob::rgba(activity::language_color_hex(item.lang[..]));
            let delta_col = if src_k == activity::SRC_HN { mobile_kmob::rgba(0xea580c) } else { p.green };
            let delta_bg = if src_k == activity::SRC_HN { mobile_kmob::rgba(0xff6600, if dark { 42 } else { 24 }) }
                else { mobile_kmob::rgba(0x16a34a, if dark { 42 } else { 24 }) };

            if cur_y + card_h >= list_y && cur_y <= tab_y {
                mobile_kmob::rect(fb, mgn, cur_y, card_w, card_h, 14, card_bg, card_rim, 1);

                // Publisher Header Row: Real Official Brand Logo + Unread Dot + Platform/Profile + Horizon Score
                let av_x = if rtl { mgn + card_w - 14 - 24 } else { mgn + 14 };
                draw_feed_brand_logo(fb, av_x, cur_y + 11, 24, src_k);
                if !item.is_read {
                    let dot_x = if rtl { av_x - 2 } else { av_x + 20 };
                    mobile_kmob::rect(fb, dot_x, cur_y + 9, 7, 7, 4, p.primary_fg);
                }
                let score_w: i32 = if score_buf.len > 0 { 36 } else { 0 };
                let badge_w: i32 = if is_hero { 92 } else if has_delta { 88 } else { if rtl { 74 } else { 58 } };
                let badge_x = if rtl { mgn + 14 } else { mgn + card_w - 14 - badge_w };
                let score_x = if rtl { badge_x + badge_w + 5 } else { badge_x - score_w - 5 };
                let name_x = if rtl { (if score_w > 0 { score_x + score_w + 6 } else { badge_x + badge_w + 6 }) } else { mgn + 46 };
                let name_end = if rtl { av_x - 8 } else if score_w > 0 { score_x - 6 } else { badge_x - 6 };
                let name_w = name_end - name_x;
                var pub_line: u8[>..] = [];
                pub_line.append(acc_name);
                if prof_lbl.len > 0 { pub_line.append(" · "); pub_line.append(prof_lbl); }
                else if item.rank > 0 && !is_hero { format(pub_line, "  #", item.rank); }
                if name_w > 36 {
                    mobile_kmob::text(fb, name_x, cur_y + 11, name_w, 24, pub_line[..], 13, 600, if item.is_read { p.muted } else { p.strong }, al, true, rtl, true);
                }
                if score_w > 0 {
                    let sc_col = if item.score >= 85 { p.green } else if item.score >= 70 { mobile_kmob::rgba(0xd97706) } else { p.muted };
                    let sc_bg = if item.score >= 85 { mobile_kmob::rgba(0x16a34a, if dark { 42 } else { 24 }) }
                        else if item.score >= 70 { mobile_kmob::rgba(0xd97706, if dark { 42 } else { 24 }) }
                        else { p.tonal };
                    mobile_kmob::rect(fb, score_x, cur_y + 13, score_w, 20, 10, sc_bg);
                    mobile_kmob::text(fb, score_x, cur_y + 13, score_w, 20, score_buf[..], 10, 700, sc_col, mobile_kmob::ALIGN_CENTER, true, false, true);
                }
                if is_hero {
                    activity::format_hero_rank(item, zh, st.lang, hero_rk);
                    let hk_col = if src_k == activity::SRC_HN { mobile_kmob::rgba(0xea580c) } else { p.primary_fg };
                    mobile_kmob::rect(fb, badge_x, cur_y + 13, badge_w, 20, 10, p.tonal);
                    mobile_kmob::text(fb, badge_x, cur_y + 13, badge_w, 20, hero_rk[..], 10, 600, hk_col, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                } else if has_delta {
                    mobile_kmob::rect(fb, badge_x, cur_y + 13, badge_w, 20, 10, delta_bg);
                    mobile_kmob::text(fb, badge_x, cur_y + 13, badge_w, 20, delta_buf[..], 10, 600, delta_col, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                } else if time_buf.len > 0 {
                    mobile_kmob::text(fb, badge_x, cur_y + 13, badge_w, 20, time_buf[..], 11, 400, p.faint, if rtl { mobile_kmob::ALIGN_LEFT } else { mobile_kmob::ALIGN_RIGHT }, true, rtl, true);
                }

                // Body: Featured Dark Showcase Card (#1) vs Clean Typography-First Card (#2..#N)
                let by = cur_y + 44;
                if is_hero {
                    let hx = mgn + 14;
                    let hw = card_w - 28;
                    let hh_c = body_h - 6;
                    let hero_bg = if dark { mobile_kmob::rgba(0x16171b) } else { mobile_kmob::rgba(0x121316) };
                    let hero_rim = mobile_kmob::rgba(0xffffff, 28);
                    mobile_kmob::rect(fb, hx, by, hw, hh_c, 12, hero_bg, hero_rim, 1);

                    // Top metadata row inside Hero cover (Language dot + Stars OR HN domain + Delta pill)
                    var mx = if rtl { hx + hw - 14 } else { hx + 14 };
                    if item.lang.len > 0 {
                        let dot_x = if rtl { mx - 8 } else { mx };
                        mobile_kmob::rect(fb, dot_x, by + 18, 8, 8, 4, lang_col);
                        let lw: i32 = 76;
                        let lx = if rtl { dot_x - 6 - lw } else { dot_x + 14 };
                        mobile_kmob::text(fb, lx, by + 12, lw, 20, item.lang[..], 11, 500, mobile_kmob::rgba(0xc9d1d9), al, true, false, true);
                        mx = if rtl { lx - 8 } else { lx + lw + 4 };
                    } else if src_k == activity::SRC_HN && repo_lbl.len > 0 {
                        let dw_dom: i32 = hw - 124;
                        let dx_dom = if rtl { hx + 110 } else { hx + 14 };
                        mobile_kmob::text(fb, dx_dom, by + 12, dw_dom, 20, repo_lbl[..], 11, 500, mobile_kmob::rgba(0xfdba74), al, true, false, true);
                    }
                    if item.metric_primary.len > 0 && src_k == activity::SRC_GITHUB {
                        let st_s = str("★ ", item.metric_primary[..]);
                        let sw: i32 = 76;
                        let sx = if rtl { mx - sw } else { mx };
                        mobile_kmob::text(fb, sx, by + 12, sw, 20, st_s[..], 11, 600, mobile_kmob::rgba(0xe3b341), al, true, false, true);
                    }
                    if has_delta {
                        let dw: i32 = 88;
                        let dx = if rtl { hx + 12 } else { hx + hw - 12 - dw };
                        let hdc = if src_k == activity::SRC_HN { mobile_kmob::rgba(0xff8c42) } else { mobile_kmob::rgba(0x3fb950) };
                        let hdb = if src_k == activity::SRC_HN { mobile_kmob::rgba(0xff6600, 52) } else { mobile_kmob::rgba(0x238636, 72) };
                        mobile_kmob::rect(fb, dx, by + 12, dw, 20, 10, hdb);
                        mobile_kmob::text(fb, dx, by + 12, dw, 20, delta_buf[..], 10, 600, hdc, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                    }
                    mobile_kmob::text(fb, hx + 14, by + 38, hw - 28, title_h, item.title[..], 16, 700, 0xffffffff, al, false, rtl, false);
                    if has_extra {
                        mobile_kmob::text(fb, hx + 14, by + 38 + title_h + 6, hw - 28, desc_h, clipped_sum[..], 12, 400, mobile_kmob::rgba(0x9da7b3), al, false, rtl, false);
                    }
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_OPEN_ITEM, i as! i32, hx, by, hw, hh_c, mobile_kmob::ROLE_BUTTON, "act_hero", item.title[..]);
                } else {
                    let txt_x = mgn + 14;
                    let txt_w = card_w - 28;
                    mobile_kmob::text(fb, txt_x, by + 2, txt_w, title_h, item.title[..], 15, if item.is_read { 500 } else { 600 }, if item.is_read { p.muted } else { p.strong }, al, false, rtl, false);
                    if has_extra {
                        mobile_kmob::text(fb, txt_x, by + 2 + title_h + 5, txt_w, desc_h, clipped_sum[..], 12, 400, p.muted, al, false, rtl, false);
                    }
                    mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_OPEN_ITEM, i as! i32, mgn + 10, by, card_w - 20, body_h, mobile_kmob::ROLE_BUTTON, "act_row", item.title[..]);
                }

                // Inline Translation Callout (zero AI-smell left blue bar)
                let try_y = by + body_h;
                if tr_shown {
                    let tr_rec = st.translations[tr_idx];
                    let tr_bg = p.tonal;
                    mobile_kmob::rect(fb, mgn + 14, try_y, card_w - 28, tr_h - 6, 10, tr_bg, card_rim, 1);
                    let tr_txt = if tr_rec.status == translator::STATUS_LOADING { message::tr(zh, "Translating…", "正在翻译…") }
                        else if tr_rec.status == translator::STATUS_FAILED { message::tr(zh, "Translation failed", "翻译失败") }
                        else { tr_rec.translated[..] };
                    let tr_c = if tr_rec.status == translator::STATUS_FAILED { p.danger } else { p.ink };
                    mobile_kmob::text(fb, mgn + 24, try_y + 8, card_w - 48, tr_h - 22, tr_txt, 12, 400, tr_c, al, false, rtl, false);
                }

                // Quiet Bottom Metadata + Actions Row (Bookmark + Translate + Read Original)
                let fy = try_y + tr_h;
                mobile_kmob::line(fb, mgn + 14, fy, mgn + card_w - 14, fy, 6, p.divider);
                let bmk_lbl = if item.is_bookmarked { "★" } else { "☆" };
                let tr_lbl = if tr_shown { message::tr(zh, "Hide", "收起") } else { message::tr(zh, "Translate", "翻译") };
                let rd_lbl = if src_k == activity::SRC_GITHUB { message::tr(zh, "View repo", "查看项目") }
                    else { message::tr(zh, "Read original", "阅读原文") };
                let rd_w: i32 = if rtl { 84 } else { 74 };
                let tr_w: i32 = if zh || rtl { 52 } else { 64 };
                let bmk_w: i32 = 30;
                let rd_x = if rtl { mgn + 12 } else { mgn + card_w - 12 - rd_w };
                let tr_x = if rtl { rd_x + rd_w + 5 } else { rd_x - tr_w - 5 };
                let bmk_x = if rtl { tr_x + tr_w + 5 } else { tr_x - bmk_w - 5 };
                let meta_x = if rtl { bmk_x + bmk_w + 6 } else { mgn + 14 };
                let meta_w = card_w - 28 - rd_w - tr_w - bmk_w - 18;

                if meta_w > 44 {
                    if !is_hero && src_k == activity::SRC_GITHUB && (item.lang.len > 0 || item.metric_primary.len > 0) {
                        var cur_mx = if rtl { mgn + card_w - 14 } else { mgn + 14 };
                        if item.lang.len > 0 {
                            let dx = if rtl { cur_mx - 8 } else { cur_mx };
                            mobile_kmob::rect(fb, dx, fy + 16, 8, 8, 4, lang_col);
                            let lw: i32 = 68;
                            let lx = if rtl { dx - 5 - lw } else { dx + 13 };
                            mobile_kmob::text(fb, lx, fy + 7, lw, 26, item.lang[..], 11, 500, p.muted, al, true, false, true);
                            cur_mx = if rtl { lx - 4 } else { lx + lw + 2 };
                        }
                        if item.metric_primary.len > 0 {
                            let st_s = str("★ ", item.metric_primary[..]);
                            let sw: i32 = 66;
                            let sx = if rtl { cur_mx - sw } else { cur_mx };
                            mobile_kmob::text(fb, sx, fy + 7, sw, 26, st_s[..], 11, 500, p.muted, al, true, false, true);
                        }
                    } else if src_k == activity::SRC_HN && item.metric_delta.len > 0 {
                        let hn_m = str(item.metric_delta[..], " ", message::tr(zh, "comments", "条评论"));
                        mobile_kmob::text(fb, meta_x, fy + 7, meta_w, 26, hn_m[..], 11, 400, p.faint, al, true, rtl, true);
                    } else {
                        mobile_kmob::text(fb, meta_x, fy + 7, meta_w, 26, repo_lbl[..], 11, 400, p.faint, al, true, false, true);
                    }
                }

                mobile_kmob::rect(fb, bmk_x, fy + 8, bmk_w, 24, 7, p.tonal);
                mobile_kmob::text(fb, bmk_x, fy + 8, bmk_w, 24, bmk_lbl, 13, 600, if item.is_bookmarked { mobile_kmob::rgba(0xd97706) } else { p.muted }, mobile_kmob::ALIGN_CENTER, true, false, true);
                mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_BOOKMARK, i as! i32, bmk_x - 2, fy + 2, bmk_w + 4, 36, mobile_kmob::ROLE_BUTTON, "act_bmk", bmk_lbl);

                mobile_kmob::rect(fb, tr_x, fy + 8, tr_w, 24, 7, p.tonal);
                mobile_kmob::text(fb, tr_x, fy + 8, tr_w, 24, tr_lbl, 11, 500, if tr_shown { p.primary_fg } else { p.muted }, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_TRANSLATE, i as! i32, tr_x - 2, fy + 2, tr_w + 4, 36, mobile_kmob::ROLE_BUTTON, "act_tr", tr_lbl);

                mobile_kmob::text(fb, rd_x, fy + 8, rd_w, 24, rd_lbl, 11, 600, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, rtl, true);
                mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_OPEN_ITEM, i as! i32, rd_x - 2, fy + 2, rd_w + 4, 36, mobile_kmob::ROLE_BUTTON, "act_open", rd_lbl);
            }
            cur_y += card_h + 12;
            total_h += card_h + 12;
            shown += 1;
        }
        ui.list_scroll_max = if total_h > list_h { total_h - list_h } else { 0 };
        ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);
    }
    mobile_kmob::clip_pop(fb);
    fb.hit_top = act_saved_top;
    fb.hit_bottom = act_saved_bot;
    if ui.list_scroll_y > 180 {
        let fab_sz: i32 = 44;
        let fab_x = if rtl { 16 } else { ui.w - 16 - fab_sz };
        let fab_y = tab_y - 16 - fab_sz;
        let fab_bg = p.strong;
        let fab_fg = p.surface;
        mobile_kmob::rect(fb, fab_x, fab_y + 2, fab_sz, fab_sz, fab_sz / 2, mobile_kmob::rgba(0x000000, if dark { 110 } else { 44 }));
        mobile_kmob::rect(fb, fab_x, fab_y, fab_sz, fab_sz, fab_sz / 2, fab_bg, p.divider, 1);
        let fcx = fab_x + fab_sz / 2;
        let fcy = fab_y + fab_sz / 2;
        mobile_kmob::line(fb, fcx, fcy + 7, fcx, fcy - 6, 20, fab_fg);
        mobile_kmob::line(fb, fcx - 6, fcy - 1, fcx, fcy - 7, 20, fab_fg);
        mobile_kmob::line(fb, fcx + 6, fcy - 1, fcx, fcy - 7, 20, fab_fg);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_ACTIVITY_SCROLL_TOP, 0, fab_x - 4, fab_y - 4, fab_sz + 8, fab_sz + 8, mobile_kmob::ROLE_BUTTON, "act_scroll_top", message::tr(zh, "Back to top", "回到顶部"));
    }

    mobile_theme::draw_bottom_tabs(fb, p, st, ui);
}

// Native Bottom Sheet for About KChat & GitHub Releases Self-Updater (Animated Slide + Drag-Down)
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
            message::tr(zh, "SHA-256 verified against GitHub Releases. Tap below to share IPA to SideStore, LiveContainer, or Files (iloader).", "已完成 GitHub Releases SHA-256 强校验，点击下方按钮导出 IPA 至 SideStore / LiveContainer / 文件（iloader）。")
        } else {
            message::tr(zh, "SHA-256 checksum verified against GitHub Releases. Tap below to launch Android installer.", "已完成 GitHub Releases SHA-256 强校验，点击下方按钮立即拉起系统安装器。")
        };
        mobile_kmob::text(fb, 36, cy + 72, cw - 32, 46, rd_sub, 12, 400, p.muted, al, false, rtl, false);
    } else if ustate == chat_state::UPD_AVAILABLE || st.update_release.has_update {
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
    } else if ustate == chat_state::UPD_ERROR {
        mobile_kmob::text(fb, 36, cy + 18, cw - 32, 24, message::tr(zh, "Update check failed", "更新检查失败"), 15, 600, p.danger, al, true, rtl, true);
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
    let show_recheck = (ustate == chat_state::UPD_READY_RESTART || ustate == chat_state::UPD_AVAILABLE || (ustate != chat_state::UPD_DOWNLOADING && st.update_release.has_update));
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
    } else if ustate == chat_state::UPD_AVAILABLE || st.update_release.has_update {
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
