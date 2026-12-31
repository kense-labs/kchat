// Keyset-paginated projections used by the management console and CLI.
namespace admin_directory;

import std;
import kboot_orm;
import server.domain.types;
import server.domain.admin_page;
import server.domain.json_codec;
import server.infrastructure.chat_repo;

fn finish(page: const admin_page::Page&, out: u8[>..]&, count: i64 = -1) {
    out.push(']');
    if count >= 0 { json_codec::jb_i64(out, "total", count, true); }
    json_codec::jb_bool(out, "has_more", page.more, true);
    var cursor: u8[>..] = [];
    if page.more {
        if !page.pending { cursor.push('r'); }
        format(cursor, page.before_id);
    }
    json_codec::jb_str(out, "offset", cursor[..], true);
    out.push('}');
}

fn accounts(db: const kboot_orm::Db&, page: admin_page::Page&, out: u8[>..]&) -> bool {
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT account, state, role_type, parent_account, created_time, updated_time, id FROM accounts WHERE id < ? ORDER BY id DESC LIMIT ?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let pos: i32 = 1;
    if kboot_orm::sqlite_bind_int(st, pos, page.before_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, pos + 1, admin_page::fetch_count(page.size)) != kboot_orm::SQLITE_OK { return false; }
    var a: u8[>..] = []; var pa: u8[>..] = [];
    var count: i64 = 0;
    var step = kboot_orm::sqlite_step(st);
    while step == kboot_orm::SQLITE_ROW {
        if count == page.size { page.more = true; break; }
        if count > 0 { out.push(','); }
        page.before_id = kboot_orm::sqlite_col_int(st, 6);
        chat_repo::col_str(st, 0, a); chat_repo::col_str(st, 3, pa);
        out.push('{');
        json_codec::jb_str(out, "account", a[..], false);
        json_codec::jb_i64(out, "state", kboot_orm::sqlite_col_int(st, 1), true);
        json_codec::jb_i64(out, "role_type", kboot_orm::sqlite_col_int(st, 2), true);
        json_codec::jb_str(out, "parent_account", pa[..], true);
        json_codec::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 4), true);
        json_codec::jb_i64(out, "updated_time", kboot_orm::sqlite_col_int(st, 5), true);
        out.push('}');
        count += 1;
        step = kboot_orm::sqlite_step(st);
    }
    if !page.more && step != kboot_orm::SQLITE_DONE { return false; }
    finish(page, out);
    return true;
}

fn apps(db: const kboot_orm::Db&, page: admin_page::Page&, out: u8[>..]&) -> bool {
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT app_key, app_type, app_name, max_user_count, created_time, id, (SELECT COUNT(1) FROM users u WHERE u.app_key = apps.app_key) FROM apps WHERE id < ? ORDER BY id DESC LIMIT ?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let pos: i32 = 1;
    if kboot_orm::sqlite_bind_int(st, pos, page.before_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, pos + 1, admin_page::fetch_count(page.size)) != kboot_orm::SQLITE_OK { return false; }
    var ak: u8[>..] = []; var an: u8[>..] = [];
    var count: i64 = 0;
    var step = kboot_orm::sqlite_step(st);
    while step == kboot_orm::SQLITE_ROW {
        if count == page.size { page.more = true; break; }
        if count > 0 { out.push(','); }
        page.before_id = kboot_orm::sqlite_col_int(st, 5);
        chat_repo::col_str(st, 0, ak); chat_repo::col_str(st, 2, an);
        let ucnt = kboot_orm::sqlite_col_int(st, 6);
        out.push('{');
        json_codec::jb_str(out, "app_key", ak[..], false);
        json_codec::jb_i64(out, "app_type", kboot_orm::sqlite_col_int(st, 1), true);
        json_codec::jb_str(out, "app_name", an[..], true);
        json_codec::jb_i64(out, "max_user_count", kboot_orm::sqlite_col_int(st, 3), true);
        json_codec::jb_i64(out, "cur_user_count", ucnt, true);
        json_codec::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 4), true);
        json_codec::jb_i64(out, "ended_time", 0, true);
        out.push('}');
        count += 1;
        step = kboot_orm::sqlite_step(st);
    }
    if !page.more && step != kboot_orm::SQLITE_DONE { return false; }
    finish(page, out);
    return true;
}

