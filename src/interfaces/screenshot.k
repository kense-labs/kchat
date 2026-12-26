// KChat Client Interface Layer: WeChat-Equivalent Interactive Screenshot & Annotation Overlay.
// Features: frozen full-screen display capture, hover window auto-snap, magnifier loupe + HEX color
// picker ('C' to copy), 8-handle resizable selection, 6 annotation tools (Rect, Ellipse, Arrow,
// Pen, Mosaic, Text), 6 WeChat colors, 3 stroke widths, Undo, Pin-to-Screen, Save, Copy & Send.

namespace screenshot;

import std;
import kgpui;
import kgpui.desktop;
import gfx;
import src.interfaces.theme;
import src.interfaces.brand;
import src.interfaces.media_io;
import src.interfaces.screen_cap;
import src.infrastructure.attachments;

const TOOL_NONE:    i32 = 0;
const TOOL_RECT:    i32 = 1;
const TOOL_ELLIPSE: i32 = 2;
const TOOL_ARROW:   i32 = 3;
const TOOL_PEN:     i32 = 4;
const TOOL_MOSAIC:  i32 = 5;
const TOOL_TEXT:    i32 = 6;

const DRAG_NONE:    i32 = 0;
const DRAG_CREATE:  i32 = 1;
const DRAG_MOVE:    i32 = 2;
const DRAG_NW:      i32 = 3;
const DRAG_N:       i32 = 4;
const DRAG_NE:      i32 = 5;
const DRAG_E:       i32 = 6;
const DRAG_SE:      i32 = 7;
const DRAG_S:       i32 = 8;
const DRAG_SW:      i32 = 9;
const DRAG_W:       i32 = 10;
const DRAG_DRAW:    i32 = 11;

const OUT_NONE:     i32 = 0;
const OUT_CANCEL:   i32 = 1;
const OUT_SEND:     i32 = 2;
const OUT_COPY:     i32 = 3;
const OUT_SAVE:     i32 = 4;
const OUT_PIN:      i32 = 5;
const OUT_COLOR:    i32 = 6;

const COLORS: i64[6] = [0xff3b30, 0xffcc00, 0x34c759, 0x007aff, 0xffffff, 0x1c1c1e];
const WIDTHS: f32[3] = [2.5, 4.5, 7.5];

const SCREEN_ASSET_KEY: i64 = 9200;
const LOUPE_ASSET_KEY:  i64 = 9201;

struct Pt {
    x: f32 = 0.0,
    y: f32 = 0.0,
}

struct Shape {
    kind:     i32       = 0,
    color:    i64       = 0xff3b30,
    stroke:   f32       = 3.0,
    x0:       f32       = 0.0,
    y0:       f32       = 0.0,
    x1:       f32       = 0.0,
    y1:       f32       = 0.0,
    pt_start: i64       = 0,
    pt_len:   i64       = 0,
    text:     u8[..128] = "",
}

var cap = screen_cap::CaptureResult { .. };

root struct Session {
    action_error: bool = false,
    active:          bool                      = false,
    saved:           screen_cap::SavedWindow   = screen_cap::SavedWindow { .. },
    screen_asset:    kgpui::Asset              = kgpui::Asset { 0, 0, 0, 0 },
    loupe_asset:     kgpui::Asset              = kgpui::Asset { 0, 0, 0, 0 },
    asset_ver:       i64                       = 0,
    loupe_ver:       i64                       = 0,
    loupe_buf:       u8[>..]                   = [],
    loupe_cx:        i64                       = -1,
    loupe_cy:        i64                       = -1,
    has_sel:         bool                      = false,
    sel_x:           f32                       = 0.0,
    sel_y:           f32                       = 0.0,
    sel_w:           f32                       = 0.0,
    sel_h:           f32                       = 0.0,
    hover_win:       screen_cap::WinRect       = screen_cap::WinRect { .. },
    has_hover_win:   bool                      = false,
    drag_mode:       i32                       = 0,
    drag_sx:         f32                       = 0.0,
    drag_sy:         f32                       = 0.0,
    orig_x:          f32                       = 0.0,
    orig_y:          f32                       = 0.0,
    orig_w:          f32                       = 0.0,
    orig_h:          f32                       = 0.0,
    tool:            i32                       = 0,
    color_idx:       i32                       = 0,
    width_idx:       i32                       = 1,
    shapes:          Shape[>..]                = [],
    pts:             Pt[>..]                   = [],
    drawing:         bool                      = false,
    cur_shape:       Shape                     = Shape { .. },
    editing_text:    bool                      = false,
    edit_shape_idx:  i64                       = -1,
    mouse_x:         f32                       = 0.0,
    mouse_y:         f32                       = 0.0,
    mouse_down:      bool                      = false,
    last_click_ms:   i64                       = 0,
    last_click_x:    f32                       = -1000.0,
    last_click_y:    f32                       = -1000.0,
    out_png:         u8[>..]                   = [],
    out_path:        u8[>..]                   = [],
    out_hex:         u8[..16]                  = "",
    zh:              bool                      = true,
}

fn clamp_f(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { return lo; }
    if v > hi { return hi; }
    return v;
}

fn clamp_i(v: i64, lo: i64, hi: i64) -> i64 {
    if v < lo { return lo; }
    if v > hi { return hi; }
    return v;
}

fn hex_digit(v: i64) -> u8 {
    let n = v & 15;
    return if n < 10 { ('0' + n) as! u8 } else { ('A' + (n - 10)) as! u8 };
}

fn format_hex_rgb(r: u8, g: u8, b: u8, out: u8[..16]&) {
    out.clear();
    out.push('#');
    out.push(hex_digit((r as i64) >> 4));
    out.push(hex_digit(r));
    out.push(hex_digit((g as i64) >> 4));
    out.push(hex_digit(g));
    out.push(hex_digit((b as i64) >> 4));
    out.push(hex_digit(b));
}

fn sample_rgb(cap: const screen_cap::CaptureResult&, px: i64, py: i64) -> u8, u8, u8 {
    if cap.pixel_w <= 0 || cap.pixel_h <= 0 || cap.rgba.len < cap.pixel_w * cap.pixel_h * 4 { return 0, 0, 0; }
    let x = clamp_i(px, 0, cap.pixel_w - 1);
    let y = clamp_i(py, 0, cap.pixel_h - 1);
    let off = (y * cap.pixel_w + x) * 4;
    return cap.rgba[off], cap.rgba[off + 1], cap.rgba[off + 2];
}

// Starts a full-screen WeChat-style screenshot session.
// Return true for an interactive overlay or for a completed direct capture.
fn begin(s: Session&, images: desktop::Images&, hide_window: bool, native_window: u64, sdl_window: u64, zh: bool) -> bool {
    if s.active { return true; }
    s.zh = zh;
    s.action_error = false;
    s.shapes.clear();
    s.pts.clear();
    s.out_png.clear();
    s.out_path.clear();
    s.out_hex.clear();
    s.has_sel = false;
    s.has_hover_win = false;
    s.drag_mode = DRAG_NONE;
    s.tool = TOOL_NONE;
    s.color_idx = 0;
    s.width_idx = 1;
    s.drawing = false;
    s.editing_text = false;
    s.edit_shape_idx = -1;
    s.mouse_down = false;
    s.last_click_ms = 0;
    s.last_click_x = -1000.0;
    s.last_click_y = -1000.0;
    s.loupe_cx = -1;
    s.loupe_cy = -1;

    if !screen_cap::capture_display(hide_window, native_window, sdl_window, cap) {
        return false;
    }
    // A successful overlay takes ownership of visibility until end(). Undo the temporary
    // hide here if validation, texture upload, or an early exit prevents that handoff.
    defer {
        if !s.active {
            screen_cap::restore_capture_window(cap, native_window, sdl_window);
            if cap.direct_png.len == 0 { cap.status = screen_cap::CAP_FAILED; }
            cap.rgba.clear();
            cap.windows.clear();
        }
    };
    if cap.direct_png.len > 0 {
        s.out_png.append(cap.direct_png[..]);
        return true;
    }
    if cap.pixel_w <= 0 || cap.pixel_h <= 0 || cap.rgba.len != cap.pixel_w * cap.pixel_h * 4 {
        return false;
    }
    s.asset_ver += 1;
    let asset = kgpui::Asset { SCREEN_ASSET_KEY, s.asset_ver, cap.pixel_w, cap.pixel_h };
    if !desktop::upload_asset(images, asset, cap.rgba[..]) { return false; }
    s.screen_asset = asset;
    if !screen_cap::enter_overlay(s.saved, native_window, sdl_window, cap) {
        let _ = desktop::unload_asset(images, SCREEN_ASSET_KEY);
        s.screen_asset = kgpui::Asset { 0, 0, 0, 0 };
        return false;
    }
    var init_mx: f32 = 0.0;
    var init_my: f32 = 0.0;
    if screen_cap::current_mouse_in_capture(cap, init_mx, init_my) {
        s.mouse_x = init_mx;
        s.mouse_y = init_my;
        update_hover_window(s, init_mx, init_my);
    }
    screen_cap::set_overlay_cursor(true);
    cap.hid_window = false;
    s.active = true;
    return true;
}

