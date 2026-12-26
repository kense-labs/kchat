// Disposable loopback services only. No service URLs, passwords, database
// names or key prefixes are inherited from KChat's deployment configuration.
import std;
import os;
import net;
import time;
import kboot_orm;
import server.infrastructure.schema;
import server.infrastructure.chat_repo;
import server.infrastructure.directory_cache;
import server.infrastructure.redis_cache;

fn seed_directory(db: const kboot_orm::Db&) {
    assert(schema::migrate_all(db).is_ok());
    assert(kboot_orm::db_exec(db, "INSERT INTO apps(app_key,app_secret,app_secure_key,created_time,updated_time) VALUES ('org','fixture','fixture',0,0),('other','fixture','fixture',0,0)").is_ok());
    let many = "WITH RECURSIVE ns(n) AS (VALUES (1) UNION ALL SELECT n+1 FROM ns WHERE n<500) ";
    let some = "WITH RECURSIVE ns(n) AS (VALUES (1) UNION ALL SELECT n+1 FROM ns WHERE n<100) ";
    assert(kboot_orm::db_exec(db, str(many, "INSERT INTO users(app_key,user_id,nickname,user_portrait,created_time,updated_time) SELECT 'org','u'||n,'Friend '||n,'portrait'||n,0,n FROM ns")).is_ok());
    assert(kboot_orm::db_exec(db, "INSERT INTO users(app_key,user_id,nickname,created_time,updated_time) VALUES ('org','a','Alice',0,0),('org','b','Bob',0,0),('org','r','Requester',0,0),('other','a','Tenant',0,0),('other','u1','Tenant friend',0,0)").is_ok());
    assert(kboot_orm::db_exec(db, str(many, "INSERT INTO friends(app_key,user_id,friend_id,display_name,created_time,updated_time) SELECT 'org','a','u'||n,'Alias '||n,0,n FROM ns")).is_ok());
    assert(kboot_orm::db_exec(db, "INSERT INTO friends(app_key,user_id,friend_id,display_name,created_time,updated_time) VALUES ('org','b','u1','Bob-only',1,1),('other','a','u1','Tenant-only',1,1)").is_ok());
    assert(kboot_orm::db_exec(db, "INSERT INTO friend_applications(app_key,sponsor_id,recipient_id,status,apply_time,greeting) VALUES ('org','r','a',0,12,'private greeting')").is_ok());
    assert(kboot_orm::db_exec(db, str(some,"INSERT INTO groups(app_key,group_id,group_name,owner_id,created_time,updated_time) SELECT 'org','g'||n,'Room '||n,'a',0,n FROM ns")).is_ok());
    assert(kboot_orm::db_exec(db, str(some,"INSERT INTO group_members(app_key,group_id,member_id,created_time,updated_time) SELECT 'org','g'||n,'a',0,n FROM ns")).is_ok());
    assert(kboot_orm::db_exec(db, "INSERT INTO applications(app_key,app_id,app_name,created_time) VALUES ('org','app','Directory app',1),('other','app','Tenant app',1)").is_ok());
}

fn expect_cached(c: redis_cache::Client&, db: const kboot_orm::Db&, app: const u8[:], user: const u8[:],
                 kind: const u8[:], present: const u8[:], absent: const u8[:]) {
    var first: u8[>..] = [];
    var second: u8[>..] = [];
    assert(directory_cache::load(c, db, app, user, kind, "", first));
    assert(find(first[..], present) >= 0 && find(first[..], absent) < 0);
    let hits = c.stats.hits;
    assert(directory_cache::load(c, db, app, user, kind, "", second));
    assert(second[..] == first[..] && c.stats.hits == hits + 1);
}

