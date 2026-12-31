// Local saturation and shutdown tests. All workers use synthetic data and isolated queues.
import std;
import src.domain.protocol;
import os;
import time;
import net;
import src.infrastructure.ws_client;
import channel;
import sync;
import src.domain.voice;
import src.domain.translator;
import src.infrastructure.async_net;

thread_fn stream_people(ch: channel::Channel<async_net::NetResp>, kind: i32) {
    for i in 768 {
        if !async_net::deliver<async_net::NetResp>(ch, async_net::NetResp {
            kind: kind, seq: i, ok: true, ..
        }) { return; }
    }
    let done = if kind == async_net::RESP_FRIEND_ITEM { async_net::RESP_CONTACTS_DONE } else { kind };
    let _ = async_net::deliver<async_net::NetResp>(ch, async_net::NetResp {
        kind: done, seq: 768, done: true, ok: true, ..
    });
}

fn check_lists() {
    let ch = channel::open<async_net::NetResp>(256);
    defer channel::release<async_net::NetResp>(ch);
    let a = thread_spawn(stream_people, ch, async_net::RESP_FRIEND_ITEM);
    let b = thread_spawn(stream_people, ch, async_net::RESP_GROUP_MEMBER);
    let deadline = time::monotonic_ns() + 10000000000;
    while channel::len<async_net::NetResp>(ch) < 256 {
        assert(time::monotonic_ns() < deadline);
        sleep_ms(1);
    }
    var friends: i64 = 0;
    var members: i64 = 0;
    while friends < 769 || members < 769 {
        assert(time::monotonic_ns() < deadline);
        let item, status = channel::try_recv<async_net::NetResp>(ch);
        if status == 0 { sleep_ms(1); continue; }
        assert(status > 0 && item.ok && item.done == (item.seq == 768));
        if item.kind == async_net::RESP_GROUP_MEMBER {
            assert(item.seq == members);
            members += 1;
        } else {
            assert(item.seq == friends);
            assert(item.kind == (if item.done { async_net::RESP_CONTACTS_DONE } else { async_net::RESP_FRIEND_ITEM }));
            friends += 1;
        }
    }
    thread_wait(a);
    thread_wait(b);
    assert(friends == 769 && members == 769 && channel::len<async_net::NetResp>(ch) == 0);
    channel::close<async_net::NetResp>(ch);
}

fn saturate_upload(w: async_net::Worker&) {
    for i in 128 {
        assert(async_net::deliver<async_net::AttResp>(w.att_resp_ch, async_net::AttResp {
            kind: async_net::RESP_ATT_PROGRESS, seq: i, ..
        }));
    }
    assert(channel::len<async_net::AttResp>(w.att_resp_ch) == 32);
    // No file path means the real attachment worker returns a local failure without calling HTTP.
    assert(channel::try_send<async_net::AttReq>(w.att_req_ch, async_net::AttReq {
        kind: async_net::REQ_ATT_UPLOAD, seq: 999, ..
    }) == 1);
    let deadline = time::monotonic_ns() + 5000000000;
    while channel::len<async_net::AttReq>(w.att_req_ch) > 0 {
        assert(time::monotonic_ns() < deadline);
        sleep_ms(1);
    }
    sleep_ms(10);
}

fn saturate_voice(w: async_net::Worker&) {
    for i in 96 {
        assert(async_net::deliver<async_net::VoiceResp>(w.voice_resp_ch, async_net::VoiceResp {
            kind: async_net::RESP_VOICE_DL_PROGRESS, serial: i, ..
        }));
    }
    assert(channel::len<async_net::VoiceResp>(w.voice_resp_ch) == 32);
    // Empty audio fails locally, so the final reply waits behind a full progress queue.
    assert(channel::try_send<async_net::VoiceReq>(w.voice_req_ch, async_net::VoiceReq {
        kind: async_net::REQ_VOICE_ASR, serial: 99, ..
    }) == 1);
    let deadline = time::monotonic_ns() + 5000000000;
    while channel::len<async_net::VoiceReq>(w.voice_req_ch) > 0 {
        assert(time::monotonic_ns() < deadline);
        sleep_ms(1);
    }
    sleep_ms(10);
    // All four pending requests own a token clone. Shutdown must reclaim them even when posting fails.
    for i in 4 {
        assert(channel::try_send<async_net::VoiceReq>(w.voice_req_ch, async_net::VoiceReq {
            kind: async_net::REQ_SHUTDOWN, serial: i, cancel_tok: sync::cancel_token_clone(w.voice_dl_cancel), ..
        }) == 1);
    }
}

