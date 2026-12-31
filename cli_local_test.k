import std;
import os;
import src.application.cli_local;
import src.domain.local_commands;
import src.domain.cli_contract;
import src.infrastructure.preferences;
import src.infrastructure.dictation;
import json;

fn check_speech(dir: const u8[:]) {
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    var session = preferences::SavedSession { .. };
    assert(local_commands::use_kasr(false,false) && local_commands::use_kasr(true,true));
    assert(!local_commands::use_kasr(true,false));
    assert(cli_local::execute("preferences.get","{}",session,dir,out,err));
    assert(find(out[..],"\"voiceModel\":\"kasr\"") >= 0);
    assert(find(out[..],"\"theme\":\"system\"") >= 0);
    assert(cli_local::execute("preferences.set","{\"theme\":\"dark\"}",session,dir,out,err));
    assert(find(out[..],"\"theme\":\"dark\"") >= 0);
    assert(cli_local::execute("preferences.set","{\"theme\":\"system\"}",session,dir,out,err));
    assert(find(out[..],"\"theme\":\"system\"") >= 0);
    assert(cli_local::execute("preferences.set","{\"voiceModel\":\"whisper-base\"}",session,dir,out,err));
    assert(cli_local::execute("voice.status","{}",session,dir,out,err));
    assert(find(out[..],"\"model\":\"kasr\"") >= 0 && find(out[..],"\"runtimeAvailable\":true") >= 0);
    assert(find(out[..],"\"bytes\":49852403") >= 0 &&
           find(out[..],"77e634e6b16298862169df056b9f279dc9d4fd13f982eccc4f690c86a35e1bdd") >= 0);
    assert(find(out[..],if dictation::installed() { "\"installed\":true" } else { "\"installed\":false" }) >= 0);
    assert(cli_local::execute("voice.status","{\"model\":\"whisper-base\"}",session,dir,out,err));
    assert(find(out[..],"\"model\":\"whisper-base\"") >= 0);
    assert(cli_local::execute("voice.models","{}",session,dir,out,err));
    assert(starts_with(out[..],"[{\"model\":\"kasr\"") && find(out[..],"whisper-tiny") >= 0);
    assert(!cli_local::execute("voice.status","{\"model\":\"unknown\"}",session,dir,out,err));
    assert(!cli_local::execute("voice.transcribe","{\"path\":\"\",\"language\":\"en\"}",session,dir,out,err));
    assert(find(err[..],"KASR") >= 0 && find(err[..],"whisper-cli") < 0);
    assert(!cli_local::execute("voice.transcribe","{\"path\":\"\"}",session,dir,out,err));
    assert(find(err[..],"16 kHz") >= 0);
    assert(!cli_local::execute("voice.uninstall","{\"model\":\"kasr\"}",session,dir,out,err));
    assert(!cli_local::execute("voice.install","{\"model\":\"kasr\"}",session,dir,out,err));
    // Optional public Mandarin fixture. No recordings, network requests or model downloads.
    var wav: u8[>..] = [];
    if env("KCHAT_KASR_TEST_WAV",wav) && wav.len > 0 {
        var input: u8[>..] = [];
        input.append("{\"path\":");
        json::format_string(input,wav[..]);
        input.push('}');
        assert(cli_local::execute("voice.transcribe",input[..],session,dir,out,err));
        assert(find(out[..],"\"model\":\"kasr\"") >= 0 && find(out[..],"欢迎大家来体验达摩院推出的语音识别模型。") >= 0);
        print("KASR public Mandarin WAV matched\n");
    }
    assert(cli_local::execute("preferences.set","{\"voiceModel\":\"kasr\"}",session,dir,out,err));
}

fn check_draft_scopes(dir: const u8[:]) {
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    var saved = preferences::SavedDrafts { .. };
    saved.drafts.push(preferences::DraftEntry {target:"peer",text:"legacy",..});
    assert(preferences::save_drafts(dir,saved));
    var s = preferences::SavedSession {server_url:"https://one.test",org_id:"100001",app_key:"app",user_id:"A",..};
    assert(cli_local::execute("drafts.list","{}",s,dir,out,err) && out[..] == "[]");
    assert(cli_local::execute("drafts.set","{\"targetId\":\"peer\",\"text\":\"A only\"}",s,dir,out,err));
    let a = preferences::account_draft_dir(dir,"https://one.test/","","app","A");
    assert(preferences::load_drafts(a[..],saved) && saved.drafts.len == 1 && saved.drafts[0].text[..] == "A only");
    s.user_id = "B";
    assert(cli_local::execute("drafts.list","{}",s,dir,out,err) && out[..] == "[]");
    assert(cli_local::execute("drafts.set","{\"targetId\":\"peer\",\"text\":\"B only\"}",s,dir,out,err));
    s.user_id = "A";
    s.org_id = "2";
    assert(cli_local::execute("drafts.list","{}",s,dir,out,err) && out[..] == "[]");
    s.org_id = "100001";
    s.app_key = "another";
    assert(cli_local::execute("drafts.list","{}",s,dir,out,err) && out[..] == "[]");
    s.app_key = "app";
    s.server_url = "https://two.test";
    assert(cli_local::execute("drafts.list","{}",s,dir,out,err) && out[..] == "[]");
    s.server_url = "https://one.test";
    s.user_id.clear();
    assert(!cli_local::execute("drafts.list","{}",s,dir,out,err));
    s.app_key.clear();
    assert(cli_local::execute("drafts.list","{}",s,dir,out,err) && out[..] == "[]");
    assert(cli_local::execute("drafts.set","{\"targetId\":\"peer\",\"text\":\"guest\"}",s,dir,out,err));
    s.server_url = "https://two.test";
    assert(cli_local::execute("drafts.list","{}",s,dir,out,err) && out[..] == "[]");
    s.server_url = "https://one.test";
    s.user_id = "A";
    s.app_key = "app";
    assert(cli_local::execute("drafts.get","{\"targetId\":\"peer\"}",s,dir,out,err) && find(out[..],"A only") >= 0);
    assert(preferences::load_drafts(dir,saved) && saved.drafts.len == 1 && saved.drafts[0].text[..] == "legacy");
}