fn end(s: Session&, images: desktop::Images&) {
    if !s.active { return; }
    s.active = false;
    screen_cap::exit_overlay(s.saved);
    if s.screen_asset.key != 0 {
        let _ = desktop::unload_asset(images, s.screen_asset.key);
        s.screen_asset = kgpui::Asset { 0, 0, 0, 0 };
    }
    if s.loupe_asset.key != 0 {
        let _ = desktop::unload_asset(images, s.loupe_asset.key);
        s.loupe_asset = kgpui::Asset { 0, 0, 0, 0 };
    }
    cap.rgba.clear();
    cap.windows.clear();
    s.shapes.clear();
    s.pts.clear();
}

// ---- Toolbar layout geometry (drawable pixel coordinates) ----

fn toolbar_rect(s: const Session&, vp: kgpui::Rect, dpi: f32) -> kgpui::Rect {
    let btn_count: f32 = 12.0; // Rect, Ellipse, Arrow, Pen, Mosaic, Text | Undo | Pin, Save, Cancel, Done (+sep)
    let bw = 34.0 * dpi;
    let margin = 8.0 * dpi;
    let tw = btn_count * bw + 18.0 * dpi + margin * 2.0;
    let th = 40.0 * dpi;
    var tx = s.sel_x + s.sel_w - tw;
    if tx < 8.0 * dpi { tx = 8.0 * dpi; }
    if tx + tw > vp.w - 8.0 * dpi { tx = vp.w - tw - 8.0 * dpi; }
    var ty = s.sel_y + s.sel_h + 10.0 * dpi;
    let sub_extra = if s.tool != TOOL_NONE { 46.0 * dpi } else { 0.0 };
    if ty + th + sub_extra > vp.h - 8.0 * dpi {
        ty = s.sel_y - th - 10.0 * dpi;
        if ty < 8.0 * dpi { ty = s.sel_y + s.sel_h - th - 10.0 * dpi; }
    }
    return kgpui::Rect { tx, ty, tw, th };
}

fn subbar_rect(s: const Session&, tb: kgpui::Rect, vp: kgpui::Rect, dpi: f32) -> kgpui::Rect {
    let sw = 276.0 * dpi;
    let sh = 36.0 * dpi;
    var sx = tb.x;
    if sx + sw > vp.w - 8.0 * dpi { sx = vp.w - sw - 8.0 * dpi; }
    var sy = tb.y + tb.h + 6.0 * dpi;
    if sy + sh > vp.h - 8.0 * dpi { sy = tb.y - sh - 6.0 * dpi; }
    return kgpui::Rect { sx, sy, sw, sh };
}

fn toolbar_btn_rect(tb: kgpui::Rect, idx: i32, dpi: f32) -> kgpui::Rect {
    let bw = 34.0 * dpi;
    let bh = 30.0 * dpi;
    var x = tb.x + 8.0 * dpi + idx * bw;
    if idx >= 6 { x += 9.0 * dpi; }
    if idx >= 7 { x += 9.0 * dpi; }
    return kgpui::Rect { x, tb.y + (tb.h - bh) * 0.5, bw - 2.0 * dpi, bh };
}

fn pt_in(r: kgpui::Rect, x: f32, y: f32) -> bool {
    return x >= r.x && x <= r.x + r.w && y >= r.y && y <= r.y + r.h;
}

fn hit_resize_handle(s: const Session&, x: f32, y: f32, dpi: f32) -> i32 {
    if !s.has_sel || s.sel_w < 4.0 || s.sel_h < 4.0 { return DRAG_NONE; }
    let rad = 9.0 * dpi;
    let x0 = s.sel_x;
    let xm = s.sel_x + s.sel_w * 0.5;
    let x1 = s.sel_x + s.sel_w;
    let y0 = s.sel_y;
    let ym = s.sel_y + s.sel_h * 0.5;
    let y1 = s.sel_y + s.sel_h;
    let hx: f32[8] = [x0, xm, x1, x1, x1, xm, x0, x0];
    let hy: f32[8] = [y0, y0, y0, ym, y1, y1, y1, ym];
    for i in 8 {
        let dx = x - hx[i];
        let dy = y - hy[i];
        if dx * dx + dy * dy <= rad * rad { return DRAG_NW + (i as! i32); }
    }
    return DRAG_NONE;
}

// ---- Software RGBA Pixel Compositor (for full Retina PNG export) ----

fn blend_px(buf: u8[:], w: i64, h: i64, x: i64, y: i64, r: u8, g: u8, b: u8, a: u8) {
    if x < 0 || y < 0 || x >= w || y >= h || a == 0 { return; }
    let off = (y * w + x) * 4;
    if a == 255 {
        buf[off] = r; buf[off + 1] = g; buf[off + 2] = b; buf[off + 3] = 255;
        return;
    }
    let ia: i64 = 255 - (a as i64);
    let aa: i64 = a;
    buf[off]     = ((r * aa + buf[off] * ia) / 255) as! u8;
    buf[off + 1] = ((g * aa + buf[off + 1] * ia) / 255) as! u8;
    buf[off + 2] = ((b * aa + buf[off + 2] * ia) / 255) as! u8;
    buf[off + 3] = 255;
}

fn fill_disc(buf: u8[:], w: i64, h: i64, cx: f32, cy: f32, rad: f32, r: u8, g: u8, b: u8) {
    let ir = (rad + 1.0) as! i64;
    let ix0 = clamp_i((cx as! i64) - ir, 0, w - 1);
    let ix1 = clamp_i((cx as! i64) + ir, 0, w - 1);
    let iy0 = clamp_i((cy as! i64) - ir, 0, h - 1);
    let iy1 = clamp_i((cy as! i64) + ir, 0, h - 1);
    let r2 = rad * rad;
    for y in iy0..(iy1 + 1) {
        let dy = y + 0.5 - cy;
        for x in ix0..(ix1 + 1) {
            let dx = x + 0.5 - cx;
            if dx * dx + dy * dy <= r2 {
                blend_px(buf, w, h, x, y, r, g, b, 255);
            }
        }
    }
}

fn draw_seg(buf: u8[:], w: i64, h: i64, x0: f32, y0: f32, x1: f32, y1: f32, thickness: f32, r: u8, g: u8, b: u8) {
    let dx = x1 - x0;
    let dy = y1 - y0;
    let dist = sqrt(dx * dx + dy * dy);
    let steps = if dist < 1.0 { 1 } else { (dist * 1.5) as! i64 + 1 };
    let rad = if thickness * 0.5 < 1.0 { 1.0 } else { thickness * 0.5 };
    for i in (steps + 1) {
        let t = (i as f32) / steps;
        fill_disc(buf, w, h, x0 + dx * t, y0 + dy * t, rad, r, g, b);
    }
}

fn draw_rect_px(buf: u8[:], w: i64, h: i64, x0: f32, y0: f32, x1: f32, y1: f32, thick: f32, r: u8, g: u8, b: u8) {
    let lx = if x0 < x1 { x0 } else { x1 };
    let rx = if x0 < x1 { x1 } else { x0 };
    let ty = if y0 < y1 { y0 } else { y1 };
    let by = if y0 < y1 { y1 } else { y0 };
    let t = if thick < 2.0 { 2 } else { thick as! i64 };
    let ix0 = clamp_i(lx as! i64, 0, w - 1);
    let ix1 = clamp_i(rx as! i64, 0, w - 1);
    let iy0 = clamp_i(ty as! i64, 0, h - 1);
    let iy1 = clamp_i(by as! i64, 0, h - 1);
    for y in iy0..(iy1 + 1) {
        let edge_y = y < iy0 + t || y > iy1 - t;
        for x in ix0..(ix1 + 1) {
            if edge_y || x < ix0 + t || x > ix1 - t {
                blend_px(buf, w, h, x, y, r, g, b, 255);
            }
        }
    }
}

fn draw_ellipse_px(buf: u8[:], w: i64, h: i64, x0: f32, y0: f32, x1: f32, y1: f32, thick: f32, r: u8, g: u8, b: u8) {
    let cx = (x0 + x1) * 0.5;
    let cy = (y0 + y1) * 0.5;
    let rx = abs(x1 - x0) * 0.5;
    let ry = abs(y1 - y0) * 0.5;
    if rx < 2.0 || ry < 2.0 { return; }
    let segs: i64 = 96;
    let tau: f32 = 6.2831853;
    var px = cx + rx;
    var py = cy;
    for i in 1..(segs + 1) {
        let a = tau * i / segs;
        let nx = cx + rx * cos(a);
        let ny = cy + ry * sin(a);
        draw_seg(buf, w, h, px, py, nx, ny, thick, r, g, b);
        px = nx;
        py = ny;
    }
}

