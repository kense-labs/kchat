namespace admin_policy;

// An unavailable account lookup uses role -1 and must fail closed.
fn can_manage_accounts(role: i64) -> bool
    ensures superadmin_allowed: role != 0 || result
    ensures other_roles_denied: role == 0 || !result
{
    return role == 0;
}

fn can_change_account(role: i64, is_self: bool, is_builtin: bool) -> bool
    ensures privileged: !result || role == 0
    ensures protected_accounts: !result || (!is_self && !is_builtin)
    ensures eligible: role != 0 || is_self || is_builtin || result
{
    return role == 0 && !is_self && !is_builtin;
}

// Registration modes 0 closed, 1 open, 2 requires approval.
// Review states 0 absent, 1 pending, 2 approved, 3 rejected.
const ALLOW: i32 = 0;
const UNAVAILABLE: i32 = 18000;
const LOGIN_CLOSED: i32 = 18101;
const REGISTRATION_CLOSED: i32 = 18102;
const PENDING: i32 = 18103;
const REJECTED: i32 = 18104;

fn valid_settings(login: i64, mode: i64) -> bool
    ensures login_flag: !result || (login >= 0 && login <= 1)
    ensures known_mode: !result || (mode >= 0 && mode <= 2)
    ensures accepted: login < 0 || login > 1 || mode < 0 || mode > 2 || result
{
    return login >= 0 && login <= 1 && mode >= 0 && mode <= 2;
}

fn admission(login: i64, mode: i64, member: bool, review: i64) -> i32
    ensures login_gate: result != ALLOW || login == 1
    ensures registration_gate: result != ALLOW || member || mode == 1 || mode == 2
    ensures review_gate: result != ALLOW || member || mode != 2 || review == 2
    ensures pending_blocks: member || review != 1 || result != ALLOW
    ensures rejection_blocks: member || review != 3 || result != ALLOW
    ensures request_only: result != PENDING || (!member && login == 1 && (review == 1 || (mode == 2 && review == 0)))
    ensures existing_login: !member || login != 1 || mode < 0 || mode > 2 || review < 0 || review > 3 || result == ALLOW
    ensures approved_login: login != 1 || mode != 2 || review != 2 || result == ALLOW
    ensures open_signup: login != 1 || mode != 1 || review != 0 || result == ALLOW
{
    if login < 0 || login > 1 || mode < 0 || mode > 2 || review < 0 || review > 3 { return UNAVAILABLE; }
    if login == 0 { return LOGIN_CLOSED; }
    if member { return ALLOW; }
    if mode == 0 { return REGISTRATION_CLOSED; }
    if review == 3 { return REJECTED; }
    if review == 1 || (mode == 2 && review == 0) { return PENDING; }
    return ALLOW;
}

fn review_allowed(role: i64, decision: i64) -> bool
    ensures privileged: !result || role == 0
    ensures terminal: !result || decision == 2 || decision == 3
    ensures complete: role != 0 || (decision != 2 && decision != 3) || result
{
    return role == 0 && (decision == 2 || decision == 3);
}
