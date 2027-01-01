// KChat Pure-K Mobile Entry Point (Android NDK Bionic + iOS UIKit + KMobile Studio).
// Zero WebView, zero HTML/JS, zero OpenSSL, zero desktop kgpui/SDL3 imports.
// Shares 100% of KChat's pure-K domain, application (KChatState), and network infrastructure.

import std;
import ffi;
import os;
import src.domain.message;
import src.domain.chat_links;
import src.domain.thumbnail;
import src.domain.media_queue;
import src.domain.emoji_catalog;
import src.domain.translator;
import src.domain.link_preview;
import src.domain.mobile_nav;
import src.domain.mobile_input;
import src.domain.mobile_motion;
import src.domain.mobile_qr;
import src.domain.qr_album;
import src.domain.release_info;
import src.infrastructure.preferences;
import src.infrastructure.attachments;
import src.infrastructure.http_bridge;
import src.infrastructure.updater;
import src.infrastructure.api_client;
import src.infrastructure.ws_client;
import src.infrastructure.async_net;
import src.application.wallet_backup;
import src.application.mobile_media;
import src.application.draft_transfer;
import src.application.chat_state;
import src.application.pay_controller;
import src.domain.crypto_pay;
import src.application.mobile_unread;
import src.application.mobile_mentions;
import src.application.mobile_editor;
import src.application.mobile_dictation;
import src.domain.voice;
import src.application.mobile_delivery;
import src.application.mobile_document;
import src.application.mobile_feedback;
import src.application.mobile_profile;
import src.application.mobile_push;
import src.application.settings_delivery;
import src.application.mobile_group_edit;
import src.application.mobile_members;
import src.application.mobile_devices;
import src.application.mobile_qr_login;
import src.application.mobile_contacts;
import src.application.mobile_drafts;
import src.application.mobile_session;
import src.application.mobile_recovery;
import src.application.update_status;
import src.application.ordered_forward;
import src.infrastructure.draft_writer;
import src.interfaces.mobile_host;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_theme;
import src.interfaces.mobile_aurora;
import src.interfaces.mobile_ui_chat;
import src.interfaces.mobile_ui_tabs;
import src.interfaces.mobile_ui;

// Global mobile runtime state (keep scalar g_booted at global slot 0 before root structs!)
var g_booted:       bool                        = false;
var g_pressed_link: u8[>..] = [];
var g_pressed_member: mobile_members::Selection = mobile_members::Selection { .. };
var g_pressed_delivery: mobile_delivery::Selection = mobile_delivery::Selection { .. };
var g_net_started:  bool                        = false;
var g_in_bg:        bool                        = false;
var g_brands_uploaded: bool                     = false;
var g_portrait_serial: i64                      = 0;
var g_st:           chat_state::KChatState      = chat_state::KChatState { .. };
var g_writer: draft_writer::Writer = draft_writer::Writer { .. };
var g_store: mobile_drafts::Store = mobile_drafts::Store { .. };
var g_wsc:          ws_client::WsClient         = ws_client::WsClient { .. };
var g_net:          async_net::Worker           = async_net::Worker { .. };
var g_ui:           mobile_theme::MobileUiState = mobile_theme::MobileUiState { .. };
var g_fb:           mobile_kmob::FrameBuilder   = mobile_kmob::FrameBuilder { .. };
var g_frame_buf:    u8[>..]                     = [];
var g_url_buf:      u8[..256]                   = "";

// Session & prefs persistence mirrors
var g_session_store = mobile_recovery::Store { .. };
var g_recovery = mobile_recovery::Recovery { .. };
var g_last_badge_cnt:   i64                     = -1;
var g_notify_seq:       i32                     = 1;
var g_exit_warning_ms: i64 = 0;

// Staged async_net stream buffers
var g_staged_friends:   api_client::UserItem[>..]  = [];
var g_staged_requests:  api_client::UserItem[>..]  = [];
var g_staged_contacts_seq: i64                     = 0;
var g_staged_groups:    api_client::GroupItem[>..] = [];
var g_staged_groups_seq: i64                       = 0;
var g_staged_search:    api_client::UserItem[>..]  = [];
var g_staged_search_seq: i64                       = 0;
var g_staged_blocked:   api_client::UserItem[>..]  = [];
var g_staged_blocked_seq: i64                      = 0;
var g_staged_sessions:  api_client::SessionItem[>..] = [];
var g_staged_sessions_seq: i64                     = 0;
var g_staged_members:   api_client::UserItem[>..]  = [];
var g_staged_members_seq: i64                      = 0;
var g_staged_pay_ledger: chat_state::PayLedgerItem[>..] = [];
var g_staged_pay_seq:   i64                        = 0;
var g_contacts_inflight:  bool                     = false;

// Pending media download tracking
var g_img_dl_mid:       u8[..128]               = "";
var g_img_dl_active:    bool                    = false;
var g_last_img_bytes:   u8[>..]                 = [];
var g_pending_perm_action: i32                  = 0; // 1=camera, 3=voice_hold
var g_pending_perm_req_id: i32                  = 0;
var g_voice_press_pending: bool                 = false;
var g_voice_resume_after_permission: bool       = false;
var g_voice_resume_attempt_ms: i64              = 0;
var g_record_selection = mobile_media::Selection { .. };
var g_upd_dl_start_ms:  i64                     = 0;
var g_system_motion_disabled: bool              = false;

// Route & tab transition change detectors (guarantees 100% of 18 screens animate automatically!)
var g_last_screen:       i32                    = mobile_nav::SCREEN_AUTH;
var g_last_nav_depth:    i32                    = 1;
var g_last_tab:          i32                    = mobile_nav::TAB_CHATS;
var g_last_contacts_sub: i32                    = chat_state::TAB_FRIENDS;

const MOBILE_AUTO_UPDATE_DELAY_MS:    i64 = 1800;
const MOBILE_AUTO_UPDATE_INTERVAL_MS: i64 = 1800000;
const MOBILE_AUTO_UPDATE_RETRY_MS:    i64 = 60000;

// Live procedural aurora & PC-aligned heat-pill shader buffers (active only during Intro/Auth)
var g_aurora_bg_buf:       u8[>..]              = [];
var g_heat_pill_buf:       u8[>..]              = [];
var g_last_bg_upload_ms:   i64                  = 0;
var g_last_heat_upload_ms: i64                  = 0;
var g_last_bg_mode:        i32                  = -1;
var g_last_heat_pressed:   bool                 = false;

fn apply_system_motion_setting(disabled: bool) {
    if disabled {
        g_system_motion_disabled = true;
        g_st.reduced_motion = true;
        return;
    }
    if !g_system_motion_disabled { return; }
    g_system_motion_disabled = false;
    let dir = preferences::directory();
    var prefs = preferences::Desktop { .. };
    if dir.len > 0 && preferences::load(dir[..], prefs) { g_st.reduced_motion = prefs.reduced_motion; }
}

fn copy_c_utf8(ptr: u64, len: i32, out: u8[>..]&) {
    out.clear();
    if ptr == 0 || len <= 0 { return; }
    let n = if len > 8192 { 8192 } else { len };
    for i in n { out.push(ffi::load_u8(ptr + (i as u64))); }
}

fn pop_utf8_fixed64(buf: u8[..64]&) {
    while buf.len > 0 { let last = buf[buf.len - 1]; buf.pop(); if (last & 0xc0) != 0x80 { break; } }
}
fn pop_utf8_fixed128(buf: u8[..128]&) {
    while buf.len > 0 { let last = buf[buf.len - 1]; buf.pop(); if (last & 0xc0) != 0x80 { break; } }
}
fn pop_utf8_fixed256(buf: u8[..256]&) {
    while buf.len > 0 { let last = buf[buf.len - 1]; buf.pop(); if (last & 0xc0) != 0x80 { break; } }
}
fn pop_utf8_fixed512(buf: u8[..512]&) {
    while buf.len > 0 { let last = buf[buf.len - 1]; buf.pop(); if (last & 0xc0) != 0x80 { break; } }
}
fn pop_utf8_fixed2048(buf: u8[..2048]&) {
    while buf.len > 0 { let last = buf[buf.len - 1]; buf.pop(); if (last & 0xc0) != 0x80 { break; } }
}

fn append_fixed64(dst: u8[..64]&, s: const u8[:]) {
    let rem = 64 - dst.len;
    if rem <= 0 || s.len == 0 { return; }
    let n = chat_state::text_prefix(s, rem);
    if n > 0 { dst.append(s[..n]); }
}
fn append_fixed128(dst: u8[..128]&, s: const u8[:]) {
    let rem = 128 - dst.len;
    if rem <= 0 || s.len == 0 { return; }
    let n = chat_state::text_prefix(s, rem);
    if n > 0 { dst.append(s[..n]); }
}
fn append_fixed256(dst: u8[..256]&, s: const u8[:]) {
    let rem = 256 - dst.len;
    if rem <= 0 || s.len == 0 { return; }
    let n = chat_state::text_prefix(s, rem);
    if n > 0 { dst.append(s[..n]); }
}
fn append_fixed512(dst: u8[..512]&, s: const u8[:]) {
    let rem = 512 - dst.len;
    if rem <= 0 || s.len == 0 { return; }
    let n = chat_state::text_prefix(s, rem);
    if n > 0 { dst.append(s[..n]); }
}
fn append_fixed2048(dst: u8[..2048]&, s: const u8[:]) {
    let rem = 2048 - dst.len;
    if rem <= 0 || s.len == 0 { return; }
    let n = chat_state::text_prefix(s, rem);
    if n > 0 { dst.append(s[..n]); }
}

fn make_mobile_prefs(st: const chat_state::KChatState&) -> preferences::Desktop {
    var p = preferences::Desktop {
        dark: st.dark,
        zh: st.zh,
        reduced_motion: st.reduced_motion,
        modified_return: st.modified_return,
        accent: st.accent,
        lang_manual: st.lang_manual,
        notify_sound: st.notify_sound,
        notify_dnd: st.notify_dnd,
        theme_mode: st.theme_mode,
        font_size_level: st.font_size_level,
        compact_density: st.compact_density,
        sidebar_width: st.sidebar_width,
        composer_height: st.composer_height,
        notify_preview: st.notify_preview,
        notify_dock_badge: st.notify_dock_badge,
        notify_mention_only: st.notify_mention_only,
        intro_seen: st.intro_seen,
        notify_sound_name: st.notify_sound_name,
        lang: st.lang,
        rtl_mode: st.rtl_mode,
        voice_auto_translate: st.voice_auto_translate,
        ..
    };
    p.device_id = st.device_id;
    p.server_url = st.in_server;
    if st.route_server.len > 0 { p.route_server = st.route_server; p.route_alias = st.in_org; }
    p.zhipu_api_key = st.zhipu_api_key;
    return p;
}

fn save_mobile_prefs() {
    if g_st.demo { return; }
    let dir = preferences::directory();
    if dir.len == 0 { return; }
    let saved = preferences::save(dir[..], make_mobile_prefs(g_st));
    if !sync_alert_mode() || !saved {
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Couldn't save all local settings", "部分本机设置未能保存"));
    }
}

fn sync_alert_mode() -> bool {
    return g_st.demo || g_ui.sandbox_dir.len == 0 ||
        mobile_push::sync_alert(g_ui.sandbox_dir[..], g_st.notify_sound, g_st.notify_dnd, g_st.notify_mention_only);
}

fn save_mobile_prefs_and_sync() {
    save_mobile_prefs();
    if !g_st.demo && g_st.session.active { g_st.settings_sync_dirty = true; }
}

fn save_mobile_session_if_changed(force: bool = false) {
    if g_st.demo { return; }
    if !g_st.session.active && g_session_store.needs_clear && !g_session_store.clearing && mobile_host::is_android_host() {
        mobile_push::retire(g_ui.push, g_ui.sandbox_dir[..]);
    }
    let had_error = g_session_store.delay_ms > 0;
    if !mobile_recovery::flush(g_session_store, g_st, preferences::directory(), ws_client::mono_ms(), force) && !had_error {
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Could not save sign-in changes. Retrying…", "登录状态保存失败，正在重试…"));
    }
}

fn show_recovery() {
    g_ui.recovering = g_recovery.active;
    g_ui.recovery_waiting = g_recovery.active && g_recovery.request == 0 && g_recovery.delay_ms > 0;
    if !g_ui.recovery_waiting { g_ui.recovery_error.clear(); }
}

fn start_mobile_store() {
    let base = preferences::directory();
    if !mobile_drafts::start(g_store, g_writer, g_st, base[..]) {
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Local drafts unavailable", "本地草稿暂不可用"));
    }
}

fn ensure_net_started() {
    if g_net_started || g_st.demo { return; }
    let tmp_base = if g_ui.sandbox_dir.len > 0 { g_ui.sandbox_dir[..] } else { "" };
    async_net::start(g_net, tmp_base);
    g_net_started = true;
    g_st.async_net_enabled = true;
}

fn boot_mobile(demo: bool) {
    if g_booted && !demo { return; }
    g_booted = true;
    g_wsc.nonblocking_tx = mobile_host::is_mobile_host();
    g_st.wallet_platform.clear();
    g_st.wallet_platform.append(mobile_host::wallet_platform());
    // Wire Android/iOS native TLS 1.3 HTTPS + streaming package download + platform target before any network call
    http_bridge::set_mobile_http(mobile_host::http_request_ptr());
    updater::set_mobile_download_fn(mobile_host::download_file_ptr());
    var abi_raw: u8[>..] = [];
    var target_norm: u8[>..] = [];
    if mobile_host::primary_abi(abi_raw) {
        let host_plat = if starts_with(abi_raw[..], "ios") || mobile_host::is_ios_host() { "ios" } else { "android" };
        if release_info::normalize_target(host_plat, abi_raw[..], target_norm) {
            updater::set_target_override(target_norm[..]);
        }
    } else if mobile_host::is_ios_host() {
        updater::set_target_override("ios-arm64");
    } else if mobile_host::is_android_host() {
        updater::set_target_override("android-arm64");
    }
    chat_state::set256(g_st.in_server, chat_state::DEFAULT_SERVER_URL);
    g_st.theme_mode = 0;
    g_st.dark = g_ui.sys_dark;
    g_st.font_size_level = 1;
    g_st.update_next_auto_ms = ws_client::mono_ms() + MOBILE_AUTO_UPDATE_DELAY_MS;
    mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_AUTH);

    if demo {
        chat_state::seed_demo_state(g_st);
        g_st.theme_mode = 0;
        g_st.dark = g_ui.sys_dark;
        g_st.font_size_level = 1;
        mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
        g_ui.tab = mobile_nav::TAB_CHATS;
        g_last_screen = mobile_nav::SCREEN_TABS;
        g_last_nav_depth = 1;
        g_last_tab = mobile_nav::TAB_CHATS;
        g_last_contacts_sub = g_st.contacts_tab;
        return;
    }

    var mshot: u8[>..] = [];
    if env("KCHAT_MOBILE_PAY_SHOT", mshot) && mshot.len > 0 {
        chat_state::seed_demo_state(g_st);
        g_st.zh = true;
        g_st.dark = false;
        g_st.theme_mode = 2;
        g_st.intro_seen = true;
        g_ui.intro_active = false;
        g_ui.intro_leaving = false;
        mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_CHAT);
        g_ui.motion.page_mode = mobile_motion::TRANS_NONE;
        g_ui.motion.page_p = 1000;
        if mshot[..] == "1" {
            // 1v1 chat with both Transfer & Red Packet cards + '+' drawer open showing 红包 & 转账
            pay_controller::open_send_transfer(g_st);
            g_st.pay_amount_in.append("12.50");
            g_st.pay_memo_in.append("晚餐AA");
            let _ = pay_controller::submit_transfer(g_st, g_wsc);
            pay_controller::open_send_red_packet(g_st);
            g_st.pay_amount_in.append("8.88");
            g_st.pay_memo_in.append("恭喜发财，大吉大利");
            let _ = pay_controller::submit_red_packet(g_st, g_wsc);
            g_st.toast_text.clear(); g_st.toast_until = 0;
            g_ui.plus_sheet_open = true;
            g_ui.motion.plus_p = 1000;
        } else if mshot[..] == "2" {
            pay_controller::open_send_transfer(g_st);
            g_st.pay_amount_in.append("12.50");
            g_st.pay_memo_in.append("晚餐AA");
        } else if mshot[..] == "3" {
            pay_controller::open_send_transfer(g_st);
            pay_controller::open_wallet_summary(g_st);
        } else if mshot[..] == "4" {
            pay_controller::open_send_transfer(g_st);
            g_st.pay_amount_in.append("12.50");
            g_st.pay_memo_in.append("晚餐AA");
            let _ = pay_controller::submit_transfer(g_st, g_wsc);
            g_st.toast_text.clear(); g_st.toast_until = 0;
            let idx = g_st.messages.len - 1;
            var tid: u8[>..] = [];
            if json_codec::body_str(g_st.messages[idx].raw_content[..], "transfer_id", tid) {
                let _ = pay_controller::open_transfer_detail(g_st, tid[..]);
            }
        } else if mshot[..] == "5" {
            chat_state::select_conversation(g_st, g_wsc, "grp_core", 2);
            pay_controller::open_send_red_packet(g_st);
            g_st.pay_amount_in.append("30.00");
            g_st.pay_count_in.clear(); g_st.pay_count_in.append("3");
            g_st.pay_memo_in.append("发版大吉，大家辛苦了");
        } else if mshot[..] == "6" {
            chat_state::select_conversation(g_st, g_wsc, "grp_core", 2);
            pay_controller::open_send_red_packet(g_st);
            g_st.pay_amount_in.append("30.00");
            g_st.pay_count_in.clear(); g_st.pay_count_in.append("3");
            g_st.pay_memo_in.append("发版大吉，大家辛苦了");
            let _ = pay_controller::submit_red_packet(g_st, g_wsc);
            g_st.toast_text.clear(); g_st.toast_until = 0;
            let idx = g_st.messages.len - 1;
            var pid: u8[>..] = [];
            if json_codec::body_str(g_st.messages[idx].raw_content[..], "packet_id", pid) {
                let _ = pay_controller::open_red_packet(g_st, pid[..]);
            }
        } else if mshot[..] == "7" {
            chat_state::select_conversation(g_st, g_wsc, "grp_core", 2);
            pay_controller::open_send_red_packet(g_st);
            g_st.pay_amount_in.append("30.00");
            g_st.pay_count_in.clear(); g_st.pay_count_in.append("3");
            g_st.pay_memo_in.append("发版大吉，大家辛苦了");
            let _ = pay_controller::submit_red_packet(g_st, g_wsc);
            let idx = g_st.messages.len - 1;
            var pid: u8[>..] = [];
            if json_codec::body_str(g_st.messages[idx].raw_content[..], "packet_id", pid) {
                let _ = pay_controller::open_red_packet(g_st, pid[..]);
                let _ = pay_controller::claim_red_packet(g_st, g_wsc);
            }
            g_st.toast_text.clear(); g_st.toast_until = 0;
        }
        return;
    }

    g_st.intro_seen = false;
    g_ui.intro_active = false;
    g_ui.intro_leaving = false;
    g_last_bg_mode = -1;
    g_last_bg_upload_ms = 0;
    g_last_heat_upload_ms = 0;

    let dir = preferences::directory();
    var prefs = preferences::Desktop { .. };
    if dir.len > 0 && preferences::load(dir[..], prefs) {
        g_st.dark = prefs.dark;
        g_st.theme_mode = prefs.theme_mode;
        g_st.accent = prefs.accent;
        g_st.font_size_level = mobile_nav::clamp_font_level(prefs.font_size_level);
        g_st.notify_sound = prefs.notify_sound;
        g_st.notify_sound_name = prefs.notify_sound_name;
        g_st.notify_dock_badge = prefs.notify_dock_badge;
        g_st.modified_return = prefs.modified_return;
        g_st.sidebar_width = prefs.sidebar_width;
        g_st.composer_height = prefs.composer_height;
        g_st.notify_mention_only = prefs.notify_mention_only;
        g_st.voice_auto_translate = prefs.voice_auto_translate;
        g_st.reduced_motion = prefs.reduced_motion;
        g_st.compact_density = prefs.compact_density;
        g_st.notify_dnd = prefs.notify_dnd;
        g_st.notify_preview = prefs.notify_preview;
        g_st.zhipu_api_key = prefs.zhipu_api_key;
        g_st.intro_seen = prefs.intro_seen;
        if prefs.device_id.len > 0 { g_st.device_id = prefs.device_id; }
        if prefs.server_url.len > 0 { chat_state::apply_saved_gateway(g_st, prefs.server_url[..]); }
        chat_state::remember_route(g_st,prefs.route_server[..],prefs.route_alias[..]);
        chat_state::set_language(g_st, prefs.lang, prefs.lang_manual);
        chat_state::set_rtl_mode(g_st, prefs.rtl_mode);
        if g_st.theme_mode == 0 { g_st.dark = g_ui.sys_dark; }
    } else {
        chat_state::set_language(g_st, message::LANG_ZH, false);
        chat_state::set_rtl_mode(g_st, message::RTL_AUTO);
    }
    if !sync_alert_mode() {
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Couldn't apply notification settings", "未能应用通知设置"));
    }
    if g_st.device_id.len == 0 {
        let gen = str("kchat-mobile-", ws_client::now_ms());
        chat_state::set64(g_st.device_id, gen[..]);
    }

    ensure_net_started();

    var saved = preferences::SavedSession { .. };
    if dir.len > 0 && preferences::load_session(dir[..], saved) {
        if !chat_state::migrate_gateway(dir[..], prefs, saved, true) {
            chat_state::set256(g_st.auth_error, message::tr(g_st.zh, "Could not migrate saved login.", "无法迁移已保存的登录状态。"));
        } else if mobile_recovery::begin(g_recovery, saved, g_net.auth_seq) {
            chat_state::remember_route(g_st,saved.server_url[..],saved.org_id[..]);
            mobile_recovery::pump(g_recovery, g_st, g_net, ws_client::mono_ms());
            show_recovery();
        }
    }
    if !g_st.session.active {
        let now = ws_client::now_ms();
        g_ui.now_ms = now;
        g_ui.auth_started_ms = now;
        if !g_recovery.active && dir.len > 0 && !g_st.intro_seen && !g_st.reduced_motion {
            g_ui.intro_active = true;
            g_ui.intro_leaving = false;
            g_ui.intro_started_ms = now;
            // Mark seen & persist immediately in writable sandbox so splash plays strictly once
            g_st.intro_seen = true;
            save_mobile_prefs();
        }
        g_st.health_check_pending = !g_recovery.active;
        pump_aurora_shaders();
    }
    g_last_screen = if g_st.session.active { mobile_nav::nav_current(g_ui.nav) } else { mobile_nav::SCREEN_AUTH };
    g_last_nav_depth = g_ui.nav.depth;
    g_last_tab = g_ui.tab;
    g_last_contacts_sub = g_st.contacts_tab;
}

var g_editor = mobile_editor::Session { .. };
var g_dictation = mobile_dictation::Pending { .. };

fn group_field(field: i32) -> bool {
    return field == mobile_theme::MFLD_GRP_NICK || field == mobile_theme::MFLD_GRP_ANNOUNCE || field == mobile_theme::MFLD_GROUP_TITLE;
}

fn group_input(kind: i32) -> i32 {
    if kind == async_net::REQ_GROUP_TITLE { return mobile_theme::MFLD_GROUP_TITLE; }
    if kind == async_net::REQ_GROUP_NOTICE { return mobile_theme::MFLD_GRP_ANNOUNCE; }
    return mobile_theme::MFLD_GRP_NICK;
}

fn finish_group_edit() {
    let kind = g_ui.group_edit.kind;
    let _ = pop_mobile_screen();
    chat_state::notify_toast(g_st,if kind == async_net::REQ_GROUP_TITLE { message::tr(g_st.zh,"Group name updated","群名称已更新") }
        else if kind == async_net::REQ_GROUP_NOTICE { message::tr(g_st.zh,"Notice updated","群公告已更新") }
        else { message::tr(g_st.zh,"Alias updated","群昵称已更新") });
}

fn submit_group_change() {
    let mute = g_ui.group_edit.kind == async_net::REQ_GROUP_MUTE;
    if !mobile_group_edit::current(g_ui.group_edit,g_st,g_net.auth_seq) ||
       !mobile_group_edit::can_save(g_ui.group_edit,g_st,g_ui.group_edit.draft[..]) { return; }
    if g_st.demo {
        mobile_group_edit::apply(g_ui.group_edit,g_st);
        if mute { g_ui.group_edit = mobile_group_edit::Editor { .. }; }
        else { finish_group_edit(); }
    } else if async_net::request_group_edit(g_net,g_st.session.server_url[..],g_st.session.app_key[..],
        g_st.session.authorization[..],g_ui.group_edit.group[..],g_ui.group_edit.kind,trim(g_ui.group_edit.draft[..])) {
        g_ui.group_edit.seq = g_net.group_edit_seq;
        g_ui.group_edit.failed = false;
    } else if mute {
        g_ui.group_edit = mobile_group_edit::Editor { .. };
        chat_state::notify_toast(g_st,message::tr(g_st.zh,"Could not update group","群设置更新失败，请重试"));
    } else { g_ui.group_edit.failed = true; }
}

fn flush_ime_composing() {
    if g_ui.focused_field == mobile_theme::MFLD_NONE || g_ui.ime_composing.len == 0 { return; }
    let pending = g_ui.ime_composing;
    g_ui.ime_composing.clear();
    if g_ui.focused_field == mobile_theme::MFLD_COMPOSER {
        composer_append(pending[..]);
        g_st.drafts_dirty = true;
        if g_st.draft_tr_open { let _ = chat_state::schedule_draft_retranslate(g_st,g_ui.now_ms); }
    } else {
        commit_non_composer_text(g_ui.focused_field, pending[..]);
    }
}

fn focus_field(fld: i32) {
    if fld != g_ui.focused_field {
        g_editor.active = false;
        g_ui.restart_input = true;
        flush_ime_composing();
    }
    g_ui.focused_field = fld;
    if fld != mobile_theme::MFLD_NONE && fld != mobile_theme::MFLD_EMOJI_SEARCH {
        g_ui.plus_sheet_open = false;
        g_ui.emoji_sheet_open = false;
    }
}

fn open_mentions() {
    if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_CHAT || g_ui.multi_select_mode ||
       g_ui.ime_composing.len > 0 || !mobile_mentions::begin(g_ui.picker,g_st,g_net.auth_seq) { return; }
    g_ui.mention_bar_open = false;
    g_ui.list_scroll_y = 0;
    g_ui.scroll_vel = 0;
    focus_field(mobile_theme::MFLD_NONE);
    let _ = mobile_nav::nav_push(g_ui.nav,mobile_nav::SCREEN_MENTIONS);
}

fn close_mentions(selected: bool) {
    mobile_mentions::close(g_ui.picker);
    g_ui.list_scroll_y = 0;
    g_ui.scroll_vel = 0;
    let _ = mobile_nav::nav_pop(g_ui.nav);
    g_ui.mention_bar_open = !selected && mobile_mentions::marker(g_st);
    focus_field(mobile_theme::MFLD_COMPOSER);
    g_ui.restart_input = true;
}

fn composer_append(txt: const u8[:]) {
    let _ = mobile_editor::insert(g_st,txt);
    g_ui.mention_bar_open = false;
}

fn composer_deleted() {
    chat_state::trim_mentions(g_st,g_st.in_composer.len);
    chat_state::reset_cursor(g_st);
    g_st.drafts_dirty = true;
    g_ui.mention_bar_open = false;
}

fn commit_non_composer_text(f: i32, txt: const u8[:]) {
    if txt.len == 0 { return; }
    if f == mobile_theme::MFLD_WALLET { append_fixed128(g_st.in_password,txt); g_st.auth_error.clear(); }
    else if f == mobile_theme::MFLD_CONFIRM { append_fixed128(g_st.in_confirm,txt); g_st.auth_error.clear(); }
    else if f == mobile_theme::MFLD_SERVER_URL {
        append_fixed256(g_st.in_server, txt);
    } else if f == mobile_theme::MFLD_SEARCH || f == mobile_theme::MFLD_USER_FIND {
        append_fixed128(g_st.in_search, txt);
    } else if f == mobile_theme::MFLD_MENTION {
        append_fixed128(g_ui.picker.query,txt);
        g_ui.list_scroll_y = 0;
        g_ui.scroll_vel = 0;
    } else if f == mobile_theme::MFLD_MEMBER_SEARCH {
        append_fixed2048(g_ui.member_query,txt);
        g_ui.list_scroll_y = 0;
        g_ui.scroll_vel = 0;
    } else if f == mobile_theme::MFLD_FEEDBACK {
        mobile_feedback::insert(g_ui.feedback,txt);
        g_ui.feedback.follow = true;
    } else if f == mobile_theme::MFLD_GROUP_NAME {
        append_fixed128(g_st.in_group_name, txt);
    } else if f == mobile_theme::MFLD_ZHIPU_KEY {
        append_fixed128(g_st.in_zhipu_key, txt);
    } else if f == mobile_theme::MFLD_EMOJI_SEARCH {
        append_fixed64(g_ui.emoji_query, txt);
    } else if f == mobile_theme::MFLD_MY_NICK {
        append_fixed128(g_st.in_nick, txt);
    } else if group_field(f) {
        mobile_group_edit::insert(g_ui.group_edit,txt);
    } else if f == mobile_theme::MFLD_GREET {
        append_fixed128(g_ui.greet_text, txt);
    } else if f == mobile_theme::MFLD_CONTACT_REMARK {
        append_fixed128(g_st.contact_note, txt);
    } else if f == mobile_theme::MFLD_PAY_AMOUNT {
        for b in txt { if g_st.pay_amount_in.len < 32 { g_st.pay_amount_in.push(b); } }
    } else if f == mobile_theme::MFLD_PAY_COUNT {
        for b in txt { if g_st.pay_count_in.len < 16 { g_st.pay_count_in.push(b); } }
    } else if f == mobile_theme::MFLD_PAY_MEMO {
        append_fixed128(g_st.pay_memo_in, txt);
    } else if f == mobile_theme::MFLD_PAY_PASS {
        append_fixed128(g_st.pay_pass_in, txt);
    }
}

fn commit_text_to_focused(txt: const u8[:]) {
    if txt.len == 0 { return; }
    let f = g_ui.focused_field;
    if f == mobile_theme::MFLD_COMPOSER {
        let before = g_st.in_composer.len;
        composer_append(txt);
        g_st.drafts_dirty = true;
        if g_st.active_ch_type == 2 && txt == "@" && before < g_st.in_composer.len { open_mentions(); }
        if g_st.draft_tr_open { let _ = chat_state::schedule_draft_retranslate(g_st, g_ui.now_ms); }
        if g_st.session.active && !g_st.demo { chat_state::send_typing(g_st, g_wsc); }
    } else {
        commit_non_composer_text(f, txt);
    }
}

fn backspace_focused() {
    if g_ui.ime_composing.len > 0 { pop_utf8_fixed256(g_ui.ime_composing); return; }
    let f = g_ui.focused_field;
    if f == mobile_theme::MFLD_COMPOSER {
        if !mobile_editor::erase(g_st,false) { return; }
        g_st.drafts_dirty = true;
        g_ui.mention_bar_open = false;
        if g_st.in_composer.len == 0 { g_ui.mention_bar_open = false; chat_state::clear_draft_translation(g_st); }
        else if g_st.draft_tr_open { let _ = chat_state::schedule_draft_retranslate(g_st, g_ui.now_ms); }
    } else if f == mobile_theme::MFLD_WALLET { pop_utf8_fixed128(g_st.in_password); }
    else if f == mobile_theme::MFLD_CONFIRM { pop_utf8_fixed128(g_st.in_confirm); }
    else if f == mobile_theme::MFLD_SERVER_URL { pop_utf8_fixed256(g_st.in_server); }
    else if f == mobile_theme::MFLD_SEARCH || f == mobile_theme::MFLD_USER_FIND { pop_utf8_fixed128(g_st.in_search); }
    else if f == mobile_theme::MFLD_MENTION { pop_utf8_fixed128(g_ui.picker.query); g_ui.list_scroll_y = 0; g_ui.scroll_vel = 0; }
    else if f == mobile_theme::MFLD_MEMBER_SEARCH { pop_utf8_fixed2048(g_ui.member_query); g_ui.list_scroll_y = 0; g_ui.scroll_vel = 0; }
    else if f == mobile_theme::MFLD_FEEDBACK && g_ui.feedback.seq == 0 {
        pop_utf8_fixed2048(g_ui.feedback.draft);
        g_ui.feedback.overflow = false;
        g_ui.feedback.failed = false;
        g_ui.feedback.follow = true;
    }
    else if f == mobile_theme::MFLD_GROUP_NAME { pop_utf8_fixed128(g_st.in_group_name); }
    else if f == mobile_theme::MFLD_ZHIPU_KEY { pop_utf8_fixed128(g_st.in_zhipu_key); }
    else if f == mobile_theme::MFLD_EMOJI_SEARCH { pop_utf8_fixed64(g_ui.emoji_query); }
    else if f == mobile_theme::MFLD_MY_NICK { pop_utf8_fixed128(g_st.in_nick); }
    else if group_field(f) && g_ui.group_edit.seq == 0 {
        pop_utf8_fixed2048(g_ui.group_edit.draft);
        g_ui.group_edit.overflow = false;
        g_ui.group_edit.failed = false;
        g_ui.group_edit.follow = true;
    }
    else if f == mobile_theme::MFLD_GREET { pop_utf8_fixed128(g_ui.greet_text); }
    else if f == mobile_theme::MFLD_CONTACT_REMARK { pop_utf8_fixed128(g_st.contact_note); }
    else if f == mobile_theme::MFLD_PAY_AMOUNT { if g_st.pay_amount_in.len > 0 { g_st.pay_amount_in.resize(g_st.pay_amount_in.len - 1, 0); } }
    else if f == mobile_theme::MFLD_PAY_COUNT { if g_st.pay_count_in.len > 0 { g_st.pay_count_in.resize(g_st.pay_count_in.len - 1, 0); } }
    else if f == mobile_theme::MFLD_PAY_MEMO { pop_utf8_fixed128(g_st.pay_memo_in); }
    else if f == mobile_theme::MFLD_PAY_PASS { pop_utf8_fixed128(g_st.pay_pass_in); }
}

