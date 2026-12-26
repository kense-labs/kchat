// Only environment variables can supply privileged secrets. Never use a
// desktop token or a fallback server when admin credentials are absent.
namespace cli_admin_env;

import std;
import os;

fn credentials(server: u8[>..]&, token: u8[>..]&) -> bool {
    server.clear();
    token.clear();
    return env("KCHAT_ADMIN_SERVER", server) && env("KCHAT_ADMIN_TOKEN", token);
}

fn valid_password_lengths(change: bool, current: i64, replacement: i64) -> bool
    ensures replacement_present: !result || (replacement > 0 && replacement <= 512)
    ensures current_only_for_change: !result || ((change && current > 0 && current <= 512) || (!change && current == 0))
    ensures accept_valid: replacement <= 0 || replacement > 512 || (change && (current <= 0 || current > 512)) || (!change && current != 0) || result
{
    if replacement <= 0 || replacement > 512 { return false; }
    if change { return current > 0 && current <= 512; }
    return current == 0;
}

fn passwords(change: bool, current: u8[>..]&, replacement: u8[>..]&) -> bool {
    current.clear();
    replacement.clear();
    if change && !env("KCHAT_ADMIN_CURRENT_PASSWORD", current) { return false; }
    return env("KCHAT_ADMIN_NEW_PASSWORD", replacement) && valid_password_lengths(change, current.len, replacement.len);
}

fn webhook(destination: u8[>..]&, authorization: u8[>..]&) -> bool {
    destination.clear();
    authorization.clear();
    let _ = env("KCHAT_ADMIN_WEBHOOK_AUTH", authorization);
    if authorization.len > 512 { return false; }
    for ch in authorization { if ch < 32 || ch >= 127 { return false; } }
    return env("KCHAT_ADMIN_WEBHOOK_URL", destination);
}
