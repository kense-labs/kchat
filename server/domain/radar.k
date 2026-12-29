// KChat Horizon Radar bounded context domain layer.
// Pure-K rules for source validation, URL canonicalization, profile routing,
// multi-signal scoring, cross-source deduplication, quota balancing and ranking.
// Network, persistence and JSON transport stay outside this namespace.
namespace radar;

import std;

const SOURCE_RSS: i32 = 1;
const SOURCE_ATOM: i32 = 2;
const SOURCE_HACKER_NEWS: i32 = 3;
const SOURCE_GITHUB: i32 = 4;
const SOURCE_REDDIT: i32 = 5;
const SOURCE_X: i32 = 6;

const ITEM_ACTIVE: i32 = 0;
const ITEM_HIDDEN: i32 = 1;

struct Source {
    source_id: u8[..64] = "",
    source_type: i32 = SOURCE_RSS,
    name: u8[..128] = "",
    url: u8[..512] = "",
    profile: u8[..32] = "tech-news",
    enabled: bool = true,
    weight: i32 = 50,
    last_fetched_time: i64 = 0,
}

struct Item {
    item_key: u8[..64] = "",
    source_id: u8[..64] = "",
    source_type: i32 = SOURCE_RSS,
    source_name: u8[..128] = "",
    profile: u8[..32] = "tech-news",
    title: u8[..256] = "",
    summary: u8[..1024] = "",
    url: u8[..1024] = "",
    author: u8[..128] = "",
    lang: u8[..32] = "",
    metric_primary: u8[..32] = "",
    metric_delta: u8[..32] = "",
    rank: i32 = 0,
    published_time: i64 = 0,
    score: i32 = 0,
    state: i32 = ITEM_ACTIVE,
    is_read: bool = false,
    is_bookmarked: bool = false,
}

