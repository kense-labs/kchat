// Inject all HTTP traffic, including broker presence checks. Only synthetic
// sessions and notification targets are created in the temporary database.
namespace push_test;

import std;
import os;
import http.client;
import kboot_orm;
import kboot_ddd;
import server.domain.types;
import server.domain.push_delivery;
import server.infrastructure.schema;
import server.infrastructure.chat_repo;
import server.infrastructure.push_tokens;
import server.infrastructure.push_outbox;
import server.infrastructure.fcm;
import server.interfaces.push_broker;

const REGISTRATION = "abcDEF012345abcDEF012345";
const FCM_PATH = "/v1/projects/kchat-fixture/messages:send";
const PRESENCE_PATH = "/kchat/internal/session-status";

fn scalar(db: const kboot_orm::Db&, sql: const u8[:]) -> i64 {
    let st,e = kboot_orm::db_prepare(db,sql);
    assert(e.is_ok());
    defer kboot_orm::sqlite_finalize(st);
    assert(kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW);
    return kboot_orm::sqlite_col_int(st,0);
}

fn send(db: const kboot_orm::Db&, id: const u8[:], group: bool = false) -> bool {
    var recipients: u8[>..] = [];
    var result_msg = types::SentMsgResult { .. };
    return chat_repo::send_message(db,"kchat","alice",if group { "room" } else { "bob" },
        if group { 2 } else { 1 },types::MSG_TEXT,"private body",3,id,id,"",recipients,result_msg);
}

fn adapter(path: const u8[:]) {
    assert(!fcm::enabled());
    assert(!push_delivery::valid_token("") && !push_delivery::valid_token("a\r\nb"));
    assert(fcm::retry_after_ms("Retry-After: 120\r\n") == 120000);
    assert(fcm::retry_after_ms("HTTP/1.1 503\r\nretry-after: 150000\r\n") == push_delivery::DAY_MS);
    assert(push_delivery::backoff_ms(1,true) == 60000);
    assert(setenv("KCHAT_FCM_PROJECT_ID","kchat-fixture") && setenv("KCHAT_FCM_ACCESS_TOKEN_FILE",path));
    assert(write_file_atomic(path,"first-test-value\n"));
    var req = http::Request { .. };
    assert(fcm::build_request("test-device",12,REGISTRATION,push_delivery::DIRECT,req));
    assert(req.url[..] == "https://fcm.googleapis.com/v1/projects/kchat-fixture/messages:send");
    assert(req.method[..] == "POST" && !req.allow_private && !req.follow_redirects && req.verify_tls);
    assert(find(req.headers[..],"Authorization: Bearer first-test-value\r\n") >= 0);
    assert(req.body[..] == "{\"message\":{\"token\":\"test-device\",\"data\":{\"kind\":\"message\",\"notificationId\":\"12\",\"registrationId\":\"abcDEF012345abcDEF012345\",\"audience\":\"direct\"},\"android\":{\"priority\":\"HIGH\"}}}");
    assert(!fcm::build_request("test-device",12,"",push_delivery::DIRECT,req));
    assert(!fcm::build_request("test-device",12,"abcDEF012345abcDEF01234!",push_delivery::GROUP,req));
    assert(!fcm::build_request("test-device",12,REGISTRATION,0,req));
    assert(fcm::build_request("test-device",12,REGISTRATION,push_delivery::MENTION,req) &&
           find(req.body[..],"\"audience\":\"mention\"") > 0);
    assert(fcm::build_request("test-device",12,REGISTRATION,push_delivery::GROUP,req) &&
           find(req.body[..],"\"audience\":\"group\"") > 0);
    assert(push_delivery::mentions_recipient("{\"mention_all\" : true}","bob"));
    assert(push_delivery::mentions_recipient("{\"mention_ids\":[\"bobby\",\"bob\"]}","bob"));
    assert(push_delivery::mentions_recipient("{\"mention_uids\":[\"bob\"]}","bob"));
    assert(!push_delivery::mentions_recipient("{\"mention_ids\":[\"bobby\"]}","bob"));
    assert(!push_delivery::mentions_recipient("{\"text\":\"mention_all\",\"mention_ids\":[]}","bob"));
    assert(!push_delivery::mentions_recipient("{\"mention_all\":true","bob"));
    assert(write_file_atomic(path,"rotated-test-value\n") && fcm::build_request("test-device",12,REGISTRATION,push_delivery::DIRECT,req));
    assert(find(req.headers[..],"Bearer rotated-test-value\r\n") >= 0);
    assert(write_file_atomic(path,"invalid value") && !fcm::build_request("test-device",12,REGISTRATION,push_delivery::DIRECT,req));
    assert(setenv("KCHAT_PUSH_TEST","isolated") && setenv("KCHAT_FCM_TEST_PORT","50000"));
    assert(!fcm::enabled());
    assert(unsetenv("KCHAT_FCM_ACCESS_TOKEN_FILE") && fcm::enabled());
}

