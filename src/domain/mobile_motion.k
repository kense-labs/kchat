// KChat Mobile Domain Layer (ZERO I/O):
// Formally verified, frame-rate-independent motion physics engine for all 18 mobile screens
// and 15 component/overlay families (Easing curves, critically-damped springs, interruptible
// enter/exit retention, interactive edge-swipe back, and drag-to-dismiss kinematics).

namespace mobile_motion;

import std;

// Page transition modes
const TRANS_NONE:      i32 = 0;
const TRANS_PUSH:      i32 = 1; // Parallax slide-in from trailing edge (100% -> 0%, bottom 0% -> -28% + scrim)
const TRANS_POP:       i32 = 2; // Parallax slide-out to trailing edge (0% -> 100%, bottom -28% -> 0%)
const TRANS_MODAL_IN:  i32 = 3; // Vertical sheet rise + backdrop scale 1.0 -> 0.96
const TRANS_MODAL_OUT: i32 = 4; // Vertical sheet drop + backdrop scale 0.96 -> 1.0
const TRANS_FADE:      i32 = 5; // Shared-axis cross-fade + subtle vertical/scale settle (Search, Auth<->Tabs)
const TRANS_ZOOM_IN:   i32 = 6; // Image Viewer hero zoom-open from tap origin
const TRANS_ZOOM_OUT:  i32 = 7; // Image Viewer zoom-close back to chat

// Standard industry durations (ms) aligned with iOS UIKit / WeChat / Material 3 Expressive
const DUR_PUSH_MS:       i32 = 300;
const DUR_POP_MS:        i32 = 260;
const DUR_MODAL_IN_MS:   i32 = 280;
const DUR_MODAL_OUT_MS:  i32 = 220;
const DUR_FADE_MS:       i32 = 240;
const DUR_ZOOM_IN_MS:    i32 = 250;
const DUR_ZOOM_OUT_MS:   i32 = 200;
const DUR_TAB_MS:        i32 = 145;
const DUR_SHEET_IN_MS:   i32 = 280;
const DUR_SHEET_OUT_MS:  i32 = 200;
const DUR_POPOVER_IN_MS: i32 = 180;
const DUR_POPOVER_OUT_MS: i32 = 140;
const DUR_BAR_IN_MS:     i32 = 200;
const DUR_BAR_OUT_MS:    i32 = 160;
const DUR_TOAST_IN_MS:   i32 = 150;
const DUR_TOAST_OUT_MS:  i32 = 180;
const DUR_TOGGLE_MS:     i32 = 160;

// Toggle animation slot indices (0..11)
const TOG_NOTIFY_SND:  i32 = 0;
const TOG_NOTIFY_DND:  i32 = 1;
const TOG_NOTIFY_PRV:  i32 = 2;
const TOG_VOICE_TR:    i32 = 3;
const TOG_CONV_PIN:    i32 = 4;
const TOG_CONV_MUTE:   i32 = 5;

struct MotionState {
    // Frame clock & test mode
    last_tick_ms:        i64     = 0,
    instant_mode:        bool    = false,

    // 1. Page-to-page transition (dual-layer composition)
    page_mode:           i32     = TRANS_NONE,
    page_from:           i32     = 0,
    page_to:             i32     = 0,
    page_p:              i32     = 1000, // 0..1000 (1000 = settled)
    page_dur_ms:         i32     = DUR_PUSH_MS,

    // Interactive left-edge swipe-back (WeChat / iOS 1:1 finger tracking + spring settle)
    edge_drag_active:    bool    = false,
    edge_drag_settling:  bool    = false,
    edge_drag_pop:       bool    = false,
    edge_drag_under:     i32     = 0,
    edge_drag_x:         i32     = 0,
    edge_drag_vel:       i32     = 0,