fn check_invalidation(c: redis_cache::Client&, db: const kboot_orm::Db&) {
    expect_cached(c, db, "org", "a", "friends", "Alias 500", "Bob-only");
    expect_cached(c, db, "org", "b", "friends", "Bob-only", "Alias 500");
    expect_cached(c, db, "other", "a", "friends", "Tenant-only", "Bob-only");
    expect_cached(c, db, "org", "a", "requests", "private greeting", "Alias 500");
    expect_cached(c, db, "org", "a", "groups", "Room 100", "Tenant-only");
    expect_cached(c, db, "org", "a", "applications", "Directory app", "Tenant app");
    expect_cached(c, db, "other", "a", "applications", "Tenant app", "Directory app");
    var result: u8[>..] = [];
    let before = c.stats;
    assert(directory_cache::load(c, db, "org", "a", "groups", "Room 99", result));
    assert(find(result[..], "Room 99") >= 0 && find(result[..], "Room 100") < 0);
    assert(!directory_cache::load(c, db, "org", "", "friends", "", result) && result.len == 0);
    assert(!directory_cache::load(c, db, "", "a", "friends", "", result) && result.len == 0);
    assert(!directory_cache::load(c, db, "org", "a", "unknown", "", result) && result.len == 0);
    assert(c.stats.hits == before.hits && c.stats.misses == before.misses && c.stats.writes == before.writes);
    // A valid cached page misplaced under another user's key must be ignored
    // and repaired from the database before the next read.
    var source: u8[>..] = [];
    var destination: u8[>..] = [];
    assert(directory_cache::key_for(db, "org", "b", "friends", source));
    assert(directory_cache::key_for(db, "org", "a", "friends", destination));
    assert(source[..] != destination[..] && redis_cache::get(c, source[..], result));
    assert(redis_cache::set(c, destination[..], result[..], 20));
    let repairs = c.stats.writes;
    expect_cached(c, db, "org", "a", "friends", "Alias 500", "Bob-only");
    assert(c.stats.writes == repairs+1);
    assert(kboot_orm::db_begin(db).is_ok());
    assert(kboot_orm::db_exec(db, "UPDATE friends SET display_name='uncommitted' WHERE app_key='org' AND user_id='a' AND friend_id='u500'").is_ok());
    assert(directory_cache::load(c, db, "org", "a", "friends", "", result));
    assert(find(result[..], "uncommitted") >= 0);
    assert(kboot_orm::db_rollback(db).is_ok());
    expect_cached(c, db, "org", "a", "friends", "Alias 500", "uncommitted");
    // The next committed write must not recover an aborted cache generation.
    assert(kboot_orm::db_exec(db, "UPDATE friends SET display_name='committed' WHERE app_key='org' AND user_id='a' AND friend_id='u500'").is_ok());
    expect_cached(c, db, "org", "a", "friends", "committed", "uncommitted");
    assert(kboot_orm::db_exec(db, "UPDATE users SET nickname='current nickname' WHERE app_key='org' AND user_id='u1'").is_ok());
    expect_cached(c, db, "org", "b", "friends", "current nickname", "Tenant friend");
    expect_cached(c, db, "other", "a", "friends", "Tenant friend", "current nickname");
    assert(kboot_orm::db_exec(db, "UPDATE friend_applications SET status=1 WHERE app_key='org' AND recipient_id='a'").is_ok());
    expect_cached(c, db, "org", "a", "requests", "items", "private greeting");
    assert(kboot_orm::db_exec(db, "UPDATE groups SET group_name='renamed' WHERE app_key='org' AND group_id='g100'").is_ok());
    expect_cached(c, db, "org", "a", "groups", "renamed", "Room 100");
    assert(kboot_orm::db_exec(db, "DELETE FROM group_members WHERE app_key='org' AND group_id='g100' AND member_id='a'").is_ok());
    expect_cached(c, db, "org", "a", "groups", "Room 99", "renamed");
    assert(kboot_orm::db_exec(db, "UPDATE applications SET app_name='new app' WHERE app_key='org'").is_ok());
    expect_cached(c, db, "org", "a", "applications", "new app", "Directory app");
}

fn check_fallback(c: redis_cache::Client&, db: const kboot_orm::Db&) {
    // The dummy listener never sends an AUTH reply. A contact update made
    // during the outage must still be visible after the real cache recovers.
    let listener = net::listen_tcp("127.0.0.1", 0);
    assert(listener > 0);
    let real_port = c.port;
    redis_cache::drop_socket(c);
    c.port = net::local_port(listener);
    assert(c.port > 0 && c.port != real_port);
    c.timeout_ms = 12;
    let before = c.stats;
    var out: u8[>..] = [];
    assert(directory_cache::load(c, db, "org", "a", "friends", "", out));
    assert(find(out[..], "committed") >= 0 && c.stats.errors == before.errors + 1);
    assert(kboot_orm::db_exec(db, "UPDATE friends SET display_name='while offline' WHERE app_key='org' AND user_id='a' AND friend_id='u500'").is_ok());
    let count = c.stats.connections;
    assert(directory_cache::load(c, db, "org", "a", "friends", "", out));
    assert(find(out[..], "while offline") >= 0 && c.stats.connections == count && c.stats.errors == before.errors + 1);
    net::close(listener);
    c.port = real_port;
    c.timeout_ms = 100;
    sleep_ms(270);
    expect_cached(c, db, "org", "a", "friends", "while offline", "committed");
    assert(c.delay_ms == 0 && c.stats.connections == count+1);
}

