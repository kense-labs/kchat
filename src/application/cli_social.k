// Authenticated social operations. The command dispatcher has already checked the
// top-level schema and confirmation. This adapter owns every path and wire key.
namespace cli_social;

import std;
import json;
import url;
import src.domain.cli_contract;
import src.domain.social_commands;
import src.domain.json_codec;
import src.domain.message;
import src.infrastructure.api_client;
import src.infrastructure.preferences;

fn field(root: json::Node?, key: const u8[:]) -> const u8[:] {
    let value, ok = json::as_string(json::member(root, key));
    if !ok { return ""; }
    return value;
}

fn put(body: u8[>..]&, key: const u8[:], value: const u8[:]) {
    json_codec::jb_str(body, key, value, body.len > 1);
}

fn put_id(body: u8[>..]&, key: const u8[:], value: const u8[:]) -> bool {
    if !social_commands::valid_id(value) { return false; }
    put(body, key, value);
    return true;
}

fn put_ids(body: u8[>..]&, key: const u8[:], ids: json::Node?) -> bool {
    guard ids else { return false; }
    json_codec::jb_key(body, key, body.len > 1);
    body.push('[');
    var item = ids.first;
    var comma = false;
    while item {
        let value, ok = json::as_string(item);
        if !ok || !social_commands::valid_id(value) { return false; }
        if comma { body.push(','); }
        json::format_string(body, value);
        comma = true;
        item .= item.next;
    }
    body.push(']');
    return true;
}

fn array_count(ids: json::Node?) -> i64 {
    guard ids else { return -1; }
    match ids.val {
        Arr a => { return a.count; },
        _ => { return -1; },
    }
}

fn one_id(body: u8[>..]&, key: const u8[:], value: const u8[:]) -> bool {
    if !social_commands::valid_id(value) { return false; }
    json_codec::jb_key(body, key, body.len > 1);
    body.push('[');
    json::format_string(body, value);
    body.push(']');
    return true;
}

fn query(path: u8[>..]&, value: const u8[:]) -> bool {
    if trim(value).len == 0 || value.len > 256 { return false; }
    url::percent_encode(value, path);
    return true;
}

// Only fields synchronized by the desktop client belong in the settings store.
// Never upload a local API key, server override, token or arbitrary JSON subtree.
fn setting_key(name: const u8[:]) -> const u8[:] {
    if name == "notifySound" { return "notify_sound"; }
    if name == "notifyDnd" { return "notify_dnd"; }
    if name == "notifyPreview" { return "notify_preview"; }
    if name == "notifyDockBadge" { return "notify_dock_badge"; }
    if name == "notifyMentionOnly" { return "notify_mention_only"; }
    if name == "notifySoundName" { return "notify_sound_name"; }
    if name == "modifiedReturn" { return "modified_return"; }
    if name == "dark" { return "dark"; }
    if name == "accent" { return "accent"; }
    if name == "themeMode" { return "theme_mode"; }
    if name == "fontSizeLevel" { return "font_size_level"; }
    if name == "compactDensity" { return "compact_density"; }
    return "";
}

fn settings_payload(settings: json::Node?, body: u8[>..]&) -> bool {
    guard settings else { return false; }
    match settings.val { Obj o => { if o.count > 12 { return false; } }, _ => { return false; }, }
    var item = settings.first;
    while item {
        let key = setting_key(item.key);
        if key.len == 0 { return false; }
        var prior = item.next;
        while prior {
            if prior.key == item.key { return false; }
            prior .= prior.next;
        }
        if key == "accent" || key == "theme_mode" || key == "font_size_level" {
            let v, ok = json::as_i64(item);
            let top = if key == "accent" { message::ACCENT_AMBER } else { 2 };
            if !ok || v < 0 || v > top { return false; }
            json_codec::jb_i64(body, key, v, body.len > 1);
        } else if key == "notify_sound_name" {
            let v, ok = json::as_string(item);
            if !ok || (v != "Glass" && v != "Pop" && v != "Tink" && v != "Ping") { return false; }
            put(body, key, v);
        } else {
            let v, ok = json::as_bool(item);
            if !ok { return false; }
            json_codec::jb_bool(body, key, v, body.len > 1);
        }
        item .= item.next;
    }
    return true;
}

fn profile_payload(root: json::Node?, group: bool, body: u8[>..]&) -> bool {
    let nickname = trim(field(root, if group { "groupName" } else { "nickname" }));
    let avatar = field(root, if group { "groupPortrait" } else { "avatar" });
    if nickname.len > 64 || (nickname.len == 0 && avatar.len == 0) { return false; }
    if avatar.len > 0 && !social_commands::valid_portrait(avatar) { return false; }
    if nickname.len > 0 { put(body, if group { "group_name" } else { "nickname" }, nickname); }
    if avatar.len > 0 { put(body, if group { "group_portrait" } else { "avatar" }, avatar); }
    return true;
}

