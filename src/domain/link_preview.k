// KChat Client Domain Layer: Pure Webpage Link Preview Model, URL Safety & HTML OpenGraph Parser.
// Zero I/O, zero external dependencies; safe for headless tests and native K formal verification.

namespace link_preview;

import std;

const STATUS_NONE:    i32 = 0;
const STATUS_LOADING: i32 = 1;
const STATUS_READY:   i32 = 2;
const STATUS_FAILED:  i32 = 3;

struct Preview {
    url:        u8[..512] = "",
    domain:     u8[..128] = "",
    site_name:  u8[..64]  = "",
    title:      u8[..192] = "",
    desc:       u8[..256] = "",
    image_url:  u8[..512] = "",
    image_path: u8[..256] = "",
    status:     i32       = 0,
}

fn cpy64(dst: u8[..64]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_safe_prefix(src, 64);
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_safe_prefix(src, 128);
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy192(dst: u8[..192]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_safe_prefix(src, 192);
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_safe_prefix(src, 256);
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy512(dst: u8[..512]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_safe_prefix(src, 512);
    if n > 0 { dst.append(src[0..n]); }
}

// Returns the largest UTF-8 character boundary <= min(s.len, limit).
fn utf8_safe_prefix(s: const u8[:], limit: i64) -> i64
    requires limit >= 0
    ensures result >= 0 && result <= s.len && result <= limit
{
    if s.len <= limit { return s.len; }
    var n: i64 = limit;
    while n > 0 && (s[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    return n;
}

fn is_ascii_lower(c: u8) -> u8 {
    return if c >= 'A' && c <= 'Z' { c + 32 } else { c };
}

fn eq_icase(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if is_ascii_lower(a[i]) != is_ascii_lower(b[i]) { return false; }
    }
    return true;
}

fn find_icase(hay: const u8[:], needle: const u8[:], start: i64) -> i64 {
    if needle.len == 0 || start < 0 || start + needle.len > hay.len { return -1; }
    var i: i64 = start;
    let lim = hay.len - needle.len;
    while i <= lim {
        var ok = true;
        for j in needle.len {
            if is_ascii_lower(hay[i + j]) != is_ascii_lower(needle[j]) {
                ok = false;
                break;
            }
        }
        if ok { return i; }
        i += 1;
    }
    return -1;
}

// Pure RFC 1918 / loopback / link-local / CGNAT IPv4 classification (SSRF guard).
fn is_private_ipv4(a: i32, b: i32) -> bool
    requires a >= 0 && a <= 255 && b >= 0 && b <= 255
    ensures loopback_blocked: a != 127 || result
    ensures rfc1918_10_blocked: a != 10 || result
    ensures zero_net_blocked: a != 0 || result
    ensures rfc1918_192_blocked: !(a == 192 && b == 168) || result
    ensures link_local_blocked: !(a == 169 && b == 254) || result
    ensures rfc1918_172_blocked: !(a == 172 && b >= 16 && b <= 31) || result
    ensures cgnat_blocked: !(a == 100 && b >= 64 && b <= 127) || result
{
    if a == 0 { return true; }
    if a == 10 { return true; }
    if a == 127 { return true; }
    if a == 192 && b == 168 { return true; }
    if a == 169 && b == 254 { return true; }
    if a == 172 && b >= 16 && b <= 31 { return true; }
    if a == 100 && b >= 64 && b <= 127 { return true; }
    return false;
}

fn parse_ipv4_prefix(host: const u8[:], a_out: i32&, b_out: i32&) -> bool {
    a_out = 0; b_out = 0;
    var parts: i32[4] = [0, 0, 0, 0];
    var p_idx: i64 = 0;
    var cur: i32 = 0;
    var digits: i32 = 0;
    for ch in host {
        if ch >= '0' && ch <= '9' {
            cur = cur * 10 + (ch - '0');
            if cur > 255 { return false; }
            digits += 1;
        } else if ch == '.' {
            if digits == 0 || p_idx >= 3 { return false; }
            parts[p_idx] = cur;
            p_idx += 1;
            cur = 0;
            digits = 0;
        } else {
            return false;
        }
    }
    if digits == 0 || p_idx != 3 { return false; }
    parts[3] = cur;
    a_out = parts[0];
    b_out = parts[1];
    return true;
}

// Extracts normalized lowercase host (without port or leading "www.") from an http(s) URL.
fn extract_domain(url: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var s: i64 = -1;
    if starts_with(url, "https://") { s = 8; }
    else if starts_with(url, "http://") { s = 7; }
    else { return false; }
    var e = s;
    while e < url.len && url[e] != '/' && url[e] != '?' && url[e] != '#' {
        if url[e] == '@' { return false; } // Reject userinfo credentials
        e += 1;
    }
    if e <= s { return false; }
    var host_end = e;
    if url[s] != '[' {
        for i in s..e {
            if url[i] == ':' { host_end = i; break; }
        }
    }
    if host_end <= s { return false; }
    var hs = s;
    if host_end - hs > 4 &&
       is_ascii_lower(url[hs]) == 'w' && is_ascii_lower(url[hs + 1]) == 'w' &&
       is_ascii_lower(url[hs + 2]) == 'w' && url[hs + 3] == '.' {
        hs += 4;
    }
    for i in hs..host_end {
        let b = is_ascii_lower(url[i]);
        if b <= 32 || b >= 127 { return false; }
        out.push(b);
    }
    return out.len > 0;
}

fn is_previewable_url(url: const u8[:], allow_local: bool = false) -> bool {
    if url.len < 10 || url.len > 512 { return false; }
    if !starts_with(url, "https://") && !starts_with(url, "http://") { return false; }
    for b in url {
        if b <= 32 || b == 127 { return false; }
    }
    var dom: u8[>..] = [];
    if !extract_domain(url, dom) { return false; }
    if allow_local { return true; }
    // Block localhost, IPv6 literals, dotless intranets, .local/.internal, and private IPv4 ranges.
    if dom[..] == "localhost" || dom[0] == '[' || find(dom[..], ".") < 0 { return false; }
    if ends_with(dom[..], ".local") || ends_with(dom[..], ".internal") ||
       ends_with(dom[..], ".localhost") || ends_with(dom[..], ".lan") {
        return false;
    }
    var a: i32 = 0; var b: i32 = 0;
    if parse_ipv4_prefix(dom[..], a, b) {
        if a >= 0 && a <= 255 && b >= 0 && b <= 255 && is_private_ipv4(a, b) {
            return false;
        }
    }
    return true;
}

fn resolve_relative_url(base_url: const u8[:], raw_rel: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let rel = trim(raw_rel);
    if rel.len == 0 || rel.len > 512 { return false; }
    if starts_with(rel, "https://") || starts_with(rel, "http://") {
        out.append(rel);
        return true;
    }
    let scheme_end = if starts_with(base_url, "https://") { 8 } else if starts_with(base_url, "http://") { 7 } else { -1 };
    if scheme_end < 0 { return false; }
    if starts_with(rel, "//") {
        out.append(base_url[0..(scheme_end - 2)]);
        out.append(rel);
        return out.len <= 512;
    }
    var auth_end = scheme_end;
    while auth_end < base_url.len && base_url[auth_end] != '/' && base_url[auth_end] != '?' && base_url[auth_end] != '#' {
        auth_end += 1;
    }
    if rel[0] == '/' {
        out.append(base_url[0..auth_end]);
        out.append(rel);
        return out.len <= 512;
    }
    // Relative path against base directory
    var dir_end = auth_end;
    var p = auth_end;
    while p < base_url.len && base_url[p] != '?' && base_url[p] != '#' {
        if base_url[p] == '/' { dir_end = p + 1; }
        p += 1;
    }
    out.append(base_url[0..dir_end]);
    if dir_end == auth_end { out.push('/'); }
    out.append(rel);
    return out.len <= 512;
}

fn append_utf8_cp(out: u8[>..]&, cp: i64) {
    if cp <= 0 || cp > 0x10ffff { return; }
    if cp < 0x80 {
        out.push(cp as! u8);
    } else if cp < 0x800 {
        out.push((0xc0 | (cp >> 6)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    } else if cp < 0x10000 {
        out.push((0xe0 | (cp >> 12)) as! u8);
        out.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    } else {
        out.push((0xf0 | (cp >> 18)) as! u8);
        out.push((0x80 | ((cp >> 12) & 0x3f)) as! u8);
        out.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    }
}

// Decodes common HTML entities and normalizes whitespace into a clean single-line string.
fn decode_html_text(raw: const u8[:], out: u8[>..]&, max_bytes: i64) {
    out.clear();
    var i: i64 = 0;
    var prev_space = true;
    while i < raw.len && out.len < max_bytes {
        let ch = raw[i];
        if ch == '&' {
            var semi: i64 = -1;
            var k = i + 1;
            let klim = if i + 12 < raw.len { i + 12 } else { raw.len };
            while k < klim {
                if raw[k] == ';' { semi = k; break; }
                k += 1;
            }
            if semi > i + 1 {
                let ent = raw[(i + 1)..semi];
                var handled = true;
                if ent == "amp" { out.push('&'); prev_space = false; }
                else if ent == "lt" { out.push('<'); prev_space = false; }
                else if ent == "gt" { out.push('>'); prev_space = false; }
                else if ent == "quot" { out.push('"'); prev_space = false; }
                else if ent == "apos" || ent == "#39" { out.push(39); prev_space = false; }
                else if ent == "nbsp" || ent == "#160" {
                    if !prev_space { out.push(' '); prev_space = true; }
                } else if ent == "mdash" { out.append("—"); prev_space = false; }
                else if ent == "ndash" { out.append("–"); prev_space = false; }
                else if ent == "middot" { out.append("·"); prev_space = false; }
                else if ent.len >= 3 && ent[0] == '#' && (ent[1] == 'x' || ent[1] == 'X') {
                    var v: i64 = 0;
                    var ok = true;
                    for d in ent[2..] {
                        if d >= '0' && d <= '9' { v = v * 16 + (d - '0'); }
                        else if d >= 'a' && d <= 'f' { v = v * 16 + 10 + (d - 'a'); }
                        else if d >= 'A' && d <= 'F' { v = v * 16 + 10 + (d - 'A'); }
                        else { ok = false; break; }
                        if v > 0x10ffff { ok = false; break; }
                    }
                    if ok && v >= 32 { append_utf8_cp(out, v); prev_space = false; }
                    else { handled = false; }
                } else if ent.len >= 2 && ent[0] == '#' {
                    var v: i64 = 0;
                    var ok = true;
                    for d in ent[1..] {
                        if d >= '0' && d <= '9' { v = v * 10 + (d - '0'); }
                        else { ok = false; break; }
                        if v > 0x10ffff { ok = false; break; }
                    }
                    if ok && v >= 32 { append_utf8_cp(out, v); prev_space = false; }
                    else { handled = false; }
                } else {
                    handled = false;
                }
                if handled {
                    i = semi + 1;
                    continue;
                }
            }
        }
        if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' {
            if !prev_space {
                out.push(' ');
                prev_space = true;
            }
            i += 1;
            continue;
        }
        if ch >= 32 || ch >= 128 {
            out.push(ch);
            prev_space = false;
        }
        i += 1;
    }
    while out.len > 0 && out[out.len - 1] == ' ' {
        out.pop();
    }
    if out.len > max_bytes {
        let safe = utf8_safe_prefix(out[..], max_bytes);
        out.resize(safe, 0);
    }
}

fn is_ws(b: u8) -> bool {
    return b == ' ' || b == '\t' || b == '\r' || b == '\n';
}

// Extracts attribute value (case-insensitive attr name) inside an opening HTML tag slice `<meta ...>`.
fn tag_attr(tag: const u8[:], attr_name: const u8[:], val_out: u8[>..]&) -> bool {
    val_out.clear();
    var i: i64 = 0;
    while i < tag.len && !is_ws(tag[i]) && tag[i] != '>' { i += 1; }
    while i < tag.len {
        while i < tag.len && (is_ws(tag[i]) || tag[i] == '/') { i += 1; }
        if i >= tag.len || tag[i] == '>' { break; }
        let ns = i;
        while i < tag.len && !is_ws(tag[i]) && tag[i] != '=' && tag[i] != '>' && tag[i] != '/' { i += 1; }
        let ne = i;
        while i < tag.len && is_ws(tag[i]) { i += 1; }
        var vs: i64 = 0;
        var ve: i64 = 0;
        if i < tag.len && tag[i] == '=' {
            i += 1;
            while i < tag.len && is_ws(tag[i]) { i += 1; }
            if i < tag.len && (tag[i] == '"' || tag[i] == 39) {
                let q = tag[i];
                i += 1;
                vs = i;
                while i < tag.len && tag[i] != q { i += 1; }
                ve = i;
                if i < tag.len { i += 1; }
            } else {
                vs = i;
                while i < tag.len && !is_ws(tag[i]) && tag[i] != '>' { i += 1; }
                ve = i;
            }
        }
        if ne > ns && eq_icase(tag[ns..ne], attr_name) {
            if ve > vs { val_out.append(tag[vs..ve]); }
            return true;
        }
    }
    return false;
}

// Parses OpenGraph / Twitter Card / HTML <title> & <meta description> from webpage HTML.
// Stops scanning at </head> (or 64 KB) for sub-millisecond performance.
fn parse_html_meta(html: const u8[:], base_url: const u8[:], out: Preview&) -> bool {
    out = Preview { .. };
    cpy512(out.url, base_url);
    var dom: u8[>..] = [];
    if extract_domain(base_url, dom) {
        cpy128(out.domain, dom[..]);
        cpy64(out.site_name, dom[..]);
    }
    if html.len == 0 {
        out.status = STATUS_FAILED;
        return false;
    }

    var scan_end: i64 = if html.len < 98304 { html.len } else { 98304 };
    let head_end = find_icase(html[0..scan_end], "</head>", 0);
    if head_end > 0 { scan_end = head_end + 7; }
    let slice = html[0..scan_end];

    var og_title: u8[>..] = [];
    var tw_title: u8[>..] = [];
    var html_title: u8[>..] = [];
    var og_desc: u8[>..] = [];
    var tw_desc: u8[>..] = [];
    var meta_desc: u8[>..] = [];
    var og_site: u8[>..] = [];
    var og_img: u8[>..] = [];
    var tw_img: u8[>..] = [];

    // 1) Extract <title>...</title>
    let t_open = find_icase(slice, "<title", 0);
    if t_open >= 0 {
        var gt = t_open + 6;
        while gt < slice.len && slice[gt] != '>' { gt += 1; }
        if gt < slice.len {
            let t_close = find_icase(slice, "</title>", gt + 1);
            if t_close > gt + 1 {
                decode_html_text(slice[(gt + 1)..t_close], html_title, 192);
            }
        }
    }

    // 2) Scan all <meta ...> tags inside <head>
    var pos: i64 = 0;
    var prop_v: u8[>..] = [];
    var name_v: u8[>..] = [];
    var content_v: u8[>..] = [];
    var decoded: u8[>..] = [];
    var meta_count: i64 = 0;
    while pos < slice.len && meta_count < 160 {
        let m_at = find_icase(slice, "<meta", pos);
        if m_at < 0 { break; }
        var end = m_at + 5;
        var in_q: u8 = 0;
        while end < slice.len {
            let c = slice[end];
            if in_q != 0 {
                if c == in_q { in_q = 0; }
            } else if c == '"' || c == 39 {
                in_q = c;
            } else if c == '>' {
                break;
            }
            end += 1;
        }
        if end >= slice.len { break; }
        let tag = slice[m_at..(end + 1)];
        pos = end + 1;
        meta_count += 1;

        let has_prop = tag_attr(tag, "property", prop_v);
        let has_name = tag_attr(tag, "name", name_v);
        if (!has_prop && !has_name) || !tag_attr(tag, "content", content_v) || content_v.len == 0 {
            continue;
        }
        let key = if has_prop && prop_v.len > 0 { prop_v[..] } else { name_v[..] };
        if eq_icase(key, "og:title") && og_title.len == 0 {
            decode_html_text(content_v[..], og_title, 192);
        } else if eq_icase(key, "twitter:title") && tw_title.len == 0 {
            decode_html_text(content_v[..], tw_title, 192);
        } else if eq_icase(key, "og:description") && og_desc.len == 0 {
            decode_html_text(content_v[..], og_desc, 256);
        } else if eq_icase(key, "twitter:description") && tw_desc.len == 0 {
            decode_html_text(content_v[..], tw_desc, 256);
        } else if eq_icase(key, "description") && meta_desc.len == 0 {
            decode_html_text(content_v[..], meta_desc, 256);
        } else if (eq_icase(key, "og:site_name") || eq_icase(key, "application-name")) && og_site.len == 0 {
            decode_html_text(content_v[..], og_site, 64);
        } else if (eq_icase(key, "og:image") || eq_icase(key, "og:image:secure_url")) && og_img.len == 0 {
            decode_html_text(content_v[..], decoded, 512);
            let _ = resolve_relative_url(base_url, decoded[..], og_img);
        } else if (eq_icase(key, "twitter:image") || eq_icase(key, "twitter:image:src")) && tw_img.len == 0 {
            decode_html_text(content_v[..], decoded, 512);
            let _ = resolve_relative_url(base_url, decoded[..], tw_img);
        }
    }

    if og_title.len > 0 { cpy192(out.title, og_title[..]); }
    else if tw_title.len > 0 { cpy192(out.title, tw_title[..]); }
    else if html_title.len > 0 { cpy192(out.title, html_title[..]); }

    if og_desc.len > 0 { cpy256(out.desc, og_desc[..]); }
    else if tw_desc.len > 0 { cpy256(out.desc, tw_desc[..]); }
    else if meta_desc.len > 0 { cpy256(out.desc, meta_desc[..]); }

    if og_site.len > 0 { cpy64(out.site_name, og_site[..]); }
    if og_img.len > 0 { cpy512(out.image_url, og_img[..]); }
    else if tw_img.len > 0 { cpy512(out.image_url, tw_img[..]); }

    if out.title.len == 0 && out.desc.len == 0 {
        out.status = STATUS_FAILED;
        return false;
    }
    if out.title.len == 0 {
        cpy192(out.title, out.domain[..]);
    }
    out.status = STATUS_READY;
    return true;
}
