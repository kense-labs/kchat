// KChat Mobile Interface Layer: Android/iOS Host JNI/C-ABI Bridge.
// Dynamically resolves kmobile_host_* symbols from libkact_mobile.so on Android so the exact
// same pure-K source compiles cleanly on Android NDK Bionic, kmobile Studio preview, and headless tests.

namespace mobile_host;

import std;
import ffi;
import src.domain.mobile_nav;

// Runtime permission IDs (aligned with kmobile mobile_media_ctx)
const PERM_CAMERA:        i32 = 1;
const PERM_PHOTOS:        i32 = 2;
const PERM_MICROPHONE:    i32 = 3;
const PERM_NOTIFICATIONS: i32 = 4;

// Media picker kinds
const MEDIA_PHOTO:  i32 = 1;
const MEDIA_CAMERA: i32 = 2;
const MEDIA_FILE:   i32 = 3;
const MEDIA_PORTRAIT: i32 = 4;

extern ptr fn fn_void(fp: u64);
extern ptr fn fn_i32_void(fp: u64, a0: i32);
extern ptr fn fn_i32_i32_void(fp: u64, a0: i32, a1: i32);
extern ptr fn fn_ptr_len_void(fp: u64, ptr: u64, len: i32);
extern ptr fn fn_ptr_len_i32(fp: u64, ptr: u64, len: i32) -> i32;
extern ptr fn fn_i32_ret(fp: u64) -> i32;
extern ptr fn fn_img_enc(fp: u64, id: i32, ptr: u64, len: i32, max_dim: i32) -> i32;
extern ptr fn fn_img_rgba(fp: u64, id: i32, w: i32, h: i32, ptr: u64, len: i32) -> i32;
extern ptr fn fn_measure_txt(fp: u64, ptr: u64, len: i32, size_x10: i32, weight: i32, max_w: i32, ow: u64, oh: u64) -> i32;
extern ptr fn fn_rec_start(fp: u64, ptr: u64, len: i32, max_sec: i32) -> i32;
extern ptr fn fn_notify(fp: u64, id: i32, tp: u64, tl: i32, bp: u64, bl: i32);
extern ptr fn fn_document(fp: u64, pp: u64, pl: i32, np: u64, nl: i32, action: i32) -> i32;
extern ptr fn fn_share_file(fp: u64, pp: u64, pl: i32, mp: u64, ml: i32) -> i32;
extern ptr fn fn_http_req(fp: u64, mp: u64, ml: i32, up: u64, ul: i32, cp: u64, cl: i32, bp: u64, bl: i32, ap: u64, al: i32, ob: u64, oc: i32, os: u64) -> i32;
extern ptr fn fn_dl_prog(fp: u64, od: u64, ot: u64);

var g_probed:          bool = false;
var g_injected_handle: u64  = 0;
var g_fp_redraw:       u64  = 0;
var g_fp_open_url:     u64  = 0;
var g_fp_img_enc:      u64  = 0;
var g_fp_img_rgba:     u64  = 0;
var g_fp_img_evict:    u64  = 0;
var g_fp_measure_txt:  u64  = 0;
var g_fp_haptic:       u64  = 0;
var g_fp_clip_set:     u64  = 0;
var g_fp_pick_media:   u64  = 0;
var g_fp_rec_start:    u64  = 0;
var g_fp_decode_wav:   u64  = 0;
var g_fp_read_asset:   u64  = 0;
var g_fp_rec_stop:     u64  = 0;
var g_fp_audio_play:   u64  = 0;
var g_fp_audio_active: u64 = 0;
var g_fp_audio_stop:   u64  = 0;
var g_fp_audio_level:  u64  = 0;
var g_fp_photo: u64 = 0;
var g_fp_save_image:   u64  = 0;
var g_fp_document: u64 = 0;
var g_fp_share_file:   u64  = 0;
var g_fp_set_badge:    u64  = 0;
var g_fp_notify:       u64  = 0;
var g_fp_req_perm:     u64  = 0;
var g_fp_http_req:     u64  = 0;
var g_fp_dl_file:      u64  = 0;
var g_fp_dl_prog:      u64  = 0;
var g_fp_inst_apk:     u64  = 0;
var g_fp_prim_abi:     u64  = 0;

fn set_host_handle(h: u64) {
    if h == 0 { return; }
    g_injected_handle = h;
    g_probed = false;
    ensure_loaded();
}

