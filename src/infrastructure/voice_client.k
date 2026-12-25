// KChat Client Infrastructure Layer: Non-blocking Cloud & Local Speech-to-Text Client.
// Supports Zhipu AI GLM-ASR-2512 (reusing Settings Zhipu API Key), OpenAI-compatible
// /audio/transcriptions endpoints (e.g. OpenAI / Groq / local whisper.cpp server),
// and optional local whisper-cli fallback.

namespace voice_client;

import std;
import os;
import http.client;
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
    if !http::request(req, resp, herr) {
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
