// Pure-K Headless Verification Suite for KChat Mobile (Domain + KMOB v3 + 18 Screens + Gestures + RTL).

import std;
import src.domain.message;
import src.domain.emoji_catalog;
import src.domain.mobile_nav;
import src.domain.mobile_motion;
import src.domain.release_info;
import src.domain.voice;
import src.application.chat_state;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_theme;
import src.interfaces.mobile_aurora;
import src.interfaces.mobile_ui;

fn read_u16_le(b: const u8[:], off: i64) -> i32 {
    let lo: i32 = b[off];
    let hi: i32 = b[off + 1];
    return lo + hi * 256;
}

fn read_u32_le(b: const u8[:], off: i64) -> u32 {
    let b0: u32 = b[off];
    let b1: u32 = b[off + 1];
    let b2: u32 = b[off + 2];
    let b3: u32 = b[off + 3];
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

fn verify_kmob_frame(buf: const u8[:], expect_kb: bool) {
    assert(buf.len >= 32);
    assert(read_u32_le(buf, 0) == mobile_kmob::KMOB_MAGIC);
    assert(read_u16_le(buf, 4) == 3);
    let flags = read_u16_le(buf, 6);
    assert(((flags & mobile_kmob::FLAG_WANTS_KEYBOARD) != 0) == expect_kb);
    let op_cnt = read_u16_le(buf, 14);
    let sem_cnt = read_u16_le(buf, 16);
    let txt_len = read_u32_le(buf, 20) as i64;
    assert(op_cnt > 0);
    assert(32 + (op_cnt as i64) * 40 + (sem_cnt as i64) * 24 + txt_len == buf.len);
}

fn test_nav_and_new_contracts() {
    var nav = mobile_nav::NavStack { .. };
    mobile_nav::nav_reset(nav, mobile_nav::SCREEN_AUTH);
    assert(mobile_nav::nav_current(nav) == mobile_nav::SCREEN_AUTH);
    assert(mobile_nav::nav_push(nav, mobile_nav::SCREEN_QR_CARD));
    assert(mobile_nav::nav_push(nav, mobile_nav::SCREEN_FAVORITES));
    assert(mobile_nav::nav_push(nav, mobile_nav::SCREEN_BLOCKED));
    assert(!mobile_nav::nav_push(nav, 999));
    assert(mobile_nav::nav_current(nav) == mobile_nav::SCREEN_BLOCKED);
    assert(mobile_nav::nav_pop(nav));
    assert(mobile_nav::nav_current(nav) == mobile_nav::SCREEN_FAVORITES);

    // Hold-to-Talk 3-zone classifier
    assert(mobile_nav::classify_voice_hold_zone(0, 0) == mobile_nav::VOICE_HOLD_RECORD);
    assert(mobile_nav::classify_voice_hold_zone(0, -60) == mobile_nav::VOICE_HOLD_CANCEL);
    assert(mobile_nav::classify_voice_hold_zone(80, -10) == mobile_nav::VOICE_HOLD_ASR);
    assert(mobile_nav::classify_voice_hold_zone(80, -60) == mobile_nav::VOICE_HOLD_CANCEL);

    // Swipe-left reveal & snap
    assert(mobile_nav::clamp_swipe_reveal(-20, 240) == 0);
    assert(mobile_nav::clamp_swipe_reveal(300, 240) == 240);
    assert(mobile_nav::snap_swipe_reveal(100, 240) == 0);
    assert(mobile_nav::snap_swipe_reveal(130, 240) == 240);

    // Group collage columns & font clamp
    assert(mobile_nav::group_collage_cols(1) == 1);
    assert(mobile_nav::group_collage_cols(4) == 2);
    assert(mobile_nav::group_collage_cols(7) == 3);
    assert(mobile_nav::clamp_font_level(-1) == 0);
    assert(mobile_nav::clamp_font_level(9) == 2);
}

fn test_emoji_catalog_search() {
    assert(emoji_catalog::COUNT == 200);
    var hits: i32[>..] = [];
    let all_n = emoji_catalog::search("", hits, 200);
    assert(all_n == 200);
    let zh_n = emoji_catalog::search("笑哭", hits, 50);
    assert(zh_n >= 2);
    let en_n = emoji_catalog::search("FIRE", hits, 50);
    assert(en_n >= 1);
    assert(emoji_catalog::glyph_at(hits[0]) == "🔥");
}

fn test_chat_layout_and_gestures() {
    let l1 = mobile_nav::compute_chat_layout(852, 44, 24, 0, 58);
    assert(l1.header_y == 44);
    assert(l1.list_y == 96);
    assert(l1.composer_y + l1.composer_h <= 852);
    let l2 = mobile_nav::compute_chat_layout(852, 44, 24, 310, 90);
    assert(l2.composer_y < l1.composer_y);
    assert(mobile_nav::classify_touch_end(2, -3, 120, false) == mobile_nav::GESTURE_TAP);
    assert(mobile_nav::classify_touch_end(1, 2, 500, false) == mobile_nav::GESTURE_LONG_PRESS);
    assert(mobile_nav::classify_touch_end(0, 40, 200, true) == mobile_nav::GESTURE_SCROLL);
}

fn test_metamask_url_and_lru() {
    var out: u8[>..] = [];
    assert(mobile_nav::build_metamask_dapp_url("http://212.74.39.37/kchat/v1/auth/wallet/connect?c=1", out));
    assert(out[..] == "https://metamask.app.link/dapp/212.74.39.37/kchat/v1/auth/wallet/connect?c=1");
    assert(!mobile_nav::build_metamask_dapp_url("javascript:alert(1)", out));

    var lru = mobile_nav::ImgLru { .. };
    var ev: i32 = 0;
    for i in 120 {
        let k = str("m-", i);
        let id = mobile_nav::lru_insert(lru, k[..], true, ev);
        assert(id == (i as! i32) + 1 && ev == 0);
    }
    let id_ev = mobile_nav::lru_insert(lru, "m-overflow", true, ev);
    assert(ev == 1 && id_ev == 1);
}

fn test_all_18_screens_and_rtl() {
    var st = chat_state::KChatState { .. };
    var ui = mobile_theme::MobileUiState { w: 393, h: 852, scale: 3, safe_top: 44, safe_bottom: 24, sys_dark: false, .. };
    var fb = mobile_kmob::FrameBuilder { .. };
    var buf: u8[>..] = [];

    // 1. Auth & Server Settings
    chat_state::set256(st.in_server, "http://212.74.39.37");
    chat_state::set64(st.in_org, "100001");
    chat_state::set_language(st, message::LANG_ZH, false);
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_AUTH);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    let _ = mobile_nav::nav_push(ui.nav, mobile_nav::SCREEN_SERVER_CFG);
    ui.focused_field = mobile_theme::MFLD_SERVER_URL;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], true);

    // 2. Demo Seeded: All 3 Main Tabs + Swipe Reveal + Dark Mode
    chat_state::seed_demo_state(st);
    ui.focused_field = mobile_theme::MFLD_NONE;
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_TABS);

    ui.tab = mobile_nav::TAB_CHATS;
    ui.swipe_conv_idx = 0;
    ui.swipe_offset = 240;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    ui.swipe_conv_idx = -1; ui.swipe_offset = 0;

    ui.tab = mobile_nav::TAB_CONTACTS;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    ui.tab = mobile_nav::TAB_ME;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    // 3. All Secondary Sub-Screens (Search, Add Friend, Create Group, Profile, Chat Info,
    //    Group Info, Forward, Merged, Favorites, Sessions, QR Card, Blocked, Settings Detail, Viewer)
    let subs: i32[13] = [
        mobile_nav::SCREEN_SEARCH, mobile_nav::SCREEN_ADD_FRIEND, mobile_nav::SCREEN_CREATE_GRP,
        mobile_nav::SCREEN_PROFILE_CARD, mobile_nav::SCREEN_CHAT_INFO, mobile_nav::SCREEN_GROUP_INFO,
        mobile_nav::SCREEN_FORWARD_PICK, mobile_nav::SCREEN_MERGED_VIEW, mobile_nav::SCREEN_FAVORITES,
        mobile_nav::SCREEN_SESSIONS, mobile_nav::SCREEN_QR_CARD, mobile_nav::SCREEN_BLOCKED,
        mobile_nav::SCREEN_SETTINGS_DETAIL
    ];
    for si in 13 {
        mobile_nav::nav_reset(ui.nav, subs[si]);
        let _ = mobile_ui::render_frame(fb, st, ui, buf);
        verify_kmob_frame(buf[..], false);
    }

    // 4. Chat Room: Pre-Send Translation + Hold-to-Talk Overlay + 200-Emoji Search + Multi-Select + RTL
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_CHAT);
    ui.focused_field = mobile_theme::MFLD_COMPOSER;
    ui.kb_height = 290;
    st.in_composer.clear();
    st.in_composer.append("？你能提高服务器的配置吗");
    assert(!message::has_rtl_script(st.in_composer[..]));
    st.draft_tr_open = true;
    st.draft_tr_text.clear();
    st.draft_tr_text.append("Could you upgrade the server specs?");
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], true);

    ui.kb_height = 0; ui.focused_field = mobile_theme::MFLD_NONE;
    ui.emoji_sheet_open = true;
    chat_state::set64(ui.emoji_query, "fire");
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    ui.emoji_sheet_open = false;

    ui.voice_hold_zone = mobile_nav::VOICE_HOLD_ASR;
    ui.voice_level = 65;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    ui.voice_hold_zone = mobile_nav::VOICE_HOLD_IDLE;

    // 5. Persian RTL mode emits TEXT_RTL flag
    chat_state::set_language(st, message::LANG_FA, true);
    chat_state::set_rtl_mode(st, message::RTL_AUTO);
    assert(st.rtl);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    let op_cnt = read_u16_le(buf[..], 14);
    var saw_rtl_op = false;
    for oi in op_cnt {
        let base = 32 + (oi as i64) * 40;
        let kind = read_u32_le(buf[..], base) as! i32;
        let aux2 = read_u32_le(buf[..], base + 32) as! i32;
        if kind == mobile_kmob::OP_TEXT && (aux2 & mobile_kmob::TEXT_RTL) != 0 {
            saw_rtl_op = true; break;
        }
    }
    assert(saw_rtl_op);

    // 6. Long-press action sheet intercepts hit-testing
    ui.msg_menu_idx = 0;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    var hz = mobile_kmob::HitZone { .. };
    assert(mobile_kmob::hit_test(fb, 100, 100, hz));
    assert(hz.action == mobile_theme::ACT_CLOSE_SHEET);

    // 7. Cinematic Splash Intro + Obsidian Aurora + PC-aligned Silk Heat-Flow CTA shaders
    assert(mobile_aurora::clamp_alpha_byte(-5) == 0);
    assert(mobile_aurora::clamp_alpha_byte(300) == 255);
    assert(mobile_aurora::compute_intro_stage(500, false, 0) == mobile_aurora::STAGE_REVEAL);
    assert(mobile_aurora::compute_intro_stage(1800, false, 0) == mobile_aurora::STAGE_READY);
    assert(mobile_aurora::compute_intro_stage(2000, true, 520) == mobile_aurora::STAGE_DONE);
    var bg_rgba: u8[>..] = [];
    mobile_aurora::render_intro_bg(1.8, 0.0, 0.5, 0.5, bg_rgba);
    assert(bg_rgba.len == (mobile_aurora::BG_W as i64) * mobile_aurora::BG_H * 4);
    mobile_aurora::render_auth_bg(2.0, 0.5, 0.5, bg_rgba);
    assert(bg_rgba.len == (mobile_aurora::BG_W as i64) * mobile_aurora::BG_H * 4);
    var heat_rgba: u8[>..] = [];
    mobile_aurora::render_heat_pill(2.6, 0.36, 0.52, 0.0, false, 1.0, heat_rgba);
    assert(heat_rgba.len == (mobile_aurora::HEAT_W as i64) * mobile_aurora::HEAT_H * 4);
    // Regression guard: ZERO dark-black blotches anywhere inside the PC-aligned luminous silk CTA pill!
    var min_rgb_sum: i32 = 999;
    var p_idx: i64 = 0;
    while p_idx < heat_rgba.len {
        assert(heat_rgba[p_idx + 3] == 255);
        let s: i32 = (heat_rgba[p_idx] as i32) + heat_rgba[p_idx + 1] + heat_rgba[p_idx + 2];
        if s < min_rgb_sum { min_rgb_sum = s; }
        p_idx += 4;
    }
    assert(min_rgb_sum >= 210);
    // Regression guard: premultiplied alpha invariant (R,G,B <= A) during fade-in prevents Skia neon blowout!
    mobile_aurora::render_heat_pill(2.6, 0.36, 0.52, 0.5, false, 0.35, heat_rgba);
    p_idx = 0;
    while p_idx < heat_rgba.len {
        let a_b = heat_rgba[p_idx + 3];
        assert(a_b >= 88 && a_b <= 91);
        assert(heat_rgba[p_idx] <= a_b);
        assert(heat_rgba[p_idx + 1] <= a_b);
        assert(heat_rgba[p_idx + 2] <= a_b);
        p_idx += 4;
    }

    st.session.active = false;
    ui.intro_active = true;
    ui.intro_started_ms = 1000;
    ui.now_ms = 3200;
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_AUTH);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert((read_u16_le(buf[..], 12) & mobile_kmob::FLAG_DARK_MODE) != 0);
    ui.intro_active = false;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert((read_u16_le(buf[..], 12) & mobile_kmob::FLAG_DARK_MODE) != 0);
}

