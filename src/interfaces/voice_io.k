// KChat Client Interface Layer: Cross-Platform SDL3 Microphone Capture,
// Device Enumeration, Microphone Permission, and Native macOS Speech.framework ASR.

namespace voice_io;

import std;
import os;
import src.interfaces.host_platform;
import ffi;
import kgpui;
import kgpui.macos;
import src.domain.voice;
import src.domain.translator;
import src.domain.message;
import src.interfaces.window_frame;

const SDL_INIT_AUDIO:                   u32 = 0x00000010;
const SDL_AUDIO_S16:                    u32 = 0x8010;
const SDL_AUDIO_DEVICE_DEFAULT_REC:     u32 = 0xfffffffe;

// SDL3 audio recording APIs (statically linked via k-gfx across macOS/Windows/Linux)
extern fn sdl_init_subsys(flags: u32) -> bool = "SDL_InitSubSystem";
extern fn sdl_get_rec_devs(count_out: u64) -> u64 = "SDL_GetAudioRecordingDevices";
extern fn sdl_get_dev_name(dev_id: u32) -> u64 = "SDL_GetAudioDeviceName";
extern fn sdl_open_audio_stream(dev_id: u32, spec: u64, cb: u64, userdata: u64) -> u64 = "SDL_OpenAudioDeviceStream";
extern fn sdl_resume_stream(stream: u64) -> bool = "SDL_ResumeAudioStreamDevice";
extern fn sdl_avail_stream(stream: u64) -> i32 = "SDL_GetAudioStreamAvailable";
extern fn sdl_get_stream_data(stream: u64, buf: u64, len: i32) -> i32 = "SDL_GetAudioStreamData";
extern fn sdl_destroy_stream(stream: u64) = "SDL_DestroyAudioStream";
extern fn sdl_cleanup_tls() = "SDL_CleanupTLS";
extern fn sdl_free(ptr: u64) = "SDL_free";

// macOS CoreGraphics + Objective-C runtime FFI pointers (dynamically resolved, safe on Windows/Linux)
extern ptr fn objc_msg_u64_u64(fp: u64, obj: u64, sel: u64, a0: u64) -> u64;
extern ptr fn objc_msg_void_u64_u64(fp: u64, obj: u64, sel: u64, a0: u64, a1: u64);
extern ptr fn objc_msg_u64_u64_u64(fp: u64, obj: u64, sel: u64, a0: u64, a1: u64) -> u64;
extern ptr fn objc_msg_void_u8(fp: u64, obj: u64, sel: u64, a0: u8);
extern ptr fn objc_alloc_class(fp: u64, superclass: u64, name: u64, extra: u64) -> u64;
extern ptr fn objc_add_method(fp: u64, cls: u64, sel: u64, imp: u64, types: u64) -> u8;
extern ptr fn objc_reg_class(fp: u64, cls: u64);

struct AudioDevice {
    id:   u32       = 0,
    name: u8[..128] = "",
}

root struct Capture {
    stream:       u64     = 0,
    open_thread:  u64     = 0,
    open_slot:    u64     = 0,
    open_cancelled: bool  = false,
    close_thread: u64     = 0,
    close_slot:   u64     = 0,
    pcm:          u8[>..] = [],
    started_ms:   i64     = 0,
    got_audio:    bool    = false,
    meter:        voice::Meter = voice::Meter { .. },
    temp_buf:     u8[>..] = [],
}

var g_audio_ready: bool = false;
var g_speech_lib: u64 = 0;
var g_speech_checked: bool = false;

// Static Objective-C GlobalBlock buffers (used only on macOS for permission callbacks)
var g_mic_block_ptr: u64 = 0;
var g_speech_auth_block_ptr: u64 = 0;
var g_mic_perm_answered: i32 = -1;     // -1 = pending, 0 = denied, 1 = granted
var g_speech_perm_answered: i32 = -1;  // -1 = pending, 0..3 = SFSpeechRecognizerAuthorizationStatus

// Native macOS Speech.framework delegate state (main-queue callbacks)
var g_sf_delegate_cls: u64 = 0;
var g_sf_delegate: u64 = 0;
var g_sf_recognizer: u64 = 0;
var g_sf_task: u64 = 0;
var g_sf_serial: i64 = 0;
var g_sf_done: bool = false;
var g_sf_ok: bool = false;
var g_sf_text: u8[..2048] = "";
var g_sf_err: u8[..128] = "";
var g_sf_wav_dir: u8[..1024] = "";

