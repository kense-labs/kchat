// KChat Radar infrastructure adapter.
// Fetches bounded public RSS/Atom/Hacker News payloads and normalizes them into
// domain items. It never writes the database and rejects private or malformed URLs.
namespace radar_fetcher;

import std;
import json;
import http.client;
import kboot_ddd;
import server.domain.json_codec;
import server.domain.radar;

const MAX_RESPONSE_BYTES: i64 = 1048576;
const MAX_ITEMS: i64 = 50;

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
    var last_space = false;
    while i < plain.len && out.len < cap {
        if starts_with(plain[i..], "&amp;") { out.push('&'); i += 5; }
        else if starts_with(plain[i..], "&quot;") { out.push('"'); i += 6; }
        else if starts_with(plain[i..], "&#39;") { out.push(39); i += 5; }
        else if starts_with(plain[i..], "&lt;") { out.push('<'); i += 4; }
        else if starts_with(plain[i..], "&gt;") { out.push('>'); i += 4; }
        else if starts_with(plain[i..], "&nbsp;") { out.push(' '); i += 6; }
        else {
            let b = plain[i]; i += 1;
            if b == '\r' || b == '\n' || b == '\t' || b == ' ' {
                if !last_space && out.len > 0 { out.push(' '); }
                last_space = true;
            } else { out.push(b); last_space = false; }
        }
    }
    while out.len > 0 && out[out.len - 1] == ' ' { out.pop(); }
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
    if close >= 0 { clean_text(body[from..from + close], out, 1024); return out.len > 0; }
    return false;
}

fn http_get(url: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    if !radar::valid_http_url(url) { err.append("radar source URL is invalid"); return false; }
    var req = http::Request { .. };
    req.method.append("GET");
    req.url.append(url);
    req.allow_private = false;
    req.follow_redirects = true;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 3000;
    req.timeout_ms = 7000;
    req.max_response_bytes = MAX_RESPONSE_BYTES;
    req.headers.append("Accept: application/json,application/atom+xml,application/rss+xml,application/xml,text/xml;q=0.9,*/*;q=0.1\r\n");
    req.headers.append("User-Agent: KChat-Radar/1.0\r\n");
    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    if !http::request(req, resp, herr) || resp.status < 200 || resp.status >= 300 {
        if resp.status > 0 { format(err, "radar upstream HTTP status ", resp.status); }
        else if herr.len > 0 { err.append(herr[..]); }
        else { err.append("radar upstream unavailable"); }
        return false;
    }
    out.append(resp.body[..]);
    return out.len > 0;
}

