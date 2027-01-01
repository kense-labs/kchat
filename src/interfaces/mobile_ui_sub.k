// KChat Mobile Interface Layer: Secondary Native Screens (Global Search, Add Friend,
// Create Group, Profile Card, Chat/Group Info, Forward Picker, Merged History Viewer,
// Favorites, Device Sessions, Personal QR Card, Blocked List, Grouped Settings Subpages,
// and Full-Screen Multi-Photo Gallery Viewer).

namespace mobile_ui_sub;

import std;
import src.domain.message;
import src.domain.mobile_nav;
import src.domain.mobile_motion;
import src.application.chat_state;
import src.application.mobile_mentions;
import src.application.mobile_document;
import src.application.mobile_feedback;
import src.application.mobile_group_edit;
import src.application.mobile_members;
import src.application.mobile_devices;
import src.infrastructure.async_net;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_host;
import src.interfaces.mobile_theme;

fn draw_toggle_pill(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                    ui: const mobile_theme::MobileUiState&, slot: i32, x: i32, y: i32, on: bool) {
    let raw_p: i32 = if ui.motion.toggle_inited && slot >= 0 && slot < 12 {
        ui.motion.toggle_p[slot]
    } else if on { 1000 } else { 0 };
    let e = mobile_motion::ease_smooth(raw_p);
    let track_col = mobile_motion::lerp_rgba(p.tonal_pressed, p.primary, e);
    let knob_col = mobile_motion::lerp_rgba(0xffffffff, p.primary_on, e);
    mobile_kmob::rect(fb, x, y, 44, 24, 12, track_col);
    let kx = x + 2 + (20 * e) / 1000;
    mobile_kmob::rect(fb, kx, y + 2, 20, 20, 10, knob_col);
}

// =========================================================================
// 1. Global Unified Search (Contacts + Groups + Server Message History)
// =========================================================================

fn draw_message_hit(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                    st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&,
                    m: const chat_state::ChatMessage&, y: i32, action: i32, index: i32) {
    if y + 62 <= fb.hit_top || y >= fb.hit_bottom { return; }
    let sn = chat_state::resolve_user_name(st, m.sender_id[..], m.sender_name[..], m.channel_type == 2);
    let title = if m.channel_type == 2 && !ui.history_search { chat_state::resolve_conv_title(st, m.conv_target[..], 2, sn) } else { sn };
    var stamp: u8[>..] = [];
    chat_state::format_chat_time(m.msg_time,ui.now_ms,st.zh,true,stamp);
    var excerpt: u8[>..] = [];
    if m.file_name.len > 0 { excerpt.append(m.file_name[..]); }
    else { chat_state::history_excerpt(m,trim(st.in_search[..]),excerpt); }
    let ax = if st.rtl { ui.w-56 } else { 16 };
    let tx: i32 = if st.rtl { 16 } else { 68 };
    let align = if st.rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    mobile_kmob::rect(fb, 0, y, ui.w, 62, 0, p.surface);
    mobile_theme::draw_avatar(fb, p, st, ui, ax, y + 11, 40, m.sender_id[..], sn, false);
    mobile_kmob::text(fb, if st.rtl { tx+92 } else { tx }, y+10, ui.w-176, 20, title, 14, 600, p.strong, align, true, st.rtl, true);
    mobile_kmob::text(fb, if st.rtl { tx } else { ui.w-108 }, y+10, 92, 20, stamp[..], 12, 400, p.muted, if st.rtl { mobile_kmob::ALIGN_LEFT } else { mobile_kmob::ALIGN_RIGHT }, true, st.rtl, true);
    mobile_kmob::text(fb, tx, y+32, ui.w-84, 20, excerpt[..], 13, 400, p.muted, align, true, st.rtl, true);
    mobile_kmob::line(fb, tx, y+61, tx+ui.w-84, y+61, 6, p.divider);
    mobile_kmob::add_hit(fb, action, index, 0, y, ui.w, 62, mobile_kmob::ROLE_BUTTON, "sr_msg", excerpt[..]);
}

fn history_grid(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&, st: const chat_state::KChatState&,
                ui: const mobile_theme::MobileUiState&, top: i32, count: i32) -> i32 {
    let stride = (ui.w-12)/3;
    if stride < 4 { return 0; }
    let side = stride-3;
    var pos = if top < fb.hit_top { ((fb.hit_top-top)/stride)*3 } else { 0 };
    while pos < count && top+(pos/3)*stride < fb.hit_bottom {
        let remote = pos >= ui.local_hits.len;
        let i = if remote { pos-(ui.local_hits.len as! i32) } else { ui.local_hits[pos] };
        let m = if remote { st.search_hits[i] } else { st.messages[i] };
        let x = 8 + (if st.rtl { 2-pos%3 } else { pos%3 })*stride;
        let y = top+(pos/3)*stride;
        pos += 1;
        if m.is_recalled || m.msg_type[..] != message::MSG_IMG || !chat_state::in_current_chat(st,m) { continue; }
        let slot = mobile_nav::lru_find(ui.img_lru,m.msg_id[..]);
        if slot >= 0 && ui.img_lru.slots[slot].ready {
            mobile_kmob::image(fb,x,y,side,side,5,ui.img_lru.slots[slot].image_id,mobile_kmob::FIT_COVER);
        } else {
            mobile_kmob::rect(fb,x,y,side,side,5,p.surface);
            mobile_theme::draw_plus_tile_icon(fb,0,x+side/2,y+side/2-8,p.muted);
            mobile_kmob::text(fb,x+4,y+side/2+12,side-8,20,m.file_name[..],12,400,p.muted,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
        }
        mobile_kmob::add_hit(fb,if remote { mobile_theme::ACT_SEARCH_REMOTE } else { mobile_theme::ACT_SEARCH_OPEN_HIT },
            i,x,y,side,side,mobile_kmob::ROLE_BUTTON,"sr_photo",if m.file_name.len > 0 { m.file_name[..] } else { message::tr(st.zh,"Photo","图片") });
    }
    return ((count+2)/3)*stride;
}

fn render_search_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                        st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let hy = ui.safe_top;

    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    mobile_kmob::rect(fb, 0, 0, ui.w, hy + 52, 0, p.bar);
    mobile_kmob::line(fb, 0, hy + 51, ui.w, hy + 51, 6, p.divider);

    let box_w = ui.w - 78;
    let box_x: i32 = if rtl { 66 } else { 12 };
    mobile_kmob::rect(fb, box_x, hy + 8, box_w, 36, 8, p.surface);
    mobile_theme::draw_search_icon(fb, box_x + 18, hy + 26, p.faint);
    var qdisp: u8[>..] = [];
    qdisp.append(st.in_search[..]);
    if ui.focused_field == mobile_theme::MFLD_SEARCH && ui.ime_composing.len > 0 { qdisp.append(ui.ime_composing[..]); }
    let has_q = qdisp.len > 0;
    let qtxt = if has_q { qdisp[..] } else if ui.history_search { message::tr(zh, "Search this chat", "查找聊天记录") } else { message::tr(zh, "Search contacts, groups or messages", "搜索联系人、群聊或聊天记录") };
    mobile_kmob::text(fb, box_x + 34, hy + 8, if has_q { box_w-76 } else { box_w-42 }, 36, qtxt, 14, 400, if has_q { p.strong } else { p.faint }, if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT }, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_SEARCH, box_x, hy + 6, if has_q { box_w-40 } else { box_w }, 40, mobile_kmob::ROLE_TEXT_INPUT, "gsearch_in", qtxt);

    let cx_x = if rtl { 8 } else { ui.w - 60 };
    let clbl = message::tr(zh, "Cancel", "取消");
    mobile_kmob::text(fb, cx_x, hy + 8, 52, 36, clbl, 15, 500, p.link, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_SEARCH_CANCEL, 0, cx_x, hy, 56, 52, mobile_kmob::ROLE_BUTTON, "gsearch_cancel", clbl);

    if has_q {
        let x = box_x+box_w-20;
        mobile_kmob::rect(fb,x-8,hy+18,16,16,8,p.faint);
        mobile_kmob::line(fb,x-3,hy+23,x+3,hy+29,15,p.surface);
        mobile_kmob::line(fb,x-3,hy+29,x+3,hy+23,15,p.surface);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_SEARCH_CLEAR,0,x-20,hy+4,40,44,mobile_kmob::ROLE_BUTTON,"search_clear",message::tr(zh,"Clear","清空"));
    }
    let y0 = hy + (if ui.history_search { 98 } else { 52 });
    if ui.history_search {
        let labels: const u8[:][4] = [message::tr(zh,"All","全部"),message::tr(zh,"Photos","图片"),
            message::tr(zh,"Files","文件"),message::tr(zh,"Links","链接")];
        let cell = ui.w/4;
        mobile_kmob::rect(fb,0,hy+52,ui.w,46,0,p.bar);
        for i in 4 {
            let tab = i as! i32;
            let x = (if rtl { 3-tab } else { tab })*cell;
            let active = i == st.find_tab;
            mobile_kmob::text(fb,x,hy+52,cell,44,labels[i],14,if active { 600 } else { 400 },if active { p.primary_fg } else { p.muted },mobile_kmob::ALIGN_CENTER,true,rtl,true);
            if active { mobile_kmob::rect(fb,x+cell/2-12,y0-4,24,3,1,p.primary_fg); }
            mobile_kmob::add_hit(fb,mobile_theme::ACT_HISTORY_TAB,tab,x,hy+52,cell,46,mobile_kmob::ROLE_BUTTON,"history_tab",labels[i]);
        }
    }
    let bottom = mobile_nav::keyboard_top(ui.h, ui.safe_bottom, ui.kb_height);
    let view_h = if bottom > y0 { bottom - y0 } else { 0 };
    fb.hit_top = y0;
    fb.hit_bottom = y0 + view_h;
    mobile_kmob::clip_push(fb, 0, y0, ui.w, view_h, 0);
    var y = y0 + 10 - ui.list_scroll_y;
    let q = trim(st.in_search[..]);
    if ui.search_key[..] != q || ui.searched_tab != st.find_tab {
        ui.searched_tab = st.find_tab;
        chat_state::set128(ui.search_key, q);
        ui.searched_count = -1;
        ui.list_scroll_y = 0;
        ui.scroll_vel = 0;
        y = y0 + 10;
    }

    if q.len == 0 && ui.history_search && st.find_tab == 0 {
        mobile_kmob::text(fb, 16, y + 46, ui.w - 32, 24, message::tr(zh, "Search messages in this chat", "输入关键词，查找本聊天中的消息"), 14, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    } else if q.len == 0 && !ui.history_search {
        mobile_kmob::text(fb, 24, y + 48, ui.w - 48, 22, message::tr(zh, "Search across KChat", "搜索指定内容"), 13, 500, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::text(fb, 24, y + 78, ui.w - 48, 22, message::tr(zh, "Contacts  ·  Groups  ·  Chat History", "联系人  ·  群聊  ·  聊天记录"), 14, 500, p.link, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    } else {
        var found: i32 = 0;
        if !ui.history_search {
        // Matching Contacts (WeChat best practice: search by remark, nickname, account, or ID)
        for i in st.friends.len {
            if found >= 6 { break; }
            let f = st.friends[i];
            let nm = chat_state::resolve_user_name(st, f.user_id[..], f.nickname[..], false);
            if chat_state::matches_ci(nm, q) || chat_state::matches_ci(f.nickname[..], q) ||
               chat_state::matches_ci(f.account[..], q) || chat_state::matches_ci(f.user_id[..], q) {
                let show_nick = message::show_profile_nickname_sub(false, f.display_name.len > 0, f.nickname.len > 0, f.display_name[..] == f.nickname[..]);
                mobile_kmob::rect(fb, 0, y, ui.w, 58, 0, p.surface);
                mobile_theme::draw_avatar(fb, p, st, ui, 16, y + 9, 40, f.user_id[..], nm, false);
                if show_nick {
                    mobile_kmob::text(fb, 68, y + 8, ui.w - 84, 22, nm, 15, 500, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                    mobile_kmob::text(fb, 68, y + 32, ui.w - 84, 18, str(message::tr(zh, "Nickname: ", "昵称："), f.nickname[..])[..], 12, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                } else {
                    mobile_kmob::text(fb, 68, y, ui.w - 84, 58, nm, 15, 500, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                }
                mobile_kmob::line(fb, 68, y + 57, ui.w, y + 57, 6, p.divider);
                mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_FRIEND_CHAT, i as! i32, 0, y, ui.w, 58, mobile_kmob::ROLE_BUTTON, "sr_fr", nm);
                y += 58; found += 1;
            }
        }
        // Matching Groups
        for i in st.groups.len {
            if found >= 12 { break; }
            let g = st.groups[i];
            let gn = if g.group_name.len > 0 { g.group_name[..] } else { g.group_id[..] };
            if chat_state::matches_ci(gn, q) || chat_state::matches_ci(g.group_id[..], q) {
                mobile_kmob::rect(fb, 0, y, ui.w, 56, 0, p.surface);
                mobile_theme::draw_avatar(fb, p, st, ui, 16, y + 8, 40, g.group_id[..], gn, true);
                mobile_kmob::text(fb, 68, y, ui.w - 84, 56, gn, 15, 500, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
                mobile_kmob::line(fb, 68, y + 55, ui.w, y + 55, 6, p.divider);
                mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_GROUP_CHAT, i as! i32, 0, y, ui.w, 56, mobile_kmob::ROLE_BUTTON, "sr_grp", gn);
                y += 56; found += 1;
            }
        }
        }
        // Do not scan the entire timeline on each animation frame.
        if ui.searched_count != st.messages.len {
            ui.local_hits.clear();
            ui.searched_count = st.messages.len;
            for pos in st.messages.len {
                let i = st.messages.len - pos - 1;
                let m = st.messages[i];
                if ui.history_search {
                    if chat_state::history_match(st,m,q) { ui.local_hits.push(i as! i32); }
                    continue;
                }
                if m.is_recalled || m.msg_id.len == 0 { continue; }
                if chat_state::matches_ci(m.text[..], q) || chat_state::matches_ci(m.file_name[..], q) ||
                   chat_state::matches_ci(m.sender_name[..], q) {
                    ui.local_hits.push(i as! i32);
                    if !ui.history_search && ui.local_hits.len >= 64 { break; }
                }
            }
        }
        // Draw only the rows which intersect the visible search viewport.
        let count = ui.local_hits.len as! i32;
        let current = if ui.history_search { q == trim(st.find_query[..]) } else { chat_state::lookup_current(st) };
        if ui.history_search && st.find_tab == 1 {
            found = count + (if current { st.search_hits.len as! i32 } else { 0 });
            y += history_grid(fb,p,st,ui,y,found);
        } else {
            var first: i32 = if y < y0 { (y0 - y) / 62 } else { 0 };
            while first < count && y + first * 62 < y0 + view_h {
                let i = ui.local_hits[first];
                if i >= 0 && i < st.messages.len && !st.messages[i].is_recalled {
                    draw_message_hit(fb,p,st,ui,st.messages[i],y+first*62,mobile_theme::ACT_SEARCH_OPEN_HIT,i);
                }
                first += 1;
            }
            y += count * 62;
            found += count;
            if current && ui.history_search {
                for i in st.search_hits.len {
                    draw_message_hit(fb,p,st,ui,st.search_hits[i],y,mobile_theme::ACT_SEARCH_REMOTE,i as! i32);
                    y += 62;
                    found += 1;
                }
            } else if current {
                for i in st.lookup_hits.len {
                    let m = st.lookup_hits[i];
                    var duplicate = false;
                    for j in ui.local_hits {
                        if j >= 0 && j < st.messages.len && st.messages[j].msg_id[..] == m.msg_id[..] { duplicate = true; break; }
                    }
                    if duplicate { continue; }
                    draw_message_hit(fb,p,st,ui,m,y,mobile_theme::ACT_SEARCH_REMOTE,i as! i32);
                    y += 62;
                    found += 1;
                }
            }
        }
        let busy = !st.demo && (!current || (if ui.history_search { st.search_due > 0 || st.history_busy } else { st.lookup_due > 0 }));
        let failed = !st.demo && current && (if ui.history_search { st.search_error } else { st.lookup_error });
        let more = ui.history_search && !st.demo && current && chat_state::search_cursor(st) > 0;
        if busy || failed || more || found == 0 {
            let label = if busy { message::tr(zh,"Searching…","搜索中…") }
                else if failed { message::tr(zh,"Retry search","搜索失败，点击重试") }
                else if more { message::tr(zh,"Earlier messages","查看更多聊天记录") }
                else { message::tr(zh,"No matching results","未找到相关内容") };
            mobile_kmob::text(fb,12,y,ui.w-24,50,label,14,500,if failed || more { p.link } else { p.muted },mobile_kmob::ALIGN_CENTER,true,rtl,true);
            if !busy && (failed || more) {
                mobile_kmob::add_hit(fb,mobile_theme::ACT_SEARCH_MORE,0,0,y,ui.w,50,mobile_kmob::ROLE_BUTTON,"search_more",label);
            }
            y += 50;
        }
    }
    let length = y + ui.list_scroll_y - y0 + 10;
    ui.list_scroll_max = if length > view_h { length - view_h } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);
    fb.hit_top = 0;
    fb.hit_bottom = fb.h;
    mobile_kmob::clip_pop(fb);
}

// =========================================================================
// 2. Add Friend / Search Users
// =========================================================================

fn render_add_friend_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                            st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    var y = mobile_theme::draw_nav_header(fb, p, ui, message::tr(zh, "Add Friend", "添加朋友"), rtl);
    y += 12;

    // Search box + Go button
    mobile_kmob::rect(fb, 0, y, ui.w, 56, 0, p.surface);
    let f_uf = ui.focused_field == mobile_theme::MFLD_USER_FIND;
    var udisp: u8[>..] = [];
    udisp.append(st.in_search[..]);
    if f_uf && ui.ime_composing.len > 0 { udisp.append(ui.ime_composing[..]); }
    let utxt = if udisp.len > 0 { udisp[..] } else { message::tr(zh, "KChat ID / Nickname / 0x Wallet", "输入 KChat ID / 昵称 / 0x 钱包地址") };
    mobile_kmob::text(fb, 16, y, ui.w - 100, 56, utxt, 14, 400, if udisp.len > 0 { p.strong } else { p.faint }, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_USER_FIND, 0, y, ui.w - 86, 56, mobile_kmob::ROLE_TEXT_INPUT, "af_in", utxt);

    let slbl = message::tr(zh, "Search", "搜索");
    mobile_kmob::rect(fb, ui.w - 76, y + 12, 64, 32, 8, p.primary);
    mobile_kmob::text(fb, ui.w - 76, y + 12, 64, 32, slbl, 13, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_SEARCH_SUBMIT, 0, ui.w - 80, y + 6, 72, 44, mobile_kmob::ROLE_BUTTON, "af_go", slbl);
    y += 68;

    // Greeting message row
    let fgreet = ui.focused_field == mobile_theme::MFLD_GREET;
    mobile_kmob::rect(fb, 0, y, ui.w, 48, 0, p.surface, if fgreet { p.primary } else { 0 }, if fgreet { 1 } else { 0 });
    var gbuf: u8[>..] = [];
    gbuf.append(ui.greet_text[..]);
    if fgreet && ui.ime_composing.len > 0 { gbuf.append(ui.ime_composing[..]); }
    let glbl = if gbuf.len > 0 { gbuf[..] } else { message::tr(zh, "Verification note (optional)", "附言：你好，我是…（可选）") };
    mobile_kmob::text(fb, 16, y, ui.w - 32, 48, glbl, 13, 400, if gbuf.len > 0 { p.strong } else { p.faint }, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_GREET, 0, y, ui.w, 48, mobile_kmob::ROLE_TEXT_INPUT, "af_greet", glbl);
    y += 60;

    // My QR shortcut
    mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, p.surface);
    mobile_theme::draw_qr_icon(fb, 28, y + 27, p.primary_fg);
    mobile_kmob::text(fb, 52, y, ui.w - 84, 54, message::tr(zh, "My QR Code Card", "我的二维码名片"), 15, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    mobile_theme::draw_chevron_small(fb, ui.w - 20, y + 27, p.faint, false);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_QR_CARD, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "af_qr", "QR");
    y += 66;

    // Results list
    for i in st.search_results.len {
        let u = st.search_results[i];
        let nm = chat_state::resolve_user_name(st, u.user_id[..], u.nickname[..], false);
        mobile_kmob::rect(fb, 0, y, ui.w, 60, 0, p.surface);
        mobile_theme::draw_avatar(fb, p, st, ui, 16, y + 10, 40, u.user_id[..], nm, false);
        mobile_kmob::text(fb, 68, y + 10, ui.w - 156, 20, nm, 15, 500, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_kmob::text(fb, 68, y + 32, ui.w - 156, 18, u.user_id[..], 12, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, false, true);
        let ri = chat_state::request_index(st,u.user_id[..]);
        let status = if u.user_id[..] == st.session.user_id[..] { message::tr(zh,"Me","我") }
            else if chat_state::is_blocked_user(st,u.user_id[..]) { message::tr(zh,"Blocked","已拉黑") }
            else if chat_state::friend_index(st,u.user_id[..]) >= 0 { message::tr(zh,"Added","已添加") }
            else if ri >= 0 && st.requests[ri].outgoing { message::tr(zh,"Sent","已发送") }
            else if ri >= 0 { message::tr(zh,"Pending","待处理") }
            else if ui.contact_change.seq != 0 { "…" } else { "" };
        if status.len > 0 {
            mobile_kmob::text(fb,ui.w-84,y+6,80,48,status,13,500,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);
            mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,ui.w-84,y+6,80,48,"af_status",status);
        } else {
            let albl = message::tr(zh,"Add","添加");
            mobile_kmob::rect(fb,ui.w-76,y+15,62,30,8,p.primary);
            mobile_kmob::text(fb,ui.w-76,y+15,62,30,albl,13,600,p.primary_on,mobile_kmob::ALIGN_CENTER,true,rtl,true);
            mobile_kmob::add_hit(fb,mobile_theme::ACT_SEARCH_USER_APPLY,i as! i32,ui.w-80,y+6,70,48,mobile_kmob::ROLE_BUTTON,"af_add",albl);
        }
        mobile_kmob::line(fb, 68, y + 59, ui.w, y + 59, 6, p.divider);
        y += 60;
    }
}

// =========================================================================
// 3. Create Group (Multi-Select Friends + Group Name)
// =========================================================================

fn is_picked_uid(st: const chat_state::KChatState&, uid: const u8[:]) -> bool {
    for i in st.picked.len { if st.picked[i].val[..] == uid { return true; } }
    return false;
}

fn render_create_group_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                              st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    var y = mobile_theme::draw_nav_header(fb, p, ui, if ui.invite_target.len > 0 { message::tr(zh,"Invite","邀请群成员") } else { message::tr(zh, "New Group", "发起群聊") }, rtl);

    var done_s: u8[>..] = [];
    done_s.append(if ui.invite_target.len > 0 { message::tr(zh,"Invite","邀请") } else { message::tr(zh, "Create", "完成") });
    if st.picked.len > 0 { done_s.push('('); format(done_s, st.picked.len); done_s.push(')'); }
    let sx = if rtl { 10 } else { ui.w - 78 };
    mobile_kmob::rect(fb, sx, ui.safe_top + 9, 66, 30, 6, if st.picked.len > 0 { p.primary } else { p.tonal_pressed });
    mobile_kmob::text(fb, sx, ui.safe_top + 9, 66, 30, done_s[..], 13, 600, if st.picked.len > 0 { p.primary_on } else { p.muted }, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_CREATE_GRP_SUBMIT, 0, sx - 4, ui.safe_top + 4, 74, 40, mobile_kmob::ROLE_BUTTON, "cg_done", done_s[..]);

    y += 10;
    if ui.invite_target.len == 0 {
        let fgn = ui.focused_field == mobile_theme::MFLD_GROUP_NAME;
        mobile_kmob::rect(fb, 0, y, ui.w, 52, 0, p.surface, if fgn { p.primary } else { 0 }, if fgn { 1 } else { 0 });
        var gnbuf: u8[>..] = [];
        gnbuf.append(st.in_group_name[..]);
        if fgn && ui.ime_composing.len > 0 { gnbuf.append(ui.ime_composing[..]); }
        let gn_txt = if gnbuf.len > 0 { gnbuf[..] } else { message::tr(zh, "Group Name (optional)", "群聊名称（留空自动生成）") };
        mobile_kmob::text(fb, 16, y, ui.w - 32, 52, gn_txt, 15, 400, if gnbuf.len > 0 { p.strong } else { p.faint }, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_GROUP_NAME, 0, y, ui.w, 52, mobile_kmob::ROLE_TEXT_INPUT, "cg_name", gn_txt);
        y += 62;
    }
    let boundary = fb.hit_top;
    fb.hit_top = y;
    mobile_kmob::clip_push(fb,0,y,ui.w,ui.h-y);
    let excess = y + (st.friends.len as! i32)*56 + ui.safe_bottom - ui.h;
    ui.list_scroll_max = if excess > 0 { excess } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y,ui.list_scroll_max);
    y -= ui.list_scroll_y;
    for i in st.friends.len {
        if y + 56 <= fb.hit_top { y += 56; continue; }
        if y >= ui.h { break; }
        let f = st.friends[i];
        let nm = chat_state::resolve_user_name(st, f.user_id[..], f.nickname[..], false);
        var locked = f.user_id[..] == st.session.user_id[..];
        if ui.invite_target.len > 0 {
            for u in st.group_members { if u.user_id[..] == f.user_id[..] { locked = true; break; } }
        }
        let sel = locked || is_picked_uid(st, f.user_id[..]);
        mobile_kmob::rect(fb, 0, y, ui.w, 56, 0, p.surface);
        mobile_kmob::rect(fb, 16, y + 18, 20, 20, 10, if locked { p.faint } else if sel { p.primary } else { p.surface }, if sel { p.primary } else { p.faint }, 1);
        if sel { mobile_theme::draw_check_icon(fb, 26, y + 28, p.primary_on, false); }
        mobile_theme::draw_avatar(fb, p, st, ui, 48, y + 8, 40, f.user_id[..], nm, false);
        mobile_kmob::text(fb, 100, y, ui.w - 116, 56, nm, 16, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_kmob::line(fb, 100, y + 55, ui.w, y + 55, 6, p.divider);
        if !locked { mobile_kmob::add_hit(fb, mobile_theme::ACT_CREATE_GRP_TOGGLE, i as! i32, 0, y, ui.w, 56, mobile_kmob::ROLE_BUTTON, "cg_fr", nm); }
        y += 56;
    }
    mobile_kmob::clip_pop(fb);
    fb.hit_top = boundary;
}