fn is_macos_host() -> bool { return host_platform::is_macos(); }

fn ensure_audio_init() -> bool {
    if g_audio_ready { return true; }
    if sdl_init_subsys(SDL_INIT_AUDIO) {
        g_audio_ready = true;
        return true;
    }
    return false;
}

// Lists available microphone recording devices across macOS, Windows, and Linux.
fn list_recording_devices(out: AudioDevice[>..]&) {
    out.clear();
    if !ensure_audio_init() { return; }
    let cnt_ptr = ffi::alloc(4);
    if cnt_ptr == 0 { return; }
    defer ffi::free(cnt_ptr);
    ffi::store_i32(cnt_ptr, 0);
    let ids = sdl_get_rec_devs(cnt_ptr);
    if ids == 0 { return; }
    defer sdl_free(ids);
    let count = ffi::load_i32(cnt_ptr);
    if count <= 0 { return; }
    let limit = if count > 24 { 24 } else { count };
    for i in limit {
        let did = ffi::load_u32(ids + (i as u64) * 4);
        let nptr = sdl_get_dev_name(did);
        if nptr == 0 { continue; }
        var nm: u8[>..] = [];
        if ffi::cstr(nptr, nm) && nm.len > 0 {
            var dev = AudioDevice { id: did, .. };
            let cap = if nm.len > 128 { 128 } else { nm.len };
            dev.name.append(nm[..cap]);
            out.push(dev);
        }
    }
}

fn find_device_id(wanted_name: const u8[:]) -> u32 {
    if wanted_name.len == 0 || wanted_name == "system" {
        return SDL_AUDIO_DEVICE_DEFAULT_REC;
    }
    var devs: AudioDevice[>..] = [];
    list_recording_devices(devs);
    for d in devs {
        if d.name[..] == wanted_name { return d.id; }
    }
    return SDL_AUDIO_DEVICE_DEFAULT_REC;
}

// ---- macOS bundle & privacy permission helpers ----
fn macos_bundle_has_plist_key(key: const u8[:]) -> bool {
    if !is_macos_host() || !macos::load_appkit() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let bundle = macos::get(macos::cls("NSBundle"), "mainBundle");
    if bundle == 0 { return false; }
    let bpath = macos::get(bundle, "bundlePath");
    if bpath == 0 { return false; }
    var ps: u8[>..] = [];
    if !ffi::cstr(macos::get(bpath, "UTF8String"), ps) || !ends_with(ps[..], ".app") {
        return false;
    }
    let val = macos::call(bundle, "objectForInfoDictionaryKey:", macos::string(key));
    return val != 0;
}

export raw fn mic_block_invoke(_blk: u64, granted: u8) {
    g_mic_perm_answered = if granted != 0 { 1 } else { 0 };
}

export raw fn speech_auth_block_invoke(_blk: u64, status: i64) {
    g_speech_perm_answered = status as! i32;
}

// Returns: 1 = authorized, 0 = not determined, -1 = denied/restricted, 2 = non-macOS or unbundled dev binary.
fn macos_mic_permission_status() -> i32 {
    if !is_macos_host() || !macos_bundle_has_plist_key("NSMicrophoneUsageDescription") { return 2; }
    let _ = ffi::dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation");
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let cls = macos::cls("AVCaptureDevice");
    if cls == 0 { return 2; }
    let st = objc_msg_u64_u64(macos::system.msg, cls, macos::selector("authorizationStatusForMediaType:"), macos::string("soun"));
    if st == 3 { return 1; } // AVAuthorizationStatusAuthorized
    if st == 0 { return 0; } // AVAuthorizationStatusNotDetermined
    return -1;
}

fn init_global_block(slot: u64&, isa: u64, invoke: u64) -> u64 {
    if slot == 0 {
        slot = ffi::alloc(48);
        if slot == 0 { return 0; }
    }
    // 32-byte block literal at slot+0, 16-byte descriptor at slot+32
    ffi::store_u64(slot + 32, 0);
    ffi::store_u64(slot + 40, 32);
    ffi::store_u64(slot, isa);
    ffi::store_u64(slot + 8, 0x10000000); // BLOCK_IS_GLOBAL
    ffi::store_u64(slot + 16, invoke);
    ffi::store_u64(slot + 24, slot + 32);
    return slot;
}

