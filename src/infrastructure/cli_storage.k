// Snapshot-and-compare device files before replacing one record. The desktop writes them atomically too.
namespace cli_storage;

import std;
import src.domain.outbox;
import os;
import json;
import src.domain.json_codec;
import src.infrastructure.preferences;

fn snapshot(dir: const u8[:], file: const u8[:], limit: i64, raw: u8[>..]&) -> bool {
    raw.clear();
    if dir.len == 0 { return false; }
    let path = str(dir, "/", file);
    let kind = stat_kind(path, false);
    if kind == 0 { return true; }
    if kind != 1 || stat_size(path, false) > limit || !read_file(path, raw) { return false; }
    return raw.len > 0 && json_codec::body_i64(raw[..], "version", 0) == 1;
}

fn array_count(root: json::Node?, name: const u8[:]) -> i64 {
    let array = json::member(root, name);
    guard array else { return -1; }
    match array.val {
        Arr a => { return a.count; },
        _ => { return -1; },
    }
}

// The desktop loader tolerates missing fields and clips oversized lists. Never write those repairs back.
fn complete(raw: const u8[:], is_draft: bool, count: i64, recent: i64, saved: i64) -> bool {
    if raw.len == 0 { return count == 0; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, failure = json::parse(raw, nodes, decoded);
    if failure.len > 0 || !root { return false; }
    if !is_draft { return array_count(root, "items") == count; }
    let r = array_count(root, "recent_faces");
    let s = array_count(root, "saved_faces");
    return array_count(root, "drafts") == count && (r == recent || (r < 0 && recent == 0)) &&
           (s == saved || (s < 0 && saved == 0));
}

fn publish(dir: const u8[:], file: const u8[:], limit: i64, original: const u8[:], tmp: const u8[:]) -> bool {
    var bytes: u8[>..] = [];
    if !snapshot(tmp, file, limit, bytes) || bytes.len == 0 { return false; }
    var current: u8[>..] = [];
    if !make_dir_all(dir) || !snapshot(dir, file, limit, current) || current[..] != original { return false; }
    return write_file_atomic(str(dir, "/", file), bytes[..]);
}

fn save_drafts(dir: const u8[:], raw: const u8[:], drafts: const preferences::SavedDrafts&) -> bool {
    var tmp: u8[>..] = [];
    if !os::create_temp_dir("kchat-drafts-", tmp) { return false; }
    defer { let _ = os::remove_dir_all(tmp[..]); };
    return preferences::save_drafts(tmp[..], drafts) && publish(dir, "drafts.json", outbox::MAX_DRAFT_BYTES, raw, tmp[..]);
}

fn save_outbox(dir: const u8[:], raw: const u8[:], queue: const preferences::SavedOutbox&) -> bool {
    var tmp: u8[>..] = [];
    if !os::create_temp_dir("kchat-outbox-", tmp) { return false; }
    defer { let _ = os::remove_dir_all(tmp[..]); };
    return preferences::save_outbox(tmp[..], queue) && publish(dir, "outbox.json", outbox::MAX_FILE_BYTES, raw, tmp[..]);
}

fn save_preferences(dir: const u8[:], raw: const u8[:], prefs: const preferences::Desktop&) -> bool {
    var tmp: u8[>..] = [];
    if !os::create_temp_dir("kchat-prefs-", tmp) { return false; }
    defer { let _ = os::remove_dir_all(tmp[..]); };
    return preferences::save(tmp[..], prefs) && publish(dir, "desktop.json", 4096, raw, tmp[..]);
}
