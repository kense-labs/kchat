namespace push_outbox;

import std;
import kboot_orm;
import server.domain.push_delivery;

root struct Claim {
    id: i64 = 0,
    attempt: i32 = 0,
    app: u8[>..] = [],
    user: u8[>..] = [],
    sid: u8[>..] = [],
    registration: u8[>..] = [],
}

// Runs in the message transaction, after recipient conversations have been
// updated. A single INSERT covers every eligible device, including groups.
// Neither the token nor the message body is copied into the outbox.
fn enqueue(db: const kboot_orm::Db&, app: const u8[:], msg: const u8[:], now: i64) -> bool {
    let st,e = kboot_orm::db_prepare(db,str(
        "INSERT INTO push_outbox(app_key,user_id,session_id,registration_id,msg_id,next_attempt_ms,updated_time) ",
        "SELECT p.app_key,p.user_id,p.device_id,p.registration_id,m.msg_id,?,? FROM messages m ",
        "JOIN conversations c ON c.app_key=m.app_key AND c.latest_msg_id=m.msg_id AND c.channel_type=m.channel_type AND c.sub_channel=m.sub_channel ",
        "AND c.target_id=CASE WHEN m.channel_type=1 THEN m.sender_id ELSE m.target_id END ",
        "JOIN push_tokens p ON p.app_key=c.app_key AND p.user_id=c.user_id ",
        "JOIN user_sessions s ON s.app_key=p.app_key AND s.user_id=p.user_id AND s.session_id=p.device_id ",
        "WHERE m.app_key=? AND m.msg_id=? AND m.channel_type IN (1,2) AND p.user_id<>m.sender_id ",
        "AND (m.channel_type=2 OR m.target_id=p.user_id) AND c.undisturb_type=0 AND c.is_delete=0 ",
        "AND s.revoked=0 AND s.expires_time>? AND p.push_switch=1 AND p.push_channel='fcm' AND p.registration_id<>'' ",
        "ON CONFLICT(app_key,msg_id,session_id) DO NOTHING"));
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    return kboot_orm::sqlite_bind_int(st,1,now) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,2,now) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,3,app) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,4,msg) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,5,now) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn due_ids(db: const kboot_orm::Db&, now: i64, ids: i64[>..]&) {
    ids.clear();
    let st,e = kboot_orm::db_prepare(db,
        "SELECT id FROM push_outbox WHERE status IN (0,1) AND next_attempt_ms<=? ORDER BY next_attempt_ms,id LIMIT 4");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_int(st,1,now) != kboot_orm::SQLITE_OK { return; }
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        ids.push(kboot_orm::sqlite_col_int(st,0));
    }
}

// Count each claim, including a crashed worker. The attempt number fences
// completion by an older worker after an expired 30-second lease is reclaimed.
fn claim(db: const kboot_orm::Db&, id: i64, now: i64, out: Claim&) -> bool {
    let st,e = kboot_orm::db_prepare(db,str(
        "UPDATE push_outbox SET status=CASE WHEN attempts>=5 THEN 3 ELSE 1 END,",
        "last_error=CASE WHEN attempts>=5 THEN 'lease_expired' ELSE '' END,",
        "attempts=CASE WHEN attempts>=5 THEN 5 ELSE attempts+1 END,updated_time=?,next_attempt_ms=? ",
        "WHERE id=? AND status IN (0,1) AND next_attempt_ms<=? RETURNING status,attempts,app_key,user_id,session_id,registration_id"));
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let expiry = push_delivery::after_ms(now,push_delivery::LEASE_MS);
    if kboot_orm::sqlite_bind_int(st,1,now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,2,expiry) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,3,id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,4,now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    let status = kboot_orm::sqlite_col_int(st,0);
    out.id = id;
    out.attempt = kboot_orm::sqlite_col_int(st,1) as! i32;
    out.app.clear(); out.user.clear(); out.sid.clear(); out.registration.clear();
    return kboot_orm::sqlite_col_text(st,2,out.app) == 1 &&
           kboot_orm::sqlite_col_text(st,3,out.user) == 1 &&
           kboot_orm::sqlite_col_text(st,4,out.sid) == 1 &&
           kboot_orm::sqlite_col_text(st,5,out.registration) == 1 &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE &&
           status == push_delivery::OUTBOX_PROCESSING;
}

