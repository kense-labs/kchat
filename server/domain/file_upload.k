// A file ID is reserved once. Only the original bytes may complete a pending upload.
namespace file_upload;

import std;
import server.domain.types;

const UNAVAILABLE: i32 = -1;
const CONFLICT: i32 = 0;
const RESERVED: i32 = 1;
const RESUMING: i32 = 2;
const PUBLISHED: i32 = 3;

fn valid_id_length(size_bytes: i64) -> bool
    ensures bounded: result == (size_bytes > 0 && size_bytes <= 64)
{
    return size_bytes > 0 && size_bytes <= 64;
}

fn valid_id(id: const u8[:]) -> bool {
    return valid_id_length(id.len) && id != "." && find(id, "\x00") < 0 && types::is_safe_file_id(id);
}

fn can_resume(pending: bool, same_owner: bool, same_backend: bool, same_size: bool, same_digest: bool) -> bool
    ensures immutable: !result || (pending && same_owner && same_backend && same_size && same_digest)
    ensures recoverable: !pending || !same_owner || !same_backend || !same_size || !same_digest || result
{
    return pending && same_owner && same_backend && same_size && same_digest;
}

fn can_read(ready: bool, same_owner: bool, enabled: bool, legacy: bool, same_backend: bool) -> bool
    ensures visible: !result || (ready && same_owner && enabled)
    ensures isolated: !result || legacy || same_backend
    ensures available: !ready || !same_owner || !enabled || (!legacy && !same_backend) || result
{
    return ready && same_owner && enabled && (legacy || same_backend);
}

// An existing object is evidence of a completed write only during recovery.
fn can_adopt(claim: i32, exact_bytes: bool) -> bool
    ensures verified_retry: !result || (claim == RESUMING && exact_bytes)
    ensures recoverable: claim != RESUMING || !exact_bytes || result
{
    return claim == RESUMING && exact_bytes;
}
