// Server-side ActivityBar feed proxy. External feeds are fetched once by the
// gateway and shared through Redis so desktop clients never scrape upstreams.
namespace activity_proxy;

import std;
import json;
import http.client;
import server.domain.json_codec;
import server.infrastructure.redis_cache;
import server.infrastructure.update_proxy;

const MAX_FEED_BYTES: i64 = 524288;
const MAX_ITEMS: i64 = 8;
const CACHE_TTL_SECONDS: i64 = 300;

fn github_repo(out: u8[>..]&) {
    out.clear();
    if env("KCHAT_ACTIVITY_GITHUB_REPO", out) && trim(out[..]).len > 0 { return; }
    out.clear(); out.append("kense-labs/kchat");
}

fn configured_url(source: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var key: u8[>..] = [];
    if source == "github" { key.append("KCHAT_ACTIVITY_GITHUB_URL"); }
    else if source == "x" { key.append("KCHAT_ACTIVITY_X_URL"); }
    else { return false; }
    if !env(key[..], out) || out.len == 0 {
        if source == "github" {
            out.append("https://github.com/kense-labs/kchat/commits/main.atom");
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
    var in_tag = false;
    var plain: u8[>..] = [];
    for b in src {
        if b == '<' { in_tag = true; continue; }
        if b == '>' { in_tag = false; plain.push(' '); continue; }
        if !in_tag { plain.push(b); }
    }
    var i: i64 = 0;
    while i < plain.len && out.len < cap {
        if starts_with(plain[i..], "&amp;") { out.push('&'); i += 5; }
        else if starts_with(plain[i..], "&quot;") { out.push('"'); i += 6; }
        else if starts_with(plain[i..], "&#39;") { out.push(39); i += 5; }
        else if starts_with(plain[i..], "&lt;") { out.push('<'); i += 4; }
        else if starts_with(plain[i..], "&gt;") { out.push('>'); i += 4; }
        else { out.push(plain[i]); i += 1; }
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

fn fetch(url: const u8[:], source: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var req = http::Request { .. };
    req.method.clear();
    req.method.append("GET");
    req.url.append(url);
    req.allow_private = false;
    req.follow_redirects = true;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 2500;
    req.timeout_ms = 4500;
    req.max_response_bytes = MAX_FEED_BYTES;
    req.headers.append("Accept: application/atom+xml,application/rss+xml,application/xml,text/xml;q=0.9,*/*;q=0.2\r\n");
    req.headers.append("User-Agent: KChat-ActivityProxy/1.0\r\n");
    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    if !http::request(req, resp, herr) || resp.status < 200 || resp.status >= 300 {
        if resp.status > 0 {
            format(err, "activity upstream HTTP status ", resp.status);
        } else if herr.len > 0 {
            err.append("activity upstream unavailable: "); err.append(herr[..]);
        } else {
            err.append("activity upstream unavailable");
        }
        return false;
    }
    let body = resp.body[..];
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

// GitHub rejects the generic HTTP/1.1 Atom request from some server egress
// paths. Its authenticated JSON API is more reliable and keeps the token on
// the server. The Atom reader above remains the fallback for custom feeds.
fn fetch_github_api(source: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var repo: u8[>..] = []; github_repo(repo);
    if repo.len == 0 || find(repo[..], "..") >= 0 || find(repo[..], "#") >= 0 {
        err.append("invalid GitHub activity repository"); return false;
    }
    var url: u8[>..] = [];
    format(url, "https://api.github.com/repos/", repo[..], "/commits?per_page=", MAX_ITEMS);
    var token: u8[>..] = [];
    if env("KCHAT_GITHUB_TOKEN", token) {
        let trimmed_token = trim(token);
        var token_copy: u8[>..] = []; token_copy.append(trimmed_token);
        token.clear(); token.append(token_copy[..]);
    }
    var raw: u8[>..] = [];
    if !update_proxy::http_get_gh(url[..], "application/vnd.github+json", token[..], MAX_FEED_BYTES, 6000, raw, err) {
        return false;
    }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, perr = json::parse(raw[..], nodes, decoded);
    if perr.len > 0 || !root { err.append("invalid GitHub activity JSON"); return false; }
    out.append("{\"source\":"); json::format_string(out, source); out.append(",\"items\":[");
    var count: i64 = 0;
    json::each(root) { item =>
        var title: u8[>..] = []; var summary: u8[>..] = [];
        var published: u8[>..] = []; var link: u8[>..] = []; var author: u8[>..] = [];
        let commit = json::member(item, "commit");
        if commit {
            json_codec::j_str_def(commit, "message", "", summary);
            let ca = json::member(commit, "author");
            if ca { json_codec::j_str_def(ca, "date", "", published); }
        }
        json_codec::j_str_def(item, "html_url", "", link);
        let gh_author = json::member(item, "author");
        if gh_author { json_codec::j_str_def(gh_author, "login", "", author); }
        if summary.len > 0 {
            let nl = find(summary[..], "\n");
            let title_end = if nl >= 0 { nl } else { summary.len };
            title.append(trim(summary[..title_end]));
            if title.len > 256 { title.resize(256); }
            if count > 0 { out.push(','); }
            out.push('{'); json::format_string(out, "title"); out.push(':'); json::format_string(out, title[..]);
            out.append(",\"summary\":"); json::format_string(out, summary[..]);
            out.append(",\"published\":"); json::format_string(out, published[..]);
            out.append(",\"url\":"); json::format_string(out, link[..]);
            out.append(",\"author\":"); json::format_string(out, author[..]); out.push('}');
            count += 1;
        }
    };
    out.append("]}");
    if count == 0 { out.clear(); err.append("GitHub activity returned no commits"); return false; }
    return true;
}

fn read(cache: redis_cache::Client&, source: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var url: u8[>..] = [];
    if !configured_url(source, url) { err.append("activity source is not configured"); return false; }
    var key: u8[>..] = []; format(key, "activity:", source, ":", hash_url(url[..]));
    var stale_key: u8[>..] = []; format(stale_key, "activity:stale:", source, ":", hash_url(url[..]));
    if redis_cache::get(cache, key[..], out) && out.len > 0 { return true; }
    var fetched = false;
    if source == "github" {
        fetched = fetch_github_api(source, out, err);
        if !fetched { fetched = fetch(url[..], source, out, err); }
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
