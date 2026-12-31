// App-internal iOS Simulator probe. ios_wallet.py links this fragment only to
// a disposable copy of mobile_main.k and calls it from the frame tick. The
// regular app has no test endpoint, generated password, or test fixtures.
var g_ios_case: u8[..12] = "";
var g_ios_step: i32 = 0;
var g_ios_next_ms: i64 = 0;

fn ios_session_matches(current: bool, reported_ios: bool, same_device: bool, same_label: bool) -> bool
    ensures exact: result == (current && reported_ios && same_device && same_label)
    ensures no_fallback: reported_ios || !result
{
    return current && reported_ios && same_device && same_label;
}

fn ios_import_rejected(pending: bool, error: bool, installed: bool, signed_in: bool) -> bool
    ensures exact: result == (!pending && error && !installed && !signed_in)
    ensures unchanged: !result || (!installed && !signed_in)
{
    return !pending && error && !installed && !signed_in;
}

fn ios_dictation_ready(consumed: bool, exact_draft: bool, local_only: bool, recording_gone: bool, wav_gone: bool) -> bool
    ensures complete: result == (consumed && exact_draft && local_only && recording_gone && wav_gone)
    ensures no_residue: !result || (local_only && recording_gone && wav_gone)
{
    return consumed && exact_draft && local_only && recording_gone && wav_gone;
}

fn ios_mark(step: i32, note: const u8[:]) {
    g_ios_step = step;
    let path = str(g_ui.sandbox_dir[..], "/probe.status");
    let _ = write_file_atomic(path[..], note);
}

// Supply the recorder's finished AAC file without opening the microphone.
// Only pump_runtime polls the worker and applies the result to the draft.
fn ios_begin_dictation() {
    let path = str(g_ui.sandbox_dir[..], "/probe.m4a");
    if stat_kind(path[..], false) != 1 || stat_kind(str(path[..], ".wav"), false) != 0 ||
       !g_st.session.active || g_st.session.user_id.len == 0 {
        ios_mark(-1, "failed_recording_fixture");
        return;
    }
    let owner = g_st.session.user_id;
    mobile_nav::nav_reset(g_ui.nav, mobile_nav::SCREEN_TABS);
    g_ui.tab = mobile_nav::TAB_CHATS;
    g_st.nav = chat_state::NAV_CHATS;
    chat_state::select_conversation(g_st, g_wsc, owner[..], 1, false);
    mobile_ui_chat::enter_conversation(g_st, g_ui);
    if !mobile_nav::nav_push(g_ui.nav, mobile_nav::SCREEN_CHAT) || g_st.in_composer.len != 0 ||
       g_st.outbox.len != 0 || g_st.voice_auto_translate || g_st.draft_tr_open ||
       !mobile_dictation::begin(g_dictation, g_st, g_net.auth_seq, ws_client::mono_ms()) {
        ios_mark(-1, "failed_dictation_start");
        return;
    }
    if !async_net::request_recording_asr(g_net, g_st.voice_serial, path[..],
                                       mobile_host::audio_decode_ptr(), mobile_host::asset_reader_ptr()) {
        ios_mark(-1, "failed_recording_dispatch");
        return;
    }
    ios_mark(13, "transcribing_on_device");
}

fn ios_check_dictation() {
    if g_st.voice_phase == voice::PHASE_FINALIZING { return; }
    let path = str(g_ui.sandbox_dir[..], "/probe.m4a");
    let consumed = g_st.voice_phase == voice::PHASE_IDLE && !g_dictation.editor.active &&
                   g_st.voice_serial > 0 && g_st.voice_serial == g_dictation.sequence;
    let draft = g_st.session.active && g_st.active_target[..] == g_st.session.user_id[..] &&
                g_st.in_composer[..] == "欢迎大家来体验达摩院推出的语音识别模型。";
    let local_only = !g_st.voice_send_on_done && g_st.outbox.len == 0 && chat_state::draft_attachment_count(g_st) == 0;
    if !ios_dictation_ready(consumed, draft, local_only,
                            stat_kind(path[..], false) == 0, stat_kind(str(path[..], ".wav"), false) == 0) {
        ios_mark(-1, if !draft { "failed_transcript" } else { "failed_dictation_cleanup" });
        return;
    }
    ios_mark(12, "passed_dictation");
}

