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
const ACT_TOGGLE_SRV_CFG:    i64 = 105;
const ACT_ENTER_DEMO:        i64 = 106;
const ACT_TOGGLE_SHOW_PWD:   i64 = 107;
const ACT_BRAND_TAB_BASE:    i64 = 110; // +0..2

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
const ACT_CLEAR_TOAST:       i64 = 216;

const ACT_FILTER_BASE:       i64 = 220; // +0..3
const ACT_CTAB_BASE:         i64 = 230; // +0..2
const ACT_ACCENT_BASE:       i64 = 240; // +0..5
const ACT_TOGGLE_MOTION:     i64 = 250;

const ACT_SEND_MSG:          i64 = 301;
const ACT_RTC_AUDIO:         i64 = 302;
const ACT_RTC_VIDEO:         i64 = 303;
const ACT_RTC_HANGUP:        i64 = 304;
const ACT_RTC_REFRESH:       i64 = 305;
const ACT_CANCEL_REPLY:      i64 = 306;
const ACT_CONV_TOP:          i64 = 310;
const ACT_CONV_MUTE:         i64 = 311;
const ACT_CONV_CLEAR:        i64 = 312;
const ACT_CONV_DEL:          i64 = 313;

const ACT_MODAL_CLOSE:       i64 = 320;
const ACT_OPEN_CREATE_GRP:   i64 = 321;
const ACT_SUBMIT_CREATE_GRP: i64 = 322;
const ACT_OPEN_CREATE_TAG:   i64 = 323;
const ACT_SUBMIT_CREATE_TAG: i64 = 324;
const ACT_CMD_EXEC:          i64 = 325;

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

fn validate_live_field(st: chat_state::KChatState&, field: i32) {
    st.auth_error.clear();
    if field == FLD_ACCOUNT { let _ = chat_state::validate_account_field(st); }
    else if field == FLD_PASSWORD {
        let _ = chat_state::validate_password_field(st);
        if st.auth_mode == chat_state::AUTH_REGISTER && st.in_confirm.len > 0 {
            let _ = chat_state::validate_confirm_field(st);
        }
    } else if field == FLD_CONFIRM { let _ = chat_state::validate_confirm_field(st); }
    else if field == FLD_SERVER { let _ = chat_state::validate_server_field(st); }
    else if field == FLD_ORG { let _ = chat_state::validate_org_field(st); }
}

fn handle_text_input(st: chat_state::KChatState&, field: i32, text: const u8[:]) -> bool {
    if text.len == 0 || field == FLD_NONE { return false; }
    if field == FLD_SERVER { append_bounded_256(st.in_server, text); validate_live_field(st, field); return true; }
    if field == FLD_ORG {
        let room = 64 - st.in_org.len;
        if room > 0 { st.in_org.append(text[..(if text.len > room { room } else { text.len })]); }
        validate_live_field(st, field);
        return true;
    }
    if field == FLD_ACCOUNT { append_bounded_128(st.in_account, text); validate_live_field(st, field); return true; }
    if field == FLD_PASSWORD { append_bounded_128(st.in_password, text); validate_live_field(st, field); return true; }
    if field == FLD_CONFIRM { append_bounded_128(st.in_confirm, text); validate_live_field(st, field); return true; }
    if field == FLD_COMPOSER { append_bounded_2048(st.in_composer, text); return true; }
    if field == FLD_SEARCH { append_bounded_128(st.in_search, text); return true; }
    if field == FLD_USER_SEARCH { append_bounded_128(st.in_user_search, text); return true; }
    if field == FLD_GROUP_NAME { append_bounded_128(st.in_group_name, text); st.err_modal.clear(); return true; }
    if field == FLD_TAG_NAME { append_bounded_128(st.in_tag_name, text); st.err_modal.clear(); return true; }
    if field == FLD_NICK { append_bounded_128(st.in_nick, text); st.err_profile.clear(); return true; }
    if field == FLD_AVATAR { append_bounded_512(st.in_avatar, text); return true; }
    if field == FLD_OLD_PASS { append_bounded_128(st.in_old_pass, text); st.err_pass_change.clear(); return true; }
    if field == FLD_NEW_PASS { append_bounded_128(st.in_new_pass, text); st.err_pass_change.clear(); return true; }
    if field == FLD_FEEDBACK { append_bounded_512(st.in_feedback, text); st.err_feedback.clear(); return true; }
    if field == FLD_ANNOUNCE { append_bounded_512(st.in_announcement, text); return true; }
    if field == FLD_CMD { append_bounded_128(st.in_cmd, text); return true; }
    return false;
}

