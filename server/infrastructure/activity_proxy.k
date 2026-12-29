// Server-side ActivityBar feed proxy. External feeds are fetched once by the
// gateway and shared through Redis so clients never scrape upstreams directly.
// Default sources:
//   - github: official GitHub Trending (https://github.com/trending?since=daily)
//   - hn:     official Hacker News front page (Algolia HN API)
//   - x:      optional configured X feed URL (KCHAT_ACTIVITY_X_URL)
namespace activity_proxy;

import std;
import json;
import http.client;
import server.domain.json_codec;
import server.infrastructure.redis_cache;

const MAX_FEED_BYTES: i64 = 1048576;
const MAX_ITEMS: i64 = 10;
const CACHE_TTL_SECONDS: i64 = 300;

fn configured_url(source: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var key: u8[>..] = [];
    if source == "github" { key.append("KCHAT_ACTIVITY_GITHUB_URL"); }
    else if source == "hn" { key.append("KCHAT_ACTIVITY_HN_URL"); }
    else if source == "x" { key.append("KCHAT_ACTIVITY_X_URL"); }
    else { return false; }
    if !env(key[..], out) || out.len == 0 {
        if source == "github" {
            out.append("https://github.com/trending?since=daily");
        } else if source == "hn" {
            out.append("https://hn.algolia.com/api/v1/search?tags=front_page&hitsPerPage=10");
        } else {
            return false;
        }
    }
    let u = trim(out[..]);
    if !(starts_with(u, "http://") || starts_with(u, "https://")) { out.clear(); return false; }
    if find(u, "#") >= 0 || find(u, "..") >= 0 { out.clear(); return false; }
    return true;
}

fn clean_text(src: const u8[:], out: u8[>..]&, cap: i64) {
    out.clear();
    if cap <= 0 { return; }
    // Decode XML/HTML entities before stripping tags so escaped HTML (`&lt;p&gt;...`) never leaks.
    var dec: u8[>..] = [];
    var i: i64 = 0;
    while i < src.len {
        if starts_with(src[i..], "&amp;") { dec.push('&'); i += 5; }
        else if starts_with(src[i..], "&quot;") { dec.push('"'); i += 6; }
        else if starts_with(src[i..], "&#39;") || starts_with(src[i..], "&apos;") { dec.push(39); i += 5; }
        else if starts_with(src[i..], "&#x27;") { dec.push(39); i += 6; }
        else if starts_with(src[i..], "&lt;") { dec.push('<'); i += 4; }
        else if starts_with(src[i..], "&gt;") { dec.push('>'); i += 4; }
        else if starts_with(src[i..], "&nbsp;") { dec.push(' '); i += 6; }
        else { dec.push(src[i]); i += 1; }
    }
    var in_tag = false;
    var plain: u8[>..] = [];
    for b in dec {
        if b == '<' { in_tag = true; continue; }
        if b == '>' { in_tag = false; plain.push(' '); continue; }
        if !in_tag { plain.push(b); }
    }
    let t = trim(plain[..]);
    var last_sp = false;
    for b in t {
        if out.len >= cap { break; }
        if b == '\r' || b == '\n' || b == '\t' || b == ' ' {
            if !last_sp && out.len > 0 { out.push(' '); }
            last_sp = true;
        } else {
            out.push(b); last_sp = false;
        }
    }
    while out.len > 0 && out[out.len - 1] == ' ' { out.pop(); }
}

fn copy_digits_commas(src: const u8[:], out: u8[>..]&) {
    out.clear();
    for b in src {
        if (b >= '0' && b <= '9') || b == ',' { out.push(b); }
    }
}

fn tag_value(body: const u8[:], tag: const u8[:], out: u8[>..]&, cap: i64) -> bool {
    out.clear();
    let start = find(body, str("<", tag));
    if start < 0 { return false; }
    let gt = find(body[start..], ">");
    if gt < 0 { return false; }
    let from = start + gt + 1;
    let end = find(body[from..], str("</", tag, ">"));
    if end < 0 { return false; }
    clean_text(body[from..from + end], out, cap);
    return out.len > 0;
}

