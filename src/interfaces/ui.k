// Pure-K declarative UI for KChat built directly on `kgpui::Elements`.
// Works identically in native Metal desktop windows (`desktop::Host`) and
// deterministic headless tests (`kgpui::TestDriver`).

namespace kchat_ui;

import std;
import kgpui;
import src.domain.protocol;
import src.domain.message;
import src.infrastructure.api_client;
import src.infrastructure.ws_client;
import src.application.chat_state;
import src.interfaces.theme;

// Static action IDs
const ACT_AUTH_MODE_LOGIN:   i64 = 101;
const ACT_AUTH_MODE_REG:     i64 = 102;
const ACT_AUTH_CHECK_SRV:    i64 = 103;
const ACT_AUTH_SUBMIT:       i64 = 104;

const ACT_NAV_CHATS:         i64 = 201;
const ACT_NAV_CONTACTS:      i64 = 202;
const ACT_NAV_WORKSPACE:     i64 = 203;
const ACT_NAV_SETTINGS:      i64 = 204;
const ACT_TOGGLE_THEME:      i64 = 210;
const ACT_TOGGLE_LANG:       i64 = 211;
const ACT_OPEN_CMD:          i64 = 212;
const ACT_LOGOUT:            i64 = 213;
const ACT_REFRESH:           i64 = 214;
const ACT_TOGGLE_INSPECTOR:  i64 = 215;

const ACT_FILTER_BASE:       i64 = 220; // +0..3
const ACT_CTAB_BASE:         i64 = 230; // +0..2
const ACT_ACCENT_BASE:       i64 = 240; // +0..5
const ACT_TOGGLE_MOTION:     i64 = 250;

const ACT_SEND_MSG:          i64 = 301;
const ACT_RTC_AUDIO:         i64 = 302;
const ACT_RTC_VIDEO:         i64 = 303;
const ACT_RTC_HANGUP:        i64 = 304;
const ACT_RTC_REFRESH:       i64 = 305;
const ACT_CONV_TOP:          i64 = 310;
const ACT_CONV_MUTE:         i64 = 311;
const ACT_CONV_CLEAR:        i64 = 312;
const ACT_CONV_DEL:          i64 = 313;

const ACT_MODAL_CLOSE:       i64 = 320;
const ACT_OPEN_CREATE_GRP:   i64 = 321;
const ACT_SUBMIT_CREATE_GRP: i64 = 322;
const ACT_OPEN_CREATE_TAG:   i64 = 323;
const ACT_SUBMIT_CREATE_TAG: i64 = 324;

const ACT_SEARCH_USERS:      i64 = 330;
const ACT_SAVE_PROFILE:      i64 = 331;
const ACT_SAVE_PASS:         i64 = 332;
const ACT_SUBMIT_FEEDBACK:   i64 = 333;
const ACT_SAVE_ANNOUNCE:     i64 = 334;
const ACT_TOGGLE_GRP_MUTE:   i64 = 335;

// Dynamic indexed action bases
const ACT_SELECT_CONV_BASE:  i64 = 1000;
const ACT_MSG_REPLY_BASE:    i64 = 2000;
const ACT_MSG_REACT_BASE:    i64 = 2500;
const ACT_MSG_FAV_BASE:      i64 = 3000;
const ACT_MSG_PIN_BASE:      i64 = 3500;
const ACT_MSG_RECALL_BASE:   i64 = 4000;
const ACT_MSG_DEL_BASE:      i64 = 4500;
const ACT_FRIEND_CHAT_BASE:  i64 = 5000;
const ACT_FRIEND_DEL_BASE:   i64 = 5500;
const ACT_GROUP_OPEN_BASE:   i64 = 6000;
const ACT_USER_ADD_BASE:     i64 = 6500;
const ACT_TAG_DEL_BASE:      i64 = 7000;
const ACT_FWD_CONV_BASE:     i64 = 7500;

// Focusable text input field IDs (action = ACT_FIELD_BASE + FLD_*)
const ACT_FIELD_BASE:        i64 = 8000;
const FLD_NONE:              i32 = 0;
const FLD_SERVER:            i32 = 1;
const FLD_ORG:               i32 = 2;
const FLD_ACCOUNT:           i32 = 3;
const FLD_PASSWORD:          i32 = 4;
const FLD_CONFIRM:           i32 = 5;
const FLD_COMPOSER:          i32 = 6;
const FLD_SEARCH:            i32 = 7;
const FLD_USER_SEARCH:       i32 = 8;
const FLD_GROUP_NAME:        i32 = 9;
const FLD_TAG_NAME:          i32 = 10;
const FLD_NICK:              i32 = 11;
const FLD_AVATAR:            i32 = 12;
const FLD_OLD_PASS:          i32 = 13;
const FLD_NEW_PASS:          i32 = 14;
const FLD_FEEDBACK:          i32 = 15;
const FLD_ANNOUNCE:          i32 = 16;
const FLD_CMD:               i32 = 17;

// ---- Text input helpers ----

fn append_bounded_128(dst: u8[..128]&, s: const u8[:]) {
    let room = 128 - dst.len;
    if room <= 0 { return; }
    let take = if s.len > room { room } else { s.len };
    dst.append(s[..take]);
}

fn append_bounded_256(dst: u8[..256]&, s: const u8[:]) {
    let room = 256 - dst.len;
    if room <= 0 { return; }
    let take = if s.len > room { room } else { s.len };
    dst.append(s[..take]);
}

fn append_bounded_512(dst: u8[..512]&, s: const u8[:]) {
    let room = 512 - dst.len;
    if room <= 0 { return; }
    let take = if s.len > room { room } else { s.len };
    dst.append(s[..take]);
}

fn append_bounded_2048(dst: u8[..2048]&, s: const u8[:]) {
    let room = 2048 - dst.len;
    if room <= 0 { return; }
    let take = if s.len > room { room } else { s.len };
    dst.append(s[..take]);
}

fn pop_utf8_64(dst: u8[..64]&) {
    if dst.len == 0 { return; }
    var n = dst.len - 1;
    while n > 0 && (dst[n] & 0xc0) == 0x80 { n -= 1; }
    dst.resize(n, 0);
}

fn pop_utf8_128(dst: u8[..128]&) {
    if dst.len == 0 { return; }
    var n = dst.len - 1;
    while n > 0 && (dst[n] & 0xc0) == 0x80 { n -= 1; }
    dst.resize(n, 0);
}

fn pop_utf8_256(dst: u8[..256]&) {
    if dst.len == 0 { return; }
    var n = dst.len - 1;
    while n > 0 && (dst[n] & 0xc0) == 0x80 { n -= 1; }
    dst.resize(n, 0);
}

fn pop_utf8_512(dst: u8[..512]&) {
    if dst.len == 0 { return; }
    var n = dst.len - 1;
    while n > 0 && (dst[n] & 0xc0) == 0x80 { n -= 1; }
    dst.resize(n, 0);
}

fn pop_utf8_2048(dst: u8[..2048]&) {
    if dst.len == 0 { return; }
    var n = dst.len - 1;
    while n > 0 && (dst[n] & 0xc0) == 0x80 { n -= 1; }
    dst.resize(n, 0);
}

