// A voice note is a normal audio attachment. It never enters a dictation
// service. A held release can enqueue just this attachment.
namespace voice_note;

import std;
import src.domain.voice;
import src.application.chat_state;

const REQUEST_RECORD: i32 = 2;

fn may_capture(mac: bool, microphone: i32) -> bool
    ensures consent: result == (microphone == 1 || (!mac && microphone == 2))
    ensures mac_authorized: !mac || !result || microphone == 1
{
    return microphone == 1 || (!mac && microphone == 2);
}

fn valid_pcm(size_bytes: i64) -> bool
    ensures exact: result == (size_bytes >= 19200 && size_bytes <= 1920000 && size_bytes % 2 == 0)
{
    // 16 kHz mono PCM16, from 600 ms up to 60 s.
    return size_bytes >= 19200 && size_bytes <= 1920000 && size_bytes % 2 == 0;
}

fn can_record(st: const chat_state::KChatState&) -> bool {
    return st.session.active && st.has_active_conv && !st.has_editing && st.pending_edit.len == 0 &&
        !st.attachment_loading && !st.attachment_sending && st.attachment_name.len == 0 &&
        !st.async_att_dl_pending && !st.async_att_send_pending && !st.async_att_portrait_pending &&
        !st.choosing_avatar && !st.choosing_group_avatar && !chat_state::draft_attachment_busy(st) &&
        chat_state::draft_attachment_count(st) < 9;
}

fn stage(st: chat_state::KChatState&, name: const u8[:], data: const u8[:], send_now: bool) -> bool {
    if !can_record(st) || data.len == 0 { return false; }
    chat_state::clear_attachment(st);
    chat_state::set128(st.attachment_name,name);
    st.attachment_bytes.append(data);
    if !chat_state::queue_attachment(st,send_now) { chat_state::clear_attachment(st); return false; }
    return true;
}

fn available(st: const chat_state::KChatState&) -> bool {
    return st.window_focused && st.session.user_id.len > 0 && st.active_target.len > 0 &&
        chat_state::voice_destination_valid(st.session.active,st.nav,st.modal,st.finding,st.has_active_conv,true) &&
        !(st.active_ch_type == 2 && st.group_silent && st.group_role == 0) && can_record(st);
}

fn same_destination(owner: bool, target: bool, channel: bool, ready: bool) -> bool
    ensures exact: result == (owner && target && channel && ready)
    ensures no_other_chat: (owner && target && channel) || !result
{
    return owner && target && channel && ready;
}

fn current(st: const chat_state::KChatState&) -> bool {
    return same_destination(st.voice_note_owner.len > 0 && st.voice_note_owner[..] == st.session.user_id[..],
        st.voice_target[..] == st.active_target[..],st.voice_ch_type == st.active_ch_type,available(st));
}

fn request(st: chat_state::KChatState&) -> bool {
    if st.voice_action_req != 0 || st.voice_phase != voice::PHASE_IDLE || !available(st) { return false; }
    st.voice_note_owner = st.session.user_id;
    st.voice_target = st.active_target;
    st.voice_ch_type = st.active_ch_type;
    st.voice_action_req = REQUEST_RECORD;
    return true;
}

// A quick click toggles hands-free recording. A hold ends on release.
// A connection established mid-gesture must not turn a draft into a send.
fn quick_send(held_release: bool, online: bool, worker: bool, demo: bool) -> bool
    ensures exact: result == (held_release && online && worker && !demo)
    ensures deliberate: !result || held_release
{
    return held_release && online && worker && !demo;
}

fn will_send(st: const chat_state::KChatState&) -> bool {
    return quick_send(st.voice_note_quick_send && !st.voice_hold_mode,st.ws_connected,st.async_net_enabled,st.demo);
}

fn dictation_due(elapsed_ms: i64) -> bool
    ensures delay: result == (elapsed_ms >= 450)
{
    return elapsed_ms >= 450;
}

fn discard_zone(rise_dp: i64) -> bool
    ensures threshold: result == (rise_dp >= 32)
{
    return rise_dp >= 32;
}

fn release_action(elapsed_ms: i64, discard: bool, ready: bool) -> i32
    ensures cancel: !discard && elapsed_ms >= 0 || result == 4
    ensures click: discard || elapsed_ms < 0 || elapsed_ms >= 300 || result == 0
    ensures finish: result != 3 || (ready && elapsed_ms >= 300 && !discard)
    ensures hold: !ready || discard || elapsed_ms < 300 || result == 3
    ensures opening: ready || elapsed_ms < 300 || result == 4
{
    if discard || elapsed_ms < 0 { return 4; }
    if elapsed_ms < 300 { return 0; }
    return if ready { 3 } else { 4 };
}

fn press(st: chat_state::KChatState&) -> bool {
    if !request(st) { return false; }
    st.voice_note_quick_send = quick_send(true,st.ws_connected,st.async_net_enabled,st.demo);
    st.voice_hold_mode = true;
    st.voice_discard = false;
    return true;
}

fn drag(st: chat_state::KChatState&, rise_dp: i64) -> bool {
    if !st.voice_hold_mode || st.voice_note_owner.len == 0 { return false; }
    let discard = discard_zone(rise_dp);
    if discard == st.voice_discard { return false; }
    st.voice_discard = discard;
    return true;
}

fn release(st: chat_state::KChatState&, elapsed_ms: i64, rise_dp: i64) {
    if !st.voice_hold_mode || st.voice_note_owner.len == 0 { return; }
    let ready = st.voice_phase == voice::PHASE_LISTENING || st.voice_phase == voice::PHASE_STARTING;
    let action = release_action(elapsed_ms,discard_zone(rise_dp) || !current(st),ready);
    st.voice_note_quick_send = st.voice_note_quick_send && action == 3;
    st.voice_hold_mode = false;
    st.voice_discard = false;
    if action != 0 { st.voice_action_req = action; }
    if action == 4 { chat_state::cancel_voice_state(st); }
}

fn finish(st: chat_state::KChatState&, pcm: const u8[:], now_ms: i64) -> bool {
    if st.voice_discard || !current(st) || !valid_pcm(pcm.len) ||
       (st.voice_phase != voice::PHASE_STARTING && st.voice_phase != voice::PHASE_LISTENING) { return false; }
    var wav: u8[>..] = [];
    voice::encode_wav(pcm,voice::SAMPLE_RATE,wav);
    let name = str("kchat_voice_",now_ms,".wav");
    let added = stage(st,name[..],wav[..],will_send(st));
    chat_state::cancel_voice_state(st);
    return added;
}
