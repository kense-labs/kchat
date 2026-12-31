// KFS-backed object storage adapter for KChat attachments and file uploads.
// KFS exposes an S3-compatible API. The adapter keeps the S3 SigV4 client in
// this service so KFS remains a normal Git dependency and the KChat gateway
// keeps its existing HTTP stack. Local storage is accepted only when the
// operator explicitly selects it with KCHAT_STORAGE_BACKEND=local.
namespace kfs_store;

import std;
import os;
import crypto;
import hex;
import http.client;
import kboot_ddd;

// KChat accepts one attachment/file object up to 50 MiB end to end.
const MAX_OBJECT_BYTES: i64 = 52428800;

struct Store {
    enabled: bool = false,
    local: bool = false,
    endpoint: u8[..256] = "",
    bucket: u8[..128] = "",
    region: u8[..64] = "",
    local_root: u8[..4096] = "",
    access_key: u8[..128] = "",
    secret_key: u8[..256] = "",
}

var STORE = Store { .. };

fn init() -> bool {
    STORE = Store { .. };
    var mode: u8[>..] = [];
    let _ = env("KCHAT_STORAGE_BACKEND", mode);
    if trim(mode[..]) == "local" {
        var dir: u8[>..] = [];
        let _ = env("KCHAT_STORAGE_DIR", dir);
        if dir.len > 4096 { return false; }
        STORE.local_root.append(if dir.len > 0 { dir[..] } else { "data" });
        STORE.local = true;
        return true;
    }
    var endpoint: u8[>..] = [];
    var bucket: u8[>..] = [];
    var region: u8[>..] = [];
    var access: u8[>..] = [];
    var secret: u8[>..] = [];
    if !env("KCHAT_KFS_ENDPOINT", endpoint) || !env("KCHAT_KFS_BUCKET", bucket) ||
       !env("KCHAT_KFS_ACCESS_KEY", access) || !env("KCHAT_KFS_SECRET_KEY", secret) {
        return false;
    }
    let ep = trim(endpoint[..]);
    let bk = trim(bucket[..]);
    let ak = trim(access[..]);
    let sk = trim(secret[..]);
    let rg = if env("KCHAT_KFS_REGION", region) && trim(region[..]).len > 0 {
        trim(region[..])
    } else { "us-east-1" };
    if ep.len == 0 || bk.len == 0 || ak.len == 0 || sk.len == 0 ||
       !(starts_with(ep, "http://") || starts_with(ep, "https://")) ||
       ep.len > 256 || bk.len > 128 || rg.len > 64 || ak.len > 128 || sk.len > 256 {
        return false;
    }
    STORE.endpoint.append(ep);
    while STORE.endpoint.len > 0 && STORE.endpoint[STORE.endpoint.len - 1] == '/' {
        STORE.endpoint.pop();
    }
    STORE.bucket.append(bk);
    STORE.region.append(rg);
    STORE.access_key.append(ak);
    STORE.secret_key.append(sk);
    var host: u8[>..] = [];
    var port: i64 = 0;
    if !parse_endpoint(STORE.endpoint[..], host, port) || host.len == 0 || port <= 0 {
        STORE = Store { .. };
        return false;
    }
    STORE.enabled = true;
    return true;
}

fn enabled() -> bool { return STORE.enabled || STORE.local; }
fn using_kfs() -> bool { return STORE.enabled; }
fn using_local() -> bool { return STORE.local; }

fn local_directory(name: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if !STORE.local || STORE.local_root.len == 0 { return false; }
    format(out, STORE.local_root[..], "/", name);
    return true;
}

fn object_key(app: const u8[:], scope: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if app.len == 0 || scope.len == 0 || key.len == 0 { return false; }
    out.append("kchat/");
    hex::encode(out, app);
    out.push('/');
    hex::encode(out, scope);
    out.push('/');
    out.append(key);
    return true;
}

fn parse_endpoint(raw: const u8[:], host_out: u8[>..]&, port_out: i64&) -> bool {
    host_out.clear();
    port_out = 0;
    let tls = starts_with(raw, "https://");
    if !tls && !starts_with(raw, "http://") { return false; }
    let rest = if tls { raw[8..] } else { raw[7..] };
    let slash = find(rest, "/");
    let hostport = if slash < 0 { rest } else { rest[..slash] };
    if hostport.len == 0 || hostport.len > 192 { return false; }
    let colon = find(hostport, ":");
    if colon >= 0 {
        if colon == 0 || colon + 1 >= hostport.len { return false; }
        host_out.append(hostport[..colon]);
        let p, ok = parse_int(hostport[colon + 1..], 10);
        if !ok || p <= 0 || p > 65535 { host_out.clear(); return false; }
        port_out = p;
    } else {
        host_out.append(hostport);
        port_out = if tls { 443 } else { 80 };
    }
    var invalid = false;
    for c in host_out[..] {
        if c <= 32 || c == '\r' || c == '\n' { invalid = true; }
    }
    if invalid { host_out.clear(); return false; }
    return host_out.len > 0;
}

