namespace mobile_recovery_test;

import std;
import os;
import channel;
import net;
import src.application.chat_state;
import src.application.mobile_recovery;
import src.infrastructure.async_net;
import src.infrastructure.ws_client;
import src.infrastructure.preferences;

fn serve(listener: i64, path: const u8[:], status: const u8[:], body: const u8[:]) {
    let peer = net::accept(listener, 5000);
    assert(peer > 0);
    defer net::close(peer);
    assert(net::set_timeout(peer, 2000, 2000));
    var request: u8[>..] = [];
    while find(request[..], "\r\n\r\n") < 0 {
        assert(net::read(peer, request, 2048) > 0 && request.len <= 16384);
    }
    assert(starts_with(request[..], str("GET ", path, " HTTP/")));
    assert(find(request[..], "fixture-auth") >= 0);
    if path == "/kchat/nav/general" { assert(find(request[..], "fixture-token") >= 0); }
    let header = str("HTTP/1.1 ", status, "\r\nConnection: close\r\nContent-Length: ", body.len, "\r\n\r\n");
    assert(net::write_all(peer, header[..]) && net::write_all(peer, body));
}

fn wait_for_reply(w: async_net::Worker&, resp: async_net::NetResp&) {
    for i in 500 {
        if async_net::poll(w, resp) {
            assert(resp.kind == async_net::RESP_RESTORE_SESSION && resp.done && resp.auth_seq == w.auth_seq);
            return;
        }
        sleep_ms(10);
    }
    assert(false);
}

