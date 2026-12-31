namespace latency;

import std;

// Nearest-rank P95 (ceil(0.95*n)-1) without floating-point rounding.
fn p95_ns(samples: i64[>..]&) -> i64 {
    assert(samples.len >= 20);
    sort(samples[..]);
    return samples[samples.len - 1 - samples.len / 20];
}
