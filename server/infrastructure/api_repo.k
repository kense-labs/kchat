// Remaining server API, admin and connect persistence extracted from gateways.

namespace api_repo;

import std;
import json;
import kboot_orm;
import server.domain.json_codec;
import server.domain.types;
import server.infrastructure.chat_repo;

fn col(st: u64, idx: i32, out: u8[>..]&) {
    chat_repo::col_str(st, idx, out);
}

fn exec_text3(db: const kboot_orm::Db&, sql: const u8[:], a: const u8[:], b: const u8[:], c: const u8[:]) -> bool {
    let st, e = kboot_orm::db_prepare(db, sql);
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, a);
    let _ = kboot_orm::sqlite_bind_text(st, 2, b);
    let _ = kboot_orm::sqlite_bind_text(st, 3, c);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn contact_circle_nl(db: const kboot_orm::Db&, app: const u8[:], me: const u8[:], out: u8[>..]&) {
    out.clear();
    let peers, peer_err = kboot_orm::db_prepare(db,
        "SELECT friend_id FROM friends WHERE app_key=? AND user_id=? UNION SELECT gm2.member_id FROM group_members gm1 JOIN group_members gm2 ON gm2.app_key=gm1.app_key AND gm2.group_id=gm1.group_id WHERE gm1.app_key=? AND gm1.member_id=? AND gm2.member_id<>?");
    if !peer_err.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(peers);
    let _ = kboot_orm::sqlite_bind_text(peers, 1, app);
    let _ = kboot_orm::sqlite_bind_text(peers, 2, me);
    let _ = kboot_orm::sqlite_bind_text(peers, 3, app);
    let _ = kboot_orm::sqlite_bind_text(peers, 4, me);
    let _ = kboot_orm::sqlite_bind_text(peers, 5, me);
    var peer: u8[>..] = [];
    var first = true;
    while kboot_orm::sqlite_step(peers) == kboot_orm::SQLITE_ROW {
        col(peers, 0, peer);
        if peer.len == 0 { continue; }
        if !first { out.push('\n'); }
        first = false;
        out.append(peer[..]);
    }
}

fn load_merge_preview(db: const kboot_orm::Db&, app: const u8[:], msg_id: const u8[:],
                      sender_name: u8[>..]&, msg_type: u8[>..]&, msg_content: u8[>..]&) -> bool {
    sender_name.clear();
    msg_type.clear();
    msg_content.clear();
    let stq, eq = kboot_orm::db_prepare(db,
        "SELECT m.sender_id, COALESCE(u.nickname, m.sender_id), m.msg_type, m.msg_content FROM messages m LEFT JOIN users u ON u.app_key=m.app_key AND u.user_id=m.sender_id WHERE m.app_key=? AND m.msg_id=? LIMIT 1");
    if !eq.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(stq);
    let _ = kboot_orm::sqlite_bind_text(stq, 1, app);
    let _ = kboot_orm::sqlite_bind_text(stq, 2, msg_id);
    if kboot_orm::sqlite_step(stq) != kboot_orm::SQLITE_ROW { return false; }
    col(stq, 1, sender_name);
    col(stq, 2, msg_type);
    col(stq, 3, msg_content);
    return true;
}

fn insert_merged_msg(db: const kboot_orm::Db&, app: const u8[:], parent_id: const u8[:], msg_id: const u8[:]) {
    let sti, ei = kboot_orm::db_prepare(db,
        "INSERT INTO merged_msgs(app_key, parent_msg_id, msg_id, msg_time, sender_id, target_id, channel_type, msg_type, msg_content) SELECT app_key, ?, msg_id, msg_time, sender_id, target_id, channel_type, msg_type, msg_content FROM messages WHERE app_key=? AND msg_id=? LIMIT 1");
    if !ei.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(sti, 1, parent_id);
    let _ = kboot_orm::sqlite_bind_text(sti, 2, app);
    let _ = kboot_orm::sqlite_bind_text(sti, 3, msg_id);
    let _ = kboot_orm::sqlite_step(sti);
    kboot_orm::sqlite_finalize(sti);
}

