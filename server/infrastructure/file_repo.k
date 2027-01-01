// Files and metadata have independent commit points. A pending row survives a
// failed write or lost acknowledgement and is never served to a downloader.
namespace file_repo;

import std;
import os;
import crypto;
import hex;
import kboot_ddd;
import kboot_orm;
import server.domain.file_upload;
import server.infrastructure.kfs_store;

root struct FileRecord {
    app: u8[>..] = [],
    uploader: u8[>..] = [],
    backend: u8[>..] = [],
    digest: u8[>..] = [],
    state: u8[>..] = [],
    size_bytes: i64 = 0,
}

fn backend() -> const u8[:] {
    if kfs_store::using_kfs() { return "kfs"; }
    if kfs_store::using_local() { return "local"; }
    return "";
}

fn digest_hex(bytes: const u8[:], digest: u8[>..]&) {
    let sha = crypto::sha256(bytes);
    digest.clear();
    hex::encode(digest, sha[..]);
}

fn lookup(db: const kboot_orm::Db&, id: const u8[:], row: FileRecord&) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT app_key,uploader_id,storage_backend,content_sha256,upload_state,size_bytes FROM local_files WHERE file_id=?");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st,1,id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    row.app.clear(); row.uploader.clear(); row.backend.clear();
    row.digest.clear(); row.state.clear();
    if kboot_orm::sqlite_col_text(st,0,row.app) != 1 ||
       kboot_orm::sqlite_col_text(st,1,row.uploader) != 1 ||
       kboot_orm::sqlite_col_text(st,2,row.backend) != 1 ||
       kboot_orm::sqlite_col_text(st,3,row.digest) != 1 ||
       kboot_orm::sqlite_col_text(st,4,row.state) != 1 { return false; }
    row.size_bytes = kboot_orm::sqlite_col_int(st,5);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn bind_upload(st: u64, id: const u8[:], app: const u8[:], uploader: const u8[:],
               size_bytes: i64, digest: const u8[:], offset: i32) -> bool
    requires columns: offset == 0 || offset == 1
{
    return kboot_orm::sqlite_bind_text(st,offset + 1,id) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,offset + 2,app) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,offset + 3,uploader) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_int(st,offset + 4,size_bytes) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,offset + 5,digest) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(st,offset + 6,backend()) == kboot_orm::SQLITE_OK;
}

// SQLite and PostgreSQL both return no row for a losing conditional write.
// A row followed by an error (including at commit) is never success.
fn mutation(st: u64) -> i32 {
    let step = kboot_orm::sqlite_step(st);
    if step == kboot_orm::SQLITE_DONE { return file_upload::CONFLICT; }
    if step != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE {
        return file_upload::UNAVAILABLE;
    }
    return file_upload::RESERVED;
}

fn reserve(db: const kboot_orm::Db&, id: const u8[:], app: const u8[:], uploader: const u8[:],
           size_bytes: i64, digest: const u8[:]) -> i32 {
    if !kfs_store::enabled() || !file_upload::valid_id(id) || app.len == 0 || uploader.len == 0 ||
       digest.len != 64 || !kfs_store::valid_object_size(size_bytes) { return file_upload::UNAVAILABLE; }
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO local_files(file_id,app_key,uploader_id,size_bytes,content_sha256,storage_backend,created_time,upload_state) VALUES(?,?,?,?,?,?,?,'pending') ON CONFLICT(file_id) DO NOTHING RETURNING file_id");
    if !err.is_ok() { return file_upload::UNAVAILABLE; }
    defer kboot_orm::sqlite_finalize(st);
    if !bind_upload(st,id,app,uploader,size_bytes,digest,0) ||
       kboot_orm::sqlite_bind_int(st,7,kboot_ddd::now_ms()) != kboot_orm::SQLITE_OK { return file_upload::UNAVAILABLE; }
    let result_code = mutation(st);
    if result_code != file_upload::CONFLICT { return result_code; }
    var row = FileRecord { .. };
    if !lookup(db,id,row) { return file_upload::UNAVAILABLE; }
    let same_owner = row.app[..] == app && row.uploader[..] == uploader;
    if file_upload::can_resume(row.state[..] == "pending",same_owner,row.backend[..] == backend(),
                              row.size_bytes == size_bytes,row.digest[..] == digest) {
        return file_upload::RESUMING;
    }
    return file_upload::CONFLICT;
}

fn transition(db: const kboot_orm::Db&, id: const u8[:], app: const u8[:], uploader: const u8[:],
              size_bytes: i64, digest: const u8[:], publish: bool) -> i32 {
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE local_files SET upload_state=? WHERE file_id=? AND app_key=? AND uploader_id=? AND size_bytes=? AND content_sha256=? AND storage_backend=? AND upload_state='pending' RETURNING file_id");
    if !err.is_ok() { return file_upload::UNAVAILABLE; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st,1,if publish { "ready" } else { "pending" }) != kboot_orm::SQLITE_OK ||
       !bind_upload(st,id,app,uploader,size_bytes,digest,1) { return file_upload::UNAVAILABLE; }
    return mutation(st);
}

