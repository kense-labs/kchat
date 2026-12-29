// KChat Activity Domain Layer (ZERO I/O):
// Bounded value packets + official GitHub Trending / Hacker News / X formatting,
// Linguist language colors, redundant-summary deduplication, and localized timestamps.
// Core bounds & classification contracts are formally proved by K's builtin SMT solver.

namespace activity;

import std;

const SRC_UNKNOWN: i32 = 0;
const SRC_GITHUB:  i32 = 1;
const SRC_HN:      i32 = 2;
const SRC_X:       i32 = 3;
const SRC_RSS:     i32 = 4;

const FILTER_ALL:        i32 = 0;
const FILTER_GITHUB:     i32 = 1;
const FILTER_HN:         i32 = 2;
const FILTER_X:          i32 = 3;
const FILTER_RSS:        i32 = 4;
const FILTER_BOOKMARKED: i32 = 5;

const CAT_POST:    i32 = 0;
const CAT_RELEASE: i32 = 1;
const CAT_FEAT:    i32 = 2;
const CAT_FIX:     i32 = 3;
const CAT_PERF:    i32 = 4;
const CAT_TEST:    i32 = 5;
const CAT_DOCS:    i32 = 6;

const TIME_JUST_NOW:  i32 = 0;
const TIME_MINUTES:   i32 = 1;
const TIME_HOURS:     i32 = 2;
const TIME_YESTERDAY: i32 = 3;
const TIME_DAYS:      i32 = 4;
const TIME_DATE:      i32 = 5;

const DEFAULT_GITHUB_TRENDING_URL: const u8[:] = "https://github.com/trending?since=daily";
const DEFAULT_HN_FEED_URL:         const u8[:] = "https://hn.algolia.com/api/v1/search?tags=front_page&hitsPerPage=10";

struct Item {
    source:         u8[..16]  = "",
    title:          u8[..256] = "",
    summary:        u8[..512] = "",
    url:            u8[..256] = "",
    published:      u8[..64]  = "",
    author:         u8[..128] = "",
    lang:           u8[..32]  = "",
    metric_primary: u8[..32]  = "",
    metric_delta:   u8[..32]  = "",
    rank:           i32       = 0,
    item_key:       u8[..64]  = "",
    source_name:    u8[..64]  = "",
    profile:        u8[..32]  = "",
    score:          i32       = 0,
    is_read:        bool      = false,
    is_bookmarked:  bool      = false,
}

fn utf8_prefix_len(s: const u8[:], max_bytes: i64) -> i64
    requires non_neg: max_bytes >= 0
    ensures in_range: result >= 0 && result <= s.len && result <= max_bytes
{
    var n = if s.len > max_bytes { max_bytes } else { s.len };
    if n == s.len { return n; }
    // Back up off trailing UTF-8 continuation bytes so kgpui::valid_utf8 never rejects truncated text.
    while n > 0 && (s[n] & 0xc0) == 0x80
        invariant bounded: n >= 0 && n <= s.len && n <= max_bytes
    {
        n -= 1;
    }
    return n;
}

fn copy16(dst: u8[..16]&, src: const u8[:]) { dst.clear(); let n = utf8_prefix_len(src, 16); if n > 0 { dst.append(src[..n]); } }
fn copy32(dst: u8[..32]&, src: const u8[:]) { dst.clear(); let n = utf8_prefix_len(src, 32); if n > 0 { dst.append(src[..n]); } }
fn copy64(dst: u8[..64]&, src: const u8[:]) { dst.clear(); let n = utf8_prefix_len(src, 64); if n > 0 { dst.append(src[..n]); } }
fn copy128(dst: u8[..128]&, src: const u8[:]) { dst.clear(); let n = utf8_prefix_len(src, 128); if n > 0 { dst.append(src[..n]); } }
fn copy256(dst: u8[..256]&, src: const u8[:]) { dst.clear(); let n = utf8_prefix_len(src, 256); if n > 0 { dst.append(src[..n]); } }
fn copy512(dst: u8[..512]&, src: const u8[:]) { dst.clear(); let n = utf8_prefix_len(src, 512); if n > 0 { dst.append(src[..n]); } }