struct Preferences {
    user_id: u8[..128] = "",
    topics: u8[..512] = "",
    profiles: u8[..256] = "",
    muted_sources: u8[..256] = "",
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

fn clamp_quota_cap(requested: i64) -> i32
    ensures lower_bound: result >= 1
    ensures upper_bound: result <= 50
{
    if requested < 1 { return 1; }
    if requested > 50 { return 50; }
    return requested as! i32;
}

fn clamp_source_type(source_type: i32) -> i32
    ensures valid_source: result >= SOURCE_RSS && result <= SOURCE_X
{
    if source_type < SOURCE_RSS || source_type > SOURCE_X { return SOURCE_RSS; }
    return source_type;
}

fn source_type_name(source_type: i32) -> const u8[:] {
    if source_type == SOURCE_ATOM { return "atom"; }
    if source_type == SOURCE_HACKER_NEWS { return "hacker_news"; }
    if source_type == SOURCE_GITHUB { return "github"; }
    if source_type == SOURCE_REDDIT { return "reddit"; }
    if source_type == SOURCE_X { return "x"; }
    return "rss";
}

fn parse_source_type(raw: const u8[:]) -> i32 {
    if raw == "atom" || raw == "ATOM" { return SOURCE_ATOM; }
    if raw == "hacker_news" || raw == "hacker-news" || raw == "hn" || raw == "HN" || raw == "HackerNews" { return SOURCE_HACKER_NEWS; }
    if raw == "github" || raw == "GitHub" || raw == "GITHUB" { return SOURCE_GITHUB; }
    if raw == "reddit" || raw == "Reddit" || raw == "REDDIT" { return SOURCE_REDDIT; }
    if raw == "x" || raw == "X" || raw == "twitter" || raw == "Twitter" { return SOURCE_X; }
    return SOURCE_RSS;
}

fn normalize_profile(raw: const u8[:]) -> const u8[:] {
    let s = trim(raw);
    if s == "open-source" || s == "opensource" || s == "github" { return "open-source"; }
    if s == "ai-frontier" || s == "ai-creator" || s == "ai" { return "ai-frontier"; }
    if s == "tech-blog" || s == "engineering" || s == "blog" { return "tech-blog"; }
    if s == "finance-news" || s == "finance" || s == "markets" { return "finance-news"; }
    if s == "science-news" || s == "science" || s == "research" { return "science-news"; }
    if s == "tech-news" || s == "tech" || s == "news" { return "tech-news"; }
    return "";
}

fn valid_http_url(raw: const u8[:]) -> bool {
    let u = trim(raw);
    if u.len < 10 || (starts_with(u, "http://") == false && starts_with(u, "https://") == false) { return false; }
    if find(u, "#") >= 0 || find(u, "..") >= 0 || find(u, "\\") >= 0 { return false; }
    return true;
}

fn is_tracking_param(param: const u8[:]) -> bool {
    return starts_with(param, "utm_") || starts_with(param, "fbclid=") ||
           starts_with(param, "gclid=") || starts_with(param, "mc_cid=") ||
           starts_with(param, "mc_eid=") || starts_with(param, "ref=");
}

fn canonical_url(raw: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let u = trim(raw);
    if !valid_http_url(u) { return false; }
    let qpos = find(u, "?");
    if qpos < 0 {
        out.append(u);
    } else {
        out.append(u[..qpos]);
        let query = u[qpos + 1..];
        var pos: i64 = 0;
        var kept_any = false;
        while pos < query.len {
            let amp = find(query[pos..], "&");
            let end = if amp < 0 { query.len } else { pos + amp };
            let part = query[pos..end];
            if part.len > 0 && !is_tracking_param(part) {
                out.push(if kept_any { '&' } else { '?' });
                out.append(part);
                kept_any = true;
            }
            if amp < 0 { break; }
            pos = end + 1;
        }
    }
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

fn classify_profile(source_type: i32, source_profile: const u8[:], title: const u8[:],
                    summary: const u8[:], url: const u8[:]) -> const u8[:] {
    let explicit = normalize_profile(source_profile);
    let is_ai = contains_token_ci(title, "llm") || contains_token_ci(title, "openai") ||
                contains_token_ci(title, "anthropic") || contains_token_ci(title, "claude") ||
                contains_token_ci(title, "gemini") || contains_token_ci(title, "deepseek") ||
                contains_token_ci(title, "transformer") || contains_token_ci(title, "agent") ||
                contains_token_ci(summary, "large language model") || contains_token_ci(summary, "diffusion");
    if is_ai && (explicit.len == 0 || explicit == "tech-news") { return "ai-frontier"; }
    if explicit.len > 0 { return explicit; }
    if source_type == SOURCE_GITHUB || contains_token_ci(url, "github.com") { return "open-source"; }
    if contains_token_ci(title, "arxiv") || contains_token_ci(url, "arxiv.org") ||
       contains_token_ci(title, "quantum") || contains_token_ci(title, "fusion") { return "science-news"; }
    if contains_token_ci(title, "earnings") || contains_token_ci(title, "fed ") ||
       contains_token_ci(title, "ipo") || contains_token_ci(title, "bitcoin") { return "finance-news"; }
    if contains_token_ci(title, "how we") || contains_token_ci(title, "deep dive") ||
       contains_token_ci(title, "architecture") || contains_token_ci(title, "benchmark") { return "tech-blog"; }
    return "tech-news";
}

// Editorial signal adjustment inspired by Horizon's profile rubrics (-10..+12).
fn clamp_editorial_delta(has_signal: bool, has_summary: bool, has_paper: bool, is_hiring: bool) -> i32
    ensures lower_bound: result >= -10
    ensures upper_bound: result <= 12
{
    // Keep every boolean path explicit so native verification can discharge
    // the bounded editorial range without relying on symbolic arithmetic over
    // four independent flags. The values preserve the original signal sum.
    if is_hiring {
        if has_signal {
            if has_summary {
                if has_paper { return 2; }
                return 0;
            }
            if has_paper { return -2; }
            return -4;
        }
        if has_summary {
            if has_paper { return -4; }
            return -6;
        }
        if has_paper { return -8; }
        return -10;
    }
    if has_signal {
        if has_summary {
            if has_paper { return 12; }
            return 10;
        }
        if has_paper { return 8; }
        return 6;
    }
    if has_summary {
        if has_paper { return 6; }
        return 4;
    }
    if has_paper { return 2; }
    return 0;
}

fn combine_horizon_score(source_weight: i32, now_ms: i64, published_ms: i64,
                         popularity: i64, duplicate_count: i32,
                         has_signal: bool, has_summary: bool, has_paper: bool, is_hiring: bool) -> i32
    ensures lower_bound: result >= 0
    ensures upper_bound: result <= 100
{
    let base: i64 = score_item(source_weight, now_ms, published_ms, popularity, duplicate_count);
    let adj: i64 = clamp_editorial_delta(has_signal, has_summary, has_paper, is_hiring);
    return clamp_score(base + adj);
}

fn score_horizon_item(source_weight: i32, now_ms: i64, published_ms: i64,
                      popularity: i64, duplicate_count: i32, title: const u8[:], summary: const u8[:]) -> i32 {
    let has_signal = contains_token_ci(title, "release") || contains_token_ci(title, "open source") ||
                     contains_token_ci(title, "open-source") || contains_token_ci(title, "benchmark") ||
                     contains_token_ci(title, "architecture") || contains_token_ci(title, "security") ||
                     contains_token_ci(title, "compiler") || contains_token_ci(title, "kernel");
    let has_summary = summary.len >= 48;
    let has_paper = contains_token_ci(title, "show hn") || contains_token_ci(title, "paper");
    let is_hiring = contains_token_ci(title, "who is hiring") || contains_token_ci(title, "hiring:");
    return combine_horizon_score(source_weight, now_ms, published_ms, popularity, duplicate_count,
                                 has_signal, has_summary, has_paper, is_hiring);
}

fn utf8_prefix_len(s: const u8[:], max_bytes: i64) -> i64
    requires non_neg: max_bytes >= 0
    ensures in_range: result >= 0 && result <= s.len && result <= max_bytes
{
    var n = if s.len > max_bytes { max_bytes } else { s.len };
    if n == s.len { return n; }
    while n > 0 && (s[n] & 0xc0) == 0x80
        invariant bounded: n >= 0 && n <= s.len && n <= max_bytes
    {
        n -= 1;
    }
    return n;
}

fn clamp_kxtract_budget(requested: i64) -> i64
    ensures lower_bound: result >= 0
    ensures upper_bound: result <= 12
{
    if requested < 0 { return 0; }
    if requested > 12 { return 12; }
    return requested;
}

fn eq_ascii_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        let ca = if a[i] >= 'A' && a[i] <= 'Z' { a[i] + 32 } else { a[i] };
        let cb = if b[i] >= 'A' && b[i] <= 'Z' { b[i] + 32 } else { b[i] };
        if ca != cb { return false; }
    }
    return true;
}

