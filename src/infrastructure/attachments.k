namespace attachments;

import std;
import os;
import net;
import time;
import src.infrastructure.api_client;
import src.domain.json_codec;

// Keep the client-side attachment bound aligned with the gateway and KFS
// object bound. 50 MiB is the largest request body accepted by KChat.
const LIMIT: i64 = 52428800;
const WINDOWS_DEVICE_NAMES = ["CON", "PRN", "AUX", "NUL", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"];
struct Entry {
    name: u8[..256] = "",
    directory: bool = false,
}

fn ascii_lower(b: u8) -> u8
    ensures upper_to_lower: b < 'A' || b > 'Z' || result == b + 32
    ensures other_bytes_stable: b >= 'A' && b <= 'Z' || result == b
{
    if b >= 'A' && b <= 'Z' { return b + 32; }
    return b;
}

fn ascii_equal_fold(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if ascii_lower(a[i]) != ascii_lower(b[i]) { return false; } }
    return true;
}

fn valid_name(name: const u8[:]) -> bool {
    if name.len == 0 || name.len > 255 || name[0] == '.' { return false; }
    if name[name.len - 1] == ' ' || name[name.len - 1] == '.' { return false; }
    let first_dot = find(name, ".");
    let stem = if first_dot > 0 && first_dot < name.len { name[..first_dot] } else { name };
    for device in WINDOWS_DEVICE_NAMES {
        if ascii_equal_fold(stem, device) { return false; }
    }
    for b in name {
        if b < 32 || b == '/' || b == 92 || b == ':' || b == 127 ||
           b == '*' || b == '?' || b == '"' || b == '<' || b == '>' || b == '|' { return false; }
    }
    return true;
}

fn extension_is_present(ext: const u8[:]) -> bool
    ensures exact: result == (ext.len > 0)
{
    return ext.len > 0;
}

fn valid_size(size: i64) -> bool
    ensures accepted: result == (size > 0 && size <= LIMIT)
{
    return size > 0 && size <= LIMIT;
}

fn has_extension(name: const u8[:], ext: const u8[:]) -> bool
{
    if !extension_is_present(ext) { return false; }
    if name.len <= ext.len { return false; }
    // Only a dot immediately before the final, single extension can match.
    let dot = name.len - ext.len - 1;
    if dot < 0 || dot >= name.len || name[dot] != '.' { return false; }
    for i in ext.len invariant ext.len > 0 {
        if ext[i] == '.' { return false; }
        let at = dot + 1 + i;
        if at < 0 || at >= name.len || ascii_lower(name[at]) != ascii_lower(ext[i]) { return false; }
    }
    return true;
}

fn is_audio_file(name: const u8[:]) -> bool {
    return has_extension(name, "m4a") || has_extension(name, "wav") || has_extension(name, "mp3") ||
           has_extension(name, "ogg") || has_extension(name, "flac") || has_extension(name, "aac") ||
           has_extension(name, "opus");
}

fn is_video_file(name: const u8[:]) -> bool {
    return has_extension(name, "mp4") || has_extension(name, "mov") || has_extension(name, "mkv") ||
           has_extension(name, "webm") || has_extension(name, "avi") || has_extension(name, "m4v");
}

fn is_playable_file(name: const u8[:]) -> bool {
    return is_audio_file(name) || is_video_file(name);
}

var g_sandbox_dir: u8[..512] = "";

fn set_sandbox_dir(dir: const u8[:]) {
    g_sandbox_dir.clear();
    let t = trim(dir);
    let n = if t.len > 512 { 512 } else { t.len };
    if n > 0 { g_sandbox_dir.append(t[..n]); }
}

fn resolve_home(out: u8[>..]&) -> bool {
    out.clear();
    if g_sandbox_dir.len > 0 {
        out.append(g_sandbox_dir[..]);
        return true;
    }
    if env("HOME", out) && trim(out[..]).len > 0 { return true; }
    out.clear();
    if env("USERPROFILE", out) && trim(out[..]).len > 0 { return true; }
    out.clear();
    return false;
}

fn browse(folder: const u8[:], entries: Entry[>..]&, path: u8[>..]&) -> bool {
    var dir: u8[>..] = [];
    if folder.len == 0 {
        if !resolve_home(dir) { return false; }
    } else { dir.append(folder); }
    var items: os::DirEntry[>..] = [];
    if !read_dir(dir[..], items) { return false; }
    entries.clear();
    for pass in 2 {
        for item in items {
            if item.kind != 2-pass || !valid_name(item.name[..]) { continue; }
            entries.push(Entry { name: item.name, directory: item.kind == 2 });
        }
    }
    path.clear();
    path.append(dir[..]);
    return true;
}

