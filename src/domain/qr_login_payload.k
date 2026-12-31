// Pure QR desktop-login payload helpers. Zero I/O.

namespace qr_login_payload;

import std;

const LINK_PREFIX: const u8[:] = "kchat://qr-login/";
const TICKET_LEN: i64 = 24;
const PAYLOAD_MAX: i64 = 154;
const TTL_MS: i64 = 120000;

fn alnum_byte(c: u8) -> bool
    ensures letters: result == ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z'))
{
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

fn origin_byte(c: u8) -> bool {
    return alnum_byte(c) || c == ':' || c == '.' || c == '/' || c == '-';
}

fn payload_len_ok(n: i64) -> bool
    ensures bounded: result == (n > 0 && n <= PAYLOAD_MAX)
    ensures reject: !result == (n <= 0 || n > PAYLOAD_MAX)
{
    return n > 0 && n <= PAYLOAD_MAX;
}

fn valid_ticket(ticket_id: const u8[:], min_len: i64, max_len: i64) -> bool {
    if ticket_id.len < min_len || ticket_id.len > max_len { return false; }
    var i: i64 = 0;
    while i < ticket_id.len
        invariant 0 <= i && i <= ticket_id.len
        decreases ticket_id.len - i
    {
        if !alnum_byte(ticket_id[i]) { return false; }
        i += 1;
    }
    return true;
}

fn valid_origin_chars(origin: const u8[:]) -> bool {
    if origin.len == 0 { return false; }
    var i: i64 = 0;
    while i < origin.len
        invariant 0 <= i && i <= origin.len
        decreases origin.len - i
    {
        if !origin_byte(origin[i]) { return false; }
        i += 1;
    }
    return origin[origin.len - 1] != '/';
}

fn build_payload(ticket_id: const u8[:], server_origin: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if !valid_ticket(ticket_id, 1, 32) || !valid_origin_chars(server_origin) { return false; }
    let n = LINK_PREFIX.len + ticket_id.len + 3 + server_origin.len;
    if !payload_len_ok(n) { return false; }
    out.append(LINK_PREFIX);
    out.append(ticket_id);
    out.append("?s=");
    out.append(server_origin);
    return out.len == n;
}

fn parse_payload(text: const u8[:], ticket_out: u8[>..]&, origin_out: u8[>..]&) -> bool {
    ticket_out.clear();
    origin_out.clear();
    if text.len < LINK_PREFIX.len + TICKET_LEN { return false; }
    if text[..LINK_PREFIX.len] != LINK_PREFIX { return false; }
    let rest = text[LINK_PREFIX.len..];
    if rest.len < TICKET_LEN { return false; }
    if !valid_ticket(rest[..TICKET_LEN], TICKET_LEN, TICKET_LEN) { return false; }
    ticket_out.append(rest[..TICKET_LEN]);
    if rest.len == TICKET_LEN { return true; }
    if rest.len < TICKET_LEN + 3 || rest[TICKET_LEN..TICKET_LEN + 3] != "?s=" {
        ticket_out.clear();
        return false;
    }
    let origin = rest[TICKET_LEN + 3..];
    if origin.len == 0 || !valid_origin_chars(origin) {
        ticket_out.clear();
        return false;
    }
    origin_out.append(origin);
    return true;
}

fn ascii_lower(c: u8) -> u8 {
    return if c >= 'A' && c <= 'Z' { c + 32 } else { c };
}

fn starts_fold(s: const u8[:], prefix: const u8[:]) -> bool {
    if s.len < prefix.len { return false; }
    for i in prefix.len {
        if ascii_lower(s[i]) != prefix[i] { return false; }
    }
    return true;
}

fn normalize_origin(raw: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var s = raw;
    var trim_n: i64 = 0;
    while s.len > 0 && s[s.len - 1] == '/' && trim_n < 8
        invariant 0 <= trim_n && trim_n <= 8
        decreases 8 - trim_n
    {
        s = s[..s.len - 1];
        trim_n += 1;
    }
    if s.len == 0 { return false; }
    let scheme_end = find(s, "://");
    if scheme_end <= 0 { return false; }
    for k in scheme_end { out.push(ascii_lower(s[k])); }
    out.append("://");
    let host_full = s[scheme_end + 3..];
    if host_full.len == 0 { out.clear(); return false; }
    let slash = find(host_full, "/");
    let host = if slash >= 0 { host_full[..slash] } else { host_full };
    let path = if slash >= 0 { host_full[slash..] } else { host_full[host_full.len..] };
    if host.len == 0 { out.clear(); return false; }
    if path.len > 0 && path != "/" { out.clear(); return false; }
    var host_out: u8[>..] = [];
    for c in host { host_out.push(ascii_lower(c)); }
    if starts_fold(s, "https") && host_out.len > 4 && host_out[host_out.len - 4..] == ":443" {
        host_out.resize(host_out.len - 4, 0);
    } else if starts_fold(s, "http") && !starts_fold(s, "https") && host_out.len > 3 && host_out[host_out.len - 3..] == ":80" {
        host_out.resize(host_out.len - 3, 0);
    }
    if host_out.len == 0 { out.clear(); return false; }
    out.append(host_out[..]);
    return true;
}

fn same_origin(a: const u8[:], b: const u8[:]) -> bool {
    var na: u8[>..] = [];
    var nb: u8[>..] = [];
    if !normalize_origin(a, na) || !normalize_origin(b, nb) { return false; }
    return na[..] == nb[..];
}

fn verify_code(ticket_id: const u8[:], out: u8[>..]&) {
    out.clear();
    var h: u64 = 2166136261;
    for b in ticket_id {
        h = ((h ^ b) * 16777619) & 0xffffffff;
    }
    let n = h % 1000000;
    var digits: u8[6] = [0; 6];
    var v = n;
    var i: i64 = 5;
    while i >= 0
        invariant i >= -1 && i <= 5
        decreases i + 1
    {
        digits[i] = '0' + ((v % 10) as! u8);
        v = v / 10;
        i -= 1;
    }
    out.push(digits[0]);
    out.push(digits[1]);
    out.push(digits[2]);
    out.push(' ');
    out.push(digits[3]);
    out.push(digits[4]);
    out.push(digits[5]);
}