fn open_profile_card(uid: const u8[:], fallback_name: const u8[:]) {
    chat_state::set128(g_ui.profile_uid, uid);
    let fnk = chat_state::friend_nickname(g_st, uid);
    let base_name = if uid == g_st.session.user_id[..] {
        g_st.session.nickname[..]
    } else if fnk.len > 0 {
        fnk
    } else if fallback_name.len > 0 {
        fallback_name
    } else {
        uid
    };
    chat_state::set128(g_ui.profile_name, base_name);
    if uid == g_st.session.user_id[..] {
        if g_ui.nickname_change.seq == 0 { g_st.in_nick = g_st.session.nickname; }
        g_st.contact_note.clear();
    } else {
        chat_state::set128(g_st.contact_note, chat_state::friend_remark(g_st, uid));
    }
    focus_field(mobile_theme::MFLD_NONE);
    let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_PROFILE_CARD);
}


fn trigger_send_composer() {
    if chat_state::speech_blocked(g_st) { return; }
    if g_ui.focused_field == mobile_theme::MFLD_EMOJI_SEARCH { close_emoji_picker(); }
    if g_ui.ime_composing.len > 0 {
        composer_append(g_ui.ime_composing[..]);
        g_ui.ime_composing.clear();
    }
    let files = chat_state::draft_attachment_count(g_st) > 0;
    if trim(g_st.in_composer[..]).len == 0 && !files { return; }
    if files && g_st.demo {
        chat_state::notify_toast(g_st,message::tr(g_st.zh,"Sign in to send attachments","登录后可发送附件"));
        return;
    }
    if g_st.demo && !g_st.has_editing {
        var m = chat_state::ChatMessage {
            channel_type: g_st.active_ch_type,
            msg_time: if g_ui.now_ms > 0 { g_ui.now_ms } else { 1730000020000 },
            is_send: true,
            is_read: true,
            ..
        };
        chat_state::set128(m.conv_target, g_st.active_target[..]);
        let mid = str("msg-local-", g_st.messages.len + 1);
        chat_state::set128(m.msg_id, mid[..]);
        chat_state::set128(m.sender_id, g_st.session.user_id[..]);
        chat_state::set128(m.sender_name, g_st.session.nickname[..]);
        chat_state::set64(m.msg_type, message::MSG_TEXT);
        if g_st.has_reply {
            m.quoted_id = g_st.reply_msg_id;
            m.reply_preview = g_st.reply_preview;
            g_st.has_reply = false;
            g_st.reply_msg_id.clear();
            g_st.reply_preview.clear();
        }
        m.text.append(g_st.in_composer[..]);
        g_st.messages.push(m);
        g_ui.restart_input = true;
        for ci in g_st.conversations.len {
            if g_st.conversations[ci].target_id[..] == g_st.active_target[..] && g_st.conversations[ci].channel_type == g_st.active_ch_type {
                chat_state::set256(g_st.conversations[ci].preview, g_st.in_composer[..]);
                break;
            }
        }
        g_st.in_composer.clear();
        composer_deleted();
        chat_state::clear_draft_translation(g_st);
        g_ui.mention_bar_open = false;
        g_ui.chat_scroll_y = 0;
        mobile_host::haptic(1);
        return;
    }
    let editing = g_st.has_editing;
    if chat_state::send_composer(g_st, g_wsc) {
        g_editor.active = false;
        g_ui.restart_input = true;
        if editing { mobile_host::haptic(1); return; }
        if g_st.located.len > 0 { latest_mobile_messages(); }
        chat_state::clear_draft_translation(g_st);
        g_ui.mention_bar_open = false;
        g_ui.chat_scroll_y = 0;
        mobile_host::haptic(1);
    }
}

fn basename_of(path: const u8[:]) -> const u8[:] {
    var cut: i64 = -1;
    for i in path.len { if path[i] == '/' || path[i] == '\\' { cut = i; } }
    if cut >= 0 && cut + 1 < path.len { return path[(cut + 1)..]; }
    return path;
}

fn stop_voice_playback() {
    if g_ui.voice_playback.mid.len > 0 {
        mobile_host::audio_stop();
        mobile_document::close(g_ui.voice_playback);
    }
}

fn recording_zone(x: i32, y: i32) -> i32 {
    let zone = mobile_nav::classify_voice_hold_zone(x - g_ui.touch_down_x, y - g_ui.touch_down_y);
    let top = g_ui.h - g_ui.safe_bottom - 138;
    let row = y >= top && y <= top + 64;
    return mobile_nav::voice_target(zone,row && x >= 54 && x <= 118,row && x >= g_ui.w-118 && x <= g_ui.w-54);
}

fn start_mobile_recording() {
    if g_in_bg || g_ui.voice_recording || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_CHAT { return; }
    if chat_state::speech_blocked(g_st) { return; }
    if !mobile_media::can_record(g_st) {
        chat_state::notify_toast(g_st,message::tr(g_st.zh,"Finish editing or clear space for a voice note","请先完成编辑或腾出附件位置"));
        return;
    }
    stop_voice_playback();
    let base = if g_ui.sandbox_dir.len > 0 { g_ui.sandbox_dir[..] } else { "/tmp" };
    chat_state::set256(g_ui.voice_rec_path,str(base,"/kchat_voice_",ws_client::now_ms(),".m4a"));
    // Give the UI time to finalize before the recorder's hard stop.
    if mobile_host::audio_record_start(g_ui.voice_rec_path[..],62) {
        g_record_selection = mobile_media::begin(g_st,1,false);
        g_ui.voice_recording = true;
        g_ui.voice_rec_ms = ws_client::mono_ms();
        g_ui.voice_seconds = 0;
        g_ui.voice_hold_zone = mobile_nav::VOICE_HOLD_RECORD;
        mobile_host::haptic(2);
    } else {
        let _ = os::delete_file(g_ui.voice_rec_path[..]);
        g_ui.voice_rec_path.clear();
        if mobile_host::is_mobile_host() {
            g_pending_perm_action = 3;
            g_voice_resume_after_permission = true;
            mobile_host::request_permission(mobile_host::PERM_MICROPHONE);
        } else { chat_state::notify_toast(g_st,message::tr(g_st.zh,"Microphone unavailable","当前宿主不支持录音")); }
    }
}

fn recording_current() -> bool {
    return mobile_media::valid(g_record_selection,g_st,1,!g_in_bg && mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT);
}

fn stop_voice_recording_and_finish(zone: i32) {
    if !g_ui.voice_recording { return; }
    let duration = mobile_media::elapsed(g_ui.voice_rec_ms,ws_client::mono_ms());
    let stopped = mobile_host::audio_record_stop();
    g_ui.voice_recording = false;
    defer {
        if g_ui.voice_rec_path.len > 0 { let _ = os::delete_file(g_ui.voice_rec_path[..]); }
        g_ui.voice_rec_path.clear();
    }
    g_ui.voice_hold_zone = mobile_nav::VOICE_HOLD_IDLE;
    g_ui.voice_level = 0;
    mobile_host::haptic(1);
    if zone == mobile_nav::VOICE_HOLD_CANCEL {
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Voice cancelled", "已取消发送"));
        return;
    }
    if !mobile_media::usable(stopped,recording_current(),duration) {
        chat_state::notify_toast(g_st,if duration < 600 { message::tr(g_st.zh,"Voice too short","录音时间太短") }
            else { message::tr(g_st.zh,"Recording failed","录音失败") });
        return;
    }
    if zone == mobile_nav::VOICE_HOLD_ASR {
        if mobile_dictation::begin(g_dictation,g_st,g_net.auth_seq,ws_client::mono_ms()) &&
           async_net::request_recording_asr(g_net,g_st.voice_serial,g_ui.voice_rec_path[..],
                                           mobile_host::audio_decode_ptr(),mobile_host::asset_reader_ptr()) {
            // The worker now owns the file, including cleanup on failure or shutdown.
            g_ui.voice_rec_path.clear();
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Transcribing on device…","正在本机转写…"));
        } else {
            mobile_dictation::cancel(g_dictation,g_st);
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Could not start KASR","无法启动 KASR 语音识别"));
        }
        return;
    }
    var vbytes: u8[>..] = [];
    let has_audio = g_ui.voice_rec_path.len > 0 && read_file(g_ui.voice_rec_path[..], vbytes) && vbytes.len > 0;
    let muted = chat_state::current_speech_limit(g_st,ws_client::now_ms()) != 0;
    let online = !muted && !g_st.demo && g_wsc.connected && g_st.async_net_enabled;
    if has_audio && mobile_media::stage_voice(g_st,basename_of(g_ui.voice_rec_path[..]),vbytes[..],online) {
        g_ui.attachment_ordinal = chat_state::draft_attachment_count(g_st)-1;
        if !online { g_ui.voice_mode = false; }
        chat_state::notify_toast(g_st,if online { message::tr(g_st.zh,"Sending voice…","正在发送语音…") }
            else if muted { message::tr(g_st.zh,"Muted. Voice saved to draft","已禁言，语音已保留在草稿中") }
            else { message::tr(g_st.zh,"Voice kept. Send when online","语音已保留，联网后请发送") });
    } else { chat_state::notify_toast(g_st,message::tr(g_st.zh,"Could not save voice","语音保存失败")); }
}

fn step_viewer_image(dir: i32) {
    if g_st.messages.len == 0 { return; }
    var cur = g_ui.viewer_msg_idx + dir;
    while cur >= 0 && cur < (g_st.messages.len as! i32) {
        let m = g_st.messages[cur];
        if !m.is_recalled && m.msg_type[..] == message::MSG_IMG && chat_state::in_current_chat(g_st,m) {
            g_ui.viewer_mid = m.msg_id;
            g_ui.viewer_msg_idx = cur;
            g_ui.viewer_scale_m = 1000; g_ui.viewer_turns = 0;
            return;
        }
        cur += dir;
    }
}

fn in_chat_details() -> bool {
    let screen = mobile_nav::nav_current(g_ui.nav);
    return screen == mobile_nav::SCREEN_CHAT_INFO || screen == mobile_nav::SCREEN_GROUP_INFO;
}

fn end_mobile_search() {
    g_st.seek_id.clear();
    g_st.finding = false;
    g_st.find_tab = 0;
    g_st.find_query.clear();
    g_st.in_search.clear();
    chat_state::invalidate_search(g_st);
    chat_state::reset_lookup(g_st);
    g_ui.local_hits.clear();
    g_ui.history_search = false;
    g_ui.search_key.clear();
    g_ui.searched_count = -1;
    g_ui.list_scroll_y = 0;
    g_ui.scroll_vel = 0;
    focus_field(mobile_theme::MFLD_NONE);
    let _ = mobile_nav::nav_pop(g_ui.nav);
}

fn show_mobile_result() {
    if !g_st.jump_pending || g_st.located.len == 0 { return; }
    g_st.jump_pending = false;
    g_ui.jump_id = g_st.located;
    if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_SEARCH {
        end_mobile_search();
        if in_chat_details() {
            let _ = mobile_nav::nav_pop(g_ui.nav);
        }
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_CHAT);
    }
}

fn latest_mobile_messages() {
    chat_state::reset_location(g_st);
    chat_state::clear_scroll(g_st,g_st.active_target[..],g_st.active_ch_type);
    g_ui.restoring_row = false;
    g_st.reading_older = false;
    g_ui.chat_scroll_y = 0;
    g_ui.scroll_vel = 0;
    g_ui.jump_id.clear();
    update_mobile_visibility();
    let _ = chat_state::resume_reads(g_st, g_wsc);
}

fn tick_mobile_search() {
    if g_st.mention_seek.kind > 0 && !g_in_bg && mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT {
        mobile_mentions::tick(g_st,g_wsc,ws_client::mono_ms());
    }
    if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT && g_st.jump_pending { show_mobile_result(); }
    if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_SEARCH { return; }
    if g_ui.history_search {
        if g_st.find_query[..] != g_st.in_search[..] {
            g_st.find_query = g_st.in_search;
            g_st.finding = true;
            chat_state::invalidate_search(g_st);
        }
        if !g_st.demo { let _ = chat_state::tick_search(g_st, g_wsc); }
    } else if !g_st.demo {
        let _ = chat_state::tick_lookup(g_st, g_wsc);
    }
    show_mobile_result();
}

fn react_to_message(mid: const u8[:], glyph: const u8[:]) {
    for i in g_st.messages.len {
        if g_st.messages[i].msg_id[..] == mid && !g_st.messages[i].is_recalled &&
           chat_state::in_current_chat(g_st, g_st.messages[i]) {
            chat_state::toggle_reaction(g_st, g_wsc, mid, glyph);
            mobile_host::haptic(1);
            return;
        }
    }
    chat_state::notify_toast(g_st, message::tr(g_st.zh, "Message unavailable", "消息不可用"));
}

fn close_emoji_picker() {
    if g_ui.focused_field == mobile_theme::MFLD_EMOJI_SEARCH { focus_field(mobile_theme::MFLD_NONE); }
    g_ui.emoji_sheet_open = false;
    g_ui.emoji_target.clear();
}

fn member_action(action: i32) -> bool {
    return action == mobile_theme::ACT_MEMBER_MUTE || action == mobile_theme::ACT_KICK ||
        action == mobile_theme::ACT_ADMIN || action == mobile_theme::ACT_TRANSFER;
}

fn member_kind(action: i32, p: const mobile_members::Selection&) -> i32 {
    if action == mobile_theme::ACT_KICK { return mobile_members::REMOVE; }
    if action == mobile_theme::ACT_TRANSFER { return mobile_members::TRANSFER; }
    if action == mobile_theme::ACT_ADMIN { return if p.role == 1 { mobile_members::DEMOTE } else { mobile_members::PROMOTE }; }
    if action == mobile_theme::ACT_MEMBER_MUTE { return if p.muted { mobile_members::UNMUTE } else { mobile_members::MUTE }; }
    return 0;
}

fn member_ready() -> bool {
    return !g_in_bg && mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_MEMBERS &&
        mobile_members::ready(g_ui.member_change,g_st,g_net.auth_seq,g_ui.now_ms);
}

fn confirm_member_change() {
    if g_ui.member_change.seq > 0 { return; }
    if !member_ready() {
        chat_state::notify_toast(g_st,message::tr(g_st.zh,"Member changed","成员信息已变化，请重新选择"));
    } else if g_st.demo {
        mobile_members::apply(g_ui.member_change,g_st,g_ui.now_ms);
    } else if async_net::request_member_change(g_net,g_st.session.server_url[..],g_st.session.app_key[..],
        g_st.session.authorization[..],g_ui.member_change.group[..],g_ui.member_change.uid[..],g_ui.member_change.kind) {
        g_ui.member_change.seq = g_net.member_change_seq;
        return;
    } else { chat_state::notify_toast(g_st,message::tr(g_st.zh,"Please try again","请稍后重试")); }
    g_ui.member_change = mobile_members::Selection { .. };
}

fn portrait_context(pick: const mobile_media::Selection&) -> bool {
    let screen = mobile_nav::nav_current(g_ui.nav);
    return mobile_media::portrait_allowed(pick.avatar && !g_st.demo && g_st.session.active &&
        pick.owner.len > 0 && pick.owner[..] == g_st.session.user_id[..],pick.group,
        screen == mobile_nav::SCREEN_PROFILE_CARD && (g_ui.profile_uid.len == 0 || g_ui.profile_uid[..] == pick.owner[..]),
        screen == mobile_nav::SCREEN_GROUP_INFO && g_st.active_ch_type == 2 && pick.target.len > 0 &&
        pick.target[..] == g_st.active_target[..],g_st.group_role);
}

fn clear_portrait_preview() {
    if g_ui.portrait_bytes.len > 0 { mobile_host::evict_image(mobile_theme::PORTRAIT_PREVIEW); }
    g_ui.portrait_bytes.clear();
    if g_ui.portrait.seq == 0 { g_ui.portrait = mobile_media::Selection { .. }; }
}

fn start_contact_change(kind: i32, uid: const u8[:], name: const u8[:], confirm: bool, greeting: const u8[:] = "") {
    if !mobile_contacts::select(g_ui.contact_change,g_st,kind,uid,name,greeting) { return; }
    focus_field(mobile_theme::MFLD_NONE);
    if confirm {
        g_ui.confirm_name = g_ui.contact_change.name;
        g_ui.confirm_action = mobile_theme::ACT_CONFIRM_CONTACT;
    } else { mobile_contacts::submit(g_ui.contact_change,g_st,g_net); }
}

fn logout_mobile() {
    let demo = g_st.demo;
    let dir = preferences::directory();
    if !demo && !preferences::clear_session(dir[..]) {
        chat_state::notify_toast(g_st,message::tr(g_st.zh,"Cannot clear saved login. Retry.","无法清除登录信息，请重试"));
        return;
    }
    let saved = mobile_drafts::close(g_store,g_writer,g_st,ws_client::mono_ms());
    if g_ui.voice_recording { stop_voice_recording_and_finish(mobile_nav::VOICE_HOLD_CANCEL); }
    mobile_dictation::cancel(g_dictation,g_st);
    if !demo && mobile_host::is_android_host() { mobile_push::retire(g_ui.push, g_ui.sandbox_dir[..]); }
    async_net::retire_account(g_net);
    g_ui.nickname_change = mobile_profile::NicknameChange { .. };
    g_ui.qr_owner.clear();
    g_ui.qr_modules.clear();
    g_ui.qr_side = 0;
    g_exit_warning_ms = 0;
    let queued = demo || async_net::request_logout(g_net,g_st.session.server_url[..],g_st.session.app_key[..],g_st.session.authorization[..]);
    g_ui.media_selection = mobile_media::Selection { .. };
    clear_portrait_preview();
    g_ui.portrait = mobile_media::Selection { .. };
    g_ui.member_query.clear();
    g_ui.member_change = mobile_members::Selection { .. };
    g_ui.member_rows.clear();
    g_ui.group_edit = mobile_group_edit::Editor { .. };
    g_ui.feedback = mobile_feedback::Form { .. };
    g_ui.contact_change = mobile_contacts::Change { .. };
    g_ui.devices = mobile_devices::Page { .. };
    g_ui.blocked_loading = false;
    g_ui.blocked_failed = false;
    g_ui.chat_measures.clear();
    g_ui.greet_text.clear();
    g_ui.profile_uid.clear();
    g_ui.profile_name.clear();
    g_ui.profile_wallet.clear();
    g_ui.confirm_id.clear();
    g_ui.confirm_name.clear();
    g_ui.confirm_target.clear();
    g_ui.forward_source = chat_state::ChatMessage { .. };
    g_ui.restoring_row = false;
    g_ui.unread = mobile_unread::Boundary { .. };
    g_ui.reading_id.clear();
    g_ui.chat_tail_id.clear();
    g_ui.chat_tail_target.clear();
    g_ui.chat_tail_channel = 0;
    g_ui.chat_tail_count = 0;
    g_ui.jump_id.clear();
    g_ui.msg_menu_id.clear();
    g_ui.msg_menu_idx = -1;
    g_pressed_link.clear();
    g_ui.list_scroll_y = 0;
    mobile_ui_tabs::select_chat_filter(g_ui,chat_state::FILTER_ALL);
    g_contacts_inflight = false;
    g_staged_friends.clear();
    g_staged_requests.clear();
    g_staged_groups.clear();
    g_staged_search.clear();
    g_staged_blocked.clear();
    g_staged_sessions.clear();
    g_staged_members.clear();
    ordered_forward::reset(g_ui.forward_batch);
    mobile_document::close(g_ui.document);
    clear_mobile_images();
    mobile_mentions::close(g_ui.picker);
    chat_state::stop_mention_seek(g_st,false);
    g_ui.viewer_mid.clear();
    stop_voice_playback();
    chat_state::logout_local(g_st,g_wsc);
    g_session_store = mobile_recovery::Store { .. };
    mobile_nav::nav_reset(g_ui.nav,mobile_nav::SCREEN_AUTH);
    g_ui.auth_started_ms = ws_client::now_ms();
    g_last_bg_mode = -1;
    g_last_bg_upload_ms = 0;
    g_last_heat_upload_ms = 0;
    g_st.health_check_pending = true;
    pump_aurora_shaders();
    if !saved { chat_state::notify_toast(g_st,message::tr(g_st.zh,"Draft save failed","草稿保存失败")); }
    else if !queued { chat_state::notify_toast(g_st,message::tr(g_st.zh,"Signed out locally only","仅已退出本机，服务端未确认")); }
}

fn open_delivery(index: i32) {
    if g_in_bg || g_ui.multi_select_mode || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_CHAT { return; }
    let pick = mobile_delivery::select(g_st,index,g_net.auth_seq);
    if pick.uid.len == 0 { return; }
    g_ui.delivery = pick;
    g_ui.plus_sheet_open = false;
    g_ui.emoji_sheet_open = false;
    focus_field(mobile_theme::MFLD_NONE);
    g_ui.confirm_action = mobile_theme::ACT_RETRY_MSG;
    mobile_host::haptic(1);
}

fn finish_delivery(restore: bool) {
    let pick = g_ui.delivery;
    g_ui.delivery = mobile_delivery::Selection { .. };
    g_ui.confirm_action = 0;
    if g_in_bg || g_ui.multi_select_mode || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_CHAT { return; }
    let i = mobile_delivery::resolve(g_st,pick,g_net.auth_seq);
    if i < 0 { return; }
    if restore {
        if mobile_delivery::restore(g_st,pick,g_net.auth_seq,g_ui.ime_composing.len > 0) {
            focus_field(mobile_theme::MFLD_COMPOSER);
        }
    } else if !pick.rejected && !g_wsc.connected && !g_st.demo {
        let _ = mobile_session::retry_now(g_st,g_wsc);
    } else {
        let _ = chat_state::retry_message(g_st,g_wsc,i);
    }
}

fn dismiss_mobile_confirmation() {
    g_ui.delivery = mobile_delivery::Selection { .. };
    g_ui.logout_generation = -1;
    mobile_contacts::discard(g_ui.contact_change);
    clear_portrait_preview();
    mobile_devices::cancel(g_ui.devices);
    if (g_ui.confirm_action == mobile_theme::ACT_MEMBER_MENU || member_action(g_ui.confirm_action)) &&
        g_ui.member_change.seq == 0 { g_ui.member_change = mobile_members::Selection { .. }; }
    if g_ui.confirm_action == mobile_theme::ACT_GROUP_SILENT { g_ui.group_edit = mobile_group_edit::Editor { .. }; }
    if g_ui.confirm_action == mobile_theme::ACT_CONV_DELETE { g_ui.swipe_row = chat_state::Removal { .. }; }
    g_ui.confirm_action = 0;
}

fn confirm_mobile_action() {
    let a = g_ui.confirm_action;
    let mid = g_ui.confirm_id;
    g_ui.confirm_action = 0;
    if member_action(a) { confirm_member_change(); return; }
    if a == mobile_theme::ACT_GROUP_SILENT {
        if g_ui.group_edit.kind != async_net::REQ_GROUP_MUTE || g_ui.group_edit.seq != 0 { return; }
        if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_GROUP_INFO ||
           !mobile_group_edit::current(g_ui.group_edit,g_st,g_net.auth_seq) ||
           !mobile_group_edit::can_save(g_ui.group_edit,g_st,g_ui.group_edit.draft[..]) {
            g_ui.group_edit = mobile_group_edit::Editor { .. };
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Group changed. Check again.","群设置已变更，请重新确认"));
            return;
        }
        submit_group_change();
        return;
    }
    if a == mobile_theme::ACT_RETRY_MSG { finish_delivery(false); return; }
    if a == mobile_theme::ACT_LOGOUT {
        let same_login = g_ui.logout_generation >= 0 && g_ui.logout_generation == g_net.auth_seq;
        g_ui.logout_generation = -1;
        if mobile_session::confirm_logout(g_st.session.active,!g_in_bg,
            mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_TABS && g_ui.tab == mobile_nav::TAB_ME,
            mid.len > 0 && mid[..] == g_st.session.user_id[..],same_login) { logout_mobile(); }
        return;
    }
    if a == mobile_theme::ACT_CONFIRM_CONTACT {
        let page = mobile_nav::nav_current(g_ui.nav);
        let kind = g_ui.contact_change.kind;
        let valid = if kind == async_net::REQ_FRIEND_CANCEL || kind == async_net::REQ_FRIEND_DECLINE {
            page == mobile_nav::SCREEN_TABS && g_ui.tab == mobile_nav::TAB_CONTACTS && g_st.contacts_tab == chat_state::TAB_REQUESTS
        } else { page == mobile_nav::SCREEN_PROFILE_CARD && g_ui.profile_uid[..] == g_ui.contact_change.target[..] };
        if valid && !g_in_bg { mobile_contacts::submit(g_ui.contact_change,g_st,g_net); }
        else { mobile_contacts::discard(g_ui.contact_change); }
        return;
    }
    if a == mobile_theme::ACT_CONV_DELETE {
        if !g_in_bg && mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_TABS && g_ui.tab == mobile_nav::TAB_CHATS {
            let _ = chat_state::request_removal(g_st,g_wsc,g_ui.swipe_row);
        }
        g_ui.swipe_row = chat_state::Removal { .. };
        return;
    }
    if a == mobile_theme::ACT_REVOKE_SESSION {
        if !g_in_bg && mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_SESSIONS {
            mobile_devices::request(g_ui.devices,g_st,g_net,true);
        }
        mobile_devices::cancel(g_ui.devices);
        return;
    }
    if a == mobile_theme::ACT_PICK_GROUP_AVATAR || a == mobile_theme::ACT_PICK_MY_AVATAR {
        let pick = g_ui.portrait;
        let ok = !g_in_bg && pick.seq == 0 && pick.group == (a == mobile_theme::ACT_PICK_GROUP_AVATAR) &&
            portrait_context(pick) && async_net::request_att_portrait(g_net,g_st.session.server_url[..],
                g_st.session.app_key[..],g_st.session.authorization[..],pick.target[..],g_st.session.nickname[..],
                pick.group,g_ui.portrait_bytes[..]);
        if ok { g_ui.portrait.seq = g_net.att_up_seq; }
        clear_portrait_preview();
        chat_state::notify_toast(g_st,if ok { message::tr(g_st.zh,"Uploading avatar…","正在上传头像…") }
            else { message::tr(g_st.zh,"Cannot update avatar","无法更新头像") });
        return;
    }
    if a == mobile_theme::ACT_FWD_PICK_TARGET {
        if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_FORWARD_PICK { return; }
        let target = g_ui.confirm_target;
        let channel = g_ui.confirm_channel;
        if chat_state::target_speech_blocked(g_st,target[..],channel) { return; }
        if !mobile_session::recipient_available(g_st,target[..],channel) || !forward_mobile(target[..],channel) {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Forward failed","转发失败"));
            return;
        }
        if g_ui.forward_is_merge || g_ui.forward_each {
            g_ui.multi_select_mode = false;
            chat_state::exit_multi_select(g_st);
        }
        g_st.recipients.clear();
        let _ = mobile_nav::nav_pop(g_ui.nav);
        return;
    }
    if a == mobile_theme::ACT_FAV_DELETE {
        if chat_state::favorite_index(g_st,mid[..]) >= 0 { chat_state::favorite_message(g_st,g_wsc,mid[..]); }
        return;
    }
    if !g_st.has_active_conv || g_ui.confirm_target[..] != g_st.active_target[..] || g_ui.confirm_channel != g_st.active_ch_type { return; }
    if a == mobile_theme::ACT_DISSOLVE && g_st.active_ch_type == 2 && g_st.group_role == 2 {
        var err: u8[>..] = [];
        let gid = g_st.active_target;
        if !g_st.demo && !api_client::dissolve_group(chat_state::make_api(g_st),gid[..],err) { chat_state::notify_toast(g_st,err[..]); return; }
        chat_state::cleanup_group_local_state(g_st,gid[..]);
        mobile_nav::nav_reset(g_ui.nav,mobile_nav::SCREEN_TABS);
    } else if a == mobile_theme::ACT_GRP_CLEAR_HIST {
        g_st.confirm_clear = true;
        chat_state::request_clear(g_st,g_wsc);
    } else if a == mobile_theme::ACT_GRP_QUIT {
        if chat_state::leave_group(g_st) {
            mobile_nav::nav_reset(g_ui.nav,mobile_nav::SCREEN_TABS);
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Left group","已退出群聊"));
        }
    } else if a == mobile_theme::ACT_MULTI_DELETE {
        chat_state::batch_delete_selected(g_st,g_wsc);
        g_ui.multi_select_mode = false;
    } else {
        for i in g_st.messages.len {
            let m = g_st.messages[i];
            if m.msg_id[..] != mid[..] || !chat_state::in_current_chat(g_st,m) { continue; }
            if a == mobile_theme::ACT_MSG_RECALL && m.is_send && !m.is_recalled { chat_state::recall_message(g_st,g_wsc,mid[..]); }
            if a == mobile_theme::ACT_MSG_DELETE { chat_state::delete_message(g_st,g_wsc,mid[..]); }
            return;
        }
    }
}

fn open_mobile_recipients() {
    focus_field(mobile_theme::MFLD_NONE);
    chat_state::prepare_recipients(g_st);
    g_ui.list_scroll_y = 0;
    g_ui.scroll_vel = 0;
    let _ = mobile_nav::nav_push(g_ui.nav,mobile_nav::SCREEN_FORWARD_PICK);
}

fn forward_mobile(target: const u8[:], channel: i32) -> bool {
    if g_ui.forward_is_merge { return chat_state::merge_forward_selected(g_st,g_wsc,target,channel); }
    if !ordered_forward::begin(g_ui.forward_batch,g_st,target,channel,g_ui.forward_each,g_ui.forward_source) { return false; }
    chat_state::notify_toast(g_st,message::tr(g_st.zh,"Forwarding…","正在转发…"));
    return true;
}

fn can_leave_chat() -> bool {
    let modal = g_ui.confirm_action != 0 || g_ui.msg_menu_idx >= 0 || g_ui.update_sheet_open ||
        g_ui.lang_sheet_open || g_ui.quick_menu_open || g_in_bg;
    return mobile_nav::chat_up_allowed(mobile_nav::nav_current(g_ui.nav),g_ui.nav.depth,modal,g_ui.multi_select_mode);
}

fn cancel_mobile_wallet() {
    focus_field(mobile_theme::MFLD_NONE);
    g_ui.wallet_backup.clear();
    chat_state::cancel_wallet_login(g_st);
    g_st.auth_error.clear();
}

