namespace preferences;

import os;
import crypto;
import hex;
import std;
import src.domain.outbox;
import src.domain.settings_sync;
import json;
import src.domain.message;
import src.domain.json_codec;

// Device preferences only.
struct Desktop {
    dark: bool = false,
    zh: bool = true,
    reduced_motion: bool = false,
    modified_return: bool = false,
    accent: i32 = message::ACCENT_NEUTRAL,
    lang_manual: bool = false,
    notify_sound: bool = true,
    notify_dnd: bool = false,
    // 0 = follow the system theme (default), 1 = dark, 2 = light.
    theme_mode: i32 = settings_sync::DEFAULT_THEME_MODE as! i32,
    font_size_level: i32 = 1,
    compact_density: bool = false,
    sidebar_width: i32 = 0,
    composer_height: i32 = 0,
    notify_preview: bool = true,
    notify_dock_badge: bool = true,
    notify_mention_only: bool = false,
    intro_seen: bool = false,
    notify_sound_name: u8[..32] = "Glass",
    device_id: u8[..64] = "",
    server_url: u8[..256] = "",
    // Non-default legacy wallet scope. It remains tied to the original URL.
    route_server: u8[..512] = "",
    route_alias: u8[..64] = "",
    zhipu_api_key: u8[..128] = "",
    lang: i32 = -1,
    rtl_mode: i32 = message::RTL_AUTO,
    voice_engine: i32 = 0,
    voice_device: u8[..128] = "",
    voice_model: u8[..64] = "kasr",
    voice_auto_translate: bool = false,
    screenshot_hide_window: bool = false,
}

struct OutboxEntry {
    // Monotonic clock deadlines never cross a process restart.
    retry_at_ms: i64 = 0,
    retry_delay_ms: i64 = 0,
    client_uid:  u8[..128]  = "",
    target_id:   u8[..128]  = "",
    channel:     i32        = 1,
    msg_type:    u8[..64]   = "",
    msg_content: u8[..4096] = "",
    created_ms:  i64        = 0,
}

root struct SavedOutbox {
    scope: u8[..64] = "",
    items: OutboxEntry[>..] = [],
}

struct DraftEntry {
    target: u8[..128] = "",
    channel: i32 = 1,
    text: u8[..2048] = "",
    edit_id: u8[..128] = "",
    reply_id: u8[..128] = "",
    preview: u8[..256] = "",
}

struct SavedMention {
    group_id: u8[..128] = "",
    user_id: u8[..128] = "",
    start: i64 = 0,
    end: i64 = 0,
}

root struct SavedDrafts {
    mentions: SavedMention[>..] = [],
    // Mobile stores pending text and its cleared composer in one atomic file.
    queued: OutboxEntry[>..] = [],
    drafts: DraftEntry[>..] = [],
    recent_faces: i64[>..] = [],
    saved_faces: i64[>..] = [],
}

struct SavedSession {
    server_url:     u8[..512] = "",
    org_id:         u8[..64]  = "",
    app_key:        u8[..128] = "",
    ws_host:        u8[..256] = "",
    user_id:        u8[..128] = "",
    nickname:       u8[..128] = "",
    wallet_address: u8[..64]  = "",
    avatar:         u8[..512] = "",
    authorization:  u8[..512] = "",
    kchat_token:    u8[..512] = "",
}

fn cpy64(dst: u8[..64]&, src: const u8[:]) { dst.clear(); let n = if src.len > 64 { 64 } else { src.len }; dst.append(src[..n]); }
fn cpy128(dst: u8[..128]&, src: const u8[:]) { dst.clear(); let n = if src.len > 128 { 128 } else { src.len }; dst.append(src[..n]); }
fn cpy256(dst: u8[..256]&, src: const u8[:]) { dst.clear(); let n = if src.len > 256 { 256 } else { src.len }; dst.append(src[..n]); }
fn cpy512(dst: u8[..512]&, src: const u8[:]) { dst.clear(); let n = if src.len > 512 { 512 } else { src.len }; dst.append(src[..n]); }

fn locale_prefers_zh(tag: const u8[:]) -> bool {
    let t = trim(tag);
    if t.len < 2 { return false; }
    let c0 = if t[0] >= 'A' && t[0] <= 'Z' { t[0] + 32 } else { t[0] };
    let c1 = if t[1] >= 'A' && t[1] <= 'Z' { t[1] + 32 } else { t[1] };
    if c0 != 'z' || c1 != 'h' { return false; }
    if t.len == 2 { return true; }
    let sep = t[2];
    return sep == '-' || sep == '_' || sep == '.';
}

