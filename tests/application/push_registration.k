namespace push_registration_test;

import std;
import os;
import channel;
import src.domain.push_registration;
import src.application.chat_state;
import src.application.mobile_push;
import src.infrastructure.push_host;
import src.infrastructure.async_net;
import src.infrastructure.api_client;

const ID: const u8[:] = "0123456789ABCDefghijklmn";
const ROTATED: const u8[:] = "ZYXWVUTSRQPONMLKJIHGFEDC";

fn check_reply() {
    var id: u8[..24] = "";
    var err: u8[>..] = [];
    let ok = "{\"code\":0,\"data\":{\"registrationId\":\"0123456789ABCDefghijklmn\"}}";
    assert(api_client::decode_push_reply(ok, true, id, err) && id[..] == ID && err.len == 0);
    for bad in ["", "{\"code\":0}", "{\"code\":0,\"registrationId\":\"0123456789ABCDefghijklmn\"}",
                "{\"code\":0,\"data\":{\"registrationId\":123}}",
                "{\"code\":0,\"data\":{\"registrationId\":\"0123456789ABCDefghijklm\"}}",
                "{\"code\":0,\"data\":{\"registrationId\":\"0123456789ABCDefghijklmno\"}}",
                "{\"code\":0,\"data\":{\"registrationId\":\"0123456789ABCDefghijklm_\"}}",
                "{\"code\":0,\"data\":{\"registrationId\":\"0123456789ABCDefghijklñ\"}}",
                "{\"code\":1,\"data\":{\"registrationId\":\"0123456789ABCDefghijklmn\"}}"] {
        id = "0123456789ABCDefghijklmn";
        var rejected: u8[>..] = [];
        assert(!api_client::decode_push_reply(bad, true, id, rejected) && id.len == 0 && rejected.len > 0);
    }
    for i in 24 {
        id = "0123456789ABCDefghijklmn";
        id[i] = '-';
        assert(!push_registration::valid_registration_id(id[..]));
    }
    assert(api_client::decode_push_reply("{\"code\":0}", false, id, err) && id.len == 0 && err.len == 0);
    assert(!api_client::decode_push_reply("{\"code\":1}", false, id, err));
}

