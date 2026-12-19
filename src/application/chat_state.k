// KChat Client Application Layer: State Machine & Use-Case Orchestration (Zero UI Framework Dependencies).

namespace chat_state;

import std;
import json;
import time;
import src.domain.json_codec;
import src.domain.protocol;
import src.domain.message;
import src.infrastructure.api_client;
import src.infrastructure.ws_client;

// Navigation sections
const NAV_CHATS:     i32 = 0;
const NAV_CONTACTS:  i32 = 1;
const NAV_WORKSPACE: i32 = 2;
const NAV_SETTINGS:  i32 = 3;

// Conversation filters
const FILTER_ALL:    i32 = 0;
const FILTER_UNREAD: i32 = 1;
const FILTER_GROUPS: i32 = 2;
const FILTER_PINNED: i32 = 3;

// Contacts tabs
const TAB_FRIENDS: i32 = 0;
const TAB_GROUPS:  i32 = 1;
const TAB_SEARCH:  i32 = 2;

// Auth mode
const AUTH_LOGIN:    i32 = 0;
const AUTH_REGISTER: i32 = 1;

// Modal kinds
const MODAL_NONE:        i32 = 0;
const MODAL_CREATE_GRP:  i32 = 1;
const MODAL_FORWARD:     i32 = 2;
const MODAL_READ_DETAIL: i32 = 3;
const MODAL_RTC_CALL:    i32 = 4;
const MODAL_CMD_PALETTE: i32 = 5;
const MODAL_CREATE_TAG:  i32 = 6;

// Bounded copy helpers
fn set64(dst: u8[..64]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 64 { 64 } else { src.len };
    dst.append(src[..n]);
}

fn set128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 128 { 128 } else { src.len };
    dst.append(src[..n]);
}

fn set256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 256 { 256 } else { src.len };
    dst.append(src[..n]);
}

fn set512(dst: u8[..512]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 512 { 512 } else { src.len };
    dst.append(src[..n]);
}

fn set4096(dst: u8[..4096]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 4096 { 4096 } else { src.len };
    dst.append(src[..n]);
}

struct Session {
    active:        bool      = false,
    server_url:    u8[..512] = "",
    org_id:        u8[..64]  = "",
    app_key:       u8[..128] = "",
    ws_host:       u8[..256] = "",
    user_id:       u8[..128] = "",
    nickname:      u8[..128] = "",
    avatar:        u8[..512] = "",
    authorization: u8[..512] = "",
    kchat_token:      u8[..512] = "",
    ws_session_id: u8[..128] = "",
}

struct ConversationItem {
    target_id:    u8[..128] = "",
    channel_type: i32       = 1,
    title:        u8[..128] = "",
    preview:      u8[..256] = "",
    sort_time:    i64       = 0,
    unread_count: i64       = 0,
    is_top:       bool      = false,
    undisturb:    bool      = false,
    unread_tag:   bool      = false,
    member_count: i32       = 0,
    is_mute:      bool      = false,
}

struct ChatMessage {
    conv_target:   u8[..128]  = "",
    channel_type:  i32        = 1,
    msg_id:        u8[..128]  = "",
    client_uid:    u8[..128]  = "",
    sender_id:     u8[..128]  = "",
    sender_name:   u8[..128]  = "",
    msg_type:      u8[..64]   = "",
    raw_content:   u8[..4096] = "",
    text:          u8[..1024] = "",
    reply_preview: u8[..256]  = "",
    file_name:     u8[..128]  = "",
    file_url:      u8[..512]  = "",
    file_size:     i64        = 0,
    msg_time:      i64        = 0,
    msg_seq:       i64        = 0,
    is_send:       bool       = false,
    is_read:       bool       = false,
    read_count:    i32        = 0,
    member_count:  i32        = 0,
    is_recalled:   bool       = false,
    is_edited:     bool       = false,
}

struct ReactionEntry {
    msg_id:  u8[..128] = "",
    emoji:   u8[..32]  = "",
    user_id: u8[..128] = "",
}

struct OnlineEntry {
    user_id: u8[..128] = "",
    online:  bool      = false,
}

struct RtcRoomView {
    active:    bool      = false,
    room_id:   u8[..128] = "",
    room_type: i32       = 0,
    peer_name: u8[..128] = "",
}

