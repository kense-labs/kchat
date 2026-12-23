// Real SQLite WAL integration checks. The caller supplies a fresh path in a private directory.
import std;
import os;
import kboot_orm;
import server.infrastructure.chat_repo;
import server.infrastructure.db_dialect;
import server.infrastructure.schema;
import server.infrastructure.update_proxy;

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

fn test_db_dialect() {
    assert(db_dialect::is_network_url("postgres://u:p@127.0.0.1:5432/kchat"));
    assert(db_dialect::is_network_url("postgresql://u:p@db.internal:5432/kchat"));
    assert(!db_dialect::is_network_url("./data/kchat.db"));
    assert(!db_dialect::is_network_url("sqlite:///tmp/kchat.db"));

    var lbl: u8[>..] = [];
    db_dialect::display_label("postgres://kchat:SuperSecret99@127.0.0.1:5432/kchat", lbl);
    assert(lbl[..] == "postgres://***@127.0.0.1:5432/kchat");
    assert(find(lbl[..], "SuperSecret99") < 0);
    db_dialect::display_label("./data/kchat.db", lbl);
    assert(lbl[..] == "./data/kchat.db");

    var pg_ddl: u8[>..] = [];
    db_dialect::translate_ddl_for_pg(
        "CREATE TABLE t (id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER NOT NULL, name TEXT NOT NULL);",
        pg_ddl);
    assert(pg_ddl[..] == "CREATE TABLE t (id BIGSERIAL PRIMARY KEY, ts BIGINT NOT NULL, name TEXT NOT NULL);");

    let db_sq = kboot_orm::Db { handle: 0, driver: "sqlite" };
    let db_pg = kboot_orm::Db { handle: 0, driver: "postgres" };
    assert(db_dialect::driver_name(db_sq) == "SQLite WAL");
    assert(db_dialect::driver_name(db_pg) == "PostgreSQL");

    var expr: u8[>..] = [];
    db_dialect::contains_ci_sql(db_sq, "u.nickname", "?", expr);
    assert(expr[..] == "instr(lower(u.nickname),lower(?))>0");
    expr.clear();
    db_dialect::contains_ci_sql(db_pg, "u.nickname", "?", expr);
    assert(expr[..] == "strpos(lower(u.nickname),lower(?))>0");

    assert(find(db_dialect::msg_searchable_body_sql(db_sq), "json_valid") >= 0);
    assert(find(db_dialect::msg_searchable_body_sql(db_pg), "pg_input_is_valid") >= 0);
    assert(find(db_dialect::group_faces_json_subquery(db_sq), "json_group_array") >= 0);
    assert(find(db_dialect::group_faces_json_subquery(db_pg), "json_agg") >= 0);
}

fn test_update_proxy_cache_and_lock(base_dir: const u8[:]) {
    let cache = str(base_dir, "/upd_cache");
    assert(os::make_dir_all(str(cache[..], "/v0.1.0")[..]));
    assert(os::make_dir_all(str(cache[..], "/v0.2.2")[..]));
    assert(os::make_dir_all(str(cache[..], "/v0.2.3")[..]));
    assert(os::make_dir_all(str(cache[..], "/v0.2.4")[..]));
    assert(os::make_dir_all(str(cache[..], "/v0.10.0")[..]));
    // SemVer ranking: v0.10.0 > v0.2.4 > v0.2.3 > v0.2.2 > v0.1.0
    assert(update_proxy::parse_tag_rank("v0.10.0") > update_proxy::parse_tag_rank("v0.2.4"));
    assert(update_proxy::parse_tag_rank("v0.2.4") > update_proxy::parse_tag_rank("v0.2.3"));
    let pruned = update_proxy::prune_old_tag_caches(cache[..], "v0.2.4", 3);
    assert(pruned == 2);
    assert(os::is_dir(str(cache[..], "/v0.2.4")[..]));
    assert(os::is_dir(str(cache[..], "/v0.10.0")[..]));
    assert(os::is_dir(str(cache[..], "/v0.2.3")[..]));
    assert(!os::is_dir(str(cache[..], "/v0.2.2")[..]));
    assert(!os::is_dir(str(cache[..], "/v0.1.0")[..]));

    // Singleflight lock mutual exclusion + release + stale recovery
    let lk = str(cache[..], "/.asset.lk");
    assert(update_proxy::try_acquire_lock(lk[..], 60000));
    assert(!update_proxy::try_acquire_lock(lk[..], 60000));
    // Simulate crashed leader with old timestamp -> stale lock must be reaped
    assert(os::write_file_atomic(str(lk[..], "/ts")[..], "1000"));
    assert(update_proxy::try_acquire_lock(lk[..], 60000));
    update_proxy::release_lock(lk[..]);
    assert(!os::is_dir(lk[..]));
}

fn main() {
    test_db_dialect();
    var dir: u8[>..] = [];
    assert(env("KCHAT_TEST_DIR", dir) && dir.len > 0);
    let path = str(dir[..], "/sessions.db");
    assert(!file_exists(path));
    test_rotation(path);
    test_recovery(path);
    test_update_proxy_cache_and_lock(dir[..]);
    print("session_test: db_dialect, rotation, rollback, reopen, storage error & update_proxy lock/prune checks passed\n");
}