fn parse_time(raw: const u8[:]) -> i64 {
    // RFC3339 parsing is intentionally small and deterministic. Unknown dates
    // remain zero and receive the freshest safe default in the domain scorer.
    let s = trim(raw);
    if s.len < 16 || s[4] != '-' || s[7] != '-' || (s[10] != 'T' && s[10] != ' ') || s[13] != ':' { return 0; }
    let year, yok = parse_int(s[0..4]);
    let month, mok = parse_int(s[5..7]);
    let day, dok = parse_int(s[8..10]);
    let hour, hok = parse_int(s[11..13]);
    let minute, minok = parse_int(s[14..16]);
    if !yok || !mok || !dok || !hok || !minok || year < 1970 || month < 1 || month > 12 || day < 1 || day > 31 || hour < 0 || hour > 23 || minute < 0 || minute > 59 { return 0; }
    var days: i64 = 0;
    var y = 1970;
    while y < year { days += if (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 { 366 } else { 365 }; y += 1; }
    let dim: i32[12] = [31,28,31,30,31,30,31,31,30,31,30,31];
    var m = 1;
    while m < month { days += dim[m - 1]; if m == 2 && ((year % 4 == 0 && year % 100 != 0) || year % 400 == 0) { days += 1; } m += 1; }
    days += day - 1;
    var seconds = days * 86400 + hour * 3600 + minute * 60;
    if s.len >= 19 && s[16] == ':' {
        let sec, sok = parse_int(s[17..19]);
        if sok { seconds += if sec > 59 { 59 } else if sec < 0 { 0 } else { sec }; }
    }
    return seconds * 1000;
}

fn parse_feed(source: const radar::Source&, body: const u8[:], now_ms: i64,
              out: radar::Item[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    let atom = find(body, "<entry") >= 0;
    let marker = if atom { "<entry" } else { "<item" };
    let close_tag = if atom { "</entry>" } else { "</item>" };
    var pos: i64 = 0;
    while pos < body.len && out.len < MAX_ITEMS {
        let rel = find(body[pos..], marker);
        if rel < 0 { break; }
        let start = pos + rel;
        let span = find(body[start..], close_tag);
        if span < 0 { break; }
        let end = start + span + close_tag.len;
        var title: u8[>..] = []; var summary: u8[>..] = []; var published: u8[>..] = []; var link: u8[>..] = []; var author: u8[>..] = [];
        let ok_title = tag_value(body[start..end], "title", title, 256);
        let _ = tag_value(body[start..end], "summary", summary, 1024);
        if summary.len == 0 { let _ = tag_value(body[start..end], "description", summary, 1024); }
        if !tag_value(body[start..end], "updated", published, 64) { let _ = tag_value(body[start..end], "pubDate", published, 64); }
        if !tag_value(body[start..end], "author", author, 128) { let _ = tag_value(body[start..end], "dc:creator", author, 128); }
        let _ = link_value(body[start..end], link);
        if ok_title {
            var canon: u8[>..] = [];
            let _ = radar::canonical_url(link[..], canon);
            var item = radar::Item { source_id: source.source_id[..], source_type: source.source_type, title: title[..], summary: summary[..], url: canon[..], author: author[..], published_time: parse_time(published[..]), .. };
            var key: u8[>..] = [];
            radar::make_item_key(source.source_id[..], canon[..], title[..], key);
            item.item_key.append(key[..]);
            item.score = radar::score_item(source.weight, now_ms, item.published_time, 0, 0);
            out.push(item);
        }
        pos = end;
    }
    if out.len == 0 { err.append("radar feed returned no items"); return false; }
    return true;
}

fn parse_hacker_news(source: const radar::Source&, body: const u8[:], now_ms: i64,
                     out: radar::Item[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, perr = json::parse(body, nodes, decoded);
    if perr.len > 0 || !root { err.append("invalid Hacker News JSON"); return false; }
    let hits = json::member(root, "hits");
    if !hits { err.append("missing Hacker News hits"); return false; }
    json::each(hits) { h =>
        if out.len < MAX_ITEMS {
            var title: u8[>..] = []; var url: u8[>..] = []; var author: u8[>..] = []; var created: u8[>..] = []; var oid: u8[>..] = [];
            json_codec::j_str_def(h, "title", "", title);
            json_codec::j_str_def(h, "url", "", url);
            json_codec::j_str_def(h, "author", "", author);
            json_codec::j_str_def(h, "created_at", "", created);
            json_codec::j_str_def(h, "objectID", "", oid);
            if url.len == 0 && oid.len > 0 { url.append("https://news.ycombinator.com/item?id="); url.append(oid[..]); }
            if title.len > 0 {
                var canon: u8[>..] = []; let _ = radar::canonical_url(url[..], canon);
                let popularity = json_codec::j_i64(h, "points", 0);
                var item = radar::Item { source_id: source.source_id[..], source_type: radar::SOURCE_HACKER_NEWS, title: title[..], url: canon[..], author: author[..], published_time: parse_time(created[..]), .. };
                var key: u8[>..] = [];
                radar::make_item_key(source.source_id[..], canon[..], title[..], key);
                item.item_key.append(key[..]);
                item.score = radar::score_item(source.weight, now_ms, item.published_time, popularity, 0);
                out.push(item);
            }
        }
    };
    if out.len == 0 { err.append("Hacker News returned no items"); return false; }
    return true;
}

fn fetch(source: const radar::Source&, now_ms: i64, out: radar::Item[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var body: u8[>..] = [];
    if !http_get(source.url[..], body, err) { return false; }
    if source.source_type == radar::SOURCE_HACKER_NEWS || find(source.url[..], "hn.algolia.com") >= 0 {
        return parse_hacker_news(source, body[..], now_ms, out, err);
    }
    return parse_feed(source, body[..], now_ms, out, err);
}
