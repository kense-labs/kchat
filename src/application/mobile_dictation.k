namespace mobile_dictation;

import std;
import src.application.chat_state;
import src.application.mobile_editor;
import src.domain.voice;

struct Pending {
    sequence: i32 = 0,
    editor: mobile_editor::Session = mobile_editor::Session { .. },
    original: u8[..2048] = "",
    cursor: i64 = -1,
    anchor: i64 = -1,
}

fn deliver(active: bool, foreground_chat: bool, same_draft: bool, same_selection: bool, composing: bool) -> bool
    ensures exact: result == (active && foreground_chat && same_draft && same_selection && !composing)
    ensures no_overwrite: !(composing || !same_selection || !same_draft) || !result
{
    return active && foreground_chat && same_draft && same_selection && !composing;
}

fn cancel(p: Pending&, st: chat_state::KChatState&) {
    p = Pending { sequence:p.sequence, .. };
    chat_state::cancel_voice_state(st);
}

fn begin(p: Pending&, st: chat_state::KChatState&, generation: i64, now: i64) -> bool {
    cancel(p,st);
    var preview: u8[..256] = "";
    if mobile_editor::begin(p.editor,st,generation,preview,st.in_composer[..]) <= 0 { return false; }
    p.sequence = mobile_editor::next_serial(p.sequence);
    p.original = st.in_composer;
    p.cursor = st.draft_cursor;
    p.anchor = st.draft_anchor;
    st.voice_serial = p.sequence;
    st.voice_phase = voice::PHASE_FINALIZING;
    st.voice_target = st.active_target;
    st.voice_ch_type = st.active_ch_type;
    st.voice_finalizing_ms = now;
    return true;
}

fn finish(p: Pending&, st: chat_state::KChatState&, generation: i64, serial: i64, spoken: const u8[:],
          foreground_chat: bool, composing: bool, now: i64) -> bool {
    if !voice::pending_transcript(serial,st.voice_serial,st.voice_phase) { return false; }
    if !deliver(mobile_editor::current(p.editor,st,generation),foreground_chat,p.original[..] == st.in_composer[..],
                p.cursor == st.draft_cursor && p.anchor == st.draft_anchor,composing) ||
       voice::recognition_expired(st.voice_finalizing_ms,now) {
        cancel(p,st);
        return false;
    }
    p = Pending { sequence:p.sequence, .. };
    return chat_state::apply_voice_transcript(st,serial,spoken);
}