fn read_local(folder: const u8[:], name: const u8[:], bytes: u8[>..]&) -> bool {
    bytes.clear();
    if !valid_name(name) || name.len > 128 { return false; }
    let path = str(folder, "/", name);
    if stat_kind(path, false) != 1 { return false; }
    let size = stat_size(path, false);
    if !valid_size(size) { return false; }
    let reader = os_reader::open(path);
    if reader == 0 { return false; }
    defer os_reader::close(reader);
    while bytes.len < size {
        if os_reader::read(reader, bytes, size-bytes.len) <= 0 { return false; }
    }
    return os_reader::read(reader, bytes, 1) == 0;
}

fn save_download(name: const u8[:], bytes: const u8[:], out: u8[>..]&) -> bool {
    var home: u8[>..] = [];
    if !resolve_home(home) { return false; }
    return save_in(str(home[..], "/Downloads/KChat"),name,bytes,out);
}

fn save_in(dir: const u8[:], name: const u8[:], bytes: const u8[:], out: u8[>..]&) -> bool {
    if !valid_name(name) || !valid_size(bytes.len) { return false; }
    if !make_dir_all(dir) { return false; }
    for i in 1000 {
        out.clear();
        out.append(dir);
        out.push('/');
        if i > 0 { out.append(str(i, "-")); }
        out.append(name);
        if stat_kind(out[..], false) > 0 { continue; }
        return write_file_atomic(out[..], bytes);
    }
    return false;
}

fn upload(c: const api_client::ApiClient&, bytes: const u8[:], ref: u8[>..]&) -> bool {
    if !valid_size(bytes.len) { return false; }
    var response: u8[>..] = [];
    var err: u8[>..] = [];
    var key: u8[>..] = [];
    if !api_client::do_http(c, "POST", "/kchat/v1/attachments", "application/octet-stream", bytes, "", response, err) ||
       !json_codec::data_str(response[..], "key", key) || key.len != 32 { return false; }
    ref.clear();
    ref.append("attachment:");
    ref.append(key[..]);
    return true;
}

fn parse_http_host_port(base_url: const u8[:], host_out: u8[>..]&, port_out: i32&) -> bool {
    host_out.clear();
    port_out = 80;
    if !starts_with(base_url, "http://") { return false; }
    var s = base_url[7..];
    let sl = find(s, "/");
    if sl >= 0 { s = s[..sl]; }
    let col = rfind(s, ":");
    if col > 0 {
        host_out.append(s[..col]);
        let pv, ok = parse_int(s[col + 1..]);
        if !ok || pv <= 0 || pv > 65535 { return false; }
        port_out = pv as! i32;
    } else if s.len > 0 {
        host_out.append(s);
    } else {
        return false;
    }
    return host_out.len > 0;
}

fn dechunk_http_body(body: const u8[:], out: u8[>..]&) {
    out.clear();
    let trimmed = trim(body);
    if trimmed.len > 0 && trimmed[0] == '{' {
        out.append(trimmed);
        return;
    }
    var pos: i64 = 0;
    while pos < body.len {
        let nl = find(body[pos..], "\r\n");
        if nl < 0 { break; }
        let line = trim(body[pos..(pos + nl)]);
        var sz: i64 = 0;
        var has_hex = false;
        for b in line {
            if b == ';' { break; }
            var d: i64 = -1;
            if b >= '0' && b <= '9' { d = b - '0'; }
            else if b >= 'a' && b <= 'f' { d = 10 + (b - 'a'); }
            else if b >= 'A' && b <= 'F' { d = 10 + (b - 'A'); }
            else { break; }
            if sz > 65536 { break; }
            sz = sz * 16 + d;
            has_hex = true;
        }
        if !has_hex || sz == 0 { break; }
        let data_start = pos + nl + 2;
        if data_start + sz > body.len { break; }
        out.append(body[data_start..(data_start + sz)]);
        pos = data_start + sz + 2;
    }
    if out.len == 0 { out.append(trimmed); }
}

fn upload_progress_pct(sent: i64, total: i64, min_pct: i32, max_pct: i32) -> i32
    requires total > 0 && total <= LIMIT && sent >= 0 && sent <= total && min_pct >= 0 && min_pct <= max_pct && max_pct <= 100
    ensures result >= min_pct && result <= max_pct
{
    let raw = (sent * max_pct) / total;
    if raw < min_pct { return min_pct; }
    if raw > max_pct { return max_pct; }
    return raw as! i32;
}

