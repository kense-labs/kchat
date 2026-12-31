// Test-only frame hooks for an isolated, offline Android emulator. A finished
// AAC file stands in for microphone input. The actual worker, package resource,
// transcript polling and draft application belong to the production app.
var g_android_dictation_phase: i32 = 0;

fn android_dictation_complete(current: bool, draft: bool, local_only: bool, clean: bool) -> bool
    ensures exact: result == (current && draft && local_only && clean)
    ensures isolated: !result || (local_only && clean)
{
    return current && draft && local_only && clean;
}

fn android_probe_mark(phase: i32, note: const u8[:]) {
    g_android_dictation_phase = phase;
    let _ = write_file_atomic(str(g_ui.sandbox_dir[..], "/probe.status"), note);
}

fn android_probe_start() {
    if g_android_dictation_phase != 0 { return; }
    let path = str(g_ui.sandbox_dir[..], "/probe.m4a");
    if !mobile_host::is_android_host() || !g_net_started || g_st.demo || g_st.session.active ||
       !ends_with(g_ui.sandbox_dir[..], "/com.kense_labs.kchat/files") ||
       stat_kind(path[..], false) != 1 || stat_kind(str(path[..], ".wav"), false) != 0 ||
       mobile_host::audio_decode_ptr() == 0 || mobile_host::asset_reader_ptr() == 0 {
        android_probe_mark(-1, "failed_initial_state");
        return;
    }
    // Ephemeral editor context only. No credentials, login or network.
    g_st.health_check_pending = false;
    g_st.update_next_auto_ms = 0;
    g_st.reconnect_next_ms = ws_client::mono_ms() + 180000;
    g_st.session = chat_state::Session { active:true, user_id:"android_fixture", .. };
    g_st.nav = chat_state::NAV_CHATS;
    g_st.has_active_conv = true;
    g_st.active_target = g_st.session.user_id;
    g_st.active_ch_type = 1;
    g_ui.intro_active = false;
    mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
    g_ui.tab = mobile_nav::TAB_CHATS;
    mobile_ui_chat::enter_conversation(g_st, g_ui);
    if !mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_CHAT) || g_st.in_composer.len != 0 ||
       g_st.outbox.len != 0 || g_st.voice_auto_translate || g_st.draft_tr_open ||
       !mobile_dictation::begin(g_dictation,g_st,g_net.auth_seq,ws_client::mono_ms()) ||
       !async_net::request_recording_asr(g_net,g_st.voice_serial,path[..],
           mobile_host::audio_decode_ptr(),mobile_host::asset_reader_ptr()) {
        android_probe_mark(-1, "failed_recording_dispatch");
        return;
    }
    android_probe_mark(1, "transcribing");
}

fn android_probe_check() {
    if g_android_dictation_phase != 1 || g_st.voice_phase == voice::PHASE_FINALIZING { return; }
    let path = str(g_ui.sandbox_dir[..], "/probe.m4a");
    let current = g_st.voice_phase == voice::PHASE_IDLE && !g_dictation.editor.active &&
        g_st.voice_serial > 0 && g_st.voice_serial == g_dictation.sequence && g_st.session.active &&
        g_st.active_target[..] == "android_fixture";
    let draft = g_st.in_composer[..] == "欢迎大家来体验达摩院推出的语音识别模型。";
    let local_only = !g_st.voice_send_on_done && g_st.outbox.len == 0 &&
        chat_state::draft_attachment_count(g_st) == 0 && !g_wsc.connected;
    let clean = stat_kind(path[..], false) == 0 && stat_kind(str(path[..], ".wav"), false) == 0;
    if !android_dictation_complete(current, draft, local_only, clean) {
        android_probe_mark(-1, if !draft { "failed_transcript" } else { "failed_state_or_cleanup" });
        return;
    }
    android_probe_mark(2, "passed_dictation");
}
