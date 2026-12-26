// KChat Client Interface Layer: Native OS Screen Capture, Window Bounds Detection,
// Carbon Global Hotkey (WeChat-equivalent), Full-Screen Overlay Mode & Pin-to-Screen Window.

namespace screen_cap;

import std;
import os;
import src.interfaces.host_platform;
import ffi;
import kgpui;
import kgpui.macos;
import src.interfaces.media_io;
import src.interfaces.window_frame;

struct WinRect {
    x: f32 = 0.0,
    y: f32 = 0.0,
    w: f32 = 0.0,
    h: f32 = 0.0,
}

const CAP_OK:            i32 = 0;
const CAP_NO_PERMISSION: i32 = 1;
const CAP_FAILED:        i32 = 2;

fn classify_capture_outcome(has_perm: bool, captured: bool) -> i32
    ensures result >= CAP_OK && result <= CAP_FAILED &&
            (has_perm || result == CAP_NO_PERMISSION) &&
            (!has_perm || !captured || result == CAP_OK) &&
            (!has_perm || captured || result == CAP_FAILED)
{
    if !has_perm { return CAP_NO_PERMISSION; }
    if captured { return CAP_OK; }
    return CAP_FAILED;
}

struct WindowVisibility {
    hidden: bool = false,
    app_hidden: bool = false,
    sdl_flags: u64 = 0,
}

root struct CaptureResult {
    status:       i32         = 0,
    rgba:         u8[>..<]    = [],
    pixel_w:      i64         = 0,
    pixel_h:      i64         = 0,
    screen_x:     f64         = 0.0,
    screen_y:     f64         = 0.0,
    screen_w:     f64         = 0.0,
    screen_h:     f64         = 0.0,
    cocoa_x:      f64         = 0.0,
    cocoa_y:      f64         = 0.0,
    scale:        f32         = 1.0,
    windows:      WinRect[>..] = [],
    direct_png:   u8[>..]     = [],
    visibility:   WindowVisibility = WindowVisibility { .. },
    hid_window:   bool        = false,
}

struct SavedWindow {
    active:        bool            = false,
    is_macos:      bool            = false,
    native_window: u64             = 0,
    sdl_window:    u64             = 0,
    visibility:    WindowVisibility = WindowVisibility { .. },
    mac_frame:     macos::AXRect   = macos::AXRect { .. },
    mac_level:     i64             = 0,
    mac_style:     u64             = 0,
    mac_behavior:  u64             = 0,
    mac_alpha:     f64             = 1.0,
    reveal_pending: bool           = false,
    sdl_x:         i32             = 0,
    sdl_y:         i32             = 0,
    sdl_w:         i32             = 0,
    sdl_h:         i32             = 0,
}

struct EventTypeSpec {
    event_class: u32 = 0,
    event_kind:  u32 = 0,
}

struct EventHotKeyID {
    signature: u32 = 0,
    id:        u32 = 0,
}

// SDL3 window helpers (already linked via k-gfx)
const SDL_HIDDEN: u64 = 0x8;
const SDL_BORDERLESS: u64 = 0x10;
const SDL_ALWAYS_ON_TOP: u64 = 0x10000;
extern fn sdl_win_flags(w: u64) -> u64 = "SDL_GetWindowFlags";
extern fn sdl_get_win_pos(w: u64, x: u64, y: u64) -> bool = "SDL_GetWindowPosition";
extern fn sdl_set_win_pos(w: u64, x: i32, y: i32) -> bool = "SDL_SetWindowPosition";
extern fn sdl_get_win_size(w: u64, x: u64, y: u64) -> bool = "SDL_GetWindowSize";
extern fn sdl_set_win_size(w: u64, x: i32, y: i32) -> bool = "SDL_SetWindowSize";
extern fn sdl_set_win_bordered(w: u64, bordered: bool) -> bool = "SDL_SetWindowBordered";
extern fn sdl_set_win_top(w: u64, on_top: bool) -> bool = "SDL_SetWindowAlwaysOnTop";
extern fn sdl_hide_win(w: u64) -> bool = "SDL_HideWindow";
extern fn sdl_show_win(w: u64) -> bool = "SDL_ShowWindow";
extern fn sdl_raise_win(w: u64) -> bool = "SDL_RaiseWindow";
extern fn sdl_get_global_mouse(x: u64, y: u64) -> u32 = "SDL_GetGlobalMouseState";

// CoreGraphics / CoreFoundation / Carbon FFI pointers
extern ptr fn cg_preflight(fp: u64) -> u8;
extern ptr fn cg_main_display(fp: u64) -> u32;
extern ptr fn cg_display_bounds(fp: u64, did: u32) -> media_io::CGRect;
extern ptr fn cg_display_img(fp: u64, did: u32) -> u64;
extern ptr fn cg_win_list(fp: u64, opts: u32, rel: u32) -> u64;
extern ptr fn cg_rect_from_dict(fp: u64, dict: u64, out_rect: u64) -> u8;
extern ptr fn cf_arr_count(fp: u64, arr: u64) -> i64;
extern ptr fn cf_arr_val(fp: u64, arr: u64, idx: i64) -> u64;
extern ptr fn cf_dict_val(fp: u64, dict: u64, key: u64) -> u64;
extern ptr fn cf_num_val(fp: u64, num: u64, kind: i64, out: u64) -> u8;
extern ptr fn cf_str_c(fp: u64, alloc: u64, cstr: u64, enc: u32) -> u64;
extern ptr fn cf_rel(fp: u64, obj: u64);
extern ptr fn cg_img_dim(fp: u64, img: u64) -> u64;
extern ptr fn cg_cs_rgb(fp: u64) -> u64;
extern ptr fn cg_bmp_ctx(fp: u64, data: u64, w: u64, h: u64, bpc: u64, bpr: u64, cs: u64, info: u32) -> u64;
extern ptr fn cg_ctx_draw(fp: u64, ctx: u64, rect: media_io::CGRect, img: u64);
extern ptr fn cg_rel(fp: u64, obj: u64);

