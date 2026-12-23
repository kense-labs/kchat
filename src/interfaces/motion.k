// KChat Client Interfaces Layer: KUI-Style Critically Damped Spring Motion & Smooth Scroll Engine.
// Powered by kgpui 1.1.2's analytical closed-form Slide / Transition / AnimatedValue springs
// (zero overshoot, frame-rate independent 60/120/240Hz, deterministic idle settling -> 0% CPU at rest).

namespace motion;

import std;
import math;
import kgpui;

// KUI visual duration -> omega mapping: omega = 5.236 / visual_seconds
// Matches KUI/foundation/motion.k (80ms instant, 120ms snappy, 220ms calm, 280ms relaxed)
const OMEGA_INSTANT: f32 = 58.18;  // ~90ms  (press compression / instant snap)
const OMEGA_FAST:    f32 = 32.72;  // ~160ms (hover / disclosure close / chat crossfade / message enter)
const OMEGA_SNAPPY:  f32 = 23.80;  // ~220ms (tabs / nav glide / toast / reply bar)
const OMEGA_SMOOTH:  f32 = 18.70;  // ~280ms (switch thumb / drawer open / modal open)
const OMEGA_SCROLL:  f32 = 34.00;  // ~150ms (silky critically damped wheel scroll tracking)
const OMEGA_CALM:    f32 = 13.09;  // ~400ms (gentle settle)

struct SwitchSlot {
    id:      i64          = 0,
    pos:     kgpui::Slide = kgpui::Slide { .. },
    stretch: kgpui::Slide = kgpui::Slide { .. },
    checked: bool         = false,
    pressed: bool         = false,
    ready:   bool         = false,
}

// KUI Liquid-Glass Asymmetric Segmented Control (leading edge fast, trailing edge elastic)
struct SegGlass {
    left:     kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    right:    kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    last_idx: f32                  = -1.0,
    forward:  bool                 = true,
}

// KUI Message Arrival Slot (160ms fade + 6dp upward rise per KUI/components/chat_thread.k)
struct MsgArrival {
    key:        u64 = 0,
    started_ms: i64 = 0,
}

// KUI Smooth Wheel Scroll + Auto-Hiding Overlay Scrollbar State (paint-only, zero tree rebuild!)
struct ScrollSlot {
    id:         i64          = 0,
    active:     bool         = false,
    current_y:  f32          = 0.0,
    target_y:   f32          = 0.0,
    slide:      kgpui::Slide = kgpui::Slide { .. },
    bar:        kgpui::Transition = kgpui::Transition { .. },
    last_act:   i64          = 0,
    scrolling:  bool         = false,
    bar_alpha:  f32          = 0.0,
}

struct TickResult {
    tree_dirty:   bool = false,
    paint_dirty:  bool = false,
    scroll_dirty: bool = false,
    animating:    bool = false,
}

struct MotionState {
    enabled:    bool = false,
    reduced:    bool = false,
    now_ms:     i64  = 0,
    animating:  bool = false,

    // Caret blink (paint-only: never forces full tree rebuild)
    caret_on:   bool = true,

    // Pointer hover/press tracking (only animates registered interactive controls)
    hover:        i64 = 0,
    prev_hover:   i64 = 0,
    capture:      i64 = 0,
    hover_slide:  kgpui::Slide = kgpui::Slide { .. },
    prev_slide:   kgpui::Slide = kgpui::Slide { .. },
    press_slide:  kgpui::Slide = kgpui::Slide { .. },
    hover_val:    f32 = 0.0,
    prev_val:     f32 = 0.0,
    press_val:    f32 = 0.0,
    hover_active: bool = false,
    press_active: bool = false,

    // KUI Switch pool (track fade + thumb glide + press stretch)
    switches:   SwitchSlot[20] = [SwitchSlot { .. }; 20],

    // KUI Sliding Nav / Tab Indicators
    nav_ind:      kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    set_nav_ind:  kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    filter_tab:   kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    find_tab:     kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    contacts_tab: kgpui::AnimatedValue = kgpui::AnimatedValue { .. },
    face_tab:     kgpui::AnimatedValue = kgpui::AnimatedValue { .. },

