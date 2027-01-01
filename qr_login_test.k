// SQLite WAL checks for the QR desktop-login ticket protocol.
import std;
import os;
import kboot_ddd;
import kboot_orm;
import json;
import server.domain.types;
import server.domain.json_codec;
import server.domain.qr_login;
import server.infrastructure.schema;
import server.infrastructure.chat_repo;
import server.infrastructure.qr_login_repo;
import server.infrastructure.db_dialect;
import server.application.qr_login_service;

var CLAIM_PATH: u8[256] = [0; 256];
var CLAIM_PATH_LEN: i64 = 0;
var CLAIM_DIR: u8[256] = [0; 256];
var CLAIM_DIR_LEN: i64 = 0;
var CLAIM_TICKET: u8[32] = [0; 32];
var CLAIM_TICKET_LEN: i64 = 0;
var CLAIM_SECRET: u8[32] = [0; 32];
var CLAIM_SECRET_LEN: i64 = 0;

fn copy_fixed(dst: u8[:], src: const u8[:]) -> i64 {
    let n = if src.len < dst.len { src.len } else { dst.len };
    for i in n { dst[i] = src[i]; }
    return n;
}

fn seed_user(db: const kboot_orm::Db&, user_id: const u8[:], nickname: const u8[:]) {
    let now = kboot_ddd::now_ms();
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO users(app_key, user_id, nickname, user_portrait, user_type, phone, email, login_account, login_pass, created_time, updated_time) VALUES('kchat', ?, ?, '', 0, '', '', ?, '', ?, ?)");
    assert(err.is_ok());
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, nickname);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let _ = kboot_orm::sqlite_bind_int(st, 5, now);
    assert(kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE);
}

fn load_app(db: const kboot_orm::Db&, app: types::AppInfo&) {
    assert(chat_repo::find_app_by_key(db, "kchat", app));
}

fn data_field(reply: const qr_login_service::Reply&, key: const u8[:], out: u8[>..]&) -> bool {
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(reply.data[..], nodes, dec);
    if perr.len > 0 || !root { return false; }
    return json_codec::j_str(root, key, out);
}

fn open_db(path: const u8[:]) -> kboot_orm::Db {
    var db, err = kboot_orm::db_open_sqlite(path);
    assert(err.is_ok());
    db_dialect::apply_session_pragmas(db);
    return db;
}

thread_fn claim_worker(idx: i64) {
    var path: u8[>..] = [];
    path.append(CLAIM_PATH[..CLAIM_PATH_LEN]);
    var ticket: u8[>..] = [];
    ticket.append(CLAIM_TICKET[..CLAIM_TICKET_LEN]);
    var secret: u8[>..] = [];
    secret.append(CLAIM_SECRET[..CLAIM_SECRET_LEN]);
    var db = open_db(path[..]);
    defer kboot_orm::db_close(db);
    var app = types::AppInfo { .. };
    load_app(db, app);
    var reply = qr_login_service::Reply { .. };
    qr_login_service::poll_ticket(db, app, ticket[..], secret[..], false, kboot_ddd::now_ms(), reply);
    var status: u8[>..] = [];
    var mark: u8[>..] = [];
    mark.append(CLAIM_DIR[..CLAIM_DIR_LEN]);
    mark.append("/claim-");
    format(mark, idx);
    if reply.code == 0 && data_field(reply, "status", status) && status[..] == "authorized" {
        assert(write_file(mark[..], "1"));
    } else {
        assert(write_file(mark[..], "0"));
    }
}

