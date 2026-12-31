// Pure-K Headless Verification Suite for KChat Mobile (Domain + KMOB v3 + 21 Screens + Gestures + RTL).

import std;
import tests.application.push_registration;
import tests.application.mobile_recovery;
import tests.application.mobile_qr_login;
import src.application.update_status;
import channel;
import net;
import src.domain.mobile_qr;
import src.application.mobile_profile;
import kense_plugin_protocol;
import src.domain.protocol;
import os;
import src.application.mobile_media;
import src.application.draft_transfer;
import src.application.mobile_drafts;
import src.application.mobile_session;
import src.application.ordered_forward;
import src.infrastructure.async_net;
import src.infrastructure.device_vault;
import src.infrastructure.draft_writer;
import src.infrastructure.preferences;
import src.domain.message;
import src.domain.chat_links;
import src.domain.link_preview;
import src.domain.emoji_catalog;
import src.domain.translator;
import src.domain.mobile_nav;
import src.domain.mobile_input;
import src.interfaces.mobile_ui_chat;
import src.interfaces.mobile_ui_tabs;
import src.domain.mobile_motion;
import src.domain.release_info;
import src.domain.ios_iloader;
import src.domain.voice;
import src.application.chat_state;
import src.domain.settings_sync;
import src.application.mobile_unread;
import src.application.mobile_dictation;
import src.application.mobile_mentions;
import src.application.mobile_editor;
import src.application.mobile_trade;
import src.application.mobile_delivery;
import src.application.trade_analysis;
import src.application.mobile_document;
import src.application.mobile_feedback;
import src.application.mobile_group_edit;
import src.application.mobile_members;
import src.application.mobile_devices;
import src.application.mobile_contacts;
import src.infrastructure.http_bridge;
import src.infrastructure.attachments;
import src.infrastructure.ws_client;
import src.infrastructure.api_client;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_theme;
import src.interfaces.mobile_aurora;
import src.interfaces.mobile_ui;

fn read_u16_le(b: const u8[:], off: i64) -> i32 {
    let lo: i32 = b[off];
    let hi: i32 = b[off + 1];
    return lo + hi * 256;
}

fn read_u32_le(b: const u8[:], off: i64) -> u32 {
    let b0: u32 = b[off];
    let b1: u32 = b[off + 1];
    let b2: u32 = b[off + 2];
    let b3: u32 = b[off + 3];
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

fn verify_kmob_frame(buf: const u8[:], expect_kb: bool) {
    assert(buf.len >= 32);
    assert(read_u32_le(buf, 0) == mobile_kmob::KMOB_MAGIC);
    assert(read_u16_le(buf, 4) == 3);
    let flags = read_u16_le(buf, 6);
    assert(((flags & mobile_kmob::FLAG_WANTS_KEYBOARD) != 0) == expect_kb);
    let op_cnt = read_u16_le(buf, 14);
    let sem_cnt = read_u16_le(buf, 16);
    let txt_len = read_u32_le(buf, 20) as i64;
    assert(op_cnt > 0);
    assert(32 + (op_cnt as i64) * 40 + (sem_cnt as i64) * 24 + txt_len == buf.len);
}

fn test_nav_and_new_contracts() {
    var nav = mobile_nav::NavStack { .. };
    mobile_nav::nav_reset(nav, mobile_nav::SCREEN_AUTH);
    assert(mobile_nav::nav_current(nav) == mobile_nav::SCREEN_AUTH);
    assert(mobile_nav::is_valid_screen(mobile_nav::SCREEN_QR_SCAN) && mobile_nav::is_valid_screen(mobile_nav::SCREEN_QR_CONFIRM));
    assert(!mobile_nav::is_valid_screen(mobile_nav::SCREEN_MAX_ID + 1));
    assert(mobile_nav::nav_push(nav, mobile_nav::SCREEN_QR_CARD));
    assert(mobile_nav::nav_push(nav, mobile_nav::SCREEN_QR_SCAN));
    assert(mobile_nav::nav_push(nav, mobile_nav::SCREEN_QR_CONFIRM));
    assert(mobile_nav::nav_pop(nav) && mobile_nav::nav_current(nav) == mobile_nav::SCREEN_QR_SCAN);
    assert(mobile_nav::nav_pop(nav) && mobile_nav::nav_current(nav) == mobile_nav::SCREEN_QR_CARD);
    assert(mobile_nav::nav_push(nav, mobile_nav::SCREEN_FAVORITES));
    assert(mobile_nav::nav_push(nav, mobile_nav::SCREEN_BLOCKED));
    assert(!mobile_nav::nav_push(nav, 999));
    assert(mobile_nav::nav_current(nav) == mobile_nav::SCREEN_BLOCKED);
    assert(mobile_nav::nav_pop(nav));
    assert(mobile_nav::nav_current(nav) == mobile_nav::SCREEN_FAVORITES);

    // Hold-to-Talk 3-zone classifier
    assert(mobile_nav::voice_target(mobile_nav::VOICE_HOLD_CANCEL,false,true) == mobile_nav::VOICE_HOLD_ASR);
    assert(mobile_nav::voice_target(mobile_nav::VOICE_HOLD_RECORD,true,false) == mobile_nav::VOICE_HOLD_CANCEL);
    assert(mobile_nav::classify_voice_hold_zone(0, 0) == mobile_nav::VOICE_HOLD_RECORD);
    assert(mobile_nav::classify_voice_hold_zone(0, -60) == mobile_nav::VOICE_HOLD_CANCEL);
    assert(mobile_nav::classify_voice_hold_zone(80, -10) == mobile_nav::VOICE_HOLD_ASR);
    assert(mobile_nav::classify_voice_hold_zone(80, -60) == mobile_nav::VOICE_HOLD_CANCEL);

    // Swipe-left reveal & snap
    assert(mobile_nav::clamp_swipe_reveal(-20, 240) == 0);
    assert(mobile_nav::clamp_swipe_reveal(300, 240) == 240);
    assert(mobile_nav::snap_swipe_reveal(100, 240) == 0);
    assert(mobile_nav::snap_swipe_reveal(130, 240) == 240);

    // Group collage columns & font clamp
    assert(mobile_nav::group_collage_cols(1) == 1);
    assert(mobile_nav::group_collage_cols(4) == 2);
    assert(mobile_nav::group_collage_cols(7) == 3);
    assert(mobile_nav::clamp_font_level(-1) == 0);
    assert(mobile_nav::clamp_font_level(9) == 2);
}

fn test_emoji_catalog_search() {
    assert(emoji_catalog::COUNT == 3963);
    var hits: i32[>..] = [];
    let all_n = emoji_catalog::search("", hits, 200);
    assert(all_n == 200);
    var total: i32 = 0;
    for group in 9 {
        let n = emoji_catalog::search("", hits, emoji_catalog::COUNT, (group as! i32) + 1);
        assert(n > 0);
        total += n;
    }
    assert(total == emoji_catalog::COUNT);
    for i in total {
        let g = emoji_catalog::glyph_at(i);
        assert(g.len > 0 && g.len <= 64);
    }
    assert(emoji_catalog::search("长颈鹿", hits) > 0);
    assert(emoji_catalog::search("🧑🏻‍❤️‍💋‍🧑🏼", hits) == 1);
    assert(emoji_catalog::suffix_bytes("hello👩🏽‍💻") == "👩🏽‍💻".len);
    assert(!emoji_catalog::fits_composer(2044, 5));
    var draft: u8[..2048] = "Hi he";
    var preview: u8[..256] = "";
    assert(!mobile_input::reopen_suffix(draft, preview, "Hi"));
    assert(mobile_input::reopen_suffix(draft, preview, "he"));
    assert(draft[..] == "Hi " && preview[..] == "he");
    assert(!mobile_input::reopen_suffix(draft, preview, "Hi "));
    assert(!message::has_rtl_script("The most important چچ"));
    assert(message::has_rtl_script("😀 123 سلام hello"));
    let zh_n = emoji_catalog::search("笑哭", hits, 50);
    assert(zh_n >= 2);
    let en_n = emoji_catalog::search("FIRE", hits, 50);
    assert(en_n >= 1);
    assert(emoji_catalog::glyph_at(hits[0]) == "🔥");
}

fn test_message_symbols() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    st.messages.clear();
    var m = chat_state::ChatMessage { conv_target:st.active_target,channel_type:st.active_ch_type,msg_id:"symbols",.. };
    m.msg_type.append(message::MSG_TEXT);
    m.text.append("$btc $ETH $BTC https://example.test/$SOL `$BNB`");
    var tags = kplugin::CashtagList { .. };
    assert(mobile_trade::cashtags(m,tags) == 2);
    assert(tags.symbols[0][..] == "BTCUSDT" && tags.symbols[1][..] == "ETHUSDT");
    m.text.append(" $XRP");
    assert(mobile_trade::cashtags(m,tags) == 3 && tags.symbols[2][..] == "XRPUSDT");
    st.messages.push(m);
    var symbol: u8[>..] = [];
    assert(!mobile_trade::resolve_tag(st,-1,0,false,symbol));
    assert(!mobile_trade::resolve_tag(st,0,-1,false,symbol));
    assert(!mobile_trade::resolve_tag(st,0,3,false,symbol));
    assert(!mobile_trade::resolve_tag(st,0,0,true,symbol));
    assert(mobile_trade::resolve_tag(st,0,1,false,symbol) && symbol[..] == "ETHUSDT");
    var ui = mobile_theme::MobileUiState { w:320,h:568,scale:2,.. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_CHAT);
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    for side in 2 {
        st.rtl = side == 1;
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        var found: i64 = 0;
        var links: i32 = 0;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_OPEN_LINK { links += 1; }
            if h.action != mobile_theme::ACT_CASHTAG { continue; }
            assert(h.long_action == mobile_theme::ACT_MSG_ACTION_MENU && h.link_start == found);
            assert(h.h == 48 && h.x >= 0 && h.x+h.w <= 320 && h.y >= 0 && h.y+h.h <= 568);
            found += 1;
        }
        assert(found == 3 && links == 1);
    }
    st.messages[0].is_recalled = true;
    assert(!mobile_trade::resolve_tag(st,0,0,false,symbol));
    let _ = mobile_ui::render_frame(fb,st,ui,data);
    for h in fb.hits { assert(h.action != mobile_theme::ACT_CASHTAG); }
    st.messages[0].is_recalled = false;
    st.active_target = "another";
    assert(!mobile_trade::resolve_tag(st,0,0,false,symbol));
    st.trade_ind_macd = true;
    st.trade_ind_vpvr = true;
    st.trade_symbol = "ETHUSDT";
    ui.chart.count = 96;
    ui.chart.first = 0;
    ui.chart.owner = st.session.user_id;
    mobile_trade::reset_account(ui.chart,st);
    assert(st.trade_dirty && !st.trade_ind_macd && !st.trade_ind_vpvr && st.trade_symbol[..] == "BTCUSDT");
    assert(ui.chart.owner.len == 0 && ui.chart.first == 192 && ui.chart.count == 48);
}

fn test_trade_chart() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var ui = mobile_theme::MobileUiState { w:320, h:568, scale:2, .. };
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    assert(mobile_trade::open_chart(ui.chart,st,-1));
    assert(ui.chart.bars.len == 240 && ui.chart.volume.len == 24 && st.trade_last_price.len > 0);
    assert(mobile_trade::can_share(ui.chart,st,false));
    let old_channel = st.active_ch_type;
    let old_role = st.group_role;
    let old_silent = st.group_silent;
    st.active_ch_type = 2;
    ui.chart.channel = 2;
    st.group_role = 0;
    st.group_silent = true;
    st.group_members.clear();
    st.group_members.push(api_client::UserItem { is_allow:true,user_id:st.session.user_id,.. });
    assert(mobile_trade::can_share(ui.chart,st,false));
    st.group_members[0].is_mute = true;
    assert(!mobile_trade::can_share(ui.chart,st,false));
    st.group_members.clear();
    st.active_ch_type = old_channel;
    ui.chart.channel = old_channel;
    st.group_role = old_role;
    st.group_silent = old_silent;
    assert(!mobile_trade::shareable(true,true,true,false,false,false));
    assert(!mobile_trade::shareable(true,true,true,true,false,true));
    assert(!mobile_trade::shareable(true,false,true,true,false,false));
    mobile_trade::viewport(ui.chart,-7,96);
    assert(ui.chart.first == 0);
    mobile_trade::viewport(ui.chart,299,24);
    assert(ui.chart.first == 216 && ui.chart.count == 24);
    mobile_trade::viewport(ui.chart,0,500);
    assert(ui.chart.first == 216);
    st.trade_ind_macd = true;
    st.trade_ind_vpvr = true;
    mobile_trade::backtest(ui.chart,st);
    assert(starts_with(st.trade_backtest_sum[..],"EMA 9/21:"));
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_TRADE);
    for side in 2 {
        st.rtl = side == 1;
        ui.list_scroll_y = if side == 0 { 0 } else { 9999 };
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        verify_kmob_frame(data[..],false);
        assert(fb.op_cnt > 150 && fb.op_cnt < 4090);
        var share = false;
        for h in fb.hits {
            assert(h.x >= 0 && h.x+h.w <= 320 && h.y >= 0 && h.y+h.h <= 568);
            if h.action == mobile_theme::ACT_TRADE_SHARE { share = true; }
            if h.action == mobile_theme::ACT_TRADE_RUN { assert(side == 1); }
        }
        assert(share);
    }
    var wire: u8[>..] = [];
    var card = kplugin::PluginCardEnvelope { .. };
    assert(trade_analysis::build_share_card(st,12345,wire));
    assert(mobile_trade::decode(wire[..],card) && card.recipe.indicator_count == 4);
    var msg = chat_state::ChatMessage { conv_target: st.active_target, channel_type: st.active_ch_type, msg_id:"trade", .. };
    msg.msg_type.append(message::MSG_CARD);
    msg.raw_content.append(wire[..]);
    st.messages.push(msg);
    st.trade_ind_macd = false;
    assert(mobile_trade::open_chart(ui.chart,st,st.messages.len-1) && st.trade_ind_macd);
    st.messages[st.messages.len-1].is_recalled = true;
    assert(!mobile_trade::open_chart(ui.chart,st,st.messages.len-1));
    assert(!mobile_trade::decode("{\"v\":1,\"pluginId\":\"kense.ktrade\",\"cardType\":\"trade.chart\"}",card));
    assert(!mobile_trade::decode("invalid",card));
    chat_state::set128(st.active_target,"different");
    assert(!mobile_trade::can_share(ui.chart,st,true));
}

fn test_attachment_draft() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    st.demo = false;
    st.async_net_enabled = true;
    var ws = ws_client::WsClient { .. };
    var ui = mobile_theme::MobileUiState { w:320, h:568, scale:2, .. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_CHAT);
    assert(mobile_media::portrait_allowed(true,false,true,false,-1));
    assert(!mobile_media::portrait_allowed(true,false,false,true,2));
    assert(!mobile_media::portrait_allowed(false,true,true,true,2));
    assert(!mobile_media::portrait_allowed(true,true,true,false,2));
    assert(!mobile_media::portrait_allowed(true,true,false,true,0));
    assert(mobile_media::portrait_allowed(true,true,false,true,1));
    assert(mobile_media::portrait_allowed(true,true,false,true,2));
    assert(!mobile_media::portrait_allowed(true,true,false,true,3));
    assert(mobile_media::portrait_reply(11,11,true,true,true));
    assert(!mobile_media::portrait_reply(11,10,true,true,true));
    assert(!mobile_media::portrait_reply(11,11,false,true,true));
    assert(!mobile_media::portrait_reply(11,11,true,false,true));
    assert(!mobile_media::portrait_reply(11,11,true,true,false));
    assert(!mobile_media::portrait_reply(0,0,true,true,true));
    let pick = mobile_media::begin(st,9,false);
    assert(mobile_media::valid(pick,st,9,true));
    assert(!mobile_media::valid(pick,st,8,true) && !mobile_media::valid(pick,st,9,false));
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    for i in 10 {
        chat_state::set128(st.attachment_name,str("资料 ",i,".txt"));
        st.attachment_bytes.append("abc");
        let ok = chat_state::queue_attachment(st);
        assert(ok == (i < 9));
    }
    assert(chat_state::draft_attachment_count(st) == 9);
    ui.kb_height = 274;
    for side in 2 {
        st.rtl = side == 1;
        ui.attachment_ordinal = 8;
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        var n: i32 = 0;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_REMOVE_ATTACHMENT || h.action == mobile_theme::ACT_NEXT_ATTACHMENT ||
               h.action == mobile_theme::ACT_SEND_MSG || h.action == mobile_theme::ACT_TOGGLE_PLUS {
                assert(h.x >= 0 && h.x+h.w <= 320 && h.y >= 0 && h.y+h.h <= 294);
                n += 1;
            }
        }
        assert(n == 4);
    }
    let original = st.active_target;
    chat_state::set128(st.active_target,"other");
    assert(!mobile_media::valid(pick,st,9,true) && chat_state::draft_attachment_count(st) == 0);
    assert(!chat_state::remove_draft_attachment(st,0));
    st.active_target = original;
    assert(chat_state::remove_draft_attachment(st,8));
    assert(mobile_media::selected(8,8) == 0);
    assert(!chat_state::send_composer(st,ws));
    assert(chat_state::draft_attachment_count(st) == 8 && !chat_state::draft_attachment_busy(st));
    ws.connected = true;
    assert(chat_state::send_composer(st,ws) && !chat_state::send_composer(st,ws));
    assert(!chat_state::remove_draft_attachment(st,0));
    assert(chat_state::begin_draft_upload(st) == 0);
    st.draft_upload_seq = 11;
    var r = async_net::AttResp { kind: async_net::RESP_ATT_PROGRESS, seq: 11, progress_pct: 64, .. };
    assert(draft_transfer::receive(st,ws,r) && st.att_upload_pct == 64);
    r.kind = async_net::RESP_ATT_UPLOAD;
    r.seq = 10;
    assert(!draft_transfer::receive(st,ws,r) && st.draft_upload_seq == 11);
    r.seq = 11;
    assert(draft_transfer::receive(st,ws,r) && !chat_state::draft_attachment_busy(st));
    assert(st.draft_attachments[0].failed && chat_state::draft_attachment_bytes(st,0) == "abc");
    assert(!draft_transfer::receive(st,ws,r));
    assert(mobile_media::elapsed(1,0) == 0 && mobile_media::elapsed(50,60500) == 60000);
    assert(!mobile_media::usable(true,true,599) && mobile_media::usable(true,true,600));
    assert(!mobile_media::usable(false,true,2000) && !mobile_media::usable(true,false,2000));
    assert(!mobile_media::can_record(st)); // Tenth file is still in the picker buffer.
    chat_state::clear_attachment(st);
    st.in_composer.clear(); st.in_composer.append("keep aa");
    assert(mobile_media::stage_voice(st,"voice.m4a","clip",true));
    assert(chat_state::begin_draft_upload(st) == 8 && !st.draft_attachments[0].sending);
    assert(st.draft_attachments[8].caption.len == 0 && st.in_composer[..] == "keep aa");
    let uid = st.draft_attachments[8].client_uid;
    chat_state::fail_draft_upload(st);
    assert(st.draft_attachments[8].client_uid[..] == uid[..] && chat_state::draft_attachment_bytes(st,8) == "clip");
    assert(!mobile_media::stage_voice(st,"overflow.m4a","clip",true));
    assert(chat_state::remove_draft_attachment(st,8));
    assert(mobile_media::stage_voice(st,"offline.m4a","saved",false));
    assert(chat_state::begin_draft_upload(st) == -1 && chat_state::draft_attachment_bytes(st,8) == "saved");
}

fn test_chat_removal() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var ws = ws_client::WsClient { .. };
    st.conversations.clear();
    let peer = chat_state::ConversationItem { target_id:"row", channel_type:1, title:"Peer", latest_id:"m1", sort_time:5, .. };
    let group = chat_state::ConversationItem { target_id:"row", channel_type:2, title:"Group", latest_id:"m1", sort_time:5, .. };
    st.conversations.push(peer);
    st.conversations.push(group);
    let item = chat_state::removal_snapshot(st,0);
    assert(chat_state::removal_index(st,item) == 0);
    assert(chat_state::removal_index(st,chat_state::removal_snapshot(st,-1)) == -1);
    assert(!chat_state::removal_allowed(true,true,false,1,3));
    assert(!chat_state::removal_allowed(true,true,true,0,3));
    assert(!chat_state::removal_allowed(true,true,true,2,129));
    assert(!chat_state::removal_expired(10,15009) && chat_state::removal_expired(10,15010));
    assert(!chat_state::removal_expired(10,9));
    st.conversations[0] = group;
    st.conversations[1] = peer;
    assert(chat_state::removal_index(st,item) == 1);
    st.conversations[1].sort_time = 6;
    assert(!chat_state::request_removal(st,ws,item) && st.conversations.len == 2);
    st.conversations[1] = peer;
    st.demo = false;
    assert(!chat_state::request_removal(st,ws,item) && st.conversations.len == 2);
    st.removal = item;
    st.removal.tag.append("remove_chat:2");
    chat_state::handle_query_ack(st,ws,"remove_chat:1",0,"\x08\x01");
    assert(st.removal.target.len > 0 && st.conversations.len == 2);
    chat_state::handle_query_ack(st,ws,"remove_chat:2",12001,"");
    assert(st.removal.target.len == 0 && st.conversations.len == 2);
    st.removal = item;
    st.removal.tag.append("remove_chat:3");
    chat_state::handle_query_ack(st,ws,"remove_chat:3",0,"");
    assert(st.removal.target.len == 0 && st.conversations.len == 2);
    st.removal = item;
    st.removal.tag.append("remove_chat:4");
    st.conversations[1].latest_id.clear();
    st.conversations[1].latest_id.append("m2");
    chat_state::handle_query_ack(st,ws,"remove_chat:4",0,"\x08\x01");
    assert(st.conversations.len == 2 && st.conversations[1].latest_id[..] == "m2");
    st.conversations[1] = peer;
    st.removal = item;
    st.removal.owner.clear();
    chat_state::finish_removal(st,0,true);
    assert(st.conversations.len == 2);
    st.removal = item;
    st.removal.tag.append("remove_chat:5");
    let lost = ws_client::WsEvent { kind:ws_client::EV_DISCONNECTED, .. };
    chat_state::handle_ws_event(st,ws,lost);
    assert(st.removal.target.len == 0 && st.conversations.len == 2);
    chat_state::handle_query_ack(st,ws,"remove_chat:5",0,"\x08\x01");
    assert(st.conversations.len == 2);
    let before = st.messages.len;
    st.drafts.push(chat_state::Draft { target:"row", channel:1, .. });
    let drafts = st.drafts.len;
    st.removal = item;
    st.removal.tag.append("remove_chat:6");
    chat_state::handle_query_ack(st,ws,"remove_chat:6",0,"\x08\x01");
    assert(st.conversations.len == 1 && st.conversations[0].channel_type == 2);
    assert(st.messages.len == before && st.drafts.len == drafts);
    st.demo = true;
    let last = chat_state::removal_snapshot(st,0);
    assert(chat_state::request_removal(st,ws,last) && st.conversations.len == 0);
}

