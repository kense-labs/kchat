// Row projection shared by history, search, sync and conversation previews.
// All joins are keyed by the workspace plus a unique ID. LEFT JOIN preserves
// messages after a profile is removed. No mutable state survives a request.
namespace message_page;

import std;
import kboot_orm;
import server.domain.json_codec;
import server.domain.protocol;
import server.domain.types;
import server.infrastructure.chat_repo;

// The first 14 positions are shared with previews. Unlike history, previews
// have always used the stored is_read bit, not a per-member receipt.
const MESSAGE = "m.sender_id,m.target_id,m.channel_type,m.msg_type,m.msg_id,m.msg_seq,m.msg_content,m.msg_time,m.flags,m.client_uid,";
const VIEWER_READ = "CASE WHEN m.channel_type=2 AND m.sender_id!=? THEN CASE WHEN EXISTS (SELECT 1 FROM user_msg_reads r WHERE r.app_key=m.app_key AND r.msg_id=m.msg_id AND r.user_id=?) THEN 1 ELSE 0 END ELSE m.is_read END AS viewer_read,";
const COUNTS = "m.member_count,m.read_count,m.updated_time,";
const SENDER = "COALESCE(NULLIF(gm_name.display_name,''),su.nickname,m.sender_id),su.user_portrait,su.updated_time,su.user_type,";
const PEER = "COALESCE(tu.nickname,m.target_id),tu.user_portrait,tu.updated_time,tu.user_type,";
const GROUP = "COALESCE(tg.group_name,m.target_id),tg.group_portrait,tg.is_mute,tg.updated_time,(SELECT COUNT(1) FROM group_members gc WHERE gc.app_key=tg.app_key AND gc.group_id=tg.group_id)";
const SENDER_JOIN = " LEFT JOIN users su ON su.app_key=m.app_key AND su.user_id=m.sender_id LEFT JOIN group_members gm_name ON m.channel_type=2 AND gm_name.app_key=m.app_key AND gm_name.group_id=m.target_id AND gm_name.member_id=m.sender_id";
const TARGET_JOIN = " LEFT JOIN users tu ON m.channel_type!=2 AND tu.app_key=m.app_key AND tu.user_id=m.target_id LEFT JOIN groups tg ON m.channel_type=2 AND tg.app_key=m.app_key AND tg.group_id=m.target_id";

// Apply membership, hiding, cursors and LIMIT before looking up profiles.
// A page of 100 messages in one group needs one live member count. Group
// sizes are deduplicated within this statement, never cached across requests.
fn query(scope: const u8[:], order: const u8[:], sync: bool, direct: bool) -> u8[>..] {
    let limit = if sync { " LIMIT 100" } else { " LIMIT ?" };
    if direct {
        return str("SELECT ",MESSAGE,VIEWER_READ,COUNTS,
            "COALESCE(su.nickname,m.sender_id),su.user_portrait,su.updated_time,su.user_type,",PEER,
            "NULL,NULL,NULL,NULL,NULL FROM messages m ",
            "LEFT JOIN users su ON su.app_key=m.app_key AND su.user_id=m.sender_id ",
            "LEFT JOIN users tu ON tu.app_key=m.app_key AND tu.user_id=m.target_id ",
            "WHERE m.app_key=? AND ",scope,order,limit);
    }
    return str("WITH page AS (SELECT m.app_key,m.id,",MESSAGE,VIEWER_READ,
        "m.member_count,m.read_count,m.updated_time FROM messages m WHERE m.app_key=? AND ",scope,order,limit,"), sizes AS (SELECT ids.app_key,ids.target_id,COUNT(1) AS members FROM ",
        "(SELECT DISTINCT app_key,target_id FROM page WHERE channel_type=2) ids ",
        "JOIN group_members gm ON gm.app_key=ids.app_key AND gm.group_id=ids.target_id GROUP BY ids.app_key,ids.target_id) ",
        "SELECT ",MESSAGE,"m.viewer_read,",COUNTS,SENDER,PEER,
        "COALESCE(tg.group_name,m.target_id),tg.group_portrait,tg.is_mute,tg.updated_time,sz.members ",
        "FROM page m",SENDER_JOIN,TARGET_JOIN,
        " LEFT JOIN sizes sz ON sz.app_key=tg.app_key AND sz.target_id=tg.group_id",order);
}

