// KChat Server Interfaces Layer: HTTP CORS Headers, JSON Response Envelopes & KChat Header Helpers.

namespace http_envelope;

import std;
import json;
import kboot_http;

fn cors_headers(req: const kboot_http::Request&, resp: kboot_http::Response&) {
    let origin = trim(kboot_http::req_header(req, "Origin"));
    if origin.len > 0 {
        kboot_http::resp_set_header(resp, "Access-Control-Allow-Origin", origin);
        kboot_http::resp_set_header(resp, "Vary", "Origin");
    } else {
        kboot_http::resp_set_header(resp, "Access-Control-Allow-Origin", "*");
    }
    kboot_http::resp_set_header(resp, "Access-Control-Allow-Credentials", "true");
    kboot_http::resp_set_header(resp, "Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS");
    let req_hdrs = trim(kboot_http::req_header(req, "Access-Control-Request-Headers"));
    if req_hdrs.len > 0 {
        kboot_http::resp_set_header(resp, "Access-Control-Allow-Headers", req_hdrs);
    } else {
        kboot_http::resp_set_header(resp, "Access-Control-Allow-Headers",
            "Content-Type, Content-Length, Authorization, X-Requested-With, X-KChat-App, X-KChat-Token, X-KChat-Nonce, X-KChat-Timestamp, X-KChat-Signature, X-KChat-Platform");
    }
    kboot_http::resp_set_header(resp, "Access-Control-Expose-Headers", "Content-Length, Content-Type, X-KChat-Request-Id");
    kboot_http::resp_set_header(resp, "Access-Control-Max-Age", "86400");
}

fn ok_json(resp: kboot_http::Response&, data_json: const u8[:]) {
    var out: u8[>..] = [];
    out.append("{\"code\":0,\"msg\":\"success\",\"data\":");
    out.append(data_json);
    out.push('}');
    kboot_http::resp_json(resp, 200, out[..]);
}

fn ok_null(resp: kboot_http::Response&) {
    kboot_http::resp_json(resp, 200, "{\"code\":0,\"msg\":\"success\",\"data\":null}");
}

fn err_json(resp: kboot_http::Response&, http_status: i32, code: i32, msg: const u8[:]) {
    var out: u8[>..] = [];
    out.append("{\"code\":");
    format(out, code);
    out.append(",\"msg\":");
    json::format_string(out, msg);
    out.push('}');
    kboot_http::resp_json(resp, http_status, out[..]);
}

fn header_app(req: const kboot_http::Request&) -> const u8[:] {
    return trim(kboot_http::req_header(req, "x-kchat-app"));
}

fn header_token(req: const kboot_http::Request&) -> const u8[:] {
    return trim(kboot_http::req_header(req, "x-kchat-token"));
}

fn is_safe_host(s: const u8[:]) -> bool {
    if s.len == 0 || s.len > 128 { return false; }
    for b in s {
        let ok = (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9')
                 || b == '.' || b == '-' || b == ':' || b == '[' || b == ']';
        if !ok { return false; }
    }
    return true;
}

fn is_loopback_host(s: const u8[:]) -> bool {
    return starts_with(s, "127.0.0.1:") || s == "127.0.0.1"
        || starts_with(s, "localhost:") || s == "localhost";
}

fn resolve_public_host(req: const kboot_http::Request&, configured: const u8[:], fallback_port: i32, out: u8[>..]&) {
    out.clear();
    var env_host: u8[>..] = [];
    if env("KCHAT_PUBLIC_HOST", env_host) {
        let h = trim(env_host[..]);
        if is_safe_host(h) { out.append(h); return; }
    }
    if configured.len > 0 && configured != "127.0.0.1:9000" {
        out.append(configured);
        return;
    }
    let xf = trim(kboot_http::req_header(req, "X-Forwarded-Host"));
    if is_safe_host(xf) && !is_loopback_host(xf) { out.append(xf); return; }
    let hdr = trim(kboot_http::req_header(req, "Host"));
    if is_safe_host(hdr) && !is_loopback_host(hdr) { out.append(hdr); return; }
    if configured.len > 0 {
        out.append(configured);
    } else {
        format(out, "127.0.0.1:", fallback_port);
    }
}

fn resolve_public_url(req: const kboot_http::Request&, configured: const u8[:], fallback_port: i32, out: u8[>..]&) {
    out.clear();
    var env_url: u8[>..] = [];
    if env("KCHAT_PUBLIC_URL", env_url) {
        var u = trim(env_url[..]);
        while u.len > 0 && u[u.len - 1] == '/' { u = u[0..u.len - 1]; }
        if u.len > 0 { out.append(u); return; }
    }
    if configured.len > 0 && configured != "http://127.0.0.1:9000" {
        var u = trim(configured);
        while u.len > 0 && u[u.len - 1] == '/' { u = u[0..u.len - 1]; }
        out.append(u);
        return;
    }
    let proto = trim(kboot_http::req_header(req, "X-Forwarded-Proto"));
    if proto == "https" { out.append("https://"); } else { out.append("http://"); }
    var host: u8[>..] = [];
    resolve_public_host(req, "", fallback_port, host);
    out.append(host[..]);
}