fn test_contacts() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    st.requests.clear();
    st.friends.clear();
    st.blocked_users.clear();
    var ui = mobile_theme::MobileUiState { w:320, h:568, scale:2, .. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_TABS);
    ui.tab = mobile_nav::TAB_CONTACTS;
    st.contacts_tab = chat_state::TAB_REQUESTS;
    var w = async_net::Worker { .. };
    var c = mobile_contacts::Change { .. };
    let uid = "peer";
    assert(!mobile_contacts::available(st,async_net::REQ_FRIEND_APPLY,st.session.user_id[..]));
    assert(mobile_contacts::select(c,st,async_net::REQ_FRIEND_APPLY,uid,"Peer","Hello"));
    mobile_contacts::submit(c,st,w);
    assert(st.requests.len == 1 && st.requests[0].outgoing && st.requests[0].greeting[..] == "Hello");
    assert(chat_state::incoming_count(st) == 0 && !mobile_contacts::available(st,async_net::REQ_FRIEND_APPLY,uid));
    assert(!mobile_contacts::available(st,async_net::REQ_FRIEND_ACCEPT,uid));
    assert(!mobile_contacts::available(st,async_net::REQ_FRIEND_DECLINE,uid));
    st.requests.push(api_client::UserItem { user_id:"other",nickname:"Other",greeting:"Hi",.. });
    assert(chat_state::incoming_count(st) == 1);
    assert(!mobile_contacts::available(st,async_net::REQ_FRIEND_CANCEL,"other"));
    assert(mobile_contacts::available(st,async_net::REQ_FRIEND_DECLINE,"other"));
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    for side in 2 {
        st.rtl = side == 1;
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        var hits: i32 = 0;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_CANCEL_REQ || h.action == mobile_theme::ACT_REJECT_REQ || h.action == mobile_theme::ACT_ACCEPT_REQ {
                assert(h.h >= 48 && h.x >= 0 && h.x+h.w <= 320 && (h.x < 160) == st.rtl);
                assert((h.arg_i == 0) == (h.action == mobile_theme::ACT_CANCEL_REQ));
                hits += 1;
            }
        }
        assert(hits == 3);
    }
    assert(mobile_contacts::select(c,st,async_net::REQ_FRIEND_CANCEL,uid,"Peer"));
    st.requests[0].outgoing = false;
    mobile_contacts::submit(c,st,w);
    assert(st.requests.len == 2 && c.owner.len == 0);
    st.requests[0].outgoing = true;
    assert(mobile_contacts::select(c,st,async_net::REQ_FRIEND_CANCEL,uid,"Peer"));
    mobile_contacts::submit(c,st,w);
    assert(st.requests.len == 1 && st.requests[0].user_id[..] == "other");
    assert(mobile_contacts::select(c,st,async_net::REQ_FRIEND_ACCEPT,"other","Other"));
    mobile_contacts::submit(c,st,w);
    assert(st.requests.len == 0 && st.friends.len == 1);
    assert(mobile_contacts::select(c,st,async_net::REQ_USER_BLOCK,"other","Other"));
    mobile_contacts::submit(c,st,w);
    assert(st.blocked_users.len == 1 && !mobile_contacts::available(st,async_net::REQ_USER_BLOCK,"other"));
    assert(mobile_contacts::select(c,st,async_net::REQ_USER_UNBLOCK,"other","Other"));
    mobile_contacts::submit(c,st,w);
    assert(st.blocked_users.len == 0);
    st.demo = false;
    assert(mobile_contacts::select(c,st,async_net::REQ_FRIEND_REMOVE,"other","Other"));
    mobile_contacts::submit(c,st,w);
    assert(st.friends.len == 1 && st.async_contacts_pending && c.owner.len == 0);
    assert(mobile_contacts::select(c,st,async_net::REQ_FRIEND_REMOVE,"other","Other"));
    c.seq = 5;
    assert(!mobile_contacts::select(c,st,async_net::REQ_USER_BLOCK,"other","Other"));
    var r = async_net::NetResp { kind:async_net::RESP_CONTACT_CHANGE,seq:4,ok:true,done:true,int_a:async_net::REQ_FRIEND_REMOVE,arg1:"other",.. };
    assert(!mobile_contacts::receive(c,st,r));
    r.seq = 5;
    let owner = st.session.user_id;
    st.session.user_id = "another";
    assert(!mobile_contacts::receive(c,st,r));
    st.session.user_id = owner;
    r.arg1 = "wrong";
    assert(!mobile_contacts::receive(c,st,r) && st.friends.len == 1);
    r.arg1 = "other";
    r.ok = false;
    assert(mobile_contacts::receive(c,st,r) && st.friends.len == 1);
    assert(!mobile_contacts::receive(c,st,r));
}

fn test_devices() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    st.demo = false;
    var w = async_net::Worker { .. };
    var ui = mobile_theme::MobileUiState { w:320, h:568, scale:2, .. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_SESSIONS);
    mobile_devices::request(ui.devices,st,w,false);
    assert(ui.devices.failed && ui.devices.seq == 0 && !ui.devices.completed);
    var staged: api_client::SessionItem[>..] = [];
    let here = api_client::SessionItem { session_id:"phone", label:"KChat Android", is_current:true, .. };
    let laptop = api_client::SessionItem { session_id:"laptop", label:"Desktop", .. };
    let tablet = api_client::SessionItem { session_id:"tablet", label:"Tablet", .. };
    staged.push(here);
    staged.push(laptop);
    staged.push(tablet);
    ui.devices.seq = 10;
    var reply = async_net::NetResp { kind:async_net::RESP_SESSION_ITEM, seq:9, done:true, ok:true, .. };
    mobile_devices::receive(ui.devices,st,staged,reply);
    assert(ui.devices.seq == 10 && st.sessions.len == 0 && staged.len == 3);
    reply.seq = 10;
    mobile_devices::receive(ui.devices,st,staged,reply);
    assert(mobile_devices::ready(ui.devices,st) && st.sessions.len == 3 && staged.len == 0);
    assert(!mobile_devices::choose(ui.devices,st,0));
    assert(!mobile_devices::choose(ui.devices,st,-2));
    assert(!mobile_devices::choose(ui.devices,st,3));
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    for side in 2 {
        st.rtl = side == 1;
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        var hits: i32 = 0;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_REVOKE_SESSION {
                assert(h.arg_i != 0 && h.h >= 48 && h.x >= 0 && h.x+h.w <= 320);
                if h.arg_i >= 0 { assert((h.x < 160) == st.rtl); }
                hits += 1;
            }
        }
        assert(hits == 3);
    }
    assert(mobile_devices::choose(ui.devices,st,-1) && ui.devices.others);
    mobile_devices::cancel(ui.devices);
    assert(!ui.devices.others && ui.devices.target.len == 0);
    assert(mobile_devices::choose(ui.devices,st,1));
    st.sessions[1] = tablet;
    st.sessions[2] = laptop;
    assert(ui.devices.target[..] == "laptop");
    ui.devices.seq = 11;
    assert(!mobile_devices::choose(ui.devices,st,1));
    mobile_devices::request(ui.devices,st,w,true);
    assert(ui.devices.seq == 11 && !ui.devices.failed);
    reply.seq = 11;
    reply.flag_a = true;
    staged.append(st.sessions[..]);
    mobile_devices::receive(ui.devices,st,staged,reply);
    assert(ui.devices.unconfirmed && !ui.devices.completed && st.sessions.len == 3);
    assert(mobile_devices::choose(ui.devices,st,2));
    ui.devices.seq = 12;
    reply.seq = 12;
    reply.flag_a = false;
    staged.push(here);
    staged.push(tablet);
    mobile_devices::receive(ui.devices,st,staged,reply);
    assert(ui.devices.unconfirmed && !ui.devices.completed && st.sessions.len == 2);
    assert(mobile_devices::choose(ui.devices,st,-1));
    ui.devices.seq = 13;
    reply.seq = 13;
    reply.flag_a = true;
    staged.push(here);
    mobile_devices::receive(ui.devices,st,staged,reply);
    assert(ui.devices.completed && !ui.devices.failed && !mobile_devices::choose(ui.devices,st,-1));
    let _ = mobile_ui::render_frame(fb,st,ui,data);
    for h in fb.hits { assert(h.action != mobile_theme::ACT_REVOKE_SESSION); }
    staged.push(here);
    staged.push(here);
    assert(mobile_devices::current_index(staged[..]) == -1);
    ui.devices.seq = 14;
    reply.seq = 14;
    st.session.user_id.clear();
    mobile_devices::receive(ui.devices,st,staged,reply);
    assert(staged.len == 2 && ui.devices.seq == 14 && !mobile_devices::ready(ui.devices,st));
}

fn test_speech_limit() {
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.session.user_id.append("me");
    st.has_active_conv = true;
    st.active_ch_type = 2;
    st.active_target.append("team");
    st.group_role = 0;
    st.group_silent = true;
    st.group_members.push(api_client::UserItem { user_id:"peer",is_allow:true,.. });
    assert(chat_state::current_speech_limit(st,1) == chat_state::GROUP_SILENT);
    st.group_members.push(api_client::UserItem { user_id:"me",is_allow:true,.. });
    assert(chat_state::current_speech_limit(st,1) == 0);
    st.group_members[1].is_mute = true;
    st.group_members[1].mute_until = 100;
    assert(chat_state::current_speech_limit(st,99) == chat_state::MEMBER_SILENT);
    assert(chat_state::current_speech_limit(st,100) == 0);
    st.group_members[1].is_allow = false;
    assert(chat_state::current_speech_limit(st,100) == chat_state::GROUP_SILENT);
    st.group_role = 1;
    assert(chat_state::current_speech_limit(st,99) == chat_state::MEMBER_SILENT);
    assert(chat_state::current_speech_limit(st,100) == 0);
    st.group_role = 2;
    assert(chat_state::current_speech_limit(st,99) == 0);
    st.group_role = 0;
    st.group_silent = false;
    st.group_members[1].mute_until = 0;
    st.active_ch_type = 1;
    assert(chat_state::current_speech_limit(st,1) == 0);
    st.active_ch_type = 2;
    st.in_composer.append("keep aa 你好");
    var ws = ws_client::WsClient { .. };
    assert(!chat_state::send_composer(st,ws));
    assert(st.in_composer[..] == "keep aa 你好" && st.messages.len == 0);
    assert(!chat_state::publish_message(st,ws,"team",2,message::MSG_TEXT,"blocked"));
    assert(st.outbox.len == 0 && st.messages.len == 0);
    assert(!chat_state::target_speech_blocked(st,"team",1));
    assert(!chat_state::target_speech_blocked(st,"other",2));
    var ui = mobile_theme::MobileUiState { w:320,h:568,scale:2,kb_height:274,now_ms:110,.. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_CHAT);
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    for side in 2 {
        st.rtl = side == 1;
        for phase in 3 {
            st.group_members[1].is_mute = phase != 2;
            ui.voice_mode = phase == 1;
            let _ = mobile_ui::render_frame(fb,st,ui,data);
            var send = false;
            var edit = false;
            for h in fb.hits {
                assert(h.action != mobile_theme::ACT_VOICE_REC_TOGGLE && h.action != mobile_theme::ACT_SEND_DRAFT_TR);
                if h.action == mobile_theme::ACT_SEND_MSG { send = true; }
                if h.action == mobile_theme::ACT_FOCUS_FIELD && h.arg_i == mobile_theme::MFLD_COMPOSER {
                    assert(h.y >= 0 && h.y+h.h <= 294);
                    edit = true;
                }
            }
            assert(send == (phase == 2) && edit == (phase != 1));
        }
    }
}

fn test_member_changes() {
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.session.user_id.append("me");
    st.active_ch_type = 2;
    st.has_active_conv = true;
    st.active_target.append("team");
    st.group_role = 2;
    st.groups.push(api_client::GroupItem { group_id:"team",my_role:2,member_count:3,.. });
    st.group_members.push(api_client::UserItem { user_id:"me",role:2,.. });
    st.group_members.push(api_client::UserItem { user_id:"first",nickname:"One",display_name:"同名",.. });
    st.group_members.push(api_client::UserItem { user_id:"second",nickname:"Two",display_name:"同名",.. });
    var ui = mobile_theme::MobileUiState { w:320,h:568,scale:2,kb_height:270,member_generation:4,.. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_MEMBERS);
    ui.member_query.append("tW");
    ui.focused_field = mobile_theme::MFLD_MEMBER_SEARCH;
    ui.ime_composing.append("o");
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    for side in 2 {
        st.rtl = side == 1;
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        assert(ui.member_rows.len == 1 && ui.member_rows[0].uid[..] == "second");
        var found = false;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_MEMBER_MENU {
                assert(!found && h.arg_i == 0 && h.y+h.h <= 298 && h.h == 64 && h.w >= 48);
                assert(h.x == (if st.rtl { 0 } else { 264 }));
                found = true;
            }
        }
        assert(found);
    }
    var pick = ui.member_rows[0];
    pick.kind = mobile_members::MUTE;
    assert(mobile_members::ready(pick,st,4,10) && !mobile_members::ready(pick,st,5,10));
    let saved = st.group_members[1];
    st.group_members[1] = st.group_members[2];
    st.group_members[2] = saved;
    assert(mobile_members::resolve(pick,st,4,10) == 1);
    st.group_role = 1;
    assert(!mobile_members::ready(pick,st,4,10));
    st.group_role = 2;
    st.group_members[1].role = 1;
    assert(!mobile_members::ready(pick,st,4,10));
    st.group_members[1].role = 0;
    pick.seq = 8;
    var r = async_net::NetResp { kind:async_net::RESP_MEMBER_CHANGE,seq:7,int_a:mobile_members::MUTE,arg1:"team",arg2:"second",ok:true,.. };
    assert(!mobile_members::receive(pick,st,4,r,10));
    r.seq = 8;
    assert(!mobile_members::receive(pick,st,5,r,10));
    r.int_a = mobile_members::REMOVE;
    assert(!mobile_members::receive(pick,st,4,r,10));
    r.int_a = mobile_members::MUTE;
    r.ok = false;
    assert(mobile_members::receive(pick,st,4,r,10) && pick.seq == 0 && !st.group_members[1].is_mute);
    pick = mobile_members::select(st,1,4,10);
    pick.kind = mobile_members::MUTE;
    pick.seq = 9;
    r.seq = 9;
    r.ok = true;
    assert(mobile_members::receive(pick,st,4,r,10) && !mobile_members::receive(pick,st,4,r,10));
    assert(st.group_members[1].mute_until == 600010 && !st.group_members[2].is_mute);
    pick = mobile_members::select(st,1,4,11);
    pick.kind = mobile_members::UNMUTE;
    assert(mobile_members::ready(pick,st,4,11) && !mobile_members::ready(pick,st,4,600010));
    mobile_members::apply(pick,st,11);
    assert(!st.group_members[1].is_mute);
    pick = mobile_members::select(st,1,4,12);
    pick.kind = mobile_members::PROMOTE;
    mobile_members::apply(pick,st,12);
    assert(st.group_members[1].role == 1 && !mobile_members::ready(pick,st,4,12));
    pick = mobile_members::select(st,1,4,13);
    pick.kind = mobile_members::REMOVE;
    mobile_members::apply(pick,st,13);
    mobile_members::apply(pick,st,13);
    assert(st.groups[0].member_count == 2 && st.group_members.len == 2 && st.group_members[1].user_id[..] == "first");
    pick = mobile_members::select(st,1,4,14);
    pick.kind = mobile_members::TRANSFER;
    mobile_members::apply(pick,st,14);
    assert(st.group_role == 0 && st.groups[0].owner_id[..] == "first" && st.group_members[0].role == 0 && st.group_members[1].role == 2);
    assert(!mobile_members::permitted(mobile_members::TRANSFER,1,0,false,false));
    assert(!mobile_members::permitted(mobile_members::REMOVE,2,0,true,false));
    assert(mobile_members::mute_deadline(9223372036854775807) == 9223372036854775807);
}

fn test_group_management() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    st.demo = false;
    st.async_net_enabled = true;
    st.has_active_conv = true;
    st.active_ch_type = 2;
    chat_state::set128(st.active_target,"team");
    chat_state::set128(st.active_title,"Old");
    st.group_role = 0;
    st.group_silent = false;
    st.group_members.clear();
    st.group_members.push(api_client::UserItem { user_id:st.session.user_id,.. });
    st.groups.clear();
    st.groups.push(api_client::GroupItem { group_id:"team",group_name:"Old",group_portrait:"photo",.. });
    st.conversations.clear();
    st.conversations.push(chat_state::ConversationItem { target_id:"team",channel_type:2,title:"Old",.. });
    st.conversations.push(chat_state::ConversationItem { target_id:"team",channel_type:1,title:"Private",.. });
    var e = mobile_group_edit::Editor { .. };
    assert(!mobile_group_edit::begin(e,st,async_net::REQ_GROUP_TITLE,3));
    assert(!mobile_group_edit::begin(e,st,async_net::REQ_GROUP_MUTE,3));
    st.group_role = 1;
    assert(mobile_group_edit::begin(e,st,async_net::REQ_GROUP_TITLE,3) && e.draft[..] == "Old");
    assert(!mobile_group_edit::can_save(e,st,"  ") && !mobile_group_edit::can_save(e,st,"Old "));
    assert(!mobile_group_edit::can_save(e,st,"a\nb"));
    e.draft.clear();
    for i in 16 { mobile_group_edit::insert(e,"😀"); }
    assert(e.draft.len == 64 && mobile_group_edit::can_save(e,st,e.draft[..]));
    mobile_group_edit::insert(e,"a");
    assert(!mobile_group_edit::can_save(e,st,e.draft[..]));
    e.draft.clear();
    mobile_group_edit::insert(e,"  新群 aa  ");
    e.seq = 8;
    var r = async_net::NetResp { kind:async_net::RESP_GROUP_EDIT,seq:8,ok:true,int_a:async_net::REQ_GROUP_MUTE,arg1:"team",.. };
    assert(!mobile_group_edit::receive(e,st,3,r) && e.seq == 8);
    r.int_a = async_net::REQ_GROUP_TITLE;
    assert(mobile_group_edit::receive(e,st,3,r));
    assert(st.active_title[..] == "新群 aa" && st.conversations[0].title[..] == "新群 aa" && st.groups[0].group_name[..] == "新群 aa");
    assert(st.groups[0].group_portrait[..] == "photo" && st.conversations[1].title[..] == "Private");
    assert(mobile_group_edit::begin(e,st,async_net::REQ_GROUP_MUTE,3) && e.draft[..] == "1");
    assert(mobile_group_edit::can_save(e,st,e.draft[..]) && !mobile_group_edit::can_save(e,st,"2"));
    st.group_role = 0;
    assert(!mobile_group_edit::can_save(e,st,e.draft[..]));
    st.group_role = 2;
    st.group_silent = true;
    assert(!mobile_group_edit::can_save(e,st,e.draft[..]));
    assert(mobile_group_edit::begin(e,st,async_net::REQ_GROUP_MUTE,3) && e.draft[..] == "0");
    e.seq = 9;
    r.int_a = async_net::REQ_GROUP_MUTE;
    r.seq = 9;
    r.ok = false;
    assert(!mobile_group_edit::receive(e,st,3,r) && st.group_silent);
    r.ok = true;
    e.seq = 10;
    assert(!mobile_group_edit::receive(e,st,3,r) && st.group_silent);
    r.seq = 10;
    assert(mobile_group_edit::receive(e,st,3,r) && !st.group_silent);
    st.async_group_sync_target.clear();
    st.async_groups_pending = false;
    assert(chat_state::defer_group_metadata(st,"other","member_name") && st.async_group_sync_target.len == 0);
    assert(chat_state::defer_group_metadata(st,"team","mute") && st.async_group_sync_target[..] == "team" && !st.async_groups_pending);
    assert(chat_state::defer_group_metadata(st,"team","updated") && st.async_groups_pending);
    assert(!chat_state::defer_group_metadata(st,"team","kicked") && !chat_state::defer_group_metadata(st,"team","dissolved"));
    var rows: api_client::GroupItem[>..] = [];
    chat_state::apply_group_directory(st,rows[..]);
    assert(st.has_active_conv && st.conversations.len == 2 && st.active_title[..] == "新群 aa");
    rows.push(api_client::GroupItem { group_id:"team",group_name:"Remote",member_count:3,my_role:1,.. });
    chat_state::apply_group_directory(st,rows[..]);
    assert(st.active_title[..] == "Remote" && st.conversations[0].member_count == 3 && st.group_role == 1 && st.conversations[1].title[..] == "Private");
}

fn test_group_editor() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    st.active_ch_type = 2;
    st.has_active_conv = true;
    chat_state::set128(st.active_target,"team");
    st.group_role = 0;
    st.group_members.clear();
    st.group_members.push(api_client::UserItem { user_id:st.session.user_id, display_name:"old", .. });
    chat_state::set128(st.in_group_name,"another group");
    var e = mobile_group_edit::Editor { .. };
    assert(mobile_group_edit::begin(e,st,async_net::REQ_GROUP_ALIAS,4) && e.draft[..] == "old");
    assert(!mobile_group_edit::can_save(e,st,"old") && mobile_group_edit::can_save(e,st,""));
    assert(!mobile_group_edit::can_save(e,st,"a\nb"));
    e.draft.clear();
    for i in 16 { mobile_group_edit::insert(e,"好"); }
    assert(mobile_group_edit::can_save(e,st,e.draft[..]));
    mobile_group_edit::insert(e,"a");
    assert(!mobile_group_edit::can_save(e,st,e.draft[..]));
    e.draft.clear();
    mobile_group_edit::insert(e,"aa你好");
    e.seq = 17;
    assert(!mobile_group_edit::begin(e,st,async_net::REQ_GROUP_NOTICE,4) && !mobile_group_edit::can_save(e,st,""));
    mobile_group_edit::insert(e,"dropped");
    var r = async_net::NetResp { kind:async_net::RESP_GROUP_EDIT,seq:16,ok:true,int_a:async_net::REQ_GROUP_ALIAS,arg1:"team",.. };
    assert(!mobile_group_edit::receive(e,st,4,r));
    r.seq = 17;
    assert(!mobile_group_edit::receive(e,st,5,r));
    r.int_a = async_net::REQ_GROUP_NOTICE;
    assert(!mobile_group_edit::receive(e,st,4,r));
    r.int_a = async_net::REQ_GROUP_ALIAS;
    chat_state::set128(st.active_target,"other");
    assert(!mobile_group_edit::receive(e,st,4,r));
    chat_state::set128(st.active_target,"team");
    r.ok = false;
    assert(!mobile_group_edit::receive(e,st,4,r) && e.failed && e.seq == 0 && e.draft[..] == "aa你好");
    assert(st.group_members[0].display_name[..] == "old");
    e.seq = 18;
    r.seq = 18;
    r.ok = true;
    assert(mobile_group_edit::receive(e,st,4,r) && st.group_members[0].display_name[..] == "aa你好");
    assert(!mobile_group_edit::receive(e,st,4,r) && st.in_group_name[..] == "another group");
    assert(mobile_group_edit::begin(e,st,async_net::REQ_GROUP_NOTICE,4));
    assert(!mobile_group_edit::can_save(e,st,"notice"));
    st.group_role = 1;
    assert(mobile_group_edit::can_save(e,st,"notice"));
    chat_state::set512(st.group_announce,"external");
    assert(!mobile_group_edit::can_save(e,st,"notice"));
    assert(mobile_group_edit::begin(e,st,async_net::REQ_GROUP_NOTICE,4) && e.draft[..] == "external");
    e.draft.clear();
    for i in 128 { mobile_group_edit::insert(e,"😀"); }
    assert(mobile_group_edit::can_save(e,st,e.draft[..]));
    mobile_group_edit::insert(e,"!");
    assert(!mobile_group_edit::can_save(e,st,e.draft[..]));
    e.draft.clear();
    mobile_group_edit::insert(e,"Hello aa\n你好");
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    var ui = mobile_theme::MobileUiState { w:320,h:568,scale:2,.. };
    ui.group_edit = e;
    ui.kb_height = 285;
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_GROUP_EDIT);
    for side in 2 {
        st.rtl = side == 1;
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        var count: i32 = 0;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_FOCUS_FIELD || h.action == mobile_theme::ACT_CLEAR_GROUP_FIELD ||
               h.action == mobile_theme::ACT_GRP_SAVE_ANNOUNCE {
                assert(h.x >= 0 && h.x+h.w <= 320 && h.y >= 0 && h.y+h.h <= 283);
                count += 1;
            }
        }
        assert(count == 3);
    }
}