fn fill_triangle_px(buf: u8[:], w: i64, h: i64, ax: f32, ay: f32, bx: f32, by: f32, cx: f32, cy: f32, r: u8, g: u8, b: u8) {
    let min_x = clamp_i((if ax < bx && ax < cx { ax } else if bx < cx { bx } else { cx }) as! i64 - 1, 0, w - 1);
    let max_x = clamp_i((if ax > bx && ax > cx { ax } else if bx > cx { bx } else { cx }) as! i64 + 1, 0, w - 1);
    let min_y = clamp_i((if ay < by && ay < cy { ay } else if by < cy { by } else { cy }) as! i64 - 1, 0, h - 1);
    let max_y = clamp_i((if ay > by && ay > cy { ay } else if by > cy { by } else { cy }) as! i64 + 1, 0, h - 1);
    let area = (bx - ax) * (cy - ay) - (cx - ax) * (by - ay);
    if abs(area) < 0.001 { return; }
    let sgn: f32 = if area > 0.0 { 1.0 } else { -1.0 };
    for y in min_y..(max_y + 1) {
        let py = (y as f32) + 0.5;
        for x in min_x..(max_x + 1) {
            let px = (x as f32) + 0.5;
            let e0 = ((bx - ax) * (py - ay) - (px - ax) * (by - ay)) * sgn;
            let e1 = ((cx - bx) * (py - by) - (px - bx) * (cy - by)) * sgn;
            let e2 = ((ax - cx) * (py - cy) - (px - cx) * (ay - cy)) * sgn;
            if e0 >= 0.0 && e1 >= 0.0 && e2 >= 0.0 {
                blend_px(buf, w, h, x, y, r, g, b, 255);
            }
        }
    }
}

fn draw_arrow_px(buf: u8[:], w: i64, h: i64, x0: f32, y0: f32, x1: f32, y1: f32, thick: f32, r: u8, g: u8, b: u8) {
    let dx = x1 - x0;
    let dy = y1 - y0;
    let len = sqrt(dx * dx + dy * dy);
    if len < 4.0 { return; }
    let ux = dx / len;
    let uy = dy / len;
    let head_len = clamp_f(thick * 4.2, 14.0, len * 0.45);
    let head_w = head_len * 0.52;
    let bx = x1 - ux * head_len;
    let by = y1 - uy * head_len;
    draw_seg(buf, w, h, x0, y0, bx, by, thick, r, g, b);
    let px = -uy * head_w;
    let py = ux * head_w;
    fill_triangle_px(buf, w, h, x1, y1, bx + px, by + py, bx - px, by - py, r, g, b);
}

fn apply_mosaic_block(buf: u8[:], orig: const u8[:], w: i64, h: i64, cx: f32, cy: f32, brush_r: f32, cell_sz: i64) {
    let b = if cell_sz < 6 { 6 } else { cell_sz };
    let r = brush_r as! i64;
    let gx0 = clamp_i(((cx as! i64) - r) / b, 0, (w - 1) / b);
    let gx1 = clamp_i(((cx as! i64) + r) / b, 0, (w - 1) / b);
    let gy0 = clamp_i(((cy as! i64) - r) / b, 0, (h - 1) / b);
    let gy1 = clamp_i(((cy as! i64) + r) / b, 0, (h - 1) / b);
    for gy in gy0..(gy1 + 1) {
        for gx in gx0..(gx1 + 1) {
            let x0 = gx * b;
            let y0 = gy * b;
            let x1 = if x0 + b > w { w } else { x0 + b };
            let y1 = if y0 + b > h { h } else { y0 + b };
            var sr: i64 = 0; var sg: i64 = 0; var sb: i64 = 0; var cnt: i64 = 0;
            for y in y0..y1 {
                for x in x0..x1 {
                    let off = (y * w + x) * 4;
                    sr += orig[off]; sg += orig[off + 1]; sb += orig[off + 2]; cnt += 1;
                }
            }
            if cnt == 0 { continue; }
            let mr = (sr / cnt) as! u8;
            let mg = (sg / cnt) as! u8;
            let mb = (sb / cnt) as! u8;
            for y in y0..y1 {
                for x in x0..x1 {
                    let off = (y * w + x) * 4;
                    buf[off] = mr; buf[off + 1] = mg; buf[off + 2] = mb; buf[off + 3] = 255;
                }
            }
        }
    }
}

// Rasterizes a UTF-8 text annotation onto RGBA8 using the loaded proportional UI font faces (supports Chinese & English!).
fn draw_text_px(buf: u8[:], w: i64, h: i64, x0: f32, y0: f32, text: const u8[:], size: f32,
                r: u8, g: u8, b: u8, faces: const kgpui::TrueTypeFace[:]) {
    if text.len == 0 || faces.len == 0 { return; }
    var layout = kgpui::LabelLayout { .. };
    if !layout.layout_weighted(faces, text, size, 600, -1.0, kgpui::Direction.Ltr) { return; }
    let lw = if layout.width + 8.0 < 16.0 { 16.0 } else { layout.width + 8.0 };
    let lh = size * 1.5;
    let rect = kgpui::Rect { 0.0, 0.0, lw, lh };
    var mask = kgpui::StrokeMask { .. };
    if !mask.label_mask(layout, faces, size, rect, 1, true, false) { return; }
    mask.tint(kgpui::gray(255));
    if mask.width <= 0 || mask.height <= 0 || mask.rgba.len < mask.width * mask.height * 4 { return; }
    let gx = x0 as! i64;
    let gy = y0 as! i64;
    for py in mask.height {
        for px in mask.width {
            let a = mask.rgba[(py * mask.width + px) * 4 + 3];
            if a > 0 { blend_px(buf, w, h, gx + px, gy + py, r, g, b, a); }
        }
    }
}

// Crops the selected region from cap.rgba, rasterizes all annotations at full Retina resolution, and encodes to PNG.
fn export_cropped_png(s: Session&, faces: const kgpui::TrueTypeFace[:], out_png: u8[>..]&) -> bool {
    out_png.clear();
    if !s.has_sel || s.sel_w < 2.0 || s.sel_h < 2.0 || cap.pixel_w <= 0 || cap.pixel_h <= 0 { return false; }
    let sx = clamp_i(s.sel_x as! i64, 0, cap.pixel_w - 1);
    let sy = clamp_i(s.sel_y as! i64, 0, cap.pixel_h - 1);
    let sx1 = clamp_i((s.sel_x + s.sel_w) as! i64, sx + 1, cap.pixel_w);
    let sy1 = clamp_i((s.sel_y + s.sel_h) as! i64, sy + 1, cap.pixel_h);
    let cw = sx1 - sx;
    let ch = sy1 - sy;
    if cw < 2 || ch < 2 { return false; }

    var orig: u8[>..] = [];
    orig.resize(cw * ch * 4, 255);
    for y in ch {
        let src_row = ((sy + y) * cap.pixel_w + sx) * 4;
        let dst_row = y * cw * 4;
        for x in (cw * 4) {
            orig[dst_row + x] = cap.rgba[src_row + x];
        }
    }
    var buf: u8[>..] = [];
    buf.append(orig[..]);

    let ox = sx as f32;
    let oy = sy as f32;
    for sh in s.shapes {
        let r = ((sh.color >> 16) & 0xff) as! u8;
        let g = ((sh.color >> 8) & 0xff) as! u8;
        let b = (sh.color & 0xff) as! u8;
        if sh.kind == TOOL_RECT {
            draw_rect_px(buf[..], cw, ch, sh.x0 - ox, sh.y0 - oy, sh.x1 - ox, sh.y1 - oy, sh.stroke, r, g, b);
        } else if sh.kind == TOOL_ELLIPSE {
            draw_ellipse_px(buf[..], cw, ch, sh.x0 - ox, sh.y0 - oy, sh.x1 - ox, sh.y1 - oy, sh.stroke, r, g, b);
        } else if sh.kind == TOOL_ARROW {
            draw_arrow_px(buf[..], cw, ch, sh.x0 - ox, sh.y0 - oy, sh.x1 - ox, sh.y1 - oy, sh.stroke, r, g, b);
        } else if sh.kind == TOOL_PEN && sh.pt_len > 0 {
            for k in sh.pt_len {
                let p1 = s.pts[sh.pt_start + k];
                if k == 0 {
                    fill_disc(buf[..], cw, ch, p1.x - ox, p1.y - oy, sh.stroke * 0.5, r, g, b);
                } else {
                    let p0 = s.pts[sh.pt_start + k - 1];
                    draw_seg(buf[..], cw, ch, p0.x - ox, p0.y - oy, p1.x - ox, p1.y - oy, sh.stroke, r, g, b);
                }
            }
        } else if sh.kind == TOOL_MOSAIC && sh.pt_len > 0 {
            let cell_sz = (sh.stroke * 2.4) as! i64;
            let br = sh.stroke * 2.6;
            for k in sh.pt_len {
                let pt = s.pts[sh.pt_start + k];
                apply_mosaic_block(buf[..], orig[..], cw, ch, pt.x - ox, pt.y - oy, br, cell_sz);
            }
        } else if sh.kind == TOOL_TEXT && sh.text.len > 0 {
            let fsz = sh.stroke * 5.0 + 10.0;
            draw_text_px(buf[..], cw, ch, sh.x0 - ox, sh.y0 - oy, sh.text[..], fsz, r, g, b, faces);
        }
    }
    return media_io::encode_png_fast(buf[..], cw, ch, out_png);
}

