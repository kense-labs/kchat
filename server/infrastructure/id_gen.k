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
