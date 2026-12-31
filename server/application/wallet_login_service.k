// KChat Server Application Layer: Wallet challenge, verify, enroll and poll.

namespace wallet_login_service;

import std;
import kboot_ddd;
import kboot_orm;
import server.domain.types;
import server.domain.token;
import server.domain.json_codec;
import server.domain.admin_policy;
import server.domain.eth_wallet;
import server.domain.wallet_login;
import server.application.auth_service;
import server.application.admission_service;
import server.infrastructure.id_gen;
import server.infrastructure.chat_repo;
import server.infrastructure.wallet_repo;
import server.infrastructure.ext_repo;

root struct Reply {
    http_status: i32 = 500,
    code: i32 = 18000,
    msg: u8[>..] = [],
    data: u8[>..] = [],
    admission: bool = false,
}

fn fail(out: Reply&, http_status: i32, code: i32, msg: const u8[:]) {
    out.http_status = http_status;
    out.code = code;
    out.msg.clear();
    out.msg.append(msg);
    out.data.clear();
    out.admission = false;
}

fn deny_admission(out: Reply&, code: i32) {
    out.http_status = if code == admin_policy::UNAVAILABLE { 503 } else { 403 };
    out.code = code;
    out.msg.clear();
    out.data.clear();
    out.admission = true;
}

fn ok(out: Reply&, data: const u8[:]) {
    out.http_status = 200;
    out.code = 0;
    out.msg.clear();
    out.data.clear();
    out.data.append(data);
    out.admission = false;
}

fn hash_secret(secret: const u8[:], out: u8[>..]&) {
    out.clear();
    token::sha1_hex(secret, out);
}

fn secret_matches(stored: const u8[:], submitted: const u8[:]) -> bool {
    if stored.len == 0 || submitted.len == 0 { return false; }
    if stored.len == 40 {
        var got: u8[>..] = [];
        hash_secret(submitted, got);
        return token::const_time_eq(got[..], stored);
    }
    return token::const_time_eq(stored, submitted);
}

fn stored_secret_key(stored: const u8[:], submitted: const u8[:], out: u8[>..]&) {
    out.clear();
    if stored.len == 40 { hash_secret(submitted, out); }
    else { out.append(submitted); }
}

fn load_connect(db: const kboot_orm::Db&, challenge_id: const u8[:], now: i64,
                app_out: u8[>..]&, message_out: u8[>..]&) -> bool {
    app_out.clear();
    message_out.clear();
    if challenge_id.len == 0 { return false; }
    return wallet_repo::load_connect_challenge(db, challenge_id, now, app_out, message_out);
}

fn create_challenge(db: const kboot_orm::Db&, app: const types::AppInfo&,
                    public_base: const u8[:], now: i64, out: Reply&) {
    let login = admission_service::login_status(db, app.app_key[..]);
    if login != admin_policy::ALLOW {
        deny_admission(out, login);
        return;
    }
    wallet_repo::prune_challenges(db, now);
    var cid: u8[>..] = [];
    var nonce: u8[>..] = [];
    var psec: u8[>..] = [];
    id_gen::rand_alnum(wallet_login::ID_LEN, cid);
    id_gen::rand_alnum(wallet_login::ID_LEN, nonce);
    id_gen::rand_alnum(wallet_login::ID_LEN, psec);
    let ws_label = if app.alias.len > 0 { app.alias[..] } else { app.app_key[..] };
    var msg: u8[>..] = [];
    wallet_login::build_sign_message(ws_label, nonce[..], now, msg);
    let exp = now + wallet_login::TTL_MS;
    var secret_hash: u8[>..] = [];
    hash_secret(psec[..], secret_hash);
    if !wallet_repo::insert_challenge(db, cid[..], app.app_key[..], nonce[..], msg[..], secret_hash[..], exp, now) {
        fail(out, 500, 18000, "db error");
        return;
    }
    var url: u8[>..] = [];
    url.append(public_base);
    url.append("/kchat/v1/auth/wallet/connect?id=");
    url.append(cid[..]);
    var data: u8[>..] = [];
    data.push('{');
    json_codec::jb_str(data, "challenge_id", cid[..], false);
    json_codec::jb_str(data, "poll_secret", psec[..], true);
    json_codec::jb_str(data, "nonce", nonce[..], true);
    json_codec::jb_str(data, "message", msg[..], true);
    json_codec::jb_str(data, "connect_url", url[..], true);
    json_codec::jb_i64(data, "expires_in", 300, true);
    data.push('}');
    ok(out, data[..]);
}

