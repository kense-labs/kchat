// Real SQLite WAL integration checks. The caller supplies a fresh path in a private directory.
import std;
import os;
import kboot_orm;
import server.infrastructure.chat_repo;
import server.infrastructure.schema;

fn test_rotation(path: const u8[:]) {
    var db, err = kboot_orm::db_open_sqlite(path);
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());
    var other, other_err = kboot_orm::db_open_sqlite(path);
    assert(other_err.is_ok());
    defer kboot_orm::db_close(other);

    assert(chat_repo::session_expiry(db, "app", "alice", "sid", "old", 10) == 0);
    assert(chat_repo::create_session(db, "app", "sid", "alice", "", "api", "", "old", 10, 20));
    assert(!chat_repo::create_session(other, "app", "sid", "bob", "", "api", "", "other", 11, 21));
    assert(chat_repo::session_expiry(other, "app", "alice", "sid", "old", 19) == 20);
    assert(chat_repo::session_expiry(other, "app", "alice", "sid", "old", 20) == 0);
    assert(chat_repo::session_expiry(other, "app", "bob", "sid", "old", 19) == 0);
    assert(chat_repo::session_expiry(other, "other", "alice", "sid", "old", 19) == 0);
    assert(chat_repo::session_expiry(other, "app", "alice", "other", "old", 19) == 0);
    assert(!chat_repo::rotate_session_token(other, "app", "alice", "sid", "old", "late", 20, 30));
    assert(!chat_repo::rotate_session_token(other, "app", "bob", "sid", "old", "next", 19, 30));
    assert(!chat_repo::rotate_session_token(other, "app", "alice", "sid", "old", "old", 19, 30));

    // Both handles see the original row, only the committed CAS can win.
    assert(kboot_orm::db_exec(db, "BEGIN IMMEDIATE").is_ok());
    assert(chat_repo::rotate_session_token(db, "app", "alice", "sid", "old", "uncommitted", 15, 25));
    assert(chat_repo::session_expiry(other, "app", "alice", "sid", "old", 15) == 20);
    assert(kboot_orm::db_exec(db, "ROLLBACK").is_ok());
    assert(chat_repo::session_expiry(db, "app", "alice", "sid", "uncommitted", 16) == 0);
    assert(chat_repo::rotate_session_token(other, "app", "alice", "sid", "old", "next", 17, 30));
    assert(!chat_repo::rotate_session_token(db, "app", "alice", "sid", "old", "lost", 18, 40));
    assert(!chat_repo::revoke_session_by_hash(db, "app", "alice", "sid", "old", 19));
    assert(chat_repo::session_expiry(db, "app", "alice", "sid", "old", 19) == 0);
}

fn test_recovery(path: const u8[:]) {
    var db, err = kboot_orm::db_open_sqlite(path);
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());
    assert(chat_repo::session_expiry(db, "app", "alice", "sid", "next", 21) == 30);
    assert(chat_repo::revoke_session_by_hash(db, "app", "alice", "sid", "next", 21));
    assert(!chat_repo::rotate_session_token(db, "app", "alice", "sid", "next", "late", 22, 60));
    assert(chat_repo::session_expiry(db, "app", "alice", "sid", "next", 22) == 0);
    assert(kboot_orm::db_exec(db, "DROP TABLE user_sessions").is_ok());
    assert(chat_repo::session_expiry(db, "app", "alice", "sid", "next", 22) == 0);
    assert(!chat_repo::revoke_session_by_hash(db, "app", "alice", "sid", "next", 22));
    assert(!chat_repo::rotate_session_token(db, "app", "alice", "sid", "next", "late", 22, 60));
}

fn main() {
    var dir: u8[>..] = [];
    assert(env("KCHAT_TEST_DIR", dir) && dir.len > 0);
    let path = str(dir[..], "/sessions.db");
    assert(!file_exists(path));
    test_rotation(path);
    test_recovery(path);
    print("session_test: rotation, rollback, reopen and storage error checks passed");
}