fn commit_action(s: Session&, kind: i32, faces: const kgpui::TrueTypeFace[:]) -> i32 {
    s.editing_text = false;
    s.edit_shape_idx = -1;
    if kind == OUT_CANCEL { return OUT_CANCEL; }
    // Leave the selection and annotations intact on I/O failure.
    s.action_error = true;
    if !export_cropped_png(s, faces, s.out_png) { return OUT_NONE; }
    if kind == OUT_COPY {
        if !media_io::write_clipboard_png(s.out_png[..]) { return OUT_NONE; }
        return OUT_COPY;
    }
    if kind == OUT_SAVE {
        let fname = str("KChat-Screenshot-", (gfx::time() * 1000.0) as! i64, ".png");
        if !attachments::save_download(fname, s.out_png[..], s.out_path) { return OUT_NONE; }
        return OUT_SAVE;
    }
    if kind == OUT_PIN {
        let sc = if cap.scale > 0.0 { cap.scale as f64 } else { 1.0 };
        let lx = s.sel_x / sc + cap.cocoa_x;
        let ly = s.sel_y / sc;
        let lw = s.sel_w / sc;
        let lh = s.sel_h / sc;
        if !screen_cap::pin_image_to_screen(s.out_png[..], lx, ly, lw, lh, cap.cocoa_y + cap.screen_h) { return OUT_NONE; }
        return OUT_PIN;
    }
    // The caller stages the preview or copies when there is no chat.
    s.action_error = false;
    return OUT_SEND;
}

fn update_hover_window(s: Session&, mx: f32, my: f32) {
    s.has_hover_win = false;
    for w in cap.windows {
        if mx >= w.x && mx <= w.x + w.w && my >= w.y && my <= w.y + w.h {
            s.hover_win = w;
            s.has_hover_win = true;
            return;
        }
    }
}

fn apply_resize(s: Session&, mx: f32, my: f32, vp: kgpui::Rect) {
    let x = clamp_f(mx, 0.0, vp.w);
    let y = clamp_f(my, 0.0, vp.h);
    var x0 = s.orig_x;
    var y0 = s.orig_y;
    var x1 = s.orig_x + s.orig_w;
    var y1 = s.orig_y + s.orig_h;
    if s.drag_mode == DRAG_NW || s.drag_mode == DRAG_W || s.drag_mode == DRAG_SW { x0 = x; }
    if s.drag_mode == DRAG_NE || s.drag_mode == DRAG_E || s.drag_mode == DRAG_SE { x1 = x; }
    if s.drag_mode == DRAG_NW || s.drag_mode == DRAG_N || s.drag_mode == DRAG_NE { y0 = y; }
    if s.drag_mode == DRAG_SW || s.drag_mode == DRAG_S || s.drag_mode == DRAG_SE { y1 = y; }
    s.sel_x = if x0 < x1 { x0 } else { x1 };
    s.sel_y = if y0 < y1 { y0 } else { y1 };
    s.sel_w = abs(x1 - x0);
    s.sel_h = abs(y1 - y0);
}

// Processes one frame of mouse/keyboard input while the screenshot overlay is active.
// Returns OUT_NONE while staying active, or OUT_CANCEL / OUT_SEND / OUT_COPY / OUT_SAVE / OUT_PIN / OUT_COLOR.
fn handle_input(s: Session&, evs: const gfx::Event[:], vp: kgpui::Rect, dpi: f32, faces: const kgpui::TrueTypeFace[:]) -> i32 {
    // A complete click or drag can arrive in one frame. Apply each edge at its own coordinates.
    for ev in evs {
        if ev.kind != gfx::EVENT_MOUSE_MOTION && ev.kind != gfx::EVENT_MOUSE_BUTTON { continue; }
        let action = handle_pointer(s, ev, vp, dpi, faces);
        if action != OUT_NONE { return action; }
    }
    let mx = s.mouse_x;
    let my = s.mouse_y;
    var over_bar = false;
    if s.has_sel && s.sel_w >= 4.0 && s.sel_h >= 4.0 && s.drag_mode != DRAG_CREATE {
        let tb_c = toolbar_rect(s, vp, dpi);
        over_bar = pt_in(tb_c, mx, my) || (s.tool != TOOL_NONE && pt_in(subbar_rect(s, tb_c, vp, dpi), mx, my));
    }
    screen_cap::set_overlay_cursor(!over_bar);

    let cmd_down = gfx::key_down("Left GUI") || gfx::key_down("Right GUI") ||
                   gfx::key_down("Left Ctrl") || gfx::key_down("Right Ctrl");

    // Keyboard shortcuts
    if s.action_error && gfx::key_pressed("Escape") { s.action_error = false; return OUT_NONE; }
    if gfx::key_pressed("Escape") {
        if s.editing_text {
            s.editing_text = false;
            s.edit_shape_idx = -1;
            return OUT_NONE;
        }
        return OUT_CANCEL;
    }
    if gfx::key_pressed("Return") || gfx::key_pressed("Keypad Enter") {
        if s.editing_text {
            s.editing_text = false;
            s.edit_shape_idx = -1;
            return OUT_NONE;
        }
        if s.has_sel && s.sel_w >= 4.0 && s.sel_h >= 4.0 {
            return commit_action(s, OUT_SEND, faces);
        }
    }
    if cmd_down && gfx::key_pressed("Z") && s.shapes.len > 0 {
        let _ = s.shapes.pop();
        s.editing_text = false;
        s.edit_shape_idx = -1;
        return OUT_NONE;
    }
    if cmd_down && gfx::key_pressed("S") && s.has_sel && s.sel_w >= 4.0 && s.sel_h >= 4.0 {
        return commit_action(s, OUT_SAVE, faces);
    }
    if cmd_down && gfx::key_pressed("C") && !s.editing_text {
        if s.has_sel && s.sel_w >= 4.0 && s.sel_h >= 4.0 {
            return commit_action(s, OUT_COPY, faces);
        }
        // WeChat macOS 4.x: ⌘C before selection also copies cursor pixel HEX color
        let cr, cg, cb = sample_rgb(cap, mx as! i64, my as! i64);
        format_hex_rgb(cr, cg, cb, s.out_hex);
        if !gfx::set_clipboard(s.out_hex[..]) { s.action_error = true; return OUT_NONE; }
        return OUT_COLOR;
    }
    // WeChat 'C' key: copy RGB HEX color under cursor while inspecting/selecting
    if !cmd_down && !s.editing_text && gfx::key_pressed("C") {
        let cr, cg, cb = sample_rgb(cap, mx as! i64, my as! i64);
        format_hex_rgb(cr, cg, cb, s.out_hex);
        if !gfx::set_clipboard(s.out_hex[..]) { s.action_error = true; return OUT_NONE; }
        return OUT_COLOR;
    }

    // Text annotation input when TOOL_TEXT is actively editing (supports ASCII + Chinese IME via EVENT_TEXT)
    if s.editing_text && s.edit_shape_idx >= 0 && s.edit_shape_idx < s.shapes.len {
        for ev in evs {
            if ev.kind == gfx::EVENT_TEXT {
                let cp = ev.codepoint;
                if cp >= 32 && cp < 0x80 && s.shapes[s.edit_shape_idx].text.len + 1 < 127 {
                    s.shapes[s.edit_shape_idx].text.push(cp as! u8);
                } else if cp >= 0x80 && cp < 0x800 && s.shapes[s.edit_shape_idx].text.len + 2 < 127 {
                    s.shapes[s.edit_shape_idx].text.push((0xc0 | (cp >> 6)) as! u8);
                    s.shapes[s.edit_shape_idx].text.push((0x80 | (cp & 0x3f)) as! u8);
                } else if cp >= 0x800 && cp < 0x10000 && s.shapes[s.edit_shape_idx].text.len + 3 < 127 {
                    s.shapes[s.edit_shape_idx].text.push((0xe0 | (cp >> 12)) as! u8);
                    s.shapes[s.edit_shape_idx].text.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
                    s.shapes[s.edit_shape_idx].text.push((0x80 | (cp & 0x3f)) as! u8);
                } else if cp >= 0x10000 && cp <= 0x10ffff && s.shapes[s.edit_shape_idx].text.len + 4 < 127 {
                    s.shapes[s.edit_shape_idx].text.push((0xf0 | (cp >> 18)) as! u8);
                    s.shapes[s.edit_shape_idx].text.push((0x80 | ((cp >> 12) & 0x3f)) as! u8);
                    s.shapes[s.edit_shape_idx].text.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
                    s.shapes[s.edit_shape_idx].text.push((0x80 | (cp & 0x3f)) as! u8);
                }
            }
        }
        if gfx::key_pressed("Backspace") && s.shapes[s.edit_shape_idx].text.len > 0 {
            var n = s.shapes[s.edit_shape_idx].text.len - 1;
            while n > 0 && (s.shapes[s.edit_shape_idx].text[n] & 0xc0) == 0x80 { n -= 1; }
            s.shapes[s.edit_shape_idx].text.resize(n, 0);
        }
    } else if s.has_sel && !s.drawing {
        // 1px keyboard nudging for precision alignment
        let step = if gfx::key_down("Left Shift") || gfx::key_down("Right Shift") { 10.0 * dpi } else { dpi };
        if gfx::key_pressed("Left") { s.sel_x = clamp_f(s.sel_x - step, 0.0, vp.w - s.sel_w); }
        if gfx::key_pressed("Right") { s.sel_x = clamp_f(s.sel_x + step, 0.0, vp.w - s.sel_w); }
        if gfx::key_pressed("Up") { s.sel_y = clamp_f(s.sel_y - step, 0.0, vp.h - s.sel_h); }
        if gfx::key_pressed("Down") { s.sel_y = clamp_f(s.sel_y + step, 0.0, vp.h - s.sel_h); }
    }

    return OUT_NONE;
}