fn check_worker(dir: const u8[:]) {
    let listener = net::listen_tcp("127.0.0.1", 0);
    assert(listener > 0);
    defer net::close(listener);
    let origin = str("http://127.0.0.1:", net::local_port(listener));
    var initial = preferences::SavedSession { app_key:"fixture", user_id:"alice", nickname:"old",
        authorization:"fixture-auth", kchat_token:"fixture-token", .. };
    initial.server_url.append(origin[..]);
    assert(preferences::save_session(dir, initial));
    var saved = preferences::SavedSession { .. };
    assert(preferences::load_session(dir, saved));
    var w = async_net::Worker { .. };
    async_net::start(w, dir);
    defer async_net::stop(w);
    var st = chat_state::KChatState { .. };
    // Model a dial already in progress. No WebSocket thread or external server is needed.
    var ws = ws_client::WsClient { dial_thread:42, .. };
    var r = mobile_recovery::Recovery { .. };
    var store = mobile_recovery::Store { .. };
    var reply = async_net::NetResp { .. };
    var retired = saved;
    chat_state::set512(retired.server_url, chat_state::PREVIOUS_SERVER_URL);
    assert(!mobile_recovery::begin(r, retired, w.auth_seq) && !r.active);
    assert(mobile_recovery::begin(r, saved, w.auth_seq));

    // The caller keeps ticking before any HTTP response is available.
    mobile_recovery::pump(r, st, w, 100);
    for i in 30 { mobile_recovery::pump(r, st, w, 110); }
    assert(r.request == 1 && w.restore_seq == 1 && !st.session.active);
    serve(listener, "/kchat/nav/general", "503 Unavailable", "{}");
    serve(listener, "/kchat/v1/users/info?user_id=alice", "503 Unavailable", "{}");
    wait_for_reply(w, reply);
    assert(!reply.ok && !reply.flag_a && reply.err.len > 0);
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 120) == mobile_recovery::WAITING);
    assert(mobile_recovery::flush(store, st, dir, 121));
    assert(r.active && r.request == 0 && r.due_ms == 1120 && preferences::load_session(dir, saved));
    mobile_recovery::pump(r, st, w, 1119);
    assert(r.request == 0);
    mobile_recovery::pump(r, st, w, 1120);
    assert(r.request == 2);
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 1121) == mobile_recovery::IGNORED);
    serve(listener, "/kchat/nav/general", "200 OK", "{\"code\":0,\"data\":{\"servers\":[\"127.0.0.1:3456\"]}}");
    serve(listener, "/kchat/v1/users/info?user_id=alice", "200 OK",
        "{\"code\":0,\"data\":{\"user_id\":\"alice\",\"nickname\":\"updated\",\"avatar\":\"new-avatar\"}}");
    wait_for_reply(w, reply);
    assert(reply.ok && reply.user.nickname[..] == "updated" && reply.arg2[..] == "127.0.0.1:3456");
    assert(mobile_recovery::receive(r, store, st, ws, 7, reply, 1122) == mobile_recovery::IGNORED);
    st.device_form = true;
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 1122) == mobile_recovery::IGNORED);
    st.device_form = false;
    reply.arg1 = "other";
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 1122) == mobile_recovery::IGNORED);
    reply.arg1 = "alice";
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 1123) == mobile_recovery::RESTORED);
    assert(!r.active && st.session.active && st.session.user_id[..] == "alice" && st.session.nickname[..] == "updated");
    assert(st.session.org_id[..] == "100001" && st.session.avatar[..] == "new-avatar" && st.session.kchat_token[..] == "fixture-token");
    assert(st.async_contacts_pending && st.async_groups_pending && st.async_settings_pull_pending && ws.nonblocking_tx);
    assert(store.saved.nickname[..] == "old" && mobile_recovery::flush(store, st, dir, 1124));
    assert(preferences::load_session(dir, saved) && saved.nickname[..] == "updated");

    // A new cold start with explicitly revoked credentials must stop retrying.
    st.session.active = false;
    assert(mobile_recovery::begin(r, saved, w.auth_seq));
    mobile_recovery::pump(r, st, w, 2000);
    serve(listener, "/kchat/nav/general", "200 OK", "{\"code\":11005,\"msg\":\"token auth fail\"}");
    wait_for_reply(w, reply);
    assert(!reply.ok && reply.flag_a);
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 2001) == mobile_recovery::REJECTED);
    assert(!r.active && store.needs_clear);
    assert(!mobile_recovery::flush(store, st, "", 2002));
    assert(store.needs_clear && store.saved.user_id[..] == "alice");
    assert(mobile_recovery::flush(store, st, dir, 3001) && preferences::load_session(dir, saved));
    assert(mobile_recovery::flush(store, st, dir, 3002) && !preferences::load_session(dir, saved));
    assert(!store.needs_clear && store.saved.user_id.len == 0);
}

fn check_deadline() {
    var w = async_net::Worker { started:true, auth_seq:3, .. };
    w.req_ch = channel::open<async_net::NetReq>(1);
    defer channel::release<async_net::NetReq>(w.req_ch);
    let saved = preferences::SavedSession { server_url:"https://example.test", app_key:"fixture", user_id:"alice",
        authorization:"fixture-auth", kchat_token:"fixture-token", .. };
    var st = chat_state::KChatState { .. };
    var r = mobile_recovery::Recovery { .. };
    assert(mobile_recovery::begin(r, saved, w.auth_seq));
    mobile_recovery::pump(r, st, w, 1);
    mobile_recovery::retry_now(r);
    mobile_recovery::pump(r, st, w, 30000);
    assert(r.request == 1 && w.restore_seq == 1);
    mobile_recovery::pump(r, st, w, 30001);
    assert(r.request == 0 && r.delay_ms == 1000);
    mobile_recovery::retry_now(r);
    mobile_recovery::pump(r, st, w, 30002);
    assert(r.request == 0 && r.delay_ms == 2000 && w.restore_seq == 1);
    let old, received = channel::try_recv<async_net::NetReq>(w.req_ch);
    assert(received > 0 && old.kind == async_net::REQ_RESTORE_SESSION);
    mobile_recovery::retry_now(r);
    mobile_recovery::pump(r, st, w, 30003);
    assert(r.request == 2);
    st.session.active = true;
    st.session.user_id = "bob";
    mobile_recovery::pump(r, st, w, 30004);
    assert(!r.active && r.saved.authorization.len == 0 && st.session.user_id[..] == "bob");
}