    // KUI Liquid-Glass Asymmetric Segmented Controls
    seg_theme:    SegGlass = SegGlass { .. },
    seg_font:     SegGlass = SegGlass { .. },
    seg_lang:     SegGlass = SegGlass { .. },
    seg_auth_lang: SegGlass = SegGlass { .. },

    // KUI Disclosure & Overlay Surfaces
    drawer:       kgpui::Transition = kgpui::Transition { .. },
    modal:        kgpui::Transition = kgpui::Transition { .. },
    popover:      kgpui::Transition = kgpui::Transition { .. },
    auth_srv:     kgpui::Transition = kgpui::Transition { .. },
    toast:        kgpui::Transition = kgpui::Transition { .. },
    jump_pill:    kgpui::Transition = kgpui::Transition { .. },
    reply_bar:    kgpui::Transition = kgpui::Transition { .. },
    multi_bar:    kgpui::Transition = kgpui::Transition { .. },
    send_ready:   kgpui::Transition = kgpui::Transition { .. },

    // Retained toast copy during smooth KUI 160ms exit fade
    last_toast:   u8[..256] = "",

    // Page & conversation crossfade glides
    last_modal:        i32          = 0,
    last_popover_key:  i64          = 0,
    last_nav:          i32          = -1,
    nav_slide:         kgpui::Slide = kgpui::Slide { from: 1.0, velocity: 0.0, at: -2000 },
    last_contact_key:  u64          = 0,
    contact_slide:     kgpui::Slide = kgpui::Slide { from: 1.0, velocity: 0.0, at: -2000 },
    last_set_page:     i64          = -1,
    set_page_slide:    kgpui::Slide = kgpui::Slide { from: 1.0, velocity: 0.0, at: -2000 },
    last_conv_hash:    u64          = 0,
    conv_slide:        kgpui::Slide = kgpui::Slide { from: 1.0, velocity: 0.0, at: -2000 },
    drawer_was_open:   bool         = false,
    drawer_closing:    bool         = false,

    // KUI Message arrival & reaction tactile kick tracking
    msg_conv_hash:     u64            = 0,
    msg_last_count:    i64            = -1,
    msg_last_tail_key: u64            = 0,
    msg_arrivals:      MsgArrival[16] = [MsgArrival { .. }; 16],
    msg_arrival_head:  i64            = 0,
    react_kicks:       MsgArrival[8]  = [MsgArrival { .. }; 8],
    react_kick_head:   i64            = 0,

    // KUI Smooth Wheel Scroll + Overlay Scrollbar slots
    scrolls:           ScrollSlot[8]  = [ScrollSlot { .. }; 8],
}

var engine = MotionState { .. };

fn reset() {
    engine = MotionState { .. };
}

fn clamp01(v: f32) -> f32 {
    if v < 0.0 { return 0.0; }
    if v > 1.0 { return 1.0; }
    return v;
}

fn kui_ease(t: f32) -> f32 {
    return kgpui::cubic_out(clamp01(t), 0.22, 0.36);
}

// MUST be called at the start of every render_kchat pass so settled springs
// deterministically drop back to animating = false (0% CPU at rest!).
fn begin_render() {
    engine.animating = false;
}

// Fast check: only run hover/press springs for interactive button/row controls (skip static canvas/text).
fn is_interactive_hover(id: i64) -> bool {
    if id <= 0 { return false; }
    if id == 1 || id == 3 || id == 4 || id == 100 || id == 110 || id == 118 || id == 120 || id == 200 || id == 201 ||
       id == 208 || id == 212 || id == 220 || id == 221 || id == 222 || id == 2210 || id == 230 || id == 239 ||
       id == 240 || id == 241 || id == 244 || id == 260 || id == 300 || id == 301 || id == 310 || id == 315 ||
       id == 316 || id == 319 || id == 500 || id == 530 || id == 570 || id == 590 || id == 2605 {
        return false;
    }
    // Message bubble static wrappers (keep context menu items 16000000..19999999 & bubble actions interactive!)
    if id >= 100000 && id < 16000000 {
        let slot = (id - 100000) % 16;
        if slot == 1 || slot == 3 || slot == 4 || slot == 6 || slot == 9 || slot == 10 || slot == 11 { return true; }
        return false;
    }
    return true;
}

