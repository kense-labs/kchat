// KChat Server Application Layer: QR desktop-login ticket state machine.

namespace qr_login_service;

import std;
import kboot_ddd;
import kboot_orm;
import server.domain.types;
import server.domain.token;
import server.domain.json_codec;
import server.domain.admin_policy;
import server.application.auth_service;
import server.application.admission_service;
import server.infrastructure.id_gen;
import server.infrastructure.chat_repo;
import server.infrastructure.qr_login_repo;

const ERR_GONE: i32 = 18110;
const ERR_SECRET: i32 = 18111;
const ERR_STATE: i32 = 18112;
const ERR_OTHER: i32 = 18113;
const ERR_ORIGIN: i32 = 18114;
const ERR_ACCOUNT: i32 = 18115;
const TICKET_LEN: i64 = 24;
const SECRET_LEN: i64 = 24;
const PAYLOAD_MAX: i64 = 154;
const LINK_PREFIX: const u8[:] = "kchat://qr-login/";

root struct Reply {
    http_status: i32 = 500,
    code: i32 = 18000,
    msg: u8[>..] = [],
    data: u8[>..] = [],
}

struct SecretFail {
    key_hash: u64 = 0,
    count: i32 = 0,
}

var SECRET_FAILS: SecretFail[256] = [SecretFail { .. }; 256];

fn fail(out: Reply&, http_status: i32, code: i32, msg: const u8[:]) {
    out.http_status = http_status;
    out.code = code;
    out.msg.clear();
    out.msg.append(msg);
    out.data.clear();
}

fn ok(out: Reply&, data: const u8[:]) {
    out.http_status = 200;
    out.code = 0;
    out.msg.clear();
    out.data.clear();
    out.data.append(data);
}

