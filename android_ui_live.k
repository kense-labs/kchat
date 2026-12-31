// Companion for the APK instrumentation test. The gateway, test wallet and
// peer exist only in a freshly created local KAct workspace.
import std;
import kense_plugin_protocol;
import os;
import time;
import tests.live_wallet;
import server.domain.eth_wallet;
import src.infrastructure.api_client;
import src.infrastructure.device_vault;
import src.infrastructure.attachments;
import src.infrastructure.updater;
import src.infrastructure.ws_client;
import src.domain.protocol;
import src.domain.message;
import src.domain.json_codec;
import src.domain.voice;
import src.domain.thumbnail;

const PRIMARY: const u8[:] = "http://127.0.0.1:9000";
const ALTERNATE: const u8[:] = "http://127.0.0.1:19000";

fn valid_fixture(password_len: i64, backup_len: i64) -> bool
    ensures exact: result == (password_len == 24 && backup_len == 148)
{
    return password_len == 24 && backup_len == 148;
}

// Prepare fresh encrypted Android backups in a private per-run directory.
// The phone and the observer each complete their own wallet sign-in.
fn wallet_key(dir: const u8[:], origin: const u8[:], setup: bool, key: u8[>..]&) {
    var password: u8[>..] = [];
    defer secure_zero(password[..]);
    assert(read_file(str(dir,"/password"),password) && password.len == 24);
    var scope: u8[>..] = [];
    device_vault::scope_id(origin,"100001","android",scope);
    assert(device_vault::load_key(dir,scope[..],password[..],setup,key));
    if setup {
        var file: u8[>..] = [];
        var backup: u8[>..] = [];
        assert(device_vault::export_backup(dir,origin,"100001","android",file));
        assert(device_vault::read_backup(file[..],backup) && valid_fixture(password.len,backup.len));
        let name = if origin == PRIMARY { "/primary.kcb" } else { "/alternate.kcb" };
        assert(write_file(str(dir,name),backup[..]));
    }
}

fn sign_in_observer(api: const api_client::ApiClient&, dir: const u8[:], origin: const u8[:],
                    device: const u8[:], auth: api_client::AuthResult&) {
    var key: u8[>..] = [];
    defer secure_zero(key[..]);
    wallet_key(dir,origin,false,key);
    var addr: u8[>..] = [];
    var err: u8[>..] = [];
    assert(eth_wallet::address_from_privkey(key[..],addr));
    assert(live_wallet::wallet_login_e2e(api,key[..],addr[..],auth,err,device));
}

fn android_session(sessions: const api_client::SessionItem[:]) -> u8[..64] {
    var id: u8[..64] = "";
    var observer = false;
    for item in sessions {
        if item.platform[..] == "android" {
            assert(id.len == 0 && !item.is_current && item.label[..] == "KChat Android");
            id = item.session_id;
        } else if item.is_current { observer = true; }
    }
    assert(observer && id.len > 0);
    return id;
}

fn close_observer(client: const api_client::ApiClient&) {
    var err: u8[>..] = [];
    var sessions: api_client::SessionItem[>..] = [];
    // Allow the phone's asynchronous sign-out to finish.
    let start = ws_client::mono_ms();
    while ws_client::mono_ms()-start < 10000 {
        assert(api_client::list_sessions(client,sessions,err));
        if sessions.len == 1 { break; }
        sleep_ms(150);
    }
    assert(sessions.len == 1 && sessions[0].is_current && sessions[0].platform[..] != "android");
    assert(api_client::logout_server(client,err));
    assert(!api_client::list_sessions(client,sessions,err));
}

fn wait_for(ws: ws_client::WsClient&, kind: i32, tag: const u8[:], out: ws_client::WsEvent&) -> bool {
    let start = ws_client::mono_ms();
    var events: ws_client::WsEvent[>..] = [];
    while ws_client::mono_ms() - start < 12000 {
        let _ = ws_client::poll(ws,30,events);
        for e in events {
            if e.kind == kind && (tag.len == 0 || e.tag[..] == tag || e.client_uid[..] == tag) {
                out = e;
                return true;
            }
        }
        sleep_ms(15);
    }
    return false;
}

fn check_portrait(ws: ws_client::WsClient&, id: const u8[:], ref: const u8[:], green: u8) {
    var ev = ws_client::WsEvent { .. };
    assert(ref.len == 41 && starts_with(ref,"portrait:"));
    assert(ws_client::query(ws,"avatar","qry_portrait",id,ref));
    assert(wait_for(ws,ws_client::EV_QUERY_ACK,"avatar",ev) && ev.code == 0);
    let data = ws_client::reply_data(ws,ev);
    let w,h = thumbnail::dimensions(data);
    assert(w == 144 && h == 144);
    for i in (w*h) {
        let off = 4+i*4;
        assert(data[off] == 255 && data[off+1] == green && data[off+2] == 0 && data[off+3] == 255);
    }
}

fn check_chat_list(ws: ws_client::WsClient&, peer: const u8[:], group: const u8[:], visible: bool) {
    var q: u8[>..] = [];
    var ev = ws_client::WsEvent { .. };
    protocol::enc_qry_convers(100,q);
    assert(ws_client::query(ws,"chat-list","qry_convers","",q[..]));
    assert(wait_for(ws,ws_client::EV_QUERY_ACK,"chat-list",ev) && ev.code == 0);
    var rows: protocol::ConversationPb[>..] = [];
    protocol::decode_conversations_list(ws_client::reply_data(ws,ev),rows);
    var found_peer = false;
    var found_group = false;
    for row in rows {
        if row.channel_type == 1 && row.target_id[..] == peer { found_peer = true; }
        if row.channel_type == 2 && row.target_id[..] == group { found_group = true; }
    }
    assert(found_group && found_peer == visible);
}