fn check_worker_metadata() {
    let now = ws_client::mono_ms();
    assert(!ws_client::heartbeat_expired(now, 0));
    assert(!ws_client::heartbeat_expired(now, now));
    assert(ws_client::heartbeat_expired(now + ws_client::HEARTBEAT_TIMEOUT_MS, now));

    let ch = channel::open<async_net::TranslateResp>(1);
    defer channel::release<async_net::TranslateResp>(ch);
    var response = async_net::TranslateResp { kind: async_net::RESP_TRANSLATE, .. };
    var key: u8[>..] = [];
    translator::format_draft_key(507, key);
    translator::cpy128(response.translation.msg_key, key[..]);
    response.translation.target_lang = translator::detect_target_lang("Good morning", true);
    assert(async_net::deliver<async_net::TranslateResp>(ch, response));
    let item, status = channel::try_recv<async_net::TranslateResp>(ch);
    assert(status == 1 && item.translation.target_lang == translator::TARGET_ZH);
    assert(translator::parse_draft_seq(item.translation.msg_key[..]) == 507);
    channel::close<async_net::TranslateResp>(ch);

    let replies = channel::open<async_net::VoiceResp>(1);
    defer channel::release<async_net::VoiceResp>(replies);
    assert(async_net::deliver<async_net::VoiceResp>(replies, async_net::VoiceResp {
        kind: async_net::RESP_VOICE_DL_DONE, serial: 507, model_idx: voice::model_index_by_id("whisper-base"), ..
    }));
    let result, received = channel::try_recv<async_net::VoiceResp>(replies);
    assert(received == 1 && result.model_idx == voice::MODEL_BASE && result.serial == 507);
    channel::close<async_net::VoiceResp>(replies);
}

