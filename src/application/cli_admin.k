// KChat administration. Fixed operations only, with a separate credential for
// one origin. Neither user-supplied URLs nor stored sessions are request targets.
namespace cli_admin;

import std;
import json;
import url;
import src.domain.admin_commands;
import src.domain.cli_contract;
import src.domain.json_codec;
import src.domain.social_commands;
import src.infrastructure.api_client;
import src.infrastructure.cli_admin_env;
import src.infrastructure.preferences;
import src.application.cli_social;

fn allowed_transport(tls: bool, http: bool, loopback: bool) -> bool
    ensures no_cleartext_remote: !result || tls || loopback
    ensures supported: result == (tls || (http && loopback))
{
    return tls || (http && loopback);
}

fn valid_url(raw: const u8[:], origin_only: bool) -> bool {
    if raw.len == 0 || raw.len > 512 || find(raw, "@") >= 0 || find(raw, "?") >= 0 ||
       find(raw, "#") >= 0 || find(raw, "\\") >= 0 { return false; }
    var u = url::Url { .. };
    if !url::parse(raw, u) || u.host.len == 0 || (u.has_port && u.port == 0) { return false; }
    if origin_only && u.path.len > 0 && u.path[..] != "/" { return false; }
    for ch in u.host {
        if !(ch >= 'a' && ch <= 'z') && !(ch >= '0' && ch <= '9') && ch != '.' && ch != '-' && ch != ':' { return false; }
    }
    let loopback = u.host[..] == "127.0.0.1" || u.host[..] == "localhost" || u.host[..] == "::1";
    return allowed_transport(starts_with(raw, "https://"), starts_with(raw, "http://"), loopback);
}

fn bound(server: const u8[:], configured: const u8[:], token: const u8[:]) -> bool {
    return admin_commands::authorized_target(server == configured, valid_url(configured, true), admin_commands::valid_token(token));
}

fn lookup_path(name: const u8[:], kind: const u8[:]) -> const u8[:] {
    if name == "admin.get-app" { return "info"; }
    if name == "admin.list-users" { return "users/list"; }
    if name == "admin.list-groups" { return "groups/list"; }
    if name == "admin.list-conversations" { return "convers/list"; }
    if name == "admin.list-history" { return "historymsgs/list"; }
    if name == "admin.list-words" { return "sensitivewords/list"; }
    if name == "admin.get-webhook" { return "eventsubconfig/get"; }
    if name == "admin.list-interceptors" { return "interceptors/list"; }
    if name == "admin.list-applications" { return "applications/list"; }
    if name == "admin.list-feedback" { return "feedbacks/list"; }
    if name == "admin.stats" {
        if kind == "message" { return "statistic/msg"; }
        if kind == "realtime" { return "statistic/msgrealtime"; }
        if kind == "registration" { return "statistic/userreg"; }
        if kind == "activity" { return "statistic/useractivity"; }
        if kind == "connection" { return "statistic/connect"; }
    }
    if name == "admin.logs" {
        if kind == "userconnect" { return "serverlogs/userconnect"; }
        if kind == "connect" { return "serverlogs/connect"; }
        if kind == "business" { return "serverlogs/business"; }
    }
    return "";
}

fn page_args(root: json::Node?, path: u8[>..]&, scoped: bool) -> bool {
    var separator: u8 = if scoped { '&' } else { '?' };
    if json::member(root, "limit") {
        let size = json_codec::j_i64(root, "limit", 0);
        if size < 1 || size > 200 { return false; }
        path.push(separator);
        format(path, "limit=", size);
        separator = '&';
    }
    let offset = cli_social::field(root, "offset");
    if offset.len > 0 {
        let id, ok = parse_int(offset);
        if !ok || id <= 0 { return false; }
        path.push(separator);
        format(path, "offset=", id);
    }
    return true;
}

