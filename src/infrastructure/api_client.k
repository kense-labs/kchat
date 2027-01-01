// KChat Client Infrastructure Layer: Pure-K HTTP/HTTPS Client targeting kfik (/kchat/v1/*, /kchat/nav/*, /kchat/files/*).
// Built on K stdlib `http.client` (supports both HTTP/1.1 and native TLS 1.2/1.3 HTTPS).

namespace api_client;

import std;
import json;
import http.client;
import src.infrastructure.http_bridge;
import src.domain.json_codec;
import src.domain.push_registration;

struct StrItem {
    val: u8[..256] = "",
}

struct ApiClient {
    base_url:   u8[..512] = "",
    app_key:    u8[..128] = "",
    auth_token: u8[..512] = "",
}

root struct ServerSetting {
    app_key:    u8[..128]    = "",
    ws_servers: StrItem[>..] = [],
}

struct AuthResult {
    user_id:       u8[..128] = "",
    nickname:      u8[..128] = "",
    avatar:        u8[..512] = "",
    address:       u8[..64]  = "",
    authorization: u8[..512] = "",
    kchat_token:   u8[..512] = "",
}

struct WalletChallenge {
    challenge_id: u8[..64]  = "",
    poll_secret:  u8[..64]  = "",
    nonce:        u8[..64]  = "",
    message:      u8[..512] = "",
    connect_url:  u8[..512] = "",
}

struct UserItem {
    account: u8[..128] = "",
    outgoing: bool = false,
    role: i32 = 0,
    is_mute: bool = false,
    mute_until: i64 = 0,
    is_allow: bool = false,
    user_id:      u8[..128] = "",
    nickname:     u8[..128] = "",
    avatar:       u8[..512] = "",
    display_name: u8[..128] = "",
    greeting:     u8[..128] = "",
}

struct GroupFace {
    uid: u8[..128] = "",
    name: u8[..128] = "",
    photo: u8[..128] = "",
}

struct GroupItem {
    faces: GroupFace[..9] = [],
    group_id:       u8[..128] = "",
    group_name:     u8[..128] = "",
    group_portrait: u8[..512] = "",
    owner_id:       u8[..128] = "",
    announcement:   u8[..512] = "",
    is_mute:        bool      = false,
    member_count:   i64       = 0,
    my_role:        i32       = 0,
}

struct SessionItem {
    session_id:     u8[..64]  = "",
    device_id:      u8[..64]  = "",
    platform:       u8[..32]  = "",
    label:          u8[..128] = "",
    created_time:   i64       = 0,
    last_active_ms: i64       = 0,
    expires_time:   i64       = 0,
    is_current:     bool      = false,
}

struct MiniAppItem {
    app_id:   u8[..128] = "",
    app_name: u8[..128] = "",
    app_icon: u8[..512] = "",
    app_url:  u8[..512] = "",
}

struct UploadedFile {
    file_id: u8[..128] = "",
    url:     u8[..512] = "",
    size:    i64       = 0,
}

struct OnlineItem {
    user_id:   u8[..128] = "",
    is_online: bool      = false,
}

fn cpy128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 128 { 128 } else { src.len };
    dst.append(src[..n]);
}

fn cpy256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 256 { 256 } else { src.len };
    dst.append(src[..n]);
}

fn cpy512(dst: u8[..512]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 512 { 512 } else { src.len };
    dst.append(src[..n]);
}

fn make_str_item(s: const u8[:]) -> StrItem {
    var it = StrItem { .. };
    cpy256(it.val, s);
    return it;
}

fn make_client(base_url: const u8[:], app_key: const u8[:], auth_token: const u8[:]) -> ApiClient {
    var c = ApiClient { .. };
    var end = base_url.len;
    while end > 0 && base_url[end - 1] == '/' { end -= 1; }
    cpy512(c.base_url, base_url[..end]);
    cpy128(c.app_key, app_key);
    cpy512(c.auth_token, auth_token);
    return c;
}

fn do_http(c: const ApiClient&, method: const u8[:], path: const u8[:],
           content_type: const u8[:], body: const u8[:],
           extra_headers: const u8[:], resp_body: u8[>..]&, err: u8[>..]&) -> bool {
    resp_body.clear();
    err.clear();
    var req = http::Request { .. };
    req.method.clear(); req.method.append(method);
    req.url.clear();
    if starts_with(path, "http://") || starts_with(path, "https://") {
        req.url.append(path);
    } else {
        req.url.append(c.base_url[..]);
        req.url.append(path);
    }
    req.allow_private = true;
    req.connect_timeout_ms = 5000;
    let is_file_transfer = find(path, "/kchat/v1/attachments") >= 0 || find(path, "/kchat/files/") >= 0;
    req.timeout_ms = if is_file_transfer { 45000 } else { 10000 };
    // Attachment downloads return the original object and may be 50 MiB.
    // Keep ordinary API responses at the smaller defensive bound.
    req.max_response_bytes = if starts_with(path, "/kchat/v1/attachments") || starts_with(path, "/kchat/files/") {
        52428800
    } else { 1048576 };
    if content_type.len > 0 {
        req.headers.append("Content-Type: ");
        req.headers.append(content_type);
        req.headers.append("\r\n");
    }
    if c.app_key.len > 0 {
        req.headers.append("x-kchat-app: ");
        req.headers.append(c.app_key[..]);
        req.headers.append("\r\n");
    }
    if c.auth_token.len > 0 {
        req.headers.append("Authorization: ");
        req.headers.append(c.auth_token[..]);
        req.headers.append("\r\n");
    }
    if extra_headers.len > 0 {
        req.headers.append(extra_headers);
    }
    if body.len > 0 {
        req.body.append(body);
    }
    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    if !http_bridge::request(req, resp, herr) {
        err.append("HTTP ");
        err.append(method);
        err.push(' ');
        err.append(path);
        err.append(": ");
        err.append(herr[..]);
        return false;
    }
    if (resp.status == 403 || resp.status == 404 || resp.status == 409) &&
       (path == "/kchat/v1/auth/wallet/challenge" || path == "/kchat/v1/auth/wallet/poll" ||
        starts_with(path, "/kchat/v1/auth/wallet/poll?") ||
        starts_with(path, "/kchat/v1/auth/qr-login/")) {
        // Preserve only known admission errors. Never expose a poll secret in a UI error.
        let code = json_codec::body_i64(resp.body[..], "code", -1);
        if (code >= 18101 && code <= 18104) || (code >= 18110 && code <= 18115) {
            resp_body.append(resp.body[..]);
            let _ = json_codec::check_envelope(resp.body[..], err);
            return false;
        }
    }
    if resp.status < 200 || resp.status >= 300 {
        err.append("HTTP status ");
        format(err, resp.status);
        err.append(" on ");
        err.append(path);
        return false;
    }
    resp_body.append(resp.body[..]);
    return true;
}

