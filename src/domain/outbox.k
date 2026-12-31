// Only text is persisted. Never truncate a wire payload to fit a retry.
namespace outbox;

const OUTBOX_CAPACITY: i64 = 64;
const MAX_FILE_BYTES: i64 = 2097152;
const MAX_DRAFT_BYTES: i64 = 4194304;
const ACK_TIMEOUT_MS: i64 = 15000;

// Zero is unarmed. Only messages in the text outbox may time out.
fn ack_expired(deadline_ms: i64, now_ms: i64) -> bool
    ensures armed: !result || deadline_ms > 0
    ensures on_time: !result || now_ms >= deadline_ms
    ensures progress: deadline_ms <= 0 || now_ms < deadline_ms || result
{
    return deadline_ms > 0 && now_ms >= deadline_ms;
}

// A retired attempt can still prove delivery with its original UID and
// server message ID. Never let its error reject a newer publication.
fn accept_ack(current: bool, code: i32, has_message_id: bool, has_uid: bool) -> bool
    ensures current_attempt: !current || result
    ensures stale_error: current || code == 0 || !result
    ensures identified: current || !result || (has_message_id && has_uid)
    ensures late_delivery: code != 0 || !has_message_id || !has_uid || result
{
    return current || (code == 0 && has_message_id && has_uid);
}

fn can_enqueue(count: i64, size_bytes: i64, target_bytes: i64, channel: i32) -> bool
    ensures capacity: !result || (count >= 0 && count < OUTBOX_CAPACITY)
    ensures intact: !result || (size_bytes >= 1 && size_bytes <= 4096)
    ensures addressed: !result || (target_bytes > 0 && target_bytes <= 128 && (channel == 1 || channel == 2))
    ensures available: count < 0 || count >= OUTBOX_CAPACITY || size_bytes <= 0 || size_bytes > 4096 ||
        target_bytes <= 0 || target_bytes > 128 || (channel != 1 && channel != 2) || result
{
    return count >= 0 && count < OUTBOX_CAPACITY && size_bytes > 0 && size_bytes <= 4096 &&
        target_bytes > 0 && target_bytes <= 128 && (channel == 1 || channel == 2);
}

// Worst case JSON escaping takes six bytes per input byte. The fixed fields
// include the two signed decimal numbers. The envelope includes the scope.
fn encoded_limit(count: i64) -> i64
    requires valid_count: count >= 0 && count <= OUTBOX_CAPACITY
    ensures sufficient: result >= 256 + count * (6 * (128 + 128 + 64 + 4096) + 192)
    ensures readable: result <= MAX_FILE_BYTES
{
    return 256 + count * 26688;
}

fn requires_retry(code: i32, has_message_id: bool) -> bool
    ensures temporary_error: code != 12001 || result
    ensures incomplete_ack: code != 0 || has_message_id || result
    ensures terminal: !result || code == 12001 || (code == 0 && !has_message_id)
{
    return code == 12001 || (code == 0 && !has_message_id);
}