fn wait_android_step(name: const u8[:]) {
    var root: u8[>..] = [];
    assert(env("KCHAT_SWITCH_DIR",root) && root.len > 0);
    let path = str(root[..],"/",name);
    let start = ws_client::mono_ms();
    while !file_exists(path[..]) && ws_client::mono_ms()-start < 75000 { sleep_ms(150); }
    assert(file_exists(path[..]));
}

fn inbox_state(ws: ws_client::WsClient&, peer: const u8[:], enabled: bool) -> bool {
    var q: u8[>..] = [];
    var ev = ws_client::WsEvent { .. };
    protocol::enc_qry_convers(100,q);
    assert(ws_client::query(ws,"inbox-state","qry_convers","",q[..]));
    assert(wait_for(ws,ws_client::EV_QUERY_ACK,"inbox-state",ev) && ev.code == 0);
    var rows: protocol::ConversationPb[>..] = [];
    protocol::decode_conversations_list(ws_client::reply_data(ws,ev),rows);
    for row in rows {
        if row.channel_type == 1 && row.target_id[..] == peer {
            return row.is_top == enabled && row.undisturb == enabled &&
                row.unread_tag == enabled && row.unread_count == 0;
        }
    }
    return false;
}

fn check_inbox_sync(tablet: ws_client::WsClient&, peer: const u8[:]) {
    wait_android_step("inbox_ready");
    let start = ws_client::mono_ms();
    while !inbox_state(tablet,peer,true) {
        assert(ws_client::mono_ms()-start < 12000);
        sleep_ms(150);
    }
    var q: u8[>..] = [];
    var ev = ws_client::WsEvent { .. };
    protocol::enc_conver_action(peer,1,false,false,q);
    assert(ws_client::query(tablet,"inbox-read","clear_unread","",q[..]));
    assert(wait_for(tablet,ws_client::EV_QUERY_ACK,"inbox-read",ev) && ev.code == 0);
    protocol::enc_undisturb(peer,1,false,q);
    assert(ws_client::query(tablet,"inbox-sound","undisturb_convers","",q[..]));
    assert(wait_for(tablet,ws_client::EV_QUERY_ACK,"inbox-sound",ev) && ev.code == 0);
    protocol::enc_conver_action(peer,1,true,false,q);
    assert(ws_client::query(tablet,"inbox-unpin","top_convers","",q[..]));
    assert(wait_for(tablet,ws_client::EV_QUERY_ACK,"inbox-unpin",ev) && ev.code == 0);
    assert(inbox_state(tablet,peer,false));
    write_stdout("android_ui_live: probe_inbox_restored\n");
}

