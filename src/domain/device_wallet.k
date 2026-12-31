namespace device_wallet;

// A device key can only be created by an explicit, confirmed setup.
// Existing encrypted wallets must never be reset on an unlock failure.
fn accept_password(setup: bool, exists: bool, length: i64, confirmed: bool) -> bool
    ensures matching_mode: !result || setup != exists
    ensures bounds: !result || (length > 0 && length <= 128)
    ensures confirmation: !result || !setup || (length >= 8 && confirmed)
    ensures unlock: setup || !exists || length <= 0 || length > 128 || result
    ensures provision: !setup || exists || length < 8 || length > 128 || !confirmed || result
{
    return setup != exists && length > 0 && length <= 128 && (!setup || (length >= 8 && confirmed));
}
fn open_provider(success: bool, pending: bool, pairing: bool) -> bool
    ensures only_pairing: !result || (success && pending && pairing)
    ensures first_consent: !success || !pending || !pairing || result
{
    return success && pending && pairing;
}

// KCB1 has a four-byte header, a 64-byte scope and one 80-byte KCW1 record.
fn backup_shape(size: i64, envelope: bool, record: bool) -> bool
    ensures exact: result == (size == 148 && envelope && record)
{
    return size == 148 && envelope && record;
}

fn can_restore(valid: bool, same_scope: bool, exists: bool, password_bytes: i64) -> bool
    ensures no_overwrite: !result || !exists
    ensures scoped: !result || (valid && same_scope)
    ensures bounded: !result || (password_bytes > 0 && password_bytes <= 128)
    ensures eligible: !valid || !same_scope || exists || password_bytes <= 0 || password_bytes > 128 || result
{
    return valid && same_scope && !exists && password_bytes > 0 && password_bytes <= 128;
}
