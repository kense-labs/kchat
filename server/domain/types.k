// KChat Server Domain Types, Message Type Constants & Pure Invariants (Zero I/O).

namespace types;

import std;

const KCHAT_VERSION   = "0.2.35";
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
const MSG_CARD        = "kchat:card";

const OUTBOX_PENDING:      i32 = 0;
const OUTBOX_PROCESSING:   i32 = 1;
const OUTBOX_DELIVERED:    i32 = 2;
const OUTBOX_DEAD:         i32 = 3;
const OUTBOX_MAX_ATTEMPTS: i32 = 5;

fn outbox_backoff_ms(attempt: i32) -> i64
    requires valid_attempt: attempt >= 0 && attempt <= OUTBOX_MAX_ATTEMPTS
    ensures bounded: result >= 250 && result <= 8000
{
    if attempt <= 0 { return 250; }
    if attempt == 1 { return 500; }
    if attempt == 2 { return 1000; }
    if attempt == 3 { return 2000; }
    if attempt == 4 { return 4000; }
    return 8000;
}

fn outbox_next_status(attempts: i32, ok: bool) -> i32
    requires valid_attempts: attempts >= 0 && attempts <= OUTBOX_MAX_ATTEMPTS
    ensures delivered_on_ok: !ok || result == OUTBOX_DELIVERED
    ensures dead_at_limit: ok || attempts < OUTBOX_MAX_ATTEMPTS || result == OUTBOX_DEAD
    ensures pending_below_limit: ok || attempts >= OUTBOX_MAX_ATTEMPTS || result == OUTBOX_PENDING
{
    if ok { return OUTBOX_DELIVERED; }
    if attempts >= OUTBOX_MAX_ATTEMPTS { return OUTBOX_DEAD; }
    return OUTBOX_PENDING;
}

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
    replayed:     bool = false,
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
