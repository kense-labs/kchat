// Device commands never mutate the signed-in account, gateway, or send queue remotely.
namespace cli_local;

import std;
import src.domain.outbox;
import json;
import src.domain.cli_contract;
import src.domain.local_commands;
import src.domain.json_codec;
import src.domain.message;
import src.domain.voice;
import src.domain.translator;
import src.domain.release_info;
import src.infrastructure.preferences;
import src.infrastructure.cli_storage;
import src.infrastructure.cli_media;
import src.infrastructure.dictation;
import src.infrastructure.voice_client;
import src.infrastructure.translate_client;
import src.infrastructure.updater;

fn fail(err: u8[>..]&, reason: const u8[:]) -> bool {
    err.clear(); err.append(reason); return false;
}

fn string_field(root: json::Node?, key: const u8[:], fallback: const u8[:] = "") -> const u8[:] {
    let value, ok = json::as_string(json::member(root, key));
    return if ok { value } else { fallback };
}

fn model_index(id: const u8[:]) -> i32 {
    let idx = voice::model_index_by_id(id);
    return if id == voice::model_id(idx) { idx } else { -1 };
}

fn preference_command(write: bool, root: json::Node?, dir: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    var raw: u8[>..] = [];
    var p = preferences::Desktop { .. };
    if !cli_storage::snapshot(dir, "desktop.json", 4096, raw) || (raw.len > 0 && !preferences::load(dir, p)) {
        return fail(err, "Cannot read the existing desktop preferences safely");
    }
    if write {
        guard root else { return fail(err, "Expected preferences"); }
        if !root.first { return fail(err, "Specify at least one preference"); }
        let accent = json_codec::j_i64(root, "accent", p.accent);
        let size = json_codec::j_i64(root, "fontSizeLevel", p.font_size_level);
        if !local_commands::appearance_valid(accent, size) { return fail(err, "Expected accent 0..5 and fontSizeLevel 0..2"); }
        p.accent = accent as! i32;
        p.font_size_level = size as! i32;
        if json::member(root, "language") {
            let lang = string_field(root, "language");
            if lang != "auto" && lang != "zh" && lang != "en" && lang != "fa" { return fail(err, "language must be auto, zh, en or fa"); }
            p.lang_manual = lang != "auto";
            p.lang = if lang == "zh" { message::LANG_ZH } else if lang == "fa" { message::LANG_FA } else if lang == "en" { message::LANG_EN } else { -1 };
            if p.lang_manual { p.zh = lang == "zh"; }
        }
        if json::member(root, "theme") {
            let theme = string_field(root, "theme");
            if theme != "system" && theme != "dark" && theme != "light" { return fail(err, "theme must be system, dark or light"); }
            p.theme_mode = if theme == "system" { 0 } else if theme == "dark" { 1 } else { 2 };
            if p.theme_mode != 0 { p.dark = p.theme_mode == 1; }
        }
        if json::member(root, "voiceModel") {
            let model = string_field(root, "voiceModel");
            if model != "kasr" && model_index(model) < 0 { return fail(err, "Unknown model. See voice.models"); }
            preferences::cpy64(p.voice_model, model);
        }
        if json::member(root, "voiceEngine") {
            let engine = string_field(root, "voiceEngine");
            if engine != "auto" && engine != "system" && engine != "zhipu" { return fail(err, "voiceEngine must be auto, system or zhipu"); }
            p.voice_engine = if engine == "system" { voice::ENGINE_SYSTEM } else if engine == "zhipu" { voice::ENGINE_ZHIPU } else { voice::ENGINE_AUTO };
        }
        p.reduced_motion = json_codec::j_bool(root, "reducedMotion", p.reduced_motion);
        p.compact_density = json_codec::j_bool(root, "compactDensity", p.compact_density);
        p.modified_return = json_codec::j_bool(root, "modifiedReturn", p.modified_return);
        p.notify_sound = json_codec::j_bool(root, "notifySound", p.notify_sound);
        p.notify_dnd = json_codec::j_bool(root, "notifyDnd", p.notify_dnd);
        p.notify_preview = json_codec::j_bool(root, "notifyPreview", p.notify_preview);
        p.notify_dock_badge = json_codec::j_bool(root, "notifyDockBadge", p.notify_dock_badge);
        p.notify_mention_only = json_codec::j_bool(root, "notifyMentionOnly", p.notify_mention_only);
        p.voice_auto_translate = json_codec::j_bool(root, "voiceAutoTranslate", p.voice_auto_translate);
        p.screenshot_hide_window = json_codec::j_bool(root, "screenshotHideWindow", p.screenshot_hide_window);
        if !cli_storage::save_preferences(dir, raw[..], p) { return fail(err, "Preferences changed or could not be saved"); }
    }
    // Explicit public projection. Never encode Desktop or the saved session directly.
    out.push('{');
    json_codec::jb_str(out, "language", if !p.lang_manual { "auto" } else if p.lang == message::LANG_FA { "fa" } else if p.zh { "zh" } else { "en" }, false);
    json_codec::jb_str(out, "theme", if p.theme_mode == 0 { "system" } else if p.theme_mode == 1 { "dark" } else { "light" }, true);
    json_codec::jb_i64(out, "accent", p.accent, true);
    json_codec::jb_i64(out, "fontSizeLevel", p.font_size_level, true);
    json_codec::jb_bool(out, "reducedMotion", p.reduced_motion, true);
    json_codec::jb_bool(out, "compactDensity", p.compact_density, true);
    json_codec::jb_bool(out, "modifiedReturn", p.modified_return, true);
    json_codec::jb_bool(out, "notifySound", p.notify_sound, true);
    json_codec::jb_bool(out, "notifyDnd", p.notify_dnd, true);
    json_codec::jb_bool(out, "notifyPreview", p.notify_preview, true);
    json_codec::jb_bool(out, "notifyDockBadge", p.notify_dock_badge, true);
    json_codec::jb_bool(out, "notifyMentionOnly", p.notify_mention_only, true);
    json_codec::jb_bool(out, "voiceAutoTranslate", p.voice_auto_translate, true);
    json_codec::jb_bool(out, "screenshotHideWindow", p.screenshot_hide_window, true);
    json_codec::jb_str(out, "voiceModel", p.voice_model[..], true);
    json_codec::jb_str(out, "voiceEngine", if p.voice_engine == voice::ENGINE_SYSTEM { "system" } else if p.voice_engine == voice::ENGINE_ZHIPU { "zhipu" } else { "auto" }, true);
    out.push('}');
    return true;
}