// ---- SMT-Verified Contracts ----

fn bounded_feed_limit(requested: i64) -> i64
    ensures lower_bound: result >= 0
    ensures upper_bound: result <= 12
{
    if requested < 0 { return 0; }
    if requested > 12 { return 12; }
    return requested;
}

fn clamp_filter(f: i32) -> i32
    ensures lower: result >= 0
    ensures upper: result <= 5
    ensures preserves: !(f >= 0 && f <= 5) || result == f
{
    if f < 0 || f > 5 { return FILTER_ALL; }
    return f;
}

fn clamp_score(s: i32) -> i32
    ensures lower: result >= 0
    ensures upper: result <= 100
    ensures preserves: !(s >= 0 && s <= 100) || result == s
{
    if s < 0 { return 0; }
    if s > 100 { return 100; }
    return s;
}

fn next_min_score(cur: i32) -> i32
    ensures lower: result >= 0
    ensures upper: result <= 100
{
    if cur < 50 { return 50; }
    if cur < 70 { return 70; }
    if cur < 80 { return 80; }
    return 0;
}

fn clamp_rank(r: i32) -> i32
    ensures lower: result >= 0
    ensures upper: result <= 100
    ensures preserves: !(r >= 0 && r <= 100) || result == r
{
    if r < 0 { return 0; }
    if r > 100 { return 100; }
    return r;
}

fn clamp_refresh_minutes(mins: i32) -> i32
    ensures lower: result >= 5
    ensures upper: result <= 60
    ensures preserves: !(mins >= 5 && mins <= 60) || result == mins
{
    if mins < 5 { return 5; }
    if mins > 60 { return 60; }
    return mins;
}

fn next_refresh_minutes(cur: i32) -> i32
    ensures lower: result >= 5
    ensures upper: result <= 60
{
    if cur < 15 { return 15; }
    if cur < 30 { return 30; }
    if cur < 60 { return 60; }
    return 5;
}

fn is_valid_iso_date(year: i32, month: i32, day: i32, hour: i32, min: i32) -> bool
    ensures exact: result == (year >= 1970 && year <= 2100 && month >= 1 && month <= 12 &&
                              day >= 1 && day <= 31 && hour >= 0 && hour <= 23 && min >= 0 && min <= 59)
{
    if year < 1970 || year > 2100 { return false; }
    if month < 1 || month > 12 { return false; }
    if day < 1 || day > 31 { return false; }
    if hour < 0 || hour > 23 { return false; }
    if min < 0 || min > 59 { return false; }
    return true;
}

// Classifies elapsed seconds into a WeChat-style relative-time display bucket:
// 0 = Just now, 1 = minutes ago, 2 = hours ago, 3 = Yesterday, 4 = days ago, 5 = calendar date
fn relative_time_bucket(delta_sec: i64) -> i32
    ensures valid_bucket: result >= 0 && result <= 5
    ensures under_minute: !(delta_sec < 60) || result == 0
    ensures under_hour: !(delta_sec >= 60 && delta_sec < 3600) || result == 1
    ensures under_day: !(delta_sec >= 3600 && delta_sec < 86400) || result == 2
    ensures yesterday: !(delta_sec >= 86400 && delta_sec < 172800) || result == 3
    ensures under_week: !(delta_sec >= 172800 && delta_sec < 604800) || result == 4
    ensures older_date: !(delta_sec >= 604800) || result == 5
{
    if delta_sec < 60 { return TIME_JUST_NOW; }
    if delta_sec < 3600 { return TIME_MINUTES; }
    if delta_sec < 86400 { return TIME_HOURS; }
    if delta_sec < 172800 { return TIME_YESTERDAY; }
    if delta_sec < 604800 { return TIME_DAYS; }
    return TIME_DATE;
}

