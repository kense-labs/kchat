// KChat Mobile Interface Layer: Kense OS Zeron Palette, Shared State, Vector Icons & Avatars.
// Fuses WeChat Mobile's ergonomic spatial grammar with KChat Desktop's Zeron visual identity:
// - Light: Cool Slate Canvas #F7F8FA, Chrome/Bar #F3F4F7, Cells/Input #FFFFFF, Line #E5E7EE
// - Dark:  Zeron Obsidian #141416, Chrome/Bar #1A1A1E, Cells #18191D, BubbleIn #22232A
// - Brand: KChat Aurora Blue #336FFF default + 6 Zeron accents (Blue, Ink, Violet, Teal/Green, Rose, Amber)
// - Avatars: Squircle rad=8dp + real GroupFace 2x2 / 3x3 collage avatars

namespace mobile_theme;

import std;
import src.domain.push_registration;
import src.domain.message;
import src.domain.mobile_nav;
import src.domain.mobile_motion;
import src.domain.settings_sync;
import src.domain.mobile_qr;
import src.application.mobile_media;
import src.application.mobile_delivery;
import src.application.chat_state;
import src.application.mobile_unread;
import src.application.mobile_mentions;
import src.application.mobile_document;
import src.application.mobile_feedback;
import src.application.mobile_profile;
import src.application.mobile_group_edit;
import src.application.mobile_members;
import src.application.mobile_devices;
import src.application.mobile_contacts;
import src.application.mobile_qr_login;
import src.application.ordered_forward;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_host;

// Mobile UI Actions (dispatched by HitZone)
const ACT_NONE:              i32 = 0;
const ACT_LOGIN_WALLET:      i32 = 1;
const ACT_OPEN_SERVER_CFG:   i32 = 4;
const ACT_TEST_SERVER:       i32 = 5;
const ACT_SAVE_SERVER:       i32 = 6;
const ACT_RESET_SERVER:      i32 = 7;
const ACT_WALLET_BACK:       i32 = 9;
const ACT_WALLET_EXPORT:     i32 = 14;
const ACT_WALLET_IMPORT:     i32 = 15;
const ACT_BACK:              i32 = 8;
const ACT_TAB_BASE:          i32 = 10; // + 0..3 (Chats, Contacts, Wallet, Me)
const ACT_OPEN_CONV:         i32 = 30; // arg_i = conversation index
const ACT_CONV_PIN:          i32 = 31; // arg_i = conversation index
const ACT_CONV_MUTE:         i32 = 32; // arg_i = conversation index
const ACT_CONV_UNREAD:       i32 = 33; // arg_i = conversation index
const ACT_CONV_DELETE:       i32 = 34; // arg_i = conversation index
const ACT_CONV_FILTER:       i32 = 35;
const ACT_FOCUS_FIELD:       i32 = 40; // arg_i = MFLD_*
const ACT_SEND_MSG:          i32 = 41;
const ACT_TOGGLE_PLUS:       i32 = 42;
const ACT_PICK_PHOTO:        i32 = 43;
const ACT_PICK_CAMERA:       i32 = 44;
const ACT_PICK_FILE:         i32 = 45;
const ACT_TOGGLE_VOICE:      i32 = 46;
const ACT_CANCEL_REPLY:      i32 = 47;
const ACT_OPEN_SEARCH:       i32 = 48;
const ACT_TOGGLE_EMOJI:      i32 = 49;
const ACT_INSERT_EMOJI:      i32 = 50; // arg_i = emoji_catalog index
const ACT_OPEN_LANG_SHEET:   i32 = 51;
const ACT_OPEN_QUICK_MENU:   i32 = 52;
const ACT_COPY_MY_WALLET:    i32 = 53;
const ACT_EMOJI_BACKSPACE:   i32 = 54;
const ACT_TOGGLE_DRAFT_TR:   i32 = 55;
const ACT_SEND_DRAFT_TR:     i32 = 56;
const ACT_DRAFT_TR_TARGET:   i32 = 57; // arg_i = translator::TARGET_*
const ACT_MSG_ACTION_MENU:   i32 = 60; // arg_i = msg index
const ACT_MSG_PIN: i32 = 184;
const ACT_LOCATE_PIN: i32 = 185;
const ACT_LOCATE_QUOTE: i32 = 186;
const ACT_FAV_JUMP: i32 = 187;
const ACT_FAV_FORWARD: i32 = 188;
const ACT_CONFIRM: i32 = 189;
const ACT_DISMISS_CONFIRM: i32 = 190;
const ACT_TRANSLATION_REPLACE: i32 = 201;
const ACT_TRANSLATION_BILINGUAL: i32 = 202;
const ACT_MENTION_ONLY: i32 = 203;
const ACT_DOCUMENT_RETRY: i32 = 210;
const ACT_PICK_GROUP_AVATAR: i32 = 225;
const ACT_CANCEL_REQ: i32 = 227;
const ACT_CONFIRM_CONTACT: i32 = 228;
const ACT_RESTORE_FAILED: i32 = 230;
const ACT_VIEWER_ROTATE: i32 = 231;
const ACT_VIEWER_COPY: i32 = 232;
const ACT_MENTIONS: i32 = 233;
const ACT_MENTION_CLEAR: i32 = 234;
const ACT_COPY_PEER_ID: i32 = 235;
const ACT_COPY_PEER_WALLET: i32 = 236;
const ACT_FIRST_UNREAD: i32 = 238;
const ACT_MORE_MENTIONS: i32 = 237;
const MFLD_MENTION: i32 = 18;
const ACT_REFRESH_DEVICES: i32 = 226;
const PORTRAIT_PREVIEW: i32 = 207;
const ACT_REMOVE_ATTACHMENT: i32 = 214;
const ACT_NEXT_ATTACHMENT: i32 = 215;
const ACT_OPEN_FEEDBACK: i32 = 212;
const ACT_SUBMIT_FEEDBACK: i32 = 213;
const ACT_DOCUMENT_USE: i32 = 211;
const ACT_HISTORY_TAB: i32 = 208;
const ACT_SEARCH_CLEAR: i32 = 209;
const ACT_MULTI_FORWARD: i32 = 207;
const ACT_RECONNECT: i32 = 206;
const MFLD_FEEDBACK: i32 = 17;
const ACT_MEMBERS: i32 = 192;
const ACT_INVITE: i32 = 193;
const ACT_ADMIN: i32 = 194;
const ACT_TRANSFER: i32 = 195;
const ACT_KICK: i32 = 196;
const ACT_MEMBER_MUTE: i32 = 197;
const ACT_GROUP_SILENT: i32 = 198;
const ACT_DISSOLVE: i32 = 199;
const ACT_EDIT_GROUP_FIELD: i32 = 239;
const ACT_CLEAR_GROUP_FIELD: i32 = 240;
const ACT_MEMBER_MENU: i32 = 241;
const ACT_COMPACT_DENSITY: i32 = 243;
const ACT_REDUCE_MOTION: i32 = 244;
const ACT_MEMBER_CLEAR: i32 = 242;
const ACT_CHAT_UP: i32 = 245;
const ACT_OFFLINE_PUSH: i32 = 246;
const ACT_RETRY_SESSION: i32 = 247;
const ACT_OPEN_QR_SCAN: i32 = 248;
const ACT_QR_ALBUM: i32 = 249;
const ACT_QR_CONFIRM_LOGIN: i32 = 250;
const ACT_QR_CANCEL_LOGIN: i32 = 251;
const ACT_QR_CAMERA: i32 = 252;
const MFLD_MEMBER_SEARCH: i32 = 19;
const ACT_RENAME_GROUP: i32 = 200;
const MFLD_GROUP_TITLE: i32 = 14;
const ACT_MSG_DETAILS: i32 = 191;
const ACT_REACTION_PICKER: i32 = 181;
const ACT_EMOJI_GROUP: i32 = 182;
const ACT_REACTION_PILL: i32 = 183;
const MSG_SHEET_HEIGHT: i32 = 284;
const ACT_MSG_EDIT: i32 = 176;
const ACT_SEARCH_REMOTE: i32 = 177;
const ACT_SEARCH_MORE: i32 = 178;
const ACT_SEARCH_CANCEL: i32 = 179;
const ACT_SEARCH_LATEST: i32 = 180;
const ACT_MSG_COPY:          i32 = 61;
const ACT_MSG_REPLY:         i32 = 62;
const ACT_MSG_TRANSLATE:     i32 = 63;
const ACT_MSG_RECALL:        i32 = 64;
const ACT_MSG_DELETE:        i32 = 65;
const ACT_CLOSE_SHEET:       i32 = 66;
const ACT_OPEN_IMAGE:        i32 = 67; // arg_i = msg index
const ACT_MSG_FAVORITE:      i32 = 68; // arg_i = msg index
const ACT_MSG_FORWARD:       i32 = 69; // arg_i = msg index
const ACT_CONTACTS_TAB_BASE: i32 = 70; // + 0..2
const ACT_OPEN_FRIEND_CHAT:  i32 = 75; // arg_i = friend index
const ACT_OPEN_GROUP_CHAT:   i32 = 76; // arg_i = group index
const ACT_ACCEPT_REQ:        i32 = 77; // arg_i = request index
const ACT_REJECT_REQ:        i32 = 78; // arg_i = request index
const ACT_MSG_MULTI_START:   i32 = 79; // arg_i = msg index
const ACT_SET_LANG_BASE:     i32 = 80; // + 0=ZH, 1=EN, 2=FA
const ACT_SET_RTL_BASE:      i32 = 85; // + 0=AUTO, 1=LTR, 2=RTL
const ACT_SET_THEME_BASE:    i32 = 90; // + 0=SYS, 1=DARK, 2=LIGHT
const ACT_SET_ACCENT_BASE:   i32 = 94; // + 0..5 (6 Zeron accents)
const ACT_LOGOUT:            i32 = 100;
const ACT_REFRESH:           i32 = 101;
const ACT_DISMISS_KB:        i32 = 102;
const ACT_DEMO_MODE:         i32 = 103;
const ACT_VOICE_REC_TOGGLE:  i32 = 104;
const ACT_NOTIFY_PERM:       i32 = 105;
const ACT_MSG_REACT:         i32 = 106; // arg_i = encoded (msg_idx * 16 + quick_react_idx)
const ACT_MSG_MULTI_TOGGLE:  i32 = 107; // arg_i = msg index
const ACT_MULTI_EXIT:        i32 = 108;
const ACT_MULTI_MERGE_FWD:   i32 = 109;
const ACT_MULTI_DELETE:      i32 = 110;
const ACT_MULTI_FAVORITE:    i32 = 111;
const ACT_OPEN_CHAT_INFO:    i32 = 112;
const ACT_OPEN_PROFILE:      i32 = 113; // arg_i = msg index or -1 (active peer) or -2 (self)
const ACT_OPEN_ADD_FRIEND:   i32 = 114;
const ACT_OPEN_CREATE_GRP:   i32 = 115;
const ACT_OPEN_FAVORITES:    i32 = 116;
const ACT_OPEN_SESSIONS:     i32 = 117;
const ACT_OPEN_QR_CARD:      i32 = 118;
const ACT_OPEN_BLOCKED:      i32 = 119;
const ACT_OPEN_SETTINGS_SUB: i32 = 120; // arg_i = subpage 0=general,1=translate/voice,2=privacy,3=storage
const ACT_PLAY_VOICE:        i32 = 121; // arg_i = msg index
const ACT_OPEN_MERGED:       i32 = 122; // arg_i = msg index
const ACT_OPEN_LINK:         i32 = 123; // arg_i = msg index
const ACT_PICK_MENTION:      i32 = 124; // arg_i = member index (-1 = @All)
const ACT_SEARCH_SUBMIT:     i32 = 125;
const ACT_SEARCH_OPEN_HIT:   i32 = 126; // arg_i = lookup hit index
const ACT_SEARCH_USER_APPLY: i32 = 127; // arg_i = search_results index
const ACT_CREATE_GRP_TOGGLE: i32 = 128; // arg_i = friend index
const ACT_CREATE_GRP_SUBMIT: i32 = 129;
const ACT_FWD_PICK_TARGET:   i32 = 130; // arg_i = recipient index
const ACT_GRP_QUIT:          i32 = 131;
const ACT_GRP_CLEAR_HIST:    i32 = 132;
const ACT_GRP_MUTE_TOGGLE:   i32 = 133;
const ACT_GRP_PIN_TOGGLE:    i32 = 134;
const ACT_GRP_SAVE_ANNOUNCE: i32 = 135;
const ACT_GRP_SAVE_NICK:     i32 = 136;
const ACT_PROFILE_CHAT:      i32 = 139;
const ACT_PROFILE_BLOCK:     i32 = 140;
const ACT_PROFILE_DEL_FR:    i32 = 141;
const ACT_UNBLOCK_USER:      i32 = 142; // arg_i = blocked index
const ACT_REVOKE_SESSION:    i32 = 143; // arg_i = session index (-1 = all others)
const ACT_FAV_DELETE:        i32 = 144; // arg_i = favorite index
const ACT_FAV_COPY:          i32 = 145; // arg_i = favorite index
const ACT_SET_FONT_BASE:     i32 = 146; // + 0..2
const ACT_TOGGLE_NOTIFY_SND: i32 = 149;
const ACT_TOGGLE_NOTIFY_DND: i32 = 150;
const ACT_TOGGLE_NOTIFY_PRV: i32 = 151;
const ACT_SAVE_ZHIPU_KEY:    i32 = 152;
const ACT_CLEAR_CACHE:       i32 = 153;
const ACT_SAVE_MY_NICK:      i32 = 154;
const ACT_PICK_MY_AVATAR:    i32 = 155;
const ACT_VIEWER_PREV:       i32 = 156;
const ACT_VIEWER_NEXT:       i32 = 157;
const ACT_VIEWER_SAVE:       i32 = 158;
const ACT_VIEWER_SHARE:      i32 = 159;
const ACT_TOGGLE_VOICE_TR:   i32 = 160;
const ACT_OPEN_FILE_MSG:     i32 = 161; // arg_i = msg index
const ACT_RETRY_MSG:         i32 = 162; // arg_i = msg index
const ACT_INTRO_ENTER:       i32 = 163; // Enter Login from Splash Intro (520ms obsidian converge)
const ACT_ABOUT:             i32 = 164; // Open About & GitHub Releases Update Sheet
const ACT_UPDATE_CHECK:      i32 = 165; // Trigger fresh GitHub Releases check
const ACT_UPDATE_DOWNLOAD:   i32 = 166; // Stream-download & SHA-256 verify APK
const ACT_UPDATE_INSTALL:       i32 = 167; // Launch Android PackageInstaller for verified APK
const ACT_UPDATE_OPEN_WEB:      i32 = 168; // Open GitHub Releases page in browser
const ACT_SAVE_CONTACT_REMARK:  i32 = 169; // Save friend remark from Profile Card
const ACT_CLEAR_CONTACT_REMARK: i32 = 170; // Clear friend remark from Profile Card
const ACT_OPEN_MEMBER_PROFILE:  i32 = 171; // arg_i = st.group_members index
const ACT_OPEN_SEND_RP:         i32 = 172;
const ACT_OPEN_SEND_TX:         i32 = 173;
const ACT_OPEN_PAY_CARD:        i32 = 174; // arg_i = msg index
const ACT_PAY_ASSET:            i32 = 175; // arg_i = 0..2
const ACT_PAY_KIND:             i32 = 260; // arg_i = 1 (lucky) | 2 (equal)
const ACT_PAY_SUBMIT_RP:        i32 = 261;
const ACT_PAY_SUBMIT_TX:        i32 = 262;
const ACT_PAY_CLAIM_RP:         i32 = 263;
const ACT_PAY_ACCEPT_TX:        i32 = 264;
const ACT_PAY_DECLINE_TX:       i32 = 265;
const ACT_OPEN_WALLET:          i32 = 266;
const ACT_PAY_WALLET_BACK:      i32 = 267;
const ACT_CLOSE_PAY_MODAL:      i32 = 268;
const ACT_OPEN_WALLET_PAGE:     i32 = 269;
const ACT_PAY_WALLET_REFRESH:   i32 = 270;
const ACT_PAY_WALLET_COPY_ADDR: i32 = 271;

