// Deterministic headless UI tests for KChat built on `kgpui::TestDriver`.

import std;
import json;
import src.domain.json_codec;
import tests.application.outbox;
import tests.application.latency;
import src.domain.thumbnail;
import src.domain.media_queue;
import src.domain.link_preview;
import src.domain.release_info;
import src.domain.translator;
import src.domain.voice;
import os;
import time;
import src.infrastructure.preferences;
import src.domain.settings_sync;
import src.infrastructure.draft_writer;
import src.application.desktop_drafts;
import src.infrastructure.async_net;
import src.infrastructure.device_vault;
import src.application.settings_delivery;
import src.application.wallet_backup;
import channel;
import src.infrastructure.attachments;
import kgpui;
import kgpui.desktop;
import src.interfaces.theme;
import src.interfaces.brand;
import src.interfaces.emoji;
import src.interfaces.composer;
import src.interfaces.pay_ui;
import src.domain.crypto_pay;
import src.application.chat_state;
import src.application.dev_reload;
import src.application.voice_note;
import src.infrastructure.ws_client;
import src.interfaces.motion;
import src.interfaces.syntax;
import src.interfaces.media_io;
import src.interfaces.gallery;
import src.interfaces.text_select;
import src.interfaces.window_frame;
import src.interfaces.ui;
import src.interfaces.label_bounds;
import src.interfaces.host_platform;

fn click_node(drv: kgpui::TestDriver&, app: kgpui::App<i64>&, tree: kgpui::Tree&,
              keymap: kgpui::Keymap&, contexts: kgpui::KeyContexts&, router: kgpui::KeyRouter&,
              elements: kgpui::Elements&, node_id: i64) -> i64 {
    var found = false;
    var r = kgpui::Rect { .. };
    for n in tree.nodes {
        if n.id == node_id {
            r = n.bounds;
            found = true;
            break;
        }
    }
    assert(found && r.w > 0 && r.h > 0);
    let _ = drv.simulate_click(app, tree, keymap, contexts, router, r.x + r.w / 2, r.y + r.h / 2) { sig =>
        kgpui::EventReply { .. }
    };
    assert(drv.actions.len > 0);
    let raw = drv.actions[0];
    let resolved = elements.element_action(tree, raw);
    return if resolved > 0 { resolved } else { raw };
}

fn check_chat_recovery() {
    var st = chat_state::KChatState { .. };
    var wsc = ws_client::WsClient { .. };
    st.session.active = true;
    st.session.user_id.append("me");
    chat_state::select_conversation(st, wsc, "peer", 1);
    st.in_composer.append("私聊");
    st.has_reply = true;
    st.reply_msg_id.append("ref");
    let stale = str("recent:", st.view_epoch);
    chat_state::select_conversation(st, wsc, "peer", 2);
    assert(!st.has_reply && st.in_composer.len == 0);
    st.in_composer.append("群聊");
    st.history_busy = true;
    chat_state::handle_query_ack(st, wsc, stale[..], 0, "");
    assert(st.history_busy);
    chat_state::select_conversation(st, wsc, "peer", 1);
    assert(st.has_reply && st.reply_msg_id[..] == "ref" && st.in_composer[..] == "私聊");
    assert(chat_state::send_composer(st, wsc));
    assert(st.outbox.len == 1 && st.messages.len == 1 && st.messages[0].uncertain && st.in_composer.len == 0 && !st.has_reply);
    chat_state::select_conversation(st, wsc, "peer", 2);
    assert(st.in_composer[..] == "群聊" && !st.has_reply);
    // Returning through the rail must not reselect the same chat or invalidate
    // outstanding replies and its saved reading position.
    let epoch = st.view_epoch;
    st.history_busy = true;
    st.history_before = 103;
    st.reading_older = true;
    st.read_pending = true;
    chat_state::save_scroll(st, -240.0);
    var field = kchat_ui::FLD_COMPOSER;
    for target in [kchat_ui::ACT_NAV_CONTACTS] {
        assert(kchat_ui::handle_action(st, wsc, field, target));
        assert(kchat_ui::handle_action(st, wsc, field, kchat_ui::ACT_NAV_CHATS));
        assert(st.view_epoch == epoch && st.history_busy && st.history_before == 103);
        assert(st.scroll_restore_pending && st.scroll_restore_y == -240.0 && st.reading_older && st.read_pending);
        assert(st.in_composer[..] == "群聊" && field == kchat_ui::FLD_COMPOSER);
    }
    st.history_busy = false;
    st.reading_older = false;
    st.scroll_restore_pending = false;
    st.read_pending = false;
    chat_state::clear_scroll(st, "peer", 2);
    st.editing_msg_id.append("mine");
    st.has_editing = true;
    st.pending_edit = st.editing_msg_id;
    st.edit_snapshot = st.in_composer;
    chat_state::handle_query_ack(st, wsc, "modify_msg", 12001, "");
    assert(st.has_editing && st.pending_edit.len == 0 && st.in_composer[..] == "群聊");
    st.pending_edit = st.editing_msg_id;
    st.edit_snapshot = st.in_composer;
    st.in_composer.append("!");
    chat_state::handle_query_ack(st, wsc, "modify_msg", 0, "");
    assert(st.has_editing && st.in_composer[..] == "群聊!");
    var incoming = ws_client::WsEvent { kind: ws_client::EV_INCOMING_MSG, .. };
    incoming.down_msg.target_id.append("other");
    incoming.down_msg.sender_id.append("other");
    incoming.down_msg.channel_type = 1;
    incoming.down_msg.msg_id.append("incoming");
    chat_state::handle_ws_event(st, wsc, incoming);
    chat_state::handle_ws_event(st, wsc, incoming);
    assert(st.messages.len == 2 && chat_state::total_unread(st) == 1);
    chat_state::logout(st, wsc);
    assert(st.messages.len == 0 && st.drafts.len == 0 && st.outbox.len == 0 && st.in_composer.len == 0 && !st.has_editing);
}

fn test_files() {
    var dir: u8[>..] = [];
    assert(create_temp_dir("kchat-ui-", dir));
    defer { let _ = remove_dir_all(dir[..]); }
    var data: u8[>..] = [];
    let prefs = preferences::Desktop { false, false, true, true, theme::ACCENT_BLUE, true };
    var restored = preferences::Desktop { .. };
    assert(!preferences::load(dir[..], restored));
    assert(preferences::save(dir[..], prefs) && preferences::load(dir[..], restored));
    assert(!restored.dark && !restored.zh && restored.lang_manual && restored.reduced_motion && restored.modified_return && restored.accent == prefs.accent);
    // Auto-detected locale is preserved when lang_manual is false
    let auto_prefs = preferences::Desktop { true, true, false, false, theme::ACCENT_BLUE, false };
    var auto_restored = preferences::Desktop { zh: false, .. };
    assert(preferences::save(dir[..], auto_prefs) && preferences::load(dir[..], auto_restored));
    assert(!auto_restored.zh && !auto_restored.lang_manual);
    assert(preferences::locale_prefers_zh("zh-Hans-CN") && preferences::locale_prefers_zh("zh_TW.UTF-8") && preferences::locale_prefers_zh("ZH"));
    assert(!preferences::locale_prefers_zh("en-US") && !preferences::locale_prefers_zh("ja-JP") && !preferences::locale_prefers_zh(""));
    assert(preferences::locale_prefers_fa("fa-IR") && preferences::locale_prefers_fa("fa_IR.UTF-8") && preferences::locale_prefers_fa("FA") && preferences::locale_prefers_fa("pes-IR"));
    assert(!preferences::locale_prefers_fa("en-US") && !preferences::locale_prefers_fa("zh-CN") && !preferences::locale_prefers_fa(""));
    let fa_prefs = preferences::Desktop { lang_manual: true, zh: false, lang: message::LANG_FA, rtl_mode: message::RTL_RTL, voice_engine: voice::ENGINE_ZHIPU, voice_auto_translate: true, screenshot_hide_window: true, .. };
    var fa_save = fa_prefs;
    fa_save.voice_device.append("MacBook Pro Microphone");
    fa_save.voice_model.clear();
    fa_save.voice_model.append("whisper-small-q5");
    var fa_restored = preferences::Desktop { .. };
    assert(preferences::save(dir[..], fa_save) && preferences::load(dir[..], fa_restored));
    assert(fa_restored.lang_manual && !fa_restored.zh && fa_restored.lang == message::LANG_FA && fa_restored.rtl_mode == message::RTL_RTL);
    assert(fa_restored.voice_engine == voice::ENGINE_ZHIPU && fa_restored.voice_device[..] == "MacBook Pro Microphone");
    assert(fa_restored.voice_model[..] == "whisper-small-q5" && fa_restored.voice_auto_translate && fa_restored.screenshot_hide_window);
    // New installs follow the system theme; explicit saved modes and legacy dark flags still win.
    var sys_prefs = preferences::Desktop { .. };
    assert(sys_prefs.theme_mode == 0 && !sys_prefs.dark);
    var sys_state = chat_state::KChatState { .. };
    assert(sys_state.theme_mode == 0);
    assert(settings_sync::valid_theme_mode(0) && settings_sync::valid_theme_mode(1) && settings_sync::valid_theme_mode(2) &&
           !settings_sync::valid_theme_mode(-1) && !settings_sync::valid_theme_mode(3));
    assert(settings_sync::effective_dark(0, true) && !settings_sync::effective_dark(0, false));
    assert(settings_sync::effective_dark(1, false) && !settings_sync::effective_dark(2, true));
    var theme_restored = preferences::Desktop { .. };
    assert(write_file_atomic(str(dir[..], "/desktop.json"), "{\"version\":1,\"accent\":0,\"dark\":true,\"theme_mode\":0}"));
    assert(preferences::load(dir[..], theme_restored) && theme_restored.theme_mode == 0 && theme_restored.dark);
    assert(write_file_atomic(str(dir[..], "/desktop.json"), "{\"version\":1,\"accent\":0,\"dark\":true}"));
    assert(preferences::load(dir[..], theme_restored) && theme_restored.theme_mode == 1 && theme_restored.dark);
    assert(write_file_atomic(str(dir[..], "/desktop.json"), "{\"version\":1,\"accent\":0,\"dark\":false}"));
    assert(preferences::load(dir[..], theme_restored) && theme_restored.theme_mode == 2 && !theme_restored.dark);
    assert(preferences::save(dir[..], preferences::Desktop { dark: true, theme_mode: 1, accent: theme::ACCENT_BLUE, .. }));
    assert(preferences::load(dir[..], theme_restored) && theme_restored.theme_mode == 1 && theme_restored.dark);
    assert(write_file_atomic(str(dir[..], "/desktop.json"), "{\"version\":1,\"accent\":-1}"));
    assert(!preferences::load(dir[..], restored) && restored.modified_return);
    data.resize(196611, 7);
    data[65536] = 0;
    var path: u8[>..] = [];
    assert(!attachments::save_in(dir[..], "../escape", data[..], path));
    assert(!attachments::save_in(dir[..], ".hidden", data[..], path));
    assert(attachments::save_in(dir[..], "测试.bin", data[..], path));
    var content: u8[>..] = [];
    assert(attachments::read_local(dir[..], "测试.bin", content) && content[..] == data[..]);
    assert(attachments::save_in(dir[..], "测试.bin", "second", path));
    assert(ends_with(path[..], "/1-测试.bin"));
    assert(attachments::read_local(dir[..], "测试.bin", content) && content[..] == data[..]);
    assert(!attachments::valid_size(0) && attachments::valid_size(attachments::LIMIT) &&
           !attachments::valid_size(attachments::LIMIT + 1));
}

fn has_node(tree: const kgpui::Tree&, id: i64) -> bool {
    for n in tree.nodes { if n.id == id { return true; } }
    return false;
}

fn bounds_of(tree: const kgpui::Tree&, id: i64) -> kgpui::Rect {
    for n in tree.nodes { if n.id == id { return n.bounds; } }
    assert(false);
    return kgpui::Rect { .. };
}

// Reference coordinates are relative to the content area, excluding window chrome.
fn check_chat_geometry(st: chat_state::KChatState&) {
    var tree = kgpui::Tree { .. };
    var state = kgpui::State { .. };
    var ui = kgpui::Elements { .. };
    let viewport = kgpui::Rect { 0, 0, 2982, 2102 };
    assert(kchat_ui::render_desktop(ui, tree, state, viewport, st, kchat_ui::FLD_COMPOSER, false, 2.0));
    let rail = bounds_of(tree, 100);
    let search = bounds_of(tree, 202);
    let row = bounds_of(tree, 1000000000);
    let head = bounds_of(tree, 222);
    let incoming = bounds_of(tree, 100001);
    let outgoing = bounds_of(tree, 100017);
    let face = bounds_of(tree, 100022);
    let composer = bounds_of(tree, 240);
    let send = bounds_of(tree, 242);
    let av = bounds_of(tree, 101);
    let rail_chats = bounds_of(tree, 102);
    let rail_theme = bounds_of(tree, 112);
    let rail_settings = bounds_of(tree, 105);
    assert(!has_node(tree, 111) && has_node(tree, 105) && !has_node(tree, 117));
    assert(rail.w == 120 && av.w == 68 && av.h == 68 && av.y == 88);
    assert(rail_chats.y == 174 && rail_settings.y == 2012 && rail_theme.y < rail_settings.y);
    // KStack monochrome default palette & ActivityBar filled-icon contract checks
    let kstack_light = theme::palette(false, theme::ACCENT_NEUTRAL);
    let kstack_dark = theme::palette(true, theme::ACCENT_NEUTRAL);
    assert(kstack_light.rail.r == 241 && kstack_light.rail.g == 244 && kstack_light.rail.b == 248);
    assert(kstack_light.primary.r == 26 && kstack_light.on_primary.r == 255);
    assert(kstack_dark.rail.r == 23 && kstack_dark.rail.g == 27 && kstack_dark.rail.b == 34);
    assert(kstack_dark.primary.r == 232 && kstack_dark.on_primary.r == 17);
    assert(search.x == 146 && search.y == 22 && search.w == 496 && search.h == 52);
    assert(row.x == 120 && row.y == 166 && row.h == 128 && row.w == 620);
    assert(head.x == 740 && head.h == 94);
    assert(incoming.x == 876 && incoming.h == 74);
    assert(face.w == 72 && face.h == 72 && face.x == 2866);
    assert(outgoing.x + outgoing.w == 2842 && outgoing.h == 74);
    assert(composer.x == 756 && composer.y == 1886 && composer.h == 200);
    assert(send.w == 96 && send.h == 56);
    // Emoji picker must never overlap ConvSidebar
    st.faces_open = true;
    assert(kchat_ui::render_kchat(ui, tree, state, viewport, st, kchat_ui::FLD_COMPOSER, 2.0));
    assert(bounds_of(tree, 24001).x >= head.x);
    st.faces_open = false;
    assert(kchat_ui::render_kchat(ui, tree, state, viewport, st, kchat_ui::FLD_COMPOSER, 2.0));
    assert(kchat_ui::context_at(st, tree, outgoing.x + outgoing.w - 12, outgoing.y + 12, 2.0));
    assert(st.message_menu[..] == "msg-demo-2");
    assert(kchat_ui::render_kchat(ui, tree, state, viewport, st, kchat_ui::FLD_COMPOSER, 2.0));
    let popup = bounds_of(tree, 29100);
    assert(popup.x + popup.w <= viewport.w && popup.y + popup.h <= viewport.h && popup.x >= 120 && popup.y > 0);
    assert(bounds_of(tree, 100017).y == outgoing.y && bounds_of(tree, 100001).y == incoming.y);
    assert(kchat_ui::context_at(st, tree, send.x + 2, send.y + 2, 2.0));
    assert(st.message_menu.len == 0 && st.menu_target.len == 0);
    assert(!kchat_ui::context_at(st, tree, search.x + 10, search.y + 10, 2.0));
    st.inspector_open = true;
    assert(kchat_ui::render_kchat(ui, tree, state, viewport, st, kchat_ui::FLD_COMPOSER, 2.0));
    let drawer = bounds_of(tree, 260);
    let peer = bounds_of(tree, 2602);
    let add = bounds_of(tree, 2701);
    let mute = bounds_of(tree, 50262);
    assert(drawer.x == 2480 && drawer.y == 0 && drawer.w == 502 && drawer.h == 2102);
    assert(bounds_of(tree, 26040).h == 94 && bounds_of(tree, 26042).w == 56 && bounds_of(tree, 26042).h == 56);
    assert(peer.x == 2518 && peer.y == 124 && add.x == 2614 && add.y == peer.y);
    assert(bounds_of(tree, 2607).y == 272 && bounds_of(tree, 2608).y == 374 && bounds_of(tree, 2612).y == 544);
    assert(mute.x == 2884 && mute.y == 410 && mute.w == 56 && mute.h == 32);
    assert(bounds_of(tree, 222).w == head.w - 502 && bounds_of(tree, 240).w == composer.w - 502);
    assert(bounds_of(tree, 100017).x + bounds_of(tree, 100017).w <= drawer.x);
    assert(!kchat_ui::context_at(st, tree, outgoing.x + outgoing.w - 12, outgoing.y + 12, 2.0));
    st.inspector_open = false;
    st.faces_open = true;
    assert(kchat_ui::render_kchat(ui, tree, state, viewport, st, kchat_ui::FLD_COMPOSER, 2.0));
    let panel = bounds_of(tree, 24001);
    let trigger = bounds_of(tree, 243);
    assert(panel.w == 932 && panel.h == 752 && panel.x == head.x + 32);
    st.faces_open = false;
}

fn check_photo_data() {
    var blob: u8[>..] = [];
    thumbnail::build("11112222333344445555666677778888", 4, 2, true, blob);
    let w, h = thumbnail::dimensions(blob[..]);
    assert(w == 2 && h == 2 && blob[4..] == "2222333366667777");
    blob.push(0);
    let bad, _ = thumbnail::dimensions(blob[..]);
    assert(bad == 0);
    thumbnail::build("bad", 4, 2, false, blob);
    assert(blob.len == 0);
    var st = chat_state::KChatState { .. };
    var ws = ws_client::WsClient { .. };
    assert(media_queue::register(st.media_requests, "item", "", "media:2", 2, 0));
    chat_state::handle_query_ack(st, ws, "media:1", 0, "stale");
    assert(!st.media_requests[0].ready && st.media_bytes.len == 0);
    chat_state::handle_query_ack(st, ws, "media:2", 1, "denied");
    assert(st.media_requests[0].ready && st.media_bytes.len == 0);
}

fn check_composer_edits() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    let field = kchat_ui::FLD_COMPOSER;
    assert(kchat_ui::handle_text_input(st, field, "中👨‍👩‍👧‍👦é文"));
    composer::move_cursor(st, false, false, false);
    assert(kchat_ui::handle_backspace(st, field) && st.in_composer[..] == "中👨‍👩‍👧‍👦文");
    assert(kchat_ui::handle_backspace(st, field) && st.in_composer[..] == "中文");
    assert(kchat_ui::handle_text_input(st, field, "间") && st.in_composer[..] == "中间文");
    composer::move_cursor(st, false, false, true);
    assert(kchat_ui::handle_text_input(st, field, "英") && st.in_composer[..] == "中英文");
    assert(composer::erase(st, true) && st.in_composer[..] == "中英");
    composer::select_all(st);
    var full: u8[>..] = [];
    for i in 2048 { full.push('a'); }
    assert(kchat_ui::handle_text_input(st, field, full[..]));
    composer::move_cursor(st, false, false, true);
    assert(!kchat_ui::handle_text_input(st, field, "中文") && st.in_composer.len == 2048);
    assert(kchat_ui::handle_text_input(st, field, "b") && st.in_composer.len == 2048 && st.in_composer[2047] == 'b');
    composer::select_all(st);
    assert(kchat_ui::handle_backspace(st, field) && st.in_composer.len == 0);
    st.active_ch_type = 2;
    st.active_target = "team";
    st.group_members.push(api_client::UserItem { user_id: "b", nickname: "Bob", .. });
    assert(kchat_ui::handle_text_input(st, field, "请确认"));
    composer::move_cursor(st, false, true, false);
    assert(kchat_ui::handle_text_input(st, field, "@"));
    assert(kchat_ui::choose_mention(st));
    assert(st.in_composer[..] == "@Bob 请确认" && st.mentions.len == 1);
    composer::move_cursor(st, false, true, false);
    assert(kchat_ui::handle_text_input(st, field, "你好") && st.mentions[0].start == 6);
    composer::move_cursor(st, true, false, false);
    assert(composer::erase(st, true));
    assert(st.in_composer[..] == "你好@ob 请确认" && st.mentions.len == 0);
}

fn prepare_transcript(st: chat_state::KChatState&) {
    st.voice_serial += 1;
    st.voice_phase = voice::PHASE_FINALIZING;
    st.voice_target = st.active_target;
    st.voice_ch_type = st.active_ch_type;
}

fn voice_report(counts: const i64[:], last: i64, staged: i64, submitted: i64) {
    var out: u8[>..] = [];
    out.append("{\"type\":\"state\",\"state\":{\"counts\":[");
    for i in counts.len { if i > 0 { out.push(','); } format(out,counts[i]); }
    out.push(']');
    json_codec::jb_i64(out,"last",last,true);
    json_codec::jb_i64(out,"staged",staged,true);
    json_codec::jb_i64(out,"submitted",submitted,true);
    out.append("}}\n"); write_stdout(out[..]); flush_stdout();
}

fn voice_behavior() {
    var counts: i64[7] = [0;7];
    write_stdout("{\"type\":\"initialized\",\"name\":\"kchat\",\"protocol\":0,\"stall_timeout_ms\":30000}\n");
    voice_report(counts[..],-1,0,0);
    var line: u8[>..] = [];
    while read_line(line) {
        if find(line[..],"\"terminate\"") >= 0 { break; }
        var nodes: json::Node[>..] = [];
        var dec: u8[>..] = [];
        let root,err = json::parse(line[..],nodes,dec);
        guard root else { break; }
        let action = json::member(json::member(root,"action"),"Voice");
        let id = json_codec::j_i64(action,"id",-1);
        let scale = json_codec::j_i64(action,"scale",0);
        let duration = json_codec::j_i64(action,"duration",0);
        assert(err.len == 0 && id >= 0 && id < 7 && scale == counts[id]+1 && scale <= 2 && duration >= 700 && duration <= 2500);
        let dpi = scale as! f32;
        var st = chat_state::KChatState { .. };
        chat_state::seed_demo_state(st);
        st.demo = false; st.async_net_enabled = true; st.dark = scale == 1;
        st.ws_connected = id != 3 || scale == 1;
        st.in_composer = "unsent text";
        var app = kgpui::App<i64> { .. };
        var drv = kgpui::TestDriver { .. };
        var tree = kgpui::Tree { .. };
        var ui = kgpui::Elements { .. };
        var keys = kgpui::Keymap { .. };
        var contexts = kgpui::KeyContexts { .. };
        var router = kgpui::KeyRouter { .. };
        var ws = ws_client::WsClient { .. };
        var field = kchat_ui::FLD_COMPOSER;
        assert(drv.open_test_driver(app,1120*dpi,740*dpi,1));
        assert(kchat_ui::render_kchat(ui,tree,drv.state,drv.viewport,st,field,dpi));
        let note = bounds_of(tree,2468);
        let mic = bounds_of(tree,250);
        assert(note.w == 28*dpi && note.h == mic.h && mic.w == note.w && mic.x+mic.w < note.x && note.x+note.w < bounds_of(tree,242).x);
        assert(brand::path_data(2468).len > 0 && brand::path_data(2468) != brand::path_data(250));
        assert(!kchat_ui::press_voice_note(st,ui,tree,mic.x+mic.w/2,mic.y+mic.h/2));
        if id == 5 {
            let toggle = click_node(drv,app,tree,keys,contexts,router,ui,250);
            assert(toggle == kchat_ui::ACT_VOICE_TOGGLE && kchat_ui::handle_action(st,ws,field,toggle));
            assert(st.voice_action_req == 1 && st.voice_note_owner.len == 0);
        } else {
            assert(kchat_ui::press_voice_note(st,ui,tree,note.x+note.w/2,note.y+note.h/2));
            assert(st.voice_action_req == voice_note::REQUEST_RECORD && st.voice_hold_mode);
            if id == 0 { voice_note::release(st,100,0); assert(!st.voice_hold_mode && st.voice_action_req == voice_note::REQUEST_RECORD); }
            if id == 6 { voice_note::release(st,duration,0); }
            else {
                st.voice_action_req = 0; st.voice_phase = voice::PHASE_LISTENING;
                if id == 2 || id == 3 { assert(voice_note::drag(st,32) && st.voice_discard); }
                assert(kchat_ui::render_kchat(ui,tree,drv.state,drv.viewport,st,field,dpi));
                assert(has_node(tree,244) && !has_node(tree,2410) && !has_node(tree,242) && has_node(tree,250));
                let bubble = bounds_of(tree,2462);
                let tools = bounds_of(tree,245);
                let delta = bubble.x+bubble.w-tools.x-tools.w;
                assert(bubble.w == 200*dpi && delta >= -dpi && delta <= dpi);
                let arrow = bounds_of(tree,2468);
                assert(arrow.x+arrow.w == bubble.x+bubble.w-5*dpi && has_node(tree,2466));
                assert(bounds_of(tree,24666).w > 0 && bounds_of(tree,24673).w > 0);
                if id == 0 {
                    let finish = click_node(drv,app,tree,keys,contexts,router,ui,2468);
                    assert(finish == kchat_ui::ACT_VOICE_NOTE && kchat_ui::handle_action(st,ws,field,finish));
                } else {
                    if id == 3 { assert(voice_note::drag(st,31) && !st.voice_discard); }
                    if id == 4 { st.window_focused = false; }
                    voice_note::release(st,duration,if id == 2 { 40 } else { 0 });
                }
            }
            var pcm: u8[>..] = [];
            pcm.resize(duration*32,0);
            if id == 0 || id == 1 || id == 3 {
                assert(st.voice_action_req == 3 && voice_note::finish(st,pcm[..],duration));
                assert(st.draft_attachments[0].sending == (id == 0 || id == 1 || (id == 3 && scale == 1)) && chat_state::draft_attachment_bytes(st,0).len == pcm.len+44);
            } else { assert(st.voice_action_req == 4 && !voice_note::finish(st,pcm[..],duration)); }
        }
        assert(st.in_composer[..] == "unsent text");
        counts[id] += 1;
        assert(st.outbox.len == 0);
        voice_report(counts[..],id,st.draft_attachments.len,if st.draft_attachments.len > 0 && st.draft_attachments[0].sending { 1 } else { 0 });
        line.clear();
    }
}

fn check_voice_note() {
    // Exercise desktop controls without opening a real microphone.
    assert(!voice_note::may_capture(true,0) && !voice_note::may_capture(true,2));
    assert(voice_note::may_capture(true,1) && voice_note::may_capture(false,2));
    assert(!voice_note::valid_pcm(19198) && !voice_note::valid_pcm(19201));
    assert(voice_note::valid_pcm(19200) && voice_note::valid_pcm(voice::MAX_PCM_BYTES));
    assert(!voice_note::valid_pcm(voice::MAX_PCM_BYTES+2));
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var ws = ws_client::WsClient { .. };
    st.demo = false;
    st.async_net_enabled = true;
    st.ws_connected = false; // Exercise offline staging and explicit retry.
    st.voice_engine = voice::ENGINE_ZHIPU;
    st.voice_auto_translate = true;
    st.in_composer = "unsent text";
    var field = kchat_ui::FLD_COMPOSER;
    assert(kchat_ui::handle_action(st,ws,field,kchat_ui::ACT_VOICE_NOTE));
    assert(st.voice_action_req == voice_note::REQUEST_RECORD && voice_note::current(st));
    st.voice_action_req = 0;
    st.voice_phase = voice::PHASE_LISTENING;
    assert(!kchat_ui::handle_action(st,ws,field,kchat_ui::ACT_SEND_MSG));
    assert(!kchat_ui::handle_action(st,ws,field,kchat_ui::ACT_VOICE_TOGGLE));
    assert(kchat_ui::handle_action(st,ws,field,kchat_ui::ACT_VOICE_CANCEL));
    assert(st.voice_phase == voice::PHASE_IDLE && st.voice_note_owner.len == 0 && st.draft_attachments.len == 0);
    st.voice_action_req = 0;
    assert(voice_note::request(st));
    st.voice_action_req = 0;
    st.voice_phase = voice::PHASE_LISTENING;
    var pcm: u8[>..] = [];
    pcm.resize(19200,0);
    let target = st.active_target;
    st.active_target = "another-chat";
    assert(!voice_note::finish(st,pcm[..],10));
    st.active_target = target;
    let owner = st.session.user_id;
    st.session.user_id = "other";
    assert(!voice_note::finish(st,pcm[..],10));
    st.session.user_id = owner;
    st.window_focused = false;
    assert(!voice_note::finish(st,pcm[..],10));
    st.window_focused = true;
    assert(!voice_note::finish(st,pcm[..16000],10));
    assert(kchat_ui::handle_action(st,ws,field,kchat_ui::ACT_VOICE_NOTE) && st.voice_action_req == 3);
    st.voice_action_req = 0;
    assert(voice_note::finish(st,pcm[..],10));
    assert(!voice_note::finish(st,pcm[..],10));
    assert(st.in_composer[..] == "unsent text" && !st.draft_tr_open && st.outbox.len == 0);
    assert(st.draft_attachments.len == 1 && !st.draft_attachments[0].sending);
    assert(st.draft_attachments[0].name[..] == "kchat_voice_10.wav" && !st.draft_attachments[0].image);
    let wav = chat_state::draft_attachment_bytes(st,0);
    assert(wav.len == 19244 && wav[..4] == "RIFF" && wav[8..12] == "WAVE" && wav[44..] == pcm[..]);
    assert(attachments::is_audio_file(st.draft_attachments[0].name[..]));
    st.in_composer.clear();
    assert(!chat_state::send_composer(st,ws) && !st.draft_attachments[0].sending);
    ws.connected = true;
    assert(chat_state::send_composer(st,ws));
    let index = chat_state::begin_draft_upload(st);
    assert(index == 0 && st.draft_attachments[0].sending);
    chat_state::fail_draft_upload(st);
    assert(st.draft_attachments[0].failed && chat_state::draft_attachment_bytes(st,0).len == 19244);
}

fn check_voice_transcript_edits() {
    assert(voice::accepts_speech_event(2, 2, false));
    assert(!voice::accepts_speech_event(1, 2, false));
    assert(!voice::accepts_speech_event(0, 0, false));
    assert(!voice::accepts_speech_event(2, 2, true));
    assert(!voice::recognition_expired(10, 9));
    assert(!voice::recognition_expired(10, 60009));
    assert(voice::recognition_expired(10, 60010));
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    st.active_target = "team";
    st.active_ch_type = 2;
    st.group_members.clear();
    st.group_members.push(api_client::UserItem { user_id: "b", nickname: "Bob", .. });
    assert(chat_state::insert_mention(st, 0, 0));
    st.draft_cursor = 0;
    prepare_transcript(st);
    assert(chat_state::apply_voice_transcript(st, st.voice_serial, "你好"));
    assert(st.in_composer[..] == "你好@Bob " && st.draft_cursor == 6);
    assert(st.mentions.len == 1 && st.mentions[0].start == 6 && st.mentions[0].end == 10);
    st.draft_anchor = 10;
    prepare_transcript(st);
    assert(chat_state::apply_voice_transcript(st, st.voice_serial, "大家"));
    assert(st.in_composer[..] == "你好大家 " && st.mentions.len == 0 && st.draft_anchor == -1);
    assert(!chat_state::apply_voice_transcript(st, st.voice_serial, "duplicate"));

    // A lost composer release must not suppress the next navigation click.
    var selection = text_select::State { dragging_composer: true, .. };
    text_select::cancel_drag(selection);
    assert(!selection.dragging_composer && !text_select::on_mouse_up(selection));
    selection.dragging_composer = true;
    assert(text_select::on_mouse_up(selection));
    assert(!text_select::on_mouse_up(selection));
    selection.active = true;
    selection.dragging = true;
    selection.drag_moved = true;
    selection.anchor_node = 123;
    selection.focus_node = 123;
    selection.focus_off = 3;
    selection.click_count = 2;
    selection.selected_text.append("Bob");
    text_select::cancel_drag(selection);
    assert(!selection.dragging && !selection.drag_moved && !text_select::on_mouse_up(selection));
    assert(selection.active && selection.anchor_node == 123 && selection.focus_node == 123 && selection.focus_off == 3);
    assert(selection.selected_text[..] == "Bob" && selection.click_count == 2);

    // After dictation, moving between the remaining pages must preserve the editable draft.
    var wsc = ws_client::WsClient { .. };
    var field = kchat_ui::FLD_COMPOSER;
    for i in 10 {
        for target in [kchat_ui::ACT_NAV_CONTACTS] {
            assert(kchat_ui::handle_action(st, wsc, field, target));
            assert(st.voice_phase == voice::PHASE_IDLE && st.nav != chat_state::NAV_CHATS);
            assert(kchat_ui::handle_action(st, wsc, field, kchat_ui::ACT_NAV_CHATS));
            assert(st.in_composer[..] == "你好大家 " && field == kchat_ui::FLD_COMPOSER);
        }
    }
    prepare_transcript(st);
    assert(!chat_state::apply_voice_transcript(st, st.voice_serial - 1, "old"));
    assert(st.voice_phase == voice::PHASE_FINALIZING);
    st.voice_phase = voice::PHASE_LISTENING;
    assert(!chat_state::apply_voice_transcript(st, st.voice_serial, "early"));
    assert(st.voice_phase == voice::PHASE_LISTENING);
    chat_state::cancel_voice_state(st);

    for i in 7 {
        prepare_transcript(st);
        if i == 0 { st.nav = chat_state::NAV_CONTACTS; }
        if i == 1 { st.session.active = false; }
        if i == 2 { st.has_active_conv = false; }
        if i == 3 { st.modal = chat_state::MODAL_ATTACHMENT; }
        if i == 4 { st.finding = true; }
        if i == 5 { st.voice_target = "other"; }
        if i == 6 { st.voice_ch_type = 1; }
        assert(!chat_state::apply_voice_transcript(st, st.voice_serial, "late"));
        assert(st.in_composer[..] == "你好大家 " && st.voice_phase == voice::PHASE_IDLE);
        st.nav = chat_state::NAV_CHATS;
        st.session.active = true;
        st.has_active_conv = true;
        st.modal = chat_state::MODAL_NONE;
        st.finding = false;
    }

    chat_state::reset_cursor(st);
    st.in_composer.clear();
    st.in_composer.resize(2047, 'a');
    prepare_transcript(st);
    assert(!chat_state::apply_voice_transcript(st, st.voice_serial, "word") && st.in_composer.len == 2047);
    st.in_composer.push('z');
    prepare_transcript(st);
    assert(!chat_state::apply_voice_transcript(st, st.voice_serial, "word") && st.in_composer.len == 2048);
    st.draft_cursor = 2047;
    st.draft_anchor = 2045;
    prepare_transcript(st);
    assert(!chat_state::apply_voice_transcript(st, st.voice_serial, "中"));
    assert(st.draft_cursor == 2047 && st.draft_anchor == 2045 && st.in_composer[2047] == 'z');
    st.draft_anchor = 2044;
    prepare_transcript(st);
    st.voice_send_on_done = true;
    assert(chat_state::apply_voice_transcript(st, st.voice_serial, "中文"));
    assert(st.in_composer.len == 2048 && st.in_composer[2044..] == "中z" && !st.voice_send_on_done);
}