fn page_limit(count: i32) -> i64
    ensures bounded: result >= 1 && result <= 100
    ensures valid_count: count < 1 || count > 100 || result == count
    ensures default_count: (count >= 1 && count <= 100) || result == 20
{
    return if count > 0 && count <= 100 { count } else { 20 };
}

fn conversation_limit(count: i32) -> i64
    ensures bounded: result >= 1 && result <= 200
    ensures valid_count: count < 1 || count > 200 || result == count
    ensures default_count: (count >= 1 && count <= 200) || result == 50
{
    return if count > 0 && count <= 200 { count } else { 50 };
}

fn sender_is_peer(channel: i32, own: bool) -> bool
    ensures incoming_only: !result || (!own && channel != 2)
    ensures incoming_direct: own || channel == 2 || result
{
    return channel != 2 && !own;
}

fn advance(previous: i64, sent: i64, updated: i64, sync: bool) -> i64
    ensures monotone: result >= previous && result >= sent
    ensures update_visible: !sync || result >= updated
    ensures exact_source: result == previous || result == sent || (sync && result == updated)
{
    let latest = if sync && updated > sent { updated } else { sent };
    return if latest > previous { latest } else { previous };
}

// Reuse mutable storage across rows, including variable-length Protobuf fields.
root struct Encoder {
    sid: u8[>..] = [],
    tid: u8[>..] = [],
    mid: u8[>..] = [],
    kind: u8[>..] = [],
    content: u8[>..] = [],
    client: u8[>..] = [],
    name: u8[>..] = [],
    portrait: u8[>..] = [],
    sender_pb: u8[>..] = [],
    peer_pb: u8[>..] = [],
    group_pb: u8[>..] = [],
    message_pb: u8[>..] = [],
}

fn user_info(st: u64, first: i32, id: const u8[:], name: u8[>..]&, portrait: u8[>..]&, out: u8[>..]&) {
    chat_repo::col_str(st,first,name);
    chat_repo::col_str(st,first+1,portrait);
    protocol::encode_user_info_pb(id,name[..],portrait[..],kboot_orm::sqlite_col_int(st,first+2),
        kboot_orm::sqlite_col_int(st,first+3) as! i32,out);
}

fn group_info(st: u64, first: i32, id: const u8[:], name: u8[>..]&, portrait: u8[>..]&, out: u8[>..]&) {
    chat_repo::col_str(st,first,name);
    chat_repo::col_str(st,first+1,portrait);
    protocol::encode_group_info_pb(id,name[..],portrait[..],kboot_orm::sqlite_col_int(st,first+2) as! i32,
        kboot_orm::sqlite_col_int(st,first+3),kboot_orm::sqlite_col_int(st,first+4) as! i32,out);
}

