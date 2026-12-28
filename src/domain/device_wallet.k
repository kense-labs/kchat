namespace device_wallet;

// A device key can only be created by an explicit, confirmed setup.
// Existing encrypted wallets must never be reset on an unlock failure.
fn accept_password(setup: bool, exists: bool, length: i64, confirmed: bool) -> bool
    ensures matching_mode: !result || setup != exists
    ensures bounds: !result || (length > 0 && length <= 128)
    ensures confirmation: !result || !setup || (length >= 12 && confirmed)
    ensures unlock: setup || !exists || length <= 0 || length > 128 || result
    ensures provision: !setup || exists || length < 12 || length > 128 || !confirmed || result
{
    return setup != exists && length > 0 && length <= 128 && (!setup || (length >= 12 && confirmed));
}

fn open_provider(success: bool, pending: bool, pairing: bool) -> bool
    ensures only_pairing: !result || (success && pending && pairing)
    ensures first_consent: !success || !pending || !pairing || result
{
    return success && pending && pairing;
}