fn advance_clock(now_ms: i64, reduced: bool) {
    engine.enabled = true;
    engine.reduced = reduced;
    engine.now_ms = now_ms;
    engine.animating = false;
}

// Smooth wheel scroll registration (paint-only, zero UI tree rebuild!)
fn push_scroll_wheel(id: i64, current_y: f32, delta_y: f32, now_ms: i64, reduced: bool) -> f32 {
    if id <= 0 { return current_y + delta_y; }
    var idx: i64 = -1;
    var empty: i64 = -1;
    var oldest: i64 = 0;
    for i in engine.scrolls.len {
        if engine.scrolls[i].id == id { idx = i; break; }
        if !engine.scrolls[i].active && empty < 0 { empty = i; }
        if engine.scrolls[i].last_act < engine.scrolls[oldest].last_act { oldest = i; }
    }
    if idx < 0 {
        idx = if empty >= 0 { empty } else { oldest };
        engine.scrolls[idx] = ScrollSlot {
            id: id,
            active: true,
            current_y: current_y,
            target_y: current_y,
            slide: kgpui::Slide { from: current_y, velocity: 0.0, at: now_ms },
            bar: kgpui::Transition { slide: kgpui::Slide { from: 0.0, velocity: 0.0, at: now_ms }, target: false },
            last_act: now_ms,
            scrolling: false,
            bar_alpha: 0.0,
        };
    }
    // If the scroll position was jumped externally (e.g. scroll_to_top / conversation switch), sync cleanly
    if !engine.scrolls[idx].scrolling || abs(engine.scrolls[idx].current_y - current_y) > 48.0 {
        engine.scrolls[idx].current_y = current_y;
        engine.scrolls[idx].target_y = current_y;
        engine.scrolls[idx].slide = kgpui::Slide { from: current_y, velocity: 0.0, at: now_ms };
    }
    let cur = kgpui::sample(engine.scrolls[idx].slide, engine.scrolls[idx].target_y, OMEGA_SCROLL, now_ms, reduced);
    let next_target = engine.scrolls[idx].target_y + delta_y;
    engine.scrolls[idx].last_act = now_ms;
    kgpui::retarget(engine.scrolls[idx].bar, true, OMEGA_FAST, now_ms, reduced);
    if reduced {
        engine.scrolls[idx].current_y = next_target;
        engine.scrolls[idx].target_y = next_target;
        engine.scrolls[idx].slide = kgpui::Slide { from: next_target, velocity: 0.0, at: now_ms };
        engine.scrolls[idx].scrolling = false;
        return next_target;
    }
    engine.scrolls[idx].target_y = next_target;
    engine.scrolls[idx].slide = kgpui::Slide { from: cur.value, velocity: cur.speed, at: now_ms };
    engine.scrolls[idx].scrolling = true;
    return cur.value;
}

fn cancel_scroll(id: i64) {
    for i in engine.scrolls.len {
        if engine.scrolls[i].id == id {
            engine.scrolls[i].scrolling = false;
        }
    }
}

fn clamp_scroll_slot(id: i64, actual_y: f32) {
    for i in engine.scrolls.len {
        if engine.scrolls[i].id == id {
            // If scroll container hit top/bottom bounds, clamp target so spring doesn't fight bounds
            if engine.scrolls[i].scrolling && abs(actual_y - engine.scrolls[i].current_y) > 2.0 {
                engine.scrolls[i].current_y = actual_y;
                engine.scrolls[i].target_y = actual_y;
                engine.scrolls[i].scrolling = false;
            } else {
                engine.scrolls[i].current_y = actual_y;
            }
            return;
        }
    }
}

fn scroll_bar_alpha(id: i64) -> f32 {
    for i in engine.scrolls.len {
        if engine.scrolls[i].active && engine.scrolls[i].id == id {
            return engine.scrolls[i].bar_alpha;
        }
    }
    return 0.0;
}

