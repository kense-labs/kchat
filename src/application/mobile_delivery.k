namespace mobile_delivery;

import std;
import src.application.chat_state;
import src.domain.message;

struct Selection {
    generation: i64 = -1,
    owner: u8[..128] = "",
    target: u8[..128] = "",
    channel: i32 = 0,
    uid: u8[..128] = "",
    rejected: bool = false,
    can_restore: bool = false,
    preview: u8[..2048] = "",
}

fn actionable(outgoing: bool, pending: bool, identified: bool, recalled: bool, rejected: bool, uncertain: bool) -> bool
    ensures local_only: !result || (outgoing && pending && identified && !recalled)
    ensures states: result == (outgoing && pending && identified && !recalled && (rejected || uncertain))
{
    return outgoing && pending && identified && !recalled && (rejected || uncertain);
}

fn visible(m: const chat_state::ChatMessage&) -> bool {
    return actionable(m.is_send,m.msg_id.len == 0,m.client_uid.len > 0,m.is_recalled,m.rejected,m.uncertain);
}

fn select(st: const chat_state::KChatState&, i: i64, generation: i64) -> Selection {
    if i < 0 || i >= st.messages.len || !st.session.active { return Selection { .. }; }
    let m = st.messages[i];
    if !visible(m) || !chat_state::in_current_chat(st,m) || m.sender_id[..] != st.session.user_id[..] {
        return Selection { .. };
    }
    return Selection { generation: generation, owner: m.sender_id, target: m.conv_target, channel: m.channel_type,
        uid: m.client_uid, rejected: m.rejected,
        can_restore: m.rejected && m.msg_type[..] == message::MSG_TEXT && m.text.len > 0, preview: m.text, .. };
}

fn resolve(st: const chat_state::KChatState&, s: const Selection&, generation: i64) -> i64 {
    if s.uid.len == 0 || generation != s.generation || !st.session.active || s.owner[..] != st.session.user_id[..] ||
       !st.has_active_conv || s.channel != st.active_ch_type || s.target[..] != st.active_target[..] { return -1; }
    for i in st.messages.len {
        if st.messages[i].client_uid[..] != s.uid[..] { continue; }
        let m = st.messages[i];
        if visible(m) && chat_state::in_current_chat(st,m) && m.sender_id[..] == s.owner[..] &&
           m.rejected == s.rejected && m.text[..] == s.preview[..] { return i; }
    }
    return -1;
}

fn vacant(empty: bool, composing: bool, editing: bool, replying: bool, attachments: i64, translating: bool) -> bool
    requires valid_count: attachments >= 0
    ensures preserve: result == (empty && !composing && !editing && !replying && attachments == 0 && !translating)
{
    return empty && !composing && !editing && !replying && attachments == 0 && !translating;
}

fn restore(st: chat_state::KChatState&, s: const Selection&, generation: i64, composing: bool) -> bool {
    let i = resolve(st,s,generation);
    if i < 0 || !s.can_restore || !s.rejected || st.messages[i].msg_type[..] != message::MSG_TEXT { return false; }
    if !vacant(st.in_composer.len == 0,composing,st.has_editing || st.pending_edit.len > 0,st.has_reply,chat_state::draft_attachment_count(st),st.draft_tr_open) {
        chat_state::notify_toast(st,message::tr(st.zh,"Finish your current draft first","请先处理当前草稿"));
        return false;
    }
    chat_state::reset_cursor(st);
    st.in_composer = s.preview;
    st.drafts_dirty = true;
    return true;
}
