// KChat Client Domain Layer: Pure SemVer comparison, GitHub Releases JSON parsing,
// 6-architecture platform asset matching, and SHA256SUMS manifest verification (Zero I/O).

namespace release_info;

import std;
import json;
import src.domain.json_codec;

const APP_VERSION     = "0.2.29";
const DEFAULT_REPO    = "kense-labs/kchat";
const DEFAULT_API_URL = "https://api.github.com/repos/kense-labs/kchat/releases/latest";
const MAX_NOTE_BYTES: i64 = 8192;

struct SemVer {
    major: i64     = 0,
    minor: i64     = 0,
    patch: i64     = 0,
    pre:   u8[..32] = "",
}

struct ReleaseCheck {
    current_version:      u8[..32]  = "",
    latest_version:       u8[..32]  = "",
    tag_name:             u8[..64]  = "",
    target:               u8[..32]  = "",
    has_update:           bool      = false,
    prerelease:           bool      = false,
    draft:                bool      = false,
    asset_name:           u8[..128] = "",
    asset_api_url:        u8[..256] = "",
    asset_browser_url:    u8[..256] = "",
    asset_size:           i64       = 0,
    checksum_api_url:     u8[..256] = "",
    checksum_browser_url: u8[..256] = "",
    html_url:             u8[..256] = "",
    notes:                u8[..8192] = "",
}