fn encode(st: u64, viewer: const u8[:], e: Encoder&) {
    chat_repo::col_str(st,0,e.sid);
    chat_repo::col_str(st,1,e.tid);
    let channel = kboot_orm::sqlite_col_int(st,2) as! i32;
    chat_repo::col_str(st,3,e.kind);
    chat_repo::col_str(st,4,e.mid);
    let seq = kboot_orm::sqlite_col_int(st,5);
    chat_repo::col_str(st,6,e.content);
    chat_repo::col_str(st,9,e.client);
    user_info(st,14,e.sid[..],e.name,e.portrait,e.sender_pb);
    e.peer_pb.clear();
    e.group_pb.clear();
    let own = viewer == e.sid[..];
    let incoming_direct = sender_is_peer(channel,own);
    if channel == 2 { group_info(st,22,e.tid[..],e.name,e.portrait,e.group_pb); }
    else if own { user_info(st,18,e.tid[..],e.name,e.portrait,e.peer_pb); }
    // Incoming direct messages already carry the peer's profile as sender.
    let peer = if incoming_direct { e.sender_pb[..] } else { e.peer_pb[..] };
    let target = if incoming_direct { e.sid[..] } else { e.tid[..] };
    protocol::encode_down_msg_pb(target,channel,e.kind[..],e.sid[..],e.mid[..],seq,e.content[..],
        kboot_orm::sqlite_col_int(st,7),kboot_orm::sqlite_col_int(st,8) as! i32,own,e.client[..],
        kboot_orm::sqlite_col_int(st,10) != 0,kboot_orm::sqlite_col_int(st,11) as! i32,
        kboot_orm::sqlite_col_int(st,12) as! i32,seq,e.sender_pb[..],peer,e.group_pb[..],e.message_pb);
}

fn render(st: u64, viewer: const u8[:], start: i64, limit: i64, sync: bool, out: u8[>..]&) -> bool {
    var encoder = Encoder { .. };
    var count: i64 = 0;
    var cursor = start;
    while true {
        let step = kboot_orm::sqlite_step(st);
        if step == kboot_orm::SQLITE_DONE { break; }
        if step != kboot_orm::SQLITE_ROW { out.clear(); return false; }
        encode(st,viewer,encoder);
        cursor = advance(cursor,kboot_orm::sqlite_col_int(st,7),kboot_orm::sqlite_col_int(st,13),sync);
        protocol::put_bytes(out,1,encoder.message_pb[..]);
        count += 1;
    }
    protocol::put_i64(out,2,cursor);
    protocol::put_bool(out,3,count < limit);
    return true;
}

// Keep all preview visibility predicates in the LEFT JOIN. A hidden or cleared
// latest message must disappear without dropping its conversation. The target
// of the conversation remains independent of the sender of its latest message.
fn conversations(scope: const u8[:]) -> u8[>..] {
    return str("SELECT ",MESSAGE,"m.is_read,",COUNTS,SENDER,PEER,GROUP,
        ",c.target_id,c.channel_type,c.sort_time,c.unread_count,c.latest_read_index,c.latest_unread_index,",
        "c.is_top,c.top_updated_time,c.undisturb_type,c.is_delete,c.unread_tag,c.sub_channel,c.mention_type,",
        "COALESCE(cu.nickname,c.target_id),cu.user_portrait,cu.updated_time,cu.user_type,",
        "COALESCE(cg.group_name,c.target_id),cg.group_portrait,cg.is_mute,cg.updated_time,",
        "(SELECT COUNT(1) FROM group_members members WHERE members.app_key=cg.app_key AND members.group_id=cg.group_id) ",
        "FROM conversations c LEFT JOIN messages m ON m.app_key=c.app_key AND m.msg_id=c.latest_msg_id AND c.latest_msg_id!='' AND m.is_delete=0 ",
        "AND ((m.channel_type!=2 AND (m.sender_id=c.user_id OR m.target_id=c.user_id)) ",
        "OR (m.channel_type=2 AND EXISTS (SELECT 1 FROM group_members g WHERE g.app_key=m.app_key AND g.group_id=m.target_id AND g.member_id=c.user_id))) ",
        "AND NOT EXISTS (SELECT 1 FROM hidden_messages h WHERE h.app_key=m.app_key AND h.user_id=c.user_id AND h.msg_id=m.msg_id) ",
        "AND NOT EXISTS (SELECT 1 FROM history_clears h WHERE h.app_key=m.app_key AND h.user_id=c.user_id AND h.conver_id=m.conver_id AND h.channel_type=m.channel_type AND h.through_seq>=m.msg_seq)",
        SENDER_JOIN,TARGET_JOIN,
        " LEFT JOIN users cu ON c.channel_type!=2 AND cu.app_key=c.app_key AND cu.user_id=c.target_id",
        " LEFT JOIN groups cg ON c.channel_type=2 AND cg.app_key=c.app_key AND cg.group_id=c.target_id",
        " WHERE c.app_key=? AND c.user_id=? AND ",scope);
}