// =========================================================================
// 4. Profile Card (Peer Contact Detail OR Self Profile Editor)
// =========================================================================

fn render_profile_card_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                              st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let is_self = ui.profile_uid[..] == st.session.user_id[..] || ui.profile_uid.len == 0;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    var y = mobile_theme::draw_nav_header(fb, p, ui, if is_self { message::tr(zh, "My Profile", "个人信息") } else { message::tr(zh, "Profile", "详细资料") }, rtl);

    if is_self {
        let my_name = if st.session.nickname.len > 0 { st.session.nickname[..] } else { st.session.user_id[..] };
        mobile_kmob::rect(fb, 0, y, ui.w, 84, 0, p.surface);
        mobile_kmob::text(fb, 16, y, 120, 84, message::tr(zh, "Avatar", "头像"), 16, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_theme::draw_avatar(fb, p, st, ui, ui.w - 94, y + 12, 60, st.session.user_id[..], my_name, false);
        mobile_theme::draw_chevron_small(fb, ui.w - 20, y + 42, p.faint, false);
        if ui.portrait.seq == 0 && ui.nickname_change.seq == 0 {
            mobile_kmob::add_hit(fb, mobile_theme::ACT_PICK_MY_AVATAR, 0, 0, y, ui.w, 84, mobile_kmob::ROLE_BUTTON, "prof_av", "Avatar");
        }
        mobile_kmob::line(fb, 16, y + 83, ui.w, y + 83, 6, p.divider);
        y += 84;

        let fnick = ui.focused_field == mobile_theme::MFLD_MY_NICK;
        mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, p.surface, if fnick { p.primary } else { 0 }, if fnick { 1 } else { 0 });
        mobile_kmob::text(fb, 16, y, 90, 54, message::tr(zh, "Nickname", "昵称"), 16, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        var nbuf: u8[>..] = [];
        if st.in_nick.len > 0 { nbuf.append(st.in_nick[..]); }
        else if !fnick || ui.ime_composing.len == 0 { nbuf.append(my_name); }
        if fnick && ui.ime_composing.len > 0 { nbuf.append(ui.ime_composing[..]); }
        let ndisp = nbuf[..];
        mobile_kmob::text(fb, 110, y, ui.w - 190, 54, ndisp, 15, 400, p.strong, mobile_kmob::ALIGN_RIGHT, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_MY_NICK, 90, y, ui.w - 165, 54, mobile_kmob::ROLE_TEXT_INPUT, "prof_nick", ndisp);
        let saving = ui.nickname_change.seq > 0;
        let sv_l = if saving { message::tr(zh,"Saving","保存中") } else { message::tr(zh, "Save", "保存") };
        mobile_kmob::rect(fb, ui.w - 68, y + 12, 54, 30, 6, if saving { p.muted } else { p.primary });
        mobile_kmob::text(fb, ui.w - 68, y + 12, 54, 30, sv_l, 13, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        if !saving { mobile_kmob::add_hit(fb, mobile_theme::ACT_SAVE_MY_NICK, 0, ui.w - 72, y + 6, 62, 42, mobile_kmob::ROLE_BUTTON, "prof_save", sv_l); }
        mobile_kmob::line(fb, 16, y + 53, ui.w, y + 53, 6, p.divider);
        y += 54;

        mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, p.surface);
        mobile_kmob::text(fb, 16, y, 120, 54, message::tr(zh, "My QR Code", "我的二维码"), 16, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_theme::draw_qr_icon(fb, ui.w - 44, y + 27, p.muted);
        mobile_theme::draw_chevron_small(fb, ui.w - 20, y + 27, p.faint, false);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_QR_CARD, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "prof_qr", "QR");
        y += 62;

        mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, p.surface);
        var ws: u8[>..] = [];
        if st.session.wallet_address.len > 0 { mobile_theme::short_wallet(st.session.wallet_address[..], ws); } else { ws.append(st.session.user_id[..]); }
        mobile_kmob::text(fb, 16, y, 100, 54, message::tr(zh, "Wallet ID", "钱包地址"), 16, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_kmob::text(fb, 116, y, ui.w - 132, 54, ws[..], 13, 400, p.muted, mobile_kmob::ALIGN_RIGHT, true, false, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_COPY_MY_WALLET, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "prof_wcopy", ws[..]);
        return;
    }

    // Peer Contact Detail Card (WeChat Best Practice: Remark bold + Nickname subtitle + Set Remark editor)
    let uid = ui.profile_uid[..];
    let fi = chat_state::friend_index(st, uid);
    let is_friend = fi >= 0;
    let remark = chat_state::friend_remark(st, uid);
    let fnick = chat_state::friend_nickname(st, uid);
    let raw_nick = if fnick.len > 0 { fnick }
        else if ui.profile_name.len > 0 && ui.profile_name[..] != remark { ui.profile_name[..] }
        else { "" };
    let pname = chat_state::resolve_user_name(st, uid, ui.profile_name[..], false);
    let show_nick = message::show_profile_nickname_sub(false, remark.len > 0, raw_nick.len > 0, remark == raw_nick);
    let gnick = if st.active_ch_type == 2 { chat_state::group_member_alias(st, uid) } else { "" };
    let show_gnick = gnick.len > 0 && gnick != pname && gnick != remark;

    var card_h: i32 = 108;
    if show_nick { card_h += 20; }
    if show_gnick { card_h += 20; }
    mobile_kmob::rect(fb, 0, y, ui.w, card_h, 0, p.surface);
    let av_x: i32 = if rtl { ui.w - 84 } else { 20 };
    let tx_x: i32 = if rtl { 16 } else { 100 };
    let tx_w: i32 = ui.w - 116;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    mobile_theme::draw_avatar(fb, p, st, ui, av_x, y + 20, 64, uid, pname, false);
    mobile_kmob::text(fb, tx_x, y + 18, tx_w, 28, pname, 21, 700, p.strong, al, true, rtl, true);
    var my_y = y + 48;
    if show_nick {
        mobile_kmob::text(fb, tx_x, my_y, tx_w, 19, str(message::tr(zh, "Nickname: ", "昵称："), raw_nick)[..], 13, 400, p.muted, al, true, rtl, true);
        my_y += 20;
    }
    if show_gnick {
        mobile_kmob::text(fb, tx_x, my_y, tx_w, 19, str(message::tr(zh, "Group Alias: ", "群昵称："), gnick)[..], 13, 400, p.muted, al, true, rtl, true);
        my_y += 20;
    }
    mobile_kmob::text(fb, tx_x, my_y, tx_w, 19, str("ID: ", uid)[..], 13, 400, p.muted, al, true, false, true);
    my_y += 20;
    let on = chat_state::is_user_online(st, uid);
    mobile_kmob::text(fb, tx_x, my_y, tx_w, 18, if on { message::tr(zh, "● Online", "● 在线") } else { message::tr(zh, "● Offline", "● 离线") }, 12, 500, if on { p.green } else { p.faint }, al, true, rtl, true);
    y += card_h;
    let wallet = is_friend && mobile_mentions::is_wallet(st.friends[fi].account[..]);
    let cw = if wallet { ui.w/2 } else { ui.w };
    mobile_kmob::rect(fb,0,y,ui.w,48,0,p.surface);
    let copy_id = message::tr(zh,"Copy ID","复制 ID");
    mobile_kmob::text(fb,0,y,cw,48,copy_id,14,500,p.link,mobile_kmob::ALIGN_CENTER,true,rtl,true);
    mobile_kmob::add_hit(fb,mobile_theme::ACT_COPY_PEER_ID,0,0,y,cw,48,mobile_kmob::ROLE_BUTTON,"peer_id",copy_id);
    if wallet {
        let copy_wallet = message::tr(zh,"Copy wallet address","复制钱包地址");
        mobile_kmob::line(fb,cw,y+14,cw,y+34,8,p.divider);
        mobile_kmob::text(fb,cw,y,cw,48,copy_wallet,14,500,p.link,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_COPY_PEER_WALLET,0,cw,y,cw,48,mobile_kmob::ROLE_BUTTON,"peer_wallet",copy_wallet);
    }
    y += 58;

    // WeChat "设置备注" (Set Remark) Inline Row for Contacts
    if is_friend {
        let f_rm = ui.focused_field == mobile_theme::MFLD_CONTACT_REMARK;
        var rdisp: u8[>..] = [];
        rdisp.append(st.contact_note[..]);
        if f_rm && ui.ime_composing.len > 0 { rdisp.append(ui.ime_composing[..]); }
        let has_rm = rdisp.len > 0;
        let show_clear = has_rm || remark.len > 0;

        mobile_kmob::rect(fb, 0, y, ui.w, 56, 0, p.surface);
        mobile_kmob::text(fb, 16, y, 76, 56, message::tr(zh, "Remark", "设置备注"), 15, 500, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        let in_x: i32 = 96;
        let btn_area: i32 = if show_clear { 104 } else { 74 };
        let in_w = ui.w - in_x - btn_area;
        mobile_kmob::rect(fb, in_x, y + 10, in_w, 36, 8, p.tonal, if f_rm { p.primary } else { 0 }, if f_rm { 1 } else { 0 });
        let rtxt = if has_rm { rdisp[..] } else { message::tr(zh, "Private remark…", "添加备注名…") };
        mobile_kmob::text(fb, in_x + 10, y + 10, in_w - 20, 36, rtxt, 14, 400, if has_rm { p.strong } else { p.faint }, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_CONTACT_REMARK, in_x, y + 6, in_w, 44, mobile_kmob::ROLE_TEXT_INPUT, "prof_remark_in", rtxt);

        if show_clear {
            let cx_r = ui.w - 98;
            mobile_kmob::rect(fb, cx_r, y + 16, 24, 24, 12, p.tonal_pressed);
            mobile_kmob::text(fb, cx_r, y + 16, 24, 24, "×", 14, 600, p.muted, mobile_kmob::ALIGN_CENTER, true, false, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_CLEAR_CONTACT_REMARK, 0, cx_r - 4, y + 8, 32, 40, mobile_kmob::ROLE_BUTTON, "prof_remark_clr", "Clear");
        }
        let sv_r = message::tr(zh, "Save", "保存");
        mobile_kmob::rect(fb, ui.w - 68, y + 13, 54, 30, 6, p.primary);
        mobile_kmob::text(fb, ui.w - 68, y + 13, 54, 30, sv_r, 13, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_SAVE_CONTACT_REMARK, 0, ui.w - 70, y + 8, 60, 40, mobile_kmob::ROLE_BUTTON, "prof_remark_sv", sv_r);
        y += 66;
    }

    mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, p.surface);
    let m_lbl = message::tr(zh, "Send Message", "发消息");
    mobile_kmob::text(fb, 0, y, ui.w, 54, m_lbl, 16, 600, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_PROFILE_CHAT, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "prof_msg", m_lbl);
    y += 64;

    let blocked = chat_state::is_blocked_user(st, uid);
    mobile_kmob::rect(fb, 0, y, ui.w, if is_friend { 108 } else { 54 }, 0, p.surface);
    let bl_lbl = if blocked { message::tr(zh, "Unblock User", "移出黑名单") } else { message::tr(zh, "Block User", "加入黑名单") };
    mobile_kmob::text(fb, 0, y, ui.w, 54, bl_lbl, 15, 400, if blocked { p.primary_fg } else { p.strong }, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    if ui.contact_change.seq == 0 { mobile_kmob::add_hit(fb, mobile_theme::ACT_PROFILE_BLOCK, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "prof_blk", bl_lbl); }
    if is_friend {
        mobile_kmob::line(fb, 16, y + 53, ui.w, y + 53, 6, p.divider);
        let df_lbl = message::tr(zh, "Delete Contact", "删除好友");
        mobile_kmob::text(fb, 0, y + 54, ui.w, 54, df_lbl, 15, 500, p.danger, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        if ui.contact_change.seq == 0 { mobile_kmob::add_hit(fb, mobile_theme::ACT_PROFILE_DEL_FR, 0, 0, y + 54, ui.w, 54, mobile_kmob::ROLE_BUTTON, "prof_del", df_lbl); }
    }
}

// =========================================================================
// 5. Chat Info & Group Management (WeChat 5-Column Member Grid!)
// =========================================================================

fn render_chat_info_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                           st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let is_grp = st.active_ch_type == 2;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    let htitle = if is_grp { message::tr(zh, "Group Info", "聊天信息") } else { message::tr(zh, "Chat Info", "聊天详情") };
    let y0 = mobile_theme::draw_nav_header(fb, p, ui, htitle, rtl);

    let view_h = mobile_nav::keyboard_top(ui.h,ui.safe_bottom,ui.kb_height) - y0;
    let boundary = fb.hit_top;
    fb.hit_top = y0;
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);
    mobile_kmob::clip_push(fb, 0, y0, ui.w, view_h, 0);
    var y = y0 - ui.list_scroll_y;

    // 5-Column Member Avatar Grid (WeChat Signature!)
    let cell_w = (ui.w - 32) / 5;
    if is_grp {
        let mcnt = st.group_members.len as! i32;
        let show_m = if mcnt > 9 { 9 } else { mcnt };
        let rows_m = (show_m + 1 + 4) / 5; // +1 for Invite '+' tile
        let grid_h = rows_m * 76 + 20;
        mobile_kmob::rect(fb, 0, y, ui.w, grid_h, 0, p.surface);
        for mi in show_m {
            let col_i = mi % 5;
            let row_i = mi / 5;
            let cx = 16 + col_i * cell_w + (cell_w - 46) / 2;
            let cy = y + 14 + row_i * 76;
            let gm = st.group_members[mi];
            let nm = chat_state::resolve_user_name(st, gm.user_id[..], gm.nickname[..], true);
            mobile_theme::draw_avatar(fb, p, st, ui, cx, cy, 46, gm.user_id[..], nm, false);
            mobile_kmob::text(fb, 16 + col_i * cell_w, cy + 50, cell_w, 16, nm, 11, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
            let slot = ui.member_rows.len as! i32;
            if fb.accept_hits { ui.member_rows.push(mobile_members::select(st,mi,ui.member_generation,ui.now_ms)); }
            mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_MEMBER_PROFILE, slot, 16 + col_i * cell_w, cy, cell_w, 68, mobile_kmob::ROLE_BUTTON, "grp_mem", nm);
        }
        // '+' Invite Member Tile
        let plus_col = show_m % 5;
        let plus_row = show_m / 5;
        let px_t = 16 + plus_col * cell_w + (cell_w - 46) / 2;
        let py_t = y + 14 + plus_row * 76;
        mobile_kmob::rect(fb, px_t, py_t, 46, 46, 8, p.tonal, p.divider, 1);
        mobile_kmob::line(fb, px_t + 16, py_t + 23, px_t + 30, py_t + 23, 16, p.muted);
        mobile_kmob::line(fb, px_t + 23, py_t + 16, px_t + 23, py_t + 30, 16, p.muted);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_INVITE, 0, px_t, py_t, 46, 56, mobile_kmob::ROLE_BUTTON, "grp_invite", "Invite");
        y += grid_h + 8;

        let members_label = str(message::tr(zh,"All members","查看全部群成员")," (",mcnt,")");
        mobile_kmob::rect(fb,0,y,ui.w,50,0,p.surface);
        mobile_kmob::text(fb,0,y,ui.w,50,members_label[..],14,500,p.link,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_MEMBERS,0,0,y,ui.w,50,mobile_kmob::ROLE_BUTTON,"members",members_label[..]);
        y += 58;
        if chat_state::can_announce(st) {
            let avatar_label = message::tr(zh,"Group avatar","群头像");
            mobile_kmob::rect(fb,0,y,ui.w,64,0,p.surface);
            mobile_kmob::text(fb,16,y,ui.w-104,64,avatar_label,15,400,p.strong,if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT },true,rtl,true);
            mobile_theme::draw_group_avatar(fb,p,st,ui,if rtl { 38 } else { ui.w-86 },y+8,48,st.active_target[..],st.active_title[..]);
            mobile_theme::draw_chevron_small(fb,if rtl { 18 } else { ui.w-18 },y+32,p.faint,rtl);
            if ui.portrait.seq == 0 {
                mobile_kmob::add_hit(fb,mobile_theme::ACT_PICK_GROUP_AVATAR,0,0,y,ui.w,64,mobile_kmob::ROLE_BUTTON,"group_avatar",avatar_label);
            }
            y += 72;
            mobile_kmob::rect(fb,0,y,ui.w,108,0,p.surface);
            let busy = ui.group_edit.seq != 0;
            let name = message::tr(zh,"Name","群聊名称");
            mobile_kmob::text(fb,if rtl { ui.w-106 } else { 16 },y,90,54,name,15,400,p.strong,if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT },true,rtl,true);
            mobile_kmob::text(fb,if rtl { 38 } else { 110 },y,ui.w-148,54,st.active_title[..],14,400,p.muted,if rtl { mobile_kmob::ALIGN_LEFT } else { mobile_kmob::ALIGN_RIGHT },true,rtl,true);
            mobile_theme::draw_back_chevron(fb,if rtl { 19 } else { ui.w-19 },y+27,p.faint,!rtl);
            if !busy { mobile_kmob::add_hit(fb,mobile_theme::ACT_EDIT_GROUP_FIELD,async_net::REQ_GROUP_TITLE,0,y,ui.w,54,mobile_kmob::ROLE_BUTTON,"group_title",st.active_title[..]); }
            mobile_kmob::line(fb,16,y+53,ui.w,y+53,6,p.divider);
            y += 54;
            let mute = if busy && ui.group_edit.kind == async_net::REQ_GROUP_MUTE { message::tr(zh,"Updating…","正在更新…") }
                else if st.group_silent { message::tr(zh,"Unmute group","解除全员禁言") } else { message::tr(zh,"Mute all","全员禁言") };
            mobile_kmob::text(fb,16,y,ui.w-32,54,mute,15,400,p.strong,if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT },true,rtl,true);
            if !busy { mobile_kmob::add_hit(fb,mobile_theme::ACT_GROUP_SILENT,0,0,y,ui.w,54,mobile_kmob::ROLE_BUTTON,"group_mute",mute); }
            y += 62;
        }
        // Group Announcement & My Group Nickname
        mobile_kmob::rect(fb, 0, y, ui.w, 108, 0, p.surface);
        for row in 2 {
            let ry = if row == 0 { y } else { y+54 };
            let notice = row == 0;
            let label = if notice { message::tr(zh,"Notice","群公告") } else { message::tr(zh,"My Alias","我在本群的昵称") };
            let kind = if notice { async_net::REQ_GROUP_NOTICE } else { async_net::REQ_GROUP_ALIAS };
            let saved = mobile_group_edit::saved(st,kind);
            let item = if saved.len > 0 { saved } else if notice { message::tr(zh,"None","未设置") } else { st.session.nickname[..] };
            mobile_kmob::text(fb,if rtl { ui.w-134 } else { 16 },ry,118,54,label,15,400,p.strong,if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT },true,rtl,true);
            mobile_kmob::text(fb,if rtl { 38 } else { 140 },ry,ui.w-178,54,item,14,400,p.muted,if rtl { mobile_kmob::ALIGN_LEFT } else { mobile_kmob::ALIGN_RIGHT },true,rtl,true);
            mobile_theme::draw_back_chevron(fb,if rtl { 19 } else { ui.w-19 },ry+27,p.faint,!rtl);
            mobile_kmob::add_hit(fb,mobile_theme::ACT_EDIT_GROUP_FIELD,kind,0,ry,ui.w,54,mobile_kmob::ROLE_BUTTON,if notice { "grp_ann" } else { "grp_nk" },item);
        }
        mobile_kmob::line(fb,16,y+53,ui.w,y+53,6,p.divider);
        y += 116;
    } else {
        mobile_kmob::rect(fb, 0, y, ui.w, 92, 0, p.surface);
        let pt = chat_state::resolve_conv_title(st, st.active_target[..], 1, st.active_title[..]);
        mobile_theme::draw_avatar(fb, p, st, ui, 22, y + 14, 48, st.active_target[..], pt, false);
        mobile_kmob::text(fb, 12, y + 66, 68, 16, pt, 11, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_PROFILE, -1, 14, y + 10, 64, 74, mobile_kmob::ROLE_BUTTON, "ci_peer", pt);
        // '+' upgrade 1:1 to group
        mobile_kmob::rect(fb, 92, y + 14, 48, 48, 8, p.tonal, p.divider, 1);
        mobile_kmob::line(fb, 109, y + 38, 123, y + 38, 16, p.muted);
        mobile_kmob::line(fb, 116, y + 31, 116, y + 45, 16, p.muted);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_CREATE_GRP, 0, 90, y + 10, 52, 64, mobile_kmob::ROLE_BUTTON, "ci_plus", "Group");
        y += 100;
    }

    // Search History + Pin + Mute
    mobile_kmob::rect(fb, 0, y, ui.w, 162, 0, p.surface);
    mobile_kmob::text(fb, 16, y, ui.w - 48, 54, message::tr(zh, "Search Chat History", "查找聊天记录"), 16, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    mobile_theme::draw_chevron_small(fb, ui.w - 20, y + 27, p.faint, false);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_SEARCH, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "ci_srch", "Search");
    mobile_kmob::line(fb, 16, y + 53, ui.w, y + 53, 6, p.divider);

    let pinned = chat_state::active_conv_pinned(st);
    mobile_kmob::text(fb, 16, y + 54, ui.w - 84, 54, message::tr(zh, "Pin to Top", "置顶聊天"), 16, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    draw_toggle_pill(fb, p, ui, mobile_motion::TOG_CONV_PIN, ui.w - 60, y + 69, pinned);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_GRP_PIN_TOGGLE, 0, 0, y + 54, ui.w, 54, mobile_kmob::ROLE_BUTTON, "ci_pin", "Pin");
    mobile_kmob::line(fb, 16, y + 107, ui.w, y + 107, 6, p.divider);

    let muted = chat_state::active_conv_muted(st);
    mobile_kmob::text(fb, 16, y + 108, ui.w - 84, 54, message::tr(zh, "Mute Notifications", "消息免打扰"), 16, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    draw_toggle_pill(fb, p, ui, mobile_motion::TOG_CONV_MUTE, ui.w - 60, y + 123, muted);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_GRP_MUTE_TOGGLE, 0, 0, y + 108, ui.w, 54, mobile_kmob::ROLE_BUTTON, "ci_mute", "Mute");
    y += 170;

    // Clear History & Leave Group
    mobile_kmob::rect(fb, 0, y, ui.w, if is_grp { 108 } else { 54 }, 0, p.surface);
    let cl_l = message::tr(zh, "Clear Chat History", "清空聊天记录");
    mobile_kmob::text(fb, 0, y, ui.w, 54, cl_l, 16, 400, p.danger, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_GRP_CLEAR_HIST, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "ci_clear", cl_l);
    if is_grp {
        mobile_kmob::line(fb, 16, y + 53, ui.w, y + 53, 6, p.divider);
        let ql = if st.group_role == 2 { message::tr(zh,"Dissolve group","解散群聊") } else { message::tr(zh, "Leave Group", "退出群聊") };
        mobile_kmob::text(fb, 0, y + 54, ui.w, 54, ql, 16, 500, p.danger, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, if st.group_role == 2 { mobile_theme::ACT_DISSOLVE } else { mobile_theme::ACT_GRP_QUIT }, 0, 0, y + 54, ui.w, 54, mobile_kmob::ROLE_BUTTON, "ci_quit", ql);
    }
    let excess = y + ui.list_scroll_y + (if is_grp { 120 } else { 66 }) - y0 - view_h;
    ui.list_scroll_max = if excess > 0 { excess } else { 0 };
    fb.hit_top = boundary;
    mobile_kmob::clip_pop(fb);
}