// Active text input fields on mobile
const MFLD_NONE:           i32 = 0;
const MFLD_COMPOSER:       i32 = 1;
const MFLD_SERVER_URL:     i32 = 2;
const MFLD_SEARCH:         i32 = 4;
const MFLD_USER_FIND:      i32 = 5;
const MFLD_GROUP_NAME:     i32 = 6;
const MFLD_ZHIPU_KEY:      i32 = 7;
const MFLD_EMOJI_SEARCH:   i32 = 8;
const MFLD_MY_NICK:        i32 = 9;
const MFLD_GRP_ANNOUNCE:   i32 = 10;
const MFLD_GRP_NICK:       i32 = 11;
const MFLD_GREET:          i32 = 12;
const MFLD_WALLET:         i32 = 26;
const MFLD_CONFIRM:        i32 = 27;
const MFLD_CONTACT_REMARK: i32 = 13;
const MFLD_PAY_AMOUNT:     i32 = 32;
const MFLD_PAY_COUNT:      i32 = 33;
const MFLD_PAY_MEMO:       i32 = 34;
const MFLD_PAY_PASS:       i32 = 35;

fn is_wallet_field(field: i32) -> bool
    ensures disjoint_from_other_fields:
        result == (field == MFLD_WALLET || field == MFLD_CONFIRM) &&
        (!result || (field != MFLD_NONE && field != MFLD_GROUP_TITLE && field != MFLD_GRP_NICK && field != MFLD_GRP_ANNOUNCE))
{
    return field == MFLD_WALLET || field == MFLD_CONFIRM;
}

// Quick 6-emoji reaction bar for long-press message menu (aligned with Desktop & Feishu/WeChat)
fn quick_react_at(idx: i32) -> const u8[:] {
    let list: const u8[:][6] = ["👍", "❤️", "😂", "🎉", "🔥", "🙏"];
    if idx < 0 || idx >= 6 { return "👍"; }
    return list[idx];
}

