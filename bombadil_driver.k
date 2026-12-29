// KChat Pure-K Interactive E2E Driver for Antithesis Bombadil (`bombadil terminal fuzz`).
// Exercises BOTH Desktop (`kchat_ui` + `theme`) AND Android (`mobile_ui_*` + `mobile_theme`)
// across all 4 core pages (Chats, Contacts, Activity/Subscriptions, Settings/Me) on every
// autonomous fuzzer step and emits machine-readable state invariants to the terminal.

import std;
import os;
import kgpui;
import src.domain.message;
import src.domain.activity;
import src.domain.mobile_nav;
import src.infrastructure.ws_client;
import src.application.chat_state;
import src.application.kcode_workbench;
import src.interfaces.theme;
import src.interfaces.ui;
import src.interfaces.kcode_work_ui;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_theme;
import src.interfaces.mobile_ui_tabs;
import src.interfaces.mobile_ui_chat;
import src.interfaces.mobile_ui_sub;

fn has_forbidden_brand(s: const u8[:]) -> bool {
    return find(s, "Horizon") >= 0 || find(s, "horizon") >= 0 ||
           find(s, "MetaMask") >= 0 || find(s, "metamask") >= 0;
}

fn check_desktop_frame(st: const chat_state::KChatState&, active_field: i32,
                       fab_found: bool&, horizon_leak: bool&) -> bool {
    var ui = kgpui::Elements { .. };
    var tree = kgpui::Tree { .. };
    var state = kgpui::State { .. };
    let vp = kgpui::Rect { 0, 0, 1280, 820 };
    if !kchat_ui::render_kchat(ui, tree, state, vp, st, active_field, 1.0) { return false; }
    fab_found = false;
    for n in tree.nodes {
        if n.id == 7094 && n.bounds.w >= 40.0 && n.bounds.h >= 40.0 { fab_found = true; }
    }
    horizon_leak = false;
    for rec in ui.records {
        let txt = ui.bytes[rec.text..rec.name];
        if has_forbidden_brand(txt) { horizon_leak = true; break; }
    }
    return true;
}

fn check_mobile_frame(st: const chat_state::KChatState&, mui: mobile_theme::MobileUiState&,
                      m_fab_found: bool&, m_horizon_leak: bool&, m_hits: i64&, m_cmds: i64&) -> bool {
    var fb = mobile_kmob::FrameBuilder { .. };
    fb.w = mui.w;
    fb.h = mui.h;
    fb.hit_bottom = mui.h;
    let dark = mobile_theme::effective_dark(st, mui);
    fb.dark = dark;
    let p = mobile_theme::make_palette(dark, st.accent);
    let scr = mobile_nav::nav_current(mui.nav);
    if scr == mobile_nav::SCREEN_CHAT {
        mobile_ui_chat::render_chat_screen(fb, p, st, mui);
    } else if scr == mobile_nav::SCREEN_SETTINGS_DETAIL {
        mobile_ui_sub::render_settings_detail_screen(fb, p, st, mui);
    } else if mui.tab == mobile_nav::TAB_CONTACTS {
        mobile_ui_tabs::render_contacts_tab(fb, p, st, mui);
    } else if mui.tab == mobile_nav::TAB_ACTIVITY {
        mobile_ui_tabs::render_activity_tab(fb, p, st, mui);
    } else if mui.tab == mobile_nav::TAB_ME {
        mobile_ui_tabs::render_settings_tab(fb, p, st, mui);
    } else {
        mobile_ui_tabs::render_chats_tab(fb, p, st, mui);
    }
    m_fab_found = false;
    for h in fb.hits {
        if h.action == mobile_theme::ACT_ACTIVITY_SCROLL_TOP { m_fab_found = true; }
    }
    m_horizon_leak = has_forbidden_brand(fb.txt_pool[..]);
    m_hits = fb.hits.len;
    m_cmds = fb.op_cnt;
    return m_cmds > 0;
}

fn verify_contrast(st: const chat_state::KChatState&) -> bool {
    let dp = theme::palette(st.dark, st.accent);
    let mp = mobile_theme::make_palette(st.dark, st.accent);
    if st.accent == theme::ACCENT_NEUTRAL {
        if st.dark {
            if dp.primary.r < 220 || dp.on_primary.r > 24 { return false; }
            if mp.primary != mobile_kmob::rgba(0xe8e8e8) || mp.primary_on != mobile_kmob::rgba(0x111111) { return false; }
        } else {
            if dp.primary.r > 32 || dp.on_primary.r < 245 { return false; }
            if mp.primary != mobile_kmob::rgba(0x1a1a1a) || mp.primary_on != mobile_kmob::rgba(0xffffff) { return false; }
        }
    }
    return true;
}