fn main() {
    var ops: cli_contract::Operation[>..] = [];
    local_commands::register(ops);
    assert(ops.len == 19);
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("cli-proof-",dir));
    defer { let _ = os::remove_dir_all(dir[..]); };
    check_draft_scopes(dir[..]);
    check_speech(dir[..]);
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    var s = preferences::SavedSession { .. };
    var p = preferences::Desktop { .. };
    p.zhipu_api_key.append("test-dummy-never-print");
    p.server_url.append("https://example.test");
    assert(preferences::save(dir[..],p));
    assert(cli_local::execute("preferences.set", "{\"theme\":\"light\",\"language\":\"en\",\"screenshotHideWindow\":true}", s,dir[..],out,err));
    assert(find(out[..],"test-dummy") < 0 && find(out[..],"example.test") < 0);
    assert(preferences::load(dir[..],p) && p.zhipu_api_key[..] == "test-dummy-never-print" && p.screenshot_hide_window);
    assert(cli_local::execute("drafts.set", "{\"targetId\":\"test\",\"text\":\"hello世界\"}",s,dir[..],out,err));
    assert(cli_local::execute("drafts.list", "{}",s,dir[..],out,err) && find(out[..],"hello") < 0);
    assert(cli_local::execute("drafts.get", "{\"targetId\":\"test\"}",s,dir[..],out,err) && find(out[..],"hello") >= 0);
    assert(cli_local::execute("drafts.delete", "{\"targetId\":\"test\"}",s,dir[..],out,err));
    assert(cli_local::execute("drafts.list", "{}",s,dir[..],out,err) && out[..] == "[]");
    var queue = preferences::SavedOutbox { .. };
    queue.items.push(preferences::OutboxEntry {client_uid:"test",target_id:"demo",msg_content:"{\"password\":\"dummy\",\"text\":\"hello\"}",..});
    assert(preferences::save_outbox(dir[..],queue));
    assert(cli_local::execute("outbox.get", "{\"clientUid\":\"test\"}",s,dir[..],out,err) && find(out[..],"dummy") < 0 && find(out[..],"hello") >= 0);
    assert(cli_local::execute("outbox.delete", "{\"clientUid\":\"test\"}",s,dir[..],out,err));
    assert(cli_local::execute("outbox.list", "{}",s,dir[..],out,err) && out[..] == "[]");
    // Worst-case escaped payloads previously exceeded the 128 KiB snapshot cap.
    queue.items.clear();
    queue.scope = preferences::outbox_scope("https://one.test", "org", "app", "me");
    var large = preferences::OutboxEntry {target_id:"demo",msg_type:"kchat:text",..};
    for _ in 4096 { large.msg_content.push('\\'); }
    for i in 64 {
        large.client_uid.clear();
        large.client_uid.append(str("item-", i));
        queue.items.push(large);
    }
    assert(preferences::save_outbox(dir[..], queue));
    assert(stat_size(str(dir[..], "/outbox.json"), false) > 131072);
    assert(cli_local::execute("outbox.delete", "{\"clientUid\":\"item-49\"}", s,dir[..],out,err));
    var remaining = preferences::SavedOutbox { .. };
    assert(preferences::load_outbox(dir[..], remaining) && remaining.items.len == 63);
    assert(remaining.items[49].client_uid[..] == "item-50" && remaining.items[49].msg_content[..] == large.msg_content[..]);
    assert(remaining.scope[..] == queue.scope[..]);
    queue.items.push(large);
    assert(!preferences::save_outbox(dir[..], queue));
    assert(preferences::load_outbox(dir[..], remaining) && remaining.items.len == 63);
    assert(cli_local::execute("voice.models","{}",s,dir[..],out,err) && find(out[..],"whisper-tiny") >= 0);
    assert(!cli_local::execute("voice.uninstall", "{\"model\":\"bad\"}",s,dir[..],out,err));
    assert(!cli_local::execute("screen.capture", "{\"mode\":\"region\",\"output\":\"no-capture.png\"}",s,dir[..],out,err));
    print("cli local isolated tests passed\n");
}