fn set_group_announcement(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:],
                          actor: const u8[:], content: const u8[:], now: i64) -> i32 {
    let st, e = kboot_orm::db_prepare(db, "UPDATE groups SET announcement = ?, updated_time = ? WHERE app_key = ? AND group_id = ? AND EXISTS (SELECT 1 FROM group_members m WHERE m.app_key=groups.app_key AND m.group_id=groups.group_id AND m.member_id=? AND m.role>=1) RETURNING group_id");
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, content);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, gid);
    let _ = kboot_orm::sqlite_bind_text(st, 5, actor);
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE {
        return 1;
    }
    return 0;
}

fn set_group_mute_by_admin(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:],
                           actor: const u8[:], is_mute: i64, now: i64) -> i32 {
    let st, e = kboot_orm::db_prepare(db, "UPDATE groups SET is_mute=?,updated_time=? WHERE app_key=? AND group_id=? AND EXISTS (SELECT 1 FROM group_members m WHERE m.app_key=groups.app_key AND m.group_id=groups.group_id AND m.member_id=? AND m.role>=1) RETURNING group_id");
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_int(st, 1, is_mute);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, gid);
    let _ = kboot_orm::sqlite_bind_text(st, 5, actor);
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE {
        return 1;
    }
    return 0;
}

fn set_member_role(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:],
                   member_id: const u8[:], role: i64, now: i64) -> i32 {
    let st, e = kboot_orm::db_prepare(db, "UPDATE group_members SET role = ?, updated_time = ? WHERE app_key = ? AND group_id = ? AND member_id = ? AND role < 2 RETURNING member_id");
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_int(st, 1, role);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, gid);
    let _ = kboot_orm::sqlite_bind_text(st, 5, member_id);
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE {
        return 1;
    }
    return 0;
}

fn save_conver_conf(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:],
                    target_id: const u8[:], channel_type: i64, conf_json: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db, "INSERT INTO conver_confs(app_key, user_id, target_id, channel_type, conf_json, updated_time) VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, user_id, target_id, channel_type) DO UPDATE SET conf_json = excluded.conf_json, updated_time = excluded.updated_time");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, channel_type);
    let _ = kboot_orm::sqlite_bind_text(st, 5, conf_json);
    let _ = kboot_orm::sqlite_bind_int(st, 6, now);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn load_conver_conf(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:],
                    target_id: const u8[:], channel_type: i64, has_channel: bool, out: u8[>..]&) -> bool {
    out.clear();
    let sql_cc = if has_channel {
        "SELECT conf_json FROM conver_confs WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ? LIMIT 1"
    } else {
        "SELECT conf_json FROM conver_confs WHERE app_key = ? AND user_id = ? AND target_id = ? LIMIT 1"
    };
    let st, e = kboot_orm::db_prepare(db, sql_cc);
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, target_id);
    if has_channel { let _ = kboot_orm::sqlite_bind_int(st, 4, channel_type); }
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    col(st, 0, out);
    return true;
}

fn add_feedback(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:],
                content: const u8[:], now: i64) -> bool {
    let st, e = kboot_orm::db_prepare(db, "INSERT INTO feedbacks(app_key, user_id, content, created_time) VALUES(?, ?, ?, ?)");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, content);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let rc = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
    return rc == kboot_orm::SQLITE_DONE;
}