fn run() {
    check_reply();
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-push-", dir));
    defer { let _ = os::remove_dir_all(dir[..]); };
    var st = chat_state::KChatState { .. };
    st.session = chat_state::Session { active: true, server_url: "https://one.test", user_id: "me",
        org_id: "100001", app_key: "test", authorization: "local-fixture", .. };
    let ch = channel::open<async_net::NetReq>(8);
    defer channel::release<async_net::NetReq>(ch);
    var worker = async_net::Worker { started: true, req_ch: ch, auth_seq: 7, .. };
    var reg = push_registration::Registration { .. };
    var value: u8[>..] = [];
    assert(mobile_push::sync_alert(dir[..], false, true, true));
    assert(push_host::flag(dir[..], "mention_only") && push_host::read(dir[..],"alert",1,value) && value[..] == "0");
    assert(mobile_push::sync_alert(dir[..], true, false, false));
    assert(push_host::read(dir[..],"mention_only",1,value) && value[..] == "0");
    assert(push_host::read(dir[..],"alert",1,value) && value[..] == "2");
    mobile_push::pump(reg, dir[..], st, worker, 100);
    assert(!reg.available && !mobile_push::toggle(reg, dir[..]));
    assert(push_host::write(dir[..],"available","1"));
    mobile_push::pump(reg, dir[..], st, worker, 31000);
    assert(reg.available && !reg.enabled && reg.request == 0);
    assert(mobile_push::toggle(reg, dir[..]) && reg.enabled);
    assert(push_host::write(dir[..],"status","denied"));
    mobile_push::pump(reg, dir[..], st, worker, 32000);
    assert(!reg.bound && reg.request == 0);
    assert(push_host::write(dir[..],"status","ready"));
    assert(push_host::write(dir[..],"token","test-notification-token"));
    mobile_push::pump(reg, dir[..], st, worker, 36000);
    let item, status = channel::try_recv<async_net::NetReq>(ch);
    assert(status > 0 && item.kind == async_net::REQ_PUSH_TOKEN && item.seq == reg.request &&
           item.payload[..] == dir[..] && item.arg1.len == 64 && item.auth_seq == 7);
    var reply = async_net::NetResp { kind: async_net::RESP_PUSH_TOKEN, auth_seq: 6, seq: item.seq, done: true, ok: true, .. };
    mobile_push::receive(reg,dir[..],st,7,reply,36001);
    assert(!reg.bound && !push_host::flag(dir[..],"bound"));
    reply.auth_seq = 7;
    reply.ok = false;
    mobile_push::receive(reg,dir[..],st,7,reply,36002);
    assert(reg.delay_ms == 1000 && !reg.bound && reg.request == 0);
    mobile_push::pump(reg,dir[..],st,worker,37001);
    assert(reg.request == 0);
    mobile_push::pump(reg,dir[..],st,worker,37002);
    let second, status2 = channel::try_recv<async_net::NetReq>(ch);
    assert(status2 > 0 && second.seq > item.seq);
    reply.seq = second.seq;
    reply.ok = true;
    mobile_push::receive(reg,dir[..],st,7,reply,37003);
    assert(!reg.bound && !push_host::flag(dir[..],"bound") && reg.delay_ms == 2000);
    mobile_push::pump(reg,dir[..],st,worker,39003);
    let valid, accepted = channel::try_recv<async_net::NetReq>(ch);
    assert(accepted > 0 && valid.seq > second.seq);
    reply.seq = valid.seq;
    reply.registration_id.append(ID);
    mobile_push::receive(reg,dir[..],st,7,reply,39004);
    assert(reg.bound && reg.registration_id[..] == ID && push_host::flag(dir[..],"bound"));
    assert(push_host::read(dir[..],"registration",24,value) && value[..] == ID);
    // A host restart can produce the same token after clearing either marker.
    for name in ["bound", "registration"] {
        assert(push_host::write(dir[..], name, "0"));
        mobile_push::pump(reg,dir[..],st,worker,39005);
        let again, sent = channel::try_recv<async_net::NetReq>(ch);
        assert(sent > 0 && again.arg1[..] == item.arg1[..] && again.seq > reply.seq);
        var missing: u8[>..] = [];
        assert(!reg.bound && !push_host::flag(dir[..],"bound") && !push_host::read(dir[..],"registration",24,missing));
        reply.seq = again.seq;
        mobile_push::receive(reg,dir[..],st,7,reply,39005);
        assert(reg.bound && push_host::flag(dir[..],"bound"));
    }
    assert(push_host::write(dir[..],"token","rotated-token"));
    mobile_push::pump(reg,dir[..],st,worker,39006);
    let third, status3 = channel::try_recv<async_net::NetReq>(ch);
    assert(status3 > 0 && third.arg1.len == 64 && third.arg1[..] != item.arg1[..] && !reg.bound && !push_host::flag(dir[..],"bound"));
    assert(reg.registration_id.len == 0 && !push_host::read(dir[..],"registration",24,value));
    reply.seq = third.seq;
    reply.registration_id = "ZYXWVUTSRQPONMLKJIHGFEDC";
    mobile_push::receive(reg,dir[..],st,7,reply,39007);
    assert(reg.bound && push_host::read(dir[..],"registration",24,value) && value[..] == ROTATED);
    assert(mobile_push::toggle(reg,dir[..]) && !reg.enabled);
    mobile_push::receive(reg,dir[..],st,7,reply,39008);
    assert(!reg.bound && !push_host::flag(dir[..],"bound") && !push_host::read(dir[..],"registration",24,value));
    mobile_push::pump(reg,dir[..],st,worker,39009);
    let fourth, status4 = channel::try_recv<async_net::NetReq>(ch);
    assert(status4 > 0 && fourth.arg1.len == 0);
    reply.seq = fourth.seq;
    reply.registration_id.clear();
    mobile_push::receive(reg,dir[..],st,7,reply,39010);
    assert(!reg.needs_delete && !reg.enabled);
    assert(mobile_push::toggle(reg,dir[..]));
    mobile_push::pump(reg,dir[..],st,worker,39011);
    let pending, queued = channel::try_recv<async_net::NetReq>(ch);
    assert(queued > 0);
    reply.seq = pending.seq;
    reply.registration_id.append(ID);
    st.session.user_id = "other";
    mobile_push::receive(reg,dir[..],st,7,reply,39012);
    assert(!reg.bound && !push_host::flag(dir[..],"bound"));
    mobile_push::pump(reg,dir[..],st,worker,39013);
    assert(!reg.enabled && !reg.bound && !push_host::flag(dir[..],"consent"));
    assert(channel::len<async_net::NetReq>(ch) == 0);
    channel::close<async_net::NetReq>(ch);
}