// =========================================================================
// 6. Forward Recipient Picker & Merged-Forward History Viewer
// =========================================================================

fn render_forward_pick_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                              st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    var y = mobile_theme::draw_nav_header(fb, p, ui, if ui.forward_is_merge { message::tr(zh, "Merge Forward To", "合并转发给") } else if ui.forward_each { message::tr(zh,"Forward individually","逐条转发给") } else { message::tr(zh, "Forward To", "选择转发对象") }, rtl);
    y += 10;

    let boundary = fb.hit_top;
    fb.hit_top = y;
    mobile_kmob::clip_push(fb, 0, y, ui.w, ui.h - y);
    let excess = y + (st.recipients.len as! i32) * 58 + ui.safe_bottom + 12 - ui.h;
    ui.list_scroll_max = if excess > 0 { excess } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);
    y -= ui.list_scroll_y;
    for i in st.recipients.len {
        if y + 58 <= fb.hit_top { y += 58; continue; }
        if y >= ui.h { break; }
        let c = st.recipients[i];
        let nm = if c.title.len > 0 { c.title[..] } else { c.target_id[..] };
        mobile_kmob::rect(fb, 0, y, ui.w, 58, 0, p.surface);
        mobile_theme::draw_avatar(fb, p, st, ui, 16, y + 9, 40, c.target_id[..], nm, c.channel_type == 2);
        mobile_kmob::text(fb, 68, y, ui.w - 84, 58, nm, 16, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_kmob::line(fb, 68, y + 57, ui.w, y + 57, 6, p.divider);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_FWD_PICK_TARGET, i as! i32, 0, y, ui.w, 58, mobile_kmob::ROLE_BUTTON, "fwd_t", nm);
        y += 58;
    }
    fb.hit_top = boundary;
    mobile_kmob::clip_pop(fb);
}