fn ensure_loaded() {
    if g_probed { return; }
    g_probed = true;
    var h: u64 = g_injected_handle;
    if h == 0 { h = ffi::dlopen("libkact_mobile.so"); }
    if h == 0 && arg_count() > 0 {
        var exe_p: u8[>..] = [];
        arg(0, exe_p);
        if exe_p.len > 0 { h = ffi::dlopen(exe_p[..]); }
    }
    if h == 0 { h = ffi::dlopen(""); }
    if h == 0 { return; }
    g_fp_redraw      = ffi::dlsym(h, "kmobile_host_request_redraw");
    g_fp_open_url    = ffi::dlsym(h, "kmobile_host_open_url");
    g_fp_img_enc     = ffi::dlsym(h, "kmobile_host_upload_image_encoded");
    g_fp_img_rgba    = ffi::dlsym(h, "kmobile_host_upload_image_rgba");
    g_fp_img_evict   = ffi::dlsym(h, "kmobile_host_evict_image");
    g_fp_measure_txt = ffi::dlsym(h, "kmobile_host_measure_text");
    g_fp_haptic      = ffi::dlsym(h, "kmobile_host_haptic");
    g_fp_clip_set    = ffi::dlsym(h, "kmobile_host_set_clipboard");
    g_fp_pick_media  = ffi::dlsym(h, "kmobile_host_pick_media");
    g_fp_rec_start   = ffi::dlsym(h, "kmobile_host_audio_record_start");
    g_fp_decode_wav  = ffi::dlsym(h, "kmobile_host_audio_decode_wav");
    g_fp_read_asset  = ffi::dlsym(h, "kmobile_host_read_asset");
    g_fp_rec_stop    = ffi::dlsym(h, "kmobile_host_audio_record_stop");
    g_fp_audio_play  = ffi::dlsym(h, "kmobile_host_audio_play");
    g_fp_audio_active = ffi::dlsym(h, "kmobile_host_audio_active");
    g_fp_audio_stop  = ffi::dlsym(h, "kmobile_host_audio_stop");
    g_fp_audio_level = ffi::dlsym(h, "kmobile_host_audio_level");
    g_fp_photo = ffi::dlsym(h, "kmobile_host_photo");
    g_fp_save_image  = ffi::dlsym(h, "kmobile_host_save_image");
    g_fp_document = ffi::dlsym(h, "kmobile_host_document");
    g_fp_share_file  = ffi::dlsym(h, "kmobile_host_share_file");
    g_fp_set_badge   = ffi::dlsym(h, "kmobile_host_set_badge");
    g_fp_notify      = ffi::dlsym(h, "kmobile_host_notify");
    g_fp_req_perm    = ffi::dlsym(h, "kmobile_host_request_permission");
    g_fp_http_req    = ffi::dlsym(h, "kmobile_host_http_request");
    g_fp_dl_file     = ffi::dlsym(h, "kmobile_host_download_file");
    g_fp_dl_prog     = ffi::dlsym(h, "kmobile_host_download_progress");
    g_fp_inst_apk    = ffi::dlsym(h, "kmobile_host_install_apk");
    g_fp_prim_abi    = ffi::dlsym(h, "kmobile_host_primary_abi");
}

fn http_request_ptr() -> u64 {
    ensure_loaded();
    return g_fp_http_req;
}

fn download_file_ptr() -> u64 {
    ensure_loaded();
    return g_fp_dl_file;
}

fn qr_scan_supported() -> bool {
    return is_mobile_host();
}

fn qr_scan_start() {
}

fn qr_scan_stop() {
}

fn is_mobile_host() -> bool {
    ensure_loaded();
    return g_fp_redraw != 0;
}

fn is_android_host() -> bool {
    ensure_loaded();
    return g_fp_redraw != 0 && g_fp_inst_apk != 0;
}

fn is_ios_host() -> bool {
    ensure_loaded();
    return g_fp_redraw != 0 && g_fp_inst_apk == 0;
}

fn wallet_platform() -> const u8[:] {
    return if is_ios_host() { "ios" } else { "android" };
}

fn redraw_callback_ptr() -> u64 {
    ensure_loaded();
    return g_fp_redraw;
}

fn request_redraw() {
    ensure_loaded();
    if g_fp_redraw != 0 { fn_void(g_fp_redraw); }
}

fn open_url(url: const u8[:]) -> bool {
    ensure_loaded();
    if g_fp_open_url == 0 || url.len == 0 || url.len > 2048 { return false; }
    return fn_ptr_len_i32(g_fp_open_url, ffi::slice_ptr(url), url.len as! i32) != 0;
}

fn upload_image_encoded(image_id: i32, bytes: const u8[:], max_dim: i32 = 1024) -> bool {
    ensure_loaded();
    if g_fp_img_enc == 0 || image_id < 1 || bytes.len == 0 || bytes.len > 52428800 { return false; }
    return fn_img_enc(g_fp_img_enc, image_id, ffi::slice_ptr(bytes), bytes.len as! i32, max_dim) != 0;
}

