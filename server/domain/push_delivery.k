namespace push_delivery;

import std;
import json;
import server.domain.json_codec;

const OUTBOX_PENDING: i32 = 0;
const OUTBOX_PROCESSING: i32 = 1;
const OUTBOX_DELIVERED: i32 = 2;
const OUTBOX_DEAD: i32 = 3;
const OUTBOX_MAX_ATTEMPTS: i32 = 5;
const SUPPRESSED: i32 = 4;
const UNREGISTERED: i32 = -1;
const LEASE_MS: i64 = 30000;
const DAY_MS: i64 = 86400000;
const DIRECT: i32 = 1;
const GROUP: i32 = 2;
const MENTION: i32 = 3;

fn valid_registration(value: const u8[:]) -> bool {
    if value.len != 24 { return false; }
    for c in value {
        if !(c >= '0' && c <= '9') && !(c >= 'a' && c <= 'z') && !(c >= 'A' && c <= 'Z') { return false; }
    }
    return true;
}

// Inspect the original message for this recipient. A later unread mention in
// the same conversation must not change the audience of an earlier message.
fn mentions_recipient(content: const u8[:], user: const u8[:]) -> bool {
    if user.len == 0 || find(content,"mention_") < 0 { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root,err = json::parse(content,nodes,decoded);
    if err.len > 0 || !root { return false; }
    if json_codec::j_bool(root,"mention_all",false) { return true; }
    var ids = json::member(root,"mention_ids");
    if !ids { ids .= json::member(root,"mention_uids"); }
    if !ids { return false; }
    var matches = false;
    json::each(ids) { item =>
        let id,ok = json::as_string(item);
        if ok && id == user { matches = true; }
    };
    return matches;
}

fn audience(channel_type: i64, mentioned: bool) -> i32
    ensures direct: (result == DIRECT) == (channel_type == 1)
    ensures ordinary: (result == GROUP) == (channel_type == 2 && !mentioned)
    ensures targeted: (result == MENTION) == (channel_type == 2 && mentioned)
    ensures unsupported: (result == 0) == (channel_type != 1 && channel_type != 2)
{
    if channel_type == 1 { return DIRECT; }
    if channel_type != 2 { return 0; }
    return if mentioned { MENTION } else { GROUP };
}

fn valid_token(token: const u8[:]) -> bool {
    if token.len == 0 || token.len > 4096 { return false; }
    for c in token {
        if c < 33 || c > 126 { return false; }
    }
    return true;
}

fn should_enqueue(configured: bool, unread: bool, channel_type: i32, system: bool) -> bool
    ensures require_enabled: !result || (configured && unread && !system)
    ensures direct_or_group: !result || channel_type == 1 || channel_type == 2
    ensures eligible: !configured || !unread || system || (channel_type != 1 && channel_type != 2) || result
{
    return configured && unread && !system && (channel_type == 1 || channel_type == 2);
}

fn can_deliver(eligible: bool, presence: i32) -> bool
    ensures offline_only: !result || (eligible && presence == 0)
    ensures offline_recipient: !eligible || presence != 0 || result
{
    return eligible && presence == 0;
}

fn next_status(attempts: i32, code: i32) -> i32
    requires claimed: attempts >= 1 && attempts <= OUTBOX_MAX_ATTEMPTS
    ensures confirmed: (result == OUTBOX_DELIVERED) == (code == 200)
    ensures permanent: (code != 400 && code != 403 && code != 404 && code != UNREGISTERED) || result == OUTBOX_DEAD
    ensures exhausted: code == 200 || attempts < OUTBOX_MAX_ATTEMPTS || result == OUTBOX_DEAD
    ensures retryable: code == 200 || code == 400 || code == 403 || code == 404 || code == UNREGISTERED ||
                       attempts >= OUTBOX_MAX_ATTEMPTS || result == OUTBOX_PENDING
{
    if code == 200 { return OUTBOX_DELIVERED; }
    if code == 400 || code == 403 || code == 404 || code == UNREGISTERED ||
       attempts >= OUTBOX_MAX_ATTEMPTS { return OUTBOX_DEAD; }
    return OUTBOX_PENDING;
}

fn backoff_ms(attempt: i32, throttled: bool) -> i64
    requires claimed: attempt >= 1 && attempt <= OUTBOX_MAX_ATTEMPTS
    ensures bounded: result >= 10000 && result <= 960000
    ensures quota: !throttled || result >= 60000
{
    let base_ms: i64 = if throttled { 60000 } else { 10000 };
    if attempt == 1 { return base_ms; }
    if attempt == 2 { return base_ms * 2; }
    if attempt == 3 { return base_ms * 4; }
    if attempt == 4 { return base_ms * 8; }
    return base_ms * 16;
}

fn after_ms(now: i64, delay: i64) -> i64
    requires bounded: delay >= 0 && delay <= DAY_MS
    ensures monotonic: result >= now
    ensures scheduled: now > 9223372036854775807 - delay || result == now + delay
    ensures saturated: now <= 9223372036854775807 - delay || result == 9223372036854775807
{
    if now > 9223372036854775807 - delay { return 9223372036854775807; }
    return now + delay;
}
