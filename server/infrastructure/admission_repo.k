namespace admission_repo;

import std;
import kboot_orm;
import server.domain.admin_policy;
import server.domain.admin_page;
import server.infrastructure.admin_directory;
import server.domain.json_codec;
import server.infrastructure.chat_repo;

fn settings(db: const kboot_orm::Db&, app: const u8[:], login: i64&, mode: i64&) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "SELECT COALESCE(p.login_enabled, 1), COALESCE(p.registration_mode, 1) FROM apps a LEFT JOIN admission_policies p ON p.app_key = a.app_key WHERE a.app_key = ?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    login = kboot_orm::sqlite_col_int(st, 0);
    mode = kboot_orm::sqlite_col_int(st, 1);
    return admin_policy::valid_settings(login, mode);
}

fn save(db: const kboot_orm::Db&, app: const u8[:], login: i64, mode: i64, actor: const u8[:], now: i64) -> bool {
    if !admin_policy::valid_settings(login, mode) { return false; }
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO admission_policies(app_key,login_enabled,registration_mode,updated_by,updated_time) VALUES(?,?,?,?,?) ON CONFLICT(app_key) DO UPDATE SET login_enabled=excluded.login_enabled,registration_mode=excluded.registration_mode,updated_by=excluded.updated_by,updated_time=excluded.updated_time");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_int(st, 2, login);
    let _ = kboot_orm::sqlite_bind_int(st, 3, mode);
    let _ = kboot_orm::sqlite_bind_text(st, 4, actor);
    let _ = kboot_orm::sqlite_bind_int(st, 5, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn review_state(db: const kboot_orm::Db&, app: const u8[:], source: const u8[:], subject: const u8[:]) -> i64 {
    let st, e = kboot_orm::db_prepare(db,
        "SELECT state FROM registration_requests WHERE app_key=? AND source=? AND subject=?");
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, source);
    let _ = kboot_orm::sqlite_bind_text(st, 3, subject);
    let step = kboot_orm::sqlite_step(st);
    if step == kboot_orm::SQLITE_DONE { return 0; }
    if step != kboot_orm::SQLITE_ROW { return -1; }
    return kboot_orm::sqlite_col_int(st, 0);
}

fn enqueue(db: const kboot_orm::Db&, app: const u8[:], source: const u8[:], subject: const u8[:], now: i64) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO registration_requests(app_key,source,subject,state,created_time) VALUES(?,?,?,1,?) ON CONFLICT(app_key,source,subject) DO NOTHING");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, source);
    let _ = kboot_orm::sqlite_bind_text(st, 3, subject);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn decide(db: const kboot_orm::Db&, app: const u8[:], id: i64, decision: i64, actor: const u8[:], now: i64) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "UPDATE registration_requests SET state=?, reviewed_by=?, reviewed_time=? WHERE app_key=? AND id=? AND state=1 RETURNING id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_int(st, 1, decision);
    let _ = kboot_orm::sqlite_bind_text(st, 2, actor);
    let _ = kboot_orm::sqlite_bind_int(st, 3, now);
    let _ = kboot_orm::sqlite_bind_text(st, 4, app);
    let _ = kboot_orm::sqlite_bind_int(st, 5, id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn requests(db: const kboot_orm::Db&, app: const u8[:], page: admin_page::Page&, out: u8[>..]&) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "SELECT id,source,subject,state,created_time,reviewed_by,reviewed_time FROM registration_requests WHERE app_key=? AND ((state=1 AND ?=1 AND id<?) OR (state!=1 AND (?=1 OR id<?))) ORDER BY CASE WHEN state=1 THEN 0 ELSE 1 END,id DESC LIMIT ?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let pending: i64 = if page.pending { 1 } else { 0 };
    if kboot_orm::sqlite_bind_text(st, 1, app) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 2, pending) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 3, page.before_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 4, pending) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 5, page.before_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 6, admin_page::fetch_count(page.size)) != kboot_orm::SQLITE_OK { return false; }
    out.append("{\"items\":[");
    var count: i64 = 0;
    var step = kboot_orm::sqlite_step(st);
    while step == kboot_orm::SQLITE_ROW {
        var source: u8[>..] = []; var subject: u8[>..] = []; var actor: u8[>..] = [];
        chat_repo::col_str(st, 1, source);
        chat_repo::col_str(st, 2, subject);
        chat_repo::col_str(st, 5, actor);
        if count == page.size { page.more = true; break; }
        if count > 0 { out.push(','); }
        count += 1;
        page.before_id = kboot_orm::sqlite_col_int(st, 0);
        page.pending = kboot_orm::sqlite_col_int(st, 3) == 1;
        out.push('{');
        json_codec::jb_i64(out, "id", kboot_orm::sqlite_col_int(st, 0), false);
        json_codec::jb_str(out, "source", source[..], true);
        json_codec::jb_str(out, "subject", subject[..], true);
        json_codec::jb_i64(out, "reviewState", kboot_orm::sqlite_col_int(st, 3), true);
        json_codec::jb_i64(out, "createdTime", kboot_orm::sqlite_col_int(st, 4), true);
        json_codec::jb_str(out, "reviewedBy", actor[..], true);
        json_codec::jb_i64(out, "reviewedTime", kboot_orm::sqlite_col_int(st, 6), true);
        out.push('}');
        step = kboot_orm::sqlite_step(st);
    }
    admin_directory::finish(page, out);
    return page.more || step == kboot_orm::SQLITE_DONE;
}