// A pointer can stay down while the recorder publishes a new level and time.
// Use the same driver state across both edges and the intervening layout.
fn test_recording_controls() {
    assert(!kchat_ui::compact_voice_tools(false, 200));
    assert(kchat_ui::compact_voice_tools(true, 519) && !kchat_ui::compact_voice_tools(true, 520));
    assert(kchat_ui::voice_wave_width(300) == 104);
    assert(kchat_ui::voice_wave_width(500) == 200);
    assert(kchat_ui::voice_wave_width(900) == 200);
    for layout in 4 {
        let windows = layout != 0;
        let dpi: f32 = if layout == 2 { 2.0 } else { 1.0 };
        let width: f32 = if layout == 2 { 920.0 } else if layout == 3 { 1120.0 } else { 720.0 };
        var app = kgpui::App<i64> { .. };
        var tree = kgpui::Tree { .. };
        var keys = kgpui::Keymap { .. };
        var contexts = kgpui::KeyContexts { .. };
        var router = kgpui::KeyRouter { .. };
        var drv = kgpui::TestDriver { .. };
        var ui = kgpui::Elements { .. };
        assert(drv.open_test_driver(app, width*dpi, 640*dpi, 1));
        var st = chat_state::KChatState { .. };
        var ws = ws_client::WsClient { .. };
        var field: i32 = kchat_ui::FLD_COMPOSER;
        chat_state::seed_demo_state(st);
        st.sidebar_width = 400;
        st.rtl = layout == 3;
        st.lang = if st.rtl { message::LANG_FA } else { message::LANG_EN };
        st.zh = false;
        st.in_composer.resize(1800, 'x');
        if layout == 1 { st.demo = false; st.ws_connected = false; }
        for phase in [voice::PHASE_STARTING, voice::PHASE_LISTENING, voice::PHASE_FINALIZING] {
            st.voice_phase = phase;
            st.voice_target = st.active_target;
            st.voice_ch_type = st.active_ch_type;
            st.voice_note_owner.clear();
            for id in [224, 227] {
                st.finding = false;
                st.inspector_open = false;
                assert(kchat_ui::render_desktop(ui, tree, drv.state, drv.viewport, st, field, windows, dpi));
                let r = bounds_of(tree, id);
                let x = r.x + r.w / 2;
                let y = r.y + r.h / 2;
                assert(has_node(tree, 62000) == windows);
                if windows {
                    let caption = bounds_of(tree, 62000);
                    assert(caption.y == 0 && caption.h == 34*dpi && caption.w == 138*dpi);
                    assert(caption.x + caption.w == drv.viewport.w && r.y >= caption.y + caption.h);
                    if layout == 1 { assert(bounds_of(tree, 1192).y >= caption.h); }
                    window_frame::layout(tree, dpi, false);
                    for i in 3 {
                        let btn = bounds_of(tree, 62001 + i);
                        assert(btn.x == caption.x + i*46*dpi && btn.w == 46*dpi);
                        assert(!window_frame::draggable(((btn.x + btn.w/2) / dpi) as! i32, 17));
                        let expected = if i == 0 { kchat_ui::ACT_WINDOW_MINIMIZE } else if i == 1 {
                            kchat_ui::ACT_WINDOW_MAXIMIZE
                        } else { kchat_ui::ACT_WINDOW_CLOSE };
                        assert(click_node(drv, app, tree, keys, contexts, router, ui, 62001 + i) == expected);
                    }
                }
                let _ = drv.send_input(app, tree, keys, contexts, router, kgpui::WindowInput.Pointer { x,y,true,false }) { sig =>
                    kgpui::EventReply { .. }
                };
                assert(drv.state.capture == id && drv.actions.len == 0);
                let _ = drv.advance_ms(80);
                st.voice_elapsed_sec += 1;
                st.voice_levels.push(0.5);
                assert(kchat_ui::render_desktop(ui, tree, drv.state, drv.viewport, st, field, windows, dpi));
                assert(drv.state.capture == id);
                let _ = drv.send_input(app, tree, keys, contexts, router, kgpui::WindowInput.Pointer { x,y,false,true }) { sig =>
                    kgpui::EventReply { .. }
                };
                assert(drv.actions.len == 1 && drv.state.capture == 0);
                let action = ui.element_action(tree, drv.actions[0]);
                assert(action == (if id == 224 { kchat_ui::ACT_FIND } else { kchat_ui::ACT_TOGGLE_INSPECTOR }));
                assert(kchat_ui::handle_action(st, ws, field, action));
                assert(st.finding == (id == 224) && st.inspector_open == (id == 227));
            }
            for note in [false, true] {
                if note && phase == voice::PHASE_FINALIZING { continue; }
                if note { st.voice_note_owner = st.session.user_id; }
                assert(kchat_ui::render_desktop(ui, tree, drv.state, drv.viewport, st, field, windows, dpi));
                let close = bounds_of(tree, 26042);
                if windows { assert(close.y >= bounds_of(tree, 62000).h); }
                assert(click_node(drv, app, tree, keys, contexts, router, ui, 26042) == kchat_ui::ACT_TOGGLE_INSPECTOR);
                let tools = bounds_of(tree,245);
                assert(has_node(tree,244) && has_node(tree,250) && has_node(tree,242) == !note);
                if !note {
                    assert(!has_node(tree,2462) && !has_node(tree,2466) && has_node(tree,24640) && !has_node(tree,243));
                    st.inspector_open = false;
                    assert(kchat_ui::render_desktop(ui, tree, drv.state, drv.viewport, st, field, windows, dpi));
                    assert(click_node(drv,app,tree,keys,contexts,router,ui,250) == kchat_ui::ACT_VOICE_TOGGLE);
                    st.inspector_open = true;
                    continue;
                }
                let cancel = bounds_of(tree,2466);
                let bubble = bounds_of(tree,2462);
                let arrow = bounds_of(tree,2468);
                assert(cancel.w == 28*dpi && cancel.h == 28*dpi && separate_columns(cancel,bubble));
                assert(arrow.x >= bubble.x && arrow.x+arrow.w <= bubble.x+bubble.w);
                if !st.rtl {
                    let right_gap = tools.x+tools.w-bubble.x-bubble.w;
                    assert(right_gap >= -dpi && right_gap <= dpi);
                }
                assert(click_node(drv,app,tree,keys,contexts,router,ui,2466) == kchat_ui::ACT_VOICE_CANCEL);
                assert(click_node(drv,app,tree,keys,contexts,router,ui,2468) == kchat_ui::ACT_VOICE_NOTE);
            }
        }
    }
}

fn check_history_navigation() {
    var app = kgpui::App<i64> { .. };
    var tree = kgpui::Tree { .. };
    var keys = kgpui::Keymap { .. };
    var contexts = kgpui::KeyContexts { .. };
    var router = kgpui::KeyRouter { .. };
    var drv = kgpui::TestDriver { .. };
    var ui = kgpui::Elements { .. };
    assert(drv.open_test_driver(app, 1120, 740, 1));
    var st = chat_state::KChatState { .. };
    var ws = ws_client::WsClient { .. };
    var field: i32 = kchat_ui::FLD_COMPOSER;
    chat_state::seed_demo_state(st);
    st.in_composer.append("草稿");
    for i in 26 {
        var item = st.messages[1];
        chat_state::set128(item.msg_id, str("item-", i));
        item.text.clear();
        item.text.append(if i == 12 { "HTTPS://example.test/Project" } else { "普通消息" });
        st.messages.push(item);
    }
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_FIND));
    assert(kchat_ui::handle_text_input(st, field, "project"));
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_FIND_TAB + 3));
    assert(kchat_ui::history_match(st, st.messages[15]));
    assert(!kchat_ui::history_match(st, st.messages[2]));
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    var has_proj_hl = false;
    for hl in ui.highlights {
        if hl.end - hl.start == 7 { has_proj_hl = true; }
    }
    assert(has_proj_hl);
    // Chat History renders as a centered elevated modal over the active chat (230/239 remain mounted, inspector 260 stays closed)
    let hscrim = bounds_of(tree, 27990);
    let hcard = bounds_of(tree, 27991);
    assert(hscrim.w == drv.viewport.w && hscrim.h == drv.viewport.h);
    assert(hcard.w > 400 && hcard.w < hscrim.w && hcard.x > 0 && hcard.y > 0);
    assert(bounds_of(tree, 230).w > 0);
    for n in tree.nodes { assert(n.id != 260); }
    assert(click_node(drv, app, tree, keys, contexts, router, ui, 27913) == kchat_ui::ACT_FIND_TAB + 3);
    let act = click_node(drv, app, tree, keys, contexts, router, ui, 6400000000 + 16 * 15);
    assert(act == kchat_ui::ACT_LOCATE + 15);
    assert(kchat_ui::handle_action(st, ws, field, act));
    assert(!st.finding && st.located[..] == "item-12" && st.in_composer[..] == "草稿");
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    kchat_ui::position_history(st, tree);
    let list = bounds_of(tree, 230);
    let row = bounds_of(tree, 100000 + 16 * 15);
    assert(row.y + row.h / 2 == list.y + list.h / 2);
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_RESULTS));
    assert(st.finding && st.find_tab == 3 && st.find_query[..] == "project");
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_FIND_CLEAR));
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_FIND_TAB));
    assert(!kchat_ui::history_match(st, st.messages[2]));
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    kchat_ui::position_history(st, tree);
    let results = kgpui::scroll_handle(27905);
    assert(kchat_ui::history_enter(st) == kchat_ui::ACT_LOCATE + 28);
    // Retain the offscreen anchor but defer the expensive row subtree.
    assert(has_node(tree,6400000000 + 16 * 14));
    assert(!has_node(tree,6400000000 + 16 * 14 + 8));
    assert(has_node(tree,6400000000 + 16 * 28 + 8));
    for i in 15 { assert(kchat_ui::move_history(st, 1)); }
    assert(kchat_ui::history_enter(st) == kchat_ui::ACT_LOCATE + 14);
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    kchat_ui::position_history(st, tree);
    assert(results.offset(tree).y < 0);
    let hpanel = bounds_of(tree, 27905);
    let hrow = bounds_of(tree, 6400000000 + 16 * 14);
    assert(hrow.y >= hpanel.y && hrow.y + hrow.h <= hpanel.y + hpanel.h + 1);
    assert(has_node(tree,6400000000 + 16 * 14 + 8));
    for i in 14 { assert(kchat_ui::move_history(st, -1)); }
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    kchat_ui::position_history(st, tree);
    assert(kchat_ui::history_enter(st) == kchat_ui::ACT_LOCATE + 28);
    assert(results.set_offset(tree, kgpui::Point { 0, -420 }));
    st.find_offset = results.offset(tree).y;
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_LOCATE + 20));
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    kchat_ui::position_history(st, tree);
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_RESULTS));
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    kchat_ui::position_history(st, tree);
    assert(results.offset(tree).y == -420);
    var snippet: u8[>..] = [];
    st.messages[20].text.clear();
    st.messages[20].text.append("你发来的文件我都看过了，具体的建议写在这里。\nReview");
    kchat_ui::history_excerpt(st.messages[20], "review", snippet);
    assert(starts_with(snippet[..], "…") && find(snippet[..], "Review") > 0);
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_FIND_TAB + 1));
    for i in 18..27 {
        st.messages[i].msg_type = "kchat:img";
        st.messages[i].file_name = "image.png";
        st.messages[i].msg_time = if i == 18 { 57599999 } else { 57600000 };
    }
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    kchat_ui::position_history(st, tree);
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    let photo = bounds_of(tree, 6300000026);
    assert(photo.w == photo.h && bounds_of(tree, 6300000025).y == photo.y);
    assert(bounds_of(tree, 6300000019).y > photo.y);
    assert(bounds_of(tree, 6300000018).y > bounds_of(tree, 6300000019).y + photo.h);
    assert(click_node(drv, app, tree, keys, contexts, router, ui, 6300000026) == kchat_ui::ACT_LOCATE + 26);
    var archived = st.messages[18];
    archived.msg_id = "remote-image";
    st.search_hits.push(archived);
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    assert(st.find_focus.len == 0 && kchat_ui::move_history(st, -1));
    assert(st.find_focus[..] == "remote-image" && kchat_ui::history_enter(st) == kchat_ui::ACT_ARCHIVE);
    assert(click_node(drv, app, tree, keys, contexts, router, ui, 6300000000 + st.messages.len) == kchat_ui::ACT_ARCHIVE);
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_FIND_TAB));
    st.messages[15].is_recalled = true;
    assert(!kchat_ui::history_match(st, st.messages[15]));
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_FIND));
    st.messages[1].quoted_id = st.messages[0].msg_id;
    chat_state::set256(st.messages[1].reply_preview, "发布说明");
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_QUOTE + 1));
    assert(st.located[..] == "msg-demo-1");
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_LATEST));
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    kchat_ui::position_history(st, tree);
    assert(kgpui::scroll_handle(230).offset(tree).y == 0);
    let messages = kgpui::scroll_handle(230);
    assert(messages.set_offset(tree, kgpui::Point { 0, 390 }));
    let saved = messages.scroll_anchor(tree);
    st.reading_older = true;
    var incoming = ws_client::WsEvent { kind: ws_client::EV_INCOMING_MSG, .. };
    incoming.down_msg.target_id = st.active_target;
    incoming.down_msg.sender_id = st.active_target;
    incoming.down_msg.channel_type = 1;
    incoming.down_msg.msg_id = "fresh";
    chat_state::handle_ws_event(st, ws, incoming);
    assert(!chat_state::resume_reads(st, ws) && chat_state::pending_count(st) > 0);
    assert(messages.restore_scroll(tree, saved));
    assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
    let restored = messages.scroll_anchor(tree);
    assert(restored.item == saved.item && restored.within == saved.within);
    let newest = click_node(drv, app, tree, keys, contexts, router, ui, 27924);
    assert(newest == kchat_ui::ACT_LATEST && kchat_ui::handle_action(st, ws, field, newest));
    kchat_ui::position_history(st, tree);
    assert(messages.offset(tree).y == 0);
    st.reading_older = false;
    assert(chat_state::resume_reads(st, ws) && chat_state::pending_count(st) == 0);
    st.top_msg_id = st.messages[20].msg_id;
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_PIN_LOCATION));
    assert(st.located[..] == st.top_msg_id[..]);
    let pinned = st.top_msg_id;
    chat_state::remove_message(st, pinned[..]);
    assert(st.located.len == 0 && st.top_msg_id.len == 0);
    st.history_busy = true;
    chat_state::locate(st, ws, "unloaded");
    assert(st.seek_id.len > 0);
    chat_state::select_conversation(st, ws, "grp_core", 2);
    assert(st.seek_id.len == 0 && st.located.len == 0 && !st.jump_pending);
}

fn check_group_directory() {
    var app = kgpui::App<i64> { .. };
    var tree = kgpui::Tree { .. };
    var keys = kgpui::Keymap { .. };
    var contexts = kgpui::KeyContexts { .. };
    var router = kgpui::KeyRouter { .. };
    var drv = kgpui::TestDriver { .. };
    var ui = kgpui::Elements { .. };
    assert(drv.open_test_driver(app, 1120, 740, 1));
    var st = chat_state::KChatState { .. };
    var ws = ws_client::WsClient { .. };
    var field: i32 = kchat_ui::FLD_COMPOSER;
    chat_state::seed_demo_state(st);
    st.in_composer.append("保留草稿");
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_NAV_CONTACTS));
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_CTAB_BASE + chat_state::TAB_GROUPS));
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_DIRECTORY_BASE));
    for n in 4..10 {
        if n > 4 {
            var member = st.groups[0].faces[1];
            chat_state::set128(member.uid, str("person-", n));
            st.groups[0].faces.push(member);
        }
        assert(kchat_ui::render_kchat(ui, tree, drv.state, drv.viewport, st, field));
        let outer = bounds_of(tree, 323);
        assert(outer.w == 72 && outer.h == 72);
        for j in n {
            let tile = bounds_of(tree, 5020000000 + j);
            assert(tile.x >= outer.x && tile.x + tile.w <= outer.x + outer.w && tile.y >= outer.y && tile.y + tile.h <= outer.y + outer.h);
        }
    }
    let action = click_node(drv, app, tree, keys, contexts, router, ui, 5050000001);
    assert(action == kchat_ui::ACT_GROUP_PERSON + 1);
    assert(kchat_ui::handle_action(st, ws, field, action));
    assert(st.contacts_tab == chat_state::TAB_FRIENDS && st.directory_id[..] == "bob");
    assert(st.in_composer[..] == "保留草稿");
}

fn check_chat_lookup() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var wsc = ws_client::WsClient { .. };
    var field = kchat_ui::FLD_SEARCH;
    var app = kgpui::App<i64> { .. };
    var tree = kgpui::Tree { .. };
    var keymap = kgpui::Keymap { .. };
    var contexts = kgpui::KeyContexts { .. };
    var router = kgpui::KeyRouter { .. };
    var drv = kgpui::TestDriver { .. };
    var elements = kgpui::Elements { .. };
    assert(drv.open_test_driver(app, 1120, 740, 1));
    var u = st.friends[0];
    u.user_id = "grp_core";
    u.display_name = "小蓝";
    u.nickname = "Lin";
    u.account = "blue17";
    st.friends.push(u);
    var group = st.groups[0];
    group.group_id = "new";
    group.group_name = "蓝色小组";
    st.groups.push(group);
    var hits: i64[>..] = [];
    assert(kchat_ui::handle_action(st, wsc, field, kchat_ui::ACT_MSG_FWD_BASE));
    assert(st.recipients.len == 4 && st.recipients[2].target_id[..] == "grp_core" && st.recipients[2].channel_type == 1);
    assert(st.recipients[3].channel_type == 2 && st.recipients[3].target_id[..] == "new");
    assert(kchat_ui::handle_text_input(st, field, "BLUE17"));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, field));
    let destination = click_node(drv, app, tree, keymap, contexts, router, elements, 30000008);
    assert(destination == kchat_ui::ACT_PICK_BASE + 2 && kchat_ui::handle_action(st, wsc, field, destination));
    assert(st.fwd_target[..] == "grp_core" && st.fwd_channel == 1 && st.conversations.len == 2);
    let old = st.conversations[0];
    st.conversations[0] = st.conversations[1];
    st.conversations[1] = old;
    assert(kchat_ui::handle_action(st, wsc, field, kchat_ui::ACT_PICK_BASE));
    assert(st.fwd_target[..] == "bob" && st.fwd_channel == 1);
    st.conversations[1] = st.conversations[0];
    st.conversations[0] = old;
    assert(kchat_ui::handle_action(st, wsc, field, kchat_ui::ACT_MODAL_CLOSE));
    assert(st.recipients.len == 0);
    st.in_search = "Core";
    kchat_ui::extra_matches(st, true, hits);
    assert(hits.len == 0 && kchat_ui::first_chat_result(st) == kchat_ui::ACT_SELECT_CONV_BASE + 1);
    st.in_search = "BOB";
    kchat_ui::extra_matches(st, false, hits);
    assert(hits.len == 0);
    st.in_search = "BLUE17";
    assert(kchat_ui::first_chat_result(st) == kchat_ui::ACT_FRIEND_CHAT_BASE + 1);
    st.in_search = "lin";
    assert(kchat_ui::first_chat_result(st) == kchat_ui::ACT_FRIEND_CHAT_BASE + 1);
    st.in_search = "蓝";
    st.conv_filter = chat_state::FILTER_UNREAD;
    assert(kchat_ui::first_chat_result(st) == 0);
    st.conv_filter = chat_state::FILTER_PINNED;
    assert(kchat_ui::first_chat_result(st) == 0);
    st.conv_filter = chat_state::FILTER_GROUPS;
    assert(kchat_ui::first_chat_result(st) == kchat_ui::ACT_GROUP_OPEN_BASE + 1);
    st.conv_filter = chat_state::FILTER_ALL;
    st.in_composer = "keep";
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, field));
    assert(elements.highlights.len == 2);
    assert(elements.highlights[0].start == 3 && elements.highlights[0].end == 6);
    let person = click_node(drv, app, tree, keymap, contexts, router, elements, 4100000016);
    assert(person == kchat_ui::first_chat_result(st));
    let chat = click_node(drv, app, tree, keymap, contexts, router, elements, 4200000016);
    assert(chat == kchat_ui::ACT_GROUP_OPEN_BASE + 1);
    assert(kchat_ui::move_search(st, 1) && kchat_ui::first_chat_result(st) == person);
    assert(kchat_ui::move_search(st, 1) && kchat_ui::first_chat_result(st) == chat);
    assert(kchat_ui::move_search(st, -1) && kchat_ui::first_chat_result(st) == person);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, field));
    kchat_ui::position_history(st, tree);
    assert(!st.search_reveal);
    assert(st.conversations.len == 2 && st.in_composer[..] == "keep");
    assert(kchat_ui::handle_action(st, wsc, field, person));
    assert(st.active_ch_type == 1 && st.active_target[..] == "grp_core" && st.in_search.len == 0);
    assert(field == kchat_ui::FLD_COMPOSER && st.drafts.len == 1);
    assert(kchat_ui::handle_action(st, wsc, field, chat));
    assert(st.active_ch_type == 2 && st.active_target[..] == "new" && st.conversations.len == 4);
    assert(kchat_ui::handle_action(st, wsc, field, kchat_ui::ACT_FRIEND_CHAT_BASE));
    st.in_search = "发版";
    st.lookup_term = st.in_search;
    st.lookup_tag = "lookup:expired";
    st.lookup_hits.push(st.messages[2]);
    var disconnected = ws_client::WsEvent { kind: ws_client::EV_DISCONNECTED, .. };
    chat_state::handle_ws_event(st, wsc, disconnected);
    assert(st.lookup_term.len == 0 && st.lookup_hits.len == 0 && st.lookup_tag.len == 0);
    assert(st.in_search[..] == "发版");
    st.in_search = "发版";
    st.lookup_term = st.in_search;
    st.lookup_hits.push(st.messages[2]);
    assert(kchat_ui::first_chat_result(st) == kchat_ui::ACT_LOOKUP);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, field));
    let result = click_node(drv, app, tree, keymap, contexts, router, elements, 4300000008);
    assert(result == kchat_ui::ACT_LOOKUP);
    st.in_search = "另一个搜索";
    assert(!kchat_ui::handle_action(st, wsc, field, result));
    st.in_search = "发版";
    assert(kchat_ui::handle_action(st, wsc, field, result));
    assert(st.active_ch_type == 2 && st.find_query[..] == "发版" && field == kchat_ui::FLD_FIND);
    assert(kchat_ui::handle_action(st, wsc, field, kchat_ui::ACT_FRIEND_CHAT_BASE));
    assert(st.in_composer[..] == "keep");
}

fn check_desktop_regressions() {
    var st = chat_state::KChatState { .. };
    var wsc = ws_client::WsClient { .. };
    chat_state::seed_demo_state(st);
    // 1. Drawer mute switch must reflect undisturb, not group is_mute.
    st.conversations[0].is_mute = false;
    st.conversations[0].undisturb = true;
    assert(chat_state::active_conv_muted(st));
    st.conversations[0].undisturb = false;
    st.conversations[0].is_mute = true;
    assert(!chat_state::active_conv_muted(st));

    // 2. Emoji VS16 (U+FE0F) maps cleanly to native emoji icon.
    assert(emoji::index_of("❤") >= 0);
    assert(emoji::index_of("❤️") == emoji::index_of("❤"));
    assert(emoji::index_of("✌️") == emoji::index_of("✌"));
    // Hosts without the macOS color strike keep Unicode emoji text intact.
    var fallback_scene = kgpui::Scene { .. };
    fallback_scene.label(kgpui::Rect { 0, 0, 200, 32 }, kgpui::Rect { 0, 0, 200, 32 }, kgpui::gray(255), "🙂👍");
    var no_color_icons: kgpui::Asset[>..] = [];
    let _ = emoji::paint(fallback_scene, no_color_icons[..], desktop::Fonts { .. });
    assert(find(fallback_scene.bytes[..], "🙂👍") >= 0 && find(fallback_scene.bytes[..], ":)") < 0);
    var mixed_vs16_scene = kgpui::Scene { .. };
    mixed_vs16_scene.label(kgpui::Rect { 0, 0, 260, 32 }, kgpui::Rect { 0, 0, 260, 32 }, kgpui::gray(255), "hello ✌️ world");
    let _ = emoji::paint(mixed_vs16_scene, no_color_icons[..], desktop::Fonts { .. });
    assert(find(mixed_vs16_scene.bytes[..], "hello ✌️ world") >= 0 && find(mixed_vs16_scene.bytes[..], ":)") < 0);
    // A cached layout must also fail closed when an asset disappears between
    // frames, then recover once the asset is restored. The original Unicode
    // remains the only fallback in both cases.
    let smile_idx = emoji::index_of("🙂");
    let thumbs_idx = emoji::index_of("👍");
    var cached_icons: kgpui::Asset[>..] = [];
    cached_icons.resize(emoji::ITEMS.len, kgpui::Asset { .. });
    cached_icons[smile_idx] = kgpui::Asset { 71001, 1, 48, 48 };
    cached_icons[thumbs_idx] = kgpui::Asset { 71002, 1, 48, 48 };
    var warm_scene = kgpui::Scene { .. };
    warm_scene.label(kgpui::Rect { 0, 0, 200, 32 }, kgpui::Rect { 0, 0, 200, 32 }, kgpui::gray(255), "🙂");
    let _ = emoji::paint(warm_scene, cached_icons[..], desktop::Fonts { revision: 91, scale: 1, default_size: 16.0, .. });
    var warm_asset = false;
    for c in warm_scene.commands { match c.paint { Asset => { warm_asset = true; }, _ => {} } }
    assert(warm_asset && find(warm_scene.bytes[..], ":)") < 0);
    cached_icons[smile_idx] = kgpui::Asset { .. };
    var missing_cached = kgpui::Scene { .. };
    missing_cached.label(kgpui::Rect { 0, 0, 200, 32 }, kgpui::Rect { 0, 0, 200, 32 }, kgpui::gray(255), "🙂");
    let _ = emoji::paint(missing_cached, cached_icons[..], desktop::Fonts { revision: 91, scale: 1, default_size: 16.0, .. });
    assert(find(missing_cached.bytes[..], "🙂") >= 0 && find(missing_cached.bytes[..], ":)") < 0);
    cached_icons[smile_idx] = kgpui::Asset { 71001, 1, 48, 48 };
    var restored_cached = kgpui::Scene { .. };
    restored_cached.label(kgpui::Rect { 0, 0, 200, 32 }, kgpui::Rect { 0, 0, 200, 32 }, kgpui::gray(255), "🙂");
    let _ = emoji::paint(restored_cached, cached_icons[..], desktop::Fonts { revision: 91, scale: 1, default_size: 16.0, .. });
    var restored_asset = false;
    for c in restored_cached.commands { match c.paint { Asset => { restored_asset = true; }, _ => {} } }
    assert(restored_asset && find(restored_cached.bytes[..], ":)") < 0);

    assert(attachments::is_audio_file("voice.M4A") && attachments::is_audio_file("clip.wav") &&
           attachments::is_audio_file("clip.mp3") && attachments::is_audio_file("clip.ogg") &&
           attachments::is_audio_file("clip.flac") && attachments::is_audio_file("clip.aac") &&
           attachments::is_audio_file("clip.opus"));
    assert(attachments::is_video_file("clip.MP4") && attachments::is_video_file("clip.mov") &&
           attachments::is_video_file("clip.mkv") && attachments::is_video_file("movie.webm") &&
           attachments::is_video_file("movie.avi") && attachments::is_video_file("movie.m4v"));
    assert(!attachments::is_playable_file("document.pdf") && !attachments::is_audio_file("clip.mp3.bak"));
    assert(!attachments::valid_name("bad/name") && !attachments::valid_name("bad\\name") &&
           !attachments::valid_name("bad?.mp3") && !attachments::valid_name("CON.txt") &&
           !attachments::valid_name("trailing."));
    var media_uri: u8[>..] = [];
    assert(window_frame::file_uri("/tmp/K Chat #1.mp3", media_uri));
    assert(starts_with(media_uri[..], "file:///tmp/K%20Chat%20%231.mp3") && media_uri[media_uri.len - 1] == 0);
    var cache_probe = chat_state::KChatState { .. };
    cache_probe.attachment_mid = "cache-mid";
    cache_probe.attachment_bytes.append("cached media");
    chat_state::remember_attachment(cache_probe);
    cache_probe.attachment_bytes.clear();
    assert(cache_probe.attachment_cache_mid[..] == "cache-mid" && cache_probe.attachment_cache_bytes[..] == "cached media");
    // A synchronous media save failure remains visible in the attachment
    // state instead of being reduced to a transient click with no diagnosis.
    attachments::set_sandbox_dir("/dev/null");
    var media_failure = chat_state::KChatState { .. };
    media_failure.attachment_mid = "media-failure";
    media_failure.attachment_name = "voice.mp3";
    media_failure.attachment_bytes.append("not a real codec stream");
    var media_field = kchat_ui::FLD_NONE;
    assert(kchat_ui::open_downloaded_media(media_failure, media_field) && media_failure.err_modal.len > 0);
    attachments::set_sandbox_dir("");

    // 3. Mention boundary edits: appending text at m.end or deleting trailing space invalidates mention.
    st.active_ch_type = 2;
    st.active_target = "grp_core";
    st.friends.push(api_client::UserItem { user_id: "bob", nickname: "Bob", display_name: "项目备注", .. });
    st.group_members.push(api_client::UserItem { user_id: "bob", nickname: "Bob", .. });
    chat_state::apply_friend_remarks_to_group(st);
    assert(st.group_members[0].display_name[..] == "项目备注");
    st.in_composer.clear();
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_COMPOSER, "@"));
    assert(kchat_ui::choose_mention(st));
    assert(st.in_composer[..] == "@项目备注 " && st.mentions.len == 1);
    composer::move_cursor(st, false, false, false);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_COMPOSER, "不是他"));
    assert(st.in_composer[..] == "@项目备注不是他 " && st.mentions.len == 0);

    st.in_composer.clear();
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_COMPOSER, "@"));
    assert(kchat_ui::choose_mention(st));
    assert(st.mentions.len == 1);
    assert(kchat_ui::handle_backspace(st, kchat_ui::FLD_COMPOSER));
    assert(st.in_composer[..] == "@项目备注" && st.mentions.len == 0);

    // 4. @所有人 followed by newline counts as mention_all.
    assert(chat_state::has_mention_token("请@所有人\n开会", "@所有人"));
    assert(!chat_state::has_mention_token("@所有人名", "@所有人"));

    // Keyboard navigation includes the @所有人 option before member rows.
    st.group_role = 1;
    st.in_composer.clear();
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_COMPOSER, "@"));
    assert(kchat_ui::move_mention(st, 1));
    assert(kchat_ui::move_mention(st, -1) && st.mention_cursor == 0);
    assert(kchat_ui::choose_mention(st) && st.in_composer[..] == "@所有人 ");

    // 5. Scroll position & reading_older survive conversation switch without premature unread clear.
    chat_state::seed_demo_state(st);
    st.conversations[0].unread_count = 3;
    chat_state::save_scroll(st, 280.0);
    chat_state::select_conversation(st, wsc, "grp_core", 2);
    chat_state::select_conversation(st, wsc, "bob", 1);
    assert(st.reading_older && st.read_pending && st.scroll_restore_pending && st.scroll_restore_y == 280.0);
    assert(st.conversations[0].unread_count == 3);

    // 6. Live incoming message during global search keeps lookup_hits & Enter target intact.
    st.in_search = "发版";
    st.lookup_term = "发版";
    st.lookup_hits.push(st.messages[2]);
    var live_msg = ws_client::WsEvent { kind: ws_client::EV_INCOMING_MSG, .. };
    live_msg.down_msg.target_id = "bob";
    live_msg.down_msg.sender_id = "bob";
    live_msg.down_msg.channel_type = 1;
    live_msg.down_msg.msg_id = "msg-live-search";
    chat_state::handle_ws_event(st, wsc, live_msg);
    assert(st.lookup_hits.len == 1 && st.lookup_dirty);
    assert(kchat_ui::first_chat_result(st) == kchat_ui::ACT_LOOKUP);

    // 7. Recalled message clears active reply/edit and draft reply_id.
    st.has_reply = true;
    st.reply_msg_id = "msg-demo-1";
    st.reply_preview = "preview";
    var recall_ev = ws_client::WsEvent { kind: ws_client::EV_MESSAGE_UPDATE, .. };
    recall_ev.down_msg.target_id = "bob";
    recall_ev.down_msg.sender_id = "bob";
    recall_ev.down_msg.channel_type = 1;
    recall_ev.down_msg.msg_id = "msg-demo-1";
    recall_ev.down_msg.msg_type = message::MSG_RECALL_INFO;
    chat_state::handle_ws_event(st, wsc, recall_ev);
    assert(!st.has_reply && st.reply_msg_id.len == 0);

    // 8. Non-composer backspace removes whole grapheme cluster.
    st.in_search = "a👨‍👩‍👧‍👦";
    assert(kchat_ui::handle_backspace(st, kchat_ui::FLD_SEARCH));
    assert(st.in_search[..] == "a");

    // 9. Empty focused search input IME anchor stays at left inset (not past placeholder) & preedit advances caret cluster.
    var ui = kgpui::Elements { .. };
    var tree = kgpui::Tree { .. };
    var state = kgpui::State { .. };
    let vp = kgpui::Rect { 0, 0, 2982, 2102 };
    st.in_search.clear();
    assert(kchat_ui::render_kchat(ui, tree, state, vp, st, kchat_ui::FLD_SEARCH, 2.0));
    let search_box = bounds_of(tree, 202);
    let anchor = kchat_ui::input_anchor(ui, tree, st, kchat_ui::FLD_SEARCH, 2.0);
    assert(anchor.x == search_box.x + 52.0);
    // Verify format_input_display never injects '|' into placeholder/value (zero focus jitter)
    var fmt_a: u8[>..] = [];
    var fmt_b: u8[>..] = [];
    kchat_ui::ui_motion.caret_on = true;
    kchat_ui::format_input_display("", "搜索", true, fmt_a);
    kchat_ui::ui_motion.caret_on = false;
    kchat_ui::format_input_display("", "搜索", true, fmt_b);
    assert(fmt_a[..] == "搜索" && fmt_b[..] == "搜索");
    kchat_ui::ui_motion.caret_on = true;
    kchat_ui::format_input_display("hello", "搜索", true, fmt_a);
    assert(fmt_a[..] == "hello");
    // Verify compact 60dp ActivityBar (120px @2x) and tightened macOS traffic-light placement inside it
    assert(bounds_of(tree, 100).w == 120.0);
    assert(window_frame::needs_startup_maximize(1120, 740, 800, 552));
    assert(window_frame::needs_startup_maximize(1120, 740, 1366, 720));
    assert(window_frame::needs_startup_maximize(1120, 740, 1024, 900));
    assert(!window_frame::needs_startup_maximize(1120, 740, 1120, 740));
    assert(!window_frame::needs_startup_maximize(1120, 740, 1920, 1032));
    assert(!window_frame::needs_startup_maximize(1120, 740, 0, 552));
    assert(!window_frame::needs_startup_maximize(-1, 740, 800, 552));
    assert(window_frame::use_macos_ime(false, true));
    assert(!window_frame::use_macos_ime(false, false));
    assert(!window_frame::use_macos_ime(true, true));
    assert(!window_frame::use_macos_ime(true, false));

    let tl0 = window_frame::traffic_button_x_pt(0, 14, 60);
    let tl1 = window_frame::traffic_button_x_pt(1, 14, 60);
    let tl2 = window_frame::traffic_button_x_pt(2, 14, 60);
    assert(tl0 == 6 && tl1 == 23 && tl2 == 40);
    assert(tl0 + 14 < tl1 && tl1 + 14 < tl2 && tl2 + 14 == 54 && tl2 + 14 < 60);
    let tl0_sm = window_frame::traffic_button_x_pt(0, 12, 60);
    let tl2_sm = window_frame::traffic_button_x_pt(2, 12, 60);
    assert(tl0_sm == 7 && tl2_sm + 12 == 53);
    st.in_composer = "你好";
    st.preedit = "shijie";
    st.preedit_start = 3;
    assert(kchat_ui::composer_caret_cluster(st) == 5);
    st.preedit.clear();

    // 10. Group drawer mute-members switch (50272) aligns horizontally with mute (50262) & pin (502620).
    chat_state::seed_demo_state(st);
    st.active_ch_type = 2;
    st.active_target = "grp_core";
    st.group_role = 1;
    st.inspector_open = true;
    assert(kchat_ui::render_kchat(ui, tree, state, vp, st, kchat_ui::FLD_COMPOSER, 2.0));
    assert(bounds_of(tree, 50272).x == bounds_of(tree, 50262).x);
    assert(bounds_of(tree, 52620).x == bounds_of(tree, 50262).x);
}

fn check_paragraph_cache() {
    kchat_ui::clear_paragraphs();
    assert(kchat_ui::paragraph_fits(511, 131064, 8, 65528, 8));
    assert(!kchat_ui::paragraph_fits(512, 0, 8, 0, 8));
    assert(!kchat_ui::paragraph_fits(1, 131065, 8, 0, 8));
    assert(!kchat_ui::paragraph_fits(1, 0, 8, 65529, 8));
    let label = "Line 1\r\n中文🙂 é";
    var offsets: i64[>..]                  = [];
    var metrics: kgpui::ClusterMetric[>..] = [];
    for frame in 4 {
        var ui = kgpui::Elements { .. };
        let root = ui.child(-1, kgpui::div(1).column(0));
        let text = if frame == 2 { "Line 2\r\n中文🙂 é" } else { label };
        let idx = ui.child(root, kgpui::div(2).whitespace_normal(), text, "accessible name");
        let _ = ui.child(root, kgpui::div(3).whitespace_normal(), "abc");
        let size: f32 = if frame == 3 { 18 } else { 14 };
        var lookups: kchat_ui::ParagraphLookup[>..] = [];
        kchat_ui::lookup_paragraphs(ui, size, 1, lookups);
        assert(lookups.len == 1 && (lookups[0].slot >= 0) == (frame == 1));
        assert(ui.measure_styled() { line, element => kgpui::Size { size * line.len, size } });
        kchat_ui::finish_paragraphs(ui, size, 1, lookups[..]);
        let row = ui.records[idx];
        let p = row.paragraph;
        assert(ui.bytes[row.text..row.name] == text && ui.bytes[row.name..row.end] == "accessible name");
        assert(p.count > 0 && p.height == size && row.element.content.height == size * 2);
        if frame == 0 {
            offsets.append(ui.offsets[p.start..p.start + p.count]);
            metrics.append(ui.metrics[p.start..p.start + p.count]);
        } else if frame == 1 {
            // An uncached sibling is measured first on a warm frame. Offsets must follow the moved range.
            assert(p.start == 3 && p.count == offsets.len);
            for j in p.count {
                let m = ui.metrics[p.start + j];
                assert(ui.offsets[p.start + j] == offsets[j]);
                assert(m.width == metrics[j].width && m.hard == metrics[j].hard && m.soft == metrics[j].soft);
            }
        }
    }
    kchat_ui::clear_paragraphs();
}