fn group_request(name: const u8[:], root: json::Node?, path: u8[>..]&, body: u8[>..]&) -> bool {
    if name == "groups.list" { path.append("groups/mygroups"); return true; }
    if name == "groups.search" {
        path.append("groups/mygroups/search?keyword=");
        return query(path, field(root, "keyword"));
    }
    let gid = field(root, "groupId");
    if name != "groups.create" && !social_commands::valid_id(gid) { return false; }
    if name == "groups.get" || name == "groups.settings" || name == "groups.members" {
        if name == "groups.get" { path.append("groups/info?group_id="); }
        else if name == "groups.settings" { path.append("groups/getgrpannouncement?group_id="); }
        else { path.append("groups/members/list?group_id="); }
        url::percent_encode(gid, path);
        let keyword = field(root, "keyword");
        if name == "groups.members" && keyword.len > 0 {
            path.append("&keyword=");
            return query(path, keyword);
        }
        return true;
    }
    body.push('{');
    if name != "groups.create" { put(body, "group_id", gid); }
    if name == "groups.create" || name == "groups.invite" {
        let creating = name == "groups.create";
        let ids = json::member(root, "memberIds");
        if !social_commands::valid_members(array_count(ids), creating) { return false; }
        if creating {
            if trim(field(root, "groupName")).len == 0 || !profile_payload(root, true, body) { return false; }
            path.append("groups/create");
        } else { path.append("groups/invite"); }
        if !put_ids(body, "member_ids", ids) { return false; }
    } else if name == "groups.update" {
        path.append("groups/update");
        if !profile_payload(root, true, body) { return false; }
    } else if name == "groups.quit" { path.append("groups/quit"); }
    else if name == "groups.dissolve" { path.append("groups/dissolve"); }
    else if name == "groups.kick" {
        path.append("groups/members/del");
        if !put_id(body, "member_id", field(root, "memberId")) { return false; }
    } else if name == "groups.transfer" {
        path.append("groups/management/chgowner");
        if !put_id(body, "owner_id", field(root, "ownerId")) { return false; }
    } else if name == "groups.set-admin" {
        let add, ok = json::as_bool(json::member(root, "add"));
        if !ok { return false; }
        path.append(if add { "groups/management/administrators/add" } else { "groups/management/administrators/del" });
        if !one_id(body, "admin_ids", field(root, "userId")) { return false; }
    } else if name == "groups.set-mute" || name == "groups.mute-member" {
        let mute, ok = json::as_bool(json::member(root, "mute"));
        if !ok { return false; }
        json_codec::jb_i64(body, "is_mute", if mute { 1 } else { 0 }, true);
        if name == "groups.mute-member" {
            path.append("groups/management/setmembermute");
            if !put_id(body, "member_id", field(root, "memberId")) { return false; }
            let sec = json_codec::j_i64(root, "durationSec", 0);
            if !social_commands::valid_duration(mute, sec) { return false; }
            json_codec::jb_i64(body, "duration_sec", sec, true);
        } else { path.append("groups/management/setmute"); }
    } else if name == "groups.set-member-name" {
        path.append("groups/members/setdisplayname");
        let member = field(root, "memberId");
        if member.len > 0 && !put_id(body, "member_id", member) { return false; }
        let display = trim(field(root, "displayName"));
        if display.len > 48 { return false; }
        put(body, "display_name", display);
    } else if name == "groups.set-announcement" {
        path.append("groups/setgrpannouncement");
        let content = field(root, "content");
        if content.len > 512 { return false; }
        put(body, "content", content);
    } else { return false; }
    body.push('}');
    return true;
}