fn handle_text_input(st: chat_state::KChatState&, field: i32, text: const u8[:]) -> bool {
    if text.len == 0 || field == FLD_NONE { return false; }
    if field == FLD_SERVER { append_bounded_256(st.in_server, text); return true; }
    if field == FLD_ORG {
        let room = 64 - st.in_org.len;
        if room > 0 { st.in_org.append(text[..(if text.len > room { room } else { text.len })]); }
        return true;
    }
    if field == FLD_ACCOUNT { append_bounded_128(st.in_account, text); return true; }
    if field == FLD_PASSWORD { append_bounded_128(st.in_password, text); return true; }
    if field == FLD_CONFIRM { append_bounded_128(st.in_confirm, text); return true; }
    if field == FLD_COMPOSER { append_bounded_2048(st.in_composer, text); return true; }
    if field == FLD_SEARCH { append_bounded_128(st.in_search, text); return true; }
    if field == FLD_USER_SEARCH { append_bounded_128(st.in_user_search, text); return true; }
    if field == FLD_GROUP_NAME { append_bounded_128(st.in_group_name, text); return true; }
    if field == FLD_TAG_NAME { append_bounded_128(st.in_tag_name, text); return true; }
    if field == FLD_NICK { append_bounded_128(st.in_nick, text); return true; }
    if field == FLD_AVATAR { append_bounded_512(st.in_avatar, text); return true; }
    if field == FLD_OLD_PASS { append_bounded_128(st.in_old_pass, text); return true; }
    if field == FLD_NEW_PASS { append_bounded_128(st.in_new_pass, text); return true; }
    if field == FLD_FEEDBACK { append_bounded_512(st.in_feedback, text); return true; }
    if field == FLD_ANNOUNCE { append_bounded_512(st.in_announcement, text); return true; }
    if field == FLD_CMD { append_bounded_128(st.in_cmd, text); return true; }
    return false;
}

fn handle_backspace(st: chat_state::KChatState&, field: i32) -> bool {
    if field == FLD_SERVER { pop_utf8_256(st.in_server); return true; }
    if field == FLD_ORG { pop_utf8_64(st.in_org); return true; }
    if field == FLD_ACCOUNT { pop_utf8_128(st.in_account); return true; }
    if field == FLD_PASSWORD { pop_utf8_128(st.in_password); return true; }
    if field == FLD_CONFIRM { pop_utf8_128(st.in_confirm); return true; }
    if field == FLD_COMPOSER { pop_utf8_2048(st.in_composer); return true; }
    if field == FLD_SEARCH { pop_utf8_128(st.in_search); return true; }
    if field == FLD_USER_SEARCH { pop_utf8_128(st.in_user_search); return true; }
    if field == FLD_GROUP_NAME { pop_utf8_128(st.in_group_name); return true; }
    if field == FLD_TAG_NAME { pop_utf8_128(st.in_tag_name); return true; }
    if field == FLD_NICK { pop_utf8_128(st.in_nick); return true; }
    if field == FLD_AVATAR { pop_utf8_512(st.in_avatar); return true; }
    if field == FLD_OLD_PASS { pop_utf8_128(st.in_old_pass); return true; }
    if field == FLD_NEW_PASS { pop_utf8_128(st.in_new_pass); return true; }
    if field == FLD_FEEDBACK { pop_utf8_512(st.in_feedback); return true; }
    if field == FLD_ANNOUNCE { pop_utf8_512(st.in_announcement); return true; }
    if field == FLD_CMD { pop_utf8_128(st.in_cmd); return true; }
    return false;
}

// ---- Action Dispatcher ----

