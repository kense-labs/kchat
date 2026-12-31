namespace cli_gateway;
import std;
import json;
import src.domain.json_codec;
import src.domain.gateway_commands;
import src.infrastructure.api_client;
import src.infrastructure.attachments;
import src.infrastructure.preferences;
import src.infrastructure.cli_profile;
import src.infrastructure.cli_storage;
import src.infrastructure.ws_client;
import src.application.chat_state;

fn fail(err: u8[>..]&, text: const u8[:]) -> bool {
    err.clear();
    err.append(text);
    return false;
}

fn text(raw: const u8[:], key: const u8[:]) -> u8[>..] {
    var value: u8[>..] = [];
    let _ = json_codec::body_str(raw, key, value);
    return value;
}

// The desktop replays outbox.json after restoring a session. Only a rotation
// of the same login may retain that unscoped queue.
fn may_save_session(rotation: bool, existing: bool, same_login: bool, isolated: bool) -> bool
    ensures preserve_owner: !result || !rotation || (existing && same_login)
    ensures isolate_new_login: !result || rotation || (!existing && isolated)
    ensures allow_rotation: !rotation || !existing || !same_login || result
    ensures allow_sign_in: rotation || existing || !isolated || result
{
    return if rotation { existing && same_login } else { !existing && isolated };
}

fn same_login(current: const preferences::SavedSession&, expected: const preferences::SavedSession&) -> bool {
    return chat_state::matches_gateway_root(current.server_url[..], expected.server_url[..]) &&
        current.app_key[..] == expected.app_key[..] && current.user_id[..] == expected.user_id[..] &&
        current.authorization[..] == expected.authorization[..] && current.kchat_token[..] == expected.kchat_token[..];
}

// The old session may be the only record of a non-default wallet namespace.
// Keep that routing hint separate from the credentials removed by sign-out.
fn retain_route(dir: const u8[:], session: const preferences::SavedSession&) -> bool {
    let server = session.server_url[..];
    let route = chat_state::server_route(server,server,session.org_id[..]);
    if route == chat_state::DEFAULT_ROUTE { return true; }
    var raw: u8[>..] = [];
    var prefs = preferences::Desktop { .. };
    if !cli_storage::snapshot(dir,"desktop.json",4096,raw) ||
       (raw.len > 0 && !preferences::load(dir,prefs)) { return false; }
    prefs.route_server = session.server_url;
    preferences::cpy64(prefs.route_alias,route);
    if prefs.server_url.len == 0 && server.len <= 256 { preferences::cpy256(prefs.server_url,server); }
    return cli_storage::save_preferences(dir,raw[..],prefs);
}

fn save_login(dir: const u8[:], session: const preferences::SavedSession&, stamp: i64, err: u8[>..]&) -> bool {
    var raw: u8[>..] = [];
    if !cli_storage::snapshot(dir,"session.json",8192,raw) { return fail(err,"Could not check the existing profile"); }
    let occupied = raw.len > 0;
    let isolated = !occupied && preferences::archive_previous_outbox(dir,stamp);
    if !may_save_session(false,occupied,false,isolated) {
        return fail(err,"Profile changed or pending messages could not be archived. Check the profile and sign in again.");
    }
    if !cli_profile::store_session(dir,session) { return fail(err,"Could not secure session"); }
    return true;
}

fn start_login(server: const u8[:], org: const u8[:], dir: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    var settings = api_client::ServerSetting { .. };
    if org.len == 0 || org.len > 64 { return fail(err, "Invalid server configuration"); }
    if !api_client::resolve_org(server, org, settings, err) { return false; }
    let c = api_client::make_client(server, settings.app_key[..], "");
    var ch = api_client::WalletChallenge { .. };
    if !api_client::wallet_challenge(c, ch, err) || ch.poll_secret.len == 0 { return false; }
    var raw: u8[>..] = [];
    raw.push('{');
    json_codec::jb_str(raw,"server",server,false);
    json_codec::jb_str(raw,"route",org,true);
    json_codec::jb_str(raw,"appKey",settings.app_key[..],true);
    json_codec::jb_str(raw,"challengeId",ch.challenge_id[..],true);
    json_codec::jb_str(raw,"pollSecret",ch.poll_secret[..],true);
    raw.push('}');
    if !cli_profile::store_pending(dir, raw[..]) { return fail(err, "Could not secure pending sign-in"); }
    out.push('{');
    json_codec::jb_str(out, "status", "pending", false);
    json_codec::jb_str(out, "connectUrl", str(server,"/kchat/v1/auth/wallet/connect?id=",ch.challenge_id[..]), true);
    json_codec::jb_str(out, "next", "kchat auth poll --confirm", true);
    out.push('}');
    return true;
}

