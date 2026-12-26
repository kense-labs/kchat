// Administrative operations use their own credential bound to one configured
// origin. None use the desktop session, accept tokens or expose a proxy route.
namespace admin_commands;

import std;
import src.domain.cli_contract;

fn register(ops: cli_contract::Operation[>..]&) {
    cli_contract::add(ops, "admin.address", "Read admin gateway addressing", "", false, false);
    cli_contract::add(ops, "admin.nodes", "List gateway nodes", "", false, false);
    cli_contract::add(ops, "admin.list-accounts", "List administrator accounts", "", false, false);
    cli_contract::add(ops, "admin.add-account", "Create an account with KCHAT_ADMIN_NEW_PASSWORD. Role 1 is regular, 0 is superadmin", "account:string,roleType?:integer", true, false);
    cli_contract::add(ops, "admin.change-password", "Change a password using KCHAT_ADMIN_CURRENT_PASSWORD and KCHAT_ADMIN_NEW_PASSWORD", "account:string", true, false);
    cli_contract::add(ops, "admin.disable-account", "Disable or enable an administrator account", "account:string,disabled:boolean", true, false);
    cli_contract::add(ops, "admin.delete-account", "Remove an administrator account", "account:string", true, false);
    cli_contract::add(ops, "admin.list-apps", "List KChat apps", "", false, false);
    cli_contract::add(ops, "admin.create-app", "Create a KChat app with a server-generated secret, omitted from output", "appName:string,appKey?:string,appType?:integer", true, false);
    cli_contract::add(ops, "admin.get-app", "Read app information without secrets", "appKey:string", false, false);
    cli_contract::add(ops, "admin.set-alias", "Change the app alias", "appKey:string,alias:string", true, false);
    cli_contract::add(ops, "admin.set-ws-host", "Change the advertised WebSocket host and port", "appKey:string,host:string", true, false);
    cli_contract::add(ops, "admin.set-api-url", "Change the advertised API origin", "appKey:string,url:string", true, false);
    cli_contract::add(ops, "admin.set-app-url", "Change the advertised app origin", "appKey:string,url:string", true, false);
    cli_contract::add(ops, "admin.get-config", "Read non-secret app configuration", "appKey:string", false, false);
    cli_contract::add(ops, "admin.set-config", "Replace app configuration with boolean and integer options", "appKey:string,configs:object", true, false);
    cli_contract::add(ops, "admin.list-users", "List app users or find one by ID", "appKey:string,userId?:string", false, false);
    cli_contract::add(ops, "admin.ban-user", "Ban a user and disconnect active sessions", "appKey:string,userId:string", true, false);
    cli_contract::add(ops, "admin.unban-user", "Remove a user ban", "appKey:string,userId:string", true, false);
    cli_contract::add(ops, "admin.list-bots", "List app bots", "appKey:string", false, false);
    cli_contract::add(ops, "admin.upsert-bot", "Create or update a bot profile", "appKey:string,botId:string,nickname:string,avatar?:string", true, false);
    cli_contract::add(ops, "admin.list-groups", "List app groups", "appKey:string", false, false);
    cli_contract::add(ops, "admin.dissolve-group", "Dissolve an app group", "appKey:string,groupId:string", true, false);
    cli_contract::add(ops, "admin.list-conversations", "List recent conversations", "appKey:string", false, false);
    cli_contract::add(ops, "admin.list-history", "Read recent messages from one conversation", "appKey:string,fromId:string,targetId:string,channelType:integer", false, false);
    cli_contract::add(ops, "admin.recall-message", "Recall a message", "appKey:string,msgId:string", true, false);
    cli_contract::add(ops, "admin.delete-message", "Delete a message", "appKey:string,msgId:string", true, false);
    cli_contract::add(ops, "admin.list-words", "List sensitive words", "appKey:string", false, false);
    cli_contract::add(ops, "admin.add-word", "Add or update a sensitive word", "appKey:string,word:string,wordType?:integer", true, false);
    cli_contract::add(ops, "admin.delete-word", "Remove one sensitive word", "appKey:string,word:string", true, false);
    cli_contract::add(ops, "admin.get-webhook", "Check webhook and authentication status without exposing the destination or credentials", "appKey:string", false, false);
    cli_contract::add(ops, "admin.set-webhook", "Enable the HTTPS webhook in KCHAT_ADMIN_WEBHOOK_URL or disable event delivery", "appKey:string,enabled:boolean", true, false);
    cli_contract::add(ops, "admin.stats", "Read message, realtime, registration, activity or connection statistics", "appKey:string,kind:string", false, false);
    cli_contract::add(ops, "admin.logs", "Read userconnect, connect or business logs, filtered by user or session", "appKey:string,kind:string,userId?:string,sessionId?:string", false, false);
    cli_contract::add(ops, "admin.list-interceptors", "List message interceptors without raw configuration", "appKey:string", false, false);
    cli_contract::add(ops, "admin.add-interceptor", "Block messages matching a keyword, or explicitly set blockAll", "appKey:string,name:string,keyword?:string,blockAll?:boolean,sort?:integer", true, false);
    cli_contract::add(ops, "admin.delete-interceptor", "Delete a message interceptor by numeric ID", "appKey:string,id:integer", true, false);
    cli_contract::add(ops, "admin.list-applications", "List mini apps", "appKey:string", false, false);
    cli_contract::add(ops, "admin.upsert-application", "Create or replace a mini app", "appKey:string,appId:string,appName:string,appUrl:string,appIcon?:string,appOrder?:integer", true, false);
    cli_contract::add(ops, "admin.delete-application", "Remove a mini app", "appKey:string,appId:string", true, false);
    cli_contract::add(ops, "admin.list-feedback", "List app feedback", "appKey:string", false, false);
}

fn authorized_target(same_server: bool, secure_origin: bool, token_valid: bool) -> bool
    ensures bound: !result || same_server
    ensures transport: !result || secure_origin
    ensures authenticated: !result || token_valid
    ensures usable: !same_server || !secure_origin || !token_valid || result
{
    return same_server && secure_origin && token_valid;
}

fn valid_role(role: i64) -> bool
    ensures admin_role: result == (role == 0 || role == 1)
{
    return role >= 0 && role <= 1;
}

// Never expand an omitted or empty keyword into an all-messages rule.
fn valid_rule(keyword_bytes: i64, block_all: bool) -> bool
    ensures explicit_blanket_rule: !result || keyword_bytes > 0 || block_all
    ensures exclusive_rule: result == ((block_all && keyword_bytes == 0) || (!block_all && keyword_bytes >= 1 && keyword_bytes <= 128))
{
    if block_all { return keyword_bytes == 0; }
    return keyword_bytes > 0 && keyword_bytes <= 128;
}

fn valid_type(value: i64) -> bool
    ensures fits_i32: result == (value >= 0 && value <= 2147483647)
{
    return value >= 0 && value <= 2147483647;
}

// Validate the Authorization header shape only. The server verifies the JWT.
fn valid_token(token: const u8[:]) -> bool {
    if token.len == 0 || token.len > 512 { return false; }
    var parts: i64 = 1;
    var empty = true;
    for ch in token {
        if ch == '.' {
            if empty || parts >= 3 { return false; }
            parts += 1;
            empty = true;
        } else {
            if !(ch >= 'a' && ch <= 'z') && !(ch >= 'A' && ch <= 'Z') &&
               !(ch >= '0' && ch <= '9') && ch != '-' && ch != '_' { return false; }
            empty = false;
        }
    }
    return parts == 3 && !empty;
}