fn blocked_host(host: const u8[:]) -> bool {
    return host == "169.254.169.254" || host == "169.254.170.2" ||
           host == "metadata.google.internal" || host == "0.0.0.0" ||
           host == "::" || starts_with(host, "169.254.");
}

fn push_2d(out: u8[>..]&, v: i64) {
    out.push(('0' + ((v / 10) % 10)) as! u8);
    out.push(('0' + (v % 10)) as! u8);
}

fn push_4d(out: u8[>..]&, v: i64) {
    out.push(('0' + ((v / 1000) % 10)) as! u8);
    out.push(('0' + ((v / 100) % 10)) as! u8);
    out.push(('0' + ((v / 10) % 10)) as! u8);
    out.push(('0' + (v % 10)) as! u8);
}

fn civil_from_days(z_in: i64, y_out: i64&, m_out: i64&, d_out: i64&) {
    let z = z_in + 719468;
    let era = if z >= 0 { z / 146097 } else { (z - 146096) / 146097 };
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    y_out = y + (if m <= 2 { 1 } else { 0 });
    m_out = m;
    d_out = d;
}

fn amz_date(now_sec: i64, out: u8[>..]&) {
    out.clear();
    let days = if now_sec >= 0 { now_sec / 86400 } else { (now_sec - 86399) / 86400 };
    let rem = now_sec - days * 86400;
    var year: i64 = 1970;
    var month: i64 = 1;
    var day: i64 = 1;
    civil_from_days(days, year, month, day);
    push_4d(out, year);
    push_2d(out, month);
    push_2d(out, day);
    out.push('T');
    push_2d(out, rem / 3600);
    push_2d(out, (rem % 3600) / 60);
    push_2d(out, rem % 60);
    out.push('Z');
}

fn uri_encode_s3_key(key: const u8[:], out: u8[>..]&) {
    out.clear();
    let digits: const u8[:] = "0123456789ABCDEF";
    for c in key {
        let unreserved = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
                         (c >= '0' && c <= '9') || c == '-' || c == '_' ||
                         c == '.' || c == '~' || c == '/';
        if unreserved {
            out.push(c);
        } else {
            out.push('%');
            out.push(digits[((c as i64) >> 4) & 0xF]);
            out.push(digits[(c as i64) & 0xF]);
        }
    }
}

fn make_sigv4_headers(method: const u8[:], host: const u8[:], path: const u8[:],
                      body: const u8[:], content_type: const u8[:], out: u8[>..]&, create_only: bool = false) {
    out.clear();
    let payload_hash = crypto::sha256(body);
    var payload_hex: u8[>..] = [];
    hex::encode(payload_hex, payload_hash[..]);
    var date: u8[>..] = [];
    amz_date(kboot_ddd::now_sec(), date);
    let stamp = date[..8];
    var canonical: u8[>..] = [];
    let signed = if create_only { "host;if-none-match;x-amz-content-sha256;x-amz-date" }
                 else { "host;x-amz-content-sha256;x-amz-date" };
    format(canonical, method, "\n", path, "\n\nhost:", host);
    if create_only { canonical.append("\nif-none-match:*"); }
    format(canonical, "\nx-amz-content-sha256:", payload_hex[..],
           "\nx-amz-date:", date[..],
           "\n\n", signed, "\n", payload_hex[..]);
    let canonical_hash = crypto::sha256(canonical[..]);
    var canonical_hex: u8[>..] = [];
    hex::encode(canonical_hex, canonical_hash[..]);
    var scope: u8[>..] = [];
    format(scope, stamp, "/", STORE.region[..], "/s3/aws4_request");
    var string_to_sign: u8[>..] = [];
    format(string_to_sign, "AWS4-HMAC-SHA256\n", date[..], "\n", scope[..], "\n", canonical_hex[..]);
    var secret_prefix: u8[>..] = [];
    secret_prefix.append("AWS4");
    secret_prefix.append(STORE.secret_key[..]);
    let k_date = crypto::hmac_sha256(secret_prefix[..], stamp);
    let k_region = crypto::hmac_sha256(k_date[..], STORE.region[..]);
    let k_service = crypto::hmac_sha256(k_region[..], "s3");
    let k_signing = crypto::hmac_sha256(k_service[..], "aws4_request");
    let signature = crypto::hmac_sha256(k_signing[..], string_to_sign[..]);
    var signature_hex: u8[>..] = [];
    hex::encode(signature_hex, signature[..]);
    if content_type.len > 0 { format(out, "Content-Type: ", content_type, "\r\n"); }
    if create_only { out.append("If-None-Match: *\r\n"); }
    format(out, "Host: ", host, "\r\n",
           "x-amz-content-sha256: ", payload_hex[..], "\r\n",
           "x-amz-date: ", date[..], "\r\n",
           "Authorization: AWS4-HMAC-SHA256 Credential=", STORE.access_key[..], "/", scope[..],
           ", SignedHeaders=", signed, ", Signature=", signature_hex[..], "\r\n");
}