fn lookup_args(name: const u8[:], root: json::Node?, path: u8[>..]&) -> bool {
    if name == "admin.list-history" {
        let from_id = cli_social::field(root, "fromId");
        let target_id = cli_social::field(root, "targetId");
        let channel = json_codec::j_i64(root, "channelType", 0);
        if !social_commands::valid_id(from_id) || !social_commands::valid_id(target_id) || (channel != 1 && channel != 2) { return false; }
        path.append("&from_id=");
        url::percent_encode(from_id, path);
        path.append("&target_id=");
        url::percent_encode(target_id, path);
        format(path, "&channel_type=", channel);
    } else if name == "admin.list-users" || name == "admin.logs" {
        let user = cli_social::field(root, "userId");
        let session = cli_social::field(root, "sessionId");
        if user.len > 0 {
            if session.len > 0 || !social_commands::valid_id(user) { return false; }
            path.append("&user_id=");
            url::percent_encode(user, path);
        } else if session.len > 0 {
            if name != "admin.logs" || !social_commands::valid_id(session) { return false; }
            path.append("&session=");
            url::percent_encode(session, path);
        }
    }
    return true;
}

fn account_request(name: const u8[:], root: json::Node?, path: u8[>..]&, body: u8[>..]&, err: u8[>..]&) -> bool {
    let account = cli_social::field(root, "account");
    if !social_commands::valid_id(account) { return false; }
    path.append("accounts/");
    if name == "admin.delete-account" || name == "admin.disable-account" {
        if account == "admin" || !cli_social::one_id(body, "accounts", account) { return false; }
        if name == "admin.delete-account" { path.append("delete"); }
        else {
            let disabled, ok = json::as_bool(json::member(root, "disabled"));
            if !ok { return false; }
            path.append("disable");
            json_codec::jb_i64(body, "is_disable", if disabled { 1 } else { 0 }, true);
        }
        return true;
    }
    let change = name == "admin.change-password";
    if !change && name != "admin.add-account" { return false; }
    let role = json_codec::j_i64(root, "roleType", 1);
    if !admin_commands::valid_role(role) { return false; }
    var old: u8[>..] = [];
    var replacement: u8[>..] = [];
    if !cli_admin_env::passwords(change, old, replacement) {
        err.append(if change { "Set KCHAT_ADMIN_CURRENT_PASSWORD and KCHAT_ADMIN_NEW_PASSWORD" } else { "Set KCHAT_ADMIN_NEW_PASSWORD" });
        return false;
    }
    path.append(if change { "updpass" } else { "add" });
    json_codec::jb_str(body, "account", account, false);
    if change {
        json_codec::jb_str(body, "password", old[..], true);
        json_codec::jb_str(body, "new_password", replacement[..], true);
    } else {
        json_codec::jb_i64(body, "role_type", role, true);
        json_codec::jb_str(body, "password", replacement[..], true);
    }
    return true;
}

// The generic configs store has no fixed schema. Only sync plain boolean and
// integer options. Never upload credentials, nested objects or raw JSON strings.
fn config_payload(configs: json::Node?, body: u8[>..]&) -> bool {
    guard configs else { return false; }
    match configs.val { Obj o => { if o.count > 128 { return false; } }, _ => { return false; }, }
    var option = configs.first;
    while option {
        if !social_commands::valid_id(option.key) || cli_contract::sensitive(option.key) { return false; }
        match option.val { Int => {}, Bool => {}, _ => { return false; }, }
        var other = option.next;
        while other {
            if other.key == option.key { return false; }
            other .= other.next;
        }
        option .= option.next;
    }
    json_codec::jb_key(body, "configs", true);
    return cli_contract::encode_public(configs, body);
}

fn webhook_payload(root: json::Node?, body: u8[>..]&, err: u8[>..]&) -> bool {
    let enabled, ok = json::as_bool(json::member(root, "enabled"));
    if !ok { return false; }
    var destination: u8[>..] = [];
    var authorization: u8[>..] = [];
    if enabled && (!cli_admin_env::webhook(destination, authorization) ||
        !starts_with(destination[..], "https://") || !valid_url(destination[..], false)) {
        err.append("Set a valid HTTPS KCHAT_ADMIN_WEBHOOK_URL and optional KCHAT_ADMIN_WEBHOOK_AUTH");
        return false;
    }
    json_codec::jb_str(body, "event_sub_url", destination[..], true);
    json_codec::jb_str(body, "event_sub_auth", authorization[..], true);
    return true;
}

