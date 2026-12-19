// Shared pure-K SQLite3 storage & IM domain services (Apps, Users, Groups, Friends, Conversations, Messages).

namespace store;

import std;
import json;
import kboot_ddd;
import kboot_orm;
import .crypto_im;
import .json_util;
import .pb;

root struct AppInfo {
    id:             i64 = 0,
    app_key:        u8[>..] = [],
    app_name:       u8[>..] = [],
    app_secret:     u8[>..] = [],
    app_secure_key: u8[>..] = [],
    app_type:       i32 = 0,
    app_status:     i32 = 0,
    alias:          u8[>..] = [],
    ws_url:         u8[>..] = [],
    api_url:        u8[>..] = [],
    app_url:        u8[>..] = [],
    max_user_count: i64 = 100000,
    created_time:   i64 = 0,
    updated_time:   i64 = 0,
}

root struct UserRecord {
    user_id:       u8[>..] = [],
    nickname:      u8[>..] = [],
    user_portrait: u8[>..] = [],
    user_type:     i32 = 0,
    phone:         u8[>..] = [],
    email:         u8[>..] = [],
    login_account: u8[>..] = [],
    login_pass:    u8[>..] = [],
    status:        i32 = 0,
    ext_fields:    u8[>..] = [],
    settings:      u8[>..] = [],
    created_time:  i64 = 0,
    updated_time:  i64 = 0,
}

root struct GroupRecord {
    group_id:       u8[>..] = [],
    group_name:     u8[>..] = [],
    group_portrait: u8[>..] = [],
    owner_id:       u8[>..] = [],
    is_mute:        i32 = 0,
    announcement:   u8[>..] = [],
    member_count:   i32 = 0,
    created_time:   i64 = 0,
    updated_time:   i64 = 0,
}

root struct SentMsgResult {
    ok:           bool = false,
    msg_id:       u8[>..] = [],
    msg_seq:      i64 = 0,
    msg_time:     i64 = 0,
    member_count: i32 = 0,
    conver_id:    u8[>..] = [],
}

fn col_str(stmt: u64, col: i32, out: u8[>..]&) {
    out.clear();
    let _ = kboot_orm::sqlite_col_text(stmt, col, out);
}

fn make_conver_id(user_a: const u8[:], user_b: const u8[:], channel_type: i32, out: u8[>..]&) {
    out.clear();
    if channel_type == 2 {
        out.append(user_b);
        return;
    }
    // Canonical sorted pair for private / system conversations
    if cmp_bytes(user_a, user_b) <= 0 {
        format(out, user_a, ":", user_b);
    } else {
        format(out, user_b, ":", user_a);
    }
}

fn cmp_bytes(a: const u8[:], b: const u8[:]) -> i32 {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in n {
        if a[i] < b[i] { return -1; }
        if a[i] > b[i] { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    return 0;
}

// ---- App operations ----

fn find_app_by_key(db: const kboot_orm::Db&, app_key: const u8[:], out: AppInfo&) -> bool {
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
    return true;
}

fn find_app_by_alias(db: const kboot_orm::Db&, alias: const u8[:], out: AppInfo&) -> bool {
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
              req_secret: const u8[:], app_type: i32, out: AppInfo&) -> i32 {
    var app_key: u8[>..] = [];
    if req_key.len > 0 { app_key.append(req_key); }
    else { crypto_im::rand_alnum(16, app_key); }

    if find_app_by_key(db, app_key[..], out) {
        return 17005; // AdminErrorCode_AppHasExisted
    }

    var secret: u8[>..] = [];
    if req_secret.len == 16 { secret.append(req_secret); }
    else { crypto_im::rand_alnum(16, secret); }

    var skey: u8[>..] = [];
    crypto_im::rand_alnum(16, skey);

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
        "INSERT INTO apps(app_key, app_name, app_secret, app_secure_key, app_type, app_status, alias, ws_url, api_url, app_url, max_user_count, created_time, updated_time) VALUES(?, ?, ?, ?, ?, 0, ?, '127.0.0.1:9003', 'http://127.0.0.1:9001', 'http://127.0.0.1:9003', 100000, ?, ?)");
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

fn find_user(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: UserRecord&) -> bool {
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

fn is_user_banned(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:]) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT end_time FROM ban_users WHERE app_key = ? AND user_id = ? LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    let end_t = kboot_orm::sqlite_col_int(st, 0);
    return end_t == 0 || end_t > kboot_ddd::now_ms();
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

fn encode_user_pb_by_id(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) {
    var u = UserRecord { .. };
    if find_user(db, app_key, user_id, u) {
        pb::encode_user_info_pb(u.user_id[..], u.nickname[..], u.user_portrait[..], u.updated_time, u.user_type, out);
    } else {
        pb::encode_user_info_pb(user_id, user_id, "", 0, 0, out);
    }
}

fn format_user_obj_json(u: const UserRecord&, out: u8[>..]&) {
    out.push('{');
    json_util::jb_str(out, "user_id", u.user_id[..], false);
    json_util::jb_str(out, "nickname", u.nickname[..], true);
    json_util::jb_str(out, "avatar", u.user_portrait[..], true);
    json_util::jb_str(out, "user_portrait", u.user_portrait[..], true);
    json_util::jb_str(out, "pinyin", u.nickname[..], true);
    json_util::jb_i64(out, "user_type", u.user_type, true);
    json_util::jb_str(out, "phone", u.phone[..], true);
    json_util::jb_str(out, "email", u.email[..], true);
    json_util::jb_str(out, "account", u.login_account[..], true);
    json_util::jb_i64(out, "status", u.status, true);
    json_util::jb_i64(out, "created_time", u.created_time, true);
    json_util::jb_i64(out, "updated_time", u.updated_time, true);
    out.push('}');
}

// ---- Group operations ----

fn find_group(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:], out: GroupRecord&) -> bool {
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

fn del_group_member(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:], member_id: const u8[:]) {
    let st, err = kboot_orm::db_prepare(db, "DELETE FROM group_members WHERE app_key = ? AND group_id = ? AND member_id = ?");
    if !err.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, group_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, member_id);
    let _ = kboot_orm::sqlite_step(st);
}