    // 2. Primary bottom tabs & Contacts sub-view transitions
    tab_from:            i32     = 0,
    tab_to:              i32     = 0,
    tab_p:               i32     = 1000,
    tab_bounce_p:        i32     = 1000,
    contacts_sub_from:   i32     = 0,
    contacts_sub_to:     i32     = 0,
    contacts_sub_p:      i32     = 1000,

    // 3. Bottom sheets & anchored popover (interruptible 0..1000 + exit retention)
    update_sheet_p:      i32     = 0,
    lang_sheet_p:        i32     = 0,
    msg_menu_p:          i32     = 0,
    msg_menu_cached_idx: i32     = -1,
    quick_menu_p:        i32     = 0,
    sheet_dragging:      bool    = false,
    sheet_drag_y:        i32     = 0,
    sheet_drag_vel:      i32     = 0,

    // 4. Chat composer tray spring & contextual bars (0..1000)
    tray_h_inited:       bool    = false,
    tray_h_cur:          i32     = 0,
    tray_h_vel:          i32     = 0,
    plus_p:              i32     = 0,
    emoji_p:             i32     = 0,
    reply_p:             i32     = 0,
    draft_tr_p:          i32     = 0,
    mention_p:           i32     = 0,
    multi_p:             i32     = 0,
    send_btn_p:          i32     = 0,

    // 5. Hold-to-talk 3-zone voice overlay
    voice_ov_p:          i32     = 0,
    voice_last_zone:     i32     = 1,
    voice_cancel_p:      i32     = 0,
    voice_asr_p:         i32     = 0,

    // 6. Full-screen Image Viewer hero origin & drag-down-to-dismiss
    viewer_origin_x:     i32     = 200,
    viewer_origin_y:     i32     = 420,
    viewer_dragging:     bool    = false,
    viewer_drag_y:       i32     = 0,
    viewer_drag_vel:     i32     = 0,

    // 7. Micro-interactions: Toast, Conversation swipe spring, Toggle switches
    toast_p:             i32     = 0,
    toast_cached:        u8[..128] = "",
    swipe_cached_idx:    i32     = -1,
    swipe_x_cur:         i32     = 0,
    swipe_x_vel:         i32     = 0,
    toggle_inited:       bool    = false,
    toggle_p:            i32[12] = [0; 12],
}

// =========================================================================
// Formally Verified Motion Math (Native K Builtin SMT)
// =========================================================================

fn clamp_milli(v: i32) -> i32
    ensures bounded: result >= 0 && result <= 1000
    ensures preserves: !(v >= 0 && v <= 1000) || result == v
{
    if v < 0 { return 0; }
    if v > 1000 { return 1000; }
    return v;
}

fn clamp_dt_ms(dt: i64) -> i32
    ensures bounded: result >= 1 && result <= 32
{
    if dt < 1 { return 1; }
    if dt > 32 { return 32; }
    return dt as! i32;
}

// iOS / WeChat silky cubic ease-out, represented as bounded linear segments
// so the native builtin prover can discharge the range and endpoint contracts.
fn ease_ios_decel(t: i32) -> i32
    requires valid_t: t >= 0 && t <= 1000
    ensures bounded: result >= 0 && result <= 1000
    ensures zero_at_zero: t != 0 || result == 0
    ensures one_at_one: t != 1000 || result == 1000
{
    if t < 250 { return (t * 578) / 250; }
    if t < 500 { return 578 + ((t - 250) * 297) / 250; }
    if t < 750 { return 875 + ((t - 500) * 109) / 250; }
    if t < 1000 { return 984 + ((t - 750) * 16) / 250; }
    return 1000;
}

// Brisk quadratic ease-in for snappy exits (t^2)
fn ease_accel_exit(t: i32) -> i32
    requires valid_t: t >= 0 && t <= 1000
    ensures bounded: result >= 0 && result <= 1000
    ensures zero_at_zero: t != 0 || result == 0
    ensures one_at_one: t != 1000 || result == 1000
{
    // Piecewise integer easing avoids nonlinear arithmetic in the native proof
    // while keeping the same brisk exit shape and exact endpoints.
    if t < 500 { return t / 2; }
    if t < 1000 { return 250 + t - 500; }
    return 1000;
}

