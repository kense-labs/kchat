// KChat Mobile Interface Layer: Dual-Page GPU Transition Compositor & Toast Overlay.
// Coordinates all 18 native mobile screens with hardware-accelerated parallax push/pop,
// interactive left-edge swipe-back, modal rise, hero photo zoom, tab cross-fade, and toast pop.

namespace mobile_ui;

import std;
import src.domain.mobile_nav;
import src.domain.mobile_motion;
import src.application.chat_state;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_host;
import src.interfaces.mobile_theme;
import src.interfaces.mobile_ui_auth;
import src.interfaces.mobile_ui_tabs;
import src.interfaces.mobile_ui_chat;
import src.interfaces.mobile_ui_sub;
import src.interfaces.mobile_pay_ui;

fn draw_edge_shadow(fb: mobile_kmob::FrameBuilder&, x_edge: i32, h: i32, rtl: bool) {
    // Crisp 3-step vertical gradient shadow along the leading edge of a sliding page
    let dir: i32 = if rtl { 1 } else { -1 };
    mobile_kmob::rect(fb, x_edge + (if rtl { 0 } else { -12 }), 0, 12, h, 0, mobile_kmob::rgba(0x000000, 10));
    mobile_kmob::rect(fb, x_edge + (if rtl { 0 } else { -6 }), 0, 6, h, 0, mobile_kmob::rgba(0x000000, 18));
    mobile_kmob::rect(fb, x_edge + (if rtl { 0 } else { -2 }), 0, 2, h, 0, mobile_kmob::rgba(0x000000, 28));
    let _ = dir;
}

fn render_toast(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                st: const chat_state::KChatState&, ui: const mobile_theme::MobileUiState&) {
    let live_toast = st.toast_text.len > 0 && (st.toast_until == 0 || ui.now_ms <= st.toast_until);
    let tp: i32 = if ui.motion.last_tick_ms == 0 {
        if live_toast { 1000 } else { 0 }
    } else {
        ui.motion.toast_p
    };
    if tp <= 0 { return; }
    let txt = if live_toast { st.toast_text[..] }
        else if ui.motion.toast_cached.len > 0 { ui.motion.toast_cached[..] }
        else { return; };
    let e = mobile_motion::ease_ios_decel(tp);
    let a_u8 = mobile_motion::scale_alpha_u8(255, mobile_motion::ease_smooth(tp));
    if a_u8 <= 0 { return; }
    var tw: i32 = 0; var th: i32 = 0;
    mobile_host::measure_text(txt, 14, 500, ui.w - 80, tw, th);
    let pw = if tw + 36 > ui.w - 48 { ui.w - 48 } else { tw + 36 };
    let tx = (ui.w - pw) / 2;
    let ty = ui.h / 2 - 22;
    let sc = 920 + (80 * e) / 1000;
    mobile_kmob::layer_begin(fb, tx - 12, ty - 12, pw + 24, 68, a_u8);
    if sc != 1000 { mobile_kmob::layer_scale_pivot(fb, ui.w / 2, ui.h / 2, sc); }
    if live_toast { mobile_kmob::add_sem(fb,mobile_kmob::ROLE_LABEL,tx,ty,pw,44,"toast",txt); }
    mobile_kmob::rect(fb, tx, ty, pw, 44, 10, mobile_kmob::rgba(0x111318, 224));
    mobile_kmob::text(fb, tx + 16, ty, pw - 32, 44, txt, 14, 500, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, st.rtl, true);
    mobile_kmob::layer_end(fb);
    let _ = p;
}

fn render_tab_by_id(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                    st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&, tab_id: i32) {
    if tab_id == mobile_nav::TAB_CONTACTS {
        mobile_ui_tabs::render_contacts_tab(fb, p, st, ui);
    } else if tab_id == mobile_nav::TAB_WALLET {
        mobile_pay_ui::render_wallet_screen(fb, p, st, ui, true);
    } else if tab_id == mobile_nav::TAB_ME {
        mobile_ui_tabs::render_settings_tab(fb, p, st, ui);
    } else {
        mobile_ui_tabs::render_chats_tab(fb, p, st, ui);
    }
}

