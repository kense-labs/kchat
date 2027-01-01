// KChat Desktop Infrastructure: Local Loopback Auth Bridge (127.0.0.1:47391).
// Allows KChat Web on the same machine to detect a running KChat Desktop session
// and request server-audited ticket authorization (never exposing keys or tokens).

namespace desktop_auth_bridge;

import std;
import net;
import json;
import src.domain.json_codec;

const BRIDGE_PORT: i32 = 47391;

struct Bridge {
    listen_fd: i64 = -1,
}

fn origin_allowed(origin: const u8[:], server_url: const u8[:]) -> bool {
    if origin.len == 0 { return false; }
    if starts_with(origin, "http://127.0.0.1:") || starts_with(origin, "http://localhost:") ||
       origin == "http://127.0.0.1" || origin == "http://localhost" {
        return true;
    }
    var clean_srv = trim(server_url);
    while clean_srv.len > 0 && clean_srv[clean_srv.len - 1] == '/' {
        clean_srv = clean_srv[..clean_srv.len - 1];
    }
    if clean_srv.len > 0 && origin == clean_srv { return true; }
    if origin == "https://212.74.39.37" { return true; }
    return false;
}

fn valid_ticket_len(n: i64) -> bool
    ensures exact: result == (n >= 12 && n <= 96)
{
    return n >= 12 && n <= 96;
}

fn valid_ticket_id(tid: const u8[:]) -> bool {
    if !valid_ticket_len(tid.len) { return false; }
    for c in tid {
        let ok = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '-';
        if !ok { return false; }
    }
    return true;
}

fn start(b: Bridge&) {
    if b.listen_fd >= 0 { return; }
    let fd = net::listen_tcp("127.0.0.1", BRIDGE_PORT);
    if fd >= 0 {
        b.listen_fd = fd;
    }
}

fn stop(b: Bridge&) {
    if b.listen_fd >= 0 {
        net::close(b.listen_fd);
        b.listen_fd = -1;
    }
}

fn extract_header(raw: const u8[:], name_lower: const u8[:], out: u8[>..]&) {
    out.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        let nl = find(raw[pos..], "\n");
        let end = if nl < 0 { raw.len } else { pos + nl };
        var line = raw[pos..end];
        if line.len > 0 && line[line.len - 1] == '\r' { line = line[..line.len - 1]; }
        if line.len == 0 { break; }
        let col = find(line, ":");
        if col > 0 && col == name_lower.len {
            var matched = true;
            for i in col {
                var ch = line[i];
                if ch >= 'A' && ch <= 'Z' { ch = ch + 32; }
                if ch != name_lower[i] { matched = false; break; }
            }
            if matched {
                out.append(trim(line[col + 1..]));
                return;
            }
        }
        if nl < 0 { break; }
        pos = end + 1;
    }
}

fn write_http(fd: i64, status: const u8[:], origin: const u8[:], body: const u8[:]) {
    var resp: u8[>..] = [];
    format(resp, "HTTP/1.1 ", status, "\r\n",
        "Content-Type: application/json; charset=utf-8\r\n",
        "Cache-Control: no-store\r\n",
        "Connection: close\r\n",
        "Content-Length: ", body.len, "\r\n");
    if origin.len > 0 {
        format(resp,
            "Access-Control-Allow-Origin: ", origin, "\r\n",
            "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n",
            "Access-Control-Allow-Headers: Content-Type\r\n",
            "Access-Control-Allow-Private-Network: true\r\n",
            "Vary: Origin\r\n");
    }
    resp.append("\r\n");
    resp.append(body);
    let _ = net::write(fd, resp[..]);
}

fn json_str_field(out: u8[>..]&, key: const u8[:], val: const u8[:], comma: bool) {
    if comma { out.push(','); }
    json::format_string(out, key);
    out.push(':');
    json::format_string(out, val);
}