fn draft_json(entry: const preferences::DraftEntry&, full: bool, out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out, "targetId", entry.target[..], false);
    json_codec::jb_i64(out, "channel", entry.channel, true);
    json_codec::jb_i64(out, "textBytes", entry.text.len, true);
    if full { json_codec::jb_str(out, "text", entry.text[..], true); }
    out.push('}');
}

fn drafts(name: const u8[:], root: json::Node?, dir: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    var raw: u8[>..] = [];
    var db = preferences::SavedDrafts { .. };
    if !cli_storage::snapshot(dir, "drafts.json", outbox::MAX_DRAFT_BYTES, raw) || (raw.len > 0 && !preferences::load_drafts(dir, db)) ||
       !cli_storage::complete(raw[..], true, db.drafts.len, db.recent_faces.len, db.saved_faces.len) {
        return fail(err, "Cannot read the local drafts safely");
    }
    if name == "drafts.list" {
        out.push('[');
        for i in db.drafts.len { if i > 0 { out.push(','); } draft_json(db.drafts[i], false, out); }
        out.push(']'); return true;
    }
    let target = string_field(root, "targetId");
    let ch = json_codec::j_i64(root, "channel", 1);
    let text = string_field(root, "text");
    if !local_commands::draft_valid(ch, target.len, if name == "drafts.set" { text.len } else { 1 }) {
        return fail(err, "Expected targetId up to 128 bytes, channel 1 or 2, and draft text up to 2048 bytes");
    }
    var idx: i64 = -1;
    for i in db.drafts.len {
        if db.drafts[i].target[..] == target && db.drafts[i].channel == ch {
            if idx >= 0 { return fail(err, "Ambiguous draft identity"); }
            idx = i;
        }
    }
    if name == "drafts.set" {
        if idx < 0 {
            if db.drafts.len >= 64 { return fail(err, "Draft limit reached"); }
            idx = db.drafts.len;
            var item = preferences::DraftEntry { channel: ch as! i32, .. };
            item.target.append(target);
            db.drafts.push(item);
        }
        db.drafts[idx].text.clear();
        db.drafts[idx].text.append(text);
    } else if idx < 0 { return fail(err, "Draft not found"); }
    else if name == "drafts.get" { draft_json(db.drafts[idx], true, out); return true; }
    else if name == "drafts.delete" {
        for i in idx + 1..db.drafts.len { db.drafts[i - 1] = db.drafts[i]; }
        let _ = db.drafts.pop();
    } else { return fail(err, "Unknown draft command"); }
    if !cli_storage::save_drafts(dir, raw[..], db) { return fail(err, "Draft store changed, exceeded its size limit, or could not be saved"); }
    if name == "drafts.set" { draft_json(db.drafts[idx], false, out); }
    else { out.append("{\"deleted\":true}"); }
    return true;
}