fn rollback_and_retry(db: const kboot_orm::Db&, now: i64) {
    var registration: u8[>..] = [];
    assert(kboot_orm::db_exec(db,"CREATE TRIGGER reject_push BEFORE INSERT ON push_outbox BEGIN SELECT RAISE(ABORT,'test'); END").is_ok());
    assert(!send(db,"retry"));
    assert(scalar(db,"SELECT COUNT(*) FROM messages WHERE msg_id='retry'") == 0);
    assert(kboot_orm::db_exec(db,"DROP TRIGGER reject_push").is_ok());
    assert(send(db,"retry") && send(db,"retry"));
    assert(push_outbox::enqueue(db,"kchat","retry",now));
    assert(scalar(db,"SELECT COUNT(*) FROM push_outbox") == 1);
    assert(push_tokens::register(db,"kchat","bob","phone","android","device",registration));
    var failed = http::Loopback { .. };
    http::loopback_route(failed,"POST",PRESENCE_PATH,200,"application/json","{\"online\":false}");
    http::loopback_route(failed,"POST",FCM_PATH,503,"application/json","{}");
    provide { Net = failed } {
        push_broker::poll(db,9003,now);
        push_broker::poll(db,9003,now+9999);
    }
    assert(failed.hits == 2);
    assert(scalar(db,"SELECT next_attempt_ms FROM push_outbox WHERE attempts=1 AND status=0 AND last_error='http_503'") == now+10000);
    var ok = http::Loopback { .. };
    http::loopback_route(ok,"POST",PRESENCE_PATH,200,"application/json","{\"online\":false}");
    http::loopback_route(ok,"POST",FCM_PATH,200,"application/json","{\"name\":\"projects/kchat-fixture/messages/1\"}");
    provide { Net = ok } {
        push_broker::poll(db,9003,now+10000);
        push_broker::poll(db,9003,now+20000);
    }
    assert(ok.hits == 2 && scalar(db,"SELECT status FROM push_outbox WHERE attempts=2 AND last_error=''") == 2);
    assert(send(db,"dead"));
    provide { Net = failed } {
        for i in 6 { push_broker::poll(db,9003,now+i*100000); }
    }
    assert(scalar(db,"SELECT status FROM push_outbox WHERE attempts=5 AND msg_id='dead'") == 3);
}

fn sessions(db: const kboot_orm::Db&, now: i64) {
    var registration: u8[>..] = [];
    var online = http::Loopback { .. };
    http::loopback_route(online,"POST",PRESENCE_PATH,200,"application/json","{\"online\":true}");
    assert(send(db,"online"));
    provide { Net = online } { push_broker::poll(db,9003,now); }
    assert(online.hits == 1 && scalar(db,"SELECT status FROM push_outbox WHERE msg_id='online'") == 4);
    assert(send(db,"rotated"));
    assert(push_tokens::register(db,"kchat","bob","phone","android","rotated",registration));
    assert(push_delivery::valid_registration(registration[..]));
    var initial: u8[..24] = "";
    initial.append(registration[..]);
    assert(send(db,"unbound"));
    assert(push_tokens::unbind(db,"kchat","bob","phone"));
    assert(push_tokens::register(db,"kchat","bob","phone","android","rotated",registration));
    assert(push_delivery::valid_registration(registration[..]) && registration[..] != initial[..]);
    assert(send(db,"muted"));
    assert(kboot_orm::db_exec(db,"UPDATE conversations SET undisturb_type=1 WHERE user_id='bob'").is_ok());
    assert(send(db,"muted_before"));
    assert(scalar(db,"SELECT COUNT(*) FROM push_outbox WHERE msg_id='muted_before'") == 0);
    var offline = http::Loopback { .. };
    http::loopback_route(offline,"POST",PRESENCE_PATH,200,"application/json","{\"online\":false}");
    provide { Net = offline } { push_broker::poll(db,9003,now); }
    assert(offline.hits == 3 && scalar(db,"SELECT COUNT(*) FROM push_outbox WHERE status=4") == 4);
    assert(kboot_orm::db_exec(db,"UPDATE conversations SET undisturb_type=0").is_ok());
    assert(send(db,"revoked"));
    assert(chat_repo::revoke_user_session(db,"kchat","bob","phone","",false));
    assert(!push_tokens::register(db,"kchat","bob","phone","android","device",registration));
    provide { Net = offline } { push_broker::poll(db,9003,now); }
    assert(registration.len == 0);
    assert(scalar(db,"SELECT status FROM push_outbox WHERE msg_id='revoked'") == 4);
    assert(send(db,"no_session"));
    assert(scalar(db,"SELECT COUNT(*) FROM push_outbox WHERE msg_id='no_session'") == 0);
    push_tokens::clear_revoked(db,"kchat","bob");
    assert(scalar(db,"SELECT COUNT(*) FROM push_tokens") == 0);
}