fn verify(db: const kboot_orm::Db&, app: const types::AppInfo&, native_login: bool,
          challenge_id: const u8[:], raw_addr: const u8[:], sig: const u8[:],
          poll_secret: const u8[:], device_id: const u8[:], platform: const u8[:],
          label: const u8[:], now: i64, out: Reply&) {
    var addr: u8[>..] = [];
    if !wallet_login::signature_ready(challenge_id.len, sig.len) ||
       !eth_wallet::normalize_address(raw_addr, addr) {
        fail(out, 400, 18022, "invalid wallet signature payload");
        return;
    }
    var msg: u8[>..] = [];
    var secret: u8[>..] = [];
    if !wallet_repo::load_open_challenge(db, app.app_key[..], challenge_id, now, msg, secret) {
        fail(out, 400, 18021, "challenge expired or already used");
        return;
    }
    let matched = secret_matches(secret[..], poll_secret);
    if native_login && !wallet_login::secret_present(secret.len, matched) {
        fail(out, 403, 18021, "invalid device challenge");
        return;
    }
    var proof: u8[>..] = [];
    if native_login {
        wallet_login::build_device_proof(app.app_key[..], platform, addr[..], msg[..], proof);
    } else {
        proof.append(msg[..]);
    }
    if !eth_wallet::verify_personal_sign(proof[..], addr[..], sig) {
        fail(out, 401, 18023, "wallet signature verification failed");
        return;
    }

    // Verify signatures outside the write lock. Enrollment, issuance and
    // claiming the still-live challenge must then commit together.
    if !kboot_orm::db_begin(db).is_ok() {
        fail(out, 500, 18000, "wallet login unavailable");
        return;
    }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    var u = types::UserRecord { .. };
    let owner = wallet_repo::resolve(db, app.app_key[..], addr[..], u);
    if owner < 0 {
        fail(out, 503, 18000, "wallet identity unavailable");
        return;
    }
    let enroll = owner == 0;
    let entry = admission_service::check_entry(db, app.app_key[..], "wallet", addr[..], owner == 1, now);
    if entry != admin_policy::ALLOW {
        if entry == admin_policy::UNAVAILABLE {
            deny_admission(out, entry);
            return;
        }
        let consumed = wallet_repo::consume_admission(db, app.app_key[..], challenge_id, entry, kboot_ddd::now_ms());
        if consumed < 0 {
            deny_admission(out, admin_policy::UNAVAILABLE);
            return;
        }
        if consumed == 0 {
            fail(out, 409, 18021, "challenge expired or already used");
            return;
        }
        committed = kboot_orm::db_commit(db).is_ok();
        deny_admission(out, if committed { entry } else { admin_policy::UNAVAILABLE });
        return;
    }
    if enroll {
        var uid: u8[>..] = [];
        id_gen::rand_alnum(11, uid);
        var nick: u8[>..] = [];
        eth_wallet::short_address(addr[..], nick);
        if !wallet_repo::enroll_user(db, app.app_key[..], uid[..], nick[..], addr[..], now) ||
           !wallet_repo::reserve(db, app.app_key[..], addr[..], uid[..], now) ||
           !chat_repo::find_user(db, app.app_key[..], uid[..], u) {
            fail(out, 500, 18000, "wallet registration failed");
            return;
        }
    }
    if chat_repo::is_user_banned(db, app.app_key[..], u.user_id[..]) {
        fail(out, 403, 11010, "user banned");
        return;
    }

    var tok: u8[>..] = [];
    var sid: u8[>..] = [];
    if !auth_service::issue_user_session(db, app, u.user_id[..], u.user_type, device_id, platform, label, now, tok, sid) {
        fail(out, 500, 18000, "session issue failed");
        return;
    }

    var token_hash: u8[>..] = [];
    token::sha1_hex(tok[..], token_hash);
    let claimed = wallet_repo::claim_authorized(db, app.app_key[..], challenge_id, addr[..], u.user_id[..], token_hash[..], sid[..], kboot_ddd::now_ms());
    if claimed < 0 {
        fail(out, 500, 18000, "db error");
        return;
    }
    if claimed == 0 {
        fail(out, 409, 18021, "challenge expired or already used");
        return;
    }
    committed = kboot_orm::db_commit(db).is_ok();
    if !committed {
        fail(out, 500, 18000, "wallet login commit failed");
        return;
    }

    if enroll { ext_repo::record_stat(db, app.app_key[..], "userreg", 0, 1); }
    if native_login {
        ok(out, "{\"status\":\"authorized\"}");
        return;
    }
    var data: u8[>..] = [];
    data.push('{');
    json_codec::jb_str(data, "user_id", u.user_id[..], false);
    json_codec::jb_str(data, "nickname", u.nickname[..], true);
    json_codec::jb_str(data, "avatar", u.user_portrait[..], true);
    json_codec::jb_str(data, "address", addr[..], true);
    json_codec::jb_str(data, "authorization", tok[..], true);
    json_codec::jb_str(data, "kchat_token", tok[..], true);
    json_codec::jb_str(data, "session_id", sid[..], true);
    data.push('}');
    ok(out, data[..]);
}

