// Pure QR desktop-login rules. Zero I/O.

namespace qr_login;

import std;

const STATUS_PENDING: i64 = 0;
const STATUS_SCANNED: i64 = 1;
const STATUS_AUTHORIZED: i64 = 2;
const STATUS_CONSUMED: i64 = 3;
const STATUS_CANCELLED: i64 = 4;
const TTL_MS: i64 = 120000;
const TICKET_LEN: i64 = 24;
const SECRET_LEN: i64 = 24;
const PAYLOAD_MAX: i64 = 154;
const LINK_PREFIX: const u8[:] = "kchat://qr-login/";

fn alnum_byte(c: u8) -> bool
    ensures letters: result == ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z'))
{
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

fn origin_byte(c: u8) -> bool {
    return alnum_byte(c) || c == ':' || c == '.' || c == '/' || c == '-';
}

fn valid_ticket_id(ticket_id: const u8[:]) -> bool {
    if ticket_id.len != 24 { return false; }
    for c in ticket_id {
        if !alnum_byte(c) { return false; }
    }
    return true;
}

fn valid_secret(secret: const u8[:]) -> bool {
    if secret.len != 24 { return false; }
    for c in secret {
        if !alnum_byte(c) { return false; }
    }
    return true;
}

fn sanitize_origin(raw: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var end = raw.len;
    while end > 0 && raw[end - 1] == '/'
        invariant 0 <= end && end <= raw.len
        decreases end
    {
        end -= 1;
    }
    if end == 0 { return false; }
    for i in end {
        if !origin_byte(raw[i]) { out.clear(); return false; }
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

fn payload_size_ok(n: i64) -> bool
    ensures bounded: result == (n > 0 && n <= 154)
{
    return n > 0 && n <= 154;
}

fn payload_fits(ticket_id: const u8[:], origin: const u8[:]) -> bool {
    return payload_size_ok(LINK_PREFIX.len + ticket_id.len + 3 + origin.len);
}

fn build_payload(ticket_id: const u8[:], origin: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if !valid_ticket_id(ticket_id) || origin.len == 0 || !payload_fits(ticket_id, origin) { return false; }
    out.append(LINK_PREFIX);
    out.append(ticket_id);
    out.append("?s=");
    out.append(origin);
    return out.len == LINK_PREFIX.len + ticket_id.len + 3 + origin.len;
}

fn expired(expires_time: i64, now: i64) -> bool
    ensures exact: result == (expires_time <= now)
{
    return expires_time <= now;
}

fn open_status(status: i64) -> bool
    ensures exact: result == (status == 0 || status == 1)
{
    return status == STATUS_PENDING || status == STATUS_SCANNED;
}

fn may_scan(status: i64, same_scanner: bool) -> bool
    ensures pending_ok: status != 0 || result
    ensures repeat_ok: !(status == 1 && same_scanner) || result
{
    if status == STATUS_PENDING { return true; }
    return status == STATUS_SCANNED && same_scanner;
}

fn may_authorize(status: i64, same_scanner: bool) -> bool
    ensures exact: result == (status == 1 && same_scanner)
{
    return status == STATUS_SCANNED && same_scanner;
}

fn may_direct_authorize(status: i64, scanned_empty: bool) -> bool
    ensures exact: result == (status == 0 && scanned_empty)
{
    return status == STATUS_PENDING && scanned_empty;
}

fn may_claim(status: i64) -> bool
    ensures exact: result == (status == 2)
{
    return status == STATUS_AUTHORIZED;
}

fn may_phone_cancel(status: i64, same_scanner: bool) -> bool
    ensures exact: result == ((status == 0 || status == 1) && same_scanner)
{
    return open_status(status) && same_scanner;
}