fn render_conversations(st: u64, viewer: const u8[:], limit: i64, out: u8[>..]&) {
    var e = Encoder { .. };
    var count: i64 = 0;
    var target: u8[>..] = [];
    var sub: u8[>..] = [];
    var profile: u8[>..] = [];
    var conversation: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        chat_repo::col_str(st,4,e.mid);
        if e.mid.len > 0 { encode(st,viewer,e); }
        else { e.message_pb.clear(); }
        chat_repo::col_str(st,27,target);
        let channel = kboot_orm::sqlite_col_int(st,28) as! i32;
        chat_repo::col_str(st,38,sub);
        if channel == 2 { group_info(st,44,target[..],e.name,e.portrait,profile); }
        else { user_info(st,40,target[..],e.name,e.portrait,profile); }
        protocol::encode_conversation_pb(viewer,target[..],channel,
            kboot_orm::sqlite_col_int(st,29),kboot_orm::sqlite_col_int(st,30),e.message_pb[..],
            kboot_orm::sqlite_col_int(st,31),kboot_orm::sqlite_col_int(st,32),
            kboot_orm::sqlite_col_int(st,33) as! i32,kboot_orm::sqlite_col_int(st,34),
            kboot_orm::sqlite_col_int(st,35) as! i32,kboot_orm::sqlite_col_int(st,36) as! i32,
            kboot_orm::sqlite_col_int(st,37) as! i32,sub[..],kboot_orm::sqlite_col_int(st,39) as! i32,
            profile[..],conversation);
        protocol::put_bytes(out,1,conversation[..]);
        count += 1;
    }
    protocol::put_bool(out,2,count < limit);
}

fn query_conversations_json(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                            count: i32, out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let lim = conversation_limit(count);
    let sql = conversations("c.is_delete=0 ORDER BY c.is_top DESC,c.sort_time DESC LIMIT ?");
    let st, err = kboot_orm::db_prepare(db, sql[..]);
    if !err.is_ok() {
        out.append("]}");
        return;
    }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 3, lim);
    var first = true;
    var target: u8[>..] = [];
    var name: u8[>..] = [];
    var avatar: u8[>..] = [];
    var mtype: u8[>..] = [];
    var mcontent: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        if !first { out.push(','); }
        first = false;
        chat_repo::col_str(st, 27, target);
        let ch = kboot_orm::sqlite_col_int(st, 28) as! i32;
        if ch == 2 {
            chat_repo::col_str(st, 44, name);
            chat_repo::col_str(st, 45, avatar);
        } else {
            chat_repo::col_str(st, 40, name);
            chat_repo::col_str(st, 41, avatar);
        }
        chat_repo::col_str(st, 3, mtype);
        chat_repo::col_str(st, 6, mcontent);
        out.push('{');
        json_codec::jb_str(out, "target_id", target[..], false);
        json_codec::jb_i64(out, "channel_type", ch, true);
        json_codec::jb_str(out, "name", name[..], true);
        json_codec::jb_str(out, "avatar", avatar[..], true);
        json_codec::jb_i64(out, "sort_time", kboot_orm::sqlite_col_int(st, 29), true);
        json_codec::jb_i64(out, "unread_count", kboot_orm::sqlite_col_int(st, 30), true);
        json_codec::jb_bool(out, "is_top", kboot_orm::sqlite_col_int(st, 33) != 0, true);
        json_codec::jb_bool(out, "is_muted", kboot_orm::sqlite_col_int(st, 35) != 0, true);
        if ch == 2 {
            json_codec::jb_i64(out, "member_count", kboot_orm::sqlite_col_int(st, 48), true);
        }
        json_codec::jb_str(out, "latest_msg_type", mtype[..], true);
        json_codec::jb_str(out, "latest_msg_content", mcontent[..], true);
        out.push('}');
    }
    out.append("]}");
}