fn test_feedback() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    st.demo = false;
    var w = async_net::Worker { .. };
    var ui = mobile_theme::MobileUiState { w:320, h:568, scale:2, .. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_FEEDBACK);
    mobile_feedback::open_form(ui.feedback,st);
    assert(mobile_feedback::current(ui.feedback,st));
    mobile_feedback::insert(ui.feedback,"   ");
    mobile_feedback::submit(ui.feedback,st,w);
    assert(!ui.feedback.failed && ui.feedback.seq == 0);
    ui.feedback.draft.clear();
    for i in 666 { mobile_feedback::insert(ui.feedback,"你"); }
    mobile_feedback::insert(ui.feedback,"好");
    assert(ui.feedback.overflow && ui.feedback.draft.len == 1998);
    mobile_feedback::insert(ui.feedback,"aa");
    assert(!ui.feedback.overflow && ui.feedback.draft.len == 2000);
    mobile_feedback::open_form(ui.feedback,st);
    assert(!mobile_feedback::can_submit(2000,0,true,true,false));
    assert(!mobile_feedback::can_submit(2001,0,true,false,false));
    assert(mobile_feedback::can_submit(2000,0,true,false,false));
    mobile_feedback::submit(ui.feedback,st,w);
    assert(ui.feedback.failed && ui.feedback.draft.len == 2000);
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    ui.kb_height = 285;
    for side in 2 {
        st.rtl = side == 1;
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        var hits: i32 = 0;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_SUBMIT_FEEDBACK || h.action == mobile_theme::ACT_FOCUS_FIELD {
                assert(h.y >= 0 && h.y+h.h <= 283 && h.x >= 0 && h.x+h.w <= 320);
                hits += 1;
            }
        }
        assert(hits == 2);
    }
    ui.feedback.seq = 5;
    ui.feedback.failed = false;
    mobile_feedback::submit(ui.feedback,st,w);
    assert(!ui.feedback.failed && ui.feedback.seq == 5);
    var r = async_net::NetResp { kind: async_net::RESP_FEEDBACK, seq: 4, ok: true, .. };
    r.server_url.append(st.session.server_url[..]);
    r.arg1 = st.session.user_id;
    mobile_feedback::receive(ui.feedback,st,r);
    assert(ui.feedback.seq == 5 && ui.feedback.draft.len == 2000);
    r.seq = 5; r.ok = false;
    mobile_feedback::receive(ui.feedback,st,r);
    assert(ui.feedback.failed && ui.feedback.seq == 0 && ui.feedback.draft.len == 2000);
    ui.feedback.seq = 6; r.seq = 6; r.ok = true;
    mobile_feedback::receive(ui.feedback,st,r);
    assert(ui.feedback.sent && ui.feedback.draft.len == 0 && !ui.feedback.failed);
    mobile_feedback::open_form(ui.feedback,st);
    mobile_feedback::insert(ui.feedback,"private");
    ui.feedback.seq = 7; r.seq = 7;
    st.session.user_id.append("2");
    mobile_feedback::receive(ui.feedback,st,r);
    assert(ui.feedback.seq == 7);
    mobile_feedback::open_form(ui.feedback,st);
    assert(ui.feedback.draft.len == 0 && ui.feedback.seq == 0);
}

fn test_document_actions() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    st.demo = false;
    st.messages.clear();
    var file = chat_state::ChatMessage { conv_target:"bob", channel_type:1, msg_id:"doc1",
        file_name:"资料.txt", file_url:"attachment:test", file_size:4, .. };
    file.msg_type.append(message::MSG_FILE);
    st.messages.push(file);
    var ui = mobile_theme::MobileUiState { w:320, h:568, scale:2, .. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_DOCUMENT);
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    var root: u8[>..] = [];
    assert(os::create_temp_dir("kchat-doc",root));
    defer { let _ = os::remove_dir_all(root[..]); }
    let path = str(root[..],"/doc1");
    assert(!mobile_document::admissible(0,false,true,true));
    assert(mobile_document::admissible(52428800,false,true,true));
    assert(!mobile_document::admissible(52428801,false,true,true));
    assert(!mobile_document::can_use(0,true,0,true) && !mobile_document::can_use(4,true,0,true));
    assert(!mobile_document::can_use(1,true,3,true) && !mobile_document::can_use(2,true,0,false));
    assert(mobile_document::select(ui.document,st,0));
    let _ = mobile_ui::render_frame(fb,st,ui,data);
    var retry = false;
    for h in fb.hits { if h.action == mobile_theme::ACT_DOCUMENT_RETRY { retry = true; } }
    assert(retry);
    ui.document.seq = 5;
    var r = async_net::AttResp { seq:4, mid:"doc1", name:"资料.txt", size:4, ok:true, .. };
    chat_state::set256(r.out_path,path[..]);
    assert(!mobile_document::receive(ui.document,st,r) && ui.document.seq == 5);
    assert(write_file(path[..],"test"));
    r.seq = 5; r.size = 3;
    assert(mobile_document::receive(ui.document,st,r) && ui.document.path.len == 0 && !file_exists(path[..]));
    assert(write_file(path[..],"test"));
    r.seq = 6; r.size = 4; ui.document.seq = 6;
    st.messages.push(file);
    st.messages[0].msg_id.clear(); st.messages[0].msg_id.append("other");
    assert(mobile_document::receive(ui.document,st,r) && ui.document.path[..] == path[..] && ui.document.index == 1);
    for mode in 2 {
        ui.w = if mode == 0 { 320 } else { 640 };
        ui.h = if mode == 0 { 568 } else { 320 };
        st.rtl = mode == 1;
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        var actions: i64 = 0;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_DOCUMENT_USE {
                assert(h.x >= 0 && h.x+h.w <= ui.w && h.h >= 44 && h.y+h.h <= ui.h);
                assert(mobile_document::can_use(h.arg_i,true,0,true));
                actions += 1;
            }
        }
        assert(actions == 3);
    }
    st.messages[1].is_recalled = true;
    assert(!mobile_document::current(ui.document,st));
    mobile_document::close(ui.document);
    assert(!file_exists(path[..]) && !mobile_document::select(ui.document,st,1));
    st.messages[1].is_recalled = false;
    assert(mobile_document::select(ui.document,st,1));
    ui.document.seq = 7; r.seq = 7;
    st.session.active = false;
    assert(write_file(path[..],"test"));
    assert(mobile_document::receive(ui.document,st,r) && !file_exists(path[..]) && ui.document.path.len == 0);
}

fn test_individual_forward() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    st.messages.clear();
    var ui = mobile_theme::MobileUiState { .. };
    var ws = ws_client::WsClient { .. };
    var worker = async_net::Worker { .. };
    var src = chat_state::ChatMessage { conv_target:"bob", channel_type:1, msg_id:"one", text:"first", quoted_id:"original", .. };
    src.msg_type.append(message::MSG_TEXT);
    st.messages.push(src);
    var media = chat_state::ChatMessage { conv_target:"bob", channel_type:1, msg_id:"two", file_name:"note.txt", file_size:12, .. };
    media.msg_type.append(message::MSG_FILE);
    st.messages.push(media);
    var last = chat_state::ChatMessage { conv_target:"bob", channel_type:1, msg_id:"three", text:"last", .. };
    last.msg_type.append(message::MSG_TEXT);
    st.messages.push(last);
    assert(!ordered_forward::begin(ui.forward_batch,st,"grp_core",2,true,src));
    chat_state::toggle_select_msg(st,"three");
    chat_state::toggle_select_msg(st,"two");
    chat_state::toggle_select_msg(st,"one");
    st.messages[1].is_recalled = true;
    assert(!ordered_forward::begin(ui.forward_batch,st,"grp_core",2,true,src));
    assert(ui.forward_batch.items.len == 0 && st.messages.len == 3);
    st.messages[1].is_recalled = false;
    assert(ordered_forward::begin(ui.forward_batch,st,"grp_core",2,true,src));
    assert(!ordered_forward::begin(ui.forward_batch,st,"bob",1,false,src));
    chat_state::exit_multi_select(st);
    for i in 3 { ordered_forward::pump(ui.forward_batch,st,ws,worker); }
    assert(ui.forward_batch.items.len == 0 && st.messages.len == 6);
    assert(st.messages[3].text[..] == "first" && st.messages[3].quoted_id.len == 0);
    assert(st.messages[4].file_name[..] == "note.txt" && st.messages[5].text[..] == "last");
    for i in 3..6 { assert(st.messages[i].conv_target[..] == "grp_core" && st.messages[i].forwarded); }
    st.demo = false;
    chat_state::toggle_select_msg(st,"three");
    chat_state::toggle_select_msg(st,"one");
    assert(ordered_forward::begin(ui.forward_batch,st,"grp_core",2,true,src));
    for attempt in 5 { ordered_forward::pump(ui.forward_batch,st,ws,worker); }
    assert(ui.forward_batch.cursor == 0 && st.messages.len == 7 && st.outbox.len == 1);
    st.messages[6].msg_id.append("confirmed");
    ordered_forward::pump(ui.forward_batch,st,ws,worker);
    assert(ui.forward_batch.cursor == 1);
    st.messages[2].is_recalled = true;
    ordered_forward::pump(ui.forward_batch,st,ws,worker);
    assert(ui.forward_batch.items.len == 0 && st.messages.len == 7);
    assert(ordered_forward::begin(ui.forward_batch,st,"grp_core",2,false,media));
    ui.forward_batch.upload = 7;
    var result = async_net::AttResp { seq:8, target:"grp_core", channel:2, mid:"two", .. };
    ordered_forward::upload_result(ui.forward_batch,st,ws,result);
    assert(ui.forward_batch.upload == 7);
    result.seq = 7;
    ordered_forward::upload_result(ui.forward_batch,st,ws,result);
    assert(ui.forward_batch.items.len == 0 && st.messages.len == 7);
    assert(ordered_forward::begin(ui.forward_batch,st,"grp_core",2,false,src));
    st.session.active = false;
    ordered_forward::pump(ui.forward_batch,st,ws,worker);
    assert(ui.forward_batch.items.len == 0 && st.messages.len == 7);
    assert(ordered_forward::valid_count(50) && !ordered_forward::valid_count(51));
    assert(ordered_forward::expired(120010,10) && !ordered_forward::expired(120009,10));
}

fn test_mobile_visibility() {
    var st = chat_state::KChatState { demo:true, has_active_conv:true, active_target:"peer", active_ch_type:1, read_pending:true, .. };
    st.session.active = true;
    st.conversations.push(chat_state::ConversationItem { target_id:"peer", channel_type:1, unread_count:3, .. });
    var ws = ws_client::WsClient { .. };
    for sc in [mobile_nav::SCREEN_TABS,mobile_nav::SCREEN_CHAT_INFO,mobile_nav::SCREEN_IMAGE_VIEWER,mobile_nav::SCREEN_SEARCH] {
        mobile_session::update_visibility(st,sc,false,false,0,false);
        assert(!chat_state::resume_reads(st,ws) && chat_state::pending_count(st) == 3);
    }
    for phase in 4 {
        mobile_session::update_visibility(st,mobile_nav::SCREEN_CHAT,phase == 0,phase == 1,if phase == 2 { 100 } else { 0 },phase == 3);
        assert(!chat_state::resume_reads(st,ws) && chat_state::pending_count(st) == 3);
    }
    assert(mobile_session::notify_outside_chat(false,true,false,true));
    assert(!mobile_session::notify_outside_chat(true,true,false,true));
    assert(!mobile_session::notify_outside_chat(false,false,true,true));
    assert(!mobile_session::notify_outside_chat(false,false,false,false));
    assert(mobile_nav::anchored_scroll(0,100,300) == 0);
    assert(mobile_nav::anchored_scroll(2147483640,100,2147483647) == 2147483647);
    assert(mobile_nav::anchored_scroll(205,35,600) == 240);
    var ui = mobile_theme::MobileUiState { w:393, h:852, scale:3, chat_scroll_y:260, .. };
    var fb = mobile_kmob::FrameBuilder { .. };
    var frame: u8[>..] = [];
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_CHAT);
    for i in 48 {
        var row = chat_state::ChatMessage { conv_target:"peer", channel_type:1, text:"anchor", .. };
        row.msg_id.append(str("row-",i));
        row.msg_type.append(message::MSG_TEXT);
        st.messages.push(row);
    }
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    var anchor: i32 = -1;
    var anchor_y: i32 = -1;
    for h in fb.hits {
        if h.long_action == mobile_theme::ACT_MSG_ACTION_MENU && h.y > 200 && h.y < 500 { anchor = h.arg_i; anchor_y = h.y; }
    }
    assert(anchor >= 0 && anchor_y > 0);
    for i in 55 {
        var row = chat_state::ChatMessage { conv_target:"peer", channel_type:1, text:"batch", .. };
        row.msg_id.append(str("new-",i));
        row.msg_type.append(message::MSG_TEXT);
        st.messages.push(row);
    }
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    var found = false;
    var chip = false;
    for h in fb.hits {
        if h.long_action == mobile_theme::ACT_MSG_ACTION_MENU && h.arg_i == anchor { assert(h.y == anchor_y); found = true; }
        if h.action == mobile_theme::ACT_SEARCH_LATEST { chip = true; }
    }
    assert(found && chip && ui.chat_scroll_y > 260);
    let kept = ui.chat_scroll_y;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    assert(ui.chat_scroll_y == kept);
    mobile_ui_chat::remember_position(st,ui);
    assert(st.scroll_offsets.len == 1 && st.scroll_offsets[0].anchor_id.len > 0);
    chat_state::select_conversation(st,ws,"peer",2);
    mobile_ui_chat::enter_conversation(st,ui);
    assert(ui.chat_scroll_y == 0 && !ui.restoring_row);
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    for i in 60 {
        var row = chat_state::ChatMessage { conv_target:"peer", channel_type:1, text:"away", .. };
        row.msg_id.append(str("away-",i));
        row.msg_type.append(message::MSG_TEXT);
        st.messages.push(row);
    }
    chat_state::select_conversation(st,ws,"peer",1);
    mobile_ui_chat::enter_conversation(st,ui);
    assert(st.reading_older && ui.restoring_row && ui.chat_scroll_y == kept);
    mobile_session::update_visibility(st,mobile_nav::SCREEN_CHAT,false,false,ui.chat_scroll_y,false);
    assert(!chat_state::resume_reads(st,ws) && st.conversations[0].unread_count == 3);
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    assert(!ui.restoring_row && ui.chat_scroll_y > kept);
    found = false;
    for h in fb.hits {
        if h.long_action == mobile_theme::ACT_MSG_ACTION_MENU && h.arg_i == anchor { assert(h.y == anchor_y); found = true; }
    }
    assert(found);
    chat_state::select_conversation(st,ws,"peer",1,true);
    mobile_ui_chat::enter_conversation(st,ui);
    assert(!ui.restoring_row && ui.chat_scroll_y == 0);
    mobile_ui_chat::remember_position(st,ui);
    assert(st.scroll_offsets.len == 1);
    chat_state::select_conversation(st,ws,"peer",1);
    st.mention_seek.kind = 1;
    mobile_ui_chat::enter_conversation(st,ui);
    assert(!ui.restoring_row && ui.chat_scroll_y == 0);
    chat_state::stop_mention_seek(st,false);
    st.scroll_offsets[0].anchor_id.clear();
    st.scroll_offsets[0].anchor_id.append("deleted-row");
    chat_state::select_conversation(st,ws,"peer",1);
    mobile_ui_chat::enter_conversation(st,ui);
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    assert(!ui.restoring_row && ui.chat_scroll_y == kept);
    assert(mobile_nav::restored_offset(2147483647,100,1,500,300) == 300);
    assert(mobile_nav::restored_offset(0,10,-30,500,300) == 0);
    ui.chat_scroll_y = 0;
    mobile_ui_chat::remember_position(st,ui);
    assert(st.scroll_offsets.len == 0);
    mobile_session::update_visibility(st,mobile_nav::SCREEN_CHAT,false,false,0,false);
    assert(chat_state::resume_reads(st,ws) && !chat_state::resume_reads(st,ws));
    assert(st.conversations[0].unread_count == 0);
    st.demo = false;
    for screen in [mobile_nav::SCREEN_CHAT,mobile_nav::SCREEN_TABS] {
        mobile_nav::nav_reset(ui.nav,screen);
        ui.redial_busy = false;
        let _ = mobile_ui::render_frame(fb,st,ui,frame);
        var retry = false;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_RECONNECT { retry = true; }
            assert(h.action != mobile_theme::ACT_OPEN_SERVER_CFG);
        }
        assert(retry);
        ui.redial_busy = true;
        let _ = mobile_ui::render_frame(fb,st,ui,frame);
        for h in fb.hits { assert(h.action != mobile_theme::ACT_RECONNECT); }
    }
    st.friends.push(api_client::UserItem { user_id:"friend", nickname:"Friend", .. });
    st.groups.push(api_client::GroupItem { group_id:"group", group_name:"Group", .. });
    chat_state::prepare_recipients(st);
    assert(st.recipients.len == 3 && st.recipients[0].target_id[..] == "peer");
    st.conversations[0].target_id.clear();
    st.conversations[0].target_id.append("replacement");
    assert(st.recipients[0].target_id[..] == "peer");
    assert(!mobile_session::recipient_available(st,"peer",1));
    assert(mobile_session::recipient_available(st,"friend",1));
    assert(!mobile_session::recipient_available(st,"friend",2));
    assert(mobile_session::recipient_available(st,"group",2));
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_FORWARD_PICK);
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    var recipients: i32 = 0;
    for h in fb.hits { if h.action == mobile_theme::ACT_FWD_PICK_TARGET { recipients += 1; } }
    assert(recipients == 3);
    assert(mobile_session::may_redial(true,false,false,false,false));
    assert(!mobile_session::may_redial(true,false,false,true,false));
    assert(!mobile_session::may_redial(true,false,false,false,true));
    assert(!mobile_session::may_redial(true,false,true,false,false));
}

fn test_gateway_migration_ports() {
    assert(chat_state::is_legacy_http_gateway("http://212.74.39.37"));
    assert(chat_state::is_legacy_http_gateway("http://212.74.39.37/"));
    assert(chat_state::is_legacy_http_gateway("http://212.74.39.37:80"));
    assert(chat_state::is_legacy_http_gateway("http://212.74.39.37:80/"));
    assert(chat_state::is_legacy_http_gateway("http://212.74.39.37:9000"));
    assert(chat_state::is_legacy_http_gateway(" http://212.74.39.37:9000// "));
    assert(!chat_state::is_legacy_http_gateway("http://212.74.39.37:8080"));
    assert(!chat_state::is_legacy_http_gateway("http://212.74.39.37:9000/custom"));
    assert(!chat_state::is_legacy_http_gateway("http://212.74.39.37.evil.com:9000"));
    assert(!chat_state::is_legacy_http_gateway("https://212.74.39.37:9000"));

    var st = chat_state::KChatState { .. };
    chat_state::apply_saved_gateway(st, "http://212.74.39.37:9000");
    assert(st.in_server[..] == chat_state::DEFAULT_SERVER_URL);
    chat_state::apply_saved_gateway(st, "http://212.74.39.37:80");
    assert(st.in_server[..] == chat_state::DEFAULT_SERVER_URL);
    chat_state::apply_saved_gateway(st, "http://212.74.39.37:8080");
    assert(st.in_server[..] == "http://212.74.39.37:8080");
    chat_state::apply_saved_gateway(st, "http://212.74.39.37:9000/custom");
    assert(st.in_server[..] == "http://212.74.39.37:9000/custom");

    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-gw-port-", dir));
    defer { let _ = os::remove_dir_all(dir[..]); }
    let expected_ws = if http_bridge::has_mobile_http() { "ws://212.74.39.37" } else { "wss://212.74.39.37" };

    for round in 3 {
        var prefs = preferences::Desktop { device_id: "port-test", .. };
        var saved = preferences::SavedSession { user_id:"u1", app_key:"kchat", authorization:"auth-keep",
            kchat_token:"token-keep", .. };
        if round == 0 {
            chat_state::set256(prefs.server_url, "http://212.74.39.37:9000/");
            chat_state::set512(saved.server_url, "http://212.74.39.37:9000");
            chat_state::set256(saved.ws_host, "http://212.74.39.37:9000");
        } else if round == 1 {
            chat_state::set256(prefs.server_url, "http://212.74.39.37:80");
            chat_state::set512(saved.server_url, "http://212.74.39.37:80");
            chat_state::set256(saved.ws_host, "212.74.39.37:9000");
        } else {
            chat_state::set256(prefs.server_url, "http://212.74.39.37:8080");
            chat_state::set512(saved.server_url, "http://212.74.39.37:8080");
            chat_state::set256(saved.ws_host, "212.74.39.37:9000");
        }
        assert(preferences::save(dir[..], prefs) && preferences::save_session(dir[..], saved));
        assert(chat_state::migrate_gateway(dir[..], prefs, saved, true));
        var disk_prefs = preferences::Desktop { .. };
        var disk_saved = preferences::SavedSession { .. };
        assert(preferences::load(dir[..], disk_prefs) && preferences::load_session(dir[..], disk_saved));
        if round < 2 {
            assert(prefs.server_url[..] == chat_state::DEFAULT_SERVER_URL);
            assert(saved.server_url[..] == chat_state::DEFAULT_SERVER_URL);
            assert(saved.ws_host[..] == expected_ws && disk_saved.ws_host[..] == expected_ws);
            assert(saved.authorization[..] == "auth-keep" && saved.kchat_token[..] == "token-keep");
            assert(disk_prefs.server_url[..] == chat_state::DEFAULT_SERVER_URL);
        } else {
            assert(saved.server_url[..] == "http://212.74.39.37:8080");
            assert(prefs.server_url[..] == "http://212.74.39.37:8080");
            assert(saved.ws_host[..] == "212.74.39.37:9000");
            assert(disk_prefs.server_url[..] == "http://212.74.39.37:8080");
        }
    }
}

thread_fn serve_503_once(listener: i64) {
    let peer = net::accept(listener, 3000);
    if peer <= 0 { return; }
    defer net::close(peer);
    let _ = net::set_timeout(peer, 2000, 2000);
    var req: u8[>..] = [];
    while find(req[..], "\r\n\r\n") < 0 {
        if net::read(peer, req, 2048) <= 0 { return; }
    }
    let _ = net::write_all(peer, "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\n\r\n");
}

