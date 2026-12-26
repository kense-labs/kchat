// Opt-in integration check using the real downloader in an isolated model store.
// k --locked --offline --debug voice_live.k (compiler offline, test uses HTTPS)
import std;
import os;
import sync;
import src.infrastructure.voice_client;
import src.domain.voice;
import src.domain.translator;

fn main() {
    var root: u8[>..] = [];
    assert(os::create_temp_dir("kchat-voice", root));
    defer { let _ = os::remove_dir_all(root[..]); };
    let idx = voice::model_index_by_id("whisper-tiny");
    assert(idx == voice::MODEL_TINY);
    // Exercise the draft translation path with a multibyte recognition result.
    var draft: u8[..2048] = "";
    translator::cpy2048(draft, "语音输入");
    assert(translator::detect_target_lang(draft[..], true) == translator::TARGET_EN);
    var key: u8[>..] = [];
    translator::format_draft_key(42, key);
    assert(translator::parse_draft_seq(key[..]) == 42);
    assert(translator::parse_draft_seq(draft[..]) == -1);
    let tok = sync::cancel_token_new();
    defer sync::cancel_token_release(tok);
    var err: u8[>..] = [];
    var path: u8[>..] = [];
    voice_client::model_file_path(root[..], idx, path);
    let part = str(path[..], ".part");
    let canceled = sync::cancel_token_new();
    defer sync::cancel_token_release(canceled);
    let interrupted = voice_client::download_model_progress(root[..], idx, canceled, err) { done, total, bps =>
        if done == 0 { sync::cancel_token_cancel(canceled); }
    };
    assert(!interrupted && err[..] == "Download cancelled");
    assert(!os::file_exists(part[..]) && !voice_client::is_model_installed(root[..], idx));
    let ok = voice_client::download_model_progress(root[..], idx, tok, err) { done, total, bps =>
        assert(done >= 0 && total >= done && bps >= 0);
    };
    if !ok { write_stderr(str(err[..], "\n")); }
    assert(ok && voice_client::is_model_installed(root[..], idx));
    assert(!os::file_exists(part[..]));
    assert(write_file(path[..], "truncated"));
    assert(!voice_client::is_model_installed(root[..], idx));
    assert(voice_client::remove_model(root[..], idx));
    write_stdout("Voice model cancel, retry, verified install, truncation and removal passed\n");
}
