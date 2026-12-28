namespace mobile_members;
import std;
import src.application.chat_state;
import src.domain.message;
import src.infrastructure.async_net;

const MUTE: i32 = async_net::REQ_MEMBER_MUTE;
const UNMUTE: i32 = async_net::REQ_MEMBER_UNMUTE;
const PROMOTE: i32 = async_net::REQ_MEMBER_PROMOTE;
const DEMOTE: i32 = async_net::REQ_MEMBER_DEMOTE;
const TRANSFER: i32 = async_net::REQ_MEMBER_TRANSFER;
const REMOVE: i32 = async_net::REQ_MEMBER_REMOVE;

struct Selection {
    owner: u8[..128] = "",
    group: u8[..128] = "",
    uid: u8[..128] = "",
    name: u8[..128] = "",
    generation: i64 = 0,
    actor_role: i32 = -1,
    role: i32 = -1,
    muted: bool = false,
    kind: i32 = 0,
    seq: i64 = 0,
}

fn active_mute(flag: bool, until: i64, now: i64) -> bool
    ensures exact: result == (flag && (until == 0 || until > now))
{
    return flag && (until == 0 || now < until);
}

fn mute_deadline(now: i64) -> i64
    ensures positive: result > 0
    ensures negative: now >= 0 || result == 600000
    ensures normal: now < 0 || now > 9223372036854175807 || result == now + 600000
    ensures saturated: now <= 9223372036854175807 || result == 9223372036854775807
{
    if now < 0 { return 600000; }
    if now > 9223372036854175807 { return 9223372036854775807; }
    return now + 600000;
}

fn permitted(kind: i32, actor: i32, target: i32, is_self: bool, muted: bool) -> bool
    ensures rank: !result || (!is_self && actor > target && target >= 0 && actor <= 2)
    ensures known: !result || (kind >= MUTE && kind <= REMOVE)
    ensures mute: kind != MUTE || result == (!is_self && actor > target && target >= 0 && actor <= 2 && !muted)
    ensures unmute: kind != UNMUTE || result == (!is_self && actor > target && target >= 0 && actor <= 2 && muted)
    ensures promote: kind != PROMOTE || result == (!is_self && actor == 2 && target == 0)
    ensures demote: kind != DEMOTE || result == (!is_self && actor == 2 && target == 1)
    ensures transfer: kind != TRANSFER || result == (!is_self && actor == 2 && (target == 0 || target == 1))
    ensures remove: kind != REMOVE || result == (!is_self && actor > target && target >= 0 && actor <= 2)
{
    if is_self || target < 0 || actor <= target || actor > 2 { return false; }
    if kind == MUTE { return !muted; }
    if kind == UNMUTE { return muted; }
    if kind == REMOVE { return true; }
    if actor != 2 { return false; }
    if kind == PROMOTE { return target == 0; }
    if kind == DEMOTE { return target == 1; }
    return kind == TRANSFER;
}

fn accepts(seq: i64, reply: i64, context: bool, group: bool, uid: bool, kind: bool) -> bool
    ensures exact: result == (seq > 0 && seq == reply && context && group && uid && kind)
{
    return seq > 0 && seq == reply && context && group && uid && kind;
}

fn select(st: const chat_state::KChatState&, index: i64, generation: i64, now: i64) -> Selection {
    if !st.session.active || !st.has_active_conv || st.active_ch_type != 2 ||
        index < 0 || index >= st.group_members.len { return Selection { .. }; }
    let u = st.group_members[index];
    var pick = Selection { owner:st.session.user_id, group:st.active_target, uid:u.user_id, generation:generation,
        actor_role:st.group_role, role:u.role, muted:active_mute(u.is_mute,u.mute_until,now), .. };
    chat_state::set128(pick.name,chat_state::resolve_user_name(st,u.user_id[..],u.nickname[..],true));
    return pick;
}

fn current(p: const Selection&, st: const chat_state::KChatState&, generation: i64) -> bool {
    return st.session.active && st.has_active_conv && st.active_ch_type == 2 && p.generation == generation &&
        p.owner.len > 0 && p.owner[..] == st.session.user_id[..] && p.group.len > 0 &&
        p.group[..] == st.active_target[..] && p.uid.len > 0;
}

fn resolve(p: const Selection&, st: const chat_state::KChatState&, generation: i64, now: i64) -> i64 {
    if !current(p,st,generation) || p.actor_role != st.group_role { return -1; }
    for i in st.group_members.len {
        let u = st.group_members[i];
        if u.user_id[..] == p.uid[..] {
            if u.role != p.role || active_mute(u.is_mute,u.mute_until,now) != p.muted { return -1; }
            return i;
        }
    }
    return -1;
}

fn ready(p: const Selection&, st: const chat_state::KChatState&, generation: i64, now: i64) -> bool {
    return p.seq == 0 && permitted(p.kind,p.actor_role,p.role,p.uid[..] == p.owner[..],p.muted) &&
        resolve(p,st,generation,now) >= 0;
}

fn apply(p: const Selection&, st: chat_state::KChatState&, now: i64) {
    // A pushed membership update may have already replaced the snapshot.
    let i = resolve(p,st,p.generation,now);
    if !st.demo {
        st.async_group_sync_target = p.group;
        if p.kind == REMOVE || p.kind == TRANSFER { st.async_groups_pending = true; }
    }
    if i < 0 { return; }
    let gi = chat_state::group_index(st,p.group[..]);
    if p.kind == MUTE || p.kind == UNMUTE {
        st.group_members[i].is_mute = p.kind == MUTE;
        st.group_members[i].mute_until = if p.kind == MUTE { mute_deadline(now) } else { 0 };
    } else if p.kind == PROMOTE || p.kind == DEMOTE {
        st.group_members[i].role = if p.kind == PROMOTE { 1 } else { 0 };
    } else if p.kind == TRANSFER {
        st.group_role = 0;
        for j in st.group_members.len {
            if st.group_members[j].user_id[..] == p.owner[..] { st.group_members[j].role = 0; }
        }
        st.group_members[i].role = 2;
        if gi >= 0 { st.groups[gi].my_role = 0; st.groups[gi].owner_id = p.uid; }
    } else if p.kind == REMOVE {
        var j = i;
        while j+1 < st.group_members.len { st.group_members[j] = st.group_members[j+1]; j += 1; }
        st.group_members.pop();
        if gi >= 0 && st.groups[gi].member_count > 0 { st.groups[gi].member_count -= 1; }
        chat_state::sync_group_faces(st);
    }
}

fn receive(p: Selection&, st: chat_state::KChatState&, generation: i64, r: const async_net::NetResp&, now: i64) -> bool {
    if r.kind != async_net::RESP_MEMBER_CHANGE || !accepts(p.seq,r.seq,current(p,st,generation),
        p.group[..] == r.arg1[..],p.uid[..] == r.arg2[..],p.kind == r.int_a) { return false; }
    if r.ok { apply(p,st,now); }
    else {
        st.async_group_sync_target = p.group;
        chat_state::notify_toast(st,message::tr(st.zh,"Member update failed. Try again.","成员设置更新失败，请重试"));
    }
    p = Selection { .. };
    return true;
}
