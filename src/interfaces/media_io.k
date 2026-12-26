// KChat Client Interface Layer: Hardware-Accelerated Native Image I/O & Clipboard PNG/TIFF Bridge.
// Uses macOS ImageIO + CoreGraphics for 50-100x faster PNG/JPEG/TIFF/HEIC decode & PNG encode,
// with pure-K PNG/JPEG fallback on Windows and Linux.

namespace media_io;

import std;
import os;
import src.interfaces.host_platform;
import ffi;
import kgpui;
import kgpui.macos;

struct CGRect { x: f64, y: f64, w: f64, h: f64 }

extern ptr fn cf_data_create(fp: u64, alloc: u64, bytes: u64, len: i64) -> u64;
extern ptr fn cf_data_create_mutable(fp: u64, alloc: u64, cap: i64) -> u64;
extern ptr fn cf_data_get_len(fp: u64, data: u64) -> i64;
extern ptr fn cf_data_get_ptr(fp: u64, data: u64) -> u64;
extern ptr fn cf_str_create_cstr(fp: u64, alloc: u64, cstr: u64, enc: u32) -> u64;
extern ptr fn cf_release(fp: u64, obj: u64);

extern ptr fn iio_src_create(fp: u64, data: u64, opts: u64) -> u64;
extern ptr fn iio_src_img(fp: u64, src: u64, idx: u64, opts: u64) -> u64;
extern ptr fn iio_dst_create(fp: u64, data: u64, uti: u64, count: u64, opts: u64) -> u64;
extern ptr fn iio_dst_add(fp: u64, dst: u64, img: u64, props: u64);
extern ptr fn iio_dst_fin(fp: u64, dst: u64) -> u8;

extern ptr fn cg_img_dim(fp: u64, img: u64) -> u64;
extern ptr fn cg_cs_rgb(fp: u64) -> u64;
extern ptr fn cg_release(fp: u64, obj: u64);
extern ptr fn cg_bmp_ctx(fp: u64, data: u64, w: u64, h: u64, bpc: u64, bpr: u64, cs: u64, info: u32) -> u64;
extern ptr fn cg_ctx_interp(fp: u64, ctx: u64, q: i32);
extern ptr fn cg_ctx_draw_img(fp: u64, ctx: u64, rect: CGRect, img: u64);
extern ptr fn cg_dp_create(fp: u64, info: u64, data: u64, size: u64, rel_cb: u64) -> u64;
extern ptr fn cg_img_create(fp: u64, w: u64, h: u64, bpc: u64, bpp: u64, bpr: u64, cs: u64, info: u32,
                            provider: u64, decode: u64, interp: u8, intent: i32) -> u64;

extern ptr fn win_fn0(fp: u64) -> u64;
extern ptr fn win_fn1_u64(fp: u64, a0: u64) -> u64;
extern ptr fn win_fn1_u32(fp: u64, a0: u32) -> u64;
extern ptr fn win_fn2_u32_u64(fp: u64, a0: u32, a1: u64) -> u64;

struct AppleImgApi {
    checked:       bool = false,
    ready:         bool = false,
    cf_data:       u64  = 0,
    cf_mdata:      u64  = 0,
    cf_len:        u64  = 0,
    cf_ptr:        u64  = 0,
    cf_str:        u64  = 0,
    cf_rel:        u64  = 0,
    src_create:    u64  = 0,
    src_img:       u64  = 0,
    dst_create:    u64  = 0,
    dst_add:       u64  = 0,
    dst_fin:       u64  = 0,
    img_w:         u64  = 0,
    img_h:         u64  = 0,
    cs_rgb:        u64  = 0,
    cs_rel:        u64  = 0,
    bmp_ctx:       u64  = 0,
    ctx_interp:    u64  = 0,
    ctx_draw:      u64  = 0,
    ctx_rel:       u64  = 0,
    img_rel:       u64  = 0,
    dp_create:     u64  = 0,
    dp_rel:        u64  = 0,
    img_create:    u64  = 0,
}