fn queue_json(entry: const preferences::OutboxEntry&, full: bool, out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out, "clientUid", entry.client_uid[..], false);
    json_codec::jb_str(out, "targetId", entry.target_id[..], true);
    json_codec::jb_i64(out, "channel", entry.channel, true);
    json_codec::jb_str(out, "msgType", entry.msg_type[..], true);
    json_codec::jb_i64(out, "createdMs", entry.created_ms, true);
    json_codec::jb_i64(out, "contentBytes", entry.msg_content.len, true);
    if full {
        var doc: json::Node[>..] = [];
        var decoded: u8[>..] = [];
        let content, problem = json::parse(entry.msg_content[..], doc, decoded);
        var clean: u8[>..] = [];
        if problem.len == 0 && cli_contract::encode_public(content, clean) {
            json_codec::jb_key(out, "content", true);
            out.append(clean[..]);
        }
    }
    out.push('}');
}

fn outbox(name: const u8[:], root: json::Node?, dir: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    var raw: u8[>..] = [];
    var db = preferences::SavedOutbox { .. };
    if !cli_storage::snapshot(dir, "outbox.json", outbox::MAX_FILE_BYTES, raw) || (raw.len > 0 && !preferences::load_outbox(dir, db)) ||
       !cli_storage::complete(raw[..], false, db.items.len, 0, 0) {
        return fail(err, "Cannot read the local outbox safely");
    }
    if name == "outbox.list" {
        out.push('[');
        for i in db.items.len { if i > 0 { out.push(','); } queue_json(db.items[i], false, out); }
        out.push(']'); return true;
    }
    let id = string_field(root, "clientUid");
    var idx: i64 = -1;
    for i in db.items.len {
        if db.items[i].client_uid[..] == id {
            if idx >= 0 { return fail(err, "Ambiguous outbox ID"); }
            idx = i;
        }
    }
    if idx < 0 { return fail(err, "Pending message not found"); }
    if name == "outbox.get" { queue_json(db.items[idx], true, out); return true; }
    if name != "outbox.delete" { return fail(err, "Unknown outbox command"); }
    for i in idx + 1..db.items.len { db.items[i - 1] = db.items[i]; }
    let _ = db.items.pop();
    if !cli_storage::save_outbox(dir, raw[..], db) { return fail(err, "Outbox changed or could not be saved"); }
    out.append("{\"deleted\":true}");
    return true;
}

fn model_json(models: const u8[:], idx: i32, runtime: bool, out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out, "model", voice::model_id(idx), false);
    json_codec::jb_str(out, "name", voice::model_name(idx), true);
    json_codec::jb_i64(out, "bytes", voice::model_size(idx), true);
    json_codec::jb_str(out, "sha256", voice::model_sha256(idx), true);
    json_codec::jb_bool(out, "installed", cli_media::model_safe(models, idx) && voice_client::is_model_installed(models, idx), true);
    json_codec::jb_bool(out, "runtimeAvailable", runtime, true);
    out.push('}');
}