fn link_value(body: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let pos = find(body, "<link");
    if pos < 0 { return false; }
    let end = find(body[pos..], ">");
    if end < 0 { return false; }
    let line = body[pos..pos + end + 1];
    let hp = find(line, "href=");
    if hp >= 0 {
        let q = hp + 6;
        if q < line.len && (line[q] == '"' || line[q] == 39) {
            let close = find(line[q + 1..], line[q..q + 1]);
            if close >= 0 { out.append(line[q + 1..q + 1 + close]); return out.len > 0; }
        }
    }
    let from = pos + end + 1;
    let close = find(body[from..], "</link>");
    if close >= 0 { clean_text(body[from..from + close], out, 512); return out.len > 0; }
    return false;
}

fn hash_url(url: const u8[:]) -> u64 {
    var h: u64 = 14695981039346656037;
    for b in url { h = (h ^ b) * 1099511628211; }
    return if h == 0 { 1 } else { h };
}

fn http_get_public(url: const u8[:], accept: const u8[:], timeout_ms: i32, out_body: u8[>..]&, err: u8[>..]&) -> bool {
    out_body.clear(); err.clear();
    var req = http::Request { .. };
    req.method.clear(); req.method.append("GET");
    req.url.append(url);
    req.allow_private = false;
    req.follow_redirects = true;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 3000;
    req.timeout_ms = timeout_ms;
    req.max_response_bytes = MAX_FEED_BYTES;
    req.headers.append("Accept: "); req.headers.append(accept); req.headers.append("\r\n");
    req.headers.append("User-Agent: Mozilla/5.0 (compatible; KChat-ActivityProxy/2.0)\r\n");
    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    if !http::request(req, resp, herr) || resp.status < 200 || resp.status >= 300 {
        if resp.status > 0 { format(err, "activity upstream HTTP status ", resp.status); }
        else if herr.len > 0 { err.append("activity upstream unavailable: "); err.append(herr[..]); }
        else { err.append("activity upstream unavailable"); }
        return false;
    }
    out_body.append(resp.body[..]);
    return out_body.len > 0;
}