fn handle_action(st: chat_state::KChatState&, wsc: ws_client::WsClient&, active_field: i32&, action: i64) -> bool {
    if action <= 0 { return false; }

    // Field focus selection
    if action >= ACT_FIELD_BASE && action < ACT_FIELD_BASE + 50 {
        active_field = (action - ACT_FIELD_BASE) as! i32;
        return true;
    }

    // Auth actions
    if action == ACT_AUTH_MODE_LOGIN { st.auth_mode = chat_state::AUTH_LOGIN; st.auth_error.clear(); return true; }
    if action == ACT_AUTH_MODE_REG { st.auth_mode = chat_state::AUTH_REGISTER; st.auth_error.clear(); return true; }
    if action == ACT_AUTH_CHECK_SRV { let _ = chat_state::check_server_health(st); return true; }
    if action == ACT_AUTH_SUBMIT {
        if chat_state::submit_auth(st, wsc) { active_field = FLD_COMPOSER; }
        return true;
    }

    // Global navigation & chrome
    if action == ACT_NAV_CHATS { st.nav = chat_state::NAV_CHATS; return true; }
    if action == ACT_NAV_CONTACTS { st.nav = chat_state::NAV_CONTACTS; return true; }
    if action == ACT_NAV_WORKSPACE { st.nav = chat_state::NAV_WORKSPACE; return true; }
    if action == ACT_NAV_SETTINGS { st.nav = chat_state::NAV_SETTINGS; return true; }
    if action == ACT_TOGGLE_THEME { st.dark = !st.dark; return true; }
    if action == ACT_TOGGLE_LANG { st.zh = !st.zh; return true; }
    if action == ACT_TOGGLE_MOTION { st.reduced_motion = !st.reduced_motion; return true; }
    if action == ACT_OPEN_CMD {
        st.in_cmd.clear();
        st.modal = chat_state::MODAL_CMD_PALETTE;
        active_field = FLD_CMD;
        return true;
    }
    if action == ACT_LOGOUT { chat_state::logout(st, wsc); active_field = FLD_ACCOUNT; return true; }
    if action == ACT_REFRESH {
        chat_state::refresh_http_data(st);
        if st.ws_connected { chat_state::refresh_ws_bootstrap(st, wsc); }
        chat_state::notify_toast(st, theme::tr(st.zh, "Synced", "已刷新"));
        return true;
    }
    if action == ACT_TOGGLE_INSPECTOR { st.inspector_open = !st.inspector_open; return true; }

    // Filters, tabs, accents
    if action >= ACT_FILTER_BASE && action < ACT_FILTER_BASE + 4 {
        st.conv_filter = (action - ACT_FILTER_BASE) as! i32;
        return true;
    }
    if action >= ACT_CTAB_BASE && action < ACT_CTAB_BASE + 3 {
        st.contacts_tab = (action - ACT_CTAB_BASE) as! i32;
        return true;
    }
    if action >= ACT_ACCENT_BASE && action < ACT_ACCENT_BASE + 6 {
        st.accent = (action - ACT_ACCENT_BASE) as! i32;
        return true;
    }

    // Chat actions
    if action == ACT_SEND_MSG { let _ = chat_state::send_composer(st, wsc); return true; }
    if action == ACT_RTC_AUDIO { chat_state::start_rtc_call(st, wsc, 0); return true; }
    if action == ACT_RTC_VIDEO { chat_state::start_rtc_call(st, wsc, 1); return true; }
    if action == ACT_RTC_HANGUP { chat_state::hangup_rtc_call(st, wsc); return true; }
    if action == ACT_RTC_REFRESH && st.rtc_room.active {
        let _ = ws_client::query(wsc, "rtc_qry", "rtc_qry", st.rtc_room.room_id[..], "");
        return true;
    }
    if action == ACT_CONV_TOP && st.has_active_conv {
        let tid = st.active_target;
        chat_state::toggle_conv_top(st, wsc, tid[..], st.active_ch_type);
        return true;
    }
    if action == ACT_CONV_MUTE && st.has_active_conv {
        let tid = st.active_target;
        chat_state::toggle_conv_mute(st, wsc, tid[..], st.active_ch_type);
        return true;
    }
    if action == ACT_CONV_CLEAR && st.has_active_conv {
        var q: u8[>..] = [];
        protocol::enc_clean_hismsg(st.active_target[..], st.active_ch_type, q);
        let _ = ws_client::query(wsc, "clean_his", "clean_hismsg", "", q[..]);
        var keep: i64 = 0;
        for i in st.messages.len {
            if st.messages[i].conv_target[..] != st.active_target[..] || st.messages[i].channel_type != st.active_ch_type {
                if keep != i { st.messages[keep] = st.messages[i]; }
                keep += 1;
            }
        }
        st.messages.resize(keep, chat_state::ChatMessage { .. });
        chat_state::notify_toast(st, theme::tr(st.zh, "History cleared", "已清空聊天记录"));
        return true;
    }
    if action == ACT_CONV_DEL && st.has_active_conv {
        var q: u8[>..] = [];
        protocol::enc_conver_action(st.active_target[..], st.active_ch_type, false, false, q);
        let _ = ws_client::query(wsc, "del_conv", "del_convers", "", q[..]);
        var keep: i64 = 0;
        for i in st.conversations.len {
            if st.conversations[i].target_id[..] != st.active_target[..] || st.conversations[i].channel_type != st.active_ch_type {
                if keep != i { st.conversations[keep] = st.conversations[i]; }
                keep += 1;
            }
        }
        st.conversations.resize(keep, chat_state::ConversationItem { .. });
        st.has_active_conv = false;
        st.inspector_open = false;
        return true;
    }

    // Modals & management
    if action == ACT_MODAL_CLOSE { st.modal = chat_state::MODAL_NONE; return true; }
    if action == ACT_OPEN_CREATE_GRP {
        st.in_group_name.clear();
        st.modal = chat_state::MODAL_CREATE_GRP;
        active_field = FLD_GROUP_NAME;
        return true;
    }
    if action == ACT_SUBMIT_CREATE_GRP {
        let gname = trim(st.in_group_name[..]);
        if gname.len > 0 && st.session.active {
            let c = chat_state::make_api(st);
            var mids: api_client::StrItem[>..] = [];
            mids.push(api_client::make_str_item(st.session.user_id[..]));
            var grp = api_client::GroupItem { .. };
            var err: u8[>..] = [];
            if api_client::create_group(c, gname, mids[..], grp, err) {
                st.groups.push(grp);
                st.modal = chat_state::MODAL_NONE;
                chat_state::open_or_create_conversation(st, wsc, grp.group_id[..], 2, grp.group_name[..]);
            } else {
                chat_state::notify_toast(st, err[..]);
            }
        }
        return true;
    }
    if action == ACT_OPEN_CREATE_TAG {
        st.in_tag_name.clear();
        st.modal = chat_state::MODAL_CREATE_TAG;
        active_field = FLD_TAG_NAME;
        return true;
    }
    if action == ACT_SUBMIT_CREATE_TAG {
        let tn = trim(st.in_tag_name[..]);
        if tn.len > 0 {
            var q: u8[>..] = [];
            protocol::enc_user_conver_tag(tn, tn, q);
            let _ = ws_client::query(wsc, "create_tag", "create_user_conver_tags", "", q[..]);
            var item = protocol::ConverTagPb { .. };
            protocol::set_s64(item.tag, tn);
            protocol::set_s128(item.tag_name, tn);
            st.user_tags.push(item);
            st.modal = chat_state::MODAL_NONE;
        }
        return true;
    }
    if action == ACT_SEARCH_USERS && st.session.active {
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        let _ = api_client::search_users(c, trim(st.in_user_search[..]), st.search_results, err);
        return true;
    }
    if action == ACT_SAVE_PROFILE && st.session.active {
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if api_client::update_profile(c, trim(st.in_nick[..]), trim(st.in_avatar[..]), err) {
            chat_state::set128(st.session.nickname, trim(st.in_nick[..]));
            chat_state::set512(st.session.avatar, trim(st.in_avatar[..]));
            chat_state::notify_toast(st, theme::tr(st.zh, "Profile saved", "资料已保存"));
        } else {
            chat_state::notify_toast(st, err[..]);
        }
        return true;
    }
    if action == ACT_SAVE_PASS && st.session.active {
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if api_client::update_password(c, st.in_old_pass[..], st.in_new_pass[..], err) {
            st.in_old_pass.clear();
            st.in_new_pass.clear();
            chat_state::notify_toast(st, theme::tr(st.zh, "Password updated", "密码已修改"));
        } else {
            chat_state::notify_toast(st, err[..]);
        }
        return true;
    }
    if action == ACT_SUBMIT_FEEDBACK && st.session.active {
        let fb = trim(st.in_feedback[..]);
        if fb.len > 0 {
            let c = chat_state::make_api(st);
            var err: u8[>..] = [];
            if api_client::submit_feedback(c, fb, err) {
                st.in_feedback.clear();
                chat_state::notify_toast(st, theme::tr(st.zh, "Feedback submitted", "反馈已提交"));
            } else {
                chat_state::notify_toast(st, err[..]);
            }
        }
        return true;
    }
    if action == ACT_SAVE_ANNOUNCE && st.has_active_conv && st.active_ch_type == 2 && st.session.active {
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if api_client::set_group_announcement(c, st.active_target[..], trim(st.in_announcement[..]), err) {
            chat_state::set512(st.group_announce, trim(st.in_announcement[..]));
            chat_state::notify_toast(st, theme::tr(st.zh, "Announcement updated", "群公告已更新"));
        }
        return true;
    }

    // Indexed actions
    if action >= ACT_SELECT_CONV_BASE && action < ACT_SELECT_CONV_BASE + 500 {
        let idx = action - ACT_SELECT_CONV_BASE;
        if idx >= 0 && idx < st.conversations.len {
            let tid = st.conversations[idx].target_id;
            let ct = st.conversations[idx].channel_type;
            st.modal = chat_state::MODAL_NONE;
            st.nav = chat_state::NAV_CHATS;
            chat_state::select_conversation(st, wsc, tid[..], ct);
            return true;
        }
    }
    if action >= ACT_MSG_REPLY_BASE && action < ACT_MSG_REPLY_BASE + 500 {
        let idx = action - ACT_MSG_REPLY_BASE;
        if idx >= 0 && idx < st.messages.len {
            st.has_reply = true;
            chat_state::set128(st.reply_msg_id, st.messages[idx].msg_id[..]);
            chat_state::set256(st.reply_preview, st.messages[idx].text[..]);
            active_field = FLD_COMPOSER;
            return true;
        }
    }
    if action >= ACT_MSG_REACT_BASE && action < ACT_MSG_REACT_BASE + 500 {
        let idx = action - ACT_MSG_REACT_BASE;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            chat_state::toggle_reaction(st, wsc, mid[..], "+1");
            return true;
        }
    }
    if action >= ACT_MSG_FAV_BASE && action < ACT_MSG_FAV_BASE + 500 {
        let idx = action - ACT_MSG_FAV_BASE;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            chat_state::favorite_message(st, wsc, mid[..]);
            return true;
        }
    }
    if action >= ACT_MSG_PIN_BASE && action < ACT_MSG_PIN_BASE + 500 {
        let idx = action - ACT_MSG_PIN_BASE;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            let txt = st.messages[idx].text;
            chat_state::pin_message(st, wsc, mid[..], txt[..]);
            return true;
        }
    }
    if action >= ACT_MSG_RECALL_BASE && action < ACT_MSG_RECALL_BASE + 500 {
        let idx = action - ACT_MSG_RECALL_BASE;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            chat_state::recall_message(st, wsc, mid[..]);
            return true;
        }
    }
    if action >= ACT_MSG_DEL_BASE && action < ACT_MSG_DEL_BASE + 500 {
        let idx = action - ACT_MSG_DEL_BASE;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            chat_state::delete_message(st, wsc, mid[..]);
            return true;
        }
    }
    if action >= ACT_FRIEND_CHAT_BASE && action < ACT_FRIEND_CHAT_BASE + 500 {
        let idx = action - ACT_FRIEND_CHAT_BASE;
        if idx >= 0 && idx < st.friends.len {
            let uid = st.friends[idx].user_id;
            let nm = if st.friends[idx].display_name.len > 0 { st.friends[idx].display_name }
                     else if st.friends[idx].nickname.len > 0 { st.friends[idx].nickname }
                     else { st.friends[idx].user_id };
            chat_state::open_or_create_conversation(st, wsc, uid[..], 1, nm[..]);
            return true;
        }
    }
    if action >= ACT_FRIEND_DEL_BASE && action < ACT_FRIEND_DEL_BASE + 500 {
        let idx = action - ACT_FRIEND_DEL_BASE;
        if idx >= 0 && idx < st.friends.len && st.session.active {
            let uid = st.friends[idx].user_id;
            let c = chat_state::make_api(st);
            var err: u8[>..] = [];
            if api_client::delete_friend(c, uid[..], err) {
                let last = st.friends.len - 1;
                if idx != last { st.friends[idx] = st.friends[last]; }
                st.friends.resize(last, api_client::UserItem { .. });
                chat_state::notify_toast(st, theme::tr(st.zh, "Friend removed", "已删除好友"));
            }
            return true;
        }
    }
    if action >= ACT_GROUP_OPEN_BASE && action < ACT_GROUP_OPEN_BASE + 500 {
        let idx = action - ACT_GROUP_OPEN_BASE;
        if idx >= 0 && idx < st.groups.len {
            let gid = st.groups[idx].group_id;
            let gn = st.groups[idx].group_name;
            chat_state::open_or_create_conversation(st, wsc, gid[..], 2, gn[..]);
            return true;
        }
    }
    if action >= ACT_USER_ADD_BASE && action < ACT_USER_ADD_BASE + 500 {
        let idx = action - ACT_USER_ADD_BASE;
        if idx >= 0 && idx < st.search_results.len && st.session.active {
            let uid = st.search_results[idx].user_id;
            let c = chat_state::make_api(st);
            var err: u8[>..] = [];
            if api_client::apply_friend(c, uid[..], err) {
                chat_state::refresh_http_data(st);
                chat_state::notify_toast(st, theme::tr(st.zh, "Friend added", "已添加好友"));
            } else {
                chat_state::notify_toast(st, err[..]);
            }
            return true;
        }
    }
    if action >= ACT_TAG_DEL_BASE && action < ACT_TAG_DEL_BASE + 200 {
        let idx = action - ACT_TAG_DEL_BASE;
        if idx >= 0 && idx < st.user_tags.len {
            let tag = st.user_tags[idx].tag;
            var q: u8[>..] = [];
            protocol::enc_user_conver_tag(tag[..], "", q);
            let _ = ws_client::query(wsc, "del_tag", "del_user_conver_tags", "", q[..]);
            let last = st.user_tags.len - 1;
            if idx != last { st.user_tags[idx] = st.user_tags[last]; }
            st.user_tags.resize(last, protocol::ConverTagPb { .. });
            return true;
        }
    }
    return false;
}