// KChat Zeron × WeChat Mobile Palette (packed RRGGBBAA u32)
struct Palette {
    bg:             u32 = 0, // #F7F8FA (light) / #141416 (dark) chat canvas & 8dp section gap
    surface:        u32 = 0, // #FFFFFF (light) / #18191D (dark) list row, card, white input box
    bar:            u32 = 0, // #F3F4F7 (light) / #1A1A1E (dark) header, bottom tab bar, composer dock
    pinned:         u32 = 0, // Subtle pinned conversation tint
    tonal:          u32 = 0, // Pill / chip / secondary button fill
    tonal_pressed:  u32 = 0, // Tactile press highlight
    divider:        u32 = 0, // Crisp hairline #E5E7EE / #26272E
    ink:            u32 = 0,
    strong:         u32 = 0,
    muted:          u32 = 0,
    faint:          u32 = 0,
    link:           u32 = 0, // #245BC4 / #9BC0FF KChat link blue
    primary:        u32 = 0, // #1A1A1A (light) / #E8E8E8 (dark monochrome)
    primary_deep:   u32 = 0, // Pressed primary tone
    primary_bg:     u32 = 0,
    primary_fg:     u32 = 0, // Readable accent ink on surface
    primary_on:     u32 = 0, // High-contrast ink on `primary` fill (#111111 dark monochrome / #FFFFFF else)
    bubble_in:      u32 = 0, // #FFFFFF (light) / #292929 (dark)
    bubble_out:     u32 = 0, // Outgoing bubble surface
    bubble_out_ink: u32 = 0, // High-contrast ink on `bubble_out`
    bubble_out_card: u32 = 0, // Nested quote/link card tint inside `bubble_out`
    bubble_out_muted: u32 = 0, // Muted secondary ink inside `bubble_out`
    bubble_shadow:  u32 = 0,
    green:          u32 = 0,
    green_bg:       u32 = 0,
    danger:         u32 = 0,
    danger_bg:      u32 = 0,
    amber:          u32 = 0,
    amber_bg:       u32 = 0,
    scrim:          u32 = 0,
    popover:        u32 = 0, // Dark floating popover menu
    group_frame:    u32 = 0, // 2x2 / 3x3 group collage frame
}

// Cache only compact message bodies. Match the bytes as well as geometry
// because edits and history pagination can reuse the same row index.
struct ChatMeasure {
    text: u8[..512] = "",
    width: i32 = 0,
    font_pt: i32 = 0,
    measured_w: i32 = 0,
    measured_h: i32 = 0,
}

root struct MobileUiState {
    push: push_registration::Registration = push_registration::Registration { .. },
    wallet_open_mode: i32 = 0,
    forward_batch: ordered_forward::Batch = ordered_forward::Batch { .. },
    chat_measures: ChatMeasure[>..] = [],
    w:                  i32                  = 393,
    h:                  i32                  = 852,
    scale:              i32                  = 3,
    safe_top:           i32                  = 44,
    safe_bottom:        i32                  = 24,
    sys_dark:           bool                 = false,
    kb_height:          i32                  = 0,
    restart_input: bool = false,
    focused_field:      i32                  = MFLD_NONE,
    nav:                mobile_nav::NavStack = mobile_nav::NavStack { .. },
    tab:                i32                  = mobile_nav::TAB_CHATS,
    chat_filter: i32 = chat_state::FILTER_ALL,
    conv_scroll_y:      i32                  = 0,
    conv_scroll_max:    i32                  = 0,
    chat_scroll_y:      i32                  = 0,
    unread: mobile_unread::Boundary = mobile_unread::Boundary { .. },
    reading_id: u8[..128] = "",
    reading_top: i32 = 0,
    restoring_row: bool = false,
    chat_tail_id: u8[..128] = "",
    chat_tail_target: u8[..128] = "",
    chat_tail_channel: i32 = 0,
    chat_tail_count: i64 = 0,
    redial_busy: bool = false,
    chat_scroll_max:    i32                  = 0,
    list_scroll_y:      i32                  = 0,
    list_scroll_max:    i32                  = 0,
    scroll_vel:         i32                  = 0,
    swipe_row: chat_state::Removal = chat_state::Removal { .. },
    swipe_conv_idx:     i32                  = -1,
    swipe_offset:       i32                  = 0,
    search_open:        bool                 = false,
    voice_mode:         bool                 = false,
    voice_hold_zone:    i32                  = mobile_nav::VOICE_HOLD_IDLE,
    voice_level:        i32                  = 0,
    voice_playback: mobile_document::Document = mobile_document::Document { .. },
    plus_sheet_open:    bool                 = false,
    emoji_sheet_open:   bool                 = false,
    emoji_query:        u8[..64]             = "",
    translation_seq: i64 = -1,
    emoji_target: u8[..128] = "",
    emoji_hits: i32[>..] = [],
    emoji_group: i32 = 0,
    emoji_cached_group: i32 = -1,
    emoji_cached_query: u8[>..] = [],
    emoji_grid_top: i32 = 0,
    emoji_scroll_max: i32 = 0,
    emoji_page_scroll:  i32                  = 0,
    lang_sheet_open:    bool                 = false,
    update_sheet_open:  bool                 = false,
    quick_menu_open:    bool                 = false,
    picker: mobile_mentions::Picker = mobile_mentions::Picker { .. },
    mention_bar_open:   bool                 = false,
    multi_select_mode:  bool                 = false,
    forward_each: bool = false,
    forward_is_merge:   bool                 = false,
    invite_target: u8[..128] = "",
    confirm_name: u8[..128] = "",
    member_change: mobile_members::Selection = mobile_members::Selection { .. },
    member_query: u8[..2048] = "",
    member_generation: i64 = 0,
    member_rows: mobile_members::Selection[>..] = [],
    confirm_action: i32 = 0,
    delivery: mobile_delivery::Selection = mobile_delivery::Selection { .. },
    logout_generation: i64 = -1,
    confirm_id: u8[..128] = "",
    confirm_target: u8[..128] = "",
    confirm_channel: i32 = 0,
    detail_id: u8[..128] = "",
    forward_source: chat_state::ChatMessage = chat_state::ChatMessage { .. },
    settings_sub:       i32                  = 0,
    profile_uid:        u8[..128]            = "",
    profile_name:       u8[..128]            = "",
    profile_wallet:     u8[..128]            = "",
    greet_text:         u8[..128]            = "",
    search_key: u8[..128] = "",
    local_hits: i32[>..] = [],
    searched_tab: i64 = -1,
    contact_change: mobile_contacts::Change = mobile_contacts::Change { .. },
    blocked_loading: bool = false,
    blocked_failed: bool = false,
    devices: mobile_devices::Page = mobile_devices::Page { .. },
    group_edit: mobile_group_edit::Editor = mobile_group_edit::Editor { .. },
    feedback: mobile_feedback::Form = mobile_feedback::Form { .. },
    document: mobile_document::Document = mobile_document::Document { .. },
    viewer_turns: i32 = 0,
    viewer_mid: u8[..128] = "",
    cached_photo: u8[..128] = "",
    voice_seconds: i64 = 0,
    photo_seq: i64 = 0,
    searched_count: i64 = -1,
    history_search: bool = false,
    jump_id: u8[..128] = "",
    msg_menu_id: u8[..128] = "",
    msg_menu_idx:       i32                  = -1,
    msg_menu_y:         i32                  = 240,
    viewer_msg_idx:     i32                  = -1,
    viewer_scale_m:     i32                  = 1000,
    voice_recording:    bool                 = false,
    voice_rec_ms:       i64                  = 0,
    voice_rec_path:     u8[..256]            = "",
    ime_composing:      u8[..256]            = "",
    touch_active:       bool                 = false,
    touch_down_x:       i32                  = 0,
    touch_down_y:       i32                  = 0,
    touch_last_x:       i32                  = 0,
    touch_last_y:       i32                  = 0,
    touch_moved_far:    bool                 = false,
    touch_down_ms:      i64                  = 0,
    pressed_action:     i32                  = ACT_NONE,
    pressed_arg:        i32                  = -1,
    frame_no:           i32                  = 0,
    now_ms:             i64                  = 0,
    reload_gen:         i32                  = 1,
    tap_counter:        i32                  = 0,
    sandbox_dir:        u8[..256]            = "",
    deep_link:          u8[..256]            = "",
    next_media_req_id:  i32                  = 1,
    portrait: mobile_media::Selection = mobile_media::Selection { .. },
    portrait_bytes: u8[>..] = [],
    media_selection: mobile_media::Selection = mobile_media::Selection { .. },
    nickname_change: mobile_profile::NicknameChange = mobile_profile::NicknameChange { .. },
    verified_package: u8[..512] = "",
    qr_owner: u8[..128] = "",
    qr_modules: u8[>..] = [],
    qr_side: i64 = 0,
    wallet_backup: u8[..148] = "",
    wallet_import_seq: i64 = 0,
    recovering: bool = false,
    recovery_waiting: bool = false,
    recovery_error: u8[..256] = "",
    wallet_backup_pick: bool = false,
    wallet_backup_req: i32 = 0,
    qr_album_pick: bool = false,
    qr_album_req: i32 = 0,
    qr_login: mobile_qr_login::Flow = mobile_qr_login::Flow { .. },
    attachment_ordinal: i64 = 0,
    motion:             mobile_motion::MotionState = mobile_motion::MotionState { .. },
    intro_active:       bool                 = false,
    intro_leaving:      bool                 = false,
    intro_started_ms:   i64                  = 0,
    intro_leave_ms:     i64                  = 0,
    auth_started_ms:    i64                  = 0,
    logo_uploaded:      bool                 = false,
    bg_uploaded:        bool                 = false,
    heat_uploaded:      bool                 = false,
    ptr_nx:             f32                  = 0.5,
    ptr_ny:             f32                  = 0.5,
    heat_px:            f32                  = 0.36,
    heat_py:            f32                  = 0.52,
    heat_hov:           f32                  = 0.0,
    img_lru:            mobile_nav::ImgLru   = mobile_nav::ImgLru { .. },
}

