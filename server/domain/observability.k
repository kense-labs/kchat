namespace observability;

const MINUTE_MS: i64 = 60000;
const DAY_MS: i64 = 86400000;

fn valid_sample(active: i64, connections: i64, messages: i64) -> bool
    ensures counts: !result || (active >= 0 && messages >= 0)
    ensures subset: !result || (active <= connections && connections >= 0)
    ensures complete: active < 0 || connections < active || messages < 0 || result
{
    return active >= 0 && connections >= active && messages >= 0;
}

// Include the current bucket and the preceding 59, never negative timestamps.
fn first_bucket_ms(current: i64, width: i64) -> i64
    requires valid: current >= 0 && (width == MINUTE_MS || width == DAY_MS)
    ensures range: result >= 0 && result <= current
    ensures span: current < 59 * width || result == current - 59 * width
    ensures epoch: current >= 59 * width || result == 0
{
    if current < 59 * width { return 0; }
    return current - 59 * width;
}
