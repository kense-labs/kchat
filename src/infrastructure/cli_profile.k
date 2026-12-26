// Local profile storage. Never put the wallet poll secret on a command line.
namespace cli_profile;
import std;
import os;
import src.infrastructure.preferences;

fn pending_path(dir: const u8[:]) -> u8[>..] { return str(dir, "/cli-login.json"); }

fn store_pending(dir: const u8[:], raw: const u8[:]) -> bool {
    if dir.len == 0 || !make_dir_all(dir) { return false; }
    let path = pending_path(dir);
    if !write_file_atomic(path[..], raw) { return false; }
    if !chmod(path[..], 384) {
        let _ = delete_file(path[..]);
        return false;
    }
    return true;
}

fn load_pending(dir: const u8[:], raw: u8[>..]&) -> bool {
    let path = pending_path(dir);
    return stat_kind(path[..], false) == 1 && stat_size(path[..], false) <= 4096 && read_file(path[..], raw);
}

fn clear_pending(dir: const u8[:]) -> bool {
    let path = pending_path(dir);
    return !file_exists(path[..]) || delete_file(path[..]);
}

fn store_session(dir: const u8[:], sess: const preferences::SavedSession&) -> bool {
    if !preferences::save_session(dir, sess) { return false; }
    if chmod(str(dir,"/session.json"), 384) { return true; }
    let _ = preferences::clear_session(dir);
    return false;
}

fn size(path: const u8[:]) -> i64 {
    if stat_kind(path, false) != 1 { return -1; }
    return stat_size(path, false);
}

fn load_bytes(path: const u8[:], bytes: u8[>..]&) -> bool { return read_file(path, bytes); }

fn save_new(path: const u8[:], bytes: const u8[:]) -> bool {
    return !file_exists(path) && write_file_atomic(path, bytes);
}