root struct KChatState {
    // Session & navigation
    session:         Session = Session { .. },
    nav:             i32     = NAV_CHATS,
    conv_filter:     i32     = FILTER_ALL,
    contacts_tab:    i32     = TAB_FRIENDS,
    auth_mode:       i32     = AUTH_LOGIN,
    modal:           i32     = MODAL_NONE,
    inspector_open:  bool    = false,

    // Appearance & preferences
    dark:            bool    = false,
    accent:          i32     = message::ACCENT_BLUE,
    zh:              bool    = true,
    reduced_motion:  bool    = false,
    show_server_cfg: bool    = false,
    show_password:   bool    = false,
    brand_tab:       i32     = 0,
    gateway_online:  i32     = 0, // 0=unchecked, 1=online, -1=offline

    // Live WS status
    ws_connected:    bool      = false,
    ws_status_text:  u8[..128] = "未连接",
    toast_text:      u8[..256] = "",
    auth_error:      u8[..256] = "",
    server_status:   u8[..128] = "",

    // Auth / form inputs (mirrors editors for headless + native parity)
    in_server:       u8[..256]  = "http://127.0.0.1:9000",
    in_org:          u8[..64]   = "100001",
    in_account:      u8[..128]  = "",
    in_password:     u8[..128]  = "",
    in_confirm:      u8[..128]  = "",
    in_composer:     u8[..2048] = "",
    in_search:       u8[..128]  = "",
    in_user_search:  u8[..128]  = "",
    in_group_name:   u8[..128]  = "",
    in_tag_name:     u8[..128]  = "",
    in_nick:         u8[..128]  = "",
    in_avatar:       u8[..512]  = "",
    in_old_pass:     u8[..128]  = "",
    in_new_pass:     u8[..128]  = "",
    in_feedback:     u8[..512]  = "",
    in_announcement: u8[..512]  = "",
    in_cmd:          u8[..128]  = "",

    // Field validation messages
    err_server:      u8[..128] = "",
    err_org:         u8[..128] = "",
    err_account:     u8[..128] = "",
    err_password:    u8[..128] = "",
    err_confirm:     u8[..128] = "",
    err_modal:       u8[..128] = "",
    err_pass_change: u8[..128] = "",
    err_profile:     u8[..128] = "",
    err_feedback:    u8[..128] = "",

    // Active conversation & message state
    has_active_conv: bool      = false,
    active_target:   u8[..128] = "",
    active_ch_type:  i32       = 1,
    active_title:    u8[..128] = "",

    // Reply / Edit / Forward / TopMsg / ReadDetail / RTC
    has_reply:       bool      = false,
    reply_msg_id:    u8[..128] = "",
    reply_preview:   u8[..256] = "",
    has_editing:     bool      = false,
    editing_msg_id:  u8[..128] = "",
    fwd_msg_type:    u8[..64]  = "",
    fwd_raw_content: u8[..4096] = "",
    fwd_preview:     u8[..256] = "",
    top_msg_text:    u8[..256] = "",
    rtc_room:        RtcRoomView = RtcRoomView { .. },
    rtc_members:     protocol::RtcMemberPb[>..] = [],
    read_detail_cnt: i32       = 0,
    read_detail_mem: i32       = 0,
    read_users:      protocol::UserInfoPb[>..] = [],
    unread_users:    protocol::UserInfoPb[>..] = [],

    // Active group info
    group_announce:  u8[..512] = "",
    group_members:   api_client::UserItem[>..] = [],

    // Collections
    conversations:   ConversationItem[>..] = [],
    messages:        ChatMessage[>..]      = [],
    reactions:       ReactionEntry[>..]    = [],
    friends:         api_client::UserItem[>..]    = [],
    groups:          api_client::GroupItem[>..]   = [],
    search_results:  api_client::UserItem[>..]    = [],
    online_entries:  OnlineEntry[>..]      = [],
    favorites:       protocol::FavoriteMsgPb[>..] = [],
    user_tags:       protocol::ConverTagPb[>..]  = [],
    mini_apps:       api_client::MiniAppItem[>..] = [],
    active_tag:      u8[..64]              = "",

    client_seq:      i64                   = 1,
}

// ---- Payload & formatting helpers ----

fn format_time_short(ms: i64, out: u8[>..]&) {
    out.clear();
    if ms <= 0 { return; }
    let sec = ms / 1000;
    let dt = time::unix_to_utc(sec);
    let h = (dt.hour as i64 + 8) % 24; // UTC+8 display
    out.push(('0' + (h / 10)) as! u8);
    out.push(('0' + (h % 10)) as! u8);
    out.push(':');
    out.push(('0' + ((dt.minute as i64) / 10)) as! u8);
    out.push(('0' + ((dt.minute as i64) % 10)) as! u8);
}

fn down_msg_to_chat(dm: const protocol::DownMsgPb&, my_uid: const u8[:], out: ChatMessage&) {
    out = ChatMessage {
        channel_type: dm.channel_type,
        msg_time:     dm.msg_time,
        msg_seq:      dm.msg_seq,
        is_send:      dm.is_send || (my_uid.len > 0 && dm.sender_id[..] == my_uid),
        is_read:      dm.is_read,
        read_count:   dm.read_count,
        member_count: dm.member_count,
        is_recalled:  dm.msg_type[..] == message::MSG_RECALL,
        is_edited:    (dm.flags & 8) != 0,
        ..
    };
    set128(out.conv_target, dm.target_id[..]);
    set128(out.msg_id, dm.msg_id[..]);
    set128(out.client_uid, dm.client_uid[..]);
    set128(out.sender_id, dm.sender_id[..]);
    if dm.sender_name.len > 0 {
        set128(out.sender_name, dm.sender_name[..]);
    } else {
        set128(out.sender_name, dm.sender_id[..]);
    }
    set64(out.msg_type, dm.msg_type[..]);
    set4096(out.raw_content, dm.msg_content[..]);

    var preview: u8[>..] = [];
    message::parse_message_preview(dm.msg_type[..], dm.msg_content[..], preview);
    let tlen = if preview.len > 1024 { 1024 } else { preview.len };
    out.text.clear();
    out.text.append(preview[..tlen]);

    var tmp: u8[>..] = [];
    if json_codec::body_str(dm.msg_content[..], "reply_preview", tmp) && tmp.len > 0 {
        set256(out.reply_preview, tmp[..]);
    }
    if dm.msg_type[..] == message::MSG_IMG || dm.msg_type[..] == message::MSG_FILE {
        if json_codec::body_str(dm.msg_content[..], "name", tmp) { set128(out.file_name, tmp[..]); }
        if json_codec::body_str(dm.msg_content[..], "url", tmp) { set512(out.file_url, tmp[..]); }
        out.file_size = json_codec::body_i64(dm.msg_content[..], "size", 0);
    }
}

// ---- Validation & helpers ----

fn notify_toast(st: KChatState&, msg: const u8[:]) {
    set256(st.toast_text, msg);
}

fn make_api(st: const KChatState&) -> api_client::ApiClient {
    return api_client::make_client(st.session.server_url[..], st.session.app_key[..], st.session.authorization[..]);
}

fn total_unread(st: const KChatState&) -> i64 {
    var sum: i64 = 0;
    for c in st.conversations {
        if !c.undisturb { sum += c.unread_count; }
    }
    return sum;
}

fn is_user_online(st: const KChatState&, uid: const u8[:]) -> bool {
    for e in st.online_entries {
        if e.user_id[..] == uid { return e.online; }
    }
    return false;
}

fn set_user_online(st: KChatState&, uid: const u8[:], online: bool) {
    for i in st.online_entries.len {
        if st.online_entries[i].user_id[..] == uid {
            st.online_entries[i].online = online;
            return;
        }
    }
    var e = OnlineEntry { online: online, .. };
    set128(e.user_id, uid);
    st.online_entries.push(e);
}

