// Isolated SQLite outbox and injected HTTP responses. No gateway is required.
namespace plugin_test;

import std;
import server.domain.plugin_card;
import os;
import http.client;
import kboot_orm;
import kboot_ddd;
import server.domain.types;
import server.domain.plugin_delivery;
import server.infrastructure.schema;
import server.infrastructure.ext_repo;
import server.infrastructure.plugin_outbox;
import server.infrastructure.chat_repo;
import server.interfaces.plugin_broker;

fn scalar(db: const kboot_orm::Db&, sql: const u8[:]) -> i64 {
    let st, err = kboot_orm::db_prepare(db,sql);
    assert(err.is_ok());
    defer kboot_orm::sqlite_finalize(st);
    assert(kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW);
    return kboot_orm::sqlite_col_int(st,0);
}

fn enqueue(db: const kboot_orm::Db&, id: const u8[:], channel: const u8[:], kind: i32) {
    ext_repo::enqueue_matching_plugin_events(db,"kchat",id,"alice",channel,kind,types::MSG_TEXT,"{\"content\":\"/plugin kense.fixture\"}");
}

fn bindings(db: const kboot_orm::Db&) {
    assert(!plugin_card::valid_id("k..notes") && !plugin_card::valid_id("notes.") && !plugin_card::valid_id("0name"));
    assert(plugin_card::valid("{\"v\":1,\"pluginId\":\"kense.fixture\",\"cardType\":\"note\",\"title\":\"Review notes\"}"));
    assert(!plugin_card::valid("{\"v\":1,\"title\":\"Incomplete\"}"));
    let plugin = "kense.fixture";
    assert(ext_repo::upsert_plugin(db,"kchat",plugin,"Fixture","http://127.0.0.1:1","{}",true,"test-bot"));
    assert(ext_repo::set_plugin_binding(db,"other",plugin,"room",2,false));
    assert(ext_repo::set_plugin_binding(db,"kchat",plugin,"room",1,false));
    ext_repo::enqueue_matching_plugin_events(db,"kchat","plain","alice","room",2,types::MSG_TEXT,"{\"content\":\"ordinary message\"}");
    ext_repo::enqueue_matching_plugin_events(db,"kchat","other","alice","room",2,types::MSG_TEXT,"{\"content\":\"/plugin other.fixture\"}");
    assert(scalar(db,"SELECT COUNT(*) FROM plugin_event_outbox") == 0);
    enqueue(db,"inherited","room",2);
    enqueue(db,"private","room",1);
    assert(scalar(db,"SELECT COUNT(*) FROM plugin_event_outbox WHERE msg_id='inherited'") == 1);
    assert(ext_repo::set_plugin_binding(db,"kchat",plugin,"room",2,false));
    enqueue(db,"blocked","room",2);
    assert(scalar(db,"SELECT COUNT(*) FROM plugin_event_outbox") == 1);
    var stats = plugin_broker::BrokerStats { .. };
    var lb = http::Loopback { .. };
    http::loopback_route(lb,"POST","/v1/events",200,"application/json","{\"cards\":[]}");
    provide { Net = lb } {
        plugin_broker::poll_outbox(db,0,kboot_ddd::now_ms()+100,stats);
    }
    assert(lb.hits == 0 && stats.delivered == 0 && stats.suppressed == 1);
    assert(scalar(db,"SELECT status FROM plugin_event_outbox") == plugin_delivery::SUPPRESSED);

    assert(ext_repo::set_plugin_binding(db,"kchat",plugin,"room",2,true));
    assert(ext_repo::toggle_plugin(db,"kchat",plugin,false));
    enqueue(db,"global_off","room",2);
    assert(ext_repo::toggle_plugin(db,"kchat",plugin,true));
    ext_repo::enqueue_matching_plugin_events(db,"kchat","echo","test-bot","room",2,types::MSG_TEXT,"{\"content\":\"/plugin kense.fixture\"}");
    ext_repo::enqueue_matching_plugin_events(db,"kchat","tag","alice","room",2,types::MSG_TEXT,"{\"content\":\"/plugin kense.fixture\"}");
    enqueue(db,"slash","room",2);
    assert(scalar(db,"SELECT COUNT(*) FROM plugin_event_outbox") == 3);
    assert(scalar(db,"SELECT COUNT(*) FROM plugin_event_outbox WHERE event_type='slash_cmd' AND msg_id='tag'") == 1);

    // Simulate losing a claim. No HTTP or stats update may follow a zero-row UPDATE.
    assert(kboot_orm::db_exec(db,"CREATE TRIGGER skipped BEFORE UPDATE ON plugin_event_outbox BEGIN SELECT RAISE(IGNORE); END").is_ok());
    provide { Net = lb } {
        plugin_broker::poll_outbox(db,0,kboot_ddd::now_ms()+100,stats);
    }
    assert(lb.hits == 0 && stats.delivered == 0 && stats.suppressed == 1);
    assert(kboot_orm::db_exec(db,"DROP TRIGGER skipped").is_ok());
    provide { Net = lb } {
        plugin_broker::poll_outbox(db,0,kboot_ddd::now_ms()+100,stats);
        plugin_broker::poll_outbox(db,0,kboot_ddd::now_ms()+200,stats);
    }
    assert(lb.hits == 2 && stats.delivered == 2 && stats.retried == 0);
    assert(scalar(db,"SELECT COUNT(*) FROM plugin_event_outbox WHERE status=2 AND attempts=0") == 2);
}