fn alnum_byte(c: u8) -> bool {
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

fn valid_ticket_id(ticket_id: const u8[:]) -> bool {
    if ticket_id.len != TICKET_LEN { return false; }
    for c in ticket_id {
        if !alnum_byte(c) { return false; }
    }
    return true;
}

fn valid_secret(secret: const u8[:]) -> bool {
    if secret.len != SECRET_LEN { return false; }
    for c in secret {
        if !alnum_byte(c) { return false; }
    }
    return true;
}

fn origin_byte(c: u8) -> bool {
    return alnum_byte(c) || c == ':' || c == '.' || c == '/' || c == '-';
}

fn sanitize_origin(raw: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var end = raw.len;
    while end > 0 && raw[end - 1] == '/' { end -= 1; }
    if end == 0 { return false; }
    for i in end {
        if !origin_byte(raw[i]) { return false; }
        out.push(raw[i]);
    }
    return out.len > 0;
}

fn sanitize_device_name(raw: const u8[:], out: u8[>..]&) {
    out.clear();
    for c in raw {
        if c < 0x20 || c == 0x7f { continue; }
        if out.len >= 48 { break; }
        out.push(c);
    }
    if out.len == 0 { out.append("Desktop"); }
}

fn payload_fits(ticket_id: const u8[:], origin: const u8[:]) -> bool {
    let n = LINK_PREFIX.len + ticket_id.len + 3 + origin.len;
    return n > 0 && n <= PAYLOAD_MAX;
}

fn fnv1a_u64(s: const u8[:]) -> u64 {
    var h: u64 = 14695981039346656037;
    for b in s {
        h = (h ^ b) * 1099511628211;
    }
    return if h == 0 { 1 } else { h };
}

fn secret_fail_slot(ticket_id: const u8[:]) -> i64 {
    let h = fnv1a_u64(ticket_id);
    let start = (h % 256) as! i64;
    var empty_slot: i64 = -1;
    for off in 256 {
        let i = (start + off) % 256;
        if SECRET_FAILS[i].key_hash == h { return i; }
        if SECRET_FAILS[i].key_hash == 0 && empty_slot < 0 { empty_slot = i; }
    }
    return if empty_slot >= 0 { empty_slot } else { start };
}

fn note_secret_fail(ticket_id: const u8[:]) -> i32 {
    let i = secret_fail_slot(ticket_id);
    let h = fnv1a_u64(ticket_id);
    if SECRET_FAILS[i].key_hash != h {
        SECRET_FAILS[i].key_hash = h;
        SECRET_FAILS[i].count = 1;
        return 1;
    }
    SECRET_FAILS[i].count += 1;
    return SECRET_FAILS[i].count;
}

fn clear_secret_fail(ticket_id: const u8[:]) {
    let h = fnv1a_u64(ticket_id);
    let start = (h % 256) as! i64;
    for off in 256 {
        let i = (start + off) % 256;
        if SECRET_FAILS[i].key_hash == h {
            SECRET_FAILS[i].key_hash = 0;
            SECRET_FAILS[i].count = 0;
            return;
        }
    }
}

fn fill_scan_json(row: const qr_login_repo::TicketRow&, now: i64, out: u8[>..]&) {
    out.clear();
    out.push('{');
    json_codec::jb_str(out, "ticket_id", row.ticket_id[..], false);
    json_codec::jb_i64(out, "status", row.status, true);
    json_codec::jb_str(out, "device_name", row.device_name[..], true);
    json_codec::jb_str(out, "platform", row.platform[..], true);
    json_codec::jb_str(out, "server_origin", row.server_origin[..], true);
    json_codec::jb_i64(out, "expires_time", row.expires_time, true);
    json_codec::jb_i64(out, "server_now", now, true);
    out.push('}');
}

fn create_ticket(db: const kboot_orm::Db&, app: const types::AppInfo&, device_name_raw: const u8[:],
                 origin_raw: const u8[:], now: i64, out: Reply&) {
    let login = admission_service::login_status(db, app.app_key[..]);
    if login != admin_policy::ALLOW {
        if login == admin_policy::LOGIN_CLOSED { fail(out, 403, login, "login closed"); }
        else { fail(out, 503, admin_policy::UNAVAILABLE, "login policy unavailable"); }
        return;
    }
    var device_name: u8[>..] = [];
    sanitize_device_name(device_name_raw, device_name);
    var origin: u8[>..] = [];
    if !sanitize_origin(origin_raw, origin) {
        fail(out, 400, ERR_ORIGIN, "invalid server origin");
        return;
    }
    var ticket_id: u8[>..] = [];
    var poll_secret: u8[>..] = [];
    var inserted = false;
    for attempt in 8 {
        ticket_id.clear();
        poll_secret.clear();
        id_gen::rand_alnum(TICKET_LEN, ticket_id);
        id_gen::rand_alnum(SECRET_LEN, poll_secret);
        if !payload_fits(ticket_id[..], origin[..]) {
            fail(out, 400, ERR_ORIGIN, "server origin too long");
            return;
        }
        var hash: u8[>..] = [];
        token::sha1_hex(poll_secret[..], hash);
        if qr_login_repo::insert_ticket(db, ticket_id[..], app.app_key[..], hash[..], device_name[..],
                                        "desktop", origin[..], now, now + qr_login_repo::TTL_MS) {
            inserted = true;
            break;
        }
        let _ = attempt;
    }
    if !inserted {
        fail(out, 500, 18000, "db error");
        return;
    }
    var payload: u8[>..] = [];
    payload.append(LINK_PREFIX);
    payload.append(ticket_id[..]);
    payload.append("?s=");
    payload.append(origin[..]);
    var data: u8[>..] = [];
    data.push('{');
    json_codec::jb_str(data, "ticket_id", ticket_id[..], false);
    json_codec::jb_str(data, "poll_secret", poll_secret[..], true);
    json_codec::jb_str(data, "qr_payload", payload[..], true);
    json_codec::jb_str(data, "server_origin", origin[..], true);
    json_codec::jb_str(data, "device_name", device_name[..], true);
    json_codec::jb_i64(data, "expires_in", 120, true);
    json_codec::jb_i64(data, "expires_time", now + qr_login_repo::TTL_MS, true);
    json_codec::jb_i64(data, "server_now", now, true);
    data.push('}');
    ok(out, data[..]);
}

fn claim_authorized(db: const kboot_orm::Db&, app: const types::AppInfo&, row: qr_login_repo::TicketRow&,
                    now: i64, out: Reply&) {
    if !kboot_orm::db_begin(db).is_ok() {
        fail(out, 500, 18000, "db error");
        return;
    }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    if !qr_login_repo::cas_consume(db, app.app_key[..], row.ticket_id[..], now) {
        var latest = qr_login_repo::TicketRow { .. };
        if qr_login_repo::find_ticket(db, app.app_key[..], row.ticket_id[..], latest) {
            if latest.status == qr_login_repo::STATUS_CONSUMED {
                var data: u8[>..] = [];
                data.push('{');
                json_codec::jb_str(data, "status", "expired", false);
                json_codec::jb_str(data, "reason", "already_claimed", true);
                data.push('}');
                ok(out, data[..]);
                return;
            }
            if latest.expires_time <= now || latest.status == qr_login_repo::STATUS_CANCELLED {
                var data: u8[>..] = [];
                data.push('{');
                json_codec::jb_str(data, "status", if latest.status == qr_login_repo::STATUS_CANCELLED { "cancelled" } else { "expired" }, false);
                data.push('}');
                ok(out, data[..]);
                return;
            }
        }
        fail(out, 409, ERR_STATE, "ticket is not claimable");
        return;
    }
    var u = types::UserRecord { .. };
    if row.authorizer_user_id.len == 0 || !chat_repo::find_user(db, app.app_key[..], row.authorizer_user_id[..], u) {
        fail(out, 403, ERR_ACCOUNT, "account cannot authorize");
        return;
    }
    if chat_repo::is_user_banned(db, app.app_key[..], u.user_id[..]) {
        fail(out, 403, 11010, "user banned");
        return;
    }
    var device_id: u8[>..] = [];
    device_id.append("qr-");
    if row.ticket_id.len >= 8 { device_id.append(row.ticket_id[..8]); }
    else { device_id.append(row.ticket_id[..]); }
    var tok: u8[>..] = [];
    var sid: u8[>..] = [];
    if !auth_service::issue_user_session(db, app, u.user_id[..], u.user_type, device_id[..], "desktop",
                                         row.device_name[..], now, tok, sid) {
        fail(out, 500, 18000, "session issue failed");
        return;
    }
    var addr: u8[>..] = [];
    if !qr_login_repo::find_wallet_address(db, app.app_key[..], u.user_id[..], addr) {
        addr.clear();
        if u.login_account.len > 0 { addr.append(u.login_account[..]); }
    }
    var data: u8[>..] = [];
    data.push('{');
    json_codec::jb_str(data, "status", "authorized", false);
    json_codec::jb_str(data, "user_id", u.user_id[..], true);
    json_codec::jb_str(data, "nickname", u.nickname[..], true);
    json_codec::jb_str(data, "avatar", u.user_portrait[..], true);
    json_codec::jb_str(data, "address", addr[..], true);
    json_codec::jb_str(data, "authorization", tok[..], true);
    json_codec::jb_str(data, "kchat_token", tok[..], true);
    json_codec::jb_str(data, "session_id", sid[..], true);
    data.push('}');
    committed = kboot_orm::db_commit(db).is_ok();
    if !committed {
        fail(out, 500, 18000, "qr login commit failed");
        return;
    }
    ok(out, data[..]);
}

fn poll_ticket(db: const kboot_orm::Db&, app: const types::AppInfo&, ticket_id: const u8[:],
               poll_secret: const u8[:], cancel: bool, now: i64, out: Reply&) {
    if !valid_ticket_id(ticket_id) || !valid_secret(poll_secret) {
        fail(out, 400, ERR_GONE, "ticket_id and poll_secret required");
        return;
    }
    var row = qr_login_repo::TicketRow { .. };
    if !qr_login_repo::find_ticket(db, app.app_key[..], ticket_id, row) {
        fail(out, 404, ERR_GONE, "ticket not found");
        return;
    }
    var got: u8[>..] = [];
    token::sha1_hex(poll_secret, got);
    if !token::const_time_eq(got[..], row.poll_secret_hash[..]) {
        let fails = note_secret_fail(ticket_id);
        if fails >= 5 { let _ = qr_login_repo::cas_void(db, app.app_key[..], ticket_id); }
        fail(out, 403, ERR_SECRET, "invalid poll secret");
        return;
    }
    clear_secret_fail(ticket_id);
    if cancel {
        if row.status == qr_login_repo::STATUS_PENDING || row.status == qr_login_repo::STATUS_SCANNED {
            if row.expires_time <= now {
                var data: u8[>..] = [];
                data.push('{');
                json_codec::jb_str(data, "status", "expired", false);
                data.push('}');
                ok(out, data[..]);
                return;
            }
            if !qr_login_repo::cas_cancel_open(db, app.app_key[..], ticket_id, now) {
                fail(out, 409, ERR_STATE, "ticket cannot be cancelled");
                return;
            }
            var data: u8[>..] = [];
            data.push('{');
            json_codec::jb_str(data, "status", "cancelled", false);
            data.push('}');
            ok(out, data[..]);
            return;
        }
        if row.status == qr_login_repo::STATUS_CANCELLED {
            var data: u8[>..] = [];
            data.push('{');
            json_codec::jb_str(data, "status", "cancelled", false);
            data.push('}');
            ok(out, data[..]);
            return;
        }
        fail(out, 409, ERR_STATE, "ticket cannot be cancelled");
        return;
    }
    if row.expires_time <= now {
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "status", "expired", false);
        data.push('}');
        ok(out, data[..]);
        return;
    }
    if row.status == qr_login_repo::STATUS_CANCELLED {
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "status", "cancelled", false);
        data.push('}');
        ok(out, data[..]);
        return;
    }
    if row.status == qr_login_repo::STATUS_PENDING {
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "status", "pending", false);
        data.push('}');
        ok(out, data[..]);
        return;
    }
    if row.status == qr_login_repo::STATUS_SCANNED {
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "status", "scanned", false);
        data.push('}');
        ok(out, data[..]);
        return;
    }
    if row.status == qr_login_repo::STATUS_CONSUMED {
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "status", "expired", false);
        json_codec::jb_str(data, "reason", "already_claimed", true);
        data.push('}');
        ok(out, data[..]);
        return;
    }
    if row.status == qr_login_repo::STATUS_AUTHORIZED {
        claim_authorized(db, app, row, now, out);
        return;
    }
    fail(out, 409, ERR_STATE, "ticket status is not allowed");
}

