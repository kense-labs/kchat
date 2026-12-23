// Keep the native macOS title and system buttons for Mission Control,
// accessibility, resizing and fullscreen, but draw the chat all the way up.
namespace window_frame;
import ffi;
import kgpui;
import kgpui.macos;

extern ptr fn named_font(fp: u64, cls: u64, selector: u64, name: u64, size: f64) -> u64;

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

const FULL_CONTENT: u64 = 32768;
const FULL_SCREEN: u64 = 16384;
var drag_start: f32 = 0;
var drag_end: f32 = 0;

fn draggable(x: i32, y: i32) -> bool {
    if x < 60 || y < 0 || y >= 46 { return false; }
    return y < 8 || (x >= drag_start && x < drag_end);
}

// Pure layout calculation for macOS traffic lights inside a fixed-width ActivityBar.
// Tightens the system button group width (pitch 17pt, centered on rail_w / 2) so all
// three buttons stay strictly inside a compact 60dp ActivityBar without widening it.
fn traffic_button_x_pt(index: i64, btn_w_pt: i64, rail_w_pt: i64) -> i64 {
    return (rail_w_pt / 2) + (index - 1) * 17 - (btn_w_pt / 2);
}

// SDL calls this synchronously on the main thread, in window points.
export raw "kchat_frame_hit" fn frame_hit(window: u64, point: u64, data: u64) -> i32 {
    if point == 0 { return 0; }
    return if draggable(ffi::load_i32(point),ffi::load_i32(point+4)) { 1 } else { 0 };
}

fn layout(tree: const kgpui::Tree&, dpi: f32, modal: bool) {
    drag_start = 0;
    drag_end = 0;
    if modal || dpi <= 0 { return; }
    for n in tree.nodes {
        if n.id == 222 {
            drag_start = n.bounds.x/dpi+176;
            drag_end = (n.bounds.x+n.bounds.w)/dpi-192;
            return;
        }
    }
}

fn position_buttons(window: u64) {
    if window == 0 || (macos::get(window,"styleMask") & FULL_SCREEN) != 0 { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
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
    }
}

fn open_url(url_str: const u8[:]) -> bool {
    if url_str.len == 0 || (!starts_with(url_str, "http://") && !starts_with(url_str, "https://")) { return false; }
    if !macos::load_appkit() { return false; }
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

fn system_locale(out: u8[>..]&) -> bool {
    out.clear();
    if !macos::load_appkit() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let langs = macos::get(macos::cls("NSLocale"), "preferredLanguages");
    if langs == 0 || macos::get(langs, "count") == 0 { return false; }
    let first = macos::call(langs, "objectAtIndex:", 0);
    if first == 0 { return false; }
    return ffi::cstr(macos::get(first, "UTF8String"), out) && out.len > 0;
}

fn system_is_dark() -> bool {
    if !macos::load_appkit() { return true; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let defs = macos::get(macos::cls("NSUserDefaults"), "standardUserDefaults");
    if defs == 0 { return true; }
    let val = macos::call(defs, "stringForKey:", macos::string("AppleInterfaceStyle"));
    if val == 0 { return false; }
    var out: u8[>..] = [];
    return ffi::cstr(macos::get(val, "UTF8String"), out) && out[..] == "Dark";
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
    if count > 99 { lbl.append("99+"); } else { format(lbl, count); }
    macos::notify1(macos::system.msg, tile, macos::selector("setBadgeLabel:"), macos::string(lbl[..]));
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
    if !macos::load_appkit() { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let sname = if name.len > 0 { name } else { "Glass" };
    let snd = macos::call(macos::cls("NSSound"), "soundNamed:", macos::string(sname));
    if snd != 0 {
        let _ = macos::get(snd, "play");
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

fn post_notification(title: const u8[:], subtitle: const u8[:], body: const u8[:]) -> bool {
    if !macos::load_appkit() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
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

fn reveal_in_finder(path: const u8[:]) -> bool {
    if path.len == 0 || !macos::load_appkit() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let ws = macos::get(macos::cls("NSWorkspace"), "sharedWorkspace");
    if ws == 0 { return false; }
    return macos::pair(ws, "selectFile:inFileViewerRootedAtPath:", macos::string(path), macos::string("")) != 0;
}

fn pick_open_file(images_only: bool, path_out: u8[>..]&) -> bool {
    path_out.clear();
    if !macos::load_appkit() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let panel = macos::get(macos::cls("NSOpenPanel"), "openPanel");
    if panel == 0 { return false; }
    macos::notify1(macos::system.msg, panel, macos::selector("setCanChooseFiles:"), 1);
    macos::notify1(macos::system.msg, panel, macos::selector("setCanChooseDirectories:"), 0);
    macos::notify1(macos::system.msg, panel, macos::selector("setAllowsMultipleSelection:"), 0);
    let _ = images_only;
    if macos::get(panel, "runModal") != 1 { return false; }
    let url = macos::get(panel, "URL");
    if url == 0 { return false; }
    let p = macos::get(url, "path");
    if p == 0 { return false; }
    return ffi::cstr(macos::get(p, "UTF8String"), path_out) && path_out.len > 0;
}

fn install(handle: u64) -> u64 {
    if handle == 0 || !macos::load_appkit() { return 0; }
    let window = sdl::cocoa_window();
    if window == 0 || !hit_test(handle,c_fn_ptr(frame_hit),0) { return 0; }
    let flags = macos::get(window,"styleMask");
    macos::notify1(macos::system.msg,window,macos::selector("setStyleMask:"),flags | FULL_CONTENT);
    macos::notify1(macos::system.msg,window,macos::selector("setTitleVisibility:"),1);
    macos::notify1(macos::system.msg,window,macos::selector("setTitlebarAppearsTransparent:"),1);
    position_buttons(window);
    return window;
}
