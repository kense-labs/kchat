// KChat Server Infrastructure Layer: Core KBoot ORM SQLite3 Repository.

namespace chat_repo;

import std;
import os;
import src.domain.thumbnail;
import hex;
import json;
import kboot_ddd;
import kboot_orm;
import server.domain.types;
import server.domain.protocol;
import server.domain.json_codec;
import server.domain.token;
import server.infrastructure.id_gen;
import server.infrastructure.db_dialect;
import server.infrastructure.kfs_store;
import server.domain.push_delivery;
import server.infrastructure.fcm;
import server.infrastructure.push_outbox;

fn col_str(stmt: u64, col: i32, out: u8[>..]&) {
    out.clear();
    let _ = kboot_orm::sqlite_col_text(stmt, col, out);
}

struct AppCacheEntry {
    id:             i64      = 0,
    app_key:        u8[..64]  = "",
    app_name:       u8[..128] = "",
    app_secret:     u8[..128] = "",
    app_secure_key: u8[..128] = "",
    app_type:       i32      = 0,
    app_status:     i32      = 0,
    alias:          u8[..128] = "",
    ws_url:         u8[..256] = "",
    api_url:        u8[..256] = "",
    app_url:        u8[..256] = "",
    max_user_count: i64      = 0,
    created_time:   i64      = 0,
    updated_time:   i64      = 0,
}

var g_app_cache_db:   u64           = 0;
var g_app_cache_ts:   i64           = 0;
var g_app_cache_info: AppCacheEntry = AppCacheEntry { .. };

fn cpy64(dst: u8[..64]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 64 { 64 } else { src.len };
    dst.append(src[..n]);
}

fn cpy128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 128 { 128 } else { src.len };
    dst.append(src[..n]);
}

fn cpy256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 256 { 256 } else { src.len };
    dst.append(src[..n]);
}

fn copy_app_from_cache(dst: types::AppInfo&, src: const AppCacheEntry&) {
    dst.id = src.id;
    dst.app_key.clear(); dst.app_key.append(src.app_key[..]);
    dst.app_name.clear(); dst.app_name.append(src.app_name[..]);
    dst.app_secret.clear(); dst.app_secret.append(src.app_secret[..]);
    dst.app_secure_key.clear(); dst.app_secure_key.append(src.app_secure_key[..]);
    dst.app_type = src.app_type;
    dst.app_status = src.app_status;
    dst.alias.clear(); dst.alias.append(src.alias[..]);
    dst.ws_url.clear(); dst.ws_url.append(src.ws_url[..]);
    dst.api_url.clear(); dst.api_url.append(src.api_url[..]);
    dst.app_url.clear(); dst.app_url.append(src.app_url[..]);
    dst.max_user_count = src.max_user_count;
    dst.created_time = src.created_time;
    dst.updated_time = src.updated_time;
}

fn store_app_cache(dst: AppCacheEntry&, src: const types::AppInfo&) {
    dst.id = src.id;
    cpy64(dst.app_key, src.app_key[..]);
    cpy128(dst.app_name, src.app_name[..]);
    cpy128(dst.app_secret, src.app_secret[..]);
    cpy128(dst.app_secure_key, src.app_secure_key[..]);
    dst.app_type = src.app_type;
    dst.app_status = src.app_status;
    cpy128(dst.alias, src.alias[..]);
    cpy256(dst.ws_url, src.ws_url[..]);
    cpy256(dst.api_url, src.api_url[..]);
    cpy256(dst.app_url, src.app_url[..]);
    dst.max_user_count = src.max_user_count;
    dst.created_time = src.created_time;
    dst.updated_time = src.updated_time;
}

fn find_app_by_key(db: const kboot_orm::Db&, app_key: const u8[:], out: types::AppInfo&) -> bool {
    let now = kboot_ddd::now_ms();
    if g_app_cache_db == db.handle && g_app_cache_ts > 0 && (now - g_app_cache_ts) < 10000 && g_app_cache_info.app_key[..] == app_key {
        copy_app_from_cache(out, g_app_cache_info);
        return true;
    }
    let st, err = kboot_orm::db_prepare(db,
        "SELECT id, app_key, app_name, app_secret, app_secure_key, app_type, app_status, alias, ws_url, api_url, app_url, max_user_count, created_time, updated_time FROM apps WHERE app_key = ?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    out.id = kboot_orm::sqlite_col_int(st, 0);
    col_str(st, 1, out.app_key);
    col_str(st, 2, out.app_name);
    col_str(st, 3, out.app_secret);
    col_str(st, 4, out.app_secure_key);
    out.app_type = kboot_orm::sqlite_col_int(st, 5) as! i32;
    out.app_status = kboot_orm::sqlite_col_int(st, 6) as! i32;
    col_str(st, 7, out.alias);
    col_str(st, 8, out.ws_url);
    col_str(st, 9, out.api_url);
    col_str(st, 10, out.app_url);
    out.max_user_count = kboot_orm::sqlite_col_int(st, 11);
    out.created_time = kboot_orm::sqlite_col_int(st, 12);
    out.updated_time = kboot_orm::sqlite_col_int(st, 13);
    g_app_cache_db = db.handle;
    g_app_cache_ts = now;
    store_app_cache(g_app_cache_info, out);
    return true;
}

fn find_app_by_alias(db: const kboot_orm::Db&, alias: const u8[:], out: types::AppInfo&) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT id, app_key, app_name, app_secret, app_secure_key, app_type, app_status, alias, ws_url, api_url, app_url, max_user_count, created_time, updated_time FROM apps WHERE alias = ?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, alias);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    out.id = kboot_orm::sqlite_col_int(st, 0);
    col_str(st, 1, out.app_key);
    col_str(st, 2, out.app_name);
    col_str(st, 3, out.app_secret);
    col_str(st, 4, out.app_secure_key);
    out.app_type = kboot_orm::sqlite_col_int(st, 5) as! i32;
    out.app_status = kboot_orm::sqlite_col_int(st, 6) as! i32;
    col_str(st, 7, out.alias);
    col_str(st, 8, out.ws_url);
    col_str(st, 9, out.api_url);
    col_str(st, 10, out.app_url);
    out.max_user_count = kboot_orm::sqlite_col_int(st, 11);
    out.created_time = kboot_orm::sqlite_col_int(st, 12);
    out.updated_time = kboot_orm::sqlite_col_int(st, 13);
    return true;
}

fn count_app_users(db: const kboot_orm::Db&, app_key: const u8[:]) -> i64 {
    let st, err = kboot_orm::db_prepare(db, "SELECT COUNT(1) FROM users WHERE app_key = ?");
    if !err.is_ok() { return 0; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        return kboot_orm::sqlite_col_int(st, 0);
    }
    return 0;
}