fn scan_ticket(db: const kboot_orm::Db&, app_key: const u8[:], me: const u8[:],
               ticket_id: const u8[:], now: i64, out: Reply&) {
    if !valid_ticket_id(ticket_id) {
        fail(out, 404, ERR_GONE, "ticket not found");
        return;
    }
    var row = qr_login_repo::TicketRow { .. };
    if !qr_login_repo::find_ticket(db, app_key, ticket_id, row) || row.expires_time <= now {
        fail(out, 404, ERR_GONE, "ticket not found or expired");
        return;
    }
    if row.status == qr_login_repo::STATUS_SCANNED && row.scanned_by_user_id[..] == me {
        var data: u8[>..] = [];
        fill_scan_json(row, now, data);
        ok(out, data[..]);
        return;
    }
    if row.status == qr_login_repo::STATUS_SCANNED {
        fail(out, 409, ERR_OTHER, "ticket already scanned by another account");
        return;
    }
    if row.status >= qr_login_repo::STATUS_AUTHORIZED {
        fail(out, 409, ERR_STATE, "ticket is no longer scannable");
        return;
    }
    if row.status != qr_login_repo::STATUS_PENDING {
        fail(out, 409, ERR_STATE, "ticket is no longer scannable");
        return;
    }
    if !qr_login_repo::cas_scan(db, app_key, ticket_id, me, now) {
        var latest = qr_login_repo::TicketRow { .. };
        if !qr_login_repo::find_ticket(db, app_key, ticket_id, latest) || latest.expires_time <= now {
            fail(out, 404, ERR_GONE, "ticket not found or expired");
            return;
        }
        if latest.status == qr_login_repo::STATUS_SCANNED && latest.scanned_by_user_id[..] == me {
            var data: u8[>..] = [];
            fill_scan_json(latest, now, data);
            ok(out, data[..]);
            return;
        }
        if latest.status == qr_login_repo::STATUS_SCANNED {
            fail(out, 409, ERR_OTHER, "ticket already scanned by another account");
            return;
        }
        fail(out, 409, ERR_STATE, "ticket is no longer scannable");
        return;
    }
    if !qr_login_repo::find_ticket(db, app_key, ticket_id, row) {
        fail(out, 500, 18000, "db error");
        return;
    }
    var data: u8[>..] = [];
    fill_scan_json(row, now, data);
    ok(out, data[..]);
}