fn locale_prefers_fa(tag: const u8[:]) -> bool {
    let t = trim(tag);
    if t.len < 2 { return false; }
    let c0 = if t[0] >= 'A' && t[0] <= 'Z' { t[0] + 32 } else { t[0] };
    let c1 = if t[1] >= 'A' && t[1] <= 'Z' { t[1] + 32 } else { t[1] };
    if c0 == 'f' && c1 == 'a' {
        if t.len == 2 { return true; }
        let sep = t[2];
        return sep == '-' || sep == '_' || sep == '.';
    }
    if t.len >= 3 && c0 == 'p' && c1 == 'e' {
        let c2 = if t[2] >= 'A' && t[2] <= 'Z' { t[2] + 32 } else { t[2] };
        if c2 == 's' && (t.len == 3 || t[3] == '-' || t[3] == '_' || t[3] == '.') { return true; }
    }
    return false;
}

fn env_locale(out: u8[>..]&) -> bool {
    let keys = ["LC_ALL", "LC_MESSAGES", "LANG"];
    for k in keys {
        out.clear();
        if env(k, out) && out.len > 0 {
            let t = trim(out[..]);
            if t.len > 0 && t != "C" && t != "POSIX" && !starts_with(t, "C.") {
                return true;
            }
        }
    }
    out.clear();
    return false;
}

fn home_dir(out: u8[>..]&) -> bool {
    out.clear();
    if env("HOME", out) && trim(out[..]).len > 0 { return true; }
    out.clear();
    if env("USERPROFILE", out) && trim(out[..]).len > 0 { return true; }
    out.clear();
    return false;
}

var g_override_dir: u8[..512] = "";

fn set_override_dir(dir: const u8[:]) {
    cpy512(g_override_dir, trim(dir));
}

fn directory() -> u8[>..] {
    var dir: u8[>..] = [];
    if g_override_dir.len > 0 {
        dir.append(g_override_dir[..]);
        return dir;
    }
    if env("HOME", dir) && trim(dir[..]).len > 0 {
        dir.append("/.config/kchat");
        return dir;
    }
    dir.clear();
    if env("APPDATA", dir) && trim(dir[..]).len > 0 {
        dir.append("/kchat");
        return dir;
    }
    dir.clear();
    if env("USERPROFILE", dir) && trim(dir[..]).len > 0 {
        dir.append("/.config/kchat");
        return dir;
    }
    dir.clear();
    return dir;
}

