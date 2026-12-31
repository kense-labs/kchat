// KChat Client Infrastructure Layer: GitHub Releases Updater.
// Fetches latest release metadata over HTTPS, downloads platform archive + SHA256SUMS
// (with safe cross-host Authorization stripping on 302 redirects for private repos),
// verifies SHA-256 + macOS codesign, performs atomic in-place replacement with automatic
// rollback on failure, and supports detached relaunch.

namespace updater;

import std;
import ffi;
import os;
import sync;
import time;
import crypto;
import hex;
import http.client;
import src.infrastructure.http_bridge;
import src.infrastructure.dictation;
import src.domain.release_info;

extern ptr fn fn_mobile_dl(fp: u64, up: u64, ul: i32, dp: u64, dl: i32, ap: u64, al: i32, max_b: i32) -> i32;

var g_target_override: u8[..32] = "";
var g_mobile_dl_fn:    u64      = 0;

fn set_target_override(t: const u8[:]) {
    release_info::cpy32(g_target_override, t);
}

fn set_mobile_download_fn(fp: u64) {
    g_mobile_dl_fn = fp;
}

struct UpdateApplyResult {
    ok:              bool      = false,
    new_version:     u8[..32]  = "",
    installed_path:  u8[..512] = "",
    staged_path:     u8[..512] = "",
    is_app_bundle:   bool      = false,
    sha256:          u8[..64]  = "",
    err:             u8[..256] = "",
}

fn cpy256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 256 { 256 } else { src.len };
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy512(dst: u8[..512]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 512 { 512 } else { src.len };
    if n > 0 { dst.append(src[0..n]); }
}

fn resolve_token(override_tok: const u8[:], out: u8[>..]&) {
    out.clear();
    if override_tok.len > 0 { out.append(override_tok); return; }
    if env("KCHAT_GITHUB_TOKEN", out) && out.len > 0 { return; }
    out.clear();
    if env("GITHUB_TOKEN", out) && out.len > 0 { return; }
    out.clear();
    if env("GH_TOKEN", out) && out.len > 0 { return; }
    out.clear();
}

fn normalize_feed_url(raw_url: const u8[:], out: u8[>..]&) {
    out.clear();
    let trimmed = trim(raw_url);
    if trimmed.len == 0 { return; }
    if find(trimmed, "/updates/") >= 0 || find(trimmed, "/releases/") >= 0 || ends_with(trimmed, ".json") {
        out.append(trimmed);
        return;
    }
    var n = trimmed.len;
    while n > 0 && trimmed[n - 1] == '/' { n -= 1; }
    out.append(trimmed[0..n]);
    out.append("/kchat/v1/updates/latest");
}

fn resolve_api_url(override_url: const u8[:], out: u8[>..]&) {
    out.clear();
    if override_url.len > 0 { normalize_feed_url(override_url, out); return; }
    var env_u: u8[>..] = [];
    if env("KCHAT_UPDATE_URL", env_u) && trim(env_u[..]).len > 0 {
        normalize_feed_url(env_u[..], out);
        return;
    }
    out.append(release_info::DEFAULT_API_URL);
}

fn is_github_url(u: const u8[:]) -> bool {
    var h: u8[>..] = [];
    url_host(u, h);
    let colon = find(h[..], ":");
    let host = if colon >= 0 { h[0..colon] } else { h[..] };
    return host == "api.github.com" || host == "github.com"
        || ends_with(host, ".github.com") || ends_with(host, ".githubusercontent.com");
}

fn resolve_current_version(override_ver: const u8[:], out: u8[>..]&) {
    out.clear();
    if override_ver.len > 0 { out.append(override_ver); return; }
    if env("KCHAT_CURRENT_VERSION", out) && out.len > 0 { return; }
    out.clear();
    out.append(release_info::APP_VERSION);
}