fn app_request(name: const u8[:], root: json::Node?, path: u8[>..]&, body: u8[>..]&, err: u8[>..]&) -> bool {
    if name == "admin.set-alias" {
        path.append("alias/set");
        return cli_social::put_id(body, "alias", cli_social::field(root, "alias"));
    }
    if name == "admin.set-ws-host" {
        let host = cli_social::field(root, "host");
        if host.len == 0 || host.len > 255 || find(host, "/") >= 0 || !valid_url(str("https://", host), true) { return false; }
        path.append("wsurl/set");
        cli_social::put(body, "url", host);
    } else if name == "admin.set-api-url" || name == "admin.set-app-url" {
        let address = cli_social::field(root, "url");
        if !valid_url(address, true) { return false; }
        path.append(if name == "admin.set-api-url" { "apiurl/set" } else { "appurl/set" });
        cli_social::put(body, "url", address);
    } else if name == "admin.get-config" { path.append("configs/get"); }
    else if name == "admin.set-config" {
        path.append("configs/set");
        return config_payload(json::member(root, "configs"), body);
    } else if name == "admin.set-webhook" {
        path.append("eventsubconfig/set");
        return webhook_payload(root, body, err);
    } else if name == "admin.ban-user" || name == "admin.unban-user" {
        let user = cli_social::field(root, "userId");
        if !social_commands::valid_id(user) { return false; }
        path.append(if name == "admin.ban-user" { "users/ban" } else { "users/unban" });
        body.append(",\"items\":[{");
        json_codec::jb_str(body, "user_id", user, false);
        body.append("}]");
    } else if name == "admin.dissolve-group" {
        path.append("groups/dissolve");
        return cli_social::one_id(body, "group_ids", cli_social::field(root, "groupId"));
    } else if name == "admin.recall-message" {
        path.append("historymsgs/recall");
        return cli_social::put_id(body, "msg_id", cli_social::field(root, "msgId"));
    } else if name == "admin.delete-message" {
        path.append("historymsgs/del");
        let mid = cli_social::field(root, "msgId");
        if !social_commands::valid_id(mid) { return false; }
        body.append(",\"msgs\":[{");
        json_codec::jb_str(body, "msg_id", mid, false);
        body.append("}]");
    } else if name == "admin.add-word" || name == "admin.delete-word" {
        let word = trim(cli_social::field(root, "word"));
        if word.len == 0 || word.len > 128 || find(word, "\n") >= 0 || find(word, "\r") >= 0 { return false; }
        if name == "admin.add-word" {
            let kind = json_codec::j_i64(root, "wordType", 1);
            if !admin_commands::valid_type(kind) { return false; }
            path.append("sensitivewords/add");
            cli_social::put(body, "word", word);
            json_codec::jb_i64(body, "word_type", kind, true);
        } else {
            path.append("sensitivewords/delete");
            body.append(",\"words\":[");
            json::format_string(body, word);
            body.push(']');
        }
    } else if name == "admin.add-interceptor" {
        let label = trim(cli_social::field(root, "name"));
        let keyword = trim(cli_social::field(root, "keyword"));
        let blanket = json_codec::j_bool(root, "blockAll", false);
        if label.len == 0 || label.len > 128 || !admin_commands::valid_rule(keyword.len, blanket) { return false; }
        path.append("interceptors/add");
        cli_social::put(body, "name", label);
        json_codec::jb_i64(body, "interceptor_type", 1, true);
        json_codec::jb_i64(body, "sort", json_codec::j_i64(root, "sort", 0), true);
        if blanket { json_codec::jb_bool(body, "block_all", true, true); }
        else { cli_social::put(body, "block_keyword", keyword); }
    } else if name == "admin.delete-interceptor" {
        let id = json_codec::j_i64(root, "id", 0);
        if id <= 0 { return false; }
        path.append("interceptors/delete");
        json_codec::jb_i64(body, "id", id, true);
    } else if name == "admin.upsert-application" {
        let label = trim(cli_social::field(root, "appName"));
        let link = cli_social::field(root, "appUrl");
        let icon = cli_social::field(root, "appIcon");
        if label.len == 0 || label.len > 128 || !valid_url(link, false) || (icon.len > 0 && !valid_url(icon, false)) { return false; }
        if !cli_social::put_id(body, "app_id", cli_social::field(root, "appId")) { return false; }
        path.append("applications/add");
        cli_social::put(body, "app_name", label);
        cli_social::put(body, "app_url", link);
        cli_social::put(body, "app_icon", icon);
        json_codec::jb_i64(body, "app_order", json_codec::j_i64(root, "appOrder", 0), true);
    } else if name == "admin.delete-application" {
        path.append("applications/delete");
        return cli_social::one_id(body, "app_ids", cli_social::field(root, "appId"));
    } else { return false; }
    return true;
}

