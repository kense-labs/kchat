// KChat Infrastructure Layer: Dual-Transport HTTP/HTTPS Request Bridge.
// On Desktop, routes every request directly to K stdlib `http::request`.
// On Android (where Bionic blocks dlopen("libssl.so") and lacks /etc/ssl/certs),
// routes `https://` requests through the Android host's native HttpURLConnection
// (full TLS 1.3 + Android system CA store) while keeping `http://` on pure-K sockets.

namespace http_bridge;

import std;
import ffi;
import http.client;

extern ptr fn fn_mobile_http(fp: u64, mp: u64, ml: i32, up: u64, ul: i32,
                             cp: u64, cl: i32, bp: u64, bl: i32, ap: u64, al: i32,
                             ob: u64, oc: i32, os: u64) -> i32;

var g_mobile_http_fn: u64 = 0;

fn set_mobile_http(fp: u64) {
    g_mobile_http_fn = fp;
}

fn has_mobile_http() -> bool {
    return g_mobile_http_fn != 0;
}

fn ascii_lower(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    return b;
}

fn extract_header_ci(headers: const u8[:], name_lower: const u8[:], out: u8[>..]&) {
    out.clear();
    if headers.len == 0 || name_lower.len == 0 { return; }
    var pos: i64 = 0;
    while pos < headers.len {
        var end = pos;
        while end < headers.len && headers[end] != '\n' { end += 1; }
        var le = end;
        if le > pos && headers[le - 1] == '\r' { le -= 1; }
        if le - pos > name_lower.len {
            var matched = true;
            for i in name_lower.len {
                if ascii_lower(headers[pos + i]) != name_lower[i] {
                    matched = false;
                    break;
                }
            }
            if matched && headers[pos + name_lower.len] == ':' {
                let val = trim(headers[pos + name_lower.len + 1..le]);
                if val.len > 0 {
                    out.append(val);
                    return;
                }
            }
        }
        pos = end + 1;
    }
}

// Pack Authorization + KChat custom headers into the single ABI `auth` slot using ASCII RS (0x1e)
// when custom headers are present, keeping plain Authorization 100% compatible with older hosts.
fn pack_mobile_headers(headers: const u8[:], out: u8[>..]&) {
    out.clear();
    var auth: u8[>..] = [];
    var app: u8[>..] = [];
    var tok: u8[>..] = [];
    extract_header_ci(headers, "authorization", auth);
    extract_header_ci(headers, "x-kchat-app", app);
    extract_header_ci(headers, "x-kchat-token", tok);
    if app.len == 0 && tok.len == 0 {
        out.append(auth[..]);
        return;
    }
    if auth.len > 0 {
        out.push(0x1e);
        out.append("Authorization: ");
        out.append(auth[..]);
    }
    if app.len > 0 {
        out.push(0x1e);
        out.append("x-kchat-app: ");
        out.append(app[..]);
    }
    if tok.len > 0 {
        out.push(0x1e);
        out.append("x-kchat-token: ");
        out.append(tok[..]);
    }
}

fn request(req: const http::Request&, resp: http::Response&, err: u8[>..]&) -> bool {
    if g_mobile_http_fn != 0 && starts_with(req.url[..], "https://") {
        resp.status = 0;
        resp.location.clear();
        resp.body.clear();
        err.clear();
        var ctype: u8[>..] = [];
        var auth: u8[>..] = [];
        extract_header_ci(req.headers[..], "content-type", ctype);
        pack_mobile_headers(req.headers[..], auth);
        let raw_cap = if req.max_response_bytes <= 0 { 262144 }
            else if req.max_response_bytes > 16777216 { 16777216 }
            else { req.max_response_bytes };
        let cap: i32 = raw_cap as! i32;
        var buf: u8[>..] = [];
        buf.resize(cap as i64, 0);
        let sp = ffi::alloc(4);
        if sp == 0 {
            err.append("mobile HTTPS out of memory");
            return false;
        }
        defer ffi::free(sp);
        ffi::store_i32(sp, 0);
        let n = fn_mobile_http(
            g_mobile_http_fn,
            ffi::slice_ptr(req.method[..]), req.method.len as! i32,
            ffi::slice_ptr(req.url[..]), req.url.len as! i32,
            if ctype.len > 0 { ffi::slice_ptr(ctype[..]) } else { 0 }, ctype.len as! i32,
            if req.body.len > 0 { ffi::slice_ptr(req.body[..]) } else { 0 }, req.body.len as! i32,
            if auth.len > 0 { ffi::slice_ptr(auth[..]) } else { 0 }, auth.len as! i32,
            ffi::slice_ptr(buf[..]), cap, sp
        );
        let status = ffi::load_i32(sp);
        resp.status = status;
        if n < 0 || status <= 0 {
            err.append("Mobile HTTPS request failed");
            return false;
        }
        if n > 0 {
            let take = if n > cap { cap } else { n };
            resp.body.append(buf[..take]);
        }
        return true;
    }
    return http::request(req, resp, err);
}