fn detect_host_target(out: u8[>..]&) -> bool {
    out.clear();
    var ov: u8[>..] = [];
    if env("KCHAT_TARGET_OVERRIDE", ov) && ov.len > 0 {
        out.append(ov[..]);
        return release_info::expected_archive_suffix(out[..]).len > 0;
    }
    if g_target_override.len > 0 {
        out.append(g_target_override[..]);
        return release_info::expected_archive_suffix(out[..]).len > 0;
    }
    var hos: u8[>..] = [];
    var harch: u8[>..] = [];
    if !host_os(hos) || !host_arch(harch) { return false; }
    return release_info::normalize_target(hos[..], harch[..], out);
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

// Perform HTTP(S) GET with manual redirect following (up to 5 hops).
// Strips Authorization and Accept headers automatically when redirected to a different host
// (required for GitHub private release asset 302 -> objects.githubusercontent.com presigned URLs).
fn http_get_bytes(url: const u8[:], accept: const u8[:], token: const u8[:], max_bytes: i64,
                  timeout_ms: i32, body_out: u8[>..]&, err: u8[>..]&) -> bool {
    body_out.clear();
    err.clear();
    if url.len == 0 {
        err.append("empty download URL");
        return false;
    }
    var cur_url: u8[>..] = [];
    cur_url.append(url);
    var orig_host: u8[>..] = [];
    url_host(url, orig_host);
    var cur_host: u8[>..] = [];
    var send_auth = token.len > 0;
    var cur_accept: u8[>..] = [];
    cur_accept.append(accept);

    for hop in 6 {
        let _ = hop;
        var req = http::Request { .. };
        req.method.clear(); req.method.append("GET");
        req.url.clear();
        if cur_url.len > 2040 {
            err.append("redirect URL exceeds 2040 bytes");
            return false;
        }
        req.url.append(cur_url[..]);
        req.allow_private = true;
        req.follow_redirects = false;
        req.use_env_proxy = true;
        req.connect_timeout_ms = 6000;
        req.timeout_ms = timeout_ms;
        req.max_response_bytes = max_bytes;
        req.headers.append("User-Agent: KChat/");
        req.headers.append(release_info::APP_VERSION);
        req.headers.append("\r\n");
        if cur_accept.len > 0 {
            req.headers.append("Accept: ");
            req.headers.append(cur_accept[..]);
            req.headers.append("\r\n");
        }
        if send_auth && token.len > 0 {
            req.headers.append("Authorization: Bearer ");
            req.headers.append(token);
            req.headers.append("\r\n");
        }
        var resp = http::Response { .. };
        var herr: u8[>..] = [];
        if !http_bridge::request(req, resp, herr) {
            err.append("HTTP GET failed: ");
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
        err.append("HTTP status ");
        format(err, resp.status);
        if resp.status == 404 && token.len == 0 && is_github_url(cur_url[..]) {
            err.append(" (GitHub private repo requires token; configure KChat update server)");
        }
        return false;
    }
    err.append("too many HTTP redirects");
    return false;
}

fn check_latest(out: release_info::ReleaseCheck&, err: u8[>..]&,
                current_ver_override: const u8[:] = "", api_url_override: const u8[:] = "",
                token_override: const u8[:] = "", fallback_url_override: const u8[:] = "") -> bool {
    out = release_info::ReleaseCheck { .. };
    err.clear();
    var target: u8[>..] = [];
    if !detect_host_target(target) {
        err.append("could not determine host OS/arch");
        return false;
    }
    var api_url: u8[>..] = [];
    resolve_api_url(api_url_override, api_url);
    var cur_ver: u8[>..] = [];
    resolve_current_version(current_ver_override, cur_ver);
    var tok: u8[>..] = [];
    resolve_token(token_override, tok);

    let gh_primary = is_github_url(api_url[..]);
    let primary_tok = if gh_primary { tok[..] } else { "" };
    let primary_accept = if gh_primary { "application/vnd.github+json" } else { "application/json" };

    var body: u8[>..] = [];
    if !http_get_bytes(api_url[..], primary_accept, primary_tok, 2097152, 15000, body, err) {
        if fallback_url_override.len > 0 {
            var fb_url: u8[>..] = [];
            normalize_feed_url(fallback_url_override, fb_url);
            if fb_url.len > 0 && fb_url[..] != api_url[..] {
                let fb_gh = is_github_url(fb_url[..]);
                let fb_tok = if fb_gh { tok[..] } else { "" };
                let fb_acc = if fb_gh { "application/vnd.github+json" } else { "application/json" };
                var fb_err: u8[>..] = [];
                body.clear();
                if http_get_bytes(fb_url[..], fb_acc, fb_tok, 2097152, 15000, body, fb_err) {
                    err.clear();
                    return release_info::parse_github_release(body[..], cur_ver[..], target[..], out, err);
                }
            }
        }
        // Fallback to direct public GitHub Releases if gateway feed failed and no explicit KCHAT_UPDATE_URL override
        var env_u: u8[>..] = [];
        let has_env_u = env("KCHAT_UPDATE_URL", env_u) && trim(env_u[..]).len > 0;
        if !gh_primary && !has_env_u {
            var fb_err: u8[>..] = [];
            body.clear();
            if http_get_bytes(release_info::DEFAULT_API_URL, "application/vnd.github+json", tok[..], 2097152, 15000, body, fb_err) {
                err.clear();
                return release_info::parse_github_release(body[..], cur_ver[..], target[..], out, err);
            }
        }
        return false;
    }
    return release_info::parse_github_release(body[..], cur_ver[..], target[..], out, err);
}

fn compute_sha256_hex(data: const u8[:], hex64_out: u8[>..]&) {
    hex64_out.clear();
    let dig = crypto::sha256(data);
    hex::encode(hex64_out, dig[..]);
}

// Perform streaming HTTP(S) GET in 32 KB chunks, invoking `OnProgress(downloaded, total, speed_bps)`
// every ~80ms and at completion so the desktop UI renders real byte-level download progress & speed.
fn http_get_stream_bytes<OnProgress>(url: const u8[:], accept: const u8[:], token: const u8[:],
                                     expected_total: i64, max_bytes: i64, timeout_ms: i32,
                                     body_out: u8[>..]&, err: u8[>..]&) -> bool {
    body_out.clear();
    err.clear();
    if url.len == 0 {
        err.append("empty download URL");
        return false;
    }
    if url.len > 2040 {
        err.append("download URL exceeds 2040 bytes");
        return false;
    }
    var req = http::Request { .. };
    req.method.clear(); req.method.append("GET");
    req.url.clear(); req.url.append(url);
    req.allow_private = true;
    req.follow_redirects = true;
    req.max_redirects = 5;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 6000;
    req.timeout_ms = timeout_ms;
    req.max_response_bytes = max_bytes;
    req.headers.append("User-Agent: KChat/");
    req.headers.append(release_info::APP_VERSION);
    req.headers.append("\r\n");
    if accept.len > 0 {
        req.headers.append("Accept: ");
        req.headers.append(accept);
        req.headers.append("\r\n");
    }
    if token.len > 0 {
        req.headers.append("Authorization: Bearer ");
        req.headers.append(token);
        req.headers.append("\r\n");
    }

    var stream = http::Stream { .. };
    var herr: u8[>..] = [];
    if !http::stream_start(req, sync::cancel_token_none(), 0, stream, herr) {
        err.append("HTTP stream failed: ");
        err.append(herr[..]);
        return false;
    }
    defer http::stream_close(stream);

    if stream.status < 200 || stream.status >= 300 {
        err.append("HTTP status ");
        format(err, stream.status);
        return false;
    }
    let total = if stream.content_length > 0 { stream.content_length } else { expected_total };
    if total > max_bytes {
        err.append("download size exceeds limit");
        return false;
    }
    let t0_ns = time::monotonic_ns();
    var last_emit_ns = t0_ns;
    OnProgress(0, total, 0);

    var chunk: u8[>..] = [];
    chunk.resize(32768, 0);
    let deadline_ns = if timeout_ms > 0 { t0_ns + (timeout_ms as i64) * 1000000 } else { 0 };
    loop {
        if deadline_ns > 0 && time::monotonic_ns() > deadline_ns {
            err.append("download timed out");
            return false;
        }
        let n = http::stream_read(stream, chunk[..], 5000);
        if n == 0 { break; }
        if n == -3 { continue; }
        if n < 0 {
            err.append("HTTP stream read error");
            return false;
        }
        if body_out.len + n > max_bytes {
            err.append("download exceeds max_bytes");
            return false;
        }
        body_out.append(chunk[0..n]);
        let now_ns = time::monotonic_ns();
        if now_ns - last_emit_ns >= 80000000 {
            let elapsed_ms = (now_ns - t0_ns) / 1000000;
            let bps = if elapsed_ms > 0 { (body_out.len * 1000) / elapsed_ms } else { 0 };
            let eff_tot = if total > body_out.len { total } else { body_out.len };
            OnProgress(body_out.len, eff_tot, bps);
            last_emit_ns = now_ns;
        }
    }
    let elapsed_ms = (time::monotonic_ns() - t0_ns) / 1000000;
    let final_bps = if elapsed_ms > 0 { (body_out.len * 1000) / elapsed_ms } else { 0 };
    let final_tot = if total > body_out.len { total } else { body_out.len };
    OnProgress(body_out.len, final_tot, final_bps);
    return true;
}

fn safe_package_name(name: const u8[:]) -> bool {
    if name.len == 0 || name.len > 128 || name == "." || name == ".." { return false; }
    for c in name {
        if c <= 32 || c >= 127 || c == '/' || c == 92 || c == ':' { return false; }
    }
    return true;
}

fn download_and_verify_progress<OnProgress>(rel: const release_info::ReleaseCheck&, stage_dir: const u8[:],
                                            archive_path_out: u8[>..]&, sha256_out: u8[>..]&, err: u8[>..]&,
                                            token_override: const u8[:] = "") -> bool {
    archive_path_out.clear();
    sha256_out.clear();
    err.clear();
    if !safe_package_name(rel.asset_name[..]) ||
       (!ends_with(rel.asset_name[..], ".zip") && !ends_with(rel.asset_name[..], ".tar.gz")) {
        err.append("release has no matching asset for target");
        return false;
    }
    if rel.checksum_api_url.len == 0 && rel.checksum_browser_url.len == 0 {
        err.append("desktop update requires SHA256SUMS");
        return false;
    }
    if !os::make_dir_all(stage_dir) {
        err.append("failed to create update staging directory");
        return false;
    }
    var tok: u8[>..] = [];
    resolve_token(token_override, tok);

    // 1. Require an exact manifest entry before downloading a desktop archive.
    var expected_sha: u8[>..] = [];
    {
        let chk_use_api = tok.len > 0 && rel.checksum_api_url.len > 0 && is_github_url(rel.checksum_api_url[..]);
        let chk_url = if chk_use_api { rel.checksum_api_url[..] }
            else if rel.checksum_browser_url.len > 0 { rel.checksum_browser_url[..] }
            else { rel.checksum_api_url[..] };
        let chk_tok = if is_github_url(chk_url) { tok[..] } else { "" };
        let chk_accept = if chk_use_api { "application/octet-stream" } else { "" };
        var chk_body: u8[>..] = [];
        if !http_get_bytes(chk_url, chk_accept, chk_tok, 262144, 15000, chk_body, err) {
            var e2: u8[>..] = [];
            e2.append("SHA256SUMS fetch failed: ");
            e2.append(err[..]);
            err.clear(); err.append(e2[..]);
            return false;
        }
        if !release_info::lookup_sha256sum(chk_body[..], rel.asset_name[..], expected_sha) || expected_sha.len != 64 {
            err.append("SHA256SUMS missing entry for ");
            err.append(rel.asset_name[..]);
            return false;
        }
    }

    // 2. Stream the platform archive in 32 KB chunks with real-time byte & speed progress
    let use_api = tok.len > 0 && rel.asset_api_url.len > 0 && is_github_url(rel.asset_api_url[..]);
    let dl_url = if use_api { rel.asset_api_url[..] }
        else if rel.asset_browser_url.len > 0 { rel.asset_browser_url[..] }
        else { rel.asset_api_url[..] };
    let dl_tok = if is_github_url(dl_url) { tok[..] } else { "" };
    let dl_accept = if use_api { "application/octet-stream" } else { "" };

    var archive_bytes: u8[>..] = [];
    let ok_stream = http_get_stream_bytes(dl_url, dl_accept, dl_tok, rel.asset_size, 67108864, 90000, archive_bytes, err) { dl, tot, bps =>
        OnProgress(dl, tot, bps);
    };
    if !ok_stream {
        var e2: u8[>..] = [];
        e2.append("archive download failed: ");
        e2.append(err[..]);
        err.clear(); err.append(e2[..]);
        return false;
    }
    if archive_bytes.len < 64 {
        err.append("downloaded update archive is unexpectedly small");
        return false;
    }

    // 3. Cryptographic SHA-256 verification (fail-closed)
    compute_sha256_hex(archive_bytes[..], sha256_out);
    if sha256_out[..] != expected_sha[..] {
        err.append("SHA-256 mismatch: expected ");
        err.append(expected_sha[0..12]);
        err.append(".. got ");
        err.append(sha256_out[0..12]);
        err.append("..");
        return false;
    }

    archive_path_out.append(stage_dir);
    if stage_dir.len > 0 && stage_dir[stage_dir.len - 1] != '/' { archive_path_out.push('/'); }
    archive_path_out.append(rel.asset_name[..]);
    if !os::write_file_atomic(archive_path_out[..], archive_bytes[..]) {
        err.append("failed to write verified archive to staging directory");
        return false;
    }
    return true;
}

fn download_and_verify(rel: const release_info::ReleaseCheck&, stage_dir: const u8[:],
                       archive_path_out: u8[>..]&, sha256_out: u8[>..]&, err: u8[>..]&,
                       token_override: const u8[:] = "") -> bool {
    return download_and_verify_progress(rel, stage_dir, archive_path_out, sha256_out, err, token_override) { dl, tot, bps =>
        let _ = dl; let _ = tot; let _ = bps;
    };
}

fn valid_mobile_file(bytes: i64, declared: i64) -> bool
    ensures bounded: !result || (bytes >= 64 && bytes <= 67108864)
    ensures expected_size: !result || declared == 0 || declared == bytes
    ensures accepted: bytes < 64 || bytes > 67108864 || (declared != 0 && declared != bytes) || result
{
    return bytes >= 64 && bytes <= 67108864 && (declared == 0 || declared == bytes);
}

fn mobile_package_matches(target: const u8[:], name: const u8[:]) -> bool {
    if !safe_package_name(name) { return false; }
    let ios = target == "ios-arm64";
    let android = target == "android-arm64" || target == "android-universal";
    if !ios && !android { return false; }
    let fallback = release_info::fallback_archive_suffix(target);
    return ends_with(name,release_info::expected_archive_suffix(target)) ||
        (fallback.len > 0 && ends_with(name,fallback));
}

// Both mobile platforms stage a verified file. Installation is a separate
// platform action, and iOS only offers the system share sheet.
fn download_and_verify_mobile(rel: const release_info::ReleaseCheck&, dest_dir: const u8[:],
                           package_path: u8[>..]&, sha256_out: u8[>..]&, err: u8[>..]&,
                           token_override: const u8[:] = "") -> bool {
    package_path.clear();
    var verified = false;
    defer { if !verified { package_path.clear(); sha256_out.clear(); } };
    sha256_out.clear();
    err.clear();
    if !mobile_package_matches(rel.target[..],rel.asset_name[..]) {
        err.append("release has no matching mobile package");
        return false;
    }
    if rel.checksum_api_url.len == 0 && rel.checksum_browser_url.len == 0 {
        err.append("mobile update requires SHA256SUMS");
        return false;
    }
    if dest_dir.len == 0 || dest_dir.len > 256 || !os::make_dir_all(dest_dir) {
        err.append("failed to create mobile update directory");
        return false;
    }
    package_path.append(dest_dir);
    if dest_dir.len > 0 && dest_dir[dest_dir.len - 1] != '/' { package_path.push('/'); }
    package_path.append(rel.asset_name[..]);

    var tok: u8[>..] = [];
    resolve_token(token_override, tok);

    // Require a matching manifest entry even when a download is cached.
    var expected_sha: u8[>..] = [];
    {
        let chk_use_api = tok.len > 0 && rel.checksum_api_url.len > 0 && is_github_url(rel.checksum_api_url[..]);
        let chk_url = if chk_use_api { rel.checksum_api_url[..] }
            else if rel.checksum_browser_url.len > 0 { rel.checksum_browser_url[..] }
            else { rel.checksum_api_url[..] };
        let chk_tok = if is_github_url(chk_url) { tok[..] } else { "" };
        let chk_accept = if chk_use_api { "application/octet-stream" } else { "" };
        var chk_body: u8[>..] = [];
        if !http_get_bytes(chk_url, chk_accept, chk_tok, 262144, 15000, chk_body, err) {
            var e2: u8[>..] = [];
            e2.append("SHA256SUMS fetch failed: ");
            e2.append(err[..]);
            err.clear(); err.append(e2[..]);
            return false;
        }
        if !release_info::lookup_sha256sum(chk_body[..], rel.asset_name[..], expected_sha) {
            err.append("SHA256SUMS missing entry for ");
            err.append(rel.asset_name[..]);
            return false;
        }
    }

    if expected_sha.len != 64 { err.append("invalid package checksum"); return false; }
    if valid_mobile_file(stat_size(package_path[..],false),rel.asset_size) {
        var cached: u8[>..] = [];
        if read_file(package_path[..],cached) && valid_mobile_file(cached.len,rel.asset_size) {
            compute_sha256_hex(cached[..], sha256_out);
            if sha256_out[..] == expected_sha[..] {
                verified = true;
                return true;
            }
            sha256_out.clear();
        }
    }

    // Stream to disk through the native host when available.
    let use_api = tok.len > 0 && rel.asset_api_url.len > 0 && is_github_url(rel.asset_api_url[..]);
    let dl_url = if use_api { rel.asset_api_url[..] }
        else if rel.asset_browser_url.len > 0 { rel.asset_browser_url[..] }
        else { rel.asset_api_url[..] };
    let dl_tok = if is_github_url(dl_url) { tok[..] } else { "" };
    if dl_url.len == 0 {
        err.append("empty mobile package download URL");
        return false;
    }

    if g_mobile_dl_fn != 0 && starts_with(dl_url, "https://") {
        var auth_hdr: u8[>..] = [];
        if dl_tok.len > 0 { auth_hdr.append("Bearer "); auth_hdr.append(dl_tok); }
        let dl_rc = fn_mobile_dl(
            g_mobile_dl_fn,
            ffi::slice_ptr(dl_url), dl_url.len as! i32,
            ffi::slice_ptr(package_path[..]), package_path.len as! i32,
            if auth_hdr.len > 0 { ffi::slice_ptr(auth_hdr[..]) } else { 0 }, auth_hdr.len as! i32,
            67108864
        );
        if dl_rc <= 0 {
            err.append("mobile package download failed");
            return false;
        }
    } else {
        let dl_accept = if use_api { "application/octet-stream" } else { "" };
        var package_bytes: u8[>..] = [];
        let ok_s = http_get_stream_bytes(dl_url, dl_accept, dl_tok, rel.asset_size, 67108864, 90000, package_bytes, err) { dl, tot, bps =>
            let _ = dl; let _ = tot; let _ = bps;
        };
        if !ok_s { return false; }
        if !os::write_file_atomic(package_path[..], package_bytes[..]) {
            err.append("failed to write mobile package file");
            return false;
        }
    }

    // 4. Fail-closed Pure-K SHA-256 verification of the on-disk package
    var disk_bytes: u8[>..] = [];
    if !valid_mobile_file(stat_size(package_path[..],false),rel.asset_size) ||
       !read_file(package_path[..],disk_bytes) || !valid_mobile_file(disk_bytes.len,rel.asset_size) {
        let _ = os::delete_file(package_path[..]);
        err.append("downloaded package is missing or truncated");
        return false;
    }
    compute_sha256_hex(disk_bytes[..], sha256_out);
    if sha256_out[..] != expected_sha[..] {
        let _ = os::delete_file(package_path[..]);
        err.append("package SHA-256 mismatch: expected ");
        err.append(expected_sha[0..12]);
        err.append(".. got ");
        err.append(sha256_out[0..12]);
        err.append("..");
        return false;
    }
    verified = true;
    return true;
}

fn push_arg(argv: u8[>..]&, s: const u8[:]) {
    argv.append(s);
    argv.push(0);
}

fn run_argv(argv: const u8[:], timeout_ms: i64) -> i32 {
    let pid = spawn(argv, "", "", timeout_ms);
    if pid < 0 { return -1; }
    let rc = wait(pid as u64);
    child_close(pid as u64);
    return rc;
}

// Detect whether an executable path lives inside a macOS `.app` bundle
// (`.../KChat.app/Contents/MacOS/kchat`) or is a standalone binary.
fn resolve_install_target(exe_path: const u8[:], target_out: u8[>..]&, is_app_bundle_out: bool&) -> bool {
    target_out.clear();
    is_app_bundle_out = false;
    if exe_path.len == 0 { return false; }
    var resolved: u8[>..] = [];
    if !realpath(exe_path, resolved) || resolved.len == 0 {
        resolved.clear();
        resolved.append(exe_path);
    }
    let marker = ".app/Contents/MacOS/";
    let idx = find(resolved[..], marker);
    if idx > 0 {
        target_out.append(resolved[0..idx + 4]); // ends with ".app"
        is_app_bundle_out = true;
        return true;
    }
    target_out.append(resolved[..]);
    return true;
}

fn detect_self_install_target(target_out: u8[>..]&, is_app_bundle_out: bool&) -> bool {
    var ov: u8[>..] = [];
    if env("KCHAT_INSTALL_TARGET", ov) && ov.len > 0 {
        target_out.clear();
        target_out.append(ov[..]);
        is_app_bundle_out = ends_with(ov[..], ".app");
        return true;
    }
    if arg_count() <= 0 { return false; }
    var a0: u8[>..] = [];
    arg(0, a0);
    return resolve_install_target(a0[..], target_out, is_app_bundle_out);
}

fn path_dir(path: const u8[:], out: u8[>..]&) {
    out.clear();
    var last: i64 = -1;
    for i in path.len {
        if path[i] == '/' || path[i] == '\\' { last = i; }
    }
    if last > 0 { out.append(path[0..last]); }
    else if last == 0 { out.push('/'); }
    else { out.push('.'); }
}

fn find_extracted_file(root_dir: const u8[:], name: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var direct: u8[>..] = [];
    direct.append(root_dir); direct.push('/'); direct.append(name);
    if stat_kind(direct[..], false) == 1 {
        out.append(direct[..]);
        return true;
    }
    // Check macOS .app/Contents/MacOS/<name>
    var app_bin: u8[>..] = [];
    app_bin.append(root_dir); app_bin.append("/KChat.app/Contents/MacOS/"); app_bin.append(name);
    if stat_kind(str(root_dir, "/KChat.app"), false) == 2 &&
       stat_kind(str(root_dir, "/KChat.app/Contents"), false) == 2 &&
       stat_kind(str(root_dir, "/KChat.app/Contents/MacOS"), false) == 2 &&
       stat_kind(app_bin[..], false) == 1 {
        out.append(app_bin[..]);
        return true;
    }
    // Check one level deep subdirectory (e.g. kchat-v0.2.1-linux-arm64/kchat or KChat-v0.2.1-win32-x64/kchat.exe)
    var entries: os::DirEntry[>..] = [];
    if os::read_dir(root_dir, entries) {
        for e in entries {
            if e.kind != 2 { continue; }
            var cand: u8[>..] = [];
            cand.append(root_dir); cand.push('/'); cand.append(e.name[..]); cand.push('/'); cand.append(name);
            if stat_kind(cand[..], false) == 1 {
                out.append(cand[..]);
                return true;
            }
        }
    }
    return false;
}

fn move_tree(src: const u8[:], dst: const u8[:]) -> bool {
    if os::rename_file(src, dst) { return true; }
    // Cross-volume fallback on POSIX (e.g. /tmp -> /Applications or external volume)
    var argv: u8[>..] = [];
    push_arg(argv, "/bin/mv");
    push_arg(argv, src);
    push_arg(argv, dst);
    argv.push(0);
    return run_argv(argv[..], 30000) == 0;
}

fn replace_single_binary(new_bin: const u8[:], dst_bin: const u8[:], is_win: bool, err: u8[>..]&) -> bool {
    var tmp_new: u8[>..] = [];
    tmp_new.append(dst_bin); tmp_new.append(".kchat_new");
    var bak: u8[>..] = [];
    bak.append(dst_bin); bak.append(".kchat_old");
    let _ = os::delete_file(tmp_new[..]);
    let _ = os::delete_file(bak[..]);
    if !os::copy_file(new_bin, tmp_new[..]) {
        err.append("failed to stage replacement binary beside target");
        return false;
    }
    if !is_win {
        let _ = chmod(tmp_new[..], 493); // 0755
    }
    let had_old = os::file_exists(dst_bin);
    if had_old {
        if !os::rename_file(dst_bin, bak[..]) {
            let _ = os::delete_file(tmp_new[..]);
            err.append("failed to back up existing binary");
            return false;
        }
    }
    if !os::rename_file(tmp_new[..], dst_bin) {
        if had_old { let _ = os::rename_file(bak[..], dst_bin); }
        let _ = os::delete_file(tmp_new[..]);
        err.append("failed to atomically replace binary (rolled back)");
        return false;
    }
    if had_old && !is_win {
        let _ = os::delete_file(bak[..]);
    }
    return true;
}

// Validate the model paired with the selected binary, never a file found by
// searching the archive independently. An extracted .app keeps it in Resources.
const KASR_SHA256 = "77e634e6b16298862169df056b9f279dc9d4fd13f982eccc4f690c86a35e1bdd";

fn valid_weight_file(kind: i32, size_bytes: i64) -> bool
    ensures regular: !result || kind == 1
    ensures exact_size: !result || size_bytes == 49852403
    ensures accepted: kind != 1 || size_bytes != 49852403 || result
{
    return kind == 1 && size_bytes == dictation::WEIGHT_BYTES;
}

fn read_weights(folder: const u8[:], bytes: u8[>..]&) -> bool {
    bytes.clear();
    if stat_kind(folder, false) != 2 { return false; }
    let file = str(folder, "/zh.tzf");
    if !valid_weight_file(stat_kind(file[..], false), stat_size(file[..], false)) ||
       !read_file(file[..], bytes) || bytes.len != dictation::WEIGHT_BYTES { return false; }
    var digest: u8[>..] = [];
    compute_sha256_hex(bytes[..], digest);
    return digest[..] == KASR_SHA256;
}

// The new model is published before the binary. Until the executable swap
// succeeds, retain the old model under a sibling name for rollback.
fn can_stage_weights(folder: i32, file: i32, backup: i32) -> bool
    ensures no_overwrite_backup: !result || backup == 0
    ensures allowed_targets: result == (backup == 0 && ((folder == 0 && file == 0) ||
                            (folder == 2 && (file == 0 || file == 1))))
{
    return backup == 0 && ((folder == 0 && file == 0) ||
                           (folder == 2 && (file == 0 || file == 1)));
}

fn replace_standalone(new_client: const u8[:], install_target: const u8[:], is_win: bool,
                      err: u8[>..]&) -> bool {
    var source: u8[>..] = [];
    path_dir(new_client, source);
    if ends_with(source[..], "/KChat.app/Contents/MacOS") {
        var contents: u8[>..] = [];
        path_dir(source[..], contents);
        source.clear();
        source.append(contents[..]);
        source.append("/Resources");
    }
    var bytes: u8[>..] = [];
    if stat_kind(source[..], false) != 2 || !read_weights(str(source[..], "/kasr"), bytes) {
        err.append("missing or invalid KASR weights (expected kasr/zh.tzf with matching SHA-256)");
        return false;
    }
    var base: u8[>..] = [];
    path_dir(install_target, base);
    let folder = str(base[..], "/kasr");
    let file = str(folder[..], "/zh.tzf");
    let backup = str(file[..], ".kchat_old");
    let folder_kind = stat_kind(folder[..], false);
    let file_kind = stat_kind(file[..], false);
    if !can_stage_weights(folder_kind, file_kind, stat_kind(backup[..], false)) {
        err.append("invalid KASR destination or previous rollback pending");
        return false;
    }
    if file_kind == 1 {
        var existing: u8[>..] = [];
        if read_weights(folder[..], existing) {
            return replace_single_binary(new_client, install_target, is_win, err);
        }
        if !os::rename_file(file[..], backup[..]) {
            err.append("failed to back up installed KASR weights");
            return false;
        }
    }
    let wrote = os::make_dir(folder[..]) && stat_kind(folder[..], false) == 2 &&
                os::write_file_atomic(file[..], bytes[..]);
    if wrote && replace_single_binary(new_client, install_target, is_win, err) {
        if file_kind == 1 { let _ = os::delete_file(backup[..]); }
        return true;
    }
    if !wrote { err.append("failed to install KASR weights"); }
    if file_kind == 1 {
        if !os::rename_file(backup[..], file[..]) { err.append("; KASR backup retained as zh.tzf.kchat_old"); }
    } else if wrote {
        let _ = os::delete_file(file[..]);
    }
    if folder_kind == 0 { let _ = os::delete_dir(folder[..]); }
    return false;
}

// Extract verified archive and atomically replace either a macOS `.app` bundle or standalone binary.
fn install_archive_in_place(archive_path: const u8[:], stage_dir: const u8[:],
                            install_target: const u8[:], is_app_bundle: bool,
                            err: u8[>..]&) -> bool {
    err.clear();
    if stat_kind(archive_path, false) != 1 {
        err.append("staged archive missing");
        return false;
    }
    var hos: u8[>..] = [];
    let is_win = host_os(hos) && hos[..] == "windows";

    var extract_dir: u8[>..] = [];
    extract_dir.append(stage_dir);
    if stage_dir.len > 0 && stage_dir[stage_dir.len - 1] != '/' { extract_dir.push('/'); }
    extract_dir.append("extracted");
    let _ = os::remove_dir_all(extract_dir[..]);
    if !os::make_dir_all(extract_dir[..]) {
        err.append("failed to create extraction directory");
        return false;
    }

    // 1. Extract archive without invoking a shell
    var argv: u8[>..] = [];
    if ends_with(archive_path, ".zip") {
        push_arg(argv, if is_win { "tar" } else { "/usr/bin/unzip" });
        if is_win {
            push_arg(argv, "-xf");
            push_arg(argv, archive_path);
            push_arg(argv, "-C");
            push_arg(argv, extract_dir[..]);
        } else {
            push_arg(argv, "-oq");
            push_arg(argv, archive_path);
            push_arg(argv, "-d");
            push_arg(argv, extract_dir[..]);
        }
    } else {
        push_arg(argv, if is_win { "tar" } else { "/usr/bin/tar" });
        push_arg(argv, "-xzf");
        push_arg(argv, archive_path);
        push_arg(argv, "-C");
        push_arg(argv, extract_dir[..]);
    }
    argv.push(0);
    if run_argv(argv[..], 60000) != 0 {
        err.append("failed to extract update archive");
        return false;
    }

    // 2. macOS `.app` bundle atomic swap with codesign verification & rollback
    if is_app_bundle {
        var new_app: u8[>..] = [];
        new_app.append(extract_dir[..]);
        new_app.append("/KChat.app");
        var new_exe: u8[>..] = [];
        new_exe.append(new_app[..]);
        new_exe.append("/Contents/MacOS/kchat");
        if !os::is_dir(new_app[..]) || !os::file_exists(new_exe[..]) {
            err.append("extracted archive does not contain valid KChat.app");
            return false;
        }
        var allow_unsigned: u8[>..] = [];
        let skip_sig = env("KCHAT_ALLOW_UNSIGNED_UPDATE", allow_unsigned) && allow_unsigned[..] == "1";
        // Bundle installation always uses the macOS verifier. K runtimes
        // report different host names for the same platform.
        if !skip_sig {
            var cs_argv: u8[>..] = [];
            push_arg(cs_argv, "/usr/bin/codesign");
            push_arg(cs_argv, "--verify");
            push_arg(cs_argv, "--deep");
            push_arg(cs_argv, "--strict");
            push_arg(cs_argv, new_app[..]);
            cs_argv.push(0);
            if run_argv(cs_argv[..], 30000) != 0 {
                err.append("codesign verification failed on downloaded KChat.app");
                return false;
            }
        }
        var bak_app: u8[>..] = [];
        bak_app.append(install_target);
        bak_app.append(".kchat_old");
        let _ = os::remove_dir_all(bak_app[..]);
        let had_app = os::is_dir(install_target);
        if had_app {
            if !move_tree(install_target, bak_app[..]) {
                err.append("failed to back up existing KChat.app (check write permission)");
                return false;
            }
        }
        if !move_tree(new_app[..], install_target) {
            if had_app { let _ = move_tree(bak_app[..], install_target); }
            err.append("failed to install new KChat.app (rolled back)");
            return false;
        }
        if had_app { let _ = os::remove_dir_all(bak_app[..]); }
        return true;
    }

    // 3. Standalone binary replacement (+ optional sibling kchat-server)
    let client_name = if is_win { "kchat.exe" } else { "kchat" };
    let server_name = if is_win { "kchat-server.exe" } else { "kchat-server" };
    var new_client: u8[>..] = [];
    if !find_extracted_file(extract_dir[..], client_name, new_client) {
        err.append("extracted archive missing ");
        err.append(client_name);
        return false;
    }
    if !replace_standalone(new_client[..], install_target, is_win, err) {
        return false;
    }
    var dst_dir: u8[>..] = [];
    path_dir(install_target, dst_dir);
    var sibling_srv: u8[>..] = [];
    sibling_srv.append(dst_dir[..]); sibling_srv.push('/'); sibling_srv.append(server_name);
    if os::file_exists(sibling_srv[..]) {
        var new_srv: u8[>..] = [];
        if find_extracted_file(extract_dir[..], server_name, new_srv) {
            var srv_err: u8[>..] = [];
            let _ = replace_single_binary(new_srv[..], sibling_srv[..], is_win, srv_err);
        }
    }
    return true;
}

// End-to-end download + SHA-256 verify + atomic in-place replacement.
fn apply_release(rel: const release_info::ReleaseCheck&, out: UpdateApplyResult&,
                 install_target_override: const u8[:] = "", is_app_override: i32 = -1,
                 token_override: const u8[:] = "") -> bool {
    out = UpdateApplyResult { .. };
    release_info::cpy32(out.new_version, rel.latest_version[..]);

    var target_path: u8[>..] = [];
    var is_app = false;
    if install_target_override.len > 0 {
        target_path.append(install_target_override);
        is_app = if is_app_override >= 0 { is_app_override != 0 } else { ends_with(install_target_override, ".app") };
    } else if !detect_self_install_target(target_path, is_app) {
        cpy256(out.err, "could not resolve current KChat install path");
        return false;
    }
    cpy512(out.installed_path, target_path[..]);
    out.is_app_bundle = is_app;

    var stage_dir: u8[>..] = [];
    if !os::create_temp_dir("kchat-upd-", stage_dir) {
        cpy256(out.err, "failed to create temp update directory");
        return false;
    }
    defer { let _ = os::remove_dir_all(stage_dir[..]); };

    var archive_path: u8[>..] = [];
    var sha_hex: u8[>..] = [];
    var err: u8[>..] = [];
    if !download_and_verify(rel, stage_dir[..], archive_path, sha_hex, err, token_override) {
        cpy256(out.err, err[..]);
        return false;
    }
    release_info::cpy64(out.sha256, sha_hex[..]);

    if !install_archive_in_place(archive_path[..], stage_dir[..], target_path[..], is_app, err) {
        cpy256(out.err, err[..]);
        return false;
    }
    out.ok = true;
    return true;
}

fn relaunch_installed(install_target: const u8[:], is_app_bundle: bool) -> bool {
    if install_target.len == 0 { return false; }
    var argv: u8[>..] = [];
    if is_app_bundle {
        push_arg(argv, "/usr/bin/open");
        push_arg(argv, "-n");
        push_arg(argv, install_target);
    } else {
        push_arg(argv, install_target);
    }
    argv.push(0);
    let h = proc_spawn_ex(argv[..], "", "", true, "", false, false);
    if h < 0 { return false; }
    proc_close(h);
    return true;
}