fn find_account_login(db: const kboot_orm::Db&, account: const u8[:], password_hash: const u8[:],
                      state_out: i64&, role_out: i64&) -> bool {
    state_out = -1;
    role_out = 1;
    let st, e = kboot_orm::db_prepare(db, "SELECT state, role_type FROM accounts WHERE account = ? AND password = ? LIMIT 1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, account);
    let _ = kboot_orm::sqlite_bind_text(st, 2, password_hash);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    state_out = kboot_orm::sqlite_col_int(st, 0);
    role_out = kboot_orm::sqlite_col_int(st, 1);
    return true;
}

fn account_role(db: const kboot_orm::Db&, account: const u8[:], role_out: i64&) -> bool {
    let st, e = kboot_orm::db_prepare(db, "SELECT role_type FROM accounts WHERE account = ? LIMIT 1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, account);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    role_out = kboot_orm::sqlite_col_int(st, 0);
    return true;
}

fn add_account(db: const kboot_orm::Db&, account: const u8[:], password_hash: const u8[:],
               role_type: i64, parent: const u8[:], now: i64) -> i32 {
    let st, e = kboot_orm::db_prepare(db, "INSERT INTO accounts(account, password, state, role_type, parent_account, created_time, updated_time) VALUES(?, ?, 0, ?, ?, ?, ?)");
    if !e.is_ok() { return -1; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, account);
    let _ = kboot_orm::sqlite_bind_text(st, 2, password_hash);
    let _ = kboot_orm::sqlite_bind_int(st, 3, role_type);
    let _ = kboot_orm::sqlite_bind_text(st, 4, parent);
    let _ = kboot_orm::sqlite_bind_int(st, 5, now);
    let _ = kboot_orm::sqlite_bind_int(st, 6, now);
    let inserted = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
    return if inserted == kboot_orm::SQLITE_DONE { 1 } else { 0 };
}

fn change_account_password(db: const kboot_orm::Db&, account: const u8[:], old_hash: const u8[:],
                           new_hash: const u8[:], now: i64) -> i32 {
    let st, e = kboot_orm::db_prepare(db, "UPDATE accounts SET password = ?, updated_time = ? WHERE account = ? AND password = ? RETURNING id");
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st, 1, new_hash) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 2, now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 3, account) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 4, old_hash) != kboot_orm::SQLITE_OK {
        return 0;
    }
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return 0; }
    var rc = kboot_orm::sqlite_step(st);
    while rc == kboot_orm::SQLITE_ROW { rc = kboot_orm::sqlite_step(st); }
    return if rc == kboot_orm::SQLITE_DONE { 1 } else { 0 };
}

fn set_app_field(db: const kboot_orm::Db&, app_key: const u8[:], field: const u8[:],
                 value: const u8[:], now: i64) -> i32 {
    let sql = if field == "alias" { "UPDATE apps SET alias = ?, updated_time = ? WHERE app_key = ? RETURNING app_key" }
              else if field == "ws_url" { "UPDATE apps SET ws_url = ?, updated_time = ? WHERE app_key = ? RETURNING app_key" }
              else if field == "app_url" { "UPDATE apps SET app_url = ?, updated_time = ? WHERE app_key = ? RETURNING app_key" }
              else if field == "api_url" { "UPDATE apps SET api_url = ?, updated_time = ? WHERE app_key = ? RETURNING app_key" }
              else { "" };
    if sql.len == 0 { return 0; }
    let st, e = kboot_orm::db_prepare(db, sql);
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    if app_key.len == 0 || kboot_orm::sqlite_bind_text(st, 1, value) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 2, now) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 3, app_key) != kboot_orm::SQLITE_OK {
        return 0;
    }
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return 0; }
    var rc = kboot_orm::sqlite_step(st);
    while rc == kboot_orm::SQLITE_ROW { rc = kboot_orm::sqlite_step(st); }
    return if rc == kboot_orm::SQLITE_DONE { 1 } else { 0 };
}

fn save_mini_app(db: const kboot_orm::Db&, app_key: const u8[:], app_id: const u8[:],
                 name: const u8[:], icon: const u8[:], url: const u8[:], order: i64,
                 now: i64, adding: bool) -> i32 {
    let sql = if adding {
        "INSERT INTO applications(app_name,app_icon,app_url,app_order,app_key,app_id,created_time) VALUES(?,?,?,?,?,?,?) ON CONFLICT(app_key,app_id) DO UPDATE SET app_name=excluded.app_name,app_icon=excluded.app_icon,app_url=excluded.app_url,app_order=excluded.app_order RETURNING id"
    } else { "UPDATE applications SET app_name=?,app_icon=?,app_url=?,app_order=? WHERE app_key=? AND app_id=? RETURNING id" };
    let st, e = kboot_orm::db_prepare(db, sql);
    if !e.is_ok() { return -1; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st, 1, name) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 2, icon) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 3, url) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, 4, order) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 5, app_key) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st, 6, app_id) != kboot_orm::SQLITE_OK ||
       (adding && kboot_orm::sqlite_bind_int(st, 7, now) != kboot_orm::SQLITE_OK) {
        return 0;
    }
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return 0; }
    var rc = kboot_orm::sqlite_step(st);
    while rc == kboot_orm::SQLITE_ROW { rc = kboot_orm::sqlite_step(st); }
    return if rc == kboot_orm::SQLITE_DONE { 1 } else { 0 };
}

