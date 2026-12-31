// Android NDK live regression. Only connect to the emulator host's isolated
// KAct + KFik test gateway. No credentials are read from installed applications.
import std;
import os;
import time;
import tests.live_wallet;
import src.infrastructure.api_client;
import src.infrastructure.async_net;
import src.infrastructure.preferences;
import src.infrastructure.ws_client;
import src.application.chat_state;
import src.application.mobile_recovery;
import src.application.mobile_session;
import src.application.mobile_delivery;
import src.domain.mobile_nav;
import src.domain.translator;
import src.domain.link_preview;

fn wait_ready(st: chat_state::KChatState&, ws: ws_client::WsClient&) {
    let start = ws_client::mono_ms();
    var report_ms = 5000;
    while ws_client::mono_ms() - start < 60000 {
        let _ = chat_state::pump_ws(st,ws,0);
        let _ = chat_state::tick_reconnect(st,ws);
        if st.ws_connected && ws.connected && !st.history_busy && ws.pending_qry.len == 0 && st.outbox.len == 0 { return; }
        if ws_client::mono_ms() - start >= report_ms {
            write_stdout(str("android_live: waiting_ms=", report_ms, " chat=", st.ws_connected, " socket=", ws.connected,
                " reconnects=", st.reconnect_attempts, " history_busy=", st.history_busy, " queries=", ws.pending_qry.len,
                " outbox=", st.outbox.len, " pending=", ws.pending_pub.len, "\n"));
            report_ms += 5000;
        }
        sleep_ms(15);
    }
    assert(false);
}

// Only a real worker reply counts. A failed enqueue or a local deadline
// may also schedule backoff, but neither exercises the offline HTTP path.
fn await_recovery(r: mobile_recovery::Recovery&, store: mobile_recovery::Store&, worker: async_net::Worker&,
                  reader: chat_state::KChatState&, peer: ws_client::WsClient&, offline: bool) {
    let start = ws_client::mono_ms();
    var reply = async_net::NetResp { .. };
    while ws_client::mono_ms() - start < 25000 {
        let now = ws_client::mono_ms();
        mobile_recovery::pump(r,reader,worker,now);
        assert(r.active && !reader.session.active);
        if !async_net::poll(worker,reply) { sleep_ms(15); continue; }
        assert(reply.kind == async_net::RESP_RESTORE_SESSION && reply.done && reply.seq == r.request);
        let outcome = mobile_recovery::receive(r,store,reader,peer,worker.auth_seq,reply,now);
        if outcome == mobile_recovery::WAITING {
            assert(!reply.ok && !reply.flag_a && r.active && r.request == 0 && r.due_ms > now);
            assert(!reader.session.active && !peer.connected && !store.needs_clear);
            if offline {
                assert(r.delay_ms == 1000 && worker.restore_seq == 1);
                return;
            }
            continue;
        }
        assert(!offline && outcome == mobile_recovery::RESTORED && reply.ok && reply.seq > 1);
        assert(!r.active && reader.session.active && reader.session.user_id[..] == reply.arg1[..]);
        return;
    }
    assert(false);
}

