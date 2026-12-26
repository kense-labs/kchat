// Run with ../klang/build/k --locked --offline --debug server_perf_test.k.
// Defaults to a fresh local WAL database. Optional KCHAT_PERF_PG_PORT uses
// an isolated loopback kchat_perf role/database and rollback-only test schema.
// Timings are per complete page, including real DB calls and Protobuf encoding.
import std;
import os;
import time;
import kboot_orm;
import server.domain.protocol;
import server.infrastructure.schema;
import server.infrastructure.chat_repo;
import server.infrastructure.ws_hub;
import server.application.messaging_service;

fn seed(db: const kboot_orm::Db&) {
    assert(schema::migrate_all(db).is_ok());
    let rows = "WITH RECURSIVE ns(n) AS (VALUES (1) UNION ALL SELECT n+1 FROM ns WHERE n<100) ";
    assert(kboot_orm::db_exec(db, str(rows, "INSERT INTO users(app_key,user_id,nickname,user_portrait,created_time,updated_time) SELECT 'bench','u'||n,'User '||n,'portrait'||n,0,n FROM ns")).is_ok());
    assert(kboot_orm::db_exec(db, "INSERT INTO groups(app_key,group_id,group_name,group_portrait,owner_id,is_mute,created_time,updated_time) VALUES ('bench','g','Team','photo','u1',1,10,13)").is_ok());
    assert(kboot_orm::db_exec(db, str(rows, "INSERT INTO group_members(app_key,group_id,member_id,display_name,created_time,updated_time) SELECT 'bench','g','u'||n,CASE WHEN n%2=0 THEN 'Alias '||n ELSE '' END,0,n FROM ns")).is_ok());
    let insert = "INSERT INTO messages(app_key,conver_id,channel_type,msg_id,msg_seq,sender_id,target_id,msg_type,msg_content,msg_time,flags,client_uid,member_count,read_count) ";
    assert(kboot_orm::db_exec(db, str(rows,insert,"SELECT 'bench','g',2,'g'||n,n,'u'||n,'g','kchat:text','{\"content\":\"group\"}',n,0,'gc'||n,99,2 FROM ns")).is_ok());
    assert(kboot_orm::db_exec(db, str(rows,insert,"SELECT 'bench','u1:u2',1,'d'||n,n,CASE WHEN n%2=0 THEN 'u1' ELSE 'u2' END,CASE WHEN n%2=0 THEN 'u2' ELSE 'u1' END,'kchat:text','{\"content\":\"direct\"}',100+n,0,'dc'||n,0,0 FROM ns")).is_ok());
    assert(kboot_orm::db_exec(db, str(rows,insert,"SELECT 'bench','u1:u'||n,1,'p'||n,100+n,'u'||n,'u1','kchat:text','{\"content\":\"preview\"}',200+n,0,'pc'||n,0,0 FROM ns WHERE n>2")).is_ok());
    assert(kboot_orm::db_exec(db, str(rows,"INSERT INTO conversations(app_key,user_id,target_id,channel_type,sort_time,latest_msg_id,updated_time) SELECT 'bench','u1',CASE WHEN n=1 THEN 'g' ELSE 'u'||n END,CASE WHEN n=1 THEN 2 ELSE 1 END,n,CASE WHEN n=1 THEN 'g100' WHEN n=2 THEN 'd100' ELSE 'p'||n END,n FROM ns")).is_ok());
    assert(kboot_orm::db_exec(db, "INSERT INTO user_msg_reads(app_key,msg_id,user_id,read_time) VALUES ('bench','g100','u1',200)").is_ok());
}