fn check_composer_files(drv: kgpui::TestDriver&, app: kgpui::App<i64>&, tree: kgpui::Tree&,
                         keymap: kgpui::Keymap&, contexts: kgpui::KeyContexts&, router: kgpui::KeyRouter&,
                         elements: kgpui::Elements&, st: chat_state::KChatState&, wsc: ws_client::WsClient&, active_field: i32&) {
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 247) == kchat_ui::ACT_ATTACH);
    st.modal = chat_state::MODAL_ATTACHMENT;
    assert(chat_state::browse_files(st, "assets"));
    active_field = kchat_ui::FLD_PICKER;
    assert(kchat_ui::handle_text_input(st, active_field, "flat-128.png"));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    for i in st.file_entries.len {
        if st.file_entries[i].name[..] == "kchat-flat-128.png" {
            let choose = click_node(drv, app, tree, keymap, contexts, router, elements, 36000000 + i);
            assert(choose == kchat_ui::ACT_LOCAL_FILE + i);
            assert(kchat_ui::handle_action(st, wsc, active_field, choose));
            break;
        }
    }
    assert(st.modal == chat_state::MODAL_NONE && active_field == kchat_ui::FLD_COMPOSER);
    assert(st.attachment_bytes.len == 0 && chat_state::draft_attachment_count(st) == 1);
    assert(chat_state::draft_attachment_thumbnail(st, 0).len > 4 && st.in_composer.len == 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let send = click_node(drv, app, tree, keymap, contexts, router, elements, 242);
    assert(send == kchat_ui::ACT_SEND_MSG && !wsc.connected);
    assert(kchat_ui::handle_action(st, wsc, active_field, send));
    assert(chat_state::draft_attachment_count(st) == 1 && !chat_state::draft_attachment_busy(st));
    st.toast_text.clear();
    assert(kchat_ui::handle_text_input(st, active_field, "请看"));
    let image = embed_file("assets/kchat-flat-128.png");
    var search: i32 = kchat_ui::FLD_SEARCH;
    assert(!kchat_ui::paste_image_bytes(st, search, image));
    assert(!kchat_ui::paste_image_bytes(st, active_field, ""));
    assert(kchat_ui::paste_image_bytes(st, active_field, image));
    assert(chat_state::stage_file_path(st, "./README.md") && kchat_ui::queue_composer_attachment(st, active_field));
    assert(kchat_ui::handle_text_input(st, active_field, "附件"));
    assert(chat_state::draft_attachment_count(st) == 3 && st.in_composer[..] == "请看附件");
    assert(st.modal == chat_state::MODAL_NONE && !st.async_att_send_pending);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    kchat_ui::request_exit(st,false);
    assert(st.confirm_exit && !st.quit_requested);
    assert(kchat_ui::render_kchat(elements,tree,drv.state,drv.viewport,st,active_field));
    let cancel_exit = click_node(drv,app,tree,keymap,contexts,router,elements,81275);
    assert(cancel_exit == kchat_ui::ACT_EXIT_CANCEL);
    assert(!kchat_ui::handle_action(st,wsc,active_field,kchat_ui::ACT_SEND_MSG));
    assert(kchat_ui::handle_action(st,wsc,active_field,cancel_exit));
    assert(!st.confirm_exit && !st.quit_requested && st.draft_attachments.len == 3);
    kchat_ui::request_exit(st,true);
    assert(st.confirm_exit && !st.update_restart_pending);
    assert(kchat_ui::render_kchat(elements,tree,drv.state,drv.viewport,st,active_field));
    let restart = click_node(drv,app,tree,keymap,contexts,router,elements,81276);
    assert(restart == kchat_ui::ACT_EXIT_CONFIRM);
    assert(kchat_ui::handle_action(st,wsc,active_field,restart));
    assert(!st.confirm_exit && !st.quit_requested && st.update_restart_pending);
    st.update_restart_pending = false;
    assert(kchat_ui::render_kchat(elements,tree,drv.state,drv.viewport,st,active_field));
    let strip = bounds_of(tree, 2470);
    let draft = bounds_of(tree, 244);
    assert(strip.h >= 48 && draft.h >= 20 && strip.y + strip.h <= draft.y);
    assert(bounds_of(tree, kchat_ui::DRAFT_FILE_PREVIEW + 1).w == 36);
    st.draft_attachments[0].sending = true;
    assert(!kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_REMOVE_DRAFT_FILE));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    for rec in elements.records {
        assert(rec.element.id != kchat_ui::DRAFT_FILE_REMOVE);
        if rec.element.id == 242 { assert(rec.element.action != kchat_ui::ACT_SEND_MSG); }
    }
    st.draft_attachments[0].sending = false;
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let drop_image = click_node(drv, app, tree, keymap, contexts, router, elements, kchat_ui::DRAFT_FILE_REMOVE + 1);
    assert(drop_image == kchat_ui::ACT_REMOVE_DRAFT_FILE + 1 && kchat_ui::handle_action(st, wsc, active_field, drop_image));
    assert(chat_state::draft_attachment_count(st) == 2 && st.draft_attachments[1].name[..] == "README.md");
    assert(st.in_composer[..] == "请看附件" && active_field == kchat_ui::FLD_COMPOSER);
    for i in 2 {
        assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
        let clear_file = click_node(drv, app, tree, keymap, contexts, router, elements, kchat_ui::DRAFT_FILE_REMOVE);
        assert(kchat_ui::handle_action(st, wsc, active_field, clear_file));
    }
    assert(st.draft_attachments.len == 0 && st.in_composer[..] == "请看附件");
    st.in_composer.clear();
    chat_state::reset_cursor(st);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
}

fn check_desktop_draft_accounts() {
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-draft-scope-",dir));
    defer { let _ = os::remove_dir_all(dir[..]); };
    var st = chat_state::KChatState { .. };
    var writer = draft_writer::Writer { .. };
    var saved = preferences::SavedDrafts { .. };
    saved.drafts.push(preferences::DraftEntry {target:"peer",text:"unowned",..});
    assert(preferences::save_drafts(dir[..],saved));
    assert(!desktop_drafts::open_account(st,writer,dir[..]));
    st.session = chat_state::Session {active:true,server_url:"https://one.test/",org_id:"100001",app_key:"app",user_id:"A",..};
    let a = preferences::account_draft_dir(dir[..],"https://one.test","","app","A");
    saved.drafts[0].text = "A only";
    assert(preferences::save_drafts(a[..],saved));
    st.demo = true;
    assert(!desktop_drafts::open_account(st,writer,dir[..]));
    st.demo = false;
    assert(desktop_drafts::open_account(st,writer,dir[..]));
    assert(!desktop_drafts::open_account(st,writer,dir[..]));
    assert(writer.dir[..] == a[..] && st.drafts.len == 1 && st.drafts[0].text[..] == "A only");
    st.in_composer.append("active");
    st.outbox.push(preferences::OutboxEntry { .. });
    st.draft_attachments.push(chat_state::DraftAttachment { .. });
    st.zh = false;
    let en = kchat_ui::logout_warning(st);
    assert(find(en[..],"pending texts (1), drafts (2) and unsent attachments (1)") >= 0);
    st.zh = true;
    let zh = kchat_ui::logout_warning(st);
    assert(find(zh[..],"本机的 1 条待发文本、2 条草稿和 1 项待发附件") >= 0);
    st.has_active_conv = true;
    st.active_target = "group";
    st.active_ch_type = 2;
    st.has_reply = true;
    st.reply_msg_id = "previous";
    st.reply_preview = "preview";
    st.draft_cursor = 2;
    st.draft_anchor = 1;
    st.mentions.push(chat_state::Mention { group_id: "group", user_id: "member", .. });
    st.preedit.append("候选");
    st.draft_tr_open = true;
    st.draft_tr_pending = true;
    st.draft_tr_text.append("translated");
    st.saved_faces.push(7);
    st.recent_faces.push(8);
    var field = kchat_ui::FLD_NONE;
    var wsc = ws_client::WsClient { .. };
    assert(kchat_ui::handle_action(st,wsc,field,kchat_ui::ACT_CLEAR_CACHE));
    assert(st.confirm_clear_cache && desktop_drafts::count(st) == 2 && st.in_composer[..] == "active");
    assert(kchat_ui::handle_action(st,wsc,field,kchat_ui::ACT_CLEAR_CACHE));
    assert(!st.confirm_clear_cache && desktop_drafts::count(st) == 0 && st.drafts_dirty);
    assert(st.in_composer.len == 0 && st.preedit.len == 0 && st.mentions.len == 0);
    assert(st.reply_msg_id.len == 0 && st.reply_preview.len == 0 && !st.has_reply);
    assert(st.draft_anchor == -1 && st.draft_cursor == -1);
    assert(!st.draft_tr_open && !st.draft_tr_pending && st.draft_tr_text.len == 0);
    assert(st.outbox.len == 1 && st.draft_attachments.len == 1 && st.recent_faces.len == 0 && st.saved_faces.len == 1);
    var cleared = preferences::SavedDrafts { .. };
    chat_state::export_drafts(st, cleared);
    assert(cleared.drafts.len == 0 && cleared.mentions.len == 0 && cleared.saved_faces.len == 1);
    assert(draft_writer::submit(writer,cleared) && draft_writer::stop(writer));
    assert(preferences::load_drafts(a[..],saved) && saved.drafts.len == 0 && saved.saved_faces.len == 1);
    assert(desktop_drafts::open_account(st,writer,dir[..]) && st.in_composer.len == 0);
    saved.drafts.push(preferences::DraftEntry {target:"peer",text:"new draft",..});
    // An older queued write cannot resurrect cleared drafts after logout.
    assert(draft_writer::submit(writer,saved) && draft_writer::poll(writer) && writer.busy);
    assert(desktop_drafts::clear_on_logout(writer) && writer.dir.len == 0);
    assert(preferences::load_drafts(a[..],saved) && saved.drafts.len == 0);
    st.drafts.clear();
    st.session.user_id = "B";
    assert(desktop_drafts::open_account(st,writer,dir[..]));
    assert(writer.dir[..] != a[..] && st.drafts.len == 0);
    assert(draft_writer::stop(writer));
    assert(preferences::load_drafts(dir[..],saved) && saved.drafts.len == 1 && saved.drafts[0].text[..] == "unowned");
}

fn check_settings_delivery() {
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.session.server_url = "https://settings-test.invalid";
    st.session.app_key = "settings-test";
    st.session.authorization = "test-account";
    st.async_settings_pull_pending = true;
    var worker = async_net::Worker { .. };
    worker.auth_seq = 7;
    // A stopped or saturated queue must not discard work.
    settings_delivery::pump(st,worker,100);
    assert(st.async_settings_pull_pending && st.settings_request.seq == 0 && st.settings_request.retry_ms == 1100);
    worker.started = true;
    worker.req_ch = channel::open<async_net::NetReq>(8);
    defer {
        channel::close<async_net::NetReq>(worker.req_ch);
        channel::release<async_net::NetReq>(worker.req_ch);
    };
    settings_delivery::pump(st,worker,1099);
    assert(worker.settings_seq == 0);
    settings_delivery::pump(st,worker,1100);
    assert(worker.settings_seq == 1 && st.settings_request.seq == 1);
    var response = async_net::NetResp { kind:async_net::RESP_SETTINGS_PULL,seq:1,ok:true,done:true,.. };
    response.auth_seq = 6;
    response.text.append("{\"data\":{\"settings\":{\"notify_sound\":false}}}");
    assert(!settings_delivery::receive(st,worker,response,1101));
    assert(st.notify_sound && st.settings_request.seq == 1);
    response.auth_seq = 7;
    st.settings_sync_dirty = true;
    assert(!settings_delivery::receive(st,worker,response,1102));
    assert(st.notify_sound && st.settings_sync_dirty);
    settings_delivery::pump(st,worker,1103);
    assert(worker.settings_seq == 2 && st.settings_request.push && st.settings_sync_dirty);
    response.kind = async_net::RESP_SYNC_SETTINGS;
    response.seq = 2;
    response.ok = false;
    assert(!settings_delivery::receive(st,worker,response,1104));
    assert(st.settings_sync_dirty && st.settings_request.retry_ms == 2104);
    settings_delivery::pump(st,worker,2104);
    assert(worker.settings_seq == 3 && st.settings_sync_dirty);
    response.ok = true;
    assert(!settings_delivery::receive(st,worker,response,2105));
    assert(st.settings_request.seq == 3 && st.settings_sync_dirty);
    response.seq = 3;
    st.notify_dnd = true;
    assert(!settings_delivery::receive(st,worker,response,2106));
    assert(st.settings_sync_dirty);
    settings_delivery::pump(st,worker,2107);
    assert(worker.settings_seq == 4 && st.settings_sync_dirty);
    response.seq = 4;
    assert(!settings_delivery::receive(st,worker,response,2108));
    assert(!st.settings_sync_dirty && st.settings_request.seq == 0);
    st.async_settings_pull_pending = true;
    settings_delivery::pump(st,worker,2109);
    response.kind = async_net::RESP_SETTINGS_PULL;
    response.seq = 5;
    assert(settings_delivery::receive(st,worker,response,2110));
    assert(!st.notify_sound && !st.async_settings_pull_pending);
    st.settings_sync_dirty = true;
    settings_delivery::pump(st,worker,2111);
    settings_delivery::pump(st,worker,22111);
    assert(st.settings_sync_dirty && st.settings_request.seq == 0 && st.settings_request.retry_ms == 23111);
    var ws = ws_client::WsClient { .. };
    chat_state::logout_local(st,ws);
    assert(!st.settings_sync_dirty && !st.async_settings_pull_pending && st.settings_request.retry_ms == 0);
}

fn test_conversation_preview() {
    let raw = " \n开始\r\n\tEnglish\x0b\x0c👩‍💻\xc2\x85第二行\xe2\x80\xa8再见\xe2\x80\xa9 end   ";
    let expected = "开始 English 👩‍💻 第二行 再见 end";
    var flat: u8[>..] = [];
    message::single_line_preview(raw,flat,raw.len);
    assert(flat[..] == expected && kgpui::label_rows(flat[..]) == 1);
    message::single_line_preview("A 😊",flat,5);
    assert(flat[..] == "A");
    let long = "A very long preview that overflows even a wide sidebar without hard line breaks and must end in a single ellipsis";
    let face,ok = kgpui::truetype(embed_file("assets/fonts/FiraCode-Regular.ttf"),0);
    assert(ok);
    var faces: kgpui::TrueTypeFace[>..] = [];
    for i in 4 {
        let rtl = i == 2;
        let tagged = i == 1 || rtl;
        let body = if i == 3 { long } else { expected };
        if i == 3 { faces.push(face); }
        var st = chat_state::KChatState { zh:false, rtl:rtl, compact_density:i == 1, sidebar_width:240, demo:true, .. };
        st.session.active = true;
        var c = chat_state::ConversationItem { target_id:"one", title:"A very long title which must fit",
            sort_time:ws_client::now_ms(), unread_count:123, mentioned:i == 1, undisturb:tagged, .. };
        chat_state::set256(c.preview,if i == 3 { long } else { raw });
        st.conversations.push(c);
        if rtl {
            var draft = chat_state::Draft { target:"one", .. };
            draft.text.append(raw);
            st.drafts.push(draft);
        }
        var ui = kgpui::Elements { .. };
        var state = kgpui::State { .. };
        var tree = kgpui::Tree { .. };
        let dpi: f32 = if i == 1 { 2 } else { 1 };
        assert(kchat_ui::render_kchat(ui,tree,state,kgpui::Rect { 0,0,900*dpi,720*dpi },st,0,dpi,faces[..]));
        let row = bounds_of(tree,1000000000);
        let title = bounds_of(tree,1000000004);
        let stamp = bounds_of(tree,1000000005);
        let badge = bounds_of(tree,1000000006);
        let preview = bounds_of(tree,1000000007);
        assert(preview.h == 18*dpi && preview.y >= stamp.y + stamp.h && preview.y + preview.h <= row.y + row.h);
        assert(separate_columns(title,stamp) && separate_columns(title,badge));
        var scene = kgpui::Scene { .. };
        assert(ui.paint_elements(tree,state,scene));
        var rendered = 0;
        for cmd in scene.commands {
            match cmd.paint {
                Text t => {
                    if scene.bytes[t.start..t.start+t.length] != body { continue; }
                    rendered += 1;
                    assert(t.ellipsis && cmd.rect.w > 0 && cmd.rect.h == preview.h);
                    assert(cmd.clip.x >= preview.x && cmd.clip.x + cmd.clip.w <= preview.x + preview.w);
                    if tagged {
                        assert(separate_columns(cmd.clip,bounds_of(tree,1550000000)));
                        assert(separate_columns(cmd.clip,bounds_of(tree,1000000009)));
                    }
                    if i == 3 {
                        var layout = kgpui::LabelLayout { .. };
                        assert(layout.layout_weighted(faces[..],body,t.size,t.weight,cmd.rect.w,kgpui::Direction.Ltr));
                        assert(layout.truncated && layout.width <= cmd.rect.w + 0.01);
                    }
                },
                _ => {},
            }
        }
        assert(rendered == 1 && st.conversations[0].preview[..] == c.preview[..]);
        if rtl { assert(st.drafts[0].text[..] == raw); }
    }
}

fn separate_columns(a: kgpui::Rect, b: kgpui::Rect) -> bool {
    return a.x+a.w <= b.x || b.x+b.w <= a.x;
}

fn test_label_bounds() {
    var area: i32[4] = [0; 4];
    assert(window_frame::candidate_rect(kgpui::Rect { 788.4, 355.5, 1, 31.2 }, 0.5, 0.5, area));
    assert(area[0] == 394 && area[1] == 177 && area[2] == 1 && area[3] == 15);
    assert(window_frame::candidate_rect(kgpui::Rect { -5.5, 0, 0, 0.2 }, 1, 1, area));
    assert(area[0] == -5 && area[2] == 1 && area[3] == 1);
    assert(!window_frame::candidate_rect(kgpui::Rect { 0, 0, 1, 0 }, 1, 1, area));
    assert(!window_frame::candidate_rect(kgpui::Rect { 1073741824, 1, 1, 2 }, 2, 1, area));
    assert(kchat_ui::measure_size_key(26.0, 2) == 3328);
    assert(kchat_ui::measure_size_key(13.125, 1) == 840);
    assert(label_bounds::valid_span(1, 3, 4));
    assert(label_bounds::valid_span(4, 0, 4));
    assert(!label_bounds::valid_span(-1, 2, 4));
    assert(!label_bounds::valid_span(0, -1, 4));
    assert(!label_bounds::valid_span(2, 9223372036854775807, 4));
    let font, ok = kgpui::truetype(embed_file("assets/fonts/FiraCode-Regular.ttf"), 0);
    assert(ok);
    var faces: kgpui::TrueTypeFace[>..] = [];
    faces.push(font);
    let fonts = desktop::Fonts { faces: faces[..], revision: 1, scale: 2,
                                 default_size: 14.0, mono_faces: faces[..] };
    var scene = kgpui::Scene { .. };
    scene.bytes.append("a lengthy message");
    let clip = kgpui::Rect { 0, 0, 320, 60 };
    let rect = kgpui::Rect { 100, 10, 20, 32 };
    for i in 4 {
        let paint = kgpui::Paint.Text { 0, scene.bytes.len, 14.0, i == 0, i == 3, false, 400, i == 2, true };
        scene.commands.push(kgpui::Command { clip, rect, kgpui::gray(255), paint, 1.0 });
    }
    label_bounds::prepare(scene, fonts);
    let width = scene.commands[0].rect.w;
    assert(width > rect.w);
    for i in 3 {
        let c = scene.commands[i];
        assert(c.rect.w == width && c.clip.x == rect.x && c.clip.w == rect.w);
        assert(c.clip.y == rect.y && c.clip.h == rect.h);
        let anchor = if i == 0 { c.rect.x } else if i == 1 { c.rect.x + width / 2 } else { c.rect.x + width };
        let expected: f32 = if i == 0 { 100.0 } else if i == 1 { 110.0 } else { 120.0 };
        assert(anchor >= expected - 0.001 && anchor <= expected + 0.001);
        match c.paint {
            Text t => { assert(t.ellipsis && t.length == scene.bytes.len && t.mono); },
            _ => { assert(false); },
        }
    }
    label_bounds::prepare(scene, fonts);
    assert(scene.commands[0].rect.w == width);
    assert(scene.commands[3].rect.w == rect.w && scene.commands[3].clip.w == clip.w);
}