// KChat Zeron / KStack Monochrome Palette (default ACCENT_NEUTRAL = KStack Ink #1A1A1A).
fn accent_hex(accent: i32) -> u32
    ensures accent != message::ACCENT_NEUTRAL || result == 0x1a1a1a
{
    if accent == message::ACCENT_NEUTRAL { return 0x1a1a1a; } // Default = KStack Monochrome Ink
    if accent == message::ACCENT_BLUE    { return 0x336fff; } // KChat Aurora Blue
    if accent == message::ACCENT_VIOLET  { return 0x7142b6; } // Zeron Violet
    if accent == message::ACCENT_TEAL    { return 0x07c160; } // Classic Emerald / WeChat Green
    if accent == message::ACCENT_ROSE    { return 0xb93c67; } // Zeron Rose
    if accent == message::ACCENT_AMBER   { return 0xd97706; } // Zeron Amber
    return 0x1a1a1a;
}

fn accent_deep_hex(accent: i32) -> u32
    ensures accent != message::ACCENT_NEUTRAL || result == 0x000000
{
    if accent == message::ACCENT_NEUTRAL { return 0x000000; }
    if accent == message::ACCENT_BLUE    { return 0x204fc8; }
    if accent == message::ACCENT_VIOLET  { return 0x5f3799; }
    if accent == message::ACCENT_TEAL    { return 0x06ad56; }
    if accent == message::ACCENT_ROSE    { return 0x9d3257; }
    if accent == message::ACCENT_AMBER   { return 0xb45309; }
    return 0x000000;
}

fn accent_fg_dark_hex(accent: i32) -> u32
    ensures accent != message::ACCENT_NEUTRAL || result == 0xf9f9f9
{
    if accent == message::ACCENT_NEUTRAL { return 0xf9f9f9; }
    if accent == message::ACCENT_BLUE    { return 0x7aa7ff; }
    if accent == message::ACCENT_VIOLET  { return 0xa78bfa; }
    if accent == message::ACCENT_TEAL    { return 0x34d399; }
    if accent == message::ACCENT_ROSE    { return 0xfb7185; }
    if accent == message::ACCENT_AMBER   { return 0xfbbf24; }
    return 0xf9f9f9;
}

fn make_palette(dark: bool, accent: i32) -> Palette {
    let prim_h = accent_hex(accent);
    let deep_h = accent_deep_hex(accent);
    let is_classic_green = (accent == message::ACCENT_TEAL);
    let is_neutral = (accent == message::ACCENT_NEUTRAL);
    if dark {
        let dark_prim = if is_neutral { 0xe8e8e8 } else { prim_h };
        let dark_deep = if is_neutral { 0xc4c4c4 } else { deep_h };
        let dark_bub = if is_classic_green { 0x2aae67 } else if is_neutral { 0x383838 } else { prim_h };
        return Palette {
            bg:             mobile_kmob::rgba(0x1b1b1b),
            surface:        mobile_kmob::rgba(0x1f1f1f),
            bar:            mobile_kmob::rgba(0x171b22),
            pinned:         mobile_kmob::rgba(0x252525),
            tonal:          mobile_kmob::rgba(0x292929),
            tonal_pressed:  mobile_kmob::rgba(0x3a3a3a),
            divider:        mobile_kmob::rgba(0xffffff, 20),
            ink:            mobile_kmob::rgba(0xf9f9f9),
            strong:         mobile_kmob::rgba(0xf9f9f9),
            muted:          mobile_kmob::rgba(0xa3aec2),
            faint:          mobile_kmob::rgba(0x8a8a8a),
            link:           mobile_kmob::rgba(0x9bc0ff),
            primary:        mobile_kmob::rgba(dark_prim),
            primary_deep:   mobile_kmob::rgba(dark_deep),
            primary_bg:     mobile_kmob::rgba(if is_neutral { 0xf2f2f2 } else { dark_prim }, 32),
            primary_fg:     mobile_kmob::rgba(accent_fg_dark_hex(accent)),
            primary_on:     mobile_kmob::rgba(if is_neutral { 0x111111 } else { 0xffffff }),
            bubble_in:      mobile_kmob::rgba(0x292929),
            bubble_out:     mobile_kmob::rgba(dark_bub),
            bubble_out_ink: mobile_kmob::rgba(if is_classic_green { 0x0b1a10 } else { 0xf9f9f9 }),
            bubble_out_card:  if is_classic_green { mobile_kmob::rgba(0x000000, 26) } else { mobile_kmob::rgba(0xffffff, 34) },
            bubble_out_muted: if is_classic_green { mobile_kmob::rgba(0x0b1a10, 180) } else { mobile_kmob::rgba(0xffffff, 196) },
            bubble_shadow:  mobile_kmob::rgba(0x000000, 60),
            green:          mobile_kmob::rgba(0x4ade80),
            green_bg:       mobile_kmob::rgba(0x16a34a, 38),
            danger:         mobile_kmob::rgba(0xff7a7a),
            danger_bg:      mobile_kmob::rgba(0xef4444, 34),
            amber:          mobile_kmob::rgba(0xfbbf24),
            amber_bg:       mobile_kmob::rgba(0xf59e0b, 34),
            scrim:          mobile_kmob::rgba(0x000000, 145),
            popover:        mobile_kmob::rgba(0x292929),
            group_frame:    mobile_kmob::rgba(0x292929),
        };
    }
    return Palette {
        bg:             mobile_kmob::rgba(0xf5f5f5),
        surface:        mobile_kmob::rgba(0xffffff),
        bar:            mobile_kmob::rgba(0xf1f4f8),
        pinned:         mobile_kmob::rgba(0xeeeeee),
        tonal:          mobile_kmob::rgba(0xeeeeee),
        tonal_pressed:  mobile_kmob::rgba(0xe5e5e5),
        divider:        mobile_kmob::rgba(0x1a1a1a, 24),
        ink:            mobile_kmob::rgba(0x0a0a0a),
        strong:         mobile_kmob::rgba(0x0a0a0a),
        muted:          mobile_kmob::rgba(0x667188),
        faint:          mobile_kmob::rgba(0x888888),
        link:           mobile_kmob::rgba(0x245bc4),
        primary:        mobile_kmob::rgba(prim_h),
        primary_deep:   mobile_kmob::rgba(deep_h),
        primary_bg:     mobile_kmob::rgba(prim_h, 20),
        primary_fg:     mobile_kmob::rgba(if is_neutral { 0x0a0a0a } else { prim_h }),
        primary_on:     mobile_kmob::rgba(0xffffff),
        bubble_in:      mobile_kmob::rgba(0xffffff),
        bubble_out:     mobile_kmob::rgba(if is_classic_green { 0x95ec69 } else { prim_h }),
        bubble_out_ink: mobile_kmob::rgba(if is_classic_green { 0x111318 } else { 0xffffff }),
        bubble_out_card:  if is_classic_green { mobile_kmob::rgba(0x000000, 22) } else { mobile_kmob::rgba(0xffffff, 36) },
        bubble_out_muted: if is_classic_green { mobile_kmob::rgba(0x111318, 172) } else { mobile_kmob::rgba(0xffffff, 200) },
        bubble_shadow:  mobile_kmob::rgba(0x0a0a0a, 14),
        green:          mobile_kmob::rgba(0x15803d),
        green_bg:       mobile_kmob::rgba(0x15803d, 22),
        danger:         mobile_kmob::rgba(0xdc2626),
        danger_bg:      mobile_kmob::rgba(0xdc2626, 20),
        amber:          mobile_kmob::rgba(0xc26a00),
        amber_bg:       mobile_kmob::rgba(0xc26a00, 22),
        scrim:          mobile_kmob::rgba(0x0a0a0a, 110),
        popover:        mobile_kmob::rgba(0x262626),
        group_frame:    mobile_kmob::rgba(0xe5e5e5),
    };
}

fn effective_dark(st: const chat_state::KChatState&, ui: const MobileUiState&) -> bool {
    return settings_sync::effective_dark(st.theme_mode, ui.sys_dark);
}

fn is_pressed(ui: const MobileUiState&, act: i32, arg: i32 = 0) -> bool {
    return ui.touch_active && !ui.touch_moved_far && ui.pressed_action == act && (arg < 0 || ui.pressed_arg == arg);
}

fn scaled_pt(base_pt: i32, font_level: i32) -> i32 {
    if font_level <= 0 { return if base_pt > 11 { base_pt - 1 } else { base_pt }; }
    if font_level >= 2 { return base_pt + 2; }
    return base_pt;
}

// Exact KChat Desktop theme::avatar_color 8-hue deterministic palette
fn avatar_color(seed: const u8[:]) -> u32 {
    let pal: u32[8] = [0x245bc4, 0x08776d, 0x7142b6, 0x2762cc, 0x955a08, 0xb93c67, 0x217a53, 0x7844c4];
    var h: u32 = 2166136261;
    for i in seed.len { h = (h ^ seed[i]) * 16777619; }
    return mobile_kmob::rgba(pal[(h % 8) as! i32]);
}