fn nav_name(nav: i32) -> const u8[:] {
    if nav == chat_state::NAV_CHATS { return "chats"; }
    if nav == chat_state::NAV_CONTACTS { return "contacts"; }
    if nav == chat_state::NAV_ACTIVITY { return "activity"; }
    if nav == chat_state::NAV_KCODE { return "work"; }
    if nav == chat_state::NAV_SETTINGS { return "settings"; }
    return "other";
}

fn emit_state(step: i64, ok: bool, st: const chat_state::KChatState&, mui: const mobile_theme::MobileUiState&,
              d_fab: bool, m_fab: bool, h_leak: bool, c_ok: bool, m_hits: i64, m_cmds: i64,
              last_op: const u8[:], accepted: bool, d_saved: i64, d_msgs: i64) {
    let saved = chat_state::activity_bookmarked_count(st);
    let unread = chat_state::activity_unread_count(st);
    let sc_i = st.activity_scroll_y as! i64;
    print("\x1b[2J\x1b[H");
    print("KCHAT_BOMBADIL step=", step, " ok=", if ok { 1 } else { 0 }, " contrast=", if c_ok { 1 } else { 0 }, " leak=", if h_leak { 1 } else { 0 }, "\n");
    print("DESKTOP1 nav=", nav_name(st.nav), " dark=", if st.dark { 1 } else { 0 }, " accent=", st.accent, " lang=", st.lang, " filter=", st.activity_filter, "\n");
    print("DESKTOP2 scroll=", sc_i, " fab=", if d_fab { 1 } else { 0 }, " saved=", saved, " act_unread=", unread, " msgs=", st.messages.len, " prefs=", if st.activity_preferences_open { 1 } else { 0 }, "\n");
    print("MOBILE tab=", mui.tab, " screen=", mobile_nav::nav_current(mui.nav), " mscroll=", mui.list_scroll_y, " mfab=", if m_fab { 1 } else { 0 }, " hits=", m_hits, " cmds=", m_cmds, "\n");
    let insp_w = kcode_workbench::g_wb.inspector_width as! i64;
    let w_sidx = kcode_workbench::active_target_session(kcode_workbench::g_wb);
    let w_plan = w_sidx >= 0 && w_sidx < kcode_workbench::g_wb.sessions.len && kcode_workbench::g_wb.sessions[w_sidx].plan_mode;
    print("WORK pop=", kcode_workbench::g_wb.open_popover, " insp_w=", insp_w, " plan=", if w_plan { 1 } else { 0 }, "\n");
    print("OP name=", last_op, " ok=", if accepted { 1 } else { 0 }, " dsaved=", d_saved, " dmsgs=", d_msgs, "\n");
}

