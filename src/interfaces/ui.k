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

fn first_initial(name: const u8[:], out: u8[>..]&) {
    out.clear();
    if name.len == 0 { out.push('K'); return; }
    let b0 = name[0];
    if b0 < 0x80 {
        let ch: u8 = if b0 >= 'a' && b0 <= 'z' { b0 - 32 } else { b0 };
        out.push(ch);
        return;
    }
    // Extract first UTF-8 scalar (e.g., 3-byte CJK char)
    var n: i64 = 1;
    if (b0 & 0xe0) == 0xc0 { n = 2; }
    else if (b0 & 0xf0) == 0xe0 { n = 3; }
    else if (b0 & 0xf8) == 0xf0 { n = 4; }
    if n > name.len { n = name.len; }
    out.append(name[..n]);
}

fn btn_base(id: i64, action: i64, primary: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if primary { p.primary } else { p.tray };
    let hv = if primary { p.primary_hover } else { p.hover };
    let pr = if primary { p.primary_pressed } else { p.chip };
    let fg = if primary { p.on_primary } else { p.ink };
    return kgpui::div(id)
        .h(dp(36, dpi))
        .px(dp(12, dpi))
        .rounded(dp(8, dpi))
        .bg(kgpui::rgba(fill))
        .hover(kgpui::rgba(hv))
        .pressed(kgpui::rgba(pr))
        .outline(kgpui::rgba(if primary { p.primary } else { p.line }), dp(1, dpi))
        .foreground(fg, dp(13, dpi))
        .font_weight(if primary { 600 } else { 400 })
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

fn btn_sm(id: i64, action: i64, primary: bool, width: f32, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if primary { p.primary } else { p.chip };
    let hv = if primary { p.primary_hover } else { p.hover };
    let pr = if primary { p.primary_pressed } else { p.tray };
    let fg = if primary { p.on_primary } else { p.ink };
    return kgpui::div(id)
        .h(dp(26, dpi))
        .w(dp(width, dpi))
        .px(dp(6, dpi))
        .rounded(dp(6, dpi))
        .bg(kgpui::rgba(fill))
        .hover(kgpui::rgba(hv))
        .pressed(kgpui::rgba(pr))
        .outline(kgpui::rgba(if primary { p.primary } else { p.line }), dp(1, dpi))
        .foreground(fg, dp(11, dpi))
        .focus_ring(p.primary)
        .on_click(action);
}

fn rail_btn(id: i64, action: i64, active: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if active { p.primary } else { p.rail };
    let fg = if active { p.on_primary } else { p.rail_muted };
    return kgpui::div(id)
        .h(dp(36, dpi))
        .w_full()
        .px(dp(4, dpi))
        .rounded(dp(8, dpi))
        .bg(kgpui::rgba(fill))
        .hover(kgpui::rgba(if active { p.primary_hover } else { p.rail_hover }))
        .pressed(kgpui::rgba(if active { p.primary_pressed } else { p.rail_hover }))
        .foreground(fg, dp(12, dpi))
        .font_weight(if active { 600 } else { 400 })
        .on_click(action);
}

fn seg_btn(id: i64, action: i64, active: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if active { p.card } else { p.tray };
    let fg = if active { p.strong } else { p.muted };
    var el = kgpui::div(id)
        .h(dp(32, dpi))
        .flex_1()
        .rounded(dp(7, dpi))
        .bg(kgpui::rgba(fill))
        .hover(kgpui::rgba(if active { p.card } else { p.hover }))
        .foreground(fg, dp(13, dpi))
        .font_weight(if active { 600 } else { 400 })
        .on_click(action);
    if active {
        el = el.outline(kgpui::rgba(p.line), dp(1, dpi)).shadow_xs();
    }
    return el;
}

fn field_label(id: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return kgpui::div(id).h(dp(18, dpi)).w_full().text_left().foreground(p.muted, dp(12, dpi)).font_weight(600);
}

fn input_el_state(id: i64, field_id: i32, active_field: i32, has_val: bool, has_err: bool, is_valid: bool,
                  p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let focused = active_field == field_id;
    let border = if has_err { p.danger }
                 else if focused { p.primary }
                 else if is_valid && has_val { p.green_ink }
                 else { p.line_strong };
    let bw = if has_err || focused { 2 } else { 1 };
    let fg = if has_val { p.ink } else { p.faint };
    return kgpui::div(id)
        .h(dp(40, dpi))
        .w_full()
        .px(dp(12, dpi))
        .rounded(dp(10, dpi))
        .text_left()
        .bg(kgpui::rgba(p.panel))
        .hover(kgpui::rgba(p.panel))
        .outline(kgpui::rgba(border), dp(bw, dpi))
        .foreground(fg, dp(14, dpi))
        .on_click(ACT_FIELD_BASE + field_id);
}

fn input_el(id: i64, field_id: i32, active_field: i32, has_val: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return input_el_state(id, field_id, active_field, has_val, false, false, p, dpi);
}

fn tech_card_btn(id: i64, action: i64, active: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let bg_col = if active { theme::hex(0x1b2348) } else { theme::hex(0x14192c) };
    let hv_col = if active { theme::hex(0x212b56) } else { theme::hex(0x1b223a) };
    let bd_col = if active { p.primary } else { theme::hex(0x252d4a) };
    return kgpui::div(id)
        .h(dp(48, dpi))
        .w_full()
        .px(dp(14, dpi))
        .rounded(dp(10, dpi))
        .text_left()
        .bg(kgpui::rgba(bg_col))
        .hover(kgpui::rgba(hv_col))
        .pressed(kgpui::rgba(theme::hex(0x243060)))
        .outline(kgpui::rgba(bd_col), dp(1, dpi))
        .foreground(if active { theme::hex(0xffffff) } else { theme::hex(0xd0d6ec) }, dp(12, dpi))
        .font_weight(if active { 600 } else { 400 })
        .on_click(action);
}

fn mask_password(raw: const u8[:], out: u8[>..]&) {
    out.clear();
    for _ in raw.len { out.append("•"); }
}

fn format_input_display(val: const u8[:], placeholder: const u8[:], focused: bool, out: u8[>..]&) {
    out.clear();
    if val.len > 0 {
        out.append(val);
        if focused { out.append("|"); }
    } else if focused {
        out.append("| ");
        out.append(placeholder);
    } else {
        out.append(placeholder);
    }
}

// ---- Main Declarative View Renderer (DPI-Aware for macOS Retina 2x & 1x) ----

fn render_kchat(ui: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&,
                viewport: kgpui::Rect, st: const chat_state::KChatState&, active_field: i32,
                dpi: f32 = 1.0) -> bool {
    let p = theme::palette(st.dark, st.accent);
    let zh = st.zh;

    return ui.render_elements(tree, state, viewport) { draft =>
        if !st.session.active {
            // ---- AUTH SCREEN (Zeron Split-Panel Brand + Progressive Disclosure) ----
            let _ = draft.container(-1,
                kgpui::div(1).column(0).w_full().h_full().bg(kgpui::rgba(p.canvas)),
                "KChat Auth") { body, root =>

                // Subtle top-right utility bar (Theme & Language)
                let _ = body.container(root,
                    kgpui::div(2).row(8).justify_end().items_center().padding(dp(24, dpi), dp(16, dpi)).h(dp(56, dpi)).w_full(),
                    "AuthTopBar") { top, tp =>
                    let _ = top.child(tp,
                        kgpui::div(15).h(dp(30, dpi)).w(dp(74, dpi)).rounded(dp(8, dpi))
                            .bg(kgpui::rgba(p.card)).hover(kgpui::rgba(p.hover))
                            .outline(kgpui::rgba(p.line), dp(1, dpi))
                            .foreground(p.muted, dp(12, dpi)).on_click(ACT_TOGGLE_THEME),
                        if st.dark { theme::tr(zh, "Light", "浅色") } else { theme::tr(zh, "Dark", "深色") });
                    let _ = top.child(tp,
                        kgpui::div(16).h(dp(30, dpi)).w(dp(64, dpi)).rounded(dp(8, dpi))
                            .bg(kgpui::rgba(p.card)).hover(kgpui::rgba(p.hover))
                            .outline(kgpui::rgba(p.line), dp(1, dpi))
                            .foreground(p.muted, dp(12, dpi)).on_click(ACT_TOGGLE_LANG),
                        if zh { "EN" } else { "中文" });
                };

                // Centered High-Tech Kense OS Split Auth Card (880pt wide)
                let _ = body.container(root,
                    kgpui::div(3).column(0).items_center().justify_center().flex_1().w_full().padding(dp(24, dpi), dp(10, dpi)),
                    "AuthCenter") { ctr, cp =>
                    let _ = ctr.container(cp,
                        kgpui::div(4).row(0).w(dp(880, dpi)).padding(dp(6, dpi), dp(6, dpi)).rounded(dp(18, dpi))
                            .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)).shadow_xl(),
                        "AuthSplitCard") { split, sp =>

                        // Left High-Tech Kense OS Brand Panel (Oklab deep obsidian-to-indigo gradient + official KenseMark slot id=7)
                        let brand_bg = kgpui::linear_gradient(
                            145,
                            kgpui::rgba(theme::hex(0x0b0e1a)),
                            kgpui::rgba(theme::hex(0x161d3a)),
                            0, 1, true
                        );
                        let _ = split.container(sp,
                            kgpui::div(5).column(dp(12, dpi)).padding(dp(28, dpi), dp(26, dpi)).w(dp(372, dpi))
                                .rounded(dp(13, dpi)).bg(brand_bg)
                                .outline(kgpui::rgba(theme::hex(0x283258)), dp(1, dpi)),
                            "BrandPanel") { bp, bpp =>
                            // Official Kense OS Lockup: KenseMark vector logo (id=7) + KENSE OS eyebrow + KChat title
                            let _ = bp.container(bpp, kgpui::div(6).row(dp(12, dpi)).items_center().h(dp(48, dpi)).w_full(), "BrandRow") { br, brp =>
                                // Node id=7 is the vector KenseMark overlay target (painted in main.k via scene.image_asset)
                                let _ = br.child(brp,
                                    kgpui::div(7).w(dp(46, dpi)).h(dp(46, dpi)).rounded(dp(12, dpi))
                                        .bg(kgpui::rgba(theme::hex(0x171f42)))
                                        .outline(kgpui::rgba(p.primary), dp(1.5, dpi)),
                                    "");
                                let _ = br.container(brp, kgpui::div(71).column(dp(2, dpi)).flex_1(), "BrandText") { bt, btp =>
                                    let _ = bt.child(btp,
                                        kgpui::div(72).h(dp(14, dpi)).w_full().text_left()
                                            .foreground(theme::hex(0x8899ff), dp(10, dpi)).font_weight(600),
                                        "KENSE OS");
                                    let _ = bt.child(btp,
                                        kgpui::div(10).h(dp(28, dpi)).w_full().text_left()
                                            .foreground(theme::hex(0xffffff), dp(22, dpi)).font_weight(700),
                                        "KChat");
                                };
                            };

                            // Electric precision accent bar
                            let _ = bp.child(bpp,
                                kgpui::div(73).w(dp(42, dpi)).h(dp(3, dpi)).rounded_full().bg(kgpui::rgba(p.primary)),
                                "");

                            let _ = bp.child(bpp,
                                kgpui::div(11).h(dp(22, dpi)).w_full().text_left().foreground(theme::hex(0xa8b2d1), dp(12, dpi)),
                                theme::tr(zh, "Pure-K Native Realtime Messaging Platform", "纯 K 原生实时通讯平台 · 高安全低延迟"));

                            // 3 Interactive Clickable Tech Telemetry Cards
                            let _ = bp.container(bpp, kgpui::div(8).column(dp(8, dpi)).w_full(), "BrandHighlights") { bh, bhp =>
                                let _ = bh.child(bhp, tech_card_btn(81, ACT_BRAND_TAB_BASE + 0, st.brand_tab == 0, p, dpi),
                                    theme::tr(zh, "01  BINARY CORE · Protobuf3 + 8B XOR", "01  实时内核 · Protobuf3 + 8B XOR"));
                                let _ = bh.child(bhp, tech_card_btn(82, ACT_BRAND_TAB_BASE + 1, st.brand_tab == 1, p, dpi),
                                    theme::tr(zh, "02  KFIK GATEWAY · KBoot DDD :9000", "02  统一网关 · kfik :9000 + KBoot"));
                                let _ = bh.child(bhp, tech_card_btn(83, ACT_BRAND_TAB_BASE + 2, st.brand_tab == 2, p, dpi),
                                    theme::tr(zh, "03  METAL ENGINE · kgpui + FiraCode", "03  原生引擎 · Metal GPU + FiraCode"));
                            };

                            // Dynamic Telemetry Readout (changes when user clicks cards 01/02/03)
                            let readout_txt = if st.brand_tab == 0 {
                                theme::tr(zh, "WIRE: kchat1v1 · WS /kchat/ws · 0-copy frames", "协议: kchat1v1 · 通道 /kchat/ws · 零拷贝二进制")
                            } else if st.brand_tab == 1 {
                                if st.gateway_online == 1 {
                                    theme::tr(zh, "ONLINE: kfik :9000 -> connect/api/nav/admin", "在线: kfik :9000 已连通四层微服务")
                                } else if st.gateway_online == -1 {
                                    theme::tr(zh, "OFFLINE: run `kact dev` to start :9000", "离线: 请在终端运行 kact dev 启动网关")
                                } else {
                                    theme::tr(zh, "EDGE: kfik :9000 · click 02 or button to ping", "网关: kfik :9000 · 点击 02 或下方按钮检测")
                                }
                            } else {
                                theme::tr(zh, "RENDER: Metal GPU · Retina HiDPI · Zero Electron", "渲染: Metal GPU · Retina HiDPI · 零 Electron")
                            };
                            let _ = bp.child(bpp,
                                kgpui::div(86).h(dp(34, dpi)).w_full().px(dp(12, dpi)).rounded(dp(8, dpi)).text_left().truncate()
                                    .bg(kgpui::rgba(theme::hex(0x0a0d18)))
                                    .outline(kgpui::rgba(theme::hex(0x232d52)), dp(1, dpi))
                                    .foreground(theme::hex(0x8fa4ff), dp(11, dpi)),
                                readout_txt);

                            // Flexible spacer
                            let _ = bp.child(bpp, kgpui::div(9).flex_1().w_full(), "");

                            // Clickable Gateway Status Ping Pill
                            let gw_color = if st.gateway_online == 1 { p.green_ink }
                                           else if st.gateway_online == -1 { p.danger }
                                           else { theme::hex(0x94a3b8) };
                            let gw_lbl = if st.gateway_online == 1 {
                                str("● kfik ", if st.in_server.len > 0 { st.in_server[..] } else { "http://127.0.0.1:9000" }, theme::tr(zh, " · Online", " · 已连通"))
                            } else if st.gateway_online == -1 {
                                str("● kfik ", theme::tr(zh, "Offline · Click to retry", "未连通 · 点击重试"))
                            } else {
                                str("● kfik · ", if st.in_server.len > 0 { st.in_server[..] } else { "http://127.0.0.1:9000" }, theme::tr(zh, " (Ping)", " (点击测速)"))
                            };
                            let _ = bp.child(bpp,
                                kgpui::div(84).h(dp(30, dpi)).w_full().px(dp(10, dpi)).rounded(dp(8, dpi)).text_left().truncate()
                                    .bg(kgpui::rgba(theme::hex(0x111629))).hover(kgpui::rgba(theme::hex(0x1a2240)))
                                    .pressed(kgpui::rgba(theme::hex(0x232d52)))
                                    .foreground(gw_color, dp(11, dpi)).on_click(ACT_AUTH_CHECK_SRV),
                                gw_lbl[..]);

                            // 1-Click Demo Workspace Button
                            let _ = bp.child(bpp,
                                kgpui::div(85).h(dp(38, dpi)).w_full().rounded(dp(10, dpi))
                                    .bg(kgpui::rgba(theme::hex(0x1e2648))).hover(kgpui::rgba(p.primary))
                                    .pressed(kgpui::rgba(theme::hex(0x3a4be0)))
                                    .outline(kgpui::rgba(theme::hex(0x344278)), dp(1, dpi))
                                    .foreground(theme::hex(0xffffff), dp(13, dpi)).font_weight(600)
                                    .on_click(ACT_ENTER_DEMO),
                                theme::tr(zh, "Launch Interactive Demo Workspace ->", "一键进入演示工作区 (Demo) ->"));
                        };

                        // Right Form Panel (Kense Zeron Precision Form + Live Validation)
                        let _ = split.container(sp,
                            kgpui::div(20).column(dp(10, dpi)).padding(dp(34, dpi), dp(30, dpi)).flex_1().bg(kgpui::rgba(p.card)),
                            "AuthCard") { fc, card =>

                            // Segmented Login / Register Switcher
                            let _ = fc.container(card,
                                kgpui::div(12).row(dp(4, dpi)).items_center().padding(dp(4, dpi), dp(4, dpi)).h(dp(40, dpi)).w_full()
                                    .rounded(dp(10, dpi)).bg(kgpui::rgba(p.tray)),
                                "AuthMode") { mr, mparent =>
                                let _ = mr.child(mparent, seg_btn(13, ACT_AUTH_MODE_LOGIN, st.auth_mode == chat_state::AUTH_LOGIN, p, dpi),
                                    theme::tr(zh, "Sign In", "账号登录"));
                                let _ = mr.child(mparent, seg_btn(14, ACT_AUTH_MODE_REG, st.auth_mode == chat_state::AUTH_REGISTER, p, dpi),
                                    theme::tr(zh, "Register", "注册新账号"));
                            };

                            let _ = fc.child(card,
                                kgpui::div(18).h(dp(28, dpi)).w_full().text_left().foreground(p.strong, dp(20, dpi)).font_weight(700),
                                if st.auth_mode == chat_state::AUTH_REGISTER {
                                    theme::tr(zh, "Create KChat Account", "创建 KChat 账号")
                                } else {
                                    theme::tr(zh, "Sign In to KChat", "欢迎回到 KChat")
                                });
                            let _ = fc.child(card,
                                kgpui::div(19).h(dp(18, dpi)).w_full().text_left().foreground(p.muted, dp(12, dpi)),
                                theme::tr(zh, "Tab to switch · Enter to submit · Live validation", "支持 Tab 切换 · Enter 提交 · 实时表单校验"));

                            // 1) Account Field with Live Validation Badge
                            let acc_valid = st.in_account.len >= 2 && st.err_account.len == 0;
                            let _ = fc.container(card, kgpui::div(270).row(dp(6, dpi)).items_center().h(dp(18, dpi)).w_full(), "AccLabelRow") { alr, alp =>
                                let _ = alr.child(alp, kgpui::div(27).flex_1().h(dp(18, dpi)).text_left().foreground(p.muted, dp(12, dpi)).font_weight(600),
                                    theme::tr(zh, "Account", "账号"));
                                if acc_valid {
                                    let _ = alr.child(alp, kgpui::div(271).h(dp(16, dpi)).w(dp(72, dpi)).foreground(p.green_ink, dp(11, dpi)).font_weight(600),
                                        theme::tr(zh, "✓ Valid", "✓ 可用"));
                                } else if st.err_account.len > 0 {
                                    let _ = alr.child(alp, kgpui::div(271).h(dp(16, dpi)).w(dp(72, dpi)).foreground(p.danger, dp(11, dpi)).font_weight(600),
                                        theme::tr(zh, "× Invalid", "× 有误"));
                                }
                            };
                            var disp_acc: u8[>..] = [];
                            format_input_display(st.in_account[..], theme::tr(zh, "2-32 chars (letters, digits, _ - .)", "2-32 位字母/数字/下划线..."), active_field == FLD_ACCOUNT, disp_acc);
                            let _ = fc.child(card, input_el_state(28, FLD_ACCOUNT, active_field, st.in_account.len > 0, st.err_account.len > 0, acc_valid, p, dpi), disp_acc[..]);
                            if st.err_account.len > 0 {
                                let _ = fc.child(card, kgpui::div(29).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(11, dpi)),
                                    str("× ", st.err_account[..]));
                            }

                            // 2) Password Field with Show/Hide Toggle + Strength Indicator
                            let pwd_valid = st.in_password.len >= 4 && st.err_password.len == 0;
                            let pwd_str = chat_state::password_strength(st.in_password[..]);
                            let _ = fc.container(card, kgpui::div(300).row(dp(6, dpi)).items_center().h(dp(18, dpi)).w_full(), "PwdLabelRow") { plr, plp =>
                                let _ = plr.child(plp, kgpui::div(30).flex_1().h(dp(18, dpi)).text_left().foreground(p.muted, dp(12, dpi)).font_weight(600),
                                    theme::tr(zh, "Password", "密码"));
                                if st.auth_mode == chat_state::AUTH_REGISTER && pwd_str > 0 {
                                    let str_col = if pwd_str == 3 { p.green_ink } else if pwd_str == 2 { p.amber_ink } else { p.danger };
                                    let str_lbl = if pwd_str == 3 { theme::tr(zh, "Strong", "强度: 强") }
                                                  else if pwd_str == 2 { theme::tr(zh, "Medium", "强度: 中") }
                                                  else { theme::tr(zh, "Weak", "强度: 弱") };
                                    let _ = plr.child(plp, kgpui::div(301).h(dp(16, dpi)).w(dp(76, dpi)).foreground(str_col, dp(11, dpi)).font_weight(600), str_lbl);
                                } else if pwd_valid {
                                    let _ = plr.child(plp, kgpui::div(301).h(dp(16, dpi)).w(dp(72, dpi)).foreground(p.green_ink, dp(11, dpi)).font_weight(600),
                                        theme::tr(zh, "✓ Ready", "✓ 已填"));
                                }
                            };
                            var pm: u8[>..] = [];
                            if st.show_password { pm.append(st.in_password[..]); } else { mask_password(st.in_password[..], pm); }
                            var disp_pwd: u8[>..] = [];
                            format_input_display(pm[..], theme::tr(zh, "Min 4 characters...", "输入密码 (至少 4 位)..."), active_field == FLD_PASSWORD, disp_pwd);
                            let _ = fc.container(card, kgpui::div(310).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "PwdInputRow") { pir, pip =>
                                let _ = pir.child(pip, input_el_state(31, FLD_PASSWORD, active_field, pm.len > 0, st.err_password.len > 0, pwd_valid, p, dpi).flex_1(), disp_pwd[..]);
                                let _ = pir.child(pip, btn_w(311, ACT_TOGGLE_SHOW_PWD, false, 64, p, dpi).h(dp(40, dpi)),
                                    if st.show_password { theme::tr(zh, "Hide", "隐藏") } else { theme::tr(zh, "Show", "显示") });
                            };
                            if st.err_password.len > 0 {
                                let _ = fc.child(card, kgpui::div(32).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(11, dpi)),
                                    str("× ", st.err_password[..]));
                            }

                            // 3) Confirm Password (Register Mode)
                            if st.auth_mode == chat_state::AUTH_REGISTER {
                                let cfm_valid = st.in_confirm.len >= 4 && st.in_confirm[..] == st.in_password[..];
                                let _ = fc.container(card, kgpui::div(330).row(dp(6, dpi)).items_center().h(dp(18, dpi)).w_full(), "CfmLabelRow") { clr, clp =>
                                    let _ = clr.child(clp, kgpui::div(33).flex_1().h(dp(18, dpi)).text_left().foreground(p.muted, dp(12, dpi)).font_weight(600),
                                        theme::tr(zh, "Confirm Password", "确认密码"));
                                    if cfm_valid {
                                        let _ = clr.child(clp, kgpui::div(331).h(dp(16, dpi)).w(dp(76, dpi)).foreground(p.green_ink, dp(11, dpi)).font_weight(600),
                                            theme::tr(zh, "✓ Match", "✓ 一致"));
                                    }
                                };
                                var cm: u8[>..] = [];
                                if st.show_password { cm.append(st.in_confirm[..]); } else { mask_password(st.in_confirm[..], cm); }
                                var disp_cfm: u8[>..] = [];
                                format_input_display(cm[..], theme::tr(zh, "Repeat password...", "再次输入密码..."), active_field == FLD_CONFIRM, disp_cfm);
                                let _ = fc.child(card, input_el_state(34, FLD_CONFIRM, active_field, cm.len > 0, st.err_confirm.len > 0, cfm_valid, p, dpi), disp_cfm[..]);
                                if st.err_confirm.len > 0 {
                                    let _ = fc.child(card, kgpui::div(35).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(11, dpi)),
                                        str("× ", st.err_confirm[..]));
                                }
                            }

                            // 4) Progressive disclosure: Collapsible Server & Organization config
                            let srv_toggle_lbl = str(
                                if st.show_server_cfg { "[-] " } else { "[+] " },
                                theme::tr(zh, "Server & Org · ", "服务器与组织 · "),
                                if st.in_org.len > 0 { st.in_org[..] } else { "100001" }
                            );
                            let _ = fc.child(card,
                                kgpui::div(201).h(dp(28, dpi)).w_full().text_left().px(dp(6, dpi)).rounded(dp(6, dpi))
                                    .hover(kgpui::rgba(p.tray)).pressed(kgpui::rgba(p.chip)).foreground(p.muted, dp(12, dpi))
                                    .on_click(ACT_TOGGLE_SRV_CFG),
                                srv_toggle_lbl[..]);

                            if st.show_server_cfg || st.err_server.len > 0 || st.err_org.len > 0 {
                                let _ = fc.container(card,
                                    kgpui::div(202).column(dp(8, dpi)).padding(dp(12, dpi), dp(12, dpi)).w_full().rounded(dp(10, dpi))
                                        .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                    "ServerCfgBox") { sc, scp =>
                                    var disp_srv: u8[>..] = [];
                                    format_input_display(st.in_server[..], "http://127.0.0.1:9000", active_field == FLD_SERVER, disp_srv);
                                    let _ = sc.child(scp, field_label(21, p, dpi), theme::tr(zh, "kfik Gateway URL", "kfik 网关地址"));
                                    let _ = sc.child(scp, input_el_state(22, FLD_SERVER, active_field, st.in_server.len > 0, st.err_server.len > 0, st.err_server.len == 0 && st.in_server.len > 0, p, dpi), disp_srv[..]);
                                    if st.err_server.len > 0 {
                                        let _ = sc.child(scp, kgpui::div(23).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(11, dpi)), str("× ", st.err_server[..]));
                                    }

                                    let _ = sc.container(scp, kgpui::div(203).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "OrgCheckRow") { ocr, ocp =>
                                        var disp_org: u8[>..] = [];
                                        format_input_display(st.in_org[..], "100001", active_field == FLD_ORG, disp_org);
                                        let _ = ocr.child(ocp, input_el_state(25, FLD_ORG, active_field, st.in_org.len > 0, st.err_org.len > 0, st.err_org.len == 0 && st.in_org.len > 0, p, dpi).flex_1(), disp_org[..]);
                                        let _ = ocr.child(ocp, btn_w(40, ACT_AUTH_CHECK_SRV, false, 108, p, dpi),
                                            theme::tr(zh, "Test Link", "检测连通"));
                                    };
                                    if st.err_org.len > 0 {
                                        let _ = sc.child(scp, kgpui::div(26).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(11, dpi)), str("× ", st.err_org[..]));
                                    }
                                };
                            }

                            if st.auth_error.len > 0 {
                                let _ = fc.child(card,
                                    kgpui::div(36).h(dp(30, dpi)).w_full().px(dp(10, dpi)).rounded(dp(8, dpi)).text_left()
                                        .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.danger), dp(1, dpi))
                                        .foreground(p.danger, dp(12, dpi)),
                                    str("× ", st.auth_error[..]));
                            }
                            if st.server_status.len > 0 {
                                let st_col = if st.gateway_online == 1 { p.green_ink } else { p.danger };
                                let _ = fc.child(card,
                                    kgpui::div(37).h(dp(22, dpi)).w_full().text_left().foreground(st_col, dp(12, dpi)),
                                    st.server_status[..]);
                            }

                            // Primary Full-Width CTA with accent-accurate hover & pressed states
                            let _ = fc.child(card,
                                kgpui::div(39).h(dp(44, dpi)).w_full().rounded(dp(10, dpi))
                                    .bg(kgpui::rgba(p.primary)).hover(kgpui::rgba(p.primary_hover))
                                    .pressed(kgpui::rgba(p.primary_pressed))
                                    .foreground(p.on_primary, dp(14, dpi)).font_weight(600)
                                    .focus_ring(p.primary).on_click(ACT_AUTH_SUBMIT),
                                if st.auth_mode == chat_state::AUTH_REGISTER {
                                    theme::tr(zh, "Create Account & Enter KChat", "注册并进入 KChat")
                                } else {
                                    theme::tr(zh, "Sign In to KChat", "登录 KChat")
                                });
                        };
                    };
                };
            };
        } else {
            // ---- MAIN WORKSPACE (Zeron 3-Column Floating Panel Layout) ----
            let _ = draft.container(-1,
                kgpui::div(1).row(0).w_full().h_full().bg(kgpui::rgba(p.canvas)),
                "KChat Workspace") { shell, root =>

                // Column 1: Compact Deep-Ink App Rail (78pt)
                let _ = shell.container(root,
                    kgpui::div(100).column(8).items_center().padding(dp(10, dpi), dp(14, dpi)).w(dp(78, dpi)).h_full()
                        .bg(kgpui::rgba(p.rail)),
                    "NavRail") { nav, np =>
                    // Official KenseMark brand badge (node id=101 painted via scene.image_asset)
                    let _ = nav.child(np,
                        kgpui::div(101).w(dp(42, dpi)).h(dp(42, dpi)).rounded(dp(11, dpi))
                            .bg(kgpui::rgba(theme::hex(0x171f42)))
                            .outline(kgpui::rgba(p.primary), dp(1.5, dpi)),
                        "");
                    let unread = chat_state::total_unread(st);
                    let chats_lbl = if unread > 0 {
                        str(theme::tr(zh, "Chats", "消息"), " ", unread)
                    } else {
                        str(theme::tr(zh, "Chats", "消息"))
                    };
                    let _ = nav.child(np, rail_btn(102, ACT_NAV_CHATS, st.nav == chat_state::NAV_CHATS, p, dpi), chats_lbl[..]);
                    let _ = nav.child(np, rail_btn(103, ACT_NAV_CONTACTS, st.nav == chat_state::NAV_CONTACTS, p, dpi),
                        theme::tr(zh, "People", "通讯录"));
                    let _ = nav.child(np, rail_btn(104, ACT_NAV_WORKSPACE, st.nav == chat_state::NAV_WORKSPACE, p, dpi),
                        theme::tr(zh, "Apps", "工作台"));

                    // Push utility controls cleanly to the bottom
                    let _ = nav.child(np, kgpui::div(109).flex_1().w_full(), "");

                    let _ = nav.child(np, rail_btn(105, ACT_NAV_SETTINGS, st.nav == chat_state::NAV_SETTINGS, p, dpi),
                        theme::tr(zh, "Prefs", "设置"));
                    let _ = nav.child(np, rail_btn(106, ACT_TOGGLE_THEME, false, p, dpi),
                        if st.dark { theme::tr(zh, "Light", "浅色") } else { theme::tr(zh, "Dark", "深色") });
                    let _ = nav.child(np, rail_btn(107, ACT_TOGGLE_LANG, false, p, dpi), if zh { "EN" } else { "中文" });
                    let _ = nav.child(np, rail_btn(108, ACT_LOGOUT, false, p, dpi), theme::tr(zh, "Exit", "退出"));
                };

                // Right Area: Floating Zeron Workspace Frame
                let _ = shell.container(root,
                    kgpui::div(110).column(dp(8, dpi)).padding(dp(10, dpi), dp(10, dpi)).flex_1().h_full().bg(kgpui::rgba(p.canvas)),
                    "MainCol") { mc, mp =>

                    // Compact Floating Top Header
                    let _ = mc.container(mp,
                        kgpui::div(111).row(10).items_center().padding(dp(14, dpi), dp(6, dpi)).h(dp(46, dpi)).w_full()
                            .rounded(dp(12, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                        "TopBar") { tb, tbp =>
                        var me_init: u8[>..] = [];
                        first_initial(st.session.nickname[..], me_init);
                        let _ = tb.child(tbp,
                            kgpui::div(116).w(dp(28, dpi)).h(dp(28, dpi)).rounded_full()
                                .bg(kgpui::rgba(p.primary)).foreground(p.on_primary, dp(12, dpi)).font_weight(700),
                            me_init[..]);
                        let _ = tb.child(tbp,
                            kgpui::div(112).flex_1().h(dp(24, dpi)).text_left().foreground(p.strong, dp(14, dpi)).font_weight(600),
                            str(st.session.nickname[..], "  ·  ", st.ws_status_text[..]));
                        if st.toast_text.len > 0 {
                            let _ = tb.child(tbp,
                                kgpui::div(113).w(dp(240, dpi)).h(dp(26, dpi)).px(dp(10, dpi)).rounded(dp(6, dpi)).text_left().truncate()
                                    .bg(kgpui::rgba(p.brand_soft)).hover(kgpui::rgba(p.hover))
                                    .outline(kgpui::rgba(p.primary), dp(1, dpi))
                                    .foreground(p.primary, dp(12, dpi)).on_click(ACT_CLEAR_TOAST),
                                str(st.toast_text[..], "  ×"));
                        }
                        let _ = tb.child(tbp, btn_sm(114, ACT_OPEN_CMD, false, 68, p, dpi), "Cmd+K");
                        let _ = tb.child(tbp, btn_sm(115, ACT_REFRESH, false, 60, p, dpi), theme::tr(zh, "Sync", "刷新"));
                    };

                    // Section Content
                    if st.nav == chat_state::NAV_CHATS {
                        let _ = mc.container(mp, kgpui::div(200).row(dp(10, dpi)).flex_1().w_full(), "ChatsView") { cv, cvp =>
                            // Column 2: Floating Conversation Sidebar (296pt)
                            let _ = cv.container(cvp,
                                kgpui::div(201).column(dp(10, dpi)).padding(dp(12, dpi), dp(12, dpi)).w(dp(296, dpi)).h_full()
                                    .rounded(dp(12, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                "ConvSidebar") { sb, sbp =>
                                // Sidebar Header
                                let _ = sb.container(sbp, kgpui::div(208).row(8).items_center().h(dp(30, dpi)).w_full(), "ConvHead") { chd, chdp =>
                                    let _ = chd.child(chdp,
                                        kgpui::div(209).flex_1().h(dp(24, dpi)).text_left().foreground(p.strong, dp(16, dpi)).font_weight(700),
                                        theme::tr(zh, "Messages", "消息"));
                                    let _ = chd.child(chdp, btn_sm(210, ACT_OPEN_CREATE_GRP, true, 66, p, dpi),
                                        theme::tr(zh, "+ New", "+ 群聊"));
                                };

                                // Search box
                                var disp_srch: u8[>..] = [];
                                format_input_display(st.in_search[..], theme::tr(zh, "Search chats...", "搜索会话..."), active_field == FLD_SEARCH, disp_srch);
                                let _ = sb.child(sbp, input_el(202, FLD_SEARCH, active_field, st.in_search.len > 0, p, dpi).h(dp(34, dpi)), disp_srch[..]);

                                // Segmented filter pills
                                let _ = sb.container(sbp,
                                    kgpui::div(203).row(3).items_center().padding(dp(3, dpi), dp(3, dpi)).h(dp(34, dpi)).w_full()
                                        .rounded(dp(8, dpi)).bg(kgpui::rgba(p.tray)),
                                    "Filters") { fr, fp =>
                                    let _ = fr.child(fp, seg_btn(204, ACT_FILTER_BASE + 0, st.conv_filter == 0, p, dpi).h(dp(28, dpi)), theme::tr(zh, "All", "全部"));
                                    let _ = fr.child(fp, seg_btn(205, ACT_FILTER_BASE + 1, st.conv_filter == 1, p, dpi).h(dp(28, dpi)), theme::tr(zh, "Unread", "未读"));
                                    let _ = fr.child(fp, seg_btn(206, ACT_FILTER_BASE + 2, st.conv_filter == 2, p, dpi).h(dp(28, dpi)), theme::tr(zh, "Groups", "群聊"));
                                    let _ = fr.child(fp, seg_btn(207, ACT_FILTER_BASE + 3, st.conv_filter == 3, p, dpi).h(dp(28, dpi)), theme::tr(zh, "Pinned", "置顶"));
                                };

                                // Two-line Conversation Cards with Avatar + Unread Badge
                                var shown: i64 = 0;
                                for i in st.conversations.len {
                                    let c = st.conversations[i];
                                    var ok = true;
                                    if st.conv_filter == chat_state::FILTER_UNREAD && c.unread_count <= 0 { ok = false; }
                                    if st.conv_filter == chat_state::FILTER_GROUPS && c.channel_type != 2 { ok = false; }
                                    if st.conv_filter == chat_state::FILTER_PINNED && !c.is_top { ok = false; }
                                    if st.in_search.len > 0 && find(c.title[..], st.in_search[..]) < 0 { ok = false; }
                                    if ok && shown < 10 {
                                        let is_sel = st.has_active_conv &&
                                                     st.active_target[..] == c.target_id[..] &&
                                                     st.active_ch_type == c.channel_type;
                                        var av_init: u8[>..] = [];
                                        first_initial(c.title[..], av_init);
                                        let av_bg = theme::avatar_color(c.title[..]);
                                        let row_bg = if is_sel { p.brand_soft } else { p.card };
                                        let row_bd = if is_sel { p.primary } else { p.card };
                                        let _ = sb.container(sbp,
                                            kgpui::div(1000 + i * 5).row(dp(10, dpi)).items_center().h(dp(60, dpi)).w_full()
                                                .px(dp(10, dpi)).rounded(dp(10, dpi))
                                                .bg(kgpui::rgba(row_bg)).hover(kgpui::rgba(p.hover))
                                                .outline(kgpui::rgba(row_bd), dp(1, dpi))
                                                .on_click(ACT_SELECT_CONV_BASE + i),
                                            "ConvItem") { ci, cip =>
                                            let _ = ci.child(cip,
                                                kgpui::div(1001 + i * 5).w(dp(38, dpi)).h(dp(38, dpi)).rounded_full()
                                                    .bg(kgpui::rgba(av_bg)).foreground(p.on_primary, dp(15, dpi)).font_weight(700),
                                                av_init[..]);
                                            let _ = ci.container(cip, kgpui::div(1002 + i * 5).column(dp(3, dpi)).flex_1(), "ConvMeta") { cm, cmp =>
                                                let _ = cm.container(cmp, kgpui::div(1003 + i * 5).row(dp(6, dpi)).items_center().h(dp(20, dpi)).w_full(), "ConvTop") { ct, ctp =>
                                                    let _ = ct.child(ctp,
                                                        kgpui::div(1004 + i * 5).flex_1().h(dp(20, dpi)).text_left().truncate()
                                                            .foreground(p.strong, dp(13, dpi)).font_weight(600),
                                                        c.title[..]);
                                                    if c.unread_count > 0 {
                                                        let _ = ct.child(ctp,
                                                            kgpui::div(1500 + i).h(dp(18, dpi)).w(dp(24, dpi)).rounded_full()
                                                                .bg(kgpui::rgba(p.primary)).foreground(p.on_primary, dp(11, dpi)).font_weight(700),
                                                            str(c.unread_count));
                                                    } else if c.is_top {
                                                        let _ = ct.child(ctp,
                                                            kgpui::div(1500 + i).h(dp(18, dpi)).w(dp(34, dpi)).rounded(dp(4, dpi))
                                                                .bg(kgpui::rgba(p.chip)).foreground(p.muted, dp(10, dpi)),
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
                                        kgpui::div(1699).h(dp(44, dpi)).w_full().rounded(dp(10, dpi))
                                            .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi))
                                            .foreground(p.muted, dp(12, dpi)),
                                        theme::tr(zh, "No matching conversations", "暂无匹配的会话"));
                                }
                            };

                            // Column 3: Floating Active Chat Stage
                            let _ = cv.container(cvp,
                                kgpui::div(220).column(0).flex_1().h_full().rounded(dp(12, dpi)).overflow_hidden()
                                    .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                "ChatStage") { cs, csp =>
                                if !st.has_active_conv {
                                    let _ = cs.container(csp, kgpui::div(221).column(8).items_center().justify_center().flex_1().w_full(), "EmptyChat") { ec, ecp =>
                                        let _ = ec.child(ecp, kgpui::div(2211).h(dp(28, dpi)).w(dp(360, dpi)).foreground(p.strong, dp(16, dpi)).font_weight(600),
                                            theme::tr(zh, "Select a conversation", "选择一个会话开始沟通"));
                                        let _ = ec.child(ecp, kgpui::div(2212).h(dp(20, dpi)).w(dp(360, dpi)).foreground(p.muted, dp(13, dpi)),
                                            theme::tr(zh, "Encrypted real-time messaging via kfik", "通过 kfik 统一网关进行实时二进制加密通信"));
                                    };
                                } else {
                                    // Conversation Header
                                    var act_init: u8[>..] = [];
                                    first_initial(st.active_title[..], act_init);
                                    let act_av = theme::avatar_color(st.active_title[..]);
                                    let _ = cs.container(csp,
                                        kgpui::div(222).row(dp(10, dpi)).items_center().h(dp(58, dpi)).w_full()
                                            .padding(dp(16, dpi), dp(8, dpi)).bg(kgpui::rgba(p.card))
                                            .outline(kgpui::rgba(p.line), dp(1, dpi)),
                                        "ChatHeader") { ch, chp =>
                                        let _ = ch.child(chp,
                                            kgpui::div(2221).w(dp(34, dpi)).h(dp(34, dpi)).rounded_full()
                                                .bg(kgpui::rgba(act_av)).foreground(p.on_primary, dp(14, dpi)).font_weight(700),
                                            act_init[..]);
                                        let _ = ch.container(chp, kgpui::div(2222).column(dp(2, dpi)).flex_1(), "ChatTitleCol") { ctc, ctcp =>
                                            let _ = ctc.child(ctcp,
                                                kgpui::div(223).h(dp(20, dpi)).w_full().text_left().foreground(p.strong, dp(15, dpi)).font_weight(700),
                                                st.active_title[..]);
                                            let _ = ctc.child(ctcp,
                                                kgpui::div(2231).h(dp(16, dpi)).w_full().text_left().foreground(p.green_ink, dp(11, dpi)),
                                                theme::tr(zh, "● Active · Protobuf3 + XOR", "● 在线 · Protobuf3 + XOR 加密通道"));
                                        };
                                        let _ = ch.child(chp, btn_sm(224, ACT_RTC_AUDIO, false, 56, p, dpi), theme::tr(zh, "Voice", "语音"));
                                        let _ = ch.child(chp, btn_sm(225, ACT_RTC_VIDEO, false, 56, p, dpi), theme::tr(zh, "Video", "视频"));
                                        let _ = ch.child(chp, btn_sm(226, ACT_CONV_TOP, false, 56, p, dpi), theme::tr(zh, "Pin", "置顶"));
                                        let _ = ch.child(chp, btn_sm(227, ACT_TOGGLE_INSPECTOR, st.inspector_open, 58, p, dpi),
                                            theme::tr(zh, "Info", "详情"));
                                    };

                                    if st.top_msg_text.len > 0 {
                                        let _ = cs.child(csp,
                                            kgpui::div(228).h(dp(30, dpi)).w_full().px(dp(16, dpi)).text_left().truncate()
                                                .bg(kgpui::rgba(p.brand_soft)).foreground(p.primary, dp(12, dpi)),
                                            str(theme::tr(zh, "Pinned: ", "置顶消息: "), st.top_msg_text[..]));
                                    }

                                    // Message Bubble Feed (Latest 9 messages, Left Incoming / Right Outgoing + Reactions & Reply)
                                    let _ = cs.container(csp,
                                        kgpui::div(230).column(dp(10, dpi)).padding(dp(18, dpi), dp(14, dpi)).flex_1().w_full().overflow_hidden(),
                                        "MessageList") { ml, mlp =>
                                        var match_total: i64 = 0;
                                        for i in st.messages.len {
                                            if st.messages[i].conv_target[..] == st.active_target[..] && st.messages[i].channel_type == st.active_ch_type {
                                                match_total += 1;
                                            }
                                        }
                                        let skip_before: i64 = if match_total > 9 { match_total - 9 } else { 0 };
                                        var seen_m: i64 = 0;
                                        for i in st.messages.len {
                                            let m = st.messages[i];
                                            if m.conv_target[..] == st.active_target[..] && m.channel_type == st.active_ch_type {
                                                let should_draw = seen_m >= skip_before;
                                                seen_m += 1;
                                                if !should_draw { continue; }
                                                let body_txt = if m.is_recalled {
                                                    str(theme::tr(zh, "Message recalled", "消息已撤回"))
                                                } else {
                                                    str(m.text[..], if m.is_edited { " (edited)" } else { "" })
                                                };
                                                let rcnt = chat_state::count_reactions(st, m.msg_id[..]);
                                                let reacted = chat_state::user_reacted(st, m.msg_id[..]);
                                                let react_lbl = if rcnt > 0 { str("+1 ", rcnt) } else { str("+1") };
                                                if m.is_send {
                                                    // Outgoing: right-aligned accent bubble + actions
                                                    let _ = ml.container(mlp,
                                                        kgpui::div(2000 + i * 12).row(dp(6, dpi)).justify_end().items_center().w_full(),
                                                        "OutMsgRow") { mr, mrp =>
                                                        if !m.is_recalled && m.msg_id.len > 0 {
                                                            let _ = mr.child(mrp, btn_sm(2002 + i * 12, ACT_MSG_REACT_BASE + i, reacted, if rcnt > 0 { 46 } else { 34 }, p, dpi), react_lbl[..]);
                                                            let _ = mr.child(mrp, btn_sm(2009 + i * 12, ACT_MSG_REPLY_BASE + i, false, 42, p, dpi), theme::tr(zh, "Reply", "回复"));
                                                            let _ = mr.child(mrp, btn_sm(2010 + i * 12, ACT_MSG_FAV_BASE + i, false, 42, p, dpi), theme::tr(zh, "Save", "收藏"));
                                                            let _ = mr.child(mrp, btn_sm(2003 + i * 12, ACT_MSG_PIN_BASE + i, false, 42, p, dpi), theme::tr(zh, "Pin", "置顶"));
                                                            let _ = mr.child(mrp, btn_sm(2004 + i * 12, ACT_MSG_RECALL_BASE + i, false, 42, p, dpi), theme::tr(zh, "Undo", "撤回"));
                                                        }
                                                        if m.is_read && !m.is_recalled {
                                                            let _ = mr.child(mrp,
                                                                kgpui::div(2005 + i * 12).h(dp(18, dpi)).w(dp(34, dpi)).foreground(p.faint, dp(11, dpi)),
                                                                theme::tr(zh, "Read", "已读"));
                                                        }
                                                        let bbl_w: f32 = if st.inspector_open { 210 } else { 320 };
                                                        let _ = mr.container(mrp, kgpui::div(2007 + i * 12).column(dp(3, dpi)).w(dp(bbl_w, dpi)), "OutBubbleCol") { bc, bcp =>
                                                            if m.reply_preview.len > 0 && !m.is_recalled {
                                                                let _ = bc.child(bcp,
                                                                    kgpui::div(2011 + i * 12).h(dp(18, dpi)).w_full().px(dp(10, dpi)).rounded(dp(6, dpi)).text_left().truncate()
                                                                        .bg(kgpui::rgba(p.tray)).foreground(p.muted, dp(11, dpi)),
                                                                    str("> ", m.reply_preview[..]));
                                                            }
                                                            let _ = bc.child(bcp,
                                                                kgpui::div(2001 + i * 12).h(dp(38, dpi)).w_full().px(dp(14, dpi))
                                                                    .rounded(dp(12, dpi)).text_left().truncate()
                                                                    .bg(kgpui::rgba(p.primary)).foreground(p.on_primary, dp(13, dpi)),
                                                                body_txt[..]);
                                                        };
                                                    };
                                                } else {
                                                    // Incoming: left-aligned avatar + sender + neutral bubble
                                                    var s_init: u8[>..] = [];
                                                    first_initial(m.sender_name[..], s_init);
                                                    let s_bg = theme::avatar_color(m.sender_name[..]);
                                                    let _ = ml.container(mlp,
                                                        kgpui::div(2000 + i * 12).row(dp(8, dpi)).items_center().w_full(),
                                                        "InMsgRow") { mr, mrp =>
                                                        let _ = mr.child(mrp,
                                                            kgpui::div(2006 + i * 12).w(dp(32, dpi)).h(dp(32, dpi)).rounded_full()
                                                                .bg(kgpui::rgba(s_bg)).foreground(p.on_primary, dp(13, dpi)).font_weight(700),
                                                            s_init[..]);
                                                        let bbl_w: f32 = if st.inspector_open { 210 } else { 320 };
                                                        let _ = mr.container(mrp, kgpui::div(2007 + i * 12).column(dp(3, dpi)).w(dp(bbl_w, dpi)), "InBubbleCol") { bc, bcp =>
                                                            let _ = bc.child(bcp,
                                                                kgpui::div(2008 + i * 12).h(dp(16, dpi)).w_full().text_left().foreground(p.muted, dp(11, dpi)).font_weight(600),
                                                                m.sender_name[..]);
                                                            if m.reply_preview.len > 0 && !m.is_recalled {
                                                                let _ = bc.child(bcp,
                                                                    kgpui::div(2011 + i * 12).h(dp(18, dpi)).w_full().px(dp(10, dpi)).rounded(dp(6, dpi)).text_left().truncate()
                                                                        .bg(kgpui::rgba(p.tray)).foreground(p.muted, dp(11, dpi)),
                                                                    str("> ", m.reply_preview[..]));
                                                            }
                                                            let _ = bc.child(bcp,
                                                                kgpui::div(2001 + i * 12).h(dp(38, dpi)).w_full().px(dp(14, dpi))
                                                                    .rounded(dp(12, dpi)).text_left().truncate()
                                                                    .bg(kgpui::rgba(p.bubble_in)).foreground(p.ink, dp(13, dpi)),
                                                                body_txt[..]);
                                                        };
                                                        if !m.is_recalled && m.msg_id.len > 0 {
                                                            let _ = mr.child(mrp, btn_sm(2002 + i * 12, ACT_MSG_REACT_BASE + i, reacted, if rcnt > 0 { 46 } else { 34 }, p, dpi), react_lbl[..]);
                                                            let _ = mr.child(mrp, btn_sm(2009 + i * 12, ACT_MSG_REPLY_BASE + i, false, 42, p, dpi), theme::tr(zh, "Reply", "回复"));
                                                            let _ = mr.child(mrp, btn_sm(2010 + i * 12, ACT_MSG_FAV_BASE + i, false, 42, p, dpi), theme::tr(zh, "Save", "收藏"));
                                                            let _ = mr.child(mrp, btn_sm(2003 + i * 12, ACT_MSG_PIN_BASE + i, false, 42, p, dpi), theme::tr(zh, "Pin", "置顶"));
                                                        }
                                                    };
                                                }
                                            }
                                        }
                                    };

                                    // Active Reply Quote Banner (above Composer)
                                    if st.has_reply {
                                        let _ = cs.container(csp,
                                            kgpui::div(238).row(dp(8, dpi)).items_center().h(dp(32, dpi)).w_full().px(dp(16, dpi))
                                                .bg(kgpui::rgba(p.brand_soft)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                            "ReplyBar") { rb, rbp =>
                                            let _ = rb.child(rbp,
                                                kgpui::div(2381).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.primary, dp(12, dpi)),
                                                str(theme::tr(zh, "Replying to: ", "正在回复: "), st.reply_preview[..]));
                                            let _ = rb.child(rbp, btn_sm(2382, ACT_CANCEL_REPLY, false, 28, p, dpi), "×");
                                        };
                                    }

                                    // Modern Bottom Composer Bar
                                    var disp_comp: u8[>..] = [];
                                    format_input_display(st.in_composer[..], theme::tr(zh, "Write a message... (Enter to send)", "输入消息... (按 Enter 发送)"), active_field == FLD_COMPOSER, disp_comp);
                                    let _ = cs.container(csp,
                                        kgpui::div(240).row(dp(10, dpi)).items_center().padding(dp(16, dpi), dp(12, dpi)).h(dp(64, dpi)).w_full()
                                            .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                        "Composer") { comp, cp =>
                                        let _ = comp.child(cp,
                                            input_el(241, FLD_COMPOSER, active_field, st.in_composer.len > 0, p, dpi).flex_1(),
                                            disp_comp[..]);
                                        let _ = comp.child(cp, btn_w(242, ACT_SEND_MSG, true, 88, p, dpi).h(dp(40, dpi)),
                                            theme::tr(zh, "Send", "发送"));
                                    };
                                }
                            };

                            // Optional Inspector Drawer (Status + Editable Group Announcement)
                            if st.inspector_open && st.has_active_conv {
                                let is_muted = chat_state::active_conv_muted(st);
                                let is_pinned = chat_state::active_conv_pinned(st);
                                var ins_init: u8[>..] = [];
                                first_initial(st.active_title[..], ins_init);
                                let _ = cv.container(cvp,
                                    kgpui::div(260).column(dp(10, dpi)).padding(dp(14, dpi), dp(14, dpi)).w(dp(248, dpi)).h_full()
                                        .rounded(dp(12, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                    "Inspector") { ins, ip =>
                                    let _ = ins.container(ip, kgpui::div(2601).row(dp(10, dpi)).items_center().h(dp(44, dpi)).w_full(), "InsHead") { ih, ihp =>
                                        let _ = ih.child(ihp,
                                            kgpui::div(2602).w(dp(36, dpi)).h(dp(36, dpi)).rounded_full()
                                                .bg(kgpui::rgba(theme::avatar_color(st.active_title[..]))).foreground(p.on_primary, dp(14, dpi)).font_weight(700),
                                            ins_init[..]);
                                        let _ = ih.container(ihp, kgpui::div(2603).column(dp(2, dpi)).flex_1(), "InsTitleCol") { itc, itcp =>
                                            let _ = itc.child(itcp, kgpui::div(261).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)).font_weight(700),
                                                st.active_title[..]);
                                            let _ = itc.child(itcp, kgpui::div(2611).h(dp(16, dpi)).w_full().text_left().foreground(p.muted, dp(11, dpi)),
                                                if st.active_ch_type == 2 { theme::tr(zh, "Group Channel", "群聊频道") } else { theme::tr(zh, "Direct Chat", "加密单聊") });
                                        };
                                    };
                                    let _ = ins.child(ip, btn_full(2620, ACT_CONV_TOP, is_pinned, p, dpi),
                                        if is_pinned { theme::tr(zh, "✓ Pinned Chat", "✓ 已置顶会话") } else { theme::tr(zh, "Pin Conversation", "置顶此会话") });
                                    let _ = ins.child(ip, btn_full(262, ACT_CONV_MUTE, is_muted, p, dpi),
                                        if is_muted { theme::tr(zh, "✓ Muted", "✓ 已开启免打扰") } else { theme::tr(zh, "Mute Alerts", "开启免打扰") });
                                    let _ = ins.child(ip, btn_full(263, ACT_CONV_CLEAR, false, p, dpi), theme::tr(zh, "Clear History", "清空聊天记录"));
                                    let _ = ins.child(ip, btn_full(264, ACT_CONV_DEL, false, p, dpi), theme::tr(zh, "Delete Chat", "删除此会话"));
                                    if st.active_ch_type == 2 {
                                        let _ = ins.child(ip, field_label(265, p, dpi), theme::tr(zh, "Group Announcement", "群公告"));
                                        var disp_ann: u8[>..] = [];
                                        format_input_display(st.in_announcement[..], theme::tr(zh, "Edit notice...", "输入群公告..."), active_field == FLD_ANNOUNCE, disp_ann);
                                        let _ = ins.child(ip, input_el(266, FLD_ANNOUNCE, active_field, st.in_announcement.len > 0, p, dpi).h(dp(34, dpi)), disp_ann[..]);
                                        let _ = ins.child(ip, btn_full(267, ACT_SAVE_ANNOUNCE, true, p, dpi), theme::tr(zh, "Save Notice", "更新群公告"));
                                    }
                                };
                            }
                        };
                    } else if st.nav == chat_state::NAV_CONTACTS {
                        // ---- CONTACTS VIEW ----
                        let _ = mc.container(mp,
                            kgpui::div(300).column(dp(12, dpi)).padding(dp(20, dpi), dp(18, dpi)).flex_1().w_full()
                                .rounded(dp(12, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                            "ContactsView") { cv, cvp =>
                            let _ = cv.container(cvp, kgpui::div(301).row(dp(8, dpi)).items_center().h(dp(38, dpi)).w_full(), "ContactsTabs") { trw, tp =>
                                let _ = trw.child(tp, btn_w(302, ACT_CTAB_BASE + 0, st.contacts_tab == chat_state::TAB_FRIENDS, 118, p, dpi),
                                    str(theme::tr(zh, "Friends", "好友"), " (", st.friends.len, ")"));
                                let _ = trw.child(tp, btn_w(303, ACT_CTAB_BASE + 1, st.contacts_tab == chat_state::TAB_GROUPS, 118, p, dpi),
                                    str(theme::tr(zh, "Groups", "群组"), " (", st.groups.len, ")"));
                                let _ = trw.child(tp, btn_w(304, ACT_CTAB_BASE + 2, st.contacts_tab == chat_state::TAB_SEARCH, 118, p, dpi),
                                    theme::tr(zh, "Find & Add", "查找添加"));
                                let _ = trw.child(tp, btn_w(305, ACT_OPEN_CREATE_GRP, true, 120, p, dpi),
                                    theme::tr(zh, "+ New Group", "+ 创建群聊"));
                            };

                            if st.contacts_tab == chat_state::TAB_FRIENDS {
                                if st.friends.len == 0 {
                                    let _ = cv.child(cvp,
                                        kgpui::div(5099).h(dp(56, dpi)).w_full().rounded(dp(10, dpi))
                                            .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi))
                                            .foreground(p.muted, dp(13, dpi)),
                                        theme::tr(zh, "No contacts yet — click Find & Add to search users", "暂无好友，点击上方「查找添加」搜索并添加联系人"));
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
                                            kgpui::div(5000 + i * 5).row(dp(10, dpi)).items_center().h(dp(52, dpi)).w_full().px(dp(14, dpi)).rounded(dp(10, dpi))
                                                .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                            "FriendRow") { fr, fp =>
                                            let _ = fr.child(fp,
                                                kgpui::div(5004 + i * 5).w(dp(34, dpi)).h(dp(34, dpi)).rounded_full()
                                                    .bg(kgpui::rgba(theme::avatar_color(nm))).foreground(p.on_primary, dp(13, dpi)).font_weight(700),
                                                fi[..]);
                                            let _ = fr.child(fp, kgpui::div(5001 + i * 5).flex_1().h(dp(24, dpi)).text_left().foreground(p.ink, dp(14, dpi)),
                                                str(nm, "  ·  ", if onl { theme::tr(zh, "● Online", "● 在线") } else { theme::tr(zh, "○ Offline", "○ 离线") }));
                                            let _ = fr.child(fp, btn_w(5002 + i * 5, ACT_FRIEND_CHAT_BASE + i, true, 88, p, dpi),
                                                theme::tr(zh, "Message", "发消息"));
                                            let _ = fr.child(fp, btn_w(5003 + i * 5, ACT_FRIEND_DEL_BASE + i, false, 72, p, dpi),
                                                theme::tr(zh, "Remove", "删除"));
                                        };
                                    }
                                }
                            } else if st.contacts_tab == chat_state::TAB_GROUPS {
                                if st.groups.len == 0 {
                                    let _ = cv.child(cvp,
                                        kgpui::div(6099).h(dp(56, dpi)).w_full().rounded(dp(10, dpi))
                                            .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi))
                                            .foreground(p.muted, dp(13, dpi)),
                                        theme::tr(zh, "No groups yet — click + New Group to create one", "暂无群聊，点击右上角「+ 创建群聊」"));
                                }
                                for i in st.groups.len {
                                    if i < 10 {
                                        let g = st.groups[i];
                                        var gi: u8[>..] = [];
                                        first_initial(g.group_name[..], gi);
                                        let _ = cv.container(cvp,
                                            kgpui::div(6000 + i * 4).row(dp(10, dpi)).items_center().h(dp(52, dpi)).w_full().px(dp(14, dpi)).rounded(dp(10, dpi))
                                                .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                            "GroupRow") { gr, gp =>
                                            let _ = gr.child(gp,
                                                kgpui::div(6003 + i * 4).w(dp(34, dpi)).h(dp(34, dpi)).rounded(dp(9, dpi))
                                                    .bg(kgpui::rgba(theme::avatar_color(g.group_name[..]))).foreground(p.on_primary, dp(13, dpi)).font_weight(700),
                                                gi[..]);
                                            let _ = gr.child(gp, kgpui::div(6001 + i * 4).flex_1().h(dp(24, dpi)).text_left().foreground(p.ink, dp(14, dpi)),
                                                str(g.group_name[..], "  ·  ", g.member_count, theme::tr(zh, " members", " 位成员")));
                                            let _ = gr.child(gp, btn_w(6002 + i * 4, ACT_GROUP_OPEN_BASE + i, true, 96, p, dpi),
                                                theme::tr(zh, "Open Chat", "进入群聊"));
                                        };
                                    }
                                }
                            } else {
                                var disp_us: u8[>..] = [];
                                format_input_display(st.in_user_search[..], theme::tr(zh, "Search username...", "输入用户名搜索..."), active_field == FLD_USER_SEARCH, disp_us);
                                let _ = cv.container(cvp, kgpui::div(310).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "UserSearchBar") { sb, sp =>
                                    let _ = sb.child(sp, input_el(311, FLD_USER_SEARCH, active_field, st.in_user_search.len > 0, p, dpi).flex_1(), disp_us[..]);
                                    let _ = sb.child(sp, btn_w(312, ACT_SEARCH_USERS, true, 88, p, dpi), theme::tr(zh, "Search", "搜索"));
                                };
                                if st.search_results.len == 0 {
                                    let _ = cv.child(cvp,
                                        kgpui::div(6599).h(dp(50, dpi)).w_full().rounded(dp(10, dpi))
                                            .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi))
                                            .foreground(p.muted, dp(12, dpi)),
                                        theme::tr(zh, "Enter an account ID above and press Enter or Search", "在上方输入账号并按 Enter 或点击搜索"));
                                }
                                for i in st.search_results.len {
                                    if i < 10 {
                                        let u = st.search_results[i];
                                        let _ = cv.container(cvp,
                                            kgpui::div(6500 + i * 3).row(dp(8, dpi)).items_center().h(dp(46, dpi)).w_full().px(dp(14, dpi)).rounded(dp(10, dpi))
                                                .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                            "SearchResRow") { sr, sp =>
                                            let _ = sr.child(sp, kgpui::div(6501 + i * 3).flex_1().h(dp(24, dpi)).text_left().foreground(p.ink, dp(13, dpi)),
                                                str(if u.nickname.len > 0 { u.nickname[..] } else { u.user_id[..] }, " (", u.user_id[..], ")"));
                                            let _ = sr.child(sp, btn_w(6502 + i * 3, ACT_USER_ADD_BASE + i, true, 96, p, dpi),
                                                theme::tr(zh, "Add Friend", "加好友"));
                                        };
                                    }
                                }
                            }
                        };
                    } else if st.nav == chat_state::NAV_WORKSPACE {
                        // ---- WORKSPACE VIEW (Interactive Tags + Saved Favorites + Validated Feedback) ----
                        let _ = mc.container(mp,
                            kgpui::div(400).column(dp(14, dpi)).padding(dp(22, dpi), dp(20, dpi)).flex_1().w_full()
                                .rounded(dp(12, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                            "WorkspaceView") { wv, wvp =>
                            let _ = wv.child(wvp, kgpui::div(401).h(dp(28, dpi)).w_full().text_left().foreground(p.strong, dp(18, dpi)).font_weight(700),
                                theme::tr(zh, "Workspace · Tags & Favorites", "工作台 · 标签与收藏"));

                            // Section 1: Conversation Tags with clickable Delete
                            let _ = wv.container(wvp, kgpui::div(402).row(dp(10, dpi)).items_center().h(dp(36, dpi)).w_full(), "TagHeader") { th, thp =>
                                let _ = th.child(thp, kgpui::div(403).flex_1().h(dp(22, dpi)).text_left().foreground(p.strong, dp(14, dpi)).font_weight(600),
                                    str(theme::tr(zh, "Conversation Tags", "会话标签"), " (", st.user_tags.len, ")"));
                                let _ = th.child(thp, btn_w(404, ACT_OPEN_CREATE_TAG, true, 108, p, dpi), theme::tr(zh, "+ New Tag", "+ 新建标签"));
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
                                                kgpui::div(7000 + i).h(dp(30, dpi)).w(dp(116, dpi)).px(dp(10, dpi)).rounded(dp(8, dpi)).truncate()
                                                    .bg(kgpui::rgba(p.brand_soft)).hover(kgpui::rgba(p.hover))
                                                    .outline(kgpui::rgba(p.primary), dp(1, dpi))
                                                    .foreground(p.primary, dp(12, dpi)).font_weight(600)
                                                    .on_click(ACT_TAG_DEL_BASE + i),
                                                str("# ", tlbl, "  ×"));
                                        }
                                    }
                                }
                            };

                            // Section 2: Saved Favorite Messages
                            let _ = wv.child(wvp, kgpui::div(405).h(dp(22, dpi)).w_full().text_left().foreground(p.strong, dp(14, dpi)).font_weight(600),
                                str(theme::tr(zh, "Saved Favorites", "收藏消息"), " (", st.favorites.len, ")"));
                            if st.favorites.len == 0 {
                                let _ = wv.child(wvp,
                                    kgpui::div(4201).h(dp(44, dpi)).w_full().px(dp(14, dpi)).rounded(dp(10, dpi)).text_left()
                                        .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi))
                                        .foreground(p.muted, dp(12, dpi)),
                                    theme::tr(zh, "Click Save on any chat message to bookmark it here", "在聊天界面点击消息旁的「收藏」即可保存至此"));
                            } else {
                                for i in st.favorites.len {
                                    if i < 4 {
                                        let fv = st.favorites[i];
                                        var fpv: u8[>..] = [];
                                        message::parse_message_preview(fv.msg.msg_type[..], fv.msg.msg_content[..], fpv);
                                        let _ = wv.child(wvp,
                                            kgpui::div(4210 + i).h(dp(42, dpi)).w_full().px(dp(14, dpi)).rounded(dp(10, dpi)).text_left().truncate()
                                                .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi))
                                                .foreground(p.ink, dp(13, dpi)),
                                            str("● ", if fv.msg.sender_id.len > 0 { fv.msg.sender_id[..] } else { "KChat" }, ": ", fpv[..]));
                                    }
                                }
                            }

                            // Section 3: Product Feedback with Validation
                            let _ = wv.child(wvp, field_label(409, p, dpi), theme::tr(zh, "Product Feedback", "产品意见反馈"));
                            var disp_fb: u8[>..] = [];
                            format_input_display(st.in_feedback[..], theme::tr(zh, "Share feedback with Kense team...", "输入意见反馈内容..."), active_field == FLD_FEEDBACK, disp_fb);
                            let _ = wv.container(wvp, kgpui::div(406).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "FeedbackBar") { fb, fbp =>
                                let _ = fb.child(fbp, input_el_state(407, FLD_FEEDBACK, active_field, st.in_feedback.len > 0, st.err_feedback.len > 0, false, p, dpi).flex_1(), disp_fb[..]);
                                let _ = fb.child(fbp, btn_w(408, ACT_SUBMIT_FEEDBACK, true, 96, p, dpi).h(dp(40, dpi)), theme::tr(zh, "Submit", "提交反馈"));
                            };
                            if st.err_feedback.len > 0 {
                                let _ = wv.child(wvp, kgpui::div(4081).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(11, dpi)),
                                    str("× ", st.err_feedback[..]));
                            }
                        };
                    } else {
                        // ---- SETTINGS VIEW (Session Telemetry + Profile + Password Security + Appearance) ----
                        let _ = mc.container(mp,
                            kgpui::div(500).column(dp(12, dpi)).padding(dp(22, dpi), dp(18, dpi)).flex_1().w_full()
                                .rounded(dp(12, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                            "SettingsView") { sv, svp =>
                            let _ = sv.child(svp, kgpui::div(501).h(dp(26, dpi)).w_full().text_left().foreground(p.strong, dp(18, dpi)).font_weight(700),
                                theme::tr(zh, "Account, Security & Appearance", "账号、安全与外观设置"));

                            // Identity Telemetry Banner
                            var st_init: u8[>..] = [];
                            first_initial(st.session.nickname[..], st_init);
                            let _ = sv.container(svp,
                                kgpui::div(5010).row(dp(12, dpi)).items_center().h(dp(58, dpi)).w_full().px(dp(14, dpi)).rounded(dp(10, dpi))
                                    .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi)),
                                "SessionCard") { sc, scp =>
                                let _ = sc.child(scp,
                                    kgpui::div(5011).w(dp(38, dpi)).h(dp(38, dpi)).rounded_full()
                                        .bg(kgpui::rgba(p.primary)).foreground(p.on_primary, dp(15, dpi)).font_weight(700),
                                    st_init[..]);
                                let _ = sc.container(scp, kgpui::div(5012).column(dp(2, dpi)).flex_1(), "SessionMeta") { sm, smp =>
                                    let _ = sm.child(smp, kgpui::div(5013).h(dp(20, dpi)).w_full().text_left().foreground(p.strong, dp(14, dpi)).font_weight(700),
                                        str(st.session.nickname[..], "  (@", st.session.user_id[..], ")"));
                                    let _ = sm.child(smp, kgpui::div(5014).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.muted, dp(11, dpi)),
                                        str("Org ", st.session.org_id[..], "  ·  ", st.session.server_url[..], "  ·  ● ", st.ws_status_text[..]));
                                };
                            };

                            // Profile Nickname Form
                            let _ = sv.child(svp, field_label(5019, p, dpi), theme::tr(zh, "Display Nickname", "显示昵称"));
                            var disp_nk: u8[>..] = [];
                            format_input_display(st.in_nick[..], theme::tr(zh, "Enter nickname...", "输入新昵称..."), active_field == FLD_NICK, disp_nk);
                            let _ = sv.container(svp, kgpui::div(502).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "NickRow") { nr, np =>
                                let _ = nr.child(np, input_el_state(503, FLD_NICK, active_field, st.in_nick.len > 0, st.err_profile.len > 0, false, p, dpi).flex_1(), disp_nk[..]);
                                let _ = nr.child(np, btn_w(504, ACT_SAVE_PROFILE, true, 112, p, dpi).h(dp(40, dpi)), theme::tr(zh, "Save Profile", "保存资料"));
                            };
                            if st.err_profile.len > 0 {
                                let _ = sv.child(svp, kgpui::div(5041).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(11, dpi)),
                                    str("× ", st.err_profile[..]));
                            }

                            // Change Password Form (Validated)
                            let _ = sv.child(svp, field_label(507, p, dpi), theme::tr(zh, "Change Password", "修改登录密码"));
                            var opm: u8[>..] = [];
                            var npm: u8[>..] = [];
                            mask_password(st.in_old_pass[..], opm);
                            mask_password(st.in_new_pass[..], npm);
                            var disp_op: u8[>..] = [];
                            var disp_np: u8[>..] = [];
                            format_input_display(opm[..], theme::tr(zh, "Current password...", "当前密码..."), active_field == FLD_OLD_PASS, disp_op);
                            format_input_display(npm[..], theme::tr(zh, "New password (min 4)...", "新密码 (至少 4 位)..."), active_field == FLD_NEW_PASS, disp_np);
                            let _ = sv.container(svp, kgpui::div(508).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "PassRow") { pwr, pwp =>
                                let _ = pwr.child(pwp, input_el_state(5081, FLD_OLD_PASS, active_field, opm.len > 0, st.err_pass_change.len > 0 && st.in_old_pass.len == 0, false, p, dpi).flex_1(), disp_op[..]);
                                let _ = pwr.child(pwp, input_el_state(5082, FLD_NEW_PASS, active_field, npm.len > 0, st.err_pass_change.len > 0 && st.in_new_pass.len < 4, st.in_new_pass.len >= 4, p, dpi).flex_1(), disp_np[..]);
                                let _ = pwr.child(pwp, btn_w(5083, ACT_SAVE_PASS, true, 112, p, dpi).h(dp(40, dpi)), theme::tr(zh, "Update Pass", "更新密码"));
                            };
                            if st.err_pass_change.len > 0 {
                                let _ = sv.child(svp, kgpui::div(5084).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(11, dpi)),
                                    str("× ", st.err_pass_change[..]));
                            }

                            // Accent Color Swatches & Theme Controls
                            let _ = sv.child(svp, field_label(506, p, dpi), theme::tr(zh, "Accent Color", "主题强调色"));
                            let _ = sv.container(svp, kgpui::div(505).row(dp(8, dpi)).items_center().h(dp(38, dpi)).w_full(), "AccentRow") { ar, ap =>
                                for a in 6 {
                                    let _ = ar.child(ap, btn_flex(510 + a, ACT_ACCENT_BASE + a, st.accent == (a as! i32), p, dpi),
                                        theme::accent_label(a as! i32));
                                }
                            };
                            let _ = sv.container(svp, kgpui::div(520).row(dp(8, dpi)).items_center().h(dp(38, dpi)).w_full(), "PrefRow") { pr, pp =>
                                let _ = pr.child(pp, btn_w(521, ACT_TOGGLE_THEME, false, 136, p, dpi),
                                    if st.dark { theme::tr(zh, "Switch to Light", "切换浅色") } else { theme::tr(zh, "Switch to Dark", "切换深色") });
                                let _ = pr.child(pp, btn_w(522, ACT_TOGGLE_LANG, false, 112, p, dpi),
                                    if zh { "English" } else { "简体中文" });
                                let _ = pr.child(pp, btn_w(523, ACT_TOGGLE_MOTION, st.reduced_motion, 132, p, dpi),
                                    theme::tr(zh, "Reduced Motion", "减少动效"));
                            };
                        };
                    }

                    // Active Modal Overlay (Interactive Command Palette, RTC, Create Group / Tag with Validation)
                    if st.modal != chat_state::MODAL_NONE {
                        let _ = mc.container(mp,
                            kgpui::div(900).column(dp(6, dpi)).padding(dp(14, dpi), dp(10, dpi)).w_full()
                                .rounded(dp(12, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.primary), dp(2, dpi)).shadow_md(),
                            "ModalBar") { md, mdp =>
                            let _ = md.container(mdp, kgpui::div(9001).row(dp(8, dpi)).items_center().h(dp(40, dpi)).w_full(), "ModalRow") { mr, mrp =>
                                if st.modal == chat_state::MODAL_RTC_CALL {
                                    let _ = mr.child(mrp, kgpui::div(901).flex_1().h(dp(26, dpi)).text_left().foreground(p.strong, dp(13, dpi)),
                                        str(if st.rtc_room.room_type == 1 { "● Video Call: " } else { "● Voice Call: " },
                                            st.rtc_room.peer_name[..], " (", st.rtc_room.room_id[..], ")"));
                                    let _ = mr.child(mrp, btn_w(902, ACT_RTC_REFRESH, false, 84, p, dpi), theme::tr(zh, "Refresh", "刷新"));
                                    let _ = mr.child(mrp, btn_w(903, ACT_RTC_HANGUP, true, 84, p, dpi), theme::tr(zh, "Hang Up", "挂断"));
                                } else if st.modal == chat_state::MODAL_CREATE_GRP {
                                    var disp_gn: u8[>..] = [];
                                    format_input_display(st.in_group_name[..], theme::tr(zh, "Group name (min 2 chars)...", "输入群名称 (至少 2 字)..."), active_field == FLD_GROUP_NAME, disp_gn);
                                    let _ = mr.child(mrp, input_el_state(904, FLD_GROUP_NAME, active_field, st.in_group_name.len > 0, st.err_modal.len > 0, st.in_group_name.len >= 2, p, dpi).flex_1(), disp_gn[..]);
                                    let _ = mr.child(mrp, btn_w(905, ACT_SUBMIT_CREATE_GRP, true, 84, p, dpi), theme::tr(zh, "Create", "创建"));
                                    let _ = mr.child(mrp, btn_w(906, ACT_MODAL_CLOSE, false, 78, p, dpi), theme::tr(zh, "Cancel", "取消"));
                                } else if st.modal == chat_state::MODAL_CREATE_TAG {
                                    var disp_tn: u8[>..] = [];
                                    format_input_display(st.in_tag_name[..], theme::tr(zh, "Tag name...", "输入标签名..."), active_field == FLD_TAG_NAME, disp_tn);
                                    let _ = mr.child(mrp, input_el_state(907, FLD_TAG_NAME, active_field, st.in_tag_name.len > 0, st.err_modal.len > 0, st.in_tag_name.len > 0, p, dpi).flex_1(), disp_tn[..]);
                                    let _ = mr.child(mrp, btn_w(908, ACT_SUBMIT_CREATE_TAG, true, 84, p, dpi), theme::tr(zh, "Create", "创建"));
                                    let _ = mr.child(mrp, btn_w(909, ACT_MODAL_CLOSE, false, 78, p, dpi), theme::tr(zh, "Cancel", "取消"));
                                } else {
                                    // Interactive Command Palette (Cmd+K)
                                    var disp_cmd: u8[>..] = [];
                                    format_input_display(st.in_cmd[..], theme::tr(zh, "Jump to conversation... (Enter)", "搜索并快速跳转会话... (按 Enter)"), active_field == FLD_CMD, disp_cmd);
                                    let _ = mr.child(mrp, input_el(910, FLD_CMD, active_field, st.in_cmd.len > 0, p, dpi).flex_1(), disp_cmd[..]);
                                    let _ = mr.child(mrp, btn_w(912, ACT_CMD_EXEC, true, 78, p, dpi), theme::tr(zh, "Jump", "跳转"));
                                    let _ = mr.child(mrp, btn_w(913, ACT_OPEN_CREATE_GRP, false, 84, p, dpi), theme::tr(zh, "+ Group", "+ 群聊"));
                                    let _ = mr.child(mrp, btn_w(911, ACT_MODAL_CLOSE, false, 72, p, dpi), theme::tr(zh, "Esc", "关闭"));
                                }
                            };
                            if st.modal == chat_state::MODAL_CMD_PALETTE {
                                let _ = md.container(mdp, kgpui::div(9002).row(dp(6, dpi)).items_center().h(dp(30, dpi)).w_full(), "CmdResults") { cr, crp =>
                                    var c_shown: i64 = 0;
                                    let q = trim(st.in_cmd[..]);
                                    for i in st.conversations.len {
                                        if c_shown < 4 && (q.len == 0 || find(st.conversations[i].title[..], q) >= 0) {
                                            let _ = cr.child(crp, btn_sm(920 + i, ACT_SELECT_CONV_BASE + i, c_shown == 0, 128, p, dpi),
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
                                let _ = md.child(mdp, kgpui::div(9003).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(11, dpi)),
                                    str("× ", st.err_modal[..]));
                            }
                        };
                    }
                };
            };
        }
    };
}
