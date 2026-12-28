// A wallet is a sign-in method. The user_id remains the identity for all chat data.
namespace wallet_link;

import std;

fn may_link(source_signed: bool, target_signed: bool, primary_owner: bool,
            distinct: bool, target_free: bool, login_open: bool, banned: bool) -> bool
    ensures dual_consent: !result || (source_signed && target_signed)
    ensures original_only: !result || primary_owner
    ensures no_merge: !result || (distinct && target_free)
    ensures access: !result || (login_open && !banned)
    ensures eligible: !source_signed || !target_signed || !primary_owner || !distinct || !target_free || !login_open || banned || result
{
    return source_signed && target_signed && primary_owner && distinct && target_free && login_open && !banned;
}

fn may_create(existing: bool, linking: bool, sign_in_only: bool) -> bool
    ensures no_duplicates: !result || !existing
    ensures migration_never_registers: !result || (!linking && !sign_in_only)
    ensures enrollment: existing || linking || sign_in_only || result
{
    return !existing && !linking && !sign_in_only;
}

// Separate purpose from an ordinary sign-in. Both wallets sign the same
// server-reconstructed bytes, including the live, workspace-scoped challenge.
fn consent_message(challenge: const u8[:], app: const u8[:], source: const u8[:],
                   target: const u8[:], out: u8[>..]&) {
    out.clear();
    format(out, "KChat: authorize an additional sign-in wallet\nOriginal: ", source,
           "\nNew: ", target, "\nApplication: ", app,
           "\nThe new wallet can access this account and its messages. No funds will move.\n\n", challenge);
}

// Only a verified original address can be recorded as a primary identity.
// An additional sign-in address must never replace it.
fn may_adopt_primary(existing: bool, original: bool, signed: bool, banned: bool) -> bool
    ensures authenticated_owner: !result || (existing && original && signed)
    ensures ban_respected: !result || !banned
    ensures automatic: !existing || !original || !signed || banned || result
{
    return existing && original && signed && !banned;
}

// Separate a device's proof of possession from web sign-in and account creation.
fn device_message(challenge: const u8[:], app: const u8[:], target: const u8[:],
                  platform: const u8[:], out: u8[>..]&) {
    out.clear();
    format(out, "KChat device sign-in\nApplication: ", app, "\nPlatform: ", platform,
           "\nDevice wallet: ", target, "\n\n", challenge);
}

fn device_consent(challenge: const u8[:], app: const u8[:], source: const u8[:], target: const u8[:],
                  platform: const u8[:], out: u8[>..]&) {
    out.clear();
    format(out, "KChat: grant this device ongoing access to my account and chats. No funds will move.\nOriginal: ",
           source, "\nApplication: ", app, "\nPlatform: ", platform, "\nDevice wallet: ", target, "\n\n", challenge);
}

fn may_pair(verified: bool, owns_challenge: bool, unclaimed: bool, login_open: bool) -> bool
    ensures possession: !result || (verified && owns_challenge)
    ensures no_replacement: !result || (unclaimed && login_open)
    ensures available: !verified || !owns_challenge || !unclaimed || !login_open || result
{
    return verified && owns_challenge && unclaimed && login_open;
}