var apple_api = AppleImgApi { .. };

fn ensure_apple_api() -> bool {
    if apple_api.checked { return apple_api.ready; }
    apple_api.checked = true;
    if !host_platform::is_macos() { return false; }
    let cf = ffi::dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation");
    let cg = ffi::dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics");
    let iio = ffi::dlopen("/System/Library/Frameworks/ImageIO.framework/ImageIO");
    if cf == 0 || cg == 0 || iio == 0 { return false; }
    apple_api.cf_data    = ffi::dlsym(cf, "CFDataCreate");
    apple_api.cf_mdata   = ffi::dlsym(cf, "CFDataCreateMutable");
    apple_api.cf_len     = ffi::dlsym(cf, "CFDataGetLength");
    apple_api.cf_ptr     = ffi::dlsym(cf, "CFDataGetBytePtr");
    apple_api.cf_str     = ffi::dlsym(cf, "CFStringCreateWithCString");
    apple_api.cf_rel     = ffi::dlsym(cf, "CFRelease");
    apple_api.src_create = ffi::dlsym(iio, "CGImageSourceCreateWithData");
    apple_api.src_img    = ffi::dlsym(iio, "CGImageSourceCreateImageAtIndex");
    apple_api.dst_create = ffi::dlsym(iio, "CGImageDestinationCreateWithData");
    apple_api.dst_add    = ffi::dlsym(iio, "CGImageDestinationAddImage");
    apple_api.dst_fin    = ffi::dlsym(iio, "CGImageDestinationFinalize");
    apple_api.img_w      = ffi::dlsym(cg, "CGImageGetWidth");
    apple_api.img_h      = ffi::dlsym(cg, "CGImageGetHeight");
    apple_api.cs_rgb     = ffi::dlsym(cg, "CGColorSpaceCreateDeviceRGB");
    apple_api.cs_rel     = ffi::dlsym(cg, "CGColorSpaceRelease");
    apple_api.bmp_ctx    = ffi::dlsym(cg, "CGBitmapContextCreate");
    apple_api.ctx_interp = ffi::dlsym(cg, "CGContextSetInterpolationQuality");
    apple_api.ctx_draw   = ffi::dlsym(cg, "CGContextDrawImage");
    apple_api.ctx_rel    = ffi::dlsym(cg, "CGContextRelease");
    apple_api.img_rel    = ffi::dlsym(cg, "CGImageRelease");
    apple_api.dp_create  = ffi::dlsym(cg, "CGDataProviderCreateWithData");
    apple_api.dp_rel     = ffi::dlsym(cg, "CGDataProviderRelease");
    apple_api.img_create = ffi::dlsym(cg, "CGImageCreate");
    apple_api.ready = apple_api.cf_data != 0 && apple_api.cf_mdata != 0 && apple_api.cf_len != 0 &&
        apple_api.cf_ptr != 0 && apple_api.cf_str != 0 && apple_api.cf_rel != 0 &&
        apple_api.src_create != 0 && apple_api.src_img != 0 && apple_api.dst_create != 0 &&
        apple_api.dst_add != 0 && apple_api.dst_fin != 0 && apple_api.img_w != 0 &&
        apple_api.img_h != 0 && apple_api.cs_rgb != 0 && apple_api.cs_rel != 0 &&
        apple_api.bmp_ctx != 0 && apple_api.ctx_draw != 0 && apple_api.ctx_rel != 0 &&
        apple_api.img_rel != 0 && apple_api.dp_create != 0 && apple_api.dp_rel != 0 &&
        apple_api.img_create != 0;
    return apple_api.ready;
}

