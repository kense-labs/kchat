namespace lan;

import std;
import os;
import time;
import crypto;
import hex;
import tests.live_wallet;
import tests.application.latency;
import src.application.chat_state;
import src.domain.link_preview;
import src.domain.message;
import src.domain.translator;
import src.infrastructure.api_client;
import src.infrastructure.ws_client;

const SAMPLES: i64 = 51;
const CYCLES: i64 = 3;
const ACK_LIMIT_NS: i64 = 100000000;
const RECONNECT_LIMIT_NS: i64 = 5000000000;
const ORG: const u8[:] = "kchat_disposable_lan";

fn acceptable(samples: i64, paired: bool, cycles: i64, p95_ns: i64, reconnect_ns: i64) -> bool
    ensures complete: !result || (samples == 51 && paired && cycles == 3)
    ensures limits: !result || (p95_ns > 0 && p95_ns <= 100000000 && reconnect_ns > 0 && reconnect_ns <= 5000000000)
    ensures inclusive: samples != 51 || !paired || cycles != 3 || p95_ns <= 0 || p95_ns > 100000000 ||
                       reconnect_ns <= 0 || reconnect_ns > 5000000000 || result
{
    return samples == SAMPLES && paired && cycles == CYCLES && p95_ns > 0 && p95_ns <= ACK_LIMIT_NS &&
           reconnect_ns > 0 && reconnect_ns <= RECONNECT_LIMIT_NS;
}

// Preserve the rest of each poll batch, including duplicates and unexpected ACKs.
root struct Stream {
    batch: ws_client::WsEvent[>..] = [],
    cursor: i64 = 0,
}

fn relevant(ev: const ws_client::WsEvent&) -> bool {
    assert(ev.kind != ws_client::EV_DISCONNECTED && ev.kind != ws_client::EV_TEXT_TIMEOUT);
    if ev.kind == ws_client::EV_INCOMING_MSG { return ev.down_msg.msg_type[..] != message::MSG_SYS; }
    return ev.kind == ws_client::EV_PUBLISH_ACK || ev.kind == ws_client::EV_CONNECTED;
}

fn next_event(ws: ws_client::WsClient&, stream: Stream&, kind: i32, out: ws_client::WsEvent&) {
    let start = ws_client::mono_ms();
    while ws_client::mono_ms() - start < 12000 {
        if stream.cursor >= stream.batch.len {
            assert(ws_client::poll(ws,10,stream.batch));
            stream.cursor = 0;
            if stream.batch.len == 0 { continue; }
        }
        let ev = stream.batch[stream.cursor];
        stream.cursor += 1;
        if !relevant(ev) { continue; }
        assert(ev.kind == kind);
        out = ev;
        return;
    }
    write_stdout(str("FAIL timeout awaiting event=",kind,"\n"));
    assert(false);
}

// Drain the unconsumed tail first. A fresh poll would clear it. Observe a
// further 250 ms for late duplicates before confirming the peer's transcript.
fn quiet(ws: ws_client::WsClient&, stream: Stream&, window_ms: i64 = 250) {
    let start = ws_client::mono_ms();
    loop {
        while stream.cursor < stream.batch.len {
            assert(!relevant(stream.batch[stream.cursor]));
            stream.cursor += 1;
        }
        if ws_client::mono_ms() - start >= window_ms { return; }
        assert(ws_client::poll(ws,10,stream.batch));
        stream.cursor = 0;
    }
}

fn publish(ws: ws_client::WsClient&, stream: Stream&, peer: const u8[:], uid: const u8[:], payload: const u8[:], ack: ws_client::WsEvent&) -> i64 {
    let start = time::monotonic_ns();
    assert(ws_client::publish(ws,"p_msg",peer,message::MSG_TEXT,payload,3,uid));
    next_event(ws,stream,ws_client::EV_PUBLISH_ACK,ack);
    let elapsed = time::monotonic_ns() - start;
    assert(ack.code == 0 && ack.client_uid[..] == uid && ack.msg_id.len > 0 && ack.msg_seq > 0 && elapsed > 0);
    return elapsed;
}

fn incoming(ws: ws_client::WsClient&, stream: Stream&, peer: const u8[:], event: ws_client::WsEvent&) {
    next_event(ws,stream,ws_client::EV_INCOMING_MSG,event);
    let msg = event.down_msg;
    assert(msg.channel_type == 1 && !msg.is_send && msg.sender_id[..] == peer && msg.target_id[..] == peer);
    assert(msg.msg_type[..] == message::MSG_TEXT && msg.msg_id.len > 0 && msg.msg_seq > 0);
}

fn sample_payload(uid: const u8[:], payload: u8[>..]&) {
    var text: u8[>..] = [];
    for _ in 120 { text.append("离线消息"); }
    text.append(uid);
    message::build_text_payload(text[..],false,"","",false,payload);
}

root struct Transcript {
    ids: api_client::StrItem[>..] = [],
    records: u8[>..] = [],
}

fn next_sequence(count: i64, seq: i64) -> bool
    ensures consecutive: result == (count >= 0 && count < 51 && seq == count + 1)
    ensures bounded: !result || (seq >= 1 && seq <= 51)
{
    return count >= 0 && count < SAMPLES && seq == count + 1;
}

