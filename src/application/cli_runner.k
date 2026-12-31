namespace cli_runner;
import std;
import json;
import src.domain.cli_contract;
import src.domain.gateway_commands;
import src.domain.message_commands;
import src.domain.social_commands;
import src.domain.local_commands;
import src.domain.admin_commands;
import src.domain.trade_commands;
import src.domain.json_codec;
import src.infrastructure.preferences;
import src.application.chat_state;
import src.application.cli_gateway;
import src.application.cli_messages;
import src.application.cli_social;
import src.application.cli_local;
import src.application.cli_admin;
import src.application.cli_trade;

root struct Catalog {
    ops: cli_contract::Operation[>..] = [],
    gateway_end: i64 = 0,
    messages_end: i64 = 0,
    social_end: i64 = 0,
    local_end: i64 = 0,
    admin_end: i64 = 0,
}

fn catalog(c: Catalog&) {
    c.ops.clear();
    gateway_commands::register(c.ops);
    c.gateway_end = c.ops.len;
    message_commands::register(c.ops);
    c.messages_end = c.ops.len;
    social_commands::register(c.ops);
    c.social_end = c.ops.len;
    local_commands::register(c.ops);
    c.local_end = c.ops.len;
    admin_commands::register(c.ops);
    c.admin_end = c.ops.len;
    trade_commands::register(c.ops);
}

fn error(out: u8[>..]&, code: const u8[:], message: const u8[:], status: i32) -> i32 {
    out.clear();
    out.append("{\"version\":1,\"ok\":false,\"error\":{");
    json_codec::jb_str(out,"code",code,false);
    json_codec::jb_str(out,"message",message,true);
    json_codec::jb_i64(out,"exitCode",status,true);
    out.append("}}\n");
    return status;
}

fn describe(c: const Catalog&, out: u8[>..]&, resource: const u8[:] = "") {
    out.clear();
    out.append("{\"version\":1,\"ok\":true,\"command\":\"schema\",\"data\":{\"usage\":\"kchat <resource> <action> --input '<json>' [--confirm]\",\"operations\":[");
    var comma = false;
    let prefix = str(resource, ".");
    for i in c.ops.len {
        if resource.len > 0 && !starts_with(c.ops[i].name[..], prefix[..]) { continue; }
        if comma { out.push(','); }
        cli_contract::describe(c.ops[i],out);
        comma = true;
    }
    out.append("]}}\n");
}

fn execute(c: const Catalog&, idx: i64, input: const u8[:], dir: const u8[:], override_url: const u8[:],
           confirmed: bool, dry_run: bool, schema: bool, out: u8[>..]&) -> i32 {
    out.clear();
    if idx < 0 || idx >= c.ops.len { return error(out,"unknown_operation","See kchat schema",2); }
    let op = c.ops[idx];
    let name = op.name[..];
    out.append("{\"version\":1,\"ok\":true,");
    json_codec::jb_str(out,"command",name,false);
    out.append(",\"data\":");
    if schema { cli_contract::describe(op,out); out.append("}\n"); return 0; }
    var err: u8[>..] = [];
    if !cli_contract::validate(op.schema[..],input,err) { return error(out,"invalid_input",err[..],2); }
    if !cli_contract::allowed(op.writes,confirmed,dry_run) {
        if dry_run {
            out.append("{\"dryRun\":true,\"executed\":false,\"operation\":");
            cli_contract::describe(op,out);
            out.append("}}\n");
            return 0;
        }
        return error(out,"confirmation_required","Review --dry-run and supply --confirm to perform this action",3);
    }
    if dir.len == 0 { return error(out,"invalid_profile","Specify --profile with a local profile directory",2); }
    var saved = preferences::SavedSession { .. };
    let active = preferences::load_session(dir,saved);
    let retired = chat_state::is_previous_gateway(saved.server_url[..]);
    var prefs = preferences::Desktop { .. };
    let _ = preferences::load(dir,prefs);
    let from_profile = trim(prefs.server_url[..]);
    let raw = if trim(override_url).len > 0 { trim(override_url) }
        else if active && !retired { saved.server_url[..] }
        else if from_profile.len > 0 && !chat_state::is_previous_gateway(from_profile) { from_profile }
        else { chat_state::DEFAULT_SERVER_URL };
    var end = raw.len;
    while end > 0 && raw[end - 1] == '/' { end -= 1; }
    let server = raw[..end];
    if !gateway_commands::valid_server(server) || chat_state::is_previous_gateway(server) {
        return error(out,"invalid_gateway","Use a valid HTTP(S) gateway other than the retired default",2);
    }
    let same = chat_state::matches_gateway_root(saved.server_url[..],server);
    let usable = cli_contract::session_allowed(active,same,retired);
    if op.authenticated && !usable {
        if retired { return error(out,"gateway_retired","Run gateway migrate then sign in again",4); }
        if active { return error(out,"gateway_mismatch","Use the session's original gateway or a different --profile",4); }
        return error(out,"sign_in_required","Run kchat auth login --confirm",4);
    }
    if !usable {
        saved = preferences::SavedSession { .. };
        if name == "auth.login" || name == "gateway.resolve" {
            preferences::cpy64(saved.org_id,chat_state::server_route(server,prefs.route_server[..],prefs.route_alias[..]));
        }
    }
    preferences::cpy512(saved.server_url,server);
    var result: u8[>..] = [];
    let ok = if idx < c.gateway_end { cli_gateway::execute(name,input,saved,dir,result,err) }
        else if idx < c.messages_end { cli_messages::execute(name,input,saved,result,err) }
        else if idx < c.social_end { cli_social::execute(name,input,saved,result,err) }
        else if idx < c.local_end { cli_local::execute(name,input,saved,dir,result,err) }
        else if idx < c.admin_end { cli_admin::execute(name,input,saved,result,err) }
        else { cli_trade::execute(name,input,saved,result,err) };
    if !ok {
        if err.len == 0 || (saved.authorization.len > 0 && find(err[..],saved.authorization[..]) >= 0) ||
           (saved.kchat_token.len > 0 && find(err[..],saved.kchat_token[..]) >= 0) {
            return error(out,"operation_failed","Operation failed. Check the session, input and target.",5);
        }
        return error(out,"operation_failed",err[..],5);
    }
    if result.len == 0 { result.append("{}"); }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, issue = json::parse(result[..],nodes,decoded);
    if issue.len > 0 || !cli_contract::encode_public(root,out) {
        return error(out,"invalid_response","The operation returned invalid JSON",6);
    }
    out.append("}\n");
    return 0;
}
