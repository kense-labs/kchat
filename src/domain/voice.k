// KChat Client Domain Layer: Pure Voice Dictation State Machine, Audio Level Meter,
// 16 kHz Mono PCM16 WAV Encoder, and OpenAI/Zhipu ASR Multipart Codec.
// Zero I/O; safe for headless tests and native K formal verification.

namespace voice;

import std;
import json;
import src.domain.json_codec;

const PHASE_IDLE:       i32 = 0;
const PHASE_STARTING:   i32 = 1;
const PHASE_LISTENING:  i32 = 2;
const PHASE_FINALIZING: i32 = 3;

const ENGINE_AUTO:   i32 = 0;
const ENGINE_SYSTEM: i32 = 1;
const ENGINE_ZHIPU:  i32 = 2;
const ENGINE_KASR:  i32 = 3; // Local backend for the default preference (wire value 0).

// Pinned multilingual speech models (Aster-style manifest: exact byte size + SHA-256 verification).
// Supports 99 languages including Chinese (zh), English (en), and Persian (fa).
const MODEL_TINY:  i32 = 0;
const MODEL_BASE:  i32 = 1;
const MODEL_SMALL: i32 = 2;
const MODEL_COUNT: i32 = 3;

const HF_DEFAULT_BASE: const u8[:] = "https://huggingface.co";
const HF_WHISPER_REPO: const u8[:] = "/ggerganov/whisper.cpp/resolve/main/";

fn clamp_model_idx(idx: i32) -> i32
    ensures valid_model_idx: result >= 0 && result < MODEL_COUNT
{
    if idx == MODEL_BASE { return MODEL_BASE; }
    if idx == MODEL_SMALL { return MODEL_SMALL; }
    return MODEL_TINY;
}

fn model_id(idx: i32) -> const u8[:] {
    let i = clamp_model_idx(idx);
    if i == MODEL_BASE { return "whisper-base"; }
    if i == MODEL_SMALL { return "whisper-small-q5"; }
    return "whisper-tiny";
}

fn model_name(idx: i32) -> const u8[:] {
    let i = clamp_model_idx(idx);
    if i == MODEL_BASE { return "Whisper Base"; }
    if i == MODEL_SMALL { return "Whisper Small Q5"; }
    return "Whisper Tiny";
}

fn model_file(idx: i32) -> const u8[:] {
    let i = clamp_model_idx(idx);
    if i == MODEL_BASE { return "ggml-base.bin"; }
    if i == MODEL_SMALL { return "ggml-small-q5_1.bin"; }
    return "ggml-tiny.bin";
}

fn model_size(idx: i32) -> i64
    ensures pos_size: result > 0
{
    let i = clamp_model_idx(idx);
    if i == MODEL_BASE { return 147951465; }
    if i == MODEL_SMALL { return 190085487; }
    return 77691713;
}

fn model_sha256(idx: i32) -> const u8[:] {
    let i = clamp_model_idx(idx);
    if i == MODEL_BASE { return "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"; }
    if i == MODEL_SMALL { return "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb"; }
    return "be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21";
}

// Keep the bound proof in clamp_model_idx. The builtin verifier cannot
// reason directly about byte-slice equality branches in this lookup.
fn model_index_by_id(id: const u8[:]) -> i32
{
    var idx = MODEL_TINY;
    if id == "whisper-base" { idx = MODEL_BASE; }
    else if id == "whisper-small-q5" { idx = MODEL_SMALL; }
    return clamp_model_idx(idx);
}

fn model_marker(idx: i32, out: u8[>..]&) {
    out.clear();
    out.append(model_sha256(idx));
    out.append("  ");
    out.append(model_file(idx));
    out.push('\n');
}

fn model_download_url(idx: i32, mirror_base: const u8[:], out: u8[>..]&) {
    out.clear();
    let base = trim(mirror_base);
    if base.len > 0 {
        var n = base.len;
        while n > 0 && base[n - 1] == '/' { n -= 1; }
        out.append(base[0..n]);
    } else {
        out.append(HF_DEFAULT_BASE);
    }
    out.append(HF_WHISPER_REPO);
    out.append(model_file(idx));
}

const SAMPLE_RATE:   i32 = 16000;
const MAX_SECONDS:   i64 = 60;
const MAX_PCM_BYTES: i64 = 1920000; // 16000 Hz * 2 bytes * 60 s
const TAP_MS:        i64 = 300;
const STEP_MS:       i64 = 60;
const WAVE_BARS:     i64 = 36;