// Load the token at dispatch, after checking presence. A successful empty read
// means the registration or unread message no longer qualifies for delivery.
fn current_token(db: const kboot_orm::Db&, item: const Claim&, now: i64, token: u8[>..]&, audience: i32&) -> bool {
    token.clear();
    audience = 0;
    let st,e = kboot_orm::db_prepare(db,str(
        "SELECT p.push_token,m.channel_type,CASE WHEN m.channel_type=2 THEN m.msg_content ELSE '' END FROM push_outbox o ",
        "JOIN push_tokens p ON p.app_key=o.app_key AND p.user_id=o.user_id AND p.device_id=o.session_id AND p.registration_id=o.registration_id ",
        "JOIN user_sessions s ON s.app_key=o.app_key AND s.user_id=o.user_id AND s.session_id=o.session_id ",
        "JOIN messages m ON m.app_key=o.app_key AND m.msg_id=o.msg_id ",
        "JOIN conversations c ON c.app_key=o.app_key AND c.user_id=o.user_id AND c.channel_type=m.channel_type AND c.sub_channel=m.sub_channel ",
        "AND c.target_id=CASE WHEN m.channel_type=1 THEN m.sender_id ELSE m.target_id END ",
        "WHERE o.id=? AND o.status=1 AND o.attempts=? AND o.next_attempt_ms>? AND s.revoked=0 AND s.expires_time>? ",
        "AND p.push_switch=1 AND p.push_channel='fcm' AND m.is_delete=0 AND m.is_recall=0 AND c.is_delete=0 ",
        "AND c.undisturb_type=0 AND c.unread_count>0 AND c.latest_read_index<m.msg_seq ",
        "AND (m.channel_type=1 OR EXISTS(SELECT 1 FROM group_members g WHERE g.app_key=o.app_key AND g.group_id=m.target_id AND g.member_id=o.user_id)) ",
        "AND NOT EXISTS(SELECT 1 FROM user_msg_reads r WHERE r.app_key=o.app_key AND r.msg_id=o.msg_id AND r.user_id=o.user_id) ",
        "AND NOT EXISTS(SELECT 1 FROM hidden_messages h WHERE h.app_key=o.app_key AND h.msg_id=o.msg_id AND h.user_id=o.user_id) ",
        "AND NOT EXISTS(SELECT 1 FROM ban_users b WHERE b.app_key=o.app_key AND b.user_id=o.user_id AND (b.end_time=0 OR b.end_time>?))"));
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_int(st,1,item.id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,2,item.attempt) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,3,now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,4,now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,5,now) != kboot_orm::SQLITE_OK { return false; }
    let step = kboot_orm::sqlite_step(st);
    if step == kboot_orm::SQLITE_DONE { return true; }
    if step != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_col_text(st,0,token) != 1 { return false; }
    let channel = kboot_orm::sqlite_col_int(st,1);
    var content: u8[>..] = [];
    if channel == 2 && kboot_orm::sqlite_col_text(st,2,content) != 1 { return false; }
    audience = push_delivery::audience(channel,channel == 2 && push_delivery::mentions_recipient(content[..],item.user[..]));
    return audience != 0 && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

// FCM invalidation applies only to the registration that was actually sent.
fn invalidate(db: const kboot_orm::Db&, item: const Claim&) -> bool {
    let st,e = kboot_orm::db_prepare(db,
        "DELETE FROM push_tokens WHERE app_key=? AND user_id=? AND device_id=? AND registration_id=?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    return kboot_orm::sqlite_bind_text(st,1,item.app[..]) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,2,item.user[..]) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,3,item.sid[..]) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,4,item.registration[..]) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn finish(db: const kboot_orm::Db&, item: const Claim&, status: i32, now: i64, due: i64, error: const u8[:]) -> bool {
    let st,e = kboot_orm::db_prepare(db,
        "UPDATE push_outbox SET status=?,updated_time=?,next_attempt_ms=?,last_error=? WHERE id=? AND attempts=? AND status=1 AND next_attempt_ms>? RETURNING id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    return kboot_orm::sqlite_bind_int(st,1,status) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,2,now) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,3,due) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,4,error) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,5,item.id) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,6,item.attempt) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,7,now) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}