fn set_user_settings_raw(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:],
                         settings: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db, "UPDATE users SET settings = ?, updated_time = ? WHERE app_key = ? AND user_id = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, settings);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, user_id);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn ban_user(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO ban_users(app_key, user_id, end_time, scope_key, created_time) VALUES(?, ?, 0, 'default', ?) ON CONFLICT(app_key, user_id, scope_key) DO UPDATE SET end_time = excluded.end_time");
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
        let _ = kboot_orm::sqlite_bind_int(st, 3, now);
        let _ = kboot_orm::sqlite_step(st);
        kboot_orm::sqlite_finalize(st);
    }
    let st2, e2 = kboot_orm::db_prepare(db, "UPDATE users SET status = 1 WHERE app_key = ? AND user_id = ?");
    if e2.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st2, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st2, 2, user_id);
        let _ = kboot_orm::sqlite_step(st2);
        kboot_orm::sqlite_finalize(st2);
    }
}

fn unban_user(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db, "DELETE FROM ban_users WHERE app_key = ? AND user_id = ?");
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
        let _ = kboot_orm::sqlite_step(st);
        kboot_orm::sqlite_finalize(st);
    }
    let st2, e2 = kboot_orm::db_prepare(db, "UPDATE users SET status = 0 WHERE app_key = ? AND user_id = ?");
    if e2.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st2, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st2, 2, user_id);
        let _ = kboot_orm::sqlite_step(st2);
        kboot_orm::sqlite_finalize(st2);
    }
}

fn add_block(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], block_id: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db, "INSERT INTO block_users(app_key, user_id, block_user_id, created_time) VALUES(?, ?, ?, ?) ON CONFLICT DO NOTHING");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, block_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn del_block(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], block_id: const u8[:]) {
    let _ = exec_text3(db, "DELETE FROM block_users WHERE app_key = ? AND user_id = ? AND block_user_id = ?", app, user_id, block_id);
}