fn handle_backspace(st: chat_state::KChatState&, field: i32) -> bool {
    if field == FLD_SERVER { pop_utf8_256(st.in_server); validate_live_field(st, field); return true; }
    if field == FLD_ORG { pop_utf8_64(st.in_org); validate_live_field(st, field); return true; }
    if field == FLD_ACCOUNT { pop_utf8_128(st.in_account); validate_live_field(st, field); return true; }
    if field == FLD_PASSWORD { pop_utf8_128(st.in_password); validate_live_field(st, field); return true; }
    if field == FLD_CONFIRM { pop_utf8_128(st.in_confirm); validate_live_field(st, field); return true; }
    if field == FLD_COMPOSER { pop_utf8_2048(st.in_composer); return true; }
    if field == FLD_SEARCH { pop_utf8_128(st.in_search); return true; }
    if field == FLD_USER_SEARCH { pop_utf8_128(st.in_user_search); return true; }
    if field == FLD_GROUP_NAME { pop_utf8_128(st.in_group_name); st.err_modal.clear(); return true; }
    if field == FLD_TAG_NAME { pop_utf8_128(st.in_tag_name); st.err_modal.clear(); return true; }
    if field == FLD_NICK { pop_utf8_128(st.in_nick); st.err_profile.clear(); return true; }
    if field == FLD_AVATAR { pop_utf8_512(st.in_avatar); return true; }
    if field == FLD_OLD_PASS { pop_utf8_128(st.in_old_pass); st.err_pass_change.clear(); return true; }
    if field == FLD_NEW_PASS { pop_utf8_128(st.in_new_pass); st.err_pass_change.clear(); return true; }
    if field == FLD_FEEDBACK { pop_utf8_512(st.in_feedback); st.err_feedback.clear(); return true; }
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
    if action == ACT_AUTH_MODE_LOGIN {
        st.auth_mode = chat_state::AUTH_LOGIN;
        st.auth_error.clear();
        st.err_confirm.clear();
        return true;
    }
    if action == ACT_AUTH_MODE_REG {
        st.auth_mode = chat_state::AUTH_REGISTER;
        st.auth_error.clear();
        return true;
    }
    if action == ACT_TOGGLE_SRV_CFG { st.show_server_cfg = !st.show_server_cfg; return true; }
    if action == ACT_TOGGLE_SHOW_PWD { st.show_password = !st.show_password; return true; }
    if action >= ACT_BRAND_TAB_BASE && action < ACT_BRAND_TAB_BASE + 3 {
        st.brand_tab = (action - ACT_BRAND_TAB_BASE) as! i32;
        if st.brand_tab == 1 {
            let _ = chat_state::check_server_health(st);
        }
        return true;
    }
    if action == ACT_ENTER_DEMO {
        chat_state::seed_demo_state(st);
        active_field = FLD_COMPOSER;
        return true;
    }
    if action == ACT_AUTH_CHECK_SRV { let _ = chat_state::check_server_health(st); return true; }
    if action == ACT_AUTH_SUBMIT {
        if chat_state::submit_auth(st, wsc) {
            active_field = FLD_COMPOSER;
        } else {
            // Auto-focus first invalid field so the user can fix it immediately
            if st.err_account.len > 0 { active_field = FLD_ACCOUNT; }
            else if st.err_password.len > 0 { active_field = FLD_PASSWORD; }
            else if st.err_confirm.len > 0 { active_field = FLD_CONFIRM; }
            else if st.err_server.len > 0 { st.show_server_cfg = true; active_field = FLD_SERVER; }
            else if st.err_org.len > 0 { st.show_server_cfg = true; active_field = FLD_ORG; }
        }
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
    if action == ACT_CLEAR_TOAST { st.toast_text.clear(); return true; }
    if action == ACT_CANCEL_REPLY {
        st.has_reply = false;
        st.reply_msg_id.clear();
        st.reply_preview.clear();
        return true;
    }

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
    if action == ACT_MODAL_CLOSE { st.modal = chat_state::MODAL_NONE; st.err_modal.clear(); return true; }
    if action == ACT_CMD_EXEC {
        let q = trim(st.in_cmd[..]);
        for i in st.conversations.len {
            if q.len == 0 || find(st.conversations[i].title[..], q) >= 0 {
                let tid = st.conversations[i].target_id;
                let ct = st.conversations[i].channel_type;
                st.modal = chat_state::MODAL_NONE;
                st.nav = chat_state::NAV_CHATS;
                chat_state::select_conversation(st, wsc, tid[..], ct);
                active_field = FLD_COMPOSER;
                return true;
            }
        }
        st.modal = chat_state::MODAL_NONE;
        return true;
    }
    if action == ACT_OPEN_CREATE_GRP {
        st.in_group_name.clear();
        st.err_modal.clear();
        st.modal = chat_state::MODAL_CREATE_GRP;
        active_field = FLD_GROUP_NAME;
        return true;
    }
    if action == ACT_SUBMIT_CREATE_GRP {
        let gname = trim(st.in_group_name[..]);
        if gname.len < 2 {
            chat_state::set128(st.err_modal, theme::tr(st.zh, "Group name min 2 chars", "群名称至少需要 2 个字符"));
            return true;
        }
        st.err_modal.clear();
        if st.session.active {
            if st.session.authorization.len == 0 {
                var grp = api_client::GroupItem { member_count: 1, my_role: 1, .. };
                var gid: u8[>..] = [];
                gid.append("grp_demo_");
                format(gid, st.groups.len + 1);
                chat_state::set128(grp.group_id, gid[..]);
                chat_state::set128(grp.group_name, gname);
                st.groups.push(grp);
                st.modal = chat_state::MODAL_NONE;
                chat_state::open_or_create_conversation(st, wsc, grp.group_id[..], 2, grp.group_name[..]);
                chat_state::notify_toast(st, theme::tr(st.zh, "Group created (Demo)", "群聊已创建 (演示)"));
                return true;
            }
            let c = chat_state::make_api(st);
            var mids: api_client::StrItem[>..] = [];
            mids.push(api_client::make_str_item(st.session.user_id[..]));
            var grp = api_client::GroupItem { .. };
            var err: u8[>..] = [];
            if api_client::create_group(c, gname, mids[..], grp, err) {
                st.groups.push(grp);
                st.modal = chat_state::MODAL_NONE;
                chat_state::open_or_create_conversation(st, wsc, grp.group_id[..], 2, grp.group_name[..]);
                chat_state::notify_toast(st, theme::tr(st.zh, "Group created", "群聊已创建"));
            } else {
                chat_state::set128(st.err_modal, err[..]);
            }
        }
        return true;
    }
    if action == ACT_OPEN_CREATE_TAG {
        st.in_tag_name.clear();
        st.err_modal.clear();
        st.modal = chat_state::MODAL_CREATE_TAG;
        active_field = FLD_TAG_NAME;
        return true;
    }
    if action == ACT_SUBMIT_CREATE_TAG {
        let tn = trim(st.in_tag_name[..]);
        if tn.len == 0 {
            chat_state::set128(st.err_modal, theme::tr(st.zh, "Tag name is required", "请输入标签名称"));
            return true;
        }
        st.err_modal.clear();
        var q: u8[>..] = [];
        protocol::enc_user_conver_tag(tn, tn, q);
        let _ = ws_client::query(wsc, "create_tag", "create_user_conver_tags", "", q[..]);
        var item = protocol::ConverTagPb { .. };
        protocol::set_s64(item.tag, tn);
        protocol::set_s128(item.tag_name, tn);
        st.user_tags.push(item);
        st.modal = chat_state::MODAL_NONE;
        chat_state::notify_toast(st, theme::tr(st.zh, "Tag created", "标签已创建"));
        return true;
    }
    if action == ACT_SEARCH_USERS && st.session.active {
        let kw = trim(st.in_user_search[..]);
        if kw.len == 0 {
            chat_state::notify_toast(st, theme::tr(st.zh, "Enter username to search", "请输入搜索关键词"));
            return true;
        }
        if st.session.authorization.len == 0 {
            st.search_results.clear();
            var u = api_client::UserItem { .. };
            chat_state::set128(u.user_id, kw);
            chat_state::set128(u.nickname, kw);
            st.search_results.push(u);
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        let _ = api_client::search_users(c, kw, st.search_results, err);
        return true;
    }
    if action == ACT_SAVE_PROFILE && st.session.active {
        let nk = trim(st.in_nick[..]);
        if nk.len == 0 {
            chat_state::set128(st.err_profile, theme::tr(st.zh, "Nickname cannot be empty", "昵称不能为空"));
            return true;
        }
        st.err_profile.clear();
        if st.session.authorization.len == 0 {
            chat_state::set128(st.session.nickname, nk);
            chat_state::notify_toast(st, theme::tr(st.zh, "Profile saved", "资料已保存"));
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if api_client::update_profile(c, nk, trim(st.in_avatar[..]), err) {
            chat_state::set128(st.session.nickname, nk);
            chat_state::set512(st.session.avatar, trim(st.in_avatar[..]));
            chat_state::notify_toast(st, theme::tr(st.zh, "Profile saved", "资料已保存"));
        } else {
            chat_state::set128(st.err_profile, err[..]);
        }
        return true;
    }
    if action == ACT_SAVE_PASS && st.session.active {
        if st.in_old_pass.len == 0 {
            chat_state::set128(st.err_pass_change, theme::tr(st.zh, "Current password is required", "请输入当前密码"));
            active_field = FLD_OLD_PASS;
            return true;
        }
        if st.in_new_pass.len < 4 {
            chat_state::set128(st.err_pass_change, theme::tr(st.zh, "New password min 4 chars", "新密码至少需要 4 位字符"));
            active_field = FLD_NEW_PASS;
            return true;
        }
        st.err_pass_change.clear();
        if st.session.authorization.len == 0 {
            st.in_old_pass.clear();
            st.in_new_pass.clear();
            chat_state::notify_toast(st, theme::tr(st.zh, "Password updated (Demo)", "密码已修改 (演示)"));
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if api_client::update_password(c, st.in_old_pass[..], st.in_new_pass[..], err) {
            st.in_old_pass.clear();
            st.in_new_pass.clear();
            chat_state::notify_toast(st, theme::tr(st.zh, "Password updated", "密码已修改"));
        } else {
            chat_state::set128(st.err_pass_change, err[..]);
        }
        return true;
    }
    if action == ACT_SUBMIT_FEEDBACK && st.session.active {
        let fb = trim(st.in_feedback[..]);
        if fb.len == 0 {
            chat_state::set128(st.err_feedback, theme::tr(st.zh, "Please enter feedback first", "请先输入反馈内容"));
            return true;
        }
        st.err_feedback.clear();
        if st.session.authorization.len == 0 {
            st.in_feedback.clear();
            chat_state::notify_toast(st, theme::tr(st.zh, "Feedback submitted (Demo)", "反馈已提交 (演示)"));
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if api_client::submit_feedback(c, fb, err) {
            st.in_feedback.clear();
            chat_state::notify_toast(st, theme::tr(st.zh, "Feedback submitted", "反馈已提交"));
        } else {
            chat_state::set128(st.err_feedback, err[..]);
        }
        return true;
    }
    if action == ACT_SAVE_ANNOUNCE && st.has_active_conv && st.active_ch_type == 2 && st.session.active {
        let ann = trim(st.in_announcement[..]);
        if st.session.authorization.len == 0 {
            chat_state::set512(st.group_announce, ann);
            chat_state::notify_toast(st, theme::tr(st.zh, "Announcement updated", "群公告已更新"));
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if api_client::set_group_announcement(c, st.active_target[..], ann, err) {
            chat_state::set512(st.group_announce, ann);
            chat_state::notify_toast(st, theme::tr(st.zh, "Announcement updated", "群公告已更新"));
        } else {
            chat_state::notify_toast(st, err[..]);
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

// ---- Keyboard Field Cycling (Tab Ergonomics) ----

fn next_auth_field(st: const chat_state::KChatState&, current: i32) -> i32 {
    if current == FLD_ACCOUNT { return FLD_PASSWORD; }
    if current == FLD_PASSWORD {
        if st.auth_mode == chat_state::AUTH_REGISTER { return FLD_CONFIRM; }
        if st.show_server_cfg { return FLD_SERVER; }
        return FLD_ACCOUNT;
    }
    if current == FLD_CONFIRM {
        return if st.show_server_cfg { FLD_SERVER } else { FLD_ACCOUNT };
    }
    if current == FLD_SERVER { return FLD_ORG; }
    return FLD_ACCOUNT;
}

// ---- HiDPI Scaling & Reusable Zeron Element Builders ----

fn dp(v: f32, dpi: f32) -> f32 {
    return v * dpi;
}

// Live pointer motion. Headless tests leave this disabled so hover stays an
// instant fill swap driven by kgpui paint. The desktop loop enables it and
// rebuilds for 180ms cubic ease-out transitions.
struct Motion {
    enabled:  bool,
    hover:    i64,
    prev:     i64,
    capture:  i64,
    t:        f32 = 1,
    prev_t:   f32,
    start_ms: i64,
    caret_on: bool = true,
    reduced:  bool,
}

var ui_motion = Motion { t: 1, caret_on: true, .. };

fn mix_ch(a: u8, b: u8, t: f32) -> u8 {
    let v = a + (b - a) * t;
    if v <= 0 { return 0; }
    if v >= 255 { return 255; }
    return (v + 0.5) as! u8;
}

fn mix_color(a: kgpui::Color, b: kgpui::Color, t: f32) -> kgpui::Color {
    var tt = t;
    if tt < 0 { tt = 0; }
    if tt > 1 { tt = 1; }
    return kgpui::Color { mix_ch(a.r, b.r, tt), mix_ch(a.g, b.g, tt), mix_ch(a.b, b.b, tt) };
}

fn hover_amount(id: i64) -> f32 {
    if ui_motion.hover == id { return ui_motion.t; }
    if ui_motion.prev == id { return ui_motion.prev_t; }
    return 0;
}

fn paint_tone(el: kgpui::Element, id: i64, rest: kgpui::Color, hover: kgpui::Color, press: kgpui::Color) -> kgpui::Element {
    if !ui_motion.enabled {
        return el.bg(kgpui::rgba(rest)).hover(kgpui::rgba(hover)).pressed(kgpui::rgba(press));
    }
    var fill = rest;
    if ui_motion.capture == id && ui_motion.hover == id {
        fill = press;
    } else {
        fill = mix_color(rest, hover, hover_amount(id));
    }
    // Match hover fill to the displayed color so kgpui's instant hover swap
    // cannot jump ahead of the 180ms transition.
    return el.bg(kgpui::rgba(fill)).hover(kgpui::rgba(fill)).pressed(kgpui::rgba(press));
}

fn tick_motion(hover: i64, capture: i64, now_ms: i64, reduced: bool, focused: bool) -> bool {
    var dirty = false;
    ui_motion.enabled = true;
    ui_motion.reduced = reduced;
    if hover != ui_motion.hover {
        ui_motion.prev = ui_motion.hover;
        ui_motion.prev_t = if reduced { 0 } else { ui_motion.t };
        ui_motion.hover = hover;
        ui_motion.t = if reduced { 1 } else { 0 };
        ui_motion.start_ms = now_ms;
        dirty = true;
    }
    if capture != ui_motion.capture {
        ui_motion.capture = capture;
        dirty = true;
    }
    if reduced {
        if ui_motion.t != 1 || ui_motion.prev != 0 || ui_motion.prev_t != 0 {
            ui_motion.t = 1;
            ui_motion.prev = 0;
            ui_motion.prev_t = 0;
            dirty = true;
        }
    } else if ui_motion.t < 1 || ui_motion.prev_t > 0 {
        var phase: f32 = 0;
        if now_ms > ui_motion.start_ms {
            phase = (now_ms - ui_motion.start_ms) / 180.0;
        }
        if phase > 1 { phase = 1; }
        let u = 1 - phase;
        let eased = 1 - u * u * u;
        if eased != ui_motion.t { dirty = true; }
        ui_motion.t = eased;
        ui_motion.prev_t = if ui_motion.prev > 0 { 1 - eased } else { 0 };
        if eased >= 1 {
            ui_motion.t = 1;
            ui_motion.prev = 0;
            ui_motion.prev_t = 0;
        }
    }
    var caret = true;
    if focused && !reduced {
        caret = ((now_ms / 530) % 2) == 0;
    }
    if caret != ui_motion.caret_on {
        ui_motion.caret_on = caret;
        dirty = true;
    }
    return dirty;
}

fn first_initial(name: const u8[:], out: u8[>..]&) {
    out.clear();
    if name.len == 0 { out.push('K'); return; }
    let b0 = name[0];
    if b0 < 0x80 {
        let ch: u8 = if b0 >= 'a' && b0 <= 'z' { b0 - 32 } else { b0 };
        out.push(ch);
        return;
    }
    var n: i64 = 1;
    if (b0 & 0xe0) == 0xc0 { n = 2; }
    else if (b0 & 0xf0) == 0xe0 { n = 3; }
    else if (b0 & 0xf8) == 0xf0 { n = 4; }
    if n > name.len { n = name.len; }
    out.append(name[..n]);
}

fn btn_base(id: i64, action: i64, primary: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if primary { p.primary } else { p.chip };
    let hv = if primary { p.primary_hover } else { p.hover };
    let pr = if primary { p.primary_pressed } else { p.line_strong };
    let fg = if primary { p.on_primary } else { p.ink };
    return paint_tone(
            kgpui::div(id)
                .h(dp(36, dpi))
                .px(dp(12, dpi))
                .rounded(dp(8, dpi)),
            id, fill, hv, pr)
        .outline(kgpui::rgba(if primary { p.primary } else { p.line }), dp(1, dpi))
        .foreground(fg, dp(13, dpi))
        .font_weight(if primary { 600 } else { 500 })
        .focus_ring(p.primary)
        .on_click(action);
}

fn btn_w(id: i64, action: i64, primary: bool, width: f32, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return btn_base(id, action, primary, p, dpi).w(dp(width, dpi));
}

fn btn_flex(id: i64, action: i64, primary: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return btn_base(id, action, primary, p, dpi).flex_1();
}

fn btn_full(id: i64, action: i64, primary: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return btn_base(id, action, primary, p, dpi).w_full();
}

fn btn_full_danger(id: i64, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return paint_tone(
            kgpui::div(id)
                .h(dp(36, dpi))
                .w_full()
                .px(dp(12, dpi))
                .rounded(dp(8, dpi)),
            id, p.chip, p.hover, p.line_strong)
        .outline(kgpui::rgba(p.line), dp(1, dpi))
        .foreground(p.danger, dp(13, dpi))
        .font_weight(500)
        .on_click(action);
}

fn btn_sm(id: i64, action: i64, primary: bool, width: f32, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if primary { p.primary } else { p.chip };
    let hv = if primary { p.primary_hover } else { p.hover };
    let pr = if primary { p.primary_pressed } else { p.line_strong };
    let fg = if primary { p.on_primary } else { p.muted };
    return paint_tone(
            kgpui::div(id)
                .h(dp(24, dpi))
                .w(dp(width, dpi))
                .px(dp(6, dpi))
                .rounded(dp(6, dpi)),
            id, fill, hv, pr)
        .foreground(fg, dp(11, dpi))
        .font_weight(500)
        .focus_ring(p.primary)
        .on_click(action);
}

fn btn_quiet(id: i64, action: i64, active: bool, width: f32, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let rest = if active { p.chip } else { p.card };
    return paint_tone(
            kgpui::div(id)
                .h(dp(22, dpi))
                .w(dp(width, dpi))
                .px(dp(4, dpi))
                .rounded(dp(6, dpi)),
            id, rest, p.hover, p.chip)
        .foreground(if active { p.ink } else { p.faint }, dp(11, dpi))
        .font_weight(if active { 600 } else { 500 })
        .on_click(action);
}

fn btn_text(id: i64, action: i64, width: f32, danger: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return paint_tone(
            kgpui::div(id)
                .h(dp(32, dpi))
                .w(dp(width, dpi))
                .px(dp(8, dpi))
                .rounded(dp(8, dpi)),
            id, p.card, p.hover, p.chip)
        .foreground(if danger { p.danger } else { p.ink }, dp(13, dpi))
        .font_weight(500)
        .on_click(action);
}

fn btn_ghost(id: i64, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return paint_tone(
            kgpui::div(id)
                .h(dp(28, dpi))
                .px(dp(10, dpi))
                .rounded(dp(8, dpi)),
            id, p.canvas, p.hover, p.chip)
        .foreground(p.muted, dp(12, dpi))
        .font_weight(500)
        .on_click(action);
}

fn rail_btn(id: i64, action: i64, active: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if active { p.chip } else { p.rail };
    let hv = if active { p.hover } else { p.rail_hover };
    let fg = if active { p.strong } else { p.rail_muted };
    return paint_tone(
            kgpui::div(id)
                .h(dp(52, dpi))
                .w_full()
                .px(dp(4, dpi))
                .rounded(dp(8, dpi)),
            id, fill, hv, p.chip)
        .foreground(fg, dp(11, dpi))
        .font_weight(if active { 600 } else { 500 })
        .on_click(action);
}

fn seg_btn(id: i64, action: i64, active: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if active { p.card } else { p.tray };
    let hv = if active { p.card } else { p.hover };
    let fg = if active { p.strong } else { p.muted };
    var el = paint_tone(
            kgpui::div(id)
                .h(dp(28, dpi))
                .flex_1()
                .rounded(dp(6, dpi)),
            id, fill, hv, p.chip)
        .foreground(fg, dp(12, dpi))
        .font_weight(if active { 600 } else { 500 })
        .on_click(action);
    if active {
        el = el.outline(kgpui::rgba(p.line), dp(1, dpi));
    }
    return el;
}

fn field_label(id: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return kgpui::div(id).h(dp(18, dpi)).w_full().text_left().foreground(p.muted, dp(12, dpi)).font_weight(500);
}

fn input_el_state(id: i64, field_id: i32, active_field: i32, has_val: bool, has_err: bool, is_valid: bool,
                  p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let focused = active_field == field_id;
    let border = if has_err { p.danger }
                 else if focused { p.primary }
                 else { p.line_strong };
    let bw = if has_err || focused { 2 } else { 1 };
    let fg = if has_val { p.ink } else { p.faint };
    let _ = is_valid;
    return kgpui::div(id)
        .h(dp(40, dpi))
        .w_full()
        .px(dp(12, dpi))
        .rounded(dp(8, dpi))
        .text_left()
        .bg(kgpui::rgba(p.tray))
        .hover(kgpui::rgba(p.tray))
        .outline(kgpui::rgba(border), dp(bw, dpi))
        .foreground(fg, dp(14, dpi))
        .on_click(ACT_FIELD_BASE + field_id);
}

fn input_el(id: i64, field_id: i32, active_field: i32, has_val: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return input_el_state(id, field_id, active_field, has_val, false, false, p, dpi);
}

fn tech_card_btn(id: i64, action: i64, active: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let bg_col = if active { p.card } else { p.canvas };
    var el = paint_tone(
            kgpui::div(id)
                .h(dp(36, dpi))
                .w_full()
                .px(dp(12, dpi))
                .rounded(dp(8, dpi))
                .text_left(),
            id, bg_col, p.hover, p.chip)
        .foreground(if active { p.strong } else { p.muted }, dp(13, dpi))
        .font_weight(if active { 600 } else { 500 })
        .on_click(action);
    if active {
        el = el.outline(kgpui::rgba(p.line), dp(1, dpi));
    }
    return el;
}

fn mask_password(raw: const u8[:], out: u8[>..]&) {
    out.clear();
    for _ in raw.len { out.append("•"); }
}

fn format_input_display(val: const u8[:], placeholder: const u8[:], focused: bool, out: u8[>..]&) {
    out.clear();
    let show_caret = focused && ui_motion.caret_on;
    if val.len > 0 {
        out.append(val);
        if show_caret { out.append("|"); }
    } else if focused {
        if show_caret { out.append("|"); }
        out.append(placeholder);
    } else {
        out.append(placeholder);
    }
}

fn bubble_width(text: const u8[:]) -> f32 {
    var w: f32 = 36;
    var i: i64 = 0;
    while i < text.len {
        let b = text[i];
        if b < 0x80 {
            w += 8;
            i += 1;
        } else if (b & 0xe0) == 0xc0 {
            w += 14;
            i += 2;
        } else if (b & 0xf0) == 0xe0 {
            w += 14;
            i += 3;
        } else {
            w += 16;
            i += 4;
        }
        if i > text.len { i = text.len; }
    }
    if w < 72 { w = 72; }
    if w > 420 { w = 420; }
    return w;
}

fn bubble_el(id: i64, outgoing: bool, recalled: bool, text: const u8[:], p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if recalled { p.tray } else if outgoing { p.primary } else { p.bubble_in };
    let fg = if recalled { p.muted } else if outgoing { p.on_primary } else { p.ink };
    return kgpui::div(id)
        .min_h(dp(36, dpi))
        .w(dp(bubble_width(text), dpi))
        .max_w(dp(420, dpi))
        .px(dp(12, dpi))
        .py(dp(8, dpi))
        .rounded(dp(12, dpi))
        .text_left()
        .whitespace_normal()
        .bg(kgpui::rgba(fill))
        .foreground(fg, dp(14, dpi));
}

// ---- Main Declarative View Renderer (DPI-Aware for macOS Retina 2x & 1x) ----

fn render_kchat(ui: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&,
                viewport: kgpui::Rect, st: const chat_state::KChatState&, active_field: i32,
                dpi: f32 = 1.0, faces: const kgpui::TrueTypeFace[:] = [],
                font_size: f32 = 14.0, font_scale: i64 = 1) -> bool {
    let p = theme::palette(st.dark, st.accent);
    let zh = st.zh;

    return ui.render_elements(tree, state, viewport) { draft =>
        if !st.session.active {
            let _ = draft.container(-1,
                kgpui::div(1).column(0).w_full().h_full().bg(kgpui::rgba(p.canvas)),
                "KChat Auth") { body, root =>

                let _ = body.container(root,
                    kgpui::div(2).row(8).justify_end().items_center().padding(dp(20, dpi), dp(16, dpi)).h(dp(52, dpi)).w_full(),
                    "AuthTopBar") { top, tp =>
                    let _ = top.child(tp, btn_ghost(15, ACT_TOGGLE_THEME, p, dpi).w(dp(64, dpi)),
                        if st.dark { theme::tr(zh, "Light", "浅色") } else { theme::tr(zh, "Dark", "深色") });
                    let _ = top.child(tp, btn_ghost(16, ACT_TOGGLE_LANG, p, dpi).w(dp(56, dpi)),
                        if zh { "EN" } else { "中文" });
                };

                let _ = body.container(root,
                    kgpui::div(3).column(0).items_center().justify_center().flex_1().w_full().padding(dp(24, dpi), dp(8, dpi)),
                    "AuthCenter") { ctr, cp =>
                    let _ = ctr.container(cp,
                        kgpui::div(4).row(0).w(dp(800, dpi)).min_h(dp(520, dpi)).rounded(dp(12, dpi))
                            .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)).overflow_hidden(),
                        "AuthSplitCard") { split, sp =>

                        let _ = split.container(sp,
                            kgpui::div(5).column(dp(14, dpi)).padding(dp(36, dpi), dp(32, dpi)).w(dp(320, dpi)).h_full()
                                .bg(kgpui::rgba(p.canvas))
                                .outline(kgpui::rgba(p.line), dp(1, dpi)),
                            "BrandPanel") { bp, bpp =>
                            let _ = bp.container(bpp, kgpui::div(6).row(dp(10, dpi)).items_center().h(dp(36, dpi)).w_full(), "BrandRow") { br, brp =>
                                let _ = br.child(brp,
                                    kgpui::div(7).w(dp(28, dpi)).h(dp(28, dpi)),
                                    "");
                                let _ = br.child(brp,
                                    kgpui::div(72).flex_1().h(dp(20, dpi)).text_left()
                                        .foreground(p.muted, dp(12, dpi)).font_weight(600),
                                    "KENSE OS");
                            };
                            let _ = bp.child(bpp,
                                kgpui::div(10).h(dp(32, dpi)).w_full().text_left()
                                    .foreground(p.strong, dp(24, dpi)).font_weight(600),
                                "KChat");
                            let _ = bp.child(bpp,
                                kgpui::div(11).min_h(dp(44, dpi)).w_full().text_left().whitespace_normal()
                                    .foreground(p.muted, dp(14, dpi)),
                                theme::tr(zh, "Team messaging for Kense OS. Pick up a conversation after you sign in.", "面向团队的即时消息。登录后即可继续会话。"));

                            let _ = bp.container(bpp, kgpui::div(8).column(dp(8, dpi)).w_full(), "BrandHighlights") { bh, bhp =>
                                let _ = bh.child(bhp, tech_card_btn(81, ACT_BRAND_TAB_BASE + 0, st.brand_tab == 0, p, dpi),
                                    theme::tr(zh, "Realtime conversations", "实时会话"));
                                let _ = bh.child(bhp, tech_card_btn(82, ACT_BRAND_TAB_BASE + 1, st.brand_tab == 1, p, dpi),
                                    theme::tr(zh, "Unified gateway", "统一网关"));
                                let _ = bh.child(bhp, tech_card_btn(83, ACT_BRAND_TAB_BASE + 2, st.brand_tab == 2, p, dpi),
                                    theme::tr(zh, "Native desktop client", "原生桌面客户端"));
                            };

                            let readout_txt = if st.brand_tab == 0 {
                                theme::tr(zh, "Direct and group chats stay in sync over the live connection.", "单聊与群聊通过实时连接保持同步。")
                            } else if st.brand_tab == 1 {
                                if st.gateway_online == 1 {
                                    theme::tr(zh, "Gateway is reachable. You can sign in.", "网关已连通，可以登录。")
                                } else if st.gateway_online == -1 {
                                    theme::tr(zh, "Gateway is offline. Start local services, then retry.", "网关未连通。请先启动本地服务后再试。")
                                } else {
                                    theme::tr(zh, "Check the local gateway before signing in.", "登录前可先检测本地网关。")
                                }
                            } else {
                                theme::tr(zh, "A native window with system fonts and Retina text.", "原生窗口，使用系统字体与 Retina 文本。")
                            };
                            let _ = bp.child(bpp,
                                kgpui::div(86).min_h(dp(36, dpi)).w_full().px(dp(10, dpi)).py(dp(8, dpi)).rounded(dp(8, dpi)).text_left()
                                    .whitespace_normal()
                                    .bg(kgpui::rgba(p.card))
                                    .outline(kgpui::rgba(p.line), dp(1, dpi))
                                    .foreground(p.muted, dp(12, dpi)),
                                readout_txt);

                            let _ = bp.child(bpp, kgpui::div(9).flex_1().w_full(), "");

                            let gw_color = if st.gateway_online == 1 { p.green_ink }
                                           else if st.gateway_online == -1 { p.danger }
                                           else { p.faint };
                            let gw_lbl = if st.gateway_online == 1 {
                                str(theme::tr(zh, "Gateway online", "网关已连通"))
                            } else if st.gateway_online == -1 {
                                str(theme::tr(zh, "Gateway offline · Retry", "网关未连通 · 重试"))
                            } else {
                                str(theme::tr(zh, "Check gateway", "检测网关"))
                            };
                            let _ = bp.child(bpp,
                                paint_tone(
                                    kgpui::div(84).h(dp(28, dpi)).w_full().px(dp(4, dpi)).rounded(dp(8, dpi)).text_left().truncate(),
                                    84, p.canvas, p.hover, p.chip)
                                    .foreground(gw_color, dp(12, dpi)).on_click(ACT_AUTH_CHECK_SRV),
                                gw_lbl[..]);

                            let _ = bp.child(bpp,
                                paint_tone(
                                    kgpui::div(85).h(dp(36, dpi)).w_full().rounded(dp(8, dpi)),
                                    85, p.card, p.hover, p.chip)
                                    .outline(kgpui::rgba(p.line), dp(1, dpi))
                                    .foreground(p.ink, dp(13, dpi)).font_weight(500)
                                    .on_click(ACT_ENTER_DEMO),
                                theme::tr(zh, "Open demo workspace", "打开演示工作区"));
                        };

                        let _ = split.container(sp,
                            kgpui::div(20).column(dp(10, dpi)).padding(dp(40, dpi), dp(36, dpi)).flex_1().bg(kgpui::rgba(p.card)),
                            "AuthCard") { fc, card =>

                            let _ = fc.container(card,
                                kgpui::div(12).row(dp(4, dpi)).items_center().padding(dp(3, dpi), dp(3, dpi)).h(dp(36, dpi)).w_full()
                                    .rounded(dp(8, dpi)).bg(kgpui::rgba(p.tray)),
                                "AuthMode") { mr, mparent =>
                                let _ = mr.child(mparent, seg_btn(13, ACT_AUTH_MODE_LOGIN, st.auth_mode == chat_state::AUTH_LOGIN, p, dpi),
                                    theme::tr(zh, "Sign in", "登录"));
                                let _ = mr.child(mparent, seg_btn(14, ACT_AUTH_MODE_REG, st.auth_mode == chat_state::AUTH_REGISTER, p, dpi),
                                    theme::tr(zh, "Register", "注册"));
                            };

                            let _ = fc.child(card,
                                kgpui::div(18).h(dp(30, dpi)).w_full().text_left().foreground(p.strong, dp(22, dpi)).font_weight(600),
                                if st.auth_mode == chat_state::AUTH_REGISTER {
                                    theme::tr(zh, "Create account", "创建账号")
                                } else {
                                    theme::tr(zh, "Welcome back", "欢迎回来")
                                });
                            let _ = fc.child(card,
                                kgpui::div(19).h(dp(18, dpi)).w_full().text_left().foreground(p.faint, dp(12, dpi)),
                                if st.auth_mode == chat_state::AUTH_REGISTER {
                                    theme::tr(zh, "Create an account to join this organization.", "创建账号后即可加入当前组织。")
                                } else {
                                    theme::tr(zh, "Sign in with your organization account.", "使用组织账号登录以继续会话。")
                                });

                            let acc_valid = st.in_account.len >= 2 && st.err_account.len == 0;
                            let _ = fc.child(card, field_label(27, p, dpi), theme::tr(zh, "Account", "账号"));
                            var disp_acc: u8[>..] = [];
                            format_input_display(st.in_account[..], theme::tr(zh, "Account name", "账号"), active_field == FLD_ACCOUNT, disp_acc);
                            let _ = fc.child(card, input_el_state(28, FLD_ACCOUNT, active_field, st.in_account.len > 0, st.err_account.len > 0, acc_valid, p, dpi), disp_acc[..]);
                            if st.err_account.len > 0 {
                                let _ = fc.child(card, kgpui::div(29).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(12, dpi)),
                                    st.err_account[..]);
                            }

                            let pwd_valid = st.in_password.len >= 4 && st.err_password.len == 0;
                            let pwd_str = chat_state::password_strength(st.in_password[..]);
                            let _ = fc.container(card, kgpui::div(300).row(dp(6, dpi)).items_center().h(dp(18, dpi)).w_full(), "PwdLabelRow") { plr, plp =>
                                let _ = plr.child(plp, kgpui::div(30).flex_1().h(dp(18, dpi)).text_left().foreground(p.muted, dp(12, dpi)).font_weight(500),
                                    theme::tr(zh, "Password", "密码"));
                                if st.auth_mode == chat_state::AUTH_REGISTER && pwd_str > 0 {
                                    let str_col = if pwd_str == 3 { p.green_ink } else if pwd_str == 2 { p.amber_ink } else { p.danger };
                                    let str_lbl = if pwd_str == 3 { theme::tr(zh, "Strong", "强") }
                                                  else if pwd_str == 2 { theme::tr(zh, "Medium", "中") }
                                                  else { theme::tr(zh, "Weak", "弱") };
                                    let _ = plr.child(plp, kgpui::div(301).h(dp(16, dpi)).w(dp(48, dpi)).foreground(str_col, dp(12, dpi)).font_weight(500), str_lbl);
                                }
                            };
                            var pm: u8[>..] = [];
                            if st.show_password { pm.append(st.in_password[..]); } else { mask_password(st.in_password[..], pm); }
                            var disp_pwd: u8[>..] = [];
                            format_input_display(pm[..], theme::tr(zh, "Password", "密码"), active_field == FLD_PASSWORD, disp_pwd);
                            let _ = fc.container(card, kgpui::div(310).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "PwdInputRow") { pir, pip =>
                                let _ = pir.child(pip, input_el_state(31, FLD_PASSWORD, active_field, pm.len > 0, st.err_password.len > 0, pwd_valid, p, dpi).flex_1(), disp_pwd[..]);
                                let _ = pir.child(pip, btn_w(311, ACT_TOGGLE_SHOW_PWD, false, 64, p, dpi).h(dp(40, dpi)),
                                    if st.show_password { theme::tr(zh, "Hide", "隐藏") } else { theme::tr(zh, "Show", "显示") });
                            };
                            if st.err_password.len > 0 {
                                let _ = fc.child(card, kgpui::div(32).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(12, dpi)),
                                    st.err_password[..]);
                            }

                            if st.auth_mode == chat_state::AUTH_REGISTER {
                                let cfm_valid = st.in_confirm.len >= 4 && st.in_confirm[..] == st.in_password[..];
                                let _ = fc.child(card, field_label(33, p, dpi), theme::tr(zh, "Confirm password", "确认密码"));
                                var cm: u8[>..] = [];
                                if st.show_password { cm.append(st.in_confirm[..]); } else { mask_password(st.in_confirm[..], cm); }
                                var disp_cfm: u8[>..] = [];
                                format_input_display(cm[..], theme::tr(zh, "Repeat password", "再次输入密码"), active_field == FLD_CONFIRM, disp_cfm);
                                let _ = fc.child(card, input_el_state(34, FLD_CONFIRM, active_field, cm.len > 0, st.err_confirm.len > 0, cfm_valid, p, dpi), disp_cfm[..]);
                                if st.err_confirm.len > 0 {
                                    let _ = fc.child(card, kgpui::div(35).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(12, dpi)),
                                        st.err_confirm[..]);
                                }
                            }

                            let srv_toggle_lbl = str(
                                if st.show_server_cfg { theme::tr(zh, "Hide server settings", "收起服务器设置") } else { theme::tr(zh, "Server settings", "服务器设置") },
                                "  ·  ",
                                if st.in_org.len > 0 { st.in_org[..] } else { "100001" }
                            );
                            let _ = fc.child(card,
                                paint_tone(
                                    kgpui::div(201).h(dp(28, dpi)).w_full().text_left().px(dp(2, dpi)).rounded(dp(6, dpi)),
                                    201, p.card, p.hover, p.chip)
                                    .foreground(p.muted, dp(12, dpi))
                                    .on_click(ACT_TOGGLE_SRV_CFG),
                                srv_toggle_lbl[..]);

                            if st.show_server_cfg || st.err_server.len > 0 || st.err_org.len > 0 {
                                let _ = fc.container(card,
                                    kgpui::div(202).column(dp(8, dpi)).padding(dp(12, dpi), dp(12, dpi)).w_full().rounded(dp(8, dpi))
                                        .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                    "ServerCfgBox") { sc, scp =>
                                    var disp_srv: u8[>..] = [];
                                    format_input_display(st.in_server[..], "http://127.0.0.1:9000", active_field == FLD_SERVER, disp_srv);
                                    let _ = sc.child(scp, field_label(21, p, dpi), theme::tr(zh, "Gateway URL", "网关地址"));
                                    let _ = sc.child(scp, input_el_state(22, FLD_SERVER, active_field, st.in_server.len > 0, st.err_server.len > 0, st.err_server.len == 0 && st.in_server.len > 0, p, dpi), disp_srv[..]);
                                    if st.err_server.len > 0 {
                                        let _ = sc.child(scp, kgpui::div(23).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(12, dpi)), st.err_server[..]);
                                    }

                                    let _ = sc.container(scp, kgpui::div(203).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "OrgCheckRow") { ocr, ocp =>
                                        var disp_org: u8[>..] = [];
                                        format_input_display(st.in_org[..], "100001", active_field == FLD_ORG, disp_org);
                                        let _ = ocr.child(ocp, input_el_state(25, FLD_ORG, active_field, st.in_org.len > 0, st.err_org.len > 0, st.err_org.len == 0 && st.in_org.len > 0, p, dpi).flex_1(), disp_org[..]);
                                        let _ = ocr.child(ocp, btn_w(40, ACT_AUTH_CHECK_SRV, false, 96, p, dpi).h(dp(40, dpi)),
                                            theme::tr(zh, "Check", "检测"));
                                    };
                                    if st.err_org.len > 0 {
                                        let _ = sc.child(scp, kgpui::div(26).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(12, dpi)), st.err_org[..]);
                                    }
                                };
                            }

                            if st.auth_error.len > 0 {
                                let _ = fc.child(card,
                                    kgpui::div(36).min_h(dp(32, dpi)).w_full().px(dp(10, dpi)).py(dp(6, dpi)).rounded(dp(8, dpi)).text_left()
                                        .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.danger), dp(1, dpi))
                                        .foreground(p.danger, dp(12, dpi)),
                                    st.auth_error[..]);
                            }
                            if st.server_status.len > 0 {
                                let st_col = if st.gateway_online == 1 { p.green_ink } else { p.danger };
                                let _ = fc.child(card,
                                    kgpui::div(37).h(dp(20, dpi)).w_full().text_left().foreground(st_col, dp(12, dpi)),
                                    st.server_status[..]);
                            }

                            let _ = fc.child(card,
                                paint_tone(
                                    kgpui::div(39).h(dp(40, dpi)).w_full().rounded(dp(8, dpi)),
                                    39, p.primary, p.primary_hover, p.primary_pressed)
                                    .foreground(p.on_primary, dp(14, dpi)).font_weight(600)
                                    .focus_ring(p.primary).on_click(ACT_AUTH_SUBMIT),
                                if st.auth_mode == chat_state::AUTH_REGISTER {
                                    theme::tr(zh, "Create account", "创建账号")
                                } else {
                                    theme::tr(zh, "Sign in", "登录")
                                });
                        };
                    };
                };
            };
        } else {
            let _ = draft.container(-1,
                kgpui::div(1).column(0).w_full().h_full().bg(kgpui::rgba(p.canvas)).relative(),
                "KChat Workspace") { shell, root =>

                let _ = shell.container(root,
                    kgpui::div(111).row(dp(10, dpi)).items_center().padding(dp(16, dpi), dp(0, dpi)).h(dp(44, dpi)).w_full()
                        .bg(kgpui::rgba(p.canvas)),
                    "TopBar") { tb, tbp =>
                    let _ = tb.child(tbp, kgpui::div(101).w(dp(20, dpi)).h(dp(20, dpi)), "");
                    let _ = tb.child(tbp,
                        kgpui::div(112).h(dp(22, dpi)).w(dp(72, dpi)).text_left().foreground(p.strong, dp(15, dpi)).font_weight(600),
                        "KChat");
                    var me_init: u8[>..] = [];
                    first_initial(st.session.nickname[..], me_init);
                    let _ = tb.child(tbp, kgpui::div(119).flex_1().h(dp(22, dpi)), "");
                    if st.toast_text.len > 0 {
                        let _ = tb.child(tbp,
                            paint_tone(
                                kgpui::div(113).w(dp(220, dpi)).h(dp(26, dpi)).px(dp(10, dpi)).rounded(dp(8, dpi)).text_left().truncate(),
                                113, p.card, p.hover, p.chip)
                                .outline(kgpui::rgba(p.line), dp(1, dpi))
                                .foreground(p.ink, dp(12, dpi)).on_click(ACT_CLEAR_TOAST),
                            str(st.toast_text[..], "  ×"));
                    }
                    let _ = tb.child(tbp, btn_ghost(114, ACT_OPEN_CMD, p, dpi).w(dp(72, dpi)),
                        theme::tr(zh, "Search", "搜索"));
                    let _ = tb.child(tbp, btn_ghost(115, ACT_REFRESH, p, dpi).w(dp(56, dpi)),
                        theme::tr(zh, "Sync", "同步"));
                    let _ = tb.child(tbp,
                        kgpui::div(116).w(dp(24, dpi)).h(dp(24, dpi)).rounded_full()
                            .bg(kgpui::rgba(p.primary)).foreground(p.on_primary, dp(11, dpi)).font_weight(600),
                        me_init[..]);
                    let _ = tb.child(tbp,
                        kgpui::div(117).h(dp(20, dpi)).w(dp(88, dpi)).text_left().truncate().foreground(p.ink, dp(13, dpi)).font_weight(500),
                        st.session.nickname[..]);
                };

                let _ = shell.container(root,
                    kgpui::div(110).row(0).flex_1().w_full().h_full(),
                    "BodyRow") { body, bp =>

                    let _ = body.container(bp,
                        kgpui::div(100).column(dp(6, dpi)).items_center().padding(dp(8, dpi), dp(8, dpi)).w(dp(80, dpi)).h_full()
                            .bg(kgpui::rgba(p.rail)),
                        "NavRail") { nav, np =>
                        let unread = chat_state::total_unread(st);
                        let chats_active = st.nav == chat_state::NAV_CHATS;
                        let _ = nav.container(np,
                            rail_btn(102, ACT_NAV_CHATS, chats_active, p, dpi).row(dp(4, dpi)).items_center().justify_center(),
                            "RailChats") { rb, rbp =>
                            let _ = rb.child(rbp,
                                kgpui::div(13011).h(dp(16, dpi)).w(dp(36, dpi))
                                    .foreground(if chats_active { p.strong } else { p.rail_muted }, dp(11, dpi)).font_weight(if chats_active { 600 } else { 500 }),
                                theme::tr(zh, "Chats", "消息"));
                            if unread > 0 {
                                let _ = rb.child(rbp,
                                    kgpui::div(13010).h(dp(16, dpi)).w(dp(18, dpi)).rounded_full()
                                        .bg(kgpui::rgba(p.primary)).foreground(p.on_primary, dp(10, dpi)).font_weight(600),
                                    str(unread));
                            }
                        };
                        let _ = nav.child(np, rail_btn(103, ACT_NAV_CONTACTS, st.nav == chat_state::NAV_CONTACTS, p, dpi),
                            theme::tr(zh, "People", "通讯录"));
                        let _ = nav.child(np, rail_btn(104, ACT_NAV_WORKSPACE, st.nav == chat_state::NAV_WORKSPACE, p, dpi),
                            theme::tr(zh, "Apps", "工作台"));
                        let _ = nav.child(np, kgpui::div(109).flex_1().w_full(), "");
                        let _ = nav.child(np, rail_btn(105, ACT_NAV_SETTINGS, st.nav == chat_state::NAV_SETTINGS, p, dpi),
                            theme::tr(zh, "Prefs", "设置"));
                        let _ = nav.child(np, rail_btn(108, ACT_LOGOUT, false, p, dpi), theme::tr(zh, "Exit", "退出"));
                    };

                    let _ = body.container(bp,
                        kgpui::div(118).column(0).flex_1().h_full().padding(dp(8, dpi), dp(8, dpi)),
                        "MainCol") { mc, mp =>
                        let _ = mc.container(mp,
                            kgpui::div(120).column(0).flex_1().w_full().h_full().relative()
                                .rounded(dp(12, dpi)).overflow_hidden()
                                .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                            "AppContent") { ac, acp =>

                    if st.nav == chat_state::NAV_CHATS {
                        let _ = ac.container(acp, kgpui::div(200).row(0).flex_1().w_full(), "ChatsView") { cv, cvp =>
                            let _ = cv.container(cvp,
                                kgpui::div(201).column(dp(10, dpi)).padding(dp(14, dpi), dp(12, dpi)).w(dp(280, dpi)).h_full()
                                    .bg(kgpui::rgba(p.card)),
                                "ConvSidebar") { sb, sbp =>
                                let _ = sb.container(sbp, kgpui::div(208).row(8).items_center().h(dp(28, dpi)).w_full(), "ConvHead") { chd, chdp =>
                                    let _ = chd.child(chdp,
                                        kgpui::div(209).flex_1().h(dp(22, dpi)).text_left().foreground(p.strong, dp(16, dpi)).font_weight(600),
                                        theme::tr(zh, "Messages", "消息"));
                                    let _ = chd.child(chdp, btn_sm(210, ACT_OPEN_CREATE_GRP, true, 64, p, dpi).h(dp(28, dpi)),
                                        theme::tr(zh, "New", "新建"));
                                };

                                var disp_srch: u8[>..] = [];
                                format_input_display(st.in_search[..], theme::tr(zh, "Search", "搜索会话"), active_field == FLD_SEARCH, disp_srch);
                                let _ = sb.child(sbp, input_el(202, FLD_SEARCH, active_field, st.in_search.len > 0, p, dpi).h(dp(34, dpi)), disp_srch[..]);

                                let _ = sb.container(sbp,
                                    kgpui::div(203).row(3).items_center().padding(dp(3, dpi), dp(3, dpi)).h(dp(34, dpi)).w_full()
                                        .rounded(dp(8, dpi)).bg(kgpui::rgba(p.tray)),
                                    "Filters") { fr, fp =>
                                    let _ = fr.child(fp, seg_btn(204, ACT_FILTER_BASE + 0, st.conv_filter == 0, p, dpi), theme::tr(zh, "All", "全部"));
                                    let _ = fr.child(fp, seg_btn(205, ACT_FILTER_BASE + 1, st.conv_filter == 1, p, dpi), theme::tr(zh, "Unread", "未读"));
                                    let _ = fr.child(fp, seg_btn(206, ACT_FILTER_BASE + 2, st.conv_filter == 2, p, dpi), theme::tr(zh, "Groups", "群聊"));
                                    let _ = fr.child(fp, seg_btn(207, ACT_FILTER_BASE + 3, st.conv_filter == 3, p, dpi), theme::tr(zh, "Pinned", "置顶"));
                                };

                                var shown: i64 = 0;
                                for i in st.conversations.len {
                                    let c = st.conversations[i];
                                    var ok = true;
                                    if st.conv_filter == chat_state::FILTER_UNREAD && c.unread_count <= 0 { ok = false; }
                                    if st.conv_filter == chat_state::FILTER_GROUPS && c.channel_type != 2 { ok = false; }
                                    if st.conv_filter == chat_state::FILTER_PINNED && !c.is_top { ok = false; }
                                    if st.in_search.len > 0 && find(c.title[..], st.in_search[..]) < 0 { ok = false; }
                                    if ok && shown < 12 {
                                        let is_sel = st.has_active_conv &&
                                                     st.active_target[..] == c.target_id[..] &&
                                                     st.active_ch_type == c.channel_type;
                                        var av_init: u8[>..] = [];
                                        first_initial(c.title[..], av_init);
                                        let av_bg = theme::avatar_color(c.title[..]);
                                        let row_bg = if is_sel { p.tray } else { p.card };
                                        let _ = sb.container(sbp,
                                            paint_tone(
                                                kgpui::div(1000 + i * 5).row(dp(10, dpi)).items_center().h(dp(58, dpi)).w_full()
                                                    .px(dp(8, dpi)).rounded(dp(8, dpi)),
                                                1000 + i * 5, row_bg, p.hover, p.chip)
                                                .on_click(ACT_SELECT_CONV_BASE + i),
                                            "ConvItem") { ci, cip =>
                                            let _ = ci.child(cip,
                                                kgpui::div(1001 + i * 5).w(dp(36, dpi)).h(dp(36, dpi)).rounded_full()
                                                    .bg(kgpui::rgba(av_bg)).foreground(kgpui::Color { 255, 255, 255 }, dp(14, dpi)).font_weight(600),
                                                av_init[..]);
                                            let _ = ci.container(cip, kgpui::div(1002 + i * 5).column(dp(2, dpi)).flex_1(), "ConvMeta") { cm, cmp =>
                                                let _ = cm.container(cmp, kgpui::div(1003 + i * 5).row(dp(6, dpi)).items_center().h(dp(20, dpi)).w_full(), "ConvTop") { ct, ctp =>
                                                    let _ = ct.child(ctp,
                                                        kgpui::div(1004 + i * 5).flex_1().h(dp(20, dpi)).text_left().truncate()
                                                            .foreground(p.strong, dp(13, dpi)).font_weight(600),
                                                        c.title[..]);
                                                    var conv_time: u8[>..] = [];
                                                    chat_state::format_time_short(c.sort_time, conv_time);
                                                    if conv_time.len > 0 {
                                                        let _ = ct.child(ctp,
                                                            kgpui::div(1700 + i).h(dp(16, dpi)).w(dp(40, dpi))
                                                                .foreground(p.faint, dp(11, dpi)),
                                                            conv_time[..]);
                                                    }
                                                    if c.unread_count > 0 {
                                                        let _ = ct.child(ctp,
                                                            kgpui::div(1500 + i).h(dp(18, dpi)).w(dp(22, dpi)).rounded_full()
                                                                .bg(kgpui::rgba(p.primary)).foreground(p.on_primary, dp(11, dpi)).font_weight(600),
                                                            str(c.unread_count));
                                                    } else if c.is_top {
                                                        let _ = ct.child(ctp,
                                                            kgpui::div(1500 + i).h(dp(16, dpi)).w(dp(28, dpi))
                                                                .foreground(p.faint, dp(11, dpi)),
                                                            theme::tr(zh, "Pin", "置顶"));
                                                    }
                                                };
                                                let _ = cm.child(cmp,
                                                    kgpui::div(1600 + i).h(dp(18, dpi)).w_full().text_left().truncate()
                                                        .foreground(p.muted, dp(12, dpi)),
                                                    c.preview[..]);
                                            };
                                        };
                                         shown += 1;
                                    }
                                }
                                if shown == 0 {
                                    let _ = sb.child(sbp,
                                        kgpui::div(1699).h(dp(44, dpi)).w_full().rounded(dp(8, dpi))
                                            .bg(kgpui::rgba(p.tray))
                                            .foreground(p.muted, dp(12, dpi)),
                                        theme::tr(zh, "No matching conversations", "暂无匹配的会话"));
                                }
                            };

                            let _ = cv.child(cvp, kgpui::div(219).w(dp(1, dpi)).h_full().bg(kgpui::rgba(p.line)), "");

                            let _ = cv.container(cvp,
                                kgpui::div(220).column(0).flex_1().h_full().overflow_hidden()
                                    .bg(kgpui::rgba(p.card)),
                                "ChatStage") { cs, csp =>
                                if !st.has_active_conv {
                                    let _ = cs.container(csp, kgpui::div(221).column(8).items_center().justify_center().flex_1().w_full(), "EmptyChat") { ec, ecp =>
                                        let _ = ec.child(ecp, kgpui::div(2211).h(dp(28, dpi)).w(dp(360, dpi)).foreground(p.strong, dp(16, dpi)).font_weight(600),
                                            theme::tr(zh, "Select a conversation", "选择一个会话"));
                                        let _ = ec.child(ecp, kgpui::div(2212).h(dp(20, dpi)).w(dp(360, dpi)).foreground(p.muted, dp(13, dpi)),
                                            theme::tr(zh, "Pick a chat on the left, or start a new group.", "从左侧选择会话，或新建一个群聊。"));
                                    };
                                } else {
                                    var act_init: u8[>..] = [];
                                    first_initial(st.active_title[..], act_init);
                                    let act_av = theme::avatar_color(st.active_title[..]);
                                    let _ = cs.container(csp,
                                        kgpui::div(222).row(dp(10, dpi)).items_center().h(dp(56, dpi)).w_full()
                                            .padding(dp(16, dpi), dp(8, dpi)).bg(kgpui::rgba(p.card)),
                                        "ChatHeader") { ch, chp =>
                                        let _ = ch.child(chp,
                                            kgpui::div(2221).w(dp(32, dpi)).h(dp(32, dpi)).rounded_full()
                                                .bg(kgpui::rgba(act_av)).foreground(kgpui::Color { 255, 255, 255 }, dp(13, dpi)).font_weight(600),
                                            act_init[..]);
                                        let _ = ch.container(chp, kgpui::div(2222).column(dp(1, dpi)).flex_1(), "ChatTitleCol") { ctc, ctcp =>
                                            let _ = ctc.child(ctcp,
                                                kgpui::div(223).h(dp(20, dpi)).w_full().text_left().foreground(p.strong, dp(15, dpi)).font_weight(600),
                                                st.active_title[..]);
                                            let peer_online = st.active_ch_type != 2 && chat_state::is_user_online(st, st.active_target[..]);
                                            let _ = ctc.child(ctcp,
                                                kgpui::div(2231).h(dp(16, dpi)).w_full().text_left()
                                                    .foreground(if peer_online { p.green_ink } else { p.faint }, dp(12, dpi)),
                                                if st.active_ch_type == 2 {
                                                    theme::tr(zh, "Group", "群聊")
                                                } else if peer_online {
                                                    theme::tr(zh, "Online", "在线")
                                                } else {
                                                    theme::tr(zh, "Direct message", "单聊")
                                                });
                                        };
                                        let _ = ch.child(chp, btn_sm(224, ACT_RTC_AUDIO, false, 52, p, dpi).h(dp(28, dpi)), theme::tr(zh, "Voice", "语音"));
                                        let _ = ch.child(chp, btn_sm(225, ACT_RTC_VIDEO, false, 52, p, dpi).h(dp(28, dpi)), theme::tr(zh, "Video", "视频"));
                                        let _ = ch.child(chp, btn_sm(227, ACT_TOGGLE_INSPECTOR, st.inspector_open, 52, p, dpi).h(dp(28, dpi)),
                                            theme::tr(zh, "Info", "详情"));
                                    };

                                    if st.top_msg_text.len > 0 {
                                        let _ = cs.child(csp,
                                            kgpui::div(228).h(dp(30, dpi)).w_full().px(dp(16, dpi)).text_left().truncate()
                                                .bg(kgpui::rgba(p.tray)).foreground(p.muted, dp(12, dpi)),
                                            str(theme::tr(zh, "Pinned: ", "置顶："), st.top_msg_text[..]));
                                    }

                                    let _ = cs.child(csp, kgpui::div(229).h(dp(1, dpi)).w_full().bg(kgpui::rgba(p.line)), "");

                                    let _ = cs.container(csp,
                                        kgpui::div(230).column(dp(12, dpi)).justify_end().padding(dp(20, dpi), dp(16, dpi)).flex_1().w_full().overflow_hidden(),
                                        "MessageList") { ml, mlp =>
                                        var match_total: i64 = 0;
                                        for i in st.messages.len {
                                            if st.messages[i].conv_target[..] == st.active_target[..] && st.messages[i].channel_type == st.active_ch_type {
                                                match_total += 1;
                                            }
                                        }
                                        let skip_before: i64 = if match_total > 12 { match_total - 12 } else { 0 };
                                        var seen_m: i64 = 0;
                                        var last_sender_send: bool = false;
                                        var last_sender_len: i64 = 0;
                                        var grouped_run: bool = false;
                                        for i in st.messages.len {
                                            let m = st.messages[i];
                                            if m.conv_target[..] == st.active_target[..] && m.channel_type == st.active_ch_type {
                                                let should_draw = seen_m >= skip_before;
                                                seen_m += 1;
                                                if !should_draw { continue; }
                                                grouped_run = last_sender_len > 0 && last_sender_send == m.is_send;
                                                last_sender_send = m.is_send;
                                                last_sender_len = 1;
                                                let body_txt = if m.is_recalled {
                                                    str(theme::tr(zh, "Message recalled", "消息已撤回"))
                                                } else {
                                                    str(m.text[..], if m.is_edited { theme::tr(zh, " (edited)", "（已编辑）") } else { "" })
                                                };
                                                let rcnt = chat_state::count_reactions(st, m.msg_id[..]);
                                                let reacted = chat_state::user_reacted(st, m.msg_id[..]);
                                                let react_lbl = if rcnt > 0 { str(rcnt) } else { str("+1") };
                                                var msg_time: u8[>..] = [];
                                                chat_state::format_time_short(m.msg_time, msg_time);
                                                if m.is_send {
                                                    let _ = ml.container(mlp,
                                                        kgpui::div(2000 + i * 12).column(dp(4, dpi)).items_end().w_full(),
                                                        "OutMsgRow") { mr, mrp =>
                                                        if m.reply_preview.len > 0 && !m.is_recalled {
                                                            let _ = mr.child(mrp,
                                                                kgpui::div(2011 + i * 12).h(dp(18, dpi)).max_w(dp(420, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).text_left().truncate()
                                                                    .bg(kgpui::rgba(p.tray)).foreground(p.muted, dp(11, dpi)),
                                                                str(theme::tr(zh, "Reply: ", "回复："), m.reply_preview[..]));
                                                        }
                                                        let _ = mr.child(mrp, bubble_el(2001 + i * 12, true, m.is_recalled, body_txt[..], p, dpi), body_txt[..]);
                                                        if !m.is_recalled && m.msg_id.len > 0 {
                                                            let _ = mr.container(mrp, kgpui::div(12000 + i).row(dp(2, dpi)).items_center().justify_end().h(dp(22, dpi)), "OutActs") { ar, arp =>
                                                                if msg_time.len > 0 {
                                                                    let _ = ar.child(arp,
                                                                        kgpui::div(12200 + i).h(dp(16, dpi)).w(dp(40, dpi)).foreground(p.faint, dp(11, dpi)),
                                                                        msg_time[..]);
                                                                }
                                                                if m.is_read {
                                                                    let _ = ar.child(arp,
                                                                        kgpui::div(2005 + i * 12).h(dp(16, dpi)).w(dp(32, dpi)).foreground(p.faint, dp(11, dpi)),
                                                                        theme::tr(zh, "Read", "已读"));
                                                                }
                                                                let _ = ar.child(arp, btn_quiet(2002 + i * 12, ACT_MSG_REACT_BASE + i, reacted, if rcnt > 0 { 28 } else { 32 }, p, dpi), react_lbl[..]);
                                                                let _ = ar.child(arp, btn_quiet(2009 + i * 12, ACT_MSG_REPLY_BASE + i, false, 36, p, dpi), theme::tr(zh, "Reply", "回复"));
                                                                let _ = ar.child(arp, btn_quiet(2010 + i * 12, ACT_MSG_FAV_BASE + i, false, 36, p, dpi), theme::tr(zh, "Save", "收藏"));
                                                                let _ = ar.child(arp, btn_quiet(2003 + i * 12, ACT_MSG_PIN_BASE + i, false, 36, p, dpi), theme::tr(zh, "Pin", "置顶"));
                                                                let _ = ar.child(arp, btn_quiet(2004 + i * 12, ACT_MSG_RECALL_BASE + i, false, 36, p, dpi), theme::tr(zh, "Undo", "撤回"));
                                                            };
                                                        }
                                                    };
                                                } else {
                                                    var s_init: u8[>..] = [];
                                                    first_initial(m.sender_name[..], s_init);
                                                    let s_bg = theme::avatar_color(m.sender_name[..]);
                                                    let _ = ml.container(mlp,
                                                        kgpui::div(2000 + i * 12).row(dp(8, dpi)).items_start().w_full(),
                                                        "InMsgRow") { mr, mrp =>
                                                        if grouped_run {
                                                            let _ = mr.child(mrp, kgpui::div(2006 + i * 12).w(dp(32, dpi)).h(dp(32, dpi)), "");
                                                        } else {
                                                            let _ = mr.child(mrp,
                                                                kgpui::div(2006 + i * 12).w(dp(32, dpi)).h(dp(32, dpi)).rounded_full()
                                                                    .bg(kgpui::rgba(s_bg)).foreground(kgpui::Color { 255, 255, 255 }, dp(13, dpi)).font_weight(600),
                                                                s_init[..]);
                                                        }
                                                        let _ = mr.container(mrp, kgpui::div(2007 + i * 12).column(dp(4, dpi)).flex_1(), "InBubbleCol") { bc, bcp =>
                                                            if !grouped_run {
                                                                let _ = bc.child(bcp,
                                                                    kgpui::div(2008 + i * 12).h(dp(16, dpi)).w_full().text_left().foreground(p.muted, dp(12, dpi)).font_weight(500),
                                                                    m.sender_name[..]);
                                                            }
                                                            if m.reply_preview.len > 0 && !m.is_recalled {
                                                                let _ = bc.child(bcp,
                                                                    kgpui::div(2011 + i * 12).h(dp(18, dpi)).max_w(dp(420, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).text_left().truncate()
                                                                        .bg(kgpui::rgba(p.tray)).foreground(p.muted, dp(11, dpi)),
                                                                    str(theme::tr(zh, "Reply: ", "回复："), m.reply_preview[..]));
                                                            }
                                                            let _ = bc.child(bcp, bubble_el(2001 + i * 12, false, m.is_recalled, body_txt[..], p, dpi), body_txt[..]);
                                                            if !m.is_recalled && m.msg_id.len > 0 {
                                                                let _ = bc.container(bcp, kgpui::div(12100 + i).row(dp(2, dpi)).items_center().h(dp(22, dpi)), "InActs") { ar, arp =>
                                                                    if msg_time.len > 0 {
                                                                        let _ = ar.child(arp,
                                                                            kgpui::div(12300 + i).h(dp(16, dpi)).w(dp(40, dpi)).text_left().foreground(p.faint, dp(11, dpi)),
                                                                            msg_time[..]);
                                                                    }
                                                                    let _ = ar.child(arp, btn_quiet(2002 + i * 12, ACT_MSG_REACT_BASE + i, reacted, if rcnt > 0 { 28 } else { 32 }, p, dpi), react_lbl[..]);
                                                                    let _ = ar.child(arp, btn_quiet(2009 + i * 12, ACT_MSG_REPLY_BASE + i, false, 36, p, dpi), theme::tr(zh, "Reply", "回复"));
                                                                    let _ = ar.child(arp, btn_quiet(2010 + i * 12, ACT_MSG_FAV_BASE + i, false, 36, p, dpi), theme::tr(zh, "Save", "收藏"));
                                                                    let _ = ar.child(arp, btn_quiet(2003 + i * 12, ACT_MSG_PIN_BASE + i, false, 36, p, dpi), theme::tr(zh, "Pin", "置顶"));
                                                                };
                                                            }
                                                        };
                                                    };
                                                }
                                            }
                                        }
                                    };

                                    if st.modal == chat_state::MODAL_NONE {
                                        if st.has_reply {
                                            let _ = cs.container(csp,
                                                kgpui::div(238).row(dp(8, dpi)).items_center().h(dp(32, dpi)).w_full().px(dp(16, dpi))
                                                    .bg(kgpui::rgba(p.tray)),
                                                "ReplyBar") { rb, rbp =>
                                                let _ = rb.child(rbp,
                                                    kgpui::div(2381).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.muted, dp(12, dpi)),
                                                    str(theme::tr(zh, "Replying to: ", "正在回复："), st.reply_preview[..]));
                                                let _ = rb.child(rbp, btn_sm(2382, ACT_CANCEL_REPLY, false, 28, p, dpi), "×");
                                            };
                                        }

                                        var disp_comp: u8[>..] = [];
                                        format_input_display(st.in_composer[..], theme::tr(zh, "Write a message", "输入消息"), active_field == FLD_COMPOSER, disp_comp);
                                        let _ = cs.child(csp, kgpui::div(239).h(dp(1, dpi)).w_full().bg(kgpui::rgba(p.line)), "");
                                        let _ = cs.container(csp,
                                            kgpui::div(240).row(dp(10, dpi)).items_center().padding(dp(16, dpi), dp(12, dpi)).h(dp(64, dpi)).w_full()
                                                .bg(kgpui::rgba(p.card)),
                                            "Composer") { comp, cp =>
                                            let _ = comp.child(cp,
                                                input_el(241, FLD_COMPOSER, active_field, st.in_composer.len > 0, p, dpi).flex_1(),
                                                disp_comp[..]);
                                            let _ = comp.child(cp, btn_w(242, ACT_SEND_MSG, true, 72, p, dpi).h(dp(40, dpi)),
                                                theme::tr(zh, "Send", "发送"));
                                        };
                                    }
                                }
                            };

                            if st.inspector_open && st.has_active_conv {
                                let is_muted = chat_state::active_conv_muted(st);
                                let is_pinned = chat_state::active_conv_pinned(st);
                                var ins_init: u8[>..] = [];
                                first_initial(st.active_title[..], ins_init);
                                let _ = cv.container(cvp,
                                    kgpui::div(260).column(dp(10, dpi)).padding(dp(16, dpi), dp(16, dpi)).w(dp(240, dpi)).h_full()
                                        .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                    "Inspector") { ins, ip =>
                                    let _ = ins.container(ip, kgpui::div(2601).row(dp(10, dpi)).items_center().h(dp(44, dpi)).w_full(), "InsHead") { ih, ihp =>
                                        let _ = ih.child(ihp,
                                            kgpui::div(2602).w(dp(36, dpi)).h(dp(36, dpi)).rounded_full()
                                                .bg(kgpui::rgba(theme::avatar_color(st.active_title[..]))).foreground(kgpui::Color { 255, 255, 255 }, dp(14, dpi)).font_weight(600),
                                            ins_init[..]);
                                        let _ = ih.container(ihp, kgpui::div(2603).column(dp(2, dpi)).flex_1(), "InsTitleCol") { itc, itcp =>
                                            let _ = itc.child(itcp, kgpui::div(261).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)).font_weight(600),
                                                st.active_title[..]);
                                            let _ = itc.child(itcp, kgpui::div(2611).h(dp(16, dpi)).w_full().text_left().foreground(p.muted, dp(12, dpi)),
                                                if st.active_ch_type == 2 { theme::tr(zh, "Group", "群聊") } else { theme::tr(zh, "Direct message", "单聊") });
                                        };
                                    };
                                    let _ = ins.child(ip, btn_full(2620, ACT_CONV_TOP, is_pinned, p, dpi),
                                        if is_pinned { theme::tr(zh, "Pinned", "已置顶") } else { theme::tr(zh, "Pin conversation", "置顶会话") });
                                    let _ = ins.child(ip, btn_full(262, ACT_CONV_MUTE, is_muted, p, dpi),
                                        if is_muted { theme::tr(zh, "Muted", "已免打扰") } else { theme::tr(zh, "Mute", "免打扰") });
                                    let _ = ins.child(ip, btn_full_danger(263, ACT_CONV_CLEAR, p, dpi), theme::tr(zh, "Clear history", "清空记录"));
                                    let _ = ins.child(ip, btn_full_danger(264, ACT_CONV_DEL, p, dpi), theme::tr(zh, "Delete chat", "删除会话"));
                                    if st.active_ch_type == 2 {
                                        let _ = ins.child(ip, field_label(265, p, dpi), theme::tr(zh, "Announcement", "群公告"));
                                        var disp_ann: u8[>..] = [];
                                        format_input_display(st.in_announcement[..], theme::tr(zh, "Edit notice", "输入群公告"), active_field == FLD_ANNOUNCE, disp_ann);
                                        let _ = ins.child(ip, input_el(266, FLD_ANNOUNCE, active_field, st.in_announcement.len > 0, p, dpi).h(dp(34, dpi)), disp_ann[..]);
                                        let _ = ins.child(ip, btn_full(267, ACT_SAVE_ANNOUNCE, true, p, dpi), theme::tr(zh, "Save notice", "保存公告"));
                                    }
                                };
                            }
                        };
                    } else if st.nav == chat_state::NAV_CONTACTS {
                        let _ = ac.container(acp,
                            kgpui::div(300).column(dp(12, dpi)).padding(dp(20, dpi), dp(18, dpi)).flex_1().w_full()
                                .bg(kgpui::rgba(p.card)),
                            "ContactsView") { cv, cvp =>
                            let _ = cv.container(cvp, kgpui::div(301).row(dp(8, dpi)).items_center().h(dp(32, dpi)).w_full(), "ContactsHead") { hd, hp =>
                                let _ = hd.child(hp, kgpui::div(306).w(dp(4, dpi)).h(dp(18, dpi)).rounded(dp(2, dpi)).bg(kgpui::rgba(p.primary)), "");
                                let _ = hd.child(hp, kgpui::div(307).flex_1().h(dp(24, dpi)).text_left().foreground(p.strong, dp(18, dpi)).font_weight(600),
                                    theme::tr(zh, "People", "通讯录"));
                                let _ = hd.child(hp, btn_w(305, ACT_OPEN_CREATE_GRP, true, 96, p, dpi),
                                    theme::tr(zh, "New group", "创建群聊"));
                            };
                            let _ = cv.child(cvp,
                                kgpui::div(3016).h(dp(18, dpi)).w_full().text_left().foreground(p.faint, dp(12, dpi)),
                                theme::tr(zh, "Friends, groups, and people search.", "好友、群组，以及按账号查找联系人。"));
                            let _ = cv.container(cvp,
                                kgpui::div(308).row(dp(3, dpi)).items_center().padding(dp(3, dpi), dp(3, dpi)).h(dp(36, dpi)).w_full()
                                    .rounded(dp(8, dpi)).bg(kgpui::rgba(p.tray)),
                                "ContactsTabs") { trw, tp =>
                                let _ = trw.child(tp, seg_btn(302, ACT_CTAB_BASE + 0, st.contacts_tab == chat_state::TAB_FRIENDS, p, dpi),
                                    str(theme::tr(zh, "Friends", "好友"), "  ", st.friends.len));
                                let _ = trw.child(tp, seg_btn(303, ACT_CTAB_BASE + 1, st.contacts_tab == chat_state::TAB_GROUPS, p, dpi),
                                    str(theme::tr(zh, "Groups", "群组"), "  ", st.groups.len));
                                let _ = trw.child(tp, seg_btn(304, ACT_CTAB_BASE + 2, st.contacts_tab == chat_state::TAB_SEARCH, p, dpi),
                                    theme::tr(zh, "Find people", "查找添加"));
                            };

                            if st.contacts_tab == chat_state::TAB_FRIENDS {
                                if st.friends.len == 0 {
                                    let _ = cv.child(cvp,
                                        kgpui::div(5099).h(dp(56, dpi)).w_full().rounded(dp(8, dpi))
                                            .bg(kgpui::rgba(p.tray))
                                            .foreground(p.muted, dp(13, dpi)),
                                        theme::tr(zh, "No contacts yet. Use Find people to add someone.", "暂无好友。可通过「查找添加」搜索联系人。"));
                                }
                                for i in st.friends.len {
                                    if i < 10 {
                                        let f = st.friends[i];
                                        let onl = chat_state::is_user_online(st, f.user_id[..]);
                                        let nm = if f.display_name.len > 0 { f.display_name[..] }
                                                 else if f.nickname.len > 0 { f.nickname[..] }
                                                 else { f.user_id[..] };
                                        var fi: u8[>..] = [];
                                        first_initial(nm, fi);
                                        let _ = cv.container(cvp,
                                            paint_tone(
                                                kgpui::div(5000 + i * 8).row(dp(10, dpi)).items_center().h(dp(56, dpi)).w_full().px(dp(12, dpi)).rounded(dp(8, dpi)),
                                                5000 + i * 8, p.card, p.hover, p.chip),
                                            "FriendRow") { fr, fp =>
                                            let _ = fr.child(fp,
                                                kgpui::div(5004 + i * 8).w(dp(36, dpi)).h(dp(36, dpi)).rounded_full()
                                                    .bg(kgpui::rgba(theme::avatar_color(nm))).foreground(kgpui::Color { 255, 255, 255 }, dp(13, dpi)).font_weight(600),
                                                fi[..]);
                                            let _ = fr.container(fp, kgpui::div(5005 + i * 8).column(dp(2, dpi)).flex_1(), "FriendMeta") { fm, fmp =>
                                                let _ = fm.child(fmp, kgpui::div(5001 + i * 8).h(dp(20, dpi)).w_full().text_left().foreground(p.ink, dp(14, dpi)).font_weight(500), nm);
                                                let _ = fm.child(fmp, kgpui::div(5006 + i * 8).h(dp(16, dpi)).w_full().text_left().foreground(if onl { p.green_ink } else { p.faint }, dp(12, dpi)),
                                                    if onl { theme::tr(zh, "Online", "在线") } else { theme::tr(zh, "Offline", "离线") });
                                            };
                                            let _ = fr.child(fp, btn_w(5002 + i * 8, ACT_FRIEND_CHAT_BASE + i, true, 80, p, dpi),
                                                theme::tr(zh, "Message", "发消息"));
                                            let _ = fr.child(fp, btn_text(5003 + i * 8, ACT_FRIEND_DEL_BASE + i, 64, true, p, dpi),
                                                theme::tr(zh, "Remove", "删除"));
                                        };
                                    }
                                }
                            } else if st.contacts_tab == chat_state::TAB_GROUPS {
                                if st.groups.len == 0 {
                                    let _ = cv.child(cvp,
                                        kgpui::div(6099).h(dp(56, dpi)).w_full().rounded(dp(8, dpi))
                                            .bg(kgpui::rgba(p.tray))
                                            .foreground(p.muted, dp(13, dpi)),
                                        theme::tr(zh, "No groups yet. Create one to get started.", "暂无群聊。创建一个即可开始。"));
                                }
                                for i in st.groups.len {
                                    if i < 10 {
                                        let g = st.groups[i];
                                        var gi: u8[>..] = [];
                                        first_initial(g.group_name[..], gi);
                                        let _ = cv.container(cvp,
                                            paint_tone(
                                                kgpui::div(6000 + i * 8).row(dp(10, dpi)).items_center().h(dp(56, dpi)).w_full().px(dp(12, dpi)).rounded(dp(8, dpi)),
                                                6000 + i * 8, p.card, p.hover, p.chip),
                                            "GroupRow") { gr, gp =>
                                            let _ = gr.child(gp,
                                                kgpui::div(6003 + i * 8).w(dp(36, dpi)).h(dp(36, dpi)).rounded(dp(8, dpi))
                                                    .bg(kgpui::rgba(theme::avatar_color(g.group_name[..]))).foreground(kgpui::Color { 255, 255, 255 }, dp(13, dpi)).font_weight(600),
                                                gi[..]);
                                            let _ = gr.container(gp, kgpui::div(6004 + i * 8).column(dp(2, dpi)).flex_1(), "GroupMeta") { gm, gmp =>
                                                let _ = gm.child(gmp, kgpui::div(6001 + i * 8).h(dp(20, dpi)).w_full().text_left().foreground(p.ink, dp(14, dpi)).font_weight(500),
                                                    g.group_name[..]);
                                                let _ = gm.child(gmp, kgpui::div(6005 + i * 8).h(dp(16, dpi)).w_full().text_left().foreground(p.faint, dp(12, dpi)),
                                                    str(g.member_count, theme::tr(zh, " members", " 位成员")));
                                            };
                                            let _ = gr.child(gp, btn_w(6002 + i * 8, ACT_GROUP_OPEN_BASE + i, true, 88, p, dpi),
                                                theme::tr(zh, "Open", "进入"));
                                        };
                                    }
                                }
                            } else {
                                var disp_us: u8[>..] = [];
                                format_input_display(st.in_user_search[..], theme::tr(zh, "Search by account", "输入账号搜索"), active_field == FLD_USER_SEARCH, disp_us);
                                let _ = cv.container(cvp, kgpui::div(310).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "UserSearchBar") { sb, sp =>
                                    let _ = sb.child(sp, input_el(311, FLD_USER_SEARCH, active_field, st.in_user_search.len > 0, p, dpi).flex_1(), disp_us[..]);
                                    let _ = sb.child(sp, btn_w(312, ACT_SEARCH_USERS, true, 80, p, dpi).h(dp(40, dpi)), theme::tr(zh, "Search", "搜索"));
                                };
                                if st.search_results.len == 0 {
                                    let _ = cv.child(cvp,
                                        kgpui::div(6599).h(dp(50, dpi)).w_full().rounded(dp(8, dpi))
                                            .bg(kgpui::rgba(p.tray))
                                            .foreground(p.muted, dp(12, dpi)),
                                        theme::tr(zh, "Enter an account and press Search.", "输入账号后点击搜索。"));
                                }
                                for i in st.search_results.len {
                                    if i < 10 {
                                        let u = st.search_results[i];
                                        let _ = cv.container(cvp,
                                            paint_tone(
                                                kgpui::div(6500 + i * 3).row(dp(8, dpi)).items_center().h(dp(48, dpi)).w_full().px(dp(12, dpi)).rounded(dp(8, dpi)),
                                                6500 + i * 3, p.card, p.hover, p.chip),
                                            "SearchResRow") { sr, sp =>
                                            let _ = sr.child(sp, kgpui::div(6501 + i * 3).flex_1().h(dp(24, dpi)).text_left().foreground(p.ink, dp(13, dpi)),
                                                str(if u.nickname.len > 0 { u.nickname[..] } else { u.user_id[..] }, "  ·  ", u.user_id[..]));
                                            let _ = sr.child(sp, btn_w(6502 + i * 3, ACT_USER_ADD_BASE + i, true, 88, p, dpi),
                                                theme::tr(zh, "Add", "添加"));
                                        };
                                    }
                                }
                            }
                        };
                    } else if st.nav == chat_state::NAV_WORKSPACE {
                        let _ = ac.container(acp,
                            kgpui::div(400).column(dp(14, dpi)).padding(dp(20, dpi), dp(18, dpi)).flex_1().w_full()
                                .bg(kgpui::rgba(p.card)),
                            "WorkspaceView") { wv, wvp =>
                            let _ = wv.container(wvp, kgpui::div(401).row(dp(8, dpi)).items_center().h(dp(28, dpi)).w_full(), "WsHead") { hd, hp =>
                                let _ = hd.child(hp, kgpui::div(411).w(dp(4, dpi)).h(dp(18, dpi)).rounded(dp(2, dpi)).bg(kgpui::rgba(p.primary)), "");
                                let _ = hd.child(hp, kgpui::div(412).flex_1().h(dp(24, dpi)).text_left().foreground(p.strong, dp(18, dpi)).font_weight(600),
                                    theme::tr(zh, "Workspace", "工作台"));
                            };
                            let _ = wv.child(wvp,
                                kgpui::div(413).h(dp(18, dpi)).w_full().text_left().foreground(p.faint, dp(12, dpi)),
                                theme::tr(zh, "Tags, saved messages, and feedback.", "会话标签、收藏消息与意见反馈。"));

                            let _ = wv.container(wvp, kgpui::div(402).row(dp(10, dpi)).items_center().h(dp(32, dpi)).w_full(), "TagHeader") { th, thp =>
                                let _ = th.child(thp, kgpui::div(403).flex_1().h(dp(22, dpi)).text_left().foreground(p.strong, dp(14, dpi)).font_weight(600),
                                    str(theme::tr(zh, "Tags", "会话标签"), "  ", st.user_tags.len));
                                let _ = th.child(thp, btn_w(404, ACT_OPEN_CREATE_TAG, true, 96, p, dpi), theme::tr(zh, "New tag", "新建标签"));
                            };
                            let _ = wv.container(wvp, kgpui::div(410).row(dp(8, dpi)).items_center().h(dp(34, dpi)).w_full(), "TagChips") { tc, tcp =>
                                if st.user_tags.len == 0 {
                                    let _ = tc.child(tcp, kgpui::div(4101).flex_1().h(dp(28, dpi)).text_left().foreground(p.muted, dp(12, dpi)),
                                        theme::tr(zh, "No tags yet", "暂无会话标签"));
                                } else {
                                    for i in st.user_tags.len {
                                        if i < 6 {
                                            let tg = st.user_tags[i];
                                            let tlbl = if tg.tag_name.len > 0 { tg.tag_name[..] } else { tg.tag[..] };
                                            let _ = tc.child(tcp,
                                                paint_tone(
                                                    kgpui::div(7000 + i).h(dp(28, dpi)).w(dp(108, dpi)).px(dp(10, dpi)).rounded(dp(8, dpi)).truncate(),
                                                    7000 + i, p.tray, p.hover, p.chip)
                                                    .outline(kgpui::rgba(p.line), dp(1, dpi))
                                                    .foreground(p.ink, dp(12, dpi)).font_weight(500)
                                                    .on_click(ACT_TAG_DEL_BASE + i),
                                                str(tlbl, "  ×"));
                                        }
                                    }
                                }
                            };

                            let _ = wv.child(wvp, kgpui::div(405).h(dp(22, dpi)).w_full().text_left().foreground(p.strong, dp(14, dpi)).font_weight(600),
                                str(theme::tr(zh, "Saved messages", "收藏消息"), "  ", st.favorites.len));
                            if st.favorites.len == 0 {
                                let _ = wv.child(wvp,
                                    kgpui::div(4201).h(dp(44, dpi)).w_full().px(dp(14, dpi)).rounded(dp(8, dpi)).text_left()
                                        .bg(kgpui::rgba(p.tray))
                                        .foreground(p.muted, dp(12, dpi)),
                                    theme::tr(zh, "Save a message in chat to keep it here.", "在聊天中收藏消息后会出现在这里。"));
                            } else {
                                for i in st.favorites.len {
                                    if i < 4 {
                                        let fv = st.favorites[i];
                                        var fpv: u8[>..] = [];
                                        message::parse_message_preview(fv.msg.msg_type[..], fv.msg.msg_content[..], fpv);
                                        let _ = wv.child(wvp,
                                            kgpui::div(4210 + i).h(dp(42, dpi)).w_full().px(dp(14, dpi)).rounded(dp(8, dpi)).text_left().truncate()
                                                .bg(kgpui::rgba(p.tray))
                                                .foreground(p.ink, dp(13, dpi)),
                                            str(if fv.msg.sender_id.len > 0 { fv.msg.sender_id[..] } else { "KChat" }, "  ·  ", fpv[..]));
                                    }
                                }
                            }

                            let _ = wv.child(wvp, field_label(409, p, dpi), theme::tr(zh, "Feedback", "意见反馈"));
                            var disp_fb: u8[>..] = [];
                            format_input_display(st.in_feedback[..], theme::tr(zh, "Share feedback", "输入意见反馈"), active_field == FLD_FEEDBACK, disp_fb);
                            let _ = wv.container(wvp, kgpui::div(406).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "FeedbackBar") { fb, fbp =>
                                let _ = fb.child(fbp, input_el_state(407, FLD_FEEDBACK, active_field, st.in_feedback.len > 0, st.err_feedback.len > 0, false, p, dpi).flex_1(), disp_fb[..]);
                                let _ = fb.child(fbp, btn_w(408, ACT_SUBMIT_FEEDBACK, true, 80, p, dpi).h(dp(40, dpi)), theme::tr(zh, "Submit", "提交"));
                            };
                            if st.err_feedback.len > 0 {
                                let _ = wv.child(wvp, kgpui::div(4081).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(12, dpi)),
                                    st.err_feedback[..]);
                            }
                        };
                    } else {
                        let _ = ac.container(acp,
                            kgpui::div(500).column(dp(12, dpi)).padding(dp(20, dpi), dp(18, dpi)).flex_1().w_full()
                                .bg(kgpui::rgba(p.card)),
                            "SettingsView") { sv, svp =>
                            let _ = sv.container(svp, kgpui::div(501).row(dp(8, dpi)).items_center().h(dp(28, dpi)).w_full(), "SetHead") { hd, hp =>
                                let _ = hd.child(hp, kgpui::div(530).w(dp(4, dpi)).h(dp(18, dpi)).rounded(dp(2, dpi)).bg(kgpui::rgba(p.primary)), "");
                                let _ = hd.child(hp, kgpui::div(531).flex_1().h(dp(24, dpi)).text_left().foreground(p.strong, dp(18, dpi)).font_weight(600),
                                    theme::tr(zh, "Settings", "设置"));
                            };
                            let _ = sv.child(svp,
                                kgpui::div(532).h(dp(18, dpi)).w_full().text_left().foreground(p.faint, dp(12, dpi)),
                                theme::tr(zh, "Profile, password, and appearance.", "账号资料、密码与外观。"));

                            var st_init: u8[>..] = [];
                            first_initial(st.session.nickname[..], st_init);
                            let _ = sv.container(svp,
                                kgpui::div(5010).row(dp(12, dpi)).items_center().h(dp(64, dpi)).w_full().px(dp(14, dpi)).rounded(dp(8, dpi))
                                    .bg(kgpui::rgba(p.tray)),
                                "SessionCard") { sc, scp =>
                                let _ = sc.child(scp,
                                    kgpui::div(5011).w(dp(40, dpi)).h(dp(40, dpi)).rounded_full()
                                        .bg(kgpui::rgba(p.primary)).foreground(p.on_primary, dp(15, dpi)).font_weight(600),
                                    st_init[..]);
                                let _ = sc.container(scp, kgpui::div(5012).column(dp(2, dpi)).flex_1(), "SessionMeta") { sm, smp =>
                                    let _ = sm.child(smp, kgpui::div(5013).h(dp(20, dpi)).w_full().text_left().foreground(p.strong, dp(14, dpi)).font_weight(600),
                                        str(st.session.nickname[..], "  ·  ", st.session.user_id[..]));
                                    let _ = sm.child(smp,
                                        kgpui::div(5014).h(dp(16, dpi)).w_full().text_left().truncate()
                                            .foreground(if st.ws_connected { p.green_ink } else { p.muted }, dp(12, dpi)),
                                        str(st.session.org_id[..], "  ·  ", st.ws_status_text[..]));
                                };
                            };

                            let _ = sv.child(svp, field_label(5019, p, dpi), theme::tr(zh, "Display name", "显示昵称"));
                            var disp_nk: u8[>..] = [];
                            format_input_display(st.in_nick[..], theme::tr(zh, "Nickname", "输入昵称"), active_field == FLD_NICK, disp_nk);
                            let _ = sv.container(svp, kgpui::div(502).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "NickRow") { nr, np =>
                                let _ = nr.child(np, input_el_state(503, FLD_NICK, active_field, st.in_nick.len > 0, st.err_profile.len > 0, false, p, dpi).flex_1(), disp_nk[..]);
                                let _ = nr.child(np, btn_w(504, ACT_SAVE_PROFILE, true, 96, p, dpi).h(dp(40, dpi)), theme::tr(zh, "Save", "保存"));
                            };
                            if st.err_profile.len > 0 {
                                let _ = sv.child(svp, kgpui::div(5041).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(12, dpi)),
                                    st.err_profile[..]);
                            }

                            let _ = sv.child(svp, field_label(507, p, dpi), theme::tr(zh, "Password", "修改密码"));
                            var opm: u8[>..] = [];
                            var npm: u8[>..] = [];
                            mask_password(st.in_old_pass[..], opm);
                            mask_password(st.in_new_pass[..], npm);
                            var disp_op: u8[>..] = [];
                            var disp_np: u8[>..] = [];
                            format_input_display(opm[..], theme::tr(zh, "Current password", "当前密码"), active_field == FLD_OLD_PASS, disp_op);
                            format_input_display(npm[..], theme::tr(zh, "New password", "新密码"), active_field == FLD_NEW_PASS, disp_np);
                            let _ = sv.container(svp, kgpui::div(508).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "PassRow") { pwr, pwp =>
                                let _ = pwr.child(pwp, input_el_state(5081, FLD_OLD_PASS, active_field, opm.len > 0, st.err_pass_change.len > 0 && st.in_old_pass.len == 0, false, p, dpi).flex_1(), disp_op[..]);
                                let _ = pwr.child(pwp, input_el_state(5082, FLD_NEW_PASS, active_field, npm.len > 0, st.err_pass_change.len > 0 && st.in_new_pass.len < 4, st.in_new_pass.len >= 4, p, dpi).flex_1(), disp_np[..]);
                                let _ = pwr.child(pwp, btn_w(5083, ACT_SAVE_PASS, true, 96, p, dpi).h(dp(40, dpi)), theme::tr(zh, "Update", "更新"));
                            };
                            if st.err_pass_change.len > 0 {
                                let _ = sv.child(svp, kgpui::div(5084).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(12, dpi)),
                                    st.err_pass_change[..]);
                            }

                            let _ = sv.child(svp, field_label(506, p, dpi), theme::tr(zh, "Accent", "强调色"));
                            let _ = sv.container(svp, kgpui::div(505).row(dp(8, dpi)).items_center().h(dp(32, dpi)).w_full(), "AccentRow") { ar, ap =>
                                for a in 6 {
                                    let _ = ar.child(ap, btn_flex(510 + a, ACT_ACCENT_BASE + a, st.accent == (a as! i32), p, dpi),
                                        theme::accent_label(a as! i32));
                                }
                            };
                            let _ = sv.container(svp, kgpui::div(520).row(dp(8, dpi)).items_center().h(dp(32, dpi)).w_full(), "PrefRow") { pr, pp =>
                                let _ = pr.child(pp, btn_w(521, ACT_TOGGLE_THEME, false, 120, p, dpi),
                                    if st.dark { theme::tr(zh, "Light mode", "浅色模式") } else { theme::tr(zh, "Dark mode", "深色模式") });
                                let _ = pr.child(pp, btn_w(522, ACT_TOGGLE_LANG, false, 104, p, dpi),
                                    if zh { "English" } else { "简体中文" });
                                let _ = pr.child(pp, btn_w(523, ACT_TOGGLE_MOTION, st.reduced_motion, 120, p, dpi),
                                    theme::tr(zh, "Reduce motion", "减少动效"));
                            };
                        };
                    }

                    if st.modal != chat_state::MODAL_NONE {
                        let _ = ac.container(acp,
                            kgpui::div(900).absolute().left(dp(20, dpi)).right(dp(20, dpi)).bottom(dp(16, dpi))
                                .column(dp(10, dpi)).padding(dp(16, dpi), dp(14, dpi))
                                .rounded(dp(12, dpi))
                                .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                            "ModalBar") { md, mdp =>
                            let modal_title = if st.modal == chat_state::MODAL_RTC_CALL {
                                theme::tr(zh, "Call in progress", "通话进行中")
                            } else if st.modal == chat_state::MODAL_CREATE_GRP {
                                theme::tr(zh, "New group", "新建群聊")
                            } else if st.modal == chat_state::MODAL_CREATE_TAG {
                                theme::tr(zh, "New tag", "新建标签")
                            } else {
                                theme::tr(zh, "Jump to a conversation", "跳转到会话")
                            };
                            let _ = md.child(mdp,
                                kgpui::div(9004).h(dp(18, dpi)).w_full().text_left().foreground(p.strong, dp(13, dpi)).font_weight(600),
                                modal_title);
                            let _ = md.container(mdp, kgpui::div(9001).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "ModalRow") { mr, mrp =>
                                if st.modal == chat_state::MODAL_RTC_CALL {
                                    let _ = mr.child(mrp, kgpui::div(901).flex_1().h(dp(26, dpi)).text_left().foreground(p.strong, dp(13, dpi)),
                                        str(if st.rtc_room.room_type == 1 { theme::tr(zh, "Video call  ", "视频通话  ") } else { theme::tr(zh, "Voice call  ", "语音通话  ") },
                                            st.rtc_room.peer_name[..]));
                                    let _ = mr.child(mrp, btn_w(902, ACT_RTC_REFRESH, false, 72, p, dpi), theme::tr(zh, "Refresh", "刷新"));
                                    let _ = mr.child(mrp, btn_w(903, ACT_RTC_HANGUP, true, 72, p, dpi), theme::tr(zh, "Hang up", "挂断"));
                                } else if st.modal == chat_state::MODAL_CREATE_GRP {
                                    var disp_gn: u8[>..] = [];
                                    format_input_display(st.in_group_name[..], theme::tr(zh, "Group name", "群名称"), active_field == FLD_GROUP_NAME, disp_gn);
                                    let _ = mr.child(mrp, input_el_state(904, FLD_GROUP_NAME, active_field, st.in_group_name.len > 0, st.err_modal.len > 0, st.in_group_name.len >= 2, p, dpi).flex_1(), disp_gn[..]);
                                    let _ = mr.child(mrp, btn_w(905, ACT_SUBMIT_CREATE_GRP, true, 72, p, dpi), theme::tr(zh, "Create", "创建"));
                                    let _ = mr.child(mrp, btn_w(906, ACT_MODAL_CLOSE, false, 72, p, dpi), theme::tr(zh, "Cancel", "取消"));
                                } else if st.modal == chat_state::MODAL_CREATE_TAG {
                                    var disp_tn: u8[>..] = [];
                                    format_input_display(st.in_tag_name[..], theme::tr(zh, "Tag name", "标签名"), active_field == FLD_TAG_NAME, disp_tn);
                                    let _ = mr.child(mrp, input_el_state(907, FLD_TAG_NAME, active_field, st.in_tag_name.len > 0, st.err_modal.len > 0, st.in_tag_name.len > 0, p, dpi).flex_1(), disp_tn[..]);
                                    let _ = mr.child(mrp, btn_w(908, ACT_SUBMIT_CREATE_TAG, true, 72, p, dpi), theme::tr(zh, "Create", "创建"));
                                    let _ = mr.child(mrp, btn_w(909, ACT_MODAL_CLOSE, false, 72, p, dpi), theme::tr(zh, "Cancel", "取消"));
                                } else {
                                    var disp_cmd: u8[>..] = [];
                                    format_input_display(st.in_cmd[..], theme::tr(zh, "Jump to a conversation", "搜索并跳转会话"), active_field == FLD_CMD, disp_cmd);
                                    let _ = mr.child(mrp, input_el(910, FLD_CMD, active_field, st.in_cmd.len > 0, p, dpi).flex_1(), disp_cmd[..]);
                                    let _ = mr.child(mrp, btn_w(912, ACT_CMD_EXEC, true, 72, p, dpi), theme::tr(zh, "Jump", "跳转"));
                                    let _ = mr.child(mrp, btn_w(913, ACT_OPEN_CREATE_GRP, false, 80, p, dpi), theme::tr(zh, "Group", "群聊"));
                                    let _ = mr.child(mrp, btn_w(911, ACT_MODAL_CLOSE, false, 64, p, dpi), theme::tr(zh, "Close", "关闭"));
                                }
                            };
                            if st.modal == chat_state::MODAL_CMD_PALETTE {
                                let _ = md.container(mdp, kgpui::div(9002).row(dp(6, dpi)).items_center().h(dp(30, dpi)).w_full(), "CmdResults") { cr, crp =>
                                    var c_shown: i64 = 0;
                                    let q = trim(st.in_cmd[..]);
                                    for i in st.conversations.len {
                                        if c_shown < 4 && (q.len == 0 || find(st.conversations[i].title[..], q) >= 0) {
                                            let _ = cr.child(crp, btn_sm(920 + i, ACT_SELECT_CONV_BASE + i, c_shown == 0, 120, p, dpi).h(dp(28, dpi)),
                                                st.conversations[i].title[..]);
                                            c_shown += 1;
                                        }
                                    }
                                    if c_shown == 0 {
                                        let _ = cr.child(crp, kgpui::div(929).flex_1().h(dp(22, dpi)).text_left().foreground(p.muted, dp(12, dpi)),
                                            theme::tr(zh, "No matching conversation", "未找到匹配的会话"));
                                    }
                                };
                            }
                            if st.err_modal.len > 0 {
                                let _ = md.child(mdp, kgpui::div(9003).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(12, dpi)),
                                    st.err_modal[..]);
                            }
                        };
                    }
                        };
                    };
                };
            };
        }
        if faces.len > 0 {
            let _ = draft.measure_fonts(faces, font_size, font_scale);
        }
    };
}