fn fetch_github_trending(url: const u8[:], source: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var body: u8[>..] = [];
    if !http_get_public(url, "text/html,application/xhtml+xml;q=0.9,*/*;q=0.1", 7000, body, err) { return false; }
    out.append("{\"source\":"); json::format_string(out, source); out.append(",\"items\":[");
    var pos: i64 = 0;
    var count: i64 = 0;
    while pos < body.len && count < MAX_ITEMS {
        let rel = find(body[pos..], "<article class=\"Box-row\"");
        if rel < 0 { break; }
        let start = pos + rel;
        let end_rel = find(body[start..], "</article>");
        if end_rel < 0 { break; }
        let art = body[start..start + end_rel];
        pos = start + end_rel + 10;

        let h2_pos = find(art, "<h2");
        if h2_pos < 0 { continue; }
        let h2_end = find(art[h2_pos..], "</h2>");
        if h2_end < 0 { continue; }
        let h2_seg = art[h2_pos..h2_pos + h2_end];
        let href_p = find(h2_seg, "href=\"/");
        if href_p < 0 { continue; }
        let ps = href_p + 7;
        let pe = find(h2_seg[ps..], "\"");
        if pe <= 0 { continue; }
        let repo = trim(h2_seg[ps..ps + pe]);
        let slash = find(repo, "/");
        if slash <= 0 || slash + 1 >= repo.len { continue; }
        let owner = repo[..slash];

        var desc: u8[>..] = [];
        let pp = find(art, "<p class=\"col-9");
        if pp >= 0 {
            let pg = find(art[pp..], ">");
            if pg >= 0 {
                let ds = pp + pg + 1;
                let de = find(art[ds..], "</p>");
                if de > 0 { clean_text(art[ds..ds + de], desc, 480); }
            }
        }
        var lang: u8[>..] = [];
        let lp = find(art, "itemprop=\"programmingLanguage\"");
        if lp >= 0 {
            let lg = find(art[lp..], ">");
            if lg >= 0 {
                let ls = lp + lg + 1;
                let le = find(art[ls..], "</span>");
                if le > 0 { clean_text(art[ls..ls + le], lang, 32); }
            }
        }
        var stars: u8[>..] = [];
        let sp = find(art, "/stargazers\"");
        if sp >= 0 {
            let sg = find(art[sp..], ">");
            if sg >= 0 {
                let ss = sp + sg + 1;
                let se = find(art[ss..], "</a>");
                if se > 0 { var tmp: u8[>..] = []; clean_text(art[ss..ss + se], tmp, 32); copy_digits_commas(tmp[..], stars); }
            }
        }
        var delta: u8[>..] = [];
        var tp = find(art, "stars today");
        if tp < 0 { tp = find(art, "stars this week"); }
        if tp > 0 {
            let ls = if tp > 28 { tp - 28 } else { 0 };
            var tmp: u8[>..] = []; clean_text(art[ls..tp], tmp, 28); copy_digits_commas(tmp[..], delta);
        }

        count += 1;
        if count > 1 { out.push(','); }
        var link: u8[>..] = []; link.append("https://github.com/"); link.append(repo);
        out.push('{');
        out.append("\"title\":"); json::format_string(out, repo);
        out.append(",\"summary\":"); json::format_string(out, desc[..]);
        out.append(",\"published\":\"today\"");
        out.append(",\"url\":"); json::format_string(out, link[..]);
        out.append(",\"author\":"); json::format_string(out, owner);
        out.append(",\"lang\":"); json::format_string(out, lang[..]);
        out.append(",\"stars\":"); json::format_string(out, stars[..]);
        out.append(",\"stars_today\":"); json::format_string(out, delta[..]);
        out.append(",\"rank\":"); format(out, count);
        out.push('}');
    }
    out.append("]}");
    if count == 0 { out.clear(); err.append("GitHub Trending returned no repositories"); return false; }
    return true;
}

fn fetch_hacker_news(url: const u8[:], source: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var body: u8[>..] = [];
    if !http_get_public(url, "application/json,*/*;q=0.1", 6000, body, err) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, perr = json::parse(body[..], nodes, decoded);
    if perr.len > 0 || !root { err.append("invalid Hacker News JSON"); return false; }
    let hits = json::member(root, "hits");
    if !hits { err.append("missing Hacker News hits"); return false; }
    out.append("{\"source\":"); json::format_string(out, source); out.append(",\"items\":[");
    var count: i64 = 0;
    json::each(hits) { h =>
        if count < MAX_ITEMS {
            var title: u8[>..] = []; json_codec::j_str_def(h, "title", "", title);
            if title.len > 0 {
                var link: u8[>..] = []; json_codec::j_str_def(h, "url", "", link);
                var oid: u8[>..] = []; json_codec::j_str_def(h, "objectID", "", oid);
                if link.len == 0 && oid.len > 0 { link.append("https://news.ycombinator.com/item?id="); link.append(oid[..]); }
                var author: u8[>..] = []; json_codec::j_str_def(h, "author", "", author);
                var created: u8[>..] = []; json_codec::j_str_def(h, "created_at", "", created);
                let pts = json_codec::j_i64(h, "points", 0);
                let cmts = json_codec::j_i64(h, "num_comments", 0);
                var pts_s: u8[>..] = []; if pts > 0 { format(pts_s, pts); }
                var cmts_s: u8[>..] = []; if cmts >= 0 { format(cmts_s, cmts); }
                count += 1;
                if count > 1 { out.push(','); }
                out.push('{');
                out.append("\"title\":"); json::format_string(out, title[..]);
                out.append(",\"summary\":\"\"");
                out.append(",\"published\":"); json::format_string(out, created[..]);
                out.append(",\"url\":"); json::format_string(out, link[..]);
                out.append(",\"author\":"); json::format_string(out, author[..]);
                out.append(",\"stars\":"); json::format_string(out, pts_s[..]);
                out.append(",\"stars_today\":"); json::format_string(out, cmts_s[..]);
                out.append(",\"rank\":"); format(out, count);
                out.push('}');
            }
        }
    };
    out.append("]}");
    if count == 0 { out.clear(); err.append("Hacker News returned no stories"); return false; }
    return true;
}