fn main() {
    let url = "http://10.0.2.2:9000";
    // Android's shell has no /tmp. Never read the installed app's sandbox.
    assert(setenv("TMPDIR","/data/local/tmp"));
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-recovery-",dir));
    defer { let _ = os::remove_dir_all(dir[..]); }
    var err: u8[>..] = [];
    var setting = api_client::ServerSetting { .. };
    assert(api_client::resolve_org(url,"100001",setting,err));
    let api = api_client::make_client(url,setting.app_key[..],"");
    let ts = time::wall_ns();
    var a = api_client::AuthResult { .. };
    var b = api_client::AuthResult { .. };
    var key: u8[>..] = [];
    var addr: u8[>..] = [];
    live_wallet::make_test_privkey(ts,"android-sender",key,addr);
    assert(live_wallet::wallet_login_e2e(api,key[..],addr[..],a,err));
    key.clear(); addr.clear();
    live_wallet::make_test_privkey(ts,"android-reader",key,addr);
    assert(live_wallet::wallet_login_e2e(api,key[..],addr[..],b,err));
    let a_api = api_client::make_client(url,setting.app_key[..],a.authorization[..]);
    let b_api = api_client::make_client(url,setting.app_key[..],b.authorization[..]);
    // The reader has a valid login but no live socket to displace on restore.
    var prior = preferences::SavedSession { server_url:b_api.base_url, org_id:"100001", app_key:b_api.app_key,
        user_id:b.user_id, nickname:b.nickname, wallet_address:b.address, avatar:b.avatar,
        authorization:b.authorization, kchat_token:b.kchat_token, .. };
    preferences::cpy256(prior.ws_host,url);
    assert(preferences::save_session(dir[..],prior));
    assert(api_client::apply_friend(a_api,b.user_id[..],err));
    assert(api_client::confirm_friend(b_api,a.user_id[..],true,err));
    var st = chat_state::KChatState { async_net_enabled:true, .. };
    var ws = ws_client::WsClient { nonblocking_tx:true, .. };
    defer ws_client::disconnect(ws);
    chat_state::activate_wallet_session(st,ws,url,"100001",setting.app_key[..],url,a,url);
    wait_ready(st,ws);
    chat_state::open_or_create_conversation(st,ws,b.user_id[..],1,"Reader");
    wait_ready(st,ws);
    assert(st.messages.len == 0);
    write_stdout("android_live: connected, waiting for emulator network loss\n");
    let loss_start = ws_client::mono_ms();
    while st.ws_connected && ws_client::mono_ms() - loss_start < 50000 {
        let _ = chat_state::pump_ws(st,ws,0);
        sleep_ms(15);
    }
    assert(!st.ws_connected && !ws.connected);
    let body = "hello aa 你好 سلام 😀";
    st.in_composer.append(body);
    assert(chat_state::send_composer(st,ws));
    assert(st.outbox.len == 1 && st.in_composer.len == 0);
    let queued = mobile_delivery::select(st,0,1);
    assert(queued.uid[..] == st.outbox[0].client_uid[..] && mobile_delivery::resolve(st,queued,1) == 0);
    assert(!mobile_delivery::restore(st,queued,1,false));
    st.in_composer.append("next draft");
    assert(chat_state::open_draft_translation(st));
    var pending: u8[>..] = [];
    translator::format_draft_key(st.draft_tr_seq,pending);
    assert(translator::parse_draft_seq(pending[..]) == st.draft_tr_seq);
    st.in_composer.append(" changed");
    assert(chat_state::open_draft_translation(st));
    mobile_session::update_visibility(st,mobile_nav::SCREEN_CHAT,true,false,0,false);
    var reader = chat_state::KChatState { async_net_enabled:true, .. };
    var peer = ws_client::WsClient { nonblocking_tx:true, .. };
    defer ws_client::disconnect(peer);
    var worker = async_net::Worker { .. };
    async_net::start(worker,dir[..]);
    defer async_net::stop(worker);
    var recovery = mobile_recovery::Recovery { .. };
    var store = mobile_recovery::Store { .. };
    var saved = preferences::SavedSession { .. };
    assert(preferences::load_session(dir[..],saved));
    assert(mobile_recovery::begin(recovery,saved,worker.auth_seq));
    await_recovery(recovery,store,worker,reader,peer,true);
    assert(mobile_recovery::flush(store,reader,dir[..],ws_client::mono_ms()));
    assert(preferences::load_session(dir[..],saved));
    assert(saved.user_id[..] == b.user_id[..] && saved.authorization[..] == b.authorization[..] &&
           saved.kchat_token[..] == b.kchat_token[..]);
    write_stdout("android_live: cold start offline, original session retained for retry\n");
    write_stdout("android_live: offline message queued, restore emulator network\n");
    wait_ready(st,ws);
    assert(st.in_composer[..] == "next draft changed" && st.outbox.len == 0);
    assert(!chat_state::apply_draft_translation_result(st,translator::parse_draft_seq(pending[..]),true,"stale",""));
    assert(st.draft_tr_text.len == 0 && st.draft_tr_source[..] == st.in_composer[..]);
    assert(st.messages.len == 1 && st.messages[0].msg_id.len > 0 && st.messages[0].text[..] == body);
    assert(mobile_delivery::resolve(st,queued,1) < 0 && !chat_state::retry_message(st,ws,0));
    let delivered = st.messages[0].msg_id;
    write_stdout("android_live: queued text acknowledged after reconnect\n");
    ws_client::disconnect(ws);
    assert(chat_state::pump_ws(st,ws,0));
    assert(mobile_session::retry_now(st,ws) && !mobile_session::retry_now(st,ws));
    wait_ready(st,ws);
    assert(st.messages.len == 1 && st.messages[0].msg_id[..] == delivered[..]);
    write_stdout("android_live: reconnect retained exactly one message\n");
    ws_client::disconnect(ws);
    // Keep the original delivery-before-reader ordering. Resume the normal
    // timer pump without retry_now, another login or manual session activation.
    await_recovery(recovery,store,worker,reader,peer,false);
    write_stdout(str("android_live: recovery validated, gateway=",reader.session.ws_host[..],"\n"));
    assert(reader.session.user_id[..] == b.user_id[..] && reader.session.server_url[..] == url &&
           reader.session.app_key[..] == setting.app_key[..] && reader.session.org_id[..] == "100001" &&
           reader.session.authorization[..] == b.authorization[..] && reader.session.kchat_token[..] == b.kchat_token[..]);
    mobile_session::update_visibility(reader,mobile_nav::SCREEN_TABS,false,false,0,false);
    wait_ready(reader,peer);
    write_stdout("android_live: cold start session restored automatically, reader connected\n");
    chat_state::open_or_create_conversation(reader,peer,a.user_id[..],1,"Sender");
    wait_ready(reader,peer);
    assert(reader.messages.len == 1 && reader.messages[0].text[..] == body && reader.messages[0].msg_id[..] == delivered[..]);
    // A one-line preview must not split the emoji in a received message.
    let received = reader.messages[0].text;
    let end = link_preview::utf8_safe_prefix(received[..],received.len-1);
    assert(end == received.len-4 && received[end..] == "😀");
    assert(!chat_state::resume_reads(reader,peer));
    mobile_session::update_visibility(reader,mobile_nav::SCREEN_CHAT,false,false,0,false);
    assert(chat_state::resume_reads(reader,peer));
    wait_ready(reader,peer);
    write_stdout("android_live: PASS reconnect, one delivery, draft and read state\n");
}