fn get_envelope(c: const ApiClient&, path: const u8[:], body_out: u8[>..]&, err: u8[>..]&) -> bool {
    if !do_http(c, "GET", path, "", "", "", body_out, err) { return false; }
    return json_codec::check_envelope(body_out[..], err);
}

fn post_envelope(c: const ApiClient&, path: const u8[:], json_body: const u8[:], body_out: u8[>..]&, err: u8[>..]&) -> bool {
    if !do_http(c, "POST", path, "application/json", json_body, "", body_out, err) { return false; }
    return json_codec::check_envelope(body_out[..], err);
}

fn decode_push_reply(body: const u8[:], binding: bool, registration_id: u8[..24]&, err: u8[>..]&) -> bool {
    registration_id.clear();
    if !json_codec::check_envelope(body, err) { return false; }
    if !binding { return true; }
    var id: u8[>..] = [];
    if !json_codec::data_str(body, "registrationId", id) || !push_registration::valid_registration_id(id[..]) {
        err.append("Missing or invalid push registration ID");
        return false;
    }
    registration_id.append(id[..]);
    return true;
}

fn update_push_token(c: const ApiClient&, token: const u8[:], registration_id: u8[..24]&, err: u8[>..]&) -> bool {
    registration_id.clear();
    if token.len > 4096 || c.auth_token.len == 0 { return false; }
    let path = "/kchat/v1/push-tokens";
    var reply: u8[>..] = [];
    if token.len == 0 {
        return do_http(c, "DELETE", path, "", "", "", reply, err) &&
               decode_push_reply(reply[..], false, registration_id, err);
    }
    var payload: u8[>..] = [];
    payload.append("{\"platform\":\"android\",\"provider\":\"fcm\"");
    json_codec::jb_str(payload, "token", token, true);
    payload.push('}');
    return do_http(c, "POST", path, "application/json", payload[..], "", reply, err) &&
           decode_push_reply(reply[..], true, registration_id, err);
}

fn health_check(base_url: const u8[:], err: u8[>..]&) -> bool {
    let c = make_client(base_url, "", "");
    var body: u8[>..] = [];
    return do_http(c, "GET", "/health", "", "", "", body, err);
}

fn resolve_org(base_url: const u8[:], org_id: const u8[:], out: ServerSetting&, err: u8[>..]&) -> bool {
    out.app_key.clear();
    out.ws_servers.clear();
    let c = make_client(base_url, "", "");
    var path: u8[>..] = [];
    path.append("/kchat/v1/serverinfos?no=");
    path.append(org_id);
    var body: u8[>..] = [];
    if !get_envelope(c, path[..], body, err) { return false; }
    var plain: u8[>..] = [];
    if !json_codec::data_str(body[..], "server_info_plain", plain) || plain.len == 0 {
        err.clear();
        err.append("KChat is unavailable at this server address.");
        return false;
    }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(plain[..], nodes, dec);
    if perr.len > 0 || !root {
        err.clear();
        err.append("Invalid KChat server response.");
        return false;
    }
    var ak_tmp: u8[>..] = [];
    json_codec::j_str_def(root, "app_key", "", ak_tmp);
    cpy128(out.app_key, ak_tmp[..]);
    let arr = json::member(root, "ws_servers");
    if arr {
        json::each(arr) { elem =>
            let s, ok = json::as_string(elem);
            if ok && s.len > 0 {
                out.ws_servers.push(make_str_item(s));
            }
        };
    }
    return out.app_key.len > 0;
}

fn parse_auth_body(body: const u8[:], out: AuthResult&) -> bool {
    out = AuthResult { .. };
    var tmp: u8[>..] = [];
    if json_codec::data_str(body, "user_id", tmp) { cpy128(out.user_id, tmp[..]); }
    if json_codec::data_str(body, "nickname", tmp) { cpy128(out.nickname, tmp[..]); }
    if json_codec::data_str(body, "avatar", tmp) { cpy512(out.avatar, tmp[..]); }
    if json_codec::data_str(body, "address", tmp) {
        out.address.clear();
        let n = if tmp.len > 64 { 64 } else { tmp.len };
        out.address.append(tmp[..n]);
    }
    if json_codec::data_str(body, "authorization", tmp) { cpy512(out.authorization, tmp[..]); }
    if json_codec::data_str(body, "kchat_token", tmp) { cpy512(out.kchat_token, tmp[..]); }
    return out.user_id.len > 0 && out.kchat_token.len > 0;
}

