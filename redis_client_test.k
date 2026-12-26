// Use only a disposable password-protected loopback Redis. The dedicated test
// variables deliberately ignore any existing cluster endpoint and credentials.
import std;
import net;
import time;
import server.infrastructure.redis_cache;

struct Fixture {
    cache: redis_cache::Client = redis_cache::Client { .. },
}

fn check_limits() {
    assert(redis_cache::valid_write(0, 1));
    assert(redis_cache::valid_write(1048576, 86400));
    assert(!redis_cache::valid_write(1048577, 1));
    assert(!redis_cache::valid_write(1, 0));
    assert(!redis_cache::valid_write(1, 86401));
    assert(redis_cache::next_delay(0) == 250 && redis_cache::next_delay(250) == 500);
    assert(redis_cache::next_delay(8000) == 8000);
    assert(redis_cache::remaining_ms(22, 25) == 3 && redis_cache::remaining_ms(25, 25) == 0);
    var c = redis_cache::Client { .. };
    var out: u8[>..] = [];
    out.append("old contents");
    assert(!redis_cache::get(c, "disabled", out) && out.len == 0);
    assert(!redis_cache::set(c, "disabled", "", 1) && c.stats.connections == 0);
    assert(setenv("KCHAT_REDIS_HOST", ""));
    assert(!redis_cache::init(c));
    assert(setenv("KCHAT_REDIS_HOST", "127.0.0.1"));
    assert(setenv("KCHAT_REDIS_PORT", "0"));
    assert(!redis_cache::init(c));
    assert(setenv("KCHAT_REDIS_PORT", "65536"));
    assert(!redis_cache::init(c));
    assert(setenv("KCHAT_REDIS_PORT", "6379"));
    assert(setenv("KCHAT_REDIS_TIMEOUT_MS", "0"));
    assert(!redis_cache::init(c));
}

fn check_deadline(c: redis_cache::Client&) {
    // A loopback listener accepts the TCP handshake but never sends a reply.
    let sock = net::listen_tcp("127.0.0.1", 0);
    assert(sock > 0);
    let port = c.port;
    c.port = net::local_port(sock);
    assert(c.port > 0 && c.port != port);
    c.timeout_ms = 15;
    var out: u8[>..] = [];
    let start = time::monotonic_ns();
    assert(!redis_cache::get(c, "blocked", out));
    let elapsed = (time::monotonic_ns() - start) / 1000000;
    assert(elapsed < 200 && c.stats.errors == 1 && c.delay_ms == 250 && c.fd < 0);
    assert(!redis_cache::get(c, "retry", out));
    assert(c.stats.connections == 1 && c.stats.skipped == 1);
    net::close(sock);
    c.port = port;
    c.timeout_ms = 100;
    sleep_ms(270);
    assert(!redis_cache::get(c, "absent", out));
    assert(c.stats.misses == 1 && c.stats.connections == 2 && c.delay_ms == 0 && c.retry_at_ms == 0);
    print("stalled Redis time ms=", elapsed, ", immediate retry skipped, recovery passed\n");
}

fn main() {
    check_limits();
    var port: u8[>..] = [];
    var password: u8[>..] = [];
    assert(env("KCHAT_REDIS_TEST_PORT", port) && env("KCHAT_REDIS_TEST_PASSWORD", password));
    let n, ok = parse_int(port[..]);
    assert(ok && n > 1024 && n <= 65535 && n != 6379 && password.len > 0);
    assert(setenv("KCHAT_REDIS_HOST", "127.0.0.1"));
    assert(setenv("KCHAT_REDIS_PORT", port[..]));
    assert(setenv("KCHAT_REDIS_TIMEOUT_MS", "100"));
    assert(setenv("KCHAT_REDIS_PREFIX", "kchat-test"));
    assert(setenv("KCHAT_REDIS_PASSWORD", "invalid-test-password"));
    var f = Fixture { .. };
    var out: u8[>..] = [];
    assert(redis_cache::init(f.cache) && f.cache.prefix[..] == "kchat-test:");
    assert(!redis_cache::get(f.cache, "missing", out) && f.cache.stats.errors == 1 && f.cache.fd < 0);
    assert(setenv("KCHAT_REDIS_PASSWORD", password[..]));
    assert(redis_cache::init(f.cache));
    defer redis_cache::close(f.cache);
    let key = "a\r\nb\0key";
    let value = "x\0y\r\n$-1\r\nend";
    assert(!redis_cache::get(f.cache, key, out) && out.len == 0);
    assert(redis_cache::set(f.cache, key, value, 10));
    assert(redis_cache::get(f.cache, key, out) && out[..] == value);
    assert(redis_cache::set(f.cache, "empty", "", 10));
    assert(redis_cache::get(f.cache, "empty", out) && out.len == 0);
    assert(f.cache.stats.connections == 1 && f.cache.stats.hits == 2 && f.cache.stats.misses == 1);
    assert(f.cache.stats.writes == 2 && f.cache.stats.errors == 0);
    assert(setenv("KCHAT_REDIS_PREFIX", "other:"));
    var other = redis_cache::Client { .. };
    assert(redis_cache::init(other));
    defer redis_cache::close(other);
    check_deadline(other);
    assert(!redis_cache::get(other, key, out) && other.stats.misses == 2);
    assert(redis_cache::set(other, key, "alternate", 10));
    assert(redis_cache::get(f.cache, key, out) && out[..] == value);
    assert(redis_cache::del(f.cache, key));
    assert(!redis_cache::get(f.cache, key, out) && out.len == 0 && f.cache.stats.deletes == 1);
    assert(redis_cache::get(other, key, out) && out[..] == "alternate");
    var big: u8[>..] = [];
    big.resize(1048576, 42);
    big[0] = 0;
    big[1048575] = 255;
    assert(redis_cache::set(f.cache, "large", big[..], 10));
    assert(redis_cache::get(f.cache, "large", out) && out[..] == big[..]);
    big.push(1);
    assert(!redis_cache::set(f.cache, "large", big[..], 10));
    assert(!redis_cache::set(f.cache, "bad", "value", 0));
    assert(!redis_cache::set(f.cache, "", "value", 10));
    assert(f.cache.stats.skipped == 3 && f.cache.stats.connections == 1);
    assert(redis_cache::set(f.cache, "ttl", "temporary", 1));
    assert(redis_cache::get(f.cache, "ttl", out) && out[..] == "temporary");
    sleep_ms(1100);
    assert(!redis_cache::get(f.cache, "ttl", out) && out.len == 0 && f.cache.stats.errors == 0);
    let start = time::monotonic_ns();
    for i in 500 { assert(redis_cache::get(other, key, out) && out[..] == "alternate"); }
    print("persistent localhost Redis 500 hits ns/get=", (time::monotonic_ns() - start)/500, "\n");
    assert(other.stats.hits == 501 && other.stats.connections == 2);
    redis_cache::close(other);
    assert(!other.enabled && other.fd < 0 && !redis_cache::get(other, key, out) && out.len == 0);
    print("redis_client_test passed\n");
}