fn tick_frame(hover: i64, capture: i64, now_ms: i64, reduced: bool, focused: bool,
              has_typing: bool) -> TickResult {
    var res = TickResult { .. };
    engine.enabled = true;
    engine.reduced = reduced;
    engine.now_ms = now_ms;

    // 1. Targeted hover & press springs (KUI 140ms hover / 90ms press)
    let h_id = if is_interactive_hover(hover) { hover } else { 0 };
    if h_id != engine.hover {
        if engine.hover > 0 {
            let cur = kgpui::sample(engine.hover_slide, 1.0, OMEGA_FAST, now_ms, reduced);
            engine.prev_hover = engine.hover;
            engine.prev_slide = kgpui::Slide { from: cur.value, velocity: cur.speed, at: now_ms };
        }
        engine.hover = h_id;
        engine.hover_slide = kgpui::Slide { from: 0.0, velocity: 0.0, at: now_ms };
        res.tree_dirty = true;
    }
    if capture != engine.capture {
        let cur_p = kgpui::sample(engine.press_slide, if engine.capture > 0 { 1.0 } else { 0.0 }, OMEGA_INSTANT, now_ms, reduced);
        engine.capture = capture;
        engine.press_slide = kgpui::Slide { from: cur_p.value, velocity: cur_p.speed, at: now_ms };
        res.tree_dirty = true;
    }

    if engine.hover > 0 {
        let s = kgpui::sample(engine.hover_slide, 1.0, OMEGA_FAST, now_ms, reduced);
        engine.hover_val = clamp01(s.value);
        engine.hover_active = s.active;
        if s.active { res.tree_dirty = true; res.animating = true; }
    } else {
        engine.hover_val = 0.0;
        engine.hover_active = false;
    }
    if engine.prev_hover > 0 {
        let ps = kgpui::sample(engine.prev_slide, 0.0, OMEGA_FAST, now_ms, reduced);
        engine.prev_val = clamp01(ps.value);
        if ps.active {
            res.tree_dirty = true;
            res.animating = true;
        } else {
            engine.prev_hover = 0;
            engine.prev_val = 0.0;
        }
    }
    let p_target: f32 = if engine.capture > 0 && engine.capture == hover { 1.0 } else { 0.0 };
    let prs = kgpui::sample(engine.press_slide, p_target, OMEGA_INSTANT, now_ms, reduced);
    engine.press_val = clamp01(prs.value);
    engine.press_active = prs.active;
    if prs.active { res.tree_dirty = true; res.animating = true; }

    // 2. If previous render reported active springs (switches/tabs/drawers/modals/toasts/messages),
    //    rebuild next frame until begin_render() sees all springs settled!
    if engine.animating {
        res.tree_dirty = true;
        res.animating = true;
    }

    // 3. Smooth Wheel Scroll + KUI 900ms Auto-Hiding Overlay Scrollbar (PAINT-ONLY: zero tree rebuild!)
    for i in engine.scrolls.len {
        if !engine.scrolls[i].active { continue; }
        if engine.scrolls[i].scrolling {
            let ss = kgpui::sample(engine.scrolls[i].slide, engine.scrolls[i].target_y, OMEGA_SCROLL, now_ms, reduced);
            engine.scrolls[i].current_y = ss.value;
            res.scroll_dirty = true;
            res.paint_dirty = true;
            if ss.active && abs(ss.value - engine.scrolls[i].target_y) > 0.35 {
                res.animating = true;
            } else {
                engine.scrolls[i].current_y = engine.scrolls[i].target_y;
                engine.scrolls[i].scrolling = false;
            }
        }
        // Auto-hide overlay scrollbar 900ms after last scroll activity (KUI ScrollArea spec)
        if engine.scrolls[i].bar.target && !engine.scrolls[i].scrolling && now_ms - engine.scrolls[i].last_act >= 900 {
            kgpui::retarget(engine.scrolls[i].bar, false, OMEGA_CALM, now_ms, reduced);
        }
        let bs = kgpui::transition_sample(engine.scrolls[i].bar, if engine.scrolls[i].bar.target { OMEGA_FAST } else { OMEGA_CALM }, now_ms, reduced);
        let na = clamp01(bs.value);
        if abs(na - engine.scrolls[i].bar_alpha) > 0.004 {
            engine.scrolls[i].bar_alpha = na;
            res.paint_dirty = true;
        }
        if bs.active || (engine.scrolls[i].bar.target && now_ms - engine.scrolls[i].last_act < 920) {
            res.animating = true;
        } else if !engine.scrolls[i].scrolling && na <= 0.005 {
            engine.scrolls[i].bar_alpha = 0.0;
            engine.scrolls[i].active = false;
        }
    }

    // 4. Typing indicator subtle 3-dot pulse (throttled to ~20fps so CPU stays tiny)
    if has_typing && focused && !reduced {
        if ((now_ms / 50) != ((now_ms - 16) / 50)) {
            res.tree_dirty = true;
        }
        res.animating = true;
    }

    // 5. Caret blink: PAINT-ONLY (never triggers expensive tree rebuild / text shaping!)
    var caret = true;
    if focused && !reduced {
        caret = ((now_ms / 530) % 2) == 0;
    }
    if caret != engine.caret_on {
        engine.caret_on = caret;
        res.paint_dirty = true;
    }
    return res;
}