fn benchmark(c: redis_cache::Client&, db: const kboot_orm::Db&, groups: bool) {
    let kind = if groups { "groups" } else { "friends" };
    let rounds: i64 = 25;
    var expected: u8[>..] = [];
    var out: u8[>..] = [];
    var start: i64 = 0;
    for i in (rounds + 1) {
        if i == 1 { start = time::monotonic_ns(); }
        expected.clear();
        if groups { assert(chat_repo::list_my_groups_json(db,"org","a","",expected)); }
        else { assert(chat_repo::contact_list(db,"org","a",false,expected)); }
    }
    let uncached = (time::monotonic_ns() - start) / rounds;
    assert(expected.len > 10000);
    assert(directory_cache::load(c, db, "org", "a", kind, "", out) && out[..] == expected[..]);
    let hits = c.stats.hits;
    start = time::monotonic_ns();
    for i in rounds {
        out.clear();
        assert(directory_cache::load(c, db, "org", "a", kind, "", out));
    }
    let cached = (time::monotonic_ns() - start) / rounds;
    assert(c.stats.hits == hits + rounds && out[..] == expected[..]);
    print(db.driver[..], " ", kind, " bytes=", expected.len, " rounds=", rounds, " ns/list database=", uncached, " redis=", cached, "\n");
}

fn run_suite(db: const kboot_orm::Db&) {
    seed_directory(db);
    var c = redis_cache::Client { .. };
    assert(directory_cache::open(c, db) && c.enabled);
    defer redis_cache::close(c);
    benchmark(c, db, false);
    benchmark(c, db, true);
    let hits = c.stats.hits;
    assert(kboot_orm::db_exec(db, "UPDATE groups SET updated_time=updated_time+1 WHERE app_key='org' AND group_id='g1'").is_ok());
    expect_cached(c, db, "org", "a", "friends", "Alias 500", "Bob-only");
    assert(c.stats.hits == hits + 2);
    check_invalidation(c, db);
    check_fallback(c, db);
    if db.driver[..] == "postgres" {
        expect_cached(c, db, "org", "a", "applications", "new app", "Tenant app");
        assert(kboot_orm::db_exec(db, "TRUNCATE TABLE applications").is_ok());
        expect_cached(c, db, "org", "a", "applications", "[]", "new app");
        expect_cached(c, db, "other", "a", "applications", "[]", "Tenant app");
        expect_cached(c, db, "other", "a", "friends", "Tenant friend", "while offline");
        expect_cached(c, db, "org", "a", "friends", "while offline", "Tenant friend");
    }
    print(db.driver[..], " directory tests passed with ", c.stats.hits, " cache hits\n");
}

fn main() {
    var port: u8[>..] = [];
    var password: u8[>..] = [];
    assert(env("KCHAT_REDIS_TEST_PORT", port) && env("KCHAT_REDIS_TEST_PASSWORD", password));
    let n, ok = parse_int(port[..]);
    assert(ok && n >= 49152 && n <= 65535 && password.len >= 16);
    assert(setenv("KCHAT_REDIS_HOST", "127.0.0.1"));
    assert(setenv("KCHAT_REDIS_PORT", port[..]));
    assert(setenv("KCHAT_REDIS_PASSWORD", password[..]));
    assert(setenv("KCHAT_REDIS_TIMEOUT_MS", "100"));
    assert(setenv("KCHAT_REDIS_PREFIX", str("kchat-directory-test-",time::wall_ns())));
    var pg_port: u8[>..] = [];
    if env("KCHAT_DIRECTORY_TEST_PG_PORT", pg_port) && pg_port.len > 0 {
        let pg_n, pg_ok = parse_int(pg_port[..]);
        assert(pg_ok && pg_n >= 49152 && pg_n <= 65535 && pg_n != n);
        var pass: u8[>..] = [];
        assert(env("KCHAT_DIRECTORY_TEST_PG_PASSWORD", pass) && pass.len >= 16);
        var pg, err = kboot_orm::db_open_postgres("127.0.0.1",pg_n as! i32,"kchat_directory",pass[..],"kchat_directory");
        assert(err.is_ok());
        defer kboot_orm::db_close(pg);
        assert(kboot_orm::db_exec(pg,"CREATE SCHEMA kchat_directory_isolated").is_ok());
        assert(kboot_orm::db_exec(pg,"SET search_path TO kchat_directory_isolated").is_ok());
        run_suite(pg);
        return;
    }
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-directory-", dir));
    defer { assert(os::remove_dir_all(dir[..])); };
    var db, issue = kboot_orm::db_open_sqlite(str(dir[..],"/directory.db"));
    assert(issue.is_ok());
    defer kboot_orm::db_close(db);
    run_suite(db);
}
