// KChat Client Infrastructure Layer: Non-blocking Cloud & Local Speech-to-Text Client.
// Supports Zhipu AI GLM-ASR-2512 (reusing Settings Zhipu API Key), OpenAI-compatible
// /audio/transcriptions endpoints (e.g. OpenAI / Groq / local whisper.cpp server),
// and optional local whisper-cli fallback.

namespace voice_client;

import std;
import os;
import sync;
import time;
import crypto;
import hex;
import http.client;
import src.infrastructure.http_bridge;
import src.domain.voice;
import src.infrastructure.translate_client;

const ZHIPU_ASR_ENDPOINT: const u8[:] = "https://open.bigmodel.cn/api/paas/v4/audio/transcriptions";
const ZHIPU_ASR_MODEL:    const u8[:] = "glm-asr-2512";
const OPENAI_ASR_ENDPOINT: const u8[:] = "https://api.openai.com/v1/audio/transcriptions";
const ASR_BOUNDARY:       const u8[:] = "----KChatVoiceBoundary9f2a7c4e";

fn has_cloud_asr_config(pref_zhipu_key: const u8[:]) -> bool {
    var k: u8[>..] = [];
    if translate_client::resolve_zhipu_key(pref_zhipu_key, k) { return true; }
    if env("KCHAT_ASR_URL", k) && trim(k[..]).len > 0 { return true; }
    k.clear();
    if env("OPENAI_API_KEY", k) && trim(k[..]).len > 0 { return true; }
    return false;
}

fn resolve_asr_config(pref_zhipu_key: const u8[:],
                      url_out: u8[>..]&, model_out: u8[>..]&, key_out: u8[>..]&,
                      allow_private_out: bool&) -> bool {
    url_out.clear();
    model_out.clear();
    key_out.clear();
    allow_private_out = false;

    // 1) Explicit custom OpenAI-compatible ASR endpoint (supports local whisper.cpp server too)
    var ev: u8[>..] = [];
    if env("KCHAT_ASR_URL", ev) && trim(ev[..]).len > 0 {
        url_out.append(trim(ev[..]));
        allow_private_out = true;
        ev.clear();
        if env("KCHAT_ASR_MODEL", ev) && trim(ev[..]).len > 0 {
            model_out.append(trim(ev[..]));
        } else {
            model_out.append("whisper-1");
        }
        ev.clear();
        if env("KCHAT_ASR_KEY", ev) && trim(ev[..]).len > 0 {
            key_out.append(trim(ev[..]));
        } else {
            let _ = translate_client::resolve_zhipu_key(pref_zhipu_key, key_out);
        }
        return true;
    }

    // 2) Zhipu AI GLM-ASR-2512 (reuses Settings -> General Zhipu API Key)
    if translate_client::resolve_zhipu_key(pref_zhipu_key, key_out) {
        url_out.append(ZHIPU_ASR_ENDPOINT);
        ev.clear();
        if env("ZHIPU_ASR_MODEL", ev) && trim(ev[..]).len > 0 {
            model_out.append(trim(ev[..]));
        } else {
            model_out.append(ZHIPU_ASR_MODEL);
        }
        return true;
    }

    // 3) OpenAI Whisper API if OPENAI_API_KEY is exported in environment
    ev.clear();
    if env("OPENAI_API_KEY", ev) && trim(ev[..]).len > 0 {
        url_out.append(OPENAI_ASR_ENDPOINT);
        model_out.append("whisper-1");
        key_out.append(trim(ev[..]));
        return true;
    }
    return false;
}

