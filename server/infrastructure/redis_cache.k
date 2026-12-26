// One client per reactor. Never copy a connected Client or share it across
// threads. The database remains authoritative on any cache miss or error.
namespace redis_cache;

import std;
import time;
import net;
import net.resp;

const MAX_VALUE_BYTES: i64 = 1048576;
const MAX_KEY_BYTES: i64 = 1024;
const MAX_TTL_SECONDS: i64 = 86400;
const MAX_TIMEOUT_MS: i64 = 250;
const DEFAULT_TIMEOUT_MS: i32 = 25;

struct Stats {
    hits: i64 = 0,
    misses: i64 = 0,
    writes: i64 = 0,
    deletes: i64 = 0,
    errors: i64 = 0,
    skipped: i64 = 0,
    connections: i64 = 0,
}

struct Client {
    enabled: bool = false,
    fd: i64 = -1,
    ip: u8[..64] = "",
    port: i32 = 6379,
    prefix: u8[..128] = "kchat:",
    timeout_ms: i32 = DEFAULT_TIMEOUT_MS,
    retry_at_ms: i64 = 0,
    delay_ms: i64 = 0,
    stats: Stats = Stats { .. },
}

fn valid_write(size: i64, ttl_seconds: i64) -> bool
    ensures safe_size: !result || (size >= 0 && size <= MAX_VALUE_BYTES)
    ensures expires: !result || (ttl_seconds >= 1 && ttl_seconds <= MAX_TTL_SECONDS)
    ensures accept: size < 0 || size > MAX_VALUE_BYTES || ttl_seconds < 1 || ttl_seconds > MAX_TTL_SECONDS || result
{
    return size >= 0 && size <= MAX_VALUE_BYTES && ttl_seconds >= 1 && ttl_seconds <= MAX_TTL_SECONDS;
}

fn next_delay(previous: i64) -> i64
    ensures bounded: result >= 250 && result <= 8000
    ensures increases: previous < 250 || previous >= 8000 || result > previous
    ensures cap: previous < 4000 || result == 8000
{
    if previous < 250 { return 250; }
    if previous >= 4000 { return 8000; }
    return previous * 2;
}

fn remaining_ms(elapsed: i64, budget: i32) -> i32
    ensures bounded: result >= 0 && result <= MAX_TIMEOUT_MS
    ensures expired: elapsed < budget || result == 0
    ensures exact: elapsed < 0 || elapsed >= budget || budget > MAX_TIMEOUT_MS || result + elapsed == budget
{
    if elapsed < 0 || elapsed >= budget || budget > MAX_TIMEOUT_MS { return 0; }
    return (budget - elapsed) as! i32;
}

fn now_ms() -> i64 { return time::monotonic_ns() / 1000000; }

fn drop_socket(c: Client&) {
    if c.fd > 0 { net::close(c.fd); }
    c.fd = -1;
}

fn close(c: Client&) {
    drop_socket(c);
    c.enabled = false;
}

// Resolve K3s service names once, before the reactor starts. No request invokes
// a blocking resolver. Prefer a numeric Service IP where startup DNS is costly.
fn init(c: Client&) -> bool {
    close(c);
    c = Client { .. };
    var host: u8[>..] = [];
    if !env("KCHAT_REDIS_HOST", host) || host.len == 0 || host.len > 253 { return false; }
    var port: u8[>..] = [];
    if env("KCHAT_REDIS_PORT", port) && port.len > 0 {
        let n, ok = parse_int(port[..]);
        if !ok || n < 1 || n > 65535 { return false; }
        c.port = n as! i32;
    }
    var timeout: u8[>..] = [];
    if env("KCHAT_REDIS_TIMEOUT_MS", timeout) && timeout.len > 0 {
        let n, ok = parse_int(timeout[..]);
        if !ok || n < 1 || n > MAX_TIMEOUT_MS { return false; }
        c.timeout_ms = n as! i32;
    }
    var prefix: u8[>..] = [];
    if env("KCHAT_REDIS_PREFIX", prefix) && prefix.len > 0 {
        if prefix[prefix.len-1] != ':' { prefix.push(':'); }
        if prefix.len > 128 { return false; }
        c.prefix.clear();
        c.prefix.append(prefix[..]);
    }
    var ips: u8[>..] = [];
    if !net::resolve(host[..], ips) { return false; }
    let end = find(ips[..], "\n");
    if end <= 0 || end > 64 { return false; }
    c.ip.append(ips[..end]);
    c.enabled = true;
    return true;
}

fn failed(c: Client&) -> bool {
    drop_socket(c);
    c.stats.errors += 1;
    c.delay_ms = next_delay(c.delay_ms);
    c.retry_at_ms = now_ms() + c.delay_ms;
    return false;
}