fn upload_image_rgba(image_id: i32, w: i32, h: i32, rgba: const u8[:]) -> bool {
    ensure_loaded();
    if g_fp_img_rgba == 0 || image_id < 1 || w < 1 || h < 1 || rgba.len != (w as i64) * h * 4 { return false; }
    return fn_img_rgba(g_fp_img_rgba, image_id, w, h, ffi::slice_ptr(rgba), rgba.len as! i32) != 0;
}

fn evict_image(image_id: i32) {
    ensure_loaded();
    if g_fp_img_evict != 0 && image_id >= 1 { fn_i32_void(g_fp_img_evict, image_id); }
}

fn measure_text(text: const u8[:], font_pt: i32, weight: i32, max_w: i32, out_w: i32&, out_h: i32&) {
    ensure_loaded();
    if g_fp_measure_txt != 0 && text.len > 0 && text.len <= 16384 {
        let bw = ffi::alloc(4);
        let bh = ffi::alloc(4);
        if bw != 0 && bh != 0 {
            ffi::store_i32(bw, 0);
            ffi::store_i32(bh, 0);
            let ok = fn_measure_txt(g_fp_measure_txt, ffi::slice_ptr(text), text.len as! i32, font_pt * 10, weight, max_w, bw, bh);
            let mw = ffi::load_i32(bw);
            let mh = ffi::load_i32(bh);
            ffi::free(bw);
            ffi::free(bh);
            if ok != 0 && mw > 0 && mh > 0 {
                out_w = mw;
                out_h = mh;
                return;
            }
        } else {
            if bw != 0 { ffi::free(bw); }
            if bh != 0 { ffi::free(bh); }
        }
    }
    mobile_nav::estimate_text_size_pt(text, font_pt, max_w, out_w, out_h);
}

fn haptic(style: i32) {
    ensure_loaded();
    if g_fp_haptic != 0 { fn_i32_void(g_fp_haptic, style); }
}

fn set_clipboard(text: const u8[:]) {
    ensure_loaded();
    if g_fp_clip_set != 0 && text.len > 0 && text.len <= 16384 {
        fn_ptr_len_void(g_fp_clip_set, ffi::slice_ptr(text), text.len as! i32);
    }
}

fn pick_media(req_id: i32, kind: i32) {
    ensure_loaded();
    if g_fp_pick_media != 0 && req_id > 0 { fn_i32_i32_void(g_fp_pick_media, req_id, kind); }
}

fn audio_decode_ptr() -> u64 {
    ensure_loaded();
    return g_fp_decode_wav;
}

fn asset_reader_ptr() -> u64 {
    ensure_loaded();
    return g_fp_read_asset;
}

fn audio_record_start(path: const u8[:], max_sec: i32) -> bool {
    ensure_loaded();
    if g_fp_rec_start == 0 || path.len == 0 || path.len > 512 { return false; }
    return fn_rec_start(g_fp_rec_start, ffi::slice_ptr(path), path.len as! i32, max_sec) != 0;
}

fn audio_record_stop() -> bool {
    ensure_loaded();
    if g_fp_rec_stop == 0 { return false; }
    return fn_i32_ret(g_fp_rec_stop) != 0;
}

fn audio_play(path: const u8[:]) -> bool {
    ensure_loaded();
    if g_fp_audio_play == 0 || path.len == 0 || path.len > 512 { return false; }
    return fn_ptr_len_i32(g_fp_audio_play, ffi::slice_ptr(path), path.len as! i32) != 0;
}

fn audio_finished() -> bool {
    ensure_loaded();
    return g_fp_audio_active != 0 && fn_i32_ret(g_fp_audio_active) == 0;
}

fn audio_stop() {
    ensure_loaded();
    if g_fp_audio_stop != 0 { fn_void(g_fp_audio_stop); }
}

fn notify(id: i32, title: const u8[:], body: const u8[:]) {
    ensure_loaded();
    if g_fp_notify == 0 { return; }
    let tl = if title.len > 128 { 128 } else { title.len };
    let bl = if body.len > 512 { 512 } else { body.len };
    let tp = if tl > 0 { ffi::slice_ptr(title) } else { 0 };
    let bp = if bl > 0 { ffi::slice_ptr(body) } else { 0 };
    fn_notify(g_fp_notify, if id < 1 { 1 } else { id }, tp, tl as! i32, bp, bl as! i32);
}

fn request_permission(perm_id: i32) {
    ensure_loaded();
    if g_fp_req_perm != 0 && perm_id >= 1 && perm_id <= 4 { fn_i32_void(g_fp_req_perm, perm_id); }
}