fn is_valid_category(c: i32) -> bool
    ensures exact: result == (c >= CAT_POST && c <= CAT_DOCS)
{
    return c >= CAT_POST && c <= CAT_DOCS;
}

// ---- Item Constructors & Source/Platform Classification ----

fn make_item(source: const u8[:], title: const u8[:], summary: const u8[:],
             url: const u8[:], published: const u8[:], author: const u8[:] = "",
             lang: const u8[:] = "", metric_primary: const u8[:] = "",
             metric_delta: const u8[:] = "", rank: i32 = 0,
             item_key: const u8[:] = "", source_name: const u8[:] = "",
             profile: const u8[:] = "", score: i32 = 0,
             is_read: bool = false, is_bookmarked: bool = false) -> Item {
    var item = Item {
        rank: clamp_rank(rank),
        score: clamp_score(score),
        is_read: is_read,
        is_bookmarked: is_bookmarked,
        ..
    };
    copy16(item.source, source);
    copy256(item.title, title);
    copy512(item.summary, summary);
    copy256(item.url, url);
    copy64(item.published, published);
    copy128(item.author, author);
    copy32(item.lang, lang);
    copy32(item.metric_primary, metric_primary);
    copy32(item.metric_delta, metric_delta);
    copy64(item.item_key, item_key);
    copy64(item.source_name, source_name);
    copy32(item.profile, profile);
    return item;
}

fn source_kind(src: const u8[:]) -> i32 {
    if src == "GitHub" || src == "github" || src == "GITHUB" { return SRC_GITHUB; }
    if src == "HackerNews" || src == "Hacker News" || src == "hacker_news" || src == "hacker-news" || src == "hn" || src == "HN" { return SRC_HN; }
    if src == "X" || src == "x" || src == "Twitter" { return SRC_X; }
    if src == "rss" || src == "RSS" || src == "atom" || src == "ATOM" || src == "reddit" || src == "radar" { return SRC_RSS; }
    return SRC_UNKNOWN;
}

fn item_matches_filter(filter: i32, item: const Item&) -> bool {
    let f = clamp_filter(filter);
    if f == FILTER_ALL { return true; }
    if f == FILTER_BOOKMARKED { return item.is_bookmarked; }
    let sk = source_kind(item.source[..]);
    if f == FILTER_GITHUB { return sk == SRC_GITHUB; }
    if f == FILTER_HN { return sk == SRC_HN; }
    if f == FILTER_X { return sk == SRC_X; }
    if f == FILTER_RSS { return sk == SRC_RSS || sk == SRC_UNKNOWN; }
    return true;
}

fn item_matches_view(filter: i32, unread_only: bool, item: const Item&) -> bool {
    if unread_only && item.is_read { return false; }
    return item_matches_filter(filter, item);
}

fn format_horizon_score(score: i32, out: u8[>..]&) {
    out.clear();
    let s = clamp_score(score);
    let whole = s / 10;
    let frac = s % 10;
    format(out, whole, ".", frac);
}

fn profile_label(profile: const u8[:], zh: bool, lang: i32) -> const u8[:] {
    if profile == "open-source" {
        if lang == 2 { return "متن‌باز"; }
        return if zh { "开源趋势" } else { "Open Source" };
    }
    if profile == "ai-frontier" {
        if lang == 2 { return "هوش مصنوعی"; }
        return if zh { "AI 前沿" } else { "AI Frontier" };
    }
    if profile == "tech-blog" {
        if lang == 2 { return "مهندسی"; }
        return if zh { "深度技术" } else { "Deep Dive" };
    }
    if profile == "science-news" {
        if lang == 2 { return "علمی"; }
        return if zh { "科学前沿" } else { "Science" };
    }
    if profile == "finance-news" {
        if lang == 2 { return "مالی"; }
        return if zh { "财经资讯" } else { "Finance" };
    }
    if profile == "tech-news" {
        if lang == 2 { return "اخبار فناوری"; }
        return if zh { "科技热点" } else { "Tech News" };
    }
    return "";
}

