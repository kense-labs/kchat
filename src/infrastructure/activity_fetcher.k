// Bounded Atom/RSS reader for the ActivityBar. It accepts only public HTTP(S)
// feeds and keeps all I/O in the async network worker.
namespace activity_fetcher;

import std;
import src.domain.activity;
import src.domain.link_preview;
import src.infrastructure.link_fetcher;

const MAX_FEED_BYTES: i64 = 524288;
const MAX_ITEMS: i64 = 8;

fn copy_clean(src: const u8[:], out: u8[>..]&, cap: i64) {
    out.clear();
    var plain: u8[>..] = [];
    var in_tag = false;
    for b in src {
        if b == '<' { in_tag = true; continue; }
        if b == '>' { in_tag = false; plain.push(' '); continue; }
        if !in_tag { plain.push(b); }
    }
    var decoded: u8[>..] = [];
    var i: i64 = 0;
    while i < plain.len {
        if starts_with(plain[i..], "&amp;") { decoded.push('&'); i += 5; }
        else if starts_with(plain[i..], "&quot;") { decoded.push('"'); i += 6; }
        else if starts_with(plain[i..], "&#39;") { decoded.push(39); i += 5; }
        else if starts_with(plain[i..], "&apos;") { decoded.push(39); i += 6; }
        else if starts_with(plain[i..], "&lt;") { decoded.push('<'); i += 4; }
        else if starts_with(plain[i..], "&gt;") { decoded.push('>'); i += 4; }
        else { decoded.push(plain[i]); i += 1; }
    }
    let t = trim(decoded[..]);
    var last_space = false;
    var n: i64 = 0;
    for b in t {
        if n >= cap { break; }
        if b == '\r' || b == '\n' || b == '\t' || b == ' ' {
            if !last_space && n > 0 { out.push(' '); n += 1; }
            last_space = true;
        } else {
            out.push(b); n += 1; last_space = false;
        }
    }
    while out.len > 0 && out[out.len - 1] == ' ' { out.pop(); }
}

fn tag_value(body: const u8[:], tag: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let open = str("<", tag);
    let start = find(body, open);
    if start < 0 { return false; }
    let gt = find(body[start..], ">");
    if gt < 0 { return false; }
    let body_start = start + gt + 1;
    let close = str("</", tag, ">");
    let end_rel = find(body[body_start..], close);
    if end_rel < 0 { return false; }
    copy_clean(body[body_start..body_start + end_rel], out, 1024);
    return out.len > 0;
}

fn link_value(body: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let pos = find(body, "<link");
    if pos < 0 { return false; }
    let end_rel = find(body[pos..], ">");
    if end_rel < 0 { return false; }
    let line = body[pos..pos + end_rel + 1];
    let href = find(line, "href=");
    if href >= 0 {
        let q = href + 6;
        if q < line.len && (line[q] == '"' || line[q] == 39) {
            let e = find(line[q+1..], line[q..q+1]);
            if e >= 0 { out.append(line[q+1..q+1+e]); return out.len > 0; }
        }
    }
    let gt = find(body[pos..], ">");
    if gt >= 0 {
        let body_start = pos + gt + 1;
        let end = find(body[body_start..], "</link>");
        if end >= 0 { copy_clean(body[body_start..body_start+end], out, 512); return out.len > 0; }
    }
    return false;
}

fn read_block(body: const u8[:], source: const u8[:], out: activity::Item&) -> bool {
    var title: u8[>..] = [];
    var summary: u8[>..] = [];
    var url: u8[>..] = [];
    var published: u8[>..] = [];
    var author: u8[>..] = [];
    if !tag_value(body, "title", title) { return false; }
    if !tag_value(body, "summary", summary) { let _ = tag_value(body, "description", summary); }
    if summary.len == 0 { let _ = tag_value(body, "content", summary); }
    if !tag_value(body, "updated", published) { let _ = tag_value(body, "published", published); }
    if !tag_value(body, "pubDate", published) { }
    let _ = tag_value(body, "name", author);
    if !link_value(body, url) { let _ = tag_value(body, "link", url); }
    out = activity::make_item(source, title[..], summary[..], url[..], published[..], author[..]);
    return out.title.len > 0;
}

fn fetch(url: const u8[:], source: const u8[:], out: activity::Item[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    if !link_preview::is_previewable_url(url) {
        err.append("Feed URL must be a public http(s) address");
        return false;
    }
    var body: u8[>..] = [];
    var final_url: u8[>..] = [];
    if !link_fetcher::safe_get(url, "application/atom+xml,application/rss+xml,application/xml,text/xml;q=0.9,*/*;q=0.2", MAX_FEED_BYTES, 4500, false, body, final_url) {
        err.append("Unable to load activity feed");
        return false;
    }
    let is_atom = find(body[..], "<entry") >= 0;
    let marker = if is_atom { "<entry" } else { "<item" };
    let close = if is_atom { "</entry>" } else { "</item>" };
    let max_items = activity::bounded_feed_limit(MAX_ITEMS);
    var pos: i64 = 0;
    while pos < body.len && out.len < max_items {
        let rel = find(body[pos..], marker);
        if rel < 0 { break; }
        let start = pos + rel;
        let end_rel = find(body[start..], close);
        if end_rel < 0 { break; }
        let end = start + end_rel + close.len;
        var item = activity::Item { .. };
        if read_block(body[start..end], source, item) { out.push(item); }
        pos = end;
    }
    if out.len == 0 {
        err.append("The feed returned no readable entries");
        return false;
    }
    return true;
}