fn render_single_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                        st: const chat_state::KChatState&, ui: mobile_theme::MobileUiState&, screen: i32) {
    if ui.intro_active && !st.session.active && screen == mobile_nav::SCREEN_AUTH {
        mobile_ui_auth::render_intro_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_SERVER_CFG {
        mobile_ui_auth::render_server_cfg(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_AUTH {
        mobile_ui_auth::render_auth_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_GROUP_EDIT {
        mobile_ui_sub::render_group_edit(fb,p,st,ui);
    } else if screen == mobile_nav::SCREEN_FEEDBACK {
        mobile_ui_sub::render_feedback(fb,p,st,ui);
    } else if screen == mobile_nav::SCREEN_DOCUMENT {
        mobile_ui_sub::render_document(fb,p,st,ui);
    } else if screen == mobile_nav::SCREEN_IMAGE_VIEWER {
        mobile_ui_sub::render_image_viewer(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_CHAT {
        mobile_ui_chat::render_chat_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_SEARCH {
        mobile_ui_sub::render_search_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_ADD_FRIEND {
        mobile_ui_sub::render_add_friend_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_CREATE_GRP {
        mobile_ui_sub::render_create_group_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_PROFILE_CARD {
        mobile_ui_sub::render_profile_card_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_CHAT_INFO || screen == mobile_nav::SCREEN_GROUP_INFO {
        mobile_ui_sub::render_chat_info_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_FORWARD_PICK {
        mobile_ui_sub::render_forward_pick_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_MERGED_VIEW {
        mobile_ui_sub::render_merged_view_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_FAVORITES {
        mobile_ui_sub::render_favorites_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_SESSIONS {
        mobile_ui_sub::render_sessions_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_QR_CARD {
        mobile_ui_sub::render_qr_card_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_QR_SCAN {
        mobile_ui_sub::render_qr_scan_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_QR_CONFIRM {
        mobile_ui_sub::render_qr_confirm_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_MENTIONS {
        mobile_ui_sub::render_mentions(fb,p,st,ui);
    } else if screen == mobile_nav::SCREEN_MEMBERS {
        mobile_ui_sub::render_members(fb,p,st,ui);
    } else if screen == mobile_nav::SCREEN_MESSAGE_DETAILS {
        mobile_ui_sub::render_message_details(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_BLOCKED {
        mobile_ui_sub::render_blocked_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_WALLET {
        mobile_pay_ui::render_wallet_screen(fb, p, st, ui);
    } else if screen == mobile_nav::SCREEN_SETTINGS_DETAIL {
        mobile_ui_sub::render_settings_detail_screen(fb, p, st, ui);
    } else {
        // Primary 3-Tab container with crisp 145ms directional cross-fade + stationary bottom bar
        let tab_anim = ui.motion.tab_p < 1000 && ui.motion.tab_from != ui.motion.tab_to;
        if tab_anim {
            let saved_hits = fb.accept_hits;
            let e = mobile_motion::ease_ios_decel(ui.motion.tab_p);
            let a_in = mobile_motion::scale_alpha_u8(255, e);
            let dir: i32 = if ui.motion.tab_to > ui.motion.tab_from { 1 } else { -1 };
            let rtl_s: i32 = if st.rtl { -1 } else { 1 };
            let shift_x = dir * rtl_s * ((8 * (1000 - e)) / 1000);
            let content_h = ui.h - 56 - ui.safe_bottom;
            fb.accept_hits = false;
            render_tab_by_id(fb, p, st, ui, ui.motion.tab_from);
            fb.accept_hits = saved_hits;
            if a_in > 0 {
                mobile_kmob::layer_begin(fb, 0, 0, ui.w, if content_h > 0 { content_h } else { ui.h }, a_in);
                mobile_kmob::layer_translate(fb, shift_x, 0);
                render_tab_by_id(fb, p, st, ui, ui.motion.tab_to);
                mobile_kmob::layer_end(fb);
            }
            // Keep bottom tab bar crisp & stationary above cross-fade
            mobile_theme::draw_bottom_tabs(fb, p, st, ui);
        } else {
            render_tab_by_id(fb, p, st, ui, ui.tab);
        }
    }
}

// Render complete KMOB v3 binary frame with dual-page GPU transitions & animated overlays.
fn render_frame(fb: mobile_kmob::FrameBuilder&, st: const chat_state::KChatState&,
                ui: mobile_theme::MobileUiState&, out: u8[>..]&) -> i32 {
    ui.member_rows.clear();
    let raw_screen = mobile_nav::nav_current(ui.nav);
    let screen = if !st.session.active && raw_screen != mobile_nav::SCREEN_SERVER_CFG {
        mobile_nav::SCREEN_AUTH
    } else {
        raw_screen
    };
    let on_dark_stage = ui.intro_active || (!st.session.active && (screen == mobile_nav::SCREEN_AUTH || screen == mobile_nav::SCREEN_SERVER_CFG));
    let dark = if on_dark_stage { true } else { mobile_theme::effective_dark(st, ui) };
    let p = mobile_theme::make_palette(dark, st.accent);
    let clear_bg = if on_dark_stage { mobile_kmob::rgba(0x090a0e) } else { p.bg };
    mobile_kmob::reset(fb, ui.w, ui.h, ui.scale, dark, clear_bg, ui.reload_gen, ui.tap_counter);
    fb.restart_input = ui.restart_input;
    ui.restart_input = false;
    fb.wants_keyboard = ui.focused_field != mobile_theme::MFLD_NONE;
    fb.needs_tick = ui.intro_active || !st.session.active || ui.scroll_vel != 0 || st.wallet_pending ||
        st.health_check_pending || st.auth_start_pending || st.gateway_online == 0 ||
        st.session.active || ui.voice_recording || st.draft_tr_pending ||
        st.update_state == chat_state::UPD_CHECKING || st.update_state == chat_state::UPD_DOWNLOADING ||
        ui.update_sheet_open || mobile_motion::has_active_motion(ui.motion) ||
        (st.toast_text.len > 0 && st.toast_until > ui.now_ms);

    let rtl_s: i32 = if st.rtl { -1 } else { 1 };
    let w_safe = if ui.w > 0 { ui.w } else { 393 };

    if ui.motion.edge_drag_active || ui.motion.edge_drag_settling {
        // 1:1 Interactive Left-Edge Swipe-Back (WeChat / iOS Parallax)
        let drag_x = if ui.motion.edge_drag_x < 0 { 0 } else if ui.motion.edge_drag_x > w_safe { w_safe } else { ui.motion.edge_drag_x };
        let p_drag = mobile_motion::clamp_milli((drag_x * 1000) / w_safe);
        let par_x = -rtl_s * (((w_safe * 28) / 100) * (1000 - p_drag)) / 1000;
        let scrim_a = mobile_motion::scale_alpha_u8(48, 1000 - p_drag);

        fb.accept_hits = false;
        mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
        mobile_kmob::layer_translate(fb, par_x, 0);
        render_single_screen(fb, p, st, ui, ui.motion.edge_drag_under);
        mobile_kmob::layer_end(fb);
        if scrim_a > 0 { mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, scrim_a as! u32)); }

        fb.accept_hits = false;
        mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
        mobile_kmob::layer_translate(fb, rtl_s * drag_x, 0);
        draw_edge_shadow(fb, if st.rtl { ui.w } else { 0 }, ui.h, st.rtl);
        mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
        render_single_screen(fb, p, st, ui, screen);
        mobile_kmob::layer_end(fb);
        fb.accept_hits = true;
    } else if screen == mobile_nav::SCREEN_IMAGE_VIEWER && (ui.motion.viewer_dragging || ui.motion.viewer_drag_y > 0) {
        // Live Drag-Down-to-Dismiss on Image Viewer revealing Chat live underneath
        let under_sc = if ui.nav.depth >= 2 { ui.nav.items[ui.nav.depth - 2] } else { mobile_nav::SCREEN_CHAT };
        fb.accept_hits = false;
        render_single_screen(fb, p, st, ui, under_sc);
        fb.accept_hits = true;
        render_single_screen(fb, p, st, ui, screen);
    } else if ui.motion.page_mode != mobile_motion::TRANS_NONE && ui.motion.page_p < 1000 {
        // Dual-Layer Hardware-Accelerated Page Transition
        let mode = ui.motion.page_mode;
        let p_raw = ui.motion.page_p;
        let e = mobile_motion::ease_ios_decel(p_raw);
        let p_from = ui.motion.page_from;
        let p_to = ui.motion.page_to;

        if mode == mobile_motion::TRANS_PUSH {
            let par_x = -rtl_s * (((w_safe * 28) / 100) * e) / 1000;
            let top_x = rtl_s * (w_safe * (1000 - e)) / 1000;
            let scrim_a = mobile_motion::scale_alpha_u8(48, e);
            fb.accept_hits = false;
            mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
            mobile_kmob::layer_translate(fb, par_x, 0);
            render_single_screen(fb, p, st, ui, p_from);
            mobile_kmob::layer_end(fb);
            if scrim_a > 0 { mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, scrim_a as! u32)); }

            fb.accept_hits = true;
            mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
            mobile_kmob::layer_translate(fb, top_x, 0);
            draw_edge_shadow(fb, if st.rtl { ui.w } else { 0 }, ui.h, st.rtl);
            mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
            render_single_screen(fb, p, st, ui, p_to);
            mobile_kmob::layer_end(fb);
        } else if mode == mobile_motion::TRANS_POP {
            let par_x = -rtl_s * (((w_safe * 28) / 100) * (1000 - e)) / 1000;
            let top_x = rtl_s * (w_safe * e) / 1000;
            let scrim_a = mobile_motion::scale_alpha_u8(48, 1000 - e);
            fb.accept_hits = true;
            mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
            mobile_kmob::layer_translate(fb, par_x, 0);
            render_single_screen(fb, p, st, ui, p_to);
            mobile_kmob::layer_end(fb);
            if scrim_a > 0 { mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, scrim_a as! u32)); }

            fb.accept_hits = false;
            mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
            mobile_kmob::layer_translate(fb, top_x, 0);
            draw_edge_shadow(fb, if st.rtl { ui.w } else { 0 }, ui.h, st.rtl);
            mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, p.bg);
            render_single_screen(fb, p, st, ui, p_from);
            mobile_kmob::layer_end(fb);
            fb.accept_hits = true;
        } else if mode == mobile_motion::TRANS_MODAL_IN {
            let bg_sc = 1000 - (40 * e) / 1000;
            let top_y = (ui.h * (1000 - e)) / 1000;
            let scrim_a = mobile_motion::scale_alpha_u8(64, e);
            fb.accept_hits = false;
            mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
            mobile_kmob::layer_scale_pivot(fb, ui.w / 2, ui.h / 2, bg_sc);
            render_single_screen(fb, p, st, ui, p_from);
            mobile_kmob::layer_end(fb);
            if scrim_a > 0 { mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, scrim_a as! u32)); }

            fb.accept_hits = true;
            mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
            mobile_kmob::layer_translate(fb, 0, top_y);
            render_single_screen(fb, p, st, ui, p_to);
            mobile_kmob::layer_end(fb);
        } else if mode == mobile_motion::TRANS_MODAL_OUT {
            let bg_sc = 960 + (40 * e) / 1000;
            let top_y = (ui.h * e) / 1000;
            let scrim_a = mobile_motion::scale_alpha_u8(64, 1000 - e);
            fb.accept_hits = true;
            mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
            mobile_kmob::layer_scale_pivot(fb, ui.w / 2, ui.h / 2, bg_sc);
            render_single_screen(fb, p, st, ui, p_to);
            mobile_kmob::layer_end(fb);
            if scrim_a > 0 { mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, scrim_a as! u32)); }

            fb.accept_hits = false;
            mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
            mobile_kmob::layer_translate(fb, 0, top_y);
            render_single_screen(fb, p, st, ui, p_from);
            mobile_kmob::layer_end(fb);
            fb.accept_hits = true;
        } else if mode == mobile_motion::TRANS_ZOOM_IN {
            let a_in = mobile_motion::scale_alpha_u8(255, e);
            let sc = 840 + (160 * e) / 1000;
            fb.accept_hits = false;
            render_single_screen(fb, p, st, ui, p_from);
            fb.accept_hits = true;
            if a_in > 0 {
                mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, a_in);
                mobile_kmob::layer_scale_pivot(fb, ui.motion.viewer_origin_x, ui.motion.viewer_origin_y, sc);
                render_single_screen(fb, p, st, ui, p_to);
                mobile_kmob::layer_end(fb);
            }
        } else if mode == mobile_motion::TRANS_ZOOM_OUT {
            let inv_e = 1000 - e;
            let a_out = mobile_motion::scale_alpha_u8(255, inv_e);
            let sc = 840 + (160 * inv_e) / 1000;
            fb.accept_hits = true;
            render_single_screen(fb, p, st, ui, p_to);
            fb.accept_hits = false;
            if a_out > 0 {
                mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, a_out);
                mobile_kmob::layer_scale_pivot(fb, ui.motion.viewer_origin_x, ui.motion.viewer_origin_y, sc);
                render_single_screen(fb, p, st, ui, p_from);
                mobile_kmob::layer_end(fb);
            }
            fb.accept_hits = true;
        } else {
            // TRANS_FADE: Shared-axis fade + subtle vertical glide (Search) or gentle scale settle (Auth<->Tabs)
            let a_in = mobile_motion::scale_alpha_u8(255, e);
            let is_search = (p_to == mobile_nav::SCREEN_SEARCH || p_from == mobile_nav::SCREEN_SEARCH);
            fb.accept_hits = false;
            render_single_screen(fb, p, st, ui, p_from);
            fb.accept_hits = true;
            if a_in > 0 {
                mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, a_in);
                if is_search {
                    let dy = (14 * (1000 - e)) / 1000;
                    mobile_kmob::layer_translate(fb, 0, dy);
                } else {
                    let sc = 970 + (30 * e) / 1000;
                    mobile_kmob::layer_scale_pivot(fb, ui.w / 2, ui.h / 2, sc);
                }
                render_single_screen(fb, p, st, ui, p_to);
                mobile_kmob::layer_end(fb);
            }
        }
    } else {
        render_single_screen(fb, p, st, ui, screen);
    }

    // Animated About & GitHub Releases Update Bottom Sheet (with exit retention!)
    let upd_p: i32 = if ui.motion.last_tick_ms == 0 {
        if ui.update_sheet_open { 1000 } else { 0 }
    } else {
        ui.motion.update_sheet_p
    };
    if upd_p > 0 {
        mobile_ui_tabs::render_update_sheet(fb, p, st, ui);
    }
    if ui.confirm_action != 0 { mobile_ui_sub::render_confirmation(fb, p, st, ui); }
    mobile_pay_ui::render_modals(fb, p, st, ui);
    render_toast(fb, p, st, ui);
    return mobile_kmob::encode(fb, out);
}
