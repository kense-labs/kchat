// Pure-K JSON helpers for KChat HTTP API & message payload encoding/decoding.

namespace json_codec;

import std;
import json;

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

// Parse `{ "code": 0, "msg": "...", "data": ... }` envelope and validate code == 0.
fn check_envelope(body: const u8[:], err_out: u8[>..]&) -> bool {
    err_out.clear();
    if body.len == 0 {
        err_out.append("empty response body");
        return false;
    }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root {
        err_out.append("invalid JSON: ");
        err_out.append(perr[..]);
        return false;
    }
    let code = j_i64(root, "code", -1);
    if code != 0 {
        var msg: u8[>..] = [];
        j_str_def(root, "msg", "request failed", msg);
        err_out.append(msg[..]);
        err_out.append(" (code ");
        format(err_out, code);
        err_out.push(')');
        return false;
    }
    return true;
}

// Extract nested `data.<key>` string from envelope.
fn data_str(body: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return false; }
    let data = json::member(root, "data");
    if !data { return false; }
    let n = json::member(data, key);
    let s, ok = json::as_string(n);
    if !ok { return false; }
    var tmp: u8[>..] = [];
    tmp.append(s);
    out.clear();
    out.append(tmp[..]);
    return true;
}

fn data_i64(body: const u8[:], key: const u8[:], def: i64) -> i64 {
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return def; }
    let data = json::member(root, "data");
    if !data { return def; }
    return j_i64(data, key, def);
}
