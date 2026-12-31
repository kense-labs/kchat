namespace plugin_delivery;

const SUPPRESSED: i32 = 4;

// A missing binding inherits the plugin's application-wide setting.
fn channel_enabled(plugin_enabled: bool, binding: i64) -> bool
    ensures global_gate: !result || plugin_enabled
    ensures inherit: binding != -1 || result == plugin_enabled
    ensures override: binding != 1 || result == plugin_enabled
    ensures closed: binding == -1 || binding == 1 || !result
{
    return plugin_enabled && (binding == -1 || binding == 1);
}

fn accepted(transport_ok: bool, status: i32) -> bool
    ensures confirmed: !result || (transport_ok && status >= 200 && status < 300)
    ensures complete: !transport_ok || status < 200 || status >= 300 || result
{
    return transport_ok && status >= 200 && status < 300;
}

fn deadline(now_ms: i64, delay_ms: i64) -> i64
    requires bounded: delay_ms >= 0 && delay_ms <= 8000
    ensures monotonic: result >= now_ms
    ensures scheduled: now_ms > 9223372036854775807 - delay_ms || result == now_ms + delay_ms
    ensures saturated: now_ms <= 9223372036854775807 - delay_ms || result == 9223372036854775807
{
    if now_ms > 9223372036854775807 - delay_ms { return 9223372036854775807; }
    return now_ms + delay_ms;
}

const LEASE_MS: i64 = 30000;

// Timestamps are non-negative. Before the first full lease, no row is stale.
fn expired_through(now: i64) -> i64
    ensures lower_bound: result >= -1
    ensures before_epoch: now >= LEASE_MS || result == -1
    ensures inclusive: now < LEASE_MS || result == now - LEASE_MS
{
    if now < LEASE_MS { return -1; }
    return now - LEASE_MS;
}

fn current_lease(claimed_at: i64, finished_at: i64) -> bool
    ensures ordered: !result || (claimed_at >= 0 && finished_at >= claimed_at)
    ensures unexpired: !result || finished_at - claimed_at < LEASE_MS
    ensures valid: claimed_at < 0 || finished_at < claimed_at || finished_at - claimed_at >= LEASE_MS || result
{
    if claimed_at < 0 || finished_at < claimed_at { return false; }
    return finished_at - claimed_at < LEASE_MS;
}
