// Pure-K declarative UI for KChat built directly on `kgpui::Elements`.
// Works identically in native Metal desktop windows (`desktop::Host`) and
// deterministic headless tests (`kgpui::TestDriver`).

namespace kchat_ui;

import std;
import os;
import src.interfaces.host_platform;
import src.interfaces.window_frame;
import dictionary;
import kgpui;
import kense_plugin_protocol;
import src.domain.protocol;
import src.domain.message;
import src.domain.link_preview;
import src.domain.translator;
import src.domain.voice;
import src.domain.release_info;
import src.domain.thumbnail;
import src.interfaces.media_io;
import src.infrastructure.api_client;
import src.infrastructure.attachments;
import src.infrastructure.ws_client;
import src.interfaces.composer;
import src.application.chat_state;
import src.application.kcode_workbench;
import src.interfaces.kcode_work_ui;
import src.interfaces.theme;
import src.interfaces.emoji;
import src.interfaces.motion;
import src.interfaces.syntax;

fn is_macos_host() -> bool { return host_platform::is_macos(); }

fn host_platform_label() -> const u8[:] {
    var hos: u8[>..] = [];
    if host_os(hos) {
        if hos[..] == "windows" { return "Windows"; }
        if hos[..] == "linux" { return "Linux"; }
    }
    return "macOS";
}

// Compact left ActivityBar width (macOS traffic lights are tightened inside window_frame.k)
const RAIL_W: f32 = 60.0;

// Static action IDs
const ACT_AUTH_MODE_LOGIN:    i64 = 101;
const ACT_AUTH_MODE_REG:      i64 = 102;
const ACT_AUTH_CHECK_SRV:     i64 = 103;
const ACT_WEB_WALLET:         i64 = 113;
const ACT_TOGGLE_LANG_MENU:   i64 = 114;
const ACT_AUTH_SUBMIT:        i64 = 104;
const ACT_TOGGLE_SRV_CFG:     i64 = 105;
const ACT_ENTER_DEMO:         i64 = 106;
const ACT_TOGGLE_SHOW_PWD:    i64 = 107;
const ACT_WALLET_CANCEL:      i64 = 108;
const ACT_WALLET_COPY_URL:    i64 = 109;
const ACT_BRAND_TAB_BASE:     i64 = 110; // +0..2
const ACT_SRV_PRESET_LOCAL:   i64 = 115;
const ACT_SRV_PRESET_DEFAULT: i64 = 116;
const ACT_SRV_CLEAR:          i64 = 117;
const ACT_AUTH_SAVE_SRV:      i64 = 118;
const ACT_SRV_PANEL_KEEP:     i64 = 119;

const ACT_NAV_CHATS:                 i64 = 201;
const ACT_NAV_CONTACTS:              i64 = 202;
const ACT_NAV_TRADE:                 i64 = 203;
const ACT_NAV_SETTINGS:              i64 = 204;
const ACT_NAV_ACTIVITY:              i64 = 205;
const ACT_NAV_KCODE:                 i64 = 6100;
const ACT_WINDOW_MINIMIZE:           i64 = 6200;
const ACT_WINDOW_MAXIMIZE:           i64 = 6201;
const ACT_WINDOW_CLOSE:              i64 = 6202;
const ACT_ACTIVITY_REFRESH:          i64 = 206;
const ACT_ACTIVITY_PREFS:            i64 = 207;
const ACT_ACTIVITY_SAVE:             i64 = 208;
const ACT_ACTIVITY_TOGGLE_X:         i64 = 209;
const ACT_ACTIVITY_TOGGLE_GITHUB:    i64 = 6106;
const ACT_ACTIVITY_TOGGLE_NOTIFY:    i64 = 6107;
const ACT_ACTIVITY_CYCLE_REFRESH:    i64 = 6108;
const ACT_ACTIVITY_TOGGLE_HN:        i64 = 6109;
const ACT_ACTIVITY_TOGGLE_RSS:       i64 = 6210;
const ACT_ACTIVITY_CYCLE_MIN_SCORE:  i64 = 6211;
const ACT_ACTIVITY_SCROLL_TOP:       i64 = 6212;
const ACT_ACTIVITY_MARK_ALL_READ:    i64 = 6213;
const ACT_CLEAR_USER_SEARCH:         i64 = 6214;
const ACT_ACTIVITY_OPEN_ITEM_BASE:   i64 = 6250;
const ACT_ACTIVITY_TRANSLATE_BASE:   i64 = 6350;
const ACT_ACTIVITY_BOOKMARK_BASE:    i64 = 6450;
const ACT_ACTIVITY_FILTER_ALL:       i64 = 6203;
const ACT_ACTIVITY_FILTER_GITHUB:    i64 = 6204;
const ACT_ACTIVITY_FILTER_X:         i64 = 6205;
const ACT_ACTIVITY_FILTER_HN:        i64 = 6206;
const ACT_ACTIVITY_FILTER_RSS:       i64 = 6207;
const ACT_ACTIVITY_FILTER_BOOKMARKED: i64 = 6208;
const ACT_ACTIVITY_TOGGLE_UNREAD:    i64 = 6209;

const BRAND_SLOT_BASE: i64 = 68000000;

const TRADE_CANVAS_NODE_ID:   i64 = 18800;
const ACT_TRADE_DRAWER_CLOSE: i64 = 6101;
const ACT_TRADE_TF_15M:       i64 = 6102;
const ACT_TRADE_TF_1H:        i64 = 6103;
const ACT_TRADE_TF_4H:        i64 = 6104;
const ACT_TRADE_TF_1D:        i64 = 6105;
const ACT_TRADE_SYM_BTC:      i64 = 6110;
const ACT_TRADE_SYM_ETH:      i64 = 6111;
const ACT_TRADE_SYM_SOL:      i64 = 6112;
const ACT_TRADE_SYM_ETHP:     i64 = 6113;
const ACT_TRADE_IND_EMA:      i64 = 6120;
const ACT_TRADE_IND_RSI:      i64 = 6121;
const ACT_TRADE_IND_MACD:     i64 = 6122;
const ACT_TRADE_IND_VPVR:     i64 = 6123;
const ACT_TRADE_RUN_PINE:     i64 = 6130;
const ACT_TRADE_SHARE_CHAT:   i64 = 6131;
const ACT_TRADE_OPEN_KSTUDIO: i64 = 6132;
const ACT_TRADE_OPEN_FULL:    i64 = 6133;
const ACT_CARD_OPEN_BASE:     i64 = 27000000;
const ACT_CARD_KSTUDIO_BASE:  i64 = 27100000;
const ACT_CASHTAG_BASE:       i64 = 27200000;
const ACT_TOGGLE_THEME:       i64 = 210;
const ACT_TOGGLE_LANG:        i64 = 211;
const ACT_LANG_ZH:            i64 = 217;
const ACT_LANG_EN:            i64 = 218;
const ACT_LANG_AUTO:          i64 = 219;
const ACT_LANG_FA:            i64 = 5291;
const ACT_RTL_AUTO:           i64 = 5292;
const ACT_RTL_LTR:            i64 = 5293;
const ACT_RTL_RTL:            i64 = 5294;
const ACT_OPEN_CMD:           i64 = 212;
const ACT_LOGOUT:             i64 = 213;
const ACT_REFRESH:            i64 = 214;
const ACT_TOGGLE_INSPECTOR:   i64 = 215;
const ACT_CLEAR_TOAST:        i64 = 216;

const ACT_FILTER_BASE:   i64 = 220;     // +0..3
const ACT_CTAB_BASE:     i64 = 230;     // +0..2
const ACT_ACCENT_BASE:   i64 = 240;     // +0..5
const ACT_TOGGLE_MOTION: i64 = 250;

const ACT_PREFERENCES:           i64 = 251; // 0:account, 1:wallet, 2:general, 3:shortcuts
const ACT_SEND_KEY:              i64 = 255;
const ACT_SETTINGS_CLOSE:        i64 = 256;
const ACT_PREF_PRIVACY:          i64 = 257; // page 4: notifications & privacy
const ACT_PREF_NETWORK:          i64 = 258; // page 5: network & storage
const ACT_PREF_LANG:             i64 = 481; // page 6: language & translation
const ACT_PREF_VOICE:            i64 = 482; // page 7: voice & audio
const ACT_PREF_ABOUT:            i64 = 483; // page 8: about & updates
const ACT_TOGGLE_SOUND:          i64 = 259;
const ACT_TOGGLE_DND:            i64 = 260;
const ACT_OPEN_FAVORITES:        i64 = 261;
const ACT_TOGGLE_ANNOUNCE:       i64 = 262;
const ACT_CLEAR_CACHE:           i64 = 264;
const ACT_SUBMIT_FEEDBACK:       i64 = 265;
const ACT_CHECK_GATEWAY:         i64 = 266;
const ACT_PHOTO_ZOOM_IN:         i64 = 267;
const ACT_PHOTO_ZOOM_OUT:        i64 = 268;
const ACT_THEME_AUTO:            i64 = 269;
const ACT_THEME_DARK:            i64 = 270;
const ACT_THEME_LIGHT:           i64 = 271;
const ACT_FONT_SIZE_BASE:        i64 = 272; // +0..2
const ACT_TOGGLE_DENSITY:        i64 = 275;
const ACT_TOGGLE_PREVIEW:        i64 = 276;
const ACT_TOGGLE_DOCK_BADGE:     i64 = 277;
const ACT_TOGGLE_MENTION_ONLY:   i64 = 278;
const ACT_CYCLE_SOUND:           i64 = 279;
const ACT_REVEAL_DOWNLOADS:      i64 = 280;
const ACT_REVOKE_OTHER_SESSIONS: i64 = 281;
const ACT_GRP_AVATAR:            i64 = 282;
const ACT_GRP_NICK_START:        i64 = 283;
const ACT_GRP_NICK_SAVE:         i64 = 284;
const ACT_GRP_NICK_CANCEL:       i64 = 285;
const ACT_MULTI_EXIT:            i64 = 286;
const ACT_MULTI_DEL:             i64 = 287;
const ACT_MULTI_MERGE_FWD:       i64 = 288;
const ACT_MULTI_FWD_ONE:         i64 = 289;
const ACT_JUMP_MENTION:          i64 = 290;
const ACT_PHOTO_PREV:            i64 = 291;
const ACT_PHOTO_NEXT:            i64 = 292;
const ACT_OPEN_NOTIFY:           i64 = 293;
const ACT_DISMISS_NOTIFY:        i64 = 294;
const ACT_TEST_NOTIFY:           i64 = 295;
const ACT_CHECK_UPDATE:          i64 = 296;
const ACT_INSTALL_UPDATE:        i64 = 297;
const ACT_RESTART_UPDATED:       i64 = 298;
const ACT_DISMISS_UPDATE:        i64 = 299;
const ACT_TOGGLE_UPDATE_POPOVER: i64 = 476;
const NOTE_POP_BASE:             i64 = 5400000000;
const NOTE_ABOUT_BASE:           i64 = 5400010000;
const NOTE_TAG_LIMIT:            i64 = release_info::MAX_NOTE_BYTES * 1024;
const ACT_PHOTO_ZOOM_RESET:      i64 = 477;
const ACT_PHOTO_ROTATE:          i64 = 478;
const ACT_PHOTO_COPY:            i64 = 479;
const ACT_OPEN_SCREEN_PERM:      i64 = 480;
const ACT_RETRY_SCREEN:          i64 = 484;
const ACT_WHISPER_HELP:          i64 = 485;
const ACT_REFRESH_MODELS:        i64 = 486;
const ACT_COPY_WHISPER_INSTALL:  i64 = 487;
const ACT_LOGOUT_CANCEL:         i64 = 386;
const ACT_LOGOUT_KEEP:           i64 = 387;
const ACT_INTRO_ENTER:           i64 = 388;
const ACT_INTRO_REPLAY:          i64 = 389;
const ACT_ROW_DELETE:            i64 = 384;
const ACT_BLOCK_PEER:            i64 = 385;
const ACT_MENTION_ALL:           i64 = 3199999999;
const ACT_UNBLOCK_BASE:          i64 = 3600000000;
const ACT_CANCEL_REQ_BASE:       i64 = 3700000000;
const ACT_OWNER_BASE:            i64 = 3800000000;
const ACT_READ_DETAIL_BASE:      i64 = 3900000000;
const ACT_RETRY_MSG_BASE:        i64 = 4000000000;
const ACT_OPEN_LINK_BASE:        i64 = 4100000000;
const ACT_REACT_ALT_BASE:        i64 = 4200000000;
const ACT_FAV_JUMP_BASE:         i64 = 4300000000;
const ACT_FAV_DEL_BASE:          i64 = 4400000000;
const ACT_REVOKE_SESSION_BASE:   i64 = 4500000000;
const ACT_MEMBER_MUTE_BASE:      i64 = 4600000000;
const ACT_MULTI_START_BASE:      i64 = 4700000000;
const ACT_MULTI_TOGGLE_BASE:     i64 = 4800000000;
const ACT_OPEN_MERGED_BASE:      i64 = 4900000000;
const ACT_REACT_DETAIL_BASE:     i64 = 5000000000;
const ACT_REACT_MORE_BASE:       i64 = 5200000000;
const ACT_REACT_PILL_BASE:       i64 = 5300000000;
const ACT_FAV_COPY_BASE:         i64 = 5100000000;
const ACT_FAV_FWD_BASE:          i64 = 5200000000;
const ACT_MSG_TRANSLATE_BASE:    i64 = 5300000000;
const ACT_SAVE_ZHIPU_KEY:        i64 = 5290;
const FLD_FRIEND_GREET:          i32 = 24;
const FLD_FEEDBACK:              i32 = 25;
const FLD_GROUP_NICK:            i32 = 26;
const FLD_FAV_SEARCH:            i32 = 27;
const FLD_MEMBER_FILTER:         i32 = 28;
const FLD_ZHIPU_KEY:             i32 = 29;
const FLD_ACTIVITY_X:            i32 = 40;
const FLD_ACTIVITY_GITHUB:       i32 = 41;
const FLD_RADAR_TOPICS:          i32 = 42;
const ACT_FIND:                  i64 = 302;
const ACT_FIND_TAB:              i64 = 390;
const ACT_FIND_CLEAR:            i64 = 394;
const ACT_RESULTS:               i64 = 395;
const ACT_LATEST:                i64 = 396;
const ACT_PIN_LOCATION:          i64 = 397;
const ACT_LOCATE:                i64 = 2800000000;
const ACT_QUOTE:                 i64 = 2900000000;
const ACT_GROUP_PERSON:          i64 = 3100000000;
const ACT_ARCHIVE:               i64 = 3000000000;
const ACT_SEARCH_MORE:           i64 = 398;
const ACT_INVITE:                i64 = 304;
const ACT_LOOKUP:                i64 = 3300000000;
const ACT_LOOKUP_RETRY:          i64 = 399;
const ACT_MENTION:               i64 = 3200000000;
const ACT_MEMBERS:               i64 = 305;
const ACT_START_GROUP:           i64 = 308;
const ACT_FORWARD:               i64 = 309;
const ACT_NOTE_EDIT:             i64 = 370;
const ACT_NOTE_SAVE:             i64 = 371;
const ACT_NOTE_CANCEL:           i64 = 372;
const ACT_PEER_PROFILE:          i64 = 378;
const ACT_QUICK:                 i64 = 375;
const ACT_QUICK_CLOSE:           i64 = 376;
const ACT_ADD_CONTACT:           i64 = 377;
const ACT_INBOX:                 i64 = 374;
const ACT_ACCEPT_BASE:           i64 = 2300000000;
const ACT_DECLINE_BASE:          i64 = 2400000000;
const FLD_NOTE:                  i32 = 22;
const ACT_LEAVE_GROUP:           i64 = 365;
const ACT_DISSOLVE_GROUP:        i64 = 450;
const ACT_RENAME_GROUP_START:    i64 = 451;
const ACT_RENAME_GROUP_SAVE:     i64 = 452;
const ACT_RENAME_GROUP_CANCEL:   i64 = 453;
const ACT_CANCEL_ANNOUNCE:       i64 = 454;
const ACT_UNPIN_MSG:             i64 = 455;
const ACT_COPY_WALLET:           i64 = 456;
const ACT_COPY_PEER_WALLET:      i64 = 457;
const ACT_KICK_MEMBER_BASE:      i64 = 3500000000;
const FLD_GROUP_RENAME:          i32 = 23;
const ACT_ADMIN_BASE:            i64 = 2200000000;
const ACT_PORTRAIT:              i64 = 366;
const ACT_ATTACH:                i64 = 360;
const ACT_SCREENSHOT:            i64 = 368;
const ACT_SCREENSHOT_HIDE:       i64 = 369;
const ACT_SCREENSHOT_KEEP:       i64 = 5314;
const ACT_SCREENSHOT_MENU:       i64 = 5315;
const ACT_SCREENSHOT_CLOSE:      i64 = 5316;
const ACT_VOICE_TOGGLE:          i64 = 5301;
const ACT_VOICE_CANCEL:          i64 = 5302;
const ACT_DRAFT_TR_TOGGLE:       i64 = 5305;
const ACT_DRAFT_TR_EN:           i64 = 5306;
const ACT_DRAFT_TR_ZH:           i64 = 5307;
const ACT_DRAFT_TR_FA:           i64 = 5308;
const ACT_DRAFT_TR_BI:           i64 = 5309;
const ACT_DRAFT_TR_REPLACE:      i64 = 5310;
const ACT_DRAFT_TR_SEND:         i64 = 5311;
const ACT_DRAFT_TR_CLOSE:        i64 = 5312;
const ACT_VOICE_AUTO_TR:         i64 = 5313;
const ACT_VOICE_DL_BASE:         i64 = 5320;
const ACT_VOICE_DL_CANCEL:       i64 = 5325;
const ACT_VOICE_USE_BASE:        i64 = 5330;
const ACT_VOICE_RM_BASE:         i64 = 5340;
const ACT_VOICE_ENG_AUTO:        i64 = 5296;
const ACT_VOICE_ENG_SYS:         i64 = 5297;
const ACT_VOICE_ENG_ZHIPU:       i64 = 5298;
const ACT_VOICE_DEV_CYCLE:       i64 = 5299;
const ACT_FILE_BACK:             i64 = 361;
const ACT_FILE_CONFIRM:          i64 = 362;
const ACT_FILE_PREV:             i64 = 363;
const ACT_FILE_NEXT:             i64 = 364;
const ACT_VIEW_FILE:             i64 = 1900000000;
const ACT_LOCAL_FILE:            i64 = 2100000000;
const ACT_REMOVE_DRAFT_FILE:     i64 = 5500000000;
const DRAFT_FILE_PREVIEW:        i64 = 35200000;
const DRAFT_FILE_REMOVE:         i64 = 35300000;
const ACT_COPY_BASE:             i64 = 1800000000;
const ACT_MSG_FWD_BASE:          i64 = 1600000000;
const ACT_PICK_BASE:             i64 = 1700000000;
const FLD_PICKER:                i32 = 20;
const FLD_FIND:                  i32 = 21;
const ACT_HISTORY:               i64 = 307;
const ACT_RESTORE_BASE:          i64 = 1400000000;
const ACT_SEND_MSG:              i64 = 301;
const ACT_CANCEL_REPLY:          i64 = 306;
const ACT_CONV_TOP:              i64 = 310;
const ACT_CONV_MUTE:             i64 = 311;
const ACT_CONV_CLEAR:            i64 = 312;
const ACT_CONV_DEL:              i64 = 313;

const ACT_MODAL_CLOSE:       i64 = 320;
const ACT_OPEN_CREATE_GRP:   i64 = 321;
const ACT_SUBMIT_CREATE_GRP: i64 = 322;

const ACT_SEARCH_USERS:    i64 = 330;
const ACT_SAVE_PROFILE:    i64 = 331;
const ACT_SAVE_PASS:       i64 = 332;
const ACT_SAVE_ANNOUNCE:   i64 = 334;
const ACT_TOGGLE_GRP_MUTE: i64 = 335;

const ACT_CLEAR_SEARCH:         i64 = 336;
const ACT_FACES:                i64 = 337;
const ACT_FACE_BASE:            i64 = 25000;
const ACT_FACE_TAB:             i64 = 25400;
const ACT_FACE_DISMISS:         i64 = 25410;
const ACT_FACE_PANEL:           i64 = 25411;
const FLD_FACE_SEARCH:          i32 = 19;
const ACT_MEMBER_PROFILE:       i64 = 2500000000;
const ACT_SENDER_PROFILE:       i64 = 2600000000;
const ACT_PROFILE_POP_CLOSE:    i64 = 470;
const ACT_PROFILE_POP_CHAT:     i64 = 471;
const ACT_PROFILE_POP_ADD:      i64 = 472;
const ACT_PROFILE_POP_FULL:     i64 = 473;
const ACT_PROFILE_POP_COPY_ID:  i64 = 474;
const ACT_PROFILE_POP_SETTINGS: i64 = 475;
const ACT_ROW_READ:             i64 = 380;
const ACT_ROW_PIN:              i64 = 381;
const ACT_ROW_MUTE:             i64 = 382;
const ACT_ROW_OPEN:             i64 = 383;
const ACT_MENU_BASE:            i64 = 100000000;

// Dynamic indexed action bases
const ACT_SELECT_CONV_BASE: i64 = 200000000;
const ACT_MSG_EDIT_BASE:    i64 = 1500000000;
const ACT_MSG_REPLY_BASE:   i64 = 300000000;
const ACT_MSG_REACT_BASE:   i64 = 400000000;
const ACT_MSG_FAV_BASE:     i64 = 500000000;
const ACT_MSG_PIN_BASE:     i64 = 600000000;
const ACT_MSG_RECALL_BASE:  i64 = 700000000;
const ACT_MSG_DEL_BASE:     i64 = 800000000;
const ACT_FRIEND_CHAT_BASE: i64 = 900000000;
const ACT_FRIEND_DEL_BASE:  i64 = 1000000000;
const ACT_GROUP_OPEN_BASE:  i64 = 1100000000;
const ACT_USER_ADD_BASE:    i64 = 1200000000;

// Focusable text input field IDs (action = ACT_FIELD_BASE + FLD_*)
const ACT_FIELD_BASE:         i64 = 8000;
const FLD_NONE:               i32 = 0;
const FLD_SERVER:             i32 = 1;
const FLD_ORG:                i32 = 2;
const FLD_ACCOUNT:            i32 = 3;
const FLD_PASSWORD:           i32 = 4;
const FLD_CONFIRM:            i32 = 5;
const FLD_COMPOSER:           i32 = 6;
const FLD_SEARCH:             i32 = 7;
const FLD_USER_SEARCH:        i32 = 8;
const FLD_GROUP_NAME:         i32 = 9;
const FLD_NICK:               i32 = 11;
const FLD_AVATAR:             i32 = 12;
const FLD_OLD_PASS:           i32 = 13;
const FLD_NEW_PASS:           i32 = 14;
const FLD_ANNOUNCE:           i32 = 16;
const ACT_OTHER_DIRECTORY:    i64 = 3400000000;
const ACT_DIRECTORY_BASE:     i64 = 1300000000;
const ACT_CLEAR_DIRECTORY:    i64 = 338;
const FLD_DIRECTORY:          i32 = 18;

// ---- Text input helpers ----

fn append_bounded_128(dst: u8[..128]&, s: const u8[:]) {
    let room = 128 - dst.len;
    if room <= 0 { return; }
    let take = chat_state::text_prefix(s, room);
    dst.append(s[..take]);
}

fn append_bounded_256(dst: u8[..256]&, s: const u8[:]) {
    let room = 256 - dst.len;
    if room <= 0 { return; }
    let take = chat_state::text_prefix(s, room);
    dst.append(s[..take]);
}

fn append_bounded_512(dst: u8[..512]&, s: const u8[:]) {
    let room = 512 - dst.len;
    if room <= 0 { return; }
    let take = chat_state::text_prefix(s, room);
    dst.append(s[..take]);
}

fn append_bounded_4096(dst: u8[..4096]&, s: const u8[:]) {
    let room = 4096 - dst.len;
    if room <= 0 { return; }
    let take = chat_state::text_prefix(s, room);
    dst.append(s[..take]);
}

fn append_bounded_65536(dst: u8[..65536]&, s: const u8[:]) {
    if s.len == 0 { return; }
    let room = 65536 - dst.len;
    let take = if s.len > room { room } else { s.len };
    if take > 0 { dst.append(s[..take]); }
}

fn pop_utf8_64(dst: u8[..64]&) {
    if dst.len == 0 { return; }
    dst.resize(composer::previous(dst[..], dst.len), 0);
}

fn pop_utf8_128(dst: u8[..128]&) {
    if dst.len == 0 { return; }
    dst.resize(composer::previous(dst[..], dst.len), 0);
}

fn pop_utf8_256(dst: u8[..256]&) {
    if dst.len == 0 { return; }
    dst.resize(composer::previous(dst[..], dst.len), 0);
}

fn pop_utf8_512(dst: u8[..512]&) {
    if dst.len == 0 { return; }
    dst.resize(composer::previous(dst[..], dst.len), 0);
}

fn pop_utf8_4096(dst: u8[..4096]&) {
    if dst.len == 0 { return; }
    dst.resize(composer::previous(dst[..], dst.len), 0);
}

fn pop_utf8_65536(dst: u8[..65536]&) {
    if dst.len == 0 { return; }
    dst.resize(composer::previous(dst[..], dst.len), 0);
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

fn mention_hits(st: const chat_state::KChatState&, hits: i64[>..]&) {
    hits.clear();
    let start = st.mention_start;
    if start < 0 || start >= st.in_composer.len || st.in_composer[start] != '@' ||
       st.nav != chat_state::NAV_CHATS || !st.has_active_conv || st.active_ch_type != 2 ||
       st.modal != chat_state::MODAL_NONE || st.has_editing || st.finding || st.inspector_open { return; }
    let end = chat_state::cursor_at(st);
    if end <= start { return; }
    let q = st.in_composer[start + 1..end];
    for i in st.group_members.len {
        let u = st.group_members[i];
        if u.user_id.len == 0 || u.user_id[..] == st.session.user_id[..] { continue; }
        let remark = chat_state::friend_remark(st, u.user_id[..]);
        if matches_query(remark, q) || matches_query(u.display_name[..], q) || matches_query(u.nickname[..], q) || matches_query(u.account[..], q) || matches_query(u.user_id[..], q) {
            hits.push(i);
        }
    }
}

fn mention_all_available(st: const chat_state::KChatState&) -> bool {
    if st.active_ch_type != 2 || st.group_role < 1 || st.mention_start < 0 { return false; }
    let end = chat_state::cursor_at(st);
    if end <= st.mention_start || end > st.in_composer.len { return false; }
    let q = st.in_composer[st.mention_start + 1..end];
    // Group owners and admins can always select the broadcast target first.
    // A typed query keeps the row visible only when it matches the label.
    return q.len == 0 || matches_query("all", q) || matches_query("所有人", q);
}

fn move_mention(st: chat_state::KChatState&, delta: i64) -> bool {
    var hits: i64[>..] = [];
    mention_hits(st, hits);
    let can_all = mention_all_available(st);
    if hits.len == 0 && !can_all { return false; }
    let count = hits.len + (if can_all { 1 } else { 0 });
    st.mention_cursor = (st.mention_cursor + delta + count) % count;
    return true;
}

fn choose_mention(st: chat_state::KChatState&, index: i64 = -1) -> bool {
    var hits: i64[>..] = [];
    mention_hits(st, hits);
    let can_all = mention_all_available(st);
    if index < 0 && can_all && st.mention_cursor == 0 {
        let tag = theme::tr(st.zh, "@All ", "@所有人 ");
        let left = if st.mention_start >= 0 && st.mention_start < st.in_composer.len { st.mention_start } else { chat_state::cursor_at(st) };
        let right = chat_state::cursor_at(st);
        if !chat_state::replace_draft(st, left, right, tag[..]) { return false; }
        st.mention_start = -1;
        st.drafts_dirty = true;
        composer::snap(st);
        return true;
    }
    // Cursor zero is the @All row. Member rows keep their visible cursor
    // index so keyboard navigation and mouse selection share one ordering.
    let cursor = st.mention_cursor;
    for j in hits.len {
        if (index < 0 && j == cursor) || hits[j] == index {
            if !chat_state::insert_mention(st, hits[j], st.mention_start) {
                chat_state::notify_toast(st, theme::tr(st.zh, "Draft too long", "草稿过长"));
            }
            return true;
        }
    }
    return false;
}

fn sanitize_single_line(src: const u8[:], out: u8[>..]&) {
    out.clear();
    for b in src {
        if b == '\r' { continue; }
        if b == '\n' || b == '\t' { out.push(' '); }
        else { out.push(b); }
    }
}

fn field_text_copy(st: const chat_state::KChatState&, field: i32, out: u8[>..]&) -> bool {
    out.clear();
    if field == FLD_FACE_SEARCH { out.append(st.face_query[..]); return out.len > 0; }
    if field == FLD_SERVER { out.append(st.in_server[..]); return out.len > 0; }
    if field == FLD_ORG { out.append(st.in_org[..]); return out.len > 0; }
    if field == FLD_ACCOUNT { out.append(st.in_account[..]); return out.len > 0; }
    if field == FLD_SEARCH { out.append(st.in_search[..]); return out.len > 0; }
    if field == FLD_DIRECTORY { out.append(st.directory_query[..]); return out.len > 0; }
    if field == FLD_NOTE { out.append(st.contact_note[..]); return out.len > 0; }
    if field == FLD_USER_SEARCH { out.append(st.in_user_search[..]); return out.len > 0; }
    if field == FLD_PICKER { out.append(st.picker_query[..]); return out.len > 0; }
    if field == FLD_FIND { out.append(st.find_query[..]); return out.len > 0; }
    if field == FLD_GROUP_NAME { out.append(st.in_group_name[..]); return out.len > 0; }
    if field == FLD_NICK { out.append(st.in_nick[..]); return out.len > 0; }
    if field == FLD_ANNOUNCE { out.append(st.in_announcement[..]); return out.len > 0; }
    if field == FLD_GROUP_RENAME { out.append(st.in_group_rename[..]); return out.len > 0; }
    if field == FLD_FRIEND_GREET { out.append(st.in_friend_greeting[..]); return out.len > 0; }
    if field == FLD_FEEDBACK { out.append(st.in_feedback[..]); return out.len > 0; }
    if field == FLD_GROUP_NICK { out.append(st.in_group_nick[..]); return out.len > 0; }
    if field == FLD_FAV_SEARCH { out.append(st.in_fav_search[..]); return out.len > 0; }
    if field == FLD_ZHIPU_KEY { out.append(st.in_zhipu_key[..]); return out.len > 0; }
    if field == FLD_ACTIVITY_X { out.append(st.in_activity_x_feed_url[..]); return out.len > 0; }
    if field == FLD_ACTIVITY_GITHUB { out.append(st.in_activity_github_feed_url[..]); return out.len > 0; }
    if field == FLD_RADAR_TOPICS { out.append(st.in_radar_topics[..]); return out.len > 0; }
    if kcode_work_ui::is_work_field(field) { return kcode_work_ui::field_copy(kcode_workbench::g_wb, field, out); }
    return false;
}

fn clear_single_line_field(st: chat_state::KChatState&, field: i32) -> bool {
    if field == FLD_FACE_SEARCH { if st.face_query.len == 0 { return false; } st.face_query.clear(); return true; }
    if field == FLD_SERVER { if st.in_server.len == 0 { return false; } st.in_server.clear(); validate_live_field(st, field); return true; }
    if field == FLD_ORG { if st.in_org.len == 0 { return false; } st.in_org.clear(); validate_live_field(st, field); return true; }
    if field == FLD_ACCOUNT { if st.in_account.len == 0 { return false; } st.in_account.clear(); validate_live_field(st, field); return true; }
    if field == FLD_SEARCH { if st.in_search.len == 0 { return false; } st.search_target.clear(); st.in_search.clear(); return true; }
    if field == FLD_DIRECTORY { if st.directory_query.len == 0 { return false; } st.directory_query.clear(); st.directory_id.clear(); return true; }
    if field == FLD_NOTE && st.edit_note { if st.contact_note.len == 0 { return false; } st.contact_note.clear(); return true; }
    if field == FLD_USER_SEARCH { if st.in_user_search.len == 0 { return false; } st.searched_users = false; st.search_results.clear(); st.in_user_search.clear(); return true; }
    if field == FLD_PICKER { if st.picker_query.len == 0 { return false; } st.file_page = 0; st.picker_query.clear(); return true; }
    if field == FLD_FIND { if st.find_query.len == 0 { return false; } st.find_offset = 0; st.find_reset = true; st.find_query.clear(); chat_state::invalidate_search(st); return true; }
    if field == FLD_GROUP_NAME { if st.in_group_name.len == 0 { return false; } st.in_group_name.clear(); st.err_modal.clear(); return true; }
    if field == FLD_NICK { if st.in_nick.len == 0 { return false; } st.in_nick.clear(); st.err_profile.clear(); return true; }
    if field == FLD_ANNOUNCE { if st.in_announcement.len == 0 { return false; } st.in_announcement.clear(); return true; }
    if field == FLD_GROUP_RENAME { if st.in_group_rename.len == 0 { return false; } st.in_group_rename.clear(); return true; }
    if field == FLD_FRIEND_GREET { if st.in_friend_greeting.len == 0 { return false; } st.in_friend_greeting.clear(); return true; }
    if field == FLD_FEEDBACK { if st.in_feedback.len == 0 { return false; } st.in_feedback.clear(); return true; }
    if field == FLD_GROUP_NICK { if st.in_group_nick.len == 0 { return false; } st.in_group_nick.clear(); return true; }
    if field == FLD_FAV_SEARCH { if st.in_fav_search.len == 0 { return false; } st.in_fav_search.clear(); return true; }
    if field == FLD_ZHIPU_KEY { if st.in_zhipu_key.len == 0 { return false; } st.in_zhipu_key.clear(); return true; }
    if field == FLD_ACTIVITY_X { if st.in_activity_x_feed_url.len == 0 { return false; } st.in_activity_x_feed_url.clear(); return true; }
    if field == FLD_ACTIVITY_GITHUB { if st.in_activity_github_feed_url.len == 0 { return false; } st.in_activity_github_feed_url.clear(); return true; }
    if field == FLD_RADAR_TOPICS { if st.in_radar_topics.len == 0 { return false; } st.in_radar_topics.clear(); return true; }
    if kcode_work_ui::is_work_field(field) { return kcode_work_ui::field_clear(kcode_workbench::g_wb, field); }
    return false;
}

fn handle_text_input(st: chat_state::KChatState&, field: i32, text: const u8[:]) -> bool {
    if text.len == 0 || field == FLD_NONE { return false; }
    if field == FLD_COMPOSER {
        if !st.has_active_conv || st.nav != chat_state::NAV_CHATS || st.finding || st.modal != chat_state::MODAL_NONE || !kgpui::valid_utf8(text) { return false; }
        let n, end = chat_state::draft_range(st);
        if !chat_state::replace_draft(st, n, end, text) { return false; }
        if text == "@" && st.active_ch_type == 2 && !st.has_editing {
            let prev = if n == 0 { 0 } else { st.in_composer[n - 1] as i64 };
            let email = (prev >= 'a' && prev <= 'z') || (prev >= 'A' && prev <= 'Z') ||
                        (prev >= '0' && prev <= '9') || prev == '_' || prev == '.';
            st.mention_start = if email { -1 } else { n };
        } else if st.mention_start >= 0 && (n + text.len - st.mention_start > 129 ||
                  find(text, " ") >= 0 || find(text, "\n") >= 0 || find(text, "@") >= 0) {
            st.mention_start = -1;
        }
        st.mention_cursor = 0;
        st.drafts_dirty = true;
        composer::snap(st);
        return true;
    }
    var clean_buf: u8[>..] = [];
    sanitize_single_line(text, clean_buf);
    let clean = clean_buf[..];
    if clean.len == 0 { return false; }
    if field == FLD_FACE_SEARCH { append_bounded_128(st.face_query, clean); return true; }
    if field == FLD_SERVER { append_bounded_256(st.in_server, clean); validate_live_field(st, field); return true; }
    if field == FLD_ORG {
        let room = 64 - st.in_org.len;
        if room > 0 { st.in_org.append(clean[..(chat_state::text_prefix(clean, room))]); }
        validate_live_field(st, field);
        return true;
    }
    if field == FLD_ACCOUNT { append_bounded_128(st.in_account, clean); validate_live_field(st, field); return true; }
    if field == FLD_PASSWORD { append_bounded_128(st.in_password, clean); validate_live_field(st, field); return true; }
    if field == FLD_CONFIRM { append_bounded_128(st.in_confirm, clean); validate_live_field(st, field); return true; }
    if field == FLD_SEARCH { st.search_target.clear(); append_bounded_128(st.in_search, clean); return true; }
    if field == FLD_DIRECTORY {
        append_bounded_128(st.directory_query, clean);
        st.directory_id.clear();
        return true;
    }
    if field == FLD_NOTE && st.edit_note { append_bounded_128(st.contact_note, clean); return true; }
    if field == FLD_USER_SEARCH { st.searched_users = false; st.search_results.clear(); append_bounded_128(st.in_user_search, clean); return true; }
    if field == FLD_PICKER { st.file_page = 0; st.picker_cursor = 0; st.confirm_admin.clear(); append_bounded_128(st.picker_query, clean); return true; }
    if field == FLD_FIND { st.find_offset = 0; st.find_reset = true; append_bounded_128(st.find_query, clean); chat_state::invalidate_search(st); return true; }
    if field == FLD_GROUP_NAME { append_bounded_128(st.in_group_name, clean); st.err_modal.clear(); return true; }
    if field == FLD_NICK { append_bounded_128(st.in_nick, clean); st.err_profile.clear(); return true; }
    if field == FLD_AVATAR { append_bounded_512(st.in_avatar, clean); return true; }
    if field == FLD_OLD_PASS { append_bounded_128(st.in_old_pass, clean); st.err_pass_change.clear(); return true; }
    if field == FLD_NEW_PASS { append_bounded_128(st.in_new_pass, clean); st.err_pass_change.clear(); return true; }
    if field == FLD_ANNOUNCE { append_bounded_512(st.in_announcement, clean); return true; }
    if field == FLD_GROUP_RENAME { append_bounded_128(st.in_group_rename, clean); return true; }
    if field == FLD_FRIEND_GREET { append_bounded_128(st.in_friend_greeting, clean); return true; }
    if field == FLD_FEEDBACK { append_bounded_256(st.in_feedback, clean); return true; }
    if field == FLD_GROUP_NICK {
        let room = 64 - st.in_group_nick.len;
        if room > 0 { st.in_group_nick.append(clean[..(chat_state::text_prefix(clean, room))]); }
        return true;
    }
    if field == FLD_FAV_SEARCH {
        let room = 64 - st.in_fav_search.len;
        if room > 0 { st.in_fav_search.append(clean[..(chat_state::text_prefix(clean, room))]); }
        return true;
    }
    if field == FLD_MEMBER_FILTER {
        let room = 64 - st.in_member_filter.len;
        if room > 0 { st.in_member_filter.append(clean[..(chat_state::text_prefix(clean, room))]); }
        return true;
    }
    if field == FLD_ZHIPU_KEY {
        let room = 128 - st.in_zhipu_key.len;
        if room > 0 { st.in_zhipu_key.append(clean[..(chat_state::text_prefix(clean, room))]); }
        return true;
    }
    if field == FLD_ACTIVITY_X { append_bounded_512(st.in_activity_x_feed_url, clean); return true; }
    if field == FLD_ACTIVITY_GITHUB { append_bounded_512(st.in_activity_github_feed_url, clean); return true; }
    if field == FLD_RADAR_TOPICS { append_bounded_256(st.in_radar_topics, clean); return true; }
    if kcode_work_ui::is_work_field(field) { return kcode_work_ui::field_input(kcode_workbench::g_wb, field, text); }
    return false;
}

fn handle_backspace(st: chat_state::KChatState&, field: i32) -> bool {
    if field == FLD_FACE_SEARCH { pop_utf8_128(st.face_query); return true; }
    if field == FLD_SERVER { pop_utf8_256(st.in_server); validate_live_field(st, field); return true; }
    if field == FLD_ORG { pop_utf8_64(st.in_org); validate_live_field(st, field); return true; }
    if field == FLD_ACCOUNT { pop_utf8_128(st.in_account); validate_live_field(st, field); return true; }
    if field == FLD_PASSWORD { pop_utf8_128(st.in_password); validate_live_field(st, field); return true; }
    if field == FLD_CONFIRM { pop_utf8_128(st.in_confirm); validate_live_field(st, field); return true; }
    if field == FLD_COMPOSER {
        st.drafts_dirty = true;
        return composer::erase(st, false);
    }
    if field == FLD_SEARCH { st.search_target.clear(); pop_utf8_128(st.in_search); return true; }
    if field == FLD_DIRECTORY {
        pop_utf8_128(st.directory_query);
        st.directory_id.clear();
        return true;
    }
    if field == FLD_NOTE && st.edit_note { pop_utf8_128(st.contact_note); return true; }
    if field == FLD_USER_SEARCH { st.searched_users = false; st.search_results.clear(); pop_utf8_128(st.in_user_search); return true; }
    if field == FLD_PICKER { st.file_page = 0; st.confirm_admin.clear(); pop_utf8_128(st.picker_query); return true; }
    if field == FLD_FIND { st.find_offset = 0; st.find_reset = true; pop_utf8_128(st.find_query); chat_state::invalidate_search(st); return true; }
    if field == FLD_GROUP_NAME { pop_utf8_128(st.in_group_name); st.err_modal.clear(); return true; }
    if field == FLD_NICK { pop_utf8_128(st.in_nick); st.err_profile.clear(); return true; }
    if field == FLD_AVATAR { pop_utf8_512(st.in_avatar); return true; }
    if field == FLD_OLD_PASS { pop_utf8_128(st.in_old_pass); st.err_pass_change.clear(); return true; }
    if field == FLD_NEW_PASS { pop_utf8_128(st.in_new_pass); st.err_pass_change.clear(); return true; }
    if field == FLD_ANNOUNCE { pop_utf8_512(st.in_announcement); return true; }
    if field == FLD_GROUP_RENAME { pop_utf8_128(st.in_group_rename); return true; }
    if field == FLD_FRIEND_GREET { pop_utf8_128(st.in_friend_greeting); return true; }
    if field == FLD_FEEDBACK { pop_utf8_256(st.in_feedback); return true; }
    if field == FLD_GROUP_NICK { pop_utf8_64(st.in_group_nick); return true; }
    if field == FLD_FAV_SEARCH { pop_utf8_64(st.in_fav_search); return true; }
    if field == FLD_MEMBER_FILTER { pop_utf8_64(st.in_member_filter); return true; }
    if field == FLD_ZHIPU_KEY { pop_utf8_128(st.in_zhipu_key); return true; }
    if field == FLD_ACTIVITY_X { pop_utf8_512(st.in_activity_x_feed_url); return true; }
    if field == FLD_ACTIVITY_GITHUB { pop_utf8_512(st.in_activity_github_feed_url); return true; }
    if field == FLD_RADAR_TOPICS { pop_utf8_256(st.in_radar_topics); return true; }
    if kcode_work_ui::is_work_field(field) { return kcode_work_ui::field_backspace(kcode_workbench::g_wb, field); }
    return false;
}

fn show_person(st: chat_state::KChatState&, field: i32&, user: api_client::UserItem) -> bool {
    if user.user_id.len == 0 || user.user_id[..] == st.session.user_id[..] { return false; }
    st.nav = chat_state::NAV_CONTACTS;
    st.directory_query.clear();
    st.edit_note = false;
    field = FLD_NONE;
    if chat_state::friend_index(st, user.user_id[..]) >= 0 {
        st.contacts_tab = chat_state::TAB_FRIENDS;
        st.directory_id = user.user_id;
    } else {
        st.directory_id.clear();
        st.contacts_tab = chat_state::TAB_SEARCH;
        st.in_user_search = user.user_id;
        st.searched_users = true;
        st.search_results.clear();
        st.search_results.push(user);
    }
    return true;
}

// Only an explicit selection changes the mode used by the scissors and shortcuts.
fn screenshot_mode(action: i64, hide_window: bool) -> bool
    ensures select_hide: action != ACT_SCREENSHOT_HIDE || result
    ensures select_keep: action != ACT_SCREENSHOT_KEEP || !result
    ensures retain_mode: action == ACT_SCREENSHOT_KEEP || action == ACT_SCREENSHOT_HIDE || result == hide_window
{
    if action == ACT_SCREENSHOT_HIDE { return true; }
    if action == ACT_SCREENSHOT_KEEP { return false; }
    return hide_window;
}

fn starts_screenshot(action: i64) -> bool
    ensures capture_only: result == (action == ACT_SCREENSHOT || action == ACT_SCREENSHOT_HIDE || action == ACT_SCREENSHOT_KEEP)
{
    return action == ACT_SCREENSHOT || action == ACT_SCREENSHOT_HIDE || action == ACT_SCREENSHOT_KEEP;
}

// ---- Action Dispatcher ----

fn handle_action(st: chat_state::KChatState&, wsc: ws_client::WsClient&, active_field: i32&, action: i64) -> bool {
    if action < ACT_FRIEND_DEL_BASE || action >= ACT_FRIEND_DEL_BASE + st.friends.len { st.confirm_contact.clear(); }
    if action == ACT_MENTION_ALL && st.has_active_conv && st.active_ch_type == 2 && st.group_role >= 1 {
        active_field = FLD_COMPOSER;
        let tag = theme::tr(st.zh, "@All ", "@所有人 ");
        let start = if st.mention_start >= 0 && st.mention_start < st.in_composer.len { st.mention_start } else { chat_state::cursor_at(st) };
        let end = chat_state::cursor_at(st);
        let _ = chat_state::replace_draft(st, start, end, tag);
        st.mention_start = -1;
        st.drafts_dirty = true;
        composer::snap(st);
        return true;
    }
    if action >= ACT_MENTION && action < ACT_MENTION + st.group_members.len {
        active_field = FLD_COMPOSER;
        return choose_mention(st, action - ACT_MENTION);
    }
    if action > 0 { st.mention_start = -1; }
    if action != ACT_FIELD_BASE + FLD_SEARCH {
        st.search_target.clear();
        st.search_reveal = false;
    }
    let quick_was_open = st.quick_open;
    st.quick_open = false;
    let capture_menu_was_open = st.screenshot_menu_open;
    st.screenshot_menu_open = false;
    if action == ACT_SCREENSHOT_MENU || action == ACT_SCREENSHOT_CLOSE || starts_screenshot(action) {
        st.faces_open = false;
        st.menu_target.clear();
        st.message_menu.clear();
        st.screenshot_menu_open = action == ACT_SCREENSHOT_MENU && !capture_menu_was_open;
        st.screenshot_hide_window = screenshot_mode(action, st.screenshot_hide_window);
        return true;
    }
    if action != ACT_LEAVE_GROUP { st.confirm_leave = false; }
    if action != ACT_DISSOLVE_GROUP { st.confirm_dissolve = false; }
    if action < ACT_ADMIN_BASE || action >= ACT_ADMIN_BASE + st.group_members.len { st.confirm_admin.clear(); }
    if action < ACT_KICK_MEMBER_BASE || action >= ACT_KICK_MEMBER_BASE + st.group_members.len { st.confirm_kick.clear(); }
    if action < ACT_OWNER_BASE || action >= ACT_OWNER_BASE + st.group_members.len { st.confirm_owner.clear(); }
    if action != ACT_CONV_CLEAR { st.confirm_clear = false; }
    if action != ACT_LOGOUT && action != ACT_LOGOUT_KEEP { st.confirm_logout = false; }
    if action != ACT_CLEAR_CACHE { st.confirm_clear_cache = false; }
    if action == ACT_SRV_PANEL_KEEP {
        if active_field == FLD_SERVER || active_field == FLD_ORG { active_field = FLD_NONE; return true; }
        return false;
    }
    if action <= 0 { return false; }
    if action == ACT_WINDOW_MINIMIZE || action == ACT_WINDOW_MAXIMIZE || action == ACT_WINDOW_CLOSE {
        return window_frame::native_window_action(action);
    }
    if action == ACT_NAV_CHATS || action == ACT_NAV_CONTACTS || action == ACT_NAV_TRADE || action == ACT_NAV_ACTIVITY || action == ACT_NAV_KCODE || action == ACT_NAV_SETTINGS || action == ACT_OPEN_CMD { st.inspector_open = false; }
    if st.modal != chat_state::MODAL_NONE && (action == ACT_NAV_CHATS || action == ACT_NAV_CONTACTS ||
        action == ACT_NAV_TRADE || action == ACT_NAV_ACTIVITY || action == ACT_NAV_KCODE || action == ACT_NAV_SETTINGS || action == ACT_OPEN_CMD) {
        close_picker(st, active_field);
    }

    if action >= ACT_ROW_READ && action <= ACT_ROW_DELETE {
        let i = chat_state::menu_conversation(st);
        dismiss_context(st);
        if i < 0 { return true; }
        let c = st.conversations[i];
        if action == ACT_ROW_OPEN {
            chat_state::select_conversation(st, wsc, c.target_id[..], c.channel_type);
            active_field = FLD_COMPOSER;
        } else if !st.demo && !wsc.connected {
            chat_state::notify_toast(st, theme::tr(st.zh, "Offline. Reconnecting…", "连接已断开，正在重连…"));
        } else if action == ACT_ROW_DELETE {
            var q: u8[>..] = [];
            protocol::enc_conver_action(c.target_id[..], c.channel_type, false, false, q);
            let _ = ws_client::query(wsc, "del_conv", "del_convers", "", q[..]);
            let was_cur = st.has_active_conv && st.active_target[..] == c.target_id[..] && st.active_ch_type == c.channel_type;
            for j in i + 1..st.conversations.len { st.conversations[j - 1] = st.conversations[j]; }
            st.conversations.resize(st.conversations.len - 1, chat_state::ConversationItem { .. });
            chat_state::clear_draft_for(st, c.target_id[..], c.channel_type);
            if was_cur {
                st.has_active_conv = false;
                st.inspector_open = false;
                st.has_editing = false;
                st.editing_msg_id.clear();
                st.has_reply = false;
                chat_state::trim_mentions(st, 0);
                chat_state::reset_cursor(st);
                st.in_composer.clear();
                active_field = FLD_NONE;
            }
            st.drafts_dirty = true;
            chat_state::notify_toast(st, theme::tr(st.zh, "Conversation removed", "已删除会话"));
        } else if action == ACT_ROW_PIN { chat_state::toggle_conv_top(st, wsc, c.target_id[..], c.channel_type); }
        else if action == ACT_ROW_MUTE { chat_state::toggle_conv_mute(st, wsc, c.target_id[..], c.channel_type); }
        else { chat_state::toggle_unread(st, wsc, i); }
        return true;
    }
    // Transient chat controls close when another action takes focus.
    st.menu_target.clear();
    if action >= ACT_MENU_BASE && action < ACT_MENU_BASE + st.messages.len {
        let mid = st.messages[action - ACT_MENU_BASE].msg_id;
        if mid[..] == st.message_menu[..] { st.message_menu.clear(); }
        else { chat_state::set128(st.message_menu, mid[..]); }
        st.faces_open = false;
        return true;
    }
    if action == ACT_PROFILE_POP_CLOSE {
        st.profile_pop_open = false;
        return true;
    }
    if action == ACT_PROFILE_POP_CHAT && st.profile_pop_open && st.profile_pop_uid.len > 0 {
        let uid = st.profile_pop_uid;
        let nm = st.profile_pop_name;
        st.profile_pop_open = false;
        if uid[..] != st.session.user_id[..] {
            st.nav = chat_state::NAV_CHATS;
            chat_state::open_or_create_conversation(st, wsc, uid[..], 1, if nm.len > 0 { nm[..] } else { uid[..] });
            active_field = FLD_COMPOSER;
        }
        return true;
    }
    if action == ACT_PROFILE_POP_ADD && st.profile_pop_open && st.profile_pop_uid.len > 0 {
        let uid = st.profile_pop_uid;
        st.profile_pop_open = false;
        if uid[..] != st.session.user_id[..] && chat_state::friend_index(st, uid[..]) < 0 && chat_state::request_index(st, uid[..]) < 0 {
            let c = chat_state::make_api(st);
            var err: u8[>..] = [];
            if st.demo || api_client::apply_friend(c, uid[..], err, "") {
                if !st.demo { let _ = chat_state::refresh_contacts(st); }
                chat_state::notify_toast(st, theme::tr(st.zh, "Friend request sent", "已发送好友申请"));
            } else {
                chat_state::notify_toast(st, if err.len > 0 { err[..] } else { theme::tr(st.zh, "Could not send request", "发送好友申请失败") });
            }
        }
        return true;
    }
    if action == ACT_PROFILE_POP_FULL && st.profile_pop_open && st.profile_pop_uid.len > 0 {
        let uid = st.profile_pop_uid;
        let nm = st.profile_pop_name;
        let av = st.profile_pop_avatar;
        st.profile_pop_open = false;
        var u = api_client::UserItem { user_id: uid, nickname: nm, .. };
        chat_state::set512(u.avatar, av[..]);
        return show_person(st, active_field, u);
    }
    if action == ACT_PROFILE_POP_SETTINGS && st.profile_pop_open {
        st.profile_pop_open = false;
        st.nav = chat_state::NAV_SETTINGS;
        st.settings_page = 0;
        active_field = FLD_NONE;
        return true;
    }
    dismiss_context(st);
    if action == ACT_QUICK || action == ACT_QUICK_CLOSE {
        st.quick_open = action == ACT_QUICK && !quick_was_open;
        st.faces_open = false;
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_COPY_WALLET && st.session.active {
        let val = if st.session.wallet_address.len > 0 { st.session.wallet_address[..] } else { st.session.user_id[..] };
        chat_state::set512(st.pending_copy_text, val);
        chat_state::notify_toast(st, theme::tr(st.zh, "Wallet address copied", "钱包地址已复制"));
        return true;
    }
    if action == ACT_COPY_PEER_WALLET && st.nav == chat_state::NAV_CONTACTS {
        let idx = chat_state::friend_index(st, st.directory_id[..]);
        if idx >= 0 {
            let val = if st.friends[idx].account.len > 0 { st.friends[idx].account[..] } else { st.friends[idx].user_id[..] };
            chat_state::set512(st.pending_copy_text, val);
            chat_state::notify_toast(st, theme::tr(st.zh, "Wallet address copied", "钱包地址已复制"));
            return true;
        }
        return false;
    }
    if action == ACT_UNPIN_MSG && st.has_active_conv {
        if st.active_ch_type == 2 && st.group_role < 1 { return false; }
        chat_state::unpin_message(st, wsc);
        return true;
    }
    if action == ACT_CANCEL_ANNOUNCE {
        st.in_announcement = st.group_announce;
        active_field = FLD_COMPOSER;
        return true;
    }
    if action == ACT_RENAME_GROUP_START && st.has_active_conv && st.active_ch_type == 2 && chat_state::can_announce(st) {
        st.editing_group_name = true;
        chat_state::set128(st.in_group_rename, st.active_title[..]);
        active_field = FLD_GROUP_RENAME;
        return true;
    }
    if action == ACT_RENAME_GROUP_CANCEL {
        st.editing_group_name = false;
        st.in_group_rename.clear();
        active_field = FLD_COMPOSER;
        return true;
    }
    if action == ACT_RENAME_GROUP_SAVE && st.has_active_conv && st.active_ch_type == 2 && chat_state::can_announce(st) {
        let nm = trim(st.in_group_rename[..]);
        if nm.len == 0 {
            chat_state::notify_toast(st, theme::tr(st.zh, "Group name cannot be empty", "群名称不能为空"));
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if st.demo || api_client::update_group(c, st.active_target[..], nm, "", err) {
            chat_state::set128(st.active_title, nm);
            for ci in st.conversations.len {
                if st.conversations[ci].channel_type == 2 && st.conversations[ci].target_id[..] == st.active_target[..] {
                    chat_state::set128(st.conversations[ci].title, nm);
                }
            }
            let gi = chat_state::group_index(st, st.active_target[..]);
            if gi >= 0 { chat_state::set128(st.groups[gi].group_name, nm); }
            st.editing_group_name = false;
            st.in_group_rename.clear();
            active_field = FLD_COMPOSER;
            chat_state::notify_toast(st, theme::tr(st.zh, "Group name updated", "群名称已更新"));
        } else {
            chat_state::notify_toast(st, err[..]);
        }
        return true;
    }
    if action >= ACT_GROUP_PERSON && action < ACT_GROUP_PERSON + 9 && st.nav == chat_state::NAV_CONTACTS && st.contacts_tab == chat_state::TAB_GROUPS {
        let index = chat_state::group_index(st, st.directory_id[..]);
        let j = action - ACT_GROUP_PERSON;
        if index < 0 || j >= st.groups[index].faces.len { return false; }
        let face = st.groups[index].faces[j];
        var user = api_client::UserItem { user_id: face.uid, nickname: face.name, .. };
        chat_state::set512(user.avatar, face.photo[..]);
        return show_person(st, active_field, user);
    }
    if action >= ACT_MEMBER_PROFILE && action < ACT_MEMBER_PROFILE + st.group_members.len && st.active_ch_type == 2 {
        let user = st.group_members[action - ACT_MEMBER_PROFILE];
        if st.modal == chat_state::MODAL_MEMBERS { close_picker(st, active_field); }
        return show_person(st, active_field, user);
    }
    if action >= ACT_SENDER_PROFILE && action < ACT_SENDER_PROFILE + st.messages.len {
        let m = st.messages[action - ACT_SENDER_PROFILE];
        if m.conv_target[..] != st.active_target[..] || m.channel_type != st.active_ch_type { return false; }
        dismiss_context(st);
        st.faces_open = false;
        var uid: u8[..128] = "";
        var nm:  u8[..128] = "";
        var av:  u8[..512] = "";
        if m.is_send {
            uid = st.session.user_id;
            nm = if st.session.nickname.len > 0 { st.session.nickname } else { st.session.user_id };
            av = st.session.avatar;
        } else {
            uid = if m.sender_id.len > 0 { m.sender_id } else { st.active_target };
            nm = if m.sender_name.len > 0 { m.sender_name } else if m.channel_type == 1 { st.active_title } else { uid };
            let fi = chat_state::friend_index(st, uid[..]);
            if fi >= 0 {
                if st.friends[fi].nickname.len > 0 { nm = st.friends[fi].nickname; }
                av = st.friends[fi].avatar;
            } else {
                for gm in st.group_members {
                    if gm.user_id[..] == uid[..] {
                        if gm.nickname.len > 0 { nm = gm.nickname; }
                        av = gm.avatar;
                        break;
                    }
                }
            }
        }
        if uid.len == 0 { return false; }
        st.profile_pop_open = true;
        st.profile_pop_uid = uid;
        st.profile_pop_name = nm;
        st.profile_pop_avatar = av;
        return true;
    }
    if action == ACT_PEER_PROFILE && st.has_active_conv && st.active_ch_type == 1 {
        return show_person(st, active_field, api_client::UserItem { user_id: st.active_target, nickname: st.active_title, .. });
    }
    if action == ACT_ADD_CONTACT {
        st.nav = chat_state::NAV_CONTACTS;
        st.contacts_tab = chat_state::TAB_SEARCH;
        st.directory_id.clear();
        st.edit_note = false;
        active_field = FLD_USER_SEARCH;
        return true;
    }
    if action == ACT_FACES || action == ACT_ATTACH { st.inspector_open = false; }
    if action == ACT_FACES || action == ACT_FACE_DISMISS {
        st.faces_open = action == ACT_FACES && !st.faces_open;
        st.face_tab = 1;
        st.face_query.clear();
        st.react_picker_mid.clear();
        active_field = FLD_COMPOSER;
        return true;
    }
    if action == ACT_FACE_PANEL {
        if active_field != FLD_NONE && active_field != FLD_COMPOSER { active_field = FLD_NONE; }
        return true;
    }
    if action >= ACT_FACE_TAB && action <= ACT_FACE_TAB + 3 {
        st.face_tab = (action - ACT_FACE_TAB) as! i32;
        st.face_query.clear();
        active_field = if st.face_tab == 0 { FLD_FACE_SEARCH } else { FLD_COMPOSER };
        return true;
    }
    if action == ACT_FIELD_BASE + FLD_FACE_SEARCH { active_field = FLD_FACE_SEARCH; return true; }
    if action >= ACT_FACE_BASE && action < ACT_FACE_BASE + emoji::ITEMS.len {
        let face = action - ACT_FACE_BASE;
        if st.face_tab == 3 {
            for i in st.saved_faces.len {
                if st.saved_faces[i] == face {
                    for j in i + 1..st.saved_faces.len { st.saved_faces[j - 1] = st.saved_faces[j]; }
                    st.saved_faces.resize(st.saved_faces.len - 1, 0);
                    return true;
                }
            }
            st.saved_faces.push(face);
            return true;
        }
        if st.react_picker_mid.len > 0 {
            var key_buf: u8[..32] = "";
            let raw_k = canonical_reaction_key(emoji::ITEMS[face]);
            let kl = if raw_k.len > 32 { 32 } else { raw_k.len };
            if kl > 0 { key_buf.append(raw_k[..kl]); }
            let mid = st.react_picker_mid;
            chat_state::toggle_reaction(st, wsc, mid[..], key_buf[..]);
            motion::kick_reaction(mid[..], key_buf[..]);
            var rnext: i64[>..] = [];
            rnext.push(face);
            for item in st.recent_faces { if item != face && rnext.len < 10 { rnext.push(item); } }
            st.recent_faces.clear();
            st.recent_faces.append(rnext[..]);
            st.react_picker_mid.clear();
            st.face_query.clear();
            st.faces_open = false;
            active_field = FLD_COMPOSER;
            return true;
        }
        if !handle_text_input(st, FLD_COMPOSER, emoji::ITEMS[face]) { return false; }
        var next: i64[>..] = [];
        next.push(face);
        for item in st.recent_faces { if item != face && next.len < 10 { next.push(item); } }
        st.recent_faces.clear();
        st.recent_faces.append(next[..]);
        st.faces_open = false;
        active_field = FLD_COMPOSER;
        return true;
    }
    st.faces_open = false;
    st.react_picker_mid.clear();
    if active_field == FLD_FACE_SEARCH { active_field = FLD_COMPOSER; }
    if action == ACT_LOOKUP_RETRY {
        chat_state::reset_lookup(st);
        active_field = FLD_SEARCH;
        return true;
    }
    if action >= ACT_LOOKUP && action < ACT_LOOKUP + st.lookup_hits.len {
        if !chat_state::lookup_current(st) || st.modal != chat_state::MODAL_NONE { return false; }
        let hit = st.lookup_hits[action - ACT_LOOKUP];
        let query = st.lookup_term;
        let title = lookup_title(st, hit);
        chat_state::reset_lookup(st);
        st.in_search.clear();
        chat_state::open_or_create_conversation(st, wsc, hit.conv_target[..], hit.channel_type, title[..], true);
        st.find_query = query;
        st.find_offset = 0;
        st.find_reset = true;
        chat_state::invalidate_search(st);
        active_field = FLD_FIND;
        return true;
    }
    if action == ACT_CLEAR_SEARCH {
        st.in_search.clear();
        st.conv_filter = 0;
        active_field = if st.finding { FLD_FIND } else if st.has_active_conv { FLD_COMPOSER } else { FLD_NONE };
        return true;
    }
    if action >= ACT_FIELD_BASE && action < ACT_FIELD_BASE + 90 {
        active_field = (action - ACT_FIELD_BASE) as! i32;
        if active_field == FLD_DIRECTORY &&
           (st.contacts_tab == chat_state::TAB_COLLAPSED || st.contacts_tab == chat_state::TAB_SEARCH || st.contacts_tab == chat_state::TAB_REQUESTS) {
            st.contacts_tab = chat_state::TAB_FRIENDS;
        }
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
    if action == ACT_TOGGLE_LANG_MENU {
        st.show_lang_menu = !st.show_lang_menu;
        if st.show_lang_menu { st.show_server_cfg = false; }
        return true;
    }
    if action == ACT_TOGGLE_SRV_CFG {
        if st.device_form { chat_state::cancel_wallet_login(st); active_field = FLD_NONE; }
        st.show_server_cfg = !st.show_server_cfg;
        if st.show_server_cfg {
            st.show_lang_menu = false;
            st.saved_server = st.in_server;
            st.saved_org = st.in_org;
            active_field = FLD_SERVER;
        } else {
            if st.saved_server.len > 0 { st.in_server = st.saved_server; }
            if st.saved_org.len > 0 { st.in_org = st.saved_org; }
            st.err_server.clear();
            st.err_org.clear();
            if active_field == FLD_SERVER || active_field == FLD_ORG { active_field = FLD_NONE; }
        }
        return true;
    }
    if action == ACT_SRV_CLEAR {
        st.in_server.clear();
        st.err_server.clear();
        st.auth_error.clear();
        st.server_status.clear();
        st.gateway_online = 0;
        active_field = FLD_SERVER;
        return true;
    }
    if action == ACT_AUTH_SAVE_SRV {
        var clean_srv: u8[>..] = [];
        clean_srv.append(trim(st.in_server[..]));
        while clean_srv.len > 8 && clean_srv[clean_srv.len - 1] == '/' {
            clean_srv.pop();
        }
        chat_state::set256(st.in_server, clean_srv[..]);
        var clean_org: u8[>..] = [];
        clean_org.append(trim(st.in_org[..]));
        chat_state::set64(st.in_org, clean_org[..]);
        if !chat_state::validate_auth_form(st) {
            if st.err_server.len > 0 { active_field = FLD_SERVER; }
            else if st.err_org.len > 0 { active_field = FLD_ORG; }
            return true;
        }
        st.show_server_cfg = false;
        active_field = FLD_NONE;
        st.gateway_online = 0;
        st.health_check_pending = true;
        st.update_auto_checked = false;
        chat_state::set128(st.server_status, theme::tr(st.zh, "Checking gateway…", "正在检测连通性…"));
        return true;
    }
    if action == ACT_SRV_PRESET_LOCAL {
        chat_state::set256(st.in_server, chat_state::DEV_SERVER_URL);
        st.err_server.clear();
        st.auth_error.clear();
        st.gateway_online = 0;
        st.health_check_pending = true;
        chat_state::set128(st.server_status, theme::tr(st.zh, "Checking gateway…", "正在检测连通性…"));
        return true;
    }
    if action == ACT_SRV_PRESET_DEFAULT {
        chat_state::set256(st.in_server, chat_state::DEFAULT_SERVER_URL);
        st.err_server.clear();
        st.auth_error.clear();
        st.gateway_online = 0;
        st.health_check_pending = true;
        chat_state::set128(st.server_status, theme::tr(st.zh, "Checking gateway…", "正在检测连通性…"));
        return true;
    }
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
    if action == ACT_WALLET_CANCEL {
        active_field = FLD_NONE;
        chat_state::cancel_wallet_login(st);
        st.auth_error.clear();
        return true;
    }
    if action == ACT_AUTH_CHECK_SRV {
        st.gateway_online = 0;
        st.health_check_pending = true;
        chat_state::set128(st.server_status, theme::tr(st.zh, "Checking gateway…", "正在检测连通性…"));
        return true;
    }
    if action == ACT_WEB_WALLET && !st.wallet_pending && !st.session.active {
        chat_state::cancel_wallet_login(st);
        active_field = FLD_NONE;
        return chat_state::start_wallet_login(st);
    }
    if action == ACT_AUTH_SUBMIT && st.async_net_enabled {
        let _ = chat_state::submit_device(st, "desktop");
        if st.err_server.len > 0 || st.err_org.len > 0 { st.show_server_cfg = true; active_field = FLD_SERVER; }
        else if st.device_form && !st.wallet_pending { active_field = FLD_PASSWORD; }
        else { active_field = FLD_NONE; }
        return true;
    }
    if action == ACT_AUTH_SUBMIT {
        if chat_state::submit_auth(st, wsc) {
            st.show_server_cfg = false;
            active_field = FLD_NONE;
        } else {
            if st.err_server.len > 0 { st.show_server_cfg = true; active_field = FLD_SERVER; }
            else if st.err_org.len > 0 { st.show_server_cfg = true; active_field = FLD_ORG; }
        }
        return true;
    }

    // Global navigation & chrome
    if st.nav == chat_state::NAV_SETTINGS && (action == ACT_SETTINGS_CLOSE || action == ACT_NAV_CHATS || action == ACT_NAV_CONTACTS || action == ACT_NAV_ACTIVITY || action == ACT_NAV_KCODE ||
        action == ACT_NAV_SETTINGS || action == ACT_OPEN_CMD ||
        (action >= ACT_PREFERENCES && action < ACT_PREFERENCES + 4)) {
        st.in_old_pass.clear();
        st.in_new_pass.clear();
        st.err_pass_change.clear();
    }
    if action == ACT_SETTINGS_CLOSE && st.nav == chat_state::NAV_SETTINGS {
        if st.settings_origin != chat_state::NAV_SETTINGS && st.settings_origin != chat_state::NAV_CHATS {
            st.nav = st.settings_origin;
            active_field = FLD_NONE;
            return true;
        }
    }
    if action == ACT_PREF_PRIVACY && st.nav == chat_state::NAV_SETTINGS {
        st.settings_page = 4;
        chat_state::refresh_blocked_users(st);
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_PREF_NETWORK && st.nav == chat_state::NAV_SETTINGS {
        st.settings_page = 5;
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_PREF_LANG && st.nav == chat_state::NAV_SETTINGS {
        st.settings_page = 6;
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_PREF_VOICE && st.nav == chat_state::NAV_SETTINGS {
        st.settings_page = 7;
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_PREF_ABOUT && st.nav == chat_state::NAV_SETTINGS {
        st.settings_page = 8;
        active_field = FLD_NONE;
        return true;
    }
    if action >= ACT_PREFERENCES && action < ACT_PREFERENCES + 4 && st.nav == chat_state::NAV_SETTINGS {
        st.settings_page = action - ACT_PREFERENCES;
        if st.settings_page == 1 { let _ = chat_state::refresh_sessions(st); }
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_NAV_CHATS || action == ACT_OPEN_CMD || action == ACT_SETTINGS_CLOSE {
        if action == ACT_OPEN_CMD && st.modal != chat_state::MODAL_NONE { return false; }
        chat_state::show_chats(st);
        if action == ACT_OPEN_CMD {
            st.finding = false;
            st.conv_filter = chat_state::FILTER_ALL;
            st.in_search.clear();
            active_field = FLD_SEARCH;
        } else {
            active_field = if st.finding { FLD_FIND } else if st.has_active_conv { FLD_COMPOSER } else { FLD_NONE };
        }
        return true;
    }
    if action == ACT_NAV_CONTACTS {
        st.nav = chat_state::NAV_CONTACTS;
        if st.async_net_enabled && st.session.active && !st.demo { st.async_contacts_pending = true; }
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_NAV_ACTIVITY {
        chat_state::show_activity(st);
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_NAV_KCODE {
        st.nav = chat_state::NAV_KCODE;
        kcode_workbench::ensure_initialized(kcode_workbench::g_wb, st.demo);
        kcode_workbench::g_wb.settings_open = false;
        active_field = kcode_work_ui::FLD_CHAT_INPUT;
        return true;
    }
    if kcode_work_ui::is_work_action(action) {
        kcode_workbench::ensure_initialized(kcode_workbench::g_wb, st.demo);
        return kcode_work_ui::handle_action(kcode_workbench::g_wb, action, active_field, st.zh, ws_client::now_ms());
    }
    if action == ACT_NAV_TRADE {
        st.nav = chat_state::NAV_TRADE;
        st.trade_dirty = true;
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_TRADE_DRAWER_CLOSE {
        st.trade_drawer_open = false;
        return true;
    }
    if action == ACT_TRADE_OPEN_FULL {
        st.trade_drawer_open = false;
        st.nav = chat_state::NAV_TRADE;
        st.trade_dirty = true;
        return true;
    }
    if action >= ACT_TRADE_TF_15M && action <= ACT_TRADE_TF_1D {
        let tf = if action == ACT_TRADE_TF_15M { "15m" } else if action == ACT_TRADE_TF_1H { "1h" } else if action == ACT_TRADE_TF_4H { "4h" } else { "1D" };
        chat_state::open_trade_symbol(st, st.trade_symbol[..], tf, false);
        return true;
    }
    if action >= ACT_TRADE_SYM_BTC && action <= ACT_TRADE_SYM_ETHP {
        let sym = if action == ACT_TRADE_SYM_BTC { "BTCUSDT" } else if action == ACT_TRADE_SYM_ETH { "ETHUSDT" } else if action == ACT_TRADE_SYM_SOL { "SOLUSDT" } else { "ETH-PERP" };
        chat_state::open_trade_symbol(st, sym, st.trade_tf[..], false);
        return true;
    }
    if action == ACT_TRADE_IND_EMA { st.trade_ind_ema = !st.trade_ind_ema;    st.trade_dirty = true; return true; }
    if action == ACT_TRADE_IND_RSI { st.trade_ind_rsi = !st.trade_ind_rsi;    st.trade_dirty = true; return true; }
    if action == ACT_TRADE_IND_MACD { st.trade_ind_macd = !st.trade_ind_macd; st.trade_dirty = true; return true; }
    if action == ACT_TRADE_IND_VPVR { st.trade_ind_vpvr = !st.trade_ind_vpvr; st.trade_dirty = true; return true; }
    if action == ACT_TRADE_RUN_PINE { st.trade_pine_run_req = true; return true; }
    if action == ACT_TRADE_SHARE_CHAT {
        if !st.has_active_conv {
            chat_state::notify_toast(st, theme::tr(st.zh, "Select a conversation in Chats first", "请先在消息页选择一个会话"));
            return true;
        }
        st.trade_share_req = true;
        return true;
    }
    if action == ACT_TRADE_OPEN_KSTUDIO {
        var rec = kplugin::TradeRecipe { .. };
        chat_state::build_active_trade_recipe(st, rec);
        var dl: u8[>..] = [];
        kplugin::encode_trade_deeplink(rec, dl);
        kplugin::copy_trunc_str160(st.trade_deeplink, dl[..]);
        chat_state::notify_toast(st, str(theme::tr(st.zh, "KStudio link: ", "KStudio 链接："), dl[..]));
        return true;
    }
    if action >= ACT_CARD_OPEN_BASE && action < ACT_CARD_OPEN_BASE + 100000 {
        let mi = action - ACT_CARD_OPEN_BASE;
        if mi >= 0 && mi < st.messages.len {
            let _ = chat_state::open_trade_from_card_json(st, st.messages[mi].raw_content[..], true);
            return true;
        }
    }
    if action >= ACT_CARD_KSTUDIO_BASE && action < ACT_CARD_KSTUDIO_BASE + 100000 {
        let mi = action - ACT_CARD_KSTUDIO_BASE;
        if mi >= 0 && mi < st.messages.len {
            var card = kplugin::PluginCardEnvelope { .. };
            if kplugin::decode_card_envelope(st.messages[mi].raw_content[..], card) {
                var dl: u8[>..] = [];
                kplugin::encode_trade_deeplink(card.recipe, dl);
                kplugin::copy_trunc_str160(st.trade_deeplink, dl[..]);
                chat_state::notify_toast(st, str(theme::tr(st.zh, "KStudio link: ", "KStudio 链接："), dl[..]));
                return true;
            }
        }
    }
    if action >= ACT_CASHTAG_BASE && action < ACT_CASHTAG_BASE + 400000 {
        let off = action - ACT_CASHTAG_BASE;
        let mi = off / 4;
        let ti = off % 4;
        if mi >= 0 && mi < st.messages.len {
            var tags = kplugin::CashtagList { .. };
            let tc = kplugin::extract_cashtags(st.messages[mi].text[..], tags);
            if ti >= 0 && ti < tc {
                chat_state::open_trade_symbol(st, tags.symbols[ti][..], "1h", true);
                return true;
            }
        }
    }
    if action == ACT_NAV_SETTINGS {
        if st.nav != chat_state::NAV_SETTINGS { st.settings_origin = st.nav; }
        st.nav = chat_state::NAV_SETTINGS;
        st.settings_page = 0;
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_ACTIVITY_FILTER_ALL && st.nav == chat_state::NAV_ACTIVITY {
        st.activity_filter = activity::FILTER_ALL;
        st.activity_scroll_top_pending = true;
        st.activity_scroll_y = 0.0;
        return true;
    }
    if action == ACT_ACTIVITY_FILTER_GITHUB && st.nav == chat_state::NAV_ACTIVITY {
        st.activity_filter = activity::FILTER_GITHUB;
        st.activity_scroll_top_pending = true;
        st.activity_scroll_y = 0.0;
        return true;
    }
    if action == ACT_ACTIVITY_FILTER_HN && st.nav == chat_state::NAV_ACTIVITY {
        st.activity_filter = activity::FILTER_HN;
        st.activity_scroll_top_pending = true;
        st.activity_scroll_y = 0.0;
        return true;
    }
    if action == ACT_ACTIVITY_FILTER_X && st.nav == chat_state::NAV_ACTIVITY {
        st.activity_filter = activity::FILTER_X;
        st.activity_scroll_top_pending = true;
        st.activity_scroll_y = 0.0;
        return true;
    }
    if action == ACT_ACTIVITY_FILTER_RSS && st.nav == chat_state::NAV_ACTIVITY {
        st.activity_filter = activity::FILTER_RSS;
        st.activity_scroll_top_pending = true;
        st.activity_scroll_y = 0.0;
        return true;
    }
    if action == ACT_ACTIVITY_FILTER_BOOKMARKED && st.nav == chat_state::NAV_ACTIVITY {
        st.activity_filter = activity::FILTER_BOOKMARKED;
        st.activity_scroll_top_pending = true;
        st.activity_scroll_y = 0.0;
        return true;
    }
    if action == ACT_ACTIVITY_TOGGLE_UNREAD && st.nav == chat_state::NAV_ACTIVITY {
        st.activity_unread_only = !st.activity_unread_only;
        st.activity_scroll_top_pending = true;
        st.activity_scroll_y = 0.0;
        return true;
    }
    if action == ACT_ACTIVITY_SCROLL_TOP && st.nav == chat_state::NAV_ACTIVITY {
        st.activity_scroll_top_pending = true;
        st.activity_scroll_y = 0.0;
        return true;
    }
    if action == ACT_ACTIVITY_MARK_ALL_READ && st.nav == chat_state::NAV_ACTIVITY {
        let _ = chat_state::mark_all_activity_read(st);
        return true;
    }
    if action == ACT_ACTIVITY_REFRESH && st.nav == chat_state::NAV_ACTIVITY {
        chat_state::activity_request_refresh(st, true);
        return true;
    }
    if action == ACT_ACTIVITY_PREFS && st.nav == chat_state::NAV_ACTIVITY {
        st.activity_preferences_open = !st.activity_preferences_open;
        st.in_activity_x_feed_url = st.activity_x_feed_url;
        st.in_activity_github_feed_url = st.activity_github_feed_url;
        st.in_radar_topics = st.radar_topics;
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_ACTIVITY_SAVE && st.nav == chat_state::NAV_ACTIVITY {
        chat_state::activity_commit_preferences(st);
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_ACTIVITY_TOGGLE_X && st.nav == chat_state::NAV_ACTIVITY { st.activity_show_x = !st.activity_show_x; st.radar_prefs_save_pending = st.session.active && !st.demo; chat_state::activity_request_refresh(st); return true; }
    if action == ACT_ACTIVITY_TOGGLE_GITHUB && st.nav == chat_state::NAV_ACTIVITY { st.activity_show_github = !st.activity_show_github; st.radar_prefs_save_pending = st.session.active && !st.demo; chat_state::activity_request_refresh(st); return true; }
    if action == ACT_ACTIVITY_TOGGLE_HN && st.nav == chat_state::NAV_ACTIVITY { st.activity_show_hn = !st.activity_show_hn; st.radar_prefs_save_pending = st.session.active && !st.demo; chat_state::activity_request_refresh(st); return true; }
    if action == ACT_ACTIVITY_TOGGLE_RSS && st.nav == chat_state::NAV_ACTIVITY { st.activity_show_rss = !st.activity_show_rss; st.radar_prefs_save_pending = st.session.active && !st.demo; chat_state::activity_request_refresh(st); return true; }
    if action == ACT_ACTIVITY_CYCLE_MIN_SCORE && st.nav == chat_state::NAV_ACTIVITY {
        st.radar_min_score = activity::next_min_score(st.radar_min_score);
        st.radar_prefs_save_pending = st.session.active && !st.demo;
        chat_state::activity_request_refresh(st);
        return true;
    }
    if action == ACT_ACTIVITY_TOGGLE_NOTIFY && st.nav == chat_state::NAV_ACTIVITY { st.activity_notify = !st.activity_notify; return true; }
    if action == ACT_ACTIVITY_CYCLE_REFRESH && st.nav == chat_state::NAV_ACTIVITY {
        st.activity_refresh_minutes = activity::next_refresh_minutes(st.activity_refresh_minutes);
        st.activity_next_refresh_ms = 0;
        return true;
    }
    if action >= ACT_ACTIVITY_OPEN_ITEM_BASE && action < ACT_ACTIVITY_OPEN_ITEM_BASE + st.activity_items.len && st.nav == chat_state::NAV_ACTIVITY {
        let idx = action - ACT_ACTIVITY_OPEN_ITEM_BASE;
        if idx >= 0 && idx < st.activity_items.len && st.activity_items[idx].url.len > 0 {
            chat_state::mark_activity_item_read(st, idx);
            let _ = window_frame::open_url(st.activity_items[idx].url[..]);
            return true;
        }
    }
    if action >= ACT_ACTIVITY_BOOKMARK_BASE && action < ACT_ACTIVITY_BOOKMARK_BASE + st.activity_items.len && st.nav == chat_state::NAV_ACTIVITY {
        let idx = action - ACT_ACTIVITY_BOOKMARK_BASE;
        return chat_state::toggle_activity_bookmark(st, idx);
    }
    if action >= ACT_ACTIVITY_TRANSLATE_BASE && action < ACT_ACTIVITY_TRANSLATE_BASE + st.activity_items.len && st.nav == chat_state::NAV_ACTIVITY {
        let idx = action - ACT_ACTIVITY_TRANSLATE_BASE;
        return chat_state::trigger_translate_activity(st, idx);
    }
    if action == ACT_SEND_KEY && st.nav == chat_state::NAV_SETTINGS { st.modified_return = !st.modified_return; st.settings_sync_dirty = true; return true; }
    if action == ACT_TOGGLE_SOUND { st.notify_sound = !st.notify_sound; st.settings_sync_dirty = true; return true; }
    if action == ACT_TOGGLE_DND { st.notify_dnd = !st.notify_dnd; st.settings_sync_dirty = true; return true; }
    if action == ACT_TOGGLE_PREVIEW { st.notify_preview = !st.notify_preview; st.settings_sync_dirty = true; return true; }
    if action == ACT_TOGGLE_DOCK_BADGE { st.notify_dock_badge = !st.notify_dock_badge; st.settings_sync_dirty = true; return true; }
    if action == ACT_TOGGLE_MENTION_ONLY { st.notify_mention_only = !st.notify_mention_only; st.settings_sync_dirty = true; return true; }
    if action == ACT_CYCLE_SOUND {
        let cur = st.notify_sound_name[..];
        let next = if cur == "Glass" { "Pop" } else if cur == "Pop" { "Tink" } else if cur == "Tink" { "Ping" } else { "Glass" };
        st.notify_sound_name.clear();
        st.notify_sound_name.append(next);
        st.sound_preview_pending = true;
        st.settings_sync_dirty = true;
        return true;
    }
    if action == ACT_DISMISS_NOTIFY {
        chat_state::dismiss_notification_banner(st);
        return true;
    }
    if action == ACT_OPEN_NOTIFY {
        let ch = st.notify_channel;
        let tid = st.notify_target;
        chat_state::dismiss_notification_banner(st);
        st.modal = chat_state::MODAL_NONE;
        st.inspector_open = false;
        st.finding = false;
        if ch == 3 {
            st.nav = chat_state::NAV_CONTACTS;
            st.contacts_tab = chat_state::TAB_REQUESTS;
            st.directory_id.clear();
            active_field = FLD_NONE;
            return true;
        }
        if tid.len > 0 && (ch == 1 || ch == 2) {
            st.nav = chat_state::NAV_CHATS;
            chat_state::select_conversation(st, wsc, tid[..], ch);
            active_field = FLD_COMPOSER;
            return true;
        }
        return true;
    }
    if action == ACT_TEST_NOTIFY {
        let body = if st.notify_preview {
            theme::tr(st.zh, "Desktop banner and alert sound are active.", "桌面系统横幅与应用内通知已就绪。")
        } else {
            theme::tr(st.zh, "You have a new message", "收到一条新消息")
        };
        chat_state::queue_notification(st,
            if st.session.nickname.len > 0 { st.session.nickname[..] } else { "KChat" },
            theme::tr(st.zh, "Notification test", "通知测试"), body, st.session.user_id[..], 1, false, true,
            st.session.user_id[..], if st.session.nickname.len > 0 { st.session.nickname[..] } else { "KChat" });
        st.sound_preview_pending = true;
        return true;
    }
    if action == ACT_TOGGLE_THEME {
        st.dark = !st.dark;
        st.theme_mode = if st.dark { 1 } else { 2 };
        st.settings_sync_dirty = true;
        return true;
    }
    if action == ACT_THEME_AUTO { st.theme_mode = 0; st.settings_sync_dirty = true; return true; }
    if action == ACT_THEME_DARK { st.theme_mode = 1; st.dark = true; st.settings_sync_dirty = true; return true; }
    if action == ACT_THEME_LIGHT { st.theme_mode = 2; st.dark = false; st.settings_sync_dirty = true; return true; }
    if action >= ACT_FONT_SIZE_BASE && action < ACT_FONT_SIZE_BASE + 3 {
        st.font_size_level = (action - ACT_FONT_SIZE_BASE) as! i32;
        st.settings_sync_dirty = true;
        return true;
    }
    if action == ACT_TOGGLE_DENSITY { st.compact_density = !st.compact_density; st.settings_sync_dirty = true; return true; }
    if action == ACT_REVOKE_OTHER_SESSIONS {
        let _ = chat_state::revoke_user_session(st, "", true);
        return true;
    }
    if action >= ACT_REVOKE_SESSION_BASE && action < ACT_REVOKE_SESSION_BASE + st.sessions.len {
        let idx = action - ACT_REVOKE_SESSION_BASE;
        let sid = st.sessions[idx].session_id;
        let _ = chat_state::revoke_user_session(st, sid[..], false);
        return true;
    }
    if action == ACT_GRP_NICK_START && st.has_active_conv && st.active_ch_type == 2 {
        st.editing_group_nick = true;
        st.in_group_nick.clear();
        for gm in st.group_members {
            if gm.user_id[..] == st.session.user_id[..] && gm.display_name.len > 0 {
                chat_state::set64(st.in_group_nick, gm.display_name[..]);
                break;
            }
        }
        active_field = FLD_GROUP_NICK;
        return true;
    }
    if action == ACT_GRP_NICK_CANCEL {
        st.editing_group_nick = false;
        active_field = FLD_COMPOSER;
        return true;
    }
    if action == ACT_GRP_NICK_SAVE && st.has_active_conv && st.active_ch_type == 2 {
        let gn = st.in_group_nick;
        let _ = chat_state::save_group_nickname(st, gn[..]);
        active_field = FLD_COMPOSER;
        return true;
    }
    if action == ACT_MULTI_EXIT {
        chat_state::exit_multi_select(st);
        return true;
    }
    if action == ACT_MULTI_DEL && st.multi_select {
        chat_state::batch_delete_selected(st, wsc);
        return true;
    }
    if action == ACT_MULTI_MERGE_FWD && st.multi_select && st.selected_mids.len > 0 {
        st.merge_forward_mode = true;
        open_picker(st, chat_state::MODAL_FORWARD);
        chat_state::set256(st.fwd_preview, str(theme::tr(st.zh, "Merge forward ", "合并转发 "), st.selected_mids.len, theme::tr(st.zh, " messages", " 条消息")));
        active_field = FLD_PICKER;
        return true;
    }
    if action == ACT_MULTI_FWD_ONE && st.multi_select && st.selected_mids.len > 0 {
        st.merge_forward_mode = false;
        let first_mid = st.selected_mids[0].val;
        open_picker(st, chat_state::MODAL_FORWARD);
        chat_state::set128(st.fwd_id, first_mid[..]);
        chat_state::set256(st.fwd_preview, str(theme::tr(st.zh, "Forward ", "逐条转发 "), st.selected_mids.len, theme::tr(st.zh, " messages", " 条消息")));
        active_field = FLD_PICKER;
        return true;
    }
    if action >= ACT_MULTI_START_BASE && action < ACT_MULTI_START_BASE + st.messages.len {
        let idx = action - ACT_MULTI_START_BASE;
        let mid = st.messages[idx].msg_id;
        st.multi_select = true;
        st.selected_mids.clear();
        chat_state::toggle_select_msg(st, mid[..]);
        dismiss_context(st);
        return true;
    }
    if action >= ACT_MULTI_TOGGLE_BASE && action < ACT_MULTI_TOGGLE_BASE + st.messages.len {
        let idx = action - ACT_MULTI_TOGGLE_BASE;
        let mid = st.messages[idx].msg_id;
        chat_state::toggle_select_msg(st, mid[..]);
        return true;
    }
    if action >= ACT_OPEN_MERGED_BASE && action < ACT_OPEN_MERGED_BASE + st.messages.len {
        let idx = action - ACT_OPEN_MERGED_BASE;
        let m = st.messages[idx];
        var title: u8[>..] = [];
        let _ = json_codec::body_str(m.raw_content[..], "title", title);
        dismiss_context(st);
        st.faces_open = false;
        active_field = FLD_NONE;
        chat_state::open_merged_card(st, wsc, m.msg_id[..], title[..]);
        return true;
    }
    if action >= ACT_REACT_DETAIL_BASE && action < ACT_REACT_DETAIL_BASE + st.messages.len * 4 {
        let raw = action - ACT_REACT_DETAIL_BASE;
        let idx = raw / 4;
        let slot = raw % 4;
        if idx >= 0 && idx < st.messages.len {
            let key = if slot == 0 { "+1" } else if slot == 1 { "heart" } else if slot == 2 { "joy" } else { "tada" };
            dismiss_context(st);
            st.faces_open = false;
            active_field = FLD_NONE;
            st.react_detail_mid = st.messages[idx].msg_id;
            st.react_detail_emoji.clear();
            st.react_detail_emoji.append(key);
            st.modal = chat_state::MODAL_REACT_DETAIL;
            return true;
        }
    }
    if action == ACT_JUMP_MENTION && st.has_active_conv {
        for pos in st.messages.len {
            let i = st.messages.len - 1 - pos;
            let m = st.messages[i];
            if chat_state::in_current_chat(st, m) && !m.is_send && !m.is_recalled && chat_state::mentions_user(m.raw_content[..], st.session.user_id[..]) {
                chat_state::locate(st, wsc, m.msg_id[..]);
                break;
            }
        }
        return true;
    }
    if (action == ACT_PHOTO_PREV || action == ACT_PHOTO_NEXT) && st.modal == chat_state::MODAL_ATTACHMENT && st.attachment_mid.len > 0 && st.attachment_image {
        var imgs: i64[>..] = [];
        var cur:  i64      = -1;
        for i in st.messages.len {
            let m = st.messages[i];
            if chat_state::in_current_chat(st, m) && !m.is_recalled && m.msg_type[..] == message::MSG_IMG && starts_with(m.file_url[..], "attachment:") {
                if m.msg_id[..] == st.attachment_mid[..] { cur = imgs.len; }
                imgs.push(i);
            }
        }
        if cur >= 0 && imgs.len > 1 {
            let next_pos = if action == ACT_PHOTO_NEXT { (cur + 1) % imgs.len } else { (cur + imgs.len - 1) % imgs.len };
            chat_state::reset_photo_view(st);
            if st.async_net_enabled { let _ = chat_state::begin_retrieve_attachment(st, imgs[next_pos]); }
            else { let _ = chat_state::retrieve_attachment(st, imgs[next_pos]); }
        }
        return true;
    }
    if action == ACT_TOGGLE_LANG {
        let nxt = if st.lang == message::LANG_ZH { message::LANG_EN }
            else if st.lang == message::LANG_EN { message::LANG_FA }
            else { message::LANG_ZH };
        chat_state::set_language(st, nxt, true);
        return true;
    }
    if action == ACT_LANG_ZH { chat_state::set_language(st, message::LANG_ZH, true); st.show_lang_menu = false; return true; }
    if action == ACT_LANG_EN { chat_state::set_language(st, message::LANG_EN, true); st.show_lang_menu = false; return true; }
    if action == ACT_LANG_FA { chat_state::set_language(st, message::LANG_FA, true); st.show_lang_menu = false; return true; }
    if action == ACT_LANG_AUTO {
        st.lang_manual = false;
        st.show_lang_menu = false;
        chat_state::notify_toast(st, theme::tr(st.zh, "Language set to follow system", "已设为跟随系统语言"));
        return true;
    }
    if action == ACT_RTL_AUTO { chat_state::set_rtl_mode(st, message::RTL_AUTO); return true; }
    if action == ACT_RTL_LTR { chat_state::set_rtl_mode(st, message::RTL_LTR); return true; }
    if action == ACT_RTL_RTL { chat_state::set_rtl_mode(st, message::RTL_RTL); return true; }
    if action == ACT_VOICE_TOGGLE {
        if voice::is_active_phase(st.voice_phase) {
            st.voice_action_req = 3; // stop & transcribe
        } else {
            st.voice_action_req = 1; // start click-toggle recording
            active_field = FLD_COMPOSER;
        }
        return true;
    }
    if action == ACT_VOICE_CANCEL {
        st.voice_action_req = 4;
        chat_state::cancel_voice_state(st);
        return true;
    }
    if action == ACT_DRAFT_TR_TOGGLE {
        if st.draft_tr_open {
            chat_state::clear_draft_translation(st);
            return true;
        }
        active_field = FLD_COMPOSER;
        return chat_state::open_draft_translation(st, 0);
    }
    if action == ACT_DRAFT_TR_EN { active_field = FLD_COMPOSER; return chat_state::open_draft_translation(st, translator::TARGET_EN); }
    if action == ACT_DRAFT_TR_ZH { active_field = FLD_COMPOSER; return chat_state::open_draft_translation(st, translator::TARGET_ZH); }
    if action == ACT_DRAFT_TR_FA { active_field = FLD_COMPOSER; return chat_state::open_draft_translation(st, translator::TARGET_FA); }
    if action == ACT_DRAFT_TR_BI {
        st.draft_tr_bilingual = !st.draft_tr_bilingual;
        return true;
    }
    if action == ACT_DRAFT_TR_REPLACE {
        active_field = FLD_COMPOSER;
        return chat_state::replace_draft_with_translation(st);
    }
    if action == ACT_DRAFT_TR_SEND {
        if chat_state::draft_attachment_busy(st) { return true; }
        let ok = chat_state::send_draft_translation(st, wsc);
        if ok {
            st.finding = false;
            chat_state::reset_location(st);
            chat_state::invalidate_search(st);
            st.jump_pending = true;
            active_field = FLD_COMPOSER;
        }
        return ok;
    }
    if action == ACT_DRAFT_TR_CLOSE {
        chat_state::clear_draft_translation(st);
        active_field = FLD_COMPOSER;
        return true;
    }
    if action == ACT_VOICE_AUTO_TR {
        st.voice_auto_translate = !st.voice_auto_translate;
        return true;
    }
    if action >= ACT_VOICE_DL_BASE && action < ACT_VOICE_DL_BASE + voice::MODEL_COUNT {
        if st.voice_dl_idx < 0 {
            st.voice_dl_req_idx = (action - ACT_VOICE_DL_BASE) as! i32;
            return true;
        }
        return false;
    }
    if action == ACT_VOICE_DL_CANCEL {
        if st.voice_dl_idx >= 0 {
            st.voice_dl_cancel_req = true;
            return true;
        }
        return false;
    }
    if action >= ACT_VOICE_USE_BASE && action < ACT_VOICE_USE_BASE + voice::MODEL_COUNT {
        let mi = (action - ACT_VOICE_USE_BASE) as! i32;
        if st.voice_model_installed[mi] {
            chat_state::set_voice_model(st, mi);
            return true;
        }
        return false;
    }
    if action >= ACT_VOICE_RM_BASE && action < ACT_VOICE_RM_BASE + voice::MODEL_COUNT {
        let mi = (action - ACT_VOICE_RM_BASE) as! i32;
        if st.voice_model_installed[mi] {
            st.voice_rm_req_idx = mi;
            return true;
        }
        return false;
    }
    if action == ACT_VOICE_ENG_AUTO { chat_state::set_voice_engine(st, voice::ENGINE_AUTO); return true; }
    if action == ACT_VOICE_ENG_SYS { chat_state::set_voice_engine(st, voice::ENGINE_SYSTEM); return true; }
    if action == ACT_VOICE_ENG_ZHIPU { chat_state::set_voice_engine(st, voice::ENGINE_ZHIPU); return true; }
    if action == ACT_VOICE_DEV_CYCLE {
        st.voice_action_req = 5; // refresh & cycle recording device
        if st.voice_devices.len == 0 {
            chat_state::set_voice_device(st, "");
        } else if st.voice_device.len == 0 {
            chat_state::set_voice_device(st, st.voice_devices[0].val[..]);
        } else {
            var cur_idx: i64 = -1;
            for i in st.voice_devices.len {
                if st.voice_devices[i].val[..] == st.voice_device[..] { cur_idx = i; break; }
            }
            if cur_idx < 0 || cur_idx + 1 >= st.voice_devices.len {
                chat_state::set_voice_device(st, "");
            } else {
                chat_state::set_voice_device(st, st.voice_devices[cur_idx + 1].val[..]);
            }
        }
        return true;
    }
    if action == ACT_SAVE_ZHIPU_KEY {
        let cleaned = trim(st.in_zhipu_key[..]);
        chat_state::set128(st.zhipu_api_key, cleaned);
        chat_state::set128(st.in_zhipu_key, cleaned);
        active_field = FLD_NONE;
        chat_state::notify_toast(st, if cleaned.len > 0 {
            theme::tr(st.zh, "Zhipu translation API Key saved", "已保存智谱翻译 API Key")
        } else {
            theme::tr(st.zh, "Cleared API Key · using built-in free translation", "已清除 API Key，将使用默认免费翻译")
        });
        return true;
    }
    if action >= ACT_MSG_TRANSLATE_BASE && action < ACT_MSG_TRANSLATE_BASE + st.messages.len {
        let idx = action - ACT_MSG_TRANSLATE_BASE;
        dismiss_context(st);
        return chat_state::trigger_translate_msg(st, idx);
    }
    if action == ACT_TOGGLE_MOTION { st.reduced_motion = !st.reduced_motion; return true; }
    if action == ACT_OPEN_FAVORITES && st.session.active {
        dismiss_context(st);
        st.faces_open = false;
        st.mention_start = -1;
        st.in_fav_search.clear();
        if !st.demo && wsc.connected {
            var q: u8[>..] = [];
            protocol::enc_qry_favorites(50, q);
            let _ = ws_client::query(wsc, "qry_favs", "qry_favorite_msgs", "", q[..]);
        }
        st.modal = chat_state::MODAL_FAVORITES;
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_TOGGLE_ANNOUNCE { st.announce_collapsed = !st.announce_collapsed; return true; }
    if action == ACT_CLEAR_CACHE {
        if !st.confirm_clear_cache {
            st.confirm_clear_cache = true;
            return true;
        }
        st.confirm_clear_cache = false;
        st.drafts.clear();
        st.recent_faces.clear();
        st.drafts_dirty = true;
        chat_state::notify_toast(st, theme::tr(st.zh, "Local drafts & cache cleared", "已清理本地草稿与缓存"));
        return true;
    }
    if action == ACT_CHECK_GATEWAY {
        if st.demo {
            chat_state::notify_toast(st, theme::tr(st.zh, "Demo workspace active", "本地演示模式正常"));
            return true;
        }
        st.health_check_pending = true;
        chat_state::notify_toast(st, theme::tr(st.zh, "Checking gateway…", "正在检测网关连通性…"));
        return true;
    }
    if action == ACT_CHECK_UPDATE {
        if st.update_state == chat_state::UPD_CHECKING || st.update_state == chat_state::UPD_DOWNLOADING { return true; }
        st.update_state = chat_state::UPD_CHECKING;
        st.update_check_pending = true;
        st.update_banner_dismissed = false;
        chat_state::set256(st.update_status_msg, theme::tr(st.zh, "Checking for updates…", "正在检查新版本…"));
        return true;
    }
    if action == ACT_INSTALL_UPDATE {
        if (st.update_state != chat_state::UPD_AVAILABLE && st.update_state != chat_state::UPD_ERROR) || st.update_release.asset_name.len == 0 { return true; }
        st.update_state = chat_state::UPD_DOWNLOADING;
        st.update_progress_pct = 5;
        st.update_downloaded_bytes = 0;
        st.update_total_bytes = st.update_release.asset_size;
        st.update_speed_bps = 0;
        st.update_popover_open = true;
        st.update_apply_pending = true;
        chat_state::set256(st.update_status_msg, theme::tr(st.zh, "Fetching SHA256SUMS manifest…", "正在获取 SHA256SUMS 校验清单…"));
        return true;
    }
    if action == ACT_RESTART_UPDATED {
        if st.update_state == chat_state::UPD_READY_RESTART {
            st.update_restart_pending = true;
        }
        return true;
    }
    if action == ACT_DISMISS_UPDATE {
        st.update_popover_open = false;
        if !st.session.active { st.update_banner_dismissed = true; }
        return true;
    }
    if action == ACT_TOGGLE_UPDATE_POPOVER {
        st.quick_open = false;
        st.faces_open = false;
        st.update_popover_open = !st.update_popover_open;
        return true;
    }
    if action == ACT_INTRO_ENTER {
        st.intro_seen = true;
        if st.intro_active && !st.intro_leaving {
            if st.reduced_motion {
                st.intro_active = false;
                st.intro_leaving = false;
            } else {
                st.intro_leaving = true;
                let now_i = if st.intro_now_ms > 0 { st.intro_now_ms } else { ws_client::now_ms() };
                st.intro_leave_ms = now_i;
            }
        }
        return true;
    }
    if action == ACT_INTRO_REPLAY {
        let now_i = ws_client::now_ms();
        st.intro_active = true;
        st.intro_leaving = false;
        st.intro_started_ms = now_i;
        st.intro_now_ms = now_i;
        st.intro_leave_ms = 0;
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_SUBMIT_FEEDBACK && st.session.active {
        let fb = trim(st.in_feedback[..]);
        if fb.len == 0 {
            chat_state::notify_toast(st, theme::tr(st.zh, "Enter feedback first", "请先输入反馈内容"));
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if st.demo || api_client::submit_feedback(c, fb, err) {
            st.in_feedback.clear();
            active_field = FLD_NONE;
            chat_state::notify_toast(st, theme::tr(st.zh, "Feedback submitted", "反馈已提交，感谢支持"));
        } else { chat_state::notify_toast(st, err[..]); }
        return true;
    }
    if action == ACT_PHOTO_ZOOM_IN {
        st.photo_zoom = chat_state::clamp_photo_zoom(st.photo_zoom + 25);
        return true;
    }
    if action == ACT_PHOTO_ZOOM_OUT {
        st.photo_zoom = chat_state::clamp_photo_zoom(st.photo_zoom - 25);
        if st.photo_zoom <= 100 {
            st.photo_pan_x = 0.0;
            st.photo_pan_y = 0.0;
        }
        return true;
    }
    if action == ACT_PHOTO_ZOOM_RESET {
        if st.photo_zoom != 100 || st.photo_pan_x != 0.0 || st.photo_pan_y != 0.0 {
            st.photo_zoom = 100;
            st.photo_pan_x = 0.0;
            st.photo_pan_y = 0.0;
        } else {
            st.photo_zoom = 200;
        }
        return true;
    }
    if action == ACT_PHOTO_ROTATE {
        st.photo_rot = (st.photo_rot + 1) % 4;
        st.photo_pan_x = 0.0;
        st.photo_pan_y = 0.0;
        return true;
    }
    if action == ACT_BLOCK_PEER && st.nav == chat_state::NAV_CONTACTS && st.directory_id.len > 0 {
        let uid = st.directory_id;
        let blocked = chat_state::is_blocked_user(st, uid[..]);
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        let ok = if st.demo { true } else if blocked { api_client::unblock_user(c, uid[..], err) } else { api_client::block_user(c, uid[..], err) };
        if ok {
            if st.demo {
                if blocked {
                    var keep: i64 = 0;
                    for j in st.blocked_users.len {
                        if st.blocked_users[j].user_id[..] == uid[..] { continue; }
                        if keep != j { st.blocked_users[keep] = st.blocked_users[j]; }
                        keep += 1;
                    }
                    st.blocked_users.resize(keep, api_client::UserItem { .. });
                } else {
                    let fi = chat_state::friend_index(st, uid[..]);
                    if fi >= 0 { st.blocked_users.push(st.friends[fi]); }
                }
            } else {
                chat_state::refresh_blocked_users(st);
            }
            chat_state::notify_toast(st, if blocked { theme::tr(st.zh, "User unblocked", "已移出黑名单") } else { theme::tr(st.zh, "User blocked", "已加入黑名单") });
        } else { chat_state::notify_toast(st, err[..]); }
        return true;
    }
    if action >= ACT_UNBLOCK_BASE && action < ACT_UNBLOCK_BASE + st.blocked_users.len {
        let idx = action - ACT_UNBLOCK_BASE;
        let uid = st.blocked_users[idx].user_id;
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if st.demo || api_client::unblock_user(c, uid[..], err) {
            for j in idx + 1..st.blocked_users.len { st.blocked_users[j - 1] = st.blocked_users[j]; }
            st.blocked_users.resize(st.blocked_users.len - 1, api_client::UserItem { .. });
            chat_state::notify_toast(st, theme::tr(st.zh, "Removed from blocklist", "已解除拉黑"));
        } else { chat_state::notify_toast(st, err[..]); }
        return true;
    }
    if action >= ACT_CANCEL_REQ_BASE && action < ACT_CANCEL_REQ_BASE + st.requests.len {
        let idx = action - ACT_CANCEL_REQ_BASE;
        if !st.requests[idx].outgoing { return false; }
        let uid = st.requests[idx].user_id;
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if st.demo || api_client::cancel_friend_apply(c, uid[..], err) {
            for j in idx + 1..st.requests.len { st.requests[j - 1] = st.requests[j]; }
            st.requests.resize(st.requests.len - 1, api_client::UserItem { .. });
            chat_state::notify_toast(st, theme::tr(st.zh, "Request canceled", "已撤回好友申请"));
        } else { chat_state::notify_toast(st, err[..]); }
        return true;
    }
    if action >= ACT_READ_DETAIL_BASE && action < ACT_READ_DETAIL_BASE + st.messages.len {
        let idx = action - ACT_READ_DETAIL_BASE;
        let mid = st.messages[idx].msg_id;
        dismiss_context(st);
        st.faces_open = false;
        st.mention_start = -1;
        active_field = FLD_NONE;
        return chat_state::request_read_detail(st, wsc, mid[..]);
    }
    if action >= ACT_RETRY_MSG_BASE && action < ACT_RETRY_MSG_BASE + st.messages.len {
        let idx = action - ACT_RETRY_MSG_BASE;
        return chat_state::retry_message(st, wsc, idx);
    }
    if action >= ACT_REACT_ALT_BASE && action < ACT_REACT_ALT_BASE + st.messages.len * 4 {
        let raw = action - ACT_REACT_ALT_BASE;
        let idx = raw / 4;
        let slot = raw % 4;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            let key = if slot == 0 { "+1" } else if slot == 1 { "heart" } else if slot == 2 { "joy" } else { "tada" };
            chat_state::toggle_reaction(st, wsc, mid[..], key);
            motion::kick_reaction(mid[..], key);
            return true;
        }
    }
    if action >= ACT_REACT_MORE_BASE && action < ACT_REACT_MORE_BASE + st.messages.len {
        let idx = action - ACT_REACT_MORE_BASE;
        if idx >= 0 && idx < st.messages.len && st.messages[idx].msg_id.len > 0 {
            let mid = st.messages[idx].msg_id;
            dismiss_context(st);
            st.inspector_open = false;
            st.react_picker_mid = mid;
            st.faces_open = true;
            st.face_tab = 0;
            st.face_query.clear();
            active_field = FLD_FACE_SEARCH;
            return true;
        }
    }
    if action >= ACT_REACT_PILL_BASE && action < ACT_REACT_PILL_BASE + st.messages.len * 16 {
        let raw = action - ACT_REACT_PILL_BASE;
        let idx = raw / 16;
        let slot = raw % 16;
        if idx >= 0 && idx < st.messages.len && st.messages[idx].msg_id.len > 0 {
            let mid = st.messages[idx].msg_id;
            var rkeys: u8[..32][>..] = [];
            var rcnts: i64[>..]      = [];
            var rmine: bool[>..]     = [];
            collect_msg_reactions(st, mid[..], rkeys, rcnts, rmine);
            if slot >= 0 && slot < rkeys.len {
                let key = rkeys[slot];
                chat_state::toggle_reaction(st, wsc, mid[..], key[..]);
                motion::kick_reaction(mid[..], key[..]);
                return true;
            }
        }
    }
    if action >= ACT_FAV_DEL_BASE && action < ACT_FAV_DEL_BASE + st.favorites.len {
        let idx = action - ACT_FAV_DEL_BASE;
        let mid = st.favorites[idx].msg.msg_id;
        chat_state::favorite_message(st, wsc, mid[..]);
        return true;
    }
    if action >= ACT_FAV_JUMP_BASE && action < ACT_FAV_JUMP_BASE + st.favorites.len {
        let idx = action - ACT_FAV_JUMP_BASE;
        let fav = st.favorites[idx].msg;
        st.modal = chat_state::MODAL_NONE;
        if fav.target_id.len > 0 {
            chat_state::open_or_create_conversation(st, wsc, fav.target_id[..], fav.channel_type, fav.target_name[..]);
            chat_state::locate(st, wsc, fav.msg_id[..]);
        }
        return true;
    }
    if action >= ACT_FAV_COPY_BASE && action < ACT_FAV_COPY_BASE + st.favorites.len {
        let idx = action - ACT_FAV_COPY_BASE;
        let fav = st.favorites[idx].msg;
        var pv: u8[>..] = [];
        message::parse_message_preview(fav.msg_type[..], fav.msg_content[..], pv, st.zh);
        chat_state::set512(st.pending_copy_text, pv[..]);
        chat_state::notify_toast(st, theme::tr(st.zh, "Copied", "已复制"));
        return true;
    }
    if action >= ACT_FAV_FWD_BASE && action < ACT_FAV_FWD_BASE + st.favorites.len {
        let idx = action - ACT_FAV_FWD_BASE;
        let fav = st.favorites[idx].msg;
        var pv: u8[>..] = [];
        message::parse_message_preview(fav.msg_type[..], fav.msg_content[..], pv, st.zh);
        st.merge_forward_mode = false;
        open_picker(st, chat_state::MODAL_FORWARD);
        st.fwd_id = fav.msg_id;
        chat_state::set256(st.fwd_preview, pv[..]);
        active_field = FLD_PICKER;
        return true;
    }
    if action == ACT_LOGOUT_CANCEL {
        st.confirm_logout = false;
        return true;
    }
    if action == ACT_LOGOUT_KEEP {
        return true;
    }
    if action == ACT_LOGOUT {
        if !st.confirm_logout {
            st.confirm_logout = true;
            return true;
        }
        st.confirm_logout = false;
        chat_state::logout(st, wsc);
        st.show_server_cfg = false;
        active_field = FLD_NONE;
        return true;
    }
    if action == ACT_REFRESH {
        if st.demo { return true; }
        // The banner is driven by the application-level handshake state.  A
        // CONNECT ACK can be observed one frame before its event is applied,
        // so checking only the transport flag would turn a visible reconnect
        // action into a plain data refresh.
        if !st.ws_connected || !wsc.connected {
            let _ = chat_state::request_reconnect(st, wsc);
            return true;
        }
        chat_state::refresh_http_data(st);
        chat_state::refresh_ws_bootstrap(st, wsc);
        if st.has_active_conv && st.nav == chat_state::NAV_CHATS {
            let target = st.active_target;
            chat_state::load_conversation_details(st, wsc, target[..], st.active_ch_type);
        }
        return true;
    }
    if action == ACT_TOGGLE_INSPECTOR {
        st.inspector_open = !st.inspector_open;
        if st.inspector_open && st.in_announcement[..] == st.group_announce[..] { chat_state::refresh_notice(st); }
        if !st.inspector_open {
            st.editing_group_name = false;
            st.editing_group_nick = false;
            st.in_announcement = st.group_announce;
            if active_field == FLD_ANNOUNCE || active_field == FLD_GROUP_RENAME || active_field == FLD_GROUP_NICK { active_field = FLD_COMPOSER; }
        }
        return true;
    }
    if action == ACT_CLEAR_TOAST { st.toast_text.clear(); return true; }
    if action == ACT_CANCEL_REPLY {
        if st.has_editing {
            st.has_editing = false;
            st.editing_msg_id.clear();
            chat_state::trim_mentions(st, 0);
            chat_state::reset_cursor(st);
            st.in_composer.clear();
            st.drafts_dirty = true;
        }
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
    if action == ACT_INBOX {
        st.toast_text.clear();
        st.nav = chat_state::NAV_CONTACTS;
        st.contacts_tab = chat_state::TAB_REQUESTS;
        st.directory_query.clear();
        st.directory_id.clear();
        st.edit_note = false;
        active_field = FLD_NONE;
        return true;
    }
    if action >= ACT_ACCEPT_BASE && action < ACT_ACCEPT_BASE + st.requests.len {
        active_field = FLD_NONE;
        return chat_state::decide_request(st, action - ACT_ACCEPT_BASE, true);
    }
    if action >= ACT_DECLINE_BASE && action < ACT_DECLINE_BASE + st.requests.len {
        return chat_state::decide_request(st, action - ACT_DECLINE_BASE, false);
    }
    if action == ACT_NOTE_EDIT || action == ACT_NOTE_CANCEL || action == ACT_NOTE_SAVE {
        let i = chat_state::friend_index(st, st.directory_id[..]);
        if i < 0 || st.contacts_tab != chat_state::TAB_FRIENDS { return false; }
        if action == ACT_NOTE_EDIT {
            st.edit_note = true;
            st.contact_note = st.friends[i].display_name;
            active_field = FLD_NOTE;
            return true;
        }
        if action == ACT_NOTE_SAVE && st.edit_note {
            let uid = st.friends[i].user_id;
            if !chat_state::save_friend_remark(st, uid[..], st.contact_note[..]) {
                return true;
            }
        }
        st.edit_note = false;
        st.contact_note.clear();
        active_field = FLD_NONE;
        return true;
    }
    if action >= ACT_CTAB_BASE && action < ACT_CTAB_BASE + 4 {
        st.edit_note = false;
        let was_search = st.contacts_tab == chat_state::TAB_SEARCH;
        let next = (action - ACT_CTAB_BASE) as! i32;
        st.contacts_tab = if next == st.contacts_tab && next < 2 { chat_state::TAB_COLLAPSED } else { next };
        if was_search && st.contacts_tab != chat_state::TAB_SEARCH {
            st.in_user_search.clear();
            st.search_results.clear();
            st.searched_users = false;
            st.in_friend_greeting.clear();
        }
        st.directory_id.clear();
        st.directory_query.clear();
        active_field = if st.contacts_tab == chat_state::TAB_SEARCH { FLD_USER_SEARCH } else { FLD_NONE };
        return true;
    }
    if action == ACT_CLEAR_DIRECTORY {
        st.directory_query.clear();
        active_field = FLD_DIRECTORY;
        return true;
    }
    if action == ACT_CLEAR_USER_SEARCH {
        st.searched_users = false;
        st.in_user_search.clear();
        st.search_results.clear();
        active_field = FLD_USER_SEARCH;
        return true;
    }
    if action >= ACT_OTHER_DIRECTORY && action < ACT_OTHER_DIRECTORY + 100000000 && st.nav == chat_state::NAV_CONTACTS {
        let i = action - ACT_OTHER_DIRECTORY;
        let groups = st.contacts_tab == chat_state::TAB_FRIENDS;
        if st.directory_query.len == 0 || i >= (if groups { st.groups.len } else { st.friends.len }) ||
           !directory_match(st, groups, i, st.directory_query[..]) { return false; }
        st.contacts_tab = if groups { chat_state::TAB_GROUPS } else { chat_state::TAB_FRIENDS };
        st.directory_id = if groups { st.groups[i].group_id } else { st.friends[i].user_id };
        st.edit_note = false;
        active_field = FLD_NONE;
        return true;
    }
    if action >= ACT_DIRECTORY_BASE && action < ACT_DIRECTORY_BASE + 100000000 && st.nav == chat_state::NAV_CONTACTS {
        st.edit_note = false;
        let i = action - ACT_DIRECTORY_BASE;
        if st.contacts_tab == chat_state::TAB_FRIENDS && i < st.friends.len {
            chat_state::set128(st.directory_id, st.friends[i].user_id[..]);
        } else if st.contacts_tab == chat_state::TAB_GROUPS && i < st.groups.len {
            chat_state::set128(st.directory_id, st.groups[i].group_id[..]);
        } else { return false; }
        active_field = FLD_NONE;
        return true;
    }
    if action >= ACT_ACCENT_BASE && action < ACT_ACCENT_BASE + 6 {
        st.accent = (action - ACT_ACCENT_BASE) as! i32;
        st.settings_sync_dirty = true;
        return true;
    }

    // Chat actions
    if action == ACT_HISTORY {
        return chat_state::request_history(st, wsc, true);
    }
    if action >= ACT_RESTORE_BASE && action < ACT_RESTORE_BASE + st.messages.len {
        let m = st.messages[action - ACT_RESTORE_BASE];
        if !m.rejected || m.conv_target[..] != st.active_target[..] || m.channel_type != st.active_ch_type { return false; }
        if st.in_composer.len > 0 || st.has_reply || chat_state::draft_attachment_count(st) > 0 {
            chat_state::notify_toast(st, theme::tr(st.zh, "Finish your current draft first", "请先处理当前草稿"));
            return true;
        }
        chat_state::reset_cursor(st);
        st.in_composer = m.text;
        active_field = FLD_COMPOSER;
        return true;
    }
    if st.session.active && !st.demo && !wsc.connected &&
       ((action >= ACT_CONV_TOP && action <= ACT_CONV_DEL) ||
        (action >= ACT_MSG_REACT_BASE && action < ACT_FRIEND_CHAT_BASE)) {
           chat_state::notify_toast(st, theme::tr(st.zh, "Offline. Press F5 to reconnect.", "连接已断开，按 F5 重连"));
           return true;
       }
    if action >= ACT_REMOVE_DRAFT_FILE && action < ACT_REMOVE_DRAFT_FILE + st.draft_attachments.len {
        if st.modal != chat_state::MODAL_NONE || st.nav != chat_state::NAV_CHATS { return false; }
        if !chat_state::remove_draft_attachment(st, action - ACT_REMOVE_DRAFT_FILE) { return false; }
        active_field = FLD_COMPOSER;
        return true;
    }
    if action == ACT_SEND_MSG {
        if st.nav != chat_state::NAV_CHATS || st.modal != chat_state::MODAL_NONE { return false; }
        active_field = FLD_COMPOSER;
        if chat_state::draft_attachment_busy(st) { return true; }
        if chat_state::send_composer(st, wsc) {
            chat_state::reset_location(st);
            st.finding = false;
            chat_state::invalidate_search(st);
            st.jump_pending = true;
        }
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
        chat_state::request_clear(st, wsc);
        return true;
    }
    if action == ACT_TOGGLE_GRP_MUTE && st.has_active_conv && chat_state::can_announce(st) {
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if st.demo || api_client::set_group_mute(c, st.active_target[..], !st.group_silent, err) {
            st.group_silent = !st.group_silent;
        } else { chat_state::notify_toast(st, err[..]); }
        return true;
    }
    if st.modal == chat_state::MODAL_MEMBERS && st.group_role == 2 && action >= ACT_ADMIN_BASE && action < ACT_ADMIN_BASE + st.group_members.len {
        let i = action - ACT_ADMIN_BASE;
        let u = st.group_members[i];
        if u.role == 2 || u.user_id[..] == st.session.user_id[..] { return false; }
        if st.confirm_admin[..] != u.user_id[..] { st.confirm_admin = u.user_id; return true; }
        st.confirm_admin.clear();
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if st.demo || api_client::set_group_admin(c, st.active_target[..], u.user_id[..], u.role == 0, err) {
            st.group_members[i].role = if u.role == 0 { 1 } else { 0 };
            st.err_modal.clear();
        } else { chat_state::set128(st.err_modal, err[..]); }
        return true;
    }
    if st.modal == chat_state::MODAL_MEMBERS && st.group_role >= 1 && action >= ACT_KICK_MEMBER_BASE && action < ACT_KICK_MEMBER_BASE + st.group_members.len {
        let i = action - ACT_KICK_MEMBER_BASE;
        let u = st.group_members[i];
        if u.user_id[..] == st.session.user_id[..] || u.role >= st.group_role { return false; }
        if st.confirm_kick[..] != u.user_id[..] { st.confirm_kick = u.user_id; return true; }
        st.confirm_kick.clear();
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if st.demo || api_client::kick_group_member(c, st.active_target[..], u.user_id[..], err) {
            for j in i + 1..st.group_members.len { st.group_members[j - 1] = st.group_members[j]; }
            st.group_members.resize(st.group_members.len - 1, api_client::UserItem { .. });
            chat_state::sync_group_faces(st);
            st.err_modal.clear();
            chat_state::notify_toast(st, theme::tr(st.zh, "Member removed", "已移出群聊"));
        } else { chat_state::set128(st.err_modal, err[..]); }
        return true;
    }
    if st.modal == chat_state::MODAL_MEMBERS && st.group_role >= 1 && action >= ACT_MEMBER_MUTE_BASE && action < ACT_MEMBER_MUTE_BASE + st.group_members.len {
        let i = action - ACT_MEMBER_MUTE_BASE;
        let u = st.group_members[i];
        if u.user_id[..] == st.session.user_id[..] || u.role >= st.group_role || u.role >= 2 { return false; }
        let _ = chat_state::set_member_mute(st, u.user_id[..], !u.is_mute, if !u.is_mute { 600 } else { 0 });
        return true;
    }
    if st.modal == chat_state::MODAL_MEMBERS && st.group_role == 2 && action >= ACT_OWNER_BASE && action < ACT_OWNER_BASE + st.group_members.len {
        let i = action - ACT_OWNER_BASE;
        let u = st.group_members[i];
        if u.user_id[..] == st.session.user_id[..] || u.role == 2 { return false; }
        if st.confirm_owner[..] != u.user_id[..] { st.confirm_owner = u.user_id; return true; }
        st.confirm_owner.clear();
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if st.demo || api_client::transfer_group_owner(c, st.active_target[..], u.user_id[..], err) {
            st.group_role = 0;
            for j in st.group_members.len {
                if st.group_members[j].user_id[..] == st.session.user_id[..] { st.group_members[j].role = 0; }
                else if st.group_members[j].user_id[..] == u.user_id[..] { st.group_members[j].role = 2; }
            }
            let gi = chat_state::group_index(st, st.active_target[..]);
            if gi >= 0 { st.groups[gi].my_role = 0; }
            st.err_modal.clear();
            chat_state::notify_toast(st, theme::tr(st.zh, "Ownership transferred", "已转让群主身份"));
        } else { chat_state::set128(st.err_modal, err[..]); }
        return true;
    }
    if (action == ACT_CONV_DEL || action == ACT_LEAVE_GROUP || action == ACT_DISSOLVE_GROUP) && st.has_active_conv {
        if action == ACT_DISSOLVE_GROUP {
            if st.active_ch_type != 2 || st.group_role < 2 { return false; }
            if !st.confirm_dissolve { st.confirm_dissolve = true; return true; }
            st.confirm_dissolve = false;
            let c = chat_state::make_api(st);
            var err: u8[>..] = [];
            if !st.demo && !api_client::dissolve_group(c, st.active_target[..], err) {
                chat_state::notify_toast(st, err[..]);
                return true;
            }
            let gid = st.active_target;
            chat_state::cleanup_group_local_state(st, gid[..]);
            chat_state::notify_toast(st, theme::tr(st.zh, "Group dissolved", "群聊已解散"));
        } else if action == ACT_LEAVE_GROUP {
            if st.active_ch_type != 2 || st.group_role == 2 || st.group_role < 0 { return false; }
            if !st.confirm_leave { st.confirm_leave = true; return true; }
            st.confirm_leave = false;
            if !chat_state::leave_group(st) { return true; }
            chat_state::notify_toast(st, theme::tr(st.zh, "Left group", "已退出群聊"));
        } else {
            var q: u8[>..] = [];
            protocol::enc_conver_action(st.active_target[..], st.active_ch_type, false, false, q);
            let _ = ws_client::query(wsc, "del_conv", "del_convers", "", q[..]);
        }
        var keep: i64 = 0;
        for i in st.conversations.len {
            if st.conversations[i].target_id[..] != st.active_target[..] || st.conversations[i].channel_type != st.active_ch_type {
                if keep != i { st.conversations[keep] = st.conversations[i]; }
                keep += 1;
            }
        }
        st.conversations.resize(keep, chat_state::ConversationItem { .. });
        st.has_active_conv = false;
        st.finding = false;
        chat_state::reset_location(st);
        chat_state::invalidate_search(st);
        st.has_editing = false;
        st.editing_msg_id.clear();
        active_field = FLD_NONE;
        chat_state::trim_mentions(st, 0);
        chat_state::reset_cursor(st);
        chat_state::clear_draft_for(st, st.active_target[..], st.active_ch_type);
        st.in_composer.clear();
        st.drafts_dirty = true;
        st.has_reply = false;
        st.history_busy = false;
        st.view_epoch += 1;
        st.inspector_open = false;
        return true;
    }

    // Modals & management
    if action == ACT_MODAL_CLOSE { close_picker(st, active_field); return true; }
    if (action == ACT_ATTACH || action == ACT_PORTRAIT || action == ACT_GRP_AVATAR) && st.demo {
        chat_state::notify_toast(st, if action == ACT_PORTRAIT || action == ACT_GRP_AVATAR { theme::tr(st.zh, "Sign in to change photo", "登录后可更换头像") } else { theme::tr(st.zh, "Sign in to send files", "登录后可发送文件") });
        return true;
    }
    if ((action == ACT_ATTACH && st.has_active_conv) || action == ACT_PORTRAIT || (action == ACT_GRP_AVATAR && st.has_active_conv && st.active_ch_type == 2 && st.group_role >= 1)) && st.modal == chat_state::MODAL_NONE {
        st.choosing_avatar = action == ACT_PORTRAIT || action == ACT_GRP_AVATAR;
        st.choosing_group_avatar = action == ACT_GRP_AVATAR;
        open_picker(st, chat_state::MODAL_ATTACHMENT);
        let last = str(st.file_folder[..]);
        if !chat_state::browse_files(st, last) { let _ = chat_state::browse_files(st, ""); }
        active_field = FLD_PICKER;
        return true;
    }
    if action >= ACT_VIEW_FILE && action < ACT_VIEW_FILE + st.messages.len && st.modal == chat_state::MODAL_NONE {
        chat_state::reset_photo_view(st);
        let ok_att = if st.async_net_enabled {
            chat_state::begin_retrieve_attachment(st, action - ACT_VIEW_FILE)
        } else {
            chat_state::retrieve_attachment(st, action - ACT_VIEW_FILE)
        };
        if ok_att {
            if !st.async_net_enabled && open_downloaded_media(st, active_field) {
                // Synchronous failures start from MODAL_NONE, so retain the
                // explicit media error in the attachment panel instead of
                // leaving the user with only a transient toast.
                if st.err_modal.len > 0 {
                    let media_err = st.err_modal;
                    open_picker(st, chat_state::MODAL_ATTACHMENT);
                    st.err_modal = media_err;
                    active_field = FLD_NONE;
                }
                return true;
            }
            open_picker(st, chat_state::MODAL_ATTACHMENT);
            active_field = FLD_NONE;
        } else { chat_state::notify_toast(st, theme::tr(st.zh, "Attachment unavailable", "附件已失效或无法下载")); }
        return true;
    }
    if st.modal == chat_state::MODAL_ATTACHMENT {
        if action == ACT_FILE_BACK && !st.attachment_pasted {
            if st.attachment_name.len > 0 {
                chat_state::clear_attachment(st);
                st.err_modal.clear();
            } else {
                var end = st.file_folder.len;
                while end > 1 && st.file_folder[end - 1] != '/' { end -= 1; }
                if end > 1 { end -= 1; }
                let parent = str(st.file_folder[..end]);
                let _ = chat_state::browse_files(st, parent);
            }
            active_field = FLD_PICKER;
            return true;
        }
        if action == ACT_FILE_NEXT || action == ACT_FILE_PREV {
            if action == ACT_FILE_NEXT { st.file_page += 1; }
            else if st.file_page > 0 { st.file_page -= 1; }
            return true;
        }
        if action >= ACT_LOCAL_FILE && action < ACT_LOCAL_FILE + st.file_entries.len && st.attachment_name.len == 0 {
            if chat_state::stage_attachment(st, action - ACT_LOCAL_FILE) && st.attachment_name.len > 0 && !st.choosing_avatar {
                let _ = queue_composer_attachment(st, active_field);
                return true;
            }
            active_field = if st.attachment_name.len == 0 { FLD_PICKER } else { FLD_NONE };
            return true;
        }
        if action == ACT_FILE_CONFIRM && st.attachment_name.len > 0 && !st.attachment_loading && !st.attachment_sending {
            if st.attachment_pasted && (!st.attachment_image || st.attachment_thumb.len == 0 || st.demo) { return false; }
            let name = st.attachment_name;
            if st.choosing_avatar {
                if st.async_net_enabled {
                    st.attachment_sending = true;
                    st.async_att_portrait_pending = true;
                    st.err_modal.clear();
                } else if chat_state::save_portrait(st) { close_picker(st, active_field); }
                else { chat_state::set128(st.err_modal, theme::tr(st.zh, "Choose a PNG or JPEG and check your connection", "请选择 PNG 或 JPEG 图片并检查连接")); }
            } else if st.attachment_mid.len > 0 {
                var path: u8[>..] = [];
                if attachments::save_download(name[..], st.attachment_bytes[..], path) {
                    close_picker(st, active_field);
                    chat_state::notify_toast(st, theme::tr(st.zh, "Saved to Downloads/KChat", "已保存到下载目录的 KChat 文件夹"));
                } else { chat_state::set128(st.err_modal, theme::tr(st.zh, "Cannot save file", "无法保存文件")); }
            } else {
                let _ = queue_composer_attachment(st, active_field);
            }
            return true;
        }
    }
    if action == ACT_FIND && st.has_active_conv && st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE {
        st.finding = !st.finding;
        if st.finding { st.toast_text.clear(); st.inspector_open = false; }
        st.find_query.clear();
        chat_state::reset_location(st);
        st.find_reset = true;
        st.find_tab = 0;
        chat_state::invalidate_search(st);
        st.faces_open = false;
        active_field = if st.finding { FLD_FIND } else { FLD_COMPOSER };
        return true;
    }
    if st.has_active_conv && st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE {
        if st.finding && action >= ACT_FIND_TAB && action <= ACT_FIND_CLEAR {
            if action == ACT_FIND_CLEAR { st.find_query.clear(); } else { st.find_tab = action - ACT_FIND_TAB; }
            st.find_offset = 0;
            chat_state::invalidate_search(st);
            st.find_reset = true;
            active_field = FLD_FIND;
            return true;
        }
        if action == ACT_SEARCH_MORE { return chat_state::request_search(st, wsc); }
        if action >= ACT_ARCHIVE && action < ACT_ARCHIVE + st.search_hits.len {
            return chat_state::request_search(st, wsc, action - ACT_ARCHIVE);
        }
        if action == ACT_RESULTS || action == ACT_LATEST {
            let offset = st.find_offset;
            chat_state::reset_location(st);
            st.finding = action == ACT_RESULTS;
            if st.finding { st.find_offset = offset; st.find_reset = true; }
            else {
                st.scroll_restore_pending = false;
                chat_state::clear_scroll(st, st.active_target[..], st.active_ch_type);
            }
            st.jump_pending = !st.finding;
            active_field = if st.finding { FLD_FIND } else { FLD_COMPOSER };
            return true;
        }
        if action == ACT_PIN_LOCATION {
            let id = st.top_msg_id;
            chat_state::locate(st, wsc, id[..]);
            active_field = FLD_COMPOSER;
            return true;
        }
        let source = if action >= ACT_QUOTE { ACT_QUOTE } else { ACT_LOCATE };
        if action >= source && action < source + st.messages.len {
            let m = st.messages[action - source];
            if !chat_state::in_current_chat(st, m) || m.is_recalled || (source == ACT_LOCATE && !st.finding) { return false; }
            chat_state::locate(st, wsc, if source == ACT_QUOTE { m.quoted_id[..] } else { m.msg_id[..] });
            active_field = FLD_COMPOSER;
            return true;
        }
    }
    if action == ACT_OPEN_CREATE_GRP || action == ACT_INVITE || action == ACT_MEMBERS || action == ACT_START_GROUP {
        if action == ACT_OPEN_CREATE_GRP || action == ACT_START_GROUP {
            open_picker(st, chat_state::MODAL_CREATE_GRP);
            st.in_group_name.clear();
            if action == ACT_START_GROUP {
                let uid = if st.nav == chat_state::NAV_CONTACTS { st.directory_id[..] } else { st.active_target[..] };
                st.picked.push(api_client::make_str_item(uid));
            }
            active_field = FLD_GROUP_NAME;
        } else {
            if !st.has_active_conv || st.active_ch_type != 2 { return false; }
            if !st.demo {
                let c = chat_state::make_api(st);
                var err: u8[>..] = [];
                if !api_client::list_group_members(c, st.active_target[..], st.group_members, err) {
                    chat_state::notify_toast(st, err[..]);
                    return true;
                }
            }
            chat_state::sync_group_faces(st);
            for u in st.group_members {
                if u.user_id[..] == st.session.user_id[..] {
                    st.group_role = u.role;
                    let gi = chat_state::group_index(st, st.active_target[..]);
                    if gi >= 0 { st.groups[gi].my_role = u.role; }
                    break;
                }
            }
            open_picker(st, if action == ACT_INVITE { chat_state::MODAL_INVITE } else { chat_state::MODAL_MEMBERS });
            active_field = FLD_PICKER;
        }
        return true;
    }
    if action >= ACT_MSG_FWD_BASE && action < ACT_MSG_FWD_BASE + st.messages.len {
        let m = st.messages[action - ACT_MSG_FWD_BASE];
        if m.is_recalled || m.msg_id.len == 0 || m.rejected { return false; }
        open_picker(st, chat_state::MODAL_FORWARD);
        st.fwd_id = m.msg_id;
        chat_state::set256(st.fwd_preview, m.text[..]);
        active_field = FLD_PICKER;
        return true;
    }
    if action >= ACT_PICK_BASE && action < ACT_COPY_BASE && picker_open(st.modal) {
        let i = action - ACT_PICK_BASE;
        st.err_modal.clear();
        if st.modal == chat_state::MODAL_FORWARD {
            if i >= st.recipients.len { return false; }
            st.fwd_target = st.recipients[i].target_id;
            st.fwd_channel = st.recipients[i].channel_type;
        } else if st.modal == chat_state::MODAL_MEMBERS {
            if i >= st.group_members.len { return false; }
            let u = st.group_members[i];
            if u.user_id[..] == st.session.user_id[..] { return false; }
            if !chat_state::insert_mention(st, i, st.in_composer.len) {
                chat_state::set128(st.err_modal, if st.has_editing { theme::tr(st.zh, "Finish editing first", "请先完成编辑") } else { theme::tr(st.zh, "Draft too long", "草稿过长") });
                return true;
            }
            close_picker(st, active_field);
        } else {
            if i >= st.friends.len || !eligible(st, i) { return false; }
            let id = st.friends[i].user_id;
            let pos = picked_at(st, id[..]);
            if pos >= 0 {
                let last = st.picked.len - 1;
                st.picked[pos] = st.picked[last];
                st.picked.resize(last, api_client::StrItem { .. });
            } else { st.picked.push(api_client::make_str_item(id[..])); }
        }
        return true;
    }
    if action == ACT_FORWARD && st.modal == chat_state::MODAL_FORWARD {
        if st.merge_forward_mode && st.multi_select && st.selected_mids.len > 0 {
            let ft = st.fwd_target;
            let fc = st.fwd_channel;
            if chat_state::merge_forward_selected(st, wsc, ft[..], fc) {
                close_picker(st, active_field);
            } else { chat_state::set128(st.err_modal, theme::tr(st.zh, "Merge forward failed", "合并转发失败")); }
            return true;
        }
        if chat_state::forward_selected(st, wsc) {
            close_picker(st, active_field);
            if st.multi_select { chat_state::exit_multi_select(st); }
            chat_state::notify_toast(st, theme::tr(st.zh, "Forwarding…", "正在转发…"));
        } else { chat_state::set128(st.err_modal, theme::tr(st.zh, "Check recipient, message and connection", "请检查接收人、原消息和连接状态")); }
        return true;
    }
    if action == ACT_SUBMIT_CREATE_GRP && (st.modal == chat_state::MODAL_CREATE_GRP || st.modal == chat_state::MODAL_INVITE) {
        let invite = st.modal == chat_state::MODAL_INVITE;
        let gname = trim(st.in_group_name[..]);
        if !invite && gname.len == 0 {
            chat_state::set128(st.err_modal, theme::tr(st.zh, "Enter a group name", "请输入群名称"));
            return true;
        }
        if st.picked.len == 0 {
            chat_state::set128(st.err_modal, theme::tr(st.zh, "Select members", "请先选择群成员"));
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if invite {
            if !st.demo && !api_client::invite_group_members(c, st.active_target[..], st.picked[..], err) {
                chat_state::set128(st.err_modal, err[..]);
                return true;
            }
        } else {
            var grp = api_client::GroupItem { member_count: st.picked.len + 1, my_role: 2, .. };
            if st.demo {
                chat_state::set128(grp.group_id, str("grp_demo_", st.groups.len + 1));
                chat_state::set128(grp.group_name, gname);
            } else if !api_client::create_group(c, gname, st.picked[..], grp, err) {
                chat_state::set128(st.err_modal, err[..]);
                return true;
            }
            st.groups.push(grp);
            chat_state::open_or_create_conversation(st, wsc, grp.group_id[..], 2, grp.group_name[..]);
        }
        if st.demo {
            if !invite {
                var self_user = api_client::UserItem { .. };
                self_user.role = 2;
                self_user.user_id = st.session.user_id;
                self_user.nickname = st.session.nickname;
                st.group_members.push(self_user);
            }
            for i in st.friends.len {
                if picked_at(st, st.friends[i].user_id[..]) >= 0 { st.group_members.push(st.friends[i]); }
            }
        } else if invite {
            let _ = api_client::list_group_members(c, st.active_target[..], st.group_members, err);
        }
        chat_state::sync_group_faces(st);
        close_picker(st, active_field);
        chat_state::notify_toast(st, if invite { theme::tr(st.zh, "Members added", "已邀请加入群聊") } else { theme::tr(st.zh, "Group created", "群聊已创建") });
        return true;
    }
    if action == ACT_SEARCH_USERS && st.session.active {
        st.searched_users = true;
        let kw = trim(st.in_user_search[..]);
        if kw.len == 0 {
            chat_state::notify_toast(st, theme::tr(st.zh, "Enter wallet address or nickname", "请输入钱包地址或昵称"));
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
        if st.async_net_enabled {
            chat_state::set128(st.async_search_kw, kw);
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if !api_client::search_users(c, kw, st.search_results, err) { st.searched_users = false; chat_state::notify_toast(st, err[..]); }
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
            active_field = FLD_NONE;
            chat_state::notify_toast(st, theme::tr(st.zh, "Profile saved", "资料已保存"));
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if api_client::update_profile(c, nk, trim(st.in_avatar[..]), err) {
            chat_state::set128(st.session.nickname, nk);
            chat_state::set512(st.session.avatar, trim(st.in_avatar[..]));
            for i in st.group_members.len {
                if st.group_members[i].user_id[..] == st.session.user_id[..] {
                    chat_state::set128(st.group_members[i].nickname, nk);
                    chat_state::set512(st.group_members[i].avatar, trim(st.in_avatar[..]));
                }
            }
            for gi in st.groups.len {
                for fi in st.groups[gi].faces.len {
                    if st.groups[gi].faces[fi].uid[..] == st.session.user_id[..] {
                        chat_state::set128(st.groups[gi].faces[fi].name, nk);
                        chat_state::set128(st.groups[gi].faces[fi].photo, trim(st.in_avatar[..]));
                    }
                }
            }
            for mi in st.messages.len {
                if st.messages[mi].is_send { chat_state::set128(st.messages[mi].sender_name, nk); }
            }
            active_field = FLD_NONE;
            chat_state::notify_toast(st, theme::tr(st.zh, "Profile saved", "资料已保存"));
        } else {
            chat_state::set128(st.err_profile, err[..]);
        }
        return true;
    }
    if action == ACT_SAVE_PASS && st.session.active {
        return false;
    }
    if action == ACT_SAVE_ANNOUNCE && chat_state::can_announce(st) && st.has_active_conv && st.active_ch_type == 2 && st.session.active {
        let ann = trim(st.in_announcement[..]);
        if st.session.authorization.len == 0 {
            chat_state::set512(st.group_announce, ann);
            st.in_announcement = st.group_announce;
            active_field = FLD_COMPOSER;
            chat_state::notify_toast(st, theme::tr(st.zh, "Announcement updated", "群公告已更新"));
            return true;
        }
        let c = chat_state::make_api(st);
        var err: u8[>..] = [];
        if api_client::set_group_announcement(c, st.active_target[..], ann, err) {
            chat_state::set512(st.group_announce, ann);
            st.in_announcement = st.group_announce;
            active_field = FLD_COMPOSER;
            chat_state::notify_toast(st, theme::tr(st.zh, "Announcement updated", "群公告已更新"));
        } else {
            chat_state::notify_toast(st, err[..]);
        }
        return true;
    }

    // Indexed actions
    if action >= ACT_SELECT_CONV_BASE && action < ACT_SELECT_CONV_BASE + st.conversations.len {
        let idx = action - ACT_SELECT_CONV_BASE;
        if idx >= 0 && idx < st.conversations.len {
            let tid = st.conversations[idx].target_id;
            let ct = st.conversations[idx].channel_type;
            st.modal = chat_state::MODAL_NONE;
            st.nav = chat_state::NAV_CHATS;
            st.in_search.clear();
            active_field = FLD_COMPOSER;
            chat_state::select_conversation(st, wsc, tid[..], ct);
            return true;
        }
    }
    if action >= ACT_MSG_EDIT_BASE && action < ACT_MSG_EDIT_BASE + st.messages.len {
        if chat_state::begin_text_edit(st, action - ACT_MSG_EDIT_BASE) { active_field = FLD_COMPOSER; }
        return true;
    }
    if action >= ACT_MSG_REPLY_BASE && action < ACT_MSG_REPLY_BASE + st.messages.len {
        if st.has_editing { return false; }
        let idx = action - ACT_MSG_REPLY_BASE;
        if idx >= 0 && idx < st.messages.len {
            dismiss_context(st);
            st.has_reply = true;
            chat_state::set128(st.reply_msg_id, st.messages[idx].msg_id[..]);
            var qp: u8[>..] = [];
            chat_state::make_quote_preview(st.messages[idx], st.zh, qp);
            chat_state::set256(st.reply_preview, qp[..]);
            active_field = FLD_COMPOSER;
            return true;
        }
    }
    if action >= ACT_MSG_REACT_BASE && action < ACT_MSG_REACT_BASE + st.messages.len {
        let idx = action - ACT_MSG_REACT_BASE;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            chat_state::toggle_reaction(st, wsc, mid[..], "+1");
            return true;
        }
    }
    if action >= ACT_MSG_FAV_BASE && action < ACT_MSG_FAV_BASE + st.messages.len {
        let idx = action - ACT_MSG_FAV_BASE;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            chat_state::favorite_message(st, wsc, mid[..]);
            return true;
        }
    }
    if action >= ACT_MSG_PIN_BASE && action < ACT_MSG_PIN_BASE + st.messages.len {
        let idx = action - ACT_MSG_PIN_BASE;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            if st.top_msg_id[..] == mid[..] {
                chat_state::unpin_message(st, wsc);
            } else {
                let txt = st.messages[idx].text;
                chat_state::pin_message(st, wsc, mid[..], txt[..]);
            }
            return true;
        }
    }
    if action >= ACT_MSG_RECALL_BASE && action < ACT_MSG_RECALL_BASE + st.messages.len {
        let idx = action - ACT_MSG_RECALL_BASE;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            chat_state::recall_message(st, wsc, mid[..]);
            return true;
        }
    }
    if action >= ACT_MSG_DEL_BASE && action < ACT_MSG_DEL_BASE + st.messages.len {
        let idx = action - ACT_MSG_DEL_BASE;
        if idx >= 0 && idx < st.messages.len {
            let mid = st.messages[idx].msg_id;
            chat_state::delete_message(st, wsc, mid[..]);
            return true;
        }
    }
    if action >= ACT_FRIEND_CHAT_BASE && action < ACT_FRIEND_CHAT_BASE + st.friends.len {
        let idx = action - ACT_FRIEND_CHAT_BASE;
        if idx >= 0 && idx < st.friends.len {
            let uid = st.friends[idx].user_id;
            let nm = if st.friends[idx].display_name.len > 0 { st.friends[idx].display_name }
                     else if st.friends[idx].nickname.len > 0 { st.friends[idx].nickname }
                     else { st.friends[idx].user_id };
            st.in_search.clear();
            st.conv_filter = chat_state::FILTER_ALL;
            chat_state::open_or_create_conversation(st, wsc, uid[..], 1, nm[..]);
            active_field = FLD_COMPOSER;
            return true;
        }
    }
    if action >= ACT_FRIEND_DEL_BASE && action < ACT_FRIEND_DEL_BASE + st.friends.len {
        let idx = action - ACT_FRIEND_DEL_BASE;
        if idx >= 0 && idx < st.friends.len && st.session.active {
            let uid = st.friends[idx].user_id;
            let c = chat_state::make_api(st);
            var err: u8[>..] = [];
            if st.confirm_contact[..] != uid[..] { st.confirm_contact = uid; return true; }
            st.confirm_contact.clear();
            if st.demo || api_client::delete_friend(c, uid[..], err) {
                chat_state::sync_contact_title(st, uid[..], st.friends[idx].nickname[..]);
                st.directory_id.clear();
                let last = st.friends.len - 1;
                if idx != last { st.friends[idx] = st.friends[last]; }
                st.friends.resize(last, api_client::UserItem { .. });
                chat_state::set_user_online(st, uid[..], false);
                if !st.demo && wsc.connected {
                    var q: u8[>..] = [];
                    protocol::enc_user_id_one(uid[..], q);
                    let _ = ws_client::query(wsc, "unsub_st", "unsub_user_status", "", q[..]);
                }
                chat_state::notify_toast(st, theme::tr(st.zh, "Friend removed", "已删除好友"));
            } else { chat_state::notify_toast(st, err[..]); }
            return true;
        }
    }
    if action >= ACT_GROUP_OPEN_BASE && action < ACT_GROUP_OPEN_BASE + st.groups.len {
        let idx = action - ACT_GROUP_OPEN_BASE;
        if idx >= 0 && idx < st.groups.len {
            let gid = st.groups[idx].group_id;
            let gn = st.groups[idx].group_name;
            st.in_search.clear();
            st.conv_filter = chat_state::FILTER_ALL;
            chat_state::open_or_create_conversation(st, wsc, gid[..], 2, gn[..]);
            active_field = FLD_COMPOSER;
            return true;
        }
    }
    if action >= ACT_USER_ADD_BASE && action < ACT_USER_ADD_BASE + st.search_results.len {
        let idx = action - ACT_USER_ADD_BASE;
        if idx >= 0 && idx < st.search_results.len && st.session.active {
            let uid = st.search_results[idx].user_id;
            let c = chat_state::make_api(st);
            var err: u8[>..] = [];
            if uid[..] == st.session.user_id[..] || chat_state::friend_index(st, uid[..]) >= 0 || chat_state::request_index(st, uid[..]) >= 0 { return false; }
            let greet = trim(st.in_friend_greeting[..]);
            if st.demo || api_client::apply_friend(c, uid[..], err, greet) {
                st.in_friend_greeting.clear();
                if st.demo {
                    var item = st.search_results[idx];
                    item.outgoing = true;
                    st.requests.push(item);
                } else if !chat_state::refresh_contacts(st) { return true; }
                chat_state::notify_toast(st, theme::tr(st.zh, "Request sent", "好友申请已发送"));
            } else {
                chat_state::notify_toast(st, err[..]);
            }
            return true;
        }
    }
    return false;
}

// ---- Keyboard Field Cycling (Tab Ergonomics) ----

fn next_auth_field(st: const chat_state::KChatState&, current: i32) -> i32 {
    if st.device_form && !st.wallet_pending && !st.show_server_cfg {
        if current == FLD_PASSWORD && st.device_setup { return FLD_CONFIRM; }
        return FLD_PASSWORD;
    }
    if !st.show_server_cfg { return FLD_NONE; }
    if current == FLD_SERVER { return FLD_ORG; }
    return FLD_SERVER;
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
    let fa = a as f32;
    let fb = b as f32;
    let v = fa + (fb - fa) * t;
    if v <= 0.0 { return 0; }
    if v >= 255.0 { return 255; }
    return (v + 0.5) as! u8;
}

fn mix_color(a: kgpui::Color, b: kgpui::Color, t: f32) -> kgpui::Color {
    var tt = t;
    if tt < 0 { tt = 0; }
    if tt > 1 { tt = 1; }
    return kgpui::Color { mix_ch(a.r, b.r, tt), mix_ch(a.g, b.g, tt), mix_ch(a.b, b.b, tt) };
}

fn hover_amount(id: i64) -> f32 {
    if motion::engine.enabled { return motion::hover_t(id); }
    if ui_motion.hover == id { return ui_motion.t; }
    if ui_motion.prev == id { return ui_motion.prev_t; }
    return 0;
}

fn paint_tone(el: kgpui::Element, id: i64, rest: kgpui::Color, hover: kgpui::Color, press: kgpui::Color) -> kgpui::Element {
    let _ = id;
    // Use kgpui's native paint-phase hover/press fills so pointer movement never triggers full UI tree rebuilds.
    return el.bg(kgpui::rgba(rest)).hover(kgpui::rgba(hover)).pressed(kgpui::rgba(press));
}

fn paint_ghost(el: kgpui::Element, hover: kgpui::Color, press: kgpui::Color) -> kgpui::Element {
    // Truly transparent at rest (zero idle quad rasterization or corner fringe), revealing soft fill on hover/press.
    return el.bg(kgpui::rgba(hover, 0.0)).hover(kgpui::rgba(hover)).pressed(kgpui::rgba(press));
}

fn popover_rim(p: const theme::Palette&) -> kgpui::Color {
    return if p.dark { p.line_strong } else { p.line };
}

fn tick_motion(hover: i64, capture: i64, now_ms: i64, reduced: bool, focused: bool, has_typing: bool = false) -> bool {
    let tr = motion::tick_frame(hover, capture, now_ms, reduced, focused, has_typing);
    ui_motion.enabled = true;
    ui_motion.reduced = reduced;
    ui_motion.hover = motion::engine.hover;
    ui_motion.prev = motion::engine.prev_hover;
    ui_motion.capture = motion::engine.capture;
    ui_motion.t = motion::engine.hover_val;
    ui_motion.prev_t = motion::engine.prev_val;
    ui_motion.caret_on = motion::engine.caret_on;
    return tr.tree_dirty;
}

fn tick_motion_split(hover: i64, capture: i64, now_ms: i64, reduced: bool, focused: bool, has_typing: bool) -> motion::TickResult {
    let tr = motion::tick_frame(hover, capture, now_ms, reduced, focused, has_typing);
    ui_motion.enabled = true;
    ui_motion.reduced = reduced;
    ui_motion.hover = motion::engine.hover;
    ui_motion.prev = motion::engine.prev_hover;
    ui_motion.capture = motion::engine.capture;
    ui_motion.t = motion::engine.hover_val;
    ui_motion.prev_t = motion::engine.prev_val;
    ui_motion.caret_on = motion::engine.caret_on;
    return tr;
}

fn avatar_label(raw: const u8[:], out: u8[>..]&) {
    out.clear();
    let name = trim(raw);
    if name.len == 0 { out.push('K'); return; }
    let cp, _ = kgpui::utf8_decode(name, 0);
    if cp >= 0x3400 && cp <= 0x9fff {
        var first_end:  i64 = 0;
        var second_end: i64 = 0;
        var prev:       i64 = 0;
        var last:       i64 = 0;
        var end:        i64 = 0;
        var cjk_cnt:    i64 = 0;
        while end < name.len {
            let c, size = kgpui::utf8_decode(name, end);
            if c < 0x3400 || c > 0x9fff { break; }
            prev = last;
            last = end;
            end += size;
            cjk_cnt += 1;
            if cjk_cnt == 1 { first_end = end; }
            else if cjk_cnt == 2 { second_end = end; }
        }
        // 2-3 char Chinese personal names keep the last 2 chars; 4+ char or mixed title+name keep the first 2 chars
        if (cjk_cnt >= 4 || (cjk_cnt >= 3 && end < name.len)) && second_end > first_end {
            out.append(name[..second_end]);
        } else {
            out.append(name[prev..end]);
        }
        return;
    }
    if cp >= 128 { out.append(name[..kgpui::next_grapheme(name, 0)]); return; }
    if name.len >= 4 && name[0] == '0' && (name[1] == 'x' || name[1] == 'X') {
        for pos in [2, 3] {
            let ch = name[pos];
            out.push(if ch >= 'a' && ch <= 'z' { ch - 32 } else { ch });
        }
        return;
    }
    var second: i64 = 0;
    for i in 1..name.len {
        if name[i - 1] == ' ' && name[i] > ' ' && name[i] < 128 { second = i; }
    }
    for pos in [0, second] {
        let ch = name[pos];
        out.push(if ch >= 'a' && ch <= 'z' { ch - 32 } else { ch });
        if second == 0 { break; }
    }
}

fn btn_base(id: i64, action: i64, primary: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if primary { p.primary } else { p.chip };
    let hv = if primary { p.primary_hover } else { p.hover };
    let pr = if primary { p.primary_pressed } else { p.line_strong };
    let fg = if primary { p.on_primary } else { p.ink };
    var el = paint_tone(
        kgpui::div(id)
            .h(dp(36, dpi))
            .px(dp(12, dpi))
            .rounded(dp(8, dpi)),
        id, fill, hv, pr)
        .foreground(fg, dp(13, dpi))
        .font_weight(if primary { 600 } else { 500 })
        .focus_ring(p.primary)
        .on_click(action);
    if !primary {
        el = el.outline(kgpui::rgba(if p.dark { p.line_strong } else { p.line }), dp(1, dpi));
    }
    return el;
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

// Universal dynamic-tint vector icon slot IDs (painted by main.k via brand::glyph).
// Serial ranges partition z-order & scroll clipping cleanly:
//   0..399   main stage / composer / contacts / drawer / settings
//   400..499 floating popovers (ProfilePopover)
//   500..599 modal headers & fixed chrome
//   600..999 scrollable modal list cards (clipped to modal scroll viewport)
const IC_SLOT_BASE:   i64 = 93000000;
const IC_TINT_INK:    i64 = 0;
const IC_TINT_MUTED:  i64 = 1;
const IC_TINT_ACCENT: i64 = 2;
const IC_TINT_WHITE:  i64 = 3;
const IC_TINT_DANGER: i64 = 4;
const IC_TINT_GREEN:  i64 = 5;

fn icon_slot_id(icon_id: i64, tint: i64, serial: i64) -> i64
    requires valid_icon: icon_id >= 901 && icon_id <= 999
    requires valid_tint: tint >= 0 && tint <= 9
    requires valid_serial: serial >= 0 && serial < 1000
    ensures in_slot_range: result >= IC_SLOT_BASE && result < IC_SLOT_BASE + 1000000
    ensures roundtrip_icon: 900 + (result % 100) == icon_id
    ensures roundtrip_tint: (result / 100) % 10 == tint
{
    return IC_SLOT_BASE + serial * 1000 + tint * 100 + (icon_id - 900);
}

fn icon_box(ui: kgpui::Elements&, parent: i64, icon_id: i64, tint: i64, serial: i64, sz_pt: f32, dpi: f32) {
    let sid = icon_slot_id(icon_id, tint, serial);
    let _ = ui.child(parent, kgpui::div(sid).w(dp(sz_pt, dpi)).h(dp(sz_pt, dpi)).flex_none(), "");
}

fn icon_btn(ui: kgpui::Elements&, parent: i64, box_el: kgpui::Element, icon_id: i64, tint: i64, serial: i64,
            label: const u8[:], fg: kgpui::Color, font_pt: f32, ic_pt: f32, weight: i32, dpi: f32) {
    let sid = icon_slot_id(icon_id, tint, serial);
    let _ = ui.container(parent, box_el.row(dp(5, dpi)).items_center().justify_center(), "IconBtn") { b, bp =>
        let _ = b.child(bp, kgpui::div(sid).w(dp(ic_pt, dpi)).h(dp(ic_pt, dpi)).flex_none(), "");
        let _ = b.child(bp, kgpui::div(sid + 2000000).h(dp(font_pt + 5.0, dpi)).flex_none()
            .foreground(fg, dp(font_pt, dpi)).font_weight(weight), label);
    };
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
    let base = kgpui::div(id).h(dp(22, dpi)).w(dp(width, dpi)).px(dp(4, dpi)).rounded(dp(6, dpi));
    let el = if active { paint_tone(base, id, p.chip, p.hover, p.chip) } else { paint_ghost(base, p.hover, p.chip) };
    return el.foreground(if active { p.ink } else { p.faint }, dp(11, dpi))
        .font_weight(if active { 600 } else { 500 })
        .on_click(action);
}

fn btn_text(id: i64, action: i64, width: f32, danger: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return paint_ghost(
        kgpui::div(id)
            .h(dp(32, dpi))
            .w(dp(width, dpi))
            .px(dp(8, dpi))
            .rounded(dp(8, dpi)),
        p.hover, p.chip)
        .foreground(if danger { p.danger } else { p.ink }, dp(13, dpi))
        .font_weight(500)
        .on_click(action);
}

fn btn_ghost(id: i64, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return paint_ghost(
        kgpui::div(id)
            .h(dp(28, dpi))
            .px(dp(10, dpi))
            .rounded(dp(8, dpi)),
        p.hover, p.chip)
        .foreground(p.muted, dp(12, dpi))
        .font_weight(500)
        .on_click(action);
}

fn icon_btn(id: i64, action: i64, rail: bool, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let side = dp(if rail { 40 } else { 30 }, dpi);
    return paint_ghost(kgpui::div(id).h(side).w(side).rounded(dp(if rail { 9 } else { 7 }, dpi)),
        if rail { p.rail_hover } else { p.hover }, p.chip).on_click(action);
}

fn rail_nav_btn(id: i64, action: i64, active: bool, h_dp: f32, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let ht = hover_amount(id);
    let pt = if motion::engine.enabled { motion::press_t(id) } else { 0.0 };
    let bg_a: f32 = if active { 0.0 } else if pt > 0.01 { 0.95 } else { ht };
    let base_col = if pt > 0.01 { p.chip } else { p.rail_hover };
    return kgpui::div(id).h(dp(h_dp, dpi)).w(dp(34, dpi)).rounded(dp(9, dpi))
        .bg(kgpui::rgba(base_col, bg_a))
        .hover(kgpui::rgba(p.rail_hover, if active { 0.0 } else { 1.0 }))
        .on_click(action);
}

fn composer_icon_btn(id: i64, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let side = dp(28, dpi);
    return paint_ghost(kgpui::div(id).h(side).w(side).rounded(dp(7, dpi)), p.hover, p.chip).on_click(action);
}

fn elevate_popover(el: kgpui::Element, dark: bool, dpi: f32) -> kgpui::Element {
    let ink = if dark { theme::hex(0x000000) } else { theme::hex(0x0f172a) };
    let ambient = kgpui::BoxShadow {
        offset:        kgpui::Point { 0.0, dp(8.0, dpi) },
        blur_radius:   dp(11.0, dpi),
        spread_radius: dp(-2.0, dpi),
        ink:           ink,
        opacity:       if dark { 0.42 } else { 0.12 },
        inset:         false,
    };
    let contact = kgpui::BoxShadow {
        offset:        kgpui::Point { 0.0, dp(2.0, dpi) },
        blur_radius:   dp(3.0, dpi),
        spread_radius: dp(-0.5, dpi),
        ink:           ink,
        opacity:       if dark { 0.26 } else { 0.06 },
        inset:         false,
    };
    return el.shadow(ambient, contact);
}

fn elevate_modal(el: kgpui::Element, dark: bool, dpi: f32) -> kgpui::Element {
    let ink = if dark { theme::hex(0x000000) } else { theme::hex(0x0f172a) };
    let ambient = kgpui::BoxShadow {
        offset:        kgpui::Point { 0.0, dp(14.0, dpi) },
        blur_radius:   dp(18.0, dpi),
        spread_radius: dp(-4.0, dpi),
        ink:           ink,
        opacity:       if dark { 0.50 } else { 0.16 },
        inset:         false,
    };
    let contact = kgpui::BoxShadow {
        offset:        kgpui::Point { 0.0, dp(3.0, dpi) },
        blur_radius:   dp(4.5, dpi),
        spread_radius: dp(-1.0, dpi),
        ink:           ink,
        opacity:       if dark { 0.28 } else { 0.07 },
        inset:         false,
    };
    return el.shadow(ambient, contact);
}

fn modal_scrim_alpha(dark: bool, ma: f32) -> f32 {
    return (if dark { 0.56 } else { 0.36 }) * ma;
}

fn avatar(id: i64, name: const u8[:], dpi: f32, seed: const u8[:] = "") -> kgpui::Element {
    let cjk_pair = name.len >= 6 && name[0] >= 0x80;
    let key = if seed.len > 0 { seed } else { name };
    return kgpui::div(id).w(dp(36, dpi)).h(dp(36, dpi)).flex_none().rounded(dp(6, dpi))
        .bg(kgpui::rgba(theme::avatar_color(key))).foreground(theme::hex(0xffffff), dp(if cjk_pair { 10.5 } else { 13 }, dpi)).font_weight(600);
}

fn avatar_sm(id: i64, name: const u8[:], size: f32, dpi: f32, seed: const u8[:] = "") -> kgpui::Element {
    let cjk_pair = name.len >= 6 && name[0] >= 0x80;
    let key = if seed.len > 0 { seed } else { name };
    let fs: f32 = if cjk_pair { size * 0.295 } else { size * 0.37 };
    return kgpui::div(id).w(dp(size, dpi)).h(dp(size, dpi)).flex_none().rounded(dp(if size >= 32 { 6 } else { 5 }, dpi))
        .bg(kgpui::rgba(theme::avatar_color(key))).foreground(theme::hex(0xffffff), dp(fs, dpi)).font_weight(600);
}

// The first row is centered when incomplete. Two members share one row,
// three form a triangle, and larger groups use up to three columns.
fn group_avatar(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                gid: const u8[:], id: i64, area: i64, size: f32, dpi: f32) -> bool {
    let index = chat_state::group_index(st, gid);
    if index < 0 || st.groups[index].faces.len == 0 { return false; }
    let n = st.groups[index].faces.len;
    let cols: i64 = if n > 4 { 3 } else if n > 1 { 2 } else { 1 };
    let rows = (n + cols - 1) / cols;
    let first = n - (rows - 1) * cols;
    let gap = if size >= 44 { 2.0 } else { size / 24 };
    let tile = (size - gap * (cols + 1)) / cols;
    let top = (size - rows * tile - (rows - 1) * gap) / 2;
    let _ = ui.container(parent, kgpui::div(id).relative().flex_none().w(dp(size, dpi)).h(dp(size, dpi))
        .rounded(dp(if size >= 44 { 8 } else { 7 }, dpi)).overflow_hidden().bg(kgpui::rgba(if st.dark { theme::hex(0x1c1c20) } else { theme::hex(0xe4e4e8) }))
        .outline(kgpui::rgba(if st.dark { theme::hex(0x2e2e34) } else { theme::hex(0xd4d4da) }), dp(1, dpi)), "GroupAvatar") { grid, root =>
        for j in n {
            let member = st.groups[index].faces[j];
            let name = chat_state::resolve_user_name(st, member.uid[..], member.name[..], false);
            let seed = if member.uid.len > 0 { member.uid[..] } else { name };
            let row = if j < first { 0 } else { 1 + (j - first) / cols };
            let col = if j < first { j } else { (j - first) % cols };
            let inset = if row == 0 { (cols - first) * (tile + gap) / 2 } else { 0.0 };
            let key = 5000000000 + area * 10000000 + index * 10 + j;
            var glyph: u8[>..] = [];
            if name.len >= 3 && name[0] == '0' && (name[1] == 'x' || name[1] == 'X') {
                let ch = name[2];
                glyph.push(if ch >= 'a' && ch <= 'z' { ch - 32 } else { ch });
            } else if name.len > 0 {
                let g_end = kgpui::next_grapheme(name, 0);
                if g_end == 1 && name[0] >= 'a' && name[0] <= 'z' { glyph.push(name[0] - 32); }
                else { glyph.append(name[..g_end]); }
            } else {
                glyph.push('K');
            }
            let _ = grid.child(root, kgpui::div(key).absolute().left(dp(gap + inset + col * (tile + gap), dpi))
                .top(dp(top + row * (tile + gap), dpi)).w(dp(tile, dpi)).h(dp(tile, dpi)).rounded(dp(tile / 7, dpi))
                .bg(kgpui::rgba(theme::avatar_color(seed))).foreground(theme::hex(0xffffff), dp(tile * 0.54, dpi)),
                glyph[..]);
        }
    };
    return true;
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
    let fg = if has_val { p.ink } else { p.faint };
    let _ = is_valid;
    return kgpui::div(id)
        .h(dp(40, dpi))
        .w_full()
        .px(dp(12, dpi))
        .rounded(dp(8, dpi))
        .text_left()
        .truncate()
        .bg(kgpui::rgba(p.tray))
        .hover(kgpui::rgba(if focused { p.tray } else { p.hover }))
        .outline(kgpui::rgba(border), dp(1, dpi))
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

// Never inject blinking ASCII '|' into text strings (prevents horizontal text jitter on focus).
// The active caret is painted smoothly in GPU overlay space via input_caret_and_clip().
fn format_input_display(val: const u8[:], placeholder: const u8[:], focused: bool, out: u8[>..]&, preedit: const u8[:] = "") {
    out.clear();
    if val.len > 0 || (focused && preedit.len > 0) {
        out.append(val);
        if focused && preedit.len > 0 { out.append(preedit); }
    } else {
        out.append(placeholder);
    }
}

fn field_has_value(st: const chat_state::KChatState&, field: i32) -> bool {
    if st.preedit.len > 0 && field != FLD_NONE { return true; }
    if field == FLD_FACE_SEARCH { return st.face_query.len > 0; }
    if field == FLD_SERVER { return st.in_server.len > 0; }
    if field == FLD_ORG { return st.in_org.len > 0; }
    if field == FLD_ACCOUNT { return st.in_account.len > 0; }
    if field == FLD_PASSWORD { return st.in_password.len > 0; }
    if field == FLD_CONFIRM { return st.in_confirm.len > 0; }
    if field == FLD_COMPOSER { return st.in_composer.len > 0 || st.preedit.len > 0; }
    if field == FLD_SEARCH { return st.in_search.len > 0; }
    if field == FLD_USER_SEARCH { return st.in_user_search.len > 0; }
    if field == FLD_GROUP_NAME { return st.in_group_name.len > 0; }
    if field == FLD_NICK { return st.in_nick.len > 0; }
    if field == FLD_ANNOUNCE { return st.in_announcement.len > 0; }
    if field == FLD_DIRECTORY { return st.directory_query.len > 0; }
    if field == FLD_PICKER { return st.picker_query.len > 0; }
    if field == FLD_FIND { return st.find_query.len > 0; }
    if field == FLD_NOTE { return st.contact_note.len > 0; }
    if field == FLD_GROUP_RENAME { return st.in_group_rename.len > 0; }
    if field == FLD_FRIEND_GREET { return st.in_friend_greeting.len > 0; }
    if field == FLD_FEEDBACK { return st.in_feedback.len > 0; }
    if field == FLD_GROUP_NICK { return st.in_group_nick.len > 0; }
    if kcode_work_ui::is_work_field(field) { return kcode_work_ui::field_has_value(kcode_workbench::g_wb, field); }
    if field == FLD_FAV_SEARCH { return st.in_fav_search.len > 0; }
    if field == FLD_MEMBER_FILTER { return st.in_member_filter.len > 0; }
    if field == FLD_ZHIPU_KEY { return st.in_zhipu_key.len > 0; }
    return false;
}

fn file_size_label(size: i64) -> u8[>..] {
    if size <= 0 { return str("KChat"); }
    if size < 1024 { return str(size, " B"); }
    if size < 1048576 { return str(size / 1024, " KB"); }
    return str(size / 1048576, ".", (size % 1048576) * 10 / 1048576, " MB");
}

fn file_extension(m: const chat_state::ChatMessage&) -> u8[>..] {
    return name_extension(m.file_name[..]);
}

fn name_extension(name: const u8[:]) -> u8[>..] {
    var ext: u8[>..] = [];
    var start = name.len;
    while start > 0 && name[start - 1] != '.' { start -= 1; }
    if start > 1 && name.len - start <= 4 {
        for b in name[start..] {
            if b >= 'a' && b <= 'z' { ext.push(b - 32); }
            else if (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') { ext.push(b); }
            else { ext.clear(); break; }
        }
    }
    return ext;
}

fn attachment_card(ui: kgpui::Elements&, parent: i64, m: const chat_state::ChatMessage&, i: i64,
                   limit: f32, zh: bool, p: const theme::Palette&, dpi: f32, accent: i32 = theme::ACCENT_NEUTRAL) {
    let base = 100000 + i * 16;
    let id = 42000000 + i * 8;
    let image = m.msg_type[..] == message::MSG_IMG;
    let audio = !image && attachments::is_audio_file(m.file_name[..]);
    let video = !image && attachments::is_video_file(m.file_name[..]);
    let playable = audio || video;
    let available = m.msg_id.len > 0 && starts_with(m.file_url[..], "attachment:");
    let photo_w = if limit < 247 { limit } else { 247.0 };
    if image && m.photo_w > 0 && m.photo_h > 0 && available {
        let longest = if m.photo_w > m.photo_h { m.photo_w } else { m.photo_h };
        let scale = photo_w / longest;
        let w = m.photo_w * scale;
        let h = m.photo_h * scale;
        let _ = ui.child(parent, kgpui::div(base + 1).w(dp(w, dpi)).h(dp(h, dpi)).flex_none()
            .rounded(dp(7, dpi)).bg(kgpui::rgba(p.bubble_in))
            .outline(kgpui::rgba(if p.dark { theme::hex(0xffffff) } else { p.line_strong }, if p.dark { 0.15 } else { 1.0 }), dp(1, dpi))
            .on_click(ACT_VIEW_FILE + i)
            .foreground(p.muted, dp(12, dpi)).truncate(), theme::tr(zh, "Photo", "图片"), m.file_name[..]);
        return;
    }
    let width = if limit < 268 { limit } else { 268.0 };
    let card_fill = if p.dark { p.bubble_in } else { theme::hex(0xffffff) };
    let card_rim = p.line_strong;
    let card = kgpui::div(base + 1).column(0).w(dp(width, dpi)).h(dp(106, dpi)).flex_none()
        .rounded(dp(8, dpi)).bg(kgpui::rgba(card_fill))
        .outline(kgpui::rgba(card_rim), dp(1, dpi)).hover(kgpui::rgba(p.hover));
    let _ = ui.container(parent, if available { card.on_click(ACT_VIEW_FILE + i) }
        else if m.msg_id.len > 0 { card.on_click(ACT_MENU_BASE + i) } else { card }, "File") { file, fp =>
        let _ = file.container(fp, kgpui::div(id).row(dp(12, dpi)).items_center().h(dp(74, dpi)).w_full().padding(dp(12, dpi), dp(12, dpi)), "Metadata") { row, r =>
            let _ = row.container(r, kgpui::div(id + 1).column(dp(4, dpi)).justify_center().flex_1().h(dp(50, dpi)), "Details") { info, t =>
                let _ = info.child(t, kgpui::div(base + 14).min_h(dp(20, dpi)).max_h(dp(34, dpi)).flex_none().w_full().text_left().whitespace_normal()
                    .line_clamp(2).overflow_hidden().foreground(p.strong, dp(13.5, dpi)).font_weight(500), m.file_name[..]);
                let _ = info.child(t, kgpui::div(base + 15).h(dp(15, dpi)).w_full().text_left().truncate()
                    .foreground(p.faint, dp(11.5, dpi)).font_mono(), file_size_label(m.file_size));
            };
            if width >= 172 {
                let ext = file_extension(m);
                let tint = if image { 0x15803d } else if audio { 0x7c3aed } else if video { 0xdc2626 }
                    else if ext[..] == "PDF" { 0xdc4c3e } else { 0x27272a };
                let _ = row.child(r, kgpui::div(id + 2).w(dp(38, dpi)).h(dp(44, dpi)).flex_none().rounded(dp(8, dpi))
                    .bg(kgpui::rgba(theme::hex(tint))).outline(kgpui::rgba(theme::hex(0xffffff), 0.14), dp(1, dpi))
                    .foreground(theme::hex(0xffffff), dp(10, dpi)).font_weight(700),
                    if ext.len > 0 { ext[..] } else if image { "IMG" } else if audio { "AUDIO" } else if video { "VIDEO" } else { "FILE" });
            }
        };
        let _ = file.container(fp, kgpui::div(id + 30).w_full().h(dp(1, dpi)).px(dp(12, dpi)).flex_none(), "SepWrap") { sw, swp =>
            let _ = sw.child(swp, kgpui::div(id + 3).w_full().h_full().bg(kgpui::rgba(p.line)), "");
        };
        let _ = file.container(fp, kgpui::div(id + 4).row(dp(6, dpi)).items_center().px(dp(12, dpi)).h(dp(30, dpi)).w_full(), "Attachment") { footer, f =>
            if width >= 172 {
                let _ = footer.child(f, kgpui::div(id + 5).flex_1().h(dp(18, dpi)).text_left().truncate().foreground(p.faint, dp(11, dpi)),
                    if playable { theme::tr(zh, if audio { "KChat Audio" } else { "KChat Video" }, if audio { "KChat 音频" } else { "KChat 视频" }) }
                    else { theme::tr(zh, "KChat File", "KChat 文件") });
            }
            if available {
                let _ = footer.child(f, kgpui::div(35000000 + i).w(dp(68, dpi)).h(dp(22, dpi)).text_right()
                    .foreground(theme::accent_ink(accent, p.dark), dp(11.5, dpi)).font_weight(500).on_click(ACT_VIEW_FILE + i),
                    if image { theme::tr(zh, "Preview", "预览图片") }
                    else if playable { theme::tr(zh, "Play", "播放") }
                    else if m.is_send { theme::tr(zh, "Open", "查看文件") }
                    else { theme::tr(zh, "Download", "下载文件") });
            }
        };
    };
}

// Save and hand playable attachments to the host's registered media player.
// Audio and video remain ordinary message attachments on the wire, so this
// path works for both cached and newly downloaded files.
fn open_downloaded_media(st: chat_state::KChatState&, field: i32&) -> bool {
    if st.attachment_mid.len == 0 || !attachments::is_playable_file(st.attachment_name[..]) { return false; }
    if st.attachment_bytes.len == 0 {
        chat_state::set128(st.err_modal, theme::tr(st.zh, "Media download failed", "媒体下载失败"));
        chat_state::notify_toast(st, st.err_modal[..]);
        return true;
    }
    var path: u8[>..] = [];
    if !attachments::save_download(st.attachment_name[..], st.attachment_bytes[..], path) {
        chat_state::set128(st.err_modal, theme::tr(st.zh, "Could not save media", "无法保存媒体文件"));
        chat_state::notify_toast(st, st.err_modal[..]);
        return true;
    }
    if !window_frame::open_file(path[..]) {
        chat_state::set128(st.err_modal, theme::tr(st.zh, "No compatible media player", "没有可用的媒体播放器"));
        chat_state::notify_toast(st, st.err_modal[..]);
        return true;
    }
    close_picker(st, field);
    chat_state::notify_toast(st, message::tr(st.zh, "Opening media…", "正在打开媒体…"));
    return true;
}

fn bubble_width(text: const u8[:], font_sz: f32 = 14.0, mono: bool = false) -> f32 {
    let sc = font_sz / 14.0;
    var max_w: f32 = 28.0;
    var w:     f32 = 28.0;
    var i:     i64 = 0;
    while i < text.len {
        let b = text[i];
        if b == '\n' {
            if w > max_w { max_w = w; }
            w = 28.0;
            i += 1;
        } else if b < 0x80 {
            if mono {
                w += 8.6 * sc;
            } else if b == ' ' {
                w += 5.5 * sc;
            } else if b == 'i' || b == 'l' || b == 'I' || b == 't' || b == 'r' || b == 'f' || b == 'j' ||
                      b == '.' || b == ',' || b == ':' || b == ';' || b == '!' || b == '\'' || b == '|' {
                w += 5.6 * sc;
            } else if b == 'm' || b == 'w' || b == 'M' || b == 'W' || b == '@' || b == '%' {
                w += 10.8 * sc;
            } else if b >= 'A' && b <= 'Z' {
                w += 9.0 * sc;
            } else {
                w += 7.8 * sc;
            }
            i += 1;
        } else if (b & 0xe0) == 0xc0 {
            w += 11.5 * sc;
            i += 2;
        } else if (b & 0xf0) == 0xe0 {
            w += 14.2 * sc;
            i += 3;
        } else {
            w += 15.5 * sc;
            i += 4;
        }
        if i > text.len { i = text.len; }
    }
    if w > max_w { max_w = w; }
    max_w = ceil(max_w);
    if max_w < 44 { max_w = 44; }
    if max_w > 420 { max_w = 420; }
    return max_w;
}

fn is_fenced_code(text: const u8[:]) -> bool {
    let t = trim(text);
    return t.len >= 6 && starts_with(t, "```") && ends_with(t, "```");
}

fn find_fenced_code(text: const u8[:], start_out: i64&, end_out: i64&) -> bool {
    start_out = -1;
    end_out = -1;
    let open = find(text, "```");
    if open < 0 { return false; }
    let nl = find(text[open + 3..], "\n");
    if nl < 0 { return false; }
    let body_start = open + 3 + nl + 1;
    if body_start > text.len { return false; }
    let close_rel = find(text[body_start..], "```");
    if close_rel < 0 { return false; }
    start_out = open;
    end_out = body_start + close_rel + 3;
    return true;
}

fn render_code_block(bc: kgpui::Elements&, bp2: i64, msg_idx: i64, card_id: i64, fenced: const u8[:],
                     limit: f32, fsc: f32, zh: bool, st: const chat_state::KChatState&,
                     p: const theme::Palette&, dpi: f32, cb_act: i64) {
    let code_body = strip_code_fence(fenced);
    var code_lang: u8[>..] = [];
    code_fence_lang(fenced, code_lang);
    let cw = bubble_width(code_body, 12.5 * fsc, true) + 36.0;
    let cb_min: f32 = if limit < 248.0 { limit } else { 248.0 };
    let cb_div = kgpui::div(card_id).w(dp(if cw > limit { limit } else if cw < cb_min { cb_min } else { cw }, dpi))
        .column(0).rounded(dp(8, dpi)).overflow_hidden()
        .bg(kgpui::rgba(theme::code_bg(p.dark))).outline(kgpui::rgba(p.line_strong), dp(1, dpi));
    let _ = bc.container(bp2, if cb_act > 0 { cb_div.on_click(cb_act) } else { cb_div }, "CodeBlock") { cb, cbp =>
        let _ = cb.container(cbp, kgpui::div(25400000 + msg_idx).row(0).items_center().w_full().h(dp(28, dpi)).px(dp(10, dpi))
            .bg(kgpui::rgba(if p.dark { theme::hex(0x1c1c21) } else { theme::hex(0xe8e8ed) })), "CodeHead") { ch2, chp2 =>
            let _ = ch2.child(chp2, kgpui::div(25450000 + msg_idx).flex_1().h(dp(16, dpi)).text_left().foreground(p.ink, dp(10.5, dpi)).font_weight(600).font_mono(), code_lang[..]);
            let _ = ch2.child(chp2, kgpui::div(25500000 + msg_idx).w(dp(44, dpi)).h(dp(20, dpi)).rounded(dp(5, dpi))
                .hover(kgpui::rgba(p.hover)).foreground(theme::accent_ink(st.accent, p.dark), dp(11, dpi)).font_weight(500)
                .on_click(ACT_COPY_BASE + msg_idx), theme::tr(zh, "Copy", "复制"));
        };
        let _ = cb.child(cbp, kgpui::div(25490000 + msg_idx).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
        let _ = cb.container(cbp, kgpui::div(25600000 + msg_idx).column(dp(2, dpi)).items_start().w_full().padding(dp(12, dpi), dp(10, dpi)).font_mono(), "CodeLines") { cl, clp =>
            let syn_lang = syntax::lang_id(code_lang[..]);
            var syn_state = syntax::LexState { .. };
            var syn_spans:   kgpui::TextHighlight[>..] = [];
            var ls:          i64                       = 0;
            var ln_idx:      i64                       = 0;
            var extra_lines: i64                       = 0;
            while ls <= code_body.len {
                var le = ls;
                while le < code_body.len && code_body[le] != '\n' { le += 1; }
                if ln_idx < 24 {
                    var disp_ln: u8[>..] = [];
                    var k = ls;
                    var lead = true;
                    while k < le {
                        let ch_b = code_body[k];
                        if ch_b == '\r' { k += 1; continue; }
                        if lead && ch_b == ' ' {
                            disp_ln.push(0xc2); disp_ln.push(0xa0);
                        } else {
                            lead = false;
                            disp_ln.push(ch_b);
                        }
                        k += 1;
                    }
                    if disp_ln.len == 0 { disp_ln.push(0xc2); disp_ln.push(0xa0); }
                    syntax::highlight_line(disp_ln[..], syn_lang, p.dark, syn_state, syn_spans);
                    let ln_el = cl.child(clp, kgpui::div(25610000 + msg_idx * 32 + ln_idx).w_full().min_h(dp(17 * fsc, dpi))
                        .text_left().whitespace_normal().foreground(theme::code_ink(p.dark), dp(12.5 * fsc, dpi)), disp_ln[..]);
                    if syn_spans.len > 0 && kgpui::valid_highlights(disp_ln[..], syn_spans[..]) {
                        let _ = cl.styled_text(ln_el, syn_spans[..]);
                    }
                    ln_idx += 1;
                } else {
                    extra_lines += 1;
                }
                if le >= code_body.len { break; }
                ls = le + 1;
            }
            if extra_lines > 0 {
                let _ = cl.child(clp, kgpui::div(25610000 + msg_idx * 32 + 25).w_full().h(dp(18, dpi)).pt(dp(2, dpi))
                    .text_left().foreground(p.faint, dp(11, dpi)),
                    str("… ", theme::tr(zh, "+", "还有 "), extra_lines, theme::tr(zh, " more lines (Copy for full)", " 行（点击复制查看完整代码）")));
            }
        };
    };
}

fn code_fence_lang(text: const u8[:], out: u8[>..]&) {
    out.clear();
    let t = trim(text);
    if t.len < 6 || !starts_with(t, "```") { out.append("CODE"); return; }
    var s: i64 = 3;
    while s < t.len - 3 && t[s] == ' ' { s += 1; }
    var e = s;
    while e < t.len - 3 && t[e] != '\n' && t[e] != '\r' && t[e] != ' ' && e - s < 16 { e += 1; }
    if e > s {
        for b in t[s..e] {
            if b >= 'a' && b <= 'z' { out.push(b - 32); } else { out.push(b); }
        }
    } else {
        out.append("CODE");
    }
}

fn strip_code_fence(text: const u8[:]) -> const u8[:] {
    let t = trim(text);
    if t.len < 6 || !starts_with(t, "```") || !ends_with(t, "```") { return t; }
    var s: i64 = 3;
    while s < t.len - 3 && t[s] != '\n' { s += 1; }
    if s < t.len - 3 && t[s] == '\n' { s += 1; }
    var e = t.len - 3;
    while e > s && (t[e - 1] == '\n' || t[e - 1] == '\r') { e -= 1; }
    return t[s..e];
}

fn is_cjk_punct_at(s: const u8[:], pos: i64) -> bool {
    if pos + 3 > s.len { return false; }
    let b0 = s[pos];
    let b1 = s[pos + 1];
    let b2 = s[pos + 2];
    // CJK Symbols & Punctuation (U+3000..U+301F: space, 、 。 《 》 【 】 etc.)
    if b0 == 0xe3 && b1 == 0x80 && b2 >= 0x80 && b2 <= 0x9f { return true; }
    // General Punctuation (U+2014..U+2026: — ‘ ’ “ ” …)
    if b0 == 0xe2 && b1 == 0x80 && b2 >= 0x94 && b2 <= 0xa6 { return true; }
    // Fullwidth ASCII punctuation (！ " # ... ， . / ： ； < = > ？ （ ）)
    if b0 == 0xef && b1 == 0xbc && (b2 == 0x81 || b2 == 0x88 || b2 == 0x89 || b2 == 0x8c || b2 == 0x8e || b2 == 0x9a || b2 == 0x9b || b2 == 0x9f) { return true; }
    if b0 == 0xef && b1 == 0xbd && (b2 == 0x9b || b2 == 0x9d || b2 == 0x9e) { return true; }
    return false;
}

fn is_mention_prefix(raw: const u8[:], pos: i64) -> bool {
    if pos == 0 { return true; }
    let prev = raw[pos - 1];
    return prev <= 32 || prev == '(' || prev == '[' || prev == '{' || prev == '"' || prev == '\'' ||
           prev == ',' || prev == ':' || prev == ';' || prev >= 0x80;
}

fn is_mention_stop_byte(b: u8) -> bool {
    return b <= 32 || b == ',' || b == '.' || b == ':' || b == ';' || b == '!' || b == '?' ||
           b == '(' || b == ')' || b == '[' || b == ']' || b == '{' || b == '}' ||
           b == '<' || b == '>' || b == '"' || b == '\'' || b == '/' || b == '\\' ||
           b == '|' || b == '`' || b == '@' || b == '*' || b == '~';
}

fn mention_token_end(raw: const u8[:], pos: i64, members: const api_client::UserItem[:] = []) -> i64 {
    if pos >= raw.len || raw[pos] != '@' { return pos; }
    let rest = raw[pos + 1..];
    // Prefer exact longest match against known group member names (supports spaces in names)
    var best: i64 = 0;
    for u in members {
        if u.display_name.len > best && starts_with(rest, u.display_name[..]) {
            let after = pos + 1 + u.display_name.len;
            if after == raw.len || is_mention_stop_byte(raw[after]) || is_cjk_punct_at(raw, after) {
                best = u.display_name.len;
            }
        }
        if u.nickname.len > best && starts_with(rest, u.nickname[..]) {
            let after = pos + 1 + u.nickname.len;
            if after == raw.len || is_mention_stop_byte(raw[after]) || is_cjk_punct_at(raw, after) {
                best = u.nickname.len;
            }
        }
    }
    if best > 0 { return pos + 1 + best; }
    if starts_with(rest, "所有人") {
        let after = pos + 1 + 9;
        if after == raw.len || is_mention_stop_byte(raw[after]) || is_cjk_punct_at(raw, after) {
            return after;
        }
    }
    var e = pos + 1;
    while e < raw.len && e - pos < 48 {
        if is_mention_stop_byte(raw[e]) || is_cjk_punct_at(raw, e) { break; }
        e = kgpui::next_grapheme(raw, e);
    }
    return e;
}

fn is_priority_mention(name: const u8[:], my_nick: const u8[:], my_group_nick: const u8[:]) -> bool {
    if name == "所有人" || name == "all" || name == "All" || name == "ALL" { return true; }
    if my_group_nick.len > 0 && name == my_group_nick { return true; }
    if my_nick.len > 0 && name == my_nick { return true; }
    return false;
}

fn url_token_end(raw: const u8[:], pos: i64) -> i64 {
    var e = pos;
    while e < raw.len && raw[e] > 32 && raw[e] != '"' && raw[e] != '<' && raw[e] != '>' && !is_cjk_punct_at(raw, e) {
        e = kgpui::next_grapheme(raw, e);
    }
    while e > pos {
        let last = raw[e - 1];
        if last == '.' || last == ',' || last == ';' || last == ':' || last == '!' || last == '?' ||
           last == ')' || last == ']' || last == '}' || last == '\'' {
            e -= 1;
        } else {
            break;
        }
    }
    return e;
}

fn is_emoji_only_msg(raw: const u8[:]) -> bool {
    let t = trim(raw);
    if t.len == 0 { return false; }
    var pos: i64 = 0;
    var cnt: i64 = 0;
    while pos < t.len {
        if t[pos] == ' ' || t[pos] == '\t' || t[pos] == '\r' || t[pos] == '\n' { pos += 1; continue; }
        if t[pos] != 0xe2 && t[pos] != 0xf0 { return false; }
        let end = kgpui::next_grapheme(t, pos);
        if emoji::index_of(t[pos..end]) < 0 { return false; }
        cnt += 1;
        if cnt > 3 { return false; }
        pos = end;
    }
    return cnt >= 1;
}

fn is_space_byte(b: u8) -> bool {
    return b == ' ' || b == '\t' || b == '\r' || b == '\n';
}

fn is_emoji_trailing_punct(b: u8) -> bool {
    return b == '.' || b == ',' || b == '!' || b == '?' || b == ';' || b == ':' || b == ')' || b == ']' || b == '}';
}

// Link tags refer to source bytes, never to the text after Markdown formatting.
// The URL policy caps links at 512 bytes, so each 1024-wide slot is unambiguous.
fn note_link_tag(offset: i64, size: i64) -> i64
    ensures bounded: result >= 0 && result < NOTE_TAG_LIMIT
    ensures valid_source: result == 0 || (offset >= 0 && offset < release_info::MAX_NOTE_BYTES && size > 0 && size <= 512)
{
    if offset < 0 || offset >= release_info::MAX_NOTE_BYTES || size <= 0 || size > 512 { return 0; }
    return offset * 1024 + size;
}

fn note_url_allowed(url: const u8[:]) -> bool {
    if !link_preview::is_previewable_url(url) { return false; }
    for b in url {
        if b == '\\' || b == '<' || b == '>' || b == '"' { return false; }
    }
    return true;
}

fn note_link(notes: const u8[:], tag: i64, out: u8[>..]&) -> bool {
    out.clear();
    if tag <= 0 || tag >= NOTE_TAG_LIMIT { return false; }
    let start = tag / 1024;
    let end = start + tag % 1024;
    if end > notes.len || !note_url_allowed(notes[start..end]) { return false; }
    out.append(notes[start..end]);
    return true;
}

// Render inline `code`, **bold**, ~~strikethrough~~, underlined URLs, per-user colored @mentions,
// spaced inline emojis, and muted (edited) metadata while collecting kgpui highlight spans.
fn format_message_display(raw: const u8[:], outgoing: bool, accent: i32, p: const theme::Palette&,
                          out:           u8[>..]&, spans: kgpui::TextHighlight[>..]&,
                          my_nick:       const u8[:] = "", my_group_nick: const u8[:] = "",
                          edited_suffix: const u8[:] = "", members: const api_client::UserItem[:] = [],
                          note_offset: i64 = -1) {
    out.clear();
    spans.clear();
    var has_rich = note_offset >= 0;
    if !has_rich {
        for b in raw {
            if b == '`' || b == '*' || b == '~' || b == '@' || b == ':' || b == 0xe2 || b == 0xf0 {
                has_rich = true;
                break;
            }
        }
    }
    if !has_rich {
        out.append(raw);
        if edited_suffix.len > 0 {
            let es = out.len;
            out.append(edited_suffix);
            let edit_fg = if outgoing { mix_color(p.on_primary, p.primary, 0.36) } else { p.faint };
            spans.push(kgpui::TextHighlight { es, out.len, kgpui::HighlightStyle {
                has_color: true, color: edit_fg,
                ..
            } });
        }
        return;
    }
    let code_bg_c = if outgoing { theme::hex(0x000000) } else { theme::code_bg(p.dark) };
    let code_bg_a: f32 = if outgoing { if p.dark && accent == theme::ACCENT_NEUTRAL { 0.12 } else { 0.24 } } else { 0.92 };
    let code_fg_c = if outgoing { p.on_primary } else { theme::code_ink(p.dark) };
    let url_fg = if outgoing { p.on_primary } else { theme::accent_ink(accent, p.dark) };
    let bold_fg = if outgoing { p.on_primary } else { p.strong };
    let strike_fg = if outgoing { mix_color(p.on_primary, p.primary, 0.30) } else { p.faint };
    let max_spans: i64 = 32;
    var pos: i64 = 0;
    while pos < raw.len {
        if note_offset >= 0 && raw[pos] == '[' {
            var split = pos + 1;
            while split < raw.len && raw[split] != ']' && raw[split] != '[' { split += 1; }
            if split > pos + 1 && split + 1 < raw.len && raw[split] == ']' && raw[split + 1] == '(' {
                let start = split + 2;
                var end = start;
                var depth: i64 = 1;
                while end < raw.len {
                    if raw[end] == '(' { depth += 1; }
                    if raw[end] == ')' { depth -= 1; if depth == 0 { break; } }
                    end += 1;
                }
                if end < raw.len {
                    let begin = out.len;
                    out.append(raw[pos + 1..split]);
                    if spans.len < max_spans && note_url_allowed(raw[start..end]) {
                        spans.push(kgpui::TextHighlight { begin, out.len, kgpui::HighlightStyle {
                            has_color: true, color: url_fg, underline: true,
                            tag:       note_link_tag(note_offset + start, end - start), ..
                        } });
                    }
                    pos = end + 1;
                    continue;
                }
            }
        }
        if raw[pos] == '`' && spans.len < max_spans {
            let rel = find(raw[pos + 1..], "`");
            if rel > 0 && find(raw[pos + 1..pos + 1 + rel], "\n") < 0 {
                let s = out.len;
                out.push(0xc2); out.push(0xa0);
                out.append(raw[pos + 1..pos + 1 + rel]);
                out.push(0xc2); out.push(0xa0);
                let e = out.len;
                spans.push(kgpui::TextHighlight { s, e, kgpui::HighlightStyle {
                    has_color:      true, color: code_fg_c,
                    has_background: true, background: code_bg_c, bg_alpha: code_bg_a,
                    mono:           true,
                    ..
                } });
                pos = pos + 1 + rel + 1;
                continue;
            }
        }
        if pos + 4 < raw.len && raw[pos] == '*' && raw[pos + 1] == '*' && raw[pos + 2] != ' ' && spans.len < max_spans {
            let rel = find(raw[pos + 2..], "**");
            if rel > 0 && raw[pos + 2 + rel - 1] != ' ' && find(raw[pos + 2..pos + 2 + rel], "\n") < 0 {
                let s = out.len;
                out.append(raw[pos + 2..pos + 2 + rel]);
                let e = out.len;
                spans.push(kgpui::TextHighlight { s, e, kgpui::HighlightStyle {
                    has_color: true, color: bold_fg,
                    weight:    700,
                    ..
                } });
                pos = pos + 2 + rel + 2;
                continue;
            }
        }
        if pos + 4 < raw.len && raw[pos] == '~' && raw[pos + 1] == '~' && raw[pos + 2] != ' ' && spans.len < max_spans {
            let rel = find(raw[pos + 2..], "~~");
            if rel > 0 && raw[pos + 2 + rel - 1] != ' ' && find(raw[pos + 2..pos + 2 + rel], "\n") < 0 {
                let s = out.len;
                out.append(raw[pos + 2..pos + 2 + rel]);
                let e = out.len;
                spans.push(kgpui::TextHighlight { s, e, kgpui::HighlightStyle {
                    has_color:     true, color: strike_fg,
                    strikethrough: true,
                    ..
                } });
                pos = pos + 2 + rel + 2;
                continue;
            }
        }
        if spans.len < max_spans && raw[pos] == 'h' && (starts_with(raw[pos..], "https://") || starts_with(raw[pos..], "http://")) {
            let e = url_token_end(raw, pos);
            if e > pos + 8 && (note_offset < 0 || note_url_allowed(raw[pos..e])) {
                let s_out = out.len;
                out.append(raw[pos..e]);
                spans.push(kgpui::TextHighlight { s_out, out.len, kgpui::HighlightStyle {
                    has_color: true, color: url_fg,
                    underline: true,
                    tag:       if note_offset >= 0 { note_link_tag(note_offset + pos, e - pos) } else { 0 },
                    ..
                } });
                pos = e;
                continue;
            }
        }
        if spans.len < max_spans && raw[pos] == '@' && is_mention_prefix(raw, pos) {
            let e = mention_token_end(raw, pos, members);
            if e > pos + 1 {
                let mname = raw[pos + 1..e];
                let prio = is_priority_mention(mname, my_nick, my_group_nick);
                let m_fg, m_bg, m_ba = theme::mention_style_colors(mname, prio, p.dark, outgoing, accent);
                let s_out = out.len;
                out.push(0xc2); out.push(0xa0);
                out.append(raw[pos..e]);
                out.push(0xc2); out.push(0xa0);
                spans.push(kgpui::TextHighlight { s_out, out.len, kgpui::HighlightStyle {
                    has_color:      true, color: m_fg,
                    has_background: true, background: m_bg, bg_alpha: m_ba,
                    weight:         600,
                    ..
                } });
                pos = e;
                continue;
            }
        }
        if raw[pos] == 0xe2 || raw[pos] == 0xf0 {
            let e_end = kgpui::next_grapheme(raw, pos);
            if emoji::index_of(raw[pos..e_end]) >= 0 {
                if out.len > 0 && !is_space_byte(out[out.len - 1]) {
                    out.push(' ');
                }
                out.append(raw[pos..e_end]);
                if e_end < raw.len && !is_space_byte(raw[e_end]) && !is_emoji_trailing_punct(raw[e_end]) {
                    let next_e = kgpui::next_grapheme(raw, e_end);
                    if emoji::index_of(raw[e_end..next_e]) < 0 {
                        out.push(' ');
                    }
                }
                pos = e_end;
                continue;
            }
        }
        out.push(raw[pos]);
        pos += 1;
    }
    if edited_suffix.len > 0 && spans.len < max_spans {
        let es = out.len;
        out.append(edited_suffix);
        let edit_fg = if outgoing { mix_color(p.on_primary, p.primary, 0.36) } else { p.faint };
        spans.push(kgpui::TextHighlight { es, out.len, kgpui::HighlightStyle {
            has_color: true, color: edit_fg,
            ..
        } });
    }
}

fn collect_draft_mention_spans(draft: const u8[:], my_nick: const u8[:], my_group_nick: const u8[:],
                               members: const api_client::UserItem[:], p: const theme::Palette&,
                               accent: i32, spans: kgpui::TextHighlight[>..]&) {
    if find(draft, "@") < 0 { return; }
    var pos: i64 = 0;
    while pos < draft.len && spans.len < 24 {
        if draft[pos] == '@' && is_mention_prefix(draft, pos) {
            let e = mention_token_end(draft, pos, members);
            if e > pos + 1 {
                let mname = draft[pos + 1..e];
                let prio = is_priority_mention(mname, my_nick, my_group_nick);
                let m_fg = if prio { if p.dark { theme::hex(0xfbbf24) } else { theme::hex(0xb45309) } } else { theme::accent_ink(accent, p.dark) };
                let m_bg = if prio { theme::hex(0xf59e0b) } else { p.primary };
                let m_ba: f32 = if p.dark { 0.18 } else { 0.12 };
                spans.push(kgpui::TextHighlight { pos, e, kgpui::HighlightStyle {
                    has_color:      true, color: m_fg,
                    has_background: true, background: m_bg, bg_alpha: m_ba,
                    weight:         600,
                    ..
                } });
                pos = e;
                continue;
            }
        }
        pos = kgpui::next_grapheme(draft, pos);
    }
}

fn first_url_span(text: const u8[:], start_out: i64&, end_out: i64&) -> bool {
    start_out = -1;
    end_out = -1;
    var s = find(text, "https://");
    let h = find(text, "http://");
    if s < 0 || (h >= 0 && h < s) { s = h; }
    if s < 0 { return false; }
    let e = url_token_end(text, s);
    if e <= s + 8 { return false; }
    start_out = s;
    end_out = e;
    return true;
}

fn canonical_reaction_key(glyph: const u8[:]) -> const u8[:] {
    if glyph == "👍" { return "+1"; }
    if glyph == "❤" || glyph == "❤️" { return "heart"; }
    if glyph == "😂" { return "joy"; }
    if glyph == "🎉" { return "tada"; }
    return glyph;
}

fn reaction_glyph(key: const u8[:]) -> const u8[:] {
    if key == "+1" { return "👍"; }
    if key == "heart" { return "❤️"; }
    if key == "joy" { return "😂"; }
    if key == "tada" { return "🎉"; }
    if key.len > 0 { return key; }
    return "👍";
}

fn msg_hover_toolbar(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                     m: const chat_state::ChatMessage&, i: i64, can_tr: bool, tr_active: bool,
                     p: const theme::Palette&, dpi: f32) {
    let zh = st.zh;
    let bar_bg = if p.dark { theme::hex(0x22232b) } else { theme::hex(0xffffff) };
    let bar_hv = if p.dark { theme::hex(0x2e303b) } else { p.hover };
    let bar_rim = if p.dark { theme::hex(0x363844) } else { p.line_strong };
    let sep_c = if p.dark { theme::hex(0x30323d) } else { p.line };
    let liked = user_reacted_key(st, m.msg_id[..], "+1");
    let _ = ui.container(parent, kgpui::div(21560000 + i).row(0).items_center().h(dp(28, dpi)).flex_none()
        .rounded(dp(8, dpi)).overflow_hidden().bg(kgpui::rgba(bar_bg))
        .outline(kgpui::rgba(bar_rim), dp(1, dpi)), "MsgHoverBar") { hb, hbp =>
        // 1) Quick Thumbs-Up
        let _ = hb.container(hbp, paint_ghost(kgpui::div(21570000 + i).w(dp(28, dpi)).h(dp(26, dpi)).flex_none()
            .row(0).items_center().justify_center(), bar_hv, p.chip)
            .on_click(ACT_REACT_ALT_BASE + i * 4), "HovLike") { b, bp =>
            let _ = b.child(bp, kgpui::div(icon_slot_id(937, if liked { IC_TINT_ACCENT } else { IC_TINT_MUTED }, 70))
                .w(dp(14, dpi)).h(dp(14, dpi)).flex_none(), "", theme::tr(zh, "Like", "点赞"));
        };
        let _ = hb.child(hbp, kgpui::div(21561000 + i).w(dp(1, dpi)).h(dp(14, dpi)).flex_none().bg(kgpui::rgba(sep_c)), "");
        // 2) Full Searchable Emoji Reaction Picker
        let _ = hb.container(hbp, paint_ghost(kgpui::div(21575000 + i).w(dp(28, dpi)).h(dp(26, dpi)).flex_none()
            .row(0).items_center().justify_center(), bar_hv, p.chip)
            .on_click(ACT_REACT_MORE_BASE + i), "HovEmoji") { b, bp =>
            let _ = b.child(bp, kgpui::div(icon_slot_id(934, IC_TINT_MUTED, 71))
                .w(dp(14, dpi)).h(dp(14, dpi)).flex_none(), "", theme::tr(zh, "Add reaction", "添加表情回应"));
        };
        let _ = hb.child(hbp, kgpui::div(21562000 + i).w(dp(1, dpi)).h(dp(14, dpi)).flex_none().bg(kgpui::rgba(sep_c)), "");
        // 3) Quote / Reply
        let _ = hb.container(hbp, paint_ghost(kgpui::div(21580000 + i).w(dp(28, dpi)).h(dp(26, dpi)).flex_none()
            .row(0).items_center().justify_center(), bar_hv, p.chip)
            .on_click(ACT_MSG_REPLY_BASE + i), "HovReply") { b, bp =>
            let _ = b.child(bp, kgpui::div(icon_slot_id(910, IC_TINT_MUTED, 72))
                .w(dp(14, dpi)).h(dp(14, dpi)).flex_none(), "", theme::tr(zh, "Quote", "引用回复"));
        };
        let _ = hb.child(hbp, kgpui::div(21563000 + i).w(dp(1, dpi)).h(dp(14, dpi)).flex_none().bg(kgpui::rgba(sep_c)), "");
        // 4) Forward
        let _ = hb.container(hbp, paint_ghost(kgpui::div(21585000 + i).w(dp(28, dpi)).h(dp(26, dpi)).flex_none()
            .row(0).items_center().justify_center(), bar_hv, p.chip)
            .on_click(ACT_MSG_FWD_BASE + i), "HovFwd") { b, bp =>
            let _ = b.child(bp, kgpui::div(icon_slot_id(911, IC_TINT_MUTED, 73))
                .w(dp(14, dpi)).h(dp(14, dpi)).flex_none(), "", theme::tr(zh, "Forward", "转发"));
        };
        if can_tr {
            let _ = hb.child(hbp, kgpui::div(21564000 + i).w(dp(1, dpi)).h(dp(14, dpi)).flex_none().bg(kgpui::rgba(sep_c)), "");
            let tr_tip = if tr_active { theme::tr(zh, "Hide translation", "收起译文") } else { theme::tr(zh, "Translate", "翻译") };
            let _ = hb.child(hbp, paint_ghost(kgpui::div(21600000 + i).w(dp(28, dpi)).h(dp(26, dpi)).flex_none(), bar_hv, p.chip)
                .on_click(ACT_MSG_TRANSLATE_BASE + i), "", tr_tip);
        }
        let _ = hb.child(hbp, kgpui::div(21565000 + i).w(dp(1, dpi)).h(dp(14, dpi)).flex_none().bg(kgpui::rgba(sep_c)), "");
        // 5) More actions (···) -> opens full message menu
        let _ = hb.container(hbp, paint_ghost(kgpui::div(21590000 + i).w(dp(28, dpi)).h(dp(26, dpi)).flex_none()
            .row(0).items_center().justify_center(), bar_hv, p.chip)
            .on_click(ACT_MENU_BASE + i), "HovMore") { b, bp =>
            let _ = b.child(bp, kgpui::div(icon_slot_id(936, IC_TINT_MUTED, 74))
                .w(dp(14, dpi)).h(dp(14, dpi)).flex_none(), "", theme::tr(zh, "More", "更多操作"));
        };
    };
}

fn collect_msg_reactions(st: const chat_state::KChatState&, msg_id: const u8[:],
                         keys_out: u8[..32][>..]&, cnts_out: i64[>..]&, mine_out: bool[>..]&) {
    keys_out.clear();
    cnts_out.clear();
    mine_out.clear();
    if msg_id.len == 0 { return; }
    for rr in st.reactions {
        if rr.msg_id[..] != msg_id || rr.emoji.len == 0 { continue; }
        var pos: i64 = -1;
        for k in keys_out.len {
            if keys_out[k][..] == rr.emoji[..] { pos = k; break; }
        }
        if pos < 0 {
            if keys_out.len >= 16 { continue; }
            pos = keys_out.len;
            var ek: u8[..32] = "";
            let n = if rr.emoji.len > 32 { 32 } else { rr.emoji.len };
            ek.append(rr.emoji[..n]);
            keys_out.push(ek);
            cnts_out.push(0);
            mine_out.push(false);
        }
        cnts_out[pos] += 1;
        if rr.user_id[..] == st.session.user_id[..] { mine_out[pos] = true; }
    }
}

fn reaction_count_key(st: const chat_state::KChatState&, msg_id: const u8[:], key: const u8[:]) -> i64 {
    if msg_id.len == 0 { return 0; }
    var n: i64 = 0;
    for r in st.reactions {
        if r.msg_id[..] == msg_id && r.emoji[..] == key { n += 1; }
    }
    return n;
}

fn user_reacted_key(st: const chat_state::KChatState&, msg_id: const u8[:], key: const u8[:]) -> bool {
    if msg_id.len == 0 { return false; }
    for r in st.reactions {
        if r.msg_id[..] == msg_id && r.emoji[..] == key && r.user_id[..] == st.session.user_id[..] { return true; }
    }
    return false;
}

fn bubble_el(id: i64, outgoing: bool, text: const u8[:], limit: f32, p: const theme::Palette&, dpi: f32, size: f32 = 14.0) -> kgpui::Element {
    let fill = if outgoing { p.primary } else { p.bubble_in };
    let fg = if outgoing { p.on_primary } else { p.ink };
    return kgpui::div(id)
        .min_h(dp(37, dpi))
        .w(dp(bubble_width(text, size), dpi))
        .max_w(dp(limit, dpi))
        .px(dp(12, dpi))
        .py(dp(8, dpi))
        .rounded(dp(8, dpi))
        .text_left()
        .whitespace_normal()
        .bg(kgpui::rgba(fill))
        .foreground(fg, dp(size, dpi));
}

fn visible_conversation(st: const chat_state::KChatState&, i: i64) -> bool {
    let c = st.conversations[i];
    if st.conv_filter == chat_state::FILTER_UNREAD && c.unread_count <= 0 && !c.unread_tag { return false; }
    if st.conv_filter == chat_state::FILTER_GROUPS && c.channel_type != 2 { return false; }
    if st.conv_filter == chat_state::FILTER_PINNED && !c.is_top { return false; }
    let q = trim(st.in_search[..]);
    if matches_query(c.title[..], q) || matches_query(c.target_id[..], q) { return true; }
    if c.channel_type != 1 { return false; }
    let idx = chat_state::friend_index(st, c.target_id[..]);
    return idx >= 0 && (matches_query(st.friends[idx].nickname[..], q) || matches_query(st.friends[idx].account[..], q));
}

fn matches_query(value: const u8[:], query: const u8[:]) -> bool {
    if query.len == 0 { return true; }
    if query.len > value.len { return false; }
    var haystack: u8[..128] = "";
    var needle:   u8[..128] = "";
    chat_state::set128(haystack, value);
    chat_state::set128(needle, query);
    to_lower(haystack[..]);
    to_lower(needle[..]);
    return find(haystack[..], needle[..]) >= 0;
}

fn directory_name(st: const chat_state::KChatState&, groups: bool, i: i64) -> const u8[:] {
    if groups { return st.groups[i].group_name[..]; }
    if st.friends[i].display_name.len > 0 { return st.friends[i].display_name[..]; }
    if st.friends[i].nickname.len > 0 { return st.friends[i].nickname[..]; }
    return st.friends[i].user_id[..];
}

fn directory_match(st: const chat_state::KChatState&, groups: bool, i: i64, q: const u8[:]) -> bool {
    if matches_query(directory_name(st, groups, i), q) { return true; }
    if groups { return matches_query(st.groups[i].group_id[..], q); }
    return matches_query(st.friends[i].user_id[..], q) || matches_query(st.friends[i].nickname[..], q) ||
           matches_query(st.friends[i].account[..], q);
}

// A directory hit starts a chat only on activation. Keep recent chats first and
// distinguish a group from a person even if their identifiers coincide.
fn extra_matches(st: const chat_state::KChatState&, groups: bool, hits: i64[>..]&) {
    hits.clear();
    let q = trim(st.in_search[..]);
    if q.len == 0 || (st.conv_filter != chat_state::FILTER_ALL &&
       !(groups && st.conv_filter == chat_state::FILTER_GROUPS)) { return; }
    let count = if groups { st.groups.len } else { st.friends.len };
    for i in count {
        if !directory_match(st, groups, i, q) { continue; }
        let id = if groups { st.groups[i].group_id[..] } else { st.friends[i].user_id[..] };
        var listed = false;
        for c in st.conversations {
            if c.channel_type == (if groups { 2 } else { 1 }) && c.target_id[..] == id { listed = true; break; }
        }
        if !listed { hits.push(i); }
    }
}

// Resolve by channel and target on every key press. Incoming messages
// reorder recent chats. History hits have a separate activation action.
struct SearchRow {
    target:  u8[..128],
    channel: i32,
    history: bool,
    action:  i64,
    node:    i64,
}

fn search_rows(st: const chat_state::KChatState&, rows: SearchRow[>..]&) {
    for i in st.conversations.len {
        if !visible_conversation(st, i) { continue; }
        let c = st.conversations[i];
        rows.push(SearchRow { c.target_id, c.channel_type, false, ACT_SELECT_CONV_BASE + i, 1000000000 + 10 * i });
    }
    var hits: i64[>..] = [];
    extra_matches(st, false, hits);
    for i in hits { rows.push(SearchRow { st.friends[i].user_id, 1, false, ACT_FRIEND_CHAT_BASE + i, 4100000008 + 8 * i }); }
    extra_matches(st, true, hits);
    for i in hits { rows.push(SearchRow { st.groups[i].group_id, 2, false, ACT_GROUP_OPEN_BASE + i, 4200000008 + 8 * i }); }
    if chat_state::lookup_current(st) {
        for i in st.lookup_hits.len {
            let hit = st.lookup_hits[i];
            rows.push(SearchRow { hit.conv_target, hit.channel_type, true, ACT_LOOKUP + i, 4300000008 + 8 * i });
        }
    }
}

fn search_selected(st: const chat_state::KChatState&, target: const u8[:], channel: i32, history: bool) -> bool {
    return st.search_target.len > 0 && st.search_channel == channel && st.search_history == history &&
        st.search_target[..] == target;
}

fn search_position(st: const chat_state::KChatState&, rows: const SearchRow[:]) -> i64 {
    for i in rows.len {
        let row = rows[i];
        if search_selected(st, row.target[..], row.channel, row.history) { return i; }
    }
    return -1;
}

fn move_search(st: chat_state::KChatState&, step: i64) -> bool {
    var rows: SearchRow[>..] = [];
    search_rows(st, rows);
    if rows.len == 0 { return false; }
    let pos = search_position(st, rows[..]);
    let next = if pos < 0 { if step < 0 { rows.len - 1 } else { 0 } } else { pos + step };
    if next < 0 || next >= rows.len { return false; }
    st.search_target = rows[next].target;
    st.search_channel = rows[next].channel;
    st.search_history = rows[next].history;
    st.search_reveal = true;
    return true;
}

fn first_chat_result(st: const chat_state::KChatState&) -> i64 {
    var rows: SearchRow[>..] = [];
    search_rows(st, rows);
    if rows.len == 0 { return 0; }
    if st.search_target.len == 0 { return rows[0].action; }
    let i = search_position(st, rows[..]);
    return if i >= 0 { rows[i].action } else { 0 };
}

fn lookup_title(st: const chat_state::KChatState&, hit: const chat_state::ChatMessage&) -> u8[..128] {
    for c in st.conversations {
        if c.channel_type == hit.channel_type && c.target_id[..] == hit.conv_target[..] { return c.title; }
    }
    let group = hit.channel_type == 2;
    let i = if group { chat_state::group_index(st, hit.conv_target[..]) } else { chat_state::friend_index(st, hit.conv_target[..]) };
    var title = hit.conv_target;
    if i >= 0 { chat_state::set128(title, directory_name(st, group, i)); }
    return title;
}

fn lookup_rows(list: kgpui::Elements&, lp: i64, st: const chat_state::KChatState&, p: const theme::Palette&, dpi: f32) -> i64 {
    if !chat_state::lookup_current(st) { return 0; }
    if st.lookup_error || st.lookup_due > 0 {
        let status = kgpui::div(4300000000).h(dp(42, dpi)).w_full().flex_none().px(dp(12, dpi)).text_left().foreground(p.muted, dp(12, dpi));
        let _ = list.child(lp, if st.lookup_error { status.on_click(ACT_LOOKUP_RETRY) } else { status },
            if st.lookup_error { theme::tr(st.zh, "Search failed. Retry", "聊天记录搜索失败，点击重试") } else { theme::tr(st.zh, "Searching…", "正在搜索聊天记录…") });
        return 1;
    }
    if st.lookup_hits.len == 0 { return 0; }
    let _ = list.child(lp, kgpui::div(4299999999).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(p.line)), "");
    let _ = list.child(lp, kgpui::div(4300000000).h(dp(32, dpi)).w_full().flex_none().text_left().px(dp(12, dpi))
        .foreground(p.muted, dp(12, dpi)), theme::tr(st.zh, "Chat history", "聊天记录"));
    for i in st.lookup_hits.len {
        let hit = st.lookup_hits[i];
        let title = lookup_title(st, hit);
        let base = 4300000008 + 8 * i;
        let _ = list.container(lp, kgpui::div(base).w_full().h(dp(62, dpi)).row(dp(10, dpi)).items_center().px(dp(12, dpi))
            .flex_none().bg(kgpui::rgba(if search_selected(st, hit.conv_target[..], hit.channel_type, true) { p.hover } else { p.sidebar }))
            .hover(kgpui::rgba(p.hover)).on_click(ACT_LOOKUP + i), "HistoryHit") { row, r =>
            if hit.channel_type != 2 || !group_avatar(row, r, st, hit.conv_target[..], base + 1, 6, 36, dpi) {
                var label: u8[>..] = [];
                avatar_label(title[..], label);
                let _ = row.child(r, avatar(base + 1, title[..], dpi, hit.conv_target[..]), label[..]);
            }
            let _ = row.container(r, kgpui::div(base + 2).column(dp(2, dpi)).flex_1(), "Match") { col, c =>
                let _ = col.child(c, kgpui::div(base + 3).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)), title[..]);
                var excerpt: u8[>..] = [];
                if hit.file_name.len > 0 { excerpt.append(hit.file_name[..]); }
                else { history_excerpt(hit, st.lookup_term[..], excerpt); }
                let text = col.child(c, kgpui::div(base + 4).h(dp(18, dpi)).w_full().text_left().truncate().foreground(p.muted, dp(12, dpi)), excerpt[..]);
                highlight_match(col, text, st.lookup_term[..], theme::accent_ink(st.accent, p.dark));
            };
            let _ = row.child(r, kgpui::div(base + 5).w(dp(16, dpi)).h(dp(24, dpi)).foreground(p.muted, dp(18, dpi)), "›");
        };
    }
    return st.lookup_hits.len;
}

fn directory_hits(list: kgpui::Elements&, lp: i64, st: const chat_state::KChatState&,
                  groups: bool, p: const theme::Palette&, dpi: f32) -> i64 {
    var hits: i64[>..] = [];
    extra_matches(st, groups, hits);
    if hits.len == 0 { return 0; }
    let q = trim(st.in_search[..]);
    let section: i64 = if groups { 4200000000 } else { 4100000000 };
    if groups {
        let _ = list.child(lp, kgpui::div(section - 1).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(p.line)), "");
    }
    let _ = list.child(lp, kgpui::div(section).h(dp(32, dpi)).w_full().flex_none().text_left()
        .px(dp(12, dpi)).foreground(p.muted, dp(12, dpi)),
        if groups { theme::tr(st.zh, "Groups", "群聊") } else { theme::tr(st.zh, "Contacts", "联系人") });
    for i in hits {
        let base = section + 8 + i * 8;
        let name = directory_name(st, groups, i);
        let title_text = if groups && st.groups[i].member_count > 0 { str(name, " (", st.groups[i].member_count, ")") } else { str(name) };
        let chosen = if groups { search_selected(st, st.groups[i].group_id[..], 2, false) }
            else { search_selected(st, st.friends[i].user_id[..], 1, false) };
        let action = if groups { ACT_GROUP_OPEN_BASE + i } else { ACT_FRIEND_CHAT_BASE + i };
        var initial: u8[>..] = [];
        avatar_label(name, initial);
        let _ = list.container(lp, paint_tone(kgpui::div(base).row(dp(10, dpi)).items_center().px(dp(12, dpi))
             .h(dp(56, dpi)).w_full().flex_none(), base, if chosen { p.hover } else { p.sidebar }, p.hover, p.chip).on_click(action), "DirectoryHit") { row, r =>
            if !groups || !group_avatar(row, r, st, st.groups[i].group_id[..], base + 1, 0, 36, dpi) {
                let _ = row.child(r, avatar(base + 1, name, dpi, if groups { st.groups[i].group_id[..] } else { st.friends[i].user_id[..] }), initial[..]);
            }
            let _ = row.container(r, kgpui::div(base + 2).column(dp(2, dpi)).justify_center().flex_1().h(dp(42, dpi)), "Match") { meta, m =>
                let hit_label = meta.child(m, kgpui::div(base + 3).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)), title_text[..]);
                highlight_match(meta, hit_label, q, theme::accent_ink(st.accent, p.dark));
                if !groups && !matches_query(name, q) {
                    let nick = st.friends[i].nickname[..];
                    let account = st.friends[i].account[..];
                    let detail = if matches_query(nick, q) { nick }
                        else if matches_query(account, q) { account } else { st.friends[i].user_id[..] };
                    let hit_label = meta.child(m, kgpui::div(base + 4).h(dp(18, dpi)).w_full().text_left().truncate().foreground(p.muted, dp(12, dpi)), detail);
                    highlight_match(meta, hit_label, q, theme::accent_ink(st.accent, p.dark));
                }
            };
            let _ = row.child(r, kgpui::div(base + 5).w(dp(16, dpi)).h(dp(24, dpi)).foreground(p.muted, dp(18, dpi)), "›");
        };
    }
    return hits.len;
}

fn glass_pill_btn(id: i64, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let fill = if p.dark { p.tray } else { theme::hex(0xffffff) };
    let hv = p.hover;
    let rim = p.line_strong;
    return paint_tone(kgpui::div(id).h(dp(34, dpi)).px(dp(14, dpi)).rounded(dp(8, dpi)), id, fill, hv, p.chip)
        .outline(kgpui::rgba(rim), dp(1, dpi))
        .foreground(p.ink, dp(12.5, dpi))
        .font_weight(500)
        .on_click(action);
}

fn empty_stage(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, p: const theme::Palette&, dpi: f32, label: const u8[:]) {
    let zh = st.zh;
    let _ = ui.container(parent, kgpui::div(2210).column(0).items_center().justify_center().flex_1().w_full().h_full()
        .bg(kgpui::rgba(p.card)), "EmptyChatStage") { es, esp =>
        let _ = es.child(esp, kgpui::div(221).w(dp(72, dpi)).h(dp(72, dpi)).flex_none(), "", label);
        let _ = es.child(esp, kgpui::div(22101).h(dp(14, dpi)).w_full().flex_none(), "");
        let _ = es.child(esp, kgpui::div(2211).h(dp(22, dpi)).w_full().flex_none()
            .foreground(p.strong, dp(14, dpi)).font_weight(600), "KChat");
        let _ = es.child(esp, kgpui::div(2212).h(dp(20, dpi)).w_full().flex_none()
            .foreground(p.faint, dp(12.5, dpi)),
            if st.conversations.len == 0 {
                theme::tr(zh, "Add a contact or start a group to begin.", "添加朋友或发起群聊开始交流。")
            } else {
                theme::tr(zh, "Select a conversation on the left.", "选择左侧会话继续交流。")
            });
        let _ = es.child(esp, kgpui::div(22102).h(dp(20, dpi)).w_full().flex_none(), "");
        let _ = es.container(esp, kgpui::div(2213).row(dp(10, dpi)).items_center().justify_center().h(dp(34, dpi)).flex_none(), "QuickActions") { qa, qap =>
            let _ = qa.child(qap, paint_tone(kgpui::div(2214).h(dp(34, dpi)).px(dp(16, dpi)).rounded(dp(8, dpi)), 2214, p.primary, p.primary_hover, p.primary_pressed)
                .foreground(p.on_primary, dp(12.5, dpi)).font_weight(600).on_click(ACT_ADD_CONTACT), theme::tr(zh, "Add contact", "添加朋友"));
            let _ = qa.child(qap, glass_pill_btn(2215, ACT_OPEN_CREATE_GRP, p, dpi), theme::tr(zh, "New group", "发起群聊"));
            let _ = qa.child(qap, glass_pill_btn(2217, ACT_OPEN_FAVORITES, p, dpi), theme::tr(zh, "Saved", "我的收藏"));
        };
    };
}

fn inside(box: kgpui::Rect, x: f32, y: f32) -> bool {
    return x >= box.x && y >= box.y && x < box.x + box.w && y < box.y + box.h;
}

fn dismiss_context(st: chat_state::KChatState&) {
    st.message_menu.clear();
    st.menu_target.clear();
    st.menu_x = -1;
    st.menu_y = -1;
    st.menu_above = false;
    st.profile_pop_open = false;
}

// Resolve the painted row before pumping socket events. Only stable IDs survive a resort.
fn context_at(st: chat_state::KChatState&, tree: const kgpui::Tree&, x: f32, y: f32, dpi: f32) -> bool {
    if st.nav != chat_state::NAV_CHATS || st.modal != chat_state::MODAL_NONE || st.faces_open || st.quick_open || st.screenshot_menu_open { return false; }
    for n in tree.nodes { if (n.id == 260 || n.id == 71000) && inside(n.bounds, x, y) { return false; } }
    let was_open = st.menu_target.len > 0 || st.message_menu.len > 0;
    dismiss_context(st);
    var list = false;
    var messages = false;
    var msg_anchor_y: f32 = -1;
    var anchor_above = false;
    for n in tree.nodes {
        if n.id == 212 { list = inside(n.bounds, x, y); }
        if n.id == 230 { messages = inside(n.bounds, x, y); }
        if list && n.id >= 1000000000 && (n.id - 1000000000) % 10 == 0 && inside(n.bounds, x, y) {
            let i = (n.id - 1000000000) / 10;
            if i >= st.conversations.len { break; }
            st.menu_target = st.conversations[i].target_id;
            st.menu_channel = st.conversations[i].channel_type;
            break;
        }
        if messages && n.id >= 100001 && (n.id - 100001) % 16 == 0 && inside(n.bounds, x, y) {
            let i = (n.id - 100001) / 16;
            if i >= st.messages.len || st.messages[i].is_recalled { break; }
            st.message_menu = st.messages[i].msg_id;
            let btop = n.bounds.y / dpi;
            let bbot = (n.bounds.y + n.bounds.h) / dpi;
            if btop >= 360.0 {
                msg_anchor_y = btop - 8.0;
                anchor_above = true;
            } else {
                msg_anchor_y = bbot + 8.0;
                anchor_above = false;
            }
            break;
        }
    }
    if st.menu_target.len == 0 && st.message_menu.len == 0 { return was_open; }
    st.menu_x = if st.rtl { x / dpi } else { x / dpi - RAIL_W };
    st.menu_y = if msg_anchor_y >= 0 { msg_anchor_y } else { y / dpi };
    st.menu_above = anchor_above;
    return true;
}

fn menu_item(id: i64, action: i64, p: const theme::Palette&, dpi: f32, danger: bool = false) -> kgpui::Element {
    let hv = if p.dark { theme::hex(0x27272d) } else { p.hover };
    return paint_ghost(kgpui::div(id).h(dp(30, dpi)).flex_none().w_full().rounded(dp(6, dpi)).text_left().px(dp(11, dpi)),
        hv, p.chip).foreground(if danger { p.danger } else { p.ink }, dp(13, dpi)).on_click(action);
}

fn screenshot_menu(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, sidebar: f32, p: const theme::Palette&, dpi: f32) {
    let w: f32 = if st.zh { 148.0 } else { 226.0 };
    let _ = ui.child(parent, kgpui::div(24802).absolute().inset(0.0).on_click(ACT_SCREENSHOT_CLOSE), "", "Dismiss");
    let _ = ui.container(parent, elevate_popover(kgpui::div(24803).absolute().bottom(dp(52, dpi)).left(dp(sidebar + 80.0, dpi))
        .column(dp(2, dpi)).padding(dp(5, dpi), dp(5, dpi)).w(dp(w, dpi)).h(dp(76, dpi)).rounded(dp(8, dpi))
        .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(popover_rim(p)), dp(1, dpi)).occlude(), p.dark, dpi), "ScreenshotMenu") { menu, mp =>
        for i in 2 {
            let hide = i == 1;
            let label = if hide { theme::tr(st.zh, "Capture with KChat hidden", "隐藏窗口截图") }
                else { theme::tr(st.zh, "Capture with KChat visible", "保留窗口截图") };
            let act = if hide { ACT_SCREENSHOT_HIDE } else { ACT_SCREENSHOT_KEEP };
            let _ = menu.container(mp, paint_ghost(kgpui::div(24804 + i).row(dp(6, dpi)).items_center()
                .h(dp(32, dpi)).w_full().px(dp(8, dpi)).rounded(dp(6, dpi)), p.hover, p.chip).on_click(act), "MenuItem") { row, rp =>
                let _ = row.child(rp, kgpui::div(24806 + i).w(dp(16, dpi)).h(dp(20, dpi)).foreground(p.primary, dp(14, dpi)),
                    if hide == st.screenshot_hide_window { "✓" } else { "" });
                let _ = row.child(rp, kgpui::div(24808 + i).flex_1().h(dp(20, dpi)).text_left().foreground(p.ink, dp(13, dpi)), label);
            };
        }
    };
}

fn menu_item_row(ui: kgpui::Elements&, parent: i64, id: i64, icon_slot_id: i64, action: i64,
                 label: const u8[:], p: const theme::Palette&, dpi: f32, danger: bool = false, h_dp: f32 = 30.0) {
    let hv = if p.dark { theme::hex(0x27272d) } else { p.hover };
    let _ = ui.container(parent,
        paint_ghost(kgpui::div(id).row(dp(9, dpi)).items_center().h(dp(h_dp, dpi)).flex_none().w_full().rounded(dp(6, dpi)).px(dp(10, dpi)),
            hv, p.chip).on_click(action), "MenuItem") { row, rp =>
        let _ = row.child(rp, kgpui::div(icon_slot_id).w(dp(15, dpi)).h(dp(15, dpi)).flex_none(), "");
        let _ = row.child(rp, kgpui::div(icon_slot_id + 4000).flex_1().h(dp(20, dpi)).text_left().truncate()
            .foreground(if danger { p.danger } else { p.ink }, dp(13, dpi)), label);
    };
}

fn context_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, width: f32, height: f32,
                 sidebar: f32, p: const theme::Palette&, dpi: f32) {
    let zh = st.zh;
    let ci = chat_state::menu_conversation(st);
    var i: i64 = -1;
    let active_row = ci >= 0 && st.has_active_conv && st.conversations[ci].target_id[..] == st.active_target[..] &&
                     st.conversations[ci].channel_type == st.active_ch_type;
    let can_pin_msg = st.active_ch_type != 2 || st.group_role >= 1;
    var rows: i64 = 5;
    if ci < 0 {
        if st.message_menu.len == 0 { return; }
        for j in st.messages.len {
            let m = st.messages[j];
            if m.msg_id[..] != st.message_menu[..] || m.is_recalled || m.channel_type != st.active_ch_type ||
               m.conv_target[..] != st.active_target[..] { continue; }
            i = j;
            rows = 5 + (if can_pin_msg { 1 } else { 0 });
            if m.msg_type[..] == message::MSG_TEXT {
                rows += 2;
                if m.is_send { rows += 1; }
            }
            if m.is_send { rows += 1; }
            break;
        }
        if i < 0 { return; }
    }
    let w:         f32 = if ci < 0 { if zh { 160 } else { 196 } } else { if zh { 168 } else { 202 } };
    let content_h: f32 = 10.0 + 30 * rows + (if ci < 0 { 70 } else { 9 });
    let h = if content_h + 12 > height { height - 12 } else { content_h };
    let px = if st.menu_x >= 0 { st.menu_x } else { sidebar + 78 };
    let py = if st.menu_y >= 0 { st.menu_y } else { height - 210 };
    let left = if px + w + 6 <= width { px } else { px - w };
    let top = if st.menu_above {
        if py >= h + 6 { py - h } else if py + h + 6 <= height { py } else { height - h - 6 }
    } else {
        if py + h + 6 <= height { py } else if py >= h + 6 { py - h } else { height - h - 6 }
    };
    let pop_a = motion::sample_popover_open(29100 + (if ci >= 0 { ci + 1 } else { i + 1000 }));
    let ml_x = if left < 6 { 6.0 } else { left };
    let ml_y = (if top < 6 { 6.0 } else { top }) - 6.0 * (1.0 - pop_a);
    let _ = ui.container(parent, elevate_popover(kgpui::div(29100).absolute().left(dp(ml_x, dpi))
        .top(dp(ml_y, dpi)).w(dp(w, dpi)).h(dp(h, dpi)).column(0).track_scroll().overflow_hidden()
        .padding(dp(5, dpi), dp(5, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(if p.dark { theme::hex(0x1b1b1f) } else { p.card }))
        .outline(kgpui::rgba(popover_rim(p)), dp(1, dpi)).opacity(pop_a).occlude(), p.dark, dpi), "ContextMenu") { menu, mp =>
        if ci >= 0 {
            let c = st.conversations[ci];
            menu_item_row(menu, mp, 29101, 90904, ACT_ROW_READ,
                if c.unread_count > 0 || c.unread_tag { theme::tr(zh, "Mark as read", "标为已读") } else { theme::tr(zh, "Mark as unread", "标为未读") }, p, dpi);
            menu_item_row(menu, mp, 29102, 90905, ACT_ROW_PIN,
                if c.is_top { theme::tr(zh, "Unpin chat", "取消置顶") } else { theme::tr(zh, "Pin chat", "置顶聊天") }, p, dpi);
            menu_item_row(menu, mp, 29103, 90906, ACT_ROW_MUTE,
                if c.undisturb { theme::tr(zh, "Unmute", "取消免打扰") } else { theme::tr(zh, "Mute notifications", "消息免打扰") }, p, dpi);
            menu_item_row(menu, mp, 29104, 90907, ACT_ROW_OPEN, theme::tr(zh, "Open chat", "打开会话"), p, dpi);
            let _ = menu.child(mp, kgpui::div(291049).w_full().h(dp(1, dpi)).my(dp(4, dpi)).bg(kgpui::rgba(p.line)), "");
            menu_item_row(menu, mp, 291050, 90908, if active_row { ACT_CONV_DEL } else { ACT_ROW_DELETE }, theme::tr(zh, "Delete chat", "删除会话"), p, dpi, true);
        } else {
            let m = st.messages[i];
            let base = 100000 + i * 16;
            var clock: u8[>..] = [];
            chat_state::format_time_short(m.msg_time, clock);
            let _ = menu.child(mp, kgpui::div(base + 5).w_full().h(dp(24, dpi)).flex_none().text_left().px(dp(10, dpi)).foreground(p.muted, dp(11, dpi)).font_mono(),
                str(clock[..], if m.is_send && m.is_read { theme::tr(zh, "  ·  Read", "  ·  已读") } else { "" }));
            let _ = menu.container(mp, kgpui::div(29105).row(dp(3, dpi)).items_center().justify_center().w_full().h(dp(34, dpi)).flex_none().px(dp(4, dpi)), "QuickReact") { qr, qrp =>
                for slot in 4 {
                    let key = if slot == 0 { "+1" } else if slot == 1 { "heart" } else if slot == 2 { "joy" } else { "tada" };
                    let reacted = user_reacted_key(st, m.msg_id[..], key);
                    let pop_slot_bg = if reacted { p.chip } else if p.dark { theme::hex(0x1b1b1f) } else { p.card };
                    let _ = qr.child(qrp, kgpui::div(29106 + slot).flex_1().h(dp(28, dpi)).rounded(dp(6, dpi))
                        .bg(kgpui::rgba(pop_slot_bg)).hover(kgpui::rgba(if p.dark { theme::hex(0x27272d) } else { p.hover }))
                        .foreground(p.ink, dp(15, dpi)).on_click(ACT_REACT_ALT_BASE + i * 4 + slot), reaction_glyph(key));
                }
                let _ = qr.container(qrp, kgpui::div(29119).w(dp(28, dpi)).h(dp(28, dpi)).flex_none().rounded(dp(6, dpi))
                    .row(0).items_center().justify_center()
                    .hover(kgpui::rgba(if p.dark { theme::hex(0x27272d) } else { p.hover }))
                    .on_click(ACT_REACT_MORE_BASE + i), "MoreEmojiBtn") { mb, mbp =>
                    icon_box(mb, mbp, 922, IC_TINT_MUTED, 403, 14.0, dpi);
                };
            };
            let _ = menu.child(mp, kgpui::div(29110).w_full().h(dp(1, dpi)).my(dp(2, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
            if m.msg_type[..] == message::MSG_TEXT {
                menu_item_row(menu, mp, 19000000 + i, 90909, ACT_COPY_BASE + i, theme::tr(zh, "Copy", "复制"), p, dpi);
                let tr_i = chat_state::find_translation(st, chat_state::msg_translate_key(m));
                let tr_vis = tr_i >= 0 && st.translations[tr_i].status == translator::STATUS_READY && !st.translations[tr_i].hidden;
                menu_item_row(menu, mp, 19500000 + i, 90919, ACT_MSG_TRANSLATE_BASE + i,
                    if tr_vis { theme::tr(zh, "Hide translation", "收起译文") } else { theme::tr(zh, "Translate", "翻译") }, p, dpi);
            }
            menu_item_row(menu, mp, base + 9, 90910, ACT_MSG_REPLY_BASE + i, theme::tr(zh, "Quote", "引用"), p, dpi);
            menu_item_row(menu, mp, 18000000 + i, 90911, ACT_MSG_FWD_BASE + i, theme::tr(zh, "Forward", "转发"), p, dpi);
            menu_item_row(menu, mp, 29115, 90912, ACT_MULTI_START_BASE + i, theme::tr(zh, "Select multiple", "多选"), p, dpi);
            menu_item_row(menu, mp, base + 10, 90903, ACT_MSG_FAV_BASE + i,
                if chat_state::favorite_index(st, m.msg_id[..]) >= 0 { theme::tr(zh, "Remove saved", "取消收藏") } else { theme::tr(zh, "Save", "收藏") }, p, dpi);
            if can_pin_msg {
                let is_pinned_msg = st.top_msg_id.len > 0 && st.top_msg_id[..] == m.msg_id[..];
                menu_item_row(menu, mp, base + 3, 90905, ACT_MSG_PIN_BASE + i,
                    if is_pinned_msg { theme::tr(zh, "Unpin", "取消置顶") } else { theme::tr(zh, "Pin", "置顶") }, p, dpi);
            }
            if m.is_send && m.msg_type[..] == message::MSG_TEXT {
                menu_item_row(menu, mp, 16000000 + i, 90913, ACT_MSG_EDIT_BASE + i, theme::tr(zh, "Edit", "编辑"), p, dpi);
            }
            let _ = menu.child(mp, kgpui::div(29111).w_full().h(dp(1, dpi)).my(dp(2, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
            if m.is_send {
                menu_item_row(menu, mp, base + 4, 90914, ACT_MSG_RECALL_BASE + i, theme::tr(zh, "Recall", "撤回"), p, dpi);
            }
            menu_item_row(menu, mp, 17000000 + i, 90908, ACT_MSG_DEL_BASE + i, theme::tr(zh, "Delete", "删除"), p, dpi, true);
        }
    };
}

fn details_people(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, p: const theme::Palette&, dpi: f32) {
    let group = st.active_ch_type == 2;
    let count = if !group { 1 } else if st.group_members.len > 7 { 7 } else { st.group_members.len };
    let cols: i64 = if group { 4 } else { 2 };
    let rows = count / cols + 1;
    let _ = ui.container(parent, kgpui::div(2601).column(dp(8, dpi)).h(dp(20 + 68 * rows, dpi)).w_full().flex_none()
        .py(dp(14, dpi)), "People") { grid, g =>
        for line in rows {
            let _ = grid.container(g, kgpui::div(71200 + line).row(dp(if group { 8 } else { 4 }, dpi)).w_full().h(dp(60, dpi)).flex_none(), "Members") { strip, r =>
                for col in cols {
                    let i = line * cols + col;
                    if i > count { break; }
                    let add = i == count;
                    let me = !add && group && st.group_members[i].user_id[..] == st.session.user_id[..];
                    let id = if add { if group { 269 } else { 270 } } else if group { 70000 + 3 * i } else { 275 };
                    let act = if add { if group { ACT_INVITE } else { ACT_START_GROUP } }
                              else if group { if me { ACT_NAV_SETTINGS } else { ACT_MEMBER_PROFILE + i } } else { ACT_PEER_PROFILE };
                    let name = if add { theme::tr(st.zh, "Add", "添加") } else if !group { chat_state::resolve_conv_title(st, st.active_target[..], 1, st.active_title[..]) }
                               else { chat_state::resolve_user_name(st, st.group_members[i].user_id[..], st.group_members[i].nickname[..], true) };
                    let _ = strip.container(r, kgpui::div(id).column(dp(4, dpi)).items_center().w(dp(if group { 48 } else { 44 }, dpi)).h(dp(60, dpi))
                        .rounded(dp(6, dpi)).hover(kgpui::rgba(p.hover)).on_click(act), "Person") { tile, tp =>
                        if add {
                            let _ = tile.child(tp, kgpui::div(2701).w(dp(36, dpi)).h(dp(36, dpi)), "");
                        } else {
                            var label: u8[>..] = [];
                            avatar_label(name, label);
                            let seed = if group { st.group_members[i].user_id[..] } else { st.active_target[..] };
                            let _ = tile.child(tp, avatar(if group { id + 1 } else { 2602 }, name, dpi, seed), label[..]);
                        }
                        let _ = tile.child(tp, kgpui::div(if add { 2611 } else if group { id + 2 } else { 2610 }).w_full().h(dp(18, dpi))
                            .truncate().foreground(p.faint, dp(12, dpi)), name);
                    };
                }
            };
        }
    };
    if group {
        let _ = ui.child(parent, kgpui::div(268).w_full().h(dp(36, dpi)).flex_none().rounded(dp(6, dpi)).hover(kgpui::rgba(p.hover))
            .foreground(p.muted, dp(12, dpi)).on_click(ACT_MEMBERS), str(theme::tr(st.zh, "Group members", "查看群成员"), "  ›"));
    }
}

fn setting_switch(ui: kgpui::Elements&, parent: i64, id: i64, action: i64, label: const u8[:],
                  enabled: bool, p: const theme::Palette&, dpi: f32) {
    let pressed = motion::engine.enabled && (motion::engine.capture == id || motion::engine.capture == 50000 + id);
    let pos, stretch = motion::sample_switch(id, enabled, pressed);
    let off_bg = if p.dark { theme::hex(0x2e2e32) } else { p.line_strong };
    let off_rim = if p.dark { theme::hex(0x404046) } else { p.line_strong };
    let tr_bg = mix_color(off_bg, p.primary, pos);
    let tr_rim = mix_color(off_rim, p.primary, pos);
    let thumb_col = if p.dark { mix_color(theme::hex(0xc8c8d0), p.on_primary, pos) } else { theme::hex(0xffffff) };
    let extra = stretch * 3.0;
    let thumb_w = 12.0 + extra;
    let thumb_x = 2.0 + pos * (12.0 - extra);
    let _ = ui.container(parent, kgpui::div(id).row(dp(8, dpi)).w_full().h(dp(34, dpi)).flex_none().items_center().px(dp(6, dpi))
        .rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover)).on_click(action), "Setting") { line, lp =>
        let _ = line.child(lp, kgpui::div(40000 + id).flex_1().h(dp(22, dpi)).text_left().truncate().foreground(p.ink, dp(12.5, dpi)), label);
        let _ = line.container(lp, kgpui::div(50000 + id).w(dp(28, dpi)).h(dp(16, dpi)).flex_none().rounded_full().relative()
            .bg(kgpui::rgba(tr_bg))
            .outline(kgpui::rgba(tr_rim), dp(1, dpi)), "Switch") { track, tp =>
            let _ = track.child(tp, kgpui::div(60000 + id).absolute().top(dp(2, dpi)).left(dp(thumb_x, dpi))
                .w(dp(thumb_w, dpi)).h(dp(12, dpi)).rounded_full().bg(kgpui::rgba(thumb_col)), "");
        };
    };
}

fn pref_switch(ui: kgpui::Elements&, parent: i64, id: i64, action: i64, label: const u8[:], sub: const u8[:],
               enabled: bool, p: const theme::Palette&, dpi: f32) {
    let row_h: f32 = if sub.len > 0 { 60.0 } else { 50.0 };
    let pressed = motion::engine.enabled && (motion::engine.capture == id || motion::engine.capture == 50000 + id);
    let pos, stretch = motion::sample_switch(id, enabled, pressed);
    let off_bg = if p.dark { theme::hex(0x2e2e32) } else { p.line_strong };
    let off_rim = if p.dark { theme::hex(0x404046) } else { p.line_strong };
    let tr_bg = mix_color(off_bg, p.primary, pos);
    let tr_rim = mix_color(off_rim, p.primary, pos);
    let thumb_col = if p.dark { mix_color(theme::hex(0xc8c8d0), p.on_primary, pos) } else { theme::hex(0xffffff) };
    let extra = stretch * 4.5;
    let thumb_w = 16.0 + extra;
    let thumb_x = 2.0 + pos * (16.0 - extra);
    let _ = ui.container(parent, kgpui::div(id).row(dp(14, dpi)).w_full().h(dp(row_h, dpi)).flex_none().items_center()
        .px(dp(6, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover, 0.55))
        .on_click(action), "PrefSwitch") { line, lp =>
        let _ = line.container(lp, kgpui::div(41000 + id).column(dp(3, dpi)).justify_center().flex_1().h_full(), "PrefCopy") { txt, tp =>
            let _ = txt.child(tp, kgpui::div(40000 + id).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)), label);
            if sub.len > 0 {
                let _ = txt.child(tp, kgpui::div(42000 + id).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), sub);
            }
        };
        let _ = line.container(lp, kgpui::div(50000 + id).w(dp(36, dpi)).h(dp(20, dpi)).flex_none().rounded_full().relative()
            .bg(kgpui::rgba(tr_bg))
            .outline(kgpui::rgba(tr_rim), dp(1, dpi)), "Switch") { track, tp =>
            let _ = track.child(tp, kgpui::div(60000 + id).absolute().top(dp(2, dpi)).left(dp(thumb_x, dpi))
                .w(dp(thumb_w, dpi)).h(dp(16, dpi)).rounded_full().bg(kgpui::rgba(thumb_col)), "");
        };
    };
}

fn short_wallet(addr: const u8[:], out: u8[>..]&) {
    out.clear();
    if addr.len > 16 {
        out.append(addr[..8]);
        out.append("…");
        out.append(addr[addr.len - 6..]);
    } else {
        out.append(addr);
    }
}

fn newline_key(modified_return: bool, shift: bool, modifier: bool) -> bool {
    return shift || (modified_return && !modifier);
}

fn format_bytes_short(b: i64, out: u8[>..]&) {
    out.clear();
    if b >= 1048576 {
        let tenths = (b * 10 + 524288) / 1048576;
        format(out, tenths / 10, ".", tenths % 10, " MB");
    } else if b >= 1024 {
        format(out, (b + 512) / 1024, " KB");
    } else {
        format(out, if b > 0 { b } else { 0 }, " B");
    }
}

fn format_update_telemetry(st: const chat_state::KChatState&, out: u8[>..]&) {
    out.clear();
    let tot = if st.update_total_bytes > 0 { st.update_total_bytes } else { st.update_release.asset_size };
    if tot > 0 && st.update_downloaded_bytes > 0 {
        var dl_s:  u8[>..] = [];
        var tot_s: u8[>..] = [];
        format_bytes_short(st.update_downloaded_bytes, dl_s);
        format_bytes_short(tot, tot_s);
        out.append(dl_s[..]);
        out.append(" / ");
        out.append(tot_s[..]);
        if st.update_speed_bps > 0 {
            var sp_s: u8[>..] = [];
            format_bytes_short(st.update_speed_bps, sp_s);
            out.append(" · ");
            out.append(sp_s[..]);
            out.append("/s");
        }
    } else if tot > 0 {
        format_bytes_short(tot, out);
    }
}

fn settings_title(page: i64, zh: bool) -> const u8[:] {
    if page == 1 { return theme::tr(zh, "Security & Devices", "安全与设备"); }
    if page == 2 { return theme::tr(zh, "Appearance", "外观"); }
    if page == 3 { return theme::tr(zh, "Shortcuts", "快捷键"); }
    if page == 4 { return theme::tr(zh, "Notifications & Privacy", "通知与隐私"); }
    if page == 5 { return theme::tr(zh, "Network & Storage", "网络与存储"); }
    if page == 6 { return theme::tr(zh, "Language & Translation", "语言与翻译"); }
    if page == 7 { return theme::tr(zh, "Voice & Audio", "语音与音频"); }
    if page == 8 { return theme::tr(zh, "About KChat", "关于 KChat"); }
    return theme::tr(zh, "Profile", "账号与资料");
}

fn settings_nav_action(page: i64) -> i64
    requires valid_settings_page: page >= 0 && page <= 8
{
    if page == 4 { return ACT_PREF_PRIVACY; }
    if page == 5 { return ACT_PREF_NETWORK; }
    if page == 6 { return ACT_PREF_LANG; }
    if page == 7 { return ACT_PREF_VOICE; }
    if page == 8 { return ACT_PREF_ABOUT; }
    return ACT_PREFERENCES + page;
}

fn settings_nav_y(page: i64) -> f32
    requires valid_nav_page: page >= 0 && page <= 8
    ensures valid_nav_y: result >= 34.0 && result <= 390.0
{
    if page == 0 { return 34.0; }
    if page == 1 { return 70.0; }
    if page == 2 { return 140.0; }
    if page == 6 { return 176.0; }
    if page == 7 { return 212.0; }
    if page == 4 { return 248.0; }
    if page == 3 { return 284.0; }
    if page == 5 { return 354.0; }
    return 390.0;
}

// Both release surfaces use the message renderer for inline runs and the same block layout.
fn release_notes(ui: kgpui::Elements&, parent: i64, base: i64, notes: const u8[:],
                 accent: i32, p: const theme::Palette&, dpi: f32) {
    var pos: i64 = 0;
    var fenced = false;
    var gap = false;
    var display: u8[>..]                   = [];
    var spans:   kgpui::TextHighlight[>..] = [];
    while pos < notes.len {
        let first = pos;
        while pos < notes.len && notes[pos] != '\n' { pos += 1; }
        var end = pos;
        if pos < notes.len { pos += 1; }
        if end > first && notes[end - 1] == '\r' { end -= 1; }
        var start = first;
        while start < end && is_space_byte(notes[start]) { start += 1; }
        if starts_with(notes[start..end], "```") || starts_with(notes[start..end], "~~~") {
            fenced = !fenced;
            continue;
        }
        if start == end { gap = true; continue; }
        let row_id = base + first;
        var row = kgpui::div(row_id).w_full().flex_none().min_h(dp(18, dpi)).text_left()
            .whitespace_normal().line_height(dp(18, dpi)).foreground(p.ink, dp(12, dpi));
        if gap && first > 0 { row = row.mt(dp(4, dpi)); }
        gap = false;
        if fenced {
            let _ = ui.child(parent, row.font_mono().px(dp(5, dpi)).bg(kgpui::rgba(theme::code_bg(p.dark)))
                .foreground(theme::code_ink(p.dark), dp(11.5, dpi)), notes[first..end]);
            continue;
        }
        let text = notes[start..end];
        if text == "---" || text == "***" || text == "___" {
            let _ = ui.child(parent, kgpui::div(row_id).w_full().flex_none().h(dp(1, dpi)).my(dp(4, dpi)).bg(kgpui::rgba(p.line)), "");
            continue;
        }
        var level: i64 = 0;
        while level < 6 && level < text.len && text[level] == '#' { level += 1; }
        let bullet = starts_with(text, "- ") || starts_with(text, "* ") || starts_with(text, "+ ");
        if level > 0 && level < text.len && text[level] == ' ' {
            start += level + 1;
            row = row.foreground(p.strong, dp(if level <= 2 { 14.0 } else { 13.0 }, dpi))
                .font_weight(700).line_height(dp(21, dpi)).min_h(dp(21, dpi));
        } else if bullet {
            start += 2;
            if start - first > 2 { row = row.pl(dp(12, dpi)); }
        } else if starts_with(text, "> ") {
            start += 2;
            row = row.pl(dp(8, dpi)).foreground(p.muted, dp(12, dpi)).bg(kgpui::rgba(p.chip));
        }
        format_message_display(notes[start..end], false, accent, p, display, spans, "", "", "", [], start);
        if bullet {
            for i in spans.len { spans[i].start += 4; spans[i].end += 4; }
        }
        for h in spans {
            if h.style.tag > 0 { row = row.on_click(row_id); break; }
        }
        let body = if bullet { str("• ", display[..]) } else { str(display[..]) };
        let idx = ui.child(parent, row, body[..]);
        if spans.len > 0 && kgpui::valid_highlights(body[..], spans[..]) {
            let _ = ui.styled_text(idx, spans[..]);
        }
    }
}

fn settings_view(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, active_field: i32,
                 p: const theme::Palette&, dpi: f32, width: f32, height: f32, now: i64 = 0) {
    let zh = st.zh;
    let page: i64 = if st.settings_page >= 0 && st.settings_page <= 8 { st.settings_page } else { 0 };
    let now_ts = if now > 0 { now } else { ws_client::now_ms() };
    let rail: f32 = if width < 720 { 172 } else { 216 };
    let right_w = width - RAIL_W - rail;
    let body = if right_w > 728.0 { 660.0 } else if right_w > 260.0 { right_w - 64.0 } else { 200.0 };
    let seg_w:    f32 = if body < 420.0 { 184.0 } else { 216.0 };
    let seg_slot: f32 = (seg_w - 6.0) / 3.0;
    let nav_bg = p.sidebar;
    let pane_bg = p.canvas;
    let card_bg = if st.dark { p.card } else { theme::hex(0xffffff) };
    let ctrl_bg = p.tray;
    let ctrl_hv = p.hover;
    let sep = p.line;
    let rim = p.line_strong;
    let _ = ui.container(parent, kgpui::div(590).relative().column(0).w_full().flex_1().h_full()
        .bg(kgpui::rgba(pane_bg)), "Preferences") { host, x =>
        let _ = host.container(x, kgpui::div(500).relative().row(0).w_full().h_full()
            .overflow_hidden().bg(kgpui::rgba(pane_bg)), "SettingsView") { root, r =>
            let _ = root.container(r, kgpui::div(530).relative().column(0).h_full().w(dp(rail, dpi)).flex_none()
                .bg(kgpui::rgba(nav_bg)), "Categories") { nav, n =>
                let _ = nav.container(n, kgpui::div(531).row(0).items_center().h(dp(47, dpi)).w_full().px(dp(18, dpi)).flex_none(), "PreferencesHeader") { head, t =>
                    let _ = head.child(t, kgpui::div(5310).flex_1().h(dp(22, dpi)).text_left().foreground(p.strong, dp(14.5, dpi)).font_weight(600),
                        theme::tr(zh, "Settings", "偏好设置"));
                };
                let _ = nav.child(n, kgpui::div(5319).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                let nav_sel_bg = p.chip;
                let pill_y = motion::follow_scalar(motion::engine.set_nav_ind, settings_nav_y(page), 0.26);
                let _ = nav.container(n, kgpui::div(533).relative().column(dp(2, dpi)).w_full().px(dp(10, dpi)).pt(dp(10, dpi)), "SettingsNavList") { nl, nlp =>
                    let _ = nl.child(nlp, kgpui::div(5339).absolute().left(dp(10, dpi)).right(dp(10, dpi)).top(dp(pill_y, dpi)).h(dp(34, dpi))
                        .rounded(dp(8, dpi)).bg(kgpui::rgba(nav_sel_bg)), "");
                    // Group 1: Account & Security
                    let _ = nl.child(nlp, kgpui::div(5340).h(dp(22, dpi)).w_full().px(dp(10, dpi)).flex_none().text_left()
                        .foreground(p.faint, dp(11, dpi)).font_weight(600), theme::tr(zh, "Account", "账号"));
                    for i in [0, 1] {
                        let chosen = i == page;
                        let cat = kgpui::div(540 + i).relative().row(dp(10, dpi)).items_center().h(dp(34, dpi)).w_full().px(dp(10, dpi))
                            .flex_none().rounded(dp(8, dpi))
                            .hover(kgpui::rgba(if chosen { nav_sel_bg } else { ctrl_hv }))
                            .on_click(settings_nav_action(i));
                        let _ = nl.container(nlp, cat, "SettingCategory") { row, rx =>
                            let _ = row.child(rx, kgpui::div(550 + i).h(dp(16, dpi)).w(dp(16, dpi)).flex_none(), "");
                            let _ = row.child(rx, kgpui::div(560 + i).flex_1().h(dp(20, dpi)).text_left().truncate()
                                .foreground(if chosen { p.strong } else { p.ink }, dp(13, dpi))
                                .font_weight(if chosen { 600 } else { 400 }), settings_title(i, zh));
                        };
                    }
                    // Group 2: Preferences
                    let _ = nl.child(nlp, kgpui::div(5341).h(dp(8, dpi)).w_full().flex_none(), "");
                    let _ = nl.child(nlp, kgpui::div(5342).h(dp(22, dpi)).w_full().px(dp(10, dpi)).flex_none().text_left()
                        .foreground(p.faint, dp(11, dpi)).font_weight(600), theme::tr(zh, "Preferences", "偏好设置"));
                    for i in [2, 6, 7, 4, 3] {
                        let chosen = i == page;
                        let cat = kgpui::div(540 + i).relative().row(dp(10, dpi)).items_center().h(dp(34, dpi)).w_full().px(dp(10, dpi))
                            .flex_none().rounded(dp(8, dpi))
                            .hover(kgpui::rgba(if chosen { nav_sel_bg } else { ctrl_hv }))
                            .on_click(settings_nav_action(i));
                        let _ = nl.container(nlp, cat, "SettingCategory") { row, rx =>
                            let _ = row.child(rx, kgpui::div(550 + i).h(dp(16, dpi)).w(dp(16, dpi)).flex_none(), "");
                            let _ = row.child(rx, kgpui::div(560 + i).flex_1().h(dp(20, dpi)).text_left().truncate()
                                .foreground(if chosen { p.strong } else { p.ink }, dp(13, dpi))
                                .font_weight(if chosen { 600 } else { 400 }), settings_title(i, zh));
                        };
                    }
                    // Group 3: System
                    let _ = nl.child(nlp, kgpui::div(5343).h(dp(8, dpi)).w_full().flex_none(), "");
                    let _ = nl.child(nlp, kgpui::div(5344).h(dp(22, dpi)).w_full().px(dp(10, dpi)).flex_none().text_left()
                        .foreground(p.faint, dp(11, dpi)).font_weight(600), theme::tr(zh, "System", "系统"));
                    for i in [5, 8] {
                        let chosen = i == page;
                        let cat = kgpui::div(540 + i).relative().row(dp(10, dpi)).items_center().h(dp(34, dpi)).w_full().px(dp(10, dpi))
                            .flex_none().rounded(dp(8, dpi))
                            .hover(kgpui::rgba(if chosen { nav_sel_bg } else { ctrl_hv }))
                            .on_click(settings_nav_action(i));
                        let _ = nl.container(nlp, cat, "SettingCategory") { row, rx =>
                            let _ = row.child(rx, kgpui::div(550 + i).h(dp(16, dpi)).w(dp(16, dpi)).flex_none(), "");
                            let _ = row.child(rx, kgpui::div(560 + i).flex_1().h(dp(20, dpi)).text_left().truncate()
                                .foreground(if chosen { p.strong } else { p.ink }, dp(13, dpi))
                                .font_weight(if chosen { 600 } else { 400 }), settings_title(i, zh));
                            if i == 8 && (st.update_state == chat_state::UPD_AVAILABLE || st.update_state == chat_state::UPD_READY_RESTART) {
                                let _ = row.child(rx, kgpui::div(569).w(dp(7, dpi)).h(dp(7, dpi)).flex_none().rounded_full().bg(kgpui::rgba(p.primary)), "");
                            }
                        };
                    }
                };
            };
            let _ = root.child(r, kgpui::div(572).w(dp(1, dpi)).h_full().flex_none().bg(kgpui::rgba(sep)), "");
            let page_fade = motion::sample_settings_page_fade(page);
            let _ = root.container(r, kgpui::div(570).relative().column(0).h_full().flex_1().items_center(), "SettingDetail") { panel, v =>
                let _ = panel.container(v, kgpui::div(5701).row(0).items_center().h(dp(47, dpi)).w_full().px(dp(28, dpi)).flex_none().bg(kgpui::rgba(card_bg)), "DetailHeader") { dh, dhp =>
                    let _ = dh.child(dhp, kgpui::div(5702).flex_1().h(dp(22, dpi)).text_left().foreground(p.strong, dp(15, dpi)).font_weight(600), settings_title(page, zh));
                };
                let _ = panel.child(v, kgpui::div(5703).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                let _ = panel.container(v, kgpui::div(580 + page).column(0).items_center().pt(dp(20, dpi)).pb(dp(32, dpi)).w_full()
                    .flex_1().track_scroll().overflow_hidden().opacity(0.45 + 0.55 * page_fade), "SettingsContent") { blocks, b =>
                    let _ = blocks.container(b, kgpui::div(591).column(0).w(dp(body, dpi)).flex_none(), "Section") { sv, svp =>
                        if page == 0 {
                            let _ = sv.child(svp, kgpui::div(579).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Profile", "个人资料"));
                            let _ = sv.container(svp, kgpui::div(57301).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "ProfileCard") { c0, c0p =>
                                var initials: u8[>..] = [];
                                avatar_label(st.session.nickname[..], initials);
                                let _ = c0.container(c0p, kgpui::div(5010).row(dp(14, dpi)).items_center().h(dp(74, dpi)).flex_none().w_full(), "MyProfile") { info, t =>
                                    let _ = info.child(t, avatar(5011, st.session.nickname[..], dpi, st.session.user_id[..]).w(dp(46, dpi)).h(dp(46, dpi)).rounded(dp(8, dpi))
                                        .foreground(theme::hex(0xffffff), dp(17, dpi)).on_click(ACT_PORTRAIT), initials[..]);
                                    let _ = info.container(t, kgpui::div(5012).column(dp(3, dpi)).justify_center().flex_1().h(dp(46, dpi)), "Identity") { meta, m =>
                                        let _ = meta.child(m, kgpui::div(5013).h(dp(22, dpi)).w_full().text_left().truncate()
                                            .foreground(p.strong, dp(15, dpi)).font_weight(600), st.session.nickname[..]);
                                        var sub_id: u8[>..] = [];
                                        if st.session.wallet_address.len > 0 { short_wallet(st.session.wallet_address[..], sub_id); }
                                        else { sub_id.append(str(theme::tr(zh, "ID  ", "编号  "), st.session.user_id[..])); }
                                        let _ = meta.child(m, kgpui::div(5014).h(dp(18, dpi)).w_full().text_left().truncate()
                                            .rounded(dp(4, dpi)).hover(kgpui::rgba(ctrl_bg)).on_click(ACT_COPY_WALLET)
                                            .foreground(p.faint, dp(12, dpi)).font_mono(), sub_id[..]);
                                    };
                                };
                                let _ = c0.child(c0p, kgpui::div(573).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                let _ = c0.container(c0p, kgpui::div(592).column(dp(4, dpi)).w_full().flex_none().py(dp(10, dpi)), "DisplayName") { dn, dnp =>
                                    let nick_dirty = trim(st.in_nick[..]) != trim(st.session.nickname[..]) && trim(st.in_nick[..]).len > 0;
                                    var disp_nk: u8[>..] = [];
                                    format_input_display(st.in_nick[..], theme::tr(zh, "Nickname", "输入昵称"), active_field == FLD_NICK, disp_nk, if active_field == FLD_NICK { st.preedit[..] } else { "" });
                                    let _ = dn.container(dnp, kgpui::div(5018).row(dp(10, dpi)).items_center().h(dp(42, dpi)).w_full(), "NickLine") { nl, nlp =>
                                        let _ = nl.container(nlp, kgpui::div(50181).column(dp(3, dpi)).justify_center().flex_1().h_full(), "NickMeta") { nm, nmp =>
                                            let _ = nm.child(nmp, kgpui::div(5019).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Display name", "显示昵称"));
                                            let _ = nm.child(nmp, kgpui::div(50191).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Visible in chats and contacts.", "在单聊、群聊与通讯录中显示。"));
                                        };
                                        let _ = nl.container(nlp, kgpui::div(502).row(dp(6, dpi)).items_center().h(dp(30, dpi)).w(dp(if body < 420.0 { 184.0 } else { 218.0 }, dpi)).flex_none(), "NickRow") { nr, np =>
                                            let nk_focus = active_field == FLD_NICK;
                                            var nk_el = kgpui::div(503).h(dp(30, dpi)).flex_1().px(dp(9, dpi)).rounded(dp(7, dpi)).text_left().truncate()
                                                .bg(kgpui::rgba(ctrl_bg)).foreground(if st.in_nick.len > 0 { p.strong } else { p.faint }, dp(12.5, dpi))
                                                .on_click(ACT_FIELD_BASE + FLD_NICK);
                                            if st.err_profile.len > 0 { nk_el = nk_el.outline(kgpui::rgba(p.danger), dp(1, dpi)); }
                                            else if nk_focus { nk_el = nk_el.outline(kgpui::rgba(p.primary), dp(1, dpi)); }
                                            else { nk_el = nk_el.outline(kgpui::rgba(rim), dp(1, dpi)); }
                                            let _ = nr.child(np, nk_el, disp_nk[..]);
                                            let _ = nr.child(np, if nick_dirty {
                                                paint_tone(kgpui::div(504).w(dp(54, dpi)).h(dp(30, dpi)).rounded(dp(7, dpi)), 504, p.primary, p.primary_hover, p.primary_pressed)
                                                    .foreground(p.on_primary, dp(12, dpi)).font_weight(600).on_click(ACT_SAVE_PROFILE)
                                            } else {
                                                kgpui::div(504).w(dp(54, dpi)).h(dp(30, dpi)).rounded(dp(7, dpi))
                                                    .bg(kgpui::rgba(ctrl_bg)).outline(kgpui::rgba(sep), dp(1, dpi))
                                                    .foreground(p.faint, dp(12, dpi)).font_weight(500)
                                            }, theme::tr(zh, "Save", "保存"));
                                        };
                                    };
                                    if st.err_profile.len > 0 {
                                        let _ = dn.child(dnp, kgpui::div(5041).h(dp(16, dpi)).w_full().text_left().foreground(p.danger, dp(12, dpi)), st.err_profile[..]);
                                    }
                                };
                                let _ = c0.child(c0p, kgpui::div(5731).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                let _ = c0.container(c0p, kgpui::div(5015).row(dp(12, dpi)).items_center().h(dp(60, dpi)).flex_none().w_full(), "ChangePhotoRow") { cp_row, cpr =>
                                    let _ = cp_row.container(cpr, kgpui::div(50150).column(dp(3, dpi)).justify_center().flex_1().h_full(), "PhotoText") { pt, ptp =>
                                        let _ = pt.child(ptp, kgpui::div(50151).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Profile photo", "更换头像"));
                                        let _ = pt.child(ptp, kgpui::div(50153).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Choose a local PNG or JPG image.", "从本机选择 PNG 或 JPG 头像图片。"));
                                    };
                                    let _ = cp_row.child(cpr, paint_tone(kgpui::div(50152).w(dp(76, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 50152, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(rim), dp(1, dpi))
                                        .foreground(p.ink, dp(12, dpi)).on_click(ACT_PORTRAIT), theme::tr(zh, "Choose", "选择图片"));
                                };
                            };
                            let _ = sv.child(svp, kgpui::div(5733).h(dp(18, dpi)).w_full().flex_none(), "");
                            let _ = sv.child(svp, kgpui::div(57330).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Content", "内容"));
                            let _ = sv.container(svp, kgpui::div(57302).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "ContentCard") { c0b, c0bp =>
                                let _ = c0b.container(c0bp, kgpui::div(5017).row(dp(12, dpi)).items_center().h(dp(60, dpi)).flex_none().w_full(), "FavoritesRow") { fv, fvp =>
                                    let _ = fv.container(fvp, kgpui::div(50171).column(dp(3, dpi)).justify_center().flex_1().h_full(), "FavoritesCopy") { fvc, fvcp =>
                                        let _ = fvc.child(fvcp, kgpui::div(50172).h(dp(20, dpi)).w_full().text_left().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Saved messages", "我的收藏"));
                                        let _ = fvc.child(fvcp, kgpui::div(50173).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "View and jump to favorited messages.", "查看所有收藏消息并一键定位到原会话。"));
                                    };
                                    let _ = fv.child(fvp, paint_tone(kgpui::div(50174).w(dp(76, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 50174, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(rim), dp(1, dpi))
                                        .foreground(p.ink, dp(12, dpi)).on_click(ACT_OPEN_FAVORITES), theme::tr(zh, "Open", "查看收藏"));
                                };
                            };
                        } else if page == 1 {
                            let _ = sv.child(svp, kgpui::div(579).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Ethereum wallet identity", "以太坊钱包身份"));
                            let _ = sv.container(svp, kgpui::div(57311).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "WalletCard") { c1, c1p =>
                                let _ = c1.container(c1p, kgpui::div(5080).row(dp(12, dpi)).items_center().w_full().h(dp(62, dpi)).flex_none(), "WalletIdRow") { wr, wrp =>
                                    let _ = wr.container(wrp, kgpui::div(50801).column(dp(3, dpi)).justify_center().flex_1().h_full(), "WalletMeta") { wm, wmp =>
                                        let _ = wm.child(wmp, kgpui::div(507).h(dp(20, dpi)).w_full().text_left().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Wallet address", "钱包地址"));
                                        let _ = wm.child(wmp, kgpui::div(5081).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)).font_mono(),
                                            if st.session.wallet_address.len > 0 { st.session.wallet_address[..] } else { theme::tr(zh, "Demo wallet session", "演示钱包会话") });
                                    };
                                    let _ = wr.child(wrp, paint_tone(kgpui::div(5084).w(dp(76, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 5084, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(rim), dp(1, dpi))
                                        .foreground(p.ink, dp(12, dpi)).on_click(ACT_COPY_WALLET), theme::tr(zh, "Copy", "复制"));
                                };
                                let _ = c1.child(c1p, kgpui::div(5731).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                let _ = c1.container(c1p, kgpui::div(5085).column(dp(3, dpi)).w_full().flex_none().py(dp(14, dpi)), "AuthPolicy") { ap, app =>
                                    let _ = ap.child(app, kgpui::div(50851).h(dp(20, dpi)).w_full().text_left().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "EIP-191 signature verification", "EIP-191 离线签名认证"));
                                    let _ = ap.child(app, kgpui::div(5082).min_h(dp(18, dpi)).w_full().text_left().whitespace_normal().foreground(p.faint, dp(12, dpi)),
                                        theme::tr(zh, "Password login is disabled. Sessions are authenticated via KChat Wallet (EIP-191).",
                                                  "已停用账号密码登录，统一通过 KChat 钱包离线签名（EIP-191）验证身份。"));
                                    let _ = ap.container(app, kgpui::div(5083).row(dp(6, dpi)).items_center().h(dp(22, dpi)).pt(dp(4, dpi)).w_full(), "AuthStatusRow") { asr, asrp =>
                                        let _ = asr.child(asrp, kgpui::div(50830).w(dp(6, dpi)).h(dp(6, dpi)).rounded_full().bg(kgpui::rgba(p.green_ink)), "");
                                        let _ = asr.child(asrp, kgpui::div(50831).flex_1().h(dp(18, dpi)).text_left().foreground(p.muted, dp(12, dpi)),
                                            theme::tr(zh, "Wallet authentication active", "钱包签名认证已启用"));
                                    };
                                };
                                let _ = c1.child(c1p, kgpui::div(5732).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                let _ = c1.container(c1p, kgpui::div(5086).row(dp(12, dpi)).items_center().h(dp(60, dpi)).flex_none().w_full(), "SessionClearRow") { sc, scp =>
                                    let _ = sc.container(scp, kgpui::div(50861).column(dp(3, dpi)).justify_center().flex_1().h_full(), "SessionCopy") { scc, sccp =>
                                        let _ = scc.child(sccp, kgpui::div(50862).h(dp(20, dpi)).w_full().text_left().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Local session token", "本地登录凭证"));
                                        let _ = scc.child(sccp, kgpui::div(50863).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Signing out revokes this session token on the server.", "退出登录后将立即吊销本机会话令牌。"));
                                    };
                                    let _ = sc.child(scp, paint_tone(kgpui::div(50864).w(dp(82, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)), 50864, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(p.danger, if st.confirm_logout { 0.72 } else { 0.42 }), dp(1, dpi))
                                        .foreground(p.danger, dp(12, dpi)).font_weight(500).on_click(ACT_LOGOUT),
                                        theme::tr(zh, "Sign out", "退出登录"));
                                };
                            };
                            let _ = sv.child(svp, kgpui::div(50870).h(dp(18, dpi)).w_full().flex_none(), "");
                            let _ = sv.container(svp, kgpui::div(50871).row(dp(8, dpi)).items_center().h(dp(28, dpi)).w_full().px(dp(4, dpi)).flex_none(), "ActiveSessionsHead") { ash, ashp =>
                                let _ = ash.child(ashp, kgpui::div(50872).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.muted, dp(12.5, dpi)).font_weight(600),
                                    str(theme::tr(zh, "Active devices", "已登录设备"), " (", if st.sessions.len > 0 { st.sessions.len } else { 1 }, ")"));
                                if st.sessions.len > 1 {
                                    let _ = ash.child(ashp, paint_tone(kgpui::div(50873).h(dp(24, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)), 50873, pane_bg, ctrl_hv, p.chip)
                                        .foreground(p.danger, dp(11.5, dpi)).font_weight(500).on_click(ACT_REVOKE_OTHER_SESSIONS),
                                        theme::tr(zh, "Revoke others", "注销其他设备"));
                                }
                            };
                            let _ = sv.container(svp, kgpui::div(57312).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "SessionsCard") { c1s, c1sp =>
                                if st.sessions.len == 0 {
                                    let _ = c1s.container(c1sp, kgpui::div(50875).row(dp(10, dpi)).items_center().h(dp(56, dpi)).w_full().flex_none(), "CurrDevRow") { cd, cdp =>
                                        let _ = cd.container(cdp, kgpui::div(50876).column(dp(2, dpi)).justify_center().flex_1().h_full(), "CurrDevCopy") { cdc, cdcp =>
                                            let _ = cdc.child(cdcp, kgpui::div(50877).h(dp(19, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(13, dpi)), str(theme::tr(zh, "KChat Desktop · ", "KChat 桌面端 · "), host_platform_label()));
                                            let _ = cdc.child(cdcp, kgpui::div(50878).h(dp(15, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(11.5, dpi)), theme::tr(zh, "Active on this device", "当前活跃会话"));
                                        };
                                        let _ = cd.child(cdp, kgpui::div(50879).h(dp(22, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                                            .bg(kgpui::rgba(p.green_ink, if st.dark { 0.14 } else { 0.12 }))
                                            .foreground(p.green_ink, dp(11, dpi)).font_weight(600), theme::tr(zh, "Current", "当前设备"));
                                    };
                                } else {
                                    for j in st.sessions.len {
                                        let s = st.sessions[j];
                                        let sbase = 50880 + j * 6;
                                        let _ = c1s.container(c1sp, kgpui::div(sbase).row(dp(10, dpi)).items_center().h(dp(56, dpi)).w_full().flex_none(), "SessionRow") { sr, srp =>
                                            let _ = sr.container(srp, kgpui::div(sbase + 1).column(dp(2, dpi)).justify_center().flex_1().h_full(), "SessCopy") { sc2, scp2 =>
                                                let base_lbl = if s.label.len > 0 { s.label[..] } else { "KChat" };
                                                let title_s: u8[>..] = if s.platform.len > 0 { str(base_lbl, " · ", s.platform[..]) } else { str(base_lbl) };
                                                let _ = sc2.child(scp2, kgpui::div(sbase + 2).h(dp(19, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(13, dpi)), title_s[..]);
                                                var sess_sub: u8[>..] = [];
                                                if s.is_current {
                                                    sess_sub.append(theme::tr(zh, "Active on this device", "正在此设备上使用"));
                                                } else {
                                                    var stime: u8[>..] = [];
                                                    if s.last_active_ms > 0 {
                                                        chat_state::format_chat_time(s.last_active_ms, now_ts, zh, true, stime);
                                                    }
                                                    if stime.len > 0 {
                                                        sess_sub.append(theme::tr(zh, "Last active · ", "最近活跃 · "));
                                                        sess_sub.append(stime[..]);
                                                    } else {
                                                        sess_sub.append(theme::tr(zh, "Authorized session", "已授权设备会话"));
                                                    }
                                                }
                                                let _ = sc2.child(scp2, kgpui::div(sbase + 3).h(dp(15, dpi)).w_full().text_left().truncate()
                                                    .foreground(p.faint, dp(11.5, dpi)),
                                                    sess_sub[..]);
                                            };
                                            if s.is_current {
                                                let _ = sr.child(srp, kgpui::div(sbase + 4).h(dp(22, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                                                    .bg(kgpui::rgba(p.green_ink, if st.dark { 0.14 } else { 0.12 }))
                                                    .foreground(p.green_ink, dp(11, dpi)).font_weight(600), theme::tr(zh, "Current", "当前设备"));
                                            } else {
                                                let _ = sr.child(srp, paint_tone(kgpui::div(sbase + 4).w(dp(72, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)), sbase + 4, ctrl_bg, ctrl_hv, p.line_strong)
                                                    .outline(kgpui::rgba(p.danger, 0.42), dp(1, dpi)).foreground(p.danger, dp(11.5, dpi)).on_click(ACT_REVOKE_SESSION_BASE + j),
                                                    theme::tr(zh, "Revoke", "注销"));
                                            }
                                        };
                                        if j + 1 < st.sessions.len {
                                            let _ = c1s.child(c1sp, kgpui::div(sbase + 5).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                        }
                                    }
                                }
                            };
                        } else if page == 3 {
                            let _ = sv.child(svp, kgpui::div(579).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Sending", "发送方式"));
                            let is_mac_ui = is_macos_host();
                            let _ = sv.container(svp, kgpui::div(57331).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "SendingCard") { c3a, c3ap =>
                                pref_switch(c3a, c3ap, 595, ACT_SEND_KEY, if is_mac_ui { theme::tr(zh, "⌘ / Ctrl + Enter to send", "用组合键发送") } else { theme::tr(zh, "Ctrl + Enter to send", "用组合键发送") },
                                    if is_mac_ui { theme::tr(zh, "Press Enter for a new line and ⌘ + Enter to send.", "开启后按 Enter 换行，按 ⌘ + Enter 发送消息。") } else { theme::tr(zh, "Press Enter for a new line and Ctrl + Enter to send.", "开启后按 Enter 换行，按 Ctrl + Enter 发送消息。") }, st.modified_return, p, dpi);
                            };
                            let _ = sv.child(svp, kgpui::div(5961).h(dp(18, dpi)).w_full().flex_none(), "");
                            let _ = sv.child(svp, kgpui::div(5962).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Keyboard shortcuts", "全部快捷键"));
                            let _ = sv.container(svp, kgpui::div(57332).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "ShortcutsCard") { c3b, c3bp =>
                                for j in 12 {
                                    let label = if j == 0 { theme::tr(zh, "Send message", "发送消息") } else if j == 1 { theme::tr(zh, "New line", "换行") }
                                        else if j == 2 { theme::tr(zh, "Find in chat", "查找聊天记录") } else if j == 3 { theme::tr(zh, "Search chats", "全局搜索") }
                                        else if j == 4 { theme::tr(zh, "Pick a member", "选择提醒成员") } else if j == 5 { theme::tr(zh, "Paste text / image", "粘贴文本或图片") }
                                        else if j == 6 { theme::tr(zh, "Screenshot", "屏幕截图") } else if j == 7 { theme::tr(zh, "Sync / reconnect", "同步或重连") }
                                        else if j == 8 { theme::tr(zh, "Open settings", "打开设置") } else if j == 9 { theme::tr(zh, "Close overlay", "关闭当前面板") }
                                        else if j == 10 { theme::tr(zh, "Voice input", "语音输入") } else { theme::tr(zh, "Translate draft", "发前快捷翻译") };
                                    let cap_bg = if st.dark { theme::hex(0x22242c) } else { p.tray };
                                    let cap_rim = if st.dark { theme::hex(0x383a46) } else { p.line_strong };
                                    let _ = c3b.container(c3bp, kgpui::div(6000 + 3 * j).row(dp(8, dpi)).items_center().w_full().h(dp(40, dpi)).flex_none(), "Shortcut") { row, t =>
                                        let _ = row.child(t, kgpui::div(6001 + 3 * j).flex_1().h_full().text_left().foreground(p.ink, dp(13, dpi)), label);
                                        if j == 4 {
                                            let _ = row.container(t, kgpui::div(6002 + 3 * j).row(dp(3, dpi)).items_center().h(dp(24, dpi)).flex_none().font_mono(), "MentionKeys") { mk, mkp =>
                                                let _ = mk.child(mkp, kgpui::div(6050).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi))
                                                    .bg(kgpui::rgba(cap_bg)).outline(kgpui::rgba(cap_rim), dp(1, dpi)).foreground(p.ink, dp(11.5, dpi)), "@");
                                                let _ = mk.child(mkp, kgpui::div(6055).w(dp(12, dpi)).h(dp(20, dpi)).foreground(p.faint, dp(10.5, dpi)), "›");
                                                let _ = mk.child(mkp, kgpui::div(6051).w(dp(34, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi))
                                                    .bg(kgpui::rgba(cap_bg)).outline(kgpui::rgba(cap_rim), dp(1, dpi)).foreground(p.ink, dp(11.5, dpi)), "↑↓");
                                                let _ = mk.child(mkp, kgpui::div(6056).w(dp(12, dpi)).h(dp(20, dpi)).foreground(p.faint, dp(10.5, dpi)), "›");
                                                let _ = mk.child(mkp, kgpui::div(6053).w(dp(46, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi))
                                                    .bg(kgpui::rgba(cap_bg)).outline(kgpui::rgba(cap_rim), dp(1, dpi)).foreground(p.ink, dp(11.5, dpi)), "Enter");
                                            };
                                        } else if j == 6 || j == 11 {
                                            let _ = row.container(t, kgpui::div(6002 + 3 * j).row(dp(4, dpi)).items_center().h(dp(24, dpi)).flex_none().font_mono(), "TriKeys") { sk, skp =>
                                                let kmod = if j == 6 {
                                                    if is_mac_ui { "⌃⇧⌘" } else { "Ctrl+⇧" }
                                                } else {
                                                    if is_mac_ui { "⇧⌘" } else { "Ctrl+⇧" }
                                                };
                                                let kw:   f32 = if j == 6 { if is_mac_ui { 48 } else { 68 } } else { if is_mac_ui { 36 } else { 68 } };
                                                let tid0: i64 = if j == 6 { 6080 } else { 6082 };
                                                let _ = sk.child(skp, kgpui::div(tid0).w(dp(kw, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi))
                                                    .bg(kgpui::rgba(cap_bg)).outline(kgpui::rgba(cap_rim), dp(1, dpi))
                                                    .foreground(p.ink, dp(11.5, dpi)), kmod);
                                                let _ = sk.child(skp, kgpui::div(tid0 + 1).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi))
                                                    .bg(kgpui::rgba(cap_bg)).outline(kgpui::rgba(cap_rim), dp(1, dpi))
                                                    .foreground(p.ink, dp(11.5, dpi)), if j == 6 { "A" } else { "T" });
                                            };
                                        } else if j == 10 {
                                            let _ = row.child(t, kgpui::div(6002 + 3 * j).w(dp(if is_mac_ui { 64 } else { 58 }, dpi)).flex_none().h(dp(24, dpi)).rounded(dp(6, dpi))
                                                .bg(kgpui::rgba(cap_bg)).outline(kgpui::rgba(cap_rim), dp(1, dpi))
                                                .foreground(p.ink, dp(11.5, dpi)).font_mono(), if is_mac_ui { "Fn / ⌘D" } else { "Ctrl+D" });
                                        } else if j == 9 || (j == 0 && !st.modified_return) || (j == 1 && st.modified_return) {
                                            let single = if j == 9 { "Esc" } else { "Enter" };
                                            let sw_k: f32 = if j == 9 { 36 } else { 48 };
                                            let _ = row.child(t, kgpui::div(6002 + 3 * j).w(dp(sw_k, dpi)).flex_none().h(dp(24, dpi)).rounded(dp(6, dpi))
                                                .bg(kgpui::rgba(cap_bg)).outline(kgpui::rgba(cap_rim), dp(1, dpi))
                                                .foreground(p.ink, dp(11.5, dpi)).font_mono(), single);
                                        } else {
                                            let mod_k = if j == 1 { if is_mac_ui { "⇧" } else { "Shift" } } else if is_mac_ui { "⌘" } else { "Ctrl" };
                                            let mod_w: f32 = if is_mac_ui { 24 } else if j == 1 { 40 } else { 34 };
                                            let sec_k = if j == 0 || j == 1 { "Enter" } else if j == 2 { "F" } else if j == 3 { "K" }
                                                else if j == 5 { "V" } else if j == 7 { "R" } else { "," };
                                            let sec_w: f32 = if j == 0 || j == 1 { 48 } else { 24 };
                                            let _ = row.container(t, kgpui::div(6002 + 3 * j).row(dp(4, dpi)).items_center().h(dp(24, dpi)).flex_none().font_mono(), "ComboKeys") { ck, ckp =>
                                                let _ = ck.child(ckp, kgpui::div(6060 + 2 * j).w(dp(mod_w, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi))
                                                    .bg(kgpui::rgba(cap_bg)).outline(kgpui::rgba(cap_rim), dp(1, dpi))
                                                    .foreground(p.ink, dp(11.5, dpi)), mod_k);
                                                let _ = ck.child(ckp, kgpui::div(6061 + 2 * j).w(dp(sec_w, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi))
                                                    .bg(kgpui::rgba(cap_bg)).outline(kgpui::rgba(cap_rim), dp(1, dpi))
                                                    .foreground(p.ink, dp(11.5, dpi)), sec_k);
                                            };
                                        }
                                    };
                                    if j < 11 {
                                        let _ = c3b.child(c3bp, kgpui::div(6100 + j).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                    }
                                }
                            };
                        } else if page == 4 {
                            let _ = sv.child(svp, kgpui::div(579).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Notifications", "消息通知"));
                            let _ = sv.container(svp, kgpui::div(57341).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "NotifyCard") { c4a, c4ap =>
                                pref_switch(c4a, c4ap, 52400, ACT_TOGGLE_SOUND, theme::tr(zh, "Notification sound", "新消息提示音"),
                                    theme::tr(zh, "Play a system chime when a new message arrives.", "收到新消息时播放系统提示音。"), st.notify_sound, p, dpi);
                                let _ = c4a.child(c4ap, kgpui::div(57410).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                let _ = c4a.container(c4ap, kgpui::div(52405).row(dp(12, dpi)).items_center().h(dp(56, dpi)).w_full().flex_none(), "SoundPickerRow") { spr, sprp =>
                                    let _ = spr.container(sprp, kgpui::div(52406).column(dp(2, dpi)).justify_center().flex_1().h_full(), "SoundCopy") { sc3, scp3 =>
                                        let _ = sc3.child(scp3, kgpui::div(52407).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Alert sound", "提示音效"));
                                        let _ = sc3.child(scp3, kgpui::div(52408).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Click to cycle and preview system sound.", "点击切换并试听系统提示音。"));
                                    };
                                    let _ = spr.container(sprp, paint_tone(kgpui::div(52409).row(dp(6, dpi)).items_center().w(dp(116, dpi)).h(dp(30, dpi)).px(dp(10, dpi)).rounded(dp(8, dpi)), 52409, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(rim), dp(1, dpi)).on_click(ACT_CYCLE_SOUND), "SoundBtn") { sb, sbp =>
                                        let _ = sb.child(sbp, kgpui::div(92915).w(dp(14, dpi)).h(dp(14, dpi)).flex_none(), "");
                                        let _ = sb.child(sbp, kgpui::div(524091).flex_1().h(dp(18, dpi)).text_left().truncate().foreground(p.ink, dp(12, dpi)),
                                            if st.notify_sound_name.len > 0 { st.notify_sound_name[..] } else { "Glass" });
                                        let _ = sb.child(sbp, kgpui::div(524092).w(dp(12, dpi)).h(dp(18, dpi)).foreground(p.muted, dp(12, dpi)), "⌄");
                                    };
                                    let _ = spr.child(sprp, paint_tone(kgpui::div(524095).w(dp(78, dpi)).h(dp(30, dpi)).rounded(dp(8, dpi)), 524095, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(rim), dp(1, dpi)).foreground(p.ink, dp(12, dpi)).on_click(ACT_TEST_NOTIFY),
                                        theme::tr(zh, "Test", "测试通知"));
                                };
                                let _ = c4a.child(c4ap, kgpui::div(5741).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                pref_switch(c4a, c4ap, 52401, ACT_TOGGLE_DND, theme::tr(zh, "Do Not Disturb", "全局免打扰"),
                                    theme::tr(zh, "Silence notifications across all conversations.", "开启后暂停所有会话提醒与提示音。"), st.notify_dnd, p, dpi);
                                let _ = c4a.child(c4ap, kgpui::div(57411).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                pref_switch(c4a, c4ap, 52402, ACT_TOGGLE_DOCK_BADGE, theme::tr(zh, "App unread badge", "应用图标未读角标"),
                                    theme::tr(zh, "Display total unread count on the app icon.", "在应用图标上显示未读消息总数。"), st.notify_dock_badge, p, dpi);
                                let _ = c4a.child(c4ap, kgpui::div(57412).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                pref_switch(c4a, c4ap, 52403, ACT_TOGGLE_MENTION_ONLY, theme::tr(zh, "Groups: @mentions only", "群聊仅 @提醒时通知"),
                                    theme::tr(zh, "Only chime in groups when someone mentions you or @all.", "群聊仅在有人 @我 或 @所有人 时播放提示音。"), st.notify_mention_only, p, dpi);
                            };
                            let _ = sv.child(svp, kgpui::div(5750).h(dp(18, dpi)).w_full().flex_none(), "");
                            let _ = sv.child(svp, kgpui::div(5751).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), str(theme::tr(zh, "Privacy & Blocked", "隐私与黑名单"), " (", st.blocked_users.len, ")"));
                            let _ = sv.container(svp, kgpui::div(57342).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "PrivacyCard") { c4b, c4bp =>
                                pref_switch(c4b, c4bp, 52404, ACT_TOGGLE_PREVIEW, theme::tr(zh, "Show message preview", "显示消息预览"),
                                    theme::tr(zh, "Hide snippet text in sidebar when disabled for privacy.", "关闭后隐藏侧边栏会话消息摘要以保护隐私。"), st.notify_preview, p, dpi);
                                let _ = c4b.child(c4bp, kgpui::div(57413).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                if st.blocked_users.len == 0 {
                                    let _ = c4b.child(c4bp, kgpui::div(52410).h(dp(50, dpi)).w_full().flex_none().text_left()
                                        .foreground(p.faint, dp(12.5, dpi)), theme::tr(zh, "No blocked users. You can block contacts from their profile.", "暂无已拉黑用户。可在联系人详情页拉黑。"));
                                } else {
                                    for j in st.blocked_users.len {
                                        let bu = st.blocked_users[j];
                                        let bname = chat_state::resolve_user_name(st, bu.user_id[..], bu.nickname[..], false);
                                        var binit: u8[>..] = [];
                                        avatar_label(bname, binit);
                                        let _ = c4b.container(c4bp, kgpui::div(52420 + j * 4).row(dp(10, dpi)).items_center().h(dp(50, dpi)).w_full().flex_none(), "BlockedRow") { br, brp =>
                                            let _ = br.child(brp, avatar_sm(52421 + j * 4, bname, 30, dpi, bu.user_id[..]), binit[..]);
                                            let _ = br.child(brp, kgpui::div(52422 + j * 4).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.strong, dp(13.5, dpi)), bname);
                                            let _ = br.child(brp, paint_tone(kgpui::div(52423 + j * 4).w(dp(76, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 52423 + j * 4, ctrl_bg, ctrl_hv, p.line_strong)
                                                .outline(kgpui::rgba(rim), dp(1, dpi)).foreground(p.ink, dp(12, dpi)).on_click(ACT_UNBLOCK_BASE + j), theme::tr(zh, "Unblock", "解除拉黑"));
                                        };
                                        if j + 1 < st.blocked_users.len {
                                            let _ = c4b.child(c4bp, kgpui::div(52480 + j).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                        }
                                    }
                                }
                            };
                        } else if page == 5 {
                            let _ = sv.child(svp, kgpui::div(579).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Gateway & Connection", "网关与连接"));
                            let _ = sv.container(svp, kgpui::div(57351).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "GatewayCard") { c5a, c5ap =>
                                let _ = c5a.container(c5ap, kgpui::div(52500).row(dp(10, dpi)).items_center().h(dp(64, dpi)).w_full().flex_none(), "NetRow") { nr, nrp =>
                                    let _ = nr.container(nrp, kgpui::div(52501).column(dp(3, dpi)).justify_center().flex_1().h_full(), "NetMeta") { nm, nmp =>
                                        let _ = nm.child(nmp, kgpui::div(52502).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(13.5, dpi)).font_mono(),
                                            if st.session.server_url.len > 0 { st.session.server_url[..] } else { st.in_server[..] });
                                        let _ = nm.container(nmp, kgpui::div(525030).row(dp(6, dpi)).items_center().h(dp(20, dpi)).w_full(), "NetMetaSub") { nms, nmsp =>
                                            let _ = nms.child(nmsp, kgpui::div(525039).w(dp(6, dpi)).h(dp(6, dpi)).flex_none().rounded_full()
                                                .bg(kgpui::rgba(if st.ws_connected || st.demo { p.green_ink } else { p.danger })), "");
                                            let _ = nms.child(nmsp, kgpui::div(52503).h(dp(18, dpi)).text_left()
                                                .foreground(if st.ws_connected || st.demo { p.ink } else { p.danger }, dp(12, dpi)),
                                                if st.ws_connected { theme::tr(zh, "Connected", "实时连接正常") } else if st.demo { theme::tr(zh, "Demo workspace", "本地演示模式") } else { theme::tr(zh, "Disconnected", "连接已断开") });
                                            if st.ws_connected && st.ws_rtt_ms > 0 {
                                                let _ = nms.child(nmsp, kgpui::div(525031).h(dp(18, dpi)).px(dp(6, dpi)).rounded(dp(5, dpi))
                                                    .bg(kgpui::rgba(p.chip)).foreground(p.ink, dp(11, dpi)).font_mono(), str(st.ws_rtt_ms, " ms"));
                                            }
                                            let _ = nms.child(nmsp, kgpui::div(525032).flex_1().h(dp(18, dpi)).text_left().truncate()
                                                .foreground(p.faint, dp(12, dpi)),
                                                str(theme::tr(zh, "Org ", "组织 "), if st.session.org_id.len > 0 { st.session.org_id[..] } else { st.in_org[..] }));
                                        };
                                    };
                                    let _ = nr.child(nrp, paint_tone(kgpui::div(52504).w(dp(84, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 52504, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(rim), dp(1, dpi)).foreground(p.ink, dp(12, dpi)).on_click(ACT_CHECK_GATEWAY), theme::tr(zh, "Check", "检测"));
                                    let _ = nr.child(nrp, paint_tone(kgpui::div(52505).w(dp(84, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 52505, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(rim), dp(1, dpi)).foreground(p.ink, dp(12, dpi)).on_click(ACT_REFRESH), theme::tr(zh, "Sync", "重连"));
                                };
                            };
                            let _ = sv.child(svp, kgpui::div(5750).h(dp(18, dpi)).w_full().flex_none(), "");
                            let _ = sv.child(svp, kgpui::div(5751).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Local Storage", "本地存储"));
                            let _ = sv.container(svp, kgpui::div(57352).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "StorageCard") { c5b, c5bp =>
                                let _ = c5b.container(c5bp, kgpui::div(52510).row(dp(10, dpi)).items_center().h(dp(62, dpi)).w_full().flex_none(), "CacheRow") { cr, crp =>
                                    let _ = cr.container(crp, kgpui::div(52511).column(dp(3, dpi)).justify_center().flex_1().h_full(), "CacheCopy") { cc, ccp =>
                                        let _ = cc.child(ccp, kgpui::div(52512).h(dp(20, dpi)).w_full().text_left().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Local drafts, outbox & cache", "草稿、离线队列与本地缓存"));
                                        let _ = cc.child(ccp, kgpui::div(52513).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)),
                                            str(st.drafts.len, theme::tr(zh, " drafts · ", " 条草稿 · "), st.outbox.len, theme::tr(zh, " queued · ", " 条待发 · "), st.recent_faces.len, theme::tr(zh, " emoji", " 个表情")));
                                    };
                                    let _ = cr.child(crp, paint_tone(kgpui::div(52515).w(dp(84, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 52515, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(rim), dp(1, dpi)).foreground(p.ink, dp(12, dpi)).on_click(ACT_REVEAL_DOWNLOADS), theme::tr(zh, "Downloads", "下载目录"));
                                    let _ = cr.child(crp, paint_tone(kgpui::div(52514).w(dp(if st.confirm_clear_cache { 94 } else { 84 }, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)), 52514, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(if st.confirm_clear_cache { p.danger } else { rim }, if st.confirm_clear_cache { 0.48 } else { 1.0 }), dp(1, dpi))
                                        .foreground(if st.confirm_clear_cache { p.danger } else { p.ink }, dp(12, dpi)).on_click(ACT_CLEAR_CACHE),
                                        if st.confirm_clear_cache { theme::tr(zh, "Confirm clear", "确认清理") } else { theme::tr(zh, "Clear", "清理缓存") });
                                };
                            };
                        } else if page == 8 {
                            let _ = sv.container(svp, kgpui::div(529209).column(dp(5, dpi)).items_center().justify_center().h(dp(156, dpi)).w_full().flex_none(), "AboutBrand") { hero, hp =>
                                let _ = hero.child(hp, kgpui::div(529210).w(dp(72, dpi)).h(dp(72, dpi)).flex_none(), "", "KChat");
                                let _ = hero.child(hp, kgpui::div(529211).w_full().h(dp(26, dpi)).foreground(p.strong, dp(21, dpi)).font_weight(600), "KChat");
                                let _ = hero.child(hp, kgpui::div(529212).w_full().h(dp(18, dpi)).foreground(p.muted, dp(12.5, dpi)),
                                    str(theme::tr(zh, "Desktop · Version ", "桌面端 · 版本 "), release_info::APP_VERSION));
                            };
                            let _ = sv.container(svp, kgpui::div(57381).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "UpdateCard") { c8a, c8ap =>
                                let _ = c8a.container(c8ap, kgpui::div(52520).row(dp(10, dpi)).items_center().h(dp(62, dpi)).w_full().flex_none(), "UpdateRow") { ur, urp =>
                                    let _ = ur.container(urp, kgpui::div(525201).column(dp(3, dpi)).justify_center().flex_1().h_full(), "UpdateCopy") { uc, ucp =>
                                        let _ = uc.child(ucp, kgpui::div(525202).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(13.5, dpi)),
                                            theme::tr(zh, "Software Update", "软件更新"));
                                        let upd_sub: u8[>..] = if st.update_status_msg.len > 0 { str(st.update_status_msg[..]) }
                                            else { str(theme::tr(zh, "Auto-checks for updates & verifies SHA-256 before replacing.", "自动检测新版本并校验 SHA-256 后原子替换更新。")) };
                                        let upd_col = if st.update_state == chat_state::UPD_ERROR { p.danger }
                                            else if st.update_state == chat_state::UPD_AVAILABLE || st.update_state == chat_state::UPD_READY_RESTART { theme::accent_ink(st.accent, p.dark) }
                                            else if st.update_state == chat_state::UPD_UP_TO_DATE { p.green_ink }
                                            else { p.faint };
                                        let _ = uc.child(ucp, kgpui::div(525203).h(dp(16, dpi)).w_full().text_left().truncate().foreground(upd_col, dp(12, dpi)), upd_sub[..]);
                                    };
                                    if st.update_state == chat_state::UPD_AVAILABLE {
                                        let _ = ur.child(urp, paint_tone(kgpui::div(525204).w(dp(116, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 525204, p.primary, p.primary_hover, p.primary_pressed)
                                            .foreground(p.on_primary, dp(12, dpi)).font_weight(600).on_click(ACT_INSTALL_UPDATE),
                                            str(theme::tr(zh, "Update v", "更新至 v"), st.update_release.latest_version[..]));
                                    } else if st.update_state == chat_state::UPD_READY_RESTART {
                                        let _ = ur.child(urp, paint_tone(kgpui::div(525204).w(dp(106, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 525204, p.primary, p.primary_hover, p.primary_pressed)
                                            .foreground(p.on_primary, dp(12, dpi)).font_weight(600).on_click(ACT_RESTART_UPDATED),
                                            theme::tr(zh, "Restart Now", "立即重启"));
                                    } else if st.update_state == chat_state::UPD_CHECKING || st.update_state == chat_state::UPD_DOWNLOADING {
                                        let _ = ur.child(urp, kgpui::div(525204).w(dp(96, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi))
                                            .bg(kgpui::rgba(ctrl_bg)).outline(kgpui::rgba(sep), dp(1, dpi)).foreground(p.faint, dp(12, dpi)),
                                            if st.update_state == chat_state::UPD_CHECKING { theme::tr(zh, "Checking…", "检查中…") } else { theme::tr(zh, "Updating…", "更新中…") });
                                    } else {
                                        let _ = ur.child(urp, paint_tone(kgpui::div(525204).w(dp(96, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 525204, ctrl_bg, ctrl_hv, p.line_strong)
                                            .outline(kgpui::rgba(rim), dp(1, dpi)).foreground(p.ink, dp(12, dpi)).on_click(ACT_CHECK_UPDATE),
                                            theme::tr(zh, "Check Updates", "检查更新"));
                                    }
                                    let _ = ur.child(urp, paint_tone(kgpui::div(525205).w(dp(84, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 525205, ctrl_bg, ctrl_hv, p.line_strong)
                                        .outline(kgpui::rgba(rim), dp(1, dpi)).foreground(p.ink, dp(12, dpi)).on_click(ACT_INTRO_REPLAY),
                                        theme::tr(zh, "Intro", "重播开屏"));
                                };
                                if st.update_state == chat_state::UPD_DOWNLOADING {
                                    let pct_clamped = if st.update_progress_pct < 4 { 4 } else if st.update_progress_pct > 100 { 100 } else { st.update_progress_pct };
                                    let track_w: f32 = if body > 128.0 { body - 84.0 } else { 140.0 };
                                    let fill_w:  f32 = track_w * (pct_clamped as f32) / 100.0;
                                    let _ = c8a.container(c8ap, kgpui::div(525206).row(dp(10, dpi)).items_center().h(dp(22, dpi)).w_full().flex_none(), "UpdateProgRow") { pr, prp =>
                                        let _ = pr.container(prp, kgpui::div(525207).relative().flex_1().h(dp(6, dpi)).rounded_full().overflow_hidden()
                                            .bg(kgpui::rgba(ctrl_bg)), "UpdateProgTrack") { pt, ptp =>
                                            let _ = pt.child(ptp, kgpui::div(525208).absolute().left(0).top(0).w(dp(fill_w, dpi)).h(dp(6, dpi)).rounded_full()
                                                .bg(kgpui::rgba(p.primary)), "");
                                        };
                                        let _ = pr.child(prp, kgpui::div(525210).w(dp(40, dpi)).h(dp(16, dpi)).flex_none().text_right()
                                            .foreground(p.strong, dp(11.5, dpi)).font_weight(600).font_mono(), str(pct_clamped, "%"));
                                    };
                                    var st_tele: u8[>..] = [];
                                    format_update_telemetry(st, st_tele);
                                    if st_tele.len > 0 {
                                        let _ = c8a.child(c8ap, kgpui::div(525213).h(dp(18, dpi)).pb(dp(6, dpi)).w_full().flex_none().text_left()
                                            .foreground(p.faint, dp(11, dpi)).font_mono(), st_tele[..]);
                                    }
                                }
                                if (st.update_state == chat_state::UPD_AVAILABLE || st.update_state == chat_state::UPD_READY_RESTART) && st.update_release.notes.len > 0 {
                                    let _ = c8a.container(c8ap, kgpui::div(525209).column(dp(4, dpi)).w_full().flex_none().p(dp(10, dpi)).mb(dp(10, dpi)).rounded(dp(8, dpi))
                                        .bg(kgpui::rgba(if st.dark { theme::hex(0x14151b) } else { theme::hex(0xf6f8fb) }))
                                        .outline(kgpui::rgba(sep), dp(1, dpi)), "ReleaseNotesCard") { rn, rnp =>
                                        let _ = rn.child(rnp, kgpui::div(525211).h(dp(16, dpi)).w_full().text_left()
                                            .foreground(p.strong, dp(11.5, dpi)).font_weight(600),
                                            str(theme::tr(zh, "What's new in v", "v"), st.update_release.latest_version[..], theme::tr(zh, "", " 更新说明")));
                                        release_notes(rn, rnp, NOTE_ABOUT_BASE, st.update_release.notes[..], st.accent, p, dpi);
                                    };
                                }
                            };
                            let _ = sv.child(svp, kgpui::div(5750).h(dp(18, dpi)).w_full().flex_none(), "");
                            let _ = sv.child(svp, kgpui::div(5751).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Feedback", "产品反馈"));
                            let _ = sv.container(svp, kgpui::div(57382).column(0).w_full().flex_none().px(dp(16, dpi)).py(dp(12, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "FeedbackCard") { c8b, c8bp =>
                                var disp_fb: u8[>..] = [];
                                format_input_display(st.in_feedback[..], theme::tr(zh, "Share feedback or report an issue…", "输入产品建议或问题反馈…"), active_field == FLD_FEEDBACK, disp_fb, if active_field == FLD_FEEDBACK { st.preedit[..] } else { "" });
                                let fb_ready = trim(st.in_feedback[..]).len > 0;
                                let _ = c8b.container(c8bp, kgpui::div(52521).row(dp(8, dpi)).items_center().h(dp(36, dpi)).w_full().flex_none(), "FeedbackRow") { fbr, fbp =>
                                    let fb_focus = active_field == FLD_FEEDBACK;
                                    let _ = fbr.child(fbp, kgpui::div(52522).h(dp(30, dpi)).flex_1().px(dp(9, dpi)).rounded(dp(7, dpi)).text_left().truncate()
                                        .bg(kgpui::rgba(ctrl_bg)).outline(kgpui::rgba(if fb_focus { p.primary } else { rim }), dp(1, dpi))
                                        .foreground(if st.in_feedback.len > 0 { p.strong } else { p.faint }, dp(12.5, dpi))
                                        .on_click(ACT_FIELD_BASE + FLD_FEEDBACK), disp_fb[..]);
                                    let _ = fbr.child(fbp, if fb_ready {
                                        paint_tone(kgpui::div(52523).w(dp(84, dpi)).h(dp(30, dpi)).rounded(dp(7, dpi)), 52523, p.primary, p.primary_hover, p.primary_pressed)
                                            .foreground(p.on_primary, dp(12, dpi)).font_weight(600).on_click(ACT_SUBMIT_FEEDBACK)
                                    } else {
                                        kgpui::div(52523).w(dp(84, dpi)).h(dp(30, dpi)).rounded(dp(7, dpi))
                                            .bg(kgpui::rgba(ctrl_bg)).outline(kgpui::rgba(sep), dp(1, dpi))
                                            .foreground(p.faint, dp(12, dpi)).font_weight(500)
                                    }, theme::tr(zh, "Submit", "提交"));
                                };
                            };
                        } else if page == 6 {
                            let _ = sv.child(svp, kgpui::div(5751).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Language", "语言与方向"));
                            let _ = sv.container(svp, kgpui::div(57361).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "LangCard") { c6a, c6ap =>
                                let _ = c6a.container(c6ap, kgpui::div(520).row(dp(12, dpi)).items_center().h(dp(60, dpi)).flex_none().w_full(), "Language") { lang, l =>
                                    let _ = lang.container(l, kgpui::div(5240).column(dp(3, dpi)).justify_center().flex_1().h_full(), "LangCopy") { lc, lcp =>
                                        let _ = lc.child(lcp, kgpui::div(524).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Interface language", "界面语言"));
                                        let _ = lc.child(lcp, kgpui::div(5241).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Defaults to your system locale.", "默认跟随系统语言，可随时手动切换。"));
                                    };
                                    let seg_act_bg = if st.dark { p.hover } else { theme::hex(0xffffff) };
                                    let lg_seg_w: f32 = if body < 460.0 { 224.0 } else { 268.0 };
                                    let lg_slot:  f32 = (lg_seg_w - 6.0) / 4.0;
                                    let lg_idx:   f32 = if !st.lang_manual { 0.0 }
                                        else if st.lang == message::LANG_ZH { 1.0 }
                                        else if st.lang == message::LANG_EN { 2.0 }
                                        else { 3.0 };
                                    let lg_x, lg_w, lg_st = motion::sample_glass_seg(motion::engine.seg_lang, lg_idx, 3.0, lg_slot);
                                    let lg_h = 24.0 * (1.0 - lg_st * 0.14);
                                    let lg_y = 3.0 + (24.0 - lg_h) * 0.5;
                                    let _ = lang.container(l, kgpui::div(5201).relative().row(0).items_center().w(dp(lg_seg_w, dpi)).h(dp(30, dpi)).padding(dp(3, dpi), dp(3, dpi))
                                        .rounded(dp(8, dpi)).bg(kgpui::rgba(ctrl_bg)).outline(kgpui::rgba(sep), dp(1, dpi)).flex_none(), "LangSeg") { seg, sp =>
                                        let _ = seg.child(sp, kgpui::div(52019).absolute().top(dp(lg_y, dpi)).left(dp(lg_x, dpi)).w(dp(lg_w, dpi)).h(dp(lg_h, dpi))
                                            .rounded(dp(6, dpi)).bg(kgpui::rgba(seg_act_bg)), "");
                                        for i in 4 {
                                            let active_lang = if i == 0 { !st.lang_manual }
                                                else if i == 1 { st.lang_manual && st.lang == message::LANG_ZH }
                                                else if i == 2 { st.lang_manual && st.lang == message::LANG_EN }
                                                else { st.lang_manual && st.lang == message::LANG_FA };
                                            let nid = if i == 0 { 528 } else if i == 1 { 522 } else if i == 2 { 525 } else { 526 };
                                            let act = if i == 0 { ACT_LANG_AUTO } else if i == 1 { ACT_LANG_ZH } else if i == 2 { ACT_LANG_EN } else { ACT_LANG_FA };
                                            let txt = if i == 0 { theme::tr(zh, "Auto", "自动") } else if i == 1 { "简体中文" } else if i == 2 { "English" } else { "فارسی" };
                                            let _ = seg.child(sp, kgpui::div(nid).flex_1().h(dp(24, dpi)).rounded(dp(5, dpi))
                                                .hover(kgpui::rgba(if active_lang { seg_act_bg } else { ctrl_hv }))
                                                .foreground(if active_lang { p.strong } else { p.muted }, dp(12, dpi))
                                                .font_weight(if active_lang { 600 } else { 400 })
                                                .on_click(act), txt);
                                        }
                                    };
                                };
                                let _ = c6a.child(c6ap, kgpui::div(5752).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                let _ = c6a.container(c6ap, kgpui::div(5270).row(dp(12, dpi)).items_center().h(dp(60, dpi)).flex_none().w_full(), "DirectionRow") { drow, drp =>
                                    let _ = drow.container(drp, kgpui::div(5272).column(dp(3, dpi)).justify_center().flex_1().h_full(), "DirCopy") { dc, dcp =>
                                        let _ = dc.child(dcp, kgpui::div(5273).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)),
                                            theme::tr(zh, "Layout & text direction", "界面与文字方向"));
                                        let _ = dc.child(dcp, kgpui::div(5274).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)),
                                            theme::tr(zh, "Follows language automatically (RTL for Persian), or override manually.", "默认随语言自动切换（波斯语自动从右到左），也可手动指定。"));
                                    };
                                    let seg_act_bg2 = if st.dark { p.hover } else { theme::hex(0xffffff) };
                                    let rt_idx: f32 = st.rtl_mode as f32;
                                    let rt_x, rt_w, rt_st = motion::sample_glass_seg(motion::engine.seg_rtl, rt_idx, 3.0, seg_slot);
                                    let rt_h = 24.0 * (1.0 - rt_st * 0.14);
                                    let rt_y = 3.0 + (24.0 - rt_h) * 0.5;
                                    let _ = drow.container(drp, kgpui::div(5271).relative().row(0).items_center().w(dp(seg_w, dpi)).h(dp(30, dpi)).padding(dp(3, dpi), dp(3, dpi))
                                        .rounded(dp(8, dpi)).bg(kgpui::rgba(ctrl_bg)).outline(kgpui::rgba(sep), dp(1, dpi)).flex_none(), "DirSeg") { seg, sp =>
                                        let _ = seg.child(sp, kgpui::div(52719).absolute().top(dp(rt_y, dpi)).left(dp(rt_x, dpi)).w(dp(rt_w, dpi)).h(dp(rt_h, dpi))
                                            .rounded(dp(6, dpi)).bg(kgpui::rgba(seg_act_bg2)), "");
                                        for i in 3 {
                                            let active_rt = st.rtl_mode == i;
                                            let nid = 5275 + i;
                                            let act = if i == 0 { ACT_RTL_AUTO } else if i == 1 { ACT_RTL_LTR } else { ACT_RTL_RTL };
                                            let txt = if i == 0 { theme::tr(zh, "Auto", "自动") }
                                                else if i == 1 { theme::tr(zh, "LTR", "从左到右") }
                                                else { theme::tr(zh, "RTL", "从右到左") };
                                            let _ = seg.child(sp, kgpui::div(nid).flex_1().h(dp(24, dpi)).rounded(dp(5, dpi))
                                                .hover(kgpui::rgba(if active_rt { seg_act_bg2 } else { ctrl_hv }))
                                                .foreground(if active_rt { p.strong } else { p.muted }, dp(11.5, dpi))
                                                .font_weight(if active_rt { 600 } else { 400 })
                                                .on_click(act), txt);
                                        }
                                    };
                                };
                            };
                            let _ = sv.child(svp, kgpui::div(5755).h(dp(18, dpi)).w_full().flex_none(), "");
                            let _ = sv.child(svp, kgpui::div(5756).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Message Translation", "消息翻译"));
                            let _ = sv.container(svp, kgpui::div(57362).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "TranslateCard") { c6b, c6bp =>
                                let _ = c6b.container(c6bp, kgpui::div(5290).column(dp(8, dpi)).py(dp(14, dpi)).flex_none().w_full(), "TranslateCfg") { tc, tcp =>
                                    let _ = tc.child(tcp, kgpui::div(5291).h(dp(20, dpi)).w_full().text_left().truncate()
                                        .foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Zhipu AI API Key (GLM-4-Flash, Free)", "智谱免费翻译 API Key（GLM-4-Flash）"));
                                    let _ = tc.child(tcp, kgpui::div(5292).h(dp(16, dpi)).w_full().text_left().truncate()
                                        .foreground(p.faint, dp(12, dpi)),
                                        theme::tr(zh, "Optional. Leave empty to use the built-in free translator, or paste a key from open.bigmodel.cn.",
                                            "可选：填入智谱开放平台（open.bigmodel.cn）免费 Key；留空时自动使用内置免费翻译。"));
                                    let _ = tc.container(tcp, kgpui::div(5293).row(dp(8, dpi)).items_center().h(dp(34, dpi)).w_full(), "ZhipuKeyRow") { zkr, zkrp =>
                                        var zdisp: u8[>..] = [];
                                        if st.in_zhipu_key.len > 0 && active_field != FLD_ZHIPU_KEY {
                                            let klen = st.in_zhipu_key.len;
                                            if klen > 8 {
                                                zdisp.append(st.in_zhipu_key[0..4]);
                                                zdisp.append("••••••••");
                                                zdisp.append(st.in_zhipu_key[(klen - 4)..klen]);
                                            } else {
                                                zdisp.append("••••••••");
                                            }
                                        } else {
                                            format_input_display(st.in_zhipu_key[..], theme::tr(zh, "Paste Zhipu API Key (optional)", "粘贴智谱 API Key（可选）"),
                                                active_field == FLD_ZHIPU_KEY, zdisp, if active_field == FLD_ZHIPU_KEY { st.preedit[..] } else { "" });
                                        }
                                        let _ = zkr.child(zkrp, input_el(5294, FLD_ZHIPU_KEY, active_field, st.in_zhipu_key.len > 0, p, dpi)
                                            .flex_1().h(dp(32, dpi)).font_mono(), zdisp[..]);
                                        let _ = zkr.child(zkrp, paint_tone(kgpui::div(5295).w(dp(64, dpi)).h(dp(32, dpi)).flex_none().rounded(dp(7, dpi)),
                                            5295, ctrl_bg, ctrl_hv, p.chip).outline(kgpui::rgba(sep), dp(1, dpi))
                                            .foreground(p.strong, dp(12.5, dpi)).font_weight(500).on_click(ACT_SAVE_ZHIPU_KEY),
                                            theme::tr(zh, "Save", "保存"));
                                    };
                                };
                                let _ = c6b.child(c6bp, kgpui::div(5763).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                pref_switch(c6b, c6bp, 53010, ACT_VOICE_AUTO_TR,
                                    theme::tr(zh, "Auto-translate voice input", "语音输入后自动翻译"),
                                    theme::tr(zh, "Automatically open live translation preview after speech-to-text finishes.",
                                        "语音转文字完成后自动弹出翻译预览，一键发送英文或波斯语译文。"),
                                    st.voice_auto_translate, p, dpi);
                            };
                        } else if page == 7 {
                            let _ = sv.child(svp, kgpui::div(5759).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Voice Input", "语音识别与设备"));
                            let _ = sv.container(svp, kgpui::div(57371).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "VoiceDevCard") { c7a, c7ap =>
                                let _ = c7a.container(c7ap, kgpui::div(52960).row(dp(12, dpi)).items_center().h(dp(60, dpi)).flex_none().w_full(), "VoiceEngRow") { vr, vrp =>
                                    let _ = vr.container(vrp, kgpui::div(52961).column(dp(3, dpi)).justify_center().flex_1().h_full(), "VoiceEngCopy") { vc, vcp =>
                                        let _ = vc.child(vcp, kgpui::div(52962).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)),
                                            theme::tr(zh, "Speech engine", "语音识别引擎"));
                                        let _ = vc.child(vcp, kgpui::div(52963).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)),
                                            if st.voice_engine == voice::ENGINE_ZHIPU { theme::tr(zh, "Audio sent to provider", "录音发送至云端服务商") }
                                            else if st.voice_engine == voice::ENGINE_SYSTEM { theme::tr(zh, "Apple Speech · no model needed", "系统识别，无需下载模型") }
                                            else { theme::tr(zh, "Local first, then system", "优先离线模型，其次系统识别") });
                                    };
                                    let seg_act_v = if st.dark { p.hover } else { theme::hex(0xffffff) };
                                    let ve_idx: f32 = st.voice_engine as f32;
                                    let ve_x, ve_w, ve_st = motion::sample_glass_seg(motion::engine.seg_voice, ve_idx, 3.0, seg_slot);
                                    let ve_h = 24.0 * (1.0 - ve_st * 0.14);
                                    let ve_y = 3.0 + (24.0 - ve_h) * 0.5;
                                    let _ = vr.container(vrp, kgpui::div(52964).relative().row(0).items_center().w(dp(seg_w, dpi)).h(dp(30, dpi)).padding(dp(3, dpi), dp(3, dpi))
                                        .rounded(dp(8, dpi)).bg(kgpui::rgba(ctrl_bg)).outline(kgpui::rgba(sep), dp(1, dpi)).flex_none(), "VoiceEngSeg") { seg, sp =>
                                        let _ = seg.child(sp, kgpui::div(52969).absolute().top(dp(ve_y, dpi)).left(dp(ve_x, dpi)).w(dp(ve_w, dpi)).h(dp(ve_h, dpi))
                                            .rounded(dp(6, dpi)).bg(kgpui::rgba(seg_act_v)), "");
                                        for i in 3 {
                                            let act_ve = st.voice_engine == i;
                                            let nid = 52965 + i;
                                            let act = if i == 0 { ACT_VOICE_ENG_AUTO } else if i == 1 { ACT_VOICE_ENG_SYS } else { ACT_VOICE_ENG_ZHIPU };
                                            let txt = if i == 0 { theme::tr(zh, "Auto", "自动") }
                                                else if i == 1 { theme::tr(zh, "System", "系统内置") }
                                                else { theme::tr(zh, "Zhipu ASR", "智谱 ASR") };
                                            let _ = seg.child(sp, kgpui::div(nid).flex_1().h(dp(24, dpi)).rounded(dp(5, dpi))
                                                .hover(kgpui::rgba(if act_ve { seg_act_v } else { ctrl_hv }))
                                                .foreground(if act_ve { p.strong } else { p.muted }, dp(11.5, dpi))
                                                .font_weight(if act_ve { 600 } else { 400 })
                                                .on_click(act), txt);
                                        }
                                    };
                                };
                                let _ = c7a.child(c7ap, kgpui::div(5761).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                let _ = c7a.container(c7ap, kgpui::div(52970).row(dp(12, dpi)).items_center().h(dp(60, dpi)).flex_none().w_full(), "VoiceMicRow") { mr, mrp =>
                                    let _ = mr.container(mrp, kgpui::div(52971).column(dp(3, dpi)).justify_center().flex_1().h_full(), "VoiceMicCopy") { mc, mcp =>
                                        let _ = mc.child(mcp, kgpui::div(52972).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)),
                                            theme::tr(zh, "Microphone", "麦克风输入"));
                                        let _ = mc.child(mcp, kgpui::div(52973).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)),
                                            theme::tr(zh, "Select audio input device for voice-to-text dictation.",
                                                "选择语音输入文字使用的麦克风设备（点击切换，按住 Fn / ⌘D 说话）。"));
                                    };
                                    let mic_lbl: u8[>..] = if st.voice_device.len > 0 { str(st.voice_device[..]) }
                                        else { str(theme::tr(zh, "System default", "系统默认")) };
                                    let _ = mr.child(mrp, paint_tone(kgpui::div(52974).w(dp(186, dpi)).h(dp(30, dpi)).px(dp(10, dpi)).flex_none().rounded(dp(8, dpi)),
                                        52974, ctrl_bg, ctrl_hv, p.chip).outline(kgpui::rgba(sep), dp(1, dpi))
                                        .foreground(p.strong, dp(12, dpi)).truncate().on_click(ACT_VOICE_DEV_CYCLE), mic_lbl[..]);
                                };
                            };
                            let _ = sv.child(svp, kgpui::div(5762).h(dp(18, dpi)).w_full().flex_none(), "");
                            let _ = sv.container(svp, kgpui::div(52975).row(dp(6, dpi)).items_center().h(dp(26, dpi)).w_full().px(dp(4, dpi)).flex_none(), "VoiceModelHead") { vmt, vmtp =>
                                icon_box(vmt, vmtp, 935, IC_TINT_ACCENT, 1, 13.5, dpi);
                                let _ = vmt.child(vmtp, kgpui::div(52977).h(dp(18, dpi)).flex_1().text_left().truncate().foreground(p.muted, dp(12.5, dpi)).font_weight(600),
                                    theme::tr(zh, "Speech models", "离线语音模型"));
                            };
                            let _ = sv.container(svp, kgpui::div(57372).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "VoiceModelsCard") { c7b, c7bp =>
                                let _ = c7b.container(c7bp, kgpui::div(57624).row(dp(8, dpi)).items_center().h(dp(60, dpi)).w_full().flex_none(), "LocalSetup") { setup, sp =>
                                    let _ = setup.child(sp, kgpui::div(52978).flex_1().h(dp(48, dpi)).text_left().whitespace_normal().foreground(p.muted, dp(12, dpi)),
                                        if !st.voice_cli_ready { theme::tr(zh, "Offline input needs whisper-cli. Install it, then recheck.", "离线识别需要 whisper-cli，安装后请重新检测。") }
                                        else { theme::tr(zh, "Auto uses the selected model locally. Downloads are SHA-256 verified.", "自动模式优先使用所选模型，录音留在本机。下载后自动校验 SHA-256。") });
                                    if !st.voice_cli_ready {
                                        let _ = setup.child(sp, btn_w(57625, ACT_WHISPER_HELP, false, 88, p, dpi), theme::tr(zh, "Guide", "安装指南"));
                                        let _ = setup.child(sp, btn_w(57626, ACT_REFRESH_MODELS, false, 78, p, dpi), theme::tr(zh, "Recheck", "重新检测"));
                                    }
                                };
                                if !st.voice_cli_ready && is_macos_host() {
                                    let _ = c7b.container(c7bp, kgpui::div(57627).row(dp(8, dpi)).items_center().h(dp(38, dpi)).w_full().flex_none(), "InstallCommand") { cmd, cp =>
                                        let _ = cmd.child(cp, kgpui::div(57628).flex_1().h(dp(28, dpi)).rounded(dp(6, dpi)).bg(kgpui::rgba(ctrl_bg))
                                            .px(dp(8, dpi)).text_left().font_mono().foreground(p.ink, dp(12, dpi)), "brew install whisper.cpp");
                                        let _ = cmd.child(cp, btn_w(57629, ACT_COPY_WHISPER_INSTALL, false, 100, p, dpi), theme::tr(zh, "Copy command", "复制安装命令"));
                                    };
                                }
                                let _ = c7b.child(c7bp, kgpui::div(57620).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                for mi in 3 {
                                    let m_inst = st.voice_model_installed[mi];
                                    let m_dl = st.voice_dl_idx == mi;
                                    let m_active = m_inst && st.voice_model_idx == mi;
                                    let failed = st.voice_failed_model == mi;
                                    let mb: i64 = 52980 + mi * 10;
                                    let m_desc = if failed { theme::tr(zh, "Install failed · retry download", "安装失败，请重试下载") } else if mi == 0 {
                                        theme::tr(zh, "74 MB · Fastest · 99 languages", "74 MB · 极速轻量 · 支持 99 种语言")
                                    } else if mi == 1 {
                                        theme::tr(zh, "141 MB · Recommended · Balanced", "141 MB · 推荐 · 速度与准确度均衡")
                                    } else {
                                        theme::tr(zh, "181 MB · High accuracy · 99 languages", "181 MB · 高准确度量化版 · 支持 99 种语言")
                                    };
                                    let row_h: f32 = if m_dl { 68.0 } else { 56.0 };
                                    let _ = c7b.container(c7bp, kgpui::div(mb).row(dp(10, dpi)).items_center().h(dp(row_h, dpi)).flex_none().w_full(), "VoiceModelRow") { mr, mrp =>
                                        let _ = mr.container(mrp, kgpui::div(mb + 1).column(dp(3, dpi)).justify_center().flex_1().h_full(), "VoiceModelCopy") { mc, mcp =>
                                            let _ = mc.container(mcp, kgpui::div(mb + 2).row(dp(6, dpi)).items_center().h(dp(20, dpi)).w_full(), "VoiceModelTitleRow") { mt, mtp =>
                                                let _ = mt.child(mtp, kgpui::div(mb + 3).h(dp(20, dpi)).text_left().foreground(p.strong, dp(13.5, dpi)).font_weight(500),
                                                    voice::model_name(mi as! i32));
                                                if m_active {
                                                    let badge_bg = mix_color(p.green_ink, p.panel, if st.dark { 0.80 } else { 0.86 });
                                                    let _ = mt.child(mtp, kgpui::div(mb + 4).w(dp(52, dpi)).h(dp(18, dpi)).flex_none().rounded(dp(4, dpi))
                                                        .bg(kgpui::rgba(badge_bg)).foreground(p.green_ink, dp(10.5, dpi)).font_weight(600),
                                                        if st.voice_cli_ready && st.voice_engine == voice::ENGINE_AUTO { theme::tr(zh, "In use", "使用中") } else { theme::tr(zh, "Selected", "已选择") });
                                                }
                                            };
                                            if m_dl {
                                                let tot = if st.voice_dl_total > 0 { st.voice_dl_total } else { voice::model_size(mi as! i32) };
                                                let pct_f: f32 = if tot > 0 {
                                                    let r = (st.voice_dl_done as f32) / (tot as f32);
                                                    if r > 1.0 { 1.0 } else if r < 0.0 { 0.0 } else { r }
                                                } else { 0.05 };
                                                let done_mb10 = (st.voice_dl_done * 10) / 1048576;
                                                let tot_mb10 = (tot * 10) / 1048576;
                                                let spd_mb10 = (st.voice_dl_bps * 10) / 1048576;
                                                let prog_lbl: u8[>..] = if st.voice_dl_done == 0 { str(theme::tr(zh, "Connecting…", "正在连接…")) }
                                                else if st.voice_dl_done >= tot { str(theme::tr(zh, "Verifying…", "正在校验…")) }
                                                else if spd_mb10 > 0 {
                                                    str(done_mb10 / 10, ".", done_mb10 % 10, " / ", tot_mb10 / 10, ".", tot_mb10 % 10,
                                                        " MB · ", spd_mb10 / 10, ".", spd_mb10 % 10, " MB/s")
                                                } else {
                                                    str(done_mb10 / 10, ".", done_mb10 % 10, " / ", tot_mb10 / 10, ".", tot_mb10 % 10, " MB")
                                                };
                                                let _ = mc.child(mcp, kgpui::div(mb + 5).h(dp(15, dpi)).w_full().text_left().truncate().foreground(p.primary, dp(11.5, dpi)).font_mono(),
                                                    prog_lbl[..]);
                                                let track_w: f32 = 220.0;
                                                let fill_w:  f32 = track_w * pct_f;
                                                let _ = mc.container(mcp, kgpui::div(mb + 6).w(dp(track_w, dpi)).h(dp(5, dpi)).rounded_full()
                                                    .bg(kgpui::rgba(ctrl_bg)).overflow_hidden(), "VoiceDlTrack") { trk, trkp =>
                                                    let _ = trk.child(trkp, kgpui::div(mb + 7).w(dp(fill_w, dpi)).h_full().rounded_full().bg(kgpui::rgba(p.primary)), "");
                                                };
                                            } else {
                                                let _ = mc.child(mcp, kgpui::div(mb + 5).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), m_desc);
                                            }
                                        };
                                        if m_dl {
                                            let _ = mr.child(mrp, paint_tone(kgpui::div(mb + 8).w(dp(72, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)).flex_none(),
                                                mb + 8, ctrl_bg, ctrl_hv, p.chip).outline(kgpui::rgba(sep), dp(1, dpi))
                                                .foreground(p.muted, dp(12, dpi)).on_click(ACT_VOICE_DL_CANCEL), theme::tr(zh, "Cancel", "取消"));
                                        } else if m_inst {
                                            if !m_active {
                                                let _ = mr.child(mrp, paint_tone(kgpui::div(mb + 8).w(dp(64, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)).flex_none(),
                                                    mb + 8, p.primary, p.primary_hover, p.primary_pressed)
                                                    .foreground(p.on_primary, dp(12, dpi)).font_weight(500).on_click(ACT_VOICE_USE_BASE + mi),
                                                    theme::tr(zh, "Use", "启用"));
                                            }
                                            let rm_el = paint_tone(kgpui::div(mb + 9).w(dp(74, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)).flex_none(),
                                                mb + 9, ctrl_bg, ctrl_hv, p.chip).outline(kgpui::rgba(sep), dp(1, dpi)).on_click(ACT_VOICE_RM_BASE + mi);
                                            icon_btn(mr, mrp, rm_el, 908, IC_TINT_DANGER, 5 + mi, theme::tr(zh, "Remove", "删除"), p.danger, 12.0, 12.5, 500, dpi);
                                        } else {
                                            let busy_other = st.voice_dl_idx >= 0;
                                            let dl_btn = kgpui::div(mb + 8).w(dp(86, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)).flex_none();
                                            if busy_other {
                                                icon_btn(mr, mrp, dl_btn.bg(kgpui::rgba(ctrl_bg)), 918, IC_TINT_MUTED, 2 + mi,
                                                    theme::tr(zh, "Download", "下载"), p.faint, 12.0, 12.5, 500, dpi);
                                            } else {
                                                let dl_el = paint_tone(dl_btn, mb + 8, ctrl_bg, ctrl_hv, p.chip).outline(kgpui::rgba(sep), dp(1, dpi))
                                                    .on_click(ACT_VOICE_DL_BASE + mi);
                                                icon_btn(mr, mrp, dl_el, 918, IC_TINT_ACCENT, 2 + mi,
                                                    if failed { theme::tr(zh, "Retry", "重试") } else { theme::tr(zh, "Download", "下载") }, p.primary, 12.0, 12.5, 500, dpi);
                                            }
                                        }
                                    };
                                    if mi < 2 {
                                        let _ = c7b.child(c7bp, kgpui::div(57621 + mi).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                    }
                                }
                            };
                        } else {
                            let _ = sv.child(svp, kgpui::div(579).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Appearance", "主题与色彩"));
                            let _ = sv.container(svp, kgpui::div(57321).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "ThemeCard") { c2a, c2ap =>
                                let _ = c2a.container(c2ap, kgpui::div(5210).row(dp(12, dpi)).items_center().h(dp(60, dpi)).flex_none().w_full(), "ThemeRow") { trw, trp =>
                                    let _ = trw.container(trp, kgpui::div(5211).column(dp(3, dpi)).justify_center().flex_1().h_full(), "ThemeCopy") { tc, tcp =>
                                        let _ = tc.child(tcp, kgpui::div(5212).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Appearance", "外观主题"));
                                        let _ = tc.child(tcp, kgpui::div(5213).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Follow system appearance or lock dark/light mode.", "支持跟随系统外观或手动锁定。"));
                                    };
                                    let seg_act_bg = if st.dark { p.hover } else { theme::hex(0xffffff) };
                                    let tm_idx: f32 = if st.theme_mode == 1 { 1.0 } else if st.theme_mode == 2 { 2.0 } else { 0.0 };
                                    let tm_x, tm_w, tm_st = motion::sample_glass_seg(motion::engine.seg_theme, tm_idx, 3.0, seg_slot);
                                    let tm_h = 24.0 * (1.0 - tm_st * 0.14);
                                    let tm_y = 3.0 + (24.0 - tm_h) * 0.5;
                                    let _ = trw.container(trp, kgpui::div(5214).relative().row(0).items_center().w(dp(seg_w, dpi)).h(dp(30, dpi)).padding(dp(3, dpi), dp(3, dpi))
                                        .rounded(dp(8, dpi)).bg(kgpui::rgba(ctrl_bg)).outline(kgpui::rgba(sep), dp(1, dpi)).flex_none(), "ThemeSeg") { seg, sp =>
                                        let _ = seg.child(sp, kgpui::div(52149).absolute().top(dp(tm_y, dpi)).left(dp(tm_x, dpi)).w(dp(tm_w, dpi)).h(dp(tm_h, dpi))
                                            .rounded(dp(6, dpi)).bg(kgpui::rgba(seg_act_bg)), "");
                                        for i in 3 {
                                            let act_t = if i == 0 { st.theme_mode == 0 } else if i == 1 { st.theme_mode == 1 } else { st.theme_mode == 2 };
                                            let nid = if i == 0 { 5215 } else if i == 1 { 521 } else { 5216 };
                                            let act = if i == 0 { ACT_THEME_AUTO } else if i == 1 { ACT_THEME_DARK } else { ACT_THEME_LIGHT };
                                            let txt = if i == 0 { theme::tr(zh, "Auto", "跟随系统") } else if i == 1 { theme::tr(zh, "Dark", "深色") } else { theme::tr(zh, "Light", "浅色") };
                                            let _ = seg.child(sp, kgpui::div(nid).flex_1().h(dp(24, dpi)).rounded(dp(5, dpi))
                                                .hover(kgpui::rgba(if act_t { seg_act_bg } else { ctrl_hv }))
                                                .foreground(if act_t { p.strong } else { p.muted }, dp(12, dpi))
                                                .font_weight(if act_t { 600 } else { 400 }).on_click(act), txt);
                                        }
                                    };
                                };
                                let _ = c2a.child(c2ap, kgpui::div(5742).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                let _ = c2a.container(c2ap, kgpui::div(5050).row(dp(12, dpi)).items_center().w_full().h(dp(60, dpi)).flex_none(), "AccentRowWrap") { aw, awp =>
                                    let _ = aw.container(awp, kgpui::div(5060).column(dp(3, dpi)).justify_center().flex_1().h_full(), "AccentCopy") { ac, acp =>
                                        let _ = ac.child(acp, kgpui::div(506).h(dp(20, dpi)).w_full().text_left().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Accent color", "强调色"));
                                        let _ = ac.child(acp, kgpui::div(5061).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Highlight tint for bubbles, buttons, and active icons.", "用于发出气泡、按钮与激活图标的高亮色。"));
                                    };
                                    let _ = aw.container(awp, kgpui::div(505).row(dp(10, dpi)).items_center().h(dp(28, dpi)).flex_none(), "AccentRow") { colors, c =>
                                        for i in 6 {
                                            let color = theme::accent_color(i as! i32, st.dark);
                                            let dot = kgpui::div(510 + i).w(dp(20, dpi)).h(dp(20, dpi)).rounded_full()
                                                .bg(kgpui::rgba(color)).on_click(ACT_ACCENT_BASE + i);
                                            let _ = colors.child(c, if st.accent == i {
                                                dot.outline(kgpui::rgba(if st.dark && i == 0 { theme::hex(0x888888) } else if st.dark { theme::hex(0xffffff) } else { theme::hex(0x171717) }), dp(2, dpi))
                                                    .foreground(p.on_primary, dp(11, dpi))
                                            } else if i == 0 && st.dark {
                                                dot.outline(kgpui::rgba(theme::hex(0xffffff), 0.24), dp(1, dpi))
                                            } else { dot },
                                                "", theme::accent_label(i as! i32, zh));
                                        }
                                    };
                                };
                            };
                            let _ = sv.child(svp, kgpui::div(57414).h(dp(18, dpi)).w_full().flex_none(), "");
                            let _ = sv.child(svp, kgpui::div(574140).h(dp(26, dpi)).w_full().flex_none().text_left().px(dp(4, dpi))
                                .foreground(p.muted, dp(12.5, dpi)).font_weight(600), theme::tr(zh, "Reading & Motion", "阅读与动效"));
                            let _ = sv.container(svp, kgpui::div(57322).column(0).w_full().flex_none().px(dp(16, dpi))
                                .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(sep), dp(1, dpi)), "ReadingCard") { c2b, c2bp =>
                                let _ = c2b.container(c2bp, kgpui::div(5217).row(dp(12, dpi)).items_center().h(dp(58, dpi)).flex_none().w_full(), "FontSizeRow") { fsr, fsp =>
                                    let _ = fsr.container(fsp, kgpui::div(5218).column(dp(2, dpi)).justify_center().flex_1().h_full(), "FontCopy") { fc, fcp =>
                                        let _ = fc.child(fcp, kgpui::div(5219).h(dp(20, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)), theme::tr(zh, "Message text size", "消息字号"));
                                        let _ = fc.child(fcp, kgpui::div(5220).h(dp(16, dpi)).w_full().text_left().truncate().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Adjust bubble reading size.", "调整聊天消息阅读字号。"));
                                    };
                                    let seg_act_bg = if st.dark { p.hover } else { theme::hex(0xffffff) };
                                    let fs_idx: f32 = if st.font_size_level <= 0 { 0.0 } else if st.font_size_level >= 2 { 2.0 } else { 1.0 };
                                    let fs_x, fs_w, fs_st = motion::sample_glass_seg(motion::engine.seg_font, fs_idx, 3.0, seg_slot);
                                    let fs_h = 24.0 * (1.0 - fs_st * 0.14);
                                    let fs_y = 3.0 + (24.0 - fs_h) * 0.5;
                                    let _ = fsr.container(fsp, kgpui::div(5221).relative().row(0).items_center().w(dp(seg_w, dpi)).h(dp(30, dpi)).padding(dp(3, dpi), dp(3, dpi))
                                        .rounded(dp(8, dpi)).bg(kgpui::rgba(ctrl_bg)).outline(kgpui::rgba(sep), dp(1, dpi)).flex_none(), "FontSeg") { seg, sp =>
                                        let _ = seg.child(sp, kgpui::div(52219).absolute().top(dp(fs_y, dpi)).left(dp(fs_x, dpi)).w(dp(fs_w, dpi)).h(dp(fs_h, dpi))
                                            .rounded(dp(6, dpi)).bg(kgpui::rgba(seg_act_bg)), "");
                                        for i in 3 {
                                            let act_f = st.font_size_level == i;
                                            let txt = if i == 0 { theme::tr(zh, "Small", "较小") } else if i == 1 { theme::tr(zh, "Default", "标准") } else { theme::tr(zh, "Large", "较大") };
                                            let _ = seg.child(sp, kgpui::div(5222 + i).flex_1().h(dp(24, dpi)).rounded(dp(5, dpi))
                                                .hover(kgpui::rgba(if act_f { seg_act_bg } else { ctrl_hv }))
                                                .foreground(if act_f { p.strong } else { p.muted }, dp(12, dpi))
                                                .font_weight(if act_f { 600 } else { 400 }).on_click(ACT_FONT_SIZE_BASE + i), txt);
                                        }
                                    };
                                };
                                let _ = c2b.child(c2bp, kgpui::div(57415).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                pref_switch(c2b, c2bp, 5229, ACT_TOGGLE_DENSITY, theme::tr(zh, "Compact density", "紧凑消息间距"),
                                    theme::tr(zh, "Fit more messages on screen with tighter vertical spacing.", "收紧消息气泡与列表间距，一屏显示更多内容。"), st.compact_density, p, dpi);
                                let _ = c2b.child(c2bp, kgpui::div(5741).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(sep)), "");
                                pref_switch(c2b, c2bp, 523, ACT_TOGGLE_MOTION, theme::tr(zh, "Reduce motion", "减少动效"),
                                    theme::tr(zh, "Minimize subtle background and hover transitions.", "减少过渡与背景微动效。"), st.reduced_motion, p, dpi);
                            };
                        }
                    };
                };
            };
            if page == 1 && st.confirm_logout {
                let pop_w: f32 = 312.0;
                let pop_h: f32 = 136.0;
                let pop_x: f32 = rail + (right_w - pop_w) * 0.5;
                let pop_y: f32 = if height > pop_h + 80.0 { (height - pop_h) * 0.5 } else { 32.0 };
                let pop_bg = if st.dark { theme::hex(0x1b1c22) } else { theme::hex(0xffffff) };
                let pop_rim = if st.dark { theme::hex(0x343642) } else { p.line_strong };
                let _ = root.child(r, kgpui::div(508690).absolute().left(0).top(0).w_full().h_full()
                    .bg(kgpui::rgba(theme::hex(0x000000), if st.dark { 0.42 } else { 0.22 })).on_click(ACT_LOGOUT_CANCEL), "");
                let _ = root.container(r, elevate_popover(kgpui::div(508692).absolute().left(dp(pop_x, dpi)).top(dp(pop_y, dpi))
                    .w(dp(pop_w, dpi)).h(dp(pop_h, dpi)).column(dp(10, dpi)).padding(dp(16, dpi), dp(16, dpi))
                    .rounded(dp(12, dpi)).bg(kgpui::rgba(pop_bg)).outline(kgpui::rgba(pop_rim), dp(1, dpi))
                    .occlude().on_click(ACT_LOGOUT_KEEP), st.dark, dpi), "LogoutPopConfirm") { pc, pcp =>
                    let _ = pc.container(pcp, kgpui::div(508693).row(dp(8, dpi)).items_center().h(dp(20, dpi)).w_full(), "PopHead") { ph, php =>
                        let _ = ph.child(php, kgpui::div(5086931).w(dp(18, dpi)).h(dp(18, dpi)).rounded_full()
                            .bg(kgpui::rgba(p.danger, if st.dark { 0.20 } else { 0.14 }))
                            .foreground(p.danger, dp(11.5, dpi)).font_weight(700), "!");
                        let _ = ph.child(php, kgpui::div(5086932).flex_1().h(dp(20, dpi)).text_left().truncate()
                            .foreground(p.strong, dp(13.5, dpi)).font_weight(600),
                            theme::tr(zh, "Sign out of KChat?", "确认退出登录？"));
                    };
                    let _ = pc.child(pcp, kgpui::div(508694).w_full().flex_1().text_left().whitespace_normal()
                        .foreground(p.muted, dp(12, dpi)),
                        theme::tr(zh, "This device's session token will be revoked. Sign in again with your wallet.",
                                  "本机会话凭证将立即吊销，下次需重新通过钱包签名登录。"));
                    let _ = pc.container(pcp, kgpui::div(508695).row(dp(8, dpi)).items_center().justify_end().h(dp(28, dpi)).w_full(), "PopActions") { pa, pap =>
                        let _ = pa.child(pap, paint_tone(kgpui::div(508696).w(dp(64, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 508696, ctrl_bg, ctrl_hv, p.line_strong)
                            .outline(kgpui::rgba(rim), dp(1, dpi)).foreground(p.ink, dp(12, dpi)).on_click(ACT_LOGOUT_CANCEL),
                            theme::tr(zh, "Cancel", "取消"));
                        let danger_hv = if st.dark { theme::hex(0xe05858) } else { theme::hex(0x991b1b) };
                        let _ = pa.child(pap, paint_tone(kgpui::div(508697).w(dp(82, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 508697, p.danger, danger_hv, danger_hv)
                            .foreground(theme::hex(0xffffff), dp(12, dpi)).font_weight(600).on_click(ACT_LOGOUT),
                            theme::tr(zh, "Sign out", "确认退出"));
                    };
                };
            }
        };
    };
}

fn first_directory_result(st: const chat_state::KChatState&) -> i64 {
    if st.directory_query.len == 0 || (st.contacts_tab != chat_state::TAB_FRIENDS && st.contacts_tab != chat_state::TAB_GROUPS) { return 0; }
    for part in 2 {
        let groups = (st.contacts_tab == chat_state::TAB_GROUPS) == (part == 0);
        let n = if groups { st.groups.len } else { st.friends.len };
        for i in n {
            if directory_match(st, groups, i, st.directory_query[..]) {
                return (if part == 0 { ACT_DIRECTORY_BASE } else { ACT_OTHER_DIRECTORY }) + i;
            }
        }
    }
    return 0;
}

fn contact_profile(pane: kgpui::Elements&, pp: i64, st: const chat_state::KChatState&, i: i64,
                   active_field: i32, p: const theme::Palette&, dpi: f32) {
    let zh = st.zh;
    let u = st.friends[i];
    let name = directory_name(st, false, i);
    let account = if u.account.len > 0 { u.account[..] } else { u.user_id[..] };
    var initials: u8[>..] = [];
    avatar_label(name, initials);
    let card_bg = if st.dark { theme::hex(0x18181c) } else { theme::hex(0xffffff) };
    let card_rim = if st.dark { theme::hex(0x2c2c34) } else { p.line_strong };
    var disp_acc: u8[>..] = [];
    if starts_with(account, "0x") && account.len > 18 { short_wallet(account, disp_acc); } else { disp_acc.append(account); }
    let cf = motion::sample_contact_fade(motion::conv_hash(u.user_id[..], 1));
    let _ = pane.container(pp, kgpui::div(3400).column(0).w_full().max_w(dp(408, dpi)).padding(dp(24, dpi), dp(18, dpi))
        .rounded(dp(12, dpi)).bg(kgpui::rgba(card_bg)).outline(kgpui::rgba(card_rim), dp(1, dpi)).opacity(0.4 + 0.6 * cf), "Contact") { card, c =>
        let _ = card.container(c, kgpui::div(3401).row(dp(16, dpi)).items_center().w_full().h(dp(92, dpi)), "Identity") { head, h =>
            let _ = head.child(h, avatar(323, name, dpi, u.user_id[..]).w(dp(64, dpi)).h(dp(64, dpi)).rounded(dp(10, dpi)).foreground(theme::hex(0xffffff), dp(22, dpi)), initials[..]);
            let _ = head.container(h, kgpui::div(3402).column(dp(4, dpi)).justify_center().flex_1().h_full(), "Names") { names, n =>
                let _ = names.child(n, kgpui::div(324).h(dp(26, dpi)).w_full().truncate().text_left().foreground(p.strong, dp(18, dpi)).font_weight(600), name);
                let lbl_w: f32 = if zh { 34.0 } else { 58.0 };
                if u.display_name.len > 0 && u.nickname.len > 0 {
                    let _ = names.container(n, kgpui::div(3280).row(dp(6, dpi)).items_center().h(dp(20, dpi)).w_full(), "NickLine") { nl, nlp =>
                        let _ = nl.child(nlp, kgpui::div(3281).w(dp(lbl_w, dpi)).h(dp(18, dpi)).flex_none().text_left().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Nickname", "昵称"));
                        let _ = nl.child(nlp, kgpui::div(328).flex_1().h(dp(18, dpi)).truncate().text_left().foreground(p.ink, dp(12, dpi)), u.nickname[..]);
                    };
                }
                let _ = names.container(n, kgpui::div(3250).row(dp(6, dpi)).items_center().h(dp(28, dpi)).w_full(), "PeerWallet") { pw, pwp =>
                    let _ = pw.child(pwp, kgpui::div(3252).w(dp(lbl_w, dpi)).h(dp(18, dpi)).flex_none().text_left().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Wallet", "钱包"));
                    let _ = pw.child(pwp, kgpui::div(325).h(dp(18, dpi)).flex_1().truncate().text_left().foreground(p.ink, dp(12, dpi)).font_mono(), disp_acc[..]);
                    let cw_el = paint_tone(kgpui::div(3251).px(dp(9, dpi)).h(dp(24, dpi)).flex_none().rounded(dp(6, dpi)), 3251, p.chip, p.hover, p.line_strong)
                        .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).on_click(ACT_COPY_PEER_WALLET);
                    icon_btn(pw, pwp, cw_el, 909, IC_TINT_INK, 20, theme::tr(zh, "Copy", "复制"), p.ink, 11.5, 11.5, 500, dpi);
                };
            };
        };
        let _ = card.child(c, kgpui::div(3403).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
        if st.edit_note {
            var display: u8[>..] = [];
            format_input_display(st.contact_note[..], theme::tr(zh, "Private note", "备注名（仅自己可见）"), active_field == FLD_NOTE, display, if active_field == FLD_NOTE { st.preedit[..] } else { "" });
            let _ = card.container(c, kgpui::div(3404).column(dp(10, dpi)).w_full().py(dp(16, dpi)), "EditNote") { edit, e =>
                let _ = edit.child(e, input_el(329, FLD_NOTE, active_field, st.contact_note.len > 0, p, dpi).w_full(), display[..]);
                let _ = edit.container(e, kgpui::div(330).row(dp(8, dpi)).h(dp(36, dpi)).w_full(), "Buttons") { bar, b =>
                    let _ = bar.child(b, kgpui::div(3405).flex_1(), "");
                    let _ = bar.child(b, btn_w(331, ACT_NOTE_CANCEL, false, 80, p, dpi), theme::tr(zh, "Cancel", "取消"));
                    let _ = bar.child(b, btn_w(332, ACT_NOTE_SAVE, true, 80, p, dpi), theme::tr(zh, "Save", "保存"));
                };
            };
        } else {
            let _ = card.container(c, kgpui::div(3406).row(dp(18, dpi)).w_full().h(dp(46, dpi)).items_center(), "Remark") { row, r =>
                let _ = row.child(r, kgpui::div(3407).w(dp(64, dpi)).h(dp(22, dpi)).text_left().foreground(p.faint, dp(13, dpi)), theme::tr(zh, "Remark", "备注"));
                let remark_lbl: u8[>..] = if u.display_name.len > 0 { str(u.display_name[..], "  ›") } else { str(theme::tr(zh, "Set remark  ›", "设置备注  ›")) };
                let _ = row.child(r, kgpui::div(334).flex_1().h(dp(30, dpi)).px(dp(6, dpi)).text_left().truncate().rounded(dp(5, dpi))
                    .hover(kgpui::rgba(p.hover)).foreground(theme::accent_ink(st.accent, p.dark), dp(13, dpi)).on_click(ACT_NOTE_EDIT),
                    remark_lbl[..]);
            };
            let online = chat_state::is_user_online(st, u.user_id[..]);
            let _ = card.container(c, kgpui::div(3408).row(dp(18, dpi)).w_full().h(dp(34, dpi)).items_center(), "Status") { row, r =>
                let _ = row.child(r, kgpui::div(3409).w(dp(64, dpi)).h(dp(22, dpi)).text_left().foreground(p.faint, dp(13, dpi)), theme::tr(zh, "Status", "状态"));
                let _ = row.container(r, kgpui::div(3410).row(dp(6, dpi)).items_center().flex_1().h(dp(22, dpi)).px(dp(6, dpi)), "StatusVal") { sv2, svp2 =>
                    let _ = sv2.child(svp2, kgpui::div(34101).w(dp(6, dpi)).h(dp(6, dpi)).rounded_full().bg(kgpui::rgba(if online { p.green_ink } else { p.faint })), "");
                    let _ = sv2.child(svp2, kgpui::div(34102).flex_1().h(dp(20, dpi)).text_left().foreground(if online { p.ink } else { p.muted }, dp(13, dpi)),
                        if online { theme::tr(zh, "Online", "在线") } else { theme::tr(zh, "Offline", "离线") });
                };
            };
            var mutual: i64[>..] = [];
            for gi in st.groups.len {
                for f in st.groups[gi].faces {
                    if f.uid[..] == u.user_id[..] { mutual.push(gi); break; }
                }
            }
            if mutual.len > 0 {
                let _ = card.container(c, kgpui::div(3413).row(dp(18, dpi)).w_full().h(dp(36, dpi)).items_center(), "MutualGroups") { mg, mgp =>
                    let _ = mg.child(mgp, kgpui::div(3414).w(dp(64, dpi)).h(dp(22, dpi)).text_left().foreground(p.faint, dp(13, dpi)), theme::tr(zh, "Groups", "共同群聊"));
                    let show_n = if mutual.len > 2 { 2 } else { mutual.len };
                    for mi in show_n {
                        let gi = mutual[mi];
                        let _ = mg.child(mgp, kgpui::div(3415 + mi).h(dp(24, dpi)).max_w(dp(140, dpi)).px(dp(10, dpi)).rounded(dp(6, dpi))
                            .bg(kgpui::rgba(p.tray)).hover(kgpui::rgba(p.hover)).outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                            .truncate().foreground(theme::accent_ink(st.accent, p.dark), dp(11.5, dpi)).on_click(ACT_GROUP_OPEN_BASE + gi),
                            st.groups[gi].group_name[..]);
                    }
                    if mutual.len > 2 {
                        let _ = mg.child(mgp, kgpui::div(3418).h(dp(20, dpi)).foreground(p.faint, dp(11.5, dpi)), str("+", mutual.len - 2));
                    }
                };
            }
            let _ = card.child(c, kgpui::div(3411).w_full().h(dp(10, dpi)), "");
            let _ = card.child(c, kgpui::div(3412).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
            let _ = card.container(c, kgpui::div(333).row(dp(10, dpi)).w_full().items_center().justify_center().h(dp(60, dpi)), "Actions") { bar, b =>
                icon_btn(bar, b, btn_flex(326, ACT_FRIEND_CHAT_BASE + i, true, p, dpi).h(dp(36, dpi)),
                    907, IC_TINT_WHITE, 21, theme::tr(zh, "Message", "发消息"), p.on_primary, 13.5, 14.0, 500, dpi);
                icon_btn(bar, b, btn_flex(335, ACT_START_GROUP, false, p, dpi).h(dp(36, dpi)),
                    901, IC_TINT_INK, 22, theme::tr(zh, "New group", "发起群聊"), p.ink, 13.0, 14.0, 500, dpi);
            };
            let blocked = chat_state::is_blocked_user(st, u.user_id[..]);
            let _ = card.child(c, kgpui::div(3279).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
            let _ = card.container(c, kgpui::div(3270).row(dp(8, dpi)).w_full().h(dp(44, dpi)).pt(dp(8, dpi)).items_center(), "DangerActions") { da, dap =>
                let blk_el = paint_tone(kgpui::div(3271).flex_1().h(dp(32, dpi)).rounded(dp(8, dpi)), 3271, card_bg, p.hover, p.chip)
                    .on_click(ACT_BLOCK_PEER);
                icon_btn(da, dap, blk_el, 932, if blocked { IC_TINT_INK } else { IC_TINT_MUTED }, 23,
                    if blocked { theme::tr(zh, "Unblock", "取消拉黑") } else { theme::tr(zh, "Block user", "拉黑用户") },
                    if blocked { p.strong } else { p.muted }, 12.5, 13.0, 500, dpi);
                let _ = da.child(dap, kgpui::div(3272).w(dp(1, dpi)).h(dp(18, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                let rm_el = paint_tone(kgpui::div(327).flex_1().h(dp(32, dpi)).rounded(dp(8, dpi)), 327, card_bg, p.hover, p.chip)
                    .on_click(ACT_FRIEND_DEL_BASE + i);
                icon_btn(da, dap, rm_el, 908, IC_TINT_DANGER, 24,
                    if st.confirm_contact[..] == u.user_id[..] { theme::tr(zh, "Confirm removal", "确认删除好友") } else { theme::tr(zh, "Remove", "删除好友") },
                    p.danger, 12.5, 13.0, 500, dpi);
            };
        }
    };
}

fn directory(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, active_field: i32,
             sidebar: f32, blue: kgpui::Color, p: const theme::Palette&, dpi: f32) {
    let zh = st.zh;
    let groups = st.contacts_tab == chat_state::TAB_GROUPS;
    let remote = st.contacts_tab == chat_state::TAB_SEARCH;
    let inbox = st.contacts_tab == chat_state::TAB_REQUESTS;
    let _ = ui.container(parent, kgpui::div(300).row(0).flex_1().w_full(), "Directory") { view, vp =>
        var selected: i64 = -1;
        let _ = view.container(vp, kgpui::div(301).relative().column(0).w(dp(sidebar, dpi)).h_full()
            .bg(kgpui::rgba(p.sidebar)), "Contacts") { side, sp =>
            let field = FLD_DIRECTORY;
            let query = st.directory_query[..];
            var display: u8[>..] = [];
            format_input_display(query, theme::tr(zh, "Search", "搜索"), active_field == field, display, if active_field == field { st.preedit[..] } else { "" });
            let _ = side.container(sp, kgpui::div(310).row(dp(6, dpi)).items_center().h(dp(48, dpi)).w_full().px(dp(13, dpi)), "Search") { bar, bp =>
                let dir_focus = active_field == field;
                let _ = bar.container(bp, kgpui::div(3110).relative().flex_1().h(dp(26, dpi)), "DirSearchBox") { box, bx =>
                    var input = kgpui::div(311).w_full().h_full().rounded(dp(8, dpi)).text_left().truncate()
                        .bg(kgpui::rgba(if st.dark { p.tray } else { p.card }))
                        .outline(kgpui::rgba(if dir_focus { p.primary } else { p.line_strong }), dp(1, dpi))
                        .foreground(if query.len > 0 { p.ink } else { p.faint }, dp(12, dpi)).on_click(ACT_FIELD_BASE + field);
                    if st.rtl { input = input.pr(dp(25, dpi)).pl(dp(if query.len > 0 { 26 } else { 8 }, dpi)); }
                    else { input = input.pl(dp(25, dpi)).pr(dp(if query.len > 0 { 26 } else { 8 }, dpi)); }
                    let _ = box.child(bx, input, display[..]);
                    if query.len > 0 {
                        var cbtn = paint_tone(kgpui::div(313).absolute().top(dp(4, dpi)).w(dp(18, dpi)).h(dp(18, dpi))
                            .rounded_full(), 313, p.chip, p.line_strong, p.muted).on_click(ACT_CLEAR_DIRECTORY);
                        if st.rtl { cbtn = cbtn.left(dp(4, dpi)); } else { cbtn = cbtn.right(dp(4, dpi)); }
                        let _ = box.child(bx, cbtn, "");
                    }
                };
                let add_bg = if st.dark { p.tray } else { p.card };
                let _ = bar.child(bp, paint_tone(kgpui::div(210).w(dp(26, dpi)).h(dp(26, dpi)).rounded(dp(8, dpi)), 210, add_bg, p.hover, p.chip)
                    .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).on_click(ACT_QUICK), "", theme::tr(zh, "Add", "添加"));
            };
            let incoming = chat_state::incoming_count(st);
            let sel_row = p.chip;
            let _ = side.container(sp, kgpui::div(306).relative().row(dp(10, dpi)).items_center().h(dp(54, dpi)).w_full().px(dp(12, dpi))
                .bg(kgpui::rgba(if inbox { sel_row } else { p.sidebar })).hover(kgpui::rgba(if inbox { sel_row } else { p.hover })).on_click(ACT_INBOX), "Requests") { row, r =>
                let _ = row.child(r, kgpui::div(3061).h(dp(36, dpi)).w(dp(36, dpi)).rounded(dp(8, dpi))
                    .bg(kgpui::rgba(if st.dark { theme::hex(0x2e2e32) } else { theme::hex(0x1a1a1a) }))
                    .outline(kgpui::rgba(p.line_strong), dp(1, dpi)), "");
                let _ = row.child(r, kgpui::div(3062).flex_1().text_left().h(dp(22, dpi)).foreground(p.strong, dp(14, dpi)), theme::tr(zh, "New friends", "新的朋友"));
                if incoming > 0 {
                    let inc_lbl: u8[>..] = if incoming > 99 { str("99+") } else { str(incoming) };
                    let inc_w:   f32     = if incoming > 99 { 27.0 } else if incoming > 9 { 22.0 } else { 17.0 };
                    let _ = row.child(r, kgpui::div(3063).w(dp(inc_w, dpi)).h(dp(17, dpi)).flex_none().rounded_full().bg(kgpui::rgba(theme::hex(0xfa5151)))
                        .foreground(theme::hex(0xffffff), dp(10.5, dpi)).font_weight(600), inc_lbl[..]);
                }
            };
            let _ = side.child(sp, kgpui::div(3064).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
            let _ = side.container(sp, kgpui::div(if groups { 316 } else { 315 }).column(0).flex_1().track_scroll().overflow_hidden().w_full(), "DirectoryList") { list, lp =>
                for slot in 2 {
                    let tab = slot;
                    let current = st.contacts_tab == tab;
                    let _ = list.container(lp, kgpui::div(302 + tab).row(dp(7, dpi)).items_center().px(dp(12, dpi)).w_full().h(dp(38, dpi))
                        .flex_none().hover(kgpui::rgba(p.hover)).on_click(ACT_CTAB_BASE + tab), "Section") { row, r =>
                        let _ = row.child(r, kgpui::div(if current { 3065 } else { 3066 + tab }).w(dp(14, dpi)).h(dp(16, dpi)), "");
                        let _ = row.child(r, kgpui::div(3068 + tab).flex_1().text_left().h(dp(20, dpi)).foreground(if current { p.strong } else { p.muted }, dp(13, dpi)),
                            str(if tab == 0 { theme::tr(zh, "Contacts", "联系人") } else { theme::tr(zh, "Groups", "群聊") }, "  ", if tab == 0 { st.friends.len } else { st.groups.len }));
                    };
                    if current && !remote && !inbox {
                        var shown: i64 = 0;
                        for section in 2 {
                            if section == 1 && query.len == 0 { break; }
                            let team = if section == 0 { groups } else { !groups };
                            let total = if team { st.groups.len } else { st.friends.len };
                            var heading = false;
                            for i in total {
                                if !directory_match(st, team, i, query) { continue; }
                                if !heading && section == 1 {
                                    let _ = list.child(lp, kgpui::div(3180).h(dp(32, dpi)).w_full().flex_none().text_left().px(dp(12, dpi))
                                        .foreground(p.muted, dp(12, dpi)), if team { theme::tr(zh, "Groups", "群聊") } else { theme::tr(zh, "Contacts", "联系人") });
                                    heading = true;
                                }
                                let id = if team { st.groups[i].group_id[..] } else { st.friends[i].user_id[..] };
                                let name = directory_name(st, team, i);
                                let chosen = section == 0 && id.len > 0 && st.directory_id[..] == id;
                                if chosen { selected = i; }
                                let base = (if section == 0 { 2000000000 } else { 4400000000 }) + i * 4;
                                var initial: u8[>..] = [];
                                avatar_label(name, initial);
                                let _ = list.container(lp, paint_tone(kgpui::div(base).relative().row(dp(10, dpi)).items_center().px(dp(12, dpi))
                                     .w_full().h(dp(56, dpi)).flex_none(), base, if chosen { sel_row } else { p.sidebar },
                                     if chosen { sel_row } else { p.hover }, p.chip).on_click((if section == 0 { ACT_DIRECTORY_BASE } else { ACT_OTHER_DIRECTORY }) + i), "Entry") { row, rp =>
                                    if !team || !group_avatar(row, rp, st, id, base + 1, 1, 36, dpi) {
                                        let _ = row.child(rp, avatar(base + 1, name, dpi, id), initial[..]);
                                    }
                                    if !team && chat_state::is_user_online(st, id) {
                                        let _ = row.child(rp, kgpui::div(2600000000 + i).absolute().left(dp(40, dpi)).top(dp(37, dpi))
                                            .w(dp(9, dpi)).h(dp(9, dpi)).rounded_full().bg(kgpui::rgba(theme::hex(0x22c55e)))
                                            .outline(kgpui::rgba(if chosen { sel_row } else { p.sidebar }), dp(1.5, dpi)), "");
                                    }
                                    let label = row.child(rp, kgpui::div(base + 2).flex_1().h(dp(22, dpi)).truncate().text_left()
                                        .foreground(if chosen { p.strong } else { p.ink }, dp(14, dpi)), name);
                                    highlight_match(row, label, query, theme::accent_ink(st.accent, p.dark));
                                    if team {
                                        let _ = row.child(rp, kgpui::div(base + 3).w(dp(46, dpi)).h(dp(18, dpi)).text_right()
                                            .foreground(if chosen { p.muted } else { p.faint }, dp(12, dpi)), str("(", st.groups[i].member_count, ")"));
                                    }
                                };
                                shown += 1;
                            }
                        }
                        if shown == 0 {
                            let _ = list.child(lp, kgpui::div(317).h(dp(52, dpi)).w_full().flex_none().foreground(p.muted, dp(12, dpi)),
                                if query.len > 0 { theme::tr(zh, "No matches", "没有匹配项") } else if groups {
                                    theme::tr(zh, "No groups", "暂无群聊") } else { theme::tr(zh, "No contacts", "暂无联系人") });
                        }
                    }
                }
            };
            let split_c_active = st.resizing_sidebar || st.hover_sidebar_split;
            let _ = side.child(sp, kgpui::div(318).absolute().right(0).top(0)
                .w(dp(if split_c_active { 2 } else { 1 }, dpi)).h_full()
                .bg(kgpui::rgba(if split_c_active { p.primary } else { p.line })), "");
        };
        let _ = view.container(vp, kgpui::div(319).column(dp(10, dpi)).items_center().justify_center().flex_1().h_full()
            .px(dp(if remote || inbox { 0 } else { 20 }, dpi)).overflow_hidden().bg(kgpui::rgba(p.card)), "Profile") { pane, pp =>
            if remote || inbox {
                let _ = pane.container(pp, kgpui::div(320).row(dp(8, dpi)).items_center().h(dp(47, dpi)).w_full().px(dp(20, dpi)).flex_none(), "DirPaneHead") { dph, dphp =>
                    let _ = dph.child(dphp, btn_quiet(3209, ACT_CTAB_BASE + chat_state::TAB_FRIENDS, false, 68, p, dpi).h(dp(28, dpi))
                        .foreground(p.muted, dp(12.5, dpi)), theme::tr(zh, "← Back", "← 返回"));
                    let _ = dph.child(dphp, kgpui::div(3208).flex_1().h(dp(24, dpi)).text_left().truncate().foreground(p.strong, dp(15, dpi)).font_weight(600),
                        if inbox { theme::tr(zh, "New friends", "新的朋友") } else { theme::tr(zh, "Add contact", "添加朋友") });
                };
                let _ = pane.child(pp, kgpui::div(3201).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(p.line)), "");
                if remote {
                    var disp_us: u8[>..] = [];
                    format_input_display(st.in_user_search[..], theme::tr(zh, "Wallet address (0x...) or nickname", "输入 0x 钱包地址或用户昵称"), active_field == FLD_USER_SEARCH, disp_us, if active_field == FLD_USER_SEARCH { st.preedit[..] } else { "" });
                    var disp_gr: u8[>..] = [];
                    format_input_display(st.in_friend_greeting[..], theme::tr(zh, "Optional message sent with friend request…", "可选，发送好友申请时附带的验证消息…"), active_field == FLD_FRIEND_GREET, disp_gr, if active_field == FLD_FRIEND_GREET { st.preedit[..] } else { "" });
                    let _ = pane.container(pp, kgpui::div(3202).column(dp(10, dpi)).w_full().max_w(dp(640, dpi)).px(dp(24, dpi)).pt(dp(10, dpi)).pb(dp(4, dpi)).flex_none(), "AddContactForm") { af, afp =>
                        let _ = af.container(afp, kgpui::div(3203).row(dp(8, dpi)).items_center().h(dp(34, dpi)).w_full(), "RemoteSearchRow") { sr, srp =>
                            let us_focus = active_field == FLD_USER_SEARCH;
                            let _ = sr.container(srp, kgpui::div(3111).relative().flex_1().h(dp(34, dpi)), "RemoteSearchBox") { rbox, rbx =>
                                let _ = rbox.child(rbx, kgpui::div(3112).w_full().h_full().rounded(dp(8, dpi))
                                    .pl(dp(28, dpi)).pr(dp(if st.in_user_search.len > 0 { 28 } else { 10 }, dpi)).text_left().truncate()
                                    .bg(kgpui::rgba(if st.dark { p.tray } else { p.card }))
                                    .outline(kgpui::rgba(if us_focus { p.primary } else { p.line_strong }), dp(1, dpi))
                                    .foreground(if st.in_user_search.len > 0 { p.ink } else { p.faint }, dp(13, dpi))
                                    .on_click(ACT_FIELD_BASE + FLD_USER_SEARCH), disp_us[..]);
                                if st.in_user_search.len > 0 {
                                    let _ = rbox.child(rbx, paint_tone(kgpui::div(3132).absolute().right(dp(6, dpi)).top(dp(8, dpi)).w(dp(18, dpi)).h(dp(18, dpi))
                                        .rounded_full(), 3132, p.chip, p.line_strong, p.muted).on_click(ACT_CLEAR_USER_SEARCH), "");
                                }
                            };
                            let _ = sr.child(srp, paint_tone(kgpui::div(312).w(dp(76, dpi)).h(dp(34, dpi)).rounded(dp(8, dpi)), 312, p.primary, p.primary_hover, p.primary_pressed)
                                .foreground(p.on_primary, dp(13, dpi)).font_weight(600).on_click(ACT_SEARCH_USERS), theme::tr(zh, "Search", "搜索"));
                        };
                        let _ = af.container(afp, kgpui::div(3204).column(dp(4, dpi)).w_full(), "GreetingBar") { gb, gbp =>
                            let _ = gb.child(gbp, kgpui::div(32041).w_full().h(dp(16, dpi)).text_left()
                                .foreground(p.muted, dp(11.5, dpi)).font_weight(500), theme::tr(zh, "Request greeting", "验证附言"));
                            let _ = gb.child(gbp, input_el(3205, FLD_FRIEND_GREET, active_field, st.in_friend_greeting.len > 0, p, dpi).h(dp(32, dpi)).w_full(), disp_gr[..]);
                        };
                    };
                }
                let _ = pane.container(pp, kgpui::div(321).column(0).flex_1().w_full().items_center().track_scroll().overflow_hidden(), "SearchResults") { results, rp =>
                    let n = if inbox { st.requests.len } else { st.search_results.len };
                    var shown: i64 = 0;
                    for i in n {
                        let u = if inbox { st.requests[i] } else { st.search_results[i] };
                        let label = if u.nickname.len > 0 { u.nickname[..] } else { u.user_id[..] };
                        let account = if u.account.len > 0 { u.account[..] } else { u.user_id[..] };
                        if inbox && !matches_query(label, st.directory_query[..]) && !matches_query(account, st.directory_query[..]) { continue; }
                        shown += 1;
                        let base = 3000000000 + 8 * i;
                        let friend = chat_state::friend_index(st, u.user_id[..]);
                        let pending = if inbox { i } else { chat_state::request_index(st, u.user_id[..]) };
                        var initial: u8[>..] = [];
                        avatar_label(label, initial);
                        let _ = results.container(rp, kgpui::div(base).row(dp(12, dpi)).items_center().px(dp(24, dpi)).h(dp(68, dpi)).flex_none().w_full().max_w(dp(720, dpi)), "Result") { row, r =>
                            let _ = row.child(r, avatar(base + 1, label, dpi, u.user_id[..]), initial[..]);
                            let _ = row.container(r, kgpui::div(base + 2).column(dp(2, dpi)).flex_1().h(dp(44, dpi)), "Identity") { info, t =>
                                let _ = info.child(t, kgpui::div(base + 3).h(dp(22, dpi)).w_full().text_left().truncate().foreground(p.strong, dp(14, dpi)), label);
                                var disp_res_acc: u8[>..] = [];
                                if starts_with(account, "0x") && account.len > 18 { short_wallet(account, disp_res_acc); }
                                else { disp_res_acc.append(account); }
                                let sub_line: u8[>..] = if inbox && u.greeting.len > 0 { str(disp_res_acc[..], " · ", u.greeting[..]) } else { str(disp_res_acc[..]) };
                                var sub_el = kgpui::div(base + 4).h(dp(18, dpi)).w_full().text_left().truncate().foreground(p.muted, dp(12, dpi));
                                if !(inbox && u.greeting.len > 0) { sub_el = sub_el.font_mono(); }
                                let _ = info.child(t, sub_el, sub_line[..]);
                            };
                            if inbox && !u.outgoing {
                                let _ = row.child(r, btn_w(base + 5, ACT_DECLINE_BASE + i, false, 68, p, dpi).h(dp(30, dpi)), theme::tr(zh, "Decline", "拒绝"));
                                let _ = row.child(r, btn_w(base + 6, ACT_ACCEPT_BASE + i, true, 76, p, dpi).h(dp(30, dpi)), theme::tr(zh, "Accept", "接受"));
                            } else if u.user_id[..] == st.session.user_id[..] {
                                let _ = row.child(r, kgpui::div(base + 6).w(dp(80, dpi)).h(dp(30, dpi)).foreground(p.muted, dp(13, dpi)), theme::tr(zh, "Me", "自己"));
                            } else if friend >= 0 {
                                let _ = row.child(r, btn_w(base + 6, ACT_FRIEND_CHAT_BASE + friend, true, 84, p, dpi).h(dp(30, dpi)), theme::tr(zh, "Message", "发消息"));
                            } else if pending >= 0 && st.requests[pending].outgoing {
                                let _ = row.child(r, kgpui::div(base + 6).h(dp(30, dpi)).px(dp(6, dpi)).foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Pending", "等待验证"));
                                if inbox {
                                    let _ = row.child(r, paint_tone(kgpui::div(base + 5).w(dp(76, dpi)).h(dp(30, dpi)).rounded(dp(8, dpi)), base + 5, p.chip, p.hover, p.line_strong)
                                        .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                                        .foreground(p.ink, dp(12.5, dpi)).font_weight(500).on_click(ACT_CANCEL_REQ_BASE + i), theme::tr(zh, "Cancel", "撤回"));
                                }
                            } else if pending >= 0 {
                                let _ = row.child(r, btn_w(base + 6, ACT_INBOX, true, 76, p, dpi).h(dp(30, dpi)), theme::tr(zh, "Review", "去处理"));
                            } else {
                                let _ = row.child(r, btn_w(base + 6, ACT_USER_ADD_BASE + i, true, 76, p, dpi).h(dp(30, dpi)), theme::tr(zh, "Add", "添加"));
                            }
                        };
                        let _ = results.child(rp, kgpui::div(base + 7).w_full().max_w(dp(672, dpi)).h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                    }
                    if shown == 0 {
                        let _ = results.child(rp, kgpui::div(322).h(dp(64, dpi)).w_full().foreground(p.muted, dp(13, dpi)),
                            if inbox && n == 0 { theme::tr(zh, "No pending requests", "暂无好友申请") }
                            else if inbox || st.searched_users { theme::tr(zh, "No matches", "没有找到匹配的用户") }
                            else { theme::tr(zh, "Search by wallet address or nickname above", "在上方输入钱包地址或昵称查找用户") });
                    }
                };
            } else if selected < 0 {
                let _ = pane.container(pp, kgpui::div(2210).column(0).items_center().justify_center().flex_1().w_full().h_full()
                    .bg(kgpui::rgba(p.card)), "EmptyContactStage") { es, esp =>
                    let _ = es.child(esp, kgpui::div(221).w(dp(72, dpi)).h(dp(72, dpi)).flex_none(), "", "KChat");
                    let _ = es.child(esp, kgpui::div(22101).h(dp(14, dpi)).w_full().flex_none(), "");
                    let _ = es.child(esp, kgpui::div(2211).h(dp(22, dpi)).w_full().flex_none()
                        .foreground(p.strong, dp(14, dpi)).font_weight(600),
                        theme::tr(zh, "Contacts", "通讯录"));
                    let _ = es.child(esp, kgpui::div(2212).h(dp(20, dpi)).w_full().flex_none()
                        .foreground(p.faint, dp(12.5, dpi)),
                        theme::tr(zh, "Select a contact or group to view details.", "选择左侧联系人或群聊查看详情。"));
                    let _ = es.child(esp, kgpui::div(22102).h(dp(20, dpi)).w_full().flex_none(), "");
                    let _ = es.container(esp, kgpui::div(2213).row(dp(10, dpi)).items_center().justify_center().h(dp(34, dpi)).flex_none(), "ContactQuickActions") { qa, qap =>
                        let _ = qa.child(qap, glass_pill_btn(2214, ACT_CTAB_BASE + 2, p, dpi), theme::tr(zh, "Add contact", "添加朋友"));
                        let _ = qa.child(qap, glass_pill_btn(2215, ACT_OPEN_CREATE_GRP, p, dpi), theme::tr(zh, "New group", "发起群聊"));
                    };
                };
            } else if !groups {
                contact_profile(pane, pp, st, selected, active_field, p, dpi);
            } else {
                let i = selected;
                let name = directory_name(st, groups, i);
                var initial: u8[>..] = [];
                avatar_label(name, initial);
                let gcard_bg = if st.dark { theme::hex(0x18181c) } else { theme::hex(0xffffff) };
                let gcard_rim = if st.dark { theme::hex(0x2c2c34) } else { p.line_strong };
                let gcf = motion::sample_contact_fade(motion::conv_hash(st.directory_id[..], 2));
                let _ = pane.container(pp, kgpui::div(3420).column(dp(10, dpi)).items_center().w_full().max_w(dp(384, dpi))
                    .padding(dp(24, dpi), dp(22, dpi)).rounded(dp(12, dpi)).bg(kgpui::rgba(gcard_bg))
                    .outline(kgpui::rgba(gcard_rim), dp(1, dpi)).opacity(0.4 + 0.6 * gcf), "GroupCard") { gc, gcp =>
                    if !group_avatar(gc, gcp, st, st.directory_id[..], 323, 2, 72, dpi) {
                        let _ = gc.child(gcp, avatar(323, name, dpi, st.directory_id[..]).w(dp(72, dpi)).h(dp(72, dpi)).rounded(dp(12, dpi))
                            .foreground(theme::hex(0xffffff), dp(26, dpi)), initial[..]);
                    }
                    let _ = gc.child(gcp, kgpui::div(324).h(dp(26, dpi)).w_full().truncate().foreground(p.strong, dp(18, dpi)).font_weight(600), name);
                    let detail = kgpui::div(325).h(dp(20, dpi)).w_full().truncate().foreground(p.muted, dp(13, dpi));
                    let role_txt = if st.groups[i].my_role >= 2 { theme::tr(zh, " · Owner", " · 群主") } else if st.groups[i].my_role == 1 { theme::tr(zh, " · Admin", " · 管理员") } else { "" };
                    let _ = gc.child(gcp, detail, str(st.groups[i].member_count, theme::tr(zh, " members", " 位成员"), role_txt));
                    if st.groups[i].announcement.len > 0 {
                        let _ = gc.child(gcp, kgpui::div(3259).w_full().px(dp(12, dpi)).py(dp(8, dpi)).rounded(dp(8, dpi))
                            .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.line), dp(1, dpi)).text_left().whitespace_normal().line_clamp(2)
                            .foreground(p.muted, dp(12, dpi)), str(theme::tr(zh, "Notice: ", "群公告："), st.groups[i].announcement[..]));
                    }
                    let _ = gc.child(gcp, kgpui::div(3421).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
                    let count = st.groups[i].faces.len;
                    for line in (count + 4) / 5 {
                        let end = if count < 5 * (line + 1) { count } else { 5 * (line + 1) };
                        let _ = gc.container(gcp, kgpui::div(345 + line).row(dp(8, dpi)).items_center().h(dp(64, dpi))
                            .w(dp((end - line * 5) * 62 - 8, dpi)), "GroupContacts") { strip, sp =>
                            for j in line * 5..end {
                                let face = st.groups[i].faces[j];
                                let friend = chat_state::friend_index(st, face.uid[..]);
                                let me = face.uid[..] == st.session.user_id[..];
                                let label = if me { st.session.nickname[..] } else if friend >= 0 { directory_name(st, false, friend) }
                                    else if face.name.len > 0 { face.name[..] } else { face.uid[..] };
                                var initials: u8[>..] = [];
                                avatar_label(label, initials);
                                let item = kgpui::div(3500 + 2 * j).column(dp(5, dpi)).items_center().justify_center().rounded(dp(6, dpi))
                                    .w(dp(54, dpi)).h_full().flex_none();
                                let _ = strip.container(sp, if me { item } else { item.hover(kgpui::rgba(p.hover)).on_click(ACT_GROUP_PERSON + j) }, "Person") { tile, t =>
                                    let _ = tile.child(t, avatar(5050000000 + 10 * i + j, label, dpi, face.uid[..]), initials[..]);
                                    let _ = tile.child(t, kgpui::div(3501 + 2 * j).h(dp(16, dpi)).w_full().truncate().foreground(p.muted, dp(12, dpi)), label);
                                };
                            }
                        };
                    }
                    let _ = gc.child(gcp, kgpui::div(3422).w_full().h(dp(6, dpi)), "");
                    let _ = gc.child(gcp, paint_tone(kgpui::div(326).w_full().h(dp(38, dpi)).rounded(dp(8, dpi)), 326, blue, p.primary_hover, p.primary_pressed)
                        .foreground(p.on_primary, dp(14, dpi)).font_weight(600).on_click(ACT_GROUP_OPEN_BASE + i), theme::tr(zh, "Message", "发消息"));
                };
            }
        };
    };
}

// ---- Main Declarative View Renderer (DPI-Aware for macOS Retina 2x & 1x) ----

// Fast bounded single-line & wrapped text measurement cache so rebuilds only shape new/edited strings.
struct MeasureSlot {
    key:        u64  = 0,
    size_q:     i64  = 0,
    weight:     i64  = 0,
    scale:      i64  = 0,
    rtl:        bool = false,
    mono:       bool = false,
    wrap:       bool = false,
    text_start: i64  = 0,
    text_len:   i64  = 0,
    adv_start:  i64  = 0,
    adv_len:    i64  = 0,
    w:          f32  = 0.0,
    h:          f32  = 0.0,
}

root struct MeasureCache {
    face_sig:  u64  = 0,
    signed_in: bool = false,
    slots:     MeasureSlot[>..<],
    map:       dictionary<u64, i64>,
    bytes:     u8[>..<],
    advances:  f32[>..<],
    cov_sig:   u64 = 0,
    cov_map:   dictionary<u64, u8>,
}

var ui_measure_cache = MeasureCache { .. };

// Cache each paragraph's break opportunities, advances and grapheme offsets.
// The layout engine still fits them to the current viewport on every frame.
struct ParagraphSlot {
    text: i64, length: i64, size: f32, weight: i64, scale: i64, leading: f32,
    rtl:  bool, mono: bool, content: kgpui::Size, paragraph: kgpui::ParagraphMeasure,
}
root struct ParagraphCache {
    map:     dictionary<u64, i64>,
    slots:   ParagraphSlot[>..<],
    bytes:   u8[>..<],
    metrics: kgpui::ClusterMetric[>..<],
    offsets: i64[>..<],
}
var paragraphs = ParagraphCache { .. };

fn clear_paragraphs() {
    paragraphs.map.clear();
    paragraphs.slots.clear();
    paragraphs.bytes.clear();
    paragraphs.metrics.clear();
    paragraphs.offsets.clear();
}

fn paragraph_fits(slots: i64, bytes: i64, length: i64, metrics: i64, count: i64) -> bool
    ensures slot_limit: !result || (slots >= 0 && slots < 512)
    ensures byte_limit: !result || (bytes >= 0 && length > 0 && bytes + length <= 131072)
    ensures cluster_limit: !result || (metrics >= 0 && count > 0 && metrics + count <= 65536)
{
    return slots >= 0 && slots < 512 && length > 0 && length <= 4096 &&
           bytes >= 0 && bytes <= 131072 - length && count > 0 && count <= length &&
           metrics >= 0 && metrics <= 65536 - count;
}

struct ParagraphLookup { record: i64, key: u64, slot: i64 }

fn lookup_paragraphs(ui: kgpui::Elements&, font_size: f32, scale: i64, lookups: ParagraphLookup[>..]&) {
    for i in ui.records.len {
        if ui.records[i].element.space != kgpui::WhiteSpace.Normal { continue; }
        let r = ui.records[i];
        let length = r.name - r.text;
        if length < 8 || length > 4096 || r.element.content.width != 0 || r.element.content.height != 0 { continue; }
        let raw = ui.bytes[r.text..r.name];
        let e = r.element;
        let size = if e.font_size > 0 { e.font_size } else { font_size };
        let key = measure_key(raw, (size * 64.0) as! i64, e.weight, scale, e.style.rtl, e.mono, true);
        let found = paragraphs.map.get(key);
        var slot: i64 = -1;
        if found {
            let j: i64 = found;
            let s = paragraphs.slots[j];
            if s.length == length && s.size == size && s.weight == e.weight && s.scale == scale &&
               s.leading == e.leading && s.paragraph.limit == e.max_lines && s.rtl == e.style.rtl &&
               s.mono == e.mono && paragraphs.bytes[s.text..s.text + length] == raw {
                slot = j;
                // measure_runs skips empty ranges. Restore the original range before layout and paint.
                ui.records[i].name = r.text;
            }
        }
        lookups.push(ParagraphLookup { i, key, slot });
    }
}

fn finish_paragraphs(ui: kgpui::Elements&, font_size: f32, scale: i64, lookups: const ParagraphLookup[:]) {
    for entry in lookups {
        if entry.slot < 0 { continue; }
        let i = entry.record;
        let slot = paragraphs.slots[entry.slot];
        let first = slot.paragraph.start;
        let end = first + slot.paragraph.count;
        ui.records[i].name = ui.records[i].text + slot.length;
        ui.records[i].element.content = slot.content;
        ui.records[i].paragraph = slot.paragraph;
        ui.records[i].paragraph.start = ui.metrics.len;
        ui.metrics.append(paragraphs.metrics[first..end]);
        ui.offsets.append(paragraphs.offsets[first..end]);
    }
    if ui.failed { return; }
    // Only evict after consuming all hits. No slots may move during lookup or restore.
    for entry in lookups {
        if entry.slot >= 0 || paragraphs.map.get(entry.key) { continue; }
        let r = ui.records[entry.record];
        let n = r.name - r.text;
        let p = r.paragraph;
        if !paragraph_fits(paragraphs.slots.len, paragraphs.bytes.len, n, paragraphs.metrics.len, p.count) {
            clear_paragraphs();
            break;
        }
        let e = r.element;
        let size = if e.font_size > 0 { e.font_size } else { font_size };
        var saved = p;
        saved.start = paragraphs.metrics.len;
        let _ = paragraphs.map.insert(entry.key, paragraphs.slots.len);
        paragraphs.slots.push(ParagraphSlot { paragraphs.bytes.len, n, size, e.weight, scale, e.leading,
            e.style.rtl, e.mono, e.content, saved });
        paragraphs.bytes.append(ui.bytes[r.text..r.name]);
        paragraphs.metrics.append(ui.metrics[p.start..p.start + p.count]);
        paragraphs.offsets.append(ui.offsets[p.start..p.start + p.count]);
    }
}

fn measure_key(text: const u8[:], size_q: i64, weight: i64, scale: i64, rtl: bool, mono: bool, wrap: bool) -> u64 {
    var h: u64 = 14695981039346656037;
    h = (h ^ (size_q as u64)) * 1099511628211;
    h = (h ^ (weight as u64)) * 1099511628211;
    h = (h ^ (scale as u64)) * 1099511628211;
    let flags: u64 = (if rtl { 1 } else { 0 }) | (if mono { 2 } else { 0 }) | (if wrap { 4 } else { 0 });
    h = (h ^ flags) * 1099511628211;
    for b in text { h = (h ^ b) * 1099511628211; }
    return h;
}

fn faces_signature(faces: const kgpui::TrueTypeFace[:], mono_faces: const kgpui::TrueTypeFace[:]) -> u64 {
    var h: u64 = 14695981039346656037 ^ (faces.len as u64);
    for f in faces {
        h = (h ^ (f.units as u64)) * 1099511628211;
        h = (h ^ (f.weight as u64)) * 1099511628211;
        h = (h ^ (f.ascent as u64)) * 1099511628211;
    }
    h = (h ^ (mono_faces.len as u64)) * 1099511628211;
    for f in mono_faces {
        h = (h ^ (f.units as u64)) * 1099511628211;
        h = (h ^ (f.weight as u64)) * 1099511628211;
        h = (h ^ (f.ascent as u64)) * 1099511628211;
    }
    return h;
}

fn grapheme_cov_key(g: const u8[:], mono: bool) -> u64 {
    var k: u64 = (if mono { 1 as u64 } else { 0 as u64 }) << 60 | ((g.len as u64) << 56);
    for i in g.len {
        k = k | ((g[i] as u64) << ((i * 8) as u64));
    }
    return k;
}

fn is_grapheme_missing(g: const u8[:], active_faces: const kgpui::TrueTypeFace[:], mono: bool) -> bool {
    if g.len <= 7 {
        let gk = grapheme_cov_key(g, mono);
        let cached = ui_measure_cache.cov_map.get(gk);
        if cached {
            let st_v: u8 = cached;
            return st_v == 2;
        }
        let missing = emoji::index_of(g) < 0 && kgpui::covering_face(active_faces, g) < 0;
        if ui_measure_cache.cov_map.count >= 4096 {
            ui_measure_cache.cov_map.clear();
        }
        let _ = ui_measure_cache.cov_map.insert(gk, if missing { 2 as u8 } else { 1 as u8 });
        return missing;
    }
    return emoji::index_of(g) < 0 && kgpui::covering_face(active_faces, g) < 0;
}

// Only replace unsupported graphemes in the display copy. Preserve drafts and wire data.
fn cover_missing_glyphs(draft: kgpui::Elements&, faces: const kgpui::TrueTypeFace[:],
                        mono_faces: const kgpui::TrueTypeFace[:] = [], fsig: u64 = 0) {
    if fsig != 0 && ui_measure_cache.cov_sig != fsig {
        ui_measure_cache.cov_sig = fsig;
        ui_measure_cache.cov_map.clear();
    }
    var display: u8[>..]  = [];
    var map:     i64[>..] = [];
    for i in draft.records.len {
        let rec = draft.records[i];
        let text = draft.bytes[rec.text..rec.name];
        if text.len == 0 { continue; }
        var first_non_ascii: i64 = -1;
        for bi in text.len {
            if text[bi] >= 128 { first_non_ascii = bi; break; }
        }
        if first_non_ascii < 0 { continue; }
        let use_mono = rec.element.mono && mono_faces.len > 0;
        let active_faces = if use_mono { mono_faces } else { faces };
        // Fast scan: avoid allocating display/map on the 99.9% path where every glyph is covered
        var pos: i64 = first_non_ascii;
        var has_missing = false;
        while pos < text.len {
            if text[pos] < 128 { pos += 1; continue; }
            let end = kgpui::next_grapheme(text, pos);
            if is_grapheme_missing(text[pos..end], active_faces, use_mono) {
                has_missing = true;
                break;
            }
            pos = end;
        }
        if !has_missing { continue; }
        pos = 0;
        display.clear();
        map.clear();
        map.resize(text.len + 1, 0);
        while pos < text.len {
            let end = kgpui::next_grapheme(text, pos);
            let out_start = display.len;
            for b in pos..end { map[b] = out_start; }
            if end == pos + 1 && text[pos] < 128 {
                display.push(text[pos]);
            } else if is_grapheme_missing(text[pos..end], active_faces, use_mono) {
                display.push('?');
            } else {
                display.append(text[pos..end]);
            }
            pos = end;
        }
        map[text.len] = display.len;
        if rec.highlight_count > 0 {
            for h in rec.highlight_start..rec.highlight_start + rec.highlight_count {
                let s = draft.highlights[h].start;
                let e = draft.highlights[h].end;
                let ns = if s >= 0 && s <= text.len { map[s] } else { 0 };
                let ne = if e >= 0 && e <= text.len { map[e] } else { display.len };
                draft.highlights[h].start = ns;
                draft.highlights[h].end = if ne >= ns { ne } else { ns };
            }
        }
        let split = display.len;
        display.append(draft.bytes[rec.name..rec.end]);
        draft.records[i].text = draft.bytes.len;
        draft.records[i].name = draft.bytes.len + split;
        draft.bytes.append(display[..]);
        draft.records[i].end = draft.bytes.len;
    }
}

fn composer_caret_cluster(st: const chat_state::KChatState&) -> i64 {
    if st.preedit.len == 0 { return composer::cluster_index(st); }
    let left, _ = chat_state::draft_range(st);
    var at:    i64 = 0;
    var index: i64 = 0;
    while at < left && at < st.in_composer.len {
        at = kgpui::next_grapheme(st.in_composer[..], at);
        index += 1;
    }
    var p_at: i64 = 0;
    let p_target = if st.preedit_start >= 0 { st.preedit_start as i64 } else { 0 };
    var p_clusters: i64 = 0;
    while p_at < st.preedit.len {
        if st.preedit_start >= 0 && p_clusters >= p_target { break; }
        p_at = kgpui::next_grapheme(st.preedit[..], p_at);
        p_clusters += 1;
    }
    return index + p_clusters;
}

// Use measured grapheme positions for both the caret and IME candidate area.
fn input_caret_and_clip(ui: const kgpui::Elements&, tree: const kgpui::Tree&, st: const chat_state::KChatState&,
                        field: i32, dpi: f32, index: i64, out_caret: kgpui::Rect&, out_clip: kgpui::Rect&) -> bool {
    out_caret = kgpui::Rect { .. };
    out_clip = kgpui::Rect { .. };
    if field == FLD_NONE { return false; }
    for i in ui.records.len {
        let r = ui.records[i];
        if r.element.action != ACT_FIELD_BASE + field || r.element.id == 244 { continue; }
        let box = tree.nodes[i].bounds;
        if field == FLD_COMPOSER {
            out_caret = composer::caret(ui, r.paragraph, box, index, dpi, r.element.style.rtl);
            for n in tree.nodes { if n.id == 244 { out_clip = n.bounds; break; } }
            return out_caret.h > 0.0;
        }
        if field == kcode_work_ui::FLD_CHAT_INPUT {
            if r.element.id != 19241 { continue; }
            out_caret = composer::caret(ui, r.paragraph, box, index, dpi, false);
            for n in tree.nodes { if n.id == kcode_work_ui::SCROLL_CHAT_INPUT { out_clip = n.bounds; break; } }
            if out_clip.w <= 0.0 || out_clip.h <= 0.0 { out_clip = box; }
            return out_caret.h > 0.0;
        }
        let line: f32 = (if box.h <= 31.0 * dpi { 15.0 } else { 18.0 }) * dpi;
        let inset_left: f32 = (if r.element.id == 202 { 26.0 }
            else if r.element.id == 311 { 25.0 }
            else if r.element.id == 27901 || r.element.id == 3112 || r.element.id == 27006 || r.element.id == 28012 || r.element.id == 28607 { 28.0 }
            else if r.element.id == 24002 || r.element.id == 19241 { 4.0 }
            else if r.element.id == 503 || r.element.id == 52522 { 9.0 }
            else if r.element.id == 406 || r.element.id == 408 { 10.0 }
            else { 12.0 }) * dpi;
        let has_val = field_has_value(st, field);
        let has_clear = has_val && (r.element.id == 202 || r.element.id == 311 || r.element.id == 3112 || r.element.id == 27901 || r.element.id == 406);
        let inset_right: f32 = (if has_clear { 28.0 } else { 8.0 }) * dpi;
        let raw_w:       f32 = if has_val { r.element.content.width } else { 0.0 };
        let max_w = box.w - inset_left - inset_right;
        let width = if max_w <= 0.0 { 0.0 } else if raw_w < max_w { raw_w } else { max_w };
        let caret_y = if r.element.id == 19241 && !has_val && box.h > 30.0 * dpi { box.y + 6.0 * dpi } else { box.y + (box.h - line) / 2.0 };
        out_caret = kgpui::Rect { box.x + inset_left + width, caret_y, 1.5 * dpi, line };
        out_clip = kgpui::Rect { box.x + 2.0 * dpi, box.y + 2.0 * dpi, box.w - 4.0 * dpi, box.h - 4.0 * dpi };
        return out_clip.w > 0.0 && out_clip.h > 0.0;
    }
    return false;
}

fn input_anchor(ui: const kgpui::Elements&, tree: const kgpui::Tree&, st: const chat_state::KChatState&,
                field: i32, dpi: f32, index: i64 = -1) -> kgpui::Rect {
    var caret = kgpui::Rect { .. };
    var clip = kgpui::Rect { .. };
    let _ = input_caret_and_clip(ui, tree, st, field, dpi, index, caret, clip);
    return caret;
}

fn sidebar_bounds(win_w: f32) -> f32, f32 {
    let min_w: f32 = 240.0;
    let dyn_max = win_w - RAIL_W - 420.0;
    let max_w: f32 = if dyn_max < min_w { min_w } else if dyn_max > 400.0 { 400.0 } else { dyn_max };
    return min_w, max_w;
}

fn clamp_sidebar_width(st_w: i32, win_w: f32) -> f32 {
    let def_side = if win_w < 800 { 220.0 } else {
        let prop = (win_w - RAIL_W) * 0.27;
        if prop > 310.0 { 310.0 } else if prop < 260.0 { 260.0 } else { prop }
    };
    if st_w <= 0 || win_w < 720 { return def_side; }
    let min_w, max_w = sidebar_bounds(win_w);
    let w = st_w as f32;
    return if w < min_w { min_w } else if w > max_w { max_w } else { w };
}

fn composer_bounds(win_h: f32) -> f32, f32 {
    let min_h: f32 = 108.0;
    let dyn_max = win_h - 48.0 - 180.0;
    let max_h: f32 = if dyn_max < min_h { min_h } else if dyn_max > 320.0 { 320.0 } else { dyn_max };
    return min_h, max_h;
}

// Estimate wrapped draft rows before layout so the composer grows with the
// text instead of keeping a single fixed-height input viewport. ASCII clusters
// use one column and wider UTF-8 clusters use two. The final text renderer still
// performs the exact shaping and wrapping.
fn composer_text_rows(text: const u8[:], width: f32) -> i64
    ensures at_least_one_row: result >= 1
{
    let raw_cols = (width / 7.2) as! i64;
    let cols = if raw_cols < 12 { 12 } else if raw_cols > 240 { 240 } else { raw_cols };
    var rows: i64 = 1;
    var col:  i64 = 0;
    var at:   i64 = 0;
    while at < text.len {
        if text[at] == '\n' {
            rows += 1;
            col = 0;
            at += 1;
            continue;
        }
        let next_raw = kgpui::next_grapheme(text, at);
        let next = if next_raw > at { next_raw } else { at + 1 };
        let units: i64 = if text[at] < 0x80 { 1 } else { 2 };
        if col > 0 && col + units > cols {
            rows += 1;
            col = 0;
        }
        col += units;
        at = next;
    }
    if rows < 1 { return 1; }
    return rows;
}

fn auto_composer_height(text: const u8[:], available: f32, win_h: f32) -> f32 {
    let min_h, max_h = composer_bounds(win_h);
    let base = if win_h < 560.0 { 108.0 } else { 116.0 };
    let draft_width = if available > 44.0 { available - 44.0 } else { 120.0 };
    let rows = composer_text_rows(text, draft_width);
    let desired = base + ((rows - 1) as! f32) * 12.0;
    return if desired < min_h { min_h } else if desired > max_h { max_h } else { desired };
}

fn clamp_composer_height(st_h: i32, win_h: f32) -> f32 {
    let def_h: f32 = if win_h < 560 { 108.0 } else { 116.0 };
    if st_h <= 0 { return def_h; }
    let min_h, max_h = composer_bounds(win_h);
    let h = st_h as f32;
    return if h < min_h { min_h } else if h > max_h { max_h } else { h };
}

fn intro_clamp01(v: f32) -> f32 {
    if v < 0.0 { return 0.0; }
    if v > 1.0 { return 1.0; }
    return v;
}

fn intro_ease_out4(u: f32) -> f32 {
    let t = 1.0 - intro_clamp01(u);
    let t2 = t * t;
    return 1.0 - t2 * t2;
}

fn intro_ease_out_expo(u: f32) -> f32 {
    let c = intro_clamp01(u);
    if c >= 0.999 { return 1.0; }
    return 1.0 - (pow(2.0, (-10.0 * c) as f64) as f32);
}

fn intro_elapsed_sec(st: const chat_state::KChatState&) -> f32 {
    if !st.intro_active { return 0.0; }
    let dt = st.intro_now_ms - st.intro_started_ms;
    if dt <= 0 { return 0.0; }
    return (dt as! f32) / 1000.0;
}

fn intro_leave_progress(st: const chat_state::KChatState&) -> f32 {
    if !st.intro_active || !st.intro_leaving { return 0.0; }
    let dt = st.intro_now_ms - st.intro_leave_ms;
    if dt <= 0 { return 0.0; }
    return intro_clamp01(dt / 520.0);
}

// Per-tile choreography opacity (shared by ui.k layout and main.k icon compositing).
fn intro_tile_alpha(st: const chat_state::KChatState&, idx: i64) -> f32 {
    let delays: f32[7] = [0.65, 0.82, 0.94, 1.08, 1.18, 1.30, 1.40];
    let d = if idx >= 0 && idx < 7 { delays[idx] } else { 0.85 };
    let t = intro_elapsed_sec(st);
    let lp = intro_leave_progress(st);
    let enter = intro_ease_out4((t - d) / 0.82);
    let leave_fade = 1.0 - intro_clamp01(lp * 1.55);
    return enter * leave_fade;
}

fn intro_cta_alpha(st: const chat_state::KChatState&) -> f32 {
    let t = intro_elapsed_sec(st);
    let lp = intro_leave_progress(st);
    let enter = intro_ease_out_expo((t - 2.15) / 0.72);
    let leave_fade = 1.0 - intro_clamp01(lp * 2.2);
    return enter * leave_fade;
}

fn elevate_intro_tile(el: kgpui::Element, dpi: f32) -> kgpui::Element {
    let ambient = kgpui::BoxShadow {
        offset:        kgpui::Point { 0.0, dp(16.0, dpi) },
        blur_radius:   dp(20.0, dpi),
        spread_radius: dp(-4.0, dpi),
        ink:           theme::hex(0x0b1a6b),
        opacity:       0.44,
        inset:         false,
    };
    let contact = kgpui::BoxShadow {
        offset:        kgpui::Point { 0.0, dp(3.0, dpi) },
        blur_radius:   dp(5.0, dpi),
        spread_radius: dp(-1.0, dpi),
        ink:           theme::hex(0x05091c),
        opacity:       0.24,
        inset:         false,
    };
    return el.shadow(ambient, contact);
}

fn intro_view(draft: kgpui::Elements&, st: const chat_state::KChatState&, dpi: f32, width: f32, vp_h: f32) {
    let zh = st.zh;
    let t = intro_elapsed_sec(st);
    let lp = intro_leave_progress(st);
    let leave_fade = 1.0 - intro_clamp01(lp * 1.8);
    let leave_out = lp * lp;

    // 7 floating constellation tiles: [0] Hero KChat logo + [1..6] core capability badges
    let rel_x: f32[7] = [0.00, -0.32, 0.31, -0.39, 0.38, -0.25, 0.26];
    let rel_y: f32[7] = [0.20, 0.22, 0.19, 0.52, 0.48, 0.76, 0.75];
    let sizes: f32[7] = [78.0, 60.0, 58.0, 54.0, 62.0, 52.0, 56.0];
    let fly_x: f32[7] = [0.0, -110.0, 110.0, -140.0, 140.0, -90.0, 95.0];
    let fly_y: f32[7] = [-90.0, -55.0, -70.0, 12.0, -16.0, 92.0, 86.0];
    let dly:   f32[7] = [0.65, 0.82, 0.94, 1.08, 1.18, 1.30, 1.40];
    let dr_dx: f32[7] = [0.0, 4.5, -4.0, 3.5, -4.5, 3.0, -3.5];
    let dr_dy: f32[7] = [-6.0, -9.0, -8.0, -7.5, -9.5, -7.0, -8.5];
    let freq:  f32[7] = [0.72, 0.62, 0.68, 0.58, 0.66, 0.54, 0.64];

    let _ = draft.container(-1,
        kgpui::div(3905).column(0).w_full().h_full().bg(kgpui::rgba(theme::hex(0x090a0e))).relative(),
        "KChat Intro") { stage, root =>

        // Floating capability constellation cards
        for i in 7 {
            let u = (t - dly[i]) / 0.82;
            let e = intro_ease_out4(u);
            let a = intro_tile_alpha(st, i);
            if a > 0.01 {
                let sc: f32 = 0.68 + 0.32 * e - 0.10 * leave_out;
                let s = sizes[i] * sc;
                let drift_t = if t > dly[i] + 0.55 { t - (dly[i] + 0.55) } else { 0.0 };
                let phase = (i as f32) * 1.17;
                let dx = dr_dx[i] * (sin((drift_t * freq[i] + phase) as f64) as f32);
                let dy = dr_dy[i] * (0.5 - 0.5 * (cos((drift_t * freq[i] * 0.92 + phase) as f64) as f32));
                let cx = width * (0.5 + rel_x[i]) + fly_x[i] * (1.0 - e) + fly_x[i] * 0.35 * leave_out + dx;
                let cy = vp_h * rel_y[i] + fly_y[i] * (1.0 - e) + fly_y[i] * 0.35 * leave_out + dy;
                if i == 0 {
                    // Hero KChat app icon floats directly without an outer dark border box
                    let _ = stage.child(root,
                        elevate_intro_tile(
                            kgpui::div(3910).absolute().left(dp(cx - s * 0.5, dpi)).top(dp(cy - s * 0.5, dpi))
                                .w(dp(s, dpi)).h(dp(s, dpi)).rounded(dp(s * 0.24, dpi)).opacity(a),
                            dpi),
                        "");
                } else {
                    let _ = stage.child(root,
                        elevate_intro_tile(
                            kgpui::div(3910 + i).absolute().left(dp(cx - s * 0.5, dpi)).top(dp(cy - s * 0.5, dpi))
                                .w(dp(s, dpi)).h(dp(s, dpi)).rounded(dp(s * 0.25, dpi))
                                .bg(kgpui::rgba(theme::hex(0xf8f9fc)))
                                .outline(kgpui::rgba(theme::hex(0xffffff), 0.88), dp(1, dpi)).opacity(a),
                            dpi),
                        "");
                }
            }
        }

        // Staggered 3-part editorial headline (tight continuous CJK with zero inter-word gap)
        let title_y = vp_h * 0.40;
        let w0_a = intro_ease_out_expo((t - 1.55) / 0.78) * leave_fade;
        let w1_a = intro_ease_out_expo((t - 1.69) / 0.78) * leave_fade;
        let w2_a = intro_ease_out_expo((t - 1.83) / 0.78) * leave_fade;
        let w0_dy = 20.0 * (1.0 - intro_ease_out_expo((t - 1.55) / 0.78));
        let w1_dy = 20.0 * (1.0 - intro_ease_out_expo((t - 1.69) / 0.78));
        let w2_dy = 20.0 * (1.0 - intro_ease_out_expo((t - 1.83) / 0.78));
        let head_sz: f32 = if width < 760.0 { 36.0 } else { 46.0 };
        let _ = stage.container(root,
            kgpui::div(3919).absolute().left(0).top(dp(title_y, dpi)).w_full().h(dp(64, dpi))
                .row(dp(if zh { 0 } else { 12 }, dpi)).items_center().justify_center(),
            "IntroHeadline") { hr, hp =>
            let w0_w: f32 = if zh { head_sz * 2.0 } else { head_sz * 4.35 };
            let w1_w: f32 = if zh { head_sz * 2.0 } else { head_sz * 3.55 };
            let w2_w: f32 = if zh { head_sz * 2.0 } else { head_sz * 2.35 };
            if w0_a > 0.01 {
                let _ = hr.child(hp, kgpui::div(3920).w(dp(w0_w, dpi)).h(dp(58, dpi)).pt(dp(w0_dy, dpi))
                    .foreground(theme::hex(0xf4f6ff), dp(head_sz, dpi)).font_weight(700).opacity(w0_a),
                    theme::tr(zh, "Connect", "连接"));
            }
            if w1_a > 0.01 {
                let _ = hr.child(hp, kgpui::div(3921).w(dp(w1_w, dpi)).h(dp(58, dpi)).pt(dp(w1_dy, dpi))
                    .foreground(theme::hex(0xf4f6ff), dp(head_sz, dpi)).font_weight(700).opacity(w1_a),
                    theme::tr(zh, "People", "人与"));
            }
            if w2_a > 0.01 {
                let _ = hr.child(hp, kgpui::div(3922).w(dp(w2_w, dpi)).h(dp(58, dpi)).pt(dp(w2_dy, dpi))
                    .foreground(theme::hex(0xa5b4ff), dp(head_sz, dpi)).font_weight(700).opacity(w2_a),
                    theme::tr(zh, "& AI", "智能"));
            }
        };

        // Signature Heat-Flow CTA pill (`3900`, composited with brand::upload_heat_pill in main.k)
        let cta_a = intro_cta_alpha(st);
        if cta_a > 0.01 {
            let cta_w: f32 = 228.0;
            let cta_h: f32 = 46.0;
            let cta_u = intro_ease_out_expo((t - 2.15) / 0.72);
            let cta_y = title_y + 88.0 + 14.0 * (1.0 - cta_u);
            let _ = stage.child(root,
                kgpui::div(3900).absolute().left(dp((width - cta_w) * 0.5, dpi)).top(dp(cta_y, dpi))
                    .w(dp(cta_w, dpi)).h(dp(cta_h, dpi)).rounded_full()
                    .foreground(theme::hex(0xffffff), dp(15, dpi)).font_weight(600)
                    .opacity(cta_a).on_click(ACT_INTRO_ENTER),
                theme::tr(zh, "Get Started  ›", "开始使用  ›"));
        }

        // Subtle top-right Skip pill (available immediately so users can skip anytime)
        let skip_a = intro_clamp01((t - 0.15) / 0.40) * leave_fade;
        if skip_a > 0.01 {
            let _ = stage.child(root,
                kgpui::div(3901).absolute().top(dp(18, dpi)).right(dp(22, dpi))
                    .w(dp(88, dpi)).h(dp(30, dpi)).rounded_full()
                    .bg(kgpui::rgba(theme::hex(0x141724), 0.72))
                    .hover(kgpui::rgba(theme::hex(0x22273d), 0.90))
                    .outline(kgpui::rgba(theme::hex(0xffffff), 0.14), dp(1, dpi))
                    .foreground(theme::hex(0xd4d8ee), dp(12, dpi)).opacity(skip_a)
                    .on_click(ACT_INTRO_ENTER),
                theme::tr(zh, "Skip  Esc", "跳过  Esc"));
        }
    };
}

fn render_trade_card_bubble(bc: kgpui::Elements&, bp2: i64, base: i64, i: i64, raw_content: const u8[:], limit: f32, zh: bool, accent: i32, p: const theme::Palette&, dpi: f32) {
    var card = kplugin::PluginCardEnvelope { .. };
    let ok_c = kplugin::decode_card_envelope(raw_content, card);
    let cw = if limit < 332.0 { limit } else { 332.0 };
    let _ = bc.container(bp2, kgpui::div(base + 1).w(dp(cw, dpi))
        .column(dp(6, dpi)).padding(dp(12, dpi), dp(11, dpi)).rounded(dp(10, dpi))
        .bg(kgpui::rgba(if p.dark { p.bubble_in } else { theme::hex(0xf8fafc) }))
        .outline(kgpui::rgba(p.primary, 0.38), dp(1, dpi)), "TradeCard") { tc2, tcp2 =>
        let _ = tc2.container(tcp2, kgpui::div(25410000 + i).row(dp(6, dpi)).items_center().w_full(), "TradeCardHead") { th, thp =>
            let ct_txt = if ok_c && card.title.len > 0 { card.title[..] } else { theme::tr(zh, "KTrade Analytics Card", "KTrade 金融卡片") };
            let _ = th.child(thp, kgpui::div(25420000 + i).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.strong, dp(13.5, dpi)).font_weight(700), ct_txt);
            let badge_txt = if ok_c && card.source_badge.len > 0 { card.source_badge[..] } else { "KTRADE" };
            let _ = th.child(thp, kgpui::div(25430000 + i).px(dp(6, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi))
                .bg(kgpui::rgba(p.primary, 0.14)).foreground(theme::accent_ink(accent, p.dark), dp(10, dpi)).font_weight(600), badge_txt);
        };
        if ok_c && card.subtitle.len > 0 {
            let _ = tc2.child(tcp2, kgpui::div(25440000 + i).w_full().text_left().truncate().foreground(p.muted, dp(12, dpi)), card.subtitle[..]);
        }
        if ok_c && card.metric_count > 0 {
            let _ = tc2.container(tcp2, kgpui::div(25450000 + i).row(dp(6, dpi)).w_full().py(dp(4, dpi)), "TradeCardMetrics") { tm, tmp =>
                let mc = if card.metric_count > 3 { 3 } else { card.metric_count };
                for mi2 in 0..mc {
                    let met = card.metrics[mi2];
                    let mcol = if met.tone == kplugin::TONE_BULL { p.green_ink }
                        else if met.tone == kplugin::TONE_BEAR { p.danger }
                        else { p.strong };
                    let _ = tm.container(tmp, kgpui::div(25460000 + i * 8 + mi2).flex_1().column(dp(2, dpi)).padding(dp(6, dpi), dp(5, dpi)).rounded(dp(6, dpi))
                        .bg(kgpui::rgba(p.tray)), "TradeMetric") { mb, mbp =>
                        let _ = mb.child(mbp, kgpui::div(25470000 + i * 8 + mi2).w_full().text_left().truncate().foreground(p.muted, dp(10, dpi)), met.label[..]);
                        let _ = mb.child(mbp, kgpui::div(25480000 + i * 8 + mi2).w_full().text_left().truncate().foreground(mcol, dp(12, dpi)).font_weight(700), met.value[..]);
                    };
                }
            };
        }
        if ok_c && card.summary.len > 0 {
            let _ = tc2.child(tcp2, kgpui::div(25490000 + i).w_full().text_left().whitespace_normal().line_clamp(2).foreground(p.muted, dp(11.5, dpi)), card.summary[..]);
        }
        let _ = tc2.container(tcp2, kgpui::div(25500000 + i).row(dp(8, dpi)).w_full().pt(dp(2, dpi)), "TradeCardActions") { ta, tap =>
            let _ = ta.child(tap, paint_tone(kgpui::div(25510000 + i).flex_1().h(dp(28, dpi)).rounded(dp(6, dpi)), 25510000 + i, p.primary, p.hover, p.chip)
                .foreground(p.on_primary, dp(12, dpi)).font_weight(600).on_click(ACT_CARD_OPEN_BASE + i),
                theme::tr(zh, "Open Live Chart", "打开实时图表"));
            let _ = ta.child(tap, paint_tone(kgpui::div(25520000 + i).flex_1().h(dp(28, dpi)).rounded(dp(6, dpi)), 25520000 + i, p.tray, p.hover, p.chip)
                .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).foreground(p.strong, dp(12, dpi)).font_weight(600).on_click(ACT_CARD_KSTUDIO_BASE + i),
                theme::tr(zh, "Open in KStudio", "在 KStudio 打开"));
        };
    };
}

fn render_cashtag_bar(bc: kgpui::Elements&, bp2: i64, i: i64, text: const u8[:], accent: i32, p: const theme::Palette&, dpi: f32) {
    var ctags = kplugin::CashtagList { .. };
    let ctag_n = kplugin::extract_cashtags(text, ctags);
    if ctag_n <= 0 { return; }
    let _ = bc.container(bp2, kgpui::div(25600000 + i).row(dp(6, dpi)).pt(dp(3, dpi)), "CashtagBar") { cb, cbp =>
        for ti in 0..ctag_n {
            let _ = cb.child(cbp, paint_tone(kgpui::div(25610000 + i * 4 + ti).px(dp(8, dpi)).h(dp(22, dpi)).rounded(dp(11, dpi)), 25610000 + i * 4 + ti,
                if p.dark { theme::hex(0x1b263b) } else { theme::hex(0xeef4ff) }, p.hover, p.chip)
                .outline(kgpui::rgba(p.primary, 0.42), dp(1, dpi))
                .foreground(theme::accent_ink(accent, p.dark), dp(11, dpi)).font_weight(600)
                .on_click(ACT_CASHTAG_BASE + i * 4 + ti),
                str("$", ctags.symbols[ti][..], " ↗"));
        }
    };
}

fn render_trade_drawer(cv: kgpui::Elements&, cvp: i64, st: const chat_state::KChatState&, width: f32, zh: bool, p: const theme::Palette&, dpi: f32) {
    let tdw: f32 = if width >= 1120.0 { 420.0 } else { 340.0 };
    let _ = cv.container(cvp, kgpui::div(18700).column(dp(6, dpi)).w(dp(tdw, dpi)).h_full().flex_none()
        .bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)).padding(dp(8, dpi), dp(8, dpi)), "TradeDrawer") { td, tdp =>
        let _ = td.container(tdp, kgpui::div(18701).row(dp(6, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none(), "TradeDrawerHead") { th, thp =>
            let _ = th.child(thp, kgpui::div(18702).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.strong, dp(13, dpi)).font_weight(700),
                str("KTrade · ", st.trade_symbol[..], " ", st.trade_tf[..]));
            let _ = th.child(thp, paint_tone(kgpui::div(18703).px(dp(7, dpi)).h(dp(22, dpi)).rounded(dp(5, dpi)), 18703, p.tray, p.hover, p.chip)
                .foreground(p.strong, dp(11, dpi)).on_click(ACT_TRADE_OPEN_FULL), theme::tr(zh, "Expand", "全屏"));
            let _ = th.child(thp, paint_tone(kgpui::div(18704).w(dp(22, dpi)).h(dp(22, dpi)).rounded(dp(5, dpi)), 18704, p.tray, p.hover, p.chip)
                .foreground(p.muted, dp(12, dpi)).on_click(ACT_TRADE_DRAWER_CLOSE), "×");
        };
        let _ = td.container(tdp, kgpui::div(18710).row(dp(4, dpi)).items_center().w_full().h(dp(24, dpi)).flex_none(), "TradeDrawerTF") { tfb, tfbp =>
            let _ = tfb.child(tfbp, paint_tone(kgpui::div(18711).px(dp(6, dpi)).h(dp(22, dpi)).rounded(dp(4, dpi)), 18711, if st.trade_tf[..] == "15m" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_tf[..] == "15m" { p.on_primary } else { p.muted }, dp(10.5, dpi)).on_click(ACT_TRADE_TF_15M), "15m");
            let _ = tfb.child(tfbp, paint_tone(kgpui::div(18712).px(dp(6, dpi)).h(dp(22, dpi)).rounded(dp(4, dpi)), 18712, if st.trade_tf[..] == "1h" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_tf[..] == "1h" { p.on_primary } else { p.muted }, dp(10.5, dpi)).on_click(ACT_TRADE_TF_1H), "1h");
            let _ = tfb.child(tfbp, paint_tone(kgpui::div(18713).px(dp(6, dpi)).h(dp(22, dpi)).rounded(dp(4, dpi)), 18713, if st.trade_tf[..] == "4h" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_tf[..] == "4h" { p.on_primary } else { p.muted }, dp(10.5, dpi)).on_click(ACT_TRADE_TF_4H), "4h");
            let _ = tfb.child(tfbp, paint_tone(kgpui::div(18714).px(dp(6, dpi)).h(dp(22, dpi)).rounded(dp(4, dpi)), 18714, if st.trade_tf[..] == "1D" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_tf[..] == "1D" { p.on_primary } else { p.muted }, dp(10.5, dpi)).on_click(ACT_TRADE_TF_1D), "1D");
            let _ = tfb.child(tfbp, paint_tone(kgpui::div(18715).px(dp(6, dpi)).h(dp(22, dpi)).rounded(dp(4, dpi)), 18715, if st.trade_ind_rsi { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_ind_rsi { p.on_primary } else { p.muted }, dp(10.5, dpi)).on_click(ACT_TRADE_IND_RSI), "RSI");
            let _ = tfb.child(tfbp, paint_tone(kgpui::div(18716).px(dp(6, dpi)).h(dp(22, dpi)).rounded(dp(4, dpi)), 18716, if st.trade_ind_vpvr { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_ind_vpvr { p.on_primary } else { p.muted }, dp(10.5, dpi)).on_click(ACT_TRADE_IND_VPVR), "VPVR");
        };
        let _ = td.child(tdp, kgpui::div(TRADE_CANVAS_NODE_ID).flex_1().w_full().rounded(dp(8, dpi)).bg(kgpui::rgba(theme::hex(0x151619))), "");
        if st.trade_backtest_sum.len > 0 {
            let _ = td.child(tdp, kgpui::div(18725).w_full().h(dp(20, dpi)).flex_none().text_left().truncate().foreground(p.green_ink, dp(11, dpi)).font_weight(600), st.trade_backtest_sum[..]);
        }
        let _ = td.container(tdp, kgpui::div(18720).row(dp(6, dpi)).w_full().h(dp(30, dpi)).flex_none(), "TradeDrawerFooter") { tf2, tfp2 =>
            let _ = tf2.child(tfp2, paint_tone(kgpui::div(18721).flex_1().h(dp(28, dpi)).rounded(dp(6, dpi)), 18721, p.primary, p.hover, p.chip)
                .foreground(p.on_primary, dp(11.5, dpi)).font_weight(600).on_click(ACT_TRADE_SHARE_CHAT), theme::tr(zh, "Share Card", "发到聊天"));
            let _ = tf2.child(tfp2, paint_tone(kgpui::div(18722).flex_1().h(dp(28, dpi)).rounded(dp(6, dpi)), 18722, p.tray, p.hover, p.chip)
                .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).foreground(p.strong, dp(11.5, dpi)).font_weight(600).on_click(ACT_TRADE_RUN_PINE), theme::tr(zh, "Backtest", "回测"));
            let _ = tf2.child(tfp2, paint_tone(kgpui::div(18723).flex_1().h(dp(28, dpi)).rounded(dp(6, dpi)), 18723, p.tray, p.hover, p.chip)
                .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).foreground(p.strong, dp(11.5, dpi)).font_weight(600).on_click(ACT_TRADE_OPEN_KSTUDIO), "KStudio");
        };
    };
}

fn render_kcode_workspace(ac: kgpui::Elements&, acp: i64, st: const chat_state::KChatState&, active_field: i32, sidebar: f32, zh: bool, p: const theme::Palette&, dpi: f32) {
    let split_hot = st.resizing_sidebar || st.hover_sidebar_split;
    kcode_work_ui::render(ac, acp, kcode_workbench::g_wb, active_field, st.preedit[..], sidebar, split_hot, zh, p, dpi);
}

fn render_trade_workspace(ac: kgpui::Elements&, acp: i64, st: const chat_state::KChatState&, zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = ac.container(acp, kgpui::div(18850).column(dp(8, dpi)).flex_1().h_full().bg(kgpui::rgba(p.card)).padding(dp(12, dpi), dp(12, dpi)), "TradeWorkspace") { tw, twp =>
        let _ = tw.container(twp, kgpui::div(18851).row(dp(8, dpi)).items_center().w_full().h(dp(36, dpi)).flex_none(), "TradeTopBar") { tb, tbp =>
            let _ = tb.child(tbp, kgpui::div(18852).h(dp(24, dpi)).px(dp(4, dpi)).foreground(p.strong, dp(15, dpi)).font_weight(700),
                str("KTrade · ", st.trade_symbol[..]));
            let _ = tb.child(tbp, paint_tone(kgpui::div(18853).px(dp(8, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18853, if st.trade_symbol[..] == "BTCUSDT" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_symbol[..] == "BTCUSDT" { p.on_primary } else { p.strong }, dp(11.5, dpi)).on_click(ACT_TRADE_SYM_BTC), "BTC");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18854).px(dp(8, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18854, if st.trade_symbol[..] == "ETHUSDT" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_symbol[..] == "ETHUSDT" { p.on_primary } else { p.strong }, dp(11.5, dpi)).on_click(ACT_TRADE_SYM_ETH), "ETH");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18855).px(dp(8, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18855, if st.trade_symbol[..] == "SOLUSDT" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_symbol[..] == "SOLUSDT" { p.on_primary } else { p.strong }, dp(11.5, dpi)).on_click(ACT_TRADE_SYM_SOL), "SOL");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18856).px(dp(8, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18856, if st.trade_symbol[..] == "ETH-PERP" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_symbol[..] == "ETH-PERP" { p.on_primary } else { p.strong }, dp(11.5, dpi)).on_click(ACT_TRADE_SYM_ETHP), "ETH-PERP");
            let _ = tb.child(tbp, kgpui::div(18857).w(dp(8, dpi)).h(dp(1, dpi)), "");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18858).px(dp(7, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18858, if st.trade_tf[..] == "15m" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_tf[..] == "15m" { p.on_primary } else { p.muted }, dp(11, dpi)).on_click(ACT_TRADE_TF_15M), "15m");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18859).px(dp(7, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18859, if st.trade_tf[..] == "1h" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_tf[..] == "1h" { p.on_primary } else { p.muted }, dp(11, dpi)).on_click(ACT_TRADE_TF_1H), "1h");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18860).px(dp(7, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18860, if st.trade_tf[..] == "4h" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_tf[..] == "4h" { p.on_primary } else { p.muted }, dp(11, dpi)).on_click(ACT_TRADE_TF_4H), "4h");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18861).px(dp(7, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18861, if st.trade_tf[..] == "1D" { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_tf[..] == "1D" { p.on_primary } else { p.muted }, dp(11, dpi)).on_click(ACT_TRADE_TF_1D), "1D");
            let _ = tb.child(tbp, kgpui::div(18862).flex_1().h(dp(1, dpi)), "");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18863).px(dp(7, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18863, if st.trade_ind_ema { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_ind_ema { p.on_primary } else { p.muted }, dp(11, dpi)).on_click(ACT_TRADE_IND_EMA), "EMA");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18864).px(dp(7, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18864, if st.trade_ind_rsi { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_ind_rsi { p.on_primary } else { p.muted }, dp(11, dpi)).on_click(ACT_TRADE_IND_RSI), "RSI");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18865).px(dp(7, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18865, if st.trade_ind_macd { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_ind_macd { p.on_primary } else { p.muted }, dp(11, dpi)).on_click(ACT_TRADE_IND_MACD), "MACD");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18866).px(dp(7, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 18866, if st.trade_ind_vpvr { p.primary } else { p.tray }, p.hover, p.chip).foreground(if st.trade_ind_vpvr { p.on_primary } else { p.muted }, dp(11, dpi)).on_click(ACT_TRADE_IND_VPVR), "VPVR");
            let _ = tb.child(tbp, paint_tone(kgpui::div(18867).px(dp(10, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 18867, p.tray, p.hover, p.chip).outline(kgpui::rgba(p.line_strong), dp(1, dpi)).foreground(p.strong, dp(11.5, dpi)).font_weight(600).on_click(ACT_TRADE_RUN_PINE), theme::tr(zh, "Run Backtest", "运行回测"));
            let _ = tb.child(tbp, paint_tone(kgpui::div(18868).px(dp(10, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 18868, p.primary, p.hover, p.chip).foreground(p.on_primary, dp(11.5, dpi)).font_weight(600).on_click(ACT_TRADE_SHARE_CHAT), theme::tr(zh, "Share to Chat", "发卡片到群"));
            let _ = tb.child(tbp, paint_tone(kgpui::div(18869).px(dp(10, dpi)).h(dp(28, dpi)).rounded(dp(6, dpi)), 18869, p.tray, p.hover, p.chip).outline(kgpui::rgba(p.line_strong), dp(1, dpi)).foreground(p.strong, dp(11.5, dpi)).font_weight(600).on_click(ACT_TRADE_OPEN_KSTUDIO), "KStudio");
        };
        let _ = tw.child(twp, kgpui::div(TRADE_CANVAS_NODE_ID).flex_1().w_full().rounded(dp(10, dpi)).bg(kgpui::rgba(theme::hex(0x151619))).outline(kgpui::rgba(p.line), dp(1, dpi)), "");
        let _ = tw.container(twp, kgpui::div(18870).row(dp(12, dpi)).items_center().w_full().h(dp(26, dpi)).flex_none(), "TradeStatusBar") { sb, sbp =>
            let _ = sb.child(sbp, kgpui::div(18871).h(dp(20, dpi)).foreground(p.muted, dp(11.5, dpi)),
                str(st.trade_source[..], "  |  Price ", st.trade_last_price[..], "  |  RSI(14) ", st.trade_last_rsi[..], "  |  ", st.trade_last_trend[..]));
            if st.trade_backtest_sum.len > 0 {
                let _ = sb.child(sbp, kgpui::div(18872).flex_1().h(dp(20, dpi)).text_right().truncate().foreground(p.green_ink, dp(11.5, dpi)).font_weight(600), st.trade_backtest_sum[..]);
            }
        };
    };
}

// A truncated label's intrinsic width can be just the ellipsis. Measure the uncut title
// with the same face, pixel scale and weight used by measure_runs.
fn chat_title_width(text: const u8[:], faces: const kgpui::TrueTypeFace[:], dpi: f32, scale: i64, rtl: bool) -> f32 {
    if text.len == 0 { return 0.0; }
    var layout = kgpui::LabelLayout { .. };
    if faces.len > 0 && scale > 0 && dpi > 0.0 && layout.layout_weighted(faces, text, 14.5 * dpi * scale, 600, -1,
        if rtl { kgpui::Direction.Rtl } else { kgpui::Direction.Ltr }) {
        return ceil(layout.width / scale / dpi) + 3.0;
    }
    return bubble_width(text, 14.5) - 20.0;
}

fn chat_title_count(group: bool, loaded: i64, total: i64) -> i64
    requires valid_loaded: loaded >= 0
    ensures nonnegative: result >= 0
    ensures direct_has_no_count: group || result == 0
    ensures prefer_loaded: !group || loaded <= 0 || loaded >= 500 || result == loaded
{
    if !group { return 0; }
    if (loaded == 0 || loaded >= 500) && total > loaded { return total; }
    return loaded;
}

fn composer_send_ready(muted: bool, busy: bool, text_present: bool, files: i64, editing: bool, edit_pending: bool) -> bool
    ensures lock_while_sending: !result || (!muted && !busy)
    ensures content_required: !result || text_present || files > 0
    ensures attachments_alone: muted || busy || editing || files <= 0 || result
    ensures edit_text_only: !editing || !result || (text_present && files == 0 && !edit_pending)
{
    if muted || busy { return false; }
    if editing { return text_present && files == 0 && !edit_pending; }
    return text_present || files > 0;
}

fn draft_strip_height(count: i64, columns: i64, compact: bool) -> i64
    ensures bounded: result == 0 || result == 52 || result == 104
    ensures show_pending: count <= 0 || result > 0
    ensures no_empty_gap: count > 0 || result == 0
    ensures compact_fit: !compact || result <= 52
{
    if count <= 0 { return 0; }
    if count <= columns || compact { return 52; }
    return 104;
}

fn draft_attachment_strip(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                          count: i64, cols: i64, height: i64, available: f32, p: const theme::Palette&, dpi: f32) {
    if count <= 0 || cols <= 0 || height < 52 { return; }
    let room = (available - 38.0 - (cols - 1) * 6.0) / cols;
    let tile_w = if room > 210.0 { 210.0 } else if room < 96.0 { 96.0 } else { room };
    let _ = ui.container(parent, kgpui::div(2470).column(dp(4, dpi)).h(dp(height - 4, dpi)).w_full()
        .flex_none().track_scroll().overflow_hidden(), "DraftAttachments") { strip, sp =>
        for r in (count + cols - 1) / cols {
            let _ = strip.container(sp, kgpui::div(35100000 + r).row(dp(6, dpi)).flex_none().h(dp(48, dpi)).w_full(), "DraftRow") { row, rp =>
                for c in cols {
                    let ordinal = r * cols + c;
                    if ordinal >= count { break; }
                    let i = chat_state::draft_attachment_index(st, ordinal);
                    if i < 0 || i >= st.draft_attachments.len { continue; }
                    let item = st.draft_attachments[i];
                    let rim = if item.failed { p.danger } else { p.line };
                    let _ = row.container(rp, kgpui::div(35400000 + i).row(dp(6, dpi)).items_center()
                        .w(dp(tile_w, dpi)).h_full().flex_none().px(dp(6, dpi)).rounded(dp(8, dpi))
                        .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(rim), dp(1, dpi)), "DraftFile") { tile, tp =>
                        let preview = kgpui::div(DRAFT_FILE_PREVIEW + i).w(dp(36, dpi)).h(dp(36, dpi)).flex_none()
                            .rounded(dp(6, dpi)).bg(kgpui::rgba(p.chip)).foreground(p.primary, dp(10, dpi)).font_weight(600);
                        let ext = name_extension(item.name[..]);
                        let _ = tile.child(tp, preview, if item.image { "" } else if ext.len > 0 { ext[..] } else { "FILE" }, item.name[..]);
                        let _ = tile.container(tp, kgpui::div(35600000 + i).column(dp(1, dpi)).flex_1().overflow_hidden(), "DraftFileInfo") { info, ip =>
                            let _ = info.child(ip, kgpui::div(35700000 + i).w_full().h(dp(17, dpi)).text_left()
                                .truncate().foreground(p.strong, dp(12, dpi)).font_weight(500), item.name[..], item.name[..]);
                            let size = file_size_label(item.size);
                            let _ = info.child(ip, kgpui::div(35800000 + i).w_full().h(dp(15, dpi)).text_left()
                                .truncate().foreground(if item.failed { p.danger } else { p.muted }, dp(11, dpi)),
                                if item.failed { theme::tr(st.zh, "Failed · retry", "失败，重新发送") }
                                else if item.sending { theme::tr(st.zh, "Sending…", "发送中…") } else { size[..] });
                        };
                        if !item.sending {
                            let _ = tile.child(tp, kgpui::div(DRAFT_FILE_REMOVE + i).w(dp(21, dpi)).h(dp(21, dpi))
                                .flex_none().rounded_full().hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(15, dpi))
                                .on_click(ACT_REMOVE_DRAFT_FILE + i), "×", theme::tr(st.zh, "Remove attachment", "移除附件"));
                        }
                    };
                }
            };
        }
    };
}

fn activity_item_matches_filter(filter: i32, item: const activity::Item&) -> bool {
    return activity::item_matches_filter(filter, item);
}

fn activity_visible_count(st: const chat_state::KChatState&) -> i64 {
    var n: i64 = 0;
    for item in st.activity_items { if activity::item_matches_view(st.activity_filter, st.activity_unread_only, item) { n += 1; } }
    return n;
}

fn activity_cat_color(cat: i32, p: const theme::Palette&) -> kgpui::Color {
    if cat == activity::CAT_RELEASE { return p.green_ink; }
    if cat == activity::CAT_FEAT { return p.primary; }
    if cat == activity::CAT_FIX { return theme::hex(0xd97706); }
    if cat == activity::CAT_PERF { return theme::hex(0x7c3aed); }
    if cat == activity::CAT_TEST { return theme::hex(0x0d9488); }
    return p.muted;
}

const ACTIVITY_MAX_RENDER_ITEMS: i64 = 80;

fn brand_slot_id(kind: i64, serial: i64) -> i64
    requires valid_kind: kind >= 0 && kind < 10
    requires valid_serial: serial >= 0 && serial < 1000
    ensures in_brand_slot_range: result >= BRAND_SLOT_BASE && result < BRAND_SLOT_BASE + 10000
{
    return BRAND_SLOT_BASE + serial * 10 + kind;
}

fn activity_card_brand_serial(shown: i64) -> i64
    requires valid_shown: shown >= 0 && shown < ACTIVITY_MAX_RENDER_ITEMS
    ensures in_activity_clip_range: result >= 20 && result < 1000
{
    return 20 + shown;
}

fn activity_card_icon_serial(shown: i64, offset: i64) -> i64
    requires valid_shown: shown >= 0 && shown < ACTIVITY_MAX_RENDER_ITEMS
    requires valid_offset: offset >= 0 && offset < 2
    ensures in_activity_clip_range: result >= 240 && result < 400
{
    return 240 + shown * 2 + offset;
}

fn brand_logo_box(ui: kgpui::Elements&, parent: i64, kind: i64, serial: i64, sz_pt: f32, dpi: f32) {
    let sid = brand_slot_id(kind, serial);
    let _ = ui.child(parent, kgpui::div(sid).w(dp(sz_pt, dpi)).h(dp(sz_pt, dpi)).flex_none(), "");
}

// Logical start alignment: ui.k's global RTL pass (line 9515) automatically mirrors TextAlign.Left <-> TextAlign.Right.
fn activity_align(el: kgpui::Element, _rtl: bool) -> kgpui::Element {
    return el.text_left();
}

fn render_activity_view(ac: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, active_field: i32,
                        p: const theme::Palette&, dpi: f32, width: f32, height: f32, now_ms: i64) {
    let zh = st.zh;
    let rtl = st.rtl;
    let stage_w = if width > RAIL_W + 56.0 { width - RAIL_W - 56.0 } else { 320.0 };
    let feed_w = if stage_w > 760.0 { 760.0 } else { stage_w };
    let card_bg = if p.dark { theme::hex(0x212226) } else { theme::hex(0xffffff) };
    let page_bg = p.canvas;
    let soft_rim = kgpui::rgba(p.line);
    let tile_act_bg = if p.dark { theme::hex(0x2e2f35) } else { theme::hex(0xf0f1f4) };
    let chevron_ic: i64 = if rtl { 923 } else { 924 };
    let _ = height;

    var github_count: i64 = 0;
    var hn_count:     i64 = 0;
    var rss_count:    i64 = 0;
    var x_count:      i64 = 0;
    var bmk_count:    i64 = 0;
    var unread_count: i64 = 0;
    for feed_item in st.activity_items {
        let sk = activity::source_kind(feed_item.source[..]);
        if sk == activity::SRC_GITHUB { github_count += 1; }
        else if sk == activity::SRC_HN { hn_count += 1; }
        else if sk == activity::SRC_X { x_count += 1; }
        else { rss_count += 1; }
        if feed_item.is_bookmarked { bmk_count += 1; }
        if !feed_item.is_read { unread_count += 1; }
    }
    let visible_count = activity_visible_count(st);
    let avg_sc = chat_state::activity_avg_score(st);
    var avg_sc_buf: u8[>..] = [];
    if avg_sc > 0 { activity::format_horizon_score(avg_sc, avg_sc_buf); }
    var updated_text: u8[>..] = [];
    if st.activity_last_refresh_ms > 0 {
        var clock_text: u8[>..] = [];
        chat_state::format_time_short(st.activity_last_refresh_ms, clock_text);
        updated_text.append(str(theme::tr(zh, "Synced ", "已同步 "), clock_text[..], " · ", unread_count, theme::tr(zh, " unread", " 篇未读")));
        if avg_sc_buf.len > 0 {
            updated_text.append(str(theme::tr(zh, " · Avg ", " · 均分 "), avg_sc_buf[..]));
        }
    } else {
        updated_text.append(theme::tr(zh, "Waiting for first sync", "等待首次同步"));
    }

    let _ = ac.container(parent, kgpui::div(6999).relative().column(0).w_full().h_full().bg(kgpui::rgba(page_bg)), "ActivityRoot") { root, rp_root =>
        // 1. Minimal KStack Sticky Header
        let _ = root.container(rp_root, kgpui::div(7001).row(dp(10, dpi)).items_center().w_full().h(dp(64, dpi)).flex_none()
            .pl(dp(if rtl { 86.0 } else { 28.0 }, dpi)).pr(dp(28.0, dpi)).bg(kgpui::rgba(card_bg)), "ActivityHeader") { h, hp =>
            let _ = h.container(hp, kgpui::div(7002).row(dp(12, dpi)).items_center().flex_1().min_w(0).h_full(), "ActivityTitle") { mark, mp =>
                brand_logo_box(mark, mp, 0, 0, 34.0, dpi);
                let _ = mark.container(mp, kgpui::div(7009).column(dp(2, dpi)).flex_1().min_w(0).h_full().justify_center(), "ActivityTitleCopy") { tc, tcp =>
                    let _ = tc.child(tcp, activity_align(kgpui::div(7003).h(dp(22, dpi)).w_full().truncate().foreground(p.strong, dp(17.5, dpi)).font_weight(700), rtl), theme::tr(zh, "Subscriptions", "订阅动态"));
                    let _ = tc.child(tcp, activity_align(kgpui::div(7004).h(dp(16, dpi)).w_full().truncate().foreground(p.faint, dp(11.5, dpi)), rtl), updated_text[..]);
                };
            };
            let refresh_label = if st.activity_loading { theme::tr(zh, "Refreshing…", "刷新中…") } else { theme::tr(zh, "Refresh", "刷新") };
            let refresh_el = kgpui::div(7005).row(dp(6, dpi)).items_center().justify_center().h(dp(32, dpi)).px(dp(13, dpi)).rounded(dp(8, dpi)).flex_none()
                .bg(kgpui::rgba(p.tray)).hover(kgpui::rgba(p.hover)).outline(soft_rim, dp(1, dpi))
                .foreground(p.ink, dp(12.5, dpi)).font_weight(500).on_click(ACT_ACTIVITY_REFRESH);
            let _ = h.container(hp, refresh_el, "ActivityRefresh") { rb, rbp =>
                icon_box(rb, rbp, 917, IC_TINT_MUTED, 221, 13.5, dpi);
                let _ = rb.child(rbp, kgpui::div(7015).h(dp(18, dpi)).flex_none(), refresh_label);
            };
            let prefs_el = kgpui::div(7006).row(dp(6, dpi)).items_center().justify_center().h(dp(32, dpi)).px(dp(13, dpi)).rounded(dp(8, dpi)).flex_none()
                .bg(kgpui::rgba(if st.activity_preferences_open { p.primary } else { p.tray }))
                .hover(kgpui::rgba(if st.activity_preferences_open { p.primary_hover } else { p.hover }))
                .outline(kgpui::rgba(if st.activity_preferences_open { p.primary } else { p.line }), dp(1, dpi))
                .foreground(if st.activity_preferences_open { p.on_primary } else { p.ink }, dp(12.5, dpi)).font_weight(500).on_click(ACT_ACTIVITY_PREFS);
            let _ = h.container(hp, prefs_el, "ActivityPrefsBtn") { pb, pbp =>
                icon_box(pb, pbp, 936, if st.activity_preferences_open { IC_TINT_WHITE } else { IC_TINT_MUTED }, 222, 13.5, dpi);
                let _ = pb.child(pbp, kgpui::div(7007).h(dp(18, dpi)).flex_none(), theme::tr(zh, "Sources", "订阅管理"));
            };
        };
        let _ = root.child(rp_root, kgpui::div(7019).w_full().h(dp(1, dpi)).flex_none().bg(soft_rim), "");

        // 2. Centered Editorial Reading Column (scroll viewport id = 7000)
        let _ = root.container(rp_root, kgpui::div(7000).column(dp(16, dpi)).items_center().w_full().flex_1().min_h(0)
            .track_scroll().overflow_hidden().px(dp(28, dpi)).py(dp(20, dpi)), "ActivityPage") { page, pp =>

            // 2a. KStack Editorial Subscription Strip (常看订阅号)
            let _ = page.container(pp, kgpui::div(7010).column(dp(14, dpi)).w(dp(feed_w, dpi)).flex_none()
                .px(dp(20, dpi)).py(dp(16, dpi)).rounded(dp(16, dpi)).bg(kgpui::rgba(card_bg)).outline(soft_rim, dp(1, dpi)), "ActivitySubscriptionsBar") { sub_box, sbp =>
                let _ = sub_box.container(sbp, kgpui::div(7011).row(dp(8, dpi)).items_center().w_full().h(dp(26, dpi)), "ActivitySubHeader") { sh, shp =>
                    let _ = sh.child(shp, activity_align(kgpui::div(7012).flex_1().min_w(0).h(dp(18, dpi)).truncate().foreground(p.strong, dp(12.5, dpi)).font_weight(600), rtl), theme::tr(zh, "Subscribed channels", "常看订阅号"));
                    let cadence = str(theme::tr(zh, "Every ", "每 "), st.activity_refresh_minutes, theme::tr(zh, "m", " 分钟"));
                    let _ = sh.child(shp, kgpui::div(7013).h(dp(18, dpi)).flex_none().text_right().foreground(p.faint, dp(11, dpi)), cadence[..]);
                    if unread_count > 0 {
                        let _ = sh.child(shp, kgpui::div(7014).h(dp(24, dpi)).px(dp(10, dpi)).flex_none().rounded_full()
                            .bg(kgpui::rgba(p.tray)).hover(kgpui::rgba(p.hover)).outline(soft_rim, dp(1, dpi))
                            .foreground(p.muted, dp(11, dpi)).font_weight(500)
                            .on_click(ACT_ACTIVITY_MARK_ALL_READ), theme::tr(zh, "Mark all read", "全部已读"));
                    }
                    let unread_pill = kgpui::div(7026).h(dp(24, dpi)).px(dp(11, dpi)).flex_none().rounded_full()
                        .bg(kgpui::rgba(if st.activity_unread_only { p.primary } else { p.tray }))
                        .hover(kgpui::rgba(if st.activity_unread_only { p.primary_hover } else { p.hover }))
                        .outline(kgpui::rgba(if st.activity_unread_only { p.primary } else { p.line }), dp(1, dpi))
                        .foreground(if st.activity_unread_only { p.on_primary } else { p.ink }, dp(11, dpi))
                        .font_weight(if st.activity_unread_only { 600 } else { 500 })
                        .on_click(ACT_ACTIVITY_TOGGLE_UNREAD);
                    let _ = sh.child(shp, unread_pill, theme::tr(zh, "Unread only", "仅看未读"));
                };
                let _ = sub_box.container(sbp, kgpui::div(7020).row(dp(8, dpi)).items_center().w_full().h(dp(68, dpi)), "ActivityAccountStrip") { strip, stp =>
                    let all_active = st.activity_filter == activity::FILTER_ALL;
                    let gh_active = st.activity_filter == activity::FILTER_GITHUB;
                    let hn_active = st.activity_filter == activity::FILTER_HN;
                    let rss_active = st.activity_filter == activity::FILTER_RSS;
                    let x_active = st.activity_filter == activity::FILTER_X;
                    let bmk_active = st.activity_filter == activity::FILTER_BOOKMARKED;

                    // Tile 0: All Subscriptions
                    let _ = strip.container(stp, kgpui::div(7022).column(dp(6, dpi)).items_center().justify_center().w(dp(86, dpi)).h(dp(68, dpi)).flex_none()
                        .rounded(dp(12, dpi)).bg(kgpui::rgba(tile_act_bg, if all_active { 1.0 } else { 0.0 }))
                        .outline(kgpui::rgba(p.strong, if all_active { 0.22 } else { 0.0 }), dp(1, dpi))
                        .hover(kgpui::rgba(p.hover)).on_click(ACT_ACTIVITY_FILTER_ALL), "SubAll") { a0, a0p =>
                        let _ = a0.container(a0p, kgpui::div(70221).w(dp(38, dpi)).h(dp(38, dpi)).flex_none().rounded_full().items_center().justify_center()
                            .outline(kgpui::rgba(p.strong, if all_active { 0.90 } else { 0.0 }), dp(1.8, dpi)), "SubAllAv") { av, avp =>
                            brand_logo_box(av, avp, 0, 10, 32.0, dpi);
                        };
                        let l0 = str(theme::tr(zh, "All", "全部"), " · ", st.activity_items.len);
                        let _ = a0.child(a0p, kgpui::div(70222).w_full().h(dp(16, dpi)).text_center().truncate().foreground(if all_active { p.strong } else { p.muted }, dp(11.5, dpi)).font_weight(if all_active { 600 } else { 500 }), l0[..]);
                    };

                    // Tile 1: Official GitHub Trending (Octocat)
                    let _ = strip.container(stp, kgpui::div(7023).column(dp(6, dpi)).items_center().justify_center().w(dp(96, dpi)).h(dp(68, dpi)).flex_none()
                        .rounded(dp(12, dpi)).bg(kgpui::rgba(tile_act_bg, if gh_active { 1.0 } else { 0.0 }))
                        .outline(kgpui::rgba(p.strong, if gh_active { 0.22 } else { 0.0 }), dp(1, dpi))
                        .hover(kgpui::rgba(p.hover)).on_click(ACT_ACTIVITY_FILTER_GITHUB), "SubGitHub") { a1, a1p =>
                        let _ = a1.container(a1p, kgpui::div(70231).w(dp(38, dpi)).h(dp(38, dpi)).flex_none().rounded_full().items_center().justify_center()
                            .outline(kgpui::rgba(p.strong, if gh_active { 0.90 } else { 0.0 }), dp(1.8, dpi)), "SubGhAv") { av, avp =>
                            brand_logo_box(av, avp, 1, 11, 32.0, dpi);
                        };
                        let l1 = str("GitHub · ", github_count);
                        let _ = a1.child(a1p, kgpui::div(70232).w_full().h(dp(16, dpi)).text_center().truncate().foreground(if gh_active { p.strong } else { p.muted }, dp(11.5, dpi)).font_weight(if gh_active { 600 } else { 500 }), l1[..]);
                    };

                    // Tile 2: Official Hacker News
                    let _ = strip.container(stp, kgpui::div(7027).column(dp(6, dpi)).items_center().justify_center().w(dp(94, dpi)).h(dp(68, dpi)).flex_none()
                        .rounded(dp(12, dpi)).bg(kgpui::rgba(tile_act_bg, if hn_active { 1.0 } else { 0.0 }))
                        .outline(kgpui::rgba(p.strong, if hn_active { 0.22 } else { 0.0 }), dp(1, dpi))
                        .hover(kgpui::rgba(p.hover)).on_click(ACT_ACTIVITY_FILTER_HN), "SubHN") { a2, a2p =>
                        let _ = a2.container(a2p, kgpui::div(70271).w(dp(38, dpi)).h(dp(38, dpi)).flex_none().rounded_full().items_center().justify_center()
                            .outline(kgpui::rgba(theme::hex(0xff6600), if hn_active { 0.90 } else { 0.0 }), dp(1.8, dpi)), "SubHnAv") { av, avp =>
                            brand_logo_box(av, avp, 2, 12, 32.0, dpi);
                        };
                        let l2 = str("HN · ", hn_count);
                        let _ = a2.child(a2p, kgpui::div(70272).w_full().h(dp(16, dpi)).text_center().truncate().foreground(if hn_active { p.strong } else { p.muted }, dp(11.5, dpi)).font_weight(if hn_active { 600 } else { 500 }), l2[..]);
                    };

                    // Tile 3: AI & Tech RSS (Monochrome KStack badge)
                    let _ = strip.container(stp, kgpui::div(7028).column(dp(6, dpi)).items_center().justify_center().w(dp(86, dpi)).h(dp(68, dpi)).flex_none()
                        .rounded(dp(12, dpi)).bg(kgpui::rgba(tile_act_bg, if rss_active { 1.0 } else { 0.0 }))
                        .outline(kgpui::rgba(p.strong, if rss_active { 0.22 } else { 0.0 }), dp(1, dpi))
                        .hover(kgpui::rgba(p.hover)).on_click(ACT_ACTIVITY_FILTER_RSS), "SubRSS") { ar, arp =>
                        let _ = ar.container(arp, kgpui::div(70281).w(dp(38, dpi)).h(dp(38, dpi)).flex_none().rounded_full().items_center().justify_center()
                            .outline(kgpui::rgba(p.strong, if rss_active { 0.90 } else { 0.0 }), dp(1.8, dpi)), "SubRssAv") { av, avp =>
                            let _ = av.child(avp, kgpui::div(70283).w(dp(32, dpi)).h(dp(32, dpi)).rounded_full()
                                .bg(kgpui::rgba(if p.dark { theme::hex(0x3a3b42) } else { theme::hex(0x27272a) }))
                                .text_center().foreground(theme::hex(0xffffff), dp(11.5, dpi)).font_weight(700), "AI");
                        };
                        let lr = str(theme::tr(zh, "Tech/AI", "资讯"), " · ", rss_count);
                        let _ = ar.child(arp, kgpui::div(70282).w_full().h(dp(16, dpi)).text_center().truncate().foreground(if rss_active { p.strong } else { p.muted }, dp(11.5, dpi)).font_weight(if rss_active { 600 } else { 500 }), lr[..]);
                    };

                    // Tile 4: Official X
                    let _ = strip.container(stp, kgpui::div(7024).column(dp(6, dpi)).items_center().justify_center().w(dp(74, dpi)).h(dp(68, dpi)).flex_none()
                        .rounded(dp(12, dpi)).bg(kgpui::rgba(tile_act_bg, if x_active { 1.0 } else { 0.0 }))
                        .outline(kgpui::rgba(p.strong, if x_active { 0.22 } else { 0.0 }), dp(1, dpi))
                        .hover(kgpui::rgba(p.hover)).on_click(ACT_ACTIVITY_FILTER_X), "SubX") { a3, a3p =>
                        let _ = a3.container(a3p, kgpui::div(70241).w(dp(38, dpi)).h(dp(38, dpi)).flex_none().rounded_full().items_center().justify_center()
                            .outline(kgpui::rgba(p.strong, if x_active { 0.90 } else { 0.0 }), dp(1.8, dpi)), "SubXAv") { av, avp =>
                            brand_logo_box(av, avp, 3, 13, 32.0, dpi);
                        };
                        let l3 = str("X · ", x_count);
                        let _ = a3.child(a3p, kgpui::div(70242).w_full().h(dp(16, dpi)).text_center().truncate().foreground(if x_active { p.strong } else { p.muted }, dp(11.5, dpi)).font_weight(if x_active { 600 } else { 500 }), l3[..]);
                    };

                    // Tile 5: Saved Bookmarks (收藏)
                    let _ = strip.container(stp, kgpui::div(7029).column(dp(6, dpi)).items_center().justify_center().w(dp(82, dpi)).h(dp(68, dpi)).flex_none()
                        .rounded(dp(12, dpi)).bg(kgpui::rgba(tile_act_bg, if bmk_active { 1.0 } else { 0.0 }))
                        .outline(kgpui::rgba(theme::hex(0xd97706), if bmk_active { 0.45 } else { 0.0 }), dp(1, dpi))
                        .hover(kgpui::rgba(p.hover)).on_click(ACT_ACTIVITY_FILTER_BOOKMARKED), "SubBmk") { ab, abp =>
                        let _ = ab.container(abp, kgpui::div(70291).w(dp(38, dpi)).h(dp(38, dpi)).flex_none().rounded_full().items_center().justify_center()
                            .outline(kgpui::rgba(theme::hex(0xd97706), if bmk_active { 0.90 } else { 0.0 }), dp(1.8, dpi)), "SubBmkAv") { av, avp =>
                            let _ = av.child(avp, kgpui::div(70293).w(dp(32, dpi)).h(dp(32, dpi)).rounded_full()
                                .bg(kgpui::rgba(theme::hex(0xd97706), if p.dark { 0.24 } else { 0.14 }))
                                .text_center().foreground(theme::hex(0xd97706), dp(14, dpi)).font_weight(700), "★");
                        };
                        let lb = str(theme::tr(zh, "Saved", "收藏"), " · ", bmk_count);
                        let _ = ab.child(abp, kgpui::div(70292).w_full().h(dp(16, dpi)).text_center().truncate().foreground(if bmk_active { p.strong } else { p.muted }, dp(11.5, dpi)).font_weight(if bmk_active { 600 } else { 500 }), lb[..]);
                    };

                    let _ = strip.child(stp, kgpui::div(7025).flex_1().h(dp(1, dpi)), "");
                };
            };

            // 2b. Collapsible Subscription Sources Manager
            if st.activity_preferences_open {
                let _ = page.container(pp, kgpui::div(7030).column(dp(12, dpi)).w(dp(feed_w, dpi)).flex_none()
                    .p(dp(20, dpi)).rounded(dp(16, dpi)).bg(kgpui::rgba(card_bg)).outline(soft_rim, dp(1, dpi)), "ActivityPrefs") { pref, prp =>
                    let _ = pref.container(prp, kgpui::div(7031).row(dp(8, dpi)).items_center().h(dp(28, dpi)).w_full(), "ActivityPrefToggles") { row, rp =>
                        let _ = row.child(rp, btn_quiet(7033, ACT_ACTIVITY_TOGGLE_GITHUB, st.activity_show_github, 102, p, dpi), "GitHub");
                        let _ = row.child(rp, btn_quiet(7042, ACT_ACTIVITY_TOGGLE_HN, st.activity_show_hn, 96, p, dpi), "Hacker News");
                        let _ = row.child(rp, btn_quiet(7043, ACT_ACTIVITY_TOGGLE_RSS, st.activity_show_rss, 92, p, dpi), theme::tr(zh, "Tech/AI RSS", "AI/科技源"));
                        let _ = row.child(rp, btn_quiet(7032, ACT_ACTIVITY_TOGGLE_X, st.activity_show_x, 76, p, dpi), theme::tr(zh, "X source", "X 源"));
                        var min_sc_s: u8[>..] = [];
                        activity::format_horizon_score(st.radar_min_score, min_sc_s);
                        let min_lbl = str(theme::tr(zh, "Score ≥ ", "信号分 ≥ "), min_sc_s[..]);
                        let _ = row.child(rp, btn_quiet(7044, ACT_ACTIVITY_CYCLE_MIN_SCORE, st.radar_min_score > 0, 104, p, dpi), min_lbl[..]);
                        let interval = str(theme::tr(zh, "Every ", "每 "), st.activity_refresh_minutes, theme::tr(zh, "m", " 分"));
                        let _ = row.child(rp, btn_quiet(7035, ACT_ACTIVITY_CYCLE_REFRESH, false, 78, p, dpi), interval[..]);
                    };
                    let _ = pref.child(prp, field_label(7045, p, dpi), theme::tr(zh, "Focus topics (comma or newline separated)", "关注主题关键词（逗号或换行分隔，留空看全部）"));
                    let tf = input_el(7046, FLD_RADAR_TOPICS, active_field, st.in_radar_topics.len > 0, p, dpi);
                    let _ = pref.child(prp, tf, if st.in_radar_topics.len > 0 { st.in_radar_topics[..] } else { theme::tr(zh, "e.g. AI, Rust, LLM, security", "例如：AI, Rust, LLM, 开源") });
                    let _ = pref.child(prp, field_label(7038, p, dpi), theme::tr(zh, "Custom X / RSS feed URL (HTTPS)", "自定义 X / RSS 订阅地址（HTTPS）"));
                    let xf = input_el(7039, FLD_ACTIVITY_X, active_field, st.in_activity_x_feed_url.len > 0, p, dpi);
                    let _ = pref.child(prp, xf, if st.in_activity_x_feed_url.len > 0 { st.in_activity_x_feed_url[..] } else { theme::tr(zh, "https://example.com/feed.xml", "填写公开 HTTPS RSS/Atom 地址同步至订阅服务") });
                    let _ = pref.container(prp, kgpui::div(7040).row(0).items_center().justify_end().h(dp(32, dpi)).w_full(), "ActivityPrefActions") { ar, arp =>
                        let _ = ar.child(arp, btn_sm(7041, ACT_ACTIVITY_SAVE, true, 92, p, dpi), theme::tr(zh, "Save & Sync", "保存并同步"));
                    };
                };
            }

            // 2c. Non-blocking warning strip
            if st.activity_error.len > 0 && st.activity_items.len > 0 {
                let _ = page.container(pp, kgpui::div(7050).row(dp(8, dpi)).items_center().w(dp(feed_w, dpi)).min_h(dp(38, dpi)).flex_none()
                    .px(dp(14, dpi)).rounded(dp(12, dpi)).bg(kgpui::rgba(p.danger, 0.08)).outline(kgpui::rgba(p.danger, 0.22), dp(1, dpi)), "ActivityWarning") { warning, wp =>
                    icon_box(warning, wp, 933, IC_TINT_DANGER, 233, 14.0, dpi);
                    let _ = warning.child(wp, activity_align(kgpui::div(7051).flex_1().min_w(0).h(dp(20, dpi)).truncate().foreground(p.danger, dp(12, dpi)), rtl), st.activity_error[..]);
                    let _ = warning.child(wp, btn_sm(7052, ACT_ACTIVITY_REFRESH, false, 64, p, dpi), theme::tr(zh, "Retry", "重试"));
                };
            }

            // 2d. Skeleton Loading / Empty / Filtered Empty / Calm Editorial Subscription Cards
            if st.activity_loading && st.activity_items.len == 0 {
                for skeleton in 3 {
                    let _ = page.container(pp, kgpui::div(7060 + skeleton).column(dp(12, dpi)).w(dp(feed_w, dpi)).h(dp(132, dpi)).flex_none()
                        .p(dp(20, dpi)).rounded(dp(14, dpi)).bg(kgpui::rgba(card_bg)).outline(soft_rim, dp(1, dpi)), "ActivitySkeletonCard") { card, cp =>
                        let _ = card.container(cp, kgpui::div(7064 + skeleton).row(dp(10, dpi)).items_center().w_full().h(dp(24, dpi)), "SkHead") { sh, shp =>
                            let _ = sh.child(shp, kgpui::div(7068 + skeleton).w(dp(24, dpi)).h(dp(24, dpi)).flex_none().rounded_full().bg(kgpui::rgba(p.chip)), "");
                            let _ = sh.child(shp, kgpui::div(7072 + skeleton).w(dp(120, dpi)).h(dp(12, dpi)).rounded(dp(6, dpi)).bg(kgpui::rgba(p.chip)), "");
                        };
                        let _ = card.child(cp, kgpui::div(7076 + skeleton).w(dp(feed_w * 0.68, dpi)).h(dp(16, dpi)).rounded(dp(6, dpi)).bg(kgpui::rgba(p.chip)), "");
                        let _ = card.child(cp, kgpui::div(7080 + skeleton).w(dp(feed_w * 0.44, dpi)).h(dp(12, dpi)).rounded(dp(6, dpi)).bg(kgpui::rgba(p.chip)), "");
                    };
                }
            } else if st.activity_items.len == 0 {
                let _ = page.container(pp, kgpui::div(7090).column(dp(12, dpi)).w(dp(feed_w, dpi)).flex_none().py(dp(56, dpi)).items_center()
                    .rounded(dp(14, dpi)).bg(kgpui::rgba(card_bg)).outline(soft_rim, dp(1, dpi)), "ActivityEmpty") { empty, ep =>
                    brand_logo_box(empty, ep, 0, 14, 42.0, dpi);
                    let title = if st.activity_error.len > 0 { theme::tr(zh, "Could not load feed", "订阅动态加载失败") } else { theme::tr(zh, "No activity yet", "暂时没有推送") };
                    let _ = empty.child(ep, kgpui::div(7091).h(dp(24, dpi)).w_full().text_center().foreground(p.strong, dp(15.5, dpi)).font_weight(600), title);
                    if st.activity_error.len > 0 { let _ = empty.child(ep, kgpui::div(7092).h(dp(20, dpi)).w_full().text_center().foreground(p.muted, dp(12, dpi)), st.activity_error[..]); }
                    let _ = empty.child(ep, btn_sm(7093, ACT_ACTIVITY_REFRESH, true, 88, p, dpi), theme::tr(zh, "Try again", "重试"));
                };
            } else if visible_count == 0 {
                let _ = page.container(pp, kgpui::div(7095).column(dp(10, dpi)).w(dp(feed_w, dpi)).flex_none().py(dp(52, dpi)).items_center()
                    .rounded(dp(14, dpi)).bg(kgpui::rgba(card_bg)).outline(soft_rim, dp(1, dpi)), "ActivityFilteredEmpty") { empty, ep =>
                    let empty_brand: i64 = if st.activity_filter == activity::FILTER_GITHUB { 1 }
                        else if st.activity_filter == activity::FILTER_HN { 2 }
                        else if st.activity_filter == activity::FILTER_X { 3 }
                        else { 0 };
                    brand_logo_box(empty, ep, empty_brand, 15, 40.0, dpi);
                    let _ = empty.child(ep, kgpui::div(7096).h(dp(24, dpi)).w_full().text_center().foreground(p.strong, dp(15.5, dpi)).font_weight(600), theme::tr(zh, "No matching articles", "该订阅号暂无推送"));
                    let fsub = if st.activity_filter == activity::FILTER_X && st.activity_x_feed_url.len == 0 {
                        theme::tr(zh, "Connect an X feed URL in Sources to see X updates.", "在右上角「订阅管理」中添加 X 订阅地址即可查看。")
                    } else {
                        theme::tr(zh, "Try selecting another subscribed source.", "请切换其他订阅号查看。")
                    };
                    let _ = empty.child(ep, kgpui::div(7097).h(dp(20, dpi)).w_full().text_center().foreground(p.muted, dp(12, dpi)), fsub);
                    let _ = empty.child(ep, btn_quiet(7098, ACT_ACTIVITY_FILTER_ALL, false, 88, p, dpi), theme::tr(zh, "Show all", "查看全部"));
                };
            } else {
                var shown:     i64     = 0;
                var time_buf:  u8[>..] = [];
                var extra_sum: u8[>..] = [];
                var repo_lbl:  u8[>..] = [];
                var tr_key:    u8[>..] = [];
                var delta_buf: u8[>..] = [];
                var hero_rk:   u8[>..] = [];
                var score_buf: u8[>..] = [];
                for i in st.activity_items.len {
                    if shown >= ACTIVITY_MAX_RENDER_ITEMS || i >= 100 { break; }
                    let item = st.activity_items[i];
                    if !activity::item_matches_view(st.activity_filter, st.activity_unread_only, item) { continue; }
                    let src_k = activity::source_kind(item.source[..]);
                    let brand_k: i64 = if src_k == activity::SRC_GITHUB { 1 }
                        else if src_k == activity::SRC_HN { 2 }
                        else if src_k == activity::SRC_X { 3 }
                        else { 0 };
                    let acc_name = if item.source_name.len > 0 { item.source_name[..] } else { activity::source_account_name(src_k, zh, st.lang) };
                    let prof_lbl = activity::profile_label(item.profile[..], zh, st.lang);
                    if item.score > 0 { activity::format_horizon_score(item.score, score_buf); } else { score_buf.clear(); }
                    activity::format_published(item.published[..], now_ms, zh, st.lang, time_buf);
                    let has_extra = activity::distinct_summary(item.title[..], item.summary[..], extra_sum);
                    activity::extract_source_label(item.url[..], src_k, repo_lbl);
                    let has_delta = activity::format_delta_badge(item, zh, st.lang, delta_buf);
                    activity::item_translate_key(item, i, tr_key);
                    let tr_idx = chat_state::find_translation(st, tr_key[..]);
                    let tr_shown = tr_idx >= 0 && !st.translations[tr_idx].hidden &&
                        (st.translations[tr_idx].status == translator::STATUS_LOADING ||
                         st.translations[tr_idx].status == translator::STATUS_READY ||
                         st.translations[tr_idx].status == translator::STATUS_FAILED);
                    let is_hero = shown == 0;
                    let base = 7100 + i * 40;
                    let brand_serial = activity_card_brand_serial(shown);
                    let tr_icon_serial = activity_card_icon_serial(shown, 0);
                    let open_icon_serial = activity_card_icon_serial(shown, 1);
                    let lang_col = theme::hex(activity::language_color_hex(item.lang[..]));
                    let delta_col = if src_k == activity::SRC_HN { theme::hex(0xea580c) } else { p.green_ink };

                    let card_el = kgpui::div(base).column(dp(12, dpi)).w(dp(feed_w, dpi)).flex_none()
                        .p(dp(20, dpi)).rounded(dp(16, dpi)).bg(kgpui::rgba(card_bg)).outline(soft_rim, dp(1, dpi));
                    let _ = page.container(pp, card_el, "ActivityArticleCard") { card, cp =>
                        // Publisher Header: Brand Logo + Platform Name + Profile Tag + Signal Score
                        let _ = card.container(cp, kgpui::div(base + 1).row(dp(8, dpi)).items_center().w_full().h(dp(24, dpi)).flex_none(), "ArticlePublisher") { pub_r, prp =>
                            brand_logo_box(pub_r, prp, brand_k, brand_serial, 22.0, dpi);
                            if !item.is_read {
                                let _ = pub_r.child(prp, kgpui::div(base + 2).w(dp(6, dpi)).h(dp(6, dpi)).flex_none().rounded_full().bg(kgpui::rgba(p.strong)), "");
                            }
                            let _ = pub_r.child(prp, activity_align(kgpui::div(base + 3).h(dp(20, dpi)).flex_none().foreground(if item.is_read { p.muted } else { p.strong }, dp(13, dpi)).font_weight(600), rtl), acc_name);
                            if prof_lbl.len > 0 {
                                let _ = pub_r.child(prp, kgpui::div(base + 13).h(dp(20, dpi)).px(dp(7, dpi)).flex_none().rounded(dp(6, dpi))
                                    .bg(kgpui::rgba(p.tray))
                                    .foreground(p.muted, dp(10.5, dpi)).font_weight(500), prof_lbl);
                            }
                            if item.rank > 0 {
                                let rk_str = str("#", item.rank);
                                let _ = pub_r.child(prp, activity_align(kgpui::div(base + 4).flex_1().min_w(0).h(dp(18, dpi)).truncate().foreground(p.faint, dp(11.5, dpi)).font_mono(), rtl), rk_str[..]);
                            } else if item.author.len > 0 {
                                let au_str = str("· ", item.author[..]);
                                let _ = pub_r.child(prp, activity_align(kgpui::div(base + 4).flex_1().min_w(0).h(dp(18, dpi)).truncate().foreground(p.muted, dp(11.5, dpi)), rtl), au_str[..]);
                            } else {
                                let _ = pub_r.child(prp, kgpui::div(base + 4).flex_1().h(dp(1, dpi)), "");
                            }
                            if score_buf.len > 0 {
                                let sc_col = if item.score >= 85 { p.green_ink } else if item.score >= 70 { theme::hex(0xd97706) } else { p.muted };
                                let _ = pub_r.child(prp, kgpui::div(base + 30).h(dp(20, dpi)).px(dp(7, dpi)).flex_none().rounded(dp(10, dpi))
                                    .bg(kgpui::rgba(sc_col, if p.dark { 0.18 } else { 0.10 }))
                                    .foreground(sc_col, dp(11, dpi)).font_weight(700), score_buf[..]);
                            }
                            if has_delta && !is_hero {
                                let _ = pub_r.child(prp, kgpui::div(base + 5).h(dp(22, dpi)).px(dp(9, dpi)).flex_none().rounded(dp(11, dpi))
                                    .bg(kgpui::rgba(delta_col, if p.dark { 0.16 } else { 0.10 })).foreground(delta_col, dp(11.5, dpi)).font_weight(600), delta_buf[..]);
                            } else if time_buf.len > 0 {
                                let _ = pub_r.child(prp, kgpui::div(base + 6).h(dp(18, dpi)).flex_none().text_right().foreground(p.faint, dp(11.5, dpi)), time_buf[..]);
                            }
                        };

                        // Article Body: Featured Monochrome Obsidian Showcase Card (#1) vs Editorial Card (#2..#N)
                        if is_hero {
                            let hero_bg = if p.dark { theme::hex(0x16171b) } else { theme::hex(0x121316) };
                            let hero_hv = if p.dark { theme::hex(0x1e2026) } else { theme::hex(0x1a1c21) };
                            let hero_rim = kgpui::rgba(theme::hex(0xffffff), 0.10);
                            let hero_el = kgpui::div(base + 7).column(dp(10, dpi)).w_full().flex_none().p(dp(22, dpi)).rounded(dp(13, dpi))
                                .bg(kgpui::rgba(hero_bg)).outline(hero_rim, dp(1, dpi)).hover(kgpui::rgba(hero_hv)).on_click(ACT_ACTIVITY_OPEN_ITEM_BASE + i);
                            let _ = card.container(cp, hero_el, "ArticleHeroCover") { hero, hrp =>
                                activity::format_hero_rank(item, zh, st.lang, hero_rk);
                                let _ = hero.container(hrp, kgpui::div(base + 8).row(dp(8, dpi)).items_center().w_full().h(dp(22, dpi)), "HeroKicker") { hk, hkp =>
                                    let _ = hk.child(hkp, kgpui::div(base + 9).h(dp(22, dpi)).px(dp(9, dpi)).flex_none().rounded(dp(6, dpi))
                                        .bg(kgpui::rgba(theme::hex(0xffffff), 0.13)).foreground(theme::hex(0xf4f4f5), dp(11, dpi)).font_weight(600), hero_rk[..]);
                                    if item.lang.len > 0 {
                                        let _ = hk.container(hkp, kgpui::div(base + 24).row(dp(5, dpi)).items_center().h(dp(20, dpi)).flex_none(), "HeroLang") { hl, hlp =>
                                            let _ = hl.child(hlp, kgpui::div(base + 25).w(dp(8, dpi)).h(dp(8, dpi)).flex_none().rounded_full().bg(kgpui::rgba(lang_col)), "");
                                            let _ = hl.child(hlp, kgpui::div(base + 26).h(dp(18, dpi)).flex_none().foreground(theme::hex(0xd4d4d8), dp(11.5, dpi)).font_weight(500), item.lang[..]);
                                        };
                                    }
                                    if item.metric_primary.len > 0 && src_k == activity::SRC_GITHUB {
                                        let st_s = str("★ ", item.metric_primary[..]);
                                        let _ = hk.child(hkp, kgpui::div(base + 27).h(dp(18, dpi)).flex_none().foreground(theme::hex(0xe3b341), dp(11.5, dpi)).font_weight(600), st_s[..]);
                                    }
                                    let _ = hk.child(hkp, kgpui::div(base + 10).flex_1().h(dp(1, dpi)), "");
                                    if has_delta {
                                        let hd_col = if src_k == activity::SRC_HN { theme::hex(0xff8c42) } else { theme::hex(0x4ade80) };
                                        let _ = hk.child(hkp, kgpui::div(base + 28).h(dp(22, dpi)).px(dp(9, dpi)).flex_none().rounded(dp(11, dpi))
                                            .bg(kgpui::rgba(hd_col, 0.16)).foreground(hd_col, dp(11.5, dpi)).font_weight(600), delta_buf[..]);
                                    }
                                };
                                let _ = hero.child(hrp, activity_align(kgpui::div(base + 11).w_full().whitespace_normal().foreground(theme::hex(0xfafafa), dp(18.5, dpi)).font_weight(700), rtl), item.title[..]);
                                if has_extra {
                                    let _ = hero.child(hrp, activity_align(kgpui::div(base + 12).w_full().whitespace_normal().foreground(theme::hex(0xa1a1aa), dp(13.5, dpi)), rtl), extra_sum[..]);
                                }
                            };
                        } else {
                            let body_el = kgpui::div(base + 7).column(dp(7, dpi)).w_full().flex_none()
                                .py(dp(6, dpi)).px(dp(8, dpi)).rounded(dp(10, dpi)).hover(kgpui::rgba(p.hover)).on_click(ACT_ACTIVITY_OPEN_ITEM_BASE + i);
                            let _ = card.container(cp, body_el, "ArticleRowBody") { body, bp =>
                                let _ = body.child(bp, activity_align(kgpui::div(base + 11).w_full().whitespace_normal().foreground(if item.is_read { p.muted } else { p.strong }, dp(16, dpi)).font_weight(if item.is_read { 500 } else { 600 }), rtl), item.title[..]);
                                if has_extra {
                                    let _ = body.child(bp, activity_align(kgpui::div(base + 12).w_full().whitespace_normal().foreground(p.muted, dp(13.5, dpi)), rtl), extra_sum[..]);
                                }
                            };
                        }

                        // Optional Inline Translation Block (soft tinted surface, zero left blue bar)
                        if tr_shown {
                            let tr_rec = st.translations[tr_idx];
                            let _ = card.container(cp, kgpui::div(base + 14).column(dp(4, dpi)).w_full().flex_none()
                                .px(dp(14, dpi)).py(dp(10, dpi)).rounded(dp(10, dpi)).bg(kgpui::rgba(p.tray))
                                .outline(soft_rim, dp(1, dpi)), "ArticleTranslation") { trb, trp =>
                                let tr_body = if tr_rec.status == translator::STATUS_LOADING {
                                    theme::tr(zh, "Translating…", "正在翻译…")
                                } else if tr_rec.status == translator::STATUS_FAILED {
                                    theme::tr(zh, "Translation failed", "翻译失败，请点击重试")
                                } else {
                                    tr_rec.translated[..]
                                };
                                let tr_col = if tr_rec.status == translator::STATUS_FAILED { p.danger } else { p.ink };
                                let _ = trb.child(trp, activity_align(kgpui::div(base + 15).w_full().whitespace_normal().foreground(tr_col, dp(13, dpi)), rtl), tr_body);
                                if tr_rec.status == translator::STATUS_READY {
                                    let _ = trb.child(trp, activity_align(kgpui::div(base + 16).w_full().h(dp(15, dpi)).foreground(p.faint, dp(10.5, dpi)), rtl), theme::tr(zh, "Powered by free translation", "由免费翻译引擎提供支持"));
                                }
                            };
                        }

                        // Quiet Bottom Metadata + Actions Row (Linguist language dot & stars OR HN comments + Translate + Read Original)
                        let _ = card.child(cp, kgpui::div(base + 23).w_full().h(dp(1, dpi)).flex_none().bg(soft_rim), "");
                        let _ = card.container(cp, kgpui::div(base + 17).row(dp(10, dpi)).items_center().w_full().h(dp(26, dpi)).flex_none()
                            .pt(dp(2, dpi)), "ArticleFooter") { ft, ftp =>
                            if !is_hero && src_k == activity::SRC_GITHUB && (item.lang.len > 0 || item.metric_primary.len > 0) {
                                if item.lang.len > 0 {
                                    let _ = ft.container(ftp, kgpui::div(base + 24).row(dp(5, dpi)).items_center().h(dp(18, dpi)).flex_none(), "FootLang") { fl, flp =>
                                        let _ = fl.child(flp, kgpui::div(base + 25).w(dp(8, dpi)).h(dp(8, dpi)).flex_none().rounded_full().bg(kgpui::rgba(lang_col)), "");
                                        let _ = fl.child(flp, kgpui::div(base + 26).h(dp(18, dpi)).flex_none().foreground(p.muted, dp(12, dpi)).font_weight(500), item.lang[..]);
                                    };
                                }
                                if item.metric_primary.len > 0 {
                                    let st_lbl = str("★ ", item.metric_primary[..]);
                                    let _ = ft.child(ftp, kgpui::div(base + 29).h(dp(18, dpi)).flex_none().foreground(p.muted, dp(12, dpi)).font_weight(500), st_lbl[..]);
                                }
                                let _ = ft.child(ftp, kgpui::div(base + 18).flex_1().h(dp(1, dpi)), "");
                            } else if src_k == activity::SRC_HN && item.metric_delta.len > 0 {
                                let hn_meta = str(item.metric_delta[..], " ", theme::tr(zh, "comments", "条评论"), " · ", repo_lbl[..]);
                                let _ = ft.child(ftp, activity_align(kgpui::div(base + 18).flex_1().min_w(0).h(dp(18, dpi)).truncate().foreground(p.faint, dp(11.5, dpi)), rtl), hn_meta[..]);
                            } else {
                                let _ = ft.child(ftp, activity_align(kgpui::div(base + 18).flex_1().min_w(0).h(dp(18, dpi)).truncate().foreground(p.faint, dp(11.5, dpi)), rtl), repo_lbl[..]);
                            }
                            let bmk_lbl = if item.is_bookmarked { theme::tr(zh, "★ Saved", "★ 已收藏") } else { theme::tr(zh, "☆ Save", "☆ 收藏") };
                            let bmk_btn = paint_ghost(kgpui::div(base + 31).row(dp(3, dpi)).items_center().justify_center().h(dp(26, dpi)).px(dp(8, dpi)).rounded(dp(7, dpi)).flex_none(), p.hover, p.chip)
                                .foreground(if item.is_bookmarked { theme::hex(0xd97706) } else { p.muted }, dp(12, dpi)).font_weight(500).on_click(ACT_ACTIVITY_BOOKMARK_BASE + i);
                            let _ = ft.child(ftp, bmk_btn, bmk_lbl);
                            let tr_btn_lbl = if tr_shown { theme::tr(zh, "Hide translation", "收起译文") } else { theme::tr(zh, "Translate", "翻译") };
                            let tr_btn = paint_ghost(kgpui::div(base + 19).row(dp(4, dpi)).items_center().justify_center().h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(7, dpi)).flex_none(), p.hover, p.chip)
                                .foreground(if tr_shown { p.strong } else { p.muted }, dp(12, dpi)).font_weight(500).on_click(ACT_ACTIVITY_TRANSLATE_BASE + i);
                            let _ = ft.container(ftp, tr_btn, "ArticleTrBtn") { tb, tbp =>
                                icon_box(tb, tbp, 919, if tr_shown { IC_TINT_INK } else { IC_TINT_MUTED }, tr_icon_serial, 13.0, dpi);
                                let _ = tb.child(tbp, kgpui::div(base + 20).h(dp(16, dpi)).flex_none(), tr_btn_lbl);
                            };
                            let open_lbl = if src_k == activity::SRC_GITHUB { theme::tr(zh, "View repo", "查看项目") } else { theme::tr(zh, "Read original", "阅读原文") };
                            let open_btn = kgpui::div(base + 21).row(dp(3, dpi)).items_center().justify_center().h(dp(26, dpi)).px(dp(10, dpi)).rounded(dp(7, dpi)).flex_none()
                                .bg(kgpui::rgba(p.tray)).hover(kgpui::rgba(p.hover)).outline(soft_rim, dp(1, dpi))
                                .foreground(p.strong, dp(12, dpi)).font_weight(600).on_click(ACT_ACTIVITY_OPEN_ITEM_BASE + i);
                            let _ = ft.container(ftp, open_btn, "ArticleOpenBtn") { ob, obp =>
                                let _ = ob.child(obp, kgpui::div(base + 22).h(dp(16, dpi)).flex_none(), open_lbl);
                                icon_box(ob, obp, chevron_ic, IC_TINT_INK, open_icon_serial, 11.5, dpi);
                            };
                        };
                    };
                    shown += 1;
                }
                if shown > 0 {
                    let end_lbl = str(theme::tr(zh, "Showing all ", "已显示全部 "), shown, theme::tr(zh, " articles", " 篇动态"));
                    let _ = page.child(pp, kgpui::div(7099).w(dp(feed_w, dpi)).h(dp(36, dpi)).flex_none().text_center()
                        .foreground(p.faint, dp(11.5, dpi)), end_lbl[..]);
                }
            }
        };

        // 3. Floating Back-to-Top FAB (appears once scrolled down past 140dp)
        if st.activity_scroll_y > 140.0 {
            let fab_base = kgpui::div(7094).absolute().bottom(dp(24, dpi))
                .w(dp(42, dpi)).h(dp(42, dpi)).rounded_full().items_center().justify_center()
                .bg(kgpui::rgba(p.primary)).hover(kgpui::rgba(p.primary_hover))
                .outline(kgpui::rgba(if p.dark { theme::hex(0xffffff) } else { theme::hex(0x000000) }, 0.12), dp(1, dpi))
                .on_click(ACT_ACTIVITY_SCROLL_TOP);
            let fab_el = elevate_popover(if rtl { fab_base.left(dp(24, dpi)) } else { fab_base.right(dp(24, dpi)) }, p.dark, dpi);
            let _ = root.container(rp_root, fab_el, theme::tr(zh, "Back to top", "回到顶部")) { fb_c, fbp =>
                icon_box(fb_c, fbp, 940, IC_TINT_WHITE, 223, 18.0, dpi);
            };
        }
    };
}

// Read neighboring messages by reference. Each message owns several KiB
// of inline payload buffers that grouping does not need to copy.
fn joins_previous(previous: const chat_state::ChatMessage&, current: const chat_state::ChatMessage&) -> bool {
    if previous.is_recalled || current.is_recalled || previous.msg_type[..] == message::MSG_SYS ||
       current.msg_type[..] == message::MSG_SYS || current.sender_id.len == 0 ||
       previous.sender_id[..] != current.sender_id[..] { return false; }
    return grouped_time(previous.msg_time, current.msg_time);
}

fn grouped_time(earlier: i64, later: i64) -> bool
    ensures ordered: !result || (earlier >= 0 && later >= earlier)
    ensures close: !result || later - earlier < 180000
{
    if earlier < 0 || later < earlier || later - earlier >= 180000 { return false; }
    return (earlier / 1000 + 28800) / 86400 == (later / 1000 + 28800) / 86400;
}

fn render_kchat(ui: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&,
                viewport:  kgpui::Rect, st: const chat_state::KChatState&, active_field: i32,
                dpi:       f32 = 1.0, faces: const kgpui::TrueTypeFace[:] = [],
                font_size: f32 = 14.0, font_scale: i64 = 1,
                mono_faces: const kgpui::TrueTypeFace[:] = []) -> bool {
    motion::begin_render();
    let eff_lang = if st.lang == message::LANG_FA { message::LANG_FA }
        else if st.zh { message::LANG_ZH } else { message::LANG_EN };
    message::set_active_lang(eff_lang);
    let p = theme::palette(st.dark, st.accent);
    let zh = st.zh;
    let rtl = st.rtl;
    let now = ws_client::now_ms();
    let fsc = theme::font_scale(st.font_size_level);
    let width = viewport.w / dpi;
    let vp_h = viewport.h / dpi;
    let sidebar = clamp_sidebar_width(st.sidebar_width, width);
    let reply_bar_h: f32 = if !st.multi_select && (st.has_reply || st.has_editing) { 34.0 } else { 0.0 };
    let want_drawer = st.session.active && st.nav == chat_state::NAV_CHATS && st.inspector_open && !st.finding && st.has_active_conv;
    let da = if st.session.active && st.nav == chat_state::NAV_CHATS {
        motion::follow_transition(motion::engine.drawer, want_drawer, motion::OMEGA_SMOOTH, motion::OMEGA_FAST)
    } else { 0.0 };
    let overlay_drawer = width < 920.0;
    let drawer_w: f32 = if want_drawer || da > 0.01 { 251.0 * da } else { 0.0 };
    let available = width - sidebar - RAIL_W - (if overlay_drawer { 0.0 } else { drawer_w });
    let file_count = chat_state::draft_attachment_count(st);
    let file_cols: i64 = if available >= 750.0 { 4 } else if available >= 570.0 { 3 } else if available >= 390.0 { 2 } else { 1 };
    let strip_h = draft_strip_height(file_count, file_cols, vp_h < 580.0);
    let comp_base_h = if st.composer_height <= 0 {
        auto_composer_height(st.in_composer[..], available, vp_h)
    } else {
        clamp_composer_height(st.composer_height, vp_h)
    };
    let comp_h = comp_base_h + strip_h;
    let composer_total_h = comp_h + reply_bar_h;
    let limit = if available > 550 { 420.0 } else if available < 230 { 100.0 } else { available - 130 };
    let blue = p.primary;

    return ui.render_elements(tree, state, viewport) { draft =>
        if st.intro_active {
            intro_view(draft, st, dpi, width, vp_h);
        } else if !st.session.active {
            let auth_bg_col = theme::hex(0x121317);
            let auth_hover = theme::hex(0x252730);
            let auth_press = theme::hex(0x2f323d);
            let _ = draft.container(-1,
                kgpui::div(1).column(0).w_full().h_full().bg(kgpui::rgba(auth_bg_col)).relative(),
                "KChat Auth") { body, root =>

                let _ = body.container(root,
                    kgpui::div(3).column(0).items_center().justify_center().flex_1().w_full().padding(dp(24, dpi), dp(24, dpi)),
                    "AuthCenter") { ctr, cp =>
                    let _ = ctr.container(cp,
                        kgpui::div(4).column(0).items_center().w(dp(360, dpi)),
                        "AuthMinimal") { col, card =>

                        let _ = col.child(card,
                            kgpui::div(7).w(dp(84, dpi)).h(dp(84, dpi)).flex_none(),
                            "");

                        let _ = col.child(card, kgpui::div(8).h(dp(14, dpi)).w_full().flex_none(), "");

                        let _ = col.child(card,
                            kgpui::div(1000).h(dp(34, dpi)).w_full().flex_none()
                                .foreground(theme::hex(0xffffff), dp(26, dpi))
                                .font_weight(700),
                            "KChat");

                        let _ = col.child(card, kgpui::div(1002).h(dp(4, dpi)).w_full().flex_none(), "");

                        let _ = col.child(card,
                            kgpui::div(10).h(dp(24, dpi)).w_full().flex_none()
                                .foreground(theme::hex(0xb8bdd0), dp(14, dpi))
                                .font_weight(400),
                            if st.device_form && st.device_setup { theme::tr(zh, "Set a password for this device", "设置本机钱包密码") }
                            else if st.device_form { theme::tr(zh, "Unlock your device wallet", "解锁本机钱包") }
                            else { theme::tr(zh, "Connecting Humans & Intelligence", "连接人与智能") });

                        if st.device_form && !st.wallet_pending {
                            let count: i64 = if st.device_setup { 2 } else { 1 };
                            for ix in count {
                                let field = if ix == 0 { FLD_PASSWORD } else { FLD_CONFIRM };
                                var masked: u8[>..] = [];
                                mask_password(if ix == 0 { st.in_password[..] } else { st.in_confirm[..] }, masked);
                                let placeholder = if ix == 1 { theme::tr(zh, "Confirm password", "确认密码") }
                                    else if st.device_setup { theme::tr(zh, "Local password · 8+ characters", "本机钱包密码 · 至少 8 位") }
                                    else { theme::tr(zh, "Wallet password", "钱包密码") };
                                let _ = col.child(card, kgpui::div(81230 + ix).h(dp(12, dpi)).w_full().flex_none(), "");
                                let _ = col.child(card, kgpui::div(81240 + ix).h(dp(42, dpi)).w(dp(248, dpi)).px(dp(14, dpi))
                                    .rounded(dp(13, dpi)).text_left().truncate().flex_none().bg(kgpui::rgba(theme::hex(0x20212b)))
                                    .outline(kgpui::rgba(if active_field == field { theme::hex(0x89acff) } else { theme::hex(0x454652) }), dp(1, dpi))
                                    .foreground(if masked.len > 0 { theme::hex(0xffffff) } else { theme::hex(0xb8bdd0) }, dp(13, dpi))
                                    .on_click(ACT_FIELD_BASE + field), if masked.len > 0 { masked[..] } else { placeholder });
                            }
                        }
                        let _ = col.child(card, kgpui::div(9).h(dp(28, dpi)).w_full().flex_none(), "");

                        let _ = col.child(card,
                            kgpui::div(39).h(dp(46, dpi)).w(dp(248, dpi)).flex_none().rounded_full()
                                .foreground(theme::hex(0xffffff), dp(14.5, dpi)).font_weight(600)
                                .focus_ring(blue).on_click(ACT_AUTH_SUBMIT),
                            if st.wallet_pending && st.wallet_connect_url.len == 0 { theme::tr(zh, "Signing in…", "登录中…") }
                            else if st.wallet_pending { theme::tr(zh, "Reopen wallet  ›", "重新打开钱包  ›") }
                            else if st.device_form && st.device_setup { theme::tr(zh, "Create KChat Wallet  ›", "创建 KChat 钱包  ›") }
                            else if st.device_form { theme::tr(zh, "Unlock and sign in  ›", "解锁并登录  ›") }
                            else { theme::tr(zh, "Sign in with KChat Wallet  ›", "使用 KChat 钱包登录  ›") });
                        if !st.wallet_pending {
                            let _ = col.child(card, kgpui::div(81250).w(dp(236, dpi)).h(dp(42, dpi)).flex_none()
                                .foreground(theme::hex(0xb8bdd0), dp(13, dpi)).on_click(if st.device_form { ACT_WALLET_CANCEL } else { ACT_WEB_WALLET }),
                                if st.device_form { theme::tr(zh, "Back", "返回") } else { theme::tr(zh, "Use Web KChat Wallet", "使用网页版 KChat 钱包") });
                        }
                        if st.device_address.len == 42 && st.wallet_connect_url.len > 0 {
                            let _ = col.child(card, kgpui::div(81251).h(dp(24, dpi)).w_full().foreground(theme::hex(0xc9dfff), dp(12, dpi)), st.device_address[..]);
                        }

                        if st.wallet_pending {
                            let _ = col.child(card, kgpui::div(27).h(dp(16, dpi)).w_full().flex_none(), "");
                            let _ = col.container(card,
                                kgpui::div(28).column(dp(10, dpi)).items_center().w_full(),
                                "WalletPending") { wp, wpp =>
                                let _ = wp.child(wpp,
                                    kgpui::div(281).h(dp(20, dpi)).w_full().foreground(theme::hex(0x9a9aa6), dp(12, dpi)),
                                    if st.server_status.len > 0 { st.server_status[..] } else { theme::tr(zh, "Waiting for wallet signature…", "请在浏览器中完成钱包签名…") });
                                let _ = wp.container(wpp, kgpui::div(284).row(dp(10, dpi)).items_center().justify_center().h(dp(30, dpi)).w_full(), "WalletActions") { wa, wap =>
                                    if st.wallet_connect_url.len > 0 {
                                        let _ = wa.child(wap,
                                            paint_tone(kgpui::div(285).w(dp(88, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi)), 285, theme::hex(0x1b1b20), auth_hover, auth_press)
                                                .outline(kgpui::rgba(theme::hex(0xffffff), 0.12), dp(1, dpi))
                                                .foreground(theme::hex(0xdcdce2), dp(12, dpi)).on_click(ACT_WALLET_COPY_URL),
                                            theme::tr(zh, "Copy link", "复制链接"));
                                    }
                                    let _ = wa.child(wap,
                                        paint_tone(kgpui::div(286).w(dp(64, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi)), 286, theme::hex(0x1b1b20), auth_hover, auth_press)
                                            .outline(kgpui::rgba(theme::hex(0xffffff), 0.12), dp(1, dpi))
                                            .foreground(theme::hex(0xdcdce2), dp(12, dpi)).on_click(ACT_WALLET_CANCEL),
                                        theme::tr(zh, "Cancel", "取消"));
                                };
                            };
                        }

                        if st.auth_error.len > 0 {
                            let _ = col.child(card, kgpui::div(35).h(dp(12, dpi)).w_full().flex_none(), "");
                            let _ = col.child(card,
                                kgpui::div(36).min_h(dp(24, dpi)).w_full().whitespace_normal()
                                    .foreground(theme::hex(0xff7a7a), dp(12, dpi)),
                                st.auth_error[..]);
                        }
                    };
                };

                let srv_a = motion::follow_transition(motion::engine.auth_srv, st.show_server_cfg, motion::OMEGA_SNAPPY, motion::OMEGA_FAST);
                if st.show_server_cfg {
                    let _ = body.child(root,
                        kgpui::div(4001).absolute().left(0).top(0).w_full().h_full()
                            .on_click(ACT_TOGGLE_SRV_CFG),
                        "");
                }
                if st.show_server_cfg || srv_a > 0.02 {
                    let srv_w: f32 = if width > 392.0 { 360.0 } else { width - 32.0 };
                    let _ = body.container(root,
                        elevate_popover(kgpui::div(401).absolute().top(dp(58.0 - 6.0 * (1.0 - srv_a), dpi)).right(dp(22, dpi))
                            .column(dp(10, dpi)).w(dp(srv_w, dpi)).padding(dp(16, dpi), dp(16, dpi)).rounded(dp(10, dpi))
                            .bg(kgpui::rgba(theme::hex(0x18181b), 0.98))
                            .outline(kgpui::rgba(theme::hex(0xffffff), 0.12), dp(1, dpi))
                            .opacity(srv_a).occlude().on_click(ACT_SRV_PANEL_KEEP), true, dpi),
                        "AuthServerPanel") { spn, spp =>
                        let _ = spn.container(spp, kgpui::div(4011).row(dp(8, dpi)).items_center().h(dp(26, dpi)).w_full(), "SrvHeader") { sh, shp =>
                            let _ = sh.child(shp, kgpui::div(4014).flex_1().h(dp(20, dpi)).text_left()
                                .foreground(theme::hex(0xfafafa), dp(13.5, dpi)).font_weight(600),
                                theme::tr(zh, "Service API Settings", "服务 API 设置"));
                            let _ = sh.child(shp, kgpui::div(4012).w(dp(26, dpi)).h(dp(26, dpi)).rounded(dp(8, dpi))
                                .hover(kgpui::rgba(theme::hex(0xffffff), 0.10))
                                .on_click(ACT_TOGGLE_SRV_CFG), "");
                        };
                        let _ = spn.child(spp, kgpui::div(4013).h(dp(1, dpi)).w_full().bg(kgpui::rgba(theme::hex(0xffffff), 0.08)), "");
                        let _ = spn.container(spp, kgpui::div(402).row(dp(6, dpi)).items_center().h(dp(22, dpi)).w_full(), "SrvPresets") { pr, prp =>
                            let _ = pr.child(prp, kgpui::div(403).flex_1().h(dp(18, dpi)).text_left().foreground(theme::hex(0xa1a1aa), dp(12, dpi)),
                                theme::tr(zh, "Service API URL", "服务 API 地址"));
                            let is_default = trim(st.in_server[..]) == chat_state::DEFAULT_SERVER_URL;
                            let is_local = find(st.in_server[..], "127.0.0.1") >= 0;
                            let _ = pr.child(prp, kgpui::div(404).h(dp(22, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi))
                                .hover(kgpui::rgba(theme::hex(0xffffff), 0.08))
                                .foreground(if is_default { theme::hex(0x9ca3af) } else { theme::accent_ink(st.accent, true) }, dp(11, dpi))
                                .on_click(ACT_SRV_PRESET_DEFAULT), theme::tr(zh, "Reset default", "恢复默认"));
                            if st.dev_mode {
                                let _ = pr.child(prp, kgpui::div(405).h(dp(22, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi))
                                    .bg(kgpui::rgba(if is_local { p.primary } else { theme::hex(0x222227) }, if is_local { 0.24 } else { 1.0 }))
                                    .hover(kgpui::rgba(theme::hex(0xffffff), 0.10))
                                    .foreground(if is_local { theme::hex(0xffffff) } else { theme::hex(0xb4b4be) }, dp(11, dpi))
                                    .on_click(ACT_SRV_PRESET_LOCAL), theme::tr(zh, "Local", "本机"));
                            }
                        };
                        let _ = spn.container(spp, kgpui::div(4060).relative().row(0).items_center().h(dp(34, dpi)).w_full(), "SrvUrlRow") { ur, urp =>
                            var d_srv: u8[>..] = [];
                            format_input_display(st.in_server[..], chat_state::DEFAULT_SERVER_URL, active_field == FLD_SERVER, d_srv, if active_field == FLD_SERVER { st.preedit[..] } else { "" });
                            let _ = ur.child(urp, kgpui::div(406).h(dp(34, dpi)).flex_1().pl(dp(10, dpi)).pr(dp(if st.in_server.len > 0 { 30 } else { 10 }, dpi)).rounded(dp(8, dpi)).text_left().truncate()
                                .bg(kgpui::rgba(theme::hex(0x111114)))
                                .outline(kgpui::rgba(if st.err_server.len > 0 { theme::hex(0xff7a7a) } else if active_field == FLD_SERVER { p.primary } else { theme::hex(0x32323a) }), dp(1, dpi))
                                .foreground(theme::hex(0xebebef), dp(12.5, dpi)).font_mono()
                                .on_click(ACT_FIELD_BASE + FLD_SERVER), d_srv[..]);
                            if st.in_server.len > 0 {
                                let _ = ur.child(urp, kgpui::div(4061).absolute().right(dp(7, dpi)).top(dp(8, dpi)).w(dp(18, dpi)).h(dp(18, dpi)).rounded_full()
                                    .bg(kgpui::rgba(theme::hex(0x282830))).hover(kgpui::rgba(theme::hex(0x383844)))
                                    .on_click(ACT_SRV_CLEAR), "");
                            }
                        };
                        if st.err_server.len > 0 {
                            let _ = spn.child(spp, kgpui::div(4062).h(dp(16, dpi)).w_full().text_left().truncate()
                                .foreground(theme::hex(0xff7a7a), dp(11.5, dpi)), st.err_server[..]);
                        }
                        let _ = spn.child(spp, kgpui::div(4069).h(dp(16, dpi)).w_full().text_left()
                            .foreground(theme::hex(0xa1a1aa), dp(12, dpi)), theme::tr(zh, "Workspace ID", "工作区号"));
                        let _ = spn.container(spp, kgpui::div(407).row(0).items_center().h(dp(34, dpi)).w_full(), "SrvOrgRow") { sor, sorp =>
                            var d_org: u8[>..] = [];
                            format_input_display(st.in_org[..], theme::tr(zh, "Workspace (100001)", "工作区号 (100001)"), active_field == FLD_ORG, d_org, if active_field == FLD_ORG { st.preedit[..] } else { "" });
                            let _ = sor.child(sorp, kgpui::div(408).h(dp(34, dpi)).flex_1().px(dp(10, dpi)).rounded(dp(8, dpi)).text_left().truncate()
                                .bg(kgpui::rgba(theme::hex(0x111114)))
                                .outline(kgpui::rgba(if st.err_org.len > 0 { theme::hex(0xff7a7a) } else if active_field == FLD_ORG { p.primary } else { theme::hex(0x32323a) }), dp(1, dpi))
                                .foreground(theme::hex(0xebebef), dp(12.5, dpi)).font_mono()
                                .on_click(ACT_FIELD_BASE + FLD_ORG), d_org[..]);
                        };
                        if st.err_org.len > 0 {
                            let _ = spn.child(spp, kgpui::div(4082).h(dp(16, dpi)).w_full().text_left().truncate()
                                .foreground(theme::hex(0xff7a7a), dp(11.5, dpi)), st.err_org[..]);
                        }
                        let _ = spn.container(spp, kgpui::div(410).row(dp(6, dpi)).items_center().h(dp(26, dpi)).w_full(), "SrvStatusRow") { sr2, srp2 =>
                            if st.server_status.len > 0 {
                                let _ = sr2.child(srp2, kgpui::div(4101).w(dp(6, dpi)).h(dp(6, dpi)).flex_none().rounded_full()
                                    .bg(kgpui::rgba(if st.gateway_online > 0 { theme::hex(0x4ade80) } else if st.gateway_online < 0 { theme::hex(0xff7a7a) } else { theme::hex(0xa1a1aa) })), "");
                                let _ = sr2.child(srp2, kgpui::div(4102).flex_1().h(dp(18, dpi)).text_left().truncate()
                                    .foreground(if st.gateway_online > 0 { theme::hex(0xd4d4dc) } else if st.gateway_online < 0 { theme::hex(0xff7a7a) } else { theme::hex(0xa1a1aa) }, dp(11.5, dpi)),
                                    st.server_status[..]);
                            } else {
                                let _ = sr2.child(srp2, kgpui::div(4102).flex_1().h(dp(18, dpi)).text_left().truncate()
                                    .foreground(theme::hex(0x8a8a94), dp(11.5, dpi)), theme::tr(zh, "Not checked yet", "点击右侧检测网关连通性"));
                            }
                            let _ = sr2.child(srp2, kgpui::div(409).h(dp(26, dpi)).px(dp(10, dpi)).flex_none().rounded(dp(7, dpi))
                                .bg(kgpui::rgba(theme::hex(0x222227))).hover(kgpui::rgba(theme::hex(0x2c2c33)))
                                .outline(kgpui::rgba(theme::hex(0x383842)), dp(1, dpi))
                                .foreground(theme::hex(0xebebef), dp(11.5, dpi))
                                .on_click(ACT_AUTH_CHECK_SRV), theme::tr(zh, "Test", "检测连接"));
                        };
                        let _ = spn.child(spp, kgpui::div(4110).h(dp(1, dpi)).w_full().bg(kgpui::rgba(theme::hex(0xffffff), 0.08)), "");
                        let _ = spn.container(spp, kgpui::div(411).row(dp(8, dpi)).items_center().justify_end().h(dp(32, dpi)).w_full(), "SrvFooter") { sf, sfp =>
                            let _ = sf.child(sfp, kgpui::div(412).min_w(dp(68, dpi)).h(dp(32, dpi)).px(dp(14, dpi)).rounded(dp(8, dpi))
                                .bg(kgpui::rgba(theme::hex(0x222227))).hover(kgpui::rgba(theme::hex(0x2c2c33)))
                                .outline(kgpui::rgba(theme::hex(0x34343c)), dp(1, dpi))
                                .foreground(theme::hex(0xd4d4dc), dp(12, dpi))
                                .on_click(ACT_TOGGLE_SRV_CFG), theme::tr(zh, "Cancel", "取消"));
                            let _ = sf.child(sfp, paint_tone(kgpui::div(413).min_w(dp(76, dpi)).h(dp(32, dpi)).px(dp(16, dpi)).rounded(dp(8, dpi)), 413, p.primary, p.primary_hover, p.primary_pressed)
                                .foreground(p.on_primary, dp(12, dpi)).font_weight(600)
                                .on_click(ACT_AUTH_SAVE_SRV), theme::tr(zh, "Save", "保存并应用"));
                        };
                    };
                }

                let lang_a = motion::follow_transition(motion::engine.auth_lang, st.show_lang_menu, motion::OMEGA_SNAPPY, motion::OMEGA_FAST);
                if st.show_lang_menu {
                    let _ = body.child(root,
                        kgpui::div(4002).absolute().left(0).top(0).w_full().h_full()
                            .on_click(ACT_TOGGLE_LANG_MENU),
                        "");
                }
                if st.show_lang_menu || lang_a > 0.02 {
                    let _ = body.container(root,
                        elevate_popover(kgpui::div(4020).absolute().top(dp(56.0 - 6.0 * (1.0 - lang_a), dpi)).right(dp(62, dpi))
                            .column(dp(2, dpi)).w(dp(156, dpi)).padding(dp(5, dpi), dp(5, dpi)).rounded(dp(12, dpi))
                            .bg(kgpui::rgba(theme::hex(0x18181b), 0.98))
                            .outline(kgpui::rgba(theme::hex(0xffffff), 0.12), dp(1, dpi))
                            .opacity(lang_a).occlude(), true, dpi),
                        "AuthLangMenu") { lm, lmp =>
                        let lang_ids:  i64[3]         = [161, 162, 163];
                        let lang_acts: i64[3]         = [ACT_LANG_ZH, ACT_LANG_EN, ACT_LANG_FA];
                        let lang_vals: i32[3]         = [message::LANG_ZH, message::LANG_EN, message::LANG_FA];
                        let lang_lbls: const u8[:][3] = ["简体中文", "English", "فارسی"];
                        for li in 3 {
                            let active = st.lang == lang_vals[li];
                            let row_el = kgpui::div(lang_ids[li]).row(dp(8, dpi)).items_center()
                                .w_full().h(dp(34, dpi)).px(dp(10, dpi)).rounded(dp(8, dpi))
                                .bg(kgpui::rgba(theme::hex(0xffffff), if active { 0.11 } else { 0.0 }))
                                .hover(kgpui::rgba(theme::hex(0xffffff), if active { 0.14 } else { 0.08 }))
                                .on_click(lang_acts[li]);
                            let _ = lm.container(lmp, row_el, "AuthLangOpt") { lo, lop =>
                                let _ = lo.child(lop, kgpui::div(lang_ids[li] * 10 + 1).flex_1().h(dp(20, dpi)).text_left()
                                    .foreground(if active { theme::hex(0xffffff) } else { theme::hex(0xd4d4dc) }, dp(12.5, dpi))
                                    .font_weight(if active { 600 } else { 400 }), lang_lbls[li]);
                                if active {
                                    let _ = lo.child(lop, kgpui::div(lang_ids[li] * 10 + 2).w(dp(16, dpi)).h(dp(20, dpi)).flex_none()
                                        .foreground(theme::accent_ink(st.accent, true), dp(12.5, dpi)).font_weight(700), "✓");
                                }
                            };
                        }
                    };
                }

                let _ = body.container(root,
                    kgpui::div(15).absolute().top(dp(18, dpi)).right(dp(22, dpi))
                        .row(dp(8, dpi)).items_center().h(dp(32, dpi)),
                    "AuthTopBar") { tb, tbp =>
                    let cur_lang_lbl = if st.lang == message::LANG_FA { "فارسی" }
                        else if st.lang == message::LANG_EN { "English" }
                        else { "简体中文" };
                    let _ = tb.container(tbp,
                        kgpui::div(16).relative()
                            .row(dp(6, dpi)).items_center().min_w(dp(106, dpi)).h(dp(32, dpi)).pl(dp(10, dpi)).pr(dp(10, dpi)).rounded_full()
                            .bg(kgpui::rgba(if st.show_lang_menu { theme::hex(0x232329) } else { theme::hex(0x16161a) }, 0.94))
                            .hover(kgpui::rgba(theme::hex(0x24242a), 0.96))
                            .outline(kgpui::rgba(if st.show_lang_menu { blue } else { theme::hex(0xffffff) }, if st.show_lang_menu { 0.72 } else { 0.14 }), dp(1, dpi))
                            .on_click(ACT_TOGGLE_LANG_MENU),
                        "AuthLangTrigger") { sw, swp =>
                        let _ = sw.child(swp, kgpui::div(160).w(dp(16, dpi)).h(dp(16, dpi)).flex_none(), "");
                        let _ = sw.child(swp, kgpui::div(164).flex_1().min_w(dp(52, dpi)).h(dp(20, dpi))
                            .foreground(theme::hex(0xf4f4f6), dp(12.5, dpi)).font_weight(500), cur_lang_lbl);
                        let _ = sw.child(swp, kgpui::div(165).w(dp(12, dpi)).h(dp(20, dpi)).flex_none()
                            .foreground(theme::hex(0xa1a1aa), dp(10, dpi)), if st.show_lang_menu { "▴" } else { "▾" });
                    };
                    let _ = tb.container(tbp,
                        kgpui::div(17).w(dp(32, dpi)).h(dp(32, dpi)).flex_none().rounded_full()
                            .row(0).items_center().justify_center()
                            .bg(kgpui::rgba(if st.show_server_cfg { theme::hex(0x232329) } else { theme::hex(0x16161a) }, 0.94))
                            .hover(kgpui::rgba(theme::hex(0x24242a), 0.96))
                            .outline(kgpui::rgba(if st.show_server_cfg { blue } else { theme::hex(0xffffff) }, if st.show_server_cfg { 0.72 } else { 0.14 }), dp(1, dpi))
                            .on_click(ACT_TOGGLE_SRV_CFG),
                        "AuthSettingsBtn") { sb, sbp =>
                        let _ = sb.child(sbp, kgpui::div(170).w(dp(20, dpi)).h(dp(20, dpi)).flex_none(), "");
                    };
                };
                if !st.update_banner_dismissed && (st.update_state == chat_state::UPD_AVAILABLE || st.update_state == chat_state::UPD_READY_RESTART) {
                    let _ = body.container(root,
                        kgpui::div(18).absolute().bottom(dp(20, dpi)).left(dp(20, dpi)).right(dp(20, dpi))
                            .row(0).items_center().justify_center(),
                        "AuthUpdateWrap") { uw, uwp =>
                        let _ = uw.container(uwp,
                            elevate_popover(kgpui::div(180).row(dp(10, dpi)).items_center().h(dp(36, dpi)).pl(dp(14, dpi)).pr(dp(8, dpi)).rounded_full()
                                .bg(kgpui::rgba(theme::hex(0x16171d), 0.94))
                                .outline(kgpui::rgba(blue, 0.45), dp(1, dpi)), true, dpi),
                            "AuthUpdatePill") { up, upp =>
                            let _ = up.child(upp, kgpui::div(181).w(dp(7, dpi)).h(dp(7, dpi)).flex_none().rounded_full().bg(kgpui::rgba(blue)), "");
                            let au_txt: u8[>..] = if st.update_state == chat_state::UPD_READY_RESTART {
                                str(theme::tr(zh, "KChat v", "KChat v"), st.update_release.latest_version[..], theme::tr(zh, " installed · Restart to apply", " 已替换安装 · 重启生效"))
                            } else {
                                str(theme::tr(zh, "New version v", "发现新版本 v"), st.update_release.latest_version[..], theme::tr(zh, " available", " 可更新"))
                            };
                            let _ = up.child(upp, kgpui::div(182).min_w(dp(156, dpi)).h(dp(20, dpi)).foreground(theme::hex(0xf4f4f7), dp(12, dpi)).font_weight(500), au_txt[..]);
                            let _ = up.child(upp, paint_tone(kgpui::div(183).w(dp(74, dpi)).h(dp(24, dpi)).flex_none().rounded_full(), 183, p.primary, p.primary_hover, p.primary_pressed)
                                .foreground(p.on_primary, dp(11.5, dpi)).font_weight(600)
                                .on_click(if st.update_state == chat_state::UPD_READY_RESTART { ACT_RESTART_UPDATED } else { ACT_INSTALL_UPDATE }),
                                if st.update_state == chat_state::UPD_READY_RESTART { theme::tr(zh, "Restart", "立即重启") } else { theme::tr(zh, "Update", "立即更新") });
                            let _ = up.child(upp, kgpui::div(184).w(dp(44, dpi)).h(dp(24, dpi)).flex_none().rounded_full()
                                .hover(kgpui::rgba(theme::hex(0xffffff), 0.08))
                                .foreground(theme::hex(0xa1a1aa), dp(11.5, dpi))
                                .on_click(ACT_DISMISS_UPDATE), theme::tr(zh, "Later", "稍后"));
                        };
                    };
                }
            };
        } else {
            let _ = draft.container(-1,
                kgpui::div(1).column(0).w_full().h_full().bg(kgpui::rgba(p.canvas)).relative(),
                "KChat Workspace") { shell, root =>

                let _ = shell.container(root,
                    kgpui::div(110).row(0).flex_1().w_full().h_full(),
                    "BodyRow") { body, bp =>

                    let _ = body.container(bp,
                        kgpui::div(100).relative().column(dp(9, dpi)).items_center().py(dp(11, dpi)).w(dp(RAIL_W, dpi)).h_full()
                            .bg(kgpui::rgba(p.rail)),
                        "NavRail") { nav, np =>
                        var me: u8[>..] = [];
                        avatar_label(st.session.nickname[..], me);
                        // Clearance for native macOS traffic lights above the KStack ActivityBar controls.
                        let _ = nav.child(np, kgpui::div(1001).h(dp(24, dpi)).flex_none(), "");

                        // KStack ActivityBar gliding active tile (#dfe5ee light / #343d4d dark, 34x34dp, r=9dp)
                        let rail_h = viewport.h / dpi;
                        let rail_y_target: f32 = if st.nav == chat_state::NAV_CHATS { 87.0 }
                            else if st.nav == chat_state::NAV_CONTACTS { 130.0 }
                            else if st.nav == chat_state::NAV_ACTIVITY { 173.0 }
                            else if st.nav == chat_state::NAV_KCODE { 216.0 }
                            else if st.nav == chat_state::NAV_TRADE { 259.0 }
                            else { rail_h - 45.0 };
                        let rail_ind_y = motion::follow_scalar(motion::engine.nav_ind, rail_y_target, 0.24);
                        let _ = nav.child(np, kgpui::div(1092).absolute().left(dp((RAIL_W - 34.0) / 2.0, dpi)).top(dp(rail_ind_y, dpi))
                            .w(dp(34, dpi)).h(dp(34, dpi)).rounded(dp(9, dpi))
                            .bg(kgpui::rgba(theme::hex(theme::rail_selected_hex(st.dark)))), "");
                        let _ = nav.child(np, avatar_sm(101, st.session.nickname[..], 34, dpi, st.session.user_id[..]).rounded_full()
                            .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                            .on_click(ACT_NAV_SETTINGS), me[..], st.session.nickname[..]);
                        let _ = nav.child(np, rail_nav_btn(102, ACT_NAV_CHATS, st.nav == chat_state::NAV_CHATS, 34, p, dpi), "", theme::tr(zh, "Chats", "消息"));
                        let _ = nav.child(np, rail_nav_btn(103, ACT_NAV_CONTACTS, st.nav == chat_state::NAV_CONTACTS, 34, p, dpi), "", theme::tr(zh, "Contacts", "通讯录"));
                        let _ = nav.child(np, rail_nav_btn(108, ACT_NAV_ACTIVITY, st.nav == chat_state::NAV_ACTIVITY, 34, p, dpi), "", theme::tr(zh, "Activity", "动态"));
                        let _ = nav.child(np, rail_nav_btn(107, ACT_NAV_KCODE, st.nav == chat_state::NAV_KCODE, 34, p, dpi), "", theme::tr(zh, "Work", "工作"));
                        let _ = nav.child(np, kgpui::div(109).flex_1().w_full(), "");
                        let show_rail_upd = st.update_state == chat_state::UPD_AVAILABLE ||
                                            st.update_state == chat_state::UPD_DOWNLOADING ||
                                            st.update_state == chat_state::UPD_READY_RESTART ||
                                            (st.update_state == chat_state::UPD_ERROR && st.update_release.asset_name.len > 0);
                        if show_rail_upd {
                            if st.update_state == chat_state::UPD_DOWNLOADING {
                                let dpct = if st.update_progress_pct < 4 { 4 } else if st.update_progress_pct > 100 { 100 } else { st.update_progress_pct };
                                let dl_bg = mix_color(p.primary, p.rail, if st.dark { 0.80 } else { 0.88 });
                                let dl_hv = mix_color(p.primary, p.rail, if st.dark { 0.72 } else { 0.80 });
                                let _ = nav.container(np, kgpui::div(1040).relative().column(dp(3, dpi)).items_center().justify_center()
                                    .w(dp(34, dpi)).h(dp(34, dpi)).flex_none().rounded(dp(9, dpi))
                                    .bg(kgpui::rgba(if st.update_popover_open { dl_hv } else { dl_bg }))
                                    .hover(kgpui::rgba(dl_hv))
                                    .outline(kgpui::rgba(p.primary, if st.update_popover_open { 0.55 } else { 0.28 }), dp(1, dpi))
                                    .on_click(ACT_TOGGLE_UPDATE_POPOVER), "RailUpdateProgress") { upb, upbp =>
                                    let _ = upb.child(upbp, kgpui::div(1041).w(dp(30, dpi)).h(dp(14, dpi)).flex_none()
                                        .foreground(theme::accent_ink(st.accent, p.dark), dp(9.5, dpi)).font_weight(700), str(dpct, "%"));
                                    let _ = upb.container(upbp, kgpui::div(1043).relative().w(dp(24, dpi)).h(dp(3, dpi)).flex_none().rounded_full().overflow_hidden()
                                        .bg(kgpui::rgba(p.primary, 0.24)), "RailProgTrack") { rpt, rptp =>
                                        let _ = rpt.child(rptp, kgpui::div(1044).absolute().left(0).top(0)
                                            .w(dp(24.0 * (dpct as f32) / 100.0, dpi)).h(dp(3, dpi)).rounded_full()
                                            .bg(kgpui::rgba(p.primary)), "");
                                    };
                                };
                            } else {
                                let is_ready = st.update_state == chat_state::UPD_READY_RESTART;
                                let is_err = st.update_state == chat_state::UPD_ERROR;
                                let tone_col = if is_ready { p.green_ink } else if is_err { p.danger } else { p.primary };
                                let btn_id: i64 = if is_ready { 106 } else { 104 };
                                let u_bg = mix_color(tone_col, p.rail, if st.dark { 0.82 } else { 0.89 });
                                let u_hv = mix_color(tone_col, p.rail, if st.dark { 0.72 } else { 0.82 });
                                let tip = if is_ready { theme::tr(zh, "Restart to finish updating", "重启以完成更新") }
                                    else if is_err { theme::tr(zh, "Update failed", "更新失败，点击重试") }
                                    else { theme::tr(zh, "Update available", "发现新版本") };
                                let _ = nav.container(np, kgpui::div(btn_id).relative().w(dp(34, dpi)).h(dp(34, dpi)).flex_none().rounded(dp(9, dpi))
                                    .bg(kgpui::rgba(if st.update_popover_open { u_hv } else { u_bg }))
                                    .hover(kgpui::rgba(u_hv))
                                    .outline(kgpui::rgba(tone_col, if st.update_popover_open { 0.55 } else { 0.28 }), dp(1, dpi))
                                    .on_click(ACT_TOGGLE_UPDATE_POPOVER), tip) { ub, ubp =>
                                    let _ = ub.child(ubp, kgpui::div(1049).absolute().top(dp(4, dpi)).right(dp(4, dpi))
                                        .w(dp(7, dpi)).h(dp(7, dpi)).rounded_full().bg(kgpui::rgba(tone_col))
                                        .outline(kgpui::rgba(u_bg), dp(1.5, dpi)), "");
                                };
                            }
                        }
                        let _ = nav.child(np, rail_nav_btn(112, ACT_TOGGLE_THEME, false, 34, p, dpi), "",
                            if st.dark { theme::tr(zh, "Switch to light mode", "切换到浅色模式") } else { theme::tr(zh, "Switch to dark mode", "切换到深色模式") });
                        let _ = nav.child(np, rail_nav_btn(105, ACT_NAV_SETTINGS, st.nav == chat_state::NAV_SETTINGS, 34, p, dpi), "", theme::tr(zh, "Settings", "设置"));
                        let _ = nav.child(np, kgpui::div(1091).absolute().right(0).top(0).w(dp(1, dpi)).h_full()
                            .bg(kgpui::rgba(theme::hex(theme::rail_border_hex(st.dark)))), "");
                        let pending = chat_state::incoming_count(st);
                        if pending > 0 {
                            let pend_lbl: u8[>..] = if pending > 99 { str("99+") } else { str(pending) };
                            let _ = nav.child(np, kgpui::div(13011).absolute().top(dp(125, dpi)).right(dp(if pending > 99 { 4 } else if pending > 9 { 6 } else { 8 }, dpi))
                                .w(dp(if pending > 99 { 26 } else if pending > 9 { 20 } else { 16 }, dpi)).h(dp(16, dpi)).rounded_full().bg(kgpui::rgba(theme::hex(0xf54e53)))
                                .outline(kgpui::rgba(p.rail), dp(1.5, dpi))
                                .foreground(theme::hex(0xffffff), dp(10, dpi)).font_weight(600).on_click(ACT_INBOX), pend_lbl[..]);
                        }
                        let unread = chat_state::total_unread(st);
                        if unread > 0 {
                            let unread_lbl: u8[>..] = if unread > 99 { str("99+") } else { str(unread) };
                            let _ = nav.child(np, kgpui::div(13010).absolute().top(dp(82, dpi)).right(dp(if unread > 99 { 4 } else if unread > 9 { 6 } else { 8 }, dpi))
                                .w(dp(if unread > 99 { 26 } else if unread > 9 { 20 } else { 16 }, dpi)).h(dp(16, dpi)).rounded_full().bg(kgpui::rgba(theme::hex(0xf54e53)))
                                .outline(kgpui::rgba(p.rail), dp(1.5, dpi))
                                .foreground(theme::hex(0xffffff), dp(10, dpi)).font_weight(600).on_click(ACT_NAV_CHATS), unread_lbl[..]);
                        }
                        let act_unread = chat_state::activity_unread_count(st);
                        if act_unread > 0 {
                            let act_lbl: u8[>..] = if act_unread > 99 { str("99+") } else { str(act_unread) };
                            let _ = nav.child(np, kgpui::div(13012).absolute().top(dp(168, dpi)).right(dp(if act_unread > 99 { 4 } else if act_unread > 9 { 6 } else { 8 }, dpi))
                                .w(dp(if act_unread > 99 { 26 } else if act_unread > 9 { 20 } else { 16 }, dpi)).h(dp(16, dpi)).rounded_full().bg(kgpui::rgba(theme::hex(0xf54e53)))
                                .outline(kgpui::rgba(p.rail), dp(1.5, dpi))
                                .foreground(theme::hex(0xffffff), dp(10, dpi)).font_weight(600).on_click(ACT_NAV_ACTIVITY), act_lbl[..]);
                        }
                    };

                    let _ = body.container(bp,
                        kgpui::div(118).column(0).flex_1().h_full(),
                        "MainCol") { mc, mp =>
                        if !st.demo && st.session.active && !st.ws_connected {
                            let _ = mc.container(mp, kgpui::div(119).row(dp(8, dpi)).items_center().h(dp(30, dpi)).w_full().flex_none().px(dp(14, dpi))
                                .bg(kgpui::rgba(if st.dark { theme::hex(0x2a1b1e) } else { theme::hex(0xfef2f2) })), "OfflineBanner") { ob, obp =>
                                let off_txt: u8[>..] = if st.reconnect_attempts > 0 { str(theme::tr(zh, "Disconnected · Reconnecting (#", "连接已断开 · 自动重连中（第 "), st.reconnect_attempts, theme::tr(zh, ")…", " 次）…")) }
                                    else { str(theme::tr(zh, "Disconnected from KChat server", "与服务器连接已断开")) };
                                let _ = ob.child(obp, kgpui::div(1191).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.danger, dp(12, dpi)), off_txt[..]);
                                let _ = ob.child(obp, btn_quiet(1192, ACT_REFRESH, false, 72, p, dpi).h(dp(22, dpi)).foreground(p.danger, dp(11.5, dpi)), theme::tr(zh, "Reconnect", "立即重连"));
                            };
                        }
                        let nav_fade = motion::sample_nav_fade(st.nav);
                        let _ = mc.container(mp,
                            kgpui::div(120).column(0).flex_1().w_full().h_full().relative()
                                .overflow_hidden().bg(kgpui::rgba(p.card)).opacity(0.45 + 0.55 * nav_fade),
                            "AppContent") { ac, acp =>

                            if st.nav == chat_state::NAV_CHATS {
                                let _ = ac.container(acp, kgpui::div(200).relative().row(0).flex_1().w_full(), "ChatsView") { cv, cvp =>
                                    let _ = cv.container(cvp,
                                        kgpui::div(201).relative().column(0).w(dp(sidebar, dpi)).h_full().bg(kgpui::rgba(p.sidebar)),
                                        "ConvSidebar") { sb, sbp =>
                                        let _ = sb.container(sbp, kgpui::div(208).row(dp(10, dpi)).items_center().px(dp(13, dpi)).bg(kgpui::rgba(p.sidebar)).h(dp(48, dpi)).w_full(), "ConvHead") { hd, hp =>
                                            var search: u8[>..] = [];
                                            format_input_display(st.in_search[..], theme::tr(zh, "Search", "搜索"), active_field == FLD_SEARCH, search, if active_field == FLD_SEARCH { st.preedit[..] } else { "" });
                                            let _ = hd.container(hp, kgpui::div(2020).relative().flex_1().h(dp(26, dpi)), "SearchBox") { sbox, sx =>
                                                let s_rim = if active_field == FLD_SEARCH { p.primary } else { p.line_strong };
                                                let s_pl: f32 = if rtl { if st.in_search.len > 0 { 26.0 } else { 8.0 } } else { 26.0 };
                                                let s_pr: f32 = if rtl { 26.0 } else if st.in_search.len > 0 { 26.0 } else { 8.0 };
                                                let sdiv = kgpui::div(202).w_full().h_full().pl(dp(s_pl, dpi)).pr(dp(s_pr, dpi)).rounded(dp(8, dpi))
                                                    .bg(kgpui::rgba(if st.dark { p.tray } else { p.card })).outline(kgpui::rgba(s_rim), dp(1, dpi)).text_left().truncate()
                                                    .foreground(if st.in_search.len > 0 { p.ink } else { p.faint }, dp(12, dpi))
                                                    .on_click(ACT_FIELD_BASE + FLD_SEARCH);
                                                let _ = sbox.child(sx, sdiv, search[..]);
                                                if st.in_search.len > 0 {
                                                    let clr_base = kgpui::div(211).absolute().top(dp(4, dpi)).w(dp(18, dpi)).h(dp(18, dpi)).rounded_full();
                                                    let _ = sbox.child(sx, paint_tone(if rtl { clr_base.left(dp(4, dpi)) } else { clr_base.right(dp(4, dpi)) },
                                                        211, p.chip, p.line_strong, p.muted).on_click(ACT_CLEAR_SEARCH), "");
                                                }
                                            };
                                            let add_bg = if st.dark { p.tray } else { p.card };
                                            let add_hv = p.hover;
                                            let add_rim = p.line_strong;
                                            let _ = hd.child(hp, paint_tone(kgpui::div(210).w(dp(26, dpi)).h(dp(26, dpi)).rounded(dp(8, dpi)), 210, add_bg, add_hv, p.chip)
                                                .outline(kgpui::rgba(add_rim), dp(1, dpi)).on_click(ACT_QUICK), "", theme::tr(zh, "Add", "添加"));
                                        };
                                        if trim(st.in_search[..]).len == 0 {
                                            let filt_slot_w = (sidebar - 20.0 - 26.0 - 8.0) / 4.0;
                                            let filt_target_x = if rtl {
                                                sidebar - 10.0 - ((st.conv_filter + 1) as f32) * filt_slot_w - (st.conv_filter as f32) * 2.0 + (filt_slot_w - 24.0) / 2.0
                                            } else {
                                                10.0 + (st.conv_filter as f32) * (filt_slot_w + 2.0) + (filt_slot_w - 24.0) / 2.0
                                            };
                                            let filt_bar_x = if st.resizing_sidebar { motion::snap_scalar(motion::engine.filter_tab, filt_target_x) }
                                                else { motion::follow_scalar(motion::engine.filter_tab, filt_target_x, 0.24) };
                                            let _ = sb.container(sbp,
                                                kgpui::div(203).relative().row(dp(2, dpi)).items_center().px(dp(10, dpi)).h(dp(34, dpi)).w_full().flex_none(), "Filters") { fr, fp =>
                                                for j in 4 {
                                                    let title = if j == 0 { theme::tr(zh, "All", "全部") } else if j == 1 { theme::tr(zh, "Unread", "未读") }
                                                        else if j == 2 { theme::tr(zh, "Groups", "群聊") } else { theme::tr(zh, "Pinned", "置顶") };
                                                    search_tab(fr, fp, 204 + j, ACT_FILTER_BASE + j, title, st.conv_filter == j, true, p, dpi, false, st.accent);
                                                }
                                                let _ = fr.container(fp, kgpui::div(2085).row(0).items_center().justify_center().w(dp(26, dpi)).h(dp(28, dpi)).flex_none().rounded(dp(6, dpi))
                                                    .hover(kgpui::rgba(p.hover)).on_click(ACT_OPEN_FAVORITES), "SavedBtn") { fb, fbp =>
                                                    let _ = fb.child(fbp, kgpui::div(92903).w(dp(14, dpi)).h(dp(14, dpi)).flex_none(), "", theme::tr(zh, "Saved messages", "我的收藏"));
                                                };
                                                let _ = fr.child(fp, kgpui::div(2038).absolute().left(dp(filt_bar_x, dpi)).bottom(dp(0, dpi))
                                                    .w(dp(24, dpi)).h(dp(2.5, dpi)).rounded_full().bg(kgpui::rgba(p.primary)), "");
                                            };
                                            let _ = sb.child(sbp, kgpui::div(2039).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(p.line)), "");
                                        }
                                        let _ = sb.container(sbp, kgpui::div(212).column(0).flex_1().w_full().track_scroll().overflow_hidden(), "Conversations") { list, lp =>
                                            var vis_convs: i64[>..] = [];
                                            for vi in st.conversations.len { if visible_conversation(st, vi) { vis_convs.push(vi); } }
                                            let vis_total = vis_convs.len;
                                            var shown: i64 = 0;
                                            for i in vis_convs {
                                                let c = st.conversations[i];
                                                {
                                                    let row_id = 1000000000 + i * 10;
                                                    let is_sel = if st.search_target.len > 0 { search_selected(st, c.target_id[..], c.channel_type, false) }
                                                        else { st.has_active_conv &&
                                                        st.active_target[..] == c.target_id[..] &&
                                                        st.active_ch_type == c.channel_type };
                                                    var av_init: u8[>..] = [];
                                                    avatar_label(c.title[..], av_init);
                                                    let is_menu_row = st.menu_target.len > 0 && st.menu_target[..] == c.target_id[..] && st.menu_channel == c.channel_type;
                                                    let sel_bg = mix_color(p.primary, p.sidebar, if st.dark { 0.86 } else { 0.90 });
                                                    let top_bg = if st.dark { theme::hex(0x131317) } else { theme::hex(0xeeeff3) };
                                                    let secondary = if is_sel { p.muted } else { p.faint };
                                                    let row_bg = if is_sel { sel_bg } else if is_menu_row { p.hover } else if c.is_top { top_bg } else { p.sidebar };
                                                    let row_h: f32 = if st.compact_density { 56.0 } else { 64.0 };
                                                    var conv_el = paint_tone(
                                                        kgpui::div(row_id).relative().row(dp(12, dpi)).items_center().h(dp(row_h, dpi)).flex_none().w_full()
                                                            .px(dp(12, dpi)),
                                                        row_id, row_bg, if is_sel { sel_bg } else { p.hover }, row_bg)
                                                            .on_click(ACT_SELECT_CONV_BASE + i);
                                                    if is_menu_row && !is_sel {
                                                        conv_el = conv_el.outline(kgpui::rgba(p.strong, if st.dark { 0.20 } else { 0.16 }), dp(1, dpi));
                                                    }
                                                    let av_top: f32 = (row_h - 36.0) * 0.5;
                                                    let _ = list.container(lp, conv_el, "ConvItem") { ci, cip =>
                                                        if c.channel_type != 2 || !group_avatar(ci, cip, st, c.target_id[..], row_id + 1, 0, 36, dpi) {
                                                            let _ = ci.child(cip, avatar(row_id + 1, c.title[..], dpi, c.target_id[..]), av_init[..]);
                                                        }
                                                        if c.channel_type == 1 && chat_state::is_user_online(st, c.target_id[..]) {
                                                            let odot = kgpui::div(1500000000 + i).absolute().top(dp(av_top + 27.0, dpi))
                                                                .w(dp(9, dpi)).h(dp(9, dpi)).rounded_full().bg(kgpui::rgba(theme::hex(0x22c55e)))
                                                                .outline(kgpui::rgba(row_bg), dp(1.5, dpi));
                                                            let _ = ci.child(cip, if rtl { odot.right(dp(40, dpi)) } else { odot.left(dp(40, dpi)) }, "");
                                                        }
                                                        let _ = ci.container(cip, kgpui::div(row_id + 2).column(dp(2, dpi)).flex_1(), "ConvMeta") { cm, cmp =>
                                                            let _ = cm.container(cmp, kgpui::div(row_id + 3).row(dp(4, dpi)).items_center().h(dp(20, dpi)).w_full(), "ConvTop") { ct, ctp =>
                                                                let title_index = ct.child(ctp,
                                                                    kgpui::div(row_id + 4).flex_1().h(dp(20, dpi)).text_left().truncate()
                                                                        .foreground(p.strong, dp(13.5, dpi)).font_weight(if is_sel { 600 } else { 500 }),
                                                                    c.title[..]);
                                                                highlight_match(ct, title_index, trim(st.in_search[..]), theme::accent_ink(st.accent, p.dark));
                                                                if c.is_top {
                                                                    let _ = ct.child(ctp, kgpui::div(1600000000 + i).w(dp(13, dpi)).h(dp(13, dpi)).flex_none(), "", theme::tr(zh, "Pinned", "已置顶"));
                                                                }
                                                                var conv_time: u8[>..] = [];
                                                                chat_state::format_chat_time(c.sort_time, now, zh, true, conv_time);
                                                                if conv_time.len > 0 {
                                                                    let _ = ct.child(ctp,
                                                                        kgpui::div(row_id + 5).h(dp(16, dpi)).w(dp(if conv_time.len > 5 { if zh { 60 } else { 80 } } else { 34 }, dpi)).flex_none()
                                                                            .text_right().foreground(secondary, dp(10, dpi)).font_mono(),
                                                                        conv_time[..]);
                                                                }
                                                            };
                                                            var draft:       u8[>..] = [];
                                                            var tag_len:     i64     = 0;
                                                            var typing_prev: u8[>..] = [];
                                                            let is_typing_row = chat_state::typing_label_for(st, c.target_id[..], c.channel_type, now, typing_prev);
                                                            if is_typing_row {
                                                                draft.append(typing_prev[..]);
                                                            } else {
                                                                for d in st.drafts {
                                                                    if d.target[..] == c.target_id[..] && d.channel == c.channel_type && (d.text.len > 0 || d.replying) {
                                                                        let tag = theme::tr(zh, "[Draft] ", "[草稿] ");
                                                                        tag_len = tag.len;
                                                                        draft.append(tag);
                                                                        if st.notify_preview { draft.append(d.text[..]); }
                                                                        break;
                                                                    }
                                                                }
                                                                if draft.len == 0 && (c.mentioned || c.mention_type > 0) {
                                                                    let tag = if c.mention_type == 1 { theme::tr(zh, "[@All] ", "[有人@全体] ") }
                                                                              else { theme::tr(zh, "[@Me] ", "[有人@我] ") };
                                                                    tag_len = tag.len;
                                                                    draft.append(tag);
                                                                    draft.append(if st.notify_preview { c.preview[..] } else { theme::tr(zh, "New message", "新消息") });
                                                                }
                                                            }
                                                            let shown_pv = if draft.len > 0 { draft[..] }
                                                                else if st.notify_preview { c.preview[..] }
                                                                else if c.unread_count > 0 || c.unread_tag { theme::tr(zh, "New message", "收到一条新消息") }
                                                                else if c.preview.len > 0 { theme::tr(zh, "Message preview hidden", "已隐藏消息预览") }
                                                                else { "" };
                                                            let preview = kgpui::div(row_id + 7).h(dp(18, dpi)).w_full().text_left().truncate();
                                                            let pv_idx = cm.child(cmp,
                                                                (if c.undisturb { preview.pr(dp(18, dpi)) } else { preview })
                                                                    .foreground(if is_typing_row { theme::accent_ink(st.accent, p.dark) } else { secondary }, dp(12, dpi)),
                                                                shown_pv);
                                                            if tag_len > 0 {
                                                                let span = kgpui::TextHighlight { 0, tag_len, kgpui::HighlightStyle { has_color: true, color: theme::draft_red(p.dark), .. } };
                                                                if kgpui::valid_highlights(draft[..], [span]) {
                                                                    cm.records[pv_idx].element = cm.records[pv_idx].element.whitespace_normal().line_clamp(1);
                                                                    let _ = cm.styled_text(pv_idx, [span]);
                                                                }
                                                            }
                                                        };
                                                        if !is_sel && shown + 1 < vis_total {
                                                            let _ = ci.child(cip, kgpui::div(row_id + 8).absolute()
                                                                .left(dp(if rtl { 12 } else { 58 }, dpi)).right(dp(if rtl { 58 } else { 12 }, dpi)).bottom(0)
                                                                .h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
                                                        }
                                                        if c.unread_count > 0 || c.unread_tag {
                                                            let dot = c.undisturb || c.unread_count == 0;
                                                            let badge_top = av_top - (if dot { 4.0 } else { 7.0 });
                                                            let bx_dp: f32 = if dot { 43.0 } else { 36.0 };
                                                            let b0 = kgpui::div(row_id + 6).absolute().top(dp(if badge_top < 4.0 { 4.0 } else { badge_top }, dpi))
                                                                .h(dp(if dot { 9 } else { 17 }, dpi)).w(dp(if dot { 9 } else if c.unread_count > 99 { 27 } else if c.unread_count > 9 { 22 } else { 17 }, dpi))
                                                                .rounded_full().bg(kgpui::rgba(theme::hex(0xfa5151))).foreground(theme::hex(0xffffff), dp(11, dpi))
                                                                .on_click(ACT_SELECT_CONV_BASE + i);
                                                            let badge = if rtl { b0.right(dp(bx_dp, dpi)) } else { b0.left(dp(bx_dp, dpi)) };
                                                            let count: u8[>..] = if dot { str("") } else if c.unread_count > 99 { str("99+") } else { str(c.unread_count) };
                                                            let _ = ci.child(cip, badge, count[..]);
                                                        }
                                                        if c.undisturb {
                                                            let mb0 = kgpui::div(row_id + 9).absolute().bottom(dp(av_top + 2.0, dpi)).w(dp(14, dpi)).h(dp(14, dpi))
                                                                .on_click(ACT_SELECT_CONV_BASE + i);
                                                            let _ = ci.child(cip, if rtl { mb0.left(dp(12, dpi)) } else { mb0.right(dp(12, dpi)) }, "", theme::tr(zh, "Muted", "免打扰"));
                                                        }
                                                    };
                                                    shown += 1;
                                                }
                                            }
                                            if st.in_search.len > 0 {
                                                shown += directory_hits(list, lp, st, false, p, dpi);
                                                shown += directory_hits(list, lp, st, true, p, dpi);
                                                shown += lookup_rows(list, lp, st, p, dpi);
                                            }
                                            if shown == 0 {
                                                let filtering = st.in_search.len > 0 || st.conv_filter != chat_state::FILTER_ALL;
                                                let _ = list.child(lp,
                                                    kgpui::div(1699).h(dp(64, dpi)).w_full()
                                                        .foreground(p.faint, dp(12, dpi)),
                                                    if filtering { theme::tr(zh, "No matching conversations", "暂无匹配的会话") }
                                                    else { theme::tr(zh, "No conversations yet", "暂无会话") });
                                            }
                                        };
                                        let split_s_active = st.resizing_sidebar || st.hover_sidebar_split;
                                        let _ = sb.child(sbp, kgpui::div(2019).absolute().right(0).top(0)
                                            .w(dp(if split_s_active { 2 } else { 1 }, dpi)).h_full()
                                            .bg(kgpui::rgba(if split_s_active { p.primary } else { p.line })), "");
                                    };

                                    let _ = cv.container(cvp,
                                        kgpui::div(220).column(0).flex_1().h_full().overflow_hidden()
                                            .bg(kgpui::rgba(p.card)),
                                        "ChatStage") { cs, csp =>
                                        if !st.has_active_conv {
                                            empty_stage(cs, csp, st, p, dpi, theme::tr(zh, "Select a conversation", "选择会话"));
                                        } else {
                                            let _ = cs.container(csp,
                                                kgpui::div(222).row(dp(6, dpi)).items_center().h(dp(47, dpi)).w_full().pl(dp(10, dpi)).pr(dp(16, dpi)),
                                                "ChatHeader") { ch, chp =>
                                                var typing_hdr: u8[>..] = [];
                                                let typing_here = chat_state::typing_label_for(st, st.active_target[..], st.active_ch_type, now, typing_hdr) ||
                                                    (st.typing_until > now && st.typing_channel == st.active_ch_type && st.typing_target[..] == st.active_target[..]);
                                                let is_group = st.active_ch_type == 2;
                                                let gi = if is_group { chat_state::group_index(st, st.active_target[..]) } else { -1 };
                                                let count = chat_title_count(is_group, st.group_members.len, if gi >= 0 { st.groups[gi].member_count } else { 0 });
                                                let suffix = if count > 0 { str("(", count, ")") } else { str("") };
                                                let suffix_w = chat_title_width(suffix[..], faces, dpi, font_scale, rtl);
                                                let natural_w = chat_title_width(st.active_title[..], faces, dpi, font_scale, rtl) + 12.0 +
                                                    (if count > 0 { suffix_w + 4.0 } else { 0.0 });
                                                // Two 30dp controls, two 6dp gaps and 26dp header padding.
                                                let room = if available > 98.0 { available - 98.0 } else { 0.0 };
                                                let preferred = if natural_w > 32.0 { natural_w } else { 32.0 };
                                                let title_w = if preferred < room { preferred } else { room };
                                                let _ = ch.container(chp, kgpui::div(2230).column(0).items_start().justify_center().flex_1().overflow_hidden().h(dp(38, dpi)), "HeaderIdentity") { hi, hip =>
                                                    let title = paint_tone(kgpui::div(223).row(dp(4, dpi)).items_center().w(dp(title_w, dpi)).h(dp(22, dpi))
                                                        .px(dp(6, dpi)).rounded(dp(6, dpi)).overflow_hidden(), 223, p.card, p.hover, p.chip);
                                                    let _ = hi.container(hip, title.on_click(if is_group { ACT_MEMBERS } else { ACT_PEER_PROFILE }), "ChatTitle") { th, thp =>
                                                        let _ = th.child(thp, kgpui::div(2232).flex_1().h_full().text_left().truncate()
                                                            .foreground(p.strong, dp(14.5, dpi)).font_weight(600), st.active_title[..]);
                                                        if count > 0 {
                                                            let _ = th.child(thp, kgpui::div(2233).w(dp(suffix_w, dpi)).flex_none().h_full().text_left()
                                                                .foreground(p.strong, dp(14.5, dpi)).font_weight(600), suffix[..]);
                                                        }
                                                    };
                                                    if typing_here {
                                                        let _ = hi.container(hip, kgpui::div(2231).row(dp(5, dpi)).items_center().w_full().h(dp(15, dpi)).px(dp(6, dpi)), "TypingRow") { tr2, trp2 =>
                                                            let _ = tr2.child(trp2, kgpui::div(22310).h(dp(15, dpi)).text_left().truncate().foreground(theme::accent_ink(st.accent, p.dark), dp(11, dpi)),
                                                                if typing_hdr.len > 0 { typing_hdr[..] } else { theme::tr(zh, "Typing", "正在输入") });
                                                            for di in 3 {
                                                                let da = motion::typing_dot_alpha(di);
                                                                let _ = tr2.child(trp2, kgpui::div(22311 + di).w(dp(4, dpi)).h(dp(4, dpi)).rounded_full()
                                                                    .bg(kgpui::rgba(theme::accent_ink(st.accent, p.dark), da)), "");
                                                            }
                                                        };
                                                    } else if st.active_ch_type == 1 {
                                                        let on = chat_state::is_user_online(st, st.active_target[..]);
                                                        let _ = hi.container(hip, kgpui::div(2231).row(dp(5, dpi)).items_center().w_full().h(dp(15, dpi)).px(dp(6, dpi)), "OnlineMeta") { om, omp =>
                                                            let _ = om.child(omp, kgpui::div(22314).w(dp(6, dpi)).h(dp(6, dpi)).rounded_full()
                                                                .bg(kgpui::rgba(if on { p.green_ink } else { p.faint })), "");
                                                            let _ = om.child(omp, kgpui::div(22315).flex_1().h(dp(15, dpi)).text_left().truncate()
                                                                .foreground(if on { p.muted } else { p.faint }, dp(11, dpi)),
                                                                if on { theme::tr(zh, "Online", "在线") } else { theme::tr(zh, "Offline", "离线") });
                                                        };
                                                    } else if st.active_ch_type == 2 && st.group_silent {
                                                        let _ = hi.child(hip, kgpui::div(2231).w_full().h(dp(15, dpi)).px(dp(6, dpi)).text_left().truncate().foreground(p.amber_ink, dp(11, dpi)),
                                                            theme::tr(zh, "All members muted", "全员禁言中"));
                                                    }
                                                };
                                                let find_btn = if st.finding {
                                                    paint_tone(kgpui::div(224).w(dp(30, dpi)).h(dp(30, dpi)).rounded(dp(8, dpi)), 224, p.chip, p.hover, p.chip)
                                                } else {
                                                    paint_ghost(kgpui::div(224).w(dp(30, dpi)).h(dp(30, dpi)).rounded(dp(8, dpi)), p.hover, p.chip)
                                                };
                                                let insp_btn = if st.inspector_open {
                                                    paint_tone(kgpui::div(227).w(dp(30, dpi)).h(dp(30, dpi)).rounded(dp(8, dpi)), 227, p.chip, p.hover, p.chip)
                                                } else {
                                                    paint_ghost(kgpui::div(227).w(dp(30, dpi)).h(dp(30, dpi)).rounded(dp(8, dpi)), p.hover, p.chip)
                                                };
                                                let _ = ch.child(chp, find_btn.flex_none().on_click(ACT_FIND), "", theme::tr(zh, "Find in chat", "查找聊天记录"));
                                                let _ = ch.child(chp, insp_btn.flex_none().on_click(ACT_TOGGLE_INSPECTOR), "", theme::tr(zh, "Details", "详情"));
                                            };

                                            if st.active_ch_type == 2 && st.group_announce.len > 0 {
                                                if st.announce_collapsed {
                                                    let _ = cs.child(csp, kgpui::div(2285).h(dp(24, dpi)).w_full().px(dp(16, dpi)).text_left().truncate()
                                                        .bg(kgpui::rgba(p.tray)).foreground(p.faint, dp(11.5, dpi)).on_click(ACT_TOGGLE_ANNOUNCE),
                                                        theme::tr(zh, "Announcement (collapsed) · Expand", "群公告（已折叠）· 点击展开"));
                                                } else {
                                                    let _ = cs.container(csp, kgpui::div(2285).row(dp(8, dpi)).items_center().h(dp(32, dpi)).w_full().px(dp(16, dpi))
                                                        .bg(kgpui::rgba(p.tray)), "AnnounceBar") { ab, abp =>
                                                        let _ = ab.child(abp, kgpui::div(2286).flex_1().h(dp(24, dpi)).text_left().truncate()
                                                            .foreground(p.ink, dp(12, dpi)).on_click(ACT_TOGGLE_INSPECTOR),
                                                            str(theme::tr(zh, "Notice: ", "公告："), st.group_announce[..]));
                                                        let _ = ab.child(abp, kgpui::div(2287).w(dp(44, dpi)).h(dp(22, dpi)).rounded(dp(6, dpi))
                                                            .hover(kgpui::rgba(p.hover))
                                                            .foreground(p.muted, dp(11.5, dpi)).on_click(ACT_TOGGLE_ANNOUNCE), theme::tr(zh, "Hide", "收起"));
                                                    };
                                                }
                                            }

                                            if st.top_msg_text.len > 0 {
                                                let _ = cs.container(csp,
                                                    kgpui::div(2280).row(dp(6, dpi)).items_center().h(dp(30, dpi)).w_full().px(dp(14, dpi))
                                                        .bg(kgpui::rgba(p.tray)), "PinnedBar") { pb, pbp =>
                                                    var pin_one: u8[>..] = [];
                                                    message::single_line_preview(st.top_msg_text[..], pin_one, 180);
                                                    let _ = pb.child(pbp,
                                                        kgpui::div(228).on_click(ACT_PIN_LOCATION).h(dp(26, dpi)).flex_1().px(dp(4, dpi)).rounded(dp(5, dpi)).hover(kgpui::rgba(p.hover)).text_left().truncate().overflow_hidden()
                                                            .foreground(p.muted, dp(12, dpi)),
                                                        str(theme::tr(zh, "Pinned: ", "置顶："), pin_one[..]));
                                                    if st.active_ch_type != 2 || st.group_role >= 1 {
                                                        let _ = pb.child(pbp,
                                                            kgpui::div(2281).w(dp(22, dpi)).h(dp(22, dpi)).rounded_full().hover(kgpui::rgba(p.hover))
                                                                .on_click(ACT_UNPIN_MSG),
                                                            "", theme::tr(zh, "Unpin", "取消置顶"));
                                                    }
                                                };
                                            }

                                            {
                                                if st.located.len > 0 || st.seek_id.len > 0 {
                                                    let _ = cs.child(csp, kgpui::div(279200).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(p.line)), "");
                                                    let _ = cs.container(csp, kgpui::div(27920).row(dp(8, dpi)).h(dp(36, dpi)).w_full().flex_none().items_center().px(dp(14, dpi)).bg(kgpui::rgba(p.tray)), "Location") { bar, b =>
                                                        if st.return_results {
                                                            let _ = bar.child(b, btn_quiet(27921, ACT_RESULTS, false, 112, p, dpi).foreground(p.ink, dp(12, dpi)), theme::tr(zh, "‹  Results", "‹  返回搜索结果"));
                                                        }
                                                        let _ = bar.child(b, kgpui::div(27922).flex_1().h(dp(20, dpi)).foreground(p.muted, dp(12, dpi)),
                                                            if st.seek_id.len > 0 { theme::tr(zh, "Locating…", "正在定位…") } else { "" });
                                                        let _ = bar.child(b, btn_quiet(27923, ACT_LATEST, false, 90, p, dpi).foreground(theme::accent_ink(st.accent, p.dark), dp(12, dpi)), theme::tr(zh, "Latest", "回到最新"));
                                                    };
                                                }
                                                let _ = cs.child(csp, kgpui::div(229).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(p.line)), "");

                                                let list_gap: f32 = if st.compact_density { 8.0 } else { 14.0 };
                                                let conv_fade = motion::sample_conv_fade(st.active_target[..], st.active_ch_type);
                                                // Pre-collect active conversation message indices once -> O(1) grouping & bounded render window
                                                var active_msgs: i64[>..] = [];
                                                for mi in st.messages.len {
                                                    if st.messages[mi].conv_target[..] == st.active_target[..] &&
                                                       st.messages[mi].channel_type == st.active_ch_type {
                                                        if !st.context_gap || st.messages[mi].context_only {
                                                            active_msgs.push(mi);
                                                        }
                                                    }
                                                }
                                                let tail_key: u64 = if active_msgs.len > 0 {
                                                    let tm = st.messages[active_msgs[active_msgs.len - 1]];
                                                    motion::msg_key(tm.msg_id[..], tm.client_uid[..], tm.msg_seq, tm.msg_time)
                                                } else { 0 };
                                                motion::sync_thread_tail(st.active_target[..], st.active_ch_type, active_msgs.len, tail_key);
                                                let win_start: i64 = if active_msgs.len > 140 && !st.reading_older && st.located.len == 0 && !st.context_open {
                                                    active_msgs.len - 100
                                                } else { 0 };
                                                // Hoist own group nickname & reaction presence index once per frame
                                                var my_gnick: u8[>..] = [];
                                                if st.active_ch_type == 2 {
                                                    for gm in st.group_members {
                                                        if gm.user_id[..] == st.session.user_id[..] && gm.display_name.len > 0 {
                                                            my_gnick.append(gm.display_name[..]);
                                                            break;
                                                        }
                                                    }
                                                }
                                                var react_bloom: u64[4] = [0, 0, 0, 0];
                                                if st.reactions.len > 0 {
                                                    for rr in st.reactions {
                                                        var rh: u64 = 14695981039346656037;
                                                        for rb in rr.msg_id[..] { rh = (rh ^ rb) * 1099511628211; }
                                                        let wi = ((rh >> 6) & 3) as i64;
                                                        react_bloom[wi] = react_bloom[wi] | ((1 as u64) << (rh & 63));
                                                    }
                                                }
                                                let _ = cs.container(csp,
                                                    kgpui::div(230).column(0).flex_col_reverse().track_scroll().overflow_hidden()
                                                        .padding(dp(20, dpi), dp(12, dpi)).flex_1().w_full().opacity(0.45 + 0.55 * conv_fade),
                                                    "MessageList") { ml, mlp =>
                                                    // Reverse flow keeps the newest bubble at the bottom with zero scroll offset.
                                                    var newer:       i64 = 0;
                                                    var unread_seen: i64 = 0;
                                                    let total_win = active_msgs.len - win_start;
                                                    var incoming_in_win: i64 = 0;
                                                    if st.unread_divider_count > 0 {
                                                        for wpos in total_win {
                                                            let wi = active_msgs[active_msgs.len - 1 - wpos];
                                                            let wm = st.messages[wi];
                                                            if !wm.is_send && !wm.is_recalled && wm.msg_type[..] != message::MSG_SYS {
                                                                incoming_in_win += 1;
                                                            }
                                                        }
                                                    }
                                                    let unread_div_target = if st.unread_divider_count > incoming_in_win { incoming_in_win } else { st.unread_divider_count };
                                                    // Each adjacent pair is checked once in reverse order.
                                                    var joined_newer = false;
                                                    var disp_text: u8[>..]                   = [];
                                                    var msg_spans: kgpui::TextHighlight[>..] = [];
                                                    for pos in total_win {
                                                        let k = active_msgs.len - 1 - pos;
                                                        let i = active_msgs[k];
                                                        let m = st.messages[i];
                                                        let base = 100000 + i * 16;
                                                        if newer > 0 && (newer - m.msg_time >= 300000 || (newer / 1000 + 28800) / 86400 != (m.msg_time / 1000 + 28800) / 86400) {
                                                            var stamp: u8[>..] = [];
                                                            chat_state::format_chat_time(newer, now, zh, false, stamp);
                                                            let _ = ml.container(mlp, kgpui::div(base + 12).row(0).justify_center().items_center().w_full().h(dp(34, dpi)).pt(dp(10, dpi)).flex_none(), "TimePillWrap") { tw, twp =>
                                                                let _ = tw.child(twp, kgpui::div(24500000 + i).h(dp(18, dpi)).px(dp(8, dpi))
                                                                    .foreground(p.faint, dp(11, dpi)), stamp[..]);
                                                            };
                                                        }
                                                        newer = m.msg_time;
                                                        if m.is_recalled {
                                                            joined_newer = false;
                                                            let _ = ml.container(mlp, kgpui::div(base).row(0).justify_center().items_center().w_full().h(dp(34, dpi)).pt(dp(list_gap, dpi)).flex_none(), "RecalledPill") { rp0, rpp0 =>
                                                                let _ = rp0.child(rpp0, kgpui::div(base + 15).h(dp(20, dpi)).px(dp(10, dpi)).rounded_full()
                                                                    .bg(kgpui::rgba(p.tray)).foreground(p.faint, dp(11.5, dpi)), theme::tr(zh, "Message recalled", "消息已撤回"));
                                                            };
                                                            continue;
                                                        }
                                                        if m.msg_type[..] == message::MSG_SYS {
                                                            joined_newer = false;
                                                            let _ = ml.container(mlp, kgpui::div(base).row(0).justify_center().items_center().w_full().h(dp(36, dpi)).pt(dp(list_gap, dpi)).flex_none(), "SysPill") { sp0, spp0 =>
                                                                let _ = sp0.child(spp0, kgpui::div(base + 15).h(dp(21, dpi)).px(dp(12, dpi)).rounded_full()
                                                                    .bg(kgpui::rgba(p.tray)).foreground(p.faint, dp(11.5, dpi)), m.text[..]);
                                                            };
                                                            continue;
                                                        }
                                                        let prev_same = k > 0 && joins_previous(st.messages[active_msgs[k - 1]], m);
                                                        let next_same = joined_newer;
                                                        joined_newer = prev_same;
                                                        let name = if m.is_send { st.session.nickname[..] } else { chat_state::resolve_user_name(st, m.sender_id[..], if m.channel_type == 1 && st.active_title.len > 0 { st.active_title[..] } else { m.sender_name[..] }, m.channel_type == 2) };
                                                        let av_seed = if m.is_send { st.session.user_id[..] } else if m.sender_id.len > 0 { m.sender_id[..] } else if m.channel_type == 1 { st.active_target[..] } else { name };
                                                        var initial: u8[>..] = [];
                                                        avatar_label(name, initial);
                                                        let m_enter = if pos < 4 { motion::sample_msg_enter(motion::msg_key(m.msg_id[..], m.client_uid[..], m.msg_seq, m.msg_time)) } else { 1.0 };
                                                        var row = kgpui::div(base).row(dp(12, dpi)).items_start().flex_none().w_full().px(dp(if m.is_send { 2 } else { 0 }, dpi));
                                                        if m_enter < 0.999 {
                                                            row = row.pt(dp(6.0 * (1.0 - m_enter), dpi)).opacity(m_enter);
                                                        }
                                                        if st.located.len > 0 && m.msg_id[..] == st.located[..] {
                                                            row = row.py(dp(8, dpi)).px(dp(10, dpi)).rounded(dp(10, dpi))
                                                                .bg(kgpui::rgba(p.primary, if p.dark { 0.14 } else { 0.10 }));
                                                        }
                                                        let grp_gap: f32 = if prev_same { if st.compact_density { 3.0 } else { 4.0 } } else { list_gap };
                                                        let row_sel = st.multi_select && m.msg_id.len > 0 && chat_state::is_msg_selected(st, m.msg_id[..]);
                                                        var wrap_el = if st.multi_select {
                                                            kgpui::div(24850000 + i * 16 + 14).row(dp(10, dpi)).items_center().flex_none().w_full().pt(dp(grp_gap, dpi)).pb(dp(4, dpi)).px(dp(8, dpi)).rounded(dp(8, dpi))
                                                                .hover(kgpui::rgba(p.hover, 0.55))
                                                        } else {
                                                            kgpui::div(24850000 + i * 16 + 14).row(0).items_start().flex_none().w_full().pt(dp(grp_gap, dpi))
                                                        };
                                                        if st.multi_select && m.msg_id.len > 0 { wrap_el = wrap_el.on_click(ACT_MULTI_TOGGLE_BASE + i); }
                                                        if row_sel {
                                                            wrap_el = wrap_el.bg(kgpui::rgba(p.primary, if p.dark { 0.11 } else { 0.08 }));
                                                        }
                                                        let _ = ml.container(mlp, wrap_el, "MsgWrap") { mw, mwp =>
                                                            if st.multi_select && m.msg_id.len > 0 {
                                                                let checked = chat_state::is_msg_selected(st, m.msg_id[..]);
                                                                let _ = mw.container(mwp, kgpui::div(24850000 + i * 16 + 15).w(dp(24, dpi)).flex_none().items_center().justify_center(), "CheckSlot") { csl, csp2 =>
                                                                    let _ = csl.child(csp2, kgpui::div(24800000 + i * 16 + 13).w(dp(20, dpi)).h(dp(20, dpi)).flex_none().rounded_full()
                                                                        .bg(kgpui::rgba(if checked { p.primary } else { p.tray }))
                                                                        .outline(kgpui::rgba(if checked { p.primary } else { p.line_strong }), dp(1.5, dpi))
                                                                        .on_click(ACT_MULTI_TOGGLE_BASE + i), "");
                                                                };
                                                            }
                                                            let _ = mw.container(mwp, (if m.is_send { row.flex_row_reverse() } else { row }).flex_1(), "Message") { mr, rp =>
                                                                if prev_same {
                                                                    let _ = mr.child(rp, kgpui::div(24700000 + i).w(dp(36, dpi)).h(dp(1, dpi)).flex_none(), "");
                                                                } else {
                                                                    let face = avatar(base + 6, name, dpi, av_seed);
                                                                    let _ = mr.child(rp, face.on_click(ACT_SENDER_PROFILE + i), initial[..]);
                                                                }
                                                                let col = kgpui::div(base + 7).column(dp(5, dpi)).flex_1();
                                                                let _ = mr.container(rp, if m.is_send { col.items_end() } else { col.items_start() }, "BubbleColumn") { bc, bp2 =>
                                                                    if !m.is_send && m.channel_type == 2 && !prev_same {
                                                                        let _ = bc.child(bp2, kgpui::div(base + 8).h(dp(16, dpi)).w_full().text_left().truncate()
                                                                            .foreground(p.muted, dp(12, dpi)), name);
                                                                    }
                                                                    if m.reply_preview.len > 0 {
                                                                        var clean_q: u8[>..] = [];
                                                                        message::single_line_preview(m.reply_preview[..], clean_q, 180);
                                                                        let qtxt: u8[>..] = str(theme::tr(zh, "Reply: ", "回复："), if clean_q.len > 0 { clean_q[..] } else { m.reply_preview[..] });
                                                                        let qw = bubble_width(qtxt[..], 12.0) + 10.0;
                                                                        let _ = bc.container(bp2, paint_tone(kgpui::div(base + 11).row(dp(6, dpi)).items_center().h(dp(28, dpi))
                                                                            .w(dp(if qw > limit { limit } else { qw }, dpi)).px(dp(10, dpi)).overflow_hidden()
                                                                            .rounded(dp(7, dpi)), base + 11, p.tray, p.hover, p.chip)
                                                                            .outline(kgpui::rgba(p.line), dp(1, dpi)).on_click(ACT_QUOTE + i), "QuoteCard") { qc, qcp =>
                                                                            let _ = qc.child(qcp, kgpui::div(24950000 + i).flex_1().h(dp(18, dpi)).text_left().truncate().overflow_hidden().foreground(p.muted, dp(11.5, dpi)), qtxt[..]);
                                                                        };
                                                                    }
                                                                    let tr_mk_row = chat_state::msg_translate_key(m);
                                                                    let tr_idx = if st.translations.len > 0 { chat_state::find_translation(st, tr_mk_row) } else { -1 };
                                                                    let is_msg_hov = !m.is_recalled && m.msg_id.len > 0 && !st.multi_select &&
                                                                        st.hover_msg_id.len > 0 && st.hover_msg_id[..] == tr_mk_row;
                                                                    if (m.msg_type[..] == message::MSG_FILE || m.msg_type[..] == message::MSG_IMG) && m.file_name.len > 0 {
                                                                        if is_msg_hov {
                                                                            let brow = kgpui::div(21550000 + i).row(dp(6, dpi)).items_start();
                                                                            let _ = bc.container(bp2, if m.is_send { brow.flex_row_reverse() } else { brow }, "BubbleRow") { br, brp =>
                                                                                attachment_card(br, brp, m, i, limit, zh, p, dpi, st.accent);
                                                                                msg_hover_toolbar(br, brp, st, m, i, false, false, p, dpi);
                                                                            };
                                                                        } else {
                                                                            attachment_card(bc, bp2, m, i, limit, zh, p, dpi, st.accent);
                                                                        }
                                                                    } else if m.msg_type[..] == message::MSG_MERGE {
                                                                        var mtitle: u8[>..] = [];
                                                                        let _ = json_codec::body_str(m.raw_content[..], "title", mtitle);
                                                                        if mtitle.len == 0 { mtitle.append(theme::tr(zh, "Chat History", "聊天记录")); }
                                                                        var mcnt = json_codec::body_i64(m.raw_content[..], "count", 0);
                                                                        var mprev_lines: u8[>..]         = [];
                                                                        var mnodes:      json::Node[>..] = [];
                                                                        var mdec:        u8[>..]         = [];
                                                                        let mroot, merr = json::parse(m.raw_content[..], mnodes, mdec);
                                                                        if merr.len == 0 && mroot {
                                                                            let parr = json::member(mroot, "preview");
                                                                            if parr {
                                                                                var pc: i64 = 0;
                                                                                json::each(parr) { pe =>
                                                                                    let ps, pok = json::as_string(pe);
                                                                                    if pok && ps.len > 0 && pc < 2 {
                                                                                        if mprev_lines.len > 0 { mprev_lines.push('\n'); }
                                                                                        mprev_lines.append(ps);
                                                                                        pc += 1;
                                                                                    }
                                                                                };
                                                                            }
                                                                        }
                                                                        if mprev_lines.len == 0 && m.text.len > 0 {
                                                                            let nl0 = find(m.text[..], "\n");
                                                                            if nl0 > 0 && nl0 + 1 < m.text.len { mprev_lines.append(m.text[nl0 + 1..]); }
                                                                        }
                                                                        if mcnt == 0 && mprev_lines.len > 0 { mcnt = 1; }
                                                                        let _ = bc.container(bp2, kgpui::div(base + 1).w(dp(if limit < 268 { limit } else { 268 }, dpi))
                                                                            .column(dp(6, dpi)).padding(dp(12, dpi), dp(11, dpi)).rounded(dp(8, dpi))
                                                                            .bg(kgpui::rgba(if p.dark { p.bubble_in } else { theme::hex(0xf7f8fa) }))
                                                                            .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                                                                            .hover(kgpui::rgba(p.hover)).on_click(ACT_OPEN_MERGED_BASE + i), "MergeCard") { mc2, mcp2 =>
                                                                            let _ = mc2.container(mcp2, kgpui::div(25100000 + i).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi)), "MergeHead") { mh2, mhp2 =>
                                                                                let _ = mh2.child(mhp2, kgpui::div(25106000 + i).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.strong, dp(13.5, dpi)).font_weight(600), mtitle[..]);
                                                                            };
                                                                            if mprev_lines.len > 0 {
                                                                                let _ = mc2.child(mcp2, kgpui::div(25150000 + i).w_full().text_left().whitespace_normal().line_clamp(2).foreground(p.muted, dp(12, dpi)), mprev_lines[..]);
                                                                            }
                                                                            let _ = mc2.child(mcp2, kgpui::div(25200000 + i).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
                                                                            let _ = mc2.child(mcp2, kgpui::div(25300000 + i).w_full().h(dp(16, dpi)).text_left().truncate().foreground(p.muted, dp(11, dpi)),
                                                                                str(theme::tr(zh, "Chat History · ", "聊天记录 · "), mcnt, theme::tr(zh, " messages", " 条消息")));
                                                                        };
                                                                    } else if m.msg_type[..] == message::MSG_CARD {
                                                                        render_trade_card_bubble(bc, bp2, base, i, m.raw_content[..], limit, zh, st.accent, p, dpi);
                                                                    } else if is_fenced_code(m.text[..]) {
                                                                        let cb_act: i64 = if st.multi_select && m.msg_id.len > 0 { ACT_MULTI_TOGGLE_BASE + i }
                                                                            else if m.msg_id.len > 0 { ACT_MENU_BASE + i } else { 0 };
                                                                        render_code_block(bc, bp2, i, base + 1, m.text[..], limit, fsc, zh, st, p, dpi, cb_act);
                                                                    } else {
                                                                        let edit_tag = if m.is_edited { theme::tr(zh, " (edited)", "（已编辑）") } else { "" };
                                                                        let menu_hit = st.message_menu.len > 0 && st.message_menu[..] == m.msg_id[..];
                                                                        let jumbo_emoji = !m.is_edited && is_emoji_only_msg(m.text[..]);
                                                                        let b_font = if jumbo_emoji { 26.0 * fsc } else { 14.0 * fsc };
                                                                        let click_act = if st.multi_select && m.msg_id.len > 0 { ACT_MULTI_TOGGLE_BASE + i }
                                                                            else if m.msg_id.len > 0 { ACT_MENU_BASE + i } else { 0 };
                                                                        var fc_s: i64 = 0; var fc_e: i64 = 0;
                                                                        if find_fenced_code(m.text[..], fc_s, fc_e) {
                                                                            let pre_txt = trim(m.text[..fc_s]);
                                                                            let post_txt = trim(m.text[fc_e..]);
                                                                            if pre_txt.len > 0 {
                                                                                var disp_pre:  u8[>..]                   = [];
                                                                                var pre_spans: kgpui::TextHighlight[>..] = [];
                                                                                format_message_display(pre_txt, m.is_send, st.accent, p, disp_pre, pre_spans,
                                                                                    st.session.nickname[..], my_gnick[..], "", st.group_members[..]);
                                                                                var bpre = bubble_el(base + 1, m.is_send, disp_pre[..], limit, p, dpi, b_font);
                                                                                let p_idx = bc.child(bp2, if click_act != 0 { bpre.on_click(click_act) } else { bpre }, disp_pre[..]);
                                                                                if pre_spans.len > 0 && kgpui::valid_highlights(disp_pre[..], pre_spans[..]) {
                                                                                    let _ = bc.styled_text(p_idx, pre_spans[..]);
                                                                                }
                                                                            }
                                                                            render_code_block(bc, bp2, i, if pre_txt.len > 0 { 25390000 + i } else { base + 1 }, m.text[fc_s..fc_e], limit, fsc, zh, st, p, dpi, click_act);
                                                                            if post_txt.len > 0 || edit_tag.len > 0 {
                                                                                var disp_post:  u8[>..]                   = [];
                                                                                var post_spans: kgpui::TextHighlight[>..] = [];
                                                                                format_message_display(post_txt, m.is_send, st.accent, p, disp_post, post_spans,
                                                                                    st.session.nickname[..], my_gnick[..], edit_tag, st.group_members[..]);
                                                                                var bpost = bubble_el(25395000 + i, m.is_send, disp_post[..], limit, p, dpi, b_font);
                                                                                let po_idx = bc.child(bp2, if click_act != 0 { bpost.on_click(click_act) } else { bpost }, disp_post[..]);
                                                                                if post_spans.len > 0 && kgpui::valid_highlights(disp_post[..], post_spans[..]) {
                                                                                    let _ = bc.styled_text(po_idx, post_spans[..]);
                                                                                }
                                                                            }
                                                                        } else {
                                                                            format_message_display(m.text[..], m.is_send, st.accent, p, disp_text, msg_spans,
                                                                                st.session.nickname[..], my_gnick[..], edit_tag, st.group_members[..]);
                                                                            var bubble = bubble_el(base + 1, m.is_send, disp_text[..], limit, p, dpi, b_font);
                                                                            if !rtl && message::has_rtl_script(disp_text[..]) {
                                                                                bubble = bubble.text_right();
                                                                                bubble.style.rtl = true;
                                                                            }
                                                                            if menu_hit {
                                                                                bubble = bubble.outline(kgpui::rgba(if m.is_send { p.on_primary } else { p.primary }, if m.is_send { 0.42 } else { 0.65 }), dp(1.5, dpi));
                                                                            }
                                                                            let tr_active = tr_idx >= 0 && (st.translations[tr_idx].status == translator::STATUS_LOADING ||
                                                                                (st.translations[tr_idx].status == translator::STATUS_READY && !st.translations[tr_idx].hidden));
                                                                            let can_tr = m.msg_type[..] == message::MSG_TEXT && !m.is_recalled && tr_mk_row.len > 0 && trim(m.text[..]).len > 0 && !st.multi_select;
                                                                            let show_hov_bar = is_msg_hov;
                                                                            let show_tr_only = !show_hov_bar && can_tr && tr_active;
                                                                            if show_hov_bar || show_tr_only {
                                                                                let brow = kgpui::div(21550000 + i).row(dp(6, dpi)).items_start();
                                                                                let _ = bc.container(bp2, if m.is_send { brow.flex_row_reverse() } else { brow }, "BubbleRow") { br, brp =>
                                                                                    let b_idx = br.child(brp, if click_act != 0 { bubble.on_click(click_act) } else { bubble }, disp_text[..]);
                                                                                    if msg_spans.len > 0 && kgpui::valid_highlights(disp_text[..], msg_spans[..]) {
                                                                                        let _ = br.styled_text(b_idx, msg_spans[..]);
                                                                                    }
                                                                                    if show_hov_bar {
                                                                                        msg_hover_toolbar(br, brp, st, m, i, can_tr, tr_active, p, dpi);
                                                                                    } else {
                                                                                        let tr_tip = theme::tr(zh, "Hide translation", "收起译文");
                                                                                        let _ = br.child(brp, paint_ghost(kgpui::div(21600000 + i).w(dp(26, dpi)).h(dp(26, dpi)).flex_none()
                                                                                            .rounded(dp(6, dpi)), p.hover, p.chip)
                                                                                            .on_click(ACT_MSG_TRANSLATE_BASE + i), "", tr_tip);
                                                                                    }
                                                                                };
                                                                            } else {
                                                                                let b_idx = bc.child(bp2, if click_act != 0 { bubble.on_click(click_act) } else { bubble }, disp_text[..]);
                                                                                if msg_spans.len > 0 && kgpui::valid_highlights(disp_text[..], msg_spans[..]) {
                                                                                    let _ = bc.styled_text(b_idx, msg_spans[..]);
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                    if m.msg_type[..] == message::MSG_TEXT && !m.is_recalled {
                                                                        render_cashtag_bar(bc, bp2, i, m.text[..], st.accent, p, dpi);
                                                                        if tr_idx >= 0 && !st.translations[tr_idx].hidden && st.translations[tr_idx].status != translator::STATUS_NONE {
                                                                            let tr = st.translations[tr_idx];
                                                                            let tr_bg = if p.dark { p.bubble_in } else { p.card };
                                                                            if tr.status == translator::STATUS_LOADING {
                                                                                let tr_load_txt = theme::tr(zh, "Translating…", "正在翻译…");
                                                                                let tlw = bubble_width(tr_load_txt, 12.5) + 12.0;
                                                                                let _ = bc.child(bp2, kgpui::div(21700000 + i).w(dp(if tlw > limit { limit } else { tlw }, dpi))
                                                                                    .padding(dp(12, dpi), dp(8, dpi)).rounded(dp(10, dpi))
                                                                                    .bg(kgpui::rgba(tr_bg)).outline(kgpui::rgba(p.line), dp(1, dpi))
                                                                                    .text_left().foreground(p.muted, dp(12.5, dpi)), tr_load_txt);
                                                                            } else if tr.status == translator::STATUS_READY && tr.translated.len > 0 {
                                                                                let attr_txt = if tr.provider == translator::PROVIDER_ZHIPU {
                                                                                    theme::tr(zh, "Translated by Zhipu GLM-4-Flash", "由智谱 GLM-4-Flash 提供翻译支持")
                                                                                } else {
                                                                                    theme::tr(zh, "Translated automatically", "由免费翻译引擎提供支持")
                                                                                };
                                                                                let tr_f = 13.5 * fsc;
                                                                                let tw_body = bubble_width(tr.translated[..], tr_f);
                                                                                let tw_foot = bubble_width(attr_txt, 11.0) + 66.0;
                                                                                let raw_tw = if tw_body > tw_foot { tw_body } else { tw_foot };
                                                                                let card_w = if raw_tw > limit { limit } else { raw_tw };
                                                                                let _ = bc.container(bp2, kgpui::div(21700000 + i).w(dp(card_w, dpi))
                                                                                    .column(dp(6, dpi)).padding(dp(12, dpi), dp(9, dpi)).rounded(dp(10, dpi))
                                                                                    .bg(kgpui::rgba(tr_bg)).outline(kgpui::rgba(p.line), dp(1, dpi)), "TranslateCard") { trc, trcp =>
                                                                                    var tr_body_el = kgpui::div(21750000 + i).w_full().min_h(dp(20, dpi)).text_left().whitespace_normal()
                                                                                        .foreground(p.ink, dp(tr_f, dpi));
                                                                                    if !rtl && message::has_rtl_script(tr.translated[..]) {
                                                                                        tr_body_el = tr_body_el.text_right();
                                                                                        tr_body_el.style.rtl = true;
                                                                                    }
                                                                                    let _ = trc.child(trcp, tr_body_el, tr.translated[..]);
                                                                                    let _ = trc.container(trcp, kgpui::div(21780000 + i).row(dp(5, dpi)).items_center().w_full().h(dp(18, dpi)), "TranslateFoot") { trf, trfp =>
                                                                                        let _ = trf.child(trfp, kgpui::div(21782000 + i).w(dp(13, dpi)).h(dp(13, dpi)).flex_none(), "");
                                                                                        let _ = trf.child(trfp, kgpui::div(21785000 + i).flex_1().h(dp(16, dpi)).text_left().truncate()
                                                                                            .foreground(p.faint, dp(11, dpi)), attr_txt);
                                                                                        let _ = trf.child(trfp, paint_ghost(kgpui::div(21790000 + i).h(dp(18, dpi)).px(dp(5, dpi))
                                                                                            .rounded(dp(4, dpi)), p.hover, p.chip)
                                                                                            .foreground(p.faint, dp(11, dpi)).on_click(ACT_MSG_TRANSLATE_BASE + i),
                                                                                            theme::tr(zh, "Hide", "收起"));
                                                                                    };
                                                                                };
                                                                            } else if tr.status == translator::STATUS_FAILED {
                                                                                let err_lbl: u8[>..] = if tr.err.len > 0 && find(tr.err[..], "Key") >= 0 {
                                                                                    str(theme::tr(zh, "Invalid Zhipu API Key · Retry", "智谱 API Key 无效 · 点击重试"))
                                                                                } else {
                                                                                    str(theme::tr(zh, "Translation failed · Click to retry", "翻译失败 · 点击重试"))
                                                                                };
                                                                                let efw = bubble_width(err_lbl[..], 12.0) + 12.0;
                                                                                let _ = bc.child(bp2, kgpui::div(21700000 + i).w(dp(if efw > limit { limit } else { efw }, dpi))
                                                                                    .padding(dp(12, dpi), dp(8, dpi)).rounded(dp(10, dpi))
                                                                                    .bg(kgpui::rgba(tr_bg)).hover(kgpui::rgba(p.hover)).outline(kgpui::rgba(p.line), dp(1, dpi))
                                                                                    .text_left().foreground(p.muted, dp(12, dpi)).on_click(ACT_MSG_TRANSLATE_BASE + i), err_lbl[..]);
                                                                            }
                                                                        }
                                                                    }
                                                                    if m.msg_type[..] == message::MSG_TEXT && !m.is_recalled {
                                                                        var us: i64 = 0; var ue: i64 = 0;
                                                                        if first_url_span(m.text[..], us, ue) {
                                                                            let link_u = m.text[us..ue];
                                                                            let lp_idx = chat_state::find_link_preview(st, link_u);
                                                                            let lcap = if limit < 328.0 { limit } else { 328.0 };
                                                                            let card_bg = if p.dark { theme::hex(0x1d1f27) } else { p.card };
                                                                            if lp_idx >= 0 && st.link_previews[lp_idx].status == link_preview::STATUS_READY {
                                                                                let lp = st.link_previews[lp_idx];
                                                                                let has_desc = lp.desc.len > 0;
                                                                                let has_thumb = lp.image_path.len > 0;
                                                                                let site_lbl = if lp.site_name.len > 0 { lp.site_name[..] } else if lp.domain.len > 0 { lp.domain[..] } else { link_u };
                                                                                let _ = bc.container(bp2, kgpui::div(21000000 + i).w(dp(lcap, dpi))
                                                                                    .row(dp(10, dpi)).items_center().px(dp(12, dpi)).py(dp(10, dpi))
                                                                                    .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).hover(kgpui::rgba(p.hover))
                                                                                    .outline(kgpui::rgba(p.line), dp(1, dpi)).on_click(ACT_OPEN_LINK_BASE + i), "LinkPreviewCard") { lpc, lpcp =>
                                                                                    let _ = lpc.container(lpcp, kgpui::div(21200000 + i).column(dp(3, dpi)).flex_1().min_w(0.0), "LinkPreviewCopy") { lpt, lptp =>
                                                                                        let _ = lpt.child(lptp, kgpui::div(21300000 + i).w_full().h(dp(16, dpi)).text_left().truncate()
                                                                                            .foreground(p.faint, dp(11, dpi)), str("↗ ", site_lbl));
                                                                                        let _ = lpt.child(lptp, kgpui::div(21400000 + i).w_full().text_left().whitespace_normal().line_clamp(2)
                                                                                            .foreground(p.strong, dp(13, dpi)).font_weight(600), lp.title[..]);
                                                                                        if has_desc {
                                                                                            let _ = lpt.child(lptp, kgpui::div(21450000 + i).w_full().text_left().whitespace_normal().line_clamp(2)
                                                                                                .foreground(p.muted, dp(11.5, dpi)), lp.desc[..]);
                                                                                        }
                                                                                    };
                                                                                    if has_thumb {
                                                                                        let _ = lpc.child(lpcp, kgpui::div(21500000 + i).w(dp(60, dpi)).h(dp(60, dpi))
                                                                                            .flex_none().rounded(dp(6, dpi)).bg(kgpui::rgba(p.tray)), "");
                                                                                    }
                                                                                };
                                                                            } else if lp_idx >= 0 && st.link_previews[lp_idx].status == link_preview::STATUS_LOADING {
                                                                                let lp = st.link_previews[lp_idx];
                                                                                let dom_lbl = if lp.domain.len > 0 { lp.domain[..] } else { link_u };
                                                                                let load_w = if limit < 264.0 { limit } else { 264.0 };
                                                                                let _ = bc.container(bp2, kgpui::div(21000000 + i).w(dp(load_w, dpi))
                                                                                    .row(dp(9, dpi)).items_center().px(dp(11, dpi)).py(dp(8, dpi))
                                                                                    .rounded(dp(10, dpi)).bg(kgpui::rgba(card_bg)).hover(kgpui::rgba(p.hover))
                                                                                    .outline(kgpui::rgba(p.line), dp(1, dpi)).on_click(ACT_OPEN_LINK_BASE + i), "LinkPreviewLoading") { lpc, lpcp =>
                                                                                    let _ = lpc.container(lpcp, kgpui::div(21200000 + i).column(dp(2, dpi)).flex_1().min_w(0.0), "LinkLoadCopy") { lpt, lptp =>
                                                                                        let _ = lpt.child(lptp, kgpui::div(21300000 + i).w_full().h(dp(15, dpi)).text_left().truncate()
                                                                                            .foreground(p.faint, dp(11, dpi)), str("↗ ", dom_lbl));
                                                                                        let _ = lpt.child(lptp, kgpui::div(21400000 + i).w_full().h(dp(16, dpi)).text_left().truncate()
                                                                                            .foreground(p.muted, dp(11.5, dpi)), theme::tr(zh, "Loading preview…", "正在加载网页预览…"));
                                                                                    };
                                                                                };
                                                                            } else {
                                                                                let ltxt: u8[>..] = str("↗  ", link_u);
                                                                                let lw = bubble_width(ltxt[..], 11.5);
                                                                                let pcap = if limit < 308.0 { limit } else { 308.0 };
                                                                                let _ = bc.child(bp2, kgpui::div(21000000 + i).h(dp(24, dpi))
                                                                                    .w(dp(if lw > pcap { pcap } else { lw }, dpi)).px(dp(9, dpi))
                                                                                    .rounded(dp(6, dpi)).bg(kgpui::rgba(p.tray)).hover(kgpui::rgba(p.hover))
                                                                                    .outline(kgpui::rgba(p.line), dp(1, dpi)).truncate().text_left()
                                                                                    .foreground(theme::accent_ink(st.accent, p.dark), dp(11.5, dpi)).on_click(ACT_OPEN_LINK_BASE + i),
                                                                                    ltxt[..]);
                                                                            }
                                                                        }
                                                                    }
                                                                    var r_total: i64 = 0;
                                                                    var maybe_react = false;
                                                                    if st.reactions.len > 0 && m.msg_id.len > 0 {
                                                                        var mh: u64 = 14695981039346656037;
                                                                        for mb in m.msg_id[..] { mh = (mh ^ mb) * 1099511628211; }
                                                                        let mwi = ((mh >> 6) & 3) as i64;
                                                                        maybe_react = (react_bloom[mwi] & ((1 as u64) << (mh & 63))) != 0;
                                                                    }
                                                                    if maybe_react {
                                                                        var rkeys: u8[..32][>..] = [];
                                                                        var rcnts: i64[>..]      = [];
                                                                        var rmine: bool[>..]     = [];
                                                                        collect_msg_reactions(st, m.msg_id[..], rkeys, rcnts, rmine);
                                                                        for rc in rcnts { r_total += rc; }
                                                                        if rkeys.len > 0 {
                                                                            let _ = bc.container(bp2, kgpui::div(base + 2).row(dp(5, dpi)).items_center().h(dp(24, dpi)), "ReactionBar") { rb2, rbp2 =>
                                                                                let show_r = if rkeys.len > 8 { 8 } else { rkeys.len };
                                                                                for slot in show_r {
                                                                                    let kc = rcnts[slot];
                                                                                    let key = rkeys[slot][..];
                                                                                    let reacted = rmine[slot];
                                                                                    let r_kick = motion::sample_reaction_kick(m.msg_id[..], key);
                                                                                    let r_base = if reacted { mix_color(p.primary, p.card, 0.84) } else { p.tray };
                                                                                    let r_bg = if r_kick > 0.01 { mix_color(r_base, p.primary, r_kick * 0.30) } else { r_base };
                                                                                    let r_rim = if reacted { mix_color(p.primary, r_bg, if st.dark { 0.30 } else { 0.38 }) } else { p.line };
                                                                                    let _ = rb2.child(rbp2, paint_tone(kgpui::div(23000000 + i * 16 + slot).row(0).items_center().justify_center().min_w(dp(44, dpi)).px(dp(8, dpi)).h(dp(24, dpi)).rounded_full(),
                                                                                        23000000 + i * 16 + slot, r_bg, p.hover, p.chip)
                                                                                        .outline(kgpui::rgba(r_rim), dp(if r_kick > 0.25 { 1.5 } else { 1.0 }, dpi))
                                                                                        .foreground(if reacted { theme::accent_ink(st.accent, p.dark) } else { p.ink }, dp(11, dpi))
                                                                                        .font_weight(if reacted { 600 } else { 400 })
                                                                                        .on_click(ACT_REACT_PILL_BASE + i * 16 + slot), str(reaction_glyph(key), " ", kc));
                                                                                }
                                                                                let _ = rb2.child(rbp2, paint_tone(kgpui::div(23550000 + i).row(0).items_center().justify_center().w(dp(24, dpi)).h(dp(22, dpi)).rounded_full(),
                                                                                    23550000 + i, p.tray, p.hover, p.chip)
                                                                                    .outline(kgpui::rgba(p.line), dp(1, dpi)).foreground(p.muted, dp(12, dpi)).font_weight(500)
                                                                                    .on_click(ACT_REACT_MORE_BASE + i), "+", theme::tr(zh, "Add reaction", "添加表情回应"));
                                                                                if r_total >= 1 {
                                                                                    let _ = rb2.child(rbp2, paint_tone(kgpui::div(23500000 + i).row(0).items_center().justify_center().h(dp(22, dpi)).px(dp(8, dpi)).rounded_full(),
                                                                                        23500000 + i, p.tray, p.hover, p.chip)
                                                                                        .outline(kgpui::rgba(p.line), dp(1, dpi)).foreground(p.muted, dp(10.5, dpi))
                                                                                        .on_click(ACT_REACT_DETAIL_BASE + i * 4), theme::tr(zh, "Who", "详情"));
                                                                                }
                                                                            };
                                                                        }
                                                                    }
                                                                    if m.is_send && m.msg_id.len == 0 {
                                                                        if m.rejected || m.uncertain {
                                                                            let _ = bc.container(bp2, kgpui::div(base + 13).row(dp(6, dpi)).items_center().h(dp(20, dpi)), "SendFailedRow") { sfr, sfp =>
                                                                                let _ = sfr.child(sfp, kgpui::div(22500000 + i).w(dp(72, dpi)).h(dp(18, dpi)).text_right().foreground(p.danger, dp(11, dpi)),
                                                                                    if m.uncertain { theme::tr(zh, "Queued", "待发送") } else { theme::tr(zh, "Failed", "发送失败") });
                                                                                let _ = sfr.child(sfp, btn_quiet(22000000 + i, ACT_RETRY_MSG_BASE + i, false, 44, p, dpi).h(dp(18, dpi)).foreground(theme::accent_ink(st.accent, p.dark), dp(11, dpi)),
                                                                                    theme::tr(zh, "Retry", "重试"));
                                                                                if m.rejected && m.file_name.len == 0 {
                                                                                    let _ = sfr.child(sfp, btn_quiet(22600000 + i, ACT_RESTORE_BASE + i, false, 58, p, dpi).h(dp(18, dpi)).foreground(p.muted, dp(11, dpi)),
                                                                                        theme::tr(zh, "Restore", "恢复草稿"));
                                                                                }
                                                                            };
                                                                        } else {
                                                                            let _ = bc.child(bp2, kgpui::div(base + 13).w(dp(80, dpi)).h(dp(16, dpi)).text_right()
                                                                                .foreground(p.faint, dp(11, dpi)), theme::tr(zh, "Sending…", "发送中…"));
                                                                        }
                                                                    } else if m.is_send && m.msg_id.len > 0 && (!next_same || r_total > 0) {
                                                                        var tshort: u8[>..] = [];
                                                                        chat_state::format_time_short(m.msg_time, tshort);
                                                                        if m.channel_type == 2 {
                                                                            let all_read = m.member_count > 1 && m.read_count >= m.member_count - 1;
                                                                            let _ = bc.container(bp2, kgpui::div(24000000 + i).row(dp(3, dpi)).items_center().h(dp(18, dpi)).px(dp(4, dpi))
                                                                                .rounded(dp(4, dpi)).hover(kgpui::rgba(p.hover)).on_click(ACT_READ_DETAIL_BASE + i), "GrpReadMeta") { grm, grp =>
                                                                                if all_read {
                                                                                    let _ = grm.child(grp, kgpui::div(24050000 + i).h(dp(16, dpi)).foreground(p.faint, dp(10.5, dpi)), str(tshort[..], " ·"));
                                                                                    let _ = grm.child(grp, kgpui::div(24070000 + i).w(dp(12, dpi)).h(dp(12, dpi)).flex_none(), "");
                                                                                    let _ = grm.child(grp, kgpui::div(24065000 + i).h(dp(16, dpi)).foreground(p.faint, dp(10.5, dpi)), theme::tr(zh, "All read", "全部已读"));
                                                                                } else {
                                                                                    let status_part: u8[>..] = if m.read_count > 0 { str(tshort[..], " · ", theme::tr(zh, "Read ", "已读 "), m.read_count, if m.member_count > 1 { str("/", m.member_count - 1) } else { str("") }) }
                                                                                        else { str(tshort[..], " · ", theme::tr(zh, "Unread", "未读")) };
                                                                                    let _ = grm.child(grp, kgpui::div(24050000 + i).h(dp(16, dpi)).foreground(p.faint, dp(10.5, dpi)), status_part[..]);
                                                                                    let _ = grm.child(grp, kgpui::div(24060000 + i).h(dp(16, dpi))
                                                                                        .foreground(theme::accent_ink(st.accent, p.dark), dp(10.5, dpi)).font_weight(500), theme::tr(zh, "· View ›", "· 查看 ›"));
                                                                                }
                                                                            };
                                                                        } else {
                                                                            let meta_fg = if m.is_read { theme::accent_ink(st.accent, p.dark) } else { p.faint };
                                                                            let _ = bc.container(bp2, kgpui::div(24000000 + i).row(dp(3, dpi)).items_center().h(dp(16, dpi)), "ReadMeta") { rm, rmp =>
                                                                                let _ = rm.child(rmp, kgpui::div(24050000 + i).h(dp(16, dpi)).foreground(meta_fg, dp(10.5, dpi)), str(tshort[..], " ·"));
                                                                                let _ = rm.child(rmp, kgpui::div(24070000 + i).w(dp(12, dpi)).h(dp(12, dpi)).flex_none(), "");
                                                                                let _ = rm.child(rmp, kgpui::div(24065000 + i).h(dp(16, dpi)).foreground(meta_fg, dp(10.5, dpi)),
                                                                                    if m.is_read { theme::tr(zh, "Read", "已读") } else { theme::tr(zh, "Sent", "已送达") });
                                                                            };
                                                                        }
                                                                    } else if !m.is_send && m.msg_time > 0 && (!next_same || r_total > 0) {
                                                                        var tshort: u8[>..] = [];
                                                                        chat_state::format_time_short(m.msg_time, tshort);
                                                                        let _ = bc.child(bp2, kgpui::div(24000000 + i).h(dp(16, dpi)).text_left()
                                                                            .foreground(p.faint, dp(10.5, dpi)), tshort[..]);
                                                                    }
                                                                };
                                                            };
                                                        };
                                                        if !m.is_send && unread_div_target > 0 {
                                                            unread_seen += 1;
                                                            if unread_seen == unread_div_target {
                                                                let _ = ml.container(mlp, kgpui::div(230999).row(dp(8, dpi)).items_center().justify_center().w_full().h(dp(22, dpi)).flex_none(), "UnreadDivider") { ud, udp =>
                                                                    let _ = ud.child(udp, kgpui::div(230997).flex_1().h(dp(1, dpi)).bg(kgpui::rgba(p.primary, 0.4)), "");
                                                                    let _ = ud.child(udp, kgpui::div(230998).h(dp(18, dpi)).px(dp(8, dpi)).foreground(theme::accent_ink(st.accent, p.dark), dp(11, dpi)),
                                                                        theme::tr(zh, "New messages", "以下为新消息"));
                                                                    let _ = ud.child(udp, kgpui::div(230996).flex_1().h(dp(1, dpi)).bg(kgpui::rgba(p.primary, 0.4)), "");
                                                                };
                                                            }
                                                        }
                                                    }
                                                    if newer > 0 {
                                                        var first: u8[>..] = [];
                                                        chat_state::format_chat_time(newer, now, zh, false, first);
                                                        let _ = ml.container(mlp, kgpui::div(231).row(0).justify_center().items_center().w_full().h(dp(22, dpi)).flex_none(), "FirstTimePill") { ft, ftp =>
                                                            let _ = ft.child(ftp, kgpui::div(2310).h(dp(18, dpi)).px(dp(8, dpi))
                                                                .foreground(p.faint, dp(11, dpi)), first[..]);
                                                        };
                                                    }
                                                    if !st.context_open && (st.history_busy || st.history_before > 0) {
                                                        if st.history_busy {
                                                            if !st.reduced_motion { motion::engine.animating = true; }
                                                            let sk_cnt:  i64     = if total_win == 0 { 5 } else { 2 };
                                                            let sk_send: bool[5] = [false, true, false, true, false];
                                                            let sk_w:    f32[5]  = [240.0, 176.0, 272.0, 198.0, 214.0];
                                                            let sk_2l:   bool[5] = [true, false, true, false, true];
                                                            let sk_base = p.tray;
                                                            let sk_out = p.chip;
                                                            let sk_bar = p.hover;
                                                            let sk_obar = p.line_strong;
                                                            for sk_i in sk_cnt {
                                                                // Reverse flow: index 0 renders lowest, sk_cnt-1 highest
                                                                let phase_ms: i64 = if st.reduced_motion { 350 } else { ((now + sk_i * 140) % 1400) };
                                                                let half_ms:  i64 = if phase_ms <= 700 { phase_ms } else { 1400 - phase_ms };
                                                                let sk_op:    f32 = if st.reduced_motion { 0.72 } else { 0.48 + 0.44 * ((half_ms as f32) / 700.0) };
                                                                let is_s = sk_send[sk_i];
                                                                let bw_sk = sk_w[sk_i];
                                                                let two_l = sk_2l[sk_i];
                                                                let bh_sk: f32 = if two_l { 56.0 } else { 38.0 };
                                                                let bid = 23200 + sk_i * 16;
                                                                let _ = ml.container(mlp, kgpui::div(bid).row(dp(12, dpi)).items_start().w_full().flex_none().pt(dp(10, dpi)).pb(dp(4, dpi)).opacity(sk_op), "ChatSkeletonRow") { sr, srp =>
                                                                    if is_s { let _ = sr.child(srp, kgpui::div(bid + 1).flex_1(), ""); }
                                                                    if !is_s {
                                                                        let _ = sr.child(srp, kgpui::div(bid + 2).w(dp(36, dpi)).h(dp(36, dpi)).flex_none().rounded(dp(8, dpi)).bg(kgpui::rgba(sk_base)), "");
                                                                    }
                                                                    let _ = sr.container(srp, kgpui::div(bid + 3).column(dp(8, dpi)).justify_center().w(dp(bw_sk, dpi)).h(dp(bh_sk, dpi)).px(dp(12, dpi)).rounded(dp(10, dpi))
                                                                        .bg(kgpui::rgba(if is_s { sk_out } else { sk_base })), "ChatSkeletonBub") { sb, sbp =>
                                                                        let _ = sb.child(sbp, kgpui::div(bid + 4).w_full().h(dp(11, dpi)).rounded(dp(5, dpi)).bg(kgpui::rgba(if is_s { sk_obar } else { sk_bar })), "");
                                                                        if two_l {
                                                                            let _ = sb.child(sbp, kgpui::div(bid + 5).w(dp(bw_sk * 0.62, dpi)).h(dp(11, dpi)).rounded(dp(5, dpi)).bg(kgpui::rgba(if is_s { sk_obar } else { sk_bar })), "");
                                                                        }
                                                                    };
                                                                    if is_s {
                                                                        let _ = sr.child(srp, kgpui::div(bid + 6).w(dp(36, dpi)).h(dp(36, dpi)).flex_none().rounded(dp(8, dpi)).bg(kgpui::rgba(sk_base)), "");
                                                                    }
                                                                };
                                                            }
                                                        } else {
                                                            let link = kgpui::div(232).w_full().h(dp(30, dpi)).flex_none().foreground(p.muted, dp(13, dpi));
                                                            let _ = ml.child(mlp, link.on_click(ACT_HISTORY), theme::tr(zh, "Load earlier messages", "加载更早的消息"));
                                                        }
                                                    }
                                                };
                                            }

                                            {
                                                let mb_a = motion::follow_transition(motion::engine.multi_bar, st.multi_select, motion::OMEGA_SNAPPY, motion::OMEGA_FAST);
                                                if st.multi_select {
                                                    let _ = cs.container(csp, kgpui::div(2390).row(dp(8, dpi)).items_center().h(dp(56, dpi)).w_full().px(dp(16, dpi))
                                                        .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.line), dp(1, dpi)).opacity(mb_a), "MultiSelectBar") { msb, msp =>
                                                        let _ = msb.child(msp, paint_tone(kgpui::div(2395).h(dp(30, dpi)).px(dp(10, dpi)).flex_none().rounded(dp(8, dpi)), 2395, p.tray, p.hover, p.chip)
                                                            .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).foreground(p.ink, dp(12.5, dpi)).font_weight(500).on_click(ACT_MULTI_EXIT), theme::tr(zh, "Cancel", "取消"));
                                                        let _ = msb.child(msp, kgpui::div(2391).flex_1().h(dp(22, dpi)).text_left().truncate().foreground(p.strong, dp(13, dpi)).font_weight(600),
                                                            str(theme::tr(zh, "Selected ", "已选择 "), st.selected_mids.len, theme::tr(zh, " messages", " 条消息")));
                                                        icon_btn(msb, msp, btn_w(2392, ACT_MULTI_MERGE_FWD, true, 108, p, dpi).h(dp(32, dpi)).rounded(dp(8, dpi)),
                                                            911, IC_TINT_WHITE, 30, theme::tr(zh, "Merge fwd", "合并转发"), p.on_primary, 12.5, 13.0, 500, dpi);
                                                        icon_btn(msb, msp, btn_w(2393, ACT_MULTI_FWD_ONE, false, 94, p, dpi).h(dp(32, dpi)).rounded(dp(8, dpi)),
                                                            911, IC_TINT_INK, 31, theme::tr(zh, "Forward", "逐条转发"), p.ink, 12.5, 13.0, 500, dpi);
                                                        let mdel_el = paint_tone(kgpui::div(2394).w(dp(74, dpi)).h(dp(32, dpi)).rounded(dp(8, dpi)), 2394, p.tray, p.hover, p.chip)
                                                            .outline(kgpui::rgba(p.danger, 0.35), dp(1, dpi)).on_click(ACT_MULTI_DEL);
                                                        icon_btn(msb, msp, mdel_el, 908, IC_TINT_DANGER, 32, theme::tr(zh, "Delete", "删除"), p.danger, 12.5, 13.0, 500, dpi);
                                                    };
                                                } else {
                                                    let want_reply = st.has_reply || st.has_editing;
                                                    let rb_a = motion::follow_transition(motion::engine.reply_bar, want_reply, motion::OMEGA_SNAPPY, motion::OMEGA_FAST);
                                                    if want_reply {
                                                        let _ = cs.container(csp,
                                                            kgpui::div(238).row(dp(8, dpi)).items_center().h(dp(34, dpi)).w_full().px(dp(16, dpi))
                                                                .overflow_hidden().bg(kgpui::rgba(p.tray)).opacity(if rb_a < 0.25 { 0.25 } else { rb_a }),
                                                            "ReplyBar") { rb, rbp =>
                                                            var clean_rb: u8[>..] = [];
                                                            message::single_line_preview(st.reply_preview[..], clean_rb, 180);
                                                            let rbar_txt: u8[>..] = if st.has_editing { str(theme::tr(zh, "Editing message", "正在编辑消息")) }
                                                                else { str(theme::tr(zh, "Replying to: ", "正在回复："), if clean_rb.len > 0 { clean_rb[..] } else { st.reply_preview[..] }) };
                                                            icon_box(rb, rbp, if st.has_editing { 913 } else { 910 }, IC_TINT_ACCENT, 40, 13.5, dpi);
                                                            let _ = rb.child(rbp,
                                                                kgpui::div(2381).flex_1().h(dp(20, dpi)).text_left().truncate().overflow_hidden().foreground(p.ink, dp(12, dpi)),
                                                                rbar_txt[..]);
                                                            let _ = rb.child(rbp, paint_tone(kgpui::div(2382).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi)), 2382, p.tray, p.hover, p.chip)
                                                                .on_click(ACT_CANCEL_REPLY), "");
                                                        };
                                                    }

                                                    if (st.draft_upload_id > 0 || (st.attachment_sending && !st.choosing_avatar)) && st.att_upload_total > 0 &&
                                                       st.att_upload_target[..] == st.active_target[..] && st.att_upload_channel == st.active_ch_type {
                                                        let up_pct = if st.att_upload_pct < 2 { 2 } else if st.att_upload_pct > 100 { 100 } else { st.att_upload_pct };
                                                        var up_meta: u8[>..] = [];
                                                        format(up_meta, up_pct, "%");
                                                        if st.att_upload_total > 0 {
                                                            var s_sent: u8[>..] = [];
                                                            var s_tot:  u8[>..] = [];
                                                            format_bytes_short(st.att_upload_sent, s_sent);
                                                            format_bytes_short(st.att_upload_total, s_tot);
                                                            up_meta.append(" · ");
                                                            up_meta.append(s_sent[..]);
                                                            up_meta.append(" / ");
                                                            up_meta.append(s_tot[..]);
                                                        }
                                                        if st.att_upload_bps > 0 {
                                                            var s_spd: u8[>..] = [];
                                                            format_bytes_short(st.att_upload_bps, s_spd);
                                                            up_meta.append(" · ");
                                                            up_meta.append(s_spd[..]);
                                                            up_meta.append("/s");
                                                        }
                                                        let up_track_w: f32 = if available > 48.0 { available - 32.0 } else { 180.0 };
                                                        let up_fill_w:  f32 = up_track_w * (up_pct / 100.0);
                                                        let _ = cs.container(csp, kgpui::div(24950).column(dp(5, dpi)).justify_center()
                                                            .padding(dp(16, dpi), dp(7, dpi)).h(dp(40, dpi)).w_full().flex_none()
                                                            .bg(kgpui::rgba(p.tray)), "UploadProgressBar") { upb, upbp =>
                                                            let _ = upb.container(upbp, kgpui::div(24951).row(dp(8, dpi)).items_center().h(dp(16, dpi)).w_full(), "UploadProgHead") { uh, uhp =>
                                                                let _ = uh.child(uhp, kgpui::div(24952).flex_1().h(dp(16, dpi)).text_left().truncate()
                                                                    .foreground(p.ink, dp(11.5, dpi)).font_weight(500),
                                                                    str(theme::tr(zh, "Sending ", "正在发送 "), st.att_upload_name[..]));
                                                                let _ = uh.child(uhp, kgpui::div(24953).h(dp(16, dpi)).flex_none().text_right()
                                                                    .foreground(p.muted, dp(11, dpi)).font_mono(), up_meta[..]);
                                                            };
                                                            let _ = upb.container(upbp, kgpui::div(24954).relative().w(dp(up_track_w, dpi)).h(dp(4, dpi)).rounded_full().overflow_hidden()
                                                                .bg(kgpui::rgba(p.line_strong)), "UploadProgTrack") { ut, utp =>
                                                                let _ = ut.child(utp, kgpui::div(24955).absolute().left(0).top(0)
                                                                    .w(dp(up_fill_w, dpi)).h(dp(4, dpi)).rounded_full()
                                                                    .bg(kgpui::rgba(p.primary)), "");
                                                            };
                                                        };
                                                    }

                                                    let focused = active_field == FLD_COMPOSER && st.window_focused && st.modal == chat_state::MODAL_NONE;
                                                    let speech = chat_state::current_speech_limit(st, ws_client::now_ms());
                                                    let muted_locked = speech != 0;
                                                    let tr_bar_open = st.draft_tr_open && !muted_locked;
                                                    let tr_ready = tr_bar_open && st.draft_tr_status == translator::STATUS_READY && st.draft_tr_text.len > 0;
                                                    if tr_bar_open {
                                                        let tr_card_bg = if st.dark { theme::hex(0x1b1c22) } else { theme::hex(0xf8f9fb) };
                                                        let tr_seg_track = if st.dark { theme::hex(0x14151a) } else { theme::hex(0xedeff4) };
                                                        let tr_seg_act = if st.dark { theme::hex(0x2c2e38) } else { theme::hex(0xffffff) };
                                                        let tr_loading = st.draft_tr_status == translator::STATUS_LOADING;
                                                        let tr_failed = st.draft_tr_status == translator::STATUS_FAILED;
                                                        let pill_on = mix_color(p.primary, tr_card_bg, if st.dark { 0.78 } else { 0.88 });
                                                        let pill_ink = theme::accent_ink(st.accent, p.dark);
                                                        let _ = cs.container(csp, kgpui::div(23849).column(0).w_full().flex_none()
                                                            .px(dp(8, dpi)).pt(dp(8, dpi)), "DraftTrWrap") { dtw, dtwp =>
                                                            let _ = dtw.container(dtwp, kgpui::div(2385).column(0).w_full().flex_none()
                                                                .rounded(dp(10, dpi)).overflow_hidden().bg(kgpui::rgba(tr_card_bg))
                                                                .outline(kgpui::rgba(p.line), dp(1, dpi)), "DraftTranslateBar") { dtb, dtbp =>
                                                                let _ = dtb.container(dtbp, kgpui::div(23851).row(dp(6, dpi)).items_center().h(dp(34, dpi)).w_full()
                                                                    .px(dp(10, dpi)), "DraftTrHead") { dth, dthp =>
                                                                    let _ = dth.child(dthp, kgpui::div(238501).w(dp(16, dpi)).h(dp(16, dpi)).flex_none(), "");
                                                                    let en_sel = st.draft_tr_target == translator::TARGET_EN;
                                                                    let zh_sel = st.draft_tr_target == translator::TARGET_ZH;
                                                                    let fa_sel = st.draft_tr_target == translator::TARGET_FA;
                                                                    let _ = dth.container(dthp, kgpui::div(238502).row(dp(2, dpi)).items_center().h(dp(24, dpi))
                                                                        .padding(dp(2, dpi), dp(2, dpi)).rounded(dp(7, dpi)).flex_none()
                                                                        .bg(kgpui::rgba(tr_seg_track)), "DraftLangSeg") { seg, sp =>
                                                                        let _ = seg.child(sp, if en_sel {
                                                                            kgpui::div(23852).h(dp(20, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(5, dpi))
                                                                                .bg(kgpui::rgba(tr_seg_act)).foreground(p.strong, dp(11.5, dpi))
                                                                                .font_weight(600).on_click(ACT_DRAFT_TR_EN)
                                                                        } else {
                                                                            paint_ghost(kgpui::div(23852).h(dp(20, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(5, dpi)),
                                                                                p.hover, p.chip).foreground(p.muted, dp(11.5, dpi)).on_click(ACT_DRAFT_TR_EN)
                                                                        }, "English");
                                                                        let _ = seg.child(sp, if zh_sel {
                                                                            kgpui::div(23853).h(dp(20, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(5, dpi))
                                                                                .bg(kgpui::rgba(tr_seg_act)).foreground(p.strong, dp(11.5, dpi))
                                                                                .font_weight(600).on_click(ACT_DRAFT_TR_ZH)
                                                                        } else {
                                                                            paint_ghost(kgpui::div(23853).h(dp(20, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(5, dpi)),
                                                                                p.hover, p.chip).foreground(p.muted, dp(11.5, dpi)).on_click(ACT_DRAFT_TR_ZH)
                                                                        }, "中文");
                                                                        let _ = seg.child(sp, if fa_sel {
                                                                            kgpui::div(23854).h(dp(20, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(5, dpi))
                                                                                .bg(kgpui::rgba(tr_seg_act)).foreground(p.strong, dp(11.5, dpi))
                                                                                .font_weight(600).on_click(ACT_DRAFT_TR_FA)
                                                                        } else {
                                                                            paint_ghost(kgpui::div(23854).h(dp(20, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(5, dpi)),
                                                                                p.hover, p.chip).foreground(p.muted, dp(11.5, dpi)).on_click(ACT_DRAFT_TR_FA)
                                                                        }, "فارسی");
                                                                    };
                                                                    let _ = dth.child(dthp, if st.draft_tr_bilingual {
                                                                        paint_tone(kgpui::div(23855).h(dp(22, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(6, dpi)),
                                                                            23855, pill_on, p.hover, p.chip)
                                                                            .foreground(pill_ink, dp(11.5, dpi)).font_weight(600).on_click(ACT_DRAFT_TR_BI)
                                                                    } else {
                                                                        paint_ghost(kgpui::div(23855).h(dp(22, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(6, dpi)),
                                                                            p.hover, p.chip).foreground(p.faint, dp(11.5, dpi)).on_click(ACT_DRAFT_TR_BI)
                                                                    }, theme::tr(zh, "Bilingual", "双语"));
                                                                    let _ = dth.child(dthp, kgpui::div(23850).flex_1(), "");
                                                                    if tr_ready {
                                                                        let rep_el = paint_ghost(kgpui::div(23857).h(dp(24, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(6, dpi)),
                                                                            p.hover, p.chip).on_click(ACT_DRAFT_TR_REPLACE);
                                                                        icon_btn(dth, dthp, rep_el, 929, IC_TINT_MUTED, 50,
                                                                            theme::tr(zh, "Replace", "替换"), p.muted, 12.0, 12.0, 500, dpi);
                                                                        let snd_el = paint_tone(kgpui::div(23858).h(dp(24, dpi)).px(dp(10, dpi)).flex_none().rounded(dp(7, dpi)),
                                                                            23858, blue, p.primary_hover, p.primary_pressed).on_click(ACT_DRAFT_TR_SEND);
                                                                        icon_btn(dth, dthp, snd_el, 928, IC_TINT_WHITE, 51,
                                                                            theme::tr(zh, "Send translated", "发送译文"), p.on_primary, 12.0, 12.0, 500, dpi);
                                                                    } else if tr_failed {
                                                                        let retry_act = if st.draft_tr_target == translator::TARGET_FA { ACT_DRAFT_TR_FA }
                                                                            else if st.draft_tr_target == translator::TARGET_ZH { ACT_DRAFT_TR_ZH }
                                                                            else { ACT_DRAFT_TR_EN };
                                                                        let _ = dth.child(dthp, paint_ghost(kgpui::div(23858).h(dp(24, dpi)).px(dp(8, dpi)).flex_none().rounded(dp(6, dpi)),
                                                                            p.hover, p.chip).foreground(p.danger, dp(12, dpi)).font_weight(500).on_click(retry_act),
                                                                            theme::tr(zh, "Retry", "重试"));
                                                                    }
                                                                    let _ = dth.child(dthp, paint_ghost(kgpui::div(23859).w(dp(22, dpi)).h(dp(22, dpi)).flex_none().rounded_full(),
                                                                        p.hover, p.chip).on_click(ACT_DRAFT_TR_CLOSE), "", theme::tr(zh, "Close (Esc)", "关闭 (Esc)"));
                                                                };
                                                                let _ = dtb.child(dtbp, kgpui::div(238503).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line, 0.55)), "");
                                                                var preview_txt: u8[>..] = [];
                                                                if tr_loading {
                                                                    preview_txt.append(theme::tr(zh, "Translating…", "翻译中…"));
                                                                } else if tr_ready {
                                                                    if st.draft_tr_bilingual {
                                                                        translator::compose_bilingual(st.in_composer[..], st.draft_tr_text[..], preview_txt);
                                                                    } else {
                                                                        preview_txt.append(st.draft_tr_text[..]);
                                                                    }
                                                                } else if tr_failed {
                                                                    if st.draft_tr_err.len > 0 && find(st.draft_tr_err[..], "Key") >= 0 {
                                                                        preview_txt.append(theme::tr(zh, "Invalid Zhipu API Key · Retry", "智谱 API Key 无效 · 点击重试"));
                                                                    } else {
                                                                        preview_txt.append(theme::tr(zh, "Translation failed · Click to retry", "翻译失败 · 点击重试"));
                                                                    }
                                                                }
                                                                let _ = dtb.container(dtbp, kgpui::div(238504).column(0).w_full().px(dp(12, dpi)).py(dp(9, dpi)), "DraftTrBody") { dtbd, dtbdp =>
                                                                    var pv_el = kgpui::div(23856).w_full().min_h(dp(19, dpi)).max_h(dp(68, dpi))
                                                                        .text_left().whitespace_normal().overflow_hidden()
                                                                        .foreground(if tr_failed { p.danger } else if tr_ready { p.strong } else { p.muted }, dp(13.5, dpi));
                                                                    let pv_rtl = st.draft_tr_target == translator::TARGET_FA || message::has_rtl_script(preview_txt[..]);
                                                                    if !rtl && pv_rtl && tr_ready {
                                                                        pv_el = pv_el.text_right();
                                                                        pv_el.style.rtl = true;
                                                                    }
                                                                    let _ = dtbd.child(dtbdp, pv_el, preview_txt[..]);
                                                                };
                                                            };
                                                        };
                                                    }
                                                    let files_busy = chat_state::draft_attachment_busy(st);
                                                    let ready = composer_send_ready(muted_locked, files_busy, trim(st.in_composer[..]).len > 0,
                                                        file_count, st.has_editing, st.pending_edit.len > 0);
                                                    let split_c_hot = st.resizing_composer || st.hover_composer_split;
                                                    let _ = cs.container(csp, kgpui::div(239).relative().column(0)
                                                        .px(dp(8, dpi)).pt(dp(if tr_bar_open { 6 } else { 8 }, dpi)).pb(dp(8, dpi))
                                                        .h(dp(comp_h, dpi)).w_full(), "ComposerInset") { inset, ip =>
                                                        if !tr_bar_open {
                                                            // Keep a generous, transparent hit area for resizing while
                                                            // showing a restrained centered grab handle. A full-width
                                                            // bright blue rule reads as a focus border and competes with
                                                            // the composer content.
                                                            let _ = inset.container(ip, kgpui::div(2389).absolute().left(0).top(0).right(0)
                                                                .h(dp(5, dpi)).row(0).items_center().justify_center(), "ComposerResizeHit") { hit, hp =>
                                                                let _ = hit.child(hp, kgpui::div(23890).w(dp(if split_c_hot { 44 } else { 28 }, dpi))
                                                                    .h(dp(if split_c_hot { 2 } else { 1 }, dpi)).rounded_full()
                                                                    .bg(kgpui::rgba(if split_c_hot { p.primary } else { p.line }, if split_c_hot { 0.78 } else { 0.55 })), "");
                                                            };
                                                        }
                                                        let comp_bg = if st.dark { theme::hex(0x18181c) } else { theme::hex(0xffffff) };
                                                        let voice_on = voice::is_active_phase(st.voice_phase);
                                                        let voice_green = if st.dark { theme::hex(0x10b981) } else { theme::hex(0x07c160) };
                                                        let comp_rim = if voice_on {
                                                            voice_green
                                                        } else if focused && !muted_locked {
                                                            mix_color(p.primary, comp_bg, if st.dark { 0.28 } else { 0.30 })
                                                        } else {
                                                            p.line_strong
                                                        };
                                                        let _ = inset.container(ip, kgpui::div(240).column(dp(4, dpi)).flex_1().w_full()
                                                            .padding(dp(8, dpi), dp(7, dpi)).rounded(dp(8, dpi))
                                                            .bg(kgpui::rgba(comp_bg))
                                                            .outline(kgpui::rgba(comp_rim), dp(if voice_on { 1.5 } else { 1.0 }, dpi)), "Composer") { comp, cp =>
                                                            if file_count > 0 { draft_attachment_strip(comp, cp, st, file_count, file_cols, strip_h, available, p, dpi); }
                                                            if muted_locked {
                                                                let _ = comp.child(cp, kgpui::div(2440).flex_1().w_full().foreground(p.faint, dp(13, dpi)),
                                                                    chat_state::speech_label(speech, zh));
                                                            } else {
                                                                let _ = comp.container(cp, kgpui::div(244).relative().column(0).padding(dp(4, dpi), dp(2, dpi)).flex_1().w_full().track_scroll().overflow_hidden()
                                                                    .on_click(ACT_FIELD_BASE + FLD_COMPOSER), "Draft") { field, fp =>
                                                                    let left, right = chat_state::draft_range(st);
                                                                    var composed: u8[>..] = [];
                                                                    let has_preedit = focused && st.preedit.len > 0;
                                                                    if has_preedit {
                                                                        composed.append(st.in_composer[..left]);
                                                                        composed.append(st.preedit[..]);
                                                                        composed.append(st.in_composer[right..]);
                                                                    }
                                                                    let shown_draft = if has_preedit { composed[..] } else { st.in_composer[..] };
                                                                    if shown_draft.len == 0 {
                                                                        let ph0 = kgpui::div(2410).absolute().left(dp(4, dpi)).right(dp(4, dpi)).top(dp(2, dpi)).h(dp(22, dpi))
                                                                            .text_left().foreground(p.faint, dp(13.5, dpi)).on_click(ACT_FIELD_BASE + FLD_COMPOSER);
                                                                        let _ = field.child(fp, ph0,
                                                                            if st.modified_return { if is_macos_host() { theme::tr(zh, "Type a message (⌘ + Enter to send)…", "输入消息，按 ⌘ + Enter 发送…") } else { theme::tr(zh, "Type a message (Ctrl + Enter to send)…", "输入消息，按 Ctrl + Enter 发送…") } }
                                                                            else { theme::tr(zh, "Type a message (Enter to send)…", "输入消息，按 Enter 发送…") });
                                                                    }
                                                                    var inp_el = kgpui::div(241).w_full().min_h(dp(22, dpi)).flex_none().text_left().whitespace_normal()
                                                                        .foreground(if shown_draft.len > 0 { p.ink } else if focused { blue } else { p.faint }, dp(14, dpi))
                                                                        .on_click(ACT_FIELD_BASE + FLD_COMPOSER);
                                                                    if !rtl && message::has_rtl_script(shown_draft) {
                                                                        inp_el = inp_el.text_right();
                                                                        inp_el.style.rtl = true;
                                                                    }
                                                                    let input = field.child(fp, inp_el, shown_draft);
                                                                    var draft_spans: kgpui::TextHighlight[>..] = [];
                                                                    if shown_draft.len > 0 {
                                                                        var my_cgn: u8[>..] = [];
                                                                        if st.active_ch_type == 2 {
                                                                            for gm in st.group_members {
                                                                                if gm.user_id[..] == st.session.user_id[..] && gm.display_name.len > 0 {
                                                                                    my_cgn.append(gm.display_name[..]);
                                                                                    break;
                                                                                }
                                                                            }
                                                                        }
                                                                        collect_draft_mention_spans(shown_draft, st.session.nickname[..], my_cgn[..],
                                                                            st.group_members[..], p, st.accent, draft_spans);
                                                                    }
                                                                    if has_preedit {
                                                                        draft_spans.push(kgpui::TextHighlight { left, left + st.preedit.len, kgpui::HighlightStyle {
                                                                            has_color: true, color: theme::accent_ink(st.accent, p.dark), has_background: true, background: p.chip, .. } });
                                                                    } else if focused && left < right {
                                                                        let sel_tint = mix_color(blue, comp_bg, 0.52);
                                                                        draft_spans.push(kgpui::TextHighlight { left, right, kgpui::HighlightStyle {
                                                                            has_color: true, color: if st.dark { theme::hex(0xffffff) } else { p.strong },
                                                                            has_background: true, background: sel_tint, .. } });
                                                                    }
                                                                    if draft_spans.len > 0 && kgpui::valid_highlights(shown_draft, draft_spans[..]) {
                                                                        let _ = field.styled_text(input, draft_spans[..]);
                                                                    }
                                                                };
                                                                let _ = comp.container(cp, kgpui::div(245).row(dp(6, dpi)).items_center().h(dp(30, dpi)).w_full(), "Tools") { bar, tp =>
                                                                    let face_btn = if st.faces_open {
                                                                        let f_bg = mix_color(p.primary, comp_bg, if st.dark { 0.80 } else { 0.88 });
                                                                        paint_tone(kgpui::div(243).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)), 243,
                                                                            f_bg, p.hover, p.chip).on_click(ACT_FACES)
                                                                    } else { composer_icon_btn(243, ACT_FACES, p, dpi) };
                                                                    let _ = bar.child(tp, face_btn, "", theme::tr(zh, "Emoticons", "表情"));
                                                                    let _ = bar.child(tp, composer_icon_btn(247, ACT_ATTACH, p, dpi), "", theme::tr(zh, "Attach file", "发送图片或文件"));
                                                                    let _ = bar.container(tp, kgpui::div(24800).row(0).items_center().w(dp(46, dpi)).h(dp(28, dpi)).flex_none(), "Screenshot") { shot_bar, sbp =>
                                                                        let hint = if st.screenshot_hide_window { theme::tr(zh, "Capture with KChat hidden", "隐藏窗口截图") }
                                                                            else { theme::tr(zh, "Capture with KChat visible", "保留窗口截图") };
                                                                        let _ = shot_bar.child(sbp, composer_icon_btn(248, ACT_SCREENSHOT, p, dpi), "", hint);
                                                                        let _ = shot_bar.child(sbp, paint_ghost(kgpui::div(24801).w(dp(18, dpi)).h(dp(28, dpi)).rounded(dp(5, dpi)),
                                                                            p.hover, p.chip).foreground(if st.screenshot_menu_open { p.primary } else { p.muted }, dp(14, dpi))
                                                                            .on_click(ACT_SCREENSHOT_MENU), "⌄", theme::tr(zh, "Screenshot options", "截图方式"));
                                                                    };
                                                                    if st.active_ch_type == 2 && !voice_on { let _ = bar.child(tp, composer_icon_btn(249, ACT_MEMBERS, p, dpi), "", theme::tr(zh, "Mention", "提醒群成员")); }
                                                                    if voice_on {
                                                                        // KCode-inspired live VoiceWave indicator pill + WeChat emerald accent + inline translate toggle
                                                                        let vw_bg = mix_color(voice_green, comp_bg, if st.dark { 0.86 } else { 0.90 });
                                                                        let vw_rim = mix_color(voice_green, comp_bg, if st.dark { 0.56 } else { 0.62 });
                                                                        let v_lbl: u8[>..] = if st.voice_phase == voice::PHASE_FINALIZING {
                                                                            str(theme::tr(zh, "Transcribing…", "识别中…"))
                                                                        } else if st.voice_phase == voice::PHASE_STARTING {
                                                                            str(theme::tr(zh, "Starting…", "启动中…"))
                                                                        } else {
                                                                            let sec = if st.voice_elapsed_sec > 0 { st.voice_elapsed_sec } else { 0 };
                                                                            let mm = sec / 60;
                                                                            let ss = sec % 60;
                                                                            str(theme::tr(zh, "Listening…", "聆听中…"), " ", mm, ":", if ss < 10 { "0" } else { "" }, ss)
                                                                        };
                                                                        let _ = bar.container(tp, kgpui::div(2462).row(dp(6, dpi)).items_center().h(dp(26, dpi))
                                                                            .flex_1().px(dp(9, dpi)).rounded_full().overflow_hidden()
                                                                            .bg(kgpui::rgba(vw_bg)).outline(kgpui::rgba(vw_rim), dp(1, dpi)), "VoiceWaveBar") { vb, vbp =>
                                                                            let pulse_a: f32 = if st.voice_phase == voice::PHASE_FINALIZING { 0.55 }
                                                                                else if ((motion::engine.now_ms / 380) % 2) == 0 { 1.0 } else { 0.45 };
                                                                            let _ = vb.child(vbp, kgpui::div(2463).w(dp(7, dpi)).h(dp(7, dpi)).flex_none().rounded_full()
                                                                                .bg(kgpui::rgba(voice_green, pulse_a)), "");
                                                                            let _ = vb.container(vbp, kgpui::div(2464).row(dp(2.5, dpi)).items_center().h(dp(18, dpi)).flex_1().overflow_hidden(), "WaveBars") { wb, wbp =>
                                                                                let nbars: i64 = 24;
                                                                                let have = st.voice_levels.len;
                                                                                for bi in nbars {
                                                                                    let src_i = have - nbars + bi;
                                                                                    let has_v = src_i >= 0 && src_i < have;
                                                                                    let lv: f32 = if has_v { st.voice_levels[src_i] } else { 0.0 };
                                                                                    let bh = voice::bar_height(lv);
                                                                                    let ba: f32 = if st.voice_phase == voice::PHASE_FINALIZING { 0.50 }
                                                                                        else if has_v { 0.92 } else { 0.28 };
                                                                                    let _ = wb.child(wbp, kgpui::div(24650 + bi).w(dp(2.5, dpi)).h(dp(bh, dpi)).flex_none()
                                                                                        .rounded_full().bg(kgpui::rgba(voice_green, ba)), "");
                                                                                }
                                                                            };
                                                                            let _ = vb.child(vbp, kgpui::div(2465).h(dp(18, dpi)).flex_none()
                                                                                .foreground(voice_green, dp(11.5, dpi)).font_weight(500), v_lbl[..]);
                                                                            let vtr_on = st.voice_auto_translate || st.draft_tr_open;
                                                                            let vtr_bg = if vtr_on { mix_color(p.primary, vw_bg, if st.dark { 0.72 } else { 0.80 }) } else { vw_bg };
                                                                            let vtr_w: f32 = if st.lang == message::LANG_FA { 44.0 } else { 26.0 };
                                                                            let _ = vb.child(vbp, paint_tone(kgpui::div(2467).w(dp(vtr_w, dpi)).h(dp(20, dpi)).flex_none().rounded_full(),
                                                                                2467, vtr_bg, p.hover, p.chip)
                                                                                .foreground(if vtr_on { p.primary } else { p.muted }, dp(11, dpi))
                                                                                .font_weight(if vtr_on { 600 } else { 500 })
                                                                                .on_click(ACT_VOICE_AUTO_TR),
                                                                                theme::tr(zh, "Tr", "译"),
                                                                                theme::tr(zh, "Auto-translate voice input", "语音输入后自动翻译"));
                                                                            let _ = vb.child(vbp, paint_ghost(kgpui::div(2466).w(dp(18, dpi)).h(dp(18, dpi)).flex_none().rounded_full(),
                                                                                p.hover, p.chip).on_click(ACT_VOICE_CANCEL), "", theme::tr(zh, "Cancel voice input", "取消语音输入"));
                                                                        };
                                                                    } else {
                                                                        let _ = bar.child(tp, kgpui::div(246).flex_1(), "");
                                                                    }
                                                                    if st.in_composer.len > 1600 {
                                                                        let _ = bar.child(tp, kgpui::div(2461).w(dp(64, dpi)).h(dp(20, dpi)).text_right()
                                                                            .foreground(if st.in_composer.len >= 2000 { p.danger } else { p.faint }, dp(11, dpi)).font_mono(),
                                                                            str(st.in_composer.len, "/2048"));
                                                                    }
                                                                    // Translate button appears only when composer has text (or preview bar is open)
                                                                    let show_tr_btn = !voice_on && (trim(st.in_composer[..]).len > 0 || st.draft_tr_open);
                                                                    if show_tr_btn {
                                                                        let tr_tip = if is_macos_host() {
                                                                            theme::tr(zh, "Translate before sending (⇧⌘T)", "发送前快捷翻译 (⇧⌘T)")
                                                                        } else {
                                                                            theme::tr(zh, "Translate before sending (Ctrl+Shift+T)", "发送前快捷翻译 (Ctrl+Shift+T)")
                                                                        };
                                                                        let tr_btn = if st.draft_tr_open {
                                                                            let t_bg = mix_color(p.primary, comp_bg, if st.dark { 0.80 } else { 0.88 });
                                                                            paint_tone(kgpui::div(251).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)), 251,
                                                                                t_bg, p.hover, p.chip).on_click(ACT_DRAFT_TR_TOGGLE)
                                                                        } else { composer_icon_btn(251, ACT_DRAFT_TR_TOGGLE, p, dpi) };
                                                                        let _ = bar.child(tp, tr_btn, "", tr_tip);
                                                                    }
                                                                    // Aster-aligned placement: Microphone button sits directly to the left of Send
                                                                    let mic_tip = if st.voice_phase == voice::PHASE_FINALIZING { theme::tr(zh, "Transcribing · Esc to cancel", "正在识别 · Esc 取消") }
                                                                    else if voice_on { theme::tr(zh, "Finish dictation · Esc to cancel", "结束语音输入 · Esc 取消") }
                                                                    else if st.voice_engine == voice::ENGINE_ZHIPU { theme::tr(zh, "Cloud dictation · audio sent to provider", "云端识别 · 录音将发送至服务商") }
                                                                    else if is_macos_host() {
                                                                        theme::tr(zh, "Click to dictate or hold Fn / ⌘D", "点击语音输入，或按住 Fn / ⌘D 说话")
                                                                    } else {
                                                                        theme::tr(zh, "Voice input (Hold Ctrl+D)", "语音输入文字 (按住 Ctrl+D)")
                                                                    };
                                                                    let mic_btn = if voice_on {
                                                                        kgpui::div(250).w(dp(28, dpi)).h(dp(28, dpi)).flex_none().rounded_full()
                                                                            .bg(kgpui::rgba(voice_green))
                                                                            .outline(kgpui::rgba(voice_green, 0.36), dp(2.5, dpi))
                                                                            .on_click(ACT_VOICE_TOGGLE)
                                                                    } else {
                                                                        composer_icon_btn(250, ACT_VOICE_TOGGLE, p, dpi)
                                                                    };
                                                                    let _ = bar.child(tp, mic_btn, "", mic_tip);
                                                                    let sr_t = motion::follow_transition(motion::engine.send_ready, ready, motion::OMEGA_FAST, motion::OMEGA_FAST);
                                                                    let s_bg = mix_color(p.tray, blue, sr_t);
                                                                    let s_fg = mix_color(p.faint, p.on_primary, sr_t);
                                                                    let send = kgpui::div(242).w(dp(if files_busy { 70.0 } else { 48.0 }, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi)).font_weight(500);
                                                                    let _ = bar.child(tp, if ready && tr_ready {
                                                                        // Demote bottom Send to quiet secondary while "Send translated" is primary CTA
                                                                        paint_tone(send, 242, p.tray, p.hover, p.chip)
                                                                            .outline(kgpui::rgba(p.line), dp(1, dpi))
                                                                            .foreground(p.muted, dp(12.5, dpi)).on_click(ACT_SEND_MSG)
                                                                    } else if ready {
                                                                        paint_tone(send, 242, s_bg, p.primary_hover, p.primary_pressed)
                                                                            .foreground(s_fg, dp(12.5, dpi)).on_click(ACT_SEND_MSG)
                                                                    } else { send.bg(kgpui::rgba(s_bg)).foreground(s_fg, dp(12.5, dpi)) },
                                                                        if files_busy { theme::tr(zh, "Sending…", "发送中…") } else if st.has_editing { theme::tr(zh, "Save", "保存") } else { theme::tr(zh, "Send", "发送") });
                                                                };
                                                            }
                                                        };
                                                    };
                                                }
                                            }
                                        }
                                    };

                                    let show_jump = (st.reading_older || st.context_open) &&
                                        !st.finding && !(st.inspector_open && overlay_drawer) && st.modal == chat_state::MODAL_NONE &&
                                        !st.faces_open && st.mention_start < 0;
                                    let jump_a = motion::follow_transition(motion::engine.jump_pill, show_jump, motion::OMEGA_SNAPPY, motion::OMEGA_FAST);
                                    if show_jump || jump_a > 0.02 {
                                        let pending = if st.read_pending { chat_state::pending_count(st) } else { 0 };
                                        let pill_txt: u8[>..] = if pending > 0 { str("↓  ", pending, theme::tr(zh, " new", " 条新消息")) }
                                            else { str(theme::tr(zh, "↓  Latest", "↓  回到底部")) };
                                        let pill_w: f32 = if pending > 0 { 132.0 } else { 116.0 };
                                        let pill_x = sidebar + (available - pill_w) / 2.0;
                                        let pill_surf = if p.dark { theme::hex(0x1c1c21) } else { p.card };
                                        let _ = cv.child(cvp, kgpui::div(27924).absolute().left(dp(pill_x, dpi)).bottom(dp(composer_total_h + 12.0 - 10.0 * (1.0 - jump_a), dpi))
                                            .h(dp(30, dpi)).w(dp(pill_w, dpi)).rounded(dp(15, dpi)).bg(kgpui::rgba(pill_surf)).hover(kgpui::rgba(p.hover))
                                            .outline(kgpui::rgba(popover_rim(p)), dp(1, dpi)).opacity(jump_a).occlude()
                                            .foreground(theme::accent_ink(st.accent, p.dark), dp(12.5, dpi)).font_weight(500).on_click(ACT_LATEST), pill_txt[..]);
                                    }
                                    if want_drawer || da > 0.01 {
                                        let is_muted = chat_state::active_conv_muted(st);
                                        let is_pinned = chat_state::active_conv_pinned(st);
                                        let ins_box = if overlay_drawer {
                                            kgpui::div(260).absolute().right(0).top(0).w(dp(drawer_w, dpi)).h_full()
                                        } else {
                                            kgpui::div(260).relative().w(dp(drawer_w, dpi)).h_full().flex_none()
                                        };
                                        let _ = cv.container(cvp,
                                            ins_box.column(0).opacity(0.4 + 0.6 * da).occlude().overflow_hidden()
                                                .bg(kgpui::rgba(if p.dark { theme::hex(0x16161a) } else { theme::hex(0xffffff) })),
                                            "Inspector") { drawer, root =>
                                            let _ = drawer.child(root, kgpui::div(2604).absolute().left(0).top(0).w(dp(1, dpi)).h_full().bg(kgpui::rgba(p.line)), "");
                                            let _ = drawer.container(root, kgpui::div(26040).row(dp(8, dpi)).items_center().w_full().h(dp(47, dpi)).px(dp(15, dpi)).flex_none(), "DrawerHeader") { dh2, dhp2 =>
                                                let _ = dh2.child(dhp2, kgpui::div(26041).flex_1().h(dp(20, dpi)).text_left().foreground(p.strong, dp(13.5, dpi)).font_weight(600),
                                                    if st.active_ch_type == 2 { theme::tr(zh, "Group info", "群聊信息") } else { theme::tr(zh, "Chat info", "聊天信息") });
                                                let _ = dh2.child(dhp2, kgpui::div(26042).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi))
                                                    .hover(kgpui::rgba(p.hover)).on_click(ACT_TOGGLE_INSPECTOR), "");
                                            };
                                            let _ = drawer.child(root, kgpui::div(26043).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                                            let _ = drawer.container(root, kgpui::div(2605).column(0).w_full().flex_1().px(dp(15, dpi)).pb(dp(24, dpi))
                                                .track_scroll().overflow_hidden(), "Details") { ins, ip =>
                                                details_people(ins, ip, st, p, dpi);
                                                let _ = ins.child(ip, kgpui::div(2607).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                                                let _ = ins.container(ip, kgpui::div(274).w_full().h(dp(50, dpi)).flex_none().row(dp(8, dpi)).items_center()
                                                    .rounded(dp(6, dpi)).hover(kgpui::rgba(p.hover)).on_click(ACT_FIND), "Find") { row, r =>
                                                    let _ = row.child(r, kgpui::div(92916).w(dp(15, dpi)).h(dp(15, dpi)).flex_none(), "");
                                                    let _ = row.child(r, kgpui::div(2741).flex_1().h(dp(22, dpi)).text_left().foreground(p.ink, dp(12.5, dpi)), theme::tr(zh, "Find in chat", "查找聊天内容"));
                                                    let _ = row.child(r, kgpui::div(2742).w(dp(20, dpi)).h(dp(22, dpi)).foreground(p.faint, dp(18, dpi)), "›");
                                                };
                                                let _ = ins.child(ip, kgpui::div(2608).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                                                let _ = ins.container(ip, kgpui::div(2609).column(0).w_full().h(dp(84, dpi)).py(dp(8, dpi)).flex_none(), "Options") { opts, op =>
                                                    setting_switch(opts, op, 262, ACT_CONV_MUTE, theme::tr(zh, "Mute notifications", "消息免打扰"), is_muted, p, dpi);
                                                    setting_switch(opts, op, 2620, ACT_CONV_TOP, theme::tr(zh, "Pin chat", "置顶聊天"), is_pinned, p, dpi);
                                                };
                                                let _ = ins.child(ip, kgpui::div(2612).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                                                if st.active_ch_type == 2 {
                                                    let edit = chat_state::can_announce(st);
                                                    if edit {
                                                        let _ = ins.container(ip, kgpui::div(2635).column(dp(6, dpi)).py(dp(10, dpi)).flex_none().w_full(), "GroupNameBox") { gnb, gnp =>
                                                            let _ = gnb.container(gnp, kgpui::div(2636).row(0).items_center().w_full().h(dp(24, dpi)), "GroupNameHead") { gh, ghp =>
                                                                let _ = gh.child(ghp, kgpui::div(2637).flex_1().text_left().h(dp(20, dpi)).foreground(p.ink, dp(12, dpi)), theme::tr(zh, "Group name", "群聊名称"));
                                                                if st.editing_group_name {
                                                                    let _ = gh.child(ghp, btn_quiet(2638, ACT_RENAME_GROUP_CANCEL, false, 44, p, dpi).foreground(p.muted, dp(12, dpi)), theme::tr(zh, "Cancel", "取消"));
                                                                    let _ = gh.child(ghp, btn_sm(2639, ACT_RENAME_GROUP_SAVE, true, 48, p, dpi), theme::tr(zh, "Save", "保存"));
                                                                } else {
                                                                    let _ = gh.child(ghp, btn_quiet(2639, ACT_RENAME_GROUP_START, false, 48, p, dpi).foreground(theme::accent_ink(st.accent, p.dark), dp(12, dpi)), theme::tr(zh, "Edit", "编辑"));
                                                                }
                                                            };
                                                            if st.editing_group_name {
                                                                var disp_gn: u8[>..] = [];
                                                                format_input_display(st.in_group_rename[..], theme::tr(zh, "Group name", "输入群名称"), active_field == FLD_GROUP_RENAME, disp_gn, if active_field == FLD_GROUP_RENAME { st.preedit[..] } else { "" });
                                                                let _ = gnb.child(gnp, input_el(2634, FLD_GROUP_RENAME, active_field, st.in_group_rename.len > 0, p, dpi).h(dp(32, dpi)), disp_gn[..]);
                                                            } else {
                                                                let _ = gnb.child(gnp, kgpui::div(2634).w_full().h(dp(20, dpi)).text_left().truncate().foreground(p.ink, dp(12.5, dpi)), st.active_title[..]);
                                                            }
                                                        };
                                                        let _ = ins.container(ip, kgpui::div(2631).row(0).items_center().w_full().h(dp(38, dpi)).flex_none(), "GroupAvatarRow") { gar, gap =>
                                                            let _ = gar.child(gap, kgpui::div(26311).flex_1().h(dp(20, dpi)).text_left().foreground(p.ink, dp(12, dpi)), theme::tr(zh, "Group avatar", "更换群头像"));
                                                            let _ = gar.child(gap, btn_quiet(26312, ACT_GRP_AVATAR, false, 48, p, dpi).foreground(theme::accent_ink(st.accent, p.dark), dp(12, dpi)), theme::tr(zh, "Edit", "编辑"));
                                                        };
                                                        let _ = ins.child(ip, kgpui::div(2633).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                                                    }
                                                    let _ = ins.container(ip, kgpui::div(26320).column(dp(6, dpi)).py(dp(10, dpi)).flex_none().w_full(), "MyGroupNick") { mgn, mgnp =>
                                                        let _ = mgn.container(mgnp, kgpui::div(26321).row(0).items_center().w_full().h(dp(24, dpi)), "MyNickHead") { mnh, mnhp =>
                                                            let _ = mnh.child(mnhp, kgpui::div(26322).flex_1().text_left().h(dp(20, dpi)).foreground(p.ink, dp(12, dpi)), theme::tr(zh, "My group nickname", "我在本群的昵称"));
                                                            if st.editing_group_nick {
                                                                let _ = mnh.child(mnhp, btn_quiet(26323, ACT_GRP_NICK_CANCEL, false, 44, p, dpi).foreground(p.muted, dp(12, dpi)), theme::tr(zh, "Cancel", "取消"));
                                                                let _ = mnh.child(mnhp, btn_sm(26324, ACT_GRP_NICK_SAVE, true, 48, p, dpi), theme::tr(zh, "Save", "保存"));
                                                            } else {
                                                                let _ = mnh.child(mnhp, btn_quiet(26324, ACT_GRP_NICK_START, false, 48, p, dpi).foreground(theme::accent_ink(st.accent, p.dark), dp(12, dpi)), theme::tr(zh, "Edit", "编辑"));
                                                            }
                                                        };
                                                        if st.editing_group_nick {
                                                            var disp_gni: u8[>..] = [];
                                                            format_input_display(st.in_group_nick[..], theme::tr(zh, "Nickname in group", "输入本群昵称"), active_field == FLD_GROUP_NICK, disp_gni, if active_field == FLD_GROUP_NICK { st.preedit[..] } else { "" });
                                                            let _ = mgn.child(mgnp, input_el(26325, FLD_GROUP_NICK, active_field, st.in_group_nick.len > 0, p, dpi).h(dp(30, dpi)), disp_gni[..]);
                                                        } else {
                                                            var cur_gn: u8[>..] = [];
                                                            for gm in st.group_members {
                                                                if gm.user_id[..] == st.session.user_id[..] && gm.display_name.len > 0 { cur_gn.append(gm.display_name[..]); break; }
                                                            }
                                                            let _ = mgn.child(mgnp, kgpui::div(26325).w_full().h(dp(18, dpi)).text_left().truncate().foreground(p.ink, dp(12.5, dpi)),
                                                                if cur_gn.len > 0 { cur_gn[..] } else { st.session.nickname[..] });
                                                        }
                                                    };
                                                    let _ = ins.child(ip, kgpui::div(26326).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                                                    let _ = ins.container(ip, kgpui::div(2640).column(dp(6, dpi)).py(dp(10, dpi)).flex_none().w_full(), "Notice") { box, b =>
                                                        let _ = box.container(b, kgpui::div(2641).row(0).items_center().w_full().h(dp(26, dpi)), "NoticeTitle") { line, l =>
                                                            let _ = line.child(l, kgpui::div(265).flex_1().text_left().h(dp(20, dpi)).foreground(p.ink, dp(12, dpi)), theme::tr(zh, "Group notice", "群公告"));
                                                            if edit {
                                                                let save = active_field == FLD_ANNOUNCE || st.in_announcement[..] != st.group_announce[..];
                                                                if save {
                                                                    let _ = line.child(l, btn_quiet(2671, ACT_CANCEL_ANNOUNCE, false, 44, p, dpi).foreground(p.muted, dp(12, dpi)), theme::tr(zh, "Cancel", "取消"));
                                                                    let _ = line.child(l, btn_sm(267, ACT_SAVE_ANNOUNCE, true, 48, p, dpi), theme::tr(zh, "Save", "保存"));
                                                                } else {
                                                                    let _ = line.child(l, btn_quiet(267, ACT_FIELD_BASE + FLD_ANNOUNCE, false, 48, p, dpi)
                                                                        .foreground(theme::accent_ink(st.accent, p.dark), dp(12, dpi)), theme::tr(zh, "Edit", "编辑"));
                                                                }
                                                            }
                                                        };
                                                        if edit && (active_field == FLD_ANNOUNCE || st.in_announcement[..] != st.group_announce[..]) {
                                                            var disp_ann: u8[>..] = [];
                                                            format_input_display(st.in_announcement[..], theme::tr(zh, "Edit notice", "输入群公告"), active_field == FLD_ANNOUNCE, disp_ann, if active_field == FLD_ANNOUNCE { st.preedit[..] } else { "" });
                                                            let _ = box.child(b, input_el(266, FLD_ANNOUNCE, active_field, st.in_announcement.len > 0, p, dpi).h(dp(34, dpi)), disp_ann[..]);
                                                        } else {
                                                            let _ = box.child(b, kgpui::div(271).w_full().text_left().whitespace_normal().foreground(p.muted, dp(12, dpi)),
                                                                if st.group_announce.len > 0 { st.group_announce[..] } else { theme::tr(zh, "No notice", "暂无群公告") });
                                                        }
                                                        if edit {
                                                            let _ = box.child(b, kgpui::div(2643).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
                                                            setting_switch(box, b, 272, ACT_TOGGLE_GRP_MUTE, theme::tr(zh, "Mute members", "全员禁言"), st.group_silent, p, dpi);
                                                        }
                                                    };
                                                    let _ = ins.child(ip, kgpui::div(2642).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                                                }
                                                let _ = ins.container(ip, kgpui::div(26390).column(dp(10, dpi)).w_full().py(dp(12, dpi)).flex_none(), "DrawerDanger") { dd, ddp =>
                                                    let clr_el = paint_tone(kgpui::div(263).w_full().h(dp(34, dpi)).flex_none().rounded(dp(8, dpi)), 263, p.tray, p.hover, p.chip)
                                                        .outline(kgpui::rgba(if st.confirm_clear { p.danger } else { p.line_strong }, if st.confirm_clear { 0.42 } else { 1.0 }), dp(1, dpi))
                                                        .on_click(ACT_CONV_CLEAR);
                                                    icon_btn(dd, ddp, clr_el, 908, if st.confirm_clear { IC_TINT_DANGER } else { IC_TINT_MUTED }, 60,
                                                        if st.confirm_clear { theme::tr(zh, "Confirm for me", "确认仅清空我的记录") } else { theme::tr(zh, "Clear history", "清空聊天记录") },
                                                        if st.confirm_clear { p.danger } else { p.ink }, 12.5, 13.0, 500, dpi);
                                                    if st.active_ch_type == 2 && st.group_role >= 0 && st.group_role < 2 {
                                                        let lv_el = paint_tone(kgpui::div(273).w_full().h(dp(34, dpi)).flex_none().rounded(dp(8, dpi)), 273,
                                                            if p.dark { theme::hex(0x25171a) } else { theme::hex(0xfef2f2) }, p.hover, p.chip)
                                                            .outline(kgpui::rgba(p.danger, 0.35), dp(1, dpi)).on_click(ACT_LEAVE_GROUP);
                                                        icon_btn(dd, ddp, lv_el, 931, IC_TINT_DANGER, 61,
                                                            if st.confirm_leave { theme::tr(zh, "Confirm leaving", "确认退出群聊") } else { theme::tr(zh, "Leave group", "退出群聊") },
                                                            p.danger, 12.5, 13.0, 500, dpi);
                                                    } else if st.active_ch_type == 2 && st.group_role >= 2 {
                                                        let ds_el = paint_tone(kgpui::div(2730).w_full().h(dp(34, dpi)).flex_none().rounded(dp(8, dpi)), 2730,
                                                            if p.dark { theme::hex(0x25171a) } else { theme::hex(0xfef2f2) }, p.hover, p.chip)
                                                            .outline(kgpui::rgba(p.danger, 0.35), dp(1, dpi)).on_click(ACT_DISSOLVE_GROUP);
                                                        icon_btn(dd, ddp, ds_el, 931, IC_TINT_DANGER, 62,
                                                            if st.confirm_dissolve { theme::tr(zh, "Confirm dissolve group", "确认解散该群聊") } else { theme::tr(zh, "Dissolve group", "解散群聊") },
                                                            p.danger, 12.5, 13.0, 500, dpi);
                                                    }
                                                };
                                            };
                                        };
                                    }
                                    if st.trade_drawer_open && !want_drawer && st.has_active_conv {
                                        render_trade_drawer(cv, cvp, st, width, zh, p, dpi);
                                    }
                                };
                            } else if st.nav == chat_state::NAV_CONTACTS {
                                directory(ac, acp, st, active_field, sidebar, blue, p, dpi);
                            } else if st.nav == chat_state::NAV_ACTIVITY {
                                render_activity_view(ac, acp, st, active_field, p, dpi, width, vp_h, now);
                            } else if st.nav == chat_state::NAV_KCODE {
                                render_kcode_workspace(ac, acp, st, active_field, sidebar, zh, p, dpi);
                            } else if st.nav == chat_state::NAV_TRADE {
                                render_trade_workspace(ac, acp, st, zh, p, dpi);
                            } else {
                                settings_view(ac, acp, st, active_field, p, dpi, width, viewport.h / dpi, now);
                            }

                            if st.screenshot_menu_open && st.nav == chat_state::NAV_CHATS && st.has_active_conv && st.modal == chat_state::MODAL_NONE {
                                screenshot_menu(ac, acp, st, sidebar, p, dpi);
                            }
                            if st.quick_open && (st.nav == chat_state::NAV_CHATS || st.nav == chat_state::NAV_CONTACTS) && st.modal == chat_state::MODAL_NONE {
                                let qa = motion::sample_popover_open(29001);
                                let qy = 50.0 - 6.0 * (1.0 - qa);
                                let qw: f32 = if zh { 156.0 } else { 172.0 };
                                let qh: f32 = 113.0;
                                let qx = if sidebar - qw - 10.0 < 8.0 { 8.0 } else { sidebar - qw - 10.0 };
                                let _ = ac.child(acp, kgpui::div(29000).absolute().inset(0.0).on_click(ACT_QUICK_CLOSE), "", "Dismiss");
                                let _ = ac.container(acp, elevate_popover(kgpui::div(29001).absolute().top(dp(qy, dpi)).left(dp(qx, dpi))
                                    .column(dp(2, dpi)).padding(dp(5, dpi), dp(5, dpi)).w(dp(qw, dpi)).h(dp(qh, dpi))
                                    .rounded(dp(8, dpi)).bg(kgpui::rgba(if p.dark { theme::hex(0x1b1b1f) } else { p.card })).outline(kgpui::rgba(popover_rim(p)), dp(1, dpi)).opacity(qa).occlude(), p.dark, dpi), "QuickMenu") { menu, mp =>
                                    menu_item_row(menu, mp, 29002, 91901, ACT_OPEN_CREATE_GRP, theme::tr(zh, "New group", "发起群聊"), p, dpi, false, 31.0);
                                    menu_item_row(menu, mp, 29003, 91902, ACT_ADD_CONTACT, theme::tr(zh, "Add contact", "添加朋友"), p, dpi, false, 31.0);
                                    let _ = menu.child(mp, kgpui::div(290039).w_full().h(dp(1, dpi)).my(dp(3, dpi)).bg(kgpui::rgba(p.line)), "");
                                    menu_item_row(menu, mp, 29004, 91903, ACT_OPEN_FAVORITES, theme::tr(zh, "Saved messages", "我的收藏"), p, dpi, false, 30.0);
                                };
                            }
                            if active_field == FLD_COMPOSER && st.mention_start >= 0 {
                                mention_panel(ac, acp, st, sidebar, available, vp_h, composer_total_h, p, dpi);
                            }
                            if st.faces_open && st.nav == chat_state::NAV_CHATS && st.has_active_conv && st.modal == chat_state::MODAL_NONE {
                                face_panel(ac, acp, st, active_field, p, dpi, width - RAIL_W, vp_h, sidebar, composer_total_h);
                            }
                            if st.notify_banner_until > 0 && st.notify_title.len > 0 && st.modal == chat_state::MODAL_NONE {
                                let nb_w: f32 = 304.0;
                                let nb_h: f32 = 62.0;
                                let nb_rx = if st.inspector_open && st.nav == chat_state::NAV_CHATS { 267.0 } else { 16.0 };
                                let nb_y: f32 = if st.nav == chat_state::NAV_CHATS { 56.0 } else { 14.0 };
                                let nsurf = if p.dark { theme::hex(0x1c1c21) } else { p.card };
                                let _ = ac.container(acp, elevate_popover(kgpui::div(114).absolute().right(dp(nb_rx, dpi)).top(dp(nb_y, dpi))
                                    .w(dp(nb_w, dpi)).h(dp(nb_h, dpi)).row(dp(10, dpi)).items_center().px(dp(12, dpi))
                                    .rounded(dp(10, dpi)).bg(kgpui::rgba(nsurf)).hover(kgpui::rgba(p.hover))
                                    .outline(kgpui::rgba(popover_rim(p)), dp(1, dpi)).occlude().on_click(ACT_OPEN_NOTIFY), p.dark, dpi), "NotifyBanner") { nb, nbp =>
                                    let nav_name = if st.notify_sender_name.len > 0 { st.notify_sender_name[..] } else { st.notify_title[..] };
                                    let nav_seed = if st.notify_sender_id.len > 0 { st.notify_sender_id[..] }
                                        else if st.notify_target.len > 0 { st.notify_target[..] }
                                        else { nav_name };
                                    var nav_lbl: u8[>..] = [];
                                    avatar_label(nav_name, nav_lbl);
                                    let _ = nb.child(nbp, avatar_sm(1141, nav_name, 36, dpi, nav_seed), nav_lbl[..]);
                                    let _ = nb.container(nbp, kgpui::div(1142).column(dp(2, dpi)).justify_center().flex_1().h_full(), "NotifyCopy") { nc, ncp =>
                                        let n_hdr: u8[>..] = if st.notify_subtitle.len > 0 { str(st.notify_title[..], " · ", st.notify_subtitle[..]) } else { str(st.notify_title[..]) };
                                        let _ = nc.child(ncp, kgpui::div(1143).w_full().h(dp(18, dpi)).text_left().truncate()
                                            .foreground(p.strong, dp(12.5, dpi)).font_weight(600), n_hdr[..]);
                                        let _ = nc.child(ncp, kgpui::div(1144).w_full().h(dp(18, dpi)).text_left().truncate()
                                            .foreground(p.muted, dp(12, dpi)), st.notify_body[..]);
                                    };
                                    let _ = nb.child(nbp, kgpui::div(1145).w(dp(24, dpi)).h(dp(24, dpi)).flex_none().rounded(dp(6, dpi))
                                        .hover(kgpui::rgba(p.chip)).on_click(ACT_DISMISS_NOTIFY), "");
                                };
                            }
                            let toast_a = motion::sample_toast(st.toast_text[..]);
                            let toast_copy = if st.toast_text.len > 0 { st.toast_text[..] } else { motion::engine.last_toast[..] };
                            if toast_copy.len > 0 && toast_a > 0.02 {
                                let raw_tw = bubble_width(toast_copy, 12.0) + 42.0;
                                let tw = if raw_tw < 124.0 { 124.0 } else if raw_tw > 320.0 { 320.0 } else { raw_tw };
                                let tr_x = if st.inspector_open && st.nav == chat_state::NAV_CHATS { 267.0 } else { 16.0 };
                                let ty = (if st.nav == chat_state::NAV_CONTACTS || st.nav == chat_state::NAV_SETTINGS { 8.0 } else { 58.0 }) - 10.0 * (1.0 - toast_a);
                                let tsurf = if p.dark { theme::hex(0x1e1e23) } else { p.card };
                                let _ = ac.child(acp, elevate_popover(kgpui::div(113).absolute().right(dp(tr_x, dpi)).top(dp(ty, dpi)).w(dp(tw, dpi)).h(dp(32, dpi))
                                    .rounded(dp(8, dpi)).px(dp(12, dpi)).truncate().bg(kgpui::rgba(tsurf)).hover(kgpui::rgba(p.hover)).outline(kgpui::rgba(popover_rim(p)), dp(1, dpi)).opacity(toast_a).occlude()
                                    .foreground(p.strong, dp(12, dpi)).on_click(ACT_CLEAR_TOAST), p.dark, dpi), str(toast_copy, "  ×"));
                            }
                            if st.nav == chat_state::NAV_CHATS && st.modal == chat_state::MODAL_NONE && (st.message_menu.len > 0 || st.menu_target.len > 0) {
                                context_panel(ac, acp, st, width - RAIL_W, viewport.h / dpi, sidebar, p, dpi);
                            }
                        };
                    };
                };
                if st.update_popover_open && st.modal == chat_state::MODAL_NONE &&
                   (st.update_state == chat_state::UPD_AVAILABLE || st.update_state == chat_state::UPD_DOWNLOADING ||
                    st.update_state == chat_state::UPD_READY_RESTART || st.update_state == chat_state::UPD_ERROR) {
                       let upa = motion::sample_popover_open(29501);
                       let pop_w: f32 = 316.0;
                       let pop_surf = if p.dark { theme::hex(0x1b1c22) } else { p.card };
                       let pop_ctrl = if p.dark { theme::hex(0x23252d) } else { theme::hex(0xf0f2f6) };
                       let pop_hv = if p.dark { theme::hex(0x2c2f39) } else { theme::hex(0xe4e7ee) };
                       let is_ready = st.update_state == chat_state::UPD_READY_RESTART;
                       let is_dl = st.update_state == chat_state::UPD_DOWNLOADING;
                       let is_err = st.update_state == chat_state::UPD_ERROR;
                       let dot_col = if is_ready { p.green_ink } else if is_err { p.danger } else { p.primary };
                       let _ = shell.child(root, kgpui::div(29500).absolute().inset(0.0).on_click(ACT_DISMISS_UPDATE), "", "DismissUpdatePopover");
                       let _ = shell.container(root, elevate_popover(kgpui::div(29501).absolute()
                           .left(dp(RAIL_W + 10.0 - 6.0 * (1.0 - upa), dpi)).bottom(dp(56.0, dpi))
                           .w(dp(pop_w, dpi)).column(dp(10, dpi)).padding(dp(14, dpi), dp(14, dpi))
                           .rounded(dp(12, dpi)).bg(kgpui::rgba(pop_surf))
                           .outline(kgpui::rgba(popover_rim(p)), dp(1, dpi)).opacity(upa).occlude(), p.dark, dpi), "UpdatePopover") { upv, upvp =>
                           // Header row: status dot + title + version delta chip
                           let _ = upv.container(upvp, kgpui::div(29502).row(dp(8, dpi)).items_center().h(dp(22, dpi)).w_full(), "UpdHead") { uh, uhp =>
                               let _ = uh.child(uhp, kgpui::div(29503).w(dp(8, dpi)).h(dp(8, dpi)).flex_none().rounded_full().bg(kgpui::rgba(dot_col)), "");
                               let title_txt: u8[>..] = if is_ready {
                                   str(theme::tr(zh, "Update ready", "更新已就绪"))
                               } else if is_dl {
                                   str(theme::tr(zh, "Updating KChat", "正在更新"))
                               } else if is_err {
                                   str(theme::tr(zh, "Update failed", "更新失败"))
                               } else {
                                   str(theme::tr(zh, "Update available", "发现新版本"))
                               };
                               let _ = uh.child(uhp, kgpui::div(29504).flex_1().h(dp(20, dpi)).text_left().truncate()
                                   .foreground(p.strong, dp(13.5, dpi)).font_weight(600), title_txt[..]);
                               if st.update_release.latest_version.len > 0 {
                                   let _ = uh.child(uhp, kgpui::div(29505).h(dp(20, dpi)).px(dp(7, dpi)).flex_none().rounded(dp(5, dpi))
                                       .bg(kgpui::rgba(pop_ctrl)).foreground(p.muted, dp(11, dpi)).font_weight(500).font_mono(),
                                       str("v", release_info::APP_VERSION, " → v", st.update_release.latest_version[..]));
                               }
                           };
                           // Body copy / live download progress
                           if is_dl {
                               let bpct = if st.update_progress_pct < 4 { 4 } else if st.update_progress_pct > 100 { 100 } else { st.update_progress_pct };
                               let stage_txt = if st.update_status_msg.len > 0 { st.update_status_msg[..] }
                                   else { theme::tr(zh, "Downloading update…", "正在下载更新包…") };
                               let _ = upv.child(upvp, kgpui::div(29506).h(dp(18, dpi)).w_full().text_left().truncate()
                                   .foreground(p.ink, dp(12, dpi)), stage_txt);
                               let bar_w: f32 = pop_w - 28.0;
                               let _ = upv.container(upvp, kgpui::div(29510).relative().w(dp(bar_w, dpi)).h(dp(6, dpi)).rounded_full().overflow_hidden()
                                   .bg(kgpui::rgba(pop_ctrl)), "PopProgTrack") { pt, ptp =>
                                   let _ = pt.child(ptp, kgpui::div(29511).absolute().left(0).top(0)
                                       .w(dp(bar_w * (bpct as f32) / 100.0, dpi)).h(dp(6, dpi)).rounded_full()
                                       .bg(kgpui::rgba(p.primary)), "");
                               };
                               var tele: u8[>..] = [];
                               format_update_telemetry(st, tele);
                               let _ = upv.container(upvp, kgpui::div(29512).row(dp(6, dpi)).items_center().h(dp(16, dpi)).w_full(), "PopProgMeta") { pm, pmp =>
                                   let _ = pm.child(pmp, kgpui::div(29513).flex_1().h(dp(16, dpi)).text_left().truncate()
                                       .foreground(p.faint, dp(11, dpi)).font_mono(),
                                       if tele.len > 0 { tele[..] } else { theme::tr(zh, "Verifying SHA-256…", "校验 SHA-256 中…") });
                                   let _ = pm.child(pmp, kgpui::div(29514).w(dp(40, dpi)).h(dp(16, dpi)).flex_none().text_right()
                                       .foreground(p.strong, dp(11.5, dpi)).font_weight(600).font_mono(), str(bpct, "%"));
                               };
                           } else if is_ready {
                               let _ = upv.child(upvp, kgpui::div(29506).min_h(dp(32, dpi)).w_full().text_left().whitespace_normal()
                                   .foreground(p.muted, dp(12, dpi)),
                                   theme::tr(zh, "Verified with SHA-256 & Apple notarization and replaced in place. Restart KChat to apply.",
                                             "已完成 SHA-256 与签名校验并原子替换安装，重启 KChat 即可生效。"));
                           } else if is_err {
                               let _ = upv.child(upvp, kgpui::div(29506).min_h(dp(24, dpi)).w_full().text_left().whitespace_normal()
                                   .foreground(p.danger, dp(12, dpi)),
                                   if st.update_status_msg.len > 0 { st.update_status_msg[..] } else { theme::tr(zh, "Update failed and was safely rolled back.", "更新失败，已安全回滚。") });
                           } else {
                               var sz_s: u8[>..] = [];
                               if st.update_release.asset_size > 0 { format_bytes_short(st.update_release.asset_size, sz_s); }
                               let sub_copy: u8[>..] = if sz_s.len > 0 {
                                   str(theme::tr(zh, "SHA-256 & signed package · ", "已通过 SHA-256 与签名校验 · "), sz_s[..])
                               } else {
                                   str(theme::tr(zh, "SHA-256 verified atomic in-place update.", "支持 SHA-256 校验与一键原子替换更新。"))
                               };
                               let _ = upv.child(upvp, kgpui::div(29506).h(dp(18, dpi)).w_full().text_left().truncate()
                                   .foreground(p.muted, dp(12, dpi)), sub_copy[..]);
                               if st.update_release.notes.len > 0 {
                                   let room = viewport.h / dpi - 228.0;
                                   let note_h = if room < 56.0 { 56.0 } else if room > 240.0 { 240.0 } else { room };
                                   let _ = upv.container(upvp, kgpui::div(29508).column(dp(3, dpi)).w_full().flex_none()
                                       .max_h(dp(note_h, dpi)).track_scroll().overflow_hidden().p(dp(8, dpi)).rounded(dp(8, dpi))
                                       .bg(kgpui::rgba(pop_ctrl)).outline(kgpui::rgba(p.line), dp(1, dpi)), "PopNotes") { pn, pnp =>
                                       release_notes(pn, pnp, NOTE_POP_BASE, st.update_release.notes[..], st.accent, p, dpi);
                                   };
                               }
                           }
                           // Footer actions
                           let _ = upv.child(upvp, kgpui::div(29515).h(dp(1, dpi)).w_full().bg(kgpui::rgba(p.line)), "");
                           let _ = upv.container(upvp, kgpui::div(29516).row(dp(8, dpi)).items_center().justify_end().h(dp(30, dpi)).w_full(), "UpdFoot") { uf, ufp =>
                               if is_dl {
                                   let _ = uf.child(ufp, paint_tone(kgpui::div(29517).px(dp(12, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)), 29517, pop_ctrl, pop_hv, p.line_strong)
                                       .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                                       .foreground(p.ink, dp(12, dpi)).on_click(ACT_DISMISS_UPDATE),
                                       theme::tr(zh, "Hide to sidebar", "隐藏到侧边栏"));
                               } else {
                                   let _ = uf.child(ufp, paint_tone(kgpui::div(29517).min_w(dp(58, dpi)).px(dp(10, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)), 29517, pop_ctrl, pop_hv, p.line_strong)
                                       .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                                       .foreground(p.muted, dp(12, dpi)).on_click(ACT_DISMISS_UPDATE),
                                       if is_err { theme::tr(zh, "Close", "关闭") } else { theme::tr(zh, "Later", "稍后") });
                                   let act_id = if is_ready { ACT_RESTART_UPDATED } else { ACT_INSTALL_UPDATE };
                                   let act_lbl = if is_ready { theme::tr(zh, "Restart Now", "立即重启") }
                                       else if is_err { theme::tr(zh, "Retry", "重试更新") }
                                       else { theme::tr(zh, "Update Now", "立即更新") };
                                   let btn_bg = if is_ready { p.green_ink } else { p.primary };
                                   let btn_hv = if is_ready { mix_color(p.green_ink, theme::hex(0xffffff), 0.12) } else { p.primary_hover };
                                   let btn_pr = if is_ready { mix_color(p.green_ink, theme::hex(0x000000), 0.14) } else { p.primary_pressed };
                                   let btn_fg = if is_ready { if p.dark { theme::hex(0x0a0a0a) } else { theme::hex(0xffffff) } } else { p.on_primary };
                                   let _ = uf.child(ufp, paint_tone(kgpui::div(29518).min_w(dp(84, dpi)).px(dp(14, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)), 29518, btn_bg, btn_hv, btn_pr)
                                       .foreground(btn_fg, dp(12, dpi)).font_weight(600).on_click(act_id), act_lbl);
                               }
                           };
                       };
                   }
                if st.profile_pop_open && st.modal == chat_state::MODAL_NONE {
                    profile_popover_panel(shell, root, st, p, dpi, width, viewport.h / dpi);
                }
                if st.modal == chat_state::MODAL_ATTACHMENT {
                    attachment_panel(shell, root, st, active_field, p, dpi, width, viewport.h / dpi);
                } else if st.modal == chat_state::MODAL_READ_DETAIL {
                    read_detail_panel(shell, root, st, p, dpi, width, viewport.h / dpi, 0.0);
                } else if st.modal == chat_state::MODAL_FAVORITES {
                    favorites_panel(shell, root, st, active_field, p, dpi, width, viewport.h / dpi);
                } else if st.modal == chat_state::MODAL_MERGED {
                    merged_panel(shell, root, st, p, dpi, width, viewport.h / dpi, 0.0);
                } else if st.modal == chat_state::MODAL_REACT_DETAIL {
                    react_detail_panel(shell, root, st, p, dpi, width, viewport.h / dpi, 0.0);
                } else if st.modal == chat_state::MODAL_SCREEN_PERM || st.modal == chat_state::MODAL_MIC_PERM ||
                          st.modal == chat_state::MODAL_SPEECH_PERM || st.modal == chat_state::MODAL_VOICE_SETUP {
                    screen_perm_panel(shell, root, st, p, dpi, width, viewport.h / dpi);
                } else if picker_open(st.modal) {
                    chat_picker(shell, root, st, active_field, p, dpi, width, viewport.h / dpi, 0.0);
                } else if st.finding && st.nav == chat_state::NAV_CHATS && st.has_active_conv {
                    history_modal_panel(shell, root, st, active_field, p, dpi, now, width, viewport.h / dpi);
                }
                if window_frame::is_windows_host() && st.modal == chat_state::MODAL_NONE {
                    let _ = shell.container(root, kgpui::div(62000).absolute().top(0).right(0).row(0).items_center().h(dp(34, dpi)).w(dp(138, dpi)), "WindowsChrome") { wc, wcp =>
                        let _ = wc.child(wcp, paint_tone(kgpui::div(62001).w(dp(46, dpi)).h(dp(34, dpi)).row(0).items_center().justify_center(), 62001, p.canvas, p.hover, p.chip)
                            .foreground(p.muted, dp(13, dpi)).on_click(ACT_WINDOW_MINIMIZE), "—");
                        let _ = wc.child(wcp, paint_tone(kgpui::div(62002).w(dp(46, dpi)).h(dp(34, dpi)).row(0).items_center().justify_center(), 62002, p.canvas, p.hover, p.chip)
                            .foreground(p.muted, dp(11, dpi)).on_click(ACT_WINDOW_MAXIMIZE), "□");
                        let _ = wc.child(wcp, paint_tone(kgpui::div(62003).w(dp(46, dpi)).h(dp(34, dpi)).row(0).items_center().justify_center(), 62003, p.canvas, theme::hex(0xe81123), theme::hex(0xc50f1f))
                            .foreground(p.muted, dp(13, dpi)).on_click(ACT_WINDOW_CLOSE), "×");
                    };
                }
            };
        }
        if rtl {
            for ri in draft.records.len {
                let rid = draft.records[ri].element.id;
                let keep_ltr_track = rid == 16 || rid == 5201 || rid == 5271 || rid == 52964 || rid == 5212 || rid == 5219 ||
                                     rid == 29510 || rid == 24954 || rid == 1043 || rid == 2464 ||
                                     (rid >= 50000 && rid < 60000) ||
                                     (rid >= 25610000 && rid < 26600000);
                if !keep_ltr_track {
                    draft.records[ri].element.style.rtl = true;
                    if draft.records[ri].element.alignment == kgpui::TextAlign.Left {
                        draft.records[ri].element.alignment = kgpui::TextAlign.Right;
                    } else if draft.records[ri].element.alignment == kgpui::TextAlign.Right {
                        draft.records[ri].element.alignment = kgpui::TextAlign.Left;
                    }
                }
            }
        }
        if faces.len > 0 {
            let fsig = faces_signature(faces, mono_faces);
            cover_missing_glyphs(draft, faces, mono_faces, fsig);
            if ui_measure_cache.face_sig != fsig || ui_measure_cache.signed_in != st.session.active {
                clear_paragraphs();
                ui_measure_cache.face_sig = fsig;
                ui_measure_cache.signed_in = st.session.active;
                ui_measure_cache.slots.clear();
                ui_measure_cache.map.clear();
                ui_measure_cache.bytes.clear();
                ui_measure_cache.advances.clear();
            }
            var plain:   u8[>..]              = [];
            var slots:   emoji::Slot[>..]     = [];
            var lookups: ParagraphLookup[>..] = [];
            if st.session.active { lookup_paragraphs(draft, font_size, font_scale, lookups); }
            let _ = draft.measure_runs() { text, e, widths =>
                let size = if e.font_size > 0 { e.font_size } else { font_size };
                if text.len == 0 { kgpui::Size { 0, size } }
                else {
                    let use_mono = e.mono && mono_faces.len > 0;
                    let active_faces = if use_mono { mono_faces } else { faces };
                    let wrap = e.space == kgpui::WhiteSpace.Normal;
                    let cacheable = if wrap { text.len <= 512 } else { text.len <= 256 };
                    let size_q = ((size * font_scale) * 64.0 + 0.5) as! i64;
                    var cached_ok = false;
                    var cw: f32 = 0.0;
                    var ch: f32 = 0.0;
                    var mk: u64 = 0;
                    if cacheable {
                        mk = measure_key(text, size_q, e.weight, font_scale, e.style.rtl, use_mono, wrap);
                        let found = ui_measure_cache.map.get(mk);
                        if found {
                            let idx: i64 = found;
                            if idx >= 0 && idx < ui_measure_cache.slots.len {
                                let sl = ui_measure_cache.slots[idx];
                                if sl.key == mk && sl.size_q == size_q && sl.weight == e.weight &&
                                   sl.scale == font_scale && sl.rtl == e.style.rtl && sl.mono == use_mono &&
                                   sl.wrap == wrap && sl.text_len == text.len &&
                                   ui_measure_cache.bytes[sl.text_start..sl.text_start + sl.text_len] == text {
                                    if wrap {
                                        widths.append(ui_measure_cache.advances[sl.adv_start..sl.adv_start + sl.adv_len]);
                                    }
                                    cw = sl.w;
                                    ch = sl.h;
                                    cached_ok = true;
                                }
                            }
                        }
                    }
                    if cached_ok {
                        kgpui::Size { cw, ch }
                    } else {
                        emoji::reserve_spaces(text, plain, slots);
                        let shaped = if slots.len > 0 { plain[..] } else { text };
                        var layout = kgpui::LabelLayout { .. };
                        if !layout.layout_weighted(active_faces, shaped, size * font_scale, e.weight, -1,
                            if e.style.rtl { kgpui::Direction.Rtl } else { kgpui::Direction.Ltr }) {
                            if wrap {
                                var at: i64 = 0;
                                while at < text.len { widths.push(size); at = kgpui::next_grapheme(text, at); }
                            }
                            kgpui::Size { size, size }
                        } else if wrap && !layout.cluster_advances(shaped, font_scale, widths) {
                            kgpui::Size { -1, -1 }
                        } else {
                            let out_w = layout.width / font_scale;
                            let out_h = (layout.ascent - layout.descent) / font_scale;
                            if cacheable {
                                let adv_need = if wrap { widths.len } else { 0 };
                                if ui_measure_cache.slots.len >= 2048 ||
                                   ui_measure_cache.bytes.len + text.len > 131072 ||
                                   ui_measure_cache.advances.len + adv_need > 65536 {
                                    ui_measure_cache.slots.clear();
                                    ui_measure_cache.map.clear();
                                    ui_measure_cache.bytes.clear();
                                    ui_measure_cache.advances.clear();
                                }
                                let ts = ui_measure_cache.bytes.len;
                                ui_measure_cache.bytes.append(text);
                                let adv_s = ui_measure_cache.advances.len;
                                if wrap && adv_need > 0 {
                                    ui_measure_cache.advances.append(widths[..]);
                                }
                                let si = ui_measure_cache.slots.len;
                                ui_measure_cache.slots.push(MeasureSlot {
                                    mk, size_q, e.weight, font_scale, e.style.rtl, use_mono, wrap,
                                    ts, text.len, adv_s, adv_need, out_w, out_h,
                                });
                                let _ = ui_measure_cache.map.insert(mk, si);
                            }
                            kgpui::Size { out_w, out_h }
                        }
                    }
                }
            };
            finish_paragraphs(draft, font_size, font_scale, lookups[..]);
        }
    };
}

fn face_grid(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, ids: const i64[:],
             base: i64, cols: i64, p: const theme::Palette&, dpi: f32) {
    for row in ((ids.len + cols - 1) / cols) {
        let _ = ui.container(parent, kgpui::div(base + 500 + row).row(0).flex_none().w_full().h(dp(44, dpi)), "Emoji row") { cells, cp =>
            for col in cols {
                let i = row * cols + col;
                if i >= ids.len { break; }
                let idx = ids[i];
                var saved = false;
                if st.face_tab == 3 {
                    for f in st.saved_faces { if f == idx { saved = true; break; } }
                }
                let surf = if p.dark { theme::hex(0x1b1b1f) } else { p.card };
                var cell = kgpui::div(base + idx).w(dp(44, dpi)).h(dp(44, dpi)).flex_none()
                    .rounded(dp(8, dpi)).foreground(p.ink, dp(23, dpi)).on_click(ACT_FACE_BASE + idx);
                if saved {
                    let s_bg = mix_color(p.primary, surf, if p.dark { 0.72 } else { 0.85 });
                    cell = cell.bg(kgpui::rgba(s_bg)).hover(kgpui::rgba(p.hover)).pressed(kgpui::rgba(p.chip))
                        .outline(kgpui::rgba(p.primary), dp(1, dpi));
                } else {
                    cell = paint_ghost(cell, p.hover, p.chip);
                }
                let _ = cells.child(cp, cell, emoji::ITEMS[idx], emoji::TERMS[idx]);
            }
        };
    }
}

fn mention_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                 sidebar: f32, available: f32, height: f32, composer_h: f32, p: const theme::Palette&, dpi: f32) {
    var hits: i64[>..] = [];
    mention_hits(st, hits);
    let can_all = mention_all_available(st);
    if hits.len == 0 && !can_all { return; }
    let limit: i64 = if height < 500 { 3 } else { 6 };
    let member_cursor = if can_all {
        if st.mention_cursor > 0 { st.mention_cursor } else { -1 }
    } else { st.mention_cursor };
    let start = if !can_all || member_cursor < 0 { 0 } else { (member_cursor / limit) * limit };
    let end = if hits.len < start + limit { hits.len } else { start + limit };
    let extra_h: i64 = if can_all { 40 } else { 0 };
    let w = if available > 292 { 268.0 } else { available - 24 };
    let h: f32 = 46 + extra_h + 40 * (end - start);
    let pa = motion::sample_popover_open(71000);
    let mx = sidebar + 12.0;
    let bot_off = (composer_h + 8.0) - 8.0 * (1.0 - pa);
    let my = height - bot_off - h;
    let surf = if p.dark { theme::hex(0x1b1b1f) } else { p.card };
    let _ = ui.container(parent, elevate_popover(kgpui::div(71000).absolute().left(dp(mx, dpi)).bottom(dp(bot_off, dpi))
        .column(0).w(dp(w, dpi)).h(dp(h, dpi)).padding(dp(8, dpi), dp(8, dpi))
        .rounded(dp(8, dpi)).bg(kgpui::rgba(surf)).outline(kgpui::rgba(popover_rim(p)), dp(1, dpi)).opacity(pa).occlude(), p.dark, dpi), "Mention") { box, b =>
        let _ = box.container(b, kgpui::div(71001).row(0).items_center().w_full().h(dp(26, dpi)).px(dp(8, dpi)), "MentionHead") { mh, mhp =>
            let _ = mh.child(mhp, kgpui::div(71002).flex_1().h(dp(18, dpi)).text_left().foreground(p.muted, dp(12, dpi)), theme::tr(st.zh, "Mention", "提醒谁看"));
            let _ = mh.child(mhp, kgpui::div(71003).h(dp(18, dpi)).text_right().foreground(p.faint, dp(11, dpi)),
                str(hits.len, theme::tr(st.zh, " members", " 位成员")));
        };
        if can_all {
            let all_active = st.mention_cursor == 0;
            let all_row = kgpui::div(71009).w_full().h(dp(40, dpi)).row(dp(9, dpi)).items_center().px(dp(8, dpi))
                .rounded(dp(6, dpi)).bg(kgpui::rgba(if all_active { mix_color(p.primary, surf, 0.80) } else { surf }))
                .hover(kgpui::rgba(p.hover)).on_click(ACT_MENTION_ALL);
            let all_row = if all_active { all_row.outline(kgpui::rgba(p.primary, 0.45), dp(1, dpi)) } else { all_row };
            let _ = box.container(b, all_row, "MentionAllRow") { ar, arp =>
                let _ = ar.child(arp, kgpui::div(71008).w(dp(28, dpi)).h(dp(28, dpi)).flex_none().rounded(dp(6, dpi))
                    .bg(kgpui::rgba(mix_color(p.primary, surf, 0.78)))
                    .outline(kgpui::rgba(p.primary, 0.55), dp(1, dpi))
                    .foreground(theme::accent_ink(st.accent, p.dark), dp(13, dpi)).font_weight(600), "@");
                let _ = ar.child(arp, kgpui::div(71007).flex_1().h(dp(22, dpi)).text_left()
                    .foreground(if all_active { p.strong } else { theme::accent_ink(st.accent, p.dark) }, dp(13, dpi)).font_weight(600),
                    theme::tr(st.zh, "All members", "所有人"));
            };
        }
        for j in start..end {
            let i = hits[j];
            let u = st.group_members[i];
            var fb_buf: u8[>..] = [];
            if u.nickname.len > 0 { fb_buf.append(u.nickname[..]); }
            else if u.account.len > 0 {
                if starts_with(u.account[..], "0x") && u.account.len > 16 { short_wallet(u.account[..], fb_buf); }
                else { fb_buf.append(u.account[..]); }
            } else { fb_buf.append(u.user_id[..]); }
            let name = chat_state::resolve_user_name(st, u.user_id[..], fb_buf[..], true);
            var label: u8[>..] = [];
            avatar_label(name, label);
            let base = 72000 + 4 * i;
            let active_m = j == member_cursor;
            var m_row = kgpui::div(base).w_full().h(dp(40, dpi)).row(dp(9, dpi)).items_center().px(dp(8, dpi))
                .rounded(dp(6, dpi)).bg(kgpui::rgba(if active_m { mix_color(p.primary, surf, 0.80) } else { surf }))
                .hover(kgpui::rgba(p.hover)).on_click(ACT_MENTION + i);
            if active_m { m_row = m_row.outline(kgpui::rgba(p.primary, 0.45), dp(1, dpi)); }
            let _ = box.container(b, m_row, "MentionMember") { row, r =>
                let _ = row.child(r, avatar_sm(base + 1, name, 28, dpi, u.user_id[..]), label[..]);
                let _ = row.child(r, kgpui::div(base + 2).flex_1().h(dp(22, dpi)).truncate().text_left().foreground(if active_m { p.strong } else { p.ink }, dp(13, dpi)), name);
                if u.account.len > 0 {
                    var acc_s: u8[>..] = [];
                    if starts_with(u.account[..], "0x") && u.account.len > 16 { short_wallet(u.account[..], acc_s); } else { acc_s.append(u.account[..]); }
                    let _ = row.child(r, kgpui::div(base + 3).w(dp(78, dpi)).h(dp(18, dpi)).truncate().text_right().foreground(p.faint, dp(11, dpi)), acc_s[..]);
                }
            };
        }
    };
}

fn face_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, active_field: i32, p: const theme::Palette&,
              dpi: f32, width: f32, height: f32, sidebar: f32, composer_h: f32) {
    let zh = st.zh;
    let cols: i64 = if width >= 482 { 10 } else if width < 170 { 3 } else { ((width - 42) / 44) as! i64 };
    let w:    f32 = 26.0 + cols * 44;
    let desired = sidebar + 16.0;
    let x = if desired < 8 { 8.0 } else if desired + w + 8 > width { width - w - 8 } else { desired };
    let pa = motion::sample_popover_open(24001);
    let bot: f32 = (composer_h + 6.0) - 8.0 * (1.0 - pa);
    let max_h = height - bot - 16.0;
    let base_h: f32 = if height >= 820 { 376.0 } else if height > 520 { 356.0 } else { 220.0 };
    let h = if max_h < 140.0 { 140.0 } else if base_h > max_h { max_h } else { base_h };
    let surf = if p.dark { theme::hex(0x1b1b1f) } else { p.card };
    let _ = ui.child(parent, kgpui::div(24000).absolute().inset(0.0).on_click(ACT_FACE_DISMISS), "", "Dismiss");
    let _ = ui.container(parent, elevate_popover(kgpui::div(24001).absolute().left(dp(x, dpi)).bottom(dp(bot, dpi))
        .w(dp(w, dpi)).h(dp(h, dpi)).column(0).rounded(dp(8, dpi)).bg(kgpui::rgba(surf))
        .outline(kgpui::rgba(popover_rim(p)), dp(1, dpi)).opacity(pa).occlude().on_click(ACT_FACE_PANEL), p.dark, dpi), "Emoji") { panel, pp =>
        let show_search = st.face_tab != 3;
        let is_filtering = st.face_tab == 0 || st.face_query.len > 0;
        if show_search {
            let fs_focused = active_field == FLD_FACE_SEARCH;
            let ph_txt = if st.react_picker_mid.len > 0 {
                theme::tr(zh, "React · Search all emoji…", "添加回应 · 搜索全部表情…")
            } else {
                theme::tr(zh, "Search all emoji…", "搜索全部表情…")
            };
            var query: u8[>..] = [];
            format_input_display(st.face_query[..], ph_txt, fs_focused, query, if fs_focused { st.preedit[..] } else { "" });
            let _ = panel.container(pp, kgpui::div(240020).row(dp(6, dpi)).items_center().h(dp(38, dpi)).w_full().px(dp(12, dpi)).flex_none()
                .bg(kgpui::rgba(p.tray)), "FaceSearchBar") { fsb, fsbp =>
                icon_box(fsb, fsbp, 916, IC_TINT_MUTED, 404, 13.5, dpi);
                let _ = fsb.child(fsbp, kgpui::div(24002).h(dp(34, dpi)).flex_1().px(dp(4, dpi)).text_left().truncate()
                    .foreground(if st.face_query.len > 0 { p.ink } else { p.faint }, dp(13, dpi))
                    .on_click(ACT_FIELD_BASE + FLD_FACE_SEARCH), query[..]);
            };
            let _ = panel.child(pp, kgpui::div(24003).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(p.line)), "");
        }
        let _ = panel.container(pp, kgpui::div(24010 + st.face_tab).column(0).w_full().flex_1().track_scroll()
            .overflow_hidden().px(dp(12, dpi)), "Emoji list") { list, lp =>
            let _ = list.child(lp, kgpui::div(24019).h(dp(8, dpi)).w_full().flex_none(), "");
            if !is_filtering && st.face_tab == 1 && st.recent_faces.len > 0 {
                let _ = list.child(lp, kgpui::div(24020).h(dp(34, dpi)).w_full().flex_none().text_left().px(dp(9, dpi))
                    .foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Recently used", "最近使用"));
                face_grid(list, lp, st, st.recent_faces[..], 26000, cols, p, dpi);
            }
            let heading = if is_filtering { theme::tr(zh, "Results", "搜索结果") }
                else if st.face_tab == 2 { theme::tr(zh, "Favorites", "收藏的表情") }
                else if st.face_tab == 3 { theme::tr(zh, "Choose favorites", "点击表情添加或取消收藏") }
                else { theme::tr(zh, "All emoji", "所有表情") };
            let _ = list.container(lp, kgpui::div(24021).row(0).h(dp(40, dpi)).w_full().px(dp(9, dpi)).flex_none().items_center(), "Title") { bar, bp =>
                let _ = bar.child(bp, kgpui::div(24022).flex_1().h(dp(24, dpi)).text_left().foreground(p.faint, dp(12, dpi)), heading);
                if !is_filtering && st.face_tab >= 2 {
                    let _ = bar.child(bp, btn_quiet(24023, ACT_FACE_TAB + (if st.face_tab == 2 { 3 } else { 2 }), false, 58, p, dpi),
                        if st.face_tab == 2 { theme::tr(zh, "Edit", "编辑") } else { theme::tr(zh, "Done", "完成") });
                }
            };
            var ids: i64[>..] = [];
            if !is_filtering && st.face_tab == 2 { ids.append(st.saved_faces[..]); }
            else {
                for i in emoji::ITEMS.len {
                    if !is_filtering || matches_query(emoji::TERMS[i], st.face_query[..]) || emoji::ITEMS[i] == st.face_query[..] { ids.push(i); }
                }
            }
            if ids.len == 0 {
                let _ = list.child(lp, kgpui::div(24024).w_full().h(dp(58, dpi)).foreground(p.muted, dp(13, dpi)),
                    if st.face_tab == 2 { theme::tr(zh, "Use Edit to add favorites", "点击编辑添加常用表情") } else { theme::tr(zh, "No matches", "没有找到相关表情") });
            }
            face_grid(list, lp, st, ids[..], 25000, cols, p, dpi);
        };
        let _ = panel.child(pp, kgpui::div(24029).w_full().h(dp(4, dpi)).flex_none().bg(kgpui::rgba(surf)), "");
        let _ = panel.child(pp, kgpui::div(24030).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
        let ft_idx: f32 = if st.face_tab == 0 { 0.0 } else if st.face_tab == 1 { 1.0 } else { 2.0 };
        let ft_x = motion::follow_scalar(motion::engine.face_tab, 18.0 + ft_idx * 49.0, 0.22);
        let _ = panel.container(pp, kgpui::div(24031).relative().row(dp(17, dpi)).h(dp(48, dpi)).flex_none().items_center().px(dp(18, dpi)).w_full(), "Tabs") { tabs, tp =>
            let _ = tabs.child(tp, kgpui::div(24039).absolute().left(dp(ft_x, dpi)).top(dp(8, dpi)).w(dp(32, dpi)).h(dp(32, dpi)).rounded(dp(8, dpi))
                .bg(kgpui::rgba(p.chip)), "");
            for t in 3 {
                let tab_el = kgpui::div(24040 + t).w(dp(32, dpi)).h(dp(32, dpi)).rounded(dp(8, dpi))
                    .hover(kgpui::rgba(p.hover))
                    .on_click(ACT_FACE_TAB + t);
                let _ = tabs.child(tp, tab_el, "", if t == 0 { theme::tr(zh, "Search", "搜索") } else if t == 1 { theme::tr(zh, "Emoji", "表情") } else { theme::tr(zh, "Favorites", "收藏") });
            }
        };
    };
}

fn picker_open(modal: i32) -> bool {
    return modal == chat_state::MODAL_ATTACHMENT || modal == chat_state::MODAL_CREATE_GRP || modal == chat_state::MODAL_MEMBERS ||
           modal == chat_state::MODAL_INVITE || modal == chat_state::MODAL_FORWARD;
}

// File chooser, paste, drag/drop and screenshots converge here. Upload only starts on Send.
fn queue_composer_attachment(st: chat_state::KChatState&, field: i32&) -> bool {
    if st.choosing_avatar || st.attachment_mid.len > 0 || st.attachment_loading || st.attachment_sending ||
       st.attachment_name.len == 0 || st.attachment_bytes.len == 0 { return false; }
    if st.attachment_image && st.attachment_thumb.len == 0 {
        var pixels: u8[>..<] = [];
        let w, h, ok = media_io::decode_image_fast(pixels, st.attachment_bytes[..], thumbnail::SIDE);
        if ok { thumbnail::build(pixels[..], w, h, false, st.attachment_thumb); }
        if st.attachment_thumb.len == 0 {
            if st.attachment_pasted {
                chat_state::clear_attachment(st);
                chat_state::notify_toast(st, theme::tr(st.zh, "Cannot preview this image", "无法预览此图片，请重新复制"));
                return false;
            }
            st.attachment_image = false;
        }
    }
    let queued = chat_state::queue_attachment(st);
    if !queued { chat_state::clear_attachment(st); }
    if st.modal == chat_state::MODAL_ATTACHMENT && queued { close_picker(st, field); }
    if st.modal == chat_state::MODAL_NONE { field = FLD_COMPOSER; }
    return queued;
}

fn paste_image_allowed(focused: bool, modal_open: bool, finding: bool, in_chats: bool, active: bool, size: i64) -> bool
    ensures composer_only: !result || (focused && !modal_open && !finding)
    ensures active_target: !result || (in_chats && active && size > 0)
    ensures accept_draft: !focused || modal_open || finding || !in_chats || !active || size <= 0 || result
{
    return focused && !modal_open && !finding && in_chats && active && size > 0;
}

fn paste_image_bytes(st: chat_state::KChatState&, field: i32&, raw: const u8[:]) -> bool {
    if !paste_image_allowed(field == FLD_COMPOSER, st.modal != chat_state::MODAL_NONE, st.finding,
                            st.nav == chat_state::NAV_CHATS, st.session.active && st.has_active_conv, raw.len) { return false; }
    if !chat_state::stage_pasted_image(st, raw) {
        chat_state::notify_toast(st, theme::tr(st.zh, "Paste a PNG or JPEG up to 8 MiB", "请粘贴不超过 8 MiB 的 PNG 或 JPEG 图片"));
        return true;
    }
    dismiss_context(st);
    st.faces_open = false;
    st.mention_start = -1;
    let _ = queue_composer_attachment(st, field);
    return true;
}

fn paste_image(st: chat_state::KChatState&, field: i32&, item: kgpui::ClipboardItem&) -> bool {
    if item.entries.len != 1 || !item.valid_item() { return false; }
    let entry = item.entries[0];
    if entry.kind != kgpui::ClipboardKind.Png && entry.kind != kgpui::ClipboardKind.Jpeg { return false; }
    return paste_image_bytes(st, field, item.bytes[entry.start..entry.end]);
}

fn open_picker(st: chat_state::KChatState&, modal: i32) {
    st.modal = modal;
    st.err_modal.clear();
    st.picker_query.clear();
    st.picker_cursor = 0;
    st.picked.clear();
    st.recipients.clear();
    if modal == chat_state::MODAL_FORWARD { chat_state::prepare_recipients(st); }
    st.fwd_target.clear();
    st.fwd_id.clear();
    st.fwd_preview.clear();
}

fn picker_visible_rows(st: const chat_state::KChatState&, out: i64[>..]&) {
    out.clear();
    let members = st.modal == chat_state::MODAL_MEMBERS;
    let forward = st.modal == chat_state::MODAL_FORWARD;
    let count = if members { st.group_members.len } else if forward { st.recipients.len } else { st.friends.len };
    for i in count {
        if !members && !forward && !eligible(st, i) { continue; }
        let id = if members { st.group_members[i].user_id[..] } else if forward { st.recipients[i].target_id[..] } else { st.friends[i].user_id[..] };
        let name = if members {
            chat_state::resolve_user_name(st, id, st.group_members[i].nickname[..], true)
        } else if forward { st.recipients[i].title[..] } else { directory_name(st, false, i) };
        let account = if members { st.group_members[i].account[..] } else if forward { st.recipients[i].account[..] } else { st.friends[i].account[..] };
        if !matches_query(name, st.picker_query[..]) && !matches_query(id, st.picker_query[..]) && !matches_query(account, st.picker_query[..]) { continue; }
        if members && id == st.session.user_id[..] { continue; }
        out.push(i);
    }
}

fn move_picker(st: chat_state::KChatState&, tree: kgpui::Tree&, delta: i64) -> bool {
    var rows: i64[>..] = [];
    picker_visible_rows(st, rows);
    if rows.len == 0 { return false; }
    var next = st.picker_cursor + delta;
    if next < 0 { next = rows.len - 1; }
    else if next >= rows.len { next = 0; }
    st.picker_cursor = next;
    reveal_row(tree, 27010 + st.modal, 30000000 + rows[next] * 4);
    return true;
}

fn picker_enter_action(st: const chat_state::KChatState&) -> i64 {
    if st.modal == chat_state::MODAL_FORWARD && st.fwd_target.len > 0 { return ACT_FORWARD; }
    var rows: i64[>..] = [];
    picker_visible_rows(st, rows);
    if rows.len > 0 {
        let idx = if st.picker_cursor >= 0 && st.picker_cursor < rows.len { rows[st.picker_cursor] } else { rows[0] };
        if st.modal == chat_state::MODAL_MEMBERS { return ACT_PICK_BASE + idx; }
        if st.modal == chat_state::MODAL_FORWARD { return ACT_PICK_BASE + idx; }
        if st.picked.len == 0 { return ACT_PICK_BASE + idx; }
    }
    if st.modal == chat_state::MODAL_CREATE_GRP || st.modal == chat_state::MODAL_INVITE {
        return ACT_SUBMIT_CREATE_GRP;
    }
    return 0;
}

fn close_picker(st: chat_state::KChatState&, field: i32&) {
    if st.modal == chat_state::MODAL_ATTACHMENT {
        chat_state::clear_attachment(st);
        st.choosing_avatar = false;
        st.choosing_group_avatar = false;
        st.file_entries.clear();
    }
    st.in_fav_search.clear();
    open_picker(st, chat_state::MODAL_NONE);
    field = if st.finding && st.nav == chat_state::NAV_CHATS { FLD_FIND }
        else if st.has_active_conv && st.nav == chat_state::NAV_CHATS { FLD_COMPOSER }
        else { FLD_NONE };
}

fn eligible(st: const chat_state::KChatState&, i: i64) -> bool {
    let uid = st.friends[i].user_id[..];
    if uid == st.session.user_id[..] { return false; }
    if st.modal == chat_state::MODAL_INVITE {
        for u in st.group_members { if u.user_id[..] == uid { return false; } }
    }
    return true;
}

fn picked_at(st: const chat_state::KChatState&, uid: const u8[:]) -> i64 {
    for i in st.picked.len { if st.picked[i].val[..] == uid { return i; } }
    return -1;
}

fn chat_picker(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, field: i32,
               p: const theme::Palette&, dpi: f32, width: f32, height: f32, sidebar: f32 = 0.0) {
    let zh = st.zh;
    let creating = st.modal == chat_state::MODAL_CREATE_GRP;
    let members = st.modal == chat_state::MODAL_MEMBERS;
    let forward = st.modal == chat_state::MODAL_FORWARD;
    let title_buf: u8[>..] = if creating { str(theme::tr(zh, "New group", "发起群聊")) }
        else if members { str(theme::tr(zh, "Group members", "群成员"), " (", st.group_members.len, ")") }
        else if forward { str(theme::tr(zh, "Forward to", "转发给")) }
        else { str(theme::tr(zh, "Invite friends", "邀请好友")) };
    let title = title_buf[..];
    let stage_w = if sidebar > 0.0 && width > sidebar + 420.0 { width - sidebar } else { width };
    let w = if members { if stage_w > 600 { 560.0 } else { stage_w - 32 } } else if stage_w > 464 { 432.0 } else { stage_w - 32 };
    let max_h = if height > 560 { 496.0 } else { height - 64 };
    let row_cnt = if members { st.group_members.len } else if forward { st.recipients.len } else { st.friends.len };
    let chrome_h: f32 = if members { 166.0 } else if creating || forward { 244.0 } else { 200.0 };
    let wh = chrome_h + (if row_cnt > 0 { row_cnt } else { 1 }) * 52.0;
    let min_h: f32 = if members { 268.0 } else { 300.0 };
    let h = if wh < min_h { min_h } else if wh > max_h { max_h } else { wh };
    let ma = motion::sample_modal_open(st.modal);
    let modal_x = if sidebar > 0.0 && width > sidebar + 420.0 { sidebar + (stage_w - w) / 2.0 } else { (width - w) / 2.0 };
    let modal_y = (height - h) / 2.0 + 10.0 * (1.0 - ma);
    let _ = ui.child(parent, kgpui::div(27000).absolute().inset(0.0).bg(kgpui::rgba(theme::hex(0x000000), modal_scrim_alpha(p.dark, ma))).on_click(ACT_MODAL_CLOSE), "", "Dismiss");
    let _ = ui.container(parent, elevate_modal(kgpui::div(27001).absolute().left(dp(modal_x, dpi)).top(dp(modal_y, dpi))
        .w(dp(w, dpi)).h(dp(h, dpi)).column(dp(10, dpi)).padding(dp(18, dpi), dp(18, dpi)).rounded(dp(12, dpi))
        .bg(kgpui::rgba(if p.dark { theme::hex(0x16161a) } else { p.card })).outline(kgpui::rgba(p.line_strong), dp(1, dpi)).opacity(ma).occlude().on_click(ACT_FACE_PANEL), p.dark, dpi), "ChatPicker") { panel, pp =>
        let _ = panel.container(pp, kgpui::div(27002).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)), "Title") { row, r =>
            let hdr_ic: i64 = if forward { 911 } else if creating { 901 } else if members { 901 } else { 902 };
            icon_box(row, r, hdr_ic, IC_TINT_ACCENT, 500, 16.0, dpi);
            let _ = row.child(r, kgpui::div(27003).flex_1().text_left().h(dp(24, dpi)).font_weight(600).foreground(p.strong, dp(15.5, dpi)), title);
            let _ = row.child(r, kgpui::div(27004).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover))
                .on_click(ACT_MODAL_CLOSE), "");
        };
        let _ = panel.child(pp, kgpui::div(270029).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
        var display: u8[>..] = [];
        if creating {
            format_input_display(st.in_group_name[..], theme::tr(zh, "Group name", "输入群聊名称"), field == FLD_GROUP_NAME, display, if field == FLD_GROUP_NAME { st.preedit[..] } else { "" });
            let _ = panel.child(pp, input_el(904, FLD_GROUP_NAME, field, st.in_group_name.len > 0, p, dpi).h(dp(34, dpi)), display[..]);
        } else if forward {
            let _ = panel.container(pp, kgpui::div(27005).row(dp(8, dpi)).items_center().h(dp(38, dpi)).w_full().px(dp(10, dpi))
                .rounded(dp(8, dpi)).bg(kgpui::rgba(p.tray))
                .outline(kgpui::rgba(p.line), dp(1, dpi)), "FwdQuote") { fq, fqp =>
                icon_box(fq, fqp, 910, IC_TINT_MUTED, 501, 13.5, dpi);
                var fwd_clean: u8[>..] = [];
                message::single_line_preview(st.fwd_preview[..], fwd_clean, 140);
                let _ = fq.child(fqp, kgpui::div(270051).flex_1().h(dp(20, dpi)).truncate().overflow_hidden().text_left().foreground(p.ink, dp(12.5, dpi)), fwd_clean[..]);
            };
        }
        display.clear();
        format_input_display(st.picker_query[..], theme::tr(zh, "Search name or wallet", "搜索名称或钱包地址"), field == FLD_PICKER, display, if field == FLD_PICKER { st.preedit[..] } else { "" });
        let _ = panel.child(pp, input_el(27006, FLD_PICKER, field, st.picker_query.len > 0, p, dpi).h(dp(34, dpi)).pl(dp(28, dpi)), display[..]);
        let modal_surf = if p.dark { theme::hex(0x16161a) } else { p.card };
        let count = if members { st.group_members.len } else if forward { st.recipients.len } else { st.friends.len };
        let _ = panel.container(pp, kgpui::div(27010 + st.modal).column(0).flex_1().w_full().track_scroll().overflow_hidden(), "Options") { list, lp =>
            var shown:  i64 = 0;
            var kb_pos: i64 = 0;
            for i in count {
                if !members && !forward && !eligible(st, i) { continue; }
                let id = if members { st.group_members[i].user_id[..] } else if forward { st.recipients[i].target_id[..] } else { st.friends[i].user_id[..] };
                let name = if members {
                    chat_state::resolve_user_name(st, id, st.group_members[i].nickname[..], true)
                } else if forward { st.recipients[i].title[..] } else { directory_name(st, false, i) };
                let account = if members { st.group_members[i].account[..] } else if forward { st.recipients[i].account[..] } else { st.friends[i].account[..] };
                if !matches_query(name, st.picker_query[..]) && !matches_query(id, st.picker_query[..]) && !matches_query(account, st.picker_query[..]) { continue; }
                shown += 1;
                let selected = if forward { st.fwd_target[..] == id && st.fwd_channel == st.recipients[i].channel_type } else { picked_at(st, id) >= 0 };
                let me = members && id == st.session.user_id[..];
                let kb_focus = !me && st.picker_cursor == kb_pos;
                if !me { kb_pos += 1; }
                let base = 30000000 + i * 4;
                let row_rest = if selected { p.chip } else if kb_focus { p.hover } else { modal_surf };
                var item = if me {
                    kgpui::div(base).row(dp(8, dpi)).items_center().px(dp(8, dpi)).h(dp(52, dpi)).flex_none().w_full().rounded(dp(8, dpi)).bg(kgpui::rgba(modal_surf))
                } else {
                    paint_tone(kgpui::div(base).row(dp(8, dpi)).items_center().px(dp(8, dpi)).h(dp(52, dpi)).flex_none().w_full().rounded(dp(8, dpi)),
                        base, row_rest, if selected { p.chip } else { p.hover }, p.chip).on_click(ACT_PICK_BASE + i)
                };
                if kb_focus && !selected { item = item.outline(kgpui::rgba(p.primary, 0.35), dp(1, dpi)); }
                let _ = list.container(lp, item, "Option") { row, r =>
                    var label: u8[>..] = [];
                    avatar_label(name, label);
                    let face = avatar(base + 1, name, dpi, id);
                    if !forward || st.recipients[i].channel_type != 2 || !group_avatar(row, r, st, id, base + 1, 4, 36, dpi) {
                        let _ = row.child(r, if members && !me { face.on_click(ACT_MEMBER_PROFILE + i) } else { face }, label[..]);
                    }
                    var acc_disp: u8[>..] = [];
                    if forward && st.recipients[i].channel_type == 2 { acc_disp.append(theme::tr(zh, "Group", "群聊")); }
                    else if account.len > 0 {
                        if starts_with(account, "0x") && account.len > 18 { short_wallet(account, acc_disp); }
                        else { acc_disp.append(account); }
                    } else { acc_disp.append(id); }
                    let base_detail = acc_disp[..];
                    let role = if members { st.group_members[i].role } else { 0 };
                    let muted_m = members && st.group_members[i].is_mute;
                    let role_tag = if role == 2 { theme::tr(zh, "Owner", "群主") } else if role == 1 { theme::tr(zh, "Admin", "管理员") } else { "" };
                    let sub_line: u8[>..] = if members && muted_m && role_tag.len > 0 { str(base_detail, " · ", role_tag, " · ", theme::tr(zh, "Muted", "已禁言")) }
                        else if members && muted_m { str(base_detail, " · ", theme::tr(zh, "Muted", "已禁言")) }
                        else if members && role_tag.len > 0 { str(base_detail, " · ", role_tag) }
                        else { str(base_detail) };
                    let _ = row.container(r, kgpui::div(base + 2).flex_1().column(0).h(dp(38, dpi)), "Identity") { info, ip =>
                        let _ = info.child(ip, kgpui::div(31000000 + i * 2).w_full().h(dp(21, dpi)).text_left().truncate().foreground(p.ink, dp(14, dpi)), name);
                        let _ = info.child(ip, kgpui::div(31000001 + i * 2).w_full().h(dp(17, dpi)).text_left().truncate()
                            .foreground(if muted_m { p.amber_ink } else { p.muted }, dp(11, dpi)), sub_line[..]);
                    };
                    if members {
                        if !me && st.group_role == 2 && role != 2 {
                            let _ = row.child(r, paint_tone(kgpui::div(35500000 + i).w(dp(52, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 35500000 + i, p.tray, p.hover, p.chip)
                                .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                                .foreground(theme::accent_ink(st.accent, p.dark), dp(11, dpi)).font_weight(500).on_click(ACT_OWNER_BASE + i),
                                if st.confirm_owner[..] == id { theme::tr(zh, "Sure?", "确认转让") } else { theme::tr(zh, "Owner", "转群主") });
                            let _ = row.child(r, paint_tone(kgpui::div(33000000 + i).w(dp(56, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 33000000 + i, p.tray, p.hover, p.chip)
                                .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                                .foreground(p.ink, dp(11, dpi)).font_weight(500).on_click(ACT_ADMIN_BASE + i),
                                if st.confirm_admin[..] == id { theme::tr(zh, "Sure?", "确认更改") }
                                else if role == 1 { theme::tr(zh, "Demote", "撤管理") } else { theme::tr(zh, "Admin", "设管理") });
                        }
                        if !me && st.group_role >= 1 && role < st.group_role {
                            let _ = row.child(r, paint_tone(kgpui::div(34500000 + i).w(dp(44, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 34500000 + i, p.tray, p.hover, p.chip)
                                .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                                .foreground(if muted_m { p.green_ink } else { p.amber_ink }, dp(11, dpi)).font_weight(500).on_click(ACT_MEMBER_MUTE_BASE + i),
                                if muted_m { theme::tr(zh, "Unmute", "解禁") } else { theme::tr(zh, "Mute", "禁言") });
                            let _ = row.child(r, paint_tone(kgpui::div(34000000 + i).w(dp(44, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), 34000000 + i, p.tray, p.hover, p.chip)
                                .outline(kgpui::rgba(p.danger, 0.42), dp(1, dpi))
                                .foreground(p.danger, dp(11, dpi)).font_weight(500).on_click(ACT_KICK_MEMBER_BASE + i),
                                if st.confirm_kick[..] == id { theme::tr(zh, "Sure?", "确认") } else { theme::tr(zh, "Kick", "移出") });
                        }
                    }
                    if me {
                        let _ = row.child(r, kgpui::div(base + 3).h(dp(22, dpi)).px(dp(7, dpi)).rounded(dp(6, dpi)).bg(kgpui::rgba(p.tray)).foreground(p.muted, dp(11.5, dpi)), theme::tr(zh, "Me", "我"));
                    } else if members {
                        let _ = row.child(r, paint_tone(kgpui::div(base + 3).w(dp(26, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)), base + 3, modal_surf, p.hover, p.chip)
                            .foreground(p.muted, dp(13, dpi)).on_click(ACT_PICK_BASE + i), "@");
                    } else if selected {
                        let _ = row.child(r, kgpui::div(30500000 + i).w(dp(20, dpi)).h(dp(20, dpi)).rounded_full()
                            .bg(kgpui::rgba(p.primary)), "");
                    } else {
                        let _ = row.child(r, kgpui::div(base + 3).w(dp(20, dpi)).h(dp(20, dpi)).rounded_full()
                            .outline(kgpui::rgba(p.line_strong), dp(1.5, dpi)), "");
                    }
                };
            }
            if shown == 0 {
                let _ = list.child(lp, field_label(27020, p, dpi), theme::tr(zh, "No matches", "暂无可选项"));
            }
        };
        if st.err_modal.len > 0 {
            let _ = panel.child(pp, kgpui::div(27021).h(dp(20, dpi)).w_full().truncate().foreground(p.danger, dp(12, dpi)), st.err_modal[..]);
        }
        if !members {
            let _ = panel.child(pp, kgpui::div(27024).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
            let _ = panel.container(pp, kgpui::div(27022).row(dp(8, dpi)).items_center().w_full().h(dp(38, dpi)), "Confirm") { row, r =>
                var summary: u8[>..] = [];
                if forward {
                    for c in st.recipients {
                        if c.target_id[..] == st.fwd_target[..] && c.channel_type == st.fwd_channel {
                            summary.append(theme::tr(zh, "To: ", "已选："));
                            summary.append(c.title[..]);
                        }
                    }
                } else { summary.append(str(theme::tr(zh, "Selected ", "已选 "), st.picked.len)); }
                let _ = row.child(r, kgpui::div(27023).flex_1().text_left().h(dp(20, dpi)).truncate().foreground(p.muted, dp(13, dpi)), summary[..]);
                let _ = row.child(r, btn_w(906, ACT_MODAL_CLOSE, false, 72, p, dpi), theme::tr(zh, "Cancel", "取消"));
                let confirm = btn_w(905, if forward { ACT_FORWARD } else { ACT_SUBMIT_CREATE_GRP }, true, 84, p, dpi);
                let disabled = kgpui::div(905).w(dp(84, dpi)).h(dp(36, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.line), dp(1, dpi)).foreground(p.faint, dp(13, dpi));
                let _ = row.child(r, if forward && st.fwd_target.len == 0 { disabled } else { confirm },
                    if forward { theme::tr(zh, "Forward", "转发") } else if creating { theme::tr(zh, "Create", "创建") } else { theme::tr(zh, "Invite", "邀请") });
            };
        }
    };
}

fn history_match(st: const chat_state::KChatState&, m: const chat_state::ChatMessage&) -> bool {
    return chat_state::history_match(st, m, trim(st.find_query[..]));
}

fn history_excerpt(m: const chat_state::ChatMessage&, query: const u8[:], out: u8[>..]&) {
    chat_state::history_excerpt(m, query, out);
}

fn highlight_match(ui: kgpui::Elements&, index: i64, query: const u8[:], color: kgpui::Color) {
    if index < 0 || index >= ui.records.len || query.len == 0 { return; }
    let rec = ui.records[index];
    var text: u8[>..] = [];
    text.append(ui.bytes[rec.text..rec.name]);
    var term: u8[..128] = "";
    chat_state::set128(term, query);
    if term.len == 0 { return; }
    to_lower(text[..]);
    to_lower(term[..]);
    let pos = find(text[..], term[..]);
    if pos < 0 { return; }
    let is_light_fg = (color.r as i32 + color.g + color.b) > 380;
    let hl_bg = if is_light_fg { mix_color(color, theme::hex(0x161c2b), 0.76) } else { mix_color(color, theme::hex(0xffffff), 0.84) };
    let span = kgpui::TextHighlight { pos, pos + term.len, kgpui::HighlightStyle { has_color: true, color: color, has_background: true, background: hl_bg, .. } };
    if kgpui::valid_highlights(ui.bytes[rec.text..rec.name], [span]) {
        // Measure glyph advances for the coloured runs. Nowrap labels only
        // supply a total width, which separates mixed CJK and Latin text.
        ui.records[index].element = rec.element.whitespace_normal().line_clamp(1);
        let _ = ui.styled_text(index, [span]);
    }
}

fn search_tab(ui: kgpui::Elements&, parent: i64, id: i64, action: i64, title: const u8[:],
              selected: bool, fill: bool, p: const theme::Palette&, dpi: f32, draw_bar: bool = true, accent: i32 = theme::ACCENT_BLUE) {
    let tab = kgpui::div(id).column(0).items_center().h(dp(34, dpi)).pb(dp(2, dpi)).rounded(dp(4, dpi))
        .hover(kgpui::rgba(p.hover)).on_click(action);
    let _ = ui.container(parent, if fill { tab.flex_1() } else { tab.w(dp(56, dpi)) }, "SearchTab") { item, t =>
        let _ = item.child(t, kgpui::div(900000 + id).h(dp(29, dpi)).w_full().truncate()
            .foreground(if selected { theme::accent_ink(accent, p.dark) } else { p.muted }, dp(13, dpi)), title);
        if selected && draw_bar {
            let _ = item.child(t, kgpui::div(940000 + id).h(dp(2, dpi)).w(dp(24, dpi)).rounded(dp(1, dpi)).bg(kgpui::rgba(p.primary)), "");
        }
    };
}

// The same result index identifies a local message or a paged archive match.
// The UI may load more history or receive new messages between key presses.
// Only the message ID survives a frame, never the combined index.
fn history_indices(st: const chat_state::KChatState&, matches: i64[>..]&) {
    for pos in st.messages.len {
        let i = st.messages.len - 1 - pos;
        if history_match(st, st.messages[i]) { matches.push(i); }
    }
    for index in st.search_hits.len { matches.push(st.messages.len + index); }
}

fn history_position(st: const chat_state::KChatState&, matches: const i64[:]) -> i64 {
    if st.find_focus.len == 0 { return -1; }
    for pos in matches.len {
        let i = matches[pos];
        if i < st.messages.len {
            if st.messages[i].msg_id[..] == st.find_focus[..] { return pos; }
        } else if st.search_hits[i - st.messages.len].msg_id[..] == st.find_focus[..] { return pos; }
    }
    return -1;
}

fn move_history(st: chat_state::KChatState&, step: i64) -> bool {
    var matches: i64[>..] = [];
    history_indices(st, matches);
    if matches.len == 0 { return false; }
    let pos = history_position(st, matches[..]);
    let next = if pos < 0 { if step < 0 { matches.len - 1 } else { 0 } } else { pos + step };
    if next < 0 || next >= matches.len { return false; }
    let i = matches[next];
    st.find_focus = if i < st.messages.len { st.messages[i].msg_id } else { st.search_hits[i - st.messages.len].msg_id };
    st.find_reveal = true;
    return true;
}

fn history_enter(st: const chat_state::KChatState&) -> i64 {
    var matches: i64[>..] = [];
    history_indices(st, matches);
    if matches.len == 0 { return 0; }
    let pos = history_position(st, matches[..]);
    if pos < 0 && st.find_focus.len > 0 { return 0; }
    let i = matches[if pos < 0 { 0 } else { pos }];
    return if i < st.messages.len { ACT_LOCATE + i } else { ACT_ARCHIVE + i - st.messages.len };
}

fn result_day(st: const chat_state::KChatState&, i: i64) -> i64 {
    return chat_state::history_day(if i < st.messages.len { st.messages[i].msg_time }
        else { st.search_hits[i - st.messages.len].msg_time });
}

fn photo_history(list: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, matches: const i64[:],
                 p: const theme::Palette&, dpi: f32, now: i64, width: f32) {
    let cols = if width < 224 { 1 } else { ((width - 30) / 98) as! i64 };
    let size = (width - 36 - 6 * (cols - 1)) / cols;
    var start: i64 = 0;
    while start < matches.len {
        let day = result_day(st, matches[start]);
        let _ = list.child(parent, kgpui::div(6100000000 + start).w_full().max_w(dp(width, dpi)).h(dp(36, dpi)).flex_none().px(dp(16, dpi))
            .text_left().foreground(p.muted, dp(12.5, dpi)).font_weight(500), chat_state::history_date(day, now, st.zh));
        while start < matches.len && result_day(st, matches[start]) == day {
            var end = start + 1;
            while end < matches.len && end - start < cols && result_day(st, matches[end]) == day { end += 1; }
            let _ = list.container(parent, kgpui::div(6200000000 + start).row(dp(6, dpi)).w_full().max_w(dp(width, dpi)).h(dp(size + 6, dpi))
                .flex_none().px(dp(18, dpi)), "PhotoRow") { row, r =>
                for pos in start..end {
                    let i = matches[pos];
                    let remote = i >= st.messages.len;
                    let m = if remote { st.search_hits[i - st.messages.len] } else { st.messages[i] };
                    let action = if remote { ACT_ARCHIVE + i - st.messages.len } else { ACT_LOCATE + i };
                    let tile = kgpui::div(6300000000 + i).w(dp(size, dpi)).h(dp(size, dpi)).flex_none().rounded(dp(5, dpi));
                    let selected = st.find_focus.len > 0 && st.find_focus[..] == m.msg_id[..];
                    let _ = row.child(r, (if selected { tile.outline(kgpui::rgba(p.primary), dp(2, dpi)) }
                         else { tile.outline(kgpui::rgba(if p.dark { theme::hex(0xffffff) } else { p.line_strong }, if p.dark { 0.16 } else { 1.0 }), dp(1, dpi)) })
                        .bg(kgpui::rgba(p.sidebar)).hover(kgpui::rgba(p.hover)).truncate().foreground(p.muted, dp(12, dpi))
                        .on_click(action), if m.file_name.len > 0 { m.file_name[..] } else { theme::tr(st.zh, "Photo", "图片") }, m.file_name[..]);
                }
            };
            start = end;
        }
    }
}

fn history_modal_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, field: i32,
                       p: const theme::Palette&, dpi: f32, now: i64, width: f32, height: f32) {
    let zh = st.zh;
    let w: f32 = if width > 744.0 { 680.0 } else if width > 420.0 { width - 64.0 } else { width - 24.0 };
    let h: f32 = if height > 668.0 { 600.0 } else if height > 380.0 { height - 68.0 } else { height - 24.0 };
    let ma = motion::sample_modal_open(12);
    let mx = (width - w) / 2.0;
    let my = (height - h) / 2.0 + 10.0 * (1.0 - ma);
    let modal_surf = if p.dark { theme::hex(0x16161a) } else { p.card };
    let _ = ui.child(parent, kgpui::div(27990).absolute().inset(0.0)
        .bg(kgpui::rgba(theme::hex(0x000000), modal_scrim_alpha(p.dark, ma)))
        .on_click(ACT_FIND), "", "Dismiss");
    let _ = ui.container(parent, elevate_modal(kgpui::div(27991).absolute().left(dp(mx, dpi)).top(dp(my, dpi))
        .w(dp(w, dpi)).h(dp(h, dpi)).column(0).rounded(dp(12, dpi)).overflow_hidden()
        .bg(kgpui::rgba(modal_surf)).outline(kgpui::rgba(p.line_strong), dp(1, dpi))
        .opacity(ma).occlude().on_click(ACT_FACE_PANEL), p.dark, dpi), "ChatHistoryModal") { panel, pp =>
        let _ = panel.container(pp, kgpui::div(27992).row(dp(8, dpi)).items_center().w_full().h(dp(48, dpi)).px(dp(18, dpi)).flex_none(), "HistoryModalHeader") { hdr, hp =>
            icon_box(hdr, hp, 930, IC_TINT_ACCENT, 502, 16.0, dpi);
            let _ = hdr.child(hp, kgpui::div(27993).flex_1().h(dp(24, dpi)).text_left().truncate()
                .foreground(p.strong, dp(15.5, dpi)).font_weight(600),
                str(theme::tr(zh, "Chat history · ", "聊天记录 · "), st.active_title[..]));
            let _ = hdr.child(hp, kgpui::div(27903).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi))
                .hover(kgpui::rgba(p.hover)).on_click(ACT_FIND), "");
        };
        let _ = panel.child(pp, kgpui::div(27994).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
        search_results(panel, pp, st, field, p, dpi, now, w);
        let _ = panel.child(pp, kgpui::div(27995).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
        let _ = panel.container(pp, kgpui::div(27996).row(dp(12, dpi)).items_center().justify_between().w_full().h(dp(34, dpi)).px(dp(18, dpi)).flex_none()
            .bg(kgpui::rgba(p.tray)), "HistoryModalFooter") { ft, fp =>
            let _ = ft.child(fp, kgpui::div(27997).flex_1().h(dp(18, dpi)).text_left().truncate()
                .foreground(p.faint, dp(11.5, dpi)),
                theme::tr(zh, "↑↓ Navigate · ↵ Jump to message · Esc Close", "↑↓ 切换记录 · ↵ 定位到聊天 · Esc 关闭"));
        };
    };
}

fn search_results(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, field: i32,
                  p: const theme::Palette&, dpi: f32, now: i64, width: f32) {
    let zh = st.zh;
    let col_w = if width > 780 { 760.0 } else { width };
    let row_surf = if p.dark { theme::hex(0x16161a) } else { p.card };
    var matches: i64[>..] = [];
    history_indices(st, matches);
    let _ = ui.container(parent, kgpui::div(279000).column(0).items_center().w_full().flex_none(), "FindTopWrap") { ftw, ftwp =>
        let _ = ftw.container(ftwp, kgpui::div(27900).row(dp(8, dpi)).items_center().w_full().max_w(dp(col_w, dpi)).h(dp(50, dpi)).px(dp(18, dpi)), "FindInChat") { bar, b =>
            let find_focused = field == FLD_FIND && st.modal == chat_state::MODAL_NONE;
            var query: u8[>..] = [];
            format_input_display(st.find_query[..], theme::tr(zh, "Message, sender or filename", "搜索消息、发送人或文件名"), find_focused, query, if find_focused { st.preedit[..] } else { "" });
            let _ = bar.container(b, kgpui::div(27909).relative().flex_1().h(dp(34, dpi)), "FindBox") { fbox, fx =>
                let f_rim = if find_focused { p.primary } else { p.line_strong };
                let fdiv = kgpui::div(27901).w_full().h_full().pl(dp(28, dpi)).pr(dp(if st.find_query.len > 0 { 26 } else { 8 }, dpi)).rounded(dp(8, dpi))
                    .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(f_rim), dp(1, dpi)).text_left().truncate()
                    .foreground(if st.find_query.len > 0 { p.ink } else { p.faint }, dp(13, dpi)).on_click(ACT_FIELD_BASE + FLD_FIND);
                let _ = fbox.child(fx, fdiv, query[..]);
                if st.find_query.len > 0 {
                    let _ = fbox.child(fx, paint_tone(kgpui::div(27902).absolute().right(dp(6, dpi)).top(dp(8, dpi)).w(dp(18, dpi)).h(dp(18, dpi))
                         .rounded_full(), 27902, p.chip, p.line_strong, p.muted).on_click(ACT_FIND_CLEAR), "");
                }
            };
        };
        let find_bar_x = motion::follow_scalar(motion::engine.find_tab, 18.0 + (st.find_tab as f32) * 60.0 + 16.0, 0.24);
        let _ = ftw.container(ftwp, kgpui::div(27906).relative().row(dp(4, dpi)).items_center().w_full().max_w(dp(col_w, dpi)).h(dp(34, dpi)).px(dp(18, dpi)), "Categories") { tabs, t =>
            for i in 4 {
                let name = if i == 0 { theme::tr(zh, "All", "全部") } else if i == 1 { theme::tr(zh, "Photos", "图片") }
                    else if i == 2 { theme::tr(zh, "Files", "文件") } else { theme::tr(zh, "Links", "链接") };
                let selected = i == st.find_tab;
                search_tab(tabs, t, 27910 + i, ACT_FIND_TAB + i, name, selected, false, p, dpi, false, st.accent);
            }
            let _ = tabs.child(t, kgpui::div(27914).flex_1().h(dp(20, dpi)).truncate().text_right().foreground(p.muted, dp(12, dpi)),
                str(matches.len, theme::tr(zh, " results", " 条记录")));
            let _ = tabs.child(t, kgpui::div(27919).absolute().left(dp(find_bar_x, dpi)).bottom(dp(0, dpi))
                .w(dp(24, dpi)).h(dp(2.5, dpi)).rounded_full().bg(kgpui::rgba(p.primary)), "");
        };
    };
    let _ = ui.child(parent, kgpui::div(27908).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(p.line)), "");
    let _ = ui.container(parent, kgpui::div(27905).column(0).items_center().track_scroll().overflow_hidden().flex_1().w_full(), "HistoryResults") { list, l =>
        if st.find_tab == 1 {
            photo_history(list, l, st, matches[..], p, dpi, now, col_w);
        } else {
            var previous: i64 = -2;
            for i in matches {
                let remote = i >= st.messages.len;
                let m = if remote { st.search_hits[i - st.messages.len] } else { st.messages[i] };
                let action = if remote { ACT_ARCHIVE + i - st.messages.len } else { ACT_LOCATE + i };
                let base = 6400000000 + 16 * i;
                let day = chat_state::history_day(m.msg_time);
                if day != previous {
                    previous = day;
                    let _ = list.child(l, kgpui::div(6100000000 + i).w_full().max_w(dp(col_w, dpi)).h(dp(34, dpi)).flex_none().px(dp(18, dpi))
                        .text_left().foreground(p.muted, dp(12, dpi)).font_weight(500), chat_state::history_date(day, now, zh));
                }
                let name = if m.is_send { st.session.nickname[..] } else { chat_state::resolve_user_name(st, m.sender_id[..], if m.channel_type == 1 && st.active_title.len > 0 { st.active_title[..] } else { m.sender_name[..] }, m.channel_type == 2) };
                let h_seed = if m.is_send { st.session.user_id[..] } else if m.sender_id.len > 0 { m.sender_id[..] } else { name };
                var initials: u8[>..] = [];
                avatar_label(name, initials);
                var stamp: u8[>..] = [];
                chat_state::format_time_short(m.msg_time, stamp);
                let is_focused = st.find_focus.len > 0 && st.find_focus[..] == m.msg_id[..];
                let _ = list.container(l, kgpui::div(base).relative().row(dp(12, dpi)).items_center().w_full().max_w(dp(col_w - 16, dpi)).flex_none().h(dp(78, dpi)).px(dp(14, dpi))
                    .rounded(dp(8, dpi)).bg(kgpui::rgba(if is_focused { p.chip } else { row_surf }))
                    .hover(kgpui::rgba(p.hover)).on_click(action), "HistoryResult") { row, r =>
                    let _ = row.child(r, kgpui::div(base + 9).absolute().left(dp(62, dpi)).right(dp(14, dpi)).bottom(0.0)
                        .h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
                    let _ = row.child(r, avatar(base + 6, name, dpi, h_seed), initials[..]);
                    let _ = row.container(r, kgpui::div(base + 3).column(dp(6, dpi)).justify_center().flex_1().h(dp(56, dpi)), "HistorySummary") { col, c =>
                        let _ = col.container(c, kgpui::div(base + 4).row(dp(8, dpi)).items_center().h(dp(18, dpi)).w_full(), "Sender") { meta, v =>
                            let hit_label = meta.child(v, kgpui::div(base + 5).flex_1().h_full().truncate().text_left().foreground(p.muted, dp(12, dpi)), name);
                            highlight_match(meta, hit_label, trim(st.find_query[..]), theme::accent_ink(st.accent, p.dark));
                            if is_focused {
                                let _ = meta.child(v, kgpui::div(base + 12).h(dp(18, dpi)).px(dp(6, dpi)).rounded(dp(4, dpi))
                                    .bg(kgpui::rgba(p.tray))
                                    .outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                                    .foreground(p.muted, dp(10.5, dpi)).font_weight(500), theme::tr(zh, "↵ Locate", "↵ 定位"));
                            }
                            let _ = meta.child(v, kgpui::div(base + 7).w(dp(44, dpi)).h_full().text_right().foreground(p.muted, dp(11.5, dpi)).font_mono(), stamp[..]);
                        };
                        let _ = col.container(c, kgpui::div(base + 13).row(dp(10, dpi)).items_center().h(dp(30, dpi)).w_full(), "HistoryBody") { body_row, br =>
                            var summary: u8[>..] = [];
                            if m.file_name.len > 0 {
                                summary.append(m.file_name[..]);
                            } else { history_excerpt(m, trim(st.find_query[..]), summary); }
                            let hit_label = body_row.child(br, kgpui::div(base + 8).h(dp(22, dpi)).flex_1().truncate().text_left().foreground(p.ink, dp(13.5, dpi)), summary[..]);
                            highlight_match(body_row, hit_label, trim(st.find_query[..]), theme::accent_ink(st.accent, p.dark));
                            if m.file_name.len > 0 {
                                if m.file_size > 0 {
                                    let _ = body_row.child(br, kgpui::div(base + 14).h(dp(18, dpi)).px(dp(4, dpi)).foreground(p.muted, dp(11.5, dpi)).font_mono(), file_size_label(m.file_size));
                                }
                                let photo = m.msg_type[..] == message::MSG_IMG;
                                let ext = file_extension(m);
                                let tint = if photo { 0x1e273c } else if ext[..] == "PDF" { 0xdc4c3e } else { 0x3b67c4 };
                                let _ = body_row.child(br, kgpui::div(if photo { 6300000000 + i } else { base + 10 }).w(dp(40, dpi)).h(dp(28, dpi)).rounded(dp(5, dpi))
                                    .bg(kgpui::rgba(theme::hex(tint)))
                                    .outline(kgpui::rgba(if p.dark { theme::hex(0xffffff) } else { p.line_strong }, if p.dark { 0.18 } else { 1.0 }), dp(1, dpi))
                                    .foreground(theme::hex(0xffffff), dp(10, dpi)).font_weight(600), if photo { theme::tr(zh, "IMG", "图片") } else if ext.len > 0 { ext[..] } else { theme::tr(zh, "FILE", "文件") });
                            }
                        };
                    };
                };
            }
        }
        let more = chat_state::search_cursor(st) > 0;
        let loading = st.history_busy || st.search_tag.len > 0 || (more && st.search_due > 0);
        if matches.len == 0 && !loading && !st.search_error {
            let _ = list.child(l, kgpui::div(27904).h(dp(72, dpi)).w_full().foreground(p.muted, dp(13, dpi)),
                if more { theme::tr(zh, "No matches in loaded history", "已加载的记录中没有匹配消息") } else { theme::tr(zh, "No matching messages", "没有找到匹配消息") });
        }
        if loading || more || st.search_error {
            let link = kgpui::div(27932).w_full().h(dp(42, dpi)).flex_none().foreground(theme::accent_ink(st.accent, p.dark), dp(13, dpi));
            let caption = if loading { theme::tr(zh, "Loading…", "加载中…") }
                else if st.search_error { theme::tr(zh, "Search failed · Retry", "查找失败，点击重试") }
                else if st.search_before > 0 { theme::tr(zh, "More matches", "更多匹配记录") }
                else { theme::tr(zh, "Search earlier messages", "查找更早的消息") };
            let _ = list.child(l, if loading { link } else { link.on_click(ACT_SEARCH_MORE) }, caption);
        }
    };
}

fn reveal_row(tree: kgpui::Tree&, list: i64, id: i64) {
    motion::cancel_scroll(list);
    var panel = kgpui::Rect { .. };
    var item = kgpui::Rect { .. };
    for n in tree.nodes {
        if n.id == list { panel = n.bounds; }
        if n.id == id { item = n.bounds; }
    }
    if item.h <= 0 || panel.h <= 0 { return; }
    let results = kgpui::scroll_handle(list);
    var y = results.offset(tree).y;
    if item.y < panel.y { y += panel.y - item.y; }
    else if item.y + item.h > panel.y + panel.h { y += panel.y + panel.h - item.y - item.h; }
    let _ = results.set_offset(tree, kgpui::Point { 0, y });
}

// Resolve by stable message ID only after layout. History prepends change row indices.
fn position_history(st: chat_state::KChatState&, tree: kgpui::Tree&) {
    if st.search_reveal && st.nav == chat_state::NAV_CHATS {
        st.search_reveal = false;
        var rows: SearchRow[>..] = [];
        search_rows(st, rows);
        let pos = search_position(st, rows[..]);
        if pos >= 0 { reveal_row(tree, 212, rows[pos].node); }
    }
    if st.nav != chat_state::NAV_CHATS || !st.has_active_conv { return; }
    if st.finding {
        if st.find_reset {
            motion::cancel_scroll(27905);
            let _ = kgpui::scroll_handle(27905).set_offset(tree, kgpui::Point { 0, st.find_offset });
            st.find_reset = false;
        }
        if st.find_reveal {
            st.find_reveal = false;
            var matches: i64[>..] = [];
            history_indices(st, matches);
            let pos = history_position(st, matches[..]);
            if pos < 0 { return; }
            let i = matches[pos];
            let id = if st.find_tab == 1 { 6300000000 + i } else { 6400000000 + 16 * i };
            reveal_row(tree, 27905, id);
            st.find_offset = kgpui::scroll_handle(27905).offset(tree).y;
        }
        return;
    }
    if st.scroll_restore_pending && !st.jump_pending {
        st.scroll_restore_pending = false;
        motion::cancel_scroll(230);
        let _ = kgpui::scroll_handle(230).set_offset(tree, kgpui::Point { 0, st.scroll_restore_y });
        return;
    }
    if !st.jump_pending { return; }
    st.jump_pending = false;
    motion::cancel_scroll(230);
    let handle = kgpui::scroll_handle(230);
    if st.located.len == 0 { let _ = handle.set_offset(tree, kgpui::Point { 0, 0 }); return; }
    var id: i64 = -1;
    for i in st.messages.len {
        if st.messages[i].msg_id[..] == st.located[..] && chat_state::in_current_chat(st, st.messages[i]) { id = 100000 + 16 * i; break; }
    }
    var view = kgpui::Rect { .. };
    var row = kgpui::Rect { .. };
    for n in tree.nodes {
        if n.id == 230 { view = n.bounds; }
        if n.id == id { row = n.bounds; }
    }
    if row.h <= 0 || view.h <= 0 { chat_state::reset_location(st); return; }
    let inset = if view.h > row.h { (view.h - row.h) / 2 } else { 0.0 };
    let y = handle.offset(tree).y + view.y + inset - row.y;
    let _ = handle.set_offset(tree, kgpui::Point { 0, y });
}

fn profile_popover_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                         p: const theme::Palette&, dpi: f32, width: f32, height: f32) {
    let zh = st.zh;
    let uid = st.profile_pop_uid[..];
    if uid.len == 0 { return; }
    let is_self = uid == st.session.user_id[..];
    let fi = if !is_self { chat_state::friend_index(st, uid) } else { -1 };
    let is_friend = fi >= 0;
    let is_online = is_self || chat_state::is_user_online(st, uid);

    var disp_name: u8[>..] = [];
    if is_self {
        disp_name.append(if st.session.nickname.len > 0 { st.session.nickname[..] } else { uid });
    } else if is_friend {
        let f = st.friends[fi];
        let fnm = if f.display_name.len > 0 { f.display_name[..] } else if f.nickname.len > 0 { f.nickname[..] } else { uid };
        disp_name.append(fnm);
    } else if st.profile_pop_name.len > 0 {
        disp_name.append(st.profile_pop_name[..]);
    } else {
        disp_name.append(uid);
    }

    var grp_nick: u8[>..] = [];
    var grp_role: i32     = 0;
    var in_grp = false;
    if st.active_ch_type == 2 {
        for gm in st.group_members {
            if gm.user_id[..] == uid {
                in_grp = true;
                grp_role = gm.role;
                if gm.display_name.len > 0 && gm.display_name[..] != disp_name[..] {
                    grp_nick.append(gm.display_name[..]);
                }
                break;
            }
        }
    }

    var note_str: u8[>..] = [];
    if is_friend && st.friends[fi].display_name.len > 0 && st.friends[fi].nickname.len > 0 && st.friends[fi].display_name[..] != st.friends[fi].nickname[..] {
        note_str.append(st.friends[fi].nickname[..]);
    }

    let extra_rows: f32 = (if note_str.len > 0 { 26.0 } else { 0.0 }) + (if grp_nick.len > 0 { 26.0 } else { 0.0 });
    let w:          f32 = 296.0;
    let h:          f32 = 196.0 + extra_rows;
    let ax = if st.profile_pop_x >= 0.0 { st.profile_pop_x + RAIL_W + 12.0 } else { (width - w) * 0.5 };
    let ay = if st.profile_pop_y >= 0.0 { st.profile_pop_y - 12.0 } else { (height - h) * 0.5 };
    var left = if ax + w + 12.0 <= width { ax } else { ax - w - 32.0 };
    var top = if ay + h + 12.0 <= height { ay } else { height - h - 12.0 };
    if left < 12.0 { left = 12.0; }
    if top < 12.0 { top = 12.0; }

    let pop_a = motion::sample_popover_open(29601);
    let pop_bg = if p.dark { theme::hex(0x1b1b20) } else { p.card };
    let pop_ctrl = if p.dark { theme::hex(0x25252b) } else { theme::hex(0xf2f4f8) };

    var init_lbl: u8[>..] = [];
    avatar_label(disp_name[..], init_lbl);

    let sub_tag = if is_self { theme::tr(zh, "You · Online", "我自己 · 在线") }
        else if is_friend {
        if is_online { theme::tr(zh, "Friend · Online", "好友 · 在线") }
        else { theme::tr(zh, "Friend · Offline", "好友 · 离线") }
    } else if in_grp {
        if grp_role >= 2 { theme::tr(zh, "Group Owner", "群主") }
        else if grp_role == 1 { theme::tr(zh, "Group Admin", "群管理员") }
        else { theme::tr(zh, "Group Member", "群成员") }
    } else { theme::tr(zh, "User", "用户") };

    let _ = ui.child(parent, kgpui::div(29600).absolute().inset(0.0).on_click(ACT_PROFILE_POP_CLOSE), "", "DismissProfile");
    let _ = ui.container(parent, elevate_popover(kgpui::div(29601).absolute()
        .left(dp(left, dpi)).top(dp(top - 6.0 * (1.0 - pop_a), dpi))
        .w(dp(w, dpi)).h(dp(h, dpi)).column(dp(10, dpi)).padding(dp(16, dpi), dp(14, dpi))
        .rounded(dp(12, dpi)).bg(kgpui::rgba(pop_bg)).outline(kgpui::rgba(popover_rim(p)), dp(1, dpi))
        .opacity(pop_a).occlude().on_click(ACT_FACE_PANEL), p.dark, dpi), "ProfilePopover") { card, cp =>
        // Header: Avatar + Name + Online/Relation badge
        let _ = card.container(cp, kgpui::div(296015).row(dp(12, dpi)).items_center().w_full().h(dp(54, dpi)), "ProfHead") { hd, hp =>
            let _ = hd.child(hp, avatar_sm(29602, disp_name[..], 50, dpi, uid), init_lbl[..]);
            let _ = hd.container(hp, kgpui::div(296025).column(dp(4, dpi)).justify_center().flex_1().h(dp(46, dpi)).items_start(), "ProfTitleCol") { tc, tp =>
                let _ = tc.child(tp, kgpui::div(29603).w_full().h(dp(22, dpi)).text_left().truncate()
                    .foreground(p.strong, dp(15.5, dpi)).font_weight(600), disp_name[..]);
                let _ = tc.container(tp, kgpui::div(29604).row(dp(6, dpi)).items_center().h(dp(18, dpi)), "ProfStatus") { sr, sp =>
                    let dot_c = if is_online { p.green_ink } else { p.faint };
                    let _ = sr.child(sp, kgpui::div(296041).w(dp(7, dpi)).h(dp(7, dpi)).rounded_full().bg(kgpui::rgba(dot_c)), "");
                    let _ = sr.child(sp, kgpui::div(29605).h(dp(18, dpi)).text_left()
                        .foreground(if is_online { p.green_ink } else { p.muted }, dp(12, dpi)), sub_tag);
                };
            };
        };
        let _ = card.child(cp, kgpui::div(296055).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
        // Meta rows: ID/Wallet + optional Nickname / Group nickname
        let _ = card.container(cp, kgpui::div(296058).column(dp(6, dpi)).w_full().flex_1(), "ProfMeta") { pm, mp =>
            let _ = pm.container(mp, kgpui::div(296059).row(dp(6, dpi)).items_center().w_full().h(dp(22, dpi)), "ProfIdRow") { ir, ip =>
                let _ = ir.child(ip, kgpui::div(296060).w(dp(48, dpi)).h(dp(18, dpi)).flex_none().text_left().foreground(p.muted, dp(11.5, dpi)), "ID");
                let _ = ir.child(ip, kgpui::div(29606).flex_1().h(dp(18, dpi)).text_left().truncate()
                    .foreground(p.ink, dp(11.5, dpi)).font_mono(), uid);
                let pop_cp_el = paint_tone(kgpui::div(29607).px(dp(8, dpi)).h(dp(22, dpi)).flex_none().rounded(dp(5, dpi)), 29607, pop_ctrl, p.hover, p.chip)
                    .on_click(ACT_PROFILE_POP_COPY_ID);
                icon_btn(ir, ip, pop_cp_el, 909, IC_TINT_ACCENT, 400, theme::tr(zh, "Copy", "复制"), theme::accent_ink(st.accent, p.dark), 11.0, 11.0, 500, dpi);
            };
            if note_str.len > 0 {
                let _ = pm.container(mp, kgpui::div(296080).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi)), "ProfNickRow") { nr, np =>
                    let _ = nr.child(np, kgpui::div(296081).w(dp(48, dpi)).h(dp(18, dpi)).flex_none().text_left().foreground(p.muted, dp(11.5, dpi)), theme::tr(zh, "Name", "昵称"));
                    let _ = nr.child(np, kgpui::div(29608).flex_1().h(dp(18, dpi)).text_left().truncate().foreground(p.ink, dp(12, dpi)), note_str[..]);
                };
            }
            if grp_nick.len > 0 {
                let _ = pm.container(mp, kgpui::div(296090).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi)), "ProfGrpRow") { gr, gp =>
                    let _ = gr.child(gp, kgpui::div(296091).w(dp(48, dpi)).h(dp(18, dpi)).flex_none().text_left().foreground(p.muted, dp(11.5, dpi)), theme::tr(zh, "Alias", "群昵称"));
                    let _ = gr.child(gp, kgpui::div(29609).flex_1().h(dp(18, dpi)).text_left().truncate().foreground(p.ink, dp(12, dpi)), grp_nick[..]);
                };
            }
        };
        let _ = card.child(cp, kgpui::div(296095).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
        // Action buttons footer
        let _ = card.container(cp, kgpui::div(296098).row(dp(8, dpi)).items_center().w_full().h(dp(34, dpi)), "ProfActions") { af, ap =>
            if is_self {
                let pe_el = paint_tone(kgpui::div(29610).flex_1().h(dp(32, dpi)).rounded(dp(8, dpi)), 29610, pop_ctrl, p.hover, p.chip)
                    .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).on_click(ACT_PROFILE_POP_SETTINGS);
                icon_btn(af, ap, pe_el, 913, IC_TINT_INK, 401, theme::tr(zh, "Edit Profile", "编辑资料"), p.ink, 12.5, 13.0, 500, dpi);
            } else if is_friend {
                let _ = af.child(ap, paint_tone(kgpui::div(29611).w(dp(88, dpi)).h(dp(32, dpi)).rounded(dp(8, dpi)), 29611, pop_ctrl, p.hover, p.chip)
                    .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).foreground(p.ink, dp(12.5, dpi)).font_weight(500)
                    .on_click(ACT_PROFILE_POP_FULL), theme::tr(zh, "Details", "查看详情"));
                let pm_el = paint_tone(kgpui::div(29610).flex_1().h(dp(32, dpi)).rounded(dp(8, dpi)), 29610, p.primary, p.primary_hover, p.primary_pressed)
                    .on_click(ACT_PROFILE_POP_CHAT);
                icon_btn(af, ap, pm_el, 907, IC_TINT_WHITE, 401, theme::tr(zh, "Message", "发消息"), p.on_primary, 12.5, 13.5, 600, dpi);
            } else {
                let pa_el = paint_tone(kgpui::div(29612).flex_1().h(dp(32, dpi)).rounded(dp(8, dpi)), 29612, p.primary, p.primary_hover, p.primary_pressed)
                    .on_click(ACT_PROFILE_POP_ADD);
                icon_btn(af, ap, pa_el, 902, IC_TINT_WHITE, 402, theme::tr(zh, "Add Friend", "加为好友"), p.on_primary, 12.5, 13.5, 600, dpi);
            }
        };
    };
}

fn photo_gallery_pos(st: const chat_state::KChatState&) -> i64, i64 {
    var pos:   i64 = 0;
    var total: i64 = 0;
    for i in st.messages.len {
        let m = st.messages[i];
        if chat_state::in_current_chat(st, m) && !m.is_recalled && m.msg_type[..] == message::MSG_IMG && starts_with(m.file_url[..], "attachment:") {
            total += 1;
            if m.msg_id[..] == st.attachment_mid[..] { pos = total; }
        }
    }
    return pos, total;
}

fn attachment_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, field: i32,
                    p: const theme::Palette&, dpi: f32, width: f32, height: f32) {
    let zh = st.zh;
    let preview = st.attachment_name.len > 0;
    let received = st.attachment_mid.len > 0;
    let ma = motion::sample_modal_open(st.modal);

    // WeChat-aligned immersive dark image viewer for viewing chat photos (zero AI / bloat)
    if received && preview && st.attachment_image && !st.choosing_avatar {
        let gpos, gtotal = photo_gallery_pos(st);
        let glass_bg = kgpui::rgba(theme::hex(0x1e1e24), 0.90);
        let glass_hv = kgpui::rgba(theme::hex(0xffffff), 0.14);
        let glass_pr = kgpui::rgba(theme::hex(0xffffff), 0.22);
        let glass_bd = kgpui::rgba(theme::hex(0xffffff), 0.14);
        let ink_w = theme::hex(0xf4f4f7);
        let ink_sub = theme::hex(0xa1a1aa);

        let _ = ui.child(parent, kgpui::div(28000).absolute().inset(0.0)
            .bg(kgpui::rgba(theme::hex(0x101014), 0.93 * ma)).on_click(ACT_MODAL_CLOSE), "", "LightboxScrim");
        let _ = ui.container(parent, kgpui::div(28001).absolute().inset(0.0).opacity(ma), "PhotoLightbox") { lb, lbp =>
            // Image stage (edge-to-edge between minimal top bar and floating bottom pill)
            let stage_hint = if st.attachment_loading { theme::tr(zh, "Loading image…", "正在加载原图…") } else { "" };
            let _ = lb.child(lbp, kgpui::div(28006).absolute().left(0.0).right(0.0)
                .top(dp(48, dpi)).bottom(dp(74, dpi))
                .foreground(ink_sub, dp(14, dpi)), stage_hint);

            // Minimal floating top bar: image index pill + filename/size on left, circular close on right
            let _ = lb.container(lbp, kgpui::div(28002).absolute().left(0.0).right(0.0).top(0.0)
                .h(dp(48, dpi)).px(dp(18, dpi)).row(dp(10, dpi)).items_center(), "LightboxTop") { top, tp =>
                if gtotal > 1 && gpos > 0 {
                    let _ = top.child(tp, kgpui::div(28038).h(dp(22, dpi)).px(dp(8, dpi)).flex_none().rounded_full()
                        .bg(kgpui::rgba(theme::hex(0xffffff), 0.10)).foreground(ink_w, dp(11.5, dpi)).font_mono(),
                        str(gpos, " / ", gtotal));
                }
                let sz_txt: u8[>..] = if st.attachment_loading && st.async_att_dl_size > 0 { file_size_label(st.async_att_dl_size) }
                    else { file_size_label(st.attachment_bytes.len) };
                let meta_lbl: u8[>..] = if sz_txt.len > 0 { str(st.attachment_name[..], "  ·  ", sz_txt[..]) }
                    else { str(st.attachment_name[..]) };
                let _ = top.child(tp, kgpui::div(28004).flex_1().h(dp(20, dpi)).truncate().text_left()
                    .foreground(ink_sub, dp(12, dpi)), meta_lbl[..]);
                let _ = top.child(tp, kgpui::div(28005).w(dp(32, dpi)).h(dp(32, dpi)).flex_none().rounded_full()
                    .bg(kgpui::rgba(theme::hex(0xffffff), 0.08)).hover(glass_hv).pressed(glass_pr)
                    .outline(glass_bd, dp(1, dpi))
                    .on_click(ACT_MODAL_CLOSE), "", theme::tr(zh, "Close (Esc)", "关闭 (Esc)"));
            };

            // Edge-floating prev / next circular arrows when conversation has multiple photos
            if gtotal > 1 {
                let mid_y = if height > 120.0 { (height - 40.0) * 0.5 } else { 40.0 };
                let _ = lb.child(lbp, kgpui::div(28034).absolute().left(dp(20, dpi)).top(dp(mid_y, dpi))
                    .w(dp(40, dpi)).h(dp(40, dpi)).rounded_full()
                    .bg(glass_bg).hover(kgpui::rgba(theme::hex(0x32323c), 0.94)).pressed(glass_pr)
                    .outline(glass_bd, dp(1, dpi))
                    .on_click(ACT_PHOTO_PREV), "", theme::tr(zh, "Previous (←)", "上一张 (←)"));
                let _ = lb.child(lbp, kgpui::div(28035).absolute().right(dp(20, dpi)).top(dp(mid_y, dpi))
                    .w(dp(40, dpi)).h(dp(40, dpi)).rounded_full()
                    .bg(glass_bg).hover(kgpui::rgba(theme::hex(0x32323c), 0.94)).pressed(glass_pr)
                    .outline(glass_bd, dp(1, dpi))
                    .on_click(ACT_PHOTO_NEXT), "", theme::tr(zh, "Next (→)", "下一张 (→)"));
            }

            // Centered floating dark frosted pill toolbar (Zoom · Reset · Rotate · Copy · Save)
            let _ = lb.container(lbp, kgpui::div(280070).absolute().left(0.0).right(0.0).bottom(dp(22, dpi))
                .h(dp(42, dpi)).row(0).items_center().justify_center(), "LightboxBarWrap") { bw, bwp =>
                let _ = bw.container(bwp, elevate_popover(kgpui::div(28007).row(dp(2, dpi)).items_center()
                    .h(dp(42, dpi)).px(dp(10, dpi)).rounded_full().bg(glass_bg)
                    .outline(glass_bd, dp(1, dpi)).occlude().on_click(ACT_FACE_PANEL), true, dpi), "LightboxPill") { bar, bp =>
                    let _ = bar.child(bp, kgpui::div(28031).w(dp(32, dpi)).h(dp(32, dpi)).flex_none().rounded_full()
                        .hover(glass_hv).pressed(glass_pr)
                        .on_click(ACT_PHOTO_ZOOM_OUT), "", theme::tr(zh, "Zoom out (-)", "缩小 (-)"));
                    let _ = bar.child(bp, kgpui::div(28032).w(dp(50, dpi)).h(dp(28, dpi)).flex_none().rounded(dp(6, dpi))
                        .hover(glass_hv).pressed(glass_pr).foreground(ink_w, dp(12, dpi)).font_mono()
                        .on_click(ACT_PHOTO_ZOOM_RESET), str(st.photo_zoom, "%"), theme::tr(zh, "Reset / 1:1 (0)", "重置/切换比例 (0)"));
                    let _ = bar.child(bp, kgpui::div(28033).w(dp(32, dpi)).h(dp(32, dpi)).flex_none().rounded_full()
                        .hover(glass_hv).pressed(glass_pr)
                        .on_click(ACT_PHOTO_ZOOM_IN), "", theme::tr(zh, "Zoom in (+)", "放大 (+)"));
                    let _ = bar.child(bp, kgpui::div(28039).w(dp(1, dpi)).h(dp(16, dpi)).mx(dp(4, dpi)).flex_none()
                        .bg(kgpui::rgba(theme::hex(0xffffff), 0.14)), "");
                    let _ = bar.child(bp, kgpui::div(28036).w(dp(34, dpi)).h(dp(34, dpi)).flex_none().rounded_full()
                        .hover(glass_hv).pressed(glass_pr).on_click(ACT_PHOTO_ROTATE), "", theme::tr(zh, "Rotate 90° (R)", "顺时针旋转 90° (R)"));
                    let _ = bar.child(bp, kgpui::div(28040).w(dp(1, dpi)).h(dp(16, dpi)).mx(dp(4, dpi)).flex_none()
                        .bg(kgpui::rgba(theme::hex(0xffffff), 0.14)), "");
                    let _ = bar.child(bp, kgpui::div(28037).w(dp(34, dpi)).h(dp(34, dpi)).flex_none().rounded_full()
                        .hover(glass_hv).pressed(glass_pr).on_click(ACT_PHOTO_COPY), "", theme::tr(zh, "Copy image (⌘C)", "复制图片 (⌘C)"));
                    if st.attachment_loading {
                        let _ = bar.child(bp, kgpui::div(28010).w(dp(34, dpi)).h(dp(34, dpi)).flex_none().rounded_full()
                            .opacity(0.40), "", theme::tr(zh, "Loading…", "加载中…"));
                    } else {
                        let _ = bar.child(bp, kgpui::div(28010).w(dp(34, dpi)).h(dp(34, dpi)).flex_none().rounded_full()
                            .hover(glass_hv).pressed(glass_pr).on_click(ACT_FILE_CONFIRM), "", theme::tr(zh, "Save to Downloads (⌘S)", "保存到下载 (⌘S)"));
                    }
                };
            };

            if st.err_modal.len > 0 {
                let _ = lb.child(lbp, kgpui::div(28019).absolute().left(dp(24, dpi)).right(dp(24, dpi)).bottom(dp(74, dpi))
                    .h(dp(22, dpi)).truncate().foreground(p.danger, dp(12, dpi)), st.err_modal[..]);
            }
        };
        return;
    }

    let is_send_img = preview && st.attachment_image && !st.choosing_avatar;
    let w = if is_send_img {
        if width > 720 { 620.0 } else if width > 540 { width - 96 } else { width - 48 }
    } else if width > 540 { 500.0 } else { width - 48 };
    let h = if is_send_img {
        if height > 620 { 540.0 } else if height > 540 { height - 80 } else { height - 64 }
    } else if height > 540 { 476.0 } else { height - 64 };
    let mx = (width - w) / 2.0;
    let my = (height - h) / 2.0 + 10.0 * (1.0 - ma);
    let _ = ui.child(parent, kgpui::div(28000).absolute().inset(0.0).bg(kgpui::rgba(theme::hex(0x000000), modal_scrim_alpha(p.dark, ma))).on_click(ACT_MODAL_CLOSE), "", "Dismiss");
    let _ = ui.container(parent, elevate_modal(kgpui::div(28001).absolute().left(dp(mx, dpi)).top(dp(my, dpi))
        .w(dp(w, dpi)).h(dp(h, dpi)).column(dp(10, dpi)).padding(dp(18, dpi), dp(18, dpi)).rounded(dp(12, dpi))
        .bg(kgpui::rgba(if p.dark { theme::hex(0x16161a) } else { p.card })).outline(kgpui::rgba(p.line_strong), dp(1, dpi)).opacity(ma).occlude().on_click(ACT_FACE_PANEL), p.dark, dpi), "Attachment") { panel, pp =>
        let _ = panel.container(pp, kgpui::div(28002).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)), "Header") { row, r =>
            if !received && !preview && !st.attachment_pasted {
                let _ = row.child(r, btn_quiet(28003, ACT_FILE_BACK, false, 68, p, dpi).foreground(p.ink, dp(12, dpi)), theme::tr(zh, "← Back", "← 返回"));
            }
            let head_title: u8[>..] = if st.choosing_avatar { str(theme::tr(zh, "Profile photo · center crop", "更换头像 · 居中裁剪")) }
                else if received { str(st.attachment_name[..]) }
                else if preview { str(if st.attachment_image { theme::tr(zh, "Send image to ", "发送图片给 ") } else { theme::tr(zh, "Send file to ", "发送文件给 ") }, st.active_title[..]) }
                else { str(theme::tr(zh, "Choose attachment", "选择图片或文件")) };
            let _ = row.child(r, kgpui::div(28004).flex_1().h(dp(24, dpi)).truncate().text_left().foreground(p.strong, dp(15, dpi)).font_weight(600),
                head_title[..]);
            let _ = row.child(r, kgpui::div(28005).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover))
                .on_click(ACT_MODAL_CLOSE), "");
        };
        let _ = panel.child(pp, kgpui::div(280029).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
        if preview {
            let body_hint = if st.attachment_loading { theme::tr(zh, "Loading preview…", "正在加载预览…") }
                else if st.attachment_image { "" }
                else { theme::tr(zh, "Document", "文件") };
            let _ = panel.child(pp, kgpui::div(28006).flex_1().w_full().rounded(dp(8, dpi))
                .bg(kgpui::rgba(if p.dark { theme::hex(0x0e0e11) } else { theme::hex(0xf2f2f5) }))
                .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).foreground(p.muted, dp(15, dpi)), body_hint);
            let _ = panel.child(pp, kgpui::div(28021).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
            let _ = panel.container(pp, kgpui::div(28007).row(dp(8, dpi)).h(dp(44, dpi)).items_center().w_full(), "SendOrSave") { row, r =>
                let _ = row.container(r, kgpui::div(280080).column(dp(2, dpi)).flex_1().h(dp(36, dpi)), "FileMeta") { fm, fmp =>
                    let _ = fm.child(fmp, kgpui::div(28008).w_full().text_left().truncate().h(dp(19, dpi)).foreground(p.ink, dp(13, dpi)), st.attachment_name[..]);
                    let sz_txt: u8[>..] = if st.attachment_loading && st.async_att_dl_size > 0 { file_size_label(st.async_att_dl_size) }
                        else { file_size_label(st.attachment_bytes.len) };
                    let _ = fm.child(fmp, kgpui::div(28009).w_full().text_left().h(dp(15, dpi)).foreground(p.muted, dp(11, dpi)).font_mono(), sz_txt[..]);
                };
                let _ = row.child(r, btn_w(28020, ACT_MODAL_CLOSE, false, 68, p, dpi), theme::tr(zh, "Cancel", "取消"));
                let confirm = btn_w(28010, ACT_FILE_CONFIRM, true, 92, p, dpi);
                let disabled_att = kgpui::div(28010).w(dp(92, dpi)).h(dp(36, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.chip)).outline(kgpui::rgba(p.line), dp(1, dpi)).foreground(p.faint, dp(13, dpi));
                let is_disabled = st.attachment_loading || st.attachment_sending || (st.attachment_pasted && !st.attachment_image);
                let cta_lbl = if st.attachment_sending {
                    if st.choosing_avatar { theme::tr(zh, "Saving…", "保存中…") } else { theme::tr(zh, "Sending…", "发送中…") }
                } else if st.attachment_loading { theme::tr(zh, "Loading…", "加载中…") }
                else if st.choosing_avatar { theme::tr(zh, "Save", "保存头像") }
                else if received { theme::tr(zh, "Save", "保存到下载") }
                else { theme::tr(zh, "Add to draft", "加入草稿") };
                let _ = row.child(r, if is_disabled { disabled_att } else { confirm }, cta_lbl);
            };
        } else {
            let _ = panel.child(pp, kgpui::div(28011).w_full().h(dp(20, dpi)).truncate().text_left().foreground(p.muted, dp(12, dpi)), st.file_folder[..]);
            var display: u8[>..] = [];
            format_input_display(st.picker_query[..], theme::tr(zh, "Find in this folder", "搜索当前目录"), field == FLD_PICKER, display, if field == FLD_PICKER { st.preedit[..] } else { "" });
            let _ = panel.child(pp, input_el(28012, FLD_PICKER, field, st.picker_query.len > 0, p, dpi).h(dp(34, dpi)).pl(dp(28, dpi)), display[..]);
            var total: i64 = 0;
            let _ = panel.container(pp, kgpui::div(28013).column(0).flex_1().w_full().track_scroll().overflow_hidden(), "Files") { list, lp =>
                for i in st.file_entries.len {
                    let entry = st.file_entries[i];
                    if !matches_query(entry.name[..], st.picker_query[..]) { continue; }
                    total += 1;
                    if total <= st.file_page * 80 || total > (st.file_page + 1) * 80 { continue; }
                    let _ = list.child(lp, kgpui::div(36000000 + i).w_full().h(dp(36, dpi)).flex_none().px(dp(8, dpi)).rounded(dp(6, dpi)).hover(kgpui::rgba(p.hover)).text_left().truncate()
                        .foreground(if entry.directory { p.strong } else { p.ink }, dp(14, dpi)).on_click(ACT_LOCAL_FILE + i),
                        str(if entry.directory { "▸   " } else { "     " }, entry.name[..]));
                }
                if total == 0 { let _ = list.child(lp, field_label(28014, p, dpi), theme::tr(zh, "No files", "没有可选文件")); }
            };
            let _ = panel.container(pp, kgpui::div(28015).row(dp(6, dpi)).w_full().h(dp(28, dpi)).items_center(), "Page") { row, r =>
                let _ = row.child(r, kgpui::div(28016).flex_1().h(dp(20, dpi)).text_left().foreground(p.muted, dp(12, dpi)), theme::tr(zh, "Up to 8 MiB", "单个文件不超过 8 MiB"));
                if st.file_page > 0 { let _ = row.child(r, btn_quiet(28017, ACT_FILE_PREV, false, 68, p, dpi), theme::tr(zh, "Prev", "上一页")); }
                if total > (st.file_page + 1) * 80 { let _ = row.child(r, btn_quiet(28018, ACT_FILE_NEXT, false, 68, p, dpi), theme::tr(zh, "Next", "下一页")); }
            };
        }
        if st.err_modal.len > 0 {
            let _ = panel.child(pp, kgpui::div(28019).w_full().h(dp(20, dpi)).truncate().foreground(p.danger, dp(12, dpi)), st.err_modal[..]);
        }
    };
}

fn screen_perm_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                     p: const theme::Palette&, dpi: f32, width: f32, height: f32) {
    let zh = st.zh;
    let w: f32 = if width > 480 { 420.0 } else { width - 48.0 };
    let mic = st.modal == chat_state::MODAL_MIC_PERM;
    let speech = st.modal == chat_state::MODAL_SPEECH_PERM;
    let setup = st.modal == chat_state::MODAL_VOICE_SETUP;
    let screen = st.modal == chat_state::MODAL_SCREEN_PERM;
    let first = screen && !st.screen_access_requested;
    let cloud = st.voice_engine == voice::ENGINE_ZHIPU;
    let h: f32 = if w < 360 { 284.0 } else { 248.0 };
    let ma = motion::sample_modal_open(st.modal);
    let mx = (width - w) * 0.5;
    let my = (height - h) * 0.5 + 10.0 * (1.0 - ma);
    let _ = ui.child(parent, kgpui::div(29700).absolute().inset(0.0)
        .bg(kgpui::rgba(theme::hex(0x000000), modal_scrim_alpha(p.dark, ma))).on_click(ACT_MODAL_CLOSE), "", "DismissPerm");
    let _ = ui.container(parent, elevate_modal(kgpui::div(29701).absolute().left(dp(mx, dpi)).top(dp(my, dpi))
        .w(dp(w, dpi)).h(dp(h, dpi)).column(dp(12, dpi)).padding(dp(22, dpi), dp(20, dpi)).rounded(dp(12, dpi))
        .bg(kgpui::rgba(if p.dark { theme::hex(0x16161a) } else { p.card }))
        .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).opacity(ma).occlude().on_click(ACT_FACE_PANEL), p.dark, dpi), "ScreenPermModal") { panel, pp =>
        let _ = panel.container(pp, kgpui::div(29702).row(dp(8, dpi)).items_center().w_full().h(dp(26, dpi)), "PermHead") { row, r =>
            icon_box(row, r, if screen { 933 } else { 935 }, IC_TINT_ACCENT, 503, 16.5, dpi);
            let _ = row.child(r, kgpui::div(29703).flex_1().h(dp(24, dpi)).text_left().truncate()
                .foreground(p.strong, dp(15.5, dpi)).font_weight(600),
                if mic { theme::tr(zh, "Microphone access", "允许使用麦克风") }
                else if speech { theme::tr(zh, "Speech recognition", "允许系统语音识别") }
                else if setup { theme::tr(zh, "Set up dictation", "设置语音输入") }
                else { theme::tr(zh, "Screen capture access", "允许截取屏幕") });
            let _ = row.child(r, kgpui::div(29704).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover))
                .on_click(ACT_MODAL_CLOSE), "");
        };
        let _ = panel.child(pp, kgpui::div(29705).w_full().min_h(dp(42, dpi)).text_left().whitespace_normal()
            .foreground(p.ink, dp(13, dpi)),
            if mic { theme::tr(zh, "The microphone records your speech only when you start dictation. Review the draft before sending.", "开始语音输入时才会使用麦克风。识别结果会插入草稿，确认后再发送。") }
            else if speech { theme::tr(zh, "System dictation uses Apple Speech. You can also use a local model in Voice settings.", "系统识别需要使用 Apple 语音识别服务。也可以在语音设置中使用本地模型。") }
            else if setup && cloud { theme::tr(zh, "Cloud transcription sends audio to your configured provider. Add an API key first.", "云端识别会将录音发送到配置的服务商，请先配置 API 密钥。") }
            else if setup { theme::tr(zh, "No compatible engine is ready. Choose system speech or install whisper-cli and a model for offline input.", "当前没有可用的识别引擎。可选择系统识别，或安装 whisper-cli 和离线模型。") }
            else { theme::tr(zh, "Select and annotate an area of the screen. No microphone access is needed. Review the image before sending.", "截图需要读取屏幕画面，无需麦克风。框选后可以标注和预览，确认后再发送。") });
        let _ = panel.child(pp, kgpui::div(29706).w_full().min_h(dp(34, dpi)).text_left().whitespace_normal()
            .foreground(p.muted, dp(12, dpi)),
            if setup { theme::tr(zh, "Your draft is preserved. Return to the chat to start dictation.", "草稿会保留，设置好后请返回会话开始语音输入。") }
            else if first { theme::tr(zh, "Continue to the macOS permission request.", "点击继续，在系统提示中允许 KChat 录制屏幕。") }
            else if screen { theme::tr(zh, "Enable KChat in Screen & System Audio Recording. Retry or restart if prompted.", "在「录屏与系统录音」中开启 KChat 后重试。如系统提示，请重新启动应用。") }
            else { theme::tr(zh, "Allow KChat in Privacy & Security, then tap the mic again.", "在「隐私与安全性」中允许 KChat 访问，返回后再次点击麦克风。") });
        let _ = panel.child(pp, kgpui::div(29707).flex_1().w_full(), "");
        let _ = panel.container(pp, kgpui::div(29708).row(dp(8, dpi)).items_center().justify_end().w_full().h(dp(36, dpi)), "PermFoot") { foot, fp =>
            let _ = foot.child(fp, btn_w(29709, ACT_MODAL_CLOSE, false, 76, p, dpi), theme::tr(zh, "Later", "稍后"));
            if screen && !first {
                let _ = foot.child(fp, btn_w(29711, ACT_RETRY_SCREEN, false, 68, p, dpi), theme::tr(zh, "Retry", "重试"));
            }
            let _ = foot.child(fp, btn_w(29710, if first { ACT_RETRY_SCREEN } else { ACT_OPEN_SCREEN_PERM }, true, 124, p, dpi),
                if first { theme::tr(zh, "Continue", "继续") } else if setup { theme::tr(zh, "Settings", "前往设置") }
                else { theme::tr(zh, "Open Settings", "打开系统设置") });
        };
    };
}

fn read_detail_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                     p: const theme::Palette&, dpi: f32, width: f32, height: f32, sidebar: f32 = 0.0) {
    let zh = st.zh;
    let stage_w = if sidebar > 0.0 && width > sidebar + 420.0 { width - sidebar } else { width };
    let w = if stage_w > 500 { 460.0 } else { stage_w - 32 };
    let max_rows = if st.read_users.len > st.unread_users.len { st.read_users.len } else { st.unread_users.len };
    let natural_h: f32 = 128.0 + (if max_rows > 0 { max_rows } else { 1 }) * 44.0;
    let max_h = if height > 500 { 440.0 } else { height - 64 };
    let h = if natural_h < 220.0 { 220.0 } else if natural_h > max_h { max_h } else { natural_h };
    let ma = motion::sample_modal_open(st.modal);
    let modal_x = if sidebar > 0.0 && width > sidebar + 420.0 { sidebar + (stage_w - w) / 2.0 } else { (width - w) / 2.0 };
    let modal_y = (height - h) / 2.0 + 10.0 * (1.0 - ma);
    let _ = ui.child(parent, kgpui::div(28500).absolute().inset(0.0).bg(kgpui::rgba(theme::hex(0x000000), modal_scrim_alpha(p.dark, ma))).on_click(ACT_MODAL_CLOSE), "", "Dismiss");
    let _ = ui.container(parent, elevate_modal(kgpui::div(28501).absolute().left(dp(modal_x, dpi)).top(dp(modal_y, dpi))
        .w(dp(w, dpi)).h(dp(h, dpi)).column(dp(10, dpi)).padding(dp(18, dpi), dp(18, dpi)).rounded(dp(12, dpi))
        .bg(kgpui::rgba(if p.dark { theme::hex(0x16161a) } else { p.card })).outline(kgpui::rgba(p.line_strong), dp(1, dpi)).opacity(ma).occlude().on_click(ACT_FACE_PANEL), p.dark, dpi), "ReadDetailModal") { panel, pp =>
        let _ = panel.container(pp, kgpui::div(28502).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)), "Header") { row, r =>
            let total_recips = st.read_users.len + st.unread_users.len;
            let denom = if total_recips > 0 { total_recips } else if st.read_detail_mem > 1 { (st.read_detail_mem - 1) as i64 } else { st.read_detail_mem as i64 };
            icon_box(row, r, 904, IC_TINT_GREEN, 504, 16.5, dpi);
            let _ = row.child(r, kgpui::div(28503).flex_1().text_left().h(dp(24, dpi)).font_weight(600).foreground(p.strong, dp(15.5, dpi)),
                str(theme::tr(zh, "Read receipts", "消息已读详情"), " (", st.read_detail_cnt, "/", denom, ")"));
            let _ = row.child(r, kgpui::div(28504).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover))
                .on_click(ACT_MODAL_CLOSE), "");
        };
        let _ = panel.child(pp, kgpui::div(28505).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
        let _ = panel.container(pp, kgpui::div(28506).row(dp(12, dpi)).flex_1().w_full().overflow_hidden(), "ReadColumns") { cols, cp =>
            let _ = cols.container(cp, kgpui::div(28510).column(dp(4, dpi)).flex_1().h_full().track_scroll().overflow_hidden(), "ReadCol") { rc, rcp =>
                let _ = rc.container(rcp, kgpui::div(285110).row(dp(5, dpi)).items_center().h(dp(24, dpi)).w_full().flex_none(), "ReadColHead") { rch, rchp =>
                    icon_box(rch, rchp, 904, IC_TINT_GREEN, 505, 13.0, dpi);
                    let _ = rch.child(rchp, kgpui::div(28511).h(dp(24, dpi)).flex_1().text_left().font_weight(600).foreground(p.green_ink, dp(12.5, dpi)),
                        str(theme::tr(zh, "Read", "已读"), " (", st.read_users.len, ")"));
                };
                for i in st.read_users.len {
                    let u = st.read_users[i];
                    let nm = chat_state::resolve_user_name(st, u.user_id[..], u.nickname[..], st.active_ch_type == 2);
                    var init: u8[>..] = [];
                    avatar_label(nm, init);
                    let _ = rc.container(rcp, kgpui::div(28520 + i * 3).row(dp(8, dpi)).items_center().h(dp(38, dpi)).w_full().flex_none(), "ReadUser") { ur, urp =>
                        let _ = ur.child(urp, avatar_sm(28521 + i * 3, nm, 26, dpi, u.user_id[..]), init[..]);
                        let _ = ur.child(urp, kgpui::div(28522 + i * 3).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.ink, dp(13, dpi)), nm);
                    };
                }
                if st.read_users.len == 0 {
                    let _ = rc.child(rcp, kgpui::div(28519).h(dp(32, dpi)).w_full().text_left().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "None yet", "暂无人已读"));
                }
            };
            let _ = cols.child(cp, kgpui::div(28507).w(dp(1, dpi)).h_full().bg(kgpui::rgba(p.line)), "");
            let _ = cols.container(cp, kgpui::div(28560).column(dp(4, dpi)).flex_1().h_full().track_scroll().overflow_hidden(), "UnreadCol") { uc, ucp =>
                let _ = uc.child(ucp, kgpui::div(28561).h(dp(24, dpi)).w_full().flex_none().text_left().font_weight(600).foreground(p.muted, dp(12.5, dpi)),
                    str(theme::tr(zh, "Unread", "未读"), " (", st.unread_users.len, ")"));
                for i in st.unread_users.len {
                    let u = st.unread_users[i];
                    let nm = chat_state::resolve_user_name(st, u.user_id[..], u.nickname[..], st.active_ch_type == 2);
                    var init: u8[>..] = [];
                    avatar_label(nm, init);
                    let _ = uc.container(ucp, kgpui::div(28570 + i * 3).row(dp(8, dpi)).items_center().h(dp(38, dpi)).w_full().flex_none(), "UnreadUser") { ur, urp =>
                        let _ = ur.child(urp, avatar_sm(28571 + i * 3, nm, 26, dpi, u.user_id[..]), init[..]);
                        let _ = ur.child(urp, kgpui::div(28572 + i * 3).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.muted, dp(13, dpi)), nm);
                    };
                }
                if st.unread_users.len == 0 {
                    let _ = uc.child(ucp, kgpui::div(28569).h(dp(32, dpi)).w_full().text_left().foreground(p.faint, dp(12, dpi)), theme::tr(zh, "Everyone read", "全部已读"));
                }
            };
        };
    };
}

fn favorites_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&, field: i32,
                   p: const theme::Palette&, dpi: f32, width: f32, height: f32) {
    let zh = st.zh;
    let now = ws_client::now_ms();
    let w = if width > 560 { 520.0 } else { width - 48 };
    let max_h = if height > 580 { 520.0 } else { height - 64 };
    let want_h: f32 = 148.0 + (if st.favorites.len == 0 { 80.0 } else { (st.favorites.len as f32) * 104.0 });
    let h = if want_h > max_h { max_h } else if want_h < 244.0 { 244.0 } else { want_h };
    let ma = motion::sample_modal_open(st.modal);
    let mx = (width - w) / 2.0;
    let my = (height - h) / 2.0 + 10.0 * (1.0 - ma);
    let _ = ui.child(parent, kgpui::div(28600).absolute().inset(0.0).bg(kgpui::rgba(theme::hex(0x000000), modal_scrim_alpha(p.dark, ma))).on_click(ACT_MODAL_CLOSE), "", "Dismiss");
    let _ = ui.container(parent, elevate_modal(kgpui::div(28601).absolute().left(dp(mx, dpi)).top(dp(my, dpi))
        .w(dp(w, dpi)).h(dp(h, dpi)).column(dp(10, dpi)).padding(dp(18, dpi), dp(18, dpi)).rounded(dp(12, dpi))
        .bg(kgpui::rgba(if p.dark { theme::hex(0x16161a) } else { p.card })).outline(kgpui::rgba(p.line_strong), dp(1, dpi)).opacity(ma).occlude().on_click(ACT_FACE_PANEL), p.dark, dpi), "FavoritesModal") { panel, pp =>
        let _ = panel.container(pp, kgpui::div(28602).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)), "Header") { row, r =>
            icon_box(row, r, 903, IC_TINT_ACCENT, 506, 16.5, dpi);
            let _ = row.child(r, kgpui::div(28603).flex_1().text_left().h(dp(24, dpi)).font_weight(600).foreground(p.strong, dp(15.5, dpi)),
                str(theme::tr(zh, "Saved messages", "我的收藏"), " (", st.favorites.len, ")"));
            let _ = row.child(r, kgpui::div(28604).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover))
                .on_click(ACT_MODAL_CLOSE), "");
        };
        var fdisp: u8[>..] = [];
        format_input_display(st.in_fav_search[..], theme::tr(zh, "Filter saved messages…", "搜索收藏内容…"), field == FLD_FAV_SEARCH, fdisp, if field == FLD_FAV_SEARCH { st.preedit[..] } else { "" });
        let _ = panel.child(pp, input_el(28607, FLD_FAV_SEARCH, field, st.in_fav_search.len > 0, p, dpi).h(dp(34, dpi)).pl(dp(28, dpi)), fdisp[..]);
        let _ = panel.child(pp, kgpui::div(28605).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
        let _ = panel.container(pp, kgpui::div(28606).column(dp(6, dpi)).flex_1().w_full().track_scroll().overflow_hidden(), "FavList") { list, lp =>
            var shown_f: i64 = 0;
            for i in st.favorites.len {
                let fav = st.favorites[i];
                var body: u8[>..] = [];
                message::parse_message_preview(fav.msg.msg_type[..], fav.msg.msg_content[..], body, zh);
                if body.len == 0 { body.append(theme::tr(zh, "[Message]", "[消息]")); }
                let fav_fb = if fav.msg.sender_name.len > 0 { fav.msg.sender_name[..] } else { fav.msg.target_name[..] };
                let who = chat_state::resolve_user_name(st, fav.msg.sender_id[..], fav_fb, false);
                if st.in_fav_search.len > 0 && !matches_query(body[..], st.in_fav_search[..]) && !matches_query(who, st.in_fav_search[..]) { continue; }
                shown_f += 1;
                var stamp: u8[>..] = [];
                chat_state::format_chat_time(if fav.msg.msg_time > 0 { fav.msg.msg_time } else { fav.created_time }, now, zh, true, stamp);
                let base = 28700 + i * 16;
                let _ = list.container(lp, kgpui::div(base).column(dp(4, dpi)).w_full().flex_none().padding(dp(10, dpi), dp(8, dpi))
                    .rounded(dp(8, dpi)).bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.line), dp(1, dpi)), "FavCard") { card, cp =>
                    let _ = card.container(cp, kgpui::div(base + 1).row(dp(8, dpi)).items_center().h(dp(24, dpi)).w_full(), "FavMeta") { meta, mp =>
                        var flbl: u8[>..] = [];
                        avatar_label(who, flbl);
                        let fseed = if fav.msg.sender_id.len > 0 { fav.msg.sender_id[..] } else { who };
                        let _ = meta.child(mp, avatar_sm(base + 11, who, 22, dpi, fseed), flbl[..]);
                        let _ = meta.child(mp, kgpui::div(base + 2).flex_1().h(dp(18, dpi)).text_left().truncate().foreground(p.strong, dp(12.5, dpi)).font_weight(500), who);
                        let _ = meta.child(mp, kgpui::div(base + 3).h(dp(16, dpi)).foreground(p.faint, dp(11, dpi)).font_mono(), stamp[..]);
                    };
                    let _ = card.child(cp, kgpui::div(base + 4).w_full().min_h(dp(20, dpi)).text_left().whitespace_normal().foreground(p.ink, dp(13.5, dpi)), body[..]);
                    let _ = card.container(cp, kgpui::div(base + 5).row(dp(6, dpi)).items_center().h(dp(28, dpi)).w_full(), "FavActions") { act, ap =>
                        let fs = 600 + (i % 95) * 4;
                        let _ = act.child(ap, kgpui::div(base + 6).flex_1(), "");
                        let fc_el = paint_tone(kgpui::div(base + 9).px(dp(9, dpi)).h(dp(25, dpi)).flex_none().rounded(dp(6, dpi)), base + 9, p.card, p.hover, p.chip)
                            .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).on_click(ACT_FAV_COPY_BASE + i);
                        icon_btn(act, ap, fc_el, 909, IC_TINT_INK, fs, theme::tr(zh, "Copy", "复制"), p.ink, 11.5, 11.5, 500, dpi);
                        let ff_el = paint_tone(kgpui::div(28950 + i).px(dp(9, dpi)).h(dp(25, dpi)).flex_none().rounded(dp(6, dpi)), 28950 + i, p.card, p.hover, p.chip)
                            .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).on_click(ACT_FAV_FWD_BASE + i);
                        icon_btn(act, ap, ff_el, 911, IC_TINT_INK, fs + 1, theme::tr(zh, "Forward", "转发"), p.ink, 11.5, 11.5, 500, dpi);
                        if fav.msg.target_id.len > 0 {
                            let fj_el = paint_tone(kgpui::div(base + 7).px(dp(9, dpi)).h(dp(25, dpi)).flex_none().rounded(dp(6, dpi)), base + 7, p.card, p.hover, p.chip)
                                .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).on_click(ACT_FAV_JUMP_BASE + i);
                            icon_btn(act, ap, fj_el, 927, IC_TINT_ACCENT, fs + 2, theme::tr(zh, "Jump", "定位"), theme::accent_ink(st.accent, p.dark), 11.5, 12.0, 500, dpi);
                        }
                        let fd_el = paint_tone(kgpui::div(base + 8).px(dp(9, dpi)).h(dp(25, dpi)).flex_none().rounded(dp(6, dpi)), base + 8, p.card, p.hover, p.chip)
                            .outline(kgpui::rgba(p.danger, 0.42), dp(1, dpi)).on_click(ACT_FAV_DEL_BASE + i);
                        icon_btn(act, ap, fd_el, 908, IC_TINT_DANGER, fs + 3, theme::tr(zh, "Remove", "移除"), p.danger, 11.5, 11.5, 500, dpi);
                    };
                };
            }
            if shown_f == 0 {
                let _ = list.child(lp, kgpui::div(28609).h(dp(72, dpi)).w_full().foreground(p.muted, dp(13, dpi)),
                    if st.favorites.len == 0 { theme::tr(zh, "No saved messages yet. Right-click a message to save it.", "暂无收藏消息，右键消息即可添加收藏。") }
                    else { theme::tr(zh, "No matching saved messages", "没有匹配的收藏记录") });
            }
        };
    };
}

fn merged_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                p: const theme::Palette&, dpi: f32, width: f32, height: f32, sidebar: f32 = 0.0) {
    let zh = st.zh;
    let now = ws_client::now_ms();
    let stage_w = if sidebar > 0.0 && width > sidebar + 420.0 { width - sidebar } else { width };
    let w = if stage_w > 540 { 480.0 } else { stage_w - 32 };
    let natural_h: f32 = 104.0 + (if st.merged_msgs.len > 0 { st.merged_msgs.len } else { 1 }) * 72.0;
    let max_h = if height > 560 { 496.0 } else { height - 64 };
    let h = if natural_h < 236.0 { 236.0 } else if natural_h > max_h { max_h } else { natural_h };
    let ma = motion::sample_modal_open(st.modal);
    let modal_x = if sidebar > 0.0 && width > sidebar + 420.0 { sidebar + (stage_w - w) / 2.0 } else { (width - w) / 2.0 };
    let modal_y = (height - h) / 2.0 + 10.0 * (1.0 - ma);
    let _ = ui.child(parent, kgpui::div(28800).absolute().inset(0.0).bg(kgpui::rgba(theme::hex(0x000000), modal_scrim_alpha(p.dark, ma))).on_click(ACT_MODAL_CLOSE), "", "Dismiss");
    let _ = ui.container(parent, elevate_modal(kgpui::div(28801).absolute().left(dp(modal_x, dpi)).top(dp(modal_y, dpi))
        .w(dp(w, dpi)).h(dp(h, dpi)).column(dp(10, dpi)).padding(dp(18, dpi), dp(18, dpi)).rounded(dp(12, dpi))
        .bg(kgpui::rgba(if p.dark { theme::hex(0x16161a) } else { p.card })).outline(kgpui::rgba(p.line_strong), dp(1, dpi)).opacity(ma).occlude().on_click(ACT_FACE_PANEL), p.dark, dpi), "MergedModal") { panel, pp =>
        let _ = panel.container(pp, kgpui::div(28802).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)), "Header") { row, r =>
            icon_box(row, r, 907, IC_TINT_ACCENT, 507, 16.0, dpi);
            let _ = row.child(r, kgpui::div(28803).flex_1().text_left().h(dp(24, dpi)).truncate().font_weight(600).foreground(p.strong, dp(15.5, dpi)),
                if st.merged_title.len > 0 { st.merged_title[..] } else { theme::tr(zh, "Chat History", "聊天记录") });
            let _ = row.child(r, kgpui::div(28804).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover))
                .on_click(ACT_MODAL_CLOSE), "");
        };
        let _ = panel.child(pp, kgpui::div(28805).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
        let _ = panel.container(pp, kgpui::div(28806).column(0).flex_1().w_full().track_scroll().overflow_hidden(), "MergedList") { list, lp =>
            for i in st.merged_msgs.len {
                let m = st.merged_msgs[i];
                var stamp: u8[>..] = [];
                chat_state::format_chat_time(m.msg_time, now, zh, false, stamp);
                let mname = chat_state::resolve_user_name(st, m.sender_id[..], m.sender_name[..], false);
                var init: u8[>..] = [];
                avatar_label(mname, init);
                let mseed = if m.sender_id.len > 0 { m.sender_id[..] } else { mname };
                let base = 28820 + i * 6;
                let _ = list.container(lp, kgpui::div(base).row(dp(10, dpi)).items_start().w_full().flex_none().py(dp(10, dpi)).px(dp(4, dpi)), "MergedRow") { mr, mrp =>
                    let _ = mr.child(mrp, avatar_sm(base + 5, mname, 30, dpi, mseed), init[..]);
                    let _ = mr.container(mrp, kgpui::div(base + 1).column(dp(3, dpi)).flex_1(), "MergedBody") { mb, mbp =>
                        let _ = mb.container(mbp, kgpui::div(base + 2).row(dp(8, dpi)).items_center().h(dp(18, dpi)).w_full(), "MergedMeta") { mm, mmp =>
                            let _ = mm.child(mmp, kgpui::div(base + 3).flex_1().h(dp(16, dpi)).text_left().truncate().foreground(p.strong, dp(12.5, dpi)).font_weight(500), mname);
                            let _ = mm.child(mmp, kgpui::div(base + 4).h(dp(16, dpi)).foreground(p.faint, dp(11, dpi)).font_mono(), stamp[..]);
                        };
                        let _ = mb.child(mbp, kgpui::div(28890 + i).w_full().min_h(dp(18, dpi)).text_left().whitespace_normal().foreground(p.ink, dp(13.5, dpi)), m.text[..]);
                    };
                };
                if i + 1 < st.merged_msgs.len {
                    let _ = list.child(lp, kgpui::div(28880 + i).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                }
            }
            if st.merged_msgs.len == 0 {
                let _ = list.child(lp, kgpui::div(28809).h(dp(64, dpi)).w_full().foreground(p.muted, dp(13, dpi)), theme::tr(zh, "No messages in archive", "暂无消息内容"));
            }
        };
    };
}

fn react_detail_panel(ui: kgpui::Elements&, parent: i64, st: const chat_state::KChatState&,
                      p: const theme::Palette&, dpi: f32, width: f32, height: f32, sidebar: f32 = 0.0) {
    let zh = st.zh;
    let stage_w = if sidebar > 0.0 && width > sidebar + 380.0 { width - sidebar } else { width };
    let w: f32 = if stage_w > 372.0 { 340.0 } else { stage_w - 32.0 };
    var r_cnt: i64 = 0;
    for rr in st.reactions { if rr.msg_id[..] == st.react_detail_mid[..] { r_cnt += 1; } }
    let nat_h: f32 = 96.0 + (if r_cnt > 0 { r_cnt } else { 1 }) * 44.0;
    let h:     f32 = if nat_h < 180.0 { 180.0 } else if nat_h > 340.0 { 340.0 } else { nat_h };
    let ma = motion::sample_modal_open(st.modal);
    let modal_x = if sidebar > 0.0 && width > sidebar + 380.0 { sidebar + (stage_w - w) / 2.0 } else { (width - w) / 2.0 };
    let modal_y = (height - h) / 2.0 + 10.0 * (1.0 - ma);
    let _ = ui.child(parent, kgpui::div(28900).absolute().inset(0.0).bg(kgpui::rgba(theme::hex(0x000000), modal_scrim_alpha(p.dark, ma))).on_click(ACT_MODAL_CLOSE), "", "Dismiss");
    let _ = ui.container(parent, elevate_modal(kgpui::div(28901).absolute().left(dp(modal_x, dpi)).top(dp(modal_y, dpi))
        .w(dp(w, dpi)).h(dp(h, dpi)).column(dp(8, dpi)).padding(dp(16, dpi), dp(16, dpi)).rounded(dp(12, dpi))
        .bg(kgpui::rgba(if p.dark { theme::hex(0x16161a) } else { p.card })).outline(kgpui::rgba(p.line_strong), dp(1, dpi)).opacity(ma).occlude().on_click(ACT_FACE_PANEL), p.dark, dpi), "ReactDetailModal") { panel, pp =>
        let _ = panel.container(pp, kgpui::div(28902).row(dp(8, dpi)).items_center().w_full().h(dp(28, dpi)), "Header") { row, r =>
            icon_box(row, r, 934, IC_TINT_ACCENT, 508, 16.0, dpi);
            let _ = row.child(r, kgpui::div(28903).flex_1().text_left().h(dp(22, dpi)).font_weight(600).foreground(p.strong, dp(14.5, dpi)),
                str(theme::tr(zh, "Reactions", "表情回应详情"), " (", r_cnt, ")"));
            let _ = row.child(r, kgpui::div(28904).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover))
                .on_click(ACT_MODAL_CLOSE), "");
        };
        let _ = panel.child(pp, kgpui::div(28905).w_full().h(dp(1, dpi)).bg(kgpui::rgba(p.line)), "");
        let _ = panel.container(pp, kgpui::div(28906).column(dp(2, dpi)).flex_1().w_full().track_scroll().overflow_hidden(), "ReactList") { list, lp =>
            var shown_r: i64 = 0;
            for i in st.reactions.len {
                let r = st.reactions[i];
                if r.msg_id[..] != st.react_detail_mid[..] { continue; }
                let nm = chat_state::resolve_user_name(st, r.user_id[..], r.nickname[..], st.active_ch_type == 2);
                var init: u8[>..] = [];
                avatar_label(nm, init);
                let base = 28910 + shown_r * 5;
                if shown_r > 0 {
                    let _ = list.child(lp, kgpui::div(base + 4).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
                }
                let _ = list.container(lp, kgpui::div(base).row(dp(10, dpi)).items_center().h(dp(40, dpi)).w_full().flex_none(), "ReactRow") { rr, rrp =>
                    let _ = rr.child(rrp, avatar_sm(base + 1, nm, 26, dpi, r.user_id[..]), init[..]);
                    let _ = rr.child(rrp, kgpui::div(base + 2).flex_1().h(dp(20, dpi)).text_left().truncate().foreground(p.ink, dp(13, dpi)), nm);
                    let _ = rr.child(rrp, kgpui::div(base + 3).w(dp(28, dpi)).h(dp(22, dpi)).foreground(p.ink, dp(15, dpi)), reaction_glyph(r.emoji[..]));
                };
                shown_r += 1;
            }
        };
    };
}