fn kasr_json(out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out,"model","kasr",false);
    json_codec::jb_str(out,"name","KASR Mandarin",true);
    json_codec::jb_i64(out,"bytes",dictation::WEIGHT_BYTES,true);
    json_codec::jb_str(out,"sha256","77e634e6b16298862169df056b9f279dc9d4fd13f982eccc4f690c86a35e1bdd",true);
    json_codec::jb_bool(out,"installed",dictation::installed(),true);
    json_codec::jb_bool(out,"runtimeAvailable",true,true);
    out.push('}');
}

fn speech_result(model: const u8[:], text: const u8[:], out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out,"model",model,false);
    json_codec::jb_str(out,"text",text,true);
    out.push('}');
}

fn speech(name: const u8[:], root: json::Node?, dir: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    // A saved legacy preference must never cause an implicit external process launch.
    let selected = string_field(root,"model");
    if name != "voice.models" && local_commands::use_kasr(json::member(root,"model") != null,selected == "kasr") {
        if name == "voice.transcribe" {
            var text: u8[>..] = [];
            if !cli_media::transcribe_kasr(string_field(root,"path"),string_field(root,"language","auto"),text,err) { return false; }
            speech_result("kasr",text[..],out);
            return true;
        }
        if name == "voice.install" || name == "voice.uninstall" {
            return fail(err,"KASR is bundled with KChat. Install or update KChat to restore its resources.");
        }
        if name != "voice.status" { return fail(err,"Unknown voice command"); }
        kasr_json(out);
        return true;
    }
    var models: u8[>..] = [];
    let available = cli_media::model_root(dir, models);
    var exe: u8[>..] = [];
    let runtime = available && voice_client::find_whisper_cli(models[..], exe);
    if name == "voice.models" {
        out.push('[');
        kasr_json(out);
        if available {
            for i in voice::MODEL_COUNT { out.push(','); model_json(models[..], i, runtime, out); }
        }
        out.push(']'); return true;
    }
    if !available { return fail(err, "Voice models directory unavailable"); }
    let idx = model_index(selected);
    if idx < 0 { return fail(err, "Unknown model. See voice.models"); }
    if !cli_media::model_safe(models[..], idx) { return fail(err, "Unsafe local model path or invalid marker"); }
    if name == "voice.install" {
        if !cli_media::install(models[..], idx) { return fail(err, "Model download or integrity check failed"); }
    } else if name == "voice.uninstall" {
        if !cli_media::uninstall(models[..], idx) { return fail(err, "Cannot remove the selected model"); }
    } else if name == "voice.transcribe" {
        var text: u8[>..] = [];
        if !cli_media::transcribe(models[..], idx, string_field(root, "path"), string_field(root, "language", "auto"), text, err) { return false; }
        speech_result(voice::model_id(idx),text[..],out);
        return true;
    } else if name != "voice.status" { return fail(err, "Unknown voice command"); }
    model_json(models[..], idx, runtime, out);
    return true;
}

fn screen(name: const u8[:], root: json::Node?, out: u8[>..]&, err: u8[>..]&) -> bool {
    if name == "screen.status" || name == "screen.request" {
        let status = cli_media::access(name == "screen.request");
        out.push('{');
        json_codec::jb_str(out, "platform", cli_media::platform(), false);
        json_codec::jb_str(out, "status", status, true);
        if status != "granted" { json_codec::jb_str(out, "guidance", cli_media::guidance(), true); }
        out.push('}'); return true;
    }
    if name != "screen.capture" { return fail(err, "Unknown capture command"); }
    let mode = string_field(root, "mode", "interactive");
    let path = string_field(root, "output");
    let x = json_codec::j_i64(root, "x", -65537);
    let y = json_codec::j_i64(root, "y", -65537);
    let w = json_codec::j_i64(root, "width", 0);
    let h = json_codec::j_i64(root, "height", 0);
    if mode != "interactive" && mode != "region" { return fail(err, "mode must be interactive or region"); }
    if mode == "interactive" && (json::member(root, "x") || json::member(root, "y") || json::member(root, "width") || json::member(root, "height")) {
        return fail(err, "Set mode to region when providing coordinates");
    }
    if !cli_media::capture(path, mode == "region", x, y, w, h, err) { return false; }
    out.push('{');
    json_codec::jb_str(out, "output", path, false);
    json_codec::jb_str(out, "mode", mode, true);
    out.push('}'); return true;
}