fn clean_history(db: const kboot_orm::Db&, app: const u8[:], conver_id: const u8[:], channel_type: i32) {
    let st, e = kboot_orm::db_prepare(db, "UPDATE messages SET is_delete = 1 WHERE app_key = ? AND conver_id = ? AND channel_type = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, conver_id);
    let _ = kboot_orm::sqlite_bind_int(st, 3, channel_type);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn set_group_mute(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], is_mute: i64, now: i64) {
    let st, e = kboot_orm::db_prepare(db, "UPDATE groups SET is_mute = ?, updated_time = ? WHERE app_key = ? AND group_id = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_int(st, 1, is_mute);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, gid);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn add_friend(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], friend_id: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db, "INSERT INTO friends(app_key, user_id, friend_id, created_time, updated_time) VALUES(?, ?, ?, ?, ?) ON CONFLICT DO NOTHING");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, friend_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let _ = kboot_orm::sqlite_bind_int(st, 5, now);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn del_friend(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], friend_id: const u8[:]) {
    let _ = exec_text3(db, "DELETE FROM friends WHERE app_key = ? AND user_id = ? AND friend_id = ?", app, user_id, friend_id);
}

fn set_friend_display_name(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:],
                           friend_id: const u8[:], display_name: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db, "UPDATE friends SET display_name = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND friend_id = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, display_name);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 5, friend_id);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn add_sensitive_word(db: const kboot_orm::Db&, app: const u8[:], word: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db, "INSERT INTO sensitive_words(app_key, word, word_type, created_time) VALUES(?, ?, 1, ?) ON CONFLICT(app_key, word) DO UPDATE SET word_type = 1, created_time = excluded.created_time");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, word);
    let _ = kboot_orm::sqlite_bind_int(st, 3, now);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn del_sensitive_word(db: const kboot_orm::Db&, app: const u8[:], word: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db, "DELETE FROM sensitive_words WHERE app_key = ? AND word = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, word);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn add_global_mute(db: const kboot_orm::Db&, app: const u8[:], scope: const u8[:], user_id: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db, "INSERT INTO global_mute_members(app_key, scope, user_id, created_time) VALUES(?, ?, ?, ?) ON CONFLICT DO NOTHING");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, scope);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn del_global_mute(db: const kboot_orm::Db&, app: const u8[:], scope: const u8[:], user_id: const u8[:]) {
    let _ = exec_text3(db, "DELETE FROM global_mute_members WHERE app_key = ? AND scope = ? AND user_id = ?", app, scope, user_id);
}

fn set_member_flag(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], member_id: const u8[:],
                   mute: bool, val: i64, now: i64) {
    let sql = if mute {
        "UPDATE group_members SET is_mute = ?, updated_time = ? WHERE app_key = ? AND group_id = ? AND member_id = ?"
    } else {
        "UPDATE group_members SET is_allow = ?, updated_time = ? WHERE app_key = ? AND group_id = ? AND member_id = ?"
    };
    let st, e = kboot_orm::db_prepare(db, sql);
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_int(st, 1, val);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, gid);
    let _ = kboot_orm::sqlite_bind_text(st, 5, member_id);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn set_conver_top(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:],
                  target_id: const u8[:], channel_type: i32, is_top: i64, now: i64) {
    let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET is_top = ?, top_updated_time = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_int(st, 1, is_top);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_int(st, 3, now);
    let _ = kboot_orm::sqlite_bind_text(st, 4, app);
    let _ = kboot_orm::sqlite_bind_text(st, 5, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 6, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 7, channel_type);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn set_conver_undisturb(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:],
                        target_id: const u8[:], channel_type: i32, undisturb: i64, now: i64) {
    let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET undisturb_type = ?, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_int(st, 1, undisturb);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app);
    let _ = kboot_orm::sqlite_bind_text(st, 4, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 5, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 6, channel_type);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn clear_conver_unread(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:],
                       target_id: const u8[:], channel_type: i32, now: i64) {
    let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET unread_count = 0, unread_tag = 0, latest_read_index = latest_unread_index, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_int(st, 1, now);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 4, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 5, channel_type);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn hide_conver(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:],
               target_id: const u8[:], channel_type: i32, now: i64) {
    let st, e = kboot_orm::db_prepare(db, "UPDATE conversations SET is_delete = 1, unread_count = 0, updated_time = ? WHERE app_key = ? AND user_id = ? AND target_id = ? AND channel_type = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_int(st, 1, now);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 4, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 5, channel_type);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn clear_user_tags(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db, "DELETE FROM user_tags WHERE app_key = ? AND user_id = ?");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn add_user_tag(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], tag: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db, "INSERT INTO user_tags(app_key, user_id, tag, created_time) VALUES(?, ?, ?, ?) ON CONFLICT DO NOTHING");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, tag);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn del_user_tag(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], tag: const u8[:]) {
    let _ = exec_text3(db, "DELETE FROM user_tags WHERE app_key = ? AND user_id = ? AND tag = ?", app, user_id, tag);
}

fn add_bind_device(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], device_id: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db, "INSERT INTO bind_devices(app_key, user_id, device_id, created_time) VALUES(?, ?, ?, ?) ON CONFLICT DO NOTHING");
    if !e.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, device_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

fn del_bind_device(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], device_id: const u8[:]) {
    let _ = exec_text3(db, "DELETE FROM bind_devices WHERE app_key = ? AND user_id = ? AND device_id = ?", app, user_id, device_id);
}

fn bans_json(db: const kboot_orm::Db&, app: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT user_id, end_time, scope_key, created_time FROM ban_users WHERE app_key = ? LIMIT 100");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        var uid: u8[>..] = []; var sk: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, uid); col(st, 2, sk);
            out.push('{');
            json_codec::jb_str(out, "user_id", uid[..], false);
            json_codec::jb_i64(out, "end_time", kboot_orm::sqlite_col_int(st, 1), true);
            json_codec::jb_str(out, "scope_key", sk[..], true);
            json_codec::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 3), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"offset\":\"\"}");
}