fn test_ws_dial_error_surface() {
    // 1. Upgrade rejection (HTTP 503 instead of 101) keeps its concrete reason in WsClient.
    let l503 = net::listen_tcp("127.0.0.1", 0);
    assert(l503 > 0);
    defer net::close(l503);
    let srv503 = thread_spawn(serve_503_once, l503);
    let addr503 = str("ws://127.0.0.1:", net::local_port(l503));
    var ws503 = ws_client::WsClient { nonblocking_tx: true, .. };
    assert(ws_client::begin_reconnect(ws503, addr503[..], "kchat", "tok", "dev"));
    var outcome: i32 = 0;
    for i in 1500 {
        outcome = ws_client::poll_reconnect(ws503, true);
        if ws503.dial_thread < 0 { break; }
        sleep_ms(2);
    }
    thread_wait(srv503);
    assert(outcome == -1 && ws503.dial_thread < 0);
    assert(find(ws503.last_dial_err[..], "WS upgrade rejected (no 101)") >= 0);
    ws_client::disconnect(ws503);

    // 2. Reserve then close a loopback port so TCP connect fails fast and deterministically.
    let l = net::listen_tcp("127.0.0.1", 0);
    assert(l > 0);
    let closed_port = net::local_port(l);
    net::close(l);
    let target = str("ws://127.0.0.1:", closed_port);

    var cerr: u8[>..] = [];
    var ws_block = ws_client::WsClient { .. };
    assert(!ws_client::connect(ws_block, target[..], "kchat", "tok", "dev", cerr));
    assert(find(cerr[..], "TCP connect failed") >= 0);
    assert(find(ws_block.last_dial_err[..], "TCP connect failed") >= 0);

    // 3. tick_reconnect surfaces the asynchronous failure into ws_status_text and ws_last_error.
    var st = chat_state::KChatState { zh: false, .. };
    st.session.active = true;
    chat_state::set128(st.session.user_id, "alice");
    chat_state::set128(st.session.app_key, "kchat");
    chat_state::set512(st.session.kchat_token, "tok");
    chat_state::set256(st.session.ws_host, target[..]);
    st.reconnect_next_ms = 1;
    var ws = ws_client::WsClient { nonblocking_tx: true, .. };
    var saw_dialing = false;
    var drained_failed = false;
    for i in 600 {
        let before = ws.dial_thread;
        chat_state::tick_reconnect(st, ws);
        if ws.dial_thread >= 0 { saw_dialing = true; }
        if before >= 0 && ws.dial_thread < 0 {
            drained_failed = st.ws_last_error.len > 0;
            break;
        }
        sleep_ms(5);
    }
    assert(saw_dialing && drained_failed);
    assert(find(st.ws_last_error[..], "TCP connect failed") >= 0);
    assert(find(st.ws_status_text[..], "TCP connect failed") >= 0);

    // 4. Mobile Inbox banner and Chat header subtitle both display the failure reason and stay tappable.
    var ui = mobile_theme::MobileUiState { w: 411, h: 914, scale: 3, safe_top: 40, safe_bottom: 24, .. };
    var fb = mobile_kmob::FrameBuilder { .. };
    var frame: u8[>..] = [];
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_TABS);
    ui.tab = mobile_nav::TAB_CHATS;
    ui.redial_busy = false;
    let _ = mobile_ui::render_frame(fb, st, ui, frame);
    assert(find(fb.txt_pool[..], st.ws_last_error[..]) >= 0);
    var found_reconnect = false;
    for hz in fb.hits { if hz.action == mobile_theme::ACT_RECONNECT { found_reconnect = true; } }
    assert(found_reconnect);

    st.has_active_conv = true;
    st.active_ch_type = 1;
    chat_state::set128(st.active_target, "peer");
    chat_state::set128(st.active_title, "Peer");
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_CHAT);
    let _ = mobile_ui::render_frame(fb, st, ui, frame);
    assert(find(fb.txt_pool[..], st.ws_last_error[..]) >= 0);
    found_reconnect = false;
    for hz in fb.hits { if hz.action == mobile_theme::ACT_RECONNECT { found_reconnect = true; } }
    assert(found_reconnect);

    // 5. Post-connect drops (e.g. connect_ack auth rejection) also record and render their reason.
    st.ws_connected = true;
    st.connected_since_ms = ws_client::mono_ms();
    ws.connected = true;
    let ack_err = ws_client::WsEvent { kind: ws_client::EV_DISCONNECTED, reason: "connect_ack error 11005", .. };
    chat_state::handle_ws_event(st, ws, ack_err);
    assert(!st.ws_connected && st.ws_last_error[..] == "connect_ack error 11005");
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_TABS);
    let _ = mobile_ui::render_frame(fb, st, ui, frame);
    assert(find(fb.txt_pool[..], "connect_ack error 11005") >= 0);

    // A successful connect clears the stale error.
    st.ws_connected = false;
    ws.connected = true;
    let online = ws_client::WsEvent { kind: ws_client::EV_CONNECTED, session: "s-1", .. };
    chat_state::handle_ws_event(st, ws, online);
    assert(st.ws_connected && st.ws_last_error.len == 0);
    ws.connected = false;
}

fn test_mobile_reconnect() {
    var st = chat_state::KChatState { .. };
    var ws = ws_client::WsClient { nonblocking_tx: true, .. };
    let lost = ws_client::WsEvent { kind: ws_client::EV_DISCONNECTED, reason: "offline", .. };
    let delays: i64[7] = [1000, 2000, 4000, 8000, 15000, 30000, 30000];
    for i in 7 {
        st.ws_connected = true;
        st.ws_rtt_ms = 200;
        let now = ws_client::mono_ms();
        st.connected_since_ms = now;
        chat_state::handle_ws_event(st, ws, lost);
        assert(!st.ws_connected && st.ws_rtt_ms == 0);
        assert(st.reconnect_next_ms >= now + delays[i]);
        assert(st.reconnect_next_ms <= ws_client::mono_ms() + delays[i]);
    }
    assert(st.reconnect_attempts == 5);
    assert(!chat_state::stable_connection(30000, 1));
    assert(chat_state::stable_connection(30001, 1));
    st.ws_connected = true;
    let now = ws_client::mono_ms();
    if now > 30000 {
        st.connected_since_ms = now - 30000;
        chat_state::handle_ws_event(st, ws, lost);
        assert(st.reconnect_attempts == 1 && st.reconnect_next_ms <= ws_client::mono_ms() + 1000);
    }
    st.session.active = true;
    st.has_active_conv = true;
    st.active_target.append("peer");
    ws.connected = true;
    ws.tx_next.append("pending message");
    chat_state::send_typing(st, ws);
    assert(st.last_typing_sent == 0 && ws.pending_qry.len == 0);
}

fn test_android_text_input() {
    assert(mobile_input::finish_pending(6,true,true));
    assert(!mobile_input::finish_pending(1,true,true));
    assert(!mobile_input::finish_pending(6,false,true));
    assert(!mobile_input::finish_pending(6,true,false));
    assert(mobile_input::keyboard_inset(0,852) == 0);
    assert(mobile_input::keyboard_inset(650,852) == 650);
    assert(mobile_input::keyboard_inset(650,393) == 393);
    // JNI encodes U+1F600 as a pair of three-byte surrogate sequences.
    let jni: u8[8] = [65, 0xed, 0xa0, 0xbd, 0xed, 0xb8, 0x80, 66];
    var decoded: u8[>..] = [];
    mobile_input::decode_ime(jni[..], decoded);
    assert(decoded[..] == "A😀B");
    mobile_input::decode_ime("中文😀سلام", decoded);
    assert(decoded[..] == "中文😀سلام");
    mobile_input::decode_ime(jni[..4], decoded);
    assert(decoded[..] == "A�");
    mobile_input::decode_ime(jni[4..], decoded);
    assert(decoded[..] == "�B");
    assert(mobile_input::printable_scalar(0x4e2d) && mobile_input::printable_scalar(0x1f600));
    assert(!mobile_input::printable_scalar(0xd800) && !mobile_input::printable_scalar(0x110000));
    assert(mobile_input::combine_surrogates(55296, 56320) == 65536);
    assert(mobile_input::combine_surrogates(56319, 57343) == 1114111);

    var ui = mobile_theme::MobileUiState { .. };
    var w: i32 = 0;
    var h: i32 = 0;
    mobile_ui_chat::measure_message(ui, 0, "short", 15, 200, w, h);
    let initial_h = h;
    mobile_ui_chat::measure_message(ui, 0, "short", 15, 200, w, h);
    assert(h == initial_h);
    mobile_ui_chat::measure_message(ui, 0, "a longer edited message", 15, 48, w, h);
    assert(h > initial_h);
    mobile_ui_chat::measure_message(ui, 0, "a longer edited message", 15, 320, w, h);
    assert(h == initial_h);
    mobile_ui_chat::measure_message(ui, 64, "first\nsecond", 15, 320, w, h);
    assert(h > initial_h && ui.chat_measures.len == 64);
    mobile_ui_chat::measure_message(ui, 0, "short", 20, 320, w, h);
    assert(h > initial_h);
}

fn test_chat_layout_and_gestures() {
    assert(mobile_nav::chat_up_allowed(mobile_nav::SCREEN_CHAT,2,false,false));
    assert(!mobile_nav::chat_up_allowed(mobile_nav::SCREEN_CHAT,1,false,false));
    assert(!mobile_nav::chat_up_allowed(mobile_nav::SCREEN_CHAT,2,true,false));
    assert(!mobile_nav::chat_up_allowed(mobile_nav::SCREEN_CHAT,2,false,true));
    assert(!mobile_nav::chat_up_allowed(mobile_nav::SCREEN_SEARCH,2,false,false));
    let l1 = mobile_nav::compute_chat_layout(852, 44, mobile_nav::keyboard_top(852, 24, 0), 58);
    assert(l1.header_y == 44);
    assert(l1.list_y == 96);
    assert(l1.composer_y + l1.composer_h <= 852);
    let l2 = mobile_nav::compute_chat_layout(852, 44, mobile_nav::keyboard_top(852, 24, 310), 90);
    assert(l2.composer_y < l1.composer_y);
    assert(mobile_nav::classify_touch_end(2, -3, 120, false) == mobile_nav::GESTURE_TAP);
    assert(mobile_nav::classify_touch_end(1, 2, 500, false) == mobile_nav::GESTURE_LONG_PRESS);
    assert(mobile_nav::classify_touch_end(0, 40, 200, true) == mobile_nav::GESTURE_SCROLL);

    // Composer input grows with measured wrapped lines and remains bounded.
    assert(mobile_nav::clamp_composer_input_height(0) == mobile_nav::COMPOSER_INPUT_MIN_PT);
    assert(mobile_nav::clamp_composer_input_height(23) == 38);
    assert(mobile_nav::clamp_composer_input_height(46) == 54);
    assert(mobile_nav::clamp_composer_input_height(2048) == mobile_nav::COMPOSER_INPUT_MAX_PT);

    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var ui = mobile_theme::MobileUiState { w: 393, h: 852, scale: 3, safe_top: 44, safe_bottom: 24, .. };
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_CHAT);
    ui.focused_field = mobile_theme::MFLD_COMPOSER;
    st.in_composer.append("first line that wraps\nsecond line");
    var fb = mobile_kmob::FrameBuilder { .. };
    var frame: u8[>..] = [];
    let _ = mobile_ui::render_frame(fb, st, ui, frame);
    var header = mobile_kmob::HitZone { .. };
    assert(mobile_kmob::hit_test(fb,1,65,header) && header.action == mobile_theme::ACT_CHAT_UP && header.w == 48);
    var saw_editor = false;
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_FOCUS_FIELD && hz.arg_i == mobile_theme::MFLD_COMPOSER {
            saw_editor = true;
            assert(hz.h > mobile_nav::COMPOSER_INPUT_MIN_PT);
        }
    }
    assert(saw_editor);
    // Android's renderer treats TEXT_ELLIPSIS as setMaxLines(1), regardless of height.
    var found_multiline = false;
    for i in fb.op_cnt {
        let pos = (i as i64) * 40;
        if read_u32_le(fb.ops_raw[..], pos) != 2 { continue; }
        let off = read_u16_le(fb.ops_raw[..], pos + 36);
        let n = read_u16_le(fb.ops_raw[..], pos + 38);
        if !starts_with(fb.txt_pool[off..off+n], "first line") { continue; }
        let flags = read_u16_le(fb.ops_raw[..], pos + 32);
        assert((flags & mobile_kmob::TEXT_MULTILINE) != 0);
        assert((flags & mobile_kmob::TEXT_ELLIPSIS) == 0);
        found_multiline = true;
    }
    assert(found_multiline);
    st.rtl = true;
    let _ = mobile_ui::render_frame(fb, st, ui, frame);
    assert(mobile_kmob::hit_test(fb,392,65,header) && header.action == mobile_theme::ACT_CHAT_UP);
    st.rtl = false;
    ui.multi_select_mode = true;
    let _ = mobile_ui::render_frame(fb, st, ui, frame);
    assert(mobile_kmob::hit_test(fb,24,65,header) && header.action == mobile_theme::ACT_MULTI_EXIT);
    ui.multi_select_mode = false;
    let compact = mobile_nav::compute_chat_layout(320, 24, mobile_nav::keyboard_top(320, 16, 205), 90);
    assert(compact.list_h == 0 && compact.composer_y + compact.composer_h == 115);
    st.in_composer.clear();
    for j in 150 { st.in_composer.append("中文\n"); }
    ui.kb_height = 310;
    ui.ime_composing.append("拼音");
    ui.mention_bar_open = true;
    st.active_ch_type = 2;
    chat_state::set128(st.active_target, "grp_core");
    st.has_reply = true;
    st.draft_tr_open = true;
    let sample = st.messages[2];
    for j in 16 { st.messages.push(sample); }
    let _ = mobile_ui::render_frame(fb, st, ui, frame);
    var list_bottom: i32 = 0;
    var bubbles: i32 = 0;
    var editor_h: i32 = 0;
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_DISMISS_KB && hz.long_action == 0 { list_bottom = hz.y + hz.h; }
        if hz.long_action == mobile_theme::ACT_MSG_ACTION_MENU {
            assert(hz.y >= 128 && hz.y + hz.h <= list_bottom);
            bubbles += 1;
        }
        if hz.action == mobile_theme::ACT_FOCUS_FIELD && hz.arg_i == mobile_theme::MFLD_COMPOSER {
            editor_h = hz.h;
            assert(hz.y >= list_bottom && hz.y + hz.h <= ui.h - ui.kb_height);
        }
    }
    assert(editor_h == 82 && bubbles > 0);
    for j in 90 { st.messages.push(sample); }
    ui.chat_scroll_y = 12000;
    let _ = mobile_ui::render_frame(fb, st, ui, frame);
    var reached_first = false;
    for hz in fb.hits {
        if hz.long_action == mobile_theme::ACT_MSG_ACTION_MENU && hz.arg_i == 2 { reached_first = true; }
    }
    assert(reached_first);
    st.in_composer.clear();
    ui.ime_composing.clear();
    let _ = mobile_ui::render_frame(fb, st, ui, frame);
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_FOCUS_FIELD { assert(hz.h == 38); }
    }
}

fn test_lru() {
    var lru = mobile_nav::ImgLru { .. };
    var ev: i32 = 0;
    for i in 120 {
        let k = str("m-", i);
        let id = mobile_nav::lru_insert(lru, k[..], true, ev);
        assert(id == (i as! i32) + 1 && ev == 0);
    }
    let id_ev = mobile_nav::lru_insert(lru, "m-overflow", true, ev);
    assert(ev == 1 && id_ev == 1);

    // Mobile HTTPS bridge packed header formatting
    var packed: u8[>..] = [];
    http_bridge::pack_mobile_headers("Authorization: Bearer tok1\r\n", packed);
    assert(packed[..] == "Bearer tok1");
    http_bridge::pack_mobile_headers("Authorization: Bearer tok1\r\nx-kchat-app: kchat\r\nx-kchat-token: kt2\r\n", packed);
    assert(packed.len > 0 && packed[0] == 0x1e);
    assert(find(packed[..], "Authorization: Bearer tok1") >= 0);
    assert(find(packed[..], "x-kchat-app: kchat") >= 0);
    assert(find(packed[..], "x-kchat-token: kt2") >= 0);
}

fn deliver_inbox_event(st: chat_state::KChatState&, ws: ws_client::WsClient&, data: const u8[:]) {
    ws.replies.clear();
    ws.replies.append(data);
    let event = ws_client::WsEvent { kind:ws_client::EV_CONV_SYNC, data_end:data.len, .. };
    chat_state::handle_ws_event(st,ws,event);
}

fn test_inbox_sync() {
    var st = chat_state::KChatState { .. };
    var ws = ws_client::WsClient { .. };
    st.conversations.push(chat_state::ConversationItem { target_id:"same",channel_type:1,sort_time:2,.. });
    st.conversations.push(chat_state::ConversationItem { target_id:"same",channel_type:2,sort_time:1,.. });
    deliver_inbox_event(st,ws,"{\"kind\":\"top_convers\",\"channel_type\":2,\"target_id\":\"same\",\"flag\":1}");
    assert(st.conversations[0].channel_type == 2 && st.conversations[0].is_top && !st.conversations[1].is_top);
    deliver_inbox_event(st,ws,"{\"kind\":\"undisturb\",\"channel_type\":2,\"target_id\":\"same\",\"flag\":1}");
    assert(st.conversations[0].undisturb && !st.conversations[1].undisturb);
    deliver_inbox_event(st,ws,"{\"kind\":\"undisturb\",\"channel_type\":2,\"target_id\":\"same\",\"flag\":3,\"extra\":\"0\"}");
    assert(st.conversations[0].undisturb);
    deliver_inbox_event(st,ws,"{\"kind\":\"undisturb_convers\",\"channel_type\":2,\"target_id\":\"same\",\"extra\":\"0\"}");
    assert(!st.conversations[0].undisturb);
    deliver_inbox_event(st,ws,"{\"kind\":\"mark_unread\",\"channel_type\":2,\"target_id\":\"same\",\"flag\":1}");
    assert(st.conversations[0].unread_tag && chat_state::total_unread(st) == 1);
    deliver_inbox_event(st,ws,"{\"kind\":\"mark_unread\",\"channel_type\":2,\"target_id\":\"same\",\"flag\":0}");
    assert(!st.conversations[0].unread_tag);
    deliver_inbox_event(st,ws,"{\"kind\":\"top_convers\",\"channel_type\":2,\"target_id\":\"same\",\"flag\":0}");
    assert(st.conversations[0].channel_type == 1 && !st.conversations[1].is_top);
    st.messages.push(chat_state::ChatMessage { msg_id:"one",.. });
    st.messages.push(chat_state::ChatMessage { msg_id:"two",.. });
    deliver_inbox_event(st,ws,"{\"kind\":\"del_msg\",\"channel_type\":1,\"target_id\":\"one\"}");
    assert(st.messages.len == 2);
    deliver_inbox_event(st,ws,"{\"kind\":\"del_msg\",\"channel_type\":0,\"target_id\":\"one\",\"flag\":0}");
    assert(st.messages.len == 1 && st.messages[0].msg_id[..] == "two");
    deliver_inbox_event(st,ws,"{\"kind\":\"del_msg\",\"extra\":\"two\"}");
    assert(st.messages.len == 0);
}

fn test_appearance() {
    assert(mobile_motion::step_progress(410,true,16,200,200,true) == 1000);
    assert(mobile_motion::step_progress(410,false,16,200,200,true) == 0);
    var vel: i32 = -750;
    assert(mobile_motion::step_spring_dp(98,vel,320,16,320,36,true) == 320 && vel == 0);
    vel = 900;
    assert(mobile_motion::step_spring_dp(98,vel,0,16,320,36,true) == 0 && vel == 0);
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var ui = mobile_theme::MobileUiState { w:320,h:568,scale:2,safe_top:24,safe_bottom:16,.. };
    var fb = mobile_kmob::FrameBuilder { .. };
    var buf: u8[>..] = [];
    var hit = mobile_kmob::HitZone { .. };
    for mode in 2 {
        chat_state::set_language(st,if mode == 0 { message::LANG_ZH } else { message::LANG_FA },false);
        st.compact_density = mode == 1;
        st.reduced_motion = mode == 1;
        mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_TABS);
        ui.tab = mobile_nav::TAB_CHATS;
        ui.w = 320; ui.h = 568;
        let _ = mobile_ui::render_frame(fb,st,ui,buf);
        assert(mobile_kmob::hit_test(fb,160,190,hit) && hit.action == mobile_theme::ACT_OPEN_CONV);
        assert(hit.h == (if mode == 0 { 72 } else { 64 }));
        let _ = mobile_nav::nav_push(ui.nav,mobile_nav::SCREEN_SETTINGS_DETAIL);
        ui.settings_sub = 0;
        ui.w = 568; ui.h = 320;
        let _ = mobile_ui::render_frame(fb,st,ui,buf);
        assert(ui.list_scroll_max > 0);
        ui.list_scroll_y = ui.list_scroll_max;
        let _ = mobile_ui::render_frame(fb,st,ui,buf);
        assert(mobile_kmob::hit_test(fb,40,278,hit) && hit.action == mobile_theme::ACT_REDUCE_MOTION);
        assert(mobile_kmob::hit_test(fb,40,224,hit) && hit.action == mobile_theme::ACT_COMPACT_DENSITY);
        assert(!mobile_kmob::hit_test(fb,40,310,hit));
    }
}

fn test_inbox_filters() {
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    chat_state::set_language(st,message::LANG_ZH,false);
    var ui = mobile_theme::MobileUiState { w:320,h:568,scale:2,safe_top:24,safe_bottom:16,.. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_TABS);
    ui.tab = mobile_nav::TAB_CHATS;
    var fb = mobile_kmob::FrameBuilder { .. };
    var buf: u8[>..] = [];
    var hit = mobile_kmob::HitZone { .. };
    ui.conv_scroll_y = 150;
    ui.scroll_vel = -11;
    ui.swipe_conv_idx = 0;
    ui.motion.swipe_cached_idx = 0;
    ui.motion.swipe_x_cur = 240;
    mobile_ui_tabs::select_chat_filter(ui,chat_state::FILTER_GROUPS);
    assert(ui.conv_scroll_y == 0 && ui.scroll_vel == 0 && ui.swipe_conv_idx == -1);
    assert(ui.motion.swipe_cached_idx == -1 && ui.motion.swipe_x_cur == 0);
    mobile_ui_tabs::select_chat_filter(ui,99);
    assert(ui.chat_filter == chat_state::FILTER_GROUPS && st.conv_filter == chat_state::FILTER_ALL);
    let _ = mobile_ui::render_frame(fb,st,ui,buf);
    assert(mobile_kmob::hit_test(fb,160,190,hit) && hit.action == mobile_theme::ACT_OPEN_CONV && hit.arg_i == 1);
    let pressed = chat_state::removal_snapshot(st,hit.arg_i);
    let peer = st.conversations[0];
    st.conversations[0] = st.conversations[1];
    st.conversations[1] = peer;
    assert(chat_state::removal_index(st,pressed) == 0 && chat_state::removal_index(st,pressed) != hit.arg_i);
    mobile_ui_tabs::select_chat_filter(ui,chat_state::FILTER_PINNED);
    st.conversations[1].is_top = false;
    let _ = mobile_ui::render_frame(fb,st,ui,buf);
    assert(find(buf[..],"暂无置顶会话") >= 0 && !mobile_kmob::hit_test(fb,160,190,hit));
    st.conversations[1].is_top = true;
    let _ = mobile_ui::render_frame(fb,st,ui,buf);
    assert(mobile_kmob::hit_test(fb,160,190,hit) && hit.arg_i == 1);
    mobile_ui_tabs::select_chat_filter(ui,chat_state::FILTER_UNREAD);
    st.conversations[1].unread_count = 0;
    st.conversations[1].unread_tag = true;
    let _ = mobile_ui::render_frame(fb,st,ui,buf);
    assert(mobile_kmob::hit_test(fb,160,190,hit) && hit.arg_i == 1);
    st.conversations[1].unread_tag = false;
    let _ = mobile_ui::render_frame(fb,st,ui,buf);
    assert(find(buf[..],"暂无未读会话") >= 0);
    for i in 12 { st.conversations.push(peer); }
    mobile_ui_tabs::select_chat_filter(ui,chat_state::FILTER_ALL);
    ui.conv_scroll_y = 61;
    for direction in 2 {
        chat_state::set_language(st,if direction == 0 { message::LANG_ZH } else { message::LANG_FA },false);
        let _ = mobile_ui::render_frame(fb,st,ui,buf);
        assert(st.rtl == (direction == 1));
        for j in 4 {
            assert(mobile_kmob::hit_test(fb,40+(j as! i32)*80,110,hit));
            assert(hit.action == mobile_theme::ACT_CONV_FILTER && hit.arg_i == (if st.rtl { 3-j } else { j }));
        }
        assert(mobile_kmob::hit_test(fb,120,138,hit) && hit.action == mobile_theme::ACT_OPEN_SERVER_CFG);
        for h in fb.hits {
            if h.action == mobile_theme::ACT_OPEN_CONV { assert(h.y >= 156 && h.y+h.h <= 496); }
        }
    }
    chat_state::set_language(st,message::LANG_ZH,false);
}

