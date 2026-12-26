// KChat Client Infrastructure Layer: Safe Webpage OpenGraph Metadata & Thumbnail Fetcher.
// Runs off the UI thread with SSRF guards, hop-by-hop redirect validation, strict byte caps,
// and short timeouts so slow or hostile URLs never stall chat rendering.

namespace link_fetcher;

import std;
import os;
import http.client;
import src.infrastructure.http_bridge;
import src.domain.link_preview;

const HTML_MAX_BYTES:  i64 = 1572864; // 1.5 MiB HTML ceiling
const IMAGE_MAX_BYTES: i64 = 2097152; // 2 MiB preview thumbnail ceiling

fn has_image_magic(b: const u8[:]) -> bool {
    if b.len < 12 { return false; }
    // PNG: 89 50 4E 47
    if b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4e && b[3] == 0x47 { return true; }
    // JPEG: FF D8 FF
    if b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff { return true; }
    // GIF: GIF87a / GIF89a
    if b[0] == 'G' && b[1] == 'I' && b[2] == 'F' && b[3] == '8' { return true; }
    // WebP: RIFF....WEBP
    if b[0] == 'R' && b[1] == 'I' && b[2] == 'F' && b[3] == 'F' &&
       b[8] == 'W' && b[9] == 'E' && b[10] == 'B' && b[11] == 'P' { return true; }
    return false;
}

fn fnv1a_hex(s: const u8[:], out: u8[>..]&) {
    var h: u64 = 14695981039346656037;
    for b in s { h = (h ^ b) * 1099511628211; }
    let hex = "0123456789abcdef";
    out.clear();
    for i in 16 {
        let shift = (15 - i) * 4;
        let nib = ((h >> (shift as u64)) & 15) as i64;
        out.push(hex[nib]);
    }
}

fn safe_get(url: const u8[:], accept: const u8[:], max_bytes: i64, timeout_ms: i32,
            allow_local: bool, body_out: u8[>..]&, final_url: u8[>..]&) -> bool {
    body_out.clear();
    final_url.clear();
    if !link_preview::is_previewable_url(url, allow_local) { return false; }
    var cur: u8[>..] = [];
    cur.append(url);

    for _ in 4 {
        if !link_preview::is_previewable_url(cur[..], allow_local) { return false; }
        var req = http::Request { .. };
        req.method.clear(); req.method.append("GET");
        req.url.clear(); req.url.append(cur[..]);
        req.allow_private = allow_local;
        req.follow_redirects = false;
        req.use_env_proxy = true;
        req.connect_timeout_ms = 3500;
        req.timeout_ms = timeout_ms;
        req.max_response_bytes = max_bytes;
        req.headers.append("User-Agent: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) KChat/1.0 Safari/537.36\r\n");
        req.headers.append("Accept: ");
        req.headers.append(accept);
        req.headers.append("\r\nAccept-Encoding: identity\r\nAccept-Language: zh-CN,zh;q=0.9,en;q=0.8\r\n");

        var resp = http::Response { .. };
        var herr: u8[>..] = [];
        if !http_bridge::request(req, resp, herr) { return false; }
        if resp.status >= 200 && resp.status < 300 {
            body_out.append(resp.body[..]);
            final_url.append(cur[..]);
            return true;
        }
        if (resp.status == 301 || resp.status == 302 || resp.status == 303 ||
            resp.status == 307 || resp.status == 308) && resp.location.len > 0 {
            var next_url: u8[>..] = [];
            if !link_preview::resolve_relative_url(cur[..], resp.location[..], next_url) { return false; }
            cur.clear();
            cur.append(next_url[..]);
            continue;
        }
        return false;
    }
    return false;
}

// Fetches HTML metadata and (when present) downloads the preview image to a local temp cache file.
fn fetch(url: const u8[:], out: link_preview::Preview&, allow_local: bool = false) -> bool {
    out = link_preview::Preview { .. };
    link_preview::cpy512(out.url, url);
    var dom: u8[>..] = [];
    if link_preview::extract_domain(url, dom) {
        link_preview::cpy128(out.domain, dom[..]);
        link_preview::cpy64(out.site_name, dom[..]);
    }
    var html: u8[>..] = [];
    var final_u: u8[>..] = [];
    if !safe_get(url, "text/html,application/xhtml+xml;q=0.9,*/*;q=0.5", HTML_MAX_BYTES, 4500, allow_local, html, final_u) {
        out.status = link_preview::STATUS_FAILED;
        return false;
    }
    if !link_preview::parse_html_meta(html[..], if final_u.len > 0 { final_u[..] } else { url }, out) {
        out.status = link_preview::STATUS_FAILED;
        return false;
    }
    // Preserve original message URL as cache key so UI lookup matches immediately.
    link_preview::cpy512(out.url, url);

    if out.image_url.len > 0 && link_preview::is_previewable_url(out.image_url[..], allow_local) {
        var img_bytes: u8[>..] = [];
        var img_final: u8[>..] = [];
        if safe_get(out.image_url[..], "image/png,image/jpeg,image/webp,image/gif,*/*;q=0.5",
                    IMAGE_MAX_BYTES, 4000, allow_local, img_bytes, img_final) &&
           has_image_magic(img_bytes[..]) {
            var tmp_root: u8[>..] = [];
            if !env("TMPDIR", tmp_root) || tmp_root.len == 0 {
                tmp_root.clear();
                if !env("TEMP", tmp_root) || tmp_root.len == 0 {
                    tmp_root.clear();
                    tmp_root.append("/tmp");
                }
            }
            while tmp_root.len > 1 && (tmp_root[tmp_root.len - 1] == '/' || tmp_root[tmp_root.len - 1] == 92) {
                tmp_root.pop();
            }
            var hhex: u8[>..] = [];
            fnv1a_hex(out.image_url[..], hhex);
            let path = str(tmp_root[..], "/kchat-lp-", hhex[..], ".img");
            if path.len <= 256 && write_file(path, img_bytes[..]) {
                link_preview::cpy256(out.image_path, path);
            }
        }
    }
    out.status = link_preview::STATUS_READY;
    return true;
}