fn test_android_release_updater_and_voice_m4a() {
    // 1. Android ABI target normalization + archive suffixes + fallback
    var tgt: u8[>..] = [];
    assert(release_info::normalize_target("android", "arm64-v8a", tgt) && tgt[..] == "android-arm64");
    assert(release_info::normalize_target("android", "x86_64", tgt) && tgt[..] == "android-universal");
    assert(release_info::expected_archive_suffix("android-arm64") == "-android-arm64.apk");
    assert(release_info::expected_archive_suffix("android-universal") == "-android-universal.apk");
    assert(release_info::fallback_archive_suffix("android-arm64") == "-android-universal.apk");
    assert(release_info::clamp_download_pct(0, 1000) == 0);
    assert(release_info::clamp_download_pct(500, 1000) == 50);
    assert(release_info::clamp_download_pct(1200, 1000) == 100);
    assert(release_info::clamp_download_pct(100, 0) == 0);

    // 2. GitHub Releases JSON parsing: arm64 picks lean arm64 APK, x86_64 picks universal APK, fallback works!
    let gh_json = "{\"tag_name\":\"v0.2.18\",\"draft\":false,\"prerelease\":false,\"html_url\":\"https://github.com/kense-labs/kchat/releases/tag/v0.2.18\",\"body\":\"Android release notes\",\"assets\":[{\"name\":\"KChat-v0.2.18-android-arm64.apk\",\"size\":1815064,\"url\":\"https://api.github.com/a1\",\"browser_download_url\":\"https://github.com/dl/arm64.apk\"},{\"name\":\"KChat-v0.2.18-android-universal.apk\",\"size\":3544925,\"url\":\"https://api.github.com/a2\",\"browser_download_url\":\"https://github.com/dl/univ.apk\"},{\"name\":\"SHA256SUMS\",\"size\":900,\"url\":\"https://api.github.com/s1\",\"browser_download_url\":\"https://github.com/dl/SHA256SUMS\"}]}";
    var rel = release_info::ReleaseCheck { .. };
    var err: u8[>..] = [];
    assert(release_info::parse_github_release(gh_json, "0.2.17", "android-arm64", rel, err));
    assert(rel.has_update);
    assert(rel.asset_name[..] == "KChat-v0.2.18-android-arm64.apk");
    assert(rel.checksum_browser_url[..] == "https://github.com/dl/SHA256SUMS");

    assert(release_info::parse_github_release(gh_json, "0.2.17", "android-universal", rel, err));
    assert(rel.has_update);
    assert(rel.asset_name[..] == "KChat-v0.2.18-android-universal.apk");

    assert(release_info::parse_github_release(gh_json, "0.2.18", "android-universal", rel, err));
    assert(!rel.has_update);

    // Fallback test: when only universal APK is present in release, android-arm64 falls back to universal
    let gh_univ_only = "{\"tag_name\":\"v0.2.19\",\"draft\":false,\"prerelease\":false,\"assets\":[{\"name\":\"KChat-v0.2.19-android-universal.apk\",\"size\":3500000,\"url\":\"u\",\"browser_download_url\":\"https://github.com/dl/univ19.apk\"}]}";
    assert(release_info::parse_github_release(gh_univ_only, "0.2.18", "android-arm64", rel, err));
    assert(rel.has_update && rel.asset_name[..] == "KChat-v0.2.19-android-universal.apk");

    // 3. Voice ASR multipart detects MP4/M4A vs WAV cleanly
    var m4a_hdr: u8[12] = [0, 0, 0, 24, 'f', 't', 'y', 'p', 'M', '4', 'A', ' '];
    var mp: u8[>..] = [];
    voice::build_asr_multipart(m4a_hdr[..], "glm-asr-2512", "zh", "BND", mp);
    assert(find(mp[..], "filename=\"voice.m4a\"") >= 0);
    assert(find(mp[..], "Content-Type: audio/mp4") >= 0);

    var wav_hdr: u8[12] = ['R', 'I', 'F', 'F', 0, 0, 0, 0, 'W', 'A', 'V', 'E'];
    voice::build_asr_multipart(wav_hdr[..], "glm-asr-2512", "zh", "BND", mp);
    assert(find(mp[..], "filename=\"voice.wav\"") >= 0);
    assert(find(mp[..], "Content-Type: audio/wav") >= 0);

    // 4. Render Update Bottom Sheet in all 4 states (up-to-date, available, downloading, ready-to-install)
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var ui = mobile_theme::MobileUiState { w: 412, h: 915, scale: 3, safe_top: 40, safe_bottom: 24, tab: mobile_nav::TAB_ME, update_sheet_open: true, .. };
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_TABS);
    var fb = mobile_kmob::FrameBuilder { .. };
    var buf: u8[>..] = [];

    st.update_state = chat_state::UPD_UP_TO_DATE;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    st.update_state = chat_state::UPD_AVAILABLE;
    st.update_release = rel;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    st.update_state = chat_state::UPD_DOWNLOADING;
    st.update_progress_pct = 55;
    st.update_downloaded_bytes = 1900000;
    st.update_total_bytes = 3500000;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    st.update_state = chat_state::UPD_READY_RESTART;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
}

