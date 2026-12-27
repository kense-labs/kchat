// Bounded Official Platform Feed Reader for KChat Subscriptions:
// 1. Official GitHub Trending HTML (https://github.com/trending?since=daily)
// 2. Official Hacker News Front Page JSON (https://hn.algolia.com/api/v1/search?tags=front_page)
// 3. Generic Atom/RSS feeds (custom X / blog feeds)
// Accepts only public HTTP(S) feeds and keeps all I/O in the async network worker.
namespace activity_fetcher;

import std;
import json;
import src.domain.activity;
import src.domain.json_codec;
import src.domain.link_preview;
import src.infrastructure.link_fetcher;

const MAX_FEED_BYTES: i64 = 1048576;
const MAX_ITEMS: i64 = 10;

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
        else if starts_with(plain[i..], "&#x27;") { decoded.push(39); i += 6; }
        else if starts_with(plain[i..], "&apos;") { decoded.push(39); i += 6; }
        else if starts_with(plain[i..], "&lt;") { decoded.push('<'); i += 4; }
        else if starts_with(plain[i..], "&gt;") { decoded.push('>'); i += 4; }
        else if starts_with(plain[i..], "&nbsp;") { decoded.push(' '); i += 6; }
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

fn copy_digits_commas(src: const u8[:], out: u8[>..]&) {
    out.clear();
    for b in src {
        if (b >= '0' && b <= '9') || b == ',' { out.push(b); }
    }
}

// ---- 1. Official GitHub Trending HTML Parser (<article class="Box-row">) ----

fn parse_github_trending_html(body: const u8[:], out: activity::Item[>..]&) -> bool {
    out.clear();
    let max_items = activity::bounded_feed_limit(MAX_ITEMS);
    var pos: i64 = 0;
    var rank: i32 = 0;
    while pos < body.len && out.len < max_items {
        let rel = find(body[pos..], "<article class=\"Box-row\"");
        if rel < 0 { break; }
        let start = pos + rel;
        let end_rel = find(body[start..], "</article>");
        if end_rel < 0 { break; }
        let art = body[start..start + end_rel];
        pos = start + end_rel + 10;

        // 1. Repository path from <h2> ... href="/owner/repo"
        let h2_pos = find(art, "<h2");
        if h2_pos < 0 { continue; }
        let h2_end = find(art[h2_pos..], "</h2>");
        if h2_end < 0 { continue; }
        let h2_seg = art[h2_pos..h2_pos + h2_end];
        let href_p = find(h2_seg, "href=\"/");
        if href_p < 0 { continue; }
        let path_start = href_p + 7;
        let path_end = find(h2_seg[path_start..], "\"");
        if path_end <= 0 { continue; }
        let repo_raw = trim(h2_seg[path_start..path_start + path_end]);
        let slash = find(repo_raw, "/");
        if slash <= 0 || slash + 1 >= repo_raw.len { continue; }
        let owner = repo_raw[..slash];

        var url: u8[>..] = [];
        url.append("https://github.com/");
        url.append(repo_raw);

        // 2. Description from <p class="col-9 ..."> ... </p>
        var desc: u8[>..] = [];
        let p_pos = find(art, "<p class=\"col-9");
        if p_pos >= 0 {
            let p_gt = find(art[p_pos..], ">");
            if p_gt >= 0 {
                let d_start = p_pos + p_gt + 1;
                let d_end = find(art[d_start..], "</p>");
                if d_end > 0 { copy_clean(art[d_start..d_start + d_end], desc, 480); }
            }
        }

        // 3. Programming language from itemprop="programmingLanguage">...</span>
        var lang: u8[>..] = [];
        let l_pos = find(art, "itemprop=\"programmingLanguage\"");
        if l_pos >= 0 {
            let l_gt = find(art[l_pos..], ">");
            if l_gt >= 0 {
                let ls = l_pos + l_gt + 1;
                let le = find(art[ls..], "</span>");
                if le > 0 { copy_clean(art[ls..ls + le], lang, 32); }
            }
        }

        // 4. Total stars from /stargazers"...>...</a>
        var stars: u8[>..] = [];
        let st_pos = find(art, "/stargazers\"");
        if st_pos >= 0 {
            let st_gt = find(art[st_pos..], ">");
            if st_gt >= 0 {
                let ss = st_pos + st_gt + 1;
                let se = find(art[ss..], "</a>");
                if se > 0 {
                    var st_clean: u8[>..] = [];
                    copy_clean(art[ss..ss + se], st_clean, 32);
                    copy_digits_commas(st_clean[..], stars);
                }
            }
        }

        // 5. Stars today / this week ("1,276 stars today")
        var delta: u8[>..] = [];
        var td_pos = find(art, "stars today");
        if td_pos < 0 { td_pos = find(art, "stars this week"); }
        if td_pos < 0 { td_pos = find(art, "stars this month"); }
        if td_pos > 0 {
            let look_start = if td_pos > 28 { td_pos - 28 } else { 0 };
            var sub_clean: u8[>..] = [];
            copy_clean(art[look_start..td_pos], sub_clean, 28);
            copy_digits_commas(sub_clean[..], delta);
        }

        rank += 1;
        out.push(activity::make_item(
            "GitHub",
            repo_raw,
            desc[..],
            url[..],
            "today",
            owner,
            lang[..],
            stars[..],
            delta[..],
            rank
        ));
    }
    return out.len > 0;
}

