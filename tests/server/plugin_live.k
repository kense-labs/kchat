// Invoked by scripts/test_plugin_dispatch.py against its temporary gateway.
namespace plugin_live;

import std;
import os;
import time;
import tests.live_wallet;
import src.domain.message;
import src.infrastructure.api_client;
import src.infrastructure.ws_client;

fn await_event(ws: ws_client::WsClient&, kind: i32, expected: const u8[:], ack: ws_client::WsEvent&) -> bool {
    var events: ws_client::WsEvent[>..] = [];
    let start = ws_client::mono_ms();
    while ws_client::mono_ms() - start < 10000 {
        if !ws_client::poll(ws,50,events) { return false; }
        for event in events {
            if event.kind == ws_client::EV_DISCONNECTED { return false; }
            if event.kind != kind { continue; }
            ack = event;
            if event.code != 0 { return false; }
            if kind == ws_client::EV_CONNECTED { return event.user_id[..] == expected; }
            return kind == ws_client::EV_PUBLISH_ACK && event.client_uid[..] == expected;
        }
    }
    return false;
}

fn publish(api: const api_client::ApiClient&, ws: ws_client::WsClient&, group: const u8[:],
           enabled: bool, uid: const u8[:], text: const u8[:]) {
    var err: u8[>..] = [];
    var body: u8[>..] = [];
    let binding = str("{\"plugin_id\":\"kense.fixture\",\"channel_type\":2,\"channel_id\":\"",group,
                      "\",\"enabled\":",if enabled { "true" } else { "false" },"}");
    assert(api_client::post_envelope(api,"/kchat/v1/plugins/bind",binding[..],body,err));
    var ack = ws_client::WsEvent { .. };
    var payload: u8[>..] = [];
    message::build_text_payload(text,false,"","",false,payload);
    assert(ws_client::publish(ws,"g_msg",group,message::MSG_TEXT,payload[..],3,uid));
    assert(await_event(ws,ws_client::EV_PUBLISH_ACK,uid,ack));
    assert(ack.msg_id.len > 0);
    if enabled {
        let original_id = ack.msg_id;
        assert(ws_client::publish(ws,"g_msg",group,message::MSG_TEXT,payload[..],3,uid));
        assert(await_event(ws,ws_client::EV_PUBLISH_ACK,uid,ack));
        assert(ack.msg_id[..] == original_id[..]);
    }
}

fn run() {
    var flag: u8[>..] = [];
    var server: u8[>..] = [];
    assert(env("KCHAT_PLUGIN_LIVE",flag) && flag[..] == "isolated");
    assert(env("KCHAT_SERVER_URL",server) && server[..] == "http://127.0.0.1:9000");
    var err: u8[>..] = [];
    var priv: u8[>..] = [];
    var addr: u8[>..] = [];
    let base_api = api_client::make_client(server[..],"kchat","");
    live_wallet::make_test_privkey(time::wall_ns()/1000000,"dispatch",priv,addr);
    var auth = api_client::AuthResult { .. };
    assert(live_wallet::wallet_login_e2e(base_api,priv[..],addr[..],auth,err));
    let api = api_client::make_client(server[..],"kchat",auth.authorization[..]);
    var members: api_client::StrItem[>..] = [];
    members.push(api_client::make_str_item(auth.user_id[..]));
    var grp = api_client::GroupItem { .. };
    assert(api_client::create_group(api,"Dispatch",members[..],grp,err));
    var nav: api_client::StrItem[>..] = [];
    assert(api_client::navigator_servers(api,auth.kchat_token[..],nav,err) && nav.len > 0);
    var ws = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws);
    assert(ws_client::connect(ws,nav[0].val[..],"kchat",auth.kchat_token[..],"dispatch",err));
    var ack = ws_client::WsEvent { .. };
    assert(await_event(ws,ws_client::EV_CONNECTED,auth.user_id[..],ack));
    publish(api,ws,grp.group_id[..],false,"disabled","/plugin kense.fixture");
    publish(api,ws,grp.group_id[..],true,"enabled","/plugin kense.fixture");
    var observe: u8[>..] = [];
    if env("KCHAT_OBSERVABILITY_LIVE",observe) && observe[..] == "isolated" {
        // The admin statistics test expects a second connection for the same account.
        var other = ws_client::WsClient { .. };
        defer ws_client::disconnect(other);
        assert(ws_client::connect(other,nav[0].val[..],"kchat",auth.kchat_token[..],"another-device",err));
        assert(await_event(other,ws_client::EV_CONNECTED,auth.user_id[..],ack));
    }
}
