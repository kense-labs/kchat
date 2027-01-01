// KChat Server Infrastructure Layer: QR desktop-login ticket persistence and CAS.

namespace qr_login_repo;

import std;
import kboot_orm;
import server.domain.qr_login;
import server.infrastructure.chat_repo;

const STATUS_PENDING: i64 = qr_login::STATUS_PENDING;
const STATUS_SCANNED: i64 = qr_login::STATUS_SCANNED;
const STATUS_AUTHORIZED: i64 = qr_login::STATUS_AUTHORIZED;
const STATUS_CONSUMED: i64 = qr_login::STATUS_CONSUMED;
const STATUS_CANCELLED: i64 = qr_login::STATUS_CANCELLED;
const TTL_MS: i64 = qr_login::TTL_MS;

root struct TicketRow {
    ticket_id: u8[>..] = [],
    app_key: u8[>..] = [],
    status: i64 = 0,
    poll_secret_hash: u8[>..] = [],
    device_name: u8[>..] = [],
    platform: u8[>..] = [],
    server_origin: u8[>..] = [],
    scanned_by_user_id: u8[>..] = [],
    auth_method: u8[>..] = [],
    authorizer_user_id: u8[>..] = [],
    authorizer_sid: u8[>..] = [],
    authorized_time: i64 = 0,
    expires_time: i64 = 0,
    created_time: i64 = 0,
    consumed_time: i64 = 0,
}