fn macos_request_mic_permission() -> bool {
    if !is_macos_host() || !macos_bundle_has_plist_key("NSMicrophoneUsageDescription") { return false; }
    let _ = ffi::dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation");
    let isa = window_frame::macos_global_block_isa();
    if isa == 0 { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let cls = macos::cls("AVCaptureDevice");
    if cls == 0 { return false; }
    let blk = init_global_block(g_mic_block_ptr, isa, c_fn_ptr(mic_block_invoke));
    if blk == 0 { return false; }
    g_mic_perm_answered = -1;
    objc_msg_void_u64_u64(macos::system.msg, cls,
        macos::selector("requestAccessForMediaType:completionHandler:"),
        macos::string("soun"), blk);
    return true;
}

fn poll_mic_permission_result() -> i32 {
    let r = g_mic_perm_answered;
    if r >= 0 { g_mic_perm_answered = -1; }
    return r;
}

// ---- SDL3 Cross-Platform Capture Lifecycle ----
// SDL_DestroyAudioStream closes the paired device on any thread. This worker
// owns just the stream, never Capture or its PCM. Zero publishes completion
// after the last SDL call and is the worker's last access to the shared slot.
export raw fn close_capture_worker(slot: u64) {
    sdl_destroy_stream(ffi::load_u64(slot));
    sdl_cleanup_tls();
    ffi::atomic_store_i64(slot, 0);
}

fn close_capture_stream(cap: Capture&) {
    if cap.open_thread != 0 {
        cap.open_cancelled = true;
        ffi::atomic_store_i64(cap.open_slot + 8, 1);
    }
    let stream = cap.stream;
    if stream == 0 { return; }
    cap.stream = 0;
    let slot = ffi::alloc(8);
    if slot != 0 {
        ffi::store_u64(slot, stream);
        let worker = ffi::thread_spawn_raw(c_fn_ptr(close_capture_worker), slot);
        if worker != 0 {
            cap.close_slot = slot;
            cap.close_thread = worker;
            return;
        }
        ffi::free(slot);
    }
    // A failed allocation or spawn must never leave the microphone running.
    sdl_destroy_stream(stream);
}

fn release_close_slot(cap: Capture&) {
    ffi::free(cap.close_slot);
    cap.close_slot = 0;
    cap.close_thread = 0;
}

fn poll_close(cap: Capture&) {
    if cap.close_thread == 0 || ffi::atomic_load_i64(cap.close_slot) != 0 { return; }
    ffi::thread_detach_raw(cap.close_thread);
    release_close_slot(cap);
}

// Keep a slow USB/CoreAudio device wake-up off the event loop. The worker
// receives a private copy of the device id and SDL_AudioSpec. It publishes
// the stream only after its final SDL call. It never accesses Capture.
export raw fn open_capture_worker(slot: u64) {
    let id = ffi::load_u32(slot + 24);
    var stream = sdl_open_audio_stream(id, slot + 28, 0, 0);
    if stream == 0 && id != SDL_AUDIO_DEVICE_DEFAULT_REC && ffi::atomic_load_i64(slot + 8) == 0 {
        stream = sdl_open_audio_stream(SDL_AUDIO_DEVICE_DEFAULT_REC, slot + 28, 0, 0);
    }
    if stream != 0 && (ffi::atomic_load_i64(slot + 8) != 0 || !sdl_resume_stream(stream)) {
        sdl_destroy_stream(stream);
        stream = 0;
    }
    sdl_cleanup_tls();
    ffi::store_u64(slot + 16, stream);
    ffi::atomic_store_i64(slot, 1);
}

fn capture_available(stream: u64, open_thread: u64, close_thread: u64) -> bool
    ensures exclusive: result == (stream == 0 && open_thread == 0 && close_thread == 0)
{
    return stream == 0 && open_thread == 0 && close_thread == 0;
}

fn open_result(cancelled: bool, stream: u64) -> i32
    ensures discard: (result == 0) == cancelled
    ensures success: (result == 1) == (!cancelled && stream != 0)
    ensures failed: (result == -1) == (!cancelled && stream == 0)
{
    if cancelled { return 0; }
    return if stream == 0 { -1 } else { 1 };
}

// Return 1 only for the current recording. If stop raced with resume,
// asynchronously destroy the late stream without delivering any samples.
fn poll_open(cap: Capture&, now_ms: i64) -> i32 {
    if cap.open_thread == 0 || ffi::atomic_load_i64(cap.open_slot) == 0 { return 0; }
    ffi::thread_detach_raw(cap.open_thread);
    cap.stream = ffi::load_u64(cap.open_slot + 16);
    ffi::free(cap.open_slot);
    cap.open_slot = 0;
    cap.open_thread = 0;
    let result = open_result(cap.open_cancelled, cap.stream);
    cap.open_cancelled = false;
    if result == 0 { close_capture_stream(cap); }
    if result == 1 {
        cap.started_ms = now_ms;
        voice::meter_start(cap.meter, now_ms);
    }
    return result;
}

// Only application teardown waits, before the host shuts down SDL.
fn shutdown_capture(cap: Capture&) {
    stop_capture(cap);
    if cap.open_thread != 0 {
        ffi::thread_join_raw(cap.open_thread);
        let stream = ffi::load_u64(cap.open_slot + 16);
        if stream != 0 { sdl_destroy_stream(stream); }
        ffi::free(cap.open_slot);
        cap.open_thread = 0;
        cap.open_slot = 0;
        cap.open_cancelled = false;
    }
    if cap.close_thread == 0 { return; }
    ffi::thread_join_raw(cap.close_thread);
    release_close_slot(cap);
}

fn start_capture(cap: Capture&, device_name: const u8[:], err_out: u8[>..]&, zh: bool = false) -> bool {
    err_out.clear();
    poll_close(cap);
    if !capture_available(cap.stream, cap.open_thread, cap.close_thread) {
        err_out.append(if zh { "麦克风正忙，请稍后重试" } else { "Microphone busy. Try again shortly." });
        return false;
    }
    // SDL subsystem initialization stays on the application's main thread.
    if !ensure_audio_init() {
        err_out.append(if zh { "无法初始化音频设备" } else { "Audio subsystem unavailable" });
        return false;
    }
    let id = find_device_id(device_name);
    let slot = ffi::alloc(40);
    if slot == 0 { return false; }
    ffi::atomic_store_i64(slot, 0);
    ffi::atomic_store_i64(slot + 8, 0);
    ffi::store_u64(slot + 16, 0);
    ffi::store_u32(slot + 24, id);
    ffi::store_u32(slot + 28, SDL_AUDIO_S16);
    ffi::store_i32(slot + 32, 1);
    ffi::store_i32(slot + 36, voice::SAMPLE_RATE);
    let worker = ffi::thread_spawn_raw(c_fn_ptr(open_capture_worker), slot);
    if worker == 0 {
        ffi::free(slot);
        return false;
    }
    cap.open_slot = slot;
    cap.open_thread = worker;
    cap.open_cancelled = false;
    cap.pcm.clear();
    cap.started_ms = 0;
    cap.got_audio = false;
    if cap.temp_buf.len < 8192 { cap.temp_buf.resize(8192, 0); }
    return true;
}

// Drains newly recorded 16kHz mono PCM16 bytes from SDL3 and updates the KCode audio meter.
// Returns true only when the visible audio meter advances.
fn poll_capture(cap: Capture&, now_ms: i64) -> bool {
    if cap.stream == 0 { return false; }
    var chunk_rms: f32 = 0.0;
    var drained = false;
    for _ in 8 {
        let avail = sdl_avail_stream(cap.stream);
        if avail <= 0 { break; }
        let want = if avail > 8192 { 8192 } else { avail };
        let got = sdl_get_stream_data(cap.stream, ffi::slice_ptr(cap.temp_buf[..]), want);
        if got <= 0 { break; }
        drained = true;
        let r = voice::pcm16_rms(cap.temp_buf[..got]);
        if r > chunk_rms { chunk_rms = r; }
        let room = voice::MAX_PCM_BYTES - cap.pcm.len;
        if room > 0 {
            let take = if got > room { room } else { got };
            cap.pcm.append(cap.temp_buf[..take]);
        }
    }
    if drained && !cap.got_audio {
        cap.got_audio = true;
    }
    let meter_changed = voice::meter_record(cap.meter, now_ms, chunk_rms);
    // Multiple SDL packets can arrive in one 60 ms level interval. A packet
    // is not a layout change. Only publish one update per visible meter step.
    return meter_changed;
}

fn reached_max_duration(cap: const Capture&, now_ms: i64) -> bool {
    if cap.stream == 0 { return false; }
    if cap.pcm.len >= voice::MAX_PCM_BYTES { return true; }
    return cap.started_ms > 0 && now_ms - cap.started_ms >= voice::MAX_SECONDS * 1000;
}

// Stops capture and freezes the meter, preserving captured PCM in cap.pcm for transcription.
fn finish_capture(cap: Capture&) {
    close_capture_stream(cap);
    voice::meter_freeze(cap.meter);
}

// Stops capture and discards all transient audio samples immediately.
fn stop_capture(cap: Capture&) {
    close_capture_stream(cap);
    cap.pcm.clear();
    cap.started_ms = 0;
    cap.got_audio = false;
    voice::meter_reset(cap.meter);
}

// ---- Native macOS Speech.framework (SFSpeechRecognizer, zero API key, zero model download) ----
fn load_macos_speech() -> bool {
    if !is_macos_host() || !macos_bundle_has_plist_key("NSSpeechRecognitionUsageDescription") {
        return false;
    }
    if !g_speech_checked {
        g_speech_checked = true;
        g_speech_lib = ffi::dlopen("/System/Library/Frameworks/Speech.framework/Speech");
    }
    return g_speech_lib != 0 && macos::cls("SFSpeechRecognizer") != 0;
}

fn macos_speech_available() -> bool {
    if !load_macos_speech() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let cls = macos::cls("SFSpeechRecognizer");
    let st = macos::get(cls, "authorizationStatus");
    return st == 0 || st == 3; // NotDetermined or Authorized
}

// Returns: 1 = authorized, 0 = not determined, -1 = denied/restricted, 2 = unavailable/non-macOS.
fn macos_speech_auth_status() -> i32 {
    if !load_macos_speech() { return 2; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let cls = macos::cls("SFSpeechRecognizer");
    let st = macos::get(cls, "authorizationStatus");
    if st == 3 { return 1; }
    if st == 0 { return 0; }
    return -1;
}

fn macos_request_speech_permission() -> bool {
    if !load_macos_speech() { return false; }
    let isa = window_frame::macos_global_block_isa();
    if isa == 0 { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let cls = macos::cls("SFSpeechRecognizer");
    let blk = init_global_block(g_speech_auth_block_ptr, isa, c_fn_ptr(speech_auth_block_invoke));
    if blk == 0 { return false; }
    g_speech_perm_answered = -1;
    let _ = objc_msg_u64_u64(macos::system.msg, cls, macos::selector("requestAuthorization:"), blk);
    return true;
}

fn poll_speech_permission_result() -> i32 {
    let r = g_speech_perm_answered;
    if r >= 0 { g_speech_perm_answered = -1; }
    return r;
}

fn sf_copy_nsstring(ns: u64, dst: u8[..2048]&) {
    if ns == 0 { return; }
    var tmp: u8[>..] = [];
    if ffi::cstr(macos::get(ns, "UTF8String"), tmp) && tmp.len > 0 {
        let clean = trim(tmp[..]);
        if clean.len > 0 {
            dst.clear();
            let cap = translator::utf8_safe_cap(clean, 2048);
            dst.append(clean[..cap]);
        }
    }
}

export raw fn sf_did_finish_rec(_self: u64, _cmd: u64, task: u64, result: u64) {
    if result == 0 || !voice::accepts_speech_event(task, g_sf_task, g_sf_done) { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let best = macos::get(result, "bestTranscription");
    if best != 0 {
        sf_copy_nsstring(macos::get(best, "formattedString"), g_sf_text);
    }
}

export raw fn sf_did_finish_ok(_self: u64, _cmd: u64, task: u64, ok: u8) {
    if !voice::accepts_speech_event(task, g_sf_task, g_sf_done) { return; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    g_sf_done = true;
    g_sf_ok = ok != 0 && g_sf_text.len > 0;
    if !g_sf_ok && g_sf_err.len == 0 && task != 0 {
        let err = macos::get(task, "error");
        if err != 0 {
            var tmp: u8[>..] = [];
            if ffi::cstr(macos::get(macos::get(err, "localizedDescription"), "UTF8String"), tmp) && tmp.len > 0 {
                let cap = translator::utf8_safe_cap(tmp[..], 128);
                g_sf_err.append(tmp[..cap]);
            }
        }
    }
}

export raw fn sf_was_cancelled(_self: u64, _cmd: u64, task: u64) {
    if !voice::accepts_speech_event(task, g_sf_task, g_sf_done) { return; }
    g_sf_done = true;
    g_sf_ok = false;
}

fn macos_speech_runtime_ready() -> bool {
    if !is_macos_host() { return true; }
    if window_frame::macos_global_block_isa() == 0 { return false; }
    let libobjc = ffi::dlopen("/usr/lib/libobjc.A.dylib");
    if libobjc == 0 { return false; }
    return ffi::dlsym(libobjc, "objc_allocateClassPair") != 0 &&
           ffi::dlsym(libobjc, "class_addMethod") != 0 &&
           ffi::dlsym(libobjc, "objc_registerClassPair") != 0;
}

fn ensure_sf_delegate() -> u64 {
    if g_sf_delegate != 0 { return g_sf_delegate; }
    let libobjc = ffi::dlopen("/usr/lib/libobjc.A.dylib");
    if libobjc == 0 { return 0; }
    let p_alloc = ffi::dlsym(libobjc, "objc_allocateClassPair");
    let p_add = ffi::dlsym(libobjc, "class_addMethod");
    let p_reg = ffi::dlsym(libobjc, "objc_registerClassPair");
    if p_alloc == 0 || p_add == 0 || p_reg == 0 { return 0; }
    var cname: u8[>..] = []; cname.append("KChatSpeechDelegate"); cname.push(0);
    var t_obj: u8[>..] = []; t_obj.append("v@:@@"); t_obj.push(0);
    var t_bool: u8[>..] = []; t_bool.append("v@:@B"); t_bool.push(0);
    var t_one: u8[>..] = []; t_one.append("v@:@"); t_one.push(0);
    let cls = objc_alloc_class(p_alloc, macos::cls("NSObject"), ffi::slice_ptr(cname[..]), 0);
    if cls == 0 { return 0; }
    let _ = objc_add_method(p_add, cls, macos::selector("speechRecognitionTask:didFinishRecognition:"), c_fn_ptr(sf_did_finish_rec), ffi::slice_ptr(t_obj[..]));
    let _ = objc_add_method(p_add, cls, macos::selector("speechRecognitionTask:didFinishSuccessfully:"), c_fn_ptr(sf_did_finish_ok), ffi::slice_ptr(t_bool[..]));
    let _ = objc_add_method(p_add, cls, macos::selector("speechRecognitionTaskWasCancelled:"), c_fn_ptr(sf_was_cancelled), ffi::slice_ptr(t_one[..]));
    objc_reg_class(p_reg, cls);
    g_sf_delegate_cls = cls;
    g_sf_delegate = macos::get(macos::get(cls, "alloc"), "init");
    return g_sf_delegate;
}

fn has_speech_task() -> bool { return g_sf_task != 0; }

fn cancel_macos_speech() {
    // Unbind first, even when Speech synchronously calls back during cancel.
    let task = g_sf_task;
    let recognizer = g_sf_recognizer;
    let pending = task != 0 && !g_sf_done;
    g_sf_task = 0;
    g_sf_recognizer = 0;
    g_sf_done = false;
    g_sf_ok = false;
    g_sf_text.clear();
    g_sf_err.clear();
    g_sf_serial = 0;
    if pending { let _ = macos::get(task, "cancel"); }
    if task != 0 { let _ = macos::get(task, "release"); }
    if recognizer != 0 { let _ = macos::get(recognizer, "release"); }
    if g_sf_wav_dir.len > 0 {
        let _ = remove_dir_all(g_sf_wav_dir[..]);
        g_sf_wav_dir.clear();
    }
}

// Starts async native macOS SFSpeechRecognizer transcription on a 16kHz WAV payload.
fn start_macos_speech_wav(wav: const u8[:], ui_lang: i32, serial: i64, err_out: u8[>..]&) -> bool {
    cancel_macos_speech();
    err_out.clear();
    if !load_macos_speech() {
        err_out.append("macOS Speech requires packaged KChat.app");
        return false;
    }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let cls = macos::cls("SFSpeechRecognizer");
    let auth = macos::get(cls, "authorizationStatus");
    if auth == 0 {
        let isa = window_frame::macos_global_block_isa();
        if isa != 0 {
            let blk = init_global_block(g_speech_auth_block_ptr, isa, c_fn_ptr(speech_auth_block_invoke));
            if blk != 0 {
                let _ = objc_msg_u64_u64(macos::system.msg, cls, macos::selector("requestAuthorization:"), blk);
            }
        }
        err_out.append("Please allow Speech Recognition permission and try again");
        return false;
    }
    if auth != 3 {
        err_out.append("Allow Speech Recognition in System Settings → Privacy & Security");
        return false;
    }

    var tdir: u8[>..] = [];
    if !create_temp_dir("kchat-voice-", tdir) {
        err_out.append("Could not create temporary audio buffer");
        return false;
    }
    if tdir.len > 1024 {
        let _ = remove_dir_all(tdir[..]);
        err_out.append("Temporary audio path too long");
        return false;
    }
    let wpath: u8[>..] = str(tdir[..], "/clip.wav");
    if !write_file_atomic(wpath[..], wav) {
        let _ = remove_dir_all(tdir[..]);
        err_out.append("Could not write temporary audio clip");
        return false;
    }
    let loc_id = if ui_lang == message::LANG_ZH { "zh-CN" }
        else if ui_lang == message::LANG_FA { "fa-IR" }
        else { "en-US" };
    let nsloc = macos::call(macos::cls("NSLocale"), "localeWithLocaleIdentifier:", macos::string(loc_id));
    let rec = macos::call(macos::get(cls, "alloc"), "initWithLocale:", nsloc);
    if rec == 0 || macos::get(rec, "isAvailable") == 0 {
        if rec != 0 { let _ = macos::get(rec, "release"); }
        let _ = delete_file(wpath[..]);
        let _ = remove_dir_all(tdir[..]);
        err_out.append("macOS Speech Recognizer unavailable for this locale");
        return false;
    }
    let mq = macos::get(macos::cls("NSOperationQueue"), "mainQueue");
    if mq != 0 {
        let _ = macos::call(rec, "setQueue:", mq);
    }
    let url = macos::call(macos::cls("NSURL"), "fileURLWithPath:", macos::string(wpath[..]));
    let req = macos::call(macos::get(macos::cls("SFSpeechURLRecognitionRequest"), "alloc"), "initWithURL:", url);
    if req == 0 {
        let _ = macos::get(rec, "release");
        let _ = delete_file(wpath[..]);
        let _ = remove_dir_all(tdir[..]);
        err_out.append("Could not create speech recognition request");
        return false;
    }
    // KChat inserts only the final result, never a provisional hypothesis.
    objc_msg_void_u8(macos::system.msg, req, macos::selector("setShouldReportPartialResults:"), 0);
    let del = ensure_sf_delegate();
    if del == 0 {
        let _ = macos::get(req, "release");
        let _ = macos::get(rec, "release");
        let _ = delete_file(wpath[..]);
        let _ = remove_dir_all(tdir[..]);
        err_out.append("Speech delegate init failed");
        return false;
    }
    g_sf_done = false;
    g_sf_ok = false;
    g_sf_text.clear();
    g_sf_err.clear();
    g_sf_serial = serial;
    g_sf_wav_dir.append(tdir[..]);

    let task = objc_msg_u64_u64_u64(macos::system.msg, rec, macos::selector("recognitionTaskWithRequest:delegate:"), req, del);
    let _ = macos::get(req, "release");
    if task == 0 {
        let _ = macos::get(rec, "release");
        cancel_macos_speech();
        err_out.append("Failed to start macOS Speech recognition");
        return false;
    }
    let _ = macos::get(task, "retain");
    g_sf_recognizer = rec;
    g_sf_task = task;
    return true;
}

// Polls native macOS Speech task: returns 0 = running, 1 = finished ok, -1 = failed.
fn poll_macos_speech(serial: i64, out_text: u8[>..]&, err_out: u8[>..]&) -> i32 {
    out_text.clear();
    err_out.clear();
    if g_sf_task == 0 || g_sf_serial != serial { return 0; }
    if !g_sf_done { return 0; }
    if g_sf_text.len > 0 { out_text.append(g_sf_text[..]); }
    let ok = g_sf_ok;
    if g_sf_err.len > 0 { err_out.append(g_sf_err[..]); }
    cancel_macos_speech();
    if ok && out_text.len > 0 { return 1; }
    if err_out.len == 0 { err_out.append("No speech recognized"); }
    return -1;
}