fn load(dir: const u8[:], out: Desktop&) -> bool {
    if dir.len == 0 { return false; }
    let path = str(dir,"/desktop.json");
    if stat_kind(path,false) != 1 || stat_size(path,false) > 8192 { return false; }
    var raw: u8[>..] = [];
    if !read_file(path,raw) || json_codec::body_i64(raw[..],"version",0) != 1 { return false; }
    let accent = json_codec::body_i64(raw[..],"accent",-1);
    if accent < 0 || accent > message::ACCENT_AMBER { return false; }
    let manual = json_codec::body_bool(raw[..],"lang_manual",false);
    let dark_v = json_codec::body_bool(raw[..],"dark",out.dark);
    let tm_raw = json_codec::body_i64(raw[..],"theme_mode",-1);
    let tm: i32 = if tm_raw >= 0 && tm_raw <= 2 { tm_raw as! i32 } else if dark_v { 1 } else { 2 };
    let fs_raw = json_codec::body_i64(raw[..],"font_size_level",1);
    let fs: i32 = if fs_raw >= 0 && fs_raw <= 2 { fs_raw as! i32 } else { 1 };
    let sw_raw = json_codec::body_i64(raw[..],"sidebar_width",0);
    let sw: i32 = if sw_raw >= 240 && sw_raw <= 400 { sw_raw as! i32 } else { 0 };
    let ch_raw = json_codec::body_i64(raw[..],"composer_height",0);
    let ch: i32 = if ch_raw >= 108 && ch_raw <= 320 { ch_raw as! i32 } else { 0 };
    var sname: u8[>..] = [];
    if !json_codec::body_str(raw[..],"notify_sound_name",sname) || sname.len == 0 { sname.append("Glass"); }
    var did: u8[>..] = [];
    let _ = json_codec::body_str(raw[..],"device_id",did);
    var surl: u8[>..] = [];
    let _ = json_codec::body_str(raw[..],"server_url",surl);
    var zkey: u8[>..] = [];
    let _ = json_codec::body_str(raw[..],"zhipu_api_key",zkey);
    var lstr: u8[>..] = [];
    let has_lang_str = json_codec::body_str(raw[..], "lang", lstr);
    let zh_val = if manual { json_codec::body_bool(raw[..],"zh",out.zh) } else { out.zh };
    var resolved_lang: i32 = if zh_val { message::LANG_ZH } else { message::LANG_EN };
    if manual && has_lang_str {
        if lstr[..] == "fa" { resolved_lang = message::LANG_FA; }
        else if lstr[..] == "zh" { resolved_lang = message::LANG_ZH; }
        else if lstr[..] == "en" { resolved_lang = message::LANG_EN; }
    } else if !manual {
        resolved_lang = if out.lang >= 0 { out.lang } else if out.zh { message::LANG_ZH } else { message::LANG_EN };
    }
    let rm_raw = json_codec::body_i64(raw[..], "rtl_mode", 0);
    let rm: i32 = if rm_raw >= 0 && rm_raw <= 2 { rm_raw as! i32 } else { message::RTL_AUTO };
    let ve_raw = json_codec::body_i64(raw[..], "voice_engine", 0);
    let ve: i32 = if ve_raw >= 0 && ve_raw <= 2 { ve_raw as! i32 } else { 0 };
    var vdev: u8[>..] = [];
    let _ = json_codec::body_str(raw[..], "voice_device", vdev);
    var vmod: u8[>..] = [];
    let _ = json_codec::body_str(raw[..], "voice_model", vmod);
    out = Desktop {
        dark: dark_v,
        zh: resolved_lang == message::LANG_ZH,
        reduced_motion: json_codec::body_bool(raw[..],"reduced_motion",out.reduced_motion),
        modified_return: json_codec::body_bool(raw[..],"modified_return",out.modified_return),
        accent: accent as! i32,
        lang_manual: manual,
        notify_sound: json_codec::body_bool(raw[..],"notify_sound",out.notify_sound),
        notify_dnd: json_codec::body_bool(raw[..],"notify_dnd",out.notify_dnd),
        theme_mode: tm,
        font_size_level: fs,
        compact_density: json_codec::body_bool(raw[..],"compact_density",false),
        sidebar_width: sw,
        composer_height: ch,
        notify_preview: json_codec::body_bool(raw[..],"notify_preview",true),
        notify_dock_badge: json_codec::body_bool(raw[..],"notify_dock_badge",true),
        notify_mention_only: json_codec::body_bool(raw[..],"notify_mention_only",false),
        intro_seen: json_codec::body_bool(raw[..],"intro_seen",false),
        lang: resolved_lang,
        rtl_mode: rm,
        voice_engine: ve,
        voice_auto_translate: json_codec::body_bool(raw[..],"voice_auto_translate",false),
        screenshot_hide_window: json_codec::body_bool(raw[..],"screenshot_hide_window",false),
        ..
    };
    out.notify_sound_name.clear();
    let sn = if sname.len > 32 { 32 } else { sname.len };
    out.notify_sound_name.append(if sn > 0 { sname[..sn] } else { "Glass" });
    cpy64(out.device_id, did[..]);
    cpy256(out.server_url, surl[..]);
    var route: u8[>..] = [];
    var origin: u8[>..] = [];
    if !json_codec::body_str(raw[..],"route_alias",route) {
        if !json_codec::body_str(raw[..],"org_id",route) { let _ = json_codec::body_str(raw[..],"orgId",route); }
        origin.append(surl[..]);
    } else { let _ = json_codec::body_str(raw[..],"route_server",origin); }
    if route.len > 0 && route.len <= 64 && origin.len > 0 && origin.len <= 512 {
        cpy512(out.route_server,origin[..]);
        cpy64(out.route_alias,route[..]);
    }
    cpy128(out.zhipu_api_key, zkey[..]);
    cpy128(out.voice_device, vdev[..]);
    cpy64(out.voice_model, if vmod.len > 0 { vmod[..] } else { "kasr" });
    return true;
}

