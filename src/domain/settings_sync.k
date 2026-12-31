namespace settings_sync;

const THEME_SYSTEM: i32 = 0;
const THEME_DARK:   i32 = 1;
const THEME_LIGHT:  i32 = 2;
// Users do not need to understand theme modes: new installs follow the OS.
const DEFAULT_THEME_MODE: i64 = THEME_SYSTEM;

fn valid_theme_mode(mode: i64) -> bool
    ensures bounds: result == (mode >= 0 && mode <= 2)
{
    return mode >= 0 && mode <= 2;
}

fn effective_dark(mode: i64, system_dark: bool) -> bool
    ensures exact: result == (mode == THEME_DARK || (mode != THEME_LIGHT && system_dark))
{
    if mode == THEME_DARK { return true; }
    if mode == THEME_LIGHT { return false; }
    return system_dark;
}

// At most one settings request is in flight per account. A write remains
// dirty until its own acknowledgement matches the current local snapshot.
struct Pending {
    seq: i64 = 0,
    auth_seq: i64 = 0,
    push: bool = false,
    snapshot: u8[..512] = "",
    deadline_ms: i64 = 0,
    retry_ms: i64 = 0,
    delay_ms: i64 = 0,
}

fn matches(active: bool, session: i64, sent_session: i64, response_session: i64,
           request: i64, response: i64, same_kind: bool) -> bool
    ensures current_login: !result || (active && session == sent_session && sent_session == response_session)
    ensures same_request: !result || (request > 0 && request == response && same_kind)
    ensures delivered: !active || session != sent_session || response_session != session ||
        request <= 0 || request != response || !same_kind || result
{
    return active && session == sent_session && session == response_session &&
        request > 0 && response == request && same_kind;
}

fn can_apply_pull(success: bool, dirty: bool) -> bool
    ensures local_priority: result == (success && !dirty)
{
    return success && !dirty;
}

fn needs_push(success: bool, unchanged: bool) -> bool
    ensures confirmed_snapshot: !result == (success && unchanged)
{
    return !success || !unchanged;
}