fn hover_t(id: i64) -> f32 {
    if !engine.enabled { return 0.0; }
    if engine.hover == id { return engine.hover_val; }
    if engine.prev_hover == id { return engine.prev_val; }
    return 0.0;
}

fn press_t(id: i64) -> f32 {
    if !engine.enabled || engine.capture != id { return 0.0; }
    return engine.press_val;
}

// KUI Switch spring: returns (pos_0_to_1, stretch_0_to_1)
fn sample_switch(id: i64, checked: bool, pressed: bool) -> f32, f32 {
    let target_pos: f32 = if checked { 1.0 } else { 0.0 };
    if !engine.enabled || engine.reduced {
        return target_pos, 0.0;
    }
    var idx: i64 = -1;
    var empty: i64 = -1;
    for i in engine.switches.len {
        if engine.switches[i].id == id { idx = i; break; }
        if !engine.switches[i].ready && empty < 0 { empty = i; }
    }
    if idx < 0 {
        idx = if empty >= 0 { empty } else { 0 };
        engine.switches[idx] = SwitchSlot {
            id: id,
            pos: kgpui::Slide { from: target_pos, velocity: 0.0, at: engine.now_ms - 2000 },
            stretch: kgpui::Slide { from: 0.0, velocity: 0.0, at: engine.now_ms - 2000 },
            checked: checked,
            pressed: pressed,
            ready: true,
        };
    }
    let now = engine.now_ms;
    if engine.switches[idx].checked != checked {
        let cur = kgpui::sample(engine.switches[idx].pos, if engine.switches[idx].checked { 1.0 } else { 0.0 }, OMEGA_SMOOTH, now, false);
        engine.switches[idx].pos = kgpui::Slide { from: cur.value, velocity: cur.speed, at: now };
        engine.switches[idx].checked = checked;
    }
    if engine.switches[idx].pressed != pressed {
        let cur_s = kgpui::sample(engine.switches[idx].stretch, if engine.switches[idx].pressed { 1.0 } else { 0.0 }, OMEGA_SNAPPY, now, false);
        engine.switches[idx].stretch = kgpui::Slide { from: cur_s.value, velocity: cur_s.speed, at: now };
        engine.switches[idx].pressed = pressed;
    }
    let ps = kgpui::sample(engine.switches[idx].pos, target_pos, OMEGA_SMOOTH, now, false);
    let ss = kgpui::sample(engine.switches[idx].stretch, if pressed { 1.0 } else { 0.0 }, OMEGA_SNAPPY, now, false);
    if ps.active || ss.active { engine.animating = true; }
    return clamp01(ps.value), clamp01(ss.value);
}

// KUI sliding scalar (nav pill, tab underline)
fn follow_scalar(v: kgpui::AnimatedValue&, target: f32, seconds: f32) -> f32 {
    if !engine.enabled || engine.reduced {
        v.target = target;
        v.ready = true;
        v.slide = kgpui::Slide { from: target, velocity: 0.0, at: engine.now_ms - 2000 };
        return target;
    }
    let s = kgpui::follow(v, target, seconds, engine.now_ms, false);
    if s.active { engine.animating = true; }
    return s.value;
}

