// KChat Server Application Layer: Authentication, Workspace Resolution & Signature Verification.

namespace auth_service;

import std;
import kboot_ddd;
import kboot_orm;
import server.domain.types;
import server.domain.token;
import server.domain.admin_policy;
import server.application.admission_service;
import server.infrastructure.id_gen;
import server.infrastructure.chat_repo;
import server.infrastructure.ext_repo;

fn ascii_lower_byte(c: u8) -> u8 {
    return if c >= 'A' && c <= 'Z' { c + 32 } else { c };
}

fn eq_fold(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if ascii_lower_byte(a[i]) != ascii_lower_byte(b[i]) { return false; }
    }
    return true;
}

fn resolve_workspace(db: const kboot_orm::Db&, app_key: const u8[:], alias: const u8[:],
                     app_out: types::AppInfo&) -> bool {
    if app_key.len > 0 { return chat_repo::find_app_by_key(db, app_key, app_out); }
    if alias.len > 0 { return chat_repo::find_app_by_alias(db, alias, app_out); }
    return false;
}

fn verify_user_session(db: const kboot_orm::Db&, token_str: const u8[:], app_key: const u8[:],
                       secure_key: const u8[:], uid_out: u8[>..]&, sid_out: u8[>..]&) -> bool {
    uid_out.clear();
    sid_out.clear();
    var tok = token::KChatToken { .. };
    if chat_repo::authenticate_session(db, token_str, app_key, secure_key, kboot_ddd::now_ms(), tok) <= 0 {
        return false;
    }
    uid_out.append(tok.user_id[..]);
    sid_out.append(tok.device_id[..]);
    return true;
}

fn issue_user_session(db: const kboot_orm::Db&, app: const types::AppInfo&, user_id: const u8[:],
                      user_type: i32, device_id: const u8[:], platform: const u8[:],
                      label: const u8[:], now_ms: i64, tok_out: u8[>..]&, sid_out: u8[>..]&) -> bool {
    sid_out.clear();
    if user_id.len == 0 { return false; }
    id_gen::rand_alnum(16, sid_out);
    if !token::generate_token(app.app_key[..], user_id, sid_out[..], now_ms, user_type, app.app_secure_key[..], tok_out) {
        return false;
    }
    var thash: u8[>..] = [];
    token::sha1_hex(tok_out[..], thash);
    let exp = now_ms + id_gen::token_ttl_ms();
    return chat_repo::create_session(db, app.app_key[..], sid_out[..], user_id, device_id, platform, label, thash[..], now_ms, exp);
}

// 1 issued, 0 write failed, -1 unavailable, otherwise an admission code.
fn register_api_user(db: const kboot_orm::Db&, app: const types::AppInfo&, user_id: const u8[:],
                     nickname: const u8[:], portrait: const u8[:], user_type: i32, now: i64,
                     tok_out: u8[>..]&, sid_out: u8[>..]&) -> i32 {
    tok_out.clear();
    sid_out.clear();
    if !kboot_orm::db_begin(db).is_ok() { return -1; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    var existing = types::UserRecord { .. };
    let member = chat_repo::find_user(db, app.app_key[..], user_id, existing);
    let entry = admission_service::check_entry(db, app.app_key[..], "api", user_id, member, now);
    if entry != admin_policy::ALLOW {
        if entry == admin_policy::PENDING {
            committed = kboot_orm::db_commit(db).is_ok();
            if !committed { return admin_policy::UNAVAILABLE; }
        }
        return entry;
    }
    if !chat_repo::upsert_user(db, app.app_key[..], user_id, nickname, portrait, user_type, "{}") ||
       !issue_user_session(db, app, user_id, user_type, "", "api", "KChat API", now, tok_out, sid_out) ||
       !kboot_orm::db_commit(db).is_ok() {
        return 0;
    }
    committed = true;
    if !member && user_type == 0 { ext_repo::record_stat(db, app.app_key[..], "userreg", 0, 1); }
    return 1;
}

fn verify_api_signature(db: const kboot_orm::Db&, app_key: const u8[:],
                        nonce: const u8[:], ts_str: const u8[:], sig: const u8[:],
                        app_out: types::AppInfo&, err_code: i32&, err_msg: u8[>..]&) -> bool {
    err_code = 0;
    err_msg.clear();
    if app_key.len == 0 { err_code = 10001; err_msg.append("x-kchat-app required"); return false; }
    if nonce.len == 0 { err_code = 10002; err_msg.append("x-kchat-nonce required"); return false; }
    if ts_str.len == 0 { err_code = 10003; err_msg.append("x-kchat-timestamp required"); return false; }
    if sig.len == 0 { err_code = 10004; err_msg.append("x-kchat-signature required"); return false; }

    if !chat_repo::find_app_by_key(db, app_key, app_out) {
        err_code = 10005; err_msg.append("workspace not found");
        return false;
    }
    var raw: u8[>..] = [];
    format(raw, app_out.app_secret[..], nonce, ts_str);
    var expected: u8[>..] = [];
    token::sha1_hex(raw[..], expected);
    var sig_lower: u8[>..] = [];
    for c in sig { sig_lower.push(ascii_lower_byte(c)); }
    if !token::const_time_eq(expected[..], sig_lower[..]) {
        err_code = 10006; err_msg.append("signature verification failed");
        return false;
    }
    return true;
}

fn sign_admin_token(account: const u8[:], now_sec: i64, out: u8[>..]&) -> bool {
    var sec: u8[>..] = [];
    id_gen::admin_jwt_secret(sec);
    return token::sign_admin_jwt(account, sec[..], now_sec, out);
}

fn verify_admin_credentials(db: const kboot_orm::Db&, auth_header: const u8[:],
                            nonce: const u8[:], ts_str: const u8[:], sig: const u8[:],
                            account_out: u8[>..]&) -> bool {
    account_out.clear();
    var sec: u8[>..] = [];
    id_gen::admin_jwt_secret(sec);
    if sig.len > 0 && sec.len > 0 {
        var raw: u8[>..] = [];
        format(raw, sec[..], nonce, ts_str);
        var exp: u8[>..] = [];
        token::sha1_hex(raw[..], exp);
        var sig_low: u8[>..] = [];
        for b in sig {
            sig_low.push(if b >= 'A' && b <= 'Z' { b + 32 } else { b });
        }
        if token::const_time_eq(exp[..], sig_low[..]) {
            account_out.append("admin");
            return true;
        }
        return false;
    }
    let now_sec = kboot_ddd::now_ms() / 1000;
    if auth_header.len == 0 || !token::verify_admin_jwt(auth_header, sec[..], now_sec, account_out) {
        return false;
    }
    let st, e = kboot_orm::db_prepare(db, "SELECT state FROM accounts WHERE account = ? LIMIT 1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, account_out[..]);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_col_int(st, 0) != 0 {
        return false;
    }
    return true;
}