fn recovery(db: const kboot_orm::Db&, now: i64) {
    var registration: u8[>..] = [];
    assert(chat_repo::create_session(db,"kchat","tablet","bob","test","ios","","test",now,now+86400000));
    assert(chat_repo::create_session(db,"kchat","other","alice","test","ios","","test",now,now+86400000));
    assert(push_tokens::register(db,"kchat","alice","other","ios","shared",registration));
    assert(push_tokens::register(db,"kchat","bob","tablet","ios","shared",registration));
    assert(scalar(db,"SELECT COUNT(*) FROM push_tokens") == 1);
    assert(kboot_orm::db_exec(db,"INSERT INTO group_members(app_key,group_id,member_id,created_time,updated_time) VALUES('kchat','room','bob',1,1)").is_ok());
    assert(send(db,"group",true));
    let id = scalar(db,"SELECT id FROM push_outbox WHERE msg_id='group'");
    var first = push_outbox::Claim { .. };
    var second = push_outbox::Claim { .. };
    assert(push_outbox::claim(db,id,now,first));
    assert(!push_outbox::claim(db,id,now+29999,second));
    assert(!push_outbox::finish(db,first,2,now+30000,now+30000,""));
    assert(push_outbox::claim(db,id,now+30000,second) && second.attempt == 2);
    assert(!push_outbox::finish(db,first,2,now+30001,now+30001,""));
    var gone = http::Loopback { .. };
    http::loopback_route(gone,"POST",PRESENCE_PATH,200,"application/json","{\"online\":false}");
    http::loopback_route(gone,"POST",FCM_PATH,404,"application/json","{\"error\":{\"details\":[{\"errorCode\":\"UNREGISTERED\"}]}}");
    provide { Net = gone } { push_broker::dispatch(db,9003,second,now+30001); }
    assert(gone.hits == 2 && scalar(db,"SELECT status FROM push_outbox WHERE msg_id='group' AND last_error='unregistered'") == 3);
    assert(scalar(db,"SELECT COUNT(*) FROM push_tokens") == 0);

    assert(push_tokens::register(db,"kchat","bob","tablet","ios","fresh",registration));
    assert(send(db,"presence"));
    var unknown = http::Loopback { .. };
    http::loopback_route(unknown,"POST",PRESENCE_PATH,503,"application/json","{}");
    provide { Net = unknown } { push_broker::poll(db,9003,now); }
    let pending = scalar(db,"SELECT id FROM push_outbox WHERE msg_id='presence' AND status=0 AND attempts=1 AND last_error='recipient_unavailable'");
    assert(unknown.hits == 1);
    // A worker that repeatedly expires must still stop at the fifth claim.
    for i in 4 {
        assert(push_outbox::claim(db,pending,now+10000+i*30000,first));
    }
    assert(!push_outbox::claim(db,pending,now+130000,second));
    assert(scalar(db,"SELECT status FROM push_outbox WHERE msg_id='presence' AND attempts=5 AND last_error='lease_expired'") == 3);
}

fn run() {
    var registration: u8[>..] = [];
    let _ = unsetenv("KCHAT_FCM_PROJECT_ID");
    let _ = unsetenv("KCHAT_FCM_TEST_PORT");
    let _ = unsetenv("KCHAT_FCM_ACCESS_TOKEN_FILE");
    var root: u8[>..] = [];
    assert(create_temp_dir("kchat-notifications-",root));
    defer remove_dir_all(root[..]);
    var db,e = kboot_orm::db_open_sqlite(":memory:");
    assert(e.is_ok());
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok() && schema::migrate_all(db).is_ok());
    let now = kboot_ddd::now_ms();
    assert(chat_repo::create_session(db,"kchat","phone","bob","test","android","","test",now,now+86400000));
    assert(push_tokens::register(db,"kchat","bob","phone","android","device",registration));
    assert(send(db,"unconfigured") && scalar(db,"SELECT COUNT(*) FROM push_outbox") == 0);
    adapter(str(root[..],"/test-token"));
    rollback_and_retry(db,now+10000);
    sessions(db,now+10000);
    recovery(db,now+10000);
    print("KChat push passed transaction, sessions, HTTP v1, retry, suppression and recovery\n");
}
