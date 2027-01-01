// Keep the native macOS title and system buttons for Mission Control,
// accessibility, resizing and fullscreen, but draw the chat all the way up.
namespace window_frame;
import std;
import src.domain.unread;
import os;
import ffi;
import kgpui;
import kgpui.macos;

extern ptr fn named_font(fp: u64, cls: u64, selector: u64, name: u64, size: f64) -> u64;
extern ptr fn objc_msg_3(fp: u64, obj: u64, sel: u64, a0: u64, a1: u64, a2: u64) -> u64;
extern ptr fn objc_msg_7(fp: u64, obj: u64, sel: u64, a0: u64, a1: u64, a2: u64, a3: u64, a4: u64, a5: u64, a6: u64) -> u64;
extern ptr fn objc_msg_8(fp: u64, obj: u64, sel: u64, a0: u64, a1: u64, a2: u64, a3: u64, a4: u64, a5: u64, a6: u64, a7: u64) -> u64;
extern ptr fn objc_alloc_cls(fp: u64, sup: u64, name: u64, extra: u64) -> u64;
extern ptr fn objc_add_method(fp: u64, cls: u64, sel: u64, imp: u64, types: u64) -> u8;
extern ptr fn objc_reg_cls(fp: u64, cls: u64);
extern ptr fn block_call_u64(fp: u64, blk: u64, arg: u64);
extern ptr fn win_call0(fp: u64) -> u64;
extern ptr fn win_call1(fp: u64, a0: u64) -> u64;
extern ptr fn win_call1_i32(fp: u64, a0: u32) -> i32;
extern ptr fn win_call1_ptr_i32(fp: u64, a0: u64) -> i32;
extern ptr fn win_call2_i32(fp: u64, a0: u64, a1: i32) -> i32;
extern ptr fn win_shell_exec_w(fp: u64, hwnd: u64, op: u64, file: u64, params: u64, dir: u64, show: i32) -> u64;
extern ptr fn win_reg_get_w(fp: u64, hkey: u64, subkey: u64, val: u64, flags: u32, ptype: u64, pdata: u64, pcb: u64) -> i32;

fn is_windows_host() -> bool {
    var hos: u8[>..] = [];
    return host_os(hos) && hos[..] == "windows";
}