fn test_all_mobile_screens_and_rtl() {
    var st = chat_state::KChatState { .. };
    var ui = mobile_theme::MobileUiState { w: 393, h: 852, scale: 3, safe_top: 44, safe_bottom: 24, sys_dark: false, .. };
    var fb = mobile_kmob::FrameBuilder { .. };
    var buf: u8[>..] = [];

    // 1. Auth & Server Settings
    assert(st.in_server[..] == "https://212.74.39.37");
    chat_state::set256(st.in_server, "https://212.74.39.37");
    st.in_org.clear();
    assert(chat_state::validate_auth_form(st) && chat_state::login_route(st) == chat_state::DEFAULT_ROUTE);
    chat_state::remember_route(st,st.in_server[..],"private-legacy-route");
    chat_state::set_language(st, message::LANG_ZH, false);
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_AUTH);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    let _ = mobile_nav::nav_push(ui.nav, mobile_nav::SCREEN_SERVER_CFG);
    ui.focused_field = mobile_theme::MFLD_SERVER_URL;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], true);
    var server_fields: i64 = 0;
    for hit in fb.hits {
        if hit.action == mobile_theme::ACT_FOCUS_FIELD {
            assert(hit.arg_i == mobile_theme::MFLD_SERVER_URL);
            server_fields += 1;
        }
    }
    assert(server_fields == 1 && find(buf[..],"服务器地址") >= 0);
    assert(find(buf[..],"private-legacy-route") < 0 && find(buf[..],"工作区") < 0 && find(buf[..],"组织") < 0);
    st.route_server.clear();
    chat_state::set64(st.in_org,chat_state::DEFAULT_ROUTE);

    // 2. Demo Seeded: All 3 Main Tabs + Swipe Reveal + Dark Mode
    chat_state::seed_demo_state(st);
    ui.focused_field = mobile_theme::MFLD_NONE;
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_TABS);

    ui.tab = mobile_nav::TAB_CHATS;
    ui.swipe_conv_idx = 0;
    ui.swipe_offset = 240;
    {
        let original = st.conversations[0];
        var demo_ws = ws_client::WsClient { .. };
        assert(st.demo && original.unread_count > 0 && !original.undisturb);
        chat_state::toggle_unread(st, demo_ws, 0);
        assert(!mobile_ui_tabs::conv_matches_filter(st, st.conversations[0], chat_state::FILTER_UNREAD, ""));
        chat_state::toggle_unread(st, demo_ws, 0);
        assert(st.conversations[0].unread_tag && st.conversations[0].unread_count == 0);
        assert(mobile_ui_tabs::conv_matches_filter(st, st.conversations[0], chat_state::FILTER_UNREAD, ""));
        assert(mobile_ui_tabs::unread_dot(0, true, false) && !mobile_ui_tabs::unread_dot(0, false, true));
        assert(mobile_ui_tabs::unread_dot(2, false, true) && !mobile_ui_tabs::unread_dot(2, true, false));
        let before_mute = chat_state::total_unread(st);
        chat_state::toggle_conv_mute(st, demo_ws, original.target_id[..], original.channel_type);
        assert(st.conversations[0].undisturb && chat_state::total_unread(st) == before_mute - 1);
        let _ = mobile_ui::render_frame(fb, st, ui, buf);
        assert(find(buf[..], "已读") >= 0 && find(buf[..], "提醒") >= 0);
        chat_state::toggle_unread(st, demo_ws, 0);
        assert(!mobile_ui_tabs::conv_matches_filter(st, st.conversations[0], chat_state::FILTER_UNREAD, ""));
        st.conversations[0] = original;
    }
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    ui.swipe_conv_idx = -1; ui.swipe_offset = 0;

    ui.tab = mobile_nav::TAB_CONTACTS;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    ui.tab = mobile_nav::TAB_ME;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    // 3. All Secondary Sub-Screens (Search, Add Friend, Create Group, Profile, Chat Info,
    //    Group Info, Forward, Merged, Favorites, Sessions, QR Card, Blocked, Settings Detail, Viewer)
    let subs: i32[20] = [
        mobile_nav::SCREEN_TRADE,
        mobile_nav::SCREEN_FEEDBACK,
        mobile_nav::SCREEN_DOCUMENT,
        mobile_nav::SCREEN_SEARCH, mobile_nav::SCREEN_ADD_FRIEND, mobile_nav::SCREEN_CREATE_GRP,
        mobile_nav::SCREEN_PROFILE_CARD, mobile_nav::SCREEN_CHAT_INFO, mobile_nav::SCREEN_GROUP_INFO,
        mobile_nav::SCREEN_FORWARD_PICK, mobile_nav::SCREEN_MERGED_VIEW, mobile_nav::SCREEN_FAVORITES,
        mobile_nav::SCREEN_SESSIONS, mobile_nav::SCREEN_QR_CARD, mobile_nav::SCREEN_BLOCKED,
        mobile_nav::SCREEN_SETTINGS_DETAIL, mobile_nav::SCREEN_MESSAGE_DETAILS, mobile_nav::SCREEN_MEMBERS,
        mobile_nav::SCREEN_QR_SCAN, mobile_nav::SCREEN_QR_CONFIRM
    ];
    for si in subs.len {
        mobile_nav::nav_reset(ui.nav, subs[si]);
        let _ = mobile_ui::render_frame(fb, st, ui, buf);
        verify_kmob_frame(buf[..], false);
    }

    // 4. Chat Room: Pre-Send Translation + Hold-to-Talk Overlay + Unicode Emoji Search + Multi-Select + RTL
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_CHAT);
    ui.focused_field = mobile_theme::MFLD_COMPOSER;
    ui.kb_height = 290;
    st.in_composer.clear();
    st.in_composer.append("？你能提高服务器的配置吗");
    assert(!message::has_rtl_script(st.in_composer[..]));
    assert(chat_state::open_draft_translation(st,translator::TARGET_EN));
    var key: u8[>..] = [];
    translator::format_draft_key(st.draft_tr_seq,key);
    assert(translator::parse_draft_seq(key[..]) == st.draft_tr_seq);
    assert(!chat_state::apply_draft_translation_result(st,st.draft_tr_seq-1,true,"stale",""));
    st.draft_tr_text.clear();
    st.draft_tr_text.append("Could you upgrade the server specs?");
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], true);

    ui.restart_input = true;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    assert((read_u16_le(buf[..], 6) & mobile_kmob::FLAG_RESTART_INPUT) != 0);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    assert((read_u16_le(buf[..], 6) & mobile_kmob::FLAG_RESTART_INPUT) == 0);
    var ready_tr = false;
    for h in fb.hits { if h.action == mobile_theme::ACT_SEND_DRAFT_TR { ready_tr = true; } }
    assert(ready_tr);
    st.in_composer.append("!");
    let _ = mobile_ui::render_frame(fb,st,ui,buf);
    for h in fb.hits { assert(h.action != mobile_theme::ACT_SEND_DRAFT_TR); }
    chat_state::clear_draft_translation(st);
    ui.kb_height = 0; ui.focused_field = mobile_theme::MFLD_NONE;
    ui.emoji_sheet_open = true;
    chat_state::set64(ui.emoji_query, "fire");
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    ui.emoji_sheet_open = false;

    ui.voice_hold_zone = mobile_nav::VOICE_HOLD_ASR;
    ui.voice_level = 65;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    ui.voice_hold_zone = mobile_nav::VOICE_HOLD_IDLE;

    // 5. Persian RTL mode emits TEXT_RTL flag
    chat_state::set_language(st, message::LANG_FA, true);
    chat_state::set_rtl_mode(st, message::RTL_AUTO);
    assert(st.rtl);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    let op_cnt = read_u16_le(buf[..], 14);
    var saw_rtl_op = false;
    for oi in op_cnt {
        let base = 32 + (oi as i64) * 40;
        let kind = read_u32_le(buf[..], base) as! i32;
        let aux2 = read_u32_le(buf[..], base + 32) as! i32;
        if kind == mobile_kmob::OP_TEXT && (aux2 & mobile_kmob::TEXT_RTL) != 0 {
            saw_rtl_op = true; break;
        }
    }
    assert(saw_rtl_op);

    // 6. Long-press action sheet intercepts hit-testing
    ui.msg_menu_idx = 0;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    var hz = mobile_kmob::HitZone { .. };
    assert(mobile_kmob::hit_test(fb, 100, 100, hz));
    assert(hz.action == mobile_theme::ACT_CLOSE_SHEET);

    // 7. Cinematic Splash Intro + Obsidian Aurora + PC-aligned Silk Heat-Flow CTA shaders
    assert(mobile_aurora::clamp_alpha_byte(-5) == 0);
    assert(mobile_aurora::clamp_alpha_byte(300) == 255);
    assert(mobile_aurora::compute_intro_stage(500, false, 0) == mobile_aurora::STAGE_REVEAL);
    assert(mobile_aurora::compute_intro_stage(1800, false, 0) == mobile_aurora::STAGE_READY);
    assert(mobile_aurora::compute_intro_stage(2000, true, 520) == mobile_aurora::STAGE_DONE);
    var bg_rgba: u8[>..] = [];
    mobile_aurora::render_intro_bg(1.8, 0.0, 0.5, 0.5, bg_rgba);
    assert(bg_rgba.len == (mobile_aurora::BG_W as i64) * mobile_aurora::BG_H * 4);
    mobile_aurora::render_auth_bg(2.0, 0.5, 0.5, bg_rgba);
    assert(bg_rgba.len == (mobile_aurora::BG_W as i64) * mobile_aurora::BG_H * 4);
    var heat_rgba: u8[>..] = [];
    mobile_aurora::render_heat_pill(2.6, 0.36, 0.52, 0.0, false, 1.0, heat_rgba);
    assert(heat_rgba.len == (mobile_aurora::HEAT_W as i64) * mobile_aurora::HEAT_H * 4);
    // Regression guard: ZERO dark-black blotches anywhere inside the PC-aligned luminous silk CTA pill!
    var min_rgb_sum: i32 = 999;
    var p_idx: i64 = 0;
    while p_idx < heat_rgba.len {
        assert(heat_rgba[p_idx + 3] == 255);
        let s: i32 = (heat_rgba[p_idx] as i32) + heat_rgba[p_idx + 1] + heat_rgba[p_idx + 2];
        if s < min_rgb_sum { min_rgb_sum = s; }
        p_idx += 4;
    }
    assert(min_rgb_sum >= 210);
    // Regression guard: premultiplied alpha invariant (R,G,B <= A) during fade-in prevents Skia neon blowout!
    mobile_aurora::render_heat_pill(2.6, 0.36, 0.52, 0.5, false, 0.35, heat_rgba);
    p_idx = 0;
    while p_idx < heat_rgba.len {
        let a_b = heat_rgba[p_idx + 3];
        assert(a_b >= 88 && a_b <= 91);
        assert(heat_rgba[p_idx] <= a_b);
        assert(heat_rgba[p_idx + 1] <= a_b);
        assert(heat_rgba[p_idx + 2] <= a_b);
        p_idx += 4;
    }

    st.session.active = false;
    ui.intro_active = true;
    ui.intro_started_ms = 1000;
    ui.now_ms = 3200;
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_AUTH);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert((read_u16_le(buf[..], 12) & mobile_kmob::FLAG_DARK_MODE) != 0);
    ui.intro_active = false;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert((read_u16_le(buf[..], 12) & mobile_kmob::FLAG_DARK_MODE) != 0);
}

fn test_android_release_updater_and_voice_m4a() {
    assert(attachments::has_extension("语音.01.M4A", "m4a"));
    assert(!attachments::has_extension("file.tar.gz", "tar.gz"));
    assert(!attachments::has_extension("file.", ""));
    assert(!attachments::has_extension("mp3", "mp3"));
    assert(!attachments::has_extension("filemp3", "mp3"));
    // 1. Android ABI target normalization + archive suffixes + fallback
    var tgt: u8[>..] = [];
    assert(release_info::normalize_target("android", "arm64-v8a", tgt) && tgt[..] == "android-arm64");
    assert(release_info::normalize_target("android", "x86_64", tgt) && tgt[..] == "android-universal");
    assert(release_info::expected_archive_suffix("android-arm64") == "-android-arm64.apk");
    assert(release_info::expected_archive_suffix("android-universal") == "-android-universal.apk");
    assert(release_info::fallback_archive_suffix("android-arm64") == "-android-universal.apk");
    assert(release_info::clamp_download_pct(0, 1000) == 0);
    assert(release_info::clamp_download_pct(500, 1000) == 50);
    assert(release_info::clamp_download_pct(1200, 1000) == 100);
    assert(release_info::clamp_download_pct(100, 0) == 0);

    // 2. GitHub Releases JSON parsing: arm64 picks lean arm64 APK, x86_64 picks universal APK, fallback works!
    let gh_json = "{\"tag_name\":\"v0.2.18\",\"draft\":false,\"prerelease\":false,\"html_url\":\"https://github.com/kense-labs/kchat/releases/tag/v0.2.18\",\"body\":\"Android release notes\",\"assets\":[{\"name\":\"KChat-v0.2.18-android-arm64.apk\",\"size\":1815064,\"url\":\"https://api.github.com/a1\",\"browser_download_url\":\"https://github.com/dl/arm64.apk\"},{\"name\":\"KChat-v0.2.18-android-universal.apk\",\"size\":3544925,\"url\":\"https://api.github.com/a2\",\"browser_download_url\":\"https://github.com/dl/univ.apk\"},{\"name\":\"SHA256SUMS\",\"size\":900,\"url\":\"https://api.github.com/s1\",\"browser_download_url\":\"https://github.com/dl/SHA256SUMS\"}]}";
    var rel = release_info::ReleaseCheck { .. };
    var err: u8[>..] = [];
    assert(release_info::parse_github_release(gh_json, "0.2.17", "android-arm64", rel, err));
    assert(rel.has_update);
    assert(update_status::checked_state(rel) == chat_state::UPD_AVAILABLE);
    assert(rel.asset_name[..] == "KChat-v0.2.18-android-arm64.apk");
    assert(rel.checksum_browser_url[..] == "https://github.com/dl/SHA256SUMS");

    assert(release_info::parse_github_release(gh_json, "0.2.17", "android-universal", rel, err));
    assert(rel.has_update);
    assert(rel.asset_name[..] == "KChat-v0.2.18-android-universal.apk");

    assert(release_info::parse_github_release(gh_json, "0.2.18", "android-universal", rel, err));
    assert(!rel.has_update);
    assert(update_status::checked_state(rel) == chat_state::UPD_UP_TO_DATE);

    // Fallback test: when only universal APK is present in release, android-arm64 falls back to universal
    let gh_univ_only = "{\"tag_name\":\"v0.2.19\",\"draft\":false,\"prerelease\":false,\"assets\":[{\"name\":\"KChat-v0.2.19-android-universal.apk\",\"size\":3500000,\"url\":\"u\",\"browser_download_url\":\"https://github.com/dl/univ19.apk\"}]}";
    assert(release_info::parse_github_release(gh_univ_only, "0.2.18", "android-arm64", rel, err));
    assert(rel.has_update && rel.asset_name[..] == "KChat-v0.2.19-android-universal.apk");

    // 3. Voice ASR multipart detects MP4/M4A vs WAV cleanly
    var m4a_hdr: u8[12] = [0, 0, 0, 24, 'f', 't', 'y', 'p', 'M', '4', 'A', ' '];
    var mp: u8[>..] = [];
    voice::build_asr_multipart(m4a_hdr[..], "glm-asr-2512", "zh", "BND", mp);
    assert(find(mp[..], "filename=\"voice.m4a\"") >= 0);
    assert(find(mp[..], "Content-Type: audio/mp4") >= 0);

    var wav_hdr: u8[12] = ['R', 'I', 'F', 'F', 0, 0, 0, 0, 'W', 'A', 'V', 'E'];
    voice::build_asr_multipart(wav_hdr[..], "glm-asr-2512", "zh", "BND", mp);
    assert(find(mp[..], "filename=\"voice.wav\"") >= 0);
    assert(find(mp[..], "Content-Type: audio/wav") >= 0);

    // 4. Render Update Bottom Sheet in all 4 states (up-to-date, available, downloading, ready-to-install)
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var ui = mobile_theme::MobileUiState { w: 412, h: 915, scale: 3, safe_top: 40, safe_bottom: 24, tab: mobile_nav::TAB_ME, update_sheet_open: true, .. };
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_TABS);
    var fb = mobile_kmob::FrameBuilder { .. };
    var buf: u8[>..] = [];

    st.update_state = chat_state::UPD_UP_TO_DATE;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    st.update_state = chat_state::UPD_AVAILABLE;
    st.update_release = rel;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    st.update_state = chat_state::UPD_DOWNLOADING;
    st.update_progress_pct = 55;
    st.update_downloaded_bytes = 1900000;
    st.update_total_bytes = 3500000;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    st.update_state = chat_state::UPD_READY_RESTART;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    // A more recent tag can ship packages for just one platform.
    assert(release_info::parse_github_release(gh_json, "0.2.17", "ios-arm64", rel, err));
    assert(!rel.has_update && update_status::checked_state(rel) == update_status::PACKAGE_MISSING);
    assert(release_info::parse_github_release("{\"tag_name\":\"v0.2.19\",\"assets\":[]}", "0.2.18", "android-arm64", rel, err));
    st.update_release = rel;
    st.update_state = update_status::checked_state(rel);
    assert(!rel.has_update && st.update_state == update_status::PACKAGE_MISSING);
    st.update_status_msg = "No compatible package";
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    var can_retry = false;
    var can_open = false;
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_UPDATE_CHECK { can_retry = true; }
        if hz.action == mobile_theme::ACT_UPDATE_OPEN_WEB { can_open = true; }
        assert(hz.action != mobile_theme::ACT_UPDATE_DOWNLOAD && hz.action != mobile_theme::ACT_UPDATE_INSTALL);
    }
    assert(can_retry && can_open);
}

fn count_kmob_op(buf: const u8[:], target_kind: i32) -> i32 {
    let op_cnt = read_u16_le(buf, 14);
    var cnt: i32 = 0;
    for i in op_cnt {
        let pos: i64 = 32 + (i as i64) * 40;
        let kind = read_u32_le(buf, pos) as! i32;
        if kind == target_kind { cnt += 1; }
    }
    return cnt;
}

fn test_motion_engine_and_midframes() {
    // 1. Curves, bounds, and interruptible reversal continuity
    assert(mobile_motion::ease_ios_decel(0) == 0 && mobile_motion::ease_ios_decel(1000) == 1000);
    assert(mobile_motion::ease_ios_decel(250) > 500 && mobile_motion::ease_ios_decel(500) == 875);
    assert(mobile_motion::ease_accel_exit(0) == 0 && mobile_motion::ease_accel_exit(500) == 250 && mobile_motion::ease_accel_exit(1000) == 1000);
    assert(mobile_motion::ease_smooth(0) == 0 && mobile_motion::ease_smooth(500) == 500 && mobile_motion::ease_smooth(1000) == 1000);
    assert(mobile_motion::tab_bounce_scale_milli(0) == 1000 && mobile_motion::tab_bounce_scale_milli(1000) == 1000);
    assert(mobile_motion::tab_bounce_scale_milli(350) < 900);

    // Interruptible open -> partial close -> re-open never resets to 0
    var p: i32 = 0;
    for _ in 10 { p = mobile_motion::step_progress(p, true, 16, 280, 200, false); }
    assert(p > 500 && p < 1000);
    let p_mid = p;
    p = mobile_motion::step_progress(p, false, 16, 280, 200, false);
    assert(p < p_mid && p > 0);
    let p_rev = mobile_motion::step_progress(p, true, 16, 280, 200, false);
    assert(p_rev > p);
    assert(mobile_motion::advance_progress(0, true, 1, 2000, 2000) == 1);
    assert(mobile_motion::advance_progress(1000, false, 1, 2000, 2000) == 999);
    assert(mobile_motion::advance_progress(999, true, 32, 16, 16) == 1000);
    assert(mobile_motion::advance_progress(1, false, 32, 16, 16) == 0);

    // Critically-damped spring converges smoothly to exact target with vel == 0
    var spos: i32 = 0;
    var svel: i32 = 0;
    for _ in 60 { spos = mobile_motion::step_spring_dp(spos, svel, 240, 16, 320, 36, false); }
    assert(spos == 240 && svel == 0);

    // 2. Render mid-frames for ALL transition modes + sheets/popovers/trays and assert balanced OP_LAYER_BEGIN/END!
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var ui = mobile_theme::MobileUiState { w: 412, h: 915, scale: 3, safe_top: 40, safe_bottom: 24, .. };
    ui.motion.last_tick_ms = 1000;
    var fb = mobile_kmob::FrameBuilder { .. };
    var buf: u8[>..] = [];

    // Push parallax mid-frame (TABS -> CHAT)
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_TABS);
    let _ = mobile_nav::nav_push(ui.nav, mobile_nav::SCREEN_CHAT);
    mobile_motion::begin_page(ui.motion, mobile_nav::SCREEN_TABS, mobile_nav::SCREEN_CHAT, mobile_motion::TRANS_PUSH);
    ui.motion.page_p = 450;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    let lb1 = count_kmob_op(buf[..], mobile_kmob::OP_LAYER_BEGIN);
    let le1 = count_kmob_op(buf[..], mobile_kmob::OP_LAYER_END);
    assert(lb1 >= 2 && lb1 == le1);
    assert(count_kmob_op(buf[..], mobile_kmob::OP_LAYER_DELTA) >= 2);

    // Pop parallax mid-frame + Interactive Edge-Swipe Back
    ui.motion.page_mode = mobile_motion::TRANS_NONE;
    ui.motion.edge_drag_active = true;
    ui.motion.edge_drag_under = mobile_nav::SCREEN_TABS;
    ui.motion.edge_drag_x = 160;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(count_kmob_op(buf[..], mobile_kmob::OP_LAYER_BEGIN) == count_kmob_op(buf[..], mobile_kmob::OP_LAYER_END));
    ui.motion.edge_drag_active = false;

    // Modal rise, Fade (Search), Hero Zoom (Image Viewer), Tab cross-fade
    let modes: i32[4] = [mobile_motion::TRANS_MODAL_IN, mobile_motion::TRANS_FADE, mobile_motion::TRANS_ZOOM_IN, mobile_motion::TRANS_POP];
    for mi in 4 {
        mobile_motion::begin_page(ui.motion, mobile_nav::SCREEN_TABS, mobile_nav::SCREEN_SEARCH, modes[mi]);
        ui.motion.page_p = 500;
        let _ = mobile_ui::render_frame(fb, st, ui, buf);
        verify_kmob_frame(buf[..], false);
        assert(count_kmob_op(buf[..], mobile_kmob::OP_LAYER_BEGIN) == count_kmob_op(buf[..], mobile_kmob::OP_LAYER_END));
    }
    ui.motion.page_mode = mobile_motion::TRANS_NONE;

    // Sheets, Tip-Anchored '+' Popover, Chat trays, Voice Overlay & Toast mid-frames
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_TABS);
    ui.tab = mobile_nav::TAB_CHATS;
    mobile_motion::begin_tab(ui.motion, mobile_nav::TAB_CONTACTS, mobile_nav::TAB_CHATS);
    ui.motion.tab_p = 500;
    ui.motion.tab_bounce_p = 350;
    ui.quick_menu_open = true;
    ui.motion.quick_menu_p = 600;
    ui.update_sheet_open = true;
    ui.motion.update_sheet_p = 550;
    ui.motion.toast_p = 700;
    chat_state::set128(ui.motion.toast_cached, "Motion OK");
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(count_kmob_op(buf[..], mobile_kmob::OP_LAYER_BEGIN) == count_kmob_op(buf[..], mobile_kmob::OP_LAYER_END));
    assert(mobile_motion::has_active_motion(ui.motion));
}