// ---- Reusable Element Builders ----

fn btn_el(id: i64, action: i64, primary: bool, p: const theme::Palette&) -> kgpui::Element {
    let fill = if primary { p.primary } else { p.tray };
    let fg = if primary { p.on_primary } else { p.ink };
    return kgpui::div(id)
        .h(34)
        .px(12)
        .rounded(8)
        .bg(kgpui::rgba(fill))
        .hover(kgpui::rgba(if primary { p.primary } else { p.hover }))
        .outline(kgpui::rgba(if primary { p.primary } else { p.line }), 1)
        .foreground(fg, 13)
        .focus_ring(p.primary)
        .on_click(action);
}

fn input_el(id: i64, field_id: i32, active_field: i32, p: const theme::Palette&) -> kgpui::Element {
    let focused = active_field == field_id;
    let border = if focused { p.primary } else { p.line_strong };
    return kgpui::div(id)
        .h(34)
        .w_full()
        .px(10)
        .rounded(8)
        .bg(kgpui::rgba(p.panel))
        .outline(kgpui::rgba(border), if focused { 2 } else { 1 })
        .foreground(p.ink, 13)
        .on_click(ACT_FIELD_BASE + field_id);
}

fn mask_password(raw: const u8[:], out: u8[>..]&) {
    out.clear();
    for _ in raw.len { out.push('*'); }
}

// ---- Main Declarative View Renderer ----

