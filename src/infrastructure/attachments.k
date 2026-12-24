namespace attachments;

import std;
import os;
import src.infrastructure.api_client;
import src.domain.json_codec;

const LIMIT: i64 = 8388608;
struct Entry {
    name: u8[..256] = "",
    directory: bool = false,
}

fn valid_name(name: const u8[:]) -> bool {
    if name.len == 0 || name.len > 255 || name[0] == '.' { return false; }
    for b in name {
        if b < 32 || b == '/' || b == 92 || b == ':' || b == 127 { return false; }
    }
    return true;
}

fn resolve_home(out: u8[>..]&) -> bool {
    out.clear();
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
    if size <= 0 || size > LIMIT { return false; }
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
    if !valid_name(name) || bytes.len == 0 || bytes.len > LIMIT { return false; }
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
    if bytes.len == 0 || bytes.len > LIMIT { return false; }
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

fn download(c: const api_client::ApiClient&, mid: const u8[:], size: i64, bytes: u8[>..]&, preview: bool = false) -> bool {
    bytes.clear();
    if mid.len == 0 || size <= 0 || size > LIMIT { return false; }
    for b in mid {
        if !(b >= '0' && b <= '9') && !(b >= 'a' && b <= 'z') && !(b >= 'A' && b <= 'Z') && b != '-' && b != '_' { return false; }
    }
    var err: u8[>..] = [];
    return api_client::do_http(c, "GET", str("/kchat/v1/attachments?msg_id=", mid, if preview { "&preview=1" } else { "" }), "", "", "", bytes, err) && bytes.len == size;
}
