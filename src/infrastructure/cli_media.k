// Local OS boundaries for the headless CLI. Never open the GUI or read the clipboard.
namespace cli_media;

import std;
import os;
import ffi;
import sync;
import src.domain.local_commands;
import src.domain.voice;
import src.infrastructure.voice_client;
import src.infrastructure.dictation;

extern ptr fn screen_access(fp: u64) -> u8;

fn platform() -> const u8[:] {
    var host: u8[>..] = [];
    if !host_os(host) { return "unknown"; }
    if host[..] == "darwin" || host[..] == "macos" || host[..] == "osx" { return "macos"; }
    if host[..] == "linux" { return "linux"; }
    if host[..] == "windows" { return "windows"; }
    return "unknown";
}

fn access(request: bool) -> const u8[:] {
    if platform() == "linux" {
        if file_exists("/usr/bin/grim") || file_exists("/usr/bin/scrot") { return "session-dependent"; }
        return "unavailable";
    }
    if platform() != "macos" { return "unavailable"; }
    let cg = ffi::dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics");
    if cg == 0 { return "unavailable"; }
    defer ffi::dlclose(cg);
    let pre = ffi::dlsym(cg, "CGPreflightScreenCaptureAccess");
    if pre == 0 { return "unavailable"; }
    if screen_access(pre) != 0 { return "granted"; }
    if request {
        let ask = ffi::dlsym(cg, "CGRequestScreenCaptureAccess");
        if ask != 0 && screen_access(ask) != 0 { return "granted"; }
    }
    return "not-granted";
}

fn guidance() -> const u8[:] {
    if platform() == "macos" { return "Use screen.request --confirm, or allow this terminal in System Settings > Privacy & Security > Screen & System Audio Recording, then reopen it."; }
    if platform() == "linux" { return "Use a graphical session with grim and slurp on Wayland, or scrot for interactive X11 selection."; }
    if platform() == "windows" { return "Use Win+Shift+S and save the selection locally with Snipping Tool."; }
    return "Native screen capture is unavailable on this platform.";
}

fn child(argv: u8[>..]&, stdout_path: const u8[:], stderr_path: const u8[:]) -> bool {
    argv.push(0);
    let pid = spawn(argv[..], stdout_path, stderr_path, 120000);
    if pid < 0 { return false; }
    let rc = wait(pid as u64);
    child_close(pid as u64);
    return rc == 0;
}

// A visible selection or a caller-specified rectangle is mandatory. Never fall back to the full screen.
fn capture(path: const u8[:], region: bool, x: i64, y: i64, width: i64, height: i64, err: u8[>..]&) -> bool {
    if !local_commands::simple_path(path) || !ends_with(path, ".png") || stat_kind(path, false) != 0 {
        err.append("output must be a new local .png file"); return false;
    }
    if region && !local_commands::valid_region(x, y, width, height) {
        err.append("Provide x, y, width and height with positive dimensions up to 16384"); return false;
    }
    let status = access(false);
    if status != "granted" && status != "session-dependent" { err.append(guidance()); return false; }
    var tmp: u8[>..] = [];
    if !os::create_temp_dir("kchat-capture-", tmp) { err.append("Cannot create a private capture directory"); return false; }
    defer { let _ = os::remove_dir_all(tmp[..]); };
    let image = str(tmp[..], "/selection.png");
    let log = str(tmp[..], "/stdout");
    let errors = str(tmp[..], "/stderr");
    var av: u8[>..] = [];
    if platform() == "macos" {
        voice_client::push_argv_z(av, "/usr/sbin/screencapture");
        if region { voice_client::push_argv_z(av, str("-R", x, ",", y, ",", width, ",", height)); }
        else { voice_client::push_argv_z(av, "-i"); }
        voice_client::push_argv_z(av, "-t");
        voice_client::push_argv_z(av, "png");
    } else if file_exists("/usr/bin/grim") && (region || file_exists("/usr/bin/slurp")) {
        var geometry: u8[>..] = [];
        if region { format(geometry, x, ",", y, " ", width, "x", height); }
        else {
            voice_client::push_argv_z(av, "/usr/bin/slurp");
            if !child(av, log, errors) || !read_file(log, geometry) || trim(geometry[..]).len == 0 {
                err.append("Interactive screen selection cancelled or unavailable"); return false;
            }
            av.clear();
        }
        voice_client::push_argv_z(av, "/usr/bin/grim");
        voice_client::push_argv_z(av, "-g");
        voice_client::push_argv_z(av, trim(geometry[..]));
    } else if !region && file_exists("/usr/bin/scrot") {
        voice_client::push_argv_z(av, "/usr/bin/scrot");
        voice_client::push_argv_z(av, "-s");
    } else { err.append(guidance()); return false; }
    voice_client::push_argv_z(av, image);
    var data: u8[>..] = [];
    if !child(av, log, errors) || stat_kind(image, false) != 1 || !read_file(image, data) ||
       !starts_with(data[..], "\x89PNG\r\n\x1a\n") {
        err.append("Capture cancelled or denied. "); err.append(guidance()); return false;
    }
    if stat_kind(path, false) != 0 || !write_file_atomic(path, data[..]) {
        err.append("Cannot create output PNG. Check the directory and choose a new filename"); return false;
    }
    return true;
}

