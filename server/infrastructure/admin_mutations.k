// Administrative batches are all-or-nothing. A successful statement that
// matched no target cannot authorize a success response.
namespace admin_mutations;

import std;
import kboot_orm;
import server.domain.admin_policy;
import server.infrastructure.chat_repo;

fn changed(st: u64) -> bool {
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn scoped(db: const kboot_orm::Db&, sql: const u8[:], app: const u8[:], key: const u8[:]) -> bool {
    let st,e = kboot_orm::db_prepare(db,sql);
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    return kboot_orm::sqlite_bind_text(st,1,app) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,2,key) == kboot_orm::SQLITE_OK && changed(st);
}

fn moderate(db: const kboot_orm::Db&, app: const u8[:], user: const u8[:], ban: bool, now: i64) -> bool {
    let update = if ban { "UPDATE users SET status=1 WHERE app_key=? AND user_id=? RETURNING user_id" }
                 else { "UPDATE users SET status=0 WHERE app_key=? AND user_id=? RETURNING user_id" };
    if !scoped(db,update,app,user) { return false; }
    let sql = if ban {
        "INSERT INTO ban_users(app_key,user_id,end_time,scope_key,created_time) VALUES(?,?,0,'default',?) ON CONFLICT(app_key,user_id,scope_key) DO UPDATE SET end_time=0,created_time=excluded.created_time"
    } else { "DELETE FROM ban_users WHERE app_key=? AND user_id=?" };
    let st,e = kboot_orm::db_prepare(db,sql);
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    return kboot_orm::sqlite_bind_text(st,1,app) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,2,user) == kboot_orm::SQLITE_OK &&
           (!ban || kboot_orm::sqlite_bind_int(st,3,now) == kboot_orm::SQLITE_OK) &&
           kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn mutate(db: const kboot_orm::Db&, op: const u8[:], app: const u8[:], key: const u8[:], value: i64,
          now: i64, actor: const u8[:], role: i64) -> bool {
    if op == "remove_account" || op == "disable_account" {
        if !admin_policy::can_change_account(role,key == actor,key == "admin") { return false; }
        let sql = if op == "remove_account" { "DELETE FROM accounts WHERE account=? RETURNING id" }
                  else { "UPDATE accounts SET state=?,updated_time=? WHERE account=? RETURNING id" };
        let st,e = kboot_orm::db_prepare(db,sql);
        if !e.is_ok() { return false; }
        defer kboot_orm::sqlite_finalize(st);
        if op == "remove_account" {
            return kboot_orm::sqlite_bind_text(st,1,key) == kboot_orm::SQLITE_OK && changed(st);
        }
        return (value == 0 || value == 1) && kboot_orm::sqlite_bind_int(st,1,value) == kboot_orm::SQLITE_OK &&
               kboot_orm::sqlite_bind_int(st,2,now) == kboot_orm::SQLITE_OK &&
               kboot_orm::sqlite_bind_text(st,3,key) == kboot_orm::SQLITE_OK && changed(st);
    }
    if app.len == 0 { return false; }
    if op == "ban" || op == "unban" { return moderate(db,app,key,op == "ban",now); }
    if op == "dissolve_group" { return chat_repo::remove_group_rows(db,app,key); }
    if op == "delete_message" {
        return scoped(db,"UPDATE messages SET is_delete=1 WHERE app_key=? AND msg_id=? RETURNING msg_id",app,key);
    }
    if op == "delete_application" {
        return scoped(db,"DELETE FROM applications WHERE app_key=? AND app_id=? RETURNING app_id",app,key);
    }
    if op == "delete_word" {
        return scoped(db,"DELETE FROM sensitive_words WHERE app_key=? AND word=? RETURNING id",app,key);
    }
    if op == "set_word" {
        let st,e = kboot_orm::db_prepare(db,
            "INSERT INTO sensitive_words(app_key,word,word_type,created_time) VALUES(?,?,?,?) ON CONFLICT(app_key,word) DO UPDATE SET word_type=excluded.word_type,created_time=excluded.created_time RETURNING id");
        if !e.is_ok() { return false; }
        defer kboot_orm::sqlite_finalize(st);
        return kboot_orm::sqlite_bind_text(st,1,app) == kboot_orm::SQLITE_OK &&
               kboot_orm::sqlite_bind_text(st,2,key) == kboot_orm::SQLITE_OK &&
               kboot_orm::sqlite_bind_int(st,3,value) == kboot_orm::SQLITE_OK &&
               kboot_orm::sqlite_bind_int(st,4,now) == kboot_orm::SQLITE_OK && changed(st);
    }
    return false;
}

fn batch(db: const kboot_orm::Db&, op: const u8[:], app: const u8[:], targets: const u8[:], now: i64,
         value: i64 = 0, actor: const u8[:] = "", role: i64 = -1) -> bool {
    if targets.len == 0 || !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    var pos: i64 = 0;
    while pos < targets.len {
        let nl = find(targets[pos..],"\n");
        let end = if nl < 0 { targets.len } else { pos+nl };
        if end <= pos || !mutate(db,op,app,targets[pos..end],value,now,actor,role) { return false; }
        if nl < 0 { break; }
        pos = end+1;
    }
    committed = kboot_orm::db_commit(db).is_ok();
    return committed;
}