fn wallet_challenge(c: const ApiClient&, out: WalletChallenge&, err: u8[>..]&) -> bool {
    out = WalletChallenge { .. };
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/auth/wallet/challenge", "{}", body, err) { return false; }
    var tmp: u8[>..] = [];
    if json_codec::data_str(body[..], "challenge_id", tmp) {
        let n = if tmp.len > 64 { 64 } else { tmp.len };
        out.challenge_id.append(tmp[..n]);
    }
    if json_codec::data_str(body[..], "poll_secret", tmp) {
        let n = if tmp.len > 64 { 64 } else { tmp.len };
        out.poll_secret.append(tmp[..n]);
    }
    if json_codec::data_str(body[..], "nonce", tmp) {
        let n = if tmp.len > 64 { 64 } else { tmp.len };
        out.nonce.append(tmp[..n]);
    }
    if json_codec::data_str(body[..], "message", tmp) { cpy512(out.message, tmp[..]); }
    if json_codec::data_str(body[..], "connect_url", tmp) { cpy512(out.connect_url, tmp[..]); }
    if out.challenge_id.len == 0 || out.message.len == 0 {
        err.clear(); err.append("invalid wallet challenge response");
        return false;
    }
    return true;
}

fn wallet_verify(c: const ApiClient&, challenge_id: const u8[:], address: const u8[:], signature: const u8[:], out: AuthResult&, err: u8[>..]&, device_id: const u8[:] = "", label: const u8[:] = "") -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "challenge_id", challenge_id, false);
    json_codec::jb_str(payload, "address", address, true);
    json_codec::jb_str(payload, "signature", signature, true);
    if device_id.len > 0 { json_codec::jb_str(payload, "device_id", device_id, true); }
    if label.len > 0 { json_codec::jb_str(payload, "label", label, true); }
    payload.push('}');
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/auth/wallet/verify", payload[..], body, err) { return false; }
    if !parse_auth_body(body[..], out) {
        err.clear(); err.append("missing session in wallet verify response");
        return false;
    }
    return true;
}

fn wallet_poll(c: const ApiClient&, challenge_id: const u8[:], poll_secret: const u8[:], status_out: u8[>..]&, out: AuthResult&, err: u8[>..]&, device_id: const u8[:] = "", platform: const u8[:] = "") -> bool {
    status_out.clear();
    out = AuthResult { .. };
    var body: u8[>..] = [];
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "challenge_id", challenge_id, false);
    json_codec::jb_str(payload, "poll_secret", poll_secret, true);
    if device_id.len > 0 { json_codec::jb_str(payload, "device_id", device_id, true); }
    if platform == "ios" || platform == "android" { json_codec::jb_str(payload, "platform", platform, true); }
    payload.push('}');
    if !post_envelope(c, "/kchat/v1/auth/wallet/poll", payload[..], body, err) {
        let code = json_codec::body_i64(body[..], "code", -1);
        if code == 18101 { status_out.append("login_closed"); }
        else if code == 18102 { status_out.append("registration_closed"); }
        else if code == 18103 { status_out.append("review_pending"); }
        else if code == 18104 { status_out.append("review_rejected"); }
        return status_out.len > 0;
    }
    if !json_codec::data_str(body[..], "status", status_out) {
        err.clear(); err.append("missing status in wallet poll response");
        return false;
    }
    if status_out[..] == "authorized" {
        return parse_auth_body(body[..], out);
    }
    return true;
}

fn qr_create(c: const ApiClient&, device_name: const u8[:], ticket_id: u8[>..]&, poll_secret: u8[>..]&,
             payload: u8[>..]&, origin: u8[>..]&, err: u8[>..]&) -> bool {
    ticket_id.clear(); poll_secret.clear(); payload.clear(); origin.clear();
    var body_json: u8[>..] = [];
    body_json.push('{');
    json_codec::jb_str(body_json, "device_name", device_name, false);
    body_json.push('}');
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/auth/qr-login/ticket", body_json[..], body, err) { return false; }
    let _ = json_codec::data_str(body[..], "ticket_id", ticket_id);
    let _ = json_codec::data_str(body[..], "poll_secret", poll_secret);
    let _ = json_codec::data_str(body[..], "qr_payload", payload);
    let _ = json_codec::data_str(body[..], "server_origin", origin);
    if ticket_id.len == 0 || poll_secret.len == 0 || payload.len == 0 {
        err.clear(); err.append("invalid qr login ticket response");
        return false;
    }
    return true;
}

fn qr_poll(c: const ApiClient&, ticket_id: const u8[:], poll_secret: const u8[:], cancel: bool,
           status_out: u8[>..]&, out: AuthResult&, err: u8[>..]&) -> bool {
    status_out.clear();
    out = AuthResult { .. };
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "ticket_id", ticket_id, false);
    json_codec::jb_str(payload, "poll_secret", poll_secret, true);
    if cancel { payload.append(",\"cancel\":true"); }
    payload.push('}');
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/auth/qr-login/poll", payload[..], body, err) { return false; }
    if !json_codec::data_str(body[..], "status", status_out) {
        err.clear(); err.append("missing status in qr login poll response");
        return false;
    }
    if status_out[..] == "authorized" { return parse_auth_body(body[..], out); }
    return true;
}

fn qr_scan(c: const ApiClient&, ticket_id: const u8[:], device_name: u8[>..]&, origin: u8[>..]&,
           expires_time: i64&, err: u8[>..]&) -> bool {
    device_name.clear(); origin.clear(); expires_time = 0;
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "ticket_id", ticket_id, false);
    payload.push('}');
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/auth/qr-login/scan", payload[..], body, err) { return false; }
    let _ = json_codec::data_str(body[..], "device_name", device_name);
    let _ = json_codec::data_str(body[..], "server_origin", origin);
    expires_time = json_codec::data_i64(body[..], "expires_time", 0);
    return true;
}

fn qr_authorize(c: const ApiClient&, ticket_id: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "ticket_id", ticket_id, false);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/auth/qr-login/authorize", payload[..], body, err);
}

