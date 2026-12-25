// KChat Client Domain Layer: Pure Message Translation Model, Language Detection & Codec.
// Zero I/O; safe for headless tests and native K formal verification.

namespace translator;

import std;
import json;

const STATUS_NONE:    i32 = 0;
const STATUS_LOADING: i32 = 1;
const STATUS_READY:   i32 = 2;
const STATUS_FAILED:  i32 = 3;

const PROVIDER_NONE:  i32 = 0;
const PROVIDER_ZHIPU: i32 = 1;
const PROVIDER_FREE:  i32 = 2;

const TARGET_ZH: i32 = 1;
const TARGET_EN: i32 = 2;
const TARGET_FA: i32 = 3;

struct Translation {
    msg_key:     u8[..128]  = "",
    translated:  u8[..2048] = "",
    target_lang: i32        = 0,
    provider:    i32        = 0,
    status:      i32        = 0,
    hidden:      bool       = false,
    err:         u8[..128]  = "",
}

// Returns the largest UTF-8 character boundary <= min(s.len, limit).
fn utf8_safe_cap(s: const u8[:], limit: i64) -> i64
    requires limit >= 0
    ensures result >= 0 && result <= s.len && result <= limit
{
    if s.len <= limit { return s.len; }
    var n: i64 = limit;
    while n > 0 && (s[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    return n;
}

fn cpy128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_safe_cap(src, 128);
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy2048(dst: u8[..2048]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_safe_cap(src, 2048);
    if n > 0 { dst.append(src[0..n]); }
}

// Auto-selects translation target based on source script and UI language (ZH / EN / FA).
fn detect_target_lang(text: const u8[:], ui_zh: bool, ui_lang: i32 = -1) -> i32
    ensures valid_target: result == TARGET_ZH || result == TARGET_EN || result == TARGET_FA
{
    var cjk: i64 = 0;
    var latin: i64 = 0;
    var persian: i64 = 0;
    var i: i64 = 0;
    while i < text.len {
        let b = text[i];
        if (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') {
            latin += 1;
            i += 1;
        } else if b >= 0xd8 && b <= 0xdb && i + 1 < text.len {
            persian += 1;
            i += 2;
        } else if b >= 0xe4 && b <= 0xe9 && i + 2 < text.len {
            cjk += 1;
            i += 3;
        } else {
            i += 1;
        }
    }
    if ui_lang == 2 { // UI in Persian: translate Persian -> English, everything else -> Persian
        if persian > 0 && persian * 2 >= latin + cjk { return TARGET_EN; }
        return TARGET_FA;
    }
    if persian > 0 && persian * 2 >= latin + cjk {
        if ui_zh { return TARGET_ZH; }
        return TARGET_EN;
    }
    if cjk > 0 && cjk * 2 >= latin { return TARGET_EN; }
    if latin > 0 { return TARGET_ZH; }
    if ui_zh { return TARGET_ZH; }
    return TARGET_EN;
}

fn append_json_escaped(dst: u8[>..]&, s: const u8[:]) {
    for b in s {
        if b == '"' { dst.append("\\\""); }
        else if b == 92 { dst.append("\\\\"); }
        else if b == '\n' { dst.append("\\n"); }
        else if b == '\r' { dst.append("\\r"); }
        else if b == '\t' { dst.append("\\t"); }
        else if b >= 32 { dst.push(b); }
    }
}

// Builds an OpenAI-compatible JSON request body for Zhipu AI free GLM-4-Flash translation.
fn build_zhipu_request(text: const u8[:], target_lang: i32, model: const u8[:], out: u8[>..]&) {
    out.clear();
    let use_model = if model.len > 0 { model } else { "glm-4-flash" };
    let sys_prompt = if target_lang == TARGET_EN {
        "You are a precise IM message translator. Translate the user's message naturally into English. Output ONLY the translated text without quotes, markdown fences, or explanations."
    } else if target_lang == TARGET_FA {
        "You are a precise IM message translator. Translate the user's message naturally into fluent Persian (Farsi). Output ONLY the Persian translation without quotes, markdown fences, or explanations."
    } else {
        "你是专业的即时通讯消息翻译助手。请将用户的消息自然流畅地翻译为简体中文，只输出译文本身，不要加引号或任何额外解释。"
    };
    out.append("{\"model\":\"");
    append_json_escaped(out, use_model);
    out.append("\",\"temperature\":0.2,\"max_tokens\":1024,\"messages\":[{\"role\":\"system\",\"content\":\"");
    append_json_escaped(out, sys_prompt);
    out.append("\"},{\"role\":\"user\",\"content\":\"");
    let cap = utf8_safe_cap(text, 1800);
    append_json_escaped(out, text[0..cap]);
    out.append("\"}]}");
}

fn clean_translated(raw: const u8[:], out: u8[>..]&) {
    out.clear();
    let t = trim(raw);
    if t.len == 0 { return; }
    var s: i64 = 0;
    var e: i64 = t.len;
    if e - s >= 2 && ((t[s] == '"' && t[e - 1] == '"') || (t[s] == 39 && t[e - 1] == 39)) {
        s += 1;
        e -= 1;
    }
    let body = trim(t[s..e]);
    let cap = utf8_safe_cap(body, 2048);
    if cap > 0 { out.append(body[0..cap]); }
}

// Parses Zhipu OpenAI-compatible chat completion response: choices[0].message.content.
fn parse_zhipu_response(body: const u8[:], out_text: u8[>..]&, err_out: u8[>..]&) -> bool {
    out_text.clear();
    err_out.clear();
    if body.len == 0 { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return false; }
    let choices = json::member(root, "choices");
    if choices {
        var raw_ans: u8[>..] = [];
        json::each(choices) { item =>
            if raw_ans.len == 0 {
                let msg = json::member(item, "message");
                if msg {
                    let content = json::member(msg, "content");
                    if content {
                        let s, ok = json::as_string(content);
                        if ok && trim(s).len > 0 {
                            raw_ans.append(s);
                        }
                    }
                }
            }
        };
        if raw_ans.len > 0 {
            clean_translated(raw_ans[..], out_text);
            if out_text.len > 0 { return true; }
        }
    }
    let eobj = json::member(root, "error");
    if eobj {
        let emsg = json::member(eobj, "message");
        if emsg {
            let es, eok = json::as_string(emsg);
            if eok && es.len > 0 {
                let n = utf8_safe_cap(es, 128);
                err_out.append(es[0..n]);
            }
        }
    }
    return false;
}

fn is_url_unreserved(b: u8) -> bool {
    return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') ||
           (b >= '0' && b <= '9') || b == '-' || b == '_' || b == '.' || b == '~';
}

// Percent-encodes UTF-8 bytes for HTTP query parameters.
fn url_encode(src: const u8[:], out: u8[>..]&, max_src: i64)
    requires max_src >= 0
{
    out.clear();
    let hex = "0123456789ABCDEF";
    let cap = utf8_safe_cap(src, max_src);
    for i in cap {
        let b = src[i];
        if is_url_unreserved(b) {
            out.push(b);
        } else {
            out.push('%');
            out.push(hex[(b >> 4) & 15]);
            out.push(hex[b & 15]);
        }
    }
}

fn decode_basic_entities(src: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < src.len {
        if src[i] == '&' {
            if starts_with(src[i..], "&amp;") { out.push('&'); i += 5; continue; }
            if starts_with(src[i..], "&quot;") { out.push('"'); i += 6; continue; }
            if starts_with(src[i..], "&#39;") { out.push(39); i += 5; continue; }
            if starts_with(src[i..], "&apos;") { out.push(39); i += 6; continue; }
            if starts_with(src[i..], "&lt;") { out.push('<'); i += 4; continue; }
            if starts_with(src[i..], "&gt;") { out.push('>'); i += 4; continue; }
        }
        out.push(src[i]);
        i += 1;
    }
}

// Parses MyMemory free public translation API JSON response.
fn parse_mymemory_response(body: const u8[:], out_text: u8[>..]&) -> bool {
    out_text.clear();
    if body.len == 0 { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return false; }
    let rstatus = json::member(root, "responseStatus");
    if rstatus {
        let code, cok = json::as_i64(rstatus);
        if cok && code != 200 { return false; }
    }
    let rd = json::member(root, "responseData");
    if !rd { return false; }
    let tt = json::member(rd, "translatedText");
    if !tt { return false; }
    let s, ok = json::as_string(tt);
    if !ok || trim(s).len == 0 { return false; }
    var unesc: u8[>..] = [];
    decode_basic_entities(s, unesc);
    clean_translated(unesc[..], out_text);
    return out_text.len > 0;
}

const DRAFT_KEY_PREFIX: const u8[:] = "__draft_tr__:";

// Formats a monotonic draft translation key for routing responses back to the composer preview bar.
fn format_draft_key(seq: i64, out: u8[>..]&)
    requires non_neg_seq: seq >= 0
{
    out.clear();
    out.append(DRAFT_KEY_PREFIX);
    out.append(str(seq));
}

// Parses a draft translation key and returns its sequence number (>= 0), or -1 if it is a normal message key.
fn parse_draft_seq(key: const u8[:]) -> i64
    ensures valid_seq: result >= -1
{
    if !starts_with(key, DRAFT_KEY_PREFIX) { return -1; }
    let tail = key[DRAFT_KEY_PREFIX.len..];
    if tail.len == 0 || tail.len > 15 { return -1; }
    var acc: i64 = 0;
    for b in tail {
        if b < '0' || b > '9' { return -1; }
        acc = acc * 10 + (b - '0');
    }
    if acc < 0 { return -1; }
    return acc;
}

// Composes a bilingual outgoing message ("original\ntranslated") bounded to 2048 UTF-8 bytes.
fn compose_bilingual(orig: const u8[:], translated: const u8[:], out: u8[>..]&) {
    out.clear();
    let o = trim(orig);
    let t = trim(translated);
    if o.len == 0 {
        let cap = utf8_safe_cap(t, 2048);
        if cap > 0 { out.append(t[0..cap]); }
        return;
    }
    if t.len == 0 {
        let cap = utf8_safe_cap(o, 2048);
        if cap > 0 { out.append(o[0..cap]); }
        return;
    }
    let o_cap = utf8_safe_cap(o, 1020);
    if o_cap > 0 { out.append(o[0..o_cap]); }
    out.push('\n');
    let rem = 2048 - out.len;
    if rem > 0 {
        let t_cap = utf8_safe_cap(t, rem);
        if t_cap > 0 { out.append(t[0..t_cap]); }
    }
}