fn create_app(db: const kboot_orm::Db&, req_key: const u8[:], app_name: const u8[:],
              req_secret: const u8[:], app_type: i32, out: types::AppInfo&) -> i32 {
    var app_key: u8[>..] = [];
    if req_key.len > 0 { app_key.append(req_key); }
    else { id_gen::rand_alnum(16, app_key); }

    if find_app_by_key(db, app_key[..], out) {
        return 17005; // AdminErrorCode_AppHasExisted
    }

    var secret: u8[>..] = [];
    if req_secret.len == 16 { secret.append(req_secret); }
    else { id_gen::rand_alnum(16, secret); }

    var skey: u8[>..] = [];
    id_gen::rand_alnum(16, skey);

    let now = kboot_ddd::now_ms();
    var next_id: i64 = 1;
    let st_max, em = kboot_orm::db_prepare(db, "SELECT COALESCE(MAX(id), 0) + 1 FROM apps");
    if em.is_ok() {
        if kboot_orm::sqlite_step(st_max) == kboot_orm::SQLITE_ROW {
            next_id = kboot_orm::sqlite_col_int(st_max, 0);
        }
        kboot_orm::sqlite_finalize(st_max);
    }
    var alias: u8[>..] = [];
    format(alias, 100000 + next_id);

    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO apps(app_key, app_name, app_secret, app_secure_key, app_type, app_status, alias, ws_url, api_url, app_url, max_user_count, created_time, updated_time) VALUES(?, ?, ?, ?, ?, 0, ?, '127.0.0.1:9000', 'http://127.0.0.1:9000', 'http://127.0.0.1:9000', 100000, ?, ?)");
    if !err.is_ok() { return 17006; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_name);
    let _ = kboot_orm::sqlite_bind_text(st, 3, secret[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 4, skey[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 5, app_type);
    let _ = kboot_orm::sqlite_bind_text(st, 6, alias[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 7, now);
    let _ = kboot_orm::sqlite_bind_int(st, 8, now);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE { return 17006; }

    let _ = find_app_by_key(db, app_key[..], out);
    return 0;
}

fn get_app_config(db: const kboot_orm::Db&, app_key: const u8[:], conf_key: const u8[:], out: u8[>..]&) -> bool {
    let st, err = kboot_orm::db_prepare(db, "SELECT conf_value FROM app_configs WHERE app_key = ? AND conf_key = ?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, conf_key);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    col_str(st, 0, out);
    return true;
}

fn set_app_config(db: const kboot_orm::Db&, app_key: const u8[:], conf_key: const u8[:], conf_val: const u8[:]) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO app_configs(app_key, conf_key, conf_value, updated_time) VALUES(?, ?, ?, ?) ON CONFLICT(app_key, conf_key) DO UPDATE SET conf_value = excluded.conf_value, updated_time = excluded.updated_time");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, conf_key);
    let _ = kboot_orm::sqlite_bind_text(st, 3, conf_val);
    let _ = kboot_orm::sqlite_bind_int(st, 4, kboot_ddd::now_ms());
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

// ---- User operations ----

fn upsert_user(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
               nickname: const u8[:], portrait: const u8[:], user_type: i32,
               ext_json: const u8[:]) -> bool {
    let now = kboot_ddd::now_ms();
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO users(app_key, user_id, nickname, user_portrait, user_type, ext_fields, created_time, updated_time) VALUES(?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, user_id) DO UPDATE SET nickname = CASE WHEN excluded.nickname != '' THEN excluded.nickname ELSE users.nickname END, user_portrait = CASE WHEN excluded.user_portrait != '' THEN excluded.user_portrait ELSE users.user_portrait END, user_type = CASE WHEN excluded.user_type != 0 THEN excluded.user_type ELSE users.user_type END, ext_fields = CASE WHEN excluded.ext_fields != '{}' THEN excluded.ext_fields ELSE users.ext_fields END, updated_time = excluded.updated_time");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, nickname);
    let _ = kboot_orm::sqlite_bind_text(st, 4, portrait);
    let _ = kboot_orm::sqlite_bind_int(st, 5, user_type);
    let _ = kboot_orm::sqlite_bind_text(st, 6, if ext_json.len > 0 { ext_json } else { "{}" });
    let _ = kboot_orm::sqlite_bind_int(st, 7, now);
    let _ = kboot_orm::sqlite_bind_int(st, 8, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn find_user(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: types::UserRecord&) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT user_id, nickname, user_portrait, user_type, phone, email, login_account, login_pass, status, ext_fields, settings, created_time, updated_time FROM users WHERE app_key = ? AND user_id = ?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    col_str(st, 0, out.user_id);
    col_str(st, 1, out.nickname);
    col_str(st, 2, out.user_portrait);
    out.user_type = kboot_orm::sqlite_col_int(st, 3) as! i32;
    col_str(st, 4, out.phone);
    col_str(st, 5, out.email);
    col_str(st, 6, out.login_account);
    col_str(st, 7, out.login_pass);
    out.status = kboot_orm::sqlite_col_int(st, 8) as! i32;
    col_str(st, 9, out.ext_fields);
    col_str(st, 10, out.settings);
    out.created_time = kboot_orm::sqlite_col_int(st, 11);
    out.updated_time = kboot_orm::sqlite_col_int(st, 12);
    return true;
}

var g_ban_checked_db: u64 = 0;
var g_ban_checked_ms: i64 = 0;
var g_ban_any: bool = true;

fn is_user_banned(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:]) -> bool {
    let now = kboot_ddd::now_ms();
    if g_ban_checked_db == db.handle && !g_ban_any && (now - g_ban_checked_ms) < 5000 { return false; }
    if g_ban_checked_db != db.handle || (now - g_ban_checked_ms) >= 5000 {
        let sc, ec = kboot_orm::db_prepare(db, "SELECT 1 FROM ban_users LIMIT 1");
        if ec.is_ok() {
            defer kboot_orm::sqlite_finalize(sc);
            g_ban_checked_db = db.handle;
            g_ban_checked_ms = now;
            g_ban_any = kboot_orm::sqlite_step(sc) == kboot_orm::SQLITE_ROW;
            if !g_ban_any { return false; }
        }
    }
    let st, err = kboot_orm::db_prepare(db,
        "SELECT end_time FROM ban_users WHERE app_key = ? AND user_id = ? LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    let end_t = kboot_orm::sqlite_col_int(st, 0);
    return end_t == 0 || end_t > now;
}

fn is_user_blocked(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], target_id: const u8[:]) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT 1 FROM block_users WHERE app_key = ? AND user_id = ? AND block_user_id = ? LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, target_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
}

fn block_user(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], target_id: const u8[:]) -> bool {
    if user_id.len == 0 || target_id.len == 0 || user_id == target_id { return false; }
    var u = types::UserRecord { .. };
    if !find_user(db, app_key, target_id, u) { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO block_users(app_key, user_id, block_user_id, created_time) VALUES(?, ?, ?, ?) ON CONFLICT(app_key, user_id, block_user_id) DO UPDATE SET created_time = excluded.created_time");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, kboot_ddd::now_ms());
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn unblock_user(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], target_id: const u8[:]) -> bool {
    if user_id.len == 0 || target_id.len == 0 { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "DELETE FROM block_users WHERE app_key = ? AND user_id = ? AND block_user_id = ?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, target_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn list_blocked_users(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "SELECT u.user_id,u.nickname,u.user_portrait,'',0,u.login_account,'' FROM block_users b JOIN users u ON u.app_key=b.app_key AND u.user_id=b.block_user_id WHERE b.app_key=? AND b.user_id=? ORDER BY b.created_time DESC,u.user_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    return emit_directory_rows(st, out);
}

fn user_settings_get(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let st, err = kboot_orm::db_prepare(db, "SELECT settings FROM users WHERE app_key = ? AND user_id = ? LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW {
        out.append("{}");
        return false;
    }
    col_str(st, 0, out);
    if out.len == 0 || out[0] != '{' { out.clear(); out.append("{}"); }
    return true;
}

fn user_settings_set(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], settings_json: const u8[:]) -> bool {
    let trimmed = trim(settings_json);
    if user_id.len == 0 || trimmed.len < 2 || trimmed.len > 4096 || trimmed[0] != '{' || trimmed[trimmed.len - 1] != '}' { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let _, jerr = json::parse(trimmed, nodes, decoded);
    if jerr.len > 0 { return false; }
    let st, err = kboot_orm::db_prepare(db, "UPDATE users SET settings = ?, updated_time = ? WHERE app_key = ? AND user_id = ?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, trimmed);
    let _ = kboot_orm::sqlite_bind_int(st, 2, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 4, user_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

// ---- Multi-Device Session Management ----

fn create_session(db: const kboot_orm::Db&, app_key: const u8[:], session_id: const u8[:],
                  user_id: const u8[:], device_id: const u8[:], platform: const u8[:],
                  label: const u8[:], token_hash: const u8[:], now: i64, expires_time: i64) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO user_sessions(app_key, session_id, user_id, device_id, platform, label, token_hash, created_time, last_active_ms, expires_time, revoked) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, session_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 4, device_id);
    let _ = kboot_orm::sqlite_bind_text(st, 5, if platform.len > 0 { platform } else { "macos" });
    let _ = kboot_orm::sqlite_bind_text(st, 6, label);
    let _ = kboot_orm::sqlite_bind_text(st, 7, token_hash);
    let _ = kboot_orm::sqlite_bind_int(st, 8, now);
    let _ = kboot_orm::sqlite_bind_int(st, 9, now);
    let _ = kboot_orm::sqlite_bind_int(st, 10, expires_time);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

// A session is an allowlist entry. A missing row or a failed read authenticates nobody.
fn session_expiry(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                  session_id: const u8[:], token_hash: const u8[:], now: i64) -> i64 {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT expires_time, last_active_ms FROM user_sessions WHERE app_key = ? AND user_id = ? AND session_id = ? AND token_hash = ? AND revoked = 0 AND expires_time > ?");
    if !err.is_ok() { return 0; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st, 1, app_key) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 2, user_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 3, session_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 4, token_hash) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 5, now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return 0; }
    let exp = kboot_orm::sqlite_col_int(st, 0);
    let last_act = kboot_orm::sqlite_col_int(st, 1);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE { return 0; }

    // Activity is advisory. Throttle updates to 5 min to avoid write locks on hot GET paths.
    if now - last_act > 300000 {
        let su, eu = kboot_orm::db_prepare(db, "UPDATE user_sessions SET last_active_ms = ? WHERE app_key = ? AND session_id = ? AND token_hash = ? AND revoked = 0 AND last_active_ms = ?");
        if eu.is_ok() {
            defer kboot_orm::sqlite_finalize(su);
            let _ = kboot_orm::sqlite_bind_int(su, 1, now);
            let _ = kboot_orm::sqlite_bind_text(su, 2, app_key);
            let _ = kboot_orm::sqlite_bind_text(su, 3, session_id);
            let _ = kboot_orm::sqlite_bind_text(su, 4, token_hash);
            let _ = kboot_orm::sqlite_bind_int(su, 5, last_act);
            let _ = kboot_orm::sqlite_step(su);
        }
    }
    return exp;
}

fn authenticate_session(db: const kboot_orm::Db&, token_str: const u8[:], app_key: const u8[:],
                        secure_key: const u8[:], now: i64, tok: token::KChatToken&) -> i64 {
    if !token::parse_token(token_str, secure_key, tok) || tok.app_key[..] != app_key ||
       tok.user_id.len == 0 || tok.device_id.len == 0 || tok.token_time <= 0 || tok.token_time > now {
        return 0;
    }
    let ttl = id_gen::token_ttl_ms();
    if now - tok.token_time >= ttl { return 0; }
    var thash: u8[>..] = [];
    token::sha1_hex(token_str, thash);
    let exp = session_expiry(db, app_key, tok.user_id[..], tok.device_id[..], thash[..], now);
    return if exp < tok.token_time + ttl { exp } else { tok.token_time + ttl };
}

fn revoke_session_by_hash(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                          session_id: const u8[:], token_hash: const u8[:], now: i64) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE user_sessions SET revoked = 1, last_active_ms = ? WHERE app_key = ? AND user_id = ? AND session_id = ? AND token_hash = ? AND revoked = 0 AND expires_time > ? RETURNING session_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_int(st, 1, now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 2, app_key) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 3, user_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 4, session_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 5, token_hash) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 6, now) != kboot_orm::SQLITE_OK { return false; }
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn revoke_user_session(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                       target_sid: const u8[:], keep_sid: const u8[:], others_only: bool) -> bool {
    let now = kboot_ddd::now_ms();
    if others_only {
        let st, err = kboot_orm::db_prepare(db,
            "UPDATE user_sessions SET revoked = 1, last_active_ms = ? WHERE app_key = ? AND user_id = ? AND session_id != ? AND revoked = 0");
        if !err.is_ok() { return false; }
        defer kboot_orm::sqlite_finalize(st);
        let _ = kboot_orm::sqlite_bind_int(st, 1, now);
        let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
        let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
        let _ = kboot_orm::sqlite_bind_text(st, 4, keep_sid);
        return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
    }
    if target_sid.len == 0 { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE user_sessions SET revoked = 1, last_active_ms = ? WHERE app_key = ? AND user_id = ? AND session_id = ? AND revoked = 0 RETURNING session_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_int(st, 1, now);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 4, target_sid);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn rotate_session_token(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                        session_id: const u8[:], old_hash: const u8[:], new_hash: const u8[:],
                        now: i64, expires_time: i64) -> bool {
    if new_hash.len == 0 || new_hash == old_hash || expires_time <= now { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE user_sessions SET token_hash = ?, last_active_ms = ?, expires_time = ? WHERE app_key = ? AND user_id = ? AND session_id = ? AND token_hash = ? AND revoked = 0 AND expires_time > ? RETURNING session_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st, 1, new_hash) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 2, now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 3, expires_time) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 4, app_key) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 5, user_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 6, session_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 7, old_hash) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 8, now) != kboot_orm::SQLITE_OK { return false; }
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn list_user_sessions_json(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                           current_sid: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    out.append("{\"items\":[");
    let now = kboot_ddd::now_ms();
    let st, err = kboot_orm::db_prepare(db,
        "SELECT session_id, device_id, platform, label, created_time, last_active_ms, expires_time FROM user_sessions WHERE app_key = ? AND user_id = ? AND revoked = 0 AND expires_time > ? ORDER BY last_active_ms DESC LIMIT 50");
    if !err.is_ok() { out.append("]}"); return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 3, now);
    var first = true;
    var sid: u8[>..] = []; var did: u8[>..] = []; var plat: u8[>..] = []; var lbl: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        col_str(st, 0, sid); col_str(st, 1, did); col_str(st, 2, plat); col_str(st, 3, lbl);
        if !first { out.push(','); }
        first = false;
        out.push('{');
        json_codec::jb_str(out, "session_id", sid[..], false);
        json_codec::jb_str(out, "device_id", did[..], true);
        json_codec::jb_str(out, "platform", plat[..], true);
        json_codec::jb_str(out, "label", lbl[..], true);
        json_codec::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 4), true);
        json_codec::jb_i64(out, "last_active_ms", kboot_orm::sqlite_col_int(st, 5), true);
        json_codec::jb_i64(out, "expires_time", kboot_orm::sqlite_col_int(st, 6), true);
        json_codec::jb_bool(out, "is_current", current_sid.len > 0 && sid[..] == current_sid, true);
        out.push('}');
    }
    out.append("]}");
    return true;
}

fn list_group_member_ids(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:], out_nl: u8[>..]&) {
    out_nl.clear();
    let st, err = kboot_orm::db_prepare(db, "SELECT member_id FROM group_members WHERE app_key = ? AND group_id = ?");
    if !err.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, group_id);
    var mid: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        col_str(st, 0, mid);
        if mid.len > 0 {
            if out_nl.len > 0 { out_nl.push('\n'); }
            out_nl.append(mid[..]);
        }
    }
}

fn transfer_group_owner(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], actor: const u8[:], target: const u8[:]) -> bool {
    if gid.len == 0 || actor.len == 0 || target.len == 0 || actor == target { return false; }
    if !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    if group_role(db, app, gid, actor) != 2 || group_role(db, app, gid, target) < 0 { return false; }
    let now = kboot_ddd::now_ms();
    let s1, e1 = kboot_orm::db_prepare(db, "UPDATE group_members SET role=0, updated_time=? WHERE app_key=? AND group_id=? AND member_id=? AND role=2 RETURNING member_id");
    if !e1.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(s1);
    let _ = kboot_orm::sqlite_bind_int(s1, 1, now);
    let _ = kboot_orm::sqlite_bind_text(s1, 2, app);
    let _ = kboot_orm::sqlite_bind_text(s1, 3, gid);
    let _ = kboot_orm::sqlite_bind_text(s1, 4, actor);
    if kboot_orm::sqlite_step(s1) != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_step(s1) != kboot_orm::SQLITE_DONE { return false; }
    let s2, e2 = kboot_orm::db_prepare(db, "UPDATE group_members SET role=2, updated_time=? WHERE app_key=? AND group_id=? AND member_id=? RETURNING member_id");
    if !e2.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(s2);
    let _ = kboot_orm::sqlite_bind_int(s2, 1, now);
    let _ = kboot_orm::sqlite_bind_text(s2, 2, app);
    let _ = kboot_orm::sqlite_bind_text(s2, 3, gid);
    let _ = kboot_orm::sqlite_bind_text(s2, 4, target);
    if kboot_orm::sqlite_step(s2) != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_step(s2) != kboot_orm::SQLITE_DONE { return false; }
    let s3, e3 = kboot_orm::db_prepare(db, "UPDATE groups SET owner_id=?, updated_time=? WHERE app_key=? AND group_id=?");
    if !e3.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(s3);
    let _ = kboot_orm::sqlite_bind_text(s3, 1, target);
    let _ = kboot_orm::sqlite_bind_int(s3, 2, now);
    let _ = kboot_orm::sqlite_bind_text(s3, 3, app);
    let _ = kboot_orm::sqlite_bind_text(s3, 4, gid);
    if kboot_orm::sqlite_step(s3) != kboot_orm::SQLITE_DONE { return false; }
    committed = kboot_orm::db_commit(db).is_ok();
    return committed;
}

fn encode_user_pb_by_id(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) {
    var u = types::UserRecord { .. };
    if find_user(db, app_key, user_id, u) {
        protocol::encode_user_info_pb(u.user_id[..], u.nickname[..], u.user_portrait[..], u.updated_time, u.user_type, out);
    } else {
        protocol::encode_user_info_pb(user_id, user_id, "", 0, 0, out);
    }
}