fn dispatch_action(action: i32, arg_i: i32) {
    g_ui.tap_counter += 1;
    g_exit_warning_ms = 0;
    if g_ui.wallet_import_seq > 0 { return; }
    if action == mobile_theme::ACT_NONE { return; }
    if action == mobile_theme::ACT_CHAT_UP {
        if can_leave_chat() && !g_ui.motion.edge_drag_settling { let _ = pop_mobile_screen(); }
        return;
    }
    if action == mobile_theme::ACT_FIRST_UNREAD && mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT {
        g_ui.scroll_vel = 0;
        mobile_unread::toggle(g_ui.unread);
        return;
    }
    g_ui.unread.seeking = false;
    if action == mobile_theme::ACT_MORE_MENTIONS {
        if g_st.mention_seek.kind > 0 && g_st.mention_seek.tag.len == 0 { g_st.mention_seek.pages = 4; }
        return;
    }
    if g_st.mention_seek.kind > 0 { chat_state::stop_mention_seek(g_st,false); }

    if action == mobile_theme::ACT_DISMISS_CONFIRM { dismiss_mobile_confirmation(); return; }
    if action == mobile_theme::ACT_CONFIRM { confirm_mobile_action(); return; }
    if g_ui.confirm_action == mobile_theme::ACT_MEMBER_MENU && member_action(action) {
        g_ui.member_change.kind = member_kind(action,g_ui.member_change);
        if member_ready() { g_ui.confirm_action = action; }
        else { dismiss_mobile_confirmation(); }
        return;
    }
    if action == mobile_theme::ACT_RESTORE_FAILED && g_ui.confirm_action == mobile_theme::ACT_RETRY_MSG { finish_delivery(true); return; }
    if g_ui.confirm_action != 0 { return; }
    if action == mobile_theme::ACT_MEMBER_CLEAR {
        g_ui.member_query.clear();
        g_ui.ime_composing.clear();
        g_ui.restart_input = true;
        g_ui.list_scroll_y = 0;
        g_ui.scroll_vel = 0;
        return;
    }
    if action == mobile_theme::ACT_MEMBER_MENU {
        if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_MEMBERS || g_ui.member_change.seq > 0 { return; }
        let pick = mobile_members::select(g_st,arg_i,g_net.auth_seq,g_ui.now_ms);
        if pick.uid.len == 0 || !mobile_nav::may_manage_member(pick.actor_role,pick.role,pick.uid[..] == pick.owner[..],false) { return; }
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.member_change = pick;
        g_ui.confirm_name = pick.name;
        g_ui.confirm_action = action;
        return;
    }
    if action == mobile_theme::ACT_DISSOLVE || action == mobile_theme::ACT_MSG_DELETE || action == mobile_theme::ACT_MSG_RECALL ||
       action == mobile_theme::ACT_MULTI_DELETE || action == mobile_theme::ACT_GRP_CLEAR_HIST ||
       action == mobile_theme::ACT_GRP_QUIT || action == mobile_theme::ACT_FAV_DELETE {
        g_ui.confirm_target = g_st.active_target;
        g_ui.confirm_channel = g_st.active_ch_type;
        g_ui.confirm_id = g_ui.msg_menu_id;
        g_ui.confirm_name.clear();
        if action == mobile_theme::ACT_DISSOLVE || action == mobile_theme::ACT_GRP_QUIT || action == mobile_theme::ACT_GRP_CLEAR_HIST {
            g_ui.confirm_name = g_st.active_title;
        }
        if action == mobile_theme::ACT_FAV_DELETE {
            if arg_i < 0 || arg_i >= g_st.favorites.len { return; }
            g_ui.confirm_id = g_st.favorites[arg_i].msg.msg_id;
        }
        g_ui.msg_menu_idx = -1;
        g_ui.confirm_action = action;
        focus_field(mobile_theme::MFLD_NONE);
        return;
    }
    if action == mobile_theme::ACT_MSG_PIN {
        g_ui.msg_menu_idx = -1;
        if arg_i < 0 || arg_i >= g_st.messages.len { return; }
        let m = g_st.messages[arg_i];
        if m.msg_id[..] != g_ui.msg_menu_id[..] || !chat_state::in_current_chat(g_st,m) ||
           !chat_state::may_pin(g_st.active_ch_type,g_st.group_role,m.msg_id.len > 0,m.is_recalled) { return; }
        if g_st.top_msg_id[..] == m.msg_id[..] { chat_state::unpin_message(g_st,g_wsc); }
        else { chat_state::pin_message(g_st,g_wsc,m.msg_id[..],if m.text.len > 0 { m.text[..] } else { m.file_name[..] }); }
        return;
    }
    if action == mobile_theme::ACT_LOCATE_QUOTE || action == mobile_theme::ACT_LOCATE_PIN {
        var mid = g_st.top_msg_id;
        if action == mobile_theme::ACT_LOCATE_QUOTE {
            if arg_i < 0 || arg_i >= g_st.messages.len { return; }
            mid = g_st.messages[arg_i].quoted_id;
        }
        chat_state::locate(g_st,g_wsc,mid[..]);
        show_mobile_result();
        return;
    }
    if action == mobile_theme::ACT_MSG_DETAILS && arg_i >= 0 && arg_i < g_st.messages.len {
        let m = g_st.messages[arg_i];
        g_ui.detail_id = m.msg_id;
        g_st.modal = chat_state::MODAL_NONE;
        if m.is_send && m.channel_type == 2 { let _ = chat_state::request_read_detail(g_st,g_wsc,m.msg_id[..]); }
        g_ui.list_scroll_y = 0;
        focus_field(mobile_theme::MFLD_NONE);
        let _ = mobile_nav::nav_push(g_ui.nav,mobile_nav::SCREEN_MESSAGE_DETAILS);
        return;
    }
    if action == mobile_theme::ACT_FAV_FORWARD || action == mobile_theme::ACT_FAV_JUMP {
        if arg_i < 0 || arg_i >= g_st.favorites.len { return; }
        let fav = g_st.favorites[arg_i].msg;
        if action == mobile_theme::ACT_FAV_FORWARD {
            g_ui.forward_is_merge = false; g_ui.forward_each = false;
            g_ui.forward_source = chat_state::ChatMessage { .. };
            chat_state::down_msg_to_chat(fav,g_st.session.user_id[..],g_ui.forward_source,g_st.zh);
            g_ui.list_scroll_y = 0;
            open_mobile_recipients();
        } else if fav.target_id.len > 0 {
            chat_state::open_or_create_conversation(g_st,g_wsc,fav.target_id[..],fav.channel_type,fav.target_name[..],true);
            mobile_nav::nav_reset(g_ui.nav,mobile_nav::SCREEN_TABS);
            g_ui.tab = mobile_nav::TAB_CHATS;
            mobile_ui_chat::enter_conversation(g_st,g_ui);
            let _ = mobile_nav::nav_push(g_ui.nav,mobile_nav::SCREEN_CHAT);
            chat_state::locate(g_st,g_wsc,fav.msg_id[..]);
            show_mobile_result();
        }
        return;
    }
    if action == mobile_theme::ACT_DISMISS_KB {
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.plus_sheet_open = false;
        g_ui.emoji_sheet_open = false;
        g_ui.mention_bar_open = false;
        return;
    }
    if action == mobile_theme::ACT_CLOSE_SHEET {
        g_ui.msg_menu_idx = -1;
        g_ui.plus_sheet_open = false;
        g_ui.emoji_sheet_open = false;
        g_ui.lang_sheet_open = false;
        g_ui.update_sheet_open = false;
        g_ui.quick_menu_open = false;
        g_ui.swipe_conv_idx = -1;
        g_ui.swipe_offset = 0;
        return;
    }
    if action == mobile_theme::ACT_INTRO_ENTER {
        if g_ui.intro_active && !g_ui.intro_leaving {
            g_ui.intro_leaving = true;
            g_ui.intro_leave_ms = ws_client::now_ms();
            mobile_host::haptic(1);
        }
        return;
    }
    if action == mobile_theme::ACT_OPEN_LANG_SHEET { g_ui.lang_sheet_open = true; return; }
    if action == mobile_theme::ACT_OPEN_QUICK_MENU { g_ui.quick_menu_open = !g_ui.quick_menu_open; return; }
    if action == mobile_theme::ACT_SEARCH_CANCEL { end_mobile_search(); return; }
    if action == mobile_theme::ACT_RECONNECT {
        let _ = mobile_session::retry_now(g_st,g_wsc);
        return;
    }
    if action == mobile_theme::ACT_SEARCH_LATEST { latest_mobile_messages(); return; }
    if action == mobile_theme::ACT_SEARCH_CLEAR || action == mobile_theme::ACT_HISTORY_TAB {
        if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_SEARCH { return; }
        if action == mobile_theme::ACT_HISTORY_TAB {
            if !g_ui.history_search || arg_i < 0 || arg_i > 3 { return; }
            if g_ui.ime_composing.len > 0 { append_fixed128(g_st.in_search,g_ui.ime_composing[..]); }
            focus_field(mobile_theme::MFLD_NONE);
            g_st.find_tab = arg_i;
        } else {
            g_ui.ime_composing.clear();
            g_st.in_search.clear();
            g_ui.restart_input = true;
            focus_field(mobile_theme::MFLD_SEARCH);
        }
        g_ui.list_scroll_y = 0;
        g_ui.scroll_vel = 0;
        g_ui.searched_count = -1;
        g_st.find_query = g_st.in_search;
        chat_state::invalidate_search(g_st);
        chat_state::reset_lookup(g_st);
        return;
    }
    if action == mobile_theme::ACT_SEARCH_MORE {
        if g_ui.history_search { let _ = chat_state::request_search(g_st, g_wsc); }
        else { chat_state::reset_lookup(g_st); }
        return;
    }
    if action == mobile_theme::ACT_OPEN_SEARCH {
        g_ui.history_search = mobile_nav::history_scope(mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT,in_chat_details(),g_st.has_active_conv);
        g_st.find_tab = 0;
        g_ui.list_scroll_y = 0;
        g_ui.scroll_vel = 0;
        g_ui.searched_count = -1;
        chat_state::reset_lookup(g_st);
        g_st.finding = g_ui.history_search;
        g_st.find_query.clear();
        chat_state::invalidate_search(g_st);
        if g_ui.history_search { chat_state::reset_location(g_st); }
        g_ui.quick_menu_open = false;
        g_ui.plus_sheet_open = false;
        g_st.in_search.clear();
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_SEARCH);
        focus_field(mobile_theme::MFLD_SEARCH);
        return;
    }
    if action == mobile_theme::ACT_TOGGLE_VOICE {
        g_ui.voice_mode = !g_ui.voice_mode;
        if g_ui.voice_mode {
            g_ui.plus_sheet_open = false;
            g_ui.emoji_sheet_open = false;
            focus_field(mobile_theme::MFLD_NONE);
        } else { focus_field(mobile_theme::MFLD_COMPOSER); }
        return;
    }
    if action == mobile_theme::ACT_COPY_PEER_ID || action == mobile_theme::ACT_COPY_PEER_WALLET {
        if g_in_bg || !g_st.session.active || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_PROFILE_CARD ||
           g_ui.profile_uid.len == 0 || g_ui.profile_uid[..] == g_st.session.user_id[..] { return; }
        if action == mobile_theme::ACT_COPY_PEER_ID {
            mobile_host::set_clipboard(g_ui.profile_uid[..]);
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"ID copied","已复制 ID"));
        } else {
            let fi = chat_state::friend_index(g_st,g_ui.profile_uid[..]);
            if fi < 0 || !mobile_mentions::is_wallet(g_st.friends[fi].account[..]) { return; }
            mobile_host::set_clipboard(g_st.friends[fi].account[..]);
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Wallet address copied","已复制钱包地址"));
        }
        mobile_host::haptic(1);
        return;
    }
    if action == mobile_theme::ACT_COPY_MY_WALLET {
        let txt = if g_st.session.wallet_address.len > 0 { g_st.session.wallet_address[..] } else { g_st.session.user_id[..] };
        if txt.len > 0 {
            mobile_host::set_clipboard(txt);
            mobile_host::haptic(1);
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Wallet address copied", "已复制钱包地址"));
        }
        return;
    }
    if action == mobile_theme::ACT_BACK {
        if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_GROUP_EDIT { let _ = pop_mobile_screen(); }
        else { let _ = kmobile_back_pressed(); }
        return;
    }
    if action == mobile_theme::ACT_FOCUS_FIELD {
        if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_SERVER_CFG && arg_i != mobile_theme::MFLD_SERVER_URL { return; }
        if group_field(arg_i) && (mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_GROUP_EDIT ||
            g_ui.group_edit.seq != 0 || arg_i != group_input(g_ui.group_edit.kind) ||
            !mobile_group_edit::current(g_ui.group_edit,g_st,g_net.auth_seq) ||
            !mobile_group_edit::allowed(g_ui.group_edit.kind,g_st.group_role,mobile_group_edit::member_index(g_st) >= 0)) { return; }
        if arg_i == mobile_theme::MFLD_FEEDBACK && (g_ui.feedback.seq != 0 || g_ui.feedback.sent ||
            mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_FEEDBACK) { return; }
        focus_field(arg_i);
        return;
    }

    // Auth & Server Settings
    if action == mobile_theme::ACT_RETRY_SESSION {
        mobile_recovery::retry_now(g_recovery);
        return;
    }
    if g_recovery.active && (action == mobile_theme::ACT_LOGIN_WALLET || action == mobile_theme::ACT_WALLET_IMPORT ||
        action == mobile_theme::ACT_OPEN_SERVER_CFG || action == mobile_theme::ACT_DEMO_MODE) {
        g_recovery = mobile_recovery::Recovery { .. };
        g_ui.deep_link.clear();
        show_recovery();
    }
    if action == mobile_theme::ACT_LOGIN_WALLET {
        focus_field(mobile_theme::MFLD_NONE);
        if g_ui.wallet_backup.len > 0 {
            if wallet_backup::start_mobile_restore(g_st, g_net, mobile_host::wallet_platform(), g_ui.wallet_backup[..]) {
                g_ui.wallet_import_seq = g_net.wallet_import_seq;
            }
        } else { let _ = chat_state::submit_device(g_st,mobile_host::wallet_platform()); }
        mobile_host::haptic(1);
        return;
    }
    if action == mobile_theme::ACT_WALLET_BACK { cancel_mobile_wallet(); return; }
    if action == mobile_theme::ACT_WALLET_IMPORT {
        if g_ui.wallet_backup_pick || g_st.wallet_pending || g_st.device_form || g_st.session.active ||
           !chat_state::validate_server_field(g_st) { return; }
        g_ui.wallet_backup_req = g_ui.next_media_req_id; g_ui.next_media_req_id += 1;
        g_ui.wallet_backup_pick = true;
        mobile_host::pick_media(g_ui.wallet_backup_req, mobile_host::MEDIA_FILE);
        return;
    }
    if action == mobile_theme::ACT_WALLET_EXPORT {
        if g_st.session.active || !g_st.device_form || g_st.device_setup || g_ui.wallet_backup.len > 0 { return; }
        var backup_path: u8[>..] = [];
        if wallet_backup::export_mobile(g_st, mobile_host::wallet_platform(), backup_path) &&
           mobile_host::share_file(backup_path[..], "application/octet-stream") {
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Encrypted backup ready", "加密备份已准备好"));
        } else {
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Could not export wallet backup", "无法导出钱包备份"));
        }
        return;
    }
    if action == mobile_theme::ACT_OPEN_SERVER_CFG {
        if !g_st.session.active && g_st.device_form {
            cancel_mobile_wallet();
        }
        g_ui.quick_menu_open = false;
        focus_field(mobile_theme::MFLD_NONE);
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_SERVER_CFG);
        return;
    }
    if action == mobile_theme::ACT_TEST_SERVER { g_st.gateway_online = 0; g_st.health_check_pending = true; return; }
    if action == mobile_theme::ACT_SAVE_SERVER {
        flush_ime_composing();
        if chat_state::validate_server_field(g_st) {
            save_mobile_prefs();
            g_st.gateway_online = 0;
            g_st.health_check_pending = true;
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Server saved", "服务器配置已保存"));
            focus_field(mobile_theme::MFLD_NONE);
            let _ = mobile_nav::nav_pop(g_ui.nav);
        }
        return;
    }
    if action == mobile_theme::ACT_RESET_SERVER {
        chat_state::set256(g_st.in_server, chat_state::DEFAULT_SERVER_URL);
        g_st.gateway_online = 0;
        g_st.health_check_pending = true;
        save_mobile_prefs();
        return;
    }
    if action == mobile_theme::ACT_DEMO_MODE {
        if g_st.session.active || g_st.wallet_pending { return; }
        cancel_mobile_wallet();
        chat_state::seed_demo_state(g_st);
        g_st.theme_mode = 0;
        g_st.dark = g_ui.sys_dark;
        mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
        g_ui.tab = mobile_nav::TAB_CHATS;
        return;
    }

    if action == mobile_theme::ACT_CONV_FILTER {
        if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_TABS && g_ui.tab == mobile_nav::TAB_CHATS {
            mobile_ui_tabs::select_chat_filter(g_ui,arg_i);
        }
        return;
    }

    // Bottom Tabs & Conversation Swipe Ops
    if action >= mobile_theme::ACT_TAB_BASE && action < mobile_theme::ACT_TAB_BASE + 4 {
        g_ui.quick_menu_open = false;
        g_ui.swipe_conv_idx = -1;
        g_ui.swipe_offset = 0;
        let next_tab = mobile_nav::clamp_tab(action - mobile_theme::ACT_TAB_BASE);
        if next_tab == g_ui.tab && next_tab == mobile_nav::TAB_CHATS {
            // WeChat Chats tab re-tap: jump to next unread conversation (wrapping to top).
            let row_h = mobile_nav::conversation_row_height(g_st.compact_density);
            var target_y: i32 = -1;
            var ridx: i32 = 0;
            for ci in g_st.conversations.len {
                let cv = g_st.conversations[ci];
                if !mobile_ui_tabs::conv_matches_filter(g_st, cv, g_ui.chat_filter, "") { continue; }
                let ry = ridx * row_h;
                if (cv.unread_count > 0 || cv.unread_tag) && ry > g_ui.conv_scroll_y + 4 {
                    target_y = ry;
                    break;
                }
                ridx += 1;
            }
            g_ui.conv_scroll_y = if target_y >= 0 { mobile_nav::clamp_scroll(target_y, g_ui.conv_scroll_max) } else { 0 };
        } else {
            g_ui.tab = next_tab;
            g_ui.list_scroll_y = 0;
        }
        focus_field(mobile_theme::MFLD_NONE);
        if g_ui.tab == mobile_nav::TAB_CONTACTS && !g_st.demo {
            if !g_ui.blocked_loading { g_st.async_blocked_pending = true; }
            if !g_contacts_inflight { g_st.async_contacts_pending = true; }
            g_st.async_groups_pending = true;
        } else if g_ui.tab == mobile_nav::TAB_WALLET && !g_st.demo && g_st.session.active {
            pay_controller::request_wallet_refresh(g_st, false);
        }
        return;
    }
    if action == mobile_theme::ACT_MENTION_ONLY {
        g_st.notify_mention_only = !g_st.notify_mention_only;
        save_mobile_prefs_and_sync();
        return;
    }
    if action == mobile_theme::ACT_CONV_PIN && arg_i >= 0 && arg_i < (g_st.conversations.len as! i32) {
        let c = g_st.conversations[arg_i];
        chat_state::toggle_conv_top(g_st, g_wsc, c.target_id[..], c.channel_type);
        g_ui.swipe_conv_idx = -1; g_ui.swipe_offset = 0;
        return;
    }
    if action == mobile_theme::ACT_CONV_MUTE && arg_i >= 0 && arg_i < (g_st.conversations.len as! i32) {
        let c = g_st.conversations[arg_i];
        chat_state::toggle_conv_mute(g_st, g_wsc, c.target_id[..], c.channel_type);
        g_ui.swipe_conv_idx = -1; g_ui.swipe_offset = 0;
        return;
    }
    if action == mobile_theme::ACT_CONV_UNREAD && arg_i >= 0 && arg_i < (g_st.conversations.len as! i32) {
        chat_state::toggle_unread(g_st, g_wsc, arg_i);
        g_ui.swipe_conv_idx = -1; g_ui.swipe_offset = 0;
        return;
    }
    if action == mobile_theme::ACT_CONV_DELETE {
        g_ui.swipe_conv_idx = -1;
        g_ui.swipe_offset = 0;
        if g_st.removal.target.len > 0 {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Removing chat…","正在删除会话…"));
            return;
        }
        if arg_i < 0 || chat_state::removal_index(g_st,g_ui.swipe_row) != arg_i { return; }
        let row = g_st.conversations[arg_i];
        g_ui.confirm_name = if row.title.len > 0 { row.title } else { row.target_id };
        g_ui.confirm_action = action;
        return;
    }

    // Open Conversation
    if action == mobile_theme::ACT_OPEN_CONV {
        if arg_i >= 0 && arg_i < (g_st.conversations.len as! i32) {
            let cv = g_st.conversations[arg_i];
            let seek = cv.channel_type == 2 && cv.mentioned && cv.mention_type > 0;
            if seek { g_st.window_focused = false; }
            g_ui.mention_bar_open = false;
            chat_state::select_conversation(g_st, g_wsc, cv.target_id[..], cv.channel_type, false);
            if seek { g_st.mention_seek = chat_state::MentionSeek { kind:cv.mention_type,read_seq:cv.read_seq,.. }; }
            mobile_ui_chat::enter_conversation(g_st,g_ui);
            g_ui.plus_sheet_open = false; g_ui.emoji_sheet_open = false; g_ui.voice_mode = false;
            g_ui.quick_menu_open = false; g_ui.msg_menu_idx = -1; g_ui.multi_select_mode = false;
            g_ui.swipe_conv_idx = -1; g_ui.swipe_offset = 0;
            focus_field(mobile_theme::MFLD_NONE);
            let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_CHAT);
        }
        return;
    }

    // Chat Room Actions
    if action == mobile_theme::ACT_SEND_MSG { trigger_send_composer(); return; }
    if action == mobile_theme::ACT_TOGGLE_PLUS {
        g_ui.plus_sheet_open = !g_ui.plus_sheet_open;
        if g_ui.plus_sheet_open { g_ui.emoji_sheet_open = false; g_ui.voice_mode = false; focus_field(mobile_theme::MFLD_NONE); }
        return;
    }
    if action == mobile_theme::ACT_TOGGLE_EMOJI || action == mobile_theme::ACT_REACTION_PICKER {
        if g_ui.emoji_sheet_open { close_emoji_picker(); return; }
        g_ui.emoji_target.clear();
        if action == mobile_theme::ACT_REACTION_PICKER {
            g_ui.msg_menu_idx = -1;
            if g_ui.msg_menu_id.len == 0 { return; }
            g_ui.emoji_target = g_ui.msg_menu_id;
        }
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.emoji_sheet_open = true;
        g_ui.emoji_page_scroll = 0;
        g_ui.emoji_group = 0;
        g_ui.emoji_query.clear();
        g_ui.plus_sheet_open = false;
        g_ui.voice_mode = false;
        return;
    }
    if action == mobile_theme::ACT_EMOJI_GROUP {
        if arg_i >= 0 && arg_i <= 9 {
            focus_field(mobile_theme::MFLD_NONE);
            g_ui.emoji_group = arg_i;
            g_ui.emoji_query.clear();
            g_ui.emoji_page_scroll = 0;
        }
        return;
    }
    if action == mobile_theme::ACT_INSERT_EMOJI {
        if !g_ui.emoji_sheet_open || arg_i < 0 || arg_i >= emoji_catalog::COUNT { return; }
        var glyph: u8[..64] = ""; glyph.append(emoji_catalog::glyph_at(arg_i));
        if g_ui.emoji_target.len > 0 {
            react_to_message(g_ui.emoji_target[..], glyph[..]);
            close_emoji_picker();
            return;
        }
        let left,right = chat_state::draft_range(g_st);
        if !emoji_catalog::fits_composer(g_st.in_composer.len-(right-left), glyph.len) {
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Message too long", "消息过长"));
            return;
        }
        composer_append(glyph[..]);
        g_st.drafts_dirty = true;
        if g_st.draft_tr_open { let _ = chat_state::schedule_draft_retranslate(g_st, g_ui.now_ms); }
        mobile_host::haptic(1);
        return;
    }
    if action == mobile_theme::ACT_EMOJI_BACKSPACE {
        if g_ui.emoji_query.len > 0 || g_ui.ime_composing.len > 0 {
            focus_field(mobile_theme::MFLD_NONE);
            g_ui.emoji_query.clear();
        } else if g_ui.emoji_target.len > 0 || g_ui.focused_field == mobile_theme::MFLD_EMOJI_SEARCH {
            close_emoji_picker();
        } else {
            g_st.drafts_dirty = true;
            let _ = mobile_editor::erase(g_st,true);
            g_ui.mention_bar_open = false;
            if g_st.draft_tr_open { let _ = chat_state::schedule_draft_retranslate(g_st,g_ui.now_ms); }
        }
        return;
    }
    if action == mobile_theme::ACT_TOGGLE_DRAFT_TR || action == mobile_theme::ACT_DRAFT_TR_TARGET {
        g_ui.plus_sheet_open = false;
        if action == mobile_theme::ACT_TOGGLE_DRAFT_TR && g_st.draft_tr_open {
            chat_state::clear_draft_translation(g_st);
        } else {
            if g_ui.focused_field == mobile_theme::MFLD_COMPOSER && g_ui.ime_composing.len > 0 {
                focus_field(mobile_theme::MFLD_NONE);
            }
            let _ = chat_state::open_draft_translation(g_st,if action == mobile_theme::ACT_DRAFT_TR_TARGET { arg_i } else { 0 });
        }
        return;
    }
    if action == mobile_theme::ACT_TRANSLATION_BILINGUAL {
        g_st.draft_tr_bilingual = !g_st.draft_tr_bilingual;
        return;
    }
    if action == mobile_theme::ACT_TRANSLATION_REPLACE || action == mobile_theme::ACT_SEND_DRAFT_TR {
        if action == mobile_theme::ACT_SEND_DRAFT_TR && chat_state::speech_blocked(g_st) { return; }
        if g_ui.ime_composing.len > 0 || trim(g_st.in_composer[..]) != g_st.draft_tr_source[..] { return; }
        var output: u8[>..] = [];
        if !chat_state::build_draft_send_text(g_st,output) { return; }
        if g_st.draft_tr_bilingual && output.len != trim(g_st.in_composer[..]).len + 1 + trim(g_st.draft_tr_text[..]).len {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Bilingual text too long","双语消息过长，请分段发送"));
            return;
        }
        if output.len > 2048 { chat_state::notify_toast(g_st,message::tr(g_st.zh,"Translation too long","译文过长，请分段发送")); return; }
        if action == mobile_theme::ACT_TRANSLATION_REPLACE {
            if chat_state::replace_draft_with_translation(g_st) { focus_field(mobile_theme::MFLD_COMPOSER); }
        } else if g_st.demo {
            if chat_state::replace_draft_with_translation(g_st) { trigger_send_composer(); }
        } else if chat_state::send_draft_translation(g_st,g_wsc) { latest_mobile_messages(); }
        return;
    }
    if action == mobile_theme::ACT_MENTIONS { open_mentions(); return; }
    if action == mobile_theme::ACT_MENTION_CLEAR {
        g_ui.picker.query.clear();
        g_ui.ime_composing.clear();
        g_ui.list_scroll_y = 0;
        g_ui.scroll_vel = 0;
        g_ui.restart_input = true;
        return;
    }
    if action == mobile_theme::ACT_PICK_MENTION {
        if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_MENTIONS { return; }
        if mobile_mentions::choose(g_ui.picker,g_st,g_net.auth_seq,arg_i) {
            close_mentions(true);
            if g_st.draft_tr_open { let _ = chat_state::schedule_draft_retranslate(g_st,g_ui.now_ms); }
        } else {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Check membership and draft length","请检查成员状态或草稿长度"));
        }
        return;
    }
    if action == mobile_theme::ACT_REMOVE_ATTACHMENT || action == mobile_theme::ACT_NEXT_ATTACHMENT {
        if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_CHAT || g_in_bg { return; }
        let count = chat_state::draft_attachment_count(g_st);
        let ord = mobile_media::selected(g_ui.attachment_ordinal,count);
        let index = chat_state::draft_attachment_index(g_st,ord);
        if index < 0 || g_st.draft_attachments[index].id != arg_i { return; }
        if action == mobile_theme::ACT_NEXT_ATTACHMENT {
            g_ui.attachment_ordinal = mobile_media::selected(ord+1,count);
        } else if chat_state::remove_draft_attachment(g_st,index) {
            g_ui.attachment_ordinal = mobile_media::selected(ord,count-1);
        }
        return;
    }
    if action == mobile_theme::ACT_PICK_PHOTO || action == mobile_theme::ACT_PICK_CAMERA || action == mobile_theme::ACT_PICK_FILE {
        g_ui.plus_sheet_open = false;
        g_st.choosing_avatar = false;
        let kind = if action == mobile_theme::ACT_PICK_CAMERA { mobile_host::MEDIA_CAMERA }
            else if action == mobile_theme::ACT_PICK_FILE { mobile_host::MEDIA_FILE }
            else { mobile_host::MEDIA_PHOTO };
        if g_ui.media_selection.id != 0 { return; }
        let req_id = g_ui.next_media_req_id; g_ui.next_media_req_id += 1;
        if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_CHAT || !g_st.has_active_conv || g_in_bg { return; }
        if g_st.has_editing || chat_state::draft_attachment_busy(g_st) {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Finish editing or sending first","请先完成编辑或发送"));
            return;
        }
        g_ui.media_selection = mobile_media::begin(g_st,req_id,false);
        if kind == mobile_host::MEDIA_CAMERA && mobile_host::is_mobile_host() {
            // Defer camera launch until kmobile_permission_result confirms CAMERA permission
            g_pending_perm_action = 1;
            g_pending_perm_req_id = req_id;
            mobile_host::request_permission(mobile_host::PERM_CAMERA);
            return;
        }
        mobile_host::pick_media(req_id, kind);
        return;
    }
    if action == mobile_theme::ACT_PLAY_VOICE {
        if g_ui.voice_recording || g_in_bg || arg_i < 0 || arg_i >= g_st.messages.len ||
            !attachments::is_audio_file(g_st.messages[arg_i].file_name[..]) { return; }
        let same = g_ui.voice_playback.mid[..] == g_st.messages[arg_i].msg_id[..];
        stop_voice_playback();
        if same { return; }
        if g_net_started && mobile_document::select(g_ui.voice_playback,g_st,arg_i) {
            mobile_document::download(g_ui.voice_playback,g_st,g_net);
            if g_ui.voice_playback.seq > 0 { return; }
        }
        stop_voice_playback();
        chat_state::notify_toast(g_st,message::tr(g_st.zh,"Voice download failed","语音加载失败"));
        return;
    }
    if action == mobile_theme::ACT_MSG_COPY || action == mobile_theme::ACT_MSG_REPLY || action == mobile_theme::ACT_MSG_FORWARD ||
       action == mobile_theme::ACT_MSG_FAVORITE || action == mobile_theme::ACT_MSG_TRANSLATE || action == mobile_theme::ACT_MSG_MULTI_START {
        if arg_i < 0 || arg_i >= g_st.messages.len || g_st.messages[arg_i].msg_id[..] != g_ui.msg_menu_id[..] ||
           g_st.messages[arg_i].is_recalled || !chat_state::in_current_chat(g_st,g_st.messages[arg_i]) {
            g_ui.msg_menu_idx = -1;
            return;
        }
    }
    if action == mobile_theme::ACT_MSG_EDIT {
        g_ui.msg_menu_idx = -1;
        if arg_i >= 0 && arg_i < g_st.messages.len && g_st.messages[arg_i].msg_id[..] == g_ui.msg_menu_id[..] &&
           chat_state::begin_text_edit(g_st, arg_i) {
            g_ui.voice_mode = false;
            g_ui.mention_bar_open = false;
            focus_field(mobile_theme::MFLD_COMPOSER);
        }
        return;
    }
    if action == mobile_theme::ACT_CANCEL_REPLY {
        if g_st.has_editing {
            chat_state::cancel_text_edit(g_st);
            g_ui.ime_composing.clear();
            return;
        }
        g_st.drafts_dirty = true;
        g_st.has_reply = false; g_st.reply_msg_id.clear(); g_st.reply_preview.clear();
        return;
    }
    if action == mobile_theme::ACT_MSG_ACTION_MENU {
        if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            if g_st.messages[arg_i].msg_id.len == 0 { open_delivery(arg_i); return; }
            g_ui.msg_menu_idx = arg_i;
            g_ui.msg_menu_id = g_st.messages[arg_i].msg_id;
            g_ui.plus_sheet_open = false; g_ui.emoji_sheet_open = false;
            focus_field(mobile_theme::MFLD_NONE);
            mobile_host::haptic(2);
        }
        return;
    }
    if action == mobile_theme::ACT_MSG_REACT {
        react_to_message(g_ui.msg_menu_id[..], mobile_theme::quick_react_at(arg_i % 16));
        g_ui.msg_menu_idx = -1;
        return;
    }
    if action == mobile_theme::ACT_REACTION_PILL {
        if arg_i >= 0 && arg_i < g_st.reactions.len {
            let r = g_st.reactions[arg_i];
            react_to_message(r.msg_id[..], r.emoji[..]);
        }
        return;
    }
    if action == mobile_theme::ACT_MSG_COPY {
        if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            mobile_host::set_clipboard(g_st.messages[arg_i].text[..]);
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Copied", "已复制"));
        }
        g_ui.msg_menu_idx = -1;
        return;
    }
    if action == mobile_theme::ACT_MSG_REPLY {
        if g_st.has_editing { g_ui.msg_menu_idx = -1; return; }
        g_st.drafts_dirty = true;
        if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            let m = g_st.messages[arg_i];
            g_st.has_reply = true; g_st.reply_msg_id = m.msg_id;
            var prev: u8[>..] = []; chat_state::make_quote_preview(m, g_st.zh, prev);
            chat_state::set256(g_st.reply_preview, prev[..]);
            focus_field(mobile_theme::MFLD_COMPOSER);
        }
        g_ui.msg_menu_idx = -1;
        return;
    }
    if action == mobile_theme::ACT_MSG_TRANSLATE {
        if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            if g_net_started {
                let was_demo = g_st.demo;
                g_st.demo = false;
                let _ = chat_state::trigger_translate_msg(g_st, arg_i);
                g_st.demo = was_demo;
            } else if g_st.demo {
                var tr = translator::Translation { status: translator::STATUS_READY, provider: translator::PROVIDER_FREE, .. };
                translator::cpy128(tr.msg_key, g_st.messages[arg_i].msg_id[..]);
                translator::cpy2048(tr.translated, "I reviewed the release notes this afternoon.");
                chat_state::upsert_translation(g_st, tr);
            }
        }
        g_ui.msg_menu_idx = -1;
        return;
    }
    if action == mobile_theme::ACT_MSG_FAVORITE {
        if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            chat_state::favorite_message(g_st, g_wsc, g_st.messages[arg_i].msg_id[..]);
        }
        g_ui.msg_menu_idx = -1;
        return;
    }
    if action == mobile_theme::ACT_MSG_FORWARD {
        g_ui.msg_menu_idx = -1;
        g_ui.forward_is_merge = false; g_ui.forward_each = false;
        if arg_i < 0 || arg_i >= g_st.messages.len { return; }
        g_ui.forward_source = g_st.messages[arg_i];
        g_ui.list_scroll_y = 0;
        open_mobile_recipients();
        return;
    }
    if action == mobile_theme::ACT_MSG_MULTI_START {
        g_ui.msg_menu_idx = -1;
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.multi_select_mode = true;
        g_st.selected_mids.clear();
        if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            chat_state::toggle_select_msg(g_st, g_st.messages[arg_i].msg_id[..]);
        }
        return;
    }
    if action == mobile_theme::ACT_MSG_MULTI_TOGGLE {
        if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            chat_state::toggle_select_msg(g_st, g_st.messages[arg_i].msg_id[..]);
        }
        return;
    }
    if action == mobile_theme::ACT_MULTI_EXIT {
        g_ui.multi_select_mode = false;
        chat_state::exit_multi_select(g_st);
        return;
    }
    if action == mobile_theme::ACT_MULTI_MERGE_FWD || action == mobile_theme::ACT_MULTI_FORWARD {
        if !g_ui.multi_select_mode || g_st.selected_mids.len == 0 { return; }
        g_ui.forward_is_merge = action == mobile_theme::ACT_MULTI_MERGE_FWD;
        g_ui.forward_each = !g_ui.forward_is_merge;
        open_mobile_recipients();
        return;
    }
    if action == mobile_theme::ACT_MULTI_FAVORITE {
        for si in g_st.selected_mids.len {
            let mid = g_st.selected_mids[si].val;
            if chat_state::favorite_index(g_st,mid[..]) < 0 { chat_state::favorite_message(g_st,g_wsc,mid[..]); }
        }
        g_ui.multi_select_mode = false;
        chat_state::exit_multi_select(g_st);

        return;
    }
    if action == mobile_theme::ACT_OPEN_IMAGE {
        if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            let photo = g_st.messages[arg_i];
            if photo.is_recalled || photo.msg_type[..] != message::MSG_IMG || !chat_state::in_current_chat(g_st,photo) { return; }
            g_ui.viewer_mid = photo.msg_id;
            g_ui.viewer_msg_idx = arg_i; g_ui.viewer_scale_m = 1000; g_ui.viewer_turns = 0;
            let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_IMAGE_VIEWER);
        }
        return;
    }
    if action == mobile_theme::ACT_OPEN_MERGED {
        if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            let m = g_st.messages[arg_i];
            chat_state::open_merged_card(g_st, g_wsc, m.msg_id[..], m.text[..]);
            let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_MERGED_VIEW);
        }
        return;
    }
    if action == mobile_theme::ACT_OPEN_SEND_RP {
        g_ui.plus_sheet_open = false;
        pay_controller::open_send_red_packet(g_st);
        focus_field(mobile_theme::MFLD_PAY_AMOUNT);
        return;
    }
    if action == mobile_theme::ACT_OPEN_SEND_TX {
        g_ui.plus_sheet_open = false;
        pay_controller::open_send_transfer(g_st);
        focus_field(mobile_theme::MFLD_PAY_AMOUNT);
        return;
    }
    if action == mobile_theme::ACT_OPEN_PAY_CARD {
        if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            let m = g_st.messages[arg_i];
            if m.msg_type[..] == message::MSG_TRANSFER {
                var tid: u8[>..] = [];
                if json_codec::body_str(m.raw_content[..], "transfer_id", tid) {
                    let _ = pay_controller::open_transfer_detail(g_st, tid[..]);
                }
            } else if m.msg_type[..] == message::MSG_RED_PACKET {
                var pid: u8[>..] = [];
                if json_codec::body_str(m.raw_content[..], "packet_id", pid) {
                    let _ = pay_controller::open_red_packet(g_st, pid[..]);
                }
            }
        }
        return;
    }
    if action == mobile_theme::ACT_PAY_ASSET {
        if arg_i >= 0 && arg_i < crypto_pay::ASSET_COUNT { g_st.pay_asset = arg_i; g_st.pay_err.clear(); }
        return;
    }
    if action == mobile_theme::ACT_PAY_KIND {
        g_st.pay_kind = arg_i;
        g_st.pay_err.clear();
        return;
    }
    if action == mobile_theme::ACT_PAY_SUBMIT_RP {
        if pay_controller::submit_red_packet(g_st, g_wsc) { focus_field(mobile_theme::MFLD_NONE); }
        return;
    }
    if action == mobile_theme::ACT_PAY_SUBMIT_TX {
        if pay_controller::submit_transfer(g_st, g_wsc) { focus_field(mobile_theme::MFLD_NONE); }
        return;
    }
    if action == mobile_theme::ACT_PAY_CLAIM_RP {
        let _ = pay_controller::claim_red_packet(g_st, g_wsc);
        return;
    }
    if action == mobile_theme::ACT_PAY_ACCEPT_TX {
        let _ = pay_controller::settle_transfer(g_st, g_wsc, true);
        return;
    }
    if action == mobile_theme::ACT_PAY_DECLINE_TX {
        let _ = pay_controller::settle_transfer(g_st, g_wsc, false);
        return;
    }
    if action == mobile_theme::ACT_OPEN_WALLET {
        focus_field(mobile_theme::MFLD_NONE);
        pay_controller::open_wallet_summary(g_st);
        return;
    }
    if action == mobile_theme::ACT_OPEN_WALLET_PAGE {
        if g_in_bg || !g_st.session.active { return; }
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.list_scroll_y = 0;
        pay_controller::request_wallet_refresh(g_st, false);
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_WALLET);
        return;
    }
    if action == mobile_theme::ACT_PAY_WALLET_REFRESH {
        if !g_st.pay_wallet_dirty && !g_st.pay_wallet_loading {
            pay_controller::request_wallet_refresh(g_st, true);
        }
        return;
    }
    if action == mobile_theme::ACT_PAY_WALLET_COPY_ADDR {
        if g_st.session.wallet_address.len > 0 {
            mobile_host::set_clipboard(g_st.session.wallet_address[..]);
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Wallet address copied", "已复制钱包地址"));
        }
        return;
    }
    if action == mobile_theme::ACT_PAY_WALLET_BACK {
        g_st.modal = if g_st.pay_return_modal != 0 { g_st.pay_return_modal } else { chat_state::MODAL_NONE };
        return;
    }
    if action == mobile_theme::ACT_CLOSE_PAY_MODAL {
        focus_field(mobile_theme::MFLD_NONE);
        g_st.modal = chat_state::MODAL_NONE;
        g_st.pay_pass_in.clear();
        g_st.pay_err.clear();
        return;
    }
    if action == mobile_theme::ACT_OPEN_FEEDBACK {
        if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_TABS || !g_st.session.active { return; }
        focus_field(mobile_theme::MFLD_NONE);
        mobile_feedback::open_form(g_ui.feedback,g_st);
        g_ui.list_scroll_y = 0;
        let _ = mobile_nav::nav_push(g_ui.nav,mobile_nav::SCREEN_FEEDBACK);
        return;
    }
    if action == mobile_theme::ACT_SUBMIT_FEEDBACK {
        if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_FEEDBACK { return; }
        focus_field(mobile_theme::MFLD_NONE);
        mobile_feedback::submit(g_ui.feedback,g_st,g_net);
        return;
    }
    if action == mobile_theme::ACT_OPEN_FILE_MSG {
        if arg_i < 0 || arg_i >= g_st.messages.len { return; }
        let m = g_st.messages[arg_i];
        if m.is_recalled || !chat_state::in_current_chat(g_st,m) || m.msg_type[..] != message::MSG_FILE { return; }
        if starts_with(m.file_url[..],"http://") || starts_with(m.file_url[..],"https://") {
            let _ = mobile_host::open_url(m.file_url[..]);
        } else if mobile_document::select(g_ui.document,g_st,arg_i) {
            focus_field(mobile_theme::MFLD_NONE);
            let _ = mobile_nav::nav_push(g_ui.nav,mobile_nav::SCREEN_DOCUMENT);
            mobile_document::download(g_ui.document,g_st,g_net);
        } else {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"File unavailable","文件暂不可用"));
        }
        return;
    }
    if action == mobile_theme::ACT_DOCUMENT_RETRY || action == mobile_theme::ACT_DOCUMENT_USE {
        if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_DOCUMENT || g_in_bg { return; }
        if action == mobile_theme::ACT_DOCUMENT_RETRY {
            mobile_document::download(g_ui.document,g_st,g_net);
        } else if mobile_document::can_use(arg_i,g_ui.document.path.len > 0,g_ui.document.seq,mobile_document::current(g_ui.document,g_st)) {
            if !mobile_host::document(g_ui.document.path[..],g_ui.document.name[..],arg_i) {
                chat_state::notify_toast(g_st,message::tr(g_st.zh,"Cannot open file","文件操作失败"));
            }
        }
        return;
    }
    if action == mobile_theme::ACT_RETRY_MSG { open_delivery(arg_i); return; }
    if action == mobile_theme::ACT_ABOUT {
        g_ui.update_sheet_open = true;
        mobile_host::haptic(1);
        if g_st.update_state == chat_state::UPD_IDLE || g_st.update_state == chat_state::UPD_ERROR {
            g_st.update_state = chat_state::UPD_CHECKING;
            g_st.update_check_pending = true;
        }
        return;
    }
    if action == mobile_theme::ACT_UPDATE_CHECK {
        if g_st.update_state != chat_state::UPD_DOWNLOADING {
            g_st.update_state = chat_state::UPD_CHECKING;
            g_st.update_status_msg.clear();
            g_st.update_check_pending = true;
            mobile_host::haptic(1);
        }
        return;
    }
    if action == mobile_theme::ACT_UPDATE_DOWNLOAD {
        if g_st.update_release.has_update && g_st.update_state == chat_state::UPD_AVAILABLE && !g_net.update_inflight {
            g_ui.verified_package.clear();
            g_st.update_state = chat_state::UPD_DOWNLOADING;
            g_st.update_progress_pct = 3;
            g_st.update_downloaded_bytes = 0;
            g_st.update_total_bytes = g_st.update_release.asset_size;
            g_st.update_speed_bps = 0;
            chat_state::set256(g_st.update_status_msg, message::tr(g_st.zh, "Connecting to GitHub Releases…", "正在连接 GitHub Releases…"));
            g_st.update_apply_pending = true;
            mobile_host::haptic(1);
        }
        return;
    }
    if action == mobile_theme::ACT_UPDATE_INSTALL {
        if g_st.update_state == chat_state::UPD_READY_RESTART && g_ui.verified_package.len > 0 && !g_in_bg {
            mobile_host::haptic(1);
            if mobile_host::is_ios_host() {
                if mobile_host::share_file(g_ui.verified_package[..], "application/octet-stream") {
                    chat_state::notify_toast(g_st, message::tr(g_st.zh, "Save the IPA to Files for iloader", "请将 IPA 存入“文件”，再用 iloader 安装"));
                } else {
                    chat_state::notify_toast(g_st, message::tr(g_st.zh, "Open GitHub Releases to download IPA for iloader", "请打开 GitHub Releases 下载 IPA 后用 iloader 安装"));
                }
            } else {
                let irc = mobile_host::install_apk(g_ui.verified_package[..]);
                if irc == 1 {
                    chat_state::notify_toast(g_st, message::tr(g_st.zh, "Launching Android installer…", "正在启动系统安装器…"));
                } else if irc == 2 {
                    chat_state::notify_toast(g_st, message::tr(g_st.zh, "Allow installing apps for KChat in Settings", "请在系统设置中允许 KChat 安装更新"));
                } else {
                    chat_state::notify_toast(g_st, message::tr(g_st.zh, "Installer unavailable; open Releases in browser", "安装器不可用，请点击「打开 Releases」"));
                }
            }
        }
        return;
    }
    if action == mobile_theme::ACT_UPDATE_OPEN_WEB {
        let web_u = if g_st.update_release.html_url.len > 0 { g_st.update_release.html_url[..] }
            else { "https://github.com/kense-labs/kchat/releases/latest" };
        let _ = mobile_host::open_url(web_u);
        return;
    }
    if action == mobile_theme::ACT_VIEWER_PREV { step_viewer_image(-1); return; }
    if action == mobile_theme::ACT_VIEWER_NEXT { step_viewer_image(1); return; }
    if action == mobile_theme::ACT_VIEWER_ROTATE {
        if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_IMAGE_VIEWER && !g_in_bg {
            g_ui.viewer_turns = mobile_nav::rotate_photo(g_ui.viewer_turns);
            g_ui.viewer_scale_m = 1000;
        }
        return;
    }
    if action == mobile_theme::ACT_VIEWER_SAVE || action == mobile_theme::ACT_VIEWER_SHARE || action == mobile_theme::ACT_VIEWER_COPY {
        let vi = g_ui.viewer_msg_idx;
        let visible = !g_in_bg && g_st.session.active && vi >= 0 && vi < g_st.messages.len && !g_st.messages[vi].is_recalled &&
            g_st.messages[vi].msg_id[..] == g_ui.viewer_mid[..] && chat_state::in_current_chat(g_st,g_st.messages[vi]);
        if !mobile_nav::can_export_photo(mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_IMAGE_VIEWER,
            visible,g_ui.viewer_mid.len > 0 && g_ui.viewer_mid[..] == g_ui.cached_photo[..],g_last_img_bytes.len) {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Photo not ready","当前图片尚未加载完成"));
            return;
        }
        let op = if action == mobile_theme::ACT_VIEWER_SAVE { mobile_host::PHOTO_SAVE }
            else if action == mobile_theme::ACT_VIEWER_COPY { mobile_host::PHOTO_COPY } else { mobile_host::PHOTO_SHARE };
        if !mobile_host::export_photo(g_last_img_bytes[..],op) {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Photo action unavailable","暂时无法处理图片"));
        }
        return;
    }

    // Secondary Navigation & Social / Group / Me Hub
    if action == mobile_theme::ACT_MEMBERS {
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.member_query.clear();
        g_ui.scroll_vel = 0;
        if !g_st.demo { g_st.async_group_sync_target = g_st.active_target; }
        g_ui.list_scroll_y = 0;
        let _ = mobile_nav::nav_push(g_ui.nav,mobile_nav::SCREEN_MEMBERS);
        return;
    }
    if action == mobile_theme::ACT_GROUP_SILENT {
        if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_GROUP_INFO ||
           !mobile_group_edit::begin(g_ui.group_edit,g_st,async_net::REQ_GROUP_MUTE,g_net.auth_seq) { return; }
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.confirm_name = g_st.active_title;
        g_ui.confirm_action = action;
        return;
    }
    if action == mobile_theme::ACT_OPEN_CHAT_INFO {
        if g_st.active_ch_type == 2 && !g_st.demo { g_st.async_group_sync_target = g_st.active_target; }
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.list_scroll_y = 0;
        let _ = mobile_nav::nav_push(g_ui.nav, if g_st.active_ch_type == 2 { mobile_nav::SCREEN_GROUP_INFO } else { mobile_nav::SCREEN_CHAT_INFO });
        return;
    }
    if action == mobile_theme::ACT_OPEN_PROFILE {
        if arg_i == -2 {
            open_profile_card(g_st.session.user_id[..], g_st.session.nickname[..]);
        } else if arg_i == -1 {
            open_profile_card(g_st.active_target[..], g_st.active_title[..]);
        } else if arg_i >= 0 && arg_i < (g_st.messages.len as! i32) {
            let m = g_st.messages[arg_i];
            open_profile_card(m.sender_id[..], m.sender_name[..]);
        }
        return;
    }
    if action == mobile_theme::ACT_OPEN_MEMBER_PROFILE && arg_i >= 0 && arg_i < (g_st.group_members.len as! i32) {
        let gm = g_st.group_members[arg_i];
        open_profile_card(gm.user_id[..], gm.nickname[..]);
        return;
    }
    if action == mobile_theme::ACT_SAVE_CONTACT_REMARK {
        if g_ui.focused_field == mobile_theme::MFLD_CONTACT_REMARK && g_ui.ime_composing.len > 0 {
            append_fixed128(g_st.contact_note, g_ui.ime_composing[..]);
            g_ui.ime_composing.clear();
        }
        if chat_state::save_friend_remark(g_st, g_ui.profile_uid[..], g_st.contact_note[..]) {
            chat_state::set128(g_st.contact_note, chat_state::friend_remark(g_st, g_ui.profile_uid[..]));
            focus_field(mobile_theme::MFLD_NONE);
            mobile_host::haptic(1);
        }
        return;
    }
    if action == mobile_theme::ACT_CLEAR_CONTACT_REMARK {
        g_st.contact_note.clear();
        g_ui.ime_composing.clear();
        if chat_state::friend_remark(g_st, g_ui.profile_uid[..]).len > 0 {
            let _ = chat_state::save_friend_remark(g_st, g_ui.profile_uid[..], "");
            mobile_host::haptic(1);
        }
        focus_field(mobile_theme::MFLD_NONE);
        return;
    }
    if action == mobile_theme::ACT_OPEN_ADD_FRIEND {
        g_ui.greet_text.clear();
        g_ui.quick_menu_open = false;
        g_st.in_search.clear();
        g_st.search_results.clear();
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_ADD_FRIEND);
        return;
    }
    if action == mobile_theme::ACT_OPEN_CREATE_GRP || action == mobile_theme::ACT_INVITE {
        g_ui.invite_target.clear();
        if action == mobile_theme::ACT_INVITE && g_st.active_ch_type == 2 { g_ui.invite_target = g_st.active_target; }
        g_ui.list_scroll_y = 0;
        g_ui.quick_menu_open = false;
        g_st.picked.clear();
        g_st.in_group_name.clear();
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_CREATE_GRP);
        return;
    }
    if action == mobile_theme::ACT_OPEN_FAVORITES {
        g_ui.plus_sheet_open = false;
        g_ui.list_scroll_y = 0;
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_FAVORITES);
        return;
    }
    if action == mobile_theme::ACT_OPEN_SESSIONS || action == mobile_theme::ACT_REFRESH_DEVICES {
        if action == mobile_theme::ACT_OPEN_SESSIONS {
            let _ = mobile_nav::nav_push(g_ui.nav,mobile_nav::SCREEN_SESSIONS);
        }
        if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_SESSIONS {
            g_ui.list_scroll_y = 0;
            mobile_devices::request(g_ui.devices,g_st,g_net,false);
        }
        return;
    }
    if action == mobile_theme::ACT_OPEN_QR_CARD {
        g_ui.quick_menu_open = false;
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_QR_CARD);
        return;
    }
    if action == mobile_theme::ACT_OPEN_QR_SCAN {
        g_ui.quick_menu_open = false;
        if !g_st.session.active { return; }
        g_ui.qr_login.status.clear();
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_QR_SCAN);
        if mobile_host::qr_scan_supported() {
            g_pending_perm_action = 4;
            mobile_host::request_permission(mobile_host::PERM_CAMERA);
        }
        return;
    }
    if action == mobile_theme::ACT_QR_CAMERA {
        if !g_st.session.active || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_QR_SCAN { return; }
        if g_ui.qr_album_pick || g_ui.media_selection.id != 0 { return; }
        if mobile_host::is_mobile_host() {
            g_pending_perm_action = 4;
            mobile_host::request_permission(mobile_host::PERM_CAMERA);
        } else {
            start_qr_camera_capture();
        }
        return;
    }
    if action == mobile_theme::ACT_QR_ALBUM {
        if !g_st.session.active || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_QR_SCAN { return; }
        if g_ui.qr_album_pick || g_ui.media_selection.id != 0 { return; }
        let req_id = g_ui.next_media_req_id; g_ui.next_media_req_id += 1;
        g_ui.qr_album_pick = true;
        g_ui.qr_album_req = req_id;
        mobile_host::pick_media(req_id, mobile_host::MEDIA_PHOTO);
        return;
    }
    if action == mobile_theme::ACT_QR_CONFIRM_LOGIN {
        if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_QR_CONFIRM { return; }
        let _ = mobile_qr_login::start_authorize(g_ui.qr_login, g_net, g_st);
        return;
    }
    if action == mobile_theme::ACT_QR_CANCEL_LOGIN {
        cancel_qr_login();
        return;
    }
    if action == mobile_theme::ACT_OPEN_BLOCKED {
        g_ui.list_scroll_y = 0;
        g_st.async_blocked_pending = !g_st.demo;
        if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_BLOCKED { let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_BLOCKED); }
        return;
    }
    if action == mobile_theme::ACT_OPEN_SETTINGS_SUB {
        g_ui.settings_sub = arg_i;
        g_ui.list_scroll_y = 0;
        g_ui.scroll_vel = 0;
        if arg_i == 1 && g_st.in_zhipu_key.len == 0 { g_st.in_zhipu_key = g_st.zhipu_api_key; }
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_SETTINGS_DETAIL);
        return;
    }
    if action == mobile_theme::ACT_SEARCH_SUBMIT {
        focus_field(mobile_theme::MFLD_NONE);
        if g_st.in_search.len > 0 && !g_st.demo {
            let _ = async_net::request_search_users(g_net, g_st.session.server_url[..], g_st.session.app_key[..], g_st.session.authorization[..], g_st.in_search[..]);
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Searching…", "正在搜索用户…"));
        }
        return;
    }
    if action == mobile_theme::ACT_SEARCH_REMOTE && g_ui.history_search {
        if arg_i >= 0 && arg_i < g_st.search_hits.len && g_st.find_query[..] == g_st.in_search[..] {
            focus_field(mobile_theme::MFLD_NONE);
            let _ = chat_state::request_search(g_st, g_wsc, arg_i);
        }
        return;
    }
    if action == mobile_theme::ACT_SEARCH_OPEN_HIT || action == mobile_theme::ACT_SEARCH_REMOTE {
        let remote = action == mobile_theme::ACT_SEARCH_REMOTE;
        if arg_i < 0 || (remote && (!chat_state::lookup_current(g_st) || arg_i >= g_st.lookup_hits.len)) ||
           (!remote && arg_i >= g_st.messages.len) { return; }
        let hit = if remote { g_st.lookup_hits[arg_i] } else { g_st.messages[arg_i] };
        if hit.is_recalled || hit.msg_id.len == 0 || (g_ui.history_search && !chat_state::in_current_chat(g_st, hit)) { return; }
        if !g_ui.history_search {
            let title = chat_state::resolve_conv_title(g_st, hit.conv_target[..], hit.channel_type, hit.conv_target[..]);
            chat_state::open_or_create_conversation(g_st, g_wsc, hit.conv_target[..], hit.channel_type, title, true);
            mobile_ui_chat::enter_conversation(g_st,g_ui);
        }
        chat_state::locate(g_st, g_wsc, hit.msg_id[..]);
        show_mobile_result();
        return;
    }
    if action == mobile_theme::ACT_SEARCH_USER_APPLY && arg_i >= 0 && arg_i < (g_st.search_results.len as! i32) {
        let u = g_st.search_results[arg_i];
        start_contact_change(async_net::REQ_FRIEND_APPLY,u.user_id[..],u.nickname[..],false,g_ui.greet_text[..]);
        return;
    }
    if action == mobile_theme::ACT_CREATE_GRP_TOGGLE && arg_i >= 0 && arg_i < (g_st.friends.len as! i32) {
        let uid = g_st.friends[arg_i].user_id[..];
        var found: i64 = -1;
        for pi in g_st.picked.len { if g_st.picked[pi].val[..] == uid { found = pi; break; } }
        if found >= 0 {
            var k = found;
            while k + 1 < g_st.picked.len { g_st.picked[k] = g_st.picked[k + 1]; k += 1; }
            g_st.picked.pop();
        } else {
            g_st.picked.push(api_client::make_str_item(uid));
        }
        return;
    }
    if action == mobile_theme::ACT_CREATE_GRP_SUBMIT {
        if g_st.picked.len == 0 { return; }
        if g_ui.focused_field == mobile_theme::MFLD_GROUP_NAME {
            focus_field(mobile_theme::MFLD_NONE);
        }
        if g_ui.invite_target.len > 0 {
            if g_st.active_target[..] != g_ui.invite_target[..] || g_st.active_ch_type != 2 { return; }
            var err: u8[>..] = [];
            if g_st.demo {
                for f in g_st.friends {
                    for picked in g_st.picked {
                        if picked.val[..] == f.user_id[..] { g_st.group_members.push(f); break; }
                    }
                }
                chat_state::sync_group_faces(g_st);
            } else if !api_client::invite_group_members(chat_state::make_api(g_st),g_ui.invite_target[..],g_st.picked[..],err) {
                chat_state::notify_toast(g_st,err[..]);
                return;
            } else { g_st.async_group_sync_target = g_ui.invite_target; }
            g_ui.invite_target.clear();
            g_st.picked.clear();
            let _ = mobile_nav::nav_pop(g_ui.nav);
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Invited","已邀请"));
            return;
        }
        let gname = if g_st.in_group_name.len > 0 { g_st.in_group_name[..] } else { message::tr(g_st.zh, "New Group", "新建群聊") };
        if g_st.demo {
            var g = api_client::GroupItem { member_count: g_st.picked.len + 1, my_role: 1, .. };
            let gid = str("grp_local_", g_st.groups.len + 1);
            chat_state::set128(g.group_id, gid[..]);
            chat_state::set128(g.group_name, gname);
            g_st.groups.push(g);
            chat_state::open_or_create_conversation(g_st, g_wsc, gid[..], 2, gname, false);
            mobile_ui_chat::enter_conversation(g_st,g_ui);
            let _ = mobile_nav::nav_pop(g_ui.nav);
            let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_CHAT);
        } else {
            var out_g = api_client::GroupItem { .. };
            var err: u8[>..] = [];
            if api_client::create_group(chat_state::make_api(g_st), gname, g_st.picked[..], out_g, err) {
                g_st.groups.push(out_g);
                chat_state::open_or_create_conversation(g_st, g_wsc, out_g.group_id[..], 2, out_g.group_name[..], false);
                mobile_ui_chat::enter_conversation(g_st,g_ui);
                let _ = mobile_nav::nav_pop(g_ui.nav);
                let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_CHAT);
            } else {
                chat_state::notify_toast(g_st, if err.len > 0 { err[..] } else { message::tr(g_st.zh, "Create group failed", "建群失败") });
            }
        }
        return;
    }
    if action == mobile_theme::ACT_FWD_PICK_TARGET {
        if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_FORWARD_PICK ||
           arg_i < 0 || arg_i >= g_st.recipients.len { return; }
        let recipient = g_st.recipients[arg_i];
        g_ui.confirm_target = recipient.target_id;
        g_ui.confirm_channel = recipient.channel_type;
        g_ui.confirm_name = if recipient.title.len > 0 { recipient.title } else { recipient.target_id };
        g_ui.confirm_action = action;
        return;
    }
    if action == mobile_theme::ACT_GRP_PIN_TOGGLE { chat_state::toggle_conv_top(g_st, g_wsc, g_st.active_target[..], g_st.active_ch_type); return; }
    if action == mobile_theme::ACT_GRP_MUTE_TOGGLE { chat_state::toggle_conv_mute(g_st, g_wsc, g_st.active_target[..], g_st.active_ch_type); return; }
    if action == mobile_theme::ACT_EDIT_GROUP_FIELD {
        if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_GROUP_INFO { return; }
        if arg_i != async_net::REQ_GROUP_ALIAS && arg_i != async_net::REQ_GROUP_NOTICE && arg_i != async_net::REQ_GROUP_TITLE { return; }
        if !mobile_group_edit::begin(g_ui.group_edit,g_st,arg_i,g_net.auth_seq) {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Please try again shortly","请稍后再试"));
            return;
        }
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.group_edit.scroll = g_ui.list_scroll_y;
        g_ui.list_scroll_y = 0;
        g_ui.scroll_vel = 0;
        let _ = mobile_nav::nav_push(g_ui.nav,mobile_nav::SCREEN_GROUP_EDIT);
        if arg_i != async_net::REQ_GROUP_NOTICE || chat_state::can_announce(g_st) {
            focus_field(group_input(arg_i));
        }
        return;
    }
    if action == mobile_theme::ACT_RENAME_GROUP || action == mobile_theme::ACT_GRP_SAVE_ANNOUNCE || action == mobile_theme::ACT_GRP_SAVE_NICK || action == mobile_theme::ACT_CLEAR_GROUP_FIELD {
        if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_GROUP_EDIT || g_ui.group_edit.seq != 0 ||
            !mobile_group_edit::current(g_ui.group_edit,g_st,g_net.auth_seq) { return; }
        if action == mobile_theme::ACT_CLEAR_GROUP_FIELD {
            g_ui.ime_composing.clear();
            g_ui.group_edit.draft.clear();
            g_ui.group_edit.overflow = false;
            g_ui.group_edit.failed = false;
            g_ui.restart_input = true;
            focus_field(group_input(g_ui.group_edit.kind));
            return;
        }
        let kind = if action == mobile_theme::ACT_RENAME_GROUP { async_net::REQ_GROUP_TITLE }
            else if action == mobile_theme::ACT_GRP_SAVE_ANNOUNCE { async_net::REQ_GROUP_NOTICE } else { async_net::REQ_GROUP_ALIAS };
        if kind != g_ui.group_edit.kind { return; }
        focus_field(mobile_theme::MFLD_NONE);
        submit_group_change();
        return;
    }
    if action == mobile_theme::ACT_PROFILE_CHAT {
        let nm = chat_state::resolve_user_name(g_st, g_ui.profile_uid[..], g_ui.profile_name[..], false);
        for i in g_ui.nav.depth {
            if g_ui.nav.items[i] == mobile_nav::SCREEN_CHAT {
                mobile_ui_chat::remember_position(g_st,g_ui);
                break;
            }
        }
        chat_state::open_or_create_conversation(g_st, g_wsc, g_ui.profile_uid[..], 1, nm, false);
        mobile_ui_chat::enter_conversation(g_st,g_ui);
        mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_CHAT);
        return;
    }
    if action == mobile_theme::ACT_PROFILE_BLOCK || action == mobile_theme::ACT_PROFILE_DEL_FR {
        let kind = if action == mobile_theme::ACT_PROFILE_DEL_FR { async_net::REQ_FRIEND_REMOVE }
            else if chat_state::is_blocked_user(g_st,g_ui.profile_uid[..]) { async_net::REQ_USER_UNBLOCK }
            else { async_net::REQ_USER_BLOCK };
        start_contact_change(kind,g_ui.profile_uid[..],g_ui.profile_name[..],kind != async_net::REQ_USER_UNBLOCK);
        return;
    }
    if action == mobile_theme::ACT_UNBLOCK_USER && arg_i >= 0 && arg_i < g_st.blocked_users.len {
        let u = g_st.blocked_users[arg_i];
        start_contact_change(async_net::REQ_USER_UNBLOCK,u.user_id[..],u.nickname[..],false);
        return;
    }
    if action == mobile_theme::ACT_REVOKE_SESSION {
        if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_SESSIONS ||
           !mobile_devices::choose(g_ui.devices,g_st,arg_i) { return; }
        g_ui.confirm_action = action;
        if arg_i == -1 {
            chat_state::set128(g_ui.confirm_name,message::tr(g_st.zh,"This device stays signed in","当前设备将保持登录"));
        } else {
            let row = g_st.sessions[arg_i];
            chat_state::set128(g_ui.confirm_name,if row.label.len > 0 { row.label[..] } else { row.device_id[..] });
        }
        return;
    }
    if action == mobile_theme::ACT_FAV_COPY && arg_i >= 0 && arg_i < (g_st.favorites.len as! i32) {
        var pv: u8[>..] = [];
        message::parse_message_preview(g_st.favorites[arg_i].msg.msg_type[..], g_st.favorites[arg_i].msg.msg_content[..], pv, g_st.zh);
        mobile_host::set_clipboard(pv[..]);
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Copied", "已复制"));
        return;
    }
    if action == mobile_theme::ACT_SAVE_MY_NICK {
        if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_PROFILE_CARD ||
            g_ui.profile_uid[..] != g_st.session.user_id[..] { return; }
        focus_field(mobile_theme::MFLD_NONE);
        if g_ui.portrait.seq != 0 && !g_ui.portrait.group {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Wait for the avatar upload","请等待头像上传完成"));
            return;
        }
        mobile_profile::submit(g_ui.nickname_change,g_st,g_net);
        return;
    }
    if action == mobile_theme::ACT_PICK_MY_AVATAR || action == mobile_theme::ACT_PICK_GROUP_AVATAR {
        if g_ui.portrait.seq != 0 || g_ui.media_selection.id != 0 ||
           (action == mobile_theme::ACT_PICK_MY_AVATAR && g_ui.nickname_change.seq != 0) { return; }
        var pick = mobile_media::begin(g_st,g_ui.next_media_req_id,true);
        pick.group = action == mobile_theme::ACT_PICK_GROUP_AVATAR;
        if !pick.group { pick.target = pick.owner; }
        if !portrait_context(pick) {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Cannot update avatar","无法更新头像"));
            return;
        }
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.next_media_req_id += 1;
        g_ui.media_selection = pick;
        mobile_host::pick_media(pick.id,mobile_host::MEDIA_PORTRAIT);
        return;
    }

    // Contacts Tab Actions
    if action >= mobile_theme::ACT_CONTACTS_TAB_BASE && action < mobile_theme::ACT_CONTACTS_TAB_BASE + 3 {
        g_st.contacts_tab = arg_i;
        if arg_i == chat_state::TAB_REQUESTS && !g_st.demo { g_st.async_contacts_pending = true; }
        g_ui.list_scroll_y = 0;
        return;
    }
    if action == mobile_theme::ACT_OPEN_FRIEND_CHAT && arg_i >= 0 && arg_i < (g_st.friends.len as! i32) {
        focus_field(mobile_theme::MFLD_NONE);
        let fr = g_st.friends[arg_i];
        open_profile_card(fr.user_id[..], fr.nickname[..]);
        return;
    }
    if action == mobile_theme::ACT_OPEN_GROUP_CHAT && arg_i >= 0 && arg_i < (g_st.groups.len as! i32) {
        focus_field(mobile_theme::MFLD_NONE);
        let gr = g_st.groups[arg_i];
        let title = if gr.group_name.len > 0 { gr.group_name[..] } else { gr.group_id[..] };
        chat_state::open_or_create_conversation(g_st, g_wsc, gr.group_id[..], 2, title, false);
        mobile_ui_chat::enter_conversation(g_st,g_ui);
        let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_CHAT);
        return;
    }
    if action == mobile_theme::ACT_ACCEPT_REQ || action == mobile_theme::ACT_REJECT_REQ || action == mobile_theme::ACT_CANCEL_REQ {
        if arg_i < 0 || arg_i >= g_st.requests.len { return; }
        let r = g_st.requests[arg_i];
        let kind = if action == mobile_theme::ACT_ACCEPT_REQ { async_net::REQ_FRIEND_ACCEPT }
            else if action == mobile_theme::ACT_CANCEL_REQ { async_net::REQ_FRIEND_CANCEL }
            else { async_net::REQ_FRIEND_DECLINE };
        start_contact_change(kind,r.user_id[..],r.nickname[..],kind != async_net::REQ_FRIEND_ACCEPT);
        return;
    }

    // Settings Actions
    if action == mobile_theme::ACT_COMPACT_DENSITY || action == mobile_theme::ACT_REDUCE_MOTION {
        if action == mobile_theme::ACT_COMPACT_DENSITY {
            g_st.compact_density = !g_st.compact_density;
        } else if !g_system_motion_disabled {
            g_st.reduced_motion = !g_st.reduced_motion;
        } else {
            g_st.reduced_motion = true;
        }
        save_mobile_prefs_and_sync();
        return;
    }
    if action >= mobile_theme::ACT_SET_LANG_BASE && action < mobile_theme::ACT_SET_LANG_BASE + 3 {
        let idx = action - mobile_theme::ACT_SET_LANG_BASE;
        let lang = if idx == 0 { message::LANG_ZH } else if idx == 1 { message::LANG_EN } else { message::LANG_FA };
        chat_state::set_language(g_st, lang, true);
        g_ui.lang_sheet_open = false;
        save_mobile_prefs();
        return;
    }
    if action >= mobile_theme::ACT_SET_RTL_BASE && action < mobile_theme::ACT_SET_RTL_BASE + 3 {
        chat_state::set_rtl_mode(g_st, action - mobile_theme::ACT_SET_RTL_BASE);
        save_mobile_prefs();
        return;
    }
    if action >= mobile_theme::ACT_SET_THEME_BASE && action < mobile_theme::ACT_SET_THEME_BASE + 3 {
        let idx = action - mobile_theme::ACT_SET_THEME_BASE;
        g_st.theme_mode = idx;
        g_st.dark = if idx == 1 { true } else if idx == 2 { false } else { g_ui.sys_dark };
        save_mobile_prefs_and_sync();
        return;
    }
    if action >= mobile_theme::ACT_SET_ACCENT_BASE && action < mobile_theme::ACT_SET_ACCENT_BASE + 6 {
        g_st.accent = arg_i;
        save_mobile_prefs_and_sync();
        return;
    }
    if action >= mobile_theme::ACT_SET_FONT_BASE && action < mobile_theme::ACT_SET_FONT_BASE + 3 {
        g_st.font_size_level = mobile_nav::clamp_font_level(arg_i);
        save_mobile_prefs_and_sync();
        return;
    }
    if action == mobile_theme::ACT_TOGGLE_NOTIFY_SND { g_st.notify_sound = !g_st.notify_sound; save_mobile_prefs_and_sync(); return; }
    if action == mobile_theme::ACT_TOGGLE_NOTIFY_DND { g_st.notify_dnd = !g_st.notify_dnd; save_mobile_prefs_and_sync(); return; }
    if action == mobile_theme::ACT_TOGGLE_NOTIFY_PRV { g_st.notify_preview = !g_st.notify_preview; save_mobile_prefs_and_sync(); return; }
    if action == mobile_theme::ACT_TOGGLE_VOICE_TR { g_st.voice_auto_translate = !g_st.voice_auto_translate; save_mobile_prefs(); return; }
    if action == mobile_theme::ACT_SAVE_ZHIPU_KEY {
        focus_field(mobile_theme::MFLD_NONE);
        g_st.zhipu_api_key = g_st.in_zhipu_key;
        save_mobile_prefs();
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Translation API key saved", "智谱翻译 Key 已保存"));
        return;
    }
    if action == mobile_theme::ACT_CLEAR_CACHE {
        mobile_document::close(g_ui.document);
        clear_mobile_images();
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Cache cleared", "已清理本地媒体缓存"));
        return;
    }
    if action == mobile_theme::ACT_OFFLINE_PUSH {
        if !g_st.session.active || g_st.demo || !mobile_host::is_android_host() { return; }
        if !mobile_push::toggle(g_ui.push, g_ui.sandbox_dir[..]) {
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Cannot change offline notifications", "无法更改离线通知设置"));
        } else if g_ui.push.enabled {
            mobile_host::request_permission(mobile_host::PERM_NOTIFICATIONS);
        }
        return;
    }
    if action == mobile_theme::ACT_NOTIFY_PERM {
        mobile_host::request_permission(mobile_host::PERM_NOTIFICATIONS);
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Requested notification permission", "已请求系统通知权限"));
        return;
    }
    if action == mobile_theme::ACT_REFRESH {
        g_ui.quick_menu_open = false;
        if g_st.session.active && !g_st.demo {
            g_st.async_contacts_pending = true;
            g_st.async_groups_pending = true;
            chat_state::refresh_ws_bootstrap(g_st, g_wsc);
        } else if g_st.demo {
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Up to date", "已是最新消息"));
        }
        return;
    }
    if action == mobile_theme::ACT_LOGOUT {
        if !g_st.session.active || g_in_bg || g_ui.tab != mobile_nav::TAB_ME ||
           mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_TABS { return; }
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.confirm_id = g_st.session.user_id;
        g_ui.logout_generation = g_net.auth_seq;
        g_ui.confirm_name = if g_st.session.nickname.len > 0 { g_st.session.nickname } else { g_st.session.user_id };
        g_ui.confirm_action = action;
        return;
    }
}