fn blocks_json(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], out: u8[>..]&) {
    out.clear();
    out.push('{');
    json_codec::jb_str(out, "user_id", user_id, false);
    out.append(",\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT block_user_id, created_time FROM block_users WHERE app_key = ? AND user_id = ? LIMIT 100");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
        var buid: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, buid);
            out.push('{');
            json_codec::jb_str(out, "block_user_id", buid[..], false);
            json_codec::jb_i64(out, "createed_time", kboot_orm::sqlite_col_int(st, 1), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"offset\":\"\"}");
}

fn history_json(db: const kboot_orm::Db&, app: const u8[:], conver_id: const u8[:], channel_type: i32,
                start_t: i64, lim: i64, positive: bool, out: u8[>..]&) {
    out.clear();
    let sql = if positive {
        "SELECT sender_id, target_id, channel_type, msg_id, msg_time, msg_type, msg_content FROM messages WHERE app_key = ? AND conver_id = ? AND channel_type = ? AND is_delete = 0 AND msg_time > ? ORDER BY msg_time ASC LIMIT ?"
    } else if start_t > 0 {
        "SELECT sender_id, target_id, channel_type, msg_id, msg_time, msg_type, msg_content FROM messages WHERE app_key = ? AND conver_id = ? AND channel_type = ? AND is_delete = 0 AND msg_time < ? ORDER BY msg_time DESC LIMIT ?"
    } else {
        "SELECT sender_id, target_id, channel_type, msg_id, msg_time, msg_type, msg_content FROM messages WHERE app_key = ? AND conver_id = ? AND channel_type = ? AND is_delete = 0 ORDER BY msg_time DESC LIMIT ?"
    };
    out.append("{\"msgs\":[");
    var n: i64 = 0;
    let st, e = kboot_orm::db_prepare(db, sql);
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, conver_id);
        let _ = kboot_orm::sqlite_bind_int(st, 3, channel_type);
        if positive || start_t > 0 {
            let _ = kboot_orm::sqlite_bind_int(st, 4, start_t);
            let _ = kboot_orm::sqlite_bind_int(st, 5, lim);
        } else {
            let _ = kboot_orm::sqlite_bind_int(st, 4, lim);
        }
        var sid: u8[>..] = []; var tid: u8[>..] = []; var mid: u8[>..] = []; var mt: u8[>..] = []; var mc: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if n > 0 { out.push(','); }
            col(st, 0, sid); col(st, 1, tid);
            let ct = kboot_orm::sqlite_col_int(st, 2);
            col(st, 3, mid); let mtime = kboot_orm::sqlite_col_int(st, 4);
            col(st, 5, mt); col(st, 6, mc);
            out.push('{');
            json_codec::jb_str(out, "sender_id", sid[..], false);
            json_codec::jb_str(out, "target_id", tid[..], true);
            json_codec::jb_str(out, "receiver_id", tid[..], true);
            json_codec::jb_i64(out, "channel_type", ct, true);
            json_codec::jb_str(out, "msg_id", mid[..], true);
            json_codec::jb_i64(out, "msg_time", mtime, true);
            json_codec::jb_str(out, "msg_type", mt[..], true);
            json_codec::jb_str(out, "msg_content", mc[..], true);
            out.push('}');
            n += 1;
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"is_finished\":");
    out.append(if n < lim { "true" } else { "false" });
    out.push('}');
}

fn group_members_json(db: const kboot_orm::Db&, app: const u8[:], gid: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT member_id, is_mute, is_allow, display_name, created_time FROM group_members WHERE app_key = ? AND group_id = ? LIMIT 500");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, gid);
        var mid: u8[>..] = []; var dname: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, mid); col(st, 3, dname);
            out.push('{');
            json_codec::jb_str(out, "member_id", mid[..], false);
            json_codec::jb_i64(out, "is_mute", kboot_orm::sqlite_col_int(st, 1), true);
            json_codec::jb_i64(out, "is_allow", kboot_orm::sqlite_col_int(st, 2), true);
            json_codec::jb_str(out, "grp_display_name", dname[..], true);
            json_codec::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 4), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"offset\":\"\"}");
}