fn qr_cancel(c: const ApiClient&, ticket_id: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "ticket_id", ticket_id, false);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/auth/qr-login/cancel", payload[..], body, err);
}

fn login(c: const ApiClient&, account: const u8[:], password: const u8[:], out: AuthResult&, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "account", account, false);
    json_codec::jb_str(payload, "password", password, true);
    payload.push('}');
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/login", payload[..], body, err) { return false; }
    if !parse_auth_body(body[..], out) {
        err.clear(); err.append("missing user_id or kchat_token in login response");
        return false;
    }
    return true;
}

fn register(c: const ApiClient&, account: const u8[:], password: const u8[:], out: AuthResult&, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "account", account, false);
    json_codec::jb_str(payload, "password", password, true);
    payload.push('}');
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/register", payload[..], body, err) { return false; }
    if !parse_auth_body(body[..], out) {
        err.clear(); err.append("missing user_id or kchat_token in register response");
        return false;
    }
    return true;
}

fn navigator_servers(c: const ApiClient&, kchat_token: const u8[:], out: StrItem[>..]&, err: u8[>..]&) -> bool {
    out.clear();
    var extra: u8[>..] = [];
    extra.append("x-kchat-app: "); extra.append(c.app_key[..]); extra.append("\r\n");
    extra.append("x-kchat-token: "); extra.append(kchat_token); extra.append("\r\n");
    var body: u8[>..] = [];
    if !do_http(c, "GET", "/kchat/nav/general", "", "", extra[..], body, err) { return false; }
    if !json_codec::check_envelope(body[..], err) { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body[..], nodes, dec);
    if perr.len > 0 || !root { return false; }
    let data = json::member(root, "data");
    if !data { return true; }
    let arr = json::member(data, "servers");
    if arr {
        json::each(arr) { elem =>
            let s, ok = json::as_string(elem);
            if ok && s.len > 0 {
                out.push(make_str_item(s));
            }
        };
    }
    return true;
}

fn update_profile(c: const ApiClient&, nickname: const u8[:], avatar: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "nickname", nickname, false);
    json_codec::jb_str(payload, "avatar", avatar, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/users/update", payload[..], body, err);
}

fn get_user_info(c: const ApiClient&, user_id: const u8[:], out: UserItem&, err: u8[>..]&) -> bool {
    out = UserItem { .. };
    var path: u8[>..] = [];
    path.append("/kchat/v1/users/info?user_id=");
    path.append(user_id);
    var body: u8[>..] = [];
    if !get_envelope(c, path[..], body, err) { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body[..], nodes, dec);
    if perr.len > 0 || !root { return false; }
    let data = json::member(root, "data");
    if !data { return false; }
    var tmp: u8[>..] = [];
    json_codec::j_str_def(data, "user_id", "", tmp); cpy128(out.user_id, tmp[..]);
    json_codec::j_str_def(data, "nickname", "", tmp); cpy128(out.nickname, tmp[..]);
    json_codec::j_str_def(data, "avatar", "", tmp); cpy512(out.avatar, tmp[..]);
    json_codec::j_str_def(data, "account", "", tmp); cpy128(out.account, tmp[..]);
    return out.user_id.len > 0;
}

fn get_user_settings(c: const ApiClient&, out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear();
    var body: u8[>..] = [];
    if !get_envelope(c, "/kchat/v1/users/settings/get", body, err) { return false; }
    out.append(body[..]);
    return true;
}

fn set_user_settings(c: const ApiClient&, settings_json: const u8[:], err: u8[>..]&) -> bool {
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/users/settings/set", settings_json, body, err);
}

fn block_user(c: const ApiClient&, user_id: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "user_id", user_id, false);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/users/block", payload[..], body, err);
}

fn unblock_user(c: const ApiClient&, user_id: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "user_id", user_id, false);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/users/unblock", payload[..], body, err);
}

fn list_blocked_users(c: const ApiClient&, out: UserItem[>..]&, err: u8[>..]&) -> bool {
    var body: u8[>..] = [];
    if !get_envelope(c, "/kchat/v1/users/blockusers/list", body, err) { return false; }
    parse_users_items(body[..], out);
    return true;
}

fn logout_server(c: const ApiClient&, err: u8[>..]&) -> bool {
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/auth/logout", "{}", body, err);
}

fn list_sessions(c: const ApiClient&, out: SessionItem[>..]&, err: u8[>..]&) -> bool {
    out.clear();
    var body: u8[>..] = [];
    if !get_envelope(c, "/kchat/v1/auth/sessions", body, err) { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body[..], nodes, dec);
    if perr.len > 0 || !root { return true; }
    let data = json::member(root, "data");
    if !data { return true; }
    let arr = json::member(data, "items");
    if !arr { return true; }
    json::each(arr) { elem =>
        var s = SessionItem { .. };
        var tmp: u8[>..] = [];
        json_codec::j_str_def(elem, "session_id", "", tmp);
        let n0 = if tmp.len > 64 { 64 } else { tmp.len }; s.session_id.append(tmp[..n0]);
        json_codec::j_str_def(elem, "device_id", "", tmp);
        let n1 = if tmp.len > 64 { 64 } else { tmp.len }; s.device_id.append(tmp[..n1]);
        json_codec::j_str_def(elem, "platform", "", tmp);
        let n2 = if tmp.len > 32 { 32 } else { tmp.len }; s.platform.append(tmp[..n2]);
        json_codec::j_str_def(elem, "label", "", tmp); cpy128(s.label, tmp[..]);
        s.created_time = json_codec::j_i64(elem, "created_time", 0);
        s.last_active_ms = json_codec::j_i64(elem, "last_active_ms", 0);
        s.expires_time = json_codec::j_i64(elem, "expires_time", 0);
        s.is_current = json_codec::j_bool(elem, "is_current", false);
        if s.session_id.len > 0 { out.push(s); }
    };
    return true;
}

