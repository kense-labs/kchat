// Disposable SQLite files and scoped HTTP fixtures. No real service credentials are used.
namespace storage_test;
import std;
import os;
import channel;
import http.client;
import kboot_orm;
import server.domain.file_upload;
import server.infrastructure.schema;
import server.infrastructure.db_dialect;
import server.infrastructure.chat_repo;
import server.infrastructure.kfs_store;
import server.infrastructure.file_repo;

fn local(root: const u8[:]) {
    assert(setenv("KCHAT_STORAGE_BACKEND","local") && setenv("KCHAT_STORAGE_DIR",root));
    assert(kfs_store::init() && kfs_store::using_local() && !kfs_store::using_kfs());
}

fn old_database(path: const u8[:], root: const u8[:]) {
    var db, err = kboot_orm::db_open_sqlite(path);
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    assert(kboot_orm::db_exec(db,
        "CREATE TABLE local_files(file_id TEXT PRIMARY KEY,app_key TEXT NOT NULL,uploader_id TEXT NOT NULL,file_name TEXT NOT NULL DEFAULT '',content_type TEXT NOT NULL DEFAULT 'application/octet-stream',size_bytes INTEGER NOT NULL DEFAULT 0,created_time INTEGER NOT NULL); INSERT INTO local_files(file_id,app_key,uploader_id,size_bytes,created_time) VALUES('old','app','alice',6,1)").is_ok());
    assert(make_dir_all(str(root,"/files")));
    assert(write_file_atomic(str(root,"/files/old"),"legacy"));
    assert(schema::migrate_all(db).is_ok() && schema::migrate_all(db).is_ok());
    var bytes: u8[>..] = [];
    assert(file_repo::download(db,"old","app","alice",bytes) && bytes[..] == "legacy");
    assert(!file_repo::download(db,"old","app","bob",bytes) && bytes.len == 0);
    assert(file_repo::upload(db,"old","app","alice","legacy") == file_upload::CONFLICT);
    assert(file_repo::upload(db,"old","app","alice","change") == file_upload::CONFLICT);
    assert(file_repo::download(db,"old","app","alice",bytes) && bytes[..] == "legacy");
}

fn interrupted_upload(path: const u8[:], root: const u8[:]) {
    var db, err = kboot_orm::db_open_sqlite(path);
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    let first = "CREATE TRIGGER reject_file BEFORE INSERT ON local_files BEGIN SELECT RAISE(ABORT,'reserve failed'); END";
    assert(kboot_orm::db_exec(db,first).is_ok());
    assert(file_repo::upload(db,"refused","app","alice","value") == file_upload::UNAVAILABLE);
    assert(stat_kind(str(root,"/files/refused"),false) == 0);
    assert(kboot_orm::db_exec(db,"DROP TRIGGER reject_file").is_ok());

    // Fail after atomic file creation but before the publishing transaction commits.
    let last = "CREATE TRIGGER reject_ready BEFORE UPDATE ON local_files WHEN NEW.upload_state='ready' BEGIN SELECT RAISE(ABORT,'publish failed'); END";
    assert(kboot_orm::db_exec(db,last).is_ok());
    assert(file_repo::upload(db,"interrupted","app","alice","original") == file_upload::UNAVAILABLE);
    var bytes: u8[>..] = [];
    assert(read_file(str(root,"/files/interrupted"),bytes) && bytes[..] == "original");
    assert(!file_repo::download(db,"interrupted","app","alice",bytes) && bytes.len == 0);
    assert(kboot_orm::db_exec(db,"DROP TRIGGER reject_ready").is_ok());

    var digest: u8[>..] = [];
    file_repo::digest_hex("original",digest);
    assert(file_repo::reserve(db,"empty","app","alice",8,digest[..]) == file_upload::RESERVED);
    assert(file_repo::reserve(db,"divergent","app","alice",8,digest[..]) == file_upload::RESERVED);
    assert(write_file_atomic(str(root,"/files/divergent"),"conflict"));
}