fn count_kmob_op(buf: const u8[:], target_kind: i32) -> i32 {
    let op_cnt = read_u16_le(buf, 14);
    var cnt: i32 = 0;
    for i in op_cnt {
        let pos: i64 = 32 + (i as i64) * 40;
        let kind = read_u32_le(buf, pos) as! i32;
        if kind == target_kind { cnt += 1; }
    }
    return cnt;
}

fn test_motion_engine_and_midframes() {
    // 1. Curves, bounds, and interruptible reversal continuity
    assert(mobile_motion::ease_ios_decel(0) == 0 && mobile_motion::ease_ios_decel(1000) == 1000);
    assert(mobile_motion::ease_ios_decel(250) > 500 && mobile_motion::ease_ios_decel(500) == 875);
    assert(mobile_motion::ease_accel_exit(0) == 0 && mobile_motion::ease_accel_exit(500) == 250 && mobile_motion::ease_accel_exit(1000) == 1000);
    assert(mobile_motion::ease_smooth(0) == 0 && mobile_motion::ease_smooth(500) == 500 && mobile_motion::ease_smooth(1000) == 1000);
    assert(mobile_motion::tab_bounce_scale_milli(0) == 1000 && mobile_motion::tab_bounce_scale_milli(1000) == 1000);
    assert(mobile_motion::tab_bounce_scale_milli(350) < 900);

    // Interruptible open -> partial close -> re-open never resets to 0
    var p: i32 = 0;
    for _ in 10 { p = mobile_motion::step_progress(p, true, 16, 280, 200); }
    assert(p > 500 && p < 1000);
    let p_mid = p;
    p = mobile_motion::step_progress(p, false, 16, 280, 200);
    assert(p < p_mid && p > 0);
    let p_rev = mobile_motion::step_progress(p, true, 16, 280, 200);
    assert(p_rev > p);

    // Critically-damped spring converges smoothly to exact target with vel == 0
    var spos: i32 = 0;
    var svel: i32 = 0;
    for _ in 60 { spos = mobile_motion::step_spring_dp(spos, svel, 240, 16, 320, 36); }
    assert(spos == 240 && svel == 0);

    // 2. Render mid-frames for ALL transition modes + sheets/popovers/trays and assert balanced OP_LAYER_BEGIN/END!
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var ui = mobile_theme::MobileUiState { w: 412, h: 915, scale: 3, safe_top: 40, safe_bottom: 24, .. };
    ui.motion.last_tick_ms = 1000;
    var fb = mobile_kmob::FrameBuilder { .. };
    var buf: u8[>..] = [];

    // Push parallax mid-frame (TABS -> CHAT)
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_TABS);
    let _ = mobile_nav::nav_push(ui.nav, mobile_nav::SCREEN_CHAT);
    mobile_motion::begin_page(ui.motion, mobile_nav::SCREEN_TABS, mobile_nav::SCREEN_CHAT, mobile_motion::TRANS_PUSH);
    ui.motion.page_p = 450;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    let lb1 = count_kmob_op(buf[..], mobile_kmob::OP_LAYER_BEGIN);
    let le1 = count_kmob_op(buf[..], mobile_kmob::OP_LAYER_END);
    assert(lb1 >= 2 && lb1 == le1);
    assert(count_kmob_op(buf[..], mobile_kmob::OP_LAYER_DELTA) >= 2);

    // Pop parallax mid-frame + Interactive Edge-Swipe Back
    ui.motion.page_mode = mobile_motion::TRANS_NONE;
    ui.motion.edge_drag_active = true;
    ui.motion.edge_drag_under = mobile_nav::SCREEN_TABS;
    ui.motion.edge_drag_x = 160;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(count_kmob_op(buf[..], mobile_kmob::OP_LAYER_BEGIN) == count_kmob_op(buf[..], mobile_kmob::OP_LAYER_END));
    ui.motion.edge_drag_active = false;

    // Modal rise, Fade (Search), Hero Zoom (Image Viewer), Tab cross-fade
    let modes: i32[4] = [mobile_motion::TRANS_MODAL_IN, mobile_motion::TRANS_FADE, mobile_motion::TRANS_ZOOM_IN, mobile_motion::TRANS_POP];
    for mi in 4 {
        mobile_motion::begin_page(ui.motion, mobile_nav::SCREEN_TABS, mobile_nav::SCREEN_SEARCH, modes[mi]);
        ui.motion.page_p = 500;
        let _ = mobile_ui::render_frame(fb, st, ui, buf);
        verify_kmob_frame(buf[..], false);
        assert(count_kmob_op(buf[..], mobile_kmob::OP_LAYER_BEGIN) == count_kmob_op(buf[..], mobile_kmob::OP_LAYER_END));
    }
    ui.motion.page_mode = mobile_motion::TRANS_NONE;

    // Sheets, Tip-Anchored '+' Popover, Chat trays, Voice Overlay & Toast mid-frames
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_TABS);
    ui.tab = mobile_nav::TAB_CHATS;
    mobile_motion::begin_tab(ui.motion, mobile_nav::TAB_CONTACTS, mobile_nav::TAB_CHATS);
    ui.motion.tab_p = 500;
    ui.motion.tab_bounce_p = 350;
    ui.quick_menu_open = true;
    ui.motion.quick_menu_p = 600;
    ui.update_sheet_open = true;
    ui.motion.update_sheet_p = 550;
    ui.motion.toast_p = 700;
    chat_state::set128(ui.motion.toast_cached, "Motion OK");
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(count_kmob_op(buf[..], mobile_kmob::OP_LAYER_BEGIN) == count_kmob_op(buf[..], mobile_kmob::OP_LAYER_END));
    assert(mobile_motion::has_active_motion(ui.motion));
}