fn transcribe_wav_http(wav: const u8[:], lang_hint: const u8[:], pref_zhipu_key: const u8[:],
                       out_text: u8[>..]&, err_out: u8[>..]&,
                       endpoint_override: const u8[:] = "", allow_local: bool = false) -> bool {
    out_text.clear();
    err_out.clear();
    if wav.len <= 44 {
        err_out.append("No speech audio captured");
        return false;
    }

    var url: u8[>..] = [];
    var model: u8[>..] = [];
    var key: u8[>..] = [];
    var allow_priv = allow_local;
    if endpoint_override.len > 0 {
        url.append(endpoint_override);
        model.append(ZHIPU_ASR_MODEL);
        let _ = translate_client::resolve_zhipu_key(pref_zhipu_key, key);
    } else if !resolve_asr_config(pref_zhipu_key, url, model, key, allow_priv) {
        err_out.append("Configure Zhipu API Key in Settings or enable macOS Speech");
        return false;
    }

    var body: u8[>..] = [];
    voice::build_asr_multipart(wav, model[..], lang_hint, ASR_BOUNDARY, body);

    var req = http::Request { .. };
    req.method.clear(); req.method.append("POST");
    req.url.clear(); req.url.append(url[..]);
    req.allow_private = allow_priv;
    req.follow_redirects = false;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 5000;
    req.timeout_ms = 25000;
    req.max_response_bytes = 262144;
    req.headers.append("Content-Type: multipart/form-data; boundary=");
    req.headers.append(ASR_BOUNDARY);
    req.headers.append("\r\nAccept: application/json\r\nAccept-Encoding: identity\r\n");
    if key.len > 0 {
        req.headers.append("Authorization: Bearer ");
        req.headers.append(key[..]);
        req.headers.append("\r\n");
    }
    req.body.append(body[..]);

    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    if !http_bridge::request(req, resp, herr) {
        let cap = if herr.len > 120 { 120 } else { herr.len };
        if cap > 0 { err_out.append(herr[..cap]); } else { err_out.append("Voice recognition network error"); }
        return false;
    }
    if resp.status >= 200 && resp.status < 300 {
        if voice::parse_asr_response(resp.body[..], out_text, err_out) {
            return true;
        }
        if err_out.len == 0 { err_out.append("No speech detected"); }
        return false;
    }
    let _ = voice::parse_asr_response(resp.body[..], out_text, err_out);
    if resp.status == 401 || resp.status == 403 {
        err_out.clear();
        err_out.append("Invalid Zhipu API Key");
    } else if err_out.len == 0 {
        err_out.append(str("ASR HTTP ", resp.status));
    }
    return false;
}

// ============================================================================
// Aster-aligned Local Whisper GGML Model Management
// ============================================================================
// Directory layout (mirrors Aster crates/voice):
//   ~/.config/kchat/voice-models/<model-id>/
//     ggml-*.bin   (atomically renamed from .part after streaming SHA-256 verification)
//     verified     ("<sha256> <bytes>\n" completion marker)

fn models_root_dir(out: u8[>..]&) -> bool {
    out.clear();
    var home: u8[>..] = [];
    if env("KCHAT_VOICE_MODELS_DIR", home) && trim(home[..]).len > 0 {
        out.append(trim(home[..]));
        return true;
    }
    home.clear();
    if env("HOME", home) && home.len > 0 {
        out.append(home[..]);
        out.append("/.config/kchat/voice-models");
        return true;
    }
    home.clear();
    if env("USERPROFILE", home) && home.len > 0 {
        out.append(home[..]);
        out.append("\\.config\\kchat\\voice-models");
        return true;
    }
    return false;
}

fn model_dir_path(models_root: const u8[:], idx: i32, out: u8[>..]&) {
    out.clear();
    out.append(models_root);
    if models_root.len > 0 && models_root[models_root.len - 1] != '/' && models_root[models_root.len - 1] != '\\' {
        out.push('/');
    }
    out.append(voice::model_id(idx));
}

fn model_file_path(models_root: const u8[:], idx: i32, out: u8[>..]&) {
    model_dir_path(models_root, idx, out);
    out.push('/');
    out.append(voice::model_file(idx));
}

fn model_marker_path(models_root: const u8[:], idx: i32, out: u8[>..]&) {
    model_dir_path(models_root, idx, out);
    out.append("/verified");
}

fn is_model_installed(models_root: const u8[:], idx: i32) -> bool {
    if models_root.len == 0 { return false; }
    var fpath: u8[>..] = [];
    model_file_path(models_root, idx, fpath);
    if stat_size(fpath[..], false) != voice::model_size(idx) { return false; }
    var mpath: u8[>..] = [];
    model_marker_path(models_root, idx, mpath);
    var got: u8[>..] = [];
    if !read_file(mpath[..], got) { return false; }
    var want: u8[>..] = [];
    voice::model_marker(idx, want);
    return trim(got[..]) == trim(want[..]);
}

fn remove_model(models_root: const u8[:], idx: i32) -> bool {
    if models_root.len == 0 { return false; }
    var dir: u8[>..] = [];
    model_dir_path(models_root, idx, dir);
    return os::remove_dir_all(dir[..]);
}

