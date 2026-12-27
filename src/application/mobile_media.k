namespace mobile_media;
import std;
import src.application.chat_state;

struct Selection {
    id: i32 = 0,
    owner: u8[..128] = "",
    target: u8[..128] = "",
    channel: i32 = 0,
    avatar: bool = false,
    group: bool = false,
    seq: i64 = 0,
}

fn portrait_allowed(same_account: bool, group: bool, own_page: bool, same_group: bool, role: i32) -> bool
    ensures personal: group || result == (same_account && own_page)
    ensures managed: !group || result == (same_account && same_group && (role == 1 || role == 2))
{
    if group { return same_account && same_group && role >= 1 && role <= 2; }
    return same_account && own_page;
}

fn portrait_reply(pending: i64, reply: i64, same_account: bool, same_target: bool, same_kind: bool) -> bool
    ensures exact: result == (pending > 0 && pending == reply && same_account && same_target && same_kind)
{
    return pending > 0 && pending == reply && same_account && same_target && same_kind;
}

fn accepts(pending: i32, reply: i32, same_account: bool, avatar: bool, same_chat: bool) -> bool
    ensures exact: result == (pending > 0 && pending == reply && same_account && (avatar || same_chat))
{
    return pending > 0 && pending == reply && same_account && (avatar || same_chat);
}

fn begin(st: const chat_state::KChatState&, id: i32, avatar: bool) -> Selection {
    return Selection { id: id, owner: st.session.user_id, target: st.active_target, channel: st.active_ch_type, avatar: avatar, .. };
}

fn valid(s: const Selection&, st: const chat_state::KChatState&, id: i32, in_chat: bool) -> bool {
    return accepts(s.id,id,st.session.active && s.owner.len > 0 && s.owner[..] == st.session.user_id[..],
        s.avatar,in_chat && st.has_active_conv && s.channel == st.active_ch_type && s.target[..] == st.active_target[..]);
}

fn selected(ordinal: i64, count: i64) -> i64
    ensures bounded: count <= 0 || (result >= 0 && result < count)
    ensures exact: (ordinal >= 0 && ordinal < count && result == ordinal) || ((ordinal < 0 || ordinal >= count) && result == 0)
{
    if ordinal >= 0 && ordinal < count { return ordinal; }
    return 0;
}

fn elapsed(start: i64, now: i64) -> i64
    ensures bounded: result >= 0 && result <= 60000
    ensures reset: (start >= 0 && now > start) || result == 0
    ensures exact: start < 0 || now <= start || now - start >= 60000 || result == now - start
    ensures cap: start < 0 || now <= start || now - start < 60000 || result == 60000
{
    if start < 0 || now <= start { return 0; }
    if now - start >= 60000 { return 60000; }
    return now - start;
}

fn usable(stopped: bool, current: bool, ms: i64) -> bool
    ensures exact: result == (stopped && current && ms >= 600 && ms <= 60000)
{
    return stopped && current && ms >= 600 && ms <= 60000;
}

fn send_immediately(online: bool, demo: bool, worker: bool) -> bool
    ensures exact: result == (online && !demo && worker)
{
    return online && !demo && worker;
}

fn can_record(st: const chat_state::KChatState&) -> bool {
    return st.session.active && st.has_active_conv && !st.has_editing && st.pending_edit.len == 0 &&
        !st.attachment_loading && !st.attachment_sending && st.attachment_name.len == 0 &&
        !st.async_att_dl_pending && !st.async_att_send_pending && !st.async_att_portrait_pending &&
        !st.choosing_avatar && !st.choosing_group_avatar && !chat_state::draft_attachment_busy(st) &&
        chat_state::draft_attachment_count(st) < 9;
}

// Only the new note enters the ACK queue. Leave the text and other files unsent.
fn stage_voice(st: chat_state::KChatState&, name: const u8[:], data: const u8[:], online: bool) -> bool {
    if !can_record(st) || data.len == 0 { return false; }
    chat_state::clear_attachment(st);
    chat_state::set128(st.attachment_name,name);
    st.attachment_bytes.append(data);
    if !chat_state::queue_attachment(st,send_immediately(online,st.demo,st.async_net_enabled)) { chat_state::clear_attachment(st); return false; }
    return true;
}