fn create_local(id: const u8[:], bytes: const u8[:], claim: i32) -> i32 {
    var dir: u8[>..] = [];
    if !kfs_store::local_directory("files",dir) || !make_dir_all(dir[..]) { return file_upload::UNAVAILABLE; }
    let path = str(dir[..],"/",id);
    let kind = stat_kind(path[..],false);
    if kind != 0 {
        if claim != file_upload::RESUMING || kind != 1 || stat_size(path[..],false) != bytes.len {
            return file_upload::CONFLICT;
        }
        var stored: u8[>..] = [];
        if !read_file(path[..],stored) { return file_upload::UNAVAILABLE; }
        return if file_upload::can_adopt(claim,stored[..] == bytes) { file_upload::RESERVED } else { file_upload::CONFLICT };
    }
    return if write_file_atomic(path[..],bytes) { file_upload::RESERVED } else { file_upload::UNAVAILABLE };
}

fn create_remote(id: const u8[:], app: const u8[:], uploader: const u8[:], bytes: const u8[:], claim: i32) -> i32 {
    let code = kfs_store::create_file(app,uploader,id,bytes);
    if code == 200 || code == 201 || code == 204 { return file_upload::RESERVED; }
    if code != 412 { return file_upload::UNAVAILABLE; }
    if claim != file_upload::RESUMING { return file_upload::CONFLICT; }
    var stored: u8[>..] = [];
    if !kfs_store::get_file(app,uploader,id,stored) { return file_upload::UNAVAILABLE; }
    return if file_upload::can_adopt(claim,stored[..] == bytes) { file_upload::RESERVED } else { file_upload::CONFLICT };
}

fn upload(db: const kboot_orm::Db&, id: const u8[:], app: const u8[:], uploader: const u8[:],
          bytes: const u8[:]) -> i32 {
    if !kfs_store::valid_object_size(bytes.len) { return file_upload::UNAVAILABLE; }
    var digest: u8[>..] = [];
    digest_hex(bytes,digest);
    let claim = reserve(db,id,app,uploader,bytes.len,digest[..]);
    if claim != file_upload::RESERVED && claim != file_upload::RESUMING { return claim; }

    // No network request holds a database transaction. KFS serializes creators.
    if kfs_store::using_kfs() {
        let stored = create_remote(id,app,uploader,bytes,claim);
        if stored != file_upload::RESERVED { return stored; }
    }
    if !kboot_orm::db_begin(db).is_ok() { return file_upload::UNAVAILABLE; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    if kfs_store::using_local() {
        // Lock this pending ID before testing existence. Every local writer uses
        // this transaction, so a concurrent retry cannot replace a published file.
        let lock = transition(db,id,app,uploader,bytes.len,digest[..],false);
        if lock != file_upload::RESERVED { return lock; }
        let stored = create_local(id,bytes,claim);
        if stored != file_upload::RESERVED { return stored; }
    }
    let changed = transition(db,id,app,uploader,bytes.len,digest[..],true);
    if changed != file_upload::RESERVED { return changed; }
    committed = kboot_orm::db_commit(db).is_ok();
    return if committed { file_upload::PUBLISHED } else { file_upload::UNAVAILABLE };
}

// Fast metadata-only ETag check so 304 Not Modified skips reading & hashing up to 50MB.
fn peek_etag(db: const kboot_orm::Db&, id: const u8[:], app: const u8[:], uploader: const u8[:],
             etag_out: u8[>..]&) -> bool {
    etag_out.clear();
    var row = FileRecord { .. };
    if !file_upload::valid_id(id) || !lookup(db, id, row) { return false; }
    let same_owner = app.len > 0 && uploader.len > 0 && row.app[..] == app && row.uploader[..] == uploader;
    let legacy = row.backend.len == 0 && row.digest.len == 0;
    if !file_upload::can_read(row.state[..] == "ready", same_owner, kfs_store::enabled(), legacy,
                              row.backend[..] == backend()) { return false; }
    if row.digest.len == 0 { return false; }
    format(etag_out, "W/\"", row.size_bytes, "-", row.digest[..], "\"");
    return true;
}

fn download(db: const kboot_orm::Db&, id: const u8[:], app: const u8[:], uploader: const u8[:],
            out: u8[>..]&) -> bool {
    out.clear();
    var row = FileRecord { .. };
    if !file_upload::valid_id(id) || !lookup(db,id,row) { return false; }
    let same_owner = app.len > 0 && uploader.len > 0 && row.app[..] == app && row.uploader[..] == uploader;
    let legacy = row.backend.len == 0 && row.digest.len == 0;
    if !file_upload::can_read(row.state[..] == "ready",same_owner,kfs_store::enabled(),legacy,
                              row.backend[..] == backend()) { return false; }
    var bytes: u8[>..] = [];
    if kfs_store::using_kfs() {
        if !kfs_store::get_file(app,uploader,id,bytes) { return false; }
    } else {
        var dir: u8[>..] = [];
        if !kfs_store::local_directory("files",dir) { return false; }
        let path = str(dir[..],"/",id);
        if stat_kind(path[..],false) != 1 || !kfs_store::valid_object_size(stat_size(path[..],false)) ||
           !read_file(path[..],bytes) { return false; }
    }
    if !kfs_store::valid_object_size(bytes.len) || ((!legacy || row.size_bytes != 0) && bytes.len != row.size_bytes) {
        return false;
    }
    if !legacy {
        var digest: u8[>..] = [];
        digest_hex(bytes[..],digest);
        if digest[..] != row.digest[..] { return false; }
    }
    out.append(bytes[..]);
    return true;
}
