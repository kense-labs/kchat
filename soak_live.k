// Two disposable users share a live chat through a dedicated local gateway.
import std;
import time;
import os;
import tests.live_wallet;
import tests.application.soak;
import src.domain.message;
import src.infrastructure.ws_client;
import src.infrastructure.api_client;

fn wait_for(ws: ws_client::WsClient&, kind: i32, out: ws_client::WsEvent&) {
    let start = ws_client::mono_ms();
    var events: ws_client::WsEvent[>..] = [];
    while ws_client::mono_ms() - start < 5000 {
        assert(ws_client::poll(ws, 50, events));
        assert(soak::inspect(events[..],kind,out));
        if out.kind == kind { return; }
    }
    assert(false);
}

fn poll_idle(ws: ws_client::WsClient&) {
    var events: ws_client::WsEvent[>..] = [];
    var unexpected = ws_client::WsEvent { .. };
    assert(ws_client::poll(ws,100,events));
    assert(soak::inspect(events[..],0,unexpected));
}

fn open_socket(ws: ws_client::WsClient&, host: const u8[:], auth: const api_client::AuthResult&, name: const u8[:]) {
    var err: u8[>..] = [];
    assert(ws_client::connect(ws, host, "kchat", auth.kchat_token[..], name, err));
    var event = ws_client::WsEvent { .. };
    wait_for(ws, ws_client::EV_CONNECTED, event);
    assert(event.code == 0 && event.user_id[..] == auth.user_id[..]);
}

fn main() {
    var mode: u8[>..] = [];
    var host: u8[>..] = [];
    assert(env("KCHAT_SOAK_MODE", mode) && (mode[..] == "short" || mode[..] == "24h"));
    assert(env("KCHAT_PUBLIC_HOST", host) && starts_with(host[..], "127.0.0.1:") && host.len == 15);
    for i in 5 { assert(host[10 + i] >= '0' && host[10 + i] <= '9'); }
    let server = str("http://", host[..]);
    let api = api_client::make_client(server[..], "kchat", "");
    var err: u8[>..] = [];
    var key: u8[>..] = [];
    var addr: u8[>..] = [];
    var a = api_client::AuthResult { .. };
    var b = api_client::AuthResult { .. };
    let ts = time::wall_ns() / 1000000;
    live_wallet::make_test_privkey(ts, "soak-a", key, addr);
    assert(live_wallet::wallet_login_e2e(api, key[..], addr[..], a, err));
    key.clear(); addr.clear();
    live_wallet::make_test_privkey(ts, "soak-b", key, addr);
    assert(live_wallet::wallet_login_e2e(api, key[..], addr[..], b, err));
    let sender = api_client::make_client(server[..], "kchat", a.authorization[..]);
    let reader = api_client::make_client(server[..], "kchat", b.authorization[..]);
    assert(api_client::apply_friend(sender, b.user_id[..], err));
    assert(api_client::confirm_friend(reader, a.user_id[..], true, err));
    var nav: api_client::StrItem[>..] = [];
    assert(api_client::navigator_servers(sender, a.kchat_token[..], nav, err));
    assert(nav.len > 0 && nav[0].val[..] == host[..]);
    var tx = ws_client::WsClient { .. };
    var rx = ws_client::WsClient { .. };
    defer ws_client::disconnect(tx);
    defer ws_client::disconnect(rx);
    open_socket(tx, host[..], a, "soak-a");
    open_socket(rx, host[..], b, "soak-b");
    let full = mode[..] == "24h";
    let duration_ms: i64 = if full { 86400000 } else { 30000 };
    let interval_ms: i64 = if full { 10000 } else { 1000 };
    let period: i64 = if full { 360 } else { 10 };
    var ids: soak::MessageId[>..] = [];
    var slow: i64 = 0;
    var cycles: i64 = 0;
    var max_reconnect_ns: i64 = 0;
    let started = ws_client::mono_ms();
    for index in (duration_ms / interval_ms) {
        let uid = str("soak-", index);
        var payload: u8[>..] = [];
        message::build_text_payload(uid[..], false, "", "", false, payload);
        var ack = ws_client::WsEvent { .. };
        var msg = ws_client::WsEvent { .. };
        let sending = time::monotonic_ns();
        assert(ws_client::publish(tx, "p_msg", b.user_id[..], message::MSG_TEXT, payload[..], 3, uid[..]));
        wait_for(tx, ws_client::EV_PUBLISH_ACK, ack);
        let latency_ns = time::monotonic_ns() - sending;
        assert(latency_ns > 0);
        if latency_ns > 100000000 { slow += 1; }
        wait_for(rx, ws_client::EV_INCOMING_MSG, msg);
        assert(soak::record(ids,a.user_id[..],uid[..],payload[..],ack,msg));
        while ws_client::mono_ms() - started < ids.len * interval_ms {
            poll_idle(tx);
            poll_idle(rx);
        }
        // Finish every interval, including the last one, before disconnecting.
        // Log a checkpoint only after the sender authenticates again.
        if ids.len % period == 0 {
            let reset = time::monotonic_ns();
            ws_client::disconnect(tx);
            assert(!tx.connected);
            open_socket(tx,host[..],a,"soak-a");
            let elapsed_ns = time::monotonic_ns() - reset;
            assert(soak::reconnect_ok(elapsed_ns));
            if elapsed_ns > max_reconnect_ns { max_reconnect_ns = elapsed_ns; }
            cycles += 1;
            write_stdout(str("soak delivered=",ids.len," slow=",slow," elapsed_ms=",ws_client::mono_ms()-started,
                " reconnects=",cycles," reconnect_ns=",elapsed_ns,"\n"));
        }
    }
    poll_idle(tx);
    poll_idle(rx);
    let elapsed_ms = ws_client::mono_ms() - started;
    assert(soak::complete(full,ids.len,slow,cycles,elapsed_ms));
    write_stdout(str("PASS soak mode=",mode[..]," delivered=",ids.len," slow=",slow," elapsed_ms=",elapsed_ms,
        " reconnects=",cycles," max_reconnect_ns=",max_reconnect_ns,"\n"));
}
