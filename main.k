// KChat — 100% Pure-K Native Desktop IM Client
// Powered by `kgpui` (`kense-labs/kgpui`), `k-gfx`, `k-ui`, and K stdlib (`http.client`, `net`, `json`).

import std;
import json;
import os;
import ffi;
import kgpui;
import kgpui.macos;
import kgpui.macos_ime;
import kgpui.desktop;
import gfx;
import ui;
import src.interfaces.window_frame;
import src.interfaces.pointer_input;
import src.interfaces.navigation_smoke;
import src.interfaces.theme;
import src.interfaces.brand;
import src.interfaces.emoji;
import src.interfaces.gallery;
import src.interfaces.media_io;
import src.interfaces.screen_cap;
import src.interfaces.screenshot;
import src.interfaces.text_select;
import src.interfaces.voice_io;
import src.domain.thumbnail;
import src.domain.media_queue;
import src.interfaces.composer;
import src.application.chat_state;
import src.application.draft_transfer;
import src.domain.link_preview;
import src.domain.activity;
import src.domain.release_info;
import src.domain.translator;
import src.domain.voice;
import src.domain.message;
import src.infrastructure.preferences;
import src.infrastructure.draft_writer;
import src.infrastructure.api_client;
import src.infrastructure.async_net;
import src.infrastructure.voice_client;
import src.infrastructure.updater;
import src.infrastructure.ws_client;
import src.domain.kcode_model;
import src.infrastructure.kcode_runtime;
import src.application.kcode_workbench;
import src.interfaces.kcode_work_ui;
import src.interfaces.motion;
import src.interfaces.ui;
import ktrade_core;
import ktrade_render;
import kense_plugin_protocol;
import src.interfaces.trade_surface;
import src.application.trade_analysis;

// Auto-update cadence: 5 min periodic check (server caches GitHub metadata for 60s),
// immediate re-check on window focus / tray resume if >= 60s since last check, 60s error retry.
const AUTO_UPDATE_INTERVAL_MS:   i64 = 300000;
const AUTO_UPDATE_RESUME_GAP_MS: i64 = 60000;
const AUTO_UPDATE_RETRY_MS:      i64 = 60000;

// SDL expects window coordinates, while kgpui lays out in drawable pixels.
extern fn input_windows(count: u64) -> u64 = "SDL_GetWindows";
extern fn free_window_list(list: u64) = "SDL_free";

fn input_window() -> u64 {
    let list = input_windows(0);
    if list == 0 { return 0; }
    defer free_window_list(list);
    return ffi::load_u64(list);
}
extern fn keyboard_window() -> u64 = "SDL_GetKeyboardFocus";
extern fn input_window_size(window: u64, w: u64, h: u64) -> bool = "SDL_GetWindowSize";
extern fn set_input_area(window: u64, area: u64, cursor: i32) -> bool = "SDL_SetTextInputArea";
extern fn create_system_cursor(id: i32) -> u64 = "SDL_CreateSystemCursor";
extern fn set_cursor(cursor: u64) -> bool = "SDL_SetCursor";
extern fn destroy_cursor(cursor: u64) = "SDL_DestroyCursor";

fn position_candidates(window: u64, view: kgpui::Rect, caret: kgpui::Rect) -> bool {
    if window == 0 || view.w <= 0 || view.h <= 0 || caret.h <= 0 { return false; }
    let rect = ffi::alloc(16);
    if rect == 0 { return false; }
    defer ffi::free(rect);
    if !input_window_size(window, rect, rect + 4) { return false; }
    let sx = ffi::load_i32(rect) / view.w;
    let sy = ffi::load_i32(rect + 4) / view.h;
    ffi::store_i32(rect, (caret.x * sx) as! i32);
    ffi::store_i32(rect + 4, (caret.y * sy) as! i32);
    ffi::store_i32(rect + 8, 1);
    ffi::store_i32(rect + 12, (caret.h * sy) as! i32);
    return set_input_area(window, rect, 0);
}

fn decode_preview(rgba: u8[>..<]&, bytes: const u8[:]) -> i64, i64, bool {
    return media_io::decode_image_fast(rgba, bytes, 1600);
}

fn rotate_rgba_cw(src: const u8[:], sw: i64, sh: i64, rot: i32, dst: u8[>..<]&) -> i64, i64 {
    dst.clear();
    if sw <= 0 || sh <= 0 || src.len < sw * sh * 4 { return 0, 0; }
    let r = ((rot % 4) + 4) % 4;
    if r == 0 {
        dst.append(src[0..(sw * sh * 4)]);
        return sw, sh;
    }
    let dw = if r == 1 || r == 3 { sh } else { sw };
    let dh = if r == 1 || r == 3 { sw } else { sh };
    dst.resize(dw * dh * 4, 0);
    for y in sh {
        for x in sw {
            let si = (y * sw + x) * 4;
            let dx = if r == 1 { sh - 1 - y } else if r == 2 { sw - 1 - x } else { y };
            let dy = if r == 1 { x } else if r == 2 { sh - 1 - y } else { sw - 1 - x };
            let di = (dy * dw + dx) * 4;
            dst[di] = src[si];
            dst[di + 1] = src[si + 1];
            dst[di + 2] = src[si + 2];
            dst[di + 3] = src[si + 3];
        }
    }
    return dw, dh;
}

fn copy_preview_image(st: const chat_state::KChatState&, src_rgba: const u8[:], sw: i64, sh: i64) -> bool {
    let raw = st.attachment_bytes[..];
    if st.photo_rot == 0 && raw.len >= 8 && raw[0] == 0x89 && raw[1] == 0x50 && raw[2] == 0x4e && raw[3] == 0x47 {
        return media_io::write_clipboard_png(raw);
    }
    if sw <= 0 || sh <= 0 || src_rgba.len < sw * sh * 4 { return false; }
    var rot_rgba: u8[>..<] = [];
    let rw, rh = rotate_rgba_cw(src_rgba, sw, sh, st.photo_rot, rot_rgba);
    if rw <= 0 || rh <= 0 { return false; }
    var png_out: u8[>..] = [];
    if !media_io::encode_png_fast(rot_rgba[..], rw, rh, png_out) { return false; }
    return media_io::write_clipboard_png(png_out[..]);
}

struct AttCacheSlot {
    mid:   u8[..128] = "",
    start: i64       = 0,
    len:   i64       = 0,
    used:  i64       = 0,
}

root struct AttCache {
    slots: AttCacheSlot[>..] = [],
    blob:  u8[>..]           = [],
    tick:  i64               = 0,
}

fn att_cache_get(c: AttCache&, mid: const u8[:], out: u8[>..]&) -> bool {
    c.tick += 1;
    for i in c.slots.len {
        let s = c.slots[i];
        if s.mid[..] == mid && s.len > 0 && s.start >= 0 && s.start + s.len <= c.blob.len {
            c.slots[i].used = c.tick;
            out.clear();
            out.append(c.blob[s.start..s.start + s.len]);
            return true;
        }
    }
    return false;
}

fn att_cache_put(c: AttCache&, mid: const u8[:], data: const u8[:]) {
    if mid.len == 0 || data.len == 0 || data.len > 8388608 { return; }
    c.tick += 1;
    for i in c.slots.len {
        if c.slots[i].mid[..] == mid {
            c.slots[i].used = c.tick;
            return;
        }
    }
    if c.blob.len + data.len > 32 * 1024 * 1024 || c.slots.len >= 12 {
        c.slots.clear();
        c.blob.clear();
    }
    let start = c.blob.len;
    c.blob.append(data);
    var sl = AttCacheSlot { start: start, len: data.len, used: c.tick, .. };
    chat_state::set128(sl.mid, mid);
    c.slots.push(sl);
}

struct LinkThumbEntry {
    url:   u8[..512]    = "",
    asset: kgpui::Asset = kgpui::Asset { 0, 0, 0, 0 },
    used:  i64          = 0,
}

root struct LinkThumbCache {
    entries: LinkThumbEntry[>..] = [],
    serial:  i64                 = 0,
    tick:    i64                 = 0,
}

// Center-crops RGBA into a square and masks rounded 10% corners for Feishu-style 60dp preview thumbs.
fn crop_square_rounded(src: const u8[:], sw: i64, sh: i64, dst: u8[>..<]&) -> i64 {
    dst.clear();
    if sw <= 0 || sh <= 0 || src.len < sw * sh * 4 { return 0; }
    let side = if sw < sh { sw } else { sh };
    let ox = (sw - side) / 2;
    let oy = (sh - side) / 2;
    dst.resize(side * side * 4, 0);
    let radius = if side >= 20 { side / 10 } else { 2 };
    let r2 = 4 * radius * radius;
    for y in side {
        let dy = radius * 2 - 1 - 2 * (if y < side / 2 { y } else { side - 1 - y });
        for x in side {
            let dx = radius * 2 - 1 - 2 * (if x < side / 2 { x } else { side - 1 - x });
            let si = ((oy + y) * sw + (ox + x)) * 4;
            let di = (y * side + x) * 4;
            let a: i64 = src[si + 3];
            if a < 255 {
                for c in 3 { dst[di + c] = ((src[si + c] * a + 240 * (255 - a)) / 255) as! u8; }
            } else {
                dst[di] = src[si]; dst[di + 1] = src[si + 1]; dst[di + 2] = src[si + 2];
            }
            dst[di + 3] = if dx > 0 && dy > 0 && dx * dx + dy * dy > r2 { 0 } else { 255 };
        }
    }
    return side;
}

fn link_thumb_find(c: LinkThumbCache&, url: const u8[:], out: kgpui::Asset&) -> bool {
    c.tick += 1;
    for i in c.entries.len {
        if c.entries[i].url[..] == url && c.entries[i].asset.key > 0 {
            c.entries[i].used = c.tick;
            out = c.entries[i].asset;
            return true;
        }
    }
    return false;
}

fn link_thumb_put(c: LinkThumbCache&, images: desktop::Images&, url: const u8[:], rgba: const u8[:], side: i64) -> bool {
    if url.len == 0 || side <= 0 || rgba.len < side * side * 4 { return false; }
    c.tick += 1;
    c.serial += 1;
    var slot: i64 = -1;
    for i in c.entries.len {
        if c.entries[i].url[..] == url { slot = i; break; }
    }
    if slot < 0 {
        if c.entries.len < 32 {
            slot = c.entries.len;
            c.entries.push(LinkThumbEntry { .. });
        } else {
            slot = 0;
            for i in 1..c.entries.len {
                if c.entries[i].used < c.entries[slot].used { slot = i; }
            }
        }
    }
    if c.entries[slot].asset.key > 0 { let _ = desktop::unload_asset(images, c.entries[slot].asset.key); }
    let asset = kgpui::Asset { 850000 + slot, c.serial, side, side };
    if !desktop::upload_asset(images, asset, rgba) {
        c.entries[slot].asset = kgpui::Asset { 0, 0, 0, 0 };
        return false;
    }
    link_preview::cpy512(c.entries[slot].url, url);
    c.entries[slot].asset = asset;
    c.entries[slot].used = c.tick;
    return true;
}

// Access the native pasteboard solely on a user paste gesture. A private
// board exercises the same decoding path during offscreen verification.
fn paste_from_board(st: chat_state::KChatState&, field: i32&, board: macos::Pasteboard&, text: u8[>..]&) -> bool {
    var item = kgpui::ClipboardItem { .. };
    if board.read_item(item) {
        if kchat_ui::paste_image(st, field, item) { return true; }
        let _ = item.clipboard_string(text);
        if text.len > 0 { return false; }
    }
    var tiff_png: u8[>..] = [];
    if media_io::read_macos_pasteboard_tiff_as_png(tiff_png) {
        return kchat_ui::paste_image_bytes(st, field, tiff_png[..]);
    }
    return false;
}

fn paste_work_image_bytes(prefs_dir: const u8[:], now_ms: i64, is_jpeg: bool, raw: const u8[:]) -> bool {
    if raw.len == 0 || raw.len > 20 * 1024 * 1024 { return false; }
    let ext = if is_jpeg { ".jpg" } else { ".png" };
    let dst = str(prefs_dir, "/work_paste_", now_ms, ext);
    if !write_file(dst[..], raw) { return false; }
    return kcode_workbench::add_attachment(kcode_workbench::g_wb, dst[..], raw.len);
}

fn paste_work_from_board(prefs_dir: const u8[:], now_ms: i64, board: macos::Pasteboard&, text: u8[>..]&) -> bool {
    var item = kgpui::ClipboardItem { .. };
    if board.read_item(item) {
        if item.entries.len == 1 && item.valid_item() {
            let entry = item.entries[0];
            if entry.kind == kgpui::ClipboardKind.Png || entry.kind == kgpui::ClipboardKind.Jpeg {
                return paste_work_image_bytes(prefs_dir, now_ms, entry.kind == kgpui::ClipboardKind.Jpeg, item.bytes[entry.start..entry.end]);
            }
        }
        let _ = item.clipboard_string(text);
        if text.len > 0 { return false; }
    }
    var tiff_png: u8[>..] = [];
    if media_io::read_macos_pasteboard_tiff_as_png(tiff_png) {
        return paste_work_image_bytes(prefs_dir, now_ms, false, tiff_png[..]);
    }
    return false;
}

fn parse_flag_smoke() -> bool {
    let a = args();
    for i in 1..a.len {
        if a[i] == "--smoke" || a[i] == "smoke" { return true; }
    }
    return false;
}

fn parse_flag_demo() -> bool {
    let a = args();
    for i in 1..a.len {
        if a[i] == "--demo" { return true; }
    }
    return false;
}

fn parse_flag_dev() -> bool {
    let a = args();
    for i in 1..a.len {
        if a[i] == "--dev" { return true; }
    }
    var dev_env: u8[>..] = [];
    return env("KCHAT_DEV", dev_env) && (dev_env[..] == "1" || dev_env[..] == "true");
}

fn try_load_font_file(paths: const (const u8[:])[:], buf: u8[>..]&) -> bool {
    for p in paths {
        buf.clear();
        if read_file(p, buf) && buf.len > 0 {
            return true;
        }
    }
    return false;
}

fn add_system_cjk(buf: u8[>..]&, faces: kgpui::TrueTypeFace[>..]&) -> bool {
    var path: u8[>..] = [];
    if !window_frame::cjk_path(path) || !read_file(path[..], buf) { return false; }
    var medium:  i64      = -1;
    var regular: i64      = -1;
    var bold:    i64      = -1;
    var name:    u8[>..<] = [];
    for i in kgpui::font_count(buf[..]) {
        let face, ok = kgpui::truetype(buf[..], i);
        if !ok || !face.font_name(name, 6) { continue; }
        if name[..] == "PingFangSC-Medium" { medium = i; }
        if name[..] == "PingFangSC-Regular" { regular = i; }
        if name[..] == "PingFangSC-Semibold" { bold = i; }
        if medium >= 0 && regular >= 0 && bold >= 0 { break; }
    }
    if regular < 0 { buf.clear(); return false; }
    for index in [regular, medium, bold] {
        if index < 0 { continue; }
        let face, ok = kgpui::truetype(buf[..], index);
        if ok { faces.push(face); }
    }
    return true;
}

fn make_prefs(st: const chat_state::KChatState&) -> preferences::Desktop {
    var p = preferences::Desktop {
        dark:                      st.dark,
        zh:                        st.zh,
        reduced_motion:            st.reduced_motion,
        modified_return:           st.modified_return,
        accent:                    st.accent,
        lang_manual:               st.lang_manual,
        notify_sound:              st.notify_sound,
        notify_dnd:                st.notify_dnd,
        theme_mode:                st.theme_mode,
        font_size_level:           st.font_size_level,
        compact_density:           st.compact_density,
        sidebar_width:             st.sidebar_width,
        composer_height:           st.composer_height,
        notify_preview:            st.notify_preview,
        notify_dock_badge:         st.notify_dock_badge,
        notify_mention_only:       st.notify_mention_only,
        intro_seen:                st.intro_seen,
        activity_enabled:          st.activity_enabled,
        activity_show_x:           st.activity_show_x,
        activity_show_github:      st.activity_show_github,
        activity_notify:           st.activity_notify,
        activity_refresh_minutes:  st.activity_refresh_minutes,
        kcode_provider_executable: st.kcode_provider_executable,
        kcode_provider_args:       st.kcode_provider_args,
        ..
    };
    if kcode_workbench::g_wb.custom_exec.len > 0 {
        p.kcode_provider_executable.clear();
        p.kcode_provider_executable.append(kcode_workbench::g_wb.custom_exec[..]);
        p.kcode_provider_args.clear();
        p.kcode_provider_args.append(kcode_workbench::g_wb.custom_args[..]);
    }
    p.notify_sound_name = st.notify_sound_name;
    p.device_id = st.device_id;
    p.server_url = st.in_server;
    p.zhipu_api_key = st.zhipu_api_key;
    p.lang = st.lang;
    p.rtl_mode = st.rtl_mode;
    p.voice_engine = st.voice_engine;
    p.voice_device = st.voice_device;
    p.voice_model.clear();
    p.voice_model.append(voice::model_id(st.voice_model_idx));
    p.voice_auto_translate = st.voice_auto_translate;
    p.screenshot_hide_window = st.screenshot_hide_window;
    p.activity_x_feed_url = st.activity_x_feed_url;
    p.activity_github_feed_url = st.activity_github_feed_url;
    return p;
}

fn prefs_changed(a: const preferences::Desktop&, b: const preferences::Desktop&) -> bool {
    return a.dark != b.dark || a.zh != b.zh || a.lang_manual != b.lang_manual ||
           a.lang != b.lang || a.rtl_mode != b.rtl_mode ||
           a.voice_engine != b.voice_engine || a.voice_device[..] != b.voice_device[..] ||
           a.voice_model[..] != b.voice_model[..] || a.voice_auto_translate != b.voice_auto_translate ||
           a.screenshot_hide_window != b.screenshot_hide_window ||
           a.reduced_motion != b.reduced_motion || a.modified_return != b.modified_return ||
           a.accent != b.accent || a.notify_sound != b.notify_sound || a.notify_dnd != b.notify_dnd ||
           a.theme_mode != b.theme_mode || a.font_size_level != b.font_size_level ||
           a.compact_density != b.compact_density || a.sidebar_width != b.sidebar_width ||
           a.composer_height != b.composer_height ||
           a.notify_preview != b.notify_preview || a.notify_dock_badge != b.notify_dock_badge ||
           a.notify_mention_only != b.notify_mention_only || a.intro_seen != b.intro_seen ||
           a.activity_enabled != b.activity_enabled || a.activity_show_x != b.activity_show_x ||
           a.activity_show_github != b.activity_show_github || a.activity_notify != b.activity_notify ||
           a.activity_refresh_minutes != b.activity_refresh_minutes ||
           a.activity_x_feed_url[..] != b.activity_x_feed_url[..] ||
           a.activity_github_feed_url[..] != b.activity_github_feed_url[..] ||
           a.kcode_provider_executable[..] != b.kcode_provider_executable[..] ||
           a.kcode_provider_args[..] != b.kcode_provider_args[..] ||
           a.notify_sound_name[..] != b.notify_sound_name[..] || a.device_id[..] != b.device_id[..] ||
           a.server_url[..] != b.server_url[..] || a.zhipu_api_key[..] != b.zhipu_api_key[..];
}

fn sync_badges(st: const chat_state::KChatState&, last_dock: i64&, last_tray: i64&) {
    let unread = chat_state::status_unread(st);
    let dock = if st.session.active && st.notify_dock_badge { unread + chat_state::incoming_count(st) } else { 0 };
    if dock != last_dock {
        window_frame::set_dock_badge(dock);
        last_dock = dock;
    }
    if unread != last_tray {
        window_frame::set_status_badge(unread);
        last_tray = unread;
    }
}

fn dispatch_os_notification(st: const chat_state::KChatState&, media: const gallery::Gallery&, faces: const kgpui::TrueTypeFace[:]) {
    let sid = if st.notify_sender_id.len > 0 { st.notify_sender_id[..] } else { st.notify_target[..] };
    let sname = if st.notify_sender_name.len > 0 { st.notify_sender_name[..] } else { st.notify_title[..] };
    var av_png: u8[>..] = [];
    var got_av = gallery::avatar_png(media, sid, av_png);
    if !got_av && st.notify_channel == 2 && st.notify_target.len > 0 {
        got_av = gallery::avatar_png(media, st.notify_target[..], av_png);
    }
    if !got_av {
        var init_lbl: u8[>..] = [];
        kchat_ui::avatar_label(sname, init_lbl);
        let seed = if sid.len > 0 { sid } else { sname };
        let _ = gallery::render_monogram_png(faces, seed, init_lbl[..], av_png);
    }
    let _ = window_frame::post_notification(st.notify_title[..], st.notify_subtitle[..], st.notify_body[..],
        sid, sname, st.notify_target[..], st.notify_channel, av_png[..]);
}

fn queue_drafts(st: chat_state::KChatState&, writer: draft_writer::Writer&) {
    if !st.drafts_dirty { return; }
    var snapshot = preferences::SavedDrafts { .. };
    chat_state::export_drafts(st, snapshot);
    st.drafts_dirty = !draft_writer::submit(writer, snapshot);
}

fn voice_refresh_models(st: chat_state::KChatState&) {
    var root: u8[>..] = [];
    let ok_r = voice_client::models_root_dir(root);
    var cli: u8[>..] = [];
    st.voice_cli_ready = voice_client::find_whisper_cli(root[..], cli);
    for i in 3 {
        st.voice_model_installed[i] = ok_r && voice_client::is_model_installed(root[..], i as! i32);
    }
    let sel = voice::clamp_model_idx(st.voice_model_idx);
    if !st.voice_model_installed[sel] {
        for i in 3 {
            if st.voice_model_installed[i] {
                st.voice_model_idx = i as! i32;
                break;
            }
        }
    }
}

fn voice_refresh_devices(st: chat_state::KChatState&) {
    var devs: voice_io::AudioDevice[>..] = [];
    voice_io::list_recording_devices(devs);
    st.voice_devices.clear();
    for d in devs {
        var it = api_client::StrItem { .. };
        chat_state::set256(it.val, d.name[..]);
        st.voice_devices.push(it);
    }
}

fn voice_cancel_all(st: chat_state::KChatState&, vcap: voice_io::Capture&) {
    chat_state::cancel_voice_state(st);
    st.voice_action_req = 0;
    voice_io::stop_capture(vcap);
    voice_io::cancel_macos_speech();
}

fn voice_begin_session(st: chat_state::KChatState&, vcap: voice_io::Capture&,
                       asking_mic: bool&, asking_speech: bool&, hold_mode: bool, now_ms: i64) -> bool {
    let muted_locked = st.active_ch_type == 2 && st.group_silent && st.group_role == 0;
    if !st.session.active || st.nav != chat_state::NAV_CHATS || !st.has_active_conv ||
       st.modal != chat_state::MODAL_NONE || st.finding || muted_locked {
        return false;
    }
    if voice::is_active_phase(st.voice_phase) { return false; }
    if asking_mic || asking_speech { return false; }
    voice_refresh_models(st);
    let local_ready = st.voice_cli_ready && chat_state::selected_voice_model_installed(st);
    let speech = if st.voice_engine == voice::ENGINE_ZHIPU || (st.voice_engine == voice::ENGINE_AUTO && local_ready) {
        2
    } else { voice_io::macos_speech_auth_status() };
    let backend = voice::resolve_engine(st.voice_engine, voice_client::has_cloud_asr_config(st.zhipu_api_key[..]),
        speech != 2, local_ready);
    if backend == voice::ENGINE_AUTO {
        st.modal = chat_state::MODAL_VOICE_SETUP;
        return false;
    }
    if backend == voice::ENGINE_SYSTEM && speech == -1 {
        st.modal = chat_state::MODAL_SPEECH_PERM;
        return false;
    }
    let perm = voice_io::macos_mic_permission_status();
    if perm == 0 {
        asking_mic = voice_io::macos_request_mic_permission();
        if !asking_mic { st.modal = chat_state::MODAL_MIC_PERM; }
        return false;
    }
    if perm == 1 && backend == voice::ENGINE_SYSTEM && speech == 0 {
        asking_speech = voice_io::macos_request_speech_permission();
        if !asking_speech { st.modal = chat_state::MODAL_SPEECH_PERM; }
        return false;
    }
    if !voice::may_record(backend, voice_io::is_macos_host(), perm, speech) {
        st.modal = if perm == 1 { chat_state::MODAL_SPEECH_PERM } else { chat_state::MODAL_MIC_PERM };
        return false;
    }
    st.voice_backend = backend;
    var err: u8[>..] = [];
    if !voice_io::start_capture(vcap, st.voice_device[..], now_ms, err, st.zh) {
        chat_state::notify_toast(st, if err.len > 0 { err[..] } else { theme::tr(st.zh, "Could not open microphone", "无法打开麦克风") });
        return false;
    }
    // Capture start timestamp AFTER CoreAudio/SDL3 device open completes (USB/Display mics can take 1-4s to wake).
    let cap_ready_ms = ws_client::now_ms();
    vcap.started_ms = cap_ready_ms;
    voice::meter_start(vcap.meter, cap_ready_ms);
    st.voice_serial += 1;
    st.voice_phase = voice::PHASE_STARTING;
    st.voice_start_ms = cap_ready_ms;
    st.voice_hold_mode = hold_mode;
    st.voice_send_on_done = false;
    st.voice_levels.clear();
    st.voice_elapsed_sec = 0;
    chat_state::set128(st.voice_target, st.active_target[..]);
    st.voice_ch_type = st.active_ch_type;
    return true;
}

fn voice_finish_session(st: chat_state::KChatState&, vcap: voice_io::Capture&,
                        net_worker: async_net::Worker&, now_ms: i64) -> bool {
    if st.voice_phase != voice::PHASE_STARTING && st.voice_phase != voice::PHASE_LISTENING {
        return false;
    }
    let _ = voice_io::poll_capture(vcap, now_ms);
    voice_io::finish_capture(vcap);
    if vcap.pcm.len < 3200 {
        voice_cancel_all(st, vcap);
        chat_state::notify_toast(st, theme::tr(st.zh, "No speech recognized", "未识别到语音内容"));
        return true;
    }
    var wav: u8[>..] = [];
    voice::encode_wav(vcap.pcm[..], voice::SAMPLE_RATE, wav);
    vcap.pcm.clear();
    st.voice_phase = voice::PHASE_FINALIZING;
    st.voice_finalizing_ms = ws_client::mono_ms();
    let engine = st.voice_backend;
    let lang_hint = if st.lang == message::LANG_ZH { "zh" }
        else if st.lang == message::LANG_FA { "fa" }
        else { "en" };
    if engine == voice::ENGINE_LOCAL {
        var root: u8[>..] = [];
        var path: u8[>..] = [];
        let idx = voice::clamp_model_idx(st.voice_model_idx);
        if voice_client::models_root_dir(root) && voice_client::is_model_installed(root[..], idx) {
            voice_client::model_file_path(root[..], idx, path);
            if async_net::request_voice_asr(net_worker, st.voice_serial, wav[..], lang_hint, "", root[..], path[..]) { return true; }
        }
        voice_cancel_all(st, vcap);
        chat_state::notify_toast(st, theme::tr(st.zh, "Check the local model and retry", "请检查本地模型后重试"));
        return true;
    }
    if engine == voice::ENGINE_ZHIPU {
        if !async_net::request_voice_asr(net_worker, st.voice_serial, wav[..], lang_hint, st.zhipu_api_key[..]) {
            voice_cancel_all(st, vcap);
            chat_state::notify_toast(st, theme::tr(st.zh, "Voice transcription busy, try again", "语音识别队列繁忙，请重试"));
        }
        return true;
    }
    if engine == voice::ENGINE_SYSTEM {
        var serr: u8[>..] = [];
        if !voice_io::start_macos_speech_wav(wav[..], st.lang, st.voice_serial, serr) {
            voice_cancel_all(st, vcap);
            chat_state::notify_toast(st, if serr.len > 0 { serr[..] } else { theme::tr(st.zh, "macOS Speech unavailable", "系统语音识别不可用") });
        }
        return true;
    }
    voice_cancel_all(st, vcap);
    chat_state::notify_toast(st, theme::tr(st.zh,
        "Configure Zhipu API Key in Settings → Language & Translation to enable voice input",
        "请在「设置 → 语言与翻译」填写智谱 API Key（或使用打包版 KChat.app）启用语音输入"));
    return true;
}

fn is_grouped_continuation(st: const chat_state::KChatState&, index: i64) -> bool {
    if index <= 0 || index >= st.messages.len { return false; }
    let m = st.messages[index];
    if m.is_recalled || m.msg_type[..] == message::MSG_SYS || m.sender_id.len == 0 { return false; }
    var pi = index - 1;
    while pi >= 0 {
        let pm = st.messages[pi];
        if pm.conv_target[..] == m.conv_target[..] && pm.channel_type == m.channel_type {
            return !pm.is_recalled && pm.msg_type[..] != message::MSG_SYS &&
                   pm.sender_id[..] == m.sender_id[..] &&
                   m.msg_time - pm.msg_time >= 0 && m.msg_time - pm.msg_time < 180000 &&
                   (m.msg_time / 1000 + 28800) / 86400 == (pm.msg_time / 1000 + 28800) / 86400;
        }
        pi -= 1;
    }
    return false;
}

fn step_conversation(st: chat_state::KChatState&, wsc: ws_client::WsClient&, active_field: i32&, delta: i64) -> bool {
    var visible: i64[>..] = [];
    for i in st.conversations.len {
        let c = st.conversations[i];
        if st.conv_filter == chat_state::FILTER_UNREAD && c.unread_count <= 0 && !c.unread_tag { continue; }
        if st.conv_filter == chat_state::FILTER_GROUPS && c.channel_type != 2 { continue; }
        if st.conv_filter == chat_state::FILTER_PINNED && !c.is_top { continue; }
        visible.push(i);
    }
    if visible.len == 0 { return false; }
    var cur: i64 = -1;
    for vi in visible.len {
        let c = st.conversations[visible[vi]];
        if st.has_active_conv && c.target_id[..] == st.active_target[..] && c.channel_type == st.active_ch_type {
            cur = vi;
            break;
        }
    }
    let next_vi = if cur < 0 { 0 } else { (cur + delta + visible.len) % visible.len };
    return kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SELECT_CONV_BASE + visible[next_vi]);
}

fn paint_overlay_scrollbars(scene: kgpui::Scene&, tree: kgpui::Tree&, st: const chat_state::KChatState&, ui_dpi: f32, modal_only: bool = false) {
    let ink = if st.dark { theme::hex(0xd8deec) } else { theme::hex(0x1f2430) };
    let base_op: f32 = if st.dark { 0.42 } else { 0.30 };
    let bar_w = 5.0 * ui_dpi;
    let margin = 4.0 * ui_dpi;
    for si in motion::engine.scrolls.len {
        let slot = motion::engine.scrolls[si];
        if !slot.active || slot.bar_alpha <= 0.01 { continue; }
        let is_modal_scroll = (slot.id >= 27010 && slot.id <= 27030) || slot.id == 27905 || slot.id == 28013 ||
            slot.id == 28510 || slot.id == 28560 || slot.id == 28606 || slot.id == 28806 || slot.id == 28906;
        if is_modal_scroll != modal_only { continue; }
        let sh = kgpui::scroll_handle(slot.id);
        let lim = sh.max_offset(tree).y;
        if lim <= 1.0 { continue; }
        let box = sh.bounds(tree);
        if box.w <= bar_w * 3.0 || box.h <= 32.0 * ui_dpi { continue; }
        let track_h = box.h - margin * 2.0;
        if track_h <= 16.0 * ui_dpi { continue; }
        let raw_thumb = track_h * (track_h / (track_h + lim));
        let min_thumb = 24.0 * ui_dpi;
        let thumb_h = if raw_thumb < min_thumb { min_thumb } else if raw_thumb > track_h { track_h } else { raw_thumb };
        let off_y = sh.offset(tree).y;
        // MessageList (230) uses flex_col_reverse: off_y=0 is bottom, off_y=lim is top.
        // Normal columns: off_y=0 is top, off_y=-lim is bottom.
        var prog: f32 = if slot.id == 230 { 1.0 - (off_y / lim) } else { (-off_y) / lim };
        if prog < 0.0 { prog = 0.0; } else if prog > 1.0 { prog = 1.0; }
        let tx = box.x + box.w - bar_w - margin;
        let ty = box.y + margin + prog * (track_h - thumb_h);
        let thumb_r = kgpui::Rect { tx, ty, bar_w, thumb_h };
        let op = slot.bar_alpha * base_op;
        scene.commands.push(kgpui::Command { box, thumb_r, ink, kgpui::Paint.Fill { bar_w * 0.5 }, op });
    }
}

fn stage_composer_path(st: chat_state::KChatState&, field: i32&, path: const u8[:]) -> bool {
    if !chat_state::stage_file_path(st, path) {
        if st.err_modal.len > 0 { chat_state::notify_toast(st, st.err_modal[..]); }
        return false;
    }
    st.choosing_avatar = false;
    st.choosing_group_avatar = false;
    return kchat_ui::queue_composer_attachment(st, field);
}

fn draft_slot(id: i64) -> i64
    requires valid_id: id >= 35200000 && id < 35200032
    ensures bounded: result >= 0 && result < 32
    ensures roundtrip: result + 35200000 == id
{
    return id - 35200000;
}

fn paint_draft_images(st: const chat_state::KChatState&, tree: const kgpui::Tree&, images: desktop::Images&,
                      scene: kgpui::Scene&, versions: i64[32]&, popup: kgpui::Rect) {
    // Never reuse a different draft's image after a removal, reorder, or logout.
    for i in 32 {
        if versions[i] != 0 && (i >= st.draft_attachments.len || st.draft_attachments[i].id != versions[i]) {
            let _ = desktop::unload_asset(images, 860000 + i);
            versions[i] = 0;
        }
    }
    if st.draft_attachments.len == 0 || st.nav != chat_state::NAV_CHATS || st.modal != chat_state::MODAL_NONE { return; }
    var clip = kgpui::Rect { .. };
    for node in tree.nodes {
        if node.id == 2470 { clip = node.bounds; break; }
    }
    if clip.w <= 0 || clip.h <= 0 { return; }
    for node in tree.nodes {
        if node.id < 35200000 || node.id >= 35200032 { continue; }
        let i = draft_slot(node.id);
        if i >= st.draft_attachments.len || !chat_state::current_draft_attachment(st, st.draft_attachments[i]) { continue; }
        let r = node.bounds;
        if r.y + r.h <= clip.y || r.y >= clip.y + clip.h { continue; }
        if popup.w > 0 && r.x < popup.x + popup.w && r.x + r.w > popup.x && r.y < popup.y + popup.h && r.y + r.h > popup.y { continue; }
        let thumb = chat_state::draft_attachment_thumbnail(st, i);
        let w, h = thumbnail::dimensions(thumb);
        if w <= 0 || h <= 0 { continue; }
        let asset = kgpui::Asset { 860000 + i, st.draft_attachments[i].id, w, h };
        if versions[i] != asset.version {
            if !desktop::upload_asset(images, asset, thumb[4..]) { continue; }
            versions[i] = asset.version;
        }
        let _ = scene.image_asset(clip, r, asset, kgpui::Fit.Contain);
    }
}

// Drain completed transfers before evaluating deadlines, including while hidden.
// Continue only batches the user already submitted for sending.
fn pump_attachments(st: chat_state::KChatState&, wsc: ws_client::WsClient&, net_worker: async_net::Worker&,
                    att_cache: AttCache&, active_field: i32&) -> bool {
    var changed = false;
    var aresp = async_net::AttResp { .. };
    while async_net::poll_att(net_worker, aresp) {
        if aresp.kind == async_net::RESP_ATT_DOWNLOAD {
            var dl_bytes: u8[>..] = [];
            let got_file = aresp.ok && aresp.out_path.len > 0 && read_file(aresp.out_path[..], dl_bytes) && dl_bytes.len > 0;
            if aresp.out_path.len > 0 { let _ = os::delete_file(aresp.out_path[..]); }
            if got_file {
                att_cache_put(att_cache, aresp.mid[..], dl_bytes[..]);
            }
            if aresp.seq == net_worker.att_dl_seq && st.modal == chat_state::MODAL_ATTACHMENT &&
               st.attachment_mid[..] == aresp.mid[..] {
                st.attachment_loading = false;
                if got_file {
                    st.attachment_bytes.clear();
                    st.attachment_bytes.append(dl_bytes[..]);
                    chat_state::remember_attachment(st);
                    st.attachment_revision += 1;
                    st.err_modal.clear();
                    if kchat_ui::open_downloaded_media(st, active_field) { changed = true; }
                } else {
                    chat_state::set128(st.err_modal, theme::tr(st.zh, "Attachment unavailable", "附件已失效或无法下载"));
                }
                changed = true;
            }
        } else if draft_transfer::receive(st, wsc, aresp) {
            changed = true;
        } else if aresp.kind == async_net::RESP_ATT_PORTRAIT && aresp.seq == net_worker.att_up_seq {
            st.attachment_sending = false;
            if aresp.ok && st.session.active {
                if aresp.group_avatar {
                    let gi = chat_state::group_index(st, aresp.target[..]);
                    if gi >= 0 { chat_state::set512(st.groups[gi].group_portrait, aresp.file_ref[..]); }
                    st.choosing_group_avatar = false;
                    chat_state::notify_toast(st, theme::tr(st.zh, "Group avatar updated", "群头像已更新"));
                } else {
                    chat_state::set512(st.session.avatar, aresp.file_ref[..]);
                    st.in_avatar = st.session.avatar;
                }
                kchat_ui::close_picker(st, active_field);
            } else if st.modal == chat_state::MODAL_ATTACHMENT {
                chat_state::set128(st.err_modal, theme::tr(st.zh, "Choose a PNG or JPEG and check your connection", "请选择 PNG 或 JPEG 图片并检查连接"));
            }
            changed = true;
        }
    }
    if draft_transfer::pump(st, wsc, net_worker) { changed = true; }
    return changed;
}

// Mark only the demo window. The smoke test never writes the desktop to disk.
fn paint_capture_marker(scene: kgpui::Scene&, vp: kgpui::Rect) {
    let y = vp.h * 0.5 - 48.0;
    scene.draw(vp, kgpui::Rect { vp.w * 0.5 - 96.0, y, 96.0, 96.0 }, kgpui::Color { 255, 0, 255 }, kgpui::Paint.Fill { 0 });
    scene.draw(vp, kgpui::Rect { vp.w * 0.5, y, 96.0, 96.0 }, kgpui::Color { 0, 255, 0 }, kgpui::Paint.Fill { 0 });
}

fn captured_marker(saved: const screen_cap::SavedWindow&, cap: const screen_cap::CaptureResult&) -> bool {
    let frame = saved.mac_frame;
    let x = ((frame.x + frame.w * 0.5 - cap.cocoa_x) * cap.pixel_w / cap.screen_w) as! i64;
    let y = ((cap.cocoa_y + cap.screen_h - frame.y - frame.h * 0.5) * cap.pixel_h / cap.screen_h) as! i64;
    let r, g, b = screenshot::sample_rgb(cap, x - 40, y);
    let r2, g2, b2 = screenshot::sample_rgb(cap, x + 40, y);
    return r > 180 && g < 110 && b > 180 && r2 < 110 && g2 > 180 && b2 < 110;
}

fn click_smoke_control(tree: const kgpui::Tree&, id: i64) {
    for n in tree.nodes {
        if n.id == id {
            assert(n.bounds.w > 0 && n.bounds.h > 0);
            let x = n.bounds.x + n.bounds.w * 0.5;
            let y = n.bounds.y + n.bounds.h * 0.5;
            assert(gfx::inject_focus(true));
            gfx::inject_mouse(x, y, gfx::MOUSE_LEFT, true);
            gfx::inject_mouse(x, y, gfx::MOUSE_LEFT, false);
            return;
        }
    }
    assert(false);
}

fn main() {
    let smoke = parse_flag_smoke();
    // Cocoa can activate even a windowless SDL client during video initialization.
    if smoke { assert(setenv("SDL_MAC_BACKGROUND_APP", "1")); }
    let demo = parse_flag_demo();
    let dev_mode = parse_flag_dev();
    // This opt-in test needs a visible, authorized desktop. Never use an account,
    // save a screenshot or touch the clipboard during this test.
    var capture_smoke = false;
    var navigation_smoke = false;
    var navigation_step: i32 = 0;
    var native_navigation = false;
    var activation_frames: i32 = 0;
    if demo && !smoke {
        for arg in args() {
            if arg == "--capture-smoke" { capture_smoke = true; }
            if arg == "--navigation-smoke" { navigation_smoke = true; }
            if arg == "--native-navigation-smoke" { navigation_smoke = true; native_navigation = true; }
        }
    }
    var capture_step:   i32 = 0;
    var overlay_frames: i32 = 0;

    var host = desktop::Host { .. };
    var dpi_env: u8[>..] = [];
    let retina = env("KCHAT_DPI", dpi_env) && dpi_env[..] == "2";
    // Match the full desktop content area for high-density offscreen checks.
    let large = smoke && retina;
    assert(host.open("KChat", if large { 2982 } else { 1120 }, if large { 2102 } else { 740 }, smoke));
    let ime_window = if smoke { 0 as u64 } else { input_window() };
    let native_window = window_frame::install(ime_window);
    if !smoke && screen_cap::is_macos() && native_window != 0 { window_frame::position_buttons(native_window); }
    var images = desktop::Images { .. };
    defer host.close(images);
    var trade_renderer = kt_gpu::KtGpuRenderer { .. };
    var trade_canvas = kt_gpu::KtCanvas { .. };
    var trade_arena = kt_model::IndicatorArena { .. };
    var trade_drawings = kt_draw::DrawingStore { .. };
    var trade_host = kt_render::EmbeddedChartHost { .. };
    defer kt_render::embedded_destroy(trade_host);
    defer kt_gpu::gpu_destroy(trade_renderer);
    var ime_input = macos_ime::Input { .. };
    let ime_ready = window_frame::use_macos_ime(smoke, screen_cap::is_macos()) && ime_input.open(host);
    defer if ime_ready { ime_input.close(); };
    if !smoke && !ime_ready { gfx::text_input(true); }
    defer if !smoke && !ime_ready { gfx::text_input(false); };
    var logo_pixels: u8[>..<] = [];
    let lw, lh, decoded = kgpui::decode_png(logo_pixels, embed_file("assets/kchat-flat-128.png"));
    let logo = kgpui::Asset { 9001, 1, lw, lh };
    assert(decoded && desktop::upload_asset(images, logo, logo_pixels[..]));
    var bp_all: u8[>..<] = []; let baw, bah, baok = kgpui::decode_png(bp_all, embed_file("assets/brand/feed-all-128.png"));
    let brand_all = kgpui::Asset { 9010, 1, baw, bah }; assert(baok && desktop::upload_asset(images, brand_all, bp_all[..]));
    var bp_gh: u8[>..<] = []; let bgw, bgh, bgok = kgpui::decode_png(bp_gh, embed_file("assets/brand/github-128.png"));
    let brand_gh = kgpui::Asset { 9011, 1, bgw, bgh }; assert(bgok && desktop::upload_asset(images, brand_gh, bp_gh[..]));
    var bp_hn: u8[>..<] = []; let bhw, bhh, bhok = kgpui::decode_png(bp_hn, embed_file("assets/brand/hn-128.png"));
    let brand_hn = kgpui::Asset { 9012, 1, bhw, bhh }; assert(bhok && desktop::upload_asset(images, brand_hn, bp_hn[..]));
    var bp_x: u8[>..<] = []; let bxw, bxh, bxok = kgpui::decode_png(bp_x, embed_file("assets/brand/x-128.png"));
    let brand_x = kgpui::Asset { 9013, 1, bxw, bxh }; assert(bxok && desktop::upload_asset(images, brand_x, bp_x[..]));
    var auth_bg_rev: i64     = 0;
    var auth_bg_buf: u8[>..] = [];
    var auth_bg = kgpui::Asset { 0, 0, 0, 0 };
    var bg_px: f32 = 0.5;
    var bg_py: f32 = 0.5;
    assert(brand::load_icons(images));
    var icons: kgpui::Asset[>..] = [];
    let _ = emoji::read_icons(images, icons);

    // Proportional system UI font stack (PingFang SC / Segoe UI / Noto Sans + CJK + Symbols)
    // for body copy, chat bubbles, navigation, and modals; embedded FiraCode is reserved in
    // mono_faces for code blocks, inline code, wallet addresses, keycaps, URLs, and tabular data.
    var ui_sans_bytes:      u8[>..]                  = [];
    var ui_sans_bold_bytes: u8[>..]                  = [];
    var cjk_bytes:          u8[>..]                  = [];
    var system_cjk:         u8[>..]                  = [];
    var rtl_font_reg:       u8[>..]                  = [];
    var rtl_font_bold:      u8[>..]                  = [];
    var symbols:            u8[>..]                  = [];
    var dingbats:           u8[>..]                  = [];
    var faces:              kgpui::TrueTypeFace[>..] = [];
    var mono_faces:         kgpui::TrueTypeFace[>..] = [];
    var cjk_faces:          kgpui::TrueTypeFace[>..] = [];

    let fira_reg, fok_reg = kgpui::truetype(embed_file("assets/fonts/FiraCode-Regular.ttf"), 0);
    assert(fok_reg);
    mono_faces.push(fira_reg);
    let fira_med, fok_med = kgpui::truetype(embed_file("assets/fonts/FiraCode-Medium.ttf"), 0);
    assert(fok_med);
    mono_faces.push(fira_med);
    let fira_semi, fok_semi = kgpui::truetype(embed_file("assets/fonts/FiraCode-SemiBold.ttf"), 0);
    assert(fok_semi);
    mono_faces.push(fira_semi);
    let fira_bold, fok_bold = kgpui::truetype(embed_file("assets/fonts/FiraCode-Bold.ttf"), 0);
    assert(fok_bold);
    mono_faces.push(fira_bold);

    let cjk_paths = [
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/System/Library/Fonts/STHeiti Medium.ttc",
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
        "C:/Windows/Fonts/msyh.ttc",
        "C:/Windows/Fonts/simhei.ttf",
        "C:/Windows/Fonts/simsun.ttc",
    ];
    let has_pingfang = add_system_cjk(system_cjk, cjk_faces);
    if has_pingfang {
        // PingFang SC provides unified proportional Latin + Chinese Regular/Medium/Semibold.
        faces.append(cjk_faces[..]);
    } else {
        let sans_paths = [
            "C:/Windows/Fonts/segoeui.ttf",
            "/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
            "/System/Library/Fonts/HelveticaNeue.ttc",
            "/System/Library/Fonts/Supplemental/Arial.ttf",
        ];
        if try_load_font_file(sans_paths[..], ui_sans_bytes) {
            let sf, sok = kgpui::truetype(ui_sans_bytes[..], 0);
            if sok { faces.push(sf); }
        }
        let sans_bold_paths = [
            "C:/Windows/Fonts/segoeuib.ttf",
            "/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
        ];
        if try_load_font_file(sans_bold_paths[..], ui_sans_bold_bytes) {
            let sb, sbok = kgpui::truetype(ui_sans_bold_bytes[..], 0);
            if sbok { faces.push(sb); }
        }
        if try_load_font_file(cjk_paths[..], cjk_bytes) {
            let cf, cok = kgpui::truetype(cjk_bytes[..], 0);
            if cok {
                cjk_faces.push(cf);
                // Reuse the loaded collection for a heavier Chinese heading face.
                let bold, ok = kgpui::truetype(cjk_bytes[..], 2);
                if ok && bold.weight > cf.weight { cjk_faces.push(bold); }
            }
        }
        faces.append(cjk_faces[..]);
    }
    let used_mono_fallback = faces.len == 0;
    if used_mono_fallback {
        faces.append(mono_faces[..]);
    }
    // Load OpenType Persian/Arabic fallback face (GSUB "arab" joining + RTL shaping across macOS/Windows/Linux)
    let rtl_reg_paths = [
        "/System/Library/Fonts/Supplemental/Tahoma.ttf",
        "/System/Library/Fonts/Supplemental/Arial.ttf",
        "C:/Windows/Fonts/tahoma.ttf",
        "C:/Windows/Fonts/segoeui.ttf",
        "/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ];
    if try_load_font_file(rtl_reg_paths[..], rtl_font_reg) {
        let rf, rok = kgpui::truetype(rtl_font_reg[..], 0);
        if rok { faces.push(rf); mono_faces.push(rf); }
    }
    let rtl_bold_paths = [
        "/System/Library/Fonts/Supplemental/Tahoma Bold.ttf",
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
        "C:/Windows/Fonts/tahomabd.ttf",
        "C:/Windows/Fonts/segoeuib.ttf",
        "/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    ];
    if try_load_font_file(rtl_bold_paths[..], rtl_font_bold) {
        let rb, rbok = kgpui::truetype(rtl_font_bold[..], 0);
        if rbok { faces.push(rb); }
    }
    mono_faces.append(cjk_faces[..]);

    let sym_paths = [
        "/System/Library/Fonts/Apple Symbols.ttf",
        "C:/Windows/Fonts/seguisym.ttf",
    ];
    if try_load_font_file(sym_paths[..], symbols) {
        let sf, ok = kgpui::truetype(symbols[..], 0);
        if ok {
            faces.push(sf);
            mono_faces.push(sf);
        }
    }
    // Lightweight dingbat fallback (e.g. U+2713/U+2714/U+2715/U+2605 in chat messages) before FiraCode
    if try_load_font_file(["/System/Library/Fonts/ZapfDingbats.ttf"], dingbats) {
        let df, dok = kgpui::truetype(dingbats[..], 0);
        if dok {
            faces.push(df);
        }
    }
    if !used_mono_fallback {
        // Embedded FiraCode-Regular acts as final cross-platform glyph fallback (e.g. U+2713 '✓' missing from PingFang/Apple Symbols).
        faces.push(fira_reg);
    }
    let raw_dpi = gfx::display_scale();
    var ui_dpi: f32 = if raw_dpi > 1.0 { raw_dpi } else { 1.0 };
    if retina { ui_dpi = 2.0; }
    // On Retina 2x (physical viewport 2240x1480), fonts are sized directly in physical pixels (scale=1)
    // for 1:1 native glyph sharpness; on 1x displays supersample at scale=2 for crisp anti-aliasing.
    var font_scale: i64 = if ui_dpi >= 1.5 { 1 } else { 2 };
    var fonts = desktop::Fonts { faces: faces[..], revision: 1, scale: font_scale, default_size: 14.0 * ui_dpi, mono_faces: mono_faces[..] };

    var tree = kgpui::Tree { .. };
    var elements = kgpui::Elements { .. };
    var scene = kgpui::Scene { .. };
    var semantics = kgpui::Semantics { .. };

    var st = chat_state::KChatState { dark: !smoke, .. };
    let prefs_dir = preferences::directory();
    var saved_sess = preferences::SavedSession { .. };
    var has_saved_session = false;
    var gateway_migrated = true;
    if !smoke {
        var locale_tag: u8[>..] = [];
        if window_frame::system_locale(locale_tag) || preferences::env_locale(locale_tag) {
            if preferences::locale_prefers_fa(locale_tag[..]) {
                chat_state::set_language(st, message::LANG_FA, false);
            } else if preferences::locale_prefers_zh(locale_tag[..]) {
                chat_state::set_language(st, message::LANG_ZH, false);
            } else {
                chat_state::set_language(st, message::LANG_EN, false);
            }
        }
    }
    if !smoke && !demo {
        var prefs = preferences::Desktop { dark: st.dark, zh: st.zh, lang: st.lang, rtl_mode: st.rtl_mode, .. };
        let have_prefs = preferences::load(prefs_dir[..], prefs);
        has_saved_session = preferences::load_session(prefs_dir[..], saved_sess);
        let retired_session = chat_state::is_previous_gateway(saved_sess.server_url[..]);
        gateway_migrated = chat_state::migrate_gateway(prefs_dir[..], prefs, saved_sess, has_saved_session);
        has_saved_session = gateway_migrated && has_saved_session && !retired_session;
        if have_prefs {
            st.dark = prefs.dark;
            if prefs.lang_manual {
                chat_state::set_language(st, prefs.lang, true);
            }
            chat_state::set_rtl_mode(st, prefs.rtl_mode);
            st.reduced_motion = prefs.reduced_motion;
            st.modified_return = prefs.modified_return;
            st.accent = prefs.accent;
            st.notify_sound = prefs.notify_sound;
            st.notify_dnd = prefs.notify_dnd;
            st.theme_mode = prefs.theme_mode;
            st.font_size_level = prefs.font_size_level;
            st.compact_density = prefs.compact_density;
            st.sidebar_width = prefs.sidebar_width;
            st.composer_height = prefs.composer_height;
            st.notify_preview = prefs.notify_preview;
            st.notify_dock_badge = prefs.notify_dock_badge;
            st.notify_mention_only = prefs.notify_mention_only;
            st.intro_seen = prefs.intro_seen;
            if prefs.notify_sound_name.len > 0 { st.notify_sound_name = prefs.notify_sound_name; }
            if prefs.device_id.len > 0 { st.device_id = prefs.device_id; }
            chat_state::apply_saved_gateway(st, prefs.server_url[..]);
            if prefs.zhipu_api_key.len > 0 {
                chat_state::set128(st.zhipu_api_key, prefs.zhipu_api_key[..]);
                chat_state::set128(st.in_zhipu_key, prefs.zhipu_api_key[..]);
            }
            chat_state::set_voice_engine(st, prefs.voice_engine);
            if prefs.voice_device.len > 0 {
                chat_state::set_voice_device(st, prefs.voice_device[..]);
            }
            if prefs.voice_model.len > 0 {
                chat_state::set_voice_model(st, voice::model_index_by_id(prefs.voice_model[..]));
            }
            st.voice_auto_translate = prefs.voice_auto_translate;
            st.screenshot_hide_window = prefs.screenshot_hide_window;
            st.activity_enabled = prefs.activity_enabled;
            st.activity_show_x = prefs.activity_show_x;
            st.activity_show_github = prefs.activity_show_github;
            st.activity_notify = prefs.activity_notify;
            st.activity_refresh_minutes = prefs.activity_refresh_minutes;
            st.activity_x_feed_url = prefs.activity_x_feed_url;
            st.activity_github_feed_url = prefs.activity_github_feed_url;
            st.in_activity_x_feed_url = prefs.activity_x_feed_url;
            st.in_activity_github_feed_url = prefs.activity_github_feed_url;
            st.kcode_provider_executable = prefs.kcode_provider_executable;
            st.kcode_provider_args = prefs.kcode_provider_args;
        }
        if !gateway_migrated {
            // Leave any pending migration intact for retry, with no disk-backed session or queue this run.
            chat_state::set256(st.auth_error, theme::tr(st.zh, "Check storage permissions and restart. Sign-in will not be saved.", "请检查存储权限并重启，本次登录不会保存。"));
        } else if retired_session {
            chat_state::set256(st.auth_error, theme::tr(st.zh, "Gateway changed. Please sign in again.", "网关已更新，请重新登录。"));
        }
        voice_refresh_models(st);
        st.dev_mode = dev_mode;
        if dev_mode {
            chat_state::set256(st.in_server, chat_state::DEV_SERVER_URL);
        }
        var env_srv: u8[>..] = [];
        if env("KCHAT_SERVER_URL", env_srv) && trim(env_srv[..]).len > 0 {
            chat_state::set256(st.in_server, trim(env_srv[..]));
        }
        if st.device_id.len == 0 {
            var hos: u8[>..] = [];
            let pfx = if host_os(hos) && hos[..] == "windows" { "win-" } else if hos[..] == "linux" { "lin-" } else { "mac-" };
            let gen_id = str(pfx, ws_client::now_ms());
            chat_state::set64(st.device_id, gen_id[..]);
            if gateway_migrated { let _ = preferences::save(prefs_dir[..], make_prefs(st)); }
        }
        if st.theme_mode == 0 {
            st.dark = window_frame::system_is_dark();
        }
        var saved_drafts = preferences::SavedDrafts { .. };
        if preferences::load_drafts(prefs_dir[..], saved_drafts) {
            chat_state::import_drafts(st, saved_drafts);
        }
    }
    // Match Android: login and retries dial off-thread, writes drain on each poll.
    var wsc = ws_client::WsClient { nonblocking_tx: true, .. };
    defer {
        ws_client::disconnect(wsc);
        let _ = ws_client::poll_reconnect(wsc, false, true);
    };

    var active_field: i32 = kchat_ui::FLD_NONE;
    if demo {
        chat_state::seed_demo_state(st);
        active_field = kchat_ui::FLD_COMPOSER;
        if navigation_smoke {
            st.voice_serial += 1;
            st.voice_phase = voice::PHASE_FINALIZING;
            st.voice_target = st.active_target;
            st.voice_ch_type = st.active_ch_type;
            assert(chat_state::apply_voice_transcript(st, st.voice_serial, "你好"));
        }
    } else if !smoke {
        if has_saved_session {
            var auth_rejected = false;
            if chat_state::restore_session(st, wsc, saved_sess, auth_rejected) {
                var saved_outbox = preferences::SavedOutbox { .. };
                if preferences::load_outbox(prefs_dir[..], saved_outbox) {
                    st.outbox.clear();
                    for item in saved_outbox.items { st.outbox.push(item); }
                }
                active_field = kchat_ui::FLD_COMPOSER;
            } else if auth_rejected {
                let _ = preferences::clear_session(prefs_dir[..]);
            }
        }
        if !st.session.active {
            st.health_check_pending = true;
        }
        var show_intro_env: u8[>..] = [];
        let force_intro = env("KCHAT_SHOW_INTRO", show_intro_env) && show_intro_env[..] == "1";
        if !st.reduced_motion && (!st.intro_seen || force_intro) {
            let t_intro = ws_client::now_ms();
            st.intro_active = true;
            st.intro_leaving = false;
            st.intro_started_ms = t_intro;
            st.intro_now_ms = t_intro;
        }
    }
    var init_nav_env: u8[>..] = [];
    if !smoke && (st.session.active || demo) && env("KCHAT_INITIAL_NAV", init_nav_env) {
        if init_nav_env[..] == "activity" {
            chat_state::show_activity(st);
            active_field = kchat_ui::FLD_NONE;
        } else if init_nav_env[..] == "work" || init_nav_env[..] == "kcode" {
            st.nav = chat_state::NAV_KCODE;
            active_field = kcode_work_ui::FLD_CHAT_INPUT;
        }
    }
    var kcode_root: u8[>..] = [];
    let _ = cwd(kcode_root);
    let _ = kcode_workbench::init(kcode_workbench::g_wb, kcode_root[..], "", smoke);
    if st.kcode_provider_executable.len > 0 {
        kcode_model::copy512(kcode_workbench::g_wb.custom_exec, st.kcode_provider_executable[..]);
        kcode_model::copy512(kcode_workbench::g_wb.custom_args, st.kcode_provider_args[..]);
    }
    defer {
        if !kcode_workbench::g_wb.settings.keep_running_after_quit {
            kcode_workbench::stop_all_agents(kcode_workbench::g_wb);
        }
        kcode_workbench::close_pty(kcode_workbench::g_wb);
        let _ = kcode_runtime::stop_stream_proc(kcode_workbench::g_wb.term_proc);
        let _ = kcode_runtime::stop_stream_proc(kcode_workbench::g_wb.toolchain_proc);
    }
    var net_worker = async_net::Worker { .. };
    if !smoke { async_net::start(net_worker); }
    defer async_net::stop(net_worker);
    if !smoke && !demo { st.async_net_enabled = true; }
    var last_sess_active = st.session.active;
    var last_sess_tok:    u8[..512] = st.session.authorization;
    var last_sess_nick:   u8[..128] = st.session.nickname;
    var last_sess_avatar: u8[..512] = st.session.avatar;
    var last_saved_prefs = make_prefs(st);
    var last_ime_caret = kgpui::Rect { -1, -1, -1, -1 };
    var last_focus_poll_ms: i64 = -1000;
    // Staged buffers for streamed non-blocking async_net batches
    var staged_members:      api_client::UserItem[>..]    = [];
    var staged_members_seq:  i64                          = 0;
    var staged_blocked:      api_client::UserItem[>..]    = [];
    var staged_blocked_seq:  i64                          = 0;
    var staged_sessions:     api_client::SessionItem[>..] = [];
    var staged_sessions_seq: i64                          = 0;
    var staged_friends:      api_client::UserItem[>..]    = [];
    var staged_requests:     api_client::UserItem[>..]    = [];
    var staged_contacts_seq: i64                          = 0;
    var staged_groups:       api_client::GroupItem[>..]   = [];
    var staged_groups_seq:   i64                          = 0;
    var staged_search:       api_client::UserItem[>..]    = [];
    var staged_search_seq:   i64                          = 0;

    let dim0 = gfx::screen_size();
    var last_w: f32 = dim0.x;
    var last_h: f32 = dim0.y;
    host.viewport = kgpui::Rect { 0, 0, last_w, last_h };
    assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));

    let bindings = [
        kgpui::Binding { 1, gfx::scancode("F5"), 0, kchat_ui::ACT_REFRESH },
    ];

    var media = gallery::Gallery { .. };
    var att_cache = AttCache { .. };
    var link_thumbs = LinkThumbCache { .. };
    var shot = screenshot::Session { .. };
    var overlay_painted = false;
    var tsel = text_select::State { .. };
    var hidden_in_bg = false;
    if !smoke {
        screen_cap::install_global_hotkey();
        window_frame::install_background_tray(logo_pixels[..], lw, lh, st.zh);
        window_frame::init_notifications();
    }
    defer {
        for lte in link_thumbs.entries { if lte.asset.key > 0 { let _ = desktop::unload_asset(images, lte.asset.key); } }
        screenshot::end(shot, images);
        screen_cap::uninstall_global_hotkey();
        screen_cap::close_all_pins();
        window_frame::destroy_background_tray();
    };
    var trigger_screenshot = false;
    var preview = kgpui::Asset { 0, 0, 0, 0 };
    var draft_versions:      i64[32]  = [0; 32];
    var last_attachment_seq: i64      = 0;
    var preview_revision:    i64      = -1;
    var preview_rot:         i32      = 0;
    var preview_src_rgba:    u8[>..<] = [];
    var preview_src_w:       i64      = 0;
    var preview_src_h:       i64      = 0;
    var photo_dragging = false;
    var photo_drag_moved = false;
    var photo_drag_x:      f32 = 0.0;
    var photo_drag_y:      f32 = 0.0;
    var photo_pan_start_x: f32 = 0.0;
    var photo_pan_start_y: f32 = 0.0;
    var photo_click_ms:    i64 = 0;
    var photo_click_x:     f32 = -1000.0;
    var photo_click_y:     f32 = -1000.0;
    var heat_asset = kgpui::Asset { 0, 0, 0, 0 };
    var heat_rev:     i64     = 0;
    var heat_last_ms: i64     = -1000;
    var heat_px:      f32     = 0.34;
    var heat_py:      f32     = 0.52;
    var heat_gpx:     f32     = 0.34;
    var heat_gpy:     f32     = 0.52;
    var heat_hov:     f32     = 0.0;
    var heat_buf:     u8[>..] = [];
    var auth_bg_rendered = false;
    var heat_rendered = false;
    var last_bg_draw_ms:   i64 = -1000;
    var last_heat_draw_ms: i64 = -1000;
    var last_heat_press = false;
    var auth_mx: f32 = -1.0;
    var auth_my: f32 = -1.0;
    var file_drop = macos::FileDropHost { .. };
    defer if file_drop.view != 0 { macos::close(file_drop); };
    var drop_targets: kgpui::Target[>..] = [];
    if !smoke && native_window != 0 {
        drop_targets.push(kgpui::Target { 200, host.viewport, false, true, false, -1, 0, 0 });
        let _ = macos::install(file_drop, host.viewport, drop_targets[..]);
    }
    let cur_default: u64 = if !smoke { create_system_cursor(0) } else { 0 };
    let cur_ibeam:   u64 = if !smoke { create_system_cursor(1) } else { 0 };
    let cur_ew:      u64 = if !smoke { create_system_cursor(7) } else { 0 };
    let cur_ns:      u64 = if !smoke { create_system_cursor(8) } else { 0 };
    defer {
        if cur_default != 0 { destroy_cursor(cur_default); }
        if cur_ibeam != 0 { destroy_cursor(cur_ibeam); }
        if cur_ew != 0 { destroy_cursor(cur_ew); }
        if cur_ns != 0 { destroy_cursor(cur_ns); }
    };
    var active_cursor: i32 = 0;
    var undo_ring = composer::UndoRing { .. };
    var suppress_drag_click = false;
    var last_tray_badge: i64 = -1;
    var last_dock_badge: i64 = -1;
    var contacts_synced_once = false;
    var dis_upd_env: u8[>..] = [];
    let auto_upd_enabled = !(env("KCHAT_DISABLE_AUTO_UPDATE", dis_upd_env) && dis_upd_env[..] == "1");
    var last_sys_theme_ms: i64     = 0;
    var smoke_frame:       i64     = 0;
    var work_tip_cand_id:  i64     = 0;
    var work_tip_since_ms: i64     = 0;
    var work_tip_x:        f32     = 0.0;
    var work_tip_y:        f32     = 0.0;
    var pre_sc_ids:        i64[12] = [230, 212, 580, 315, 27905, 2605, 321, 244, 0, 0, 2470, 7000];
    var pre_sc_y:          f32[12] = [0.0; 12];
    var last_click_ms:     i64     = 0;
    var last_click_x:      f32     = -1000.0;
    var last_click_y:      f32     = -1000.0;
    var last_click_id:     i64     = 0;
    var vcap = voice_io::Capture { .. };
    defer voice_io::shutdown_capture(vcap);
    defer voice_cancel_all(st, vcap);
    var drafts = draft_writer::Writer { .. };
    if !smoke && !demo { let _ = draft_writer::start(drafts, prefs_dir[..]); }
    defer {
        if !smoke && !demo {
            queue_drafts(st, drafts);
            if !draft_writer::stop(drafts) { print("KChat could not save drafts on exit\n"); }
        }
    };
    var voice_asking_mic = false;
    var voice_asking_speech = false;
    var voice_fn_since: i64 = 0;
    // Consume each physical press once, including denial, Escape and timeout.
    var voice_fn_consumed = false;
    var voice_key_consumed = false;
    var voice_fn_active = false;
    var voice_key_active = false;
    var voice_devices_loaded = false;
    loop {
        voice_io::poll_close(vcap);
        if !smoke && st.session.active {
            pre_sc_ids[2] = 580 + st.settings_page;
            pre_sc_ids[3] = 315 + st.contacts_tab;
            pre_sc_ids[8] = if st.modal == chat_state::MODAL_FAVORITES { 28606 }
                else if st.modal == chat_state::MODAL_ATTACHMENT { 28013 }
                else if st.modal == chat_state::MODAL_MERGED { 28806 }
                else if st.modal == chat_state::MODAL_REACT_DETAIL { 28906 }
                else if st.modal == chat_state::MODAL_READ_DETAIL { 28510 }
                else if st.modal != chat_state::MODAL_NONE { 27010 + st.modal }
                else if st.faces_open { 24010 + st.face_tab }
                else { 0 };
            pre_sc_ids[9] = if st.modal == chat_state::MODAL_READ_DETAIL { 28560 }
                else if st.update_popover_open && st.modal == chat_state::MODAL_NONE { 29508 } else { 0 };
            for si in pre_sc_ids.len {
                pre_sc_y[si] = if pre_sc_ids[si] > 0 { kgpui::scroll_handle(pre_sc_ids[si]).offset(tree).y } else { 0.0 };
            }
        }
        // Present the closed menu first. Start the overlay between frames so the host
        // never sees an unfinished frame when its window changes size.
        var capture_changed = false;
        if !smoke && trigger_screenshot && !shot.active {
            trigger_screenshot = false;
            st.screenshot_menu_open = false;
            host.dirty = true;
            // The capture overlay takes over the event loop. Never leave a mic recording underneath it.
            if voice::is_active_phase(st.voice_phase) && st.voice_phase != voice::PHASE_FINALIZING {
                voice_cancel_all(st, vcap);
                voice_key_active = false;
                voice_fn_active = false;
                capture_changed = true;
            }
            if screenshot::begin(shot, images, st.screenshot_hide_window, native_window, ime_window, st.zh) {
                overlay_painted = false;
                if capture_smoke && screen_cap::is_macos() {
                    assert(shot.active && shot.saved.is_macos);
                    let marked = captured_marker(shot.saved, screenshot::cap);
                    print(str("capture smoke: hide=", st.screenshot_hide_window, " marker=", marked, "\n"));
                    assert(marked != st.screenshot_hide_window);
                }
                if !shot.active && shot.out_png.len > 0 {
                    // macOS first-run TCC fallback via `/usr/sbin/screencapture -i -x`: stage immediately!
                    let copied = media_io::write_clipboard_png(shot.out_png[..]);
                    if st.session.active && st.has_active_conv && st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE {
                        st.finding = false;
                        active_field = kchat_ui::FLD_COMPOSER;
                        let _ = kchat_ui::paste_image_bytes(st, active_field, shot.out_png[..]);
                    } else {
                        chat_state::notify_toast(st, if copied { theme::tr(st.zh, "Screenshot copied to clipboard", "截图已复制到剪贴板") }
                            else { theme::tr(st.zh, "Could not copy screenshot", "截图未能复制到剪贴板") });
                    }
                    capture_changed = true;
                }
            } else if screenshot::cap.status == screen_cap::CAP_NO_PERMISSION {
                st.modal = chat_state::MODAL_SCREEN_PERM;
                capture_changed = true;
            } else {
                chat_state::notify_toast(st, theme::tr(st.zh, "Screenshot failed", "截屏失败，请重试"));
                capture_changed = true;
            }
            if !shot.active && hidden_in_bg {
                window_frame::show_from_background(native_window, ime_window);
                hidden_in_bg = false;
            }
        }
        let frame_ok = if ime_ready { ime_input.begin_frame(host, tree, bindings) } else { host.begin_frame(tree, bindings) };
        if !frame_ok { break; }
        if !smoke {
            if window_frame::take_tray_quit() { break; }
            if window_frame::take_tray_shot() && !shot.active { trigger_screenshot = true; }
            if window_frame::take_hide_request() && !hidden_in_bg && !shot.active {
                voice_cancel_all(st, vcap);
                voice_fn_active = false;
                voice_key_active = false;
                voice_fn_since = 0;
                window_frame::hide_to_background(native_window, ime_window);
                hidden_in_bg = true;
                st.window_focused = false;
            } else if hidden_in_bg && !shot.active && (window_frame::take_tray_show() || window_frame::macos_app_reactivated()) {
                window_frame::show_from_background(native_window, ime_window);
                hidden_in_bg = false;
                capture_changed = true;
                let rnow = ws_client::mono_ms();
                if st.update_next_auto_ms > 0 && rnow >= st.update_next_auto_ms - (AUTO_UPDATE_INTERVAL_MS - AUTO_UPDATE_RESUME_GAP_MS) {
                    st.update_next_auto_ms = rnow;
                }
                host.dirty = true;
            }
        }
        if !smoke && screen_cap::poll_global_hotkey() && !shot.active {
            trigger_screenshot = true;
        }
        if !smoke && !demo && (hidden_in_bg || shot.active) {
            // Both modes bypass the foreground pump. An overlay can remain
            // open for longer than the heartbeat and login deadlines.
            st.window_focused = false;
            let _ = chat_state::pump_ws(st, wsc, 0);
            let _ = chat_state::tick_reconnect(st, wsc);
            sync_badges(st, last_dock_badge, last_tray_badge);
        }
        if !smoke && hidden_in_bg && !shot.active {
            if st.session.active {
                let _ = pump_attachments(st, wsc, net_worker, att_cache, active_field);
                if st.notify_event_pending {
                    st.notify_event_pending = false;
                    st.notify_event_bounce = false;
                    let force_os = st.notify_event_force_os;
                    st.notify_event_force_os = false;
                    if st.notify_sound && !st.notify_dnd && !force_os {
                        window_frame::play_sound(st.notify_sound_name[..]);
                    }
                    if !st.notify_dnd || force_os {
                        dispatch_os_notification(st, media, faces[..]);
                    }
                }
            }
            host.active = false;
            host.dirty = false;
            sleep_ms(35);
            continue;
        }
        if !smoke && shot.active {
            // begin_frame presents the preceding frame. The first one after a resize
            // still contains chat pixels, so reveal only a completed overlay.
            if overlay_painted && shot.saved.reveal_pending {
                gfx::flush();
                screen_cap::reveal_overlay(shot.saved);
            }
            var sc_fb_evs: gfx::Event[>..] = [];
            if !ime_ready { sc_fb_evs.append(gfx::events()); }
            let sc_evs = if ime_ready { ime_input.events[..] } else { sc_fb_evs[..] };
            let sdim = gfx::screen_size();
            let sdpi_raw = gfx::display_scale();
            let sdpi: f32 = if sdpi_raw > 1.0 { sdpi_raw } else { ui_dpi };
            let svp = kgpui::Rect { 0, 0, sdim.x, sdim.y };
            var sc_out = screenshot::OUT_NONE;
            if capture_smoke {
                overlay_frames += 1;
                if overlay_frames == 3 { sc_out = screenshot::OUT_CANCEL; }
            } else {
                sc_out = screenshot::handle_input(shot, sc_evs, svp, sdpi, faces[..]);
            }
            // Consume the entire input batch here. Return or a toolbar click must
            // never also confirm the image preview or trigger a chat action.
            host.state.capture = 0;
            host.actions.clear();
            screenshot::paint_overlay(shot, images, scene, svp, sdpi);
            assert(host.finish_frame(scene, images, 0, fonts));
            overlay_painted = true;
            if sc_out != screenshot::OUT_NONE {
                var fin_png: u8[>..] = [];
                if shot.out_png.len > 0 { fin_png.append(shot.out_png[..]); }
                let fin_hex = shot.out_hex;
                screenshot::end(shot, images);
                let rdim = gfx::screen_size();
                last_w = rdim.x;
                last_h = rdim.y;
                if sc_out == screenshot::OUT_SEND && fin_png.len > 0 {
                    let copied = media_io::write_clipboard_png(fin_png[..]);
                    if st.session.active && st.has_active_conv && st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE {
                        st.finding = false;
                        active_field = kchat_ui::FLD_COMPOSER;
                        let _ = kchat_ui::paste_image_bytes(st, active_field, fin_png[..]);
                    } else {
                        chat_state::notify_toast(st, if copied { theme::tr(st.zh, "Screenshot copied to clipboard", "截图已复制到剪贴板") }
                            else { theme::tr(st.zh, "Could not copy screenshot", "截图未能复制到剪贴板") });
                    }
                } else if sc_out == screenshot::OUT_COPY {
                    chat_state::notify_toast(st, theme::tr(st.zh, "Screenshot copied to clipboard", "截图已复制到剪贴板"));
                } else if sc_out == screenshot::OUT_SAVE {
                    chat_state::notify_toast(st, theme::tr(st.zh, "Saved to Downloads/KChat", "截图已保存到下载目录的 KChat 文件夹"));
                } else if sc_out == screenshot::OUT_PIN {
                    chat_state::notify_toast(st, theme::tr(st.zh, "Pinned to screen", "截图已钉在桌面"));
                } else if sc_out == screenshot::OUT_COLOR && fin_hex.len > 0 {
                    chat_state::notify_toast(st, str(theme::tr(st.zh, "Copied color ", "已复制色值 "), fin_hex[..]));
                }
                host.viewport = kgpui::Rect { 0, 0, last_w, last_h };
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                if sc_out == screenshot::OUT_SEND && last_attachment_seq != st.draft_attachment_seq {
                    last_attachment_seq = st.draft_attachment_seq;
                    motion::cancel_scroll(2470);
                    let _ = kgpui::scroll_handle(2470).scroll_to_bottom(tree);
                }
                host.dirty = true;
                if native_window != 0 { window_frame::layout(tree, ui_dpi, st.modal != chat_state::MODAL_NONE); }
            }
            continue;
        }
        if st.finding && st.nav == chat_state::NAV_CHATS && !st.find_reset {
            st.find_offset = kgpui::scroll_handle(27905).offset(tree).y;
        }
        let old_scroll_y = if st.nav == chat_state::NAV_CHATS && st.has_active_conv && !st.finding {
            kgpui::scroll_handle(230).offset(tree).y
        } else { 0.0 };
        let old_nav = st.nav;
        let old_target = st.active_target;
        let old_type = st.active_ch_type;
        let old_query = st.in_search;
        let old_picker = st.picker_query;
        let old_modal = st.modal;
        let old_directory = st.directory_query;
        let old_tab = st.contacts_tab;
        let old_filter = st.conv_filter;
        let old_cursor = st.draft_cursor;
        let old_draft = st.in_composer.len;
        let old_field = active_field;
        let old_work_items = kcode_workbench::g_wb.items.len;
        let old_work_last_len = if old_work_items > 0 { kcode_workbench::g_wb.items[old_work_items - 1].text.len } else { 0 };
        let old_work_term_len = kcode_workbench::g_wb.terminal_output.len;
        let old_work_draft_len = kcode_workbench::g_wb.chat_input.len;
        let old_work_cursor = kcode_workbench::g_wb.chat_cursor;
        var changed = capture_changed;
        if kcode_workbench::pump(kcode_workbench::g_wb, ws_client::now_ms()) {
            changed = true;
        }
        let work_panel_now = ws_client::now_ms();
        if kcode_workbench::tick_workspace_panel(kcode_workbench::g_wb, work_panel_now, st.reduced_motion) {
            changed = true;
        }
        if !smoke && kcode_workbench::g_wb.workspace_panel_progress < 1000 &&
           (kcode_workbench::g_wb.inspector_open || kcode_workbench::g_wb.workspace_panel_progress > 0) {
            let _ = host.request_animation_frame();
        }
        // Keep the event loop awake while an agent, interactive PTY, shell command, or K toolchain is running
        // so streaming output renders immediately without waiting for mouse movement.
        if !smoke && kcode_workbench::has_active_background_work(kcode_workbench::g_wb) {
            let _ = host.request_animation_frame();
        }
        var kc_ntitle: u8[>..] = [];
        var kc_nbody:  u8[>..] = [];
        var kc_nkind:  i32     = 0;
        if !smoke && kcode_workbench::take_notification(kcode_workbench::g_wb, kc_ntitle, kc_nbody, kc_nkind) {
            if kcode_workbench::g_wb.settings.desktop_notifications {
                chat_state::notify_toast(st, str(kc_ntitle[..], " · ", kc_nbody[..]));
                chat_state::set128(st.notify_title, kc_ntitle[..]);
                chat_state::set128(st.notify_subtitle, if kc_nkind == 2 { "Approval" } else { "KCode" });
                chat_state::set256(st.notify_body, kc_nbody[..]);
                chat_state::set128(st.notify_sender_name, "KCode");
                st.notify_event_pending = true;
                changed = true;
            }
            if kcode_workbench::g_wb.settings.sound_chimes && !st.notify_dnd {
                window_frame::play_sound(st.notify_sound_name[..]);
            }
        }
        var sent = false;
        if st.toast_text.len > 0 && ws_client::now_ms() >= st.toast_until {
            st.toast_text.clear();
            changed = true;
        }
        if !smoke && st.intro_active {
            if gfx::key_pressed("Escape") ||
               (kchat_ui::intro_elapsed_sec(st) >= 1.6 && (gfx::key_pressed("Return") || gfx::key_pressed("Space"))) {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_INTRO_ENTER);
            }
        }
        if voice_key_consumed && !gfx::key_down("D") { voice_key_consumed = false; }
        if voice_fn_consumed && !voice_io::macos_fn_key_down() { voice_fn_consumed = false; voice_fn_since = 0; }
        if !smoke && !st.intro_active && st.preedit.len == 0 && gfx::key_pressed("Escape") {
            if st.screenshot_menu_open {
                st.screenshot_menu_open = false;
                changed = true;
            } else if voice::is_active_phase(st.voice_phase) {
                voice_cancel_all(st, vcap);
                voice_fn_active = false;
                voice_key_active = false;
                changed = true;
            } else if st.draft_tr_open && st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE {
                chat_state::clear_draft_translation(st);
                changed = true;
            } else if tsel.active {
                text_select::clear(tsel);
                changed = true;
            } else if !st.session.active && st.show_server_cfg {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_SRV_CFG);
            } else if !st.session.active && st.show_lang_menu {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_LANG_MENU);
            } else if st.mention_start >= 0 && active_field == kchat_ui::FLD_COMPOSER {
                st.mention_start = -1;
                changed = true;
            } else if st.modal != chat_state::MODAL_NONE {
                let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MODAL_CLOSE);
                changed = true;
            } else if st.finding && st.nav == chat_state::NAV_CHATS {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIND);
            } else if st.nav == chat_state::NAV_SETTINGS {
                if st.confirm_logout {
                    st.confirm_logout = false;
                    changed = true;
                } else if active_field == kchat_ui::FLD_NICK || active_field == kchat_ui::FLD_FEEDBACK {
                    active_field = kchat_ui::FLD_NONE;
                    changed = true;
                } else {
                    changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SETTINGS_CLOSE);
                }
            } else if st.quick_open {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_QUICK_CLOSE);
            } else if st.profile_pop_open {
                st.profile_pop_open = false;
                changed = true;
            } else if st.faces_open || st.message_menu.len > 0 || st.menu_target.len > 0 {
                if st.faces_open {
                    st.face_query.clear();
                    active_field = kchat_ui::FLD_COMPOSER;
                }
                st.faces_open = false;
                kchat_ui::dismiss_context(st);
                changed = true;
            } else if active_field == kchat_ui::FLD_GROUP_NICK {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_GRP_NICK_CANCEL);
            } else if active_field == kchat_ui::FLD_GROUP_RENAME {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_RENAME_GROUP_CANCEL);
            } else if active_field == kchat_ui::FLD_ANNOUNCE {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CANCEL_ANNOUNCE);
            } else if st.inspector_open && st.nav == chat_state::NAV_CHATS {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_INSPECTOR);
            } else if st.multi_select {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MULTI_EXIT);
            } else if active_field == kchat_ui::FLD_NOTE {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NOTE_CANCEL);
            } else if active_field == kchat_ui::FLD_USER_SEARCH || active_field == kchat_ui::FLD_FRIEND_GREET {
                if st.in_user_search.len > 0 {
                    changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CLEAR_DIRECTORY);
                } else {
                    changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CTAB_BASE + chat_state::TAB_FRIENDS);
                }
            } else if active_field == kchat_ui::FLD_DIRECTORY {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CLEAR_DIRECTORY);
            } else if st.nav == chat_state::NAV_CONTACTS && (st.contacts_tab == chat_state::TAB_SEARCH || st.contacts_tab == chat_state::TAB_REQUESTS) {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CTAB_BASE + chat_state::TAB_FRIENDS);
            } else if active_field == kchat_ui::FLD_SEARCH {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CLEAR_SEARCH);
            } else if st.nav == chat_state::NAV_KCODE {
                if kcode_work_ui::handle_escape(kcode_workbench::g_wb, active_field) { changed = true; }
            } else if st.has_reply || st.has_editing {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CANCEL_REPLY);
            }
        }

        let cur_dim = gfx::screen_size();
        let cur_raw_dpi = gfx::display_scale();
        let cur_dpi: f32 = if cur_raw_dpi > 1.0 { cur_raw_dpi } else { 1.0 };
        if cur_dim.x != last_w || cur_dim.y != last_h || (!smoke && cur_dpi != ui_dpi) {
            window_frame::position_buttons(native_window);
            last_w = cur_dim.x;
            last_h = cur_dim.y;
            if !smoke && native_window != 0 {
                drop_targets.clear();
                drop_targets.push(kgpui::Target { 200, kgpui::Rect { 0, 0, last_w, last_h }, false, true, false, -1, 0, 0 });
                let _ = macos::install(file_drop, kgpui::Rect { 0, 0, last_w, last_h }, drop_targets[..]);
            }
            if !smoke && cur_dpi != ui_dpi {
                ui_dpi = cur_dpi;
                font_scale = if ui_dpi >= 1.5 { 1 } else { 2 };
                fonts = desktop::Fonts { faces: faces[..], revision: fonts.revision + 1, scale: font_scale, default_size: 14.0 * ui_dpi, mono_faces: mono_faces[..] };
            }
            motion::cancel_scroll(230);
            motion::cancel_scroll(212);
            changed = true;
        }
        if !smoke && st.preedit.len == 0 && gfx::key_pressed("Tab") {
            if !st.session.active {
                active_field = kchat_ui::next_auth_field(st, active_field);
                changed = true;
            } else if st.modal == chat_state::MODAL_CREATE_GRP {
                active_field = if active_field == kchat_ui::FLD_GROUP_NAME { kchat_ui::FLD_PICKER } else { kchat_ui::FLD_GROUP_NAME };
                changed = true;
            } else if st.modal == chat_state::MODAL_NONE && st.nav == chat_state::NAV_CONTACTS && st.contacts_tab == chat_state::TAB_SEARCH {
                active_field = if active_field == kchat_ui::FLD_USER_SEARCH { kchat_ui::FLD_FRIEND_GREET } else { kchat_ui::FLD_USER_SEARCH };
                changed = true;
            } else if st.modal == chat_state::MODAL_NONE && st.nav == chat_state::NAV_KCODE &&
                      kcode_workbench::g_wb.cmd_palette_open {
                if kcode_work_ui::palette_cycle_scope(kcode_workbench::g_wb) { changed = true; }
            } else if st.modal == chat_state::MODAL_NONE && st.nav == chat_state::NAV_KCODE &&
                      active_field == kcode_work_ui::FLD_CHAT_INPUT &&
                      kcode_work_ui::completion_mode(kcode_workbench::g_wb) > 0 {
                if kcode_work_ui::completion_accept(kcode_workbench::g_wb, active_field, st.zh, ws_client::now_ms()) {
                    changed = true;
                }
            }
        }

        // Use the still-visible tree for pointer events before live updates can reorder rows.
        var fallback_evs: gfx::Event[>..] = [];
        if !ime_ready { fallback_evs.append(gfx::events()); }
        let evs = if ime_ready { ime_input.events[..] } else { fallback_evs[..] };
        if evs.len >= 3 {
            pointer_input::resume_frame(host, tree, bindings, evs, gfx::focused() && !host.visibility.suspended());
        }
        var modified_enter = false;
        var right_click = false;
        var left_click_down = false;
        var click_x: f32 = -1;
        var click_y: f32 = -1;
        var has_wheel = false;
        var has_motion = false;
        var motion_x:   f32 = -1.0;
        var motion_y:   f32 = -1.0;
        var dbl_action: i64 = 0;
        suppress_drag_click = false;
        for ev in evs {
            if ev.kind == gfx::EVENT_FOCUS_LOST {
                text_select::cancel_drag(tsel);
                st.resizing_sidebar = false;
                st.resizing_composer = false;
                kcode_workbench::g_wb.resizing_inspector = false;
                photo_dragging = false;
                left_click_down = false;
                st.screenshot_menu_open = false;
                changed = true;
                continue;
            }
            if ev.kind == gfx::EVENT_MOUSE_BUTTON && ev.button == gfx::MOUSE_LEFT && ev.down {
                text_select::cancel_drag(tsel);
            }
            let in_photo_lb = !smoke && st.session.active && st.modal == chat_state::MODAL_ATTACHMENT &&
                st.attachment_mid.len > 0 && st.attachment_name.len > 0 && st.attachment_image && !st.choosing_avatar;
            if ev.kind == gfx::EVENT_MOUSE_WHEEL {
                if !smoke && st.session.active && st.modal == chat_state::MODAL_NONE &&
                   (st.nav == chat_state::NAV_TRADE || st.trade_drawer_open) &&
                   st.trade_rect_w > 0.0 && st.trade_rect_h > 0.0 {
                    let tr_r = kgpui::Rect { st.trade_rect_x, st.trade_rect_y, st.trade_rect_w, st.trade_rect_h };
                    if kchat_ui::inside(tr_r, motion_x, motion_y) {
                        kt_render::embedded_on_wheel(trade_host, (motion_x - st.trade_rect_x) / max(1.0, ui_dpi), ev.y);
                        host.dirty = true;
                        continue;
                    }
                }
                if in_photo_lb {
                    let delta: i32 = if ev.y > 0.0 { 15 } else if ev.y < 0.0 { -15 } else { 0 };
                    if delta != 0 {
                        let nz = chat_state::clamp_photo_zoom(st.photo_zoom + delta);
                        if nz != st.photo_zoom {
                            st.photo_zoom = nz;
                            if st.photo_zoom <= 100 { st.photo_pan_x = 0.0; st.photo_pan_y = 0.0; }
                            changed = true;
                            host.dirty = true;
                        }
                    }
                    continue;
                }
                has_wheel = true;
            }
            if !smoke && (st.intro_active || !st.session.active) && (ev.kind == gfx::EVENT_MOUSE_MOTION || ev.kind == gfx::EVENT_MOUSE_BUTTON) {
                auth_mx = ev.x;
                auth_my = ev.y;
            }
            if smoke || st.intro_active || !st.session.active { continue; }
            if ev.kind == gfx::EVENT_MOUSE_MOTION {
                if !smoke && st.modal == chat_state::MODAL_NONE &&
                   (st.nav == chat_state::NAV_TRADE || st.trade_drawer_open) &&
                   st.trade_rect_w > 0.0 && st.trade_rect_h > 0.0 {
                    let tr_r = kgpui::Rect { st.trade_rect_x, st.trade_rect_y, st.trade_rect_w, st.trade_rect_h };
                    let inside_tr = kchat_ui::inside(tr_r, ev.x, ev.y);
                    if inside_tr || trade_host.dragging {
                        kt_render::embedded_on_pointer_move(trade_host, (ev.x - st.trade_rect_x) / max(1.0, ui_dpi), (ev.y - st.trade_rect_y) / max(1.0, ui_dpi), inside_tr);
                        if trade_host.dirty { host.dirty = true; }
                        if trade_host.dragging { suppress_drag_click = true; continue; }
                    }
                }
                if photo_dragging {
                    if in_photo_lb && st.photo_zoom > 100 {
                        let dx = (ev.x - photo_drag_x) / ui_dpi;
                        let dy = (ev.y - photo_drag_y) / ui_dpi;
                        if abs(dx) > 3.0 || abs(dy) > 3.0 { photo_drag_moved = true; }
                        let max_px = (last_w / ui_dpi) * (st.photo_zoom / 100.0) * 0.6;
                        let max_py = (last_h / ui_dpi) * (st.photo_zoom / 100.0) * 0.6;
                        var npx = photo_pan_start_x + dx;
                        var npy = photo_pan_start_y + dy;
                        if npx < -max_px { npx = -max_px; } else if npx > max_px { npx = max_px; }
                        if npy < -max_py { npy = -max_py; } else if npy > max_py { npy = max_py; }
                        st.photo_pan_x = npx;
                        st.photo_pan_y = npy;
                        suppress_drag_click = true;
                        host.dirty = true;
                    } else {
                        photo_dragging = false;
                    }
                    continue;
                }
                if st.resizing_sidebar {
                    let min_w, max_w = kchat_ui::sidebar_bounds(last_w / ui_dpi);
                    var nw_f = ev.x / ui_dpi - kchat_ui::RAIL_W;
                    if nw_f < min_w { nw_f = min_w; }
                    if nw_f > max_w { nw_f = max_w; }
                    let nw = nw_f as! i32;
                    if nw != st.sidebar_width {
                        st.sidebar_width = nw;
                        changed = true;
                    }
                    suppress_drag_click = true;
                    if active_cursor != 7 && cur_ew != 0 { let _ = set_cursor(cur_ew); active_cursor = 7; }
                    continue;
                }
                if kcode_workbench::g_wb.resizing_inspector {
                    let prev_w = kcode_workbench::g_wb.inspector_width;
                    kcode_workbench::set_inspector_width(kcode_workbench::g_wb, (last_w - ev.x) / ui_dpi - 6.0);
                    if kcode_workbench::g_wb.inspector_width != prev_w { changed = true; }
                    suppress_drag_click = true;
                    if active_cursor != 7 && cur_ew != 0 { let _ = set_cursor(cur_ew); active_cursor = 7; }
                    continue;
                }
                if st.resizing_composer {
                    let min_h, max_h = kchat_ui::composer_bounds(last_h / ui_dpi);
                    var nh_f = last_h / ui_dpi - ev.y / ui_dpi;
                    if nh_f < min_h { nh_f = min_h; }
                    if nh_f > max_h { nh_f = max_h; }
                    let nh = nh_f as! i32;
                    if nh != st.composer_height {
                        st.composer_height = nh;
                        changed = true;
                    }
                    suppress_drag_click = true;
                    if active_cursor != 8 && cur_ns != 0 { let _ = set_cursor(cur_ns); active_cursor = 8; }
                    continue;
                }
                if !smoke && !st.screenshot_menu_open && (tsel.dragging || tsel.dragging_composer) {
                    let any_modal_ev = st.modal != chat_state::MODAL_NONE || (st.finding && st.nav == chat_state::NAV_CHATS && st.has_active_conv);
                    if text_select::on_mouse_move(tsel, st, elements, tree, ev.x, ev.y, ui_dpi, any_modal_ev) {
                        changed = true;
                        host.dirty = true;
                    }
                    if tsel.drag_moved || tsel.dragging_composer {
                        suppress_drag_click = true;
                    }
                    if active_cursor != 1 && cur_ibeam != 0 { let _ = set_cursor(cur_ibeam); active_cursor = 1; }
                    continue;
                }
                // Coalesce hover/split/cursor hit-testing to once per event batch using the latest pointer coordinates
                has_motion = true;
                motion_x = ev.x;
                motion_y = ev.y;
                continue;
            }
            if ev.kind == gfx::EVENT_MOUSE_BUTTON && ev.button == gfx::MOUSE_RIGHT && ev.down {
                var hit_shot_btn = false;
                for n in tree.nodes {
                    if (n.id == 248 || n.id == 24801) && st.modal == chat_state::MODAL_NONE && kchat_ui::inside(n.bounds, ev.x, ev.y) {
                        let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SCREENSHOT_MENU);
                        hit_shot_btn = true;
                        changed = true;
                        break;
                    }
                }
                if !hit_shot_btn && st.screenshot_menu_open {
                    st.screenshot_menu_open = false;
                    changed = true;
                    continue;
                }
                if !hit_shot_btn && tsel.active && tsel.selected_text.len > 0 {
                    let ok_rc = gfx::set_clipboard(tsel.selected_text[..]);
                    chat_state::notify_toast(st, if ok_rc { theme::tr(st.zh, "Copied selection", "已复制选中内容") } else { theme::tr(st.zh, "Copy failed", "复制失败") });
                    changed = true;
                } else if !hit_shot_btn && st.nav == chat_state::NAV_KCODE && st.modal == chat_state::MODAL_NONE {
                    if kcode_work_ui::context_at(kcode_workbench::g_wb, tree, ev.x, ev.y, ui_dpi) { changed = true; }
                } else if !hit_shot_btn && kchat_ui::context_at(st, tree, ev.x, ev.y, ui_dpi) { changed = true; }
                right_click = true;
            } else if ev.kind == gfx::EVENT_MOUSE_BUTTON && ev.button == gfx::MOUSE_LEFT {
                if !smoke && st.modal == chat_state::MODAL_NONE &&
                   (st.nav == chat_state::NAV_TRADE || st.trade_drawer_open) &&
                   st.trade_rect_w > 0.0 && st.trade_rect_h > 0.0 {
                    let tr_r = kgpui::Rect { st.trade_rect_x, st.trade_rect_y, st.trade_rect_w, st.trade_rect_h };
                    if !ev.down && trade_host.dragging {
                        kt_render::embedded_on_pointer_button(trade_host, (ev.x - st.trade_rect_x) / max(1.0, ui_dpi), (ev.y - st.trade_rect_y) / max(1.0, ui_dpi), false);
                        suppress_drag_click = true;
                        host.dirty = true;
                        continue;
                    }
                    if ev.down && kchat_ui::inside(tr_r, ev.x, ev.y) {
                        kt_render::embedded_on_pointer_button(trade_host, (ev.x - st.trade_rect_x) / max(1.0, ui_dpi), (ev.y - st.trade_rect_y) / max(1.0, ui_dpi), true);
                        suppress_drag_click = true;
                        host.dirty = true;
                        continue;
                    }
                }
                if !ev.down && photo_dragging {
                    photo_dragging = false;
                    if photo_drag_moved {
                        photo_drag_moved = false;
                        suppress_drag_click = true;
                        continue;
                    }
                }
                if ev.down && in_photo_lb {
                    var on_lb_chrome = false;
                    for n in tree.nodes {
                        if (n.id == 28002 || n.id == 28007 || n.id == 28034 || n.id == 28035) && kchat_ui::inside(n.bounds, ev.x, ev.y) {
                            on_lb_chrome = true;
                            break;
                        }
                    }
                    if !on_lb_chrome {
                        let click_now = (gfx::time() * 1000.0) as! i64;
                        if click_now - photo_click_ms < 360 && abs(ev.x - photo_click_x) < 10.0 * ui_dpi && abs(ev.y - photo_click_y) < 10.0 * ui_dpi {
                            photo_click_ms = 0;
                            dbl_action = kchat_ui::ACT_PHOTO_ZOOM_RESET;
                            suppress_drag_click = true;
                            continue;
                        }
                        photo_click_ms = click_now;
                        photo_click_x = ev.x;
                        photo_click_y = ev.y;
                        if st.photo_zoom > 100 {
                            photo_dragging = true;
                            photo_drag_moved = false;
                            photo_drag_x = ev.x;
                            photo_drag_y = ev.y;
                            photo_pan_start_x = st.photo_pan_x;
                            photo_pan_start_y = st.photo_pan_y;
                            suppress_drag_click = true;
                            continue;
                        }
                    }
                }
                if !ev.down && (tsel.dragging || tsel.dragging_composer) {
                    if text_select::on_mouse_up(tsel) {
                        suppress_drag_click = true;
                        host.dirty = true;
                    }
                }
                if !ev.down && (st.resizing_sidebar || st.resizing_composer || kcode_workbench::g_wb.resizing_inspector) {
                    st.resizing_sidebar = false;
                    st.resizing_composer = false;
                    kcode_workbench::g_wb.resizing_inspector = false;
                    suppress_drag_click = true;
                    changed = true;
                    if active_cursor != 0 && cur_default != 0 { let _ = set_cursor(cur_default); active_cursor = 0; }
                    continue;
                }
                let no_overlay_btn = st.modal == chat_state::MODAL_NONE && !st.quick_open && !st.screenshot_menu_open && !st.faces_open &&
                    st.menu_target.len == 0 && st.message_menu.len == 0 && st.mention_start < 0;
                if ev.down && no_overlay_btn && (st.nav == chat_state::NAV_CHATS || st.nav == chat_state::NAV_CONTACTS || st.nav == chat_state::NAV_KCODE) {
                    let hit_pad = 5.0 * ui_dpi;
                    let can_resize_sidebar = last_w / ui_dpi >= 720.0;
                    var started_drag = false;
                    for n in tree.nodes {
                        if can_resize_sidebar && (n.id == 2019 || n.id == 318 || n.id == 19019) &&
                           ev.x >= n.bounds.x - hit_pad && ev.x <= n.bounds.x + n.bounds.w + hit_pad &&
                           ev.y >= n.bounds.y && ev.y <= n.bounds.y + n.bounds.h {
                            let click_now = (gfx::time() * 1000.0) as! i64;
                            if last_click_id == n.id && click_now - last_click_ms < 360 && abs(ev.x - last_click_x) < 8.0 * ui_dpi {
                                st.sidebar_width = 0;
                                last_click_id = 0;
                                suppress_drag_click = true;
                                started_drag = true;
                                changed = true;
                                break;
                            }
                            last_click_ms = click_now; last_click_x = ev.x; last_click_y = ev.y; last_click_id = n.id;
                            st.resizing_sidebar = true;
                            st.hover_sidebar_split = true;
                            suppress_drag_click = true;
                            started_drag = true;
                            changed = true;
                            if active_cursor != 7 && cur_ew != 0 { let _ = set_cursor(cur_ew); active_cursor = 7; }
                            break;
                        }
                        if st.nav == chat_state::NAV_KCODE && n.id == kcode_work_ui::INSPECTOR_SPLITTER_ID &&
                           ev.x >= n.bounds.x - hit_pad && ev.x <= n.bounds.x + n.bounds.w + hit_pad &&
                           ev.y >= n.bounds.y && ev.y <= n.bounds.y + n.bounds.h {
                            let click_now = (gfx::time() * 1000.0) as! i64;
                            if last_click_id == n.id && click_now - last_click_ms < 360 && abs(ev.x - last_click_x) < 8.0 * ui_dpi {
                                kcode_workbench::set_inspector_width(kcode_workbench::g_wb, 420.0);
                                last_click_id = 0;
                                suppress_drag_click = true;
                                started_drag = true;
                                changed = true;
                                break;
                            }
                            last_click_ms = click_now; last_click_x = ev.x; last_click_y = ev.y; last_click_id = n.id;
                            kcode_workbench::g_wb.resizing_inspector = true;
                            kcode_workbench::g_wb.hover_inspector_split = true;
                            suppress_drag_click = true;
                            started_drag = true;
                            changed = true;
                            if active_cursor != 7 && cur_ew != 0 { let _ = set_cursor(cur_ew); active_cursor = 7; }
                            break;
                        }
                        if n.id == 2389 &&
                           ev.x >= n.bounds.x && ev.x <= n.bounds.x + n.bounds.w &&
                           ev.y >= n.bounds.y - hit_pad && ev.y <= n.bounds.y + n.bounds.h + hit_pad {
                            let click_now = (gfx::time() * 1000.0) as! i64;
                            if last_click_id == 2389 && click_now - last_click_ms < 360 && abs(ev.y - last_click_y) < 8.0 * ui_dpi {
                                st.composer_height = 0;
                                last_click_id = 0;
                                suppress_drag_click = true;
                                started_drag = true;
                                changed = true;
                                break;
                            }
                            last_click_ms = click_now; last_click_x = ev.x; last_click_y = ev.y; last_click_id = 2389;
                            st.resizing_composer = true;
                            st.hover_composer_split = true;
                            suppress_drag_click = true;
                            started_drag = true;
                            changed = true;
                            if active_cursor != 8 && cur_ns != 0 { let _ = set_cursor(cur_ns); active_cursor = 8; }
                            break;
                        }
                    }
                    if started_drag { continue; }
                }
                if ev.down {
                    left_click_down = true;
                    if kcode_workbench::g_wb.tooltip_id != 0 {
                        kcode_workbench::g_wb.tooltip_id = 0;
                        work_tip_cand_id = 0;
                        changed = true;
                    }
                    // Dismiss Work Command Palette or popovers / context menus cleanly when clicking outside
                    if st.nav == chat_state::NAV_KCODE && st.modal == chat_state::MODAL_NONE &&
                       kcode_workbench::g_wb.cmd_palette_open {
                        var inside_cmd_pal = false;
                        for n in tree.nodes {
                            if (n.id == 190800 || n.id == 190152) && kchat_ui::inside(n.bounds, ev.x, ev.y) {
                                inside_cmd_pal = true;
                                break;
                            }
                        }
                        if !inside_cmd_pal {
                            kcode_workbench::g_wb.cmd_palette_open = false;
                            kcode_workbench::g_wb.cmd_palette_query.clear();
                            kcode_workbench::g_wb.cmd_palette_idx = 0;
                            active_field = kcode_work_ui::FLD_CHAT_INPUT;
                            changed = true;
                        }
                    }
                    if st.nav == chat_state::NAV_KCODE && st.modal == chat_state::MODAL_NONE &&
                       kcode_workbench::g_wb.open_popover != kcode_workbench::POP_NONE {
                        var inside_work_pop = false;
                        for n in tree.nodes {
                            let is_pop = n.id == 192900 || n.id == 190270 || n.id == 190280 || n.id == 190290 || n.id == 196050 ||
                                         n.id == 19216 || n.id == 19248 || n.id == 19246 || n.id == 192240 || n.id == 19244 || n.id == 192440 ||
                                         n.id == 190155 || (n.id >= 19110000 && n.id < 19111000 && (n.id - 19110000) % 10 == 9) ||
                                         (n.id >= 19700 && n.id < 19770);
                            if is_pop && kchat_ui::inside(n.bounds, ev.x, ev.y) {
                                inside_work_pop = true;
                                break;
                            }
                        }
                        if !inside_work_pop {
                            kcode_workbench::close_all_popovers(kcode_workbench::g_wb);
                            changed = true;
                        }
                    }
                    // The menu owns this click even when it overlaps a tall draft.
                    if st.screenshot_menu_open { continue; }
                    let click_now = (gfx::time() * 1000.0) as! i64;
                    if !smoke {
                        let any_modal_dn = st.modal != chat_state::MODAL_NONE || (st.finding && st.nav == chat_state::NAV_CHATS && st.has_active_conv);
                        let sh_dn = gfx::key_down("Left Shift") || gfx::key_down("Right Shift");
                        if text_select::on_mouse_down(tsel, st, elements, tree, ev.x, ev.y, ui_dpi, click_now, sh_dn, any_modal_dn, active_field) {
                            changed = true;
                            host.dirty = true;
                        }
                    }
                    var hit_row_id: i64 = 0;
                    if st.modal == chat_state::MODAL_FORWARD {
                        for n in tree.nodes {
                            if n.id >= 30000000 && n.id < 40000000 && (n.id - 30000000) % 4 == 0 && kchat_ui::inside(n.bounds, ev.x, ev.y) {
                                hit_row_id = n.id; break;
                            }
                        }
                        if hit_row_id > 0 && last_click_id == hit_row_id && click_now - last_click_ms < 360 && abs(ev.x - last_click_x) < 8.0 * ui_dpi {
                            dbl_action = kchat_ui::ACT_FORWARD;
                            last_click_id = 0;
                        } else if hit_row_id > 0 {
                            last_click_ms = click_now; last_click_x = ev.x; last_click_y = ev.y; last_click_id = hit_row_id;
                        }
                    } else if st.modal == chat_state::MODAL_NONE && st.nav == chat_state::NAV_CONTACTS {
                        for n in tree.nodes {
                            if n.id >= 2000000000 && n.id < 2500000000 && (n.id - 2000000000) % 4 == 0 && kchat_ui::inside(n.bounds, ev.x, ev.y) {
                                hit_row_id = n.id; break;
                            }
                        }
                        if hit_row_id > 0 && last_click_id == hit_row_id && click_now - last_click_ms < 360 && abs(ev.x - last_click_x) < 8.0 * ui_dpi {
                            let idx = (hit_row_id - 2000000000) / 4;
                            dbl_action = if st.contacts_tab == chat_state::TAB_GROUPS { kchat_ui::ACT_GROUP_OPEN_BASE + idx }
                                else if st.contacts_tab == chat_state::TAB_FRIENDS { kchat_ui::ACT_FRIEND_CHAT_BASE + idx } else { 0 };
                            last_click_id = 0;
                        } else if hit_row_id > 0 {
                            last_click_ms = click_now; last_click_x = ev.x; last_click_y = ev.y; last_click_id = hit_row_id;
                        }
                    } else if !smoke && window_frame::is_windows_host() {
                        var chrome_id: i64 = 0;
                        for n in tree.nodes {
                            if n.id >= 62001 && n.id <= 62003 && kchat_ui::inside(n.bounds, ev.x, ev.y) { chrome_id = n.id; break; }
                        }
                        if chrome_id == 0 {
                            for n in tree.nodes {
                                if n.id == 62000 && kchat_ui::inside(n.bounds, ev.x, ev.y) { chrome_id = 62000; break; }
                            }
                        }
                        if chrome_id == 62000 {
                            if last_click_id == chrome_id && click_now - last_click_ms < 360 && abs(ev.x - last_click_x) < 10.0 * ui_dpi {
                                dbl_action = kchat_ui::ACT_WINDOW_MAXIMIZE;
                                last_click_id = 0;
                            } else {
                                last_click_ms = click_now; last_click_x = ev.x; last_click_y = ev.y; last_click_id = chrome_id;
                            }
                        }
                    }
                }
                if ev.down && st.mention_start >= 0 {
                    var in_mentions = false;
                    for n in tree.nodes {
                        if n.id == 71000 && kchat_ui::inside(n.bounds, ev.x, ev.y) { in_mentions = true; break; }
                    }
                    if !in_mentions { st.mention_start = -1; changed = true; }
                }
                click_x = ev.x / ui_dpi - kchat_ui::RAIL_W;
                click_y = ev.y / ui_dpi;
                if ev.down && (st.menu_target.len > 0 || st.message_menu.len > 0) {
                    var in_popup = false;
                    for n in tree.nodes {
                        if n.id == 29100 && kchat_ui::inside(n.bounds, ev.x, ev.y) { in_popup = true; break; }
                    }
                    if !in_popup { kchat_ui::dismiss_context(st); changed = true; }
                }
            } else if ev.kind == gfx::EVENT_TEXT && (st.menu_target.len > 0 || st.message_menu.len > 0 || st.profile_pop_open) {
                kchat_ui::dismiss_context(st);
                changed = true;
            } else if ev.kind == gfx::EVENT_MOUSE_WHEEL && (st.menu_target.len > 0 || st.message_menu.len > 0 || st.profile_pop_open) {
                var in_ctx_wheel = false;
                for n in tree.nodes {
                    if (n.id == 29100 || n.id == 29601) && kchat_ui::inside(n.bounds, host.pointer.x, host.pointer.y) { in_ctx_wheel = true; break; }
                }
                if !in_ctx_wheel {
                    kchat_ui::dismiss_context(st);
                    changed = true;
                }
            }
        }

        if !smoke && has_motion && st.session.active && !st.intro_active {
            var want_h_split = false;
            var want_insp_split = false;
            var want_v_split = false;
            let no_overlay = st.modal == chat_state::MODAL_NONE && !st.quick_open && !st.screenshot_menu_open && !st.faces_open &&
                !st.profile_pop_open && !st.update_popover_open &&
                st.menu_target.len == 0 && st.message_menu.len == 0 && st.mention_start < 0;
            if no_overlay && (st.nav == chat_state::NAV_CHATS || st.nav == chat_state::NAV_CONTACTS || st.nav == chat_state::NAV_KCODE) {
                let hit_pad = 5.0 * ui_dpi;
                let can_resize_sidebar = last_w / ui_dpi >= 720.0;
                for n in tree.nodes {
                    if can_resize_sidebar && (n.id == 2019 || n.id == 318 || n.id == 19019) &&
                       motion_x >= n.bounds.x - hit_pad && motion_x <= n.bounds.x + n.bounds.w + hit_pad &&
                       motion_y >= n.bounds.y && motion_y <= n.bounds.y + n.bounds.h {
                        want_h_split = true;
                        break;
                    }
                    if st.nav == chat_state::NAV_KCODE && n.id == kcode_work_ui::INSPECTOR_SPLITTER_ID &&
                       motion_x >= n.bounds.x - hit_pad && motion_x <= n.bounds.x + n.bounds.w + hit_pad &&
                       motion_y >= n.bounds.y && motion_y <= n.bounds.y + n.bounds.h {
                        want_insp_split = true;
                        break;
                    }
                    if n.id == 2389 &&
                       motion_x >= n.bounds.x && motion_x <= n.bounds.x + n.bounds.w &&
                       motion_y >= n.bounds.y - hit_pad && motion_y <= n.bounds.y + n.bounds.h + hit_pad {
                        want_v_split = true;
                        break;
                    }
                }
            }
            if want_h_split != st.hover_sidebar_split || want_v_split != st.hover_composer_split || want_insp_split != kcode_workbench::g_wb.hover_inspector_split {
                st.hover_sidebar_split = want_h_split;
                st.hover_composer_split = want_v_split;
                kcode_workbench::g_wb.hover_inspector_split = want_insp_split;
                changed = true;
            }
            // Track hovered chat message row for quick hover translate button
            var new_hov: u8[..128] = "";
            if st.session.active && st.nav == chat_state::NAV_CHATS && st.has_active_conv &&
               st.modal == chat_state::MODAL_NONE && !st.finding && !st.multi_select &&
               !st.resizing_sidebar && !st.resizing_composer &&
               st.message_menu.len == 0 && st.menu_target.len == 0 {
                var mclip = kgpui::Rect { .. };
                for n in tree.nodes { if n.id == 230 { mclip = n.bounds; break; } }
                if mclip.w > 0 && kchat_ui::inside(mclip, motion_x, motion_y) {
                    for n in tree.nodes {
                        if n.id >= 24850014 && (n.id - 24850014) % 16 == 0 {
                            let mi = (n.id - 24850014) / 16;
                            if mi >= 0 && mi < st.messages.len && kchat_ui::inside(n.bounds, motion_x, motion_y) {
                                let mk = chat_state::msg_translate_key(st.messages[mi]);
                                chat_state::set128(new_hov, mk);
                                break;
                            }
                        }
                    }
                }
            }
            if new_hov[..] != st.hover_msg_id[..] {
                st.hover_msg_id = new_hov;
                changed = true;
            }
            // Track Work icon-button hover candidate for 350ms native KGPUI tooltip dwell
            if st.session.active && st.nav == chat_state::NAV_KCODE && st.modal == chat_state::MODAL_NONE &&
               kcode_workbench::g_wb.open_popover == kcode_workbench::POP_NONE {
                var tip_hit: i64 = 0;
                var tip_bx: f32 = 0.0;
                var tip_by: f32 = 0.0;
                for n in tree.nodes {
                    if kcode_work_ui::tooltip_for_id(n.id, st.zh).len > 0 && kchat_ui::inside(n.bounds, motion_x, motion_y) {
                        tip_hit = n.id;
                        tip_bx = n.bounds.x / max(1.0, ui_dpi);
                        tip_by = (n.bounds.y + n.bounds.h) / max(1.0, ui_dpi);
                        break;
                    }
                }
                if tip_hit != work_tip_cand_id {
                    work_tip_cand_id = tip_hit;
                    work_tip_since_ms = (gfx::time() * 1000.0) as! i64;
                    work_tip_x = tip_bx;
                    work_tip_y = tip_by;
                    if kcode_workbench::g_wb.tooltip_id != 0 {
                        kcode_workbench::g_wb.tooltip_id = 0;
                        changed = true;
                    }
                }
            } else if work_tip_cand_id != 0 || kcode_workbench::g_wb.tooltip_id != 0 {
                work_tip_cand_id = 0;
                kcode_workbench::g_wb.tooltip_id = 0;
                changed = true;
            }
            let any_modal_cur = st.modal != chat_state::MODAL_NONE || (st.finding && st.nav == chat_state::NAV_CHATS && st.has_active_conv);
            let popover_blocks_ibeam = !any_modal_cur && (st.quick_open || st.screenshot_menu_open || st.menu_target.len > 0 || st.message_menu.len > 0 || st.mention_start >= 0 || st.update_popover_open);
            let want_ibeam = !want_h_split && !want_insp_split && !want_v_split && !popover_blocks_ibeam &&
                text_select::wants_ibeam(elements, tree, motion_x, motion_y, ui_dpi, any_modal_cur);
            let want_cur: i32 = if want_h_split || want_insp_split { 7 } else if want_v_split { 8 } else if want_ibeam { 1 } else { 0 };
            if want_cur != active_cursor {
                let cptr = if want_cur == 7 { cur_ew } else if want_cur == 8 { cur_ns } else if want_cur == 1 { cur_ibeam } else { cur_default };
                if cptr != 0 { let _ = set_cursor(cptr); }
                active_cursor = want_cur;
            }
        }
        if !smoke {
            let fnow_ms = (gfx::time() * 1000.0) as! i64;
            if work_tip_cand_id != 0 && kcode_workbench::g_wb.tooltip_id != work_tip_cand_id &&
               st.nav == chat_state::NAV_KCODE && st.modal == chat_state::MODAL_NONE &&
               kcode_workbench::g_wb.open_popover == kcode_workbench::POP_NONE &&
               fnow_ms - work_tip_since_ms >= 350 {
                kcode_workbench::g_wb.tooltip_id = work_tip_cand_id;
                kcode_workbench::g_wb.tooltip_x = work_tip_x;
                kcode_workbench::g_wb.tooltip_y = work_tip_y;
                changed = true;
                host.dirty = true;
            }
            if has_wheel && st.session.active {
                for si in pre_sc_ids.len {
                    let sid = pre_sc_ids[si];
                    if sid <= 0 { continue; }
                    let sh = kgpui::scroll_handle(sid);
                    let post_y = sh.offset(tree).y;
                    let dy = post_y - pre_sc_y[si];
                    if abs(dy) > 0.05 {
                        if !st.reduced_motion {
                            let smooth_y = motion::push_scroll_wheel(sid, pre_sc_y[si], dy, fnow_ms, false);
                            let _ = sh.set_offset(tree, kgpui::Point { 0, smooth_y });
                            let _ = host.request_animation_frame();
                        } else {
                            let _ = motion::push_scroll_wheel(sid, pre_sc_y[si], dy, fnow_ms, true);
                        }
                        host.dirty = true;
                    }
                }
            }
            if (st.modal != chat_state::MODAL_NONE || st.finding || st.nav == chat_state::NAV_SETTINGS) &&
               (st.resizing_sidebar || st.resizing_composer || st.hover_sidebar_split || st.hover_composer_split || active_cursor != 0) {
                st.resizing_sidebar = false;
                st.resizing_composer = false;
                st.hover_sidebar_split = false;
                st.hover_composer_split = false;
                if active_cursor != 0 && cur_default != 0 { let _ = set_cursor(cur_default); active_cursor = 0; }
                changed = true;
            }
            if evs.len > 0 || fnow_ms - last_focus_poll_ms >= 120 {
                last_focus_poll_ms = fnow_ms;
                let focused = ime_window != 0 && keyboard_window() == ime_window;
                if focused != st.window_focused {
                    st.window_focused = focused;
                    if !focused {
                        st.screenshot_menu_open = false;
                        text_select::cancel_drag(tsel);
                        st.resizing_sidebar = false;
                        st.resizing_composer = false;
                        photo_dragging = false;
                    }
                    if native_window != 0 { window_frame::position_buttons(native_window); }
                    let resume_ms = ws_client::mono_ms();
                    if focused { ws_client::probe_on_resume(wsc, resume_ms); }
                    if focused && st.update_next_auto_ms > 0 && resume_ms >= st.update_next_auto_ms - (AUTO_UPDATE_INTERVAL_MS - AUTO_UPDATE_RESUME_GAP_MS) {
                        st.update_next_auto_ms = resume_ms;
                    }
                    if !focused && st.preedit.len > 0 { st.preedit.clear(); st.preedit_start = 0; st.preedit_len = 0; }
                    changed = true;
                }
            }
            // A detached chat list has no offset. Do not mistake that for a
            // scroll to the latest message while contacts or settings are open.
            if st.nav == chat_state::NAV_CHATS && st.has_active_conv && !st.finding && !st.jump_pending && !st.scroll_restore_pending {
                let offset = kgpui::scroll_handle(230).offset(tree).y;
                let was_older = st.reading_older;
                st.reading_older = offset > 2 * ui_dpi || offset < -2 * ui_dpi;
                if st.reading_older != was_older { changed = true; }
                chat_state::save_scroll(st, offset);
                if was_older && !st.reading_older && !st.context_open && st.located.len > 0 {
                    chat_state::reset_location(st);
                    changed = true;
                }
            }
        }
        // Route text input, IME preedit, backspace (with key repeat), and navigation to active input field
        for ev in evs {
            if ime_ready && ev.kind == desktop::PREEDIT {
                let idx = ev.codepoint as i64;
                if idx >= 0 && idx < ime_input.marks.len {
                    let mark = ime_input.marks[idx];
                    chat_state::set256(st.preedit, ime_input.bytes[mark.start..mark.end]);
                    st.preedit_start = mark.cursor;
                    st.preedit_len = mark.length;
                    changed = true;
                }
                continue;
            }
            if !smoke && ev.kind == gfx::EVENT_KEY && ev.down && st.preedit.len == 0 {
                if ev.scancode == gfx::scancode("A") && (ev.mods & gfx::MOD_CTRL) != 0 &&
                   ((ev.mods & (gfx::MOD_GUI | gfx::MOD_ALT)) != 0 || (!screen_cap::is_macos() && (ev.mods & gfx::MOD_SHIFT) != 0)) {
                    if !ev.repeat { trigger_screenshot = true; }
                    continue;
                }
                let cmd = (ev.mods & (gfx::MOD_CTRL | gfx::MOD_GUI)) != 0;
                let extend = gfx::key_down("Left Shift") || gfx::key_down("Right Shift");
                let alt = gfx::key_down("Left Alt") || gfx::key_down("Right Alt");
                if st.modal == chat_state::MODAL_ATTACHMENT && st.attachment_mid.len > 0 && st.attachment_image {
                    if ev.scancode == gfx::scancode("Left") {
                        if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PHOTO_PREV) { changed = true; }
                        continue;
                    }
                    if ev.scancode == gfx::scancode("Right") {
                        if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PHOTO_NEXT) { changed = true; }
                        continue;
                    }
                    if ev.scancode == gfx::scancode("=") || ev.scancode == gfx::scancode("Keypad +") {
                        if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PHOTO_ZOOM_IN) { changed = true; }
                        continue;
                    }
                    if ev.scancode == gfx::scancode("-") || ev.scancode == gfx::scancode("Keypad -") {
                        if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PHOTO_ZOOM_OUT) { changed = true; }
                        continue;
                    }
                    if ev.scancode == gfx::scancode("0") || ev.scancode == gfx::scancode("Keypad 0") {
                        if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PHOTO_ZOOM_RESET) { changed = true; }
                        continue;
                    }
                    if !cmd && ev.scancode == gfx::scancode("R") {
                        if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PHOTO_ROTATE) { changed = true; }
                        continue;
                    }
                    if cmd && ev.scancode == gfx::scancode("C") {
                        let ok_cp = copy_preview_image(st, preview_src_rgba[..], preview_src_w, preview_src_h);
                        chat_state::notify_toast(st, if ok_cp { theme::tr(st.zh, "Image copied", "已复制图片") } else { theme::tr(st.zh, "Copy failed", "复制失败") });
                        changed = true;
                        continue;
                    }
                    if cmd && ev.scancode == gfx::scancode("S") && !st.attachment_loading {
                        if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FILE_CONFIRM) { changed = true; }
                        continue;
                    }
                }
                if ev.scancode == gfx::scancode("Backspace") {
                    if active_field == kchat_ui::FLD_COMPOSER && alt && st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE {
                        composer::undo_push(undo_ring, st.in_composer[..], st.draft_cursor);
                        if composer::erase_word(st) { changed = true; }
                        continue;
                    }
                    if active_field == kcode_work_ui::FLD_CHAT_INPUT && st.nav == chat_state::NAV_KCODE && st.modal == chat_state::MODAL_NONE {
                        if cmd {
                            if kcode_work_ui::field_clear(kcode_workbench::g_wb, active_field) { changed = true; }
                        } else if alt {
                            if kcode_work_ui::chat_erase_word(kcode_workbench::g_wb) { changed = true; }
                        } else if kcode_work_ui::chat_erase(kcode_workbench::g_wb, false) {
                            changed = true;
                        }
                        continue;
                    }
                    if active_field != kchat_ui::FLD_NONE && active_field != kchat_ui::FLD_COMPOSER && (cmd || alt || tsel.field_all == active_field) {
                        text_select::clear(tsel);
                        if kchat_ui::clear_single_line_field(st, active_field) { changed = true; }
                        continue;
                    }
                    if active_field == kchat_ui::FLD_COMPOSER { composer::undo_push(undo_ring, st.in_composer[..], st.draft_cursor); }
                    if kchat_ui::handle_backspace(st, active_field) { changed = true; }
                    continue;
                }
                if ev.scancode == gfx::scancode("Up") || ev.scancode == gfx::scancode("Down") {
                    let step: i64 = if ev.scancode == gfx::scancode("Down") { 1 } else { -1 };
                    if st.session.active && (st.modal == chat_state::MODAL_FORWARD || st.modal == chat_state::MODAL_CREATE_GRP ||
                       st.modal == chat_state::MODAL_INVITE || st.modal == chat_state::MODAL_MEMBERS) {
                        if kchat_ui::move_picker(st, tree, step) { changed = true; }
                        continue;
                    }
                    if cmd && st.session.active && st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE {
                        if step_conversation(st, wsc, active_field, step) { changed = true; }
                        continue;
                    }
                    if active_field == kchat_ui::FLD_COMPOSER && st.mention_start >= 0 {
                        if kchat_ui::move_mention(st, step) { changed = true; }
                        continue;
                    }
                    if active_field == kchat_ui::FLD_SEARCH && st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE {
                        if kchat_ui::move_search(st, step) { changed = true; }
                        continue;
                    }
                    if active_field == kchat_ui::FLD_FIND && st.finding && st.modal == chat_state::MODAL_NONE {
                        if kchat_ui::move_history(st, step) { changed = true; }
                        continue;
                    }
                    if step < 0 && active_field == kchat_ui::FLD_COMPOSER && st.in_composer.len == 0 && !st.has_editing &&
                       st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE && !st.finding && st.has_active_conv {
                        var mi = st.messages.len - 1;
                        while mi >= 0 {
                            let m = st.messages[mi];
                            if m.conv_target[..] == st.active_target[..] && m.channel_type == st.active_ch_type &&
                               m.is_send && !m.is_recalled && m.msg_type[..] == message::MSG_TEXT && m.msg_id.len > 0 {
                                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_EDIT_BASE + mi) { changed = true; }
                                break;
                            }
                            mi -= 1;
                        }
                        if changed { continue; }
                    }
                    if active_field == kchat_ui::FLD_COMPOSER && st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE && !st.finding {
                        if composer::move_vertical(st, elements, tree, step > 0, extend, ui_dpi) { changed = true; }
                        continue;
                    }
                    if st.nav == chat_state::NAV_KCODE && st.modal == chat_state::MODAL_NONE &&
                       kcode_workbench::g_wb.cmd_palette_open {
                        if kcode_work_ui::palette_move(kcode_workbench::g_wb, step as i32, st.zh) { changed = true; }
                        continue;
                    }
                    if active_field == kcode_work_ui::FLD_CHAT_INPUT && st.nav == chat_state::NAV_KCODE &&
                       st.modal == chat_state::MODAL_NONE {
                        if kcode_work_ui::completion_mode(kcode_workbench::g_wb) > 0 {
                            if kcode_work_ui::completion_move(kcode_workbench::g_wb, step as i32) { changed = true; }
                            continue;
                        }
                        if kcode_work_ui::chat_move_vertical(kcode_workbench::g_wb, elements, tree, step > 0, extend, ui_dpi) {
                            changed = true;
                            continue;
                        }
                        if find(kcode_workbench::g_wb.chat_input[..], "\n") < 0 {
                            if kcode_workbench::navigate_prompt_history(kcode_workbench::g_wb, step < 0) { changed = true; }
                            continue;
                        }
                    }
                }
                if cmd && ev.scancode == gfx::scancode("C") && tsel.active && tsel.selected_text.len > 0 {
                    let ok_cp = gfx::set_clipboard(tsel.selected_text[..]);
                    chat_state::notify_toast(st, if ok_cp { theme::tr(st.zh, "Copied", "已复制") } else { theme::tr(st.zh, "Copy failed", "复制失败") });
                    changed = true;
                    continue;
                }
                if active_field == kchat_ui::FLD_COMPOSER &&
                   st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE && !st.finding {
                    let left = ev.scancode == gfx::scancode("Left") || ev.scancode == gfx::scancode("Home");
                    let right = ev.scancode == gfx::scancode("Right") || ev.scancode == gfx::scancode("End");
                    if left || right {
                        if alt && !cmd {
                            composer::move_word(st, right, extend);
                        } else {
                            let edge = cmd || ev.scancode == gfx::scancode("Home") || ev.scancode == gfx::scancode("End");
                            composer::move_cursor(st, right, edge, extend);
                        }
                        changed = true;
                    } else if cmd && ev.scancode == gfx::scancode("Z") {
                        if composer::undo_apply(undo_ring, st, extend) { changed = true; }
                    } else if cmd && ev.scancode == gfx::scancode("A") {
                        text_select::clear(tsel);
                        composer::select_all(st);
                        changed = true;
                    } else if cmd && (ev.scancode == gfx::scancode("C") || ev.scancode == gfx::scancode("X")) {
                        let a, b = chat_state::draft_range(st);
                        if a < b && gfx::set_clipboard(st.in_composer[a..b]) {
                            if ev.scancode == gfx::scancode("X") {
                                composer::undo_push(undo_ring, st.in_composer[..], st.draft_cursor);
                                changed = composer::erase(st, false);
                            } else {
                                chat_state::notify_toast(st, theme::tr(st.zh, "Copied", "已复制"));
                                changed = true;
                            }
                        }
                    } else if ev.scancode == gfx::scancode("Delete") {
                        composer::undo_push(undo_ring, st.in_composer[..], st.draft_cursor);
                        if composer::erase(st, true) { changed = true; }
                    }
                } else if active_field == kcode_work_ui::FLD_CHAT_INPUT &&
                          st.nav == chat_state::NAV_KCODE && st.modal == chat_state::MODAL_NONE {
                    let left = ev.scancode == gfx::scancode("Left") || ev.scancode == gfx::scancode("Home");
                    let right = ev.scancode == gfx::scancode("Right") || ev.scancode == gfx::scancode("End");
                    if left || right {
                        if alt && !cmd {
                            kcode_work_ui::chat_move_word(kcode_workbench::g_wb, right, extend);
                        } else {
                            let edge = cmd || ev.scancode == gfx::scancode("Home") || ev.scancode == gfx::scancode("End");
                            kcode_work_ui::chat_move_cursor(kcode_workbench::g_wb, right, edge, extend);
                        }
                        changed = true;
                    } else if cmd && ev.scancode == gfx::scancode("Z") {
                        if kcode_workbench::chat_undo_apply(kcode_workbench::g_wb, extend) { changed = true; }
                    } else if cmd && ev.scancode == gfx::scancode("A") {
                        text_select::clear(tsel);
                        kcode_work_ui::chat_select_all(kcode_workbench::g_wb);
                        changed = true;
                    } else if cmd && (ev.scancode == gfx::scancode("C") || ev.scancode == gfx::scancode("X")) {
                        let a, b = kcode_workbench::chat_draft_range(kcode_workbench::g_wb);
                        if a < b && gfx::set_clipboard(kcode_workbench::g_wb.chat_input[a..b]) {
                            if ev.scancode == gfx::scancode("X") {
                                changed = kcode_work_ui::chat_erase(kcode_workbench::g_wb, false);
                            } else {
                                chat_state::notify_toast(st, theme::tr(st.zh, "Copied", "已复制"));
                                changed = true;
                            }
                        }
                    } else if ev.scancode == gfx::scancode("Delete") {
                        if kcode_work_ui::chat_erase(kcode_workbench::g_wb, true) { changed = true; }
                    }
                } else if active_field != kchat_ui::FLD_NONE && active_field != kchat_ui::FLD_COMPOSER && cmd &&
                          ev.scancode == gfx::scancode("A") {
                    if text_select::select_all_field(tsel, elements, active_field) {
                        changed = true;
                        host.dirty = true;
                    }
                } else if active_field != kchat_ui::FLD_NONE && active_field != kchat_ui::FLD_COMPOSER && cmd &&
                          (ev.scancode == gfx::scancode("C") || ev.scancode == gfx::scancode("X")) {
                    var fcopy: u8[>..] = [];
                    if kchat_ui::field_text_copy(st, active_field, fcopy) && fcopy.len > 0 {
                        let _ = gfx::set_clipboard(fcopy[..]);
                        if ev.scancode == gfx::scancode("X") && kchat_ui::clear_single_line_field(st, active_field) {
                            text_select::clear(tsel);
                            changed = true;
                        } else {
                            chat_state::notify_toast(st, theme::tr(st.zh, "Copied", "已复制"));
                            changed = true;
                        }
                    }
                }
            }
            if !smoke && ev.kind == gfx::EVENT_KEY && ev.down && st.preedit.len == 0 && (ev.mods & (gfx::MOD_CTRL | gfx::MOD_GUI)) != 0 {
                let shift_k = gfx::key_down("Left Shift") || gfx::key_down("Right Shift");
                if ev.scancode == gfx::scancode("Return") {
                    if shift_k && st.draft_tr_open && st.draft_tr_status == translator::STATUS_READY && st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE {
                        if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_DRAFT_TR_SEND) {
                            sent = true;
                            changed = true;
                        }
                        continue;
                    }
                    modified_enter = true;
                }
                if shift_k && ev.scancode == gfx::scancode("T") && st.session.active && st.nav == chat_state::NAV_CHATS && st.has_active_conv && st.modal == chat_state::MODAL_NONE && !st.finding {
                    if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_DRAFT_TR_TOGGLE) { changed = true; }
                    continue;
                }
                if ev.scancode == gfx::scancode("W") {
                    voice_cancel_all(st, vcap);
                    voice_fn_active = false;
                    voice_key_active = false;
                    voice_fn_since = 0;
                    window_frame::hide_to_background(native_window, ime_window);
                    hidden_in_bg = true;
                    st.window_focused = false;
                    break;
                }
                if ev.scancode == gfx::scancode("K") && st.session.active {
                    if st.nav == chat_state::NAV_KCODE && st.modal == chat_state::MODAL_NONE {
                        if kcode_work_ui::handle_action(kcode_workbench::g_wb, kcode_work_ui::ACT_CMD_PALETTE_TOGGLE, active_field, st.zh, ws_client::now_ms()) { changed = true; }
                    } else if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OPEN_CMD) { changed = true; }
                } else if ev.scancode == gfx::scancode("D") && st.session.active && st.nav == chat_state::NAV_CHATS && st.has_active_conv && st.modal == chat_state::MODAL_NONE && !st.finding {
                    if !voice_key_consumed && !voice_key_active && !voice::is_active_phase(st.voice_phase) {
                        voice_key_consumed = true;
                        active_field = kchat_ui::FLD_COMPOSER;
                        if voice_begin_session(st, vcap, voice_asking_mic, voice_asking_speech, true, ws_client::now_ms()) {
                            voice_key_active = true;
                            changed = true;
                        } else if st.modal != chat_state::MODAL_NONE || st.nav != chat_state::NAV_CHATS || st.toast_text.len > 0 {
                            changed = true;
                        }
                    }
                    continue;
                } else if ev.scancode == gfx::scancode("R") && st.session.active {
                    if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_REFRESH) { changed = true; }
                } else if ev.scancode == gfx::scancode("1") && st.session.active {
                    if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS) { changed = true; }
                } else if ev.scancode == gfx::scancode("2") && st.session.active {
                    if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CONTACTS) { changed = true; }
                } else if ev.scancode == gfx::scancode("3") && st.session.active {
                    if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_SETTINGS) { changed = true; }
                } else if ev.scancode == gfx::scancode("4") && st.session.active {
                    if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_KCODE) { changed = true; }
                } else if shift_k && ev.scancode == gfx::scancode("Y") && st.session.active && st.nav == chat_state::NAV_KCODE && kcode_workbench::g_wb.approvals.len > 0 {
                    if kcode_work_ui::handle_action(kcode_workbench::g_wb, kcode_work_ui::ACT_APPROVAL_ALLOW, active_field, st.zh, ws_client::now_ms()) { changed = true; }
                } else if shift_k && ev.scancode == gfx::scancode("N") && st.session.active && st.nav == chat_state::NAV_KCODE && kcode_workbench::g_wb.approvals.len > 0 {
                    if kcode_work_ui::handle_action(kcode_workbench::g_wb, kcode_work_ui::ACT_APPROVAL_DENY, active_field, st.zh, ws_client::now_ms()) { changed = true; }
                } else if ev.scancode == gfx::scancode("N") && st.session.active {
                    if st.nav == chat_state::NAV_KCODE {
                        if kcode_work_ui::handle_action(kcode_workbench::g_wb, kcode_work_ui::ACT_CHAT_NEW, active_field, st.zh, ws_client::now_ms()) { changed = true; }
                    } else {
                        let nact = if shift_k { kchat_ui::ACT_OPEN_CREATE_GRP } else { kchat_ui::ACT_ADD_CONTACT };
                        if kchat_ui::handle_action(st, wsc, active_field, nact) { changed = true; }
                    }
                } else if ev.scancode == gfx::scancode("O") && st.session.active && st.nav == chat_state::NAV_KCODE && !demo && screen_cap::is_macos() {
                    kcode_workbench::close_all_popovers(kcode_workbench::g_wb);
                    var dir_o: u8[>..] = [];
                    if window_frame::pick_open_directory(dir_o) && dir_o.len > 0 {
                        let _ = kcode_workbench::add_or_switch_workspace(kcode_workbench::g_wb, dir_o[..]);
                        changed = true;
                    }
                } else if ev.scancode == gfx::scancode("I") && st.session.active && st.nav == chat_state::NAV_CHATS && st.has_active_conv {
                    if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_INSPECTOR) { changed = true; }
                } else if ev.scancode == gfx::scancode(",") {
                    if st.session.active {
                        if st.nav == chat_state::NAV_KCODE && st.modal == chat_state::MODAL_NONE {
                            if kcode_work_ui::handle_action(kcode_workbench::g_wb, kcode_work_ui::ACT_SETTINGS_TOGGLE, active_field, st.zh, ws_client::now_ms()) { changed = true; }
                        } else {
                            let sact = if st.nav == chat_state::NAV_SETTINGS { kchat_ui::ACT_SETTINGS_CLOSE } else { kchat_ui::ACT_NAV_SETTINGS };
                            if kchat_ui::handle_action(st, wsc, active_field, sact) { changed = true; }
                        }
                    } else {
                        if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_SRV_CFG) { changed = true; }
                    }
                } else if ev.scancode == gfx::scancode("B") && st.session.active && st.nav == chat_state::NAV_KCODE {
                    if kcode_work_ui::handle_action(kcode_workbench::g_wb, kcode_work_ui::ACT_SIDEBAR_COLLAPSE, active_field, st.zh, ws_client::now_ms()) { changed = true; }
                } else if ev.scancode == gfx::scancode("J") && st.session.active && st.nav == chat_state::NAV_KCODE {
                    if kcode_work_ui::handle_action(kcode_workbench::g_wb, kcode_work_ui::ACT_DRAWER_TOGGLE, active_field, st.zh, ws_client::now_ms()) { changed = true; }
                } else if ev.scancode == gfx::scancode("F") && st.session.active {
                    if st.nav == chat_state::NAV_KCODE {
                        if kcode_work_ui::handle_action(kcode_workbench::g_wb, kcode_work_ui::ACT_TRANSCRIPT_FIND_TOGGLE, active_field, st.zh, ws_client::now_ms()) { changed = true; }
                    } else if !st.finding && kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIND) { changed = true; }
                    else if st.finding && st.modal == chat_state::MODAL_NONE { active_field = kchat_ui::FLD_FIND; changed = true; }
                } else if ev.scancode == gfx::scancode("V") && active_field != kchat_ui::FLD_NONE {
                    if active_field == kchat_ui::FLD_COMPOSER { composer::undo_push(undo_ring, st.in_composer[..], st.draft_cursor); }
                    if active_field == kcode_work_ui::FLD_CHAT_INPUT { kcode_workbench::chat_undo_push(kcode_workbench::g_wb); }
                    var clip: u8[>..] = [];
                    var board = macos::Pasteboard { .. };
                    if active_field == kchat_ui::FLD_COMPOSER && !demo && board.open(macos::BoardKind.General) {
                        let staged = paste_from_board(st, active_field, board, clip);
                        board.close();
                        if staged { changed = true; continue; }
                    } else if active_field == kcode_work_ui::FLD_CHAT_INPUT && !demo && board.open(macos::BoardKind.General) {
                        let staged_w = paste_work_from_board(prefs_dir[..], ws_client::now_ms(), board, clip);
                        board.close();
                        if staged_w {
                            chat_state::notify_toast(st, theme::tr(st.zh, "Image attached to Work prompt", "已粘贴图片到工作区附件"));
                            changed = true;
                            continue;
                        }
                    } else {
                        var win_img: u8[>..] = [];
                        if active_field == kchat_ui::FLD_COMPOSER && !demo && window_frame::read_clipboard_image(win_img) {
                            if kchat_ui::paste_image_bytes(st, active_field, win_img[..]) { changed = true; continue; }
                        } else if active_field == kcode_work_ui::FLD_CHAT_INPUT && !demo && window_frame::read_clipboard_image(win_img) {
                            if paste_work_image_bytes(prefs_dir[..], ws_client::now_ms(), false, win_img[..]) {
                                chat_state::notify_toast(st, theme::tr(st.zh, "Image attached to Work prompt", "已粘贴图片到工作区附件"));
                                changed = true;
                                continue;
                            }
                        }
                        let _ = desktop::exchange_clipboard(false, clip);
                    }
                    if clip.len > 0 {
                        if kchat_ui::handle_text_input(st, active_field, clip[..]) { changed = true; }
                        else if active_field == kchat_ui::FLD_COMPOSER {
                            chat_state::notify_toast(st, theme::tr(st.zh, "Paste exceeds draft limit", "粘贴内容超出输入上限"));
                            changed = true;
                        }
                    }
                }
            }
            if ev.kind == gfx::EVENT_TEXT {
                if st.preedit.len > 0 { st.preedit.clear(); st.preedit_start = 0; st.preedit_len = 0; }
                var tb: u8[>..] = [];
                // Decode codepoint into UTF-8
                let cp = ev.codepoint;
                if cp >= 32 && cp < 0x80 {
                    tb.push(cp as! u8);
                } else if cp >= 0x80 && cp < 0x800 {
                    tb.push((0xc0 | (cp >> 6)) as! u8);
                    tb.push((0x80 | (cp & 0x3f)) as! u8);
                } else if cp >= 0x800 && cp < 0x10000 {
                    tb.push((0xe0 | (cp >> 12)) as! u8);
                    tb.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
                    tb.push((0x80 | (cp & 0x3f)) as! u8);
                } else if cp >= 0x10000 && cp <= 0x10ffff {
                    tb.push((0xf0 | (cp >> 18)) as! u8);
                    tb.push((0x80 | ((cp >> 12) & 0x3f)) as! u8);
                    tb.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
                    tb.push((0x80 | (cp & 0x3f)) as! u8);
                }
                if tb.len > 0 {
                    if tsel.field_all == active_field && active_field != kchat_ui::FLD_NONE && active_field != kchat_ui::FLD_COMPOSER {
                        let _ = kchat_ui::clear_single_line_field(st, active_field);
                        text_select::clear(tsel);
                    }
                    if active_field == kchat_ui::FLD_COMPOSER { composer::undo_push(undo_ring, st.in_composer[..], st.draft_cursor); }
                    if kchat_ui::handle_text_input(st, active_field, tb[..]) {
                        if active_field == kchat_ui::FLD_COMPOSER { chat_state::send_typing(st, wsc); }
                        changed = true;
                    }
                }
            }
        }
        if st.preedit.len == 0 && gfx::key_pressed("Return") {
            if !st.session.active {
                let auth_ret = if st.show_server_cfg { kchat_ui::ACT_AUTH_SAVE_SRV } else { kchat_ui::ACT_AUTH_SUBMIT };
                if kchat_ui::handle_action(st, wsc, active_field, auth_ret) { changed = true; }
            } else if st.modal == chat_state::MODAL_ATTACHMENT && st.attachment_name.len > 0 && !(st.attachment_pasted && !st.attachment_image) {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FILE_CONFIRM) { sent = true; changed = true; }
            } else if st.modal == chat_state::MODAL_FORWARD || st.modal == chat_state::MODAL_CREATE_GRP ||
                      st.modal == chat_state::MODAL_INVITE || st.modal == chat_state::MODAL_MEMBERS {
                let pact = kchat_ui::picker_enter_action(st);
                if pact > 0 && kchat_ui::handle_action(st, wsc, active_field, pact) { changed = true; }
            } else if active_field == kchat_ui::FLD_COMPOSER {
                let shift = gfx::key_down("Left Shift") || gfx::key_down("Right Shift");
                if !shift && !modified_enter && st.mention_start >= 0 && kchat_ui::choose_mention(st) {
                    changed = true;
                } else if kchat_ui::newline_key(st.modified_return, shift, modified_enter) {
                    if kchat_ui::handle_text_input(st, active_field, "\n") { changed = true; }
                } else if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEND_MSG) { changed = true; }
            } else if active_field == kchat_ui::FLD_FIND && st.finding {
                let hit = kchat_ui::history_enter(st);
                if hit > 0 && kchat_ui::handle_action(st, wsc, active_field, hit) { changed = true; }
            } else if active_field == kchat_ui::FLD_NOTE {
                changed = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NOTE_SAVE);
            } else if active_field == kchat_ui::FLD_SEARCH && st.nav == chat_state::NAV_CHATS {
                let hit = kchat_ui::first_chat_result(st);
                if hit > 0 && kchat_ui::handle_action(st, wsc, active_field, hit) { changed = true; }
            } else if active_field == kchat_ui::FLD_DIRECTORY {
                let hit = kchat_ui::first_directory_result(st);
                if hit > 0 && kchat_ui::handle_action(st, wsc, active_field, hit) { changed = true; }
            } else if active_field == kchat_ui::FLD_USER_SEARCH {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEARCH_USERS) { changed = true; }
            } else if active_field == kchat_ui::FLD_NICK {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SAVE_PROFILE) { changed = true; }
            } else if active_field == kchat_ui::FLD_ANNOUNCE {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SAVE_ANNOUNCE) { changed = true; }
            } else if active_field == kchat_ui::FLD_GROUP_RENAME {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_RENAME_GROUP_SAVE) { changed = true; }
            } else if active_field == kchat_ui::FLD_GROUP_NICK {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_GRP_NICK_SAVE) { changed = true; }
            } else if active_field == kchat_ui::FLD_FEEDBACK {
                if kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_FEEDBACK) { changed = true; }
            } else if kcode_work_ui::is_work_field(active_field) {
                let shift = gfx::key_down("Left Shift") || gfx::key_down("Right Shift");
                if kcode_work_ui::handle_return(kcode_workbench::g_wb, active_field, shift, modified_enter, ws_client::now_ms()) { changed = true; }
            }
        }

        // Dispatch UI click & shortcut actions
        if host.actions.len > 0 && !st.resizing_sidebar && !st.resizing_composer && !kcode_workbench::g_wb.resizing_inspector {
            for raw_act in host.actions {
                let resolved = elements.element_action(tree, raw_act);
                let act = if resolved > 0 { resolved } else { raw_act };
                let rail = (raw_act == 111 && resolved == kchat_ui::ACT_OPEN_CMD) ||
                           (raw_act == 102 && resolved == kchat_ui::ACT_NAV_CHATS) ||
                           (raw_act == 103 && resolved == kchat_ui::ACT_NAV_CONTACTS) ||
                           (raw_act == 108 && resolved == kchat_ui::ACT_NAV_ACTIVITY) ||
                           (raw_act == 107 && resolved == kchat_ui::ACT_NAV_KCODE) ||
                           (raw_act == 112 && resolved == kchat_ui::ACT_TOGGLE_THEME) ||
                           (raw_act == 105 && resolved == kchat_ui::ACT_NAV_SETTINGS);
                if !pointer_input::allow_action(suppress_drag_click, rail) { continue; }
                if !smoke && act == kchat_ui::ACT_REVEAL_DOWNLOADS {
                    var home_dir: u8[>..] = [];
                    if preferences::home_dir(home_dir) {
                        let dl_dir = str(home_dir[..], "/Downloads/KChat");
                        let _ = make_dir_all(dl_dir[..]);
                        if !window_frame::reveal_in_finder(dl_dir[..]) {
                            chat_state::notify_toast(st, theme::tr(st.zh, "Could not open downloads folder", "无法打开下载目录"));
                        }
                        changed = true;
                    }
                    continue;
                }
                if !smoke && kchat_ui::starts_screenshot(act) {
                    let _ = kchat_ui::handle_action(st, wsc, active_field, act);
                    trigger_screenshot = true;
                    changed = true;
                    break;
                }
                if !smoke && !demo && screen_cap::is_macos() && act == kcode_work_ui::ACT_WS_PICK_FOLDER {
                    kcode_workbench::close_all_popovers(kcode_workbench::g_wb);
                    var dir_w: u8[>..] = [];
                    if window_frame::pick_open_directory(dir_w) && dir_w.len > 0 {
                        let _ = kcode_workbench::add_or_switch_workspace(kcode_workbench::g_wb, dir_w[..]);
                        changed = true;
                    }
                    continue;
                }
                if !smoke && act >= kcode_work_ui::ACT_COPY_ITEM_BASE && act < kcode_work_ui::ACT_COPY_ITEM_BASE + 500 {
                    let ci = act - kcode_work_ui::ACT_COPY_ITEM_BASE;
                    if ci >= 0 && ci < kcode_workbench::g_wb.items.len && kcode_workbench::g_wb.items[ci].text.len > 0 {
                        let ok_wc = gfx::set_clipboard(kcode_workbench::g_wb.items[ci].text[..]);
                        chat_state::notify_toast(st, if ok_wc { theme::tr(st.zh, "Copied", "已复制") } else { theme::tr(st.zh, "Copy failed", "复制失败") });
                        kcode_workbench::close_all_popovers(kcode_workbench::g_wb);
                        changed = true;
                    }
                    continue;
                }
                if !smoke && act >= kcode_work_ui::ACT_COPY_CODE_BASE && act < kcode_work_ui::ACT_COPY_CODE_BASE + 2000 {
                    var cbuf: u8[>..] = [];
                    if kcode_work_ui::extract_code_block(kcode_workbench::g_wb, act - kcode_work_ui::ACT_COPY_CODE_BASE, cbuf) {
                        let ok_cc = gfx::set_clipboard(cbuf[..]);
                        chat_state::notify_toast(st, if ok_cc { theme::tr(st.zh, "Code copied", "代码已复制") } else { theme::tr(st.zh, "Copy failed", "复制失败") });
                        changed = true;
                    }
                    continue;
                }
                if !smoke && !demo && (screen_cap::is_macos() || window_frame::is_windows_host()) &&
                   act == kcode_work_ui::ACT_WORK_ATTACH {
                    kcode_workbench::close_all_popovers(kcode_workbench::g_wb);
                    var picked_w: u8[>..] = [];
                    if window_frame::pick_open_files(false, picked_w) && picked_w.len > 0 {
                        var start_w: i64 = 0;
                        for j in (picked_w.len + 1) {
                            if j < picked_w.len && picked_w[j] != 0 { continue; }
                            if j > start_w { let _ = kcode_workbench::add_attachment(kcode_workbench::g_wb, picked_w[start_w..j], 0); }
                            start_w = j + 1;
                        }
                        changed = true;
                    }
                    continue;
                }
                if !smoke && !demo && (screen_cap::is_macos() || window_frame::is_windows_host()) &&
                   (act == kchat_ui::ACT_ATTACH || act == kchat_ui::ACT_PORTRAIT || act == kchat_ui::ACT_GRP_AVATAR) {
                    var picked: u8[>..] = [];
                    if window_frame::pick_open_files(act != kchat_ui::ACT_ATTACH, picked) && picked.len > 0 {
                        if act == kchat_ui::ACT_ATTACH {
                            var start: i64 = 0;
                            for j in (picked.len + 1) {
                                if j < picked.len && picked[j] != 0 { continue; }
                                if j > start && !stage_composer_path(st, active_field, picked[start..j]) &&
                                   chat_state::draft_attachment_count(st) >= 9 { break; }
                                start = j + 1;
                            }
                        } else if chat_state::stage_file_path(st, picked[..]) {
                            st.choosing_avatar = true;
                            st.choosing_group_avatar = act == kchat_ui::ACT_GRP_AVATAR;
                            st.modal = chat_state::MODAL_ATTACHMENT;
                        } else if st.err_modal.len > 0 {
                            chat_state::notify_toast(st, st.err_modal[..]);
                        }
                        changed = true;
                    }
                    continue;
                }
                if !smoke && act == kchat_ui::ACT_WALLET_COPY_URL && st.wallet_connect_url.len > 0 {
                    let ok = gfx::set_clipboard(st.wallet_connect_url[..]);
                    chat_state::set128(st.server_status, if ok { theme::tr(st.zh, "Sign-in link copied", "签名链接已复制，可在浏览器打开") } else { theme::tr(st.zh, "Copy failed", "复制失败") });
                    changed = true;
                    continue;
                }
                if !smoke && act >= kchat_ui::ACT_COPY_BASE && act < kchat_ui::ACT_COPY_BASE + st.messages.len {
                    let text = st.messages[act - kchat_ui::ACT_COPY_BASE].text;
                    var cfs: i64 = 0; var cfe: i64 = 0;
                    let copy_slice = if kchat_ui::is_fenced_code(text[..]) { kchat_ui::strip_code_fence(text[..]) }
                        else if kchat_ui::find_fenced_code(text[..], cfs, cfe) { kchat_ui::strip_code_fence(text[cfs..cfe]) }
                        else { text[..] };
                    let ok = gfx::set_clipboard(copy_slice);
                    kchat_ui::dismiss_context(st);
                    chat_state::notify_toast(st, if ok { theme::tr(st.zh, "Copied", "已复制") } else { theme::tr(st.zh, "Copy failed", "复制失败") });
                    changed = true;
                    continue;
                }
                if !smoke && act >= kchat_ui::NOTE_POP_BASE && act < kchat_ui::NOTE_ABOUT_BASE + release_info::MAX_NOTE_BYTES {
                    let point = kgpui::Point { (click_x + kchat_ui::RAIL_W) * ui_dpi, click_y * ui_dpi };
                    let tag = elements.hit_interactive_text(tree, act, point);
                    var url: u8[>..] = [];
                    if kchat_ui::note_link(st.update_release.notes[..], tag, url) && !window_frame::open_url(url[..]) {
                        chat_state::notify_toast(st, theme::tr(st.zh, "Could not open link", "无法打开链接"));
                        changed = true;
                    }
                    continue;
                }
                if !smoke && act >= kchat_ui::ACT_OPEN_LINK_BASE && act < kchat_ui::ACT_OPEN_LINK_BASE + st.messages.len {
                    let idx = act - kchat_ui::ACT_OPEN_LINK_BASE;
                    var us: i64 = 0; var ue: i64 = 0;
                    if kchat_ui::first_url_span(st.messages[idx].text[..], us, ue) {
                        if !window_frame::open_url(st.messages[idx].text[us..ue]) {
                            chat_state::notify_toast(st, theme::tr(st.zh, "Could not open link", "无法打开链接"));
                        }
                        changed = true;
                    }
                    continue;
                }
                if !smoke && act == kchat_ui::ACT_RETRY_SCREEN && st.modal == chat_state::MODAL_SCREEN_PERM {
                    let first = !st.screen_access_requested;
                    st.screen_access_requested = true;
                    if !first || screen_cap::request_screen_access() {
                        kchat_ui::close_picker(st, active_field);
                        trigger_screenshot = true;
                    }
                    changed = true;
                    continue;
                }
                if !smoke && act == kchat_ui::ACT_COPY_WHISPER_INSTALL {
                    let copied = gfx::set_clipboard("brew install whisper.cpp");
                    chat_state::notify_toast(st, if copied { theme::tr(st.zh, "Run in Terminal, then recheck", "已复制，请在终端执行后重新检测") }
                        else { theme::tr(st.zh, "Copy failed", "复制失败") });
                    changed = true;
                    continue;
                }
                if !smoke && act == kchat_ui::ACT_WHISPER_HELP {
                    if !window_frame::open_url("https://github.com/ggml-org/whisper.cpp#quick-start") {
                        chat_state::notify_toast(st, theme::tr(st.zh, "Cannot open installation guide", "无法打开安装指南"));
                        changed = true;
                    }
                    continue;
                }
                if !smoke && act == kchat_ui::ACT_REFRESH_MODELS {
                    voice_refresh_models(st);
                    chat_state::notify_toast(st, if st.voice_cli_ready { theme::tr(st.zh, "whisper-cli detected", "已检测到 whisper-cli") }
                        else { theme::tr(st.zh, "Set KCHAT_WHISPER_CLI to the executable path", "未找到引擎，请设置 KCHAT_WHISPER_CLI 可执行文件路径") });
                    changed = true;
                    continue;
                }
                if !smoke && act == kchat_ui::ACT_OPEN_SCREEN_PERM {
                    if st.modal == chat_state::MODAL_VOICE_SETUP {
                        kchat_ui::close_picker(st, active_field);
                        st.nav = chat_state::NAV_SETTINGS;
                        st.settings_page = if st.voice_engine == voice::ENGINE_ZHIPU { 6 } else { 7 };
                        st.settings_scroll_voice = st.settings_page == 7;
                        changed = true;
                        continue;
                    }
                    let opened = if st.modal == chat_state::MODAL_MIC_PERM { window_frame::open_privacy_settings("Privacy_Microphone") }
                        else if st.modal == chat_state::MODAL_SPEECH_PERM { window_frame::open_privacy_settings("Privacy_SpeechRecognition") }
                        else { window_frame::open_screen_capture_settings() };
                    kchat_ui::close_picker(st, active_field);
                    if !opened {
                        chat_state::notify_toast(st, theme::tr(st.zh, "Open Privacy & Security in System Settings", "请手动打开「系统设置 → 隐私与安全性」"));
                    }
                    changed = true;
                    continue;
                }
                if !smoke && act == kchat_ui::ACT_PHOTO_COPY && st.modal == chat_state::MODAL_ATTACHMENT && st.attachment_image {
                    let ok_cp = copy_preview_image(st, preview_src_rgba[..], preview_src_w, preview_src_h);
                    chat_state::notify_toast(st, if ok_cp { theme::tr(st.zh, "Image copied", "已复制图片") } else { theme::tr(st.zh, "Copy failed", "复制失败") });
                    changed = true;
                    continue;
                }
                if !smoke && act == kchat_ui::ACT_PROFILE_POP_COPY_ID && st.profile_pop_uid.len > 0 {
                    let ok = gfx::set_clipboard(st.profile_pop_uid[..]);
                    chat_state::notify_toast(st, if ok { theme::tr(st.zh, "ID copied", "已复制 ID") } else { theme::tr(st.zh, "Copy failed", "复制失败") });
                    changed = true;
                    continue;
                }
                if act >= kchat_ui::ACT_SENDER_PROFILE && act < kchat_ui::ACT_SENDER_PROFILE + st.messages.len {
                    st.profile_pop_x = click_x;
                    st.profile_pop_y = click_y;
                }
                if act >= kchat_ui::ACT_MENU_BASE && act < kchat_ui::ACT_MENU_BASE + st.messages.len {
                    st.menu_x = click_x;
                    st.menu_y = click_y;
                }
                if act == kchat_ui::ACT_FIELD_BASE + kchat_ui::FLD_COMPOSER && click_y >= 0 {
                    composer::hit(st, elements, tree, (click_x + kchat_ui::RAIL_W) * ui_dpi, click_y * ui_dpi, gfx::key_down("Left Shift") || gfx::key_down("Right Shift"));
                }
                if act == kchat_ui::ACT_SEND_MSG || act == kchat_ui::ACT_FILE_CONFIRM { sent = true; }
                if st.modal == chat_state::MODAL_ATTACHMENT &&
                   (act == kchat_ui::ACT_ATTACH || act == kchat_ui::ACT_PORTRAIT || act == kchat_ui::ACT_GRP_AVATAR ||
                    act == kchat_ui::ACT_FILE_BACK || (act >= kchat_ui::ACT_LOCAL_FILE && act < kchat_ui::ACT_LOCAL_FILE + st.file_entries.len)) {
                       motion::cancel_scroll(28013);
                       let _ = kgpui::scroll_handle(28013).scroll_to_top(tree);
                   }
                if act >= kchat_ui::ACT_FACE_TAB && act <= kchat_ui::ACT_FACE_TAB + 3 {
                    motion::cancel_scroll(24010 + st.face_tab);
                    let _ = kgpui::scroll_handle(24010 + st.face_tab).scroll_to_top(tree);
                }
                if kchat_ui::handle_action(st, wsc, active_field, act) {
                    changed = true;
                }
            }
            // Clear generic button focus so Space/Return while typing never re-triggers clicked buttons
            host.state.focus = 0;
        } else if !smoke && left_click_down && !suppress_drag_click && !right_click && !st.resizing_sidebar && !st.resizing_composer {
            if active_field != kchat_ui::FLD_NONE && active_field != kchat_ui::FLD_COMPOSER {
                active_field = kchat_ui::FLD_NONE;
                changed = true;
            }
        }
        if !smoke && dbl_action > 0 {
            if kchat_ui::handle_action(st, wsc, active_field, dbl_action) { changed = true; }
        }

        // Resolve all row-indexed actions against the tree the user clicked before
        // receiving events that can reorder it. Keep polling even on busy frames.
        let before_pump = st.messages.len;
        let was_loading = st.history_busy;
        let was_finding = st.finding;
        if !right_click && chat_state::pump_ws(st, wsc, 0) {
            // A live append shifts every bubble in a reverse list. Preserve the
            // visible row while reading earlier messages. Prepending history
            // changes row IDs and already preserves the bottom-relative offset.
            if st.reading_older && !was_loading && !st.finding && !st.jump_pending &&
               old_nav == chat_state::NAV_CHATS && st.nav == old_nav && old_type == st.active_ch_type &&
               old_target[..] == st.active_target[..] && st.messages.len > before_pump {
                let messages = kgpui::scroll_handle(230);
                motion::cancel_scroll(230);
                let anchor = messages.scroll_anchor(tree);
                let _ = messages.restore_scroll(tree, anchor);
            }
            if st.media_only { host.dirty = true; } else { changed = true; }
        }
        if !host.dirty && ((media.retry_at > 0 && ws_client::mono_ms() >= media.retry_at) ||
            (st.media_requests.len > 0 && media_queue::needs_paint(st.media_requests[..], ws_client::mono_ms()))) {
            host.dirty = true;
        }

        if was_finding && !st.finding && st.jump_pending { active_field = kchat_ui::FLD_COMPOSER; }

        if !smoke && !demo && gateway_migrated {
            if st.session.active && (!last_sess_active || st.session.authorization[..] != last_sess_tok[..] ||
                st.session.nickname[..] != last_sess_nick[..] || st.session.avatar[..] != last_sess_avatar[..]) {
                var cur_sess = preferences::SavedSession { .. };
                chat_state::export_session(st, cur_sess);
                let _ = preferences::save_session(prefs_dir[..], cur_sess);
                last_sess_active = true;
                last_sess_tok = st.session.authorization;
                last_sess_nick = st.session.nickname;
                last_sess_avatar = st.session.avatar;
            } else if !st.session.active && last_sess_active {
                let _ = preferences::clear_session(prefs_dir[..]);
                last_sess_active = false;
                last_sess_tok.clear();
                last_sess_nick.clear();
                last_sess_avatar.clear();
            }
        }
        if !smoke && !demo && gateway_migrated && changed {
            let cur_prefs = make_prefs(st);
            if prefs_changed(cur_prefs, last_saved_prefs) {
                last_saved_prefs = cur_prefs;
                if !preferences::save(prefs_dir[..], cur_prefs) {
                    chat_state::notify_toast(st, theme::tr(st.zh, "Could not save preferences", "无法保存偏好设置"));
                    changed = true;
                }
            }
        }
        if !smoke && !demo && old_target[..] == st.active_target[..] && old_type == st.active_ch_type && st.in_composer.len != old_draft {
            st.drafts_dirty = true;
        }
        if !smoke && !demo {
            queue_drafts(st, drafts);
            if !draft_writer::poll(drafts) {
                chat_state::notify_toast(st, theme::tr(st.zh, "Could not save drafts", "草稿保存失败"));
                changed = true;
            }
        }
        if !smoke && !demo && gateway_migrated && st.outbox_dirty {
            st.outbox_dirty = false;
            var sob = preferences::SavedOutbox { .. };
            for item in st.outbox { sob.items.push(item); }
            let _ = preferences::save_outbox(prefs_dir[..], sob);
        }
        if !smoke && file_drop.view != 0 && st.session.active && st.modal == chat_state::MODAL_NONE &&
           ((st.nav == chat_state::NAV_CHATS && st.has_active_conv) || st.nav == chat_state::NAV_KCODE) {
            var dropped = kgpui::FileDrops { .. };
            if macos::drain(file_drop, dropped) > 0 {
                for ei in dropped.events.len {
                    if dropped.events[ei].phase == kgpui::FileDropPhase.Submit {
                        var clip_drop = kgpui::ClipboardItem { .. };
                        if dropped.take_drop(ei, drop_targets[..], clip_drop) > 0 && clip_drop.entries.len > 0 {
                            for pe in clip_drop.entries {
                                if pe.end <= pe.start || pe.end > clip_drop.bytes.len { continue; }
                                changed = true;
                                if st.nav == chat_state::NAV_KCODE {
                                    if kcode_workbench::add_attachment(kcode_workbench::g_wb, clip_drop.bytes[pe.start..pe.end], 0) {
                                        chat_state::notify_toast(st, theme::tr(st.zh, "File attached to Work prompt", "已添加文件到工作区附件"));
                                    }
                                } else if !stage_composer_path(st, active_field, clip_drop.bytes[pe.start..pe.end]) &&
                                          chat_state::draft_attachment_count(st) >= 9 { break; }
                            }
                        }
                    }
                }
            }
        }
        if !smoke && hidden_in_bg {
            host.active = false;
            host.dirty = false;
            continue;
        }
        if !smoke {
            if st.sound_preview_pending {
                st.sound_preview_pending = false;
                window_frame::play_sound(st.notify_sound_name[..]);
            }
            if st.notify_event_pending {
                st.notify_event_pending = false;
                st.notify_event_bounce = false;
                let force_os = st.notify_event_force_os;
                st.notify_event_force_os = false;
                if st.notify_sound && !st.notify_dnd && !force_os {
                    window_frame::play_sound(st.notify_sound_name[..]);
                }
                let vis = macos::window_visibility(native_window);
                let is_bg = !st.window_focused || vis.minimized || vis.occluded;
                if (is_bg && !st.notify_dnd) || force_os {
                    dispatch_os_notification(st, media, faces[..]);
                }
            }
            if st.theme_mode == 0 {
                let tnow = ws_client::now_ms();
                if tnow - last_sys_theme_ms >= 1500 {
                    last_sys_theme_ms = tnow;
                    let sys_dark = window_frame::system_is_dark();
                    if sys_dark != st.dark {
                        st.dark = sys_dark;
                        changed = true;
                    }
                }
            }
        }
        if !smoke && !demo && st.health_check_pending {
            st.health_check_pending = false;
            let _ = async_net::request_health(net_worker, chat_state::gateway_health_url(st));
        }
        if !smoke && !demo && st.auth_start_pending {
            st.auth_start_pending = false;
            let wallet_dir = preferences::directory();
            let sent = async_net::request_auth_start(net_worker, trim(st.in_server[..]), trim(st.in_org[..]),
                if st.device_form { "desktop" } else { "" }, st.in_password[..], st.device_setup, wallet_dir[..]);
            chat_state::clear_wallet_input(st);
            if !sent { st.wallet_pending = false; chat_state::set256(st.auth_error, theme::tr(st.zh, "Please retry.", "请稍后重试。")); }
        }
        if !smoke && !demo && st.activity_enabled && st.nav == chat_state::NAV_ACTIVITY &&
           !st.activity_loading && st.activity_next_refresh_ms > 0 && ws_client::now_ms() >= st.activity_next_refresh_ms {
            st.activity_refresh_requested = true;
        }
        if !smoke && !demo && st.activity_refresh_requested && !st.activity_loading && st.activity_enabled {
            st.activity_refresh_requested = false;
            let force_sync = st.activity_force_sync;
            st.activity_force_sync = false;
            // Keep the last successful feed visible while the next request is
            // in flight. Responses are staged and swapped in atomically below.
            st.activity_pending_items.clear();
            st.activity_error.clear();
            st.activity_pending_count = 0;
            st.activity_request_floor = net_worker.activity_seq + 1;
            chat_state::activity_copy_defaults(st);
            if st.session.active && st.session.authorization.len > 0 {
                if async_net::request_radar_feed(net_worker, st.session.server_url[..], st.session.app_key[..],
                                                 st.session.authorization[..], st.session.user_id[..], force_sync) {
                    st.activity_pending_count = 1;
                }
            } else {
                if st.activity_show_github &&
                   async_net::request_activity_feed(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..], st.activity_github_feed_url[..], "GitHub") {
                    st.activity_pending_count += 1;
                }
                if st.activity_show_hn &&
                   async_net::request_activity_feed(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..], activity::DEFAULT_HN_FEED_URL, "HackerNews") {
                    st.activity_pending_count += 1;
                }
                if st.activity_show_x && st.activity_x_feed_url.len > 0 &&
                   async_net::request_activity_feed(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..], st.activity_x_feed_url[..], "X") {
                    st.activity_pending_count += 1;
                }
            }
            if st.activity_pending_count > 0 { st.activity_loading = true; }
            else {
                st.activity_last_refresh_ms = ws_client::now_ms();
                st.activity_next_refresh_ms = st.activity_last_refresh_ms + (st.activity_refresh_minutes as i64) * 60000;
                st.activity_error = theme::tr(st.zh, "No feed source is configured.", "尚未配置订阅信息源。");
            }
            changed = true;
        }
        if !smoke && !demo && st.session.active {
            if st.radar_prefs_pull_pending {
                st.radar_prefs_pull_pending = false;
                let _ = async_net::request_radar_prefs_get(net_worker, st.session.server_url[..], st.session.app_key[..],
                                                           st.session.authorization[..], st.session.user_id[..]);
            }
            if st.radar_prefs_save_pending {
                st.radar_prefs_save_pending = false;
                var muted: u8[>..] = [];
                chat_state::build_radar_muted_sources(st, muted);
                let _ = async_net::request_radar_prefs_set(net_worker, st.session.server_url[..], st.session.app_key[..],
                                                           st.session.authorization[..], st.session.user_id[..],
                                                           st.radar_topics[..], muted[..], st.radar_min_score,
                                                           if st.zh { "zh" } else { "en" }, st.activity_x_feed_url[..]);
            }
            if st.radar_read_pending_key.len > 0 {
                let rkey = st.radar_read_pending_key;
                st.radar_read_pending_key.clear();
                let _ = async_net::request_radar_read(net_worker, st.session.server_url[..], st.session.app_key[..],
                                                      st.session.authorization[..], st.session.user_id[..], rkey[..]);
            }
            if st.radar_bmk_pending_key.len > 0 {
                let bkey = st.radar_bmk_pending_key;
                let bval = st.radar_bmk_pending_val;
                st.radar_bmk_pending_key.clear();
                let _ = async_net::request_radar_bookmark(net_worker, st.session.server_url[..], st.session.app_key[..],
                                                          st.session.authorization[..], st.session.user_id[..], bkey[..], bval);
            }
            if st.settings_sync_dirty {
                st.settings_sync_dirty = false;
                var spay: u8[>..] = [];
                chat_state::build_settings_payload(st, spay);
                let _ = async_net::request_sync_settings(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..], spay[..]);
            }
            if st.async_group_sync_target.len > 0 {
                let gtid = st.async_group_sync_target;
                if async_net::request_group_sync(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..], gtid[..]) { st.async_group_sync_target.clear(); }
            }
            if st.async_blocked_pending {
                st.async_blocked_pending = false;
                let _ = async_net::request_blocked(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..]);
            }
            if st.async_sessions_pending {
                st.async_sessions_pending = false;
                let _ = async_net::request_sessions(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..]);
            }
            if st.async_contacts_pending {
                if async_net::request_contacts(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..]) {
                    st.async_contacts_pending = false;
                }
            }
            if st.async_groups_pending {
                if async_net::request_groups(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..]) { st.async_groups_pending = false; }
            }
            if st.async_settings_pull_pending {
                st.async_settings_pull_pending = false;
                let _ = async_net::request_settings_pull(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..]);
            }
            if st.async_search_kw.len > 0 {
                let skw = st.async_search_kw;
                st.async_search_kw.clear();
                let _ = async_net::request_search_users(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..], skw[..]);
            }
            if st.async_att_dl_pending {
                st.async_att_dl_pending = false;
                if att_cache_get(att_cache, st.async_att_dl_mid[..], st.attachment_bytes) {
                    st.attachment_loading = false;
                    chat_state::remember_attachment(st);
                    st.attachment_revision += 1;
                    if kchat_ui::open_downloaded_media(st, active_field) { changed = true; }
                    changed = true;
                } else if !async_net::request_att_download(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..],
                    st.async_att_dl_mid[..], st.async_att_dl_name[..], st.async_att_dl_size, st.async_att_dl_image) {
                    st.attachment_loading = false;
                    chat_state::set128(st.err_modal, theme::tr(st.zh, "Attachment unavailable", "附件已失效或无法下载"));
                    changed = true;
                }
            }
            if st.async_att_portrait_pending {
                st.async_att_portrait_pending = false;
                if !async_net::request_att_portrait(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..],
                    st.active_target[..], st.session.nickname[..], st.choosing_group_avatar, st.attachment_thumb[..]) {
                    st.attachment_sending = false;
                    chat_state::set128(st.err_modal, theme::tr(st.zh, "Choose a PNG or JPEG and check your connection", "请选择 PNG 或 JPEG 图片并检查连接"));
                    changed = true;
                }
            }
        }
        if !smoke {
            let unow = ws_client::mono_ms();
            let auto_due = auto_upd_enabled && (
                !st.update_auto_checked ||
                (st.update_next_auto_ms > 0 && unow >= st.update_next_auto_ms &&
                 st.update_state != chat_state::UPD_DOWNLOADING &&
                 st.update_state != chat_state::UPD_READY_RESTART)
            );
            if st.update_check_pending || auto_due {
                var feed_url: u8[>..] = [];
                var env_u:    u8[>..] = [];
                if env("KCHAT_UPDATE_URL", env_u) && trim(env_u[..]).len > 0 {
                    feed_url.append(trim(env_u[..]));
                } else {
                    let srv_base = if st.session.active && st.session.server_url.len > 0 { st.session.server_url[..] }
                        else if trim(st.in_server[..]).len > 0 { trim(st.in_server[..]) }
                        else { chat_state::DEFAULT_SERVER_URL };
                    updater::normalize_feed_url(srv_base, feed_url);
                }
                if st.update_check_pending {
                    st.update_check_pending = false;
                    st.update_auto_checked = true;
                    st.update_next_auto_ms = unow + AUTO_UPDATE_INTERVAL_MS;
                    let _ = async_net::request_update_check(net_worker, feed_url[..]);
                } else if !net_worker.update_inflight {
                    st.update_auto_checked = true;
                    st.update_next_auto_ms = unow + AUTO_UPDATE_INTERVAL_MS;
                    let _ = async_net::request_update_check(net_worker, feed_url[..]);
                }
            }
        }
        if !smoke && st.update_apply_pending {
            st.update_apply_pending = false;
            let _ = async_net::request_update_apply(net_worker, st.update_release);
        }
        if !smoke && st.update_restart_pending {
            st.update_restart_pending = false;
            if updater::relaunch_installed(st.update_installed_path[..], st.update_installed_is_app) {
                break;
            }
            chat_state::notify_toast(st, theme::tr(st.zh, "Update installed; please reopen KChat.", "更新已安装，请手动重新打开 KChat。"));
            changed = true;
        }
        if !smoke && !st.session.active && st.wallet_launch_pending {
            st.wallet_launch_pending = false;
            if !window_frame::open_url(st.wallet_connect_url[..]) {
                chat_state::set256(st.auth_error, theme::tr(st.zh, "Could not open browser automatically. Click Copy link and open it in a KChat Wallet browser.", "未能自动打开浏览器，请点击「复制链接」在装有 KChat Wallet 的浏览器打开。"));
            }
            changed = true;
        }
        if !smoke && st.pending_copy_text.len > 0 {
            let copied = gfx::set_clipboard(st.pending_copy_text[..]);
            st.pending_copy_text.clear();
            chat_state::notify_toast(st, if copied { theme::tr(st.zh, "Copied", "已复制") } else { theme::tr(st.zh, "Copy failed", "复制失败") });
            changed = true;
        }
        if !smoke && !st.session.active && st.wallet_pending && !st.demo && st.wallet_challenge_id.len > 0 {
            let mnow = ws_client::mono_ms();
            if mnow >= st.wallet_next_poll && !net_worker.poll_inflight {
                st.wallet_next_poll = mnow + 900;
                let _ = async_net::request_wallet_poll(net_worker, trim(st.in_server[..]), st.wallet_app_key[..], st.wallet_challenge_id[..], st.wallet_poll_secret[..], st.device_id[..]);
            }
        }
        if !smoke {
            var uresp = async_net::UpdateResp { .. };
            while async_net::poll_update(net_worker, uresp) {
                if uresp.kind == async_net::RESP_UPDATE_CHECK && uresp.seq == net_worker.update_seq {
                    let unow2 = ws_client::mono_ms();
                    if uresp.ok {
                        let prev_ver = st.update_release.latest_version;
                        st.update_release = uresp.release;
                        st.update_next_auto_ms = unow2 + AUTO_UPDATE_INTERVAL_MS;
                        if uresp.release.has_update {
                            if prev_ver[..] != uresp.release.latest_version[..] {
                                st.update_banner_dismissed = false;
                            }
                            st.update_state = chat_state::UPD_AVAILABLE;
                            chat_state::set256(st.update_status_msg, str(theme::tr(st.zh, "New version v", "发现新版本 v"), uresp.release.latest_version[..], theme::tr(st.zh, " ready to install", " 可立即更新")));
                        } else {
                            st.update_state = chat_state::UPD_UP_TO_DATE;
                            chat_state::set256(st.update_status_msg, str(theme::tr(st.zh, "Up to date (latest v", "已是最新版本（最新 v"), uresp.release.latest_version[..], ")"));
                        }
                    } else {
                        // Retry silent background checks in 60s if server/network was temporarily offline
                        st.update_next_auto_ms = unow2 + AUTO_UPDATE_RETRY_MS;
                        if st.update_state == chat_state::UPD_CHECKING {
                            st.update_state = chat_state::UPD_ERROR;
                            chat_state::set256(st.update_status_msg, if uresp.err.len > 0 { uresp.err[..] } else { theme::tr(st.zh, "Update check failed", "检查更新失败") });
                        }
                    }
                    changed = true;
                } else if uresp.kind == async_net::RESP_UPDATE_PROGRESS && uresp.seq == net_worker.update_seq {
                    st.update_progress_pct = uresp.progress_pct;
                    st.update_downloaded_bytes = uresp.downloaded_bytes;
                    if uresp.total_bytes > 0 { st.update_total_bytes = uresp.total_bytes; }
                    st.update_speed_bps = uresp.speed_bps;
                    if uresp.progress_stage == async_net::UPD_STAGE_PREPARE {
                        chat_state::set256(st.update_status_msg, theme::tr(st.zh, "Fetching SHA256SUMS manifest…", "正在获取 SHA256SUMS 校验清单…"));
                    } else if uresp.progress_stage == async_net::UPD_STAGE_DOWNLOAD {
                        chat_state::set256(st.update_status_msg, str(theme::tr(st.zh, "Downloading KChat v", "正在下载 KChat v"), st.update_release.latest_version[..], "…"));
                    } else if uresp.progress_stage == async_net::UPD_STAGE_VERIFY_INSTALL {
                        chat_state::set256(st.update_status_msg, theme::tr(st.zh, "SHA-256 verified · Checking codesign & replacing…", "SHA-256 校验通过 · 正在验证签名并原子替换…"));
                    }
                    changed = true;
                } else if uresp.kind == async_net::RESP_UPDATE_APPLY && uresp.seq == net_worker.update_seq {
                    if uresp.ok && uresp.update_apply.ok {
                        st.update_state = chat_state::UPD_READY_RESTART;
                        st.update_progress_pct = 100;
                        st.update_popover_open = true;
                        chat_state::set512(st.update_installed_path, uresp.update_apply.installed_path[..]);
                        st.update_installed_is_app = uresp.update_apply.is_app_bundle;
                        chat_state::set256(st.update_status_msg, str(theme::tr(st.zh, "Replaced with v", "已校验并替换更新至 v"), uresp.update_apply.new_version[..], theme::tr(st.zh, " · Restart to apply", " · 请重启生效")));
                        chat_state::notify_toast(st, st.update_status_msg[..]);
                    } else {
                        st.update_state = chat_state::UPD_ERROR;
                        st.update_progress_pct = 0;
                        st.update_popover_open = true;
                        chat_state::set256(st.update_status_msg, if uresp.err.len > 0 { uresp.err[..] } else { theme::tr(st.zh, "Update failed (rolled back)", "更新失败（已自动回滚）") });
                        chat_state::notify_toast(st, st.update_status_msg[..]);
                    }
                    changed = true;
                }
            }
            var nresp = async_net::NetResp { .. };
            // Bound large address-book imports per frame so input and WS keep progressing.
            var processed: i64 = 0;
            while processed < 192 && async_net::poll(net_worker, nresp) {
                processed += 1;
                if nresp.kind == async_net::RESP_HEALTH && nresp.seq == net_worker.health_seq &&
                   nresp.server_url[..] == chat_state::gateway_health_url(st) {
                    chat_state::apply_health_result(st, nresp.ok);
                    changed = true;
                } else if nresp.kind == async_net::RESP_AUTH_START && nresp.seq == net_worker.auth_seq {
                    chat_state::apply_device_result(st, nresp.ok, nresp.arg1[..], nresp.arg2[..], nresp.status[..], nresp.text[..], nresp.err[..], nresp.auth.address[..], nresp.flag_a, "desktop");
                    changed = true;
                } else if nresp.kind == async_net::RESP_WALLET_POLL && nresp.seq == net_worker.auth_seq {
                    if chat_state::apply_wallet_poll_result(st, wsc, nresp.ok, nresp.status[..], nresp.auth, nresp.arg2[..]) {
                        if st.session.active { active_field = kchat_ui::FLD_COMPOSER; }
                        changed = true;
                    }
                } else if nresp.kind == async_net::RESP_GROUP_NOTICE && nresp.seq == net_worker.group_seq {
                    if st.session.active && st.active_ch_type == 2 && st.active_target[..] == nresp.arg1[..] {
                        if nresp.ok {
                            st.group_role = nresp.int_a;
                            st.group_silent = nresp.flag_a;
                            let was_unedited = st.in_announcement[..] == st.group_announce[..];
                            chat_state::set512(st.group_announce, nresp.text[..]);
                            if was_unedited { chat_state::set512(st.in_announcement, nresp.text[..]); }
                            changed = true;
                        }
                    }
                } else if nresp.kind == async_net::RESP_GROUP_MEMBER && nresp.seq == net_worker.group_seq {
                    if nresp.seq != staged_members_seq {
                        staged_members.clear();
                        staged_members_seq = nresp.seq;
                    }
                    if !nresp.done {
                        staged_members.push(nresp.user);
                    } else if nresp.ok && st.session.active && st.active_ch_type == 2 && st.active_target[..] == nresp.arg1[..] {
                        st.group_members.clear();
                        st.group_members.append(staged_members[..]);
                        chat_state::apply_friend_remarks_to_group(st);
                        chat_state::sync_group_faces(st);
                        changed = true;
                    }
                } else if nresp.kind == async_net::RESP_BLOCKED_ITEM && nresp.seq == net_worker.blocked_seq {
                    if nresp.seq != staged_blocked_seq {
                        staged_blocked.clear();
                        staged_blocked_seq = nresp.seq;
                    }
                    if !nresp.done {
                        staged_blocked.push(nresp.user);
                    } else if nresp.ok && st.session.active {
                        st.blocked_users.clear();
                        st.blocked_users.append(staged_blocked[..]);
                        changed = true;
                    }
                } else if nresp.kind == async_net::RESP_SESSION_ITEM && nresp.seq == net_worker.sessions_seq {
                    if nresp.seq != staged_sessions_seq {
                        staged_sessions.clear();
                        staged_sessions_seq = nresp.seq;
                    }
                    if !nresp.done {
                        staged_sessions.push(nresp.session);
                    } else if nresp.ok && st.session.active {
                        st.sessions.clear();
                        st.sessions.append(staged_sessions[..]);
                        changed = true;
                    }
                } else if (nresp.kind == async_net::RESP_FRIEND_ITEM || nresp.kind == async_net::RESP_REQUEST_ITEM ||
                           nresp.kind == async_net::RESP_ONLINE_ITEM || nresp.kind == async_net::RESP_CONTACTS_DONE) &&
                          nresp.seq == net_worker.contacts_seq {
                    if nresp.seq != staged_contacts_seq {
                        staged_friends.clear();
                        staged_requests.clear();
                        staged_contacts_seq = nresp.seq;
                    }
                    if nresp.kind == async_net::RESP_FRIEND_ITEM {
                        staged_friends.push(nresp.user);
                    } else if nresp.kind == async_net::RESP_REQUEST_ITEM {
                        staged_requests.push(nresp.user);
                    } else if nresp.kind == async_net::RESP_ONLINE_ITEM {
                        chat_state::set_user_online(st, nresp.arg1[..], nresp.flag_a);
                    } else if nresp.kind == async_net::RESP_CONTACTS_DONE && st.session.active {
                        if nresp.ok {
                            let prev_in = chat_state::incoming_count(st);
                            chat_state::apply_contacts_lists(st, staged_friends[..], staged_requests[..]);
                            let cur_in = chat_state::incoming_count(st);
                            if cur_in == 0 && st.notify_channel == 3 {
                                chat_state::dismiss_notification_banner(st);
                            } else if contacts_synced_once && cur_in > prev_in && !st.notify_dnd {
                                chat_state::queue_notification(st,
                                    theme::tr(st.zh, "New Friend Request", "新的朋友申请"),
                                    "",
                                    theme::tr(st.zh, "You have a new friend request", "收到一条新的好友申请"),
                                    "", 3, false);
                            }
                            contacts_synced_once = true;
                            changed = true;
                        }
                    }
                } else if (nresp.kind == async_net::RESP_GROUP_ITEM || nresp.kind == async_net::RESP_GROUPS_DONE) &&
                          nresp.seq == net_worker.groups_seq {
                    if nresp.seq != staged_groups_seq {
                        staged_groups.clear();
                        staged_groups_seq = nresp.seq;
                    }
                    if nresp.kind == async_net::RESP_GROUP_ITEM {
                        staged_groups.push(nresp.group);
                    } else if nresp.ok && st.session.active {
                        chat_state::apply_group_directory(st, staged_groups[..]);
                        changed = true;
                    }
                } else if nresp.kind == async_net::RESP_ACTIVITY_ITEM &&
                          nresp.seq >= st.activity_request_floor && st.activity_loading {
                    if st.activity_pending_items.len < 48 {
                        st.activity_pending_items.push(activity::make_item(
                            nresp.arg1[..], nresp.arg2[..], nresp.text[..], nresp.server_url[..], nresp.status[..],
                            nresp.user.nickname[..], nresp.user.user_id[..], nresp.user.account[..], nresp.user.avatar[..], nresp.int_a,
                            nresp.item_key[..], nresp.source_name[..], nresp.profile[..], nresp.int_b, nresp.flag_a, nresp.flag_b,
                        ));
                    }
                    changed = true;
                } else if nresp.kind == async_net::RESP_ACTIVITY_DONE &&
                          nresp.seq >= st.activity_request_floor && st.activity_loading {
                    if !nresp.ok && st.activity_error.len == 0 { chat_state::set256(st.activity_error, nresp.err[..]); }
                    if nresp.flag_a {
                        st.activity_server_backed = true;
                        st.activity_avg_score = nresp.int_b;
                        chat_state::set256(st.activity_top_title, nresp.arg2[..]);
                    }
                    if st.activity_pending_count > 0 { st.activity_pending_count -= 1; }
                    if st.activity_pending_count == 0 {
                        if st.activity_pending_items.len > 0 {
                            if nresp.flag_a {
                                st.activity_items.clear();
                                for pit in st.activity_pending_items { st.activity_items.push(pit); }
                            } else {
                                activity::interleave_by_source(st.activity_pending_items[..], st.activity_items);
                            }
                        }
                        st.activity_pending_items.clear();
                        st.activity_loading = false;
                        st.activity_last_refresh_ms = if nresp.num_a > 0 { nresp.num_a } else { ws_client::now_ms() };
                        st.activity_next_refresh_ms = ws_client::now_ms() + (st.activity_refresh_minutes as i64) * 60000;
                    }
                    changed = true;
                } else if nresp.kind == async_net::RESP_RADAR_PREFS && st.session.active {
                    if nresp.ok {
                        chat_state::apply_radar_prefs_from_server(st, nresp.text[..], nresp.arg2[..], nresp.int_a);
                        changed = true;
                    }
                } else if nresp.kind == async_net::RESP_SETTINGS_PULL && st.session.active {
                    if nresp.ok {
                        chat_state::apply_settings_pull_raw(st, nresp.text[..]);
                        changed = true;
                    }
                } else if (nresp.kind == async_net::RESP_SEARCH_ITEM || nresp.kind == async_net::RESP_SEARCH_DONE) &&
                          nresp.seq == net_worker.search_seq {
                    if nresp.seq != staged_search_seq {
                        staged_search.clear();
                        staged_search_seq = nresp.seq;
                    }
                    if nresp.kind == async_net::RESP_SEARCH_ITEM {
                        staged_search.push(nresp.user);
                    } else if st.session.active {
                        if nresp.ok {
                            st.search_results.clear();
                            st.search_results.append(staged_search[..]);
                        } else {
                            st.searched_users = false;
                            if nresp.err.len > 0 { chat_state::notify_toast(st, nresp.err[..]); }
                        }
                        changed = true;
                    }
                }
            }
            if pump_attachments(st, wsc, net_worker, att_cache, active_field) { changed = true; }
            // Queue webpage OpenGraph link previews for visible text messages in the active conversation.
            if !demo && st.session.active && st.nav == chat_state::NAV_CHATS && st.has_active_conv {
                var scanned: i64 = 0;
                var mi = st.messages.len - 1;
                while mi >= 0 && scanned < 40 {
                    let msg = st.messages[mi];
                    mi -= 1;
                    if !chat_state::in_current_chat(st, msg) { continue; }
                    scanned += 1;
                    if msg.msg_type[..] != message::MSG_TEXT || msg.is_recalled { continue; }
                    if find(msg.text[..], "http") < 0 { continue; }
                    var us: i64 = 0; var ue: i64 = 0;
                    if kchat_ui::first_url_span(msg.text[..], us, ue) {
                        let u = msg.text[us..ue];
                        if chat_state::find_link_preview(st, u) < 0 && link_preview::is_previewable_url(u) {
                            if async_net::request_link_preview(net_worker, u) {
                                var stub = link_preview::Preview { status: link_preview::STATUS_LOADING, .. };
                                link_preview::cpy512(stub.url, u);
                                var dom: u8[>..] = [];
                                if link_preview::extract_domain(u, dom) {
                                    link_preview::cpy128(stub.domain, dom[..]);
                                    link_preview::cpy64(stub.site_name, dom[..]);
                                }
                                chat_state::upsert_link_preview(st, stub);
                                changed = true;
                            }
                        }
                    }
                }
            }
            var lpresp = async_net::LinkResp { .. };
            while async_net::poll_link_preview(net_worker, lpresp) {
                var lp = lpresp.preview;
                if lp.image_path.len > 0 {
                    var img_raw: u8[>..] = [];
                    let ok_read = read_file(lp.image_path[..], img_raw) && img_raw.len > 0;
                    let _ = os::delete_file(lp.image_path[..]);
                    var thumb_ok = false;
                    if ok_read {
                        var dec_rgba: u8[>..<] = [];
                        let dw, dh, dec_ok = media_io::decode_image_fast(dec_rgba, img_raw[..], 256);
                        if dec_ok && dw > 0 && dh > 0 {
                            var sq_rgba: u8[>..<] = [];
                            let side = crop_square_rounded(dec_rgba[..], dw, dh, sq_rgba);
                            if side > 0 {
                                thumb_ok = link_thumb_put(link_thumbs, images, lp.url[..], sq_rgba[..], side);
                            }
                        }
                    }
                    if thumb_ok {
                        link_preview::cpy256(lp.image_path, "cached");
                    } else {
                        lp.image_path.clear();
                    }
                }
                chat_state::upsert_link_preview(st, lp);
                changed = true;
            }
            if !demo && st.pending_tr_idx >= 0 {
                let tidx = st.pending_tr_idx;
                st.pending_tr_idx = -1;
                if tidx < st.messages.len {
                    let tm = st.messages[tidx];
                    let tmk = chat_state::msg_translate_key(tm);
                    let tlang = translator::detect_target_lang(tm.text[..], st.zh, st.lang);
                    if !async_net::request_translate(net_worker, tmk, tm.text[..], tlang, st.zhipu_api_key[..]) {
                        var failed = translator::Translation { target_lang: tlang, status: translator::STATUS_FAILED, .. };
                        translator::cpy128(failed.msg_key, tmk);
                        chat_state::upsert_translation(st, failed);
                        changed = true;
                    }
                }
            }
            if !demo && st.pending_activity_tr_idx >= 0 {
                let aidx = st.pending_activity_tr_idx;
                st.pending_activity_tr_idx = -1;
                if aidx < st.activity_items.len {
                    let ai = st.activity_items[aidx];
                    var amk: u8[>..] = [];
                    activity::item_translate_key(ai, aidx, amk);
                    var asrc: u8[>..] = [];
                    asrc.append(ai.title[..]);
                    var aex: u8[>..] = [];
                    if activity::distinct_summary(ai.title[..], ai.summary[..], aex) {
                        asrc.append("\n");
                        asrc.append(aex[..]);
                    }
                    let alang = translator::detect_target_lang(asrc[..], st.zh, st.lang);
                    if !async_net::request_translate(net_worker, amk[..], asrc[..], alang, st.zhipu_api_key[..]) {
                        var failed = translator::Translation { target_lang: alang, status: translator::STATUS_FAILED, .. };
                        translator::cpy128(failed.msg_key, amk[..]);
                        chat_state::upsert_translation(st, failed);
                        changed = true;
                    }
                }
            }
            var tr_resp = async_net::TranslateResp { .. };
            while async_net::poll_translate(net_worker, tr_resp) {
                let dseq = translator::parse_draft_seq(tr_resp.translation.msg_key[..]);
                if dseq >= 0 {
                    let dok = tr_resp.translation.status == translator::STATUS_READY && tr_resp.translation.translated.len > 0;
                    if chat_state::apply_draft_translation_result(st, dseq, dok, tr_resp.translation.translated[..], tr_resp.translation.err[..]) {
                        changed = true;
                    }
                } else {
                    chat_state::upsert_translation(st, tr_resp.translation);
                    changed = true;
                }
            }
            // Pre-send composer quick translation: debounced live re-translation + async worker dispatch
            if !smoke && st.session.active && st.draft_tr_open {
                let dt_now = ws_client::now_ms();
                if old_draft != st.in_composer.len || trim(st.in_composer[..]) != st.draft_tr_source[..] {
                    if chat_state::schedule_draft_retranslate(st, dt_now) { changed = true; }
                }
                if chat_state::tick_draft_translation(st, dt_now) { changed = true; }
                if st.draft_tr_pending {
                    st.draft_tr_pending = false;
                    var dkey: u8[>..] = [];
                    translator::format_draft_key(st.draft_tr_seq, dkey);
                    if !async_net::request_translate(net_worker, dkey[..], st.draft_tr_source[..], st.draft_tr_target, st.zhipu_api_key[..]) {
                        let _ = chat_state::apply_draft_translation_result(st, st.draft_tr_seq, false, "", "Translation queue busy");
                        changed = true;
                    }
                }
            }
            // Voice input controller: button/Settings requests, Hold Fn (macOS), Hold Cmd/Ctrl+D,
            // SDL3 audio meter polling, and async cloud/native macOS Speech results.
            // Resolve navigation before stop requests and ASR results. Logout
            // can reset the logical phase while a native handle is still live.
            if voice::is_active_phase(st.voice_phase) || vcap.stream != 0 || voice_io::has_speech_task() {
                let same_chat = st.active_target[..] == st.voice_target[..] && st.active_ch_type == st.voice_ch_type;
                if !voice::is_active_phase(st.voice_phase) ||
                   !chat_state::voice_destination_valid(st.session.active, st.nav, st.modal, st.finding, st.has_active_conv, same_chat) ||
                   (st.voice_hold_mode && !st.window_focused) {
                    voice_cancel_all(st, vcap);
                    voice_fn_active = false;
                    voice_key_active = false;
                    voice_fn_since = 0;
                    changed = true;
                }
            }
            if !smoke && st.session.active {
                let vnow = ws_client::now_ms();
                if st.nav == chat_state::NAV_SETTINGS && st.settings_page == 7 && !voice_devices_loaded {
                    voice_refresh_devices(st);
                    voice_refresh_models(st);
                    voice_devices_loaded = true;
                } else if st.nav != chat_state::NAV_SETTINGS {
                    voice_devices_loaded = false;
                }
                if st.voice_dl_req_idx >= 0 {
                    let dl_i = voice::clamp_model_idx(st.voice_dl_req_idx);
                    st.voice_dl_req_idx = -1;
                    var mroot: u8[>..] = [];
                    if st.voice_dl_idx < 0 && voice_client::models_root_dir(mroot) {
                        st.voice_dl_serial += 1;
                        st.voice_failed_model = -1;
                        st.voice_dl_idx = dl_i;
                        st.voice_dl_done = 0;
                        st.voice_dl_total = voice::model_size(dl_i);
                        st.voice_dl_bps = 0;
                        if !async_net::request_voice_model_download(net_worker, st.voice_dl_serial, mroot[..], dl_i) {
                            st.voice_dl_idx = -1;
                            st.voice_failed_model = dl_i;
                            chat_state::notify_toast(st, theme::tr(st.zh, "Download queue busy, try again", "下载队列繁忙，请重试"));
                        }
                        changed = true;
                    } else if st.voice_dl_idx < 0 {
                        st.voice_failed_model = dl_i;
                        chat_state::notify_toast(st, theme::tr(st.zh, "Model folder unavailable", "模型目录不可用，请检查存储权限"));
                        changed = true;
                    }
                }
                if st.voice_dl_cancel_req {
                    st.voice_dl_cancel_req = false;
                    async_net::cancel_voice_model_download(net_worker);
                    changed = true;
                }
                if st.voice_rm_req_idx >= 0 {
                    let rm_i = voice::clamp_model_idx(st.voice_rm_req_idx);
                    st.voice_rm_req_idx = -1;
                    var mroot: u8[>..] = [];
                    if voice_client::models_root_dir(mroot) && voice_client::remove_model(mroot[..], rm_i) {
                        voice_refresh_models(st);
                        chat_state::notify_toast(st, theme::tr(st.zh, "Speech model removed", "已删除语音模型"));
                        changed = true;
                    } else {
                        chat_state::notify_toast(st, theme::tr(st.zh, "Could not remove model", "无法删除模型，请检查存储权限"));
                        changed = true;
                    }
                }
                if st.voice_action_req != 0 {
                    let vreq = st.voice_action_req;
                    st.voice_action_req = 0;
                    if vreq == 1 {
                        if voice_begin_session(st, vcap, voice_asking_mic, voice_asking_speech, false, vnow) ||
                           st.modal != chat_state::MODAL_NONE || st.nav != chat_state::NAV_CHATS || st.toast_text.len > 0 { changed = true; }
                    } else if vreq == 3 {
                        if voice_finish_session(st, vcap, net_worker, vnow) { changed = true; }
                    } else if vreq == 4 {
                        voice_cancel_all(st, vcap);
                        voice_fn_active = false;
                        voice_key_active = false;
                        changed = true;
                    } else if vreq == 5 {
                        voice_refresh_devices(st);
                        changed = true;
                    }
                }
                // Authorization may outlive a held key or even the original chat.
                // A fresh gesture is required before opening the microphone.
                if voice_asking_mic || voice_asking_speech {
                    let mic = voice_asking_mic;
                    let status = if mic { voice_io::poll_mic_permission_result() } else { voice_io::poll_speech_permission_result() };
                    if status >= 0 {
                        voice_asking_mic = false;
                        voice_asking_speech = false;
                        if (mic && status == 1) || (!mic && status == 3) {
                            chat_state::notify_toast(st, theme::tr(st.zh, "Access granted. Tap the mic to start.", "已授权，点击麦克风开始语音输入"));
                        } else if st.modal == chat_state::MODAL_NONE && st.nav == chat_state::NAV_CHATS {
                            st.modal = if mic { chat_state::MODAL_MIC_PERM } else { chat_state::MODAL_SPEECH_PERM };
                        }
                        changed = true;
                    }
                }
                // WeChat-style Hold Fn key on macOS (150ms debounce to ignore Fn+F-key combos)
                if st.window_focused && st.nav == chat_state::NAV_CHATS && st.has_active_conv &&
                   st.modal == chat_state::MODAL_NONE && !st.finding && st.preedit.len == 0 {
                    let fn_now = voice_io::macos_fn_key_down();
                    let other_mod = gfx::key_down("Left GUI") || gfx::key_down("Right GUI") ||
                                    gfx::key_down("Left Ctrl") || gfx::key_down("Right Ctrl") ||
                                    gfx::key_down("Left Alt") || gfx::key_down("Right Alt");
                    if fn_now && !other_mod {
                        if voice_fn_since == 0 { voice_fn_since = vnow; }
                        if !voice_fn_consumed && !voice_fn_active && !voice::is_active_phase(st.voice_phase) && vnow - voice_fn_since >= 150 {
                            voice_fn_consumed = true;
                            active_field = kchat_ui::FLD_COMPOSER;
                            if voice_begin_session(st, vcap, voice_asking_mic, voice_asking_speech, true, vnow) {
                                voice_fn_active = true;
                                changed = true;
                            } else if st.modal != chat_state::MODAL_NONE || st.nav != chat_state::NAV_CHATS || st.toast_text.len > 0 {
                                changed = true;
                            }
                        }
                    } else {
                        voice_fn_since = 0;
                        if voice_fn_active {
                            voice_fn_active = false;
                            if !voice::should_finish_on_release(vnow - st.voice_start_ms, vcap.pcm.len) {
                                voice_cancel_all(st, vcap);
                                chat_state::notify_toast(st, theme::tr(st.zh, "Hold to talk, release to transcribe", "按住说话，松开转文字"));
                            } else {
                                let _ = voice_finish_session(st, vcap, net_worker, vnow);
                            }
                            changed = true;
                        }
                    }
                } else if voice_fn_active {
                    voice_fn_active = false;
                    voice_fn_since = 0;
                    voice_cancel_all(st, vcap);
                    changed = true;
                }
                // KCode-style Hold Cmd/Ctrl+D release detection
                if voice_key_active {
                    let mod_held = gfx::key_down("Left GUI") || gfx::key_down("Right GUI") ||
                                   gfx::key_down("Left Ctrl") || gfx::key_down("Right Ctrl");
                    let d_held = gfx::key_down("D");
                    if !mod_held || !d_held {
                        voice_key_active = false;
                        if !voice::should_finish_on_release(vnow - st.voice_start_ms, vcap.pcm.len) {
                            voice_cancel_all(st, vcap);
                            chat_state::notify_toast(st, theme::tr(st.zh, "Hold to talk, release to transcribe", "按住说话，松开转文字"));
                        } else {
                            let _ = voice_finish_session(st, vcap, net_worker, vnow);
                        }
                        changed = true;
                    }
                }
                // Active SDL3 capture drain + live waveform bars + 60s cap
                if st.voice_phase == voice::PHASE_STARTING || st.voice_phase == voice::PHASE_LISTENING {
                    if voice_io::poll_capture(vcap, vnow) {
                        st.voice_levels.clear();
                        st.voice_levels.append(vcap.meter.bars[..]);
                        changed = true;
                    }
                    if st.voice_phase == voice::PHASE_STARTING && (vcap.got_audio || vnow - st.voice_start_ms >= 400) {
                        st.voice_phase = voice::PHASE_LISTENING;
                        changed = true;
                    }
                    let esec = ((vnow - st.voice_start_ms) / 1000) as! i32;
                    if esec != st.voice_elapsed_sec {
                        st.voice_elapsed_sec = if esec > 0 { esec } else { 0 };
                        changed = true;
                    }
                    if voice_io::reached_max_duration(vcap, vnow) {
                        voice_fn_active = false;
                        voice_key_active = false;
                        let _ = voice_finish_session(st, vcap, net_worker, vnow);
                        changed = true;
                    }
                }
                // Poll voice model download & cloud/local ASR worker responses
                var vresp = async_net::VoiceResp { .. };
                while async_net::poll_voice(net_worker, vresp) {
                    if vresp.kind == async_net::RESP_VOICE_DL_PROGRESS && vresp.serial == st.voice_dl_serial && st.voice_dl_idx >= 0 {
                        st.voice_dl_done = vresp.done_bytes;
                        if vresp.total_bytes > 0 { st.voice_dl_total = vresp.total_bytes; }
                        st.voice_dl_bps = vresp.speed_bps;
                        changed = true;
                    } else if vresp.kind == async_net::RESP_VOICE_DL_DONE && vresp.serial == st.voice_dl_serial {
                        let fin_i = voice::clamp_model_idx(vresp.model_idx);
                        st.voice_dl_idx = -1;
                        st.voice_dl_done = 0;
                        st.voice_dl_total = 0;
                        st.voice_dl_bps = 0;
                        voice_refresh_models(st);
                        if vresp.ok && st.voice_model_installed[fin_i] {
                            chat_state::set_voice_model(st, fin_i);
                            chat_state::notify_toast(st, if !st.voice_cli_ready { theme::tr(st.zh, "Model verified. Install whisper-cli to use it.", "模型校验通过，还需安装 whisper-cli") }
                                else if st.voice_engine != voice::ENGINE_AUTO { theme::tr(st.zh, "Switch to Auto for local input", "模型已安装，切换到自动模式即可使用") }
                                else { theme::tr(st.zh, "Offline input ready", "离线语音输入已就绪") });
                        } else if vresp.err[..] == "Download cancelled" {
                            chat_state::notify_toast(st, theme::tr(st.zh, "Download canceled", "已取消下载"));
                        } else {
                            st.voice_failed_model = fin_i;
                            chat_state::notify_toast(st, if vresp.err.len > 0 { vresp.err[..] } else { theme::tr(st.zh, "Model installation failed", "模型安装失败") });
                        }
                        changed = true;
                    } else if vresp.kind == async_net::RESP_VOICE_ASR && voice::pending_transcript(vresp.serial, st.voice_serial, st.voice_phase) {
                        if vresp.ok && vresp.text.len > 0 {
                            composer::undo_push(undo_ring, st.in_composer[..], st.draft_cursor);
                            if chat_state::apply_voice_transcript(st, vresp.serial, vresp.text[..]) {
                                active_field = kchat_ui::FLD_COMPOSER;
                                if st.voice_send_on_done {
                                    st.voice_send_on_done = false;
                                    let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEND_MSG);
                                }
                            }
                        } else {
                            chat_state::cancel_voice_state(st);
                            chat_state::notify_toast(st, if vresp.err.len > 0 { vresp.err[..] } else { theme::tr(st.zh, "No speech recognized", "未识别到语音内容") });
                        }
                        changed = true;
                    }
                }
                // Poll native macOS Speech.framework task
                if st.voice_phase == voice::PHASE_FINALIZING && st.voice_backend == voice::ENGINE_SYSTEM {
                    var sf_txt: u8[>..] = [];
                    var sf_err: u8[>..] = [];
                    let sf_st = voice_io::poll_macos_speech(st.voice_serial, sf_txt, sf_err);
                    if sf_st == 1 {
                        composer::undo_push(undo_ring, st.in_composer[..], st.draft_cursor);
                        if chat_state::apply_voice_transcript(st, st.voice_serial, sf_txt[..]) {
                            active_field = kchat_ui::FLD_COMPOSER;
                            if st.voice_send_on_done {
                                st.voice_send_on_done = false;
                                let _ = kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEND_MSG);
                            }
                        }
                        changed = true;
                    } else if sf_st < 0 {
                        chat_state::cancel_voice_state(st);
                        chat_state::notify_toast(st, if sf_err.len > 0 { sf_err[..] } else { theme::tr(st.zh, "No speech recognized", "未识别到语音内容") });
                        changed = true;
                    }
                }
                if st.voice_phase == voice::PHASE_FINALIZING && voice::recognition_expired(st.voice_finalizing_ms, ws_client::mono_ms()) {
                    voice_cancel_all(st, vcap);
                    chat_state::notify_toast(st, theme::tr(st.zh, "Transcription timed out. Try again.", "语音识别超时，请重试"));
                    changed = true;
                }
                if st.voice_phase == voice::PHASE_IDLE || st.voice_phase == voice::PHASE_FINALIZING {
                    voice_fn_active = false;
                    voice_key_active = false;
                }
            }
        }
        if !smoke && chat_state::resume_reads(st, wsc) { changed = true; }
        if !smoke && chat_state::tick_lookup(st, wsc) { changed = true; }
        if !smoke && chat_state::tick_search(st, wsc) { changed = true; }
        if !smoke && chat_state::tick_typing(st) { changed = true; }
        if !smoke && chat_state::tick_notify_banner(st) { changed = true; }
        if !smoke && !demo && chat_state::tick_reconnect(st, wsc) { changed = true; }
        if !st.session.active { contacts_synced_once = false; }
        if !smoke { sync_badges(st, last_dock_badge, last_tray_badge); }

        if trigger_screenshot && st.screenshot_menu_open {
            st.screenshot_menu_open = false;
            changed = true;
        }
        // 4) KUI spring transitions, paint-only caret blink & smooth scroll, then rebuild only when tree is dirty
        let state_changed = changed;
        if !smoke {
            let now_ms = (gfx::time() * 1000.0) as! i64;
            let has_typing = st.session.active && st.nav == chat_state::NAV_CHATS && st.typing_until > ws_client::now_ms();
            let tr = kchat_ui::tick_motion_split(host.state.hover, host.state.capture, now_ms, st.reduced_motion, st.window_focused, has_typing);
            if tr.scroll_dirty && st.session.active {
                for si in motion::engine.scrolls.len {
                    let sl = motion::engine.scrolls[si];
                    if sl.apply_offset {
                        let sh = kgpui::scroll_handle(sl.id);
                        if sh.scroll_node(tree) < 0 { motion::cancel_scroll(sl.id); continue; }
                        let _ = sh.set_offset(tree, kgpui::Point { 0, sl.current_y });
                        motion::clamp_scroll_slot(sl.id, sh.offset(tree).y);
                    }
                }
            }
            if st.session.active && st.nav == chat_state::NAV_ACTIVITY {
                let raw_ay = kgpui::scroll_handle(7000).offset(tree).y;
                let cur_ay = (if raw_ay < 0.0 { -raw_ay } else { raw_ay }) / ui_dpi;
                if (cur_ay > 140.0) != (st.activity_scroll_y > 140.0) {
                    st.activity_scroll_y = cur_ay;
                    changed = true;
                }
            }
            if tr.tree_dirty { changed = true; }
            if tr.paint_dirty { host.dirty = true; }
            if tr.animating || voice::is_active_phase(st.voice_phase) || voice_asking_mic || voice_asking_speech || st.voice_dl_idx >= 0 {
                let _ = host.request_animation_frame();
            }
            if st.intro_active {
                let intro_now = ws_client::now_ms();
                st.intro_now_ms = intro_now;
                if st.intro_leaving && (intro_now - st.intro_leave_ms) >= 520 {
                    st.intro_active = false;
                    st.intro_leaving = false;
                    st.intro_seen = true;
                    changed = true;
                    host.dirty = true;
                } else if now_ms - heat_last_ms >= 16 {
                    heat_last_ms = now_ms;
                    let over_cta = host.state.hover == 3900;
                    let ghov: f32 = if over_cta { 1.0 } else { 0.0 };
                    heat_hov += (ghov - heat_hov) * 0.14;
                    if auth_mx >= 0.0 && last_w > 1.0 && last_h > 1.0 {
                        var bnx = auth_mx / last_w;
                        var bny = auth_my / last_h;
                        if bnx < 0.0 { bnx = 0.0; } else if bnx > 1.0 { bnx = 1.0; }
                        if bny < 0.0 { bny = 0.0; } else if bny > 1.0 { bny = 1.0; }
                        bg_px += (bnx - bg_px) * 0.08;
                        bg_py += (bny - bg_py) * 0.08;
                    }
                    if over_cta && auth_mx >= 0.0 {
                        for n in tree.nodes {
                            if n.id == 3900 && n.bounds.w > 1.0 && n.bounds.h > 1.0 {
                                var nx = (auth_mx - n.bounds.x) / n.bounds.w;
                                var ny = 1.0 - (auth_my - n.bounds.y) / n.bounds.h;
                                if nx < 0.0 { nx = 0.0; } else if nx > 1.0 { nx = 1.0; }
                                if ny < 0.0 { ny = 0.0; } else if ny > 1.0 { ny = 1.0; }
                                heat_gpx = nx;
                                heat_gpy = ny;
                                break;
                            }
                        }
                    } else if !over_cta {
                        heat_gpx = 0.34;
                        heat_gpy = 0.52;
                    }
                    heat_px += (heat_gpx - heat_px) * 0.16;
                    heat_py += (heat_gpy - heat_py) * 0.16;
                    if kchat_ui::intro_elapsed_sec(st) < 2.8 || st.intro_leaving { changed = true; }
                    host.dirty = true;
                    let _ = host.request_animation_frame();
                } else {
                    let _ = host.request_animation_frame();
                }
            } else if !st.session.active && !st.reduced_motion && st.window_focused {
                let over_cta = host.state.hover == 39;
                let min_dt: i64 = if over_cta || heat_hov > 0.02 { 16 } else { 33 };
                if now_ms - heat_last_ms >= min_dt {
                    heat_last_ms = now_ms;
                    let ghov: f32 = if over_cta { 1.0 } else { 0.0 };
                    heat_hov += (ghov - heat_hov) * 0.14;
                    if auth_mx >= 0.0 && last_w > 1.0 && last_h > 1.0 {
                        var bnx = auth_mx / last_w;
                        var bny = auth_my / last_h;
                        if bnx < 0.0 { bnx = 0.0; } else if bnx > 1.0 { bnx = 1.0; }
                        if bny < 0.0 { bny = 0.0; } else if bny > 1.0 { bny = 1.0; }
                        bg_px += (bnx - bg_px) * 0.08;
                        bg_py += (bny - bg_py) * 0.08;
                    }
                    if over_cta && auth_mx >= 0.0 {
                        for n in tree.nodes {
                            if n.id == 39 && n.bounds.w > 1.0 && n.bounds.h > 1.0 {
                                var nx = (auth_mx - n.bounds.x) / n.bounds.w;
                                var ny = 1.0 - (auth_my - n.bounds.y) / n.bounds.h;
                                if nx < 0.0 { nx = 0.0; } else if nx > 1.0 { nx = 1.0; }
                                if ny < 0.0 { ny = 0.0; } else if ny > 1.0 { ny = 1.0; }
                                heat_gpx = nx;
                                heat_gpy = ny;
                                break;
                            }
                        }
                    } else if !over_cta {
                        heat_gpx = 0.34;
                        heat_gpy = 0.52;
                    }
                    heat_px += (heat_gpx - heat_px) * 0.16;
                    heat_py += (heat_gpy - heat_py) * 0.16;
                    host.dirty = true;
                }
            }
        }
        if old_target[..] != st.active_target[..] || old_type != st.active_ch_type {
            composer::undo_reset(undo_ring);
        }
        if (active_field != old_field || old_target[..] != st.active_target[..] || old_type != st.active_ch_type || old_nav != st.nav) && st.preedit.len > 0 {
            st.preedit.clear();
            st.preedit_start = 0;
            st.preedit_len = 0;
            changed = true;
        }
        if old_nav == chat_state::NAV_CHATS && (old_target[..] != st.active_target[..] || old_type != st.active_ch_type || st.nav != chat_state::NAV_CHATS) && old_target.len > 0 {
            let keep_y = old_scroll_y > 2 * ui_dpi || old_scroll_y < -2 * ui_dpi;
            var found_s = false;
            for si in st.scroll_offsets.len {
                if st.scroll_offsets[si].target[..] == old_target[..] && st.scroll_offsets[si].channel == old_type {
                    if keep_y { st.scroll_offsets[si].offset_y = old_scroll_y; }
                    else {
                        let last_s = st.scroll_offsets.len - 1;
                        if si != last_s { st.scroll_offsets[si] = st.scroll_offsets[last_s]; }
                        st.scroll_offsets.resize(last_s, chat_state::ScrollPos { .. });
                    }
                    found_s = true;
                    break;
                }
            }
            if !found_s && keep_y {
                st.scroll_offsets.push(chat_state::ScrollPos { target: old_target, channel: old_type, offset_y: old_scroll_y });
            }
        }
        if changed {
            if kchat_ui::picker_open(st.modal) && (old_modal != st.modal || old_picker[..] != st.picker_query[..]) {
                motion::cancel_scroll(27010 + st.modal);
                let _ = kgpui::scroll_handle(27010 + st.modal).scroll_to_top(tree);
            }
            if st.nav == chat_state::NAV_CONTACTS && (old_tab != st.contacts_tab || old_directory[..] != st.directory_query[..]) {
                motion::cancel_scroll(315 + st.contacts_tab);
                let _ = kgpui::scroll_handle(315 + st.contacts_tab).scroll_to_top(tree);
            }
            if old_query[..] != st.in_search[..] || old_filter != st.conv_filter {
                motion::cancel_scroll(212);
                let _ = kgpui::scroll_handle(212).scroll_to_top(tree);
            }
            if (old_draft > 0 && st.in_composer.len == 0 && (sent || gfx::key_pressed("Return"))) {
                st.scroll_restore_pending = false;
                chat_state::clear_scroll(st, st.active_target[..], st.active_ch_type);
                motion::cancel_scroll(230);
                let _ = kgpui::scroll_handle(230).scroll_to_top(tree);
            } else if old_target[..] != st.active_target[..] || old_type != st.active_ch_type {
                motion::cancel_scroll(230);
                if !st.scroll_restore_pending { let _ = kgpui::scroll_handle(230).scroll_to_top(tree); }
            }
            if (old_draft != st.in_composer.len || old_cursor != st.draft_cursor) && st.draft_cursor < 0 {
                motion::cancel_scroll(244);
                let _ = kgpui::scroll_handle(244).scroll_to_bottom(tree);
            }
            host.viewport = kgpui::Rect { 0, 0, last_w, last_h };
            assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
            if st.draft_attachment_seq != last_attachment_seq {
                last_attachment_seq = st.draft_attachment_seq;
                if chat_state::draft_attachment_count(st) > 0 {
                    motion::cancel_scroll(2470);
                    let _ = kgpui::scroll_handle(2470).scroll_to_bottom(tree);
                    assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                }
            }
            if st.activity_scroll_top_pending && st.nav == chat_state::NAV_ACTIVITY {
                st.activity_scroll_top_pending = false;
                st.activity_scroll_y = 0.0;
                motion::cancel_scroll(7000);
                let _ = kgpui::scroll_handle(7000).scroll_to_top(tree);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
            }
            if st.settings_scroll_voice && st.nav == chat_state::NAV_SETTINGS && st.settings_page == 7 {
                st.settings_scroll_voice = false;
                motion::cancel_scroll(587);
                let _ = kgpui::scroll_handle(587).scroll_to_bottom(tree);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
            }
            if st.nav == chat_state::NAV_KCODE {
                let sh_tr = kgpui::scroll_handle(kcode_work_ui::SCROLL_TRANSCRIPT);
                let lim_tr = sh_tr.max_offset(tree).y;
                let off_tr = sh_tr.offset(tree).y;
                let tr_det = lim_tr > 16.0 * ui_dpi && (lim_tr + off_tr) > 40.0 * ui_dpi;
                if tr_det != kcode_workbench::g_wb.transcript_detached && !kcode_workbench::g_wb.scroll_bottom_req {
                    kcode_workbench::g_wb.transcript_detached = tr_det;
                    assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                }
                let sh_tr2 = kgpui::scroll_handle(kcode_work_ui::SCROLL_TRANSCRIPT_SEC);
                let lim_tr2 = sh_tr2.max_offset(tree).y;
                let off_tr2 = sh_tr2.offset(tree).y;
                kcode_workbench::g_wb.transcript_detached_sec = lim_tr2 > 16.0 * ui_dpi && (lim_tr2 + off_tr2) > 40.0 * ui_dpi;

                let new_work_items = kcode_workbench::g_wb.items.len;
                let new_work_last_len = if new_work_items > 0 { kcode_workbench::g_wb.items[new_work_items - 1].text.len } else { 0 };
                let force_bot = kcode_workbench::g_wb.scroll_bottom_req;
                let has_new_tr = new_work_items != old_work_items || new_work_last_len != old_work_last_len;
                if force_bot || has_new_tr {
                    var did_scroll = false;
                    if force_bot || !kcode_workbench::g_wb.transcript_detached {
                        let _ = sh_tr.scroll_to_bottom(tree);
                        kcode_workbench::g_wb.transcript_detached = false;
                        did_scroll = true;
                    }
                    if force_bot || !kcode_workbench::g_wb.transcript_detached_sec {
                        let _ = sh_tr2.scroll_to_bottom(tree);
                        kcode_workbench::g_wb.transcript_detached_sec = false;
                        did_scroll = true;
                    }
                    kcode_workbench::g_wb.scroll_bottom_req = false;
                    if did_scroll {
                        assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                    }
                }
                if kcode_workbench::g_wb.terminal_output.len != old_work_term_len && kcode_workbench::g_wb.inspector_open {
                    let _ = kgpui::scroll_handle(kcode_work_ui::SCROLL_TERMINAL).scroll_to_bottom(tree);
                    assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                }
            }
            if !smoke && motion::engine.animating { let _ = host.request_animation_frame(); }
            host.dirty = true;
        }
        if st.trade_share_req && st.has_active_conv {
            st.trade_share_req = false;
            var card_wire: u8[>..] = [];
            if trade_analysis::build_share_card(st, ws_client::now_ms(), card_wire) {
                let ok_s = chat_state::publish_message(st, wsc, st.active_target[..], st.active_ch_type, message::MSG_CARD, card_wire[..]);
                chat_state::notify_toast(st, if ok_s { theme::tr(st.zh, "Shared KTrade card to chat", "已发送行情卡片到聊天") } else { theme::tr(st.zh, "Failed to share card", "发送卡片失败") });
                changed = true;
                host.dirty = true;
            }
        }
        let history_modal = st.modal == chat_state::MODAL_NONE && st.finding && st.nav == chat_state::NAV_CHATS && st.has_active_conv;
        let any_modal = st.modal != chat_state::MODAL_NONE || history_modal;
        if changed && native_window != 0 { window_frame::layout(tree, ui_dpi, any_modal); }
        if host.dirty {
            kchat_ui::position_history(st, tree);
            var caret = kgpui::Rect { .. };
            var caret_clip = kgpui::Rect { .. };
            let cluster = if active_field == kchat_ui::FLD_COMPOSER { kchat_ui::composer_caret_cluster(st) }
                else if active_field == kcode_work_ui::FLD_CHAT_INPUT { kcode_work_ui::chat_cluster_index(kcode_workbench::g_wb, st.preedit.len) }
                else { -1 };
            let has_caret = kchat_ui::input_caret_and_clip(elements, tree, st, active_field, ui_dpi, cluster, caret, caret_clip);
            var field_clip = kgpui::Rect { .. };
            if active_field == kchat_ui::FLD_COMPOSER {
                field_clip = caret_clip;
                if field_clip.h > 0 && (old_draft != st.in_composer.len || old_cursor != st.draft_cursor || st.preedit.len > 0) {
                    let scroll = kgpui::scroll_handle(244);
                    let y = scroll.offset(tree).y;
                    let delta = if caret.y < field_clip.y { field_clip.y - caret.y }
                        else if caret.y + caret.h > field_clip.y + field_clip.h { field_clip.y + field_clip.h - caret.y - caret.h } else { 0.0 };
                    if delta != 0 { motion::cancel_scroll(244); }
                    if delta != 0 && scroll.set_offset(tree, kgpui::Point { 0, y + delta }) { caret.y += scroll.offset(tree).y - y; }
                }
            } else if active_field == kcode_work_ui::FLD_CHAT_INPUT && st.nav == chat_state::NAV_KCODE {
                field_clip = caret_clip;
                if field_clip.h > 0 && (old_work_draft_len != kcode_workbench::g_wb.chat_input.len || old_work_cursor != kcode_workbench::g_wb.chat_cursor || st.preedit.len > 0) {
                    let scroll = kgpui::scroll_handle(kcode_work_ui::SCROLL_CHAT_INPUT);
                    let y = scroll.offset(tree).y;
                    let delta = if caret.y < field_clip.y { field_clip.y - caret.y }
                        else if caret.y + caret.h > field_clip.y + field_clip.h { field_clip.y + field_clip.h - caret.y - caret.h } else { 0.0 };
                    if delta != 0 && scroll.set_offset(tree, kgpui::Point { 0, y + delta }) { caret.y += scroll.offset(tree).y - y; }
                }
            }
            // Leaving the composer invalidates the anchor. Do not send an
            // empty candidate rect to AppKit while switching pages.
            if !has_caret || !st.window_focused {
                last_ime_caret = kgpui::Rect { -1, -1, -1, -1 };
            } else if !smoke {
                var ime_caret = caret;
                if field_clip.h > 0 {
                    if ime_caret.y < field_clip.y { ime_caret.y = field_clip.y; }
                    if ime_caret.y + ime_caret.h > field_clip.y + field_clip.h { ime_caret.y = field_clip.y + field_clip.h - ime_caret.h; }
                }
                if ime_caret != last_ime_caret {
                    last_ime_caret = ime_caret;
                    if ime_ready { let _ = ime_input.candidate_area(host, ime_caret); }
                    else { let _ = position_candidates(ime_window, host.viewport, ime_caret); }
                }
            }
            if st.modal != chat_state::MODAL_ATTACHMENT && preview_src_rgba.len > 0 {
                preview_src_rgba.clear();
                preview_src_w = 0;
                preview_src_h = 0;
                photo_dragging = false;
            }
            if preview_revision != st.attachment_revision {
                preview_revision = st.attachment_revision;
                preview_rot = st.photo_rot;
                if preview.key != 0 { let _ = desktop::unload_asset(images, preview.key); }
                preview = kgpui::Asset { 0, 0, 0, 0 };
                preview_src_rgba.clear();
                preview_src_w = 0;
                preview_src_h = 0;
                if st.attachment_image && !st.attachment_loading && st.attachment_bytes.len > 0 {
                    let bytes = st.attachment_bytes[..];
                    let w, h, ok = decode_preview(preview_src_rgba, bytes);
                    if ok {
                        preview_src_w = w;
                        preview_src_h = h;
                        if st.attachment_mid.len == 0 { thumbnail::build(preview_src_rgba[..], w, h, st.choosing_avatar, st.attachment_thumb); }
                        if st.choosing_avatar {
                            let tw, th = thumbnail::dimensions(st.attachment_thumb[..]);
                            let asset = kgpui::Asset { 9100, preview_revision * 8, tw, th };
                            if tw > 0 && desktop::upload_asset(images, asset, st.attachment_thumb[4..]) { preview = asset; }
                        } else {
                            let asset = kgpui::Asset { 9100, preview_revision * 8 + preview_rot, w, h };
                            if desktop::upload_asset(images, asset, preview_src_rgba[..]) { preview = asset; }
                        }
                    }
                    if preview.key == 0 {
                        st.attachment_image = false;
                        chat_state::set128(st.err_modal, if st.attachment_pasted { theme::tr(st.zh, "Invalid image", "图片无法预览，请重新复制") }
                            else { theme::tr(st.zh, "Image preview unavailable", "无法预览，按普通文件处理") });
                        assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                    }
                }
            } else if preview_rot != st.photo_rot && preview_src_w > 0 && preview_src_h > 0 && !st.choosing_avatar {
                preview_rot = st.photo_rot;
                if preview.key != 0 { let _ = desktop::unload_asset(images, preview.key); }
                preview = kgpui::Asset { 0, 0, 0, 0 };
                var rot_buf: u8[>..<] = [];
                let rw, rh = rotate_rgba_cw(preview_src_rgba[..], preview_src_w, preview_src_h, preview_rot, rot_buf);
                if rw > 0 && rh > 0 {
                    let asset = kgpui::Asset { 9100, preview_revision * 8 + preview_rot, rw, rh };
                    if desktop::upload_asset(images, asset, rot_buf[..]) { preview = asset; }
                }
            }
            var modal_split: i64 = -1;
            let shadow_scale: f32 = if ui_dpi > 1.0 { 1.0 / ui_dpi } else { 1.0 };
            assert(elements.paint_elements_with(tree, host.state, scene, shadow_scale) { sc, idx, node =>
                let _ = idx;
                if modal_split < 0 && any_modal &&
                   (node.id == 27000 || node.id == 27990 || node.id == 28000 || node.id == 28500 || node.id == 28600 || node.id == 28800 || node.id == 28900 || node.id == 29700) {
                    modal_split = if sc.commands.len > 0 { sc.commands.len - 1 } else { 0 };
                }
                true
            });
            if st.intro_active {
                var cta_box = kgpui::Rect { .. };
                for n in tree.nodes {
                    if n.id == 3900 { cta_box = n.bounds; break; }
                }
                let bg_now_ms = (gfx::time() * 1000.0) as! i64;
                let it_sec = kchat_ui::intro_elapsed_sec(st);
                let lp = kchat_ui::intro_leave_progress(st);
                let bg_x = if smoke || st.reduced_motion { 0.5 as f32 } else { bg_px };
                let bg_y = if smoke || st.reduced_motion { 0.5 as f32 } else { bg_py };
                if smoke || !auth_bg_rendered || (bg_now_ms - last_bg_draw_ms >= 24) {
                    auth_bg = brand::upload_intro_bg(images, auth_bg_rev, it_sec, lp, bg_x, bg_y, auth_bg_buf);
                    auth_bg_rendered = true;
                    last_bg_draw_ms = bg_now_ms;
                }
                let bg_rect = auth_bg.fit_rect(host.viewport, kgpui::Fit.Cover);
                let bg_cmd = kgpui::Command { host.viewport, bg_rect, kgpui::gray(255), kgpui::Paint.Asset { auth_bg.key, auth_bg.version }, 1.0 };
                var patched: kgpui::Command[>..] = [];
                patched.push(bg_cmd);
                let cta_a = kchat_ui::intro_cta_alpha(st);
                var has_heat = false;
                var heat_cmd = kgpui::Command { .. };
                if cta_box.w > 0.0 && cta_box.h > 0.0 && cta_a > 0.01 {
                    let ht = if smoke { 3.2 as f32 } else { gfx::time() as f32 };
                    let hpx = if smoke { 0.34 as f32 } else { heat_px };
                    let hpy = if smoke { 0.52 as f32 } else { heat_py };
                    let hhov = if smoke { 0.35 as f32 } else { heat_hov };
                    let hpress = !smoke && host.state.capture == 3900 && host.state.hover == 3900;
                    if smoke || !heat_rendered || hpress != last_heat_press || (bg_now_ms - last_heat_draw_ms >= 16) {
                        heat_asset = brand::upload_heat_pill(images, heat_rev, ht, hpx, hpy, hhov, hpress, true, heat_buf);
                        heat_rendered = true;
                        last_heat_draw_ms = bg_now_ms;
                        last_heat_press = hpress;
                    }
                    let margin = brand::HEAT_PAD * ui_dpi;
                    let press_dx = if hpress { 2.0 * ui_dpi } else { 0.0 };
                    let press_dy = if hpress { 0.8 * ui_dpi } else { 0.0 };
                    let heat_rect = kgpui::Rect { cta_box.x - margin + press_dx, cta_box.y - margin + press_dy, cta_box.w + 2.0 * (margin - press_dx), cta_box.h + 2.0 * (margin - press_dy) };
                    heat_cmd = kgpui::Command { host.viewport, heat_rect, kgpui::gray(255), kgpui::Paint.Asset { heat_asset.key, heat_asset.version }, cta_a };
                    has_heat = true;
                }
                var inserted_heat = false;
                for c in scene.commands {
                    let is_root_bg = c.rect.x <= 1.0 && c.rect.y <= 1.0 && c.rect.w >= host.viewport.w - 1.0 && c.rect.h >= host.viewport.h - 1.0;
                    let cy = c.rect.y + c.rect.h * 0.5;
                    let in_cta_y = has_heat && cy >= cta_box.y - 2.0 && cy <= cta_box.y + cta_box.h + 2.0;
                    match c.paint {
                        Fill _ => {
                            if !is_root_bg { patched.push(c); }
                        },
                        Text _ => {
                            if in_cta_y && !inserted_heat {
                                patched.push(heat_cmd);
                                inserted_heat = true;
                            }
                            if cy > 60.0 * ui_dpi {
                                var shadow = c;
                                shadow.rect.y += 2.0 * ui_dpi;
                                shadow.ink = theme::hex(0x02030c);
                                shadow.opacity = c.opacity * (if in_cta_y { 0.48 } else { 0.52 });
                                patched.push(shadow);
                            }
                            patched.push(c);
                        },
                        _ => { patched.push(c); },
                    }
                }
                if has_heat && !inserted_heat { patched.push(heat_cmd); }
                scene.commands.clear();
                scene.commands.append(patched[..]);
            } else if !st.session.active {
                var cta_box = kgpui::Rect { .. };
                for n in tree.nodes {
                    if n.id == 39 { cta_box = n.bounds; break; }
                }
                let bg_now_ms = (gfx::time() * 1000.0) as! i64;
                let bg_t = if smoke { 1.8 as f32 } else if st.reduced_motion { 1.8 as f32 } else { gfx::time() as f32 };
                let bg_x = if smoke || st.reduced_motion { 0.5 as f32 } else { bg_px };
                let bg_y = if smoke || st.reduced_motion { 0.5 as f32 } else { bg_py };
                if smoke || !auth_bg_rendered || (!st.reduced_motion && bg_now_ms - last_bg_draw_ms >= 30) {
                    auth_bg = brand::upload_auth_bg(images, auth_bg_rev, bg_t, bg_x, bg_y, auth_bg_buf);
                    auth_bg_rendered = true;
                    last_bg_draw_ms = bg_now_ms;
                }
                let bg_rect = auth_bg.fit_rect(host.viewport, kgpui::Fit.Cover);
                let bg_cmd = kgpui::Command { host.viewport, bg_rect, kgpui::gray(255), kgpui::Paint.Asset { auth_bg.key, auth_bg.version }, 1.0 };
                var patched: kgpui::Command[>..] = [];
                patched.push(bg_cmd);
                if cta_box.w > 0.0 && cta_box.h > 0.0 {
                    let ht = if smoke { 3.2 as f32 } else { gfx::time() as f32 };
                    let hpx = if smoke { 0.34 as f32 } else { heat_px };
                    let hpy = if smoke { 0.52 as f32 } else { heat_py };
                    let hhov = if smoke { 0.35 as f32 } else { heat_hov };
                    let hpress = !smoke && host.state.capture == 39 && host.state.hover == 39;
                    if smoke || !heat_rendered || hpress != last_heat_press || (!st.reduced_motion && bg_now_ms - last_heat_draw_ms >= 16) {
                        heat_asset = brand::upload_heat_pill(images, heat_rev, ht, hpx, hpy, hhov, hpress, true, heat_buf);
                        heat_rendered = true;
                        last_heat_draw_ms = bg_now_ms;
                        last_heat_press = hpress;
                    }
                    let margin = brand::HEAT_PAD * ui_dpi;
                    let press_dx = if hpress { 2.0 * ui_dpi } else { 0.0 };
                    let press_dy = if hpress { 0.8 * ui_dpi } else { 0.0 };
                    let heat_rect = kgpui::Rect { cta_box.x - margin + press_dx, cta_box.y - margin + press_dy, cta_box.w + 2.0 * (margin - press_dx), cta_box.h + 2.0 * (margin - press_dy) };
                    let heat_cmd = kgpui::Command { host.viewport, heat_rect, kgpui::gray(255), kgpui::Paint.Asset { heat_asset.key, heat_asset.version }, 1.0 };
                    var inserted_heat = false;
                    for c in scene.commands {
                        let is_root_bg = c.rect.x <= 1.0 && c.rect.y <= 1.0 && c.rect.w >= host.viewport.w - 1.0 && c.rect.h >= host.viewport.h - 1.0;
                        let cy = c.rect.y + c.rect.h * 0.5;
                        let in_cta_y = cy >= cta_box.y - 2.0 && cy <= cta_box.y + cta_box.h + 2.0;
                        match c.paint {
                            Fill _ => {
                                if !is_root_bg { patched.push(c); }
                            },
                            Text _ => {
                                if in_cta_y && !inserted_heat {
                                    patched.push(heat_cmd);
                                    inserted_heat = true;
                                }
                                if cy > 80.0 * ui_dpi {
                                    var shadow = c;
                                    shadow.rect.y += ui_dpi;
                                    shadow.ink = theme::hex(0x000000);
                                    shadow.opacity = if in_cta_y { 0.48 } else { 0.36 };
                                    patched.push(shadow);
                                }
                                patched.push(c);
                            },
                            _ => { patched.push(c); },
                        }
                    }
                    if !inserted_heat { patched.push(heat_cmd); }
                } else {
                    for c in scene.commands { patched.push(c); }
                }
                scene.commands.clear();
                scene.commands.append(patched[..]);
            }
            var modal_cmds: kgpui::Command[>..] = [];
            if modal_split >= 0 && modal_split < scene.commands.len {
                modal_cmds.append(scene.commands[modal_split..]);
                scene.commands.resize(modal_split, kgpui::Command { .. });
            }
            let show_composer_caret = active_field == kchat_ui::FLD_COMPOSER && field_clip.h > 0 && st.draft_anchor < 0 &&
               !any_modal && !st.faces_open && !st.quick_open && !st.screenshot_menu_open && st.message_menu.len == 0 && st.menu_target.len == 0;
            let in_modal_field = active_field == kchat_ui::FLD_GROUP_NAME || active_field == kchat_ui::FLD_PICKER ||
               active_field == kchat_ui::FLD_FAV_SEARCH || (history_modal && active_field == kchat_ui::FLD_FIND);
            let caret_unoccluded = if any_modal { in_modal_field }
                else if st.faces_open { active_field == kchat_ui::FLD_FACE_SEARCH }
                else { !st.quick_open && !st.screenshot_menu_open && st.message_menu.len == 0 && st.menu_target.len == 0 };
            let work_caret_hidden = active_field == kcode_work_ui::FLD_CHAT_INPUT && kcode_workbench::g_wb.chat_anchor >= 0;
            let show_input_caret = active_field != kchat_ui::FLD_NONE && active_field != kchat_ui::FLD_COMPOSER && !work_caret_hidden && has_caret && caret_clip.h > 0 && caret_unoccluded;
            if (show_composer_caret || (show_input_caret && !in_modal_field)) && st.window_focused && kchat_ui::ui_motion.caret_on {
                let draw_clip = if show_composer_caret { field_clip } else { caret_clip };
                scene.draw(draw_clip, caret, theme::accent_color(st.accent, st.dark), kgpui::Paint.Fill { 0 });
            }
            var details = kgpui::Rect { .. };
            var settings_clip = kgpui::Rect { .. };
            var activity_clip = kgpui::Rect { .. };
            var kcode_list_clip = kgpui::Rect { .. };
            var kcode_transcript_clip = kgpui::Rect { .. };
            var messages_clip = kgpui::Rect { .. };
            var list_clip = kgpui::Rect { .. };
            var popup = kgpui::Rect { .. };
            var pill = kgpui::Rect { .. };
            for n in tree.nodes {
                if n.id == trade_surface::TRADE_CANVAS_NODE_ID && n.bounds.w >= 64.0 && n.bounds.h >= 64.0 {
                    if trade_surface::sync_and_render(trade_host, trade_renderer, trade_canvas, trade_arena, trade_drawings, st, images, n.bounds, ui_dpi) {
                        let _ = scene.image_asset(n.bounds, n.bounds, trade_surface::asset_for(trade_host), kgpui::Fit.Fill);
                    }
                }
                if n.id == 260 { details = n.bounds; }
                if n.id == 580 + st.settings_page { settings_clip = n.bounds; }
                if n.id == 7000 { activity_clip = n.bounds; }
                if n.id == kcode_work_ui::SCROLL_SESSIONS { kcode_list_clip = n.bounds; }
                if n.id == kcode_work_ui::SCROLL_TRANSCRIPT { kcode_transcript_clip = n.bounds; }
                if n.id == 230 { messages_clip = n.bounds; }
                if n.id == 212 { list_clip = n.bounds; }
                if n.id == 24001 || n.id == 24803 || n.id == 29001 || n.id == 29100 || n.id == 29501 || n.id == 29601 || n.id == 71000 { popup = n.bounds; }
                if n.id == 27924 { pill = n.bounds; }
            }
            if details.w > 0 && details.x > messages_clip.x { messages_clip.w = details.x - messages_clip.x; }
            paint_draft_images(st, tree, images, scene, draft_versions, popup);
            gallery::begin(media, st, images);
            if !st.intro_active {
                gallery::paint_people(media, st, wsc, scene, tree, host.viewport, popup, false);
            }
            for n in tree.nodes {
                if st.intro_active {
                    if n.id >= 3910 && n.id <= 3916 && n.bounds.w > 4.0 && n.bounds.h > 4.0 {
                        let ti = n.id - 3910;
                        let ta = kchat_ui::intro_tile_alpha(st, ti);
                        if ta > 0.01 {
                            if ti == 0 {
                                scene.draw(host.viewport, n.bounds, kgpui::gray(255), kgpui::Paint.Asset { logo.key, logo.version }, ta);
                            } else {
                                let icon_id:  i64 = if ti == 1 { 102 } else if ti == 2 { 901 } else if ti == 3 { 551 } else if ti == 4 { 249 } else if ti == 5 { 903 } else { 160 };
                                let icon_acc: i32 = if ti == 1 { theme::ACCENT_BLUE } else if ti == 2 { theme::ACCENT_VIOLET } else if ti == 3 { theme::ACCENT_TEAL } else if ti == 4 { theme::ACCENT_ROSE } else if ti == 5 { theme::ACCENT_AMBER } else { theme::ACCENT_BLUE };
                                let ic = brand::icon(icon_id, true, icon_acc, false);
                                let gs = n.bounds.w * 0.50;
                                let gbox = kgpui::Rect { n.bounds.x + (n.bounds.w - gs) * 0.5, n.bounds.y + (n.bounds.h - gs) * 0.5, gs, gs };
                                scene.draw(host.viewport, gbox, kgpui::gray(255), kgpui::Paint.Asset { ic.key, ic.version }, ta);
                            }
                        }
                    }
                    continue;
                }
                if n.id == 529210 && settings_clip.w > 0 {
                    let _ = scene.image_asset(settings_clip, n.bounds, logo, kgpui::Fit.Contain);
                }
                if !st.session.active && n.id == 7 {
                    let _ = scene.image_asset(host.viewport, n.bounds, logo, kgpui::Fit.Contain);
                }
                if !st.session.active && n.id == 160 {
                    let gs = 14.0 * ui_dpi;
                    let gbox = kgpui::Rect { n.bounds.x + (n.bounds.w - gs) / 2.0, n.bounds.y + (n.bounds.h - gs) / 2.0, gs, gs };
                    let _ = scene.image_asset(host.viewport, gbox, brand::icon(160, false), kgpui::Fit.Contain);
                }
                if !st.session.active && n.id == 170 {
                    let gs = 15.0 * ui_dpi;
                    let gbox = kgpui::Rect { n.bounds.x + (n.bounds.w - gs) / 2.0, n.bounds.y + (n.bounds.h - gs) / 2.0, gs, gs };
                    let _ = scene.image_asset(host.viewport, gbox, brand::icon(170, st.show_server_cfg), kgpui::Fit.Contain);
                }
                if !st.session.active && (n.id == 4012 || n.id == 4061) {
                    let gs = (if n.id == 4061 { 10.0 } else { 12.0 }) * ui_dpi;
                    let gbox = kgpui::Rect { n.bounds.x + (n.bounds.w - gs) * 0.5, n.bounds.y + (n.bounds.h - gs) * 0.5, gs, gs };
                    let _ = scene.image_asset(host.viewport, gbox, brand::icon(920, false), kgpui::Fit.Contain);
                }
                if !st.session.active { continue; }
                let r = n.bounds;
                let covered = popup.w > 0 && r.x < popup.x + popup.w && r.x + r.w > popup.x && r.y < popup.y + popup.h && r.y + r.h > popup.y;
                if n.id == 221 && !covered {
                    let side = if r.w < r.h { r.w } else { r.h };
                    let sz = if side < 84.0 * ui_dpi { side } else { 84.0 * ui_dpi };
                    let wbox = kgpui::Rect { r.x + (r.w - sz) / 2.0, r.y + (r.h - sz) / 2.0, sz, sz };
                    let _ = scene.image_asset(host.viewport, wbox, brand::watermark(st.dark), kgpui::Fit.Contain);
                }
                if st.nav == chat_state::NAV_CHATS {
                    if n.id >= 100001 && (n.id - 100001) % 16 == 0 && (n.id - 100001) / 16 < st.messages.len {
                        let index = (n.id - 100001) / 16;
                        if st.messages[index].photo_w > 0 && st.messages[index].msg_id.len > 0 && !st.messages[index].is_recalled {
                            if !covered { gallery::draw(media, st, wsc, scene, r, messages_clip, st.messages[index].msg_id[..], "", false); }
                            continue;
                        }
                        let outgoing = st.messages[index].is_send;
                        let file = st.messages[index].file_name.len > 0;
                        let no_tail = st.messages[index].msg_type[..] == message::MSG_SYS ||
                                      st.messages[index].msg_type[..] == message::MSG_MERGE ||
                                      kchat_ui::is_fenced_code(st.messages[index].text[..]) ||
                                      (!file && is_grouped_continuation(st, index));
                        if !no_tail {
                            let on_right = outgoing != st.rtl;
                            let x = if on_right { r.x + r.w - 2 * ui_dpi } else { r.x - 6 * ui_dpi };
                            let tip = kgpui::Rect { x, r.y + 12 * ui_dpi, 8 * ui_dpi, 12 * ui_dpi };
                            let pill_hit = pill.w > 0 && tip.x < pill.x + pill.w && tip.x + tip.w > pill.x && tip.y < pill.y + pill.h && tip.y + tip.h > pill.y;
                            if !pill_hit && (!covered || x > popup.x + popup.w || x + tip.w < popup.x) {
                                let _ = scene.image_asset(messages_clip, tip, brand::tail(outgoing, st.dark, file, st.accent, on_right), kgpui::Fit.Contain);
                            }
                        }
                    }
                    if !covered && n.id >= 21500000 && n.id < 21500000 + st.messages.len {
                        let idx = n.id - 21500000;
                        var us: i64 = 0; var ue: i64 = 0;
                        if kchat_ui::first_url_span(st.messages[idx].text[..], us, ue) {
                            var lpasset = kgpui::Asset { 0, 0, 0, 0 };
                            if link_thumb_find(link_thumbs, st.messages[idx].text[us..ue], lpasset) {
                                let _ = scene.image_asset(messages_clip, r, lpasset, kgpui::Fit.Cover);
                            }
                        }
                    }
                    if !covered && n.id >= 21600000 && n.id < 21600000 + st.messages.len {
                        let ts = 14.5 * ui_dpi;
                        let tbox = kgpui::Rect { r.x + (r.w - ts) / 2.0, r.y + (r.h - ts) / 2.0, ts, ts };
                        let _ = scene.image_asset(messages_clip, tbox, brand::icon(919, !st.dark), kgpui::Fit.Contain);
                    }
                    if !covered && n.id >= 21782000 && n.id < 21782000 + st.messages.len {
                        let ts = 12.5 * ui_dpi;
                        let tbox = kgpui::Rect { r.x + (r.w - ts) * 0.5, r.y + (r.h - ts) * 0.5, ts, ts };
                        let _ = scene.image_asset(messages_clip, tbox, brand::icon(904, !st.dark), kgpui::Fit.Contain);
                    }
                    if !covered && n.id >= 24070000 && n.id < 24070000 + st.messages.len {
                        let midx = n.id - 24070000;
                        let cm = st.messages[midx];
                        let is_read_ic = if cm.channel_type == 2 { false } else { cm.is_read };
                        let cs = 11.5 * ui_dpi;
                        let cbox = kgpui::Rect { r.x + (r.w - cs) * 0.5, r.y + (r.h - cs) * 0.5, cs, cs };
                        let _ = scene.image_asset(messages_clip, cbox, brand::icon(925, is_read_ic, st.accent, st.dark), kgpui::Fit.Contain);
                    }
                    if !covered && n.id >= 24800013 && n.id < 24800013 + st.messages.len * 16 && (n.id - 24800013) % 16 == 0 {
                        let midx = (n.id - 24800013) / 16;
                        if chat_state::is_msg_selected(st, st.messages[midx].msg_id[..]) {
                            let cs = 11.5 * ui_dpi;
                            let cbox = kgpui::Rect { r.x + (r.w - cs) * 0.5, r.y + (r.h - cs) * 0.5, cs, cs };
                            let pal = theme::palette(st.dark, st.accent);
                            let g = brand::glyph(926);
                            scene.draw(messages_clip, cbox, pal.on_primary, kgpui::Paint.Asset { g.key, g.version });
                        }
                    }
                    if !covered && n.id >= 1000000009 && (n.id - 1000000009) % 10 == 0 && (n.id - 1000000009) / 10 < st.conversations.len {
                        let _ = scene.image_asset(list_clip, r, brand::icon(209, false), kgpui::Fit.Contain);
                    }
                    if !covered && n.id >= 1600000000 && n.id < 1600000000 + st.conversations.len {
                        let ps = 11.5 * ui_dpi;
                        let pbox = kgpui::Rect { r.x + (r.w - ps) / 2.0, r.y + (r.h - ps) / 2.0, ps, ps };
                        let _ = scene.image_asset(list_clip, pbox, brand::icon(905, !st.dark), kgpui::Fit.Contain);
                    }
                }
                if n.id == 510 + st.accent && !covered {
                    let cs = 11.0 * ui_dpi;
                    let cbox = kgpui::Rect { r.x + (r.w - cs) * 0.5, r.y + (r.h - cs) * 0.5, cs, cs };
                    let pal = theme::palette(st.dark, st.accent);
                    let g = brand::glyph(926);
                    scene.draw(host.viewport, cbox, pal.on_primary, kgpui::Paint.Asset { g.key, g.version });
                    continue;
                }
                if (n.id == 251 || n.id == 238501) && !covered {
                    let ts = (if n.id == 238501 { 13.5 } else { 15.5 }) * ui_dpi;
                    let tbox = kgpui::Rect { r.x + (r.w - ts) * 0.5, r.y + (r.h - ts) * 0.5, ts, ts };
                    let _ = scene.image_asset(host.viewport, tbox, brand::icon(919, !st.dark), kgpui::Fit.Contain);
                    continue;
                }
                if n.id == 211 || n.id == 313 || n.id == 3132 || n.id == 2281 || n.id == 2382 || n.id == 23859 || n.id == 2466 || n.id == 1145 || n.id == 26042 {
                    if !covered || n.id == 1145 {
                        let sz = (if n.id == 211 || n.id == 313 || n.id == 3132 || n.id == 2466 || n.id == 23859 { 10.0 }
                            else if n.id == 26042 { 14.0 } else { 12.0 }) * ui_dpi;
                        let cbox = kgpui::Rect { r.x + (r.w - sz) * 0.5, r.y + (r.h - sz) * 0.5, sz, sz };
                        let clip = if n.id == 26042 && details.w > 0 { details } else { host.viewport };
                        let _ = scene.image_asset(clip, cbox, brand::icon(920, !st.dark), kgpui::Fit.Contain);
                    }
                    continue;
                }
                if n.id >= kchat_ui::BRAND_SLOT_BASE && n.id < kchat_ui::BRAND_SLOT_BASE + 10000 {
                    if !covered && r.w > 2.0 && r.h > 2.0 {
                        let bser = (n.id - kchat_ui::BRAND_SLOT_BASE) / 10;
                        let bkind = (n.id - kchat_ui::BRAND_SLOT_BASE) % 10;
                        let b_asset = if bkind == 1 { brand_gh }
                            else if bkind == 2 { brand_hn }
                            else if bkind == 3 { brand_x }
                            else { brand_all };
                        let clip = if activity_clip.w > 0 && st.nav == chat_state::NAV_ACTIVITY && bser >= 10 { activity_clip } else { host.viewport };
                        let _ = scene.image_asset(clip, r, b_asset, kgpui::Fit.Contain);
                    }
                    continue;
                }
                if n.id >= kchat_ui::IC_SLOT_BASE && n.id < kchat_ui::IC_SLOT_BASE + 500000 {
                    let serial = (n.id - kchat_ui::IC_SLOT_BASE) / 1000;
                    let in_pop = serial >= 400;
                    if in_pop || !covered {
                        let ic_id = 900 + (n.id % 100);
                        let tmode = (n.id / 100) % 10;
                        let pal = theme::palette(st.dark, st.accent);
                        let col = if tmode == kchat_ui::IC_TINT_MUTED { pal.muted }
                            else if tmode == kchat_ui::IC_TINT_ACCENT { theme::accent_ink(st.accent, st.dark) }
                            else if tmode == kchat_ui::IC_TINT_WHITE { pal.on_primary }
                            else if tmode == kchat_ui::IC_TINT_DANGER { pal.danger }
                            else if tmode == kchat_ui::IC_TINT_GREEN { pal.green_ink }
                            else { pal.ink };
                        let sz = if r.w < r.h { r.w } else { r.h };
                        if sz > 2.0 {
                            let gbox = kgpui::Rect { r.x + (r.w - sz) * 0.5, r.y + (r.h - sz) * 0.5, sz, sz };
                            let clip = if in_pop && popup.w > 0 { popup }
                                else if details.w > 0 && kchat_ui::inside(details, r.x + 1.0, r.y + 1.0) { details }
                                else if messages_clip.w > 0 && st.nav == chat_state::NAV_CHATS && kchat_ui::inside(messages_clip, r.x + 1.0, r.y + 1.0) { messages_clip }
                                else if settings_clip.w > 0 && st.nav == chat_state::NAV_SETTINGS && kchat_ui::inside(settings_clip, r.x + 1.0, r.y + 1.0) { settings_clip }
                                else if activity_clip.w > 0 && st.nav == chat_state::NAV_ACTIVITY && serial >= 230 { activity_clip }
                                else if kcode_list_clip.w > 0 && st.nav == chat_state::NAV_KCODE && ((serial >= 250 && serial < 300) || (serial >= 350 && serial < 380)) { kcode_list_clip }
                                else if kcode_transcript_clip.w > 0 && st.nav == chat_state::NAV_KCODE && serial >= 300 && serial < 350 { kcode_transcript_clip }
                                else { host.viewport };
                            let g = brand::glyph(ic_id);
                            scene.draw(clip, gbox, col, kgpui::Paint.Asset { g.key, g.version });
                        }
                    }
                    continue;
                }
                if n.id >= 90901 && n.id <= 92920 {
                    let mid = n.id % 1000;
                    if mid >= 901 && mid <= 919 {
                        let in_pop = n.id < 92000;
                        if in_pop || !covered {
                            let sz = 14.5 * ui_dpi;
                            let mbox = kgpui::Rect { r.x + (r.w - sz) / 2.0, r.y + (r.h - sz) / 2.0, sz, sz };
                            let clip = if in_pop && popup.w > 0 { popup }
                                else if details.w > 0 && kchat_ui::inside(details, r.x + 1.0, r.y + 1.0) { details }
                                else { host.viewport };
                            let _ = scene.image_asset(clip, mbox, brand::icon(mid, !st.dark), kgpui::Fit.Contain);
                        }
                    }
                    continue;
                }
                if covered && n.id < 24040 { continue; }
                // Fast pre-filter: 95% of layout nodes are not toolbar icons
                if n.id > 3067 && n.id != 3112 && n.id != 24040 && n.id != 24041 && n.id != 24042 { continue; }
                for id in brand::ICON_IDS {
                    if id != n.id && !(id == 202 && n.id == 3112 && !covered) { continue; }
                    let active = (id == 550 + st.settings_page) || (id == 102 && st.nav == chat_state::NAV_CHATS) ||
                                 (id == 103 && st.nav == chat_state::NAV_CONTACTS) ||
                                 (id == 108 && st.nav == chat_state::NAV_ACTIVITY) ||
                                 (id == 107 && st.nav == chat_state::NAV_KCODE) ||
                                 (id == 111 && active_field == kchat_ui::FLD_SEARCH) ||
                                 (id == 104) ||
                                 (id == 105 && st.nav == chat_state::NAV_SETTINGS) ||
                                 (id == 106 && !st.dark) ||
                                 (id == 227 && st.inspector_open) ||
                                 (id == 250 && voice::is_active_phase(st.voice_phase));
                    let search = id == 202 || id == 311;
                    let size = (if search || (id >= 3065 && id <= 3067) { 14.0 } else if id >= 550 && id <= 558 { 16.0 } else if id == 3061 { 24.0 } else if id == 2701 { 36.0 } else if brand::is_rail_icon(id) || id == 104 || id == 106 { 20.0 } else { 20.0 }) * ui_dpi;
                    let sx_off = if st.rtl && search {
                        r.w - size - (if n.id == 3112 { 8.0 } else { 6.0 }) * ui_dpi
                    } else if search {
                        (if n.id == 3112 { 8.0 } else { 6.0 }) * ui_dpi
                    } else {
                        (r.w - size) / 2.0 + (if id == 103 { 0.5 * ui_dpi } else { 0.0 })
                    };
                    let box = kgpui::Rect { r.x + sx_off, r.y + (r.h - size) / 2.0, size, size };
                    let _ = scene.image_asset(if id == 2701 { details } else { host.viewport }, box, brand::icon(id, active, st.accent, st.dark), kgpui::Fit.Contain);
                }
            }
            if !smoke && st.session.active {
                paint_overlay_scrollbars(scene, tree, st, ui_dpi, false);
            }
            text_select::paint_highlights(tsel, text_select::highlight_context(st), scene, elements, tree, false);
            let paint_photo_lb = st.modal == chat_state::MODAL_ATTACHMENT && st.attachment_mid.len > 0 &&
                st.attachment_name.len > 0 && st.attachment_image && !st.choosing_avatar;
            if modal_cmds.len > 0 {
                if paint_photo_lb && preview.key != 0 {
                    // Paint full-viewport dark scrim first, then full-bleed zoom/pan image behind floating chrome
                    scene.commands.push(modal_cmds[0]);
                    for n in tree.nodes {
                        if n.id == 28006 {
                            let inset_x = 48.0 * ui_dpi;
                            let inset_y = 14.0 * ui_dpi;
                            let avail_w = if n.bounds.w > 2.0 * inset_x { n.bounds.w - 2.0 * inset_x } else { n.bounds.w };
                            let avail_h = if n.bounds.h > 2.0 * inset_y { n.bounds.h - 2.0 * inset_y } else { n.bounds.h };
                            let nat_w: f32 = preview.width * ui_dpi;
                            let nat_h: f32 = preview.height * ui_dpi;
                            var dw = avail_w;
                            var dh = avail_h;
                            if nat_w > 0.0 && nat_h > 0.0 {
                                let sx = avail_w / nat_w;
                                let sy = avail_h / nat_h;
                                var fit_s = if sx < sy { sx } else { sy };
                                if fit_s > 1.0 { fit_s = 1.0; }
                                dw = nat_w * fit_s;
                                dh = nat_h * fit_s;
                            }
                            let zf: f32 = st.photo_zoom / 100.0;
                            dw = dw * zf;
                            dh = dh * zf;
                            let dst = kgpui::Rect {
                                n.bounds.x + (n.bounds.w - dw) * 0.5 + st.photo_pan_x * ui_dpi,
                                n.bounds.y + (n.bounds.h - dh) * 0.5 + st.photo_pan_y * ui_dpi,
                                dw, dh,
                            };
                            let _ = scene.image_asset(host.viewport, dst, preview, kgpui::Fit.Contain);
                            break;
                        }
                    }
                    if modal_cmds.len > 1 { scene.commands.append(modal_cmds[1..]); }
                } else {
                    scene.commands.append(modal_cmds[..]);
                }
            }
            if any_modal {
                gallery::paint_people(media, st, wsc, scene, tree, host.viewport, popup, true);
                var modal_list_clip = kgpui::Rect { .. };
                for n in tree.nodes {
                    if n.id == 28606 || n.id == 27905 || n.id == 28806 || n.id == 28506 { modal_list_clip = n.bounds; }
                }
                for n in tree.nodes {
                    if n.id >= kchat_ui::IC_SLOT_BASE + 500000 && n.id < kchat_ui::IC_SLOT_BASE + 1000000 {
                        let serial = (n.id - kchat_ui::IC_SLOT_BASE) / 1000;
                        let ic_id = 900 + (n.id % 100);
                        let tmode = (n.id / 100) % 10;
                        let pal = theme::palette(st.dark, st.accent);
                        let col = if tmode == kchat_ui::IC_TINT_MUTED { pal.muted }
                            else if tmode == kchat_ui::IC_TINT_ACCENT { theme::accent_ink(st.accent, st.dark) }
                            else if tmode == kchat_ui::IC_TINT_WHITE { pal.on_primary }
                            else if tmode == kchat_ui::IC_TINT_DANGER { pal.danger }
                            else if tmode == kchat_ui::IC_TINT_GREEN { pal.green_ink }
                            else { pal.ink };
                        let sz = if n.bounds.w < n.bounds.h { n.bounds.w } else { n.bounds.h };
                        if sz > 2.0 {
                            let gbox = kgpui::Rect { n.bounds.x + (n.bounds.w - sz) * 0.5, n.bounds.y + (n.bounds.h - sz) * 0.5, sz, sz };
                            let clip = if serial >= 600 && modal_list_clip.w > 0 { modal_list_clip } else { host.viewport };
                            let g = brand::glyph(ic_id);
                            scene.draw(clip, gbox, col, kgpui::Paint.Asset { g.key, g.version });
                        }
                        continue;
                    }
                    if !paint_photo_lb && n.id == 28006 && preview.key != 0 {
                        let inset = 16 * ui_dpi;
                        let avail_w = if n.bounds.w > 2 * inset { n.bounds.w - 2 * inset } else { n.bounds.w };
                        let avail_h = if n.bounds.h > 2 * inset { n.bounds.h - 2 * inset } else { n.bounds.h };
                        let nat_w = preview.width * ui_dpi;
                        let nat_h = preview.height * ui_dpi;
                        var dw = avail_w;
                        var dh = avail_h;
                        if nat_w > 0 && nat_h > 0 && nat_w < avail_w && nat_h < avail_h {
                            dw = nat_w;
                            dh = nat_h;
                        }
                        let dst = kgpui::Rect { n.bounds.x + (n.bounds.w - dw) / 2, n.bounds.y + (n.bounds.h - dh) / 2, dw, dh };
                        let _ = scene.image_asset(n.bounds, dst, preview, kgpui::Fit.Contain);
                    }
                    if paint_photo_lb && (n.id == 28005 || n.id == 28031 || n.id == 28033 || n.id == 28034 || n.id == 28035 ||
                                          n.id == 28036 || n.id == 28037 || n.id == 28010) {
                        let icon_id: i64 = if n.id == 28005 { 920 }
                            else if n.id == 28031 { 921 }
                            else if n.id == 28033 { 922 }
                            else if n.id == 28034 { 923 }
                            else if n.id == 28035 { 924 }
                            else if n.id == 28036 { 917 }
                            else if n.id == 28037 { 909 }
                            else { 918 };
                        let sz = (if n.id == 28034 || n.id == 28035 { 18.0 }
                            else if n.id == 28005 || n.id == 28031 || n.id == 28033 { 14.0 }
                            else { 16.0 }) * ui_dpi;
                        let ibox = kgpui::Rect { n.bounds.x + (n.bounds.w - sz) * 0.5, n.bounds.y + (n.bounds.h - sz) * 0.5, sz, sz };
                        let _ = scene.image_asset(host.viewport, ibox, brand::icon(icon_id, false), kgpui::Fit.Contain);
                    }
                    if (!paint_photo_lb && n.id == 28005) || n.id == 27004 || n.id == 27903 || n.id == 27902 ||
                       n.id == 28504 || n.id == 28604 || n.id == 28804 || n.id == 28904 || n.id == 29704 {
                        let sz = (if n.id == 27902 { 10.0 } else { 14.0 }) * ui_dpi;
                        let cbox = kgpui::Rect { n.bounds.x + (n.bounds.w - sz) * 0.5, n.bounds.y + (n.bounds.h - sz) * 0.5, sz, sz };
                        let _ = scene.image_asset(host.viewport, cbox, brand::icon(920, !st.dark), kgpui::Fit.Contain);
                    }
                    if n.id >= 30500000 && n.id < 30600000 {
                        let cs = 11.5 * ui_dpi;
                        let cbox = kgpui::Rect { n.bounds.x + (n.bounds.w - cs) * 0.5, n.bounds.y + (n.bounds.h - cs) * 0.5, cs, cs };
                        let pal = theme::palette(st.dark, st.accent);
                        let g = brand::glyph(926);
                        scene.draw(host.viewport, cbox, pal.on_primary, kgpui::Paint.Asset { g.key, g.version });
                    }
                    if n.id == 27006 || n.id == 28012 || n.id == 28607 || n.id == 27901 {
                        let sz = 14.0 * ui_dpi;
                        let sbox = kgpui::Rect { n.bounds.x + 8.0 * ui_dpi, n.bounds.y + (n.bounds.h - sz) / 2.0, sz, sz };
                        let _ = scene.image_asset(host.viewport, sbox, brand::icon(202, false, st.accent, st.dark), kgpui::Fit.Contain);
                    }
                }
                if show_input_caret && in_modal_field && st.window_focused && kchat_ui::ui_motion.caret_on {
                    scene.draw(caret_clip, caret, theme::accent_color(st.accent, st.dark), kgpui::Paint.Fill { 0 });
                }
                text_select::paint_highlights(tsel, text_select::highlight_context(st), scene, elements, tree, true);
                if !smoke && st.session.active {
                    paint_overlay_scrollbars(scene, tree, st, ui_dpi, true);
                }
            }
            let drawn = emoji::paint(scene, icons[..], fonts);
            if smoke && st.faces_open && icons[0].key != 0 { assert(drawn >= 10); }
            if state_changed || smoke {
                assert(elements.describe_elements(tree, host.state, semantics));
            }
        }

        let presented_frame = host.dirty;
        if host.dirty || host.next_frame || smoke || capture_smoke {
            if capture_smoke && screen_cap::is_macos() { paint_capture_marker(scene, host.viewport); }
            assert(host.finish_frame(scene, images, 0, fonts));
        } else {
            // gfx retains the last framebuffer. Keep routing events and timers without
            // laying out the same glyphs or replaying the entire idle scene on the GPU.
            host.active = false;
        }
        if navigation_smoke {
            let stage = navigation_step % 4;
            if navigation_step > 0 {
                let expected = if stage == 1 { chat_state::NAV_CONTACTS } else if stage == 3 { chat_state::NAV_SETTINGS } else { chat_state::NAV_CHATS };
                assert(st.nav == expected);
            }
            if navigation_step == 40 { break; }
            let button: i64 = if stage == 0 { 103 } else if stage == 2 { 105 } else { 102 };
            if native_navigation && activation_frames < 12 {
                activation_frames += 1;
                host.dirty = true;
                if activation_frames == 12 {
                    navigation_smoke_test::native_click(native_window, tree, button, true);
                }
            } else {
                if native_navigation {
                    if navigation_step == 0 { assert(st.nav == chat_state::NAV_CHATS); }
                    navigation_smoke_test::native_click(native_window, tree, button, false);
                } else {
                    if navigation_step == 4 { assert(gfx::inject_focus(false)); }
                    if navigation_step == 8 { click_smoke_control(tree, 241); }
                    click_smoke_control(tree, button);
                }
                navigation_step += 1;
            }
        }
        if capture_smoke {
            // Exercise real hit testing and input routing, including the composer under the menu.
            if capture_step == 3 || capture_step == 6 || capture_step == 8 {
                assert(overlay_frames == 3 && !shot.active && st.modal == chat_state::MODAL_NONE);
                assert(st.screenshot_hide_window == (capture_step != 3));
                overlay_frames = 0;
                if capture_step == 8 { break; }
            }
            if capture_step == 0 || capture_step == 3 { click_smoke_control(tree, 24801); }
            if capture_step == 1 || capture_step == 4 {
                assert(st.screenshot_menu_open);
                click_smoke_control(tree, if capture_step == 1 { 24804 } else { 24805 });
            }
            if capture_step == 6 { click_smoke_control(tree, 248); }
            if capture_step == 2 || capture_step == 5 || capture_step == 7 { assert(trigger_screenshot); }
            capture_step += 1;
        }
        // Enforce tightened macOS traffic lights inside the 60dp ActivityBar after AppKit's first display/layout pass.
        if !smoke && native_window != 0 && (presented_frame || changed || evs.len > 0) {
            window_frame::position_buttons(native_window);
        }

        // 5) Offscreen GPU smoke verification (Auth -> Demo Chats -> Contacts -> Workspace -> Settings -> Dark mode)
        if smoke {
            let pixels = gfx::read_pixels(gfx::screen());
            let expected_len = (last_w as i64) * (last_h as i64) * 4;
            assert(pixels.len == expected_len);
            var dump_env: u8[>..] = [];
            if env("KCHAT_DUMP_FRAMES", dump_env) && dump_env[..] == "1" {
                let fpath = str("/tmp/kchat_frame_", smoke_frame, ".rgba");
                let _ = write_file(fpath[..], pixels[..]);
            }
            if smoke_frame == 0 {
                // Verify Auth screen rendered obsidian cosmic wallpaper
                assert(pixels[0] < 40 && pixels[1] < 40 && pixels[2] < 45);
                // If kact backend is running, verify live server health & org resolution from the client
                var srv_env: u8[>..] = [];
                let _ = env("KCHAT_REQUIRE_LIVE", srv_env);
                if srv_env[..] == "1" {
                    assert(chat_state::check_server_health(st));
                }
                chat_state::seed_demo_state(st);
                st.dark = true;
                st.nav = chat_state::NAV_CHATS;
                st.faces_open = true;
                st.recent_faces.append([60, 61, 20, 54, 62]);
                st.in_composer.append("你好🙂👍");
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, kchat_ui::FLD_COMPOSER, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 1 {
                st.faces_open = false;
                st.nav = chat_state::NAV_CONTACTS;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 2 {
                st.dark = false;
                st.nav = chat_state::NAV_CHATS;
                st.has_active_conv = false;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 3 {
                st.has_active_conv = true;
                st.nav = chat_state::NAV_SETTINGS;
                st.dark = true;
                st.accent = theme::ACCENT_BLUE;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 4 {
                // Verify the KStack dark ActivityBar rail at (6, 6) (#171b22)
                let off = 4 * (6 * (last_w as i64) + 6);
                assert(pixels[off] == 23 && pixels[off + 1] == 27 && pixels[off + 2] == 34);
                st.nav = chat_state::NAV_CHATS;
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_START_GROUP));
                assert(kchat_ui::handle_text_input(st, active_field, "产品讨论组"));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 5 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_CREATE_GRP));
                st.inspector_open = true;
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MEMBERS));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PICK_BASE + 1));
                assert(kchat_ui::handle_text_input(st, active_field, "明天几点开会？"));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEND_MSG));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIND));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 6 {
                st.modal = chat_state::MODAL_ATTACHMENT;
                assert(chat_state::browse_files(st, "assets"));
                for i in st.file_entries.len {
                    if st.file_entries[i].name[..] == "kchat-flat-128.png" { assert(chat_state::stage_attachment(st, i)); break; }
                }
                assert(st.attachment_image);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 7 {
                assert(preview.key != 0 && preview.width == 128);
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MODAL_CLOSE));
                var person = st.friends[0];
                chat_state::set128(person.nickname, "林晓蓝");
                chat_state::set128(person.user_id, "sky");
                chat_state::set128(person.account, "sky.lin");
                st.requests.push(person);
                chat_state::set128(person.nickname, "陈小紫");
                chat_state::set128(person.user_id, "iris");
                chat_state::set128(person.account, "iris.chen");
                person.outgoing = true;
                st.requests.push(person);
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_INBOX));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 8 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACCEPT_BASE));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 9 {
                st.nav = chat_state::NAV_CHATS;
                st.in_composer.clear();
                st.toast_text.clear();
                st.conversations[1].undisturb = true;
                active_field = kchat_ui::FLD_COMPOSER;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 10 {
                chat_state::seed_demo_state(st);
                st.inspector_open = false;
                st.finding = false;
                st.conversations[0].unread_count = 0;
                st.conversations[1].undisturb = true;
                st.in_composer.clear();
                st.drafts.clear();
                st.reactions.clear();
                st.dark = true;
                st.nav = chat_state::NAV_CHATS;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 11 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_QUICK));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 12 || smoke_frame == 13 {
                st.quick_open = false;
                let anchor: i64 = if smoke_frame == 12 { 1000000010 } else { 100017 };
                var hit = false;
                for n in tree.nodes {
                    if n.id == anchor {
                        hit = kchat_ui::context_at(st, tree, n.bounds.x + n.bounds.w * 0.65, n.bounds.y + n.bounds.h / 2, ui_dpi);
                        break;
                    }
                }
                assert(hit);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 14 {
                kchat_ui::dismiss_context(st);
                var doc = chat_state::ChatMessage { file_size: 2780061, msg_time: st.messages[1].msg_time + 60000, is_send: true, .. };
                doc.conv_target = st.active_target;
                chat_state::set128(doc.msg_id, "demo-document");
                chat_state::set64(doc.msg_type, message::MSG_FILE);
                chat_state::set128(doc.file_name, "KChat-桌面端交互设计稿-v2.pdf");
                chat_state::set512(doc.file_url, "attachment:demo-document");
                st.messages.push(doc);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 15 {
                // Both sides of the card edge must meet at the center of the outgoing tail.
                let scale = ui_dpi as! i64;
                var doc_box = kgpui::Rect { .. };
                let doc_nid = 100001 + 16 * (st.messages.len - 1);
                for n in tree.nodes {
                    if n.id == doc_nid { doc_box = n.bounds; break; }
                }
                assert(doc_box.w > 0 && doc_box.h > 0);
                let edge = (doc_box.x + doc_box.w) as! i64;
                let y = (doc_box.y + 18 * ui_dpi) as! i64;
                for dx in [1, 2, 3] {
                    let offset = 4 * (y * (last_w as i64) + edge + dx * scale);
                    assert(pixels[offset] == 56 && pixels[offset + 1] == 56 && pixels[offset + 2] == 56);
                }
                // Share the preceding test view as a landscape picture, using
                // the normal reply, texture and clipping path without a window.
                let width = last_w as i64;
                let height = width * 9 / 16;
                thumbnail::build(pixels[..4 * width * height], width, height, false, st.media_bytes);
                var photo = chat_state::ChatMessage { is_send: true, photo_w: 384, photo_h: 216, .. };
                photo.conv_target = st.active_target;
                photo.msg_time = st.messages[st.messages.len - 1].msg_time + 60000;
                chat_state::set128(photo.msg_id, "demo-photo");
                chat_state::set64(photo.msg_type, message::MSG_IMG);
                chat_state::set128(photo.file_name, "chat.png");
                chat_state::set512(photo.file_url, "attachment:demo-photo");
                st.messages.push(photo);
                media.serial += 1;
                assert(media_queue::register(st.media_requests, photo.msg_id[..], "", "media:photo", media.serial, 0));
                st.media_requests[0].ready = true;
                st.media_requests[0].size = st.media_bytes.len;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 16 {
                assert(media.entries.len == 1 && media.entries[0].asset.width == 384);
                chat_state::set512(st.session.avatar, "portrait:0123456789abcdef0123456789abcdef");
                thumbnail::build(logo_pixels[..], lw, lh, true, st.media_bytes);
                media.serial += 1;
                assert(media_queue::register(st.media_requests, st.session.user_id[..], st.session.avatar[..], "media:avatar", media.serial, 0));
                st.media_requests[0].ready = true;
                st.media_requests[0].size = st.media_bytes.len;
                host.dirty = true;
            } else if smoke_frame == 17 {
                assert(media.entries.len == 2 && media.entries[1].asset.width == 128);
                var found = false;
                for n in tree.nodes {
                    if n.id != 100001 + 16 * (st.messages.len - 1) { continue; }
                    let b = n.bounds;
                    assert(b.w == 247 * ui_dpi && b.h > 138 * ui_dpi && b.h < 140 * ui_dpi);
                    assert(b.x + b.w == last_w - 70 * ui_dpi);
                    let at = 4 * (((b.y + 18 * ui_dpi) as! i64) * (last_w as i64) + ((b.x + b.w + 30 * ui_dpi) as! i64));
                    assert(pixels[at + 2] > pixels[at] + 20 || pixels[at + 2] > 200);
                    found = true;
                }
                assert(found);
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIND));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 18 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIND_TAB + 1));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 19 {
                var seen = false;
                for n in tree.nodes {
                    if n.id != 6300000000 + st.messages.len - 1 { continue; }
                    assert(n.bounds.w == n.bounds.h && n.bounds.w > 88 * ui_dpi);
                    seen = true;
                }
                assert(seen);
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIND_TAB + 2));
                assert(kchat_ui::handle_text_input(st, active_field, "pdf"));
                assert(kchat_ui::history_match(st, st.messages[st.messages.len - 2]));
                assert(!kchat_ui::history_match(st, st.messages[st.messages.len - 1]));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_LOCATE + st.messages.len - 2));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 20 {
                assert(!st.jump_pending && st.located[..] == "demo-document");
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_RESULTS));
                assert(st.find_query[..] == "pdf" && st.find_tab == 2);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 21 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIND));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CONTACTS));
                if st.contacts_tab != chat_state::TAB_GROUPS {
                    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CTAB_BASE + chat_state::TAB_GROUPS));
                }
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_DIRECTORY_BASE));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 22 {
                var tiles: i64 = 0;
                for n in tree.nodes {
                    if n.id >= 5020000000 && n.id < 5020000010 { tiles += 1; }
                }
                assert(tiles == 4);
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS));
                var contact = st.friends[0];
                contact.user_id = "sky";
                contact.nickname = "林晓蓝";
                contact.display_name = "小蓝";
                st.friends.push(contact);
                var team = st.groups[0];
                team.group_id = "blue_team";
                team.group_name = "蓝色设计小组";
                st.groups.push(team);
                active_field = kchat_ui::FLD_SEARCH;
                st.in_search = "蓝";
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 23 {
                assert(kchat_ui::first_chat_result(st) == kchat_ui::ACT_FRIEND_CHAT_BASE + st.friends.len - 1);
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_SETTINGS));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PREFERENCES + 2));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 24 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PREFERENCES + 1));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 25 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PREFERENCES + 3));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 26 {
                chat_state::seed_demo_state(st);
                st.nav = chat_state::NAV_CHATS;
                st.dark = true;
                st.finding = false;
                st.inspector_open = true;
                st.in_search.clear();
                st.in_composer.clear();
                active_field = kchat_ui::FLD_COMPOSER;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 27 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_INSPECTOR));
                assert(kchat_ui::handle_text_input(st, active_field, "好的，下午见！"));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 28 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OPEN_CMD));
                st.in_search = "发版";
                st.lookup_term = st.in_search;
                st.lookup_hits.push(st.messages[2]);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 29 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_LOOKUP));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 30 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIND));
                for face in st.groups[0].faces {
                    st.group_members.push(api_client::UserItem { user_id: face.uid, nickname: face.name, .. });
                }
                st.group_announce = "周五下午三点同步本周进度";
                st.in_announcement = st.group_announce;
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_INSPECTOR));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 31 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_INSPECTOR));
                assert(kchat_ui::handle_text_input(st, active_field, "@"));
                // The first keyboard step selects the first member row after @所有人.
                assert(kchat_ui::move_mention(st, 1));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 32 {
                assert(kchat_ui::choose_mention(st));
                assert(st.in_composer[..] == "@林晓蓝 ");
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CONTACTS));
                st.contacts_tab = chat_state::TAB_FRIENDS;
                st.directory_query.clear();
                for member in st.group_members {
                    if member.user_id[..] == "iris" || member.user_id[..] == "sky" { st.friends.push(member); }
                }
                st.friends[1].account = "sky.lin";
                st.friends[1].display_name = "小蓝";
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_DIRECTORY_BASE + 1));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 33 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CTAB_BASE + 1));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_DIRECTORY_BASE));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 34 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_FWD_BASE + 2));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PICK_BASE + 2));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 35 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MODAL_CLOSE));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIND));
                assert(kchat_ui::move_history(st, 1));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 36 {
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_FIND));
                var board = macos::Pasteboard { .. };
                var item = kgpui::ClipboardItem { .. };
                var text: u8[>..] = [];
                assert(item.add_entry(kgpui::ClipboardKind.Png, embed_file("assets/kchat-flat-128.png")));
                if macos::load_appkit() {
                    assert(board.open(macos::BoardKind.Private));
                    assert(board.write_item(item));
                    assert(paste_from_board(st, active_field, board, text));
                    board.close();
                } else { assert(kchat_ui::paste_image(st, active_field, item)); }
                assert(st.modal == chat_state::MODAL_NONE && active_field == kchat_ui::FLD_COMPOSER);
                assert(chat_state::draft_attachment_count(st) == 1);
                let pending = chat_state::draft_attachment_index(st, 0);
                assert(pending >= 0 && chat_state::draft_attachment_bytes(st, pending) == item.bytes[..]);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 37 {
                let pending = chat_state::draft_attachment_index(st, 0);
                assert(pending >= 0 && pending < 32 && draft_versions[pending] != 0);
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_REMOVE_DRAFT_FILE + pending));
                assert(st.in_composer[..] == "@林晓蓝 " && !st.attachment_pasted && st.attachment_bytes.len == 0);
                assert(kchat_ui::handle_text_input(st, active_field, "明天见！\n时间定在下午三点"));
                for j in 4 { composer::move_cursor(st, false, false, true); }
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 38 {
                assert(kchat_ui::handle_text_input(st, active_field, "上午十点"));
                assert(st.in_composer[..] == "@林晓蓝 明天见！\n时间定在上午十点" && st.mentions.len == 1);
                // Frame 39: Settings Page 4 (Notifications & Privacy + Blocked Users)
                var bu = api_client::UserItem { .. };
                chat_state::set128(bu.user_id, "blocked_demo_1");
                chat_state::set128(bu.nickname, "广告机器人");
                st.blocked_users.clear();
                st.blocked_users.push(bu);
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_SETTINGS));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PREF_PRIVACY));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 39 {
                // Frame 40: Settings Page 5 (Network & Storage + Feedback)
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_PREF_NETWORK));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 40 {
                // Frame 41: Group Announcement Banner + Read Detail Modal
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS));
                st.read_detail_cnt = 2;
                st.read_detail_mem = 4;
                st.read_users.clear();
                st.unread_users.clear();
                var ru1 = protocol::UserInfoPb { .. };
                chat_state::set128(ru1.user_id, "sky");
                chat_state::set128(ru1.nickname, "林晓蓝");
                st.read_users.push(ru1);
                var ru2 = protocol::UserInfoPb { .. };
                chat_state::set128(ru2.user_id, "iris");
                chat_state::set128(ru2.nickname, "陈小紫");
                st.read_users.push(ru2);
                var uu1 = protocol::UserInfoPb { .. };
                chat_state::set128(uu1.user_id, "leo");
                chat_state::set128(uu1.nickname, "李明远");
                st.unread_users.push(uu1);
                st.modal = chat_state::MODAL_READ_DETAIL;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 41 {
                // Frame 42: Favorites Modal
                st.favorites.clear();
                var f1 = protocol::FavoriteMsgPb { created_time: ws_client::now_ms(), .. };
                chat_state::set128(f1.msg.msg_id, "msg-demo-1");
                chat_state::set128(f1.msg.target_id, st.active_target[..]);
                f1.msg.channel_type = st.active_ch_type;
                chat_state::set128(f1.msg.sender_name, "林晓蓝");
                chat_state::set64(f1.msg.msg_type, message::MSG_TEXT);
                chat_state::set4096(f1.msg.msg_content, "{\"content\":\"KChat v0.2 发布清单已就绪\"}");
                f1.msg.msg_time = ws_client::now_ms();
                st.favorites.push(f1);
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OPEN_FAVORITES));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 42 {
                // Frame 43: Violet Accent + Multi-emoji reactions + URL pill + Read status
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MODAL_CLOSE));
                st.accent = theme::ACCENT_VIOLET;
                st.dark = true;
                var link_msg = chat_state::ChatMessage { channel_type: st.active_ch_type, msg_time: ws_client::now_ms(), is_send: true, is_read: true, .. };
                link_msg.conv_target = st.active_target;
                chat_state::set128(link_msg.msg_id, "demo-link-msg");
                chat_state::set64(link_msg.msg_type, message::MSG_TEXT);
                link_msg.text = "查看架构文档 https://kense.ai/docs/kchat 欢迎反馈";
                st.messages.push(link_msg);
                st.reactions.push(chat_state::ReactionEntry { msg_id: link_msg.msg_id, emoji: "+1", user_id: st.session.user_id });
                st.reactions.push(chat_state::ReactionEntry { msg_id: link_msg.msg_id, emoji: "heart", user_id: "sky" });
                st.reactions.push(chat_state::ReactionEntry { msg_id: link_msg.msg_id, emoji: "tada", user_id: "iris" });
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 43 {
                // Frame 44: Teal Accent in Light mode
                st.accent = theme::ACCENT_TEAL;
                st.dark = false;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 44 {
                // Frame 45: Grouped DM messages + inline code + fenced code block + date pill + unread divider
                chat_state::seed_demo_state(st);
                st.dark = true;
                st.accent = theme::ACCENT_BLUE;
                st.nav = chat_state::NAV_CHATS;
                st.font_size_level = 1;
                st.compact_density = false;
                st.unread_divider_seq = 2;
                st.unread_divider_count = 3;
                var gm1 = chat_state::ChatMessage { channel_type: 1, msg_time: 1730000020000, is_send: true, is_read: true, .. };
                chat_state::set128(gm1.conv_target, "bob");
                chat_state::set128(gm1.msg_id, "demo-grp-1");
                chat_state::set128(gm1.sender_id, "alice");
                chat_state::set128(gm1.sender_name, "Alice");
                chat_state::set64(gm1.msg_type, message::MSG_TEXT);
                gm1.text.append("第二条连续发送，带行内 `k check --locked` 和 @Bob 提醒。");
                st.messages.push(gm1);
                var gm2 = chat_state::ChatMessage { channel_type: 1, msg_time: 1730000030000, is_send: false, .. };
                chat_state::set128(gm2.conv_target, "bob");
                chat_state::set128(gm2.msg_id, "demo-code-1");
                chat_state::set128(gm2.sender_id, "bob");
                chat_state::set128(gm2.sender_name, "Bob");
                chat_state::set64(gm2.msg_type, message::MSG_TEXT);
                gm2.text.append("```k\n// Pure-K greeting\nfn hello(count: i64) -> bool {\n    print(\"KChat Pure-K!\");\n    return count > 0;\n}\n```");
                st.messages.push(gm2);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 45 {
                // Frame 46: Group chat with kchat:sys pill + kchat:merge card + @me sidebar badge
                st.unread_divider_count = 0;
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SELECT_CONV_BASE + 1));
                st.conversations[0].mention_type = 2;
                st.conversations[0].unread_count = 2;
                var sysm = chat_state::ChatMessage { channel_type: 2, msg_time: 1729999910000, is_send: false, .. };
                chat_state::set128(sysm.conv_target, "grp_core");
                chat_state::set128(sysm.msg_id, "demo-sys-1");
                chat_state::set64(sysm.msg_type, message::MSG_SYS);
                sysm.text.append("Alice 邀请了 林晓蓝 加入群聊");
                st.messages.push(sysm);
                var mm = chat_state::ChatMessage { channel_type: 2, msg_time: 1729999920000, is_send: true, is_read: true, .. };
                chat_state::set128(mm.conv_target, "grp_core");
                chat_state::set128(mm.msg_id, "demo-merge-1");
                chat_state::set128(mm.sender_id, "alice");
                chat_state::set128(mm.sender_name, "Alice");
                chat_state::set64(mm.msg_type, message::MSG_MERGE);
                chat_state::set4096(mm.raw_content, "{\"title\":\"Kense Core 的聊天记录\",\"preview\":[\"Bob: Kense Core 本周可以发版。\",\"Alice: 已完成端到端验收。\"],\"count\":2}");
                mm.text.append("Kense Core 的聊天记录\nBob: Kense Core 本周可以发版。\nAlice: 已完成端到端验收。");
                st.messages.push(mm);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 46 {
                // Frame 47: MODAL_MERGED open showing merged chat history
                chat_state::set128(st.merged_title, "Kense Core 的聊天记录");
                st.merged_msgs.clear();
                var cm1 = chat_state::ChatMessage { channel_type: 2, msg_time: 1729999900000, .. };
                chat_state::set128(cm1.sender_name, "Bob");
                cm1.text.append("Kense Core 本周可以发版。");
                st.merged_msgs.push(cm1);
                var cm2 = chat_state::ChatMessage { channel_type: 2, msg_time: 1729999915000, is_send: true, .. };
                chat_state::set128(cm2.sender_name, "Alice");
                cm2.text.append("已完成端到端验收与形式化验证。");
                st.merged_msgs.push(cm2);
                st.modal = chat_state::MODAL_MERGED;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 47 {
                // Frame 48: Multi-select mode active with checkboxes + batch action bar
                st.modal = chat_state::MODAL_NONE;
                st.multi_select = true;
                st.selected_mids.clear();
                chat_state::toggle_select_msg(st, "msg-demo-3");
                chat_state::toggle_select_msg(st, "demo-merge-1");
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 48 {
                // Frame 49: Reaction Detail modal open
                st.multi_select = false;
                st.selected_mids.clear();
                chat_state::set128(st.react_detail_mid, "msg-demo-3");
                st.reactions.clear();
                st.reactions.push(chat_state::ReactionEntry { msg_id: "msg-demo-3", emoji: "+1", user_id: "alice", nickname: "Alice" });
                st.reactions.push(chat_state::ReactionEntry { msg_id: "msg-demo-3", emoji: "+1", user_id: "bob", nickname: "Bob" });
                st.reactions.push(chat_state::ReactionEntry { msg_id: "msg-demo-3", emoji: "heart", user_id: "sky", nickname: "林晓蓝" });
                st.modal = chat_state::MODAL_REACT_DETAIL;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 49 {
                // Frame 50: Group Inspector with Group Avatar + My Group Nickname + Member Grid + fixed left(sidebar) scrim
                st.modal = chat_state::MODAL_NONE;
                st.group_role = 2;
                st.group_members.clear();
                var m_own = api_client::UserItem { role: 2, .. };
                chat_state::set128(m_own.user_id, "alice"); chat_state::set128(m_own.nickname, "Alice"); chat_state::set128(m_own.display_name, "架构师 Alice");
                st.group_members.push(m_own);
                var m_adm = api_client::UserItem { role: 1, .. };
                chat_state::set128(m_adm.user_id, "bob"); chat_state::set128(m_adm.nickname, "Bob");
                st.group_members.push(m_adm);
                var m_mem = api_client::UserItem { role: 0, is_mute: true, mute_until: ws_client::now_ms() + 3600000, .. };
                chat_state::set128(m_mem.user_id, "sky"); chat_state::set128(m_mem.nickname, "林晓蓝");
                st.group_members.push(m_mem);
                chat_state::set64(st.in_group_nick, "架构师 Alice");
                st.inspector_open = true;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 50 {
                // Frame 51: Group Members modal showing per-member Mute badge/button + Owner/Admin actions
                st.inspector_open = false;
                st.modal = chat_state::MODAL_MEMBERS;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 51 {
                // Frame 52: Activity timeline, source filters and external-link affordance
                st.modal = chat_state::MODAL_NONE;
                st.nav = chat_state::NAV_ACTIVITY;
                st.activity_filter = 0;
                st.activity_loading = false;
                st.activity_error.clear();
                st.activity_items.clear();
                st.activity_items.push(activity::make_item("GitHub", "feat: refresh the Activity timeline", "A compact timeline keeps product and engineering updates easy to scan.", "https://github.com/kense-labs/kchat", "2 min ago", "kense-labs"));
                st.activity_items.push(activity::make_item("X", "KChat community update", "A second source demonstrates local filtering without another network request.", "https://x.com", "12 min ago", "KChat"));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACTIVITY_FILTER_GITHUB));
                assert(st.activity_filter == 1);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACTIVITY_FILTER_ALL));
                assert(st.activity_filter == 0);
                host.dirty = true;
            } else if smoke_frame == 52 {
                // Frame 53: Settings 2.0 General (Auto/Dark/Light + Font Size Large + Compact density)
                st.nav = chat_state::NAV_SETTINGS;
                st.settings_page = 2;
                st.theme_mode = 0;
                st.dark = true;
                st.font_size_level = 2;
                st.compact_density = true;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 53 {
                // Frame 54: Settings 2.0 Wallet & Active Sessions list (with Revoke buttons)
                st.font_size_level = 1;
                st.compact_density = false;
                st.settings_page = 1;
                st.sessions.clear();
                var s1 = api_client::SessionItem { created_time: ws_client::now_ms() - 600000, last_active_ms: ws_client::now_ms(), is_current: true, .. };
                chat_state::set64(s1.session_id, "sess-cur-1"); chat_state::set64(s1.device_id, "mac-01"); chat_state::set128(s1.label, "MacBook Pro (本机)"); s1.platform = "macOS";
                st.sessions.push(s1);
                var s2 = api_client::SessionItem { created_time: ws_client::now_ms() - 7200000, last_active_ms: ws_client::now_ms() - 300000, is_current: false, .. };
                chat_state::set64(s2.session_id, "sess-other-2"); chat_state::set64(s2.device_id, "mac-02"); chat_state::set128(s2.label, "Mac Studio · Office"); s2.platform = "macOS";
                st.sessions.push(s2);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 54 {
                // Frame 55: Settings 2.0 Notifications & Privacy (5 switches + sound picker)
                st.settings_page = 4;
                st.notify_mention_only = true;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 55 {
                // Frame 56: Settings 2.0 Network & Storage + Language + Voice + About (all 9 categorized pages)
                st.settings_page = 6;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                st.settings_page = 7;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                st.settings_page = 8;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                st.settings_page = 5;
                st.ws_rtt_ms = 14;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 56 {
                // Frame 57: Light mode chat with Rose accent (active icon tint + zero blue/red leaks)
                st.nav = chat_state::NAV_CHATS;
                st.dark = false;
                st.theme_mode = 2;
                st.accent = theme::ACCENT_ROSE;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 57 {
                // Frame 58: Emoji picker open (verifying zero ConvSidebar overlap)
                st.dark = true;
                st.theme_mode = 1;
                st.accent = theme::ACCENT_BLUE;
                st.faces_open = true;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, kchat_ui::FLD_COMPOSER, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 58 {
                // Frame 59: Read Detail modal (verifying denominator excludes sender: 2/3)
                st.faces_open = false;
                st.read_detail_cnt = 2;
                st.read_detail_mem = 4;
                st.modal = chat_state::MODAL_READ_DETAIL;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 59 {
                // Frame 60: Auth screen with top-right Service API Settings popover open
                st.modal = chat_state::MODAL_NONE;
                st.session.active = false;
                st.show_server_cfg = true;
                chat_state::apply_health_result(st, true);
                active_field = kchat_ui::FLD_SERVER;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 60 {
                // Frame 61: Contacts Add Contact right-pane search form + Back button
                st.session.active = true;
                st.show_server_cfg = false;
                st.dark = false;
                st.theme_mode = 2;
                st.accent = theme::ACCENT_BLUE;
                assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ADD_CONTACT));
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 61 {
                // Frame 62: Light mode — ActivityBar Update Available above Settings + Anchored Popover
                st.reduced_motion = true;
                st.nav = chat_state::NAV_CHATS;
                st.dark = false;
                st.theme_mode = 2;
                st.accent = theme::ACCENT_BLUE;
                st.update_state = chat_state::UPD_AVAILABLE;
                st.update_popover_open = true;
                st.update_release.has_update = true;
                st.update_release.latest_version.clear(); st.update_release.latest_version.append("0.2.6");
                st.update_release.asset_name.clear(); st.update_release.asset_name.append("KChat-v0.2.6-darwin-arm64.tar.gz");
                st.update_release.asset_size = 6352413;
                st.update_release.notes.clear();
                st.update_release.notes.append("• ActivityBar 设置上方独立更新入口与浮层\n• 32KB 流式下载进度、速率与字节遥测\n• 服务端单飞缓存锁与每日热备");
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 62 {
                // Frame 63: Light mode — Live Streaming Download Progress (58%, 3.7 MB / 6.1 MB · 4.2 MB/s)
                st.update_state = chat_state::UPD_DOWNLOADING;
                st.update_progress_pct = 58;
                st.update_downloaded_bytes = 3684400;
                st.update_total_bytes = 6352413;
                st.update_speed_bps = 4404019;
                chat_state::set256(st.update_status_msg, "正在下载 KChat v0.2.6…");
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 63 {
                // Frame 64: Light mode — Ready to Restart (emerald ActivityBar icon + Restart popover)
                st.update_state = chat_state::UPD_READY_RESTART;
                st.update_progress_pct = 100;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 64 {
                // Frame 65: Dark mode — Live Streaming Download Progress in Obsidian Dark theme
                st.dark = true;
                st.theme_mode = 1;
                st.update_state = chat_state::UPD_DOWNLOADING;
                st.update_progress_pct = 64;
                st.update_downloaded_bytes = 4065544;
                st.update_total_bytes = 6352413;
                st.update_speed_bps = 5138022;
                chat_state::set256(st.update_status_msg, "正在下载 KChat v0.2.6…");
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 65 || smoke_frame == 66 {
                st.update_popover_open = false;
                st.modal = chat_state::MODAL_NONE;
                st.nav = chat_state::NAV_SETTINGS;
                st.settings_page = if smoke_frame == 65 { 8 } else { 7 };
                st.dark = smoke_frame == 66;
                st.theme_mode = if st.dark { 1 } else { 2 };
                st.voice_cli_ready = false;
                st.voice_dl_idx = voice::MODEL_BASE;
                st.voice_dl_total = voice::model_size(voice::MODEL_BASE);
                st.voice_dl_done = st.voice_dl_total / 2;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 67 {
                // Frame 68: KCode Work Page — Light mode (KChat-fused flush sidebar + rich chat bubbles + Markdown code)
                st.nav = chat_state::NAV_KCODE;
                st.dark = false;
                st.theme_mode = 2;
                st.zh = true;
                active_field = kcode_work_ui::FLD_CHAT_INPUT;
                kcode_workbench::ensure_initialized(kcode_workbench::g_wb, true);
                kcode_workbench::g_wb.env.harnesses[0].available = true;
                kcode_workbench::g_wb.env.harnesses[1].available = true;
                kcode_workbench::g_wb.env.k_available = true;
                kcode_workbench::g_wb.env.k_lsp_available = true;
                kcode_workbench::g_wb.settings_open = false;
                kcode_workbench::g_wb.inspector_open = false;
                kcode_workbench::g_wb.split_chat_open = false;
                let s0 = kcode_workbench::g_wb.active_session;
                if s0 >= 0 && s0 < kcode_workbench::g_wb.sessions.len {
                    kcode_model::copy128(kcode_workbench::g_wb.sessions[s0].title, "纯 K 重构 KCode 工作区");
                    kcode_workbench::g_wb.sessions[s0].goal_enabled = true;
                    kcode_workbench::g_wb.sessions[s0].input_tokens = 24930;
                    kcode_workbench::g_wb.sessions[s0].output_tokens = 1420;
                    let sid0 = kcode_workbench::g_wb.sessions[s0].id;
                    kcode_workbench::push_transcript_item(kcode_workbench::g_wb, sid0[..], kcode_model::ROLE_USER, "", "", kcode_model::TOOL_OK,
                        "请帮我检查 kcode_model.k 的形式化验证合约并运行 k verify。", 1000);
                    kcode_workbench::push_transcript_item(kcode_workbench::g_wb, sid0[..], kcode_model::ROLE_TOOL, "Bash",
                        "k verify --locked --offline src/domain/kcode_model.k --solver builtin --stats", kcode_model::TOOL_OK, "", 1001);
                kcode_workbench::push_transcript_item(kcode_workbench::g_wb, sid0[..], kcode_model::ROLE_ASSISTANT, "", "", kcode_model::TOOL_OK,
                    "已完成 `kcode_model.k` 全面检查，所有 SMT 合约均已通过（unknown=0, failed=0）：\n```k\nfn next_billet_override(current: i32) -> i32\n    requires valid: current == HARNESS_AUTO || (current >= 0 && current < HARNESS_COUNT)\n    ensures still_valid: result == HARNESS_AUTO || (result >= 0 && result < HARNESS_COUNT)\n    ensures changes: result != current\n```\n可继续点击右上角「检查器」查看 Git Diff、文件、PTY 终端与 K 验证。", 1002);
                }
                if kcode_workbench::new_session(kcode_workbench::g_wb, kcode_model::HARNESS_CODEX) {
                    let s1 = kcode_workbench::g_wb.active_session;
                    if s1 >= 0 && s1 < kcode_workbench::g_wb.sessions.len {
                        kcode_model::copy128(kcode_workbench::g_wb.sessions[s1].title, "[B] Assault · 修复 PTY 跨平台适配");
                        kcode_workbench::g_wb.sessions[s1].running = true;
                        let sid1 = kcode_workbench::g_wb.sessions[s1].id;
                        kcode_workbench::push_transcript_item(kcode_workbench::g_wb, sid1[..], kcode_model::ROLE_USER, "", "", kcode_model::TOOL_OK,
                            "使用 ffi::dlsym 动态解析 __ioctl / ioctl 以兼容 Linux 与 macOS。", 1003);
                        kcode_workbench::push_transcript_item(kcode_workbench::g_wb, sid1[..], kcode_model::ROLE_ASSISTANT, "", "", kcode_model::TOOL_OK,
                            "已将 `kcode_pty.k` 切换为动态 `ffi::dlsym` 解析，并在 `kcode_workbench_test` 中通过了实时终端尺寸调整测试。", 1004);
                    }
                }
                kcode_workbench::g_wb.active_session = s0;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 68 {
                // Capture Work Light PNG if KCHAT_WORK_SHOT_DIR is set, then render Work Dark mode
                var shot_dir: u8[>..] = [];
                if env("KCHAT_WORK_SHOT_DIR", shot_dir) && shot_dir.len > 0 {
                    let _ = make_dir_all(shot_dir[..]);
                    var png: u8[>..] = [];
                    if media_io::encode_png_fast(pixels[..], last_w as i64, last_h as i64, png) {
                        let _ = write_file(str(shot_dir[..], "/work_light.png"), png[..]);
                    }
                }
                st.dark = true;
                st.theme_mode = 1;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 69 {
                // Capture Work Dark PNG, then render Split Pane + Live Approval Card + Inspector Drawer
                var shot_dir: u8[>..] = [];
                if env("KCHAT_WORK_SHOT_DIR", shot_dir) && shot_dir.len > 0 {
                    var png: u8[>..] = [];
                    if media_io::encode_png_fast(pixels[..], last_w as i64, last_h as i64, png) {
                        let _ = write_file(str(shot_dir[..], "/work_dark.png"), png[..]);
                    }
                }
                let _ = kcode_workbench::toggle_split_chat(kcode_workbench::g_wb);
                kcode_workbench::g_wb.inspector_open = true;
                kcode_workbench::g_wb.inspector_tab = kcode_model::TAB_GIT;
                kcode_workbench::g_wb.git_subtab = kcode_model::GIT_TAB_CHANGES;
                var ch = kcode_model::GitChange { unstaged: true, .. };
                kcode_model::copy8(ch.status, " M");
                kcode_model::copy512(ch.path, "src/infrastructure/kcode_pty.k");
                kcode_workbench::g_wb.git_changes.push(ch);
                kcode_workbench::g_wb.git_diff_text.clear();
                kcode_workbench::g_wb.git_diff_text.append("@@ -42,1 +42,3 @@\n-extern fn c_ioctl_ws_raw = \"__ioctl\";\n+extern ptr fn call_ioctl_ws(fp: u64, fd: i32, req: u64, ws: WinSize&) -> i32;\n");
                let s0 = kcode_workbench::g_wb.active_session;
                if s0 >= 0 && s0 < kcode_workbench::g_wb.sessions.len {
                    var ap = kcode_model::PendingApproval { state: kcode_model::APPROVAL_PENDING, .. };
                    kcode_model::copy64(ap.session_id, kcode_workbench::g_wb.sessions[s0].id[..]);
                    kcode_model::copy128(ap.request_id, "req-smoke-1");
                    kcode_model::copy64(ap.tool_name, "Bash");
                    kcode_model::copy256(ap.tool_summary, "k test kcode_workbench_test.k");
                    kcode_workbench::g_wb.approvals.push(ap);
                    kcode_workbench::g_wb.sessions[s0].has_approval = true;
                }
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 70 {
                // Capture Work Split+Drawer PNG, then render KCode Settings (Orchestration) in Light mode
                var shot_dir: u8[>..] = [];
                if env("KCHAT_WORK_SHOT_DIR", shot_dir) && shot_dir.len > 0 {
                    var png: u8[>..] = [];
                    if media_io::encode_png_fast(pixels[..], last_w as i64, last_h as i64, png) {
                        let _ = write_file(str(shot_dir[..], "/work_split_drawer.png"), png[..]);
                    }
                }
                st.dark = false;
                st.theme_mode = 2;
                kcode_workbench::g_wb.inspector_open = false;
                kcode_workbench::g_wb.settings_open = true;
                kcode_workbench::g_wb.settings_tab = kcode_model::SET_TAB_ORCHESTRATION;
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 71 {
                var shot_dir: u8[>..] = [];
                if env("KCHAT_WORK_SHOT_DIR", shot_dir) && shot_dir.len > 0 {
                    var png: u8[>..] = [];
                    if media_io::encode_png_fast(pixels[..], last_w as i64, last_h as i64, png) {
                        let _ = write_file(str(shot_dir[..], "/work_settings.png"), png[..]);
                    }
                }
                // Frame 72: Real-KCode Empty Centered Composer (Light mode)
                st.dark = false;
                st.theme_mode = 2;
                kcode_workbench::g_wb.settings_open = false;
                kcode_workbench::g_wb.inspector_open = false;
                kcode_workbench::g_wb.split_chat_open = false;
                let _ = kcode_workbench::new_session(kcode_workbench::g_wb, kcode_model::HARNESS_CLAUDE);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 72 {
                var shot_dir: u8[>..] = [];
                if env("KCHAT_WORK_SHOT_DIR", shot_dir) && shot_dir.len > 0 {
                    var png: u8[>..] = [];
                    if media_io::encode_png_fast(pixels[..], last_w as i64, last_h as i64, png) {
                        let _ = write_file(str(shot_dir[..], "/work_empty_centered.png"), png[..]);
                    }
                }
                // Frame 73: Access + Plan Mode semantic popover open
                kcode_workbench::toggle_popover(kcode_workbench::g_wb, kcode_workbench::POP_ACCESS);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 73 {
                var shot_dir: u8[>..] = [];
                if env("KCHAT_WORK_SHOT_DIR", shot_dir) && shot_dir.len > 0 {
                    var png: u8[>..] = [];
                    if media_io::encode_png_fast(pixels[..], last_w as i64, last_h as i64, png) {
                        let _ = write_file(str(shot_dir[..], "/work_pop_access.png"), png[..]);
                    }
                }
                // Frame 74: Expanded Tool Call Card + Resizable Multi-File Inspector & ANSI PTY
                kcode_workbench::close_all_popovers(kcode_workbench::g_wb);
                kcode_workbench::g_wb.active_session = 0;
                for ii in kcode_workbench::g_wb.items.len {
                    if kcode_workbench::g_wb.items[ii].role == kcode_model::ROLE_TOOL {
                        kcode_workbench::g_wb.items[ii].expanded = true;
                        kcode_model::copy2048(kcode_workbench::g_wb.items[ii].tool_input, "{\"file_path\": \"src/domain/kcode_model.k\"}");
                        kcode_model::copy4096(kcode_workbench::g_wb.items[ii].tool_output, "PASS smt_verified=62 counterexamples=0");
                        kcode_workbench::g_wb.items[ii].duration_ms = 142;
                    }
                }
                kcode_workbench::g_wb.inspector_open = true;
                kcode_workbench::g_wb.inspector_tab = kcode_model::TAB_TERMINAL;
                kcode_workbench::set_inspector_width(kcode_workbench::g_wb, 440.0);
                kcode_workbench::g_wb.terminal_output.clear();
                kcode_workbench::g_wb.terminal_output.append("\x1b[1;32mPASS\x1b[0m \x1b[36mkcode_model.k\x1b[0m smt_verified=62\n");
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 74 {
                // Frame 75: 7-Billet Topology + Per-Billet Edit Modal
                kcode_workbench::g_wb.inspector_open = false;
                kcode_workbench::g_wb.settings_open = true;
                kcode_workbench::g_wb.settings_tab = kcode_model::SET_TAB_ORCHESTRATION;
                kcode_workbench::toggle_popover(kcode_workbench::g_wb, kcode_workbench::POP_BILLET_EDIT, kcode_model::BILLET_B);
                assert(kchat_ui::render_kchat(elements, tree, host.state, host.viewport, st, active_field, ui_dpi, faces[..], fonts.default_size, fonts.scale, mono_faces[..]));
                host.dirty = true;
            } else if smoke_frame == 75 {
                kcode_workbench::close_all_popovers(kcode_workbench::g_wb);
                // Verify WeChat-equivalent screenshot compositor (crop + Rect + Arrow + UTF-8 Text -> PNG -> decode)
                screenshot::cap.rgba.clear();
                screenshot::cap.pixel_w = 240;
                screenshot::cap.pixel_h = 160;
                screenshot::cap.scale = 1.0;
                screenshot::cap.rgba.resize(240 * 160 * 4, 255);
                for pi in (240 * 160) {
                    screenshot::cap.rgba[pi * 4] = 30;
                    screenshot::cap.rgba[pi * 4 + 1] = 40;
                    screenshot::cap.rgba[pi * 4 + 2] = 50;
                    screenshot::cap.rgba[pi * 4 + 3] = 255;
                }
                assert(screen_cap::should_hide_window(true, false) && !screen_cap::should_hide_window(true, true));
                assert(!screen_cap::should_hide_window(false, false));
                // A click snaps to the window. A drag without a motion event still
                // includes the final pointer position, even in a single frame.
                let cvp = kgpui::Rect { 0, 0, 240, 160 };
                let press = gfx::Event { kind: gfx::EVENT_MOUSE_BUTTON, down: true, button: gfx::MOUSE_LEFT, x: 20.0, y: 20.0, .. };
                var release = press;
                release.down = false;
                screenshot::cap.windows.push(screen_cap::WinRect { 10, 10, 200, 120 });
                var snap_shot = screenshot::Session { .. };
                assert(screenshot::handle_pointer(snap_shot, press, cvp, 1.0, faces[..]) == screenshot::OUT_NONE);
                assert(screenshot::handle_pointer(snap_shot, release, cvp, 1.0, faces[..]) == screenshot::OUT_NONE);
                assert(snap_shot.has_sel && snap_shot.sel_x == 10 && snap_shot.sel_w == 200 && !snap_shot.mouse_down);
                screenshot::cap.windows.clear();
                release.x = 180.0;
                release.y = 120.0;
                assert(screenshot::handle_pointer(shot, press, cvp, 1.0, faces[..]) == screenshot::OUT_NONE);
                assert(screenshot::handle_pointer(shot, release, cvp, 1.0, faces[..]) == screenshot::OUT_NONE);
                assert(shot.has_sel && shot.sel_x == 20 && shot.sel_y == 20 && shot.sel_w == 160 && shot.sel_h == 100 && !shot.mouse_down);
                var preview = kgpui::Scene { .. };
                snap_shot.screen_asset = kgpui::Asset { 1, 1, 240, 160 };
                snap_shot.sel_y = 10.5;
                screenshot::paint_overlay(snap_shot, images, preview, cvp, 1.0);
                assert(preview.commands.len >= 3);
                let shade = preview.commands[1];
                let reveal = preview.commands[2];
                assert(shade.rect.w == cvp.w && shade.rect.h == cvp.h && shade.opacity == 0.44);
                assert(reveal.rect.w == cvp.w && reveal.rect.h == cvp.h);
                assert(reveal.clip.x == 10 && reveal.clip.y == 10.5 && reveal.clip.w == 200 && reveal.clip.h == 120);
                shot.shapes.clear();
                shot.shapes.push(screenshot::Shape { kind: screenshot::TOOL_RECT, color: 0xff3b30, stroke: 4.0, x0: 30.0, y0: 30.0, x1: 140.0, y1: 90.0, .. });
                shot.shapes.push(screenshot::Shape { kind: screenshot::TOOL_ARROW, color: 0x34c759, stroke: 4.0, x0: 40.0, y0: 40.0, x1: 120.0, y1: 80.0, .. });
                var tsh = screenshot::Shape { kind: screenshot::TOOL_TEXT, color: 0xffffff, stroke: 3.0, x0: 44.0, y0: 50.0, .. };
                tsh.text.append("标注OK");
                shot.shapes.push(tsh);
                var sc_png: u8[>..] = [];
                assert(screenshot::export_cropped_png(shot, faces[..], sc_png) && sc_png.len > 0);
                var sc_dec: u8[>..<] = [];
                let scw, sch, scok = media_io::decode_image_fast(sc_dec, sc_png[..], 1600);
                assert(scok && scw == 160 && sch == 100);
                let roff = (10 * 160 + 10) * 4;
                assert(sc_dec[roff] == 0xff && sc_dec[roff + 1] == 0x3b && sc_dec[roff + 2] == 0x30);
                shot.shapes.clear();
                screenshot::cap.rgba.clear();
                // Regression: verify portrait corner AA & avatar backdrop suppression prevent colored 1px edge bleed
                assert(gallery::corner_alpha_aa(0, 0, 12) == 255);
                assert(gallery::corner_alpha_aa(30, 30, 12) == 0);
                let mid_aa = gallery::corner_alpha_aa(17, 17, 12);
                assert(mid_aa > 0 && mid_aa < 255);
                var test_sc = kgpui::Scene { .. };
                let av_r = kgpui::Rect { 100.0, 200.0, 46.0, 46.0 };
                test_sc.draw(host.viewport, av_r, theme::hex(0x2563eb), kgpui::Paint.Fill { 8.0 });
                test_sc.draw(host.viewport, av_r, theme::hex(0xd4d4d8), kgpui::Paint.Stroke { 8.0, 1.0 });
                gallery::suppress_avatar_backdrop(test_sc, av_r);
                assert(test_sc.commands[0].opacity == 0.0 && test_sc.commands[1].opacity == 1.0);
                // Regression: verify macOS Objective-C block ISA + libobjc symbols resolve (never dlsym(0,...)),
                // and screen_cap::run_argv double-NUL + real macOS capture_display never returns CAP_FAILED.
                if screen_cap::is_macos() {
                    assert(window_frame::macos_global_block_isa() != 0);
                    assert(voice_io::macos_speech_runtime_ready());
                    var ok_av: u8[>..] = [];
                    screen_cap::push_arg(ok_av, "/usr/bin/true");
                    assert(screen_cap::run_argv(ok_av[..], 5000) == 0);
                    var live_cap = screen_cap::CaptureResult { .. };
                    let cap_ok = screen_cap::capture_display(false, 0, 0, live_cap);
                    assert(live_cap.status != screen_cap::CAP_FAILED);
                    if cap_ok {
                        assert(live_cap.status == screen_cap::CAP_OK && live_cap.pixel_w > 0 && live_cap.pixel_h > 0 &&
                               live_cap.rgba.len == live_cap.pixel_w * live_cap.pixel_h * 4);
                    }
                }
                break;
            }
            smoke_frame += 1;
        }
    }

    if navigation_smoke {
        assert(navigation_step == 40 && !host.active);
        print(str("KChat navigation smoke passed (40 ActivityBar clicks), native=", native_navigation, ", draft preserved\n"));
    }
    if capture_smoke {
        assert(capture_step == 8 && !host.active);
        print("KChat capture smoke passed (keep, hide, repeat, cancel and return to chat)\n");
    }
    if smoke {
        assert(smoke_frame == 75);
        print("kchat pure-K GPU smoke passed (", gfx::driver(), ", 76 rendered views + RGBA readback)\n");
    }
}
