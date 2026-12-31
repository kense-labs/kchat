// Pure KChat Wallet login rules. Zero I/O.

namespace wallet_login;

import std;

const STATUS_PENDING: i64 = 0;
const STATUS_AUTHORIZED: i64 = 1;
const STATUS_CONSUMED: i64 = 2;
const TTL_MS: i64 = 300000;
const ID_LEN: i64 = 24;
const SIG_MIN: i64 = 130;

fn alnum_byte(c: u8) -> bool
    ensures letters: result == ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z'))
{
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

fn valid_id(value: const u8[:]) -> bool {
    if value.len != 24 { return false; }
    for c in value {
        if !alnum_byte(c) { return false; }
    }
    return true;
}

fn signature_ready(id_len: i64, sig_len: i64) -> bool
    ensures bounded: !result || sig_len >= 130
{
    return id_len > 0 && sig_len >= 130;
}

fn native_platform(platform: const u8[:]) -> bool {
    return platform == "desktop" || platform == "android" || platform == "ios";
}

fn expired_after(expires_time: i64, now: i64) -> bool
    ensures exact: result == (now > expires_time)
{
    return now > expires_time;
}

fn still_open(expires_time: i64, now: i64) -> bool
    ensures exact: result == (expires_time >= now)
{
    return expires_time >= now;
}

fn admission_status(status: i64) -> bool
    ensures exact: result == (status >= 18101 && status <= 18104)
{
    return status >= 18101 && status <= 18104;
}

fn may_claim(status: i64) -> bool
    ensures exact: result == (status == 0)
{
    return status == STATUS_PENDING;
}

fn may_consume(status: i64) -> bool
    ensures exact: result == (status == 1)
{
    return status == STATUS_AUTHORIZED;
}

fn secret_present(stored_len: i64, matched: bool) -> bool
    ensures empty_rejected: stored_len != 0 || !result
    ensures matched_required: matched || !result
{
    return stored_len > 0 && matched;
}

fn build_sign_message(workspace: const u8[:], nonce: const u8[:], now: i64, out: u8[>..]&) {
    out.clear();
    out.append("KChat Wallet Sign-In\nWorkspace: ");
    out.append(workspace);
    out.append("\nNonce: ");
    out.append(nonce);
    out.append("\nIssued At: ");
    format(out, now);
}

fn build_device_proof(app_key: const u8[:], platform: const u8[:], address: const u8[:],
                      message: const u8[:], out: u8[>..]&) {
    out.clear();
    format(out, "KChat device sign-in\nApplication: ", app_key, "\nPlatform: ", platform,
           "\nDevice wallet: ", address, "\n\n", message);
}

fn poll_label(platform: const u8[:], label_out: u8[>..]&, platform_out: u8[>..]&) {
    label_out.clear();
    platform_out.clear();
    if platform == "android" {
        label_out.append("KChat Android");
        platform_out.append("android");
        return;
    }
    if platform == "ios" {
        label_out.append("KChat iOS");
        platform_out.append("ios");
    }
}
