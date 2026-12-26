// Local saturation and shutdown tests. All workers use synthetic data and isolated queues.
import std;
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
    var ws = ws_client::WsClient { .. };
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
            assert(net::read(peer, buf, 2048) > 0);
            ws_client::disconnect(ws);
        } else {
            assert(result == (if pass == 1 { 0 } else { -1 }));
            assert(ws.sock < 0 && !ws.handshaken && net::read(peer, buf, 2048) == 0);
        }
    }
}

fn main() {
    check_reconnect();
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