fn download_model_progress<OnProgress>(models_root: const u8[:], idx: i32,
                                       cancel_tok: sync::CancelToken, err: u8[>..]&) -> bool {
    err.clear();
    let ci = voice::clamp_model_idx(idx);
    if models_root.len == 0 {
        err.append("Voice models directory unavailable");
        return false;
    }
    var dir: u8[>..] = [];
    model_dir_path(models_root, ci, dir);
    if !os::make_dir_all(dir[..]) {
        err.append("Failed to create voice model directory");
        return false;
    }

    var final_path: u8[>..] = [];
    model_file_path(models_root, ci, final_path);
    var part_path: u8[>..] = [];
    part_path.append(final_path[..]);
    part_path.append(".part");
    var marker_path: u8[>..] = [];
    model_marker_path(models_root, ci, marker_path);

    let _ = os::delete_file(part_path[..]);
    if !write_file(part_path[..], "") {
        err.append("Failed to create partial model file");
        return false;
    }

    var mirror: u8[>..] = [];
    let _ = env("KCHAT_HF_MIRROR", mirror);
    var url: u8[>..] = [];
    voice::model_download_url(ci, trim(mirror[..]), url);

    let expected_size = voice::model_size(ci);
    let max_bytes = expected_size + 8388608; // allow tiny metadata margin; exact check enforced below

    var req = http::Request { .. };
    req.method.clear(); req.method.append("GET");
    req.url.clear(); req.url.append(url[..]);
    req.allow_private = true;
    req.follow_redirects = true;
    req.max_redirects = 8;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 8000;
    req.timeout_ms = 600000; // 10 min for large GGML files
    req.max_response_bytes = max_bytes;
    req.headers.append("User-Agent: KChat/voice-downloader\r\nAccept: application/octet-stream\r\n");

    var stream = http::Stream { .. };
    var herr: u8[>..] = [];
    if !http::stream_start(req, cancel_tok, 0, stream, herr) {
        let _ = os::delete_file(part_path[..]);
        if sync::cancel_token_is_canceled(cancel_tok) {
            err.append("Download cancelled");
        } else if herr.len > 0 {
            let cap = if herr.len > 110 { 110 } else { herr.len };
            err.append(herr[..cap]);
        } else {
            err.append("Model download connection failed");
        }
        return false;
    }
    defer http::stream_close(stream);

    if stream.status < 200 || stream.status >= 300 {
        let _ = os::delete_file(part_path[..]);
        err.append(str("Model download HTTP ", stream.status));
        return false;
    }

    let total = if stream.content_length > 0 { stream.content_length } else { expected_size };
    let t0_ns = time::monotonic_ns();
    var last_emit_ns = t0_ns;
    OnProgress(0, total, 0);

    var sha = crypto::sha256_init();
    var chunk: u8[>..] = [];
    chunk.resize(32768, 0);
    var flush_buf: u8[>..] = [];
    var written: i64 = 0;

    loop {
        if sync::cancel_token_is_canceled(cancel_tok) {
            let _ = os::delete_file(part_path[..]);
            err.append("Download cancelled");
            return false;
        }
        let n = http::stream_read(stream, chunk[..], 5000);
        if n == 0 { break; }
        if n == -3 { continue; }
        if n < 0 {
            let _ = os::delete_file(part_path[..]);
            if sync::cancel_token_is_canceled(cancel_tok) {
                err.append("Download cancelled");
            } else {
                err.append("Model download stream interrupted");
            }
            return false;
        }
        if written + n > max_bytes {
            let _ = os::delete_file(part_path[..]);
            err.append("Model file exceeded expected size");
            return false;
        }
        crypto::sha256_update(sha, chunk[0..n]);
        flush_buf.append(chunk[0..n]);
        written += n;
        if flush_buf.len >= 524288 {
            if !os::append_file(part_path[..], flush_buf[..]) {
                let _ = os::delete_file(part_path[..]);
                err.append("Failed writing model file");
                return false;
            }
            flush_buf.clear();
        }
        let now_ns = time::monotonic_ns();
        if now_ns - last_emit_ns >= 100000000 {
            let elapsed_ms = (now_ns - t0_ns) / 1000000;
            let bps = if elapsed_ms > 0 { (written * 1000) / elapsed_ms } else { 0 };
            let eff_tot = if total > written { total } else { written };
            OnProgress(written, eff_tot, bps);
            last_emit_ns = now_ns;
        }
    }

    if flush_buf.len > 0 {
        if !os::append_file(part_path[..], flush_buf[..]) {
            let _ = os::delete_file(part_path[..]);
            err.append("Failed flushing model file");
            return false;
        }
        flush_buf.clear();
    }

    if written != expected_size {
        let _ = os::delete_file(part_path[..]);
        err.append(str("Model size mismatch (", written, " != ", expected_size, ")"));
        return false;
    }

    let dig = crypto::sha256_final(sha);
    var got_hex: u8[>..] = [];
    hex::encode(got_hex, dig[..]);
    if got_hex[..] != voice::model_sha256(ci) {
        let _ = os::delete_file(part_path[..]);
        err.append("Model SHA-256 verification failed");
        return false;
    }

    if sync::cancel_token_is_canceled(cancel_tok) {
        let _ = os::delete_file(part_path[..]);
        err.append("Download cancelled");
        return false;
    }
    let _ = os::sync_file(part_path[..]);
    if !os::rename_file(part_path[..], final_path[..]) {
        let _ = os::delete_file(part_path[..]);
        err.append("Failed finalizing model file");
        return false;
    }
    var marker: u8[>..] = [];
    voice::model_marker(ci, marker);
    if !write_file_atomic(marker_path[..], marker[..]) {
        err.append("Failed writing verification marker");
        return false;
    }
    let elapsed_ms = (time::monotonic_ns() - t0_ns) / 1000000;
    let final_bps = if elapsed_ms > 0 { (written * 1000) / elapsed_ms } else { 0 };
    OnProgress(written, written, final_bps);
    return true;
}