fn webhooks(db: const kboot_orm::Db&) {
    let config = "{\"event_sub_url\":\"http://127.0.0.1:1/hook\"}";
    assert(chat_repo::set_app_config(db,"kchat","event_sub_config",config));
    ext_repo::enqueue_webhook(db,"kchat","retry","alice","room",2,types::MSG_TEXT);
    let now = kboot_ddd::now_ms()+100000;
    var stats = plugin_broker::BrokerStats { .. };
    var unavailable = http::Loopback { .. };
    http::loopback_route(unavailable,"POST","/hook",503,"text/plain","service unavailable");
    provide { Net = unavailable } {
        plugin_broker::poll_outbox(db,0,now,stats);
        plugin_broker::poll_outbox(db,0,now+499,stats);
    }
    assert(unavailable.hits == 1 && stats.retried == 1 && stats.delivered == 0);
    assert(scalar(db,"SELECT next_attempt_ms FROM plugin_event_outbox WHERE msg_id='retry' AND status=0 AND attempts=1 AND last_error='http_503'") == now+500);
    var ok = http::Loopback { .. };
    http::loopback_route(ok,"POST","/hook",204,"application/json","");
    provide { Net = ok } {
        plugin_broker::poll_outbox(db,0,now+500,stats);
        plugin_broker::poll_outbox(db,0,now+501,stats);
    }
    assert(ok.hits == 1 && stats.delivered == 1 && stats.retried == 1);
    assert(scalar(db,"SELECT status FROM plugin_event_outbox WHERE msg_id='retry' AND attempts=1 AND last_error=''") == types::OUTBOX_DELIVERED);

    ext_repo::enqueue_webhook(db,"kchat","exhausted","alice","bob",1,types::MSG_TEXT);
    var rejected = http::Loopback { .. };
    http::loopback_route(rejected,"POST","/hook",401,"text/plain","denied");
    provide { Net = rejected } {
        for i in 6 {
            plugin_broker::poll_outbox(db,0,now+i*10000,stats);
        }
    }
    assert(rejected.hits == 5 && stats.dead == 1 && stats.delivered == 1 && stats.retried == 5);
    assert(scalar(db,"SELECT status FROM plugin_event_outbox WHERE msg_id='exhausted' AND attempts=5 AND last_error='http_401'") == types::OUTBOX_DEAD);

    ext_repo::enqueue_webhook(db,"kchat","disabled","alice","bob",1,types::MSG_TEXT);
    assert(chat_repo::set_app_config(db,"kchat","event_sub_config","{\"event_sub_url\":\"\"}"));
    ext_repo::enqueue_webhook(db,"kchat","skipped","alice","bob",1,types::MSG_TEXT);
    provide { Net = ok } {
        plugin_broker::poll_outbox(db,0,now+60000,stats);
    }
    assert(stats.suppressed == 1 && stats.delivered == 1);
    assert(scalar(db,"SELECT COUNT(*) FROM plugin_event_outbox WHERE msg_id='skipped'") == 0);
}