// Detects legacy server responses returning kense-labs/kchat commit URLs instead of GitHub Trending.
fn is_legacy_commit_item(item: const Item&) -> bool {
    return find(item.url[..], "/commit/") >= 0 || find(item.url[..], "/commits/") >= 0;
}

fn is_legacy_github_url(url: const u8[:]) -> bool {
    return url.len == 0 || find(url, "kense-labs/kchat/commits") >= 0;
}

// Official platform display name localized for EN (0) / ZH (1) / FA (2)
fn source_account_name(kind: i32, zh: bool, lang: i32) -> const u8[:] {
    if kind == SRC_GITHUB {
        if lang == 2 { return "ترند گیت‌هاب"; }
        return if zh { "GitHub 趋势榜" } else { "GitHub Trending" };
    }
    if kind == SRC_HN {
        if lang == 2 { return "هکر نیوز"; }
        return "Hacker News";
    }
    if kind == SRC_X {
        if lang == 2 { return "ایکس (X)"; }
        return if zh { "X 动态" } else { "X" };
    }
    if kind == SRC_RSS {
        if lang == 2 { return "خبرنامه فناوری"; }
        return if zh { "AI & 科技资讯" } else { "Tech & AI" };
    }
    if lang == 2 { return "اشتراک‌ها"; }
    return if zh { "订阅动态" } else { "Subscriptions" };
}

fn source_short_tag(kind: i32) -> const u8[:] {
    if kind == SRC_GITHUB { return "GitHub"; }
    if kind == SRC_HN { return "HN"; }
    if kind == SRC_X { return "X"; }
    if kind == SRC_RSS { return "RSS"; }
    return "Feed";
}

// Official GitHub Linguist programming language dot colors
fn language_color_hex(lang: const u8[:]) -> u32 {
    if lang == "Python" { return 0x3572a5; }
    if lang == "TypeScript" { return 0x3178c6; }
    if lang == "JavaScript" { return 0xf1e05a; }
    if lang == "Rust" { return 0xdea584; }
    if lang == "Go" { return 0x00add8; }
    if lang == "C++" { return 0xf34b7d; }
    if lang == "C" { return 0x6b7280; }
    if lang == "Java" { return 0xb07219; }
    if lang == "Swift" { return 0xf05138; }
    if lang == "Kotlin" { return 0xa97bff; }
    if lang == "C#" { return 0x178600; }
    if lang == "Shell" { return 0x89e051; }
    if lang == "Zig" { return 0xec915c; }
    if lang == "Vue" { return 0x41b883; }
    if lang == "HTML" { return 0xe34c26; }
    if lang == "CSS" { return 0x563d7c; }
    if lang == "Ruby" { return 0x701516; }
    if lang == "PHP" { return 0x4f5d95; }
    if lang == "Dart" { return 0x00b4ab; }
    if lang == "Jupyter Notebook" { return 0xda5b0b; }
    return 0x64748b;
}

fn ascii_lo(b: u8) -> u8 {
    return if b >= 'A' && b <= 'Z' { b + 32 } else { b };
}

fn starts_with_ci(s: const u8[:], pfx: const u8[:]) -> bool {
    if s.len < pfx.len { return false; }
    for i in pfx.len {
        if ascii_lo(s[i]) != ascii_lo(pfx[i]) { return false; }
    }
    return true;
}

fn classify_category(title: const u8[:]) -> i32 {
    let t = trim(title);
    if starts_with_ci(t, "release") || starts_with_ci(t, "v0.") || starts_with_ci(t, "v1.") { return CAT_RELEASE; }
    if starts_with_ci(t, "feat") { return CAT_FEAT; }
    if starts_with_ci(t, "fix") { return CAT_FIX; }
    if starts_with_ci(t, "perf") { return CAT_PERF; }
    if starts_with_ci(t, "test") { return CAT_TEST; }
    if starts_with_ci(t, "docs") || starts_with_ci(t, "chore") { return CAT_DOCS; }
    return CAT_POST;
}