fn is_valid_account_chars(acc: const u8[:]) -> bool {
    for b in acc {
        let ok = (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') ||
                 (b >= '0' && b <= '9') || b == '_' || b == '-' || b == '.' || b == '@';
        if !ok { return false; }
    }
    return true;
}

fn password_strength(pwd: const u8[:]) -> i32 {
    if pwd.len < 4 { return 0; }
    var has_lo = false;
    var has_up = false;
    var has_num = false;
    var has_sym = false;
    for b in pwd {
        if b >= 'a' && b <= 'z' { has_lo = true; }
        else if b >= 'A' && b <= 'Z' { has_up = true; }
        else if b >= '0' && b <= '9' { has_num = true; }
        else { has_sym = true; }
    }
    var score: i32 = 1;
    if pwd.len >= 8 && ((has_lo && has_num) || (has_up && has_lo)) { score = 2; }
    if pwd.len >= 10 && has_num && (has_up || has_sym) { score = 3; }
    return score;
}

fn validate_account_field(st: KChatState&) -> bool {
    st.err_account.clear();
    let acc = trim(st.in_account[..]);
    if acc.len < 2 {
        set128(st.err_account, message::tr(st.zh, "Account min 2 chars", "账号至少需要 2 位字符"));
        return false;
    }
    if acc.len > 32 {
        set128(st.err_account, message::tr(st.zh, "Account max 32 chars", "账号最多 32 位字符"));
        return false;
    }
    if !is_valid_account_chars(acc) {
        set128(st.err_account, message::tr(st.zh, "Only letters, digits, _ - . @ allowed", "仅支持字母、数字及 _ - . @"));
        return false;
    }
    return true;
}

fn validate_password_field(st: KChatState&) -> bool {
    st.err_password.clear();
    if st.in_password.len < 4 {
        set128(st.err_password, message::tr(st.zh, "Password min 4 chars", "密码至少需要 4 位字符"));
        return false;
    }
    return true;
}

fn validate_confirm_field(st: KChatState&) -> bool {
    st.err_confirm.clear();
    if st.auth_mode == AUTH_REGISTER && st.in_confirm[..] != st.in_password[..] {
        set128(st.err_confirm, message::tr(st.zh, "Passwords do not match", "两次输入的密码不一致"));
        return false;
    }
    return true;
}

fn validate_server_field(st: KChatState&) -> bool {
    st.err_server.clear();
    let srv = trim(st.in_server[..]);
    if srv.len == 0 {
        set128(st.err_server, message::tr(st.zh, "Gateway URL is required", "请输入 kfik 网关地址"));
        return false;
    }
    if !starts_with(srv, "http://") && !starts_with(srv, "https://") {
        set128(st.err_server, message::tr(st.zh, "Must start with http:// or https://", "需以 http:// 或 https:// 开头"));
        return false;
    }
    return true;
}

fn validate_org_field(st: KChatState&) -> bool {
    st.err_org.clear();
    let org = trim(st.in_org[..]);
    if org.len == 0 {
        set128(st.err_org, message::tr(st.zh, "Org ID is required", "请输入组织号"));
        return false;
    }
    return true;
}

fn validate_auth_form(st: KChatState&) -> bool {
    st.auth_error.clear();
    let ok_srv = validate_server_field(st);
    let ok_org = validate_org_field(st);
    let ok_acc = validate_account_field(st);
    let ok_pwd = validate_password_field(st);
    let ok_cfm = validate_confirm_field(st);
    return ok_srv && ok_org && ok_acc && ok_pwd && ok_cfm;
}

fn check_server_health(st: KChatState&) -> bool {
    var err: u8[>..] = [];
    if api_client::health_check(trim(st.in_server[..]), err) {
        st.gateway_online = 1;
        set128(st.server_status, message::tr(st.zh, "kfik Gateway Online (:9000)", "kfik 网关已连通 (:9000)"));
        return true;
    }
    st.gateway_online = -1;
    set128(st.server_status, message::tr(st.zh, "Gateway unreachable (start kact dev)", "网关未响应，请先运行 kact dev"));
    return false;
}

// ---- Auth & Bootstrap ----

fn refresh_http_data(st: KChatState&) {
    if !st.session.active { return; }
    let c = make_api(st);
    var err: u8[>..] = [];
    let _ = api_client::list_friends(c, st.friends, err);
    let _ = api_client::list_my_groups(c, st.groups, err);
    let _ = api_client::list_applications(c, st.mini_apps, err);

    if st.friends.len > 0 {
        var uids: api_client::StrItem[>..] = [];
        for f in st.friends { uids.push(api_client::make_str_item(f.user_id[..])); }
        var onl: api_client::OnlineItem[>..] = [];
        if api_client::query_online_status(c, uids[..], onl, err) {
            for o in onl { set_user_online(st, o.user_id[..], o.is_online); }
        }
    }
}

fn refresh_ws_bootstrap(st: KChatState&, wsc: ws_client::WsClient&) {
    var q: u8[>..] = [];
    protocol::enc_qry_convers(100, q);
    let _ = ws_client::query(wsc, "qry_convers", "qry_convers", "", q[..]);
    protocol::enc_qry_favorites(50, q);
    let _ = ws_client::query(wsc, "qry_favs", "qry_favorite_msgs", "", q[..]);
    let _ = ws_client::query(wsc, "qry_tags", "qry_user_conver_tags", "", "");
    for f in st.friends {
        protocol::enc_user_id_one(f.user_id[..], q);
        let _ = ws_client::query(wsc, "sub_st", "sub_user_status", "", q[..]);
    }
}

fn submit_auth(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    if !validate_auth_form(st) { return false; }
    let srv = trim(st.in_server[..]);
    let org = trim(st.in_org[..]);
    let acc = trim(st.in_account[..]);
    let pwd = st.in_password[..];

    var setting = api_client::ServerSetting { .. };
    var err: u8[>..] = [];
    if !api_client::resolve_org(srv, org, setting, err) {
        set256(st.auth_error, err[..]);
        return false;
    }

    let base_api = api_client::make_client(srv, setting.app_key[..], "");
    var auth = api_client::AuthResult { .. };
    let ok = if st.auth_mode == AUTH_REGISTER {
        api_client::register(base_api, acc, pwd, auth, err)
    } else {
        api_client::login(base_api, acc, pwd, auth, err)
    };
    if !ok {
        set256(st.auth_error, err[..]);
        return false;
    }

    var ws_host: u8[>..] = [];
    var nav_servers: api_client::StrItem[>..] = [];
    let authed_api = api_client::make_client(srv, setting.app_key[..], auth.authorization[..]);
    if api_client::navigator_servers(authed_api, auth.kchat_token[..], nav_servers, err) && nav_servers.len > 0 {
        ws_host.append(nav_servers[0].val[..]);
    } else if setting.ws_servers.len > 0 {
        ws_host.append(setting.ws_servers[0].val[..]);
    } else {
        ws_host.append(srv);
    }

    st.session = Session { active: true, .. };
    set512(st.session.server_url, srv);
    set64(st.session.org_id, org);
    set128(st.session.app_key, setting.app_key[..]);
    set256(st.session.ws_host, ws_host[..]);
    set128(st.session.user_id, auth.user_id[..]);
    set128(st.session.nickname, if auth.nickname.len > 0 { auth.nickname[..] } else { auth.user_id[..] });
    set512(st.session.avatar, auth.avatar[..]);
    set512(st.session.authorization, auth.authorization[..]);
    set512(st.session.kchat_token, auth.kchat_token[..]);

    set128(st.in_nick, st.session.nickname[..]);
    set512(st.in_avatar, st.session.avatar[..]);
    st.nav = NAV_CHATS;
    st.auth_error.clear();

    refresh_http_data(st);

    var dev_id: u8[>..] = [];
    dev_id.append("kchat-k-");
    dev_id.append(auth.user_id[..]);
    if !ws_client::connect(wsc, st.session.ws_host[..], st.session.app_key[..], st.session.kchat_token[..], dev_id[..], err) {
        set128(st.ws_status_text, err[..]);
        notify_toast(st, err[..]);
    } else {
        set128(st.ws_status_text, message::tr(st.zh, "Connecting…", "连接中…"));
    }
    return true;
}

fn logout(st: KChatState&, wsc: ws_client::WsClient&) {
    ws_client::disconnect(wsc);
    st.session = Session { .. };
    st.ws_connected = false;
    set128(st.ws_status_text, message::tr(st.zh, "Disconnected", "未连接"));
    st.conversations.clear();
    st.messages.clear();
    st.reactions.clear();
    st.friends.clear();
    st.groups.clear();
    st.favorites.clear();
    st.user_tags.clear();
    st.has_active_conv = false;
    st.modal = MODAL_NONE;
    st.inspector_open = false;
}

// ---- Conversations & Messages ----

fn sort_conversations(st: KChatState&) {
    // Insertion sort: pinned first, then newest sort_time descending.
    let n = st.conversations.len;
    var i: i64 = 1;
    while i < n {
        let cur = st.conversations[i];
        var j = i - 1;
        while j >= 0 {
            let prev = st.conversations[j];
            let swap_needed = (cur.is_top && !prev.is_top) ||
                              (cur.is_top == prev.is_top && cur.sort_time > prev.sort_time);
            if !swap_needed { break; }
            st.conversations[j + 1] = prev;
            j -= 1;
        }
        st.conversations[j + 1] = cur;
        i += 1;
    }
}

fn load_conversation_details(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32) {
    var q: u8[>..] = [];
    var tag: u8[>..] = [];
    tag.append("hismsgs:");
    tag.append(target_id);
    protocol::enc_qry_hismsgs(target_id, ch_type, 0, 50, q);
    let _ = ws_client::query(wsc, tag[..], "qry_hismsgs", "", q[..]);

    protocol::enc_conver_action(target_id, ch_type, false, false, q);
    let _ = ws_client::query(wsc, "clear_unread", "clear_unread", "", q[..]);

    protocol::enc_top_msg(target_id, ch_type, "", q);
    let _ = ws_client::query(wsc, "get_top_msg", "get_top_msg", "", q[..]);

    st.group_announce.clear();
    st.group_members.clear();
    if ch_type == 2 && st.session.active {
        let c = make_api(st);
        var err: u8[>..] = [];
        var ann: u8[>..] = [];
        if api_client::get_group_announcement(c, target_id, ann, err) {
            set512(st.group_announce, ann[..]);
            set512(st.in_announcement, ann[..]);
        }
        let _ = api_client::list_group_members(c, target_id, st.group_members, err);
    }
}

fn select_conversation(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32) {
    st.has_active_conv = true;
    set128(st.active_target, target_id);
    st.active_ch_type = ch_type;
    st.top_msg_text.clear();
    st.has_reply = false;
    st.has_editing = false;

    set128(st.active_title, target_id);
    for i in st.conversations.len {
        if st.conversations[i].target_id[..] == target_id && st.conversations[i].channel_type == ch_type {
            set128(st.active_title, st.conversations[i].title[..]);
            st.conversations[i].unread_count = 0;
            st.conversations[i].unread_tag = false;
            break;
        }
    }
    load_conversation_details(st, wsc, target_id, ch_type);
}

fn open_or_create_conversation(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32, title: const u8[:]) {
    var found = false;
    for c in st.conversations {
        if c.target_id[..] == target_id && c.channel_type == ch_type { found = true; break; }
    }
    if !found {
        var ci = ConversationItem {
            channel_type: ch_type,
            sort_time:    ws_client::now_ms(),
            ..
        };
        set128(ci.target_id, target_id);
        set128(ci.title, if title.len > 0 { title } else { target_id });
        st.conversations.push(ci);
        sort_conversations(st);
        var q: u8[>..] = [];
        protocol::enc_add_conver(target_id, ch_type, q);
        let _ = ws_client::query(wsc, "add_conver", "add_conver", "", q[..]);
    }
    st.nav = NAV_CHATS;
    select_conversation(st, wsc, target_id, ch_type);
}

fn publish_message(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32,
                   msg_type: const u8[:], raw_content: const u8[:]) -> bool {
    let topic = if ch_type == 2 { "g_msg" } else { "p_msg" };
    var cuid: u8[>..] = [];
    cuid.append("kc-");
    format(cuid, st.client_seq);
    cuid.push('-');
    format(cuid, ws_client::now_ms());
    st.client_seq += 1;

    var m = ChatMessage {
        channel_type: ch_type,
        msg_time:     ws_client::now_ms(),
        is_send:      true,
        ..
    };
    set128(m.conv_target, target_id);
    set128(m.client_uid, cuid[..]);
    if !wsc.connected { set128(m.msg_id, cuid[..]); }
    set128(m.sender_id, st.session.user_id[..]);
    set128(m.sender_name, if st.session.nickname.len > 0 { st.session.nickname[..] } else { st.session.user_id[..] });
    set64(m.msg_type, msg_type);
    set4096(m.raw_content, raw_content);
    var preview: u8[>..] = [];
    message::parse_message_preview(msg_type, raw_content, preview);
    let tlen = if preview.len > 1024 { 1024 } else { preview.len };
    m.text.append(preview[..tlen]);
    if st.has_reply { set256(m.reply_preview, st.reply_preview[..]); }
    st.messages.push(m);

    // Update conversation preview
    for i in st.conversations.len {
        if st.conversations[i].target_id[..] == target_id && st.conversations[i].channel_type == ch_type {
            set256(st.conversations[i].preview, preview[..]);
            st.conversations[i].sort_time = m.msg_time;
            break;
        }
    }
    sort_conversations(st);

    return ws_client::publish(wsc, topic, target_id, msg_type, raw_content, 3, cuid[..]);
}

fn send_composer(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    if !st.has_active_conv { return false; }
    let txt = trim(st.in_composer[..]);
    if txt.len == 0 { return false; }

    var payload: u8[>..] = [];
    let mention_all = find(txt, "@所有人") >= 0 || find(txt, "@all") >= 0;
    message::build_text_payload(txt, st.has_reply, st.reply_msg_id[..], st.reply_preview[..], mention_all, payload);

    if st.has_editing && st.editing_msg_id.len > 0 {
        var q: u8[>..] = [];
        protocol::enc_modify_msg(st.editing_msg_id[..], message::MSG_TEXT, payload[..], q);
        let _ = ws_client::query(wsc, "modify_msg", "modify_msg", "", q[..]);
        for i in st.messages.len {
            if st.messages[i].msg_id[..] == st.editing_msg_id[..] {
                st.messages[i].text.clear();
                let tl = if txt.len > 1024 { 1024 } else { txt.len };
                st.messages[i].text.append(txt[..tl]);
                set4096(st.messages[i].raw_content, payload[..]);
                st.messages[i].is_edited = true;
            }
        }
        st.has_editing = false;
        st.editing_msg_id.clear();
        st.in_composer.clear();
        notify_toast(st, message::tr(st.zh, "Message edited", "消息已编辑"));
        return true;
    }

    let ok = publish_message(st, wsc, st.active_target[..], st.active_ch_type, message::MSG_TEXT, payload[..]);
    st.has_reply = false;
    st.reply_msg_id.clear();
    st.reply_preview.clear();
    st.in_composer.clear();
    return ok;
}

fn recall_message(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:]) {
    if msg_id.len == 0 { return; }
    var q: u8[>..] = [];
    protocol::enc_recall_msg(msg_id, q);
    let _ = ws_client::query(wsc, "recall", "recall_msg", "", q[..]);
    for i in st.messages.len {
        if st.messages[i].msg_id[..] == msg_id { st.messages[i].is_recalled = true; }
    }
    notify_toast(st, message::tr(st.zh, "Message recalled", "消息已撤回"));
}