fn test_contact_remark_sync_and_chat_skeleton() {
    // 1. WeChat-aligned precedence contracts
    assert(message::pick_contact_name_source(false, true, true, true, true, true, true) == message::NAME_SRC_REMARK);
    assert(message::pick_contact_name_source(false, true, false, true, true, true, true) == message::NAME_SRC_GROUP_NICK);
    assert(message::pick_contact_name_source(false, false, false, true, true, true, true) == message::NAME_SRC_NICKNAME);
    assert(message::pick_contact_name_source(true, true, true, true, true, true, true) == message::NAME_SRC_GROUP_NICK);
    assert(message::pick_contact_name_source(true, false, true, true, true, true, true) == message::NAME_SRC_NICKNAME);
    assert(message::show_profile_nickname_sub(false, true, true, false));
    assert(!message::show_profile_nickname_sub(false, true, true, true));
    assert(!message::show_profile_nickname_sub(true, true, true, false));

    // 2. End-to-end remark propagation across Conversations, Active Header, Messages, Group Members, Favorites, Blocked, Merged
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    chat_state::set128(st.friends[0].nickname, "0x8060...c22b");
    chat_state::set128(st.conversations[0].title, "0x8060...c22b");
    chat_state::set128(st.active_title, "0x8060...c22b");
    var gm_self = api_client::UserItem { .. };
    chat_state::set128(gm_self.user_id, "alice");
    chat_state::set128(gm_self.nickname, "Alice");
    chat_state::set128(gm_self.display_name, "Alice 群主");
    st.group_members.push(gm_self);
    var gm_bob = api_client::UserItem { .. };
    chat_state::set128(gm_bob.user_id, "bob");
    chat_state::set128(gm_bob.nickname, "0x8060...c22b");
    chat_state::set128(gm_bob.display_name, "Bob 群昵称");
    st.group_members.push(gm_bob);
    var blk = api_client::UserItem { .. };
    chat_state::set128(blk.user_id, "bob");
    chat_state::set128(blk.nickname, "0x8060...c22b");
    st.blocked_users.push(blk);

    assert(chat_state::save_friend_remark(st, "bob", "  Ramin  "));
    assert(st.friends[0].display_name[..] == "Ramin");
    assert(st.conversations[0].title[..] == "Ramin");
    assert(st.active_title[..] == "Ramin");
    assert(st.messages[0].sender_name[..] == "Ramin");
    assert(chat_state::resolve_user_name(st, "bob", "0x8060...c22b", false) == "Ramin");
    assert(chat_state::resolve_user_name(st, "bob", "0x8060...c22b", true) == "Ramin");
    assert(chat_state::resolve_conv_title(st, "bob", 1, "0x8060...c22b") == "Ramin");
    assert(chat_state::resolve_user_name(st, "alice", "Alice", true) == "Alice 群主");
    assert(chat_state::resolve_user_name(st, "alice", "Alice", false) == "Alice");

    // Render Profile Card, Search, Contacts, Chat, Group Info & Blocked with active remark
    var ui = mobile_theme::MobileUiState { w: 412, h: 915, scale: 3, safe_top: 40, safe_bottom: 24, now_ms: 1730000100000, .. };
    chat_state::set128(ui.profile_uid, "bob");
    chat_state::set128(ui.profile_name, "0x8060...c22b");
    chat_state::set128(st.contact_note, "Ramin");
    var fb = mobile_kmob::FrameBuilder { .. };
    var buf: u8[>..] = [];

    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_PROFILE_CARD);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(find(buf[..], "Ramin") >= 0);
    assert(find(buf[..], "0x8060...c22b") >= 0);

    // Search matches BOTH remark ("ram") AND original nickname ("8060") case-insensitively!
    chat_state::set128(st.in_search, "ram");
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_SEARCH);
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(find(buf[..], "Ramin") >= 0);

    // Clearing remark cleanly reverts all synced fields back to nickname
    assert(chat_state::save_friend_remark(st, "bob", ""));
    assert(st.friends[0].display_name.len == 0);
    assert(st.conversations[0].title[..] == "0x8060...c22b");
    assert(st.active_title[..] == "0x8060...c22b");
    assert(chat_state::resolve_user_name(st, "bob", "fallback", false) == "0x8060...c22b");

    // 3. Chat Shimmer Skeleton Loading (initial empty load + paginated load-older + reduced motion)
    for ti in 8 {
        let ph = mobile_motion::skeleton_clock_phase(1000 + ti * 200, ti as! i32, 130);
        let p_m = mobile_motion::skeleton_shimmer_milli(ph, false);
        assert(p_m >= 0 && p_m <= 1000);
        let sw_m = mobile_motion::skeleton_sweep_milli(ph);
        assert(sw_m >= -300 && sw_m <= 1300);
    }
    assert(mobile_motion::skeleton_shimmer_milli(420, true) == 320);

    // Default theme follows the system; explicit light/dark choices override it.
    var sys_st = chat_state::KChatState { .. };
    assert(sys_st.theme_mode == settings_sync::DEFAULT_THEME_MODE && sys_st.theme_mode == 0);
    var sys_ui = ui;
    sys_ui.sys_dark = false;
    assert(!mobile_theme::effective_dark(sys_st, sys_ui));
    sys_ui.sys_dark = true;
    assert(mobile_theme::effective_dark(sys_st, sys_ui));
    sys_st.theme_mode = 1;
    sys_ui.sys_dark = false;
    assert(mobile_theme::effective_dark(sys_st, sys_ui));
    sys_st.theme_mode = 2;
    sys_ui.sys_dark = true;
    assert(!mobile_theme::effective_dark(sys_st, sys_ui));

    // Initial load skeleton (0 messages in active chat, history_busy = true) in Light & Dark modes
    st.messages.clear();
    st.history_busy = true;
    mobile_nav::nav_reset(ui.nav, mobile_nav::SCREEN_CHAT);
    st.dark = false;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(count_kmob_op(buf[..], mobile_kmob::OP_CLIP_PUSH) == count_kmob_op(buf[..], mobile_kmob::OP_CLIP_POP));
    assert(count_kmob_op(buf[..], mobile_kmob::OP_CLIP_PUSH) >= 14);
    st.dark = true;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);

    // Paginated load-older skeleton (messages present + history_busy = true)
    chat_state::seed_demo_state(st);
    st.history_busy = true;
    st.history_before = 10;
    let _ = mobile_ui::render_frame(fb, st, ui, buf);
    verify_kmob_frame(buf[..], false);
    assert(count_kmob_op(buf[..], mobile_kmob::OP_CLIP_PUSH) == count_kmob_op(buf[..], mobile_kmob::OP_CLIP_POP));
    assert(count_kmob_op(buf[..], mobile_kmob::OP_CLIP_PUSH) >= 6);
}

fn test_ios_iloader_compliance_and_updater() {
    // 1. Apple Portal CFBundleIdentifier validation (no underscores -> avoids Error 35 in iloader!)
    assert(ios_iloader::validate_ios_bundle_id("com.kenselabs.kchat"));
    assert(ios_iloader::validate_ios_bundle_id("dev.kense.kchat-beta"));
    assert(!ios_iloader::validate_ios_bundle_id("com.kense_labs.kchat")); // underscore rejected!
    assert(!ios_iloader::validate_ios_bundle_id("com..kchat"));
    assert(!ios_iloader::validate_ios_bundle_id("123.kchat"));
    assert(!ios_iloader::validate_ios_bundle_id("kchat"));
    assert(!ios_iloader::validate_ios_bundle_id("com.kenselabs.kchat-"));
    assert(ios_iloader::validate_iloader_display_name("KChat"));
    assert(!ios_iloader::validate_iloader_display_name("<KChat>"));
    assert(!ios_iloader::validate_iloader_display_name(" KChat"));

    // 2. Apple Free / Paid ID sideload quota invariants (KChat has 0 PlugIns -> 1 App ID & 1 slot!)
    assert(ios_iloader::iloader_required_app_ids(0) == 1);
    assert(ios_iloader::iloader_required_app_ids(2) == 3);
    assert(ios_iloader::iloader_free_account_fits(2, 9, 0, false));   // 3rd slot, 10th App ID -> fits!
    assert(!ios_iloader::iloader_free_account_fits(3, 1, 0, false));  // 3 active cap reached
    assert(!ios_iloader::iloader_free_account_fits(0, 10, 0, false)); // 10 App IDs / 7d cap reached
    assert(ios_iloader::iloader_free_account_fits(3, 10, 0, true));   // refresh always allowed
    assert(ios_iloader::iloader_paid_account_fits(99, 999, 0, false));
    assert(!ios_iloader::iloader_paid_account_fits(100, 0, 0, false));

    // 3. 7-day signature TTL & proactive refresh alert
    assert(ios_iloader::iloader_signature_days_left(0, false) == 7);
    assert(ios_iloader::iloader_signature_days_left(144, false) == 1);
    assert(ios_iloader::iloader_signature_days_left(168, false) == 0);
    assert(!ios_iloader::iloader_needs_refresh(100, false));
    assert(ios_iloader::iloader_needs_refresh(144, false));
    assert(ios_iloader::iloader_is_supported_min_ios(16));
    assert(!ios_iloader::iloader_is_supported_min_ios(12));

    // 4. Restricted entitlements, Apple system frameworks whitelist, clean IPA ZIP entries, master gate
    assert(ios_iloader::is_restricted_free_entitlement("aps-environment"));
    assert(ios_iloader::is_restricted_free_entitlement("com.apple.developer.associated-domains"));
    assert(ios_iloader::is_restricted_free_entitlement("com.apple.developer.icloud-services"));
    assert(ios_iloader::is_restricted_free_entitlement("com.apple.security.application-groups"));
    assert(!ios_iloader::is_restricted_free_entitlement("get-task-allow"));

    assert(ios_iloader::is_allowed_ios_system_lib("/System/Library/Frameworks/UIKit.framework/UIKit"));
    assert(ios_iloader::is_allowed_ios_system_lib("/usr/lib/libSystem.B.dylib"));
    assert(!ios_iloader::is_allowed_ios_system_lib("@rpath/libfoo.dylib"));
    assert(!ios_iloader::is_allowed_ios_system_lib("/opt/homebrew/lib/libssl.3.dylib"));

    assert(ios_iloader::is_clean_iloader_ipa_entry("Payload/KChat.app/Info.plist"));
    assert(ios_iloader::is_clean_iloader_ipa_entry("Payload/KChat.app/KChat"));
    assert(!ios_iloader::is_clean_iloader_ipa_entry("Payload/KChat.app/embedded.mobileprovision"));
    assert(!ios_iloader::is_clean_iloader_ipa_entry("Payload/KChat.app/PlugIns/Widget.appex/Info.plist"));
    assert(!ios_iloader::is_clean_iloader_ipa_entry("__MACOSX/Payload/._KChat.app"));
    assert(!ios_iloader::is_clean_iloader_ipa_entry("Payload/../etc/passwd"));

    assert(ios_iloader::iloader_ipa_compliance_ok(true, true, false, false, false, false, false));
    assert(!ios_iloader::iloader_ipa_compliance_ok(false, true, false, false, false, false, false));
    assert(!ios_iloader::iloader_ipa_compliance_ok(true, false, false, false, false, false, false));
    assert(!ios_iloader::iloader_ipa_compliance_ok(true, true, true, false, false, false, false));
    assert(!ios_iloader::iloader_ipa_compliance_ok(true, true, false, true, false, false, false));
    assert(!ios_iloader::iloader_ipa_compliance_ok(true, true, false, false, true, false, false));
    assert(!ios_iloader::iloader_ipa_compliance_ok(true, true, false, false, false, true, false));
    assert(!ios_iloader::iloader_ipa_compliance_ok(true, true, false, false, false, false, true));

    // 5. Release info & GitHub Releases parsing for iOS iloader `.ipa`
    var tgt: u8[>..] = [];
    assert(release_info::normalize_target("ios", "ios-arm64", tgt) && tgt[..] == "ios-arm64");
    assert(release_info::normalize_target("ios", "ios-sim", tgt) && tgt[..] == "ios-arm64");
    assert(release_info::normalize_target("ios", "arm64", tgt) && tgt[..] == "ios-arm64");
    assert(release_info::expected_archive_suffix("ios-arm64") == "-ios-iloader.ipa");
    assert(release_info::fallback_archive_suffix("ios-arm64") == "-ios.ipa");
    assert(release_info::is_ios_ipa_asset("KChat-v0.2.19-ios-iloader.ipa"));
    assert(release_info::is_mobile_package_asset("KChat-v0.2.19-ios-iloader.ipa"));
    assert(release_info::is_mobile_package_asset("KChat-v0.2.19-android-arm64.apk"));
    assert(!release_info::is_mobile_package_asset("KChat-v0.2.19-darwin-arm64.tar.gz"));

    let gh_ios = "{\"tag_name\":\"v0.2.20\",\"draft\":false,\"prerelease\":false,\"html_url\":\"https://github.com/kense-labs/kchat/releases/tag/v0.2.20\",\"body\":\"iOS iloader build\",\"assets\":[{\"name\":\"KChat-v0.2.20-ios-iloader.ipa\",\"size\":1450000,\"url\":\"https://api.github.com/i1\",\"browser_download_url\":\"https://github.com/dl/KChat-v0.2.20-ios-iloader.ipa\"},{\"name\":\"SHA256SUMS\",\"size\":400,\"url\":\"https://api.github.com/s1\",\"browser_download_url\":\"https://github.com/dl/SHA256SUMS\"}]}";
    var rel = release_info::ReleaseCheck { .. };
    var err: u8[>..] = [];
    assert(release_info::parse_github_release(gh_ios, "0.2.19", "ios-arm64", rel, err));
    assert(rel.has_update);
    assert(rel.asset_name[..] == "KChat-v0.2.20-ios-iloader.ipa");
    assert(rel.checksum_browser_url[..] == "https://github.com/dl/SHA256SUMS");
}

fn test_mobile_logout() {
    assert(!mobile_session::warn_before_exit(0,0,1000));
    assert(mobile_session::warn_before_exit(1,0,1000));
    assert(mobile_session::warn_before_exit(1,1000,999));
    assert(!mobile_session::warn_before_exit(1,1000,3500));
    assert(mobile_session::warn_before_exit(1,1000,3501));
    assert(mobile_session::confirm_logout(true,true,true,true,true));
    assert(!mobile_session::confirm_logout(false,true,true,true,true));
    assert(!mobile_session::confirm_logout(true,false,true,true,true));
    assert(!mobile_session::confirm_logout(true,true,false,true,true));
    assert(!mobile_session::confirm_logout(true,true,true,false,true));
    assert(!mobile_session::confirm_logout(true,true,true,true,false));
    var st = chat_state::KChatState { .. };
    chat_state::seed_demo_state(st);
    var ui = mobile_theme::MobileUiState { w:320,h:568,scale:2,.. };
    ui.tab = mobile_nav::TAB_ME;
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_TABS);
    ui.confirm_action = mobile_theme::ACT_LOGOUT;
    ui.confirm_name = st.session.user_id;
    st.attachment_name = "draft.txt";
    st.attachment_bytes.append("unsent");
    assert(chat_state::queue_attachment(st));
    chat_state::set128(st.active_target,"another");
    assert(chat_state::draft_attachment_count(st) == 0 && st.draft_attachments.len == 1);
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    for side in 2 {
        st.rtl = side == 1;
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        assert(find(data[..],"logout_attachments") >= 0);
        var confirm = false;
        var cancel = false;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_CONFIRM { confirm = h.h >= 48 && h.y >= 0 && h.y+h.h <= ui.h; }
            if h.action == mobile_theme::ACT_DISMISS_CONFIRM && h.h < ui.h { cancel = h.h >= 48 && h.y+h.h <= ui.h; }
        }
        assert(confirm && cancel);
    }
    var worker = async_net::Worker { .. };
    worker.auth_seq = 4;
    worker.poll_inflight = true;
    worker.auth_inflight = true;
    assert(mobile_session::current_reply(true,4,4));
    assert(!mobile_session::current_reply(false,4,4));
    async_net::retire_account(worker);
    assert(!mobile_session::current_reply(true,worker.auth_seq,4));
    assert(!worker.poll_inflight && !worker.auth_inflight && worker.contacts_seq == 1 &&
           worker.groups_seq == 1 && worker.search_seq == 1 && worker.blocked_seq == 1 && worker.group_seq == 1);
    assert(!async_net::request_logout(worker,"https://example.test","kchat",""));
    st.translations.push(translator::Translation { msg_key:"old",translated:"private",.. });
    st.link_previews.push(link_preview::Preview { .. });
    st.voice_serial = 200;
    st.async_group_sync_target = "prior-group";
    st.in_composer = "private";
    var ws = ws_client::WsClient { .. };
    chat_state::logout_local(st,ws);
    assert(!st.session.active && st.session.authorization.len == 0 && st.in_composer.len == 0 && st.drafts.len == 0);
    assert(st.translations.len == 0 && st.link_previews.len == 0 && st.messages.len == 0 && st.friends.len == 0);
    assert(st.voice_serial == 0 && st.async_group_sync_target.len == 0 && st.conversations.len == 0);
    assert(st.draft_attachments.len == 0 && st.attachment_bytes.len == 0);
}

fn test_mobile_store() {
    var root: u8[>..] = [];
    assert(os::create_temp_dir("kchat-mobile", root));
    defer { let _ = os::remove_dir_all(root[..]); }
    var store = mobile_drafts::Store { .. };
    var writer = draft_writer::Writer { .. };
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.session.user_id.append("one");
    st.session.server_url.append("https://example.test");
    st.has_active_conv = true;
    st.active_ch_type = 1;
    st.active_target.append("peer");
    assert(mobile_drafts::start(store,writer,st,root[..]));
    st.in_composer.append("中文输入");
    assert(mobile_drafts::pump(store,writer,st,1000));
    assert(mobile_drafts::pump(store,writer,st,1349));
    assert(store.dirty && !writer.busy);
    assert(mobile_drafts::pump(store,writer,st,1350));
    assert(!store.dirty);
    var ws = ws_client::WsClient { .. };
    assert(chat_state::send_composer(st,ws));
    assert(st.outbox.len == 1 && st.in_composer.len == 0);
    let uid = st.outbox[0].client_uid;
    assert(mobile_drafts::pump(store,writer,st,1351));
    assert(!store.dirty && !st.outbox_dirty);
    st.in_composer.append("修改内容");
    st.has_editing = true;
    st.editing_msg_id.append("original");
    assert(mobile_drafts::close(store,writer,st,1352));
    var next = chat_state::KChatState { .. };
    next.session = st.session;
    next.has_active_conv = true;
    next.active_ch_type = 1;
    next.active_target.append("peer");
    assert(mobile_drafts::start(store,writer,next,root[..]));
    chat_state::restore_draft(next);
    assert(next.has_editing && next.editing_msg_id[..] == "original" && next.in_composer[..] == "修改内容");
    assert(next.outbox.len == 1 && next.outbox[0].client_uid[..] == uid[..]);
    assert(next.messages.len == 1 && next.messages[0].text[..] == "中文输入");
    let queued = mobile_delivery::select(next,0,7);
    assert(!queued.can_restore && queued.uid[..] == uid[..] && mobile_delivery::resolve(next,queued,7) == 0);
    assert(!mobile_delivery::restore(next,queued,7,false));
    var ui = mobile_theme::MobileUiState { w:320,h:568,scale:2,.. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_CHAT);
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    for stage in 2 {
        ui.confirm_action = 0;
        next.rtl = stage == 1;
        let _ = mobile_ui::render_frame(fb,next,ui,data);
        var status = false;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_RETRY_MSG && h.h == 48 && h.w == 112 {
                assert(h.x >= 0 && h.x+h.w <= 320 && h.y >= 0 && h.y+h.h <= 568);
                status = true;
            }
        }
        assert(status);
        ui.delivery = mobile_delivery::select(next,0,7);
        ui.confirm_action = mobile_theme::ACT_RETRY_MSG;
        let _ = mobile_ui::render_frame(fb,next,ui,data);
        var restore = false;
        var retry = false;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_RESTORE_FAILED { restore = true; }
            if h.action == mobile_theme::ACT_CONFIRM { retry = true; }
        }
        assert(retry && restore == (stage == 1));
        if stage == 0 {
            let ack = ws_client::WsEvent { kind: ws_client::EV_PUBLISH_ACK, code:12005, client_uid:uid, .. };
            chat_state::handle_ws_event(next,ws,ack);
            assert(next.outbox.len == 0 && mobile_delivery::resolve(next,queued,7) < 0);
        }
    }
    let failed = ui.delivery;
    assert(mobile_delivery::resolve(next,failed,8) < 0);
    assert(!mobile_delivery::restore(next,failed,7,false) && next.in_composer[..] == "修改内容");
    next.in_composer.clear();
    assert(!mobile_delivery::restore(next,failed,7,false));
    next.has_editing = false;
    next.has_reply = true;
    assert(!mobile_delivery::restore(next,failed,7,false));
    next.has_reply = false;
    assert(!mobile_delivery::restore(next,failed,7,true));
    assert(!mobile_delivery::vacant(true,false,false,false,1,false));
    assert(mobile_delivery::restore(next,failed,7,false) && next.in_composer[..] == "中文输入");
    assert(!mobile_delivery::restore(next,failed,7,false));
    next.demo = true;
    assert(chat_state::retry_message(next,ws,0) && !chat_state::retry_message(next,ws,0));
    assert(mobile_delivery::resolve(next,failed,7) < 0 && next.messages.len == 1);
    next.demo = false;
    assert(mobile_drafts::close(store,writer,next,1400));
    var other = chat_state::KChatState { .. };
    other.session = st.session;
    other.session.user_id.append("2");
    assert(mobile_drafts::start(store,writer,other,root[..]));
    assert(other.drafts.len == 0 && other.outbox.len == 0);
    assert(mobile_drafts::close(store,writer,other,1500));
}