fn find_whisper_cli(models_root: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var ev: u8[>..] = [];
    if env("KCHAT_WHISPER_CLI", ev) && trim(ev[..]).len > 0 && os::file_exists(trim(ev[..])) {
        out.append(trim(ev[..]));
        return true;
    }
    if models_root.len > 0 {
        var c0: u8[>..] = str(models_root, "/bin/whisper-cli");
        if os::file_exists(c0[..]) { out.append(c0[..]); return true; }
    }
    const CANDIDATES: const u8[:][5] = [
        "/opt/homebrew/bin/whisper-cli",
        "/usr/local/bin/whisper-cli",
        "/usr/bin/whisper-cli",
        "/opt/homebrew/bin/whisper-cpp",
        "/usr/local/bin/whisper-cpp",
    ];
    for c in CANDIDATES {
        if os::file_exists(c) { out.append(c); return true; }
    }
    return false;
}

fn push_argv_z(buf: u8[>..]&, arg: const u8[:]) {
    buf.append(arg);
    buf.push(0);
}

fn transcribe_local_whisper(cli_path: const u8[:], model_path: const u8[:], wav_path: const u8[:],
                            lang_hint: const u8[:], out_text: u8[>..]&, err_out: u8[>..]&) -> bool {
    out_text.clear();
    err_out.clear();
    if cli_path.len == 0 || model_path.len == 0 || wav_path.len == 0 { return false; }
    var out_file: u8[>..] = str(wav_path, ".txt");
    var err_file: u8[>..] = str(wav_path, ".err");
    defer {
        let _ = os::delete_file(out_file[..]);
        let _ = os::delete_file(err_file[..]);
    };
    var argv: u8[>..] = [];
    push_argv_z(argv, cli_path);
    push_argv_z(argv, "-m");
    push_argv_z(argv, model_path);
    push_argv_z(argv, "-f");
    push_argv_z(argv, wav_path);
    push_argv_z(argv, "-nt");
    push_argv_z(argv, "-np");
    push_argv_z(argv, "-l");
    push_argv_z(argv, if lang_hint.len > 0 { lang_hint } else { "auto" });
    argv.push(0);

    let pid = spawn(argv[..], out_file[..], err_file[..], 30000);
    if pid < 0 {
        err_out.append("Failed to start whisper-cli");
        return false;
    }
    let code = wait(pid as u64);
    child_close(pid as u64);
    if code != 0 {
        err_out.append(str("whisper-cli exited ", code));
        return false;
    }
    var raw: u8[>..] = [];
    if !read_file(out_file[..], raw) { return false; }
    let t = trim(raw[..]);
    if t.len == 0 {
        err_out.append("No speech detected");
        return false;
    }
    out_text.append(t);
    return true;
}