fn first_utf8_glyph(s: const u8[:], out: u8[>..]&) {
    out.clear();
    if s.len == 0 { out.push('K'); return; }
    if s.len >= 3 && s[0] == '0' && (s[1] == 'x' || s[1] == 'X') {
        let ch = s[2];
        out.push(if ch >= 'a' && ch <= 'z' { ch - 32 } else { ch });
        return;
    }
    let b = s[0];
    var n: i64 = 1;
    if b >= 0xf0 { n = 4; }
    else if b >= 0xe0 { n = 3; }
    else if b >= 0xc0 { n = 2; }
    if n > s.len { n = s.len; }
    if n == 1 && b >= 'a' && b <= 'z' { out.push(b - 32); return; }
    out.append(s[..n]);
}

fn short_wallet(addr: const u8[:], out: u8[>..]&) {
    out.clear();
    if addr.len <= 16 { out.append(addr); return; }
    out.append(addr[..8]);
    out.append("…");
    out.append(addr[(addr.len - 6)..]);
}

fn lang_short_label(lang: i32) -> const u8[:] {
    if lang == message::LANG_EN { return "English"; }
    if lang == message::LANG_FA { return "فارسی"; }
    return "简体中文";
}

// =========================================================================
// Unified 1.5dp Crisp Vector Icon Library
// =========================================================================

fn draw_back_chevron(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32, rtl: bool) {
    if rtl {
        mobile_kmob::line(fb, cx - 3, cy - 8, cx + 5, cy, 18, col);
        mobile_kmob::line(fb, cx + 5, cy, cx - 3, cy + 8, 18, col);
    } else {
        mobile_kmob::line(fb, cx + 3, cy - 8, cx - 5, cy, 18, col);
        mobile_kmob::line(fb, cx - 5, cy, cx + 3, cy + 8, 18, col);
    }
}

fn draw_chevron_small(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32, down: bool) {
    if down {
        mobile_kmob::line(fb, cx - 4, cy - 2, cx, cy + 2, 15, col);
        mobile_kmob::line(fb, cx, cy + 2, cx + 4, cy - 2, 15, col);
    } else {
        mobile_kmob::line(fb, cx - 2, cy - 5, cx + 3, cy, 15, col);
        mobile_kmob::line(fb, cx + 3, cy, cx - 2, cy + 5, 15, col);
    }
}

fn draw_search_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 8, cy - 8, 13, 13, 7, 0, col, 1);
    mobile_kmob::line(fb, cx + 3, cy + 3, cx + 8, cy + 8, 15, col);
}

fn draw_circle_plus_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 10, cy - 10, 20, 20, 10, 0, col, 1);
    mobile_kmob::line(fb, cx - 5, cy, cx + 5, cy, 15, col);
    mobile_kmob::line(fb, cx, cy - 5, cx, cy + 5, 15, col);
}

fn draw_add_friend_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 7, cy - 8, 8, 8, 4, 0, col, 1);
    mobile_kmob::rect(fb, cx - 11, cy + 2, 15, 6, 3, 0, col, 1);
    mobile_kmob::line(fb, cx + 5, cy - 2, cx + 11, cy - 2, 16, col);
    mobile_kmob::line(fb, cx + 8, cy - 5, cx + 8, cy + 1, 16, col);
}

fn draw_group_chat_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 8, cy - 8, 7, 7, 4, 0, col, 1);
    mobile_kmob::rect(fb, cx - 11, cy + 1, 13, 6, 3, 0, col, 1);
    mobile_kmob::rect(fb, cx + 2, cy - 6, 6, 6, 3, 0, col, 1);
    mobile_kmob::rect(fb, cx + 2, cy + 2, 9, 5, 2, 0, col, 1);
}

fn draw_scan_frame_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::line(fb, cx - 8, cy - 8, cx - 3, cy - 8, 16, col);
    mobile_kmob::line(fb, cx - 8, cy - 8, cx - 8, cy - 3, 16, col);
    mobile_kmob::line(fb, cx + 3, cy - 8, cx + 8, cy - 8, 16, col);
    mobile_kmob::line(fb, cx + 8, cy - 8, cx + 8, cy - 3, 16, col);
    mobile_kmob::line(fb, cx - 8, cy + 8, cx - 3, cy + 8, 16, col);
    mobile_kmob::line(fb, cx - 8, cy + 8, cx - 8, cy + 3, 16, col);
    mobile_kmob::line(fb, cx + 3, cy + 8, cx + 8, cy + 8, 16, col);
    mobile_kmob::line(fb, cx + 8, cy + 8, cx + 8, cy + 3, 16, col);
    mobile_kmob::line(fb, cx - 6, cy, cx + 6, cy, 15, col);
}

fn draw_more_dots(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 9, cy - 2, 4, 4, 2, col);
    mobile_kmob::rect(fb, cx - 2, cy - 2, 4, 4, 2, col);
    mobile_kmob::rect(fb, cx + 5, cy - 2, 4, 4, 2, col);
}

fn draw_voice_wave_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 11, cy - 11, 22, 22, 11, 0, col, 1);
    mobile_kmob::rect(fb, cx - 6, cy - 1, 3, 3, 2, col);
    mobile_kmob::line(fb, cx - 1, cy - 3, cx + 1, cy, 15, col);
    mobile_kmob::line(fb, cx + 1, cy, cx - 1, cy + 3, 15, col);
    mobile_kmob::line(fb, cx + 3, cy - 5, cx + 5, cy, 15, col);
    mobile_kmob::line(fb, cx + 5, cy, cx + 3, cy + 5, 15, col);
}

fn draw_keyboard_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 11, cy - 11, 22, 22, 11, 0, col, 1);
    mobile_kmob::rect(fb, cx - 6, cy - 4, 3, 2, 1, col);
    mobile_kmob::rect(fb, cx - 1, cy - 4, 3, 2, 1, col);
    mobile_kmob::rect(fb, cx + 4, cy - 4, 3, 2, 1, col);
    mobile_kmob::rect(fb, cx - 6, cy, 3, 2, 1, col);
    mobile_kmob::rect(fb, cx - 1, cy, 3, 2, 1, col);
    mobile_kmob::rect(fb, cx + 4, cy, 3, 2, 1, col);
    mobile_kmob::rect(fb, cx - 4, cy + 4, 8, 2, 1, col);
}

fn draw_emoji_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 11, cy - 11, 22, 22, 11, 0, col, 1);
    mobile_kmob::rect(fb, cx - 5, cy - 4, 3, 3, 2, col);
    mobile_kmob::rect(fb, cx + 2, cy - 4, 3, 3, 2, col);
    mobile_kmob::line(fb, cx - 5, cy + 2, cx, cy + 5, 16, col);
    mobile_kmob::line(fb, cx, cy + 5, cx + 5, cy + 2, 16, col);
}

fn draw_translate_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    // Crisp "文/A" micro glyph inside 20dp square
    mobile_kmob::line(fb, cx - 7, cy - 4, cx + 1, cy - 4, 15, col);
    mobile_kmob::line(fb, cx - 3, cy - 7, cx - 3, cy - 4, 15, col);
    mobile_kmob::line(fb, cx - 6, cy - 3, cx - 1, cy + 3, 14, col);
    mobile_kmob::line(fb, cx, cy - 3, cx - 6, cy + 3, 14, col);
    mobile_kmob::line(fb, cx + 2, cy + 6, cx + 5, cy - 1, 15, col);
    mobile_kmob::line(fb, cx + 5, cy - 1, cx + 8, cy + 6, 15, col);
    mobile_kmob::line(fb, cx + 3, cy + 4, cx + 7, cy + 4, 13, col);
}

fn draw_server_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 8, cy - 7, 16, 6, 2, 0, col, 1);
    mobile_kmob::rect(fb, cx - 8, cy + 1, 16, 6, 2, 0, col, 1);
    mobile_kmob::rect(fb, cx - 5, cy - 5, 2, 2, 1, col);
    mobile_kmob::rect(fb, cx - 5, cy + 3, 2, 2, 1, col);
}

fn draw_bell_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 2, cy - 9, 4, 2, 1, col);
    mobile_kmob::rect(fb, cx - 5, cy - 7, 10, 7, 5, 0, col, 1);
    mobile_kmob::line(fb, cx - 5, cy - 2, cx - 7, cy + 4, 15, col);
    mobile_kmob::line(fb, cx + 5, cy - 2, cx + 7, cy + 4, 15, col);
    mobile_kmob::line(fb, cx - 8, cy + 4, cx + 8, cy + 4, 16, col);
    mobile_kmob::rect(fb, cx - 2, cy + 6, 4, 3, 2, col);
}

fn draw_mute_bell_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 4, cy - 5, 8, 6, 4, 0, col, 1);
    mobile_kmob::line(fb, cx - 5, cy + 2, cx + 5, cy + 2, 13, col);
    mobile_kmob::line(fb, cx - 6, cy - 5, cx + 6, cy + 5, 14, col);
}