fn main() {
    if arg_count() == 2 { var mode: u8[>..] = []; arg(1,mode); if mode[..] == "--bombadil-voice" { voice_behavior(); return; } }
    test_conversation_preview();
    test_label_bounds();
    assert(kchat_ui::grouped_time(0, 179999));
    assert(!kchat_ui::grouped_time(0, 180000));
    assert(!kchat_ui::grouped_time(10, 9));
    assert(!kchat_ui::grouped_time(57599999, 57600000));
    var first = chat_state::ChatMessage { sender_id: "a", msg_time: 1, .. };
    var second = chat_state::ChatMessage { sender_id: "a", msg_time: 2, .. };
    assert(kchat_ui::joins_previous(first, second));
    second.is_recalled = true;
    assert(!kchat_ui::joins_previous(first, second));
    second.is_recalled = false;
    second.msg_type = message::MSG_SYS;
    assert(!kchat_ui::joins_previous(first, second));
    assert(host_platform::is_macos_name("darwin") && host_platform::is_macos_name("macos"));
    assert(!host_platform::is_macos_name("linux") && !host_platform::is_macos_name("windows"));
    check_desktop_regressions();
    check_paragraph_cache();
    check_chat_lookup();
    check_group_directory();
    check_composer_edits();
    check_voice_note();
    check_voice_transcript_edits();
    test_recording_controls();
    check_history_navigation();
    check_photo_data();
    test_files();
    outbox_test::run();
    check_chat_recovery();
    check_desktop_draft_accounts();
    check_settings_delivery();
    var label: u8[>..] = [];
    kchat_ui::avatar_label("小蓝", label);
    assert(label[..] == "小蓝");
    kchat_ui::avatar_label("小紫", label);
    assert(label[..] == "小紫");
    kchat_ui::avatar_label("Ada Lovelace", label);
    assert(label[..] == "AL");
    var app = kgpui::App<i64> { .. };
    var tree = kgpui::Tree { .. };
    var keymap = kgpui::Keymap { .. };
    var contexts = kgpui::KeyContexts { .. };
    var router = kgpui::KeyRouter { .. };
    var drv = kgpui::TestDriver { .. };
    var elements = kgpui::Elements { .. };
    assert(drv.open_test_driver(app, 1120, 740, 1));

    var st = chat_state::KChatState { .. };
    var wsc = ws_client::WsClient { .. };
    var active_field: i32 = kchat_ui::FLD_NONE;

    assert(st.in_server[..] == "https://212.74.39.37" && st.in_server[..] == chat_state::DEFAULT_SERVER_URL);
    chat_state::apply_saved_gateway(st, "http://169.40.32.237:9000/custom");
    assert(st.in_server[..] == "http://169.40.32.237:9000/custom");
    chat_state::apply_saved_gateway(st, chat_state::LEGACY_HTTP_SERVER_URL);
    assert(st.in_server[..] == chat_state::DEFAULT_SERVER_URL);
    chat_state::apply_saved_gateway(st, chat_state::PREVIOUS_SERVER_URL);
    assert(st.in_server[..] == chat_state::DEFAULT_SERVER_URL);
    chat_state::apply_saved_gateway(st, "http://212.74.39.37:8080");
    assert(st.in_server[..] == "http://212.74.39.37:8080");
    assert(!chat_state::is_legacy_http_gateway("http://212.74.39.37:9000/custom"));
    assert(chat_state::is_legacy_http_gateway("http://212.74.39.37:9000/"));
    chat_state::apply_saved_gateway(st, "http://212.74.39.37:9000");
    assert(st.in_server[..] == chat_state::DEFAULT_SERVER_URL);
    chat_state::apply_saved_gateway(st, "http://212.74.39.37:80");
    assert(st.in_server[..] == chat_state::DEFAULT_SERVER_URL);
    var ws_name: u8[>..] = [];
    var ws_port: i32     = 0;
    var ws_tls = false;
    ws_client::parse_endpoint(st.in_server[..], ws_name, ws_port, ws_tls);
    assert(ws_name[..] == "212.74.39.37" && ws_port == 443 && ws_tls);
    ws_client::parse_endpoint("wss://chat.example/kchat/ws", ws_name, ws_port, ws_tls);
    assert(ws_name[..] == "chat.example" && ws_port == 443 && ws_tls);
    ws_client::parse_endpoint("wss://chat.example:8443/kchat/ws", ws_name, ws_port, ws_tls);
    assert(ws_name[..] == "chat.example" && ws_port == 8443 && ws_tls);
    ws_client::parse_endpoint("ws://chat.example/kchat/ws", ws_name, ws_port, ws_tls);
    assert(ws_name[..] == "chat.example" && ws_port == 80 && !ws_tls);
    ws_client::parse_host_port(chat_state::DEV_SERVER_URL, ws_name, ws_port);
    assert(ws_name[..] == "127.0.0.1" && ws_port == 9000);
    ws_client::parse_host_port("212.74.39.37:80", ws_name, ws_port);
    assert(ws_name[..] == "212.74.39.37" && ws_port == 80);
    var resolved_ws: u8[>..] = [];
    chat_state::resolve_ws_target("https://212.74.39.37", "212.74.39.37:80", true, resolved_ws);
    assert(resolved_ws[..] == "wss://212.74.39.37");
    chat_state::resolve_ws_target("https://212.74.39.37", "212.74.39.37:80", false, resolved_ws);
    assert(resolved_ws[..] == "212.74.39.37:80");
    chat_state::resolve_ws_target("https://212.74.39.37", "https://212.74.39.37", false, resolved_ws);
    assert(resolved_ws[..] == "ws://212.74.39.37:80");

    // 1) Minimalist KChat Wallet-only Auth screen: centered Logo (id=7) + primary CTA (id=39)
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    // Verify legacy password/account/register/bloat nodes are absent
    for n in tree.nodes {
        assert(n.id != 13 && n.id != 14 && n.id != 31 && n.id != 34 && n.id != 38 && n.id != 81 && n.id != 85 && n.id != 201 && n.id != 311);
    }
    assert(st.qr_login_tab && bounds_of(tree, 81301).h > 0 && bounds_of(tree, 81320).h > 0);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 81302) == kchat_ui::ACT_WALLET_TAB);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_WALLET_TAB));
    assert(!st.qr_login_tab);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let logo_b = bounds_of(tree, 7);
    let tag_b = bounds_of(tree, 10);
    let cta_b = bounds_of(tree, 39);
    let lang_b = bounds_of(tree, 16);
    let auth_set_b = bounds_of(tree, 17);
    assert(logo_b.w == 84 && logo_b.h == 84 && tag_b.h == 24 && cta_b.w == 248 && cta_b.h == 46);
    assert(logo_b.y < tag_b.y && tag_b.y < cta_b.y);
    assert(lang_b.x > 840 && lang_b.y < 40 && lang_b.w >= 80 && lang_b.h == 32);
    assert(auth_set_b.x > lang_b.x + lang_b.w && auth_set_b.y < 40 && auth_set_b.w == 32 && auth_set_b.h == 32);
    // Server settings have one editable address, including keyboard navigation.
    let set_act = click_node(drv, app, tree, keymap, contexts, router, elements, 17);
    assert(set_act == kchat_ui::ACT_TOGGLE_SRV_CFG);
    assert(kchat_ui::handle_action(st, wsc, active_field, set_act));
    assert(st.show_server_cfg && active_field == kchat_ui::FLD_SERVER);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let srv_panel_b = bounds_of(tree, 401);
    assert(srv_panel_b.x > 700 && srv_panel_b.y >= 50 && srv_panel_b.w == 360);
    assert(bounds_of(tree,406).w > 0 && kchat_ui::next_auth_field(st,active_field) == kchat_ui::FLD_SERVER);
    for n in tree.nodes { assert(n.id != 4069 && n.id != 407 && n.id != 408 && n.id != 4082); }
    assert(!kchat_ui::handle_action(st,wsc,active_field,kchat_ui::ACT_FIELD_BASE + 2));
    assert(active_field == kchat_ui::FLD_SERVER);
    st.in_org.clear();
    // Clear, enter invalid URL -> save keeps popover open with error
    let clr_act = click_node(drv, app, tree, keymap, contexts, router, elements, 4061);
    assert(clr_act == kchat_ui::ACT_SRV_CLEAR);
    assert(kchat_ui::handle_action(st, wsc, active_field, clr_act));
    assert(st.in_server.len == 0 && active_field == kchat_ui::FLD_SERVER);
    assert(kchat_ui::handle_text_input(st, active_field, "not-a-url"));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let save_bad = click_node(drv, app, tree, keymap, contexts, router, elements, 413);
    assert(save_bad == kchat_ui::ACT_AUTH_SAVE_SRV);
    assert(kchat_ui::handle_action(st, wsc, active_field, save_bad));
    assert(st.show_server_cfg && st.err_server.len > 0);
    // Enter valid custom API URL with trailing slash -> save normalizes, closes popover, triggers health check
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SRV_CLEAR));
    assert(kchat_ui::handle_text_input(st, active_field, "https://api.kchat.test:9443/"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_AUTH_SAVE_SRV));
    assert(!st.show_server_cfg && active_field == kchat_ui::FLD_NONE && st.err_server.len == 0);
    assert(st.in_server[..] == "https://api.kchat.test:9443" && st.health_check_pending);
    assert(chat_state::login_route(st) == chat_state::DEFAULT_ROUTE);
    chat_state::set64(st.in_org,chat_state::DEFAULT_ROUTE);
    chat_state::set256(st.in_server, "http://127.0.0.1:9000");
    st.health_check_pending = false;
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    // Top-right language dropdown toggles EN <-> فارسی <-> 中文, closes on select, and marks manual override
    let lang_btn = click_node(drv, app, tree, keymap, contexts, router, elements, 16);
    assert(lang_btn == kchat_ui::ACT_TOGGLE_LANG_MENU);
    assert(kchat_ui::handle_action(st, wsc, active_field, lang_btn) && st.show_lang_menu && !st.show_server_cfg);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let lang_menu_b = bounds_of(tree, 4020);
    assert(lang_menu_b.w == 156 && lang_menu_b.y >= 50);
    let en_act = click_node(drv, app, tree, keymap, contexts, router, elements, 162);
    assert(en_act == kchat_ui::ACT_LANG_EN);
    assert(kchat_ui::handle_action(st, wsc, active_field, en_act));
    assert(!st.zh && st.lang == message::LANG_EN && !st.rtl && st.lang_manual && !st.show_lang_menu);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_LANG_MENU) && st.show_lang_menu);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let fa_act = click_node(drv, app, tree, keymap, contexts, router, elements, 163);
    assert(fa_act == kchat_ui::ACT_LANG_FA);
    assert(kchat_ui::handle_action(st, wsc, active_field, fa_act));
    assert(!st.zh && st.lang == message::LANG_FA && st.rtl && st.lang_manual && !st.show_lang_menu);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_LANG_MENU) && st.show_lang_menu);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let zh_act = click_node(drv, app, tree, keymap, contexts, router, elements, 161);
    assert(zh_act == kchat_ui::ACT_LANG_ZH);
    assert(kchat_ui::handle_action(st, wsc, active_field, zh_act));
    assert(st.zh && st.lang == message::LANG_ZH && !st.rtl && st.lang_manual && !st.show_lang_menu);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // Invalid server URL fails validation cleanly when clicking Connect KChat Wallet
    st.in_server.clear();
    st.in_server.append("ftp://invalid");
    let submit_act = click_node(drv, app, tree, keymap, contexts, router, elements, 39);
    assert(submit_act == kchat_ui::ACT_AUTH_SUBMIT);
    assert(kchat_ui::handle_action(st, wsc, active_field, submit_act));
    assert(st.err_server.len > 0 && !st.wallet_pending);
    st.in_server.clear();
    st.in_server.append("http://127.0.0.1:9000");
    assert(chat_state::validate_auth_form(st));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_AUTH_SAVE_SRV));
    assert(!st.show_server_cfg);

    // Pending KChat Wallet state shows waiting text + copy/cancel actions and cancels cleanly
    st.wallet_pending = true;
    chat_state::set512(st.wallet_connect_url, "http://127.0.0.1:9000/kchat/v1/auth/wallet/connect?id=testcid");
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(bounds_of(tree, 281).h > 0);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 285) == kchat_ui::ACT_WALLET_COPY_URL);
    let cancel_act = click_node(drv, app, tree, keymap, contexts, router, elements, 286);
    assert(cancel_act == kchat_ui::ACT_WALLET_CANCEL);
    assert(kchat_ui::handle_action(st, wsc, active_field, cancel_act));
    assert(!st.wallet_pending && st.wallet_connect_url.len == 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    st.async_net_enabled = true;
    st.in_server.clear();
    st.in_server.append("https://native-test.invalid");
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_AUTH_SUBMIT));
    assert(st.device_form && st.device_setup && !st.wallet_pending);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(bounds_of(tree, 81240).h > 0 && bounds_of(tree, 81241).h > 0);
    st.in_password.append("test-only-secret");
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_AUTH_SUBMIT));
    assert(!st.wallet_pending && st.auth_error.len > 0);
    st.in_confirm.append("test-only-secret");
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_AUTH_SUBMIT));
    assert(st.wallet_pending && st.auth_start_pending && !st.wallet_launch_pending);
    chat_state::apply_device_result(st, true, "kchat", "", "testcid", "secret", "", "0x1111111111111111111111111111111111111111", false, "desktop");
    assert(!st.wallet_launch_pending && st.wallet_connect_url.len == 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_WALLET_CANCEL));
    assert(!st.device_form && st.in_password.len == 0 && st.in_confirm.len == 0);
    {
        var original: u8[>..] = [];
        var restored: u8[>..] = [];
        assert(create_temp_dir("kchat-restore-source-",original));
        assert(create_temp_dir("kchat-restore-dest-",restored));
        defer {
            preferences::set_override_dir("");
            let _ = os::remove_dir_all(original[..]);
            let _ = os::remove_dir_all(restored[..]);
        };
        preferences::set_override_dir(original[..]);
        var scope: u8[>..] = [];
        device_vault::scope_id(st.in_server[..],st.in_org[..],"desktop",scope);
        var key: u8[>..] = [];
        defer secure_zero(key[..]);
        assert(device_vault::load_key(original[..],scope[..],"restore-test",true,key));
        var saved: u8[>..] = [];
        assert(wallet_backup::export_desktop(st,original[..],saved));
        assert(kchat_ui::handle_action(st,wsc,active_field,kchat_ui::ACT_WALLET_RESTORE));
        assert(!st.restoring_wallet && st.auth_error.len > 0);
        preferences::set_override_dir(restored[..]);
        assert(kchat_ui::render_kchat(elements,tree,drv.state,drv.viewport,st,active_field));
        let restore = click_node(drv,app,tree,keymap,contexts,router,elements,81252);
        assert(restore == kchat_ui::ACT_WALLET_RESTORE);
        assert(kchat_ui::handle_action(st,wsc,active_field,restore));
        assert(st.restoring_wallet && active_field == kchat_ui::FLD_BACKUP_PATH);
        assert(kchat_ui::render_kchat(elements,tree,drv.state,drv.viewport,st,active_field));
        assert(bounds_of(tree,81262).h > 0 && bounds_of(tree,81240).h > 0);
        assert(kchat_ui::handle_text_input(st,active_field,saved[..]));
        assert(kchat_ui::handle_action(st,wsc,active_field,kchat_ui::ACT_AUTH_SUBMIT));
        assert(!st.wallet_import_requested && active_field == kchat_ui::FLD_PASSWORD);
        assert(kchat_ui::handle_text_input(st,active_field,"restore-test"));
        assert(kchat_ui::handle_action(st,wsc,active_field,kchat_ui::ACT_AUTH_SUBMIT));
        assert(st.wallet_import_requested && !st.auth_start_pending);
        var worker = async_net::Worker { .. };
        async_net::start(worker,restored[..]);
        defer async_net::stop(worker);
        assert(wallet_backup::start_restore(st,worker));
        assert(st.wallet_import_seq > 0 && st.in_password.len == 0 && !st.wallet_pending);
        assert(!kchat_ui::handle_action(st,wsc,active_field,kchat_ui::ACT_AUTH_SUBMIT));
        var reply = async_net::NetResp { kind:async_net::RESP_WALLET_IMPORT,seq:99,ok:true,done:true,.. };
        assert(!wallet_backup::receive(st,worker,reply));
        let deadline = time::monotonic_ns() + 30000000000;
        while !async_net::poll(worker,reply) {
            assert(time::monotonic_ns() < deadline);
            sleep_ms(1);
        }
        assert(wallet_backup::receive(st,worker,reply));
        assert(!st.restoring_wallet && st.device_form && !st.device_setup && st.wallet_notice.len > 0);
        assert(!st.session.active && !st.auth_start_pending && st.wallet_backup_path.len == 0);
        assert(kchat_ui::render_kchat(elements,tree,drv.state,drv.viewport,st,active_field));
        assert(click_node(drv,app,tree,keymap,contexts,router,elements,81252) == kchat_ui::ACT_WALLET_EXPORT);
        assert(kchat_ui::handle_action(st,wsc,active_field,kchat_ui::ACT_WALLET_CANCEL));
    }
    st.async_net_enabled = false;
    st.in_server.clear();
    st.in_server.append("http://127.0.0.1:9000");

    // Enter Demo Workspace for downstream chat/contacts/settings headless tests
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ENTER_DEMO));
    assert(st.session.active && chat_state::total_unread(st) == 2);

    var stamp: u8[>..] = [];
    chat_state::format_chat_time(57599000, 57600000, true, true, stamp);
    assert(stamp[..] == "昨天 23:59");
    chat_state::format_chat_time(57600000, 57600001, true, true, stamp);
    assert(stamp[..] == "00:00");
    chat_state::format_chat_time(57600000, 57600000 + 172800000, true, false, stamp);
    assert(stamp[..] == "星期五 00:00");
    chat_state::format_chat_time(57600000, 57600000 + 366 * 86400000, true, true, stamp);
    assert(stamp[..] == "70/1/2");
    check_chat_geometry(st);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    // Pin and mute the intended row even if an arrival changes list order.
    assert(kchat_ui::context_at(st, tree, 130, 148, 1.0));
    assert(st.menu_target[..] == "grp_core" && st.active_target[..] == "bob");
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let mark = click_node(drv, app, tree, keymap, contexts, router, elements, 29101);
    assert(mark == kchat_ui::ACT_ROW_READ);
    let first_row = st.conversations[0];
    st.conversations[0] = st.conversations[1];
    st.conversations[1] = first_row;
    assert(kchat_ui::handle_action(st, wsc, active_field, mark));
    assert(st.conversations[0].unread_tag && !st.conversations[1].unread_tag && chat_state::total_unread(st) == 3);
    st.conv_filter = chat_state::FILTER_UNREAD;
    assert(kchat_ui::visible_conversation(st, 0));
    st.conv_filter = 0;
    chat_state::sort_conversations(st);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::context_at(st, tree, 130, 148, 1.0));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 29102) == kchat_ui::ACT_ROW_PIN);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 29103) == kchat_ui::ACT_ROW_MUTE);
    assert(kchat_ui::handle_action(st, wsc, active_field, mark));
    assert(chat_state::total_unread(st) == 2 && !st.conversations[1].unread_tag);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let quick = click_node(drv, app, tree, keymap, contexts, router, elements, 210);
    assert(quick == kchat_ui::ACT_QUICK && kchat_ui::handle_action(st, wsc, active_field, quick));
    assert(st.quick_open && kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 29002) == kchat_ui::ACT_OPEN_CREATE_GRP);
    let add_friend = click_node(drv, app, tree, keymap, contexts, router, elements, 29003);
    assert(kchat_ui::handle_action(st, wsc, active_field, add_friend));
    assert(!st.quick_open && st.contacts_tab == chat_state::TAB_SEARCH && active_field == kchat_ui::FLD_USER_SEARCH);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    // Add Contact right-pane search form + Back button + single-line sanitization
    assert(bounds_of(tree, 3112).w > 120 && bounds_of(tree, 312).w > 40 && bounds_of(tree, 3209).w > 40);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 3112) == kchat_ui::ACT_FIELD_BASE + kchat_ui::FLD_USER_SEARCH);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 312) == kchat_ui::ACT_SEARCH_USERS);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_USER_SEARCH, "alice\r\nbob\t"));
    var copy_buf: u8[>..] = [];
    assert(kchat_ui::field_text_copy(st, kchat_ui::FLD_USER_SEARCH, copy_buf) && copy_buf[..] == "alice bob ");
    assert(kchat_ui::clear_single_line_field(st, kchat_ui::FLD_USER_SEARCH) && st.in_user_search.len == 0);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 3209) == kchat_ui::ACT_CTAB_BASE + chat_state::TAB_FRIENDS);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let peer = click_node(drv, app, tree, keymap, contexts, router, elements, 100006);
    assert(peer == kchat_ui::ACT_SENDER_PROFILE && kchat_ui::handle_action(st, wsc, active_field, peer));
    // Clicking a message avatar opens an anchored Profile Popover Card WITHOUT navigating away from Chats!
    assert(st.nav == chat_state::NAV_CHATS && st.profile_pop_open && st.profile_pop_uid[..] == "bob");
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(bounds_of(tree, 29601).w > 250 && bounds_of(tree, 29602).w > 40);
    // Clicking "Details" inside the popover navigates to Contacts; clicking backdrop closes cleanly
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 29611) == kchat_ui::ACT_PROFILE_POP_FULL);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PROFILE_POP_FULL));
    assert(!st.profile_pop_open && st.nav == chat_state::NAV_CONTACTS && st.directory_id[..] == "bob");
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS));

    // Render Chats + Inspector + Message Reply / Reaction / Favorite / Latest-N window
    st.inspector_open = true;
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, kchat_ui::FLD_COMPOSER));
    assert(tree.nodes.len > 20);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 262) == kchat_ui::ACT_CONV_MUTE);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 2620) == kchat_ui::ACT_CONV_TOP);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 275) == kchat_ui::ACT_PEER_PROFILE);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 270) == kchat_ui::ACT_START_GROUP);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 274) == kchat_ui::ACT_FIND);
    let close_details = click_node(drv, app, tree, keymap, contexts, router, elements, 227);
    assert(close_details == kchat_ui::ACT_TOGGLE_INSPECTOR);
    assert(kchat_ui::handle_action(st, wsc, active_field, close_details) && !st.inspector_open);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    check_composer_files(drv, app, tree, keymap, contexts, router, elements, st, wsc, active_field);
    // Click the bubble itself to reveal actions. Search and emoji return focus to the draft.
    let menu = click_node(drv, app, tree, keymap, contexts, router, elements, 100001);
    assert(menu == kchat_ui::ACT_MENU_BASE);
    assert(kchat_ui::handle_action(st, wsc, active_field, menu));
    assert(st.message_menu[..] == "msg-demo-1");
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 100009) == kchat_ui::ACT_MSG_REPLY_BASE);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 19000000) == kchat_ui::ACT_COPY_BASE);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 18000000) == kchat_ui::ACT_MSG_FWD_BASE);
    let search = click_node(drv, app, tree, keymap, contexts, router, elements, 202);
    assert(kchat_ui::handle_action(st, wsc, active_field, search));
    assert(active_field == kchat_ui::FLD_SEARCH && st.message_menu.len == 0);
    assert(kchat_ui::handle_text_input(st, active_field, "Core"));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let clear = click_node(drv, app, tree, keymap, contexts, router, elements, 211);
    assert(kchat_ui::handle_action(st, wsc, active_field, clear));
    assert(st.in_search.len == 0 && active_field == kchat_ui::FLD_COMPOSER);
    let faces = click_node(drv, app, tree, keymap, contexts, router, elements, 243);
    assert(kchat_ui::handle_action(st, wsc, active_field, faces));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    // An unsupported music note must not invalidate the entire element tree.
    let face, valid_face = kgpui::truetype(embed_file("assets/fonts/FiraCode-Regular.ttf"), 0);
    let face_med, valid_med = kgpui::truetype(embed_file("assets/fonts/FiraCode-Medium.ttf"), 0);
    let face_semi, valid_semi = kgpui::truetype(embed_file("assets/fonts/FiraCode-SemiBold.ttf"), 0);
    let face_bold, valid_bold = kgpui::truetype(embed_file("assets/fonts/FiraCode-Bold.ttf"), 0);
    assert(valid_face && valid_med && valid_semi && valid_bold);
    let fallback = [face, face_med, face_semi, face_bold];
    assert(kgpui::match_font(fallback[..], "Fira Code", 400) == 0);
    assert(kgpui::match_font(fallback[..], "Fira Code", 500) == 1);
    assert(kgpui::match_font(fallback[..], "Fira Code", 600) == 2);
    assert(kgpui::match_font(fallback[..], "Fira Code", 700) == 3);
    var measured = kgpui::Elements { .. };
    var measured_tree = kgpui::Tree { .. };
    var measured_state = kgpui::State { .. };
    let viewport = kgpui::Rect { 0, 0, 2240, 1480 };
    assert(kchat_ui::render_kchat(measured, measured_tree, measured_state, viewport, st, active_field, 2.0, fallback[..], 28.0, 1));
    let empty_anchor = kchat_ui::input_anchor(measured, measured_tree, st, active_field, 2.0);
    assert(empty_anchor.x > 600 && empty_anchor.y > 1100 && empty_anchor.h > 0);
    st.in_composer.append("hello");
    assert(kchat_ui::render_kchat(measured, measured_tree, measured_state, viewport, st, active_field, 2.0, fallback[..], 28.0, 1));
    let typed_anchor = kchat_ui::input_anchor(measured, measured_tree, st, active_field, 2.0);
    assert(typed_anchor.x > empty_anchor.x);
    composer::hit(st, measured, measured_tree, empty_anchor.x + 1, empty_anchor.y + 1, false);
    assert(chat_state::cursor_at(st) == 0);
    composer::move_cursor(st, true, false, true);
    assert(kchat_ui::render_kchat(measured, measured_tree, measured_state, viewport, st, active_field, 2.0, fallback[..], 28.0, 1));
    let middle_anchor = kchat_ui::input_anchor(measured, measured_tree, st, active_field, 2.0, composer::cluster_index(st));
    assert(middle_anchor.x > empty_anchor.x && middle_anchor.x < typed_anchor.x && measured.highlights.len > 0);
    composer::move_cursor(st, true, true, false);
    st.in_composer.append("\n♪");
    assert(kchat_ui::render_kchat(measured, measured_tree, measured_state, viewport, st, active_field, 2.0, fallback[..], 28.0, 1));
    let next_anchor = kchat_ui::input_anchor(measured, measured_tree, st, active_field, 2.0);
    assert(next_anchor.y > typed_anchor.y && st.in_composer[..] == "hello\n♪");
    st.in_composer.clear();
    let insert = click_node(drv, app, tree, keymap, contexts, router, elements, 25000);
    assert(kchat_ui::handle_action(st, wsc, active_field, insert));
    assert(st.in_composer[..] == "🙂" && !st.faces_open);
    assert(st.recent_faces.len == 1 && st.recent_faces[0] == 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FACES));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kgpui::scroll_handle(24011).max_offset(tree).y > 0);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 26000) == kchat_ui::ACT_FACE_BASE);
    let lookup = click_node(drv, app, tree, keymap, contexts, router, elements, 24040);
    assert(kchat_ui::handle_action(st, wsc, active_field, lookup));
    assert(active_field == kchat_ui::FLD_FACE_SEARCH && st.faces_open);
    assert(kchat_ui::handle_text_input(st, active_field, "点赞"));
    assert(kchat_ui::handle_backspace(st, active_field));
    assert(kchat_ui::handle_backspace(st, active_field));
    assert(kchat_ui::handle_text_input(st, active_field, "赞"));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 25060) == kchat_ui::ACT_FACE_BASE + 60);
    let saved = click_node(drv, app, tree, keymap, contexts, router, elements, 24042);
    assert(kchat_ui::handle_action(st, wsc, active_field, saved));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let manage = click_node(drv, app, tree, keymap, contexts, router, elements, 24023);
    assert(kchat_ui::handle_action(st, wsc, active_field, manage));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FACE_BASE + 60));
    assert(st.saved_faces.len == 1 && st.faces_open);
    assert(kchat_ui::handle_action(st, wsc, active_field, saved));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let thumb = click_node(drv, app, tree, keymap, contexts, router, elements, 25060);
    assert(kchat_ui::handle_action(st, wsc, active_field, thumb));
    assert(st.in_composer[..] == "🙂👍" && !st.faces_open && st.recent_faces[0] == 60);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 242) == kchat_ui::ACT_SEND_MSG);
    st.in_composer.clear();

    assert(chat_state::text_prefix("A中文", 5) == 4);
    assert(kchat_ui::file_size_label(1572864)[..] == "1.5 MB");
    var file = st.messages[1];
    chat_state::set64(file.msg_type, "kchat:file");
    chat_state::set128(file.file_name, "发布说明.pdf");
    chat_state::set128(file.msg_id, "attachment");
    file.file_size = 1572864;
    st.messages.push(file);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 100001 + (st.messages.len - 1) * 16)
        == kchat_ui::ACT_MENU_BASE + st.messages.len - 1);

    // Audio and video attachments expose a Play action and still use the
    // ordinary attachment action route so the downloaded bytes can be handed
    // to the host media player.
    var audio = file;
    chat_state::set128(audio.msg_id, "audio-attachment");
    chat_state::set128(audio.file_name, "voice.M4A");
    chat_state::set512(audio.file_url, "attachment:audio-attachment");
    audio.file_size = 7000;
    st.messages.push(audio);
    var video = file;
    chat_state::set128(video.msg_id, "video-attachment");
    chat_state::set128(video.file_name, "clip.MP4");
    chat_state::set512(video.file_url, "attachment:video-attachment");
    video.file_size = 12000;
    st.messages.push(video);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    for media_i in [st.messages.len - 2, st.messages.len - 1] {
        let media_id = 35000000 + media_i;
        var media_label = false;
        for rec in elements.records {
            if rec.element.id == media_id {
                let label = elements.bytes[rec.text..rec.name];
                assert(label == theme::tr(st.zh, "Play", "播放"));
                media_label = true;
            }
        }
        assert(media_label);
        assert(click_node(drv, app, tree, keymap, contexts, router, elements, media_id)
            == kchat_ui::ACT_VIEW_FILE + media_i);
    }

    // Long histories and conversation lists remain reachable beyond the first 12 rows.
    for i in 16 {
        var msg = st.messages[0];
        chat_state::set128(msg.msg_id, str("history-", i));
        st.messages.push(msg);
        var conv = st.conversations[1];
        chat_state::set128(conv.target_id, str("group-", i));
        st.conversations.push(conv);
    }
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kgpui::scroll_handle(212).max_offset(tree).y > 0);
    assert(kgpui::scroll_handle(230).max_offset(tree).y > 0);
    assert(tree.scroll_at(150, 250, 90));
    assert(tree.scroll_at(580, 250, -90));
    chat_state::seed_demo_state(st);

    // Reply + Cancel Reply + Send with Reply + Reaction + Favorite
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_REPLY_BASE + 0));
    assert(st.has_reply && st.reply_preview.len > 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CANCEL_REPLY));
    assert(!st.has_reply);

    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_REPLY_BASE + 0));
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_COMPOSER, "Replying from pure K!"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEND_MSG));
    assert(!st.has_reply && st.in_composer.len == 0);
    let r_before = chat_state::count_reactions(st, "msg-demo-1");
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_REACT_BASE + 0));
    assert(chat_state::count_reactions(st, "msg-demo-1") == r_before + 1);
    assert(chat_state::user_reacted(st, "msg-demo-1"));

    let fav_before = st.favorites.len;
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_FAV_BASE + 1));
    assert(st.favorites.len == fav_before + 1);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_FAV_BASE + 1));
    assert(st.favorites.len == fav_before && chat_state::favorite_index(st, "msg-demo-2") < 0);

    // Interactive Cmd+K sidebar search & jump to Kense Core
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OPEN_CMD));
    assert(st.modal == chat_state::MODAL_NONE && active_field == kchat_ui::FLD_SEARCH);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_SEARCH, "Core"));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::first_chat_result(st)));
    assert(st.modal == chat_state::MODAL_NONE && st.active_target[..] == "grp_core");

    // Create Group modal validation (too short -> err_modal, valid -> created)
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OPEN_CREATE_GRP));
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_GROUP_NAME, "A"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_CREATE_GRP));
    assert(st.err_modal.len > 0 && st.modal == chat_state::MODAL_CREATE_GRP);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_GROUP_NAME, "I Squad"));
    assert(st.err_modal.len == 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let pick = click_node(drv, app, tree, keymap, contexts, router, elements, 30000000);
    assert(pick == kchat_ui::ACT_PICK_BASE);
    assert(kchat_ui::handle_action(st, wsc, active_field, pick));
    assert(st.picked.len == 1);
    let grp_before = st.groups.len;
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_CREATE_GRP));
    assert(st.modal == chat_state::MODAL_NONE && st.groups.len == grp_before + 1);

    assert(st.group_members.len == 2 && chat_state::can_announce(st));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 224) == kchat_ui::ACT_FIND);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 249) == kchat_ui::ACT_MEMBERS);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MEMBERS));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let profile = click_node(drv, app, tree, keymap, contexts, router, elements, 30000005);
    assert(profile == kchat_ui::ACT_MEMBER_PROFILE + 1);
    assert(kchat_ui::handle_action(st, wsc, active_field, profile));
    assert(st.modal == chat_state::MODAL_NONE && st.directory_id[..] == "bob" && st.mentions.len == 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MEMBERS));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let mention = click_node(drv, app, tree, keymap, contexts, router, elements, 30000006);
    assert(mention == kchat_ui::ACT_PICK_BASE + 1);
    assert(kchat_ui::handle_action(st, wsc, active_field, mention));
    assert(st.mentions.len == 1 && st.in_composer[..] == "@Bob ");
    assert(kchat_ui::handle_backspace(st, active_field));
    assert(kchat_ui::handle_backspace(st, active_field));
    assert(st.mentions.len == 0);
    st.in_composer.clear();
    // Inline mention completion works without opening the full member picker.
    assert(kchat_ui::handle_text_input(st, active_field, "hello@bob"));
    assert(st.mention_start == -1);
    st.in_composer.clear();
    assert(kchat_ui::handle_text_input(st, active_field, "你好"));
    assert(kchat_ui::handle_text_input(st, active_field, "@"));
    assert(kchat_ui::handle_text_input(st, active_field, "bo"));
    assert(kchat_ui::move_mention(st, -1) && st.mention_cursor == 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let candidate = click_node(drv, app, tree, keymap, contexts, router, elements, 72004);
    assert(candidate == kchat_ui::ACT_MENTION + 1 && kchat_ui::handle_action(st, wsc, active_field, candidate));
    assert(st.in_composer[..] == "你好@Bob " && st.mentions.len == 1 && st.mention_start == -1);
    assert(kchat_ui::handle_backspace(st, active_field) && kchat_ui::handle_backspace(st, active_field));
    assert(st.mentions.len == 0);
    st.in_composer.clear();
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_INSPECTOR));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 269) == kchat_ui::ACT_INVITE);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 70003) == kchat_ui::ACT_MEMBER_PROFILE + 1);
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 268) == kchat_ui::ACT_MEMBERS);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_INSPECTOR));
    // TopBar toast dismiss
    assert(st.toast_text.len > 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CLEAR_TOAST));
    assert(st.toast_text.len == 0);

    // Verify simulated click on Contacts navigation button via layout bounds
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, kchat_ui::FLD_COMPOSER));
    let clicked_act = click_node(drv, app, tree, keymap, contexts, router, elements, 103);
    assert(clicked_act == kchat_ui::ACT_NAV_CONTACTS);
    assert(kchat_ui::handle_action(st, wsc, active_field, clicked_act));
    assert(st.nav == chat_state::NAV_CONTACTS);

    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let back_to_chat = click_node(drv, app, tree, keymap, contexts, router, elements, 102);
    assert(back_to_chat == kchat_ui::ACT_NAV_CHATS);
    assert(kchat_ui::handle_action(st, wsc, active_field, back_to_chat) && st.nav == chat_state::NAV_CHATS);
    assert(kchat_ui::handle_action(st, wsc, active_field, clicked_act));
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_DIRECTORY, "core"));
    assert(kchat_ui::first_directory_result(st) == kchat_ui::ACT_OTHER_DIRECTORY);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let also_group = click_node(drv, app, tree, keymap, contexts, router, elements, 4400000000);
    assert(also_group == kchat_ui::ACT_OTHER_DIRECTORY);
    assert(kchat_ui::handle_action(st, wsc, active_field, also_group));
    assert(st.contacts_tab == chat_state::TAB_GROUPS && st.directory_id[..] == "grp_core");
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CTAB_BASE));
    assert(st.nav == chat_state::NAV_CONTACTS);
    // Searching locally keeps the original friend index. Inspecting a profile never opens a chat.
    for i in 18 {
        var friend = st.friends[0];
        chat_state::set128(friend.user_id, str("person-", i));
        st.friends.push(friend);
    }
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kgpui::scroll_handle(315).max_offset(tree).y > 0);
    let filter = click_node(drv, app, tree, keymap, contexts, router, elements, 311);
    assert(kchat_ui::handle_action(st, wsc, active_field, filter));
    assert(active_field == kchat_ui::FLD_DIRECTORY);
    assert(kchat_ui::handle_text_input(st, active_field, "PERSON-17"));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let profile = click_node(drv, app, tree, keymap, contexts, router, elements, 2000000000 + 18 * 4);
    assert(kchat_ui::handle_action(st, wsc, active_field, profile));
    assert(st.directory_id[..] == "person-17" && st.nav == chat_state::NAV_CONTACTS);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 326) == kchat_ui::ACT_FRIEND_CHAT_BASE + 18);
    let groups = click_node(drv, app, tree, keymap, contexts, router, elements, 303);
    assert(kchat_ui::handle_action(st, wsc, active_field, groups));
    assert(st.directory_id.len == 0 && st.directory_query.len == 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let group = click_node(drv, app, tree, keymap, contexts, router, elements, 2000000000);
    assert(kchat_ui::handle_action(st, wsc, active_field, group));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 326) == kchat_ui::ACT_GROUP_OPEN_BASE);
    assert(kchat_ui::handle_action(st, wsc, active_field, groups));
    assert(st.contacts_tab == chat_state::TAB_COLLAPSED && st.directory_id.len == 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    // Contacts sidebar has no cluttering Add/New-group buttons (304/305); actions live in top '+' quick menu (210 -> 29003)
    for n in tree.nodes { assert(n.id != 304 && n.id != 305 && n.id != 308); }
    let c_quick = click_node(drv, app, tree, keymap, contexts, router, elements, 210);
    assert(c_quick == kchat_ui::ACT_QUICK && kchat_ui::handle_action(st, wsc, active_field, c_quick));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let add = click_node(drv, app, tree, keymap, contexts, router, elements, 29003);
    assert(add == kchat_ui::ACT_ADD_CONTACT && kchat_ui::handle_action(st, wsc, active_field, add));
    assert(active_field == kchat_ui::FLD_USER_SEARCH);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // Search, send one request and accept a different one via the rail badge.
    assert(kchat_ui::handle_text_input(st, active_field, "river"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEARCH_USERS));
    assert(st.search_results.len == 1);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 3000000006) == kchat_ui::ACT_USER_ADD_BASE);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_USER_ADD_BASE));
    assert(st.requests.len == 1 && chat_state::incoming_count(st) == 0);
    var incoming = st.friends[0];
    chat_state::set128(incoming.user_id, "sky");
    chat_state::set128(incoming.nickname, "晓蓝");
    st.requests.push(incoming);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 13011) == kchat_ui::ACT_INBOX);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_INBOX));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 3000000014) == kchat_ui::ACT_ACCEPT_BASE + 1);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACCEPT_BASE + 1));
    assert(st.directory_id[..] == "sky" && chat_state::incoming_count(st) == 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 334) == kchat_ui::ACT_NOTE_EDIT);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NOTE_EDIT));
    assert(active_field == kchat_ui::FLD_NOTE && kchat_ui::handle_text_input(st, active_field, "同学"));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 332) == kchat_ui::ACT_NOTE_SAVE);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NOTE_SAVE));
    assert(st.friends[st.friends.len - 1].display_name[..] == "同学");
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 335) == kchat_ui::ACT_START_GROUP);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_START_GROUP));
    assert(st.picked.len == 1);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MODAL_CLOSE));

    // Theme, accent, font size, density, language, and send-key helpers
    assert(kchat_ui::newline_key(true, false, false) && !kchat_ui::newline_key(true, false, true));
    assert(!kchat_ui::newline_key(false, false, false) && kchat_ui::newline_key(false, true, false));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_THEME_AUTO) && st.theme_mode == 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_THEME_LIGHT) && st.theme_mode == 2 && !st.dark);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_THEME_DARK) && st.theme_mode == 1 && st.dark);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FONT_SIZE_BASE + 2) && st.font_size_level == 2);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FONT_SIZE_BASE + 1) && st.font_size_level == 1);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_DENSITY) && st.compact_density);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_DENSITY) && !st.compact_density);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACCENT_BASE + 2));
    assert(st.accent == theme::ACCENT_VIOLET);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_LANG));
    assert(!st.zh);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS));

    // Sprint 3A: Internal pages UI/UX overhaul verification (Workspace, Settings, Contacts, Group Details, Localization)
    chat_state::seed_demo_state(st);
    active_field = kchat_ui::FLD_COMPOSER;

    // Localized message preview (EN vs ZH) & accent labels
    var pv_en: u8[>..] = [];
    message::parse_message_preview(message::MSG_IMG, "", pv_en, false);
    assert(pv_en[..] == "[Image]");
    message::parse_message_preview(message::MSG_FILE, "", pv_en, false);
    assert(pv_en[..] == "[File]");
    message::parse_message_preview(message::MSG_RECALL, "", pv_en, false);
    assert(pv_en[..] == "[Recalled]");
    var pv_zh: u8[>..] = [];
    message::parse_message_preview(message::MSG_IMG, "", pv_zh, true);
    assert(pv_zh[..] == "[图片]");
    assert(theme::accent_label(theme::ACCENT_BLUE, true) == "蓝色");
    assert(theme::accent_label(theme::ACCENT_BLUE, false) == "Blue");

    // Wallet avatar_label skips "0x" prefix + persistent SavedSession roundtrip & clear
    var winit: u8[>..] = [];
    kchat_ui::avatar_label("0x71c7656ec7", winit);
    assert(winit[..] == "71");
    let sdir = "/tmp/kchat-sess-test";
    var s_in = preferences::SavedSession { .. };
    preferences::cpy512(s_in.server_url, "http://127.0.0.1:9000");
    preferences::cpy64(s_in.org_id, "100001");
    preferences::cpy128(s_in.app_key, "kchat_app");
    preferences::cpy256(s_in.ws_host, "http://127.0.0.1:9000");
    preferences::cpy128(s_in.user_id, "u_0x71c7");
    preferences::cpy128(s_in.nickname, "Roy");
    preferences::cpy64(s_in.wallet_address, "0x71c7656ec7ab88b098defb751b7401b5f6d8976f");
    preferences::cpy512(s_in.authorization, "auth-tok-1");
    preferences::cpy512(s_in.kchat_token, "im-tok-1");
    assert(preferences::save_session(sdir, s_in));
    var s_out = preferences::SavedSession { .. };
    assert(preferences::load_session(sdir, s_out));
    assert(s_out.user_id[..] == "u_0x71c7" && s_out.authorization[..] == "auth-tok-1" && s_out.kchat_token[..] == "im-tok-1");
    assert(preferences::clear_session(sdir));
    assert(!preferences::load_session(sdir, s_out));

    // Empty chat has clean rail (no workspace, pending update or legacy bottom actions; Settings 105 is present).
    st.has_active_conv = false;
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(bounds_of(tree, 221).w > 0 && bounds_of(tree, 221).h > 0);
    for n in tree.nodes { assert(n.id != 104 && n.id != 114 && n.id != 115 && n.id != 117); }
    assert(has_node(tree, 105));
    st.has_active_conv = true;

    // Contacts: accordion sits right below friend rows (not stranded at bottom) + Copy Peer Wallet
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CONTACTS));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(bounds_of(tree, 303).y > bounds_of(tree, 302).y && bounds_of(tree, 303).y < 360);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_DIRECTORY_BASE + 0));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let copy_peer = click_node(drv, app, tree, keymap, contexts, router, elements, 3251);
    assert(copy_peer == kchat_ui::ACT_COPY_PEER_WALLET);
    assert(kchat_ui::handle_action(st, wsc, active_field, copy_peer));
    assert(st.pending_copy_text[..] == "0x3c44cdddb6a900fa2b585dd299e03d12fa4293bc");
    st.pending_copy_text.clear();

    // Copy own wallet & demo Change Photo toast
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_COPY_WALLET));
    assert(st.pending_copy_text[..] == st.session.wallet_address[..]);
    st.pending_copy_text.clear();
    st.toast_text.clear();
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PORTRAIT));
    assert(st.toast_text.len > 0);

    // Chats & Group Details: Pin/Unpin, Group Rename, Cancel Announcement (on admin group grp_core)
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SELECT_CONV_BASE + 1));
    assert(st.active_ch_type == 2 && st.group_role >= 1);
    // Find first message belonging to grp_core in st.messages
    var grp_mi: i64 = -1;
    for i in st.messages.len {
        if st.messages[i].channel_type == 2 && st.messages[i].conv_target[..] == "grp_core" { grp_mi = i; break; }
    }
    assert(grp_mi >= 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_PIN_BASE + grp_mi));
    assert(st.top_msg_id.len > 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_UNPIN_MSG));
    assert(st.top_msg_id.len == 0);

    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_INSPECTOR));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 2639) == kchat_ui::ACT_RENAME_GROUP_START);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_RENAME_GROUP_START));
    assert(st.editing_group_name && active_field == kchat_ui::FLD_GROUP_RENAME);
    st.in_group_rename.clear();
    assert(kchat_ui::handle_text_input(st, active_field, "Kense Core V2"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_RENAME_GROUP_SAVE));
    assert(!st.editing_group_name && st.active_title[..] == "Kense Core V2");

    // Cancel announcement restores draft
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIELD_BASE + kchat_ui::FLD_ANNOUNCE));
    assert(active_field == kchat_ui::FLD_ANNOUNCE);
    assert(kchat_ui::handle_text_input(st, active_field, " unsaved"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CANCEL_ANNOUNCE));
    assert(active_field != kchat_ui::FLD_ANNOUNCE && st.in_announcement[..] == st.group_announce[..]);

    // Owner group: Kick member (2-click) & Dissolve group (2-click)
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OPEN_CREATE_GRP));
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_GROUP_NAME, "Owner Squad"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PICK_BASE + 0));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_CREATE_GRP));
    assert(st.active_ch_type == 2 && st.group_role == 2 && st.group_members.len == 2);
    let m_before = st.group_members.len;
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MEMBERS));
    assert(st.modal == chat_state::MODAL_MEMBERS);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_KICK_MEMBER_BASE + 1));
    assert(st.confirm_kick.len > 0 && st.group_members.len == m_before);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_KICK_MEMBER_BASE + 1));
    assert(st.confirm_kick.len == 0 && st.group_members.len == m_before - 1);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MODAL_CLOSE));

    let g_before = st.groups.len;
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_INSPECTOR));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(click_node(drv, app, tree, keymap, contexts, router, elements, 2730) == kchat_ui::ACT_DISSOLVE_GROUP);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_DISSOLVE_GROUP));
    assert(st.confirm_dissolve && st.groups.len == g_before);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_DISSOLVE_GROUP));
    assert(!st.confirm_dissolve && !st.has_active_conv && st.groups.len == g_before - 1);

    // Notification/privacy/cache/language state transitions
    let sound0 = st.notify_sound;
    let dnd0 = st.notify_dnd;
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_SOUND));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_DND));
    assert(st.notify_sound != sound0 && st.notify_dnd != dnd0);
    var blk_u = api_client::UserItem { .. };
    chat_state::set128(blk_u.user_id, "blk_demo");
    chat_state::set128(blk_u.nickname, "Spam Bot");
    st.blocked_users.push(blk_u);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_UNBLOCK_BASE + 0));
    assert(st.blocked_users.len == 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CLEAR_CACHE) && st.confirm_clear_cache);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CLEAR_CACHE) && !st.confirm_clear_cache);
    assert(st.drafts.len == 0 && st.recent_faces.len == 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_LANG_EN));
    assert(st.lang_manual && !st.zh);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_LANG_AUTO));
    assert(!st.lang_manual);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_LANG_ZH));

    // Block peer & cancel outgoing request in Contacts
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CONTACTS));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_DIRECTORY_BASE + 0));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_BLOCK_PEER));
    assert(chat_state::is_blocked_user(st, st.directory_id[..]));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_BLOCK_PEER));
    assert(!chat_state::is_blocked_user(st, st.directory_id[..]));
    var req_out = api_client::UserItem { outgoing: true, .. };
    chat_state::set128(req_out.user_id, "req_cancel_target");
    chat_state::set128(req_out.nickname, "Pending Peer");
    chat_state::set128(req_out.greeting, "Hi KChat");
    st.requests.push(req_out);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_INBOX));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CANCEL_REQ_BASE + (st.requests.len - 1)));
    assert(chat_state::request_index(st, "req_cancel_target") < 0);

    // Group: Owner transfer 2-click, @all, ReadDetail modal, Favorites modal, Retry failed message, URL span & multiline bubble_width
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OPEN_CREATE_GRP));
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_GROUP_NAME, "Transfer Squad"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PICK_BASE + 0));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_CREATE_GRP));
    assert(st.active_ch_type == 2 && st.group_role == 2 && st.group_members.len == 2);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MENTION_ALL));
    assert(find(st.in_composer[..], "@") >= 0);
    st.in_composer.clear();
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MEMBERS));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OWNER_BASE + 1));
    assert(st.confirm_owner.len > 0 && st.group_role == 2);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OWNER_BASE + 1));
    assert(st.confirm_owner.len == 0 && st.group_role == 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MODAL_CLOSE));

    // ReadDetail & Favorites modals render cleanly
    st.modal = chat_state::MODAL_READ_DETAIL;
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(bounds_of(tree, 28501).w > 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MODAL_CLOSE));
    var f_item = protocol::FavoriteMsgPb { created_time: 1730000000000, .. };
    chat_state::set128(f_item.msg.msg_id, "fav-test-1");
    chat_state::set128(f_item.msg.target_id, st.active_target[..]);
    f_item.msg.channel_type = st.active_ch_type;
    chat_state::set64(f_item.msg.msg_type, message::MSG_TEXT);
    chat_state::set4096(f_item.msg.msg_content, "{\"content\":\"Saved item\"}");
    st.favorites.push(f_item);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OPEN_FAVORITES));
    assert(st.modal == chat_state::MODAL_FAVORITES);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(bounds_of(tree, 28601).w > 0);
    let fav_before = st.favorites.len;
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FAV_DEL_BASE + 0));
    assert(st.favorites.len == fav_before - 1);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MODAL_CLOSE));

    // Failed message retry + URL detection + multiline bubble_width
    var fail_m = chat_state::ChatMessage { channel_type: st.active_ch_type, rejected: true, is_send: true, .. };
    fail_m.conv_target = st.active_target;
    chat_state::set128(fail_m.client_uid, "cuid-retry-1");
    chat_state::set64(fail_m.msg_type, message::MSG_TEXT);
    fail_m.text = "Retry https://kense.ai/kchat now";
    st.messages.push(fail_m);
    let fi = st.messages.len - 1;
    var us: i64 = 0; var ue: i64 = 0;
    assert(kchat_ui::first_url_span(st.messages[fi].text[..], us, ue));
    assert(st.messages[fi].text[us..ue] == "https://kense.ai/kchat");
    assert(kchat_ui::bubble_width("a\nb") < kchat_ui::bubble_width("a b c d e f"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_RETRY_MSG_BASE + fi));
    assert(!st.messages[fi].rejected && st.messages[fi].msg_id.len > 0);

    // Background row delete
    if st.conversations.len > 1 {
        let c_cnt = st.conversations.len;
        st.menu_target = st.conversations[0].target_id;
        st.menu_channel = st.conversations[0].channel_type;
        assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ROW_DELETE));
        assert(st.conversations.len == c_cnt - 1);
    }

    // Extended preferences & drafts.json persistence roundtrip
    let p_in = preferences::Desktop { dark: true, zh: true, reduced_motion: true, modified_return: true, accent: 2, lang_manual: true, notify_sound: false, notify_dnd: true };
    assert(preferences::save(sdir, p_in));
    var p_out = preferences::Desktop { .. };
    assert(preferences::load(sdir, p_out));
    assert(p_out.notify_sound == false && p_out.notify_dnd == true && p_out.accent == 2);
    var d_in = preferences::SavedDrafts { .. };
    var de = preferences::DraftEntry { channel: 1, .. };
    preferences::cpy128(de.target, "u_draft");
    de.text = "unsent draft text";
    d_in.drafts.push(de);
    d_in.recent_faces.push(60);
    d_in.saved_faces.push(20);
    assert(preferences::save_drafts(sdir, d_in));
    var d_out = preferences::SavedDrafts { .. };
    assert(preferences::load_drafts(sdir, d_out));
    assert(d_out.drafts.len == 1 && d_out.drafts[0].target[..] == "u_draft" && d_out.drafts[0].text[..] == "unsent draft text");
    assert(d_out.recent_faces.len == 1 && d_out.recent_faces[0] == 60 && d_out.saved_faces.len == 1 && d_out.saved_faces[0] == 20);

    // Phase 2: Composer word movement / UndoRing, code fence detection, outbox persistence, multi-select & notifications
    st.in_composer = "hello world kchat";
    st.draft_cursor = -1;
    var ur = composer::UndoRing { .. };
    composer::undo_push(ur, st.in_composer[..], st.draft_cursor);
    composer::move_word(st, false, false);
    assert(chat_state::cursor_at(st) == 12);
    assert(composer::erase_word(st));
    assert(st.in_composer[..] == "hello kchat");
    assert(composer::undo_apply(ur, st, false));
    assert(st.in_composer[..] == "hello world kchat");
    assert(composer::undo_apply(ur, st, true));
    assert(st.in_composer[..] == "hello kchat");
    st.in_composer.clear();

    assert(kchat_ui::is_fenced_code("```k\nfn main() {}\n```"));
    assert(!kchat_ui::is_fenced_code("plain text `inline`"));

    // Syntax highlighting unit tests (multi-language, multi-line state, NBSP indentation, UTF-8 safety)
    {
        var st_lex = syntax::LexState { .. };
        var sp: kgpui::TextHighlight[>..] = [];
        // K language: keyword + func + type + number + string + comment
        let k_line = "fn hello(n: i64) -> bool { print(\"你好\"); return n > 42; } // 注释";
        syntax::highlight_line(k_line, syntax::lang_id("K"), true, st_lex, sp);
        assert(kgpui::valid_highlights(k_line, sp[..]));
        assert(sp.len >= 8);
        assert(sp[0].start == 0 && sp[0].end == 2 && sp[0].style.weight == 600); // `fn` keyword
        assert(sp[1].start == 3 && sp[1].end == 8); // `hello` func
        // Leading UTF-8 NBSP indentation must never break UTF-8 boundaries
        var nbsp_ln: u8[>..] = [];
        nbsp_ln.push(0xc2); nbsp_ln.push(0xa0); nbsp_ln.push(0xc2); nbsp_ln.push(0xa0);
        nbsp_ln.append("return true;");
        syntax::highlight_line(nbsp_ln[..], syntax::lang_id("K"), false, st_lex, sp);
        assert(kgpui::valid_highlights(nbsp_ln[..], sp[..]));
        assert(sp.len >= 2 && sp[0].start == 4 && sp[0].end == 10); // `return` after 2 NBSPs
        // Multi-line block comment state across lines
        var ml = syntax::LexState { .. };
        syntax::highlight_line("let x = 1; /* start", syntax::lang_id("RS"), true, ml, sp);
        assert(ml.in_block_comment && kgpui::valid_highlights("let x = 1; /* start", sp[..]));
        syntax::highlight_line("still comment", syntax::lang_id("RS"), true, ml, sp);
        assert(ml.in_block_comment && sp.len == 1 && sp[0].start == 0 && sp[0].end == 13);
        syntax::highlight_line("end */ fn ok() {}", syntax::lang_id("RS"), true, ml, sp);
        assert(!ml.in_block_comment && sp.len >= 3);
        // Python triple-quote & decorator + SQL case-insensitive + JSON keys + Shell vars
        var py = syntax::LexState { .. };
        syntax::highlight_line("@dataclass", syntax::lang_id("PYTHON"), true, py, sp);
        assert(sp.len == 1 && sp[0].start == 0 && sp[0].end == 10);
        syntax::highlight_line("select id from orders where total > 100 -- sql", syntax::lang_id("SQL"), true, py, sp);
        assert(kgpui::valid_highlights("select id from orders where total > 100 -- sql", sp[..]) && sp.len >= 5);
        syntax::highlight_line("{\"host\": \"kense.dev\", \"port\": 9000}", syntax::lang_id("JSON"), true, py, sp);
        assert(kgpui::valid_highlights("{\"host\": \"kense.dev\", \"port\": 9000}", sp[..]) && sp.len >= 6);
        syntax::highlight_line("export PATH=\"$HOME/bin\" --verbose # env", syntax::lang_id("SH"), true, py, sp);
        assert(kgpui::valid_highlights("export PATH=\"$HOME/bin\" --verbose # env", sp[..]) && sp.len >= 4);

        // Verify CodeBlock lines actually attach styled_text highlights inside render_kchat
        var cbst = chat_state::KChatState { .. };
        chat_state::seed_demo_state(cbst);
        cbst.messages.clear();
        var cbm = chat_state::ChatMessage { channel_type: 1, msg_time: 1730000030000, is_send: false, .. };
        chat_state::set128(cbm.conv_target, "bob");
        chat_state::set128(cbm.msg_id, "syn-code-1");
        chat_state::set128(cbm.sender_id, "bob");
        chat_state::set128(cbm.sender_name, "Bob");
        chat_state::set64(cbm.msg_type, message::MSG_TEXT);
        cbm.text.append("```k\nfn hello(x: i64) {\n    print(\"hi\");\n}\n```");
        cbst.messages.push(cbm);
        var cbui = kgpui::Elements { .. };
        var cbtree = kgpui::Tree { .. };
        var cbstate = kgpui::State { .. };
        assert(kchat_ui::render_kchat(cbui, cbtree, cbstate, kgpui::Rect { 0, 0, 1280, 820 }, cbst, kchat_ui::FLD_COMPOSER, 2.0));
        assert(cbui.highlights.len >= 6);
        // Verify mixed prose + fenced code block renders both prose bubble and highlighted CodeBlock
        var cbm2 = chat_state::ChatMessage { channel_type: 1, msg_time: 1730000040000, is_send: true, .. };
        chat_state::set128(cbm2.conv_target, "bob");
        chat_state::set128(cbm2.msg_id, "syn-code-2");
        chat_state::set128(cbm2.sender_id, "alice");
        chat_state::set128(cbm2.sender_name, "Alice");
        chat_state::set64(cbm2.msg_type, message::MSG_TEXT);
        cbm2.text.append("帮我看下：\n```python\ndef add(a: int, b: int) -> int:\n    return a + b\n```\n谢谢 @Bob");
        cbst.messages.push(cbm2);
        var fs2: i64 = 0; var fe2: i64 = 0;
        assert(kchat_ui::find_fenced_code(cbm2.text[..], fs2, fe2));
        assert(kchat_ui::render_kchat(cbui, cbtree, cbstate, kgpui::Rect { 0, 0, 1280, 820 }, cbst, kchat_ui::FLD_COMPOSER, 2.0));
        assert(bounds_of(cbtree, 25390001).w > 0 && bounds_of(cbtree, 25395001).w > 0 && cbui.highlights.len >= 12);
    }

    var ob_in = preferences::SavedOutbox { .. };
    var obe = preferences::OutboxEntry { channel: 1, created_ms: 1730000000000, .. };
    preferences::cpy128(obe.client_uid, "ob-cuid-1");
    preferences::cpy128(obe.target_id, "bob");
    preferences::cpy64(obe.msg_type, message::MSG_TEXT);
    obe.msg_content = "{\"content\":\"offline queued\"}";
    ob_in.items.push(obe);
    assert(preferences::save_outbox(sdir, ob_in));
    var ob_out = preferences::SavedOutbox { .. };
    assert(preferences::load_outbox(sdir, ob_out));
    assert(ob_out.items.len == 1 && ob_out.items[0].client_uid[..] == "ob-cuid-1" && ob_out.items[0].target_id[..] == "bob");

    chat_state::toggle_select_msg(st, "m-sel-1");
    assert(chat_state::is_msg_selected(st, "m-sel-1"));
    chat_state::toggle_select_msg(st, "m-sel-1");
    assert(!chat_state::is_msg_selected(st, "m-sel-1"));

    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_PREVIEW));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_DOCK_BADGE));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_MENTION_ONLY));
    let snd_before = st.notify_sound_name;
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CYCLE_SOUND));
    assert(st.notify_sound_name[..] != snd_before[..]);

    // UI/UX audit regressions: mix_color dark-mode non-underflow, CJK avatar_label, inline display spans,
    // full-window modal scrim coverage, and Auth server preset switching
    let mixed = kchat_ui::mix_color(theme::hex(0x336fff), theme::hex(0x141928), 0.80);
    assert(mixed.r < 60 && mixed.g < 70 && mixed.b < 110);
    var av_tmp: u8[>..] = [];
    kchat_ui::avatar_label("广告机器人", av_tmp);
    assert(av_tmp[..] == "广告");
    kchat_ui::avatar_label("架构师 Alice", av_tmp);
    assert(av_tmp[..] == "架构");
    kchat_ui::avatar_label("林晓蓝", av_tmp);
    assert(av_tmp[..] == "晓蓝");
    var disp_out:   u8[>..]                   = [];
    var disp_spans: kgpui::TextHighlight[>..] = [];
    let dark_p = theme::palette(true, theme::ACCENT_BLUE);
    kchat_ui::format_message_display("请看 `k check` @Bob https://kense.ai", false, theme::ACCENT_BLUE, dark_p, disp_out, disp_spans);
    assert(find(disp_out[..], "`") < 0 && find(disp_out[..], "k check") >= 0 && disp_spans.len == 3);
    // Industry best-practice @mention per-user colors, priority @所有人/@me amber, CJK/ASCII boundaries, email exclusion, bold/strike/URL/edited
    {
        var m_out:   u8[>..]                   = [];
        var m_spans: kgpui::TextHighlight[>..] = [];
        let members = [
            api_client::UserItem { user_id: "u1", nickname: "Alice Chen", .. },
            api_client::UserItem { user_id: "u2", nickname: "林晓蓝", .. },
        ];
        kchat_ui::format_message_display(
            "@林晓蓝，请和 @Bob 及 @Alice Chen 一起看 **核心方案** ~~旧版~~ https://kense.ai。邮箱 test@kense.ai @所有人",
            false, theme::ACCENT_BLUE, dark_p, m_out, m_spans, "Bob", "", "（已编辑）", members[..]);
        assert(kgpui::valid_highlights(m_out[..], m_spans[..]));
        // Expect 8 spans: @林晓蓝, @Bob(me), @Alice Chen, **核心方案**, ~~旧版~~, URL(no 。), @所有人, （已编辑）; email NOT highlighted
        assert(m_spans.len == 8);
        var nbsp: u8[>..] = []; nbsp.push(0xc2); nbsp.push(0xa0);
        assert(m_out[m_spans[0].start..m_spans[0].end] == str(nbsp[..], "@林晓蓝", nbsp[..])[..]);
        assert(m_out[m_spans[1].start..m_spans[1].end] == str(nbsp[..], "@Bob", nbsp[..])[..]);
        assert(m_out[m_spans[2].start..m_spans[2].end] == str(nbsp[..], "@Alice Chen", nbsp[..])[..]);
        assert(m_out[m_spans[3].start..m_spans[3].end] == "核心方案" && m_spans[3].style.weight == 700);
        assert(m_out[m_spans[4].start..m_spans[4].end] == "旧版" && m_spans[4].style.strikethrough);
        assert(m_out[m_spans[5].start..m_spans[5].end] == "https://kense.ai" && m_spans[5].style.underline);
        assert(m_out[m_spans[6].start..m_spans[6].end] == str(nbsp[..], "@所有人", nbsp[..])[..] && m_spans[6].style.weight == 600);
        assert(m_out[m_spans[7].start..m_spans[7].end] == "（已编辑）");
        // @林晓蓝 (user) has a different color from @Bob (@me amber) and from plain body text
        let c_lin = m_spans[0].style.color;
        let c_me = m_spans[1].style.color;
        assert(c_lin.r != c_me.r || c_lin.g != c_me.g || c_lin.b != c_me.b);
        assert(c_lin.r != dark_p.ink.r || c_lin.g != dark_p.ink.g || c_lin.b != dark_p.ink.b);
        // Composer draft real-time @mention spans
        var d_spans: kgpui::TextHighlight[>..] = [];
        let draft_sample = "@林晓蓝 请确认 @所有人";
        kchat_ui::collect_draft_mention_spans(draft_sample, "Bob", "", members[..], dark_p, theme::ACCENT_BLUE, d_spans);
        assert(d_spans.len == 2 && kgpui::valid_highlights(draft_sample, d_spans[..]));
        assert(draft_sample[d_spans[0].start..d_spans[0].end] == "@林晓蓝");
        assert(draft_sample[d_spans[1].start..d_spans[1].end] == "@所有人");
    }
    st.modal = chat_state::MODAL_READ_DETAIL;
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let scrim_b = bounds_of(tree, 28500);
    assert(scrim_b.x == 0 && scrim_b.w == 1120 && scrim_b.h == 740);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MODAL_CLOSE));

    // Logout requires 2-step confirmation and then clears session and resets all user data with zero leak
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_LOGOUT) && st.confirm_logout && st.session.active);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_LOGOUT_CANCEL) && !st.confirm_logout && st.session.active);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_LOGOUT) && st.confirm_logout && st.session.active);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_LOGOUT) && !st.confirm_logout);
    assert(!st.session.active && active_field == kchat_ui::FLD_NONE);
    assert(st.conversations.len == 0 && st.messages.len == 0 && st.blocked_users.len == 0 && st.favorites.len == 0 && st.drafts.len == 0 && st.online_entries.len == 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_SRV_CFG));
    assert(st.show_server_cfg);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SRV_PRESET_DEFAULT));
    assert(st.in_server[..] == chat_state::DEFAULT_SERVER_URL);
    // Production mode hides Local preset (405) and never exposes 'ramin' in UI text
    st.dev_mode = false;
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    for n in tree.nodes { assert(n.id != 405); }
    assert(find(elements.bytes[..], "ramin") < 0 && find(elements.bytes[..], "Ramin") < 0);
    // Dev mode exposes Local preset (405) and switches to loopback
    st.dev_mode = true;
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SRV_PRESET_LOCAL));
    assert(st.in_server[..] == chat_state::DEV_SERVER_URL);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(bounds_of(tree, 405).w > 0);

    // KUI motion spring physics, paint-only caret blink (0 tree rebuilds), hover filtering, and async_net lifecycle
    motion::reset();
    // 1. Caret blink triggers paint_dirty ONLY (tree_dirty stays false -> zero full-tree rebuilds!)
    let tr0 = motion::tick_frame(0, 0, 100, false, true, false);
    assert(!tr0.tree_dirty && !tr0.animating);
    let tr1 = motion::tick_frame(0, 0, 600, false, true, false);
    assert(!tr1.tree_dirty && tr1.paint_dirty && !motion::engine.caret_on);
    // 2. Static canvas hover does NOT trigger tree rebuilds
    let tr_static = motion::tick_frame(230, 0, 650, false, true, false);
    assert(!tr_static.tree_dirty && !tr_static.animating);
    // 3. KUI Switch spring glides smoothly 0 -> mid -> 1, stretches when pressed, settles to idle
    motion::advance_clock(1000, false);
    let sw0, st0 = motion::sample_switch(595, false, false);
    assert(sw0 == 0.0 && st0 == 0.0 && !motion::engine.animating);
    motion::advance_clock(1016, false);
    let sw1, st1 = motion::sample_switch(595, true, true);
    assert(motion::engine.animating);
    motion::advance_clock(1120, false);
    let sw_mid, st_mid = motion::sample_switch(595, true, true);
    assert(sw_mid > 0.25 && sw_mid < 0.96 && st_mid > 0.35);
    motion::advance_clock(1200, false);
    let _, _ = motion::sample_switch(595, true, false);
    motion::advance_clock(2400, false);
    let sw_end, st_end = motion::sample_switch(595, true, false);
    assert(sw_end == 1.0 && st_end == 0.0 && !motion::engine.animating);
    // 4. Reduced motion snaps immediately with zero animation frames
    motion::advance_clock(2500, true);
    let sw_rm, _ = motion::sample_switch(595, false, false);
    assert(sw_rm == 0.0 && !motion::engine.animating);
    // 5. KUI Liquid-Glass Asymmetric Segmented Stretch (leading edge fast, trailing edge elastic)
    motion::advance_clock(3000, false);
    let gx0, gw0, gst0 = motion::sample_glass_seg(motion::engine.seg_theme, 0.0, 2.0, 64.0);
    assert(gx0 == 2.0 && gw0 == 64.0 && gst0 == 0.0);
    motion::advance_clock(3016, false);
    let _, _, _ = motion::sample_glass_seg(motion::engine.seg_theme, 2.0, 2.0, 64.0);
    motion::advance_clock(3110, false);
    let gx_mid, gw_mid, gst_mid = motion::sample_glass_seg(motion::engine.seg_theme, 2.0, 2.0, 64.0);
    assert(gx_mid > 2.0 && gx_mid < 130.0 && gw_mid > 68.0 && gst_mid > 0.08 && motion::engine.animating);
    motion::advance_clock(4600, false);
    let gx_end, gw_end, gst_end = motion::sample_glass_seg(motion::engine.seg_theme, 2.0, 2.0, 64.0);
    assert(gx_end > 129.5 && gx_end < 130.5 && gw_end > 63.5 && gw_end < 64.5 && gst_end < 0.01 && !motion::engine.animating);
    // 6. KUI Drawer open/close + begin_render() deterministic idle settle (0% CPU at rest)
    motion::advance_clock(4700, false);
    let d_open = motion::follow_transition(motion::engine.drawer, true, motion::OMEGA_SMOOTH, motion::OMEGA_FAST);
    assert(d_open >= 0.0 && motion::engine.animating);
    motion::advance_clock(4840, false);
    let d_mid = motion::follow_transition(motion::engine.drawer, true, motion::OMEGA_SMOOTH, motion::OMEGA_FAST);
    assert(d_mid > 0.35 && d_mid < 0.98);
    motion::begin_render();
    motion::advance_clock(6500, false);
    let d_settled = motion::follow_transition(motion::engine.drawer, true, motion::OMEGA_SMOOTH, motion::OMEGA_FAST);
    assert(d_settled == 1.0 && !motion::engine.animating);
    let tr_idle = kchat_ui::tick_motion_split(0, 0, 6516, false, true, false);
    assert(!tr_idle.tree_dirty && !tr_idle.animating);
    // 7. KUI Message Arrival Fade + Upward Rise (160ms, no false trigger on conversation switch)
    motion::advance_clock(7000, false);
    motion::sync_thread_tail("peer-1", 1, 5, 1001);
    assert(motion::sample_msg_enter(1001) == 1.0);
    motion::advance_clock(7020, false);
    motion::sync_thread_tail("peer-1", 1, 6, 1002);
    motion::advance_clock(7080, false);
    let me_mid = motion::sample_msg_enter(1002);
    assert(me_mid > 0.15 && me_mid < 0.95 && motion::engine.animating);
    motion::advance_clock(7250, false);
    assert(motion::sample_msg_enter(1002) == 1.0 && !motion::engine.animating);
    // Switching conversations must NOT trigger arrival fade on existing history
    motion::advance_clock(7300, false);
    motion::sync_thread_tail("peer-2", 1, 10, 2001);
    assert(motion::sample_msg_enter(2001) == 1.0);
    // 8. KUI Smooth Wheel Scroll + 900ms Auto-Hiding Overlay Scrollbar (PAINT-ONLY: zero tree rebuild!)
    motion::advance_clock(8000, false);
    let _ = motion::push_scroll_wheel(230, 0.0, 96.0, 8000, false);
    let tr_sc = kchat_ui::tick_motion_split(0, 0, 8040, false, true, false);
    assert(tr_sc.scroll_dirty && tr_sc.paint_dirty && !tr_sc.tree_dirty && tr_sc.animating);
    assert(motion::scroll_bar_alpha(230) > 0.15);
    let tr_sc_end = kchat_ui::tick_motion_split(0, 0, 9600, false, true, false);
    assert(!tr_sc_end.tree_dirty);
    let tr_sc_gone = kchat_ui::tick_motion_split(0, 0, 10800, false, true, false);
    assert(!tr_sc_gone.tree_dirty && motion::scroll_bar_alpha(230) == 0.0);
    // 9. KUI Toast smooth 160ms exit retention
    motion::advance_clock(11000, false);
    let _ = motion::sample_toast("Saved");
    motion::advance_clock(11800, false);
    let ta_on = motion::sample_toast("Saved");
    assert(ta_on > 0.95);
    motion::advance_clock(11816, false);
    let _ = motion::sample_toast("");
    motion::advance_clock(11880, false);
    let ta_exit = motion::sample_toast("");
    assert(ta_exit > 0.05 && ta_exit < 0.95 && motion::engine.last_toast[..] == "Saved");
    motion::advance_clock(12600, false);
    let ta_gone = motion::sample_toast("");
    assert(ta_gone == 0.0 && motion::engine.last_toast.len == 0);
    // 10. KUI Workspace Nav Crossfade & Contact Detail Crossfade settle to 0% idle CPU
    motion::advance_clock(13000, false);
    assert(motion::sample_nav_fade(chat_state::NAV_CHATS) == 1.0);
    motion::advance_clock(13016, false);
    let _ = motion::sample_nav_fade(chat_state::NAV_CONTACTS);
    motion::advance_clock(13060, false);
    let nf_mid = motion::sample_nav_fade(chat_state::NAV_CONTACTS);
    assert(nf_mid > 0.10 && nf_mid < 0.98 && motion::engine.animating);
    motion::begin_render();
    motion::advance_clock(13800, false);
    assert(motion::sample_nav_fade(chat_state::NAV_CONTACTS) == 1.0 && !motion::engine.animating);
    // Contact card crossfade
    assert(motion::sample_contact_fade(101) == 1.0);
    motion::advance_clock(13820, false);
    let _ = motion::sample_contact_fade(202);
    motion::advance_clock(13860, false);
    let cf_mid = motion::sample_contact_fade(202);
    assert(cf_mid > 0.10 && cf_mid < 0.98 && motion::engine.animating);
    motion::begin_render();
    motion::advance_clock(14600, false);
    assert(motion::sample_contact_fade(202) == 1.0 && !motion::engine.animating);
    // 11. KUI Reaction Pill Tactile Kick decays cleanly over 220ms
    motion::advance_clock(15000, false);
    motion::kick_reaction("m-1", "+1");
    motion::advance_clock(15050, false);
    let rk_mid = motion::sample_reaction_kick("m-1", "+1");
    assert(rk_mid > 0.30 && rk_mid < 0.95 && motion::engine.animating);
    motion::begin_render();
    motion::advance_clock(15300, false);
    assert(motion::sample_reaction_kick("m-1", "+1") == 0.0 && !motion::engine.animating);
    // 12. KUI Multi-Select Bar, Send Readiness & Emoji Tab glide + settle cleanly
    motion::advance_clock(16000, false);
    let _ = motion::follow_transition(motion::engine.send_ready, true, motion::OMEGA_FAST, motion::OMEGA_FAST);
    let _ = motion::follow_transition(motion::engine.multi_bar, true, motion::OMEGA_SNAPPY, motion::OMEGA_FAST);
    let _ = motion::follow_scalar(motion::engine.face_tab, 18.0, 0.22);
    motion::advance_clock(16060, false);
    let sr_mid = motion::follow_transition(motion::engine.send_ready, true, motion::OMEGA_FAST, motion::OMEGA_FAST);
    let ft_mid = motion::follow_scalar(motion::engine.face_tab, 67.0, 0.22);
    assert(sr_mid > 0.15 && sr_mid < 0.99 && ft_mid >= 18.0 && motion::engine.animating);
    motion::begin_render();
    motion::advance_clock(17200, false);
    assert(motion::follow_transition(motion::engine.send_ready, true, motion::OMEGA_FAST, motion::OMEGA_FAST) == 1.0);
    assert(motion::follow_transition(motion::engine.multi_bar, true, motion::OMEGA_SNAPPY, motion::OMEGA_FAST) == 1.0);
    let ft_end = motion::follow_scalar(motion::engine.face_tab, 67.0, 0.22);
    assert(ft_end > 66.5 && !motion::engine.animating);
    motion::reset();

    // 13. Sidebar & Composer resize clamping, floating popover alignment, menu icons, and click-through guards
    {
        var rs = chat_state::KChatState { .. };
        chat_state::seed_demo_state(rs);
        rs.dark = true;
        var rtree = kgpui::Tree { .. };
        var rstate = kgpui::State { .. };
        var rui = kgpui::Elements { .. };
        let vp = kgpui::Rect { 0, 0, 1491, 1051 };
        // Sidebar bounds & over-drag clamping (absolute max 400dp, dynamic viewport clamp on narrow window)
        let smin, smax = kchat_ui::sidebar_bounds(1491.0);
        assert(smin == 240.0 && smax == 400.0);
        let _, smax_narrow = kchat_ui::sidebar_bounds(820.0);
        assert(smax_narrow == 340.0);
        rs.sidebar_width = 360;
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, rs, kchat_ui::FLD_COMPOSER, 1.0));
        assert(bounds_of(rtree, 201).w == 360.0);
        rs.sidebar_width = 900;
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, rs, kchat_ui::FLD_COMPOSER, 1.0));
        assert(bounds_of(rtree, 201).w == 400.0);
        rs.sidebar_width = 100;
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, rs, kchat_ui::FLD_COMPOSER, 1.0));
        assert(bounds_of(rtree, 201).w == 240.0);
        // Contacts sidebar also respects sidebar_width and exposes divider 318
        rs.nav = chat_state::NAV_CONTACTS;
        rs.sidebar_width = 350;
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, rs, kchat_ui::FLD_NONE, 1.0));
        assert(bounds_of(rtree, 301).w == 350.0 && bounds_of(rtree, 318).w >= 1.0);
        // Composer vertical resize bounds & floating popover tracking (zero overlap)
        rs.nav = chat_state::NAV_CHATS;
        rs.sidebar_width = 0;
        let cmin, cmax = kchat_ui::composer_bounds(1051.0);
        assert(cmin == 108.0 && cmax == 320.0);
        let _, cmax_short = kchat_ui::composer_bounds(480.0);
        assert(cmax_short == 252.0);
        rs.composer_height = 240;
        rs.faces_open = true;
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, rs, kchat_ui::FLD_COMPOSER, 1.0));
        let comp_box = bounds_of(rtree, 239);
        let handle_box = bounds_of(rtree, 2389);
        let face_box = bounds_of(rtree, 24001);
        assert(comp_box.h == 240.0 && handle_box.w == comp_box.w && handle_box.y == comp_box.y);
        assert(face_box.y + face_box.h <= comp_box.y);
        rs.composer_height = 900;
        rs.faces_open = false;
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, rs, kchat_ui::FLD_COMPOSER, 1.0));
        assert(bounds_of(rtree, 239).h == 320.0);
        rs.composer_height = 40;
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, rs, kchat_ui::FLD_COMPOSER, 1.0));
        assert(bounds_of(rtree, 239).h == 108.0);
        // An untouched composer grows for wrapped/newline input and remains
        // bounded by the viewport-safe maximum.
        rs.composer_height = 0;
        rs.in_composer = "first line\nsecond line";
        assert(kchat_ui::composer_text_rows(rs.in_composer[..], 1000.0) == 2);
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, rs, kchat_ui::FLD_COMPOSER, 1.0));
        assert(bounds_of(rtree, 239).h > 116.0 && bounds_of(rtree, 239).h <= 320.0);
        rs.in_composer.clear();
        // QuickMenu & ContextMenu vector icon slots present and inside bounds
        rs.quick_open = true;
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, rs, kchat_ui::FLD_NONE, 1.0));
        assert(bounds_of(rtree, 91901).w == 15.0 && bounds_of(rtree, 91902).w == 15.0 && bounds_of(rtree, 91903).w == 15.0);
        assert(click_node(drv, app, rtree, keymap, contexts, router, rui, 29004) == kchat_ui::ACT_OPEN_FAVORITES);
        rs.quick_open = false;
        rs.menu_target = rs.conversations[0].target_id;
        rs.menu_channel = rs.conversations[0].channel_type;
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, rs, kchat_ui::FLD_NONE, 1.0));
        assert(bounds_of(rtree, 90904).w == 15.0 && bounds_of(rtree, 90905).w == 15.0 && bounds_of(rtree, 90908).w == 15.0);
        // AuthServerPanel click-through guard (clicking non-interactive header inside popover must NOT close it)
        var auth_st = chat_state::KChatState { .. };
        auth_st.show_server_cfg = true;
        var af = kchat_ui::FLD_NONE;
        assert(kchat_ui::render_kchat(rui, rtree, rstate, vp, auth_st, af, 1.0));
        let keep_act = click_node(drv, app, rtree, keymap, contexts, router, rui, 4014);
        assert(keep_act == kchat_ui::ACT_SRV_PANEL_KEEP);
        let _ = kchat_ui::handle_action(auth_st, wsc, af, keep_act);
        assert(auth_st.show_server_cfg);
        // Preferences round-trip for sidebar_width and composer_height
        var pdir: u8[>..] = [];
        assert(create_temp_dir("kchat-resize-", pdir));
        defer { let _ = remove_dir_all(pdir[..]); }
        let p_in = preferences::Desktop { sidebar_width: 344, composer_height: 216, .. };
        var p_out = preferences::Desktop { .. };
        assert(preferences::save(pdir[..], p_in) && preferences::load(pdir[..], p_out));
        assert(p_out.sidebar_width == 344 && p_out.composer_height == 216);
    }

    // 14. Notification rules matrix (foreground/background, DND, mute, mention-only, privacy, sound preview, clickable banner, 12-field sync)
    {
        var ns = chat_state::KChatState { .. };
        chat_state::seed_demo_state(ns);
        ns.window_focused = true;
        var nwsc = ws_client::WsClient { .. };
        var naf: i32 = kchat_ui::FLD_COMPOSER;
        // Helper: incoming DM on active conversation while focused -> no notification
        var ev_active = ws_client::WsEvent { kind: ws_client::EV_INCOMING_MSG, .. };
        ev_active.down_msg.channel_type = 1;
        ev_active.down_msg.target_id.append("bob");
        ev_active.down_msg.sender_id.append("bob");
        ev_active.down_msg.sender_name.append("Bob");
        ev_active.down_msg.msg_id.append("n-1");
        ev_active.down_msg.msg_type.append(message::MSG_TEXT);
        ev_active.down_msg.msg_content.append("{\"content\":\"active msg\"}");
        ev_active.down_msg.msg_time = 1730000100000;
        chat_state::handle_ws_event(ns, nwsc, ev_active);
        assert(!ns.notify_event_pending && ns.notify_banner_until == 0);
        // Same active conversation while window unfocused -> fires notification + bounce
        let initial_unread = chat_state::status_unread(ns);
        ns.window_focused = false;
        ev_active.down_msg.msg_id.clear(); ev_active.down_msg.msg_id.append("n-2");
        ev_active.down_msg.msg_content.clear(); ev_active.down_msg.msg_content.append("{\"content\":\"bg ping\"}");
        chat_state::handle_ws_event(ns, nwsc, ev_active);
        assert(ns.notify_event_pending && ns.notify_event_bounce && ns.notify_title[..] == "Bob" && ns.notify_body[..] == "bg ping");
        assert(chat_state::status_unread(ns) == initial_unread + 1);
        ns.notify_dock_badge = false;
        assert(chat_state::status_unread(ns) == 0);
        ns.notify_dock_badge = true;
        // Foreground window on DIFFERENT conversation -> banner clickable, no dock bounce
        ns.window_focused = true;
        ns.notify_event_pending = false;
        ns.notify_event_bounce = false;
        ns.notify_banner_until = 0;
        var ev_grp = ws_client::WsEvent { kind: ws_client::EV_INCOMING_MSG, .. };
        ev_grp.down_msg.channel_type = 2;
        ev_grp.down_msg.target_id.append("grp_core");
        ev_grp.down_msg.group_name.append("Kense Core");
        ev_grp.down_msg.sender_id.append("bob");
        ev_grp.down_msg.sender_name.append("Bob");
        ev_grp.down_msg.msg_id.append("n-3");
        ev_grp.down_msg.msg_type.append(message::MSG_TEXT);
        ev_grp.down_msg.msg_content.append("{\"content\":\"release ready\"}");
        ev_grp.down_msg.msg_time = 1730000101000;
        chat_state::handle_ws_event(ns, nwsc, ev_grp);
        assert(ns.notify_event_pending && !ns.notify_event_bounce && ns.notify_banner_until > 0 && ns.notify_channel == 2 && ns.notify_target[..] == "grp_core");
        // Render NotifyBanner (114) and click it -> jumps directly to grp_core and dismisses banner
        var ntree = kgpui::Tree { .. };
        var nstate = kgpui::State { .. };
        var nui = kgpui::Elements { .. };
        assert(kchat_ui::render_kchat(nui, ntree, nstate, kgpui::Rect { 0, 0, 1120, 740 }, ns, naf, 1.0));
        assert(bounds_of(ntree, 114).w == 304.0);
        let jump_act = click_node(drv, app, ntree, keymap, contexts, router, nui, 1143);
        assert(jump_act == kchat_ui::ACT_OPEN_NOTIFY);
        assert(kchat_ui::handle_action(ns, nwsc, naf, jump_act));
        assert(ns.active_ch_type == 2 && ns.active_target[..] == "grp_core" && ns.notify_banner_until == 0);
        // Global DND suppresses notifications
        ns.window_focused = false;
        ns.notify_dnd = true;
        ns.notify_event_pending = false;
        ev_active.down_msg.msg_id.clear(); ev_active.down_msg.msg_id.append("n-4");
        chat_state::handle_ws_event(ns, nwsc, ev_active);
        assert(!ns.notify_event_pending);
        ns.notify_dnd = false;
        // Per-conversation mute suppresses that conversation
        for ci in ns.conversations.len {
            if ns.conversations[ci].target_id[..] == "bob" { ns.conversations[ci].undisturb = true; }
        }
        ev_active.down_msg.msg_id.clear(); ev_active.down_msg.msg_id.append("n-5");
        chat_state::handle_ws_event(ns, nwsc, ev_active);
        assert(!ns.notify_event_pending);
        for ci in ns.conversations.len {
            if ns.conversations[ci].target_id[..] == "bob" { ns.conversations[ci].undisturb = false; }
        }
        // Group mention-only: normal group msg suppressed, @all fires
        ns.notify_mention_only = true;
        ev_grp.down_msg.msg_id.clear(); ev_grp.down_msg.msg_id.append("n-6");
        chat_state::handle_ws_event(ns, nwsc, ev_grp);
        assert(!ns.notify_event_pending);
        ev_grp.down_msg.msg_id.clear(); ev_grp.down_msg.msg_id.append("n-7");
        ev_grp.down_msg.msg_content.clear(); ev_grp.down_msg.msg_content.append("{\"content\":\"@所有人 请查看\",\"mention_all\":true}");
        chat_state::handle_ws_event(ns, nwsc, ev_grp);
        assert(ns.notify_event_pending && find(ns.notify_subtitle[..], "@全体") >= 0);
        // Privacy preview off hides message body and sender
        ns.notify_preview = false;
        ns.notify_event_pending = false;
        ev_active.down_msg.msg_id.clear(); ev_active.down_msg.msg_id.append("n-8");
        ev_active.down_msg.msg_content.clear(); ev_active.down_msg.msg_content.append("{\"content\":\"top secret\"}");
        chat_state::handle_ws_event(ns, nwsc, ev_active);
        assert(ns.notify_event_pending && ns.notify_title[..] == "KChat" && find(ns.notify_body[..], "secret") < 0);
        // ACT_CYCLE_SOUND previews sound WITHOUT firing a message notification banner
        ns.notify_event_pending = false;
        ns.sound_preview_pending = false;
        assert(kchat_ui::handle_action(ns, nwsc, naf, kchat_ui::ACT_CYCLE_SOUND));
        assert(ns.sound_preview_pending && !ns.notify_event_pending && ns.notify_sound_name[..] == "Pop");
        // ACT_TEST_NOTIFY triggers forced OS banner + in-app banner + sound preview
        ns.sound_preview_pending = false;
        assert(kchat_ui::handle_action(ns, nwsc, naf, kchat_ui::ACT_TEST_NOTIFY));
        assert(ns.notify_event_pending && ns.notify_event_force_os && ns.sound_preview_pending && ns.notify_banner_until > 0);
        // Full 12-field settings JSON sync round-trip
        var src_st = chat_state::KChatState {
            modified_return:   true, dark: false, accent: theme::ACCENT_ROSE,
            notify_sound:      false, notify_dnd: true, theme_mode: 2,
            font_size_level:   2, compact_density: true, notify_preview: false,
            notify_dock_badge: false, notify_mention_only: true, ..
        };
        src_st.notify_sound_name.clear(); src_st.notify_sound_name.append("Ping");
        var spayload: u8[>..] = [];
        chat_state::build_settings_payload(src_st, spayload);
        var wrapped: u8[>..] = [];
        wrapped.append("{\"data\":{\"settings\":");
        wrapped.append(spayload[..]);
        wrapped.append("}}");
        var dst_st = chat_state::KChatState { .. };
        chat_state::apply_settings_pull_raw(dst_st, wrapped[..]);
        assert(!dst_st.notify_sound && dst_st.notify_dnd && !dst_st.notify_preview &&
               !dst_st.notify_dock_badge && dst_st.notify_mention_only &&
               dst_st.notify_sound_name[..] == "Ping" && dst_st.modified_return &&
               !dst_st.dark && dst_st.accent == theme::ACCENT_ROSE &&
               dst_st.theme_mode == 2 && dst_st.font_size_level == 2 && dst_st.compact_density);
    }

    // 14c. GitHub Releases update UI state machine (ActivityBar update icon & popover)
    {
        var ust = chat_state::KChatState { .. };
        chat_state::seed_demo_state(ust);
        var af: i32 = kchat_ui::FLD_NONE;
        var uwsc = ws_client::WsClient { .. };
        assert(kchat_ui::handle_action(ust, uwsc, af, kchat_ui::ACT_CHECK_UPDATE));
        assert(ust.update_state == chat_state::UPD_CHECKING && ust.update_check_pending);
        ust.update_state = chat_state::UPD_AVAILABLE;
        ust.update_release.has_update = true;
        ust.update_release.latest_version = "0.2.2";
        ust.update_release.asset_name = "KChat-v0.2.2-darwin-arm64.tar.gz";
        var uui = kgpui::Elements { .. };
        var utree = kgpui::Tree { .. };
        var udrv = kgpui::TestDriver { .. };
        var uapp = kgpui::App<i64> { .. };
        var ukm = kgpui::Keymap { .. };
        var uctx = kgpui::KeyContexts { .. };
        var urtr = kgpui::KeyRouter { .. };
        assert(kchat_ui::render_kchat(uui, utree, udrv.state, kgpui::Rect { 0, 0, 1280, 820 }, ust, af, 2.0));
        assert(bounds_of(utree, 104).h > 0);
        // Real click on ActivityBar update icon (104) must open & toggle UpdatePopover (no collision with ACT_ROW_OPEN)
        let upd_click_act = click_node(udrv, uapp, utree, ukm, uctx, urtr, uui, 104);
        assert(upd_click_act == kchat_ui::ACT_TOGGLE_UPDATE_POPOVER && upd_click_act != kchat_ui::ACT_ROW_OPEN);
        assert(kchat_ui::handle_action(ust, uwsc, af, upd_click_act));
        assert(ust.update_popover_open);
        assert(kchat_ui::render_kchat(uui, utree, udrv.state, kgpui::Rect { 0, 0, 1280, 820 }, ust, af, 2.0));
        assert(bounds_of(utree, 29501).w > 0 && bounds_of(utree, 29518).w > 0);
        assert(kchat_ui::handle_action(ust, uwsc, af, upd_click_act));
        assert(!ust.update_popover_open);
        assert(kchat_ui::handle_action(ust, uwsc, af, kchat_ui::ACT_INSTALL_UPDATE));
        assert(ust.update_state == chat_state::UPD_DOWNLOADING && ust.update_apply_pending && ust.update_popover_open);
        ust.update_state = chat_state::UPD_READY_RESTART;
        assert(kchat_ui::render_kchat(uui, utree, udrv.state, kgpui::Rect { 0, 0, 1280, 820 }, ust, af, 2.0));
        assert(bounds_of(utree, 106).w > 0 && bounds_of(utree, 29518).w > 0);
        assert(kchat_ui::handle_action(ust, uwsc, af, kchat_ui::ACT_RESTART_UPDATED));
        assert(ust.update_restart_pending);
        assert(kchat_ui::handle_action(ust, uwsc, af, kchat_ui::ACT_DISMISS_UPDATE));
        assert(!ust.update_popover_open);

        // Regression: sending a message must clear persisted draft on disk so restart never resurrects sent text
        var ddir_tmp: u8[>..] = [];
        assert(os::create_temp_dir("kchat-draft-send-", ddir_tmp));
        defer { let _ = os::remove_dir_all(ddir_tmp[..]); };
        var dst_send = chat_state::KChatState { .. };
        chat_state::seed_demo_state(dst_send);
        dst_send.in_composer.append("already-sent-message");
        dst_send.drafts_dirty = true;
        var sd1 = preferences::SavedDrafts { .. };
        chat_state::export_drafts(dst_send, sd1);
        assert(preferences::save_drafts(ddir_tmp[..], sd1));
        dst_send.drafts_dirty = false;
        assert(chat_state::send_composer(dst_send, uwsc));
        assert(dst_send.in_composer.len == 0 && dst_send.drafts_dirty);
        var sd2 = preferences::SavedDrafts { .. };
        chat_state::export_drafts(dst_send, sd2);
        assert(preferences::save_drafts(ddir_tmp[..], sd2));
        var sd_reloaded = preferences::SavedDrafts { .. };
        assert(preferences::load_drafts(ddir_tmp[..], sd_reloaded));
        var dst_reopen = chat_state::KChatState { .. };
        chat_state::seed_demo_state(dst_reopen);
        chat_state::import_drafts(dst_reopen, sd_reloaded);
        let cur_t = dst_reopen.active_target;
        let cur_ch = dst_reopen.active_ch_type;
        chat_state::select_conversation(dst_reopen, uwsc, cur_t[..], cur_ch);
        assert(dst_reopen.in_composer.len == 0);

        // macOS Menu Bar template icon: colorless K glyph (RGB=0, transparent corners, non-empty centered alpha)
        var tray_k: u8[>..] = [];
        window_frame::render_macos_tray_k_template(tray_k, 44);
        assert(tray_k.len == 44 * 44 * 4);
        assert(tray_k[3] == 0 && tray_k[(44 * 44 - 1) * 4 + 3] == 0);
        var opaque_px: i64 = 0;
        var min_y:     i64 = 44;
        var max_y:     i64 = -1;
        for pi in (44 * 44) {
            assert(tray_k[pi * 4] == 0 && tray_k[pi * 4 + 1] == 0 && tray_k[pi * 4 + 2] == 0);
            if tray_k[pi * 4 + 3] > 200 {
                opaque_px += 1;
                let py = pi / 44;
                if py < min_y { min_y = py; }
                if py > max_y { max_y = py; }
            }
        }
        assert(opaque_px > 180 && opaque_px < 650 && min_y >= 7 && max_y <= 36);

        // System tray unread badge: zero keeps the original icon, while
        // positive counts add a red badge and renderer-independent white glyphs.
        var tray_plain: u8[>..] = [];
        window_frame::render_tray_badge(tray_k[..], 44, 0, tray_plain);
        assert(tray_plain.len == tray_k.len);
        for pi in tray_k.len { assert(tray_plain[pi] == tray_k[pi]); }
        var tray_badge: u8[>..] = [];
        window_frame::render_tray_badge(tray_k[..], 44, 7, tray_badge);
        assert(tray_badge.len == tray_k.len);
        var red_px:   i64 = 0;
        var white_px: i64 = 0;
        for pi in 44 * 44 {
            if tray_badge[pi * 4] == 0xe5 && tray_badge[pi * 4 + 1] == 0x39 && tray_badge[pi * 4 + 2] == 0x35 { red_px += 1; }
            if tray_badge[pi * 4] == 0xff && tray_badge[pi * 4 + 1] == 0xff && tray_badge[pi * 4 + 2] == 0xff && tray_badge[pi * 4 + 3] == 0xff { white_px += 1; }
        }
        assert(red_px > 20 && white_px > 4);
        var small: u8[>..] = [];
        small.resize(32 * 32 * 4, 0);
        window_frame::render_tray_badge(small[..], 32, 99, tray_plain);
        window_frame::render_tray_badge(small[..], 32, 100, tray_badge);
        assert(tray_plain[..] != tray_badge[..]);
        window_frame::render_tray_badge(small[..], 32, 999, tray_plain);
        assert(tray_plain[..] == tray_badge[..]);
        window_frame::render_tray_badge(small[..], 32, 0, tray_badge);
        assert(tray_badge[..] == small[..]);

        // WeChat-aligned dark photo lightbox: full-viewport stage, zoom/reset/rotate, copy & save toolbar
        var lbst = chat_state::KChatState { .. };
        chat_state::seed_demo_state(lbst);
        lbst.modal = chat_state::MODAL_ATTACHMENT;
        lbst.attachment_mid = "msg_photo_1";
        lbst.attachment_name = "sample.png";
        lbst.attachment_image = true;
        lbst.attachment_bytes.resize(2048, 1);
        chat_state::reset_photo_view(lbst);
        assert(lbst.photo_zoom == 100 && lbst.photo_rot == 0);
        assert(kchat_ui::render_kchat(uui, utree, udrv.state, kgpui::Rect { 0, 0, 1280, 820 }, lbst, af, 2.0));
        assert(bounds_of(utree, 28001).w == 1280.0 && bounds_of(utree, 28001).h == 820.0);
        assert(bounds_of(utree, 28007).h > 0 && bounds_of(utree, 28036).w > 0 && bounds_of(utree, 28037).w > 0 && bounds_of(utree, 28010).w > 0);
        let lb_close_action = click_node(udrv, uapp, utree, ukm, uctx, urtr, uui, 28005);
        assert(lb_close_action == kchat_ui::ACT_MODAL_CLOSE);
        assert(kchat_ui::handle_action(lbst, uwsc, af, lb_close_action) && lbst.modal == chat_state::MODAL_NONE);
        lbst.modal = chat_state::MODAL_ATTACHMENT;
        assert(kchat_ui::handle_action(lbst, uwsc, af, kchat_ui::ACT_PHOTO_ZOOM_IN));
        assert(lbst.photo_zoom == 125);
        assert(kchat_ui::handle_action(lbst, uwsc, af, kchat_ui::ACT_PHOTO_ROTATE));
        assert(lbst.photo_rot == 1);
        assert(kchat_ui::handle_action(lbst, uwsc, af, kchat_ui::ACT_PHOTO_ZOOM_RESET));
        assert(lbst.photo_zoom == 100 && lbst.photo_pan_x == 0.0 && lbst.photo_pan_y == 0.0);
        assert(kchat_ui::handle_action(lbst, uwsc, af, kchat_ui::ACT_PHOTO_ZOOM_RESET));
        assert(lbst.photo_zoom == 200);
        assert(chat_state::clamp_photo_zoom(10) == 25 && chat_state::clamp_photo_zoom(999) == 400);

        // Screen Recording permission guidance modal + non-blocking inline upload progress bar
        var upst = chat_state::KChatState { .. };
        chat_state::seed_demo_state(upst);
        upst.attachment_sending = true;
        upst.att_upload_name = "screenshot.png";
        upst.att_upload_target = upst.active_target;
        upst.att_upload_channel = upst.active_ch_type;
        upst.att_upload_pct = 55;
        upst.att_upload_sent = 1100000;
        upst.att_upload_total = 2000000;
        upst.att_upload_bps = 850000;
        assert(kchat_ui::render_kchat(uui, utree, udrv.state, kgpui::Rect { 0, 0, 1280, 820 }, upst, af, 2.0));
        assert(bounds_of(utree, 24950).h > 0 && bounds_of(utree, 24955).w > 0);
        upst.modal = chat_state::MODAL_SCREEN_PERM;
        assert(kchat_ui::render_kchat(uui, utree, udrv.state, kgpui::Rect { 0, 0, 1280, 820 }, upst, af, 2.0));
        assert(bounds_of(utree, 29701).w > 0 && bounds_of(utree, 29710).w > 0);
        upst.screen_access_requested = true;
        assert(kchat_ui::render_kchat(uui, utree, udrv.state, kgpui::Rect { 0, 0, 1280, 820 }, upst, af, 2.0));
        assert(bounds_of(utree, 29711).w > 0);
        for i in 3 {
            upst.modal = chat_state::MODAL_MIC_PERM + (i as! i32);
            assert(kchat_ui::render_kchat(uui, utree, udrv.state, kgpui::Rect { 0, 0, 1280, 820 }, upst, af, 2.0));
            assert(bounds_of(utree, 29710).w > 0);
        }
    }

    // 15. Rich message text (@mentions + bold/strike/code/URL + edited) & 60-frame render budget benchmark
    {
        var ps = chat_state::KChatState { .. };
        chat_state::seed_demo_state(ps);
        ps.active_ch_type = 2;
        ps.active_target = "grp_core";
        ps.active_title = "Kense Core";
        ps.conversations.clear();
        for ci in 40 {
            var c = chat_state::ConversationItem { channel_type: 1, sort_time: 1730000000000 - ci * 1000, unread_count: if ci % 5 == 0 { 2 } else { 0 }, .. };
            var cid_buf: u8[>..] = []; format(cid_buf, "peer_", ci); chat_state::set128(c.target_id, cid_buf[..]);
            var ttl_buf: u8[>..] = []; format(ttl_buf, "Peer ", ci); chat_state::set128(c.title, ttl_buf[..]);
            chat_state::set256(c.preview, "Latest preview message for perf check");
            ps.conversations.push(c);
        }
        ps.messages.clear();
        for mi in 60 {
            var m = chat_state::ChatMessage {
                channel_type: 2,
                msg_time:     1730000000000 + mi * 60000,
                msg_seq:      mi + 1,
                is_send:      (mi % 2 == 0),
                is_edited:    (mi % 7 == 0),
                ..
            };
            var mid_buf: u8[>..] = []; format(mid_buf, "perf-m-", mi); chat_state::set128(m.msg_id, mid_buf[..]);
            m.conv_target = ps.active_target;
            chat_state::set128(m.sender_id, if mi % 2 == 0 { "alice" } else { "bob" });
            chat_state::set128(m.sender_name, if mi % 2 == 0 { "Alice" } else { "Bob" });
            chat_state::set64(m.msg_type, message::MSG_TEXT);
            if mi % 3 == 0 {
                m.text.append("@Alice @Bob @所有人 **发布确认** ~~旧方案~~ `make e2e` https://kense.dev");
            } else if mi % 3 == 1 {
                m.text.append("Normal Chinese & English message check 端到端性能验证 12345");
            } else {
                m.text.append("@Carol 请 review `db_dialect.k` 的 PostgreSQL 适配层");
            }
            ps.messages.push(m);
        }
        var pui = kgpui::Elements { .. };
        var ptree = kgpui::Tree { .. };
        var pstate = kgpui::State { .. };
        let pvp = kgpui::Rect { 0, 0, 1280, 820 };
        // Warmup frame
        assert(kchat_ui::render_kchat(pui, ptree, pstate, pvp, ps, kchat_ui::FLD_COMPOSER, 2.0));
        // Count the actual message rows so the benchmark cannot silently render only the sidebar.
        var rendered_rows: i64 = 0;
        for node in ptree.nodes {
            if node.id >= 100000 && node.id < 100000 + 60 * 16 && (node.id - 100000) % 16 == 0 { rendered_rows += 1; }
        }
        assert(rendered_rows == 60 && ps.conversations.len == 40);
        let t0 = time::monotonic_ns();
        for _ in 60 {
            assert(kchat_ui::render_kchat(pui, ptree, pstate, pvp, ps, kchat_ui::FLD_COMPOSER, 2.0));
        }
        let elapsed_ns = time::monotonic_ns() - t0;
        let elapsed_ms = elapsed_ns / 1000000;
        let avg_x100 = (elapsed_ns / 60) / 10000;
        var perf_msg: u8[>..] = [];
        format(perf_msg, "ui_test: 60-frame rich-chat benchmark (40 convs + 60 @mention/rich msgs) = ",
               elapsed_ms, "ms total (", avg_x100 / 100, ".", if avg_x100 % 100 < 10 { "0" } else { "" }, avg_x100 % 100, "ms/frame)\n");
        print(perf_msg[..]);
        assert(elapsed_ms < 960); // 60 frames must stay strictly under 16ms/frame budget
    }

    // 16. Popover & modal native Gaussian BoxShadow elevation (light + dark, zero banded shadow rects)
    {
        var sh_st = chat_state::KChatState { .. };
        chat_state::seed_demo_state(sh_st);
        var sh_ui = kgpui::Elements { .. };
        var sh_tree = kgpui::Tree { .. };
        var sh_state = kgpui::State { .. };
        var sh_scene = kgpui::Scene { .. };
        let sh_vp = kgpui::Rect { 0, 0, 1120, 740 };
        for mode in 2 {
            sh_st.dark = (mode == 1);
            sh_st.nav = chat_state::NAV_CHATS;
            sh_st.quick_open = true;
            sh_st.modal = chat_state::MODAL_NONE;
            assert(kchat_ui::render_kchat(sh_ui, sh_tree, sh_state, sh_vp, sh_st, kchat_ui::FLD_NONE, 1.0));
            for n in sh_tree.nodes { assert(n.id != 28990 && n.id != 28991 && n.id != 28992); }
            assert(bounds_of(sh_tree, 29001).w > 100);
            assert(sh_ui.paint_elements(sh_tree, sh_state, sh_scene));
            assert(sh_ui.shadows.len == 2 && sh_scene.shadow_pixels.len > 0); // dual-layer Gaussian ambient + contact shadow
            // Modal elevation + theme-aware scrim
            sh_st.quick_open = false;
            sh_st.modal = chat_state::MODAL_CREATE_GRP;
            assert(kchat_ui::render_kchat(sh_ui, sh_tree, sh_state, sh_vp, sh_st, kchat_ui::FLD_NONE, 1.0));
            for n in sh_tree.nodes { assert(n.id != 26990 && n.id != 26991 && n.id != 26992); }
            assert(bounds_of(sh_tree, 27001).w > 200);
            assert(sh_ui.paint_elements(sh_tree, sh_state, sh_scene));
            assert(sh_ui.shadows.len == 2);
            sh_st.modal = chat_state::MODAL_NONE;
        }
    }

    // 17. First-launch KCode-style animated intro (choreography, Gaussian tile shadows, CTA/Skip, Replay & prefs roundtrip)
    {
        var in_st = chat_state::KChatState { .. };
        in_st.zh = true;
        in_st.intro_active = true;
        in_st.intro_started_ms = 1000;
        in_st.intro_now_ms = 4200; // t = 3.2s: all 7 tiles + 3 headline words + subtitle + CTA + Skip visible
        var in_ui = kgpui::Elements { .. };
        var in_tree = kgpui::Tree { .. };
        var in_state = kgpui::State { .. };
        var in_scene = kgpui::Scene { .. };
        let in_vp = kgpui::Rect { 0, 0, 1120, 740 };
        assert(kchat_ui::render_kchat(in_ui, in_tree, in_state, in_vp, in_st, kchat_ui::FLD_NONE, 1.0));
        assert(bounds_of(in_tree, 3900).w > 200); // Heat-Flow CTA
        assert(bounds_of(in_tree, 3901).w > 50);  // Skip pill
        for i in 7 { assert(bounds_of(in_tree, 3910 + i).w > 40); } // 7 floating constellation tiles
        assert(bounds_of(in_tree, 3920).w > 20 && bounds_of(in_tree, 3921).w > 20 && bounds_of(in_tree, 3922).w > 20);
        assert(in_ui.paint_elements(in_tree, in_state, in_scene));
        assert(in_ui.shadows.len == 14 && in_scene.shadow_pixels.len > 0); // 7 tiles x 2 Gaussian shadow layers
        var in_wsc = ws_client::WsClient { .. };
        var in_fld = kchat_ui::FLD_NONE;
        assert(kchat_ui::handle_action(in_st, in_wsc, in_fld, kchat_ui::ACT_INTRO_ENTER));
        assert(in_st.intro_seen && in_st.intro_leaving && in_st.intro_leave_ms == 4200);
        in_st.intro_now_ms = 4460; // halfway through 520ms leave transition
        assert(kchat_ui::intro_leave_progress(in_st) > 0.45 && kchat_ui::intro_leave_progress(in_st) < 0.55);
        assert(kchat_ui::handle_action(in_st, in_wsc, in_fld, kchat_ui::ACT_INTRO_REPLAY));
        assert(in_st.intro_active && !in_st.intro_leaving);
        // Prefs persistence round-trip for intro_seen
        var pdir: u8[>..] = [];
        format(pdir, "/tmp/kchat_intro_prefs_", ws_client::now_ms());
        var pd = preferences::Desktop { intro_seen: true, .. };
        assert(preferences::save(pdir[..], pd));
        var pd_back = preferences::Desktop { intro_seen: false, .. };
        assert(preferences::load(pdir[..], pd_back) && pd_back.intro_seen);
        let _ = remove_dir_all(pdir[..]);
    }

    // 18. Auto-update UI: Auth pill, ActivityBar button above Settings, Anchored Popover, live byte progress & Release Notes
    {
        var ust = chat_state::KChatState { .. };
        ust.zh = true;
        ust.update_state = chat_state::UPD_AVAILABLE;
        ust.update_release.has_update = true;
        ust.update_release.latest_version.append("0.2.6");
        ust.update_release.asset_name.append("KChat-v0.2.6-darwin-arm64.tar.gz");
        ust.update_release.asset_size = 6350000;
        let markdown = "## 更新说明\r\n- **截图** 和 `voice`\n[详情](https://github.com/kense-labs/kchat) · [拒绝](javascript:alert(1))\n```sh\n**literal**\n```\n";
        ust.update_release.notes.append(markdown);
        let note_item = "- 一条较长的更新说明，可以滚动阅读。\n";
        for i in 24 {
            if ust.update_release.notes.len + note_item.len > release_info::MAX_NOTE_BYTES { break; }
            ust.update_release.notes.append(note_item);
        }
        var uui = kgpui::Elements { .. };
        var utree = kgpui::Tree { .. };
        var ustate = kgpui::State { .. };
        let uvp = kgpui::Rect { 0, 0, 1120, 740 };
        // Auth screen pill visible before login
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ust, kchat_ui::FLD_NONE, 1.0));
        assert(bounds_of(utree, 180).w > 180 && bounds_of(utree, 183).w > 40);

        // Workspace: no intrusive top banner (id=1195), dedicated ActivityBar update button (104) directly above Settings (105)
        chat_state::seed_demo_state(ust);
        ust.nav = chat_state::NAV_CHATS;
        ust.update_state = chat_state::UPD_AVAILABLE;
        ust.update_popover_open = true;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ust, kchat_ui::FLD_NONE, 1.0));
        for n in utree.nodes { assert(n.id != 1195); } // top banner removed!
        let b_upd = bounds_of(utree, 104);
        let b_thm = bounds_of(utree, 112);
        assert(b_upd.w == 34 && b_upd.h == 34 && b_upd.y + b_upd.h <= b_thm.y);
        // Anchored popover renders beside ActivityBar with Release Notes & action buttons
        let b_pop = bounds_of(utree, 29501);
        assert(b_pop.w > 280 && b_pop.x >= 60 && bounds_of(utree, 29508).w > 200 && bounds_of(utree, 29518).w > 60);
        assert(b_pop.y >= 0 && bounds_of(utree, 29508).h <= 240 && kgpui::scroll_handle(29508).max_offset(utree).y > 0);
        let head_id = kchat_ui::NOTE_POP_BASE;
        let item_id = head_id + find(markdown, "- **");
        let link_id = head_id + find(markdown, "[详情]");
        var rendered: i64 = 0;
        for rec in uui.records {
            let shown = uui.bytes[rec.text..rec.name];
            if rec.element.id == head_id {
                assert(shown == "更新说明" && rec.element.weight == 700);
                rendered += 1;
            } else if rec.element.id == item_id {
                assert(starts_with(shown, "• 截图") && find(shown, "`") < 0 && rec.highlight_count == 2);
                assert(uui.highlights[rec.highlight_start].style.weight == 700);
                assert(uui.highlights[rec.highlight_start + 1].style.mono);
                rendered += 1;
            } else if rec.element.id == link_id {
                assert(shown == "详情 · 拒绝" && rec.highlight_count == 1 && rec.element.action == link_id);
                rendered += 1;
            } else if rec.element.id == head_id + find(markdown, "**literal**") {
                assert(shown == "**literal**" && rec.element.mono && rec.highlight_count == 0);
                rendered += 1;
            }
        }
        assert(rendered == 4);
        let link_bounds = bounds_of(utree, link_id);
        let link_tag = uui.hit_interactive_text(utree, link_id, kgpui::Point { link_bounds.x + 4, link_bounds.y + 9 });
        var link_target: u8[>..] = [];
        assert(kchat_ui::note_link(ust.update_release.notes[..], link_tag, link_target));
        assert(link_target[..] == "https://github.com/kense-labs/kchat");
        assert(!kchat_ui::note_link(markdown, 0, link_target));
        assert(!kchat_ui::note_url_allowed("javascript:alert(1)") && !kchat_ui::note_url_allowed("https://user@example.com"));
        assert(!kchat_ui::note_url_allowed("https://example.com/\npath") && !kchat_ui::note_url_allowed("file:///tmp/x"));
        let mixed = "[x] [甲](https://example.org/a(b)) · https://example.org/b.";
        var note_text:  u8[>..]                   = [];
        var note_spans: kgpui::TextHighlight[>..] = [];
        kchat_ui::format_message_display(mixed, false, ust.accent, dark_p, note_text, note_spans, "", "", "", [], 0);
        assert(note_text[..] == "[x] 甲 · https://example.org/b." && note_spans.len == 2);
        assert(kchat_ui::note_link(mixed, note_spans[0].style.tag, link_target) && link_target[..] == "https://example.org/a(b)");
        assert(kchat_ui::note_link(mixed, note_spans[1].style.tag, link_target) && link_target[..] == "https://example.org/b");
        var long_note: u8[>..] = [];
        long_note.resize(release_info::MAX_NOTE_BYTES - 1, 'a');
        long_note.append("新");
        var clipped = release_info::ReleaseCheck { .. };
        release_info::copy_notes(clipped.notes, long_note[..]);
        assert(clipped.notes.len == release_info::MAX_NOTE_BYTES - 1 && kgpui::valid_utf8(clipped.notes[..]));

        // Downloading state: ActivityBar live progress tile (1040 + 1043 + 1044) + Popover live progress bar (29510 + 29511)
        ust.update_state = chat_state::UPD_DOWNLOADING;
        ust.update_progress_pct = 58;
        ust.update_downloaded_bytes = 3683000;
        ust.update_total_bytes = 6350000;
        ust.update_speed_bps = 2950000;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ust, kchat_ui::FLD_NONE, 1.0));
        let b_dl = bounds_of(utree, 1040);
        assert(b_dl.w == 34 && b_dl.y + b_dl.h <= bounds_of(utree, 112).y);
        assert(bounds_of(utree, 1043).w == 24 && bounds_of(utree, 1044).w > 10);
        assert(bounds_of(utree, 29510).w > 200 && bounds_of(utree, 29511).w > 100);

        // The GPU caret blinks after the tree paints. Hiding the download
        // panel must restore the focused composer while the transfer continues.
        var update_scene = kgpui::Scene { .. };
        var update_ws = ws_client::WsClient { .. };
        var update_field = kchat_ui::FLD_COMPOSER;
        for step in 3 {
            if step == 1 { assert(kchat_ui::handle_action(ust, update_ws, update_field, kchat_ui::ACT_DISMISS_UPDATE)); }
            if step == 2 { assert(kchat_ui::handle_action(ust, update_ws, update_field, kchat_ui::ACT_TOGGLE_UPDATE_POPOVER)); }
            assert(ust.update_state == chat_state::UPD_DOWNLOADING && update_field == kchat_ui::FLD_COMPOSER);
            assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ust, update_field, 1.0));
            var update_visible = false;
            assert(uui.paint_elements_with(utree, ustate, update_scene, 1.0) { sc, idx, node =>
                let _ = sc;
                let _ = idx;
                if node.id == kchat_ui::UPDATE_POPOVER_ID { update_visible = true; }
                true
            });
            assert(update_visible == (step != 1));
            assert(kchat_ui::background_caret_visible(true, true, update_visible) == (step == 1));
            assert(!kchat_ui::background_caret_visible(false, true, update_visible));
            assert(!kchat_ui::background_caret_visible(true, false, update_visible));
        }

        // Ready-to-restart state: emerald restart icon (106) above theme toggle + Restart CTA in popover
        ust.update_state = chat_state::UPD_READY_RESTART;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ust, kchat_ui::FLD_NONE, 1.0));
        let b_rdy = bounds_of(utree, 106);
        assert(b_rdy.w == 34 && b_rdy.y + b_rdy.h <= bounds_of(utree, 112).y);
    }

    // Cross-platform URL launch validation, Windows path splitting, UTF-16 codec & home/prefs dirs
    assert(!window_frame::is_valid_url(""));
    assert(!window_frame::is_valid_url("javascript:alert(1)"));
    assert(!window_frame::is_valid_url("ftp://example.com"));
    assert(window_frame::is_valid_url("http://212.74.39.37/kchat/v1/auth/wallet/connect?id=abc"));
    assert(window_frame::is_valid_url("https://example.com"));
    var hdir_chk: u8[>..] = [];
    assert(preferences::home_dir(hdir_chk) && hdir_chk.len > 0);
    assert(preferences::directory().len > 0);

    var sp_dir:  u8[>..] = [];
    var sp_name: u8[>..] = [];
    chat_state::split_file_path("C:\\Users\\admin\\图片\\photo.png", sp_dir, sp_name);
    assert(sp_dir[..] == "C:\\Users\\admin\\图片" && sp_name[..] == "photo.png");
    chat_state::split_file_path("C:\\root.txt", sp_dir, sp_name);
    assert(sp_dir[..] == "C:/" && sp_name[..] == "root.txt");
    chat_state::split_file_path("/tmp/sub/file.pdf", sp_dir, sp_name);
    assert(sp_dir[..] == "/tmp/sub" && sp_name[..] == "file.pdf");
    chat_state::split_file_path("plain.txt", sp_dir, sp_name);
    assert(sp_dir[..] == "." && sp_name[..] == "plain.txt");

    var u16_buf: u8[>..] = [];
    var u8_back: u8[>..] = [];
    window_frame::utf8_to_utf16("C:/Users/中文/🚀.png", u16_buf, true);
    assert(window_frame::utf16_to_utf8(ffi::slice_ptr(u16_buf[..]), u16_buf.len / 2, u8_back));
    assert(u8_back[..] == "C:\\Users\\中文\\🚀.png");

    // Regression: friend request accept/decline clears pending reminder & banner immediately even with async_net_enabled
    {
        var rst = chat_state::KChatState { .. };
        chat_state::seed_demo_state(rst);
        rst.async_net_enabled = true;
        rst.requests.clear();
        var req1 = api_client::UserItem { .. };
        chat_state::set128(req1.user_id, "new-alice");
        chat_state::set128(req1.nickname, "New Alice");
        req1.outgoing = false;
        var req2 = api_client::UserItem { .. };
        chat_state::set128(req2.user_id, "new-bob");
        chat_state::set128(req2.nickname, "New Bob");
        req2.outgoing = false;
        rst.requests.push(req1);
        rst.requests.push(req2);
        chat_state::queue_notification(rst, "New Friend Request", "", "New Alice", "", 3, false);
        assert(chat_state::incoming_count(rst) == 2 && rst.notify_banner_until > 0);
        assert(chat_state::decide_request(rst, 0, true));
        assert(chat_state::incoming_count(rst) == 1 && rst.requests.len == 1);
        assert(chat_state::friend_index(rst, "new-alice") >= 0);
        assert(rst.notify_banner_until == 0);
        assert(chat_state::decide_request(rst, 0, false));
        assert(chat_state::incoming_count(rst) == 0 && rst.requests.len == 0);
    }

    // Regression: selective monospace (FiraCode only on code/wallet/timestamps, proportional UI font for prose)
    {
        var mst = chat_state::KChatState { .. };
        chat_state::seed_demo_state(mst);
        var code_msg = mst.messages[0];
        chat_state::set128(code_msg.msg_id, "code-mono-1");
        chat_state::set128(code_msg.conv_target, mst.active_target[..]);
        code_msg.channel_type = mst.active_ch_type;
        chat_state::set128(code_msg.sender_id, mst.active_target[..]);
        chat_state::set128(code_msg.sender_name, "Alice");
        code_msg.msg_time = 1710001000000;
        code_msg.text.clear();
        code_msg.text.append("```k\nfn hello() {}\n```");
        mst.messages.push(code_msg);

        var inline_msg = mst.messages[0];
        chat_state::set128(inline_msg.msg_id, "inline-mono-1");
        chat_state::set128(inline_msg.conv_target, mst.active_target[..]);
        inline_msg.channel_type = mst.active_ch_type;
        chat_state::set128(inline_msg.sender_id, mst.active_target[..]);
        chat_state::set128(inline_msg.sender_name, "Alice");
        inline_msg.msg_time = 1710001005000;
        inline_msg.text.clear();
        inline_msg.text.append("Normal prose `my_var` end");
        mst.messages.push(inline_msg);

        var mui = kgpui::Elements { .. };
        var mtree = kgpui::Tree { .. };
        var mstate = kgpui::State { .. };
        var mscene = kgpui::Scene { .. };
        let mvp = kgpui::Rect { 0, 0, 1120, 740 };
        assert(kchat_ui::render_kchat(mui, mtree, mstate, mvp, mst, kchat_ui::FLD_COMPOSER));
        assert(mui.paint_elements(mtree, mstate, mscene));
        var saw_prop_prose = false;
        var saw_mono_code = false;
        var saw_mono_inline = false;
        for cmd in mscene.commands {
            match cmd.paint {
                Text t => {
                    let s = mscene.bytes[t.start..t.start + t.length];
                    if (s == "fn" || find(s, "hello") >= 0) && t.mono { saw_mono_code = true; }
                    if find(s, "my_var") >= 0 && t.mono { saw_mono_inline = true; }
                    if find(s, "Normal prose") >= 0 && !t.mono { saw_prop_prose = true; }
                },
                _ => {},
            }
        }
        assert(saw_mono_code);
        assert(saw_mono_inline);
        assert(saw_prop_prose);
        // Composer toolbar exposes WeChat-style Scissors screenshot button (248 -> ACT_SCREENSHOT)
        assert(bounds_of(mtree, 248).w > 0 && bounds_of(mtree, 248).h > 0);
        let drop = bounds_of(mtree, 24801);
        assert(drop.x >= bounds_of(mtree, 248).x + bounds_of(mtree, 248).w && drop.w >= 16);
        assert(click_node(drv, app, mtree, keymap, contexts, router, mui, 248) == kchat_ui::ACT_SCREENSHOT);
        assert(click_node(drv, app, mtree, keymap, contexts, router, mui, 24801) == kchat_ui::ACT_SCREENSHOT_MENU);
        var shot_field = kchat_ui::FLD_COMPOSER;
        assert(!mst.screenshot_hide_window && !kchat_ui::starts_screenshot(kchat_ui::ACT_SCREENSHOT_MENU));
        assert(kchat_ui::handle_action(mst, wsc, shot_field, kchat_ui::ACT_SCREENSHOT_MENU) && mst.screenshot_menu_open);
        assert(kchat_ui::render_kchat(mui, mtree, mstate, mvp, mst, shot_field));
        let keep = bounds_of(mtree, 24804);
        let hide = bounds_of(mtree, 24805);
        assert(keep.w > 0 && keep.y + keep.h <= hide.y && hide.y + hide.h <= drop.y);
        assert(drop.x >= keep.x && drop.x < keep.x + keep.w);
        assert(click_node(drv, app, mtree, keymap, contexts, router, mui, 24804) == kchat_ui::ACT_SCREENSHOT_KEEP);
        assert(click_node(drv, app, mtree, keymap, contexts, router, mui, 24805) == kchat_ui::ACT_SCREENSHOT_HIDE);
        assert(click_node(drv, app, mtree, keymap, contexts, router, mui, 24802) == kchat_ui::ACT_SCREENSHOT_CLOSE);
        assert(kchat_ui::handle_action(mst, wsc, shot_field, kchat_ui::ACT_SCREENSHOT_HIDE));
        assert(mst.screenshot_hide_window && !mst.screenshot_menu_open);
        assert(kchat_ui::handle_action(mst, wsc, shot_field, kchat_ui::ACT_SCREENSHOT) && mst.screenshot_hide_window);
        assert(kchat_ui::handle_action(mst, wsc, shot_field, kchat_ui::ACT_SCREENSHOT_MENU) && mst.screenshot_menu_open);
        assert(kchat_ui::handle_action(mst, wsc, shot_field, kchat_ui::ACT_SCREENSHOT_CLOSE));
        assert(mst.screenshot_hide_window && !mst.screenshot_menu_open && !kchat_ui::starts_screenshot(kchat_ui::ACT_SCREENSHOT_CLOSE));
        assert(kchat_ui::handle_action(mst, wsc, shot_field, kchat_ui::ACT_SCREENSHOT_KEEP) && !mst.screenshot_hide_window);
    }

    // Regression: fast ImageIO + pure-K PNG encode/decode round-trip and downscale
    {
        var raw_rgba: u8[>..] = [];
        let sw: i64 = 64;
        let sh: i64 = 48;
        raw_rgba.resize(sw * sh * 4, 255);
        for y in sh {
            for x in sw {
                let off = (y * sw + x) * 4;
                raw_rgba[off] = ((x * 4) & 255) as! u8;
                raw_rgba[off + 1] = ((y * 5) & 255) as! u8;
                raw_rgba[off + 2] = 180;
                raw_rgba[off + 3] = 255;
            }
        }
        var png_fast: u8[>..] = [];
        var png_pure: u8[>..] = [];
        assert(media_io::encode_png_fast(raw_rgba[..], sw, sh, png_fast) && starts_with(png_fast[..], "\x89PNG"));
        assert(media_io::encode_png_pure(raw_rgba[..], sw, sh, png_pure) && starts_with(png_pure[..], "\x89PNG"));
        var dec_rgba: u8[>..<] = [];
        let dw, dh, dok = media_io::decode_image_fast(dec_rgba, png_fast[..], 1600);
        assert(dok && dw == sw && dh == sh && dec_rgba.len == sw * sh * 4);
        assert(dec_rgba[(10 * sw + 12) * 4] == 48 && dec_rgba[(10 * sw + 12) * 4 + 1] == 50 && dec_rgba[(10 * sw + 12) * 4 + 2] == 180);
        var dec_pure: u8[>..<] = [];
        let pw, ph, pok = media_io::decode_image_fast(dec_pure, png_pure[..], 32);
        assert(pok && pw == 32 && ph == 24);
    }

    // Regression: non-blocking async attachment preview open & send state transitions
    {
        var ast = chat_state::KChatState { .. };
        chat_state::seed_demo_state(ast);
        ast.demo = false;
        ast.async_net_enabled = true;
        var img_msg = ast.messages[0];
        chat_state::set128(img_msg.msg_id, "async-img-1");
        chat_state::set128(img_msg.conv_target, ast.active_target[..]);
        img_msg.channel_type = ast.active_ch_type;
        chat_state::set64(img_msg.msg_type, "kchat:img");
        chat_state::set128(img_msg.file_name, "shot.png");
        chat_state::set512(img_msg.file_url, "attachment:0123456789abcdef0123456789abcdef");
        img_msg.file_size = 4096;
        ast.messages.push(img_msg);
        var af: i32 = kchat_ui::FLD_COMPOSER;
        var aws = ws_client::WsClient { .. };
        assert(kchat_ui::handle_action(ast, aws, af, kchat_ui::ACT_VIEW_FILE + ast.messages.len - 1));
        assert(ast.modal == chat_state::MODAL_ATTACHMENT && ast.attachment_loading && ast.async_att_dl_pending);
        assert(ast.async_att_dl_mid[..] == "async-img-1" && ast.async_att_dl_size == 4096);
    }

    // Regression: universal text selection across messages, multi-line code blocks, composer, and single-line inputs
    {
        var tst = chat_state::KChatState { .. };
        chat_state::seed_demo_state(tst);
        tst.in_composer.clear();
        tst.in_composer.append("Hello KChat 世界");
        tst.in_search.clear();
        tst.in_search.append("search-token");
        var code_m = tst.messages[0];
        chat_state::set128(code_m.msg_id, "sel-code-1");
        chat_state::set128(code_m.conv_target, tst.active_target[..]);
        code_m.channel_type = tst.active_ch_type;
        code_m.msg_time = 1710002000000;
        code_m.text.clear();
        code_m.text.append("```k\n  let x = 42;\n  return x;\n```");
        tst.messages.push(code_m);

        var tui = kgpui::Elements { .. };
        var ttree = kgpui::Tree { .. };
        var tstate = kgpui::State { .. };
        var tscene = kgpui::Scene { .. };
        let tvp = kgpui::Rect { 0, 0, 1120, 740 };
        assert(kchat_ui::render_kchat(tui, ttree, tstate, tvp, tst, kchat_ui::FLD_COMPOSER));

        var tsel = text_select::State { .. };
        // 1) Select all inside single-line search field (Cmd+A)
        assert(text_select::select_all_field(tsel, tui, kchat_ui::FLD_SEARCH));
        assert(tsel.active && tsel.selected_text[..] == "search-token");

        // 2) Drag-select across a chat message bubble & verify highlight rectangles + copied substring
        var msg_idx: i64 = -1;
        for i in tui.records.len {
            let id = tui.records[i].element.id;
            let vis = kgpui::intersection(ttree.nodes[i].bounds, ttree.nodes[i].mask);
            if id >= 100000 && id < 20000000 && (id - 100000) % 16 == 1 && vis.w > 20.0 && vis.h > 10.0 &&
               tui.records[i].name > tui.records[i].text {
                msg_idx = i; break;
            }
        }
        assert(msg_idx >= 0);
        let mb = ttree.nodes[msg_idx].bounds;
        var afld: i32 = kchat_ui::FLD_COMPOSER;
        let _ = text_select::on_mouse_down(tsel, tst, tui, ttree, mb.x + 8.0, mb.y + mb.h * 0.5, 1.0, 1000, false, false, afld);
        assert(text_select::on_mouse_move(tsel, tst, tui, ttree, mb.x + mb.w - 6.0, mb.y + mb.h * 0.5, 1.0, false));
        assert(text_select::on_mouse_up(tsel));
        assert(tsel.active && tsel.selected_text.len > 0);
        text_select::paint_highlights(tsel, text_select::highlight_context(tst), tscene, tui, ttree, false);
        assert(tscene.commands.len > 0);

        // 3) Multi-line CodeBlock drag-select normalizes NBSP indentation back to ASCII spaces
        let c0_id = 25610000 + (tst.messages.len - 1) * 32;
        let c1_id = c0_id + 1;
        let c0_i = text_select::find_record_by_id(tui, c0_id);
        let c1_i = text_select::find_record_by_id(tui, c1_id);
        assert(c0_i >= 0 && c1_i >= 0);
        tsel.active = true;
        tsel.anchor_node = c0_id; tsel.anchor_off = 0;
        tsel.focus_node = c1_id; tsel.focus_off = tui.bytes[tui.records[c1_i].text..tui.records[c1_i].name].len;
        text_select::rebuild_selected_text(tsel, tui);
        assert(tsel.selected_text[..] == "  let x = 42;\n  return x;");

        // 4) Composer select_all paints visual highlight rects
        tscene.commands.clear();
        text_select::clear(tsel);
        composer::select_all(tst);
        text_select::paint_highlights(tsel, text_select::highlight_context(tst), tscene, tui, ttree, false);
        assert(tscene.commands.len > 0);
    }

    // 17. Per-page real-font (TrueType + CJK + emoji::paint + brand bg) performance benchmark
    {
        var b_faces: kgpui::TrueTypeFace[>..] = [];
        var b_mono:  kgpui::TrueTypeFace[>..] = [];
        let bf_reg, bf_ok = kgpui::truetype(embed_file("assets/fonts/FiraCode-Regular.ttf"), 0);
        assert(bf_ok);
        b_mono.push(bf_reg);
        var b_sys_cjk: u8[>..] = [];
        var mode: u8[>..] = [];
        if arg_count() == 2 { arg(1,mode); }
        // --bench-fira reproduces the previous font fallback on hosts
        // without PingFang. The default also tries desktop CJK alternatives.
        if mode[..] != "--bench-fira" {
            let paths = ["/System/Library/Fonts/PingFang.ttc",
                         "/System/Library/Fonts/Hiragino Sans GB.ttc",
                         "/System/Library/Fonts/STHeiti Medium.ttc",
                         "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
                         "C:/Windows/Fonts/msyh.ttc"];
            var font_index: i64 = -1;
            for i in paths.len {
                b_sys_cjk.clear();
                if os::read_file(paths[i],b_sys_cjk) { font_index = i; break; }
            }
            if font_index >= 0 {
                let cjk, ok = kgpui::truetype(b_sys_cjk[..], if font_index == 0 { 2 } else { 0 });
                if ok { b_faces.push(cjk); print("ui_bench CJK font ",paths[font_index],"\n"); }
            }
        }
        b_faces.push(bf_reg);

        var bst = chat_state::KChatState { .. };
        chat_state::seed_demo_state(bst);
        bst.zh = true;
        bst.active_ch_type = 2;
        chat_state::set128(bst.active_target, "grp_core");
        chat_state::set128(bst.active_title, "Kense Core");
        for ci in 40 {
            var c = chat_state::ConversationItem { channel_type: 1, sort_time: 1730000000000 - ci * 1000, unread_count: if ci % 4 == 0 { 3 } else { 0 }, .. };
            var cid: u8[>..] = []; format(cid, "p_", ci); chat_state::set128(c.target_id, cid[..]);
            var ttl: u8[>..] = []; format(ttl, "联系人 ", ci); chat_state::set128(c.title, ttl[..]);
            chat_state::set256(c.preview, "这是一条用于性能基准测试的中英文消息 preview");
            bst.conversations.push(c);
        }
        bst.messages.clear();
        for mi in 100 {
            var m = chat_state::ChatMessage {
                channel_type: 2,
                msg_time:     1730000000000 + mi * 45000,
                msg_seq:      mi + 1,
                is_send:      (mi % 2 == 0),
                is_edited:    (mi % 9 == 0),
                ..
            };
            var mid: u8[>..] = []; format(mid, "bm-", mi); chat_state::set128(m.msg_id, mid[..]);
            chat_state::set128(m.conv_target, bst.active_target[..]);
            chat_state::set128(m.sender_id, if mi % 2 == 0 { "alice" } else { "bob" });
            chat_state::set128(m.sender_name, if mi % 2 == 0 { "Alice" } else { "Bob" });
            chat_state::set64(m.msg_type, message::MSG_TEXT);
            if mi % 10 == 0 {
                m.text.append("```k\nfn fast_hash(s: const u8[:]) -> u64 {\n  var h: u64 = 14695981039346656037;\n  for b in s { h = (h ^ b) * 1099511628211; }\n  return h;\n}\n```");
            } else if mi % 3 == 0 {
                m.text.append("@Alice @Bob **发布确认** `make e2e` https://kense.dev 性能验证 🙂👍");
            } else {
                m.text.append("日常中英文聊天消息段落测试，包含标点、数字 2026 与换行排版验证。");
            }
            bst.messages.push(m);
        }
        for fi in 40 {
            var fr = api_client::UserItem { .. };
            var fid: u8[>..] = []; format(fid, "u_", fi); chat_state::set128(fr.user_id, fid[..]);
            var fnm: u8[>..] = []; format(fnm, "好友 ", fi); chat_state::set128(fr.nickname, fnm[..]);
            bst.friends.push(fr);
        }

        var bui = kgpui::Elements { .. };
        var btree = kgpui::Tree { .. };
        var bstate = kgpui::State { .. };
        var bscene = kgpui::Scene { .. };
        let bvp = kgpui::Rect { 0, 0, 2240, 1480 };
        let bfonts = desktop::Fonts { faces: b_faces[..], revision: 1, scale: 1, default_size: 28.0, mono_faces: b_mono[..] };
        var bicons: kgpui::Asset[>..] = [];
        for ii in emoji::ITEMS.len { bicons.push(kgpui::Asset { 31000 + ii, 1, 48, 48 }); }
        let N_ITERS: i64 = 40;

        // Warmup
        assert(kchat_ui::render_kchat(bui, btree, bstate, bvp, bst, kchat_ui::FLD_COMPOSER, 2.0, b_faces[..], 28.0, 1, b_mono[..]));

        // P1: Chats + Typing rebuild (simulating typing in composer with 100 rich msgs)
        var chat_frames: i64[>..] = [];
        let t_chat0 = time::monotonic_ns();
        for k in N_ITERS {
            let frame_start = time::monotonic_ns();
            bst.in_composer.clear();
            bst.in_composer.append("正在输入性能测试 ");
            if k % 2 == 0 { bst.in_composer.append("abc"); } else { bst.in_composer.append("abcd"); }
            assert(kchat_ui::render_kchat(bui, btree, bstate, bvp, bst, kchat_ui::FLD_COMPOSER, 2.0, b_faces[..], 28.0, 1, b_mono[..]));
            assert(bui.paint_elements(btree, bstate, bscene, 0.5));
            let _ = emoji::paint(bscene, bicons[..], bfonts);
            label_bounds::prepare(bscene, bfonts);
            chat_frames.push(time::monotonic_ns() - frame_start);
        }
        let chat_us = (time::monotonic_ns() - t_chat0) / (N_ITERS * 1000);

        // P2: Emoji Picker open (110+ emojis + emoji::paint)
        bst.faces_open = true;
        assert(kchat_ui::render_kchat(bui, btree, bstate, bvp, bst, kchat_ui::FLD_COMPOSER, 2.0, b_faces[..], 28.0, 1, b_mono[..]));
        var em_frames: i64[>..] = [];
        let t_em0 = time::monotonic_ns();
        for _ in N_ITERS {
            let frame_start = time::monotonic_ns();
            assert(kchat_ui::render_kchat(bui, btree, bstate, bvp, bst, kchat_ui::FLD_COMPOSER, 2.0, b_faces[..], 28.0, 1, b_mono[..]));
            assert(bui.paint_elements(btree, bstate, bscene, 0.5));
            let _ = emoji::paint(bscene, bicons[..], bfonts);
            label_bounds::prepare(bscene, bfonts);
            em_frames.push(time::monotonic_ns() - frame_start);
        }
        let emoji_us = (time::monotonic_ns() - t_em0) / (N_ITERS * 1000);
        bst.faces_open = false;

        // P3: Chat History Modal (100 msgs + search filter)
        bst.finding = true;
        assert(kchat_ui::render_kchat(bui, btree, bstate, bvp, bst, kchat_ui::FLD_FIND, 2.0, b_faces[..], 28.0, 1, b_mono[..]));
        var hist_frames: i64[>..] = [];
        let t_hist0 = time::monotonic_ns();
        for _ in N_ITERS {
            let frame_start = time::monotonic_ns();
            assert(kchat_ui::render_kchat(bui, btree, bstate, bvp, bst, kchat_ui::FLD_FIND, 2.0, b_faces[..], 28.0, 1, b_mono[..]));
            assert(bui.paint_elements(btree, bstate, bscene, 0.5));
            let _ = emoji::paint(bscene, bicons[..], bfonts);
            label_bounds::prepare(bscene, bfonts);
            hist_frames.push(time::monotonic_ns() - frame_start);
        }
        let hist_us = (time::monotonic_ns() - t_hist0) / (N_ITERS * 1000);
        // At 2x, jump across multiple days, then let the list clamp a stale
        // offset. Every intersecting message must have a real summary again.
        let results = kgpui::scroll_handle(27905);
        for i in 100 { bst.messages[i].msg_time = 1730000000000 + (i / 7) * 86400000; }
        for y in [-7700,-16000,-99999,0] {
            bst.find_offset = y;
            bst.find_reset = true;
            assert(kchat_ui::render_kchat(bui, btree, bstate, bvp, bst, kchat_ui::FLD_FIND, 2.0, b_faces[..], 28.0, 1, b_mono[..]));
            kchat_ui::position_history(bst,btree);
            let panel = bounds_of(btree,27905);
            var visible: i64 = 0;
            for i in 100 {
                let base = 6400000000 + 16 * i;
                let row = bounds_of(btree,base);
                if row.y >= panel.y + panel.h || row.y + row.h <= panel.y { continue; }
                assert(has_node(btree,base + 8));
                visible += 1;
            }
            assert(visible > 0 && visible < 10);
            if y == -99999 { assert(results.offset(btree).y > -99999 && has_node(btree,6400000008)); }
        }
        assert(kchat_ui::move_history(bst,-1) && kchat_ui::history_enter(bst) == kchat_ui::ACT_LOCATE);
        assert(kchat_ui::render_kchat(bui, btree, bstate, bvp, bst, kchat_ui::FLD_FIND, 2.0, b_faces[..], 28.0, 1, b_mono[..]));
        kchat_ui::position_history(bst,btree);
        assert(results.offset(btree).y < -14000 && has_node(btree,6400000008));
        for i in 100 { bst.messages[i].msg_time = 1730000000000 + i * 45000; }
        bst.find_offset = 0;
        bst.find_focus.clear();
        bst.finding = false;

        // P4: Contacts Page (40+ friends + profile card)
        bst.nav = chat_state::NAV_CONTACTS;
        bst.contacts_tab = chat_state::TAB_FRIENDS;
        chat_state::set128(bst.directory_id, bst.friends[0].user_id[..]);
        assert(kchat_ui::render_kchat(bui, btree, bstate, bvp, bst, kchat_ui::FLD_NONE, 2.0, b_faces[..], 28.0, 1, b_mono[..]));
        var ct_frames: i64[>..] = [];
        let t_ct0 = time::monotonic_ns();
        for _ in N_ITERS {
            let frame_start = time::monotonic_ns();
            assert(kchat_ui::render_kchat(bui, btree, bstate, bvp, bst, kchat_ui::FLD_NONE, 2.0, b_faces[..], 28.0, 1, b_mono[..]));
            assert(bui.paint_elements(btree, bstate, bscene, 0.5));
            let _ = emoji::paint(bscene, bicons[..], bfonts);
            label_bounds::prepare(bscene, bfonts);
            ct_frames.push(time::monotonic_ns() - frame_start);
        }
        let contacts_us = (time::monotonic_ns() - t_ct0) / (N_ITERS * 1000);

        // P5: Auth + Intro procedural CPU backgrounds
        var bg_buf: u8[>..] = [];
        let t_bg0 = time::monotonic_ns();
        for k in 10 {
            brand::render_auth_bg(1.8 + k * 0.03, 0.5, 0.5, bg_buf);
        }
        let auth_bg_us = (time::monotonic_ns() - t_bg0) / 10000;
        let t_ibg0 = time::monotonic_ns();
        for k in 10 {
            brand::render_intro_bg(1.2 + k * 0.03, 0.0, 0.5, 0.5, bg_buf);
        }
        let intro_bg_us = (time::monotonic_ns() - t_ibg0) / 10000;

        var bmsg: u8[>..] = [];
        format(bmsg, "ui_bench (real-font Retina 2x): chats+typing=", chat_us, "us, emoji_picker=", emoji_us,
               "us, history_modal=", hist_us, "us, contacts=", contacts_us,
               "us, auth_bg=", auth_bg_us, "us, intro_bg=", intro_bg_us, "us\n");
        print(bmsg[..]);
        print("ui_bench p95 (CPU render+paint, 2240x1480, 2x, n=",N_ITERS,
            ", cjk=",b_faces.len > 1,"): chats+typing=",latency::p95_ns(chat_frames)/1000,
            "us, emoji_picker=",latency::p95_ns(em_frames)/1000,
            "us, history_modal=",latency::p95_ns(hist_frames)/1000,
            "us, contacts=",latency::p95_ns(ct_frames)/1000,"us\n");
    }

    // 18. Layout & UX best-practice regressions (placeholder on focus, compact density dot, lightbox sizing, centered logout dialog, I-Beam scope)
    {
        var ux = chat_state::KChatState { .. };
        chat_state::seed_demo_state(ux);
        ux.window_focused = true;
        ux.in_composer.clear();
        ux.compact_density = true;
        chat_state::set_user_online(ux, "bob", true);

        var uui = kgpui::Elements { .. };
        var utree = kgpui::Tree { .. };
        var ustate = kgpui::State { .. };
        let uvp = kgpui::Rect { 0, 0, 1120, 740 };
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        // Chat header title button (223) hugs title text compactly (with real fonts) instead of stretching full-width across drag area
        var h_faces: kgpui::TrueTypeFace[>..] = [];
        let hf_reg, hf_ok = kgpui::truetype(embed_file("assets/fonts/FiraCode-Regular.ttf"), 0);
        assert(hf_ok);
        h_faces.push(hf_reg);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0, h_faces[..], 14.0, 1, h_faces[..]));
        let h222 = bounds_of(utree, 222);
        let t223 = bounds_of(utree, 223);
        assert(t223.w >= 32.0 && t223.w < 120.0 && t223.w < h222.w * 0.25);
        // The actual text box must fit the measured name after the clickable button's padding.
        var bob_layout = kgpui::LabelLayout { .. };
        assert(bob_layout.layout_weighted(h_faces[..], "Bob", 14.5, 600, -1, kgpui::Direction.Ltr));
        assert(bounds_of(utree, 2232).w >= bob_layout.width);
        assert(kchat_ui::chat_title_count(false, 3, 8) == 0 && kchat_ui::chat_title_count(true, 500, 612) == 612);
        // Focused empty composer keeps faint placeholder visible
        assert(bounds_of(utree, 2410).w > 100.0);
        // Compact density online dot stays strictly within row bounds (56dp row, 36dp avatar centered at 10..46, dot at 37..46)
        let r0 = bounds_of(utree, 1000000000);
        let d0 = bounds_of(utree, 1500000000);
        assert(r0.h > 50.0 && r0.h < 60.0 && d0.y >= r0.y && d0.y + d0.h <= r0.y + r0.h - 4.0);
        // Long group titles shrink independently of the member count and the two header controls.
        ux.active_ch_type = 2;
        chat_state::set128(ux.active_target, "grp_core");
        chat_state::set128(ux.active_title, "A very long engineering group name that will not fit the compact desktop viewport");
        let compact_vp = kgpui::Rect { 0, 0, 1440, 1200 };
        assert(kchat_ui::render_kchat(uui, utree, ustate, compact_vp, ux, kchat_ui::FLD_COMPOSER, 2.0, h_faces[..], 28.0, 1, h_faces[..]));
        let group_label = bounds_of(utree, 2232);
        let member_count = bounds_of(utree, 2233);
        let find_btn = bounds_of(utree, 224);
        let details_btn = bounds_of(utree, 227);
        assert(group_label.w > 0 && member_count.w > 30 && group_label.x + group_label.w <= member_count.x);
        assert(member_count.x + member_count.w <= find_btn.x && find_btn.w == 60 && details_btn.w == 60);
        assert(find_btn.x + find_btn.w <= details_btn.x);
        ux.active_ch_type = 1;
        chat_state::set128(ux.active_target, "bob");
        chat_state::set128(ux.active_title, "Bob");
        // Typing hides placeholder
        ux.in_composer.append("a");
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        var has_2410 = false;
        for n in utree.nodes { if n.id == 2410 { has_2410 = true; } }
        assert(!has_2410);

        // Lightbox expands spaciously for image preview on large desktop viewport
        ux.modal = chat_state::MODAL_ATTACHMENT;
        chat_state::set128(ux.attachment_name, "shot.png");
        chat_state::set128(ux.attachment_mid, "img-lb-1");
        ux.attachment_image = true;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        assert(bounds_of(utree, 28001).w >= 800.0 && bounds_of(utree, 28001).h >= 600.0);
        let lb_close = bounds_of(utree, 28005);
        assert(lb_close.w > 0.0 && lb_close.h > 0.0);
        assert(utree.hit_target(kgpui::Point { lb_close.x + lb_close.w * 0.5, lb_close.y + lb_close.h * 0.5 }) == 28005);

        // Empty-stage decorative title (2211) does NOT trigger I-Beam cursor
        ux.modal = chat_state::MODAL_NONE;
        ux.confirm_logout = false;
        ux.nav = chat_state::NAV_CHATS;
        ux.has_active_conv = false;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        let e2211 = bounds_of(utree, 2211);
        assert(e2211.w > 20.0 && !text_select::wants_ibeam(uui, utree, e2211.x + e2211.w * 0.5, e2211.y + e2211.h * 0.5, 1.0, false));

        // 200-emoji catalog includes overseas classics with matching EN/ZH search terms
        assert(emoji::ITEMS.len == 200 && emoji::TERMS.len == 200);
        for ov in ["🥹", "🫠", "🫡", "🤝", "🫶", "👀", "✨", "👎", "🎯", "🐛", "🌮"] {
            assert(emoji::index_of(ov) >= 110);
        }
        // Composer icon buttons & unselected emoji picker cells stay transparent at rest (zero idle corner quad)
        ux.has_active_conv = true;
        ux.dark = false;
        ux.faces_open = false;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        for rec in uui.records {
            if rec.element.id == 243 || rec.element.id == 247 || rec.element.id == 248 {
                assert(rec.element.background.is_transparent());
            }
        }
        ux.faces_open = true;
        ux.face_tab = 1;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        var saw_emoji_cell = false;
        for rec in uui.records {
            if rec.element.id == 25000 {
                saw_emoji_cell = true;
                assert(rec.element.background.is_transparent());
            }
        }
        assert(saw_emoji_cell);

        // Feishu-style webpage link preview: SSRF guard, OpenGraph parser, card geometry & click routing
        assert(link_preview::is_previewable_url("https://github.com/kense-labs/kchat"));
        assert(link_preview::is_previewable_url("https://www.feishu.cn/docs/abc?x=1"));
        assert(!link_preview::is_previewable_url("http://127.0.0.1:9000/v1"));
        assert(!link_preview::is_previewable_url("http://localhost:8080/a"));
        assert(!link_preview::is_previewable_url("http://10.0.0.1/secret"));
        assert(!link_preview::is_previewable_url("http://192.168.1.1/admin"));
        assert(!link_preview::is_previewable_url("http://172.16.5.1/internal"));
        assert(!link_preview::is_previewable_url("http://169.254.169.254/latest/meta-data"));
        assert(!link_preview::is_previewable_url("http://100.64.0.1/cgnat"));
        assert(!link_preview::is_previewable_url("http://[::1]:8080/"));
        assert(!link_preview::is_previewable_url("https://user:pass@example.com/"));
        assert(!link_preview::is_previewable_url("http://intranet/doc"));
        assert(!link_preview::is_previewable_url("http://box.local/doc"));
        assert(link_preview::utf8_safe_prefix("A中文", 5) == 4);

        var lp_og = link_preview::Preview { .. };
        let sample_html = "<html><head><title>Ignored Fallback</title><meta property=\"og:site_name\" content=\"GitHub\"><meta property=\"og:title\" content=\"kense-labs/kchat &mdash; Pure-K IM &amp; Chat\"><meta property=\"og:description\" content=\"Native &#39;fast&#39; &quot;Feishu-style&quot; previews &amp; more\"><meta property=\"og:image\" content=\"/og/card.png\"></head><body>hello</body></html>";
        assert(link_preview::parse_html_meta(sample_html, "https://github.com/kense-labs/kchat", lp_og));
        assert(lp_og.status == link_preview::STATUS_READY);
        assert(lp_og.site_name[..] == "GitHub");
        assert(lp_og.domain[..] == "github.com");
        assert(lp_og.title[..] == "kense-labs/kchat — Pure-K IM & Chat");
        assert(lp_og.desc[..] == "Native 'fast' \"Feishu-style\" previews & more");
        assert(lp_og.image_url[..] == "https://github.com/og/card.png");

        var lp_fb = link_preview::Preview { .. };
        assert(link_preview::parse_html_meta("<html><head><title>  飞书文档 · 架构设计  </title><meta name=\"description\" content=\"实时协作文档\"></head></html>", "https://www.feishu.cn/docx/123", lp_fb));
        assert(lp_fb.status == link_preview::STATUS_READY && lp_fb.domain[..] == "feishu.cn" && lp_fb.title[..] == "飞书文档 · 架构设计" && lp_fb.desc[..] == "实时协作文档");

        // Render READY Feishu card (with thumbnail slot) + verify click triggers ACT_OPEN_LINK_BASE + idx
        ux.faces_open = false;
        ux.compact_density = false;
        var lmsg = ux.messages[0];
        chat_state::set128(lmsg.msg_id, "msg-link-ready");
        chat_state::set64(lmsg.msg_type, "kchat:text");
        lmsg.text.clear();
        lmsg.text.append("看看这个项目 https://github.com/kense-labs/kchat 很不错");
        lmsg.is_recalled = false;
        ux.messages.push(lmsg);
        let lidx = ux.messages.len - 1;
        link_preview::cpy256(lp_og.image_path, "cached");
        chat_state::upsert_link_preview(ux, lp_og);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        let card_r = bounds_of(utree, 21000000 + lidx);
        let thumb_r = bounds_of(utree, 21500000 + lidx);
        assert(card_r.w > 220.0 && card_r.h >= 68.0);
        assert(thumb_r.w == 60.0 && thumb_r.h == 60.0);
        // No AI-slop left vertical blue accent bars on selected conversation row or link preview card
        for n in utree.nodes {
            assert(n.id != 21100000 + lidx);
            assert(n.id != 1000000008);
            assert(n.id != 24900000 + lidx);
        }
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 21000000 + lidx) == kchat_ui::ACT_OPEN_LINK_BASE + lidx);

        // STATUS_LOADING shows compact loading card without thumbnail slot
        lp_og.status = link_preview::STATUS_LOADING;
        lp_og.image_path.clear();
        chat_state::upsert_link_preview(ux, lp_og);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        let load_r = bounds_of(utree, 21000000 + lidx);
        assert(load_r.w > 180.0 && load_r.h >= 40.0 && load_r.h < 68.0);
        for n in utree.nodes { assert(n.id != 21500000 + lidx); }

        // STATUS_FAILED falls back to compact 24dp link pill
        lp_og.status = link_preview::STATUS_FAILED;
        chat_state::upsert_link_preview(ux, lp_og);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        let pill_r = bounds_of(utree, 21000000 + lidx);
        assert(pill_r.h == 24.0);

        // Recalled message suppresses link card completely
        ux.messages[lidx].is_recalled = true;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        for n in utree.nodes { assert(n.id != 21000000 + lidx); }

        // Message translation: language auto-detection, Zhipu GLM-4-Flash & MyMemory codecs, hover quick button & WeChat-style card
        assert(translator::detect_target_lang("how is distribution architecture for kstack nodes?", true) == translator::TARGET_ZH);
        assert(translator::detect_target_lang("老师我们吃完了", true) == translator::TARGET_EN);
        var zreq: u8[>..] = [];
        translator::build_zhipu_request("Hello \"KChat\"\nLine2", translator::TARGET_ZH, "glm-4-flash", zreq);
        assert(find(zreq[..], "\"model\":\"glm-4-flash\"") >= 0 && find(zreq[..], "\\\"KChat\\\"\\nLine2") >= 0);
        var zout: u8[>..] = [];
        var zerr: u8[>..] = [];
        assert(translator::parse_zhipu_response("{\"choices\":[{\"message\":{\"content\":\" \\\"分布式架构很清晰\\\" \"}}]}", zout, zerr));
        assert(zout[..] == "分布式架构很清晰");
        assert(!translator::parse_zhipu_response("{\"error\":{\"message\":\"Invalid API key\"}}", zout, zerr) && zerr[..] == "Invalid API key");
        var mm_out: u8[>..] = [];
        assert(translator::parse_mymemory_response("{\"responseStatus\":200,\"responseData\":{\"translatedText\":\"KChat &amp; KStack\"}}", mm_out));
        assert(mm_out[..] == "KChat & KStack");

        // Hovering a text message surfaces quick translate button (21600000+i); clicking translates and shows card (21700000+i)
        var tmsg = ux.messages[0];
        chat_state::set128(tmsg.msg_id, "msg-tr-1");
        chat_state::set64(tmsg.msg_type, "kchat:text");
        tmsg.text.clear();
        tmsg.text.append("Hello from KChat desktop");
        tmsg.is_recalled = false;
        tmsg.is_send = false;
        ux.messages.push(tmsg);
        let tidx = ux.messages.len - 1;
        chat_state::set128(ux.hover_msg_id, "msg-tr-1");
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        let qtr_r = bounds_of(utree, 21600000 + tidx);
        assert(qtr_r.w == 28.0 && qtr_r.h == 26.0);
        let qtr_act = click_node(drv, app, utree, keymap, contexts, router, uui, 21600000 + tidx);
        assert(qtr_act == kchat_ui::ACT_MSG_TRANSLATE_BASE + tidx);
        var dummy_fld = kchat_ui::FLD_NONE;
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, qtr_act));
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        let tr_card_r = bounds_of(utree, 21700000 + tidx);
        let tr_body_r = bounds_of(utree, 21750000 + tidx);
        assert(tr_card_r.w > 120.0 && tr_card_r.h >= 44.0 && tr_body_r.w > 80.0);
        assert(text_select::wants_ibeam(uui, utree, tr_body_r.x + 8.0, tr_body_r.y + 8.0, 1.0, false));
        // Clicking Hide button (21790000+tidx) collapses the translation card
        let hide_act = click_node(drv, app, utree, keymap, contexts, router, uui, 21790000 + tidx);
        assert(hide_act == kchat_ui::ACT_MSG_TRANSLATE_BASE + tidx);
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, hide_act));
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        for n in utree.nodes { assert(n.id != 21700000 + tidx); }

        // Zhipu API key save action
        dummy_fld = kchat_ui::FLD_ZHIPU_KEY;
        assert(kchat_ui::handle_text_input(ux, dummy_fld, "zhipu.testkey123"));
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_SAVE_ZHIPU_KEY));
        assert(ux.zhipu_api_key[..] == "zhipu.testkey123" && dummy_fld == kchat_ui::FLD_NONE);

        // Emoji spacing in text messages, Jumboji detection, and single ✓ read receipt
        var edisp:  u8[>..]                   = [];
        var espans: kgpui::TextHighlight[>..] = [];
        let epal = theme::palette(false, theme::ACCENT_BLUE);
        kchat_ui::format_message_display("I think I can't live without KChat😁", false, theme::ACCENT_BLUE, epal, edisp, espans);
        assert(edisp[..] == "I think I can't live without KChat 😁");
        kchat_ui::format_message_display("😁Hello😁!", false, theme::ACCENT_BLUE, epal, edisp, espans);
        assert(edisp[..] == "😁 Hello 😁!");
        kchat_ui::format_message_display("a 😁 b", false, theme::ACCENT_BLUE, epal, edisp, espans);
        assert(edisp[..] == "a 😁 b");
        assert(kchat_ui::is_emoji_only_msg("😁") && kchat_ui::is_emoji_only_msg("😁👍🔥"));
        assert(!kchat_ui::is_emoji_only_msg("😁👍🔥🎉") && !kchat_ui::is_emoji_only_msg("KChat😁") && !kchat_ui::is_emoji_only_msg(""));

        // Multi-line quoted message sanitization: single-line preview, QuoteCard height=28, zero newlines
        var qclean: u8[>..] = [];
        message::single_line_preview("line1\nline2\r\n  line3\tline4", qclean, 120);
        assert(qclean[..] == "line1 line2 line3 line4");
        ux.nav = chat_state::NAV_CHATS;
        ux.has_active_conv = true;
        var qmsg = ux.messages[0];
        chat_state::set128(qmsg.msg_id, "msg-quote-multiline");
        chat_state::set64(qmsg.msg_type, "kchat:text");
        qmsg.is_send = true;
        qmsg.is_read = true;
        qmsg.read_count = 1;
        qmsg.is_recalled = false;
        qmsg.text.clear();
        qmsg.text.append("I think I can't live without KChat😁");
        qmsg.quoted_id.clear();
        qmsg.quoted_id.append("msg-demo-1");
        qmsg.reply_preview.clear();
        qmsg.reply_preview.append("First line\nSecond line\r\nThird line\nFourth line");
        ux.messages.push(qmsg);
        let qidx = ux.messages.len - 1;
        var qp_out: u8[>..] = [];
        chat_state::make_quote_preview(qmsg, false, qp_out);
        assert(qp_out[..] == "I think I can't live without KChat😁");
        var photo_m = qmsg;
        chat_state::set64(photo_m.msg_type, message::MSG_IMG);
        chat_state::set128(photo_m.file_name, "pic.png");
        chat_state::make_quote_preview(photo_m, false, qp_out);
        assert(qp_out[..] == "[Photo] pic.png");
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        let qcard_b = bounds_of(utree, 100000 + qidx * 16 + 11);
        assert(qcard_b.h == 28.0);
        // Vector checkmark icon slot (24070000+qidx) replaces raw font '✓' glyph
        let chk_b = bounds_of(utree, 24070000 + qidx);
        assert(chk_b.w == 12.0 && chk_b.h == 12.0);
        var checked_qtxt = false;
        var saw_raw_check = false;
        for rec in uui.records {
            let rtxt = uui.bytes[rec.text..rec.name];
            if rec.element.id == 24950000 + qidx {
                checked_qtxt = true;
                assert(find(rtxt, "\n") < 0 && find(rtxt, "First line Second line Third line") >= 0);
            }
            if find(rtxt, "✓") >= 0 { saw_raw_check = true; }
        }
        assert(checked_qtxt && !saw_raw_check);

        // Persian (فارسی) localization, RTL layout & text direction, and Settings user controls
        assert(message::resolve_rtl(message::RTL_AUTO, message::LANG_FA));
        assert(!message::resolve_rtl(message::RTL_AUTO, message::LANG_EN));
        assert(!message::resolve_rtl(message::RTL_AUTO, message::LANG_ZH));
        assert(!message::resolve_rtl(message::RTL_LTR, message::LANG_FA));
        assert(message::resolve_rtl(message::RTL_RTL, message::LANG_EN));
        assert(message::has_rtl_script("سلام دنیا") && message::has_rtl_script("مرحبا") && message::has_rtl_script("שלום"));
        assert(!message::has_rtl_script("Hello KChat"));
        // Regression: CJK fullwidth punctuation (U+FF00..U+FFFF: ？，！：（）) must NEVER flip composer/messages to RTL
        assert(!message::has_rtl_script("你能提高服务器的配置吗？"));
        assert(!message::has_rtl_script("你好，世界！测试：完成；（OK）"));
        // Verify Chinese draft with fullwidth ？ stays LTR left-aligned with caret anchored on the left
        ux.in_composer.clear();
        ux.in_composer.append("你能提高服务器的配置吗？");
        ux.draft_cursor = -1;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        var checked_cjk_ltr = false;
        for ci in uui.records.len {
            if uui.records[ci].element.id == 241 {
                checked_cjk_ltr = true;
                assert(!uui.records[ci].element.style.rtl);
                assert(uui.records[ci].element.alignment == kgpui::TextAlign.Left);
                let cbox = utree.nodes[ci].bounds;
                var ccaret = kgpui::Rect { .. };
                var cclip = kgpui::Rect { .. };
                assert(kchat_ui::input_caret_and_clip(uui, utree, ux, kchat_ui::FLD_COMPOSER, 1.0, -1, ccaret, cclip));
                assert(ccaret.x >= cbox.x && ccaret.x < cbox.x + cbox.w * 0.6);
                break;
            }
        }
        assert(checked_cjk_ltr);
        // Verify genuine Persian draft in LTR UI flips to RTL right-aligned AND keeps caret anchored to right-side text
        ux.in_composer.clear();
        ux.in_composer.append("سلام دنیا");
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        var checked_fa_caret = false;
        for ci in uui.records.len {
            if uui.records[ci].element.id == 241 {
                checked_fa_caret = true;
                assert(uui.records[ci].element.style.rtl);
                assert(uui.records[ci].element.alignment == kgpui::TextAlign.Right);
                let cbox = utree.nodes[ci].bounds;
                var ccaret = kgpui::Rect { .. };
                var cclip = kgpui::Rect { .. };
                assert(kchat_ui::input_caret_and_clip(uui, utree, ux, kchat_ui::FLD_COMPOSER, 1.0, -1, ccaret, cclip));
                assert(ccaret.x > cbox.x + cbox.w * 0.5 && ccaret.x <= cbox.x + cbox.w);
                break;
            }
        }
        assert(checked_fa_caret);
        ux.in_composer.clear();
        assert(translator::detect_target_lang("Hello world", false, message::LANG_FA) == translator::TARGET_FA);
        assert(translator::detect_target_lang("سلام دنیا", false, message::LANG_FA) == translator::TARGET_EN);
        assert(translator::detect_target_lang("سلام دنیا", true, message::LANG_ZH) == translator::TARGET_ZH);

        // Switch language to Persian (ACT_LANG_FA) and verify RTL mirroring
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_LANG_FA));
        assert(ux.lang == message::LANG_FA && !ux.zh && ux.rtl);
        assert(theme::tr(ux.zh, "Chats", "消息") == "گفتگوها");
        assert(theme::tr(ux.zh, "Settings", "设置") == "تنظیمات");

        // In RTL mode on 1120px viewport, NavRail (id 100) mirrors to the right edge (x == 1060) and composer aligns right
        ux.nav = chat_state::NAV_CHATS;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        assert(bounds_of(utree, 100).x >= 1055.0);
        var checked_composer_rtl = false;
        for rec in uui.records {
            if rec.element.id == 241 {
                checked_composer_rtl = true;
                assert(rec.element.style.rtl && rec.element.alignment == kgpui::TextAlign.Right);
            }
        }
        assert(checked_composer_rtl);

        // User can override Layout Direction to LTR while keeping Persian UI (ACT_RTL_LTR)
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_RTL_LTR));
        assert(ux.lang == message::LANG_FA && !ux.rtl && ux.rtl_mode == message::RTL_LTR);
        ux.nav = chat_state::NAV_CHATS;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        assert(bounds_of(utree, 100).x <= 1.0);

        // User can force RTL even in English UI (ACT_RTL_RTL)
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_LANG_EN));
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_RTL_RTL));
        assert(ux.lang == message::LANG_EN && ux.rtl && ux.rtl_mode == message::RTL_RTL);
        ux.nav = chat_state::NAV_CHATS;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        assert(bounds_of(utree, 100).x >= 1055.0);

        // Restore default language & RTL auto mode
        chat_state::set_language(ux, message::LANG_ZH, false);
        chat_state::set_rtl_mode(ux, message::RTL_AUTO);

        // Voice Input (WeChat + KCode dictation): domain meter, WAV/multipart codec, caret insertion, green glow & VoiceWave UI
        assert(voice::normalize_rms(0.0) == 0.0 && voice::normalize_rms(-1.0) == 0.0 && voice::normalize_rms(1.0) == 1.0);
        let mid_rms = voice::normalize_rms(0.02);
        assert(mid_rms > 0.2 && mid_rms < 0.8);
        assert(voice::bar_height(0.0) == 3.0 && voice::bar_height(1.0) == 16.0);
        assert(voice::is_short_tap(299) && !voice::is_short_tap(300));
        assert(!voice::should_finish_on_release(299, 6400));
        assert(!voice::should_finish_on_release(4000, 0));
        assert(!voice::should_finish_on_release(4000, 3199));
        assert(voice::should_finish_on_release(300, 3200));
        for mask in 4 {
            let cloud = (mask & 1) != 0;
            let system = (mask & 2) != 0;
            assert(voice::resolve_engine(voice::ENGINE_AUTO, cloud, system) == voice::ENGINE_KASR);
            assert(voice::resolve_engine(voice::ENGINE_ZHIPU, cloud, system) ==
                (if cloud { voice::ENGINE_ZHIPU } else { voice::ENGINE_AUTO }));
            assert(voice::resolve_engine(voice::ENGINE_SYSTEM, cloud, system) ==
                (if system { voice::ENGINE_SYSTEM } else { voice::ENGINE_AUTO }));
        }

        // KCode Meter: 60ms stepping + 0.62 exponential release decay + freeze
        var vm = voice::Meter { .. };
        voice::meter_start(vm, 1000);
        assert(voice::meter_record(vm, 1005, 0.1));
        assert(!voice::meter_record(vm, 1030, 0.0));
        assert(voice::meter_record(vm, 1185, 0.0));
        assert(vm.bars.len == 4 && vm.bars[0] > 0.5 && vm.bars[1] < vm.bars[0] && vm.bars[3] < vm.bars[1]);
        voice::meter_freeze(vm);
        assert(!voice::meter_record(vm, 1400, 0.5));

        // 16kHz PCM16 RMS, RIFF/WAVE encoder, and Zhipu/OpenAI multipart + JSON parser
        var pcm_buf: u8[>..] = [];
        for _ in 160 {
            pcm_buf.push(0x00); pcm_buf.push(0x40); // +16384 (~0.5 amplitude)
        }
        assert(voice::pcm16_rms(pcm_buf[..]) > 0.45);
        var wav_buf: u8[>..] = [];
        voice::encode_wav(pcm_buf[..], voice::SAMPLE_RATE, wav_buf);
        assert(wav_buf.len == 44 + pcm_buf.len && wav_buf[0..4] == "RIFF" && wav_buf[8..12] == "WAVE" && wav_buf[36..40] == "data");
        var mp_buf: u8[>..] = [];
        voice::build_asr_multipart(wav_buf[..], "glm-asr-2512", "zh", "----TestBound", mp_buf);
        assert(find(mp_buf[..], "glm-asr-2512") >= 0 && find(mp_buf[..], "filename=\"voice.wav\"") >= 0 && find(mp_buf[..], "RIFF") >= 0);
        var asr_txt: u8[>..] = [];
        var asr_err: u8[>..] = [];
        assert(voice::parse_asr_response("{\"text\":\"  哈喽，今天三点开会  \"}", asr_txt, asr_err) && asr_txt[..] == "哈喽，今天三点开会");
        assert(!voice::parse_asr_response("{\"error\":{\"message\":\"Invalid key\"}}", asr_txt, asr_err) && asr_err[..] == "Invalid key");

        assert(!voice::may_record(voice::ENGINE_AUTO, true, 1, 1));
        assert(!voice::may_record(voice::ENGINE_KASR, true, 2, 1));
        assert(!voice::may_record(voice::ENGINE_ZHIPU, true, 0, 1));
        assert(!voice::may_record(voice::ENGINE_SYSTEM, true, 1, -1));
        assert(!voice::may_record(voice::ENGINE_SYSTEM, true, 1, 0));
        assert(voice::may_record(voice::ENGINE_SYSTEM, true, 1, 1));
        assert(voice::may_record(voice::ENGINE_KASR, true, 1, -1));
        assert(voice::may_record(voice::ENGINE_KASR, false, 2, 2));
        // Speech model manifest and URLs
        assert(voice::model_size(voice::MODEL_TINY) == 77691713 && voice::model_size(voice::MODEL_BASE) == 147951465 && voice::model_size(voice::MODEL_SMALL) == 190085487);
        assert(voice::model_sha256(voice::MODEL_TINY).len == 64 && voice::model_sha256(voice::MODEL_BASE).len == 64 && voice::model_sha256(voice::MODEL_SMALL).len == 64);
        assert(voice::model_index_by_id("whisper-base") == voice::MODEL_BASE && voice::model_index_by_id("whisper-small-q5") == voice::MODEL_SMALL && voice::model_index_by_id("unknown") == voice::MODEL_TINY);
        var m_url: u8[>..] = [];
        voice::model_download_url(voice::MODEL_TINY, "", m_url);
        assert(find(m_url[..], "huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.bin") >= 0);
        voice::model_download_url(voice::MODEL_SMALL, "https://hf-mirror.com/", m_url);
        assert(m_url[..] == "https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/ggml-small-q5_1.bin");
        var m_mark: u8[>..] = [];
        voice::model_marker(voice::MODEL_TINY, m_mark);
        assert(find(m_mark[..], "ggml-tiny.bin") >= 0 && find(m_mark[..], voice::model_sha256(voice::MODEL_TINY)) == 0);

        // The microphone follows the screenshot menu. The voice message icon precedes Send.
        // Translate button (251) is HIDDEN when composer is empty and APPEARS once text is typed.
        ux.nav = chat_state::NAV_CHATS;
        ux.has_active_conv = true;
        ux.voice_phase = voice::PHASE_IDLE;
        ux.in_composer.clear();
        chat_state::clear_draft_translation(ux);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        let b242 = bounds_of(utree, 242);
        let b250 = bounds_of(utree, 250);
        assert(b250.w == 28.0 && b250.h == 28.0);
        let pay_btn = bounds_of(utree, 252);
        let shot_menu = bounds_of(utree,24801);
        let note_btn = bounds_of(utree,2468);
        assert(shot_menu.x+shot_menu.w < pay_btn.x && pay_btn.x-shot_menu.x-shot_menu.w <= 12.0);
        assert(pay_btn.x+pay_btn.w < b250.x && b250.x-pay_btn.x-pay_btn.w <= 12.0);
        assert(note_btn.x+note_btn.w < b242.x && b242.x-note_btn.x-note_btn.w <= 12.0);
        for n in utree.nodes { assert(n.id != 251); }
        for rec in uui.records {
            if rec.element.id == 250 { assert(rec.element.background.is_transparent()); }
        }
        // Clicking the text composer must only focus text input. It must not
        // create a voice request or change the idle voice phase.
        ux.voice_action_req = 0;
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 241) ==
               kchat_ui::ACT_FIELD_BASE + kchat_ui::FLD_COMPOSER);
        assert(ux.voice_action_req == 0 && ux.voice_phase == voice::PHASE_IDLE);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 250) == kchat_ui::ACT_VOICE_TOGGLE);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 2468) == kchat_ui::ACT_VOICE_NOTE);
        ux.voice_note_owner = ux.session.user_id;
        ux.voice_phase = voice::PHASE_LISTENING;
        assert(kchat_ui::render_kchat(uui,utree,ustate,uvp,ux,kchat_ui::FLD_COMPOSER,1.0));
        assert(click_node(drv,app,utree,keymap,contexts,router,uui,2468) == kchat_ui::ACT_VOICE_NOTE);
        assert(click_node(drv,app,utree,keymap,contexts,router,uui,2466) == kchat_ui::ACT_VOICE_CANCEL);
        assert(has_node(utree,250) && !has_node(utree,242) && bounds_of(utree,2462).w == 200);
        chat_state::cancel_voice_state(ux);

        // Dictation stays on the left and keeps the draft. Translation is configured in settings.
        ux.voice_serial = 7;
        ux.voice_phase = voice::PHASE_LISTENING;
        ux.voice_elapsed_sec = 4;
        ux.voice_auto_translate = false;
        chat_state::set128(ux.voice_target, ux.active_target[..]);
        ux.voice_ch_type = ux.active_ch_type;
        ux.voice_levels.clear();
        ux.voice_levels.append(vm.bars[..]);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        assert(!has_node(utree,2462) && !has_node(utree,2466) && !has_node(utree,2467));
        assert(has_node(utree,24640) && has_node(utree,voice_meter::INDICATOR) && has_node(utree,voice_meter::FIRST_BAR + voice_meter::BAR_COUNT - 1));
        assert(!has_node(utree,243) && !has_node(utree,247) && !has_node(utree,252));
        assert(bounds_of(utree,24640).x + bounds_of(utree,24640).w <= bounds_of(utree,250).x);
        assert(bounds_of(utree,250).x < bounds_of(utree,2468).x && has_node(utree,242));
        assert(!voice_note::dictation_due(449) && voice_note::dictation_due(450));

        for phase in [voice::PHASE_STARTING, voice::PHASE_LISTENING, voice::PHASE_FINALIZING] {
            ux.voice_phase = phase;
            assert(kchat_ui::render_kchat(uui,utree,ustate,uvp,ux,kchat_ui::FLD_COMPOSER,1.0));
            assert(click_node(drv,app,utree,keymap,contexts,router,uui,224) == kchat_ui::ACT_FIND);
            assert(click_node(drv,app,utree,keymap,contexts,router,uui,227) == kchat_ui::ACT_TOGGLE_INSPECTOR);
        }
        assert(kchat_ui::handle_action(ux,wsc,dummy_fld,kchat_ui::ACT_VOICE_TOGGLE));
        assert(ux.voice_phase == voice::PHASE_IDLE && ux.voice_action_req == 4);
        ux.voice_action_req = 0;
        ux.voice_target = ux.active_target;
        ux.voice_ch_type = ux.active_ch_type;
        ux.voice_phase = voice::PHASE_LISTENING;
        // Transcript insertion lands at caret with smart ASCII spacing and rejects stale serials
        ux.in_composer.clear();
        ux.in_composer.append("Hello");
        ux.draft_cursor = -1;
        assert(!chat_state::apply_voice_transcript(ux, 7, "early") && ux.voice_phase == voice::PHASE_LISTENING);
        ux.voice_phase = voice::PHASE_FINALIZING;
        assert(!chat_state::apply_voice_transcript(ux, 6, "stale")); // wrong serial ignored
        assert(chat_state::apply_voice_transcript(ux, 7, "world"));
        assert(ux.in_composer[..] == "Hello world" && ux.voice_phase == voice::PHASE_IDLE);

        // Voice -> Translation integration: enabling voice translation (ACT_VOICE_AUTO_TR) automatically translates spoken text
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_VOICE_AUTO_TR) && ux.voice_auto_translate);
        ux.in_composer.clear();
        ux.voice_serial = 8;
        ux.voice_phase = voice::PHASE_FINALIZING;
        chat_state::set128(ux.voice_target, ux.active_target[..]);
        ux.voice_ch_type = ux.active_ch_type;
        assert(chat_state::apply_voice_transcript(ux, 8, "语音测试翻译"));
        assert(ux.in_composer[..] == "语音测试翻译" && ux.draft_tr_open && ux.draft_tr_text[..] == "[EN] 语音测试翻译");
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_VOICE_AUTO_TR) && !ux.voice_auto_translate);
        chat_state::clear_draft_translation(ux);

        // Voice engine selection actions
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_VOICE_ENG_ZHIPU) && ux.voice_engine == voice::ENGINE_ZHIPU);
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_VOICE_ENG_AUTO));
        assert(voice::resolve_engine(ux.voice_engine, true, true) == voice::ENGINE_KASR);

        // Pre-send Composer Quick Translation (Cmd/Ctrl+Shift+T): live EN/ZH/FA preview, bilingual toggle, replace & 1-click send
        var dk: u8[>..] = [];
        translator::format_draft_key(42, dk);
        assert(dk[..] == "__draft_tr__:42" && translator::parse_draft_seq(dk[..]) == 42);
        assert(translator::parse_draft_seq("msg-demo-1") == -1 && translator::parse_draft_seq("__draft_tr__:abc") == -1);
        var bi_out: u8[>..] = [];
        translator::compose_bilingual("明天三点开会", "Meeting at 3 PM tomorrow", bi_out);
        assert(bi_out[..] == "明天三点开会\nMeeting at 3 PM tomorrow");

        ux.nav = chat_state::NAV_CHATS;
        ux.has_active_conv = true;
        ux.voice_phase = voice::PHASE_IDLE;
        ux.in_composer.clear();
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        // Empty composer hides translate icon (251), and shortcut on empty draft stays closed
        for n in utree.nodes { assert(n.id != 251); }
        assert(!kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_DRAFT_TR_TOGGLE) && !ux.draft_tr_open);

        // Type Chinese -> Translate icon (251) appears before the voice message and Send buttons; clicking opens DraftTranslateBar
        ux.in_composer.append("明天三点开会");
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        let b250_pos = bounds_of(utree, 250);
        let b251_pos = bounds_of(utree, 251);
        let b242_pos = bounds_of(utree, 242);
        assert(b251_pos.w == 28.0 && b251_pos.h == 28.0 && b250_pos.x + b250_pos.w < b251_pos.x && b251_pos.x + b251_pos.w < bounds_of(utree,2468).x && bounds_of(utree,2468).x+28 < b242_pos.x);
        let tr_tog = click_node(drv, app, utree, keymap, contexts, router, uui, 251);
        assert(tr_tog == kchat_ui::ACT_DRAFT_TR_TOGGLE);
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, tr_tog));
        assert(ux.draft_tr_open && ux.draft_tr_target == translator::TARGET_EN && ux.draft_tr_status == translator::STATUS_READY);
        assert(ux.draft_tr_text[..] == "[EN] 明天三点开会");
        // Stale sequence result is ignored
        assert(!chat_state::apply_draft_translation_result(ux, ux.draft_tr_seq - 1, true, "stale", ""));
        assert(ux.draft_tr_text[..] == "[EN] 明天三点开会");

        // Switch preview target to Persian (23854 -> ACT_DRAFT_TR_FA) and verify RTL alignment on preview node (23856)
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        assert(bounds_of(utree, 2385).h >= 54.0);
        let fa_tr_act = click_node(drv, app, utree, keymap, contexts, router, uui, 23854);
        assert(fa_tr_act == kchat_ui::ACT_DRAFT_TR_FA);
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, fa_tr_act));
        assert(ux.draft_tr_target == translator::TARGET_FA && ux.draft_tr_text[..] == "[FA] 明天三点开会");
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        var checked_pv_rtl = false;
        for rec in uui.records {
            if rec.element.id == 23856 {
                checked_pv_rtl = true;
                assert(rec.element.style.rtl && rec.element.alignment == kgpui::TextAlign.Right);
            }
        }
        assert(checked_pv_rtl);

        // Bilingual toggle (23855) + Replace (23857) replaces draft with "orig\ntranslated" and closes preview
        let bi_act = click_node(drv, app, utree, keymap, contexts, router, uui, 23855);
        assert(bi_act == kchat_ui::ACT_DRAFT_TR_BI && kchat_ui::handle_action(ux, wsc, dummy_fld, bi_act) && ux.draft_tr_bilingual);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        let rep_act = click_node(drv, app, utree, keymap, contexts, router, uui, 23857);
        assert(rep_act == kchat_ui::ACT_DRAFT_TR_REPLACE && kchat_ui::handle_action(ux, wsc, dummy_fld, rep_act));
        assert(!ux.draft_tr_open && ux.in_composer[..] == "明天三点开会\n[FA] 明天三点开会");

        // 1-click Send translated (23858 -> ACT_DRAFT_TR_SEND) sends translated message & clears composer + bar
        ux.draft_tr_bilingual = false;
        ux.in_composer.clear();
        ux.in_composer.append("收到，马上处理");
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, kchat_ui::ACT_DRAFT_TR_EN));
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        let before_send_cnt = ux.messages.len;
        let snd_act = click_node(drv, app, utree, keymap, contexts, router, uui, 23858);
        assert(snd_act == kchat_ui::ACT_DRAFT_TR_SEND && kchat_ui::handle_action(ux, wsc, dummy_fld, snd_act));
        assert(!ux.draft_tr_open && ux.in_composer.len == 0 && ux.messages.len == before_send_cnt + 1);
        assert(ux.messages[ux.messages.len - 1].text[..] == "[EN] 收到，马上处理");

        // Universal dynamic-tint vector icon slots across Favorites modal, DraftTranslateBar & ReplyBar
        assert(kchat_ui::icon_slot_id(903, kchat_ui::IC_TINT_ACCENT, 506) == 93506203);
        assert(kchat_ui::icon_slot_id(927, kchat_ui::IC_TINT_ACCENT, 602) == 93602227);
        ux.favorites.clear();
        var fitem = protocol::FavoriteMsgPb { created_time: ws_client::now_ms(), .. };
        chat_state::set128(fitem.msg.msg_id, "fav-ic-1");
        chat_state::set128(fitem.msg.sender_id, "peer-a");
        chat_state::set128(fitem.msg.sender_name, "0x8060...c22b");
        chat_state::set128(fitem.msg.target_id, "peer-a");
        chat_state::set64(fitem.msg.msg_type, message::MSG_TEXT);
        chat_state::set4096(fitem.msg.msg_content, "{\"content\":\"hello saved\"}");
        ux.favorites.push(fitem);
        ux.modal = chat_state::MODAL_FAVORITES;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        assert(bounds_of(utree, kchat_ui::icon_slot_id(903, kchat_ui::IC_TINT_ACCENT, 506)).w >= 16.0);
        assert(bounds_of(utree, kchat_ui::icon_slot_id(909, kchat_ui::IC_TINT_INK, 600)).w >= 11.0);
        assert(bounds_of(utree, kchat_ui::icon_slot_id(911, kchat_ui::IC_TINT_INK, 601)).w >= 11.0);
        assert(bounds_of(utree, kchat_ui::icon_slot_id(927, kchat_ui::IC_TINT_ACCENT, 602)).w >= 11.0);
        assert(bounds_of(utree, kchat_ui::icon_slot_id(908, kchat_ui::IC_TINT_DANGER, 603)).w >= 11.0);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 28709) == kchat_ui::ACT_FAV_COPY_BASE);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 28950) == kchat_ui::ACT_FAV_FWD_BASE);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 28707) == kchat_ui::ACT_FAV_JUMP_BASE);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 28708) == kchat_ui::ACT_FAV_DEL_BASE);
        ux.modal = chat_state::MODAL_NONE;

        // Notification user avatar: sender tracking, pure-K monogram PNG synthesis & in-app NotifyBanner avatar (1141)
        chat_state::queue_notification(ux, "Ramin", "", "okay", "peer-ramin", 1, true, false, "peer-ramin", "Ramin");
        assert(ux.notify_sender_id[..] == "peer-ramin" && ux.notify_sender_name[..] == "Ramin");
        var empty_faces: kgpui::TrueTypeFace[>..] = [];
        var mono_png:    u8[>..]                  = [];
        assert(gallery::render_monogram_png(empty_faces[..], "peer-ramin", "R", mono_png));
        assert(mono_png.len > 64 && mono_png[0] == 137 && mono_png[1] == 80 && mono_png[2] == 78 && mono_png[3] == 71);
        var dec_rgba: u8[>..<] = [];
        let dec_w, dec_h, dec_ok = media_io::decode_image_fast(dec_rgba, mono_png[..]);
        assert(dec_ok && dec_w == 128 && dec_h == 128);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_NONE, 1.0));
        let b1141 = bounds_of(utree, 1141);
        assert(b1141.w == 36.0 && b1141.h == 36.0);
        chat_state::dismiss_notification_banner(ux);

        // Full searchable emoji reactions: QuickReact '+' (29110) -> search all 200 emojis -> react with 🔥 -> dynamic reaction pill + toggle!
        assert(kchat_ui::reaction_glyph("🔥") == "🔥" && kchat_ui::reaction_glyph("+1") == "👍");
        assert(kchat_ui::canonical_reaction_key("👍") == "+1" && kchat_ui::canonical_reaction_key("🔥") == "🔥");
        ux.nav = chat_state::NAV_CHATS;
        ux.has_active_conv = true;
        ux.modal = chat_state::MODAL_NONE;
        ux.faces_open = false;
        assert(ux.messages.len > 0);
        let rmsg_idx = ux.messages.len - 1;
        let rmsg_id = ux.messages[rmsg_idx].msg_id;
        ux.message_menu = rmsg_id;
        ux.menu_x = 420.0; ux.menu_y = 260.0;
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        let more_act = click_node(drv, app, utree, keymap, contexts, router, uui, 29119);
        assert(more_act == kchat_ui::ACT_REACT_MORE_BASE + rmsg_idx);
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, more_act));
        assert(ux.faces_open && ux.react_picker_mid[..] == rmsg_id[..] && dummy_fld == kchat_ui::FLD_FACE_SEARCH);
        assert(kchat_ui::handle_text_input(ux, dummy_fld, "fire"));
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, dummy_fld, 1.0));
        let fire_idx = emoji::index_of("🔥");
        assert(fire_idx >= 0);
        let pick_fire = click_node(drv, app, utree, keymap, contexts, router, uui, 25000 + fire_idx);
        assert(pick_fire == kchat_ui::ACT_FACE_BASE + fire_idx);
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, pick_fire));
        assert(!ux.faces_open && ux.react_picker_mid.len == 0 && kchat_ui::user_reacted_key(ux, rmsg_id[..], "🔥"));
        // Verify dynamic reaction pill renders and clicking it toggles 🔥 back off
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        assert(bounds_of(utree, 23550000 + rmsg_idx).w > 18.0);
        let pill_act = click_node(drv, app, utree, keymap, contexts, router, uui, 23000000 + rmsg_idx * 16);
        assert(pill_act == kchat_ui::ACT_REACT_PILL_BASE + rmsg_idx * 16);
        assert(kchat_ui::handle_action(ux, wsc, dummy_fld, pill_act));
        assert(!kchat_ui::user_reacted_key(ux, rmsg_id[..], "🔥"));

        // Hover quick-action toolbar (Feishu/Slack style): hovering a message row renders segmented pill [Like | Emoji | Quote | Fwd | Translate | More]
        chat_state::set128(ux.hover_msg_id, chat_state::msg_translate_key(ux.messages[rmsg_idx]));
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, ux, kchat_ui::FLD_COMPOSER, 1.0));
        assert(bounds_of(utree, 21560000 + rmsg_idx).w >= 140.0 && bounds_of(utree, 21560000 + rmsg_idx).h == 28.0);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 21570000 + rmsg_idx) == kchat_ui::ACT_REACT_ALT_BASE + rmsg_idx * 4);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 21575000 + rmsg_idx) == kchat_ui::ACT_REACT_MORE_BASE + rmsg_idx);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 21580000 + rmsg_idx) == kchat_ui::ACT_MSG_REPLY_BASE + rmsg_idx);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 21585000 + rmsg_idx) == kchat_ui::ACT_MSG_FWD_BASE + rmsg_idx);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 21600000 + rmsg_idx) == kchat_ui::ACT_MSG_TRANSLATE_BASE + rmsg_idx);
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 21590000 + rmsg_idx) == kchat_ui::ACT_MENU_BASE + rmsg_idx);
        ux.hover_msg_id.clear();

        // Regression: remark name sync in @mention insertion, group mosaic (no '0' for 0x...), and group_portrait backdrop suppression
        ux.active_ch_type = 2;
        chat_state::set128(ux.active_target, "grp_kense_reg");
        var rf = api_client::UserItem { .. };
        chat_state::set128(rf.user_id, "u_ramin");
        chat_state::set128(rf.nickname, "0x8060...c22b");
        chat_state::set128(rf.display_name, "Ramin");
        ux.friends.push(rf);
        var rm = api_client::UserItem { .. };
        chat_state::set128(rm.user_id, "u_ramin");
        chat_state::set128(rm.nickname, "0x8060...c22b");
        ux.group_members.clear();
        ux.group_members.push(rm);
        ux.in_composer.clear();
        ux.in_composer.append("@");
        ux.mention_start = 0;
        ux.has_editing = false;
        assert(chat_state::insert_mention(ux, 0, 0));
        assert(ux.in_composer[..] == "@Ramin ");
        // Also verify gallery::suppress_avatar_backdrop hides inner mosaic tiles inside a group portrait box
        var gsc = kgpui::Scene { .. };
        let gbox = kgpui::Rect { 10.0, 10.0, 36.0, 36.0 };
        gsc.draw(uvp, kgpui::Rect { 12.0, 12.0, 15.0, 15.0 }, theme::hex(0x2563eb), kgpui::Paint.Fill { 3.0 });
        gsc.draw(uvp, gbox, theme::hex(0xd4d4d8), kgpui::Paint.Stroke { 7.0, 1.0 });
        gsc.draw(uvp, kgpui::Rect { 80.0, 10.0, 36.0, 36.0 }, theme::hex(0x2563eb), kgpui::Paint.Fill { 6.0 });
        gallery::suppress_avatar_backdrop(gsc, gbox);
        assert(gsc.commands[0].opacity == 0.0 && gsc.commands[1].opacity == 1.0 && gsc.commands[2].opacity == 1.0);

        // WeChat-style Crypto Red Packet & Transfer UI flow (demo mode) + logout zero-leak
        var pst = chat_state::KChatState { .. };
        var pws = ws_client::WsClient { .. };
        chat_state::seed_demo_state(pst);
        let init_usdt = pst.pay_avail[0];
        assert(init_usdt > 0 && pst.pay_locked[0] == 0);
        var pfld: i32 = kchat_ui::FLD_COMPOSER;
        // 1v1 chat: single converged pay icon button (252) on toolbar, voice input (250) immediately to its right
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, pst, pfld, 1.0));
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 252) == pay_ui::ACT_OPEN_SEND_RP);
        assert(!has_node(utree, 253));
        assert(bounds_of(utree, 250).x > bounds_of(utree, 252).x && bounds_of(utree, 250).x < bounds_of(utree, 242).x);
        // Click single pay icon -> unified modal opens with Red Packet | Transfer switcher -> switch to Transfer
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_OPEN_SEND_RP));
        assert(pst.modal == chat_state::MODAL_SEND_RED_PACKET);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, pst, pfld, 1.0));
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 38208) == pay_ui::ACT_OPEN_SEND_TX);
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_OPEN_SEND_TX));
        assert(pst.modal == chat_state::MODAL_SEND_TRANSFER && pfld == pay_ui::FLD_PAY_AMOUNT);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, pst, pfld, 1.0));
        // Verify all 6 multi-chain asset pills (USDT/USDC/TRX/ETH/BTC/SOL) render & TRON is selectable
        for a in crypto_pay::ASSET_COUNT { assert(has_node(utree, 38260 + a)); }
        assert(click_node(drv, app, utree, keymap, contexts, router, uui, 38260 + crypto_pay::ASSET_TRX) == pay_ui::ACT_PAY_ASSET_BASE + crypto_pay::ASSET_TRX);
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_PAY_ASSET_BASE + crypto_pay::ASSET_TRX));
        assert(pst.pay_asset == crypto_pay::ASSET_TRX && pst.pay_avail[crypto_pay::ASSET_TRX] > 0);
        // Switch back to USDT for the existing 12.50 USDT transfer assertions
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_PAY_ASSET_BASE + crypto_pay::ASSET_USDT));
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_OPEN_WALLET));
        assert(pst.modal == chat_state::MODAL_WALLET_SUMMARY);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, pst, pfld, 1.0));
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_WALLET_BACK));
        assert(pst.modal == chat_state::MODAL_SEND_TRANSFER);
        assert(kchat_ui::handle_text_input(pst, pay_ui::FLD_PAY_AMOUNT, "12.5"));
        assert(kchat_ui::handle_text_input(pst, pay_ui::FLD_PAY_MEMO, "晚餐AA"));
        let msg_before_tx = pst.messages.len;
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_PAY_SUBMIT_TX));
        assert(pst.modal == chat_state::MODAL_NONE && pst.messages.len == msg_before_tx + 1);
        assert(pst.messages[msg_before_tx].msg_type[..] == "kchat:transfer");
        assert(pst.pay_avail[0] == init_usdt - 12500000 && pst.pay_locked[0] == 12500000);
        // Open transfer card & accept receipt
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_OPEN_PAY_CARD + msg_before_tx));
        assert(pst.modal == chat_state::MODAL_TRANSFER_DETAIL);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, pst, pfld, 1.0));
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_PAY_ACCEPT_TX));
        assert(pst.pay_active_tx.status == crypto_pay::TX_ACCEPTED && pst.pay_locked[0] == 0);
        assert(kchat_ui::handle_action(pst, pws, pfld, kchat_ui::ACT_MODAL_CLOSE));
        // Switch to group chat -> send 3-share lucky red packet -> open cover -> claim -> verify best luck
        chat_state::select_conversation(pst, pws, "grp_core", 2);
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_OPEN_SEND_RP));
        assert(pst.modal == chat_state::MODAL_SEND_RED_PACKET);
        assert(kchat_ui::handle_text_input(pst, pay_ui::FLD_PAY_AMOUNT, "30"));
        assert(kchat_ui::handle_text_input(pst, pay_ui::FLD_PAY_COUNT, "3"));
        assert(kchat_ui::handle_text_input(pst, pay_ui::FLD_PAY_MEMO, "恭喜发财"));
        let msg_before_rp = pst.messages.len;
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_PAY_SUBMIT_RP));
        assert(pst.modal == chat_state::MODAL_NONE && pst.messages.len == msg_before_rp + 1);
        assert(pst.messages[msg_before_rp].msg_type[..] == "kchat:red_packet");
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_OPEN_PAY_CARD + msg_before_rp));
        assert(pst.modal == chat_state::MODAL_OPEN_RED_PACKET);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, pst, pfld, 1.0));
        assert(kchat_ui::handle_action(pst, pws, pfld, pay_ui::ACT_PAY_CLAIM_RP));
        assert(pst.pay_active_claims.len >= 1 && pst.pay_active_pkt.claimed_count >= 1);
        assert(kchat_ui::render_kchat(uui, utree, ustate, uvp, pst, pfld, 1.0));
        // Logout must zero all crypto pay state across all 6 assets
        chat_state::logout_local(pst, pws);
        assert(pst.pay_avail[0] == 0 && pst.pay_avail[crypto_pay::ASSET_TRX] == 0 && pst.pay_locked[0] == 0 && pst.pay_ledger.len == 0 && pst.pay_active_claims.len == 0 && pst.pay_demo_txs.len == 0 && pst.pay_demo_pkts.len == 0);

        // Dev debug flags & stateful page hot-reload snapshot roundtrip
        assert(dev_reload::parse_page_arg("chats") == chat_state::NAV_CHATS);
        assert(dev_reload::parse_page_arg("contacts") == chat_state::NAV_CONTACTS);
        assert(dev_reload::parse_page_arg("unknown") == -1);
        assert(dev_reload::parse_modal_arg("red-packet") == chat_state::MODAL_SEND_RED_PACKET);
        assert(dev_reload::parse_modal_arg("transfer") == chat_state::MODAL_SEND_TRANSFER);
        assert(dev_reload::parse_modal_arg("wallet") == chat_state::MODAL_WALLET_SUMMARY);
        assert(dev_reload::parse_modal_arg("nope") == -1);
        var hst = chat_state::KChatState { .. };
        var hws = ws_client::WsClient { .. };
        chat_state::seed_demo_state(hst);
        hst.nav = chat_state::NAV_CHATS;
        hst.modal = chat_state::MODAL_SEND_RED_PACKET;
        hst.pay_asset = crypto_pay::ASSET_TRX;
        hst.inspector_open = true;
        hst.dark = true;
        hst.in_composer.clear();
        hst.in_composer.append("热重载草稿保留");
        var hsnap: u8[>..] = [];
        dev_reload::serialize_state(hst, kchat_ui::FLD_COMPOSER, hsnap);
        var hst2 = chat_state::KChatState { .. };
        chat_state::seed_demo_state(hst2);
        var hfld2: i32 = kchat_ui::FLD_NONE;
        assert(dev_reload::apply_state(hst2, hws, hfld2, hsnap[..]));
        assert(hst2.nav == chat_state::NAV_CHATS && hst2.modal == chat_state::MODAL_SEND_RED_PACKET &&
               hst2.pay_asset == crypto_pay::ASSET_TRX && hst2.inspector_open && hst2.dark &&
               hst2.in_composer[..] == "热重载草稿保留" && hfld2 == kchat_ui::FLD_COMPOSER);
    }

    print("ui_test: all headless kgpui UI, input, validation, and click tests passed\n");
}