fn render_merged_view_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                             st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    var y = mobile_theme::draw_nav_header(fb, p, ui, message::tr(zh, "Chat History", "聊天记录"), rtl);
    y += 8;
    if st.merged_msgs.len == 0 {
        mobile_kmob::text(fb, 24, y + 60, ui.w - 48, 24, message::tr(zh, "Loading merged history…", "正在加载聊天记录…"), 14, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        return;
    }
    for i in st.merged_msgs.len {
        let m = st.merged_msgs[i];
        let sn = chat_state::resolve_user_name(st, m.sender_id[..], m.sender_name[..], m.channel_type == 2);
        mobile_kmob::rect(fb, 0, y, ui.w, 64, 0, p.surface);
        mobile_theme::draw_avatar(fb, p, st, ui, 16, y + 12, 38, m.sender_id[..], sn, false);
        mobile_kmob::text(fb, 64, y + 10, ui.w - 80, 18, sn, 13, 600, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_kmob::text(fb, 64, y + 30, ui.w - 80, 22, m.text[..], 15, 400, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        mobile_kmob::line(fb, 64, y + 63, ui.w, y + 63, 6, p.divider);
        y += 64;
    }
}

// =========================================================================
// 7. Favorites Hub, Active Sessions, QR Card & Blocked Users
// =========================================================================

fn render_favorites_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                           st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    var y = mobile_theme::draw_nav_header(fb, p, ui, message::tr(zh, "Favorites", "我的收藏"), rtl);
    y += 10;
    if st.favorites.len == 0 {
        mobile_kmob::text(fb, 24, y + 80, ui.w - 48, 24, message::tr(zh, "No favorites yet · Long-press any message to save", "暂无收藏 · 长按任意消息即可收藏"), 14, 400, p.muted, mobile_kmob::ALIGN_CENTER, false, rtl, true);
        return;
    }
    let boundary = fb.hit_top;
    fb.hit_top = y;
    mobile_kmob::clip_push(fb, 0, y, ui.w, ui.h - y);
    let excess = y + (st.favorites.len as! i32) * 88 + ui.safe_bottom + 12 - ui.h;
    ui.list_scroll_max = if excess > 0 { excess } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);
    y -= ui.list_scroll_y;
    for i in st.favorites.len {
        if y + 88 <= fb.hit_top { y += 88; continue; }
        if y >= ui.h { break; }
        let fv = st.favorites[i];
        var preview: u8[>..] = [];
        message::parse_message_preview(fv.msg.msg_type[..], fv.msg.msg_content[..], preview, zh);
        mobile_kmob::rect(fb, 12, y, ui.w - 24, 78, 12, p.surface);
        mobile_kmob::text(fb, 26, y + 12, ui.w - 52, 24, if preview.len > 0 { preview[..] } else { "[Message]" }, 15, 500, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
        let fav_fb = if fv.msg.sender_name.len > 0 { fv.msg.sender_name[..] } else if fv.msg.target_name.len > 0 { fv.msg.target_name[..] } else { "KChat" };
        let sender = chat_state::resolve_user_name(st, fv.msg.sender_id[..], fav_fb, false);
        mobile_kmob::text(fb, 26, y + 44, ui.w - 228, 20, sender, 12, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, rtl, true);

        mobile_kmob::add_hit(fb, mobile_theme::ACT_FAV_JUMP, i as! i32, 12, y, ui.w - 24, 38, mobile_kmob::ROLE_BUTTON, "fav_jump", preview[..]);
        let forward = message::tr(zh, "Forward", "转发");
        mobile_kmob::text(fb, ui.w - 206, y + 38, 66, 32, forward, 12, 500, p.link, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_FAV_FORWARD, i as! i32, ui.w - 206, y + 36, 66, 40, mobile_kmob::ROLE_BUTTON, "fav_forward", forward);
        let cp_l = message::tr(zh, "Copy", "复制");
        mobile_kmob::rect(fb, ui.w - 134, y + 42, 52, 24, 6, p.tonal);
        mobile_kmob::text(fb, ui.w - 134, y + 42, 52, 24, cp_l, 12, 500, p.ink, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_FAV_COPY, i as! i32, ui.w - 138, y + 38, 60, 32, mobile_kmob::ROLE_BUTTON, "fav_cp", cp_l);

        let dl_l = message::tr(zh, "Delete", "删除");
        mobile_kmob::rect(fb, ui.w - 76, y + 42, 52, 24, 6, p.danger_bg);
        mobile_kmob::text(fb, ui.w - 76, y + 42, 52, 24, dl_l, 12, 500, p.danger, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_FAV_DELETE, i as! i32, ui.w - 80, y + 38, 60, 32, mobile_kmob::ROLE_BUTTON, "fav_dl", dl_l);
        y += 88;
    }
    fb.hit_top = boundary;
    mobile_kmob::clip_pop(fb);
}

fn render_sessions_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                          st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    var y = mobile_theme::draw_nav_header(fb, p, ui, message::tr(zh, "Active Devices", "登录设备管理"), rtl);
    if st.demo {
        mobile_kmob::text(fb,16,y,ui.w-32,66,message::tr(zh,"Offline preview","离线预览会话"),15,500,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        return;
    }
    let busy = ui.devices.seq > 0;
    let ready = mobile_devices::ready(ui.devices,st);
    if !busy {
        let rx = if rtl { 0 } else { ui.w-60 };
        let refresh = message::tr(zh,"Refresh","刷新");
        mobile_kmob::text(fb,rx,y-48,60,48,refresh,14,500,p.link,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_REFRESH_DEVICES,0,rx,y-48,60,48,mobile_kmob::ROLE_BUTTON,"ses_refresh",refresh);
    }
    let status = if busy && ui.devices.current_id.len > 0 { message::tr(zh,"Signing out…","正在下线…") }
        else if busy { message::tr(zh,"Loading devices…","正在加载设备…") }
        else if ui.devices.unconfirmed { message::tr(zh,"Sign-out unconfirmed. Refresh to check.","未能确认下线结果，请刷新核对") }
        else if !ready { message::tr(zh,"Cannot load devices. Tap Refresh.","设备加载失败，请点刷新重试") }
        else if ui.devices.completed { message::tr(zh,"Signed out","已下线") }
        else { "" };
    if status.len > 0 {
        mobile_kmob::text(fb,8,y,ui.w-16,44,status,13,500,if busy { p.muted } else if ui.devices.completed { p.green } else { p.danger },mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_NONE,0,8,y,ui.w-16,44,mobile_kmob::ROLE_LABEL,"ses_status",status);
        y += 44;
    } else { y += 12; }
    if !ready {
        ui.list_scroll_max = 0;
        ui.list_scroll_y = 0;
        return;
    }
    let boundary = fb.hit_top;
    fb.hit_top = y;
    mobile_kmob::clip_push(fb,0,y,ui.w,ui.h-y);
    let excess = y + (st.sessions.len as! i32)*72 + ui.safe_bottom + 78 - ui.h;
    ui.list_scroll_max = if excess > 0 { excess } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y,ui.list_scroll_max);
    y -= ui.list_scroll_y;
    let align = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    let tx: i32 = if rtl { 84 } else { 54 };
    for i in st.sessions.len {
        if y + 72 <= fb.hit_top { y += 72; continue; }
        if y >= ui.h { break; }
        let s = st.sessions[i];
        mobile_kmob::rect(fb,0,y,ui.w,72,0,p.surface);
        mobile_theme::draw_devices_icon(fb,if rtl { ui.w-28 } else { 28 },y+36,if s.is_current { p.primary_fg } else { p.muted });
        let lbl = if s.label.len > 0 { s.label[..] } else if s.device_id.len > 0 { s.device_id[..] } else { "KChat" };
        var sub: u8[>..] = [];
        if s.is_current { sub.append(message::tr(zh,"Current device","当前设备")); }
        else if s.last_active_ms > 0 {
            var stamp: u8[>..] = [];
            chat_state::format_chat_time(s.last_active_ms,ui.now_ms,zh,true,stamp);
            format(sub,message::tr(zh,"Last active · ","最近活跃 · "),stamp[..]);
        } else { sub.append(s.platform[..]); }
        mobile_kmob::text(fb,tx,y+12,ui.w-138,24,lbl,15,500,p.strong,align,true,rtl,true);
        mobile_kmob::text(fb,tx,y+38,ui.w-138,20,sub[..],12,400,if s.is_current { p.green } else { p.muted },align,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_NONE,0,tx,y,ui.w-138,72,mobile_kmob::ROLE_LABEL,if s.is_current { "ses_current" } else { "ses_other" },lbl);
        if !s.is_current {
            let rv = message::tr(zh,"Sign out","下线");
            let x = if rtl { 10 } else { ui.w-78 };
            mobile_kmob::rect(fb,x,y+18,68,36,8,p.danger_bg);
            mobile_kmob::text(fb,x,y+18,68,36,rv,13,600,p.danger,mobile_kmob::ALIGN_CENTER,true,rtl,true);
            mobile_kmob::add_hit(fb,mobile_theme::ACT_REVOKE_SESSION,i as! i32,x,y+12,68,48,mobile_kmob::ROLE_BUTTON,"ses_rv",rv);
        }
        mobile_kmob::line(fb,16,y+71,ui.w-16,y+71,6,p.divider);
        y += 72;
    }
    if st.sessions.len > 1 && y+12 < ui.h {
        y += 12;
        mobile_kmob::rect(fb,0,y,ui.w,54,0,p.surface);
        let rva = message::tr(zh,"Sign out all other devices","下线其他全部设备");
        mobile_kmob::text(fb,0,y,ui.w,54,rva,15,500,p.danger,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_REVOKE_SESSION,-1,0,y,ui.w,54,mobile_kmob::ROLE_BUTTON,"ses_rva",rva);
    }
    fb.hit_top = boundary;
    mobile_kmob::clip_pop(fb);
}

fn render_qr_card_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                         st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    let y0 = mobile_theme::draw_nav_header(fb, p, ui, message::tr(zh, "My QR Code", "我的二维码"), rtl);

    let cw = ui.w - 48;
    let cy = y0 + 36;
    mobile_kmob::shadow(fb, 26, cy + 4, cw - 4, 386, 16, 16, p.bubble_shadow);
    mobile_kmob::rect(fb, 24, cy, cw, 390, 16, p.surface);

    let my_name = if st.session.nickname.len > 0 { st.session.nickname[..] } else { st.session.user_id[..] };
    mobile_theme::draw_avatar(fb, p, st, ui, 44, cy + 22, 54, st.session.user_id[..], my_name, false);
    mobile_kmob::text(fb, 110, cy + 24, cw - 126, 26, my_name, 19, 700, p.strong, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    var ws: u8[>..] = [];
    if st.session.wallet_address.len > 0 { mobile_theme::short_wallet(st.session.wallet_address[..], ws); } else { ws.append(st.session.user_id[..]); }
    mobile_kmob::text(fb, 110, cy + 52, cw - 126, 18, ws[..], 12, 400, p.muted, mobile_kmob::ALIGN_LEFT, true, false, true);

    let qr_sz: i32 = 224;
    let qx = (ui.w - qr_sz) / 2;
    let shown = mobile_theme::draw_qr_card_matrix(fb,ui,qx,cy + 94,qr_sz,st.session.user_id[..]);
    let hint = if shown { message::tr(zh,"Scan to open my profile in KChat","扫码在 KChat 中打开我的名片") }
               else { message::tr(zh,"No QR code. Copy my wallet ID below.","无法生成二维码，请复制下方钱包地址") };
    mobile_kmob::text(fb,36,cy + (if shown { 334 } else { 196 }),cw - 24,28,hint,12,400,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);

    let cp_l = message::tr(zh, "Copy Wallet ID", "复制钱包地址");
    mobile_kmob::rect(fb, 48, cy + 412, ui.w - 96, 46, 10, p.primary);
    mobile_kmob::text(fb, 48, cy + 412, ui.w - 96, 46, cp_l, 15, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_COPY_MY_WALLET, 0, 48, cy + 412, ui.w - 96, 46, mobile_kmob::ROLE_BUTTON, "qr_copy", cp_l);
    let scan_l = message::tr(zh, "Scan", "扫一扫");
    mobile_kmob::text(fb, if rtl { 8 } else { ui.w - 84 }, ui.safe_top, 76, 48, scan_l, 14, 600, p.primary, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_QR_SCAN, 0, if rtl { 0 } else { ui.w - 88 }, ui.safe_top, 88, 48, mobile_kmob::ROLE_BUTTON, "qr_scan", scan_l);
}