fn friends_json(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT friend_id, display_name, order_tag FROM friends WHERE app_key = ? AND user_id = ? LIMIT 500");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
        var fid: u8[>..] = []; var dn: u8[>..] = []; var ot: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, fid); col(st, 1, dn); col(st, 2, ot);
            out.push('{');
            json_codec::jb_str(out, "friend_id", fid[..], false);
            json_codec::jb_str(out, "display_name", dn[..], true);
            json_codec::jb_str(out, "order_tag", ot[..], true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"offset\":\"\"}");
}

fn sensitive_words_json(db: const kboot_orm::Db&, app: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT id, word, word_type FROM sensitive_words WHERE app_key = ? ORDER BY id DESC LIMIT 200");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        var w: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 1, w);
            out.push('{');
            json_codec::jb_i64(out, "id", kboot_orm::sqlite_col_int(st, 0), false);
            json_codec::jb_str(out, "word", w[..], true);
            json_codec::jb_i64(out, "word_type", kboot_orm::sqlite_col_int(st, 2), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"total\":0}");
}

fn convers_json(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT target_id, channel_type, sort_time, unread_count, is_top, undisturb_type FROM conversations WHERE app_key = ? AND user_id = ? AND is_delete = 0 ORDER BY is_top DESC, sort_time DESC LIMIT 100");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
        var tid: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, tid);
            out.push('{');
            json_codec::jb_str(out, "user_id", user_id, false);
            json_codec::jb_str(out, "target_id", tid[..], true);
            json_codec::jb_i64(out, "channel_type", kboot_orm::sqlite_col_int(st, 1), true);
            json_codec::jb_i64(out, "sort_time", kboot_orm::sqlite_col_int(st, 2), true);
            json_codec::jb_i64(out, "unread_count", kboot_orm::sqlite_col_int(st, 3), true);
            json_codec::jb_i64(out, "is_top", kboot_orm::sqlite_col_int(st, 4), true);
            json_codec::jb_i64(out, "undisturb_type", kboot_orm::sqlite_col_int(st, 5), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"is_finished\":true}");
}

fn admin_convers_json(db: const kboot_orm::Db&, app: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT MIN(sender_id), MIN(target_id), channel_type, MAX(msg_time) as t FROM messages WHERE app_key = ? AND is_delete = 0 GROUP BY conver_id, channel_type ORDER BY t DESC LIMIT 50");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        var sid: u8[>..] = [];
        var tid: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, sid);
            col(st, 1, tid);
            let ct = kboot_orm::sqlite_col_int(st, 2);
            let t = kboot_orm::sqlite_col_int(st, 3);
            var su = types::UserRecord { .. };
            if !chat_repo::find_user(db, app, sid[..], su) { su.user_id.append(sid[..]); su.nickname.append(sid[..]); }
            out.push('{');
            json_codec::jb_i64(out, "channel_type", ct, false);
            json_codec::jb_i64(out, "time", t, true);
            out.append(",\"sender\":");
            chat_repo::format_user_obj_json(su, out);
            if ct == 2 {
                var g = types::GroupRecord { .. };
                let _ = chat_repo::find_group(db, app, tid[..], g);
                out.append(",\"group\":{");
                json_codec::jb_str(out, "group_id", tid[..], false);
                json_codec::jb_str(out, "group_name", g.group_name[..], true);
                json_codec::jb_i64(out, "member_count", g.member_count, true);
                out.push('}');
            } else {
                var ru = types::UserRecord { .. };
                if !chat_repo::find_user(db, app, tid[..], ru) { ru.user_id.append(tid[..]); ru.nickname.append(tid[..]); }
                out.append(",\"receiver\":");
                chat_repo::format_user_obj_json(ru, out);
            }
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("]}");
}

