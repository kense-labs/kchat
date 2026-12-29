// KChat Horizon Radar infrastructure adapter.
// Fetches bounded public GitHub Trending / Hacker News / RSS / Atom / Reddit / X
// payloads and normalizes them into scored domain items. Rejects private URLs.
namespace radar_fetcher;

import std;
import json;
import http.client;
import kxtract;
import kboot_ddd;
import server.domain.json_codec;
import server.domain.radar;

const MAX_RESPONSE_BYTES: i64 = 1048576;
const MAX_ARTICLE_BYTES: i64 = 524288;
const MAX_ITEMS: i64 = 40;
const MAX_KXTRACT_ENRICH_PER_SOURCE: i64 = 8;
const EXCERPT_MAX_BYTES: i64 = 280;

fn copy_digits_commas(src: const u8[:], out: u8[>..]&) {
    out.clear();
    for b in src {
        if (b >= '0' && b <= '9') || b == ',' { out.push(b); }
    }
}

fn parse_digits_i64(src: const u8[:]) -> i64 {
    var acc: i64 = 0;
    for b in src {
        if b >= '0' && b <= '9' {
            if acc < 1000000000 { acc = acc * 10 + (b - '0'); }
        }
    }
    return acc;
}

fn decode_html_entities(src: const u8[:], out: u8[>..]&) {
    out.clear();
    var i: i64 = 0;
    while i < src.len {
        if src[i] == '&' {
            let rem = src[i..];
            if starts_with(rem, "&amp;") { out.push('&'); i += 5; continue; }
            if starts_with(rem, "&quot;") { out.push('"'); i += 6; continue; }
            if starts_with(rem, "&#39;") || starts_with(rem, "&apos;") { out.push(39); i += 5; continue; }
            if starts_with(rem, "&#x27;") || starts_with(rem, "&#X27;") { out.push(39); i += 6; continue; }
            if starts_with(rem, "&#34;") { out.push('"'); i += 5; continue; }
            if starts_with(rem, "&lt;") { out.push('<'); i += 4; continue; }
            if starts_with(rem, "&gt;") { out.push('>'); i += 4; continue; }
            if starts_with(rem, "&nbsp;") || starts_with(rem, "&#160;") { out.push(' '); i += 6; continue; }
            if starts_with(rem, "&mdash;") { out.append("—"); i += 7; continue; }
            if starts_with(rem, "&ndash;") { out.append("–"); i += 7; continue; }
            if starts_with(rem, "&hellip;") { out.append("..."); i += 8; continue; }
            if starts_with(rem, "&lsquo;") || starts_with(rem, "&rsquo;") { out.push(39); i += 7; continue; }
            if starts_with(rem, "&ldquo;") || starts_with(rem, "&rdquo;") { out.push('"'); i += 7; continue; }
        }
        out.push(src[i]);
        i += 1;
    }
}

fn clean_text(src: const u8[:], out: u8[>..]&, cap: i64) {
    out.clear();
    if cap <= 0 { return; }
    var work = trim(src);
    if starts_with(work, "<![CDATA[") {
        work = work[9..];
        let cend = rfind(work, "]]>");
        if cend >= 0 { work = work[..cend]; }
    }
    // Decode XML/HTML entities BEFORE stripping tags so escaped RSS HTML (`&lt;p&gt;&lt;a ...&gt;`) never leaks.
    var dec1: u8[>..] = [];
    decode_html_entities(work, dec1);
    var dec2: u8[>..] = [];
    if find(dec1[..], "&lt;") >= 0 || find(dec1[..], "&gt;") >= 0 || find(dec1[..], "&amp;") >= 0 {
        decode_html_entities(dec1[..], dec2);
    }
    let decoded = if dec2.len > 0 { dec2[..] } else { dec1[..] };

    var in_tag = false;
    var plain: u8[>..] = [];
    for b in decoded {
        if b == '<' { in_tag = true; continue; }
        if b == '>' { in_tag = false; plain.push(' '); continue; }
        if !in_tag { plain.push(b); }
    }
    var compact: u8[>..] = [];
    var last_space = false;
    for b in plain {
        if b == '\r' || b == '\n' || b == '\t' || b == ' ' {
            if !last_space && compact.len > 0 { compact.push(' '); }
            last_space = true;
        } else {
            compact.push(b);
            last_space = false;
        }
    }
    while compact.len > 0 && compact[compact.len - 1] == ' ' { compact.pop(); }
    let take = radar::utf8_prefix_len(compact[..], cap);
    if take > 0 { out.append(compact[..take]); }
    while out.len > 0 && out[out.len - 1] == ' ' { out.pop(); }
}