fn try_request_mobile_portrait(id: const u8[:], ref: const u8[:]) -> bool {
    if id.len == 0 || !starts_with(ref, "portrait:") || ref.len != 41 { return false; }
    let cached = mobile_nav::lru_find(g_ui.img_lru,ref);
    if cached >= 0 && (g_ui.img_lru.slots[cached].ready || g_ui.img_lru.slots[cached].retry_ms > ws_client::mono_ms()) { return false; }
    if !g_wsc.connected || media_queue::available(g_st.media_requests[..], id, ref) < 0 { return false; }
    g_portrait_serial += 1;
    let tag = str("media:", g_portrait_serial);
    if ws_client::query(g_wsc, tag, "qry_portrait", id, ref) {
        let _ = media_queue::register(g_st.media_requests, id, ref, tag, g_portrait_serial, ws_client::mono_ms());
        return true;
    }
    return false;
}

fn pump_mobile_portraits() {
    if !g_st.session.active || g_st.demo { return; }
    let now = ws_client::mono_ms();
    // 1. Install completed portrait responses into the host GPU texture cache
    for _ in 4 {
        let idx = media_queue::next_ready(g_st.media_requests[..], now);
        if idx < 0 || idx >= media_queue::WINDOW { break; }
        let req = g_st.media_requests[idx];
        let start = media_queue::offset(idx);
        var uploaded = false;
        if req.size > 4 && start + req.size <= g_st.media_bytes.len {
            let slice = g_st.media_bytes[start..start + req.size];
            let w, h = thumbnail::dimensions(slice);
            if w > 0 && w == h && w <= 144 && 4 + w * h * 4 <= slice.len {
                var evicted: i32 = 0;
                let img_id = mobile_nav::lru_insert(g_ui.img_lru, req.ref[..], true, evicted);
                if evicted > 0 { mobile_host::evict_image(evicted); }
                if img_id > 0 && mobile_host::upload_image_rgba(img_id, w as! i32, h as! i32, slice[4..4 + w * h * 4]) {
                    uploaded = true;
                    mobile_host::request_redraw();
                }
            }
        }
        if !uploaded && req.id.len > 0 {
            var ev2: i32 = 0;
            let slot = mobile_nav::lru_touch_or_alloc(g_ui.img_lru,req.ref[..],ev2);
            if slot >= 0 { g_ui.img_lru.slots[slot].retry_ms = now + 30000; }
            if ev2 > 0 { mobile_host::evict_image(ev2); }
        }
        g_st.media_requests[idx] = media_queue::Request { .. };
    }
    if !g_wsc.connected { return; }
    // 2. Request missing self, group, friend, and member portraits (bounded burst per tick)
    var sent: i32 = 0;
    if try_request_mobile_portrait(g_st.session.user_id[..], g_st.session.avatar[..]) { sent += 1; }
    for g in g_st.groups {
        if sent >= 4 { break; }
        if try_request_mobile_portrait(g.group_id[..], g.group_portrait[..]) { sent += 1; }
        for f in g.faces {
            if sent >= 4 { break; }
            if try_request_mobile_portrait(f.uid[..], f.photo[..]) { sent += 1; }
        }
    }
    for f in g_st.friends {
        if sent >= 4 { break; }
        if try_request_mobile_portrait(f.user_id[..], f.avatar[..]) { sent += 1; }
    }
    for u in g_st.group_members {
        if sent >= 4 { break; }
        if try_request_mobile_portrait(u.user_id[..], u.avatar[..]) { sent += 1; }
    }
}