fn test_mobile_history() {
    var st = chat_state::KChatState { .. };
    st.demo = true;
    st.session.active = true;
    st.nav = chat_state::NAV_CHATS;
    st.has_active_conv = true;
    st.active_target.append("peer");
    st.active_ch_type = 2;
    var m = chat_state::ChatMessage { conv_target: "peer", channel_type: 2, is_send: true, .. };
    m.msg_type.append(message::MSG_TEXT);
    m.text.append("Find Me");
    for i in 90 {
        m.msg_id.clear();
        m.msg_id.append(str("id",i));
        st.messages.push(m);
    }
    m.channel_type = 1;
    m.msg_id.append("other");
    st.messages.push(m);
    st.in_composer.append("未发送");
    assert(!chat_state::begin_text_edit(st,0));
    assert(st.in_composer[..] == "未发送");
    st.in_composer.clear();
    assert(!chat_state::begin_text_edit(st,90));
    assert(!chat_state::may_pin(2,0,true,false) && !chat_state::may_pin(1,0,true,true));
    assert(mobile_nav::may_manage_member(1,0,false,false));
    assert(!mobile_nav::may_manage_member(1,0,false,true));
    assert(!mobile_nav::may_manage_member(2,1,true,false));
    assert(!mobile_nav::may_manage_member(1,1,false,false));
    assert(mobile_nav::may_manage_member(2,1,false,true));
    var ws_pin = ws_client::WsClient { .. };
    st.group_role = 0;
    chat_state::pin_message(st,ws_pin,"id0","test");
    assert(st.top_msg_id.len == 0);
    st.group_role = 1;
    chat_state::pin_message(st,ws_pin,"id0","test");
    assert(st.top_msg_id[..] == "id0");
    assert(chat_state::begin_text_edit(st,0));
    chat_state::cancel_text_edit(st);
    assert(!st.has_editing && st.messages[0].text[..] == "Find Me");
    st.messages[0].quoted_id.append("quoted-id");
    st.messages[0].reply_preview.append("original quote");
    assert(chat_state::begin_text_edit(st,0));
    st.in_composer.append(" edited");
    var ws = ws_client::WsClient { .. };
    assert(chat_state::send_composer(st,ws));
    assert(st.top_msg_text[..] == "Find Me edited");
    chat_state::unpin_message(st,ws);
    assert(st.top_msg_id.len == 0);
    assert(find(st.messages[0].raw_content[..],"quoted-id") >= 0);
    chat_state::toggle_reaction(st, ws, "id0", "🧑🏻‍❤️‍💋‍🧑🏼");
    assert(st.reactions.len == 1 && st.reactions[0].emoji[..] == "🧑🏻‍❤️‍💋‍🧑🏼");
    chat_state::toggle_reaction(st, ws, "id0", "🧑🏻‍❤️‍💋‍🧑🏼");
    assert(st.reactions.len == 0);
    assert(st.messages[0].is_edited && !st.has_editing && st.messages.len == 91);
    var ui = mobile_theme::MobileUiState { w: 393, h: 852, scale: 3, .. };
    var fb = mobile_kmob::FrameBuilder { .. };
    var frame: u8[>..] = [];
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_SEARCH);
    ui.history_search = true;
    ui.kb_height = 300;
    st.in_search.append("find");
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    assert(ui.local_hits.len == 90 && ui.local_hits[0] == 89 && ui.list_scroll_max > 0);
    var found = false;
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_SEARCH_OPEN_HIT {
            assert(hz.y >= 98 && hz.y+hz.h <= 552);
            found = true;
        }
    }
    assert(found);
    assert(mobile_nav::history_scope(true,false,true) && mobile_nav::history_scope(false,true,true));
    assert(!mobile_nav::history_scope(false,false,true) && !mobile_nav::history_scope(true,false,false));
    var turns: i32 = 0;
    for i in 8 {
        turns = mobile_nav::rotate_photo(turns);
        assert(turns == (i+1)%4);
    }
    assert(mobile_nav::valid_photo_action(1,1) && mobile_nav::valid_photo_action(2,52428800));
    assert(mobile_nav::valid_photo_action(3,1024) && !mobile_nav::valid_photo_action(4,1024));
    assert(!mobile_nav::valid_photo_action(1,0) && !mobile_nav::valid_photo_action(3,52428801));
    assert(mobile_nav::can_export_photo(true,true,true,256));
    assert(!mobile_nav::can_export_photo(true,true,false,256) && !mobile_nav::can_export_photo(true,false,true,256));
    st.messages[1].msg_type.clear();
    st.messages[1].msg_type.append(message::MSG_FILE);
    st.messages[1].file_name.append("Find.pdf");
    st.messages[2].text.clear();
    st.messages[2].text.append("HTTPS://example.org/find");
    st.messages[3].msg_type.clear();
    st.messages[3].msg_type.append(message::MSG_IMG);
    st.messages[3].file_name.append("Find.png");
    st.messages[90].msg_type.clear();
    st.messages[90].msg_type.append(message::MSG_IMG);
    st.find_tab = 2;
    ui.list_scroll_y = 400;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    assert(ui.local_hits.len == 1 && ui.local_hits[0] == 1 && ui.list_scroll_y == 0);
    st.find_tab = 3;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    assert(ui.local_hits.len == 1 && ui.local_hits[0] == 2);
    st.find_tab = 1;
    st.in_search.clear();
    var older = st.messages[3];
    older.msg_id.clear(); older.msg_id.append("older");
    st.search_hits.push(older);
    st.rtl = true;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    assert(ui.local_hits.len == 1 && ui.local_hits[0] == 3);
    var tabs: i64 = 0;
    var local_x: i32 = -1;
    var older_x: i32 = -1;
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_HISTORY_TAB { tabs += 1; }
        if hz.action == mobile_theme::ACT_SEARCH_OPEN_HIT { local_x = hz.x; assert(hz.arg_i == 3); }
        if hz.action == mobile_theme::ACT_SEARCH_REMOTE { older_x = hz.x; assert(hz.arg_i == 0); }
    }
    assert(tabs == 4 && local_x > older_x && older_x > 0);
    st.finding = true;
    st.search_tag.append("obsolete");
    chat_state::invalidate_search(st);
    assert(st.search_hits.len == 0 && st.search_due > 0);
    chat_state::accept_search(st,"obsolete",1,"");
    assert(!st.search_error);
    st.finding = false;
    st.find_tab = 0;
    st.rtl = false;
    chat_state::invalidate_search(st);
    for i in 1..4 {
        st.messages[i].msg_type.clear(); st.messages[i].msg_type.append(message::MSG_TEXT);
        st.messages[i].file_name.clear();
        st.messages[i].text.clear(); st.messages[i].text.append("Find Me");
    }
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_CHAT);
    ui.kb_height = 0;
    st.located.append("id2");
    ui.jump_id = st.located;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    assert(ui.chat_scroll_y > 0 && ui.jump_id.len == 0);
    var latest = false;
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_SEARCH_LATEST { latest = true; }
    }
    assert(latest);
    ui.msg_menu_idx = 2;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    var editable = false;
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_MSG_EDIT && hz.arg_i == 2 { editable = true; }
    }
    assert(editable);
    var more = false;
    for hz in fb.hits { if hz.action == mobile_theme::ACT_REACTION_PICKER { more = true; } }
    assert(more);
    ui.confirm_action = mobile_theme::ACT_MSG_DELETE;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    var confirm_hit = mobile_kmob::HitZone { .. };
    assert(mobile_kmob::hit_test(fb,100,ui.h - 90,confirm_hit));
    assert(confirm_hit.action == mobile_theme::ACT_CONFIRM);
    assert(mobile_kmob::hit_test(fb,100,ui.h - 20,confirm_hit));
    assert(confirm_hit.action == mobile_theme::ACT_DISMISS_CONFIRM);
    ui.confirm_action = 0;
    ui.msg_menu_idx = -1;
    ui.emoji_sheet_open = true;
    ui.kb_height = 300;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    assert(ui.emoji_hits.len == emoji_catalog::COUNT && ui.emoji_scroll_max > 0);
    ui.emoji_page_scroll = ui.emoji_scroll_max;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    var last = false;
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_INSERT_EMOJI {
            assert(hz.y >= ui.emoji_grid_top && hz.y + hz.h <= ui.h - ui.kb_height);
            if hz.arg_i == emoji_catalog::COUNT - 1 { last = true; }
        }
    }
    assert(last);
    st.messages[2].is_recalled = true;
    assert(!chat_state::begin_text_edit(st,2));
    st.messages[3].is_send = false;
    assert(!chat_state::begin_text_edit(st,3));
    var long_text: u8[>..] = [];
    for i in 80 { long_text.append("中文"); }
    long_text.append("Needle");
    assert(chat_state::matches_ci(long_text[..],"needle"));
}

fn test_message_links() {
    // Preview truncation may land in the middle of a CJK character or emoji.
    let prefix = "https://example.com/";
    let path = "https://example.com/文😀";
    for i in 8 {
        let end = link_preview::utf8_safe_prefix(path,prefix.len+i);
        assert(end == prefix.len + (if i < 3 { 0 } else if i < 7 { 3 } else { 7 }));
    }
    let url = "https://github.com/kense-labs/kbrowser";
    let mixed = "先看 http://example.org/a(b)?q=1&n=2#top，然后看 https://example.com/test。";
    var a: i64 = 0;
    var b: i64 = 0;
    var target: u8[>..] = [];
    assert(chat_links::next_link(mixed,0,a,b));
    assert(mixed[a..b] == "http://example.org/a(b)?q=1&n=2#top");
    let next = b;
    assert(chat_links::next_link(mixed,next,a,b));
    assert(mixed[a..b] == "https://example.com/test");
    assert(!chat_links::at_offset(mixed,0,target));
    assert(!chat_links::at_offset("javascript:alert(1)",0,target));
    assert(!chat_links::at_offset("https://bad@example.com",0,target));
    assert(chat_links::at_offset("https://example.com/a(b)).",0,target));
    assert(target[..] == "https://example.com/a(b)");
    var st = chat_state::KChatState { .. };
    st.demo = true;
    st.session.active = true;
    st.has_active_conv = true;
    st.active_target.append("peer");
    st.active_ch_type = 1;
    var m = chat_state::ChatMessage { conv_target: "peer", msg_id: "one", .. };
    m.msg_type.append(message::MSG_TEXT);
    m.text.append(url);
    st.messages.push(m);
    m.is_send = true;
    m.msg_id.append("two");
    m.text.clear();
    m.text.append(mixed);
    st.messages.push(m);
    var ui = mobile_theme::MobileUiState { w: 393, h: 852, scale: 3, .. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_CHAT);
    var fb = mobile_kmob::FrameBuilder { .. };
    var frame: u8[>..] = [];
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    var links = 0;
    for hz in fb.hits {
        if hz.action != mobile_theme::ACT_OPEN_LINK { continue; }
        var top = mobile_kmob::HitZone { .. };
        assert(mobile_kmob::hit_test(fb,hz.x+hz.w/2,hz.y+hz.h/2,top));
        assert(top.action == mobile_theme::ACT_OPEN_LINK && top.long_action == mobile_theme::ACT_MSG_ACTION_MENU);
        assert(chat_links::at_offset(st.messages[top.arg_i].text[..],top.link_start,target));
        if links == 0 { assert(target[..] == url); }
        if links == 1 { assert(target[..] == "http://example.org/a(b)?q=1&n=2#top"); }
        if links == 2 { assert(target[..] == "https://example.com/test"); }
        links += 1;
    }
    assert(links == 3);
    ui.multi_select_mode = true;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    for hz in fb.hits { assert(hz.action != mobile_theme::ACT_OPEN_LINK); }
    ui.multi_select_mode = false;
    st.messages[0].is_recalled = true;
    st.messages[1].text.clear();
    st.messages[1].text.append("ordinary text");
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    for hz in fb.hits { assert(hz.action != mobile_theme::ACT_OPEN_LINK); }
}

fn add_seek_row(out: u8[>..]&, seq: i64, target: const u8[:], sender: const u8[:], raw: const u8[:], recalled: bool = false) {
    var row: u8[>..] = [];
    protocol::put_bytes(row,1,target);
    protocol::put_i32(row,2,2);
    protocol::put_bytes(row,3,if recalled { message::MSG_RECALL } else { message::MSG_TEXT });
    protocol::put_bytes(row,4,sender);
    protocol::put_bytes(row,5,str("row",seq));
    protocol::put_i64(row,6,seq);
    protocol::put_bytes(row,7,raw);
    protocol::put_bytes(out,1,row[..]);
}

fn test_mobile_dictation() {
    var st = chat_state::KChatState { has_active_conv:true,active_target:"group",active_ch_type:2,.. };
    st.session.active = true;
    st.session.user_id.append("me");
    st.nav = chat_state::NAV_CHATS;
    st.in_composer.append("Hello");
    var p = mobile_dictation::Pending { .. };
    assert(mobile_dictation::begin(p,st,4,100));
    let first = st.voice_serial;
    assert(mobile_dictation::begin(p,st,4,101));
    let second = st.voice_serial;
    assert(first != second && !mobile_dictation::finish(p,st,4,first,"stale",true,false,120));
    assert(mobile_dictation::finish(p,st,4,second,"world",true,false,122));
    assert(!mobile_dictation::finish(p,st,4,second,"world",true,false,123));
    assert(st.in_composer[..] == "Hello world" && p.original.len == 0 && st.drafts_dirty);
    for i in 9 {
        var copy = chat_state::KChatState { has_active_conv:true,active_target:"group",active_ch_type:2,.. };
        copy.session.active = true;
        copy.session.user_id.append("me");
        copy.nav = chat_state::NAV_CHATS;
        copy.in_composer.append("Hello world");
        assert(mobile_dictation::begin(p,copy,4,500));
        if i == 0 { copy.view_epoch += 1; }
        if i == 1 { copy.active_target.clear(); copy.active_target.append("elsewhere"); }
        if i == 2 { copy.editing_msg_id.append("edit"); }
        if i == 3 { copy.draft_cursor = 2; }
        if i == 4 { copy.in_composer.append("!"); }
        let text = if i == 4 { "Hello world!" } else { "Hello world" };
        assert(!mobile_dictation::finish(p,copy,if i == 5 { 5 } else { 4 },copy.voice_serial,
            "late",i != 6,i == 7,if i == 8 { 60500 } else { 600 }));
        assert(copy.in_composer[..] == text && p.original.len == 0);
    }
    assert(st.in_composer[..] == "Hello world");
    st.in_composer.append("!");
    st.draft_cursor = 6;
    st.draft_anchor = 11;
    assert(mobile_dictation::begin(p,st,4,1000));
    assert(mobile_dictation::finish(p,st,4,st.voice_serial,"你好",true,false,1010));
    assert(st.in_composer[..] == "Hello 你好!");
}

fn test_conversation_preview() {
    assert(mobile_ui_tabs::preview_width(16,true) == 0);
    assert(mobile_ui_tabs::preview_tag_width(35,80) == 35);
    let raw = "\r\n 预览\t👩‍💻\n中文\xe2\x80\xa9English long message with multiple lines that cannot fit in a narrow conversation list";
    let line = "预览 👩‍💻 中文 English long message with multiple lines that cannot fit in a narrow conversation list";
    for i in 3 {
        let rtl = i == 2;
        var st = chat_state::KChatState { zh:false, rtl:rtl, .. };
        st.session.active = true;
        st.ws_connected = true;
        var c = chat_state::ConversationItem { target_id:"one", title:"Preview test", sort_time:60000,
            unread_count:123, undisturb:i > 0, mentioned:i == 1, .. };
        c.preview.append(raw);
        st.conversations.push(c);
        if rtl {
            st.has_active_conv = true;
            st.active_target = "one";
            st.active_ch_type = 1;
            st.in_composer.append(raw);
        }
        var ui = mobile_theme::MobileUiState { w:320, h:640, scale:2, .. };
        mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_TABS);
        var fb = mobile_kmob::FrameBuilder { .. };
        var frame: u8[>..] = [];
        let _ = mobile_ui::render_frame(fb,st,ui,frame);
        var title = false;
        var stamp = false;
        var badge = false;
        var tag_x: i64 = -1;
        var tag_w: i64 = 0;
        var stamp_bottom: i64 = 0;
        var bodies = 0;
        for j in fb.op_cnt {
            let pos = (j as i64)*40;
            if read_u32_le(fb.ops_raw[..],pos) != 2 { continue; }
            let off = read_u16_le(fb.ops_raw[..],pos+36);
            let len = read_u16_le(fb.ops_raw[..],pos+38);
            let text = fb.txt_pool[off..off+len];
            let x = read_u32_le(fb.ops_raw[..],pos+4) as i64;
            let y = read_u32_le(fb.ops_raw[..],pos+8) as i64;
            let w = read_u32_le(fb.ops_raw[..],pos+12) as i64;
            let h = read_u32_le(fb.ops_raw[..],pos+16) as i64;
            // The bottom tab has a separate 16 pt total unread counter.
            if text == "99+" && h == 18 { badge = true; assert(x+w <= 76); }
            if text == "08:01" { stamp = true; stamp_bottom = y+h; }
            if text == "Preview test" {
                title = true;
                assert(if rtl { x >= 72 && x+w <= 244 } else { x >= 76 && x+w <= 248 });
            }
            if text == "[@You]" || text == "[Draft]" { tag_x = x; tag_w = w; }
            if text != line { continue; }
            bodies += 1;
            let flags = read_u16_le(fb.ops_raw[..],pos+32);
            assert((flags & mobile_kmob::TEXT_ELLIPSIS) != 0 && (flags & mobile_kmob::TEXT_MULTILINE) == 0);
            assert(stamp && y >= stamp_bottom && h == 19 && w > 0);
            assert(pos >= 40 && read_u32_le(fb.ops_raw[..],pos-40) == 3 && read_u32_le(fb.ops_raw[..],pos+40) == 4);
            assert(read_u32_le(fb.ops_raw[..],pos-36) == x && read_u32_le(fb.ops_raw[..],pos-28) == w);
            if i == 0 { assert(x == 76 && x+w <= 304 && tag_x < 0); }
            if i == 1 { assert(tag_x == 76 && x >= tag_x+tag_w && x+w <= 278); }
            if rtl { assert(x >= 42 && x+w <= tag_x && tag_x+tag_w == 244); }
        }
        assert(title && stamp && bodies == 1 && badge == (i == 0));
        assert(st.conversations[0].preview[..] == raw);
        if rtl { assert(st.in_composer[..] == raw); }
    }
}

fn test_unread_boundary() {
    var st = chat_state::KChatState { .. };
    var ws = ws_client::WsClient { .. };
    st.session.active = true;
    st.session.user_id.append("me");
    st.nav = chat_state::NAV_CHATS;
    st.window_focused = true;
    st.conversations.push(chat_state::ConversationItem { target_id:"group",channel_type:2,latest_id:"row111",unread_count:2,read_seq:4,.. });
    chat_state::select_conversation(st,ws,"group",2);
    var ui = mobile_theme::MobileUiState { w:393,h:852,scale:3,.. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_CHAT);
    mobile_ui_chat::enter_conversation(st,ui);
    assert(ui.unread.count == 2 && ui.unread.floor_seq == 4 && st.conversations[0].unread_count == 0);
    var wire: u8[>..] = [];
    for i in 50 { add_seek_row(wire,111-i,"group","me","{}"); }
    st.history_busy = true;
    chat_state::handle_query_ack(st,ws,str("recent:",st.view_epoch),0,wire[..]);
    assert(st.history_before == 62 && mobile_unread::resolve(ui.unread,st) < 0);
    var fb = mobile_kmob::FrameBuilder { .. };
    var frame: u8[>..] = [];
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    var chip = false;
    for h in fb.hits { if h.action == mobile_theme::ACT_FIRST_UNREAD { chip = true; } }
    assert(chip && find(frame[..],"chat_unread_divider") < 0);
    mobile_unread::toggle(ui.unread);
    assert(ui.unread.seeking);
    mobile_unread::toggle(ui.unread);
    assert(!ui.unread.seeking);
    st.messages.push(chat_state::ChatMessage { conv_target:"group",channel_type:2,msg_id:"later",msg_type:"kchat:text",msg_seq:112,.. });
    st.messages.push(chat_state::ChatMessage { conv_target:"other",channel_type:2,msg_id:"foreign",msg_seq:113,.. });
    wire.clear();
    for i in 50 { add_seek_row(wire,61-i,"group",if i == 0 { "peer" } else { "me" },"{}"); }
    st.history_busy = true;
    chat_state::handle_query_ack(st,ws,"unread:old",0,wire[..]);
    assert(st.history_busy && st.history_before == 62);
    chat_state::handle_query_ack(st,ws,str("unread:",st.view_epoch),0,wire[..]);
    assert(!st.messages[0].is_read && st.history_before == 12 && mobile_unread::resolve(ui.unread,st) < 0);
    wire.clear();
    add_seek_row(wire,11,"group","me","{}");
    add_seek_row(wire,10,"group","peer","{}",true);
    add_seek_row(wire,9,"group","peer","{}");
    add_seek_row(wire,4,"group","peer","{}");
    st.history_busy = true;
    chat_state::handle_query_ack(st,ws,str("unread:",st.view_epoch),0,wire[..]);
    assert(mobile_unread::resolve(ui.unread,st) == 1 && ui.unread.first[..] == "row9");
    assert(!st.messages[1].is_read && !st.messages[4+49].is_read);
    st.mention_seek.kind = 2;
    assert(mobile_unread::resolve(ui.unread,st) < 0);
    chat_state::stop_mention_seek(st,false);
    mobile_unread::toggle(ui.unread);
    mobile_unread::tick(ui.unread,st,ws,ui.jump_id);
    assert(ui.jump_id[..] == "row9" && ui.unread.visited && !ui.unread.seeking);
    st.rtl = true;
    let _ = mobile_ui::render_frame(fb,st,ui,frame);
    assert(ui.chat_scroll_y > 0 && find(frame[..],"chat_unread_divider") >= 0);
    st.messages[1].is_recalled = true;
    assert(mobile_unread::resolve(ui.unread,st) == 53 && ui.unread.first[..] == "row61");
    st.messages[53].msg_type.clear();
    st.messages[53].msg_type.append(message::MSG_SYS);
    assert(mobile_unread::resolve(ui.unread,st) == 104);
    assert(!mobile_unread::incoming(false,false,false,false,4,4,false));
    assert(!mobile_unread::incoming(false,false,false,true,7,4,false));
    assert(mobile_unread::may_page(50,4,100,1));
    assert(!mobile_unread::may_page(50,4,50,1) && !mobile_unread::may_page(50,4,100,0));
    assert(!mobile_unread::may_page(50,60,100,4));
    chat_state::select_conversation(st,ws,"other",2);
    mobile_ui_chat::enter_conversation(st,ui);
    assert(ui.unread.count == 0 && mobile_unread::resolve(ui.unread,st) < 0);
}

fn test_mention_history() {
    var st = chat_state::KChatState { .. };
    var ws = ws_client::WsClient { .. };
    st.session.active = true;
    st.session.user_id.append("me");
    st.nav = chat_state::NAV_CHATS;
    st.window_focused = true;
    st.active_ch_type = 2;
    st.has_active_conv = true;
    st.active_target.append("group");
    st.messages.push(chat_state::ChatMessage { conv_target:"group",channel_type:2,msg_seq:120,msg_id:"tail",.. });
    st.history_before = 120;
    st.read_pending = true;
    var wire: u8[>..] = [];
    protocol::put_i64(wire,7,10);
    var cv = protocol::ConversationPb { .. };
    protocol::decode_conversation(wire[..],cv);
    assert(cv.read_seq == 10);
    st.mention_seek = chat_state::MentionSeek { kind:2,read_seq:cv.read_seq,before:120,tag:"mention:1",.. };
    assert(!chat_state::viewing_latest(st) && !chat_state::resume_reads(st,ws));
    wire.clear();
    for i in 50 { add_seek_row(wire,119-i,"group","peer","{}",false); }
    chat_state::handle_query_ack(st,ws,"mention:old",0,wire[..]);
    assert(st.mention_seek.before == 120 && st.mention_seek.tag[..] == "mention:1");
    chat_state::handle_query_ack(st,ws,"mention:1",0,wire[..]);
    assert(st.mention_seek.before == 70 && st.history_before == 120 && st.messages.len == 1);
    let direct = "{\"mention_ids\":[\"me\"],\"text\":\"target\"}";
    wire.clear();
    add_seek_row(wire,70,"group","peer",direct);
    add_seek_row(wire,69,"other","peer",direct);
    add_seek_row(wire,68,"group","me",direct);
    add_seek_row(wire,67,"group","peer",direct,true);
    add_seek_row(wire,66,"group","peer","{\"mention_all\":true}");
    add_seek_row(wire,65,"group","peer",direct);
    add_seek_row(wire,64,"group","peer",direct);
    st.mention_seek.tag.append("mention:2");
    chat_state::handle_query_ack(st,ws,"mention:2",0,wire[..]);
    assert(st.located[..] == "row65" && st.jump_pending && st.context_gap && st.context_open && st.read_pending);
    assert(st.messages.len == 6 && st.messages[0].msg_id[..] == "row64" && st.messages[1].context_only);
    chat_state::reset_location(st);
    assert(!st.context_open && !st.context_gap && st.messages.len == 1 && st.messages[0].msg_id[..] == "tail");
    st.mention_seek = chat_state::MentionSeek { kind:2,before:70,read_seq:65,tag:"mention:3",.. };
    chat_state::handle_query_ack(st,ws,"mention:3",0,wire[..]);
    assert(st.mention_seek.kind == 0 && !st.jump_pending && st.messages.len == 1);
    st.mention_seek = chat_state::MentionSeek { kind:2,before:70,deadline:12000,tag:"mention:4",.. };
    mobile_mentions::tick(st,ws,11999);
    assert(st.mention_seek.tag.len > 0);
    mobile_mentions::tick(st,ws,12000);
    assert(st.mention_seek.tag.len == 0 && st.mention_seek.pages == 0 && st.mention_seek.before == 70);
    chat_state::handle_query_ack(st,ws,"mention:4",0,wire[..]);
    assert(st.messages.len == 1 && !st.jump_pending);
    var ui = mobile_theme::MobileUiState { w:320,h:568,scale:2,.. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_CHAT);
    var fb = mobile_kmob::FrameBuilder { .. };
    var frame: u8[>..] = [];
    for side in 2 {
        st.rtl = side == 1;
        let _ = mobile_ui::render_frame(fb,st,ui,frame);
        var more = false;
        for h in fb.hits { if h.action == mobile_theme::ACT_MORE_MENTIONS { more = true; assert(h.h >= 44 && h.x >= 0 && h.x+h.w <= 320); } }
        assert(more);
    }
    st.mention_seek.tag.append("mention:5");
    chat_state::handle_query_ack(st,ws,"mention:5",12001,wire[..]);
    assert(st.mention_seek.pages == 0 && st.mention_seek.before == 70);
    st.mention_seek.tag.append("mention:6");
    chat_state::select_conversation(st,ws,"next",2);
    chat_state::handle_query_ack(st,ws,"mention:6",0,wire[..]);
    assert(!st.jump_pending && st.mention_seek.kind == 0 && st.active_target[..] == "next");
}

