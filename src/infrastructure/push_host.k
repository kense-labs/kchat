// Private files shared with the mobile notification host.
namespace push_host;

import std;
import os;
import src.domain.push_registration;

fn read(dir: const u8[:], name: const u8[:], limit: i64, out: u8[>..]&) -> bool {
    out.clear();
    if dir.len == 0 { return false; }
    let path = str(dir, "/kmobile_push_", name);
    if stat_kind(path[..], false) != 1 || stat_size(path[..], false) > limit { return false; }
    if !read_file(path[..], out) || out.len > limit { out.clear(); return false; }
    return out.len > 0;
}

fn flag(dir: const u8[:], name: const u8[:]) -> bool {
    var value: u8[>..] = [];
    return read(dir, name, 1, value) && value[..] == "1";
}

fn write(dir: const u8[:], name: const u8[:], value: const u8[:]) -> bool {
    return dir.len > 0 && write_file_atomic(str(dir, "/kmobile_push_", name), value);
}

// A single atomic byte is shared by local alerts and optional FCM delivery.
// The host's legacy behavior applies only when this preference is absent.
fn alert_mode(sound: bool, quiet: bool) -> i32
    ensures range: result >= 0 && result <= 2
    ensures suppressed: (result == 0) == quiet
    ensures silent: (result == 1) == (!quiet && !sound)
    ensures audible: (result == 2) == (!quiet && sound)
{
    if quiet { return 0; }
    return if sound { 2 } else { 1 };
}

fn save_preference(dir: const u8[:], name: const u8[:], value: const u8[:]) -> bool {
    var current: u8[>..] = [];
    if read(dir, name, 1, current) && current[..] == value { return true; }
    return write(dir, name, value);
}

fn save_alert(dir: const u8[:], sound: bool, quiet: bool) -> bool {
    let mode = alert_mode(sound, quiet);
    return save_preference(dir, "alert", if mode == 0 { "0" } else if mode == 1 { "1" } else { "2" });
}

fn save_mention_only(dir: const u8[:], enabled: bool) -> bool {
    return save_preference(dir, "mention_only", if enabled { "1" } else { "0" });
}

// Close the delivery gate before removing the previous ID. Attempt both
// writes even after an error so either file alone can prevent delivery.
fn clear_binding(dir: const u8[:]) -> bool {
    let blocked = write(dir, "bound", "0");
    let cleared = write(dir, "registration", "");
    return blocked && cleared;
}

fn consented(dir: const u8[:], owner: const u8[:]) -> bool {
    var value: u8[>..] = [];
    return owner.len == 64 && flag(dir, "consent") && read(dir, "owner", 64, value) && value[..] == owner;
}

fn matches_registration(dir: const u8[:], owner: const u8[:], token: const u8[:], id: const u8[:]) -> bool {
    var value: u8[>..] = [];
    let stored = read(dir, "registration", 24, value) && value[..] == id;
    let same_owner = owner.len == 64 && read(dir, "owner", 64, value) && value[..] == owner;
    let ready = read(dir, "status", 32, value) && value[..] == "ready";
    let same_token = read(dir, "token", 4096, value) && value[..] == token;
    return push_registration::may_publish(stored, push_registration::valid_registration_id(id),
        flag(dir, "consent"), same_owner, ready, same_token);
}

fn bind(dir: const u8[:], owner: const u8[:], token: const u8[:], id: const u8[:]) -> bool {
    if !consented(dir, owner) || !push_registration::valid_registration_id(id) { return false; }
    // A delayed POST may outlive its token. The ID is written before the
    // bound flag and both are discarded on a concurrent refresh or I/O error.
    if write(dir, "bound", "0") && write(dir, "registration", id) &&
       matches_registration(dir, owner, token, id) && write(dir, "bound", "1") &&
       matches_registration(dir, owner, token, id) { return true; }
    let _ = clear_binding(dir);
    return false;
}

fn reset(dir: const u8[:]) -> bool {
    if dir.len == 0 { return false; }
    let blocked = clear_binding(dir);
    let disabled = write(dir, "consent", "0");
    let cleared = write(dir, "owner", "");
    return blocked && disabled && cleared;
}

fn opt_in(dir: const u8[:], owner: const u8[:]) -> bool {
    return owner.len == 64 && flag(dir, "available") && clear_binding(dir) &&
        write(dir, "owner", owner) && write(dir, "consent", "1");
}