fn recover(path: const u8[:], root: const u8[:]) {
    var db, err = kboot_orm::db_open_sqlite(path);
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());
    var bytes: u8[>..] = [];
    assert(!file_repo::download(db,"interrupted","app","alice",bytes));
    assert(file_repo::upload(db,"interrupted","other","alice","original") == file_upload::CONFLICT);
    assert(file_repo::upload(db,"interrupted","app","bob","original") == file_upload::CONFLICT);
    assert(file_repo::upload(db,"interrupted","app","alice","conflict") == file_upload::CONFLICT);
    assert(file_repo::upload(db,"interrupted","app","alice","original") == file_upload::PUBLISHED);
    assert(file_repo::upload(db,"interrupted","app","alice","original") == file_upload::CONFLICT);
    assert(file_repo::download(db,"interrupted","app","alice",bytes) && bytes[..] == "original");
    assert(file_repo::upload(db,"empty","app","alice","original") == file_upload::PUBLISHED);
    assert(file_repo::download(db,"empty","app","alice",bytes) && bytes[..] == "original");
    assert(file_repo::upload(db,"divergent","app","alice","original") == file_upload::CONFLICT);
    assert(!file_repo::download(db,"divergent","app","alice",bytes));
    assert(read_file(str(root,"/files/divergent"),bytes) && bytes[..] == "conflict");
    assert(write_file_atomic(str(root,"/files/empty"),"modified"));
    assert(!file_repo::download(db,"empty","app","alice",bytes) && bytes.len == 0);
}

thread_fn contender(ready: channel::Channel<i32>, results: channel::Channel<i32>, index: i32) {
    var path: u8[>..] = [];
    assert(env("KCHAT_STORAGE_DIR",path));
    var db, err = kboot_orm::db_open_sqlite(str(path[..],"/chat.db"));
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    db_dialect::apply_session_pragmas(db);
    assert(channel::try_send<i32>(ready,index) == 1);
    let deadline = clock_ns() + 10000000000;
    while channel::len<i32>(ready) != 4 { assert(clock_ns() < deadline); sleep_ms(1); }
    let bytes = if index < 2 { "left" } else { "west" };
    let status = file_repo::upload(db,"concurrent","app","alice",bytes);
    assert(channel::try_send<i32>(results,status) == 1);
}

fn race(path: const u8[:]) {
    let ready = channel::open<i32>(4);
    let results = channel::open<i32>(4);
    defer channel::release<i32>(ready);
    defer channel::release<i32>(results);
    let a = thread_spawn(contender,ready,results,0);
    let b = thread_spawn(contender,ready,results,1);
    let c = thread_spawn(contender,ready,results,2);
    let d = thread_spawn(contender,ready,results,3);
    thread_wait(a); thread_wait(b); thread_wait(c); thread_wait(d);
    var winners: i32 = 0;
    for _ in 4 {
        let result_code, status = channel::try_recv<i32>(results);
        assert(status == 1);
        if result_code == file_upload::PUBLISHED { winners += 1; }
        else { assert(result_code == file_upload::CONFLICT); }
    }
    assert(winners == 1);
    var db, err = kboot_orm::db_open_sqlite(path);
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    var bytes: u8[>..] = [];
    assert(file_repo::download(db,"concurrent","app","alice",bytes) && (bytes[..] == "left" || bytes[..] == "west"));
}