// Pure log2 approximation for positive f32 values without external math dependency.
fn approx_log2(x: f32) -> f32 {
    if x <= 0.0 { return -30.0; }
    var v = x;
    var exp: i32 = 0;
    var iter: i32 = 0;
    while v >= 2.0 && iter < 40 {
        v = v * 0.5;
        exp += 1;
        iter += 1;
    }
    while v < 1.0 && iter < 40 {
        v = v * 2.0;
        exp -= 1;
        iter += 1;
    }
    // v is now in [1.0, 2.0); quadratic mantissa approximation accurate within 0.008.
    let f = v - 1.0;
    let frac = f * (1.3465 - 0.3465 * f);
    return exp + frac;
}

// KCode-calibrated RMS -> [0.0, 1.0] speech loudness normalizer (-50 dB floor .. -12 dB ceiling).
fn normalize_rms(rms: f32) -> f32 {
    if !(rms > 0.000001) { return 0.0; }
    // 20 * log10(rms) = 20 * log10(2) * log2(rms) ≈ 6.0206 * log2(rms)
    let db = 6.0206 * approx_log2(rms);
    let norm = (db + 50.0) / 38.0;
    if !(norm > 0.0) { return 0.0; }
    if norm >= 1.0 { return 1.0; }
    return norm;
}

// Computes normalized [0.0, 1.0] amplitude RMS over signed 16-bit little-endian PCM bytes.
fn pcm16_rms(pcm: const u8[:]) -> f32 {
    let samples = pcm.len / 2;
    if samples <= 0 { return 0.0; }
    var sum_sq: f64 = 0.0;
    var i: i64 = 0;
    while i + 1 < pcm.len {
        let lo = pcm[i] as u32;
        let hi = pcm[i + 1] as u32;
        let u = lo | (hi << 8);
        let s: i32 = if u >= 32768 { (u as i32) - 65536 } else { u as i32 };
        let f = (s as f64) / 32768.0;
        sum_sq += f * f;
        i += 2;
    }
    let mean = sum_sq / samples;
    if mean <= 0.0 { return 0.0; }
    // Newton-Raphson square root (8 iterations -> full f32 precision, pure arithmetic).
    var r = mean;
    if r < 1.0 { r = 0.5 * (r + 1.0); }
    for _ in 8 {
        if r <= 0.0 { break; }
        r = 0.5 * (r + mean / r);
    }
    return r as f32;
}

// Formally verified integer bar height in tenths of dp: [30, 160] for level_pct in [0, 100].
fn bar_height_tenths(level_pct: i32) -> i32
    ensures valid_bar_tenths: result >= 30 && result <= 160
{
    let a = if level_pct <= 0 { 0 } else if level_pct >= 100 { 100 } else { level_pct };
    let h = (12800 + 1472 * a) / 1000;
    if h < 30 { return 30; }
    if h > 160 { return 160; }
    return h;
}

// KCode VoiceWave bar height in dp: [3.0, 16.0] from normalized level [0.0, 1.0].
fn bar_height(level: f32) -> f32 {
    var a = level;
    if !(a > 0.0) { a = 0.0; }
    if a > 1.0 { a = 1.0; }
    let pct = (a * 100.0 + 0.5) as! i32;
    return (bar_height_tenths(pct) as f32) / 10.0;
}

// Classifies whether a hold duration should cancel as an accidental tap (< 300ms).
fn is_short_tap(held_ms: i64) -> bool
    ensures tap_rule: result == (held_ms < TAP_MS)
{
    return held_ms < TAP_MS;
}

// Whether a key/button release after capture startup should submit audio for transcription.
// Uses post-open capture elapsed time and captured PCM bytes so slow USB/Display mics
// waking up CoreAudio never misclassify a click-to-toggle tap as a completed hold.
fn should_finish_on_release(capture_elapsed_ms: i64, captured_pcm_bytes: i64) -> bool
    ensures valid_release: result == (capture_elapsed_ms >= TAP_MS && captured_pcm_bytes >= 3200)
{
    return capture_elapsed_ms >= TAP_MS && captured_pcm_bytes >= 3200;
}

// Delegate notifications already queued on the main queue may arrive after
// cancellation, or after another recognition request has taken its place.
fn accepts_speech_event(task: u64, current: u64, done: bool) -> bool
    ensures live_task: result == (task != 0 && task == current && !done)
{
    return task != 0 && task == current && !done;
}

fn pending_transcript(serial: i64, expected: i64, phase: i32) -> bool
    ensures current: result == (serial > 0 && serial == expected && phase == PHASE_FINALIZING)
{
    return serial > 0 && serial == expected && phase == PHASE_FINALIZING;
}