fn delete_message(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:]) {
    if msg_id.len == 0 { return; }
    var q: u8[>..] = [];
    protocol::enc_del_msg(msg_id, q);
    let _ = ws_client::query(wsc, "del_msg", "del_msg", "", q[..]);
    var dst: i64 = 0;
    for i in st.messages.len {
        if st.messages[i].msg_id[..] != msg_id {
            if dst != i { st.messages[dst] = st.messages[i]; }
            dst += 1;
        }
    }
    st.messages.resize(dst, ChatMessage { .. });
    notify_toast(st, message::tr(st.zh, "Message deleted", "消息已删除"));
}

fn toggle_reaction(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:], emoji: const u8[:]) {
    if msg_id.len == 0 { return; }
    let uid = st.session.user_id[..];
    var found: i64 = -1;
    for i in st.reactions.len {
        if st.reactions[i].msg_id[..] == msg_id && st.reactions[i].emoji[..] == emoji && st.reactions[i].user_id[..] == uid {
            found = i;
            break;
        }
    }
    var q: u8[>..] = [];
    protocol::enc_msg_ext(msg_id, emoji, emoji, q);
    if found >= 0 {
        let _ = ws_client::query(wsc, "del_ext", "del_msg_exset", "", q[..]);
        let last = st.reactions.len - 1;
        if found != last { st.reactions[found] = st.reactions[last]; }
        st.reactions.resize(last, ReactionEntry { .. });
    } else {
        let _ = ws_client::query(wsc, "set_ext", "msg_exset", "", q[..]);
        var r = ReactionEntry { .. };
        set128(r.msg_id, msg_id);
        let el = if emoji.len > 32 { 32 } else { emoji.len };
        r.emoji.append(emoji[..el]);
        set128(r.user_id, uid);
        st.reactions.push(r);
    }
}