fn storage_modes(path: const u8[:], root: const u8[:]) {
    var db, err = kboot_orm::db_open_sqlite(path);
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    var key: u8[>..] = [];
    var bytes: u8[>..] = [];
    assert(chat_repo::store_attachment("a","b","content",key));
    assert(read_file(str(root,"/attachments/61/62/",key[..]),bytes) && bytes[..] == "content");
    assert(setenv("KCHAT_STORAGE_BACKEND","kfs") && setenv("KCHAT_KFS_ENDPOINT",""));
    assert(!kfs_store::init() && !kfs_store::enabled());
    assert(!file_repo::download(db,"old","app","alice",bytes) && bytes.len == 0);
    assert(!chat_repo::attachment_path("a","b",key[..],bytes));
    assert(file_repo::upload(db,"disabled","app","alice","no") == file_upload::UNAVAILABLE);
    assert(stat_kind(str(root,"/files/disabled"),false) == 0);
    assert(setenv("KCHAT_KFS_ENDPOINT","http://127.0.0.1:1") && setenv("KCHAT_KFS_REGION","us-east-1") &&
           setenv("KCHAT_KFS_ACCESS_KEY","test") && setenv("KCHAT_KFS_SECRET_KEY","test") &&
           setenv("KCHAT_KFS_BUCKET","bucket"));
    assert(kfs_store::init() && kfs_store::using_kfs() && !kfs_store::using_local());
    var headers: u8[>..] = [];
    kfs_store::make_sigv4_headers("PUT","example","/bucket/key","body","",headers,true);
    assert(find(headers[..],"If-None-Match: *\r\n") >= 0);
    assert(find(headers[..],"SignedHeaders=host;if-none-match;x-amz-content-sha256;x-amz-date,") >= 0);
    assert(find(headers[..],"/us-east-1/s3/aws4_request,") >= 0);
    let remote = "/bucket/kchat/61/66696c653a62/file%3Aid";
    var unavailable = http::Loopback { .. };
    http::loopback_route(unavailable,"PUT",remote,503,"text/plain","unavailable");
    provide { Net = unavailable } {
        assert(!file_repo::download(db,"interrupted","app","alice",bytes));
        assert(file_repo::upload(db,"divergent","app","alice","original") == file_upload::CONFLICT);
        assert(file_repo::upload(db,"id","a","b","same") == file_upload::UNAVAILABLE);
        assert(!file_repo::download(db,"id","a","b",bytes));
    }
    assert(unavailable.hits == 1 && stat_kind(str(root,"/files/id"),false) == 0);
    var divergent = http::Loopback { .. };
    http::loopback_route(divergent,"PUT",remote,412,"text/plain","exists");
    http::loopback_route(divergent,"GET",remote,200,"application/octet-stream","diff");
    provide { Net = divergent } {
        assert(file_repo::upload(db,"id","a","b","same") == file_upload::CONFLICT);
        assert(!file_repo::download(db,"id","a","b",bytes));
    }
    assert(divergent.hits == 2);
    var recovered = http::Loopback { .. };
    http::loopback_route(recovered,"PUT",remote,412,"text/plain","exists");
    http::loopback_route(recovered,"GET",remote,200,"application/octet-stream","same");
    provide { Net = recovered } {
        assert(file_repo::upload(db,"id","a","b","same") == file_upload::PUBLISHED);
        assert(file_repo::upload(db,"id","a","b","same") == file_upload::CONFLICT);
        assert(file_repo::download(db,"id","a","b",bytes) && bytes[..] == "same");
    }
    assert(recovered.hits == 3);
    local(root);
    assert(!file_repo::download(db,"id","a","b",bytes));
}

fn run() {
    var root: u8[>..] = [];
    assert(create_temp_dir("kchat-upload-",root));
    defer remove_dir_all(root[..]);
    local(root[..]);
    assert(!file_upload::valid_id("") && file_upload::valid_id("upload-1"));
    assert(!kfs_store::valid_object_size(0) && kfs_store::valid_object_size(52428800) &&
           !kfs_store::valid_object_size(52428801));
    let path = str(root[..],"/chat.db");
    old_database(path[..],root[..]);
    interrupted_upload(path[..],root[..]);
    recover(path[..],root[..]);
    race(path[..]);
    storage_modes(path[..],root[..]);
    print("KChat storage passed migration, reserve, interruption, retry, four writers, conditional KFS and backend isolation\n");
}