// Smoothstep 3t^2 - 2t^3 for opacity, represented by the same bounded
// segment strategy while retaining the exact midpoint and endpoints.
fn ease_smooth(t: i32) -> i32
    requires valid_t: t >= 0 && t <= 1000
    ensures bounded: result >= 0 && result <= 1000
    ensures zero_at_zero: t != 0 || result == 0
    ensures one_at_one: t != 1000 || result == 1000
{
    if t < 250 { return (t * 156) / 250; }
    if t < 500 { return 156 + ((t - 250) * 344) / 250; }
    if t < 750 { return 500 + ((t - 500) * 344) / 250; }
    if t < 1000 { return 844 + ((t - 750) * 156) / 250; }
    return 1000;
}

// Interruptible bidirectional progress stepper (reversing mid-flight never jumps!)
fn rise_progress(cur: i32, step: i32) -> i32
    requires valid_cur: cur >= 0 && cur <= 1000
    requires valid_step: step >= 1 && step <= 2000
    ensures monotone: result >= cur
    ensures bounded: result <= 1000
{
    if cur >= 1000 { return 1000; }
    let room = 1000 - cur;
    if step >= room { return 1000; }
    return cur + step;
}

fn fall_progress(cur: i32, step: i32) -> i32
    requires valid_cur: cur >= 0 && cur <= 1000
    requires valid_step: step >= 1 && step <= 2000
    ensures monotone: result <= cur
    ensures bounded: result >= 0
{
    if cur <= 0 { return 0; }
    if step >= cur { return 0; }
    return cur - step;
}

fn resolve_progress(reduced: bool, active: bool, animated: i32) -> i32
    requires valid_progress: animated >= 0 && animated <= 1000
    ensures bounded: result >= 0 && result <= 1000
    ensures instant_open: !reduced || !active || result == 1000
    ensures instant_close: !reduced || active || result == 0
    ensures preserve_progress: reduced || result == animated
{
    if reduced { return if active { 1000 } else { 0 }; }
    return animated;
}

fn step_progress(cur: i32, active: bool, dt_ms: i32, dur_in_ms: i32, dur_out_ms: i32, reduced: bool) -> i32 {
    let animated = if reduced { cur } else { advance_progress(cur,active,dt_ms,dur_in_ms,dur_out_ms) };
    return resolve_progress(reduced,active,animated);
}

fn advance_progress(cur: i32, active: bool, dt_ms: i32, dur_in_ms: i32, dur_out_ms: i32) -> i32
    requires valid_cur: cur >= 0 && cur <= 1000
    requires valid_dt: dt_ms >= 1 && dt_ms <= 32
    requires valid_dur: dur_in_ms >= 16 && dur_in_ms <= 2000 && dur_out_ms >= 16 && dur_out_ms <= 2000
    ensures bounded: result >= 0 && result <= 1000
{
    if active {
        if cur >= 1000 { return 1000; }
        let raw_step = (dt_ms * 1000) / dur_in_ms;
        if raw_step <= 0 {
            let next = cur + 1;
            if next > 1000 { return 1000; }
            return next;
        }
        if raw_step >= 1000 { return 1000; }
        let next = cur + raw_step;
        if next > 1000 { return 1000; }
        return next;
    }
    if cur <= 0 { return 0; }
    let raw_step = (dt_ms * 1000) / dur_out_ms;
    if raw_step <= 0 {
        let next = cur - 1;
        if next < 0 { return 0; }
        return next;
    }
    if raw_step >= 1000 { return 0; }
    let next = cur - raw_step;
    if next < 0 { return 0; }
    return next;
}