fn accepts_drag_point(mode: i32, down: bool, released: bool) -> bool
    ensures only_active_drag: !result || (mode != DRAG_NONE && (down || released))
    ensures include_release: mode == DRAG_NONE || (!down && !released) || result
{
    return mode != DRAG_NONE && (down || released);
}

fn handle_pointer(s: Session&, ev: const gfx::Event&, vp: kgpui::Rect, dpi: f32, faces: const kgpui::TrueTypeFace[:]) -> i32 {
    let mx = clamp_f(ev.x, 0.0, vp.w);
    let my = clamp_f(ev.y, 0.0, vp.h);
    s.mouse_x = mx;
    s.mouse_y = my;
    let button = ev.kind == gfx::EVENT_MOUSE_BUTTON;
    let left = button && ev.button == gfx::MOUSE_LEFT;
    let released = left && !ev.down;
    if left { s.mouse_down = ev.down; }

    // Right-click cancels selection (or cancels overlay if no selection).
    if button && ev.button == gfx::MOUSE_RIGHT && ev.down {
        if s.has_sel {
            s.drag_mode = DRAG_NONE;
            s.drawing = false;
            s.has_sel = false;
            s.tool = TOOL_NONE;
            s.shapes.clear();
            s.pts.clear();
            s.editing_text = false;
            s.edit_shape_idx = -1;
            return OUT_NONE;
        }
        return OUT_CANCEL;
    }

    if !s.has_sel && s.drag_mode == DRAG_NONE {
        update_hover_window(s, mx, my);
    }

    if left && ev.down {
        let now_ms = (gfx::time() * 1000.0) as! i64;
        let is_dbl = (now_ms - s.last_click_ms < 360) && abs(mx - s.last_click_x) < 12.0 * dpi && abs(my - s.last_click_y) < 12.0 * dpi;
        s.last_click_ms = now_ms;
        s.last_click_x = mx;
        s.last_click_y = my;

        // 1) Check floating toolbar & color/width sub-bar clicks first
        if s.has_sel && s.sel_w >= 4.0 && s.sel_h >= 4.0 {
            let tb = toolbar_rect(s, vp, dpi);
            if pt_in(tb, mx, my) {
                s.editing_text = false;
                s.edit_shape_idx = -1;
                for bi in 12 {
                    let br = toolbar_btn_rect(tb, bi as! i32, dpi);
                    if !pt_in(br, mx, my) { continue; }
                    if bi < 6 {
                        let t = (bi + 1) as! i32;
                        s.tool = if s.tool == t { TOOL_NONE } else { t };
                        return OUT_NONE;
                    }
                    if bi == 6 { // Undo
                        if s.shapes.len > 0 { let _ = s.shapes.pop(); }
                        return OUT_NONE;
                    }
                    if bi == 7 { return commit_action(s, OUT_PIN, faces); }
                    if bi == 8 { return commit_action(s, OUT_SAVE, faces); }
                    if bi == 9 { return commit_action(s, OUT_COPY, faces); }
                    if bi == 10 { return OUT_CANCEL; }
                    if bi == 11 { return commit_action(s, OUT_SEND, faces); }
                }
                return OUT_NONE;
            }
            if s.tool != TOOL_NONE {
                let sb = subbar_rect(s, tb, vp, dpi);
                if pt_in(sb, mx, my) {
                    // 3 stroke widths on left, 6 color dots on right
                    for wi in 3 {
                        let wr = kgpui::Rect { sb.x + (10.0 + wi * 28.0) * dpi, sb.y + 4.0 * dpi, 24.0 * dpi, 28.0 * dpi };
                        if pt_in(wr, mx, my) { s.width_idx = wi as! i32; return OUT_NONE; }
                    }
                    for ci in 6 {
                        let cr = kgpui::Rect { sb.x + (104.0 + ci * 27.0) * dpi, sb.y + 4.0 * dpi, 24.0 * dpi, 28.0 * dpi };
                        if pt_in(cr, mx, my) { s.color_idx = ci as! i32; return OUT_NONE; }
                    }
                    return OUT_NONE;
                }
            }
        }

        // 2) Inside selection: double-click with TOOL_NONE commits & sends (exact WeChat!)
        let sel_r = kgpui::Rect { s.sel_x, s.sel_y, s.sel_w, s.sel_h };
        if s.has_sel && s.tool == TOOL_NONE && is_dbl && pt_in(sel_r, mx, my) {
            return commit_action(s, OUT_SEND, faces);
        }

        // 3) Annotation drawing when a tool is selected and click is inside selection
        if s.has_sel && s.tool != TOOL_NONE && pt_in(sel_r, mx, my) {
            let stroke = WIDTHS[s.width_idx] * dpi;
            let col = COLORS[s.color_idx];
            if s.tool == TOOL_TEXT {
                let sh = Shape { kind: TOOL_TEXT, color: col, stroke: stroke, x0: mx, y0: my, x1: mx, y1: my, .. };
                s.shapes.push(sh);
                s.editing_text = true;
                s.edit_shape_idx = s.shapes.len - 1;
                return OUT_NONE;
            }
            s.editing_text = false;
            s.edit_shape_idx = -1;
            s.drawing = true;
            s.drag_mode = DRAG_DRAW;
            let pstart = s.pts.len;
            if s.tool == TOOL_PEN || s.tool == TOOL_MOSAIC {
                s.pts.push(Pt { mx, my });
            }
            s.cur_shape = Shape { kind: s.tool, color: col, stroke: stroke, x0: mx, y0: my, x1: mx, y1: my,
                pt_start: pstart, pt_len: if s.tool == TOOL_PEN || s.tool == TOOL_MOSAIC { 1 } else { 0 }, .. };
            return OUT_NONE;
        }

        // 4) Resize handle hit test
        let hnd = hit_resize_handle(s, mx, my, dpi);
        if hnd != DRAG_NONE {
            s.drag_mode = hnd;
            s.drag_sx = mx; s.drag_sy = my;
            s.orig_x = s.sel_x; s.orig_y = s.sel_y; s.orig_w = s.sel_w; s.orig_h = s.sel_h;
            return OUT_NONE;
        }

        // 5) Move selection box if dragging inside with TOOL_NONE
        if s.has_sel && s.tool == TOOL_NONE && pt_in(sel_r, mx, my) {
            s.drag_mode = DRAG_MOVE;
            s.drag_sx = mx; s.drag_sy = my;
            s.orig_x = s.sel_x; s.orig_y = s.sel_y; s.orig_w = s.sel_w; s.orig_h = s.sel_h;
            return OUT_NONE;
        }

        // 6) Start new region selection (if user releases immediately without dragging, snaps to hovered window!)
        if !s.has_sel || s.tool == TOOL_NONE {
            if s.has_sel { update_hover_window(s, mx, my); }
            s.has_sel = false;
            s.drag_mode = DRAG_CREATE;
            s.drag_sx = mx; s.drag_sy = my;
            s.shapes.clear();
            s.pts.clear();
            s.editing_text = false;
            s.edit_shape_idx = -1;
            return OUT_NONE;
        }
    }

    // Active dragging
    if accepts_drag_point(s.drag_mode, s.mouse_down, released) {
        if s.drag_mode == DRAG_CREATE {
            if abs(mx - s.drag_sx) >= 4.0 || abs(my - s.drag_sy) >= 4.0 {
                s.has_sel = true;
                s.sel_x = if mx < s.drag_sx { mx } else { s.drag_sx };
                s.sel_y = if my < s.drag_sy { my } else { s.drag_sy };
                s.sel_w = abs(mx - s.drag_sx);
                s.sel_h = abs(my - s.drag_sy);
            }
        } else if s.drag_mode == DRAG_MOVE {
            s.sel_x = clamp_f(s.orig_x + (mx - s.drag_sx), 0.0, vp.w - s.orig_w);
            s.sel_y = clamp_f(s.orig_y + (my - s.drag_sy), 0.0, vp.h - s.orig_h);
        } else if s.drag_mode >= DRAG_NW && s.drag_mode <= DRAG_W {
            apply_resize(s, mx, my, vp);
        } else if s.drag_mode == DRAG_DRAW && s.drawing {
            let cx = clamp_f(mx, s.sel_x, s.sel_x + s.sel_w);
            let cy = clamp_f(my, s.sel_y, s.sel_y + s.sel_h);
            s.cur_shape.x1 = cx;
            s.cur_shape.y1 = cy;
            if s.cur_shape.kind == TOOL_PEN || s.cur_shape.kind == TOOL_MOSAIC {
                let last = s.pts[s.pts.len - 1];
                let d2 = (cx - last.x) * (cx - last.x) + (cy - last.y) * (cy - last.y);
                if d2 >= 9.0 {
                    s.pts.push(Pt { cx, cy });
                    s.cur_shape.pt_len += 1;
                }
            }
        }
    }

    if released {
        if s.drag_mode == DRAG_CREATE {
            if abs(mx - s.drag_sx) < 4.0 && abs(my - s.drag_sy) < 4.0 && s.has_hover_win {
                // Single click without drag -> instant WeChat window snap!
                s.has_sel = true;
                s.sel_x = s.hover_win.x;
                s.sel_y = s.hover_win.y;
                s.sel_w = s.hover_win.w;
                s.sel_h = s.hover_win.h;
            }
        } else if s.drag_mode == DRAG_DRAW && s.drawing {
            s.drawing = false;
            if s.cur_shape.kind == TOOL_PEN || s.cur_shape.kind == TOOL_MOSAIC ||
               abs(s.cur_shape.x1 - s.cur_shape.x0) >= 3.0 || abs(s.cur_shape.y1 - s.cur_shape.y0) >= 3.0 {
                s.shapes.push(s.cur_shape);
            }
        }
        s.drag_mode = DRAG_NONE;
    }

    return OUT_NONE;
}