fn save(dir: const u8[:], prefs: Desktop) -> bool {
    if dir.len == 0 || !make_dir_all(dir) { return false; }
    var buf: u8[>..] = [];
    buf.push('{');
    json_codec::jb_i64(buf, "version", 1, false);
    json_codec::jb_bool(buf, "dark", prefs.dark, true);
    json_codec::jb_bool(buf, "zh", prefs.zh, true);
    json_codec::jb_bool(buf, "lang_manual", prefs.lang_manual, true);
    json_codec::jb_bool(buf, "reduced_motion", prefs.reduced_motion, true);
    json_codec::jb_bool(buf, "modified_return", prefs.modified_return, true);
    json_codec::jb_i64(buf, "accent", prefs.accent, true);
    json_codec::jb_bool(buf, "notify_sound", prefs.notify_sound, true);
    json_codec::jb_bool(buf, "notify_dnd", prefs.notify_dnd, true);
    json_codec::jb_i64(buf, "theme_mode", prefs.theme_mode, true);
    json_codec::jb_i64(buf, "font_size_level", prefs.font_size_level, true);
    json_codec::jb_bool(buf, "compact_density", prefs.compact_density, true);
    json_codec::jb_i64(buf, "sidebar_width", prefs.sidebar_width, true);
    json_codec::jb_i64(buf, "composer_height", prefs.composer_height, true);
    json_codec::jb_bool(buf, "notify_preview", prefs.notify_preview, true);
    json_codec::jb_bool(buf, "notify_dock_badge", prefs.notify_dock_badge, true);
    json_codec::jb_bool(buf, "notify_mention_only", prefs.notify_mention_only, true);
    json_codec::jb_bool(buf, "intro_seen", prefs.intro_seen, true);
    json_codec::jb_str(buf, "notify_sound_name", if prefs.notify_sound_name.len > 0 { prefs.notify_sound_name[..] } else { "Glass" }, true);
    json_codec::jb_str(buf, "device_id", prefs.device_id[..], true);
    json_codec::jb_str(buf, "server_url", prefs.server_url[..], true);
    if prefs.route_server.len > 0 && prefs.route_alias.len > 0 {
        json_codec::jb_str(buf, "route_server", prefs.route_server[..], true);
        json_codec::jb_str(buf, "route_alias", prefs.route_alias[..], true);
    }
    json_codec::jb_str(buf, "zhipu_api_key", prefs.zhipu_api_key[..], true);
    let eff_lang = if prefs.lang >= 0 { prefs.lang } else if prefs.zh { message::LANG_ZH } else { message::LANG_EN };
    let lang_code = if eff_lang == message::LANG_FA { "fa" } else if eff_lang == message::LANG_ZH { "zh" } else { "en" };
    json_codec::jb_str(buf, "lang", lang_code, true);
    json_codec::jb_i64(buf, "rtl_mode", prefs.rtl_mode, true);
    json_codec::jb_i64(buf, "voice_engine", prefs.voice_engine, true);
    json_codec::jb_str(buf, "voice_device", prefs.voice_device[..], true);
    json_codec::jb_str(buf, "voice_model", if prefs.voice_model.len > 0 { prefs.voice_model[..] } else { "kasr" }, true);
    json_codec::jb_bool(buf, "voice_auto_translate", prefs.voice_auto_translate, true);
    json_codec::jb_bool(buf, "screenshot_hide_window", prefs.screenshot_hide_window, true);
    buf.append("}\n");
    return write_file_atomic(str(dir,"/desktop.json"),buf[..]);
}

// Old queue entries have no gateway or account binding. Keep a local copy out of the send path.
fn archive_previous_outbox(dir: const u8[:], stamp: i64) -> bool {
    if dir.len == 0 { return false; }
    let path = str(dir, "/outbox.json");
    if !file_exists(path) { return true; }
    let archive = str(dir, "/outbox-retired.json");
    if !file_exists(archive) { return os::rename_file(path, archive); }
    let dated = str(dir, "/outbox-retired-", stamp, ".json");
    return !file_exists(dated) && os::rename_file(path, dated);
}

fn outbox_scope(server: const u8[:], org: const u8[:], app: const u8[:], user: const u8[:]) -> u8[..64] {
    var scope: u8[..64] = "";
    if server.len == 0 || app.len == 0 || user.len == 0 { return scope; }
    let identity = str(server.len, "/", server, org.len, "/", org, app.len, "/", app, user);
    let digest = crypto::sha256(identity[..]);
    var encoded: u8[>..] = [];
    hex::encode(encoded, digest[..]);
    scope.append(encoded[..]);
    return scope;
}