fn render_qr_scan_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                         st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    let y0 = mobile_theme::draw_nav_header(fb, p, ui, message::tr(zh, "Scan", "扫一扫"), rtl);
    let box = if ui.w < ui.h { ui.w - 96 } else { ui.h - 260 };
    let bx = (ui.w - box) / 2;
    let by = y0 + 24;
    mobile_kmob::rect(fb, bx, by, box, box, 16, p.surface, p.divider, 1);
    let cam_l = message::tr(zh, "Scan with camera", "打开相机扫码");
    mobile_kmob::add_hit(fb, mobile_theme::ACT_QR_CAMERA, 0, bx, by, box, box, mobile_kmob::ROLE_BUTTON, "qr_viewfinder", cam_l);
    let hint = message::tr(zh, "Point the camera at the QR code to scan", "将相机对准二维码拍照识别");
    mobile_kmob::text(fb, 24, by + box / 2 - 16, ui.w - 48, 32, hint, 13, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    if ui.qr_login.status.len > 0 {
        mobile_kmob::text(fb, 24, by + box + 12, ui.w - 48, 24, ui.qr_login.status[..], 13, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    }
    let album = message::tr(zh, "Choose a QR image from album", "从相册选择二维码图片");
    let cam_y = ui.h - ui.safe_bottom - 134;
    let alb_y = ui.h - ui.safe_bottom - 76;
    mobile_kmob::rect(fb, 32, cam_y, ui.w - 64, 48, 10, p.primary);
    mobile_kmob::text(fb, 32, cam_y, ui.w - 64, 48, cam_l, 15, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_QR_CAMERA, 0, 32, cam_y, ui.w - 64, 48, mobile_kmob::ROLE_BUTTON, "qr_camera", cam_l);
    mobile_kmob::rect(fb, 32, alb_y, ui.w - 64, 48, 10, p.tonal);
    mobile_kmob::text(fb, 32, alb_y, ui.w - 64, 48, album, 15, 600, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_QR_ALBUM, 0, 32, alb_y, ui.w - 64, 48, mobile_kmob::ROLE_BUTTON, "qr_album", album);
}

fn render_qr_confirm_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                            st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    let y0 = mobile_theme::draw_nav_header(fb, p, ui, message::tr(zh, "Confirm login", "确认登录"), rtl);
    mobile_kmob::text(fb, 24, y0 + 24, ui.w - 48, 32, message::tr(zh, "Sign in to KChat Desktop?", "登录桌面版 KChat？"), 20, 700, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::text(fb, 24, y0 + 68, ui.w - 48, 22, ui.qr_login.device[..], 15, 500, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::text(fb, 24, y0 + 94, ui.w - 48, 20, ui.qr_login.origin[..], 13, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, false, true);
    mobile_kmob::text(fb, 24, y0 + 132, ui.w - 48, 44, ui.qr_login.verify[..], 28, 700, p.primary, mobile_kmob::ALIGN_CENTER, true, false, true);
    var left = ui.qr_login.expires_time - ui.now_ms;
    if left < 0 { left = 0; }
    var clock: u8[>..] = [];
    clock.append(message::tr(zh, "Expires in ", "剩余 "));
    format(clock, left / 1000);
    clock.append(message::tr(zh, "s", " 秒"));
    mobile_kmob::text(fb, 24, y0 + 184, ui.w - 48, 22, clock[..], 14, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::text(fb, 32, y0 + 216, ui.w - 64, 40, message::tr(zh, "You can sign this device out later from logged-in devices.", "可随时在登录设备里下线该桌面端。"), 13, 400, p.muted, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    let ok_l = message::tr(zh, "Confirm login", "确认登录");
    let no_l = message::tr(zh, "Cancel", "取消");
    mobile_kmob::rect(fb, 32, y0 + 276, ui.w - 64, 48, 10, p.primary);
    mobile_kmob::text(fb, 32, y0 + 276, ui.w - 64, 48, ok_l, 16, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    if !ui.qr_login.authorizing {
        mobile_kmob::add_hit(fb, mobile_theme::ACT_QR_CONFIRM_LOGIN, 0, 32, y0 + 276, ui.w - 64, 48, mobile_kmob::ROLE_BUTTON, "qr_ok", ok_l);
    }
    mobile_kmob::rect(fb, 32, y0 + 336, ui.w - 64, 48, 10, p.tonal);
    mobile_kmob::text(fb, 32, y0 + 336, ui.w - 64, 48, no_l, 16, 600, p.primary_fg, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_QR_CANCEL_LOGIN, 0, 32, y0 + 336, ui.w - 64, 48, mobile_kmob::ROLE_BUTTON, "qr_no", no_l);
}

fn render_blocked_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                         st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    var y = mobile_theme::draw_nav_header(fb, p, ui, message::tr(zh, "Blocked Users", "通讯录黑名单"), rtl);
    y += 10;
    let overflow = (st.blocked_users.len as! i32)*58 - (ui.h-ui.safe_bottom-y);
    ui.list_scroll_max = if overflow > 0 { overflow } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y,ui.list_scroll_max);
    if ui.blocked_failed || st.blocked_users.len == 0 {
        let status = if ui.blocked_failed { message::tr(zh,"Could not load. Tap to retry","加载失败，点击重试") }
            else if ui.blocked_loading { message::tr(zh,"Loading…","加载中…") }
            else { message::tr(zh,"No blocked users","黑名单为空") };
        mobile_kmob::text(fb,24,y+60,ui.w-48,48,status,14,400,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        if ui.blocked_failed { mobile_kmob::add_hit(fb,mobile_theme::ACT_OPEN_BLOCKED,0,24,y+60,ui.w-48,48,mobile_kmob::ROLE_BUTTON,"blk_retry",status); }
        else { mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,24,y+60,ui.w-48,48,"blk_status",status); }
        return;
    }
    let top = fb.hit_top;
    fb.hit_top = y;
    mobile_kmob::clip_push(fb,0,y,ui.w,ui.h-y,0);
    y -= ui.list_scroll_y;
    for i in st.blocked_users.len {
        if y >= ui.h { break; }
        if y+58 <= fb.hit_top { y += 58; continue; }
        let u = st.blocked_users[i];
        let nm = chat_state::resolve_user_name(st,u.user_id[..],u.nickname[..],false);
        mobile_kmob::rect(fb,0,y,ui.w,58,0,p.surface);
        mobile_theme::draw_avatar(fb,p,st,ui,if rtl { ui.w-56 } else { 16 },y+9,40,u.user_id[..],nm,false);
        mobile_kmob::text(fb,if rtl { 86 } else { 68 },y,ui.w-154,58,nm,15,400,p.strong,if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT },true,rtl,true);
        let ul = message::tr(zh,"Unblock","移出");
        let x = if rtl { 10 } else { ui.w-78 };
        mobile_kmob::rect(fb,x,y+14,68,30,6,p.tonal);
        mobile_kmob::text(fb,x,y+14,68,30,ul,12,500,p.primary_fg,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        if ui.contact_change.seq == 0 { mobile_kmob::add_hit(fb,mobile_theme::ACT_UNBLOCK_USER,i as! i32,x,y+5,68,48,mobile_kmob::ROLE_BUTTON,"unblk",ul); }
        mobile_kmob::line(fb,16,y+57,ui.w-16,y+57,6,p.divider);
        y += 58;
    }
    mobile_kmob::clip_pop(fb);
    fb.hit_top = top;
}

// =========================================================================
// 8. Clean Grouped Preferences Subpages (Aligned with Desktop Taxonomy)
// =========================================================================

fn render_settings_detail_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                                 st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);

    let sub = ui.settings_sub;
    let htitle = if sub == 1 { message::tr(zh, "Translation & Voice", "消息翻译与语音") }
        else if sub == 2 { message::tr(zh, "Notifications & Privacy", "通知与隐私") }
        else if sub == 3 { message::tr(zh, "Network & Storage", "网络与存储") }
        else { message::tr(zh, "General & Appearance", "通用与外观") };
    var y = mobile_theme::draw_nav_header(fb, p, ui, htitle, rtl);
    y += 12;

if sub == 0 {
        let top = fb.hit_top;
        let bottom = fb.hit_bottom;
        fb.hit_top = y;
        fb.hit_bottom = ui.h - ui.safe_bottom;
        let excess = y + 54 * 6 - fb.hit_bottom;
        ui.list_scroll_max = if excess > 0 { excess } else { 0 };
        ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);
        mobile_kmob::clip_push(fb, 0, y, ui.w, fb.hit_bottom - y);
        y -= ui.list_scroll_y;
        let r_right_w: i32 = if ui.w < 360 { ui.w - 134 } else { 226 };
        let r_rx: i32 = if rtl { 14 } else { ui.w - r_right_w - 14 };
        let lbl_x: i32 = if rtl { r_rx + r_right_w + 10 } else { 16 };
        let lbl_w: i32 = if rtl { ui.w - 16 - lbl_x } else { r_rx - 24 };
        let seg3 = (r_right_w - 8) / 3;
        mobile_kmob::rect(fb, 0, y, ui.w, 54 * 6, 0, p.surface);

        // Language
        mobile_kmob::text(fb, lbl_x, y, lbl_w, 54, message::tr(zh, "Language", "界面语言"), 15, 400, p.strong, al, true, rtl, true);
        let lnames: const u8[:][3] = ["中文", "EN", "فارسی"];
        let lvals: i32[3] = [message::LANG_ZH, message::LANG_EN, message::LANG_FA];
        for li in 3 {
            let bx = r_rx + (li as! i32) * (seg3 + 4);
            let act = st.lang == lvals[li];
            mobile_kmob::rect(fb, bx, y + 11, seg3, 32, 6, if act { p.primary_bg } else { p.tonal });
            mobile_kmob::text(fb, bx, y + 11, seg3, 32, lnames[li], 13, if act { 600 } else { 400 }, if act { p.primary_fg } else { p.ink }, mobile_kmob::ALIGN_CENTER, true, li == 2, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_SET_LANG_BASE + (li as! i32), li as! i32, bx, y + 7, seg3, 40, mobile_kmob::ROLE_BUTTON, "slang", lnames[li]);
        }
        mobile_kmob::line(fb, 16, y + 53, ui.w - 16, y + 53, 6, p.divider); y += 54;

        // Direction
        mobile_kmob::text(fb, lbl_x, y, lbl_w, 54, message::tr(zh, "Direction", "排版方向"), 15, 400, p.strong, al, true, rtl, true);
        let rnames: const u8[:][3] = [message::tr(zh, "Auto", "自动"), "LTR", "RTL"];
        for ri in 3 {
            let bx = r_rx + (ri as! i32) * (seg3 + 4);
            let act = st.rtl_mode == (ri as! i32);
            mobile_kmob::rect(fb, bx, y + 11, seg3, 32, 6, if act { p.primary_bg } else { p.tonal });
            mobile_kmob::text(fb, bx, y + 11, seg3, 32, rnames[ri], 13, if act { 600 } else { 400 }, if act { p.primary_fg } else { p.ink }, mobile_kmob::ALIGN_CENTER, true, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_SET_RTL_BASE + (ri as! i32), ri as! i32, bx, y + 7, seg3, 40, mobile_kmob::ROLE_BUTTON, "srtl", rnames[ri]);
        }
        mobile_kmob::line(fb, 16, y + 53, ui.w - 16, y + 53, 6, p.divider); y += 54;

        // Theme Mode
        mobile_kmob::text(fb, lbl_x, y, lbl_w, 54, message::tr(zh, "Theme", "深浅模式"), 15, 400, p.strong, al, true, rtl, true);
        let tnames: const u8[:][3] = [message::tr(zh, "Auto", "跟随系统"), message::tr(zh, "Dark", "深色"), message::tr(zh, "Light", "浅色")];
        for ti in 3 {
            let bx = r_rx + (ti as! i32) * (seg3 + 4);
            let act = st.theme_mode == (ti as! i32);
            mobile_kmob::rect(fb, bx, y + 11, seg3, 32, 6, if act { p.primary_bg } else { p.tonal });
            mobile_kmob::text(fb, bx, y + 11, seg3, 32, tnames[ti], 12, if act { 600 } else { 400 }, if act { p.primary_fg } else { p.ink }, mobile_kmob::ALIGN_CENTER, true, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_SET_THEME_BASE + (ti as! i32), ti as! i32, bx, y + 7, seg3, 40, mobile_kmob::ROLE_BUTTON, "sthm", tnames[ti]);
        }
        mobile_kmob::line(fb, 16, y + 53, ui.w - 16, y + 53, 6, p.divider); y += 54;

        // Font Size
        mobile_kmob::text(fb, lbl_x, y, lbl_w, 54, message::tr(zh, "Font Size", "字体大小"), 15, 400, p.strong, al, true, rtl, true);
        let fnames: const u8[:][3] = [message::tr(zh, "Small", "小"), message::tr(zh, "Standard", "标准"), message::tr(zh, "Large", "大")];
        for fi in 3 {
            let bx = r_rx + (fi as! i32) * (seg3 + 4);
            let act = st.font_size_level == (fi as! i32);
            mobile_kmob::rect(fb, bx, y + 11, seg3, 32, 6, if act { p.primary_bg } else { p.tonal });
            mobile_kmob::text(fb, bx, y + 11, seg3, 32, fnames[fi], 13, if act { 600 } else { 400 }, if act { p.primary_fg } else { p.ink }, mobile_kmob::ALIGN_CENTER, true, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_SET_FONT_BASE + (fi as! i32), fi as! i32, bx, y + 7, seg3, 40, mobile_kmob::ROLE_BUTTON, "sfont", fnames[fi]);
        }
        for i in 2 {
            y += 54;
            mobile_kmob::line(fb, 16, y - 1, ui.w - 16, y - 1, 6, p.divider);
            let on = if i == 0 { st.compact_density } else { st.reduced_motion };
            let label = if i == 0 { message::tr(zh, "Compact density", "紧凑消息间距") } else { message::tr(zh, "Reduce motion", "减少动效") };
            let act = if i == 0 { mobile_theme::ACT_COMPACT_DENSITY } else { mobile_theme::ACT_REDUCE_MOTION };
            let id = if i == 0 { if on { "compact_on" } else { "compact_off" } } else if on { "reduce_on" } else { "reduce_off" };
            mobile_kmob::text(fb, if rtl { 76 } else { 16 }, y, ui.w - 92, 54, label, 15, 400, p.strong, al, true, rtl, true);
            draw_toggle_pill(fb, p, ui, -1, if rtl { 16 } else { ui.w - 60 }, y + 15, on);
            mobile_kmob::add_hit(fb, act, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, id, label);
        }
        mobile_kmob::clip_pop(fb);
        fb.hit_top = top;
        fb.hit_bottom = bottom;
    } else if sub == 1 {
        mobile_kmob::rect(fb, 0, y, ui.w, 128, 0, p.surface);
        mobile_kmob::text(fb, 16, y + 12, ui.w - 32, 20, message::tr(zh, "Zhipu GLM-4-Flash Free API Key (Optional)", "智谱免费翻译 API Key（留空使用免费内置引擎）"), 13, 500, p.muted, al, true, rtl, true);
        let fk = ui.focused_field == mobile_theme::MFLD_ZHIPU_KEY;
        mobile_kmob::rect(fb, 16, y + 40, ui.w - 102, 40, 8, p.tonal, if fk { p.primary } else { 0 }, if fk { 1 } else { 0 });
        var kbuf: u8[>..] = [];
        if st.in_zhipu_key.len > 0 { kbuf.append(st.in_zhipu_key[..]); }
        else if !fk || ui.ime_composing.len == 0 { kbuf.append(st.zhipu_api_key[..]); }
        if fk && ui.ime_composing.len > 0 { kbuf.append(ui.ime_composing[..]); }
        let kd = if kbuf.len > 0 { kbuf[..] } else { message::tr(zh, "Paste Zhipu Key…", "粘贴智谱 API Key…") };
        mobile_kmob::text(fb, 26, y + 40, ui.w - 122, 40, kd, 13, 400, if kbuf.len > 0 { p.strong } else { p.faint }, mobile_kmob::ALIGN_LEFT, true, false, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_ZHIPU_KEY, 16, y + 38, ui.w - 102, 44, mobile_kmob::ROLE_TEXT_INPUT, "zk_in", kd);
        let sk = message::tr(zh, "Save", "保存");
        mobile_kmob::rect(fb, ui.w - 78, y + 40, 62, 40, 8, p.primary);
        mobile_kmob::text(fb, ui.w - 78, y + 40, 62, 40, sk, 14, 600, p.primary_on, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_SAVE_ZHIPU_KEY, 0, ui.w - 80, y + 38, 66, 44, mobile_kmob::ROLE_BUTTON, "zk_sv", sk);
        mobile_kmob::text(fb, 16, y + 92, ui.w - 32, 24, message::tr(zh, "Supports ZH / EN / Persian instant translation", "支持中/英/波斯语消息翻译与发前实时预览"), 12, 400, p.faint, al, true, rtl, true);
        y += 136;

        let tx_s1: i32 = if rtl { 74 } else { 16 };
        let px_s1: i32 = if rtl { 16 } else { ui.w - 60 };
        mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, p.surface);
        mobile_kmob::text(fb, tx_s1, y + 5, ui.w - 90, 24, message::tr(zh, "Auto-translate dictation", "语音输入自动翻译"), 15, 400, p.strong, al, true, rtl, true);
        mobile_kmob::text(fb, tx_s1, y + 29, ui.w - 90, 20, message::tr(zh, "KASR · Mandarin on device", "KASR · 本机识别普通话"), 12, 400, p.faint, al, true, rtl, true);
        draw_toggle_pill(fb, p, ui, mobile_motion::TOG_VOICE_TR, px_s1, y + 15, st.voice_auto_translate);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_TOGGLE_VOICE_TR, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "vtr_tog", "VoiceTranslate");
    } else if sub == 2 {
        let tx_s2: i32 = if rtl { 74 } else { 16 };
        let px_s2: i32 = if rtl { 16 } else { ui.w - 60 };
        let ch_s2: i32 = if rtl { 20 } else { ui.w - 20 };
        mobile_kmob::rect(fb, 0, y, ui.w, if ui.push.available { 324 } else { 270 }, 0, p.surface);
        mobile_kmob::text(fb, tx_s2, y, ui.w - 90, 54, message::tr(zh, "Notification Sound", "新消息提示音"), 15, 400, p.strong, al, true, rtl, true);
        draw_toggle_pill(fb, p, ui, mobile_motion::TOG_NOTIFY_SND, px_s2, y + 15, st.notify_sound);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_TOGGLE_NOTIFY_SND, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "nsnd", "Sound");
        mobile_kmob::line(fb, 16, y + 53, ui.w - 16, y + 53, 6, p.divider); y += 54;

        mobile_kmob::text(fb, tx_s2, y, ui.w - 90, 54, message::tr(zh, "Do Not Disturb", "免打扰模式"), 15, 400, p.strong, al, true, rtl, true);
        draw_toggle_pill(fb, p, ui, mobile_motion::TOG_NOTIFY_DND, px_s2, y + 15, st.notify_dnd);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_TOGGLE_NOTIFY_DND, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "ndnd", "DND");
        mobile_kmob::line(fb, 16, y + 53, ui.w - 16, y + 53, 6, p.divider); y += 54;

        mobile_kmob::text(fb, tx_s2, y, ui.w - 90, 54, message::tr(zh, "Show Message Preview", "通知显示消息摘要"), 15, 400, p.strong, al, true, rtl, true);
        draw_toggle_pill(fb, p, ui, mobile_motion::TOG_NOTIFY_PRV, px_s2, y + 15, st.notify_preview);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_TOGGLE_NOTIFY_PRV, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "nprv", "Preview");
        mobile_kmob::line(fb, 16, y + 53, ui.w - 16, y + 53, 6, p.divider); y += 54;

        let mention = message::tr(zh,"Groups: mentions only","群聊仅在 @我时通知");
        mobile_kmob::text(fb,tx_s2,y,ui.w-90,54,mention,15,400,p.strong,al,true,rtl,true);
        draw_toggle_pill(fb,p,ui,-1,px_s2,y+15,st.notify_mention_only);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_MENTION_ONLY,0,0,y,ui.w,54,mobile_kmob::ROLE_BUTTON,"mentions_only",mention);
        mobile_kmob::line(fb, 16, y + 53, ui.w - 16, y + 53, 6, p.divider);
        y += 54;
        mobile_kmob::text(fb, tx_s2, y, ui.w - 90, 54, message::tr(zh, "System Notification Permission", "请求系统通知权限"), 15, 400, p.strong, al, true, rtl, true);
        mobile_theme::draw_chevron_small(fb, ch_s2, y + 27, p.faint, false);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_NOTIFY_PERM, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "nperm", "Perm");
        if ui.push.available {
            y += 54;
            mobile_kmob::line(fb, 16, y, ui.w - 16, y, 6, p.divider);
            let label = message::tr(zh, "Offline notifications (FCM)", "离线通知（FCM）");
            let detail = if !ui.push.enabled { message::tr(zh, "Share this device’s push token", "开启后向当前服务注册设备推送令牌") }
                else if st.notify_dnd { message::tr(zh, "Paused during Do Not Disturb", "免打扰期间已暂停") }
                else if ui.push.bound { message::tr(zh, "Enabled · message content hidden", "已启用，不显示消息正文") }
                else if ui.push.status[..] == "denied" { message::tr(zh,"Allow notifications in system settings", "请在系统设置中允许通知") }
                else if ui.push.status[..] == "unavailable" { message::tr(zh,"Unavailable on this device", "当前设备不支持离线推送") }
                else if ui.push.status[..] == "error" { message::tr(zh,"Unavailable · retrying", "暂不可用，正在重试") }
                else { message::tr(zh, "Connecting…", "连接中…") };
            mobile_kmob::text(fb,tx_s2,y+3,ui.w-90,26,label,15,400,p.strong,al,true,rtl,true);
            mobile_kmob::text(fb,tx_s2,y+28,ui.w-90,22,detail,11,400,p.faint,al,true,rtl,true);
            draw_toggle_pill(fb,p,ui,-1,px_s2,y+15,ui.push.enabled);
            mobile_kmob::add_hit(fb,mobile_theme::ACT_OFFLINE_PUSH,0,0,y,ui.w,54,mobile_kmob::ROLE_BUTTON,"offline_push",label);
        }
        y += 62;

        mobile_kmob::rect(fb, 0, y, ui.w, 54, 0, p.surface);
        mobile_kmob::text(fb, if rtl { 48 } else { 16 }, y, ui.w - 64, 54, message::tr(zh, "Blocked Users", "通讯录黑名单"), 15, 400, p.strong, al, true, rtl, true);
        mobile_theme::draw_chevron_small(fb, ch_s2, y + 27, p.faint, false);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_BLOCKED, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "nblk", "Blocked");
    } else {
        let ch_s3: i32 = if rtl { 20 } else { ui.w - 20 };
        mobile_kmob::rect(fb, 0, y, ui.w, 108, 0, p.surface);
        mobile_kmob::text(fb, if rtl { 48 } else { 16 }, y, ui.w - 64, 54, message::tr(zh, "Server settings", "服务器设置"), 15, 400, p.strong, al, true, rtl, true);
        mobile_theme::draw_chevron_small(fb, ch_s3, y + 27, p.faint, false);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_SERVER_CFG, 0, 0, y, ui.w, 54, mobile_kmob::ROLE_BUTTON, "nsrv", "Server");
        mobile_kmob::line(fb, 16, y + 53, ui.w - 16, y + 53, 6, p.divider);

        mobile_kmob::text(fb, if rtl { 48 } else { 16 }, y + 54, ui.w - 64, 54, message::tr(zh, "Clear Image & Media Cache", "清理本地图片与媒体缓存"), 15, 400, p.danger, al, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_CLEAR_CACHE, 0, 0, y + 54, ui.w, 54, mobile_kmob::ROLE_BUTTON, "nclr", "ClearCache");
    }
}