fn record(log: Transcript&, uid: const u8[:], id: const u8[:], seq: i64) {
    assert(next_sequence(log.ids.len,seq) && id.len > 0);
    for seen in log.ids { assert(seen.val[..] != id); }
    log.ids.push(api_client::make_str_item(id));
    format(log.records,uid,":",seq,":",id,"\n");
}

fn receipt(log: const Transcript&, payload: u8[>..]&) {
    assert(log.ids.len == SAMPLES);
    let sha = crypto::sha256(log.records[..]);
    var digest: u8[>..] = [];
    hex::encode(digest,sha[..]);
    message::build_text_payload(digest[..],false,"","",false,payload);
}

fn wait_connected(state: chat_state::KChatState&, ws: ws_client::WsClient&) {
    let start = ws_client::mono_ms();
    while ws_client::mono_ms() - start < 12000 {
        let _ = chat_state::pump_ws(state,ws,10);
        let _ = chat_state::tick_reconnect(state,ws);
        if state.ws_connected && ws.connected && state.session.ws_session_id.len > 0 &&
           !state.history_busy && ws.pending_qry.len == 0 { return; }
        sleep_ms(5);
    }
    assert(false);
}

// The reader confirms the friend request only after its socket is authenticated.
fn pair(api: const api_client::ApiClient&, sender: bool, peer: u8[>..]&) {
    var err: u8[>..] = [];
    if sender { assert(api_client::apply_friend(api,peer[..],err,api.app_key[..])); }
    let start = ws_client::mono_ms();
    while ws_client::mono_ms() - start < 180000 {
        var users: api_client::UserItem[>..] = [];
        if sender {
            assert(api_client::list_friends(api,users,err));
            for item in users { if item.user_id[..] == peer[..] { return; } }
        } else {
            assert(api_client::list_requests(api,users,err));
            for item in users {
                if item.outgoing || item.greeting[..] != api.app_key[..] { continue; }
                peer.append(item.user_id[..]);
                return;
            }
        }
        sleep_ms(250);
    }
    write_stdout("FAIL pairing timeout\n");
    assert(false);
}

fn receive(ws: ws_client::WsClient&, stream: Stream&, api: const api_client::ApiClient&, auth: const api_client::AuthResult&, peer: const u8[:]) {
    var err: u8[>..] = [];
    assert(ws_client::connect(ws,api.base_url[..],api.app_key[..],auth.kchat_token[..],"lan-reader",err));
    var event = ws_client::WsEvent { .. };
    next_event(ws,stream,ws_client::EV_CONNECTED,event);
    assert(event.code == 0 && event.user_id[..] == auth.user_id[..]);
    assert(api_client::confirm_friend(api,peer,true,err));
    var received = Transcript { .. };
    var payload: u8[>..] = [];
    for i in SAMPLES {
        incoming(ws,stream,peer,event);
        let msg = event.down_msg;
        let uid = str("sample-",i);
        sample_payload(uid[..],payload);
        assert(msg.client_uid[..] == uid[..] && msg.msg_content[..] == payload[..]);
        record(received,uid[..],msg.msg_id[..],msg.msg_seq);
        write_stdout(str("received index=",i," seq=",msg.msg_seq," id=",msg.msg_id[..],"\n"));
    }
    receipt(received,payload);
    let _ = publish(ws,stream,peer,"receipt",payload[..],event);
    incoming(ws,stream,peer,event);
    message::build_text_payload("accepted",false,"","",false,payload);
    assert(event.down_msg.client_uid[..] == "complete" && event.down_msg.msg_content[..] == payload[..]);
    // The sender can echo this server-assigned ID only after its complete
    // publish was acknowledged. Do not shut down the host on the first marker.
    message::build_text_payload(event.down_msg.msg_id[..],false,"","",false,payload);
    incoming(ws,stream,peer,event);
    assert(event.down_msg.client_uid[..] == "complete_ack" && event.down_msg.msg_content[..] == payload[..]);
    quiet(ws,stream);
    message::build_text_payload(event.down_msg.msg_id[..],false,"","",false,payload);
    let _ = publish(ws,stream,peer,"verified",payload[..],event);
    quiet(ws,stream);
    write_stdout("PASS receiver matched=51 duplicates=0 sender_confirmed=1\n");
}

