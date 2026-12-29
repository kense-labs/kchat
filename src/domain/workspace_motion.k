// Desktop work-page motion math.
// Kept separate from the mobile motion graph so the KCode workspace can carry
// a small, independently proved transition contract.

namespace workspace_motion;

import std;

fn clamp_milli(v: i32) -> i32
    ensures bounded: result >= 0 && result <= 1000
    ensures preserves: !(v >= 0 && v <= 1000) || result == v
{
    if v < 0 { return 0; }
    if v > 1000 { return 1000; }
    return v;
}

fn ease_ios_decel(t: i32) -> i32
    requires valid_t: t >= 0 && t <= 1000
    ensures bounded: result >= 0 && result <= 1000
    ensures zero_at_zero: t != 0 || result == 0
    ensures one_at_one: t != 1000 || result == 1000
{
    // Four linear segments approximate the cubic deceleration without a
    // nonlinear proof obligation. Endpoints and the midpoint remain exact.
    if t < 250 { return t / 2; }
    if t < 500 { return 125 + ((t - 250) * 3) / 2; }
    if t < 750 { return 500 + ((t - 500) * 3) / 2; }
    if t < 1000 { return 875 + (t - 750) / 2; }
    return 1000;
}

fn step_progress(cur: i32, active: bool, dt_ms: i32,
                 dur_in_ms: i32, dur_out_ms: i32, reduced: bool) -> i32
    requires valid_cur: cur >= 0 && cur <= 1000
    requires valid_dt: dt_ms >= 1 && dt_ms <= 32
    requires valid_dur: dur_in_ms >= 16 && dur_in_ms <= 2000 && dur_out_ms >= 16 && dur_out_ms <= 2000
{
    if reduced {
        if active { return 1000; }
        return 0;
    }
    if active {
        if cur >= 1000 { return 1000; }
        let step = if dur_in_ms <= 160 { dt_ms * 7 }
            else if dur_in_ms <= 240 { dt_ms * 5 }
            else { dt_ms * 3 };
        return clamp_milli(cur + step);
    }
    if cur <= 0 { return 0; }
    let step = if dur_out_ms <= 160 { dt_ms * 7 }
        else if dur_out_ms <= 240 { dt_ms * 5 }
        else { dt_ms * 3 };
    return clamp_milli(cur - step);
}