fn check_write_retry(dir: const u8[:]) {
    var store = mobile_recovery::Store { .. };
    var st = chat_state::KChatState { .. };
    st.session = chat_state::Session { active:true, server_url:"https://fixture.test", app_key:"app",
        user_id:"alice", nickname:"first", authorization:"fixture-auth", kchat_token:"fixture-token", .. };
    var saved = preferences::SavedSession { .. };
    let blocked = str(dir, "/blocked");
    assert(write_file_atomic(blocked[..], "file"));
    assert(!mobile_recovery::flush(store, st, blocked[..], 10));
    assert(store.saved.user_id.len == 0 && store.delay_ms == 1000);
    assert(mobile_recovery::flush(store, st, dir, 1009) && !preferences::load_session(dir, saved));
    st.session.nickname = "latest";
    assert(mobile_recovery::flush(store, st, dir, 1010) && preferences::load_session(dir, saved));
    assert(saved.nickname[..] == "latest" && store.saved.nickname[..] == "latest" && store.delay_ms == 0);
    st.session.active = false;
    assert(!mobile_recovery::flush(store, st, "", 1020));
    st.session.active = true;
    st.session.user_id = "bob";
    assert(mobile_recovery::flush(store, st, dir, 1021) && preferences::load_session(dir, saved));
    assert(saved.user_id[..] == "bob");
    assert(mobile_recovery::flush(store, st, dir, 2020) && preferences::load_session(dir, saved));
    assert(saved.user_id[..] == "bob");
    st.session.nickname = "edited";
    assert(!mobile_recovery::flush(store, st, blocked[..], 3000) && store.saved.nickname[..] == "latest");
    assert(mobile_recovery::flush(store, st, dir, 3001, true) && preferences::load_session(dir, saved));
    assert(saved.nickname[..] == "edited");
}

