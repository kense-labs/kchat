namespace emoji_catalog;

import std;
import src.domain.emoji_data;

const COUNT: i32 = 3963;

fn clamp_index(idx: i32) -> i32
    ensures in_bounds: result >= 0 && result < COUNT
    ensures preserves: !(idx >= 0 && idx < COUNT) || result == idx
{
    if idx < 0 { return 0; }
    if idx >= COUNT { return COUNT - 1; }
    return idx;
}

fn glyph_at(idx: i32) -> const u8[:] {
    return emoji_data::ITEMS[clamp_index(idx)];
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    let limit = hay.len - needle.len + 1;
    for i in limit {
        var ok = true;
        for j in needle.len {
            var a = hay[i + j];
            var b = needle[j];
            if a >= 'A' && a <= 'Z' { a += 32; }
            if b >= 'A' && b <= 'Z' { b += 32; }
            if a != b { ok = false; break; }
        }
        if ok { return true; }
    }
    return false;
}

fn clamp_max_hits(n: i32) -> i32
    ensures non_neg: result >= 0
    ensures bounded: result <= COUNT
    ensures preserves: !(n >= 0 && n <= COUNT) || result == n
{
    if n < 0 { return 0; }
    if n > COUNT { return COUNT; }
    return n;
}

fn search(query: const u8[:], out: i32[>..]&, max_hits: i32 = COUNT, group: i32 = 0) -> i32 {
    out.clear();
    let lim = clamp_max_hits(max_hits);
    if lim == 0 { return 0; }
    let q = trim(query);
    var cnt: i32 = 0;
    for i in COUNT {
        if cnt >= lim { break; }
        if group > 0 && emoji_data::GROUPS[i] != group { continue; }
        if q.len == 0 || emoji_data::ITEMS[i] == q || contains_ci(emoji_data::TERMS[i], q) {
            out.push(i);
            cnt += 1;
        }
    }
    return cnt;
}

fn clamp_scroll(offset: i32, limit: i32) -> i32
    requires valid_limit: limit >= 0
    ensures visible_range: result >= 0 && result <= limit
    ensures top: offset >= 0 || result == 0
    ensures bottom: offset <= limit || result == limit
    ensures unchanged: !(offset >= 0 && offset <= limit) || result == offset
{
    if offset < 0 { return 0; }
    if offset > limit { return limit; }
    return offset;
}

fn fits_composer(used: i64, bytes: i64) -> bool
    ensures complete: result == (used >= 0 && used <= 2048 && bytes > 0 && bytes <= 64 && used <= 2048 - bytes)
{
    if used < 0 || used > 2048 || bytes <= 0 || bytes > 64 { return false; }
    return used <= 2048 - bytes;
}

// Prefer a complete ZWJ / flag / tone sequence over its last scalar.
fn suffix_bytes(text: const u8[:]) -> i64 {
    var longest: i64 = 0;
    for i in COUNT {
        let g = emoji_data::ITEMS[i];
        if g.len > longest && g.len <= text.len && text[(text.len - g.len)..] == g { longest = g.len; }
    }
    return longest;
}