// GET has an empty body, including group searches. Read-only user searches
// use POST because the server expects JSON, independent of --confirm.
fn build_request(name: const u8[:], root: json::Node?, path: u8[>..]&, body: u8[>..]&) -> bool {
    path.clear();
    body.clear();
    path.append("/kchat/v1/");
    if starts_with(name, "groups.") { return group_request(name, root, path, body); }
    if name == "contacts.list" { path.append("friends/list"); return true; }
    if name == "contacts.requests" { path.append("friends/applications"); return true; }
    if name == "users.blocked" { path.append("users/blockusers/list"); return true; }
    if name == "settings.get" { path.append("users/settings/get"); return true; }
    if name == "sessions.list" { path.append("auth/sessions"); return true; }
    if name == "applications.list" { path.append("applications/list"); return true; }
    let uid = field(root, "userId");
    if name == "users.get" {
        path.append("users/info");
        if uid.len > 0 {
            if !social_commands::valid_id(uid) { return false; }
            path.append("?user_id=");
            url::percent_encode(uid, path);
        }
        return true;
    }
    body.push('{');
    if name == "users.update" {
        path.append("users/update");
        if !profile_payload(root, false, body) { return false; }
    } else if name == "users.search" {
        path.append("users/search");
        let keyword = trim(field(root, "keyword"));
        if keyword.len == 0 || keyword.len > 256 { return false; }
        put(body, "keyword", keyword);
    } else if name == "users.online" {
        path.append("users/onlinestatus");
        let ids = json::member(root, "userIds");
        if array_count(ids) <= 0 || !put_ids(body, "user_ids", ids) { return false; }
    } else if name == "users.block" || name == "users.unblock" {
        path.append(if name == "users.block" { "users/block" } else { "users/unblock" });
        if !put_id(body, "user_id", uid) { return false; }
    } else if name == "settings.set" {
        path.append("users/settings/set");
        if !settings_payload(json::member(root, "settings"), body) { return false; }
    } else if name == "contacts.delete" {
        path.append("friends/del");
        if !one_id(body, "friend_ids", uid) { return false; }
    } else if name == "contacts.confirm" {
        path.append("friends/confirm");
        let agree, ok = json::as_bool(json::member(root, "agree"));
        if !ok || !put_id(body, "sponsor_id", uid) { return false; }
        json_codec::jb_bool(body, "is_agree", agree, true);
    } else if name == "contacts.apply" || name == "contacts.cancel" || name == "contacts.set-name" {
        if !put_id(body, "friend_id", uid) { return false; }
        if name == "contacts.apply" {
            path.append("friends/apply");
            let greeting = trim(field(root, "greeting"));
            if greeting.len > 128 { return false; }
            if greeting.len > 0 { put(body, "greeting", greeting); }
        } else if name == "contacts.cancel" { path.append("friends/cancel"); }
        else {
            path.append("friends/setdisplayname");
            let display = trim(field(root, "displayName"));
            if display.len > 128 { return false; }
            put(body, "friend_display_name", display);
        }
    } else if name == "feedback.submit" {
        path.append("feedbacks/add");
        let clean = trim(field(root, "content"));
        if clean.len == 0 || clean.len > 2000 { return false; }
        put(body, "content", clean);
    } else if name == "sessions.revoke" || name == "sessions.revoke-others" {
        path.append("auth/sessions/revoke");
        let others = name == "sessions.revoke-others";
        json_codec::jb_bool(body, "others_only", others, false);
        let sid = field(root, "sessionId");
        if !others && (sid.len > 64 || !put_id(body, "session_id", sid)) { return false; }
    } else if name == "messages.merge-forward" {
        path.append("messages/merge_forward");
        let ct = json_codec::j_i64(root, "channelType", 0);
        let ids = json::member(root, "msgIds");
        if !social_commands::valid_merge(ct, array_count(ids)) { return false; }
        if !put_id(body, "target_id", field(root, "targetId")) { return false; }
        json_codec::jb_i64(body, "channel_type", ct, true);
        let title = field(root, "title");
        if title.len > 64 { return false; }
        if title.len > 0 { put(body, "title", title); }
        if !put_ids(body, "msg_ids", ids) { return false; }
    } else { return false; }
    body.push('}');
    return true;
}

// api_client stores origins in 512 bytes and http::Request stores complete
// URLs in 2048 bytes. Check both capacities before copying either slice.
fn fits_url(origin_len: i64, path_len: i64) -> bool
    ensures origin_capacity: !result || (origin_len > 0 && origin_len <= 512)
    ensures request_capacity: !result || (path_len > 0 && path_len <= 2048 - origin_len)
    ensures valid_request: origin_len <= 0 || origin_len > 512 || path_len <= 0 || path_len > 2048 - origin_len || result
{
    if origin_len <= 0 || origin_len > 512 { return false; }
    return path_len > 0 && path_len <= 2048 - origin_len;
}

fn execute(name: const u8[:], input: const u8[:], session: const preferences::SavedSession&, out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear();
    err.clear();
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, parse_err = json::parse(input, nodes, decoded);
    var path: u8[>..] = [];
    var body: u8[>..] = [];
    if parse_err.len > 0 || !root || !build_request(name, root, path, body) {
        err.append("Invalid arguments for social operation");
        return false;
    }
    if session.authorization.len == 0 || session.app_key.len == 0 || !fits_url(session.server_url.len, path.len) {
        err.append("Sign in first");
        return false;
    }
    let c = api_client::make_client(session.server_url[..], session.app_key[..], session.authorization[..]);
    var response: u8[>..] = [];
    var detail: u8[>..] = [];
    let ok = if body.len == 0 { api_client::get_envelope(c, path[..], response, detail) }
        else { api_client::post_envelope(c, path[..], body[..], response, detail) };
    // Never expose untrusted transport diagnostics, paths or response messages.
    if !ok {
        let code = json_codec::body_i64(response[..], "code", 0);
        if code > 0 { format(err, "KChat rejected the request (code ", code, ")"); }
        else { err.append("KChat request failed"); }
        return false;
    }
    var resp_nodes: json::Node[>..] = [];
    var resp_decoded: u8[>..] = [];
    let envelope, response_err = json::parse(response[..], resp_nodes, resp_decoded);
    if response_err.len > 0 || !cli_contract::encode_public(json::member(envelope, "data"), out) ||
       find(out[..], session.authorization[..]) >= 0 ||
       (session.kchat_token.len > 0 && find(out[..], session.kchat_token[..]) >= 0) {
        out.clear();
        err.append("Invalid KChat response");
        return false;
    }
    return true;
}