fn draw_star_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::line(fb, cx, cy - 8, cx + 5, cy + 6, 15, col);
    mobile_kmob::line(fb, cx + 5, cy + 6, cx - 7, cy - 2, 15, col);
    mobile_kmob::line(fb, cx - 7, cy - 2, cx + 7, cy - 2, 15, col);
    mobile_kmob::line(fb, cx + 7, cy - 2, cx - 5, cy + 6, 15, col);
    mobile_kmob::line(fb, cx - 5, cy + 6, cx, cy - 8, 15, col);
}

fn draw_devices_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 9, cy - 7, 13, 10, 2, 0, col, 1);
    mobile_kmob::line(fb, cx - 6, cy + 5, cx + 1, cy + 5, 15, col);
    mobile_kmob::rect(fb, cx + 2, cy - 2, 7, 10, 2, 0, col, 1);
}

fn draw_shield_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::line(fb, cx, cy - 8, cx + 7, cy - 5, 15, col);
    mobile_kmob::line(fb, cx + 7, cy - 5, cx + 6, cy + 2, 15, col);
    mobile_kmob::line(fb, cx + 6, cy + 2, cx, cy + 8, 15, col);
    mobile_kmob::line(fb, cx, cy + 8, cx - 6, cy + 2, 15, col);
    mobile_kmob::line(fb, cx - 6, cy + 2, cx - 7, cy - 5, 15, col);
    mobile_kmob::line(fb, cx - 7, cy - 5, cx, cy - 8, 15, col);
}

fn draw_gear_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    // Clean 3-rail sliders preferences icon (modern iOS/WeChat/Zeron standard)
    mobile_kmob::line(fb, cx - 8, cy - 5, cx + 8, cy - 5, 15, col);
    mobile_kmob::rect(fb, cx - 5, cy - 7, 4, 4, 2, col);
    mobile_kmob::line(fb, cx - 8, cy, cx + 8, cy, 15, col);
    mobile_kmob::rect(fb, cx + 1, cy - 2, 4, 4, 2, col);
    mobile_kmob::line(fb, cx - 8, cy + 5, cx + 8, cy + 5, 15, col);
    mobile_kmob::rect(fb, cx - 3, cy + 3, 4, 4, 2, col);
}

fn draw_info_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 8, cy - 8, 16, 16, 8, 0, col, 1);
    mobile_kmob::rect(fb, cx - 1, cy - 5, 2, 2, 1, col);
    mobile_kmob::line(fb, cx, cy - 1, cx, cy + 5, 16, col);
}

fn draw_sparkle_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    // Crisp 4-point diamond sparkle (✦)
    mobile_kmob::line(fb, cx, cy - 6, cx + 2, cy - 2, 14, col);
    mobile_kmob::line(fb, cx + 2, cy - 2, cx + 6, cy, 14, col);
    mobile_kmob::line(fb, cx + 6, cy, cx + 2, cy + 2, 14, col);
    mobile_kmob::line(fb, cx + 2, cy + 2, cx, cy + 6, 14, col);
    mobile_kmob::line(fb, cx, cy + 6, cx - 2, cy + 2, 14, col);
    mobile_kmob::line(fb, cx - 2, cy + 2, cx - 6, cy, 14, col);
    mobile_kmob::line(fb, cx - 6, cy, cx - 2, cy - 2, 14, col);
    mobile_kmob::line(fb, cx - 2, cy - 2, cx, cy - 6, 14, col);
}

fn draw_qr_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 7, cy - 7, 6, 6, 1, 0, col, 1);
    mobile_kmob::rect(fb, cx + 1, cy - 7, 6, 6, 1, 0, col, 1);
    mobile_kmob::rect(fb, cx - 7, cy + 1, 6, 6, 1, 0, col, 1);
    mobile_kmob::rect(fb, cx + 2, cy + 2, 2, 2, 0, col);
    mobile_kmob::rect(fb, cx + 5, cy + 5, 2, 2, 0, col);
}

fn draw_sync_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    mobile_kmob::rect(fb, cx - 7, cy - 7, 14, 14, 7, 0, col, 1);
    // Crisp top-right clockwise arrowhead + bottom-left counter arrowhead
    mobile_kmob::line(fb, cx + 3, cy - 5, cx + 7, cy - 2, 16, col);
    mobile_kmob::line(fb, cx + 7, cy - 6, cx + 7, cy - 2, 16, col);
    mobile_kmob::line(fb, cx - 7, cy + 2, cx - 3, cy + 5, 16, col);
    mobile_kmob::line(fb, cx - 7, cy + 2, cx - 7, cy + 6, 16, col);
}

fn draw_check_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32, dbl: bool) {
    mobile_kmob::line(fb, cx - 4, cy, cx - 1, cy + 3, 16, col);
    mobile_kmob::line(fb, cx - 1, cy + 3, cx + 4, cy - 3, 16, col);
    if dbl {
        mobile_kmob::line(fb, cx, cy + 2, cx + 2, cy + 3, 16, col);
        mobile_kmob::line(fb, cx + 2, cy + 3, cx + 7, cy - 3, 16, col);
    }
}

fn draw_tab_icon(fb: mobile_kmob::FrameBuilder&, tab_idx: i32, cx: i32, cy: i32, col: u32, filled: bool, cut_col: u32 = 0xffffffff) {
    if tab_idx == 0 {
        if filled {
            mobile_kmob::rect(fb, cx - 10, cy - 8, 20, 14, 7, col);
            mobile_kmob::triangle(fb, cx - 8, cy + 4, 6, 5, 3, col);
        } else {
            mobile_kmob::rect(fb, cx - 10, cy - 8, 20, 14, 7, 0, col, 1);
            mobile_kmob::line(fb, cx - 5, cy + 5, cx - 8, cy + 9, 15, col);
        }
    } else if tab_idx == 1 {
        if filled {
            mobile_kmob::rect(fb, cx - 8, cy - 8, 8, 8, 4, col);
            mobile_kmob::rect(fb, cx - 12, cy + 2, 15, 7, 3, col);
            mobile_kmob::rect(fb, cx + 2, cy - 7, 6, 6, 3, col);
            mobile_kmob::rect(fb, cx + 1, cy + 2, 10, 7, 3, col);
        } else {
            mobile_kmob::rect(fb, cx - 8, cy - 8, 8, 8, 4, 0, col, 1);
            mobile_kmob::rect(fb, cx - 12, cy + 2, 14, 7, 3, 0, col, 1);
            mobile_kmob::rect(fb, cx + 3, cy - 7, 6, 6, 3, 0, col, 1);
            mobile_kmob::line(fb, cx + 4, cy + 3, cx + 10, cy + 3, 15, col);
            mobile_kmob::line(fb, cx + 10, cy + 3, cx + 10, cy + 8, 15, col);
        }
    } else if tab_idx == 2 {
        // Wallet icon (aligned with Desktop & Web)
        if filled {
            mobile_kmob::rect(fb, cx - 10, cy - 7, 20, 14, 3, col);
            mobile_kmob::line(fb, cx - 10, cy - 2, cx + 10, cy - 2, 16, cut_col);
            mobile_kmob::rect(fb, cx + 4, cy + 1, 3, 3, 2, cut_col);
        } else {
            mobile_kmob::rect(fb, cx - 10, cy - 7, 20, 14, 3, 0, col, 1);
            mobile_kmob::line(fb, cx - 10, cy - 2, cx + 10, cy - 2, 14, col);
            mobile_kmob::rect(fb, cx + 4, cy + 1, 3, 3, 2, col);
        }
    } else {
        if filled {
            mobile_kmob::rect(fb, cx - 4, cy - 9, 8, 8, 4, col);
            mobile_kmob::rect(fb, cx - 10, cy + 2, 20, 7, 4, col);
        } else {
            mobile_kmob::rect(fb, cx - 4, cy - 9, 8, 8, 4, 0, col, 1);
            mobile_kmob::rect(fb, cx - 10, cy + 2, 20, 7, 4, 0, col, 1);
        }
    }
}

fn draw_refresh_icon(fb: mobile_kmob::FrameBuilder&, cx: i32, cy: i32, col: u32) {
    // Crisp 280-degree open circular arrow (gap at 1:30..3:30) + clockwise V arrowhead
    mobile_kmob::line(fb, cx + 7, cy + 2, cx + 5, cy + 5, 18, col);
    mobile_kmob::line(fb, cx + 5, cy + 5, cx, cy + 7, 18, col);
    mobile_kmob::line(fb, cx, cy + 7, cx - 5, cy + 5, 18, col);
    mobile_kmob::line(fb, cx - 5, cy + 5, cx - 7, cy, 18, col);
    mobile_kmob::line(fb, cx - 7, cy, cx - 5, cy - 5, 18, col);
    mobile_kmob::line(fb, cx - 5, cy - 5, cx, cy - 7, 18, col);
    mobile_kmob::line(fb, cx, cy - 7, cx + 5, cy - 5, 18, col);
    mobile_kmob::line(fb, cx + 5, cy - 5, cx + 5, cy - 9, 18, col);
    mobile_kmob::line(fb, cx + 5, cy - 5, cx + 1, cy - 5, 18, col);
}

