// KChat Mobile Interface Layer: Pure-K KMOB v3 Binary DrawList Builder & Hit-Test Registry.
// Encodes the exact 32-byte header + 40-byte KmobOp + 24-byte KmobSem + UTF-8 string pool
// rendered by kmobile's Android KMobileRenderView and KMobile Desktop Studio.

namespace mobile_kmob;

import std;

const KMOB_MAGIC:   u32 = 0x4B4D4F42;
const KMOB_VERSION: i32 = 3;

const FLAG_DARK_MODE:      i32 = 1;
const FLAG_WANTS_KEYBOARD: i32 = 2;
const FLAG_NEEDS_TICK:     i32 = 4;
const FLAG_RESTART_INPUT:  i32 = 8; // Reset IME context without hiding the keyboard.

const OP_QUAD:          i32 = 1;
const OP_TEXT:          i32 = 2;
const OP_CLIP_PUSH:     i32 = 3;
const OP_CLIP_POP:      i32 = 4;
const OP_SHADOW:        i32 = 5;
const OP_VEC_LINE:      i32 = 6;
const OP_LAYER_BEGIN:   i32 = 7;
const OP_LAYER_END:     i32 = 8;
const OP_LAYER_DELTA:   i32 = 9;
const OP_BACKDROP_BLUR: i32 = 10;
const OP_IMAGE:         i32 = 11;

const ALIGN_LEFT:   i32 = 0;
const ALIGN_CENTER: i32 = 1;
const ALIGN_RIGHT:  i32 = 2;

const TEXT_MULTILINE: i32 = 4096;
const TEXT_ELLIPSIS:  i32 = 8192;
const TEXT_RTL:       i32 = 16384;
const TEXT_VCENTER:   i32 = 32768;

const APP_ICON_IMAGE_ID:  i32 = 200;
const AUTH_BG_IMAGE_ID:   i32 = 201;
const HEAT_PILL_IMAGE_ID: i32 = 202;
const BRAND_ALL_IMAGE_ID: i32 = 203;
const BRAND_GH_IMAGE_ID:  i32 = 204;
const BRAND_HN_IMAGE_ID:  i32 = 205;
const BRAND_X_IMAGE_ID:   i32 = 206;

const FIT_COVER:   i32 = 0;
const FIT_CONTAIN: i32 = 1;
const FIT_STRETCH: i32 = 2;

const ROLE_REGION:     i32 = 0;
const ROLE_BUTTON:     i32 = 1;
const ROLE_TAB:        i32 = 2;
const ROLE_TEXT_INPUT: i32 = 3;
const ROLE_LABEL:      i32 = 4;

struct HitZone {
    action:      i32 = 0,
    arg_i:       i32 = 0,
    x:           i32 = 0,
    y:           i32 = 0,
    w:           i32 = 0,
    h:           i32 = 0,
    long_action: i32 = 0,
    link_start: i64 = -1,
}

root struct FrameBuilder {
    w:              i32          = 393,
    h:              i32          = 852,
    scale:          i32          = 3,
    dark:           bool         = true,
    restart_input: bool = false,
    wants_keyboard: bool         = false,
    needs_tick:     bool         = false,
    accept_hits:    bool         = true,
    hit_top: i32 = 0,
    hit_bottom: i32 = 4096,
    reload_gen:     i32          = 1,
    counter:        i32          = 0,
    clear_rgba:     u32          = 0x0f1117ff,
    op_cnt:         i32          = 0,
    sem_cnt:        i32          = 0,
    ops_raw:        u8[>..]      = [],
    sems_raw:       u8[>..]      = [],
    txt_pool:       u8[>..]      = [],
    hits:           HitZone[>..] = [],
}

fn rgba(hex24: u32, alpha: u32 = 255) -> u32 {
    return ((hex24 & 0xffffff) << 8) | (alpha & 0xff);
}

fn push_u16(buf: u8[>..]&, v: i32) {
    buf.push((v & 255) as! u8);
    buf.push(((v >> 8) & 255) as! u8);
}

fn push_i32(buf: u8[>..]&, v: i32) {
    buf.push((v & 255) as! u8);
    buf.push(((v >> 8) & 255) as! u8);
    buf.push(((v >> 16) & 255) as! u8);
    buf.push(((v >> 24) & 255) as! u8);
}