// Measured from the end of recording, independent of the wall clock.
fn recognition_expired(started: i64, now: i64) -> bool
    ensures valid_clock: !result || (started >= 0 && now >= started)
    ensures deadline: started < 0 || now < started || result == (now - started >= 60000)
{
    return started >= 0 && now >= started && now - started >= 60000;
}

fn is_active_phase(phase: i32) -> bool
    ensures active_def: result == (phase == PHASE_STARTING || phase == PHASE_LISTENING || phase == PHASE_FINALIZING)
{
    return phase == PHASE_STARTING || phase == PHASE_LISTENING || phase == PHASE_FINALIZING;
}

// KASR is packaged with the app. Loading and integrity checks run only on
// the voice worker. A missing resource never grants consent for cloud speech.
fn resolve_engine(pref: i32, cloud: bool, system: bool) -> i32
    ensures bounded: result >= ENGINE_AUTO && result <= ENGINE_KASR
    ensures cloud_consent: (result == ENGINE_ZHIPU) == (pref == ENGINE_ZHIPU && cloud)
    ensures offline: (result == ENGINE_KASR) == (pref == ENGINE_AUTO)
    ensures native: (result == ENGINE_SYSTEM) == (system && pref == ENGINE_SYSTEM)
    ensures missing: (result == ENGINE_AUTO) == (pref != ENGINE_AUTO && !(pref == ENGINE_ZHIPU && cloud) && !(system && pref == ENGINE_SYSTEM))
{
    if pref == ENGINE_AUTO { return ENGINE_KASR; }
    if pref == ENGINE_ZHIPU && cloud { return ENGINE_ZHIPU; }
    if pref == ENGINE_SYSTEM && system { return ENGINE_SYSTEM; }
    return ENGINE_AUTO;
}

fn accepts_worker_input(engine: i32, size_bytes: i64, serial: i64) -> bool
    ensures bounded: result == (serial > 0 && size_bytes > 44 && size_bytes <= MAX_PCM_BYTES + 44 &&
        (engine == ENGINE_KASR || engine == ENGINE_ZHIPU))
{
    return serial > 0 && size_bytes > 44 && size_bytes <= MAX_PCM_BYTES + 44 &&
        (engine == ENGINE_KASR || engine == ENGINE_ZHIPU);
}

// Platform status codes: granted 1, undetermined 0, restricted -1, unavailable 2.
// A non-macOS capture device is opened by SDL without a macOS permission API.
fn may_record(backend: i32, mac: bool, mic: i32, speech: i32) -> bool
    ensures usable: !result || backend == ENGINE_SYSTEM || backend == ENGINE_KASR || backend == ENGINE_ZHIPU
    ensures mic_consent: !result || mic == 1 || (!mac && mic == 2)
    ensures speech_consent: !result || backend != ENGINE_SYSTEM || (mac && speech == 1)
    ensures ready: result == ((mic == 1 || (!mac && mic == 2)) &&
        (backend == ENGINE_KASR || backend == ENGINE_ZHIPU || (backend == ENGINE_SYSTEM && mac && speech == 1)))
{
    if mic != 1 && (mac || mic != 2) { return false; }
    if backend == ENGINE_SYSTEM { return mac && speech == 1; }
    return backend == ENGINE_KASR || backend == ENGINE_ZHIPU;
}

// Rolling KCode-style audio level meter (60 ms steps, 0.62 exponential release decay).
struct Meter {
    started_ms: i64       = 0,
    filled:     i64       = 0,
    pending:    f32       = 0.0,
    frozen:     bool      = false,
    bars:       f32[>..]  = [],
}

fn meter_reset(m: Meter&) {
    m.started_ms = 0;
    m.filled = 0;
    m.pending = 0.0;
    m.frozen = false;
    m.bars.clear();
}

fn meter_start(m: Meter&, now_ms: i64) {
    meter_reset(m);
    m.started_ms = now_ms;
}

fn meter_freeze(m: Meter&) {
    if m.started_ms > 0 { m.frozen = true; }
}

fn meter_record(m: Meter&, now_ms: i64, rms: f32) -> bool {
    if m.started_ms <= 0 || m.frozen { return false; }
    let lv = normalize_rms(rms);
    if lv > m.pending { m.pending = lv; }
    let elapsed = if now_ms > m.started_ms { now_ms - m.started_ms } else { 0 };
    let due = elapsed / STEP_MS + 1;
    if m.filled >= due { return false; }
    var steps: i64 = due - m.filled;
    if steps > WAVE_BARS {
        m.filled = due - WAVE_BARS;
        steps = WAVE_BARS;
    }
    while m.filled < due {
        let prev = if m.bars.len > 0 { m.bars[m.bars.len - 1] } else { 0.0 };
        let decayed = prev * 0.62;
        let next_v = if m.pending > decayed { m.pending } else { decayed };
        m.bars.push(next_v);
        if m.bars.len > WAVE_BARS {
            let drop = m.bars.len - WAVE_BARS;
            for k in 0..WAVE_BARS {
                m.bars[k] = m.bars[k + drop];
            }
            m.bars.resize(WAVE_BARS, 0.0);
        }
        m.filled += 1;
    }
    m.pending = 0.0;
    return true;
}