fn poll(db: const kboot_orm::Db&, app: const types::AppInfo&, challenge_id: const u8[:],
        poll_secret: const u8[:], device_id: const u8[:], label_raw: const u8[:],
        platform_raw: const u8[:], now: i64, out: Reply&) {
    let app_key = app.app_key[..];
    let login = admission_service::login_status(db, app_key);
    if login != admin_policy::ALLOW {
        deny_admission(out, login);
        return;
    }
    if challenge_id.len == 0 || poll_secret.len == 0 {
        fail(out, 400, 18021, "challenge id and poll secret required");
        return;
    }
    var status: i64 = -1;
    var exp: i64 = 0;
    var stored_secret: u8[>..] = [];
    if !wallet_repo::find_poll(db, app_key, challenge_id, stored_secret, status, exp) || status < 0 ||
       !secret_matches(stored_secret[..], poll_secret) {
        fail(out, 404, 18021, "challenge not found");
        return;
    }
    if wallet_login::may_claim(status) {
        if wallet_login::expired_after(exp, now) { ok(out, "{\"status\":\"expired\"}"); }
        else { ok(out, "{\"status\":\"pending\"}"); }
        return;
    }
    if wallet_login::admission_status(status) {
        deny_admission(out, status as! i32);
        return;
    }
    if status == wallet_login::STATUS_CONSUMED {
        ok(out, "{\"status\":\"consumed\"}");
        return;
    }
    var addr: u8[>..] = [];
    var uid: u8[>..] = [];
    var old_hash: u8[>..] = [];
    var sid: u8[>..] = [];
    var secret_key: u8[>..] = [];
    stored_secret_key(stored_secret[..], poll_secret, secret_key);
    if !wallet_login::may_consume(status) {
        ok(out, "{\"status\":\"consumed\"}");
        return;
    }
    if !kboot_orm::db_begin(db).is_ok() {
        fail(out, 500, 18000, "wallet login unavailable");
        return;
    }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    if !wallet_repo::cas_consume(db, app_key, challenge_id, secret_key[..], addr, uid, old_hash, sid) {
        ok(out, "{\"status\":\"consumed\"}");
        return;
    }
    wallet_repo::scrub_token(db, app_key, challenge_id);
    if old_hash.len != 40 && old_hash.len > 0 {
        var legacy: u8[>..] = [];
        legacy.append(old_hash[..]);
        old_hash.clear();
        token::sha1_hex(legacy[..], old_hash);
    }
    var u = types::UserRecord { .. };
    let _ = chat_repo::find_user(db, app_key, uid[..], u);
    var tok: u8[>..] = [];
    var issued_at = now;
    if sid.len == 0 || old_hash.len == 0 ||
       !token::generate_token(app_key, uid[..], sid[..], issued_at, u.user_type, app.app_secure_key[..], tok) {
        fail(out, 500, 18000, "session issue failed");
        return;
    }
    var new_hash: u8[>..] = [];
    token::sha1_hex(tok[..], new_hash);
    if new_hash[..] == old_hash[..] {
        issued_at = now + 1;
        tok.clear();
        if !token::generate_token(app_key, uid[..], sid[..], issued_at, u.user_type, app.app_secure_key[..], tok) {
            fail(out, 500, 18000, "session issue failed");
            return;
        }
        new_hash.clear();
        token::sha1_hex(tok[..], new_hash);
    }
    let exp_session = issued_at + id_gen::token_ttl_ms();
    if !chat_repo::rotate_session_token(db, app_key, uid[..], sid[..], old_hash[..], new_hash[..], now, exp_session) {
        fail(out, 500, 18000, "session issue failed");
        return;
    }
    committed = kboot_orm::db_commit(db).is_ok();
    if !committed {
        fail(out, 500, 18000, "wallet login commit failed");
        return;
    }
    var plbl: u8[>..] = [];
    var platform: u8[>..] = [];
    wallet_login::poll_label(platform_raw, plbl, platform);
    if plbl.len == 0 && label_raw.len > 0 { plbl.append(label_raw); }
    if device_id.len > 0 || plbl.len > 0 {
        wallet_repo::update_session_display(db, app_key, new_hash[..], device_id, plbl[..], platform[..]);
    }
    var data: u8[>..] = [];
    data.push('{');
    json_codec::jb_str(data, "status", "authorized", false);
    json_codec::jb_str(data, "user_id", u.user_id[..], true);
    json_codec::jb_str(data, "nickname", u.nickname[..], true);
    json_codec::jb_str(data, "avatar", u.user_portrait[..], true);
    json_codec::jb_str(data, "address", addr[..], true);
    json_codec::jb_str(data, "authorization", tok[..], true);
    json_codec::jb_str(data, "kchat_token", tok[..], true);
    data.push('}');
    ok(out, data[..]);
}