fn format_user_obj_json(u: const types::UserRecord&, out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out, "user_id", u.user_id[..], false);
    json_codec::jb_str(out, "nickname", u.nickname[..], true);
    json_codec::jb_str(out, "avatar", u.user_portrait[..], true);
    json_codec::jb_str(out, "user_portrait", u.user_portrait[..], true);
    json_codec::jb_str(out, "pinyin", u.nickname[..], true);
    json_codec::jb_i64(out, "user_type", u.user_type, true);
    json_codec::jb_str(out, "phone", u.phone[..], true);
    json_codec::jb_str(out, "email", u.email[..], true);
    json_codec::jb_str(out, "account", u.login_account[..], true);
    json_codec::jb_i64(out, "status", u.status, true);
    json_codec::jb_i64(out, "created_time", u.created_time, true);
    json_codec::jb_i64(out, "updated_time", u.updated_time, true);
    out.push('}');
}

// ---- Group operations ----

fn find_group(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:], out: types::GroupRecord&) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT group_id, group_name, group_portrait, owner_id, is_mute, announcement, created_time, updated_time, (SELECT COUNT(1) FROM group_members m WHERE m.app_key = groups.app_key AND m.group_id = groups.group_id) FROM groups WHERE app_key = ? AND group_id = ?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, group_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    col_str(st, 0, out.group_id);
    col_str(st, 1, out.group_name);
    col_str(st, 2, out.group_portrait);
    col_str(st, 3, out.owner_id);
    out.is_mute = kboot_orm::sqlite_col_int(st, 4) as! i32;
    col_str(st, 5, out.announcement);
    out.created_time = kboot_orm::sqlite_col_int(st, 6);
    out.updated_time = kboot_orm::sqlite_col_int(st, 7);
    out.member_count = kboot_orm::sqlite_col_int(st, 8) as! i32;
    return true;
}