fn pin_message(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:], preview: const u8[:]) {
    if !st.has_active_conv || msg_id.len == 0 { return; }
    var q: u8[>..] = [];
    protocol::enc_top_msg(st.active_target[..], st.active_ch_type, msg_id, q);
    let _ = ws_client::query(wsc, "set_top", "set_top_msg", "", q[..]);
    set256(st.top_msg_text, preview);
    notify_toast(st, message::tr(st.zh, "Pinned to conversation", "已置顶该消息"));
}

fn count_reactions(st: const KChatState&, msg_id: const u8[:]) -> i64 {
    if msg_id.len == 0 { return 0; }
    var n: i64 = 0;
    for r in st.reactions {
        if r.msg_id[..] == msg_id { n += 1; }
    }
    return n;
}

fn user_reacted(st: const KChatState&, msg_id: const u8[:]) -> bool {
    if msg_id.len == 0 { return false; }
    for r in st.reactions {
        if r.msg_id[..] == msg_id && r.user_id[..] == st.session.user_id[..] { return true; }
    }
    return false;
}

fn active_conv_muted(st: const KChatState&) -> bool {
    if !st.has_active_conv { return false; }
    for c in st.conversations {
        if c.target_id[..] == st.active_target[..] && c.channel_type == st.active_ch_type {
            return c.is_mute;
        }
    }
    return false;
}