fn check_nav_fallback() {
    var sub: u8[>..] = [];
    assert(os::create_temp_dir("kchat-navfb-", sub));
    defer { let _ = os::remove_dir_all(sub[..]); }
    let listener = net::listen_tcp("127.0.0.1", 0);
    assert(listener > 0);
    defer net::close(listener);
    let origin = str("http://127.0.0.1:", net::local_port(listener));
    var initial = preferences::SavedSession { app_key:"fixture", user_id:"alice", nickname:"saved",
        authorization:"fixture-auth", kchat_token:"fixture-token", .. };
    initial.server_url.append(origin[..]);
    chat_state::set256(initial.ws_host, "127.0.0.1:4321");
    assert(preferences::save_session(sub[..], initial));
    var saved = preferences::SavedSession { .. };
    assert(preferences::load_session(sub[..], saved));
    var w = async_net::Worker { .. };
    async_net::start(w, sub[..]);
    defer async_net::stop(w);
    var st = chat_state::KChatState { .. };
    var ws = ws_client::WsClient { dial_thread:42, .. };
    var r = mobile_recovery::Recovery { .. };
    var store = mobile_recovery::Store { .. };
    var reply = async_net::NetResp { .. };

    // 1. Discovery returns 503, but profile confirms the token: restore with saved ws_host.
    assert(mobile_recovery::begin(r, saved, w.auth_seq));
    mobile_recovery::pump(r, st, w, 100);
    assert(r.request == 1 && !st.session.active);
    serve(listener, "/kchat/nav/general", "503 Unavailable", "{}");
    serve(listener, "/kchat/v1/users/info?user_id=alice", "200 OK",
        "{\"code\":0,\"data\":{\"user_id\":\"alice\",\"nickname\":\"fallback-ok\",\"avatar\":\"fb-av\"}}");
    wait_for_reply(w, reply);
    assert(reply.ok && !reply.flag_a && reply.arg2.len == 0);
    assert(reply.user.user_id[..] == "alice" && reply.user.nickname[..] == "fallback-ok");
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 200) == mobile_recovery::RESTORED);
    assert(st.session.active && st.session.user_id[..] == "alice");
    assert(st.session.ws_host[..] == "127.0.0.1:4321" && st.session.nickname[..] == "fallback-ok");
    assert(st.session.avatar[..] == "fb-av" && st.session.server_url[..] == origin[..]);

    // 2. Same fallback with an empty saved ws_host falls back to server_url.
    st.session.active = false;
    saved.ws_host.clear();
    assert(mobile_recovery::begin(r, saved, w.auth_seq));
    mobile_recovery::pump(r, st, w, 1000);
    serve(listener, "/kchat/nav/general", "404 Not Found", "{}");
    serve(listener, "/kchat/v1/users/info?user_id=alice", "200 OK",
        "{\"code\":0,\"data\":{\"user_id\":\"alice\"}}");
    wait_for_reply(w, reply);
    assert(reply.ok && reply.arg2.len == 0);
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 1100) == mobile_recovery::RESTORED);
    assert(st.session.ws_host[..] == origin[..]);

    // 3. Both endpoints fail with non-auth errors: keep session.json and stay WAITING.
    st.session.active = false;
    assert(preferences::save_session(sub[..], initial));
    assert(mobile_recovery::begin(r, saved, w.auth_seq));
    mobile_recovery::pump(r, st, w, 2000);
    serve(listener, "/kchat/nav/general", "503 Unavailable", "{}");
    serve(listener, "/kchat/v1/users/info?user_id=alice", "502 Bad Gateway", "{}");
    wait_for_reply(w, reply);
    assert(!reply.ok && !reply.flag_a && reply.err.len > 0);
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 2100) == mobile_recovery::WAITING);
    assert(r.active && r.request == 0 && r.due_ms == 2100 + r.delay_ms && !st.session.active);
    assert(preferences::load_session(sub[..], saved) && saved.user_id[..] == "alice");

    // 4. Discovery fails 503 but profile explicitly rejects credentials (401): reject and clear.
    mobile_recovery::retry_now(r);
    mobile_recovery::pump(r, st, w, 2200);
    assert(r.active && r.request > 0);
    serve(listener, "/kchat/nav/general", "503 Unavailable", "{}");
    serve(listener, "/kchat/v1/users/info?user_id=alice", "401 Unauthorized", "{}");
    wait_for_reply(w, reply);
    assert(!reply.ok && reply.flag_a);
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 2201) == mobile_recovery::REJECTED);
    assert(!r.active && store.needs_clear && !st.session.active);
    assert(mobile_recovery::flush(store, st, sub[..], 2202));
    assert(!preferences::load_session(sub[..], saved));

    // 5. Auth rejection from navigator itself still short-circuits without a profile call.
    assert(mobile_recovery::begin(r, initial, w.auth_seq));
    mobile_recovery::pump(r, st, w, 3000);
    serve(listener, "/kchat/nav/general", "401 Unauthorized", "{}");
    wait_for_reply(w, reply);
    assert(!reply.ok && reply.flag_a);
    assert(mobile_recovery::receive(r, store, st, ws, w.auth_seq, reply, 3001) == mobile_recovery::REJECTED);
}

fn run() {
    assert(async_net::restore_rejected("HTTP status 401 on /kchat/nav/general"));
    assert(async_net::restore_rejected("HTTP status 403 on /kchat/nav/general"));
    assert(!async_net::restore_rejected("HTTP GET /kchat/nav/general: token read timeout on :4010"));
    assert(!async_net::restore_rejected("retry (code 110050)"));
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-session-", dir));
    defer { let _ = os::remove_dir_all(dir[..]); }
    check_deadline();
    check_worker(dir[..]);
    check_nav_fallback();
    check_write_retry(dir[..]);
}
