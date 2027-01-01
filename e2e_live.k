// Live End-to-End Test: Pure-K KChat Client <-> kfik Unified Gateway (:9000) <-> KBoot DDD Services
// Exercises real HTTP/WS/Protobuf3/XOR, two concurrent clients, all IM features,
// and UI-driven Auth -> WS -> Send -> Receive -> Render flow.

import std;
import tests.live_wallet;
import os;
import time;
import kgpui;
import server.domain.eth_wallet;
import src.domain.protocol;
import src.domain.message;
import src.domain.crypto_pay;
import src.domain.json_codec;
import src.domain.thumbnail;
import src.domain.voice;
import src.application.voice_note;
import src.domain.translator;
import src.domain.link_preview;
import src.infrastructure.api_client;
import src.infrastructure.attachments;
import src.infrastructure.ws_client;
import src.application.chat_state;
import src.application.mobile_session;
import src.domain.mobile_nav;
import src.interfaces.ui;
import src.interfaces.window_frame;

fn wait_event_kind(wsc: ws_client::WsClient&, kind: i32, tag_match: const u8[:], out: ws_client::WsEvent&) -> bool {
    let start = time::monotonic_ns();
    var evs: ws_client::WsEvent[>..] = [];
    while (time::monotonic_ns() - start) < 6000000000 {
        let _ = ws_client::poll(wsc, 30, evs);
        for ev in evs {
            if ev.kind == kind {
                if kind == ws_client::EV_INCOMING_MSG && ev.down_msg.msg_type[..] == message::MSG_SYS { continue; }
                if tag_match.len == 0 || ev.tag[..] == tag_match || ev.client_uid[..] == tag_match {
                    out = ev;
                    return true;
                }
            }
        }
        sleep_ms(10);
    }
    return false;
}

// Exercise retired presets without contacting the retired host or using real credentials.
fn check_login_gateway_migration() {
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-gateway-", dir));
    defer { let _ = os::remove_dir_all(dir[..]); };
    var st = chat_state::KChatState { .. };
    var wsc = ws_client::WsClient { .. };
    let old_root = str(chat_state::PREVIOUS_SERVER_URL, "/");
    let custom = str(chat_state::PREVIOUS_SERVER_URL, "/custom");
    var prefs = preferences::Desktop { device_id: "gateway-test", .. };
    chat_state::set256(prefs.server_url, old_root);
    var saved = preferences::SavedSession { user_id: "test", app_key: "test", authorization: "fixture", kchat_token: "fixture", .. };
    chat_state::set512(saved.server_url, chat_state::PREVIOUS_SERVER_URL);
    var pending = preferences::SavedOutbox { .. };
    pending.items.push(preferences::OutboxEntry { client_uid: "old-message", target_id: "test", .. });
    assert(preferences::save(dir[..], prefs) && preferences::save_session(dir[..], saved));
    assert(preferences::save_outbox(dir[..], pending));
    assert(preferences::load(dir[..], prefs) && preferences::load_session(dir[..], saved));
    var rejected = false;
    assert(!chat_state::restore_session(st, wsc, saved, rejected) && rejected && !st.session.active);
    assert(chat_state::migrate_gateway(dir[..], prefs, saved, true));
    assert(saved.authorization.len == 0 && saved.kchat_token.len == 0);
    assert(!preferences::load_session(dir[..], saved));
    assert(preferences::load(dir[..], prefs) && prefs.device_id[..] == "gateway-test");
    assert(prefs.server_url[..] == chat_state::DEFAULT_SERVER_URL);
    assert(!preferences::load_outbox(dir[..], pending));
    assert(file_exists(str(dir[..], "/outbox-retired.json")));
    assert(chat_state::migrate_gateway(dir[..], prefs, saved, false));

    // A valid custom session owns its queue even if a stale preset remains in preferences.
    saved = preferences::SavedSession { user_id: "test", app_key: "test", authorization: "fixture", kchat_token: "fixture", .. };
    chat_state::set512(saved.server_url, custom);
    chat_state::set256(prefs.server_url, old_root);
    pending.items.push(preferences::OutboxEntry { client_uid: "custom-message", target_id: "test", .. });
    assert(preferences::save_session(dir[..], saved) && preferences::save_outbox(dir[..], pending));
    assert(chat_state::migrate_gateway(dir[..], prefs, saved, true));
    assert(preferences::load_session(dir[..], saved) && saved.server_url[..] == custom);
    assert(preferences::load_outbox(dir[..], pending) && pending.items.len == 1);
    assert(pending.items[0].client_uid[..] == "custom-message");

    // Conversely, a retired session cannot overwrite an explicit custom login URL.
    chat_state::set256(prefs.server_url, custom);
    chat_state::set512(saved.server_url, old_root);
    assert(preferences::save(dir[..], prefs) && preferences::save_session(dir[..], saved));
    assert(chat_state::migrate_gateway(dir[..], prefs, saved, true));
    assert(!preferences::load_session(dir[..], saved) && !preferences::load_outbox(dir[..], pending));
    assert(preferences::load(dir[..], prefs) && prefs.server_url[..] == custom);
    chat_state::apply_saved_gateway(st, prefs.server_url[..]);
    assert(chat_state::gateway_health_url(st) == custom);
    chat_state::apply_saved_gateway(st, "http://localhost:9100/custom");
    assert(chat_state::gateway_health_url(st) == "http://localhost:9100/custom");

    // A signed-out installation can still have queued messages from the retired preset.
    let orphan_dir = str(dir[..], "/signed-out");
    chat_state::set256(prefs.server_url, chat_state::PREVIOUS_SERVER_URL);
    pending.items.push(preferences::OutboxEntry { client_uid: "orphan", target_id: "test", .. });
    assert(preferences::save(orphan_dir, prefs) && preferences::save_outbox(orphan_dir, pending));
    assert(chat_state::migrate_gateway(orphan_dir, prefs, saved, false));
    assert(preferences::load(orphan_dir, prefs) && prefs.server_url[..] == chat_state::DEFAULT_SERVER_URL);
    assert(!preferences::load_outbox(orphan_dir, pending));

    // Legacy HTTP on the same production host upgrades seamlessly to HTTPS without clearing session or outbox.
    let https_dir = str(dir[..], "/https-upgrade");
    prefs = preferences::Desktop { device_id: "upgrade-test", .. };
    chat_state::set256(prefs.server_url, chat_state::LEGACY_HTTP_SERVER_URL);
    saved = preferences::SavedSession { user_id: "u1", app_key: "kchat", authorization: "tok1", kchat_token: "kt1", .. };
    chat_state::set512(saved.server_url, chat_state::LEGACY_HTTP_SERVER_URL);
    chat_state::set256(saved.ws_host, "212.74.39.37:80");
    pending.items.clear();
    pending.items.push(preferences::OutboxEntry { client_uid: "keep-msg", target_id: "u2", .. });
    assert(preferences::save(https_dir, prefs) && preferences::save_session(https_dir, saved) && preferences::save_outbox(https_dir, pending));
    assert(chat_state::migrate_gateway(https_dir, prefs, saved, true));
    assert(preferences::load(https_dir, prefs) && prefs.server_url[..] == chat_state::DEFAULT_SERVER_URL);
    assert(preferences::load_session(https_dir, saved) && saved.server_url[..] == chat_state::DEFAULT_SERVER_URL);
    assert(saved.ws_host[..] == "wss://212.74.39.37" && saved.authorization[..] == "tok1");
    assert(preferences::load_outbox(https_dir, pending) && pending.items.len == 1);

    // Legacy HTTP gateway with explicit :9000 port also upgrades, including a stale :9000 ws_host.
    chat_state::set256(prefs.server_url, "http://212.74.39.37:9000");
    chat_state::set512(saved.server_url, "http://212.74.39.37:9000");
    chat_state::set256(saved.ws_host, "http://212.74.39.37:9000");
    assert(preferences::save(https_dir, prefs) && preferences::save_session(https_dir, saved));
    assert(chat_state::migrate_gateway(https_dir, prefs, saved, true));
    assert(preferences::load(https_dir, prefs) && prefs.server_url[..] == chat_state::DEFAULT_SERVER_URL);
    assert(preferences::load_session(https_dir, saved) && saved.server_url[..] == chat_state::DEFAULT_SERVER_URL);
    assert(saved.ws_host[..] == "wss://212.74.39.37" && saved.authorization[..] == "tok1");
    assert(preferences::load_outbox(https_dir, pending) && pending.items.len == 1);

    // Custom non-gateway ports on the same host are left untouched.
    chat_state::set256(prefs.server_url, "http://212.74.39.37:8080");
    chat_state::set512(saved.server_url, "http://212.74.39.37:8080");
    assert(preferences::save(https_dir, prefs) && preferences::save_session(https_dir, saved));
    assert(chat_state::migrate_gateway(https_dir, prefs, saved, true));
    assert(preferences::load(https_dir, prefs) && prefs.server_url[..] == "http://212.74.39.37:8080");
    assert(preferences::load_session(https_dir, saved) && saved.server_url[..] == "http://212.74.39.37:8080");
}

// Drive the desktop worker boundary without a socket. The live send path below
// covers real uploads and delivery. Here we can force failure and late events.
fn check_attachment_queue_transitions() {
    var st = chat_state::KChatState { .. };
    var ws = ws_client::WsClient { .. };
    st.session.active = true;
    st.session.user_id = "sender";
    st.has_active_conv = true;
    st.active_target = "chat";
    st.active_ch_type = 1;
    st.async_net_enabled = true;
    st.in_composer = "caption A";
    st.attachment_name = "sample.bin";
    st.attachment_bytes.append("first");
    assert(chat_state::queue_attachment(st));
    st.attachment_name = "sample.bin";
    st.attachment_bytes.append("second");
    assert(chat_state::queue_attachment(st));
    assert(chat_state::draft_attachment_count(st) == 2 && st.draft_attachment_data.len == 11);
    assert(!chat_state::send_composer(st, ws) && !chat_state::draft_attachment_busy(st));
    assert(st.in_composer[..] == "caption A" && st.outbox.len == 0);
    ws.connected = true;
    assert(chat_state::send_composer(st, ws));
    assert(!chat_state::send_composer(st, ws) && !chat_state::remove_draft_attachment(st, 0));
    assert(chat_state::begin_draft_upload(st) == 0 && chat_state::begin_draft_upload(st) == -1);
    let first = st.draft_attachments[0].client_uid;
    let second = st.draft_attachments[1].client_uid;
    assert(first[..] != second[..]);
    st.draft_publish_uid = first;
    st.draft_publish_kind = "kchat:file";
    st.draft_publish_body = "{\"name\":\"sample.bin\",\"size\":5}";
    // Same target ID but a different channel must have an independent draft.
    chat_state::save_draft(st);
    st.active_ch_type = 2;
    chat_state::restore_draft(st);
    st.in_composer = "caption B";
    assert(chat_state::draft_attachment_count(st) == 0 && !chat_state::draft_attachment_busy(st));
    assert(!chat_state::remove_draft_attachment(st, 1));
    st.attachment_name = "separate.bin";
    st.attachment_bytes.append("third");
    assert(chat_state::queue_attachment(st));
    var ack = ws_client::WsEvent { kind: ws_client::EV_PUBLISH_ACK, client_uid: second, msg_id: "ack-one", .. };
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.draft_attachments.len == 3 && st.draft_publish_uid[..] == first[..]);
    ack.client_uid = first;
    st.session.user_id = "other";
    chat_state::handle_ws_event(st, ws, ack);
    assert(chat_state::draft_attachment_count(st) == 0 && st.draft_attachments.len == 3);
    st.session.user_id = "sender";
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.draft_attachments.len == 2 && st.draft_upload_id == 0);
    assert(st.messages.len == 1 && st.messages[0].channel_type == 1 && st.messages[0].msg_id[..] == "ack-one");
    assert(chat_state::draft_attachment_bytes(st, 0) == "second" && chat_state::draft_attachment_bytes(st, 1) == "third");
    assert(chat_state::draft_attachment_index(st, 0) == 1 && st.in_composer[..] == "caption B");
    assert(chat_state::begin_draft_upload(st) == 0 && st.att_upload_channel == 1);
    st.draft_publish_uid = second;
    ack.client_uid = second;
    ack.code = 12005;
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.draft_attachments[0].failed && !st.draft_attachments[1].failed);
    assert(chat_state::begin_draft_upload(st) == -1 && st.in_composer[..] == "caption B");
    assert(chat_state::remove_draft_attachment(st, 1));
    chat_state::save_draft(st);
    st.active_ch_type = 1;
    chat_state::restore_draft(st);
    assert(st.in_composer[..] == "caption A" && chat_state::draft_attachment_count(st) == 1);
    assert(chat_state::send_composer(st, ws) && chat_state::begin_draft_upload(st) == 0);
    assert(st.draft_attachments[0].client_uid[..] == second[..]);
    assert(chat_state::expire_draft_upload(st, st.draft_upload_started + 120001));
    assert(st.draft_attachments[0].failed && chat_state::begin_draft_upload(st) < 0);
    assert(chat_state::send_composer(st, ws) && chat_state::begin_draft_upload(st) == 0);
    st.draft_publish_uid = second;
    assert(!chat_state::expire_draft_upload(st, st.draft_upload_started + 29999));
    assert(chat_state::expire_draft_upload(st, st.draft_upload_started + 30000));
    ack.code = 0;
    ack.msg_id = "late-ack";
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.messages.len == 1 && st.draft_attachments[0].failed && st.in_composer[..] == "caption A");
    assert(chat_state::send_composer(st, ws) && chat_state::begin_draft_upload(st) == 0);
    st.draft_publish_uid = second;
    let lost = ws_client::WsEvent { kind: ws_client::EV_DISCONNECTED, reason: "offline", .. };
    chat_state::handle_ws_event(st, ws, lost);
    assert(st.draft_attachments[0].failed && st.draft_publish_uid.len == 0 && st.draft_upload_id == 0);
    assert(chat_state::begin_draft_upload(st) < 0 && st.outbox.len == 0);
    ws.connected = true;
    assert(chat_state::send_composer(st, ws) && chat_state::begin_draft_upload(st) == 0);
    st.draft_upload_seq = 19;
    chat_state::logout(st, ws);
    assert(st.draft_attachments.len == 0 && st.draft_attachment_data.len == 0 && st.draft_upload_seq == 0);
    assert(st.draft_upload_id == 0 && st.draft_publish_uid.len == 0 && st.outbox.len == 0);
    assert(!chat_state::publish_draft_upload(st, ws, "attachment:stale", "", 0, 0));
    assert(chat_state::draft_attachment_fits(0, attachments::LIMIT, 0, 31, 8));
    assert(!chat_state::draft_attachment_fits(0, 1, 0, 9, 9));
    assert(!chat_state::draft_attachment_fits(0, 1, 0, 32, 0));
    assert(!chat_state::draft_attachment_fits(67108863, 1, 1, 8, 1));
}

fn check_attachment_group_captions() {
    var st = chat_state::KChatState { .. };
    var ws = ws_client::WsClient { .. };
    var field: i32 = kchat_ui::FLD_COMPOSER;
    st.session.active = true;
    st.session.user_id = "sender";
    st.nav = chat_state::NAV_CHATS;
    st.has_active_conv = true;
    st.active_target = "source";
    st.active_ch_type = 2;
    st.async_net_enabled = true;
    st.in_composer = "@first hello";
    st.mentions.push(chat_state::Mention { group_id: "source", user_id: "id-one", end: 6, .. });
    st.group_silent = true;
    st.group_role = 0;
    ws.connected = true;
    assert(!chat_state::send_composer(st, ws) && st.outbox.len == 0 && st.messages.len == 0);
    st.attachment_name = "group.bin";
    st.attachment_bytes.append("group contents");
    assert(chat_state::queue_attachment(st));
    // Enter and the send button use the same action. A mute must also block uploads.
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_SEND_MSG));
    assert(!chat_state::draft_attachment_busy(st) && chat_state::begin_draft_upload(st) == -1);
    assert(st.in_composer[..] == "@first hello" && st.mentions.len == 1);
    st.group_role = 1;
    assert(kchat_ui::handle_action(st, ws, field, kchat_ui::ACT_SEND_MSG));
    assert(chat_state::begin_draft_upload(st) == 0 && st.att_upload_channel == 2);
    assert(find(st.draft_attachments[0].caption[..], "id-one") >= 0);
    st.draft_publish_uid = st.draft_attachments[0].client_uid;
    st.draft_publish_kind = "kchat:file";
    st.draft_publish_body = "{\"name\":\"group.bin\",\"size\":14}";
    chat_state::save_draft(st);
    st.active_target = "foreground";
    chat_state::restore_draft(st);
    st.in_composer = "@second hello";
    st.mentions.push(chat_state::Mention { group_id: "foreground", user_id: "id-two", end: 7, .. });
    // Only the final text publish uses the local demo transport. The live
    // multi-file test below separately checks receipt by a second account.
    st.demo = true;
    var ack = ws_client::WsEvent { kind: ws_client::EV_PUBLISH_ACK, client_uid: st.draft_publish_uid, msg_id: "group-ack", .. };
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.draft_attachments.len == 0 && st.drafts.len == 0 && st.messages.len == 2);
    assert(st.messages[1].conv_target[..] == "source" && st.messages[1].channel_type == 2);
    assert(st.messages[1].text[..] == "@first hello" && st.in_composer[..] == "@second hello");
    assert(st.mentions.len == 1 && st.mentions[0].user_id[..] == "id-two");
    st.demo = false;
    st.group_silent = false;
    st.group_role = 0;
    st.attachment_name = "file.bin";
    st.attachment_bytes.append("one");
    assert(chat_state::queue_attachment(st));
    assert(chat_state::send_composer(st, ws) && chat_state::begin_draft_upload(st) == 0);
    st.draft_publish_uid = st.draft_attachments[0].client_uid;
    st.draft_publish_kind = "kchat:file";
    st.draft_publish_body = "{\"name\":\"file.bin\",\"size\":3}";
    ack.client_uid = st.draft_publish_uid;
    ack.msg_id = "edited-ack";
    st.attachment_name = "later.bin";
    st.attachment_bytes.append("later");
    assert(chat_state::queue_attachment(st));
    assert(kchat_ui::handle_text_input(st, field, "!"));
    chat_state::handle_ws_event(st, ws, ack);
    assert(st.messages.len == 3 && st.outbox.len == 0 && st.in_composer[..] == "@second hello!");
    assert(st.mentions.len == 1 && st.draft_attachments.len == 1 && !chat_state::draft_attachment_busy(st));
    assert(chat_state::begin_draft_upload(st) == -1 && chat_state::draft_attachment_bytes(st, 0) == "later");
}

fn check_row_sync(sender: ws_client::WsClient&, receiver: ws_client::WsClient&, target: const u8[:]) {
    var st = chat_state::KChatState { .. };
    var row = chat_state::ConversationItem { channel_type:1, .. };
    chat_state::set128(row.target_id,target);
    st.conversations.push(row);
    var q: u8[>..] = [];
    var ev = ws_client::WsEvent { .. };
    for round in 2 {
        let enabled = round == 0;
        for op in 3 {
            let topic = if op == 0 { "top_convers" } else if op == 1 { "undisturb_convers" }
                else if enabled { "mark_unread" } else { "clear_unread" };
            let kind = if op == 1 { "undisturb" } else { topic };
            if op == 1 { protocol::enc_undisturb(target,1,enabled,q); }
            else if op == 2 && enabled { protocol::enc_mark_unread(target,1,q); }
            else { protocol::enc_conver_action(target,1,op == 0,enabled,q); }
            assert(ws_client::query(sender,topic,topic,"",q[..]));
            assert(wait_event_kind(sender,ws_client::EV_QUERY_ACK,topic,ev) && ev.code == 0);
            assert(wait_event_kind(receiver,ws_client::EV_CONV_SYNC,"",ev));
            assert(find(ws_client::reply_data(receiver,ev),kind) >= 0);
            chat_state::handle_ws_event(st,receiver,ev);
            if op == 0 { assert(st.conversations[0].is_top == enabled); }
            if op == 1 { assert(st.conversations[0].undisturb == enabled); }
            if op == 2 { assert(st.conversations[0].unread_tag == enabled && st.conversations[0].unread_count == 0); }
        }
    }
    write_stdout("inbox sync: pin, mute and unread toggled on both devices\n");
}

fn check_hidden_messages(receiver: ws_client::WsClient&, first: const u8[:], second: const u8[:]) {
    var st = chat_state::KChatState { .. };
    var msg = chat_state::ChatMessage { .. };
    chat_state::set128(msg.msg_id,first);
    st.messages.push(msg);
    chat_state::set128(msg.msg_id,second);
    st.messages.push(msg);
    st.messages.push(chat_state::ChatMessage { msg_id:"keep",.. });
    var events: ws_client::WsEvent[>..] = [];
    let start = time::monotonic_ns();
    while st.messages.len > 1 && time::monotonic_ns()-start < 6000000000 {
        let _ = ws_client::poll(receiver,30,events);
        for event in events {
            if event.kind == ws_client::EV_CONV_SYNC { chat_state::handle_ws_event(st,receiver,event); }
        }
    }
    assert(st.messages.len == 1 && st.messages[0].msg_id[..] == "keep");
    write_stdout("inbox sync: second device hid only the two selected messages\n");
}

