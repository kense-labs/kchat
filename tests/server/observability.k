namespace observability_test;

import std;
import http.client;
import kboot_orm;
import server.domain.observability;
import server.domain.interceptor;
import server.infrastructure.schema;
import server.infrastructure.admin_metrics;
import server.infrastructure.admin_mutations;
import server.infrastructure.interceptors;
import server.infrastructure.ext_repo;

fn changes(db: const kboot_orm::Db&) {
    assert(interceptor::valid_rule(3,0,true) && interceptor::valid_rule(128,128,false));
    assert(!interceptor::valid_rule(3,1,true) && !interceptor::valid_rule(3,0,false));
    let original = "{\"block_keyword\":\"original\"}";
    let updated = "{\"block_keyword\":\"replacement\"}";
    assert(interceptors::save(db,"kchat",0,"rule",0,original,1) == interceptors::SAVED);
    assert(ext_repo::check_interceptors(db,"kchat",2,"kchat:text","u","g","original"));
    assert(interceptors::save(db,"other",1,"rule",1,updated,2) == interceptors::MISSING);
    assert(interceptors::save(db,"kchat",1,"rule",1,updated,2) == interceptors::SAVED);
    assert(!ext_repo::check_interceptors(db,"kchat",2,"kchat:text","u","g","original"));
    assert(ext_repo::check_interceptors(db,"kchat",2,"kchat:text","u","g","replacement"));
    assert(interceptors::remove(db,"kchat",1) == interceptors::SAVED);
    assert(!ext_repo::check_interceptors(db,"kchat",2,"kchat:text","u","g","replacement"));
    assert(admin_mutations::batch(db,"set_word","kchat","first\nsecond",1,1));
    assert(!admin_mutations::batch(db,"delete_word","kchat","first\nmissing",1));
    assert(admin_mutations::batch(db,"delete_word","kchat","first\nsecond",1));
    assert(kboot_orm::db_exec(db,"INSERT INTO groups(app_key,group_id,owner_id,created_time,updated_time) VALUES('kchat','room','u',1,1)").is_ok());
    assert(!admin_mutations::batch(db,"dissolve_group","kchat","room\nmissing",1));
    assert(admin_mutations::batch(db,"dissolve_group","kchat","room",1));
    assert(!admin_mutations::batch(db,"dissolve_group","kchat","room",1));
    assert(kboot_orm::db_exec(db,"INSERT INTO users(app_key,user_id,nickname,user_type,status,created_time,updated_time) VALUES('kchat','plugin-bot','Fixture',1,0,1,1)").is_ok());
    assert(admin_mutations::batch(db,"ban","kchat","plugin-bot",1));
    assert(admin_mutations::batch(db,"unban","kchat","plugin-bot",1));
}

fn samples() {
    var out: u8[>..] = [];
    var ok = http::Loopback { .. };
    http::loopback_route(ok,"GET","/metrics",200,"application/json",
        "{\"active_connections\":2,\"total_connections\":8,\"total_messages\":19}");
    provide { Net = ok } {
        assert(admin_metrics::sample(9003,out));
        assert(find(out[..],"\"activeConnections\":2") >= 0);
        assert(find(out[..],"\"totalConnections\":8") >= 0);
        assert(find(out[..],"\"totalMessages\":19") >= 0);
    }
    assert(ok.hits == 1);
    var inconsistent = http::Loopback { .. };
    http::loopback_route(inconsistent,"GET","/metrics",200,"application/json",
        "{\"active_connections\":9,\"total_connections\":8,\"total_messages\":19}");
    provide { Net = inconsistent } {
        assert(!admin_metrics::sample(9003,out) && out.len == 0);
    }
    var unavailable = http::Loopback { .. };
    http::loopback_route(unavailable,"GET","/metrics",503,"application/json","{}");
    provide { Net = unavailable } {
        assert(!admin_metrics::sample(9003,out) && out.len == 0);
    }
}

fn run() {
    samples();
    assert(observability::first_bucket_ms(0,60000) == 0);
    assert(observability::first_bucket_ms(3600000,60000) == 60000);
    var db,e = kboot_orm::db_open_sqlite(":memory:");
    assert(e.is_ok());
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());
    changes(db);
    assert(kboot_orm::db_exec(db,str(
        "INSERT INTO connect_logs(app_key,user_id,session,log_kind,action,code,created_time) VALUES ",
        "('sample','u1','s1','userconnect','connect',0,86400000),('sample','u1','s2','userconnect','connect',0,86400010),",
        "('sample','u2','s3','userconnect','connect',0,86400020),('sample','u1','s4','userconnect','connect',0,86399999),",
        "('sample','u3','s5','userconnect','connect',1,86400000),('sample','u3','s6','userconnect','disconnect',0,86400000),",
        "('other','u4','s7','userconnect','connect',0,86400010),('sample','u5','s8','userconnect','connect',0,86400090)")).is_ok());
    var out: u8[>..] = [];
    let now: i64 = 86400030;
    assert(admin_metrics::statistics(db,"sample","connect",now,out));
    assert(out[..] == "{\"intervalMs\":86400000,\"items\":[{\"time_mark\":\"d1\",\"channel_type\":0,\"count\":3},{\"time_mark\":\"d0\",\"channel_type\":0,\"count\":1}]}");
    assert(admin_metrics::statistics(db,"sample","useractivity",now,out));
    assert(out[..] == "{\"intervalMs\":86400000,\"items\":[{\"time_mark\":\"d1\",\"channel_type\":0,\"count\":2},{\"time_mark\":\"d0\",\"channel_type\":0,\"count\":1}]}");
    assert(ext_repo::query_connect_logs_json(db,"sample","userconnect","u2","s1",out));
    assert(out[..] == "{\"items\":[]}");
    assert(ext_repo::query_connect_logs_json(db,"sample","userconnect","u1","s1",out));
    assert(find(out[..],"\"session\":\"s1\"") >= 0 && find(out[..],"\"session\":\"s2\"") < 0);
    assert(kboot_orm::db_exec(db,str(
        "INSERT INTO messages(app_key,conver_id,channel_type,msg_id,msg_seq,sender_id,target_id,msg_type,msg_content,msg_time) VALUES ",
        "('sample','c',1,'a',1,'u1','u2','kchat:text','private',86400000),",
        "('sample','c',1,'b',2,'u1','u2','kchat:text','private',86399990),",
        "('sample','c',1,'c',3,'u1','u2','kchat:text','old',1),",
        "('sample','c',1,'d',4,'u1','u2','kchat:sys','hidden',86400000)")).is_ok());
    assert(admin_metrics::statistics(db,"sample","msgrealtime",now,out));
    assert(out[..] == "{\"intervalMs\":60000,\"items\":[{\"time_mark\":\"m1440\",\"channel_type\":1,\"count\":1},{\"time_mark\":\"m1439\",\"channel_type\":1,\"count\":1}]}");
    assert(admin_metrics::statistics(db,"sample","msg",now,out));
    assert(out[..] == "{\"intervalMs\":86400000,\"items\":[{\"time_mark\":\"d1\",\"channel_type\":1,\"count\":1},{\"time_mark\":\"d0\",\"channel_type\":1,\"count\":2}]}");
    assert(!admin_metrics::statistics(db,"sample","unknown",now,out));
    assert(kboot_orm::db_exec(db,"DROP TABLE connect_logs").is_ok());
    assert(!admin_metrics::statistics(db,"sample","connect",now,out));
    assert(!ext_repo::query_connect_logs_json(db,"sample","userconnect","","",out));
    print("KChat observability passed UTC buckets, distinct users, process samples, errors and tenant filters\n");
}