fn active_conv_pinned(st: const KChatState&) -> bool {
    if !st.has_active_conv { return false; }
    for c in st.conversations {
        if c.target_id[..] == st.active_target[..] && c.channel_type == st.active_ch_type {
            return c.is_top;
        }
    }
    return false;
}

fn favorite_message(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:]) {
    if msg_id.len == 0 { return; }
    var q: u8[>..] = [];
    protocol::enc_favorite_msg(msg_id, q);
    let _ = ws_client::query(wsc, "add_fav", "add_favorite_msgs", "", q[..]);
    var exists = false;
    for f in st.favorites {
        if f.msg.msg_id[..] == msg_id { exists = true; break; }
    }
    if !exists {
        for m in st.messages {
            if m.msg_id[..] == msg_id {
                var fav = protocol::FavoriteMsgPb { created_time: ws_client::now_ms(), .. };
                set128(fav.msg.msg_id, m.msg_id[..]);
                set128(fav.msg.sender_id, m.sender_name[..]);
                set64(fav.msg.msg_type, m.msg_type[..]);
                if m.raw_content.len > 0 {
                    set4096(fav.msg.msg_content, m.raw_content[..]);
                } else {
                    var pl: u8[>..] = [];
                    message::build_text_payload(m.text[..], false, "", "", false, pl);
                    set4096(fav.msg.msg_content, pl[..]);
                }
                st.favorites.push(fav);
                break;
            }
        }
    }
    notify_toast(st, message::tr(st.zh, "Saved to Favorites", "已收藏消息"));
}

fn toggle_conv_top(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32) {
    for i in st.conversations.len {
        if st.conversations[i].target_id[..] == target_id && st.conversations[i].channel_type == ch_type {
            st.conversations[i].is_top = !st.conversations[i].is_top;
            var q: u8[>..] = [];
            protocol::enc_conver_action(target_id, ch_type, true, st.conversations[i].is_top, q);
            let _ = ws_client::query(wsc, "top_convers", "top_convers", "", q[..]);
            sort_conversations(st);
            return;
        }
    }
}

fn toggle_conv_mute(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32) {
    for i in st.conversations.len {
        if st.conversations[i].target_id[..] == target_id && st.conversations[i].channel_type == ch_type {
            st.conversations[i].undisturb = !st.conversations[i].undisturb;
            var q: u8[>..] = [];
            protocol::enc_undisturb(target_id, ch_type, st.conversations[i].undisturb, q);
            let _ = ws_client::query(wsc, "undisturb", "undisturb_convers", "", q[..]);
            return;
        }
    }
}

fn start_rtc_call(st: KChatState&, wsc: ws_client::WsClient&, room_type: i32) {
    if !st.has_active_conv { return; }
    var rid: u8[>..] = [];
    rid.append("rtc-");
    format(rid, ws_client::now_ms());
    var q: u8[>..] = [];
    protocol::enc_rtc_req(room_type, rid[..], "", q);
    var tag: u8[>..] = [];
    tag.append("rtc_create:");
    tag.append(rid[..]);
    let _ = ws_client::query(wsc, tag[..], "rtc_create", rid[..], q[..]);

    if st.active_ch_type == 1 {
        protocol::enc_rtc_req(room_type, rid[..], st.active_target[..], q);
        let _ = ws_client::query(wsc, "rtc_invite", "rtc_invite", rid[..], q[..]);
    }
    st.rtc_room = RtcRoomView { active: true, room_type: room_type, .. };
    set128(st.rtc_room.room_id, rid[..]);
    set128(st.rtc_room.peer_name, st.active_title[..]);
    st.rtc_members.clear();
    var self_m = protocol::RtcMemberPb { state: 2, .. };
    protocol::set_s128(self_m.user_id, st.session.user_id[..]);
    protocol::set_s128(self_m.nickname, st.session.nickname[..]);
    st.rtc_members.push(self_m);
    st.modal = MODAL_RTC_CALL;
}

fn hangup_rtc_call(st: KChatState&, wsc: ws_client::WsClient&) {
    if st.rtc_room.active && st.rtc_room.room_id.len > 0 {
        let _ = ws_client::query(wsc, "rtc_hangup", "rtc_hangup", st.rtc_room.room_id[..], "");
    }
    st.rtc_room = RtcRoomView { .. };
    st.rtc_members.clear();
    if st.modal == MODAL_RTC_CALL { st.modal = MODAL_NONE; }
    notify_toast(st, message::tr(st.zh, "Call ended", "已挂断通话"));
}

// ---- WS Event Ingestion ----

