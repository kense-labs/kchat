// Live End-to-End Parity Test: Pure-K KChat <-> Pure-K im-server
// Exercises real HTTP/WS/Protobuf3/XOR, two concurrent clients, all IM features,
// and UI-driven Auth -> WS -> Send -> Receive -> Render flow.

import std;
import os;
import time;
import kgpui;
import src.pb;
import src.api;
import src.ws;
import src.model;
import src.ui;

fn wait_event_kind(wsc: ws::WsClient&, kind: i32, tag_match: const u8[:], out: ws::WsEvent&) -> bool {
    let start = time::monotonic_ns();
    var evs: ws::WsEvent[>..] = [];
    while (time::monotonic_ns() - start) < 6000000000 {
        let _ = ws::poll(wsc, 30, evs);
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
        server.append("http://127.0.0.1:9003");
    }

    var err: u8[>..] = [];
    // 1. Health & Organization resolution
    assert(api::health_check(server[..], err));
    var setting = api::ServerSetting { .. };
    assert(api::resolve_org(server[..], "100001", setting, err));
    assert(setting.app_key[..] == "appkey");

    // 2. Register Alice & Bob
    let ts = time::wall_ns() / 1000000;
    var a_acc: u8[>..] = []; a_acc.append("kchat_ka_"); format(a_acc, ts);
    var b_acc: u8[>..] = []; b_acc.append("kchat_kb_"); format(b_acc, ts);

    let base_api = api::make_client(server[..], setting.app_key[..], "");
    var a_auth = api::AuthResult { .. };
    var b_auth = api::AuthResult { .. };
    assert(api::register(base_api, a_acc[..], "pass1234", a_auth, err));
    assert(api::register(base_api, b_acc[..], "pass1234", b_auth, err));

    let a_api = api::make_client(server[..], setting.app_key[..], a_auth.authorization[..]);
    let b_api = api::make_client(server[..], setting.app_key[..], b_auth.authorization[..]);

    // 3. Navigator, profile, user search, friend lifecycle, online status
    var nav: api::StrItem[>..] = [];
    assert(api::navigator_servers(a_api, a_auth.im_token[..], nav, err));
    assert(nav.len > 0);
    assert(api::update_profile(a_api, "Alice PureK", "", err));

    var found_users: api::UserItem[>..] = [];
    assert(api::search_users(a_api, b_acc[..], found_users, err));
    assert(found_users.len > 0);

    assert(api::apply_friend(a_api, b_auth.user_id[..], err));
    assert(api::set_friend_display_name(a_api, b_auth.user_id[..], "Bob Remark", err));
    var friends: api::UserItem[>..] = [];
    assert(api::list_friends(a_api, friends, err));
    var has_bob = false;
    for f in friends { if f.user_id[..] == b_auth.user_id[..] { has_bob = true; } }
    assert(has_bob);

    // 4. Group creation, invite, members, announcement, mute, admin
    var mids: api::StrItem[>..] = [];
    mids.push(api::make_str_item(a_auth.user_id[..]));
    var grp = api::GroupItem { .. };
    assert(api::create_group(a_api, "KChat Pure-K Squad", mids[..], grp, err));
    assert(grp.group_id.len > 0);

    var inv: api::StrItem[>..] = [];
    inv.push(api::make_str_item(b_auth.user_id[..]));
    assert(api::invite_group_members(a_api, grp.group_id[..], inv[..], err));

    var gmembers: api::UserItem[>..] = [];
    assert(api::list_group_members(a_api, grp.group_id[..], gmembers, err));
    assert(gmembers.len >= 2);

    assert(api::set_group_announcement(a_api, grp.group_id[..], "Pure-K KChat Announcement", err));
    var ann: u8[>..] = [];
    assert(api::get_group_announcement(a_api, grp.group_id[..], ann, err));
    assert(ann[..] == "Pure-K KChat Announcement");

    assert(api::set_group_mute(a_api, grp.group_id[..], true, err));
    assert(api::set_group_mute(a_api, grp.group_id[..], false, err));
    assert(api::set_group_admin(a_api, grp.group_id[..], b_auth.user_id[..], true, err));
    assert(api::set_group_admin(a_api, grp.group_id[..], b_auth.user_id[..], false, err));

    // 5. File upload & feedback
    var up = api::UploadedFile { .. };
    assert(api::upload_file(a_api, "pure-k-kchat-attachment-payload", up, err));
    assert(find(up.url[..], "/files/") >= 0);
    assert(api::submit_feedback(a_api, "Pure-K KChat E2E feedback", err));

    // 6. Real-time binary Protobuf3 + XOR WebSocket between Alice & Bob
    var ws_a = ws::WsClient { .. };
    var ws_b = ws::WsClient { .. };
    defer ws::disconnect(ws_a);
    defer ws::disconnect(ws_b);

    assert(ws::connect(ws_a, nav[0].val[..], setting.app_key[..], a_auth.im_token[..], "dev-a", err));
    assert(ws::connect(ws_b, nav[0].val[..], setting.app_key[..], b_auth.im_token[..], "dev-b", err));

    var ev = ws::WsEvent { .. };
    assert(wait_event_kind(ws_a, ws::EV_CONNECTED, "", ev));
    assert(wait_event_kind(ws_b, ws::EV_CONNECTED, "", ev));

    // Online status check after WS connect
    var check_ids: api::StrItem[>..] = [];
    check_ids.push(api::make_str_item(b_auth.user_id[..]));
    var onl_list: api::OnlineItem[>..] = [];
    assert(api::query_online_status(a_api, check_ids[..], onl_list, err));
    assert(onl_list.len == 1 && onl_list[0].is_online);

    // 7. Private message real-time send & live push
    var payload: u8[>..] = [];
    model::build_text_payload("Hello from Pure-K KChat!", false, "", "", false, payload);
    assert(ws::publish(ws_a, "p_msg", b_auth.user_id[..], "jg:text", payload[..], 3, "pk-1"));

    assert(wait_event_kind(ws_a, ws::EV_PUBLISH_ACK, "pk-1", ev));
    assert(ev.code == 0 && ev.msg_id.len > 0);
    let msg_id = ev.msg_id;

    assert(wait_event_kind(ws_b, ws::EV_INCOMING_MSG, "", ev));
    assert(ev.down_msg.msg_id[..] == msg_id[..]);
    assert(find(ev.down_msg.msg_content[..], "Hello from Pure-K KChat!") >= 0);

    // 8. Group message real-time send & live push
    var gpay: u8[>..] = [];
    model::build_text_payload("Hello Pure-K Group!", false, "", "", true, gpay);
    assert(ws::publish(ws_a, "g_msg", grp.group_id[..], "jg:text", gpay[..], 3, "pk-g1"));
    assert(wait_event_kind(ws_a, ws::EV_PUBLISH_ACK, "pk-g1", ev));
    assert(ev.code == 0);
    assert(wait_event_kind(ws_b, ws::EV_INCOMING_MSG, "", ev));
    assert(find(ev.down_msg.msg_content[..], "Hello Pure-K Group!") >= 0);

    // 9. Reactions, Favorites, Pin, Read Receipt, Edit, Recall, Tags, Conversations, History
    var q: u8[>..] = [];
    pb::enc_msg_ext(msg_id[..], "+1", "+1", q);
    assert(ws::query(ws_b, "ext1", "msg_exset", "", q[..]));
    assert(wait_event_kind(ws_b, ws::EV_QUERY_ACK, "ext1", ev) && ev.code == 0);

    pb::enc_qry_msg_exset_one(msg_id[..], q);
    assert(ws::query(ws_a, "extq", "qry_msg_exset", "", q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "extq", ev) && ev.code == 0);
    var exts: pb::MsgExtItemPb[>..] = [];
    pb::decode_msg_exset_resp(ev.data[..], exts);
    assert(exts.len >= 1 && exts[0].key[..] == "+1");

    pb::enc_favorite_msg(msg_id[..], q);
    assert(ws::query(ws_b, "fav1", "add_favorite_msgs", "", q[..]));
    assert(wait_event_kind(ws_b, ws::EV_QUERY_ACK, "fav1", ev) && ev.code == 0);

    pb::enc_qry_favorites(20, q);
    assert(ws::query(ws_b, "favq", "qry_favorite_msgs", "", q[..]));
    assert(wait_event_kind(ws_b, ws::EV_QUERY_ACK, "favq", ev) && ev.code == 0);
    var favs: pb::FavoriteMsgPb[>..] = [];
    pb::decode_favorite_msgs(ev.data[..], favs);
    assert(favs.len >= 1);

    pb::enc_top_msg(b_auth.user_id[..], 1, msg_id[..], q);
    assert(ws::query(ws_a, "pin1", "set_top_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "pin1", ev) && ev.code == 0);

    pb::enc_top_msg(b_auth.user_id[..], 1, "", q);
    assert(ws::query(ws_a, "pinq", "get_top_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "pinq", ev) && ev.code == 0);
    var top_dm = pb::DownMsgPb { .. };
    assert(pb::decode_top_msg(ev.data[..], top_dm) && top_dm.msg_id[..] == msg_id[..]);

    pb::enc_mark_read_one(msg_id[..], q);
    assert(ws::query(ws_b, "rd1", "mark_read", "", q[..]));
    assert(wait_event_kind(ws_b, ws::EV_QUERY_ACK, "rd1", ev) && ev.code == 0);

    pb::enc_qry_read_detail(b_auth.user_id[..], 1, msg_id[..], q);
    assert(ws::query(ws_a, "rdq", "qry_read_detail", "", q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "rdq", ev) && ev.code == 0);
    var rd = pb::ReadDetailPb { .. };
    pb::decode_read_detail(ev.data[..], rd);
    assert(rd.read_count >= 1);

    pb::enc_user_conver_tag("vip", "VIP", q);
    assert(ws::query(ws_a, "tag1", "create_user_conver_tags", "", q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "tag1", ev) && ev.code == 0);

    assert(ws::query(ws_a, "tagq", "qry_user_conver_tags", "", ""));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "tagq", ev) && ev.code == 0);
    var tags: pb::ConverTagPb[>..] = [];
    pb::decode_conver_tags(ev.data[..], tags);
    assert(tags.len >= 1);

    pb::enc_qry_convers(50, q);
    assert(ws::query(ws_a, "convq", "qry_convers", "", q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "convq", ev) && ev.code == 0);
    var convs: pb::ConversationPb[>..] = [];
    pb::decode_conversations_list(ev.data[..], convs);
    assert(convs.len >= 2);

    pb::enc_qry_hismsgs(b_auth.user_id[..], 1, 0, 20, q);
    assert(ws::query(ws_a, "hisq", "qry_hismsgs", "", q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "hisq", ev) && ev.code == 0);
    var hist: pb::DownMsgPb[>..] = [];
    pb::decode_down_msgs_list(ev.data[..], hist);
    assert(hist.len >= 1);

    var mod_pay: u8[>..] = [];
    model::build_text_payload("Edited Pure-K message", false, "", "", false, mod_pay);
    pb::enc_modify_msg(msg_id[..], "jg:text", mod_pay[..], q);
    assert(ws::query(ws_a, "mod1", "modify_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "mod1", ev) && ev.code == 0);

    pb::enc_recall_msg(msg_id[..], q);
    assert(ws::query(ws_a, "rec1", "recall_msg", "", q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "rec1", ev) && ev.code == 0);

    // 10. RTC room full signaling lifecycle
    var rid: u8[>..] = []; rid.append("kchat-k-rtc-"); format(rid, ts);
    pb::enc_rtc_req(1, rid[..], "", q);
    assert(ws::query(ws_a, "rtc1", "rtc_create", rid[..], q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "rtc1", ev) && ev.code == 0);

    pb::enc_rtc_req(1, rid[..], b_auth.user_id[..], q);
    assert(ws::query(ws_a, "rtc2", "rtc_invite", rid[..], q[..]));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "rtc2", ev) && ev.code == 0);

    assert(ws::query(ws_b, "rtc3", "rtc_accept", rid[..], ""));
    assert(wait_event_kind(ws_b, ws::EV_QUERY_ACK, "rtc3", ev) && ev.code == 0);

    assert(ws::query(ws_a, "rtc_q", "rtc_qry", rid[..], ""));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "rtc_q", ev) && ev.code == 0);
    var room = pb::RtcRoomPb { .. };
    pb::decode_rtc_room(ev.data[..], room);
    assert(room.room_id[..] == rid[..] && room.members.len >= 2);

    assert(ws::query(ws_a, "rtc4", "rtc_hangup", rid[..], ""));
    assert(wait_event_kind(ws_a, ws::EV_QUERY_ACK, "rtc4", ev) && ev.code == 0);
    assert(ws::query(ws_b, "rtc5", "rtc_hangup", rid[..], ""));
    assert(wait_event_kind(ws_b, ws::EV_QUERY_ACK, "rtc5", ev) && ev.code == 0);

    // 11. Password update & re-login verification
    assert(api::update_password(b_api, "pass1234", "pass5678", err));
    var b_relogin = api::AuthResult { .. };
    assert(api::login(base_api, b_acc[..], "pass5678", b_relogin, err));
    assert(b_relogin.user_id[..] == b_auth.user_id[..]);

    // 12. Full UI + KChatState + live im-server E2E flow (UI Register -> WS Connect -> UI Send -> Bob Receives)
    var app = kgpui::App<i64> { .. };
    var tree = kgpui::Tree { .. };
    var drv = kgpui::TestDriver { .. };
    var elements = kgpui::Elements { .. };
    assert(drv.open_test_driver(app, 1120, 740, 1));

    var ui_st = model::KChatState { .. };
    var ui_ws = ws::WsClient { .. };
    defer ws::disconnect(ui_ws);
    var active_field: i32 = kchat_ui::FLD_ACCOUNT;

    var c_acc: u8[>..] = []; c_acc.append("kchat_kc_"); format(c_acc, ts);
    model::set256(ui_st.in_server, server[..]);
    model::set64(ui_st.in_org, "100001");
    ui_st.auth_mode = model::AUTH_REGISTER;
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_ACCOUNT, c_acc[..]));
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_PASSWORD, "pass1234"));
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_CONFIRM, "pass1234"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_AUTH_SUBMIT));
    assert(ui_st.session.active);

    // Pump WS until connected
    let wstart = time::monotonic_ns();
    while !ui_st.ws_connected && (time::monotonic_ns() - wstart) < 5000000000 {
        let _ = model::pump_ws(ui_st, ui_ws, 20);
    }
    assert(ui_st.ws_connected);

    // Open conversation with Bob & send message through UI composer action
    model::open_or_create_conversation(ui_st, ui_ws, b_auth.user_id[..], 1, "Bob");
    assert(kchat_ui::handle_text_input(ui_st, kchat_ui::FLD_COMPOSER, "Hello via KChat UI E2E!"));
    assert(kchat_ui::handle_action(ui_st, ui_ws, active_field, kchat_ui::ACT_SEND_MSG));
    assert(ui_st.in_composer.len == 0);

    // Verify Bob receives the UI-sent message live over WebSocket
    assert(wait_event_kind(ws_b, ws::EV_INCOMING_MSG, "", ev));
    assert(find(ev.down_msg.msg_content[..], "Hello via KChat UI E2E!") >= 0);

    // Pump ack into UI state and render full Chats view
    for _ in 10 {
        let _ = model::pump_ws(ui_st, ui_ws, 20);
    }
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, ui_st, active_field));
    assert(tree.nodes.len > 20);

    print("e2e_live_test: ALL 12 stages passed (HTTP + WS + Protobuf3/XOR + RTC + live UI E2E)\n");
}
