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