fn translate(root: json::Node?, dir: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    let lang = string_field(root, "language", "auto");
    let text = string_field(root, "text");
    if lang != "auto" && lang != "zh" && lang != "en" && lang != "fa" { return fail(err, "language must be auto, zh, en or fa"); }
    if text.len > 2048 || trim(text).len == 0 { return fail(err, "Expected 1..2048 bytes of text"); }
    let key = string_field(root, "draftKey");
    let seq = translator::parse_draft_seq(key);
    if key.len > 0 && seq < 0 { return fail(err, "Invalid draft translation key"); }
    var prefs = preferences::Desktop { .. };
    let _ = preferences::load(dir, prefs);
    let target = if lang == "auto" { translator::detect_target_lang(text, prefs.zh, prefs.lang) }
                 else if lang == "zh" { translator::TARGET_ZH } else if lang == "fa" { translator::TARGET_FA } else { translator::TARGET_EN };
    var result: u8[>..] = [];
    var detail: u8[>..] = [];
    var provider: i32 = 0;
    if !translate_client::translate(text, target, prefs.zhipu_api_key[..], result, provider, detail) { return fail(err, "Translation provider request failed"); }
    out.push('{');
    json_codec::jb_str(out, "language", if target == translator::TARGET_ZH { "zh" } else if target == translator::TARGET_FA { "fa" } else { "en" }, false);
    if seq >= 0 { json_codec::jb_i64(out, "draftSequence", seq, true); }
    json_codec::jb_str(out, "text", result[..], true);
    json_codec::jb_str(out, "provider", if provider == translator::PROVIDER_ZHIPU { "zhipu" } else { "mymemory" }, true);
    out.push('}'); return true;
}

fn updates(gateway: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    var rel = release_info::ReleaseCheck { .. };
    var detail: u8[>..] = [];
    if !updater::check_latest(rel, detail, "", gateway) { return fail(err, "Could not read release metadata for this platform"); }
    out.push('{');
    json_codec::jb_str(out, "currentVersion", rel.current_version[..], false);
    json_codec::jb_str(out, "latestVersion", rel.latest_version[..], true);
    json_codec::jb_bool(out, "hasUpdate", rel.has_update, true);
    json_codec::jb_str(out, "target", rel.target[..], true);
    json_codec::jb_str(out, "assetName", rel.asset_name[..], true);
    json_codec::jb_i64(out, "assetSize", rel.asset_size, true);
    json_codec::jb_str(out, "notes", rel.notes[..], true);
    out.push('}'); return true;
}

fn execute(name: const u8[:], input: const u8[:], session: const preferences::SavedSession&, dir: const u8[:],
           out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, problem = json::parse(input, nodes, decoded);
    if problem.len > 0 || !root { return fail(err, "Invalid local command input"); }
    if name == "preferences.get" || name == "preferences.set" { return preference_command(name == "preferences.set", root, dir, out, err); }
    if starts_with(name, "drafts.") {
        let folder = if session.user_id.len == 0 && session.app_key.len == 0 {
            preferences::local_draft_dir(dir,session.server_url[..])
        } else {
            preferences::account_draft_dir(dir,session.server_url[..],session.org_id[..],session.app_key[..],session.user_id[..])
        };
        if folder.len == 0 { return fail(err,"Incomplete draft identity"); }
        return drafts(name, root, folder[..], out, err);
    }
    if starts_with(name, "outbox.") { return outbox(name, root, dir, out, err); }
    if starts_with(name, "screen.") { return screen(name, root, out, err); }
    if starts_with(name, "voice.") { return speech(name, root, dir, out, err); }
    if name == "translation.translate" { return translate(root, dir, out, err); }
    if name == "updates.check" { return updates(session.server_url[..], out, err); }
    return fail(err, "Unknown local command");
}
