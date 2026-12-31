namespace retry;

fn retry_delay_ms(previous: i64) -> i64
    ensures bounded: result >= 1000 && result <= 30000
    ensures first: previous >= 1000 || result == 1000
    ensures doubles: previous < 1000 || previous >= 15000 || result == previous * 2
    ensures capped: previous < 15000 || result == 30000
{
    if previous < 1000 { return 1000; }
    if previous >= 15000 { return 30000; }
    return previous * 2;
}

fn after_ms(now: i64, delay: i64) -> i64
    requires positive: delay > 0 && delay <= 30000
    ensures nonnegative: result >= 0 && result >= now
    ensures exact: now < 0 || now > 9223372036854775807 - delay || result == now + delay
    ensures saturates: now <= 9223372036854775807 - delay || result == 9223372036854775807
{
    if now < 0 { return delay; }
    if now > 9223372036854775807 - delay { return 9223372036854775807; }
    return now + delay;
}