fn tag_value(body: const u8[:], tag: const u8[:], out: u8[>..]&, cap: i64) -> bool {
    out.clear();
    let open = str("<", tag);
    var pos: i64 = 0;
    while pos < body.len {
        let rel = find(body[pos..], open[..]);
        if rel < 0 { return false; }
        let start = pos + rel;
        let after = start + open.len;
        if after < body.len && body[after] != '>' && body[after] != ' ' && body[after] != '\t' && body[after] != '\r' && body[after] != '\n' {
            pos = after;
            continue;
        }
        let gt = find(body[start..], ">");
        if gt < 0 { return false; }
        let from = start + gt + 1;
        let end = find(body[from..], str("</", tag, ">"));
        if end < 0 { return false; }
        clean_text(body[from..from + end], out, cap);
        return out.len > 0;
    }
    return false;
}

fn link_value(body: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var pos: i64 = 0;
    while pos < body.len {
        let rel = find(body[pos..], "<link");
        if rel < 0 { return false; }
        let start = pos + rel;
        let end = find(body[start..], ">");
        if end < 0 { return false; }
        let line = body[start..start + end + 1];
        let hp = find(line, "href=");
        if hp >= 0 {
            let q = hp + 5;
            if q < line.len && (line[q] == '"' || line[q] == 39) {
                let close = find(line[q + 1..], line[q..q + 1]);
                if close > 0 {
                    let href = line[q + 1..q + 1 + close];
                    if starts_with(href, "http://") || starts_with(href, "https://") {
                        out.append(href);
                        return true;
                    }
                }
            }
        }
        let from = start + end + 1;
        let close = find(body[from..], "</link>");
        if close > 0 {
            clean_text(body[from..from + close], out, 1024);
            if starts_with(out[..], "http://") || starts_with(out[..], "https://") { return true; }
            out.clear();
        }
        pos = start + end + 1;
    }
    return false;
}