fn snap_scalar(v: kgpui::AnimatedValue&, target: f32) -> f32 {
    v.target = target;
    v.ready = true;
    v.slide = kgpui::Slide { from: target, velocity: 0.0, at: engine.now_ms - 2000 };
    return target;
}

// KUI Liquid-Glass Asymmetric Segmented Stretch (KUI/components/glass_segmented.k:293-311):
// Leading edge glides fast (0.24s), trailing edge trails elastically (0.46s),
// returning (left_dp, width_dp, stretch_0_to_1) so the thumb stretches & compresses vertically!
fn sample_glass_seg(sg: SegGlass&, target_idx: f32, pad_left: f32, cell_w: f32) -> f32, f32, f32 {
    let tl = target_idx;
    let tr = target_idx + 1.0;
    if !engine.enabled || engine.reduced {
        sg.last_idx = target_idx;
        sg.left = kgpui::AnimatedValue { slide: kgpui::Slide { from: tl, velocity: 0.0, at: engine.now_ms - 2000 }, target: tl, ready: true };
        sg.right = kgpui::AnimatedValue { slide: kgpui::Slide { from: tr, velocity: 0.0, at: engine.now_ms - 2000 }, target: tr, ready: true };
        return pad_left + tl * cell_w, cell_w, 0.0;
    }
    if sg.last_idx < 0.0 {
        sg.last_idx = target_idx;
        sg.forward = true;
        sg.left = kgpui::AnimatedValue { slide: kgpui::Slide { from: tl, velocity: 0.0, at: engine.now_ms - 2000 }, target: tl, ready: true };
        sg.right = kgpui::AnimatedValue { slide: kgpui::Slide { from: tr, velocity: 0.0, at: engine.now_ms - 2000 }, target: tr, ready: true };
    } else if target_idx != sg.last_idx {
        sg.forward = target_idx > sg.last_idx;
        sg.last_idx = target_idx;
    }
    let ls = kgpui::follow(sg.left, tl, if sg.forward { 0.44 } else { 0.22 }, engine.now_ms, false);
    let rs = kgpui::follow(sg.right, tr, if sg.forward { 0.22 } else { 0.44 }, engine.now_ms, false);
    if ls.active || rs.active { engine.animating = true; }
    let l_pos = ls.value;
    let r_pos = if rs.value > l_pos + 0.5 { rs.value } else { l_pos + 0.5 };
    let span = r_pos - l_pos;
    var stretch = abs(span - 1.0);
    if stretch > 1.0 { stretch = 1.0; }
    return pad_left + l_pos * cell_w, span * cell_w, stretch;
}

// KUI Disclosure / Overlay transition (open_omega vs close_omega)
fn follow_transition(tr: kgpui::Transition&, open: bool, open_omega: f32, close_omega: f32) -> f32 {
    if !engine.enabled || engine.reduced {
        tr.target = open;
        tr.slide = kgpui::Slide { from: if open { 1.0 } else { 0.0 }, velocity: 0.0, at: engine.now_ms - 2000 };
        return if open { 1.0 } else { 0.0 };
    }
    let omega = if open { open_omega } else { close_omega };
    if tr.target != open {
        kgpui::retarget(tr, open, omega, engine.now_ms, false);
    }
    let s = kgpui::transition_sample(tr, omega, engine.now_ms, false);
    if s.active { engine.animating = true; }
    return clamp01(s.value);
}

// KUI Toast with smooth 160ms exit retention (never vanishes abruptly)
fn sample_toast(text: const u8[:]) -> f32 {
    let has_now = text.len > 0;
    if has_now {
        engine.last_toast.clear();
        let n = if text.len > 256 { 256 } else { text.len };
        engine.last_toast.append(text[0..n]);
    }
    let a = follow_transition(engine.toast, has_now, OMEGA_SNAPPY, OMEGA_FAST);
    if !has_now && a <= 0.02 {
        engine.last_toast.clear();
        return 0.0;
    }
    return a;
}