fn clear_mobile_images() {
    for i in g_ui.img_lru.count {
        let id = g_ui.img_lru.slots[i].image_id;
        if id > 0 { mobile_host::evict_image(id); }
    }
    mobile_nav::lru_clear(g_ui.img_lru);
    g_img_dl_active = false;
    g_ui.cached_photo.clear();
    g_last_img_bytes.clear();
}

fn fetch_mobile_image(m: const chat_state::ChatMessage&, viewer: bool) -> bool {
    if m.is_recalled || m.msg_type[..] != message::MSG_IMG || m.msg_id.len == 0 || m.file_url.len == 0 ||
       m.file_size <= 0 || m.file_size > attachments::LIMIT || !chat_state::in_current_chat(g_st,m) { return false; }
    let slot = mobile_nav::lru_find(g_ui.img_lru,m.msg_id[..]);
    if slot >= 0 && ws_client::mono_ms() < g_ui.img_lru.slots[slot].retry_ms { return false; }
    if slot >= 0 && g_ui.img_lru.slots[slot].ready && (!viewer || g_ui.cached_photo[..] == m.msg_id[..]) { return false; }
    if !async_net::request_att_download(g_net,g_st.session.server_url[..],g_st.session.app_key[..],
        g_st.session.authorization[..],m.msg_id[..],m.file_url[..],m.file_size,true) { return false; }
    g_img_dl_mid = m.msg_id;
    g_ui.photo_seq = g_net.att_dl_seq;
    g_img_dl_active = true;
    return true;
}

fn pump_mobile_images() {
    if !g_st.session.active || g_st.demo { return; }
    let sc = mobile_nav::nav_current(g_ui.nav);
    if sc == mobile_nav::SCREEN_IMAGE_VIEWER {
        let vi = g_ui.viewer_msg_idx;
        if vi < 0 || vi >= g_st.messages.len || g_st.messages[vi].msg_id[..] != g_ui.viewer_mid[..] {
            g_ui.viewer_msg_idx = -1;
            for i in g_st.messages.len {
                if g_st.messages[i].msg_id[..] == g_ui.viewer_mid[..] { g_ui.viewer_msg_idx = i as! i32; break; }
            }
        }
        if !g_img_dl_active && g_ui.viewer_msg_idx >= 0 { let _ = fetch_mobile_image(g_st.messages[g_ui.viewer_msg_idx],true); }
        return;
    }
    if g_img_dl_active || (sc != mobile_nav::SCREEN_CHAT && !(sc == mobile_nav::SCREEN_SEARCH && g_ui.history_search)) { return; }
    // The previous frame contains only visible message and gallery targets.
    for h in g_fb.hits {
        let i = h.arg_i;
        if i < 0 { continue; }
        if sc == mobile_nav::SCREEN_SEARCH && h.action == mobile_theme::ACT_SEARCH_REMOTE && i < g_st.search_hits.len {
            if fetch_mobile_image(g_st.search_hits[i],false) { return; }
        } else if ((sc == mobile_nav::SCREEN_CHAT && h.action == mobile_theme::ACT_OPEN_IMAGE) ||
            (sc == mobile_nav::SCREEN_SEARCH && h.action == mobile_theme::ACT_SEARCH_OPEN_HIT)) && i < g_st.messages.len {
            if fetch_mobile_image(g_st.messages[i],false) { return; }
        }
    }
}

fn ensure_brand_logos_uploaded() {
    if g_brands_uploaded { return; }
    let ok0 = mobile_host::upload_image_encoded(mobile_kmob::BRAND_ALL_IMAGE_ID, embed_file("assets/brand/feed-all-128.png"), 128);
    let ok1 = mobile_host::upload_image_encoded(mobile_kmob::BRAND_GH_IMAGE_ID, embed_file("assets/brand/github-128.png"), 128);
    let ok2 = mobile_host::upload_image_encoded(mobile_kmob::BRAND_HN_IMAGE_ID, embed_file("assets/brand/hn-128.png"), 128);
    let ok3 = mobile_host::upload_image_encoded(mobile_kmob::BRAND_X_IMAGE_ID, embed_file("assets/brand/x-128.png"), 128);
    g_brands_uploaded = ok0 || ok1 || ok2 || ok3;
}

fn pump_aurora_shaders() {
    ensure_brand_logos_uploaded();
    if g_st.session.active {
        if g_ui.intro_active { g_ui.intro_active = false; g_ui.intro_leaving = false; }
        return;
    }
    let now = ws_client::now_ms();
    g_ui.now_ms = now;
    if !g_ui.logo_uploaded {
        if mobile_host::is_mobile_host() {
            // Android & iOS hosts preload IMAGES[APP_ICON_IMAGE_ID] from the exact full-bleed
            // app icon generated from kmobile.kcl, keeping launcher and login artwork identical.
            g_ui.logo_uploaded = true;
        } else {
            let logo_bytes = embed_file("assets/kchat-flat.png");
            if logo_bytes.len > 0 {
                g_ui.logo_uploaded = mobile_host::upload_image_encoded(mobile_kmob::APP_ICON_IMAGE_ID, logo_bytes, 256);
            }
        }
    }

    if g_ui.intro_active && g_ui.intro_leaving {
        let l_dt = if now > g_ui.intro_leave_ms { now - g_ui.intro_leave_ms } else { 0 };
        let el_dt = if now > g_ui.intro_started_ms { now - g_ui.intro_started_ms } else { 0 };
        if mobile_aurora::compute_intro_stage(el_dt, true, l_dt) == mobile_aurora::STAGE_DONE {
            g_ui.intro_active = false;
            g_ui.intro_leaving = false;
            g_st.intro_seen = true;
            g_ui.auth_started_ms = now;
            g_last_bg_mode = -1;
            g_last_bg_upload_ms = 0;
            save_mobile_prefs();
        }
    }

    if !mobile_host::is_mobile_host() { return; }
    let screen = mobile_nav::nav_current(g_ui.nav);
    if !g_ui.intro_active && screen != mobile_nav::SCREEN_AUTH { return; }

    let mode: i32 = if g_ui.intro_active { 1 } else { 2 };
    let mode_changed = (mode != g_last_bg_mode);
    let bg_period: i64 = if g_ui.intro_active { 33 } else { 48 };
    let dt_bg = if now > g_last_bg_upload_ms { now - g_last_bg_upload_ms } else { 9999 };
    var did_bg = false;
    if mode_changed || !g_ui.bg_uploaded || (!g_st.reduced_motion && dt_bg >= bg_period) {
        if g_ui.intro_active {
            let it_ms = if now > g_ui.intro_started_ms { now - g_ui.intro_started_ms } else { 0 };
            let it_s = (it_ms as f32) / 1000.0;
            let l_ms = if g_ui.intro_leaving && now > g_ui.intro_leave_ms { now - g_ui.intro_leave_ms } else { 0 };
            let lp = if g_ui.intro_leaving { mobile_aurora::hf_clamp(l_ms / 520.0, 0.0, 1.0) } else { 0.0 };
            mobile_aurora::render_intro_bg(it_s, lp, g_ui.ptr_nx, g_ui.ptr_ny, g_aurora_bg_buf);
        } else {
            let at_ms = if now > g_ui.auth_started_ms { now - g_ui.auth_started_ms } else { 0 };
            let at_s = 1.6 + (at_ms as f32) / 1000.0;
            mobile_aurora::render_auth_bg(at_s, g_ui.ptr_nx, g_ui.ptr_ny, g_aurora_bg_buf);
        }
        if mobile_host::upload_image_rgba(mobile_kmob::AUTH_BG_IMAGE_ID, mobile_aurora::BG_W, mobile_aurora::BG_H, g_aurora_bg_buf[..]) {
            g_ui.bg_uploaded = true;
            g_last_bg_upload_ms = now;
            g_last_bg_mode = mode;
            did_bg = true;
        }
    }

    // Stagger 96x24 PC-aligned silk heat-pill upload on alternate vsync frames to keep steady 60 FPS!
    var cta_alpha: f32 = 1.0;
    if g_ui.intro_active {
        let it_ms = if now > g_ui.intro_started_ms { now - g_ui.intro_started_ms } else { 0 };
        let l_ms = if g_ui.intro_leaving && now > g_ui.intro_leave_ms { now - g_ui.intro_leave_ms } else { 0 };
        let lp = if g_ui.intro_leaving { mobile_aurora::hf_clamp(l_ms / 520.0, 0.0, 1.0) } else { 0.0 };
        cta_alpha = mobile_aurora::intro_cta_alpha(it_ms / 1000.0, lp);
    }
    if cta_alpha > 0.01 {
        let cta_act = if g_ui.intro_active { mobile_theme::ACT_INTRO_ENTER } else { mobile_theme::ACT_LOGIN_WALLET };
        let pressed = mobile_theme::is_pressed(g_ui, cta_act);
        let ghov: f32 = if pressed { 1.0 } else { 0.0 };
        g_ui.heat_hov += (ghov - g_ui.heat_hov) * 0.18;
        if !pressed {
            g_ui.heat_px += (0.36 - g_ui.heat_px) * 0.10;
            g_ui.heat_py += (0.52 - g_ui.heat_py) * 0.10;
        }
        let heat_period: i64 = if pressed || g_ui.heat_hov > 0.04 { 33 } else { 66 };
        let dt_heat = if now > g_last_heat_upload_ms { now - g_last_heat_upload_ms } else { 9999 };
        let force_heat = !g_ui.heat_uploaded || (pressed != g_last_heat_pressed) || mode_changed;
        if force_heat || (!g_st.reduced_motion && !did_bg && dt_heat >= heat_period) {
            let ht = 3.8 + ((if now > g_ui.auth_started_ms { now - g_ui.auth_started_ms } else { 0 }) as f32) / 1000.0;
            mobile_aurora::render_heat_pill(ht, g_ui.heat_px, g_ui.heat_py, g_ui.heat_hov, pressed, cta_alpha, g_heat_pill_buf);
            if mobile_host::upload_image_rgba(mobile_kmob::HEAT_PILL_IMAGE_ID, mobile_aurora::HEAT_W, mobile_aurora::HEAT_H, g_heat_pill_buf[..]) {
                g_ui.heat_uploaded = true;
                g_last_heat_upload_ms = now;
                g_last_heat_pressed = pressed;
            }
        }
    }
}

fn effective_mobile_screen() -> i32 {
    let raw = mobile_nav::nav_current(g_ui.nav);
    if !g_st.session.active && raw != mobile_nav::SCREEN_SERVER_CFG { return mobile_nav::SCREEN_AUTH; }
    return raw;
}

fn tick_mobile_motion() {
    let mono = ws_client::mono_ms();
    let dt_ms: i32 = if g_ui.motion.last_tick_ms == 0 { 16 }
        else { mobile_motion::clamp_dt_ms(mono - g_ui.motion.last_tick_ms) };
    g_ui.motion.last_tick_ms = mono;

    // 1. Auto-detect route / tab / sub-view transitions across ALL 18 screens!
    let curr_sc = effective_mobile_screen();
    if curr_sc != g_last_screen {
        let mode = if curr_sc == mobile_nav::SCREEN_IMAGE_VIEWER {
            g_ui.motion.viewer_origin_x = if g_ui.touch_down_x > 0 { g_ui.touch_down_x } else { g_ui.w / 2 };
            g_ui.motion.viewer_origin_y = if g_ui.touch_down_y > 0 { g_ui.touch_down_y } else { g_ui.h / 2 };
            mobile_motion::TRANS_ZOOM_IN
        } else if g_last_screen == mobile_nav::SCREEN_IMAGE_VIEWER {
            mobile_motion::TRANS_ZOOM_OUT
        } else if curr_sc == mobile_nav::SCREEN_SEARCH || g_last_screen == mobile_nav::SCREEN_SEARCH {
            mobile_motion::TRANS_FADE
        } else if g_last_screen == mobile_nav::SCREEN_AUTH && curr_sc == mobile_nav::SCREEN_SERVER_CFG {
            mobile_motion::TRANS_MODAL_IN
        } else if g_last_screen == mobile_nav::SCREEN_SERVER_CFG && curr_sc == mobile_nav::SCREEN_AUTH {
            mobile_motion::TRANS_MODAL_OUT
        } else if g_last_screen == mobile_nav::SCREEN_AUTH || curr_sc == mobile_nav::SCREEN_AUTH {
            mobile_motion::TRANS_FADE
        } else if g_ui.nav.depth < g_last_nav_depth {
            mobile_motion::TRANS_POP
        } else {
            mobile_motion::TRANS_PUSH
        };
        mobile_motion::begin_page(g_ui.motion, g_last_screen, curr_sc, mode);
        g_last_screen = curr_sc;
        g_last_nav_depth = g_ui.nav.depth;
    } else {
        g_last_nav_depth = g_ui.nav.depth;
    }
    if g_ui.tab != g_last_tab {
        mobile_motion::begin_tab(g_ui.motion, g_last_tab, g_ui.tab);
        g_last_tab = g_ui.tab;
    }
    if g_st.contacts_tab != g_last_contacts_sub {
        mobile_motion::begin_contacts_sub(g_ui.motion, g_last_contacts_sub, g_st.contacts_tab);
        g_last_contacts_sub = g_st.contacts_tab;
    }

    // 2. Step active page transition or interactive edge-swipe spring settle
    if g_ui.motion.edge_drag_settling {
        let target_x = if g_ui.motion.edge_drag_pop { g_ui.w } else { 0 };
        g_ui.motion.edge_drag_x = mobile_motion::step_spring_dp(g_ui.motion.edge_drag_x, g_ui.motion.edge_drag_vel, target_x, dt_ms, 340, 36, g_st.reduced_motion);
        if g_ui.motion.edge_drag_x == target_x && g_ui.motion.edge_drag_vel == 0 {
            g_ui.motion.edge_drag_settling = false;
            g_ui.motion.edge_drag_active = false;
            if g_ui.motion.edge_drag_pop && (curr_sc != mobile_nav::SCREEN_CHAT || can_leave_chat()) {
                focus_field(mobile_theme::MFLD_NONE);
                let _ = pop_mobile_screen();
                g_last_screen = effective_mobile_screen();
                g_last_nav_depth = g_ui.nav.depth;
            }
            g_ui.motion.edge_drag_x = 0;
            g_ui.motion.edge_drag_pop = false;
        }
    } else if g_ui.motion.page_mode != mobile_motion::TRANS_NONE && g_ui.motion.page_p < 1000 {
        let dur = if g_ui.motion.page_dur_ms < 60 { 240 } else { g_ui.motion.page_dur_ms };
        g_ui.motion.page_p = mobile_motion::step_progress(g_ui.motion.page_p, true, dt_ms, dur, dur, g_st.reduced_motion);
        if g_ui.motion.page_p >= 1000 {
            g_ui.motion.page_mode = mobile_motion::TRANS_NONE;
        }
    }

    // 3. Step tabs & Contacts sub-view
    if g_ui.motion.tab_p < 1000 {
        g_ui.motion.tab_p = mobile_motion::step_progress(g_ui.motion.tab_p, true, dt_ms, mobile_motion::DUR_TAB_MS, mobile_motion::DUR_TAB_MS, g_st.reduced_motion);
    }
    if g_ui.motion.tab_bounce_p < 1000 {
        g_ui.motion.tab_bounce_p = mobile_motion::step_progress(g_ui.motion.tab_bounce_p, true, dt_ms, 230, 230, g_st.reduced_motion);
    }
    if g_ui.motion.contacts_sub_p < 1000 {
        g_ui.motion.contacts_sub_p = mobile_motion::step_progress(g_ui.motion.contacts_sub_p, true, dt_ms, mobile_motion::DUR_POP_MS, mobile_motion::DUR_POP_MS, g_st.reduced_motion);
    }

    // 4. Step bottom sheets & anchored '+' popover (with exit retention & drag bounce-back)
    g_ui.motion.update_sheet_p = mobile_motion::step_progress(g_ui.motion.update_sheet_p, g_ui.update_sheet_open, dt_ms, mobile_motion::DUR_SHEET_IN_MS, mobile_motion::DUR_SHEET_OUT_MS, g_st.reduced_motion);
    g_ui.motion.lang_sheet_p = mobile_motion::step_progress(g_ui.motion.lang_sheet_p, g_ui.lang_sheet_open, dt_ms, mobile_motion::DUR_SHEET_IN_MS, mobile_motion::DUR_SHEET_OUT_MS, g_st.reduced_motion);
    if g_ui.msg_menu_idx >= 0 { g_ui.motion.msg_menu_cached_idx = g_ui.msg_menu_idx; }
    g_ui.motion.msg_menu_p = mobile_motion::step_progress(g_ui.motion.msg_menu_p, g_ui.msg_menu_idx >= 0, dt_ms, mobile_motion::DUR_SHEET_IN_MS, mobile_motion::DUR_SHEET_OUT_MS, g_st.reduced_motion);
    if g_ui.motion.msg_menu_p == 0 && g_ui.msg_menu_idx < 0 { g_ui.motion.msg_menu_cached_idx = -1; }
    g_ui.motion.quick_menu_p = mobile_motion::step_progress(g_ui.motion.quick_menu_p, g_ui.quick_menu_open, dt_ms, mobile_motion::DUR_POPOVER_IN_MS, mobile_motion::DUR_POPOVER_OUT_MS, g_st.reduced_motion);
    if !g_ui.motion.sheet_dragging && (g_ui.motion.sheet_drag_y != 0 || g_ui.motion.sheet_drag_vel != 0) {
        g_ui.motion.sheet_drag_y = mobile_motion::step_spring_dp(g_ui.motion.sheet_drag_y, g_ui.motion.sheet_drag_vel, 0, dt_ms, 340, 36, g_st.reduced_motion);
    }

    // 5. Step chat composer tray spring height & contextual bars
    let target_tray_h: i32 = if g_ui.multi_select_mode { 0 }
        else if g_ui.plus_sheet_open { 236 + g_ui.safe_bottom }
        else if g_ui.emoji_sheet_open { mobile_theme::emoji_tray_height(g_ui) }
        else { g_ui.kb_height };
    if !g_ui.motion.tray_h_inited || curr_sc != mobile_nav::SCREEN_CHAT {
        g_ui.motion.tray_h_inited = true;
        g_ui.motion.tray_h_cur = target_tray_h;
        g_ui.motion.tray_h_vel = 0;
    } else if g_ui.kb_height > 0 && !g_ui.plus_sheet_open && !g_ui.emoji_sheet_open {
        g_ui.motion.tray_h_cur = target_tray_h;
        g_ui.motion.tray_h_vel = 0;
    } else {
        g_ui.motion.tray_h_cur = mobile_motion::step_spring_dp(g_ui.motion.tray_h_cur, g_ui.motion.tray_h_vel, target_tray_h, dt_ms, 320, 36, g_st.reduced_motion);
    }
    g_ui.motion.plus_p = mobile_motion::step_progress(g_ui.motion.plus_p, g_ui.plus_sheet_open && !g_ui.multi_select_mode, dt_ms, 210, 150, g_st.reduced_motion);
    g_ui.motion.emoji_p = mobile_motion::step_progress(g_ui.motion.emoji_p, g_ui.emoji_sheet_open && !g_ui.multi_select_mode, dt_ms, 210, 150, g_st.reduced_motion);
    g_ui.motion.reply_p = mobile_motion::step_progress(g_ui.motion.reply_p, g_st.has_reply || g_st.has_editing, dt_ms, mobile_motion::DUR_BAR_IN_MS, mobile_motion::DUR_BAR_OUT_MS, g_st.reduced_motion);
    g_ui.motion.draft_tr_p = mobile_motion::step_progress(g_ui.motion.draft_tr_p, g_st.draft_tr_open, dt_ms, mobile_motion::DUR_BAR_IN_MS, mobile_motion::DUR_BAR_OUT_MS, g_st.reduced_motion);
    g_ui.motion.mention_p = mobile_motion::step_progress(g_ui.motion.mention_p, g_ui.mention_bar_open && g_st.active_ch_type == 2, dt_ms, mobile_motion::DUR_BAR_IN_MS, mobile_motion::DUR_BAR_OUT_MS, g_st.reduced_motion);
    g_ui.motion.multi_p = mobile_motion::step_progress(g_ui.motion.multi_p, g_ui.multi_select_mode, dt_ms, mobile_motion::DUR_BAR_IN_MS, mobile_motion::DUR_BAR_OUT_MS, g_st.reduced_motion);
    let has_draft_now = chat_state::draft_attachment_count(g_st) > 0 || g_st.in_composer.len > 0 || (g_ui.focused_field == mobile_theme::MFLD_COMPOSER && g_ui.ime_composing.len > 0);
    g_ui.motion.send_btn_p = mobile_motion::step_progress(g_ui.motion.send_btn_p, has_draft_now, dt_ms, 160, 130, g_st.reduced_motion);

    // 6. Step Hold-to-Talk overlay & target ring emphasis
    let v_open = g_ui.voice_hold_zone != mobile_nav::VOICE_HOLD_IDLE;
    if v_open { g_ui.motion.voice_last_zone = g_ui.voice_hold_zone; }
    g_ui.motion.voice_ov_p = mobile_motion::step_progress(g_ui.motion.voice_ov_p, v_open, dt_ms, 180, 160, g_st.reduced_motion);
    g_ui.motion.voice_cancel_p = mobile_motion::step_progress(g_ui.motion.voice_cancel_p, g_ui.voice_hold_zone == mobile_nav::VOICE_HOLD_CANCEL, dt_ms, 150, 140, g_st.reduced_motion);
    g_ui.motion.voice_asr_p = mobile_motion::step_progress(g_ui.motion.voice_asr_p, g_ui.voice_hold_zone == mobile_nav::VOICE_HOLD_ASR, dt_ms, 150, 140, g_st.reduced_motion);

    // 7. Step Image Viewer drag-down bounce-back
    if !g_ui.motion.viewer_dragging && (g_ui.motion.viewer_drag_y != 0 || g_ui.motion.viewer_drag_vel != 0) {
        g_ui.motion.viewer_drag_y = mobile_motion::step_spring_dp(g_ui.motion.viewer_drag_y, g_ui.motion.viewer_drag_vel, 0, dt_ms, 340, 36, g_st.reduced_motion);
    }

    // 8. Step Toast pop-in & smooth fade-out (with text cache retention)
    let live_toast = g_st.toast_text.len > 0 && (g_st.toast_until == 0 || g_ui.now_ms <= g_st.toast_until);
    if live_toast { chat_state::set128(g_ui.motion.toast_cached, g_st.toast_text[..]); }
    g_ui.motion.toast_p = mobile_motion::step_progress(g_ui.motion.toast_p, live_toast, dt_ms, mobile_motion::DUR_TOAST_IN_MS, mobile_motion::DUR_TOAST_OUT_MS, g_st.reduced_motion);
    if g_ui.motion.toast_p == 0 && !live_toast { g_ui.motion.toast_cached.clear(); }

    // 9. Step Conversation Swipe-Left spring reveal
    if g_ui.swipe_conv_idx >= 0 && chat_state::removal_index(g_st,g_ui.swipe_row) != g_ui.swipe_conv_idx {
        g_ui.swipe_conv_idx = -1;
        g_ui.swipe_offset = 0;
        g_ui.motion.swipe_cached_idx = -1;
        g_ui.motion.swipe_x_cur = 0;
    }
    if g_ui.swipe_conv_idx >= 0 { g_ui.motion.swipe_cached_idx = g_ui.swipe_conv_idx; }
    let sw_target: i32 = if g_ui.swipe_conv_idx >= 0 { g_ui.swipe_offset } else { 0 };
    if g_ui.touch_active && g_ui.swipe_conv_idx >= 0 && g_ui.touch_moved_far {
        g_ui.motion.swipe_x_cur = sw_target;
        g_ui.motion.swipe_x_vel = 0;
    } else if g_ui.motion.swipe_x_cur != sw_target || g_ui.motion.swipe_x_vel != 0 {
        g_ui.motion.swipe_x_cur = mobile_motion::step_spring_dp(g_ui.motion.swipe_x_cur, g_ui.motion.swipe_x_vel, sw_target, dt_ms, 320, 34, g_st.reduced_motion);
        if g_ui.motion.swipe_x_cur == 0 && g_ui.swipe_conv_idx < 0 { g_ui.motion.swipe_cached_idx = -1; }
    }

    // 10. Step Settings & Chat Info Toggle Switch knobs (smooth 160ms glide + track color lerp)
    let tog_vals: bool[6] = [
        g_st.notify_sound,
        g_st.notify_dnd,
        g_st.notify_preview,
        g_st.voice_auto_translate,
        chat_state::active_conv_pinned(g_st),
        chat_state::active_conv_muted(g_st)
    ];
    if !g_ui.motion.toggle_inited {
        g_ui.motion.toggle_inited = true;
        for ti in 6 { g_ui.motion.toggle_p[ti] = if tog_vals[ti] { 1000 } else { 0 }; }
    } else {
        for ti in 6 {
            g_ui.motion.toggle_p[ti] = mobile_motion::step_progress(g_ui.motion.toggle_p[ti], tog_vals[ti], dt_ms, mobile_motion::DUR_TOGGLE_MS, mobile_motion::DUR_TOGGLE_MS, g_st.reduced_motion);
        }
    }
}