// Keep the gateway's Upgrade reply pending while the caller runs its frame loop.
// No worker may send login credentials after the account is disconnected.
fn check_reconnect() {
    let listener = net::listen_tcp("127.0.0.1", 0);
    assert(listener > 0);
    defer net::close(listener);
    let host = str("127.0.0.1:", net::local_port(listener));
    var ws = ws_client::WsClient { nonblocking_tx: true, .. };
    defer { ws_client::disconnect(ws); let _ = ws_client::poll_reconnect(ws, false, true); };
    for pass in 3 {
        let started = time::monotonic_ns();
        assert(ws_client::begin_reconnect(ws, host[..], "test", "synthetic", "local"));
        assert(!ws_client::begin_reconnect(ws, host[..], "test", "synthetic", "local"));
        let peer = net::accept(listener, 2000);
        assert(peer > 0);
        defer net::close(peer);
        assert(net::set_timeout(peer, 2000, 2000));
        var buf: u8[>..] = [];
        while ws_client::find_header_end(buf[..]) < 0 {
            assert(net::read(peer, buf, 2048) > 0 && buf.len < 16384);
        }
        assert(find(buf[..], "synthetic") < 0);
        for frame in 40 {
            assert(ws_client::poll_reconnect(ws, true) == 0 && ws.sock < 0);
        }
        assert(time::monotonic_ns() - started < 2000000000);
        if pass == 1 { ws_client::disconnect(ws); }
        if pass == 2 {
            assert(net::write_all(peer, "HTTP/1.1 503 Service Unavailable\r\n\r\n"));
        } else {
            assert(net::write_all(peer, "HTTP/1.1 101 Switching Protocols\r\n\r\n"));
        }
        var result: i32 = 0;
        for attempt in 2000 {
            result = ws_client::poll_reconnect(ws, true);
            if ws.dial_thread < 0 { break; }
            sleep_ms(1);
        }
        assert(ws.dial_thread < 0);
        buf.clear();
        if pass == 0 {
            assert(result == 1 && ws.sock > 0 && ws.handshaken && !ws.connected);
            assert(ws.last_dial_err.len == 0);
            assert(net::read(peer, buf, 2048) > 0);
            ws.connected = true;
            var events: ws_client::WsEvent[>..] = [];
            let resumed = ws_client::mono_ms();
            ws.last_ping_ms = resumed - 5000;
            ws_client::probe_on_resume(ws, resumed);
            assert(ws_client::poll(ws, 0, events));
            assert(ws.last_ping_sent_ms > 0 && events.len == 0);
            let sent = ws.last_ping_sent_ms;
            ws_client::probe_on_resume(ws, resumed + 8000);
            assert(ws.last_ping_sent_ms == sent && ws.last_ping_ms == sent);
            var pong: u8[>..] = [];
            protocol::encode_ws_msg(protocol::CMD_PONG, protocol::QOS_NO_ACK, "", false, ws.obf, pong);
            var frame: u8[>..] = [0x82, pong.len as! u8];
            frame.append(pong[..]);
            assert(net::write_all(peer, frame[..]));
            assert(net::poll_read(ws.sock, 1000) > 0);
            ws.last_ping_sent_ms = ws_client::mono_ms() - ws_client::HEARTBEAT_TIMEOUT_MS;
            assert(ws_client::poll(ws, 0, events));
            assert(ws.connected && ws.last_ping_sent_ms == 0 && events.len == 0);
            ws.last_ping_sent_ms = ws_client::mono_ms() - ws_client::HEARTBEAT_TIMEOUT_MS;
            assert(!ws_client::poll(ws, 0, events));
            assert(events.len == 1 && events[0].reason[..] == "heartbeat timeout");
            assert(!ws.connected && ws.last_ping_sent_ms == 0 && ws.last_rtt_ms == 0);
        } else {
            assert(result == (if pass == 1 { 0 } else { -1 }));
            assert(ws.sock < 0 && !ws.handshaken && net::read(peer, buf, 2048) == 0);
            if pass == 1 { assert(ws.last_dial_err.len == 0); }
            else { assert(find(ws.last_dial_err[..], "WS upgrade rejected (no 101)") >= 0); }
        }
    }
}