// KUI Modal / Popover entrance pulse (restarts cleanly whenever the active modal/popover key changes)
fn sample_modal_open(modal_kind: i32) -> f32 {
    if !engine.enabled || engine.reduced {
        engine.last_modal = modal_kind;
        return if modal_kind != 0 { 1.0 } else { 0.0 };
    }
    if modal_kind != engine.last_modal {
        engine.last_modal = modal_kind;
        if modal_kind != 0 {
            engine.modal = kgpui::Transition { slide: kgpui::Slide { from: 0.0, velocity: 0.0, at: engine.now_ms }, target: true };
        }
    }
    if modal_kind == 0 { return 0.0; }
    let s = kgpui::transition_sample(engine.modal, OMEGA_SMOOTH, engine.now_ms, false);
    if s.active { engine.animating = true; }
    return clamp01(s.value);
}

fn sample_popover_open(popover_key: i64) -> f32 {
    if !engine.enabled || engine.reduced {
        engine.last_popover_key = popover_key;
        return if popover_key != 0 { 1.0 } else { 0.0 };
    }
    if popover_key != engine.last_popover_key {
        engine.last_popover_key = popover_key;
        if popover_key != 0 {
            engine.popover = kgpui::Transition { slide: kgpui::Slide { from: 0.0, velocity: 0.0, at: engine.now_ms }, target: true };
        }
    }
    if popover_key == 0 { return 0.0; }
    let s = kgpui::transition_sample(engine.popover, OMEGA_SNAPPY, engine.now_ms, false);
    if s.active { engine.animating = true; }
    return clamp01(s.value);
}

fn sample_settings_page_fade(page: i64) -> f32 {
    if !engine.enabled || engine.reduced {
        engine.last_set_page = page;
        return 1.0;
    }
    if page != engine.last_set_page {
        if engine.last_set_page >= 0 {
            engine.set_page_slide = kgpui::Slide { from: 0.0, velocity: 0.0, at: engine.now_ms };
        }
        engine.last_set_page = page;
    }
    let s = kgpui::sample(engine.set_page_slide, 1.0, OMEGA_FAST, engine.now_ms, false);
    if s.active { engine.animating = true; }
    return clamp01(s.value);
}

fn conv_hash(target: const u8[:], ch_type: i32) -> u64 {
    var h: u64 = 14695981039346656037 ^ (ch_type as u64);
    for b in target { h = (h ^ b) * 1099511628211; }
    return h;
}

fn sample_conv_fade(target: const u8[:], ch_type: i32) -> f32 {
    let h = conv_hash(target, ch_type);
    if !engine.enabled || engine.reduced {
        engine.last_conv_hash = h;
        return 1.0;
    }
    if h != engine.last_conv_hash {
        if engine.last_conv_hash != 0 {
            engine.conv_slide = kgpui::Slide { from: 0.0, velocity: 0.0, at: engine.now_ms };
        }
        engine.last_conv_hash = h;
    }
    let s = kgpui::sample(engine.conv_slide, 1.0, OMEGA_FAST, engine.now_ms, false);
    if s.active { engine.animating = true; }
    return clamp01(s.value);
}

// KUI ChatThread Message Arrival Tracking (160ms fade + upward rise for newly sent/received bubbles)
fn msg_key(msg_id: const u8[:], client_id: const u8[:], seq: i64, ts: i64) -> u64 {
    var h: u64 = 14695981039346656037 ^ (seq as u64) ^ ((ts as u64) * 2654435761);
    let src = if client_id.len > 0 { client_id } else { msg_id };
    for b in src { h = (h ^ b) * 1099511628211; }
    if h == 0 { h = 1; }
    return h;
}

fn sync_thread_tail(target: const u8[:], ch_type: i32, active_count: i64, tail_key: u64) {
    let ch = conv_hash(target, ch_type);
    if !engine.enabled || engine.reduced {
        engine.msg_conv_hash = ch;
        engine.msg_last_count = active_count;
        engine.msg_last_tail_key = tail_key;
        return;
    }
    if ch != engine.msg_conv_hash {
        engine.msg_conv_hash = ch;
        engine.msg_last_count = active_count;
        engine.msg_last_tail_key = tail_key;
        return;
    }
    if active_count > engine.msg_last_count && tail_key != 0 && tail_key != engine.msg_last_tail_key {
        let slot = engine.msg_arrival_head % 16;
        engine.msg_arrivals[slot] = MsgArrival { key: tail_key, started_ms: engine.now_ms };
        engine.msg_arrival_head += 1;
    }
    engine.msg_last_count = active_count;
    engine.msg_last_tail_key = tail_key;
}