fn ios_start() {
    // The launch harness supplies a fresh, simulator-only local profile.
    var phase: u8[>..] = [];
    let dir = g_ui.sandbox_dir[..];
    assert(mobile_host::is_ios_host() && mobile_host::wallet_platform() == "ios");
    assert(find(dir,"/kchat-ios-wallet-") >= 0 && ends_with(dir, "/Documents"));
    assert(read_file(str(dir,"/probe.case"), phase));
    assert(phase[..] == "create" || phase[..] == "recover" || phase[..] == "unlock" || phase[..] == "import");
    g_ios_case.append(phase[..]);
    var prefs = preferences::Desktop { .. };
    assert(preferences::load(dir, prefs));
    assert(starts_with(prefs.server_url[..], "http://127.0.0.1:") && !starts_with(prefs.server_url[..], "http://127.0.0.1:9000"));
    var prior = preferences::SavedSession { .. };
    let restoring = preferences::load_session(dir, prior);
    assert(restoring == (phase[..] == "recover"));
    assert(!restoring || prior.server_url[..] == prefs.server_url[..]);
    ios_mark(0, "started");
}

fn ios_button(action: i32, field: i32 = -1, touch: bool = true) -> bool {
    for i in g_fb.hits.len {
        let zone = g_fb.hits[i];
        if zone.action != action || (field >= 0 && zone.arg_i != field) { continue; }
        let x = zone.x + zone.w / 2;
        let y = zone.y + zone.h / 2;
        if x < 0 || y < 0 || x >= g_ui.w || y >= g_ui.h { continue; }
        var hit = mobile_kmob::HitZone { .. };
        if !mobile_kmob::hit_test(g_fb, x, y, hit) || hit.action != action || hit.arg_i != zone.arg_i { continue; }
        if touch {
            let _ = kact_mobile_touch(0, x, y, 1);
            let _ = kact_mobile_touch(2, x, y, 1);
        }
        return true;
    }
    return false;
}

fn ios_enter_password(field: i32, wrong: bool) -> bool {
    var password: u8[>..] = [];
    defer secure_zero(password[..]);
    if !read_file(str(g_ui.sandbox_dir[..], "/probe.password"), password) || password.len != 32 { return false; }
    if wrong { password.push('!'); }
    if !ios_button(mobile_theme::ACT_FOCUS_FIELD, field) || g_ui.focused_field != field ||
       kmobile_ime_event(16, 0, 0) != 1 { return false; }
    return kmobile_ime_event(1, ffi::slice_ptr(password[..]), password.len as! i32) == password.len;
}

fn ios_login() {
    if g_ios_case[..] == "recover" {
        if g_net.restore_seq == 0 { ios_mark(-1, "failed_restore_dispatch"); return; }
        ios_mark(6, "restoring_saved_session");
        return;
    }
    if !ios_button(mobile_theme::ACT_LOGIN_WALLET, -1, false) { return; }
    if g_ios_case[..] == "import" {
        if !ios_button(mobile_theme::ACT_WALLET_IMPORT, -1, false) { ios_mark(-1, "failed_import_control"); return; }
        // UIDocumentPicker is system UI. Deliver the same path callback from
        // the test sandbox, keeping the real parser and async import worker.
        let path = str(g_ui.sandbox_dir[..], "/probe.kcb");
        g_ui.wallet_backup_req = g_ui.next_media_req_id;
        g_ui.wallet_backup_pick = true;
        if kmobile_media_result(g_ui.wallet_backup_req, 1, ffi::slice_ptr(path[..]), path.len as! i32) != 1 ||
           g_ui.wallet_backup.len != 148 || !g_st.device_form { ios_mark(-1, "failed_picker_result"); return; }
        ios_mark(1, "import_callback");
        return;
    }
    if !ios_button(mobile_theme::ACT_LOGIN_WALLET) || !g_st.device_form ||
       (g_ios_case[..] == "create") != g_st.device_setup { ios_mark(-1, "failed_wallet_form"); return; }
    ios_mark(5, "wallet_form");
}

fn ios_check_connection() {
    if g_st.auth_error.len > 0 { ios_mark(-1, "failed_auth"); return; }
    if !g_st.session.active || !g_st.ws_connected || !g_wsc.connected { return; }
    let dir = g_ui.sandbox_dir[..];
    let origin = g_st.in_server[..];
    var saved = preferences::SavedSession { .. };
    if !preferences::load_session(dir, saved) || saved.user_id[..] != g_st.session.user_id[..] ||
       saved.wallet_address.len != 42 || saved.wallet_address[..] != g_st.session.wallet_address[..] ||
       saved.server_url[..] != origin || g_st.demo ||
       !device_vault::exists(dir, origin, "100001", "ios") || device_vault::exists(dir, origin, "100001", "android") {
        ios_mark(-1, "failed_persisted_identity");
        return;
    }
    if g_ios_case[..] == "recover" && (g_net.restore_seq == 0 || g_net.auth_seq != 0 || g_recovery.active) {
        ios_mark(-1, "failed_cold_restore");
        return;
    }
    if g_ios_case[..] == "create" {
        var path: u8[>..] = [];
        var backup: u8[>..] = [];
        if !device_vault::export_backup(dir, origin, "100001", mobile_host::wallet_platform(), path) ||
           !device_vault::read_backup(path[..], backup) || backup.len != 148 ||
           !write_file_atomic(str(dir, "/probe.kcb"), backup[..]) {
            ios_mark(-1, "failed_encrypted_export");
            return;
        }
    }
    if !ios_button(mobile_theme::ACT_TAB_BASE + mobile_nav::TAB_ME) { return; }
    ios_mark(7, "connected");
}