// =========================================================================
// 9. Full-Screen Multi-Photo Gallery Viewer (Zero AI Bloat!)
// =========================================================================

fn render_image_viewer(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                       st: const chat_state::KChatState&, ui: const mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let drag_y = if ui.motion.viewer_drag_y > 0 { ui.motion.viewer_drag_y } else { 0 };
    let dr_m = mobile_motion::clamp_milli((drag_y * 1000) / 360);
    let bg_a = mobile_motion::scale_alpha_u8(255, 1000 - (dr_m * 75) / 100);
    let bar_a = mobile_motion::scale_alpha_u8(255, 1000 - (if dr_m * 2 > 1000 { 1000 } else { dr_m * 2 }));
    let img_sc = 1000 - (dr_m * 320) / 1000;

    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, bg_a as! u32));
    if ui.viewer_msg_idx >= 0 && ui.viewer_msg_idx < (st.messages.len as! i32) {
        let m = st.messages[ui.viewer_msg_idx];
        let slot_i = mobile_nav::lru_find(ui.img_lru, m.msg_id[..]);
        if !m.is_recalled && m.msg_id[..] == ui.viewer_mid[..] && slot_i >= 0 && ui.img_lru.slots[slot_i].ready && ui.img_lru.slots[slot_i].image_id > 0 {
            let sw = (ui.w * ui.viewer_scale_m) / 1000;
            let sh = ((ui.h - 140) * ui.viewer_scale_m) / 1000;
            if drag_y > 0 {
                mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
                mobile_kmob::layer_translate(fb, 0, drag_y);
                mobile_kmob::layer_scale_pivot(fb, ui.w / 2, ui.h / 2, img_sc);
                mobile_kmob::image(fb, (ui.w - sw) / 2, (ui.h - sh) / 2, sw, sh, 0, ui.img_lru.slots[slot_i].image_id, mobile_kmob::FIT_CONTAIN,ui.viewer_turns);
                mobile_kmob::layer_end(fb);
            } else {
                mobile_kmob::image(fb, (ui.w - sw) / 2, (ui.h - sh) / 2, sw, sh, 0, ui.img_lru.slots[slot_i].image_id, mobile_kmob::FIT_CONTAIN,ui.viewer_turns);
            }
        }
    }
    if bar_a > 0 {
        let by: i32 = ui.safe_top + 10;
        let bar_y = ui.h - ui.safe_bottom - 56;
        mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, bar_a);
        mobile_kmob::rect(fb, 16, by, 68, 34, 17, mobile_kmob::rgba(0xffffff, 40));
        mobile_kmob::text(fb, 16, by, 68, 34, message::tr(zh, "Close", "关闭"), 14, 500, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, st.rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_BACK, 0, 12, by - 4, 76, 42, mobile_kmob::ROLE_BUTTON, "viewer_close", "Close");

        for i in 2 {
            let cx = ui.w-82+(i as! i32)*50;
            let dir: i32 = if i == 0 { -1 } else { 1 };
            let label = if i == 0 { message::tr(zh,"Previous","上一张") } else { message::tr(zh,"Next","下一张") };
            mobile_kmob::rect(fb,cx-17,by,34,34,17,mobile_kmob::rgba(0xffffff,40));
            mobile_kmob::line(fb,cx-3*dir,by+10,cx+4*dir,by+17,20,0xffffffff);
            mobile_kmob::line(fb,cx-3*dir,by+24,cx+4*dir,by+17,20,0xffffffff);
            mobile_kmob::add_hit(fb,if i == 0 { mobile_theme::ACT_VIEWER_PREV } else { mobile_theme::ACT_VIEWER_NEXT },
                0,cx-24,by-7,48,48,mobile_kmob::ROLE_BUTTON,"vbtn",label);
        }
        let cell = (ui.w-24)/4;
        let labels: const u8[:][4] = [message::tr(zh,"Rotate","旋转"),message::tr(zh,"Copy","复制"),
            message::tr(zh,"Save","保存"),message::tr(zh,"Share","分享")];
        let actions: i32[4] = [mobile_theme::ACT_VIEWER_ROTATE,mobile_theme::ACT_VIEWER_COPY,
            mobile_theme::ACT_VIEWER_SAVE,mobile_theme::ACT_VIEWER_SHARE];
        mobile_kmob::rect(fb,12,bar_y-8,cell*4,60,18,0x242424ff);
        for i in 4 {
            let x = 12+(i as! i32)*cell;
            let cx = x+cell/2;
            let cy = bar_y+10;
            if i == 0 { mobile_theme::draw_refresh_icon(fb,cx,cy,0xffffffff); }
            else if i == 2 {
                mobile_kmob::line(fb,cx,cy-10,cx,cy+4,18,0xffffffff);
                mobile_kmob::line(fb,cx-6,cy-2,cx,cy+4,18,0xffffffff);
                mobile_kmob::line(fb,cx+6,cy-2,cx,cy+4,18,0xffffffff);
                mobile_kmob::line(fb,cx-9,cy+9,cx+9,cy+9,18,0xffffffff);
            } else {
                mobile_theme::draw_message_icon(fb,if i == 1 { mobile_theme::ACT_MSG_COPY } else { mobile_theme::ACT_MSG_FORWARD },
                    cx,cy,0xffffffff,0x242424ff);
            }
            mobile_kmob::text(fb,x,bar_y+23,cell,24,labels[i],12,500,0xffffffff,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
            mobile_kmob::add_hit(fb,actions[i],0,x,bar_y-8,cell,60,mobile_kmob::ROLE_BUTTON,"vbtn",labels[i]);
        }
        mobile_kmob::layer_end(fb);
    }
    let _ = p;
}

fn member_label(a: i32, zh: bool, pick: const mobile_members::Selection&) -> const u8[:] {
    if a == mobile_theme::ACT_ADMIN {
        return if pick.role == 1 { message::tr(zh,"Remove admin","取消管理员") } else { message::tr(zh,"Make admin","设为管理员") };
    }
    if a == mobile_theme::ACT_MEMBER_MUTE {
        return if pick.muted { message::tr(zh,"Unmute","解除禁言") } else { message::tr(zh,"Mute for 10 min","禁言10分钟") };
    }
    if a == mobile_theme::ACT_TRANSFER { return message::tr(zh,"Transfer ownership","转让群主"); }
    if a == mobile_theme::ACT_KICK { return message::tr(zh,"Remove member","移出群聊"); }
    return message::tr(zh,"Cancel","取消");
}