fn handle_query_ack(st: KChatState&, wsc: ws_client::WsClient&, tag: const u8[:], code: i32, data: const u8[:]) {
    if code != 0 { return; }
    if tag == "qry_convers" {
        var list: protocol::ConversationPb[>..] = [];
        protocol::decode_conversations_list(data, list);
        st.conversations.clear();
        for c in list {
            var ci = ConversationItem {
                channel_type: c.channel_type,
                sort_time:    c.sort_time,
                unread_count: c.unread_count,
                is_top:       c.is_top,
                undisturb:    c.undisturb,
                unread_tag:   c.unread_tag,
                member_count: c.member_count,
                is_mute:      c.is_mute,
                ..
            };
            set128(ci.target_id, c.target_id[..]);
            set128(ci.title, c.title[..]);
            var prev: u8[>..] = [];
            message::parse_message_preview(c.latest_type[..], c.latest_content[..], prev);
            set256(ci.preview, prev[..]);
            st.conversations.push(ci);
        }
        sort_conversations(st);
        if !st.has_active_conv && st.conversations.len > 0 {
            let tid = st.conversations[0].target_id;
            let ct = st.conversations[0].channel_type;
            select_conversation(st, wsc, tid[..], ct);
        }
    } else if starts_with(tag, "hismsgs:") {
        let tid = tag[8..];
        var dms: protocol::DownMsgPb[>..] = [];
        protocol::decode_down_msgs_list(data, dms);
        // Remove existing messages for this conversation and replace with server history.
        var keep: i64 = 0;
        for i in st.messages.len {
            if st.messages[i].conv_target[..] != tid || st.messages[i].channel_type != st.active_ch_type {
                if keep != i { st.messages[keep] = st.messages[i]; }
                keep += 1;
            }
        }
        st.messages.resize(keep, ChatMessage { .. });
        for dm in dms {
            var cm = ChatMessage { .. };
            down_msg_to_chat(dm, st.session.user_id[..], cm);
            set128(cm.conv_target, tid);
            st.messages.push(cm);
            if cm.msg_id.len > 0 {
                var q: u8[>..] = [];
                protocol::enc_qry_msg_exset_one(cm.msg_id[..], q);
                let _ = ws_client::query(wsc, "qry_exset", "qry_msg_exset", "", q[..]);
            }
        }
    } else if tag == "qry_exset" {
        var items: protocol::MsgExtItemPb[>..] = [];
        protocol::decode_msg_exset_resp(data, items);
        for it in items {
            var exists = false;
            for r in st.reactions {
                if r.msg_id[..] == it.msg_id[..] && r.emoji[..] == it.key[..] && r.user_id[..] == it.user_id[..] {
                    exists = true;
                    break;
                }
            }
            if !exists {
                var r = ReactionEntry { .. };
                set128(r.msg_id, it.msg_id[..]);
                let el = if it.key.len > 32 { 32 } else { it.key.len };
                r.emoji.append(it.key[..el]);
                set128(r.user_id, it.user_id[..]);
                st.reactions.push(r);
            }
        }
    } else if tag == "qry_favs" {
        protocol::decode_favorite_msgs(data, st.favorites);
    } else if tag == "qry_tags" {
        protocol::decode_conver_tags(data, st.user_tags);
    } else if tag == "get_top_msg" {
        var top_dm = protocol::DownMsgPb { .. };
        if protocol::decode_top_msg(data, top_dm) {
            var prev: u8[>..] = [];
            message::parse_message_preview(top_dm.msg_type[..], top_dm.msg_content[..], prev);
            set256(st.top_msg_text, prev[..]);
        }
    } else if starts_with(tag, "readdet:") {
        var rd = protocol::ReadDetailPb { .. };
        protocol::decode_read_detail(data, rd);
        st.read_detail_cnt = rd.read_count;
        st.read_detail_mem = rd.member_count;
        st.read_users.clear();
        for u in rd.read_users { st.read_users.push(u); }
        st.unread_users.clear();
        for u in rd.unread_users { st.unread_users.push(u); }
        st.modal = MODAL_READ_DETAIL;
    } else if starts_with(tag, "rtc_create:") {
        let rid = tag[11..];
        let _ = ws_client::query(wsc, "rtc_qry", "rtc_qry", rid, "");
    } else if tag == "rtc_qry" {
        var rpb = protocol::RtcRoomPb { .. };
        protocol::decode_rtc_room(data, rpb);
        st.rtc_members.clear();
        for m in rpb.members { st.rtc_members.push(m); }
    }
}

fn handle_ws_event(st: KChatState&, wsc: ws_client::WsClient&, ev: const ws_client::WsEvent&) {
    if ev.kind == ws_client::EV_CONNECTED {
        st.ws_connected = true;
        set128(st.ws_status_text, message::tr(st.zh, "Connected", "已连接"));
        set128(st.session.ws_session_id, ev.session[..]);
        refresh_ws_bootstrap(st, wsc);
        if st.has_active_conv {
            load_conversation_details(st, wsc, st.active_target[..], st.active_ch_type);
        }
    } else if ev.kind == ws_client::EV_DISCONNECTED {
        st.ws_connected = false;
        var s: u8[>..] = [];
        s.append(message::tr(st.zh, "Disconnected: ", "已断开: "));
        s.append(ev.reason[..]);
        set128(st.ws_status_text, s[..]);
    } else if ev.kind == ws_client::EV_ONLINE_STATUS {
        set_user_online(st, ev.user_id[..], ev.online);
    } else if ev.kind == ws_client::EV_PUBLISH_ACK {
        if ev.code != 0 {
            var hint: u8[>..] = [];
            if ev.code == 12007 { hint.append("消息触发敏感词拦截 (12007)"); }
            else if ev.code == 12005 { hint.append("已被对方拉黑 (12005)"); }
            else if ev.code == 12010 { hint.append("已被全局禁言 (12010)"); }
            else if ev.code == 13003 { hint.append("群组已开启禁言 (13003)"); }
            else { hint.append("发送失败 ["); format(hint, ev.code); hint.push(']'); }
            notify_toast(st, hint[..]);
            var keep: i64 = 0;
            for i in st.messages.len {
                if st.messages[i].client_uid[..] != ev.client_uid[..] {
                    if keep != i { st.messages[keep] = st.messages[i]; }
                    keep += 1;
                }
            }
            st.messages.resize(keep, ChatMessage { .. });
        } else {
            for i in st.messages.len {
                if st.messages[i].client_uid[..] == ev.client_uid[..] {
                    set128(st.messages[i].msg_id, ev.msg_id[..]);
                    st.messages[i].msg_seq = ev.msg_seq;
                    st.messages[i].msg_time = ev.timestamp;
                }
            }
            var q: u8[>..] = [];
            protocol::enc_qry_convers(100, q);
            let _ = ws_client::query(wsc, "qry_convers", "qry_convers", "", q[..]);
        }
    } else if ev.kind == ws_client::EV_INCOMING_MSG {
        var cm = ChatMessage { .. };
        down_msg_to_chat(ev.down_msg, st.session.user_id[..], cm);
        let is_active = st.has_active_conv &&
                        st.active_target[..] == cm.conv_target[..] &&
                        st.active_ch_type == cm.channel_type;

        var updated = false;
        for i in st.messages.len {
            let same_id = cm.msg_id.len > 0 && st.messages[i].msg_id[..] == cm.msg_id[..];
            let same_cuid = cm.client_uid.len > 0 && st.messages[i].client_uid[..] == cm.client_uid[..];
            if same_id || same_cuid {
                st.messages[i] = cm;
                updated = true;
                break;
            }
        }
        if !updated { st.messages.push(cm); }

        var conv_found = false;
        for i in st.conversations.len {
            if st.conversations[i].target_id[..] == cm.conv_target[..] && st.conversations[i].channel_type == cm.channel_type {
                set256(st.conversations[i].preview, cm.text[..]);
                st.conversations[i].sort_time = cm.msg_time;
                if !is_active && !cm.is_send { st.conversations[i].unread_count += 1; }
                conv_found = true;
                break;
            }
        }
        if !conv_found {
            var ci = ConversationItem {
                channel_type: cm.channel_type,
                sort_time:    cm.msg_time,
                unread_count: if is_active || cm.is_send { 0 } else { 1 },
                member_count: cm.member_count,
                ..
            };
            set128(ci.target_id, cm.conv_target[..]);
            if cm.channel_type == 2 && ev.down_msg.group_name.len > 0 {
                set128(ci.title, ev.down_msg.group_name[..]);
            } else if ev.down_msg.target_name.len > 0 {
                set128(ci.title, ev.down_msg.target_name[..]);
            } else {
                set128(ci.title, cm.sender_name[..]);
            }
            set256(ci.preview, cm.text[..]);
            st.conversations.push(ci);
        }
        sort_conversations(st);

        if is_active && !cm.is_send && cm.msg_id.len > 0 {
            var q: u8[>..] = [];
            protocol::enc_mark_read_one(cm.msg_id[..], q);
            let _ = ws_client::query(wsc, "mark_read", "mark_read", "", q[..]);
            protocol::enc_conver_action(cm.conv_target[..], cm.channel_type, false, false, q);
            let _ = ws_client::query(wsc, "clear_unread", "clear_unread", "", q[..]);
        }
    } else if ev.kind == ws_client::EV_QUERY_ACK {
        handle_query_ack(st, wsc, ev.tag[..], ev.code, ev.data[..]);
    }
}