fn unpremultiply_rgba(rgba: u8[:]) {
    var i: i64 = 0;
    while i + 3 < rgba.len {
        let a: i64 = rgba[i + 3];
        if a > 0 && a < 255 {
            var r = (rgba[i] as i64) * 255 / a;
            var g = (rgba[i + 1] as i64) * 255 / a;
            var b = (rgba[i + 2] as i64) * 255 / a;
            if r > 255 { r = 255; }
            if g > 255 { g = 255; }
            if b > 255 { b = 255; }
            rgba[i] = r as! u8;
            rgba[i + 1] = g as! u8;
            rgba[i + 2] = b as! u8;
        }
        i += 4;
    }
}

fn downscale_rgba(src: const u8[:], sw: i64, sh: i64, max_dim: i64, dst: u8[>..<]&) -> i64, i64 {
    if sw <= 0 || sh <= 0 || max_dim <= 0 || (sw <= max_dim && sh <= max_dim) {
        dst.clear();
        dst.append(src);
        return sw, sh;
    }
    let longest = if sw > sh { sw } else { sh };
    var dw = (sw * max_dim + longest / 2) / longest;
    var dh = (sh * max_dim + longest / 2) / longest;
    if dw < 1 { dw = 1; }
    if dh < 1 { dh = 1; }
    dst.resize(dw * dh * 4, 0);
    for y in dh {
        let sy = (2 * y + 1) * sh / (2 * dh);
        let row_off = sy * sw;
        let dst_row = y * dw;
        for x in dw {
            let sx = (2 * x + 1) * sw / (2 * dw);
            let si = (row_off + sx) * 4;
            let di = (dst_row + x) * 4;
            dst[di]     = src[si];
            dst[di + 1] = src[si + 1];
            dst[di + 2] = src[si + 2];
            dst[di + 3] = src[si + 3];
        }
    }
    return dw, dh;
}

// Decodes PNG/JPEG/TIFF/HEIC/WebP into straight RGBA8, optionally downscaling so max(w, h) <= max_dim.
fn decode_image_fast(rgba: u8[>..<]&, bytes: const u8[:], max_dim: i64 = 1600) -> i64, i64, bool {
    rgba.clear();
    if bytes.len == 0 { return 0, 0, false; }
    if ensure_apple_api() {
        let cfdata = cf_data_create(apple_api.cf_data, 0, ffi::slice_ptr(bytes), bytes.len);
        if cfdata != 0 {
            defer cf_release(apple_api.cf_rel, cfdata);
            let src = iio_src_create(apple_api.src_create, cfdata, 0);
            if src != 0 {
                defer cf_release(apple_api.cf_rel, src);
                let img = iio_src_img(apple_api.src_img, src, 0, 0);
                if img != 0 {
                    defer cg_release(apple_api.img_rel, img);
                    let sw = cg_img_dim(apple_api.img_w, img) as! i64;
                    let sh = cg_img_dim(apple_api.img_h, img) as! i64;
                    if sw > 0 && sh > 0 && sw <= 16384 && sh <= 16384 {
                        var dw = sw;
                        var dh = sh;
                        if max_dim > 0 && (sw > max_dim || sh > max_dim) {
                            let longest = if sw > sh { sw } else { sh };
                            dw = (sw * max_dim + longest / 2) / longest;
                            dh = (sh * max_dim + longest / 2) / longest;
                            if dw < 1 { dw = 1; }
                            if dh < 1 { dh = 1; }
                        }
                        let cs = cg_cs_rgb(apple_api.cs_rgb);
                        if cs != 0 {
                            defer cg_release(apple_api.cs_rel, cs);
                            rgba.resize(dw * dh * 4, 0);
                            // kCGImageAlphaPremultipliedLast (1) | kCGBitmapByteOrder32Big (0)
                            let ctx = cg_bmp_ctx(apple_api.bmp_ctx, ffi::slice_ptr(rgba[..]), dw as u64, dh as u64, 8, (dw * 4) as u64, cs, 1);
                            if ctx != 0 {
                                defer cg_release(apple_api.ctx_rel, ctx);
                                if apple_api.ctx_interp != 0 {
                                    cg_ctx_interp(apple_api.ctx_interp, ctx, 3); // kCGInterpolationHigh
                                }
                                cg_ctx_draw_img(apple_api.ctx_draw, ctx, CGRect { 0.0, 0.0, dw, dh }, img);
                                unpremultiply_rgba(rgba[..]);
                                return dw, dh, true;
                            }
                            rgba.clear();
                        }
                    }
                }
            }
        }
    }
    var raw: u8[>..<] = [];
    var w: i64 = 0;
    var h: i64 = 0;
    var ok = false;
    if starts_with(bytes, "\x89PNG") {
        let pw, ph, pok = kgpui::decode_png(raw, bytes);
        w = pw; h = ph; ok = pok;
    } else {
        let jw, jh, jok = kgpui::decode_jpeg(raw, bytes);
        w = jw; h = jh; ok = jok;
    }
    if !ok || w <= 0 || h <= 0 { return 0, 0, false; }
    if max_dim > 0 && (w > max_dim || h > max_dim) {
        let dw, dh = downscale_rgba(raw[..], w, h, max_dim, rgba);
        return dw, dh, true;
    }
    rgba.append(raw[..]);
    return w, h, true;
}