fn push_u16_le(out: u8[>..]&, v: u32) {
    out.push((v & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
}

fn utf8_to_utf16(src: const u8[:], out: u8[>..]&, slash_to_backslash: bool = false) {
    out.clear();
    var i: i64 = 0;
    while i < src.len {
        let b0 = src[i] as u32;
        var cp: u32 = 0xfffd;
        if b0 < 0x80 {
            cp = if slash_to_backslash && b0 == 47 { 92 } else { b0 };
            i += 1;
        } else if (b0 & 0xe0) == 0xc0 && i + 1 < src.len {
            cp = ((b0 & 0x1f) << 6) | ((src[i + 1] as u32) & 0x3f);
            i += 2;
        } else if (b0 & 0xf0) == 0xe0 && i + 2 < src.len {
            cp = ((b0 & 0x0f) << 12) | (((src[i + 1] as u32) & 0x3f) << 6) | ((src[i + 2] as u32) & 0x3f);
            i += 3;
        } else if (b0 & 0xf8) == 0xf0 && i + 3 < src.len {
            cp = ((b0 & 0x07) << 18) | (((src[i + 1] as u32) & 0x3f) << 12)
               | (((src[i + 2] as u32) & 0x3f) << 6) | ((src[i + 3] as u32) & 0x3f);
            i += 4;
        } else {
            i += 1;
        }
        if cp <= 0xffff {
            push_u16_le(out, cp);
        } else {
            let u = cp - 0x10000;
            push_u16_le(out, 0xd800 | (u >> 10));
            push_u16_le(out, 0xdc00 | (u & 0x3ff));
        }
    }
    push_u16_le(out, 0);
}

fn utf16_to_utf8(ptr: u64, max_wchars: i64, out: u8[>..]&) -> bool {
    out.clear();
    if ptr == 0 || max_wchars <= 0 { return false; }
    var i: i64 = 0;
    while i < max_wchars {
        let lo = ffi::load_u8(ptr + (i * 2) as u64) as u32;
        let hi = ffi::load_u8(ptr + (i * 2 + 1) as u64) as u32;
        let w0 = lo | (hi << 8);
        if w0 == 0 { break; }
        var cp: u32 = w0;
        if w0 >= 0xd800 && w0 <= 0xdbff && i + 1 < max_wchars {
            let lo2 = ffi::load_u8(ptr + ((i + 1) * 2) as u64) as u32;
            let hi2 = ffi::load_u8(ptr + ((i + 1) * 2 + 1) as u64) as u32;
            let w1 = lo2 | (hi2 << 8);
            if w1 >= 0xdc00 && w1 <= 0xdfff {
                cp = 0x10000 + (((w0 - 0xd800) << 10) | (w1 - 0xdc00));
                i += 1;
            }
        }
        if cp < 0x80 {
            out.push(cp as! u8);
        } else if cp < 0x800 {
            out.push((0xc0 | (cp >> 6)) as! u8);
            out.push((0x80 | (cp & 0x3f)) as! u8);
        } else if cp < 0x10000 {
            out.push((0xe0 | (cp >> 12)) as! u8);
            out.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
            out.push((0x80 | (cp & 0x3f)) as! u8);
        } else {
            out.push((0xf0 | (cp >> 18)) as! u8);
            out.push((0x80 | ((cp >> 12) & 0x3f)) as! u8);
            out.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
            out.push((0x80 | (cp & 0x3f)) as! u8);
        }
        i += 1;
    }
    return out.len > 0;
}

fn push_utf16_ascii(out: u8[>..]&, s: const u8[:]) {
    for b in s { push_u16_le(out, b); }
    push_u16_le(out, 0);
}

// Resolve installed system assets by PostScript name. Their directory and
// face order vary between macOS releases. Do not package system fonts.
fn cjk_path(out: u8[>..]&) -> bool {
    if !macos::load_appkit() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let font = named_font(macos::system.msg,macos::cls("NSFont"),macos::selector("fontWithName:size:"),
                          macos::string("PingFangSC-Regular"),14.0);
    if font == 0 { return false; }
    let desc = macos::get(font,"fontDescriptor");
    let url = macos::call(desc,"objectForKey:",macos::string("NSCTFontFileURLAttribute"));
    if url == 0 || macos::get(url,"isFileURL") == 0 { return false; }
    return ffi::cstr(macos::get(macos::get(url,"path"),"UTF8String"),out) && out.len > 0;
}

extern fn hit_test(window: u64, callback: u64, data: u64) -> bool = "SDL_SetWindowHitTest";
// Resolve SDL_OpenURL at runtime. Headless UI tests do not link the SDL
// library, while desktop builds still expose the symbol through RTLD_DEFAULT.
extern ptr fn sdl_open_url_ptr(fp: u64, url: u64) -> bool;
extern fn sdl_set_hint(name: u64, val: u64) -> bool = "SDL_SetHint";
extern fn sdl_set_event_filter(cb: u64, userdata: u64) = "SDL_SetEventFilter";
extern fn sdl_window_id(window: u64) -> u32 = "SDL_GetWindowID";
extern ptr fn sdl_push_event_ptr(fp: u64, event: u64) -> bool;
extern fn sdl_hide_window(w: u64) -> bool = "SDL_HideWindow";
extern fn sdl_show_window(w: u64) -> bool = "SDL_ShowWindow";
extern fn sdl_raise_window(w: u64) -> bool = "SDL_RaiseWindow";
extern fn sdl_set_window_bordered(w: u64, bordered: bool) -> bool = "SDL_SetWindowBordered";
extern fn sdl_set_window_title(w: u64, title: u64) = "SDL_SetWindowTitle";
extern fn sdl_minimize_window(w: u64) = "SDL_MinimizeWindow";
extern fn sdl_maximize_window(w: u64) = "SDL_MaximizeWindow";
extern fn sdl_window_display(w: u64) -> u32 = "SDL_GetDisplayForWindow";
extern fn sdl_work_area(display: u32, bounds: u64) -> bool = "SDL_GetDisplayUsableBounds";
extern fn sdl_frame_size(w: u64, width: u64, height: u64) -> bool = "SDL_GetWindowSize";
extern fn sdl_restore_window(w: u64) = "SDL_RestoreWindow";
extern fn sdl_get_window_flags(w: u64) -> u64 = "SDL_GetWindowFlags";
extern fn sdl_create_surface_from(w: i32, h: i32, fmt: u32, pixels: u64, pitch: i32) -> u64 = "SDL_CreateSurfaceFrom";
extern fn sdl_destroy_surface(surf: u64) = "SDL_DestroySurface";
extern fn sdl_create_tray(icon: u64, tooltip: u64) -> u64 = "SDL_CreateTray";
extern fn sdl_set_tray_icon(tray: u64, icon: u64) = "SDL_SetTrayIcon";
extern fn sdl_set_tray_tooltip(tray: u64, tooltip: u64) = "SDL_SetTrayTooltip";
extern fn sdl_destroy_tray(tray: u64) = "SDL_DestroyTray";
extern fn sdl_create_tray_menu(tray: u64) -> u64 = "SDL_CreateTrayMenu";
extern fn sdl_insert_tray_entry(menu: u64, pos: i32, label: u64, flags: u32) -> u64 = "SDL_InsertTrayEntryAt";
extern fn sdl_set_tray_cb(entry: u64, cb: u64, userdata: u64) = "SDL_SetTrayEntryCallback";

const SDL_EVENT_QUIT: u32 = 0x100;
const SDL_EVENT_WINDOW_CLOSE_REQUESTED: u32 = 0x210;
const SDL_EVENT_USER:                   u32 = 0x8000;
const SDL_PIXELFORMAT_RGBA32:           u32 = 0x16762004;
const SDL_TRAYENTRY_BUTTON:             u32 = 1;

var g_bg_hide_requested:      bool = false;
var g_tray_show_req:          bool = false;
var g_tray_shot_req:          bool = false;
var g_tray_quit_req:          bool = false;
var g_saw_inactive_since_hide: bool = false;
var g_sdl_push_event_fn:      u64  = 0;
var g_tray_handle:            u64  = 0;
var g_tray_icon_rgba:         u8[>..] = [];
var g_status_button:          u64 = 0;
var g_tray_render_rgba:       u8[>..] = [];
var g_tray_icon_side:         i64 = 0;
var g_tray_badge_count:       i64 = -1;
var g_global_block_isa:       u64  = 0;
var g_global_block_checked:   bool = false;
var g_sdl_window:             u64  = 0;
var g_sdl_open_url_fn:        u64  = 0;

fn sdl_open_url(url: u64) -> bool {
    if g_sdl_open_url_fn == 0 {
        g_sdl_open_url_fn = ffi::dlsym(0xfffffffffffffffe, "SDL_OpenURL");
    }
    if g_sdl_open_url_fn == 0 { return false; }
    return sdl_open_url_ptr(g_sdl_open_url_fn, url);
}

// Resolves _NSConcreteGlobalBlock via dlopen (K's ffi::dlsym(0, ...) always returns 0).
fn macos_global_block_isa() -> u64 {
    if g_global_block_checked { return g_global_block_isa; }
    g_global_block_checked = true;
    var h = ffi::dlopen("/usr/lib/system/libsystem_blocks.dylib");
    if h == 0 { h = ffi::dlopen("/usr/lib/libSystem.B.dylib"); }
    if h != 0 {
        g_global_block_isa = ffi::dlsym(h, "_NSConcreteGlobalBlock");
    }
    return g_global_block_isa;
}

fn push_wake_event() {
    if g_sdl_push_event_fn == 0 { return; }
    var ev: u8[128] = [0; 128];
    ffi::store_u32(ffi::slice_ptr(ev[..]), SDL_EVENT_USER);
    let _ = sdl_push_event_ptr(g_sdl_push_event_fn, ffi::slice_ptr(ev[..]));
}

// SDL3 Cocoa can populate button.x/y from the preceding mouse motion. An
// AppKit click need not have a preceding motion (including after a focus
// change). Resolve each edge while NSApp is dispatching that same event.
const SDL_BUTTON_DOWN: u32 = 0x401;
const SDL_BUTTON_UP: u32 = 0x402;
var pointer_window: u64 = 0;
var pointer_window_id: u32 = 0;

fn native_button_matches(down: bool, button: u8, kind: u64) -> bool
    ensures left: button != 1 || result == ((down && kind == 1) || (!down && kind == 2))
    ensures right: button != 3 || result == ((down && kind == 3) || (!down && kind == 4))
    ensures supported: !result || button == 1 || button == 3
{
    if button == 1 { return if down { kind == 1 } else { kind == 2 }; }
    if button == 3 { return if down { kind == 3 } else { kind == 4 }; }
    return false;
}

fn correct_button_position(event: u64, down: bool) {
    // SDL3 MouseButtonEvent: windowID, which, button, x and y. Only the
    // normal Cocoa mouse (which=0), never injected, touch or pen events.
    if pointer_window == 0 || pointer_window_id == 0 || ffi::load_u32(event + 16) != pointer_window_id ||
       ffi::load_u32(event + 20) != 0 { return; }
    let app = macos::get(macos::cls("NSApplication"), "sharedApplication");
    let current = macos::get(app, "currentEvent");
    if current == 0 || !native_button_matches(down, ffi::load_u8(event + 24), macos::get(current, "type")) ||
       macos::get(current, "window") != pointer_window { return; }
    let view = macos::get(pointer_window, "contentView");
    if view == 0 { return; }
    let pt = macos::drag_location(macos::system.msg, current, macos::selector("locationInWindow"));
    let local = macos::convert_location(macos::system.msg, view, macos::selector("convertPoint:fromView:"), pt, 0);
    let bounds = macos::ax_rect(macos::system.msg_stret, view, macos::selector("bounds"));
    if bounds.w <= 0 || bounds.h <= 0 { return; }
    let x = local.x - bounds.x;
    let y = if macos::get(view, "isFlipped") != 0 { local.y - bounds.y } else { bounds.h - (local.y - bounds.y) };
    // Keep outside releases outside. gfx scales points to pixels exactly once.
    ffi::store_f32(event + 28, x as! f32);
    ffi::store_f32(event + 32, y as! f32);
}

export raw "kchat_close_event_filter" fn close_event_filter(userdata: u64, event: u64) -> u8 {
    if event == 0 { return 1; }
    let kind = ffi::load_u32(event);
    if (kind == SDL_BUTTON_DOWN || kind == SDL_BUTTON_UP) && userdata != 0 && sdl::main_thread(userdata) != 0 {
        correct_button_position(event, kind == SDL_BUTTON_DOWN);
    }
    if kind == SDL_EVENT_QUIT {
        // Keep the normal event loop alive for the unsent attachment prompt.
        g_tray_quit_req = true;
        ffi::store_u32(event, SDL_EVENT_USER);
        return 1;
    }
    if kind == SDL_EVENT_WINDOW_CLOSE_REQUESTED {
        g_bg_hide_requested = true;
        // Rewrite close event to harmless SDL_EVENT_USER so SDL_WaitEventTimeout wakes in 0ms
        // without triggering k-gfx's quit path; KChat hides cleanly to background instead.
        ffi::store_u32(event, SDL_EVENT_USER);
        return 1;
    }
    return 1;
}

export raw "kchat_tray_show_cb" fn tray_show_cb(userdata: u64, entry: u64) {
    let _ = userdata; let _ = entry;
    g_tray_show_req = true;
    push_wake_event();
}

export raw "kchat_tray_shot_cb" fn tray_shot_cb(userdata: u64, entry: u64) {
    let _ = userdata; let _ = entry;
    g_tray_shot_req = true;
    push_wake_event();
}

export raw "kchat_tray_quit_cb" fn tray_quit_cb(userdata: u64, entry: u64) {
    let _ = userdata; let _ = entry;
    g_tray_quit_req = true;
    push_wake_event();
}

const FULL_CONTENT: u64 = 32768;
const FULL_SCREEN: u64 = 16384;
var drag_start: f32 = 0;
var drag_end: f32 = 0;

fn draggable(x: i32, y: i32) -> bool {
    if x < 60 || y < 0 || y >= 46 { return false; }
    if is_windows_host() { return x >= drag_start && x < drag_end; }
    return y < 8 || (x >= drag_start && x < drag_end);
}

// Pure layout calculation for macOS traffic lights inside a fixed-width ActivityBar.
// Tightens the system button group width (pitch 17pt, centered on rail_w / 2) so all
// three buttons stay strictly inside a compact 60dp ActivityBar without widening it.
fn traffic_button_x_pt(index: i64, btn_w_pt: i64, rail_w_pt: i64) -> i64
    requires valid_traffic_args: index >= 0 && index <= 2 && btn_w_pt >= 10 && btn_w_pt <= 16 && rail_w_pt >= 60
    ensures fits_inside_rail: result >= 5 && result + btn_w_pt <= rail_w_pt - 5
{
    return (rail_w_pt / 2) + (index - 1) * 17 - (btn_w_pt / 2);
}

// SDL calls this synchronously on the main thread, in window points.
export raw "kchat_frame_hit" fn frame_hit(window: u64, point: u64, data: u64) -> i32 {
    if point == 0 { return 0; }
    return if draggable(ffi::load_i32(point),ffi::load_i32(point+4)) { 1 } else { 0 };
}

fn safe_drag_start_pt(head_l: i64, left_stop: i64, default_pad: i64) -> i64
    requires bounded_coords: head_l >= 0 && head_l <= 100000 && left_stop >= 0 && left_stop <= 100000 && default_pad >= 0 && default_pad <= 10000
    ensures respects_left_stop: result >= left_stop
    ensures respects_head: result >= head_l
{
    let base = head_l + default_pad;
    if left_stop > base { return left_stop; }
    return base;
}

fn safe_drag_end_pt(start_pt: i64, head_r: i64, right_stop: i64, default_pad: i64) -> i64
    requires bounded_coords: start_pt >= 0 && start_pt <= 110000 && head_r >= 0 && head_r <= 100000 && right_stop >= 0 && right_stop <= 100000 && default_pad >= 0 && default_pad <= 10000
    ensures non_empty_or_collapsed: result >= start_pt
{
    let limit = if right_stop > 0 && right_stop < head_r { right_stop } else { head_r - default_pad };
    if limit < start_pt { return start_pt; }
    return limit;
}

fn layout(tree: const kgpui::Tree&, dpi: f32, modal: bool) {
    drag_start = 0;
    drag_end = 0;
    if modal || dpi <= 0 { return; }
    var head = kgpui::Rect { .. };
    var root = kgpui::Rect { .. };
    var left_stop: f32 = 0.0;
    var right_stop: f32 = 0.0;
    var has_head = false;
    var has_top_chrome = false;
    for n in tree.nodes {
        let id = n.id;
        // Stage / header containers across all views (never fall back into left sidebars 201/301/530/19001)
        if id == 190050 {
            head = n.bounds;
            has_head = true;
            has_top_chrome = true;
        } else if !has_top_chrome && (id == 222 || id == 320 || id == 19201 || id == 19607 || id == 190701) {
            head = n.bounds;
            has_head = true;
        } else if !has_head && (id == 220 || id == 319 || id == 19099) {
            head = n.bounds;
            has_head = true;
        } else if id == 1 {
            root = n.bounds;
        }
        // Left sidebars and top-left interactive controls that must never be swallowed by window drag
        if id == 201 || id == 301 || id == 530 || id == 19001 ||
           id == 223 || id == 3209 ||
           id == 19016 || id == 190052 || id == 190053 || id == 190155 || id == 190060 ||
           id == 19203 || id == 19218 || id == 19205 || id == 192230 ||
           id == 196070 || id == 19608 || id == 190702 {
            let r = (n.bounds.x + n.bounds.w) / dpi + 12.0;
            if n.bounds.w > 0 && r > left_stop { left_stop = r; }
        }
        // Top-right interactive header buttons that must never be swallowed by window drag
        if id == 62000 || id == 224 || id == 227 || id == 26042 ||
           id == 192239 || id == 192241 || id == 19226 || id == 19227 || id == 19215 ||
           id == 190985 || id == 190704 || id == 190705 {
            let l = n.bounds.x / dpi - 12.0;
            if n.bounds.w > 0 && (right_stop <= 0.0 || l < right_stop) { right_stop = l; }
        }
    }
    if !has_head { head = root; }
    if head.w <= 0 { return; }
    let head_l_raw = (head.x / dpi) as! i64;
    let head_r_raw = ((head.x + head.w) / dpi) as! i64;
    let head_l = if head_l_raw < 0 { 0 } else if head_l_raw > 100000 { 100000 } else { head_l_raw };
    let head_r = if head_r_raw < 0 { 0 } else if head_r_raw > 100000 { 100000 } else { head_r_raw };
    let lstop_raw = if left_stop > 0.0 { (left_stop + 0.5) as! i64 } else { 0 };
    let lstop = if lstop_raw < 0 { 0 } else if lstop_raw > 100000 { 100000 } else { lstop_raw };
    let rstop_raw = if right_stop > 0.0 { right_stop as! i64 } else { 0 };
    let rstop = if rstop_raw < 0 { 0 } else if rstop_raw > 100000 { 100000 } else { rstop_raw };
    let ds = safe_drag_start_pt(head_l, lstop, if has_head { 24 } else { 176 });
    let de = safe_drag_end_pt(ds, head_r, rstop, if has_head { 24 } else { 220 });
    drag_start = ds;
    drag_end = de;
}

fn can_position_buttons(window: u64, windows_host: bool, appkit_ready: bool) -> bool
    ensures cocoa_only: result == (window != 0 && !windows_host && appkit_ready)
{
    return window != 0 && !windows_host && appkit_ready;
}

fn position_buttons(window: u64) {
    // `native_window` is an SDL window on Windows. Keep this Cocoa-only
    // operation fail-closed even when a caller passes a platform handle.
    let windows_host = is_windows_host();
    let appkit_ready = if windows_host { false } else { macos::load_appkit() };
    if !can_position_buttons(window, windows_host, appkit_ready) { return; }
    if (macos::get(window,"styleMask") & FULL_SCREEN) != 0 { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    var moved = false;
    var sv: u64 = 0;
    for i in 3 {
        let button = macos::call(window,"standardWindowButton:",i as u64);
        if button == 0 { continue; }
        var rect = macos::ax_rect(macos::system.msg_stret,button,macos::selector("frame"));
        if rect.w <= 0 || rect.w > 22 { continue; }
        let bw: i64 = if rect.w < 10.0 { 10 } else if rect.w > 16.0 { 16 } else { (rect.w + 0.5) as! i64 };
        let x: f64 = traffic_button_x_pt(i, bw, 60);
        let dx = if rect.x >= x { rect.x - x } else { x - rect.x };
        if dx < 0.25 { continue; }
        rect.x = x;
        macos::ax_set_rect(macos::system.msg,button,macos::selector("setFrame:"),rect);
        if sv == 0 { sv = macos::get(button, "superview"); }
        moved = true;
    }
    if moved && sv != 0 {
        macos::notify1(macos::system.msg, sv, macos::selector("setNeedsDisplay:"), 1);
    }
}

fn is_valid_url(url_str: const u8[:]) -> bool {
    return url_str.len > 0 && (starts_with(url_str, "http://") || starts_with(url_str, "https://"));
}

fn open_url(url_str: const u8[:]) -> bool {
    if !is_valid_url(url_str) { return false; }
    if macos::load_appkit() {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        let ns_str = macos::string(url_str);
        if ns_str == 0 { return false; }
        let ns_url = macos::call(macos::cls("NSURL"), "URLWithString:", ns_str);
        if ns_url == 0 { return false; }
        let ws = macos::get(macos::cls("NSWorkspace"), "sharedWorkspace");
        if ws == 0 { return false; }
        return macos::call(ws, "openURL:", ns_url) != 0;
    }
    var z: u8[>..] = [];
    z.append(url_str);
    z.push(0);
    return sdl_open_url(ffi::slice_ptr(z[..]));
}

fn file_uri(path: const u8[:], out: u8[>..]&) -> bool
    ensures empty_path_rejected: path.len > 0 || !result
{
    out.clear();
    if path.len == 0 { return false; }
    out.append("file://");
    const HEX = "0123456789ABCDEF";
    for b in path {
        let safe = (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') ||
                   (b >= '0' && b <= '9') || b == '-' || b == '_' || b == '.' || b == '~';
        if b == '/' || safe { out.push(b); }
        else {
            let hi = ((b >> 4) & 15) as! i64;
            let lo = (b & 15) as! i64;
            if hi < 0 || hi >= HEX.len || lo < 0 || lo >= HEX.len { return false; }
            out.push('%');
            out.push(HEX[hi]);
            out.push(HEX[lo]);
        }
    }
    out.push(0);
    return out.len > 1;
}

// Open a downloaded attachment with the platform's registered media player.
// This keeps audio and video playback native to the host without embedding a
// second codec stack in the Pure-K desktop client.
fn open_file(path: const u8[:]) -> bool {
    if path.len == 0 { return false; }
    if macos::load_appkit() {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        let ws = macos::get(macos::cls("NSWorkspace"), "sharedWorkspace");
        if ws == 0 { return false; }
        return macos::call(ws, "openFile:", macos::string(path)) != 0;
    }
    if is_windows_host() {
        let sh = ffi::dlopen("shell32.dll");
        if sh == 0 { return false; }
        defer ffi::dlclose(sh);
        let p_exec = ffi::dlsym(sh, "ShellExecuteW");
        if p_exec == 0 { return false; }
        var op_w: u8[>..] = [];
        utf8_to_utf16("open", op_w, false);
        var path_w: u8[>..] = [];
        utf8_to_utf16(path, path_w, true);
        return win_shell_exec_w(p_exec, 0, ffi::slice_ptr(op_w[..]), ffi::slice_ptr(path_w[..]), 0, 0, 1) > 32;
    }
    var uri: u8[>..] = [];
    if !file_uri(path, uri) { return false; }
    return sdl_open_url(ffi::slice_ptr(uri[..]));
}

// Opens macOS System Settings -> Privacy & Security -> <pane>
// (e.g. Privacy_ScreenCapture, Privacy_Microphone, Privacy_SpeechRecognition).
fn open_privacy_settings(pane: const u8[:]) -> bool {
    if !macos::load_appkit() || pane.len == 0 { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let url_s = str("x-apple.systempreferences:com.apple.preference.security?", pane);
    let ns_str = macos::string(url_s[..]);
    if ns_str == 0 { return false; }
    let ns_url = macos::call(macos::cls("NSURL"), "URLWithString:", ns_str);
    if ns_url == 0 { return false; }
    let ws = macos::get(macos::cls("NSWorkspace"), "sharedWorkspace");
    if ws == 0 { return false; }
    return macos::call(ws, "openURL:", ns_url) != 0;
}

fn open_screen_capture_settings() -> bool {
    return open_privacy_settings("Privacy_ScreenCapture");
}

fn system_locale(out: u8[>..]&) -> bool {
    out.clear();
    if macos::load_appkit() {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        let langs = macos::get(macos::cls("NSLocale"), "preferredLanguages");
        if langs == 0 || macos::get(langs, "count") == 0 { return false; }
        let first = macos::call(langs, "objectAtIndex:", 0);
        if first == 0 { return false; }
        return ffi::cstr(macos::get(first, "UTF8String"), out) && out.len > 0;
    }
    if is_windows_host() {
        let k32 = ffi::dlopen("kernel32.dll");
        if k32 == 0 { return false; }
        defer ffi::dlclose(k32);
        let p_fn = ffi::dlsym(k32, "GetUserDefaultLocaleName");
        if p_fn == 0 { return false; }
        let buf = ffi::alloc(256);
        if buf == 0 { return false; }
        defer ffi::free(buf);
        let n = win_call2_i32(p_fn, buf, 128);
        if n <= 1 { return false; }
        return utf16_to_utf8(buf, 128, out);
    }
    return false;
}

fn system_is_dark() -> bool {
    if macos::load_appkit() {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        let defs = macos::get(macos::cls("NSUserDefaults"), "standardUserDefaults");
        if defs == 0 { return true; }
        let val = macos::call(defs, "stringForKey:", macos::string("AppleInterfaceStyle"));
        if val == 0 { return false; }
        var out: u8[>..] = [];
        return ffi::cstr(macos::get(val, "UTF8String"), out) && out[..] == "Dark";
    }
    if is_windows_host() {
        let adv = ffi::dlopen("advapi32.dll");
        if adv == 0 { return true; }
        defer ffi::dlclose(adv);
        let p_reg = ffi::dlsym(adv, "RegGetValueW");
        if p_reg == 0 { return true; }
        var sub_w: u8[>..] = [];
        utf8_to_utf16("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", sub_w, false);
        var val_w: u8[>..] = [];
        utf8_to_utf16("AppsUseLightTheme", val_w, false);
        let data_buf = ffi::alloc(16);
        if data_buf == 0 { return true; }
        defer ffi::free(data_buf);
        ffi::store_u32(data_buf, 0);
        ffi::store_u32(data_buf + 8, 4);
        // HKEY_CURRENT_USER on Win64 = 0xFFFFFFFF80000001; RRF_RT_REG_DWORD = 0x10
        let rc = win_reg_get_w(p_reg, 0xffffffff80000001, ffi::slice_ptr(sub_w[..]),
                               ffi::slice_ptr(val_w[..]), 0x10, 0, data_buf, data_buf + 8);
        if rc == 0 {
            return ffi::load_u32(data_buf) == 0;
        }
    }
    return true;
}

fn badge_label(count: i64, out: u8[>..]&) {
    let n = unread::display_count(count);
    if n == 100 { out.append("99+"); } else if n > 0 { format(out, n); }
}

fn set_dock_badge(count: i64) {
    if !macos::load_appkit() { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let app = macos::get(macos::cls("NSApplication"), "sharedApplication");
    if app == 0 { return; }
    let tile = macos::get(app, "dockTile");
    if tile == 0 { return; }
    if count <= 0 {
        macos::notify1(macos::system.msg, tile, macos::selector("setBadgeLabel:"), macos::string(""));
        return;
    }
    var lbl: u8[>..] = [];
    badge_label(count, lbl);
    macos::notify1(macos::system.msg, tile, macos::selector("setBadgeLabel:"), macos::string(lbl[..]));
}

// Keep the native window/taskbar label useful on platforms that do not expose
// a dock badge API. The count is intentionally capped so a burst of messages
// does not make the title bar jump in width.
fn set_status_badge(count: i64) {
    if g_sdl_window != 0 {
        var title: u8[>..] = [];
        title.append("KChat");
        if count > 0 {
            title.append(" · ");
            badge_label(count, title);
        }
        title.push(0);
        sdl_set_window_title(g_sdl_window, ffi::slice_ptr(title[..]));
    }
    update_tray_badge(count);
}

fn bounce_dock() {
    if !macos::load_appkit() { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let app = macos::get(macos::cls("NSApplication"), "sharedApplication");
    if app == 0 { return; }
    let _ = macos::call(app, "requestUserAttention:", 10);
}

fn play_sound(name: const u8[:]) {
    if macos::load_appkit() {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        let sname = if name.len > 0 { name } else { "Glass" };
        let snd = macos::call(macos::cls("NSSound"), "soundNamed:", macos::string(sname));
        if snd != 0 {
            let _ = macos::get(snd, "play");
        }
        return;
    }
    if is_windows_host() {
        let usr32 = ffi::dlopen("user32.dll");
        if usr32 == 0 { return; }
        defer ffi::dlclose(usr32);
        let p_beep = ffi::dlsym(usr32, "MessageBeep");
        if p_beep != 0 { let _ = win_call1_i32(p_beep, 0x40); }
    }
}

fn escape_applescript(src: const u8[:], out: u8[>..]&) {
    out.clear();
    var count: i64 = 0;
    for b in src {
        if count >= 180 { break; }
        if b < 32 {
            if b == '\n' || b == '\t' { out.push(' '); count += 1; }
            continue;
        }
        if b == '"' || b == '\\' { out.push('\\'); }
        out.push(b);
        count += 1;
    }
}

var g_un_loaded: bool = false;
var g_un_ready: bool = false;
var g_un_auth_block: u64 = 0;
var g_un_delegate: u64 = 0;
var g_un_seq: i64 = 0;

export raw fn un_auth_block_invoke(_blk: u64, _granted: u8, _err: u64) {
}

export raw fn un_will_present(_self: u64, _cmd: u64, _center: u64, _notif: u64, handler: u64) {
    if handler != 0 {
        let invoke = ffi::load_u64(handler + 16);
        if invoke != 0 {
            // UNNotificationPresentationOptionBanner (16) | List (8) | Sound (2) = 26
            block_call_u64(invoke, handler, 26);
        }
    }
}

fn un_make_auth_block() -> u64 {
    if g_un_auth_block != 0 { return g_un_auth_block; }
    let isa = macos_global_block_isa();
    if isa == 0 { return 0; }
    let mem = ffi::alloc(48);
    if mem == 0 { return 0; }
    ffi::store_u64(mem + 0, isa);
    ffi::store_u32(mem + 8, 1 << 28); // BLOCK_IS_GLOBAL
    ffi::store_u32(mem + 12, 0);
    ffi::store_u64(mem + 16, c_fn_ptr(un_auth_block_invoke));
    ffi::store_u64(mem + 24, mem + 32);
    ffi::store_u64(mem + 32, 0);
    ffi::store_u64(mem + 40, 32);
    g_un_auth_block = mem;
    return mem;
}

fn has_macos_bundle_id() -> bool {
    let bundle = macos::get(macos::cls("NSBundle"), "mainBundle");
    if bundle == 0 { return false; }
    return macos::get(bundle, "bundleIdentifier") != 0;
}

fn init_notifications() {
    if g_un_loaded { return; }
    g_un_loaded = true;
    if !macos::load_appkit() { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    // UNUserNotificationCenter throws an ObjC exception when executed outside a .app bundle.
    if !has_macos_bundle_id() { return; }
    let un_fw = ffi::dlopen("/System/Library/Frameworks/UserNotifications.framework/UserNotifications");
    if un_fw == 0 { return; }
    let _ = ffi::dlopen("/System/Library/Frameworks/Intents.framework/Intents");
    let cls_center = macos::cls("UNUserNotificationCenter");
    if cls_center == 0 { return; }
    let center = macos::get(cls_center, "currentNotificationCenter");
    if center == 0 { return; }
    // Register foreground presentation delegate so Settings -> Test notification shows native banner too.
    let libobjc = ffi::dlopen("/usr/lib/libobjc.A.dylib");
    if libobjc != 0 && g_un_delegate == 0 {
        let f_alloc = ffi::dlsym(libobjc, "objc_allocateClassPair");
        let f_add = ffi::dlsym(libobjc, "class_addMethod");
        let f_reg = ffi::dlsym(libobjc, "objc_registerClassPair");
        let ns_obj = macos::cls("NSObject");
        if f_alloc != 0 && f_add != 0 && f_reg != 0 && ns_obj != 0 {
            var dcls = macos::cls("KChatUNDelegate");
            if dcls == 0 {
                let cname = "KChatUNDelegate\0";
                dcls = objc_alloc_cls(f_alloc, ns_obj, ffi::slice_ptr(cname), 0);
                if dcls != 0 {
                    let sig = "v@:@@@\0";
                    let sel = macos::selector("userNotificationCenter:willPresentNotification:withCompletionHandler:");
                    let _ = objc_add_method(f_add, dcls, sel, c_fn_ptr(un_will_present), ffi::slice_ptr(sig));
                    objc_reg_cls(f_reg, dcls);
                }
            }
            if dcls != 0 {
                g_un_delegate = macos::get(macos::get(dcls, "alloc"), "init");
                if g_un_delegate != 0 {
                    macos::notify1(macos::system.msg, center, macos::selector("setDelegate:"), g_un_delegate);
                }
            }
        }
    }
    let blk = un_make_auth_block();
    if blk != 0 {
        // UNAuthorizationOptionBadge (1) | Sound (2) | Alert (4) = 7
        let _ = macos::pair(center, "requestAuthorizationWithOptions:completionHandler:", 7, blk);
    }
    g_un_ready = true;
}

fn post_notification_applescript(title: const u8[:], subtitle: const u8[:], body: const u8[:]) -> bool {
    var e_body: u8[>..] = [];
    var e_title: u8[>..] = [];
    var e_sub: u8[>..] = [];
    escape_applescript(if body.len > 0 { body } else { "New message" }, e_body);
    escape_applescript(if title.len > 0 { title } else { "KChat" }, e_title);
    escape_applescript(subtitle, e_sub);
    var script: u8[>..] = [];
    script.append("display notification \"");
    script.append(e_body[..]);
    script.append("\" with title \"");
    script.append(e_title[..]);
    script.append("\"");
    if e_sub.len > 0 {
        script.append(" subtitle \"");
        script.append(e_sub[..]);
        script.append("\"");
    }
    let arr = macos::get(macos::get(macos::cls("NSMutableArray"), "alloc"), "init");
    if arr == 0 { return false; }
    let _ = macos::call(arr, "addObject:", macos::string("-e"));
    let _ = macos::call(arr, "addObject:", macos::string(script[..]));
    let task = macos::get(macos::get(macos::cls("NSTask"), "alloc"), "init");
    if task == 0 { return false; }
    macos::notify1(macos::system.msg, task, macos::selector("setLaunchPath:"), macos::string("/usr/bin/osascript"));
    macos::notify1(macos::system.msg, task, macos::selector("setArguments:"), arr);
    let _ = macos::get(task, "launch");
    return true;
}

// Posts a native macOS Communication Notification (UNUserNotificationCenter + INSendMessageIntent)
// displaying the sender's circular avatar on the left with KChat's app icon badged in the corner.
// Falls back cleanly to AppleScript when executed unbundled (no CFBundleIdentifier).
fn post_notification(title: const u8[:], subtitle: const u8[:], body: const u8[:],
                     sender_id: const u8[:] = "", sender_name: const u8[:] = "",
                     conv_id: const u8[:] = "", channel: i32 = 0,
                     avatar_png: const u8[:] = "") -> bool {
    if !macos::load_appkit() { return false; }
    if !g_un_loaded { init_notifications(); }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);

    if !g_un_ready {
        return post_notification_applescript(title, subtitle, body);
    }

    let cls_center = macos::cls("UNUserNotificationCenter");
    let cls_content = macos::cls("UNMutableNotificationContent");
    let cls_req = macos::cls("UNNotificationRequest");
    if cls_center == 0 || cls_content == 0 || cls_req == 0 {
        return post_notification_applescript(title, subtitle, body);
    }
    let center = macos::get(cls_center, "currentNotificationCenter");
    let content = macos::get(macos::get(cls_content, "alloc"), "init");
    if center == 0 || content == 0 {
        return post_notification_applescript(title, subtitle, body);
    }

    let eff_title = if title.len > 0 { title } else { "KChat" };
    let eff_body = if body.len > 0 { body } else { "New message" };
    macos::notify1(macos::system.msg, content, macos::selector("setTitle:"), macos::string(eff_title));
    if subtitle.len > 0 {
        macos::notify1(macos::system.msg, content, macos::selector("setSubtitle:"), macos::string(subtitle));
    }
    macos::notify1(macos::system.msg, content, macos::selector("setBody:"), macos::string(eff_body));
    let thread_id = if conv_id.len > 0 { conv_id } else if sender_id.len > 0 { sender_id } else { "kchat-general" };
    macos::notify1(macos::system.msg, content, macos::selector("setThreadIdentifier:"), macos::string(thread_id));

    var final_content = content;
    let cls_img = macos::cls("INImage");
    let cls_handle = macos::cls("INPersonHandle");
    let cls_person = macos::cls("INPerson");
    let cls_intent = macos::cls("INSendMessageIntent");
    let cls_inter = macos::cls("INInteraction");
    if avatar_png.len > 8 && cls_img != 0 && cls_handle != 0 && cls_person != 0 && cls_intent != 0 {
        let ns_data = macos::data(avatar_png);
        let in_img = if ns_data != 0 { macos::call(cls_img, "imageWithImageData:", ns_data) } else { 0 };
        let eff_sid = if sender_id.len > 0 { sender_id } else { thread_id };
        let eff_sname = if sender_name.len > 0 { sender_name } else { eff_title };
        let h_alloc = macos::get(cls_handle, "alloc");
        let handle = if h_alloc != 0 {
            macos::pair(h_alloc, "initWithValue:type:", macos::string(eff_sid), 0)
        } else { 0 };
        let p_alloc = macos::get(cls_person, "alloc");
        let sender = if p_alloc != 0 && handle != 0 {
            objc_msg_7(macos::system.msg, p_alloc,
                macos::selector("initWithPersonHandle:nameComponents:displayName:image:contactIdentifier:customIdentifier:isMe:"),
                handle, 0, macos::string(eff_sname), in_img, 0, macos::string(eff_sid), 0)
        } else { 0 };
        var grp_speak: u64 = 0;
        if channel == 2 {
            let cls_sp = macos::cls("INSpeakableString");
            if cls_sp != 0 {
                let sp_alloc = macos::get(cls_sp, "alloc");
                if sp_alloc != 0 {
                    grp_speak = macos::call(sp_alloc, "initWithSpokenPhrase:", macos::string(eff_title));
                }
            }
        }
        let i_alloc = macos::get(cls_intent, "alloc");
        let intent = if i_alloc != 0 && sender != 0 {
            objc_msg_8(macos::system.msg, i_alloc,
                macos::selector("initWithRecipients:outgoingMessageType:content:speakableGroupName:conversationIdentifier:serviceName:sender:attachments:"),
                0, 1, macos::string(eff_body), grp_speak, macos::string(thread_id), macos::string("KChat"), sender, 0)
        } else { 0 };
        if intent != 0 {
            if cls_inter != 0 {
                let ia = macos::get(cls_inter, "alloc");
                let inter = if ia != 0 { macos::pair(ia, "initWithIntent:response:", intent, 0) } else { 0 };
                if inter != 0 {
                    // INInteractionDirectionIncoming = 2
                    macos::notify1(macos::system.msg, inter, macos::selector("setDirection:"), 2);
                    let _ = macos::call(inter, "donateInteractionWithCompletion:", 0);
                }
            }
            var err_slot: u8[8] = [0; 8];
            let err_ptr = ffi::slice_ptr(err_slot[..]);
            let updated = macos::pair(content, "contentByUpdatingWithProvider:error:", intent, err_ptr);
            if updated != 0 && ffi::load_u64(err_ptr) == 0 {
                final_content = updated;
            }
        }
    }

    g_un_seq += 1;
    let req_id: u8[>..] = str("kchat-msg-", g_un_seq);
    let req = objc_msg_3(macos::system.msg, cls_req,
        macos::selector("requestWithIdentifier:content:trigger:"),
        macos::string(req_id[..]), final_content, 0);
    if req == 0 { return false; }
    let _ = macos::pair(center, "addNotificationRequest:withCompletionHandler:", req, 0);
    return true;
}

fn reveal_in_finder(path: const u8[:]) -> bool {
    if path.len == 0 { return false; }
    if macos::load_appkit() {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        let ws = macos::get(macos::cls("NSWorkspace"), "sharedWorkspace");
        if ws == 0 { return false; }
        return macos::pair(ws, "selectFile:inFileViewerRootedAtPath:", macos::string(path), macos::string("")) != 0;
    }
    if is_windows_host() {
        let sh = ffi::dlopen("shell32.dll");
        if sh == 0 { return false; }
        defer ffi::dlclose(sh);
        let p_exec = ffi::dlsym(sh, "ShellExecuteW");
        if p_exec == 0 { return false; }
        var op_w: u8[>..] = [];
        utf8_to_utf16("open", op_w, false);
        var path_w: u8[>..] = [];
        utf8_to_utf16(path, path_w, true);
        return win_shell_exec_w(p_exec, 0, ffi::slice_ptr(op_w[..]), ffi::slice_ptr(path_w[..]), 0, 0, 1) > 32;
    }
    var uri: u8[>..] = [];
    if !file_uri(path, uri) { return false; }
    return sdl_open_url(ffi::slice_ptr(uri[..]));
}

// Native folder picker for opening project workspaces in Work page.
fn pick_open_directory(path_out: u8[>..]&) -> bool {
    path_out.clear();
    if macos::load_appkit() {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        let panel = macos::get(macos::cls("NSOpenPanel"), "openPanel");
        if panel == 0 { return false; }
        macos::notify1(macos::system.msg, panel, macos::selector("setCanChooseFiles:"), 0);
        macos::notify1(macos::system.msg, panel, macos::selector("setCanChooseDirectories:"), 1);
        macos::notify1(macos::system.msg, panel, macos::selector("setAllowsMultipleSelection:"), 0);
        if macos::get(panel, "runModal") != 1 { return false; }
        let url = macos::get(panel, "URL");
        if url == 0 { return false; }
        let path = macos::get(url, "path");
        if path != 0 && ffi::cstr(macos::get(path, "UTF8String"), path_out) && path_out.len > 0 {
            return true;
        }
    }
    return false;
}

// A NUL separates full paths. Platform filenames cannot contain this byte.
fn pick_open_files(images_only: bool, path_out: u8[>..]&, wallet: bool = false) -> bool {
    path_out.clear();
    if macos::load_appkit() {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        let panel = macos::get(macos::cls("NSOpenPanel"), "openPanel");
        if panel == 0 { return false; }
        macos::notify1(macos::system.msg, panel, macos::selector("setCanChooseFiles:"), 1);
        macos::notify1(macos::system.msg, panel, macos::selector("setCanChooseDirectories:"), 0);
        macos::notify1(macos::system.msg, panel, macos::selector("setAllowsMultipleSelection:"), if images_only || wallet { 0 } else { 1 });
        if macos::get(panel, "runModal") != 1 { return false; }
        let urls = macos::get(panel, "URLs");
        if urls == 0 { return false; }
        let count = macos::get(urls, "count") as! i64;
        for i in count {
            let url = macos::call(urls, "objectAtIndex:", i as u64);
            let path = macos::get(url, "path");
            var item: u8[>..] = [];
            if path != 0 && ffi::cstr(macos::get(path, "UTF8String"), item) && item.len > 0 {
                if path_out.len > 0 { path_out.push(0); }
                path_out.append(item[..]);
            }
        }
        return path_out.len > 0;
    }
    if is_windows_host() {
        let cd = ffi::dlopen("comdlg32.dll");
        if cd == 0 { return false; }
        defer ffi::dlclose(cd);
        let p_open = ffi::dlsym(cd, "GetOpenFileNameW");
        if p_open == 0 { return false; }
        var owner: u64 = 0;
        let usr32 = ffi::dlopen("user32.dll");
        if usr32 != 0 {
            let p_fg = ffi::dlsym(usr32, "GetForegroundWindow");
            if p_fg != 0 { owner = win_call0(p_fg); }
            ffi::dlclose(usr32);
        }
        // Double-NUL terminated UTF-16 filter pairs
        var flt: u8[>..] = [];
        if wallet {
            push_utf16_ascii(flt, "KChat Wallet (*.kcb)");
            push_utf16_ascii(flt, "*.kcb");
        } else if images_only {
            push_utf16_ascii(flt, "Images (*.png;*.jpg;*.jpeg)");
            push_utf16_ascii(flt, "*.png;*.jpg;*.jpeg");
            push_utf16_ascii(flt, "All Files (*.*)");
            push_utf16_ascii(flt, "*.*");
        } else {
            push_utf16_ascii(flt, "All Files (*.*)");
            push_utf16_ascii(flt, "*.*");
            push_utf16_ascii(flt, "Images (*.png;*.jpg;*.jpeg)");
            push_utf16_ascii(flt, "*.png;*.jpg;*.jpeg");
        }
        push_u16_le(flt, 0);

        let file_wchars: i64 = 32768;
        let file_buf = ffi::alloc(file_wchars * 2);
        if file_buf == 0 { return false; }
        defer ffi::free(file_buf);
        for off in (file_wchars / 4) { ffi::store_u64(file_buf + (off * 8) as u64, 0); }

        // Win64 OPENFILENAMEW (sizeof == 152, offsets verified against Windows SDK commdlg.h)
        let ofn = ffi::alloc(152);
        if ofn == 0 { return false; }
        defer ffi::free(ofn);
        for off in 19 { ffi::store_u64(ofn + (off * 8) as u64, 0); }
        ffi::store_u32(ofn, 152);
        ffi::store_u64(ofn + 8, owner);
        ffi::store_u64(ofn + 24, ffi::slice_ptr(flt[..]));
        ffi::store_u32(ofn + 44, 1);
        ffi::store_u64(ofn + 48, file_buf);
        ffi::store_u32(ofn + 56, file_wchars as! u32);
        // OFN_FILEMUSTEXIST (0x1000) | OFN_PATHMUSTEXIST (0x0800) | OFN_NOCHANGEDIR (0x0008) | OFN_HIDEREADONLY (0x0004)
        // Explorer-style multi-select returns directory, names and a double terminator.
        ffi::store_u32(ofn + 96, if images_only || wallet { 0x0000180c } else { 0x00081a0c });

        if win_call1_ptr_i32(p_open, ofn) == 0 { return false; }
        var first: u8[>..] = [];
        if !utf16_to_utf8(file_buf, file_wchars, first) || first.len == 0 { return false; }
        var at: i64 = 0;
        while at < file_wchars {
            let ptr = file_buf + (at * 2) as u64;
            at += 1;
            if ffi::load_u8(ptr) != 0 || ffi::load_u8(ptr + 1) != 0 { continue; }
            if at >= file_wchars { break; }
            let start = file_buf + (at * 2) as u64;
            if ffi::load_u8(start) == 0 && ffi::load_u8(start + 1) == 0 { break; }
            var name: u8[>..] = [];
            if !utf16_to_utf8(start, file_wchars - at, name) || name.len == 0 { return false; }
            if path_out.len > 0 { path_out.push(0); }
            path_out.append(first[..]);
            if !ends_with(first[..],"\\") { path_out.push('\\'); }
            path_out.append(name[..]);
        }
        if path_out.len == 0 { path_out.append(first[..]); }
        return true;
    }
    return false;
}

fn read_clipboard_image(out: u8[>..]&) -> bool {
    out.clear();
    if !is_windows_host() { return false; }
    let usr32 = ffi::dlopen("user32.dll");
    let k32 = ffi::dlopen("kernel32.dll");
    if usr32 == 0 || k32 == 0 {
        if usr32 != 0 { ffi::dlclose(usr32); }
        if k32 != 0 { ffi::dlclose(k32); }
        return false;
    }
    defer { ffi::dlclose(usr32); ffi::dlclose(k32); };
    let p_reg = ffi::dlsym(usr32, "RegisterClipboardFormatW");
    let p_open = ffi::dlsym(usr32, "OpenClipboard");
    let p_close = ffi::dlsym(usr32, "CloseClipboard");
    let p_get = ffi::dlsym(usr32, "GetClipboardData");
    let p_lock = ffi::dlsym(k32, "GlobalLock");
    let p_unlock = ffi::dlsym(k32, "GlobalUnlock");
    let p_size = ffi::dlsym(k32, "GlobalSize");
    if p_reg == 0 || p_open == 0 || p_close == 0 || p_get == 0 || p_lock == 0 || p_unlock == 0 || p_size == 0 {
        return false;
    }
    var fmt_png_w: u8[>..] = [];
    utf8_to_utf16("PNG", fmt_png_w, false);
    var fmt_jpg_w: u8[>..] = [];
    utf8_to_utf16("JFIF", fmt_jpg_w, false);
    let fmt_png = win_call1_ptr_i32(p_reg, ffi::slice_ptr(fmt_png_w[..])) as u32;
    let fmt_jpg = win_call1_ptr_i32(p_reg, ffi::slice_ptr(fmt_jpg_w[..])) as u32;
    if win_call1_ptr_i32(p_open, 0) == 0 { return false; }
    defer { let _ = win_call0(p_close); };
    var hmem: u64 = 0;
    if fmt_png != 0 { hmem = win_call1(p_get, fmt_png); }
    if hmem == 0 && fmt_jpg != 0 { hmem = win_call1(p_get, fmt_jpg); }
    if hmem == 0 { return false; }
    let sz = win_call1(p_size, hmem) as i64;
    if sz <= 8 || sz > 52428800 { return false; }
    let ptr = win_call1(p_lock, hmem);
    if ptr == 0 { return false; }
    let ok = ffi::bytes(ptr, sz, out);
    let _ = win_call1(p_unlock, hmem);
    return ok && out.len > 8 && (starts_with(out[..], "\x89PNG\r\n\x1a\n") || starts_with(out[..], "\xff\xd8\xff"));
}

// SDL takes integer window points, while caret layout uses fractional pixels.
// Validate after scaling so even an unrepresentable result fails closed.
fn ime_extent(points: i32) -> i32
    ensures positive: result >= 1
    ensures keep_size: points < 1 || result == points
    ensures hairline: points > 0 || result == 1
{
    return if points > 0 { points } else { 1 };
}

fn candidate_rect(caret: kgpui::Rect, sx: f32, sy: f32, out: i32[4]&) -> bool {
    if !(sx > 0 && sy > 0 && caret.w >= 0 && caret.h > 0) { return false; }
    let points = [caret.x * sx, caret.y * sy, caret.w * sx, caret.h * sy];
    for i in 4 {
        let v = points[i];
        if !(v >= -2147483648.0 && v < 2147483648.0) { return false; }
        let value = v as! i32;
        out[i] = if i < 2 { value } else { ime_extent(value) };
    }
    return true;
}

// kgpui's Cocoa input bridge looks up SDL symbols with Darwin's RTLD_DEFAULT.
// Only open it for an interactive macOS window. Other hosts use SDL text input.
fn use_macos_ime(offscreen: bool, macos_host: bool) -> bool
    ensures native_input_only: !result || (macos_host && !offscreen)
    ensures interactive_mac_input: !macos_host || offscreen || result
{
    return macos_host && !offscreen;
}

fn needs_startup_maximize(w: i32, h: i32, usable_w: i32, usable_h: i32) -> bool
    ensures valid_dimensions: !result || (w > 0 && h > 0 && usable_w > 0 && usable_h > 0)
    ensures preserve_fitting_window: !result || w > usable_w || h > usable_h
    ensures fit_oversized_window: w <= 0 || h <= 0 || usable_w <= 0 || usable_h <= 0 || (w <= usable_w && h <= usable_h) || result
{
    return w > 0 && h > 0 && usable_w > 0 && usable_h > 0 && (w > usable_w || h > usable_h);
}

// Compare SDL window coordinates on the selected monitor, excluding the taskbar.
fn fit_windows_startup(handle: u64) {
    let display = sdl_window_display(handle);
    if display == 0 { return; }
    let rect = ffi::alloc(16);
    if rect == 0 { return; }
    defer ffi::free(rect);
    if !sdl_work_area(display, rect) { return; }
    let usable_w = ffi::load_i32(rect + 8);
    let usable_h = ffi::load_i32(rect + 12);
    if !sdl_frame_size(handle, rect, rect + 4) { return; }
    if needs_startup_maximize(ffi::load_i32(rect), ffi::load_i32(rect + 4), usable_w, usable_h) {
        sdl_maximize_window(handle);
    }
}

fn install(handle: u64) -> u64 {
    if handle == 0 { return 0; }
    g_sdl_window = handle;
    if is_windows_host() {
        let _ = sdl_set_window_bordered(handle, false);
        let _ = hit_test(handle, c_fn_ptr(frame_hit), 0);
        fit_windows_startup(handle);
        return handle;
    }
    if !macos::load_appkit() { return 0; }
    let window = sdl::cocoa_window();
    if window == 0 || !hit_test(handle,c_fn_ptr(frame_hit),0) { return 0; }
    pointer_window = window;
    pointer_window_id = sdl_window_id(handle);
    let flags = macos::get(window,"styleMask");
    macos::notify1(macos::system.msg,window,macos::selector("setStyleMask:"),flags | FULL_CONTENT);
    macos::notify1(macos::system.msg,window,macos::selector("setTitleVisibility:"),1);
    macos::notify1(macos::system.msg,window,macos::selector("setTitlebarAppearsTransparent:"),1);
    // Flush NSThemeFrame's titlebar layout BEFORE positioning buttons so first displayIfNeeded does not reset them.
    macos::notify0(macos::system.msg,window,macos::selector("layoutIfNeeded"));
    position_buttons(window);
    return window;
}

const WINDOW_ACTION_MINIMIZE: i64 = 6200;
const WINDOW_ACTION_MAXIMIZE: i64 = 6201;
const WINDOW_ACTION_CLOSE:    i64 = 6202;

fn request_close_to_background() {
    g_bg_hide_requested = true;
    push_wake_event();
}

fn native_window_action(action: i64) -> bool {
    if !is_windows_host() || g_sdl_window == 0 { return false; }
    if action == WINDOW_ACTION_MINIMIZE {
        sdl_minimize_window(g_sdl_window);
        return true;
    }
    if action == WINDOW_ACTION_MAXIMIZE {
        let flags = sdl_get_window_flags(g_sdl_window);
        if (flags & 0x40) != 0 { sdl_restore_window(g_sdl_window); }
        else { sdl_maximize_window(g_sdl_window); }
        return true;
    }
    if action == WINDOW_ACTION_CLOSE {
        request_close_to_background();
        return true;
    }
    return false;
}

fn tray_pip(x: f32, y: f32, px: const f32[:], py: const f32[:]) -> bool
    requires same_len: px.len == py.len && px.len >= 3
{
    var inside = false;
    let n = px.len;
    var j = n - 1;
    for i in n {
        let yi = py[i];
        let yj = py[j];
        if (yi > y) != (yj > y) {
            let x_int = (px[j] - px[i]) * (y - yi) / (yj - yi) + px[i];
            if x < x_int { inside = !inside; }
        }
        j = i;
    }
    return inside;
}

fn tray_alpha_from_cov(cov: i64) -> i64
    requires valid_cov: cov >= 0 && cov <= 16
    ensures in_byte_range: result >= 0 && result <= 255
{
    let a = (cov * 255 + 8) / 16;
    return if a > 255 { 255 } else { a };
}

// Five-row, three-column bitmap glyphs keep the status icon independent of
// platform font availability. The tray icon remains legible at 16, 22 and 32
// logical pixels on macOS, Windows and Linux.
fn tray_badge_glyph(digit: u8, row: i32) -> u8
    requires valid_digit: digit <= 9
    requires valid_row: row >= 0 && row < 5
{
    let glyphs: u8[50] = [
        7,5,5,5,7, 2,6,2,2,7, 7,1,7,4,7, 7,1,7,1,7,
        5,5,7,1,1, 7,4,7,1,7, 7,4,7,5,7, 7,1,1,1,1,
        7,5,7,5,7, 7,5,7,1,7
    ];
    return glyphs[(digit as i32) * 5 + row];
}

fn tray_badge_char(ch: u8, row: i32) -> u8 {
    if ch >= 48 && ch <= 57 { return tray_badge_glyph(ch - 48, row); }
    if ch == 43 { return if row == 2 { 7 } else if row == 1 || row == 3 { 2 } else { 0 }; }
    return 0;
}

fn render_tray_badge(base: const u8[:], side: i64, count: i64, out: u8[>..]&)
    requires distinct(out, base)
    requires valid_side: side >= 16 && side <= 128
    requires valid_base: base.len == side * side * 4
    ensures same_len: out.len == base.len
{
    out.resize(base.len, 0);
    for i in base.len { out[i] = base[i]; }
    if count <= 0 { return; }

    var label: u8[>..] = [];
    badge_label(count, label);
    let scale: i64 = if side >= 32 { 2 } else { 1 };
    let glyph_w: i64 = 3 * scale;
    let gap: i64 = scale;
    let text_w: i64 = label.len * glyph_w + (label.len - 1) * gap;
    let inset: i64 = 2 * scale;
    let badge_h: i64 = 5 * scale + inset * 2;
    let badge_w = if text_w + inset * 2 < badge_h { badge_h } else { text_w + inset * 2 };
    let bx = side - badge_w - 1;
    let by: i64 = 1;
    let radius = badge_h / 2;
    for y in badge_h {
        for x in badge_w {
            let dx = if x < radius { radius - x - 1 } else if x >= badge_w - radius { x - (badge_w - radius) } else { 0 };
            let dy = y - radius;
            if dx * dx + dy * dy > radius * radius { continue; }
            let off = ((by + y) * side + bx + x) * 4;
            out[off] = 0xe5; out[off + 1] = 0x39; out[off + 2] = 0x35; out[off + 3] = 0xff;
        }
    }
    let tx: i64 = bx + (badge_w - text_w) / 2;
    let ty: i64 = by + (badge_h - 5 * scale) / 2;
    for ci in label.len {
        for row in 5 {
            let bits = tray_badge_char(label[ci], row as! i32);
            for col in 3 {
                if (bits & (1 << (2 - col))) == 0 { continue; }
                for sy in scale {
                    for sx in scale {
                        let px = tx + ci * (glyph_w + gap) + col * scale + sx;
                        let py = ty + row * scale + sy;
                        if px >= 0 && px < side && py >= 0 && py < side {
                            let off = (py * side + px) * 4;
                            out[off] = 0xff; out[off + 1] = 0xff; out[off + 2] = 0xff; out[off + 3] = 0xff;
                        }
                    }
                }
            }
        }
    }
}

fn update_tray_badge(count: i64) {
    if g_tray_handle == 0 || count == g_tray_badge_count { return; }
    var tip: u8[>..] = [];
    tip.append("KChat");
    if count > 0 { format(tip, " · ", count); }
    tip.push(0);
    sdl_set_tray_tooltip(g_tray_handle, ffi::slice_ptr(tip[..]));
    if g_status_button != 0 {
        // Keep the template image adaptive to the menu bar appearance.
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        var label: u8[>..] = [];
        badge_label(count, label);
        macos::notify1(macos::system.msg, g_status_button, macos::selector("setImagePosition:"), if count > 0 { 2 } else { 1 });
        macos::notify1(macos::system.msg, g_status_button, macos::selector("setTitle:"), macos::string(label[..]));
    } else if g_tray_icon_side > 0 {
        render_tray_badge(g_tray_icon_rgba[..], g_tray_icon_side, count, g_tray_render_rgba);
        let surf = sdl_create_surface_from(g_tray_icon_side as i32, g_tray_icon_side as i32, SDL_PIXELFORMAT_RGBA32,
                                           ffi::slice_ptr(g_tray_render_rgba[..]), (g_tray_icon_side * 4) as i32);
        if surf == 0 { return; }
        sdl_set_tray_icon(g_tray_handle, surf);
        sdl_destroy_surface(surf);
    }
    g_tray_badge_count = count;
}

// Rasterize KChat's official "K" mark (assets/kchat-flat.svg) as a colorless monochrome
// macOS menu bar template icon (RGB=0, anti-aliased alpha, transparent background, ~14pt optical height in 22pt).
fn render_macos_tray_k_template(out: u8[>..]&, side: i64)
    requires valid_side: side >= 16 && side <= 128
{
    let p1x: f32[13] = [33.8, 33.8, 47.0, 52.2, 38.0, 57.4, 85.8, 57.3, 34.0, 34.0, 17.6, 14.2, 14.2];
    let p1y: f32[13] = [14.6, 46.7, 35.8, 41.3, 54.0, 54.0, 86.4, 86.4, 61.2, 72.5, 86.8, 86.8, 34.0];
    let p2x: f32[6]  = [42.2, 48.4, 62.2, 56.7, 38.1, 41.4];
    let p2y: f32[6]  = [12.8, 12.8, 31.1, 36.3, 16.9, 13.4];
    let p3x: f32[5]  = [55.3, 65.1, 72.9, 66.5, 55.3];
    let p3y: f32[5]  = [12.8, 12.8, 22.8, 27.9, 13.5];
    let p4x: f32[3]  = [71.8, 84.1, 76.5];
    let p4y: f32[3]  = [12.8, 12.8, 18.9];

    out.clear();
    out.resize(side * side * 4, 0);
    let half: f32 = side * 0.5;
    let scale: f32 = 74.0 / (side * 13.8 / 22.0);
    for y in side {
        for x in side {
            var cov: i64 = 0;
            for sy in 4 {
                let v: f32 = 49.8 + ((y + (sy + 0.5) * 0.25) - half) * scale;
                for sx in 4 {
                    let u: f32 = 50.0 + ((x + (sx + 0.5) * 0.25) - half) * scale;
                    if tray_pip(u, v, p1x[..], p1y[..]) || tray_pip(u, v, p2x[..], p2y[..]) ||
                       tray_pip(u, v, p3x[..], p3y[..]) || tray_pip(u, v, p4x[..], p4y[..]) {
                        cov += 1;
                    }
                }
            }
            if cov > 0 {
                out[(y * side + x) * 4 + 3] = tray_alpha_from_cov(cov) as! u8;
            }
        }
    }
}

// Intercepts window close button so KChat hides to background instead of quitting,
// and installs a native 3-OS system tray icon (macOS Menu Bar / Windows Tray / Linux StatusNotifier).
fn install_background_tray(logo_rgba: const u8[:], lw: i64, lh: i64, zh: bool) {
    var h_name: u8[>..] = []; h_name.append("SDL_QUIT_ON_LAST_WINDOW_CLOSE"); h_name.push(0);
    var h_val: u8[>..] = []; h_val.append("0"); h_val.push(0);
    let _ = sdl_set_hint(ffi::slice_ptr(h_name[..]), ffi::slice_ptr(h_val[..]));
    if macos::load_appkit() {
        // macOS RTLD_DEFAULT is (void*)-2; resolves statically-linked SDL_PushEvent without breaking headless libtcc.
        g_sdl_push_event_fn = ffi::dlsym(0xfffffffffffffffe, "SDL_PushEvent");
    }
    install_event_filter();

    if g_tray_handle != 0 { return; }
    let is_macos = macos::load_appkit();
    var surf: u64 = 0;
    if is_macos {
        // Apple HIG: monochrome black+alpha "K" template icon at 44x44 (@2x of 22pt menu bar).
        let side: i64 = 44;
        g_tray_icon_side = side;
        render_macos_tray_k_template(g_tray_icon_rgba, side);
        surf = sdl_create_surface_from(44, 44, SDL_PIXELFORMAT_RGBA32, ffi::slice_ptr(g_tray_icon_rgba[..]), 44 * 4);
    } else if lw > 0 && lh > 0 && logo_rgba.len == lw * lh * 4 {
        // Windows / Linux system trays expect full-color app icons.
        let side: i64 = 32;
        g_tray_icon_side = side;
        g_tray_icon_rgba.resize(side * side * 4, 0);
        for y in side {
            let sy = (2 * y + 1) * lh / (2 * side);
            for x in side {
                let sx = (2 * x + 1) * lw / (2 * side);
                let si = (sy * lw + sx) * 4;
                let di = (y * side + x) * 4;
                g_tray_icon_rgba[di]     = logo_rgba[si];
                g_tray_icon_rgba[di + 1] = logo_rgba[si + 1];
                g_tray_icon_rgba[di + 2] = logo_rgba[si + 2];
                g_tray_icon_rgba[di + 3] = logo_rgba[si + 3];
            }
        }
        surf = sdl_create_surface_from(32, 32, SDL_PIXELFORMAT_RGBA32, ffi::slice_ptr(g_tray_icon_rgba[..]), 32 * 4);
    }
    var tip: u8[>..] = []; tip.append("KChat"); tip.push(0);
    g_tray_handle = sdl_create_tray(surf, ffi::slice_ptr(tip[..]));
    if surf != 0 { sdl_destroy_surface(surf); }
    if g_tray_handle == 0 { return; }
    g_tray_badge_count = -1;
    if is_macos {
        // Mark NSStatusItem's NSImage as template so macOS auto-adapts to Light/Dark menu bars.
        // shortcut: reads SDL_Tray.statusItem at offset 8 guarded by isKindOfClass:NSStatusItem; switch to public API if SDL3 adds SDL_SetTrayIconTemplate.
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        let status_item = ffi::load_u64(g_tray_handle + 8);
        let cls_si = macos::cls("NSStatusItem");
        if status_item != 0 && cls_si != 0 && macos::call(status_item, "isKindOfClass:", cls_si) != 0 {
            let btn = macos::get(status_item, "button");
            g_status_button = btn;
            let img = if btn != 0 { macos::get(btn, "image") } else { 0 };
            if img != 0 {
                macos::notify1(macos::system.msg, img, macos::selector("setTemplate:"), 1);
            }
        }
    }
    let menu = sdl_create_tray_menu(g_tray_handle);
    if menu == 0 { return; }

    var lbl_show: u8[>..] = []; lbl_show.append(if zh { "显示 KChat" } else { "Show KChat" }); lbl_show.push(0);
    var lbl_shot: u8[>..] = []; lbl_shot.append(if zh { "截图 (⌃⇧⌘A)" } else { "Screenshot (⌃⇧⌘A)" }); lbl_shot.push(0);
    var lbl_quit: u8[>..] = []; lbl_quit.append(if zh { "退出 KChat" } else { "Quit KChat" }); lbl_quit.push(0);

    let e_show = sdl_insert_tray_entry(menu, -1, ffi::slice_ptr(lbl_show[..]), SDL_TRAYENTRY_BUTTON);
    if e_show != 0 { sdl_set_tray_cb(e_show, c_fn_ptr(tray_show_cb), 0); }
    let e_shot = sdl_insert_tray_entry(menu, -1, ffi::slice_ptr(lbl_shot[..]), SDL_TRAYENTRY_BUTTON);
    if e_shot != 0 { sdl_set_tray_cb(e_shot, c_fn_ptr(tray_shot_cb), 0); }
    let _ = sdl_insert_tray_entry(menu, -1, 0, 0); // Separator
    let e_quit = sdl_insert_tray_entry(menu, -1, ffi::slice_ptr(lbl_quit[..]), SDL_TRAYENTRY_BUTTON);
    if e_quit != 0 { sdl_set_tray_cb(e_quit, c_fn_ptr(tray_quit_cb), 0); }
}

fn install_event_filter() {
    let check = if pointer_window != 0 { sdl::symbol("SDL_IsMainThread") } else { 0 };
    sdl_set_event_filter(c_fn_ptr(close_event_filter), check);
}

fn destroy_background_tray() {
    sdl_set_event_filter(0, 0);
    if g_sdl_window != 0 { let _ = hit_test(g_sdl_window, 0, 0); }
    pointer_window = 0;
    pointer_window_id = 0;
    if g_tray_handle != 0 {
        sdl_destroy_tray(g_tray_handle);
        g_tray_handle = 0;
    }
    g_status_button = 0;
    g_tray_icon_rgba.clear();
    g_tray_render_rgba.clear();
    g_tray_icon_side = 0;
    g_tray_badge_count = -1;
}

fn take_hide_request() -> bool {
    if !g_bg_hide_requested { return false; }
    g_bg_hide_requested = false;
    return true;
}

fn take_tray_show() -> bool {
    if !g_tray_show_req { return false; }
    g_tray_show_req = false;
    return true;
}

fn take_tray_shot() -> bool {
    if !g_tray_shot_req { return false; }
    g_tray_shot_req = false;
    return true;
}

fn take_tray_quit() -> bool {
    if !g_tray_quit_req { return false; }
    g_tray_quit_req = false;
    return true;
}

// Edge-triggered reactivation gate: prevents asynchronous [NSApp hide:] from immediately
// bouncing a just-closed window back open while NSApp.isActive is still transitioning 1 -> 0.
fn bg_reactivate_step(saw_inactive: bool, is_active: bool) -> bool
    ensures (saw_inactive || !result) && (!is_active || !saw_inactive || result) && (is_active || !result)
{
    return saw_inactive && is_active;
}

fn hide_to_background(native_window: u64, sdl_window: u64) {
    g_saw_inactive_since_hide = false;
    g_tray_show_req = false;
    if macos::load_appkit() && native_window != 0 {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        let app = macos::get(macos::cls("NSApplication"), "sharedApplication");
        // Hide the app BEFORE ordering out the window so AppKit cleanly deactivates & sets isHidden=YES.
        if app != 0 { macos::notify1(macos::system.msg, app, macos::selector("hide:"), 0); }
        macos::notify1(macos::system.msg, native_window, macos::selector("orderOut:"), 0);
        if sdl_window != 0 { let _ = sdl_hide_window(sdl_window); }
        return;
    }
    if sdl_window != 0 { let _ = sdl_hide_window(sdl_window); }
}

fn show_from_background(native_window: u64, sdl_window: u64) {
    g_saw_inactive_since_hide = false;
    g_bg_hide_requested = false;
    if macos::load_appkit() && native_window != 0 {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        if sdl_window != 0 { let _ = sdl_show_window(sdl_window); }
        let app = macos::get(macos::cls("NSApplication"), "sharedApplication");
        if app != 0 {
            macos::notify1(macos::system.msg, app, macos::selector("unhide:"), 0);
            macos::notify0(macos::system.msg, app, macos::selector("activate"));
            macos::notify1(macos::system.msg, app, macos::selector("activateIgnoringOtherApps:"), 1);
        }
        macos::notify1(macos::system.msg, native_window, macos::selector("makeKeyAndOrderFront:"), 0);
        if sdl_window != 0 { let _ = sdl_raise_window(sdl_window); }
        position_buttons(native_window);
        return;
    }
    if sdl_window != 0 {
        let _ = sdl_show_window(sdl_window);
        let _ = sdl_raise_window(sdl_window);
    }
}

// On macOS, clicking the Dock icon or switching via Cmd+Tab reactivates NSApplication while hidden.
// Edge-triggered: must observe isActive == 0 (or isHidden == 1) after hide_to_background before reopening.
fn macos_app_reactivated() -> bool {
    if !macos::load_appkit() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let app = macos::get(macos::cls("NSApplication"), "sharedApplication");
    if app == 0 { return false; }
    let is_active = macos::get(app, "isActive") != 0;
    let is_hidden = macos::get(app, "isHidden") != 0;
    if !is_active || is_hidden {
        g_saw_inactive_since_hide = true;
        return false;
    }
    return bg_reactivate_step(g_saw_inactive_since_hide, is_active);
}
