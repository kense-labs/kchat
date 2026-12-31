// Disposable gateway and database supplied by scripts/test_push_delivery.py.
namespace push_live;

import std;
import os;
import time;
import kboot_orm;
import tests.live_wallet;
import tests.server.plugin_live;
import src.application.chat_state;
import src.application.mobile_push;
import src.domain.message;
import src.domain.push_registration;
import src.domain.translator;
import src.infrastructure.api_client;
import src.infrastructure.async_net;
import src.infrastructure.push_host;
import src.infrastructure.updater;
import src.infrastructure.ws_client;

fn count(db: const kboot_orm::Db&, sql: const u8[:]) -> i64 {
    let st,e = kboot_orm::db_prepare(db,sql);
    assert(e.is_ok());
    defer kboot_orm::sqlite_finalize(st);
    assert(kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW);
    return kboot_orm::sqlite_col_int(st,0);
}

fn wait_state(db: const kboot_orm::Db&, uid: const u8[:], status: i32, attempts: i32) {
    let sql = str("SELECT COUNT(*) FROM push_outbox o JOIN messages m ON m.app_key=o.app_key AND m.msg_id=o.msg_id WHERE m.client_uid='",
                  uid,"' AND o.status=",status," AND o.attempts=",attempts);
    let start = ws_client::mono_ms();
    while ws_client::mono_ms() - start < 20000 {
        if count(db,sql[..]) == 1 { return; }
        sleep_ms(100);
    }
    print("Missing push state for ",uid," status ",status," after ",attempts," attempts\n");
    assert(false);
}

fn publish(ws: ws_client::WsClient&, user: const u8[:], uid: const u8[:]) {
    var ack = ws_client::WsEvent { .. };
    var payload: u8[>..] = [];
    message::build_text_payload("Private message for the test recipient",false,"","",false,payload);
    assert(ws_client::publish(ws,"p_msg",user,message::MSG_TEXT,payload[..],3,uid));
    assert(plugin_live::await_event(ws,ws_client::EV_PUBLISH_ACK,uid,ack));
}

fn publish_group(ws: ws_client::WsClient&, group: const u8[:], uid: const u8[:], payload: const u8[:]) {
    var ack = ws_client::WsEvent { .. };
    assert(ws_client::publish(ws,"g_msg",group,message::MSG_TEXT,payload,3,uid));
    assert(plugin_live::await_event(ws,ws_client::EV_PUBLISH_ACK,uid,ack) && ack.msg_id.len > 0);
}

fn connect(api: const api_client::ApiClient&, auth: const api_client::AuthResult&, ws: ws_client::WsClient&) {
    var err: u8[>..] = [];
    var nav: api_client::StrItem[>..] = [];
    assert(api_client::navigator_servers(api,auth.kchat_token[..],nav,err) && nav.len > 0);
    assert(ws_client::connect(ws,nav[0].val[..],"kchat",auth.kchat_token[..],"push-test",err));
    var ack = ws_client::WsEvent { .. };
    assert(plugin_live::await_event(ws,ws_client::EV_CONNECTED,auth.user_id[..],ack));
}

fn await_binding(reg: push_registration::Registration&, dir: const u8[:], st: const chat_state::KChatState&,
                 worker: async_net::Worker&, binding: bool) -> bool {
    mobile_push::pump(reg,dir,st,worker,ws_client::mono_ms());
    if reg.request <= 0 || reg.request != worker.push_seq || (reg.pending.len > 0) != binding { return false; }
    var reply = async_net::NetResp { .. };
    while !async_net::poll(worker,reply) {
        if ws_client::mono_ms() >= reg.deadline_ms { return false; }
        sleep_ms(10);
    }
    if reply.kind != async_net::RESP_PUSH_TOKEN || !reply.done || !reply.ok ||
       reply.seq != reg.request || reply.auth_seq != worker.auth_seq { return false; }
    if binding {
        if !push_registration::valid_registration_id(reply.registration_id[..]) { return false; }
    } else if reply.registration_id.len != 0 { return false; }
    mobile_push::receive(reg,dir,st,worker.auth_seq,reply,ws_client::mono_ms());
    return reg.request == 0 && !reg.needs_delete && reg.bound == binding &&
           reg.registration_id[..] == reply.registration_id[..];
}