extern ptr fn objc_set_frame(fp: u64, obj: u64, sel: u64, rect: macos::AXRect, disp: u8);
extern ptr fn objc_init_panel(fp: u64, obj: u64, sel: u64, rect: macos::AXRect, style: u64, backing: u64, defer_flag: u8) -> u64;
extern ptr fn objc_init_frame(fp: u64, obj: u64, sel: u64, rect: macos::AXRect) -> u64;
extern ptr fn objc_set_level(fp: u64, obj: u64, sel: u64, lvl: i64);
extern ptr fn objc_set_alpha(fp: u64, obj: u64, sel: u64, alpha: f64);
extern ptr fn objc_get_i64(fp: u64, obj: u64, sel: u64) -> i64;
extern ptr fn objc_get_bool(fp: u64, obj: u64, sel: u64) -> u8;
extern ptr fn objc_data_bytes(fp: u64, cls: u64, sel: u64, bytes: u64, len: u64) -> u64;

extern ptr fn carb_app_target(fp: u64) -> u64;
extern ptr fn carb_install_handler(fp: u64, target: u64, handler: u64, num_types: u32, list: u64, user_data: u64, out_ref: u64) -> i32;
extern ptr fn carb_reg_hotkey(fp: u64, key_code: u32, mods: u32, hk_id: EventHotKeyID, target: u64, opts: u32, out_ref: u64) -> i32;
extern ptr fn carb_unreg_hotkey(fp: u64, ref: u64) -> i32;

// Windows GDI screen capture FFI pointers
extern ptr fn win_sys_metric(fp: u64, idx: i32) -> i32;
extern ptr fn win_get_dc(fp: u64, hwnd: u64) -> u64;
extern ptr fn win_rel_dc(fp: u64, hwnd: u64, hdc: u64) -> i32;
extern ptr fn win_create_dc(fp: u64, hdc: u64) -> u64;
extern ptr fn win_del_dc(fp: u64, hdc: u64) -> i32;
extern ptr fn win_create_bmp(fp: u64, hdc: u64, w: i32, h: i32) -> u64;
extern ptr fn win_sel_obj(fp: u64, hdc: u64, obj: u64) -> u64;
extern ptr fn win_del_obj(fp: u64, obj: u64) -> i32;
extern ptr fn win_bitblt(fp: u64, dst: u64, dx: i32, dy: i32, w: i32, h: i32, src: u64, sx: i32, sy: i32, rop: u32) -> i32;
extern ptr fn win_get_dibits(fp: u64, hdc: u64, hbmp: u64, start: u32, lines: u32, bits: u64, bmi: u64, usage: u32) -> i32;

var g_hotkey_triggered: bool = false;
var g_hotkey_installed: bool = false;
var g_hotkey_ref1: u64 = 0;
var g_hotkey_ref2: u64 = 0;
var g_carb_unreg: u64 = 0;
var g_pin_windows: u64[>..] = [];

// Capture and smoke checks only preflight. Request once, from the user's explicit action.
fn request_screen_access() -> bool {
    if !is_macos() { return false; }
    let cg = ffi::dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics");
    if cg == 0 { return false; }
    let pre = ffi::dlsym(cg, "CGPreflightScreenCaptureAccess");
    if pre != 0 && cg_preflight(pre) != 0 { return true; }
    let req = ffi::dlsym(cg, "CGRequestScreenCaptureAccess");
    return req != 0 && cg_preflight(req) != 0;
}

export raw "kchat_carbon_hotkey_cb" fn carbon_hotkey_cb(next: u64, event: u64, user_data: u64) -> i32 {
    let _ = next;
    let _ = event;
    let _ = user_data;
    g_hotkey_triggered = true;
    return 0;
}

fn is_macos() -> bool { return host_platform::is_macos(); }

fn is_windows() -> bool {
    var hos: u8[>..] = [];
    return host_os(hos) && hos[..] == "windows";
}

fn push_arg(argv: u8[>..]&, s: const u8[:]) {
    argv.append(s);
    argv.push(0);
}

fn run_argv(argv: const u8[:], timeout_ms: i64) -> i32 {
    // os::spawn requires a flat NUL-terminated argv list ending with an empty final argument (double NUL).
    var buf: u8[>..] = [];
    buf.append(argv);
    if buf.len == 0 || buf[buf.len - 1] != 0 { buf.push(0); }
    buf.push(0);
    let pid = spawn(buf[..], "", "", timeout_ms);
    if pid < 0 { return -1; }
    let rc = wait(pid as u64);
    child_close(pid as u64);
    return rc;
}