fn pump_ws(st: KChatState&, wsc: ws_client::WsClient&, timeout_ms: i32) -> bool {
    if !st.session.active { return false; }
    var evs: ws_client::WsEvent[>..] = [];
    let _ = ws_client::poll(wsc, timeout_ms, evs);
    if evs.len == 0 { return false; }
    for ev in evs {
        handle_ws_event(st, wsc, ev);
    }
    return true;
}

// Seed deterministic demo data for offline UI verification & smoke tests.
fn seed_demo_state(st: KChatState&) {
    st.session = Session { active: true, .. };
    set512(st.session.server_url, "http://127.0.0.1:9000");
    set64(st.session.org_id, "100001");
    set128(st.session.app_key, "appkey");
    set128(st.session.user_id, "alice");
    set128(st.session.nickname, "Alice");
    set128(st.in_nick, "Alice");
    set512(st.group_announce, "KChat Pure-K · KBoot DDD + kfik :9000");
    set512(st.in_announcement, "KChat Pure-K · KBoot DDD + kfik :9000");
    st.ws_connected = true;
    set128(st.ws_status_text, "已连接");

    st.conversations.clear();
    var c1 = ConversationItem { channel_type: 1, sort_time: 1730000000000, unread_count: 2, is_top: true, .. };
    set128(c1.target_id, "bob");
    set128(c1.title, "Bob");
    set256(c1.preview, "Hello KChat Pure-K!");
    st.conversations.push(c1);

    var c2 = ConversationItem { channel_type: 2, sort_time: 1729999900000, unread_count: 0, member_count: 4, .. };
    set128(c2.target_id, "grp_core");
    set128(c2.title, "Kense Core");
    set256(c2.preview, "Release ready on pure K.");
    st.conversations.push(c2);

    st.has_active_conv = true;
    set128(st.active_target, "bob");
    st.active_ch_type = 1;
    set128(st.active_title, "Bob");

    st.messages.clear();
    var m1 = ChatMessage { channel_type: 1, msg_time: 1730000000000, is_send: false, .. };
    set128(m1.conv_target, "bob");
    set128(m1.msg_id, "msg-demo-1");
    set128(m1.sender_id, "bob");
    set128(m1.sender_name, "Bob");
    set64(m1.msg_type, message::MSG_TEXT);
    m1.text.append("Hello KChat Pure-K!");
    st.messages.push(m1);

    var m2 = ChatMessage { channel_type: 1, msg_time: 1730000010000, is_send: true, is_read: true, .. };
    set128(m2.conv_target, "bob");
    set128(m2.msg_id, "msg-demo-2");
    set128(m2.sender_id, "alice");
    set128(m2.sender_name, "Alice");
    set64(m2.msg_type, message::MSG_TEXT);
    m2.text.append("Welcome to pure-K kgpui desktop client.");
    st.messages.push(m2);

    var m3 = ChatMessage { channel_type: 2, msg_time: 1729999900000, is_send: false, .. };
    set128(m3.conv_target, "grp_core");
    set128(m3.msg_id, "msg-demo-3");
    set128(m3.sender_id, "bob");
    set128(m3.sender_name, "Bob");
    set64(m3.msg_type, message::MSG_TEXT);
    m3.text.append("Release ready on pure K.");
    st.messages.push(m3);

    st.reactions.clear();
    var r1 = ReactionEntry { .. };
    set128(r1.msg_id, "msg-demo-1");
    r1.emoji.append("+1");
    set128(r1.user_id, "bob");
    st.reactions.push(r1);

    st.friends.clear();
    var f1 = api_client::UserItem { .. };
    set128(f1.user_id, "bob");
    set128(f1.nickname, "Bob");
    st.friends.push(f1);
    set_user_online(st, "bob", true);

    st.groups.clear();
    var g1 = api_client::GroupItem { member_count: 4, my_role: 1, .. };
    set128(g1.group_id, "grp_core");
    set128(g1.group_name, "Kense Core");
    st.groups.push(g1);

    st.user_tags.clear();
    var t1 = protocol::ConverTagPb { .. };
    protocol::set_s64(t1.tag, "vip");
    protocol::set_s128(t1.tag_name, "VIP");
    st.user_tags.push(t1);

    st.favorites.clear();
    var fv = protocol::FavoriteMsgPb { created_time: 1730000000000, .. };
    set128(fv.msg.msg_id, "msg-demo-1");
    set128(fv.msg.sender_id, "Bob");
    set64(fv.msg.msg_type, message::MSG_TEXT);
    var fpl: u8[>..] = [];
    message::build_text_payload("Hello KChat Pure-K!", false, "", "", false, fpl);
    set4096(fv.msg.msg_content, fpl[..]);
    st.favorites.push(fv);
}