fn ends_with_ci(s: const u8[:], suf: const u8[:]) -> bool {
    if suf.len == 0 || s.len < suf.len { return false; }
    return eq_ascii_ci(s[s.len - suf.len..], suf);
}

// Identifies empty, HTML-contaminated, or boilerplate RSS/HN summaries (e.g. Lobste.rs "Comments")
// that should be enriched from the target article URL using kxtract.
fn is_boilerplate_summary(summary: const u8[:], title: const u8[:]) -> bool {
    let s = trim(summary);
    if s.len < 24 { return true; }
    let t = trim(title);
    if t.len > 0 && eq_ascii_ci(s, t) { return true; }
    if find(s, "<p>") >= 0 || find(s, "<a ") >= 0 || find(s, "</a") >= 0 || find(s, "</p>") >= 0 { return true; }
    if eq_ascii_ci(s, "comments") || eq_ascii_ci(s, "view comments") ||
       eq_ascii_ci(s, "read more") || eq_ascii_ci(s, "discussion") || eq_ascii_ci(s, "link") {
        return true;
    }
    if contains_token_ci(s, "article url:") && contains_token_ci(s, "comments url:") { return true; }
    // Bare "domain.tld · by author" fallback produced by HN Algolia has no article excerpt yet.
    if find(s, " · by ") >= 0 && s.len < 72 && find(s, " ") == find(s, " · by ") { return true; }
    return false;
}

fn is_extractable_article_url(url: const u8[:]) -> bool {
    if !valid_http_url(url) { return false; }
    let u = trim(url);
    var path_end = u.len;
    let q = find(u, "?");
    if q >= 0 && q < path_end { path_end = q; }
    let h = find(u, "#");
    if h >= 0 && h < path_end { path_end = h; }
    let base = u[..path_end];
    if ends_with_ci(base, ".pdf") || ends_with_ci(base, ".png") || ends_with_ci(base, ".jpg") ||
       ends_with_ci(base, ".jpeg") || ends_with_ci(base, ".gif") || ends_with_ci(base, ".webp") ||
       ends_with_ci(base, ".svg") || ends_with_ci(base, ".mp4") || ends_with_ci(base, ".mp3") ||
       ends_with_ci(base, ".zip") || ends_with_ci(base, ".gz") || ends_with_ci(base, ".tar") {
        return false;
    }
    if contains_token_ci(base, "github.com/trending") { return false; }
    // Defense-in-depth private/loopback host rejection (in addition to http::Request.allow_private = false).
    let after_scheme = if starts_with(base, "https://") { base[8..] } else if starts_with(base, "http://") { base[7..] } else { return false; };
    let slash = find(after_scheme, "/");
    let host_port = if slash >= 0 { after_scheme[..slash] } else { after_scheme };
    let colon = find(host_port, ":");
    let host = if colon >= 0 && !starts_with(host_port, "[") { host_port[..colon] } else { host_port };
    if host.len == 0 || eq_ascii_ci(host, "localhost") || starts_with(host, "127.") ||
       starts_with(host, "10.") || starts_with(host, "192.168.") || starts_with(host, "169.254.") ||
       starts_with(host, "[::1]") || starts_with(host, "0.") {
        return false;
    }
    return true;
}