fn update_mobile_visibility() {
    let covered = g_ui.msg_menu_idx >= 0 || g_ui.confirm_action != 0 || g_ui.update_sheet_open ||
        g_ui.lang_sheet_open || g_ui.voice_recording || g_ui.intro_active || g_ui.multi_select_mode ||
        g_ui.motion.edge_drag_active || g_ui.motion.edge_drag_settling;
    mobile_session::update_visibility(g_st,mobile_nav::nav_current(g_ui.nav),g_in_bg,covered,
        g_ui.chat_scroll_y,g_ui.jump_id.len > 0 || g_ui.unread.seeking || g_st.mention_seek.kind > 0);
}

fn pump_runtime() {
    if g_voice_resume_after_permission && g_voice_press_pending && !g_in_bg && !g_ui.voice_recording {
        let now = ws_client::mono_ms();
        if g_voice_resume_attempt_ms == 0 || now - g_voice_resume_attempt_ms >= 160 {
            g_voice_resume_attempt_ms = now;
            g_voice_resume_after_permission = false;
            start_mobile_recording();
        }
    }
    g_ui.member_generation = g_net.auth_seq;
    if g_ui.nickname_change.seq > 0 && !mobile_profile::current(g_ui.nickname_change,g_st,g_net.auth_seq) {
        g_ui.nickname_change = mobile_profile::NicknameChange { .. };
    }
    if g_ui.member_change.uid.len > 0 && !mobile_members::current(g_ui.member_change,g_st,g_net.auth_seq) {
        if g_ui.confirm_action == mobile_theme::ACT_MEMBER_MENU || member_action(g_ui.confirm_action) { dismiss_mobile_confirmation(); }
        g_ui.member_change = mobile_members::Selection { .. };
    }
    if g_ui.group_edit.group.len > 0 && !mobile_group_edit::current(g_ui.group_edit,g_st,g_net.auth_seq) {
        if g_ui.confirm_action == mobile_theme::ACT_GROUP_SILENT { dismiss_mobile_confirmation(); }
        if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_GROUP_EDIT { let _ = pop_mobile_screen(); }
        g_ui.group_edit = mobile_group_edit::Editor { .. };
    }
    if g_ui.confirm_action == mobile_theme::ACT_RETRY_MSG &&
       (g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_CHAT ||
        mobile_delivery::resolve(g_st,g_ui.delivery,g_net.auth_seq) < 0) { dismiss_mobile_confirmation(); }
    if g_ui.contact_change.owner.len > 0 && !mobile_contacts::current(g_ui.contact_change,g_st) {
        if g_ui.confirm_action == mobile_theme::ACT_CONFIRM_CONTACT { dismiss_mobile_confirmation(); }
        g_ui.contact_change = mobile_contacts::Change { .. };
    }
    if g_ui.devices.owner.len > 0 && !mobile_devices::current(g_ui.devices,g_st) {
        if g_ui.confirm_action == mobile_theme::ACT_REVOKE_SESSION { g_ui.confirm_action = 0; g_ui.confirm_name.clear(); }
        g_ui.devices = mobile_devices::Page { .. };
        g_staged_sessions.clear();
        g_st.sessions.clear();
    }
    if g_ui.feedback.owner.len > 0 && !mobile_feedback::current(g_ui.feedback,g_st) {
        if g_ui.focused_field == mobile_theme::MFLD_FEEDBACK { focus_field(mobile_theme::MFLD_NONE); }
        g_ui.feedback = mobile_feedback::Form { .. };
    }
    if g_ui.voice_playback.mid.len > 0 && (g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_CHAT ||
        !mobile_document::current(g_ui.voice_playback,g_st) || (g_ui.voice_playback.seq == 0 && mobile_host::audio_finished())) {
        stop_voice_playback();
    }
    if g_ui.voice_recording {
        let ms = mobile_media::elapsed(g_ui.voice_rec_ms,ws_client::mono_ms());
        g_ui.voice_seconds = ms / 1000;
        if !recording_current() || ms >= 60000 {
            g_ui.touch_active = false;
            stop_voice_recording_and_finish(if recording_current() { g_ui.voice_hold_zone } else { mobile_nav::VOICE_HOLD_CANCEL });
        }
    }
    g_ui.now_ms = ws_client::now_ms();
    tick_mobile_motion();
    pump_aurora_shaders();
    if g_ui.voice_recording { g_ui.voice_level = mobile_host::audio_level(); }

    if g_ui.scroll_vel != 0 && !g_ui.touch_active {
        let screen = mobile_nav::nav_current(g_ui.nav);
        if screen == mobile_nav::SCREEN_CHAT {
            g_ui.chat_scroll_y = mobile_nav::clamp_scroll(g_ui.chat_scroll_y + g_ui.scroll_vel, g_ui.chat_scroll_max);
        } else if screen == mobile_nav::SCREEN_TABS && g_ui.tab == mobile_nav::TAB_CHATS {
            g_ui.conv_scroll_y = mobile_nav::clamp_scroll(g_ui.conv_scroll_y - g_ui.scroll_vel, g_ui.conv_scroll_max);
        } else {
            g_ui.list_scroll_y = mobile_nav::clamp_scroll(g_ui.list_scroll_y - g_ui.scroll_vel, g_ui.list_scroll_max);
        }
        g_ui.scroll_vel = mobile_nav::decay_vel_16ms(g_ui.scroll_vel);
    }

    // Demo and live sessions share the ordered queue. The demo skips all network polling.
    ordered_forward::pump(g_ui.forward_batch,g_st,g_wsc,g_net);
    // Sync system launcher badge count
    let un = chat_state::total_unread(g_st);
    if un != g_last_badge_cnt {
        g_last_badge_cnt = un;
        mobile_host::set_badge(un as! i32);
    }

    if !g_net_started { return; }

    // 0. GitHub Releases Self-Updater (runs on Login, Offline Preview, and Logged-In sessions!)
    let unow = ws_client::mono_ms();
    let upd_idle_or_retry = g_st.update_state != chat_state::UPD_DOWNLOADING &&
        g_st.update_state != chat_state::UPD_READY_RESTART;
    let auto_due = mobile_host::is_mobile_host() && upd_idle_or_retry &&
        g_st.update_next_auto_ms > 0 && unow >= g_st.update_next_auto_ms;
    if (g_st.update_check_pending || auto_due) && !g_net.update_inflight {
        let srv_fb = if g_st.session.active && g_st.session.server_url.len > 0 { g_st.session.server_url[..] }
            else if trim(g_st.in_server[..]).len > 0 { trim(g_st.in_server[..]) }
            else { chat_state::DEFAULT_SERVER_URL };
        g_st.update_check_pending = false;
        g_st.update_auto_checked = true;
        if async_net::request_update_check(g_net,release_info::DEFAULT_API_URL,"",srv_fb) {
            g_st.update_next_auto_ms = unow + MOBILE_AUTO_UPDATE_INTERVAL_MS;
        } else {
            g_st.update_next_auto_ms = unow + MOBILE_AUTO_UPDATE_RETRY_MS;
            if g_st.update_state == chat_state::UPD_CHECKING {
                g_st.update_state = chat_state::UPD_ERROR;
                chat_state::set256(g_st.update_status_msg,message::tr(g_st.zh,"Could not check for updates. Retry.","无法检查更新，请重试"));
            }
        }
    }
    if g_st.update_apply_pending {
        g_st.update_apply_pending = false;
        g_upd_dl_start_ms = unow;
        let upd_base = if g_ui.sandbox_dir.len > 0 { g_ui.sandbox_dir[..] } else { "/tmp" };
        let upd_dir = str(upd_base,"/updates");
        let name = g_st.update_release.asset_name[..];
        let matches = if mobile_host::is_ios_host() { release_info::is_ios_ipa_asset(name) }
                      else { release_info::is_android_apk_asset(name) };
        if !matches || !async_net::request_update_apply(g_net,g_st.update_release,upd_dir[..]) {
            g_st.update_state = chat_state::UPD_ERROR;
            g_st.update_progress_pct = 0;
            chat_state::set256(g_st.update_status_msg,message::tr(g_st.zh,"Could not start the update. Retry.","无法启动更新，请重试"));
        }
    }
    if g_st.update_state == chat_state::UPD_DOWNLOADING {
        var dl_b: i64 = 0; var tot_b: i64 = 0;
        mobile_host::download_progress(dl_b, tot_b);
        if dl_b > 0 {
            g_st.update_downloaded_bytes = dl_b;
            let eff_tot = if tot_b > 0 { tot_b } else if g_st.update_release.asset_size > 0 { g_st.update_release.asset_size } else { dl_b };
            g_st.update_total_bytes = eff_tot;
            let cap_dl = if dl_b > 1073741824 { 1073741824 } else { dl_b };
            let cap_tot = if eff_tot > 1073741824 { 1073741824 } else { eff_tot };
            let raw_pct = release_info::clamp_download_pct(cap_dl, cap_tot);
            g_st.update_progress_pct = if raw_pct > 95 { 95 } else if raw_pct < 5 { 5 } else { raw_pct };
            let el_ms = if unow > g_upd_dl_start_ms { unow - g_upd_dl_start_ms } else { 1 };
            g_st.update_speed_bps = (dl_b * 1000) / el_ms;
        }
    }
    var uresp = async_net::UpdateResp { .. };
    while async_net::poll_update(g_net, uresp) {
        if uresp.kind == async_net::RESP_UPDATE_CHECK && uresp.seq == g_net.update_seq {
            if uresp.ok {
                g_st.update_release = uresp.release;
                g_st.update_next_auto_ms = unow + MOBILE_AUTO_UPDATE_INTERVAL_MS;
                g_st.update_state = update_status::checked_state(uresp.release);
                if g_st.update_state == chat_state::UPD_AVAILABLE {
                    chat_state::set256(g_st.update_status_msg, str(message::tr(g_st.zh, "New version v", "发现新版本 v"), uresp.release.latest_version[..])[..]);
                } else if g_st.update_state == update_status::PACKAGE_MISSING {
                    chat_state::set256(g_st.update_status_msg, message::tr(g_st.zh,
                        "No compatible package for this device. Check Releases or try again later.",
                        "此版本暂无适用于当前设备的安装包。请查看 Releases 或稍后重新检查。"));
                } else {
                    chat_state::set256(g_st.update_status_msg, str(message::tr(g_st.zh, "Up to date v", "已是最新版本 v"), uresp.release.current_version[..])[..]);
                }
            } else {
                g_st.update_next_auto_ms = unow + MOBILE_AUTO_UPDATE_RETRY_MS;
                if g_st.update_state == chat_state::UPD_CHECKING {
                    g_st.update_state = chat_state::UPD_ERROR;
                    chat_state::set256(g_st.update_status_msg, if uresp.err.len > 0 { uresp.err[..] } else { message::tr(g_st.zh, "Update check failed", "检查更新失败") });
                }
            }
        } else if uresp.kind == async_net::RESP_UPDATE_PROGRESS && uresp.seq == g_net.update_seq {
            if uresp.progress_pct > g_st.update_progress_pct { g_st.update_progress_pct = uresp.progress_pct; }
            if uresp.total_bytes > 0 { g_st.update_total_bytes = uresp.total_bytes; }
            if uresp.progress_stage == async_net::UPD_STAGE_PREPARE {
                chat_state::set256(g_st.update_status_msg, message::tr(g_st.zh, "Fetching SHA256SUMS manifest…", "正在获取 SHA256SUMS 校验清单…"));
            } else if uresp.progress_stage == async_net::UPD_STAGE_DOWNLOAD {
                let dl_msg = if mobile_host::is_ios_host() {
                    message::tr(g_st.zh, "Streaming IPA from GitHub Releases…", "正在从 GitHub Releases 流式下载 IPA…")
                } else {
                    message::tr(g_st.zh, "Streaming APK from GitHub Releases…", "正在从 GitHub Releases 流式下载 APK…")
                };
                chat_state::set256(g_st.update_status_msg, dl_msg);
            }
        } else if uresp.kind == async_net::RESP_UPDATE_APPLY && uresp.seq == g_net.update_seq {
            if g_st.update_state != chat_state::UPD_DOWNLOADING { continue; }
            if uresp.ok && uresp.update_apply.ok && uresp.update_apply.staged_path.len > 0 &&
                uresp.update_apply.sha256.len == 64 && uresp.update_apply.new_version[..] == g_st.update_release.latest_version[..] {
                g_st.update_state = chat_state::UPD_READY_RESTART;
                g_st.update_progress_pct = 100;
                if g_st.update_release.asset_size > 0 {
                    g_st.update_downloaded_bytes = g_st.update_release.asset_size;
                    g_st.update_total_bytes = g_st.update_release.asset_size;
                }
                g_ui.verified_package = uresp.update_apply.staged_path;
                if mobile_host::is_ios_host() {
                    // iOS cannot install the file. Let the user open the share
                    // sheet explicitly, even when verification finished in the background.
                    chat_state::set256(g_st.update_status_msg,message::tr(g_st.zh,"Verified IPA ready to share","IPA 已校验，可导出"));
                    chat_state::notify_toast(g_st,message::tr(g_st.zh,"Tap Share IPA to save it for iloader","点击导出 IPA，保存后可用 iloader 安装"));
                } else {
                    chat_state::set256(g_st.update_status_msg, message::tr(g_st.zh, "SHA-256 verified · Ready to install", "SHA-256 校验通过 · 准备安装"));
                    let irc = mobile_host::install_apk(g_ui.verified_package[..]);
                    if irc == 1 {
                        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Verified · Opening Android installer…", "SHA-256 校验通过，正在拉起系统安装器…"));
                    } else if irc == 2 {
                        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Allow KChat to install updates in Settings", "请在设置中允许 KChat 安装更新"));
                    }
                }
            } else {
                g_st.update_state = chat_state::UPD_ERROR;
                g_st.update_progress_pct = 0;
                chat_state::set256(g_st.update_status_msg, if uresp.err.len > 0 { uresp.err[..] } else { message::tr(g_st.zh, "Update download failed", "更新下载或校验失败") });
                chat_state::notify_toast(g_st, g_st.update_status_msg[..]);
            }
        }
    }

    // Online translation & link previews work in both Logged-In and Android Offline Preview modes
    if g_st.pending_tr_idx >= 0 {
        let tidx = g_st.pending_tr_idx; g_st.pending_tr_idx = -1;
        if tidx < g_st.messages.len {
            let tm = g_st.messages[tidx];
            let tmk = chat_state::msg_translate_key(tm);
            let tlang = translator::detect_target_lang(tm.text[..], g_st.zh, g_st.lang);
            let _ = async_net::request_translate(g_net, tmk, tm.text[..], tlang, g_st.zhipu_api_key[..]);
        }
    }
    let _ = chat_state::tick_draft_translation(g_st, g_ui.now_ms);
    if g_st.draft_tr_pending && g_st.draft_tr_seq != g_ui.translation_seq && g_st.draft_tr_source.len > 0 {
        var dkey: u8[>..] = [];
        translator::format_draft_key(g_st.draft_tr_seq,dkey);
        g_ui.translation_seq = g_st.draft_tr_seq;
        if !async_net::request_translate(g_net,dkey[..],g_st.draft_tr_source[..],g_st.draft_tr_target,g_st.zhipu_api_key[..]) {
            let _ = chat_state::apply_draft_translation_result(g_st,g_st.draft_tr_seq,false,"","Translation unavailable");
        }
    }
    var tr_resp = async_net::TranslateResp { .. };
    while async_net::poll_translate(g_net, tr_resp) {
        if !mobile_session::current_reply(g_st.session.active,g_net.auth_seq,tr_resp.auth_seq) { continue; }
        let mk = tr_resp.translation.msg_key[..];
        let dseq = translator::parse_draft_seq(mk);
        if dseq >= 0 {
            let ok = tr_resp.translation.status == translator::STATUS_READY;
            let _ = chat_state::apply_draft_translation_result(g_st, dseq, ok, tr_resp.translation.translated[..], tr_resp.translation.err[..]);
        } else {
            chat_state::upsert_translation(g_st, tr_resp.translation);
        }
    }
    var lp_resp = async_net::LinkResp { .. };
    while async_net::poll_link_preview(g_net, lp_resp) {
        if !mobile_session::current_reply(g_st.session.active,g_net.auth_seq,lp_resp.auth_seq) { continue; }
        chat_state::upsert_link_preview(g_st, lp_resp.preview);
    }

    if g_st.demo { return; }

    // 1. Dispatch pending async_net requests
    if g_st.health_check_pending {
        g_st.health_check_pending = false;
        let _ = async_net::request_health(g_net, chat_state::gateway_health_url(g_st));
    }
    if g_st.auth_start_pending {
        g_st.auth_start_pending = false;
        let wallet_dir = preferences::directory();
        let sent = async_net::request_auth_start(g_net, trim(g_st.in_server[..]), chat_state::login_route(g_st),
            if g_st.device_form { mobile_host::wallet_platform() } else { "" }, g_st.in_password[..], g_st.device_setup, wallet_dir[..]);
        chat_state::clear_wallet_input(g_st);
        if !sent { g_st.wallet_pending = false; chat_state::set256(g_st.auth_error, message::tr(g_st.zh,"Please retry.","请稍后重试。")); }
    }
    if !g_st.session.active && g_st.wallet_pending && g_st.wallet_challenge_id.len > 0 {
        let now_mono = ws_client::mono_ms();
        if now_mono >= g_st.wallet_next_poll {
            g_st.wallet_next_poll = now_mono + 900;
            let _ = async_net::request_wallet_poll(
                g_net, trim(g_st.in_server[..]), g_st.wallet_app_key[..],
                g_st.wallet_challenge_id[..], g_st.wallet_poll_secret[..], g_st.device_id[..], mobile_host::wallet_platform()
            );
        }
    }
    if g_st.session.active {
        if g_st.async_blocked_pending {
            g_st.async_blocked_pending = false;
            g_ui.blocked_loading = !g_st.demo && async_net::request_blocked(g_net,g_st.session.server_url[..],g_st.session.app_key[..],g_st.session.authorization[..]);
            g_ui.blocked_failed = !g_st.demo && !g_ui.blocked_loading;
        }
        if g_st.async_contacts_pending {
            g_st.async_contacts_pending = false;
            if async_net::request_contacts(g_net, g_st.session.server_url[..], g_st.session.app_key[..], g_st.session.authorization[..]) {
                g_contacts_inflight = true;
            }
        }
        if g_st.async_groups_pending {
            if async_net::request_groups(g_net, g_st.session.server_url[..], g_st.session.app_key[..], g_st.session.authorization[..]) { g_st.async_groups_pending = false; }
        }
        settings_delivery::pump(g_st,g_net,ws_client::mono_ms());
        if mobile_host::is_android_host() {
            mobile_push::pump(g_ui.push, g_ui.sandbox_dir[..], g_st, g_net, ws_client::mono_ms());
        }
        if g_st.async_group_sync_target.len > 0 {
            let gid = g_st.async_group_sync_target;
            if async_net::request_group_sync(g_net, g_st.session.server_url[..], g_st.session.app_key[..], g_st.session.authorization[..], gid[..]) { g_st.async_group_sync_target.clear(); }
        }
        if g_st.pay_wallet_dirty {
            if async_net::request_pay_wallet(g_net, g_st.session.server_url[..], g_st.session.app_key[..], g_st.session.authorization[..], g_st.pay_wallet_etag[..]) {
                g_st.pay_wallet_dirty = false;
                g_st.pay_wallet_fetched_ms = ws_client::mono_ms();
            }
        }
    }
    let mob_wal_now = ws_client::mono_ms();
    let mob_wal_busy = g_st.pay_wallet_dirty || g_st.pay_wallet_loading || (g_st.pay_wallet_spin_until_ms > 0 && mob_wal_now < g_st.pay_wallet_spin_until_ms);
    if mob_wal_busy != g_st.pay_wallet_spinning {
        g_st.pay_wallet_spinning = mob_wal_busy;
        if !mob_wal_busy { g_st.pay_wallet_spin_until_ms = 0; }
    }

    // 2. Drain general async_net responses
    var nresp = async_net::NetResp { .. };
    var n_done: i32 = 0;
    while n_done < 96 && async_net::poll(g_net, nresp) {
        n_done += 1;
        if nresp.kind == async_net::RESP_RESTORE_SESSION {
            let outcome = mobile_recovery::receive(g_recovery, g_session_store, g_st, g_wsc, g_net.auth_seq, nresp, ws_client::mono_ms());
            if outcome == mobile_recovery::WAITING {
                g_ui.recovery_error.clear();
                g_ui.recovery_error.append(nresp.err[..]);
            }
            show_recovery();
            if outcome == mobile_recovery::RESTORED {
                start_mobile_store();
                g_st.health_check_pending = false;
                g_st.gateway_online = 1;
                pay_controller::request_wallet_refresh(g_st, false);
                mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
                g_ui.tab = mobile_nav::TAB_CHATS;
                if g_ui.deep_link.len > 0 { apply_mobile_link(); }
            } else if outcome == mobile_recovery::REJECTED {
                g_ui.deep_link.clear();
                chat_state::set256(g_st.auth_error, message::tr(g_st.zh, "Session expired. Please sign in again.", "登录已失效，请重新登录。"));
            }
        } else if nresp.kind == async_net::RESP_LOGOUT {
            if !nresp.ok && !g_st.session.active && nresp.seq == g_net.auth_seq {
                chat_state::notify_toast(g_st,message::tr(g_st.zh,"Signed out locally only","仅已退出本机，服务端未确认"));
            }
        } else if nresp.kind == async_net::RESP_CONTACT_CHANGE {
            if mobile_contacts::receive(g_ui.contact_change,g_st,nresp) && nresp.ok && nresp.int_a == async_net::REQ_FRIEND_REMOVE &&
               mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_PROFILE_CARD && g_ui.profile_uid[..] == nresp.arg1[..] {
                let _ = mobile_nav::nav_pop(g_ui.nav);
            }
        } else if nresp.kind == async_net::RESP_MEMBER_CHANGE {
            let _ = mobile_members::receive(g_ui.member_change,g_st,g_net.auth_seq,nresp,g_ui.now_ms);
        } else if nresp.kind == async_net::RESP_GROUP_EDIT {
            let open = mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_GROUP_EDIT;
            let pending = g_ui.group_edit.seq > 0;
            let ok = mobile_group_edit::receive(g_ui.group_edit,g_st,g_net.auth_seq,nresp);
            if ok && open { finish_group_edit(); }
            if !open && pending && g_ui.group_edit.seq == 0 {
                if !ok { chat_state::notify_toast(g_st,message::tr(g_st.zh,"Could not update group","群设置更新失败，请重试")); }
                g_ui.group_edit = mobile_group_edit::Editor { .. };
            }
        } else if nresp.kind == async_net::RESP_FEEDBACK {
            mobile_feedback::receive(g_ui.feedback,g_st,nresp);
        } else if nresp.kind == async_net::RESP_WALLET_IMPORT && g_ui.wallet_import_seq > 0 && nresp.seq == g_ui.wallet_import_seq {
            g_ui.wallet_import_seq = 0;
            if nresp.auth_seq != g_net.auth_seq || g_st.session.active || !g_st.device_form {
                g_ui.wallet_backup.clear();
                continue;
            }
            if nresp.ok {
                g_ui.wallet_backup.clear();
                g_st.auth_error.clear();
                chat_state::notify_toast(g_st,message::tr(g_st.zh,"Backup restored. Unlock to sign in.","备份已恢复，请解锁登录。"));
            } else {
                chat_state::set256(g_st.auth_error,message::tr(g_st.zh,"Check the password, backup and server.","导入失败，请核对密码、备份及服务器。"));
            }
        } else if nresp.kind == async_net::RESP_PUSH_TOKEN {
            mobile_push::receive(g_ui.push, g_ui.sandbox_dir[..], g_st, g_net.auth_seq, nresp, ws_client::mono_ms());
        } else if nresp.kind == async_net::RESP_NICKNAME {
            if mobile_profile::receive(g_ui.nickname_change,g_st,g_net.auth_seq,nresp) {
                save_mobile_session_if_changed();
            }
        } else if nresp.kind == async_net::RESP_SETTINGS_PULL || nresp.kind == async_net::RESP_SYNC_SETTINGS {
            if settings_delivery::receive(g_st,g_net,nresp,ws_client::mono_ms()) { save_mobile_prefs(); }
        } else if nresp.kind == async_net::RESP_HEALTH && nresp.seq == g_net.health_seq {
            chat_state::apply_health_result(g_st, nresp.ok);
        } else if nresp.kind == async_net::RESP_AUTH_START && nresp.seq == g_net.auth_seq {
            chat_state::apply_device_result(g_st, nresp.ok, nresp.arg1[..], nresp.arg2[..], nresp.status[..], nresp.text[..], nresp.err[..], nresp.auth.address[..], nresp.flag_a, mobile_host::wallet_platform());

        } else if nresp.kind == async_net::RESP_QR_ALBUM_DECODE && nresp.seq == g_ui.qr_login.decode_seq {
            handle_qr_album_text(nresp.ok, nresp.text[..]);
        } else if nresp.kind == async_net::RESP_QR_SCAN && nresp.seq == g_ui.qr_login.scan_seq {
            handle_qr_scan_result(nresp);
        } else if nresp.kind == async_net::RESP_QR_AUTHORIZE && nresp.seq == g_ui.qr_login.scan_seq {
            g_ui.qr_login.authorizing = false;
            if nresp.ok {
                leave_qr_login(false);
                chat_state::notify_toast(g_st, message::tr(g_st.zh, "Desktop signed in", "已登录桌面版"));
            } else {
                chat_state::notify_toast(g_st, mobile_qr_login::error_text(g_st.zh, nresp.err[..]));
            }
        } else if nresp.kind == async_net::RESP_WALLET_POLL && nresp.seq == g_net.auth_seq {
            if chat_state::apply_wallet_poll_result(g_st, g_wsc, nresp.ok, nresp.status[..], nresp.auth, nresp.arg2[..]) {
                if g_st.session.active {
                    start_mobile_store();
                    mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
                    g_ui.tab = mobile_nav::TAB_CHATS;
                    g_st.async_contacts_pending = true;
                    g_st.async_groups_pending = true;
                    g_st.async_settings_pull_pending = true;
                    save_mobile_session_if_changed();
                }
            }
        } else if (nresp.kind == async_net::RESP_FRIEND_ITEM || nresp.kind == async_net::RESP_REQUEST_ITEM ||
                   nresp.kind == async_net::RESP_ONLINE_ITEM || nresp.kind == async_net::RESP_CONTACTS_DONE) &&
                  nresp.seq == g_net.contacts_seq {
            if nresp.seq != g_staged_contacts_seq { g_staged_friends.clear(); g_staged_requests.clear(); g_staged_contacts_seq = nresp.seq; }
            if nresp.kind == async_net::RESP_FRIEND_ITEM { g_staged_friends.push(nresp.user); }
            else if nresp.kind == async_net::RESP_REQUEST_ITEM { g_staged_requests.push(nresp.user); }
            else if nresp.kind == async_net::RESP_ONLINE_ITEM { chat_state::set_user_online(g_st, nresp.arg1[..], nresp.flag_a); }
            else if nresp.kind == async_net::RESP_CONTACTS_DONE {
                g_contacts_inflight = false;
                if g_st.session.active && nresp.ok {
                    chat_state::apply_contacts_lists(g_st, g_staged_friends[..], g_staged_requests[..]);
                    if g_ui.profile_uid.len > 0 && g_ui.focused_field != mobile_theme::MFLD_CONTACT_REMARK {
                        chat_state::set128(g_st.contact_note, chat_state::friend_remark(g_st, g_ui.profile_uid[..]));
                    }
                }
            }
        } else if nresp.kind == async_net::RESP_GROUP_NOTICE && nresp.seq == g_net.group_seq {
            if g_st.session.active && g_st.active_ch_type == 2 && g_st.active_target[..] == nresp.arg1[..] && nresp.ok {
                g_st.group_role = nresp.int_a;
                g_st.group_silent = nresp.flag_a;
                let was_unedited = g_st.in_announcement[..] == g_st.group_announce[..];
                chat_state::set512(g_st.group_announce, nresp.text[..]);
                if was_unedited { chat_state::set512(g_st.in_announcement, nresp.text[..]); }
            }
        } else if nresp.kind == async_net::RESP_GROUP_MEMBER && nresp.seq == g_net.group_seq {
            if nresp.seq != g_staged_members_seq { g_staged_members.clear(); g_staged_members_seq = nresp.seq; }
            if !nresp.done { g_staged_members.push(nresp.user); }
            else if nresp.ok && g_st.session.active && g_st.active_ch_type == 2 && g_st.active_target[..] == nresp.arg1[..] {
                g_st.group_members.clear();
                g_st.group_members.append(g_staged_members[..]);
                if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_MENTIONS && g_ui.picker.rows.len == 0 {
                    let query = g_ui.picker.query;
                    let _ = mobile_mentions::begin(g_ui.picker,g_st,g_net.auth_seq);
                    g_ui.picker.query = query;
                }
                chat_state::apply_friend_remarks_to_group(g_st);
                chat_state::sync_group_faces(g_st);
            }
        } else if (nresp.kind == async_net::RESP_GROUP_ITEM || nresp.kind == async_net::RESP_GROUPS_DONE) &&
                  nresp.seq == g_net.groups_seq {
            if nresp.seq != g_staged_groups_seq { g_staged_groups.clear(); g_staged_groups_seq = nresp.seq; }
            if nresp.kind == async_net::RESP_GROUP_ITEM { g_staged_groups.push(nresp.group); }
            else if nresp.ok && g_st.session.active { chat_state::apply_group_directory(g_st,g_staged_groups[..]); }
        } else if (nresp.kind == async_net::RESP_SEARCH_ITEM || nresp.kind == async_net::RESP_SEARCH_DONE) &&
                  nresp.seq == g_net.search_seq {
            if nresp.seq != g_staged_search_seq { g_staged_search.clear(); g_staged_search_seq = nresp.seq; }
            if nresp.kind == async_net::RESP_SEARCH_ITEM { g_staged_search.push(nresp.user); }
            else if nresp.ok { g_st.search_results.clear(); g_st.search_results.append(g_staged_search[..]); }
        } else if nresp.kind == async_net::RESP_BLOCKED_ITEM &&
                  nresp.seq == g_net.blocked_seq {
            if nresp.seq != g_staged_blocked_seq { g_staged_blocked.clear(); g_staged_blocked_seq = nresp.seq; }
            if !nresp.done { g_staged_blocked.push(nresp.user); }
            else {
                g_ui.blocked_loading = false;
                g_ui.blocked_failed = !nresp.ok;
                if nresp.ok && g_st.session.active { g_st.blocked_users.clear(); g_st.blocked_users.append(g_staged_blocked[..]); }
            }
        } else if (nresp.kind == async_net::RESP_PAY_BALANCE || nresp.kind == async_net::RESP_PAY_LEDGER) &&
                  nresp.seq == g_net.pay_wallet_seq {
            if nresp.seq != g_staged_pay_seq {
                g_staged_pay_ledger.clear();
                g_staged_pay_seq = nresp.seq;
            }
            if nresp.kind == async_net::RESP_PAY_BALANCE && !nresp.done && g_st.session.active {
                if nresp.int_a >= 0 && nresp.int_a < crypto_pay::ASSET_COUNT {
                    g_st.pay_avail[nresp.int_a] = nresp.num_a;
                    let lk_v, lk_ok = parse_int(nresp.status[..]);
                    g_st.pay_locked[nresp.int_a] = if lk_ok { lk_v } else { 0 };
                    let pm_v, pm_ok = parse_int(nresp.arg1[..]);
                    if pm_ok && pm_v >= 0 { g_st.pay_usd_price_micro[nresp.int_a] = pm_v; }
                    let uc_v, uc_ok = parse_int(nresp.arg2[..]);
                    if uc_ok && uc_v >= 0 {
                        g_st.pay_usd_cents[nresp.int_a] = uc_v;
                    } else {
                        let av = if g_st.pay_avail[nresp.int_a] > 0 { g_st.pay_avail[nresp.int_a] } else { 0 };
                        g_st.pay_usd_cents[nresp.int_a] = crypto_pay::usd_cents_for_minor(av, nresp.int_a, g_st.pay_usd_price_micro[nresp.int_a]);
                    }
                }
            } else if nresp.kind == async_net::RESP_PAY_LEDGER && !nresp.done && g_st.session.active {
                var item = chat_state::PayLedgerItem { asset: nresp.int_a, delta_minor: nresp.num_a, .. };
                chat_state::set64(item.entry_id, nresp.arg1[..]);
                chat_state::set64(item.kind, nresp.status[..]);
                chat_state::set64(item.ref_id, nresp.arg2[..]);
                g_staged_pay_ledger.push(item);
            } else if nresp.done {
                g_st.pay_wallet_loading = false;
                if nresp.ok && g_st.session.active {
                    if nresp.status.len > 0 { chat_state::set64(g_st.pay_wallet_etag, nresp.status[..]); }
                    if !nresp.flag_a {
                        g_st.pay_ledger.clear();
                        g_st.pay_ledger.append(g_staged_pay_ledger[..]);
                        if nresp.num_a >= 0 {
                            g_st.pay_total_usd_cents = nresp.num_a;
                        } else {
                            var tot: i64 = 0;
                            for a in crypto_pay::ASSET_COUNT {
                                let lk = if g_st.pay_locked[a] > 0 { g_st.pay_locked[a] } else { 0 };
                                tot += g_st.pay_usd_cents[a] + crypto_pay::usd_cents_for_minor(lk, a, g_st.pay_usd_price_micro[a]);
                            }
                            g_st.pay_total_usd_cents = tot;
                        }
                    }
                    g_st.pay_wallet_fetched_ms = ws_client::mono_ms();
                }
            }
        } else if nresp.kind == async_net::RESP_SESSION_ITEM &&
                  nresp.seq == g_ui.devices.seq {
            if nresp.seq != g_staged_sessions_seq { g_staged_sessions.clear(); g_staged_sessions_seq = nresp.seq; }
            mobile_devices::receive(g_ui.devices,g_st,g_staged_sessions,nresp);

        }
    }

    // On resume, drain queued restore replies before expiring a request that
    // finished while the frame loop was suspended.
    if g_recovery.active && !g_in_bg && n_done < 96 {
        mobile_recovery::pump(g_recovery, g_st, g_net, ws_client::mono_ms());
        show_recovery();
    }
    if g_ui.document.mid.len > 0 && (mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_DOCUMENT ||
        !mobile_document::current(g_ui.document,g_st)) {
        mobile_document::close(g_ui.document);
    }
    // 3. Drain attachments & portraits
    var aresp = async_net::AttResp { .. };
    while async_net::poll_att(g_net, aresp) {
        if draft_transfer::receive(g_st,g_wsc,aresp) { continue; }
        if aresp.kind == async_net::RESP_ATT_DOWNLOAD {
            if mobile_document::receive(g_ui.document,g_st,aresp) { continue; }
            if !aresp.image {
                if mobile_document::receive(g_ui.voice_playback,g_st,aresp) {
                    if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_CHAT || g_ui.voice_playback.path.len == 0 ||
                       !mobile_host::audio_play(g_ui.voice_playback.path[..]) {
                        stop_voice_playback();
                        chat_state::notify_toast(g_st,message::tr(g_st.zh,"Playback failed","语音播放失败"));
                    }
                } else if aresp.out_path.len > 0 { let _ = os::delete_file(aresp.out_path[..]); }
                continue;
            }
            var dl_bytes: u8[>..] = [];
            let got = aresp.ok && aresp.out_path.len > 0 && read_file(aresp.out_path[..], dl_bytes) && dl_bytes.len > 0;
            if aresp.out_path.len > 0 { let _ = os::delete_file(aresp.out_path[..]); }
            if g_img_dl_active && aresp.seq == g_ui.photo_seq && aresp.mid[..] == g_img_dl_mid[..] {
                g_img_dl_active = false;
                if !g_st.session.active { continue; }
                var evicted_id: i32 = 0;
                let slot = mobile_nav::lru_touch_or_alloc(g_ui.img_lru,aresp.mid[..],evicted_id);
                if evicted_id > 0 { mobile_host::evict_image(evicted_id); }
                if slot < 0 { continue; }
                let id = g_ui.img_lru.slots[slot].image_id;
                if got && mobile_host::upload_image_encoded(id,dl_bytes[..],1024) {
                    g_ui.img_lru.slots[slot].ready = true;
                    g_ui.img_lru.slots[slot].retry_ms = 0;
                    g_ui.cached_photo = aresp.mid;
                    g_last_img_bytes.clear();
                    g_last_img_bytes.append(dl_bytes[..]);
                } else {
                    g_ui.img_lru.slots[slot].retry_ms = ws_client::mono_ms()+30000;
                }
            }
        } else if aresp.kind == async_net::RESP_ATT_UPLOAD && aresp.mid.len > 0 {
            ordered_forward::upload_result(g_ui.forward_batch,g_st,g_wsc,aresp);
        } else if aresp.kind == async_net::RESP_ATT_PORTRAIT {
            let pending = g_ui.portrait;
            if mobile_media::portrait_reply(pending.seq,aresp.seq,g_st.session.active && pending.owner[..] == g_st.session.user_id[..],
                pending.target[..] == aresp.target[..],pending.group == aresp.group_avatar) {
                g_ui.portrait = mobile_media::Selection { .. };
                if aresp.ok && starts_with(aresp.file_ref[..],"portrait:") && aresp.file_ref.len == 41 {
                    if pending.group {
                        let gi = chat_state::group_index(g_st,pending.target[..]);
                        if gi >= 0 { chat_state::set512(g_st.groups[gi].group_portrait,aresp.file_ref[..]); }
                        else { g_st.async_groups_pending = true; }
                    } else {
                        chat_state::set512(g_st.session.avatar,aresp.file_ref[..]);
                        chat_state::set512(g_st.in_avatar,aresp.file_ref[..]);
                        save_mobile_session_if_changed();
                    }
                    chat_state::notify_toast(g_st,message::tr(g_st.zh,"Avatar updated","头像已更新"));
                } else { chat_state::notify_toast(g_st,message::tr(g_st.zh,"Avatar upload failed","头像上传失败")); }
            }
        }
    }

    let _ = draft_transfer::pump(g_st,g_wsc,g_net);

    // 4. Drain voice ASR transcripts
    var vr_resp = async_net::VoiceResp { .. };
    while async_net::poll_voice(g_net, vr_resp) {
        if vr_resp.kind != async_net::RESP_VOICE_ASR || vr_resp.auth_seq != g_net.auth_seq ||
           !voice::pending_transcript(vr_resp.serial,g_st.voice_serial,g_st.voice_phase) { continue; }
        let visible = !g_in_bg && mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT && !g_ui.multi_select_mode;
        if !vr_resp.ok {
            mobile_dictation::cancel(g_dictation,g_st);
            if visible { chat_state::notify_toast(g_st,message::tr(g_st.zh,"Transcription failed","语音转文字失败")); }
        } else if mobile_dictation::finish(g_dictation,g_st,g_net.auth_seq,vr_resp.serial,vr_resp.text[..],
                   visible,g_ui.ime_composing.len > 0 || g_editor.active,ws_client::mono_ms()) {
            g_ui.mention_bar_open = false;
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Voice transcribed","语音已转文字"));
        }
    }
    if g_st.voice_phase == voice::PHASE_FINALIZING && voice::recognition_expired(g_st.voice_finalizing_ms,ws_client::mono_ms()) {
        mobile_dictation::cancel(g_dictation,g_st);
        chat_state::notify_toast(g_st,message::tr(g_st.zh,"Transcription timed out","语音转文字超时"));
    }

    // 6. WebSocket pump, reconnect & OS notifications
    if g_st.session.active {
        update_mobile_visibility();
        if chat_state::pump_ws(g_st, g_wsc, 0) && mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_SEARCH {
            g_ui.searched_count = -1;
        }
        tick_mobile_search();
        if !g_in_bg && mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT {
            mobile_unread::tick(g_ui.unread,g_st,g_wsc,g_ui.jump_id);
        }
        let _ = chat_state::tick_reconnect(g_st, g_wsc);
        g_ui.redial_busy = g_wsc.dial_thread >= 0 || g_wsc.handshaken;
        let _ = chat_state::tick_typing(g_st);
        let _ = chat_state::resume_reads(g_st,g_wsc);
        // History pagination and reconnect snapshots also grow messages.
        // Only live events queued by the shared notification policy may alert.
        if g_st.notify_event_pending {
            let current = g_st.has_active_conv && g_st.active_ch_type == g_st.notify_channel &&
                g_st.active_target[..] == g_st.notify_target[..];
            if mobile_session::notify_outside_chat(g_st.window_focused,current,g_st.notify_dnd,g_st.notify_event_pending) {
                var title: u8[>..] = [];
                title.append(g_st.notify_title[..]);
                if g_st.notify_subtitle.len > 0 { title.append(" · "); title.append(g_st.notify_subtitle[..]); }
                mobile_host::notify(g_notify_seq,title[..],g_st.notify_body[..]);
                g_notify_seq = if g_notify_seq >= 2147483647 { 1 } else { g_notify_seq + 1 };
            }
            g_st.notify_event_pending = false;
        }
        if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT && g_wsc.connected &&
           g_st.located.len == 0 && g_st.mention_seek.kind == 0 && !g_ui.unread.seeking && !g_st.history_busy && g_st.history_before > 0 && g_ui.chat_scroll_max > 0 &&
           g_ui.chat_scroll_y >= g_ui.chat_scroll_max - 16 {
            let _ = chat_state::request_history(g_st, g_wsc, true);
        }
        pump_mobile_portraits();
        pump_mobile_images();
    } else if g_wsc.dial_thread >= 0 {
        // Logout invalidates an in-flight upgrade. Drain it without
        // adopting the socket or waiting for the next sign-in.
        let _ = ws_client::poll_reconnect(g_wsc, false);
    }

    if !mobile_drafts::pump(g_store, g_writer, g_st, ws_client::mono_ms()) {
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Save failed, retrying", "保存失败，正在重试"));
    }
    save_mobile_session_if_changed();
}