fn authorize_ticket(db: const kboot_orm::Db&, app_key: const u8[:], me: const u8[:], sid: const u8[:],
                    ticket_id: const u8[:], now: i64, out: Reply&) {
    if !valid_ticket_id(ticket_id) {
        fail(out, 404, ERR_GONE, "ticket not found");
        return;
    }
    var row = qr_login_repo::TicketRow { .. };
    if !qr_login_repo::find_ticket(db, app_key, ticket_id, row) || row.expires_time <= now {
        fail(out, 404, ERR_GONE, "ticket not found or expired");
        return;
    }
    if row.scanned_by_user_id[..] != me {
        fail(out, 409, ERR_OTHER, "ticket scanned by another account");
        return;
    }
    if row.status != qr_login_repo::STATUS_SCANNED {
        fail(out, 409, ERR_STATE, "ticket cannot be authorized");
        return;
    }
    if !qr_login_repo::cas_authorize(db, app_key, ticket_id, me, sid, now) {
        var latest = qr_login_repo::TicketRow { .. };
        if qr_login_repo::find_ticket(db, app_key, ticket_id, latest) && latest.scanned_by_user_id[..] != me {
            fail(out, 409, ERR_OTHER, "ticket scanned by another account");
            return;
        }
        fail(out, 409, ERR_STATE, "ticket cannot be authorized");
        return;
    }
    var data: u8[>..] = [];
    data.push('{');
    json_codec::jb_str(data, "status", "authorized", false);
    json_codec::jb_str(data, "user_id", me, true);
    json_codec::jb_i64(data, "expires_time", row.expires_time, true);
    data.push('}');
    ok(out, data[..]);
}

