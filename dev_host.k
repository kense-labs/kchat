// KChat Pure-K Dev Hot-Reload Host
// Keeps the native OS window + Metal/Vulkan GPU swapchain alive across in-process
// dlopen/dlclose swaps of libkchat_app_<gen>.dylib — zero app restart on code edits.

import std;
import os;
import ffi;
import gfx;
import ui;

extern ptr fn call_hot_run(fp: u64, attach_existing_window: i32) -> i32;

const EXIT_HOT_RELOAD: i32 = 75;

fn read_dylib_path(list_file: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var raw: u8[>..] = [];
    if !read_file(list_file, raw) || raw.len == 0 { return false; }
    let trimmed = trim(raw[..]);
    if trimmed.len == 0 { return false; }
    out.append(trimmed);
    return true;
}

fn main() {
    var dylib_file: u8[>..] = [];
    if !env("KCHAT_HOT_DYLIB_FILE", dylib_file) || dylib_file.len == 0 {
        print("[kchat:dev-host] KCHAT_HOT_DYLIB_FILE is required\n");
        exit(2);
    }
    var headless_env: u8[>..] = [];
    let headless = env("KCHAT_HOT_HEADLESS", headless_env) && headless_env[..] == "1";

    let opened = if headless {
        gfx::open_headless(1120, 740)
    } else {
        gfx::open("KChat", 1120, 740, gfx::WINDOW_RESIZABLE)
    };
    if !opened {
        print("[kchat:dev-host] failed to open native GPU window\n");
        exit(1);
    }
    defer gfx::close();

    var dylib_path: u8[>..] = [];
    var gen: i64 = 0;
    loop {
        if !read_dylib_path(dylib_file[..], dylib_path) {
            print("[kchat:dev-host] missing dylib path in ", dylib_file[..], "\n");
            exit(1);
        }
        let handle = ffi::dlopen(dylib_path[..]);
        if handle == 0 {
            var derr: u8[>..] = [];
            ffi::dlerror(derr);
            print("[kchat:dev-host] dlopen failed for ", dylib_path[..], ": ", derr[..], "\n");
            exit(1);
        }
        var sym = ffi::dlsym(handle, "kchat_hot_entry");
        if sym == 0 { sym = ffi::dlsym(handle, "kchat_hot_run"); }
        if sym == 0 {
            ffi::dlclose(handle);
            print("[kchat:dev-host] symbol kchat_hot_entry not found in ", dylib_path[..], "\n");
            exit(1);
        }
        gen += 1;
        print("[kchat:dev-host] loaded #", gen, " ", dylib_path[..], " (in-process, same window)\n");
        let rc = call_hot_run(sym, 1);
        ffi::dlclose(handle);
        if rc == EXIT_HOT_RELOAD {
            print("[kchat:dev-host] hot-swapping page module without restarting window...\n");
            continue;
        }
        if rc != 0 { exit(rc); }
        break;
    }
}