fn fetch(url: const u8[:], source: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var body_buf: u8[>..] = [];
    if !http_get_public(url, "application/atom+xml,application/rss+xml,application/xml,text/xml;q=0.9,*/*;q=0.2", 5000, body_buf, err) {
        return false;
    }
    let body = body_buf[..];
    let atom = find(body, "<entry") >= 0;
    let marker = if atom { "<entry" } else { "<item" };
    let close_tag = if atom { "</entry>" } else { "</item>" };
    out.append("{\"source\":"); json::format_string(out, source); out.append(",\"items\":[");
    var pos: i64 = 0;
    var count: i64 = 0;
    while pos < body.len && count < MAX_ITEMS {
        let rel = find(body[pos..], marker);
        if rel < 0 { break; }
        let start = pos + rel;
        let span = find(body[start..], close_tag);
        if span < 0 { break; }
        let end = start + span + close_tag.len;
        var title: u8[>..] = []; var summary: u8[>..] = [];
        var published: u8[>..] = []; var link: u8[>..] = [];
        let ok_title = tag_value(body[start..end], "title", title, 256);
        let _ = tag_value(body[start..end], "summary", summary, 512);
        if summary.len == 0 { let _ = tag_value(body[start..end], "description", summary, 512); }
        if !tag_value(body[start..end], "updated", published, 64) { let _ = tag_value(body[start..end], "pubDate", published, 64); }
        let _ = link_value(body[start..end], link);
        if ok_title {
            if count > 0 { out.push(','); }
            out.push('{'); json::format_string(out, "title"); out.push(':'); json::format_string(out, title[..]);
            out.append(",\"summary\":"); json::format_string(out, summary[..]);
            out.append(",\"published\":"); json::format_string(out, published[..]);
            out.append(",\"url\":"); json::format_string(out, link[..]); out.push('}'); count += 1;
        }
        pos = end;
    }
    out.append("]}");
    if count == 0 { out.clear(); err.append("activity feed returned no entries"); return false; }
    return true;
}

fn read(cache: redis_cache::Client&, source: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var url: u8[>..] = [];
    if !configured_url(source, url) { err.append("activity source is not configured"); return false; }
    var key: u8[>..] = []; format(key, "activity:v2:", source, ":", hash_url(url[..]));
    var stale_key: u8[>..] = []; format(stale_key, "activity:v2:stale:", source, ":", hash_url(url[..]));
    if redis_cache::get(cache, key[..], out) && out.len > 0 { return true; }
    var fetched = false;
    if source == "github" && find(url[..], "github.com/trending") >= 0 {
        fetched = fetch_github_trending(url[..], source, out, err);
    } else if source == "hn" && find(url[..], "hn.algolia.com") >= 0 {
        fetched = fetch_hacker_news(url[..], source, out, err);
    } else {
        fetched = fetch(url[..], source, out, err);
    }
    if fetched {
        let _ = redis_cache::set(cache, key[..], out[..], CACHE_TTL_SECONDS);
        let _ = redis_cache::set(cache, stale_key[..], out[..], CACHE_TTL_SECONDS * 12);
        return true;
    }
    var stale: u8[>..] = [];
    if redis_cache::get(cache, stale_key[..], stale) && stale.len > 0 { out.append(stale[..]); return true; }
    return false;
}