fn fetch_github_trending(url: const u8[:], out: activity::Item[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    let target = if url.len > 0 && find(url, "github.com/trending") >= 0 { url } else { activity::DEFAULT_GITHUB_TRENDING_URL };
    if !link_preview::is_previewable_url(target) {
        err.append("Feed URL must be a public http(s) address");
        return false;
    }
    var body: u8[>..] = [];
    var final_url: u8[>..] = [];
    if !link_fetcher::safe_get(target, "text/html,application/xhtml+xml;q=0.9,*/*;q=0.1", MAX_FEED_BYTES, 8000, false, body, final_url) {
        err.append("Unable to load GitHub Trending");
        return false;
    }
    if !parse_github_trending_html(body[..], out) {
        err.append("GitHub Trending returned no repositories");
        return false;
    }
    return true;
}

// ---- 2. Official Hacker News Front Page JSON Parser (Algolia HN API) ----

fn parse_hacker_news_json(body: const u8[:], out: activity::Item[>..]&) -> bool {
    out.clear();
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, perr = json::parse(body, nodes, decoded);
    if perr.len > 0 || !root { return false; }
    let hits = json::member(root, "hits");
    if !hits { return false; }
    let max_items = activity::bounded_feed_limit(MAX_ITEMS);
    var rank: i32 = 0;
    json::each(hits) { h =>
        if out.len < max_items {
            var title: u8[>..] = []; json_codec::j_str_def(h, "title", "", title);
            if title.len > 0 {
                var url: u8[>..] = []; json_codec::j_str_def(h, "url", "", url);
                var oid: u8[>..] = []; json_codec::j_str_def(h, "objectID", "", oid);
                if url.len == 0 && oid.len > 0 {
                    url.append("https://news.ycombinator.com/item?id=");
                    url.append(oid[..]);
                }
                var author: u8[>..] = []; json_codec::j_str_def(h, "author", "", author);
                var created: u8[>..] = []; json_codec::j_str_def(h, "created_at", "", created);
                let pts = json_codec::j_i64(h, "points", 0);
                let cmts = json_codec::j_i64(h, "num_comments", 0);
                var pts_s: u8[>..] = []; if pts > 0 { format(pts_s, pts); }
                var cmts_s: u8[>..] = []; if cmts >= 0 { format(cmts_s, cmts); }
                var dom: u8[>..] = [];
                activity::extract_source_label(url[..], activity::SRC_HN, dom);
                var sum: u8[>..] = [];
                if dom.len > 0 {
                    sum.append(dom[..]);
                    if author.len > 0 { sum.append(" · by "); sum.append(author[..]); }
                }
                rank += 1;
                out.push(activity::make_item(
                    "HackerNews",
                    title[..],
                    sum[..],
                    url[..],
                    created[..],
                    author[..],
                    "",
                    pts_s[..],
                    cmts_s[..],
                    rank
                ));
            }
        }
    };
    return out.len > 0;
}

fn fetch_hacker_news(url: const u8[:], out: activity::Item[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    let target = if url.len > 0 { url } else { activity::DEFAULT_HN_FEED_URL };
    if !link_preview::is_previewable_url(target) {
        err.append("Feed URL must be a public http(s) address");
        return false;
    }
    var body: u8[>..] = [];
    var final_url: u8[>..] = [];
    if !link_fetcher::safe_get(target, "application/json,*/*;q=0.1", MAX_FEED_BYTES, 6000, false, body, final_url) {
        err.append("Unable to load Hacker News");
        return false;
    }
    if !parse_hacker_news_json(body[..], out) {
        err.append("Hacker News returned no stories");
        return false;
    }
    return true;
}

// ---- 3. Generic Atom / RSS Reader (Custom X / Blog Feeds) ----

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

fn read_art(body: const u8[:], source: const u8[:], out: activity::Item&) -> bool {
    var title: u8[>..] = [];
    var summary: u8[>..] = [];
    var url: u8[>..] = [];
    var published: u8[>..] = [];
    var author: u8[>..] = [];
    if !tag_value(body, "title", title) { return false; }
    if !tag_value(body, "summary", summary) { let _ = tag_value(body, "description", summary); }
    if summary.len == 0 { let _ = tag_value(body, "content", summary); }
    if !tag_value(body, "updated", published) { let _ = tag_value(body, "published", published); }
    if published.len == 0 { let _ = tag_value(body, "pubDate", published); }
    let _ = tag_value(body, "name", author);
    if !link_value(body, url) { let _ = tag_value(body, "link", url); }
    out = activity::make_item(source, title[..], summary[..], url[..], published[..], author[..]);
    return out.title.len > 0;
}

fn fetch(url: const u8[:], source: const u8[:], out: activity::Item[>..]&, err: u8[>..]&) -> bool {
    let sk = activity::source_kind(source);
    if sk == activity::SRC_GITHUB && (url.len == 0 || find(url, "github.com/trending") >= 0) {
        return fetch_github_trending(url, out, err);
    }
    if sk == activity::SRC_HN && (url.len == 0 || find(url, "hn.algolia.com") >= 0) {
        return fetch_hacker_news(url, out, err);
    }
    out.clear(); err.clear();
    if !link_preview::is_previewable_url(url) {
        err.append("Feed URL must be a public http(s) address");
        return false;
    }
    var body: u8[>..] = [];
    var final_url: u8[>..] = [];
    if !link_fetcher::safe_get(url, "application/atom+xml,application/rss+xml,application/xml,text/xml;q=0.9,*/*;q=0.2", MAX_FEED_BYTES, 6000, false, body, final_url) {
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
        if read_art(body[start..end], source, item) { out.push(item); }
        pos = end;
    }
    if out.len == 0 {
        err.append("The feed returned no readable entries");
        return false;
    }
    return true;
}