fn model_root(dir: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var configured: u8[>..] = [];
    if env("KCHAT_VOICE_MODELS_DIR", configured) && trim(configured[..]).len > 0 {
        out.append(trim(configured[..]));
    } else {
        if dir.len == 0 { return false; }
        out.append(dir);
        out.append("/voice-models");
    }
    let kind = stat_kind(out[..], false);
    return kind == 0 || kind == 2;
}

fn model_safe(root: const u8[:], idx: i32) -> bool {
    var path: u8[>..] = [];
    voice_client::model_dir_path(root, idx, path);
    let folder = stat_kind(path[..], false);
    if folder == 0 { return true; }
    if folder != 2 { return false; }
    voice_client::model_marker_path(root, idx, path);
    if stat_kind(path[..], false) > 1 || stat_size(path[..], false) > 512 { return false; }
    voice_client::model_file_path(root, idx, path);
    return stat_kind(path[..], false) <= 1 && stat_kind(str(path[..], ".part"), false) <= 1;
}

fn install(root: const u8[:], idx: i32) -> bool {
    if voice_client::is_model_installed(root, idx) { return true; }
    let tok = sync::cancel_token_new();
    defer sync::cancel_token_release(tok);
    var detail: u8[>..] = [];
    let ok = voice_client::download_model_progress(root, idx, tok, detail) { done, total, bps =>
        let _ = done; let _ = total; let _ = bps;
    };
    return ok && voice_client::is_model_installed(root, idx);
}

// Delete only files from the pinned model manifest, never unrelated files in the directory.
fn uninstall(root: const u8[:], idx: i32) -> bool {
    var path: u8[>..] = [];
    voice_client::model_file_path(root, idx, path);
    if file_exists(path[..]) && !delete_file(path[..]) { return false; }
    voice_client::model_marker_path(root, idx, path);
    if file_exists(path[..]) && !delete_file(path[..]) { return false; }
    return true;
}

fn transcribe_kasr(source: const u8[:], lang: const u8[:], text: u8[>..]&, err: u8[>..]&) -> bool {
    if lang != "auto" && lang != "zh" && lang != "zho" && lang != "cmn" {
        err.append("KASR recognizes Mandarin. Use auto or zh, or explicitly select another model.");
        return false;
    }
    if !local_commands::simple_path(source) || stat_kind(source,false) != 1 ||
       !dictation::valid_size(stat_size(source,false)) {
        err.append("KASR expects a 16 kHz mono PCM16 WAV file up to 60 seconds long.");
        return false;
    }
    return dictation::transcribe_file(source,text,err);
}

fn transcribe(root: const u8[:], idx: i32, source: const u8[:], lang: const u8[:],
              text: u8[>..]&, err: u8[>..]&) -> bool {
    if !local_commands::simple_path(source) || stat_kind(source, false) != 1 || stat_size(source, false) > 67108864 {
        err.append("Provide a regular WAV file of at most 64 MiB"); return false;
    }
    if lang != "auto" {
        if lang.len < 2 || lang.len > 3 { err.append("Use auto or a two- or three-letter language code"); return false; }
        for b in lang { if b < 'a' || b > 'z' { err.append("Use a lowercase language code"); return false; } }
    }
    var runtime: u8[>..] = [];
    if !voice_client::find_whisper_cli(root, runtime) { err.append("Install whisper.cpp or set KCHAT_WHISPER_CLI"); return false; }
    if !voice_client::is_model_installed(root, idx) { err.append("Install the model with voice.install first"); return false; }
    var model: u8[>..] = [];
    voice_client::model_file_path(root, idx, model);
    // Whisper creates .txt and .err sidecars. Do not touch sibling files next to the user's recording.
    var tmp: u8[>..] = [];
    if !os::create_temp_dir("kchat-transcribe-", tmp) { err.append("Cannot create temporary directory"); return false; }
    defer { let _ = os::remove_dir_all(tmp[..]); };
    var data: u8[>..] = [];
    let wav = str(tmp[..], "/audio.wav");
    if !read_file(source, data) || data.len < 44 || data[..4] != "RIFF" || data[8..12] != "WAVE" || !write_file(wav, data[..]) {
        err.append("Provide a readable RIFF/WAVE recording"); return false;
    }
    var detail: u8[>..] = [];
    if !voice_client::transcribe_local_whisper(runtime[..], model[..], wav, lang, text, detail) {
        err.append("Local transcription failed or no speech was detected"); return false;
    }
    return true;
}
