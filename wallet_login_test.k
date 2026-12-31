// SQLite checks for the KChat Wallet challenge, verify and poll protocol.
import std;
import os;
import kboot_ddd;
import kboot_orm;
import json;
import server.domain.types;
import server.domain.json_codec;
import server.domain.eth_wallet;
import server.domain.wallet_login;
import server.domain.admin_policy;
import server.domain.token;
import server.infrastructure.schema;
import server.infrastructure.chat_repo;
import server.infrastructure.wallet_repo;
import server.infrastructure.admission_repo;
import server.infrastructure.db_dialect;
import server.application.wallet_login_service;

fn data_field(reply: const wallet_login_service::Reply&, key: const u8[:], out: u8[>..]&) -> bool {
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

fn load_app(db: const kboot_orm::Db&, app: types::AppInfo&) {
    assert(chat_repo::find_app_by_key(db, "kchat", app));
}

fn make_key(seed: u8, priv: u8[32]&, addr: u8[>..]&) {
    for i in 32 { priv[i] = 0; }
    priv[31] = seed;
    assert(eth_wallet::address_from_privkey(priv[..], addr));
}

fn issue_challenge(db: const kboot_orm::Db&, app: const types::AppInfo&, now: i64,
                   cid: u8[>..]&, secret: u8[>..]&, message: u8[>..]&) {
    var reply = wallet_login_service::Reply { .. };
    wallet_login_service::create_challenge(db, app, "http://127.0.0.1:9000", now, reply);
    assert(reply.code == 0);
    assert(data_field(reply, "challenge_id", cid));
    assert(data_field(reply, "poll_secret", secret));
    assert(data_field(reply, "message", message));
    assert(wallet_login::valid_id(cid[..]) && wallet_login::valid_id(secret[..]));
}

fn test_protocol(path: const u8[:]) {
    var db = open_db(path);
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());
    var app = types::AppInfo { .. };
    load_app(db, app);
    let now = kboot_ddd::now_ms();

    var cid: u8[>..] = [];
    var secret: u8[>..] = [];
    var message: u8[>..] = [];
    issue_challenge(db, app, now, cid, secret, message);
    var stored_secret: u8[>..] = [];
    let sst, serr = kboot_orm::db_prepare(db, "SELECT poll_secret FROM wallet_challenges WHERE challenge_id = ?");
    assert(serr.is_ok());
    let _ = kboot_orm::sqlite_bind_text(sst, 1, cid[..]);
    assert(kboot_orm::sqlite_step(sst) == kboot_orm::SQLITE_ROW);
    chat_repo::col_str(sst, 0, stored_secret);
    kboot_orm::sqlite_finalize(sst);
    var expect_hash: u8[>..] = [];
    token::sha1_hex(secret[..], expect_hash);
    assert(stored_secret[..] == expect_hash[..] && stored_secret[..] != secret[..]);
    var pending = wallet_login_service::Reply { .. };
    wallet_login_service::poll(db, app, cid[..], secret[..], "", "", "", now, pending);
    var st: u8[>..] = [];
    assert(pending.code == 0 && data_field(pending, "status", st) && st[..] == "pending");

    var connect_app: u8[>..] = [];
    var connect_msg: u8[>..] = [];
    assert(wallet_login_service::load_connect(db, cid[..], now, connect_app, connect_msg));
    assert(connect_app[..] == "kchat" && connect_msg[..] == message[..]);

    var priv: u8[32] = [0; 32];
    var addr: u8[>..] = [];
    make_key(7, priv, addr);
    var bad = wallet_login_service::Reply { .. };
    wallet_login_service::verify(db, app, false, cid[..], addr[..],
        "0x0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000",
        "", "", "macos", "KChat Desktop", now, bad);
    assert(bad.code == 18023);

    var sig: u8[>..] = [];
    assert(eth_wallet::sign_personal(priv[..], message[..], sig));
    var verified = wallet_login_service::Reply { .. };
    wallet_login_service::verify(db, app, false, cid[..], addr[..], sig[..],
                                 "", "dev-web", "macos", "KChat Desktop", now, verified);
    assert(verified.code == 0);
    var user_id: u8[>..] = [];
    var auth: u8[>..] = [];
    assert(data_field(verified, "user_id", user_id) && user_id.len > 0);
    assert(data_field(verified, "authorization", auth) && auth.len > 0);
    var stored_token: u8[>..] = [];
    let tst, terr = kboot_orm::db_prepare(db, "SELECT auth_token, session_id FROM wallet_challenges WHERE challenge_id = ?");
    assert(terr.is_ok());
    let _ = kboot_orm::sqlite_bind_text(tst, 1, cid[..]);
    assert(kboot_orm::sqlite_step(tst) == kboot_orm::SQLITE_ROW);
    chat_repo::col_str(tst, 0, stored_token);
    var stored_sid: u8[>..] = [];
    chat_repo::col_str(tst, 1, stored_sid);
    kboot_orm::sqlite_finalize(tst);
    var auth_hash: u8[>..] = [];
    token::sha1_hex(auth[..], auth_hash);
    assert(stored_token[..] == auth_hash[..] && stored_token[..] != auth[..] && stored_sid.len > 0);

    var replay = wallet_login_service::Reply { .. };
    wallet_login_service::verify(db, app, false, cid[..], addr[..], sig[..],
                                 "", "", "macos", "KChat Desktop", now, replay);
    assert(replay.code == 18021);

    var wrong = wallet_login_service::Reply { .. };
    wallet_login_service::poll(db, app, cid[..], "xxxxxxxxxxxxxxxxxxxxxxxx", "", "", "", now, wrong);
    assert(wrong.code == 18021 && wrong.http_status == 404);

    var authorized = wallet_login_service::Reply { .. };
    wallet_login_service::poll(db, app, cid[..], secret[..], "dev-poll", "Phone", "ios", now, authorized);
    st.clear();
    assert(authorized.code == 0 && data_field(authorized, "status", st) && st[..] == "authorized");
    var polled_auth: u8[>..] = [];
    assert(data_field(authorized, "authorization", polled_auth) && polled_auth.len > 0 && polled_auth[..] != auth[..]);

    var consumed = wallet_login_service::Reply { .. };
    wallet_login_service::poll(db, app, cid[..], secret[..], "", "", "", now, consumed);
    st.clear();
    assert(consumed.code == 0 && data_field(consumed, "status", st) && st[..] == "consumed");

    var native_cid: u8[>..] = [];
    var native_secret: u8[>..] = [];
    var native_msg: u8[>..] = [];
    issue_challenge(db, app, now, native_cid, native_secret, native_msg);
    var native_addr: u8[>..] = [];
    var native_priv: u8[32] = [0; 32];
    make_key(9, native_priv, native_addr);
    var proof: u8[>..] = [];
    var norm: u8[>..] = [];
    assert(eth_wallet::normalize_address(native_addr[..], norm));
    wallet_login::build_device_proof("kchat", "android", norm[..], native_msg[..], proof);
    var native_sig: u8[>..] = [];
    assert(eth_wallet::sign_personal(native_priv[..], proof[..], native_sig));
    var missing_secret = wallet_login_service::Reply { .. };
    wallet_login_service::verify(db, app, true, native_cid[..], native_addr[..], native_sig[..],
                                 "", "dev-android", "android", "KChat Android", now, missing_secret);
    assert(missing_secret.code == 18021 && missing_secret.http_status == 403);
    var native_ok = wallet_login_service::Reply { .. };
    wallet_login_service::verify(db, app, true, native_cid[..], native_addr[..], native_sig[..],
                                 native_secret[..], "dev-android", "android", "KChat Android", now, native_ok);
    assert(native_ok.code == 0 && native_ok.data[..] == "{\"status\":\"authorized\"}");
    var native_poll = wallet_login_service::Reply { .. };
    wallet_login_service::poll(db, app, native_cid[..], native_secret[..], "dev-android", "", "android", now, native_poll);
    st.clear();
    assert(native_poll.code == 0 && data_field(native_poll, "status", st) && st[..] == "authorized");

    var expired_cid: u8[>..] = [];
    var expired_secret: u8[>..] = [];
    var expired_msg: u8[>..] = [];
    issue_challenge(db, app, now, expired_cid, expired_secret, expired_msg);
    let later = now + wallet_login::TTL_MS + 1;
    var expired_poll = wallet_login_service::Reply { .. };
    wallet_login_service::poll(db, app, expired_cid[..], expired_secret[..], "", "", "", later, expired_poll);
    st.clear();
    assert(expired_poll.code == 0 && data_field(expired_poll, "status", st) && st[..] == "expired");
    var expired_verify = wallet_login_service::Reply { .. };
    var expired_sig: u8[>..] = [];
    assert(eth_wallet::sign_personal(priv[..], expired_msg[..], expired_sig));
    wallet_login_service::verify(db, app, false, expired_cid[..], addr[..], expired_sig[..],
                                 "", "", "macos", "KChat Desktop", later, expired_verify);
    assert(expired_verify.code == 18021);

    var closed_cid: u8[>..] = [];
    var closed_secret: u8[>..] = [];
    var closed_msg: u8[>..] = [];
    issue_challenge(db, app, now, closed_cid, closed_secret, closed_msg);
    assert(admission_repo::save(db, "kchat", 0, 1, "wallet_login_test", now));
    var closed_create = wallet_login_service::Reply { .. };
    wallet_login_service::create_challenge(db, app, "http://127.0.0.1:9000", now, closed_create);
    assert(closed_create.admission && closed_create.code == admin_policy::LOGIN_CLOSED);
    var closed_sig: u8[>..] = [];
    assert(eth_wallet::sign_personal(priv[..], closed_msg[..], closed_sig));
    var closed_verify = wallet_login_service::Reply { .. };
    wallet_login_service::verify(db, app, false, closed_cid[..], addr[..], closed_sig[..],
                                 "", "", "macos", "KChat Desktop", now, closed_verify);
    assert(closed_verify.admission && closed_verify.code == admin_policy::LOGIN_CLOSED);
    var closed_poll = wallet_login_service::Reply { .. };
    wallet_login_service::poll(db, app, closed_cid[..], closed_secret[..], "", "", "", now, closed_poll);
    assert(closed_poll.admission && closed_poll.code == admin_policy::LOGIN_CLOSED);
    assert(admission_repo::save(db, "kchat", 1, 1, "wallet_login_test", now));
}

fn main() {
    var dir: u8[>..] = [];
    if !env("KCHAT_TEST_DIR", dir) || dir.len == 0 {
        assert(create_temp_dir("kchat-wallet-login-", dir));
    }
    let path = str(dir[..], "/wallet_login.db");
    test_protocol(path[..]);
    print("wallet_login_test: challenge, verify, poll, native secret, expiry and admission checks passed\n");
}