fn upsert_group(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:],
                group_name: const u8[:], portrait: const u8[:], owner_id: const u8[:]) -> bool {
    let now = kboot_ddd::now_ms();
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO groups(app_key, group_id, group_name, group_portrait, owner_id, created_time, updated_time) VALUES(?, ?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, group_id) DO UPDATE SET group_name = CASE WHEN excluded.group_name != '' THEN excluded.group_name ELSE groups.group_name END, group_portrait = CASE WHEN excluded.group_portrait != '' THEN excluded.group_portrait ELSE groups.group_portrait END, updated_time = excluded.updated_time");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, group_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, group_name);
    let _ = kboot_orm::sqlite_bind_text(st, 4, portrait);
    let _ = kboot_orm::sqlite_bind_text(st, 5, owner_id);
    let _ = kboot_orm::sqlite_bind_int(st, 6, now);
    let _ = kboot_orm::sqlite_bind_int(st, 7, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn add_group_member(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:],
                    member_id: const u8[:], role: i32) -> bool {
    let now = kboot_ddd::now_ms();
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO group_members(app_key, group_id, member_id, role, created_time, updated_time) VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, group_id, member_id) DO UPDATE SET role = CASE WHEN excluded.role > group_members.role THEN excluded.role ELSE group_members.role END, updated_time = excluded.updated_time");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, group_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, member_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, role);
    let _ = kboot_orm::sqlite_bind_int(st, 5, now);
    let _ = kboot_orm::sqlite_bind_int(st, 6, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn leave_group(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], uid: const u8[:]) -> bool {
    if !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    let stmt, err = kboot_orm::db_prepare(db,
        "DELETE FROM group_members WHERE app_key=? AND group_id=? AND member_id=? AND role<2 RETURNING member_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(stmt);
    let _ = kboot_orm::sqlite_bind_text(stmt, 1, app);
    let _ = kboot_orm::sqlite_bind_text(stmt, 2, gid);
    let _ = kboot_orm::sqlite_bind_text(stmt, 3, uid);
    if kboot_orm::sqlite_step(stmt) != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_step(stmt) != kboot_orm::SQLITE_DONE { return false; }
    let hide, e = kboot_orm::db_prepare(db,
        "UPDATE conversations SET is_delete=1,unread_count=0,unread_tag=0,updated_time=? WHERE app_key=? AND target_id=? AND channel_type=2 AND user_id=?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(hide);
    let _ = kboot_orm::sqlite_bind_int(hide, 1, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_bind_text(hide, 2, app);
    let _ = kboot_orm::sqlite_bind_text(hide, 3, gid);
    let _ = kboot_orm::sqlite_bind_text(hide, 4, uid);
    if kboot_orm::sqlite_step(hide) != kboot_orm::SQLITE_DONE { return false; }
    committed = kboot_orm::db_commit(db).is_ok();
    return committed;
}

fn kick_group_member(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], actor: const u8[:], target: const u8[:]) -> bool {
    if gid.len == 0 || target.len == 0 || actor == target { return false; }
    if !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    let ar = group_role(db, app, gid, actor);
    let tr = group_role(db, app, gid, target);
    if ar < 1 || tr < 0 || ar <= tr { return false; }
    let stmt, err = kboot_orm::db_prepare(db,
        "DELETE FROM group_members WHERE app_key=? AND group_id=? AND member_id=? AND role<? RETURNING member_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(stmt);
    let _ = kboot_orm::sqlite_bind_text(stmt, 1, app);
    let _ = kboot_orm::sqlite_bind_text(stmt, 2, gid);
    let _ = kboot_orm::sqlite_bind_text(stmt, 3, target);
    let _ = kboot_orm::sqlite_bind_int(stmt, 4, ar);
    if kboot_orm::sqlite_step(stmt) != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_step(stmt) != kboot_orm::SQLITE_DONE { return false; }
    let hide, e = kboot_orm::db_prepare(db,
        "UPDATE conversations SET is_delete=1,unread_count=0,unread_tag=0,updated_time=? WHERE app_key=? AND target_id=? AND channel_type=2 AND user_id=?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(hide);
    let _ = kboot_orm::sqlite_bind_int(hide, 1, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_bind_text(hide, 2, app);
    let _ = kboot_orm::sqlite_bind_text(hide, 3, gid);
    let _ = kboot_orm::sqlite_bind_text(hide, 4, target);
    if kboot_orm::sqlite_step(hide) != kboot_orm::SQLITE_DONE { return false; }
    committed = kboot_orm::db_commit(db).is_ok();
    return committed;
}

fn rename_group(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], actor: const u8[:], name: const u8[:], portrait: const u8[:]) -> bool {
    let trimmed = trim(name);
    if gid.len == 0 || trimmed.len > 64 || (trimmed.len == 0 && portrait.len == 0) { return false; }
    if group_role(db, app, gid, actor) < 1 { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE groups SET group_name=CASE WHEN ?<>'' THEN ? ELSE group_name END, group_portrait=CASE WHEN ?<>'' THEN ? ELSE group_portrait END, updated_time=? WHERE app_key=? AND group_id=?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, trimmed);
    let _ = kboot_orm::sqlite_bind_text(st, 2, trimmed);
    let _ = kboot_orm::sqlite_bind_text(st, 3, portrait);
    let _ = kboot_orm::sqlite_bind_text(st, 4, portrait);
    let _ = kboot_orm::sqlite_bind_int(st, 5, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_bind_text(st, 6, app);
    let _ = kboot_orm::sqlite_bind_text(st, 7, gid);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn set_member_mute(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], actor: const u8[:],
                   target: const u8[:], is_mute: i32, mute_until: i64) -> bool {
    if gid.len == 0 || actor.len == 0 || target.len == 0 || actor == target { return false; }
    let ar = group_role(db, app, gid, actor);
    let tr = group_role(db, app, gid, target);
    if ar < 1 || tr < 0 || tr >= 2 || ar <= tr { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE group_members SET is_mute=?, mute_until=?, updated_time=? WHERE app_key=? AND group_id=? AND member_id=? AND role<?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_int(st, 1, if is_mute != 0 { 1 } else { 0 });
    let _ = kboot_orm::sqlite_bind_int(st, 2, if is_mute != 0 { mute_until } else { 0 });
    let _ = kboot_orm::sqlite_bind_int(st, 3, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_bind_text(st, 4, app);
    let _ = kboot_orm::sqlite_bind_text(st, 5, gid);
    let _ = kboot_orm::sqlite_bind_text(st, 6, target);
    let _ = kboot_orm::sqlite_bind_int(st, 7, ar);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn set_member_display_name(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], actor: const u8[:],
                           target: const u8[:], display_name: const u8[:]) -> bool {
    let trimmed = trim(display_name);
    if gid.len == 0 || actor.len == 0 || target.len == 0 || trimmed.len > 48 { return false; }
    let ar = group_role(db, app, gid, actor);
    let tr = group_role(db, app, gid, target);
    if ar < 0 || tr < 0 { return false; }
    if actor != target && (ar < 1 || ar <= tr) { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE group_members SET display_name=?, updated_time=? WHERE app_key=? AND group_id=? AND member_id=?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, trimmed);
    let _ = kboot_orm::sqlite_bind_int(st, 2, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, gid);
    let _ = kboot_orm::sqlite_bind_text(st, 5, target);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn group_member_display_name(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], uid: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let st, err = kboot_orm::db_prepare(db, "SELECT display_name FROM group_members WHERE app_key=? AND group_id=? AND member_id=? LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, gid);
    let _ = kboot_orm::sqlite_bind_text(st, 3, uid);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    col_str(st, 0, out);
    return out.len > 0;
}

fn del_group_member(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:], member_id: const u8[:]) {
    let st, err = kboot_orm::db_prepare(db, "DELETE FROM group_members WHERE app_key = ? AND group_id = ? AND member_id = ?");
    if !err.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, group_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, member_id);
    let _ = kboot_orm::sqlite_step(st);
    let hide, eh = kboot_orm::db_prepare(db,
        "UPDATE conversations SET is_delete=1,unread_count=0,unread_tag=0,updated_time=? WHERE app_key=? AND target_id=? AND channel_type=2 AND user_id=?");
    if eh.is_ok() {
        defer kboot_orm::sqlite_finalize(hide);
        let _ = kboot_orm::sqlite_bind_int(hide, 1, kboot_ddd::now_ms());
        let _ = kboot_orm::sqlite_bind_text(hide, 2, app_key);
        let _ = kboot_orm::sqlite_bind_text(hide, 3, group_id);
        let _ = kboot_orm::sqlite_bind_text(hide, 4, member_id);
        let _ = kboot_orm::sqlite_step(hide);
    }
}

fn remove_group_rows(db: const kboot_orm::Db&, app: const u8[:], group: const u8[:]) -> bool {
    let sql = [
        "DELETE FROM group_members WHERE app_key=? AND group_id=?",
        "DELETE FROM groups WHERE app_key=? AND group_id=? RETURNING group_id",
        "UPDATE conversations SET is_delete=1,unread_count=0,unread_tag=0,updated_time=? WHERE app_key=? AND target_id=? AND channel_type=2",
        "DELETE FROM top_msgs WHERE app_key=? AND conver_id=? AND channel_type=2",
    ];
    for i in 4 {
        let st,e = kboot_orm::db_prepare(db,sql[i]);
        if !e.is_ok() { return false; }
        defer kboot_orm::sqlite_finalize(st);
        let offset: i32 = if i == 2 { 1 } else { 0 };
        if i == 2 && kboot_orm::sqlite_bind_int(st,1,kboot_ddd::now_ms()) != kboot_orm::SQLITE_OK { return false; }
        if kboot_orm::sqlite_bind_text(st,offset+1,app) != kboot_orm::SQLITE_OK ||
           kboot_orm::sqlite_bind_text(st,offset+2,group) != kboot_orm::SQLITE_OK { return false; }
        if i == 1 && kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
        if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE { return false; }
    }
    return true;
}

fn dissolve_group(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:]) {
    if !kboot_orm::db_begin(db).is_ok() { return; }
    if !remove_group_rows(db,app_key,group_id) || !kboot_orm::db_commit(db).is_ok() {
        let _ = kboot_orm::db_rollback(db);
    }
}

fn encode_group_pb_by_id(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:], out: u8[>..]&) {
    var g = types::GroupRecord { .. };
    if find_group(db, app_key, group_id, g) {
        protocol::encode_group_info_pb(g.group_id[..], g.group_name[..], g.group_portrait[..], g.is_mute, g.updated_time, g.member_count, out);
    } else {
        protocol::encode_group_info_pb(group_id, group_id, "", 0, 0, 0, out);
    }
}

// ---- Conversation & Message operations ----

fn valid_removal(target_size: i64, channel: i32, latest_size: i64, sort_time: i64) -> bool
    ensures exact: result == (target_size >= 1 && target_size <= 128 && (channel == 1 || channel == 2) &&
        latest_size >= 0 && latest_size <= 128 && sort_time >= 0 && (latest_size == 0 || sort_time == 0))
{
    if target_size <= 0 || target_size > 128 || channel < 1 || channel > 2 { return false; }
    return latest_size >= 0 && latest_size <= 128 && sort_time >= 0 && (latest_size == 0 || sort_time == 0);
}

// Hide the list entry only. History belongs to the separate clear-history operation.
// An Android confirmation is tied to the message visible when the row was swiped.
fn hide_conversation(db: const kboot_orm::Db&, app: const u8[:], uid: const u8[:], target: const u8[:],
                     channel: i32, latest: const u8[:], sort_time: i64, now: i64) -> bool {
    if !valid_removal(target.len,channel,latest.len,sort_time) { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE conversations SET is_delete=1, unread_count=0, unread_tag=0, mention_type=0, updated_time=? WHERE app_key=? AND user_id=? AND target_id=? AND channel_type=? AND (?='' OR latest_msg_id=?) AND (?=0 OR sort_time=?) RETURNING target_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_int(st,1,now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,2,app) != kboot_orm::SQLITE_OK || kboot_orm::sqlite_bind_text(st,3,uid) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,4,target) != kboot_orm::SQLITE_OK || kboot_orm::sqlite_bind_int(st,5,channel) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,6,latest) != kboot_orm::SQLITE_OK || kboot_orm::sqlite_bind_text(st,7,latest) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,8,sort_time) != kboot_orm::SQLITE_OK || kboot_orm::sqlite_bind_int(st,9,sort_time) != kboot_orm::SQLITE_OK { return false; }
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    var rc = kboot_orm::sqlite_step(st);
    while rc == kboot_orm::SQLITE_ROW { rc = kboot_orm::sqlite_step(st); }
    return rc == kboot_orm::SQLITE_DONE;
}

fn upsert_conversation(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                       target_id: const u8[:], channel_type: i32, sub_channel: const u8[:],
                       msg_id: const u8[:], msg_seq: i64, sort_time: i64, inc_unread: bool, mention_type: i32 = 0) {
    let _ = record_conversation(db, app_key, user_id, target_id, channel_type, sub_channel, msg_id, msg_seq, sort_time, inc_unread, mention_type);
}

fn record_conversation(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                       target_id: const u8[:], channel_type: i32, sub_channel: const u8[:],
                       msg_id: const u8[:], msg_seq: i64, sort_time: i64, inc_unread: bool, mention_type: i32 = 0) -> bool {
    let inc: i64 = if inc_unread { 1 } else { 0 };
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO conversations(app_key, user_id, target_id, channel_type, sub_channel, sort_time, latest_msg_id, latest_msg_seq, latest_unread_index, unread_count, is_delete, updated_time, mention_type) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?) ON CONFLICT(app_key, user_id, target_id, channel_type, sub_channel) DO UPDATE SET sort_time = excluded.sort_time, latest_msg_id = CASE WHEN excluded.latest_msg_id != '' THEN excluded.latest_msg_id ELSE conversations.latest_msg_id END, latest_msg_seq = CASE WHEN excluded.latest_msg_seq > conversations.latest_msg_seq THEN excluded.latest_msg_seq ELSE conversations.latest_msg_seq END, latest_unread_index = CASE WHEN excluded.latest_unread_index > conversations.latest_unread_index THEN excluded.latest_unread_index ELSE conversations.latest_unread_index END, unread_count = conversations.unread_count + excluded.unread_count, mention_type = CASE WHEN excluded.mention_type > conversations.mention_type THEN excluded.mention_type ELSE conversations.mention_type END, is_delete = 0, updated_time = excluded.updated_time");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, channel_type);
    let _ = kboot_orm::sqlite_bind_text(st, 5, sub_channel);
    let _ = kboot_orm::sqlite_bind_int(st, 6, sort_time);
    let _ = kboot_orm::sqlite_bind_text(st, 7, msg_id);
    let _ = kboot_orm::sqlite_bind_int(st, 8, msg_seq);
    let _ = kboot_orm::sqlite_bind_int(st, 9, msg_seq);
    let _ = kboot_orm::sqlite_bind_int(st, 10, inc);
    let _ = kboot_orm::sqlite_bind_int(st, 11, sort_time);
    let _ = kboot_orm::sqlite_bind_int(st, 12, mention_type);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn next_conver_seq(db: const kboot_orm::Db&, app_key: const u8[:], conver_id: const u8[:], channel_type: i32) -> i64 {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT COALESCE(MAX(msg_seq), 0) + 1 FROM messages WHERE app_key = ? AND conver_id = ? AND channel_type = ?");
    if !err.is_ok() { return 1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, conver_id);
    let _ = kboot_orm::sqlite_bind_int(st, 3, channel_type);
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        return kboot_orm::sqlite_col_int(st, 0);
    }
    return 1;
}

var g_sw_checked_ms: i64 = 0;
var g_sw_any: bool = true;

// Check sensitive words (type 1 = block, type 2 = replace with ***), with 5s empty-table fast path.
fn check_sensitive_word(db: const kboot_orm::Db&, app_key: const u8[:], content: const u8[:]) -> bool {
    let now = kboot_ddd::now_ms();
    if !g_sw_any && now - g_sw_checked_ms < 5000 { return false; }
    let st, err = kboot_orm::db_prepare(db, "SELECT word, word_type FROM sensitive_words WHERE app_key = ? AND word_type = 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    var w: u8[>..] = [];
    var saw_any = false;
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        saw_any = true;
        col_str(st, 0, w);
        if w.len > 0 && find(content, w[..]) >= 0 {
            g_sw_any = true;
            g_sw_checked_ms = now;
            return true;
        }
    }
    if !saw_any {
        g_sw_any = false;
        g_sw_checked_ms = now;
    }
    return false;
}

// Persist a private / group / system message and update sender & recipient conversation rows.
// `recipients_out` receives newline-delimited recipient user IDs to notify over WebSocket.
fn send_message(db: const kboot_orm::Db&, app_key: const u8[:], sender_id: const u8[:],
                target_id: const u8[:], channel_type: i32, msg_type: const u8[:],
                msg_content: const u8[:], flags: i32, client_uid: const u8[:],
                req_msg_id: const u8[:], sub_channel: const u8[:],
                recipients_out: u8[>..]&, res: types::SentMsgResult&, inc_unread: bool = true) -> bool {
    res.ok = false;
    res.replayed = false;
    let now = kboot_ddd::now_ms();
    types::make_conver_id(sender_id, target_id, channel_type, res.conver_id);
    if !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }

    // Idempotent retry check on (app_key, sender_id, client_uid)
    if client_uid.len > 0 {
        let std, ed = kboot_orm::db_prepare(db,
            "SELECT msg_id, msg_seq, msg_time, member_count FROM messages WHERE app_key = ? AND sender_id = ? AND client_uid = ? LIMIT 1");
        if ed.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(std, 1, app_key);
            let _ = kboot_orm::sqlite_bind_text(std, 2, sender_id);
            let _ = kboot_orm::sqlite_bind_text(std, 3, client_uid);
            let dup = kboot_orm::sqlite_step(std) == kboot_orm::SQLITE_ROW;
            if dup {
                col_str(std, 0, res.msg_id);
                res.msg_seq = kboot_orm::sqlite_col_int(std, 1);
                res.msg_time = kboot_orm::sqlite_col_int(std, 2);
                res.member_count = kboot_orm::sqlite_col_int(std, 3) as! i32;
            }
            kboot_orm::sqlite_finalize(std);
            if dup {
                recipients_out.clear();
                res.replayed = true;
                committed = kboot_orm::db_commit(db).is_ok();
                res.ok = committed;
                return committed;
            }
        }
    }

    let seq = next_conver_seq(db, app_key, res.conver_id[..], channel_type);

    res.msg_id.clear();
    if req_msg_id.len > 0 && req_msg_id.len <= 32 {
        res.msg_id.append(req_msg_id);
    } else {
        id_gen::generate_msg_id(now, channel_type, res.msg_id);
    }
    res.msg_seq = seq;
    res.msg_time = now;
    res.member_count = 0;

    // Collect recipients
    recipients_out.clear();
    if channel_type == 2 {
        let stm, em = kboot_orm::db_prepare(db, "SELECT member_id FROM group_members WHERE app_key = ? AND group_id = ?");
        if em.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(stm, 1, app_key);
            let _ = kboot_orm::sqlite_bind_text(stm, 2, target_id);
            var mid: u8[>..] = [];
            while kboot_orm::sqlite_step(stm) == kboot_orm::SQLITE_ROW {
                col_str(stm, 0, mid);
                if mid.len > 0 {
                    res.member_count += 1;
                    if mid[..] != sender_id {
                        if recipients_out.len > 0 { recipients_out.push('\n'); }
                        recipients_out.append(mid[..]);
                    }
                }
            }
            kboot_orm::sqlite_finalize(stm);
        }
    } else {
        recipients_out.append(target_id);
    }

    // Store message
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO messages(app_key, conver_id, channel_type, sub_channel, msg_id, msg_seq, sender_id, target_id, msg_type, msg_content, msg_time, flags, client_uid, member_count, updated_time) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, res.conver_id[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 3, channel_type);
    let _ = kboot_orm::sqlite_bind_text(st, 4, sub_channel);
    let _ = kboot_orm::sqlite_bind_text(st, 5, res.msg_id[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 6, seq);
    let _ = kboot_orm::sqlite_bind_text(st, 7, sender_id);
    let _ = kboot_orm::sqlite_bind_text(st, 8, target_id);
    let _ = kboot_orm::sqlite_bind_text(st, 9, msg_type);
    let _ = kboot_orm::sqlite_bind_text(st, 10, msg_content);
    let _ = kboot_orm::sqlite_bind_int(st, 11, now);
    let _ = kboot_orm::sqlite_bind_int(st, 12, flags);
    let _ = kboot_orm::sqlite_bind_text(st, 13, client_uid);
    let _ = kboot_orm::sqlite_bind_int(st, 14, res.member_count);
    let _ = kboot_orm::sqlite_bind_int(st, 15, now);
    let rc = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
    if rc != kboot_orm::SQLITE_DONE { return false; }

    // Update sender conversation (no unread increment; for groups, only if sender is still a member)
    if channel_type == 1 || (channel_type == 2 && is_member(db, app_key, target_id, sender_id)) {
        if !record_conversation(db, app_key, sender_id, target_id, channel_type, sub_channel, res.msg_id[..], seq, now, false) { return false; }
    }

    // Update recipient conversation(s) (unread += 1 unless inc_unread is false, e.g. kchat:sys)
    if channel_type == 1 || channel_type == 4 {
        if target_id != sender_id {
            if !record_conversation(db, app_key, target_id, sender_id, channel_type, sub_channel, res.msg_id[..], seq, now, inc_unread, 0) { return false; }
        }
    } else if channel_type == 2 {
        let mention_all = inc_unread && (find(msg_content, "\"mention_all\":true") >= 0);
        var muids_nl: u8[>..] = [];
        if inc_unread && find(msg_content, "\"mention_ids\"") >= 0 {
            json_codec::body_str_array_nl(msg_content, "mention_ids", muids_nl);
        } else if inc_unread && find(msg_content, "\"mention_uids\"") >= 0 {
            json_codec::body_str_array_nl(msg_content, "mention_uids", muids_nl);
        }
        if !mention_all && muids_nl.len == 0 {
            let inc: i64 = if inc_unread { 1 } else { 0 };
            let st_bc, ebc = kboot_orm::db_prepare(db,
                "INSERT INTO conversations(app_key, user_id, target_id, channel_type, sub_channel, sort_time, latest_msg_id, latest_msg_seq, latest_unread_index, unread_count, is_delete, updated_time, mention_type) SELECT app_key, member_id, ?, 2, ?, ?, ?, ?, ?, ?, 0, ?, 0 FROM group_members WHERE app_key=? AND group_id=? AND member_id!=? ON CONFLICT(app_key, user_id, target_id, channel_type, sub_channel) DO UPDATE SET sort_time = excluded.sort_time, latest_msg_id = CASE WHEN excluded.latest_msg_id != '' THEN excluded.latest_msg_id ELSE conversations.latest_msg_id END, latest_msg_seq = CASE WHEN excluded.latest_msg_seq > conversations.latest_msg_seq THEN excluded.latest_msg_seq ELSE conversations.latest_msg_seq END, latest_unread_index = CASE WHEN excluded.latest_unread_index > conversations.latest_unread_index THEN excluded.latest_unread_index ELSE conversations.latest_unread_index END, unread_count = conversations.unread_count + excluded.unread_count, is_delete = 0, updated_time = excluded.updated_time");
            if !ebc.is_ok() { return false; }
            let _ = kboot_orm::sqlite_bind_text(st_bc, 1, target_id);
            let _ = kboot_orm::sqlite_bind_text(st_bc, 2, sub_channel);
            let _ = kboot_orm::sqlite_bind_int(st_bc, 3, now);
            let _ = kboot_orm::sqlite_bind_text(st_bc, 4, res.msg_id[..]);
            let _ = kboot_orm::sqlite_bind_int(st_bc, 5, seq);
            let _ = kboot_orm::sqlite_bind_int(st_bc, 6, seq);
            let _ = kboot_orm::sqlite_bind_int(st_bc, 7, inc);
            let _ = kboot_orm::sqlite_bind_int(st_bc, 8, now);
            let _ = kboot_orm::sqlite_bind_text(st_bc, 9, app_key);
            let _ = kboot_orm::sqlite_bind_text(st_bc, 10, target_id);
            let _ = kboot_orm::sqlite_bind_text(st_bc, 11, sender_id);
            let rbc = kboot_orm::sqlite_step(st_bc);
            kboot_orm::sqlite_finalize(st_bc);
            if rbc != kboot_orm::SQLITE_DONE { return false; }
        } else {
            var pos: i64 = 0;
            while pos < recipients_out.len {
                let nl = find(recipients_out[pos..], "\n");
                let end = if nl < 0 { recipients_out.len } else { pos + nl };
                let ruid = recipients_out[pos..end];
                if ruid.len > 0 {
                    var mtype_flag: i32 = if mention_all { 1 } else { 0 };
                    if muids_nl.len > 0 {
                        var mp: i64 = 0;
                        while mp < muids_nl.len {
                            let mnl = find(muids_nl[mp..], "\n");
                            let mend = if mnl < 0 { muids_nl.len } else { mp + mnl };
                            if muids_nl[mp..mend] == ruid { mtype_flag = 2; break; }
                            if mnl < 0 { break; }
                            mp = mend + 1;
                        }
                    }
                    if !record_conversation(db, app_key, ruid, target_id, 2, sub_channel, res.msg_id[..], seq, now, inc_unread, mtype_flag) { return false; }
                }
                if nl < 0 { break; }
                pos = end + 1;
            }
        }
    }

    if push_delivery::should_enqueue(fcm::enabled(),inc_unread,channel_type,msg_type == types::MSG_SYS) &&
       !push_outbox::enqueue(db,app_key,res.msg_id[..],now) { return false; }

    committed = kboot_orm::db_commit(db).is_ok();
    if !committed { return false; }
    res.ok = true;
    return true;
}