fn interrupt(path: const u8[:], now: i64) {
    var db,e = kboot_orm::db_open_sqlite(path);
    assert(e.is_ok());
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());
    assert(ext_repo::upsert_plugin(db,"kchat","kense.fixture","Test","http://127.0.0.1:1","{}",true,"test-bot"));
    enqueue(db,"restart","room",2);
    var first = plugin_outbox::Event { .. };
    let id = scalar(db,"SELECT id FROM plugin_event_outbox WHERE msg_id='restart'");
    assert(plugin_outbox::claim(db,id,now,first) && !first.reclaimed && !first.exhausted);
    // Close the DB without completing the claim, just like an interrupted broker.
}

fn recovery(path: const u8[:], now: i64) {
    var db,e = kboot_orm::db_open_sqlite(path);
    assert(e.is_ok());
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());
    let id = scalar(db,"SELECT id FROM plugin_event_outbox WHERE msg_id='restart'");
    var stats = plugin_broker::BrokerStats { .. };
    var lb = http::Loopback { .. };
    http::loopback_route(lb,"POST","/v1/events",200,"application/json","{}");
    provide { Net = lb } {
        plugin_broker::poll_outbox(db,0,now+29999,stats);
        assert(stats.delivered == 0 && stats.retried == 0);
        assert(!plugin_outbox::finish(db,id,now,now+30000,2,0,now+30000,""));
        plugin_broker::poll_outbox(db,0,now+30000,stats);
        plugin_broker::poll_outbox(db,0,now+60000,stats);
    }
    assert(lb.hits == 1 && stats.delivered == 1 && stats.retried == 1);
    assert(scalar(db,"SELECT attempts FROM plugin_event_outbox WHERE status=2 AND msg_id='restart'") == 1);

    enqueue(db,"expired","room",2);
    let stale = scalar(db,"SELECT id FROM plugin_event_outbox WHERE msg_id='expired'");
    var event = plugin_outbox::Event { .. };
    for i in 5 {
        let at = now+i*30000;
        assert(plugin_outbox::claim(db,stale,at,event));
        assert(!event.exhausted && event.attempts == i);
        if i > 0 {
            // Even a delayed completion using an older clock snapshot cannot
            // match the replacement's database lease.
            assert(!plugin_outbox::finish(db,stale,at-30000,at-1,2,0,at,""));
        }
        assert(!plugin_outbox::claim(db,stale,at+29999,event));
    }
    var never = http::Loopback { .. };
    provide { Net = never } {
        plugin_broker::poll_outbox(db,0,now+150000,stats);
        plugin_broker::poll_outbox(db,0,now+180000,stats);
    }
    assert(never.hits == 0 && stats.dead == 1);
    assert(scalar(db,"SELECT attempts FROM plugin_event_outbox WHERE status=3 AND msg_id='expired' AND last_error='lease_expired'") == 5);
}

fn run() {
    assert(!plugin_delivery::accepted(false,200) && !plugin_delivery::accepted(true,199));
    assert(plugin_delivery::accepted(true,200) && plugin_delivery::accepted(true,299));
    assert(!plugin_delivery::accepted(true,300));
    assert(plugin_delivery::deadline(9223372036854775800,500) == 9223372036854775807);
    var db, err = kboot_orm::db_open_sqlite(":memory:");
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());
    bindings(db);
    webhooks(db);
    var dir: u8[>..] = [];
    assert(create_temp_dir("kchat-plugin-",dir));
    defer remove_dir_all(dir[..]);
    let path = str(dir[..],"/events.db");
    let now = kboot_ddd::now_ms()+100000;
    interrupt(path[..],now);
    recovery(path[..],now);
    print("KChat plugin dispatch passed channel policy, lease recovery, stale acknowledgements, retry and dead letter\n");
}
