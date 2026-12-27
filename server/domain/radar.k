// KChat Radar bounded context domain layer.
// Pure-K rules for source validation, deduplication, ranking and profile matching.
// Network, persistence and JSON transport stay outside this namespace.
namespace radar;

import std;

const SOURCE_RSS: i32 = 1;
const SOURCE_ATOM: i32 = 2;
const SOURCE_HACKER_NEWS: i32 = 3;
const SOURCE_GITHUB: i32 = 4;

const ITEM_ACTIVE: i32 = 0;
const ITEM_HIDDEN: i32 = 1;

struct Source {
    source_id: u8[..64] = "",
    source_type: i32 = SOURCE_RSS,
    name: u8[..128] = "",
    url: u8[..512] = "",
    enabled: bool = true,
    weight: i32 = 50,
    last_fetched_time: i64 = 0,
}

struct Item {
    item_key: u8[..64] = "",
    source_id: u8[..64] = "",
    source_type: i32 = SOURCE_RSS,
    title: u8[..256] = "",
    summary: u8[..1024] = "",
    url: u8[..1024] = "",
    author: u8[..128] = "",
    published_time: i64 = 0,
    score: i32 = 0,
    state: i32 = ITEM_ACTIVE,
}

struct Preferences {
    user_id: u8[..128] = "",
    topics: u8[..512] = "",
    min_score: i32 = 0,
    max_items: i32 = 30,
    language: u8[..16] = "",
}

fn clamp_limit(requested: i64) -> i32
    ensures lower_bound: result >= 1
    ensures upper_bound: result <= 100
{
    if requested < 1 { return 1; }
    if requested > 100 { return 100; }
    return requested as! i32;
}

fn clamp_score(requested: i64) -> i32
    ensures lower_bound: result >= 0
    ensures upper_bound: result <= 100
{
    if requested < 0 { return 0; }
    if requested > 100 { return 100; }
    return requested as! i32;
}

fn clamp_weight(requested: i64) -> i32
    ensures lower_bound: result >= 1
    ensures upper_bound: result <= 100
{
    if requested < 1 { return 1; }
    if requested > 100 { return 100; }
    return requested as! i32;
}

fn clamp_source_type(source_type: i32) -> i32
    ensures valid_source: result >= SOURCE_RSS && result <= SOURCE_GITHUB
{
    if source_type < SOURCE_RSS || source_type > SOURCE_GITHUB { return SOURCE_RSS; }
    return source_type;
}

fn source_type_name(source_type: i32) -> const u8[:] {
    if source_type == SOURCE_ATOM { return "atom"; }
    if source_type == SOURCE_HACKER_NEWS { return "hacker_news"; }
    if source_type == SOURCE_GITHUB { return "github"; }
    return "rss";
}

fn parse_source_type(raw: const u8[:]) -> i32 {
    if raw == "atom" || raw == "ATOM" { return SOURCE_ATOM; }
    if raw == "hacker_news" || raw == "hacker-news" || raw == "hn" || raw == "HN" { return SOURCE_HACKER_NEWS; }
    if raw == "github" || raw == "GitHub" || raw == "GITHUB" { return SOURCE_GITHUB; }
    return SOURCE_RSS;
}

fn valid_http_url(raw: const u8[:]) -> bool {
    let u = trim(raw);
    if u.len < 10 || (starts_with(u, "http://") == false && starts_with(u, "https://") == false) { return false; }
    if find(u, "#") >= 0 || find(u, "..") >= 0 || find(u, "\\") >= 0 { return false; }
    return true;
}

fn canonical_url(raw: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let u = trim(raw);
    if !valid_http_url(u) { return false; }
    out.append(u);
    while out.len > 0 && out[out.len - 1] == '/' { out.pop(); }
    return out.len >= 10;
}

fn fnv1a(s: const u8[:]) -> u64 {
    var h: u64 = 14695981039346656037;
    for b in s { h = (h ^ b) * 1099511628211; }
    return if h == 0 { 1 } else { h };
}

fn hex16(v: u64, out: u8[>..]&) {
    let hex = "0123456789abcdef";
    for i in 16 {
        let shift = (15 - i) * 4;
        out.push(hex[((v >> shift) & 15) as! i64]);
    }
}