fn list_matches_ci(needle: const u8[:], list_str: const u8[:]) -> bool {
    let clean = trim(list_str);
    if clean.len == 0 { return false; }
    var pos: i64 = 0;
    while pos < clean.len {
        var end = clean.len;
        var k = pos;
        while k < clean.len {
            if clean[k] == '\n' || clean[k] == ',' { end = k; break; }
            k += 1;
        }
        let tok = trim(clean[pos..end]);
        if tok.len > 0 && tok.len == needle.len && contains_token_ci(needle, tok) { return true; }
        if end >= clean.len { break; }
        pos = end + 1;
    }
    return false;
}

fn topic_matches(item: const Item&, topics_nl: const u8[:]) -> bool {
    let topics = trim(topics_nl);
    if topics.len == 0 { return true; }
    var pos: i64 = 0;
    while pos < topics.len {
        var end = topics.len;
        var k = pos;
        while k < topics.len {
            if topics[k] == '\n' || topics[k] == ',' { end = k; break; }
            k += 1;
        }
        let topic = trim(topics[pos..end]);
        if topic.len > 0 && (contains_token_ci(item.title[..], topic) ||
           contains_token_ci(item.summary[..], topic) ||
           contains_token_ci(item.profile[..], topic) ||
           contains_token_ci(item.lang[..], topic)) { return true; }
        if end >= topics.len { break; }
        pos = end + 1;
    }
    return false;
}

fn include_item(item: const Item&, prefs: const Preferences&, now_ms: i64) -> bool {
    if item.state != ITEM_ACTIVE { return false; }
    if item.score < clamp_score(prefs.min_score) { return false; }
    if prefs.muted_sources.len > 0 &&
       (list_matches_ci(item.source_id[..], prefs.muted_sources[..]) ||
        list_matches_ci(source_type_name(item.source_type), prefs.muted_sources[..])) {
        return false;
    }
    if prefs.profiles.len > 0 && !list_matches_ci(item.profile[..], prefs.profiles[..]) {
        return false;
    }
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

fn normalize_title_sig(title: const u8[:], out: u8[>..]&) {
    out.clear();
    for b in title {
        if b >= 'A' && b <= 'Z' { out.push(b + 32); }
        else if (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b >= 128 { out.push(b); }
    }
}

// Collapse duplicate coverage across sources (same item_key or normalized title),
// keeping the highest-ranked representative and granting a corroboration boost.
fn dedup_items(items: Item[>..]&) {
    rank_items(items);
    var kept: Item[>..] = [];
    var sigs: u64[>..] = [];
    var sig_buf: u8[>..] = [];
    for item in items {
        normalize_title_sig(item.title[..], sig_buf);
        let tsig: u64 = if sig_buf.len >= 12 { fnv1a(sig_buf[..]) } else { 0 };
        var dup_idx: i64 = -1;
        for k in kept.len {
            if kept[k].item_key[..] == item.item_key[..] || (tsig != 0 && sigs[k] == tsig) {
                dup_idx = k;
                break;
            }
        }
        if dup_idx >= 0 {
            if kept[dup_idx].source_id[..] != item.source_id[..] {
                kept[dup_idx].score = clamp_score(kept[dup_idx].score + 4);
            }
        } else {
            kept.push(item);
            sigs.push(tsig);
        }
    }
    rank_items(kept);
    items.clear();
    for it in kept { items.push(it); }
}

// Horizon quota balancing: ensure no single source or profile crowds out the
// rest of the daily briefing, while backfilling if total items are scarce.
fn balance_quotas(items: Item[>..]&, max_total: i32, per_source_cap: i32, per_profile_cap: i32) {
    let lim = clamp_limit(max_total);
    let scap = clamp_quota_cap(per_source_cap);
    let pcap = clamp_quota_cap(per_profile_cap);
    var primary: Item[>..] = [];
    var overflow: Item[>..] = [];
    for item in items {
        if primary.len >= lim { break; }
        var sc: i32 = 0;
        var pc: i32 = 0;
        for k in primary {
            if k.source_id[..] == item.source_id[..] { sc += 1; }
            if k.profile[..] == item.profile[..] { pc += 1; }
        }
        if sc < scap && pc < pcap {
            primary.push(item);
        } else {
            overflow.push(item);
        }
    }
    for item in overflow {
        if primary.len >= lim { break; }
        primary.push(item);
    }
    items.clear();
    for it in primary { items.push(it); }
}
