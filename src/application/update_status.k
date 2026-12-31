namespace update_status;

import src.application.chat_state;
import src.domain.release_info;

// An available release can lack a package for the current OS or architecture.
const PACKAGE_MISSING: i32 = 7;
const CURRENT: i32 = chat_state::UPD_UP_TO_DATE;
const AVAILABLE: i32 = chat_state::UPD_AVAILABLE;

fn checked_status(newer: i32, downloadable: i32) -> i32
    ensures current: newer > 0 || result == CURRENT
    ensures available: newer <= 0 || downloadable <= 0 || result == AVAILABLE
    ensures missing: newer <= 0 || downloadable > 0 || result == PACKAGE_MISSING
    ensures honest: newer <= 0 || result != CURRENT
{
    if newer <= 0 { return CURRENT; }
    if downloadable > 0 { return AVAILABLE; }
    return PACKAGE_MISSING;
}

fn checked_state(rel: const release_info::ReleaseCheck&) -> i32 {
    let newer = release_info::is_newer_version(rel.current_version[..], rel.latest_version[..]);
    return checked_status(if newer { 1 } else { 0 }, if rel.has_update { 1 } else { 0 });
}