// ---- Pure-K PNG fallback encoder (zlib stored blocks + CRC32 + Adler32) ----

fn push_u32_be(out: u8[>..]&, v: u32) {
    out.push(((v >> 24) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push((v & 0xff) as! u8);
}

fn crc32_slice(data: const u8[:]) -> u32 {
    var crc: u32 = 0xffffffff;
    for b in data {
        crc = crc ^ b;
        for _ in 8 {
            if (crc & 1) != 0 { crc = (crc >> 1) ^ 0xedb88320; }
            else { crc = crc >> 1; }
        }
    }
    return crc ^ 0xffffffff;
}

fn append_png_chunk(out: u8[>..]&, tag: const u8[:], payload: const u8[:]) {
    push_u32_be(out, payload.len as! u32);
    let start = out.len;
    out.append(tag);
    out.append(payload);
    let crc = crc32_slice(out[start..]);
    push_u32_be(out, crc);
}

fn encode_png_pure(rgba: const u8[:], w: i64, h: i64, out: u8[>..]&) -> bool {
    out.clear();
    if w <= 0 || h <= 0 || rgba.len != w * h * 4 { return false; }
    out.append("\x89PNG\r\n\x1a\n");
    var ihdr: u8[>..] = [];
    push_u32_be(ihdr, w as! u32);
    push_u32_be(ihdr, h as! u32);
    ihdr.push(8); // bit depth
    ihdr.push(6); // RGBA
    ihdr.push(0); // deflate
    ihdr.push(0); // filter
    ihdr.push(0); // non-interlaced
    append_png_chunk(out, "IHDR", ihdr[..]);

    let row_bytes = w * 4;
    let raw_len = h * (1 + row_bytes);
    var raw: u8[>..] = [];
    raw.resize(raw_len, 0);
    var adler_a: u32 = 1;
    var adler_b: u32 = 0;
    for y in h {
        let dst_off = y * (1 + row_bytes);
        raw[dst_off] = 0; // filter None
        adler_a = (adler_a + 0) % 65521;
        adler_b = (adler_b + adler_a) % 65521;
        let src_off = y * row_bytes;
        for x in row_bytes {
            let b = rgba[src_off + x];
            raw[dst_off + 1 + x] = b;
            adler_a = (adler_a + b) % 65521;
            adler_b = (adler_b + adler_a) % 65521;
        }
    }

    var zbuf: u8[>..] = [];
    zbuf.push(0x78); // zlib CMF
    zbuf.push(0x01); // zlib FLG (no preset dict, FCHECK valid)
    var pos: i64 = 0;
    while pos < raw.len {
        let rem = raw.len - pos;
        let blk = if rem > 65535 { 65535 } else { rem };
        let fin: u8 = if pos + blk >= raw.len { 1 } else { 0 };
        zbuf.push(fin);
        let blen: u32 = blk as! u32;
        let nlen: u32 = blen ^ 0xffff;
        zbuf.push((blen & 0xff) as! u8);
        zbuf.push(((blen >> 8) & 0xff) as! u8);
        zbuf.push((nlen & 0xff) as! u8);
        zbuf.push(((nlen >> 8) & 0xff) as! u8);
        zbuf.append(raw[pos..pos + blk]);
        pos += blk;
    }
    push_u32_be(zbuf, (adler_b << 16) | adler_a);
    append_png_chunk(out, "IDAT", zbuf[..]);
    append_png_chunk(out, "IEND", "");
    return true;
}

// Encodes straight RGBA8 pixels to compressed PNG (ImageIO on macOS, pure-K fallback elsewhere).
fn encode_png_fast(rgba: const u8[:], w: i64, h: i64, out: u8[>..]&) -> bool {
    out.clear();
    if w <= 0 || h <= 0 || rgba.len != w * h * 4 { return false; }
    if ensure_apple_api() {
        let cs = cg_cs_rgb(apple_api.cs_rgb);
        if cs != 0 {
            defer cg_release(apple_api.cs_rel, cs);
            let dp = cg_dp_create(apple_api.dp_create, 0, ffi::slice_ptr(rgba), rgba.len as u64, 0);
            if dp != 0 {
                defer cg_release(apple_api.dp_rel, dp);
                // kCGImageAlphaLast (3) = straight RGBA8
                let cimg = cg_img_create(apple_api.img_create, w as u64, h as u64, 8, 32, (w * 4) as u64, cs, 3, dp, 0, 0, 0);
                if cimg != 0 {
                    defer cg_release(apple_api.img_rel, cimg);
                    let mdata = cf_data_create_mutable(apple_api.cf_mdata, 0, 0);
                    if mdata != 0 {
                        defer cf_release(apple_api.cf_rel, mdata);
                        var uti_c: u8[>..] = [];
                        uti_c.append("public.png");
                        uti_c.push(0);
                        let uti = cf_str_create_cstr(apple_api.cf_str, 0, ffi::slice_ptr(uti_c[..]), 0x08000100);
                        if uti != 0 {
                            defer cf_release(apple_api.cf_rel, uti);
                            let dst = iio_dst_create(apple_api.dst_create, mdata, uti, 1, 0);
                            if dst != 0 {
                                defer cf_release(apple_api.cf_rel, dst);
                                iio_dst_add(apple_api.dst_add, dst, cimg, 0);
                                if iio_dst_fin(apple_api.dst_fin, dst) != 0 {
                                    let n = cf_data_get_len(apple_api.cf_len, mdata);
                                    let ptr = cf_data_get_ptr(apple_api.cf_ptr, mdata);
                                    if n > 0 && ptr != 0 {
                                        out.resize(n, 0);
                                        for i in n { out[i] = ffi::load_u8(ptr + (i as u64)); }
                                        return true;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    return encode_png_pure(rgba, w, h, out);
}

// Reads PNG, JPEG, or TIFF (converted to PNG via ImageIO) from macOS general pasteboard.
fn read_macos_pasteboard_tiff_as_png(out: u8[>..]&) -> bool {
    out.clear();
    if !macos::load_appkit() || !ensure_apple_api() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let pb = macos::get(macos::cls("NSPasteboard"), "generalPasteboard");
    if pb == 0 { return false; }
    var tiff_c: u8[>..] = [];
    tiff_c.append("public.tiff");
    tiff_c.push(0);
    let uti_tiff = cf_str_create_cstr(apple_api.cf_str, 0, ffi::slice_ptr(tiff_c[..]), 0x08000100);
    if uti_tiff == 0 { return false; }
    defer cf_release(apple_api.cf_rel, uti_tiff);
    let nsdata = macos::call(pb, "dataForType:", uti_tiff);
    if nsdata == 0 { return false; }
    let n = macos::get(nsdata, "length") as! i64;
    let ptr = macos::get(nsdata, "bytes");
    if n <= 0 || n > 32 * 1024 * 1024 || ptr == 0 { return false; }
    var raw_tiff: u8[>..] = [];
    raw_tiff.resize(n, 0);
    for i in n { raw_tiff[i] = ffi::load_u8(ptr + (i as u64)); }
    var rgba: u8[>..<] = [];
    let w, h, ok = decode_image_fast(rgba, raw_tiff[..], 2400);
    if !ok || w <= 0 || h <= 0 { return false; }
    return encode_png_fast(rgba[..], w, h, out);
}

// Writes PNG image bytes to the native OS clipboard (macOS NSPasteboard / Windows PNG clipboard).
fn write_clipboard_png(png_bytes: const u8[:]) -> bool {
    if png_bytes.len == 0 { return false; }
    if macos::load_appkit() {
        var board = macos::Pasteboard { .. };
        if !board.open(macos::BoardKind.General) { return false; }
        defer board.close();
        var item = kgpui::ClipboardItem { .. };
        if !item.add_entry(kgpui::ClipboardKind.Png, png_bytes) { return false; }
        return board.write_item(item);
    }
    var hos: u8[>..] = [];
    if host_os(hos) && hos[..] == "windows" {
        let usr32 = ffi::dlopen("user32.dll");
        let k32 = ffi::dlopen("kernel32.dll");
        if usr32 == 0 || k32 == 0 {
            if usr32 != 0 { ffi::dlclose(usr32); }
            if k32 != 0 { ffi::dlclose(k32); }
            return false;
        }
        defer { ffi::dlclose(usr32); ffi::dlclose(k32); };
        let p_reg = ffi::dlsym(usr32, "RegisterClipboardFormatA");
        let p_open = ffi::dlsym(usr32, "OpenClipboard");
        let p_empty = ffi::dlsym(usr32, "EmptyClipboard");
        let p_set = ffi::dlsym(usr32, "SetClipboardData");
        let p_close = ffi::dlsym(usr32, "CloseClipboard");
        let p_alloc = ffi::dlsym(k32, "GlobalAlloc");
        let p_lock = ffi::dlsym(k32, "GlobalLock");
        let p_unlock = ffi::dlsym(k32, "GlobalUnlock");
        let p_free = ffi::dlsym(k32, "GlobalFree");
        if p_reg == 0 || p_open == 0 || p_empty == 0 || p_set == 0 || p_close == 0 ||
           p_alloc == 0 || p_lock == 0 || p_unlock == 0 || p_free == 0 { return false; }
        var fmt_name: u8[>..] = [];
        fmt_name.append("PNG");
        fmt_name.push(0);
        let fmt = win_fn1_u64(p_reg, ffi::slice_ptr(fmt_name[..])) as! u32;
        if fmt == 0 { return false; }
        if win_fn1_u64(p_open, 0) == 0 { return false; }
        defer { let _ = win_fn0(p_close); };
        let _ = win_fn0(p_empty);
        let hmem = win_fn2_u32_u64(p_alloc, 0x0002, png_bytes.len as u64); // GMEM_MOVEABLE
        if hmem == 0 { return false; }
        let ptr = win_fn1_u64(p_lock, hmem);
        if ptr == 0 { let _ = win_fn1_u64(p_free, hmem); return false; }
        for i in png_bytes.len { ffi::store_u8(ptr + (i as u64), png_bytes[i]); }
        let _ = win_fn1_u64(p_unlock, hmem);
        if win_fn2_u32_u64(p_set, fmt, hmem) == 0 {
            let _ = win_fn1_u64(p_free, hmem);
            return false;
        }
        return true;
    }
    return false;
}