fn draw_plus_tile_icon(fb: mobile_kmob::FrameBuilder&, idx: i32, cx: i32, cy: i32, col: u32) {
    if idx == 0 {
        mobile_kmob::rect(fb, cx - 10, cy - 8, 20, 16, 3, 0, col, 1);
        mobile_kmob::rect(fb, cx - 6, cy - 4, 3, 3, 2, col);
        mobile_kmob::line(fb, cx - 7, cy + 6, cx - 2, cy + 1, 16, col);
        mobile_kmob::line(fb, cx - 2, cy + 1, cx + 2, cy + 4, 16, col);
        mobile_kmob::line(fb, cx + 2, cy + 4, cx + 7, cy - 1, 16, col);
    } else if idx == 1 {
        mobile_kmob::rect(fb, cx - 10, cy - 6, 20, 14, 3, 0, col, 1);
        mobile_kmob::rect(fb, cx - 4, cy - 9, 8, 3, 1, col);
        mobile_kmob::rect(fb, cx - 4, cy - 2, 8, 8, 4, 0, col, 1);
    } else if idx == 2 {
        mobile_kmob::rect(fb, cx - 8, cy - 9, 16, 18, 3, 0, col, 1);
        mobile_kmob::line(fb, cx - 4, cy - 2, cx + 4, cy - 2, 15, col);
        mobile_kmob::line(fb, cx - 4, cy + 2, cx + 4, cy + 2, 15, col);
        mobile_kmob::line(fb, cx - 4, cy + 6, cx + 1, cy + 6, 15, col);
    } else if idx == 3 {
        mobile_kmob::rect(fb, cx - 4, cy - 9, 8, 11, 4, 0, col, 1);
        mobile_kmob::line(fb, cx - 7, cy - 1, cx - 7, cy + 3, 15, col);
        mobile_kmob::line(fb, cx + 7, cy - 1, cx + 7, cy + 3, 15, col);
        mobile_kmob::line(fb, cx - 7, cy + 3, cx + 7, cy + 3, 15, col);
        mobile_kmob::line(fb, cx, cy + 3, cx, cy + 8, 15, col);
        mobile_kmob::line(fb, cx - 4, cy + 8, cx + 4, cy + 8, 15, col);
    } else if idx == 4 {
        draw_translate_icon(fb, cx, cy, col);
    } else if idx == 5 {
        draw_star_icon(fb, cx, cy, col);
    } else if idx == 7 {
        // Red packet envelope icon
        mobile_kmob::rect(fb, cx - 8, cy - 10, 16, 20, 3, 0xD94B38FF);
        mobile_kmob::rect(fb, cx - 3, cy - 3, 6, 6, 3, 0xFCE09CFF);
    } else if idx == 8 {
        // Transfer bidirectional arrow icon
        mobile_kmob::rect(fb, cx - 10, cy - 10, 20, 20, 10, 0xFA9D3BFF);
        mobile_kmob::line(fb, cx - 5, cy - 2, cx + 5, cy - 2, 16, 0xFFFFFFFF);
        mobile_kmob::line(fb, cx + 2, cy - 5, cx + 5, cy - 2, 16, 0xFFFFFFFF);
        mobile_kmob::line(fb, cx - 5, cy + 3, cx + 5, cy + 3, 16, 0xFFFFFFFF);
        mobile_kmob::line(fb, cx - 2, cy + 6, cx - 5, cy + 3, 16, 0xFFFFFFFF);
    } else {
        draw_search_icon(fb, cx, cy, col);
    }
}

// =========================================================================
// Squircle Avatars + Real GroupFace 2x2 / 3x3 Collage Renderer
// =========================================================================

