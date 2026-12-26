namespace gateway_commands;
import std;
import src.domain.cli_contract;

fn register(ops: cli_contract::Operation[>..]&) {
    cli_contract::add(ops, "gateway.show", "Show the effective gateway, default and transport", "", false, false);
    cli_contract::add(ops, "gateway.health", "Probe the gateway health endpoint without credentials", "", false, false);
    cli_contract::add(ops, "gateway.resolve", "Resolve the organization and connection endpoints", "orgId?:string", false, false);
    cli_contract::add(ops, "gateway.set", "Set the profile gateway while signed out. Existing credentials never move.", "url:string", true, false);
    cli_contract::add(ops, "gateway.reset", "Return a signed-out profile to the default gateway", "", true, false);
    cli_contract::add(ops, "gateway.migrate", "Archive the retired outbox and remove retired local credentials", "", true, false);
    cli_contract::add(ops, "auth.status", "Inspect local identity and gateway binding without exposing credentials", "", false, false);
    cli_contract::add(ops, "auth.login", "Begin wallet sign-in. Open connectUrl, approve in your wallet, then call auth.poll.", "orgId?:string", true, false);
    cli_contract::add(ops, "auth.poll", "Check the pending wallet sign-in and save the approved session", "", true, false);
    cli_contract::add(ops, "auth.cancel", "Forget a pending local sign-in", "", true, false);
    cli_contract::add(ops, "auth.refresh", "Rotate the active session token and persist it", "", true, true);
    cli_contract::add(ops, "auth.logout", "Revoke the active session and remove local credentials", "", true, true);
    cli_contract::add(ops, "files.upload", "Upload a local attachment up to 8 MiB and return its identifier", "path:string", true, true);
    cli_contract::add(ops, "files.download", "Download a message attachment to a new path. Supply its byte size.", "messageId:string,size:integer,output:string,preview?:boolean", true, true);
}

fn valid_size(size: i64) -> bool
    ensures file_bounds: result == (size >= 1 && size <= 8388608)
{
    return size > 0 && size <= 8388608;
}

fn valid_server(url: const u8[:]) -> bool {
    if url.len > 256 { return false; }
    let start: i64 = if starts_with(url,"https://") { 8 } else if starts_with(url,"http://") { 7 } else { 0 };
    if start == 0 || url.len <= start || url[start] == '/' || url[start] == ':' { return false; }
    for ch in url {
        if ch <= 32 || ch == 127 || ch == '@' || ch == '?' || ch == '#' || ch == '\\' { return false; }
    }
    return true;
}