// ---- GPU Overlay Rendering (120fps) ----

fn paint_shape_live(scene: kgpui::Scene&, clip: kgpui::Rect, sh: const Shape&, pts: const Pt[:],
                    cap: const screen_cap::CaptureResult&, dpi: f32) {
    let ink = theme::hex(sh.color);
    let t = if sh.stroke < 2.0 { 2.0 } else { sh.stroke };
    if sh.kind == TOOL_RECT {
        let lx = if sh.x0 < sh.x1 { sh.x0 } else { sh.x1 };
        let ty = if sh.y0 < sh.y1 { sh.y0 } else { sh.y1 };
        let rw = abs(sh.x1 - sh.x0);
        let rh = abs(sh.y1 - sh.y0);
        if rw >= 2.0 && rh >= 2.0 {
            scene.draw(clip, kgpui::Rect { lx, ty, rw, rh }, ink, kgpui::Paint.Stroke { 0.0, t });
        }
    } else if sh.kind == TOOL_ELLIPSE {
        let cx = (sh.x0 + sh.x1) * 0.5;
        let cy = (sh.y0 + sh.y1) * 0.5;
        let rx = abs(sh.x1 - sh.x0) * 0.5;
        let ry = abs(sh.y1 - sh.y0) * 0.5;
        if rx >= 2.0 && ry >= 2.0 {
            let segs: i64 = 48;
            let tau: f32 = 6.2831853;
            for i in segs {
                let a = tau * i / segs;
                let px = cx + rx * cos(a);
                let py = cy + ry * sin(a);
                scene.draw(clip, kgpui::Rect { px - t * 0.5, py - t * 0.5, t, t }, ink, kgpui::Paint.Fill { t * 0.5 });
            }
        }
    } else if sh.kind == TOOL_ARROW {
        let dx = sh.x1 - sh.x0;
        let dy = sh.y1 - sh.y0;
        let len = sqrt(dx * dx + dy * dy);
        if len >= 4.0 {
            let ux = dx / len;
            let uy = dy / len;
            let head_len = clamp_f(t * 4.2, 14.0, len * 0.45);
            let steps = clamp_i((len / (t * 0.45)) as! i64, 4, 240);
            for i in steps {
                let f = (i as f32) / steps;
                let px = sh.x0 + dx * f;
                let py = sh.y0 + dy * f;
                let rem = len * (1.0 - f);
                let rad = if rem < head_len { (rem / head_len) * head_len * 0.52 } else { t * 0.55 };
                if rad >= 0.8 {
                    scene.draw(clip, kgpui::Rect { px - rad, py - rad, rad * 2.0, rad * 2.0 }, ink, kgpui::Paint.Fill { rad });
                }
            }
        }
    } else if sh.kind == TOOL_PEN && sh.pt_len > 0 {
        for k in sh.pt_len {
            let p1 = pts[sh.pt_start + k];
            if k == 0 {
                scene.draw(clip, kgpui::Rect { p1.x - t * 0.5, p1.y - t * 0.5, t, t }, ink, kgpui::Paint.Fill { t * 0.5 });
            } else {
                let p0 = pts[sh.pt_start + k - 1];
                let d = sqrt((p1.x - p0.x) * (p1.x - p0.x) + (p1.y - p0.y) * (p1.y - p0.y));
                let stp = clamp_i((d / (t * 0.4)) as! i64, 1, 64);
                for j in 1..(stp + 1) {
                    let u = (j as f32) / stp;
                    let px = p0.x + (p1.x - p0.x) * u;
                    let py = p0.y + (p1.y - p0.y) * u;
                    scene.draw(clip, kgpui::Rect { px - t * 0.5, py - t * 0.5, t, t }, ink, kgpui::Paint.Fill { t * 0.5 });
                }
            }
        }
    } else if sh.kind == TOOL_MOSAIC && sh.pt_len > 0 {
        let b = if t * 2.4 < 8.0 { 8.0 } else { t * 2.4 };
        let bi = b as! i64;
        for k in sh.pt_len {
            let pt = pts[sh.pt_start + k];
            let gx0 = ((pt.x - b) as! i64) / bi;
            let gy0 = ((pt.y - b) as! i64) / bi;
            for oy in 3 {
                for ox in 3 {
                    let bx = (gx0 + ox) * bi;
                    let by = (gy0 + oy) * bi;
                    let cr, cg, cb = sample_rgb(cap, bx + bi / 2, by + bi / 2);
                    let mc = kgpui::Color { cr, cg, cb };
                    scene.draw(clip, kgpui::Rect { bx, by, b, b }, mc, kgpui::Paint.Fill { 0.0 });
                }
            }
        }
    } else if sh.kind == TOOL_TEXT {
        let fsz = sh.stroke * 5.0 + 10.0;
        let txt_box = kgpui::Rect { sh.x0, sh.y0, 420.0 * dpi, fsz * 1.4 };
        if sh.text.len > 0 {
            scene.label(clip, txt_box, ink, sh.text[..], fsz, true, false, false, 600);
        }
    }
}

fn update_loupe_texture(s: Session&, images: desktop::Images&, px: i64, py: i64) {
    if px == s.loupe_cx && py == s.loupe_cy && s.loupe_asset.key != 0 { return; }
    s.loupe_cx = px;
    s.loupe_cy = py;
    let grid: i64 = 11;
    let cell: i64 = 10;
    let side = grid * cell; // 110x110
    s.loupe_buf.resize(side * side * 4, 255);
    let half = grid / 2;
    for gy in grid {
        for gx in grid {
            let r, g, b = sample_rgb(cap, px + gx - half, py + gy - half);
            for cy in cell {
                for cx in cell {
                    let ix = gx * cell + cx;
                    let iy = gy * cell + cy;
                    let off = (iy * side + ix) * 4;
                    let is_center = gx == half && gy == half && (cx == 0 || cy == 0 || cx == cell - 1 || cy == cell - 1);
                    let is_grid = cx == 0 || cy == 0;
                    if is_center {
                        s.loupe_buf[off] = 45; s.loupe_buf[off + 1] = 140; s.loupe_buf[off + 2] = 255; s.loupe_buf[off + 3] = 255;
                    } else if is_grid {
                        s.loupe_buf[off] = ((r as i64) * 3 / 4) as! u8;
                        s.loupe_buf[off + 1] = ((g as i64) * 3 / 4) as! u8;
                        s.loupe_buf[off + 2] = ((b as i64) * 3 / 4) as! u8;
                        s.loupe_buf[off + 3] = 255;
                    } else {
                        s.loupe_buf[off] = r; s.loupe_buf[off + 1] = g; s.loupe_buf[off + 2] = b; s.loupe_buf[off + 3] = 255;
                    }
                }
            }
        }
    }
    s.loupe_ver += 1;
    let la = kgpui::Asset { LOUPE_ASSET_KEY, s.loupe_ver, side, side };
    if desktop::upload_asset(images, la, s.loupe_buf[..]) {
        s.loupe_asset = la;
    }
}