fn build_request(name: const u8[:], root: json::Node?, path: u8[>..]&, body: u8[>..]&, err: u8[>..]&) -> bool {
    path.clear();
    body.clear();
    path.append("/admin/api/");
    if name == "admin.address" { path.append("common/address"); return true; }
    if name == "admin.nodes" { path.append("apps/monitor/performance/nodes"); return true; }
    if name == "admin.list-accounts" { path.append("accounts/list"); return page_args(root,path,false); }
    if name == "admin.list-apps" { path.append("apps/list"); return page_args(root,path,false); }
    if name == "admin.add-account" || name == "admin.change-password" || name == "admin.delete-account" || name == "admin.disable-account" {
        body.push('{');
        if !account_request(name, root, path, body, err) { return false; }
        body.push('}');
        return true;
    }
    let key = cli_social::field(root, "appKey");
    path.append("apps/");
    if name == "admin.create-app" {
        let kind = json_codec::j_i64(root, "appType", 0);
        let label = trim(cli_social::field(root, "appName"));
        if label.len == 0 || label.len > 128 || !admin_commands::valid_type(kind) { return false; }
        path.append("create");
        body.push('{');
        if key.len > 0 && !cli_social::put_id(body, "app_key", key) { return false; }
        cli_social::put(body, "app_name", label);
        json_codec::jb_i64(body, "app_type", kind, true);
        body.push('}');
        return true;
    }
    if !social_commands::valid_id(key) { return false; }
    let suffix = lookup_path(name, cli_social::field(root, "kind"));
    if suffix.len > 0 {
        path.append(suffix);
        path.append("?app_key=");
        url::percent_encode(key, path);
        if !lookup_args(name, root, path) { return false; }
        if name == "admin.list-users" || name == "admin.list-groups" || name == "admin.list-words" {
            return page_args(root, path, true);
        }
        return true;
    }
    body.push('{');
    cli_social::put(body, "app_key", key);
    if !app_request(name, root, path, body, err) { return false; }
    body.push('}');
    return true;
}

fn public_result(name: const u8[:], response: const u8[:], out: u8[>..]&) -> bool {
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, issue = json::parse(response, nodes, decoded);
    if issue.len > 0 || json_codec::j_i64(root, "code", -1) != 0 { return false; }
    let data = json::member(root, "data");
    guard data else { return false; }
    if name == "admin.get-webhook" {
        out.push('{');
        json_codec::jb_bool(out, "enabled", cli_social::field(data, "event_sub_url").len > 0, false);
        json_codec::jb_bool(out, "authenticated", cli_social::field(data, "event_sub_auth").len > 0, true);
        out.push('}');
        return true;
    }
    if name == "admin.change-password" || name == "admin.add-account" || name == "admin.set-webhook" {
        match data.val { Null => { out.append("null"); return true; }, _ => { return false; }, }
    }
    return cli_contract::encode_public(data, out);
}

fn execute(name: const u8[:], input: const u8[:], session: const preferences::SavedSession&, out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear();
    err.clear();
    var server: u8[>..] = [];
    var token: u8[>..] = [];
    if !cli_admin_env::credentials(server, token) || !bound(session.server_url[..], server[..], token[..]) {
        err.append("Set KCHAT_ADMIN_TOKEN and match KCHAT_ADMIN_SERVER to the gateway using HTTPS or loopback HTTP");
        return false;
    }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, issue = json::parse(input, nodes, decoded);
    var path: u8[>..] = [];
    var body: u8[>..] = [];
    if issue.len > 0 || !root || !build_request(name, root, path, body, err) ||
       !cli_social::fits_url(server.len, path.len) || find(body[..], token[..]) >= 0 || find(path[..], token[..]) >= 0 {
        if err.len == 0 { err.append("Invalid arguments for admin operation"); }
        return false;
    }
    // api_client uses TLS verification, no redirects and no environment proxy.
    let client = api_client::make_client(server[..], "", token[..]);
    var response: u8[>..] = [];
    var detail: u8[>..] = [];
    let ok = if body.len == 0 { api_client::get_envelope(client, path[..], response, detail) }
        else { api_client::post_envelope(client, path[..], body[..], response, detail) };
    if !ok || !public_result(name, response[..], out) || find(out[..], token[..]) >= 0 {
        out.clear();
        err.append("KChat admin request failed. Check authorization and command arguments.");
        return false;
    }
    return true;
}
