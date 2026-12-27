// Android passes modified UTF-8 through GetStringUTFChars. Other hosts pass UTF-8.
namespace mobile_input;

import std;
import src.domain.link_preview;

fn printable_scalar(cp: i32) -> bool
    ensures valid: result == (cp >= 32 && cp != 127 && cp <= 1114111 && (cp < 55296 || cp > 57343))
{
    return cp >= 32 && cp != 127 && cp <= 1114111 && (cp < 55296 || cp > 57343);
}

fn combine_surrogates(high: i32, low: i32) -> i32
    requires high_half: high >= 55296 && high <= 56319
    requires low_half: low >= 56320 && low <= 57343
    ensures supplementary: result >= 65536 && result <= 1114111
    ensures exact: result == 65536 + (high - 55296) * 1024 + (low - 56320)
{
    return 65536 + (high - 55296) * 1024 + (low - 56320);
}

fn surrogate_at(raw: const u8[:], i: i64) -> i32 {
    if i < 0 || i > raw.len - 3 || raw[i] != 0xed { return 0; }
    let a: i32 = raw[i + 1];
    let b: i32 = raw[i + 2];
    if a < 160 || a > 191 || b < 128 || b > 191 { return 0; }
    return 55296 + (a - 160) * 64 + b - 128;
}

fn decode_ime(raw: const u8[:], out: u8[>..]&) {
    out.clear();
    var i: i64 = 0;
    while i < raw.len {
        let high = surrogate_at(raw, i);
        if high != 0 {
            let low = surrogate_at(raw, i + 3);
            if high <= 56319 && low >= 56320 {
                link_preview::append_utf8_cp(out, combine_surrogates(high, low));
                i += 6;
            } else {
                out.append("�");
                i += 3;
            }
        } else if raw[i] == 0xc0 && i + 1 < raw.len && raw[i + 1] == 0x80 {
            // A modified UTF-8 NUL is not message text.
            i += 2;
        } else {
            let n: i64 = if raw[i] >= 0xf0 { 4 } else if raw[i] >= 0xe0 { 3 } else if raw[i] >= 0xc0 { 2 } else { 1 };
            if n > raw.len - i { break; }
            out.append(raw[i..i+n]);
            i += n;
        }
    }
}

// A final commit replaces the preview. Only a separate finish callback
// promotes the current preview, and consuming it makes retries harmless.
fn finish_pending(kind: i32, focused: bool, pending: bool) -> bool
    ensures once: result == (kind == 6 && focused && pending)
{
    return kind == 6 && focused && pending;
}

fn keyboard_inset(height: i32, viewport: i32) -> i32
    requires screen: viewport >= 0
    ensures visible: result >= 0 && result <= viewport
    ensures hidden: height > 0 || result == 0
    ensures exact: height < 0 || height > viewport || result == height
{
    return if height < 0 { 0 } else if height > viewport { viewport } else { height };
}

// Only an explicit IME region may reopen an already committed suffix.
// Repeated ordinary commits (e.g. "ll") must always remain distinct.
fn can_reopen(used: i64, bytes: i64, matching: bool, pending: bool) -> bool
    ensures exact: result == (matching && !pending && bytes > 0 && bytes <= 256 && bytes <= used && used <= 2048)
{
    return matching && !pending && bytes > 0 && bytes <= 256 && bytes <= used && used <= 2048;
}

fn reopen_suffix(draft: u8[..2048]&, preview: u8[..256]&, suffix: const u8[:]) -> bool {
    let start = draft.len - suffix.len;
    if start < 0 || !can_reopen(draft.len, suffix.len, draft[start..] == suffix, preview.len > 0) { return false; }
    preview.append(suffix);
    while draft.len > start { draft.pop(); }
    return true;
}