fn stored_binding(db: const kboot_orm::Db&, session: const chat_state::Session&,
                  token: const u8[:], registration: const u8[:]) -> bool {
    var digest: u8[>..] = [];
    updater::compute_sha256_hex(token,digest);
    let query,e = kboot_orm::db_prepare(db,
        "SELECT COUNT(*) FROM push_tokens WHERE app_key=? AND user_id=? AND token_digest=? AND registration_id=? AND platform='android' AND push_channel='fcm' AND push_switch=1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(query);
    return kboot_orm::sqlite_bind_text(query,1,session.app_key[..]) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(query,2,session.user_id[..]) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(query,3,digest[..]) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_bind_text(query,4,registration) == kboot_orm::SQLITE_OK &&
           kboot_orm::sqlite_step(query) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_col_int(query,0) == 1;
}

fn host_disabled(dir: const u8[:]) -> bool {
    var value: u8[>..] = [];
    return push_host::read(dir,"bound",1,value) && value[..] == "0" &&
           push_host::read(dir,"consent",1,value) && value[..] == "0" &&
           !push_host::read(dir,"registration",24,value) && !push_host::read(dir,"owner",64,value);
}

// Only the Android token source is simulated. No message is published while
// this registration exists. Unwind the worker and private files before asserting.
fn mobile_binding(db: const kboot_orm::Db&, phone: const api_client::ApiClient&, auth: const api_client::AuthResult&) -> bool {
    var dir: u8[>..] = [];
    if !os::create_temp_dir("kchat-push-host-",dir) { return false; }
    defer { let _ = os::remove_dir_all(dir[..]); }
    var worker = async_net::Worker { auth_seq: 1, .. };
    async_net::start(worker,dir[..]);
    defer async_net::stop(worker);
    var st = chat_state::KChatState { .. };
    st.session = chat_state::Session { active:true, server_url:phone.base_url, org_id:"100001",
        app_key:phone.app_key, user_id:auth.user_id, authorization:auth.authorization, .. };
    // Push receipts must leave the composer's pending translation routable.
    st.in_composer.append("A pending draft");
    if !chat_state::open_draft_translation(st) || st.draft_tr_target != translator::TARGET_ZH { return false; }
    var draft_key: u8[>..] = [];
    translator::format_draft_key(st.draft_tr_seq,draft_key);
    var reg = push_registration::Registration { .. };
    if !push_host::write(dir[..],"available","1") { return false; }
    mobile_push::pump(reg,dir[..],st,worker,ws_client::mono_ms());
    if !reg.available || reg.enabled || reg.request != 0 || !mobile_push::toggle(reg,dir[..]) { return false; }
    let token = str("fixture-",time::monotonic_ns());
    if !push_host::write(dir[..],"token",token[..]) || !push_host::write(dir[..],"status","ready") ||
       !await_binding(reg,dir[..],st,worker,true) { return false; }
    var registration: u8[>..] = [];
    if !push_host::flag(dir[..],"bound") || !push_host::read(dir[..],"registration",24,registration) ||
       registration[..] != reg.registration_id[..] ||
       !stored_binding(db,st.session,token[..],registration[..]) { return false; }
    if !mobile_push::toggle(reg,dir[..]) || reg.enabled || reg.bound || !reg.needs_delete ||
       !host_disabled(dir[..]) { return false; }
    if !await_binding(reg,dir[..],st,worker,false) || !host_disabled(dir[..]) { return false; }
    return st.draft_tr_pending && st.in_composer[..] == "A pending draft" &&
           chat_state::apply_draft_translation_result(st,translator::parse_draft_seq(draft_key[..]),true,"待处理草稿","");
}

fn run() {
    var flag: u8[>..] = [];
    var server: u8[>..] = [];
    var db_url: u8[>..] = [];
    assert(env("KCHAT_PUSH_TEST",flag) && flag[..] == "isolated");
    assert(env("KCHAT_SERVER_URL",server) && server[..] == "http://127.0.0.1:9000");
    assert(env("KCHAT_DATABASE_URL",db_url) && (starts_with(db_url[..],"/tmp/kchat-push-") ||
        (starts_with(db_url[..],"postgresql://kchat_directory:") && find(db_url[..],"@127.0.0.1:") > 0)));
    var db,e = kboot_orm::db_open_url(db_url[..]);
    assert(e.is_ok());
    defer kboot_orm::db_close(db);
    let base = api_client::make_client(server[..],"kchat","");
    let now = time::wall_ns()/1000000;
    var err: u8[>..] = [];
    var priv: u8[>..] = [];
    var addr: u8[>..] = [];
    live_wallet::make_test_privkey(now,"push-sender",priv,addr);
    var sender = api_client::AuthResult { .. };
    assert(live_wallet::wallet_login_e2e(base,priv[..],addr[..],sender,err));
    let sender_api = api_client::make_client(server[..],"kchat",sender.authorization[..]);
    var ws = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws);
    connect(sender_api,sender,ws);

    live_wallet::make_test_privkey(now,"push-receiver",priv,addr);
    var receiver = api_client::AuthResult { .. };
    assert(live_wallet::wallet_login_e2e(base,priv[..],addr[..],receiver,err));
    let device = api_client::make_client(server[..],"kchat",receiver.authorization[..]);
    var registration_id: u8[..24] = "";
    assert(api_client::update_push_token(device,"unbound",registration_id,err) && registration_id.len == 24);
    assert(api_client::update_push_token(device,"",registration_id,err) && registration_id.len == 0);
    publish(ws,receiver.user_id[..],"unbound");
    assert(count(db,"SELECT COUNT(*) FROM push_outbox") == 0);

    assert(api_client::update_push_token(device,"online",registration_id,err));
    var active = ws_client::WsClient { .. };
    defer ws_client::disconnect(active);
    connect(device,receiver,active);
    publish(ws,receiver.user_id[..],"connected");
    wait_state(db,"connected",4,1);
    assert(api_client::update_push_token(device,"",registration_id,err) && registration_id.len == 0);

    // The same account remains online in another session.
    var offline = api_client::AuthResult { .. };
    assert(live_wallet::wallet_login_e2e(base,priv[..],addr[..],offline,err));
    let phone = api_client::make_client(server[..],"kchat",offline.authorization[..]);
    assert(count(db,"SELECT COUNT(*) FROM push_tokens") == 0);
    assert(mobile_binding(db,phone,offline));
    assert(count(db,"SELECT COUNT(*) FROM push_tokens") == 0);
    assert(api_client::update_push_token(phone,"retry",registration_id,err));
    let retry_id = registration_id;
    assert(api_client::update_push_token(phone,"retry",registration_id,err));
    assert(registration_id.len == 24 && registration_id[..] == retry_id[..]);
    publish(ws,receiver.user_id[..],"replayed");
    publish(ws,receiver.user_id[..],"replayed");
    wait_state(db,"replayed",2,2);

    var members: api_client::StrItem[>..] = [];
    members.push(api_client::make_str_item(sender.user_id[..]));
    members.push(api_client::make_str_item(receiver.user_id[..]));
    var group = api_client::GroupItem { .. };
    assert(api_client::create_group(sender_api,"Notifications",members[..],group,err));
    // Do not read between notifications. An older mention must not turn an
    // ordinary group message into a mention, or vice versa.
    publish_group(ws,group.group_id[..],"targeted",str("{\"text\":\"private\",\"mention_ids\":[\"",receiver.user_id[..],"\"]}"));
    wait_state(db,"targeted",2,1);
    publish_group(ws,group.group_id[..],"ordinary",str("{\"text\":\"private\",\"mention_ids\":[\"",sender.user_id[..],"\"]}"));
    wait_state(db,"ordinary",2,1);
    publish_group(ws,group.group_id[..],"broadcast","{\"text\":\"private\",\"mention_all\":true}");
    wait_state(db,"broadcast",2,1);

    assert(api_client::update_push_token(phone,"logout",registration_id,err));
    assert(registration_id.len == 24 && registration_id[..] != retry_id[..]);
    publish(ws,receiver.user_id[..],"logout");
    wait_state(db,"logout",0,1);
    assert(api_client::logout_server(phone,err));
    publish(ws,receiver.user_id[..],"after-logout");

    assert(live_wallet::wallet_login_e2e(base,priv[..],addr[..],offline,err));
    let tablet = api_client::make_client(server[..],"kchat",offline.authorization[..]);
    assert(api_client::update_push_token(tablet,"revoke",registration_id,err));
    publish(ws,receiver.user_id[..],"revoked");
    wait_state(db,"revoked",0,1);
    assert(api_client::revoke_session(device,"",true,err));
    publish(ws,receiver.user_id[..],"after-revoke");
    wait_state(db,"logout",4,2);
    wait_state(db,"revoked",4,2);
    assert(count(db,"SELECT COUNT(*) FROM push_outbox") == 7);
    assert(count(db,"SELECT COUNT(*) FROM push_tokens") == 0);
}