fn category_label(cat: i32, zh: bool, lang: i32) -> const u8[:] {
    if cat == CAT_RELEASE {
        if lang == 2 { return "انتشار"; }
        return if zh { "版本发布" } else { "Release" };
    }
    if cat == CAT_FEAT {
        if lang == 2 { return "ویژگی"; }
        return if zh { "新功能" } else { "Feature" };
    }
    if cat == CAT_FIX {
        if lang == 2 { return "رفع اشکال"; }
        return if zh { "问题修复" } else { "Fix" };
    }
    if cat == CAT_PERF {
        if lang == 2 { return "بهینه‌سازی"; }
        return if zh { "性能优化" } else { "Perf" };
    }
    if cat == CAT_TEST {
        if lang == 2 { return "آزمایش"; }
        return if zh { "质量验证" } else { "Testing" };
    }
    if cat == CAT_DOCS {
        if lang == 2 { return "مستندات"; }
        return if zh { "工程维护" } else { "Docs" };
    }
    if lang == 2 { return "پست"; }
    return if zh { "推送" } else { "Post" };
}

fn sanitize_summary_html(src: const u8[:], out: u8[>..]&) {
    out.clear();
    var dec: u8[>..] = [];
    var i: i64 = 0;
    while i < src.len {
        if src[i] == '&' {
            let rem = src[i..];
            if starts_with(rem, "&amp;") { dec.push('&'); i += 5; continue; }
            if starts_with(rem, "&quot;") { dec.push('"'); i += 6; continue; }
            if starts_with(rem, "&#39;") || starts_with(rem, "&apos;") { dec.push(39); i += 5; continue; }
            if starts_with(rem, "&#x27;") { dec.push(39); i += 6; continue; }
            if starts_with(rem, "&lt;") { dec.push('<'); i += 4; continue; }
            if starts_with(rem, "&gt;") { dec.push('>'); i += 4; continue; }
            if starts_with(rem, "&nbsp;") { dec.push(' '); i += 6; continue; }
        }
        dec.push(src[i]);
        i += 1;
    }
    var in_tag = false;
    var last_sp = false;
    for b in dec {
        if b == '<' { in_tag = true; continue; }
        if b == '>' { in_tag = false; if !last_sp && out.len > 0 { out.push(' '); last_sp = true; } continue; }
        if in_tag { continue; }
        if b == '\r' || b == '\n' || b == '\t' || b == ' ' {
            if !last_sp && out.len > 0 { out.push(' '); }
            last_sp = true;
        } else {
            out.push(b);
            last_sp = false;
        }
    }
    while out.len > 0 && out[out.len - 1] == ' ' { out.pop(); }
}

fn eq_ci_lit(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if ascii_lo(a[i]) != ascii_lo(b[i]) { return false; } }
    return true;
}

// Suppresses duplicate, HTML-only, or boilerplate summaries (e.g. Lobste.rs "<p><a ...>Comments</a></p>").
fn distinct_summary(title: const u8[:], summary: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let t = trim(title);
    var cleaned: u8[>..] = [];
    sanitize_summary_html(trim(summary), cleaned);
    let s = trim(cleaned[..]);
    if s.len == 0 || s == t { return false; }
    if eq_ci_lit(s, "comments") || eq_ci_lit(s, "view comments") ||
       eq_ci_lit(s, "read more") || eq_ci_lit(s, "discussion") || eq_ci_lit(s, "link") {
        return false;
    }
    if t.len > 0 && starts_with(s, t) {
        let rest = trim(s[t.len..]);
        if rest.len < 6 { return false; }
        let take = utf8_prefix_len(rest, 220);
        if take > 0 { out.append(rest[..take]); }
        return take > 0;
    }
    let take = utf8_prefix_len(s, 220);
    if take > 0 { out.append(s[..take]); }
    return take > 0;
}