fn sample_msg_enter(key: u64) -> f32 {
    if !engine.enabled || engine.reduced || key == 0 { return 1.0; }
    for i in engine.msg_arrivals.len {
        if engine.msg_arrivals[i].key == key {
            let age = engine.now_ms - engine.msg_arrivals[i].started_ms;
            if age < 0 { return 0.0; }
            if age >= 170 {
                engine.msg_arrivals[i].key = 0;
                return 1.0;
            }
            engine.animating = true;
            return kui_ease(age / 160.0);
        }
    }
    return 1.0;
}

// Smooth 3-dot wave phase [0..1] for typing indicator dot i ∈ {0, 1, 2}
fn typing_dot_alpha(dot_idx: i64) -> f32 {
    if !engine.enabled || engine.reduced { return 0.72; }
    let phase = ((engine.now_ms as f64) * 0.0052) - dot_idx * 0.85;
    let wave = 0.5 + 0.5 * (sin(phase) as f32);
    return 0.28 + 0.72 * wave;
}

// KUI Top-Level Workspace Module Crossfade (NAV_CHATS <-> NAV_CONTACTS <-> NAV_SETTINGS)
fn sample_nav_fade(nav: i32) -> f32 {
    if !engine.enabled || engine.reduced {
        engine.last_nav = nav;
        return 1.0;
    }
    if nav != engine.last_nav {
        if engine.last_nav >= 0 {
            engine.nav_slide = kgpui::Slide { from: 0.0, velocity: 0.0, at: engine.now_ms };
        }
        engine.last_nav = nav;
    }
    let s = kgpui::sample(engine.nav_slide, 1.0, OMEGA_FAST, engine.now_ms, false);
    if s.active { engine.animating = true; }
    return clamp01(s.value);
}

// KUI Contacts Detail Card Crossfade
fn sample_contact_fade(key: u64) -> f32 {
    if !engine.enabled || engine.reduced {
        engine.last_contact_key = key;
        return 1.0;
    }
    if key != engine.last_contact_key {
        if engine.last_contact_key != 0 {
            engine.contact_slide = kgpui::Slide { from: 0.0, velocity: 0.0, at: engine.now_ms };
        }
        engine.last_contact_key = key;
    }
    let s = kgpui::sample(engine.contact_slide, 1.0, OMEGA_FAST, engine.now_ms, false);
    if s.active { engine.animating = true; }
    return clamp01(s.value);
}

// KUI Reactions Tactile Kick (KUI/components/reactions.k: omega 20.14 decay pulse on toggle)
fn kick_reaction(msg_id: const u8[:], emoji: const u8[:]) {
    if !engine.enabled || engine.reduced { return; }
    var h: u64 = 14695981039346656037;
    for b in msg_id { h = (h ^ b) * 1099511628211; }
    h = (h ^ 0x5f) * 1099511628211;
    for b in emoji { h = (h ^ b) * 1099511628211; }
    if h == 0 { h = 1; }
    let slot = engine.react_kick_head % 8;
    engine.react_kicks[slot] = MsgArrival { key: h, started_ms: engine.now_ms };
    engine.react_kick_head += 1;
    engine.animating = true;
}

fn sample_reaction_kick(msg_id: const u8[:], emoji: const u8[:]) -> f32 {
    if !engine.enabled || engine.reduced || msg_id.len == 0 { return 0.0; }
    var h: u64 = 14695981039346656037;
    for b in msg_id { h = (h ^ b) * 1099511628211; }
    h = (h ^ 0x5f) * 1099511628211;
    for b in emoji { h = (h ^ b) * 1099511628211; }
    if h == 0 { h = 1; }
    for i in engine.react_kicks.len {
        if engine.react_kicks[i].key == h {
            let age = engine.now_ms - engine.react_kicks[i].started_ms;
            if age < 0 || age >= 220 {
                engine.react_kicks[i].key = 0;
                return 0.0;
            }
            engine.animating = true;
            let t = clamp01(age / 220.0);
            return (1.0 - t) * (1.0 - t);
        }
    }
    return 0.0;
}