fn cancel_ticket(db: const kboot_orm::Db&, app_key: const u8[:], me: const u8[:],
                 ticket_id: const u8[:], now: i64, out: Reply&) {
    if !valid_ticket_id(ticket_id) {
        fail(out, 404, ERR_GONE, "ticket not found");
        return;
    }
    var row = qr_login_repo::TicketRow { .. };
    if !qr_login_repo::find_ticket(db, app_key, ticket_id, row) || row.expires_time <= now {
        fail(out, 404, ERR_GONE, "ticket not found or expired");
        return;
    }
    if row.scanned_by_user_id.len == 0 || row.scanned_by_user_id[..] != me {
        fail(out, 409, ERR_OTHER, "ticket scanned by another account");
        return;
    }
    if row.status >= qr_login_repo::STATUS_AUTHORIZED {
        fail(out, 409, ERR_STATE, "ticket cannot be cancelled");
        return;
    }
    if row.status != qr_login_repo::STATUS_PENDING && row.status != qr_login_repo::STATUS_SCANNED {
        fail(out, 409, ERR_STATE, "ticket cannot be cancelled");
        return;
    }
    if !qr_login_repo::cas_cancel_scanned(db, app_key, ticket_id, me, now) {
        fail(out, 409, ERR_STATE, "ticket cannot be cancelled");
        return;
    }
    var data: u8[>..] = [];
    data.push('{');
    json_codec::jb_str(data, "status", "cancelled", false);
    data.push('}');
    ok(out, data[..]);
}