fn send(ws: ws_client::WsClient&, stream: Stream&, api: const api_client::ApiClient&, auth: const api_client::AuthResult&, peer: const u8[:]) {
    var state = chat_state::KChatState { async_net_enabled:true, .. };
    chat_state::activate_wallet_session(state,ws,api.base_url[..],ORG,api.app_key[..],api.base_url[..],auth,api.base_url[..]);
    wait_connected(state,ws);
    // Keep a pending local draft while exercising the production reconnect
    // loop. No translation worker is started or external request made.
    state.in_composer.append("等待重连🙂");
    assert(chat_state::open_draft_translation(state));
    var draft_key: u8[>..] = [];
    translator::format_draft_key(state.draft_tr_seq,draft_key);
    var sent = Transcript { .. };
    var durations: i64[>..] = [];
    var cycles: i64 = 0;
    var slow: i64 = 0;
    var longest: i64 = 0;
    var payload: u8[>..] = [];
    var ev = ws_client::WsEvent { .. };
    for i in SAMPLES {
        // Every intentional disconnect is followed by further acknowledged data.
        if i == 12 || i == 25 || i == 38 {
            let start = time::monotonic_ns();
            ws_client::disconnect(ws);
            assert(!ws.connected);
            wait_connected(state,ws);
            let elapsed = time::monotonic_ns() - start;
            assert(state.in_composer[..] == "等待重连🙂" && state.draft_tr_source[..] == state.in_composer[..]);
            assert(state.draft_tr_seq == translator::parse_draft_seq(draft_key[..]));
            assert(link_preview::utf8_safe_prefix(state.in_composer[..],state.in_composer.len-1) == state.in_composer.len-4);
            assert(elapsed > 0);
            cycles += 1;
            if elapsed > longest { longest = elapsed; }
            write_stdout(str("reconnect cycle=",cycles," elapsed_ns=",elapsed,"\n"));
        }
        let uid = str("sample-",i);
        sample_payload(uid[..],payload);
        let elapsed = publish(ws,stream,peer,uid[..],payload[..],ev);
        record(sent,uid[..],ev.msg_id[..],ev.msg_seq);
        durations.push(elapsed);
        if elapsed > ACK_LIMIT_NS { slow += 1; }
        write_stdout(str("ack index=",i," seq=",ev.msg_seq," id=",ev.msg_id[..]," elapsed_ns=",elapsed,"\n"));
    }
    incoming(ws,stream,peer,ev);
    receipt(sent,payload);
    let paired = ev.down_msg.client_uid[..] == "receipt" && ev.down_msg.msg_content[..] == payload[..];
    let p95 = latency::p95_ns(durations);
    write_stdout(str("samples=",durations.len," slow=",slow," p95_ns=",p95," max_ns=",durations[50],
        " reconnects=",cycles," max_reconnect_ns=",longest,"\n"));
    assert(acceptable(durations.len,paired,cycles,p95,longest));
    message::build_text_payload("accepted",false,"","",false,payload);
    let _ = publish(ws,stream,peer,"complete",payload[..],ev);
    quiet(ws,stream);
    message::build_text_payload(ev.msg_id[..],false,"","",false,payload);
    let _ = publish(ws,stream,peer,"complete_ack",payload[..],ev);
    message::build_text_payload(ev.msg_id[..],false,"","",false,payload);
    incoming(ws,stream,peer,ev);
    assert(ev.down_msg.client_uid[..] == "verified" && ev.down_msg.msg_content[..] == payload[..]);
    // The receiver has already drained its side. Check this batch without
    // racing the host shutting down the temporary gateway.
    quiet(ws,stream,0);
    write_stdout("PASS sender matched=51 receipt_verified=1\n");
}

fn run() {
    var role: u8[>..] = [];
    var port: u8[>..] = [];
    var tag: u8[>..] = [];
    var peer: u8[>..] = [];
    assert(env("KCHAT_LAN_ROLE",role) && (role[..] == "send" || role[..] == "receive"));
    let sender = role[..] == "send";
    if sender { assert(env("KCHAT_LAN_PEER",peer) && peer.len == 11); }
    assert(env("KCHAT_LAN_PORT",port) && port.len == 5);
    for digit in port { assert(digit >= '0' && digit <= '9'); }
    let number, valid = parse_int(port[..]);
    assert(valid && number >= 49152 && number <= 65535);
    assert(env("KCHAT_LAN_TAG",tag) && tag.len == 32);
    for ch in tag { assert((ch >= 'a' && ch <= 'f') || (ch >= '0' && ch <= '9')); }
    let url = str("http://127.0.0.1:",port[..]);
    var setting = api_client::ServerSetting { .. };
    var err: u8[>..] = [];
    // No wallet creation or login until the disposable fixture is identified.
    assert(api_client::resolve_org(url[..],ORG,setting,err) && setting.app_key[..] == tag[..]);
    var key: u8[>..] = [];
    var address: u8[>..] = [];
    var auth = api_client::AuthResult { .. };
    let client = api_client::make_client(url[..],tag[..],"");
    live_wallet::make_test_privkey(time::wall_ns(),role[..],key,address);
    assert(live_wallet::wallet_login_e2e(client,key[..],address[..],auth,err));
    secure_zero(key[..]);
    let api = api_client::make_client(url[..],tag[..],auth.authorization[..]);
    if !sender { write_stdout(str("reader=",auth.user_id[..],"\n")); }
    pair(api,sender,peer);
    assert(peer.len == 11 && peer[..] != auth.user_id[..]);
    var ws = ws_client::WsClient { nonblocking_tx:true, .. };
    var stream = Stream { .. };
    defer ws_client::disconnect(ws);
    if sender { send(ws,stream,api,auth,peer[..]); }
    else { receive(ws,stream,api,auth,peer[..]); }
}