fn main() {
    var st = chat_state::KChatState { .. };
    var wsc = ws_client::WsClient { .. };
    var active_field: i32 = kchat_ui::FLD_COMPOSER;
    chat_state::seed_demo_state(st);
    chat_state::seed_activity_demo_items(st);
    kcode_workbench::ensure_initialized(kcode_workbench::g_wb, true);
    st.dark = false;
    st.theme_mode = 2;
    st.accent = message::ACCENT_NEUTRAL;

    var mui = mobile_theme::MobileUiState { .. };
    mobile_nav::nav_reset(mui.nav, mobile_nav::SCREEN_TABS);
    mui.tab = mobile_nav::TAB_CHATS;

    var step: i64 = 0;
    var d_fab = false;
    var m_fab = false;
    var d_leak = false;
    var m_leak = false;
    var m_hits: i64 = 0;
    var m_cmds: i64 = 0;
    var ok_d = check_desktop_frame(st, active_field, d_fab, d_leak);
    var ok_m = check_mobile_frame(st, mui, m_fab, m_leak, m_hits, m_cmds);
    emit_state(step, ok_d && ok_m, st, mui, d_fab, m_fab, d_leak || m_leak, verify_contrast(st), m_hits, m_cmds, "init", true, 0, 0);

    var line: u8[>..] = [];
    while true {
        line.clear();
        if !read_line(line) { break; }
        let cmd = trim(line[..]);
        if cmd.len == 0 { continue; }
        if cmd == "quit" || cmd == "exit" { break; }
        step += 1;
        let prev_saved = chat_state::activity_bookmarked_count(st);
        let prev_msgs = st.messages.len;
        var op_name: u8[>..] = [];
        var accepted = true;

        if cmd == "nav_chats" {
            op_name.append("nav_chats");
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS);
            mobile_nav::nav_reset(mui.nav, mobile_nav::SCREEN_TABS);
            mui.tab = mobile_nav::TAB_CHATS;
        } else if cmd == "nav_contacts" {
            op_name.append("nav_contacts");
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CONTACTS);
            mobile_nav::nav_reset(mui.nav, mobile_nav::SCREEN_TABS);
            mui.tab = mobile_nav::TAB_CONTACTS;
        } else if cmd == "nav_activity" {
            op_name.append("nav_activity");
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_ACTIVITY);
            mobile_nav::nav_reset(mui.nav, mobile_nav::SCREEN_TABS);
            mui.tab = mobile_nav::TAB_ACTIVITY;
        } else if cmd == "nav_settings" {
            op_name.append("nav_settings");
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_SETTINGS);
            mobile_nav::nav_reset(mui.nav, mobile_nav::SCREEN_TABS);
            mui.tab = mobile_nav::TAB_ME;
        } else if cmd == "settings_esc" {
            op_name.append("settings_esc");
            if st.nav != chat_state::NAV_SETTINGS {
                let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_SETTINGS);
            }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SETTINGS_CLOSE);
        } else if cmd == "toggle_theme" {
            op_name.append("toggle_theme");
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_THEME);
        } else if cmd == "cycle_lang" {
            op_name.append("cycle_lang");
            let next_act = if st.lang == message::LANG_ZH { kchat_ui::ACT_LANG_EN }
                else if st.lang == message::LANG_EN { kchat_ui::ACT_LANG_FA }
                else { kchat_ui::ACT_LANG_ZH };
            accepted = kchat_ui::handle_action(st, wsc, active_field, next_act);
        } else if cmd == "cycle_accent" {
            op_name.append("cycle_accent");
            let na: i64 = (st.accent + 1) % 6;
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACCENT_BASE + na);
        } else if cmd == "scroll_down" {
            op_name.append("scroll_down");
            if st.nav != chat_state::NAV_ACTIVITY {
                let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_ACTIVITY);
                mobile_nav::nav_reset(mui.nav, mobile_nav::SCREEN_TABS);
                mui.tab = mobile_nav::TAB_ACTIVITY;
            }
            st.activity_scroll_y = 260.0;
            mui.list_scroll_y = 240;
        } else if cmd == "fab_top" {
            op_name.append("fab_top");
            if st.nav != chat_state::NAV_ACTIVITY {
                let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_ACTIVITY);
                mobile_nav::nav_reset(mui.nav, mobile_nav::SCREEN_TABS);
                mui.tab = mobile_nav::TAB_ACTIVITY;
            }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACTIVITY_SCROLL_TOP);
            st.activity_scroll_top_pending = false;
            mui.list_scroll_y = 0;
        } else if cmd == "bmk_toggle" {
            op_name.append("bmk_toggle");
            if st.nav != chat_state::NAV_ACTIVITY {
                let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_ACTIVITY);
            }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACTIVITY_BOOKMARK_BASE);
        } else if cmd == "mark_all_read" {
            op_name.append("mark_all_read");
            if st.nav != chat_state::NAV_ACTIVITY {
                let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_ACTIVITY);
            }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACTIVITY_MARK_ALL_READ);
        } else if cmd == "toggle_unread" {
            op_name.append("toggle_unread");
            if st.nav != chat_state::NAV_ACTIVITY {
                let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_ACTIVITY);
            }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACTIVITY_TOGGLE_UNREAD);
        } else if cmd == "filter_gh" {
            op_name.append("filter_gh");
            if st.nav != chat_state::NAV_ACTIVITY { let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_ACTIVITY); }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACTIVITY_FILTER_GITHUB);
        } else if cmd == "filter_all" {
            op_name.append("filter_all");
            if st.nav != chat_state::NAV_ACTIVITY { let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_ACTIVITY); }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACTIVITY_FILTER_ALL);
        } else if cmd == "filter_saved" {
            op_name.append("filter_saved");
            if st.nav != chat_state::NAV_ACTIVITY { let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_ACTIVITY); }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACTIVITY_FILTER_BOOKMARKED);
        } else if cmd == "toggle_prefs" {
            op_name.append("toggle_prefs");
            if st.nav != chat_state::NAV_ACTIVITY { let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_ACTIVITY); }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACTIVITY_PREFS);
        } else if cmd == "open_chat_room" {
            op_name.append("open_chat_room");
            let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS);
            mobile_nav::nav_reset(mui.nav, mobile_nav::SCREEN_CHAT);
        } else if cmd == "send_empty" {
            op_name.append("send_empty");
            let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS);
            st.in_composer.clear();
            st.in_composer.append("   ");
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEND_MSG);
        } else if starts_with(cmd, "send ") {
            op_name.append("send_msg");
            let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS);
            st.in_composer.clear();
            let payload = trim(cmd[5..]);
            if payload.len > 0 { st.in_composer.append(payload); }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEND_MSG);
        } else if cmd == "toggle_preview" {
            op_name.append("toggle_preview");
            st.notify_preview = !st.notify_preview;
        } else if cmd == "chat_filter_unread" {
            op_name.append("chat_filter_unread");
            let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS);
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FILTER_BASE + 1);
        } else if cmd == "chat_filter_all" {
            op_name.append("chat_filter_all");
            let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS);
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FILTER_BASE);
        } else if cmd == "mobile_settings_feed" {
            op_name.append("mobile_settings_feed");
            mui.settings_sub = 4;
            mobile_nav::nav_reset(mui.nav, mobile_nav::SCREEN_SETTINGS_DETAIL);
        } else if cmd == "nav_work" {
            op_name.append("nav_work");
            accepted = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_KCODE);
        } else if cmd == "work_pop_access" {
            op_name.append("work_pop_access");
            if st.nav != chat_state::NAV_KCODE { let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_KCODE); }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kcode_work_ui::ACT_POP_ACCESS);
        } else if cmd == "work_pop_model" {
            op_name.append("work_pop_model");
            if st.nav != chat_state::NAV_KCODE { let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_KCODE); }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kcode_work_ui::ACT_POP_MODEL);
        } else if cmd == "work_pop_esc" {
            op_name.append("work_pop_esc");
            if st.nav != chat_state::NAV_KCODE { let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_KCODE); }
            let _ = kchat_ui::handle_action(st, wsc, active_field, kcode_work_ui::ACT_POP_ACCESS);
            accepted = kcode_work_ui::handle_escape(kcode_workbench::g_wb, active_field);
        } else if cmd == "work_inspector" {
            op_name.append("work_inspector");
            if st.nav != chat_state::NAV_KCODE { let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_KCODE); }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kcode_work_ui::ACT_DRAWER_TOGGLE);
        } else if cmd == "work_resize_wide" {
            op_name.append("work_resize_wide");
            kcode_workbench::set_inspector_width(kcode_workbench::g_wb, 999.0);
        } else if cmd == "work_resize_narrow" {
            op_name.append("work_resize_narrow");
            kcode_workbench::set_inspector_width(kcode_workbench::g_wb, 100.0);
        } else if cmd == "work_plan_toggle" {
            op_name.append("work_plan_toggle");
            if st.nav != chat_state::NAV_KCODE { let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_KCODE); }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kcode_work_ui::ACT_PLAN_MODE_TOGGLE);
        } else if cmd == "work_settings" {
            op_name.append("work_settings");
            if st.nav != chat_state::NAV_KCODE { let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_KCODE); }
            accepted = kchat_ui::handle_action(st, wsc, active_field, kcode_work_ui::ACT_SETTINGS_TOGGLE);
        } else {
            op_name.append("noop");
            accepted = false;
        }

        let d_saved = chat_state::activity_bookmarked_count(st) - prev_saved;
        let d_msgs = st.messages.len - prev_msgs;
        ok_d = check_desktop_frame(st, active_field, d_fab, d_leak);
        ok_m = check_mobile_frame(st, mui, m_fab, m_leak, m_hits, m_cmds);
        emit_state(step, ok_d && ok_m, st, mui, d_fab, m_fab, d_leak || m_leak, verify_contrast(st), m_hits, m_cmds, op_name[..], accepted, d_saved, d_msgs);
    }
}