// Both desktop and CLI must resolve the same account even though the CLI
// strips trailing slashes. A legacy profile-wide drafts.json has no owner.
fn account_draft_dir(base: const u8[:], server: const u8[:], org: const u8[:],
                     app: const u8[:], user: const u8[:]) -> u8[>..] {
    var end = server.len;
    while end > 0 && server[end-1] == '/' { end -= 1; }
    let key = outbox_scope(server[..end],if org.len == 0 { "100001" } else { org },app,user);
    if base.len == 0 || key.len != 64 { return []; }
    return str(base,"/accounts/",key[..]);
}

// Local commands are also usable without signing in. Never select a signed-in
// account's drafts (including older unscoped files) for these commands.
fn local_draft_dir(base: const u8[:], server: const u8[:]) -> u8[>..] {
    if base.len == 0 { return []; }
    var digest: u8[>..] = [];
    crypto::sha256_hex(server,digest);
    return str(base,"/local-drafts/",digest[..]);
}

fn load_outbox(dir: const u8[:], out: SavedOutbox&) -> bool {
    out.items.clear();
    out.scope.clear();
    if dir.len == 0 { return false; }
    let path = str(dir, "/outbox.json");
    if stat_kind(path, false) != 1 || stat_size(path, false) > outbox::MAX_FILE_BYTES { return false; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(raw[..], nodes, dec);
    if perr.len > 0 || !root { return false; }
    if json_codec::j_i64(root, "version", 0) != 1 { return false; }
    if json::member(root, "scope") {
        var scope: u8[>..] = [];
        json_codec::j_str_def(root, "scope", "", scope);
        if scope.len != 64 { return false; }
        out.scope.append(scope[..]);
    }
    let arr = json::member(root, "items");
    guard arr else { return false; }
    decode_outbox(root, out.items);
    match arr.val {
        Arr a => { return a.count == out.items.len; },
        _ => { return false; },
    }
}

fn decode_outbox(root: json::Node?, items: OutboxEntry[>..]&) {
    let arr = json::member(root, "items");
    if !arr { return; }
    json::each(arr) { elem =>
        var it = OutboxEntry { .. };
        var tmp: u8[>..] = [];
        json_codec::j_str_def(elem, "client_uid", "", tmp);
        var valid = tmp.len > 0 && tmp.len <= 128;
        cpy128(it.client_uid, tmp[..]);
        json_codec::j_str_def(elem, "target_id", "", tmp); cpy128(it.target_id, tmp[..]);
        valid = valid && tmp.len > 0 && tmp.len <= 128;
        let channel = json_codec::j_i64(elem, "channel", 1);
        valid = valid && (channel == 1 || channel == 2);
        if valid { it.channel = channel as! i32; }
        json_codec::j_str_def(elem, "msg_type", "", tmp); cpy64(it.msg_type, tmp[..]);
        valid = valid && tmp.len <= 64;
        json_codec::j_str_def(elem, "msg_content", "", tmp);
        valid = valid && tmp.len <= 4096;
        if valid { it.msg_content.append(tmp[..]); }
        it.created_ms = json_codec::j_i64(elem, "created_ms", 0);
        if valid && items.len < outbox::OUTBOX_CAPACITY { items.push(it); }
    };
}

fn save_outbox(dir: const u8[:], src: const SavedOutbox&) -> bool {
    if dir.len == 0 || !make_dir_all(dir) { return false; }
    var buf: u8[>..] = [];
    if src.items.len > outbox::OUTBOX_CAPACITY || (src.scope.len > 0 && src.scope.len != 64) { return false; }
    buf.append("{\"version\":1");
    if src.scope.len > 0 { json_codec::jb_str(buf, "scope", src.scope[..], true); }
    buf.append(",\"items\":[");
    encode_outbox_items(src.items[..], buf);
    buf.append("]}\n");
    if buf.len > outbox::encoded_limit(src.items.len) { return false; }
    return write_file_atomic(str(dir, "/outbox.json"), buf[..]);
}

fn encode_outbox_items(items: const OutboxEntry[:], buf: u8[>..]&) {
    for i in items.len {
        if i > 0 { buf.push(','); }
        buf.push('{');
        json_codec::jb_str(buf, "client_uid", items[i].client_uid[..], false);
        json_codec::jb_str(buf, "target_id", items[i].target_id[..], true);
        json_codec::jb_i64(buf, "channel", items[i].channel, true);
        json_codec::jb_str(buf, "msg_type", items[i].msg_type[..], true);
        json_codec::jb_str(buf, "msg_content", items[i].msg_content[..], true);
        json_codec::jb_i64(buf, "created_ms", items[i].created_ms, true);
        buf.push('}');
    }
}

fn load_drafts(dir: const u8[:], out: SavedDrafts&) -> bool {
    out.mentions.clear();
    out.drafts.clear();
    out.queued.clear();
    out.recent_faces.clear();
    out.saved_faces.clear();
    if dir.len == 0 { return false; }
    let path = str(dir, "/drafts.json");
    if stat_kind(path, false) != 1 || stat_size(path, false) > outbox::MAX_DRAFT_BYTES { return false; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(raw[..], nodes, dec);
    if perr.len > 0 || !root { return false; }
    decode_outbox(root, out.queued);
    let darr = json::member(root, "drafts");
    if darr {
        json::each(darr) { elem =>
            var item = DraftEntry { .. };
            var tmp: u8[>..] = [];
            json_codec::j_str_def(elem, "target", "", tmp); cpy128(item.target, tmp[..]);
            item.channel = json_codec::j_i64(elem, "channel", 1) as! i32;
            json_codec::j_str_def(elem, "edit_id", "", tmp); cpy128(item.edit_id, tmp[..]);
            json_codec::j_str_def(elem, "reply_id", "", tmp); cpy128(item.reply_id, tmp[..]);
            json_codec::j_str_def(elem, "preview", "", tmp); cpy256(item.preview, tmp[..]);
            json_codec::j_str_def(elem, "text", "", tmp);
            let n = if tmp.len > 2048 { 2048 } else { tmp.len };
            item.text.append(tmp[..n]);
            if item.target.len > 0 && item.text.len > 0 && out.drafts.len < 64 { out.drafts.push(item); }
        };
    }
    let mentions = json::member(root,"mentions");
    if mentions {
        json::each(mentions) { elem =>
            var row = SavedMention { .. };
            var tmp: u8[>..] = [];
            json_codec::j_str_def(elem,"groupId","",tmp);
            if tmp.len <= 128 { cpy128(row.group_id,tmp[..]); }
            json_codec::j_str_def(elem,"userId","",tmp);
            if tmp.len <= 128 { cpy128(row.user_id,tmp[..]); }
            row.start = json_codec::j_i64(elem,"start",-1);
            row.end = json_codec::j_i64(elem,"end",-1);
            if row.user_id.len > 0 && row.group_id.len > 0 && out.mentions.len < 4096 { out.mentions.push(row); }
        };
    }
    let rarr = json::member(root, "recent_faces");
    if rarr {
        json::each(rarr) { elem =>
            let v, ok = json::as_i64(elem);
            if ok && v >= 0 && v < 200 && out.recent_faces.len < 20 { out.recent_faces.push(v); }
        };
    }
    let sarr = json::member(root, "saved_faces");
    if sarr {
        json::each(sarr) { elem =>
            let v, ok = json::as_i64(elem);
            if ok && v >= 0 && v < 200 && out.saved_faces.len < 64 { out.saved_faces.push(v); }
        };
    }
    return true;
}

fn encode_drafts(src: const SavedDrafts&, buf: u8[>..]&) {
    buf.clear();
    buf.append("{\"version\":1,\"drafts\":[");
    for i in src.drafts.len {
        if i > 0 { buf.push(','); }
        buf.push('{');
        json_codec::jb_str(buf, "target", src.drafts[i].target[..], false);
        json_codec::jb_i64(buf, "channel", src.drafts[i].channel, true);
        let d = src.drafts[i];
        if d.edit_id.len > 0 { json_codec::jb_str(buf, "edit_id", d.edit_id[..], true); }
        if d.reply_id.len > 0 {
            json_codec::jb_str(buf, "reply_id", d.reply_id[..], true);
            json_codec::jb_str(buf, "preview", d.preview[..], true);
        }
        json_codec::jb_str(buf, "text", d.text[..], true);
        buf.push('}');
    }
    buf.append("],\"mentions\":[");
    for i in src.mentions.len {
        if i > 0 { buf.push(','); }
        let row = src.mentions[i];
        buf.push('{');
        json_codec::jb_str(buf,"groupId",row.group_id[..],false);
        json_codec::jb_str(buf,"userId",row.user_id[..],true);
        json_codec::jb_i64(buf,"start",row.start,true);
        json_codec::jb_i64(buf,"end",row.end,true);
        buf.push('}');
    }
    buf.append("],\"recent_faces\":[");
    for i in src.recent_faces.len {
        if i > 0 { buf.push(','); }
        format(buf, src.recent_faces[i]);
    }
    buf.append("],\"saved_faces\":[");
    for i in src.saved_faces.len {
        if i > 0 { buf.push(','); }
        format(buf, src.saved_faces[i]);
    }
    if src.queued.len > 0 {
        buf.append("],\"items\":[");
        encode_outbox_items(src.queued[..], buf);
    }
    buf.append("]}\n");
}

fn save_drafts(dir: const u8[:], src: const SavedDrafts&) -> bool {
    if dir.len == 0 || !make_dir_all(dir) { return false; }
    var buf: u8[>..] = [];
    encode_drafts(src, buf);
    return write_file_atomic(str(dir, "/drafts.json"), buf[..]);
}

fn load_session(dir: const u8[:], out: SavedSession&) -> bool {
    out = SavedSession { .. };
    if dir.len == 0 { return false; }
    let path = str(dir, "/session.json");
    if stat_kind(path, false) != 1 || stat_size(path, false) > 8192 { return false; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) || json_codec::body_i64(raw[..], "version", 0) != 1 { return false; }
    var tmp: u8[>..] = [];
    if json_codec::body_str(raw[..], "server_url", tmp) { cpy512(out.server_url, tmp[..]); }
    if json_codec::body_str(raw[..], "org_id", tmp) { cpy64(out.org_id, tmp[..]); }
    if json_codec::body_str(raw[..], "app_key", tmp) { cpy128(out.app_key, tmp[..]); }
    if json_codec::body_str(raw[..], "ws_host", tmp) { cpy256(out.ws_host, tmp[..]); }
    if json_codec::body_str(raw[..], "user_id", tmp) { cpy128(out.user_id, tmp[..]); }
    if json_codec::body_str(raw[..], "nickname", tmp) { cpy128(out.nickname, tmp[..]); }
    if json_codec::body_str(raw[..], "wallet_address", tmp) { cpy64(out.wallet_address, tmp[..]); }
    if json_codec::body_str(raw[..], "avatar", tmp) { cpy512(out.avatar, tmp[..]); }
    if json_codec::body_str(raw[..], "authorization", tmp) { cpy512(out.authorization, tmp[..]); }
    if json_codec::body_str(raw[..], "kchat_token", tmp) { cpy512(out.kchat_token, tmp[..]); }
    return out.server_url.len > 0 && out.app_key.len > 0 && out.user_id.len > 0 &&
           out.authorization.len > 0 && out.kchat_token.len > 0;
}

fn save_session(dir: const u8[:], s: const SavedSession&) -> bool {
    if dir.len == 0 || !make_dir_all(dir) { return false; }
    var buf: u8[>..] = [];
    buf.push('{');
    json_codec::jb_i64(buf, "version", 1, false);
    json_codec::jb_str(buf, "server_url", s.server_url[..], true);
    json_codec::jb_str(buf, "org_id", s.org_id[..], true);
    json_codec::jb_str(buf, "app_key", s.app_key[..], true);
    json_codec::jb_str(buf, "ws_host", s.ws_host[..], true);
    json_codec::jb_str(buf, "user_id", s.user_id[..], true);
    json_codec::jb_str(buf, "nickname", s.nickname[..], true);
    json_codec::jb_str(buf, "wallet_address", s.wallet_address[..], true);
    json_codec::jb_str(buf, "avatar", s.avatar[..], true);
    json_codec::jb_str(buf, "authorization", s.authorization[..], true);
    json_codec::jb_str(buf, "kchat_token", s.kchat_token[..], true);
    buf.append("}\n");
    let path = str(dir, "/session.json");
    if !write_file_atomic(path, buf[..]) { return false; }
    return chmod(path, 384);
}

fn clear_session(dir: const u8[:]) -> bool {
    if dir.len == 0 { return false; }
    let path = str(dir, "/session.json");
    if !file_exists(path) { return true; }
    return delete_file(path);
}