// --- Unified Pure-K Mobile C-ABI (Android JNI + iOS Obj-C + KMobile Studio) ---

export fn kact_mobile_init(w: i32, h: i32, scale: i32) -> i32 {
    if w >= 160 { g_ui.w = w; }
    if h >= 160 { g_ui.h = h; }
    if scale >= 1 { g_ui.scale = scale; }
    boot_mobile(false);
    return 1;
}

export fn kact_mobile_set_viewport(w: i32, h: i32, scale: i32, safe_t: i32, safe_b: i32, dark: i32) -> i32 {
    if w >= 160 { g_ui.w = w; }
    if h >= 160 { g_ui.h = h; }
    if scale >= 1 { g_ui.scale = scale; }
    g_ui.safe_top = if safe_t < 0 { 0 } else if safe_t > 120 { 120 } else { safe_t };
    g_ui.safe_bottom = if safe_b < 0 { 0 } else if safe_b > 120 { 120 } else { safe_b };
    g_ui.sys_dark = dark != 0;
    if g_st.theme_mode == 0 { g_st.dark = g_ui.sys_dark; }
    return 1;
}

export fn kact_mobile_tick(frame_no: i32, ts_ms: i32) -> i32 {
    if frame_no >= 0 { g_ui.frame_no = frame_no; }
    if ts_ms >= 0 { g_ui.now_ms = ts_ms; }
    pump_runtime();
    return g_ui.frame_no;
}

fn resolve_chat_link(hz: const mobile_kmob::HitZone&, out: u8[>..]&) -> bool {
    out.clear();
    if hz.action != mobile_theme::ACT_OPEN_LINK || g_ui.multi_select_mode ||
       hz.arg_i < 0 || hz.arg_i >= g_st.messages.len { return false; }
    let m = g_st.messages[hz.arg_i];
    if m.is_recalled || m.msg_type[..] != message::MSG_TEXT || !chat_state::in_current_chat(g_st,m) { return false; }
    return chat_links::at_offset(m.text[..],hz.link_start,out);
}

export fn kact_mobile_touch(phase: i32, x: i32, y: i32, pid: i32) -> i32 {
    let _ = pid;
    let now = ws_client::mono_ms();
    if phase == 0 {
        g_ui.touch_active = true;
        g_ui.touch_down_x = x; g_ui.touch_down_y = y;
        g_ui.touch_last_x = x; g_ui.touch_last_y = y;
        g_ui.touch_moved_far = false;
        g_ui.touch_down_ms = now;
        g_ui.scroll_vel = 0;
        g_pressed_link.clear();
        g_pressed_member = mobile_members::Selection { .. };
        g_pressed_delivery = mobile_delivery::Selection { .. };
        var hz0 = mobile_kmob::HitZone { .. };
        if mobile_kmob::hit_test(g_fb, x, y, hz0) {
            if (hz0.action == mobile_theme::ACT_MEMBER_MENU || hz0.action == mobile_theme::ACT_OPEN_MEMBER_PROFILE) &&
               hz0.arg_i >= 0 && hz0.arg_i < g_ui.member_rows.len { g_pressed_member = g_ui.member_rows[hz0.arg_i]; }
            if hz0.action == mobile_theme::ACT_RETRY_MSG { g_pressed_delivery = mobile_delivery::select(g_st,hz0.arg_i,g_net.auth_seq); }
            if hz0.action == mobile_theme::ACT_OPEN_LINK { let _ = resolve_chat_link(hz0,g_pressed_link); }
            if hz0.action == mobile_theme::ACT_OPEN_CONV {
                g_ui.swipe_row = chat_state::removal_snapshot(g_st,hz0.arg_i);
            }
            g_ui.pressed_action = hz0.action;
            g_ui.pressed_arg = hz0.arg_i;
            if (hz0.action == mobile_theme::ACT_LOGIN_WALLET || hz0.action == mobile_theme::ACT_INTRO_ENTER) && hz0.w > 0 && hz0.h > 0 {
                g_ui.heat_px = mobile_aurora::hf_clamp(((x - hz0.x) as f32) / hz0.w, 0.0, 1.0);
                g_ui.heat_py = mobile_aurora::hf_clamp(1.0 - ((y - hz0.y) as f32) / hz0.h, 0.0, 1.0);
                g_ui.heat_hov = 0.65;
                mobile_host::haptic(1);
            }
            // Physical Hold-to-Talk engagement on "按住 说话" bar
            if hz0.action == mobile_theme::ACT_VOICE_REC_TOGGLE && g_ui.voice_mode {
                g_voice_press_pending = true;
                start_mobile_recording();
            }
        } else {
            g_ui.pressed_action = mobile_theme::ACT_NONE;
            g_ui.pressed_arg = -1;
        }
        return g_ui.tap_counter;
    }
    if phase == 1 && g_ui.touch_active {
        let dx = x - g_ui.touch_last_x;
        let dy = y - g_ui.touch_last_y;
        g_ui.touch_last_x = x; g_ui.touch_last_y = y;
        if !g_st.session.active && g_ui.w > 0 && g_ui.h > 0 {
            g_ui.ptr_nx = mobile_aurora::hf_clamp((x as f32) / g_ui.w, 0.0, 1.0);
            g_ui.ptr_ny = mobile_aurora::hf_clamp((y as f32) / g_ui.h, 0.0, 1.0);
            if g_ui.pressed_action == mobile_theme::ACT_LOGIN_WALLET || g_ui.pressed_action == mobile_theme::ACT_INTRO_ENTER {
                g_ui.heat_px += (g_ui.ptr_nx - g_ui.heat_px) * 0.25;
                g_ui.heat_py += ((1.0 - g_ui.ptr_ny) - g_ui.heat_py) * 0.25;
            }
        }
        // Live Hold-to-Talk 3-zone drag feedback
        if g_ui.voice_recording {
            g_ui.voice_hold_zone = recording_zone(x,y);
            return g_ui.tap_counter;
        }
        let dx_tot = if x >= g_ui.touch_down_x { x - g_ui.touch_down_x } else { g_ui.touch_down_x - x };
        let dy_tot = if y >= g_ui.touch_down_y { y - g_ui.touch_down_y } else { g_ui.touch_down_y - y };

        if g_ui.emoji_sheet_open && g_ui.touch_down_y >= g_ui.emoji_grid_top {
            if dy_tot > 6 || dx_tot > 6 { g_ui.touch_moved_far = true; }
            g_ui.emoji_page_scroll = emoji_catalog::clamp_scroll(g_ui.emoji_page_scroll - dy, g_ui.emoji_scroll_max);
            return g_ui.tap_counter;
        }
        if g_ui.confirm_action != 0 {
            if dy_tot > 8 || dx_tot > 8 { g_ui.touch_moved_far = true; }
            return g_ui.tap_counter;
        }
        // Interactive 1:1 Bottom Sheet Drag-Down-to-Dismiss (Update / Language / Message Action Menu)
        let any_sheet = g_ui.update_sheet_open || g_ui.lang_sheet_open || g_ui.msg_menu_idx >= 0;
        if any_sheet && (g_ui.motion.sheet_dragging || (y - g_ui.touch_down_y > 12 && dy_tot > dx_tot)) {
            g_ui.touch_moved_far = true;
            g_ui.motion.sheet_dragging = true;
            let raw_dy = y - g_ui.touch_down_y;
            g_ui.motion.sheet_drag_y = if raw_dy < 0 { 0 } else if raw_dy > 480 { 480 } else { raw_dy };
            g_ui.motion.sheet_drag_vel = dy * 60;
            g_ui.pressed_action = mobile_theme::ACT_NONE;
            return g_ui.tap_counter;
        }

        // Interactive 1:1 Image Viewer Drag-Down-to-Dismiss
        let cur_sc_drag = effective_mobile_screen();
        if cur_sc_drag == mobile_nav::SCREEN_IMAGE_VIEWER && g_ui.viewer_scale_m <= 1050 &&
           (g_ui.motion.viewer_dragging || (y - g_ui.touch_down_y > 10 && dy_tot > dx_tot)) {
            g_ui.touch_moved_far = true;
            g_ui.motion.viewer_dragging = true;
            let raw_vy = y - g_ui.touch_down_y;
            g_ui.motion.viewer_drag_y = if raw_vy < 0 { 0 } else if raw_vy > 480 { 480 } else { raw_vy };
            g_ui.motion.viewer_drag_vel = dy * 60;
            g_ui.pressed_action = mobile_theme::ACT_NONE;
            return g_ui.tap_counter;
        }

        // Interactive 1:1 Leading-Edge Swipe-Back (WeChat / iOS Parallax; RTL mirrored!)
        if !any_sheet && mobile_nav::nav_can_pop(g_ui.nav) && cur_sc_drag != mobile_nav::SCREEN_IMAGE_VIEWER &&
           (cur_sc_drag != mobile_nav::SCREEN_CHAT || can_leave_chat()) &&
           g_ui.swipe_conv_idx < 0 {
            let from_lead = if g_st.rtl {
                g_ui.touch_down_x >= g_ui.w - 56 && g_ui.touch_down_x - x > 10
            } else {
                g_ui.touch_down_x <= 56 && x - g_ui.touch_down_x > 10
            };
            if g_ui.motion.edge_drag_active || (from_lead && dx_tot > dy_tot * 2) {
                g_ui.touch_moved_far = true;
                g_ui.motion.edge_drag_active = true;
                g_ui.motion.edge_drag_settling = false;
                g_ui.motion.edge_drag_under = if g_ui.nav.depth >= 2 { g_ui.nav.items[g_ui.nav.depth - 2] } else { mobile_nav::SCREEN_TABS };
                let dist = if g_st.rtl { g_ui.touch_down_x - x } else { x - g_ui.touch_down_x };
                g_ui.motion.edge_drag_x = if dist < 0 { 0 } else if dist > g_ui.w { g_ui.w } else { dist };
                g_ui.motion.edge_drag_vel = (if g_st.rtl { -dx } else { dx }) * 60;
                g_ui.pressed_action = mobile_theme::ACT_NONE;
                g_ui.pressed_arg = -1;
                return g_ui.tap_counter;
            }
        }

        if dx_tot + dy_tot > 10 {
            g_ui.touch_moved_far = true;
            let screen = mobile_nav::nav_current(g_ui.nav);
            // Horizontal swipe-left reveal (and swipe-right close) on Chats conversation rows
            if screen == mobile_nav::SCREEN_TABS && g_ui.tab == mobile_nav::TAB_CHATS && dx_tot > dy_tot * 2 {
                if g_ui.pressed_action == mobile_theme::ACT_OPEN_CONV {
                    if chat_state::removal_index(g_st,g_ui.swipe_row) != g_ui.pressed_arg {
                        g_ui.swipe_conv_idx = -1;
                        g_ui.swipe_offset = 0;
                        return g_ui.tap_counter;
                    }
                    g_ui.swipe_conv_idx = g_ui.pressed_arg;
                    g_ui.swipe_offset = mobile_nav::clamp_swipe_reveal(g_ui.swipe_offset - dx, 240);
                    return g_ui.tap_counter;
                } else if g_ui.swipe_conv_idx >= 0 && dx > 0 {
                    g_ui.swipe_offset = mobile_nav::clamp_swipe_reveal(g_ui.swipe_offset - dx, 240);
                    if g_ui.swipe_offset == 0 { g_ui.swipe_conv_idx = -1; }
                    return g_ui.tap_counter;
                }
            }
            if g_ui.swipe_conv_idx >= 0 && dy_tot > dx_tot {
                g_ui.swipe_conv_idx = -1;
                g_ui.swipe_offset = 0;
            }
            g_ui.pressed_action = mobile_theme::ACT_NONE;
            g_ui.pressed_arg = -1;
            if screen == mobile_nav::SCREEN_CHAT {
                g_ui.unread.seeking = false;
                if g_st.mention_seek.kind > 0 { chat_state::stop_mention_seek(g_st,false); }
                g_ui.chat_scroll_y = mobile_nav::clamp_scroll(g_ui.chat_scroll_y + dy, g_ui.chat_scroll_max);
            } else if screen == mobile_nav::SCREEN_TABS && g_ui.tab == mobile_nav::TAB_CHATS {
                g_ui.conv_scroll_y = mobile_nav::clamp_scroll(g_ui.conv_scroll_y - dy, g_ui.conv_scroll_max);
            } else {
                g_ui.list_scroll_y = mobile_nav::clamp_scroll(g_ui.list_scroll_y - dy, g_ui.list_scroll_max);
            }
            g_ui.scroll_vel = dy;
        }
        return g_ui.tap_counter;
    }
    if phase == 2 && g_ui.touch_active {
        g_voice_press_pending = false;
        g_voice_resume_after_permission = false;
        g_voice_resume_attempt_ms = 0;
        g_ui.touch_active = false;
        if g_ui.motion.sheet_dragging {
            g_ui.motion.sheet_dragging = false;
            if g_ui.motion.sheet_drag_y >= 72 || g_ui.motion.sheet_drag_vel > 360 {
                // Convert current finger drag offset into matching exit progress for zero-jump glide-out
                let sh_ref: i32 = if g_ui.update_sheet_open { 344 + g_ui.safe_bottom }
                    else if g_ui.lang_sheet_open { 228 + g_ui.safe_bottom }
                    else { mobile_theme::MSG_SHEET_HEIGHT + g_ui.safe_bottom };
                let p_rem = 1000 - mobile_motion::clamp_milli((g_ui.motion.sheet_drag_y * 1000) / (if sh_ref > 0 { sh_ref } else { 260 }));
                if g_ui.update_sheet_open && p_rem < g_ui.motion.update_sheet_p { g_ui.motion.update_sheet_p = p_rem; }
                if g_ui.lang_sheet_open && p_rem < g_ui.motion.lang_sheet_p { g_ui.motion.lang_sheet_p = p_rem; }
                if g_ui.msg_menu_idx >= 0 && p_rem < g_ui.motion.msg_menu_p { g_ui.motion.msg_menu_p = p_rem; }
                g_ui.update_sheet_open = false;
                g_ui.lang_sheet_open = false;
                g_ui.msg_menu_idx = -1;
                g_ui.motion.sheet_drag_y = 0;
                g_ui.motion.sheet_drag_vel = 0;
            }
            g_ui.pressed_action = mobile_theme::ACT_NONE;
            g_ui.pressed_arg = -1;
            return g_ui.tap_counter;
        }
        if g_ui.motion.viewer_dragging {
            g_ui.motion.viewer_dragging = false;
            if g_ui.motion.viewer_drag_y >= 96 || g_ui.motion.viewer_drag_vel > 420 {
                g_ui.motion.viewer_drag_y = 0;
                g_ui.motion.viewer_drag_vel = 0;
                let _ = kmobile_back_pressed();
            }
            g_ui.pressed_action = mobile_theme::ACT_NONE;
            g_ui.pressed_arg = -1;
            return g_ui.tap_counter;
        }
        if g_ui.motion.edge_drag_active {
            g_ui.motion.edge_drag_active = false;
            g_ui.motion.edge_drag_settling = true;
            g_ui.motion.edge_drag_pop = (g_ui.motion.edge_drag_x >= g_ui.w / 3) || (g_ui.motion.edge_drag_vel > 360);
            g_ui.pressed_action = mobile_theme::ACT_NONE;
            g_ui.pressed_arg = -1;
            return g_ui.tap_counter;
        }
        if g_ui.voice_recording {
            let z = recording_zone(x,y);
            stop_voice_recording_and_finish(z);
            return g_ui.tap_counter;
        }
        if g_ui.swipe_conv_idx >= 0 && g_ui.touch_moved_far {
            g_ui.swipe_offset = mobile_nav::snap_swipe_reveal(g_ui.swipe_offset, 240);
            if g_ui.swipe_offset == 0 { g_ui.swipe_conv_idx = -1; }
            g_ui.pressed_action = mobile_theme::ACT_NONE;
            g_ui.pressed_arg = -1;
            return g_ui.tap_counter;
        }
        let down_action = g_ui.pressed_action;
        let down_index = g_ui.pressed_arg;
        g_ui.pressed_action = mobile_theme::ACT_NONE;
        g_ui.pressed_arg = -1;
        let elapsed = (now - g_ui.touch_down_ms) as! i32;
        let gest = mobile_nav::classify_touch_end(x - g_ui.touch_down_x, y - g_ui.touch_down_y, if elapsed < 0 { 0 } else { elapsed }, g_ui.touch_moved_far);
        if gest == mobile_nav::GESTURE_TAP || gest == mobile_nav::GESTURE_LONG_PRESS {
            g_ui.scroll_vel = 0;
            var hz = mobile_kmob::HitZone { .. };
            if mobile_kmob::hit_test(g_fb, x, y, hz) {
                if (hz.action == mobile_theme::ACT_CHAT_UP || down_action == mobile_theme::ACT_CHAT_UP) &&
                   hz.action != down_action { return g_ui.tap_counter; }
                if (member_action(hz.action) || member_action(down_action)) && hz.action != down_action { return g_ui.tap_counter; }
                if hz.action == mobile_theme::ACT_MEMBER_MENU || hz.action == mobile_theme::ACT_OPEN_MEMBER_PROFILE ||
                   down_action == mobile_theme::ACT_MEMBER_MENU || down_action == mobile_theme::ACT_OPEN_MEMBER_PROFILE {
                    let index = mobile_members::resolve(g_pressed_member,g_st,g_net.auth_seq,g_ui.now_ms);
                    if index >= 0 && hz.action == down_action && hz.arg_i >= 0 && hz.arg_i < g_ui.member_rows.len &&
                       g_ui.member_rows[hz.arg_i].uid[..] == g_pressed_member.uid[..] &&
                       g_ui.member_rows[hz.arg_i].group[..] == g_pressed_member.group[..] {
                        dispatch_action(hz.action,index as! i32);
                    }
                    return g_ui.tap_counter;
                }
                if hz.action == mobile_theme::ACT_RETRY_MSG || down_action == mobile_theme::ACT_RETRY_MSG {
                    if hz.action == down_action && hz.arg_i == down_index && mobile_delivery::resolve(g_st,g_pressed_delivery,g_net.auth_seq) == hz.arg_i {
                        open_delivery(hz.arg_i);
                    }
                    g_pressed_delivery = mobile_delivery::Selection { .. };
                    return g_ui.tap_counter;
                }
                if (down_action == mobile_theme::ACT_CONFIRM || down_action == mobile_theme::ACT_RESTORE_FAILED ||
                    hz.action == mobile_theme::ACT_CONFIRM || hz.action == mobile_theme::ACT_RESTORE_FAILED) &&
                    down_action != hz.action { return g_ui.tap_counter; }
                if (hz.action == mobile_theme::ACT_PICK_MENTION || down_action == mobile_theme::ACT_PICK_MENTION) &&
                    (hz.action != down_action || hz.arg_i != down_index) { return g_ui.tap_counter; }
                if hz.action == mobile_theme::ACT_CONV_FILTER || down_action == mobile_theme::ACT_CONV_FILTER ||
                    hz.action == mobile_theme::ACT_OPEN_CONV || down_action == mobile_theme::ACT_OPEN_CONV {
                    if hz.action != down_action || hz.arg_i != down_index { return g_ui.tap_counter; }
                    if hz.action == mobile_theme::ACT_OPEN_CONV &&
                       chat_state::removal_index(g_st,g_ui.swipe_row) != hz.arg_i { return g_ui.tap_counter; }
                }
                let row_button = hz.action == mobile_theme::ACT_CONV_DELETE || hz.action == mobile_theme::ACT_CONV_PIN ||
                    hz.action == mobile_theme::ACT_CONV_MUTE || hz.action == mobile_theme::ACT_CONV_UNREAD;
                if row_button && (hz.action != down_action || hz.arg_i != down_index || g_ui.swipe_conv_idx != hz.arg_i ||
                   chat_state::removal_index(g_st,g_ui.swipe_row) != hz.arg_i) {
                    g_ui.swipe_conv_idx = -1;
                    g_ui.swipe_offset = 0;
                    return g_ui.tap_counter;
                }
                if gest == mobile_nav::GESTURE_LONG_PRESS && hz.long_action != 0 {
                    dispatch_action(hz.long_action, hz.arg_i);
                } else if hz.action == mobile_theme::ACT_OPEN_LINK {
                    var url: u8[>..] = [];
                    if resolve_chat_link(hz,url) && url[..] == g_pressed_link[..] && !mobile_host::open_url(url[..]) {
                        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Cannot open link", "无法打开链接"));
                    }
                    g_pressed_link.clear();
                } else {
                    dispatch_action(hz.action, hz.arg_i);
                }
            }
        }
        return g_ui.tap_counter;
    }
    g_ui.touch_active = false;
    if g_ui.motion.edge_drag_active {
        g_ui.motion.edge_drag_active = false;
        g_ui.motion.edge_drag_settling = true;
        g_ui.motion.edge_drag_pop = false;
    }
    g_ui.motion.sheet_dragging = false;
    g_ui.motion.viewer_dragging = false;
    if g_ui.voice_recording { stop_voice_recording_and_finish(mobile_nav::VOICE_HOLD_CANCEL); }
    g_ui.pressed_action = mobile_theme::ACT_NONE;
    g_ui.pressed_arg = -1;
    g_ui.scroll_vel = 0;
    return g_ui.tap_counter;
}

export fn kact_mobile_pinch(cx: i32, cy: i32, scale_milli: i32) -> i32 {
    let _ = cx; let _ = cy;
    g_ui.viewer_scale_m = mobile_nav::clamp_pinch_scale(scale_milli);
    return g_ui.viewer_scale_m;
}

export fn kact_mobile_key(codepoint: i32, backspace: i32) -> i32 {
    if backspace != 0 { backspace_focused(); return 1; }
    if codepoint == 10 || codepoint == 13 {
        if g_ui.focused_field == mobile_theme::MFLD_FEEDBACK || g_ui.focused_field == mobile_theme::MFLD_GRP_ANNOUNCE { commit_text_to_focused("\n"); return 1; }
        if g_ui.focused_field == mobile_theme::MFLD_WALLET && g_st.device_setup { focus_field(mobile_theme::MFLD_CONFIRM); }
        else if g_ui.focused_field == mobile_theme::MFLD_WALLET || g_ui.focused_field == mobile_theme::MFLD_CONFIRM { dispatch_action(mobile_theme::ACT_LOGIN_WALLET,0); }
        else if g_ui.focused_field == mobile_theme::MFLD_COMPOSER { trigger_send_composer(); }
        else if g_ui.focused_field == mobile_theme::MFLD_USER_FIND { dispatch_action(mobile_theme::ACT_SEARCH_SUBMIT, 0); }
        else if g_ui.focused_field == mobile_theme::MFLD_CONTACT_REMARK { dispatch_action(mobile_theme::ACT_SAVE_CONTACT_REMARK, 0); }
        return 1;
    }
    if mobile_input::printable_scalar(codepoint) {
        var b: u8[>..] = [];
        link_preview::append_utf8_cp(b, codepoint);
        commit_text_to_focused(b[..]);
    }
    return codepoint;
}

export fn kact_mobile_push_url_byte(b: i32) -> i32 {
    if g_url_buf.len < 255 && b >= 32 && b <= 126 { g_url_buf.push(b as! u8); }
    return g_url_buf.len as! i32;
}

export fn kact_mobile_commit_url() -> i32 {
    if g_url_buf.len > 0 {
        chat_state::set256(g_ui.deep_link, g_url_buf[..]);
        g_url_buf.clear();
        if g_st.wallet_pending {
            g_st.wallet_next_poll = 0;
            pump_runtime();
        } else { apply_mobile_link(); }
    }
    return g_ui.deep_link.len as! i32;
}