fn push_u32(buf: u8[>..]&, v: u32) {
    buf.push((v & 255) as! u8);
    buf.push(((v >> 8) & 255) as! u8);
    buf.push(((v >> 16) & 255) as! u8);
    buf.push(((v >> 24) & 255) as! u8);
}

fn reset(fb: FrameBuilder&, w: i32, h: i32, scale: i32, dark: bool, clear_c: u32, reload_gen: i32, counter: i32) {
    fb.w = if w < 160 { 160 } else if w > 4096 { 4096 } else { w };
    fb.h = if h < 160 { 160 } else if h > 4096 { 4096 } else { h };
    fb.scale = if scale < 1 { 1 } else if scale > 4 { 4 } else { scale };
    fb.dark = dark;
    fb.restart_input = false;
    fb.wants_keyboard = false;
    fb.needs_tick = false;
    fb.accept_hits = true;
    fb.hit_top = 0;
    fb.hit_bottom = fb.h;
    fb.reload_gen = if reload_gen < 1 { 1 } else { reload_gen };
    fb.counter = counter;
    fb.clear_rgba = clear_c;
    fb.op_cnt = 0;
    fb.sem_cnt = 0;
    fb.ops_raw.clear();
    fb.sems_raw.clear();
    fb.txt_pool.clear();
    fb.hits.clear();
}

fn alloc_text(fb: FrameBuilder&, s: const u8[:], off_out: i32&, len_out: i32&) -> bool {
    off_out = 0;
    len_out = 0;
    if s.len == 0 { return false; }
    let cur = fb.txt_pool.len as! i32;
    if cur >= 65500 { return false; }
    var n = s.len;
    if cur + (n as! i32) > 65500 {
        n = 65500 - cur;
        while n > 0 && (s[n] & 0xc0) == 0x80 { n -= 1; }
    }
    if n <= 0 { return false; }
    off_out = cur;
    len_out = n as! i32;
    fb.txt_pool.append(s[..n]);
    return true;
}

fn push_op(fb: FrameBuilder&, kind: i32, x: i32, y: i32, w: i32, h: i32, rad: i32, aux: i32,
           fill: u32, border: u32, aux2: i32, t_off: i32, t_len: i32) {
    if fb.op_cnt >= 4090 { return; }
    let r_cl = if rad < 0 { 0 } else if rad > 65535 { 65535 } else { rad };
    let a_cl = if aux < 0 { 0 } else if aux > 65535 { 65535 } else { aux };
    push_i32(fb.ops_raw, kind);
    push_i32(fb.ops_raw, x);
    push_i32(fb.ops_raw, y);
    push_i32(fb.ops_raw, w);
    push_i32(fb.ops_raw, h);
    push_i32(fb.ops_raw, (r_cl & 65535) | ((a_cl & 65535) << 16));
    push_u32(fb.ops_raw, fill);
    push_u32(fb.ops_raw, border);
    push_i32(fb.ops_raw, aux2);
    push_i32(fb.ops_raw, (t_off & 65535) | ((t_len & 65535) << 16));
    fb.op_cnt += 1;
}

fn rect(fb: FrameBuilder&, x: i32, y: i32, w: i32, h: i32, rad: i32, fill: u32, border: u32 = 0, border_w: i32 = 0) {
    push_op(fb, OP_QUAD, x, y, w, h, rad, border_w, fill, border, 0, 0, 0);
}

fn rect_grad(fb: FrameBuilder&, x: i32, y: i32, w: i32, h: i32, rad: i32, top_rgba: u32, bot_rgba: u32) {
    push_op(fb, OP_QUAD, x, y, w, h, rad, 0, top_rgba, bot_rgba, 2, 0, 0);
}

fn rect_asym(fb: FrameBuilder&, x: i32, y: i32, w: i32, h: i32, tl: i32, tr: i32, br: i32, bl: i32,
             fill: u32, border: u32 = 0, border_w: i32 = 0) {
    let c0 = if tl < 0 { 0 } else if tl > 63 { 63 } else { tl };
    let c1 = if tr < 0 { 0 } else if tr > 63 { 63 } else { tr };
    let c2 = if br < 0 { 0 } else if br > 63 { 63 } else { br };
    let c3 = if bl < 0 { 0 } else if bl > 63 { 63 } else { bl };
    let packed = 16777216 | c0 | (c1 << 6) | (c2 << 12) | (c3 << 18);
    push_op(fb, OP_QUAD, x, y, w, h, c0, border_w, fill, border, packed, 0, 0);
}