// AUTH and the requested operation use one monotonic deadline, even on
// fragmented replies. Do not retry an ambiguous write or reuse its stream.
fn exchange(c: const Client&, start: i64, wire: const u8[:], data: u8[>..]&, frame: resp::RespFrame&) -> bool {
    var sent: i64 = 0;
    while sent < wire.len {
        let left = remaining_ms(now_ms() - start, c.timeout_ms);
        if left == 0 { return false; }
        let n = net::write_some(c.fd, wire[sent..]);
        if n < 0 { return false; }
        if n == 0 {
            if net::poll_multi(c.fd, 2, 0, 0, left) != 1 { return false; }
        } else { sent += n; }
    }
    data.clear();
    let max_wire = MAX_VALUE_BYTES + 12;
    while data.len < max_wire {
        let left = remaining_ms(now_ms() - start, c.timeout_ms);
        if left == 0 { return false; }
        let chunk = if max_wire - data.len > 65536 { 65536 } else { max_wire - data.len };
        let n = net::read_some(c.fd, data, chunk);
        if n == -2 {
            if net::poll_read(c.fd, left) != 1 { return false; }
            continue;
        }
        if n <= 0 { return false; }
        if data[0] != '$' && data[0] != '+' && data[0] != ':' { return false; }
        // Bound numeric headers before passing them to the RESP parser.
        // A 1 MiB bulk length takes at most seven digits.
        let eol = resp::find_crlf(data[..], 1);
        if eol < 0 {
            if data.len >= 10 { return false; }
            continue;
        }
        if eol > 8 { return false; }
        if data[0] == '$' {
            var size: i64 = 0;
            if !resp::parse_i64_line(data[..], 1, eol, size) || size < -1 || size > MAX_VALUE_BYTES { return false; }
            if size >= 0 && data.len < eol + 4 + size { continue; }
        }
        frame = resp::decode_frame(data[..], 0);
        return frame.ok && frame.next_pos == data.len && remaining_ms(now_ms() - start, c.timeout_ms) > 0;
    }
    return false;
}

fn open_socket(c: Client&, start: i64) -> bool {
    if c.fd > 0 { return true; }
    let left = remaining_ms(now_ms() - start, c.timeout_ms);
    if left == 0 { return false; }
    c.fd = net::connect_ip(c.ip[..], c.port, left);
    if c.fd <= 0 { return false; }
    c.stats.connections += 1;
    var password: u8[>..] = [];
    if env("KCHAT_REDIS_PASSWORD", password) && password.len > 0 {
        var wire: u8[>..] = [];
        resp::encode_cmd(["AUTH", password[..]], wire);
        var answer: u8[>..] = [];
        var frame = resp::RespFrame { .. };
        if !exchange(c, start, wire[..], answer, frame) || answer[..] != "+OK\r\n" { return false; }
    }
    return true;
}

fn command(c: Client&, verb: const u8[:], key: const u8[:], value: const u8[:], ttl_seconds: i64, out: u8[>..]&) -> bool {
    out.clear();
    let start = now_ms();
    if !c.enabled || key.len == 0 || key.len > MAX_KEY_BYTES || start < c.retry_at_ms ||
       (verb != "GET" && verb != "SET" && verb != "DEL") ||
       (verb == "SET" && !valid_write(value.len, ttl_seconds)) {
        c.stats.skipped += 1;
        return false;
    }
    if !open_socket(c, start) { return failed(c); }
    var wire: u8[>..] = [];
    let scoped_key = str(c.prefix[..], key);
    if verb == "SET" {
        let ttl = str(ttl_seconds);
        resp::encode_cmd(["SET", scoped_key, value, "EX", ttl], wire);
    } else {
        resp::encode_cmd([verb, scoped_key], wire);
    }
    var data: u8[>..] = [];
    var frame = resp::RespFrame { .. };
    if !exchange(c, start, wire[..], data, frame) { return failed(c); }
    if verb == "GET" {
        if frame.kind == resp::RESP_BULK {
            out.append(data[frame.str_off..frame.str_off+frame.str_len]);
            c.stats.hits += 1;
        } else if frame.kind == resp::RESP_NULL { c.stats.misses += 1; }
        else { return failed(c); }
    } else if verb == "SET" && data[..] == "+OK\r\n" {
        c.stats.writes += 1;
    } else if verb == "DEL" && frame.kind == resp::RESP_INT && (frame.int_val == 0 || frame.int_val == 1) {
        c.stats.deletes += 1;
    } else { return failed(c); }
    c.delay_ms = 0;
    c.retry_at_ms = 0;
    return frame.kind != resp::RESP_NULL;
}

fn get(c: Client&, key: const u8[:], out: u8[>..]&) -> bool {
    return command(c, "GET", key, "", 0, out);
}

fn set(c: Client&, key: const u8[:], value: const u8[:], ttl_seconds: i64) -> bool {
    var out: u8[>..] = [];
    return command(c, "SET", key, value, ttl_seconds, out);
}

fn del(c: Client&, key: const u8[:]) -> bool {
    var out: u8[>..] = [];
    return command(c, "DEL", key, "", 0, out);
}
