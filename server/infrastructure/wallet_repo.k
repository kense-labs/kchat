namespace wallet_repo;

import std;
import kboot_orm;
import server.infrastructure.chat_repo;
import server.domain.types;

// 0 absent, 1 unique owner, -1 unavailable or ambiguous. Existing MetaMask
// accounts remain resolvable before their first signed login. A dangling link must never become a new account.
fn resolve(db: const kboot_orm::Db&, app: const u8[:], address: const u8[:], user: types::UserRecord&) -> i32 {
    let st, e = kboot_orm::db_prepare(db,
        "SELECT user_id FROM users WHERE app_key=? AND lower(login_account)=? UNION SELECT user_id FROM wallet_identities WHERE app_key=? AND address=? UNION SELECT user_id FROM wallet_devices WHERE app_key=? AND address=? LIMIT 2");
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, address);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, address);
    let _ = kboot_orm::sqlite_bind_text(st, 5, app);
    let _ = kboot_orm::sqlite_bind_text(st, 6, address);
    let step = kboot_orm::sqlite_step(st);
    if step == kboot_orm::SQLITE_DONE { return 0; }
    if step != kboot_orm::SQLITE_ROW { return -1; }
    var uid: u8[>..] = [];
    chat_repo::col_str(st, 0, uid);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE || !chat_repo::find_user(db, app, uid[..], user) { return -1; }
    return 1;
}

// Both fresh enrollment and linking reserve the same (app, address) key.
// Called inside the transaction that claims the challenge and issues a session.
fn reserve(db: const kboot_orm::Db&, app: const u8[:], address: const u8[:],
           uid: const u8[:], linked: bool, now: i64) -> bool {
    if !claim_address(db, app, address) { return false; }
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO wallet_identities(app_key,address,user_id,is_linked,created_time) VALUES(?,?,?,?,?) ON CONFLICT DO NOTHING RETURNING user_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, address);
    let _ = kboot_orm::sqlite_bind_text(st, 3, uid);
    let _ = kboot_orm::sqlite_bind_int(st, 4, if linked { 1 } else { 0 });
    let _ = kboot_orm::sqlite_bind_int(st, 5, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

// 0 absent, 1 identical, -1 conflict or database error.
fn primary_state(db: const kboot_orm::Db&, app: const u8[:], address: const u8[:],
                 uid: const u8[:]) -> i32
    ensures state_range: result >= -1 && result <= 1
{
    let st, e = kboot_orm::db_prepare(db,
        "SELECT address FROM wallet_identities WHERE app_key=? AND user_id=? AND is_linked=0");
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, uid);
    let step = kboot_orm::sqlite_step(st);
    if step == kboot_orm::SQLITE_DONE { return 0; }
    if step != kboot_orm::SQLITE_ROW { return -1; }
    var stored: u8[>..] = [];
    chat_repo::col_str(st, 0, stored);
    if stored[..] == address { return 1; }
    return -1;
}

// Never overwrite a conflicting identity, even during concurrent sign-ins.
fn ensure_primary(db: const kboot_orm::Db&, app: const u8[:], address: const u8[:],
                  uid: const u8[:], now: i64) -> bool {
    let state = primary_state(db, app, address, uid);
    if state != 0 { return state == 1; }
    if reserve(db, app, address, uid, false, now) { return true; }
    return primary_state(db, app, address, uid) == 1;
}

fn add_device(db: const kboot_orm::Db&, app: const u8[:], address: const u8[:],
              uid: const u8[:], platform: const u8[:], now: i64) -> bool {
    if !claim_address(db, app, address) { return false; }
    let st,e = kboot_orm::db_prepare(db,
        "INSERT INTO wallet_devices(app_key,address,user_id,platform,created_time) VALUES(?,?,?,?,?) ON CONFLICT DO NOTHING RETURNING user_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st,1,app);
    let _ = kboot_orm::sqlite_bind_text(st,2,address);
    let _ = kboot_orm::sqlite_bind_text(st,3,uid);
    let _ = kboot_orm::sqlite_bind_text(st,4,platform);
    let _ = kboot_orm::sqlite_bind_int(st,5,now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn begin_pairing(db: const kboot_orm::Db&, cid: const u8[:], app: const u8[:], address: const u8[:],
                 platform: const u8[:], signature: const u8[:], secret: const u8[:], now: i64) -> bool {
    let st,e = kboot_orm::db_prepare(db,
        "INSERT INTO wallet_pairings(challenge_id,app_key,address,platform,signature,expires_time) SELECT challenge_id,app_key,?,?,?,expires_time FROM wallet_challenges WHERE challenge_id=? AND app_key=? AND poll_secret=? AND status=0 AND expires_time>? ON CONFLICT DO NOTHING RETURNING challenge_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st,1,address);
    let _ = kboot_orm::sqlite_bind_text(st,2,platform);
    let _ = kboot_orm::sqlite_bind_text(st,3,signature);
    let _ = kboot_orm::sqlite_bind_text(st,4,cid);
    let _ = kboot_orm::sqlite_bind_text(st,5,app);
    let _ = kboot_orm::sqlite_bind_text(st,6,secret);
    let _ = kboot_orm::sqlite_bind_int(st,7,now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn pairing(db: const kboot_orm::Db&, cid: const u8[:], app: const u8[:],
           address: u8[>..]&, platform: u8[>..]&, signature: u8[>..]&) -> bool {
    let st,e = kboot_orm::db_prepare(db,
        "SELECT address,platform,signature FROM wallet_pairings WHERE challenge_id=? AND app_key=?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st,1,cid);
    let _ = kboot_orm::sqlite_bind_text(st,2,app);
    let step = kboot_orm::sqlite_step(st);
    if step == kboot_orm::SQLITE_DONE { return true; }
    if step != kboot_orm::SQLITE_ROW { return false; }
    chat_repo::col_str(st,0,address);
    chat_repo::col_str(st,1,platform);
    chat_repo::col_str(st,2,signature);
    return address.len == 42 && signature.len >= 130;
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