// WeChat speech bubble side pointer (dir: 3=left, 4=right, 5=upward popover tip)
fn triangle(fb: FrameBuilder&, x: i32, y: i32, w: i32, h: i32, dir: i32, fill: u32) {
    push_op(fb, OP_QUAD, x, y, w, h, 0, 0, fill, 0, dir, 0, 0);
}

fn shadow(fb: FrameBuilder&, x: i32, y: i32, w: i32, h: i32, rad: i32, blur: i32, color: u32) {
    push_op(fb, OP_SHADOW, x, y, w, h, rad, blur, color, 0, 0, 0, 0);
}

fn line(fb: FrameBuilder&, x1: i32, y1: i32, x2: i32, y2: i32, stroke_x10: i32, color: u32) {
    push_op(fb, OP_VEC_LINE, x1, y1, x2, y2, 0, stroke_x10, color, 0, 0, 0, 0);
}

fn clip_push(fb: FrameBuilder&, x: i32, y: i32, w: i32, h: i32, rad: i32 = 0) {
    push_op(fb, OP_CLIP_PUSH, x, y, w, h, rad, 0, 0, 0, 0, 0, 0);
}

fn clip_pop(fb: FrameBuilder&) {
    push_op(fb, OP_CLIP_POP, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
}

// GPU Layer composition helpers (KMOB v3 OP_LAYER_BEGIN=7, OP_LAYER_END=8, OP_LAYER_DELTA=9)
fn layer_begin(fb: FrameBuilder&, x: i32, y: i32, w: i32, h: i32, alpha_u8: i32 = 255) {
    let a = if alpha_u8 < 0 { 0 } else if alpha_u8 > 255 { 255 } else { alpha_u8 };
    push_op(fb, OP_LAYER_BEGIN, x, y, w, h, 0, 0, 0, 0, a, 0, 0);
}

fn layer_end(fb: FrameBuilder&) {
    push_op(fb, OP_LAYER_END, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
}

fn layer_translate(fb: FrameBuilder&, tx: i32, ty: i32) {
    if tx == 0 && ty == 0 { return; }
    push_op(fb, OP_LAYER_DELTA, tx, ty, 1000, 255, 0, 0, 0, 0, 0, 0, 0);
}

fn layer_scale_pivot(fb: FrameBuilder&, px: i32, py: i32, scale_milli: i32) {
    let sc = if scale_milli < 50 { 50 } else if scale_milli > 4000 { 4000 } else { scale_milli };
    if sc == 1000 { return; }
    let cx = if px < 0 { 0 } else if px > 65535 { 65535 } else { px };
    let cy = if py < 0 { 0 } else if py > 65535 { 65535 } else { py };
    push_op(fb, OP_LAYER_DELTA, 0, 0, sc, 255, cx, cy, 0, 0, 0, 0, 0);
}

fn image(fb: FrameBuilder&, x: i32, y: i32, w: i32, h: i32, rad: i32, image_id: i32, fit: i32 = FIT_COVER, turns: i32 = 0) {
    if turns < 0 || turns > 3 || image_id < 1 { return; }
    push_op(fb, OP_IMAGE, x, y, w, h, rad, image_id, 0xffffffff, turns as! u32, fit, 0, 0);
}

fn text(fb: FrameBuilder&, x: i32, y: i32, w: i32, h: i32, s: const u8[:], font_pt: i32, weight: i32,
        color: u32, align: i32 = ALIGN_LEFT, ellipsis: bool = false, rtl: bool = false, vcenter: bool = false) {
    var off: i32 = 0;
    var len: i32 = 0;
    if !alloc_text(fb, s, off, len) { return; }
    let wt = if weight < 100 { 400 } else if weight > 900 { 900 } else { weight };
    let al = if align < 0 || align > 2 { 0 } else { align };
    var packed = wt + (al * 1024);
    if !ellipsis { packed += TEXT_MULTILINE; } else { packed += TEXT_ELLIPSIS; }
    if rtl { packed += TEXT_RTL; }
    if vcenter { packed += TEXT_VCENTER; }
    push_op(fb, OP_TEXT, x, y, w, h, 0, font_pt * 10, color, 0, packed, off, len);
}

fn add_sem(fb: FrameBuilder&, role: i32, x: i32, y: i32, w: i32, h: i32, id_s: const u8[:], label: const u8[:], edit_limit: i32 = 0) {
    if fb.sem_cnt >= 250 { return; }
    var ioff: i32 = 0; var ilen: i32 = 0;
    var loff: i32 = 0; var llen: i32 = 0;
    let uid = str(if id_s.len > 0 { id_s } else { "node" }, "_", fb.sem_cnt);
    let _ = alloc_text(fb, uid[..], ioff, ilen);
    let _ = alloc_text(fb, label, loff, llen);
    push_i32(fb.sems_raw, role);
    push_i32(fb.sems_raw, (x & 65535) | ((y & 65535) << 16));
    push_i32(fb.sems_raw, (w & 65535) | ((h & 65535) << 16));
    push_i32(fb.sems_raw, (ioff & 65535) | ((ilen & 65535) << 16));
    push_i32(fb.sems_raw, (loff & 65535) | ((llen & 65535) << 16));
    push_i32(fb.sems_raw, if role == ROLE_TEXT_INPUT && llen == label.len { edit_limit } else { 0 });
    fb.sem_cnt += 1;
}

fn add_hit(fb: FrameBuilder&, action: i32, arg_i: i32, x: i32, y: i32, w: i32, h: i32,
           role: i32 = ROLE_BUTTON, id_s: const u8[:] = "", label: const u8[:] = "", long_action: i32 = 0, link_start: i64 = -1, edit_limit: i32 = 0) {
    if !fb.accept_hits { return; }
    let top = if y < fb.hit_top { fb.hit_top } else { y };
    let bottom = if y + h > fb.hit_bottom { fb.hit_bottom } else { y + h };
    if bottom <= top || w <= 0 { return; }
    fb.hits.push(HitZone { action: action, arg_i: arg_i, x: x, y: top, w: w, h: bottom - top, long_action: long_action, link_start: link_start });
    if id_s.len > 0 || label.len > 0 {
        add_sem(fb, role, x, top, w, bottom - top, id_s, label, edit_limit);
    }
}

fn hit_test(fb: const FrameBuilder&, px: i32, py: i32, out: HitZone&) -> bool {
    var i = fb.hits.len - 1;
    while i >= 0 {
        let hz = fb.hits[i];
        if px >= hz.x && px < hz.x + hz.w && py >= hz.y && py < hz.y + hz.h {
            out = hz;
            return true;
        }
        i -= 1;
    }
    return false;
}

fn encode(fb: const FrameBuilder&, out: u8[>..]&) -> i32 {
    out.clear();
    var flags: i32 = 0;
    if fb.dark { flags |= FLAG_DARK_MODE; }
    if fb.wants_keyboard { flags |= FLAG_WANTS_KEYBOARD; }
    if fb.wants_keyboard && fb.restart_input { flags |= FLAG_RESTART_INPUT; }
    if fb.needs_tick { flags |= FLAG_NEEDS_TICK; }
    push_u32(out, KMOB_MAGIC);
    push_u16(out, KMOB_VERSION);
    push_u16(out, flags);
    push_u16(out, fb.w);
    push_u16(out, fb.h);
    push_u16(out, fb.scale);
    push_u16(out, fb.op_cnt);
    push_u16(out, fb.sem_cnt);
    push_u16(out, fb.reload_gen);
    push_i32(out, fb.txt_pool.len as! i32);
    push_u32(out, fb.clear_rgba);
    push_i32(out, fb.counter);
    if fb.ops_raw.len > 0 { out.append(fb.ops_raw[..]); }
    if fb.sems_raw.len > 0 { out.append(fb.sems_raw[..]); }
    if fb.txt_pool.len > 0 { out.append(fb.txt_pool[..]); }
    return out.len as! i32;
}