fn insert_ticket(db: const kboot_orm::Db&, ticket_id: const u8[:], app_key: const u8[:],
                 poll_secret_hash: const u8[:], device_name: const u8[:], platform: const u8[:],
                 server_origin: const u8[:], now: i64, expires_time: i64) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO auth_qr_tickets(ticket_id, app_key, status, poll_secret_hash, device_name, platform, server_origin, scanned_by_user_id, auth_method, authorizer_user_id, authorizer_sid, authorized_time, expires_time, created_time, consumed_time) VALUES(?, ?, 0, ?, ?, ?, ?, '', 'session', '', '', 0, ?, ?, 0)");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, ticket_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 3, poll_secret_hash);
    let _ = kboot_orm::sqlite_bind_text(st, 4, device_name);
    let _ = kboot_orm::sqlite_bind_text(st, 5, platform);
    let _ = kboot_orm::sqlite_bind_text(st, 6, server_origin);
    let _ = kboot_orm::sqlite_bind_int(st, 7, expires_time);
    let _ = kboot_orm::sqlite_bind_int(st, 8, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn find_ticket(db: const kboot_orm::Db&, app_key: const u8[:], ticket_id: const u8[:], out: TicketRow&) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT ticket_id, app_key, status, poll_secret_hash, device_name, platform, server_origin, scanned_by_user_id, auth_method, authorizer_user_id, authorizer_sid, authorized_time, expires_time, created_time, consumed_time FROM auth_qr_tickets WHERE ticket_id = ? AND app_key = ? LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, ticket_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    chat_repo::col_str(st, 0, out.ticket_id);
    chat_repo::col_str(st, 1, out.app_key);
    out.status = kboot_orm::sqlite_col_int(st, 2);
    chat_repo::col_str(st, 3, out.poll_secret_hash);
    chat_repo::col_str(st, 4, out.device_name);
    chat_repo::col_str(st, 5, out.platform);
    chat_repo::col_str(st, 6, out.server_origin);
    chat_repo::col_str(st, 7, out.scanned_by_user_id);
    chat_repo::col_str(st, 8, out.auth_method);
    chat_repo::col_str(st, 9, out.authorizer_user_id);
    chat_repo::col_str(st, 10, out.authorizer_sid);
    out.authorized_time = kboot_orm::sqlite_col_int(st, 11);
    out.expires_time = kboot_orm::sqlite_col_int(st, 12);
    out.created_time = kboot_orm::sqlite_col_int(st, 13);
    out.consumed_time = kboot_orm::sqlite_col_int(st, 14);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn cas_scan(db: const kboot_orm::Db&, app_key: const u8[:], ticket_id: const u8[:],
            user_id: const u8[:], now: i64) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE auth_qr_tickets SET status = 1, scanned_by_user_id = ? WHERE ticket_id = ? AND app_key = ? AND status = 0 AND expires_time > ? RETURNING ticket_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, ticket_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn cas_authorize(db: const kboot_orm::Db&, app_key: const u8[:], ticket_id: const u8[:],
                 user_id: const u8[:], sid: const u8[:], now: i64) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE auth_qr_tickets SET status = 2, authorizer_user_id = ?, authorizer_sid = ?, auth_method = 'session', authorized_time = ? WHERE ticket_id = ? AND app_key = ? AND status = 1 AND expires_time > ? AND scanned_by_user_id = ? RETURNING ticket_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, sid);
    let _ = kboot_orm::sqlite_bind_int(st, 3, now);
    let _ = kboot_orm::sqlite_bind_text(st, 4, ticket_id);
    let _ = kboot_orm::sqlite_bind_text(st, 5, app_key);
    let _ = kboot_orm::sqlite_bind_int(st, 6, now);
    let _ = kboot_orm::sqlite_bind_text(st, 7, user_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn cas_direct_authorize(db: const kboot_orm::Db&, app_key: const u8[:], ticket_id: const u8[:],
                        user_id: const u8[:], sid: const u8[:], now: i64) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE auth_qr_tickets SET status = 2, scanned_by_user_id = ?, authorizer_user_id = ?, authorizer_sid = ?, auth_method = 'session', authorized_time = ? WHERE ticket_id = ? AND app_key = ? AND status = 0 AND scanned_by_user_id = '' AND expires_time > ? RETURNING ticket_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, sid);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let _ = kboot_orm::sqlite_bind_text(st, 5, ticket_id);
    let _ = kboot_orm::sqlite_bind_text(st, 6, app_key);
    let _ = kboot_orm::sqlite_bind_int(st, 7, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn cas_cancel_open(db: const kboot_orm::Db&, app_key: const u8[:], ticket_id: const u8[:], now: i64) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE auth_qr_tickets SET status = 4 WHERE ticket_id = ? AND app_key = ? AND status IN (0, 1) AND expires_time > ? RETURNING ticket_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, ticket_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
    let _ = kboot_orm::sqlite_bind_int(st, 3, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn cas_cancel_scanned(db: const kboot_orm::Db&, app_key: const u8[:], ticket_id: const u8[:],
                      user_id: const u8[:], now: i64) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE auth_qr_tickets SET status = 4 WHERE ticket_id = ? AND app_key = ? AND status IN (0, 1) AND expires_time > ? AND scanned_by_user_id = ? RETURNING ticket_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, ticket_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
    let _ = kboot_orm::sqlite_bind_int(st, 3, now);
    let _ = kboot_orm::sqlite_bind_text(st, 4, user_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn cas_consume(db: const kboot_orm::Db&, app_key: const u8[:], ticket_id: const u8[:], now: i64) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE auth_qr_tickets SET status = 3, consumed_time = ? WHERE ticket_id = ? AND app_key = ? AND status = 2 AND expires_time > ? RETURNING ticket_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_int(st, 1, now);
    let _ = kboot_orm::sqlite_bind_text(st, 2, ticket_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn cas_void(db: const kboot_orm::Db&, app_key: const u8[:], ticket_id: const u8[:]) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE auth_qr_tickets SET status = 4 WHERE ticket_id = ? AND app_key = ? AND status IN (0, 1, 2) RETURNING ticket_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, ticket_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn count_sessions(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:]) -> i64 {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT COUNT(1) FROM user_sessions WHERE app_key = ? AND user_id = ?");
    if !err.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return -1; }
    return kboot_orm::sqlite_col_int(st, 0);
}

fn find_wallet_address(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let st, err = kboot_orm::db_prepare(db,
        "SELECT address FROM wallet_identities WHERE app_key = ? AND user_id = ? AND is_linked = 0 LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    chat_repo::col_str(st, 0, out);
    return out.len > 0;
}
