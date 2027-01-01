// KChat Server Infrastructure Layer: Authenticated GitHub Releases Feed & Cached Asset Proxy.
// Keeps GitHub credentials strictly server-side (zero tokens ever shipped to desktop clients),
// caches release metadata (60s TTL) and binary archives on disk for fast, reliable client updates.

namespace update_proxy;

import std;
import os;
import time;
import channel;
import json;
import http.client;
import kboot_ddd;
import server.domain.json_codec;

const CACHE_TTL_MS: i64 = 60000;
const LOCK_STALE_MS: i64 = 180000;
const MAX_CACHED_TAGS: i64 = 3;

struct UpdateJob {
    kind:  i32      = 0, // 1=refresh_meta, 2=cache_asset
    tag:   u8[..48] = "",
    fname: u8[..128] = "",
}

var g_upd_ch:               channel::Channel<UpdateJob> = channel::Channel<UpdateJob> { .. };
var g_upd_started:          bool                        = false;
var g_upd_meta_enqueued_ms: i64                         = 0;

fn copy_fixed48(dst: u8[..48]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 48 { 48 } else { src.len };
    dst.append(src[..n]);
}

fn copy_fixed128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 128 { 128 } else { src.len };
    dst.append(src[..n]);
}

thread_fn update_worker(ch: channel::Channel<UpdateJob>) {
    var cdir: u8[>..] = [];
    var raw: u8[>..] = [];
    var rel: u8[>..] = [];
    var err: u8[>..] = [];
    while true {
        let job, st = channel::try_recv<UpdateJob>(ch);
        if st == 0 { sleep_ms(200); continue; }
        if st < 0 { break; }
        if job.kind == 1 {
            resolve_cache_dir(cdir);
            let _ = load_or_refresh_upstream(cdir[..], true, raw, err);
        } else if job.kind == 2 && job.tag.len > 0 && job.fname.len > 0 {
            let _ = ensure_asset_cached(job.tag[..], job.fname[..], cdir, rel, err);
        }
    }
}

fn start_background_worker() {
    if g_upd_started { return; }
    g_upd_ch = channel::open<UpdateJob>(16);
    let _ = thread_spawn(update_worker, g_upd_ch);
    g_upd_started = true;
}

fn enqueue_meta_refresh(now: i64) {
    if !g_upd_started { return; }
    if g_upd_meta_enqueued_ms > 0 && (now - g_upd_meta_enqueued_ms) < 30000 { return; }
    g_upd_meta_enqueued_ms = now;
    let _ = channel::try_send<UpdateJob>(g_upd_ch, UpdateJob { kind: 1, .. });
}

fn enqueue_asset_cache(tag: const u8[:], fname: const u8[:]) {
    if !g_upd_started { return; }
    var job = UpdateJob { kind: 2, .. };
    copy_fixed48(job.tag, tag);
    copy_fixed128(job.fname, fname);
    let _ = channel::try_send<UpdateJob>(g_upd_ch, job);
}
const MAX_META_BYTES: i64 = 2097152;
const MAX_ASSET_BYTES: i64 = 67108864;