fn http_get(url: const u8[:], accept: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    if !radar::valid_http_url(url) { err.append("radar source URL is invalid"); return false; }
    var req = http::Request { .. };
    req.method.clear();
    req.method.append("GET");
    req.url.append(url);
    req.allow_private = false;
    req.follow_redirects = true;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 3000;
    req.timeout_ms = 8000;
    req.max_response_bytes = MAX_RESPONSE_BYTES;
    req.headers.append("Accept: "); req.headers.append(accept); req.headers.append("\r\n");
    req.headers.append("User-Agent: Mozilla/5.0 (compatible; KChat-HorizonRadar/2.0)\r\n");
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

fn http_get_article(url: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    if !radar::is_extractable_article_url(url) { err.append("article URL not extractable"); return false; }
    var req = http::Request { .. };
    req.method.clear();
    req.method.append("GET");
    req.url.append(url);
    req.allow_private = false;
    req.follow_redirects = true;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 2000;
    req.timeout_ms = 3500;
    req.max_response_bytes = MAX_ARTICLE_BYTES;
    req.headers.append("Accept: text/html,application/xhtml+xml;q=0.9,*/*;q=0.1\r\n");
    req.headers.append("User-Agent: Mozilla/5.0 (compatible; KChat-Radar/2.0)\r\n");
    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    if !http::request(req, resp, herr) || resp.status < 200 || resp.status >= 300 {
        if herr.len > 0 { err.append(herr[..]); }
        return false;
    }
    if resp.body.len == 0 { return false; }
    out.append(resp.body[..]);
    return true;
}

fn format_excerpt_line(raw: const u8[:], title: const u8[:], out: u8[>..]&, cap: i64) -> bool {
    out.clear();
    var cleaned: u8[>..] = [];
    clean_text(raw, cleaned, cap + 160);
    var body = trim(cleaned[..]);
    let t = trim(title);
    if t.len > 0 && starts_with(body, t) && body.len > t.len {
        body = trim(body[t.len..]);
        while body.len > 0 && (body[0] == ':' || body[0] == '-' || body[0] == '|' || body[0] == ' ') {
            body = body[1..];
        }
        body = trim(body);
    }
    if body.len < 20 { return false; }
    let take = radar::utf8_prefix_len(body, cap);
    if take < 20 { return false; }
    // Prefer ending cleanly at a word/sentence boundary when truncated.
    var cut = take;
    if take < body.len {
        var back = take;
        while back > 40 && body[back - 1] != ' ' && body[back - 1] != '.' && body[back - 1] != '!' && body[back - 1] != '?' {
            back -= 1;
        }
        if back > 40 { cut = back; }
        while cut > 0 && body[cut - 1] == ' ' { cut -= 1; }
    }
    out.append(body[..cut]);
    if cut < body.len && out.len + 3 <= cap + 4 { out.append("..."); }
    return out.len >= 20;
}

// Extracts clean article excerpt and optional author from raw HTML using Pure-K `kxtract`.
fn extract_excerpt_with(kx: kxtract::Extractor&, html: const u8[:], url: const u8[:], title: const u8[:],
                        out_summary: u8[>..]&, out_author: u8[>..]&) -> bool {
    out_summary.clear();
    out_author.clear();
    if html.len == 0 { return false; }
    var res = kxtract::ExtractionResult { .. };
    if kxtract::extract_with(kx, html, kxtract::options_text(url), res) && res.ok {
        if res.authors.len > 0 {
            let auth = kxtract::pool_get(res.pool[..], res.authors[0]);
            if auth.len > 0 { clean_text(auth, out_author, 128); }
        }
        if res.has_body_text && format_excerpt_line(res.body_text[..], title, out_summary, EXCERPT_MAX_BYTES) {
            return true;
        }
    }
    // Fallback to rich metadata mode (`description` / og:description) for forum/landing pages.
    var rich_res = kxtract::ExtractionResult { .. };
    if kxtract::extract_with(kx, html, kxtract::options_all(url), rich_res) && rich_res.ok {
        if out_author.len == 0 && rich_res.author_str.len > 0 {
            clean_text(rich_res.author_str[..], out_author, 128);
        }
        if rich_res.description.len > 0 && format_excerpt_line(rich_res.description[..], title, out_summary, EXCERPT_MAX_BYTES) {
            return true;
        }
        if rich_res.has_body_text && format_excerpt_line(rich_res.body_text[..], title, out_summary, EXCERPT_MAX_BYTES) {
            return true;
        }
    }
    return false;
}

fn extract_excerpt_with_kxtract(html: const u8[:], url: const u8[:], title: const u8[:],
                                out_summary: u8[>..]&, out_author: u8[>..]&) -> bool {
    var kx = kxtract::Extractor { .. };
    return extract_excerpt_with(kx, html, url, title, out_summary, out_author);
}

fn enrich_items_with_kxtract(source: const radar::Source&, now_ms: i64, items: radar::Item[>..]&, max_fetches: i64) {
    let budget = radar::clamp_kxtract_budget(max_fetches);
    var fetched: i64 = 0;
    var kx = kxtract::Extractor { .. };
    var html: u8[>..] = [];
    var ferr: u8[>..] = [];
    var excerpt: u8[>..] = [];
    var author: u8[>..] = [];
    for i in items.len {
        let cur_sum = items[i].summary[..];
        let cur_title = items[i].title[..];
        if !radar::is_boilerplate_summary(cur_sum, cur_title) { continue; }
        let is_raw_boilerplate = cur_sum.len == 0 || radar::eq_ascii_ci(trim(cur_sum), "comments") ||
            find(cur_sum, "<p>") >= 0 || find(cur_sum, "<a ") >= 0;
        var enriched = false;
        if fetched < budget && radar::is_extractable_article_url(items[i].url[..]) {
            fetched += 1;
            if http_get_article(items[i].url[..], html, ferr) &&
               extract_excerpt_with(kx, html[..], items[i].url[..], cur_title, excerpt, author) {
                items[i].summary.clear();
                let sn = radar::utf8_prefix_len(excerpt[..], 1024);
                if sn > 0 { items[i].summary.append(excerpt[..sn]); }
                if items[i].author.len == 0 && author.len > 0 {
                    let an = radar::utf8_prefix_len(author[..], 128);
                    if an > 0 { items[i].author.append(author[..an]); }
                }
                let next_prof = radar::classify_profile(items[i].source_type, source.profile[..], cur_title, items[i].summary[..], items[i].url[..]);
                items[i].profile.clear();
                items[i].profile.append(next_prof);
                let enriched_score = radar::score_horizon_item(source.weight, now_ms, items[i].published_time, 0, 0, cur_title, items[i].summary[..]);
                if enriched_score > items[i].score { items[i].score = enriched_score; }
                enriched = true;
            }
        }
        if !enriched && is_raw_boilerplate {
            items[i].summary.clear();
        }
    }
}

fn date_to_ms(year: i64, month: i64, day: i64, hour: i64, minute: i64, sec: i64) -> i64 {
    if year < 1970 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31 ||
       hour < 0 || hour > 23 || minute < 0 || minute > 59 { return 0; }
    var days: i64 = 0;
    var y = 1970;
    while y < year { days += if (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 { 366 } else { 365 }; y += 1; }
    let dim: i32[12] = [31,28,31,30,31,30,31,31,30,31,30,31];
    var m = 1;
    while m < month { days += dim[m - 1]; if m == 2 && ((year % 4 == 0 && year % 100 != 0) || year % 400 == 0) { days += 1; } m += 1; }
    days += day - 1;
    let clamped_sec = if sec > 59 { 59 } else if sec < 0 { 0 } else { sec };
    return (days * 86400 + hour * 3600 + minute * 60 + clamped_sec) * 1000;
}

fn parse_month_en(m: const u8[:]) -> i64 {
    if m == "Jan" { return 1; }
    if m == "Feb" { return 2; }
    if m == "Mar" { return 3; }
    if m == "Apr" { return 4; }
    if m == "May" { return 5; }
    if m == "Jun" { return 6; }
    if m == "Jul" { return 7; }
    if m == "Aug" { return 8; }
    if m == "Sep" { return 9; }
    if m == "Oct" { return 10; }
    if m == "Nov" { return 11; }
    if m == "Dec" { return 12; }
    return 0;
}

fn parse_rfc822_time(raw: const u8[:]) -> i64 {
    // e.g. "Mon, 28 Dec 2026 12:34:56 GMT" or "28 Dec 2026 12:34:56 +0000"
    var s = trim(raw);
    let comma = find(s, ",");
    if comma >= 0 && comma + 1 < s.len { s = trim(s[comma + 1..]); }
    let sp1 = find(s, " ");
    if sp1 <= 0 { return 0; }
    let day, dok = parse_int(s[..sp1]);
    let rest1 = trim(s[sp1 + 1..]);
    let sp2 = find(rest1, " ");
    if !dok || sp2 != 3 { return 0; }
    let month = parse_month_en(rest1[..3]);
    let rest2 = trim(rest1[sp2 + 1..]);
    let sp3 = find(rest2, " ");
    if month <= 0 || sp3 != 4 { return 0; }
    let year, yok = parse_int(rest2[..4]);
    let rest3 = trim(rest2[sp3 + 1..]);
    if !yok || rest3.len < 5 || rest3[2] != ':' { return 0; }
    let hour, hok = parse_int(rest3[0..2]);
    let minute, mok = parse_int(rest3[3..5]);
    if !hok || !mok { return 0; }
    var sec: i64 = 0;
    if rest3.len >= 8 && rest3[5] == ':' {
        let sv, sok = parse_int(rest3[6..8]);
        if sok { sec = sv; }
    }
    return date_to_ms(year, month, day, hour, minute, sec);
}

fn parse_time(raw: const u8[:]) -> i64 {
    let s = trim(raw);
    if s.len >= 16 && s[4] == '-' && s[7] == '-' && (s[10] == 'T' || s[10] == ' ') && s[13] == ':' {
        let year, yok = parse_int(s[0..4]);
        let month, mok = parse_int(s[5..7]);
        let day, dok = parse_int(s[8..10]);
        let hour, hok = parse_int(s[11..13]);
        let minute, minok = parse_int(s[14..16]);
        if yok && mok && dok && hok && minok {
            var sec: i64 = 0;
            if s.len >= 19 && s[16] == ':' {
                let sv, sok = parse_int(s[17..19]);
                if sok { sec = sv; }
            }
            return date_to_ms(year, month, day, hour, minute, sec);
        }
    }
    return parse_rfc822_time(s);
}

fn extract_host(url: const u8[:], out: u8[>..]&) {
    out.clear();
    let scheme = find(url, "://");
    if scheme < 0 { return; }
    var rest = url[scheme + 3..];
    let slash = find(rest, "/");
    if slash >= 0 { rest = rest[..slash]; }
    if starts_with(rest, "www.") { rest = rest[4..]; }
    out.append(rest);
}

fn parse_github_trending(source: const radar::Source&, body: const u8[:], now_ms: i64,
                         out: radar::Item[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var pos: i64 = 0;
    var rank: i32 = 0;
    while pos < body.len && out.len < MAX_ITEMS {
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
                if de > 0 { clean_text(art[ds..ds + de], desc, 900); }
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
        if tp < 0 { tp = find(art, "stars this month"); }
        if tp > 0 {
            var ls = if tp > 40 { tp - 40 } else { 0 };
            let gt_rel = rfind(art[ls..tp], ">");
            if gt_rel >= 0 { ls = ls + gt_rel + 1; }
            var tmp: u8[>..] = []; clean_text(art[ls..tp], tmp, 32); copy_digits_commas(tmp[..], delta);
        }

        rank += 1;
        var link: u8[>..] = []; link.append("https://github.com/"); link.append(repo);
        var canon: u8[>..] = [];
        let _ = radar::canonical_url(link[..], canon);
        let prof = radar::classify_profile(radar::SOURCE_GITHUB, source.profile[..], repo, desc[..], canon[..]);
        let stars_n = parse_digits_i64(stars[..]);
        let delta_n = parse_digits_i64(delta[..]);
        let pop = stars_n / 20 + delta_n * 6;
        var item = radar::Item {
            source_id: source.source_id[..],
            source_type: radar::SOURCE_GITHUB,
            source_name: source.name[..],
            profile: prof,
            title: repo,
            summary: desc[..],
            url: canon[..],
            author: owner,
            lang: lang[..],
            metric_primary: stars[..],
            metric_delta: delta[..],
            rank: rank,
            published_time: now_ms,
            ..
        };
        var key: u8[>..] = [];
        radar::make_item_key(source.source_id[..], canon[..], repo, key);
        item.item_key.append(key[..]);
        item.score = radar::score_horizon_item(source.weight, now_ms, now_ms, pop, 0, repo, desc[..]);
        out.push(item);
    }
    if out.len == 0 { err.append("GitHub Trending returned no repositories"); return false; }
    return true;
}

fn parse_feed(source: const radar::Source&, body: const u8[:], now_ms: i64,
              out: radar::Item[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    let atom = find(body, "<entry") >= 0;
    let marker = if atom { "<entry" } else { "<item" };
    let close_tag = if atom { "</entry>" } else { "</item>" };
    var pos: i64 = 0;
    var rank: i32 = 0;
    while pos < body.len && out.len < MAX_ITEMS {
        let rel = find(body[pos..], marker);
        if rel < 0 { break; }
        let start = pos + rel;
        let span = find(body[start..], close_tag);
        if span < 0 { break; }
        let end = start + span + close_tag.len;
        let seg = body[start..end];
        var title: u8[>..] = []; var summary: u8[>..] = []; var published: u8[>..] = []; var link: u8[>..] = []; var author: u8[>..] = [];
        let ok_title = tag_value(seg, "title", title, 256);
        let _ = tag_value(seg, "summary", summary, 1024);
        if summary.len == 0 { let _ = tag_value(seg, "description", summary, 1024); }
        if summary.len == 0 { let _ = tag_value(seg, "content:encoded", summary, 1024); }
        if summary.len == 0 { let _ = tag_value(seg, "content", summary, 1024); }
        if !tag_value(seg, "published", published, 64) {
            if !tag_value(seg, "updated", published, 64) {
                if !tag_value(seg, "pubDate", published, 64) {
                    let _ = tag_value(seg, "dc:date", published, 64);
                }
            }
        }
        if !tag_value(seg, "name", author, 128) {
            if !tag_value(seg, "author", author, 128) {
                let _ = tag_value(seg, "dc:creator", author, 128);
            }
        }
        let _ = link_value(seg, link);
        if ok_title {
            rank += 1;
            var canon: u8[>..] = [];
            let _ = radar::canonical_url(link[..], canon);
            if radar::is_boilerplate_summary(summary[..], title[..]) {
                if source.source_type == radar::SOURCE_HACKER_NEWS {
                    extract_host(canon[..], summary);
                } else {
                    summary.clear();
                }
            }
            let prof = radar::classify_profile(source.source_type, source.profile[..], title[..], summary[..], canon[..]);
            let pub_ms = parse_time(published[..]);
            var item = radar::Item {
                source_id: source.source_id[..],
                source_type: source.source_type,
                source_name: source.name[..],
                profile: prof,
                title: title[..],
                summary: summary[..],
                url: canon[..],
                author: author[..],
                rank: rank,
                published_time: pub_ms,
                ..
            };
            var key: u8[>..] = [];
            radar::make_item_key(source.source_id[..], canon[..], title[..], key);
            item.item_key.append(key[..]);
            item.score = radar::score_horizon_item(source.weight, now_ms, item.published_time, 0, 0, title[..], summary[..]);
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
    var rank: i32 = 0;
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
                rank += 1;
                var canon: u8[>..] = []; let _ = radar::canonical_url(url[..], canon);
                let popularity = json_codec::j_i64(h, "points", 0);
                let comments = json_codec::j_i64(h, "num_comments", 0);
                var pts_s: u8[>..] = []; if popularity > 0 { format(pts_s, popularity); }
                var cmt_s: u8[>..] = []; if comments >= 0 { format(cmt_s, comments); }
                var dom: u8[>..] = []; extract_host(canon[..], dom);
                var summary: u8[>..] = [];
                if dom.len > 0 { summary.append(dom[..]); }
                if author.len > 0 {
                    if summary.len > 0 { summary.append(" · "); }
                    summary.append("by "); summary.append(author[..]);
                }
                let prof = radar::classify_profile(radar::SOURCE_HACKER_NEWS, source.profile[..], title[..], summary[..], canon[..]);
                var item = radar::Item {
                    source_id: source.source_id[..],
                    source_type: radar::SOURCE_HACKER_NEWS,
                    source_name: source.name[..],
                    profile: prof,
                    title: title[..],
                    summary: summary[..],
                    url: canon[..],
                    author: author[..],
                    metric_primary: pts_s[..],
                    metric_delta: cmt_s[..],
                    rank: rank,
                    published_time: parse_time(created[..]),
                    ..
                };
                var key: u8[>..] = [];
                radar::make_item_key(source.source_id[..], canon[..], title[..], key);
                item.item_key.append(key[..]);
                let signal_pop = popularity * 4 + comments * 2;
                item.score = radar::score_horizon_item(source.weight, now_ms, item.published_time, signal_pop, 0, title[..], summary[..]);
                out.push(item);
            }
        }
    };
    if out.len == 0 { err.append("Hacker News returned no items"); return false; }
    return true;
}

fn parse_reddit_json(source: const radar::Source&, body: const u8[:], now_ms: i64,
                     out: radar::Item[>..]&, err: u8[>..]&) -> bool {
    out.clear(); err.clear();
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, perr = json::parse(body, nodes, decoded);
    if perr.len > 0 || !root { err.append("invalid Reddit JSON"); return false; }
    let data = json::member(root, "data");
    let children = if data { json::member(data, "children") } else { root };
    if !children { err.append("missing Reddit children"); return false; }
    var rank: i32 = 0;
    json::each(children) { ch =>
        if out.len < MAX_ITEMS {
            let d = json::member(ch, "data");
            if d {
                var title: u8[>..] = []; var url: u8[>..] = []; var author: u8[>..] = []; var self_txt: u8[>..] = []; var perm: u8[>..] = [];
                json_codec::j_str_def(d, "title", "", title);
                json_codec::j_str_def(d, "url", "", url);
                json_codec::j_str_def(d, "permalink", "", perm);
                json_codec::j_str_def(d, "author", "", author);
                json_codec::j_str_def(d, "selftext", "", self_txt);
                if url.len == 0 && perm.len > 0 { url.append("https://www.reddit.com"); url.append(perm[..]); }
                if title.len > 0 {
                    rank += 1;
                    var canon: u8[>..] = []; let _ = radar::canonical_url(url[..], canon);
                    let ups = json_codec::j_i64(d, "ups", 0);
                    let cmts = json_codec::j_i64(d, "num_comments", 0);
                    let created_utc = json_codec::j_i64(d, "created_utc", 0);
                    var sum: u8[>..] = [];
                    if self_txt.len > 0 { clean_text(self_txt[..], sum, 512); }
                    var ups_s: u8[>..] = []; if ups > 0 { format(ups_s, ups); }
                    var cmt_s: u8[>..] = []; if cmts >= 0 { format(cmt_s, cmts); }
                    let prof = radar::classify_profile(radar::SOURCE_REDDIT, source.profile[..], title[..], sum[..], canon[..]);
                    var item = radar::Item {
                        source_id: source.source_id[..],
                        source_type: radar::SOURCE_REDDIT,
                        source_name: source.name[..],
                        profile: prof,
                        title: title[..],
                        summary: sum[..],
                        url: canon[..],
                        author: author[..],
                        metric_primary: ups_s[..],
                        metric_delta: cmt_s[..],
                        rank: rank,
                        published_time: if created_utc > 0 { created_utc * 1000 } else { now_ms },
                        ..
                    };
                    var key: u8[>..] = [];
                    radar::make_item_key(source.source_id[..], canon[..], title[..], key);
                    item.item_key.append(key[..]);
                    item.score = radar::score_horizon_item(source.weight, now_ms, item.published_time, ups * 2 + cmts * 3, 0, title[..], sum[..]);
                    out.push(item);
                }
            }
        }
    };
    if out.len == 0 { err.append("Reddit returned no items"); return false; }
    return true;
}

fn fetch(source: const radar::Source&, now_ms: i64, out: radar::Item[>..]&, err: u8[>..]&, enrich: bool = true) -> bool {
    out.clear(); err.clear();
    let is_gh_trending = find(source.url[..], "github.com/trending") >= 0;
    let is_hn_algolia = find(source.url[..], "hn.algolia.com") >= 0;
    let is_reddit_json = source.source_type == radar::SOURCE_REDDIT && find(source.url[..], ".json") >= 0;
    let accept = if is_gh_trending { "text/html,application/xhtml+xml;q=0.9,*/*;q=0.1" }
        else if is_hn_algolia || is_reddit_json { "application/json,*/*;q=0.1" }
        else { "application/atom+xml,application/rss+xml,application/xml,text/xml;q=0.9,*/*;q=0.1" };
    var body: u8[>..] = [];
    if !http_get(source.url[..], accept, body, err) {
        if is_hn_algolia {
            var fb_err: u8[>..] = [];
            if http_get("https://news.ycombinator.com/rss", "application/rss+xml,application/xml,text/xml;q=0.9,*/*;q=0.1", body, fb_err) {
                err.clear();
                if !parse_feed(source, body[..], now_ms, out, err) { return false; }
                if enrich { enrich_items_with_kxtract(source, now_ms, out, MAX_KXTRACT_ENRICH_PER_SOURCE); }
                return true;
            }
        }
        return false;
    }
    if is_gh_trending { return parse_github_trending(source, body[..], now_ms, out, err); }
    let ok = if is_hn_algolia { parse_hacker_news(source, body[..], now_ms, out, err) }
        else if is_reddit_json { parse_reddit_json(source, body[..], now_ms, out, err) }
        else { parse_feed(source, body[..], now_ms, out, err) };
    if ok && enrich {
        enrich_items_with_kxtract(source, now_ms, out, MAX_KXTRACT_ENRICH_PER_SOURCE);
    }
    return ok;
}