fn revoke_session(c: const ApiClient&, session_id: const u8[:], others_only: bool, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "session_id", session_id, false);
    json_codec::jb_bool(payload, "others_only", others_only, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/auth/sessions/revoke", payload[..], body, err);
}

fn refresh_token(c: const ApiClient&, new_tok_out: u8[>..]&, err: u8[>..]&) -> bool {
    new_tok_out.clear();
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/auth/refresh", "{}", body, err) { return false; }
    return json_codec::data_str(body[..], "kchat_token", new_tok_out) && new_tok_out.len > 0;
}

fn update_password(c: const ApiClient&, old_pass: const u8[:], new_pass: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "password", old_pass, false);
    json_codec::jb_str(payload, "new_password", new_pass, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/users/updpass", payload[..], body, err);
}

fn parse_users_items(body: const u8[:], out: UserItem[>..]&) {
    out.clear();
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body, nodes, dec);
    if perr.len > 0 || !root { return; }
    let data = json::member(root, "data");
    if !data { return; }
    let arr = json::member(data, "items");
    if !arr { return; }
    json::each(arr) { elem =>
        var u = UserItem { .. };
        var tmp: u8[>..] = [];
        json_codec::j_str_def(elem, "user_id", "", tmp); cpy128(u.user_id, tmp[..]);
        json_codec::j_str_def(elem, "nickname", "", tmp); cpy128(u.nickname, tmp[..]);
        json_codec::j_str_def(elem, "avatar", "", tmp); cpy512(u.avatar, tmp[..]);
        json_codec::j_str_def(elem, "display_name", "", tmp); cpy128(u.display_name, tmp[..]);
        json_codec::j_str_def(elem,"account","",tmp); cpy128(u.account,tmp[..]);
        json_codec::j_str_def(elem,"greeting","",tmp); cpy128(u.greeting,tmp[..]);
        u.outgoing = json_codec::j_bool(elem,"outgoing",false);
        u.role = json_codec::j_i64(elem, "role", 0) as! i32;
        u.is_mute = json_codec::j_i64(elem, "is_mute", 0) != 0;
        u.mute_until = json_codec::j_i64(elem, "mute_until", 0);
        u.is_allow = json_codec::j_i64(elem, "is_allow", 0) != 0;
        if u.user_id.len > 0 { out.push(u); }
    };
}

fn search_users(c: const ApiClient&, keyword: const u8[:], out: UserItem[>..]&, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "keyword", keyword, false);
    payload.push('}');
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/users/search", payload[..], body, err) { return false; }
    parse_users_items(body[..], out);
    return true;
}

fn query_online_status(c: const ApiClient&, user_ids: const StrItem[:], out: OnlineItem[>..]&, err: u8[>..]&) -> bool {
    out.clear();
    if user_ids.len == 0 { return true; }
    var payload: u8[>..] = [];
    payload.append("{\"user_ids\":[");
    for i in user_ids.len {
        if i > 0 { payload.push(','); }
        json::format_string(payload, user_ids[i].val[..]);
    }
    payload.append("]}");
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/users/onlinestatus", payload[..], body, err) { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body[..], nodes, dec);
    if perr.len > 0 || !root { return true; }
    let data = json::member(root, "data");
    if !data { return true; }
    let arr = json::member(data, "items");
    if !arr { return true; }
    json::each(arr) { elem =>
        var it = OnlineItem { .. };
        var tmp: u8[>..] = [];
        json_codec::j_str_def(elem, "user_id", "", tmp); cpy128(it.user_id, tmp[..]);
        it.is_online = json_codec::j_bool(elem, "is_online", false);
        if it.user_id.len > 0 { out.push(it); }
    };
    return true;
}

fn list_friends(c: const ApiClient&, out: UserItem[>..]&, err: u8[>..]&) -> bool {
    var body: u8[>..] = [];
    if !get_envelope(c, "/kchat/v1/friends/list", body, err) { return false; }
    parse_users_items(body[..], out);
    return true;
}

fn list_requests(c: const ApiClient&, out: UserItem[>..]&, err: u8[>..]&) -> bool {
    var body: u8[>..] = [];
    if !get_envelope(c,"/kchat/v1/friends/applications",body,err) { return false; }
    parse_users_items(body[..],out);
    return true;
}

fn apply_friend(c: const ApiClient&, friend_id: const u8[:], err: u8[>..]&, greeting: const u8[:] = "") -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "friend_id", friend_id, false);
    if greeting.len > 0 { json_codec::jb_str(payload, "greeting", greeting, true); }
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/friends/apply", payload[..], body, err);
}

fn cancel_friend_apply(c: const ApiClient&, friend_id: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "friend_id", friend_id, false);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/friends/cancel", payload[..], body, err);
}

fn confirm_friend(c: const ApiClient&, sponsor_id: const u8[:], agree: bool, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "sponsor_id", sponsor_id, false);
    json_codec::jb_bool(payload, "is_agree", agree, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/friends/confirm", payload[..], body, err);
}

fn delete_friend(c: const ApiClient&, friend_id: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.append("{\"friend_ids\":[");
    json::format_string(payload, friend_id);
    payload.append("]}");
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/friends/del", payload[..], body, err);
}

fn set_friend_display_name(c: const ApiClient&, friend_id: const u8[:], display_name: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "friend_id", friend_id, false);
    json_codec::jb_str(payload, "friend_display_name", display_name, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/friends/setdisplayname", payload[..], body, err);
}