// Extracts clean readable source domain/path (e.g. "github.com/Thysrael/Horizon" or "arxiv.org").
fn extract_source_label(url: const u8[:], source_k: i32, out: u8[>..]&) {
    out.clear();
    let u = trim(url);
    var start: i64 = 0;
    if starts_with(u, "https://") { start = 8; }
    else if starts_with(u, "http://") { start = 7; }
    else {
        out.append(source_short_tag(source_k));
        return;
    }
    let rest = u[start..];
    let clean = if starts_with(rest, "www.") { rest[4..] } else { rest };
    var end: i64 = 0;
    var slashes: i32 = 0;
    let max_slashes: i32 = if starts_with(clean, "github.com/") { 3 } else { 1 };
    while end < clean.len {
        let b = clean[end];
        if b == '?' || b == '#' { break; }
        if b == '/' {
            slashes += 1;
            if slashes >= max_slashes { break; }
        }
        end += 1;
    }
    if end == 0 { out.append(source_short_tag(source_k)); return; }
    let take = utf8_prefix_len(clean[..end], 48);
    if take > 0 { out.append(clean[..take]); }
    else { out.append(source_short_tag(source_k)); }
}

// Formats platform trending highlight badge (e.g. "+1,276 今日" / "+1,276 today" / "▲ 1,379").
fn format_delta_badge(item: const Item&, zh: bool, lang: i32, out: u8[>..]&) -> bool {
    out.clear();
    let sk = source_kind(item.source[..]);
    if sk == SRC_GITHUB && item.metric_delta.len > 0 {
        out.append("+");
        out.append(item.metric_delta[..]);
        if lang == 2 { out.append(" امروز"); }
        else if zh { out.append(" 今日"); }
        else { out.append(" today"); }
        return true;
    }
    if sk == SRC_HN && item.metric_primary.len > 0 {
        out.append("▲ ");
        out.append(item.metric_primary[..]);
        return true;
    }
    return false;
}

// Formats clean rank label ("#1 今日热榜" / "#1 Trending" / "#1 ترند امروز")
fn format_hero_rank(item: const Item&, zh: bool, lang: i32, out: u8[>..]&) {
    out.clear();
    let r = if item.rank > 0 { item.rank } else { 1 };
    let sk = source_kind(item.source[..]);
    if sk == SRC_GITHUB {
        if lang == 2 { format(out, "#", r, " ترند روز"); }
        else if zh { format(out, "#", r, " 今日热榜"); }
        else { format(out, "#", r, " Trending Today"); }
    } else if sk == SRC_HN {
        if lang == 2 { format(out, "#", r, " داغ‌ترین"); }
        else if zh { format(out, "#", r, " 头条热议"); }
        else { format(out, "#", r, " Front Page"); }
    } else {
        if lang == 2 { format(out, "برگزیده"); }
        else if zh { format(out, "精选推荐"); }
        else { format(out, "Featured"); }
    }
}

// Interleaves mixed platform items deterministically: [GitHub #1, HN #1, X #1, GitHub #2, HN #2, ...].
fn interleave_by_source(src: const Item[:], out: Item[>..]&) {
    out.clear();
    var gh: Item[>..] = [];
    var hn: Item[>..] = [];
    var xs: Item[>..] = [];
    var ot: Item[>..] = [];
    for it in src {
        let sk = source_kind(it.source[..]);
        if sk == SRC_GITHUB { gh.push(it); }
        else if sk == SRC_HN { hn.push(it); }
        else if sk == SRC_X { xs.push(it); }
        else { ot.push(it); }
    }
    var ig: i64 = 0; var ih: i64 = 0; var ix: i64 = 0; var io: i64 = 0;
    while ig < gh.len || ih < hn.len || ix < xs.len || io < ot.len {
        if ig < gh.len { out.push(gh[ig]); ig += 1; }
        if ih < hn.len { out.push(hn[ih]); ih += 1; }
        if ix < xs.len { out.push(xs[ix]); ix += 1; }
        if io < ot.len { out.push(ot[io]); io += 1; }
    }
}