// Stop reading from a real loopback socket until writes would block.
// The frame loop must stay responsive and preserve complete frame order.
fn check_slow_reader(stall: bool) {
    assert(ws_client::tx_fits(ws_client::TX_LIMIT - 1, 1));
    assert(!ws_client::tx_fits(ws_client::TX_LIMIT, 1));
    let listener = net::listen_tcp("127.0.0.1", 0);
    assert(listener > 0);
    defer net::close(listener);
    var ws = ws_client::WsClient { connected: true, handshaken: true, nonblocking_tx: true, .. };
    ws.sock = net::connect_tcp("127.0.0.1", net::local_port(listener), 2000);
    assert(ws.sock > 0);
    defer ws_client::disconnect(ws);
    let peer = net::accept(listener, 2000);
    assert(peer > 0);
    defer net::close(peer);
    assert(net::set_timeout(peer, 2000, 2000));
    var chunk_bytes: u8[>..] = [];
    chunk_bytes.resize(65536, 65);
    var filled: i64 = 0;
    for _ in 1024 {
        let n = net::write_some(ws.sock, chunk_bytes[..]);
        assert(n >= 0);
        if n == 0 {
            sleep_ms(10);
            let more = net::write_some(ws.sock, chunk_bytes[..]);
            assert(more >= 0);
            if more == 0 { break; }
            filled += more;
        }
        filled += n;
    }
    assert(filled > 0);
    var events: ws_client::WsEvent[>..] = [];
    let start = ws_client::mono_ms();
    ws.last_ping_ms = start - ws_client::HEARTBEAT_INTERVAL_MS;
    assert(ws_client::poll(ws, 0, events));
    assert(ws.tx_ping && ws.last_ping_sent_ms == 0);
    assert(ws_client::write_ws_frame(ws, 2, "second"));
    assert(ws.tx_next.len > 0);
    for _ in 32 { assert(ws_client::poll(ws, 0, events)); }
    let elapsed = ws_client::mono_ms() - start;
    assert(elapsed < 1000);
    print("slow reader: 32 polls in ", elapsed, " ms\n");
    if stall {
        // Simulate the write progress deadline without sleeping for 10 s.
        ws.tx_progress_ms = ws_client::mono_ms() - ws_client::HEARTBEAT_TIMEOUT_MS;
        assert(!ws_client::poll(ws, 0, events));
        assert(events.len == 1 && events[0].kind == ws_client::EV_DISCONNECTED);
        assert(!ws.connected && !ws.tx_ping && ws.tx_next.len == 0 && ws.tx_active.len == 0);
        assert(!ws_client::poll(ws, 0, events) && events.len == 0);
        return;
    }
    var buf: u8[>..] = [];
    while filled > 0 {
        buf.clear();
        let n = net::read(peer, buf, if filled < 65536 { filled } else { 65536 });
        assert(n > 0);
        filled -= n;
    }
    for _ in 2000 {
        assert(ws_client::poll(ws, 0, events));
        if ws.tx_active.len == 0 && ws.tx_next.len == 0 { break; }
        sleep_ms(1);
    }
    assert(!ws.tx_ping && ws.last_ping_sent_ms > 0);
    buf.clear();
    var consumed: i64 = 0;
    var op: u8 = 0;
    var pay: u8[>..] = [];
    for i in 2 {
        while !ws_client::try_decode_frame(buf[consumed..], consumed, op, pay) {
            assert(net::read(peer, buf, 2048) > 0);
        }
        assert(op == 2);
        if i == 0 { assert(pay.len > 0 && pay[..] != "second"); }
        else { assert(pay[..] == "second"); }
    }
    assert(consumed == buf.len);
    ws.tx_next.append("stale");
    ws_client::disconnect(ws);
    assert(ws.tx_next.len == 0 && ws.tx_active.len == 0 && ws.tx_offset == 0);
}

fn main() {
    assert(!ws_client::resume_probe_due(false, false, 6000, 1000));
    assert(!ws_client::resume_probe_due(true, true, 6000, 1000));
    assert(!ws_client::resume_probe_due(true, false, 5999, 1000));
    assert(ws_client::resume_probe_due(true, false, 6000, 1000));
    check_reconnect();
    check_slow_reader(false);
    check_slow_reader(true);
    check_worker_metadata();
    check_lists();
    var w = async_net::Worker { .. };
    async_net::start(w);
    saturate_upload(w);
    var r = async_net::AttResp { .. };
    for i in 32 {
        assert(async_net::poll_att(w, r) && r.kind == async_net::RESP_ATT_PROGRESS && r.seq == i);
    }
    let deadline = time::monotonic_ns() + 5000000000;
    while !async_net::poll_att(w, r) {
        assert(time::monotonic_ns() < deadline);
        sleep_ms(1);
    }
    assert(r.kind == async_net::RESP_ATT_UPLOAD && r.seq == 999 && !r.ok);
    saturate_upload(w);
    saturate_voice(w);
    async_net::cancel_voice_model_download(w);
    let closing = time::monotonic_ns();
    async_net::stop(w);
    assert(!w.started && time::monotonic_ns() - closing < 5000000000);
    async_net::stop(w);
    print("async_net: 1536 items, both completions, upload failure and shutdown under backpressure passed\n");
}