fn parse_group_node(node: json::Node?, out: GroupItem&) {
    out = GroupItem { .. };
    if !node { return; }
    var tmp: u8[>..] = [];
    json_codec::j_str_def(node, "group_id", "", tmp); cpy128(out.group_id, tmp[..]);
    json_codec::j_str_def(node, "group_name", "", tmp); cpy128(out.group_name, tmp[..]);
    json_codec::j_str_def(node, "group_portrait", "", tmp); cpy512(out.group_portrait, tmp[..]);
    json_codec::j_str_def(node, "owner_id", "", tmp); cpy128(out.owner_id, tmp[..]);
    json_codec::j_str_def(node, "announcement", "", tmp); cpy512(out.announcement, tmp[..]);
    out.is_mute = json_codec::j_i64(node, "is_mute", 0) != 0;
    out.member_count = json_codec::j_i64(node, "member_count", 0);
    out.my_role = json_codec::j_i64(node, "my_role", 0) as! i32;
    let faces = json::member(node,"faces");
    if faces {
        json::each(faces) { item =>
            var face = GroupFace { .. };
            json_codec::j_str_def(item,"id","",tmp); cpy128(face.uid,tmp[..]);
            json_codec::j_str_def(item,"name","",tmp); cpy128(face.name,tmp[..]);
            json_codec::j_str_def(item,"photo","",tmp); cpy128(face.photo,tmp[..]);
            if face.uid.len > 0 && out.faces.len < 9 { out.faces.push(face); }
        };
    }
}

fn create_group(c: const ApiClient&, group_name: const u8[:], member_ids: const StrItem[:], out: GroupItem&, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_name", group_name, false);
    payload.append(",\"member_ids\":[");
    for i in member_ids.len {
        if i > 0 { payload.push(','); }
        json::format_string(payload, member_ids[i].val[..]);
    }
    payload.append("]}");
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/groups/create", payload[..], body, err) { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body[..], nodes, dec);
    if perr.len > 0 || !root { return false; }
    parse_group_node(json::member(root, "data"), out);
    return out.group_id.len > 0;
}

fn list_my_groups(c: const ApiClient&, out: GroupItem[>..]&, err: u8[>..]&) -> bool {
    out.clear();
    var body: u8[>..] = [];
    if !get_envelope(c, "/kchat/v1/groups/mygroups", body, err) { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body[..], nodes, dec);
    if perr.len > 0 || !root { return false; }
    let data = json::member(root, "data");
    if !data { return false; }
    let arr = json::member(data, "items");
    if !arr { return false; }
    json::each(arr) { elem =>
        var g = GroupItem { .. };
        parse_group_node(elem, g);
        if g.group_id.len > 0 { out.push(g); }
    };
    return true;
}

fn get_group_info(c: const ApiClient&, group_id: const u8[:], out: GroupItem&, err: u8[>..]&) -> bool {
    var path: u8[>..] = [];
    path.append("/kchat/v1/groups/info?group_id=");
    path.append(group_id);
    var body: u8[>..] = [];
    if !get_envelope(c, path[..], body, err) { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body[..], nodes, dec);
    if perr.len > 0 || !root { return false; }
    parse_group_node(json::member(root, "data"), out);
    return out.group_id.len > 0;
}

fn list_group_members(c: const ApiClient&, group_id: const u8[:], out: UserItem[>..]&, err: u8[>..]&, keyword: const u8[:] = "") -> bool {
    var path: u8[>..] = [];
    path.append("/kchat/v1/groups/members/list?group_id=");
    path.append(group_id);
    if keyword.len > 0 {
        path.append("&keyword=");
        path.append(keyword);
    }
    var body: u8[>..] = [];
    if !get_envelope(c, path[..], body, err) { return false; }
    parse_users_items(body[..], out);
    return true;
}