// Stable deterministic translation key ("act:<16-hex-fnv1a>") for st.translations cache.
fn item_translate_key(item: const Item&, idx: i64, out: u8[>..]&) {
    out.clear();
    var h: u64 = 14695981039346656037;
    if item.url.len > 0 {
        for b in item.url[..] { h = (h ^ b) * 1099511628211; }
    } else {
        for b in item.title[..] { h = (h ^ b) * 1099511628211; }
        h = (h ^ (idx as u64)) * 1099511628211;
    }
    out.append("act:");
    let hex = "0123456789abcdef";
    for shift_i in 16 {
        let nib = ((h >> ((15 - shift_i) * 4)) & 15) as i64;
        out.push(hex[nib]);
    }
}

// ---- Pure-K ISO-8601 Parser & Localized WeChat Timestamp Formatter ----

fn parse_2d(s: const u8[:], off: i64) -> i32 {
    if off < 0 || off + 2 > s.len { return -1; }
    let a = s[off]; let b = s[off + 1];
    if a < '0' || a > '9' || b < '0' || b > '9' { return -1; }
    return ((a - '0') as! i32) * 10 + (b - '0');
}

fn parse_4d(s: const u8[:], off: i64) -> i32 {
    let hi = parse_2d(s, off);
    let lo = parse_2d(s, off + 2);
    if hi < 0 || lo < 0 { return -1; }
    return hi * 100 + lo;
}

fn is_leap_year(y: i32) -> bool {
    return (y % 4 == 0 && y % 100 != 0) || (y % 400 == 0);
}

fn days_in_month(y: i32, m: i32) -> i32 {
    if m == 2 { return if is_leap_year(y) { 29 } else { 28 }; }
    if m == 4 || m == 6 || m == 9 || m == 11 { return 30; }
    return 31;
}

// Parses "YYYY-MM-DDTHH:MM:SSZ" (or "+HH:MM"/"-HH:MM") into UTC epoch milliseconds.
fn parse_iso8601_ms(raw: const u8[:], out_ms: i64&, out_month: i32&, out_day: i32&) -> bool {
    out_ms = 0; out_month = 0; out_day = 0;
    let s = trim(raw);
    if s.len < 16 { return false; }
    if s[4] != '-' || s[7] != '-' || (s[10] != 'T' && s[10] != 't' && s[10] != ' ') || s[13] != ':' { return false; }
    let yr = parse_4d(s, 0);
    let mo = parse_2d(s, 5);
    let dy = parse_2d(s, 8);
    let hr = parse_2d(s, 11);
    let mn = parse_2d(s, 14);
    let sc = if s.len >= 19 && s[16] == ':' { parse_2d(s, 17) } else { 0 };
    if !is_valid_iso_date(yr, mo, dy, hr, mn) || sc < 0 || sc > 60 { return false; }
    var days: i64 = 0;
    var y: i32 = 1970;
    while y < yr {
        days += if is_leap_year(y) { 366 } else { 365 };
        y += 1;
    }
    var m: i32 = 1;
    while m < mo {
        days += days_in_month(yr, m);
        m += 1;
    }
    days += dy - 1;
    let sc_c: i32 = if sc > 59 { 59 } else { sc };
    var sec: i64 = days * 86400 + (hr as i64) * 3600 + (mn as i64) * 60 + sc_c;
    if s.len >= 25 && (s[19] == '+' || s[19] == '-') && s[22] == ':' {
        let tzh = parse_2d(s, 20);
        let tzm = parse_2d(s, 23);
        if tzh >= 0 && tzh <= 14 && tzm >= 0 && tzm <= 59 {
            let off_sec: i64 = (tzh as i64) * 3600 + (tzm as i64) * 60;
            if s[19] == '+' { sec -= off_sec; } else { sec += off_sec; }
        }
    }
    out_ms = sec * 1000;
    out_month = mo;
    out_day = dy;
    return true;
}