fn push_u16_le(out: u8[>..]&, v: u32) {
    out.push((v & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
}

fn push_u32_le(out: u8[>..]&, v: u32) {
    out.push((v & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 24) & 0xff) as! u8);
}

// Encodes 16-bit mono signed little-endian PCM bytes into a standard 44-byte-header RIFF/WAVE buffer.
fn encode_wav(pcm: const u8[:], sample_rate: i32, out: u8[>..]&)
    requires valid_rate: sample_rate > 0
    requires bounded_pcm: pcm.len >= 0 && pcm.len <= MAX_PCM_BYTES
{
    out.clear();
    let data_len = pcm.len as u32;
    let riff_len = 36 + data_len;
    let sr = sample_rate as u32;
    let byte_rate = sr * 2;
    out.append("RIFF");
    push_u32_le(out, riff_len);
    out.append("WAVE");
    out.append("fmt ");
    push_u32_le(out, 16);        // PCM fmt chunk size
    push_u16_le(out, 1);         // AudioFormat = 1 (PCM)
    push_u16_le(out, 1);         // NumChannels = 1 (Mono)
    push_u32_le(out, sr);        // SampleRate
    push_u32_le(out, byte_rate); // ByteRate = SampleRate * 1 * 16/8
    push_u16_le(out, 2);         // BlockAlign = 2
    push_u16_le(out, 16);        // BitsPerSample = 16
    out.append("data");
    push_u32_le(out, data_len);
    if pcm.len > 0 { out.append(pcm); }
}

// Builds an OpenAI / Zhipu GLM-ASR compatible multipart/form-data request body.
fn build_asr_multipart(wav: const u8[:], model: const u8[:], lang_hint: const u8[:],
                       boundary: const u8[:], out: u8[>..]&) {
    out.clear();
    let use_model = if model.len > 0 { model } else { "glm-asr-2512" };
    out.append("--"); out.append(boundary); out.append("\r\n");
    out.append("Content-Disposition: form-data; name=\"model\"\r\n\r\n");
    out.append(use_model); out.append("\r\n");

    out.append("--"); out.append(boundary); out.append("\r\n");
    out.append("Content-Disposition: form-data; name=\"stream\"\r\n\r\n");
    out.append("false\r\n");

    if lang_hint.len > 0 {
        out.append("--"); out.append(boundary); out.append("\r\n");
        out.append("Content-Disposition: form-data; name=\"language\"\r\n\r\n");
        out.append(lang_hint); out.append("\r\n");
    }

    let is_m4a = wav.len >= 8 && wav[4] == 'f' && wav[5] == 't' && wav[6] == 'y' && wav[7] == 'p';
    out.append("--"); out.append(boundary); out.append("\r\n");
    if is_m4a {
        out.append("Content-Disposition: form-data; name=\"file\"; filename=\"voice.m4a\"\r\n");
        out.append("Content-Type: audio/mp4\r\n\r\n");
    } else {
        out.append("Content-Disposition: form-data; name=\"file\"; filename=\"voice.wav\"\r\n");
        out.append("Content-Type: audio/wav\r\n\r\n");
    }
    out.append(wav);
    out.append("\r\n--"); out.append(boundary); out.append("--\r\n");
}

// Parses Zhipu GLM-ASR / OpenAI / Whisper.cpp JSON response: {"text":"..."} or {"error":{"message":"..."}}.
fn parse_asr_response(body: const u8[:], out_text: u8[>..]&, err_out: u8[>..]&) -> bool {
    out_text.clear();
    err_out.clear();
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return false; }

    var tmp: u8[>..] = [];
    let err_obj = json::member(root, "error");
    if err_obj {
        json_codec::j_str_def(err_obj, "message", "", tmp);
        if tmp.len > 0 {
            err_out.append(tmp[..]);
        } else {
            err_out.append("ASR request failed");
        }
        return false;
    }
    json_codec::j_str_def(root, "text", "", tmp);
    let clean = trim(tmp[..]);
    if clean.len > 0 {
        out_text.append(clean);
        return true;
    }
    return false;
}