// Build a DownMsg Protobuf for a message row, tailored to `viewer_id`.
fn encode_msg_row_down_pb(db: const kboot_orm::Db&, app_key: const u8[:], viewer_id: const u8[:],
                          sender_id: const u8[:], target_id: const u8[:], channel_type: i32,
                          msg_type: const u8[:], msg_id: const u8[:], msg_seq: i64,
                          msg_content: const u8[:], msg_time: i64, flags: i32, client_uid: const u8[:],
                          is_read: bool, member_count: i32, read_count: i32, out: u8[>..]&) {
    let is_send = (viewer_id == sender_id);
    // In private/system chat, DownMsg.targetId is the OTHER party from the viewer's perspective
    let view_target = if channel_type == 2 { target_id } else if is_send { target_id } else { sender_id };
    var sender_pb: u8[>..] = [];
    if channel_type == 2 {
        var u = types::UserRecord { .. };
        var gdname: u8[>..] = [];
        let has_gd = group_member_display_name(db, app_key, target_id, sender_id, gdname);
        if find_user(db, app_key, sender_id, u) {
            protocol::encode_user_info_pb(u.user_id[..], if has_gd { gdname[..] } else { u.nickname[..] }, u.user_portrait[..], u.updated_time, u.user_type, sender_pb);
        } else {
            protocol::encode_user_info_pb(sender_id, if has_gd { gdname[..] } else { sender_id }, "", 0, 0, sender_pb);
        }
    } else {
        encode_user_pb_by_id(db, app_key, sender_id, sender_pb);
    }
    var target_user_pb: u8[>..] = [];
    var grp_pb: u8[>..] = [];
    if channel_type == 2 {
        encode_group_pb_by_id(db, app_key, target_id, grp_pb);
    } else {
        encode_user_pb_by_id(db, app_key, view_target, target_user_pb);
    }
    protocol::encode_down_msg_pb(view_target, channel_type, msg_type, sender_id, msg_id, msg_seq,
        msg_content, msg_time, flags, is_send, client_uid, is_read, member_count, read_count,
        msg_seq, sender_pb[..], target_user_pb[..], grp_pb[..], out);
}

// A user's clear operation advances only that user's history cursor.
fn clear_history(db: const kboot_orm::Db&, app: const u8[:], uid: const u8[:],
                 target: const u8[:], channel: i32, now: i64) -> bool {
    if uid.len == 0 || target.len == 0 { return false; }
    var cid: u8[>..] = [];
    types::make_conver_id(uid, target, channel, cid);
    if !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    let mark, e = kboot_orm::db_prepare(db,
        "INSERT INTO history_clears(app_key,user_id,conver_id,channel_type,through_seq) SELECT ?,?,?,?,COALESCE(MAX(msg_seq),0) FROM messages WHERE app_key=? AND conver_id=? AND channel_type=? ON CONFLICT(app_key,user_id,conver_id,channel_type) DO UPDATE SET through_seq=excluded.through_seq");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(mark, 1, app);
    let _ = kboot_orm::sqlite_bind_text(mark, 2, uid);
    let _ = kboot_orm::sqlite_bind_text(mark, 3, cid[..]);
    let _ = kboot_orm::sqlite_bind_int(mark, 4, channel);
    let _ = kboot_orm::sqlite_bind_text(mark, 5, app);
    let _ = kboot_orm::sqlite_bind_text(mark, 6, cid[..]);
    let _ = kboot_orm::sqlite_bind_int(mark, 7, channel);
    let marked = kboot_orm::sqlite_step(mark) == kboot_orm::SQLITE_DONE;
    kboot_orm::sqlite_finalize(mark);
    if !marked { return false; }
    let reset, err = kboot_orm::db_prepare(db,
        "UPDATE conversations SET latest_msg_id='',unread_count=0,unread_tag=0,latest_read_index=latest_unread_index,updated_time=? WHERE app_key=? AND user_id=? AND target_id=? AND channel_type=?");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_int(reset, 1, now);
    let _ = kboot_orm::sqlite_bind_text(reset, 2, app);
    let _ = kboot_orm::sqlite_bind_text(reset, 3, uid);
    let _ = kboot_orm::sqlite_bind_text(reset, 4, target);
    let _ = kboot_orm::sqlite_bind_int(reset, 5, channel);
    let updated = kboot_orm::sqlite_step(reset) == kboot_orm::SQLITE_DONE;
    kboot_orm::sqlite_finalize(reset);
    if !updated { return false; }
    committed = kboot_orm::db_commit(db).is_ok();
    return committed;
}

fn is_member(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], uid: const u8[:]) -> bool {
    return group_role(db, app, gid, uid) >= 0;
}

fn group_role(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], uid: const u8[:]) -> i64 {
    let stmt, err = kboot_orm::db_prepare(db, "SELECT role FROM group_members WHERE app_key=? AND group_id=? AND member_id=?");
    if !err.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(stmt);
    let _ = kboot_orm::sqlite_bind_text(stmt, 1, app);
    let _ = kboot_orm::sqlite_bind_text(stmt, 2, gid);
    let _ = kboot_orm::sqlite_bind_text(stmt, 3, uid);
    if kboot_orm::sqlite_step(stmt) != kboot_orm::SQLITE_ROW { return -1; }
    return kboot_orm::sqlite_col_int(stmt, 0);
}

fn enroll_group(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], actor: const u8[:],
                create: bool, name: const u8[:], portrait: const u8[:], members: const u8[:]) -> bool {
    if gid.len == 0 || !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    let now = kboot_ddd::now_ms();
    if create {
        var existing = types::GroupRecord { .. };
        if find_group(db, app, gid, existing) || !upsert_group(db, app, gid, name, portrait, actor) ||
           !add_group_member(db, app, gid, actor, 2) ||
           !record_conversation(db, app, actor, gid, 2, "", "", 0, now, false) { return false; }
    } else if !is_member(db, app, gid, actor) { return false; }
    var pos: i64 = 0;
    while pos < members.len {
        let nl = find(members[pos..], "\n");
        let end = if nl < 0 { members.len } else { pos + nl };
        let mid = members[pos..end];
        if mid.len > 0 && mid != actor && !is_member(db, app, gid, mid) {
            var user = types::UserRecord { .. };
            if !find_user(db, app, mid, user) || !add_group_member(db, app, gid, mid, 0) ||
               !record_conversation(db, app, mid, gid, 2, "", "", 0, now, false) { return false; }
        }
        pos = end + 1;
    }
    committed = kboot_orm::db_commit(db).is_ok();
    return committed;
}