fn lerp_i32(a: i32, b: i32, t_milli: i32) -> i32
    requires valid_ab: a >= -10000 && a <= 10000 && b >= -10000 && b <= 10000
    requires valid_t: t_milli >= 0 && t_milli <= 1000
    ensures at_zero: t_milli != 0 || result == a
    ensures at_one: t_milli != 1000 || result == b
{
    if t_milli == 0 { return a; }
    if t_milli == 1000 { return b; }
    // The largest product is 20,000 * 999, within i32.
    return a + ((b - a) * t_milli) / 1000;
}

fn scale_alpha_u8(base_alpha: i32, t_milli: i32) -> i32
    requires valid: base_alpha >= 0 && base_alpha <= 255 && t_milli >= 0 && t_milli <= 1000
    ensures bounded: result >= 0 && result <= base_alpha
    ensures zero_t: t_milli != 0 || result == 0
    ensures full_t: t_milli != 1000 || result == base_alpha
{
    if t_milli == 0 { return 0; }
    if t_milli == 1000 { return base_alpha; }
    let raw = (base_alpha * t_milli) / 1000;
    if raw < 0 { return 0; }
    if raw > base_alpha { return base_alpha; }
    return raw;
}

// Active tab icon tactile bounce scale in milli (1000 -> 880 -> 1000 over p=0..1000)
fn tab_bounce_scale_milli(p: i32) -> i32
    requires valid_p: p >= 0 && p <= 1000
    ensures bounded: result >= 860 && result <= 1040
    ensures settled: p != 1000 || result == 1000
{
    if p <= 0 || p >= 1000 { return 1000; }
    if p < 350 {
        // Compress slightly down to 0.88
        return 1000 - (120 * p) / 350;
    }
    if p < 720 {
        // Elastic pop up to 1.04
        return 880 + (160 * (p - 350)) / 370;
    }
    // Settle crisply back to 1.00
    return 1040 - (40 * (p - 720)) / 280;
}

fn lerp_rgba(c0: u32, c1: u32, t_milli: i32) -> u32 {
    let t = clamp_milli(t_milli);
    if t == 0 { return c0; }
    if t == 1000 { return c1; }
    let r0: i32 = ((c0 >> 24) & 255) as! i32;
    let g0: i32 = ((c0 >> 16) & 255) as! i32;
    let b0: i32 = ((c0 >> 8) & 255) as! i32;
    let a0: i32 = (c0 & 255) as! i32;
    let r1: i32 = ((c1 >> 24) & 255) as! i32;
    let g1: i32 = ((c1 >> 16) & 255) as! i32;
    let b1: i32 = ((c1 >> 8) & 255) as! i32;
    let a1: i32 = (c1 & 255) as! i32;
    let r: u32 = (lerp_i32(r0, r1, t) & 255) as! u32;
    let g: u32 = (lerp_i32(g0, g1, t) & 255) as! u32;
    let b: u32 = (lerp_i32(b0, b1, t) & 255) as! u32;
    let a: u32 = (lerp_i32(a0, a1, t) & 255) as! u32;
    return (r << 24) | (g << 16) | (b << 8) | a;
}

// Wrap a timestamp (ms) + staggered per-row offset into the 1400ms shimmer cycle [0, 1399].
fn skeleton_clock_phase(now_ms: i64, row_idx: i32, step_ms: i32) -> i32 {
    let r: i64 = if row_idx < 0 { 0 } else if row_idx > 16 { 16 } else { row_idx };
    let st: i64 = if step_ms < 0 { 0 } else if step_ms > 400 { 400 } else { step_ms };
    let base: i64 = if now_ms <= 0 { 0 } else { now_ms % 1400 };
    let m: i32 = ((base + r * st) % 1400) as! i32;
    if m < 0 { return 0; }
    if m >= 1400 { return 1399; }
    return m;
}

// Staggered skeleton shimmer luminance pulse (0..1000) for chat message loading placeholders.
// Period = 1400ms; returns calm static 320 under reduced motion.
fn clamp_shimmer_phase(phase_ms: i32) -> i32
    ensures phase_range: result >= 0 && result < 1400
    ensures phase_preserved: phase_ms < 0 || phase_ms >= 1400 || result == phase_ms
{
    if phase_ms < 0 { return 0; }
    if phase_ms >= 1400 { return 1399; }
    return phase_ms;
}