fn paint_overlay(s: Session&, images: desktop::Images&, scene: kgpui::Scene&, vp: kgpui::Rect, dpi: f32) {
    scene.commands.clear();
    scene.bytes.clear();
    if s.screen_asset.key == 0 { return; }

    // 1) Frozen full-screen desktop background
    let _ = scene.image_asset(vp, vp, s.screen_asset, kgpui::Fit.Fill);

    // 2) Active highlight region (selection box OR hovered window auto-snap)
    var rx: f32 = 0.0; var ry: f32 = 0.0; var rw: f32 = 0.0; var rh: f32 = 0.0;
    let has_box = s.has_sel || s.has_hover_win;
    if s.has_sel {
        rx = s.sel_x; ry = s.sel_y; rw = s.sel_w; rh = s.sel_h;
    } else if s.has_hover_win {
        rx = s.hover_win.x; ry = s.hover_win.y; rw = s.hover_win.w; rh = s.hover_win.h;
    }

    let scrim = kgpui::Color { 0, 0, 0 };
    let scrim_op: f32 = 0.44;
    if has_box && rw >= 2.0 && rh >= 2.0 {
        // 4-strip scrim keeping the selected window/region 100% crisp and bright
        if ry > 0.0 { scene.draw(vp, kgpui::Rect { 0.0, 0.0, vp.w, ry }, scrim, kgpui::Paint.Fill { 0.0 }, scrim_op); }
        if ry + rh < vp.h { scene.draw(vp, kgpui::Rect { 0.0, ry + rh, vp.w, vp.h - (ry + rh) }, scrim, kgpui::Paint.Fill { 0.0 }, scrim_op); }
        if rx > 0.0 { scene.draw(vp, kgpui::Rect { 0.0, ry, rx, rh }, scrim, kgpui::Paint.Fill { 0.0 }, scrim_op); }
        if rx + rw < vp.w { scene.draw(vp, kgpui::Rect { rx + rw, ry, vp.w - (rx + rw), rh }, scrim, kgpui::Paint.Fill { 0.0 }, scrim_op); }
    } else {
        scene.draw(vp, vp, scrim, kgpui::Paint.Fill { 0.0 }, scrim_op);
    }

    // 3) Live annotations clipped strictly to selection box
    if s.has_sel && rw >= 2.0 && rh >= 2.0 {
        let sclip = kgpui::Rect { rx, ry, rw, rh };
        for sh in s.shapes { paint_shape_live(scene, sclip, sh, s.pts[..], cap, dpi); }
        if s.drawing { paint_shape_live(scene, sclip, s.cur_shape, s.pts[..], cap, dpi); }
        if s.editing_text && s.edit_shape_idx >= 0 && s.edit_shape_idx < s.shapes.len {
            let es = s.shapes[s.edit_shape_idx];
            let fsz = es.stroke * 5.0 + 10.0;
            let box = kgpui::Rect { es.x0 - 4.0 * dpi, es.y0 - 2.0 * dpi, 180.0 * dpi, fsz * 1.45 };
            scene.draw(sclip, box, theme::hex(0x007aff), kgpui::Paint.Stroke { 4.0 * dpi, 1.5 * dpi });
        }
    }

    // 4) Selection border, 8 resize handles & W x H pill
    let accent = theme::hex(0x07c160); // WeChat emerald-green capture border!
    if has_box && rw >= 2.0 && rh >= 2.0 {
        let bw = if s.has_sel { 2.0 * dpi } else { 2.5 * dpi };
        scene.draw(vp, kgpui::Rect { rx, ry, rw, rh }, accent, kgpui::Paint.Stroke { 0.0, bw });

        if s.has_sel {
            let hr = 4.5 * dpi;
            let hx: f32[8] = [rx, rx + rw * 0.5, rx + rw, rx + rw, rx + rw, rx + rw * 0.5, rx, rx];
            let hy: f32[8] = [ry, ry, ry, ry + rh * 0.5, ry + rh, ry + rh, ry + rh, ry + rh * 0.5];
            for i in 8 {
                let hbox = kgpui::Rect { hx[i] - hr, hy[i] - hr, hr * 2.0, hr * 2.0 };
                scene.draw(vp, hbox, accent, kgpui::Paint.Fill { hr });
                scene.draw(vp, hbox, theme::hex(0xffffff), kgpui::Paint.Stroke { hr, 1.5 * dpi });
            }
        }

        // Dimensions badge (top-left above selection)
        let sc = if cap.scale > 0.0 { cap.scale } else { 1.0 };
        let dim_txt = str(((rw / sc) as! i64), " × ", ((rh / sc) as! i64));
        let pw = 96.0 * dpi;
        let ph = 24.0 * dpi;
        let py = if ry >= ph + 8.0 * dpi { ry - ph - 6.0 * dpi } else { ry + 6.0 * dpi };
        let pbox = kgpui::Rect { rx, py, pw, ph };
        scene.draw(vp, pbox, kgpui::Color { 20, 22, 26 }, kgpui::Paint.Fill { 5.0 * dpi }, 0.86);
        scene.label(vp, pbox, theme::hex(0xffffff), dim_txt, 12.0 * dpi, false, false, false, 500, false, true);
    }

    // 5) WeChat Magnifier Loupe + Color Picker while hovering or resizing selection
    let show_loupe = !s.has_sel || s.drag_mode == DRAG_CREATE || (s.drag_mode >= DRAG_NW && s.drag_mode <= DRAG_W);
    if show_loupe {
        let lx_px = s.mouse_x as! i64;
        let ly_px = s.mouse_y as! i64;
        update_loupe_texture(s, images, lx_px, ly_px);
        let lw = 124.0 * dpi;
        let lh = 166.0 * dpi;
        var lx = s.mouse_x + 18.0 * dpi;
        var ly = s.mouse_y + 18.0 * dpi;
        if lx + lw > vp.w - 8.0 * dpi { lx = s.mouse_x - lw - 18.0 * dpi; }
        if ly + lh > vp.h - 8.0 * dpi { ly = s.mouse_y - lh - 18.0 * dpi; }
        let card = kgpui::Rect { lx, ly, lw, lh };
        scene.draw(vp, card, kgpui::Color { 24, 26, 30 }, kgpui::Paint.Fill { 8.0 * dpi }, 0.93);
        scene.draw(vp, card, theme::hex(0xffffff), kgpui::Paint.Stroke { 8.0 * dpi, 1.0 * dpi }, 0.20);
        if s.loupe_asset.key != 0 {
            let img_r = kgpui::Rect { lx + 7.0 * dpi, ly + 7.0 * dpi, 110.0 * dpi, 110.0 * dpi };
            let _ = scene.image_asset(vp, img_r, s.loupe_asset, kgpui::Fit.Fill);
            scene.draw(vp, img_r, theme::hex(0xffffff), kgpui::Paint.Stroke { 3.0 * dpi, 1.0 * dpi }, 0.32);
        }
        let cr, cg, cb = sample_rgb(cap, lx_px, ly_px);
        var hex_s: u8[..16] = "";
        format_hex_rgb(cr, cg, cb, hex_s);
        let sw_r = kgpui::Rect { lx + 10.0 * dpi, ly + 125.0 * dpi, 12.0 * dpi, 12.0 * dpi };
        scene.draw(vp, sw_r, kgpui::Color { cr, cg, cb }, kgpui::Paint.Fill { 3.0 * dpi });
        scene.draw(vp, sw_r, theme::hex(0xffffff), kgpui::Paint.Stroke { 3.0 * dpi, 1.0 * dpi });
        scene.label(vp, kgpui::Rect { lx + 28.0 * dpi, ly + 121.0 * dpi, 90.0 * dpi, 18.0 * dpi },
            theme::hex(0xffffff), hex_s[..], 11.5 * dpi, true, false, false, 600, false, true);
        let tip = if s.zh { "按 C 复制色值 · 右键重选" } else { "C: copy color · R-click reset" };
        scene.label(vp, kgpui::Rect { lx + 8.0 * dpi, ly + 142.0 * dpi, lw - 16.0 * dpi, 18.0 * dpi },
            theme::hex(0xa8b0bd), tip, 9.5 * dpi, false, false, false, 400);
    }

    // 6) WeChat Floating Action & Annotation Toolbar
    if s.has_sel && rw >= 4.0 && rh >= 4.0 && s.drag_mode != DRAG_CREATE {
        let tb = toolbar_rect(s, vp, dpi);
        scene.draw(vp, tb, kgpui::Color { 28, 30, 35 }, kgpui::Paint.Fill { 8.0 * dpi }, 0.95);
        scene.draw(vp, tb, theme::hex(0xffffff), kgpui::Paint.Stroke { 8.0 * dpi, 1.0 * dpi }, 0.16);

        // Dividers between [Tools(0..5) | Undo(6) | Actions(7..9) | Cancel/Done(10..11)]
        let div1_x = tb.x + 8.0 * dpi + 6.0 * 34.0 * dpi + 4.0 * dpi;
        let div2_x = div1_x + 34.0 * dpi + 9.0 * dpi;
        scene.draw(vp, kgpui::Rect { div1_x, tb.y + 9.0 * dpi, 1.0 * dpi, tb.h - 18.0 * dpi }, theme::hex(0xffffff), kgpui::Paint.Fill { 0.0 }, 0.14);
        scene.draw(vp, kgpui::Rect { div2_x, tb.y + 9.0 * dpi, 1.0 * dpi, tb.h - 18.0 * dpi }, theme::hex(0xffffff), kgpui::Paint.Fill { 0.0 }, 0.14);

        let zh_tips: const u8[:][12] = ["矩形", "椭圆", "箭头", "画笔", "马赛克", "文字", "撤销 (⌘Z)", "钉在桌面", "保存 (⌘S)", "复制 (⌘C)", "取消 (Esc)", "完成 (Enter)"];
        let en_tips: const u8[:][12] = ["Rectangle", "Ellipse", "Arrow", "Brush", "Mosaic", "Text", "Undo (⌘Z)", "Pin", "Save (⌘S)", "Copy (⌘C)", "Cancel (Esc)", "Done (Enter)"];
        var hov_idx: i32 = -1;
        var hov_r = kgpui::Rect { .. };
        for bi in 12 {
            let br = toolbar_btn_rect(tb, bi as! i32, dpi);
            let is_active = bi < 6 && s.tool == ((bi + 1) as! i32);
            let is_done = bi == 11;
            let is_cancel = bi == 10;
            let is_hov = pt_in(br, s.mouse_x, s.mouse_y);
            if is_hov { hov_idx = bi as! i32; hov_r = br; }
            if is_done {
                scene.draw(vp, br, if is_hov { theme::hex(0x06ad56) } else { accent }, kgpui::Paint.Fill { 6.0 * dpi });
            } else if is_active {
                scene.draw(vp, br, accent, kgpui::Paint.Fill { 6.0 * dpi }, 0.25);
            } else if is_hov {
                scene.draw(vp, br, theme::hex(0xffffff), kgpui::Paint.Fill { 6.0 * dpi }, 0.12);
            }
            let ink = if is_done { theme::hex(0xffffff) }
                else if is_active { accent }
                else if is_cancel { theme::hex(0xff6961) }
                else if bi == 6 && s.shapes.len == 0 { theme::hex(0x636b78) }
                else { theme::hex(0xe8edf5) };
            let cx = br.x + br.w * 0.5;
            let cy = br.y + br.h * 0.5;
            let isz = 16.0 * dpi;
            let ibox = kgpui::Rect { cx - isz * 0.5, cy - isz * 0.5, isz, isz };
            if bi == 0 {
                // Crisp vector Rectangle
                let rw_i = 15.0 * dpi; let rh_i = 11.0 * dpi;
                scene.draw(vp, kgpui::Rect { cx - rw_i * 0.5, cy - rh_i * 0.5, rw_i, rh_i }, ink, kgpui::Paint.Stroke { 2.0 * dpi, 1.6 * dpi });
            } else if bi == 1 {
                // Crisp vector Ellipse / Circle
                let rd = 13.0 * dpi;
                scene.draw(vp, kgpui::Rect { cx - rd * 0.5, cy - rd * 0.5, rd, rd }, ink, kgpui::Paint.Stroke { rd * 0.5, 1.6 * dpi });
            } else if bi == 2 {
                // Crisp vector Arrow (bottom-left to top-right)
                let a0x = cx - 6.0 * dpi; let a0y = cy + 6.0 * dpi;
                let a1x = cx + 6.0 * dpi; let a1y = cy - 6.0 * dpi;
                for stp in 9 {
                    let f = (stp as f32) / 8.0;
                    let px = a0x + (a1x - a0x) * f;
                    let py = a0y + (a1y - a0y) * f;
                    scene.draw(vp, kgpui::Rect { px - 0.9 * dpi, py - 0.9 * dpi, 1.8 * dpi, 1.8 * dpi }, ink, kgpui::Paint.Fill { 0.9 * dpi });
                }
                scene.draw(vp, kgpui::Rect { a1x - 5.5 * dpi, a1y - 0.8 * dpi, 6.2 * dpi, 1.6 * dpi }, ink, kgpui::Paint.Fill { 0.8 * dpi });
                scene.draw(vp, kgpui::Rect { a1x - 0.8 * dpi, a1y - 0.8 * dpi, 1.6 * dpi, 6.2 * dpi }, ink, kgpui::Paint.Fill { 0.8 * dpi });
            } else if bi == 3 {
                // Crisp dynamically-tinted vector Brush / Pen
                let g = brand::glyph(913);
                scene.draw(vp, ibox, ink, kgpui::Paint.Asset { g.key, g.version });
            } else if bi == 4 {
                // Crisp 3x3 Mosaic checkerboard icon
                let cs = 4.2 * dpi;
                let gx0 = cx - cs * 1.5;
                let gy0 = cy - cs * 1.5;
                for my_i in 3 {
                    for mx_i in 3 {
                        let op: f32 = if (mx_i + my_i) % 2 == 0 { 0.92 } else { 0.28 };
                        scene.draw(vp, kgpui::Rect { gx0 + mx_i * cs, gy0 + my_i * cs, cs - 0.5 * dpi, cs - 0.5 * dpi }, ink, kgpui::Paint.Fill { 0.5 * dpi }, op);
                    }
                }
            } else if bi == 5 {
                // Crisp bold Text 'A'
                scene.label(vp, br, ink, "A", 14.5 * dpi, false, false, false, 700);
            } else if bi == 6 {
                let g = brand::glyph(914);
                scene.draw(vp, ibox, ink, kgpui::Paint.Asset { g.key, g.version });
            } else if bi == 7 {
                let g = brand::glyph(905);
                scene.draw(vp, ibox, ink, kgpui::Paint.Asset { g.key, g.version });
            } else if bi == 8 {
                let g = brand::glyph(918);
                scene.draw(vp, ibox, ink, kgpui::Paint.Asset { g.key, g.version });
            } else if bi == 9 {
                let g = brand::glyph(909);
                scene.draw(vp, ibox, ink, kgpui::Paint.Asset { g.key, g.version });
            } else if bi == 10 {
                let g = brand::glyph(920);
                let csz = 14.0 * dpi;
                let cbox = kgpui::Rect { cx - csz * 0.5, cy - csz * 0.5, csz, csz };
                scene.draw(vp, cbox, ink, kgpui::Paint.Asset { g.key, g.version });
            } else {
                let g = brand::glyph(926);
                let dsz = 15.0 * dpi;
                let dbox = kgpui::Rect { cx - dsz * 0.5, cy - dsz * 0.5, dsz, dsz };
                scene.draw(vp, dbox, ink, kgpui::Paint.Asset { g.key, g.version });
            }
        }
        // WeChat-style floating tooltip for hovered toolbar button
        if hov_idx >= 0 && hov_idx < 12 {
            let tip_s = if s.zh { zh_tips[hov_idx] } else { en_tips[hov_idx] };
            let ttw = (tip_s.len * 7.2 + 18.0) * dpi;
            let tth = 22.0 * dpi;
            var ttx = hov_r.x + (hov_r.w - ttw) * 0.5;
            if ttx < 8.0 * dpi { ttx = 8.0 * dpi; }
            if ttx + ttw > vp.w - 8.0 * dpi { ttx = vp.w - ttw - 8.0 * dpi; }
            let tty = if tb.y >= tth + 10.0 * dpi { tb.y - tth - 6.0 * dpi } else { tb.y + tb.h + 6.0 * dpi };
            let ttbox = kgpui::Rect { ttx, tty, ttw, tth };
            scene.draw(vp, ttbox, kgpui::Color { 18, 20, 24 }, kgpui::Paint.Fill { 5.0 * dpi }, 0.92);
            scene.draw(vp, ttbox, theme::hex(0xffffff), kgpui::Paint.Stroke { 5.0 * dpi, 1.0 * dpi }, 0.14);
            scene.label(vp, ttbox, theme::hex(0xf0f2f7), tip_s, 11.0 * dpi, false, false, false, 500);
        }

        // Color & stroke width sub-toolbar when a drawing tool is active
        if s.tool != TOOL_NONE {
            let sb = subbar_rect(s, tb, vp, dpi);
            scene.draw(vp, sb, kgpui::Color { 28, 30, 35 }, kgpui::Paint.Fill { 8.0 * dpi }, 0.95);
            scene.draw(vp, sb, theme::hex(0xffffff), kgpui::Paint.Stroke { 8.0 * dpi, 1.0 * dpi }, 0.16);
            let dot_sz: f32[3] = [6.0, 9.0, 13.0];
            for wi in 3 {
                let wr = kgpui::Rect { sb.x + (10.0 + wi * 28.0) * dpi, sb.y + 4.0 * dpi, 24.0 * dpi, 28.0 * dpi };
                let ds = dot_sz[wi] * dpi;
                let dr = kgpui::Rect { wr.x + (wr.w - ds) * 0.5, wr.y + (wr.h - ds) * 0.5, ds, ds };
                let col = if s.width_idx == (wi as! i32) { accent } else { theme::hex(0xb0b8c5) };
                scene.draw(vp, dr, col, kgpui::Paint.Fill { ds * 0.5 });
            }
            scene.draw(vp, kgpui::Rect { sb.x + 96.0 * dpi, sb.y + 8.0 * dpi, 1.0 * dpi, sb.h - 16.0 * dpi }, theme::hex(0xffffff), kgpui::Paint.Fill { 0.0 }, 0.14);
            for ci in 6 {
                let cr = kgpui::Rect { sb.x + (104.0 + ci * 27.0) * dpi, sb.y + 4.0 * dpi, 24.0 * dpi, 28.0 * dpi };
                let ds = 16.0 * dpi;
                let dr = kgpui::Rect { cr.x + (cr.w - ds) * 0.5, cr.y + (cr.h - ds) * 0.5, ds, ds };
                scene.draw(vp, dr, theme::hex(COLORS[ci]), kgpui::Paint.Fill { ds * 0.5 });
                if s.color_idx == (ci as! i32) {
                    scene.draw(vp, kgpui::Rect { dr.x - 2.0 * dpi, dr.y - 2.0 * dpi, ds + 4.0 * dpi, ds + 4.0 * dpi },
                        theme::hex(0xffffff), kgpui::Paint.Stroke { (ds + 4.0 * dpi) * 0.5, 2.0 * dpi });
                } else {
                    scene.draw(vp, dr, theme::hex(0xffffff), kgpui::Paint.Stroke { ds * 0.5, 1.0 * dpi }, 0.35);
                }
            }
        }
    }
    if s.action_error {
        let box = kgpui::Rect { (vp.w - 340.0 * dpi) * 0.5, 22.0 * dpi, 340.0 * dpi, 36.0 * dpi };
        scene.draw(vp, box, theme::hex(0x28292e), kgpui::Paint.Fill { 9.0 * dpi });
        scene.label(vp, box, theme::hex(0xffffff),
            if s.zh { "操作失败，已保留选区。请重试或按 Esc 关闭提示" } else { "Action failed. Retry or press Esc to dismiss." },
            12.0 * dpi, false, false, false, 500);
    }
}