fn admin_history_json(db: const kboot_orm::Db&, app: const u8[:], conver_id: const u8[:],
                      channel_type: i32, out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT sender_id, msg_id, msg_time, msg_type, msg_content FROM messages WHERE app_key = ? AND conver_id = ? AND channel_type = ? AND is_delete = 0 ORDER BY msg_time DESC LIMIT 50");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, conver_id);
        let _ = kboot_orm::sqlite_bind_int(st, 3, channel_type);
        var sid: u8[>..] = [];
        var mid: u8[>..] = [];
        var mt: u8[>..] = [];
        var mc: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, sid);
            col(st, 1, mid);
            let mtime = kboot_orm::sqlite_col_int(st, 2);
            col(st, 3, mt);
            col(st, 4, mc);
            var su = types::UserRecord { .. };
            if !chat_repo::find_user(db, app, sid[..], su) { su.user_id.append(sid[..]); su.nickname.append(sid[..]); }
            out.push('{');
            out.append("\"sender\":");
            chat_repo::format_user_obj_json(su, out);
            json_codec::jb_str(out, "msg_id", mid[..], true);
            json_codec::jb_i64(out, "msg_time", mtime, true);
            json_codec::jb_str(out, "msg_type", mt[..], true);
            json_codec::jb_str(out, "msg_content", mc[..], true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("]}");
}

fn global_convers_json(db: const kboot_orm::Db&, app: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT MIN(sender_id), MIN(target_id), channel_type, MAX(msg_time) as t FROM messages WHERE app_key = ? AND is_delete = 0 GROUP BY conver_id, channel_type ORDER BY t DESC LIMIT 50");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        var sid: u8[>..] = []; var tid: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, sid); col(st, 1, tid);
            out.push('{');
            json_codec::jb_str(out, "user_id", sid[..], false);
            json_codec::jb_str(out, "target_id", tid[..], true);
            json_codec::jb_i64(out, "channel_type", kboot_orm::sqlite_col_int(st, 2), true);
            json_codec::jb_i64(out, "time", kboot_orm::sqlite_col_int(st, 3), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"is_finished\":true}");
}

fn global_mute_json(db: const kboot_orm::Db&, app: const u8[:], scope: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT user_id, created_time FROM global_mute_members WHERE app_key = ? AND scope = ? LIMIT 200");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, scope);
        var uid: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, uid);
            out.push('{');
            json_codec::jb_str(out, "user_id", uid[..], false);
            json_codec::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 1), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("],\"offset\":\"\"}");
}

fn user_tags_json(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"user_id\":");
    json::format_string(out, user_id);
    out.append(",\"tags\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT tag FROM user_tags WHERE app_key = ? AND user_id = ?");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
        var t: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, t);
            json::format_string(out, t[..]);
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("]}");
}

fn bind_devices_json(db: const kboot_orm::Db&, app: const u8[:], user_id: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT device_id, created_time FROM bind_devices WHERE app_key = ? AND user_id = ?");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
        var did: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, did);
            out.push('{');
            json_codec::jb_str(out, "device_id", did[..], false);
            json_codec::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 1), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("]}");
}

fn mini_apps_json(db: const kboot_orm::Db&, app: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT app_id, app_name, app_icon, app_url, app_order FROM applications WHERE app_key = ? ORDER BY app_order ASC, id ASC");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        var aid: u8[>..] = []; var an: u8[>..] = []; var ai: u8[>..] = []; var au: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 0, aid); col(st, 1, an); col(st, 2, ai); col(st, 3, au);
            out.push('{');
            json_codec::jb_str(out, "app_id", aid[..], false);
            json_codec::jb_str(out, "app_name", an[..], true);
            json_codec::jb_str(out, "app_icon", ai[..], true);
            json_codec::jb_str(out, "app_url", au[..], true);
            json_codec::jb_i64(out, "app_order", kboot_orm::sqlite_col_int(st, 4), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("]}");
}

fn feedbacks_json(db: const kboot_orm::Db&, app: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT id, user_id, content, created_time FROM feedbacks WHERE app_key = ? ORDER BY created_time DESC LIMIT 100");
    var first = true;
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app);
        var uid: u8[>..] = []; var ct: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            col(st, 1, uid); col(st, 2, ct);
            out.push('{');
            json_codec::jb_i64(out, "id", kboot_orm::sqlite_col_int(st, 0), false);
            json_codec::jb_str(out, "user_id", uid[..], true);
            json_codec::jb_str(out, "content", ct[..], true);
            json_codec::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 3), true);
            out.push('}');
        }
        kboot_orm::sqlite_finalize(st);
    }
    out.append("]}");
}