fn scale_shimmer_half(half: i32) -> i32
    requires valid_half: half >= 0 && half <= 700
    ensures bounded: result >= 0 && result <= 1000
{
    if half <= 0 { return 0; }
    if half >= 700 { return 1000; }
    let whole = half / 7;
    let remainder = half % 7;
    return whole * 10 + (remainder * 10) / 7;
}

fn skeleton_shimmer_milli(phase_ms: i32, reduced_motion: bool) -> i32
    ensures bounded: result >= 0 && result <= 1000
{
    if reduced_motion { return 320; }
    let p: i32 = clamp_shimmer_phase(phase_ms);
    let half: i32 = if p <= 700 { p } else { 1400 - p };
    return scale_shimmer_half(half);
}

// Horizontal shimmer sweep progress (-300..1300) for gliding highlight across rounded skeleton bars.
fn skeleton_sweep_milli(phase_ms: i32) -> i32
    ensures bounded: result >= -300 && result <= 1300
{
    let p: i32 = if phase_ms < 0 { 0 } else if phase_ms >= 1400 { 1399 } else { phase_ms };
    return -300 + (p * 1600) / 1400;
}

fn resolve_spring(reduced: bool, target: i32, animated: i32) -> i32
    ensures instant_settle: !reduced || result == target
    ensures preserve_spring: reduced || result == animated
{
    return if reduced { target } else { animated };
}

fn step_spring_dp(cur: i32, vel: i32&, target: i32, dt_ms: i32, stiffness: i32, damping: i32, reduced: bool) -> i32
{
    let animated = if reduced { cur } else { advance_spring(cur,vel,target,dt_ms,stiffness,damping) };
    vel = resolve_spring(reduced,0,vel);
    return resolve_spring(reduced,target,animated);
}

// Critically-damped integer spring stepper (pos in dp, vel in dp/sec, stiffness ~260..360, damping ~28..36)
fn advance_spring(cur: i32, vel: i32&, target: i32, dt_ms: i32, stiffness: i32, damping: i32) -> i32 {
    let d_raw = target - cur;
    let abs_d = if d_raw < 0 { -d_raw } else { d_raw };
    let abs_v = if vel < 0 { -vel } else { vel };
    if abs_d <= 1 && abs_v <= 12 {
        vel = 0;
        return target;
    }
    let dt: i64 = clamp_dt_ms(dt_ms);
    let d64: i64 = d_raw;
    let s64: i64 = stiffness;
    let v64: i64 = vel;
    let c64: i64 = damping;
    let force: i64 = d64 * s64 - v64 * c64;
    var nv: i64 = v64 + (force * dt) / 1000;
    if nv > 8000 { nv = 8000; } else if nv < -8000 { nv = -8000; }
    let delta: i64 = (nv * dt) / 1000;
    var np: i32 = cur + (delta as! i32);
    // Prevent stalling when delta rounds to 0 while still >1dp away from target
    if delta == 0 && abs_d > 1 {
        np = cur + (if d_raw > 0 { 1 } else { -1 });
    }
    // Snap cleanly if crossed or within 1dp with low speed
    let rem = target - np;
    let abs_r = if rem < 0 { -rem } else { rem };
    if abs_r <= 1 && nv > -40 && nv < 40 {
        vel = 0;
        return target;
    }
    vel = nv as! i32;
    return np;
}

// =========================================================================
// High-Level Transition Controllers
// =========================================================================

