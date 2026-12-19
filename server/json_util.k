// JSON parsing/building helpers and JuggleIM HTTP response envelopes.

namespace json_util;

import std;
import json;
import kboot_http;

fn j_str(root: json::Node?, key: const u8[:], out: u8[>..]&) -> bool {
    let n = json::member(root, key);
    let s, ok = json::as_string(n);
    if !ok { return false; }
    out.clear();
    out.append(s);
    return true;
}

fn j_str_def(root: json::Node?, key: const u8[:], def: const u8[:], out: u8[>..]&) {
    if !j_str(root, key, out) {
        out.clear();
        out.append(def);
    }
}

fn j_i64(root: json::Node?, key: const u8[:], def: i64) -> i64 {
    let n = json::member(root, key);
    let v, ok = json::as_i64(n);
    if ok { return v; }
    let s, sok = json::as_string(n);
    if sok && s.len > 0 {
        let pv, pok = parse_int(s);
        if pok { return pv; }
    }
    return def;
}

fn j_bool(root: json::Node?, key: const u8[:], def: bool) -> bool {
    let n = json::member(root, key);
    let v, ok = json::as_bool(n);
    if ok { return v; }
    let iv, iok = json::as_i64(n);
    if iok { return iv != 0; }
    return def;
}

// Stateless JSON body extractors (no json::Node? escapes, zero K §5.1 alias conflicts).
fn body_str(body: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    if body.len == 0 { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return false; }
    let n = json::member(root, key);
    let s, ok = json::as_string(n);
    if !ok { return false; }
    var tmp: u8[>..] = [];
    tmp.append(s);
    out.clear();
    out.append(tmp[..]);
    return true;
}

fn body_str_def(body: const u8[:], key: const u8[:], def: const u8[:], out: u8[>..]&) {
    if !body_str(body, key, out) {
        out.clear();
        out.append(def);
    }
}

fn body_i64(body: const u8[:], key: const u8[:], def: i64) -> i64 {
    if body.len == 0 { return def; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return def; }
    return j_i64(root, key, def);
}

fn body_bool(body: const u8[:], key: const u8[:], def: bool) -> bool {
    if body.len == 0 { return def; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return def; }
    return j_bool(root, key, def);
}

fn body_str_array_nl(body: const u8[:], key: const u8[:], out_nl: u8[>..]&) {
    out_nl.clear();
    if body.len == 0 { return; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return; }
    let arr = json::member(root, key);
    if !arr { return; }
    var tmp: u8[>..] = [];
    json::each(arr) { elem =>
        let s, ok = json::as_string(elem);
        if ok && s.len > 0 {
            if tmp.len > 0 { tmp.push('\n'); }
            tmp.append(s);
        }
    };
    out_nl.append(tmp[..]);
}

fn body_obj_field_array_nl(body: const u8[:], arr_key: const u8[:], field_key: const u8[:], out_nl: u8[>..]&) {
    out_nl.clear();
    if body.len == 0 { return; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return; }
    let arr = json::member(root, arr_key);
    if !arr { return; }
    var tmp: u8[>..] = [];
    json::each(arr) { elem =>
        let fn_node = json::member(elem, field_key);
        let s, ok = json::as_string(fn_node);
        if ok && s.len > 0 {
            if tmp.len > 0 { tmp.push('\n'); }
            tmp.append(s);
        }
    };
    out_nl.append(tmp[..]);
}

fn jb_key(out: u8[>..]&, key: const u8[:], comma: bool) {
    if comma { out.push(','); }
    json::format_string(out, key);
    out.push(':');
}

fn jb_str(out: u8[>..]&, key: const u8[:], val: const u8[:], comma: bool) {
    jb_key(out, key, comma);
    json::format_string(out, val);
}

fn jb_i64(out: u8[>..]&, key: const u8[:], val: i64, comma: bool) {
    jb_key(out, key, comma);
    format(out, val);
}

fn jb_bool(out: u8[>..]&, key: const u8[:], val: bool, comma: bool) {
    jb_key(out, key, comma);
    out.append(if val { "true" } else { "false" });
}

fn jb_raw(out: u8[>..]&, key: const u8[:], raw: const u8[:], comma: bool) {
    jb_key(out, key, comma);
    out.append(raw);
}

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
            "Content-Type, Content-Length, Authorization, X-Requested-With, X-CSRF-Token, X-Token, X-Appid, x-token, x-appkey, x-platform, appkey, nonce, timestamp, signature, version");
    }
    kboot_http::resp_set_header(resp, "Access-Control-Expose-Headers", "Content-Length, Content-Type, X-Token, X-Appid, request-id");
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

fn parse_i64_or(s: const u8[:], def: i64) -> i64 {
    let t = trim(s);
    if t.len == 0 { return def; }
    let v, ok = parse_int(t);
    return if ok { v } else { def };
}