fn en_month_short(mo: i32) -> const u8[:] {
    let names: const u8[:][12] = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
    if mo >= 1 && mo <= 12 { return names[mo - 1]; }
    return "";
}

fn parse_epoch_ms_date(raw: const u8[:], out_ms: i64&, out_month: i32&, out_day: i32&) -> bool {
    let s = trim(raw);
    if s.len < 10 || s.len > 16 { return false; }
    for b in s { if b < '0' || b > '9' { return false; } }
    let v, ok = parse_int(s);
    if !ok || v < 1000000000 { return false; }
    let ms = if v < 100000000000 { v * 1000 } else { v };
    var days = ms / 86400000;
    var y: i32 = 1970;
    while y < 2100 {
        let yd: i64 = if is_leap_year(y) { 366 } else { 365 };
        if days < yd { break; }
        days -= yd;
        y += 1;
    }
    var m: i32 = 1;
    while m < 12 {
        let md: i64 = days_in_month(y, m);
        if days < md { break; }
        days -= md;
        m += 1;
    }
    out_ms = ms;
    out_month = m;
    out_day = (days + 1) as! i32;
    return true;
}

// Format raw published timestamp into clean WeChat-style relative/date string (ZH / EN / FA).
fn format_published(raw: const u8[:], now_ms: i64, zh: bool, lang: i32, out: u8[>..]&) {
    out.clear();
    let t = trim(raw);
    if t.len == 0 { return; }
    if t == "today" || t == "今日" || t == "Today" || t == "امروز" {
        if lang == 2 { out.append("امروز"); }
        else if zh { out.append("今日"); }
        else { out.append("Today"); }
        return;
    }
    if t == "刚刚" || t == "Just now" || t == "هم‌اکنون" {
        if lang == 2 { out.append("هم‌اکنون"); }
        else if zh { out.append("刚刚"); }
        else { out.append("Just now"); }
        return;
    }
    var ts_ms: i64 = 0; var mo: i32 = 0; var dy: i32 = 0;
    if !parse_iso8601_ms(t, ts_ms, mo, dy) && !parse_epoch_ms_date(t, ts_ms, mo, dy) {
        let take = if t.len > 16 { 16 } else { t.len };
        out.append(t[..take]);
        return;
    }
    if now_ms > 1000000000000 && ts_ms <= now_ms + 300000 {
        let delta_sec: i64 = if now_ms > ts_ms { (now_ms - ts_ms) / 1000 } else { 0 };
        let b = relative_time_bucket(delta_sec);
        if b == TIME_JUST_NOW {
            if lang == 2 { out.append("هم‌اکنون"); }
            else if zh { out.append("刚刚"); }
            else { out.append("Just now"); }
            return;
        }
        if b == TIME_MINUTES {
            let mins = delta_sec / 60;
            if lang == 2 { format(out, mins, " دقیقه پیش"); }
            else if zh { format(out, mins, "分钟前"); }
            else { format(out, mins, "m ago"); }
            return;
        }
        if b == TIME_HOURS {
            let hrs = delta_sec / 3600;
            if lang == 2 { format(out, hrs, " ساعت پیش"); }
            else if zh { format(out, hrs, "小时前"); }
            else { format(out, hrs, "h ago"); }
            return;
        }
        if b == TIME_YESTERDAY {
            if lang == 2 { out.append("دیروز"); }
            else if zh { out.append("昨天"); }
            else { out.append("Yesterday"); }
            return;
        }
        if b == TIME_DAYS {
            let d = delta_sec / 86400;
            if lang == 2 { format(out, d, " روز پیش"); }
            else if zh { format(out, d, "天前"); }
            else { format(out, d, "d ago"); }
            return;
        }
    }
    if lang == 2 { format(out, mo, "/", dy); }
    else if zh { format(out, mo, "月", dy, "日"); }
    else { format(out, en_month_short(mo), " ", dy); }
}
