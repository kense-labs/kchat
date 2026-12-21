// Infrastructure ID & Secret Generator (OS CSPRNG + Environment Secret Lookup).

namespace id_gen;

import std;
import os;

const ALNUM = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";

fn rand_alnum(n: i64, out: u8[>..]&) {
    var rnd: u8[>..] = [];
    rnd.resize(n, 0);
    let _ = random_bytes(rnd[..]);
    for i in n {
        out.push(ALNUM[(rnd[i] as i64) % 62]);
    }
}

fn generate_msg_id(ts_ms: i64, channel_type: i32, out: u8[>..]&) {
    var r: u8[>..] = [];
    rand_alnum(6, r);
    format(out, ts_ms, channel_type, r[..]);
}

fn admin_jwt_secret(out: u8[>..]&) {
    out.clear();
    var env_sec: u8[>..] = [];
    if env("KCHAT_ADMIN_SECRET", env_sec) && env_sec.len > 0 {
        out.append(env_sec[..]);
    } else {
        out.append("kchat-dev-secret");
    }
}

fn internal_api_secret(out: u8[>..]&) {
    out.clear();
    var env_sec: u8[>..] = [];
    if env("KCHAT_INTERNAL_SECRET", env_sec) && env_sec.len > 0 {
        out.append(env_sec[..]);
    } else {
        out.append("kchat-local-internal-v2");
    }
}

fn token_ttl_ms() -> i64 {
    var env_ttl: u8[>..] = [];
    if env("KCHAT_TOKEN_TTL_MS", env_ttl) && env_ttl.len > 0 {
        var v: i64 = 0;
        var ok = true;
        for c in env_ttl {
            if c < '0' || c > '9' { ok = false; break; }
            v = v * 10 + (c - '0');
        }
        if ok && v >= 1000 { return v; }
    }
    return 30 * 86400 * 1000;
}