fn render_member_menu(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                      st: const chat_state::KChatState&, ui: const mobile_theme::MobileUiState&) {
    let pick = ui.member_change;
    let actions: i32[5] = [mobile_theme::ACT_MEMBER_MUTE,mobile_theme::ACT_ADMIN,mobile_theme::ACT_TRANSFER,
        mobile_theme::ACT_KICK,mobile_theme::ACT_DISMISS_CONFIRM];
    let n: i32 = if pick.actor_role == 2 { 5 } else { 3 };
    let available = ui.h-ui.safe_bottom-ui.safe_top;
    let h = if available >= 64+n*54 { 54 } else { (available-64)/n };
    var y = ui.h-ui.safe_bottom-h*n-8;
    mobile_kmob::rect(fb,0,0,ui.w,ui.h,0,mobile_kmob::rgba(0x000000,100));
    mobile_kmob::add_hit(fb,mobile_theme::ACT_DISMISS_CONFIRM,0,0,0,ui.w,ui.h);
    mobile_kmob::rect_asym(fb,0,y-56,ui.w,ui.h-y+56,16,16,0,0,p.surface);
    mobile_kmob::text(fb,16,y-52,ui.w-32,26,pick.name[..],16,600,p.strong,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
    mobile_kmob::text(fb,16,y-26,ui.w-32,22,pick.uid[..],12,400,p.muted,mobile_kmob::ALIGN_CENTER,true,false,true);
    for i in n {
        let a = actions[if n == 3 && i > 0 { i+2 } else { i }];
        let cancel = a == mobile_theme::ACT_DISMISS_CONFIRM;
        let label = member_label(a,st.zh,pick);
        if cancel { mobile_kmob::rect(fb,0,y,ui.w,8,0,p.bg); y += 8; }
        else { mobile_kmob::rect(fb,16,y,ui.w-32,1,0,p.bg); }
        let color = if a == mobile_theme::ACT_KICK || a == mobile_theme::ACT_TRANSFER { p.danger } else { p.strong };
        mobile_kmob::text(fb,16,y,ui.w-32,h,label,16,500,color,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
        mobile_kmob::add_hit(fb,a,0,0,y,ui.w,h,mobile_kmob::ROLE_BUTTON,if cancel { "cancel" } else { "manage" },label);
        y += h;
    }
}

fn render_confirmation(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                       st: const chat_state::KChatState&, ui: const mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let a = ui.confirm_action;
    if a == mobile_theme::ACT_MEMBER_MENU { render_member_menu(fb,p,st,ui); return; }
    let portrait = a == mobile_theme::ACT_PICK_GROUP_AVATAR || a == mobile_theme::ACT_PICK_MY_AVATAR;
    if a == mobile_theme::ACT_RETRY_MSG {
        let restore = ui.delivery.can_restore;
        let title = if ui.delivery.rejected { message::tr(zh,"Send failed","发送失败") }
            else { message::tr(zh,"Pending · retries on reconnect","待发送，连接恢复后自动发送") };
        let retry = if !ui.delivery.rejected && !st.ws_connected { message::tr(zh,"Reconnect now","立即重连") }
            else { message::tr(zh,"Resend","重新发送") };
        let y = ui.h-ui.safe_bottom-120-(if restore { 56 } else { 0 });
        mobile_kmob::rect(fb,0,0,ui.w,ui.h,0,mobile_kmob::rgba(0x000000,100));
        mobile_kmob::add_hit(fb,mobile_theme::ACT_DISMISS_CONFIRM,0,0,0,ui.w,ui.h);
        mobile_kmob::rect_asym(fb,0,y-74,ui.w,ui.h-y+74,16,16,0,0,p.surface);
        mobile_kmob::text(fb,12,y-68,ui.w-24,32,title,15,600,p.strong,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
        mobile_kmob::text(fb,16,y-36,ui.w-32,28,ui.delivery.preview[..],13,400,p.muted,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
        mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,16,y-36,ui.w-32,28,"msg_failed_text",ui.delivery.preview[..]);
        mobile_kmob::rect(fb,0,y,ui.w,1,0,p.divider);
        mobile_kmob::text(fb,0,y,ui.w,56,retry,16,600,p.link,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_CONFIRM,0,0,y,ui.w,56,mobile_kmob::ROLE_BUTTON,"confirm",retry);
        if restore {
            let recover = message::tr(zh,"Restore as draft","恢复草稿");
            mobile_kmob::rect(fb,0,y+56,ui.w,1,0,p.divider);
            mobile_kmob::text(fb,0,y+56,ui.w,56,recover,16,500,p.strong,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
            mobile_kmob::add_hit(fb,mobile_theme::ACT_RESTORE_FAILED,0,0,y+56,ui.w,56,mobile_kmob::ROLE_BUTTON,"recover",recover);
        }
        let cy = ui.h-ui.safe_bottom-56;
        let cancel = message::tr(zh,"Cancel","取消");
        mobile_kmob::rect(fb,0,cy-8,ui.w,8,0,p.bg);
        mobile_kmob::text(fb,0,cy,ui.w,56,cancel,16,500,p.strong,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_DISMISS_CONFIRM,0,0,cy,ui.w,56,mobile_kmob::ROLE_BUTTON,"cancel",cancel);
        return;
    }
    let label = if a == mobile_theme::ACT_LOGOUT { message::tr(zh,"Log out","退出登录") }
        else if a == mobile_theme::ACT_CONV_DELETE { message::tr(zh,"Delete chat","删除会话") }
        else if a == mobile_theme::ACT_CONFIRM_CONTACT && ui.contact_change.kind == async_net::REQ_FRIEND_CANCEL { message::tr(zh,"Withdraw request","撤回好友申请") }
        else if a == mobile_theme::ACT_CONFIRM_CONTACT && ui.contact_change.kind == async_net::REQ_FRIEND_DECLINE { message::tr(zh,"Decline request","拒绝好友申请") }
        else if a == mobile_theme::ACT_CONFIRM_CONTACT && ui.contact_change.kind == async_net::REQ_USER_BLOCK { message::tr(zh,"Block user","加入黑名单") }
        else if a == mobile_theme::ACT_CONFIRM_CONTACT { message::tr(zh,"Delete contact","删除好友") }
        else if a == mobile_theme::ACT_REVOKE_SESSION && ui.devices.others { message::tr(zh,"Sign out all other devices","下线其他全部设备") }
        else if a == mobile_theme::ACT_REVOKE_SESSION { message::tr(zh,"Sign out this device","下线该设备") }
        else if a == mobile_theme::ACT_PICK_GROUP_AVATAR { message::tr(zh,"Set group avatar","设为群头像") }
        else if a == mobile_theme::ACT_PICK_MY_AVATAR { message::tr(zh,"Set avatar","设为头像") }
        else if a == mobile_theme::ACT_FWD_PICK_TARGET { message::tr(zh,"Send","发送") }
        else if a == mobile_theme::ACT_MSG_RECALL { message::tr(zh,"Recall message","撤回消息") }
        else if a == mobile_theme::ACT_MULTI_DELETE { message::tr(zh,"Delete selected messages","删除所选消息") }
        else if a == mobile_theme::ACT_GRP_CLEAR_HIST { message::tr(zh,"Clear chat history","清空聊天记录") }
        else if a == mobile_theme::ACT_ADMIN || a == mobile_theme::ACT_TRANSFER ||
                a == mobile_theme::ACT_MEMBER_MUTE || a == mobile_theme::ACT_KICK { member_label(a,zh,ui.member_change) }
        else if a == mobile_theme::ACT_GROUP_SILENT && ui.group_edit.draft[..] == "1" { message::tr(zh,"Mute all","全员禁言") }
        else if a == mobile_theme::ACT_GROUP_SILENT { message::tr(zh,"Unmute group","解除全员禁言") }
        else if a == mobile_theme::ACT_DISSOLVE { message::tr(zh,"Dissolve group","解散群聊") }
        else if a == mobile_theme::ACT_GRP_QUIT { message::tr(zh,"Leave group","退出群聊") }
        else if a == mobile_theme::ACT_FAV_DELETE { message::tr(zh,"Remove from favorites","取消收藏") }
        else { message::tr(zh,"Delete message","删除消息") };
    let cancel = message::tr(zh,"Cancel","取消");
    let y = ui.h - ui.safe_bottom - 122;
    let losing_files = a == mobile_theme::ACT_LOGOUT && st.draft_attachments.len > 0;
    let extra: i32 = if losing_files { 116 } else if portrait { 136 } else if a == mobile_theme::ACT_CONV_DELETE || a == mobile_theme::ACT_LOGOUT { 80 } else if ui.confirm_name.len > 0 { 44 } else { 0 };
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, 100));
    mobile_kmob::add_hit(fb, mobile_theme::ACT_DISMISS_CONFIRM, 0, 0, 0, ui.w, ui.h);
    mobile_kmob::rect_asym(fb, 0, y-extra, ui.w, ui.h-y+extra, 16,16,0,0,p.surface);
    if portrait {
        mobile_kmob::image(fb,(ui.w-112)/2,y-120,112,112,12,mobile_theme::PORTRAIT_PREVIEW);
    } else if a == mobile_theme::ACT_CONV_DELETE || a == mobile_theme::ACT_LOGOUT {
        mobile_kmob::text(fb,16,y-extra+4,ui.w-32,38,ui.confirm_name[..],16,600,p.strong,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
        if losing_files {
            let warning = message::tr(zh,"Unsent attachments will be discarded","退出后将丢弃所有会话的待发附件");
            mobile_kmob::text(fb,10,y-75,ui.w-20,35,warning,13,500,p.danger,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
            mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,10,y-75,ui.w-20,35,"logout_attachments",warning);
        }
        let note = if a == mobile_theme::ACT_LOGOUT {
            if st.demo { message::tr(zh,"Leave offline preview","退出后清除预览数据") }
            else { message::tr(zh,"Log out on this device only","仅退出当前设备，其他设备保持登录") }
        } else { message::tr(zh,"Keep messages and drafts","仅从会话列表移除，保留聊天记录和草稿") };
        mobile_kmob::text(fb,10,y-38,ui.w-20,32,note,13,400,p.muted,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_NONE,0,16,y-extra+4,ui.w-32,38,mobile_kmob::ROLE_LABEL,if a == mobile_theme::ACT_LOGOUT { "logout_name" } else { "remove_name" },ui.confirm_name[..]);
    } else if extra > 0 { mobile_kmob::text(fb,16,y-extra,ui.w-32,extra,ui.confirm_name[..],14,500,p.muted,mobile_kmob::ALIGN_CENTER,true,st.rtl,true); }
    if a == mobile_theme::ACT_CONFIRM_CONTACT { mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,16,y-extra,ui.w-32,extra,"contact_name",ui.confirm_name[..]); }
    mobile_kmob::text(fb, 0, y, ui.w, 58, label, 16, 600, if portrait || a == mobile_theme::ACT_FWD_PICK_TARGET { p.link } else { p.danger }, mobile_kmob::ALIGN_CENTER, true, st.rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_CONFIRM, 0, 0, y, ui.w, 58, mobile_kmob::ROLE_BUTTON, "confirm", label);
    mobile_kmob::rect(fb, 0, y + 58, ui.w, 8, 0, p.bg);
    mobile_kmob::text(fb, 0, y + 66, ui.w, 56, cancel, 16, 500, p.strong, mobile_kmob::ALIGN_CENTER, true, st.rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_DISMISS_CONFIRM, 0, 0, y + 66, ui.w, 56, mobile_kmob::ROLE_BUTTON, "cancel", cancel);
}

fn render_message_details(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                          st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
    let top = mobile_theme::draw_nav_header(fb,p,ui,message::tr(st.zh,"Message details","消息详情"),st.rtl);
    var y = top + 10 - ui.list_scroll_y;
    mobile_kmob::clip_push(fb, 0, top, ui.w, ui.h - top);
    for r in st.reactions {
        if r.msg_id[..] != ui.detail_id[..] { continue; }
        if y + 48 > top && y < ui.h {
            let name = chat_state::resolve_user_name(st,r.user_id[..],r.nickname[..],st.active_ch_type == 2);
            mobile_kmob::rect(fb,0,y,ui.w,48,0,p.surface);
            mobile_kmob::text(fb,16,y,ui.w - 80,48,name,15,500,p.strong,mobile_kmob::ALIGN_LEFT,true,st.rtl,true);
            mobile_kmob::text(fb,ui.w - 60,y,48,48,if r.emoji[..] == "+1" { "👍" } else { r.emoji[..] },22,400,p.ink,mobile_kmob::ALIGN_CENTER,true,false,true);
        }
        y += 48;
    }
    if st.modal == chat_state::MODAL_READ_DETAIL && st.read_detail_id[..] == ui.detail_id[..] {
        for section in 2 {
            let n = if section == 0 { st.read_users.len } else { st.unread_users.len };
            let title = if section == 0 { message::tr(st.zh,"Read","已读") } else { message::tr(st.zh,"Unread","未读") };
            mobile_kmob::text(fb,16,y,ui.w - 32,42,str(title," · ",n)[..],14,500,p.muted,mobile_kmob::ALIGN_LEFT,true,st.rtl,true);
            y += 42;
            for i in n {
                if y + 48 > top && y < ui.h {
                    let u = if section == 0 { st.read_users[i] } else { st.unread_users[i] };
                    let nm = chat_state::resolve_user_name(st,u.user_id[..],u.nickname[..],true);
                    mobile_kmob::rect(fb,0,y,ui.w,48,0,p.surface);
                    mobile_theme::draw_avatar(fb,p,st,ui,14,y+6,36,u.user_id[..],nm,false);
                    mobile_kmob::text(fb,62,y,ui.w-78,48,nm,15,400,p.strong,mobile_kmob::ALIGN_LEFT,true,st.rtl,true);
                }
                y += 48;
            }
        }
    } else if y == top + 10 - ui.list_scroll_y {
        mobile_kmob::text(fb,0,y,ui.w,54,message::tr(st.zh,"No receipts available","暂无回执"),14,400,p.muted,mobile_kmob::ALIGN_CENTER,true,st.rtl,true);
    }
    mobile_kmob::clip_pop(fb);
    let excess = y + ui.list_scroll_y + ui.safe_bottom - ui.h;
    ui.list_scroll_max = if excess > 0 { excess } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y, ui.list_scroll_max);
}

fn render_members(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                  st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    mobile_kmob::rect(fb,0,0,ui.w,ui.h,0,p.bg);
    let top = mobile_theme::draw_nav_header(fb,p,ui,message::tr(st.zh,"Members","群成员"),st.rtl);
    let rtl = st.rtl;
    var query: u8[>..] = [];
    query.append(ui.member_query[..]);
    if ui.focused_field == mobile_theme::MFLD_MEMBER_SEARCH { query.append(ui.ime_composing[..]); }
    let term = trim(query[..]);
    let align = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    mobile_kmob::rect(fb,12,top+6,ui.w-24,40,10,p.surface);
    mobile_theme::draw_search_icon(fb,if rtl { ui.w-32 } else { 32 },top+26,p.muted);
    let hint = message::tr(st.zh,"Search members","搜索群成员");
    mobile_kmob::text(fb,52,top+6,ui.w-104,40,if query.len > 0 { query[..] } else { hint },15,400,
        if query.len > 0 { p.strong } else { p.muted },align,true,rtl,true);
    mobile_kmob::add_hit(fb,mobile_theme::ACT_FOCUS_FIELD,mobile_theme::MFLD_MEMBER_SEARCH,12,top,ui.w-24,52,
        mobile_kmob::ROLE_TEXT_INPUT,"member_search",query[..]);
    if query.len > 0 {
        let x = if rtl { 8 } else { ui.w-56 };
        mobile_kmob::text(fb,x,top,48,52,"×",22,500,p.muted,mobile_kmob::ALIGN_CENTER,true,false,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_MEMBER_CLEAR,0,x,top,48,52,mobile_kmob::ROLE_BUTTON,"member_clear",message::tr(st.zh,"Clear","清空"));
    }
    let y0 = top+54;
    let bottom = mobile_nav::keyboard_top(ui.h,ui.safe_bottom,ui.kb_height);
    if bottom <= y0 { return; }
    let saved = fb.hit_top;
    let limit = fb.hit_bottom;
    fb.hit_top = y0;
    fb.hit_bottom = bottom;
    mobile_kmob::clip_push(fb,0,y0,ui.w,bottom-y0);
    var y = y0-ui.list_scroll_y;
    for i in st.group_members.len {
        let u = st.group_members[i];
        if term.len > 0 && !chat_state::matches_ci(u.nickname[..],term) && !chat_state::matches_ci(u.display_name[..],term) &&
           !chat_state::matches_ci(u.user_id[..],term) && !chat_state::matches_ci(chat_state::friend_remark(st,u.user_id[..]),term) { continue; }
        if y+64 <= y0 || y >= bottom { y += 64; continue; }
        let pick = mobile_members::select(st,i,ui.member_generation,ui.now_ms);
        let slot = ui.member_rows.len as! i32;
        if fb.accept_hits { ui.member_rows.push(pick); }
        let nm = pick.name[..];
        let manage = ui.member_change.seq == 0 && mobile_nav::may_manage_member(st.group_role,u.role,u.user_id[..] == st.session.user_id[..],false);
        let pending = ui.member_change.seq > 0 && ui.member_change.uid[..] == u.user_id[..];
        let role = if pending { message::tr(st.zh,"Updating…","更新中…") }
            else if u.role == 2 { message::tr(st.zh,"Owner","群主") }
            else if u.role == 1 && pick.muted { message::tr(st.zh,"Admin · Muted","管理员 · 已禁言") }
            else if u.role == 1 { message::tr(st.zh,"Admin","管理员") }
            else if pick.muted { message::tr(st.zh,"Muted","已禁言") } else { "" };
        mobile_kmob::rect(fb,0,y,ui.w,63,0,p.surface);
        mobile_theme::draw_avatar(fb,p,st,ui,if rtl { ui.w-54 } else { 14 },y+12,40,u.user_id[..],nm,false);
        let tx: i32 = if rtl { 56 } else { 66 };
        mobile_kmob::text(fb,tx,y+6,ui.w-122,if role.len > 0 { 30 } else { 52 },nm,16,500,p.strong,align,true,rtl,true);
        if role.len > 0 { mobile_kmob::text(fb,tx,y+34,ui.w-122,22,role,12,400,p.muted,align,true,rtl,true); }
        let gap: i32 = if manage { 56 } else { 0 };
        mobile_kmob::add_hit(fb,mobile_theme::ACT_OPEN_MEMBER_PROFILE,slot,if rtl { gap } else { 0 },y,ui.w-gap,64,mobile_kmob::ROLE_BUTTON,"member",nm);
        if manage {
            let x = if rtl { 0 } else { ui.w-56 };
            mobile_theme::draw_more_dots(fb,x+28,y+32,p.link);
            mobile_kmob::add_hit(fb,mobile_theme::ACT_MEMBER_MENU,slot,x,y,56,64,mobile_kmob::ROLE_BUTTON,"member_more",nm);
        }
        y += 64;
    }
    if y+ui.list_scroll_y == y0 {
        let empty = message::tr(st.zh,"No members found","未找到群成员");
        mobile_kmob::text(fb,16,y0,ui.w-32,56,empty,14,400,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,16,y0,ui.w-32,56,"member_empty",empty);
    }
    fb.hit_top = saved;
    fb.hit_bottom = limit;
    mobile_kmob::clip_pop(fb);
    let excess = y+ui.list_scroll_y-bottom;
    ui.list_scroll_max = if excess > 0 { excess } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y,ui.list_scroll_max);
}

