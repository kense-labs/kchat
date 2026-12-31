namespace wallet_repo;

import std;
import kboot_orm;
import server.infrastructure.chat_repo;
import server.domain.types;

// 0 absent, 1 unique owner, -1 unavailable or ambiguous.
// Only explicitly registered KChat Wallet identities are resolvable.
fn resolve(db: const kboot_orm::Db&, app: const u8[:], address: const u8[:], user: types::UserRecord&) -> i32 {
    let st, e = kboot_orm::db_prepare(db,
        "SELECT user_id FROM wallet_identities WHERE app_key=? AND address=? LIMIT 2");
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, address);
    let step = kboot_orm::sqlite_step(st);
    if step == kboot_orm::SQLITE_DONE { return 0; }
    if step != kboot_orm::SQLITE_ROW { return -1; }
    var uid: u8[>..] = [];
    chat_repo::col_str(st, 0, uid);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE || !chat_repo::find_user(db, app, uid[..], user) { return -1; }
    return 1;
}

// Every new KChat Wallet registration reserves one (app, address) key.
// Called inside the transaction that claims the challenge and issues a session.
fn reserve(db: const kboot_orm::Db&, app: const u8[:], address: const u8[:],
           uid: const u8[:], now: i64) -> bool {
    if !claim_address(db, app, address) { return false; }
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO wallet_identities(app_key,address,user_id,is_linked,created_time) VALUES(?,?,?,?,?) ON CONFLICT DO NOTHING RETURNING user_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, address);
    let _ = kboot_orm::sqlite_bind_text(st, 3, uid);
    let _ = kboot_orm::sqlite_bind_int(st, 4, 0);
    let _ = kboot_orm::sqlite_bind_int(st, 5, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

// Serialize new claims across primary, web and native addresses in the same transaction.
fn claim_address(db: const kboot_orm::Db&, app: const u8[:], address: const u8[:]) -> bool {
    let st,e = kboot_orm::db_prepare(db,
        "INSERT INTO wallet_address_claims(app_key,address) VALUES(?,?) ON CONFLICT DO NOTHING RETURNING address");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st,1,app);
    let _ = kboot_orm::sqlite_bind_text(st,2,address);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn prune_challenges(db: const kboot_orm::Db&, now: i64) {
    let dst, de = kboot_orm::db_prepare(db, "DELETE FROM wallet_challenges WHERE expires_time < ? OR status = 2");
    if !de.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_int(dst, 1, now);
    let _ = kboot_orm::sqlite_step(dst);
    kboot_orm::sqlite_finalize(dst);
}

fn insert_challenge(db: const kboot_orm::Db&, challenge_id: const u8[:], app: const u8[:],
                    nonce: const u8[:], message: const u8[:], poll_secret: const u8[:],
                    expires_time: i64, now: i64) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO wallet_challenges(challenge_id, app_key, nonce, message, poll_secret, status, expires_time, created_time) VALUES(?, ?, ?, ?, ?, 0, ?, ?)");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, challenge_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app);
    let _ = kboot_orm::sqlite_bind_text(st, 3, nonce);
    let _ = kboot_orm::sqlite_bind_text(st, 4, message);
    let _ = kboot_orm::sqlite_bind_text(st, 5, poll_secret);
    let _ = kboot_orm::sqlite_bind_int(st, 6, expires_time);
    let _ = kboot_orm::sqlite_bind_int(st, 7, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn load_connect_challenge(db: const kboot_orm::Db&, challenge_id: const u8[:], now: i64,
                          app_out: u8[>..]&, message_out: u8[>..]&) -> bool {
    app_out.clear();
    message_out.clear();
    let st, e = kboot_orm::db_prepare(db,
        "SELECT app_key, message FROM wallet_challenges WHERE challenge_id = ? AND status = 0 AND expires_time >= ? LIMIT 1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, challenge_id);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    chat_repo::col_str(st, 0, app_out);
    chat_repo::col_str(st, 1, message_out);
    return true;
}

fn load_open_challenge(db: const kboot_orm::Db&, app: const u8[:], challenge_id: const u8[:],
                       now: i64, message_out: u8[>..]&, secret_out: u8[>..]&) -> bool {
    message_out.clear();
    secret_out.clear();
    let st, e = kboot_orm::db_prepare(db,
        "SELECT message,poll_secret FROM wallet_challenges WHERE challenge_id = ? AND app_key = ? AND status = 0 AND expires_time >= ? LIMIT 1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, challenge_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app);
    let _ = kboot_orm::sqlite_bind_int(st, 3, now);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    chat_repo::col_str(st, 0, message_out);
    chat_repo::col_str(st, 1, secret_out);
    return true;
}

// 1 consumed, 0 still live miss, -1 database error.
fn consume_admission(db: const kboot_orm::Db&, app: const u8[:], challenge_id: const u8[:],
                     status: i64, now: i64) -> i32 {
    let st, e = kboot_orm::db_prepare(db,
        "UPDATE wallet_challenges SET status=? WHERE challenge_id=? AND app_key=? AND status=0 AND expires_time>? RETURNING challenge_id");
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_int(st, 1, status);
    let _ = kboot_orm::sqlite_bind_text(st, 2, challenge_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE {
        return 1;
    }
    return 0;
}

fn enroll_user(db: const kboot_orm::Db&, app: const u8[:], uid: const u8[:],
               nickname: const u8[:], address: const u8[:], now: i64) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO users(app_key, user_id, nickname, user_portrait, user_type, phone, email, login_account, login_pass, created_time, updated_time) VALUES(?, ?, ?, '', 0, '', '', ?, '', ?, ?)");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, uid);
    let _ = kboot_orm::sqlite_bind_text(st, 3, nickname);
    let _ = kboot_orm::sqlite_bind_text(st, 4, address);
    let _ = kboot_orm::sqlite_bind_int(st, 5, now);
    let _ = kboot_orm::sqlite_bind_int(st, 6, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

// 1 claimed, 0 CAS miss or rejected write, -1 prepare error.
fn claim_authorized(db: const kboot_orm::Db&, app: const u8[:], challenge_id: const u8[:],
                    address: const u8[:], user_id: const u8[:], token_hash: const u8[:],
                    session_id: const u8[:], now: i64) -> i32 {
    let st, e = kboot_orm::db_prepare(db,
        "UPDATE wallet_challenges SET status = 1, wallet_address = ?, user_id = ?, auth_token = ?, session_id = ? WHERE challenge_id = ? AND app_key = ? AND status = 0 AND expires_time > ? RETURNING challenge_id");
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, address);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, token_hash);
    let _ = kboot_orm::sqlite_bind_text(st, 4, session_id);
    let _ = kboot_orm::sqlite_bind_text(st, 5, challenge_id);
    let _ = kboot_orm::sqlite_bind_text(st, 6, app);
    let _ = kboot_orm::sqlite_bind_int(st, 7, now);
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE {
        return 1;
    }
    return 0;
}

fn find_poll(db: const kboot_orm::Db&, app: const u8[:], challenge_id: const u8[:],
             hash_out: u8[>..]&, status_out: i64&, expires_out: i64&) -> bool {
    hash_out.clear();
    status_out = -1;
    expires_out = 0;
    let st, e = kboot_orm::db_prepare(db,
        "SELECT status, expires_time, poll_secret FROM wallet_challenges WHERE challenge_id = ? AND app_key = ? LIMIT 1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, challenge_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    status_out = kboot_orm::sqlite_col_int(st, 0);
    expires_out = kboot_orm::sqlite_col_int(st, 1);
    chat_repo::col_str(st, 2, hash_out);
    return true;
}

fn cas_consume(db: const kboot_orm::Db&, app: const u8[:], challenge_id: const u8[:],
               poll_secret_hash: const u8[:], address_out: u8[>..]&, user_out: u8[>..]&,
               token_hash_out: u8[>..]&, session_out: u8[>..]&) -> bool {
    address_out.clear();
    user_out.clear();
    token_hash_out.clear();
    session_out.clear();
    let st, e = kboot_orm::db_prepare(db,
        "UPDATE wallet_challenges SET status = 2 WHERE challenge_id = ? AND app_key = ? AND poll_secret = ? AND status = 1 RETURNING wallet_address, user_id, auth_token, session_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, challenge_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app);
    let _ = kboot_orm::sqlite_bind_text(st, 3, poll_secret_hash);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    chat_repo::col_str(st, 0, address_out);
    chat_repo::col_str(st, 1, user_out);
    chat_repo::col_str(st, 2, token_hash_out);
    chat_repo::col_str(st, 3, session_out);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn scrub_token(db: const kboot_orm::Db&, app: const u8[:], challenge_id: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db, "UPDATE wallet_challenges SET auth_token = '' WHERE challenge_id = ? AND app_key = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, challenge_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn update_session_display(db: const kboot_orm::Db&, app: const u8[:], token_hash: const u8[:],
                          device_id: const u8[:], label: const u8[:], platform: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db,
        "UPDATE user_sessions SET device_id = CASE WHEN ? != '' THEN ? ELSE device_id END, label = CASE WHEN ? != '' THEN ? ELSE label END, platform = CASE WHEN ? != '' THEN ? ELSE platform END WHERE app_key = ? AND token_hash = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, device_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, device_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, label);
    let _ = kboot_orm::sqlite_bind_text(st, 4, label);
    let _ = kboot_orm::sqlite_bind_text(st, 5, platform);
    let _ = kboot_orm::sqlite_bind_text(st, 6, platform);
    let _ = kboot_orm::sqlite_bind_text(st, 7, app);
    let _ = kboot_orm::sqlite_bind_text(st, 8, token_hash);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}
