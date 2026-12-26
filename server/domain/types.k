// KChat Server Domain Types, Message Type Constants & Pure Invariants (Zero I/O).

namespace types;

import std;

const KCHAT_VERSION   = "0.2.14";
const DEFAULT_APP_KEY = "kchat";
const DEFAULT_ALIAS   = "100001";
const DEFAULT_GW_HOST = "127.0.0.1:9000";
const DEFAULT_GW_URL  = "http://127.0.0.1:9000";

const MSG_TEXT        = "kchat:text";
const MSG_IMG         = "kchat:img";
const MSG_FILE        = "kchat:file";
const MSG_RECALL      = "kchat:recall";
const MSG_RECALL_INFO = "kchat:recallinfo";
const MSG_STREAM      = "kchat:stream";
const MSG_ONLINE      = "kchat:online";
const MSG_SYS         = "kchat:sys";
const MSG_MERGE       = "kchat:merge";

root struct AppInfo {
    id:             i64 = 0,
    app_key:        u8[>..] = [],
    app_name:       u8[>..] = [],
    app_secret:     u8[>..] = [],
    app_secure_key: u8[>..] = [],
    app_type:       i32 = 0,
    app_status:     i32 = 0,
    alias:          u8[>..] = [],
    ws_url:         u8[>..] = [],
    api_url:        u8[>..] = [],
    app_url:        u8[>..] = [],
    max_user_count: i64 = 100000,
    created_time:   i64 = 0,
    updated_time:   i64 = 0,
}

root struct UserRecord {
    user_id:       u8[>..] = [],
    nickname:      u8[>..] = [],
    user_portrait: u8[>..] = [],
    user_type:     i32 = 0,
    phone:         u8[>..] = [],
    email:         u8[>..] = [],
    login_account: u8[>..] = [],
    login_pass:    u8[>..] = [],
    status:        i32 = 0,
    ext_fields:    u8[>..] = [],
    settings:      u8[>..] = [],
    created_time:  i64 = 0,
    updated_time:  i64 = 0,
}

root struct GroupRecord {
    group_id:       u8[>..] = [],
    group_name:     u8[>..] = [],
    group_portrait: u8[>..] = [],
    owner_id:       u8[>..] = [],
    is_mute:        i32 = 0,
    announcement:   u8[>..] = [],
    member_count:   i32 = 0,
    created_time:   i64 = 0,
    updated_time:   i64 = 0,
}

root struct SentMsgResult {
    ok:           bool = false,
    msg_id:       u8[>..] = [],
    msg_seq:      i64 = 0,
    msg_time:     i64 = 0,
    member_count: i32 = 0,
    conver_id:    u8[>..] = [],
}

fn is_safe_file_id(fid: const u8[:]) -> bool {
    if fid.len == 0 || fid.len > 128 { return false; }
    if find(fid, "/") >= 0 || find(fid, "\\") >= 0 || find(fid, "..") >= 0 {
        return false;
    }
    return true;
}

fn cmp_bytes(a: const u8[:], b: const u8[:]) -> i32 {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in n {
        if a[i] < b[i] { return -1; }
        if a[i] > b[i] { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    return 0;
}

fn make_conver_id(user_a: const u8[:], user_b: const u8[:], channel_type: i32, out: u8[>..]&) {
    out.clear();
    if channel_type == 2 {
        out.append(user_b);
        return;
    }
    if cmp_bytes(user_a, user_b) <= 0 {
        format(out, user_a, ":", user_b);
    } else {
        format(out, user_b, ":", user_a);
    }
}