fn make_item_key(source_id: const u8[:], url: const u8[:], title: const u8[:], out: u8[>..]&) {
    out.clear();
    var material: u8[>..] = [];
    // A canonical URL is the cross-source identity. Two feeds reporting the
    // same article therefore collapse into one item. URL-less entries retain
    // their source in the key to avoid merging unrelated titles.
    if url.len > 0 { material.append(url); }
    else { material.append(source_id); material.push('|'); material.append(title); }
    out.append("radar:");
    hex16(fnv1a(material[..]), out);
}

fn freshness_score(now_ms: i64, published_ms: i64) -> i32
    ensures lower_bound: result >= 0
    ensures upper_bound: result <= 40
{
    if now_ms <= 0 || published_ms <= 0 || published_ms > now_ms { return 40; }
    let age = now_ms - published_ms;
    if age <= 3600000 { return 40; }
    if age <= 86400000 { return 32; }
    if age <= 3 * 86400000 { return 24; }
    if age <= 7 * 86400000 { return 12; }
    return 0;
}

fn popularity_score(popularity: i64) -> i32
    ensures lower_bound: result >= 0
    ensures upper_bound: result <= 30
{
    if popularity <= 0 { return 0; }
    if popularity >= 10000 { return 30; }
    if popularity >= 3000 { return 24; }
    if popularity >= 1000 { return 18; }
    if popularity >= 300 { return 12; }
    if popularity >= 50 { return 6; }
    return 2;
}

fn score_item(source_weight: i32, now_ms: i64, published_ms: i64,
              popularity: i64, duplicate_count: i32) -> i32
    ensures lower_bound: result >= 0
    ensures upper_bound: result <= 100
{
    let base = clamp_weight(source_weight) / 2;
    let fresh = freshness_score(now_ms, published_ms);
    let pop = popularity_score(popularity);
    let penalty = if duplicate_count <= 0 { 0 } else if duplicate_count >= 20 { 20 } else { duplicate_count };
    return clamp_score(base + fresh + pop - penalty);
}

fn contains_token_ci(haystack: const u8[:], token: const u8[:]) -> bool {
    if token.len == 0 || haystack.len < token.len { return false; }
    var i: i64 = 0;
    while i + token.len <= haystack.len {
        var same = true;
        for j in token.len {
            let a = if haystack[i + j] >= 'A' && haystack[i + j] <= 'Z' { haystack[i + j] + 32 } else { haystack[i + j] };
            let b = if token[j] >= 'A' && token[j] <= 'Z' { token[j] + 32 } else { token[j] };
            if a != b { same = false; break; }
        }
        if same { return true; }
        i += 1;
    }
    return false;
}

fn topic_matches(item: const Item&, topics_nl: const u8[:]) -> bool {
    let topics = trim(topics_nl);
    if topics.len == 0 { return true; }
    var pos: i64 = 0;
    while pos < topics.len {
        let sep = find(topics[pos..], "\n");
        let end = if sep < 0 { topics.len } else { pos + sep };
        let topic = trim(topics[pos..end]);
        if topic.len > 0 && (contains_token_ci(item.title[..], topic) || contains_token_ci(item.summary[..], topic)) { return true; }
        if sep < 0 { break; }
        pos = end + 1;
    }
    return false;
}

fn include_item(item: const Item&, prefs: const Preferences&, now_ms: i64) -> bool {
    if item.state != ITEM_ACTIVE { return false; }
    if item.score < clamp_score(prefs.min_score) { return false; }
    if !topic_matches(item, prefs.topics[..]) { return false; }
    if now_ms > 0 && item.published_time > now_ms + 300000 { return false; }
    return true;
}

fn lex_less(a: const u8[:], b: const u8[:]) -> bool {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in n {
        if a[i] < b[i] { return true; }
        if a[i] > b[i] { return false; }
    }
    return a.len < b.len;
}

fn before(a: const Item&, b: const Item&) -> bool {
    if a.score != b.score { return a.score > b.score; }
    if a.published_time != b.published_time { return a.published_time > b.published_time; }
    return lex_less(a.item_key[..], b.item_key[..]);
}

fn rank_items(items: Item[>..]&) {
    var i: i64 = 1;
    while i < items.len {
        let current = items[i];
        var j = i;
        while j > 0 && before(current, items[j - 1]) {
            items[j] = items[j - 1];
            j -= 1;
        }
        items[j] = current;
        i += 1;
    }
}