fn poll_login(server: const u8[:], dir: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    var raw: u8[>..] = [];
    if !cli_profile::load_pending(dir,raw) { return fail(err,"Start with auth.login"); }
    let origin = text(raw[..],"server");
    var org = text(raw[..],"route");
    if org.len == 0 { org = text(raw[..],"orgId"); } // Sign-in started by a previous release.
    if org.len == 0 { org.append(chat_state::DEFAULT_ROUTE); }
    let key = text(raw[..],"appKey");
    let id = text(raw[..],"challengeId");
    let secret = text(raw[..],"pollSecret");
    if origin[..] != server || id.len == 0 || key.len == 0 || secret.len == 0 { return fail(err,"Pending login does not match the gateway"); }
    let c = api_client::make_client(server,key[..],"");
    var state: u8[>..] = [];
    var auth = api_client::AuthResult { .. };
    if !api_client::wallet_poll(c,id[..],secret[..],state,auth,err,str("cli-",id[..])) { return false; }
    if state[..] == "authorized" {
        if auth.authorization.len == 0 || auth.kchat_token.len == 0 { return fail(err,"Missing authorization"); }
        var sess = preferences::SavedSession {
            user_id: auth.user_id, nickname: auth.nickname, wallet_address: auth.address,
            avatar: auth.avatar, authorization: auth.authorization, kchat_token: auth.kchat_token, ..
        };
        preferences::cpy512(sess.server_url,server);
        preferences::cpy64(sess.org_id,org[..]);
        preferences::cpy128(sess.app_key,key[..]);
        var nav: api_client::StrItem[>..] = [];
        let authed = api_client::make_client(server,key[..],auth.authorization[..]);
        var nav_err: u8[>..] = [];
        if api_client::navigator_servers(authed,auth.kchat_token[..],nav,nav_err) && nav.len > 0 {
            sess.ws_host = nav[0].val;
        } else { preferences::cpy256(sess.ws_host,server); }
        if !save_login(dir,sess,ws_client::now_ms(),err) { return false; }
        let _ = cli_profile::clear_pending(dir);
    }
    out.push('{');
    json_codec::jb_str(out,"status",state[..],false);
    out.push('}');
    return true;
}