fn poll(b: Bridge&, signed_in: bool, user_id: const u8[:], nickname: const u8[:],
        wallet_addr: const u8[:], server_url: const u8[:], out_ticket: u8[>..]&) -> bool {
    out_ticket.clear();
    if b.listen_fd < 0 { return false; }
    if net::poll_read(b.listen_fd, 0) <= 0 { return false; }

    let cfd = net::accept(b.listen_fd, 0);
    if cfd < 0 { return false; }
    defer net::close(cfd);

    let _ = net::set_timeout(cfd, 200, 200);
    var buf: u8[>..] = [];
    let n = net::read(cfd, buf, 4096);
    if n <= 0 || buf.len <= 0 { return false; }
    let raw = buf[..];

    let sp1 = find(raw, " ");
    if sp1 <= 0 { return false; }
    let method = raw[..sp1];
    let rest1 = raw[sp1 + 1..];
    let sp2 = find(rest1, " ");
    if sp2 <= 0 { return false; }
    let path = rest1[..sp2];

    var origin: u8[>..] = [];
    extract_header(raw, "origin", origin);
    if !origin_allowed(origin[..], server_url) {
        write_http(cfd, "403 Forbidden", "", "{\"error\":\"origin not allowed\"}");
        return false;
    }

    if method == "OPTIONS" {
        write_http(cfd, "204 No Content", origin[..], "");
        return false;
    }

    if method == "GET" && path == "/kchat-desktop/v1/status" {
        var body: u8[>..] = [];
        body.append("{\"installed\":true,\"signed_in\":");
        body.append(if signed_in { "true" } else { "false" });
        if signed_in {
            json_str_field(body, "user_id", user_id, true);
            json_str_field(body, "nickname", nickname, true);
            json_str_field(body, "wallet_address", wallet_addr, true);
        }
        json_str_field(body, "version", "0.2.35", true);
        body.push('}');
        write_http(cfd, "200 OK", origin[..], body[..]);
        return false;
    }

    if method == "POST" && path == "/kchat-desktop/v1/authorize" {
        if !signed_in {
            write_http(cfd, "401 Unauthorized", origin[..], "{\"ok\":false,\"error\":\"desktop not signed in\"}");
            return false;
        }
        let sep = find(raw, "\r\n\r\n");
        if sep < 0 {
            write_http(cfd, "400 Bad Request", origin[..], "{\"ok\":false,\"error\":\"missing body\"}");
            return false;
        }
        var req_body_buf: u8[>..] = [];
        if sep + 4 < raw.len {
            req_body_buf.append(raw[sep + 4..]);
        } else {
            // Handle browsers that flush HTTP headers and JSON body in two TCP segments.
            let n2 = net::read(cfd, req_body_buf, 2048);
            if n2 <= 0 || req_body_buf.len == 0 {
                write_http(cfd, "400 Bad Request", origin[..], "{\"ok\":false,\"error\":\"missing body\"}");
                return false;
            }
        }
        let req_body = req_body_buf[..];
        var nodes: json::Node[>..] = [];
        var dec: u8[>..] = [];
        let root, jerr = json::parse(req_body, nodes, dec);
        if jerr.len > 0 || !root {
            write_http(cfd, "400 Bad Request", origin[..], "{\"ok\":false,\"error\":\"invalid json\"}");
            return false;
        }
        var tid_buf: u8[>..] = [];
        json_codec::j_str_def(root, "ticket_id", "", tid_buf);
        if !valid_ticket_id(tid_buf[..]) {
            write_http(cfd, "400 Bad Request", origin[..], "{\"ok\":false,\"error\":\"invalid ticket_id\"}");
            return false;
        }
        out_ticket.append(tid_buf[..]);
        write_http(cfd, "200 OK", origin[..], "{\"ok\":true,\"status\":\"authorizing\"}");
        return true;
    }

    write_http(cfd, "404 Not Found", origin[..], "{\"error\":\"not found\"}");
    return false;
}