fn draw_group_avatar(fb: mobile_kmob::FrameBuilder&, p: const Palette&, st: const chat_state::KChatState&,
                     ui: const MobileUiState&, x: i32, y: i32, sz: i32, gid: const u8[:], label: const u8[:]) {
    let rad: i32 = if sz >= 56 { 10 } else if sz >= 44 { 8 } else { 6 };
    let gi = chat_state::group_index(st, gid);
    let slot_i = if gi >= 0 { mobile_nav::lru_find(ui.img_lru, st.groups[gi].group_portrait[..]) } else { -1 };
    if slot_i >= 0 && ui.img_lru.slots[slot_i].ready && ui.img_lru.slots[slot_i].image_id > 0 {
        mobile_kmob::image(fb, x, y, sz, sz, rad, ui.img_lru.slots[slot_i].image_id, mobile_kmob::FIT_COVER);
        return;
    }
    mobile_kmob::rect(fb, x, y, sz, sz, rad, p.group_frame);
    let pad_i: i32 = 2;
    let gap_i: i32 = 2;
    if gi >= 0 && st.groups[gi].faces.len >= 2 {
        let fc = st.groups[gi].faces.len as! i32;
        let cols = mobile_nav::group_collage_cols(fc);
        let cell: i32 = (sz - pad_i * 2 - gap_i * (cols - 1)) / cols;
        let lim = if fc > cols * cols { cols * cols } else { fc };
        var ch: u8[>..] = [];
        for fi in lim {
            let face = st.groups[gi].faces[fi];
            let cx = x + pad_i + (fi % cols) * (cell + gap_i);
            let cy = y + pad_i + (fi / cols) * (cell + gap_i);
            let fslot = mobile_nav::lru_find(ui.img_lru, if face.uid[..] == st.session.user_id[..] { st.session.avatar[..] } else { face.photo[..] });
            if fslot >= 0 && ui.img_lru.slots[fslot].ready && ui.img_lru.slots[fslot].image_id > 0 {
                mobile_kmob::image(fb, cx, cy, cell, cell, 3, ui.img_lru.slots[fslot].image_id, mobile_kmob::FIT_COVER);
            } else {
                let nm = chat_state::resolve_user_name(st, face.uid[..], face.name[..], true);
                mobile_kmob::rect(fb, cx, cy, cell, cell, 3, avatar_color(face.uid[..]));
                first_utf8_glyph(nm, ch);
                mobile_kmob::text(fb, cx, cy, cell, cell, ch[..], if cell >= 20 { 10 } else { 8 }, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
            }
        }
        return;
    }
    // Fallback deterministic 2x2 collage when faces haven't synced yet
    let cell: i32 = (sz - pad_i * 2 - gap_i) / 2;
    let seeds: const u8[:][4] = ["a", "b", "c", "d"];
    var ch: u8[>..] = [];
    first_utf8_glyph(label, ch);
    for fi in 4 {
        let cx = x + pad_i + ((fi as! i32) % 2) * (cell + gap_i);
        let cy = y + pad_i + ((fi as! i32) / 2) * (cell + gap_i);
        mobile_kmob::rect(fb, cx, cy, cell, cell, 3, avatar_color(str(gid, seeds[fi])[..]));
        if fi == 0 {
            mobile_kmob::text(fb, cx, cy, cell, cell, ch[..], if cell >= 20 { 10 } else { 8 }, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
        }
    }
}

fn user_portrait_slot(st: const chat_state::KChatState&, ui: const MobileUiState&, uid: const u8[:]) -> i64 {
    if uid.len == 0 || ui.img_lru.count == 0 { return -1; }
    if uid == st.session.user_id[..] { return mobile_nav::lru_find(ui.img_lru,st.session.avatar[..]); }
    let i = chat_state::friend_index(st,uid);
    if i >= 0 && st.friends[i].avatar.len > 0 { return mobile_nav::lru_find(ui.img_lru,st.friends[i].avatar[..]); }
    for u in st.group_members {
        if u.user_id[..] == uid { return mobile_nav::lru_find(ui.img_lru,u.avatar[..]); }
    }
    return -1;
}

fn draw_avatar(fb: mobile_kmob::FrameBuilder&, p: const Palette&, st: const chat_state::KChatState&,
               ui: const MobileUiState&, x: i32, y: i32, sz: i32, key: const u8[:], label: const u8[:],
               is_group: bool = false) {
    if is_group && sz >= 32 {
        draw_group_avatar(fb, p, st, ui, x, y, sz, key, label);
        return;
    }
    let rad: i32 = if sz >= 56 { 10 } else if sz >= 44 { 8 } else { 6 };
    let slot_i = user_portrait_slot(st,ui,key);
    if slot_i >= 0 && ui.img_lru.slots[slot_i].ready && ui.img_lru.slots[slot_i].image_id > 0 {
        mobile_kmob::image(fb, x, y, sz, sz, rad, ui.img_lru.slots[slot_i].image_id, mobile_kmob::FIT_COVER);
        return;
    }
    let seed = if key.len > 0 { key } else { label };
    mobile_kmob::rect(fb, x, y, sz, sz, rad, avatar_color(seed));
    var ch: u8[>..] = [];
    first_utf8_glyph(label, ch);
    let fpt: i32 = if sz >= 56 { 24 } else if sz >= 44 { 19 } else if sz >= 38 { 16 } else { 13 };
    mobile_kmob::text(fb, x, y, sz, sz, ch[..], fpt, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
}

// WeChat-structure Bottom Tab Bar rendered in KChat Zeron palette (Zero M3 pill!)
fn draw_bottom_tabs(fb: mobile_kmob::FrameBuilder&, p: const Palette&, st: const chat_state::KChatState&, ui: const MobileUiState&) {
    let th: i32 = 56;
    let total_h = th + ui.safe_bottom;
    let y0 = ui.h - total_h;
    mobile_kmob::rect(fb, 0, y0, ui.w, total_h, 0, p.bar);
    mobile_kmob::line(fb, 0, y0, ui.w, y0, 6, p.divider);

    let cw = ui.w / 4;
    let unread = chat_state::total_unread(st);
    let reqs = chat_state::incoming_count(st);
    let labels: const u8[:][4] = [
        message::tr(st.zh, "Chats", "消息"),
        message::tr(st.zh, "Contacts", "通讯录"),
        message::tr(st.zh, "Wallet", "钱包"),
        message::tr(st.zh, "Me", "我")
    ];
    let ids: const u8[:][4] = ["tab_chats", "tab_contacts", "tab_wallet", "tab_me"];

    for ti in 4 {
        let slot: i32 = if st.rtl { 3 - (ti as! i32) } else { ti as! i32 };
        let x: i32 = slot * cw;
        let w_tab: i32 = if slot == 3 { ui.w - x } else { cw };
        let active = ui.tab == (ti as! i32);
        let col = if active { p.primary_fg } else { p.muted };
        let cx = x + w_tab / 2;
        if active && ui.motion.tab_bounce_p < 1000 {
            let bsc = mobile_motion::tab_bounce_scale_milli(ui.motion.tab_bounce_p);
            mobile_kmob::layer_begin(fb, x, y0, w_tab, th, 255);
            mobile_kmob::layer_scale_pivot(fb, cx, y0 + 20, bsc);
            draw_tab_icon(fb, ti as! i32, cx, y0 + 20, col, active, p.bar);
            mobile_kmob::layer_end(fb);
        } else {
            draw_tab_icon(fb, ti as! i32, cx, y0 + 20, col, active, p.bar);
        }
        mobile_kmob::text(fb, x, y0 + 36, w_tab, 15, labels[ti], 10, if active { 600 } else { 400 }, col, mobile_kmob::ALIGN_CENTER, true, st.rtl, true);

        let badge: i64 = if ti == 0 { unread } else if ti == 1 { reqs } else { 0 };
        if badge > 0 {
            var bs: u8[>..] = [];
            if badge > 99 { bs.append("99+"); } else { format(bs, badge); }
            let bw: i32 = if bs.len >= 3 { 24 } else if bs.len == 2 { 19 } else { 16 };
            let bx: i32 = cx + 8;
            mobile_kmob::rect(fb, bx, y0 + 6, bw, 16, 8, p.danger);
            mobile_kmob::text(fb, bx, y0 + 6, bw, 16, bs[..], 10, 700, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
        } else if ti == 3 && (st.update_state == chat_state::UPD_AVAILABLE || st.update_state == chat_state::UPD_READY_RESTART || st.update_release.has_update) {
            mobile_kmob::rect(fb, cx + 10, y0 + 8, 8, 8, 4, p.danger);
        }
        mobile_kmob::add_hit(fb, ACT_TAB_BASE + (ti as! i32), ti as! i32, x, y0, w_tab, total_h, mobile_kmob::ROLE_TAB, ids[ti], labels[ti]);
    }
}

// Shared centered WeChat-style Zeron Navigation Header
fn draw_nav_header(fb: mobile_kmob::FrameBuilder&, p: const Palette&, ui: const MobileUiState&,
                   title: const u8[:], rtl: bool, show_back: bool = true, back_act: i32 = ACT_BACK, back_arg: i32 = 0) -> i32 {
    let hh: i32 = 48;
    let hy = ui.safe_top;
    mobile_kmob::rect(fb, 0, 0, ui.w, hy + hh, 0, p.bar);
    mobile_kmob::line(fb, 0, hy + hh - 1, ui.w, hy + hh - 1, 6, p.divider);
    if show_back {
        let bx = if rtl { ui.w - 46 } else { 4 };
        draw_back_chevron(fb, bx + 20, hy + hh / 2, p.strong, rtl);
        mobile_kmob::add_hit(fb, back_act, back_arg, bx, hy, 46, hh, mobile_kmob::ROLE_BUTTON, "nav_back", "Back");
    }
    mobile_kmob::text(fb, 60, hy, ui.w - 120, hh, title, 17, 600, p.strong, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    return hy + hh;
}

// Cache the symbol across animation frames. The white margin is at least
// four modules on each side and each black run is one sharp-edged quad.
fn draw_qr_card_matrix(fb: mobile_kmob::FrameBuilder&, ui: MobileUiState&,
                       x: i32, y: i32, sz: i32, uid: const u8[:]) -> bool {
    if ui.qr_owner[..] != uid {
        ui.qr_side = mobile_qr::encode_card(uid,ui.qr_modules);
        ui.qr_owner.clear();
        if ui.qr_side != 0 { ui.qr_owner.append(uid); }
    }
    if ui.qr_side != 33 && ui.qr_side != 45 { return false; }
    let n = ui.qr_side as! i32;
    if sz < n + 8 || ui.qr_modules.len != n * n { return false; }
    let step = sz / (n + 8);
    let margin = (sz - step * n) / 2;
    mobile_kmob::rect(fb,x,y,sz,sz,0,0xffffffff);
    for r in n {
        var c: i32 = 0;
        while c < n {
            if ui.qr_modules[r * n + c] != 1 { c += 1; continue; }
            let first = c;
            while c < n && ui.qr_modules[r * n + c] == 1 { c += 1; }
            mobile_kmob::rect(fb,x + margin + first * step,y + margin + r * step,
                (c - first) * step,step,0,0x111318ff);
        }
    }
    return true;
}

fn emoji_tray_height(ui: const MobileUiState&) -> i32 {
    let inset = if ui.kb_height > ui.safe_bottom { ui.kb_height } else { ui.safe_bottom };
    let space = ui.h - ui.safe_top - 128 - inset;
    return inset + (if space < 144 { 144 } else if space > 292 { 292 } else { space });
}

fn draw_message_icon(fb: mobile_kmob::FrameBuilder&, act: i32, x: i32, y: i32, c: u32, bg: u32) {
    if act == ACT_MSG_TRANSLATE { draw_translate_icon(fb, x, y, c); }
    else if act == ACT_MSG_FAVORITE { draw_star_icon(fb, x, y, c); }
    else if act == ACT_MSG_PIN {
        mobile_kmob::line(fb, x - 5, y - 9, x + 5, y - 9, 18, c);
        mobile_kmob::line(fb, x - 4, y - 9, x - 4, y - 2, 18, c);
        mobile_kmob::line(fb, x + 4, y - 9, x + 4, y - 2, 18, c);
        mobile_kmob::line(fb, x - 4, y - 2, x - 8, y + 2, 18, c);
        mobile_kmob::line(fb, x + 4, y - 2, x + 8, y + 2, 18, c);
        mobile_kmob::line(fb, x - 8, y + 2, x + 8, y + 2, 18, c);
        mobile_kmob::line(fb, x, y + 2, x, y + 10, 18, c);
    } else if act == ACT_MSG_COPY {
        mobile_kmob::rect(fb, x - 9, y - 10, 13, 15, 3, 0, c, 2);
        mobile_kmob::rect(fb, x - 4, y - 5, 13, 15, 3, bg, c, 2);
    } else if act == ACT_MSG_MULTI_START {
        mobile_kmob::rect(fb, x - 9, y - 9, 18, 18, 5, 0, c, 2);
        mobile_kmob::line(fb, x - 5, y, x - 1, y + 4, 18, c);
        mobile_kmob::line(fb, x - 1, y + 4, x + 5, y - 4, 18, c);
    } else if act == ACT_MSG_EDIT {
        mobile_kmob::line(fb, x - 6, y + 6, x + 7, y - 7, 50, c);
        mobile_kmob::line(fb, x + 2, y - 6, x + 6, y - 2, 14, bg);
        mobile_kmob::line(fb, x - 9, y + 9, x - 6, y + 6, 20, c);
        mobile_kmob::line(fb, x - 2, y + 8, x + 9, y + 8, 18, c);
    } else if act == ACT_MSG_REPLY {
        mobile_kmob::rect(fb, x - 10, y - 8, 20, 14, 4, 0, c, 2);
        mobile_kmob::line(fb, x - 5, y - 1, x + 5, y - 1, 18, c);
        mobile_kmob::line(fb, x - 1, y + 6, x - 6, y + 10, 18, c);
    } else if act == ACT_MSG_DELETE {
        mobile_kmob::rect(fb, x - 7, y - 5, 14, 15, 3, 0, c, 2);
        mobile_kmob::line(fb, x - 10, y - 6, x + 10, y - 6, 18, c);
        mobile_kmob::line(fb, x - 3, y - 9, x + 3, y - 9, 18, c);
        mobile_kmob::line(fb, x - 2, y - 2, x - 2, y + 6, 15, c);
        mobile_kmob::line(fb, x + 2, y - 2, x + 2, y + 6, 15, c);
    } else if act == ACT_MSG_FORWARD || act == ACT_MSG_RECALL {
        let d: i32 = if act == ACT_MSG_FORWARD { 1 } else { -1 };
        mobile_kmob::line(fb, x - 8*d, y + 8, x - 8*d, y + 1, 20, c);
        mobile_kmob::line(fb, x - 8*d, y + 1, x - 4*d, y - 3, 20, c);
        mobile_kmob::line(fb, x - 4*d, y - 3, x + 9*d, y - 3, 20, c);
        mobile_kmob::line(fb, x + 9*d, y - 3, x + 3*d, y - 9, 20, c);
        mobile_kmob::line(fb, x + 9*d, y - 3, x + 3*d, y + 3, 20, c);
    }
}
