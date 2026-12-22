// Exercise service-issued credentials and failed commits on the isolated kact WAL.
import std;
import os;
import kboot_ddd;
import kboot_orm;
import hex;
import time;
import kboot_realtime;
import src.infrastructure.ws_client;
import server.domain.eth_wallet;
import server.domain.types;
import server.infrastructure.id_gen;
import src.domain.json_codec;
import src.infrastructure.api_client;

fn register(api: const api_client::ApiClient&, app: const types::AppInfo&,
            token_out: u8[>..]&, err: u8[>..]&) -> bool {
    var nonce: u8[>..] = [];
    id_gen::rand_alnum(16, nonce);
    let ts = kboot_ddd::now_ms();
    var sig: u8[>..] = [];
    let digest = kboot_realtime::sha1(str(app.app_secret[..], nonce[..], ts));
    hex::encode(sig, digest[..]);
    let headers = str("x-kchat-nonce: ", nonce[..], "\r\nx-kchat-timestamp: ", ts,
                      "\r\nx-kchat-signature: ", sig[..], "\r\n");
    var body: u8[>..] = [];
    if !api_client::do_http(api, "POST", "/kchat/api/users/register", "application/json",
                            "{\"user_id\":\"session_e2e\"}", headers, body, err) { return false; }
    return json_codec::check_envelope(body[..], err) && json_codec::data_str(body[..], "token", token_out);
}

fn enrollment_count(db: const kboot_orm::Db&) -> i64 {
    let st, err = kboot_orm::db_prepare(db, "SELECT (SELECT COUNT(*) FROM users) + (SELECT COUNT(*) FROM user_sessions)");
    assert(err.is_ok() && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW);
    defer kboot_orm::sqlite_finalize(st);
    return kboot_orm::sqlite_col_int(st, 0);
}

fn test_wallet_rollback(db: const kboot_orm::Db&, base: const api_client::ApiClient&) {
    var err: u8[>..] = [];
    var challenge = api_client::WalletChallenge { .. };
    assert(api_client::wallet_challenge(base, challenge, err));
    var key: u8[32] = [0; 32];
    assert(random_bytes(key[..]));
    var addr: u8[>..] = [];
    var sig: u8[>..] = [];
    assert(eth_wallet::address_from_privkey(key[..], addr));
    assert(eth_wallet::sign_personal(key[..], challenge.message[..], sig));
    var wallet = api_client::AuthResult { .. };
    let before = enrollment_count(db);
    assert(kboot_orm::db_exec(db, "CREATE TRIGGER reject_claim BEFORE UPDATE OF status ON wallet_challenges WHEN NEW.status = 1 BEGIN SELECT RAISE(ABORT, 'claim rejected'); END").is_ok());
    assert(!api_client::wallet_verify(base, challenge.challenge_id[..], addr[..], sig[..], wallet, err));
    assert(err[..] == "HTTP status 409 on /kchat/v1/auth/wallet/verify" && wallet.authorization.len == 0);
    assert(enrollment_count(db) == before);
    assert(kboot_orm::db_exec(db, "DROP TRIGGER reject_claim").is_ok());
    assert(api_client::wallet_verify(base, challenge.challenge_id[..], addr[..], sig[..], wallet, err));
    assert(enrollment_count(db) == before + 2);
}

fn test_expiry(db: const kboot_orm::Db&, base: const api_client::ApiClient&, app: const types::AppInfo&) {
    var auth: u8[>..] = [];
    var err: u8[>..] = [];
    assert(register(base, app, auth, err));
    let api = api_client::make_client(base.base_url[..], app.app_key[..], auth[..]);
    var ws = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws);
    let deadline = kboot_ddd::now_ms() + 2000;
    assert(kboot_orm::db_exec(db, str("UPDATE user_sessions SET expires_time = ", deadline,
        " WHERE app_key = 'kchat' AND user_id = 'session_e2e'")).is_ok());
    assert(ws_client::connect(ws, "127.0.0.1:9000", app.app_key[..], auth[..], "device", err));
    var events: ws_client::WsEvent[>..] = [];
    let start = time::monotonic_ns();
    var connected = false;
    var closed = false;
    while !closed && time::monotonic_ns() - start < 6000000000 {
        let _ = ws_client::poll(ws, 50, events);
        for ev in events {
            if ev.kind == ws_client::EV_CONNECTED { connected = true; }
            if ev.kind == ws_client::EV_DISCONNECTED {
                assert(connected && kboot_ddd::now_ms() >= deadline);
                closed = true;
            }
        }
    }
    assert(connected && closed);
    var sessions: api_client::SessionItem[>..] = [];
    assert(!api_client::list_sessions(api, sessions, err));
    assert(err[..] == "HTTP status 401 on /kchat/v1/auth/sessions");
}