fn dissolve_group(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:]) {
    let st1, e1 = kboot_orm::db_prepare(db, "DELETE FROM group_members WHERE app_key = ? AND group_id = ?");
    if e1.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st1, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st1, 2, group_id);
        let _ = kboot_orm::sqlite_step(st1);
        kboot_orm::sqlite_finalize(st1);
    }
    let st2, e2 = kboot_orm::db_prepare(db, "DELETE FROM groups WHERE app_key = ? AND group_id = ?");
    if e2.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st2, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st2, 2, group_id);
        let _ = kboot_orm::sqlite_step(st2);
        kboot_orm::sqlite_finalize(st2);
    }
}

fn encode_group_pb_by_id(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:], out: u8[>..]&) {
    var g = GroupRecord { .. };
    if find_group(db, app_key, group_id, g) {
        pb::encode_group_info_pb(g.group_id[..], g.group_name[..], g.group_portrait[..], g.is_mute, g.updated_time, g.member_count, out);
    } else {
        pb::encode_group_info_pb(group_id, group_id, "", 0, 0, 0, out);
    }
}

// ---- Conversation & Message operations ----

fn upsert_conversation(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                       target_id: const u8[:], channel_type: i32, sub_channel: const u8[:],
                       msg_id: const u8[:], msg_seq: i64, sort_time: i64, inc_unread: bool) {
    let inc: i64 = if inc_unread { 1 } else { 0 };
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO conversations(app_key, user_id, target_id, channel_type, sub_channel, sort_time, latest_msg_id, latest_msg_seq, latest_unread_index, unread_count, is_delete, updated_time) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?) ON CONFLICT(app_key, user_id, target_id, channel_type, sub_channel) DO UPDATE SET sort_time = excluded.sort_time, latest_msg_id = CASE WHEN excluded.latest_msg_id != '' THEN excluded.latest_msg_id ELSE conversations.latest_msg_id END, latest_msg_seq = CASE WHEN excluded.latest_msg_seq > conversations.latest_msg_seq THEN excluded.latest_msg_seq ELSE conversations.latest_msg_seq END, latest_unread_index = CASE WHEN excluded.latest_unread_index > conversations.latest_unread_index THEN excluded.latest_unread_index ELSE conversations.latest_unread_index END, unread_count = conversations.unread_count + excluded.unread_count, is_delete = 0, updated_time = excluded.updated_time");
    if !err.is_ok() { return; }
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
    let _ = kboot_orm::sqlite_step(st);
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