fn find_crlf2(buf: const u8[:]) -> i64
    ensures result == -1 || (result >= 0 && result + 4 <= buf.len)
{
    if buf.len < 4 { return -1; }
    for i in (buf.len - 3) {
        if buf[i] == '\r' && buf[i + 1] == '\n' && buf[i + 2] == '\r' && buf[i + 3] == '\n' {
            return i;
        }
    }
    return -1;
}

// Streams POST /kchat/v1/attachments in 32 KB TCP chunks so desktop UI renders true byte-level
// upload progress & transfer speed; automatically falls back to standard http::request for HTTPS.
fn upload_stream<OnProgress>(c: const api_client::ApiClient&, bytes: const u8[:], ref: u8[>..]&) -> bool {
    if !valid_size(bytes.len) { return false; }
    var host: u8[>..] = [];
    var port: i32 = 80;
    if !parse_http_host_port(c.base_url[..], host, port) {
        let t0 = time::monotonic_ns();
        OnProgress(0, bytes.len, 0);
        let ok = upload(c, bytes, ref);
        if ok {
            let ms = (time::monotonic_ns() - t0) / 1000000;
            let bps = if ms > 0 { (bytes.len * 1000) / ms } else { bytes.len * 100 };
            OnProgress(bytes.len, bytes.len, bps);
        }
        return ok;
    }

    let sock = net::connect_tcp(host[..], port, 6000);
    if sock <= 0 { return false; }
    defer net::close(sock);
    let _ = net::set_timeout(sock, 45000, 45000);

    var hdr: u8[>..] = [];
    hdr.append("POST /kchat/v1/attachments HTTP/1.1\r\nHost: ");
    hdr.append(host[..]);
    if port != 80 {
        hdr.push(':');
        format(hdr, port);
    }
    hdr.append("\r\nContent-Type: application/octet-stream\r\nContent-Length: ");
    format(hdr, bytes.len);
    hdr.append("\r\n");
    if c.app_key.len > 0 {
        hdr.append("x-kchat-app: ");
        hdr.append(c.app_key[..]);
        hdr.append("\r\n");
    }
    if c.auth_token.len > 0 {
        hdr.append("Authorization: ");
        hdr.append(c.auth_token[..]);
        hdr.append("\r\n");
    }
    hdr.append("Connection: close\r\n\r\n");
    if !net::write_all(sock, hdr[..]) { return false; }

    let t0_ns = time::monotonic_ns();
    var last_emit_ns = t0_ns;
    OnProgress(0, bytes.len, 0);

    var sent: i64 = 0;
    let chunk_sz: i64 = 32768;
    while sent < bytes.len {
        let end = if sent + chunk_sz < bytes.len { sent + chunk_sz } else { bytes.len };
        if !net::write_all(sock, bytes[sent..end]) { return false; }
        sent = end;
        let now_ns = time::monotonic_ns();
        if now_ns - last_emit_ns >= 60000000 || sent == bytes.len {
            let ms = (now_ns - t0_ns) / 1000000;
            let bps = if ms > 0 { (sent * 1000) / ms } else { 0 };
            OnProgress(sent, bytes.len, bps);
            last_emit_ns = now_ns;
        }
    }

    var raw: u8[>..] = [];
    while raw.len < 65536 {
        let n = net::read(sock, raw, 4096);
        if n <= 0 { break; }
    }
    let sep = find_crlf2(raw[..]);
    if sep < 12 { return false; }
    let status_line = raw[..sep];
    let sp = find(status_line, " ");
    if sp < 0 || sp + 4 > status_line.len || status_line[sp + 1] != '2' { return false; }
    var body: u8[>..] = [];
    dechunk_http_body(raw[(sep + 4)..], body);
    var key: u8[>..] = [];
    if !json_codec::data_str(body[..], "key", key) || key.len != 32 { return false; }
    ref.clear();
    ref.append("attachment:");
    ref.append(key[..]);
    return true;
}

fn download(c: const api_client::ApiClient&, mid: const u8[:], size: i64, bytes: u8[>..]&, preview: bool = false) -> bool {
    bytes.clear();
    if mid.len == 0 || !valid_size(size) { return false; }
    for b in mid {
        if !(b >= '0' && b <= '9') && !(b >= 'a' && b <= 'z') && !(b >= 'A' && b <= 'Z') && b != '-' && b != '_' { return false; }
    }
    var err: u8[>..] = [];
    return api_client::do_http(c, "GET", str("/kchat/v1/attachments?msg_id=", mid, if preview { "&preview=1" } else { "" }), "", "", "", bytes, err) && bytes.len == size;
}
