namespace plugin_outbox;

import std;
import kboot_orm;
import server.domain.plugin_delivery;
import server.infrastructure.chat_repo;

root struct Event {
    app_key: u8[>..] = [],
    plugin_id: u8[>..] = [],
    event_type: u8[>..] = [],
    sender_id: u8[>..] = [],
    target_id: u8[>..] = [],
    channel_type: i32 = 0,
    payload: u8[>..] = [],
    attempts: i32 = 0,
    reclaimed: bool = false,
    exhausted: bool = false,
}

fn due_ids(db: const kboot_orm::Db&, now: i64, ids: i64[>..]&) {
    ids.clear();
    let st, err = kboot_orm::db_prepare(db,
        "SELECT id FROM plugin_event_outbox WHERE (status=0 AND next_attempt_ms<=?) OR (status=1 AND updated_time<=?) ORDER BY id ASC LIMIT 8");
    if !err.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_int(st,1,now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,2,plugin_delivery::expired_through(now)) != kboot_orm::SQLITE_OK { return; }
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        ids.push(kboot_orm::sqlite_col_int(st, 0));
    }
}

// Only the winner sees a row. Release the statement before issuing any HTTP request.
fn claim(db: const kboot_orm::Db&, id: i64, now: i64, event: Event&) -> bool {
    // attempts counts completed failures. Charge an abandoned attempt exactly
    // once in the same statement that claims its replacement or retires it.
    let st, err = kboot_orm::db_prepare(db,str(
        "UPDATE plugin_event_outbox SET status=CASE WHEN attempts>=5 OR (status=1 AND attempts>=4) THEN 3 ELSE 1 END, ",
        "attempts=CASE WHEN attempts>=5 THEN 5 WHEN status=1 THEN attempts+1 ELSE attempts END, ",
        "last_error=CASE WHEN status=1 THEN 'lease_expired' ELSE '' END, updated_time=? ",
        "WHERE id=? AND ((status=0 AND next_attempt_ms<=?) OR (status=1 AND updated_time<=?)) ",
        "RETURNING app_key,plugin_id,event_type,sender_id,target_id,channel_type,payload_json,attempts,status,",
        "CASE WHEN last_error='lease_expired' THEN 1 ELSE 0 END"));
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_int(st,1,now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,2,id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,3,now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,4,plugin_delivery::expired_through(now)) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    chat_repo::col_str(st,0,event.app_key);
    chat_repo::col_str(st,1,event.plugin_id);
    chat_repo::col_str(st,2,event.event_type);
    chat_repo::col_str(st,3,event.sender_id);
    chat_repo::col_str(st,4,event.target_id);
    event.channel_type = kboot_orm::sqlite_col_int(st,5) as! i32;
    chat_repo::col_str(st,6,event.payload);
    event.attempts = kboot_orm::sqlite_col_int(st,7) as! i32;
    event.exhausted = kboot_orm::sqlite_col_int(st,8) == 3;
    event.reclaimed = kboot_orm::sqlite_col_int(st,9) == 1;
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn finish(db: const kboot_orm::Db&, id: i64, claimed_at: i64, finished_at: i64,
          status: i32, attempts: i32, due: i64, error: const u8[:]) -> bool {
    if !plugin_delivery::current_lease(claimed_at,finished_at) { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE plugin_event_outbox SET status=?, attempts=?, next_attempt_ms=?, last_error=?, updated_time=? WHERE id=? AND status=1 AND updated_time=? RETURNING id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    return kboot_orm::sqlite_bind_int(st,1,status) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,2,attempts) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,3,due) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,4,error) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,5,finished_at) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,6,id) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,7,claimed_at) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}
