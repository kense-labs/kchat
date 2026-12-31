// KChat CLI device-local commands. No gateway or credential fields are writable here.
namespace local_commands;

import std;
import src.domain.cli_contract;

fn register(ops: cli_contract::Operation[>..]&) {
    cli_contract::add(ops, "preferences.get", "Read non-sensitive desktop preferences", "", false, false);
    cli_contract::add(ops, "preferences.set", "Patch desktop preferences without changing account, gateway or credentials", "language?:string,theme?:string,accent?:integer,fontSizeLevel?:integer,reducedMotion?:boolean,compactDensity?:boolean,modifiedReturn?:boolean,notifySound?:boolean,notifyDnd?:boolean,notifyPreview?:boolean,notifyDockBadge?:boolean,notifyMentionOnly?:boolean,voiceModel?:string,voiceEngine?:string,voiceAutoTranslate?:boolean,screenshotHideWindow?:boolean", true, false);
    cli_contract::add(ops, "drafts.list", "List local draft metadata without message text", "", false, false);
    cli_contract::add(ops, "drafts.get", "Read one local draft (channel 1 direct, 2 group)", "targetId:string,channel?:integer", false, false);
    cli_contract::add(ops, "drafts.set", "Save one local draft without sending it", "targetId:string,channel?:integer,text:string", true, false);
    cli_contract::add(ops, "drafts.delete", "Delete exactly one local draft", "targetId:string,channel?:integer", true, false);
    cli_contract::add(ops, "outbox.list", "List pending local messages without message bodies", "", false, false);
    cli_contract::add(ops, "outbox.get", "Inspect one queued message without sending it", "clientUid:string", false, false);
    cli_contract::add(ops, "outbox.delete", "Remove one queued message locally, without recalling a sent message", "clientUid:string", true, false);
    cli_contract::add(ops, "screen.status", "Check screen capture access without requesting or capturing", "", false, false);
    cli_contract::add(ops, "screen.request", "Ask macOS for screen recording access without taking a screenshot", "", true, false);
    cli_contract::add(ops, "screen.capture", "Save a new local PNG using interactive selection or an explicit region (x, y, width, height)", "output:string,mode?:string,x?:integer,y?:integer,width?:integer,height?:integer", true, false);
    cli_contract::add(ops, "voice.models", "List bundled KASR first, then optional legacy speech models", "", false, false);
    cli_contract::add(ops, "voice.status", "Check bundled KASR or an explicitly selected model", "model?:string", false, false);
    cli_contract::add(ops, "voice.install", "Download and verify an optional Whisper model", "model:string", true, false);
    cli_contract::add(ops, "voice.uninstall", "Remove one optional Whisper model", "model:string", true, false);
    cli_contract::add(ops, "voice.transcribe", "Offline KASR Mandarin by default. Supply a 16 kHz mono PCM16 WAV up to 60 seconds.", "path:string,model?:string,language?:string", false, false);
    cli_contract::add(ops, "translation.translate", "Translate via Zhipu or MyMemory (auto, zh, en, fa). Optional desktop draftKey correlates an asynchronous preview", "text:string,language?:string,draftKey?:string", true, false);
    cli_contract::add(ops, "updates.check", "Check the current platform release without downloading or installing", "", false, false);
}

fn draft_valid(channel: i64, target_bytes: i64, text_bytes: i64) -> bool
    ensures addressed: !result || ((channel == 1 || channel == 2) && target_bytes > 0 && target_bytes <= 128)
    ensures bounded: !result || (text_bytes > 0 && text_bytes <= 2048)
{
    return (channel == 1 || channel == 2) && target_bytes > 0 && target_bytes <= 128 &&
           text_bytes > 0 && text_bytes <= 2048;
}

fn valid_region(x: i64, y: i64, width: i64, height: i64) -> bool
    ensures origin: !result || (x >= -65536 && x <= 65536 && y >= -65536 && y <= 65536)
    ensures positive_area: !result || (width >= 1 && width <= 16384 && height >= 1 && height <= 16384)
{
    return x >= -65536 && x <= 65536 && y >= -65536 && y <= 65536 &&
           width > 0 && width <= 16384 && height > 0 && height <= 16384;
}

fn appearance_valid(accent: i64, font_size: i64) -> bool
    ensures valid_palette: !result || (accent >= 0 && accent <= 5)
    ensures valid_size: !result || (font_size >= 0 && font_size <= 2)
{
    return accent >= 0 && accent <= 5 && font_size >= 0 && font_size <= 2;
}

fn use_kasr(has_model: bool, requests_kasr: bool) -> bool
    ensures default_model: has_model || result
    ensures explicit_model: !has_model || result == requests_kasr
    ensures legacy_opt_in: result || (has_model && !requests_kasr)
{
    return !has_model || requests_kasr;
}

fn simple_path(path: const u8[:]) -> bool {
    if path.len == 0 || path.len > 4096 { return false; }
    for b in path { if b < 32 || b == 127 { return false; } }
    return true;
}