fn set_member_mute(c: const ApiClient&, group_id: const u8[:], member_id: const u8[:], is_mute: bool, duration_sec: i64, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    json_codec::jb_str(payload, "member_id", member_id, true);
    json_codec::jb_i64(payload, "is_mute", if is_mute { 1 } else { 0 }, true);
    json_codec::jb_i64(payload, "duration_sec", duration_sec, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/groups/management/setmembermute", payload[..], body, err);
}

fn set_member_display_name(c: const ApiClient&, group_id: const u8[:], member_id: const u8[:], display_name: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    if member_id.len > 0 { json_codec::jb_str(payload, "member_id", member_id, true); }
    json_codec::jb_str(payload, "display_name", display_name, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/groups/members/setdisplayname", payload[..], body, err);
}

fn merge_forward(c: const ApiClient&, target_id: const u8[:], ch_type: i32, title: const u8[:], msg_ids: const StrItem[:], msg_id_out: u8[>..]&, err: u8[>..]&) -> bool {
    msg_id_out.clear();
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "target_id", target_id, false);
    json_codec::jb_i64(payload, "channel_type", ch_type, true);
    json_codec::jb_str(payload, "title", title, true);
    payload.append(",\"msg_ids\":[");
    for i in msg_ids.len {
        if i > 0 { payload.push(','); }
        json::format_string(payload, msg_ids[i].val[..]);
    }
    payload.append("]}");
    var body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/messages/merge_forward", payload[..], body, err) { return false; }
    let _ = json_codec::data_str(body[..], "msg_id", msg_id_out);
    return true;
}

fn invite_group_members(c: const ApiClient&, group_id: const u8[:], member_ids: const StrItem[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    payload.append(",\"member_ids\":[");
    for i in member_ids.len {
        if i > 0 { payload.push(','); }
        json::format_string(payload, member_ids[i].val[..]);
    }
    payload.append("]}");
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/groups/invite", payload[..], body, err);
}

fn quit_group(c: const ApiClient&, group_id: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/groups/quit", payload[..], body, err);
}

fn dissolve_group(c: const ApiClient&, group_id: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/groups/dissolve", payload[..], body, err);
}

fn update_group(c: const ApiClient&, group_id: const u8[:], group_name: const u8[:], group_portrait: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    json_codec::jb_str(payload, "group_name", group_name, true);
    json_codec::jb_str(payload, "group_portrait", group_portrait, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/groups/update", payload[..], body, err);
}

fn kick_group_member(c: const ApiClient&, group_id: const u8[:], member_id: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    json_codec::jb_str(payload, "member_id", member_id, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/groups/members/del", payload[..], body, err);
}

fn transfer_group_owner(c: const ApiClient&, group_id: const u8[:], owner_id: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    json_codec::jb_str(payload, "owner_id", owner_id, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/groups/management/chgowner", payload[..], body, err);
}

fn get_group_announcement(c: const ApiClient&, group_id: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    var role: i32 = -1;
    var muted = false;
    return group_settings(c,group_id,out,role,muted,err);
}

fn group_settings(c: const ApiClient&, group_id: const u8[:], out: u8[>..]&, role: i32&, muted: bool&, err: u8[>..]&) -> bool {
    out.clear();
    var path: u8[>..] = [];
    path.append("/kchat/v1/groups/getgrpannouncement?group_id=");
    path.append(group_id);
    var body: u8[>..] = [];
    if !get_envelope(c, path[..], body, err) { return false; }
    role = json_codec::data_i64(body[..], "my_role", -1) as! i32;
    muted = json_codec::data_i64(body[..], "is_mute", 0) != 0;
    let _ = json_codec::data_str(body[..], "content", out);
    return true;
}

fn set_group_announcement(c: const ApiClient&, group_id: const u8[:], content: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    json_codec::jb_str(payload, "content", content, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/groups/setgrpannouncement", payload[..], body, err);
}

fn set_group_mute(c: const ApiClient&, group_id: const u8[:], is_mute: bool, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    json_codec::jb_i64(payload, "is_mute", if is_mute { 1 } else { 0 }, true);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/groups/management/setmute", payload[..], body, err);
}

fn set_group_admin(c: const ApiClient&, group_id: const u8[:], user_id: const u8[:], add: bool, err: u8[>..]&) -> bool {
    let path = if add { "/kchat/v1/groups/management/administrators/add" } else { "/kchat/v1/groups/management/administrators/del" };
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "group_id", group_id, false);
    payload.append(",\"admin_ids\":[");
    json::format_string(payload, user_id);
    payload.append("]}");
    var body: u8[>..] = [];
    return post_envelope(c, path, payload[..], body, err);
}

fn list_applications(c: const ApiClient&, out: MiniAppItem[>..]&, err: u8[>..]&) -> bool {
    out.clear();
    var body: u8[>..] = [];
    if !get_envelope(c, "/kchat/v1/applications/list", body, err) { return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(body[..], nodes, dec);
    if perr.len > 0 || !root { return true; }
    let data = json::member(root, "data");
    if !data { return true; }
    let arr = json::member(data, "items");
    if !arr { return true; }
    json::each(arr) { elem =>
        var a = MiniAppItem { .. };
        var tmp: u8[>..] = [];
        json_codec::j_str_def(elem, "app_id", "", tmp); cpy128(a.app_id, tmp[..]);
        json_codec::j_str_def(elem, "app_name", "", tmp); cpy128(a.app_name, tmp[..]);
        json_codec::j_str_def(elem, "app_icon", "", tmp); cpy512(a.app_icon, tmp[..]);
        json_codec::j_str_def(elem, "app_url", "", tmp); cpy512(a.app_url, tmp[..]);
        if a.app_name.len > 0 { out.push(a); }
    };
    return true;
}

fn submit_feedback(c: const ApiClient&, content: const u8[:], err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "content", content, false);
    payload.push('}');
    var body: u8[>..] = [];
    return post_envelope(c, "/kchat/v1/feedbacks/add", payload[..], body, err);
}

fn upload_file(c: const ApiClient&, bytes: const u8[:], out: UploadedFile&, err: u8[>..]&) -> bool {
    out = UploadedFile { size: bytes.len, .. };
    var cred_body: u8[>..] = [];
    if !post_envelope(c, "/kchat/v1/file_cred", "{\"file_type\":1}", cred_body, err) { return false; }
    var upload_url: u8[>..] = [];
    if !json_codec::data_str(cred_body[..], "upload_url", upload_url) || upload_url.len == 0 {
        err.clear(); err.append("missing upload_url");
        return false;
    }
    var up_body: u8[>..] = [];
    if !do_http(c, "POST", upload_url[..], "application/octet-stream", bytes, "", up_body, err) { return false; }
    if !json_codec::check_envelope(up_body[..], err) { return false; }
    var fid: u8[>..] = [];
    if json_codec::data_str(up_body[..], "file_id", fid) { cpy128(out.file_id, fid[..]); }
    var rel_url: u8[>..] = [];
    let _ = json_codec::data_str(up_body[..], "url", rel_url);
    if starts_with(rel_url[..], "http://") || starts_with(rel_url[..], "https://") {
        cpy512(out.url, rel_url[..]);
    } else if rel_url.len > 0 {
        var full: u8[>..] = [];
        full.append(c.base_url[..]);
        full.append(rel_url[..]);
        cpy512(out.url, full[..]);
    }
    return true;
}

// ---- Crypto Red Packet & Transfer API (/kchat/v1/pay/*) ----

fn pay_wallet_raw(c: const ApiClient&, body_out: u8[>..]&, err: u8[>..]&) -> bool {
    return get_envelope(c, "/kchat/v1/pay/wallet", body_out, err);
}

// Conditional GET /kchat/v1/pay/wallet with If-None-Match / ETag (0-byte 304 fast-path).
fn pay_wallet_conditional(c: const ApiClient&, if_none_match: const u8[:],
                          body_out: u8[>..]&, etag_out: u8[>..]&,
                          not_modified_out: bool&, err: u8[>..]&) -> bool {
    body_out.clear();
    etag_out.clear();
    not_modified_out = false;
    err.clear();
    var req = http::Request { .. };
    req.method.clear(); req.method.append("GET");
    req.url.clear();
    req.url.append(c.base_url[..]);
    req.url.append("/kchat/v1/pay/wallet");
    req.allow_private = true;
    req.connect_timeout_ms = 5000;
    req.timeout_ms = 10000;
    req.max_response_bytes = 1048576;
    if c.app_key.len > 0 {
        req.headers.append("x-kchat-app: ");
        req.headers.append(c.app_key[..]);
        req.headers.append("\r\n");
    }
    if c.auth_token.len > 0 {
        req.headers.append("Authorization: ");
        req.headers.append(c.auth_token[..]);
        req.headers.append("\r\n");
    }
    if if_none_match.len > 0 {
        req.headers.append("If-None-Match: ");
        req.headers.append(if_none_match);
        req.headers.append("\r\n");
    }
    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    if !http_bridge::request(req, resp, herr) {
        err.append("HTTP GET /kchat/v1/pay/wallet: ");
        err.append(herr[..]);
        return false;
    }
    http_bridge::extract_header_ci(resp.headers_raw[..], "etag", etag_out);
    if resp.status == 304 {
        not_modified_out = true;
        return true;
    }
    if resp.status < 200 || resp.status >= 300 {
        err.append("HTTP status ");
        format(err, resp.status);
        err.append(" on /kchat/v1/pay/wallet");
        return false;
    }
    body_out.append(resp.body[..]);
    return json_codec::check_envelope(body_out[..], err);
}

fn pay_faucet_raw(c: const ApiClient&, asset_code: const u8[:], amount_minor: i64, body_out: u8[>..]&, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "asset", asset_code, false);
    json_codec::jb_i64(payload, "amount_minor", amount_minor, true);
    payload.push('}');
    return post_envelope(c, "/kchat/v1/pay/faucet", payload[..], body_out, err);
}

fn pay_create_transfer_raw(c: const ApiClient&, recipient_id: const u8[:], asset_code: const u8[:],
                           amount_minor: i64, memo: const u8[:], client_tx_id: const u8[:],
                           nonce: const u8[:], signature: const u8[:], ttl_ms: i64,
                           body_out: u8[>..]&, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "recipient_id", recipient_id, false);
    json_codec::jb_str(payload, "asset", asset_code, true);
    json_codec::jb_i64(payload, "amount_minor", amount_minor, true);
    json_codec::jb_str(payload, "memo", memo, true);
    json_codec::jb_str(payload, "client_tx_id", client_tx_id, true);
    json_codec::jb_str(payload, "nonce", nonce, true);
    json_codec::jb_str(payload, "signature", signature, true);
    if ttl_ms > 0 { json_codec::jb_i64(payload, "ttl_ms", ttl_ms, true); }
    payload.push('}');
    return post_envelope(c, "/kchat/v1/pay/transfers", payload[..], body_out, err);
}

fn pay_get_transfer_raw(c: const ApiClient&, transfer_id: const u8[:], body_out: u8[>..]&, err: u8[>..]&) -> bool {
    let path = str("/kchat/v1/pay/transfers/", transfer_id);
    return get_envelope(c, path[..], body_out, err);
}

fn pay_settle_transfer_raw(c: const ApiClient&, transfer_id: const u8[:], accept: bool, body_out: u8[>..]&, err: u8[>..]&) -> bool {
    let path = str("/kchat/v1/pay/transfers/", transfer_id, if accept { "/accept" } else { "/decline" });
    return post_envelope(c, path[..], "{}", body_out, err);
}

fn pay_create_red_packet_raw(c: const ApiClient&, target_id: const u8[:], channel_type: i32,
                             kind: i32, asset_code: const u8[:], total_minor: i64, total_count: i64,
                             greeting: const u8[:], client_tx_id: const u8[:],
                             nonce: const u8[:], signature: const u8[:], ttl_ms: i64,
                             body_out: u8[>..]&, err: u8[>..]&) -> bool {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "target_id", target_id, false);
    json_codec::jb_i64(payload, "channel_type", channel_type, true);
    json_codec::jb_i64(payload, "kind", kind, true);
    json_codec::jb_str(payload, "asset", asset_code, true);
    json_codec::jb_i64(payload, "total_minor", total_minor, true);
    json_codec::jb_i64(payload, "total_count", total_count, true);
    json_codec::jb_str(payload, "greeting", greeting, true);
    json_codec::jb_str(payload, "client_tx_id", client_tx_id, true);
    json_codec::jb_str(payload, "nonce", nonce, true);
    json_codec::jb_str(payload, "signature", signature, true);
    if ttl_ms > 0 { json_codec::jb_i64(payload, "ttl_ms", ttl_ms, true); }
    payload.push('}');
    return post_envelope(c, "/kchat/v1/pay/red-packets", payload[..], body_out, err);
}

fn pay_get_red_packet_raw(c: const ApiClient&, packet_id: const u8[:], body_out: u8[>..]&, err: u8[>..]&) -> bool {
    let path = str("/kchat/v1/pay/red-packets/", packet_id);
    return get_envelope(c, path[..], body_out, err);
}

fn pay_claim_red_packet_raw(c: const ApiClient&, packet_id: const u8[:], body_out: u8[>..]&, err: u8[>..]&) -> bool {
    let path = str("/kchat/v1/pay/red-packets/", packet_id, "/claim");
    return post_envelope(c, path[..], "{}", body_out, err);
}

fn pay_sweep_raw(c: const ApiClient&, body_out: u8[>..]&, err: u8[>..]&) -> bool {
    return post_envelope(c, "/kchat/v1/pay/sweep", "{}", body_out, err);
}