fn main() {
    var dir: u8[>..] = [];
    assert(env("KCHAT_SWITCH_DIR",dir) && dir.len > 0);
    var prepare: u8[>..] = [];
    if env("KCHAT_PREPARE_WALLETS",prepare) && prepare[..] == "1" {
        for origin in [PRIMARY, ALTERNATE] {
            var fresh: u8[>..] = [];
            defer secure_zero(fresh[..]);
            wallet_key(dir[..],origin,true,fresh);
        }
        return;
    }
    let origin = PRIMARY;
    let api = api_client::make_client(origin,"kchat","");
    var err: u8[>..] = [];
    var key: u8[>..] = [];
    var addr: u8[>..] = [];
    var user = api_client::AuthResult { .. };
    var peer = api_client::AuthResult { .. };
    let now = time::wall_ns();
    live_wallet::make_test_privkey(now,"apk-peer",key,addr);
    assert(live_wallet::wallet_login_e2e(api,key[..],addr[..],peer,err));
    let peer_api = api_client::make_client(origin,"kchat",peer.authorization[..]);
    assert(api_client::update_profile(peer_api,"Android Peer","",err));
    secure_zero(key[..]);
    sign_in_observer(api,dir[..],PRIMARY,"apk-laptop",user);
    var user_api = api_client::make_client(origin,"kchat",user.authorization[..]);
    var sessions: api_client::SessionItem[>..] = [];
    assert(api_client::list_sessions(user_api,sessions,err) && sessions.len == 2);
    let android_id = android_session(sessions[..]);
    assert(api_client::apply_friend(peer_api,user.user_id[..],err));
    assert(api_client::confirm_friend(user_api,peer.user_id[..],true,err));
    var ws = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws);
    assert(ws_client::connect(ws,origin,"kchat",peer.kchat_token[..],"android-ui-peer",err));
    var ev = ws_client::WsEvent { .. };
    assert(wait_for(ws,ws_client::EV_CONNECTED,"",ev));
    var payload: u8[>..] = [];
    message::build_text_payload("APK received",false,"","",false,payload);
    assert(ws_client::publish(ws,"p_msg",user.user_id[..],message::MSG_TEXT,payload[..],3,"apk-in"));
    assert(wait_for(ws,ws_client::EV_PUBLISH_ACK,"apk-in",ev) && ev.code == 0);
    write_stdout("android_ui_live: local wallet login and peer publish passed\n");
    var hist: protocol::DownMsgPb[>..] = [];
    var q: u8[>..] = [];
    let start = ws_client::mono_ms();
    while ws_client::mono_ms()-start < 100000 {
        sleep_ms(500);
        q.clear();
        protocol::enc_qry_hismsgs(user.user_id[..],1,0,20,q);
        assert(ws_client::query(ws,"apk-history","qry_hismsgs","",q[..]));
        assert(wait_for(ws,ws_client::EV_QUERY_ACK,"apk-history",ev) && ev.code == 0);
        hist.clear();
        protocol::decode_down_msgs_list(ws_client::reply_data(ws,ev),hist);
        if hist.len >= 4 { break; }
    }
    assert(hist.len == 4);
    let expected: const u8[:][4] = ["APK received","hello aa 你好","APK received","hello aa 你好"];
    for i in 4 {
        let row = hist[3-i];
        var text: u8[>..] = [];
        message::parse_message_preview(row.msg_type[..],row.msg_content[..],text);
        assert(text[..] == expected[i] && row.msg_id.len > 0);
        if i > 0 { assert(row.sender_id[..] == user.user_id[..] && row.msg_seq > hist[4-i].msg_seq); }
    }
    assert(hist[3].read_count == 1);
    let photo = embed_file("assets/brand/hn-128.png");
    var ref: u8[>..] = [];
    var kind: u8[>..] = [];
    assert(attachments::upload(peer_api,photo,ref));
    message::build_file_payload("history-photo.png",ref[..],photo.len,true,kind,payload);
    assert(ws_client::publish(ws,"p_msg",user.user_id[..],kind[..],payload[..],3,"apk-photo"));
    assert(wait_for(ws,ws_client::EV_PUBLISH_ACK,"apk-photo",ev) && ev.code == 0);
    write_stdout("android_ui_live: test photo published\n");
    var pcm: u8[>..] = [];
    pcm.resize(64000,0);
    var wav: u8[>..] = [];
    voice::encode_wav(pcm[..],16000,wav);
    ref.clear();
    assert(attachments::upload(peer_api,wav[..],ref));
    message::build_file_payload("history-silence.wav",ref[..],wav.len,false,kind,payload);
    assert(ws_client::publish(ws,"p_msg",user.user_id[..],kind[..],payload[..],3,"apk-voice"));
    assert(wait_for(ws,ws_client::EV_PUBLISH_ACK,"apk-voice",ev) && ev.code == 0);
    write_stdout("android_ui_live: silent voice clip published\n");
    let document = "KChat Android 你好 123";
    ref.clear();
    assert(attachments::upload(peer_api,document,ref));
    message::build_file_payload("资料 123.txt",ref[..],document.len,false,kind,payload);
    assert(ws_client::publish(ws,"p_msg",user.user_id[..],kind[..],payload[..],3,"apk-document"));
    assert(wait_for(ws,ws_client::EV_PUBLISH_ACK,"apk-document",ev) && ev.code == 0);
    write_stdout("android_ui_live: text document published\n");
    // A removed selection never reaches the peer. Both retained attachments
    // must be acknowledged in selection order before the text is published.
    let until = ws_client::mono_ms()+165000;
    while ws_client::mono_ms() < until {
        sleep_ms(800);
        q.clear();
        protocol::enc_qry_hismsgs(user.user_id[..],1,0,20,q);
        assert(ws_client::query(ws,"draft-history","qry_hismsgs","",q[..]));
        assert(wait_for(ws,ws_client::EV_QUERY_ACK,"draft-history",ev) && ev.code == 0);
        hist.clear();
        protocol::decode_down_msgs_list(ws_client::reply_data(ws,ev),hist);
        if hist.len >= 10 { break; }
    }
    assert(hist.len == 10);
    var received: u8[>..] = [];
    var label: u8[>..] = [];
    for i in 3 {
        let row = hist[2-i];
        assert(row.sender_id[..] == user.user_id[..] && row.msg_seq > hist[3-i].msg_seq);
        if i == 2 {
            message::parse_message_preview(row.msg_type[..],row.msg_content[..],label);
            assert(row.msg_type[..] == message::MSG_TEXT && label[..] == "附件说明 aa");
        } else {
            label.clear();
            assert(json_codec::body_str(row.msg_content[..],"name",label));
            let size = json_codec::body_i64(row.msg_content[..],"size",0);
            assert(attachments::download(peer_api,row.msg_id[..],size,received));
            if i == 0 {
                assert(row.msg_type[..] == message::MSG_FILE && label[..] == "资料 📎.txt" && received[..] == "KChat draft bytes 你好");
            } else {
                assert(row.msg_type[..] == message::MSG_IMG && label[..] == "图片.jpg" && starts_with(received[..],"\xff\xd8\xff"));
            }
        }
    }
    write_stdout("android_ui_live: draft files downloaded in order with original names and caption\n");
    var card = kplugin::PluginCardEnvelope { version: kplugin::CARD_SCHEMA_V1, .. };
    kplugin::copy_trunc_str64(card.plugin_id,"kense.ktrade");
    kplugin::copy_trunc_str32(card.card_type,"trade.chart");
    kplugin::copy_trunc_str96(card.title,"BTCUSDT 1h");
    kplugin::copy_trunc_str32(card.source_badge,"DEMO FIXTURE");
    assert(kplugin::recipe_add_indicator(card.recipe,"ema"));
    assert(kplugin::recipe_add_indicator(card.recipe,"rsi"));
    payload.clear();
    assert(kplugin::encode_card_envelope(card,payload));
    assert(ws_client::publish(ws,"p_msg",user.user_id[..],message::MSG_CARD,payload[..],3,"apk-trade"));
    assert(wait_for(ws,ws_client::EV_PUBLISH_ACK,"apk-trade",ev) && ev.code == 0);
    write_stdout("android_ui_live: chart published\n");
    let trade_start = ws_client::mono_ms();
    while ws_client::mono_ms()-trade_start < 110000 {
        sleep_ms(500);
        q.clear();
        protocol::enc_qry_hismsgs(user.user_id[..],1,0,20,q);
        assert(ws_client::query(ws,"trade-history","qry_hismsgs","",q[..]));
        assert(wait_for(ws,ws_client::EV_QUERY_ACK,"trade-history",ev) && ev.code == 0);
        hist.clear();
        protocol::decode_down_msgs_list(ws_client::reply_data(ws,ev),hist);
        if hist.len >= 12 { break; }
    }
    assert(hist.len == 12 && hist[0].sender_id[..] == user.user_id[..] && hist[0].msg_type[..] == message::MSG_CARD);
    var reply = kplugin::PluginCardEnvelope { .. };
    assert(kplugin::decode_card_envelope(hist[0].msg_content[..],reply));
    assert(reply.plugin_id[..] == "kense.ktrade" && reply.card_type[..] == "trade.chart" &&
        reply.recipe.symbol[..] == "ETHUSDT" && reply.recipe.timeframe[..] == "4h" &&
        reply.source_badge[..] == "DEMO FIXTURE" && reply.recipe.indicator_count == 4 &&
        reply.metric_count == 4 && reply.action_count == 2 && starts_with(reply.summary[..],"EMA 9/21:"));
    write_stdout("android_ui_live: chart recipe, indicators, backtest and source verified\n");
    var extra = api_client::AuthResult { .. };
    sign_in_observer(api,dir[..],PRIMARY,"apk-tablet",extra);
    assert(extra.user_id[..] == user.user_id[..]);
    let tablet_api = api_client::make_client(origin,"kchat",extra.authorization[..]);
    assert(api_client::list_sessions(user_api,sessions,err) && sessions.len == 3);
    assert(android_session(sessions[..]) == android_id);
    write_stdout("android_ui_live: verified Android device identity among three sessions\n");
    var members: api_client::StrItem[>..] = [];
    members.push(api_client::make_str_item(peer.user_id[..]));
    var group = api_client::GroupItem { .. };
    assert(api_client::create_group(user_api,"Portrait Group",members[..],group,err));
    payload.clear();
    message::build_text_payload("First incoming before mention",false,"","",false,payload);
    assert(ws_client::publish(ws,"g_msg",group.group_id[..],message::MSG_TEXT,payload[..],3,"apk-first-unread"));
    assert(wait_for(ws,ws_client::EV_PUBLISH_ACK,"apk-first-unread",ev) && ev.code == 0);
    payload.clear();
    message::build_text_payload("Portrait test",false,"","",false,payload);
    payload.pop();
    payload.append(str(",\"mention_ids\":[\"",user.user_id[..],"\"]}")[..]);
    assert(ws_client::publish(ws,"g_msg",group.group_id[..],message::MSG_TEXT,payload[..],3,"apk-group"));
    assert(wait_for(ws,ws_client::EV_PUBLISH_ACK,"apk-group",ev) && ev.code == 0);
    var tablet = ws_client::WsClient { .. };
    defer ws_client::disconnect(tablet);
    assert(ws_client::connect(tablet,origin,"kchat",extra.kchat_token[..],"apk-tablet",err));
    assert(wait_for(tablet,ws_client::EV_CONNECTED,"",ev));
    // A second device of the recipient advances the tail without flooding Android notifications.
    for i in 105 {
        payload.clear();
        message::build_text_payload(str("Newer message ",i),false,"","",false,payload);
        let uid = str("apk-newer-",i);
        assert(ws_client::publish(tablet,"g_msg",group.group_id[..],message::MSG_TEXT,payload[..],3,uid[..]));
        assert(wait_for(tablet,ws_client::EV_PUBLISH_ACK,uid[..],ev) && ev.code == 0);
    }
    write_stdout("android_ui_live: 105 messages after direct mention published by tablet\n");
    check_chat_list(tablet,peer.user_id[..],group.group_id[..],true);
    // The isolated database rejects this update. Existing clients use the unversioned request.
    protocol::enc_conver_action(group.group_id[..],2,false,false,q);
    assert(ws_client::query(tablet,"rejected","del_convers","",q[..]));
    assert(wait_for(tablet,ws_client::EV_QUERY_ACK,"rejected",ev) && ev.code != 0);
    check_chat_list(tablet,peer.user_id[..],group.group_id[..],true);
    // A stale revision must not remove a chat with newer messages.
    protocol::enc_remove_chat(peer.user_id[..],1,"outdated-message",0,q);
    assert(ws_client::query(tablet,"obsolete","del_convers","",q[..]));
    assert(wait_for(tablet,ws_client::EV_QUERY_ACK,"obsolete",ev) && ev.code != 0);
    check_chat_list(tablet,peer.user_id[..],group.group_id[..],true);
    var profile = api_client::UserItem { .. };
    var updated = api_client::GroupItem { .. };
    let started = ws_client::mono_ms();
    var events: ws_client::WsEvent[>..] = [];
    var got_mention = false;
    while ws_client::mono_ms()-started < 120000 {
        sleep_ms(500);
        let _ = ws_client::poll(ws,30,events);
        for incoming in events {
            if incoming.kind != ws_client::EV_INCOMING_MSG || incoming.down_msg.channel_type != 2 ||
               incoming.down_msg.sender_id[..] != user.user_id[..] || incoming.down_msg.msg_type[..] != message::MSG_TEXT { continue; }
            let raw = incoming.down_msg.msg_content[..];
            if starts_with(incoming.down_msg.client_uid[..],"apk-newer-") { continue; }
            assert(!got_mention && find(raw,str("\"mention_ids\":[\"",peer.user_id[..],"\"]")[..]) >= 0);
            assert(!json_codec::body_bool(raw,"mention_all",false));
            var body: u8[>..] = [];
            message::parse_message_preview(message::MSG_TEXT,raw,body);
            assert(body[..] == "@Android Peer aa 你好");
            got_mention = true;
            write_stdout("android_ui_live: received one direct mention with exact member and body\n");
        }
        assert(api_client::get_user_info(peer_api,user.user_id[..],profile,err));
        assert(api_client::get_group_info(peer_api,group.group_id[..],updated,err));
        if updated.group_portrait.len > 0 && starts_with(profile.avatar[..],"portrait:") { break; }
    }
    assert(got_mention);
    q.clear();
    protocol::enc_qry_convers(100,q);
    assert(ws_client::query(ws,"mention-list","qry_convers","",q[..]));
    assert(wait_for(ws,ws_client::EV_QUERY_ACK,"mention-list",ev) && ev.code == 0);
    var conversations: protocol::ConversationPb[>..] = [];
    protocol::decode_conversations_list(ws_client::reply_data(ws,ev),conversations);
    var flagged = false;
    for row in conversations {
        if row.channel_type == 2 && row.target_id[..] == group.group_id[..] && row.mention_type == 2 { flagged = true; }
    }
    assert(flagged);
    write_stdout("android_ui_live: direct mention flag verified on peer\n");
    assert(updated.group_name[..] == "Portrait Group" && updated.group_portrait[..] != profile.avatar[..]);
    check_portrait(ws,user.user_id[..],profile.avatar[..],102);
    check_portrait(ws,group.group_id[..],updated.group_portrait[..],128);
    write_stdout("android_ui_live: peer verified both portrait crops and unchanged group name\n");
    for phase in 2 {
        var confirmed = false;
        let poll_start = ws_client::mono_ms();
        while !confirmed && ws_client::mono_ms()-poll_start < 75000 {
            sleep_ms(300);
            var notice: u8[>..] = [];
            assert(api_client::get_group_announcement(peer_api,group.group_id[..],notice,err));
            if notice[..] != (if phase == 0 { "Meeting aa\n你好 👋" } else { "" }) { continue; }
            var rows: api_client::UserItem[>..] = [];
            assert(api_client::list_group_members(peer_api,group.group_id[..],rows,err));
            for row in rows {
                if row.user_id[..] == user.user_id[..] && row.display_name[..] == (if phase == 0 { "hello aa 你好" } else { "" }) {
                    confirmed = true;
                }
            }
        }
        assert(confirmed);
        if phase == 0 { write_stdout("android_ui_live: probe_group_saved\n"); }
        else { write_stdout("android_ui_live: probe_group_cleared\n"); }
    }
    for phase in 2 {
        var verified = false;
        let started = ws_client::mono_ms();
        while !verified && ws_client::mono_ms()-started < 75000 {
            sleep_ms(300);
            var mute = false;
            var role: i32 = -1;
            var notice: u8[>..] = [];
            assert(api_client::group_settings(peer_api,group.group_id[..],notice,role,mute,err));
            if mute != (phase == 0) { continue; }
            assert(role == 0 && notice.len == 0);
            var view = api_client::GroupItem { .. };
            assert(api_client::get_group_info(peer_api,group.group_id[..],view,err));
            assert(view.group_name[..] == "Team aa 你好" && view.group_portrait[..] == updated.group_portrait[..]);
            payload.clear();
            let uid = if phase == 0 { "apk-muted-attempt" } else { "apk-unmuted-attempt" };
            message::build_text_payload(uid,false,"","",false,payload);
            assert(ws_client::publish(ws,"g_msg",group.group_id[..],message::MSG_TEXT,payload[..],3,uid));
            assert(wait_for(ws,ws_client::EV_PUBLISH_ACK,uid,ev));
            if phase == 0 {
                assert(ev.code == 13003);
                write_stdout("android_ui_live: probe_group_muted\n");
            } else {
                assert(ev.code == 0);
                assert(api_client::update_group(user_api,group.group_id[..],"Portrait Group","",err));
                write_stdout("android_ui_live: probe_group_unmuted\n");
            }
            verified = true;
        }
        assert(verified);
    }
    // Observe the APK's writes independently before letting it undo each step.
    for phase in 6 {
        let started = ws_client::mono_ms();
        var verified = false;
        while !verified && ws_client::mono_ms()-started < 75000 {
            sleep_ms(300);
            var members_now: api_client::UserItem[>..] = [];
            assert(api_client::list_group_members(user_api,group.group_id[..],members_now,err));
            var phone_role: i32 = -1;
            var peer_role: i32 = -1;
            var muted = false;
            for row in members_now {
                if row.user_id[..] == user.user_id[..] { phone_role = row.role; }
                if row.user_id[..] == peer.user_id[..] {
                    peer_role = row.role;
                    muted = row.is_mute;
                    if muted { assert(row.mute_until > 0); }
                }
            }
            if phone_role != (if phase == 4 { 0 } else { 2 }) { continue; }
            if peer_role != (if phase == 5 { -1 } else if phase == 4 { 2 } else if phase == 2 { 1 } else { 0 }) { continue; }
            if muted != (phase == 0) { continue; }
            if phase <= 1 {
                payload.clear();
                let uid = if phase == 0 { "apk-member-muted" } else { "apk-member-unmuted" };
                message::build_text_payload(uid,false,"","",false,payload);
                assert(ws_client::publish(ws,"g_msg",group.group_id[..],message::MSG_TEXT,payload[..],3,uid));
                assert(wait_for(ws,ws_client::EV_PUBLISH_ACK,uid,ev));
                if phase == 0 {
                    assert(ev.code == 13003);
                    write_stdout("android_ui_live: probe_member_muted\n");
                } else {
                    assert(ev.code == 0);
                    write_stdout("android_ui_live: probe_member_unmuted\n");
                }
            } else if phase == 2 { write_stdout("android_ui_live: probe_member_admin\n"); }
            else if phase == 3 { write_stdout("android_ui_live: probe_member_demoted\n"); }
            else if phase == 4 {
                write_stdout("android_ui_live: probe_owner_changed\n");
                wait_android_step("draft_ready");
                assert(api_client::set_group_mute(peer_api,group.group_id[..],true,err));
                wait_android_step("group_blocked");
                assert(api_client::set_member_mute(peer_api,group.group_id[..],user.user_id[..],true,600,err));
                assert(api_client::set_group_mute(peer_api,group.group_id[..],false,err));
                wait_android_step("member_blocked");
                assert(api_client::set_member_mute(peer_api,group.group_id[..],user.user_id[..],false,0,err));
                let sent_at = ws_client::mono_ms();
                var received = false;
                while !received && ws_client::mono_ms()-sent_at < 65000 {
                    let _ = ws_client::poll(ws,100,events);
                    for incoming in events {
                        if incoming.kind != ws_client::EV_INCOMING_MSG || incoming.down_msg.channel_type != 2 ||
                           incoming.down_msg.sender_id[..] != user.user_id[..] || incoming.down_msg.msg_type[..] != message::MSG_TEXT { continue; }
                        var text: u8[>..] = [];
                        message::parse_message_preview(message::MSG_TEXT,incoming.down_msg.msg_content[..],text);
                        if !starts_with(text[..],"speech aa") { continue; }
                        assert(!received && text[..] == "speech aa 你好");
                        received = true;
                    }
                    sleep_ms(50);
                }
                assert(received);
                write_stdout("android_ui_live: verified draft after both mute modes\n");
                assert(api_client::transfer_group_owner(peer_api,group.group_id[..],user.user_id[..],err));
                write_stdout("android_ui_live: probe_member_returned\n");
            } else {
                assert(members_now.len == 1);
                write_stdout("android_ui_live: probe_member_removed\n");
            }
            verified = true;
        }
        assert(verified);
    }
    check_inbox_sync(tablet,peer.user_id[..]);
    let sync_start = ws_client::mono_ms();
    var synced = false;
    while !synced && ws_client::mono_ms()-sync_start < 65000 {
        let _ = ws_client::poll(tablet,50,events);
        for event in events {
            if event.kind != ws_client::EV_CONV_SYNC { continue; }
            let data = ws_client::reply_data(tablet,event);
            var kind: u8[>..] = [];
            var tid: u8[>..] = [];
            let _ = json_codec::body_str(data,"kind",kind);
            let _ = json_codec::body_str(data,"target_id",tid);
            if kind[..] == "del_convers" && tid[..] == peer.user_id[..] && json_codec::body_i64(data,"channel_type",0) == 1 {
                synced = true;
            }
        }
        sleep_ms(40);
    }
    assert(synced);
    check_chat_list(tablet,peer.user_id[..],group.group_id[..],false);
    protocol::enc_qry_hismsgs(peer.user_id[..],1,0,20,q);
    assert(ws_client::query(tablet,"kept-history","qry_hismsgs","",q[..]));
    assert(wait_for(tablet,ws_client::EV_QUERY_ACK,"kept-history",ev) && ev.code == 0);
    protocol::decode_down_msgs_list(ws_client::reply_data(tablet,ev),hist);
    assert(hist.len == 12 && hist[0].msg_type[..] == message::MSG_CARD);
    write_stdout("android_ui_live: second device confirmed removal, group and 12 history entries retained\n");
    sleep_ms(2500);
    payload.clear();
    message::build_text_payload("Back after removal",false,"","",false,payload);
    assert(ws_client::publish(ws,"p_msg",user.user_id[..],message::MSG_TEXT,payload[..],3,"restore-row"));
    assert(wait_for(ws,ws_client::EV_PUBLISH_ACK,"restore-row",ev) && ev.code == 0);
    check_chat_list(tablet,peer.user_id[..],group.group_id[..],true);
    // Either test installation can be revoked first. Neither can inspect
    // the phone's session token. Confirm access with the surviving device.
    var single_seen = false;
    var both_revoked = false;
    let devices_start = ws_client::mono_ms();
    while ws_client::mono_ms()-devices_start < 90000 {
        sleep_ms(150);
        let laptop_alive = api_client::list_sessions(user_api,sessions,err);
        if laptop_alive && sessions.len == 3 { continue; }
        let tablet_alive = api_client::list_sessions(tablet_api,sessions,err);
        if !laptop_alive && !tablet_alive { both_revoked = true; break; }
        if !single_seen && laptop_alive != tablet_alive {
            if laptop_alive { assert(api_client::list_sessions(user_api,sessions,err)); }
            assert(sessions.len == 2 && android_session(sessions[..]) == android_id);
            single_seen = true;
            write_stdout("android_ui_live: probe_single_seen\n");
        }
    }
    assert(single_seen && both_revoked);
    var observer = api_client::AuthResult { .. };
    sign_in_observer(api,dir[..],PRIMARY,"apk-observer",observer);
    assert(observer.user_id[..] == user.user_id[..]);
    user_api = api_client::make_client(origin,"kchat",observer.authorization[..]);
    assert(api_client::list_sessions(user_api,sessions,err) && sessions.len == 2);
    assert(android_session(sessions[..]) == android_id);
    write_stdout("android_ui_live: verified single and bulk sign-out with current Android device retained\n");
    var rows: api_client::UserItem[>..] = [];
    let contacts_start = ws_client::mono_ms();
    var blocked_seen = false;
    var deleted = false;
    var applied = false;
    while ws_client::mono_ms()-contacts_start < 90000 {
        sleep_ms(200);
        if !deleted {
            assert(api_client::list_blocked_users(user_api,rows,err));
            if rows.len > 0 {
                assert(rows.len == 1 && rows[0].user_id[..] == peer.user_id[..]);
                if !blocked_seen {
                    assert(api_client::list_friends(peer_api,rows,err) && rows.len == 1);
                    blocked_seen = true;
                    write_stdout("android_ui_live: probe_blocked_seen\n");
                }
                continue;
            }
            assert(api_client::list_friends(peer_api,rows,err));
            if rows.len > 0 { continue; }
            assert(blocked_seen);
            deleted = true;
            write_stdout("android_ui_live: verified block, unblock and removal\n");
        }
        assert(api_client::list_requests(peer_api,rows,err));
        if rows.len == 1 {
            assert(!rows[0].outgoing && rows[0].user_id[..] == user.user_id[..]);
            if !applied { write_stdout("android_ui_live: probe_applied_seen\n"); }
            applied = true;
        } else if applied && rows.len == 0 { break; }
    }
    assert(deleted && applied && rows.len == 0);
    write_stdout("android_ui_live: verified application and withdrawal\n");
    for attempt in 2 {
        let greeting = if attempt == 0 { "第一次申请" } else { "再次申请" };
        assert(api_client::apply_friend(peer_api,user.user_id[..],err,greeting));
        let start_request = ws_client::mono_ms();
        while ws_client::mono_ms()-start_request < 60000 {
            sleep_ms(250);
            assert(api_client::list_requests(peer_api,rows,err));
            if rows.len == 0 { break; }
        }
        assert(rows.len == 0);
        assert(api_client::list_friends(peer_api,rows,err));
        if attempt == 0 { assert(rows.len == 0); }
        else { assert(rows.len == 1 && rows[0].user_id[..] == user.user_id[..]); }
    }
    assert(api_client::list_friends(user_api,rows,err) && rows.len == 1 && rows[0].user_id[..] == peer.user_id[..]);
    write_stdout("android_ui_live: verified rejection and both friend lists after acceptance\n");
    var alternate = api_client::AuthResult { .. };
    wait_android_step("alternate_wallet_ready");
    close_observer(user_api);
    sign_in_observer(api,dir[..],ALTERNATE,"apk-alternate",alternate);
    assert(alternate.user_id[..] != user.user_id[..]);
    let alt_api = api_client::make_client(origin,"kchat",alternate.authorization[..]);
    assert(api_client::list_sessions(alt_api,sessions,err) && sessions.len == 2);
    assert(android_session(sessions[..]) != android_id);
    assert(api_client::apply_friend(peer_api,alternate.user_id[..],err));
    assert(api_client::confirm_friend(alt_api,peer.user_id[..],true,err));
    var other_ws = ws_client::WsClient { .. };
    defer ws_client::disconnect(other_ws);
    assert(ws_client::connect(other_ws,origin,"kchat",peer.kchat_token[..],"logout-peer",err));
    assert(wait_for(other_ws,ws_client::EV_CONNECTED,"",ev));
    payload.clear();
    message::build_text_payload("Alternate account $btc $ETH $BTC https://example.test/$SOL",false,"","",false,payload);
    assert(ws_client::publish(other_ws,"p_msg",alternate.user_id[..],message::MSG_TEXT,payload[..],3,"alternate-message"));
    assert(wait_for(other_ws,ws_client::EV_PUBLISH_ACK,"alternate-message",ev) && ev.code == 0);
    write_stdout("android_ui_live: first session retired and alternate account received its own message\n");
    var restored = api_client::AuthResult { .. };
    assert(api_client::block_user(peer_api,user.user_id[..],err));
    wait_android_step("original_wallet_ready");
    close_observer(alt_api);
    sign_in_observer(api,dir[..],PRIMARY,"apk-return",restored);
    assert(restored.user_id[..] == user.user_id[..]);
    let restored_api = api_client::make_client(origin,"kchat",restored.authorization[..]);
    assert(api_client::list_sessions(restored_api,sessions,err) && sessions.len == 2);
    assert(android_session(sessions[..]) != android_id);
    assert(api_client::logout_server(restored_api,err));
    write_stdout("android_ui_live: verified both revocations and original account login\n");
    let ready = str(dir[..],"/retryReady");
    let begin = ws_client::mono_ms();
    while !file_exists(ready[..]) && ws_client::mono_ms()-begin < 65000 { sleep_ms(200); }
    assert(file_exists(ready[..]));
    assert(api_client::unblock_user(peer_api,user.user_id[..],err));
    for stage in 2 {
        payload.clear();
        message::build_text_payload(if stage == 0 { "Retry allowed" } else { "Delivered once" },false,"","",false,payload);
        let marker = str("delivery-",stage);
        assert(ws_client::publish(other_ws,"p_msg",user.user_id[..],message::MSG_TEXT,payload[..],3,marker[..]));
        assert(wait_for(other_ws,ws_client::EV_PUBLISH_ACK,marker[..],ev) && ev.code == 0);
        if stage == 1 { break; }
        let retry_start = ws_client::mono_ms();
        while ws_client::mono_ms()-retry_start < 30000 {
            sleep_ms(500);
            q.clear();
            protocol::enc_qry_hismsgs(user.user_id[..],1,0,20,q);
            assert(ws_client::query(other_ws,"delivery-history","qry_hismsgs","",q[..]));
            assert(wait_for(other_ws,ws_client::EV_QUERY_ACK,"delivery-history",ev) && ev.code == 0);
            hist.clear();
            protocol::decode_down_msgs_list(ws_client::reply_data(other_ws,ev),hist);
            if hist.len > 0 && hist[0].sender_id[..] == user.user_id[..] { break; }
        }
        assert(hist.len >= 2 && hist[0].sender_id[..] == user.user_id[..] && hist[1].client_uid[..] == "delivery-0");
        var text: u8[>..] = [];
        message::parse_message_preview(hist[0].msg_type[..],hist[0].msg_content[..],text);
        assert(text[..] == "delivery-failure aa 你好");
    }
    write_stdout("android_ui_live: verified rejection, draft protection and retry\n");
    let capture_start = ws_client::mono_ms();
    while ws_client::mono_ms()-capture_start < 90000 {
        sleep_ms(500);
        q.clear();
        protocol::enc_qry_hismsgs(user.user_id[..],1,0,20,q);
        assert(ws_client::query(other_ws,"capture-history","qry_hismsgs","",q[..]));
        assert(wait_for(other_ws,ws_client::EV_QUERY_ACK,"capture-history",ev) && ev.code == 0);
        hist.clear();
        protocol::decode_down_msgs_list(ws_client::reply_data(other_ws,ev),hist);
        if hist.len >= 2 && hist[0].msg_type[..] == message::MSG_IMG { break; }
    }
    assert(hist.len >= 2 && hist[0].sender_id[..] == user.user_id[..] && hist[1].client_uid[..] == "delivery-1");
    label.clear();
    assert(json_codec::body_str(hist[0].msg_content[..],"name",label) && label[..] == "Screenshot_chat.png");
    let capture_size = json_codec::body_i64(hist[0].msg_content[..],"size",0);
    assert(attachments::download(peer_api,hist[0].msg_id[..],capture_size,received));
    assert(starts_with(received[..],"\x89PNG\r\n\x1a\n"));
    var digest: u8[>..] = [];
    updater::compute_sha256_hex(received[..],digest);
    write_stdout(str("android_ui_live: capture_digest=",digest[..],"\n")[..]);
    var virtual_audio: u8[>..] = [];
    if env("KCHAT_TEST_VIRTUAL_AUDIO",virtual_audio) && virtual_audio[..] == "1" {
        let voice_start = ws_client::mono_ms();
        while ws_client::mono_ms()-voice_start < 60000 {
            sleep_ms(500);
            q.clear();
            protocol::enc_qry_hismsgs(user.user_id[..],1,0,20,q);
            assert(ws_client::query(other_ws,"voice-history","qry_hismsgs","",q[..]));
            assert(wait_for(other_ws,ws_client::EV_QUERY_ACK,"voice-history",ev) && ev.code == 0);
            hist.clear();
            protocol::decode_down_msgs_list(ws_client::reply_data(other_ws,ev),hist);
            if hist.len >= 2 && hist[0].msg_type[..] == message::MSG_FILE { break; }
        }
        assert(hist.len >= 2 && hist[0].sender_id[..] == user.user_id[..] && hist[1].msg_type[..] == message::MSG_IMG);
        label.clear();
        assert(json_codec::body_str(hist[0].msg_content[..],"name",label) && starts_with(label[..],"kchat_voice_") && ends_with(label[..],".m4a"));
        let audio_size = json_codec::body_i64(hist[0].msg_content[..],"size",0);
        assert(attachments::download(peer_api,hist[0].msg_id[..],audio_size,received));
        assert(received.len > 8 && received[4..8] == "ftyp");
        assert(write_file(str(dir[..],"/voice.m4a"),received[..]));
        write_stdout("android_ui_live: voice received after screenshot\n");
    }
    write_stdout("android_ui_live: PASS received, read, sent, edited and forwarded two messages in order\n");
}
