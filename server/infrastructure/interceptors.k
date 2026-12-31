namespace interceptors;

import std;
import kboot_orm;
import server.domain.json_codec;
import server.infrastructure.chat_repo;

const SAVED: i32 = 1;
const MISSING: i32 = 0;
const FAILED: i32 = -1;

fn changed(st: u64) -> i32 {
    let step = kboot_orm::sqlite_step(st);
    if step == kboot_orm::SQLITE_DONE { return MISSING; }
    if step != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE { return FAILED; }
    return SAVED;
}

fn save(db: const kboot_orm::Db&, app: const u8[:], id: i64, name: const u8[:], sort: i64,
        conf: const u8[:], now: i64) -> i32 {
    let sql = if id == 0 {
        "INSERT INTO interceptors(name,sort,conf_json,app_key,created_time,is_async,request_url,interceptor_type) VALUES(?,?,?,?,?,0,'',1) RETURNING id"
    } else {
        "UPDATE interceptors SET name=?,sort=?,conf_json=?,is_async=0,request_url='',request_template='',interceptor_type=1 WHERE app_key=? AND id=? RETURNING id"
    };
    let st,e = kboot_orm::db_prepare(db,sql);
    if !e.is_ok() { return FAILED; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st,1,name) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,2,sort) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,3,conf) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,4,app) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,5,if id == 0 { now } else { id }) != kboot_orm::SQLITE_OK { return FAILED; }
    return changed(st);
}

fn remove(db: const kboot_orm::Db&, app: const u8[:], id: i64) -> i32 {
    if !kboot_orm::db_begin(db).is_ok() { return FAILED; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    let st,e = kboot_orm::db_prepare(db,"DELETE FROM interceptors WHERE app_key=? AND id=? RETURNING id");
    if !e.is_ok() { return FAILED; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st,1,app) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,2,id) != kboot_orm::SQLITE_OK { return FAILED; }
    let status = changed(st);
    if status != SAVED { return status; }
    let clean,err = kboot_orm::db_prepare(db,"DELETE FROM interceptor_conditions WHERE app_key=? AND interceptor_id=?");
    if !err.is_ok() { return FAILED; }
    defer kboot_orm::sqlite_finalize(clean);
    if kboot_orm::sqlite_bind_text(clean,1,app) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(clean,2,id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_step(clean) != kboot_orm::SQLITE_DONE { return FAILED; }
    committed = kboot_orm::db_commit(db).is_ok();
    return if committed { SAVED } else { FAILED };
}

fn list_json(db: const kboot_orm::Db&, app: const u8[:], out: u8[>..]&) -> bool {
    let st,e = kboot_orm::db_prepare(db,
        "SELECT id,name,sort,is_async,request_url,interceptor_type,conf_json FROM interceptors WHERE app_key=? ORDER BY sort,id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st,1,app) != kboot_orm::SQLITE_OK { return false; }
    out.clear();
    out.append("{\"items\":[");
    var first = true;
    var name: u8[>..] = []; var url: u8[>..] = []; var conf: u8[>..] = [];
    var step = kboot_orm::sqlite_step(st);
    while step == kboot_orm::SQLITE_ROW {
        if !first { out.push(','); }
        first = false;
        chat_repo::col_str(st,1,name); chat_repo::col_str(st,4,url); chat_repo::col_str(st,6,conf);
        out.push('{');
        json_codec::jb_i64(out,"id",kboot_orm::sqlite_col_int(st,0),false);
        json_codec::jb_str(out,"name",name[..],true);
        json_codec::jb_i64(out,"sort",kboot_orm::sqlite_col_int(st,2),true);
        json_codec::jb_i64(out,"is_async",kboot_orm::sqlite_col_int(st,3),true);
        json_codec::jb_str(out,"request_url",url[..],true);
        json_codec::jb_i64(out,"interceptor_type",kboot_orm::sqlite_col_int(st,5),true);
        json_codec::jb_str(out,"conf",conf[..],true);
        out.push('}');
        step = kboot_orm::sqlite_step(st);
    }
    out.append("]}");
    return step == kboot_orm::SQLITE_DONE;
}