fn ios_wallet_step() {
    if g_ios_step < 0 || g_ios_step == 12 || g_in_bg { return; }
    let now = ws_client::mono_ms();
    if now < g_ios_next_ms { return; }
    g_ios_next_ms = now + 300;
    let dir = g_ui.sandbox_dir[..];
    let installed = device_vault::exists(dir, g_st.in_server[..], "100001", "ios");
    if g_ios_step == 0 { ios_login(); return; }
    if g_ios_step == 1 || g_ios_step == 3 {
        if !ios_enter_password(mobile_theme::MFLD_WALLET, g_ios_step == 1) ||
           !ios_button(mobile_theme::ACT_LOGIN_WALLET) || g_ui.wallet_import_seq <= 0 {
            ios_mark(-1, "failed_import_submit"); return;
        }
        if g_ios_step == 1 { ios_mark(2, "checking_invalid_password"); }
        else { ios_mark(4, "checking_valid_password"); }
        return;
    }
    if g_ios_step == 2 {
        if g_ui.wallet_import_seq != 0 { return; }
        if !ios_import_rejected(g_st.wallet_pending, g_st.auth_error.len > 0, installed, g_st.session.active) {
            ios_mark(-1, "failed_invalid_password_guard"); return;
        }
        ios_mark(3, "invalid_password_rejected");
        return;
    }
    if g_ios_step == 4 {
        if g_ui.wallet_import_seq != 0 { return; }
        if !installed || g_ui.wallet_backup.len != 0 || g_st.auth_error.len > 0 || g_st.session.active {
            ios_mark(-1, "failed_import"); return;
        }
        ios_mark(5, "encrypted_backup_imported");
        return;
    }
    if g_ios_step == 5 {
        if !ios_enter_password(mobile_theme::MFLD_WALLET, false) ||
           (g_st.device_setup && !ios_enter_password(mobile_theme::MFLD_CONFIRM, false)) {
            ios_mark(-1, "failed_password_entry"); return;
        }
        if !ios_button(mobile_theme::ACT_LOGIN_WALLET) || !g_st.wallet_pending {
            ios_mark(-1, "failed_signin_submit"); return;
        }
        ios_mark(6, "signing_in");
        return;
    }
    if g_ios_step == 6 { ios_check_connection(); return; }
    if g_ios_step == 7 {
        if g_ui.tab != mobile_nav::TAB_ME || !ios_button(mobile_theme::ACT_OPEN_SESSIONS) { return; }
        ios_mark(8, "checking_device_list");
        return;
    }
    if g_ios_step == 8 {
        if g_ui.devices.failed { ios_mark(-1, "failed_device_request"); return; }
        if !mobile_devices::ready(g_ui.devices, g_st) { return; }
        let index = mobile_devices::current_index(g_st.sessions[..]);
        if index < 0 { ios_mark(-1, "failed_current_device"); return; }
        let item = g_st.sessions[index];
        if !ios_session_matches(item.is_current, item.platform[..] == "ios",
            item.device_id[..] == g_st.device_id[..], item.label[..] == "KChat iOS") {
            ios_mark(-1, "failed_platform"); return;
        }
        if g_ios_case[..] == "create" { ios_begin_dictation(); return; }
        let _ = kmobile_back_pressed();
        ios_mark(9, "ios_current_device");
        return;
    }
    if g_ios_step == 9 {
        if !ios_button(mobile_theme::ACT_LOGOUT) { return; }
        ios_mark(10, "confirm_signout");
        return;
    }
    if g_ios_step == 10 {
        if !ios_button(mobile_theme::ACT_CONFIRM) { return; }
        ios_mark(11, "signing_out");
        return;
    }
    if g_ios_step == 11 {
        var saved = preferences::SavedSession { .. };
        if g_st.session.active || preferences::load_session(dir, saved) || !installed {
            ios_mark(-1, "failed_signout"); return;
        }
        ios_mark(12, "passed");
    }
    if g_ios_step == 13 { ios_check_dictation(); }
}
