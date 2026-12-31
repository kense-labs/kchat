namespace push_tokens;

import std;
import crypto;
import hex;
import kboot_orm;
import kboot_ddd;
import server.domain.push_delivery;
import server.infrastructure.id_gen;

// The device key is the server-issued session id. A client-supplied display
// device id cannot identify a registration or authorize its deletion.
fn unbind(db: const kboot_orm::Db&, app: const u8[:], user: const u8[:], sid: const u8[:]) -> bool {
    let st,e = kboot_orm::db_prepare(db,"DELETE FROM push_tokens WHERE app_key=? AND user_id=? AND device_id=?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    return kboot_orm::sqlite_bind_text(st,1,app) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,2,user) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,3,sid) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn clear_revoked(db: const kboot_orm::Db&, app: const u8[:], user: const u8[:]) {
    let st,e = kboot_orm::db_prepare(db,
        "DELETE FROM push_tokens WHERE app_key=? AND user_id=? AND registration_id<>'' AND EXISTS(SELECT 1 FROM user_sessions s WHERE s.app_key=push_tokens.app_key AND s.user_id=push_tokens.user_id AND s.session_id=push_tokens.device_id AND s.revoked=1)");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st,1,app) == kboot_orm::SQLITE_OK &&
       kboot_orm::sqlite_bind_text(st,2,user) == kboot_orm::SQLITE_OK {
        let _ = kboot_orm::sqlite_step(st);
    }
}

fn remove_old_owner(db: const kboot_orm::Db&, app: const u8[:], sid: const u8[:], digest: const u8[:]) -> bool {
    let st,e = kboot_orm::db_prepare(db,"DELETE FROM push_tokens WHERE app_key=? AND device_id<>? AND token_digest=? AND registration_id<>''");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    return kboot_orm::sqlite_bind_text(st,1,app) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,2,sid) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,3,digest) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn register(db: const kboot_orm::Db&, app: const u8[:], user: const u8[:], sid: const u8[:],
            platform: const u8[:], token: const u8[:], registered: u8[>..]&) -> bool {
    registered.clear();
    if !push_delivery::valid_token(token) || sid.len == 0 || (platform != "android" && platform != "ios") { return false; }
    let sha = crypto::sha256(token);
    var digest: u8[>..] = [];
    hex::encode(digest,sha[..]);
    var registration: u8[>..] = [];
    id_gen::rand_alnum(24,registration);
    if !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    if !remove_old_owner(db,app,sid,digest[..]) { return false; }
    // Registering the same token twice must keep any queued message eligible.
    // Rotation or an explicit unbind invalidates the old registration id.
    let st,e = kboot_orm::db_prepare(db,
        "INSERT INTO push_tokens(app_key,user_id,device_id,platform,push_channel,push_token,token_digest,registration_id,updated_time) SELECT app_key,user_id,session_id,?,'fcm',?,?,?,? FROM user_sessions WHERE app_key=? AND user_id=? AND session_id=? AND revoked=0 AND expires_time>? ON CONFLICT(app_key,user_id,device_id) DO UPDATE SET platform=excluded.platform,push_channel='fcm',push_token=excluded.push_token,push_switch=1,token_digest=excluded.token_digest,registration_id=CASE WHEN push_tokens.token_digest=excluded.token_digest AND push_tokens.push_switch=1 AND push_tokens.registration_id<>'' THEN push_tokens.registration_id ELSE excluded.registration_id END,updated_time=excluded.updated_time RETURNING registration_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let now = kboot_ddd::now_ms();
    var actual: u8[>..] = [];
    if kboot_orm::sqlite_bind_text(st,1,platform) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,2,token) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,3,digest[..]) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,4,registration[..]) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,5,now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,6,app) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,7,user) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,8,sid) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,9,now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW ||
       kboot_orm::sqlite_col_text(st,0,actual) != 1 || !push_delivery::valid_registration(actual[..]) ||
       kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE { return false; }
    committed = kboot_orm::db_commit(db).is_ok();
    if committed { registered.append(actual[..]); }
    return committed;
}