fn main() {
    var dir: u8[>..] = [];
    assert(env("KCHAT_TEST_DIR", dir) && starts_with(dir[..], "build/e2e.") && find(dir[..], "..") < 0);
    let path = str(dir[..], "/kchat.db");
    assert(file_exists(path));
    var db, db_err = kboot_orm::db_open_sqlite(path);
    assert(db_err.is_ok());
    defer kboot_orm::db_close(db);
    var app = types::AppInfo { .. };
    app.app_key.append("kchat");
    let st, se = kboot_orm::db_prepare(db, "SELECT app_secret FROM apps WHERE app_key = 'kchat'");
    assert(se.is_ok() && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW);
    let _ = kboot_orm::sqlite_col_text(st, 0, app.app_secret);
    kboot_orm::sqlite_finalize(st);
    assert(app.app_secret.len > 0);
    let server = "http://127.0.0.1:9000";
    let base = api_client::make_client(server, app.app_key[..], "");
    var auth: u8[>..] = [];
    var err: u8[>..] = [];

    test_wallet_rollback(db, base);

    // A real SQLite write error must roll back the user insert with the failed session.
    assert(kboot_orm::db_exec(db, "CREATE TRIGGER reject_session BEFORE INSERT ON user_sessions WHEN NEW.user_id = 'session_e2e' BEGIN SELECT RAISE(ABORT, 'session write rejected'); END").is_ok());
    assert(!register(base, app, auth, err));
    assert(err[..] == "HTTP status 500 on /kchat/api/users/register" && auth.len == 0);
    let check_user, query_err = kboot_orm::db_prepare(db, "SELECT user_id FROM users WHERE app_key = 'kchat' AND user_id = 'session_e2e'");
    assert(query_err.is_ok() && kboot_orm::sqlite_step(check_user) == kboot_orm::SQLITE_DONE);
    kboot_orm::sqlite_finalize(check_user);
    assert(kboot_orm::db_exec(db, "DROP TRIGGER reject_session").is_ok());
    assert(register(base, app, auth, err) && auth.len > 0);
    let api = api_client::make_client(server, app.app_key[..], auth[..]);
    var sessions: api_client::SessionItem[>..] = [];
    assert(api_client::list_sessions(api, sessions, err) && sessions.len == 1 && sessions[0].is_current);
    assert(sessions[0].platform[..] == "api");

    // Failed writes must not expose a token or claim to have logged out.
    assert(kboot_orm::db_exec(db, "CREATE TRIGGER reject_update BEFORE UPDATE ON user_sessions WHEN OLD.user_id = 'session_e2e' BEGIN SELECT RAISE(ABORT, 'session change rejected'); END").is_ok());
    var next_token: u8[>..] = [];
    assert(!api_client::refresh_token(api, next_token, err) && next_token.len == 0);
    assert(err[..] == "HTTP status 409 on /kchat/v1/auth/refresh");
    assert(!api_client::logout_server(api, err));
    assert(err[..] == "HTTP status 500 on /kchat/v1/auth/logout");
    assert(api_client::list_sessions(api, sessions, err) && sessions.len == 1 && sessions[0].is_current);
    assert(kboot_orm::db_exec(db, "DROP TRIGGER reject_update").is_ok());
    assert(api_client::refresh_token(api, next_token, err) && next_token.len > 0);
    let rotated = api_client::make_client(server, app.app_key[..], next_token[..]);
    assert(api_client::list_sessions(rotated, sessions, err) && sessions.len == 1 && sessions[0].is_current);
    assert(!api_client::list_sessions(api, sessions, err));
    assert(err[..] == "HTTP status 401 on /kchat/v1/auth/sessions");

    // A valid token without a persisted row is never a valid session.
    assert(kboot_orm::db_exec(db, "DELETE FROM user_sessions WHERE app_key = 'kchat' AND user_id = 'session_e2e'").is_ok());
    assert(!api_client::list_sessions(rotated, sessions, err));
    assert(err[..] == "HTTP status 401 on /kchat/v1/auth/sessions");
    test_expiry(db, base, app);
    print("session_live: service sessions, WAL fault injection, rotation, missing row and expiry passed\n");
}