// Client mutations are scoped separately from administrator operations.
fn message_belongs_to_conver(db: const kboot_orm::Db&, app: const u8[:], viewer: const u8[:],
                             tid: const u8[:], ctype: i32, mid: const u8[:]) -> bool {
    if mid.len == 0 || tid.len == 0 { return false; }
    var cid: u8[>..] = [];
    types::make_conver_id(viewer, tid, ctype, cid);
    let st, err = kboot_orm::db_prepare(db,
        "SELECT 1 FROM messages WHERE app_key=? AND msg_id=? AND conver_id=? AND channel_type=? AND is_delete=0 AND is_recall=0 LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, mid);
    let _ = kboot_orm::sqlite_bind_text(st, 3, cid[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 4, ctype);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
}

fn update_own_message(db: const kboot_orm::Db&, app: const u8[:], uid: const u8[:], mid: const u8[:],
                      recall: bool, content: const u8[:]) -> bool {
    if mid.len == 0 || uid.len == 0 || (!recall && (content.len == 0 || content.len > 4096)) { return false; }
    let now = kboot_ddd::now_ms();
    if !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    let sql = if recall {
        "UPDATE messages SET is_recall=1,msg_type='kchat:recallinfo',msg_content='{\"recall\":true}',updated_time=? WHERE app_key=? AND sender_id=? AND msg_id=? AND is_delete=0 AND is_recall=0 AND (channel_type<>2 OR EXISTS(SELECT 1 FROM group_members gm WHERE gm.app_key=? AND gm.group_id=messages.target_id AND gm.member_id=?)) RETURNING target_id,channel_type,msg_seq"
    } else {
        "UPDATE messages SET msg_content=?,flags=flags|8,updated_time=? WHERE app_key=? AND sender_id=? AND msg_id=? AND msg_type='kchat:text' AND is_delete=0 AND is_recall=0 AND (channel_type<>2 OR EXISTS(SELECT 1 FROM group_members gm WHERE gm.app_key=? AND gm.group_id=messages.target_id AND gm.member_id=?)) RETURNING target_id,channel_type,msg_seq"
    };
    let stmt, err = kboot_orm::db_prepare(db, sql);
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(stmt);
    if recall {
        let _ = kboot_orm::sqlite_bind_int(stmt, 1, now);
        let _ = kboot_orm::sqlite_bind_text(stmt, 2, app);
        let _ = kboot_orm::sqlite_bind_text(stmt, 3, uid);
        let _ = kboot_orm::sqlite_bind_text(stmt, 4, mid);
        let _ = kboot_orm::sqlite_bind_text(stmt, 5, app);
        let _ = kboot_orm::sqlite_bind_text(stmt, 6, uid);
    } else {
        let _ = kboot_orm::sqlite_bind_text(stmt, 1, content);
        let _ = kboot_orm::sqlite_bind_int(stmt, 2, now);
        let _ = kboot_orm::sqlite_bind_text(stmt, 3, app);
        let _ = kboot_orm::sqlite_bind_text(stmt, 4, uid);
        let _ = kboot_orm::sqlite_bind_text(stmt, 5, mid);
        let _ = kboot_orm::sqlite_bind_text(stmt, 6, app);
        let _ = kboot_orm::sqlite_bind_text(stmt, 7, uid);
    }
    if kboot_orm::sqlite_step(stmt) != kboot_orm::SQLITE_ROW { return false; }
    var tid: u8[>..] = []; col_str(stmt, 0, tid);
    let ct = kboot_orm::sqlite_col_int(stmt, 1) as! i32;
    let mseq = kboot_orm::sqlite_col_int(stmt, 2);
    if kboot_orm::sqlite_step(stmt) != kboot_orm::SQLITE_DONE { return false; }
    if recall {
        let dt, edt = kboot_orm::db_prepare(db, "DELETE FROM top_msgs WHERE app_key=? AND msg_id=?");
        if edt.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(dt, 1, app);
            let _ = kboot_orm::sqlite_bind_text(dt, 2, mid);
            let _ = kboot_orm::sqlite_step(dt);
            kboot_orm::sqlite_finalize(dt);
        }
        if ct == 1 && tid.len > 0 && tid[..] != uid {
            let dec, edec = kboot_orm::db_prepare(db,
                "UPDATE conversations SET unread_count=CASE WHEN unread_count>0 THEN unread_count-1 ELSE 0 END, updated_time=? WHERE app_key=? AND user_id=? AND target_id=? AND channel_type=1 AND latest_read_index < ? AND NOT EXISTS(SELECT 1 FROM user_msg_reads r WHERE r.app_key=conversations.app_key AND r.msg_id=? AND r.user_id=conversations.user_id)");
            if edec.is_ok() {
                let _ = kboot_orm::sqlite_bind_int(dec, 1, now);
                let _ = kboot_orm::sqlite_bind_text(dec, 2, app);
                let _ = kboot_orm::sqlite_bind_text(dec, 3, tid[..]);
                let _ = kboot_orm::sqlite_bind_text(dec, 4, uid);
                let _ = kboot_orm::sqlite_bind_int(dec, 5, mseq);
                let _ = kboot_orm::sqlite_bind_text(dec, 6, mid);
                let _ = kboot_orm::sqlite_step(dec);
                kboot_orm::sqlite_finalize(dec);
            }
        } else if ct == 2 && tid.len > 0 {
            let dec, edec = kboot_orm::db_prepare(db,
                "UPDATE conversations SET unread_count=CASE WHEN unread_count>0 THEN unread_count-1 ELSE 0 END, updated_time=? WHERE app_key=? AND target_id=? AND channel_type=2 AND user_id<>? AND latest_read_index < ? AND NOT EXISTS(SELECT 1 FROM user_msg_reads r WHERE r.app_key=conversations.app_key AND r.msg_id=? AND r.user_id=conversations.user_id)");
            if edec.is_ok() {
                let _ = kboot_orm::sqlite_bind_int(dec, 1, now);
                let _ = kboot_orm::sqlite_bind_text(dec, 2, app);
                let _ = kboot_orm::sqlite_bind_text(dec, 3, tid[..]);
                let _ = kboot_orm::sqlite_bind_text(dec, 4, uid);
                let _ = kboot_orm::sqlite_bind_int(dec, 5, mseq);
                let _ = kboot_orm::sqlite_bind_text(dec, 6, mid);
                let _ = kboot_orm::sqlite_step(dec);
                kboot_orm::sqlite_finalize(dec);
            }
        }
    }
    committed = kboot_orm::db_commit(db).is_ok();
    return committed;
}

fn hide_message(db: const kboot_orm::Db&, app: const u8[:], uid: const u8[:], mid: const u8[:]) -> bool {
    let stmt, err = kboot_orm::db_prepare(db,
        "INSERT INTO hidden_messages(app_key,user_id,msg_id) VALUES(?,?,?) ON CONFLICT DO NOTHING");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(stmt);
    let _ = kboot_orm::sqlite_bind_text(stmt, 1, app);
    let _ = kboot_orm::sqlite_bind_text(stmt, 2, uid);
    let _ = kboot_orm::sqlite_bind_text(stmt, 3, mid);
    if kboot_orm::sqlite_step(stmt) != kboot_orm::SQLITE_DONE { return false; }
    // Fallback latest_msg_id on the viewer's conversation when hiding the current latest message
    let stf, ef = kboot_orm::db_prepare(db,
        "SELECT conver_id, channel_type, CASE WHEN channel_type=2 THEN target_id WHEN sender_id=? THEN target_id ELSE sender_id END FROM messages WHERE app_key=? AND msg_id=? LIMIT 1");
    if ef.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(stf, 1, uid);
        let _ = kboot_orm::sqlite_bind_text(stf, 2, app);
        let _ = kboot_orm::sqlite_bind_text(stf, 3, mid);
        if kboot_orm::sqlite_step(stf) == kboot_orm::SQLITE_ROW {
            var cid: u8[>..] = []; col_str(stf, 0, cid);
            let ct = kboot_orm::sqlite_col_int(stf, 1) as! i32;
            var view_tid: u8[>..] = []; col_str(stf, 2, view_tid);
            kboot_orm::sqlite_finalize(stf);
            let stn, en = kboot_orm::db_prepare(db,
                "SELECT m.msg_id FROM messages m WHERE m.app_key=? AND m.conver_id=? AND m.channel_type=? AND m.is_delete=0 AND NOT EXISTS (SELECT 1 FROM hidden_messages h WHERE h.app_key=m.app_key AND h.user_id=? AND h.msg_id=m.msg_id) AND NOT EXISTS (SELECT 1 FROM history_clears c WHERE c.app_key=m.app_key AND c.user_id=? AND c.conver_id=m.conver_id AND c.channel_type=m.channel_type AND c.through_seq>=m.msg_seq) ORDER BY m.msg_seq DESC LIMIT 1");
            var fallback_mid: u8[>..] = [];
            if en.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(stn, 1, app);
                let _ = kboot_orm::sqlite_bind_text(stn, 2, cid[..]);
                let _ = kboot_orm::sqlite_bind_int(stn, 3, ct);
                let _ = kboot_orm::sqlite_bind_text(stn, 4, uid);
                let _ = kboot_orm::sqlite_bind_text(stn, 5, uid);
                if kboot_orm::sqlite_step(stn) == kboot_orm::SQLITE_ROW { col_str(stn, 0, fallback_mid); }
                kboot_orm::sqlite_finalize(stn);
            }
            let stu, eu = kboot_orm::db_prepare(db,
                "UPDATE conversations SET latest_msg_id=?, updated_time=? WHERE app_key=? AND user_id=? AND target_id=? AND channel_type=? AND latest_msg_id=?");
            if eu.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(stu, 1, fallback_mid[..]);
                let _ = kboot_orm::sqlite_bind_int(stu, 2, kboot_ddd::now_ms());
                let _ = kboot_orm::sqlite_bind_text(stu, 3, app);
                let _ = kboot_orm::sqlite_bind_text(stu, 4, uid);
                let _ = kboot_orm::sqlite_bind_text(stu, 5, view_tid[..]);
                let _ = kboot_orm::sqlite_bind_int(stu, 6, ct);
                let _ = kboot_orm::sqlite_bind_text(stu, 7, mid);
                let _ = kboot_orm::sqlite_step(stu);
                kboot_orm::sqlite_finalize(stu);
            }
        } else {
            kboot_orm::sqlite_finalize(stf);
        }
    }
    return true;
}

// File locations are derived from the authenticated tenant and original
// sender, never from a client-provided path or a remote URL.
fn valid_attachment(app: const u8[:], sender: const u8[:], key: const u8[:]) -> bool {
    if key.len != 32 || app.len == 0 || sender.len == 0 { return false; }
    for b in key { if !(b >= '0' && b <= '9') && !(b >= 'a' && b <= 'f') { return false; } }
    return true;
}

fn attachment_path(app: const u8[:], sender: const u8[:], key: const u8[:], path: u8[>..]&) -> bool {
    if !valid_attachment(app, sender, key) || !kfs_store::local_directory("attachments", path) { return false; }
    path.push('/');
    hex::encode(path, app);
    path.push('/');
    hex::encode(path, sender);
    path.push('/');
    path.append(key);
    return true;
}

fn store_attachment(app: const u8[:], sender: const u8[:], bytes: const u8[:], key: u8[>..]&) -> bool {
    var nonce: u8[16] = [0; 16];
    if !kfs_store::valid_object_size(bytes.len) || !random_bytes(nonce[..]) { return false; }
    hex::encode(key, nonce[..]);
    if kfs_store::using_kfs() {
        return kfs_store::put_attachment(app, sender, key[..], bytes);
    }
    if !kfs_store::enabled() { return false; }
    var path: u8[>..] = [];
    if !attachment_path(app, sender, key[..], path) || !make_dir_all(path[..path.len-33]) { return false; }
    return write_file_atomic(path[..], bytes);
}

fn read_thumbnail(path: const u8[:], portrait: bool, out: u8[>..]&) -> bool {
    out.clear();
    if stat_size(path,false) > thumbnail::MAX_BYTES || !read_file(path,out) { out.clear(); return false; }
    let w,h = thumbnail::dimensions(out[..]);
    if w == 0 || (portrait && (w != h || w > 144)) { out.clear(); return false; }
    return true;
}

fn read_thumbnail_attachment(app: const u8[:], sender: const u8[:], key: const u8[:], portrait: bool, out: u8[>..]&) -> bool {
    out.clear();
    if !valid_attachment(app, sender, key) { return false; }
    if kfs_store::using_kfs() {
        if !kfs_store::get_attachment(app, sender, key, out) || out.len > thumbnail::MAX_BYTES { out.clear(); return false; }
        let w,h = thumbnail::dimensions(out[..]);
        if w == 0 || (portrait && (w != h || w > 144)) { out.clear(); return false; }
        return true;
    }
    var path: u8[>..] = [];
    return attachment_path(app, sender, key, path) && read_thumbnail(path[..], portrait, out);
}

fn portrait_data(app: const u8[:], uid: const u8[:], ref: const u8[:], out: u8[>..]&) -> bool {
    return starts_with(ref,"portrait:") && read_thumbnail_attachment(app, uid, ref[9..], true, out);
}

fn copy_group_portrait(app: const u8[:], uploader: const u8[:], gid: const u8[:], ref: const u8[:]) -> bool {
    var pixels: u8[>..] = [];
    if !portrait_data(app, uploader, ref, pixels) { return false; }
    let key = ref[9..];
    var gscope: u8[>..] = [];
    format(gscope, "grp:", gid);
    if kfs_store::using_kfs() {
        return kfs_store::put_attachment(app, gscope[..], key, pixels[..]);
    }
    var dst: u8[>..] = [];
    if !attachment_path(app, gscope[..], key, dst) || !make_dir_all(dst[..dst.len - 33]) { return false; }
    return write_file_atomic(dst[..], pixels[..]);
}

fn group_portrait_data(app: const u8[:], gid: const u8[:], ref: const u8[:], out: u8[>..]&) -> bool {
    var gscope: u8[>..] = [];
    format(gscope, "grp:", gid);
    return starts_with(ref, "portrait:") && read_thumbnail_attachment(app, gscope[..], ref[9..], true, out);
}

