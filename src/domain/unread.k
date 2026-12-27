namespace unread;

fn visible_count(active: bool, enabled: bool, messages: i64) -> i64
    ensures hidden: (active && enabled && messages > 0) || result == 0
    ensures visible: !active || !enabled || messages <= 0 || result == messages
    ensures nonnegative: result >= 0
{
    if !active || !enabled || messages <= 0 { return 0; }
    return messages;
}

// 100 represents the compact 99+ display on all desktop icons.
fn display_count(count: i64) -> i64
    ensures bounded: result >= 0 && result <= 100
    ensures empty: count > 0 || result == 0
    ensures exact: count <= 0 || count > 99 || result == count
    ensures capped: count <= 99 || result == 100
{
    if count <= 0 { return 0; }
    return if count > 99 { 100 } else { count };
}