fn is_safe_segment(s: const u8[:], max_len: i64) -> bool {
    if max_len <= 0 || s.len == 0 || s.len > max_len { return false; }
    if s == "." || s == ".." || find(s, "..") >= 0 { return false; }
    for c in s {
        let ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                 (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-';
        if !ok { return false; }
    }
    return true;
}

fn resolve_cache_dir(out: u8[>..]&) {
    out.clear();
    if env("KCHAT_UPDATE_CACHE_DIR", out) && trim(out[..]).len > 0 {
        let t = trim(out[..]);
        var cp: u8[>..] = []; cp.append(t);
        out.clear(); out.append(cp[..]);
        return;
    }
    out.clear();
    if stat_kind("/opt/kchat/data", false) == 2 {
        out.append("/opt/kchat/data/updates");
    } else {
        out.append("data/updates");
    }
}

fn resolve_repo(out: u8[>..]&) {
    out.clear();
    if env("KCHAT_RELEASE_REPO", out) && trim(out[..]).len > 0 {
        let t = trim(out[..]);
        var cp: u8[>..] = []; cp.append(t);
        out.clear(); out.append(cp[..]);
        return;
    }
    out.clear();
    out.append("kense-labs/kchat");
}

fn resolve_token(out: u8[>..]&) {
    out.clear();
    if env("KCHAT_GITHUB_TOKEN", out) && trim(out[..]).len > 0 { return; }
    out.clear();
    if env("GITHUB_TOKEN", out) && trim(out[..]).len > 0 { return; }
    out.clear();
    if env("GH_TOKEN", out) && trim(out[..]).len > 0 { return; }
    out.clear();
}

fn url_host(u: const u8[:], out: u8[>..]&) {
    out.clear();
    var s: i64 = 0;
    let sep = find(u, "://");
    if sep >= 0 { s = sep + 3; }
    var e = s;
    while e < u.len && u[e] != '/' && u[e] != '?' && u[e] != '#' { e += 1; }
    if e > s { out.append(u[s..e]); }
}

fn http_get_gh(url: const u8[:], accept: const u8[:], token: const u8[:], max_bytes: i64,
               timeout_ms: i32, body_out: u8[>..]&, err: u8[>..]&) -> bool {
    body_out.clear();
    err.clear();
    if url.len == 0 { err.append("empty upstream URL"); return false; }
    var cur_url: u8[>..] = [];
    cur_url.append(url);
    var orig_host: u8[>..] = [];
    url_host(url, orig_host);
    var cur_host: u8[>..] = [];
    var send_auth = token.len > 0;
    var cur_accept: u8[>..] = [];
    cur_accept.append(accept);

    for _ in 6 {
        var req = http::Request { .. };
        req.method.clear(); req.method.append("GET");
        req.url.clear();
        if cur_url.len > 2040 { err.append("redirect URL too long"); return false; }
        req.url.append(cur_url[..]);
        req.allow_private = true;
        req.follow_redirects = false;
        req.use_env_proxy = true;
        req.connect_timeout_ms = 6000;
        req.timeout_ms = timeout_ms;
        req.max_response_bytes = max_bytes;
        req.headers.append("User-Agent: KChat-UpdateProxy/1.0\r\n");
        if cur_accept.len > 0 {
            req.headers.append("Accept: ");
            req.headers.append(cur_accept[..]);
            req.headers.append("\r\n");
        }
        if send_auth && token.len > 0 {
            req.headers.append("Authorization: Bearer ");
            req.headers.append(trim(token));
            req.headers.append("\r\n");
        }
        var resp = http::Response { .. };
        var herr: u8[>..] = [];
        if !http::request(req, resp, herr) {
            err.append("upstream HTTP GET failed: ");
            err.append(herr[..]);
            return false;
        }
        if resp.status >= 200 && resp.status < 300 {
            body_out.append(resp.body[..]);
            return true;
        }
        if (resp.status == 301 || resp.status == 302 || resp.status == 303 ||
            resp.status == 307 || resp.status == 308) && resp.location.len > 0 {
            cur_url.clear();
            cur_url.append(resp.location[..]);
            url_host(cur_url[..], cur_host);
            if cur_host[..] != orig_host[..] {
                send_auth = false;
                cur_accept.clear();
            }
            continue;
        }
        err.append("upstream HTTP status ");
        format(err, resp.status);
        return false;
    }
    err.append("too many upstream redirects");
    return false;
}

fn parse_i64_dec(s: const u8[:]) -> i64 {
    var v: i64 = 0;
    for c in trim(s) {
        if c < '0' || c > '9' { break; }
        v = v * 10 + (c - '0');
    }
    return v;
}

fn load_or_refresh_upstream(cache_dir: const u8[:], force_refresh: bool, raw_out: u8[>..]&, err: u8[>..]&) -> bool {
    raw_out.clear();
    err.clear();
    let _ = make_dir_all(cache_dir);
    let meta_path = str(cache_dir, "/upstream_latest.json");
    let ts_path = str(cache_dir, "/latest.ts");
    let now = kboot_ddd::now_ms();

    var has_cached = false;
    var cached_ts: i64 = 0;
    if stat_kind(meta_path[..], false) == 1 && stat_size(meta_path[..], false) > 10 {
        has_cached = true;
        var ts_raw: u8[>..] = [];
        if read_file(ts_path[..], ts_raw) {
            cached_ts = parse_i64_dec(ts_raw[..]);
        }
    }
    if !force_refresh && has_cached {
        if read_file(meta_path[..], raw_out) && raw_out.len > 10 {
            // Stale-while-revalidate: never block the WebSocket/HTTP reactor waiting on GitHub API.
            if cached_ts <= 0 || (now - cached_ts) < 0 || (now - cached_ts) >= CACHE_TTL_MS {
                enqueue_meta_refresh(now);
            }
            return true;
        }
        raw_out.clear();
    }

    var repo: u8[>..] = [];
    resolve_repo(repo);
    var tok: u8[>..] = [];
    resolve_token(tok);
    var up_url: u8[>..] = [];
    if env("KCHAT_UPSTREAM_RELEASE_URL", up_url) && trim(up_url[..]).len > 0 {
        let t = trim(up_url[..]);
        var cp: u8[>..] = []; cp.append(t);
        up_url.clear(); up_url.append(cp[..]);
    } else {
        up_url.clear();
        up_url.append("https://api.github.com/repos/");
        up_url.append(repo[..]);
        up_url.append("/releases/latest");
    }

    var fetched: u8[>..] = [];
    let meta_timeout: i32 = if force_refresh { 15000 } else { 4000 };
    if http_get_gh(up_url[..], "application/vnd.github+json", tok[..], MAX_META_BYTES, meta_timeout, fetched, err) && fetched.len > 10 {
        let _ = write_file_atomic(meta_path[..], fetched[..]);
        var ts_s: u8[>..] = [];
        format(ts_s, now);
        let _ = write_file_atomic(ts_path[..], ts_s[..]);
        raw_out.append(fetched[..]);
        return true;
    }

    // Stale-while-error resilience: serve cached metadata if upstream GitHub is transiently unreachable
    if has_cached && read_file(meta_path[..], raw_out) && raw_out.len > 10 {
        err.clear();
        return true;
    }
    return false;
}

fn get_latest_feed_json(public_base: const u8[:], out_json: u8[>..]&, err: u8[>..]&) -> bool {
    out_json.clear();
    err.clear();
    var cache_dir: u8[>..] = [];
    resolve_cache_dir(cache_dir);
    var raw: u8[>..] = [];
    if !load_or_refresh_upstream(cache_dir[..], false, raw, err) { return false; }

    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(raw[..], nodes, dec);
    if perr.len > 0 || !root {
        err.append("invalid upstream release JSON");
        return false;
    }
    var tag: u8[>..] = [];
    let _ = json_codec::j_str(root, "tag_name", tag);
    if !is_safe_segment(tag[..], 48) {
        err.append("upstream release missing valid tag_name");
        return false;
    }

    let is_draft = json_codec::j_bool(root, "draft", false);
    let is_pre = json_codec::j_bool(root, "prerelease", false);

    var html_url: u8[>..] = [];
    let _ = json_codec::j_str(root, "html_url", html_url);
    var body_txt: u8[>..] = [];
    let _ = json_codec::j_str(root, "body", body_txt);

    // Normalize public_base (strip trailing '/')
    var base_len = public_base.len;
    while base_len > 0 && public_base[base_len - 1] == '/' { base_len -= 1; }
    let base = public_base[0..base_len];

    out_json.push('{');
    json_codec::jb_str(out_json, "tag_name", tag[..], false);
    json_codec::jb_bool(out_json, "draft", is_draft, true);
    json_codec::jb_bool(out_json, "prerelease", is_pre, true);
    json_codec::jb_str(out_json, "html_url", html_url[..], true);
    json_codec::jb_str(out_json, "body", body_txt[..], true);
    out_json.append(",\"assets\":[");

    let arr = json::member(root, "assets");
    var first = true;
    if arr {
        var nm: u8[>..] = [];
        var dl_url: u8[>..] = [];
        json::each(arr) { item =>
            nm.clear();
            if json_codec::j_str(item, "name", nm) && is_safe_segment(nm[..], 128) {
                let sz = json_codec::j_i64(item, "size", 0);
                dl_url.clear();
                format(dl_url, base, "/kchat/v1/updates/assets/", tag[..], "/", nm[..]);
                if !first { out_json.push(','); }
                first = false;
                out_json.push('{');
                json_codec::jb_str(out_json, "name", nm[..], false);
                json_codec::jb_str(out_json, "url", dl_url[..], true);
                json_codec::jb_str(out_json, "browser_download_url", dl_url[..], true);
                json_codec::jb_i64(out_json, "size", sz, true);
                out_json.push('}');
            }
        };
    }
    out_json.append("]}");
    return true;
}

fn lookup_asset_in_upstream_json(raw: const u8[:], tag: const u8[:], filename: const u8[:],
                                 tag_matches: bool&, found_api: u8[>..]&, found_dl: u8[>..]&) -> bool {
    tag_matches = false;
    found_api.clear();
    found_dl.clear();
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(raw, nodes, dec);
    if perr.len > 0 || !root { return false; }
    var up_tag: u8[>..] = [];
    let _ = json_codec::j_str(root, "tag_name", up_tag);
    tag_matches = up_tag[..] == tag;
    let arr = json::member(root, "assets");
    if arr {
        var nm: u8[>..] = [];
        var aurl: u8[>..] = [];
        var burl: u8[>..] = [];
        json::each(arr) { item =>
            if found_api.len == 0 && found_dl.len == 0 {
                nm.clear();
                if json_codec::j_str(item, "name", nm) && nm[..] == filename {
                    aurl.clear(); burl.clear();
                    if json_codec::j_str(item, "url", aurl) { found_api.append(aurl[..]); }
                    if json_codec::j_str(item, "browser_download_url", burl) { found_dl.append(burl[..]); }
                }
            }
        };
    }
    return true;
}

fn parse_tag_rank(tag: const u8[:]) -> i64 {
    var i: i64 = 0;
    if tag.len > 0 && (tag[0] == 'v' || tag[0] == 'V') { i = 1; }
    var parts: i64[3] = [0, 0, 0];
    var p: i64 = 0;
    var saw_digit = false;
    while i < tag.len && p < 3 {
        let c = tag[i];
        if c >= '0' && c <= '9' {
            saw_digit = true;
            if parts[p] < 9999 { parts[p] = parts[p] * 10 + (c - '0'); }
        } else if c == '.' {
            p += 1;
        } else {
            break;
        }
        i += 1;
    }
    if !saw_digit { return 0; }
    return parts[0] * 100000000 + parts[1] * 10000 + parts[2];
}

// Removes older cached tag directories so `/opt/kchat/data/updates/` never grows unbounded.
// Keeps `keep_tag` plus the highest `(max_keep - 1)` SemVer prior tags.
fn prune_old_tag_caches(cache_dir: const u8[:], keep_tag: const u8[:], max_keep: i64) -> i64 {
    if max_keep < 1 { return 0; }
    var entries: os::DirEntry[>..] = [];
    if !os::read_dir(cache_dir, entries) { return 0; }
    var others_idx: i64[>..] = [];
    var others_rank: i64[>..] = [];
    for idx in entries.len {
        let e = entries[idx];
        if e.kind != 2 { continue; }
        let nm = e.name[..];
        if nm == "." || nm == ".." || nm == keep_tag || !is_safe_segment(nm, 48) { continue; }
        others_idx.push(idx);
        others_rank.push(parse_tag_rank(nm));
    }
    let keep_others = max_keep - 1;
    if others_idx.len <= keep_others { return 0; }
    // Selection sort descending by SemVer rank (tiny N, zero heap churn)
    for a in others_idx.len {
        var best = a;
        var b = a + 1;
        while b < others_idx.len {
            if others_rank[b] > others_rank[best] { best = b; }
            b += 1;
        }
        if best != a {
            let ti = others_idx[a]; others_idx[a] = others_idx[best]; others_idx[best] = ti;
            let tr = others_rank[a]; others_rank[a] = others_rank[best]; others_rank[best] = tr;
        }
    }
    var removed: i64 = 0;
    var k = keep_others;
    while k < others_idx.len {
        let dir_path = str(cache_dir, "/", entries[others_idx[k]].name[..]);
        if os::remove_dir_all(dir_path[..]) { removed += 1; }
        k += 1;
    }
    return removed;
}

// POSIX-atomic exclusive directory lock with stale-lock recovery (prevents cold-cache GitHub stampedes).
fn try_acquire_lock(lock_dir: const u8[:], stale_ms: i64) -> bool {
    if os_detail::make_dir_exclusive(lock_dir) {
        var ts_s: u8[>..] = [];
        format(ts_s, kboot_ddd::now_ms());
        let _ = write_file_atomic(str(lock_dir, "/ts")[..], ts_s[..]);
        return true;
    }
    // Check if an existing lock is stale (e.g. process crashed mid-download)
    var ts_raw: u8[>..] = [];
    if read_file(str(lock_dir, "/ts")[..], ts_raw) {
        let lts = parse_i64_dec(ts_raw[..]);
        let now = kboot_ddd::now_ms();
        if lts > 0 && (now - lts) > stale_ms {
            let _ = os::remove_dir_all(lock_dir);
            if os_detail::make_dir_exclusive(lock_dir) {
                var ts_s: u8[>..] = [];
                format(ts_s, now);
                let _ = write_file_atomic(str(lock_dir, "/ts")[..], ts_s[..]);
                return true;
            }
        }
    }
    return false;
}

fn release_lock(lock_dir: const u8[:]) {
    let _ = os::remove_dir_all(lock_dir);
}

// Ensures `<cache_dir>/<tag>/<filename>` exists on disk (fetching from GitHub Releases if not yet cached).
// Uses singleflight per-asset locking so concurrent cold-cache requests never stampede GitHub,
// and prunes stale tag caches automatically beyond MAX_CACHED_TAGS.
// Returns HTTP status code: 200 (ready), 400 (invalid path), 404 (unknown asset), 502 (upstream error).
fn ensure_asset_cached(tag: const u8[:], filename: const u8[:],
                       cache_dir_out: u8[>..]&, rel_path_out: u8[>..]&, err: u8[>..]&) -> i32 {
    cache_dir_out.clear();
    rel_path_out.clear();
    err.clear();
    if !is_safe_segment(tag, 48) || !is_safe_segment(filename, 128) {
        err.append("invalid tag or asset name");
        return 400;
    }
    resolve_cache_dir(cache_dir_out);
    format(rel_path_out, tag, "/", filename);
    let tag_dir = str(cache_dir_out[..], "/", tag);
    let full_path = str(cache_dir_out[..], "/", rel_path_out[..]);
    if stat_kind(full_path[..], false) == 1 && stat_size(full_path[..], false) > 0 {
        return 200;
    }

    let _ = make_dir_all(tag_dir[..]);
    let lock_dir = str(tag_dir[..], "/.", filename, ".lk");
    var have_lock = try_acquire_lock(lock_dir[..], LOCK_STALE_MS);
    if !have_lock {
        // Wait for the in-flight leader request to populate the cached asset on disk
        for _ in 400 {
            sleep_ms(150);
            if stat_kind(full_path[..], false) == 1 && stat_size(full_path[..], false) > 0 {
                return 200;
            }
            if try_acquire_lock(lock_dir[..], LOCK_STALE_MS) {
                have_lock = true;
                break;
            }
        }
        if !have_lock {
            err.append("timed out waiting for concurrent asset download");
            return 503;
        }
    }
    defer release_lock(lock_dir[..]);

    // Double-check after acquiring lock in case the leader finished right before us
    if stat_kind(full_path[..], false) == 1 && stat_size(full_path[..], false) > 0 {
        return 200;
    }

    var raw: u8[>..] = [];
    if !load_or_refresh_upstream(cache_dir_out[..], false, raw, err) { return 502; }
    var tag_matches = false;
    var found_api: u8[>..] = [];
    var found_dl: u8[>..] = [];
    if !lookup_asset_in_upstream_json(raw[..], tag, filename, tag_matches, found_api, found_dl) {
        err.append("invalid upstream release JSON");
        return 502;
    }
    if !tag_matches {
        // Tag mismatch: refresh once in case a newer release was just published
        raw.clear();
        if !load_or_refresh_upstream(cache_dir_out[..], true, raw, err) { return 502; }
        if !lookup_asset_in_upstream_json(raw[..], tag, filename, tag_matches, found_api, found_dl) {
            err.append("invalid upstream release JSON");
            return 502;
        }
    }
    if found_api.len == 0 && found_dl.len == 0 {
        err.append("asset not found in release");
        return 404;
    }

    var tok: u8[>..] = [];
    resolve_token(tok);
    let use_api = tok.len > 0 && found_api.len > 0;
    let dl_url = if use_api { found_api[..] } else if found_dl.len > 0 { found_dl[..] } else { found_api[..] };
    let dl_accept = if use_api { "application/octet-stream" } else { "" };

    var bytes: u8[>..] = [];
    if !http_get_gh(dl_url, dl_accept, tok[..], MAX_ASSET_BYTES, 90000, bytes, err) || bytes.len == 0 {
        return 502;
    }
    if !write_file_atomic(full_path[..], bytes[..]) {
        err.append("failed to cache release asset on disk");
        return 500;
    }
    let _ = prune_old_tag_caches(cache_dir_out[..], tag, MAX_CACHED_TAGS);
    return 200;
}

// Non-blocking asset resolution for the connect reactor:
// - 200: asset already cached on disk (serve locally)
// - 302: asset not cached yet; background worker started and redirect_url_out points to upstream CDN
// - 400/404/502: invalid or unknown asset
fn resolve_asset_nonblocking(tag: const u8[:], filename: const u8[:],
                             cache_dir_out: u8[>..]&, rel_path_out: u8[>..]&,
                             redirect_url_out: u8[>..]&, err: u8[>..]&) -> i32 {
    cache_dir_out.clear();
    rel_path_out.clear();
    redirect_url_out.clear();
    err.clear();
    if !is_safe_segment(tag, 48) || !is_safe_segment(filename, 128) {
        err.append("invalid tag or asset name");
        return 400;
    }
    resolve_cache_dir(cache_dir_out);
    format(rel_path_out, tag, "/", filename);
    let full_path = str(cache_dir_out[..], "/", rel_path_out[..]);
    if stat_kind(full_path[..], false) == 1 && stat_size(full_path[..], false) > 0 {
        return 200;
    }

    // Look up upstream release URL from cached metadata without blocking the reactor on 45MB download.
    var raw: u8[>..] = [];
    if !load_or_refresh_upstream(cache_dir_out[..], false, raw, err) { return 502; }
    var tag_matches = false;
    var found_api: u8[>..] = [];
    var found_dl: u8[>..] = [];
    if !lookup_asset_in_upstream_json(raw[..], tag, filename, tag_matches, found_api, found_dl) {
        err.append("invalid upstream release JSON");
        return 502;
    }
    if found_dl.len > 0 {
        // Warm local cache asynchronously off the reactor thread for subsequent clients.
        enqueue_asset_cache(tag, filename);
        redirect_url_out.append(found_dl[..]);
        return 302;
    }
    if found_api.len == 0 {
        err.append("asset not found in release");
        return 404;
    }
    // Private repo fallback (no public browser_download_url): cache synchronously via token.
    return ensure_asset_cached(tag, filename, cache_dir_out, rel_path_out, err);
}