fn set_overlay_cursor(crosshair: bool) {
    if !is_macos() || !macos::load_appkit() { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let cls_cur = macos::cls("NSCursor");
    if cls_cur == 0 { return; }
    let cur = macos::get(cls_cur, if crosshair { "crosshairCursor" } else { "arrowCursor" });
    if cur != 0 { macos::notify0(macos::system.msg, cur, macos::selector("set")); }
}

fn current_mouse_in_capture(cap: const CaptureResult&, mx_out: f32&, my_out: f32&) -> bool {
    let bx = ffi::alloc(8);
    let by = ffi::alloc(8);
    if bx == 0 || by == 0 {
        if bx != 0 { ffi::free(bx); }
        if by != 0 { ffi::free(by); }
        return false;
    }
    defer { ffi::free(bx); ffi::free(by); };
    ffi::store_u32(bx, 0);
    ffi::store_u32(by, 0);
    let _ = sdl_get_global_mouse(bx, by);
    let gx = ffi::load_f32(bx) as f64;
    let gy = ffi::load_f32(by) as f64;
    let sc = if cap.scale > 0.0 { cap.scale as f64 } else { 1.0 };
    var px = (gx - cap.screen_x) * sc;
    var py = (gy - cap.screen_y) * sc;
    if px < 0.0 { px = 0.0; }
    if py < 0.0 { py = 0.0; }
    if cap.pixel_w > 0 && px >= cap.pixel_w { px = cap.pixel_w - 1; }
    if cap.pixel_h > 0 && py >= cap.pixel_h { py = cap.pixel_h - 1; }
    mx_out = px as f32;
    my_out = py as f32;
    return true;
}

// Installs macOS global hotkey (Ctrl+Shift+Cmd+A primary; Ctrl+Cmd+A opportunistic if unclaimed by WeChat).
fn install_global_hotkey() {
    if g_hotkey_installed || !is_macos() { return; }
    let carb = ffi::dlopen("/System/Library/Frameworks/Carbon.framework/Carbon");
    if carb == 0 { return; }
    let p_target = ffi::dlsym(carb, "GetApplicationEventTarget");
    let p_install = ffi::dlsym(carb, "InstallEventHandler");
    let p_reg = ffi::dlsym(carb, "RegisterEventHotKey");
    g_carb_unreg = ffi::dlsym(carb, "UnregisterEventHotKey");
    if p_target == 0 || p_install == 0 || p_reg == 0 { return; }
    let cb = c_fn_ptr(carbon_hotkey_cb);
    if cb == 0 { return; }

    let target = carb_app_target(p_target);
    if target == 0 { return; }
    let spec = ffi::alloc(8);
    if spec == 0 { return; }
    defer ffi::free(spec);
    ffi::store_u32(spec, 0x6b657962);     // kEventClassKeyboard ('keyb')
    ffi::store_u32(spec + 4, 5);          // kEventHotKeyPressed
    if carb_install_handler(p_install, target, cb, 1, spec, 0, 0) != 0 { return; }

    let ref_buf = ffi::alloc(8);
    if ref_buf == 0 { return; }
    defer ffi::free(ref_buf);

    // Primary: Ctrl+Shift+Cmd+A (0x1000 | 0x0200 | 0x0100 = 0x1300), kVK_ANSI_A = 0
    ffi::store_u64(ref_buf, 0);
    if carb_reg_hotkey(p_reg, 0, 0x1300, EventHotKeyID { 0x4b434854, 1 }, target, 0, ref_buf) == 0 {
        g_hotkey_ref1 = ffi::load_u64(ref_buf);
    }
    // Secondary: Ctrl+Cmd+A (0x1100) if not already claimed by WeChat
    ffi::store_u64(ref_buf, 0);
    if carb_reg_hotkey(p_reg, 0, 0x1100, EventHotKeyID { 0x4b434854, 2 }, target, 0, ref_buf) == 0 {
        g_hotkey_ref2 = ffi::load_u64(ref_buf);
    }
    g_hotkey_installed = true;
}

fn uninstall_global_hotkey() {
    if !g_hotkey_installed || g_carb_unreg == 0 { return; }
    if g_hotkey_ref1 != 0 { let _ = carb_unreg_hotkey(g_carb_unreg, g_hotkey_ref1); g_hotkey_ref1 = 0; }
    if g_hotkey_ref2 != 0 { let _ = carb_unreg_hotkey(g_carb_unreg, g_hotkey_ref2); g_hotkey_ref2 = 0; }
    g_hotkey_installed = false;
}

fn poll_global_hotkey() -> bool {
    if !g_hotkey_triggered { return false; }
    g_hotkey_triggered = false;
    return true;
}

fn close_all_pins() {
    if !macos::load_appkit() { g_pin_windows.clear(); return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    for p in g_pin_windows {
        if p != 0 { macos::notify1(macos::system.msg, p, macos::selector("orderOut:"), 0); }
    }
    g_pin_windows.clear();
}

// Creates a WeChat-equivalent always-on-top floating Pin-to-Screen window on macOS.
fn pin_image_to_screen(png_bytes: const u8[:], sx: f64, sy: f64, sw: f64, sh: f64, screen_h: f64) -> bool {
    if png_bytes.len == 0 || sw < 16.0 || sh < 16.0 { return false; }
    if !macos::load_appkit() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);

    let nsdata = objc_data_bytes(macos::system.msg, macos::cls("NSData"), macos::selector("dataWithBytes:length:"),
        ffi::slice_ptr(png_bytes), png_bytes.len as u64);
    if nsdata == 0 { return false; }
    let nsimg = macos::call(macos::get(macos::cls("NSImage"), "alloc"), "initWithData:", nsdata);
    if nsimg == 0 { return false; }

    // Convert top-left screen coordinates into Cocoa bottom-left coordinates.
    let cocoa_y = screen_h - sy - sh;
    let rect = macos::AXRect { sx, cocoa_y, sw, sh };
    let panel = objc_init_panel(macos::system.msg, macos::get(macos::cls("NSPanel"), "alloc"),
        macos::selector("initWithContentRect:styleMask:backing:defer:"), rect, 0, 2, 0);
    if panel == 0 { return false; }
    objc_set_level(macos::system.msg, panel, macos::selector("setLevel:"), 3); // NSFloatingWindowLevel
    macos::notify1(macos::system.msg, panel, macos::selector("setMovableByWindowBackground:"), 1);
    macos::notify1(macos::system.msg, panel, macos::selector("setHasShadow:"), 1);
    macos::notify1(macos::system.msg, panel, macos::selector("setReleasedWhenClosed:"), 0);
    macos::notify1(macos::system.msg, panel, macos::selector("setCollectionBehavior:"), 1 | (1 as u64 << 8));

    let iv_rect = macos::AXRect { 0.0, 0.0, sw, sh };
    let iv = objc_init_frame(macos::system.msg, macos::get(macos::cls("NSImageView"), "alloc"),
        macos::selector("initWithFrame:"), iv_rect);
    if iv == 0 { return false; }
    macos::notify1(macos::system.msg, iv, macos::selector("setImage:"), nsimg);
    macos::notify1(macos::system.msg, iv, macos::selector("setImageScaling:"), 0); // NSImageScaleProportionallyDown
    macos::notify1(macos::system.msg, panel, macos::selector("setContentView:"), iv);

    // Subtle top-right close button so any pinned screenshot can be dismissed with 1 click.
    let btn_rect = macos::AXRect { if sw > 30.0 { sw - 26.0 } else { 2.0 }, if sh > 30.0 { sh - 26.0 } else { 2.0 }, 22.0, 22.0 };
    let btn = objc_init_frame(macos::system.msg, macos::get(macos::cls("NSButton"), "alloc"),
        macos::selector("initWithFrame:"), btn_rect);
    if btn != 0 {
        macos::notify1(macos::system.msg, btn, macos::selector("setBezelStyle:"), 6); // Circular/Inline
        macos::notify1(macos::system.msg, btn, macos::selector("setTitle:"), macos::string("×"));
        macos::notify1(macos::system.msg, btn, macos::selector("setTarget:"), panel);
        macos::notify1(macos::system.msg, btn, macos::selector("setAction:"), macos::selector("orderOut:"));
        macos::notify1(macos::system.msg, iv, macos::selector("addSubview:"), btn);
    }

    macos::notify0(macos::system.msg, panel, macos::selector("orderFrontRegardless"));
    g_pin_windows.push(panel);
    return true;
}

fn should_hide_window(requested: bool, already_hidden: bool) -> bool
    ensures hide_only_visible: (!result || (requested && !already_hidden)) &&
                               (!requested || already_hidden || result)
{
    return requested && !already_hidden;
}

// Snapshot visibility before orderOut: can change both NSWindow and SDL state.
fn window_visibility(native_window: u64, sdl_window: u64) -> WindowVisibility {
    var v = WindowVisibility { .. };
    if sdl_window != 0 {
        v.sdl_flags = sdl_win_flags(sdl_window);
        v.hidden = (v.sdl_flags & SDL_HIDDEN) != 0;
    }
    if native_window != 0 && is_macos() && macos::load_appkit() {
        let app = macos::get(macos::cls("NSApplication"), "sharedApplication");
        v.app_hidden = app != 0 && objc_get_bool(macos::system.msg, app, macos::selector("isHidden")) != 0;
        // SDL can still report HIDDEN between an AppKit orderFront: and its next event pump.
        v.hidden = v.app_hidden || objc_get_bool(macos::system.msg, native_window, macos::selector("isVisible")) == 0;
    }
    return v;
}

// The compositor, rather than the client's local visibility flag, determines what
// a display capture sees. CGWindowListCreate returns raw CGWindowIDs, not NSNumbers.
fn mac_window_absent(window_id: i64, create: u64, count: u64, value: u64, release: u64) -> bool {
    if window_id <= 0 || create == 0 || count == 0 || value == 0 || release == 0 { return false; }
    let ids = cg_win_list(create, 1, 0); // kCGWindowListOptionOnScreenOnly
    if ids == 0 { return false; }
    defer cf_rel(release, ids);
    let n = cf_arr_count(count, ids);
    if n <= 0 { return false; }
    for i in n {
        if cf_arr_val(value, ids, i) == window_id as u64 { return false; }
    }
    return true;
}

fn capture_ready(previously_absent: bool, absent: bool) -> bool
    ensures confirmed: result == (previously_absent && absent)
{
    return previously_absent && absent;
}

fn wait_for_window_removal(window_id: i64, cg: u64, count: u64, value: u64, release: u64) -> bool {
    let create = ffi::dlsym(cg, "CGWindowListCreate");
    if window_id <= 0 || create == 0 { return false; }
    let transaction = macos::cls("CATransaction");
    if transaction != 0 { macos::notify0(macos::system.msg, transaction, macos::selector("flush")); }
    var previous = false;
    // Require two observations separated by a display refresh. Never fall back to
    // capturing an unverified desktop after a timeout.
    for attempt in 12 {
        if attempt != 0 { sleep_ms(17); }
        let absent = mac_window_absent(window_id, create, count, value, release);
        if capture_ready(previous, absent) { return true; }
        previous = absent;
    }
    return false;
}

// Only roll back a hide performed by this capture. An already hidden window must stay hidden.
fn restore_capture_window(out: CaptureResult&, native_window: u64, sdl_window: u64) {
    if !out.hid_window { return; }
    out.hid_window = false;
    if sdl_window != 0 { let _ = sdl_show_win(sdl_window); }
    if native_window != 0 && is_macos() && macos::load_appkit() {
        macos::notify1(macos::system.msg, native_window, macos::selector("makeKeyAndOrderFront:"), 0);
    }
}

// Captures the window's display into RGBA8 plus visible layer-0 window rects for smart hover snap.
fn capture_display(hide_window: bool, native_window: u64, sdl_window: u64, out: CaptureResult&) -> bool {
    out.status = CAP_FAILED;
    out.rgba.clear();
    out.windows.clear();
    out.direct_png.clear();
    out.pixel_w = 0;
    out.pixel_h = 0;
    out.visibility = window_visibility(native_window, sdl_window);
    out.hid_window = false;
    let hide = should_hide_window(hide_window, out.visibility.hidden);
    defer {
        if out.status != CAP_OK { restore_capture_window(out, native_window, sdl_window); }
    };

    if is_macos() {
        let cf = ffi::dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation");
        let cg = ffi::dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics");
        if cf == 0 || cg == 0 { return false; }

        let p_pre = ffi::dlsym(cg, "CGPreflightScreenCaptureAccess");
        let p_did = ffi::dlsym(cg, "CGMainDisplayID");
        let p_bnds = ffi::dlsym(cg, "CGDisplayBounds");
        let p_dimg = ffi::dlsym(cg, "CGDisplayCreateImage");
        let p_wlist = ffi::dlsym(cg, "CGWindowListCopyWindowInfo");
        let p_rdict = ffi::dlsym(cg, "CGRectMakeWithDictionaryRepresentation");
        let p_iw = ffi::dlsym(cg, "CGImageGetWidth");
        let p_ih = ffi::dlsym(cg, "CGImageGetHeight");
        let p_cs = ffi::dlsym(cg, "CGColorSpaceCreateDeviceRGB");
        let p_cs_rel = ffi::dlsym(cg, "CGColorSpaceRelease");
        let p_bctx = ffi::dlsym(cg, "CGBitmapContextCreate");
        let p_draw = ffi::dlsym(cg, "CGContextDrawImage");
        let p_ctx_rel = ffi::dlsym(cg, "CGContextRelease");
        let p_img_rel = ffi::dlsym(cg, "CGImageRelease");
        let p_cnt = ffi::dlsym(cf, "CFArrayGetCount");
        let p_val = ffi::dlsym(cf, "CFArrayGetValueAtIndex");
        let p_dval = ffi::dlsym(cf, "CFDictionaryGetValue");
        let p_nval = ffi::dlsym(cf, "CFNumberGetValue");
        let p_cstr = ffi::dlsym(cf, "CFStringCreateWithCString");
        let p_cfrel = ffi::dlsym(cf, "CFRelease");

        if p_did == 0 || p_bnds == 0 || p_iw == 0 || p_ih == 0 ||
           p_cs == 0 || p_cs_rel == 0 || p_bctx == 0 || p_draw == 0 || p_ctx_rel == 0 || p_img_rel == 0 {
            return false;
        }

        if p_pre != 0 && cg_preflight(p_pre) == 0 {
            out.status = classify_capture_outcome(false, false);
            return false;
        }

        // Resolve NSScreen before ordering out the window, which may otherwise lose its screen.
        var did = cg_main_display(p_did);
        var disp_idx: i64 = 1;
        var cocoa_frame = macos::AXRect { .. };
        var has_cocoa_frame = false;
        if macos::load_appkit() {
            let pool = macos::pool_push(macos::system.push);
            defer macos::pool_pop(macos::system.pop, pool);
            let cls_scr = macos::cls("NSScreen");
            var target_scr: u64 = if native_window != 0 { macos::get(native_window, "screen") } else { 0 };
            if target_scr == 0 && cls_scr != 0 { target_scr = macos::get(cls_scr, "mainScreen"); }
            if target_scr != 0 {
                cocoa_frame = macos::ax_rect(macos::system.msg_stret, target_scr, macos::selector("frame"));
                has_cocoa_frame = cocoa_frame.w > 0.0 && cocoa_frame.h > 0.0;
                let desc = macos::get(target_scr, "deviceDescription");
                if desc != 0 {
                    let num = macos::call(desc, "objectForKey:", macos::string("NSScreenNumber"));
                    if num != 0 {
                        let dval = macos::get(num, "unsignedIntValue");
                        if dval != 0 { did = dval as! u32; }
                    }
                }
                if cls_scr != 0 {
                    let arr = macos::get(cls_scr, "screens");
                    if arr != 0 {
                        let scnt = macos::get(arr, "count") as! i64;
                        for si in scnt {
                            if macos::call(arr, "objectAtIndex:", si as u64) == target_scr {
                                disp_idx = si + 1;
                                break;
                            }
                        }
                    }
                }
            }
        }
        let bnds = cg_display_bounds(p_bnds, did);
        if hide_window {
            if native_window == 0 || !macos::load_appkit() { return false; }
            let id = objc_get_i64(macos::system.msg, native_window, macos::selector("windowNumber"));
            if hide {
                let animation = macos::get(native_window, "animationBehavior");
                macos::notify1(macos::system.msg, native_window, macos::selector("setAnimationBehavior:"), 2);
                macos::notify1(macos::system.msg, native_window, macos::selector("orderOut:"), 0);
                macos::notify1(macos::system.msg, native_window, macos::selector("setAnimationBehavior:"), animation);
                out.hid_window = true;
            }
            if !wait_for_window_removal(id, cg, p_cnt, p_val, p_cfrel) { return false; }
        }
        var pw: i64 = 0;
        var ph: i64 = 0;
        var captured_ok = false;

        let cimg = if p_dimg != 0 { cg_display_img(p_dimg, did) } else { 0 };
        if cimg != 0 {
            defer cg_rel(p_img_rel, cimg);
            pw = cg_img_dim(p_iw, cimg) as! i64;
            ph = cg_img_dim(p_ih, cimg) as! i64;
            if pw > 0 && ph > 0 && pw <= 16384 && ph <= 16384 {
                let cs = cg_cs_rgb(p_cs);
                if cs != 0 {
                    defer cg_rel(p_cs_rel, cs);
                    out.rgba.resize(pw * ph * 4, 0);
                    let ctx = cg_bmp_ctx(p_bctx, ffi::slice_ptr(out.rgba[..]), pw as u64, ph as u64, 8, (pw * 4) as u64, cs, 5);
                    if ctx != 0 {
                        defer cg_rel(p_ctx_rel, ctx);
                        cg_ctx_draw(p_draw, ctx, media_io::CGRect { 0.0, 0.0, pw, ph }, cimg);
                        var ai: i64 = 3;
                        while ai < out.rgba.len {
                            out.rgba[ai] = 255;
                            ai += 4;
                        }
                        captured_ok = true;
                    } else {
                        out.rgba.clear();
                    }
                }
            }
        }

        // macOS 15+ / 26+ / 27+ compatibility: CGDisplayCreateImage is obsoleted/returns NULL.
        // Capture the active display silently via Apple's ScreenCaptureKit-backed `/usr/sbin/screencapture -x -D <n> -t jpg`
        // (~150 ms for 5K Retina vs ~575 ms PNG) and feed the pixels straight into our WeChat-aligned interactive overlay!
        if !captured_ok {
            var tmp_dir: u8[>..] = [];
            if os::create_temp_dir("kchat-sc-", tmp_dir) {
                defer { let _ = os::remove_dir_all(tmp_dir[..]); };
                let tmp_jpg = str(tmp_dir[..], "/full.jpg");
                var argv: u8[>..] = [];
                push_arg(argv, "/usr/sbin/screencapture");
                push_arg(argv, "-x");
                push_arg(argv, "-D");
                push_arg(argv, str(disp_idx));
                push_arg(argv, "-t");
                push_arg(argv, "jpg");
                push_arg(argv, tmp_jpg);
                // Never substitute the primary display for a failed secondary-display capture.
                let rc = run_argv(argv[..], 15000);
                var img_buf: u8[>..] = [];
                if rc == 0 && read_file(tmp_jpg, img_buf) && img_buf.len > 0 {
                    let dw, dh, dok = media_io::decode_image_fast(out.rgba, img_buf[..], 8192);
                    if dok && dw > 0 && dh > 0 {
                        pw = dw;
                        ph = dh;
                        captured_ok = true;
                    }
                }
            }
        }

        if !captured_ok {
            if p_pre != 0 && cg_preflight(p_pre) == 0 {
                out.status = classify_capture_outcome(false, false);
            }
            return false;
        }

        out.status = classify_capture_outcome(true, true);
        out.pixel_w = pw;
        out.pixel_h = ph;
        out.screen_x = bnds.x;
        out.screen_y = bnds.y;
        out.screen_w = if bnds.w > 0.0 { bnds.w } else { pw };
        out.screen_h = if bnds.h > 0.0 { bnds.h } else { ph };
        out.cocoa_x = if has_cocoa_frame { cocoa_frame.x } else { 0.0 };
        out.cocoa_y = if has_cocoa_frame { cocoa_frame.y } else { 0.0 };
        out.scale = if out.screen_w > 0.0 { pw / (out.screen_w as f32) } else { 1.0 };

        // Collect visible layer-0 window bounds for WeChat-style instant hover window snap.
        if p_wlist != 0 && p_rdict != 0 && p_cnt != 0 && p_val != 0 && p_dval != 0 && p_nval != 0 && p_cstr != 0 && p_cfrel != 0 {
            let arr = cg_win_list(p_wlist, 1 | 16, 0);
            if arr != 0 {
                defer cf_rel(p_cfrel, arr);
                var kb: u8[>..] = []; kb.append("kCGWindowBounds"); kb.push(0);
                var kl: u8[>..] = []; kl.append("kCGWindowLayer"); kl.push(0);
                let k_bounds = cf_str_c(p_cstr, 0, ffi::slice_ptr(kb[..]), 0x08000100);
                let k_layer = cf_str_c(p_cstr, 0, ffi::slice_ptr(kl[..]), 0x08000100);
                let rbuf = ffi::alloc(32);
                let lbuf = ffi::alloc(8);
                if k_bounds != 0 && k_layer != 0 && rbuf != 0 && lbuf != 0 {
                    let cnt = cf_arr_count(p_cnt, arr);
                    for i in cnt {
                        if out.windows.len >= 48 { break; }
                        let dict = cf_arr_val(p_val, arr, i);
                        if dict == 0 { continue; }
                        let lv = cf_dict_val(p_dval, dict, k_layer);
                        ffi::store_i32(lbuf, -1);
                        if lv == 0 || cf_num_val(p_nval, lv, 3, lbuf) == 0 || ffi::load_i32(lbuf) != 0 { continue; }
                        let bv = cf_dict_val(p_dval, dict, k_bounds);
                        if bv == 0 || cg_rect_from_dict(p_rdict, bv, rbuf) == 0 { continue; }
                        let rx = ffi::load_f64(rbuf) - out.screen_x;
                        let ry = ffi::load_f64(rbuf + 8) - out.screen_y;
                        let rw = ffi::load_f64(rbuf + 16);
                        let rh = ffi::load_f64(rbuf + 24);
                        if rw < 40.0 || rh < 40.0 { continue; }
                        if rx + rw <= 0.0 || ry + rh <= 0.0 || rx >= out.screen_w || ry >= out.screen_h { continue; }
                        let cx0 = if rx < 0.0 { 0.0 } else { rx };
                        let cy0 = if ry < 0.0 { 0.0 } else { ry };
                        let cx1 = if rx + rw > out.screen_w { out.screen_w } else { rx + rw };
                        let cy1 = if ry + rh > out.screen_h { out.screen_h } else { ry + rh };
                        out.windows.push(WinRect {
                            x: (cx0 * out.scale) as f32,
                            y: (cy0 * out.scale) as f32,
                            w: ((cx1 - cx0) * out.scale) as f32,
                            h: ((cy1 - cy0) * out.scale) as f32,
                        });
                    }
                }
                if rbuf != 0 { ffi::free(rbuf); }
                if lbuf != 0 { ffi::free(lbuf); }
                if k_bounds != 0 { cf_rel(p_cfrel, k_bounds); }
                if k_layer != 0 { cf_rel(p_cfrel, k_layer); }
            }
        }
        return true;
    }

    if hide && sdl_window != 0 {
        if !sdl_hide_win(sdl_window) { return false; }
        out.hid_window = true;
        sleep_ms(140);
    }
    if is_windows() {
        let usr32 = ffi::dlopen("user32.dll");
        let gdi32 = ffi::dlopen("gdi32.dll");
        if usr32 == 0 || gdi32 == 0 {
            if usr32 != 0 { ffi::dlclose(usr32); }
            if gdi32 != 0 { ffi::dlclose(gdi32); }
            return false;
        }
        defer { ffi::dlclose(usr32); ffi::dlclose(gdi32); };
        let p_sm = ffi::dlsym(usr32, "GetSystemMetrics");
        let p_gdc = ffi::dlsym(usr32, "GetDC");
        let p_rdc = ffi::dlsym(usr32, "ReleaseDC");
        let p_cdc = ffi::dlsym(gdi32, "CreateCompatibleDC");
        let p_ddc = ffi::dlsym(gdi32, "DeleteDC");
        let p_cbmp = ffi::dlsym(gdi32, "CreateCompatibleBitmap");
        let p_sobj = ffi::dlsym(gdi32, "SelectObject");
        let p_dobj = ffi::dlsym(gdi32, "DeleteObject");
        let p_blt = ffi::dlsym(gdi32, "BitBlt");
        let p_dib = ffi::dlsym(gdi32, "GetDIBits");
        if p_sm == 0 || p_gdc == 0 || p_rdc == 0 || p_cdc == 0 || p_ddc == 0 ||
           p_cbmp == 0 || p_sobj == 0 || p_dobj == 0 || p_blt == 0 || p_dib == 0 { return false; }

        let sw = win_sys_metric(p_sm, 0) as i64;
        let sh = win_sys_metric(p_sm, 1) as i64;
        if sw <= 0 || sh <= 0 || sw > 16384 || sh > 16384 { return false; }
        let sdc = win_get_dc(p_gdc, 0);
        if sdc == 0 { return false; }
        defer { let _ = win_rel_dc(p_rdc, 0, sdc); };
        let mdc = win_create_dc(p_cdc, sdc);
        if mdc == 0 { return false; }
        defer { let _ = win_del_dc(p_ddc, mdc); };
        let hbmp = win_create_bmp(p_cbmp, sdc, sw as! i32, sh as! i32);
        if hbmp == 0 { return false; }
        defer { let _ = win_del_obj(p_dobj, hbmp); };
        let old = win_sel_obj(p_sobj, mdc, hbmp);
        let copied = win_bitblt(p_blt, mdc, 0, 0, sw as! i32, sh as! i32, sdc, 0, 0, 0x00CC0020);
        let _ = win_sel_obj(p_sobj, mdc, old);
        if copied == 0 { return false; }

        let bmi = ffi::alloc(44);
        if bmi == 0 { return false; }
        defer ffi::free(bmi);
        for off in 11 { ffi::store_u32(bmi + (off * 4) as u64, 0); }
        ffi::store_u32(bmi, 40);             // biSize
        ffi::store_i32(bmi + 4, sw as! i32); // biWidth
        ffi::store_i32(bmi + 8, -(sh as! i32)); // top-down DIB
        ffi::store_u32(bmi + 12, 1 | (32 << 16)); // biPlanes=1, biBitCount=32 (BGRA)

        out.rgba.resize(sw * sh * 4, 0);
        if win_get_dibits(p_dib, mdc, hbmp, 0, sh as! u32, ffi::slice_ptr(out.rgba[..]), bmi, 0) == 0 {
            out.rgba.clear();
            return false;
        }
        // Swap BGRA -> RGBA and force alpha = 255.
        var i: i64 = 0;
        while i + 3 < out.rgba.len {
            let b = out.rgba[i];
            out.rgba[i] = out.rgba[i + 2];
            out.rgba[i + 2] = b;
            out.rgba[i + 3] = 255;
            i += 4;
        }
        out.status = CAP_OK;
        out.pixel_w = sw;
        out.pixel_h = sh;
        out.screen_x = 0.0;
        out.screen_y = 0.0;
        out.screen_w = sw;
        out.screen_h = sh;
        out.scale = 1.0;
        return true;
    }

    // Linux fallback: grim (Wayland) or scrot / import (X11)
    var tmp_dir: u8[>..] = [];
    if !os::create_temp_dir("kchat-sc-", tmp_dir) { return false; }
    defer { let _ = os::remove_dir_all(tmp_dir[..]); };
    let tmp_png = str(tmp_dir[..], "/shot.png");
    var av1: u8[>..] = []; push_arg(av1, "grim"); push_arg(av1, tmp_png);
    var ok_cmd = run_argv(av1[..], 15000) == 0;
    if !ok_cmd {
        var av2: u8[>..] = []; push_arg(av2, "scrot"); push_arg(av2, tmp_png);
        ok_cmd = run_argv(av2[..], 15000) == 0;
    }
    if !ok_cmd {
        var av3: u8[>..] = []; push_arg(av3, "import"); push_arg(av3, "-window"); push_arg(av3, "root"); push_arg(av3, tmp_png);
        ok_cmd = run_argv(av3[..], 15000) == 0;
    }
    if !ok_cmd { return false; }
    var raw_png: u8[>..] = [];
    if !read_file(tmp_png, raw_png) || raw_png.len == 0 { return false; }
    let w, h, dec = media_io::decode_image_fast(out.rgba, raw_png[..], 0);
    if !dec || w <= 0 || h <= 0 { return false; }
    out.status = CAP_OK;
    out.pixel_w = w;
    out.pixel_h = h;
    out.screen_w = w;
    out.screen_h = h;
    out.scale = 1.0;
    return true;
}

// FullScreenPrimary, FullScreenAuxiliary and FullScreenNone are mutually exclusive.
// SDL assigns Primary or None, so replace the policy temporarily instead of merging flags.
const OVERLAY_BEHAVIOR: u64 = 0x101; // CanJoinAllSpaces | FullScreenAuxiliary
const MAC_FULL_SCREEN: u64 = 0x4000; // NSWindowStyleMaskFullScreen

// Expands KChat's GPU window into a borderless full-screen overlay covering the entire display (above Menu Bar & Dock).
fn enter_overlay(saved: SavedWindow&, native_window: u64, sdl_window: u64, cap: const CaptureResult&) -> bool {
    saved.active = false;
    if cap.screen_w <= 0.0 || cap.screen_h <= 0.0 { return false; }
    saved.native_window = native_window;
    saved.sdl_window = sdl_window;
    saved.visibility = cap.visibility;
    if is_macos() && native_window != 0 && macos::load_appkit() {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        saved.is_macos = true;
        saved.mac_frame = macos::ax_rect(macos::system.msg_stret, native_window, macos::selector("frame"));
        saved.mac_level = objc_get_i64(macos::system.msg, native_window, macos::selector("level"));
        saved.mac_style = macos::get(native_window, "styleMask");
        saved.mac_behavior = macos::get(native_window, "collectionBehavior");
        // gfx::frame presents the last chat buffer before processing a resize.
        // Keep it invisible until the first screenshot frame has actually been presented.
        saved.reveal_pending = cap.hid_window || cap.visibility.hidden;
        if saved.reveal_pending {
            saved.mac_alpha = macos::ax_double_value(macos::system.msg, native_window, macos::selector("alphaValue"));
            objc_set_alpha(macos::system.msg, native_window, macos::selector("setAlphaValue:"), 0.0);
        }

        // AppKit owns the style and frame of a window already in its own fullscreen Space.
        if (saved.mac_style & MAC_FULL_SCREEN) == 0 {
            let scr_frame = macos::AXRect { cap.cocoa_x, cap.cocoa_y, cap.screen_w, cap.screen_h };
            macos::notify1(macos::system.msg, native_window, macos::selector("setStyleMask:"), 0);
            objc_set_level(macos::system.msg, native_window, macos::selector("setLevel:"), 1000);
            macos::notify1(macos::system.msg, native_window, macos::selector("setCollectionBehavior:"), OVERLAY_BEHAVIOR);
            objc_set_frame(macos::system.msg, native_window, macos::selector("setFrame:display:"), scr_frame, 1);
        }
        let app = macos::get(macos::cls("NSApplication"), "sharedApplication");
        if app != 0 && saved.visibility.app_hidden {
            macos::notify1(macos::system.msg, app, macos::selector("unhide:"), 0);
        }
        if sdl_window != 0 && (sdl_win_flags(sdl_window) & SDL_HIDDEN) != 0 { let _ = sdl_show_win(sdl_window); }
        macos::notify1(macos::system.msg, native_window, macos::selector("makeKeyAndOrderFront:"), 0);
        if app != 0 { macos::notify1(macos::system.msg, app, macos::selector("activateIgnoringOtherApps:"), 1); }
        saved.active = true;
        return true;
    }
    if sdl_window != 0 {
        saved.is_macos = false;
        let bx = ffi::alloc(8);
        let by = ffi::alloc(8);
        defer {
            if bx != 0 { ffi::free(bx); }
            if by != 0 { ffi::free(by); }
        };
        if bx == 0 || by == 0 || !sdl_get_win_pos(sdl_window, bx, by) { return false; }
        saved.sdl_x = ffi::load_i32(bx);
        saved.sdl_y = ffi::load_i32(by);
        if !sdl_get_win_size(sdl_window, bx, by) { return false; }
        saved.sdl_w = ffi::load_i32(bx);
        saved.sdl_h = ffi::load_i32(by);
        saved.active = true;
        let _ = sdl_set_win_bordered(sdl_window, false);
        let _ = sdl_set_win_top(sdl_window, true);
        let _ = sdl_set_win_pos(sdl_window, cap.screen_x as! i32, cap.screen_y as! i32);
        if !sdl_set_win_size(sdl_window, cap.screen_w as! i32, cap.screen_h as! i32) || !sdl_show_win(sdl_window) {
            exit_overlay(saved);
            return false;
        }
        let _ = sdl_raise_win(sdl_window);
        return true;
    }
    return false;
}

fn reveal_overlay(saved: SavedWindow&) {
    if !saved.reveal_pending { return; }
    saved.reveal_pending = false;
    objc_set_alpha(macos::system.msg, saved.native_window, macos::selector("setAlphaValue:"), saved.mac_alpha);
}

// Restores KChat's exact previous window frame, style, level, and macOS traffic lights.
fn exit_overlay(saved: SavedWindow&) {
    if !saved.active { return; }
    saved.active = false;
    if saved.is_macos && saved.native_window != 0 && macos::load_appkit() {
        let pool = macos::pool_push(macos::system.push);
        defer macos::pool_pop(macos::system.pop, pool);
        if (saved.mac_style & MAC_FULL_SCREEN) == 0 {
            objc_set_level(macos::system.msg, saved.native_window, macos::selector("setLevel:"), saved.mac_level);
            macos::notify1(macos::system.msg, saved.native_window, macos::selector("setStyleMask:"), saved.mac_style);
            macos::notify1(macos::system.msg, saved.native_window, macos::selector("setCollectionBehavior:"), saved.mac_behavior);
            objc_set_frame(macos::system.msg, saved.native_window, macos::selector("setFrame:display:"), saved.mac_frame, 1);
            window_frame::position_buttons(saved.native_window);
        }
        if saved.visibility.app_hidden {
            window_frame::hide_to_background(saved.native_window, saved.sdl_window);
        } else if saved.visibility.hidden {
            macos::notify1(macos::system.msg, saved.native_window, macos::selector("orderOut:"), 0);
            if saved.sdl_window != 0 { let _ = sdl_hide_win(saved.sdl_window); }
        } else {
            // Restoring the frame and style can leave the app inactive after the
            // overlay owned the key window. Re-activate it before returning to
            // the normal event loop, otherwise subsequent clicks are discarded
            // as unfocused input on macOS.
            let app = macos::get(macos::cls("NSApplication"), "sharedApplication");
            if app != 0 {
                macos::notify0(macos::system.msg, app, macos::selector("activate"));
                macos::notify1(macos::system.msg, app, macos::selector("activateIgnoringOtherApps:"), 1);
            }
            macos::notify1(macos::system.msg, saved.native_window, macos::selector("makeKeyAndOrderFront:"), 0);
            if saved.sdl_window != 0 { let _ = sdl_raise_win(saved.sdl_window); }
        }
        reveal_overlay(saved);
        set_overlay_cursor(false);
        return;
    }
    if saved.sdl_window != 0 {
        let _ = sdl_set_win_top(saved.sdl_window, (saved.visibility.sdl_flags & SDL_ALWAYS_ON_TOP) != 0);
        let _ = sdl_set_win_bordered(saved.sdl_window, (saved.visibility.sdl_flags & SDL_BORDERLESS) == 0);
        if saved.sdl_w > 0 && saved.sdl_h > 0 {
            let _ = sdl_set_win_size(saved.sdl_window, saved.sdl_w, saved.sdl_h);
            let _ = sdl_set_win_pos(saved.sdl_window, saved.sdl_x, saved.sdl_y);
        }
        if saved.visibility.hidden {
            let _ = sdl_hide_win(saved.sdl_window);
        } else {
            let _ = sdl_show_win(saved.sdl_window);
            let _ = sdl_raise_win(saved.sdl_window);
        }
    }
}