fn can_view_message(db: const kboot_orm::Db&, app_key: const u8[:], viewer_id: const u8[:], msg_id: const u8[:]) -> bool {
    if msg_id.len == 0 { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "SELECT 1 FROM messages m WHERE app_key = ? AND msg_id = ? AND is_delete = 0 AND ((m.channel_type!=2 AND (m.sender_id=? OR m.target_id=?)) OR (m.channel_type=2 AND EXISTS (SELECT 1 FROM group_members g WHERE g.app_key=m.app_key AND g.group_id=m.target_id AND g.member_id=?))) AND NOT EXISTS (SELECT 1 FROM hidden_messages h WHERE h.app_key=m.app_key AND h.user_id=? AND h.msg_id=m.msg_id) AND NOT EXISTS (SELECT 1 FROM history_clears c WHERE c.app_key=m.app_key AND c.user_id=? AND c.conver_id=m.conver_id AND c.channel_type=m.channel_type AND c.through_seq>=m.msg_seq) LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, viewer_id);
    let _ = kboot_orm::sqlite_bind_text(st, 4, viewer_id);
    let _ = kboot_orm::sqlite_bind_text(st, 5, viewer_id);
    let _ = kboot_orm::sqlite_bind_text(st, 6, viewer_id);
    let _ = kboot_orm::sqlite_bind_text(st, 7, viewer_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
}

fn load_latest_msg_down_pb(db: const kboot_orm::Db&, app_key: const u8[:], viewer_id: const u8[:],
                           msg_id: const u8[:], out: u8[>..]&, attachment: bool = false, preview: bool = false) -> bool {
    if msg_id.len == 0 { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "SELECT sender_id, target_id, channel_type, msg_type, msg_id, msg_seq, msg_content, msg_time, flags, client_uid, is_read, member_count, read_count FROM messages m WHERE app_key = ? AND msg_id = ? AND is_delete = 0 AND ((m.channel_type!=2 AND (m.sender_id=? OR m.target_id=?)) OR (m.channel_type=2 AND EXISTS (SELECT 1 FROM group_members g WHERE g.app_key=m.app_key AND g.group_id=m.target_id AND g.member_id=?))) AND NOT EXISTS (SELECT 1 FROM hidden_messages h WHERE h.app_key=m.app_key AND h.user_id=? AND h.msg_id=m.msg_id) AND NOT EXISTS (SELECT 1 FROM history_clears c WHERE c.app_key=m.app_key AND c.user_id=? AND c.conver_id=m.conver_id AND c.channel_type=m.channel_type AND c.through_seq>=m.msg_seq) LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, viewer_id);
    let _ = kboot_orm::sqlite_bind_text(st, 4, viewer_id);
    let _ = kboot_orm::sqlite_bind_text(st, 5, viewer_id);
    let _ = kboot_orm::sqlite_bind_text(st, 6, viewer_id);
    let _ = kboot_orm::sqlite_bind_text(st, 7, viewer_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    var sid: u8[>..] = []; col_str(st, 0, sid);
    var tid: u8[>..] = []; col_str(st, 1, tid);
    let ctype = kboot_orm::sqlite_col_int(st, 2) as! i32;
    var mtype: u8[>..] = []; col_str(st, 3, mtype);
    var mid: u8[>..] = []; col_str(st, 4, mid);
    let mseq = kboot_orm::sqlite_col_int(st, 5);
    var mcontent: u8[>..] = []; col_str(st, 6, mcontent);
    if attachment {
        if mtype[..] != "kchat:file" && mtype[..] != "kchat:img" { return false; }
        var ref: u8[>..] = [];
        var path: u8[>..] = [];
        if preview && mtype[..] != "kchat:img" { return false; }
        if !json_codec::body_str(mcontent[..], if preview { "thumbnail" } else { "url" }, ref) || !starts_with(ref[..], "attachment:") ||
           !valid_attachment(app_key, sid[..], ref[11..]) { return false; }
        if preview { return read_thumbnail_attachment(app_key, sid[..], ref[11..], false, out); }
        if kfs_store::using_kfs() { return kfs_store::get_attachment(app_key, sid[..], ref[11..], out); }
        return attachment_path(app_key, sid[..], ref[11..], path) && read_file(path[..], out);
    }
    let mtime = kboot_orm::sqlite_col_int(st, 7);
    let flags = kboot_orm::sqlite_col_int(st, 8) as! i32;
    var cuid: u8[>..] = []; col_str(st, 9, cuid);
    let is_read = kboot_orm::sqlite_col_int(st, 10) != 0;
    let mcnt = kboot_orm::sqlite_col_int(st, 11) as! i32;
    let rcnt = kboot_orm::sqlite_col_int(st, 12) as! i32;
    encode_msg_row_down_pb(db, app_key, viewer_id, sid[..], tid[..], ctype, mtype[..], mid[..],
        mseq, mcontent[..], mtime, flags, cuid[..], is_read, mcnt, rcnt, out);
    return true;
}

// Pre-encode a pushed message once for sender and once for other recipients (eliminates N+1 group fanout).
fn load_msg_push_bundle(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:],
                        sender_out: u8[>..]&, ch_type_out: i32&,
                        pb_sender: u8[>..]&, pb_other: u8[>..]&) -> bool {
    sender_out.clear();
    pb_sender.clear();
    pb_other.clear();
    ch_type_out = 0;
    if msg_id.len == 0 { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "SELECT sender_id, target_id, channel_type, msg_type, msg_id, msg_seq, msg_content, msg_time, flags, client_uid, is_read, member_count, read_count FROM messages WHERE app_key = ? AND msg_id = ? AND is_delete = 0 LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    col_str(st, 0, sender_out);
    var tid: u8[>..] = []; col_str(st, 1, tid);
    let ctype = kboot_orm::sqlite_col_int(st, 2) as! i32;
    ch_type_out = ctype;
    var mtype: u8[>..] = []; col_str(st, 3, mtype);
    var mid: u8[>..] = []; col_str(st, 4, mid);
    let mseq = kboot_orm::sqlite_col_int(st, 5);
    var mcontent: u8[>..] = []; col_str(st, 6, mcontent);
    let mtime = kboot_orm::sqlite_col_int(st, 7);
    let flags = kboot_orm::sqlite_col_int(st, 8) as! i32;
    var cuid: u8[>..] = []; col_str(st, 9, cuid);
    let is_read = kboot_orm::sqlite_col_int(st, 10) != 0;
    let mcnt = kboot_orm::sqlite_col_int(st, 11) as! i32;
    let rcnt = kboot_orm::sqlite_col_int(st, 12) as! i32;
    var sender_pb: u8[>..] = [];
    if ctype == 2 {
        var u = types::UserRecord { .. };
        var gdname: u8[>..] = [];
        let has_gd = group_member_display_name(db, app_key, tid[..], sender_out[..], gdname);
        if find_user(db, app_key, sender_out[..], u) {
            protocol::encode_user_info_pb(u.user_id[..], if has_gd { gdname[..] } else { u.nickname[..] }, u.user_portrait[..], u.updated_time, u.user_type, sender_pb);
        } else {
            protocol::encode_user_info_pb(sender_out[..], if has_gd { gdname[..] } else { sender_out[..] }, "", 0, 0, sender_pb);
        }
        var grp_pb: u8[>..] = [];
        encode_group_pb_by_id(db, app_key, tid[..], grp_pb);
        protocol::encode_down_msg_pb(tid[..], ctype, mtype[..], sender_out[..], mid[..], mseq,
            mcontent[..], mtime, flags, true, cuid[..], is_read, mcnt, rcnt, mseq, sender_pb[..], [], grp_pb[..], pb_sender);
        protocol::encode_down_msg_pb(tid[..], ctype, mtype[..], sender_out[..], mid[..], mseq,
            mcontent[..], mtime, flags, false, cuid[..], is_read, mcnt, rcnt, mseq, sender_pb[..], [], grp_pb[..], pb_other);
    } else {
        encode_user_pb_by_id(db, app_key, sender_out[..], sender_pb);
        var peer_pb: u8[>..] = [];
        encode_user_pb_by_id(db, app_key, tid[..], peer_pb);
        protocol::encode_down_msg_pb(tid[..], ctype, mtype[..], sender_out[..], mid[..], mseq,
            mcontent[..], mtime, flags, true, cuid[..], is_read, mcnt, rcnt, mseq, sender_pb[..], peer_pb[..], [], pb_sender);
        protocol::encode_down_msg_pb(sender_out[..], ctype, mtype[..], sender_out[..], mid[..], mseq,
            mcontent[..], mtime, flags, false, cuid[..], is_read, mcnt, rcnt, mseq, sender_pb[..], sender_pb[..], [], pb_other);
    }
    return true;
}

fn is_msg_sender(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:], user_id: const u8[:]) -> bool {
    if app_key.len == 0 || msg_id.len == 0 || user_id.len == 0 { return false; }
    let st, err = kboot_orm::db_prepare(db, "SELECT 1 FROM messages WHERE app_key = ? AND msg_id = ? AND sender_id = ? AND is_delete = 0 LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
}

fn recall_message(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:]) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE messages SET is_recall = 1, msg_type = 'kchat:recallinfo', msg_content = '{\"recall\":true}' WHERE app_key = ? AND msg_id = ? RETURNING msg_id");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn modify_message(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:],
                  msg_type: const u8[:], msg_content: const u8[:]) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE messages SET msg_type = CASE WHEN ? != '' THEN ? ELSE msg_type END, msg_content = ? WHERE app_key = ? AND msg_id = ?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, msg_type);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_type);
    let _ = kboot_orm::sqlite_bind_text(st, 3, msg_content);
    let _ = kboot_orm::sqlite_bind_text(st, 4, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 5, msg_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn delete_message(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:]) {
    let st, err = kboot_orm::db_prepare(db, "UPDATE messages SET is_delete = 1 WHERE app_key = ? AND msg_id = ?");
    if !err.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    let _ = kboot_orm::sqlite_step(st);
}

// Pending requests are directional. A decision consumes exactly one request
// and the two contact rows become visible together at commit.
fn step_returning_ok(st: u64) -> bool {
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    var rc = kboot_orm::sqlite_step(st);
    while rc == kboot_orm::SQLITE_ROW { rc = kboot_orm::sqlite_step(st); }
    return rc == kboot_orm::SQLITE_DONE;
}

fn request_contact(db: const kboot_orm::Db&, app: const u8[:], actor: const u8[:], peer: const u8[:], greeting: const u8[:] = "") -> bool {
    if actor == peer || peer.len == 0 || greeting.len > 128 { return false; }
    let now = kboot_ddd::now_ms();
    let st, e = kboot_orm::db_prepare(db, str(
        "INSERT INTO friend_applications(app_key,sponsor_id,recipient_id,status,apply_time,greeting) SELECT ?,?,?,0,?,? ",
        "WHERE EXISTS(SELECT 1 FROM users WHERE app_key=? AND user_id=?) ",
        "AND NOT EXISTS(SELECT 1 FROM friends WHERE app_key=? AND user_id=? AND friend_id=?) ",
        "AND NOT EXISTS(SELECT 1 FROM block_users WHERE app_key=? AND user_id=? AND block_user_id=?) ",
        "AND NOT EXISTS(SELECT 1 FROM friend_applications WHERE app_key=? AND sponsor_id=? AND recipient_id=? AND status=0) ",
        "ON CONFLICT(app_key,sponsor_id,recipient_id) DO UPDATE SET status=0,apply_time=excluded.apply_time,greeting=excluded.greeting WHERE friend_applications.status<>0 RETURNING sponsor_id"));
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, actor);
    let _ = kboot_orm::sqlite_bind_text(st, 3, peer);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let _ = kboot_orm::sqlite_bind_text(st, 5, greeting);
    let _ = kboot_orm::sqlite_bind_text(st, 6, app);
    let _ = kboot_orm::sqlite_bind_text(st, 7, peer);
    let _ = kboot_orm::sqlite_bind_text(st, 8, app);
    let _ = kboot_orm::sqlite_bind_text(st, 9, actor);
    let _ = kboot_orm::sqlite_bind_text(st, 10, peer);
    let _ = kboot_orm::sqlite_bind_text(st, 11, app);
    let _ = kboot_orm::sqlite_bind_text(st, 12, peer);
    let _ = kboot_orm::sqlite_bind_text(st, 13, actor);
    let _ = kboot_orm::sqlite_bind_text(st, 14, app);
    let _ = kboot_orm::sqlite_bind_text(st, 15, peer);
    let _ = kboot_orm::sqlite_bind_text(st, 16, actor);
    return step_returning_ok(st);
}

fn cancel_contact_request(db: const kboot_orm::Db&, app: const u8[:], actor: const u8[:], peer: const u8[:]) -> bool {
    if actor == peer || peer.len == 0 { return false; }
    let st, e = kboot_orm::db_prepare(db,
        "DELETE FROM friend_applications WHERE app_key=? AND sponsor_id=? AND recipient_id=? AND status=0 RETURNING sponsor_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, actor);
    let _ = kboot_orm::sqlite_bind_text(st, 3, peer);
    return step_returning_ok(st);
}

fn decide_contact(db: const kboot_orm::Db&, app: const u8[:], actor: const u8[:], peer: const u8[:], accept: bool) -> bool {
    if actor == peer || peer.len == 0 || !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    let sd, ed = kboot_orm::db_prepare(db,
        "DELETE FROM friend_applications WHERE app_key=? AND recipient_id=? AND sponsor_id=? AND status=0 RETURNING sponsor_id");
    if !ed.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(sd, 1, app);
    let _ = kboot_orm::sqlite_bind_text(sd, 2, actor);
    let _ = kboot_orm::sqlite_bind_text(sd, 3, peer);
    let del_ok = step_returning_ok(sd);
    kboot_orm::sqlite_finalize(sd);
    if !del_ok { return false; }
    if accept {
        if is_user_blocked(db, app, actor, peer) || is_user_blocked(db, app, peer, actor) { return false; }
        // Clean up any reverse pending request between the same pair so no ghost reminder remains.
        let sr, er = kboot_orm::db_prepare(db,
            "DELETE FROM friend_applications WHERE app_key=? AND sponsor_id=? AND recipient_id=? AND status=0");
        if er.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(sr, 1, app);
            let _ = kboot_orm::sqlite_bind_text(sr, 2, actor);
            let _ = kboot_orm::sqlite_bind_text(sr, 3, peer);
            let _ = kboot_orm::sqlite_step(sr);
            kboot_orm::sqlite_finalize(sr);
        }
        let now = kboot_ddd::now_ms();
        let si, ei = kboot_orm::db_prepare(db,
            "INSERT INTO friends(app_key,user_id,friend_id,created_time,updated_time) VALUES(?,?,?,?,?),(?,?,?,?,?) ON CONFLICT(app_key,user_id,friend_id) DO UPDATE SET updated_time=excluded.updated_time RETURNING user_id");
        if !ei.is_ok() { return false; }
        let _ = kboot_orm::sqlite_bind_text(si, 1, app);
        let _ = kboot_orm::sqlite_bind_text(si, 2, actor);
        let _ = kboot_orm::sqlite_bind_text(si, 3, peer);
        let _ = kboot_orm::sqlite_bind_int(si, 4, now);
        let _ = kboot_orm::sqlite_bind_int(si, 5, now);
        let _ = kboot_orm::sqlite_bind_text(si, 6, app);
        let _ = kboot_orm::sqlite_bind_text(si, 7, peer);
        let _ = kboot_orm::sqlite_bind_text(si, 8, actor);
        let _ = kboot_orm::sqlite_bind_int(si, 9, now);
        let _ = kboot_orm::sqlite_bind_int(si, 10, now);
        let ins_ok = step_returning_ok(si);
        kboot_orm::sqlite_finalize(si);
        if !ins_ok { return false; }
    }
    committed = kboot_orm::db_commit(db).is_ok();
    return committed;
}