fn test_inline_editor() {
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.session.user_id.append("me");
    st.active_ch_type = 2;
    st.has_active_conv = true;
    st.active_target.append("room");
    st.in_composer.append("A🚀:B");
    var composing: u8[..256] = "";
    var editor = mobile_editor::Session { .. };
    assert(mobile_editor::begin(editor,st,12,composing,"other") == 0);
    assert(mobile_editor::begin(editor,st,12,composing,"A🚀:B") == 1);
    assert(!mobile_editor::apply(editor,st,12,"1:2:5:7:A🚀:Bbad",false));
    assert(!mobile_editor::apply(editor,st,12,"1:1:5:7:A🚀:Xbad",false));
    assert(!mobile_editor::apply(editor,st,13,"1:1:5:7:A🚀:Bbad",false));
    assert(!mobile_editor::apply(editor,st,12,"1:1:5:7:",false));
    assert(!mobile_editor::apply(editor,st,12,"1:7:1:7:A🚀:B",false));
    assert(mobile_editor::apply(editor,st,12,"1:1:5:7:A🚀:B你好",false));
    assert(st.in_composer[..] == "A你好:B" && st.drafts_dirty && st.draft_cursor == 7);
    assert(!mobile_editor::apply(editor,st,12,"1:1:5:7:A🚀:B你好",false));
    assert(mobile_editor::apply(editor,st,12,"1:7:1:9:A你好:B",true));
    assert(mobile_editor::insert(st,"👩‍💻") && st.in_composer[..] == "A👩‍💻:B");
    assert(mobile_editor::erase(st,true) && st.in_composer[..] == "A:B");
    composing.append("中");
    assert(mobile_editor::begin(editor,st,12,composing,"A中:B") == 2 && composing.len == 0);
    assert(!mobile_editor::apply(editor,st,12,"1:4:4:6:A中:Bx",false));
    assert(mobile_editor::apply(editor,st,12,"2:4:4:6:A中:B@",false));
    st.group_members.push(api_client::UserItem { user_id:"peer",nickname:"Bob",.. });
    var picker = mobile_mentions::Picker { .. };
    assert(mobile_mentions::begin(picker,st,12) && mobile_mentions::choose(picker,st,12,0));
    assert(st.in_composer[..] == "A中@Bob :B" && st.mentions.len == 1 && st.mentions[0].start == 4);
    assert(mobile_editor::apply(editor,st,12,"2:0:1:11:A中@Bob :Bhey",false));
    assert(st.mentions.len == 1 && st.mentions[0].start == 6 && st.mentions[0].end == 10);
    assert(mobile_editor::apply(editor,st,12,"2:7:10:13:hey中@Bob :BSue",false));
    assert(st.mentions.len == 0 && st.in_composer[..] == "hey中@Sue :B");
    st.view_epoch += 1;
    assert(!mobile_editor::apply(editor,st,12,"2:0:0:13:hey中@Sue :Bq",false));
    assert(!mobile_editor::valid_change(2048,2,5,4) && mobile_editor::valid_change(2048,2,6,4));
    assert(mobile_editor::next_serial(2147483647) == 1);
}

fn test_mention_picker() {
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.session.user_id.append("me");
    st.active_ch_type = 2;
    st.has_active_conv = true;
    st.active_target.append("group");
    st.group_role = 0;
    var ui = mobile_theme::MobileUiState { w:320,h:568,scale:2,.. };
    mobile_nav::nav_reset(ui.nav,mobile_nav::SCREEN_MENTIONS);
    st.in_composer.append("hello@");
    assert(!mobile_mentions::begin(ui.picker,st,4));
    st.in_composer.clear();
    st.in_composer.append("请 @");
    st.group_members.push(api_client::UserItem { user_id:"me",nickname:"Myself",.. });
    st.group_members.push(api_client::UserItem { user_id:"first",nickname:"Name",display_name:"同名",.. });
    st.group_members.push(api_client::UserItem { user_id:"second",nickname:"Nick",display_name:"同名",.. });
    st.group_members.push(api_client::UserItem { user_id:"third",nickname:"all",.. });
    assert(mobile_mentions::begin(ui.picker,st,4) && ui.picker.rows.len == 3);
    assert(mobile_mentions::matches(ui.picker.rows[1],"同名") && mobile_mentions::matches(ui.picker.rows[1],"NICK"));
    assert(!mobile_mentions::matches(ui.picker.rows[0],"second"));
    assert(!mobile_mentions::choose(ui.picker,st,4,-1) && !mobile_mentions::choose(ui.picker,st,5,0));
    var fb = mobile_kmob::FrameBuilder { .. };
    var data: u8[>..] = [];
    ui.picker.query.append("SECOND");
    for side in 2 {
        st.rtl = side == 1;
        ui.kb_height = 270;
        let _ = mobile_ui::render_frame(fb,st,ui,data);
        var found = false;
        for h in fb.hits {
            if h.action == mobile_theme::ACT_PICK_MENTION {
                assert(!found && h.arg_i == 1 && h.y+h.h <= 298 && h.h == 64);
                found = true;
            }
        }
        assert(found);
    }
    let saved = st.group_members[1];
    st.group_members[1] = st.group_members[2];
    st.group_members[2] = saved;
    assert(mobile_mentions::choose(ui.picker,st,4,1));
    assert(st.in_composer[..] == "请 @同名 " && st.mentions.len == 1 && st.mentions[0].user_id[..] == "second");
    assert(!mobile_mentions::choose(ui.picker,st,4,1));
    var root: u8[>..] = [];
    assert(os::create_temp_dir("mention-test",root));
    defer { let _ = os::remove_dir_all(root[..]); }
    var snapshot = preferences::SavedDrafts { .. };
    chat_state::export_drafts(st,snapshot);
    assert(snapshot.mentions.len == 1 && preferences::save_drafts(root[..],snapshot));
    assert(preferences::load_drafts(root[..],snapshot));
    st.mentions.clear();
    chat_state::import_drafts(st,snapshot);
    chat_state::restore_draft(st);
    assert(st.mentions.len == 1 && st.mentions[0].user_id[..] == "second");
    var ws = ws_client::WsClient { .. };
    assert(chat_state::send_composer(st,ws));
    assert(st.outbox.len == 1 && chat_state::mentions_kind(st.outbox[0].msg_content[..],"second") == 2);
    assert(!chat_state::mentions_user(st.outbox[0].msg_content[..],"first"));
    assert(st.mentions.len == 0);
    st.in_composer.append("@");
    st.group_role = 2;
    assert(mobile_mentions::begin(ui.picker,st,4));
    assert(mobile_mentions::choose(ui.picker,st,4,2));
    assert(st.in_composer[..] == "@all " && !chat_state::broadcast_token(st,"@all"));
    assert(chat_state::replace_draft(st,2,3,"x") && st.mentions.len == 0);
    st.in_composer.clear();
    st.in_composer.append("@");
    assert(mobile_mentions::begin(ui.picker,st,4));
    assert(mobile_mentions::choose(ui.picker,st,4,-1));
    assert(chat_state::send_composer(st,ws));
    assert(chat_state::mentions_kind(st.outbox[1].msg_content[..],"second") == 1);
    st.messages[0].is_send = false;
    st.messages[0].msg_id.append("incoming");
    st.session.user_id.clear();
    st.session.user_id.append("second");
    assert(mobile_mentions::latest(st,true) == 0);
    st.messages[0].is_recalled = true;
    assert(mobile_mentions::latest(st,true) < 0);
    assert(mobile_mentions::is_wallet("0x0123456789abcdef0123456789ABCDEF01234567"));
    assert(!mobile_mentions::is_wallet("me") && !mobile_mentions::is_wallet("0x0123456789abcdef0123456789ABCDEF0123456z"));
}

fn test_mobile_wallet_scope() {
    let server = "https://wallet.example.test";
    let org = "100001";
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("mobile-scope-",dir));
    defer { let _ = os::remove_dir_all(dir[..]); }
    var legacy: u8[>..] = [];
    var native: u8[>..] = [];
    var resolved: u8[>..] = [];
    device_vault::scope_id(server,org,"android",legacy);
    device_vault::scope_id(server,org,"ios",native);
    assert(native[..] != legacy[..]);
    assert(!device_vault::local_scope(dir[..],server,org,"ios",resolved) && resolved[..] == native[..]);
    var key: u8[>..] = [];
    defer secure_zero(key[..]);
    assert(device_vault::load_key(dir[..],legacy[..],"test-password",true,key));
    assert(device_vault::local_scope(dir[..],server,org,"ios",resolved) && resolved[..] == legacy[..]);
    assert(!device_vault::exists(dir[..],server,"100002","ios"));
    assert(!device_vault::exists(dir[..],server,org,"desktop"));
    var backup: u8[>..] = [];
    assert(device_vault::export_backup(dir[..],server,org,"ios",backup));
    var restored_dir: u8[>..] = [];
    assert(os::create_temp_dir("mobile-restore-",restored_dir));
    defer { let _ = os::remove_dir_all(restored_dir[..]); }
    assert(!device_vault::import_backup(restored_dir[..],server,"100002","ios",backup[..],"test-password"));
    assert(device_vault::import_backup(restored_dir[..],server,org,"ios",backup[..],"test-password"));
    assert(device_vault::local_scope(restored_dir[..],server,org,"ios",resolved) && resolved[..] == legacy[..]);
    var restored: u8[>..] = [];
    defer secure_zero(restored[..]);
    assert(device_vault::load_key(restored_dir[..],resolved[..],"test-password",false,restored));
    assert(restored[..] == key[..]);
    assert(!device_vault::use_legacy_scope(true,true,true));
    assert(!device_vault::use_legacy_scope(false,false,true));
    var w = async_net::Worker { started:true,.. };
    w.req_ch = channel::open<async_net::NetReq>(1);
    defer channel::release<async_net::NetReq>(w.req_ch);
    assert(async_net::request_wallet_poll(w,server,"kchat","challenge","test","device","ios"));
    let request, ok = channel::try_recv<async_net::NetReq>(w.req_ch);
    assert(ok > 0 && request.payload[..] == "ios" && request.arg3[..] == "device");
    channel::close<async_net::NetReq>(w.req_ch);
}

fn test_mobile_nickname() {
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.session.user_id = "me";
    st.session.nickname = "old";
    st.session.server_url = "https://example.test";
    st.session.app_key = "kchat";
    st.session.authorization = "test";
    var change = mobile_profile::NicknameChange { .. };
    var w = async_net::Worker { .. };
    st.in_nick = "  new  ";
    mobile_profile::submit(change,st,w);
    assert(change.seq == 0 && st.session.nickname[..] == "old" && st.in_nick[..] == "  new  ");
    w.auth_seq = 4;
    w.req_ch = channel::open<async_net::NetReq>(1);
    defer channel::release<async_net::NetReq>(w.req_ch);
    w.started = true;
    st.in_nick = "  ";
    mobile_profile::submit(change,st,w);
    assert(change.seq == 0 && w.nickname_seq == 0);
    assert(mobile_profile::valid_size(64) && !mobile_profile::valid_size(65));
    st.in_nick = "  new  ";
    mobile_profile::submit(change,st,w);
    mobile_profile::submit(change,st,w);
    assert(change.seq == 1 && w.nickname_seq == 1 && st.session.nickname[..] == "old");
    let req, status = channel::try_recv<async_net::NetReq>(w.req_ch);
    assert(status > 0 && req.kind == async_net::REQ_NICKNAME && req.arg1[..] == "new" && req.auth_seq == 4);
    var reply = async_net::NetResp { auth_seq:4,kind:async_net::RESP_NICKNAME,seq:1,ok:true,.. };
    assert(!mobile_profile::receive(change,st,4,reply));
    reply.done = true;
    assert(!mobile_profile::receive(change,st,5,reply));
    st.session.user_id = "other";
    assert(!mobile_profile::receive(change,st,4,reply));
    st.session.user_id = "me";
    reply.ok = false;
    assert(!mobile_profile::receive(change,st,4,reply));
    assert(st.session.nickname[..] == "old" && change.seq == 0 && st.in_nick[..] == "  new  ");
    mobile_profile::submit(change,st,w);
    assert(change.seq == 2);
    reply.ok = true;
    assert(!mobile_profile::receive(change,st,4,reply));
    reply.seq = 2;
    st.in_nick = "newer";
    assert(mobile_profile::receive(change,st,4,reply));
    assert(st.session.nickname[..] == "new" && change.seq == 0 && st.in_nick[..] == "newer");
    assert(!mobile_profile::receive(change,st,4,reply));
    channel::close<async_net::NetReq>(w.req_ch);
}

fn test_mobile_qr() {
    var fb = mobile_kmob::FrameBuilder { .. };
    var ui = mobile_theme::MobileUiState { .. };
    // Reference checksums of symbols independently decoded from --qr-rgba
    // with Apple's Core Image QR detector, including both capacity boundaries.
    let lengths: i64[4] = [11,65,66,128];
    let checksums: i64[4] = [215401430,912243626,187827133,608313283];
    for i in 4 {
        var uid: u8[>..] = [];
        if i == 0 { uid.append("kABC123def4"); }
        else { uid.resize(lengths[i],if i == 1 { 120 } else if i == 2 { 121 } else { 90 }); }
        mobile_kmob::reset(fb,224,224,1,false,0xffffffff,0,0);
        assert(mobile_theme::draw_qr_card_matrix(fb,ui,0,0,224,uid[..]));
        assert(ui.qr_side == (if i < 2 { 33 } else { 45 }));
        assert(ui.qr_modules.len == ui.qr_side * ui.qr_side && ui.qr_owner[..] == uid[..]);
        var checksum: i64 = 0;
        for cell in ui.qr_modules {
            assert(cell <= 1);
            checksum = (checksum * 131 + cell) % 1000000007;
        }
        assert(checksum == checksums[i]);
        let margin = if i < 2 { 29 } else { 22 };
        assert(fb.op_cnt > 100 && fb.op_cnt < 1024 && fb.ops_raw.len == fb.op_cnt * 40);
        for op in fb.op_cnt {
            if op == 0 { continue; }
            let offset: i64 = op * 40;
            let x = read_u32_le(fb.ops_raw[..],offset+4) as i64;
            let y = read_u32_le(fb.ops_raw[..],offset+8) as i64;
            let w = read_u32_le(fb.ops_raw[..],offset+12) as i64;
            let h = read_u32_le(fb.ops_raw[..],offset+16) as i64;
            assert(x >= margin && y >= margin && x+w <= 224-margin && y+h <= 224-margin);
            assert(h > 0 && w % h == 0 && margin >= h*4);
        }
    }
    assert(!mobile_theme::draw_qr_card_matrix(fb,ui,0,0,224,"invalid/id"));
    assert(ui.qr_owner.len == 0 && ui.qr_modules.len == 0 && ui.qr_side == 0);
    assert(!mobile_qr::valid_id("") && !mobile_qr::valid_id("..") && !mobile_qr::valid_id("id#fragment"));
    var oversized: u8[>..] = []; oversized.resize(129,90);
    assert(!mobile_qr::valid_id(oversized[..]));
}

fn test_wallet_password_fields() {
    assert(mobile_theme::ACT_WALLET_EXPORT > mobile_theme::ACT_TAB_BASE + 2);
    assert(mobile_theme::ACT_WALLET_IMPORT > mobile_theme::ACT_TAB_BASE + 2);
    let fields: i32[19] = [
        mobile_theme::MFLD_NONE, mobile_theme::MFLD_COMPOSER, mobile_theme::MFLD_SERVER_URL,
        mobile_theme::MFLD_SEARCH, mobile_theme::MFLD_USER_FIND,
        mobile_theme::MFLD_GROUP_NAME, mobile_theme::MFLD_ZHIPU_KEY, mobile_theme::MFLD_EMOJI_SEARCH,
        mobile_theme::MFLD_MY_NICK, mobile_theme::MFLD_GRP_ANNOUNCE, mobile_theme::MFLD_GRP_NICK,
        mobile_theme::MFLD_GREET, mobile_theme::MFLD_CONTACT_REMARK, mobile_theme::MFLD_GROUP_TITLE,
        mobile_theme::MFLD_FEEDBACK, mobile_theme::MFLD_MENTION, mobile_theme::MFLD_MEMBER_SEARCH,
        mobile_theme::MFLD_WALLET, mobile_theme::MFLD_CONFIRM,
    ];
    for i in fields.len {
        for j in fields.len {
            if i != j { assert(fields[i] != fields[j]); }
        }
    }
    assert(mobile_theme::is_wallet_field(mobile_theme::MFLD_WALLET));
    assert(mobile_theme::is_wallet_field(mobile_theme::MFLD_CONFIRM));
    assert(!mobile_theme::is_wallet_field(mobile_theme::MFLD_GROUP_TITLE));

    var st = chat_state::KChatState { .. };
    st.device_form = true;
    st.device_setup = true;
    var ui = mobile_theme::MobileUiState { w: 411, h: 914, scale: 3, safe_top: 40, safe_bottom: 24, intro_active: false, .. };
    var fb = mobile_kmob::FrameBuilder { .. };
    var out: u8[>..] = [];
    st.device_form = false;
    ui.recovering = true;
    ui.recovery_waiting = true;
    assert(mobile_ui::render_frame(fb, st, ui, out) > 32);
    var retry = false;
    var manual = false;
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_RETRY_SESSION { retry = true; }
        if hz.action == mobile_theme::ACT_LOGIN_WALLET { manual = true; }
    }
    assert(retry && manual);
    ui.recovering = false;
    ui.recovery_waiting = false;
    st.device_form = true;
    assert(mobile_ui::render_frame(fb, st, ui, out) > 32);
    var found_w = false; var found_c = false;
    var wx: i32 = 0; var wy: i32 = 0; var cx: i32 = 0; var cy: i32 = 0;
    for hz in fb.hits {
        if hz.action == mobile_theme::ACT_FOCUS_FIELD && hz.arg_i == mobile_theme::MFLD_WALLET {
            found_w = true; wx = hz.x + hz.w / 2; wy = hz.y + hz.h / 2;
        }
        if hz.action == mobile_theme::ACT_FOCUS_FIELD && hz.arg_i == mobile_theme::MFLD_CONFIRM {
            found_c = true; cx = hz.x + hz.w / 2; cy = hz.y + hz.h / 2;
        }
    }
    assert(found_w && found_c && wy < cy);
    var hit1 = mobile_kmob::HitZone { .. };
    var hit2 = mobile_kmob::HitZone { .. };
    assert(mobile_kmob::hit_test(fb, wx, wy, hit1) && hit1.action == mobile_theme::ACT_FOCUS_FIELD && hit1.arg_i == mobile_theme::MFLD_WALLET);
    assert(mobile_kmob::hit_test(fb, cx, cy, hit2) && hit2.action == mobile_theme::ACT_FOCUS_FIELD && hit2.arg_i == mobile_theme::MFLD_CONFIRM);
    st.device_setup = false;
    ui.wallet_backup = "encrypted";
    assert(mobile_ui::render_frame(fb,st,ui,out) > 32);
    assert(find(out[..],"wallet_password") >= 0 && find(out[..],"wallet_confirm") < 0 && find(out[..],"wallet_export") < 0);
    ui.wallet_import_seq = 1;
    assert(mobile_ui::render_frame(fb,st,ui,out) > 32);
    assert(find(out[..],"wallet_password") < 0 && find(out[..],"wallet_back") < 0);
}

// Rasterize the actual KMOB drawing stream, independent of the encoder's
// internal grid. The platform reader gets raw pixels, including the quiet zone.
fn write_login_rgba(payload: const u8[:]) {
    var grid: u8[>..] = [];
    let side = mobile_qr::encode_payload(payload, grid);
    assert(side == 33 || side == 45);
    let quiet: i64 = 4;
    let scale: i64 = 6;
    let dim = (side + quiet * 2) * scale;
    var pixels: u8[>..] = [];
    for y in 318 {
        if y >= dim { break; }
        for x in 318 {
            if x >= dim { break; }
            let mx = x / scale - quiet;
            let my = y / scale - quiet;
            var dark = false;
            if mx >= 0 && my >= 0 && mx < side && my < side { dark = grid[my * side + mx] != 0; }
            let v: u8 = if dark { 0 } else { 255 };
            pixels.push(v); pixels.push(v); pixels.push(v); pixels.push(255);
        }
    }
    write_stdout(pixels[..]);
}

fn write_qr_rgba(uid: const u8[:]) {
    var ui = mobile_theme::MobileUiState { .. };
    var fb = mobile_kmob::FrameBuilder { .. };
    mobile_kmob::reset(fb,224,224,1,false,0xffffffff,0,0);
    assert(mobile_theme::draw_qr_card_matrix(fb,ui,0,0,224,uid));
    var pixels: u8[>..] = [];
    pixels.resize(224*224*4,0);
    let raw = fb.ops_raw[..];
    assert(raw.len == fb.op_cnt * 40);
    for op in fb.op_cnt {
        let p: i64 = op * 40;
        assert(read_u32_le(raw,p) == 1 && read_u32_le(raw,p+20) == 0 && raw[p+24] == 255);
        let x = read_u32_le(raw,p+4) as i64;
        let y = read_u32_le(raw,p+8) as i64;
        let w = read_u32_le(raw,p+12) as i64;
        let h = read_u32_le(raw,p+16) as i64;
        assert(x+w <= 224 && y+h <= 224);
        for r in h {
            for c in w {
                let pos = ((y+r)*224 + x+c)*4;
                for k in 4 { pixels[pos+k] = raw[p+27-k]; }
            }
        }
    }
    write_stdout(pixels[..]);
}

fn main() {
    var route: u8[>..] = [];
    chat_state::resolve_ws_target("http://10.0.2.2:9000", "127.0.0.1:9000", false, route);
    assert(route[..] == "http://10.0.2.2:9000");
    chat_state::resolve_ws_target("http://localhost:8800", "127.0.0.1:9000", true, route);
    assert(route[..] == "127.0.0.1:9000");
    chat_state::resolve_ws_target("https://chat.example", "ws://localhost:9000", true, route);
    assert(route[..] == "https://chat.example");
    chat_state::resolve_ws_target("https://chat.example", "wss://im.example:9443", true, route);
    assert(route[..] == "wss://im.example:9443");
    chat_state::resolve_ws_target("https://chat.example", "localhost:9443", true, route);
    assert(route[..] == "localhost:9443");
    if arg_count() == 3 {
        var mode: u8[>..] = []; arg(1,mode);
        if mode[..] == "--qr-rgba" {
            var uid: u8[>..] = []; arg(2,uid);
            write_qr_rgba(uid[..]);
            return;
        }
        if mode[..] == "--qr-login" {
            var payload: u8[>..] = []; arg(2,payload);
            write_login_rgba(payload[..]);
            return;
        }
    }
    push_registration_test::run();
    mobile_recovery_test::run();
    test_mobile_qr();
    mobile_qr_login_test::check_origin();
    test_mobile_nickname();
    test_mobile_wallet_scope();
    test_inline_editor();
    test_mention_picker();
    test_mobile_dictation();
    test_conversation_preview();
    test_unread_boundary();
    test_mention_history();
    test_message_links();
    test_mobile_store();
    test_mobile_logout();
    test_mobile_history();
    test_nav_and_new_contracts();
    test_emoji_catalog_search();
    test_trade_chart();
    test_message_symbols();
    test_attachment_draft();
    test_chat_removal();
    test_contacts();
    test_devices();
    test_group_editor();
    test_speech_limit();
    test_member_changes();
    test_group_management();
    test_feedback();
    test_document_actions();
    test_individual_forward();
    test_mobile_visibility();
    test_mobile_reconnect();
    test_gateway_migration_ports();
    test_ws_dial_error_surface();
    test_android_text_input();
    test_chat_layout_and_gestures();
    test_lru();
    test_inbox_sync();
    test_inbox_filters();
    test_appearance();
    test_all_mobile_screens_and_rtl();
    test_android_release_updater_and_voice_m4a();
    test_motion_engine_and_midframes();
    test_contact_remark_sync_and_chat_skeleton();
    test_ios_iloader_compliance_and_updater();
    test_wallet_password_fields();
    write_stdout("mobile_test: ALL PASS (chat, contacts, settings, GPU motion, voice, remark sync, Android/iOS updater, RTL)\n");
}