fn cpy32(dst: u8[..32]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 32 { 32 } else { src.len };
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy64(dst: u8[..64]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 64 { 64 } else { src.len };
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 128 { 128 } else { src.len };
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 256 { 256 } else { src.len };
    if n > 0 { dst.append(src[0..n]); }
}

fn note_limit(size: i64) -> i64
    requires nonnegative: size >= 0
    ensures bounded: result >= 0 && result <= MAX_NOTE_BYTES && result <= size
    ensures retain_content: result == size || result == MAX_NOTE_BYTES
{
    return if size > MAX_NOTE_BYTES { MAX_NOTE_BYTES } else { size };
}

fn copy_notes(dst: u8[..8192]&, src: const u8[:]) {
    dst.clear();
    var n = note_limit(src.len);
    // A fixed-capacity value crosses the update worker boundary. Keep a complete UTF-8 prefix.
    if n < src.len {
        while n > 0 && (src[n] & 0xc0) == 0x80 { n -= 1; }
        let line = rfind(src[..n], "\n");
        if line > n / 2 { n = line; }
    }
    if n > 0 { dst.append(src[0..n]); }
}

fn parse_uint_part(s: const u8[:], pos: i64&, out: i64&) -> bool {
    if pos >= s.len || s[pos] < '0' || s[pos] > '9' { return false; }
    var v: i64 = 0;
    var digits: i64 = 0;
    while pos < s.len && s[pos] >= '0' && s[pos] <= '9' {
        if digits >= 9 { return false; }
        v = v * 10 + (s[pos] - '0');
        pos += 1;
        digits += 1;
    }
    out = v;
    return true;
}

fn parse_semver(raw: const u8[:], out: SemVer&) -> bool {
    out = SemVer { .. };
    let t = trim(raw);
    if t.len == 0 { return false; }
    var pos: i64 = 0;
    if t[0] == 'v' || t[0] == 'V' { pos = 1; }
    var maj: i64 = 0;
    var min: i64 = 0;
    var pat: i64 = 0;
    if !parse_uint_part(t, pos, maj) { return false; }
    if pos >= t.len || t[pos] != '.' { return false; }
    pos += 1;
    if !parse_uint_part(t, pos, min) { return false; }
    if pos < t.len && t[pos] == '.' {
        pos += 1;
        if !parse_uint_part(t, pos, pat) { return false; }
    }
    if pos < t.len {
        if t[pos] == '-' {
            pos += 1;
            var end = pos;
            while end < t.len && t[end] != '+' { end += 1; }
            if end == pos { return false; }
            cpy32(out.pre, t[pos..end]);
            pos = end;
        }
        if pos < t.len && t[pos] != '+' { return false; }
    }
    out.major = maj;
    out.minor = min;
    out.patch = pat;
    return true;
}

fn compare_semver_core(amaj: i64, amin: i64, apat: i64, bmaj: i64, bmin: i64, bpat: i64) -> i32
    requires nonneg: amaj >= 0 && amin >= 0 && apat >= 0 && bmaj >= 0 && bmin >= 0 && bpat >= 0
    ensures ternary: result == -1 || result == 0 || result == 1
    ensures eq_zero: (amaj == bmaj && amin == bmin && apat == bpat) == (result == 0)
    ensures maj_lt: !(amaj < bmaj) || result == -1
    ensures maj_gt: !(amaj > bmaj) || result == 1
{
    if amaj != bmaj { return if amaj < bmaj { -1 } else { 1 }; }
    if amin != bmin { return if amin < bmin { -1 } else { 1 }; }
    if apat != bpat { return if apat < bpat { -1 } else { 1 }; }
    return 0;
}

fn clamp_download_pct(downloaded: i64, total: i64) -> i32
    requires valid: downloaded >= 0 && total >= 0 && downloaded <= 1073741824 && total <= 1073741824
    ensures bounded: result >= 0 && result <= 100
    ensures zero_total: total != 0 || result == 0
    ensures done_cap: total == 0 || downloaded < total || result == 100
{
    if total <= 0 || downloaded <= 0 { return 0; }
    if downloaded >= total { return 100; }
    let pct = (downloaded * 100) / total;
    if pct < 0 { return 0; }
    if pct > 100 { return 100; }
    return pct as! i32;
}

fn compare_semver(a: const SemVer&, b: const SemVer&) -> i32 {
    let core = compare_semver_core(a.major, a.minor, a.patch, b.major, b.minor, b.patch);
    if core != 0 { return core; }
    // Release > prerelease (SemVer 2.0)
    if a.pre.len == 0 && b.pre.len == 0 { return 0; }
    if a.pre.len == 0 && b.pre.len > 0 { return 1; }
    if a.pre.len > 0 && b.pre.len == 0 { return -1; }
    let lim = if a.pre.len < b.pre.len { a.pre.len } else { b.pre.len };
    for i in lim {
        if a.pre[i] != b.pre[i] { return if a.pre[i] < b.pre[i] { -1 } else { 1 }; }
    }
    if a.pre.len != b.pre.len { return if a.pre.len < b.pre.len { -1 } else { 1 }; }
    return 0;
}

fn is_newer_version(current: const u8[:], candidate: const u8[:]) -> bool {
    var ca = SemVer { .. };
    var cb = SemVer { .. };
    if !parse_semver(current, ca) || !parse_semver(candidate, cb) { return false; }
    return compare_semver(ca, cb) < 0;
}

fn normalize_target(os_name: const u8[:], arch_name: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var os_id: u8[..16] = "";
    if os_name == "macos" || os_name == "darwin" || os_name == "osx" { os_id.append("darwin"); }
    else if os_name == "linux" { os_id.append("linux"); }
    else if os_name == "windows" || os_name == "win32" || os_name == "win" { os_id.append("win32"); }
    else if os_name == "android" { os_id.append("android"); }
    else if os_name == "ios" || os_name == "iphoneos" { os_id.append("ios"); }
    else { return false; }

    var arch_id: u8[..16] = "";
    if os_id[..] == "android" {
        if arch_name == "arm64" || arch_name == "aarch64" || arch_name == "arm64-v8a" { arch_id.append("arm64"); }
        else if arch_name == "universal" || arch_name == "x86_64" || arch_name == "amd64" || arch_name == "x64" || arch_name == "armeabi-v7a" || arch_name == "x86" { arch_id.append("universal"); }
        else { return false; }
    } else if os_id[..] == "ios" {
        if arch_name == "arm64" || arch_name == "aarch64" || arch_name == "ios-arm64" || arch_name == "ios-sim" || arch_name == "simulator" { arch_id.append("arm64"); }
        else { return false; }
    } else {
        if arch_name == "arm64" || arch_name == "aarch64" { arch_id.append("arm64"); }
        else if arch_name == "x86_64" || arch_name == "amd64" || arch_name == "x64" { arch_id.append("x64"); }
        else { return false; }
    }

    out.append(os_id[..]);
    out.push('-');
    out.append(arch_id[..]);
    return true;
}

fn expected_archive_suffix(target: const u8[:]) -> const u8[:] {
    if target == "darwin-arm64" { return "-darwin-arm64.tar.gz"; }
    if target == "darwin-x64" { return "-darwin-x64.tar.gz"; }
    if target == "linux-arm64" { return "-linux-arm64.tar.gz"; }
    if target == "linux-x64" { return "-linux-x64.tar.gz"; }
    if target == "win32-arm64" { return "-win32-arm64.zip"; }
    if target == "win32-x64" { return "-win32-x64.zip"; }
    if target == "android-arm64" { return "-android-arm64.apk"; }
    if target == "android-universal" { return "-android-universal.apk"; }
    if target == "ios-arm64" { return "-ios-iloader.ipa"; }
    return "";
}

fn fallback_archive_suffix(target: const u8[:]) -> const u8[:] {
    if target == "android-arm64" { return "-android-universal.apk"; }
    if target == "ios-arm64" { return "-ios.ipa"; }
    return "";
}

fn is_android_apk_asset(name: const u8[:]) -> bool {
    return ends_with(name, ".apk");
}

fn is_ios_ipa_asset(name: const u8[:]) -> bool {
    return ends_with(name, ".ipa");
}

fn is_mobile_package_asset(name: const u8[:]) -> bool {
    return ends_with(name, ".apk") || ends_with(name, ".ipa");
}

fn strip_v_prefix(tag: const u8[:]) -> const u8[:] {
    let t = trim(tag);
    if t.len > 1 && (t[0] == 'v' || t[0] == 'V') { return t[1..]; }
    return t;
}

fn parse_github_release(body: const u8[:], current_ver: const u8[:], target: const u8[:],
                        out: ReleaseCheck&, err: u8[>..]&) -> bool {
    out = ReleaseCheck { .. };
    err.clear();
    cpy32(out.current_version, strip_v_prefix(current_ver));
    cpy32(out.target, target);
    let suffix = expected_archive_suffix(target);
    if suffix.len == 0 {
        err.append("unsupported target platform: ");
        err.append(target);
        return false;
    }
    if body.len == 0 {
        err.append("empty GitHub release response");
        return false;
    }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root {
        err.append("invalid GitHub release JSON");
        return false;
    }
    var tag: u8[>..] = [];
    if !json_codec::j_str(root, "tag_name", tag) || tag.len == 0 {
        var msg: u8[>..] = [];
        if json_codec::j_str(root, "message", msg) && msg.len > 0 {
            err.append("GitHub API: ");
            err.append(msg[..]);
        } else {
            err.append("missing tag_name in GitHub release");
        }
        return false;
    }
    out.draft = json_codec::j_bool(root, "draft", false);
    out.prerelease = json_codec::j_bool(root, "prerelease", false);
    if out.draft {
        err.append("release is a draft");
        return false;
    }
    var sv = SemVer { .. };
    if !parse_semver(tag[..], sv) {
        err.append("invalid release version tag: ");
        err.append(tag[..]);
        return false;
    }
    cpy64(out.tag_name, tag[..]);
    cpy32(out.latest_version, strip_v_prefix(tag[..]));

    var hurl: u8[>..] = [];
    if json_codec::j_str(root, "html_url", hurl) { cpy256(out.html_url, hurl[..]); }
    var notes: u8[>..] = [];
    if json_codec::j_str(root, "body", notes) { copy_notes(out.notes, trim(notes[..])); }

    let assets = json::member(root, "assets");
    let fb_suffix = fallback_archive_suffix(target);
    var exact_matched = false;
    var fb_name: u8[..128] = "";
    var fb_aurl: u8[..256] = "";
    var fb_burl: u8[..256] = "";
    var fb_size: i64 = 0;
    if assets {
        var aname: u8[>..] = [];
        var aurl: u8[>..] = [];
        var burl: u8[>..] = [];
        json::each(assets) { item =>
            aname.clear(); aurl.clear(); burl.clear();
            if json_codec::j_str(item, "name", aname) {
                let _ = json_codec::j_str(item, "url", aurl);
                let _ = json_codec::j_str(item, "browser_download_url", burl);
                if aname[..] == "SHA256SUMS" {
                    cpy256(out.checksum_api_url, aurl[..]);
                    cpy256(out.checksum_browser_url, burl[..]);
                } else if ends_with(aname[..], suffix) && (starts_with(aname[..], "KChat-") || starts_with(aname[..], "kchat-")) {
                    exact_matched = true;
                    cpy128(out.asset_name, aname[..]);
                    cpy256(out.asset_api_url, aurl[..]);
                    cpy256(out.asset_browser_url, burl[..]);
                    out.asset_size = json_codec::j_i64(item, "size", 0);
                } else if !exact_matched && fb_suffix.len > 0 && ends_with(aname[..], fb_suffix) && (starts_with(aname[..], "KChat-") || starts_with(aname[..], "kchat-")) {
                    cpy128(fb_name, aname[..]);
                    cpy256(fb_aurl, aurl[..]);
                    cpy256(fb_burl, burl[..]);
                    fb_size = json_codec::j_i64(item, "size", 0);
                }
            }
        };
    }
    if !exact_matched && fb_name.len > 0 {
        out.asset_name = fb_name;
        out.asset_api_url = fb_aurl;
        out.asset_browser_url = fb_burl;
        out.asset_size = fb_size;
    }

    out.has_update = is_newer_version(out.current_version[..], out.latest_version[..]) &&
                     out.asset_name.len > 0 &&
                     (out.asset_browser_url.len > 0 || out.asset_api_url.len > 0);
    return true;
}

fn is_hex_byte(b: u8) -> bool
    ensures exact: result == ((b >= '0' && b <= '9') || (b >= 'a' && b <= 'f') || (b >= 'A' && b <= 'F'))
{
    return (b >= '0' && b <= '9') || (b >= 'a' && b <= 'f') || (b >= 'A' && b <= 'F');
}

// Parse standard `shasum -a 256` manifest (`<64-hex>  <filename>` or `<64-hex> *<filename>`).
fn lookup_sha256sum(manifest: const u8[:], filename: const u8[:], hex64_out: u8[>..]&) -> bool {
    hex64_out.clear();
    if manifest.len < 66 || filename.len == 0 { return false; }
    var pos: i64 = 0;
    while pos < manifest.len {
        var end = pos;
        while end < manifest.len && manifest[end] != '\n' { end += 1; }
        var le = end;
        if le > pos && manifest[le - 1] == '\r' { le -= 1; }
        let line = trim(manifest[pos..le]);
        if line.len > 65 {
            var ok_hex = true;
            for i in 64 {
                if !is_hex_byte(line[i]) { ok_hex = false; break; }
            }
            if ok_hex && (line[64] == ' ' || line[64] == '\t') {
                var fstart: i64 = 64;
                while fstart < line.len && (line[fstart] == ' ' || line[fstart] == '\t') { fstart += 1; }
                if fstart < line.len && line[fstart] == '*' { fstart += 1; }
                var fname = line[fstart..];
                if starts_with(fname, "./") { fname = fname[2..]; }
                if fname == filename {
                    for i in 64 {
                        let c = line[i];
                        if c >= 'A' && c <= 'F' { hex64_out.push(c + 32); } else { hex64_out.push(c); }
                    }
                    return true;
                }
            }
        }
        pos = end + 1;
    }
    return false;
}