fn main() {
    check_login_gateway_migration();
    check_attachment_queue_transitions();
    check_attachment_group_captions();
    var server: u8[>..] = [];
    if !env("KCHAT_SERVER_URL", server) || server.len == 0 {
        server.clear();
        server.append("http://127.0.0.1:9000");
    }

    var err: u8[>..] = [];
    // 1. Health & Organization resolution
    assert(api_client::health_check(server[..], err));
    var setting = api_client::ServerSetting { .. };
    assert(api_client::resolve_org(server[..], "100001", setting, err));
    assert(setting.app_key[..] == "kchat");

    // 2. KChat Wallet EIP-191 Login for Alice & Bob (and verify legacy password routes disabled)
    let ts = time::wall_ns() / 1000000;
    var a_priv: u8[>..] = []; var a_addr: u8[>..] = [];
    var b_priv: u8[>..] = []; var b_addr: u8[>..] = [];
    live_wallet::make_test_privkey(ts, "alice", a_priv, a_addr);
    live_wallet::make_test_privkey(ts, "bob", b_priv, b_addr);

    let base_api = api_client::make_client(server[..], setting.app_key[..], "");
    var a_auth = api_client::AuthResult { .. };
    var b_auth = api_client::AuthResult { .. };
    assert(!api_client::register(base_api, "legacy_disabled", "pass1234", a_auth, err));
    assert(!api_client::login(base_api, "legacy_disabled", "pass1234", a_auth, err));
    assert(live_wallet::wallet_login_e2e(base_api, a_priv[..], a_addr[..], a_auth, err));
    assert(a_auth.address[..] == a_addr[..]);
    assert(live_wallet::wallet_login_e2e(base_api, b_priv[..], b_addr[..], b_auth, err));
    assert(b_auth.address[..] == b_addr[..]);

    let a_api = api_client::make_client(server[..], setting.app_key[..], a_auth.authorization[..]);
    let b_api = api_client::make_client(server[..], setting.app_key[..], b_auth.authorization[..]);

    // 3. Navigator, profile, user search (by wallet address), friend lifecycle, online status
    var nav: api_client::StrItem[>..] = [];
    assert(api_client::navigator_servers(a_api, a_auth.kchat_token[..], nav, err));
    assert(nav.len > 0);
    assert(api_client::update_profile(a_api, "Alice PureK", "", err));

    var found_users: api_client::UserItem[>..] = [];
    assert(api_client::search_users(a_api, b_addr[..], found_users, err));
    assert(found_users.len > 0 && found_users[0].account[..] == b_addr[..]);

    assert(api_client::apply_friend(a_api, b_auth.user_id[..], err));
    var pending: api_client::UserItem[>..] = [];
    assert(api_client::list_friends(a_api,pending,err) && pending.len == 0);
    assert(api_client::list_requests(b_api,pending,err) && pending.len == 1 && !pending[0].outgoing);
    assert(api_client::confirm_friend(b_api,a_auth.user_id[..],true,err));
    assert(api_client::set_friend_display_name(a_api, b_auth.user_id[..], "Bob Remark", err));
    var friends: api_client::UserItem[>..] = [];
    assert(api_client::list_friends(a_api, friends, err));
    var has_bob = false;
    for f in friends { if f.user_id[..] == b_auth.user_id[..] { has_bob = f.display_name[..] == "Bob Remark"; } }
    assert(has_bob);

    // 4. Group creation, invite, members, announcement, mute, admin
    var mids: api_client::StrItem[>..] = [];
    mids.push(api_client::make_str_item(a_auth.user_id[..]));
    var grp = api_client::GroupItem { .. };
    assert(api_client::create_group(a_api, "KChat Pure-K Squad", mids[..], grp, err));
    assert(grp.group_id.len > 0);

    var inv: api_client::StrItem[>..] = [];
    inv.push(api_client::make_str_item(b_auth.user_id[..]));
    assert(api_client::invite_group_members(a_api, grp.group_id[..], inv[..], err));

    var gmembers: api_client::UserItem[>..] = [];
    assert(api_client::list_group_members(a_api, grp.group_id[..], gmembers, err));
    assert(gmembers.len >= 2);

    assert(api_client::set_group_announcement(a_api, grp.group_id[..], "Pure-K KChat Announcement", err));
    var ann: u8[>..] = [];
    assert(api_client::get_group_announcement(a_api, grp.group_id[..], ann, err));
    assert(ann[..] == "Pure-K KChat Announcement");

    assert(api_client::set_group_mute(a_api, grp.group_id[..], true, err));
    assert(api_client::set_group_mute(a_api, grp.group_id[..], false, err));
    assert(api_client::set_group_admin(a_api, grp.group_id[..], b_auth.user_id[..], true, err));
    assert(api_client::set_group_admin(a_api, grp.group_id[..], b_auth.user_id[..], false, err));

    // 5. File upload & feedback
    var up = api_client::UploadedFile { .. };
    assert(api_client::upload_file(a_api, "pure-k-kchat-attachment-payload", up, err));
    assert(find(up.url[..], "/files/") >= 0);
    assert(api_client::submit_feedback(a_api, "Pure-K KChat E2E feedback", err));

    // 6. Real-time binary Protobuf3 + XOR WebSocket between Alice & Bob
    var ws_a = ws_client::WsClient { .. };
    var ws_b = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws_a);
    defer ws_client::disconnect(ws_b);

    assert(ws_client::connect(ws_a, nav[0].val[..], setting.app_key[..], a_auth.kchat_token[..], "dev-a", err));
    assert(ws_client::connect(ws_b, nav[0].val[..], setting.app_key[..], b_auth.kchat_token[..], "dev-b", err));

    var ev = ws_client::WsEvent { .. };
    assert(wait_event_kind(ws_a, ws_client::EV_CONNECTED, "", ev));
    assert(wait_event_kind(ws_b, ws_client::EV_CONNECTED, "", ev));

    // Online status check after WS connect
    var check_ids: api_client::StrItem[>..] = [];
    check_ids.push(api_client::make_str_item(b_auth.user_id[..]));
    var onl_list: api_client::OnlineItem[>..] = [];
    assert(api_client::query_online_status(a_api, check_ids[..], onl_list, err));
    assert(onl_list.len == 1 && onl_list[0].is_online);

    // 7. Private message real-time send & live push
    var payload: u8[>..] = [];
    message::build_text_payload("Hello from Pure-K KChat!", false, "", "", false, payload);
    assert(ws_client::publish(ws_a, "p_msg", b_auth.user_id[..], message::MSG_TEXT, payload[..], 3, "pk-1"));

    assert(wait_event_kind(ws_a, ws_client::EV_PUBLISH_ACK, "pk-1", ev));
    assert(ev.code == 0 && ev.msg_id.len > 0);
    let msg_id = ev.msg_id;

    assert(wait_event_kind(ws_b, ws_client::EV_INCOMING_MSG, "", ev));
    assert(ev.down_msg.msg_id[..] == msg_id[..]);
    assert(find(ev.down_msg.msg_content[..], "Hello from Pure-K KChat!") >= 0);

    // 8. Group message real-time send & live push
    var gpay: u8[>..] = [];
    message::build_text_payload("Hello Pure-K Group!", false, "", "", true, gpay);
    assert(ws_client::publish(ws_a, "g_msg", grp.group_id[..], message::MSG_TEXT, gpay[..], 3, "pk-g1"));
    assert(wait_event_kind(ws_a, ws_client::EV_PUBLISH_ACK, "pk-g1", ev));
    assert(ev.code == 0);
    assert(wait_event_kind(ws_b, ws_client::EV_INCOMING_MSG, "", ev));
    assert(find(ev.down_msg.msg_content[..], "Hello Pure-K Group!") >= 0);
    let grp_mid = ev.down_msg.msg_id;

    // 9. Reactions, Favorites, Pin, Read Receipt, Edit, Recall, Tags, Conversations, History
    var q: u8[>..] = [];
    protocol::enc_msg_ext(msg_id[..], "+1", "+1", q);
    assert(ws_client::query(ws_b, "ext1", "msg_exset", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "ext1", ev) && ev.code == 0);

    protocol::enc_qry_msg_exset_one(msg_id[..], q);
    assert(ws_client::query(ws_a, "extq", "qry_msg_exset", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "extq", ev) && ev.code == 0);
    var exts: protocol::MsgExtItemPb[>..] = [];
    protocol::decode_msg_exset_resp(ws_client::reply_data(ws_a, ev), exts);
    assert(exts.len >= 1 && exts[0].key[..] == "+1");

    protocol::enc_favorite_msg(msg_id[..], q);
    assert(ws_client::query(ws_b, "fav1", "add_favorite_msgs", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "fav1", ev) && ev.code == 0);

    protocol::enc_qry_favorites(20, q);
    assert(ws_client::query(ws_b, "favq", "qry_favorite_msgs", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "favq", ev) && ev.code == 0);
    var favs: protocol::FavoriteMsgPb[>..] = [];
    protocol::decode_favorite_msgs(ws_client::reply_data(ws_b, ev), favs);
    assert(favs.len >= 1);
    var saved_state = chat_state::KChatState { .. };
    saved_state.session.active = true;
    saved_state.favorites.append(favs[..]);
    let fav_idx = chat_state::favorite_index(saved_state,msg_id[..]);
    assert(fav_idx >= 0);
    chat_state::favorite_message(saved_state,ws_b,msg_id[..]);
    assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"del_fav",ev) && ev.code == 0);
    chat_state::handle_query_ack(saved_state,ws_b,"del_fav",ev.code,ws_client::reply_data(ws_b,ev));
    assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"qry_favs",ev) && ev.code == 0);
    protocol::decode_favorite_msgs(ws_client::reply_data(ws_b,ev),favs);
    for f in favs { assert(f.msg.msg_id[..] != msg_id[..]); }

    protocol::enc_top_msg(b_auth.user_id[..], 1, msg_id[..], q);
    assert(ws_client::query(ws_a, "pin1", "set_top_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "pin1", ev) && ev.code == 0);

    protocol::enc_top_msg(b_auth.user_id[..], 1, "", q);
    assert(ws_client::query(ws_a, "pinq", "get_top_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "pinq", ev) && ev.code == 0);
    var top_dm = protocol::DownMsgPb { .. };
    assert(protocol::decode_top_msg(ws_client::reply_data(ws_a, ev), top_dm) && top_dm.msg_id[..] == msg_id[..]);

    protocol::enc_mark_read_one(msg_id[..], q);
    assert(ws_client::query(ws_b, "rd1", "mark_read", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "rd1", ev) && ev.code == 0);

    protocol::enc_qry_read_detail(b_auth.user_id[..], 1, msg_id[..], q);
    assert(ws_client::query(ws_a, "rdq", "qry_read_detail", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "rdq", ev) && ev.code == 0);
    var rd = protocol::ReadDetailPb { .. };
    protocol::decode_read_detail(ws_client::reply_data(ws_a, ev), rd);
    assert(rd.read_count >= 1);

    protocol::enc_user_conver_tag("vip", "VIP", q);
    assert(ws_client::query(ws_a, "tag1", "create_user_conver_tags", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "tag1", ev) && ev.code == 0);

    assert(ws_client::query(ws_a, "tagq", "qry_user_conver_tags", "", ""));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "tagq", ev) && ev.code == 0);
    var tags: protocol::ConverTagPb[>..] = [];
    protocol::decode_conver_tags(ws_client::reply_data(ws_a, ev), tags);
    assert(tags.len >= 1);

    protocol::enc_qry_convers(50, q);
    assert(ws_client::query(ws_a, "convq", "qry_convers", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "convq", ev) && ev.code == 0);
    var convs: protocol::ConversationPb[>..] = [];
    protocol::decode_conversations_list(ws_client::reply_data(ws_a, ev), convs);
    assert(convs.len >= 2);

    protocol::enc_qry_hismsgs(b_auth.user_id[..], 1, 0, 20, q);
    assert(ws_client::query(ws_a, "hisq", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "hisq", ev) && ev.code == 0);
    var hist: protocol::DownMsgPb[>..] = [];
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_a, ev), hist);
    assert(hist.len >= 1);

    var mod_pay: u8[>..] = [];
    message::build_text_payload("Edited Pure-K message", false, "", "", false, mod_pay);
    protocol::enc_modify_msg(msg_id[..], message::MSG_TEXT, mod_pay[..], q);
    assert(ws_client::query(ws_a, "mod1", "modify_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "mod1", ev) && ev.code == 0);

    protocol::enc_recall_msg(msg_id[..], q);
    assert(ws_client::query(ws_a, "rec1", "recall_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "rec1", ev) && ev.code == 0);

    // 10. RTC room full signaling lifecycle
    var rid: u8[>..] = []; rid.append("kchat-k-rtc-"); format(rid, ts);
    protocol::enc_rtc_req(1, rid[..], "", q);
    assert(ws_client::query(ws_a, "rtc1", "rtc_create", rid[..], q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "rtc1", ev) && ev.code == 0);

    protocol::enc_rtc_req(1, rid[..], b_auth.user_id[..], q);
    assert(ws_client::query(ws_a, "rtc2", "rtc_invite", rid[..], q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "rtc2", ev) && ev.code == 0);

    assert(ws_client::query(ws_b, "rtc3", "rtc_accept", rid[..], ""));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "rtc3", ev) && ev.code == 0);

    assert(ws_client::query(ws_a, "rtc_q", "rtc_qry", rid[..], ""));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "rtc_q", ev) && ev.code == 0);
    var room = protocol::RtcRoomPb { .. };
    protocol::decode_rtc_room(ws_client::reply_data(ws_a, ev), room);
    assert(room.room_id[..] == rid[..] && room.members.len >= 2);

    assert(ws_client::query(ws_a, "rtc4", "rtc_hangup", rid[..], ""));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "rtc4", ev) && ev.code == 0);
    assert(ws_client::query(ws_b, "rtc5", "rtc_hangup", rid[..], ""));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "rtc5", ev) && ev.code == 0);

    // 11. Wallet re-login persistence, replay protection, tampered signature & legacy password rejection
    assert(!api_client::update_password(b_api, "pass1234", "pass5678", err));
    var b_ch = api_client::WalletChallenge { .. };
    assert(api_client::wallet_challenge(base_api, b_ch, err));
    var b_sig: u8[>..] = [];
    assert(eth_wallet::sign_personal(b_priv[..], b_ch.message[..], b_sig));
    // Tampered address or signature must fail
    var bad_auth = api_client::AuthResult { .. };
    assert(!api_client::wallet_verify(base_api, b_ch.challenge_id[..], a_addr[..], b_sig[..], bad_auth, err));
    var bad_sig: u8[>..] = [];
    bad_sig.append(b_sig[..]);
    bad_sig[10] = if bad_sig[10] == 'a' { 'b' } else { 'a' };
    assert(!api_client::wallet_verify(base_api, b_ch.challenge_id[..], b_addr[..], bad_sig[..], bad_auth, err));
    // Valid signature logs into exact same Bob user_id, and replaying the challenge fails
    var b_relogin = api_client::AuthResult { .. };
    assert(api_client::wallet_verify(base_api, b_ch.challenge_id[..], b_addr[..], b_sig[..], b_relogin, err));
    assert(b_relogin.user_id[..] == b_auth.user_id[..] && b_relogin.address[..] == b_addr[..]);
    assert(!api_client::wallet_verify(base_api, b_ch.challenge_id[..], b_addr[..], b_sig[..], bad_auth, err));

    // 12. Full UI + KChatState + live kfik-routed KChat wallet E2E flow:
    //     KChat wallet challenge -> EIP-191 Sign -> poll -> WS -> Send
    var app = kgpui::App<i64> { .. };
    var tree = kgpui::Tree { .. };
    var drv = kgpui::TestDriver { .. };
    var elements = kgpui::Elements { .. };
    assert(drv.open_test_driver(app, 1120, 740, 1));

    var ui_st = chat_state::KChatState { .. };
    // Exercise Android nonblocking writes through the live gateway.
    var ui_ws = ws_client::WsClient { nonblocking_tx: true, .. };
    defer ws_client::disconnect(ui_ws);
    var active_field: i32 = kchat_ui::FLD_NONE;

    var c_priv: u8[>..] = []; var c_addr: u8[>..] = [];
    live_wallet::make_test_privkey(ts, "charlie", c_priv, c_addr);
    chat_state::set256(ui_st.in_server, server[..]);
    chat_state::set64(ui_st.in_org, "100001");
    var ui_ch = api_client::WalletChallenge { .. };
    assert(api_client::wallet_challenge(base_api, ui_ch, err));
    chat_state::apply_auth_start_result(ui_st, true, base_api.app_key[..], server[..], ui_ch.challenge_id[..], ui_ch.poll_secret[..], "");
    assert(ui_st.wallet_pending && ui_st.wallet_challenge_id.len > 0);
    var c_sig: u8[>..] = [];
    assert(eth_wallet::sign_personal(c_priv[..], ui_ch.message[..], c_sig));
    var c_auth = api_client::AuthResult { .. };
    assert(api_client::wallet_verify(base_api, ui_st.wallet_challenge_id[..], c_addr[..], c_sig[..], c_auth, err));
    ui_st.wallet_next_poll = 0;
    assert(chat_state::tick_wallet_login(ui_st, ui_ws));
    assert(ui_st.session.active && !ui_st.wallet_pending && ui_st.session.wallet_address[..] == c_addr[..]);

    // Android starts the initial upgrade on a worker too.
    assert(ui_ws.dial_thread >= 0 && !ui_ws.handshaken);
    let wstart = time::monotonic_ns();
    while !ui_st.ws_connected && (time::monotonic_ns() - wstart) < 5000000000 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        let _ = chat_state::tick_reconnect(ui_st, ui_ws);
    }
    assert(ui_st.ws_connected);

    // Open conversation with Bob & send message through UI composer action
    chat_state::open_or_create_conversation(ui_st, ui_ws, b_auth.user_id[..], 1, "Bob");
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_COMPOSER, "Hello via KChat UI E2E!"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_FACES));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_FACE_BASE));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SEND_MSG));
    assert(ui_st.in_composer.len == 0);

    assert(ui_st.outbox.len == 1 && ui_st.outbox[0].client_uid[..] == ui_st.messages[0].client_uid[..]);

    // Verify Bob receives the UI-sent message live over WebSocket
    assert(wait_event_kind(ws_b, ws_client::EV_INCOMING_MSG, "", ev));
    assert(find(ev.down_msg.msg_content[..], "Hello via KChat UI E2E!🙂") >= 0);

    // Pump ack into UI state and render full Chats view
    for _ in 10 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
    }
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, ui_st, active_field));
    assert(tree.nodes.len > 20);

    assert(ui_st.messages.len == 1 && ui_st.messages[0].msg_id.len > 0);

    assert(ui_st.outbox.len == 0);

    // 13. Preserve an offline reply. While disconnected, receive more than one full page.
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_MSG_REPLY_BASE));
    assert(kchat_ui::handle_text_input(ui_st, active_field, "离线草稿"));
    ws_client::disconnect(ui_ws);
    assert(chat_state::pump_ws(ui_st, ui_ws, 0));
    assert(!ui_st.ws_connected);
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SEND_MSG));
    assert(ui_st.outbox.len == 1 && ui_st.in_composer.len == 0 && ui_st.messages.len == 2 && ui_st.messages[1].uncertain);
    // Clear queued test entry and restore unsent draft+reply to verify preservation across reconnect pagination.
    ui_st.outbox.clear();
    ui_st.messages.resize(1, chat_state::ChatMessage { .. });
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_MSG_REPLY_BASE));
    assert(kchat_ui::handle_text_input(ui_st, active_field, "离线草稿"));
    assert(ui_st.in_composer[..] == "离线草稿" && ui_st.has_reply && ui_st.messages.len == 1);
    var long_text: u8[>..] = [];
    for _ in 120 { long_text.append("离线消息"); }
    var large: u8[>..] = [];
    message::build_text_payload(long_text[..], false, "", "", false, large);
    var latencies: i64[>..] = [];
    for i in 51 {
        let cuid = str("offline-", i);
        let started = time::monotonic_ns();
        assert(ws_client::publish(ws_b, "p_msg", ui_st.session.user_id[..], message::MSG_TEXT, large[..], 3, cuid[..]));
        assert(wait_event_kind(ws_b, ws_client::EV_PUBLISH_ACK, cuid[..], ev));
        let elapsed = time::monotonic_ns() - started;
        assert(ev.code == 0 && ev.msg_seq == i + 2);
        var pos = latencies.len;
        latencies.push(elapsed);
        while pos > 0 && latencies[pos - 1] > elapsed {
            latencies[pos] = latencies[pos - 1];
            pos -= 1;
        }
        latencies[pos] = elapsed;
    }
    // Nearest rank, ceil(51 * 0.95) = 49. Includes the client poll interval.
    assert(latencies.len == 51);
    print("publish_ack samples=51 p95_us=", latencies[48] / 1000, " max_us=", latencies[50] / 1000, "\n");
    assert(latencies[48] <= 100000000);
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_REFRESH));
    let until = time::monotonic_ns() + 6000000000;
    while time::monotonic_ns() < until {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        // Production's main loop drives reconnect scheduling separately from
        // WebSocket I/O. Keep this live harness on the same state-machine path.
        let _ = chat_state::tick_reconnect(ui_st, ui_ws);
        if ui_st.ws_connected && !ui_st.history_busy && ui_ws.pending_qry.len == 0 { break; }
    }
    assert(ui_st.ws_connected && !ui_st.history_busy && ui_ws.pending_qry.len == 0);
    assert(ui_st.messages.len == 50 && ui_st.history_before == 3);
    assert(ui_st.in_composer[..] == "离线草稿" && ui_st.has_reply);
    for i in ui_st.messages.len {
        assert(ui_st.messages[i].msg_seq == i + 3);
        assert(ui_st.messages[i].text[..] == long_text[..]);
    }

    // Exercise the asynchronous reconnect path repeatedly. Wait for the
    // post-CONNECT bootstrap queries before the next cycle so later requests
    // cannot race an otherwise healthy socket.
    for cycle in 3 {
        let reconnect_start = time::monotonic_ns();
        ws_client::disconnect(ui_ws);
        if cycle == 1 {
            assert(chat_state::pump_ws(ui_st,ui_ws,0));
            assert(mobile_session::retry_now(ui_st,ui_ws));
            assert(!mobile_session::retry_now(ui_st,ui_ws));
        }
        let reconnect_until = time::monotonic_ns() + 12000000000;
        while time::monotonic_ns() < reconnect_until {
            let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
            let _ = chat_state::tick_reconnect(ui_st, ui_ws);
            if ui_st.ws_connected && ui_ws.connected && !ui_st.history_busy && ui_ws.pending_qry.len == 0 { break; }
        }
        assert(ui_st.ws_connected && ui_ws.connected && !ui_st.history_busy && ui_ws.pending_qry.len == 0);
        let recovery = time::monotonic_ns() - reconnect_start;
        print("reconnect cycle=", cycle, " elapsed_ms=", recovery / 1000000, "\n");
        assert(recovery <= 5000000000);
    }

    // Search beyond the loaded page without loading or marking intervening messages read.
    let search_start = ui_ws.next_idx;
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_FIND));
    assert(kchat_ui::handle_text_input(ui_st,active_field,"hello via kchat"));
    assert(chat_state::request_search(ui_st,ui_ws));
    assert(!chat_state::request_search(ui_st,ui_ws));
    for _ in 120 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,20);
        if ui_st.search_tag.len == 0 { break; }
    }
    assert(!ui_st.search_error && ui_st.search_hits.len == 1);
    assert(ui_st.search_hits[0].msg_seq == 1 && ui_st.messages.len == 50 && ui_st.history_before == 3);
    assert(kchat_ui::render_kchat(elements,tree,drv.state,drv.viewport,ui_st,active_field));
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_ARCHIVE));
    for _ in 120 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,20);
        if ui_st.search_tag.len == 0 { break; }
    }
    assert(ui_st.context_open && ui_st.messages.len == 52 && ui_st.located[..] == ui_st.reply_msg_id[..]);
    assert(ui_ws.next_idx == search_start+2 && ui_st.in_composer[..] == "离线草稿");
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_RESULTS));
    assert(ui_st.messages.len == 50 && ui_st.search_hits.len == 1 && ui_st.history_before == 3);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_FIND_CLEAR));
    assert(kchat_ui::handle_text_input(ui_st,active_field,"离线消息"));
    assert(chat_state::request_search(ui_st,ui_ws));
    assert(kchat_ui::handle_text_input(ui_st,active_field,"新关键词"));
    for _ in 120 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,20);
        if ui_ws.pending_qry.len == 0 { break; }
    }
    assert(ui_st.search_hits.len == 0 && ui_st.search_before < 0);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_FIND));

    // 14. One history query plus a single batch for reactions and one for read receipts.
    let before = ui_ws.next_idx;
    // Locate the original on the preceding page, coalescing extra requests.
    let original = ui_st.reply_msg_id;
    assert(original.len > 0);
    chat_state::locate(ui_st,ui_ws,original[..]);
    assert(ui_st.history_busy && ui_st.seek_id[..] == original[..]);
    assert(!kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_HISTORY));
    let deadline = time::monotonic_ns() + 6000000000;
    while ui_ws.pending_qry.len > 0 && time::monotonic_ns() < deadline {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
    }
    assert(ui_ws.pending_qry.len == 0 && ui_ws.next_idx == before + 3);
    assert(ui_st.messages.len == 52 && ui_st.history_before == 0);
    assert(ui_st.located[..] == original[..] && ui_st.jump_pending && ui_st.in_composer[..] == "离线草稿");
    assert(kchat_ui::render_kchat(elements,tree,drv.state,drv.viewport,ui_st,active_field));
    kchat_ui::position_history(ui_st,tree);
    assert(kgpui::scroll_handle(230).offset(tree).y > 0);
    for i in ui_st.messages.len { assert(ui_st.messages[i].msg_seq == i + 1); }
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SEND_MSG));
    assert(wait_event_kind(ws_b, ws_client::EV_INCOMING_MSG, "", ev));
    assert(find(ev.down_msg.msg_content[..], "离线草稿") >= 0);
    assert(find(ev.down_msg.msg_content[..], ui_st.messages[0].msg_id[..]) >= 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, ui_st, active_field));
    assert(kgpui::scroll_handle(230).max_offset(tree).y > 0);

    // 15. A recipient cannot recall the sender's message. Clear only after acknowledgment.
    protocol::enc_recall_msg(ev.down_msg.msg_id[..], q);
    assert(ws_client::query(ws_b, "foreign", "recall_msg", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "foreign", ev) && ev.code != 0);
    for _ in 30 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        if ui_ws.pending_pub.len == 0 { break; }
    }
    assert(ui_ws.pending_pub.len == 0 && ui_st.messages.len == 53);
    assert(ui_st.messages[52].quoted_id[..] == original[..]);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_QUOTE+52));
    assert(ui_st.located[..] == original[..]);
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_CONV_CLEAR));
    assert(ui_st.confirm_clear && ui_st.clear_target.len == 0);
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_CONV_CLEAR));
    assert(ui_st.clear_target.len > 0 && ui_st.messages.len == 53);
    for _ in 100 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        if ui_st.clear_target.len == 0 { break; }
    }
    assert(ui_st.messages.len == 0 && ui_st.clear_target.len == 0);
    protocol::enc_search_history(b_auth.user_id[..],1,0,"hello via kchat",0,30,q);
    assert(ws_client::query(ui_ws,"cleared-search","qry_search_history","",q[..]));
    assert(wait_event_kind(ui_ws,ws_client::EV_QUERY_ACK,"cleared-search",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ui_ws,ev),hist);
    assert(hist.len == 0);
    // Sidebar search is scoped to the authenticated viewer, not the thread owner.
    assert(ws_client::query(ui_ws,"global-cleared","qry_search_chats","","hello via kchat"));
    assert(wait_event_kind(ui_ws,ws_client::EV_QUERY_ACK,"global-cleared",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ui_ws,ev),hist);
    assert(hist.len == 0);
    assert(ws_client::query(ws_b,"global-peer","qry_search_chats","","离线消息"));
    assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"global-peer",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_b,ev),hist);
    assert(hist.len == 1 && hist[0].msg_seq == 52 && hist[0].target_id[..] == ui_st.session.user_id[..]);
    protocol::enc_search_history(ui_st.session.user_id[..],1,0,"离线消息",0,30,q);
    assert(ws_client::query(ws_b,"peer-search","qry_search_history","",q[..]));
    assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"peer-search",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_b,ev),hist);
    assert(hist.len == 30 && hist[0].msg_seq == 52 && hist[29].msg_seq == 23);
    protocol::enc_search_history(ui_st.session.user_id[..],1,hist[29].msg_seq,"离线消息",0,30,q);
    assert(ws_client::query(ws_b,"older-search","qry_search_history","",q[..]));
    assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"older-search",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_b,ev),hist);
    assert(hist.len == 21 && hist[0].msg_seq == 22 && hist[20].msg_seq == 2);
    protocol::enc_qry_hismsgs(b_auth.user_id[..], 1, 0, 100, q);
    assert(ws_client::query(ui_ws, "mine", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "mine", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ui_ws, ev), hist);
    assert(hist.len == 0);
    protocol::enc_qry_hismsgs(ui_st.session.user_id[..], 1, 0, 100, q);
    assert(ws_client::query(ws_b, "peer", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "peer", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_b, ev), hist);
    assert(hist.len == 53 && hist[0].msg_type[..] == message::MSG_TEXT);

    // 16. The next message crosses the clear boundary and survives resync.
    assert(ws_client::publish(ws_b, "p_msg", ui_st.session.user_id[..], message::MSG_TEXT, payload[..], 3, "after-clear"));
    assert(wait_event_kind(ws_b, ws_client::EV_PUBLISH_ACK, "after-clear", ev) && ev.code == 0);
    for _ in 100 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        if ui_st.messages.len > 0 { break; }
    }
    assert(ui_st.messages.len == 1 && ui_st.messages[0].msg_seq == 54);
    assert(ws_client::query(ui_ws, "sync", "sync_msgs", "", ""));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "sync", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ui_ws, ev), hist);
    assert(hist.len == 1 && hist[0].msg_seq == 54);

    // 17. Edit through the composer, then recall. Neither update creates another bubble.
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_COMPOSER, "original"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SEND_MSG));
    assert(wait_event_kind(ws_b, ws_client::EV_INCOMING_MSG, "", ev));
    let original_id = ev.down_msg.msg_id;
    for _ in 100 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        if ui_ws.pending_pub.len == 0 { break; }
    }
    assert(ui_st.messages.len == 2 && ui_st.messages[1].msg_id[..] == original_id[..]);
    protocol::enc_mark_read_one(original_id[..], q);
    for _ in 2 {
        assert(ws_client::query(ws_b, "read-live", "mark_read", "", q[..]));
        assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "read-live", ev) && ev.code == 0);
    }
    for _ in 100 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        if ui_st.messages[1].is_read { break; }
    }
    assert(ui_st.messages[1].is_read && ui_st.messages[1].read_count == 1);
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_MSG_EDIT_BASE + 1));
    assert(ui_st.has_editing && ui_st.in_composer[..] == "original");
    assert(kchat_ui::handle_text_input(ui_st, active_field, " edited"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SEND_MSG));
    assert(ui_st.pending_edit.len > 0 && ui_st.messages[1].text[..] == "original");
    assert(wait_event_kind(ws_b, ws_client::EV_MESSAGE_UPDATE, "", ev));
    assert(ev.down_msg.msg_id[..] == original_id[..] && find(ev.down_msg.msg_content[..], "original edited") >= 0);
    for _ in 100 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        if ui_st.pending_edit.len == 0 { break; }
    }
    assert(!ui_st.has_editing && ui_st.in_composer.len == 0 && ui_st.messages.len == 2);
    assert(ui_st.messages[1].is_edited && ui_st.messages[1].text[..] == "original edited");
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_MSG_RECALL_BASE + 1));
    assert(!ui_st.messages[1].is_recalled);
    assert(wait_event_kind(ws_b, ws_client::EV_MESSAGE_UPDATE, "", ev));
    assert(ev.down_msg.msg_id[..] == original_id[..] && ev.down_msg.msg_type[..] == message::MSG_RECALL_INFO);
    for _ in 100 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        if ui_st.messages[1].is_recalled { break; }
    }
    assert(ui_st.messages.len == 2 && ui_st.messages[1].is_recalled);
    assert(ui_st.conversations[0].preview[..] == "[已撤回消息]");

    protocol::enc_mark_read_one(grp_mid[..], q);
    assert(ws_client::query(ws_b, "group-read", "mark_read", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "group-read", ev) && ev.code == 0);

    // 18. Hide one message locally. A nonmember cannot read or publish to the group.
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_MSG_DEL_BASE));
    assert(ui_st.messages.len == 2 && ui_st.pending_delete.len > 0);
    for _ in 100 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        if ui_st.pending_delete.len == 0 { break; }
    }
    assert(ui_st.messages.len == 1 && ui_st.messages[0].is_recalled);
    protocol::enc_qry_hismsgs(b_auth.user_id[..], 1, 0, 100, q);
    assert(ws_client::query(ui_ws, "hidden", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "hidden", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ui_ws, ev), hist);
    assert(hist.len == 1 && hist[0].msg_type[..] == message::MSG_RECALL_INFO);
    protocol::enc_qry_hismsgs(ui_st.session.user_id[..], 1, 0, 100, q);
    assert(ws_client::query(ws_b, "peer2", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "peer2", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_b, ev), hist);
    assert(hist.len == 55 && hist[1].msg_seq == 54);
    protocol::enc_qry_hismsgs(grp.group_id[..], 2, 0, 20, q);
    assert(ws_client::query(ui_ws, "group-denied", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "group-denied", ev) && ev.code == 13001);
    assert(ws_client::publish(ui_ws, "g_msg", grp.group_id[..], message::MSG_TEXT, payload[..], 3, "not-member"));
    assert(wait_event_kind(ui_ws, ws_client::EV_PUBLISH_ACK, "not-member", ev) && ev.code == 13001);
    inv.clear();
    inv.push(api_client::make_str_item(ui_st.session.user_id[..]));
    assert(api_client::invite_group_members(a_api, grp.group_id[..], inv[..], err));
    protocol::enc_qry_hismsgs(grp.group_id[..], 2, 0, 20, q);
    assert(ws_client::query(ui_ws, "group-joined", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "group-joined", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ui_ws, ev), hist);
    var non_sys: i64 = 0;
    var has_sys = false;
    for hm in hist {
        if hm.msg_type[..] == message::MSG_SYS { has_sys = true; }
        else { non_sys += 1; assert(hm.read_count == 1 && !hm.is_read); }
    }
    assert(non_sys == 1 && has_sys);

    // 19. Create from a direct chat, invite another contact and verify the group boundary.
    let owner_api = chat_state::make_api(ui_st);
    assert(api_client::apply_friend(owner_api, b_auth.user_id[..], err));
    assert(api_client::apply_friend(owner_api, a_auth.user_id[..], err));
    assert(api_client::confirm_friend(b_api,ui_st.session.user_id[..],true,err));
    assert(api_client::confirm_friend(a_api,ui_st.session.user_id[..],true,err));
    assert(api_client::list_friends(owner_api, ui_st.friends, err));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_START_GROUP));
    assert(ui_st.picked.len == 1 && ui_st.picked[0].val[..] == b_auth.user_id[..]);
    assert(kchat_ui::handle_text_input(ui_st, active_field, "项目讨论"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SUBMIT_CREATE_GRP));
    assert(ui_st.active_ch_type == 2 && ui_st.group_members.len == 2 && chat_state::can_announce(ui_st));
    let team = ui_st.active_target;
    assert(!api_client::list_group_members(a_api, team[..], gmembers, err));
    assert(!api_client::invite_group_members(a_api, team[..], inv[..], err));
    inv.clear();
    inv.push(api_client::make_str_item(a_auth.user_id[..]));
    inv.push(api_client::make_str_item("missing-user-for-rollback"));
    assert(!api_client::invite_group_members(owner_api, team[..], inv[..], err));
    assert(api_client::list_group_members(owner_api, team[..], gmembers, err) && gmembers.len == 2);
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_INVITE));
    for i in ui_st.friends.len {
        if ui_st.friends[i].user_id[..] == a_auth.user_id[..] {
            assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_PICK_BASE+i));
        }
    }
    assert(ui_st.picked.len == 1);
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SUBMIT_CREATE_GRP));
    assert(ui_st.group_members.len == 3);
    let local_team = chat_state::group_index(ui_st,team[..]);
    assert(local_team >= 0 && ui_st.groups[local_team].faces.len == 3);
    var directory: api_client::GroupItem[>..] = [];
    assert(api_client::list_my_groups(a_api,directory,err));
    var mosaic = false;
    for g in directory {
        if g.group_id[..] == team[..] {
            mosaic = g.faces.len == 3 && g.faces[0].uid[..] == ui_st.session.user_id[..];
        }
    }
    assert(mosaic);
    protocol::enc_qry_convers(50, q);
    assert(ws_client::query(ws_a, "invite-inbox", "qry_convers", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "invite-inbox", ev) && ev.code == 0);
    protocol::decode_conversations_list(ws_client::reply_data(ws_a, ev), convs);
    var in_inbox = false;
    for ci in convs {
        if ci.channel_type == 2 && ci.target_id[..] == team[..] && ci.title[..] == "项目讨论" { in_inbox = true; }
    }
    assert(in_inbox);
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_ANNOUNCE, "周五同步"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SAVE_ANNOUNCE));
    assert(!api_client::set_group_announcement(a_api, team[..], "forbidden", err));
    assert(api_client::get_group_announcement(a_api, team[..], ann, err) && ann[..] == "周五同步");

    // 20. Type a mention, select its account, then forward a clean copy to a DM.
    assert(kchat_ui::handle_text_input(ui_st,active_field,"@"));
    assert(kchat_ui::handle_text_input(ui_st,active_field,b_auth.user_id[..]));
    assert(kchat_ui::choose_mention(ui_st));
    assert(ui_st.mentions.len == 1 && ui_st.mentions[0].user_id[..] == b_auth.user_id[..]);
    assert(kchat_ui::handle_text_input(ui_st, active_field, "Group ping"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SEND_MSG));
    assert(wait_event_kind(ws_b, ws_client::EV_INCOMING_MSG, "", ev));
    assert(find(ev.down_msg.msg_content[..], "mention_ids") >= 0 && find(ev.down_msg.msg_content[..], b_auth.user_id[..]) >= 0);
    assert(chat_state::mentions_user(ev.down_msg.msg_content[..], b_auth.user_id[..]));
    assert(!chat_state::mentions_user(ev.down_msg.msg_content[..], a_auth.user_id[..]));
    let ping_id = ev.down_msg.msg_id;
    var ping_index: i64 = -1;
    for attempt in 100 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
        for i in ui_st.messages.len { if ui_st.messages[i].msg_id[..] == ping_id[..] { ping_index = i; } }
        if ping_index >= 0 && !ui_st.history_busy { break; }
    }
    assert(ping_index >= 0);
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_FIND));
    assert(kchat_ui::handle_text_input(ui_st, active_field, "PING"));
    assert(kchat_ui::history_match(ui_st, ui_st.messages[ping_index]));
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_LOCATE+ping_index));
    assert(ui_st.located[..] == ping_id[..]);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_RESULTS));
    assert(ui_st.find_query[..] == "PING");
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_FIND));
    assert(kchat_ui::handle_text_input(ui_st, active_field, "保留草稿"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_MSG_FWD_BASE+ping_index));
    for i in ui_st.conversations.len {
        if ui_st.conversations[i].target_id[..] == b_auth.user_id[..] {
            assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_PICK_BASE+i));
        }
    }
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_FORWARD));
    assert(ui_st.modal == chat_state::MODAL_NONE && ui_st.in_composer[..] == "保留草稿");
    assert(wait_event_kind(ws_b, ws_client::EV_INCOMING_MSG, "", ev));
    assert(ev.down_msg.channel_type == 1 && find(ev.down_msg.msg_content[..], "Group ping") >= 0);
    assert(find(ev.down_msg.msg_content[..], "mention_ids") < 0);

    // 21. Choose an actual PNG in the client, publish in a group, download as a member.
    ui_st.modal = chat_state::MODAL_ATTACHMENT;
    assert(chat_state::browse_files(ui_st,"assets"));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, ui_st, active_field));
    for i in ui_st.file_entries.len {
        if ui_st.file_entries[i].name[..] == "kchat-flat-128.png" {
            assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_LOCAL_FILE+i));
            break;
        }
    }
    let png = embed_file("assets/kchat-flat-128.png");
    let photo_idx = chat_state::draft_attachment_index(ui_st, 0);
    assert(photo_idx >= 0 && ui_st.draft_attachments[photo_idx].image);
    assert(chat_state::draft_attachment_bytes(ui_st, photo_idx) == png);
    var rgba: u8[>..<] = [];
    let pw,ph,decoded = kgpui::decode_png(rgba,png);
    assert(decoded && pw == 128 && ph == 128);
    // The image picker uses the platform decoder. Its RGBA rounding may differ
    // from the portable PNG decoder used by the portrait fixture below.
    let expected_photo = str(chat_state::draft_attachment_thumbnail(ui_st, photo_idx));
    let thumb_w, thumb_h = thumbnail::dimensions(expected_photo);
    assert(thumb_w == pw && thumb_h == ph);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, ui_st, active_field));
    assert(ui_st.modal == chat_state::MODAL_NONE && ui_st.in_composer[..] == "保留草稿");
    // The user can still remove the text and send just the image.
    ui_st.in_composer.clear();
    chat_state::reset_cursor(ui_st);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_SEND_MSG));
    assert(chat_state::draft_attachment_busy(ui_st));
    assert(wait_event_kind(ws_b,ws_client::EV_INCOMING_MSG,"",ev));
    assert(ev.down_msg.msg_type[..] == message::MSG_IMG && ev.down_msg.channel_type == 2);
    let image_id = ev.down_msg.msg_id;
    var photo = chat_state::ChatMessage { .. };
    chat_state::down_msg_to_chat(ev.down_msg,b_auth.user_id[..],photo);
    assert(photo.photo_w == pw && photo.photo_h == ph);
    assert(ws_client::query(ws_b,"thumb","qry_thumbnail",image_id[..],""));
    assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"thumb",ev) && ev.code == 0);
    assert(ws_client::reply_data(ws_b,ev) == expected_photo);
    var received: u8[>..] = [];
    assert(attachments::download(b_api,image_id[..],png.len,received) && received[..] == png);
    var image_index: i64 = -1;
    for attempt in 100 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,20);
        for i in ui_st.messages.len { if ui_st.messages[i].msg_id[..] == image_id[..] { image_index = i; } }
        if image_index >= 0 { break; }
    }
    assert(image_index >= 0 && ui_st.messages[image_index].file_name[..] == "kchat-flat-128.png");
    assert(kchat_ui::render_kchat(elements,tree,drv.state,drv.viewport,ui_st,active_field));
    var card = kgpui::Rect { .. };
    for node in tree.nodes { if node.id == 100001+16*image_index { card = node.bounds; } }
    assert(card.w == 247 && card.h == 247);
    var keymap = kgpui::Keymap { .. };
    var contexts = kgpui::KeyContexts { .. };
    var router = kgpui::KeyRouter { .. };
    let _ = drv.simulate_click(app,tree,keymap,contexts,router,card.x+card.w/2,card.y+card.h/2) { signal =>
        kgpui::EventReply { .. }
    };
    assert(drv.actions.len == 1);
    let open_card = elements.element_action(tree,drv.actions[0]);
    assert(open_card == kchat_ui::ACT_VIEW_FILE+image_index);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,open_card));
    assert(ui_st.attachment_bytes[..] == png && ui_st.attachment_image);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_MODAL_CLOSE));

    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_MSG_FWD_BASE+image_index));
    for i in ui_st.conversations.len {
        if ui_st.conversations[i].target_id[..] == b_auth.user_id[..] {
            assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_PICK_BASE+i));
        }
    }
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_FORWARD));
    assert(wait_event_kind(ws_b,ws_client::EV_INCOMING_MSG,"",ev));
    assert(ev.down_msg.channel_type == 1 && ev.down_msg.msg_type[..] == message::MSG_IMG);
    assert(attachments::download(b_api,ev.down_msg.msg_id[..],png.len,received) && received[..] == png);
    assert(!attachments::download(a_api,ev.down_msg.msg_id[..],png.len,received));

    let private_id = ev.down_msg.msg_id;
    assert(ws_client::query(ws_a,"denied","qry_thumbnail",private_id[..],""));
    assert(wait_event_kind(ws_a,ws_client::EV_QUERY_ACK,"denied",ev) && ev.code != 0 && ws_client::reply_data(ws_a,ev).len == 0);
    assert(ws_client::query(ws_b,"forwarded","qry_thumbnail",private_id[..],""));
    assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"forwarded",ev) && ev.code == 0);
    assert(ws_client::reply_data(ws_b,ev) == expected_photo);

    // 22. Private binary attachment, access checks, and revocation on recall.
    let binary = "begin\0middle\r\nend";
    assert(chat_state::publish_attachment(ui_st,ui_ws,b_auth.user_id[..],1,"计划.bin",false,binary));
    assert(wait_event_kind(ws_b,ws_client::EV_INCOMING_MSG,"",ev));
    assert(ev.down_msg.msg_type[..] == message::MSG_FILE && ev.down_msg.channel_type == 1);
    let bin_id = ev.down_msg.msg_id;
    assert(!attachments::download(a_api,bin_id[..],binary.len,received));
    assert(attachments::download(b_api,bin_id[..],binary.len,received) && received[..] == binary);
    protocol::enc_recall_msg(bin_id[..],q);
    assert(ws_client::query(ui_ws,"rec-file","recall_msg","",q[..]));
    assert(wait_event_kind(ui_ws,ws_client::EV_QUERY_ACK,"rec-file",ev) && ev.code == 0);
    assert(!attachments::download(b_api,bin_id[..],binary.len,received));

    // 23. Owner delegation requires confirmation. Ordinary members cannot grant roles.
    assert(!api_client::quit_group(owner_api,team[..],err));
    assert(!api_client::set_group_admin(a_api,team[..],a_auth.user_id[..],true,err));
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_MEMBERS));
    var member_index: i64 = -1;
    for i in ui_st.group_members.len {
        if ui_st.group_members[i].user_id[..] == a_auth.user_id[..] { member_index = i; }
    }
    assert(member_index >= 0 && ui_st.group_members[member_index].role == 0);
    let role_button = kchat_ui::ACT_ADMIN_BASE+member_index;
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,role_button));
    assert(ui_st.group_members[member_index].role == 0 && ui_st.confirm_admin.len > 0);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,role_button));
    assert(ui_st.group_members[member_index].role == 1);
    assert(api_client::set_group_announcement(a_api,team[..],"admin notice",err));
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,role_button));
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,role_button));
    assert(!api_client::set_group_announcement(a_api,team[..],"denied",err));
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_MODAL_CLOSE));
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_TOGGLE_GRP_MUTE));
    assert(ui_st.group_silent && !api_client::set_group_mute(a_api,team[..],false,err));
    assert(ws_client::publish(ws_b,"g_msg",team[..],message::MSG_TEXT,payload[..],3,"muted"));
    assert(wait_event_kind(ws_b,ws_client::EV_PUBLISH_ACK,"muted",ev) && ev.code == 13003);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_TOGGLE_GRP_MUTE));
    assert(!ui_st.group_silent);

    // 24. Leaving removes the group inbox and revokes history and file access.
    var member_state = chat_state::KChatState { .. };
    member_state.session.active = true;
    chat_state::set512(member_state.session.server_url,server[..]);
    chat_state::set128(member_state.session.app_key,setting.app_key[..]);
    chat_state::set512(member_state.session.authorization,a_auth.authorization[..]);
    chat_state::set128(member_state.session.user_id,a_auth.user_id[..]);
    member_state.has_active_conv = true;
    member_state.active_ch_type = 2;
    member_state.active_target = team;
    chat_state::refresh_notice(member_state);
    assert(member_state.group_role == 0 && member_state.group_announce[..] == "admin notice");
    protocol::enc_search_history(team[..],2,0,".PNG",1,30,q);
    assert(ws_client::query(ws_a,"photo-search","qry_search_history","",q[..]));
    assert(wait_event_kind(ws_a,ws_client::EV_QUERY_ACK,"photo-search",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_a,ev),hist);
    assert(hist.len == 1 && hist[0].msg_id[..] == image_id[..]);
    assert(ws_client::query(ws_a,"global-image","qry_search_chats","",".PNG"));
    assert(wait_event_kind(ws_a,ws_client::EV_QUERY_ACK,"global-image",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_a,ev),hist);
    assert(hist.len == 1 && hist[0].msg_id[..] == image_id[..]);
    assert(kchat_ui::handle_action(member_state,ws_a,active_field,kchat_ui::ACT_LEAVE_GROUP));
    assert(member_state.confirm_leave && attachments::download(a_api,image_id[..],png.len,received));
    assert(kchat_ui::handle_action(member_state,ws_a,active_field,kchat_ui::ACT_LEAVE_GROUP));
    assert(!member_state.has_active_conv && !attachments::download(a_api,image_id[..],png.len,received));
    assert(api_client::list_my_groups(a_api,directory,err));
    for g in directory { assert(g.group_id[..] != team[..]); }
    assert(ws_client::query(ws_a,"left-search","qry_search_history","",q[..]));
    assert(wait_event_kind(ws_a,ws_client::EV_QUERY_ACK,"left-search",ev) && ev.code != 0 && ws_client::reply_data(ws_a,ev).len == 0);
    assert(ws_client::query(ws_a,"global-quit","qry_search_chats","",".PNG"));
    assert(wait_event_kind(ws_a,ws_client::EV_QUERY_ACK,"global-quit",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_a,ev),hist);
    assert(hist.len == 0);
    assert(ws_client::query(ws_a,"left","qry_thumbnail",image_id[..],""));
    assert(wait_event_kind(ws_a,ws_client::EV_QUERY_ACK,"left",ev) && ev.code != 0 && ws_client::reply_data(ws_a,ev).len == 0);
    protocol::enc_qry_convers(50,q);
    assert(ws_client::query(ws_a,"post-quit","qry_convers","",q[..]));
    assert(wait_event_kind(ws_a,ws_client::EV_QUERY_ACK,"post-quit",ev) && ev.code == 0);
    protocol::decode_conversations_list(ws_client::reply_data(ws_a,ev),convs);
    for ci in convs { assert(ci.channel_type != 2 || ci.target_id[..] != team[..]); }
    protocol::enc_qry_hismsgs(team[..],2,0,50,q);
    assert(ws_client::query(ws_a,"left-history","qry_hismsgs","",q[..]));
    assert(wait_event_kind(ws_a,ws_client::EV_QUERY_ACK,"left-history",ev) && ev.code == 13001);

    // 25. A remote removal and a new request arrive without a manual refresh.
    let cid = ui_st.session.user_id;
    let bid = b_auth.user_id;
    assert(chat_state::friend_index(ui_st,bid[..]) >= 0);
    assert(api_client::delete_friend(b_api,cid[..],err));
    for attempt in 100 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,20);
        if chat_state::friend_index(ui_st,bid[..]) < 0 { break; }
    }
    assert(chat_state::friend_index(ui_st,bid[..]) < 0);
    assert(!api_client::confirm_friend(owner_api,bid[..],true,err));
    assert(!api_client::apply_friend(owner_api,cid[..],err));
    for round in 2 {
        assert(api_client::apply_friend(b_api,cid[..],err));
        assert(!api_client::apply_friend(b_api,cid[..],err));
        assert(!api_client::apply_friend(owner_api,bid[..],err));
        assert(!api_client::confirm_friend(b_api,cid[..],true,err));
        assert(api_client::list_requests(b_api,pending,err) && pending.len == 1 && pending[0].outgoing);
        for attempt in 100 {
            let _ = chat_state::pump_ws(ui_st,ui_ws,20);
            if chat_state::incoming_count(ui_st) > 0 { break; }
        }
        assert(chat_state::incoming_count(ui_st) == 1 && ui_st.requests[0].user_id[..] == bid[..]);
        assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_INBOX));
        assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,if round == 0 { kchat_ui::ACT_DECLINE_BASE } else { kchat_ui::ACT_ACCEPT_BASE }));
        assert(ui_st.requests.len == 0);
        assert((chat_state::friend_index(ui_st,bid[..]) >= 0) == (round == 1));
    }
    assert(!api_client::confirm_friend(owner_api,bid[..],true,err));

    // 26. A private name survives refresh, group preselection and direct chat.
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_NOTE_EDIT));
    assert(kchat_ui::handle_text_input(ui_st,active_field,"蓝同学"));
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_NOTE_SAVE));
    assert(chat_state::refresh_contacts(ui_st));
    let contact = chat_state::friend_index(ui_st,bid[..]);
    assert(contact >= 0 && ui_st.friends[contact].display_name[..] == "蓝同学");
    assert(api_client::list_friends(b_api,friends,err));
    var private_name = false;
    for f in friends { if f.user_id[..] == cid[..] { private_name = f.display_name.len == 0; } }
    assert(private_name);
    message::build_text_payload("https://example.test/note_100%",false,"","",false,payload);
    assert(ws_client::publish(ws_b,"p_msg",cid[..],message::MSG_TEXT,payload[..],3,"alias-probe"));
    assert(wait_event_kind(ws_b,ws_client::EV_PUBLISH_ACK,"alias-probe",ev) && ev.code == 0);
    protocol::enc_search_history(bid[..],1,0,"蓝同学",3,30,q);
    assert(ws_client::query(ui_ws,"alias-search","qry_search_history","",q[..]));
    assert(wait_event_kind(ui_ws,ws_client::EV_QUERY_ACK,"alias-search",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ui_ws,ev),hist);
    assert(hist.len == 1 && hist[0].sender_id[..] == bid[..]);
    protocol::enc_search_history(bid[..],1,0,"note_100%",3,30,q);
    assert(ws_client::query(ui_ws,"literal-link","qry_search_history","",q[..]));
    assert(wait_event_kind(ui_ws,ws_client::EV_QUERY_ACK,"literal-link",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ui_ws,ev),hist);
    assert(hist.len == 1);
    protocol::enc_search_history(cid[..],1,0,"蓝同学",0,30,q);
    assert(ws_client::query(ws_b,"private-search","qry_search_history","",q[..]));
    assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"private-search",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_b,ev),hist);
    assert(hist.len == 0);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_START_GROUP));
    assert(ui_st.picked.len == 1);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_PICK_BASE+contact));
    assert(ui_st.picked.len == 0);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_MODAL_CLOSE));
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_FRIEND_CHAT_BASE+contact));
    assert(ui_st.active_title[..] == "蓝同学");
    active_field = kchat_ui::FLD_SEARCH;
    assert(kchat_ui::handle_text_input(ui_st,active_field,"蓝同学"));
    let result_action = kchat_ui::first_chat_result(ui_st);
    assert(result_action >= kchat_ui::ACT_SELECT_CONV_BASE && result_action < kchat_ui::ACT_SELECT_CONV_BASE+ui_st.conversations.len);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,result_action));
    assert(ui_st.active_target[..] == bid[..] && ui_st.in_search.len == 0);
    let rail_epoch = ui_st.view_epoch;
    let next_query = ui_ws.next_idx;
    for tab in [kchat_ui::ACT_NAV_CONTACTS] {
        assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,tab));
        assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_NAV_CHATS));
        assert(ui_ws.connected && ui_ws.next_idx == next_query && ui_st.view_epoch == rail_epoch);
        assert(ui_st.active_target[..] == bid[..] && ui_st.in_search.len == 0);
    }
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_NAV_CONTACTS));
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_PORTRAIT));
    assert(ui_st.choosing_avatar && chat_state::browse_files(ui_st,"assets"));
    for i in ui_st.file_entries.len {
        if ui_st.file_entries[i].name[..] == "kchat-flat-128.png" { assert(chat_state::stage_attachment(ui_st,i)); break; }
    }
    assert(ui_st.attachment_image && ui_st.attachment_bytes[..] == png);
    thumbnail::build(rgba[..],pw,ph,true,ui_st.attachment_thumb);
    let expected_portrait = str(ui_st.attachment_thumb[..]);
    let portrait_w, portrait_h = thumbnail::dimensions(expected_portrait);
    assert(portrait_w == pw && portrait_h == ph && expected_portrait[4..] == rgba[..]);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_FILE_CONFIRM));
    assert(!ui_st.choosing_avatar && starts_with(ui_st.session.avatar[..],"portrait:"));
    var updated: api_client::UserItem[>..] = [];
    assert(api_client::list_friends(b_api,updated,err));
    var matched = false;
    for user in updated { if user.user_id[..] == ui_st.session.user_id[..] && user.avatar[..] == ui_st.session.avatar[..] { matched = true; } }
    assert(matched);
    assert(ws_client::query(ws_b,"portrait","qry_portrait",ui_st.session.user_id[..],ui_st.session.avatar[..]));
    assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"portrait",ev) && ev.code == 0);
    assert(ws_client::reply_data(ws_b,ev) == expected_portrait);
    assert(!api_client::update_profile(b_api,"",ui_st.session.avatar[..],err));

    for press in 2 {
        assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_FRIEND_DEL_BASE+contact));
        assert((chat_state::friend_index(ui_st,bid[..]) >= 0) == (press == 0));
    }
    assert(chat_state::refresh_contacts(ui_st) && chat_state::friend_index(ui_st,bid[..]) < 0);

    // 27. Change a background group without switching the active direct chat.
    ui_st.nav = chat_state::NAV_CHATS;
    assert(ui_st.active_target[..] == bid[..]);
    for round in 2 {
        for action in [kchat_ui::ACT_ROW_PIN,kchat_ui::ACT_ROW_MUTE,kchat_ui::ACT_ROW_READ] {
            ui_st.menu_target = team;
            ui_st.menu_channel = 2;
            assert(chat_state::menu_conversation(ui_st) >= 0);
            assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,action));
            assert(ui_st.active_target[..] == bid[..] && ui_st.menu_target.len == 0);
        }
        protocol::enc_qry_convers(50,q);
        assert(ws_client::query(ui_ws,"row-state","qry_convers","",q[..]));
        assert(wait_event_kind(ui_ws,ws_client::EV_QUERY_ACK,"row-state",ev) && ev.code == 0);
        protocol::decode_conversations_list(ws_client::reply_data(ui_ws,ev),convs);
        var found_team = false;
        for c in convs {
            if c.channel_type == 2 && c.target_id[..] == team[..] {
                found_team = true;
                assert(c.is_top == (round == 0));
                assert(c.undisturb == (round == 0));
                assert(c.unread_tag == (round == 0) && c.unread_count == 0);
            }
        }
        assert(found_team);
    }

    // 28. Search without entering the conversation. A stale result must
    // never replace the newer term, even with both requests in flight.
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_OPEN_CMD));
    assert(kchat_ui::handle_text_input(ui_st,active_field,"missing"));
    assert(chat_state::tick_lookup(ui_st,ui_ws));
    ui_st.lookup_due = 1;
    assert(chat_state::tick_lookup(ui_st,ui_ws) && ui_st.lookup_tag.len > 0);
    let stale = ui_st.lookup_tag;
    ui_st.in_search.clear();
    assert(kchat_ui::handle_text_input(ui_st,active_field,"note_100%"));
    assert(chat_state::tick_lookup(ui_st,ui_ws));
    ui_st.lookup_due = 1;
    assert(chat_state::tick_lookup(ui_st,ui_ws) && ui_st.lookup_tag[..] != stale[..]);
    for attempt in 120 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,20);
        if ui_st.lookup_tag.len == 0 { break; }
    }
    assert(ui_st.lookup_hits.len == 1 && ui_st.lookup_hits[0].conv_target[..] == bid[..]);
    assert(kchat_ui::first_chat_result(ui_st) == kchat_ui::ACT_LOOKUP);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_LOOKUP));
    assert(ui_st.finding && ui_st.find_query[..] == "note_100%" && ui_st.active_target[..] == bid[..]);
    for attempt in 120 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,20);
        if !ui_st.history_busy { break; }
    }
    var exact = false;
    for msg in ui_st.messages { if kchat_ui::history_match(ui_st,msg) { exact = true; } }
    assert(exact && ui_st.lookup_hits.len == 0 && active_field == kchat_ui::FLD_FIND);

    // 29. A selected chat can be obscured by search or be in the background.
    // Query both the receiver's unread counter and the sender's read receipt.
    message::build_text_payload("Read when visible",false,"","",false,payload);
    assert(ws_client::publish(ws_b,"p_msg",cid[..],message::MSG_TEXT,payload[..],3,"read-gate"));
    assert(wait_event_kind(ws_b,ws_client::EV_PUBLISH_ACK,"read-gate",ev) && ev.code == 0);
    let unseen = ev.msg_id;
    for attempt in 120 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,20);
        if ui_st.messages.len > 0 && ui_st.messages[ui_st.messages.len-1].msg_id[..] == unseen[..] { break; }
    }
    assert(ui_st.messages[ui_st.messages.len-1].msg_id[..] == unseen[..]);
    assert(chat_state::pending_count(ui_st) > 0 && !chat_state::resume_reads(ui_st,ui_ws));
    ui_st.window_focused = false;
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_FIND));
    assert(!ui_st.finding && !chat_state::resume_reads(ui_st,ui_ws));
    ui_st.reading_older = true;
    ui_st.window_focused = true;
    assert(!chat_state::resume_reads(ui_st,ui_ws));
    for round in 2 {
        if round == 1 {
            ui_st.reading_older = false;
            assert(chat_state::resume_reads(ui_st,ui_ws));
            assert(!chat_state::resume_reads(ui_st,ui_ws) && chat_state::pending_count(ui_st) == 0);
        }
        protocol::enc_qry_convers(50,q);
        assert(ws_client::query(ui_ws,"visibility","qry_convers","",q[..]));
        assert(wait_event_kind(ui_ws,ws_client::EV_QUERY_ACK,"visibility",ev) && ev.code == 0);
        protocol::decode_conversations_list(ws_client::reply_data(ui_ws,ev),convs);
        var unseen_count: i64 = -1;
        for c in convs {
            if c.channel_type == 1 && c.target_id[..] == bid[..] { unseen_count = c.unread_count; }
        }
        assert(unseen_count >= 0 && (unseen_count > 0) == (round == 0));
        // Render the live count and check that reading restores the unbadged icon.
        var icon: u8[>..] = [];
        icon.resize(32 * 32 * 4, 0);
        var rendered: u8[>..] = [];
        window_frame::render_tray_badge(icon[..], 32, unseen_count, rendered);
        assert(rendered.len == icon.len && (rendered[..] != icon[..]) == (round == 0));
        protocol::enc_qry_hismsgs(cid[..],1,0,10,q);
        assert(ws_client::query(ws_b,"visible-read","qry_hismsgs","",q[..]));
        assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"visible-read",ev) && ev.code == 0);
        protocol::decode_down_msgs_list(ws_client::reply_data(ws_b,ev),hist);
        assert(hist.len > 0 && hist[0].msg_id[..] == unseen[..] && hist[0].read_count == round);
    }

    // Mobile foreground transitions must gate both ends of the receipt,
    // even though the conversation remains selected underneath the list.
    mobile_session::update_visibility(ui_st,mobile_nav::SCREEN_TABS,false,false,0,false);
    message::build_text_payload("Mobile visibility",false,"","",false,payload);
    assert(ws_client::publish(ws_b,"p_msg",cid[..],message::MSG_TEXT,payload[..],3,"mobile-visible"));
    assert(wait_event_kind(ws_b,ws_client::EV_PUBLISH_ACK,"mobile-visible",ev) && ev.code == 0);
    let mobile_mid = ev.msg_id;
    for attempt in 120 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,20);
        if ui_st.messages.len > 0 && ui_st.messages[ui_st.messages.len-1].msg_id[..] == mobile_mid[..] { break; }
    }
    assert(ui_st.messages[ui_st.messages.len-1].msg_id[..] == mobile_mid[..]);
    assert(chat_state::pending_count(ui_st) > 0 && !chat_state::resume_reads(ui_st,ui_ws));
    for step in 4 {
        mobile_session::update_visibility(ui_st,mobile_nav::SCREEN_CHAT,step == 0,step == 1,if step == 2 { 240 } else { 0 },false);
        assert(chat_state::resume_reads(ui_st,ui_ws) == (step == 3));
        assert(!chat_state::resume_reads(ui_st,ui_ws));
        protocol::enc_qry_convers(50,q);
        assert(ws_client::query(ui_ws,"mobile-count","qry_convers","",q[..]));
        assert(wait_event_kind(ui_ws,ws_client::EV_QUERY_ACK,"mobile-count",ev) && ev.code == 0);
        protocol::decode_conversations_list(ws_client::reply_data(ui_ws,ev),convs);
        var count: i64 = -1;
        for c in convs { if c.channel_type == 1 && c.target_id[..] == bid[..] { count = c.unread_count; } }
        assert(count >= 0 && (count > 0) == (step < 3));
        protocol::enc_qry_hismsgs(cid[..],1,0,10,q);
        assert(ws_client::query(ws_b,"mobile-read","qry_hismsgs","",q[..]));
        assert(wait_event_kind(ws_b,ws_client::EV_QUERY_ACK,"mobile-read",ev) && ev.code == 0);
        protocol::decode_down_msgs_list(ws_client::reply_data(ws_b,ev),hist);
        assert(hist.len > 0 && hist[0].msg_id[..] == mobile_mid[..]);
        assert(hist[0].read_count == (if step == 3 { 1 } else { 0 }));
    }
    print("mobile visibility: list, background, overlay, history, tail and reconnect passed\n");

    // 30. Staging, removing and editing stay local. One send publishes the
    // image, file and text in order, gated by each preceding attachment ACK.
    var pasted = kgpui::ClipboardItem { .. };
    assert(pasted.add_entry(kgpui::ClipboardKind.Png,png));
    assert(active_field == kchat_ui::FLD_COMPOSER);
    assert(kchat_ui::handle_text_input(ui_st,active_field,"图片草稿"));
    let before_paste = ui_ws.next_idx;
    assert(kchat_ui::paste_image(ui_st,active_field,pasted));
    assert(ui_st.modal == chat_state::MODAL_NONE && chat_state::draft_attachment_count(ui_st) == 1);
    let pasted_idx = chat_state::draft_attachment_index(ui_st, 0);
    assert(pasted_idx >= 0 && chat_state::draft_attachment_bytes(ui_st, pasted_idx) == png);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_REMOVE_DRAFT_FILE + pasted_idx));
    assert(chat_state::draft_attachment_count(ui_st) == 0 && ui_ws.next_idx == before_paste);
    assert(kchat_ui::paste_image(ui_st,active_field,pasted));
    assert(kchat_ui::handle_text_input(ui_st,active_field,"及文件"));
    chat_state::set128(ui_st.attachment_name, "sample.bin");
    ui_st.attachment_bytes.append(binary);
    assert(kchat_ui::queue_composer_attachment(ui_st, active_field));
    assert(chat_state::draft_attachment_count(ui_st) == 2 && ui_ws.next_idx == before_paste);
    assert(ui_st.in_composer[..] == "图片草稿及文件" && active_field == kchat_ui::FLD_COMPOSER);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_SEND_MSG));
    assert(chat_state::draft_attachment_busy(ui_st) && ui_ws.next_idx == before_paste + 1);
    assert(kchat_ui::handle_action(ui_st,ui_ws,active_field,kchat_ui::ACT_SEND_MSG));
    assert(ui_ws.next_idx == before_paste + 1);
    assert(wait_event_kind(ws_b,ws_client::EV_INCOMING_MSG,"",ev));
    assert(ev.down_msg.msg_type[..] == message::MSG_IMG && ev.down_msg.channel_type == 1);
    assert(attachments::download(b_api,ev.down_msg.msg_id[..],png.len,received) && received[..] == png);
    for _ in 100 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,25);
        if chat_state::draft_attachment_count(ui_st) == 1 { break; }
    }
    assert(chat_state::draft_attachment_count(ui_st) == 1 && chat_state::draft_attachment_busy(ui_st));
    assert(wait_event_kind(ws_b,ws_client::EV_INCOMING_MSG,"",ev));
    assert(ev.down_msg.msg_type[..] == message::MSG_FILE && ev.down_msg.channel_type == 1);
    assert(attachments::download(b_api,ev.down_msg.msg_id[..],binary.len,received) && received[..] == binary);
    for _ in 100 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,25);
        if chat_state::draft_attachment_count(ui_st) == 0 { break; }
    }
    assert(chat_state::draft_attachment_count(ui_st) == 0 && ui_st.in_composer.len == 0);
    assert(wait_event_kind(ws_b,ws_client::EV_INCOMING_MSG,"",ev));
    assert(ev.down_msg.msg_type[..] == message::MSG_TEXT && ev.down_msg.channel_type == 1);
    assert(find(ev.down_msg.msg_content[..], "图片草稿及文件") >= 0);

    // Only the held recording should reach the second account, even with a file and text in progress.
    ui_st.in_composer = "keep this draft";
    ui_st.attachment_name = "draft.bin";
    ui_st.attachment_bytes.append(binary);
    assert(chat_state::queue_attachment(ui_st));
    ui_st.async_net_enabled = true;
    assert(voice_note::press(ui_st));
    ui_st.voice_action_req = 0;
    ui_st.voice_phase = voice::PHASE_LISTENING;
    voice_note::release(ui_st,800,0);
    var note_pcm: u8[>..] = [];
    note_pcm.resize(25600,0);
    assert(ui_st.voice_action_req == 3 && voice_note::finish(ui_st,note_pcm[..],800));
    ui_st.voice_action_req = 0;
    assert(ui_st.draft_attachments.len == 2 && !ui_st.draft_attachments[0].sending && ui_st.draft_attachments[1].sending);
    // Use the live suite's synchronous transport for the same queued attachment.
    ui_st.async_net_enabled = false;
    assert(chat_state::upload_next_draft_sync(ui_st,ui_ws));
    assert(wait_event_kind(ws_b,ws_client::EV_INCOMING_MSG,"",ev));
    assert(find(ev.down_msg.msg_content[..],"kchat_voice_800.wav") >= 0);
    var note_wav: u8[>..] = [];
    voice::encode_wav(note_pcm[..],voice::SAMPLE_RATE,note_wav);
    assert(attachments::download(b_api,ev.down_msg.msg_id[..],note_wav.len,received) && received[..] == note_wav[..]);
    for _ in 100 {
        let _ = chat_state::pump_ws(ui_st,ui_ws,25);
        if chat_state::draft_attachment_count(ui_st) == 1 { break; }
    }
    assert(ui_st.draft_attachments.len == 1 && chat_state::draft_attachment_bytes(ui_st,0) == binary);
    assert(ui_st.in_composer[..] == "keep this draft" && chat_state::remove_draft_attachment(ui_st,0));
    ui_st.in_composer.clear();
    print("PASS held voice WAV delivered alone, file and text preserved after ACK\n");

    // 31. Security & member metadata checks: wrong password rejected, member accounts returned,
    // and cross-user WS operations on unseen private messages denied.
    assert(!api_client::update_password(b_api, "wrong-old-pass", "newpass9999", err));
    var members_check: api_client::UserItem[>..] = [];
    assert(api_client::list_group_members(b_api, team[..], members_check, err) && members_check.len > 0);
    var has_acct = false;
    for m in members_check { if m.account.len > 0 { has_acct = true; break; } }
    assert(has_acct);
    protocol::enc_favorite_msg(msg_id[..], q);
    assert(ws_client::query(ui_ws, "deny-fav", "add_favorite_msgs", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "deny-fav", ev) && ev.code == 13001);
    protocol::enc_top_msg(a_auth.user_id[..], 1, msg_id[..], q);
    assert(ws_client::query(ui_ws, "deny-top", "set_top_msg", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "deny-top", ev) && ev.code == 13001);
    protocol::enc_qry_read_detail(a_auth.user_id[..], 1, msg_id[..], q);
    assert(ws_client::query(ui_ws, "deny-rd", "qry_read_detail", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "deny-rd", ev) && ev.code == 13001);

    // 32. Wallet poll_secret security, token scrubbing & legacy route lockout.
    var sec_ch = api_client::WalletChallenge { .. };
    assert(api_client::wallet_challenge(base_api, sec_ch, err) && sec_ch.poll_secret.len >= 24);
    var sec_sig: u8[>..] = [];
    assert(eth_wallet::sign_personal(b_priv[..], sec_ch.message[..], sec_sig));
    var sec_auth = api_client::AuthResult { .. };
    assert(api_client::wallet_verify(base_api, sec_ch.challenge_id[..], b_addr[..], sec_sig[..], sec_auth, err));
    var poll_st: u8[>..] = [];
    var poll_auth = api_client::AuthResult { .. };
    // Wrong or empty poll_secret must be rejected
    assert(!api_client::wallet_poll(base_api, sec_ch.challenge_id[..], "wrong-secret", poll_st, poll_auth, err));
    assert(!api_client::wallet_poll(base_api, sec_ch.challenge_id[..], "", poll_st, poll_auth, err));
    // Correct poll_secret succeeds once and scrubs token on second poll
    assert(api_client::wallet_poll(base_api, sec_ch.challenge_id[..], sec_ch.poll_secret[..], poll_st, poll_auth, err));
    assert(poll_st[..] == "authorized" && poll_auth.authorization.len > 0 &&
           poll_auth.authorization[..] != sec_auth.authorization[..]);
    var poll_auth2 = api_client::AuthResult { .. };
    assert(api_client::wallet_poll(base_api, sec_ch.challenge_id[..], sec_ch.poll_secret[..], poll_st, poll_auth2, err));
    assert(poll_st[..] == "consumed" && poll_auth2.authorization.len == 0);
    // Legacy SMS/email/QR auth routes return 403 error
    var leg_body: u8[>..] = [];
    assert(!api_client::do_http(base_api, "POST", "/kchat/v1/sms/send", "application/json", "{\"phone\":\"13800000000\"}", "", leg_body, err));
    assert(!api_client::do_http(base_api, "POST", "/kchat/v1/email/send", "application/json", "{\"email\":\"a@b.c\"}", "", leg_body, err));
    assert(!api_client::do_http(base_api, "GET", "/kchat/v1/login/qrcode", "", "", "", leg_body, err));
    assert(!api_client::do_http(base_api, "POST", "/kchat/v1/login/qrcode/check", "application/json", "{\"id\":\"x\"}", "", leg_body, err));

    // 33. File upload/download auth + anti-overwrite, Workspace seeded apps & Feedback validation.
    var unauth_body: u8[>..] = [];
    assert(!api_client::do_http(base_api, "POST", "/kchat/files/upload?id=unauth-probe", "application/octet-stream", "abc", "", unauth_body, err));
    var up_f = api_client::UploadedFile { .. };
    assert(api_client::upload_file(b_api, "kchat-secure-payload", up_f, err) && up_f.file_id.len > 0);
    assert(!api_client::do_http(base_api, "GET", str("/kchat/files/", up_f.file_id[..]), "", "", "", unauth_body, err));
    assert(!api_client::do_http(b_api, "POST", str("/kchat/files/upload?id=", up_f.file_id[..]), "application/octet-stream", "kchat-secure-payload", "", unauth_body, err));
    assert(!api_client::do_http(a_api, "POST", str("/kchat/files/upload?id=", up_f.file_id[..]), "application/octet-stream", "another-owner", "", unauth_body, err));
    assert(!api_client::do_http(b_api, "POST", str("/kchat/files/upload?id=", up_f.file_id[..]), "application/octet-stream", "tampered", "", unauth_body, err));
    var auth_dl: u8[>..] = [];
    assert(api_client::do_http(b_api, "GET", str("/kchat/files/", up_f.file_id[..]), "", "", "", auth_dl, err) && auth_dl[..] == "kchat-secure-payload");

    var ws_apps: api_client::MiniAppItem[>..] = [];
    assert(api_client::list_applications(b_api, ws_apps, err) && ws_apps.len >= 3);
    assert(!api_client::submit_feedback(b_api, "", err));
    assert(api_client::submit_feedback(b_api, "KChat live E2E feedback verified", err));

    // 34. Group security: non-member info denied, RBAC rename/top_msg, spoofed msg_type rejected,
    //     read_detail excludes sender, owner kick & dissolve clean up conversations.
    var ginfo_body: u8[>..] = [];
    assert(!api_client::get_envelope(a_api, str("/kchat/v1/groups/info?group_id=", team[..]), ginfo_body, err));
    assert(ws_client::query(ws_a, "nonmem-gi", "qry_group_info", team[..], ""));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "nonmem-gi", ev) && ev.code == 13001);
    assert(!api_client::update_group(b_api, team[..], "Hijacked", "", err));
    assert(api_client::update_group(owner_api, team[..], "Renamed Squad", "", err));
    // Spoofed msg_type rejected
    assert(ws_client::publish(ws_b, "p_msg", cid[..], message::MSG_ONLINE, "{\"user_id\":\"x\",\"is_online\":false}", 3, "spoof-type"));
    assert(wait_event_kind(ws_b, ws_client::EV_PUBLISH_ACK, "spoof-type", ev) && ev.code == 12004);
    // Group read detail excludes sender (only Bob is unread -> member_count == 1)
    message::build_text_payload("Read detail check", false, "", "", false, payload);
    assert(ws_client::publish(ui_ws, "g_msg", team[..], message::MSG_TEXT, payload[..], 3, "grp-rd-msg"));
    assert(wait_event_kind(ui_ws, ws_client::EV_PUBLISH_ACK, "grp-rd-msg", ev) && ev.code == 0);
    let grp_mid = ev.msg_id;
    // Regular member Bob cannot pin top message in group; owner cannot pin foreign msg_id
    protocol::enc_top_msg(team[..], 2, grp_mid[..], q);
    assert(ws_client::query(ws_b, "mem-top", "set_top_msg", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "mem-top", ev) && ev.code == 13001);
    protocol::enc_top_msg(team[..], 2, msg_id[..], q);
    assert(ws_client::query(ui_ws, "foreign-top", "set_top_msg", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "foreign-top", ev) && ev.code == 13001);
    // Group read detail excludes sender
    protocol::enc_qry_read_detail(team[..], 2, grp_mid[..], q);
    assert(ws_client::query(ui_ws, "grp-rd", "qry_read_detail", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "grp-rd", ev) && ev.code == 0);
    var rd = protocol::ReadDetailPb { .. };
    protocol::decode_read_detail(ws_client::reply_data(ui_ws, ev), rd);
    assert(rd.member_count == 1 && rd.read_count == 0);
    // Owner kicks Bob -> Bob loses conversation and group_info access
    assert(api_client::kick_group_member(owner_api, team[..], b_auth.user_id[..], err));
    assert(ws_client::query(ws_b, "kicked-gi", "qry_group_info", team[..], ""));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "kicked-gi", ev) && ev.code == 13001);
    protocol::enc_qry_convers(50, q);
    assert(ws_client::query(ws_b, "kicked-conv", "qry_convers", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "kicked-conv", ev) && ev.code == 0);
    protocol::decode_conversations_list(ws_client::reply_data(ws_b, ev), convs);
    for ci in convs { assert(ci.channel_type != 2 || ci.target_id[..] != team[..]); }
    // Owner dissolves group -> owner conversation hidden
    assert(api_client::dissolve_group(owner_api, team[..], err));
    protocol::enc_qry_convers(50, q);
    assert(ws_client::query(ui_ws, "dissolved-conv", "qry_convers", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "dissolved-conv", ev) && ev.code == 0);
    protocol::decode_conversations_list(ws_client::reply_data(ui_ws, ev), convs);
    for ci in convs { assert(ci.channel_type != 2 || ci.target_id[..] != team[..]); }

    // 35. RTC caller-membership enforcement & real-time online/offline status push.
    let sec_rid = str("sec_rtc_", ts);
    protocol::enc_rtc_req(1, sec_rid[..], "", q);
    assert(ws_client::query(ui_ws, "srtc-cr", "rtc_create", sec_rid[..], q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "srtc-cr", ev) && ev.code == 0);
    // Non-member ws_a cannot invite or query room; empty target invite rejected
    protocol::enc_rtc_req(1, sec_rid[..], b_auth.user_id[..], q);
    assert(ws_client::query(ws_a, "srtc-inv-bad", "rtc_invite", sec_rid[..], q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "srtc-inv-bad", ev) && ev.code != 0);
    assert(ws_client::query(ws_a, "srtc-qry-bad", "rtc_qry", sec_rid[..], ""));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "srtc-qry-bad", ev) && ev.code != 0);
    protocol::enc_rtc_req(1, sec_rid[..], "", q);
    assert(ws_client::query(ui_ws, "srtc-empty", "rtc_invite", sec_rid[..], q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "srtc-empty", ev) && ev.code != 0);
    assert(ws_client::query(ui_ws, "srtc-end", "rtc_hangup", sec_rid[..], ""));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "srtc-end", ev) && ev.code == 0);

    // Real-time offline status push when Bob disconnects
    protocol::enc_user_id_one(b_auth.user_id[..], q);
    assert(ws_client::query(ui_ws, "sub-bob", "sub_user_status", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "sub-bob", ev) && ev.code == 0);
    ws_client::disconnect(ws_b);
    assert(wait_event_kind(ui_ws, ws_client::EV_ONLINE_STATUS, "", ev));
    assert(ev.user_id[..] == b_auth.user_id[..] && !ev.online);

    // 36. Session auto-restore validates saved wallet token live and rejects invalid tokens.
    var exported = preferences::SavedSession { .. };
    chat_state::export_session(ui_st, exported);
    var restored_st = chat_state::KChatState { .. };
    chat_state::set256(restored_st.in_server, "https://next-login.invalid");
    var restored_ws = ws_client::WsClient { .. };
    defer ws_client::disconnect(restored_ws);
    var rej = false;
    assert(chat_state::restore_session(restored_st, restored_ws, exported, rej));
    assert(restored_st.session.active && !rej && restored_st.session.wallet_address[..] == c_addr[..]);
    assert(restored_st.in_server[..] == "https://next-login.invalid");
    assert(restored_st.session.server_url[..] == exported.server_url[..]);
    assert(chat_state::gateway_health_url(restored_st) == exported.server_url[..]);
    assert(chat_state::check_server_health(restored_st));
    var bad_saved = exported;
    preferences::cpy512(bad_saved.kchat_token, "corrupted-invalid-token");
    var bad_st = chat_state::KChatState { .. };
    var bad_ws = ws_client::WsClient { .. };
    defer ws_client::disconnect(bad_ws);
    assert(!chat_state::restore_session(bad_st, bad_ws, bad_saved, rej));
    assert(!bad_st.session.active && rej);

    // 37. Reconnect Bob & test 3-user group fan-out + dual read receipts + read_detail.
    assert(ws_client::connect(ws_b, nav[0].val[..], setting.app_key[..], b_auth.kchat_token[..], "dev-b2", err));
    assert(wait_event_kind(ws_b, ws_client::EV_CONNECTED, "", ev));
    var g3_mids: api_client::StrItem[>..] = [];
    g3_mids.push(api_client::make_str_item(a_auth.user_id[..]));
    g3_mids.push(api_client::make_str_item(b_auth.user_id[..]));
    var grp3 = api_client::GroupItem { .. };
    assert(api_client::create_group(owner_api, "Tri-Party Squad", g3_mids[..], grp3, err));
    assert(grp3.group_id.len > 0);
    let g3id = grp3.group_id;
    assert(wait_event_kind(ws_a, ws_client::EV_GROUP_UPDATE, "", ev));
    assert(wait_event_kind(ws_b, ws_client::EV_GROUP_UPDATE, "", ev));

    message::build_text_payload("Hello 3-user group", false, "", "", false, payload);
    assert(ws_client::publish(ui_ws, "g_msg", g3id[..], message::MSG_TEXT, payload[..], 3, "g3-hello"));
    assert(wait_event_kind(ui_ws, ws_client::EV_PUBLISH_ACK, "g3-hello", ev) && ev.code == 0);
    let g3_mid = ev.msg_id;
    assert(wait_event_kind(ws_a, ws_client::EV_INCOMING_MSG, "", ev) && ev.down_msg.msg_id[..] == g3_mid[..]);
    assert(wait_event_kind(ws_b, ws_client::EV_INCOMING_MSG, "", ev) && ev.down_msg.msg_id[..] == g3_mid[..]);
    protocol::enc_mark_read_one(g3_mid[..], q);
    assert(ws_client::query(ws_a, "g3-rda", "mark_read", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "g3-rda", ev) && ev.code == 0);
    assert(ws_client::query(ws_b, "g3-rdb", "mark_read", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "g3-rdb", ev) && ev.code == 0);
    protocol::enc_qry_read_detail(g3id[..], 2, g3_mid[..], q);
    assert(ws_client::query(ui_ws, "g3-rdq", "qry_read_detail", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "g3-rdq", ev) && ev.code == 0);
    var rd3 = protocol::ReadDetailPb { .. };
    protocol::decode_read_detail(ws_client::reply_data(ui_ws, ev), rd3);
    assert(rd3.member_count == 2 && rd3.read_count == 2 && rd3.read_users.len == 2 && rd3.unread_users.len == 0);

    // 38. 3-user group live edit & recall fan-out.
    message::build_text_payload("Hello 3-user group EDITED", false, "", "", false, payload);
    protocol::enc_modify_msg(g3_mid[..], message::MSG_TEXT, payload[..], q);
    assert(ws_client::query(ui_ws, "g3-edit", "modify_msg", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "g3-edit", ev) && ev.code == 0);
    assert(wait_event_kind(ws_a, ws_client::EV_MESSAGE_UPDATE, "", ev) && ev.down_msg.msg_id[..] == g3_mid[..] && find(ev.down_msg.msg_content[..], "EDITED") >= 0);
    assert(wait_event_kind(ws_b, ws_client::EV_MESSAGE_UPDATE, "", ev) && ev.down_msg.msg_id[..] == g3_mid[..] && find(ev.down_msg.msg_content[..], "EDITED") >= 0);

    // 39. Group full lifecycle real-time EV_GROUP_UPDATE pushes (rename, announce, mute, admin).
    assert(api_client::update_group(owner_api, g3id[..], "Tri-Party V2", "", err));
    assert(wait_event_kind(ws_b, ws_client::EV_GROUP_UPDATE, "", ev));
    assert(api_client::set_group_announcement(owner_api, g3id[..], "Weekly sync at 3pm", err));
    assert(wait_event_kind(ws_b, ws_client::EV_GROUP_UPDATE, "", ev));
    assert(api_client::set_group_mute(owner_api, g3id[..], true, err));
    assert(wait_event_kind(ws_b, ws_client::EV_GROUP_UPDATE, "", ev));
    // Stage 51 preview: modify_msg must be rejected during group mute for ordinary member
    message::build_text_payload("Blocked edit while muted", false, "", "", false, payload);
    protocol::enc_modify_msg(g3_mid[..], message::MSG_TEXT, payload[..], q);
    assert(ws_client::query(ws_b, "g3-muted-mod", "modify_msg", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "g3-muted-mod", ev) && ev.code != 0);
    assert(api_client::set_group_mute(owner_api, g3id[..], false, err));
    assert(wait_event_kind(ws_b, ws_client::EV_GROUP_UPDATE, "", ev));
    assert(api_client::set_group_admin(owner_api, g3id[..], a_auth.user_id[..], true, err));
    assert(wait_event_kind(ws_b, ws_client::EV_GROUP_UPDATE, "", ev));

    // 40. Atomic owner transfer: Carol -> Bob -> verify RBAC flipped & EV_GROUP_UPDATE received.
    assert(api_client::transfer_group_owner(owner_api, g3id[..], b_auth.user_id[..], err));
    assert(wait_event_kind(ws_b, ws_client::EV_GROUP_UPDATE, "", ev));
    assert(!api_client::update_group(owner_api, g3id[..], "Carol Denied", "", err));
    assert(api_client::update_group(b_api, g3id[..], "Bob Owned Squad", "", err));
    assert(wait_event_kind(ui_ws, ws_client::EV_GROUP_UPDATE, "", ev));

    // 41. Kick hierarchy & real-time push + Dissolve real-time push.
    // Admin Alice cannot kick Owner Bob; Owner Bob kicks Alice -> Alice loses history & cannot edit/recall
    assert(!api_client::kick_group_member(a_api, g3id[..], b_auth.user_id[..], err));
    message::build_text_payload("Alice group msg", false, "", "", false, payload);
    assert(ws_client::publish(ws_a, "g_msg", g3id[..], message::MSG_TEXT, payload[..], 3, "g3-alice-msg"));
    assert(wait_event_kind(ws_a, ws_client::EV_PUBLISH_ACK, "g3-alice-msg", ev) && ev.code == 0);
    let alice_g3_mid = ev.msg_id;
    assert(api_client::kick_group_member(b_api, g3id[..], a_auth.user_id[..], err));
    assert(wait_event_kind(ws_a, ws_client::EV_GROUP_UPDATE, "", ev));
    protocol::enc_recall_msg(alice_g3_mid[..], q);
    assert(ws_client::query(ws_a, "kicked-rec", "recall_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "kicked-rec", ev) && ev.code == 13001);

    // 42. Real-time EV_MSG_META for multi-emoji reactions (+1, heart, tada) and deletion.
    protocol::enc_msg_ext(g3_mid[..], "heart", "heart", q);
    assert(ws_client::query(ws_b, "react-h", "msg_exset", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "react-h", ev) && ev.code == 0);
    assert(wait_event_kind(ui_ws, ws_client::EV_MSG_META, "", ev));
    protocol::enc_msg_ext(g3_mid[..], "heart", "heart", q);
    assert(ws_client::query(ws_b, "react-hd", "del_msg_exset", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "react-hd", ev) && ev.code == 0);
    assert(wait_event_kind(ui_ws, ws_client::EV_MSG_META, "", ev));

    // 43. Real-time EV_MSG_META for pin/unpin + recalling pinned message clears top_msgs automatically.
    protocol::enc_top_msg(g3id[..], 2, g3_mid[..], q);
    assert(ws_client::query(ws_b, "g3-pin", "set_top_msg", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "g3-pin", ev) && ev.code == 0);
    assert(wait_event_kind(ui_ws, ws_client::EV_MSG_META, "", ev));
    protocol::enc_recall_msg(g3_mid[..], q);
    assert(ws_client::query(ui_ws, "g3-rec-pin", "recall_msg", "", q[..]));
    assert(wait_event_kind(ui_ws, ws_client::EV_QUERY_ACK, "g3-rec-pin", ev) && ev.code == 0);
    protocol::enc_top_msg(g3id[..], 2, "", q);
    assert(ws_client::query(ws_b, "g3-top-after", "get_top_msg", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "g3-top-after", ev) && ev.code == 0);
    var top_after = protocol::DownMsgPb { .. };
    assert(!protocol::decode_top_msg(ws_client::reply_data(ws_b, ev), top_after) || top_after.msg_id.len == 0);
    // Bob dissolves grp3 -> Carol receives EV_GROUP_UPDATE
    assert(api_client::dissolve_group(b_api, g3id[..], err));
    assert(wait_event_kind(ui_ws, ws_client::EV_GROUP_UPDATE, "", ev));

    // 44. Real-time EV_TYPING push across WS.
    protocol::enc_typing(a_auth.user_id[..], 1, q);
    assert(ws_client::query(ws_b, "typ-1", "typing", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "typ-1", ev) && ev.code == 0);
    assert(wait_event_kind(ws_a, ws_client::EV_TYPING, "", ev));
    let typ_json = ws_client::reply_data(ws_a, ev);
    assert(find(typ_json, b_auth.user_id[..]) >= 0 && find(typ_json, "\"channel_type\":1") >= 0);

    // 45. Multi-device same-user sendbox sync.
    var ws_b_dev2 = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws_b_dev2);
    assert(ws_client::connect(ws_b_dev2, nav[0].val[..], setting.app_key[..], b_auth.kchat_token[..], "dev-b-pad", err));
    assert(wait_event_kind(ws_b_dev2, ws_client::EV_CONNECTED, "", ev));
    message::build_text_payload("Multi-device sendbox test", false, "", "", false, payload);
    assert(ws_client::publish(ws_b, "p_msg", a_auth.user_id[..], message::MSG_TEXT, payload[..], 3, "mdev-1"));
    assert(wait_event_kind(ws_b, ws_client::EV_PUBLISH_ACK, "mdev-1", ev) && ev.code == 0);
    let mdev_mid = ev.msg_id;
    assert(wait_event_kind(ws_b_dev2, ws_client::EV_INCOMING_MSG, "", ev) && ev.down_msg.msg_id[..] == mdev_mid[..] && ev.down_msg.is_send);
    ws_client::disconnect(ws_b_dev2);

    // 46. Offline edit/recall sync_msgs catch-up + client_uid publish idempotency.
    let sync_before = ws_client::now_ms() - 50;
    message::build_text_payload("Idempotent payload", false, "", "", false, payload);
    let idem_cuid = str("idem_", ts);
    assert(ws_client::publish(ws_b, "p_msg", a_auth.user_id[..], message::MSG_TEXT, payload[..], 3, idem_cuid[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_PUBLISH_ACK, idem_cuid[..], ev) && ev.code == 0);
    let idem_mid1 = ev.msg_id;
    assert(ws_client::publish(ws_b, "p_msg", a_auth.user_id[..], message::MSG_TEXT, payload[..], 3, idem_cuid[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_PUBLISH_ACK, idem_cuid[..], ev) && ev.code == 0);
    assert(ev.msg_id[..] == idem_mid1[..]);
    // Edit idem_mid1 and verify sync_msgs catches it via updated_time > sync_before
    message::build_text_payload("Idempotent payload EDITED", false, "", "", false, payload);
    protocol::enc_modify_msg(idem_mid1[..], message::MSG_TEXT, payload[..], q);
    assert(ws_client::query(ws_b, "idem-edit", "modify_msg", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "idem-edit", ev) && ev.code == 0);
    protocol::enc_sync_msgs(sync_before, q);
    assert(ws_client::query(ws_a, "sync-catchup", "sync_msgs", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "sync-catchup", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_a, ev), hist);
    var caught_edit = false;
    for hm in hist { if hm.msg_id[..] == idem_mid1[..] && find(hm.msg_content[..], "EDITED") >= 0 { caught_edit = true; } }
    assert(caught_edit);

    // 47. Profile nickname/avatar calibration on restore_session + /users/settings/{set,get} cloud sync.
    assert(api_client::update_profile(owner_api, "Carol FreshName", ui_st.session.avatar[..], err));
    var stale_sess = exported;
    preferences::cpy128(stale_sess.nickname, "Stale Old Nickname");
    var cal_st = chat_state::KChatState { .. };
    var cal_ws = ws_client::WsClient { .. };
    defer ws_client::disconnect(cal_ws);
    assert(chat_state::restore_session(cal_st, cal_ws, stale_sess, rej));
    assert(cal_st.session.nickname[..] == "Carol FreshName");
    assert(api_client::set_user_settings(owner_api, "{\"dark\":true,\"accent\":2,\"notify_sound\":false,\"notify_dnd\":true}", err));
    var got_settings: u8[>..] = [];
    assert(api_client::get_user_settings(owner_api, got_settings, err));
    assert(find(got_settings[..], "\"accent\":2") >= 0 && find(got_settings[..], "\"notify_dnd\":true") >= 0);

    // 48. Local desktop.json + drafts.json persistence roundtrip via KChatState export/import.
    let e2e_pdir = str("/tmp/kchat_e2e_prefs_", ts);
    assert(preferences::save(e2e_pdir[..], preferences::Desktop { dark: true, zh: true, reduced_motion: false, modified_return: true, accent: 1, lang_manual: true, notify_sound: false, notify_dnd: true, voice_model: "whisper-small-q5" }));
    var p_loaded = preferences::Desktop { .. };
    assert(preferences::load(e2e_pdir[..], p_loaded) && !p_loaded.notify_sound && p_loaded.notify_dnd && p_loaded.accent == 1);
    // A legacy CLI model remains readable, but must never change automatic dictation.
    assert(p_loaded.voice_model[..] == "whisper-small-q5" && voice::model_index_by_id(p_loaded.voice_model[..]) == voice::MODEL_SMALL);
    chat_state::set_voice_engine(cal_st, p_loaded.voice_engine);
    assert(voice::resolve_engine(cal_st.voice_engine, true, true) == voice::ENGINE_KASR);
    assert(voice::model_index_by_id("retired-model") == voice::MODEL_TINY);
    var d_exp = preferences::SavedDrafts { .. };
    chat_state::set128(cal_st.active_target, a_auth.user_id[..]);
    cal_st.in_composer = "unsent e2e draft";
    cal_st.has_active_conv = true;
    cal_st.active_ch_type = 1;
    chat_state::export_drafts(cal_st, d_exp);
    assert(preferences::save_drafts(e2e_pdir[..], d_exp));
    var d_loaded = preferences::SavedDrafts { .. };
    assert(preferences::load_drafts(e2e_pdir[..], d_loaded) && d_loaded.drafts.len >= 1);

    // Only the matching draft key can supply a translation for this unsent composer text.
    assert(chat_state::open_draft_translation(cal_st, translator::TARGET_ZH));
    var draft_key: u8[>..] = [];
    assert(cal_st.draft_tr_seq > 0);
    translator::format_draft_key(cal_st.draft_tr_seq, draft_key);
    let draft_seq = translator::parse_draft_seq(draft_key[..]);
    assert(draft_seq == cal_st.draft_tr_seq && translator::parse_draft_seq("__draft_tr__:bad") == -1);
    assert(!chat_state::apply_draft_translation_result(cal_st, draft_seq - 1, true, "过期", ""));
    assert(chat_state::apply_draft_translation_result(cal_st, draft_seq, true, "未发送的草稿", ""));
    assert(cal_st.draft_tr_text[..] == "未发送的草稿" && cal_st.in_composer[..] == "unsent e2e draft");
    chat_state::clear_draft_translation(cal_st);

    // A title ending in a multibyte character must remain valid at the 192-byte preview cap.
    var raw_title: u8[>..] = [];
    for _ in 190 { raw_title.push('a'); }
    raw_title.append("中");
    var preview = link_preview::Preview { .. };
    link_preview::cpy192(preview.title, raw_title[..]);
    let title_end = link_preview::utf8_safe_prefix(raw_title[..], 192);
    assert(title_end == 190 && preview.title[..] == raw_title[..title_end]);
    assert(link_preview::utf8_safe_prefix(raw_title[..], 193) == 193);

    // 49. Friend greeting apply & sender cancel.
    assert(api_client::apply_friend(owner_api, b_auth.user_id[..], err, "Hi Bob from KChat E2E"));
    assert(api_client::list_requests(b_api, pending, err));
    var saw_greeting = false;
    for r in pending { if r.user_id[..] == cid[..] && r.greeting[..] == "Hi Bob from KChat E2E" { saw_greeting = true; } }
    assert(saw_greeting);
    assert(api_client::cancel_friend_apply(owner_api, b_auth.user_id[..], err));
    assert(api_client::list_requests(b_api, pending, err));
    var still_pending = false;
    for r in pending { if r.user_id[..] == cid[..] { still_pending = true; } }
    assert(!still_pending);

    // 50. Block user (DM rejected with 12005) -> list blocked -> unblock (DM succeeds).
    assert(api_client::block_user(a_api, b_auth.user_id[..], err));
    var blk_list: api_client::UserItem[>..] = [];
    assert(api_client::list_blocked_users(a_api, blk_list, err));
    var saw_blk = false;
    for bu in blk_list { if bu.user_id[..] == b_auth.user_id[..] { saw_blk = true; } }
    assert(saw_blk);
    message::build_text_payload("Blocked DM probe", false, "", "", false, payload);
    assert(ws_client::publish(ws_b, "p_msg", a_auth.user_id[..], message::MSG_TEXT, payload[..], 3, "blk-dm-1"));
    assert(wait_event_kind(ws_b, ws_client::EV_PUBLISH_ACK, "blk-dm-1", ev) && ev.code == 12005);
    assert(api_client::unblock_user(a_api, b_auth.user_id[..], err));
    assert(ws_client::publish(ws_b, "p_msg", a_auth.user_id[..], message::MSG_TEXT, payload[..], 3, "blk-dm-2"));
    assert(wait_event_kind(ws_b, ws_client::EV_PUBLISH_ACK, "blk-dm-2", ev) && ev.code == 0);

    // 51. Security & negative boundaries: DM to non-existent user (12002) & cross-user file 404.
    assert(ws_client::publish(ws_b, "p_msg", "nonexistent_user_999999", message::MSG_TEXT, payload[..], 3, "ghost-dm"));
    assert(wait_event_kind(ws_b, ws_client::EV_PUBLISH_ACK, "ghost-dm", ev) && ev.code == 12002);
    var denied_dl: u8[>..] = [];
    assert(!api_client::do_http(a_api, "GET", str("/kchat/files/", up_f.file_id[..]), "", "", "", denied_dl, err));

    // 52. /auth/logout endpoint + real-time offline EV_ONLINE_STATUS push.
    protocol::enc_user_id_one(b_auth.user_id[..], q);
    assert(ws_client::query(ws_a, "sub-bob-final", "sub_user_status", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "sub-bob-final", ev) && ev.code == 0);
    assert(api_client::logout_server(b_api, err));
    ws_client::disconnect(ws_b);
    assert(wait_event_kind(ws_a, ws_client::EV_ONLINE_STATUS, "", ev));
    assert(ev.user_id[..] == b_auth.user_id[..] && !ev.online);

    // 53. Real /auth/logout token revocation: revoked Bob token fails HTTP AND WS connect.
    var rev_out: u8[>..] = [];
    assert(!api_client::get_user_settings(b_api, rev_out, err));
    var ws_b_rev = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws_b_rev);
    if ws_client::connect(ws_b_rev, nav[0].val[..], setting.app_key[..], b_auth.kchat_token[..], "dev-b-rev", err) {
        assert(!wait_event_kind(ws_b_rev, ws_client::EV_CONNECTED, "", ev));
    }

    // 54. Multi-session /auth/sessions lists 2 active devices with is_current marker.
    var d_priv: u8[>..] = []; var d_addr: u8[>..] = [];
    live_wallet::make_test_privkey(ts, "dave", d_priv, d_addr);
    var d_auth1 = api_client::AuthResult { .. };
    var d_auth2 = api_client::AuthResult { .. };
    assert(live_wallet::wallet_login_e2e(base_api, d_priv[..], d_addr[..], d_auth1, err, "dev-d1"));
    assert(live_wallet::wallet_login_e2e(base_api, d_priv[..], d_addr[..], d_auth2, err, "dev-d2"));
    let d_api1 = api_client::make_client(server[..], setting.app_key[..], d_auth1.authorization[..]);
    let d_api2 = api_client::make_client(server[..], setting.app_key[..], d_auth2.authorization[..]);
    var d_sess: api_client::SessionItem[>..] = [];
    assert(api_client::list_sessions(d_api1, d_sess, err));
    assert(d_sess.len == 2);
    var cur_cnt: i64 = 0;
    var other_sid: u8[..64] = "";
    for s in d_sess {
        if s.is_current { cur_cnt += 1; } else { chat_state::set64(other_sid, s.session_id[..]); }
    }
    assert(cur_cnt == 1 && other_sid.len > 0);

    // 55. /auth/sessions/revoke single session + WS kick, then others_only: true.
    var ws_d2 = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws_d2);
    assert(ws_client::connect(ws_d2, nav[0].val[..], setting.app_key[..], d_auth2.kchat_token[..], "dev-d2", err));
    assert(wait_event_kind(ws_d2, ws_client::EV_CONNECTED, "", ev));
    assert(api_client::revoke_session(d_api1, other_sid[..], false, err));
    assert(!api_client::list_sessions(d_api2, d_sess, err));
    ws_client::disconnect(ws_d2);
    var d_auth3 = api_client::AuthResult { .. };
    assert(live_wallet::wallet_login_e2e(base_api, d_priv[..], d_addr[..], d_auth3, err, "dev-d3"));
    let d_api3 = api_client::make_client(server[..], setting.app_key[..], d_auth3.authorization[..]);
    assert(api_client::revoke_session(d_api1, "", true, err));
    assert(api_client::list_sessions(d_api1, d_sess, err) && d_sess.len == 1 && d_sess[0].is_current);
    let d_sid = d_sess[0].session_id;
    assert(!api_client::list_sessions(d_api3, d_sess, err));

    // 56. Rotate once, keep the session ID and reject both cached and replayed credentials.
    var ws_old = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws_old);
    assert(ws_client::connect(ws_old, nav[0].val[..], setting.app_key[..], d_auth1.kchat_token[..], "dev-d1", err));
    assert(wait_event_kind(ws_old, ws_client::EV_CONNECTED, "", ev));
    var refreshed_tok: u8[>..] = [];
    assert(api_client::refresh_token(d_api1, refreshed_tok, err) && refreshed_tok.len > 0);
    let d_api_ref = api_client::make_client(server[..], setting.app_key[..], refreshed_tok[..]);
    assert(api_client::list_sessions(d_api_ref, d_sess, err) && d_sess.len == 1);

    assert(d_sess[0].is_current && d_sess[0].session_id[..] == d_sid[..]);
    assert(refreshed_tok[..] != d_auth1.kchat_token[..]);
    assert(!api_client::list_sessions(d_api1, d_sess, err));
    assert(err[..] == "HTTP status 401 on /kchat/v1/auth/sessions");
    var replay_tok: u8[>..] = [];
    assert(!api_client::refresh_token(d_api1, replay_tok, err));
    assert(err[..] == "HTTP status 401 on /kchat/v1/auth/refresh" && replay_tok.len == 0);
    var stale_nav: api_client::StrItem[>..] = [];
    assert(!api_client::navigator_servers(d_api1, d_auth1.kchat_token[..], stale_nav, err));
    assert(wait_event_kind(ws_old, ws_client::EV_DISCONNECTED, "", ev));
    assert(ws_client::connect(ws_old, nav[0].val[..], setting.app_key[..], d_auth1.kchat_token[..], "dev-d1", err));
    assert(wait_event_kind(ws_old, ws_client::EV_DISCONNECTED, "", ev) && ev.code == 11005);
    assert(api_client::list_sessions(d_api_ref, d_sess, err) && d_sess.len == 1 && d_sess[0].is_current);

    // 57. /kchat/internal/push without/wrong X-KChat-Internal-Secret returns 403 (loopback) and 404 via gateway.
    var int_resp: u8[>..] = [];
    if find(server[..], "127.0.0.1") >= 0 || find(server[..], "localhost") >= 0 {
        let ws_direct = api_client::make_client("http://127.0.0.1:9003", setting.app_key[..], "");
        assert(!api_client::do_http(ws_direct, "POST", "/kchat/internal/push", "application/json", "{\"user_id\":\"x\"}", "", int_resp, err));
        assert(err[..] == "HTTP status 403 on /kchat/internal/push");
        assert(!api_client::do_http(ws_direct, "POST", "/kchat/internal/push", "application/json", "{\"user_id\":\"x\"}", "X-KChat-Internal-Secret: wrong-secret\r\n", int_resp, err));
        assert(err[..] == "HTTP status 403 on /kchat/internal/push");
    }

    assert(!api_client::do_http(base_api, "POST", "/kchat/internal/push", "application/json", "{}", "", int_resp, err));
    assert(err[..] == "HTTP status 404 on /kchat/internal/push");

    // 58. Malformed JSON msg_content on WS publish -> 12004; unknown /kchat/v1/* -> 404.
    var ws_d = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws_d);
    assert(ws_client::connect(ws_d, nav[0].val[..], setting.app_key[..], refreshed_tok[..], "dev-d1", err));
    assert(wait_event_kind(ws_d, ws_client::EV_CONNECTED, "", ev));
    assert(ws_client::publish(ws_d, "p_msg", a_auth.user_id[..], message::MSG_TEXT, "{not valid json", 3, "bad-json-1"));
    assert(wait_event_kind(ws_d, ws_client::EV_PUBLISH_ACK, "bad-json-1", ev) && ev.code == 12004);
    var nf_resp: u8[>..] = [];
    assert(!api_client::do_http(d_api_ref, "GET", "/kchat/v1/does_not_exist", "", "", "", nf_resp, err));

    // 59. Rate limiter returns 429 when dedicated fresh user bursts >120 requests within 60s.
    var e_priv: u8[>..] = []; var e_addr: u8[>..] = [];
    live_wallet::make_test_privkey(ts, "eve", e_priv, e_addr);
    var e_auth = api_client::AuthResult { .. };
    assert(live_wallet::wallet_login_e2e(base_api, e_priv[..], e_addr[..], e_auth, err, "dev-e1"));
    let e_api = api_client::make_client(server[..], setting.app_key[..], e_auth.authorization[..]);
    var ws_e = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws_e);
    assert(ws_client::connect(ws_e, nav[0].val[..], setting.app_key[..], e_auth.kchat_token[..], "dev-e1", err));
    assert(wait_event_kind(ws_e, ws_client::EV_CONNECTED, "", ev));
    var hit_429 = false;
    for r_i in 130 {
        var r_users: api_client::UserItem[>..] = [];
        if !api_client::search_users(e_api, "probe", r_users, err) {
            if find(err[..], "429") >= 0 || find(err[..], "18029") >= 0 || find(err[..], "too many") >= 0 {
                hit_429 = true;
                break;
            }
        }
    }
    assert(hit_429);

    // 60. Offline sync_msgs catches read receipt & reaction updated_time bumps + pagination metadata.
    message::build_text_payload("Sync bump probe", false, "", "", false, payload);
    assert(ws_client::publish(ws_a, "p_msg", d_auth1.user_id[..], message::MSG_TEXT, payload[..], 3, "sync-bump-1"));
    assert(wait_event_kind(ws_a, ws_client::EV_PUBLISH_ACK, "sync-bump-1", ev) && ev.code == 0);
    let sb_mid = ev.msg_id;
    assert(wait_event_kind(ws_d, ws_client::EV_INCOMING_MSG, "", ev) && ev.down_msg.msg_id[..] == sb_mid[..]);
    let t_before_react = ws_client::now_ms() - 5;
    sleep_ms(10);
    protocol::enc_mark_read_one(sb_mid[..], q);
    assert(ws_client::query(ws_d, "sb-rd", "mark_read", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "sb-rd", ev) && ev.code == 0);
    protocol::enc_msg_ext(sb_mid[..], "+1", "+1", q);
    assert(ws_client::query(ws_d, "sb-rx", "msg_exset", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "sb-rx", ev) && ev.code == 0);
    protocol::enc_sync_msgs(t_before_react, q);
    assert(ws_client::query(ws_a, "sb-sync", "sync_msgs", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "sb-sync", ev) && ev.code == 0);
    var sync_max_t: i64 = 0;
    var sync_fin = false;
    protocol::decode_sync_msgs_resp(ws_client::reply_data(ws_a, ev), hist, sync_max_t, sync_fin);
    var saw_sb = false;
    for hm in hist { if hm.msg_id[..] == sb_mid[..] && hm.is_read { saw_sb = true; } }
    assert(saw_sb && sync_fin && sync_max_t >= t_before_react);

    // 61. Multi-device conv_sync pushes top_convers / clear_unread / del_msg to Dave's second session.
    var d_auth4 = api_client::AuthResult { .. };
    assert(live_wallet::wallet_login_e2e(base_api, d_priv[..], d_addr[..], d_auth4, err, "dev-d4"));
    var ws_d4 = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws_d4);
    assert(ws_client::connect(ws_d4, nav[0].val[..], setting.app_key[..], d_auth4.kchat_token[..], "dev-d4", err));
    assert(wait_event_kind(ws_d4, ws_client::EV_CONNECTED, "", ev));
    check_row_sync(ws_d,ws_d4,a_auth.user_id[..]);
    ws_client::disconnect(ws_d4);

    // 62. Group system timeline kchat:sys persisted on create/rename/announce AND inc_unread=false.
    var p2_mids: api_client::StrItem[>..] = [];
    p2_mids.push(api_client::make_str_item(d_auth1.user_id[..]));
    p2_mids.push(api_client::make_str_item(cid[..]));
    var p2_grp = api_client::GroupItem { .. };
    assert(api_client::create_group(a_api, "Phase2 Group", p2_mids[..], p2_grp, err));
    let p2_gid = p2_grp.group_id;
    assert(api_client::update_group(a_api, p2_gid[..], "Phase2 Renamed", "", err));
    assert(api_client::set_group_announcement(a_api, p2_gid[..], "Phase 2 Launch", err));
    protocol::enc_qry_hismsgs(p2_gid[..], 2, 0, 50, q);
    assert(ws_client::query(ws_d, "p2-sys-hist", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "p2-sys-hist", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_d, ev), hist);
    var sys_cnt: i64 = 0;
    for hm in hist { if hm.msg_type[..] == message::MSG_SYS { sys_cnt += 1; } }
    assert(sys_cnt >= 3);
    protocol::enc_qry_convers(50, q);
    assert(ws_client::query(ws_d, "p2-sys-unread", "qry_convers", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "p2-sys-unread", ev) && ev.code == 0);
    protocol::decode_conversations_list(ws_client::reply_data(ws_d, ev), convs);
    for c_item in convs {
        if c_item.channel_type == 2 && c_item.target_id[..] == p2_gid[..] {
            assert(c_item.unread_count == 0);
        }
    }

    // 63. Custom group_portrait streaming upload + /groups/update + member qry_portrait + non-member 13001.
    var gp_key: u8[>..] = [];
    var gp_prog_hits: i32 = 0;
    var gp_last_sent: i64 = -1;
    assert(attachments::upload_stream(a_api, expected_portrait[..], gp_key) { sent, tot, bps =>
        let _ = bps;
        assert(tot == expected_portrait.len && sent >= gp_last_sent && sent <= tot);
        gp_last_sent = sent;
        gp_prog_hits += 1;
    } && gp_key.len > 11 && gp_prog_hits >= 2 && gp_last_sent == expected_portrait.len);
    let gp_ref = str("portrait:", gp_key[11..]);
    assert(api_client::update_group(a_api, p2_gid[..], "Phase2 Renamed", gp_ref[..], err));
    assert(ws_client::query(ws_d, "gp-qry-ok", "qry_portrait", p2_gid[..], gp_ref[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "gp-qry-ok", ev) && ev.code == 0);
    assert(ws_client::reply_data(ws_d, ev) == expected_portrait);
    assert(ws_client::query(ws_e, "gp-qry-deny", "qry_portrait", p2_gid[..], gp_ref[..]));
    assert(wait_event_kind(ws_e, ws_client::EV_QUERY_ACK, "gp-qry-deny", ev) && ev.code == 13001);

    // 64. Per-member timed mute + hierarchy (owner immune, admin cannot mute owner/admin, unmute restores send).
    assert(api_client::set_group_admin(a_api, p2_gid[..], cid[..], true, err));
    assert(!api_client::set_member_mute(owner_api, p2_gid[..], a_auth.user_id[..], true, 600, err));
    assert(!api_client::set_member_mute(a_api, p2_gid[..], a_auth.user_id[..], true, 600, err));
    assert(api_client::set_member_mute(a_api, p2_gid[..], d_auth1.user_id[..], true, 600, err));
    message::build_text_payload("Muted member blocked", false, "", "", false, payload);
    assert(ws_client::publish(ws_d, "g_msg", p2_gid[..], message::MSG_TEXT, payload[..], 3, "mmute-blk"));
    assert(wait_event_kind(ws_d, ws_client::EV_PUBLISH_ACK, "mmute-blk", ev) && ev.code == 13003);
    assert(api_client::set_member_mute(a_api, p2_gid[..], d_auth1.user_id[..], false, 0, err));
    message::build_text_payload("Unmuted member ok", false, "", "", false, payload);
    assert(ws_client::publish(ws_d, "g_msg", p2_gid[..], message::MSG_TEXT, payload[..], 3, "mmute-ok"));
    assert(wait_event_kind(ws_d, ws_client::EV_PUBLISH_ACK, "mmute-ok", ev) && ev.code == 0);
    let p2_m1 = ev.msg_id;

    // 65. Group member display_name reflected in /groups/members/list AND DownMsg.sender_name.
    assert(api_client::set_member_display_name(d_api_ref, p2_gid[..], d_auth1.user_id[..], "Dave 架构师", err));
    var p2_mems: api_client::UserItem[>..] = [];
    assert(api_client::list_group_members(a_api, p2_gid[..], p2_mems, err));
    var saw_gnick = false;
    for gm in p2_mems { if gm.user_id[..] == d_auth1.user_id[..] && gm.display_name[..] == "Dave 架构师" { saw_gnick = true; } }
    assert(saw_gnick);
    // Drain any queued incoming frames on ws_a before verifying live DownMsg.sender_name
    var drain_evs: ws_client::WsEvent[>..] = [];
    for _ in 5 {
        let _ = ws_client::poll(ws_a, 10, drain_evs);
        if drain_evs.len == 0 { break; }
    }
    message::build_text_payload("Hello with group nick", false, "", "", false, payload);
    assert(ws_client::publish(ws_d, "g_msg", p2_gid[..], message::MSG_TEXT, payload[..], 3, "gnick-msg"));
    assert(wait_event_kind(ws_d, ws_client::EV_PUBLISH_ACK, "gnick-msg", ev) && ev.code == 0);
    let p2_m2 = ev.msg_id;
    var saw_sender_gnick = false;
    for _ in 30 {
        if !wait_event_kind(ws_a, ws_client::EV_INCOMING_MSG, "", ev) { break; }
        if ev.down_msg.msg_id[..] == p2_m2[..] { saw_sender_gnick = ev.down_msg.sender_name[..] == "Dave 架构师"; break; }
    }
    assert(saw_sender_gnick);

    // 66. Server-persisted @all (mention_type=1) vs @me (mention_type=2) in qry_convers & clear_unread resets to 0.
    protocol::enc_conver_action(p2_gid[..], 2, false, false, q);
    assert(ws_client::query(ws_d, "m-clr0", "clear_unread", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "m-clr0", ev) && ev.code == 0);
    message::build_text_payload("@所有人 注意查收", false, "", "", true, payload);
    assert(ws_client::publish(ws_a, "g_msg", p2_gid[..], message::MSG_TEXT, payload[..], 3, "mall-1"));
    assert(wait_event_kind(ws_a, ws_client::EV_PUBLISH_ACK, "mall-1", ev) && ev.code == 0);
    protocol::enc_qry_convers(50, q);
    assert(ws_client::query(ws_d, "m-q1", "qry_convers", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "m-q1", ev) && ev.code == 0);
    protocol::decode_conversations_list(ws_client::reply_data(ws_d, ev), convs);
    var mt1: i32 = 0;
    for c_item in convs { if c_item.channel_type == 2 && c_item.target_id[..] == p2_gid[..] { mt1 = c_item.mention_type; } }
    assert(mt1 == 1);
    var m_me_pay: u8[>..] = [];
    format(m_me_pay, "{\"content\":\"@Dave 看看\",\"mention_ids\":[\"", d_auth1.user_id[..], "\"]}");
    assert(ws_client::publish(ws_a, "g_msg", p2_gid[..], message::MSG_TEXT, m_me_pay[..], 3, "mme-1"));
    assert(wait_event_kind(ws_a, ws_client::EV_PUBLISH_ACK, "mme-1", ev) && ev.code == 0);
    protocol::enc_qry_convers(50, q);
    assert(ws_client::query(ws_d, "m-q2", "qry_convers", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "m-q2", ev) && ev.code == 0);
    protocol::decode_conversations_list(ws_client::reply_data(ws_d, ev), convs);
    var mt2: i32 = 0;
    for c_item in convs { if c_item.channel_type == 2 && c_item.target_id[..] == p2_gid[..] { mt2 = c_item.mention_type; } }
    assert(mt2 == 2);
    protocol::enc_conver_action(p2_gid[..], 2, false, false, q);
    assert(ws_client::query(ws_d, "m-clr1", "clear_unread", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "m-clr1", ev) && ev.code == 0);
    protocol::enc_qry_convers(50, q);
    assert(ws_client::query(ws_d, "m-q3", "qry_convers", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "m-q3", ev) && ev.code == 0);
    protocol::decode_conversations_list(ws_client::reply_data(ws_d, ev), convs);
    var mt3: i32 = -1;
    for c_item in convs { if c_item.channel_type == 2 && c_item.target_id[..] == p2_gid[..] { mt3 = c_item.mention_type; } }
    assert(mt3 == 0);

    // 67. Merged forward creates kchat:merge + qry_merged_msgs returns children + non-participant gets 13001.
    var m_ids: api_client::StrItem[>..] = [];
    m_ids.push(api_client::make_str_item(p2_m1[..]));
    m_ids.push(api_client::make_str_item(p2_m2[..]));
    var merged_mid: u8[>..] = [];
    assert(api_client::merge_forward(a_api, d_auth1.user_id[..], 1, "Phase2 聊天记录", m_ids[..], merged_mid, err));
    assert(merged_mid.len > 0);
    protocol::enc_qry_merged(merged_mid[..], q);
    assert(ws_client::query(ws_d, "mg-ok", "qry_merged_msgs", merged_mid[..], q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "mg-ok", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_d, ev), hist);
    assert(hist.len == 2);
    assert(ws_client::query(ws_e, "mg-deny", "qry_merged_msgs", merged_mid[..], q[..]));
    assert(wait_event_kind(ws_e, ws_client::EV_QUERY_ACK, "mg-deny", ev) && ev.code == 13001);

    // 68. Batch del_msg (2 IDs in one frame) hides both for caller only; sender still sees them.
    assert(ws_client::connect(ws_d4, nav[0].val[..], setting.app_key[..], d_auth4.kchat_token[..], "dev-d4", err));
    assert(wait_event_kind(ws_d4, ws_client::EV_CONNECTED, "", ev));
    let del_nl = str(p2_m1[..], "\n", p2_m2[..]);
    protocol::enc_del_msgs_nl(del_nl[..], q);
    assert(ws_client::query(ws_d, "bdel-1", "del_msg", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "bdel-1", ev) && ev.code == 0);
    check_hidden_messages(ws_d4,p2_m1[..],p2_m2[..]);
    ws_client::disconnect(ws_d4);
    protocol::enc_qry_hismsgs(p2_gid[..], 2, 0, 50, q);
    assert(ws_client::query(ws_d, "bdel-chk-d", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "bdel-chk-d", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_d, ev), hist);
    for hm in hist { assert(hm.msg_id[..] != p2_m1[..] && hm.msg_id[..] != p2_m2[..]); }
    assert(ws_client::query(ws_a, "bdel-chk-a", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "bdel-chk-a", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_a, ev), hist);
    var a_sees: i64 = 0;
    for hm in hist { if hm.msg_id[..] == p2_m1[..] || hm.msg_id[..] == p2_m2[..] { a_sees += 1; } }
    assert(a_sees == 2);

    // 69. add_conver rejects unknown user (12002) and non-member group (13001).
    protocol::enc_add_conver("unknown_user_xyz_999", 1, q);
    assert(ws_client::query(ws_d, "ac-bad-u", "add_conver", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "ac-bad-u", ev) && ev.code == 12002);
    protocol::enc_add_conver(p2_gid[..], 2, q);
    assert(ws_client::query(ws_e, "ac-bad-g", "add_conver", "", q[..]));
    assert(wait_event_kind(ws_e, ws_client::EV_QUERY_ACK, "ac-bad-g", ev) && ev.code == 13001);

    // 70. /groups/members/list?keyword=... server-side filter.
    var filtered_mems: api_client::UserItem[>..] = [];
    assert(api_client::list_group_members(a_api, p2_gid[..], filtered_mems, err, "架构师"));
    assert(filtered_mems.len == 1 && filtered_mems[0].user_id[..] == d_auth1.user_id[..]);

    // 71. Input bounds validation (>64B nickname -> 400, >512B announcement -> 400).
    var long_nick: u8[>..] = [];
    for _ in 70 { long_nick.push('A'); }
    assert(!api_client::update_profile(a_api, long_nick[..], "", err));
    var long_ann: u8[>..] = [];
    for _ in 530 { long_ann.push('B'); }
    assert(!api_client::set_group_announcement(a_api, p2_gid[..], long_ann[..], err));

    // 72. Offline outbox idempotent client_uid resend produces exactly 1 stored message row.
    let ob_cuid = str("outbox_idem_", ts);
    message::build_text_payload("Outbox once-only delivery", false, "", "", false, payload);
    assert(ws_client::publish(ws_d, "p_msg", a_auth.user_id[..], message::MSG_TEXT, payload[..], 3, ob_cuid[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_PUBLISH_ACK, ob_cuid[..], ev) && ev.code == 0);
    let ob_mid1 = ev.msg_id;
    assert(ws_client::publish(ws_d, "p_msg", a_auth.user_id[..], message::MSG_TEXT, payload[..], 3, ob_cuid[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_PUBLISH_ACK, ob_cuid[..], ev) && ev.code == 0);
    assert(ev.msg_id[..] == ob_mid1[..]);
    protocol::enc_qry_hismsgs(a_auth.user_id[..], 1, 0, 50, q);
    assert(ws_client::query(ws_d, "ob-verify", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ws_d, ws_client::EV_QUERY_ACK, "ob-verify", ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(ws_d, ev), hist);
    var ob_hits: i64 = 0;
    for hm in hist { if hm.msg_id[..] == ob_mid1[..] { ob_hits += 1; } }
    assert(ob_hits == 1);

    // 73. Full 12-field user notification & appearance settings server sync round-trip.
    {
        var s_src = chat_state::KChatState {
            modified_return: true, dark: false, accent: 3,
            notify_sound: false, notify_dnd: true, theme_mode: 2,
            font_size_level: 2, compact_density: true, notify_preview: false,
            notify_dock_badge: false, notify_mention_only: true, ..
        };
        s_src.notify_sound_name.clear(); s_src.notify_sound_name.append("Tink");
        var sp: u8[>..] = [];
        chat_state::build_settings_payload(s_src, sp);
        assert(api_client::set_user_settings(a_api, sp[..], err));
        var s_raw: u8[>..] = [];
        assert(api_client::get_user_settings(a_api, s_raw, err));
        var s_dst = chat_state::KChatState { .. };
        chat_state::apply_settings_pull_raw(s_dst, s_raw[..]);
        assert(!s_dst.notify_sound && s_dst.notify_dnd && !s_dst.notify_preview &&
               !s_dst.notify_dock_badge && s_dst.notify_mention_only &&
               s_dst.notify_sound_name[..] == "Tink" && s_dst.modified_return &&
               !s_dst.dark && s_dst.accent == 3 && s_dst.theme_mode == 2 &&
               s_dst.font_size_level == 2 && s_dst.compact_density);
    }

    // 74. Live WebSocket Push Notification Matrix on KChatState (DM, Privacy Hide, DND, Group @all vs normal, Click-to-Jump).
    {
        var d_auth5 = api_client::AuthResult { .. };
        assert(live_wallet::wallet_login_e2e(base_api, d_priv[..], d_addr[..], d_auth5, err, "dev-notify"));
        var n_st = chat_state::KChatState { .. };
        var n_ws = ws_client::WsClient { .. };
        defer ws_client::disconnect(n_ws);
        chat_state::set512(n_st.session.server_url, server[..]);
        chat_state::set64(n_st.session.org_id, "100001");
        chat_state::set128(n_st.session.app_key, setting.app_key[..]);
        chat_state::set256(n_st.session.ws_host, nav[0].val[..]);
        chat_state::set128(n_st.session.user_id, d_auth5.user_id[..]);
        chat_state::set128(n_st.session.nickname, d_auth5.nickname[..]);
        chat_state::set512(n_st.session.authorization, d_auth5.authorization[..]);
        chat_state::set512(n_st.session.kchat_token, d_auth5.kchat_token[..]);
        n_st.session.active = true;
        n_st.window_focused = false;
        assert(ws_client::connect(n_ws, nav[0].val[..], setting.app_key[..], d_auth5.kchat_token[..], "dev-notify", err));
        for _ in 40 {
            let _ = chat_state::pump_ws(n_st, n_ws, 25);
            if n_st.ws_connected { break; }
        }
        assert(n_st.ws_connected);
        // 74a. Live DM push -> background notification with body + bounce
        n_st.notify_event_pending = false;
        n_st.notify_event_bounce = false;
        message::build_text_payload("Live push DM check", false, "", "", false, payload);
        assert(ws_client::publish(ws_a, "p_msg", d_auth1.user_id[..], message::MSG_TEXT, payload[..], 3, str("ntf-dm1-", ts)));
        for _ in 60 {
            let _ = chat_state::pump_ws(n_st, n_ws, 25);
            if n_st.notify_event_pending { break; }
        }
        assert(n_st.notify_event_pending && n_st.notify_event_bounce && n_st.notify_body[..] == "Live push DM check");
        // 74b. Privacy preview off -> hides message body
        n_st.notify_preview = false;
        n_st.notify_event_pending = false;
        message::build_text_payload("Confidential 9988", false, "", "", false, payload);
        assert(ws_client::publish(ws_a, "p_msg", d_auth1.user_id[..], message::MSG_TEXT, payload[..], 3, str("ntf-dm2-", ts)));
        for _ in 60 {
            let _ = chat_state::pump_ws(n_st, n_ws, 25);
            if n_st.notify_event_pending { break; }
        }
        assert(n_st.notify_event_pending && n_st.notify_title[..] == "KChat" && find(n_st.notify_body[..], "9988") < 0);
        // 74c. Group mention-only: normal group msg suppressed, @all fires & click-to-jump opens group
        n_st.notify_preview = true;
        n_st.notify_mention_only = true;
        n_st.notify_event_pending = false;
        let before_g = n_st.messages.len;
        message::build_text_payload("Quiet group chatter", false, "", "", false, payload);
        assert(ws_client::publish(ws_a, "g_msg", p2_gid[..], message::MSG_TEXT, payload[..], 3, str("ntf-g1-", ts)));
        for _ in 50 {
            let _ = chat_state::pump_ws(n_st, n_ws, 25);
            if n_st.messages.len > before_g { break; }
        }
        assert(n_st.messages.len > before_g && !n_st.notify_event_pending);
        message::build_text_payload("@所有人 紧急发布通知", false, "", "", true, payload);
        assert(ws_client::publish(ws_a, "g_msg", p2_gid[..], message::MSG_TEXT, payload[..], 3, str("ntf-g2-", ts)));
        for _ in 60 {
            let _ = chat_state::pump_ws(n_st, n_ws, 25);
            if n_st.notify_event_pending { break; }
        }
        assert(n_st.notify_event_pending && n_st.notify_channel == 2 && n_st.notify_target[..] == p2_gid[..]);
        var n_fld: i32 = kchat_ui::FLD_NONE;
        assert(kchat_ui::handle_action(n_st, n_ws, n_fld, kchat_ui::ACT_OPEN_NOTIFY));
        assert(n_st.nav == chat_state::NAV_CHATS && n_st.active_ch_type == 2 && n_st.active_target[..] == p2_gid[..] && n_st.notify_banner_until == 0);
    }

    // 75. Live WebSocket Friend Request Push Notification -> EV_CONTACTS triggers notification & ACT_OPEN_NOTIFY jumps to New Friends.
    {
        var fr_e_pk: u8[>..] = []; var fr_e_ad: u8[>..] = [];
        var fr_f_pk: u8[>..] = []; var fr_f_ad: u8[>..] = [];
        live_wallet::make_test_privkey(ts, "ntf-req1", fr_e_pk, fr_e_ad);
        live_wallet::make_test_privkey(ts, "ntf-req2", fr_f_pk, fr_f_ad);
        var fr_e = api_client::AuthResult { .. };
        var fr_f = api_client::AuthResult { .. };
        assert(live_wallet::wallet_login_e2e(base_api, fr_e_pk[..], fr_e_ad[..], fr_e, err));
        assert(live_wallet::wallet_login_e2e(base_api, fr_f_pk[..], fr_f_ad[..], fr_f, err));
        let api_e = api_client::make_client(server[..], setting.app_key[..], fr_e.authorization[..]);
        var fr_st = chat_state::KChatState { .. };
        var fr_ws = ws_client::WsClient { .. };
        defer ws_client::disconnect(fr_ws);
        chat_state::set512(fr_st.session.server_url, server[..]);
        chat_state::set64(fr_st.session.org_id, "100001");
        chat_state::set128(fr_st.session.app_key, setting.app_key[..]);
        chat_state::set256(fr_st.session.ws_host, nav[0].val[..]);
        chat_state::set128(fr_st.session.user_id, fr_f.user_id[..]);
        chat_state::set128(fr_st.session.nickname, fr_f.nickname[..]);
        chat_state::set512(fr_st.session.authorization, fr_f.authorization[..]);
        chat_state::set512(fr_st.session.kchat_token, fr_f.kchat_token[..]);
        fr_st.session.active = true;
        fr_st.window_focused = false;
        assert(ws_client::connect(fr_ws, nav[0].val[..], setting.app_key[..], fr_f.kchat_token[..], "dev-fr-ntf", err));
        for _ in 40 {
            let _ = chat_state::pump_ws(fr_st, fr_ws, 25);
            if fr_st.ws_connected { break; }
        }
        assert(fr_st.ws_connected && chat_state::incoming_count(fr_st) == 0);
        assert(api_client::apply_friend(api_e, fr_f.user_id[..], err, "你好，请通过好友申请"));
        for _ in 60 {
            let _ = chat_state::pump_ws(fr_st, fr_ws, 25);
            if fr_st.notify_event_pending { break; }
        }
        assert(fr_st.notify_event_pending && fr_st.notify_channel == 3 && chat_state::incoming_count(fr_st) == 1);
        var fr_fld: i32 = kchat_ui::FLD_NONE;
        assert(kchat_ui::handle_action(fr_st, fr_ws, fr_fld, kchat_ui::ACT_OPEN_NOTIFY));
        assert(fr_st.nav == chat_state::NAV_CONTACTS && fr_st.contacts_tab == chat_state::TAB_REQUESTS && fr_st.notify_banner_until == 0);
    }

    // 76. Live Crypto Transfer + Group Lucky Red Packet + EIP-191 Tamper Rejection + Expiry Sweep
    {
        var b_pay_auth = api_client::AuthResult { .. };
        assert(live_wallet::wallet_login_e2e(base_api, b_priv[..], b_addr[..], b_pay_auth, err));
        let b_pay_api = api_client::make_client(server[..], setting.app_key[..], b_pay_auth.authorization[..]);
        var pay_body: u8[>..] = [];
        var pay_err: u8[>..] = [];
        // 76a. Faucet 100 USDT to Alice
        assert(api_client::pay_faucet_raw(a_api, "USDT", 100000000, pay_body, pay_err));
        // 76b. Tampered EIP-191 signature must be rejected
        var bad_msg: u8[>..] = [];
        crypto_pay::build_pay_sign_message("transfer", crypto_pay::ASSET_USDT, 25000000, b_auth.user_id[..], 1, str("e2e-nc-bad-", ts), bad_msg);
        var bad_sig: u8[>..] = [];
        assert(eth_wallet::sign_personal(a_priv[..], bad_msg[..], bad_sig));
        bad_sig[12] = if bad_sig[12] == 'a' { 'b' } else { 'a' };
        assert(!api_client::pay_create_transfer_raw(a_api, b_auth.user_id[..], "USDT", 25000000, "tampered", str("e2e-tx-bad-", ts), str("e2e-nc-bad-", ts), bad_sig[..], 0, pay_body, pay_err));
        // 76c. Valid EIP-191 25 USDT transfer Alice -> Bob, Bob accepts
        let nc1 = str("e2e-nc-1-", ts);
        var msg1: u8[>..] = [];
        crypto_pay::build_pay_sign_message("transfer", crypto_pay::ASSET_USDT, 25000000, b_auth.user_id[..], 1, nc1[..], msg1);
        var sig1: u8[>..] = [];
        assert(eth_wallet::sign_personal(a_priv[..], msg1[..], sig1));
        assert(api_client::pay_create_transfer_raw(a_api, b_auth.user_id[..], "USDT", 25000000, "live transfer", str("e2e-tx-1-", ts), nc1[..], sig1[..], 0, pay_body, pay_err));
        var tid1: u8[>..] = [];
        assert(json_codec::data_str(pay_body[..], "transfer_id", tid1) && tid1.len > 0);
        // Non-recipient Alice cannot accept her own transfer
        assert(!api_client::pay_settle_transfer_raw(a_api, tid1[..], true, pay_body, pay_err));
        // Recipient Bob accepts
        assert(api_client::pay_settle_transfer_raw(b_pay_api, tid1[..], true, pay_body, pay_err));
        assert(json_codec::data_i64(pay_body[..], "status", -1) == crypto_pay::TX_ACCEPTED);
        // 76d. 10 USDT transfer Alice -> Bob, Bob declines -> Alice refunded
        let nc2 = str("e2e-nc-2-", ts);
        var msg2: u8[>..] = [];
        crypto_pay::build_pay_sign_message("transfer", crypto_pay::ASSET_USDT, 10000000, b_auth.user_id[..], 1, nc2[..], msg2);
        var sig2: u8[>..] = [];
        assert(eth_wallet::sign_personal(a_priv[..], msg2[..], sig2));
        assert(api_client::pay_create_transfer_raw(a_api, b_auth.user_id[..], "USDT", 10000000, "decline me", str("e2e-tx-2-", ts), nc2[..], sig2[..], 0, pay_body, pay_err));
        var tid2: u8[>..] = [];
        assert(json_codec::data_str(pay_body[..], "transfer_id", tid2) && tid2.len > 0);
        assert(api_client::pay_settle_transfer_raw(b_pay_api, tid2[..], false, pay_body, pay_err));
        assert(json_codec::data_i64(pay_body[..], "status", -1) == crypto_pay::TX_DECLINED);
        // 76e. Group lucky red packet (15 USDT, 2 shares): Alice & Bob both claim -> exact sum conservation + duplicate rejected
        var pay_mids: api_client::StrItem[>..] = [];
        pay_mids.push(api_client::make_str_item(b_auth.user_id[..]));
        var pay_grp = api_client::GroupItem { .. };
        assert(api_client::create_group(a_api, "Pay Squad", pay_mids[..], pay_grp, err));
        let pay_gid = pay_grp.group_id;
        let nc3 = str("e2e-nc-3-", ts);
        var msg3: u8[>..] = [];
        crypto_pay::build_pay_sign_message("red_packet", crypto_pay::ASSET_USDT, 15000000, pay_gid[..], 2, nc3[..], msg3);
        var sig3: u8[>..] = [];
        assert(eth_wallet::sign_personal(a_priv[..], msg3[..], sig3));
        assert(api_client::pay_create_red_packet_raw(a_api, pay_gid[..], 2, crypto_pay::RP_LUCKY, "USDT", 15000000, 2, "E2E Lucky", str("e2e-rp-1-", ts), nc3[..], sig3[..], 0, pay_body, pay_err));
        var pid1: u8[>..] = [];
        assert(json_codec::data_str(pay_body[..], "packet_id", pid1) && pid1.len > 0);
        assert(api_client::pay_claim_red_packet_raw(a_api, pid1[..], pay_body, pay_err));
        let claim_a = json_codec::data_i64(pay_body[..], "my_claimed_minor", 0);
        assert(claim_a >= 1);
        // Duplicate claim by Alice rejected
        assert(!api_client::pay_claim_red_packet_raw(a_api, pid1[..], pay_body, pay_err));
        assert(api_client::pay_claim_red_packet_raw(b_pay_api, pid1[..], pay_body, pay_err));
        let claim_b = json_codec::data_i64(pay_body[..], "my_claimed_minor", 0);
        assert(claim_b >= 1 && claim_a + claim_b == 15000000);
        assert(api_client::pay_get_red_packet_raw(a_api, pid1[..], pay_body, pay_err));
        assert(json_codec::data_i64(pay_body[..], "remaining_minor", -1) == 0 && json_codec::data_i64(pay_body[..], "claimed_count", 0) == 2);
        // 76f. Short-TTL transfer -> expiry sweep refunds sender
        let nc4 = str("e2e-nc-4-", ts);
        var msg4: u8[>..] = [];
        crypto_pay::build_pay_sign_message("transfer", crypto_pay::ASSET_USDT, 5000000, b_auth.user_id[..], 1, nc4[..], msg4);
        var sig4: u8[>..] = [];
        assert(eth_wallet::sign_personal(a_priv[..], msg4[..], sig4));
        assert(api_client::pay_create_transfer_raw(a_api, b_auth.user_id[..], "USDT", 5000000, "expire", str("e2e-tx-4-", ts), nc4[..], sig4[..], 1, pay_body, pay_err));
        var tid4: u8[>..] = [];
        assert(json_codec::data_str(pay_body[..], "transfer_id", tid4) && tid4.len > 0);
        sleep_ms(15);
        assert(api_client::pay_sweep_raw(a_api, pay_body, pay_err));
        assert(api_client::pay_get_transfer_raw(a_api, tid4[..], pay_body, pay_err));
        assert(json_codec::data_i64(pay_body[..], "status", -1) == crypto_pay::TX_EXPIRED);
        // 76g. TRON (TRX) live E2E: faucet 200 TRX -> signed 50 TRX transfer + accept -> 20 TRX group lucky red packet
        assert(api_client::pay_faucet_raw(a_api, "TRX", 200000000, pay_body, pay_err));
        let nc_trx1 = str("e2e-nc-trx1-", ts);
        var msg_trx1: u8[>..] = [];
        crypto_pay::build_pay_sign_message("transfer", crypto_pay::ASSET_TRX, 50000000, b_auth.user_id[..], 1, nc_trx1[..], msg_trx1);
        var sig_trx1: u8[>..] = [];
        assert(eth_wallet::sign_personal(a_priv[..], msg_trx1[..], sig_trx1));
        assert(api_client::pay_create_transfer_raw(a_api, b_auth.user_id[..], "TRX", 50000000, "TRON live", str("e2e-tx-trx1-", ts), nc_trx1[..], sig_trx1[..], 0, pay_body, pay_err));
        var tid_trx: u8[>..] = [];
        assert(json_codec::data_str(pay_body[..], "transfer_id", tid_trx) && tid_trx.len > 0);
        assert(api_client::pay_settle_transfer_raw(b_pay_api, tid_trx[..], true, pay_body, pay_err));
        assert(json_codec::data_i64(pay_body[..], "status", -1) == crypto_pay::TX_ACCEPTED);
        let nc_trx2 = str("e2e-nc-trx2-", ts);
        var msg_trx2: u8[>..] = [];
        crypto_pay::build_pay_sign_message("red_packet", crypto_pay::ASSET_TRX, 20000000, pay_gid[..], 2, nc_trx2[..], msg_trx2);
        var sig_trx2: u8[>..] = [];
        assert(eth_wallet::sign_personal(a_priv[..], msg_trx2[..], sig_trx2));
        assert(api_client::pay_create_red_packet_raw(a_api, pay_gid[..], 2, crypto_pay::RP_LUCKY, "TRX", 20000000, 2, "TRON Red Packet", str("e2e-rp-trx1-", ts), nc_trx2[..], sig_trx2[..], 0, pay_body, pay_err));
        var pid_trx: u8[>..] = [];
        assert(json_codec::data_str(pay_body[..], "packet_id", pid_trx) && pid_trx.len > 0);
        assert(api_client::pay_claim_red_packet_raw(a_api, pid_trx[..], pay_body, pay_err));
        let trx_ca = json_codec::data_i64(pay_body[..], "my_claimed_minor", 0);
        assert(api_client::pay_claim_red_packet_raw(b_pay_api, pid_trx[..], pay_body, pay_err));
        let trx_cb = json_codec::data_i64(pay_body[..], "my_claimed_minor", 0);
        assert(trx_ca >= 1 && trx_cb >= 1 && trx_ca + trx_cb == 20000000);
        assert(api_client::pay_wallet_raw(a_api, pay_body, pay_err));
        assert(find(pay_body[..], "\"asset\":\"TRX\"") >= 0 && find(pay_body[..], "\"network\":\"TRON\"") >= 0);
    }

    // Logout must revoke the live restored token at its issuer, even when the next login URL differs.
    assert(api_client::get_user_settings(owner_api, got_settings, err));
    chat_state::logout(restored_st, restored_ws);
    assert(!restored_st.session.active && restored_st.in_server[..] == "https://next-login.invalid");
    assert(!api_client::get_user_settings(owner_api, got_settings, err));

    print("e2e_live_test: ALL 76 stages passed (HTTP + WS + Protobuf3/XOR + Security/Sessions + Group/Mute/Nick/Merge/Mentions + Multi-Device + Notifications + CryptoPay + Persistence + live UI E2E)\n");
}