fn render_kchat(ui: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&,
                viewport: kgpui::Rect, st: const chat_state::KChatState&, active_field: i32) -> bool {
    let p = theme::palette(st.dark, st.accent);
    let zh = st.zh;

    return ui.render_elements(tree, state, viewport) { draft =>
        if !st.session.active {
            // ---- AUTH SCREEN ----
            let _ = draft.container(-1,
                kgpui::div(1).column(14).padding(36, 28).w_full().h_full().bg(kgpui::rgba(p.canvas)),
                "KChat Auth") { body, root =>
                let _ = body.child(root, kgpui::div(10).h(32).foreground(p.strong, 22).font_weight(700),
                    theme::tr(zh, "KChat — Pure-K IM Client", "KChat — 纯 K 原生桌面 IM"));
                let _ = body.child(root, kgpui::div(11).h(22).foreground(p.muted, 13),
                    theme::tr(zh, "Built with kgpui + KBoot DDD + kfik Gateway", "基于 kgpui、KBoot DDD 架构与 kfik 统一网关构建"));

                // Mode switcher row
                let _ = body.container(root, kgpui::div(12).row(8).h(36), "AuthMode") { mr, mparent =>
                    let _ = mr.child(mparent, btn_el(13, ACT_AUTH_MODE_LOGIN, st.auth_mode == chat_state::AUTH_LOGIN, p),
                        theme::tr(zh, "Sign In", "登录"));
                    let _ = mr.child(mparent, btn_el(14, ACT_AUTH_MODE_REG, st.auth_mode == chat_state::AUTH_REGISTER, p),
                        theme::tr(zh, "Register", "注册"));
                    let _ = mr.child(mparent, btn_el(15, ACT_TOGGLE_THEME, false, p),
                        if st.dark { theme::tr(zh, "Light", "浅色") } else { theme::tr(zh, "Dark", "深色") });
                    let _ = mr.child(mparent, btn_el(16, ACT_TOGGLE_LANG, false, p),
                        if zh { "EN" } else { "中文" });
                };

                // Form card
                let _ = body.container(root,
                    kgpui::div(20).column(10).padding(20, 18).w(460).rounded(12)
                        .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), 1),
                    "AuthCard") { fc, card =>

                    let _ = fc.child(card, kgpui::div(21).h(18).foreground(p.muted, 12),
                        theme::tr(zh, "Server URL", "服务器地址"));
                    let _ = fc.child(card, input_el(22, FLD_SERVER, active_field, p),
                        if st.in_server.len > 0 { st.in_server[..] } else { "http://127.0.0.1:9003" });
                    if st.err_server.len > 0 {
                        let _ = fc.child(card, kgpui::div(23).h(16).foreground(p.danger, 11), st.err_server[..]);
                    }

                    let _ = fc.child(card, kgpui::div(24).h(18).foreground(p.muted, 12),
                        theme::tr(zh, "Organization ID", "组织号 (默认 100001)"));
                    let _ = fc.child(card, input_el(25, FLD_ORG, active_field, p),
                        if st.in_org.len > 0 { st.in_org[..] } else { "100001" });
                    if st.err_org.len > 0 {
                        let _ = fc.child(card, kgpui::div(26).h(16).foreground(p.danger, 11), st.err_org[..]);
                    }

                    let _ = fc.child(card, kgpui::div(27).h(18).foreground(p.muted, 12),
                        theme::tr(zh, "Account", "账号"));
                    let _ = fc.child(card, input_el(28, FLD_ACCOUNT, active_field, p),
                        if st.in_account.len > 0 { st.in_account[..] } else { theme::tr(zh, "Enter account...", "输入账号...") });
                    if st.err_account.len > 0 {
                        let _ = fc.child(card, kgpui::div(29).h(16).foreground(p.danger, 11), st.err_account[..]);
                    }

                    let _ = fc.child(card, kgpui::div(30).h(18).foreground(p.muted, 12),
                        theme::tr(zh, "Password", "密码"));
                    var pm: u8[>..] = [];
                    mask_password(st.in_password[..], pm);
                    let _ = fc.child(card, input_el(31, FLD_PASSWORD, active_field, p),
                        if pm.len > 0 { pm[..] } else { theme::tr(zh, "Enter password...", "输入密码...") });
                    if st.err_password.len > 0 {
                        let _ = fc.child(card, kgpui::div(32).h(16).foreground(p.danger, 11), st.err_password[..]);
                    }

                    if st.auth_mode == chat_state::AUTH_REGISTER {
                        let _ = fc.child(card, kgpui::div(33).h(18).foreground(p.muted, 12),
                            theme::tr(zh, "Confirm Password", "确认密码"));
                        var cm: u8[>..] = [];
                        mask_password(st.in_confirm[..], cm);
                        let _ = fc.child(card, input_el(34, FLD_CONFIRM, active_field, p),
                            if cm.len > 0 { cm[..] } else { theme::tr(zh, "Repeat password...", "再次输入密码...") });
                        if st.err_confirm.len > 0 {
                            let _ = fc.child(card, kgpui::div(35).h(16).foreground(p.danger, 11), st.err_confirm[..]);
                        }
                    }

                    if st.auth_error.len > 0 {
                        let _ = fc.child(card, kgpui::div(36).h(20).foreground(p.danger, 12), st.auth_error[..]);
                    }
                    if st.server_status.len > 0 {
                        let _ = fc.child(card, kgpui::div(37).h(18).foreground(p.green_ink, 12), st.server_status[..]);
                    }

                    let _ = fc.container(card, kgpui::div(38).row(10).h(36), "AuthActions") { ar, ap =>
                        let _ = ar.child(ap, btn_el(39, ACT_AUTH_SUBMIT, true, p),
                            if st.auth_mode == chat_state::AUTH_REGISTER {
                                theme::tr(zh, "Create Account & Connect", "注册并连接")
                            } else {
                                theme::tr(zh, "Sign In & Connect", "登录并连接")
                            });
                        let _ = ar.child(ap, btn_el(40, ACT_AUTH_CHECK_SRV, false, p),
                            theme::tr(zh, "Check Server", "检测连通"));
                    };
                };
            };
        } else {
            // ---- MAIN WORKSPACE ----
            let _ = draft.container(-1,
                kgpui::div(1).row(0).w_full().h_full().bg(kgpui::rgba(p.canvas)),
                "KChat Workspace") { shell, root =>

                // 1) Left Navigation Rail
                let _ = shell.container(root,
                    kgpui::div(100).column(8).padding(10, 14).w(112).h_full()
                        .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), 1),
                    "NavRail") { nav, np =>
                    let _ = nav.child(np, kgpui::div(101).h(26).foreground(p.strong, 15).font_weight(700), "KChat");
                    let unread = chat_state::total_unread(st);
                    let chats_lbl = if unread > 0 {
                        str(theme::tr(zh, "Chats", "消息"), " (", unread, ")")
                    } else {
                        str(theme::tr(zh, "Chats", "消息"))
                    };
                    let _ = nav.child(np, btn_el(102, ACT_NAV_CHATS, st.nav == chat_state::NAV_CHATS, p), chats_lbl[..]);
                    let _ = nav.child(np, btn_el(103, ACT_NAV_CONTACTS, st.nav == chat_state::NAV_CONTACTS, p),
                        theme::tr(zh, "Contacts", "通讯录"));
                    let _ = nav.child(np, btn_el(104, ACT_NAV_WORKSPACE, st.nav == chat_state::NAV_WORKSPACE, p),
                        theme::tr(zh, "Workspace", "工作台"));
                    let _ = nav.child(np, btn_el(105, ACT_NAV_SETTINGS, st.nav == chat_state::NAV_SETTINGS, p),
                        theme::tr(zh, "Settings", "设置"));
                    let _ = nav.child(np, btn_el(106, ACT_TOGGLE_THEME, false, p),
                        if st.dark { theme::tr(zh, "Light", "浅色") } else { theme::tr(zh, "Dark", "深色") });
                    let _ = nav.child(np, btn_el(107, ACT_TOGGLE_LANG, false, p), if zh { "EN" } else { "中文" });
                    let _ = nav.child(np, btn_el(108, ACT_LOGOUT, false, p), theme::tr(zh, "Sign Out", "退出"));
                };

                // 2) Right Main Area (Top Status Bar + Active Section)
                let _ = shell.container(root,
                    kgpui::div(110).column(0).flex_1().h_full().bg(kgpui::rgba(p.panel)),
                    "MainCol") { mc, mp =>

                    // Top Status Bar
                    let _ = mc.container(mp,
                        kgpui::div(111).row(10).padding(14, 8).h(46).w_full()
                            .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), 1),
                        "TopBar") { tb, tbp =>
                        let _ = tb.child(tbp, kgpui::div(112).flex_1().h(26).foreground(p.strong, 14).font_weight(600),
                            str(st.session.nickname[..], " · ", st.ws_status_text[..]));
                        if st.toast_text.len > 0 {
                            let _ = tb.child(tbp, kgpui::div(113).h(26).foreground(p.amber_ink, 12), st.toast_text[..]);
                        }
                        let _ = tb.child(tbp, btn_el(114, ACT_OPEN_CMD, false, p), "Cmd+K");
                        let _ = tb.child(tbp, btn_el(115, ACT_REFRESH, false, p), theme::tr(zh, "Sync", "刷新"));
                    };

                    // Section Content
                    if st.nav == chat_state::NAV_CHATS {
                        let _ = mc.container(mp, kgpui::div(200).row(0).flex_1().w_full(), "ChatsView") { cv, cvp =>
                            // Conversation Sidebar
                            let _ = cv.container(cvp,
                                kgpui::div(201).column(8).padding(10, 10).w(260).h_full()
                                    .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), 1),
                                "ConvSidebar") { sb, sbp =>
                                let _ = sb.child(sbp, input_el(202, FLD_SEARCH, active_field, p),
                                    if st.in_search.len > 0 { st.in_search[..] } else { theme::tr(zh, "Search chats...", "搜索会话...") });
                                let _ = sb.container(sbp, kgpui::div(203).row(4).h(34), "Filters") { fr, fp =>
                                    let _ = fr.child(fp, btn_el(204, ACT_FILTER_BASE + 0, st.conv_filter == 0, p), theme::tr(zh, "All", "全部"));
                                    let _ = fr.child(fp, btn_el(205, ACT_FILTER_BASE + 1, st.conv_filter == 1, p), theme::tr(zh, "Unread", "未读"));
                                    let _ = fr.child(fp, btn_el(206, ACT_FILTER_BASE + 2, st.conv_filter == 2, p), theme::tr(zh, "Groups", "群聊"));
                                    let _ = fr.child(fp, btn_el(207, ACT_FILTER_BASE + 3, st.conv_filter == 3, p), theme::tr(zh, "Pinned", "置顶"));
                                };
                                var shown: i64 = 0;
                                for i in st.conversations.len {
                                    let c = st.conversations[i];
                                    var ok = true;
                                    if st.conv_filter == chat_state::FILTER_UNREAD && c.unread_count <= 0 { ok = false; }
                                    if st.conv_filter == chat_state::FILTER_GROUPS && c.channel_type != 2 { ok = false; }
                                    if st.conv_filter == chat_state::FILTER_PINNED && !c.is_top { ok = false; }
                                    if st.in_search.len > 0 && find(c.title[..], st.in_search[..]) < 0 { ok = false; }
                                    if ok && shown < 14 {
                                        let is_sel = st.has_active_conv &&
                                                     st.active_target[..] == c.target_id[..] &&
                                                     st.active_ch_type == c.channel_type;
                                        let row_lbl = if c.unread_count > 0 {
                                            str(if c.is_top { "[Top] " } else { "" }, c.title[..], " (", c.unread_count, ") - ", c.preview[..])
                                        } else {
                                            str(if c.is_top { "[Top] " } else { "" }, c.title[..], " - ", c.preview[..])
                                        };
                                        let _ = sb.child(sbp,
                                            kgpui::div(1000 + i).h(44).w_full().px(10).rounded(8)
                                                .bg(kgpui::rgba(if is_sel { p.primary } else { p.card }))
                                                .outline(kgpui::rgba(p.line), 1)
                                                .foreground(if is_sel { p.on_primary } else { p.ink }, 13)
                                                .on_click(ACT_SELECT_CONV_BASE + i),
                                            row_lbl[..]);
                                        shown += 1;
                                    }
                                }
                            };

                            // Active Chat Stage
                            let _ = cv.container(cvp, kgpui::div(220).column(8).padding(14, 12).flex_1().h_full(), "ChatStage") { cs, csp =>
                                if !st.has_active_conv {
                                    let _ = cs.child(csp, kgpui::div(221).h(32).foreground(p.muted, 14),
                                        theme::tr(zh, "Select a conversation to start messaging", "选择一个会话开始聊天"));
                                } else {
                                    // Conversation Header
                                    let _ = cs.container(csp,
                                        kgpui::div(222).row(8).h(40).w_full().padding(8, 4)
                                            .bg(kgpui::rgba(p.tray)).rounded(8),
                                        "ChatHeader") { ch, chp =>
                                        let _ = ch.child(chp, kgpui::div(223).flex_1().h(26).foreground(p.strong, 15).font_weight(600),
                                            st.active_title[..]);
                                        let _ = ch.child(chp, btn_el(224, ACT_RTC_AUDIO, false, p), theme::tr(zh, "Audio", "语音"));
                                        let _ = ch.child(chp, btn_el(225, ACT_RTC_VIDEO, false, p), theme::tr(zh, "Video", "视频"));
                                        let _ = ch.child(chp, btn_el(226, ACT_CONV_TOP, false, p), theme::tr(zh, "Pin", "置顶"));
                                        let _ = ch.child(chp, btn_el(227, ACT_TOGGLE_INSPECTOR, st.inspector_open, p),
                                            theme::tr(zh, "Details", "详情"));
                                    };

                                    if st.top_msg_text.len > 0 {
                                        let _ = cs.child(csp,
                                            kgpui::div(228).h(26).w_full().px(10).rounded(6).bg(kgpui::rgba(p.chip)).foreground(p.ink, 12),
                                            str(theme::tr(zh, "Pinned: ", "置顶消息: "), st.top_msg_text[..]));
                                    }

                                    // Message List
                                    let _ = cs.container(csp,
                                        kgpui::div(230).column(6).flex_1().w_full().overflow_hidden(),
                                        "MessageList") { ml, mlp =>
                                        var shown_m: i64 = 0;
                                        for i in st.messages.len {
                                            let m = st.messages[i];
                                            if m.conv_target[..] == st.active_target[..] && m.channel_type == st.active_ch_type && shown_m < 14 {
                                                let body_txt = if m.is_recalled {
                                                    str(m.sender_name[..], " ", theme::tr(zh, "recalled a message", "撤回了一条消息"))
                                                } else {
                                                    str(m.sender_name[..], ": ", m.text[..],
                                                        if m.is_edited { " (edited)" } else { "" },
                                                        if m.is_send && m.is_read { " [Read]" } else { "" })
                                                };
                                                let _ = ml.container(mlp,
                                                    kgpui::div(2000 + i * 10).row(6).h(36).w_full().px(10).rounded(8)
                                                        .bg(kgpui::rgba(if m.is_send { p.primary } else { p.tray }))
                                                        .foreground(if m.is_send { p.on_primary } else { p.ink }, 13),
                                                    "MsgRow") { mr, mrp =>
                                                    let _ = mr.child(mrp, kgpui::div(2001 + i * 10).flex_1().h(26)
                                                        .foreground(if m.is_send { p.on_primary } else { p.ink }, 13), body_txt[..]);
                                                    if !m.is_recalled && m.msg_id.len > 0 {
                                                        let _ = mr.child(mrp, btn_el(2002 + i * 10, ACT_MSG_REACT_BASE + i, false, p), "+1");
                                                        let _ = mr.child(mrp, btn_el(2003 + i * 10, ACT_MSG_PIN_BASE + i, false, p), "Pin");
                                                        if m.is_send {
                                                            let _ = mr.child(mrp, btn_el(2004 + i * 10, ACT_MSG_RECALL_BASE + i, false, p),
                                                                theme::tr(zh, "Recall", "撤回"));
                                                        }
                                                    }
                                                };
                                                shown_m += 1;
                                            }
                                        }
                                    };

                                    // Composer Bar
                                    let _ = cs.container(csp, kgpui::div(240).row(8).h(38).w_full(), "Composer") { comp, cp =>
                                        let _ = comp.child(cp,
                                            input_el(241, FLD_COMPOSER, active_field, p).flex_1(),
                                            if st.in_composer.len > 0 { st.in_composer[..] } else { theme::tr(zh, "Type a message...", "输入消息...") });
                                        let _ = comp.child(cp, btn_el(242, ACT_SEND_MSG, true, p), theme::tr(zh, "Send", "发送"));
                                    };
                                }
                            };

                            // Optional Inspector Drawer
                            if st.inspector_open && st.has_active_conv {
                                let _ = cv.container(cvp,
                                    kgpui::div(260).column(8).padding(12, 12).w(220).h_full()
                                        .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), 1),
                                    "Inspector") { ins, ip =>
                                    let _ = ins.child(ip, kgpui::div(261).h(24).foreground(p.strong, 14).font_weight(600),
                                        theme::tr(zh, "Conversation Info", "会话详情"));
                                    let _ = ins.child(ip, btn_el(262, ACT_CONV_MUTE, false, p), theme::tr(zh, "Toggle Mute", "免打扰开关"));
                                    let _ = ins.child(ip, btn_el(263, ACT_CONV_CLEAR, false, p), theme::tr(zh, "Clear History", "清空记录"));
                                    let _ = ins.child(ip, btn_el(264, ACT_CONV_DEL, false, p), theme::tr(zh, "Delete Chat", "删除会话"));
                                    if st.active_ch_type == 2 {
                                        let _ = ins.child(ip, kgpui::div(265).h(20).foreground(p.muted, 12),
                                            str(theme::tr(zh, "Announcement: ", "群公告: "), st.group_announce[..]));
                                    }
                                };
                            }
                        };
                    } else if st.nav == chat_state::NAV_CONTACTS {
                        // ---- CONTACTS VIEW ----
                        let _ = mc.container(mp, kgpui::div(300).column(10).padding(18, 16).flex_1().w_full(), "ContactsView") { cv, cvp =>
                            let _ = cv.container(cvp, kgpui::div(301).row(8).h(36), "ContactsTabs") { trw, tp =>
                                let _ = trw.child(tp, btn_el(302, ACT_CTAB_BASE + 0, st.contacts_tab == chat_state::TAB_FRIENDS, p),
                                    str(theme::tr(zh, "Friends", "好友"), " (", st.friends.len, ")"));
                                let _ = trw.child(tp, btn_el(303, ACT_CTAB_BASE + 1, st.contacts_tab == chat_state::TAB_GROUPS, p),
                                    str(theme::tr(zh, "Groups", "群组"), " (", st.groups.len, ")"));
                                let _ = trw.child(tp, btn_el(304, ACT_CTAB_BASE + 2, st.contacts_tab == chat_state::TAB_SEARCH, p),
                                    theme::tr(zh, "Find & Add", "查找添加"));
                                let _ = trw.child(tp, btn_el(305, ACT_OPEN_CREATE_GRP, true, p),
                                    theme::tr(zh, "New Group", "创建群聊"));
                            };

                            if st.contacts_tab == chat_state::TAB_FRIENDS {
                                for i in st.friends.len {
                                    if i < 12 {
                                        let f = st.friends[i];
                                        let onl = chat_state::is_user_online(st, f.user_id[..]);
                                        let nm = if f.display_name.len > 0 { f.display_name[..] }
                                                 else if f.nickname.len > 0 { f.nickname[..] }
                                                 else { f.user_id[..] };
                                        let _ = cv.container(cvp,
                                            kgpui::div(5000 + i * 4).row(8).h(40).w_full().px(12).rounded(8)
                                                .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), 1),
                                            "FriendRow") { fr, fp =>
                                            let _ = fr.child(fp, kgpui::div(5001 + i * 4).flex_1().h(24).foreground(p.ink, 13),
                                                str(nm, " · ", if onl { theme::tr(zh, "Online", "在线") } else { theme::tr(zh, "Offline", "离线") }));
                                            let _ = fr.child(fp, btn_el(5002 + i * 4, ACT_FRIEND_CHAT_BASE + i, true, p),
                                                theme::tr(zh, "Message", "发消息"));
                                            let _ = fr.child(fp, btn_el(5003 + i * 4, ACT_FRIEND_DEL_BASE + i, false, p),
                                                theme::tr(zh, "Remove", "删除"));
                                        };
                                    }
                                }
                            } else if st.contacts_tab == chat_state::TAB_GROUPS {
                                for i in st.groups.len {
                                    if i < 12 {
                                        let g = st.groups[i];
                                        let _ = cv.container(cvp,
                                            kgpui::div(6000 + i * 3).row(8).h(40).w_full().px(12).rounded(8)
                                                .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), 1),
                                            "GroupRow") { gr, gp =>
                                            let _ = gr.child(gp, kgpui::div(6001 + i * 3).flex_1().h(24).foreground(p.ink, 13),
                                                str(g.group_name[..], " (", g.member_count, ")"));
                                            let _ = gr.child(gp, btn_el(6002 + i * 3, ACT_GROUP_OPEN_BASE + i, true, p),
                                                theme::tr(zh, "Open Chat", "进入群聊"));
                                        };
                                    }
                                }
                            } else {
                                let _ = cv.container(cvp, kgpui::div(310).row(8).h(36).w_full(), "UserSearchBar") { sb, sp =>
                                    let _ = sb.child(sp, input_el(311, FLD_USER_SEARCH, active_field, p).flex_1(),
                                        if st.in_user_search.len > 0 { st.in_user_search[..] } else { theme::tr(zh, "Keyword...", "搜索用户名...") });
                                    let _ = sb.child(sp, btn_el(312, ACT_SEARCH_USERS, true, p), theme::tr(zh, "Search", "搜索"));
                                };
                                for i in st.search_results.len {
                                    if i < 10 {
                                        let u = st.search_results[i];
                                        let _ = cv.container(cvp,
                                            kgpui::div(6500 + i * 3).row(8).h(38).w_full().px(12).rounded(8)
                                                .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), 1),
                                            "SearchResRow") { sr, sp =>
                                            let _ = sr.child(sp, kgpui::div(6501 + i * 3).flex_1().h(24).foreground(p.ink, 13),
                                                str(if u.nickname.len > 0 { u.nickname[..] } else { u.user_id[..] }, " (", u.user_id[..], ")"));
                                            let _ = sr.child(sp, btn_el(6502 + i * 3, ACT_USER_ADD_BASE + i, true, p),
                                                theme::tr(zh, "Add Friend", "加好友"));
                                        };
                                    }
                                }
                            }
                        };
                    } else if st.nav == chat_state::NAV_WORKSPACE {
                        // ---- WORKSPACE VIEW ----
                        let _ = mc.container(mp, kgpui::div(400).column(12).padding(18, 16).flex_1().w_full(), "WorkspaceView") { wv, wvp =>
                            let _ = wv.child(wvp, kgpui::div(401).h(26).foreground(p.strong, 16).font_weight(600),
                                theme::tr(zh, "Workspace & Favorites", "工作台与收藏"));
                            let _ = wv.container(wvp, kgpui::div(402).row(8).h(36), "TagHeader") { th, thp =>
                                let _ = th.child(thp, kgpui::div(403).h(24).foreground(p.muted, 13),
                                    str(theme::tr(zh, "Conversation Tags: ", "会话标签: "), st.user_tags.len));
                                let _ = th.child(thp, btn_el(404, ACT_OPEN_CREATE_TAG, false, p), theme::tr(zh, "New Tag", "新建标签"));
                            };
                            let _ = wv.child(wvp, kgpui::div(405).h(24).foreground(p.muted, 13),
                                str(theme::tr(zh, "Saved Favorites: ", "收藏消息: "), st.favorites.len));
                            let _ = wv.container(wvp, kgpui::div(406).row(8).h(36).w_full(), "FeedbackBar") { fb, fbp =>
                                let _ = fb.child(fbp, input_el(407, FLD_FEEDBACK, active_field, p).flex_1(),
                                    if st.in_feedback.len > 0 { st.in_feedback[..] } else { theme::tr(zh, "Submit feedback...", "输入意见反馈...") });
                                let _ = fb.child(fbp, btn_el(408, ACT_SUBMIT_FEEDBACK, true, p), theme::tr(zh, "Submit", "提交"));
                            };
                        };
                    } else {
                        // ---- SETTINGS VIEW ----
                        let _ = mc.container(mp, kgpui::div(500).column(10).padding(18, 16).flex_1().w_full(), "SettingsView") { sv, svp =>
                            let _ = sv.child(svp, kgpui::div(501).h(26).foreground(p.strong, 16).font_weight(600),
                                theme::tr(zh, "Account & Appearance", "账号与外观设置"));
                            let _ = sv.container(svp, kgpui::div(502).row(8).h(36).w_full(), "NickRow") { nr, np =>
                                let _ = nr.child(np, input_el(503, FLD_NICK, active_field, p).flex_1(),
                                    if st.in_nick.len > 0 { st.in_nick[..] } else { theme::tr(zh, "Nickname", "昵称") });
                                let _ = nr.child(np, btn_el(504, ACT_SAVE_PROFILE, true, p), theme::tr(zh, "Save Profile", "保存资料"));
                            };
                            let _ = sv.container(svp, kgpui::div(505).row(8).h(36).w_full(), "AccentRow") { ar, ap =>
                                for a in 6 {
                                    let _ = ar.child(ap, btn_el(510 + a, ACT_ACCENT_BASE + a, st.accent == (a as! i32), p),
                                        theme::accent_label(a as! i32));
                                }
                            };
                            let _ = sv.container(svp, kgpui::div(520).row(8).h(36), "PrefRow") { pr, pp =>
                                let _ = pr.child(pp, btn_el(521, ACT_TOGGLE_THEME, false, p),
                                    if st.dark { theme::tr(zh, "Switch to Light", "切换浅色") } else { theme::tr(zh, "Switch to Dark", "切换深色") });
                                let _ = pr.child(pp, btn_el(522, ACT_TOGGLE_LANG, false, p),
                                    if zh { "English" } else { "简体中文" });
                                let _ = pr.child(pp, btn_el(523, ACT_TOGGLE_MOTION, st.reduced_motion, p),
                                    theme::tr(zh, "Reduced Motion", "减少动效"));
                            };
                        };
                    }

                    // Active Modal Overlay (inline bar at bottom when open)
                    if st.modal != chat_state::MODAL_NONE {
                        let _ = mc.container(mp,
                            kgpui::div(900).row(8).padding(14, 10).h(54).w_full()
                                .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.primary), 2),
                            "ModalBar") { md, mdp =>
                            if st.modal == chat_state::MODAL_RTC_CALL {
                                let _ = md.child(mdp, kgpui::div(901).flex_1().h(26).foreground(p.strong, 13),
                                    str(if st.rtc_room.room_type == 1 { "Video Call: " } else { "Voice Call: " },
                                        st.rtc_room.peer_name[..], " (", st.rtc_room.room_id[..], ")"));
                                let _ = md.child(mdp, btn_el(902, ACT_RTC_REFRESH, false, p), theme::tr(zh, "Refresh", "刷新"));
                                let _ = md.child(mdp, btn_el(903, ACT_RTC_HANGUP, true, p), theme::tr(zh, "Hang Up", "挂断"));
                            } else if st.modal == chat_state::MODAL_CREATE_GRP {
                                let _ = md.child(mdp, input_el(904, FLD_GROUP_NAME, active_field, p).flex_1(),
                                    if st.in_group_name.len > 0 { st.in_group_name[..] } else { theme::tr(zh, "Group name...", "输入群名称...") });
                                let _ = md.child(mdp, btn_el(905, ACT_SUBMIT_CREATE_GRP, true, p), theme::tr(zh, "Create", "创建"));
                                let _ = md.child(mdp, btn_el(906, ACT_MODAL_CLOSE, false, p), theme::tr(zh, "Cancel", "取消"));
                            } else if st.modal == chat_state::MODAL_CREATE_TAG {
                                let _ = md.child(mdp, input_el(907, FLD_TAG_NAME, active_field, p).flex_1(),
                                    if st.in_tag_name.len > 0 { st.in_tag_name[..] } else { theme::tr(zh, "Tag name...", "输入标签名...") });
                                let _ = md.child(mdp, btn_el(908, ACT_SUBMIT_CREATE_TAG, true, p), theme::tr(zh, "Create", "创建"));
                                let _ = md.child(mdp, btn_el(909, ACT_MODAL_CLOSE, false, p), theme::tr(zh, "Cancel", "取消"));
                            } else {
                                let _ = md.child(mdp, kgpui::div(910).flex_1().h(26).foreground(p.strong, 13),
                                    theme::tr(zh, "Command Palette / Details", "命令面板 / 详情"));
                                let _ = md.child(mdp, btn_el(911, ACT_MODAL_CLOSE, false, p), theme::tr(zh, "Close", "关闭"));
                            }
                        };
                    }
                };
            };
        }
    };
}
