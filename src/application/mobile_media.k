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

// Voice notes are immediate uploads. A late draft response must never use that path.
fn consume_voice(ids: i64[>..]&, seq: i64) -> bool {
    for i in ids.len {
        if ids[i] == seq {
            ids[i] = ids[ids.len-1];
            ids.pop();
            return true;
        }
    }
    return false;
}