// Check sensitive words (type 1 = block, type 2 = replace with ***)
fn check_sensitive_word(db: const kboot_orm::Db&, app_key: const u8[:], content: const u8[:]) -> bool {
    let st, err = kboot_orm::db_prepare(db, "SELECT word, word_type FROM sensitive_words WHERE app_key = ? AND word_type = 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    var w: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        col_str(st, 0, w);
        if w.len > 0 && find(content, w[..]) >= 0 {
            return true;
        }
    }
    return false;
}

// Persist a private / group / system message and update sender & recipient conversation rows.
// `recipients_out` receives newline-delimited recipient user IDs to notify over WebSocket.
fn send_message(db: const kboot_orm::Db&, app_key: const u8[:], sender_id: const u8[:],
                target_id: const u8[:], channel_type: i32, msg_type: const u8[:],
                msg_content: const u8[:], flags: i32, client_uid: const u8[:],
                req_msg_id: const u8[:], sub_channel: const u8[:],
                recipients_out: u8[>..]&, res: SentMsgResult&) -> bool {
    res.ok = false;
    let now = kboot_ddd::now_ms();
    make_conver_id(sender_id, target_id, channel_type, res.conver_id);
    let seq = next_conver_seq(db, app_key, res.conver_id[..], channel_type);

    res.msg_id.clear();
    if req_msg_id.len > 0 && req_msg_id.len <= 32 {
        res.msg_id.append(req_msg_id);
    } else {
        crypto_im::generate_msg_id(now, channel_type, res.msg_id);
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
        "INSERT INTO messages(app_key, conver_id, channel_type, sub_channel, msg_id, msg_seq, sender_id, target_id, msg_type, msg_content, msg_time, flags, client_uid, member_count) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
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
    let rc = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
    if rc != kboot_orm::SQLITE_DONE { return false; }

    // Update sender conversation (no unread increment)
    if channel_type == 1 || channel_type == 2 {
        upsert_conversation(db, app_key, sender_id, target_id, channel_type, sub_channel, res.msg_id[..], seq, now, false);
    }

    // Update recipient conversation(s) (unread += 1)
    if channel_type == 1 || channel_type == 4 {
        if target_id != sender_id {
            upsert_conversation(db, app_key, target_id, sender_id, channel_type, sub_channel, res.msg_id[..], seq, now, true);
        }
    } else if channel_type == 2 {
        var pos: i64 = 0;
        while pos < recipients_out.len {
            let nl = find(recipients_out[pos..], "\n");
            let end = if nl < 0 { recipients_out.len } else { pos + nl };
            let ruid = recipients_out[pos..end];
            if ruid.len > 0 {
                upsert_conversation(db, app_key, ruid, target_id, 2, sub_channel, res.msg_id[..], seq, now, true);
            }
            if nl < 0 { break; }
            pos = end + 1;
        }
    }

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
    encode_user_pb_by_id(db, app_key, sender_id, sender_pb);
    var target_user_pb: u8[>..] = [];
    var grp_pb: u8[>..] = [];
    if channel_type == 2 {
        encode_group_pb_by_id(db, app_key, target_id, grp_pb);
    } else {
        encode_user_pb_by_id(db, app_key, view_target, target_user_pb);
    }
    pb::encode_down_msg_pb(view_target, channel_type, msg_type, sender_id, msg_id, msg_seq,
        msg_content, msg_time, flags, is_send, client_uid, is_read, member_count, read_count,
        msg_seq, sender_pb[..], target_user_pb[..], grp_pb[..], out);
}

fn load_latest_msg_down_pb(db: const kboot_orm::Db&, app_key: const u8[:], viewer_id: const u8[:],
                           msg_id: const u8[:], out: u8[>..]&) -> bool {
    if msg_id.len == 0 { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "SELECT sender_id, target_id, channel_type, msg_type, msg_id, msg_seq, msg_content, msg_time, flags, client_uid, is_read, member_count, read_count FROM messages WHERE app_key = ? AND msg_id = ? AND is_delete = 0 LIMIT 1");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    var sid: u8[>..] = []; col_str(st, 0, sid);
    var tid: u8[>..] = []; col_str(st, 1, tid);
    let ctype = kboot_orm::sqlite_col_int(st, 2) as! i32;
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
    encode_msg_row_down_pb(db, app_key, viewer_id, sid[..], tid[..], ctype, mtype[..], mid[..],
        mseq, mcontent[..], mtime, flags, cuid[..], is_read, mcnt, rcnt, out);
    return true;
}

fn recall_message(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:]) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE messages SET is_recall = 1, msg_type = 'jg:recallinfo', msg_content = '{\"recall\":true}' WHERE app_key = ? AND msg_id = ?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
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