fn render_document(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                   st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let d = ui.document;
    let zh = st.zh;
    let rtl = st.rtl;
    mobile_kmob::rect(fb,0,0,ui.w,ui.h,0,p.surface);
    let top = mobile_theme::draw_nav_header(fb,p,ui,message::tr(zh,"File","文件"),rtl);
    let room = ui.h-ui.safe_bottom-top;
    let width: i32 = if ui.w > 420 { 360 } else { ui.w-48 };
    let x = (ui.w-width)/2;
    let compact = room < 370;
    let y = top + (if room > 510 { (room-380)/3 } else { 12 });
    if !compact {
        mobile_kmob::rect(fb,ui.w/2-36,y,72,80,12,p.primary_bg);
        mobile_theme::draw_plus_tile_icon(fb,2,ui.w/2,y+40,p.primary_fg);
    }
    let name_y = if compact { y } else { y+96 };
    mobile_kmob::text(fb,12,name_y,ui.w-24,26,d.name[..],17,600,p.strong,mobile_kmob::ALIGN_CENTER,true,rtl,true);
    var size: u8[>..] = [];
    message::format_bytes(d.size,size);
    mobile_kmob::text(fb,12,name_y+28,ui.w-24,20,size[..],13,400,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);
    let base = name_y + (if compact { 56 } else { 84 });
    if d.mid.len == 0 || d.seq > 0 || d.path.len == 0 {
        let status = if d.mid.len == 0 { message::tr(zh,"File unavailable","文件已失效") }
            else if d.seq > 0 { message::tr(zh,"Downloading…","正在下载…") }
            else { message::tr(zh,"Download failed · Retry","下载失败，点击重试") };
        let retry = d.mid.len > 0 && d.seq == 0;
        mobile_kmob::text(fb,x,base,width,48,status,15,500,if retry { p.link } else { p.muted },mobile_kmob::ALIGN_CENTER,true,rtl,true);
        if retry { mobile_kmob::add_hit(fb,mobile_theme::ACT_DOCUMENT_RETRY,0,x,base,width,48,mobile_kmob::ROLE_BUTTON,"doc_retry",status); }
        return;
    }
    let labels: const u8[:][3] = [message::tr(zh,"Open with…","用其他应用打开"),message::tr(zh,"Save as…","另存为"),message::tr(zh,"Share","分享")];
    for i in 3 {
        let w = if i == 0 { width } else { (width-12)/2 };
        let bx = if i == 0 || (i == 1 && !rtl) || (i == 2 && rtl) { x } else { x+width-w };
        let by = if i == 0 { base } else { base+60 };
        mobile_kmob::rect(fb,bx,by,w,48,10,if i == 0 { p.primary } else { p.tonal });
        mobile_kmob::text(fb,bx,by,w,48,labels[i],15,500,if i == 0 { p.primary_on } else { p.primary_fg },mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_DOCUMENT_USE,(i as! i32)+mobile_document::OPEN,bx,by,w,48,mobile_kmob::ROLE_BUTTON,"doc_action",labels[i]);
    }
}

fn render_group_edit(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                     st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let notice = ui.group_edit.kind == async_net::REQ_GROUP_NOTICE;
    let rename = ui.group_edit.kind == async_net::REQ_GROUP_TITLE;
    let editable = mobile_group_edit::allowed(ui.group_edit.kind,st.group_role,mobile_group_edit::member_index(st) >= 0);
    let busy = ui.group_edit.seq != 0;
    let title = if rename { message::tr(zh,"Group name","群聊名称") } else if notice { message::tr(zh,"Group notice","群公告") } else { message::tr(zh,"My alias","我在本群的昵称") };
    mobile_kmob::rect(fb,0,0,ui.w,ui.h,0,p.bg);
    let y = mobile_theme::draw_nav_header(fb,p,ui,title,rtl)+12;
    let field = if rename { mobile_theme::MFLD_GROUP_TITLE } else if notice { mobile_theme::MFLD_GRP_ANNOUNCE } else { mobile_theme::MFLD_GRP_NICK };
    var value: u8[>..] = [];
    value.append(ui.group_edit.draft[..]);
    if ui.focused_field == field { value.append(ui.ime_composing[..]); }
    let enabled = mobile_group_edit::can_save(ui.group_edit,st,value[..]);
    if editable {
        let bx = if rtl { 0 } else { ui.w-64 };
        let save = if busy { "…" } else if ui.group_edit.failed { message::tr(zh,"Retry","重试") }
            else if notice { message::tr(zh,"Post","发布") } else { message::tr(zh,"Save","保存") };
        mobile_kmob::rect(fb,bx+4,ui.safe_top+8,56,32,7,if enabled { p.primary } else { p.tonal_pressed });
        mobile_kmob::text(fb,bx+4,ui.safe_top+8,56,32,save,14,600,if enabled { p.primary_on } else { p.muted },mobile_kmob::ALIGN_CENTER,true,rtl,true);
        if enabled { mobile_kmob::add_hit(fb,if rename { mobile_theme::ACT_RENAME_GROUP } else if notice { mobile_theme::ACT_GRP_SAVE_ANNOUNCE } else { mobile_theme::ACT_GRP_SAVE_NICK },0,bx,ui.safe_top,64,48,mobile_kmob::ROLE_BUTTON,"group_submit",save); }
    }
    let room = mobile_nav::keyboard_top(ui.h,ui.safe_bottom,ui.kb_height)-y-52;
    let cap: i32 = if notice { 320 } else { 92 };
    let h = if room > cap { cap } else { room };
    if h < 36 { return; }
    let w = ui.w-48;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    let display = if value.len > 0 { value[..] } else if rename { message::tr(zh,"Enter group name","输入群聊名称") } else if notice { message::tr(zh,"No notice","暂无群公告") } else { message::tr(zh,"Use profile name","使用个人昵称") };
    var mw: i32 = 0;
    var mh: i32 = 0;
    mobile_host::measure_text(display,16,400,w,mw,mh);
    let visible = h-20;
    ui.list_scroll_max = if mh > visible { mh-visible } else { 0 };
    ui.list_scroll_y = if ui.group_edit.follow { ui.list_scroll_max } else { mobile_nav::clamp_scroll(ui.list_scroll_y,ui.list_scroll_max) };
    ui.group_edit.follow = false;
    mobile_kmob::rect(fb,12,y,ui.w-24,h,10,p.surface);
    mobile_kmob::clip_push(fb,24,y+10,w,visible);
    mobile_kmob::text(fb,24,y+10-ui.list_scroll_y,w,if mh > visible { mh } else { visible },display,16,400,if value.len > 0 { p.strong } else { p.muted },al,false,rtl,false);
    mobile_kmob::clip_pop(fb);
    if !editable || busy {
        mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,12,y,w,h,"group_value",display);
        return;
    }
    mobile_kmob::add_hit(fb,mobile_theme::ACT_FOCUS_FIELD,field,12,y,ui.w-24,h,mobile_kmob::ROLE_TEXT_INPUT,"group_field",display);
    if value.len > 0 || ui.group_edit.overflow {
        let x = if rtl { 8 } else { ui.w-76 };
        let clear = message::tr(zh,"Clear","清空");
        mobile_kmob::text(fb,x,y+h,68,48,clear,14,500,p.link,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_CLEAR_GROUP_FIELD,0,x,y+h,68,48,mobile_kmob::ROLE_BUTTON,"group_clear",clear);
    }
    let invalid = !mobile_group_edit::valid(ui.group_edit,trim(value[..]));
    let stale = mobile_group_edit::saved(st,ui.group_edit.kind) != ui.group_edit.original[..];
    var status: u8[>..] = [];
    if stale { status.append(message::tr(zh,"Updated elsewhere. Reopen.","内容已更新，请重新打开")); }
    else if rename && trim(value[..]).len == 0 { status.append(message::tr(zh,"Name required","群名称不能为空")); }
    else if invalid { status.append(message::tr(zh,"Invalid or too long","格式错误或超出长度限制")); }
    else if ui.group_edit.failed { status.append(message::tr(zh,"Save failed. Retry.","保存失败，请重试")); }
    else {
        format(status,trim(value[..]).len);
        status.append(if notice { " / 512" } else if rename { " / 64" } else { " / 48" });
        status.append(message::tr(zh," bytes"," 字节"));
    }
    let sx: i32 = if rtl { 80 } else { 16 };
    mobile_kmob::text(fb,sx,y+h,ui.w-96,48,status[..],13,400,if invalid || stale || ui.group_edit.failed { p.danger } else { p.muted },al,true,rtl,true);
    mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,sx,y+h,ui.w-96,48,"group_status",status[..]);
}

fn render_feedback(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                   st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let rtl = st.rtl;
    let zh = st.zh;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    mobile_kmob::rect(fb,0,0,ui.w,ui.h,0,p.bg);
    let top = mobile_theme::draw_nav_header(fb,p,ui,message::tr(zh,"Feedback","意见反馈"),rtl);
    let bottom = mobile_nav::keyboard_top(ui.h,ui.safe_bottom,ui.kb_height);
    if ui.feedback.sent {
        let thanks = message::tr(zh,"Thanks for your feedback!","已提交，感谢你的反馈！");
        mobile_kmob::text(fb,16,top+24,ui.w-32,48,thanks,16,500,p.strong,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,16,top+24,ui.w-32,48,"feedback_done",thanks);
        return;
    }
    var value: u8[>..] = [];
    value.append(ui.feedback.draft[..]);
    if ui.focused_field == mobile_theme::MFLD_FEEDBACK { value.append(ui.ime_composing[..]); }
    let over = ui.feedback.overflow || value.len > 2000;
    let busy = ui.feedback.seq != 0;
    let enabled = mobile_feedback::can_submit(trim(value[..]).len,ui.feedback.seq,mobile_feedback::current(ui.feedback,st),st.demo,over);
    let bx = if rtl { 0 } else { ui.w-64 };
    let label = if busy { "…" } else if ui.feedback.failed { message::tr(zh,"Retry","重试") } else { message::tr(zh,"Send","提交") };
    mobile_kmob::rect(fb,bx+4,ui.safe_top+8,56,32,7,if enabled { p.primary } else { p.tonal_pressed });
    mobile_kmob::text(fb,bx+4,ui.safe_top+8,56,32,label,14,600,if enabled { p.primary_on } else { p.muted },mobile_kmob::ALIGN_CENTER,true,rtl,true);
    if enabled {
        mobile_kmob::add_hit(fb,mobile_theme::ACT_SUBMIT_FEEDBACK,0,bx,ui.safe_top,64,48,mobile_kmob::ROLE_BUTTON,"feedback_submit",label);
    }
    let y = top+12;
    let room = bottom-y-42;
    let h: i32 = if room > 300 { 300 } else { room };
    if h < 40 { return; }
    let w = ui.w-48;
    mobile_kmob::rect(fb,12,y,ui.w-24,h,12,p.surface);
    let display = if value.len > 0 { value[..] } else { message::tr(zh,"Describe the problem or suggestion…","请描述遇到的问题或建议…") };
    var mw: i32 = 0;
    var mh: i32 = 0;
    mobile_host::measure_text(display,16,400,w,mw,mh);
    let visible = h-16;
    ui.list_scroll_max = if mh > visible { mh-visible } else { 0 };
    ui.list_scroll_y = if ui.feedback.follow { ui.list_scroll_max } else { mobile_nav::clamp_scroll(ui.list_scroll_y,ui.list_scroll_max) };
    ui.feedback.follow = false;
    mobile_kmob::clip_push(fb,24,y+8,w,visible);
    mobile_kmob::text(fb,24,y+8-ui.list_scroll_y,w,if mh > visible { mh } else { visible },display,16,400,
        if value.len > 0 { p.strong } else { p.muted },al,false,rtl,false);
    mobile_kmob::clip_pop(fb);
    if !busy {
        mobile_kmob::add_hit(fb,mobile_theme::ACT_FOCUS_FIELD,mobile_theme::MFLD_FEEDBACK,12,y,ui.w-24,h,mobile_kmob::ROLE_TEXT_INPUT,"feedback_input",display);
    }
    var status: u8[>..] = [];
    if over { status.append(message::tr(zh,"Limit exceeded. Edit before sending.","超过 2000 字节，请修改后再提交")); }
    else if st.demo { status.append(message::tr(zh,"Sign in to send","登录后可提交反馈")); }
    else if ui.feedback.failed { status.append(message::tr(zh,"Unconfirmed. Draft kept.","未确认提交，草稿已保留")); }
    else if busy { status.append(message::tr(zh,"Sending…","正在提交…")); }
    else { format(status,2000-value.len); status.append(message::tr(zh," bytes left"," 字节可用")); }
    mobile_kmob::text(fb,16,y+h,ui.w-32,40,status[..],13,400,if over || ui.feedback.failed { p.danger } else { p.muted },al,true,rtl,true);
    mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,16,y+h,ui.w-32,40,"feedback_status",status[..]);
}

fn render_mentions(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                   st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&) {
    let rtl = st.rtl;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    mobile_kmob::rect(fb,0,0,ui.w,ui.h,0,p.bg);
    let head = mobile_theme::draw_nav_header(fb,p,ui,message::tr(st.zh,"Mention someone","选择提醒的人"),rtl);
    let field = ui.focused_field == mobile_theme::MFLD_MENTION;
    var text: u8[>..] = [];
    text.append(ui.picker.query[..]);
    if field { text.append(ui.ime_composing[..]); }
    let term = trim(text[..]);
    let hint = message::tr(st.zh,"Search by name or ID","搜索昵称、备注或 ID");
    mobile_kmob::rect(fb,12,head+8,ui.w-24,40,10,p.surface);
    mobile_theme::draw_search_icon(fb,if rtl { ui.w-32 } else { 32 },head+28,p.muted);
    mobile_kmob::text(fb,54,head+8,ui.w-108,40,if text.len == 0 { hint } else { text[..] },15,400,
        if text.len == 0 { p.faint } else { p.strong },al,true,rtl,true);
    mobile_kmob::add_hit(fb,mobile_theme::ACT_FOCUS_FIELD,mobile_theme::MFLD_MENTION,if rtl { 58 } else { 12 },head+4,
        ui.w-70,48,mobile_kmob::ROLE_TEXT_INPUT,"at_search",text[..]);
    if text.len > 0 {
        let x = if rtl { 10 } else { ui.w-58 };
        mobile_kmob::text(fb,x,head+4,48,48,"×",21,500,p.muted,mobile_kmob::ALIGN_CENTER,true,false,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_MENTION_CLEAR,0,x,head+4,48,48,mobile_kmob::ROLE_BUTTON,"at_clear",message::tr(st.zh,"Clear","清空"));
    }
    let top = head+56;
    let bottom = mobile_nav::keyboard_top(ui.h,ui.safe_bottom,ui.kb_height);
    if bottom <= top { return; }
    let old_top = fb.hit_top;
    let old_bottom = fb.hit_bottom;
    fb.hit_top = top;
    fb.hit_bottom = bottom;
    mobile_kmob::clip_push(fb,0,top,ui.w,bottom-top);
    var y = top-ui.list_scroll_y;
    let all = message::tr(st.zh,"Everyone","所有人");
    if mobile_mentions::may_choose(true,st.group_role,false,false) && chat_state::matches_ci(all,term) {
        mobile_kmob::rect(fb,0,y,ui.w,56,0,p.surface);
        mobile_kmob::text(fb,16,y,ui.w-32,56,str("@ ",all)[..],16,500,p.link,al,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_PICK_MENTION,-1,0,y,ui.w,56,mobile_kmob::ROLE_BUTTON,"at_all",all);
        y += 56;
    }
    for i in ui.picker.rows.len {
        if !mobile_mentions::matches(ui.picker.rows[i],term) { continue; }
        if y+64 > top && y < bottom {
            let row = ui.picker.rows[i];
            let x: i32 = if rtl { 16 } else { 70 };
            mobile_kmob::rect(fb,0,y,ui.w,64,0,p.surface);
            mobile_theme::draw_avatar(fb,p,st,ui,if rtl { ui.w-56 } else { 16 },y+12,40,row.uid[..],row.name[..],false);
            mobile_kmob::text(fb,x,y+8,ui.w-86,26,row.name[..],16,500,p.strong,al,true,rtl,true);
            mobile_kmob::text(fb,x,y+34,ui.w-86,20,row.uid[..],12,400,p.muted,al,true,false,true);
            mobile_kmob::line(fb,x,y+63,x+ui.w-86,y+63,6,p.divider);
            mobile_kmob::add_hit(fb,mobile_theme::ACT_PICK_MENTION,i as! i32,0,y,ui.w,64,mobile_kmob::ROLE_BUTTON,"at_mem",row.name[..]);
        }
        y += 64;
    }
    if y == top-ui.list_scroll_y {
        let empty = message::tr(st.zh,"No matching members","没有匹配的群成员");
        mobile_kmob::text(fb,12,top,ui.w-24,72,empty,14,400,p.muted,mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,12,top,ui.w-24,72,"at_empty",empty);
    }
    let excess = y+ui.list_scroll_y-bottom;
    ui.list_scroll_max = if excess > 0 { excess } else { 0 };
    ui.list_scroll_y = mobile_nav::clamp_scroll(ui.list_scroll_y,ui.list_scroll_max);
    mobile_kmob::clip_pop(fb);
    fb.hit_top = old_top;
    fb.hit_bottom = old_bottom;
}