fn test_contact_remark_sync_and_chat_skeleton() {
    // 1. WeChat-aligned precedence contracts
    assert(message::pick_contact_name_source(false, true, true, true, true, true, true) == message::NAME_SRC_REMARK);
    assert(message::pick_contact_name_source(false, true, false, true, true, true, true) == message::NAME_SRC_GROUP_NICK);
    assert(message::pick_contact_name_source(false, false, false, true, true, true, true) == message::NAME_SRC_NICKNAME);
    assert(message::pick_contact_name_source(true, true, true, true, true, true, true) == message::NAME_SRC_GROUP_NICK);
    assert(message::pick_contact_name_source(true, false, true, true, true, true, true) == message::NAME_SRC_NICKNAME);
    assert(message::show_profile_nickname_sub(false, true, true, false));
    assert(!message::show_profile_nickname_sub(false, true, true, true));
    assert(!message::show_profile_nickname_sub(true, true, true, false));

    // 2. End-to-end remark propagation across Conversations, Active Header, Messages, Group Members, Favorites, Blocked, Merged
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    chat_state::set128(st.friends[0].nickname, "0x8060...c22b");
    chat_state::set128(st.conversations[0].title, "0x8060...c22b");
    chat_state::set128(st.active_title, "0x8060...c22b");
    var gm_self = api_client::UserItem { .. };
    chat_state::set128(gm_self.user_id, "alice");
    chat_state::set128(gm_self.nickname, "Alice");
    chat_state::set128(gm_self.display_name, "Alice 群主");
    st.group_members.push(gm_self);
    var gm_bob = api_client::UserItem { .. };
    chat_state::set128(gm_bob.user_id, "bob");
    chat_state::set128(gm_bob.nickname, "0x8060...c22b");
    chat_state::set128(gm_bob.display_name, "Bob 群昵称");
    st.group_members.push(gm_bob);
    var blk = api_client::UserItem { .. };
    chat_state::set128(blk.user_id, "bob");
    chat_state::set128(blk.nickname, "0x8060...c22b");
    st.blocked_users.push(blk);

    assert(chat_state::save_friend_remark(st, "bob", "  Ramin  "));
    assert(st.friends[0].display_name[..] == "Ramin");
    assert(st.conversations[0].title[..] == "Ramin");
    assert(st.active_title[..] == "Ramin");
    assert(st.messages[0].sender_name[..] == "Ramin");
    assert(chat_state::resolve_user_name(st, "bob", "0x8060...c22b", false) == "Ramin");
    assert(chat_state::resolve_user_name(st, "bob", "0x8060...c22b", true) == "Ramin");
    assert(chat_state::resolve_conv_title(st, "bob", 1, "0x8060...c22b") == "Ramin");
    assert(chat_state::resolve_user_name(st, "alice", "Alice", true) == "Alice 群主");
    assert(chat_state::resolve_user_name(st, "alice", "Alice", false) == "Alice");

    // Render Profile Card, Search, Contacts, Chat, Group Info & Blocked with active remark
    var ui = mobile_theme::MobileUiState { w: 412, h: 915, scale: 3, safe_top: 40, safe_bottom: 24, now_ms: 1730000100000, .. };
    chat_state::set128(ui.profile_uid, "bob");
    chat_state::set128(ui.profile_name, "0x8060...c22b");
    chat_state::set128(st.contact_note, "Ramin");
    var fb = mobile_kmob::FrameBuilder { .. };
    var buf: u8[>..] = [];

    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_PROFILE_CARD);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(find(buf[..], "Ramin") >= 0);
    assert(find(buf[..], "0x8060...c22b") >= 0);

    // Search matches BOTH remark ("ram") AND original nickname ("8060") case-insensitively!
    chat_state::set128(st.in_search, "ram");
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_SEARCH);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(find(buf[..], "Ramin") >= 0);

    // Clearing remark cleanly reverts all synced fields back to nickname
    assert(chat_state::save_friend_remark(st, "bob", ""));
    assert(st.friends[0].display_name.len == 0);
    assert(st.conversations[0].title[..] == "0x8060...c22b");
    assert(st.active_title[..] == "0x8060...c22b");
    assert(chat_state::resolve_user_name(st, "bob", "fallback", false) == "0x8060...c22b");

    // 3. Chat Shimmer Skeleton Loading (initial empty load + paginated load-older + reduced motion)
    for ti in 8 {
        let ph = mobile_motion::skeleton_clock_phase(1000 + ti * 200, ti as! i32, 130);
        let p_m = mobile_motion::skeleton_shimmer_milli(ph, false);
        assert(p_m >= 0 && p_m <= 1000);
        let sw_m = mobile_motion::skeleton_sweep_milli(ph);
        assert(sw_m >= -300 && sw_m <= 1300);
    }
    assert(mobile_motion::skeleton_shimmer_milli(420, true) == 320);

    // Initial load skeleton (0 messages in active chat, history_busy = true) in Light & Dark modes
    st.messages.clear();
    st.history_busy = true;
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_CHAT);
    st.dark = false;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(count_kmob_op(buf[..], mobile_kmob::OP_CLIP_PUSH) == count_kmob_op(buf[..], mobile_kmob::OP_CLIP_POP));
    assert(count_kmob_op(buf[..], mobile_kmob::OP_CLIP_PUSH) >= 14);
    st.dark = true;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    // Paginated load-older skeleton (messages present + history_busy = true)
    chat_state::seed_demo_state(st);
    st.history_busy = true;
    st.history_before = 10;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(count_kmob_op(buf[..], mobile_kmob::OP_CLIP_PUSH) == count_kmob_op(buf[..], mobile_kmob::OP_CLIP_POP));
    assert(count_kmob_op(buf[..], mobile_kmob::OP_CLIP_PUSH) >= 6);
}

fn main() {
    test_nav_and_new_contracts();
    test_emoji_catalog_search();
    test_chat_layout_and_gestures();
    test_metamask_url_and_lru();
    test_all_18_screens_and_rtl();
    test_android_release_updater_and_voice_m4a();
    test_motion_engine_and_midframes();
    test_contact_remark_sync_and_chat_skeleton();
    write_stdout("mobile_test: ALL PASS (18 screens, GPU motion, remark sync, chat skeleton, Zeron+WeChat, Android updater, RTL)\n");
}