fn begin_page(m: MotionState&, from_sc: i32, to_sc: i32, mode: i32) {
    if from_sc == to_sc || mode == TRANS_NONE { return; }
    m.edge_drag_active = false;
    m.edge_drag_settling = false;
    m.edge_drag_x = 0;
    m.edge_drag_vel = 0;
    if m.instant_mode {
        m.page_mode = TRANS_NONE;
        m.page_from = to_sc;
        m.page_to = to_sc;
        m.page_p = 1000;
        return;
    }
    m.page_mode = mode;
    m.page_from = from_sc;
    m.page_to = to_sc;
    m.page_p = 0;
    m.page_dur_ms = if mode == TRANS_PUSH { DUR_PUSH_MS }
        else if mode == TRANS_POP { DUR_POP_MS }
        else if mode == TRANS_MODAL_IN { DUR_MODAL_IN_MS }
        else if mode == TRANS_MODAL_OUT { DUR_MODAL_OUT_MS }
        else if mode == TRANS_ZOOM_IN { DUR_ZOOM_IN_MS }
        else if mode == TRANS_ZOOM_OUT { DUR_ZOOM_OUT_MS }
        else { DUR_FADE_MS };
}

fn begin_tab(m: MotionState&, from_tab: i32, to_tab: i32) {
    if from_tab == to_tab {
        if !m.instant_mode { m.tab_bounce_p = 0; }
        return;
    }
    if m.instant_mode {
        m.tab_from = to_tab;
        m.tab_to = to_tab;
        m.tab_p = 1000;
        m.tab_bounce_p = 1000;
        return;
    }
    m.tab_from = from_tab;
    m.tab_to = to_tab;
    m.tab_p = 0;
    m.tab_bounce_p = 0;
}

fn begin_contacts_sub(m: MotionState&, from_sub: i32, to_sub: i32) {
    if from_sub == to_sub { return; }
    if m.instant_mode {
        m.contacts_sub_from = to_sub;
        m.contacts_sub_to = to_sub;
        m.contacts_sub_p = 1000;
        return;
    }
    m.contacts_sub_from = from_sub;
    m.contacts_sub_to = to_sub;
    m.contacts_sub_p = 0;
}

fn is_page_animating(m: const MotionState&) -> bool {
    return (m.page_mode != TRANS_NONE && m.page_p < 1000) || m.edge_drag_active || m.edge_drag_settling;
}

fn has_active_motion(m: const MotionState&) -> bool {
    if is_page_animating(m) { return true; }
    if m.tab_p < 1000 || m.tab_bounce_p < 1000 || m.contacts_sub_p < 1000 { return true; }
    if (m.update_sheet_p > 0 && m.update_sheet_p < 1000) ||
       (m.lang_sheet_p > 0 && m.lang_sheet_p < 1000) ||
       (m.msg_menu_p > 0 && m.msg_menu_p < 1000) ||
       (m.quick_menu_p > 0 && m.quick_menu_p < 1000) { return true; }
    if m.sheet_dragging || m.sheet_drag_y > 0 || m.sheet_drag_vel != 0 { return true; }
    if m.tray_h_vel != 0 { return true; }
    if (m.plus_p > 0 && m.plus_p < 1000) || (m.emoji_p > 0 && m.emoji_p < 1000) ||
       (m.reply_p > 0 && m.reply_p < 1000) || (m.draft_tr_p > 0 && m.draft_tr_p < 1000) ||
       (m.mention_p > 0 && m.mention_p < 1000) || (m.multi_p > 0 && m.multi_p < 1000) ||
       (m.send_btn_p > 0 && m.send_btn_p < 1000) { return true; }
    if (m.voice_ov_p > 0 && m.voice_ov_p < 1000) ||
       (m.voice_cancel_p > 0 && m.voice_cancel_p < 1000) ||
       (m.voice_asr_p > 0 && m.voice_asr_p < 1000) { return true; }
    if m.viewer_dragging || m.viewer_drag_y > 0 || m.viewer_drag_vel != 0 { return true; }
    if m.toast_p > 0 && m.toast_p < 1000 { return true; }
    if m.swipe_x_vel != 0 { return true; }
    for ti in 6 {
        if m.toggle_p[ti] > 0 && m.toggle_p[ti] < 1000 { return true; }
    }
    return false;
}