fn execute(name: const u8[:], input: const u8[:], session: const preferences::SavedSession&, dir: const u8[:],
           out: u8[>..]&, err: u8[>..]&) -> bool {
    let server = session.server_url[..];
    let c = api_client::make_client(server, session.app_key[..], session.authorization[..]);
    if name == "gateway.health" {
        if !api_client::health_check(server,err) { return false; }
        out.append("{\"healthy\":true,");
        json_codec::jb_str(out, "serverUrl", server, false);
        out.push('}');
        return true;
    }
    if name == "gateway.show" || name == "auth.status" {
        out.push('{');
        json_codec::jb_str(out, "serverUrl", server, false);
        json_codec::jb_str(out, "defaultUrl", chat_state::DEFAULT_SERVER_URL, true);
        json_codec::jb_bool(out, "tls", starts_with(server,"https://"), true);
        json_codec::jb_bool(out, "hasSession", session.authorization.len > 0, true);
        if session.authorization.len > 0 {
            json_codec::jb_str(out,"userId",session.user_id[..],true);
            json_codec::jb_str(out,"nickname",session.nickname[..],true);
        }
        out.push('}');
        return true;
    }
    if name == "gateway.migrate" || name == "gateway.set" || name == "gateway.reset" {
        var prefs = preferences::Desktop { .. };
        let _ = preferences::load(dir, prefs);
        var saved = preferences::SavedSession { .. };
        let active = preferences::load_session(dir,saved);
        if name == "gateway.migrate" {
            if !chat_state::migrate_gateway(dir,prefs,saved,active) { return fail(err,"Migration failed. Check profile permissions."); }
        } else {
            if active { return fail(err,"Sign out before changing gateways, or use a separate profile"); }
            let url = if name == "gateway.set" { text(input,"url") } else { str(chat_state::DEFAULT_SERVER_URL) };
            if !gateway_commands::valid_server(url[..]) || chat_state::is_previous_gateway(url[..]) { return fail(err,"Invalid or retired gateway"); }
            if prefs.server_url[..] != url[..] && !preferences::archive_previous_outbox(dir, ws_client::now_ms()) { return fail(err, "Could not isolate pending messages"); }
            preferences::cpy256(prefs.server_url,url[..]);
            if !preferences::save(dir,prefs) { return fail(err,"Could not save gateway"); }
            let _ = cli_profile::clear_pending(dir);
        }
        out.push('{');
        json_codec::jb_str(out,"serverUrl",if prefs.server_url.len > 0 { prefs.server_url[..] } else { chat_state::DEFAULT_SERVER_URL },false);
        out.push('}');
        return true;
    }
    if name == "auth.login" || name == "auth.poll" || name == "gateway.resolve" {
        let org = chat_state::server_route(server,server,session.org_id[..]);
        if name == "gateway.resolve" {
            var setting = api_client::ServerSetting { .. };
            if !api_client::resolve_org(server, org, setting, err) { return false; }
            out.push('{');
            json_codec::jb_str(out,"appKey",setting.app_key[..],false);
            out.append(",\"wsServers\":[");
            for i in setting.ws_servers.len {
                if i > 0 { out.push(','); }
                let item = setting.ws_servers[i].val;
                json::format_string(out,item[..]);
            }
            out.append("]}");
            return true;
        }
        var saved = preferences::SavedSession { .. };
        if preferences::load_session(dir,saved) { return fail(err,"A session is already present. Use another profile or sign out."); }
        if name == "auth.login" { return start_login(server,org,dir,out,err); }
        return poll_login(server,dir,out,err);
    }
    if name == "auth.cancel" {
        if !cli_profile::clear_pending(dir) { return fail(err,"Could not remove pending login"); }
    } else if name == "auth.logout" {
        if !api_client::logout_server(c,err) { return false; }
        var current = preferences::SavedSession { .. };
        if !preferences::load_session(dir,current) || !same_login(current,session) {
            return fail(err,"Session revoked. Profile changed during sign-out.");
        }
        let retained = retain_route(dir,current);
        let isolated = preferences::archive_previous_outbox(dir,ws_client::now_ms());
        if !preferences::clear_session(dir) { return fail(err,"Session revoked. Could not clear local file."); }
        let _ = cli_profile::clear_pending(dir);
        if !isolated { return fail(err,"Session revoked. Pending messages could not be archived."); }
        if !retained { return fail(err,"Signed out. Could not retain the previous server configuration."); }
    } else if name == "auth.refresh" {
        var token: u8[>..] = [];
        if !api_client::refresh_token(c,token,err) { return false; }
        var current = preferences::SavedSession { .. };
        let existing = preferences::load_session(dir,current);
        if !may_save_session(true,existing,same_login(current,session),false) {
            return fail(err,"Profile changed during token rotation. Check the current account.");
        }
        var renewed = session;
        if token.len > 512 { return fail(err,"Invalid token length"); }
        preferences::cpy512(renewed.kchat_token,token[..]);
        preferences::cpy512(renewed.authorization,token[..]);
        if !cli_profile::store_session(dir,renewed) { return fail(err,"Could not persist rotated credentials. Sign in again."); }
    } else if name == "files.upload" {
        let path = text(input,"path");
        let n = cli_profile::size(path[..]);
        var data: u8[>..] = [];
        if !gateway_commands::valid_size(n) || !cli_profile::load_bytes(path[..],data) || data.len != n {
            return fail(err,"Expected a readable file from 1 byte to 50 MiB");
        }
        var file = api_client::UploadedFile { .. };
        if !api_client::upload_file(c,data[..],file,err) { return false; }
        out.push('{');
        json_codec::jb_str(out,"fileId",file.file_id[..],false);
        json_codec::jb_str(out,"url",file.url[..],true);
        json_codec::jb_i64(out,"size",n,true);
        out.push('}');
        return true;
    } else if name == "files.download" {
        let mid = text(input,"messageId");
        let n = json_codec::body_i64(input,"size",0);
        let path = text(input,"output");
        var data: u8[>..] = [];
        if !gateway_commands::valid_size(n) || !attachments::download(c,mid[..],n,data,json_codec::body_bool(input,"preview",false)) {
            return fail(err,"Attachment unavailable or size mismatch");
        }
        if !cli_profile::save_new(path[..],data[..]) { return fail(err,"Choose a new writable output path"); }
        out.push('{');
        json_codec::jb_str(out,"path",path[..],false);
        json_codec::jb_i64(out,"size",n,true);
        out.push('}');
        return true;
    } else { return fail(err,"Unknown operation"); }
    out.append("{\"done\":true}");
    return true;
}
