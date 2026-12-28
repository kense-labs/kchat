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