fn test_protocol(dir: const u8[:], path: const u8[:]) {
    var db = open_db(path);
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());
    assert(schema::migrate_all(db).is_ok());
    seed_user(db, "alice", "Alice");
    seed_user(db, "bob", "Bob");
    var app = types::AppInfo { .. };
    load_app(db, app);
    let now = kboot_ddd::now_ms();

    var created = qr_login_service::Reply { .. };
    qr_login_service::create_ticket(db, app, "Desk\x01A", "http://127.0.0.1:9000", now, created);
    assert(created.code == 0);
    var ticket_id: u8[>..] = [];
    var poll_secret: u8[>..] = [];
    var payload: u8[>..] = [];
    assert(data_field(created, "ticket_id", ticket_id) && ticket_id.len == 24);
    assert(data_field(created, "poll_secret", poll_secret) && poll_secret.len == 24);
    assert(data_field(created, "qr_payload", payload));
    assert(starts_with(payload[..], "kchat://qr-login/"));
    assert(find(payload[..], poll_secret[..]) < 0);
    var stored = qr_login_repo::TicketRow { .. };
    assert(qr_login_repo::find_ticket(db, "kchat", ticket_id[..], stored));
    assert(stored.poll_secret_hash[..] != poll_secret[..]);
    assert(stored.device_name[..] == "DeskA");
    assert(qr_login_repo::STATUS_PENDING == qr_login::STATUS_PENDING);
    assert(qr_login_repo::TTL_MS == qr_login::TTL_MS);
    assert(qr_login::valid_ticket_id(ticket_id[..]) && qr_login::valid_secret(poll_secret[..]));
    assert(stored.status == qr_login_repo::STATUS_PENDING);

    var bad = qr_login_service::Reply { .. };
    qr_login_service::poll_ticket(db, app, ticket_id[..], "xxxxxxxxxxxxxxxxxxxxxxxx", false, now, bad);
    assert(bad.code == qr_login_service::ERR_SECRET);

    var pending = qr_login_service::Reply { .. };
    qr_login_service::poll_ticket(db, app, ticket_id[..], poll_secret[..], false, now, pending);
    var st: u8[>..] = [];
    assert(pending.code == 0 && data_field(pending, "status", st) && st[..] == "pending");

    var scan = qr_login_service::Reply { .. };
    qr_login_service::scan_ticket(db, "kchat", "alice", ticket_id[..], now, scan);
    assert(scan.code == 0);
    var scan2 = qr_login_service::Reply { .. };
    qr_login_service::scan_ticket(db, "kchat", "alice", ticket_id[..], now, scan2);
    assert(scan2.code == 0);
    var scan_bob = qr_login_service::Reply { .. };
    qr_login_service::scan_ticket(db, "kchat", "bob", ticket_id[..], now, scan_bob);
    assert(scan_bob.code == qr_login_service::ERR_OTHER);
    var auth_bob = qr_login_service::Reply { .. };
    qr_login_service::authorize_ticket(db, "kchat", "bob", "sid-bob", ticket_id[..], now, auth_bob);
    assert(auth_bob.code == qr_login_service::ERR_OTHER);
    var cancel_bob = qr_login_service::Reply { .. };
    qr_login_service::cancel_ticket(db, "kchat", "bob", ticket_id[..], now, cancel_bob);
    assert(cancel_bob.code == qr_login_service::ERR_OTHER);

    var scanned = qr_login_service::Reply { .. };
    qr_login_service::poll_ticket(db, app, ticket_id[..], poll_secret[..], false, now, scanned);
    st.clear();
    assert(scanned.code == 0 && data_field(scanned, "status", st) && st[..] == "scanned");

    var auth = qr_login_service::Reply { .. };
    qr_login_service::authorize_ticket(db, "kchat", "alice", "sid-alice", ticket_id[..], now, auth);
    assert(auth.code == 0);
    var cancel_auth = qr_login_service::Reply { .. };
    qr_login_service::cancel_ticket(db, "kchat", "alice", ticket_id[..], now, cancel_auth);
    assert(cancel_auth.code == qr_login_service::ERR_STATE);

    let before = qr_login_repo::count_sessions(db, "kchat", "alice");
    var claimed = qr_login_service::Reply { .. };
    qr_login_service::poll_ticket(db, app, ticket_id[..], poll_secret[..], false, now, claimed);
    st.clear();
    var uid: u8[>..] = [];
    var tok: u8[>..] = [];
    var sid: u8[>..] = [];
    assert(claimed.code == 0 && data_field(claimed, "status", st) && st[..] == "authorized");
    assert(data_field(claimed, "user_id", uid) && uid[..] == "alice");
    assert(data_field(claimed, "authorization", tok) && tok.len > 0);
    assert(data_field(claimed, "session_id", sid) && sid.len > 0);
    assert(qr_login_repo::count_sessions(db, "kchat", "alice") == before + 1);
    var again = qr_login_service::Reply { .. };
    qr_login_service::poll_ticket(db, app, ticket_id[..], poll_secret[..], false, now, again);
    st.clear();
    var reason: u8[>..] = [];
    assert(again.code == 0 && data_field(again, "status", st) && st[..] == "expired");
    assert(data_field(again, "reason", reason) && reason[..] == "already_claimed");
    assert(qr_login_repo::count_sessions(db, "kchat", "alice") == before + 1);
    var row = qr_login_repo::TicketRow { .. };
    assert(qr_login_repo::find_ticket(db, "kchat", ticket_id[..], row));
    assert(row.status == qr_login_repo::STATUS_CONSUMED);

    var c1 = qr_login_service::Reply { .. };
    qr_login_service::create_ticket(db, app, "Desktop", "http://127.0.0.1:9000", now, c1);
    var t1: u8[>..] = []; var s1: u8[>..] = [];
    assert(data_field(c1, "ticket_id", t1) && data_field(c1, "poll_secret", s1));
    var cancel_pending = qr_login_service::Reply { .. };
    qr_login_service::scan_ticket(db, "kchat", "alice", t1[..], now, cancel_pending);
    var cancelled = qr_login_service::Reply { .. };
    qr_login_service::cancel_ticket(db, "kchat", "alice", t1[..], now, cancelled);
    assert(cancelled.code == 0);
    var after_cancel = qr_login_service::Reply { .. };
    qr_login_service::poll_ticket(db, app, t1[..], s1[..], false, now, after_cancel);
    st.clear();
    assert(after_cancel.code == 0 && data_field(after_cancel, "status", st) && st[..] == "cancelled");

    var c0 = qr_login_service::Reply { .. };
    qr_login_service::create_ticket(db, app, "", "http://127.0.0.1:9000", now, c0);
    var t0: u8[>..] = []; var s0: u8[>..] = [];
    assert(data_field(c0, "ticket_id", t0) && data_field(c0, "poll_secret", s0));
    var desk_cancel = qr_login_service::Reply { .. };
    qr_login_service::poll_ticket(db, app, t0[..], s0[..], true, now, desk_cancel);
    st.clear();
    assert(desk_cancel.code == 0 && data_field(desk_cancel, "status", st) && st[..] == "cancelled");

    var expired_create = qr_login_service::Reply { .. };
    qr_login_service::create_ticket(db, app, "Desktop", "http://127.0.0.1:9000", now, expired_create);
    var te: u8[>..] = []; var se: u8[>..] = [];
    assert(data_field(expired_create, "ticket_id", te) && data_field(expired_create, "poll_secret", se));
    let later = now + qr_login_repo::TTL_MS + 1;
    var expired_scan = qr_login_service::Reply { .. };
    qr_login_service::scan_ticket(db, "kchat", "alice", te[..], later, expired_scan);
    assert(expired_scan.code == qr_login_service::ERR_GONE);
    var expired_poll = qr_login_service::Reply { .. };
    qr_login_service::poll_ticket(db, app, te[..], se[..], false, later, expired_poll);
    st.clear();
    assert(expired_poll.code == 0 && data_field(expired_poll, "status", st) && st[..] == "expired");

    var race = qr_login_service::Reply { .. };
    qr_login_service::create_ticket(db, app, "RaceDesk", "http://127.0.0.1:9000", now, race);
    var tr: u8[>..] = []; var sr: u8[>..] = [];
    assert(data_field(race, "ticket_id", tr) && data_field(race, "poll_secret", sr));
    var race_scan = qr_login_service::Reply { .. };
    qr_login_service::scan_ticket(db, "kchat", "alice", tr[..], now, race_scan);
    var race_auth = qr_login_service::Reply { .. };
    qr_login_service::authorize_ticket(db, "kchat", "alice", "sid-alice", tr[..], now, race_auth);
    assert(race_scan.code == 0 && race_auth.code == 0);

    CLAIM_PATH_LEN = copy_fixed(CLAIM_PATH[..], path);
    CLAIM_DIR_LEN = copy_fixed(CLAIM_DIR[..], dir);
    CLAIM_TICKET_LEN = copy_fixed(CLAIM_TICKET[..], tr[..]);
    CLAIM_SECRET_LEN = copy_fixed(CLAIM_SECRET[..], sr[..]);
    let race_before = qr_login_repo::count_sessions(db, "kchat", "alice");
    var ids: i64[8] = [0; 8];
    for i in 8 { ids[i] = thread_spawn(claim_worker, i); }
    for i in 8 { thread_wait(ids[i]); }
    var wins: i64 = 0;
    for i in 8 {
        var mark: u8[>..] = [];
        mark.append(CLAIM_DIR[..CLAIM_DIR_LEN]);
        mark.append("/claim-");
        format(mark, i);
        var body: u8[>..] = [];
        assert(read_file(mark[..], body));
        if body[..] == "1" { wins += 1; }
    }
    assert(wins == 1);
    assert(qr_login_repo::count_sessions(db, "kchat", "alice") == race_before + 1);
    var raced = qr_login_repo::TicketRow { .. };
    assert(qr_login_repo::find_ticket(db, "kchat", tr[..], raced));
    assert(raced.status == qr_login_repo::STATUS_CONSUMED);

    // Direct desktop-bridge authorization from PENDING without separate scan step.
    var dc = qr_login_service::Reply { .. };
    qr_login_service::create_ticket(db, app, "KChat Web", "https://212.74.39.37", now, dc);
    var dt: u8[>..] = []; var ds: u8[>..] = [];
    assert(dc.code == 0 && data_field(dc, "ticket_id", dt) && data_field(dc, "poll_secret", ds));
    var dauth = qr_login_service::Reply { .. };
    qr_login_service::authorize_ticket(db, "kchat", "alice", "sid-alice-desk", dt[..], now, dauth);
    assert(dauth.code == 0);
    var dclaim = qr_login_service::Reply { .. };
    qr_login_service::poll_ticket(db, app, dt[..], ds[..], false, now, dclaim);
    st.clear(); uid.clear(); tok.clear();
    assert(dclaim.code == 0 && data_field(dclaim, "status", st) && st[..] == "authorized");
    assert(data_field(dclaim, "user_id", uid) && uid[..] == "alice");
    assert(data_field(dclaim, "authorization", tok) && tok.len > 0);
}

fn main() {
    var dir: u8[>..] = [];
    if !env("KCHAT_TEST_DIR", dir) || dir.len == 0 {
        assert(create_temp_dir("kchat-qr-login-", dir));
    }
    let path = str(dir[..], "/qr_login.db");
    test_protocol(dir[..], path[..]);
    print("qr_login_test: migrate, CAS, secret, cancel, expiry and 8-thread claim checks passed\n");
}