fn query_messages_json(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                       target_id: const u8[:], ch_type: i32, count: i32, out: u8[>..]&, before_seq: i64 = 0) {
    out.clear();
    out.append("{\"items\":[");
    let lim = page_limit(count);
    var conver_id: u8[>..] = [];
    types::make_conver_id(user_id, target_id, ch_type, conver_id);
    let visible = " AND m.is_delete=0 AND m.msg_seq > COALESCE((SELECT through_seq FROM history_clears h WHERE h.app_key=m.app_key AND h.user_id=? AND h.conver_id=m.conver_id AND h.channel_type=m.channel_type),0) AND NOT EXISTS (SELECT 1 FROM hidden_messages h WHERE h.app_key=m.app_key AND h.user_id=? AND h.msg_id=m.msg_id)";
    let seq_cond = if before_seq > 0 { " AND m.msg_seq < ?" } else { "" };
    let scope = str("m.conver_id=? AND m.channel_type=?", visible, seq_cond);
    let sql = query(scope[..], " ORDER BY m.msg_seq DESC", false, ch_type != 2);
    let st, err = kboot_orm::db_prepare(db, sql[..]);
    if !err.is_ok() {
        out.append("]}");
        return;
    }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 4, conver_id[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 5, ch_type);
    let _ = kboot_orm::sqlite_bind_text(st, 6, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 7, user_id);
    if before_seq > 0 {
        let _ = kboot_orm::sqlite_bind_int(st, 8, before_seq);
        let _ = kboot_orm::sqlite_bind_int(st, 9, lim);
    } else {
        let _ = kboot_orm::sqlite_bind_int(st, 8, lim);
    }
    var first = true;
    var sid: u8[>..] = [];
    var tid: u8[>..] = [];
    var mtype: u8[>..] = [];
    var mid: u8[>..] = [];
    var mcontent: u8[>..] = [];
    var sname: u8[>..] = [];
    var savatar: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        if !first { out.push(','); }
        first = false;
        chat_repo::col_str(st, 0, sid);
        chat_repo::col_str(st, 1, tid);
        chat_repo::col_str(st, 3, mtype);
        chat_repo::col_str(st, 4, mid);
        chat_repo::col_str(st, 6, mcontent);
        chat_repo::col_str(st, 14, sname);
        chat_repo::col_str(st, 15, savatar);
        out.push('{');
        json_codec::jb_str(out, "msg_id", mid[..], false);
        json_codec::jb_i64(out, "msg_seq", kboot_orm::sqlite_col_int(st, 5), true);
        json_codec::jb_str(out, "sender_id", sid[..], true);
        json_codec::jb_str(out, "sender_name", sname[..], true);
        json_codec::jb_str(out, "sender_avatar", savatar[..], true);
        json_codec::jb_str(out, "target_id", tid[..], true);
        json_codec::jb_i64(out, "channel_type", kboot_orm::sqlite_col_int(st, 2), true);
        json_codec::jb_str(out, "msg_type", mtype[..], true);
        json_codec::jb_str(out, "msg_content", mcontent[..], true);
        json_codec::jb_i64(out, "msg_time", kboot_orm::sqlite_col_int(st, 7), true);
        json_codec::jb_bool(out, "is_read", kboot_orm::sqlite_col_int(st, 10) != 0, true);
        json_codec::jb_i64(out, "member_count", kboot_orm::sqlite_col_int(st, 11), true);
        json_codec::jb_i64(out, "read_count", kboot_orm::sqlite_col_int(st, 12), true);
        json_codec::jb_bool(out, "is_own", sid[..] == user_id, true);
        out.push('}');
    }
    out.append("]}");
}