fn bench(db: const kboot_orm::Db&) {
    var result: u8[>..] = [];
    var recipients: u8[>..] = [];
    chat_repo::list_group_member_ids(db,"bench","g",recipients);
    // 9 two-byte IDs, 90 three-byte IDs, u100 and 99 delimiters.
    assert(recipients.len == 391);
    var hub = ws_hub::KChatWsHub { .. };
    let rounds: i64 = 25;
    for mode in 5 {
        let label = if mode == 0 { "direct" } else if mode == 1 { "group" } else if mode == 2 { "sync" } else if mode == 3 { "conversations" } else { "offline fanout" };
        var start: i64 = 0;
        for i in (rounds + 1) {
            if i == 1 { start = time::monotonic_ns(); }
            if mode == 0 { assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","u2",1,0,100,0,0,result)); }
            else if mode == 1 { assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","g",2,0,100,0,0,result)); }
            else if mode == 2 { assert(ws_hub::sync_msgs_pb(db,"bench","u1",0,result)); }
            else if mode == 3 { ws_hub::qry_conversations_pb(db,"bench","u1",0,100,false,false,result); }
            else { assert(messaging_service::deliver_push(hub,db,"bench","g100",recipients[..]) == 0); }
            if mode < 4 { assert(result.len > 10000); }
        }
        let elapsed = time::monotonic_ns() - start;
        print(label," (100 rows, ",rounds," iterations) ",elapsed / rounds," ns/page\n");
    }
}

// Retain the point encoders as a byte-for-byte reference for both the nested
// profiles and the viewer-specific target, read marker and outgoing flag.
fn reference_messages(db: const kboot_orm::Db&, group: bool, sync: bool, out: u8[>..]&) {
    out.clear();
    var row: u8[>..] = [];
    for i in 100 {
        let n = if sync { i + 1 } else { 100 - i };
        if group {
            chat_repo::encode_msg_row_down_pb(db,"bench","u1",str("u",n),"g",2,"kchat:text",str("g",n),
                n,"{\"content\":\"group\"}",n,0,str("gc",n),n == 100,99,2,row);
        } else {
            chat_repo::encode_msg_row_down_pb(db,"bench","u1",if n%2 == 0 { "u1" } else { "u2" },
                if n%2 == 0 { "u2" } else { "u1" },1,"kchat:text",str("d",n),
                n,"{\"content\":\"direct\"}",100+n,0,str("dc",n),false,0,0,row);
        }
        protocol::put_bytes(out,1,row[..]);
    }
    protocol::put_i64(out,2,if group { 100 } else { 200 });
}

fn reference_conversations(db: const kboot_orm::Db&, out: u8[>..]&) {
    out.clear();
    var row: u8[>..] = [];
    for i in 100 {
        let n = 100 - i;
        let target = if n == 1 { str("g") } else { str("u",n) };
        let msg = if n == 1 { str("g100") } else if n == 2 { str("d100") } else { str("p",n) };
        ws_hub::encode_conversation_pb(db,"bench","u1",target[..],if n == 1 { 2 } else { 1 },
            n,0,msg[..],0,0,0,0,0,0,0,"",row);
        protocol::put_bytes(out,1,row[..]);
    }
}

fn contains_message(raw: const u8[:], id: const u8[:]) -> bool {
    var key: u8[>..] = [];
    protocol::put_bytes(key,5,id);
    return find(raw,key[..]) >= 0;
}

fn check_conversation_flags(db: const kboot_orm::Db&) {
    // Nonzero, distinct values make accidental projection column swaps visible.
    assert(kboot_orm::db_exec(db,"UPDATE conversations SET unread_count=5,latest_read_index=23,latest_unread_index=28,is_top=1,top_updated_time=88,undisturb_type=2,unread_tag=1,sub_channel='thread',mention_type=3,updated_time=401 WHERE app_key='bench' AND user_id='u1' AND target_id='u3'").is_ok());
    var result: u8[>..] = [];
    var row: u8[>..] = [];
    for i in 2 {
        let sync = i == 1;
        if sync {
            assert(kboot_orm::db_exec(db,"UPDATE conversations SET is_delete=1 WHERE app_key='bench' AND user_id='u1' AND target_id='u3'").is_ok());
        }
        ws_hub::encode_conversation_pb(db,"bench","u1","u3",1,3,5,"p3",23,28,1,88,2,if sync { 1 } else { 0 },1,"thread",row,3);
        var expected: u8[>..] = [];
        protocol::put_bytes(expected,1,row[..]);
        protocol::put_bool(expected,2,true);
        ws_hub::qry_conversations_pb(db,"bench","u1",400,8,!sync,sync,result);
        assert(result[..] == expected[..]);
    }
    ws_hub::qry_conversations_pb(db,"bench","u1",0,8,true,false,result);
    assert(find(result[..],"thread") < 0);
}

fn regression(db: const kboot_orm::Db&) {
    var result: u8[>..] = [];
    var expected: u8[>..] = [];
    assert(kboot_orm::db_exec(db,"INSERT INTO users(app_key,user_id,nickname,created_time,updated_time) VALUES ('other','u1','wrong-workspace',0,0)").is_ok());
    assert(kboot_orm::db_exec(db,"INSERT INTO group_members(app_key,group_id,member_id,display_name,created_time,updated_time) VALUES ('other','g','u1','wrong-alias',0,0)").is_ok());
    reference_messages(db,false,false,expected);
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","u2",1,0,100,0,0,result));
    assert(result[..] == expected[..]);
    reference_messages(db,true,false,expected);
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","g",2,0,100,0,0,result));
    assert(result[..] == expected[..]);
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","g",2,0,100,0,0,result,true,"group"));
    assert(result[..] == expected[..]);
    reference_messages(db,true,true,expected);
    assert(ws_hub::sync_msgs_pb(db,"bench","u1",0,result) && result[..] == expected[..]);
    assert(ws_hub::sync_msgs_pb(db,"bench","u1",99,result));
    assert(contains_message(result[..],"g100") && contains_message(result[..],"d1"));
    assert(contains_message(result[..],"d99") && !contains_message(result[..],"d100"));
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","g",2,0,100,1,0,result));
    assert(result[..] == expected[..]);
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","g",2,0,100,0,100,result));
    assert(!contains_message(result[..],"g100") && contains_message(result[..],"g99"));
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","",1,0,100,0,0,result,true,"direct",0,true));
    assert(contains_message(result[..],"d100") && !contains_message(result[..],"d99"));
    reference_conversations(db,expected);
    ws_hub::qry_conversations_pb(db,"bench","u1",0,100,false,false,result);
    assert(result[..] == expected[..]);

    // Missing records cannot discard a message or retain the previous row's
    // profile. A member's alias still overrides a missing account's fallback.
    assert(kboot_orm::db_exec(db,"DELETE FROM users WHERE app_key='bench' AND user_id IN ('u2','u99')").is_ok());
    reference_messages(db,true,false,expected);
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","g",2,0,100,0,0,result));
    assert(result[..] == expected[..]);
    reference_messages(db,false,false,expected);
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","u2",1,0,100,0,0,result));
    assert(result[..] == expected[..]);

    assert(kboot_orm::db_exec(db,"INSERT INTO hidden_messages VALUES ('bench','u1','g100'),('bench','u1','p99')").is_ok());
    assert(kboot_orm::db_exec(db,"INSERT INTO history_clears VALUES ('bench','u1','u1:u2',1,100)").is_ok());
    reference_conversations(db,expected);
    ws_hub::qry_conversations_pb(db,"bench","u1",0,100,false,false,result);
    assert(result[..] == expected[..] && !contains_message(result[..],"p99") && !contains_message(result[..],"g100"));
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","u2",1,0,100,0,0,result));
    assert(find(result[..],"direct") < 0);
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u2","u1",1,0,100,0,0,result));
    assert(find(result[..],"direct") >= 0);
    assert(kboot_orm::db_exec(db,"DELETE FROM group_members WHERE app_key='bench' AND group_id='g' AND member_id='u1'").is_ok());
    assert(kboot_orm::db_exec(db,"DELETE FROM hidden_messages WHERE app_key='bench' AND msg_id='g100'").is_ok());
    reference_conversations(db,expected);
    ws_hub::qry_conversations_pb(db,"bench","u1",0,100,false,false,result);
    assert(result[..] == expected[..] && !contains_message(result[..],"g100"));
    assert(ws_hub::sync_msgs_pb(db,"bench","u1",0,result) && find(result[..],"group") < 0);
    assert(ws_hub::qry_hismsgs_pb(db,"bench","u1","",1,0,100,0,0,result,true,"group",0,true));
    assert(find(result[..],"group") < 0);
    check_conversation_flags(db);

    var device = ws_hub::WsConn { active: true, connected: true, app_key: "bench", user_id: "u1",
        session_id: "device", auth_expiry: 20, .. };
    assert(ws_hub::push_target(device,"bench","u1","",19));
    assert(!ws_hub::push_target(device,"bench","u1","",20));
    assert(!ws_hub::push_target(device,"other","u1","",19));
    assert(!ws_hub::push_target(device,"bench","u2","",19));
    assert(!ws_hub::push_target(device,"bench","u1","device",19));
    device.connected = false;
    assert(!ws_hub::push_target(device,"bench","u1","",19));

    // An invalid descriptor makes a real send attempt observable through the
    // per-device sequence number without ever performing network I/O.
    var hub = ws_hub::KChatWsHub { .. };
    hub.conns.push(ws_hub::WsConn { active: true, connected: true, app_key: "bench", user_id: "u1",
        session_id: "device", auth_expiry: 9223372036854775807, .. });
    assert(ws_hub::has_push_target(hub,"bench","u1"));
    assert(!ws_hub::has_push_target(hub,"bench","u1","device"));
    for blocked in ["g100","p99","d100"] {
        assert(messaging_service::deliver_push(hub,db,"bench",blocked,"u1") == 0);
        assert(hub.conns[0].server_idx == 0 && hub.conns[0].active);
    }
    assert(messaging_service::deliver_push(hub,db,"bench","p98","u1") == 0);
    assert(hub.conns[0].server_idx == 1 && !hub.conns[0].active);
    print("server_perf_test: passed\n");
}

fn main() {
    var port_text: u8[>..] = [];
    if env("KCHAT_PERF_PG_PORT",port_text) && port_text.len > 0 {
        let port, ok = parse_int(port_text[..]);
        assert(ok && port >= 49152 && port <= 65535);
        var password: u8[>..] = [];
        assert(env("KCHAT_PERF_PG_PASSWORD",password) && password.len > 0);
        var pg, err = kboot_orm::db_open_postgres("127.0.0.1",port as! i32,"kchat_perf",password[..],"kchat_perf");
        assert(err.is_ok());
        defer kboot_orm::db_close(pg);
        assert(kboot_orm::db_begin(pg).is_ok());
        defer { assert(kboot_orm::db_rollback(pg).is_ok()); };
        assert(kboot_orm::db_exec(pg,"CREATE SCHEMA kchat_perf_isolated").is_ok());
        assert(kboot_orm::db_exec(pg,"SET LOCAL search_path TO kchat_perf_isolated").is_ok());
        seed(pg);
        bench(pg);
        regression(pg);
        return;
    }
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-server-perf-",dir));
    defer { assert(os::remove_dir_all(dir[..])); };
    var db, issue = kboot_orm::db_open_sqlite(str(dir[..],"/fixture.db"));
    assert(issue.is_ok());
    defer kboot_orm::db_close(db);
    seed(db);
    bench(db);
    regression(db);
}