fn apply_mobile_link() {
    if starts_with(g_ui.deep_link[..], mobile_qr::LINK_PREFIX) && g_st.session.active {
        let uid = g_ui.deep_link[mobile_qr::LINK_PREFIX.len..];
        if mobile_qr::valid_id(uid) {
            open_profile_card(uid, uid);
        }
    } else if g_ui.deep_link[..] == "kchat://chats" && (g_st.session.active || g_st.demo) {
        mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
        g_ui.tab = mobile_nav::TAB_CHATS;
        g_ui.list_scroll_y = 0;
    } else if g_ui.deep_link[..] == "kchat://contacts" && (g_st.session.active || g_st.demo) {
        mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
        g_ui.tab = mobile_nav::TAB_CONTACTS;
        g_ui.list_scroll_y = 0;
    } else if g_ui.deep_link[..] == "kchat://me" && (g_st.session.active || g_st.demo) {
        mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
        g_ui.tab = mobile_nav::TAB_ME;
        g_ui.list_scroll_y = 0;
    }
}

fn allow_ime_photo(chat: bool, focused: bool, active: bool, busy: bool, editing: bool, pending: i32, next: i32) -> bool
    ensures eligible: result == (chat && focused && active && !busy && !editing && pending == 0 && next > 0 && next < 2147483647)
{
    return chat && focused && active && !busy && !editing && pending == 0 && next > 0 && next < 2147483647;
}

export fn kmobile_ime_event(kind: i32, utf8_ptr: u64, len: i32) -> i32 {
    if kind == 16 {
        return if g_ui.focused_field == mobile_theme::MFLD_WALLET || g_ui.focused_field == mobile_theme::MFLD_CONFIRM { 1 } else { 0 };
    }
    if kind == 17 {
        var setting: u8[>..] = [];
        copy_c_utf8(utf8_ptr,len,setting);
        apply_system_motion_setting(setting.len > 0 && setting[0] == 49);
        return 1;
    }
    if kind >= 10 && kind <= 12 {
        if g_in_bg || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_CHAT || g_ui.focused_field != mobile_theme::MFLD_COMPOSER ||
           g_ui.multi_select_mode || g_ui.confirm_action != 0 || g_ui.msg_menu_idx >= 0 || len < 0 || len > 8192 { return 0; }
        var raw: u8[>..] = [];
        copy_c_utf8(utf8_ptr,len,raw);
        var data: u8[>..] = [];
        mobile_input::decode_ime(raw[..],data);
        if kind == 10 { return mobile_editor::begin(g_editor,g_st,g_net.auth_seq,g_ui.ime_composing,data[..]); }
        let old = g_st.in_composer.len;
        if !mobile_editor::apply(g_editor,g_st,g_net.auth_seq,data[..],kind == 12) { return 0; }
        if kind == 11 {
            g_ui.mention_bar_open = false;
            if g_st.in_composer.len == old+1 && mobile_mentions::marker(g_st) { open_mentions(); }
            if g_st.in_composer.len == 0 { chat_state::clear_draft_translation(g_st); }
            else if g_st.draft_tr_open { let _ = chat_state::schedule_draft_retranslate(g_st,g_ui.now_ms); }
            if !g_st.demo { chat_state::send_typing(g_st,g_wsc); }
        }
        return 1;
    }
    // 8 advertises rich input only on the chat composer. 9 reserves an import
    // for the current account and conversation before Android reads the URI.
    if kind == 8 || kind == 9 {
        let req_id = g_ui.next_media_req_id;
        if !allow_ime_photo(mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT && !g_in_bg,
            g_ui.focused_field == mobile_theme::MFLD_COMPOSER && g_ui.confirm_action == 0 && !g_ui.multi_select_mode,
            g_st.session.active && g_st.has_active_conv && !g_st.demo,chat_state::draft_attachment_busy(g_st),
            g_st.has_editing || g_st.pending_edit.len > 0,g_ui.media_selection.id,req_id) { return 0; }
        if kind == 8 { return 1; }
        g_ui.next_media_req_id += 1;
        g_ui.media_selection = mobile_media::begin(g_st,req_id,false);
        return req_id;
    }
    if kind == 6 {
        if mobile_input::finish_pending(kind, g_ui.focused_field != mobile_theme::MFLD_NONE, g_ui.ime_composing.len > 0) {
            let pending = g_ui.ime_composing;
            g_ui.ime_composing.clear();
            commit_text_to_focused(pending[..]);
            return pending.len as! i32;
        }
        return 0;
    }
    if kind == 1 || kind == 2 || kind == 7 {
        if g_ui.focused_field == mobile_theme::MFLD_NONE { return 0; }
        var raw: u8[>..] = [];
        copy_c_utf8(utf8_ptr, len, raw);
        var s: u8[>..] = [];
        mobile_input::decode_ime(raw[..], s);
        if kind == 7 {
            if g_ui.focused_field == mobile_theme::MFLD_MEMBER_SEARCH &&
               mobile_input::reopen_suffix(g_ui.member_query,g_ui.ime_composing,s[..]) { return 1; }
            if group_field(g_ui.focused_field) && g_ui.group_edit.seq == 0 &&
               mobile_input::reopen_suffix(g_ui.group_edit.draft,g_ui.ime_composing,s[..]) { return 1; }
            if g_ui.focused_field == mobile_theme::MFLD_FEEDBACK && g_ui.feedback.seq == 0 &&
               mobile_input::reopen_suffix(g_ui.feedback.draft,g_ui.ime_composing,s[..]) { return 1; }
            if g_ui.focused_field == mobile_theme::MFLD_COMPOSER &&
               chat_state::cursor_at(g_st) == g_st.in_composer.len && g_st.draft_anchor < 0 &&
               mobile_input::reopen_suffix(g_st.in_composer, g_ui.ime_composing, s[..]) { composer_deleted(); return 1; }
            return 0;
        }
        if g_ui.focused_field == mobile_theme::MFLD_MEMBER_SEARCH { g_ui.list_scroll_y = 0; g_ui.scroll_vel = 0; }
        if group_field(g_ui.focused_field) && kind == 2 && s.len > 256 {
            g_ui.ime_composing.clear();
            g_ui.group_edit.overflow = true;
            return 0;
        }
        if g_ui.focused_field == mobile_theme::MFLD_FEEDBACK {
            g_ui.feedback.follow = true;
            if kind == 2 && s.len > 256 {
                g_ui.ime_composing.clear();
                g_ui.feedback.overflow = true;
                return 0;
            }
        }
        if kind == 1 {
            g_ui.ime_composing.clear();
            commit_text_to_focused(s[..]);
        } else {
            g_ui.ime_composing.clear();
            append_fixed256(g_ui.ime_composing, s[..]);
        }
        return s.len as! i32;
    }
    if kind == 3 { backspace_focused(); return 1; }
    if kind == 4 || kind == 5 {
        if g_ui.focused_field == mobile_theme::MFLD_WALLET && g_st.device_setup { focus_field(mobile_theme::MFLD_CONFIRM); }
        else if g_ui.focused_field == mobile_theme::MFLD_WALLET || g_ui.focused_field == mobile_theme::MFLD_CONFIRM { dispatch_action(mobile_theme::ACT_LOGIN_WALLET,0); }
        else if g_ui.focused_field == mobile_theme::MFLD_COMPOSER { trigger_send_composer(); }
        else if g_ui.focused_field == mobile_theme::MFLD_SERVER_URL { dispatch_action(mobile_theme::ACT_SAVE_SERVER, 0); }
        else if g_ui.focused_field == mobile_theme::MFLD_USER_FIND { dispatch_action(mobile_theme::ACT_SEARCH_SUBMIT, 0); }
        else if g_ui.focused_field == mobile_theme::MFLD_CONTACT_REMARK { dispatch_action(mobile_theme::ACT_SAVE_CONTACT_REMARK, 0); }
        else { focus_field(mobile_theme::MFLD_NONE); }
        return 1;
    }
    return 0;
}

export fn kmobile_set_keyboard_height(kb_pt: i32) -> i32 {
    let previous = g_ui.kb_height;
    g_ui.kb_height = mobile_input::keyboard_inset(kb_pt, g_ui.h);
    if previous != g_ui.kb_height && !g_ui.emoji_sheet_open && !g_ui.plus_sheet_open {
        // The OS already animates keyboard insets, including the last zero.
        g_ui.motion.tray_h_cur = g_ui.kb_height;
        g_ui.motion.tray_h_vel = 0;
    }
    // Focus changes close the tray. Positive insets can arrive while the
    // outgoing keyboard is still animating after a tap on the plus button.
    return g_ui.kb_height;
}

export fn kmobile_lifecycle(ev: i32) -> i32 {
    if ev == 1 {
        let was_bg = g_in_bg;
        g_in_bg = false;
        if was_bg { mobile_recovery::retry_now(g_recovery); }
        if was_bg && g_st.session.active && !g_st.demo {
            // The first foreground tick must drain any queued CONNECT_ACK
            // before checking the handshake deadline.
            g_st.async_contacts_pending = true;
            g_st.async_groups_pending = true;
            g_st.async_settings_pull_pending = true;
        }
        if g_st.wallet_pending { g_st.wallet_next_poll = 0; }
        return 1;
    }
    if ev == 2 || ev == 4 { stop_voice_playback(); }
    if (ev == 2 || ev == 4) && g_ui.voice_recording { stop_voice_recording_and_finish(mobile_nav::VOICE_HOLD_CANCEL); }
    if ev == 2 { if g_st.device_form && !g_st.auth_start_pending { chat_state::clear_wallet_input(g_st); } g_in_bg = true; update_mobile_visibility(); let _ = mobile_drafts::pump(g_store, g_writer, g_st, ws_client::mono_ms(), true); save_mobile_prefs(); save_mobile_session_if_changed(true); return 1; }
    if ev == 3 { mobile_nav::lru_clear(g_ui.img_lru); return 1; }
    if ev == 4 {
        let _ = mobile_drafts::close(g_store, g_writer, g_st, ws_client::mono_ms());
        save_mobile_prefs(); save_mobile_session_if_changed(true);
        if g_net_started { async_net::stop(g_net); g_net_started = false; }
        return 1;
    }
    return 0;
}

export fn kmobile_back_pressed() -> i32 {
    if g_ui.confirm_action != 0 { dismiss_mobile_confirmation(); return 1; }
    if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_MENTIONS { close_mentions(false); return 1; }
    if g_ui.update_sheet_open { g_ui.update_sheet_open = false; return 1; }
    if g_ui.msg_menu_idx >= 0 { g_ui.msg_menu_idx = -1; return 1; }
    if g_ui.lang_sheet_open { g_ui.lang_sheet_open = false; return 1; }
    if g_ui.quick_menu_open { g_ui.quick_menu_open = false; return 1; }
    if g_ui.plus_sheet_open { g_ui.plus_sheet_open = false; return 1; }
    if g_ui.emoji_sheet_open { close_emoji_picker(); return 1; }
    if g_ui.multi_select_mode { g_ui.multi_select_mode = false; chat_state::exit_multi_select(g_st); return 1; }
    if g_ui.swipe_conv_idx >= 0 { g_ui.swipe_conv_idx = -1; g_ui.swipe_offset = 0; return 1; }
    if g_ui.focused_field != mobile_theme::MFLD_NONE { focus_field(mobile_theme::MFLD_NONE); return 1; }
    if !g_st.session.active && g_st.device_form {
        if g_ui.wallet_import_seq == 0 { cancel_mobile_wallet(); }
        return 1;
    }
    if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_TABS && g_ui.tab == mobile_nav::TAB_CHATS &&
       g_ui.chat_filter != chat_state::FILTER_ALL {
        mobile_ui_tabs::select_chat_filter(g_ui,chat_state::FILTER_ALL);
        return 1;
    }
    if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_TABS && g_ui.tab == mobile_nav::TAB_CONTACTS && g_st.contacts_tab != chat_state::TAB_FRIENDS {
        g_st.contacts_tab = chat_state::TAB_FRIENDS;
        g_ui.list_scroll_y = 0;
        return 1;
    }
    if mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_TABS && g_st.draft_attachments.len > 0 {
        let now = ws_client::mono_ms();
        if mobile_session::warn_before_exit(g_st.draft_attachments.len,g_exit_warning_ms,now) {
            g_exit_warning_ms = now;
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Closing may discard unsent files. Back again to leave.","退出可能丢失待发附件，再按返回键离开"));
            return 1;
        }
        g_exit_warning_ms = 0;
    }
    return pop_mobile_screen();
}

fn pop_mobile_screen() -> i32 {
    let cur = mobile_nav::nav_current(g_ui.nav);
    if cur == mobile_nav::SCREEN_MEMBERS { focus_field(mobile_theme::MFLD_NONE); g_ui.member_query.clear(); g_ui.list_scroll_y = 0; }
    if cur == mobile_nav::SCREEN_GROUP_EDIT {
        focus_field(mobile_theme::MFLD_NONE);
        g_ui.list_scroll_y = g_ui.group_edit.scroll;
        g_ui.list_scroll_max = g_ui.list_scroll_y;
        g_ui.scroll_vel = 0;
        if g_ui.group_edit.seq == 0 { g_ui.group_edit = mobile_group_edit::Editor { .. }; }
    }
    if cur == mobile_nav::SCREEN_FEEDBACK { g_ui.list_scroll_y = 0; }
    if cur == mobile_nav::SCREEN_DOCUMENT { mobile_document::close(g_ui.document); }
    if cur == mobile_nav::SCREEN_QR_CONFIRM { cancel_qr_login(); return 1; }
    if cur == mobile_nav::SCREEN_QR_SCAN { leave_qr_scan(); }
    if cur == mobile_nav::SCREEN_FORWARD_PICK { g_st.recipients.clear(); }
    if cur == mobile_nav::SCREEN_MESSAGE_DETAILS { g_st.modal = chat_state::MODAL_NONE; g_st.read_detail_id.clear(); }
    if cur == mobile_nav::SCREEN_SEARCH { end_mobile_search(); return 1; }
    if cur == mobile_nav::SCREEN_CHAT {
        // Finish composing into the current draft before scheduling its write.
        focus_field(mobile_theme::MFLD_NONE);
        close_emoji_picker();
        g_ui.plus_sheet_open = false;
        if g_ui.voice_recording { stop_voice_recording_and_finish(mobile_nav::VOICE_HOLD_CANCEL); }
        mobile_dictation::cancel(g_dictation,g_st);
        mobile_ui_chat::remember_position(g_st,g_ui);
        if chat_state::draft_attachment_count(g_st) > 0 {
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Unsent files stay in memory until you quit.","待发附件仅在本次运行期间保留"));
        }
        g_ui.unread = mobile_unread::Boundary { .. };
        chat_state::stop_mention_seek(g_st,false);
        g_ui.mention_bar_open = false;
        let _ = mobile_drafts::pump(g_store, g_writer, g_st, ws_client::mono_ms(), true);
        chat_state::reset_location(g_st);
        g_ui.jump_id.clear();
    }
    if mobile_nav::nav_pop(g_ui.nav) {
        if cur == mobile_nav::SCREEN_IMAGE_VIEWER { g_ui.viewer_mid.clear(); g_ui.viewer_msg_idx = -1; g_ui.viewer_scale_m = 1000; g_ui.viewer_turns = 0; }
        return 1;
    }
    return 0;
}

export fn kmobile_set_sandbox_dir(utf8_ptr: u64, len: i32) -> i32 {
    var s: u8[>..] = []; copy_c_utf8(utf8_ptr, len, s);
    if s.len == 0 { return 0; }
    if g_ui.sandbox_dir[..] == s[..] && g_booted && g_net_started { return s.len as! i32; }
    if g_writer.dir.len > 0 && !mobile_drafts::close(g_store, g_writer, g_st, ws_client::mono_ms()) { return 0; }
    chat_state::set256(g_ui.sandbox_dir, s[..]);
    preferences::set_override_dir(s[..]);
    attachments::set_sandbox_dir(s[..]);
    g_booted = false;
    boot_mobile(false);
    return s.len as! i32;
}

// Opt into bounded Android imports with temporary paths owned by the host.
export fn kmobile_media_limit() -> i32
    ensures limit: result == 52428800
{
    return attachments::LIMIT as! i32;
}

fn read_album_bytes(path: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if path.len == 0 || path.len > 1024 { return false; }
    if stat_kind(path, false) != 1 { return false; }
    let size = stat_size(path, false);
    if !qr_album::acceptable_size(size) { return false; }
    return read_file(path, out) && out.len == size;
}

fn leave_qr_scan() {
    mobile_host::qr_scan_stop();
    mobile_host::evict_image(901);
    mobile_host::evict_image(902);
    g_ui.qr_album_pick = false;
    g_ui.qr_album_req = 0;
}

fn clear_qr_confirm() {
    mobile_qr_login::clear_confirm(g_ui.qr_login);
}

fn leave_qr_login(cancel_remote: bool) {
    if cancel_remote { mobile_qr_login::cancel_remote(g_ui.qr_login, g_net, g_st); }
    leave_qr_scan();
    clear_qr_confirm();
    for _ in 4 {
        let cur = mobile_nav::nav_current(g_ui.nav);
        if cur != mobile_nav::SCREEN_QR_CONFIRM && cur != mobile_nav::SCREEN_QR_SCAN { break; }
        if !mobile_nav::nav_pop(g_ui.nav) { break; }
    }
}

fn cancel_qr_login() {
    leave_qr_login(true);
}

fn toast_qr_verdict(verdict: i32, err: const u8[:]) {
    if verdict == mobile_qr_login::REJECT_PAYLOAD {
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Not a desktop login QR code", "不是桌面登录二维码"));
        return;
    }
    if verdict == mobile_qr_login::REJECT_ORIGIN {
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "This QR code belongs to another server", "该二维码属于另一台服务器，与当前登录服务器不一致"));
        return;
    }
    if verdict == mobile_qr_login::REJECT_OFFLINE {
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Cannot reach the server", "无法连接服务器"));
        return;
    }
    chat_state::notify_toast(g_st, mobile_qr_login::error_text(g_st.zh, err));
}

fn handle_qr_album_text(ok: bool, text: const u8[:]) {
    if mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_QR_SCAN || !g_st.session.active { return; }
    if !ok {
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "No QR code found in that image", "未在图片中识别到二维码"));
        return;
    }
    let verdict = mobile_qr_login::start_scan(g_ui.qr_login, g_net, g_st, text);
    if verdict != mobile_qr_login::ACCEPT { toast_qr_verdict(verdict, ""); }
}

fn handle_qr_scan_result(nresp: const async_net::NetResp&) {
    let verdict = mobile_qr_login::apply_scan(g_ui.qr_login, g_net, g_st, nresp);
    if verdict != mobile_qr_login::ACCEPT {
        toast_qr_verdict(verdict, nresp.err[..]);
        return;
    }
    leave_qr_scan();
    let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_QR_CONFIRM);
}

export fn kmobile_media_result(req_id: i32, status: i32, utf8_ptr: u64, len: i32) -> i32 {
    if g_ui.qr_album_pick && req_id == g_ui.qr_album_req {
        g_ui.qr_album_pick = false;
        g_ui.qr_album_req = 0;
        if status != 1 || !g_st.session.active || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_QR_SCAN { return 0; }
        var raw: u8[>..] = [];
        var path: u8[>..] = [];
        copy_c_utf8(utf8_ptr, len, raw);
        mobile_input::decode_ime(raw[..], path);
        var bytes: u8[>..] = [];
        if !read_album_bytes(path[..], bytes) {
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Cannot read that image or it is over 20 MB", "无法读取图片或超过 20MB"));
            return 0;
        }
        if !async_net::request_qr_album_decode(g_net, bytes[..]) {
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Cannot start QR recognition", "无法开始识别二维码"));
            return 0;
        }
        g_ui.qr_login.decode_seq = g_net.qr_seq;
        mobile_qr_login::set_status(g_ui.qr_login, message::tr(g_st.zh, "Recognizing…", "正在识别…"));
        return 1;
    }
    if g_ui.wallet_backup_pick && req_id == g_ui.wallet_backup_req {
        g_ui.wallet_backup_pick = false;
        g_ui.wallet_backup_req = 0;
        if status != 1 || g_st.session.active || g_st.wallet_pending || g_st.device_form ||
           mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_AUTH { return 0; }
        // Picker paths disappear when this callback returns. Copy only the bounded encrypted record.
        var source: u8[>..] = [];
        copy_c_utf8(utf8_ptr,len,source);
        var backup: u8[>..] = [];
        if wallet_backup::read_picked_backup(source[..], backup) {
            chat_state::clear_wallet_input(g_st);
            g_ui.wallet_backup.clear();
            g_ui.wallet_backup.append(backup[..]);
            g_st.device_form = true;
            g_st.device_setup = false;
            g_st.auth_error.clear();
            return 1;
        }
        chat_state::notify_toast(g_st, message::tr(g_st.zh, "Invalid wallet backup", "钱包备份无效或不匹配"));
        return 0;
    }
    let pick = g_ui.media_selection;
    if req_id <= 0 || pick.id != req_id { return 0; }
    g_ui.media_selection = mobile_media::Selection { .. };
    g_st.choosing_avatar = false;
    if status == 0 || !mobile_media::valid(pick,g_st,req_id,mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT) { return 0; }
    var raw: u8[>..] = [];
    var path: u8[>..] = [];
    copy_c_utf8(utf8_ptr,len,raw);
    mobile_input::decode_ime(raw[..],path);
    if pick.avatar {
        if !portrait_context(pick) || g_ui.confirm_action != 0 || g_ui.portrait.seq != 0 { return 0; }
        // A profile edit must never reset a concurrent chat attachment download.
        var raster: u8[>..] = [];
        var dir: u8[>..] = [];
        var name: u8[>..] = [];
        chat_state::split_file_path(path[..],dir,name);
        if status == 1 && name[..] == "portrait.rgba" && attachments::read_local(dir[..],name[..],raster) {
            let w,h = thumbnail::dimensions(raster[..]);
            if w > 0 { thumbnail::build(raster[4..],w,h,true,g_ui.portrait_bytes); }
        }
        let pw,ph = thumbnail::dimensions(g_ui.portrait_bytes[..]);
        if pw == 0 || !mobile_host::upload_image_rgba(mobile_theme::PORTRAIT_PREVIEW,pw as! i32,ph as! i32,g_ui.portrait_bytes[4..]) {
            clear_portrait_preview();
            chat_state::notify_toast(g_st,message::tr(g_st.zh,"Cannot preview avatar","无法预览头像"));
            return 0;
        }
        g_ui.portrait = pick;
        g_ui.confirm_action = if pick.group { mobile_theme::ACT_PICK_GROUP_AVATAR } else { mobile_theme::ACT_PICK_MY_AVATAR };
        return 1;
    }
    if status != 1 || !chat_state::stage_file_path(g_st,path[..]) {
        chat_state::notify_toast(g_st,message::tr(g_st.zh,"Unreadable, empty, name too long or over 50 MiB","无法读取、空文件、名称过长或超过 50 MiB"));
        return 0;
    }
    if !chat_state::queue_attachment(g_st) { chat_state::clear_attachment(g_st); return 0; }
    g_ui.voice_mode = false;
    g_ui.attachment_ordinal = chat_state::draft_attachment_count(g_st)-1;
    let idx = chat_state::draft_attachment_index(g_st,g_ui.attachment_ordinal);
    if idx >= 0 && g_st.draft_attachments[idx].image {
        var evicted: i32 = 0;
        let slot = mobile_nav::lru_touch_or_alloc(g_ui.img_lru,g_st.draft_attachments[idx].client_uid[..],evicted);
        if evicted > 0 { mobile_host::evict_image(evicted); }
        if slot >= 0 {
            let id = g_ui.img_lru.slots[slot].image_id;
            g_ui.img_lru.slots[slot].ready = mobile_host::upload_image_encoded(id,chat_state::draft_attachment_bytes(g_st,idx),192);
        }
    }
    return 1;
}

fn start_qr_camera_capture() {
    if !g_st.session.active || mobile_nav::nav_current(g_ui.nav) != mobile_nav::SCREEN_QR_SCAN { return; }
    if g_ui.qr_album_pick || g_ui.media_selection.id != 0 { return; }
    let req_id = g_ui.next_media_req_id; g_ui.next_media_req_id += 1;
    g_ui.qr_album_pick = true;
    g_ui.qr_album_req = req_id;
    mobile_host::pick_media(req_id, mobile_host::MEDIA_CAMERA);
}

export fn kmobile_permission_result(perm_id: i32, granted: i32) -> i32 {
    // A notification callback must not consume pending media requests.
    if perm_id == mobile_host::PERM_NOTIFICATIONS {
        g_ui.push.poll_ms = 0;
        if granted == 0 { chat_state::notify_toast(g_st, message::tr(g_st.zh, "Notifications not allowed", "未授予通知权限")); }
        return granted;
    }
    let pend = g_pending_perm_action;
    let req_id = g_pending_perm_req_id;
    g_pending_perm_action = 0;
    g_pending_perm_req_id = 0;
    if granted == 0 {
        g_voice_press_pending = false;
        g_voice_resume_after_permission = false;
        g_voice_resume_attempt_ms = 0;
        if perm_id == mobile_host::PERM_CAMERA && pend == 1 && req_id == g_ui.media_selection.id {
            g_ui.media_selection = mobile_media::Selection { .. };
        }
        if perm_id == mobile_host::PERM_MICROPHONE { chat_state::notify_toast(g_st, message::tr(g_st.zh, "Microphone permission denied", "未授予麦克风权限")); }
        else if perm_id == mobile_host::PERM_CAMERA { chat_state::notify_toast(g_st, message::tr(g_st.zh, "Camera permission denied", "未授予相机权限")); }
        if pend == 4 {
            mobile_qr_login::set_status(g_ui.qr_login, message::tr(g_st.zh, "Camera permission denied. Use album scan.", "相机权限未授予，请使用相册识别"));
        }
        return 0;
    }
    if perm_id == mobile_host::PERM_CAMERA && pend == 1 && req_id > 0 {
        mobile_host::pick_media(req_id, mobile_host::MEDIA_CAMERA);
    } else if perm_id == mobile_host::PERM_CAMERA && pend == 4 {
        start_qr_camera_capture();
    } else if perm_id == mobile_host::PERM_MICROPHONE && pend == 3 {
        // Keep the original press alive across the native permission dialog.
        // Android and iOS both suspend the touch stream while the dialog is
        // visible.  If the user is still holding the button, resume capture
        // on the next foreground frame so the first permission grant does
        // not turn into a dead press that requires a second gesture.
        g_voice_resume_after_permission = g_voice_press_pending;
        g_voice_resume_attempt_ms = 0;
        if !g_voice_press_pending {
            chat_state::notify_toast(g_st, message::tr(g_st.zh, "Microphone ready · hold to talk", "麦克风已授权，请按住说话"));
        }
    }
    return granted;
}

export fn kmobile_set_host_handle(h: u64) {
    mobile_host::set_host_handle(h);
}

export fn kact_mobile_render_frame() -> i32 {
    if !g_booted { boot_mobile(false); }
    // Android drives the runtime from nativeTick. Redraws from IME, touches
    // and insets must not repeat network polling or advance gesture inertia.
    if !mobile_host::is_android_host() { pump_runtime(); }
    return mobile_ui::render_frame(g_fb, g_st, g_ui, g_frame_buf);
}

// KMobile copies the bytes while holding its render lock. The buffer stays
// owned by KChat and is valid until the next render.
export fn kact_mobile_frame_ptr() -> u64 {
    if g_frame_buf.len == 0 { return 0; }
    return ffi::slice_ptr(g_frame_buf[..]);
}

export fn kact_mobile_frame_u32(word_idx: i32) -> i32 {
    let base: i64 = (word_idx as i64) * 4;
    var u: u32 = 0;
    if base >= 0 && base < g_frame_buf.len { let b0: u32 = g_frame_buf[base]; u |= b0; }
    if base + 1 >= 0 && base + 1 < g_frame_buf.len { let b1: u32 = g_frame_buf[base + 1]; u |= b1 << 8; }
    if base + 2 >= 0 && base + 2 < g_frame_buf.len { let b2: u32 = g_frame_buf[base + 2]; u |= b2 << 16; }
    if base + 3 >= 0 && base + 3 < g_frame_buf.len { let b3: u32 = g_frame_buf[base + 3]; u |= b3 << 24; }
    return u as! i32;
}

export fn kact_mobile_render_ops(width_pt: i32, height_pt: i32) -> i32 {
    let _ = kact_mobile_init(width_pt, height_pt, 3);
    let _ = kact_mobile_render_frame();
    if g_frame_buf.len < 16 { return 0; }
    let lo: i32 = g_frame_buf[14];
    let hi: i32 = g_frame_buf[15];
    return lo + (hi * 256);
}

fn main() {
    let argv = args();
    if argv.len == 0 { return; }
    var probe_mode = false;
    var demo_mode = false;
    var frame_out: u8[..255] = "";
    var screen_arg: u8[..32] = "";
    var i: i64 = 0;
    while i < argv.len {
        let a = argv[i];
        if a == "--kact-probe" { probe_mode = true; i += 1; continue; }
        if a == "--demo" { demo_mode = true; i += 1; continue; }
        if a == "--kact-frame-out" && i + 1 < argv.len {
            frame_out.clear(); let s = argv[i + 1];
            let n = if s.len > 255 { 255 } else { s.len };
            frame_out.append(s[..n]); i += 2; continue;
        }
        if a == "--screen" && i + 1 < argv.len {
            screen_arg.clear(); let s = argv[i + 1];
            let n = if s.len > 32 { 32 } else { s.len };
            screen_arg.append(s[..n]); i += 2; continue;
        }
        if a == "--w" && i + 1 < argv.len { let v, ok = parse_int(argv[i + 1]); if ok && v >= 160 { g_ui.w = v as! i32; } i += 2; continue; }
        if a == "--h" && i + 1 < argv.len { let v, ok = parse_int(argv[i + 1]); if ok && v >= 160 { g_ui.h = v as! i32; } i += 2; continue; }
        if a == "--dark" && i + 1 < argv.len { g_ui.sys_dark = argv[i + 1] != "0"; i += 2; continue; }
        if a == "--gen" && i + 1 < argv.len { let v, ok = parse_int(argv[i + 1]); if ok && v >= 1 { g_ui.reload_gen = v as! i32; } i += 2; continue; }
        if a == "--pinch" && i + 1 < argv.len { let v, ok = parse_int(argv[i + 1]); if ok { let _ = kact_mobile_pinch(196, 260, v as! i32); } i += 2; continue; }
        if a == "--deep-link" && i + 1 < argv.len { chat_state::set256(g_ui.deep_link, argv[i + 1]); i += 2; continue; }
        if a == "--tap-inc" { g_ui.tap_counter += 1; i += 1; continue; }
        i += 1;
    }

    if probe_mode || frame_out.len > 0 || demo_mode {
        if demo_mode || screen_arg[..] == "chats" || screen_arg[..] == "chat" || screen_arg[..] == "contacts" || screen_arg[..] == "settings" {
            boot_mobile(true);
            // Exercise the same event dispatcher as native touch and accessibility.
            if screen_arg[..] == "chat" {
                dispatch_action(mobile_theme::ACT_OPEN_CONV, 0);
                assert(mobile_nav::nav_current(g_ui.nav) == mobile_nav::SCREEN_CHAT && g_st.has_active_conv);
            } else if screen_arg[..] == "contacts" || screen_arg[..] == "settings" {
                let tab = if screen_arg[..] == "contacts" { mobile_nav::TAB_CONTACTS } else { mobile_nav::TAB_ME };
                dispatch_action(mobile_theme::ACT_TAB_BASE + tab, tab);
                assert(g_ui.tab == tab && !g_ui.wallet_backup_pick);
            }
        } else {
            g_booted = true; g_st.demo = true;
            chat_state::set256(g_st.in_server, chat_state::DEFAULT_SERVER_URL);
            g_st.theme_mode = 0; g_st.dark = g_ui.sys_dark;
            chat_state::set_language(g_st, message::LANG_ZH, false);
            mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_AUTH);
            if screen_arg[..] == "server" { let _ = mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_SERVER_CFG); }
        }
    } else {
        boot_mobile(false);
    }

    let fbytes = mobile_ui::render_frame(g_fb, g_st, g_ui, g_frame_buf);
    if g_net_started { async_net::stop(g_net); g_net_started = false; }
    if frame_out.len > 0 { let _ = write_file(frame_out[..], g_frame_buf[..]); return; }
    let ops_n = if g_frame_buf.len >= 16 { let a: i32 = g_frame_buf[14]; let b: i32 = g_frame_buf[15]; a + b * 256 } else { 0 };
    let sem_n = if g_frame_buf.len >= 18 { let a: i32 = g_frame_buf[16]; let b: i32 = g_frame_buf[17]; a + b * 256 } else { 0 };
    if probe_mode {
        write_stdout(str("{\"ok\":true,\"engine\":\"kchat-kmob-v3\",\"app\":\"kchat\",\"route\":\"",
            mobile_nav::nav_current(g_ui.nav), "\",\"counter\":", g_ui.tap_counter,
            ",\"draw_ops\":", ops_n, ",\"nodes\":", sem_n, ",\"kmob_bytes\":", fbytes, "}\n")[..]);
        return;
    }
    write_stdout(str("KChat Mobile (Pure-K KMOB v3) rendered ", ops_n, " draw ops (", fbytes, " bytes).\n")[..]);
}
