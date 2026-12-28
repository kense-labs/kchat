namespace admission_service;

import kboot_orm;
import server.domain.admin_policy;
import server.infrastructure.admission_repo;

fn login_status(db: const kboot_orm::Db&, app: const u8[:]) -> i32 {
    var login: i64 = 0; var mode: i64 = 0;
    if !admission_repo::settings(db, app, login, mode) { return admin_policy::UNAVAILABLE; }
    return admin_policy::admission(login, mode, true, 0);
}

// Called inside the same transaction as enrollment and token issuance.
// The caller commits a pending request without creating a user or session.
fn check_entry(db: const kboot_orm::Db&, app: const u8[:], source: const u8[:],
               subject: const u8[:], member: bool, now: i64) -> i32 {
    var login: i64 = 0; var mode: i64 = 0;
    if !admission_repo::settings(db, app, login, mode) { return admin_policy::UNAVAILABLE; }
    let state: i64 = if member { 0 } else { admission_repo::review_state(db, app, source, subject) };
    let code = admin_policy::admission(login, mode, member, state);
    if code == admin_policy::PENDING && state == 0 && !admission_repo::enqueue(db, app, source, subject, now) {
        return admin_policy::UNAVAILABLE;
    }
    return code;
}