fn users(db: const kboot_orm::Db&, ak: const u8[:], uid_q: const u8[:], page: admin_page::Page&, out: u8[>..]&) -> bool {
    out.append("{\"items\":[");
    let sql = if uid_q.len > 0 {
        "SELECT user_id, nickname, user_portrait, user_type, phone, email, login_account, status, created_time, updated_time, id FROM users WHERE app_key = ? AND user_id = ? AND id < ? ORDER BY id DESC LIMIT ?"
    } else {
        "SELECT user_id, nickname, user_portrait, user_type, phone, email, login_account, status, created_time, updated_time, id FROM users WHERE app_key = ? AND user_type != 1 AND id < ? ORDER BY id DESC LIMIT ?"
    };
    let st, e = kboot_orm::db_prepare(db, sql);
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st, 1, ak) != kboot_orm::SQLITE_OK { return false; }
    if uid_q.len > 0 && kboot_orm::sqlite_bind_text(st, 2, uid_q) != kboot_orm::SQLITE_OK { return false; }
    let pos: i32 = if uid_q.len > 0 { 3 } else { 2 };
    if kboot_orm::sqlite_bind_int(st, pos, page.before_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, pos + 1, admin_page::fetch_count(page.size)) != kboot_orm::SQLITE_OK { return false; }
    var u = types::UserRecord { .. };
    var count: i64 = 0;
    var step = kboot_orm::sqlite_step(st);
    while step == kboot_orm::SQLITE_ROW {
        if count == page.size { page.more = true; break; }
        if count > 0 { out.push(','); }
        page.before_id = kboot_orm::sqlite_col_int(st, 10);
        chat_repo::col_str(st, 0, u.user_id); chat_repo::col_str(st, 1, u.nickname);
        chat_repo::col_str(st, 2, u.user_portrait); u.user_type = kboot_orm::sqlite_col_int(st, 3) as! i32;
        chat_repo::col_str(st, 4, u.phone); chat_repo::col_str(st, 5, u.email);
        chat_repo::col_str(st, 6, u.login_account); u.status = kboot_orm::sqlite_col_int(st, 7) as! i32;
        u.created_time = kboot_orm::sqlite_col_int(st, 8); u.updated_time = kboot_orm::sqlite_col_int(st, 9);
        chat_repo::format_user_obj_json(u, out);
        count += 1;
        step = kboot_orm::sqlite_step(st);
    }
    if !page.more && step != kboot_orm::SQLITE_DONE { return false; }
    finish(page, out);
    return true;
}

fn groups(db: const kboot_orm::Db&, ak: const u8[:], page: admin_page::Page&, out: u8[>..]&) -> bool {
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT group_id, group_name, group_portrait, created_time, (SELECT COUNT(1) FROM group_members m WHERE m.app_key = groups.app_key AND m.group_id = groups.group_id), id FROM groups WHERE app_key = ? AND id < ? ORDER BY id DESC LIMIT ?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st, 1, ak) != kboot_orm::SQLITE_OK { return false; }
    let pos: i32 = 2;
    if kboot_orm::sqlite_bind_int(st, pos, page.before_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, pos + 1, admin_page::fetch_count(page.size)) != kboot_orm::SQLITE_OK { return false; }
    var gid: u8[>..] = []; var gn: u8[>..] = []; var gp: u8[>..] = [];
    var count: i64 = 0;
    var step = kboot_orm::sqlite_step(st);
    while step == kboot_orm::SQLITE_ROW {
        if count == page.size { page.more = true; break; }
        if count > 0 { out.push(','); }
        page.before_id = kboot_orm::sqlite_col_int(st, 5);
        chat_repo::col_str(st, 0, gid); chat_repo::col_str(st, 1, gn); chat_repo::col_str(st, 2, gp);
        out.push('{');
        json_codec::jb_str(out, "group_id", gid[..], false);
        json_codec::jb_str(out, "group_name", gn[..], true);
        json_codec::jb_str(out, "group_portrait", gp[..], true);
        json_codec::jb_i64(out, "created_time", kboot_orm::sqlite_col_int(st, 3), true);
        json_codec::jb_i64(out, "member_count", kboot_orm::sqlite_col_int(st, 4), true);
        out.push('}');
        count += 1;
        step = kboot_orm::sqlite_step(st);
    }
    if !page.more && step != kboot_orm::SQLITE_DONE { return false; }
    finish(page, out);
    return true;
}

fn words(db: const kboot_orm::Db&, ak: const u8[:], page: admin_page::Page&, out: u8[>..]&) -> bool {
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db, "SELECT id, word, word_type FROM sensitive_words WHERE app_key = ? AND id < ? ORDER BY id DESC LIMIT ?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st, 1, ak) != kboot_orm::SQLITE_OK { return false; }
    let pos: i32 = 2;
    if kboot_orm::sqlite_bind_int(st, pos, page.before_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st, pos + 1, admin_page::fetch_count(page.size)) != kboot_orm::SQLITE_OK { return false; }
    var w: u8[>..] = [];
    var count: i64 = 0;
    var step = kboot_orm::sqlite_step(st);
    while step == kboot_orm::SQLITE_ROW {
        if count == page.size { page.more = true; break; }
        if count > 0 { out.push(','); }
        page.before_id = kboot_orm::sqlite_col_int(st, 0);
        chat_repo::col_str(st, 1, w);
        out.push('{');
        json_codec::jb_i64(out, "id", kboot_orm::sqlite_col_int(st, 0), false);
        json_codec::jb_str(out, "word", w[..], true);
        json_codec::jb_i64(out, "word_type", kboot_orm::sqlite_col_int(st, 2), true);
        out.push('}');
        count += 1;
        step = kboot_orm::sqlite_step(st);
    }
    if !page.more && step != kboot_orm::SQLITE_DONE { return false; }
    finish(page, out, count);
    return true;
}