fn remove_contact(db: const kboot_orm::Db&, app: const u8[:], actor: const u8[:], peer: const u8[:]) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "DELETE FROM friends WHERE app_key=? AND ((user_id=? AND friend_id=?) OR (user_id=? AND friend_id=?)) RETURNING user_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, actor);
    let _ = kboot_orm::sqlite_bind_text(st, 3, peer);
    let _ = kboot_orm::sqlite_bind_text(st, 4, peer);
    let _ = kboot_orm::sqlite_bind_text(st, 5, actor);
    return step_returning_ok(st);
}

fn rename_contact(db: const kboot_orm::Db&, app: const u8[:], actor: const u8[:], peer: const u8[:], note: const u8[:]) -> bool {
    if note.len > 128 { return false; }
    let st, e = kboot_orm::db_prepare(db,
        "UPDATE friends SET display_name=?,updated_time=? WHERE app_key=? AND user_id=? AND friend_id=? RETURNING user_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, note);
    let _ = kboot_orm::sqlite_bind_int(st, 2, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, actor);
    let _ = kboot_orm::sqlite_bind_text(st, 5, peer);
    return step_returning_ok(st);
}

fn contact_list(db: const kboot_orm::Db&, app: const u8[:], actor: const u8[:], requests: bool, out: u8[>..]&) -> bool {
    if requests {
        let st, e = kboot_orm::db_prepare(db,
            "SELECT u.user_id,u.nickname,u.user_portrait,'',CASE WHEN a.sponsor_id=? THEN 1 ELSE 0 END,u.login_account,a.greeting FROM friend_applications a JOIN users u ON u.app_key=a.app_key AND u.user_id=CASE WHEN a.sponsor_id=? THEN a.recipient_id ELSE a.sponsor_id END WHERE a.app_key=? AND a.status=0 AND (a.sponsor_id=? OR a.recipient_id=?) ORDER BY a.apply_time DESC,u.user_id");
        if !e.is_ok() { return false; }
        defer kboot_orm::sqlite_finalize(st);
        let _ = kboot_orm::sqlite_bind_text(st, 1, actor);
        let _ = kboot_orm::sqlite_bind_text(st, 2, actor);
        let _ = kboot_orm::sqlite_bind_text(st, 3, app);
        let _ = kboot_orm::sqlite_bind_text(st, 4, actor);
        let _ = kboot_orm::sqlite_bind_text(st, 5, actor);
        return emit_directory_rows(st, out);
    }
    let st, e = kboot_orm::db_prepare(db,
        "SELECT u.user_id,u.nickname,u.user_portrait,f.display_name,0,u.login_account,'' FROM friends f JOIN users u ON u.app_key=f.app_key AND u.user_id=f.friend_id WHERE f.app_key=? AND f.user_id=? ORDER BY lower(COALESCE(NULLIF(f.display_name,''),u.nickname)),u.user_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, actor);
    return emit_directory_rows(st, out);
}

fn search_contacts(db: const kboot_orm::Db&, app: const u8[:], query: const u8[:], out: u8[>..]&) -> bool {
    if query.len == 0 || query.len > 128 { return false; }
    var sql: u8[>..] = [];
    sql.append("SELECT user_id,nickname,user_portrait,'',0,login_account,'' FROM users WHERE app_key=? AND (");
    db_dialect::contains_ci_sql(db, "user_id", "?", sql);
    sql.append(" OR ");
    db_dialect::contains_ci_sql(db, "nickname", "?", sql);
    sql.append(" OR ");
    db_dialect::contains_ci_sql(db, "login_account", "?", sql);
    sql.append(") ORDER BY CASE WHEN lower(login_account)=lower(?) OR user_id=? THEN 1 ELSE 0 END DESC,nickname,user_id LIMIT 50");
    let st, e = kboot_orm::db_prepare(db, sql[..]);
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, query);
    let _ = kboot_orm::sqlite_bind_text(st, 3, query);
    let _ = kboot_orm::sqlite_bind_text(st, 4, query);
    let _ = kboot_orm::sqlite_bind_text(st, 5, query);
    let _ = kboot_orm::sqlite_bind_text(st, 6, query);
    return emit_directory_rows(st, out);
}

fn list_my_groups_json(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                       kw: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    out.append("{\"items\":[");
    var sql_g: u8[>..] = [];
    sql_g.append("SELECT g.group_id, g.group_name, g.group_portrait, (SELECT COUNT(1) FROM group_members m2 WHERE m2.app_key = g.app_key AND m2.group_id = g.group_id), m.role, ");
    sql_g.append(db_dialect::group_faces_json_subquery(db));
    sql_g.append(" FROM groups g JOIN group_members m ON m.app_key=g.app_key AND m.group_id=g.group_id WHERE m.app_key=? AND m.member_id=?");
    if kw.len > 0 {
        sql_g.append(" AND (");
        db_dialect::contains_ci_sql(db, "g.group_name", "?", sql_g);
        sql_g.append(" OR ");
        db_dialect::contains_ci_sql(db, "g.group_id", "?", sql_g);
        sql_g.push(')');
    }
    sql_g.append(" LIMIT 200");
    let st, e = kboot_orm::db_prepare(db, sql_g[..]);
    var completed = false;
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
        if kw.len > 0 {
            let _ = kboot_orm::sqlite_bind_text(st, 3, kw);
            let _ = kboot_orm::sqlite_bind_text(st, 4, kw);
        }
        var gid: u8[>..] = []; var gn: u8[>..] = []; var gp: u8[>..] = [];
        var rc = kboot_orm::sqlite_step(st);
        while rc == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col_str(st, 0, gid); col_str(st, 1, gn); col_str(st, 2, gp);
            out.push('{');
            json_codec::jb_str(out, "group_id", gid[..], false);
            json_codec::jb_str(out, "group_name", gn[..], true);
            json_codec::jb_str(out, "group_portrait", gp[..], true);
            json_codec::jb_i64(out, "member_count", kboot_orm::sqlite_col_int(st, 3), true);
            json_codec::jb_i64(out, "my_role", kboot_orm::sqlite_col_int(st, 4), true);
            var faces: u8[>..] = [];
            col_str(st, 5, faces);
            if faces.len > 0 { out.append(",\"faces\":"); out.append(faces[..]); }
            out.push('}');
            rc = kboot_orm::sqlite_step(st);
        }
        completed = rc == kboot_orm::SQLITE_DONE;
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"offset\":\"\"}");
    return completed;
}

fn applications_json(db: const kboot_orm::Db&, appkey: const u8[:], out: u8[>..]&) -> bool {
    out.clear(); out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT app_id, app_name, app_icon, app_url, app_order FROM applications WHERE app_key = ? ORDER BY app_order ASC, id ASC");
    var completed = false;
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, appkey);
        var aid: u8[>..] = []; var an: u8[>..] = []; var ai: u8[>..] = []; var au: u8[>..] = [];
        var rc = kboot_orm::sqlite_step(st);
        while rc == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col_str(st, 0, aid); col_str(st, 1, an); col_str(st, 2, ai); col_str(st, 3, au);
            out.push('{');
            json_codec::jb_str(out, "app_id", aid[..], false);
            json_codec::jb_str(out, "app_name", an[..], true);
            json_codec::jb_str(out, "app_icon", ai[..], true);
            json_codec::jb_str(out, "app_url", au[..], true);
            json_codec::jb_i64(out, "app_order", kboot_orm::sqlite_col_int(st, 4), true);
            out.push('}');
            rc = kboot_orm::sqlite_step(st);
        }
        completed = rc == kboot_orm::SQLITE_DONE;
        kboot_orm::sqlite_finalize(st);
    }
    out.append("]}");
    return completed;
}

fn list_group_members_json(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:],
                           tkw: const u8[:], now: i64, out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    var sql_m: u8[>..] = [];
    sql_m.append("SELECT m.member_id,m.role,COALESCE(u.nickname,m.member_id),u.user_portrait,COALESCE(u.login_account,''),m.is_mute,m.mute_until,m.is_allow,COALESCE(m.display_name,'') FROM group_members m LEFT JOIN users u ON u.app_key=m.app_key AND u.user_id=m.member_id WHERE m.app_key=? AND m.group_id=?");
    if tkw.len > 0 {
        sql_m.append(" AND (");
        db_dialect::contains_ci_sql(db, "COALESCE(m.display_name,'')", "?", sql_m);
        sql_m.append(" OR ");
        db_dialect::contains_ci_sql(db, "COALESCE(u.nickname,'')", "?", sql_m);
        sql_m.append(" OR ");
        db_dialect::contains_ci_sql(db, "m.member_id", "?", sql_m);
        sql_m.push(')');
    }
    sql_m.append(" ORDER BY m.role DESC,m.created_time,m.member_id LIMIT 500");
    let st, e = kboot_orm::db_prepare(db, sql_m[..]);
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st, 2, group_id);
        if tkw.len > 0 {
            let _ = kboot_orm::sqlite_bind_text(st, 3, tkw);
            let _ = kboot_orm::sqlite_bind_text(st, 4, tkw);
            let _ = kboot_orm::sqlite_bind_text(st, 5, tkw);
        }
        var mid: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            col_str(st, 0, mid);
            if !first { out.push(','); }
            first = false;
            var nickname: u8[>..] = [];
            var avatar: u8[>..] = [];
            var account: u8[>..] = [];
            var dname: u8[>..] = [];
            col_str(st, 2, nickname);
            col_str(st, 3, avatar);
            col_str(st, 4, account);
            col_str(st, 8, dname);
            let mu = kboot_orm::sqlite_col_int(st, 6);
            let muted = kboot_orm::sqlite_col_int(st, 5) != 0 && (mu == 0 || mu > now);
            out.push('{');
            json_codec::jb_str(out, "user_id", mid[..], false);
            json_codec::jb_str(out, "nickname", nickname[..], true);
            json_codec::jb_str(out, "display_name", dname[..], true);
            json_codec::jb_str(out, "avatar", avatar[..], true);
            json_codec::jb_str(out, "account", account[..], true);
            json_codec::jb_i64(out, "role", kboot_orm::sqlite_col_int(st, 1), true);
            json_codec::jb_i64(out, "is_mute", if muted { 1 } else { 0 }, true);
            json_codec::jb_i64(out, "mute_until", if muted { mu } else { 0 }, true);
            json_codec::jb_i64(out, "is_allow", kboot_orm::sqlite_col_int(st, 7), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"offset\":\"\"}");
}

fn emit_directory_rows(st: u64, out: u8[>..]&) -> bool {
    out.append("{\"items\":[");
    var first = true;
    var rc = kboot_orm::sqlite_step(st);
    while rc == kboot_orm::SQLITE_ROW {
        if !first { out.push(','); }
        first = false;
        out.push('{');
        var tmp: u8[>..] = [];
        col_str(st,0,tmp); json_codec::jb_str(out,"user_id",tmp[..],false);
        col_str(st,1,tmp); json_codec::jb_str(out,"nickname",tmp[..],true);
        col_str(st,2,tmp); json_codec::jb_str(out,"avatar",tmp[..],true);
        col_str(st,3,tmp); json_codec::jb_str(out,"display_name",tmp[..],true);
        col_str(st,5,tmp); json_codec::jb_str(out,"account",tmp[..],true);
        col_str(st,6,tmp); json_codec::jb_str(out,"greeting",tmp[..],true);
        json_codec::jb_bool(out,"outgoing",kboot_orm::sqlite_col_int(st,4)!=0,true);
        out.push('}');
        rc = kboot_orm::sqlite_step(st);
    }
    out.append("],\"offset\":\"\"}");
    return rc == kboot_orm::SQLITE_DONE;
}