fn remote_request(method: const u8[:], key: const u8[:], body: const u8[:], content_type: const u8[:],
                  response_body: u8[>..]&, create_only: bool = false) -> i32 {
    response_body.clear();
    if !STORE.enabled || key.len == 0 || body.len > MAX_OBJECT_BYTES { return -1; }
    var host: u8[>..] = [];
    var port: i64 = 0;
    if !parse_endpoint(STORE.endpoint[..], host, port) || blocked_host(host[..]) { return -1; }
    var encoded_key: u8[>..] = [];
    uri_encode_s3_key(key, encoded_key);
    var url: u8[>..] = [];
    format(url, STORE.endpoint[..], "/", STORE.bucket[..], "/", encoded_key[..]);
    let scheme_end = if starts_with(url[..], "https://") { 8 } else { 7 };
    let path_start = find(url[scheme_end..], "/");
    if path_start < 0 { return -1; }
    var path: u8[>..] = [];
    path.append(url[scheme_end + path_start..]);
    var host_header: u8[>..] = [];
    let default_port = (starts_with(STORE.endpoint[..], "http://") && port == 80) ||
                       (starts_with(STORE.endpoint[..], "https://") && port == 443);
    if default_port { host_header.append(host[..]); }
    else { format(host_header, host[..], ":", port); }
    var headers: u8[>..] = [];
    make_sigv4_headers(method, host_header[..], path[..], body, content_type, headers, create_only);

    var req = http::Request { .. };
    req.method.clear();
    req.method.append(method);
    req.url.append(url[..]);
    req.allow_private = true;
    req.connect_timeout_ms = 5000;
    req.timeout_ms = 15000;
    req.max_response_bytes = MAX_OBJECT_BYTES;
    req.headers.append(headers[..]);
    if body.len > 0 { req.body.append(body); }
    var resp = http::Response { .. };
    var err: u8[>..] = [];
    if !http::request(req, resp, err) { return -1; }
    response_body.append(resp.body[..]);
    return resp.status;
}

fn valid_object_size(size: i64) -> bool
    ensures accepted: result == (size > 0 && size <= MAX_OBJECT_BYTES)
{
    return size > 0 && size <= MAX_OBJECT_BYTES;
}

fn put(app: const u8[:], scope: const u8[:], key: const u8[:], bytes: const u8[:], content_type: const u8[:]) -> bool {
    if !STORE.enabled || !valid_object_size(bytes.len) { return false; }
    var obj: u8[>..] = [];
    if !object_key(app, scope, key, obj) { return false; }
    var response: u8[>..] = [];
    let status = remote_request("PUT", obj[..], bytes, content_type, response);
    return status >= 200 && status < 300;
}

fn get(app: const u8[:], scope: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if !STORE.enabled { return false; }
    var obj: u8[>..] = [];
    if !object_key(app, scope, key, obj) { return false; }
    let status = remote_request("GET", obj[..], "", "", out);
    return status >= 200 && status < 300;
}

fn put_attachment(app: const u8[:], sender: const u8[:], key: const u8[:], bytes: const u8[:]) -> bool {
    return put(app, sender, key, bytes, "application/octet-stream");
}

fn get_attachment(app: const u8[:], sender: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    return get(app, sender, key, out);
}

// Generic file IDs are immutable. Never drop the precondition, even on retry.
fn create_file(app: const u8[:], uploader: const u8[:], file_id: const u8[:], bytes: const u8[:]) -> i32 {
    var obj: u8[>..] = [];
    if !STORE.enabled || !valid_object_size(bytes.len) ||
       !object_key(app, str("file:", uploader), str("file:", file_id), obj) { return -1; }
    var response: u8[>..] = [];
    return remote_request("PUT", obj[..], bytes, "application/octet-stream", response, true);
}

fn get_file(app: const u8[:], uploader: const u8[:], file_id: const u8[:], out: u8[>..]&) -> bool {
    return get(app, str("file:", uploader), str("file:", file_id), out);
}
