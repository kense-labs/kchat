// Live End-to-End Test: Pure-K KChat Client <-> kfik Unified Gateway (:9000) <-> KBoot DDD Services
// Exercises real HTTP/WS/Protobuf3/XOR, two concurrent clients, all IM features,
// and UI-driven Auth -> WS -> Send -> Receive -> Render flow.

import std;
import os;
import time;
import kgpui;
import src.domain.protocol;
import src.domain.message;
import src.infrastructure.api_client;
import src.infrastructure.ws_client;
import src.application.chat_state;
import src.interfaces.ui;

fn wait_event_kind(wsc: ws_client::WsClient&, kind: i32, tag_match: const u8[:], out: ws_client::WsEvent&) -> bool {
    let start = time::monotonic_ns();
    var evs: ws_client::WsEvent[>..] = [];
    while (time::monotonic_ns() - start) < 6000000000 {
        let _ = ws_client::poll(wsc, 30, evs);
        for ev in evs {
            if ev.kind == kind {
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

fn main() {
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

    // 2. Register Alice & Bob
    let ts = time::wall_ns() / 1000000;
    var a_acc: u8[>..] = []; a_acc.append("kchat_ka_"); format(a_acc, ts);
    var b_acc: u8[>..] = []; b_acc.append("kchat_kb_"); format(b_acc, ts);

    let base_api = api_client::make_client(server[..], setting.app_key[..], "");
    var a_auth = api_client::AuthResult { .. };
    var b_auth = api_client::AuthResult { .. };
    assert(api_client::register(base_api, a_acc[..], "pass1234", a_auth, err));
    assert(api_client::register(base_api, b_acc[..], "pass1234", b_auth, err));

    let a_api = api_client::make_client(server[..], setting.app_key[..], a_auth.authorization[..]);
    let b_api = api_client::make_client(server[..], setting.app_key[..], b_auth.authorization[..]);

    // 3. Navigator, profile, user search, friend lifecycle, online status
    var nav: api_client::StrItem[>..] = [];
    assert(api_client::navigator_servers(a_api, a_auth.kchat_token[..], nav, err));
    assert(nav.len > 0);
    assert(api_client::update_profile(a_api, "Alice PureK", "", err));

    var found_users: api_client::UserItem[>..] = [];
    assert(api_client::search_users(a_api, b_acc[..], found_users, err));
    assert(found_users.len > 0);

    assert(api_client::apply_friend(a_api, b_auth.user_id[..], err));
    assert(api_client::set_friend_display_name(a_api, b_auth.user_id[..], "Bob Remark", err));
    var friends: api_client::UserItem[>..] = [];
    assert(api_client::list_friends(a_api, friends, err));
    var has_bob = false;
    for f in friends { if f.user_id[..] == b_auth.user_id[..] { has_bob = true; } }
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

    // 9. Reactions, Favorites, Pin, Read Receipt, Edit, Recall, Tags, Conversations, History
    var q: u8[>..] = [];
    protocol::enc_msg_ext(msg_id[..], "+1", "+1", q);
    assert(ws_client::query(ws_b, "ext1", "msg_exset", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "ext1", ev) && ev.code == 0);

    protocol::enc_qry_msg_exset_one(msg_id[..], q);
    assert(ws_client::query(ws_a, "extq", "qry_msg_exset", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "extq", ev) && ev.code == 0);
    var exts: protocol::MsgExtItemPb[>..] = [];
    protocol::decode_msg_exset_resp(ev.data[..], exts);
    assert(exts.len >= 1 && exts[0].key[..] == "+1");

    protocol::enc_favorite_msg(msg_id[..], q);
    assert(ws_client::query(ws_b, "fav1", "add_favorite_msgs", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "fav1", ev) && ev.code == 0);

    protocol::enc_qry_favorites(20, q);
    assert(ws_client::query(ws_b, "favq", "qry_favorite_msgs", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "favq", ev) && ev.code == 0);
    var favs: protocol::FavoriteMsgPb[>..] = [];
    protocol::decode_favorite_msgs(ev.data[..], favs);
    assert(favs.len >= 1);

    protocol::enc_top_msg(b_auth.user_id[..], 1, msg_id[..], q);
    assert(ws_client::query(ws_a, "pin1", "set_top_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "pin1", ev) && ev.code == 0);

    protocol::enc_top_msg(b_auth.user_id[..], 1, "", q);
    assert(ws_client::query(ws_a, "pinq", "get_top_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "pinq", ev) && ev.code == 0);
    var top_dm = protocol::DownMsgPb { .. };
    assert(protocol::decode_top_msg(ev.data[..], top_dm) && top_dm.msg_id[..] == msg_id[..]);

    protocol::enc_mark_read_one(msg_id[..], q);
    assert(ws_client::query(ws_b, "rd1", "mark_read", "", q[..]));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "rd1", ev) && ev.code == 0);

    protocol::enc_qry_read_detail(b_auth.user_id[..], 1, msg_id[..], q);
    assert(ws_client::query(ws_a, "rdq", "qry_read_detail", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "rdq", ev) && ev.code == 0);
    var rd = protocol::ReadDetailPb { .. };
    protocol::decode_read_detail(ev.data[..], rd);
    assert(rd.read_count >= 1);

    protocol::enc_user_conver_tag("vip", "VIP", q);
    assert(ws_client::query(ws_a, "tag1", "create_user_conver_tags", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "tag1", ev) && ev.code == 0);

    assert(ws_client::query(ws_a, "tagq", "qry_user_conver_tags", "", ""));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "tagq", ev) && ev.code == 0);
    var tags: protocol::ConverTagPb[>..] = [];
    protocol::decode_conver_tags(ev.data[..], tags);
    assert(tags.len >= 1);

    protocol::enc_qry_convers(50, q);
    assert(ws_client::query(ws_a, "convq", "qry_convers", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "convq", ev) && ev.code == 0);
    var convs: protocol::ConversationPb[>..] = [];
    protocol::decode_conversations_list(ev.data[..], convs);
    assert(convs.len >= 2);

    protocol::enc_qry_hismsgs(b_auth.user_id[..], 1, 0, 20, q);
    assert(ws_client::query(ws_a, "hisq", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "hisq", ev) && ev.code == 0);
    var hist: protocol::DownMsgPb[>..] = [];
    protocol::decode_down_msgs_list(ev.data[..], hist);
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
    protocol::decode_rtc_room(ev.data[..], room);
    assert(room.room_id[..] == rid[..] && room.members.len >= 2);

    assert(ws_client::query(ws_a, "rtc4", "rtc_hangup", rid[..], ""));
    assert(wait_event_kind(ws_a, ws_client::EV_QUERY_ACK, "rtc4", ev) && ev.code == 0);
    assert(ws_client::query(ws_b, "rtc5", "rtc_hangup", rid[..], ""));
    assert(wait_event_kind(ws_b, ws_client::EV_QUERY_ACK, "rtc5", ev) && ev.code == 0);

    // 11. Password update & re-login verification
    assert(api_client::update_password(b_api, "pass1234", "pass5678", err));
    var b_relogin = api_client::AuthResult { .. };
    assert(api_client::login(base_api, b_acc[..], "pass5678", b_relogin, err));
    assert(b_relogin.user_id[..] == b_auth.user_id[..]);

    // 12. Full UI + KChatState + live kfik-routed KChat E2E flow (UI Register -> WS Connect -> UI Send -> Bob Receives)
    var app = kgpui::App<i64> { .. };
    var tree = kgpui::Tree { .. };
    var drv = kgpui::TestDriver { .. };
    var elements = kgpui::Elements { .. };
    assert(drv.open_test_driver(app, 1120, 740, 1));

    var ui_st = chat_state::KChatState { .. };
    var ui_ws = ws_client::WsClient { .. };
    defer ws_client::disconnect(ui_ws);
    var active_field: i32 = kchat_ui::FLD_ACCOUNT;

    var c_acc: u8[>..] = []; c_acc.append("kchat_kc_"); format(c_acc, ts);
    chat_state::set256(ui_st.in_server, server[..]);
    chat_state::set64(ui_st.in_org, "100001");
    ui_st.auth_mode = chat_state::AUTH_REGISTER;
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_ACCOUNT, c_acc[..]));
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_PASSWORD, "pass1234"));
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_CONFIRM, "pass1234"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_AUTH_SUBMIT));
    assert(ui_st.session.active);

    // Pump WS until connected
    let wstart = time::monotonic_ns();
    while !ui_st.ws_connected && (time::monotonic_ns() - wstart) < 5000000000 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
    }
    assert(ui_st.ws_connected);

    // Open conversation with Bob & send message through UI composer action
    chat_state::open_or_create_conversation(ui_st, ui_ws, b_auth.user_id[..], 1, "Bob");
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_COMPOSER, "Hello via KChat UI E2E!"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SEND_MSG));
    assert(ui_st.in_composer.len == 0);

    // Verify Bob receives the UI-sent message live over WebSocket
    assert(wait_event_kind(ws_b, ws_client::EV_INCOMING_MSG, "", ev));
    assert(find(ev.down_msg.msg_content[..], "Hello via KChat UI E2E!") >= 0);

    // Pump ack into UI state and render full Chats view
    for _ in 10 {
        let _ = chat_state::pump_ws(ui_st, ui_ws, 20);
    }
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, ui_st, active_field));
    assert(tree.nodes.len > 20);

    print("e2e_live_test: ALL 12 stages passed (HTTP + WS + Protobuf3/XOR + RTC + live UI E2E)\n");
}