fn http_request(method: const u8[:], url: const u8[:], ctype: const u8[:], body: const u8[:],
                auth: const u8[:], max_bytes: i32, status_out: i32&, resp_out: u8[>..]&) -> bool {
    status_out = 0;
    resp_out.clear();
    ensure_loaded();
    if g_fp_http_req == 0 || method.len == 0 || url.len == 0 { return false; }
    let cap = if max_bytes <= 0 { 262144 } else if max_bytes > 52428800 { 52428800 } else { max_bytes };
    var buf: u8[>..] = [];
    buf.resize(cap as i64, 0);
    let sp = ffi::alloc(4);
    if sp == 0 { return false; }
    defer ffi::free(sp);
    ffi::store_i32(sp, 0);
    let n = fn_http_req(
        g_fp_http_req,
        ffi::slice_ptr(method), method.len as! i32,
        ffi::slice_ptr(url), url.len as! i32,
        if ctype.len > 0 { ffi::slice_ptr(ctype) } else { 0 }, ctype.len as! i32,
        if body.len > 0 { ffi::slice_ptr(body) } else { 0 }, body.len as! i32,
        if auth.len > 0 { ffi::slice_ptr(auth) } else { 0 }, auth.len as! i32,
        ffi::slice_ptr(buf[..]), cap, sp
    );
    status_out = ffi::load_i32(sp);
    if n < 0 { return false; }
    if n > 0 {
        let take = if n > cap { cap } else { n };
        resp_out.append(buf[..take]);
    }
    return true;
}

fn audio_level() -> i32 {
    ensure_loaded();
    if g_fp_audio_level == 0 { return 0; }
    return fn_i32_ret(g_fp_audio_level);
}

const PHOTO_SAVE: i32 = 1;
const PHOTO_COPY: i32 = 2;
const PHOTO_SHARE: i32 = 3;

extern ptr fn fn_photo(fp: u64, data: u64, size: i32, action: i32) -> i32;

fn export_photo(bytes: const u8[:], action: i32) -> bool {
    ensure_loaded();
    if !mobile_nav::valid_photo_action(action,bytes.len) || g_fp_photo == 0 { return false; }
    return fn_photo(g_fp_photo,ffi::slice_ptr(bytes),bytes.len as! i32,action) != 0;
}

fn save_image(bytes: const u8[:]) -> bool {
    ensure_loaded();
    if g_fp_save_image == 0 || bytes.len == 0 || bytes.len > 52428800 { return false; }
    return fn_ptr_len_i32(g_fp_save_image, ffi::slice_ptr(bytes), bytes.len as! i32) != 0;
}

fn share_file(path: const u8[:], mime: const u8[:] = "*/*") -> bool {
    ensure_loaded();
    if g_fp_share_file == 0 || path.len == 0 || path.len > 512 { return false; }
    return fn_share_file(
        g_fp_share_file,
        ffi::slice_ptr(path), path.len as! i32,
        if mime.len > 0 { ffi::slice_ptr(mime) } else { 0 }, mime.len as! i32
    ) != 0;
}

fn set_badge(count: i32) {
    ensure_loaded();
    if g_fp_set_badge != 0 { fn_i32_void(g_fp_set_badge, if count < 0 { 0 } else { count }); }
}

fn download_progress(dl_out: i64&, tot_out: i64&) {
    dl_out = 0;
    tot_out = 0;
    ensure_loaded();
    if g_fp_dl_prog == 0 { return; }
    let mem = ffi::alloc(16);
    if mem == 0 { return; }
    defer ffi::free(mem);
    ffi::store_i64(mem, 0);
    ffi::store_i64(mem + 8, 0);
    fn_dl_prog(g_fp_dl_prog, mem, mem + 8);
    dl_out = ffi::load_i64(mem);
    tot_out = ffi::load_i64(mem + 8);
}

// Returns 1 if PackageInstaller launched, 2 if Android opened Unknown Sources settings (auto-resumes on return), 0 on failure.
fn install_apk(path: const u8[:]) -> i32 {
    ensure_loaded();
    if g_fp_inst_apk == 0 || path.len == 0 || path.len > 512 { return 0; }
    return fn_ptr_len_i32(g_fp_inst_apk, ffi::slice_ptr(path), path.len as! i32);
}

fn primary_abi(out: u8[>..]&) -> bool {
    out.clear();
    ensure_loaded();
    if g_fp_prim_abi == 0 { return false; }
    var buf: u8[>..] = [];
    buf.resize(64, 0);
    let n = fn_ptr_len_i32(g_fp_prim_abi, ffi::slice_ptr(buf[..]), 64);
    if n <= 0 { return false; }
    let take = if n > 64 { 64 } else { n };
    out.append(buf[..take]);
    return true;
}

fn document(path: const u8[:], name: const u8[:], action: i32) -> bool {
    ensure_loaded();
    if g_fp_document == 0 || path.len == 0 || path.len > 512 || name.len == 0 || name.len > 255 { return false; }
    return fn_document(g_fp_document,ffi::slice_ptr(path),path.len as! i32,ffi::slice_ptr(name),name.len as! i32,action) != 0;
}
