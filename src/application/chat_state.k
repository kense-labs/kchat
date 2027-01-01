// KChat Client Application Layer: State Machine & Use-Case Orchestration (Zero UI Framework Dependencies).

namespace chat_state;

import std;
import src.domain.unread;
import src.domain.outbox;
import src.domain.retry;
import src.domain.settings_sync;
import src.domain.thumbnail;
import src.domain.media_queue;
import json;
import time;
import src.domain.json_codec;
import src.domain.protocol;
import src.domain.message;
import src.domain.link_preview;
import src.domain.translator;
import src.domain.voice;
import src.domain.release_info;
import src.infrastructure.api_client;
import src.infrastructure.device_vault;
import src.domain.device_wallet;
import src.domain.crypto_pay;
import src.domain.qr_login_payload;
import src.domain.mobile_qr;
import src.infrastructure.attachments;
import src.infrastructure.http_bridge;
import src.infrastructure.preferences;
import src.infrastructure.ws_client;

// Default API endpoints (production cloud vs --dev/KCHAT_DEV loopback)
const DEFAULT_SERVER_URL:     const u8[:] = "https://212.74.39.37";
// Kept for server discovery and for the existing wallet and draft namespaces.
const DEFAULT_ROUTE:          const u8[:] = "100001";
const LEGACY_HTTP_SERVER_URL: const u8[:] = "http://212.74.39.37";
const PREVIOUS_SERVER_URL:    const u8[:] = "http://169.40.32.237:9000";
const DEV_SERVER_URL:         const u8[:] = "http://127.0.0.1:9000";

// Navigation sections
const NAV_CHATS:    i32 = 0;
const NAV_CONTACTS: i32 = 1;
const NAV_WALLET:   i32 = 2;
const NAV_SETTINGS: i32 = 3;

// Conversation filters
const FILTER_ALL:    i32 = 0;
const FILTER_UNREAD: i32 = 1;
const FILTER_GROUPS: i32 = 2;
const FILTER_PINNED: i32 = 3;

// GitHub Releases auto-updater states
const UPD_IDLE:          i32 = 0;
const UPD_CHECKING:      i32 = 1;
const UPD_UP_TO_DATE:    i32 = 2;
const UPD_AVAILABLE:     i32 = 3;
const UPD_DOWNLOADING:   i32 = 4;
const UPD_READY_RESTART: i32 = 5;
const UPD_ERROR:         i32 = 6;

// Contacts tabs
const TAB_REQUESTS:  i32 = 3;
const TAB_COLLAPSED: i32 = -1;
const TAB_FRIENDS:   i32 = 0;
const TAB_GROUPS:    i32 = 1;
const TAB_SEARCH:    i32 = 2;

// Auth mode
const AUTH_LOGIN:    i32 = 0;
const AUTH_REGISTER: i32 = 1;

// Modal kinds
const MODAL_NONE:         i32 = 0;
const MODAL_CREATE_GRP:   i32 = 1;
const MODAL_FORWARD:      i32 = 2;
const MODAL_READ_DETAIL:  i32 = 3;
const MODAL_INVITE:       i32 = 4;
const MODAL_ATTACHMENT:   i32 = 8;
const MODAL_MEMBERS:      i32 = 7;
const MODAL_FAVORITES:    i32 = 9;
const MODAL_MERGED:       i32 = 10;
const MODAL_REACT_DETAIL: i32 = 11;
const MODAL_SCREEN_PERM:  i32 = 12;
const MODAL_MIC_PERM:     i32 = 13;
const MODAL_SPEECH_PERM:  i32 = 14;
const MODAL_VOICE_SETUP:     i32 = 15;
const MODAL_SEND_RED_PACKET: i32 = 16;
const MODAL_OPEN_RED_PACKET: i32 = 17;
const MODAL_SEND_TRANSFER:   i32 = 18;
const MODAL_TRANSFER_DETAIL: i32 = 19;
const MODAL_WALLET_SUMMARY:  i32 = 20;

struct PayLedgerItem {
    entry_id:      u8[..64] = "",
    asset:         i32      = 0,
    kind:          u8[..64] = "",
    ref_id:        u8[..64] = "",
    delta_minor:   i64      = 0,
    balance_after: i64      = 0,
    created_time:  i64      = 0,
}

struct PayClaimItem {
    packet_id:    u8[..64]  = "",
    claimer_id:   u8[..128] = "",
    claimer_name: u8[..128] = "",
    amount_minor: i64       = 0,
    is_best_luck: bool      = false,
    claimed_time: i64       = 0,
}

struct PayTransferDetail {
    transfer_id:      u8[..64]  = "",
    sender_id:        u8[..128] = "",
    sender_name:      u8[..128] = "",
    sender_wallet:    u8[..64]  = "",
    recipient_id:     u8[..128] = "",
    recipient_name:   u8[..128] = "",
    recipient_wallet: u8[..64]  = "",
    asset:            i32       = 0,
    amount_minor:     i64       = 0,
    memo:             u8[..256] = "",
    status:           i32       = 0,
    created_time:     i64       = 0,
    settled_time:     i64       = 0,
}

struct PayPacketDetail {
    packet_id:        u8[..64]  = "",
    sender_id:        u8[..128] = "",
    sender_name:      u8[..128] = "",
    target_id:        u8[..128] = "",
    channel_type:     i32       = 1,
    kind:             i32       = 0,
    asset:            i32       = 0,
    total_minor:      i64       = 0,
    remaining_minor:  i64       = 0,
    total_count:      i64       = 1,
    claimed_count:    i64       = 0,
    greeting:         u8[..256] = "",
    status:           i32       = 0,
    my_claimed_minor: i64       = 0,
    created_time:     i64       = 0,
}

// Keep truncated previews valid for the native text renderer.
fn text_prefix(src: const u8[:], capacity: i64) -> i64 {
    if src.len <= capacity { return src.len; }
    var end = capacity;
    while end > 0 && (src[end] & 0xc0) == 0x80 { end -= 1; }
    return end;
}

// Bounded copy helpers
fn set64(dst: u8[..64]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 64 { 64 } else { src.len };
    dst.append(src[..n]);
}

fn set128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = text_prefix(src, 128);
    dst.append(src[..n]);
}

fn set256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = text_prefix(src, 256);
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

fn set2048(dst: u8[..2048]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 2048 { 2048 } else { src.len };
    dst.append(src[..n]);
}

fn set65536(dst: u8[..65536]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 65536 { 65536 } else { src.len };
    dst.append(src[..n]);
}
struct Session {
    active:         bool      = false,
    server_url:     u8[..512] = "",
    org_id:         u8[..64]  = "",
    app_key:        u8[..128] = "",
    ws_host:        u8[..256] = "",
    user_id:        u8[..128] = "",
    nickname:       u8[..128] = "",
    wallet_address: u8[..64]  = "",
    avatar:         u8[..512] = "",
    authorization:  u8[..512] = "",
    kchat_token:    u8[..512] = "",
    ws_session_id:  u8[..128] = "",
}

struct ConversationItem {
    target_id:    u8[..128] = "",
    channel_type: i32       = 1,
    latest_id:    u8[..128] = "",
    title:        u8[..128] = "",
    preview:      u8[..256] = "",
    sort_time:    i64       = 0,
    unread_count: i64       = 0,
    read_seq:     i64       = 0,
    is_top:       bool      = false,
    undisturb:    bool      = false,
    unread_tag:   bool      = false,
    mentioned:    bool      = false,
    mention_type: i32       = 0,
    member_count: i32       = 0,
    is_mute:      bool      = false,
}

struct Removal {
    owner:     u8[..128] = "",
    target:    u8[..128] = "",
    channel:   i32       = 0,
    latest:    u8[..128] = "",
    sort_time: i64       = 0,
    tag:       u8[..128] = "",
    started:   i64       = 0,
}

struct TypingEntry {
    target:      u8[..128] = "",
    channel:     i32       = 1,
    sender_id:   u8[..128] = "",
    sender_name: u8[..128] = "",
    until_ms:    i64       = 0,
}

struct Recipient {
    target_id:    u8[..128] = "",
    title:        u8[..128] = "",
    channel_type: i32       = 1,
    account:      u8[..128] = "",
}

struct Mention {
    start:    i64       = 0,
    group_id: u8[..128] = "",
    user_id:  u8[..128] = "",
    end:      i64       = 0,
}

struct Draft {
    target:   u8[..128]  = "",
    channel:  i32        = 1,
    text:     u8[..2048] = "",
    reply_id: u8[..128]  = "",
    preview:  u8[..256]  = "",
    replying: bool       = false,
    edit_id:  u8[..128]  = "",
    cursor:   i64        = -1,
    anchor:   i64        = -1,
}

struct ScrollPos {
    anchor_id:  u8[..128] = "",
    anchor_top: i32       = 0,
    target:     u8[..128] = "",
    channel:    i32       = 1,
    offset_y:   f32       = 0,
}

struct ChatMessage {
    context_only:  bool       = false,
    conv_target:   u8[..128]  = "",
    channel_type:  i32        = 1,
    msg_id:        u8[..128]  = "",
    client_uid:    u8[..128]  = "",
    sender_id:     u8[..128]  = "",
    sender_name:   u8[..128]  = "",
    msg_type:      u8[..64]   = "",
    raw_content:   u8[..4096] = "",
    text:          u8[..2048] = "",
    quoted_id:     u8[..128]  = "",
    reply_preview: u8[..256]  = "",
    photo_w:       i64        = 0,
    photo_h:       i64        = 0,
    file_name:     u8[..128]  = "",
    file_url:      u8[..512]  = "",
    file_size:     i64        = 0,
    msg_time:      i64        = 0,
    msg_seq:       i64        = 0,
    rejected:      bool       = false,
    uncertain:     bool       = false,
    forwarded:     bool       = false,
    is_send:       bool       = false,
    is_read:       bool       = false,
    read_count:    i32        = 0,
    member_count:  i32        = 0,
    is_recalled:   bool       = false,
    is_edited:     bool       = false,
}

struct ReactionEntry {
    msg_id:   u8[..128] = "",
    emoji:    u8[..64]  = "",
    user_id:  u8[..128] = "",
    nickname: u8[..128] = "",
}

struct OnlineEntry {
    user_id: u8[..128] = "",
    online:  bool      = false,
}

// Only the original owner, target and channel can send a queued item. Bytes and
// thumbnails are held in one in-memory buffer, separate from the attachment viewer.
struct DraftAttachment {
    id:         i64       = 0,
    owner:      u8[..128] = "",
    target:     u8[..128] = "",
    channel:    i32       = 0,
    name:       u8[..128] = "",
    image:      bool      = false,
    start:      i64       = 0,
    size:       i64       = 0,
    thumb_size: i64       = 0,
    sending:    bool      = false,
    failed:     bool      = false,
    client_uid: u8[..128] = "",
    // Only the last item of a submitted batch carries the text snapshot.
    caption:  u8[..4096] = "",
    draft:    u8[..2048] = "",
    reply_id: u8[..128]  = "",
}

struct MentionSeek {
    kind:     i32       = 0,
    read_seq: i64       = 0,
    before:   i64       = -1,
    pages:    i32       = 4,
    tag:      u8[..128] = "",
    deadline: i64       = 0,
}

root struct KChatState {
    mention_seek: MentionSeek = MentionSeek { .. },
    // Session & navigation
    session:          Session                   = Session { .. },
    modified_return:  bool                      = false,
    nav:              i32                       = NAV_CHATS,
    settings_origin:  i32                       = NAV_CHATS,
    settings_page:    i64                       = 0,
    conv_filter:      i32                       = FILTER_ALL,
    requests:         api_client::UserItem[>..] = [],
    edit_note:        bool                      = false,
    contact_note:     u8[..128]                 = "",
    confirm_contact:  u8[..128]                 = "",
    searched_users:   bool                      = false,
    directory_id:     u8[..128]                 = "",
    directory_query:  u8[..128]                 = "",
    contacts_tab:     i32                       = TAB_FRIENDS,
    auth_mode:        i32                       = AUTH_LOGIN,
    modal:            i32                       = MODAL_NONE,
    menu_target:      u8[..128]                 = "",
    menu_channel:     i32                       = 0,
    menu_x:           f32                       = -1,
    menu_y:           f32                       = -1,
    message_menu:     u8[..128]                 = "",
    quick_open:       bool                      = false,
    faces_open:       bool                      = false,
    face_tab:         i32                       = 1,
    face_query:       u8[..128]                 = "",
    react_picker_mid: u8[..128]                 = "",
    recent_faces:     i64[>..]                  = [],
    saved_faces:      i64[>..]                  = [],
    inspector_open:   bool                      = false,


    // Appearance & preferences
    dark:                        bool      = false,
    accent:                      i32       = message::ACCENT_NEUTRAL,
    zh:                          bool      = true,
    lang:                        i32       = message::LANG_ZH,
    rtl_mode:                    i32       = message::RTL_AUTO,
    rtl:                         bool      = false,
    lang_manual:                 bool      = false,
    reduced_motion:              bool      = false,
    show_server_cfg:             bool      = false,
    show_lang_menu:              bool      = false,
    show_password:               bool      = false,
    brand_tab:                   i32       = 0,
    gateway_online:              i32       = 0, // 0=unchecked, 1=online, -1=offline
    health_check_pending:        bool      = false,
    async_net_enabled:           bool      = false,
    auth_start_pending:          bool      = false,
    async_contacts_pending:      bool      = false,
    async_groups_pending:        bool      = false,
    async_blocked_pending:       bool      = false,
    async_sessions_pending:      bool      = false,
    async_settings_pull_pending: bool      = false,
    async_group_sync_target:     u8[..128] = "",
    async_search_kw:             u8[..128] = "",

    // GitHub Releases update state
    update_state:            i32                        = 0,     // UPD_*
    update_progress_pct:     i32                        = 0,     // 0..100 while UPD_DOWNLOADING
    update_downloaded_bytes: i64                        = 0,
    update_total_bytes:      i64                        = 0,
    update_speed_bps:        i64                        = 0,
    update_popover_open:     bool                       = false,
    update_check_pending:    bool                       = false,
    update_apply_pending:    bool                       = false,
    update_restart_pending:  bool                       = false,
    update_banner_dismissed: bool                       = false,
    update_auto_checked:     bool                       = false,
    update_next_auto_ms:     i64                        = 0,
    update_release:          release_info::ReleaseCheck = release_info::ReleaseCheck { .. },
    update_installed_path:   u8[..512]                  = "",
    update_installed_is_app: bool                       = false,
    update_status_msg:       u8[..256]                  = "",

    // Live WS status
    ws_connected:   bool      = false,
    ws_status_text: u8[..128] = "未连接",
    ws_last_error:  u8[..128] = "",
    toast_until:    i64       = 0,
    toast_text:     u8[..256] = "",
    auth_error:     u8[..256] = "",
    server_status:  u8[..128] = "",
    device_form:    bool      = false,
    device_setup:   bool      = false,
    restoring_wallet: bool = false,
    wallet_backup_path: u8[..4096] = "",
    wallet_import_requested: bool = false,
    wallet_import_seq: i64 = 0,
    wallet_notice: u8[..256] = "",
    // Desktop web-wallet compatibility state. Android never reads or launches this URL.
    wallet_launch_pending: bool      = false,
    wallet_connect_url:    u8[..512] = "",
    device_address:        u8[..64]  = "",
    wallet_pending:        bool      = false,
    wallet_app_key:        u8[..128] = "",
    wallet_ws_host:        u8[..256] = "",
    wallet_challenge_id:   u8[..64]  = "",
    wallet_poll_secret:    u8[..64]  = "",
    wallet_next_poll:      i64       = 0,
    qr_login_tab:          bool      = true,
    qr_pending:            bool      = false,
    qr_create_pending:     bool      = false,
    qr_cancel_pending:     bool      = false,
    qr_cancel_ticket:      u8[..64]  = "",
    qr_cancel_secret:      u8[..64]  = "",
    qr_ticket_id:          u8[..64]  = "",
    qr_poll_secret:        u8[..64]  = "",
    qr_expires_ms:         i64       = 0,
    qr_last_poll_ms:       i64       = 0,
    qr_poll_seq:           i64       = 0,
    qr_poll_inflight:      bool      = false,
    qr_ui_state:           u8[..16]  = "",
    qr_verify_code:        u8[..16]  = "",
    qr_server_origin:      u8[..256] = "",
    qr_bound_server:       u8[..256] = "",
    qr_modules:            u8[>..]   = [],
    qr_side:               i64       = 0,
    pending_copy_text:     u8[..512] = "",
    confirm_dissolve:      bool      = false,
    confirm_kick:          u8[..128] = "",
    confirm_owner:         u8[..128] = "",
    editing_group_name:    bool      = false,
    in_group_rename:       u8[..128] = "",
    announce_collapsed:    bool      = false,
    in_friend_greeting:    u8[..128] = "",
    in_feedback:           u8[..256] = "",
    notify_sound:          bool      = true,
    notify_dnd:            bool      = false,
    // 0 = follow the system theme (default), 1 = dark, 2 = light.
    theme_mode:            i32       = settings_sync::DEFAULT_THEME_MODE as! i32,
    font_size_level:       i32       = 1,
    compact_density:       bool      = false,
    sidebar_width:         i32       = 0,
    composer_height:       i32       = 0,
    hover_sidebar_split:   bool      = false,
    hover_composer_split:  bool      = false,
    resizing_sidebar:      bool      = false,
    resizing_composer:     bool      = false,
    notify_preview:        bool      = true,
    notify_dock_badge:     bool      = true,
    notify_mention_only:   bool      = false,
    intro_seen:            bool      = false,
    intro_active:          bool      = false,
    intro_leaving:         bool      = false,
    intro_started_ms:      i64       = 0,
    intro_leave_ms:        i64       = 0,
    intro_now_ms:          i64       = 0,
    notify_sound_name:     u8[..32]  = "Glass",
    device_id:             u8[..64]  = "",
    notify_event_pending:  bool      = false,
    notify_event_bounce:   bool      = false,
    notify_event_force_os: bool      = false,
    sound_preview_pending: bool      = false,
    notify_title:          u8[..128] = "",
    notify_subtitle:       u8[..128] = "",
    notify_body:           u8[..256] = "",
    notify_target:         u8[..128] = "",
    notify_sender_id:      u8[..128] = "",
    notify_sender_name:    u8[..128] = "",
    notify_channel:        i32       = 0,
    notify_banner_until:   i64       = 0,
    ws_rtt_ms:             i32       = 0,
    photo_zoom:            i32       = 100, // 25..400 (%)
    photo_rot:             i32       = 0,   // 0..3 (x90 deg CW)
    photo_pan_x:           f32       = 0.0,
    photo_pan_y:           f32       = 0.0,
    online_sub_dirty:      bool      = false,
    drafts_dirty:          bool      = false,
    outbox_dirty:          bool      = false,
    settings_sync_dirty:   bool      = false,
    settings_request:      settings_sync::Pending = settings_sync::Pending { .. },
    last_sync_ms:          i64       = 0,
    connected_since_ms:    i64       = 0,
    reconnect_attempts:    i32       = 0,
    reconnect_next_ms:     i64       = 0,
    typing_target:         u8[..128] = "",
    typing_channel:        i32       = 0,
    typing_sender:         u8[..128] = "",
    typing_until:          i64       = 0,
    last_typing_sent:      i64       = 0,
    choosing_group_avatar: bool      = false,
    multi_select:          bool      = false,
    merge_forward_mode:    bool      = false,
    editing_group_nick:    bool      = false,
    in_group_nick:         u8[..64]  = "",
    in_member_filter:      u8[..64]  = "",
    in_fav_search:         u8[..64]  = "",
    merged_title:          u8[..128] = "",
    react_detail_mid:      u8[..128] = "",
    react_detail_emoji:    u8[..64]  = "",
    hover_msg_id:          u8[..128] = "",
    unread_divider_seq:    i64       = 0,
    unread_divider_count:  i64       = 0,

    // Auth / form inputs (mirrors editors for headless + native parity)
    dev_mode:       bool      = false,
    in_server:      u8[..256] = DEFAULT_SERVER_URL,
    // Only a restored profile may select a non-default route.
    in_org:         u8[..64]  = DEFAULT_ROUTE,
    route_server:   u8[..512] = "",
    in_account:     u8[..128] = "",
    in_password:    u8[..128] = "",
    in_confirm:     u8[..128] = "",
    mention_start:  i64       = -1,
    mention_cursor: i64       = 0,
    // UTF-8 byte offsets, -1 follows the end of the active draft.
    draft_cursor:    i64        = -1,
    draft_anchor:    i64        = -1,
    in_composer:     u8[..2048] = "",
    preedit:         u8[..256]  = "",
    preedit_start:   i32        = 0,
    preedit_len:     i32        = 0,
    search_target:   u8[..128]  = "",
    search_channel:  i32        = 0,
    search_history:  bool       = false,
    search_reveal:   bool       = false,
    in_search:       u8[..128]  = "",
    in_user_search:  u8[..128]  = "",
    in_group_name:   u8[..128]  = "",
    in_nick:         u8[..128]  = "",
    in_avatar:       u8[..512]  = "",
    in_old_pass:     u8[..128]  = "",
    in_new_pass:     u8[..128]  = "",
    in_announcement: u8[..512]  = "",

    // Field validation messages
    err_server:      u8[..128] = "",
    err_account:     u8[..128] = "",
    err_password:    u8[..128] = "",
    err_confirm:     u8[..128] = "",
    err_modal:       u8[..128] = "",
    err_pass_change: u8[..128] = "",
    err_profile:     u8[..128] = "",

    demo:                   bool           = false,
    drafts:                 Draft[>..]     = [],
    scroll_offsets:         ScrollPos[>..] = [],
    scroll_restore_pending: bool           = false,
    scroll_restore_y:       f32            = 0,
    view_epoch:             i64            = 0,
    confirm_clear:          bool           = false,
    confirm_logout:         bool           = false,
    confirm_exit:           bool           = false,
    exit_for_update:        bool           = false,
    quit_requested:         bool           = false,
    confirm_clear_cache:    bool           = false,
    menu_above:             bool           = false,
    saved_server:           u8[..256]      = "",
    clear_target:           u8[..128]      = "",
    removal:                Removal        = Removal { .. },
    removal_seq:            i64            = 0,
    clear_channel:          i32            = 0,
    history_busy:           bool           = false,
    history_before:         i64            = 0,
    history_watermark:      i64            = 0,

    // Active conversation & message state
    window_focused:  bool      = true,
    reading_older:   bool      = false,
    read_pending:    bool      = false,
    has_active_conv: bool      = false,
    active_target:   u8[..128] = "",
    active_ch_type:  i32       = 1,
    active_title:    u8[..128] = "",

    // Reply / Edit / Forward / TopMsg / ReadDetail
    has_reply:                  bool                         = false,
    reply_msg_id:               u8[..128]                    = "",
    reply_preview:              u8[..256]                    = "",
    pending_edit:               u8[..128]                    = "",
    edit_snapshot:              u8[..2048]                   = "",
    pending_delete:             u8[..128]                    = "",
    has_editing:                bool                         = false,
    editing_msg_id:             u8[..128]                    = "",
    file_entries:               attachments::Entry[>..]      = [],
    file_folder:                u8[>..]                      = [],
    file_page:                  i64                          = 0,
    draft_attachments:          DraftAttachment[>..]         = [],
    draft_attachment_data:      u8[>..]                      = [],
    draft_attachment_seq:       i64                          = 0,
    draft_upload_id:            i64                          = 0,
    draft_upload_seq:           i64                          = 0,
    draft_upload_started:       i64                          = 0,
    draft_publish_uid:          u8[..128]                    = "",
    draft_publish_kind:         u8[..64]                     = "",
    draft_publish_body:         u8[..4096]                   = "",
    attachment_name:            u8[..128]                    = "",
    attachment_mid:             u8[..128]                    = "",
    attachment_cache_mid:       u8[..128]                    = "",
    attachment_cache_bytes:     u8[>..]                      = [],
    attachment_pasted:          bool                         = false,
    attachment_image:           bool                         = false,
    choosing_avatar:            bool                         = false,
    attachment_thumb:           u8[>..]                      = [],
    media_requests:             media_queue::Request[>..]    = [],
    media_only:                 bool                         = false,
    media_bytes:                u8[>..]                      = [],
    attachment_bytes:           u8[>..]                      = [],
    attachment_revision:        i64                          = 0,
    attachment_loading:         bool                         = false,
    attachment_sending:         bool                         = false,
    att_upload_name:            u8[..128]                    = "",
    att_upload_target:          u8[..128]                    = "",
    att_upload_channel:         i32                          = 0,
    att_upload_pct:             i32                          = 0,
    att_upload_sent:            i64                          = 0,
    att_upload_total:           i64                          = 0,
    att_upload_bps:             i64                          = 0,
    async_att_dl_pending:       bool                         = false,
    async_att_dl_mid:           u8[..128]                    = "",
    async_att_dl_size:          i64                          = 0,
    async_att_dl_name:          u8[..128]                    = "",
    async_att_dl_image:         bool                         = false,
    async_att_send_pending:     bool                         = false,
    async_att_portrait_pending: bool                         = false,
    screenshot_hide_window:     bool                         = false,
    screenshot_menu_open:       bool                         = false,
    profile_pop_open:           bool                         = false,
    profile_pop_uid:            u8[..128]                    = "",
    profile_pop_name:           u8[..128]                    = "",
    profile_pop_avatar:         u8[..512]                    = "",
    profile_pop_x:              f32                          = -1.0,
    profile_pop_y:              f32                          = -1.0,
    picker_query:               u8[..128]                    = "",
    picker_cursor:              i64                          = 0,
    picked:                     api_client::StrItem[>..]     = [],
    finding:                    bool                         = false,
    find_query:                 u8[..128]                    = "",
    find_tab:                   i64                          = 0,
    lookup_hits:                ChatMessage[>..]             = [],
    lookup_term:                u8[..128]                    = "",
    lookup_tag:                 u8[..128]                    = "",
    lookup_due:                 i64                          = 0,
    lookup_error:               bool                         = false,
    lookup_dirty:               bool                         = false,
    link_previews:              link_preview::Preview[>..]   = [],
    translations:               translator::Translation[>..] = [],
    zhipu_api_key:              u8[..128]                    = "",
    in_zhipu_key:               u8[..128]                    = "",
    pending_tr_idx:             i64                          = -1,
    // Pre-send composer live translation preview (Ctrl/Cmd+Shift+T)
    draft_tr_open:      bool       = false,
    draft_tr_target:    i32        = translator::TARGET_EN,
    draft_tr_bilingual: bool       = false,
    draft_tr_status:    i32        = translator::STATUS_NONE,
    draft_tr_seq:       i64        = 0,
    draft_tr_due_ms:    i64        = 0,
    draft_tr_pending:   bool       = false,
    draft_tr_source:    u8[..2048] = "",
    draft_tr_text:      u8[..2048] = "",
    draft_tr_err:       u8[..128]  = "",
    // Voice dictation (WeChat + KCode ergonomics)
    voice_backend:           i32                       = voice::ENGINE_AUTO,
    screen_access_requested: bool                      = false,
    voice_phase:             i32                       = voice::PHASE_IDLE,
    voice_serial:            i64                       = 0,
    voice_start_ms:          i64                       = 0,
    voice_finalizing_ms:     i64                       = 0,
    voice_note_quick_send:   bool                      = false,
    voice_hold_mode:         bool                      = false,
    voice_discard:           bool                      = false,
    voice_send_on_done:      bool                      = false,
    voice_levels:            f32[>..]                  = [],
    voice_engine:            i32                       = voice::ENGINE_AUTO,
    voice_device:            u8[..128]                 = "",
    voice_devices:           api_client::StrItem[>..]  = [],
    voice_action_req:        i32                       = 0,
    voice_note_owner:        u8[..128]                 = "",
    voice_target:            u8[..128]                 = "",
    voice_ch_type:           i32                       = 0,
    voice_elapsed_sec:       i32                       = 0,
    voice_auto_translate:    bool                      = false,
    settings_scroll_voice:   bool                      = false,
    search_hits:             ChatMessage[>..]          = [],
    search_serial:           i64                       = 0,
    search_tag:              u8[..128]                 = "",
    search_selected:         u8[..128]                 = "",
    search_before:           i64                       = -1,
    search_due:              i64                       = 0,
    search_error:            bool                      = false,
    context_open:            bool                      = false,
    context_gap:             bool                      = false,
    find_focus:              u8[..128]                 = "",
    find_reveal:             bool                      = false,
    find_reset:              bool                      = false,
    find_offset:             f32                       = 0,
    located:                 u8[..128]                 = "",
    seek_id:                 u8[..128]                 = "",
    seek_pages:              i64                       = 0,
    jump_pending:            bool                      = false,
    return_results:          bool                      = false,
    fwd_id:                  u8[..128]                 = "",
    recipients:              Recipient[>..]            = [],
    fwd_target:              u8[..128]                 = "",
    fwd_channel:             i32                       = 0,
    fwd_preview:             u8[..256]                 = "",
    top_msg_id:              u8[..128]                 = "",
    top_msg_text:            u8[..256]                 = "",
    read_detail_id:          u8[..128]                 = "",
    read_detail_cnt:         i32                       = 0,
    read_detail_mem:         i32                       = 0,
    read_users:              protocol::UserInfoPb[>..] = [],
    unread_users:            protocol::UserInfoPb[>..] = [],

    // Active group info
    group_role:     i32                       = -1,
    group_silent:   bool                      = false,
    confirm_leave:  bool                      = false,
    confirm_admin:  u8[..128]                 = "",
    group_announce: u8[..512]                 = "",
    mentions:       Mention[>..]              = [],
    group_members:  api_client::UserItem[>..] = [],

    // Collections
    conversations:  ConversationItem[>..]         = [],
    messages:       ChatMessage[>..]              = [],
    reactions:      ReactionEntry[>..]            = [],
    friends:        api_client::UserItem[>..]     = [],
    blocked_users:  api_client::UserItem[>..]     = [],
    groups:         api_client::GroupItem[>..]    = [],
    search_results: api_client::UserItem[>..]     = [],
    online_entries: OnlineEntry[>..]              = [],
    favorites:      protocol::FavoriteMsgPb[>..]  = [],
    sessions:       api_client::SessionItem[>..]  = [],
    outbox:         preferences::OutboxEntry[>..] = [],
    typing_entries: TypingEntry[>..]              = [],
    selected_mids:  api_client::StrItem[>..]      = [],
    merged_msgs:    ChatMessage[>..]              = [],
    active_tag:     u8[..64]                      = "",

    // Crypto red packet & transfer state (3-asset minor integer ledger)
    pay_avail:       i64[6]                    = [0, 0, 0, 0, 0, 0],
    pay_locked:      i64[6]                    = [0, 0, 0, 0, 0, 0],
    pay_usd_price_micro: i64[6]                = [1000000, 1000000, 3000000000, 250000, 95000000000, 180000000],
    pay_usd_cents:   i64[6]                    = [0, 0, 0, 0, 0, 0],
    pay_total_usd_cents: i64                   = 0,
    pay_ledger:      PayLedgerItem[>..]        = [],
    pay_asset:       i32                       = 0, // 0:USDT, 1:USDC, 2:ETH, 3:TRX, 4:BTC, 5:SOL
    pay_kind:        i32                       = 1, // 1:lucky, 2:equal (groups)
    pay_amount_in:   u8[..32]                  = "",
    pay_count_in:    u8[..8]                   = "3",
    pay_memo_in:     u8[..128]                 = "",
    pay_pass_in:     u8[..128]                 = "",
    pay_err:         u8[..256]                 = "",
    pay_return_modal: i32                      = 0,
    pay_active_tx:     PayTransferDetail         = PayTransferDetail { .. },
    pay_active_pkt:    PayPacketDetail           = PayPacketDetail { .. },
    pay_active_claims: PayClaimItem[>..]         = [],
    pay_demo_txs:      PayTransferDetail[>..]    = [],
    pay_demo_pkts:     PayPacketDetail[>..]      = [],
    pay_demo_claims:   PayClaimItem[>..]         = [],
    pay_wallet_dirty:  bool                      = false,
    pay_wallet_loading: bool                     = false,
    pay_wallet_spinning: bool                    = false,
    pay_wallet_spin_until_ms: i64                = 0,
    pay_wallet_fetched_ms: i64                   = 0,
    pay_wallet_etag:   u8[..64]                  = "",
    wallet_platform:   u8[..16]                  = "desktop",

    client_seq: i64 = 1,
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

fn history_day(ms: i64) -> i64 {
    return if ms > 0 { (ms / 1000 + 28800) / 86400 } else { -1 };
}

fn history_date(day: i64, now: i64, zh: bool) -> u8[>..] {
    if day < 0 { return str(message::tr(zh, "Unknown date", "日期未知")); }
    let today = history_day(now);
    if day == today { return str(message::tr(zh, "Today", "今天")); }
    if day == today - 1 { return str(message::tr(zh, "Yesterday", "昨天")); }
    let date = time::unix_to_utc(day * 86400);
    if zh { return str(date.year, "年", date.month, "月", date.day, "日"); }
    return str(date.year, "/", date.month, "/", date.day);
}

// Compare calendar days in the same UTC+8 zone as the chat clock.
fn format_chat_time(ms: i64, now: i64, zh: bool, compact: bool, out: u8[>..]&) {
    out.clear();
    if ms <= 0 { return; }
    let local = ms / 1000 + 28800;
    let today = now / 1000 + 28800;
    let age = today / 86400 - local / 86400;
    if age == 0 { format_time_short(ms, out); return; }
    let date = time::unix_to_utc(local);
    if age == 1 {
        out.append(message::tr(zh, "Yesterday", "昨天"));
    } else if age > 1 && age < 7 {
        let names = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"];
        let short = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        if zh { out.append(names[date.weekday]); } else { out.append(short[date.weekday]); }
    } else {
        if date.year != time::unix_to_utc(today).year {
            if compact { format(out, date.year % 100, "/"); } else { format(out, date.year, "/"); }
        }
        format(out, date.month, "/", date.day);
    }
    if !compact || age == 1 {
        var clock: u8[>..] = [];
        format_time_short(ms, clock);
        out.push(' ');
        out.append(clock[..]);
    }
}

fn photo_dimensions(m: ChatMessage&, content: const u8[:]) {
    if m.msg_type[..] != message::MSG_IMG { return; }
    let w = json_codec::body_i64(content, "width", 0);
    let h = json_codec::body_i64(content, "height", 0);
    var ref: u8[>..] = [];
    if w < 1 || h < 1 || w > thumbnail::SIDE || h > thumbnail::SIDE ||
       !json_codec::body_str(content, "thumbnail", ref) || !starts_with(ref[..], "attachment:") { return; }
    m.photo_w = w;
    m.photo_h = h;
}

fn down_msg_to_chat(dm: const protocol::DownMsgPb&, my_uid: const u8[:], out: ChatMessage&, zh: bool = true) {
    out = ChatMessage {
        channel_type: dm.channel_type,
        msg_time:     dm.msg_time,
        msg_seq:      dm.msg_seq,
        is_send:      dm.is_send || (my_uid.len > 0 && dm.sender_id[..] == my_uid),
        is_read:      dm.is_read,
        read_count:   dm.read_count,
        member_count: dm.member_count,
        is_recalled:  dm.msg_type[..] == message::MSG_RECALL || dm.msg_type[..] == message::MSG_RECALL_INFO,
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
    message::parse_message_preview(dm.msg_type[..], dm.msg_content[..], preview, zh);
    let tlen = text_prefix(preview[..], 2048);
    out.text.clear();
    out.text.append(preview[..tlen]);

    var tmp: u8[>..] = [];
    if json_codec::body_str(dm.msg_content[..], "reply_msg_id", tmp) { set128(out.quoted_id, tmp[..]); }
    if json_codec::body_str(dm.msg_content[..], "reply_preview", tmp) && tmp.len > 0 {
        var clean_rp: u8[>..] = [];
        message::single_line_preview(tmp[..], clean_rp, 240);
        set256(out.reply_preview, if clean_rp.len > 0 { clean_rp[..] } else { tmp[..] });
    }
    if dm.msg_type[..] == message::MSG_IMG || dm.msg_type[..] == message::MSG_FILE {
        if json_codec::body_str(dm.msg_content[..], "name", tmp) { set128(out.file_name, tmp[..]); }
        if json_codec::body_str(dm.msg_content[..], "url", tmp) { set512(out.file_url, tmp[..]); }
        photo_dimensions(out, dm.msg_content[..]);
        out.file_size = json_codec::body_i64(dm.msg_content[..], "size", 0);
    }
}

// ---- Validation & helpers ----

fn queue_notification(st: KChatState&, title: const u8[:], subtitle: const u8[:],
                      body:   const u8[:], target: const u8[:], channel: i32,
                      bounce: bool, force_os: bool = false,
                      sender_id: const u8[:] = "", sender_name: const u8[:] = "") {
    set128(st.notify_title, if title.len > 0 { title } else { "KChat" });
    set128(st.notify_subtitle, subtitle);
    set256(st.notify_body, body);
    set128(st.notify_target, target);
    set128(st.notify_sender_id, sender_id);
    set128(st.notify_sender_name, sender_name);
    st.notify_channel = channel;
    st.notify_event_pending = true;
    st.notify_event_bounce = bounce;
    st.notify_event_force_os = force_os;
    st.notify_banner_until = ws_client::now_ms() + 5000;
}

fn dismiss_notification_banner(st: KChatState&) {
    st.notify_banner_until = 0;
}

fn tick_notify_banner(st: KChatState&) -> bool {
    if st.notify_banner_until <= 0 { return false; }
    if ws_client::now_ms() < st.notify_banner_until { return false; }
    st.notify_banner_until = 0;
    return true;
}

fn notify_toast(st: KChatState&, msg: const u8[:]) {
    st.toast_until = ws_client::now_ms() + 3200;
    set256(st.toast_text, msg);
}

fn make_api(st: const KChatState&) -> api_client::ApiClient {
    return api_client::make_client(st.session.server_url[..], st.session.app_key[..], st.session.authorization[..]);
}

fn total_unread(st: const KChatState&) -> i64 {
    var sum: i64 = 0;
    for c in st.conversations {
        if !c.undisturb { sum += if c.unread_tag && c.unread_count == 0 { 1 } else { c.unread_count }; }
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

// Only root URLs were presets. A path or different port is a custom gateway.
fn matches_gateway_root(url: const u8[:], root_url: const u8[:]) -> bool {
    let srv = trim(url);
    if !starts_with(srv, root_url) { return false; }
    for ch in srv[root_url.len..] {
        if ch != '/' { return false; }
    }
    return true;
}

fn is_previous_gateway(url: const u8[:]) -> bool {
    return matches_gateway_root(url, PREVIOUS_SERVER_URL);
}

fn use_saved_route(same_server: bool, size: i64) -> bool
    ensures same_origin: !result || same_server
    ensures fits_record: !result || (size > 0 && size <= 64)
    ensures preserve: !same_server || size <= 0 || size > 64 || result
{
    return same_server && size > 0 && size <= 64;
}

// A server edit must never carry the previous server's private wallet scope.
fn server_route(server: const u8[:], original: const u8[:], alias: const u8[:]) -> const u8[:] {
    let root = trim(original);
    var n = root.len;
    while n > 0 && root[n-1] == '/' { n -= 1; }
    let route = trim(alias);
    if use_saved_route(n > 0 && matches_gateway_root(server,root[..n]),route.len) { return route; }
    return DEFAULT_ROUTE;
}

fn login_route(st: const KChatState&) -> const u8[:] {
    return server_route(st.in_server[..],st.route_server[..],st.in_org[..]);
}

fn remember_route(st: KChatState&, server: const u8[:], alias: const u8[:]) {
    let route = server_route(server,server,alias);
    if server.len > 512 { return; }
    if route == DEFAULT_ROUTE {
        // A newer saved login on this server supersedes an older profile hint.
        if server_route(server,st.route_server[..],st.in_org[..]) != DEFAULT_ROUTE {
            st.route_server.clear();
            set64(st.in_org,DEFAULT_ROUTE);
        }
        return;
    }
    set512(st.route_server,server);
    set64(st.in_org,route);
}

fn is_legacy_http_gateway(url: const u8[:]) -> bool {
    return matches_gateway_root(url, LEGACY_HTTP_SERVER_URL) ||
           matches_gateway_root(url, "http://212.74.39.37:80") ||
           matches_gateway_root(url, "http://212.74.39.37:9000");
}

// A remote gateway may advertise the service's default loopback endpoint.
// On another device that endpoint would lead back to the client itself.
fn use_gateway_for_hint(has_server: bool, local_server: bool, local_hint: bool, port: i32) -> bool
    ensures preserve_local: !local_server || !result
    ensures preserve_custom: (local_hint && port == 9000) || !result
    ensures reachable: result == (has_server && !local_server && local_hint && port == 9000)
{
    return has_server && !local_server && local_hint && port == 9000;
}

fn gateway_hint(server: const u8[:], hint: const u8[:]) -> const u8[:] {
    if hint.len == 0 { return server; }
    var target: u8[>..] = [];
    var port: i32 = 0;
    ws_client::parse_host_port(hint, target, port);
    if target[..] != "127.0.0.1" && target[..] != "localhost" { return hint; }
    var origin: u8[>..] = [];
    var api_port: i32 = 0;
    ws_client::parse_host_port(server, origin, api_port);
    let local = origin[..] == "127.0.0.1" || origin[..] == "localhost" || origin[..] == "[::1]";
    if use_gateway_for_hint(server.len > 0, local, true, port) { return server; }
    return hint;
}

// Upgrade plain WS hints from an HTTPS gateway to wss:// on desktop/CLI where native TLS is available.
// On mobile hosts without libssl dlopen, keep plain ws:// so WebSocket never breaks while HTTPS API uses host TLS.
fn resolve_ws_target(server_url: const u8[:], raw_ws: const u8[:], allow_tls: bool, out: u8[>..]&) {
    out.clear();
    let srv = trim(server_url);
    let cand = gateway_hint(srv, trim(raw_ws));
    if cand.len == 0 { return; }
    var ws_host: u8[>..] = [];
    var ws_port: i32     = 0;
    var ws_tls = false;
    ws_client::parse_endpoint(cand, ws_host, ws_port, ws_tls);
    if allow_tls && starts_with(srv, "https://") {
        var srv_host: u8[>..] = [];
        var srv_port: i32     = 0;
        var srv_tls = false;
        ws_client::parse_endpoint(srv, srv_host, srv_port, srv_tls);
        if !ws_tls && ws_host[..] == srv_host[..] && (ws_port == 80 || ws_port == 9000 || ws_port == srv_port) {
            out.append("wss://");
            out.append(srv_host[..]);
            if srv_port != 443 {
                out.push(':');
                format(out, srv_port);
            }
            return;
        }
    } else if !allow_tls && ws_tls {
        out.append("ws://");
        out.append(ws_host[..]);
        out.append(if ws_port == 443 { ":80" } else { ":" });
        if ws_port != 443 { format(out, ws_port); }
        return;
    }
    out.append(cand);
}

// Preferences used to persist the factory preset even when the user never edited it.
fn apply_saved_gateway(st: KChatState&, saved: const u8[:]) {
    let url = trim(saved);
    if url.len == 0 || is_previous_gateway(url) || is_legacy_http_gateway(url) ||
       matches_gateway_root(url, DEV_SERVER_URL) || matches_gateway_root(url, "http://localhost:9000") {
        set256(st.in_server, DEFAULT_SERVER_URL);
    } else {
        set256(st.in_server, url);
    }
}

fn should_archive_gateway_outbox(retired_session: bool, retired_preference: bool, has_session: bool) -> bool
    ensures isolate_retired: !retired_session || result
    ensures isolate_orphan: !retired_preference || has_session || result
    ensures preserve_other_session: retired_session || !has_session || !result
    ensures preserve_unrelated: retired_session || retired_preference || !result
{
    return retired_session || (retired_preference && !has_session);
}

// Run before loading the outbox or doing any network I/O. Archive first so a failed
// migration can be retried on startup without attaching old messages to a new login.
fn migrate_gateway(dir: const u8[:], prefs: preferences::Desktop&, saved: preferences::SavedSession&, has_session: bool) -> bool {
    let retired_session = is_previous_gateway(saved.server_url[..]);
    let retired_preference = is_previous_gateway(prefs.server_url[..]);
    let upgrade_session = has_session && !retired_session && is_legacy_http_gateway(saved.server_url[..]);
    let upgrade_preference = !retired_preference && is_legacy_http_gateway(prefs.server_url[..]);
    if retired_session { saved = preferences::SavedSession { .. }; }
    if should_archive_gateway_outbox(retired_session, retired_preference, has_session) {
        if !preferences::archive_previous_outbox(dir, ws_client::now_ms()) { return false; }
    }
    if retired_preference || upgrade_preference || (retired_session && trim(prefs.server_url[..]).len == 0) {
        set256(prefs.server_url, DEFAULT_SERVER_URL);
        if !preferences::save(dir, prefs) { return false; }
    }
    if upgrade_session {
        preferences::cpy512(saved.server_url, DEFAULT_SERVER_URL);
        // A saved ws_host that is merely the legacy HTTP gateway or its :9000 API port
        // is not a real WS endpoint. Recompute the canonical WS target for DEFAULT_SERVER_URL.
        var ws_seed: u8[>..] = [];
        ws_seed.append(saved.ws_host[..]);
        var seed_host: u8[>..] = [];
        var seed_port: i32 = 0;
        var seed_tls = false;
        ws_client::parse_endpoint(ws_seed[..], seed_host, seed_port, seed_tls);
        if ws_seed.len == 0 || is_legacy_http_gateway(ws_seed[..]) ||
           (seed_host[..] == "212.74.39.37" && !seed_tls && seed_port == 9000) {
            ws_seed.clear();
            ws_seed.append("ws://");
            var def_host: u8[>..] = [];
            var def_port: i32 = 0;
            var def_tls = false;
            ws_client::parse_endpoint(DEFAULT_SERVER_URL, def_host, def_port, def_tls);
            ws_seed.append(def_host[..]);
        }
        var upgraded_ws: u8[>..] = [];
        resolve_ws_target(DEFAULT_SERVER_URL, ws_seed[..], !http_bridge::has_mobile_http(), upgraded_ws);
        if upgraded_ws.len > 0 { preferences::cpy256(saved.ws_host, upgraded_ws[..]); }
        if !preferences::save_session(dir, saved) { return false; }
    }
    return !retired_session || preferences::clear_session(dir);
}

fn gateway_health_url(st: const KChatState&) -> const u8[:] {
    if st.session.active { return st.session.server_url[..]; }
    return trim(st.in_server[..]);
}

fn validate_server_field(st: KChatState&) -> bool {
    st.err_server.clear();
    let srv = trim(st.in_server[..]);
    if srv.len == 0 {
        set128(st.err_server, message::tr(st.zh, "Enter a server address", "请输入服务器地址"));
        return false;
    }
    if !starts_with(srv, "http://") && !starts_with(srv, "https://") {
        set128(st.err_server, message::tr(st.zh, "Must start with http:// or https://", "需以 http:// 或 https:// 开头"));
        return false;
    }
    return true;
}

fn validate_auth_form(st: KChatState&) -> bool {
    st.auth_error.clear();
    return validate_server_field(st);
}

fn apply_health_result(st: KChatState&, ok: bool) {
    st.health_check_pending = false;
    if ok {
        st.gateway_online = 1;
        set128(st.server_status, message::tr(st.zh, "Server connected", "服务器已连通"));
    } else {
        st.gateway_online = -1;
        set128(st.server_status, message::tr(st.zh, "Server unreachable. Check the address.", "服务器未响应，请检查地址"));
    }
}

fn check_server_health(st: KChatState&) -> bool {
    var err: u8[>..] = [];
    let ok = api_client::health_check(gateway_health_url(st), err);
    apply_health_result(st, ok);
    return ok;
}

// ---- Auth & Bootstrap ----

fn friend_index(st: const KChatState&, uid: const u8[:]) -> i64 {
    for i in st.friends.len { if st.friends[i].user_id[..] == uid { return i; } }
    return -1;
}

fn request_index(st: const KChatState&, uid: const u8[:]) -> i64 {
    for i in st.requests.len { if st.requests[i].user_id[..] == uid { return i; } }
    return -1;
}

fn incoming_count(st: const KChatState&) -> i64 {
    var count: i64 = 0;
    for item in st.requests { if !item.outgoing { count += 1; } }
    return count;
}

// Pending friend requests belong on the Dock, separate from the chat count.
fn status_unread(st: const KChatState&) -> i64 {
    return unread::visible_count(st.session.active, st.notify_dock_badge, total_unread(st));
}

fn friend_remark(st: const KChatState&, uid: const u8[:]) -> const u8[:] {
    let i = friend_index(st, uid);
    if i >= 0 && st.friends[i].display_name.len > 0 { return st.friends[i].display_name[..]; }
    return "";
}

fn friend_nickname(st: const KChatState&, uid: const u8[:]) -> const u8[:] {
    let i = friend_index(st, uid);
    if i >= 0 && st.friends[i].nickname.len > 0 { return st.friends[i].nickname[..]; }
    return "";
}

fn group_member_alias(st: const KChatState&, uid: const u8[:]) -> const u8[:] {
    if uid.len == 0 { return ""; }
    for i in st.group_members.len {
        if st.group_members[i].user_id[..] == uid && st.group_members[i].display_name.len > 0 {
            return st.group_members[i].display_name[..];
        }
    }
    return "";
}

fn group_member_nickname(st: const KChatState&, uid: const u8[:]) -> const u8[:] {
    if uid.len == 0 { return ""; }
    for i in st.group_members.len {
        if st.group_members[i].user_id[..] == uid && st.group_members[i].nickname.len > 0 {
            return st.group_members[i].nickname[..];
        }
    }
    return "";
}

// Single source of truth for displaying any user's name across Desktop & Mobile.
// Follows WeChat precedence: Remark > Group Alias (in group) > Nickname > Fallback > ID.
fn resolve_user_name(st: const KChatState&, uid: const u8[:], fallback: const u8[:], in_group: bool = false) -> const u8[:] {
    let is_self = uid.len > 0 && uid == st.session.user_id[..];
    let remark = if !is_self { friend_remark(st, uid) } else { "" };
    let gnick = if in_group { group_member_alias(st, uid) } else { "" };
    let nick = if is_self {
        st.session.nickname[..]
    } else {
        let fnk = friend_nickname(st, uid);
        if fnk.len > 0 { fnk } else if in_group { group_member_nickname(st, uid) } else { "" }
    };
    let src = message::pick_contact_name_source(is_self, in_group, remark.len > 0, gnick.len > 0, nick.len > 0, fallback.len > 0, uid.len > 0);
    if src == message::NAME_SRC_REMARK { return remark; }
    if src == message::NAME_SRC_GROUP_NICK { return gnick; }
    if src == message::NAME_SRC_NICKNAME { return nick; }
    if src == message::NAME_SRC_FALLBACK { return fallback; }
    if src == message::NAME_SRC_UID { return uid; }
    return "";
}

fn resolve_conv_title(st: const KChatState&, target_id: const u8[:], ch_type: i32, fallback: const u8[:]) -> const u8[:] {
    if ch_type == 1 { return resolve_user_name(st, target_id, fallback, false); }
    if fallback.len > 0 { return fallback; }
    let gi = group_index(st, target_id);
    if gi >= 0 && st.groups[gi].group_name.len > 0 { return st.groups[gi].group_name[..]; }
    return target_id;
}

// K's to_lower folds ASCII only. Keep all other bytes identical, including
// UTF-8 continuation bytes, and compare only candidate starts without copies.
fn folded_byte(c: u8) -> u8
    ensures upper: c < 'A' || c > 'Z' || result == c + 32
    ensures unchanged: (c >= 'A' && c <= 'Z') || result == c
{
    if c >= 'A' && c <= 'Z' { return c + 32; }
    return c;
}

fn matches_ci(value: const u8[:], query: const u8[:]) -> bool {
    if query.len == 0 { return true; }
    if query.len > value.len { return false; }
    var mixed = false;
    for c in query {
        if (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') { mixed = true; break; }
    }
    if !mixed { return find(value,query) >= 0; }
    let lower = folded_byte(query[0]);
    let upper = if lower >= 'a' && lower <= 'z' { lower - 32 } else { lower };
    for i in (value.len - query.len + 1) {
        if value[i] != lower && value[i] != upper { continue; }
        var matched = true;
        for j in 1..query.len {
            if folded_byte(value[i+j]) != folded_byte(query[j]) { matched = false; break; }
        }
        if matched { return true; }
    }
    return false;
}

fn sync_contact_title(st: KChatState&, uid: const u8[:], name: const u8[:]) {
    if uid.len == 0 { return; }
    let label = if name.len > 0 { name } else { uid };
    if st.active_ch_type == 1 && st.active_target[..] == uid { set128(st.active_title, label); }
    for i in st.conversations.len {
        if st.conversations[i].channel_type == 1 && st.conversations[i].target_id[..] == uid {
            set128(st.conversations[i].title, label);
        }
    }
    for i in st.messages.len {
        if !st.messages[i].is_send && st.messages[i].sender_id[..] == uid {
            set128(st.messages[i].sender_name, label);
        }
    }
    for i in st.merged_msgs.len {
        if st.merged_msgs[i].sender_id[..] == uid {
            set128(st.merged_msgs[i].sender_name, label);
        }
    }
    for i in st.typing_entries.len {
        if st.typing_entries[i].sender_id[..] == uid {
            set128(st.typing_entries[i].sender_name, label);
        }
    }
    for i in st.favorites.len {
        if st.favorites[i].msg.sender_id[..] == uid {
            set128(st.favorites[i].msg.sender_name, label);
        }
        if st.favorites[i].msg.channel_type == 1 && st.favorites[i].msg.target_id[..] == uid {
            set128(st.favorites[i].msg.target_name, label);
        }
    }
}

fn clear_group_member_old_remark(st: KChatState&, uid: const u8[:], old_remark: const u8[:]) {
    if uid.len == 0 || old_remark.len == 0 { return; }
    for i in st.group_members.len {
        if st.group_members[i].user_id[..] == uid && st.group_members[i].display_name[..] == old_remark {
            st.group_members[i].display_name.clear();
        }
    }
}

fn save_friend_remark(st: KChatState&, uid: const u8[:], raw_remark: const u8[:]) -> bool {
    let i = friend_index(st, uid);
    if i < 0 { return false; }
    let clean = trim(raw_remark);
    if !st.demo {
        let c = make_api(st);
        var err: u8[>..] = [];
        if !api_client::set_friend_display_name(c, uid, clean, err) {
            notify_toast(st, if err.len > 0 { err[..] } else { message::tr(st.zh, "Failed to save remark", "备注保存失败") });
            return false;
        }
    }
    let old_remark = st.friends[i].display_name;
    set128(st.friends[i].display_name, clean);
    if old_remark.len > 0 { clear_group_member_old_remark(st, uid, old_remark[..]); }
    let effective = if clean.len > 0 { clean }
        else if st.friends[i].nickname.len > 0 { st.friends[i].nickname[..] }
        else { uid };
    sync_contact_title(st, uid, effective);
    apply_friend_remarks_to_group(st);
    for si in st.search_results.len {
        if st.search_results[si].user_id[..] == uid { set128(st.search_results[si].display_name, clean); }
    }
    for bi in st.blocked_users.len {
        if st.blocked_users[bi].user_id[..] == uid { set128(st.blocked_users[bi].display_name, clean); }
    }
    notify_toast(st, if clean.len > 0 { message::tr(st.zh, "Remark saved", "备注已保存") } else { message::tr(st.zh, "Remark cleared", "已清除备注") });
    return true;
}

fn apply_contacts_lists(st: KChatState&, items: const api_client::UserItem[:], pending: const api_client::UserItem[:]) {
    // Metadata and pending-request changes don't require new presence subscriptions.
    var changed_ids = st.friends.len != items.len;
    if !changed_ids {
        for i in items.len {
            if st.friends[i].user_id[..] != items[i].user_id[..] { changed_ids = true; break; }
        }
    }
    for old in st.friends {
        if old.display_name.len > 0 {
            clear_group_member_old_remark(st, old.user_id[..], old.display_name[..]);
            sync_contact_title(st, old.user_id[..], old.nickname[..]);
        }
    }
    st.friends.clear();
    st.friends.append(items);
    st.requests.clear();
    st.requests.append(pending);
    for u in st.friends {
        sync_contact_title(st, u.user_id[..], if u.display_name.len > 0 { u.display_name[..] } else { u.nickname[..] });
    }
    apply_friend_remarks_to_group(st);
    if st.contacts_tab == TAB_FRIENDS && st.directory_id.len > 0 && friend_index(st, st.directory_id[..]) < 0 {
        st.directory_id.clear();
        st.edit_note = false;
        st.contact_note.clear();
    }
    if changed_ids && st.friends.len > 0 {
        st.online_sub_dirty = true;
    }
}

fn refresh_contacts(st: KChatState&) -> bool {
    if !st.session.active || st.demo { return false; }
    if st.async_net_enabled {
        st.async_contacts_pending = true;
        return true;
    }
    let c = make_api(st);
    var err:     u8[>..]                   = [];
    var items:   api_client::UserItem[>..] = [];
    var pending: api_client::UserItem[>..] = [];
    if !api_client::list_friends(c, items, err) || !api_client::list_requests(c, pending, err) {
        notify_toast(st, message::tr(st.zh, "Could not refresh contacts", "通讯录同步失败，请刷新"));
        return false;
    }
    apply_contacts_lists(st, items[..], pending[..]);
    if st.friends.len > 0 {
        var uids: api_client::StrItem[>..] = [];
        for f in st.friends { uids.push(api_client::make_str_item(f.user_id[..])); }
        var onl: api_client::OnlineItem[>..] = [];
        if api_client::query_online_status(c, uids[..], onl, err) {
            for o in onl { set_user_online(st, o.user_id[..], o.is_online); }
        }
    }
    return true;
}

fn refresh_blocked_users(st: KChatState&) {
    if !st.session.active || st.demo { return; }
    if st.async_net_enabled {
        st.async_blocked_pending = true;
        return;
    }
    let c = make_api(st);
    var err: u8[>..] = [];
    let _ = api_client::list_blocked_users(c, st.blocked_users, err);
}

fn is_blocked_user(st: const KChatState&, uid: const u8[:]) -> bool {
    for u in st.blocked_users { if u.user_id[..] == uid { return true; } }
    return false;
}

fn try_apply_settings_pull(st: KChatState&, raw: const u8[:]) -> bool {
    if raw.len == 0 { return false; }
    var nodes: json::Node[>..] = [];
    var dec:   u8[>..]         = [];
    let root, perr = json::parse(raw, nodes, dec);
    if perr.len > 0 || !root { return false; }
    let data = json::member(root, "data");
    if !data { return false; }
    let s = json::member(data, "settings");
    if !s { return false; }
    match s.val { Obj => {}, _ => { return false; }, }
    let ns = json::member(s, "notify_sound");
    if ns { let v, ok = json::as_bool(ns); if ok { st.notify_sound = v; } }
    let nd = json::member(s, "notify_dnd");
    if nd { let v, ok = json::as_bool(nd); if ok { st.notify_dnd = v; } }
    let np = json::member(s, "notify_preview");
    if np { let v, ok = json::as_bool(np); if ok { st.notify_preview = v; } }
    let nb = json::member(s, "notify_dock_badge");
    if nb { let v, ok = json::as_bool(nb); if ok { st.notify_dock_badge = v; } }
    let nm = json::member(s, "notify_mention_only");
    if nm { let v, ok = json::as_bool(nm); if ok { st.notify_mention_only = v; } }
    let mr = json::member(s, "modified_return");
    if mr { let v, ok = json::as_bool(mr); if ok { st.modified_return = v; } }
    let cd = json::member(s, "compact_density");
    if cd { let v, ok = json::as_bool(cd); if ok { st.compact_density = v; } }
    let dk = json::member(s, "dark");
    if dk { let v, ok = json::as_bool(dk); if ok { st.dark = v; } }
    let ac = json::member(s, "accent");
    if ac { let v, ok = json::as_i64(ac); if ok && v >= 0 && v <= message::ACCENT_AMBER { st.accent = v as! i32; } }
    let tm = json::member(s, "theme_mode");
    if tm { let v, ok = json::as_i64(tm); if ok && settings_sync::valid_theme_mode(v) { st.theme_mode = v as! i32; } }
    let fs = json::member(s, "font_size_level");
    if fs { let v, ok = json::as_i64(fs); if ok && v >= 0 && v <= 2 { st.font_size_level = v as! i32; } }
    let sn = json::member(s, "notify_sound_name");
    if sn {
        let sv, ok = json::as_string(sn);
        if ok && (sv == "Glass" || sv == "Pop" || sv == "Tink" || sv == "Ping") {
            st.notify_sound_name.clear();
            st.notify_sound_name.append(sv);
        }
    }
    return true;
}

fn apply_settings_pull_raw(st: KChatState&, raw: const u8[:]) {
    let _ = try_apply_settings_pull(st, raw);
}

fn sync_user_settings_pull(st: KChatState&) {
    if !st.session.active || st.demo { return; }
    if st.async_net_enabled {
        st.async_settings_pull_pending = true;
        return;
    }
    let c = make_api(st);
    var raw: u8[>..] = [];
    var err: u8[>..] = [];
    if !api_client::get_user_settings(c, raw, err) { return; }
    apply_settings_pull_raw(st, raw[..]);
}

fn build_settings_payload(st: const KChatState&, out: u8[>..]&) {
    out.clear();
    let sname = if st.notify_sound_name.len > 0 { st.notify_sound_name[..] } else { "Glass" };
    format(out, "{\"notify_sound\":", st.notify_sound,
           ",\"notify_dnd\":", st.notify_dnd,
           ",\"notify_preview\":", st.notify_preview,
           ",\"notify_dock_badge\":", st.notify_dock_badge,
           ",\"notify_mention_only\":", st.notify_mention_only,
           ",\"notify_sound_name\":\"", sname, "\"",
           ",\"modified_return\":", st.modified_return,
           ",\"dark\":", st.dark,
           ",\"accent\":", st.accent,
           ",\"theme_mode\":", st.theme_mode,
           ",\"font_size_level\":", st.font_size_level,
           ",\"compact_density\":", st.compact_density, "}");
}

fn sync_user_settings_push(st: KChatState&) {
    if !st.session.active || st.demo { return; }
    let c = make_api(st);
    var err:     u8[>..] = [];
    var payload: u8[>..] = [];
    build_settings_payload(st, payload);
    let _ = api_client::set_user_settings(c, payload[..], err);
}

fn mention_bounds(start: i64, end: i64, size: i64) -> bool
    ensures exact: result == (start >= 0 && start < end && end <= size && size <= 2048 && end - start >= 2 && end - start <= 129)
{
    if start < 0 || start >= end || end > size || size > 2048 { return false; }
    return end - start >= 2 && end - start <= 129;
}

fn valid_mention_span(text: const u8[:], start: i64, end: i64) -> bool {
    if !mention_bounds(start, end, text.len) || text[start] != '@' { return false; }
    return end == text.len || text[end] == ' ' || text[end] == '\n' || text[end] == '\t';
}

fn export_drafts(st: const KChatState&, out: preferences::SavedDrafts&) {
    out.mentions.clear();
    out.drafts.clear();
    out.queued.clear();
    out.recent_faces.clear();
    out.saved_faces.clear();
    if st.has_active_conv && st.in_composer.len > 0 {
        out.drafts.push(preferences::DraftEntry {
            target:  st.active_target, channel: st.active_ch_type, text: st.in_composer,
            edit_id: st.editing_msg_id, reply_id: st.reply_msg_id, preview: st.reply_preview, ..
        });
    }
    for d in st.drafts {
        if d.target.len == 0 || d.text.len == 0 { continue; }
        if st.has_active_conv && d.channel == st.active_ch_type && d.target[..] == st.active_target[..] { continue; }
        var e = preferences::DraftEntry { channel: d.channel, edit_id: d.edit_id, reply_id: d.reply_id, preview: d.preview, .. };
        preferences::cpy128(e.target, d.target[..]);
        let n = if d.text.len > 2048 { 2048 } else { d.text.len };
        e.text.append(d.text[..n]);
        out.drafts.push(e);
    }
    for m in st.mentions {
        for d in out.drafts {
            if d.channel != 2 || d.edit_id.len != 0 || d.target[..] != m.group_id[..] { continue; }
            if valid_mention_span(d.text[..], m.start, m.end) {
                out.mentions.push(preferences::SavedMention { group_id: m.group_id, user_id: m.user_id, start: m.start, end: m.end });
            }
            break;
        }
    }
    for f in st.recent_faces { out.recent_faces.push(f); }
    for f in st.saved_faces { out.saved_faces.push(f); }
}

fn import_drafts(st: KChatState&, src: const preferences::SavedDrafts&) {
    st.drafts.clear();
    for d in src.drafts {
        var item = Draft { channel: d.channel, reply_id: d.reply_id, preview: d.preview,
                           replying: d.reply_id.len > 0, edit_id: d.edit_id, .. };
        set128(item.target, d.target[..]);
        item.text.append(d.text[..]);
        st.drafts.push(item);
    }
    st.mentions.clear();
    for m in src.mentions {
        if m.user_id.len == 0 || m.user_id[..] == st.session.user_id[..] { continue; }
        for d in st.drafts {
            if d.channel != 2 || d.target[..] != m.group_id[..] || d.edit_id.len != 0 { continue; }
            if valid_mention_span(d.text[..], m.start, m.end) {
                var overlaps = false;
                for prior in st.mentions {
                    if prior.group_id[..] == m.group_id[..] && prior.start < m.end && m.start < prior.end { overlaps = true; break; }
                }
                if !overlaps { st.mentions.push(Mention { start: m.start, group_id: m.group_id, user_id: m.user_id, end: m.end }); }
            }
            break;
        }
    }
    st.recent_faces.clear();
    for f in src.recent_faces { st.recent_faces.push(f); }
    st.saved_faces.clear();
    for f in src.saved_faces { st.saved_faces.push(f); }
}

fn decide_request(st: KChatState&, index: i64, accept: bool) -> bool {
    if index < 0 || index >= st.requests.len || st.requests[index].outgoing { return false; }
    let u = st.requests[index];
    if st.demo {
        if accept && friend_index(st, u.user_id[..]) < 0 {
            var nf = u;
            nf.outgoing = false;
            st.friends.push(nf);
        }
        for i in index + 1..st.requests.len { st.requests[i - 1] = st.requests[i]; }
        st.requests.resize(st.requests.len - 1, api_client::UserItem { .. });
    } else {
        let c = make_api(st);
        var err: u8[>..] = [];
        let ok = api_client::confirm_friend(c, u.user_id[..], accept, err);
        // Remove the decided request immediately so rail/inbox/dock badges clear without waiting on async refresh.
        if ok || find(err[..], "unavailable") >= 0 || find(err[..], "14002") >= 0 {
            for i in index + 1..st.requests.len { st.requests[i - 1] = st.requests[i]; }
            st.requests.resize(st.requests.len - 1, api_client::UserItem { .. });
            if ok && accept && friend_index(st, u.user_id[..]) < 0 {
                var nf = u;
                nf.outgoing = false;
                st.friends.push(nf);
            }
        }
        if st.notify_channel == 3 { dismiss_notification_banner(st); }
        if !refresh_contacts(st) { return true; }
        if !ok {
            notify_toast(st, message::tr(st.zh, "Request no longer available", "申请已失效，列表已更新"));
            return true;
        }
    }
    if st.notify_channel == 3 { dismiss_notification_banner(st); }
    if accept {
        st.contacts_tab = TAB_FRIENDS;
        st.directory_query.clear();
        st.directory_id = u.user_id;
        st.edit_note = false;
    }
    notify_toast(st, if accept { message::tr(st.zh, "Contact added", "已添加好友") } else { message::tr(st.zh, "Request declined", "已拒绝申请") });
    return true;
}

fn refresh_http_data(st: KChatState&) {
    if !st.session.active || st.demo { return; }
    if st.async_net_enabled {
        st.async_contacts_pending = true;
        st.async_groups_pending = true;
        st.async_blocked_pending = true;
        st.async_settings_pull_pending = true;
        return;
    }
    let c = make_api(st);
    var err: u8[>..] = [];
    let _ = refresh_contacts(st);
    let _ = api_client::list_my_groups(c, st.groups, err);
    refresh_blocked_users(st);
    sync_user_settings_pull(st);
}

// The hub accepts repeated field 1. At most 32 IDs (each <=128 bytes)
// per request bounds frame size and server work for long contact lists.
fn presence_batch_count(remaining: i64) -> i64
    ensures idle: remaining > 0 || result == 0
    ensures bounded: result >= 0 && result <= 32
    ensures progress: remaining <= 0 || (result > 0 && result <= remaining)
    ensures complete: remaining < 0 || remaining > 32 || result == remaining
{
    if remaining <= 0 { return 0; }
    return if remaining > 32 { 32 } else { remaining };
}

fn presence_batch(items: const api_client::UserItem[:], start: i64, q: u8[>..]&) -> i64 {
    q.clear();
    if start < 0 || start >= items.len { return 0; }
    let count = presence_batch_count(items.len - start);
    for i in count { protocol::put_bytes(q, 1, items[start + i].user_id[..]); }
    return count;
}

fn subscribe_presence(st: KChatState&, wsc: ws_client::WsClient&) {
    var q:     u8[>..] = [];
    var start: i64     = 0;
    while start < st.friends.len {
        let count = presence_batch(st.friends[..], start, q);
        if count == 0 || !ws_client::query(wsc, "sub_st", "sub_user_status", "", q[..]) {
            st.online_sub_dirty = true;
            return;
        }
        start += count;
    }
    st.online_sub_dirty = false;
}

fn refresh_ws_bootstrap(st: KChatState&, wsc: ws_client::WsClient&) {
    var q: u8[>..] = [];
    protocol::enc_qry_convers(100, q);
    let _ = ws_client::query(wsc, "qry_convers", "qry_convers", "", q[..]);
    protocol::enc_qry_favorites(50, q);
    let _ = ws_client::query(wsc, "qry_favs", "qry_favorite_msgs", "", q[..]);
    subscribe_presence(st, wsc);
}

fn clear_wallet_input(st: KChatState&) {
    secure_zero(st.in_password[..]);
    secure_zero(st.in_confirm[..]);
    st.in_password.clear();
    st.in_confirm.clear();
}

fn has_device_key(st: const KChatState&, platform: const u8[:]) -> bool {
    let dir = preferences::directory();
    return device_vault::exists(dir[..], trim(st.in_server[..]), login_route(st), platform);
}

fn submit_device(st: KChatState&, platform: const u8[:]) -> bool {
    if st.session.active { return false; }
    if st.wallet_pending {
        if st.wallet_connect_url.len > 0 { st.wallet_launch_pending = true; }
        return false;
    }
    if !validate_server_field(st) { return false; }
    let url = trim(st.in_server[..]);
    if !starts_with(url, "https://") && !starts_with(url, "http://127.0.0.1:") && !starts_with(url, "http://localhost:") {
        set256(st.auth_error, message::tr(st.zh, "Wallet sign-in requires HTTPS.", "本机钱包登录需要 HTTPS。")); return false;
    }
    st.auth_error.clear();
    let exists = has_device_key(st, platform);
    if !st.device_form || exists == st.device_setup {
        clear_wallet_input(st);
        st.device_form = true;
        st.device_setup = !exists;
        return false;
    }
    var characters: i64 = 0;
    let password = trim(st.in_password[..]);
    for i in password.len {
        if (password[i] & 192) != 128 { characters += 1; }
    }
    if !device_wallet::accept_password(st.device_setup, exists, characters, st.in_password[..] == st.in_confirm[..]) {
        set256(st.auth_error, if exists { message::tr(st.zh, "Enter your wallet password.", "请输入本机钱包密码。") }
            else { message::tr(st.zh, "Use 8+ characters and match both passwords.", "请设置至少 8 位密码，并确认两次输入一致。") });
        return false;
    }
    return start_wallet_login(st);
}

fn cancel_wallet_login(st: KChatState&) {
    clear_wallet_input(st);
    st.restoring_wallet = false;
    st.wallet_import_requested = false;
    st.wallet_import_seq = 0;
    st.wallet_backup_path.clear();
    st.wallet_notice.clear();
    st.auth_start_pending = false;
    st.device_form = false;
    st.device_setup = false;
    st.device_address.clear();
    st.wallet_pending = false;
    st.wallet_launch_pending = false;
    st.wallet_connect_url.clear();
    st.wallet_challenge_id.clear();
    st.wallet_poll_secret.clear();
    st.wallet_app_key.clear();
    st.wallet_ws_host.clear();
    st.wallet_next_poll = 0;
}

fn activate_wallet_session(st: KChatState&, wsc: ws_client::WsClient&, srv: const u8[:], org: const u8[:],
                           app_key: const u8[:], fallback_ws: const u8[:], auth: const api_client::AuthResult&,
                           resolved_ws: const u8[:] = "") {
    var ws_host: u8[>..] = [];
    if resolved_ws.len > 0 {
        ws_host.append(resolved_ws);
    } else if !st.async_net_enabled {
        var nav_servers: api_client::StrItem[>..] = [];
        var err:         u8[>..]                  = [];
        let authed_api = api_client::make_client(srv, app_key, auth.authorization[..]);
        if api_client::navigator_servers(authed_api, auth.kchat_token[..], nav_servers, err) && nav_servers.len > 0 {
            ws_host.append(nav_servers[0].val[..]);
        } else if fallback_ws.len > 0 {
            ws_host.append(fallback_ws);
        } else {
            ws_host.append(srv);
        }
    } else if fallback_ws.len > 0 {
        ws_host.append(fallback_ws);
    } else {
        ws_host.append(srv);
    }

    var final_ws: u8[>..] = [];
    resolve_ws_target(srv, ws_host[..], !http_bridge::has_mobile_http(), final_ws);

    st.session = Session { active: true, .. };
    set512(st.session.server_url, srv);
    set64(st.session.org_id, if trim(org).len > 0 { trim(org) } else { DEFAULT_ROUTE });
    remember_route(st,st.session.server_url[..],st.session.org_id[..]);
    set128(st.session.app_key, app_key);
    set256(st.session.ws_host, final_ws[..]);
    set128(st.session.user_id, auth.user_id[..]);
    set128(st.session.nickname, if auth.nickname.len > 0 { auth.nickname[..] } else { auth.user_id[..] });
    set64(st.session.wallet_address, auth.address[..]);
    set512(st.session.avatar, auth.avatar[..]);
    set512(st.session.authorization, auth.authorization[..]);
    set512(st.session.kchat_token, auth.kchat_token[..]);

    set128(st.in_nick, st.session.nickname[..]);
    set512(st.in_avatar, st.session.avatar[..]);
    cancel_wallet_login(st);
    st.nav = NAV_CHATS;
    st.auth_error.clear();

    refresh_http_data(st);
    let _ = reconnect(st, wsc);
}

fn export_session(st: const KChatState&, out: preferences::SavedSession&) {
    out = preferences::SavedSession { .. };
    if !st.session.active || st.demo { return; }
    preferences::cpy512(out.server_url, st.session.server_url[..]);
    preferences::cpy64(out.org_id, st.session.org_id[..]);
    preferences::cpy128(out.app_key, st.session.app_key[..]);
    preferences::cpy256(out.ws_host, st.session.ws_host[..]);
    preferences::cpy128(out.user_id, st.session.user_id[..]);
    preferences::cpy128(out.nickname, st.session.nickname[..]);
    preferences::cpy64(out.wallet_address, st.session.wallet_address[..]);
    preferences::cpy512(out.avatar, st.session.avatar[..]);
    preferences::cpy512(out.authorization, st.session.authorization[..]);
    preferences::cpy512(out.kchat_token, st.session.kchat_token[..]);
}

fn restore_session(st: KChatState&, wsc: ws_client::WsClient&, saved: const preferences::SavedSession&, auth_rejected: bool&) -> bool {
    auth_rejected = false;
    // Reject retired credentials locally before navigator lookup, profile refresh or WS.
    if is_previous_gateway(saved.server_url[..]) {
        auth_rejected = true;
        return false;
    }
    if saved.server_url.len == 0 || saved.app_key.len == 0 || saved.user_id.len == 0 ||
       saved.authorization.len == 0 || saved.kchat_token.len == 0 {
        return false;
    }
    var nav_servers: api_client::StrItem[>..] = [];
    var err:         u8[>..]                  = [];
    let c = api_client::make_client(saved.server_url[..], saved.app_key[..], saved.authorization[..]);
    if !api_client::navigator_servers(c, saved.kchat_token[..], nav_servers, err) {
        if find(err[..], "401") >= 0 || find(err[..], "403") >= 0 || find(err[..], "11003") >= 0 ||
           find(err[..], "11004") >= 0 || find(err[..], "11005") >= 0 || find(err[..], "11010") >= 0 ||
           find(err[..], "18004") >= 0 || find(err[..], "token") >= 0 || find(err[..], "banned") >= 0 {
            auth_rejected = true;
        }
        return false;
    }
    var ws_host: u8[>..] = [];
    if nav_servers.len > 0 { ws_host.append(nav_servers[0].val[..]); }
    else if saved.ws_host.len > 0 { ws_host.append(saved.ws_host[..]); }
    else { ws_host.append(saved.server_url[..]); }
    var final_ws: u8[>..] = [];
    resolve_ws_target(saved.server_url[..], ws_host[..], !http_bridge::has_mobile_http(), final_ws);

    st.session = Session { active: true, .. };
    set512(st.session.server_url, saved.server_url[..]);
    set64(st.session.org_id, if saved.org_id.len > 0 { saved.org_id[..] } else { DEFAULT_ROUTE });
    set128(st.session.app_key, saved.app_key[..]);
    set256(st.session.ws_host, final_ws[..]);
    set128(st.session.user_id, saved.user_id[..]);
    set128(st.session.nickname, if saved.nickname.len > 0 { saved.nickname[..] } else { saved.user_id[..] });
    set64(st.session.wallet_address, saved.wallet_address[..]);
    set512(st.session.avatar, saved.avatar[..]);
    set512(st.session.authorization, saved.authorization[..]);
    set512(st.session.kchat_token, saved.kchat_token[..]);

    if st.in_server[..] == DEFAULT_SERVER_URL { set256(st.in_server, st.session.server_url[..]); }
    remember_route(st,st.session.server_url[..],st.session.org_id[..]);
    // Refresh latest profile nickname & avatar from server so cross-device updates apply immediately
    var fresh_me = api_client::UserItem { .. };
    if api_client::get_user_info(c, saved.user_id[..], fresh_me, err) {
        if fresh_me.nickname.len > 0 { set128(st.session.nickname, fresh_me.nickname[..]); }
        if fresh_me.avatar.len > 0 { set512(st.session.avatar, fresh_me.avatar[..]); }
    }
    set128(st.in_nick, st.session.nickname[..]);
    set512(st.in_avatar, st.session.avatar[..]);
    cancel_wallet_login(st);
    st.nav = NAV_CHATS;
    st.auth_error.clear();

    refresh_http_data(st);
    let _ = reconnect(st, wsc);
    return true;
}

fn apply_auth_start_result(st: KChatState&, ok: bool, app_key: const u8[:], ws_host: const u8[:],
                           challenge_id: const u8[:], poll_secret: const u8[:], err: const u8[:]) {
    if st.session.active { return; }
    if !ok {
        st.wallet_pending = false;
        st.server_status.clear();
        set256(st.auth_error, if err.len > 0 { err } else { message::tr(st.zh, "Could not connect to server", "无法连接服务器") });
        return;
    }
    let srv = trim(st.in_server[..]);
    st.wallet_pending = true;
    st.wallet_launch_pending = true;
    set128(st.wallet_app_key, app_key);
    set256(st.wallet_ws_host, if ws_host.len > 0 { ws_host } else { srv });
    set64(st.wallet_challenge_id, challenge_id);
    set64(st.wallet_poll_secret, poll_secret);
    var srv_end = srv.len;
    while srv_end > 0 && srv[srv_end - 1] == '/' { srv_end -= 1; }
    let connect_url = str(srv[..srv_end], "/kchat/v1/auth/wallet/connect?id=", challenge_id, if st.zh { "&lang=zh" } else { "&lang=en" });
    set512(st.wallet_connect_url, connect_url[..]);
    set128(st.server_status, message::tr(st.zh, "Waiting for wallet signature…", "请在浏览器中完成钱包签名…"));
    st.wallet_next_poll = ws_client::mono_ms() + 700;
}

fn apply_device_result(st: KChatState&, ok: bool, app: const u8[:], ws: const u8[:], cid: const u8[:],
                       secret: const u8[:], err: const u8[:], address: const u8[:], pairing: bool, platform: const u8[:]) {
    if !st.wallet_pending || st.session.active { return; }
    if !st.device_form {
        apply_auth_start_result(st, ok, app, ws, cid, secret, err);
        return;
    }
    if !ok || address.len != 42 {
        st.device_setup = !has_device_key(st, platform);
        st.wallet_pending = false;
        st.server_status.clear();
        set256(st.auth_error, if err == "wallet_locked" { message::tr(st.zh, "Check the wallet password and device storage.", "请检查钱包密码和本机存储。") }
            else if err.len > 0 { err } else { message::tr(st.zh, "Wallet unavailable.", "钱包暂不可用。") });
        return;
    }
    apply_auth_start_result(st, true, app, ws, cid, secret, "");
    set64(st.device_address, address);
    st.wallet_launch_pending = device_wallet::open_provider(ok, st.wallet_pending, pairing);
    if !st.wallet_launch_pending {
        st.wallet_connect_url.clear();
        set128(st.server_status, message::tr(st.zh, "Signing in…", "正在登录…"));
        st.wallet_next_poll = 0;
    } else {
        set128(st.server_status, message::tr(st.zh, "Confirm this address in KChat Wallet", "请在 KChat Wallet 核对本机地址并授权"));
    }
}

fn start_wallet_login(st: KChatState&) -> bool {
    if !validate_auth_form(st) { return false; }
    if st.async_net_enabled {
        st.auth_start_pending = true;
        st.wallet_pending = true;
        set128(st.server_status, message::tr(st.zh, "Connecting to server…", "正在连接服务器…"));
        return true;
    }
    let srv = trim(st.in_server[..]);
    let org = login_route(st);

    var setting = api_client::ServerSetting { .. };
    var err: u8[>..] = [];
    if !api_client::resolve_org(srv, org, setting, err) {
        set256(st.auth_error, err[..]);
        return false;
    }
    let base_api = api_client::make_client(srv, setting.app_key[..], "");
    var ch = api_client::WalletChallenge { .. };
    if !api_client::wallet_challenge(base_api, ch, err) {
        set256(st.auth_error, err[..]);
        return false;
    }
    let ws_h = if setting.ws_servers.len > 0 { setting.ws_servers[0].val[..] } else { srv };
    apply_auth_start_result(st, true, setting.app_key[..], ws_h, ch.challenge_id[..], ch.poll_secret[..], "");
    return true;
}

fn apply_wallet_poll_result(st: KChatState&, wsc: ws_client::WsClient&, ok: bool,
                            status: const u8[:], auth: const api_client::AuthResult&,
                            resolved_ws: const u8[:] = "") -> bool {
    if !ok || st.session.active || !st.wallet_pending { return false; }
    let srv = trim(st.in_server[..]);
    let org = login_route(st);
    if status == "authorized" {
        if st.device_form && (st.device_address.len != 42 || st.device_address[..] != auth.address[..]) {
            cancel_wallet_login(st);
            set256(st.auth_error, message::tr(st.zh, "Wallet address mismatch.", "登录地址与本机钱包不一致。"));
            return false;
        }
        let app_key = st.wallet_app_key;
        let ws_host = st.wallet_ws_host;
        activate_wallet_session(st, wsc, srv, org, app_key[..], ws_host[..], auth, resolved_ws);
        return true;
    }
    if status == "login_closed" || status == "registration_closed" || status == "review_pending" || status == "review_rejected" {
        cancel_wallet_login(st);
        if status == "login_closed" {
            set256(st.auth_error, message::tr(st.zh, "Sign-in is disabled.", "当前应用已关闭登录。"));
        } else if status == "registration_closed" {
            set256(st.auth_error, message::tr(st.zh, "Registration is closed.", "当前应用已关闭注册。"));
        } else if status == "review_pending" {
            set256(st.auth_error, message::tr(st.zh, "Registration pending. Sign in again after approval.", "注册申请已提交，审核通过后请重新登录。"));
        } else {
            set256(st.auth_error, message::tr(st.zh, "Registration declined. Contact your administrator.", "注册申请未通过，请联系管理员。"));
        }
        return true;
    }
    if status == "expired" || status == "consumed" {
        cancel_wallet_login(st);
        set256(st.auth_error, message::tr(st.zh, "Wallet sign-in expired. Click Sign in with wallet again.", "钱包签名请求已过期，请重新点击「使用钱包登录」。"));
        return true;
    }
    return false;
}

fn clear_qr_secret(st: KChatState&) {
    secure_zero(st.qr_poll_secret[..]);
    st.qr_poll_secret.clear();
}

fn cancel_qr_login(st: KChatState&, notify_server: bool) {
    if notify_server && st.qr_ticket_id.len > 0 && st.qr_poll_secret.len > 0 {
        st.qr_cancel_pending = true;
        set64(st.qr_cancel_ticket, st.qr_ticket_id[..]);
        set64(st.qr_cancel_secret, st.qr_poll_secret[..]);
    }
    st.qr_pending = false;
    st.qr_create_pending = false;
    st.qr_poll_inflight = false;
    st.qr_ticket_id.clear();
    clear_qr_secret(st);
    st.qr_modules.clear();
    st.qr_side = 0;
    st.qr_verify_code.clear();
    st.qr_expires_ms = 0;
    if st.qr_ui_state[..] != "cancelled" && st.qr_ui_state[..] != "expired" {
        st.qr_ui_state.clear();
        st.qr_ui_state.append("cancelled");
    }
}

fn start_qr_login(st: KChatState&) -> bool {
    if st.session.active || st.demo { return false; }
    if !validate_auth_form(st) {
        st.qr_ui_state.clear();
        st.qr_ui_state.append("expired");
        return false;
    }
    cancel_qr_login(st, st.qr_ticket_id.len > 0);
    st.qr_login_tab = true;
    st.qr_ui_state.clear();
    st.qr_ui_state.append("pending");
    st.qr_create_pending = true;
    set256(st.qr_bound_server, trim(st.in_server[..]));
    set128(st.server_status, message::tr(st.zh, "Preparing QR code…", "正在生成二维码…"));
    return true;
}

fn apply_qr_create_result(st: KChatState&, ok: bool, ticket_id: const u8[:], poll_secret: const u8[:],
                          payload: const u8[:], origin: const u8[:], app_key: const u8[:], err: const u8[:]) {
    st.qr_create_pending = false;
    if st.session.active || !st.qr_login_tab { return; }
    if !ok || ticket_id.len == 0 || poll_secret.len == 0 || payload.len == 0 {
        st.qr_pending = false;
        set256(st.auth_error, if err.len > 0 { err } else { message::tr(st.zh, "Could not create QR login.", "无法创建扫码登录。") });
        st.qr_ui_state.clear();
        st.qr_ui_state.append("expired");
        return;
    }
    set64(st.qr_ticket_id, ticket_id);
    set64(st.qr_poll_secret, poll_secret);
    set256(st.qr_server_origin, origin);
    set128(st.wallet_app_key, app_key);
    st.qr_modules.clear();
    st.qr_side = mobile_qr::encode_payload(payload, st.qr_modules);
    var code: u8[>..] = [];
    qr_login_payload::verify_code(ticket_id, code);
    st.qr_verify_code.clear();
    let code_n = if code.len > 16 { 16 } else { code.len };
    if code_n > 0 { st.qr_verify_code.append(code[..code_n]); }
    st.qr_pending = st.qr_side > 0;
    st.qr_expires_ms = ws_client::mono_ms() + qr_login_payload::TTL_MS;
    st.qr_last_poll_ms = 0;
    st.qr_poll_seq += 1;
    st.qr_ui_state.clear();
    st.qr_ui_state.append("pending");
    st.auth_error.clear();
    set128(st.server_status, message::tr(st.zh, "Scan with the KChat phone app", "请使用手机 KChat 扫码"));
}

fn apply_qr_poll_result(st: KChatState&, wsc: ws_client::WsClient&, seq: i64, ticket_id: const u8[:],
                        ok: bool, status: const u8[:], auth: const api_client::AuthResult&,
                        resolved_ws: const u8[:]) -> bool {
    st.qr_poll_inflight = false;
    if seq != st.qr_poll_seq || ticket_id != st.qr_ticket_id[..] || st.session.active { return false; }
    if !ok {
        return false;
    }
    if status == "scanned" {
        st.qr_ui_state.clear();
        st.qr_ui_state.append("scanned");
        return true;
    }
    if status == "pending" {
        if st.qr_ui_state[..] != "scanned" {
            st.qr_ui_state.clear();
            st.qr_ui_state.append("pending");
        }
        return true;
    }
    if status == "cancelled" || status == "expired" {
        st.qr_pending = false;
        clear_qr_secret(st);
        st.qr_ui_state.clear();
        st.qr_ui_state.append(status);
        return true;
    }
    if status == "authorized" && auth.kchat_token.len > 0 {
        clear_qr_secret(st);
        st.qr_pending = false;
        let srv = trim(st.in_server[..]);
        let org = login_route(st);
        let app_key = st.wallet_app_key;
        activate_wallet_session(st, wsc, srv, org, app_key[..], srv, auth, resolved_ws);
        st.qr_ticket_id.clear();
        st.qr_modules.clear();
        st.qr_side = 0;
        return true;
    }
    return false;
}

fn show_qr_login_tab(st: KChatState&) -> bool {
    if st.session.active { return false; }
    st.qr_login_tab = true;
    if !st.qr_pending && !st.qr_create_pending { return start_qr_login(st); }
    return true;
}

fn show_wallet_login_tab(st: KChatState&) {
    if st.session.active { return; }
    cancel_qr_login(st, true);
    st.qr_login_tab = false;
    st.qr_ui_state.clear();
}

fn tick_qr_login(st: KChatState&) {
    if st.session.active || !st.qr_pending { return; }
    if trim(st.in_server[..]) != st.qr_bound_server[..] {
        cancel_qr_login(st, true);
        return;
    }
    if st.qr_expires_ms > 0 && ws_client::mono_ms() >= st.qr_expires_ms {
        st.qr_pending = false;
        clear_qr_secret(st);
        st.qr_ui_state.clear();
        st.qr_ui_state.append("expired");
    }
}

fn tick_wallet_login(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    if st.session.active || !st.wallet_pending || st.wallet_challenge_id.len == 0 || st.demo { return false; }
    let now = ws_client::mono_ms();
    if now < st.wallet_next_poll { return false; }
    st.wallet_next_poll = now + 800;
    let srv = trim(st.in_server[..]);
    let c = api_client::make_client(srv, st.wallet_app_key[..], "");
    var status: u8[>..] = [];
    var auth = api_client::AuthResult { .. };
    var err: u8[>..] = [];
    let ok = api_client::wallet_poll(c, st.wallet_challenge_id[..], st.wallet_poll_secret[..], status, auth, err, st.device_id[..]);
    return apply_wallet_poll_result(st, wsc, ok, status[..], auth);
}

fn submit_auth(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    let _ = wsc;
    if st.wallet_pending && st.wallet_connect_url.len > 0 {
        st.wallet_launch_pending = true;
        return true;
    }
    return start_wallet_login(st);
}

fn set_offline_ws_status(st: KChatState&) {
    if st.ws_last_error.len > 0 {
        var s: u8[>..] = [];
        s.append(message::tr(st.zh, "Offline: ", "已断开: "));
        s.append(st.ws_last_error[..]);
        set128(st.ws_status_text, s[..]);
    } else {
        set128(st.ws_status_text, message::tr(st.zh, "Offline", "已断开"));
    }
}

fn reconnect(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    if !st.session.active || st.demo || st.session.kchat_token.len == 0 { return false; }
    // The mobile frame loop already polls the dial worker. Keep the
    // initial TCP connection and WebSocket upgrade off that thread too.
    if wsc.nonblocking_tx { return request_reconnect(st, wsc); }
    var err: u8[>..] = [];
    let dev_id = str("kchat-k-", st.session.user_id[..]);
    st.ws_connected = false;
    if !ws_client::connect(wsc, st.session.ws_host[..], st.session.app_key[..], st.session.kchat_token[..], dev_id[..], err) {
        set128(st.ws_last_error, err[..]);
        set128(st.ws_status_text, err[..]);
        notify_toast(st, err[..]);
        return false;
    } else {
        st.ws_last_error.clear();
        set128(st.ws_status_text, message::tr(st.zh, "Connecting…", "连接中…"));
    }
    return true;
}

// User-triggered reconnects must use the same asynchronous dial path as the
// automatic retry loop.  A retry worker may already be in flight when the
// banner is clicked.  Calling the blocking connect path in that state leaves
// the worker's channel and thread attached to the client, so the next poll can
// overwrite the newly opened socket or keep all later retries disabled.
fn request_reconnect(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    if !st.session.active || st.demo || st.session.kchat_token.len == 0 { return false; }

    st.ws_connected = false;
    st.connected_since_ms = 0;
    st.reconnect_attempts = 0;
    st.reconnect_next_ms = 0;

    // Let the existing asynchronous attempt finish.  The frame loop polls it
    // before starting another attempt, and this keeps the button responsive.
    if wsc.dial_thread >= 0 {
        set128(st.ws_status_text, message::tr(st.zh, "Reconnecting…", "正在重连…"));
        return true;
    }

    // A stale transport can remain handshaken while its CONNECT ACK is lost.
    // Close it before creating a new worker so begin_reconnect's invariants
    // hold and no writes race with the new socket.
    if wsc.connected || wsc.handshaken { ws_client::disconnect(wsc); }

    let dev = str("kchat-k-", st.session.user_id[..]);
    if ws_client::begin_reconnect(wsc, st.session.ws_host[..], st.session.app_key[..],
                                 st.session.kchat_token[..], dev[..]) {
        set128(st.ws_status_text, message::tr(st.zh, "Reconnecting…", "正在重连…"));
        return true;
    }

    if st.ws_last_error.len == 0 { set128(st.ws_last_error, message::tr(st.zh, "dial start failed", "无法启动拨号")); }
    set_offline_ws_status(st);
    notify_toast(st, message::tr(st.zh, "Reconnect could not start", "无法开始重连，请稍后再试"));
    st.reconnect_next_ms = ws_client::mono_ms() + retry_delay_ms(st.reconnect_attempts);
    return false;
}

fn logout(st: KChatState&, wsc: ws_client::WsClient&) {
    if st.session.active && !st.demo && !st.async_net_enabled && st.session.authorization.len > 0 {
        let c = make_api(st);
        var lerr: u8[>..] = [];
        let _ = api_client::logout_server(c, lerr);
    }
    logout_local(st, wsc);
}

// Mobile queues server revocation before clearing the local session.
fn logout_local(st: KChatState&, wsc: ws_client::WsClient&) {
    st.pay_avail = [0, 0, 0, 0, 0, 0];
    st.pay_locked = [0, 0, 0, 0, 0, 0];
    st.pay_usd_price_micro = [1000000, 1000000, 3000000000, 250000, 95000000000, 180000000];
    st.pay_usd_cents = [0, 0, 0, 0, 0, 0];
    st.pay_total_usd_cents = 0;
    st.pay_ledger.clear();
    st.pay_amount_in.clear();
    st.pay_count_in.clear();
    st.pay_memo_in.clear();
    st.pay_pass_in.clear();
    st.pay_err.clear();
    st.pay_return_modal = MODAL_NONE;
    st.pay_active_tx = PayTransferDetail { .. };
    st.pay_active_pkt = PayPacketDetail { .. };
    st.pay_active_claims.clear();
    st.pay_demo_txs.clear();
    st.pay_demo_pkts.clear();
    st.pay_demo_claims.clear();
    st.pay_wallet_dirty = false;
    st.pay_wallet_loading = false;
    st.pay_wallet_spinning = false;
    st.pay_wallet_spin_until_ms = 0;
    st.pay_wallet_fetched_ms = 0;
    st.pay_wallet_etag.clear();
    st.removal = Removal { .. };
    st.translations.clear();
    st.pending_tr_idx = -1;
    st.link_previews.clear();
    st.async_group_sync_target.clear();
    st.async_groups_pending = false;
    st.async_blocked_pending = false;
    st.async_contacts_pending = false;
    st.async_sessions_pending = false;
    st.async_settings_pull_pending = false;
    st.settings_sync_dirty = false;
    st.settings_request = settings_sync::Pending { .. };
    st.voice_serial = 0;
    st.voice_action_req = 0;
    ws_client::disconnect(wsc);
    wsc.app_key.clear();
    wsc.kchat_token.clear();
    wsc.device_id.clear();
    wsc.replies.clear();
    st.session = Session { .. };
    st.attachment_cache_mid.clear();
    st.attachment_cache_bytes.clear();
    cancel_wallet_login(st);
    st.requests.clear();
    st.blocked_users.clear();
    st.scroll_offsets.clear();
    st.confirm_dissolve = false;
    st.confirm_kick.clear();
    st.confirm_owner.clear();
    st.editing_group_name = false;
    st.in_group_rename.clear();
    st.announce_collapsed = false;
    st.in_friend_greeting.clear();
    st.in_feedback.clear();
    st.pending_copy_text.clear();
    st.auth_error.clear();
    st.server_status.clear();
    st.gateway_online = 0;
    st.health_check_pending = st.async_net_enabled;
    st.err_server.clear();
    st.err_account.clear();
    st.err_password.clear();
    st.err_confirm.clear();
    st.err_modal.clear();
    st.err_pass_change.clear();
    st.err_profile.clear();
    st.typing_target.clear();
    st.typing_sender.clear();
    st.typing_channel = 0;
    st.typing_until = 0;
    st.typing_entries.clear();
    st.sessions.clear();
    st.outbox.clear();
    st.outbox_dirty = true;
    st.multi_select = false;
    st.merge_forward_mode = false;
    st.selected_mids.clear();
    st.merged_msgs.clear();
    st.merged_title.clear();
    st.react_detail_mid.clear();
    st.react_detail_emoji.clear();
    st.editing_group_nick = false;
    st.in_group_nick.clear();
    st.in_member_filter.clear();
    st.in_fav_search.clear();
    st.hover_msg_id.clear();
    st.unread_divider_seq = 0;
    st.unread_divider_count = 0;
    st.ws_rtt_ms = 0;
    st.notify_event_pending = false;
    st.notify_event_bounce = false;
    st.notify_event_force_os = false;
    st.sound_preview_pending = false;
    st.notify_title.clear();
    st.notify_subtitle.clear();
    st.notify_body.clear();
    st.notify_target.clear();
    st.notify_sender_id.clear();
    st.notify_sender_name.clear();
    st.notify_channel = 0;
    st.notify_banner_until = 0;
    st.last_sync_ms = 0;
    st.connected_since_ms = 0;
    st.reconnect_attempts = 0;
    st.reconnect_next_ms = 0;
    st.choosing_group_avatar = false;
    st.edit_note = false;
    st.contact_note.clear();
    st.confirm_contact.clear();
    st.searched_users = false;
    st.demo = false;
    st.ws_connected = false;
    st.has_active_conv = false;
    st.confirm_clear = false;
    st.pending_edit.clear();
    st.pending_delete.clear();
    st.edit_snapshot.clear();
    st.clear_target.clear();
    st.history_busy = false;
    st.history_before = 0;
    st.view_epoch += 1;
    st.has_reply = false;
    st.has_editing = false;
    st.inspector_open = false;
    st.quick_open = false;
    st.faces_open = false;
    st.face_query.clear();
    st.react_picker_mid.clear();
    st.recent_faces.clear();
    st.saved_faces.clear();
    st.show_password = false;
    st.modal = MODAL_NONE;
    st.contacts_tab = TAB_FRIENDS;
    st.conv_filter = FILTER_ALL;
    st.read_detail_id.clear();
    st.read_detail_cnt = 0;
    st.read_detail_mem = 0;
    set128(st.ws_status_text, message::tr(st.zh, "Disconnected", "未连接"));
    st.ws_last_error.clear();
    st.drafts.clear();
    st.confirm_exit = false;
    st.exit_for_update = false;
    st.quit_requested = false;
    st.draft_attachments.clear();
    st.draft_attachment_data.clear();
    reset_draft_upload(st);
    st.conversations.clear();
    st.messages.clear();
    st.reactions.clear();
    st.friends.clear();
    st.groups.clear();
    st.favorites.clear();
    st.online_entries.clear();
    st.group_members.clear();
    st.group_role = -1;
    st.group_silent = false;
    st.confirm_leave = false;
    st.confirm_admin.clear();
    st.search_results.clear();
    st.read_users.clear();
    st.unread_users.clear();
    st.active_tag.clear();
    st.active_target.clear();
    st.active_title.clear();
    st.top_msg_id.clear();
    st.top_msg_text.clear();
    st.reply_msg_id.clear();
    st.reply_preview.clear();
    st.editing_msg_id.clear();
    st.fwd_id.clear();
    st.recipients.clear();
    st.fwd_target.clear();
    st.picked.clear();
    clear_attachment(st);
    st.attachment_cache_mid.clear();
    st.attachment_cache_bytes.clear();
    st.media_requests.clear();
    st.media_bytes.clear();
    st.media_only = false;
    st.choosing_avatar = false;
    st.file_entries.clear();
    st.file_folder.clear();
    st.mentions.clear();
    st.mention_start = -1;
    st.picker_query.clear();
    st.finding = false;
    st.find_query.clear();
    invalidate_search(st);
    reset_location(st);
    st.find_tab = 0;
    st.fwd_preview.clear();
    st.group_announce.clear();
    st.menu_target.clear();
    st.message_menu.clear();
    st.directory_id.clear();
    st.directory_query.clear();
    st.toast_text.clear();
    cancel_voice_state(st);
    clear_draft_translation(st);
    st.in_user_search.clear();
    st.in_password.clear();
    st.in_confirm.clear();
    reset_cursor(st);
    st.in_composer.clear();
    st.drafts_dirty = true;
    st.search_target.clear();
    st.search_reveal = false;
    st.in_search.clear();
    st.read_pending = false;
    st.reading_older = false;
    reset_lookup(st);
    st.in_group_name.clear();
    st.in_nick.clear();
    st.in_avatar.clear();
    st.in_old_pass.clear();
    st.in_new_pass.clear();
    st.in_announcement.clear();
}

// ---- Conversations & Messages ----

fn conversation_before(pin_a: bool, time_a: i64, pin_b: bool, time_b: i64) -> bool
    ensures pinned_first: pin_a == pin_b || result == pin_a
    ensures newest_first: pin_a != pin_b || result == (time_a > time_b)
    ensures equal_keeps_order: pin_a != pin_b || time_a != time_b || !result
{
    return if pin_a != pin_b { pin_a } else { time_a > time_b };
}

fn sort_conversations(st: KChatState&) {
    let n = st.conversations.len;
    if n < 2 { return; }
    var ordered = true;
    for i in 1..n {
        if conversation_before(st.conversations[i].is_top,st.conversations[i].sort_time,
                               st.conversations[i-1].is_top,st.conversations[i-1].sort_time) {
            ordered = false;
            break;
        }
    }
    if ordered { return; }

    // Move lightweight indices through the stable sort. Every destination
    // has one distinct source, so each wide conversation moves once per cycle.
    var order: i64[>..] = [];
    for i in n { order.push(i); }
    stable_sort(order[..]) { a, b =>
        conversation_before(st.conversations[a].is_top,st.conversations[a].sort_time,
                            st.conversations[b].is_top,st.conversations[b].sort_time)
    };
    for i in n {
        if order[i] == i { continue; }
        let saved = st.conversations[i];
        var slot = i;
        while order[slot] != i {
            let source = order[slot];
            order[slot] = slot;
            st.conversations[slot] = st.conversations[source];
            slot = source;
        }
        st.conversations[slot] = saved;
        order[slot] = slot;
    }
}

const HISTORY_PAGE: i32 = 50;

fn save_scroll(st: KChatState&, y: f32, anchor: const u8[:] = "", top: i32 = 0) {
    if !st.has_active_conv || st.active_target.len == 0 { return; }
    let keep = y > 2 || y < -2;
    var saved = ScrollPos { anchor_top: top, target: st.active_target, channel: st.active_ch_type, offset_y: y, .. };
    set128(saved.anchor_id, anchor);
    for i in st.scroll_offsets.len {
        if st.scroll_offsets[i].target[..] == st.active_target[..] && st.scroll_offsets[i].channel == st.active_ch_type {
            if keep {
                st.scroll_offsets[i] = saved;
            } else {
                let last = st.scroll_offsets.len - 1;
                if i != last { st.scroll_offsets[i] = st.scroll_offsets[last]; }
                st.scroll_offsets.resize(last, ScrollPos { .. });
            }
            return;
        }
    }
    if keep {
        st.scroll_offsets.push(saved);
    }
}

fn saved_scroll(st: const KChatState&, target: const u8[:], ch: i32) -> f32 {
    for s in st.scroll_offsets {
        if s.target[..] == target && s.channel == ch { return s.offset_y; }
    }
    return 0;
}

fn resume_scroll(nav: i32, active: bool, finding: bool, jumping: bool) -> bool
    ensures restore_on_return: result == (nav != NAV_CHATS && active && !finding && !jumping)
{
    return nav != NAV_CHATS && active && !finding && !jumping;
}

// Switching a rail tab does not switch conversations. Keep the current history
// generation, pending acknowledgements and composer intact, including offline.
fn show_chats(st: KChatState&) {
    if resume_scroll(st.nav, st.has_active_conv, st.finding, st.jump_pending) {
        st.scroll_restore_y = saved_scroll(st, st.active_target[..], st.active_ch_type);
        st.scroll_restore_pending = true;
    }
    if st.nav != NAV_CHATS && st.finding { st.find_reset = true; }
    st.nav = NAV_CHATS;
}

fn clear_scroll(st: KChatState&, target: const u8[:], ch: i32) {
    for i in st.scroll_offsets.len {
        if st.scroll_offsets[i].target[..] == target && st.scroll_offsets[i].channel == ch {
            let last = st.scroll_offsets.len - 1;
            if i != last { st.scroll_offsets[i] = st.scroll_offsets[last]; }
            st.scroll_offsets.resize(last, ScrollPos { .. });
            return;
        }
    }
}

fn reset_photo_view(st: KChatState&) {
    st.photo_zoom = 100;
    st.photo_rot = 0;
    st.photo_pan_x = 0.0;
    st.photo_pan_y = 0.0;
}

fn clamp_photo_zoom(pct: i32) -> i32
    ensures in_bounds: result >= 25 && result <= 400
{
    if pct < 25 { return 25; }
    if pct > 400 { return 400; }
    return pct;
}

fn clear_draft_for(st: KChatState&, target: const u8[:], ch: i32) {
    if target.len == 0 { return; }
    var keep: i64 = 0;
    for i in st.drafts.len {
        if st.drafts[i].target[..] == target && st.drafts[i].channel == ch { continue; }
        if keep != i { st.drafts[keep] = st.drafts[i]; }
        keep += 1;
    }
    if keep != st.drafts.len {
        st.drafts.resize(keep, Draft { .. });
        st.drafts_dirty = true;
    }
}

fn save_draft(st: KChatState&) {
    if !st.has_active_conv { return; }
    clear_draft_for(st, st.active_target[..], st.active_ch_type);
    if st.in_composer.len == 0 && !st.has_reply && !st.has_editing { return; }
    st.drafts.push(Draft {
        target:   st.active_target, channel: st.active_ch_type, text: st.in_composer,
        reply_id: st.reply_msg_id, preview: st.reply_preview, replying: st.has_reply, edit_id: st.editing_msg_id,
        cursor:   st.draft_cursor, anchor: st.draft_anchor,
    });
}

fn restore_draft(st: KChatState&) {
    st.has_editing = false;
    st.editing_msg_id.clear();
    reset_cursor(st);
    st.in_composer.clear();
    st.reply_msg_id.clear();
    st.reply_preview.clear();
    st.has_reply = false;
    for i in st.drafts.len {
        if st.drafts[i].target[..] == st.active_target[..] && st.drafts[i].channel == st.active_ch_type {
            st.in_composer = st.drafts[i].text;
            st.reply_msg_id = st.drafts[i].reply_id;
            st.reply_preview = st.drafts[i].preview;
            st.has_reply = st.drafts[i].replying;
            st.editing_msg_id = st.drafts[i].edit_id;
            st.has_editing = st.editing_msg_id.len > 0;
            st.draft_cursor = if st.drafts[i].cursor >= 0 && st.drafts[i].cursor < st.in_composer.len { st.drafts[i].cursor } else { -1 };
            st.draft_anchor = if st.drafts[i].anchor >= 0 && st.drafts[i].anchor <= st.in_composer.len { st.drafts[i].anchor } else { -1 };
            let last = st.drafts.len - 1;
            if i != last { st.drafts[i] = st.drafts[last]; }
            st.drafts.resize(last, Draft { .. });
            return;
        }
    }
}

fn request_history(st: KChatState&, wsc: ws_client::WsClient&, older: bool, preview: bool = false) -> bool {
    if !st.has_active_conv || !wsc.connected { return false; }
    if older && (st.context_open || st.history_busy || st.history_before <= 0) { return false; }
    var q: u8[>..] = [];
    protocol::enc_qry_hismsgs(st.active_target[..], st.active_ch_type, 0, HISTORY_PAGE, q,
        if older { st.history_before } else { 0 });
    let tag = str(if older && preview { "unread:" } else if older { "older:" } else { "recent:" }, st.view_epoch);
    st.history_busy = ws_client::query(wsc, tag[..], "qry_hismsgs", "", q[..]);
    return st.history_busy;
}

// Keep search replies out of the conversation timeline and read-receipt path.
// A new input generation invalidates both search and context acknowledgments.
const SEARCH_PAGE: i32 = 30;

// The sidebar search is independent of the history inspector. A result
// belongs to one query generation, even when A -> B -> A is typed quickly.
fn reset_lookup(st: KChatState&) {
    st.lookup_hits.clear();
    st.lookup_term.clear();
    st.lookup_tag.clear();
    st.lookup_due = 0;
    st.lookup_error = false;
    st.lookup_dirty = false;
}

fn mark_lookup_stale(st: KChatState&) {
    if st.lookup_term.len == 0 { return; }
    st.lookup_dirty = true;
    if st.lookup_tag.len == 0 && st.lookup_due == 0 {
        st.lookup_due = ws_client::mono_ms() + 320;
    }
}

fn tick_lookup(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    let term = trim(st.in_search[..]);
    if !st.session.active || st.nav != NAV_CHATS || term.len == 0 || st.conv_filter != FILTER_ALL {
        if st.lookup_term.len > 0 { reset_lookup(st); return true; }
        return false;
    }
    let now = ws_client::mono_ms();
    if term != st.lookup_term[..] {
        reset_lookup(st);
        set128(st.lookup_term, term);
        st.lookup_due = now + 260;
        return true;
    }
    if st.lookup_due == 0 || now < st.lookup_due { return false; }
    st.lookup_due = 0;
    if st.lookup_tag.len > 0 || !wsc.connected {
        st.lookup_tag.clear();
        st.lookup_dirty = false;
        st.lookup_error = true;
        return true;
    }
    st.lookup_dirty = false;
    st.search_serial += 1;
    set128(st.lookup_tag, str("lookup:", st.search_serial));
    if ws_client::query(wsc, st.lookup_tag[..], "qry_search_chats", "", term) {
        st.lookup_due = now + 12000;
    } else {
        st.lookup_tag.clear();
        st.lookup_error = true;
    }
    return true;
}

fn lookup_current(st: const KChatState&) -> bool {
    return st.session.active && st.nav == NAV_CHATS && st.conv_filter == FILTER_ALL &&
           st.lookup_term.len > 0 && st.lookup_term[..] == trim(st.in_search[..]);
}

fn accept_lookup(st: KChatState&, tag: const u8[:], code: i32, data: const u8[:]) {
    if tag != st.lookup_tag[..] || !lookup_current(st) { return; }
    st.lookup_tag.clear();
    st.lookup_due = 0;
    st.lookup_error = code != 0;
    if code != 0 {
        if !st.lookup_dirty { st.lookup_hits.clear(); }
        st.lookup_dirty = false;
        return;
    }
    st.lookup_hits.clear();
    var results: protocol::DownMsgPb[>..] = [];
    protocol::decode_down_msgs_list(data, results);
    for dm in results {
        if dm.msg_id.len == 0 || dm.target_id.len == 0 || (dm.channel_type != 1 && dm.channel_type != 2) { continue; }
        var hit = ChatMessage { .. };
        down_msg_to_chat(dm, st.session.user_id[..], hit);
        if !hit.is_recalled { st.lookup_hits.push(hit); }
    }
    if st.lookup_dirty {
        st.lookup_due = ws_client::mono_ms() + 320;
    }
}

fn history_category(tab: i64, photo: bool, file: bool, link: bool) -> bool
    ensures all: tab != 0 || result
    ensures photos: tab != 1 || result == photo
    ensures files: tab != 2 || result == file
    ensures links: tab != 3 || result == link
    ensures valid: !result || (tab >= 0 && tab <= 3)
{
    return tab == 0 || (tab == 1 && photo) || (tab == 2 && file) || (tab == 3 && link);
}

// Only loaded rows need local matching. The gateway filters older pages.
fn history_match(st: const KChatState&, m: const ChatMessage&, q: const u8[:]) -> bool {
    if m.is_recalled || m.msg_id.len == 0 || !in_current_chat(st, m) { return false; }
    let link = st.find_tab == 3 && (matches_ci(m.text[..], "https://") || matches_ci(m.text[..], "http://"));
    if !history_category(st.find_tab, m.msg_type[..] == message::MSG_IMG, m.msg_type[..] == message::MSG_FILE, link) { return false; }
    return q.len == 0 || matches_ci(m.sender_name[..], q) || matches_ci(m.file_name[..], q) ||
        (m.is_send && matches_ci(st.session.nickname[..], q)) ||
        (!m.is_send && m.channel_type == 1 && matches_ci(st.active_title[..], q)) || matches_ci(m.text[..], q);
}

// Show the matching part of a long message and keep UTF-8 boundaries intact.
fn history_excerpt(m: const ChatMessage&, query: const u8[:], out: u8[>..]&) {
    var start: i64 = 0;
    if query.len > 0 {
        var text = m.text;
        var term: u8[..128] = "";
        set128(term, query);
        to_lower(text[..]);
        to_lower(term[..]);
        let pos = find(text[..], term[..]);
        if pos > 24 {
            start = pos - 18;
            while start < pos && (m.text[start] & 192) == 128 { start += 1; }
            out.append("…");
        }
    }
    let end = start + text_prefix(m.text[start..], 320);
    for b in m.text[start..end] { out.push(if b == 10 || b == 13 || b == 9 { 32 } else { b }); }
}

fn invalidate_search(st: KChatState&) {
    st.find_focus.clear();
    st.find_reveal = false;
    st.search_serial += 1;
    st.search_tag.clear();
    st.search_hits.clear();
    st.search_before = -1;
    st.search_selected.clear();
    st.search_due = 0;
    st.search_error = false;
    if st.finding && (trim(st.find_query[..]).len > 0 || st.find_tab != 0) {
        st.search_due = ws_client::mono_ms() + 240;
    }
}

fn search_cursor(st: const KChatState&) -> i64 {
    return if st.search_before < 0 { st.history_before } else { st.search_before };
}

fn request_search(st: KChatState&, wsc: ws_client::WsClient&, index: i64 = -1) -> bool {
    if !st.finding || st.nav != NAV_CHATS || !st.has_active_conv || st.history_busy ||
       st.search_tag.len > 0 || st.demo || index >= st.search_hits.len { return false; }
    var data: u8[>..] = [];
    st.search_selected.clear();
    if index >= 0 {
        let hit = st.search_hits[index];
        if !in_current_chat(st, hit) || hit.msg_seq <= 0 { return false; }
        st.search_selected = hit.msg_id;
        // The cursor is exclusive. Include up to ten newer neighbours.
        protocol::enc_qry_hismsgs(st.active_target[..], st.active_ch_type, 0, 25, data, hit.msg_seq + 11);
    } else {
        let cursor = search_cursor(st);
        if cursor <= 0 { return false; }
        protocol::enc_search_history(st.active_target[..], st.active_ch_type, cursor, trim(st.find_query[..]), st.find_tab, SEARCH_PAGE + 1, data);
    }
    st.search_due = 0;
    st.search_serial += 1;
    let tag = str("search:", st.view_epoch, ":", st.search_serial);
    st.search_error = !ws_client::query(wsc, tag, if index >= 0 { "qry_hismsgs" } else { "qry_search_history" }, "", data[..]);
    if !st.search_error {
        set128(st.search_tag, tag);
        st.search_due = ws_client::mono_ms() + 12000;
    } else { st.search_selected.clear(); }
    return true;
}

fn tick_search(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    if !st.finding || st.nav != NAV_CHATS || st.search_due == 0 || ws_client::mono_ms() < st.search_due { return false; }
    if st.search_tag.len > 0 {
        st.search_tag.clear();
        st.search_selected.clear();
        st.search_due = 0;
        st.search_error = true;
        return true;
    }
    if st.history_busy { return false; }
    st.search_due = 0;
    return request_search(st, wsc);
}

fn discard_context(st: KChatState&) {
    if !st.context_open { return; }
    var keep: i64 = 0;
    for i in st.messages.len {
        if st.messages[i].context_only { continue; }
        if i != keep { st.messages[keep] = st.messages[i]; }
        keep += 1;
    }
    st.messages.resize(keep, ChatMessage { .. });
    st.context_open = false;
    st.context_gap = false;
}

fn accept_search(st: KChatState&, tag: const u8[:], code: i32, data: const u8[:]) {
    if st.search_tag[..] != tag { return; }
    let selected = st.search_selected;
    st.search_tag.clear();
    st.search_selected.clear();
    st.search_due = 0;
    if !st.finding || st.nav != NAV_CHATS || !st.has_active_conv { return; }
    st.search_error = code != 0;
    if code != 0 {
        if code == 13001 { st.search_hits.clear(); st.search_before = 0; }
        if selected.len > 0 {
            st.search_error = false;
            notify_toast(st, message::tr(st.zh, "Original unavailable", "原消息已不可用"));
        }
        return;
    }
    var results: protocol::DownMsgPb[>..] = [];
    protocol::decode_down_msgs_list(data, results);
    if selected.len == 0 {
        var cursor = search_cursor(st);
        var more = false;
        for i in results.len {
            let dm = results[i];
            if dm.channel_type != st.active_ch_type || dm.target_id[..] != st.active_target[..] ||
               dm.msg_id.len == 0 || dm.msg_seq <= 0 || dm.msg_seq >= cursor { continue; }
            if i >= SEARCH_PAGE { more = true; break; }
            cursor = dm.msg_seq;
            var hit = ChatMessage { .. };
            down_msg_to_chat(dm, st.session.user_id[..], hit);
            if !hit.is_recalled { st.search_hits.push(hit); }
        }
        st.search_before = if more { cursor } else { 0 };
        return;
    }
    // Refetch the original in case it was hidden, cleared or recalled since
    // the search. Only temporarily insert rows older than the loaded range.
    var page: ChatMessage[>..] = [];
    var found = false;
    for pos in results.len {
        let dm = results[results.len - 1 - pos];
        if dm.target_id[..] != st.active_target[..] || dm.channel_type != st.active_ch_type ||
           dm.msg_seq <= 0 || dm.msg_seq >= st.history_before || dm.msg_id.len == 0 { continue; }
        var m = ChatMessage { .. };
        down_msg_to_chat(dm, st.session.user_id[..], m);
        m.context_only = true;
        if m.msg_id[..] == selected[..] && !m.is_recalled { found = true; }
        page.push(m);
    }
    if !found {
        invalidate_search(st);
        notify_toast(st, message::tr(st.zh, "Original unavailable", "原消息已不可用"));
        return;
    }
    st.context_gap = page[page.len - 1].msg_seq + 1 < st.history_before;
    page.append(st.messages[..]);
    st.messages.clear();
    st.messages.append(page[..]);
    st.context_open = true;
    st.located = selected;
    st.return_results = true;
    st.jump_pending = true;
    st.finding = false;
}

// Scan authorized pages separately so intermediate rows cannot send read receipts.
fn mention_candidate(kind: i32, wanted: i32, incoming: bool, recalled: bool, seq: i64, read_seq: i64) -> bool
    ensures exact: result == (incoming && !recalled && seq > read_seq && (kind == 2 || (wanted == 1 && kind == 1)))
{
    return incoming && !recalled && seq > read_seq && (kind == 2 || (wanted == 1 && kind == 1));
}

fn more_mentions(before: i64, next: i64, read_seq: i64, count: i64) -> bool
    ensures progress: !result || (next > 1 && next < before && next > read_seq)
    ensures complete_page: result == (count == 50 && next > 1 && next < before && next > read_seq)
{
    return count == HISTORY_PAGE && next > 1 && next < before && next > read_seq;
}

fn remaining_pages(pages: i32) -> i32
    requires valid: pages >= 1 && pages <= 4
    ensures step: result == pages - 1
    ensures bounded: result >= 0 && result < 4
{
    return pages - 1;
}

fn stop_mention_seek(st: KChatState&, missing: bool) {
    st.mention_seek = MentionSeek { .. };
    if missing { notify_toast(st, message::tr(st.zh, "Mention unavailable", "未找到未读提醒")); }
}

fn accept_mention_page(st: KChatState&, tag: const u8[:], code: i32, data: const u8[:]) {
    if st.mention_seek.kind == 0 || tag.len == 0 || st.mention_seek.tag[..] != tag { return; }
    st.mention_seek.tag.clear();
    if !st.has_active_conv || st.active_ch_type != 2 || st.nav != NAV_CHATS || st.finding || st.context_open {
        stop_mention_seek(st, false);
        return;
    }
    if code != 0 { st.mention_seek.pages = 0; return; }
    var rows: protocol::DownMsgPb[>..] = [];
    protocol::decode_down_msgs_list(data, rows);
    var cursor = st.mention_seek.before;
    var selected: u8[..128]        = "";
    var page:     ChatMessage[>..] = [];
    for dm in rows {
        if dm.channel_type != 2 || dm.target_id[..] != st.active_target[..] || dm.msg_id.len == 0 ||
           dm.msg_seq <= 0 || dm.msg_seq >= cursor || dm.msg_seq >= st.history_before { continue; }
        cursor = dm.msg_seq;
        var m = ChatMessage { .. };
        down_msg_to_chat(dm, st.session.user_id[..], m, st.zh);
        if selected.len == 0 && mention_candidate(mentions_kind(m.raw_content[..], st.session.user_id[..]),
            st.mention_seek.kind, !m.is_send, m.is_recalled, m.msg_seq, st.mention_seek.read_seq) { selected = m.msg_id; }
        m.context_only = true;
        page.push(m);
    }
    if selected.len == 0 {
        if more_mentions(st.mention_seek.before, cursor, st.mention_seek.read_seq, page.len) {
            st.mention_seek.before = cursor;
        } else { stop_mention_seek(st, true); }
        return;
    }
    var merged: ChatMessage[>..] = [];
    for i in page.len { merged.push(page[page.len - 1 - i]); }
    merged.append(st.messages[..]);
    st.messages.clear();
    st.messages.append(merged[..]);
    st.context_open = true;
    st.context_gap = st.mention_seek.before < st.history_before;
    st.located = selected;
    st.jump_pending = true;
    stop_mention_seek(st, false);
}

fn reset_location(st: KChatState&) {
    stop_mention_seek(st, false);
    discard_context(st);
    st.located.clear();
    st.seek_id.clear();
    st.seek_pages = 0;
    st.find_offset = 0;
    st.jump_pending = false;
    st.return_results = false;
}

fn in_current_chat(st: const KChatState&, m: const ChatMessage&) -> bool {
    return st.has_active_conv && m.channel_type == st.active_ch_type && m.conv_target[..] == st.active_target[..];
}

// Use the same authorized history pages as scrolling. Never seek in a
// different conversation or issue an unbounded chain for a missing quote.
fn continue_location(st: KChatState&, wsc: ws_client::WsClient&) {
    if st.seek_id.len == 0 { return; }
    if st.nav != NAV_CHATS || !st.has_active_conv { reset_location(st); return; }
    for i in st.messages.len {
        if st.messages[i].msg_id[..] != st.seek_id[..] || !in_current_chat(st, st.messages[i]) { continue; }
        if !st.messages[i].is_recalled {
            st.located = st.seek_id;
            st.jump_pending = true;
            st.finding = false;
        } else { notify_toast(st, message::tr(st.zh, "Message recalled", "消息已撤回")); }
        st.seek_id.clear();
        return;
    }
    if st.history_busy { return; }
    if st.seek_pages > 0 && request_history(st, wsc, true) {
        st.seek_pages -= 1;
        return;
    }
    st.seek_id.clear();
    notify_toast(st, if st.history_before > 0 { message::tr(st.zh, "Load older messages and retry", "请加载更早的消息后重试") }
        else { message::tr(st.zh, "Original message unavailable", "原消息已不可用") });
}

fn locate(st: KChatState&, wsc: ws_client::WsClient&, mid: const u8[:]) {
    if mid.len == 0 || !st.has_active_conv || st.nav != NAV_CHATS { return; }
    st.return_results = st.finding || st.return_results;
    set128(st.seek_id, mid);
    st.seek_pages = 5;
    continue_location(st, wsc);
}

fn same_message(a: const ChatMessage&, b: const ChatMessage&) -> bool {
    if a.channel_type != b.channel_type || a.conv_target[..] != b.conv_target[..] { return false; }
    if a.msg_id.len > 0 && b.msg_id.len > 0 { return a.msg_id[..] == b.msg_id[..]; }
    return a.client_uid.len > 0 && a.client_uid[..] == b.client_uid[..] && a.sender_id[..] == b.sender_id[..];
}

// Selecting a conversation from search does not mean the latest messages
// were seen. Keep the unread badge until the live tail is visible.
fn viewing_latest(st: const KChatState&) -> bool {
    return st.window_focused && st.has_active_conv && st.nav == NAV_CHATS &&
        !st.reading_older && st.mention_seek.kind == 0 && !st.finding && st.located.len == 0 && st.seek_id.len == 0 &&
        st.modal == MODAL_NONE;
}

fn pending_count(st: const KChatState&) -> i64 {
    if !st.read_pending || !st.has_active_conv { return 0; }
    for c in st.conversations {
        if c.channel_type == st.active_ch_type && c.target_id[..] == st.active_target[..] { return c.unread_count; }
    }
    return 0;
}

fn resume_reads(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    if !st.read_pending || !viewing_latest(st) || st.history_busy || (!st.demo && !wsc.connected) { return false; }
    if !st.demo {
        // Send bounded batches across all visible unread incoming messages in this chat.
        var q:             u8[>..]  = [];
        var batch_indices: i64[>..] = [];
        for pos in st.messages.len {
            let i = st.messages.len - 1 - pos;
            if st.messages[i].context_only || !in_current_chat(st, st.messages[i]) || st.messages[i].msg_id.len == 0 { continue; }
            if st.messages[i].is_send || st.messages[i].is_read || st.messages[i].is_recalled { continue; }
            var item: u8[>..] = [];
            protocol::put_bytes(item, 1, st.messages[i].msg_id[..]);
            protocol::put_bytes(q, 3, item[..]);
            batch_indices.push(i);
            if batch_indices.len >= HISTORY_PAGE {
                if !ws_client::query(wsc, "mark_read", "mark_read", "", q[..]) { return false; }
                for idx in batch_indices { st.messages[idx].is_read = true; }
                q.clear();
                batch_indices.clear();
            }
        }
        if q.len > 0 {
            if !ws_client::query(wsc, "mark_read", "mark_read", "", q[..]) { return false; }
            for idx in batch_indices { st.messages[idx].is_read = true; }
        }
        q.clear();
        protocol::enc_conver_action(st.active_target[..], st.active_ch_type, false, false, q);
        if !ws_client::query(wsc, "clear_unread", "clear_unread", "", q[..]) { return false; }
    }
    st.read_pending = false;
    for i in st.conversations.len {
        if st.conversations[i].channel_type == st.active_ch_type && st.conversations[i].target_id[..] == st.active_target[..] {
            st.conversations[i].mention_type = 0;
            for m in st.messages {
                if in_current_chat(st, m) && m.msg_seq > st.conversations[i].read_seq {
                    st.conversations[i].read_seq = m.msg_seq;
                }
            }
            st.conversations[i].mentioned = false;
            st.conversations[i].unread_count = 0;
            st.conversations[i].unread_tag = false;
            break;
        }
    }
    return true;
}

fn accept_history(st: KChatState&, wsc: ws_client::WsClient&, data: const u8[:], older: bool, preview: bool = false) {
    var dms: protocol::DownMsgPb[>..] = [];
    protocol::decode_down_msgs_list(data, dms);
    var page:       ChatMessage[>..] = [];
    var extensions: u8[>..]          = [];
    var reads:      u8[>..]          = [];
    // The server sends newest first. The presentation layer expects chronological storage.
    for pos in dms.len {
        let dm = dms[dms.len - 1 - pos];
        if dm.target_id[..] != st.active_target[..] || dm.channel_type != st.active_ch_type || dm.msg_id.len == 0 { continue; }
        if older && dm.msg_seq >= st.history_before { continue; }
        var cm = ChatMessage { .. };
        down_msg_to_chat(dm, st.session.user_id[..], cm);
        protocol::put_bytes(extensions, 3, cm.msg_id[..]);
        if !cm.is_send && !cm.is_read && !cm.is_recalled && !older && !viewing_latest(st) { st.read_pending = true; }
        // Loading a previous page explicitly reveals that page, independently
        // of any new messages waiting below the viewport.
        let visible_page = if older { !preview && st.window_focused && st.nav == NAV_CHATS && !st.finding && st.modal == MODAL_NONE } else { viewing_latest(st) };
        if !cm.is_send && !cm.is_read && !cm.is_recalled && visible_page {
            var item: u8[>..] = [];
            protocol::put_bytes(item, 1, cm.msg_id[..]);
            protocol::put_bytes(reads, 3, item[..]);
            cm.is_read = true;
        }
        page.push(cm);
    }
    st.history_before = 0;
    if page.len == HISTORY_PAGE && page[0].msg_seq > 1 { st.history_before = page[0].msg_seq; }

    // A publish or live push may have arrived while the first page was in flight.
    var merged: ChatMessage[>..] = [];
    for m in page { merged.push(m); }
    for i in st.messages.len {
        let m = st.messages[i];
        if m.conv_target[..] == st.active_target[..] && m.channel_type == st.active_ch_type {
            if !older && m.msg_id.len > 0 && m.msg_seq <= st.history_watermark { continue; }
            var duplicate = false;
            if !older {
                for j in page.len {
                    if same_message(m, page[j]) { duplicate = true; break; }
                }
            }
            if duplicate { continue; }
        }
        merged.push(m);
    }
    st.messages.clear();
    st.messages.append(merged[..]);
    if extensions.len > 0 {
        let _ = ws_client::query(wsc, "qry_exset", "qry_msg_exset", "", extensions[..]);
    }
    if reads.len > 0 { let _ = ws_client::query(wsc, "mark_read", "mark_read", "", reads[..]); }
}

fn load_conversation_details(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32) {
    var q: u8[>..] = [];
    reset_location(st);
    invalidate_search(st);
    st.view_epoch += 1;
    st.history_busy = false;
    st.history_before = 0;
    st.history_watermark = 0;
    for i in st.messages.len {
        if st.messages[i].conv_target[..] == target_id && st.messages[i].channel_type == ch_type &&
           st.messages[i].msg_seq > st.history_watermark { st.history_watermark = st.messages[i].msg_seq; }
    }
    st.group_announce.clear();
    st.in_announcement.clear();
    st.group_members.clear();
    st.group_role = -1;
    st.group_silent = false;
    st.confirm_leave = false;
    st.confirm_admin.clear();
    if ch_type == 2 {
        for group in st.groups {
            if group.group_id[..] == target_id { st.group_role = group.my_role; break; }
        }
    }
    if st.demo || !wsc.connected { return; }
    let _ = request_history(st, wsc, false);

    if viewing_latest(st) {
        protocol::enc_conver_action(target_id, ch_type, false, false, q);
        let _ = ws_client::query(wsc, "clear_unread", "clear_unread", "", q[..]);
    } else { st.read_pending = true; }

    protocol::enc_top_msg(target_id, ch_type, "", q);
    let _ = ws_client::query(wsc, str("top:", st.view_epoch), "get_top_msg", "", q[..]);

    if ch_type == 2 && st.session.active {
        if st.async_net_enabled {
            set128(st.async_group_sync_target, target_id);
        } else {
            refresh_notice(st);
            let c = make_api(st);
            var err: u8[>..] = [];
            if api_client::list_group_members(c, target_id, st.group_members, err) {
                apply_friend_remarks_to_group(st);
                sync_group_faces(st);
            }
        }
    }
}

// A directory page is a projection, not proof of removal. Membership events
// are handled separately, including when a group falls outside the page.
fn apply_group_directory(st: KChatState&, rows: const api_client::GroupItem[:]) {
    st.groups.clear();
    st.groups.append(rows);
    for i in st.conversations.len {
        if st.conversations[i].channel_type != 2 { continue; }
        let gi = group_index(st, st.conversations[i].target_id[..]);
        if gi >= 0 {
            st.conversations[i].title = st.groups[gi].group_name;
            st.conversations[i].member_count = st.groups[gi].member_count as! i32;
        }
    }
    if st.has_active_conv && st.active_ch_type == 2 {
        let gi = group_index(st, st.active_target[..]);
        if gi >= 0 {
            st.active_title = st.groups[gi].group_name;
            st.group_role = st.groups[gi].my_role;
        }
    }
}

fn refresh_active_group(active: bool, channel: i32, same_group: bool) -> bool
    ensures exact: result == (active && channel == 2 && same_group)
{
    return active && same_group && channel == 2;
}

fn defer_group_metadata(st: KChatState&, gid: const u8[:], kind: const u8[:]) -> bool {
    if !st.async_net_enabled || gid.len == 0 || gid.len > 128 { return false; }
    if kind != "updated" && kind != "member_name" && kind != "member_mute" && kind != "owner" &&
       kind != "announcement" && kind != "mute" && kind != "admin" { return false; }
    if kind == "updated" || kind == "owner" || kind == "admin" { st.async_groups_pending = true; }
    if refresh_active_group(st.has_active_conv, st.active_ch_type, st.active_target[..] == gid) {
        set128(st.async_group_sync_target, gid);
    }
    return true;
}

fn group_index(st: const KChatState&, gid: const u8[:]) -> i64 {
    for i in st.groups.len { if st.groups[i].group_id[..] == gid { return i; } }
    return -1;
}

fn sync_group_faces(st: KChatState&) {
    let i = group_index(st, st.active_target[..]);
    if i < 0 || st.active_ch_type != 2 || st.group_members.len == 0 { return; }
    st.groups[i].faces.clear();
    for u in st.group_members {
        if st.groups[i].faces.len == 9 { break; }
        if u.user_id.len == 0 { continue; }
        var face = api_client::GroupFace { uid: u.user_id, name: u.nickname, .. };
        set128(face.photo, u.avatar[..]);
        st.groups[i].faces.push(face);
    }
    if st.group_members.len < 500 { st.groups[i].member_count = st.group_members.len; }
}

// WeChat-aligned precedence: a contact's friend remark takes priority over
// per-group nicknames so one friend keeps one familiar name across chats,
// mentions, and member grids. Self keeps its own per-group alias.
fn apply_friend_remarks_to_group(st: KChatState&) {
    if st.group_members.len == 0 || st.friends.len == 0 { return; }
    for i in st.group_members.len {
        if st.group_members[i].user_id[..] == st.session.user_id[..] { continue; }
        for f in st.friends {
            if f.user_id[..] == st.group_members[i].user_id[..] && f.display_name.len > 0 {
                set128(st.group_members[i].display_name, f.display_name[..]);
                break;
            }
        }
    }
}

fn refresh_notice(st: KChatState&) {
    if !st.demo && st.session.active && st.active_ch_type == 2 {
        if st.async_net_enabled {
            set128(st.async_group_sync_target, st.active_target[..]);
            return;
        }
        let c = make_api(st);
        var err: u8[>..] = [];
        var ann: u8[>..] = [];
        if api_client::group_settings(c, st.active_target[..], ann, st.group_role, st.group_silent, err) {
            set512(st.group_announce, ann[..]);
            set512(st.in_announcement, ann[..]);
        } else {
            st.group_role = -1;
            notify_toast(st, message::tr(st.zh, "Group settings unavailable", "群设置加载失败"));
        }
    }
}

fn select_conversation(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32, from_search: bool = false) {
    save_draft(st);
    clear_draft_translation(st);
    st.mention_start = -1;
    st.inspector_open = false;
    st.finding = from_search;
    let restored_y = if from_search { 0.0 } else { saved_scroll(st, target_id, ch_type) };
    let restored_older = restored_y > 2 || restored_y < -2;
    st.reading_older = restored_older;
    st.scroll_restore_pending = restored_older;
    st.scroll_restore_y = if restored_older { restored_y } else { 0.0 };
    st.read_pending = from_search || !st.window_focused || restored_older;
    reset_location(st);
    st.find_tab = 0;
    st.find_query.clear();
    invalidate_search(st);
    st.menu_target.clear();
    st.message_menu.clear();
    st.quick_open = false;
    st.faces_open = false;
    st.has_active_conv = true;
    set128(st.active_target, target_id);
    st.active_ch_type = ch_type;
    st.top_msg_id.clear();
    st.top_msg_text.clear();
    st.multi_select = false;
    st.merge_forward_mode = false;
    st.selected_mids.clear();
    st.editing_group_nick = false;
    st.in_group_nick.clear();
    st.in_member_filter.clear();
    st.unread_divider_seq = 0;
    st.unread_divider_count = 0;
    restore_draft(st);

    set128(st.active_title, resolve_conv_title(st, target_id, ch_type, target_id));
    for i in st.conversations.len {
        if st.conversations[i].target_id[..] == target_id && st.conversations[i].channel_type == ch_type {
            let ct = resolve_conv_title(st, target_id, ch_type, st.conversations[i].title[..]);
            set128(st.active_title, ct);
            set128(st.conversations[i].title, ct);
            if st.conversations[i].unread_count > 0 {
                st.unread_divider_count = st.conversations[i].unread_count;
            }
            if !viewing_latest(st) { st.read_pending = true; break; }
            st.conversations[i].mentioned = false;
            st.conversations[i].mention_type = 0;
            st.conversations[i].unread_count = 0;
            st.conversations[i].unread_tag = false;
            break;
        }
    }
    load_conversation_details(st, wsc, target_id, ch_type);
}

fn open_or_create_conversation(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32, title: const u8[:], from_search: bool = false) {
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
        let rt = resolve_conv_title(st, target_id, ch_type, title);
        set128(ci.title, if rt.len > 0 { rt } else { target_id });
        st.conversations.push(ci);
        sort_conversations(st);
        var q: u8[>..] = [];
        protocol::enc_add_conver(target_id, ch_type, q);
        let _ = ws_client::query(wsc, "add_conver", "add_conver", "", q[..]);
    }
    st.nav = NAV_CHATS;
    select_conversation(st, wsc, target_id, ch_type, from_search);
}

fn target_speech_blocked(st: KChatState&, target: const u8[:], channel: i32) -> bool {
    return channel == 2 && st.active_ch_type == 2 && target == st.active_target[..] && speech_blocked(st);
}

// Keep the same client UID until final acknowledgement, including messages
// accepted by the socket whose acknowledgement may be lost on disconnect.
fn track_text(st: KChatState&, uid: const u8[:], target: const u8[:], channel: i32,
              content: const u8[:], created: i64) -> bool {
    if uid.len == 0 || uid.len > 128 { return false; }
    for i in st.outbox.len {
        if st.outbox[i].client_uid[..] == uid {
            if st.outbox[i].target_id[..] != target || st.outbox[i].channel != channel ||
               st.outbox[i].msg_content[..] != content { return false; }
            st.outbox[i].retry_at_ms = 0;
            return true;
        }
    }
    if !outbox::can_enqueue(st.outbox.len, content.len, target.len, channel) {
        if st.outbox.len >= outbox::OUTBOX_CAPACITY {
            notify_toast(st, message::tr(st.zh, "Send queue full. Draft kept.", "发送队列已满，草稿已保留"));
        } else {
            notify_toast(st, message::tr(st.zh, "Invalid target or message too long", "收件人无效或消息过长，请检查后重试"));
        }
        return false;
    }
    var item = preferences::OutboxEntry { channel: channel, created_ms: created, .. };
    item.client_uid.append(uid);
    item.target_id.append(target);
    item.msg_type.append(message::MSG_TEXT);
    item.msg_content.append(content);
    st.outbox.push(item);
    st.outbox_dirty = true;
    return true;
}

fn outbox_scope(st: const KChatState&) -> u8[..64] {
    return preferences::outbox_scope(st.session.server_url[..], st.session.org_id[..],
        st.session.app_key[..], st.session.user_id[..]);
}

fn restore_outbox(st: KChatState&, saved: const preferences::SavedOutbox&) -> bool {
    if !st.session.active || st.outbox.len != 0 || saved.scope.len == 0 { return false; }
    let scope = outbox_scope(st);
    if scope[..] != saved.scope[..] { return false; }
    for i in saved.items.len {
        let item = saved.items[i];
        if item.msg_type[..] != message::MSG_TEXT || item.client_uid.len == 0 ||
           !outbox::can_enqueue(i, item.msg_content.len, item.target_id.len, item.channel) { return false; }
        for j in i {
            if saved.items[j].client_uid[..] == item.client_uid[..] { return false; }
        }
    }
    for item in saved.items {
        st.outbox.push(item);
        var row = ChatMessage { conv_target: item.target_id, channel_type: item.channel,
            client_uid: item.client_uid, msg_time: item.created_ms, uncertain: true, is_send: true, .. };
        record_outgoing(st, row, item.target_id[..], item.channel, item.msg_type[..], item.msg_content[..]);
    }
    return true;
}

fn retry_pending(st: KChatState&, wsc: ws_client::WsClient&, now: i64) -> bool {
    if !wsc.connected || !st.ws_connected { return false; }
    for i in st.outbox.len {
        if st.outbox[i].retry_at_ms == 0 || st.outbox[i].retry_at_ms > now { continue; }
        let item = st.outbox[i];
        if target_speech_blocked(st, item.target_id[..], item.channel) {
            st.outbox[i].retry_at_ms = retry::after_ms(now, 30000);
            continue;
        }
        let topic = if item.channel == 2 { "g_msg" } else { "p_msg" };
        if !ws_client::publish(wsc, topic, item.target_id[..], item.msg_type[..], item.msg_content[..], 3, item.client_uid[..]) {
            st.outbox[i].retry_at_ms = retry::after_ms(now, 1000);
            return false;
        }
        st.outbox[i].retry_at_ms = 0;
        for j in st.messages.len {
            if st.messages[j].is_send && st.messages[j].client_uid[..] == item.client_uid[..] {
                st.messages[j].uncertain = false;
                break;
            }
        }
        return true;
    }
    return false;
}

fn publish_message(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32,
                   msg_type: const u8[:], raw_content: const u8[:]) -> bool {
    if target_speech_blocked(st, target_id, ch_type) { return false; }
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
    m.forwarded = st.modal == MODAL_FORWARD;
    set128(m.conv_target, target_id);
    set128(m.client_uid, cuid[..]);
    if st.demo {
        set128(m.msg_id, cuid[..]);
    } else {
        let text = msg_type == message::MSG_TEXT;
        if text && !track_text(st, cuid[..], target_id, ch_type, raw_content, m.msg_time) { return false; }
        if !wsc.connected || !ws_client::publish(wsc, topic, target_id, msg_type, raw_content, 3, cuid[..]) {
            if !text {
                notify_toast(st, message::tr(st.zh, "Not sent. Reconnect with F5.", "未发出，草稿已保留。按 F5 重连"));
                return false;
            }
            m.uncertain = true;
            notify_toast(st, message::tr(st.zh, "Queued offline — will send on reconnect", "已加入离线队列，恢复连接后自动发送"));
        }
    }
    record_outgoing(st, m, target_id, ch_type, msg_type, raw_content);
    return true;
}

fn record_outgoing(st: KChatState&, m: ChatMessage&, target_id: const u8[:], ch_type: i32,
                   msg_type: const u8[:], raw_content: const u8[:]) {
    set128(m.sender_id, st.session.user_id[..]);
    set128(m.sender_name, if st.session.nickname.len > 0 { st.session.nickname[..] } else { st.session.user_id[..] });
    set64(m.msg_type, msg_type);
    set4096(m.raw_content, raw_content);
    var preview: u8[>..] = [];
    message::parse_message_preview(msg_type, raw_content, preview, st.zh);
    let tlen = text_prefix(preview[..], 2048);
    m.text.append(preview[..tlen]);
    if msg_type == message::MSG_FILE || msg_type == message::MSG_IMG {
        var tmp: u8[>..] = [];
        if json_codec::body_str(raw_content, "name", tmp) { set128(m.file_name, tmp[..]); }
        if json_codec::body_str(raw_content, "url", tmp) { set512(m.file_url, tmp[..]); }
        photo_dimensions(m, raw_content);
        m.file_size = json_codec::body_i64(raw_content, "size", 0);
    } else {
        var quote: u8[>..] = [];
        if json_codec::body_str(raw_content, "reply_msg_id", quote) { set128(m.quoted_id, quote[..]); }
        if json_codec::body_str(raw_content, "reply_preview", quote) { set256(m.reply_preview, quote[..]); }
    }
    st.messages.push(m);

    // Update conversation preview
    for i in st.conversations.len {
        if st.conversations[i].target_id[..] == target_id && st.conversations[i].channel_type == ch_type {
            st.conversations[i].latest_id = if m.msg_id.len > 0 { m.msg_id } else { m.client_uid };
            set256(st.conversations[i].preview, preview[..]);
            st.conversations[i].sort_time = m.msg_time;
            break;
        }
    }
    sort_conversations(st);
}

fn cursor_at(st: const KChatState&) -> i64 {
    return if st.draft_cursor < 0 || st.draft_cursor > st.in_composer.len { st.in_composer.len } else { st.draft_cursor };
}

fn draft_range(st: const KChatState&) -> i64, i64 {
    let pos = cursor_at(st);
    let anchor = st.draft_anchor;
    if anchor < 0 || anchor > st.in_composer.len { return pos, pos; }
    if anchor > pos { return pos, anchor; }
    return anchor, pos;
}

fn reset_cursor(st: KChatState&) {
    st.draft_cursor = -1;
    st.draft_anchor = -1;
    st.mention_start = -1;
}

// Apply one edit atomically. An edit through a mention drops that recipient.
// Edits before the token shift its range, preserving other groups' drafts.
fn replace_draft(st: KChatState&, left: i64, right: i64, text: const u8[:]) -> bool {
    let n = st.in_composer.len;
    if left < 0 || right < left || right > n || text.len > 2048 - n + right - left ||
       (left < n && (st.in_composer[left] & 0xc0) == 0x80) ||
       (right < n && (st.in_composer[right] & 0xc0) == 0x80) { return false; }
    let delta = text.len - (right - left);
    if st.active_ch_type == 2 && st.mentions.len > 0 {
        var keep: i64 = 0;
        for i in st.mentions.len {
            var m = st.mentions[i];
            if m.group_id[..] == st.active_target[..] {
                if right <= m.start { m.start += delta; m.end += delta; }
                else if left < m.end { continue; }
                else if left == m.end && right == m.end {
                    if text.len > 0 && text[0] != ' ' && text[0] != '\n' && text[0] != '\t' { continue; }
                } else if left == m.end && right > m.end {
                    if text.len == 0 || (text[0] != ' ' && text[0] != '\n' && text[0] != '\t') { continue; }
                }
            }
            st.mentions[keep] = m;
            keep += 1;
        }
        st.mentions.resize(keep, Mention { .. });
    }
    if right == n {
        st.in_composer.resize(left, 0);
        st.in_composer.append(text);
    } else {
        let old = st.in_composer;
        st.in_composer.resize(left, 0);
        st.in_composer.append(text);
        st.in_composer.append(old[right..]);
    }
    st.draft_cursor = if left + text.len == st.in_composer.len { -1 } else { left + text.len };
    st.draft_anchor = -1;
    return true;
}

// Only explicit member selection associates a recipient with the visible text.
fn insert_mention(st: KChatState&, index: i64, start: i64) -> bool {
    if !st.has_active_conv || st.active_ch_type != 2 || start < 0 || start > st.in_composer.len ||
       index < 0 || index >= st.group_members.len || st.has_editing { return false; }
    let u = st.group_members[index];
    if u.user_id.len == 0 || u.user_id[..] == st.session.user_id[..] { return false; }
    let name = resolve_user_name(st, u.user_id[..], if u.nickname.len > 0 { u.nickname[..] } else { u.user_id[..] }, true);
    let token = str("@", name, " ");
    let left, right = draft_range(st);
    let begin = if start < left { start } else { left };
    if !replace_draft(st, begin, right, token[..]) { return false; }
    st.mentions.push(Mention { start: begin, group_id: st.active_target, user_id: u.user_id, end: begin + token.len - 1 });
    st.mention_start = -1;
    return true;
}

fn trim_group_mentions(st: KChatState&, group_id: const u8[:], length: i64) {
    var keep: i64 = 0;
    for i in st.mentions.len {
        if st.mentions[i].group_id[..] == group_id && st.mentions[i].end > length { continue; }
        if i != keep { st.mentions[keep] = st.mentions[i]; }
        keep += 1;
    }
    st.mentions.resize(keep, Mention { .. });
}

fn trim_mentions(st: KChatState&, length: i64) {
    if st.active_ch_type == 2 { trim_group_mentions(st, st.active_target[..], length); }
}

fn mentions_kind(raw: const u8[:], uid: const u8[:]) -> i32 {
    if uid.len == 0 || find(raw, "mention_") < 0 { return 0; }
    var nodes: json::Node[>..] = [];
    var dec:   u8[>..]         = [];
    let root, err = json::parse(raw, nodes, dec);
    if err.len > 0 || !root { return 0; }
    let ids = json::member(root, "mention_ids");
    if ids {
        var direct = false;
        json::each(ids) { item =>
            let id, ok = json::as_string(item);
            if ok && id == uid { direct = true; }
        };
        if direct { return 2; }
    }
    if json_codec::j_bool(root, "mention_all", false) { return 1; }
    return 0;
}

fn mentions_user(raw: const u8[:], uid: const u8[:]) -> bool {
    return mentions_kind(raw, uid) > 0;
}

fn can_announce(st: const KChatState&) -> bool {
    return st.active_ch_type == 2 && st.group_role >= 1;
}

fn cleanup_group_local_state(st: KChatState&, gid: const u8[:]) {
    if gid.len == 0 { return; }
    var keep: i64 = 0;
    for i in st.groups.len {
        if st.groups[i].group_id[..] == gid { continue; }
        if keep != i { st.groups[keep] = st.groups[i]; }
        keep += 1;
    }
    st.groups.resize(keep, api_client::GroupItem { .. });
    reset_lookup(st);
    keep = 0;
    for i in st.messages.len {
        if st.messages[i].channel_type == 2 && st.messages[i].conv_target[..] == gid { continue; }
        if keep != i { st.messages[keep] = st.messages[i]; }
        keep += 1;
    }
    st.messages.resize(keep, ChatMessage { .. });
    keep = 0;
    for i in st.drafts.len {
        if st.drafts[i].channel == 2 && st.drafts[i].target[..] == gid { continue; }
        if keep != i { st.drafts[keep] = st.drafts[i]; }
        keep += 1;
    }
    if keep != st.drafts.len {
        st.drafts.resize(keep, Draft { .. });
        st.drafts_dirty = true;
    }
    keep = 0;
    for i in st.mentions.len {
        if st.mentions[i].group_id[..] == gid { continue; }
        if keep != i { st.mentions[keep] = st.mentions[i]; }
        keep += 1;
    }
    st.mentions.resize(keep, Mention { .. });
    clear_scroll(st, gid, 2);
    if st.has_active_conv && st.active_ch_type == 2 && st.active_target[..] == gid {
        reset_location(st);
        invalidate_search(st);
        st.group_members.clear();
        st.group_announce.clear();
        st.in_announcement.clear();
        st.top_msg_id.clear();
        st.top_msg_text.clear();
        st.group_role = -1;
        st.group_silent = false;
        st.confirm_leave = false;
        st.confirm_dissolve = false;
        st.confirm_admin.clear();
        st.confirm_kick.clear();
        st.confirm_owner.clear();
        st.editing_group_name = false;
        st.in_group_rename.clear();
    }
}

fn leave_group(st: KChatState&) -> bool {
    if st.active_ch_type != 2 || st.group_role < 0 || st.group_role == 2 { return false; }
    let c = make_api(st);
    var err: u8[>..] = [];
    if !st.demo && !api_client::quit_group(c, st.active_target[..], err) {
        notify_toast(st, err[..]);
        return false;
    }
    let gid = st.active_target;
    cleanup_group_local_state(st, gid[..]);
    return true;
}

fn retry_message(st: KChatState&, wsc: ws_client::WsClient&, idx: i64) -> bool {
    if idx < 0 || idx >= st.messages.len { return false; }
    let m = st.messages[idx];
    if !m.is_send || m.msg_id.len > 0 || (!m.rejected && !m.uncertain) { return false; }
    if in_current_chat(st, m) && speech_blocked(st) { return false; }
    if st.demo {
        st.messages[idx].rejected = false;
        st.messages[idx].uncertain = false;
        set128(st.messages[idx].msg_id, if m.client_uid.len > 0 { m.client_uid[..] } else { "demo-retry" });
        return true;
    }
    if !wsc.connected {
        notify_toast(st, message::tr(st.zh, "Offline. Reconnecting…", "当前离线，正在自动重连…"));
        return false;
    }
    let topic = if m.channel_type == 2 { "g_msg" } else { "p_msg" };
    if m.msg_type[..] == message::MSG_TEXT && !track_text(st, m.client_uid[..], m.conv_target[..],
        m.channel_type, m.raw_content[..], m.msg_time) { return false; }
    if !ws_client::publish(wsc, topic, m.conv_target[..], m.msg_type[..], m.raw_content[..], 3, m.client_uid[..]) {
        if m.msg_type[..] == message::MSG_TEXT {
            st.messages[idx].uncertain = true;
            st.messages[idx].rejected = false;
        }
        notify_toast(st, message::tr(st.zh, "Retry failed", "重发失败，请稍后再试"));
        return false;
    }
    st.messages[idx].rejected = false;
    st.messages[idx].uncertain = false;
    return true;
}

fn send_typing(st: KChatState&, wsc: ws_client::WsClient&) {
    if !st.session.active || st.demo || !wsc.connected || !st.has_active_conv || st.active_target.len == 0 { return; }
    let now = ws_client::mono_ms();
    // Ephemeral typing hints must never queue behind messages on a slow link.
    if now - st.last_typing_sent < 2000 || wsc.tx_active.len > 0 || wsc.tx_next.len > 0 { return; }
    st.last_typing_sent = now;
    var q: u8[>..] = [];
    protocol::enc_typing(st.active_target[..], st.active_ch_type, q);
    let _ = ws_client::query(wsc, "typing", "typing", "", q[..]);
}

fn tick_typing(st: KChatState&) -> bool {
    if st.typing_until <= 0 { return false; }
    if ws_client::now_ms() < st.typing_until { return false; }
    st.typing_until = 0;
    st.typing_target.clear();
    st.typing_sender.clear();
    st.typing_channel = 0;
    return true;
}

fn request_read_detail(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:]) -> bool {
    if !st.has_active_conv || st.active_ch_type != 2 || msg_id.len == 0 { return false; }
    set128(st.read_detail_id, msg_id);
    if st.demo {
        st.read_users.clear();
        st.unread_users.clear();
        for u in st.group_members {
            if u.user_id[..] == st.session.user_id[..] { continue; }
            var up = protocol::UserInfoPb { .. };
            up.user_id.append(u.user_id[..]);
            up.nickname.append(if u.nickname.len > 0 { u.nickname[..] } else { u.user_id[..] });
            if st.read_users.len == 0 { st.read_users.push(up); } else { st.unread_users.push(up); }
        }
        st.read_detail_cnt = st.read_users.len as! i32;
        st.read_detail_mem = (st.read_users.len + st.unread_users.len) as! i32;
        st.modal = MODAL_READ_DETAIL;
        return true;
    }
    if !wsc.connected { return false; }
    var q: u8[>..] = [];
    protocol::enc_qry_read_detail(st.active_target[..], 2, msg_id, q);
    return ws_client::query(wsc, str("readdet:", msg_id), "qry_read_detail", "", q[..]);
}

fn retry_delay_ms(attempts: i32) -> i64
    ensures bounded_retry: result >= 1000 && result <= 30000
    ensures first_retry: attempts > 0 || result == 1000
    ensures capped_retry: attempts < 5 || result == 30000
{
    if attempts <= 0 { return 1000; }
    if attempts == 1 { return 2000; }
    if attempts == 2 { return 4000; }
    if attempts == 3 { return 8000; }
    if attempts == 4 { return 15000; }
    return 30000;
}

// A successful upgrade alone does not mean the network has recovered.
fn stable_connection(now: i64, since: i64) -> bool
    requires valid_times: now >= 0 && since >= 0
    ensures stable: result == (since > 0 && now >= since && now - since >= 30000)
{
    return since > 0 && now >= since && now - since >= 30000;
}

fn schedule_retry(st: KChatState&, now: i64) {
    st.reconnect_next_ms = now + retry_delay_ms(st.reconnect_attempts);
    if st.reconnect_attempts < 5 { st.reconnect_attempts += 1; }
}

fn tick_reconnect(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    let active = st.session.active && !st.demo && !st.ws_connected && !wsc.connected;
    let outcome = ws_client::poll_reconnect(wsc, active);
    if !active || wsc.dial_thread >= 0 { return false; }
    let now = ws_client::mono_ms();
    if outcome == 1 {
        st.ws_last_error.clear();
        return true;
    }
    if wsc.handshaken {
        // The server may still be sending its login acknowledgement.
        if now - wsc.last_ping_ms < 8000 { return false; }
        set128(st.ws_last_error, "connect ack timeout");
        ws_client::disconnect(wsc);
    } else if outcome == 0 {
        if st.reconnect_next_ms == 0 {
            st.reconnect_next_ms = now + 1000;
            return false;
        }
        if now < st.reconnect_next_ms { return false; }
        let dev = str("kchat-k-", st.session.user_id[..]);
        if ws_client::begin_reconnect(wsc, st.session.ws_host[..], st.session.app_key[..], st.session.kchat_token[..], dev[..]) {
            set128(st.ws_status_text, message::tr(st.zh, "Reconnecting…", "正在重连…"));
            return true;
        }
        set128(st.ws_last_error, message::tr(st.zh, "dial start failed", "无法启动拨号"));
    } else if outcome == -1 {
        if wsc.last_dial_err.len > 0 { set128(st.ws_last_error, wsc.last_dial_err[..]); }
        else if st.ws_last_error.len == 0 { set128(st.ws_last_error, message::tr(st.zh, "connect failed", "连接失败")); }
    }
    schedule_retry(st, now);
    set_offline_ws_status(st);
    return true;
}

// A live inbox can reorder between pointer down and confirmation. Freeze the
// picker rows and address them by (channel, target) until this picker closes.
fn prepare_recipients(st: KChatState&) {
    st.recipients.clear();
    for c in st.conversations {
        var row = Recipient { target_id: c.target_id, title: c.title, channel_type: c.channel_type, .. };
        if c.channel_type == 1 {
            let i = friend_index(st, c.target_id[..]);
            if i >= 0 { row.account = st.friends[i].account; }
        }
        st.recipients.push(row);
    }
    for kind in [1, 2] {
        let n = if kind == 1 { st.friends.len } else { st.groups.len };
        for i in n {
            let id = if kind == 1 { st.friends[i].user_id } else { st.groups[i].group_id };
            if id.len == 0 || (kind == 1 && id[..] == st.session.user_id[..]) { continue; }
            var seen = false;
            for c in st.conversations {
                if c.channel_type == kind && c.target_id[..] == id[..] { seen = true; break; }
            }
            if seen { continue; }
            var row = Recipient { target_id: id, channel_type: kind as! i32, .. };
            if kind == 2 { row.title = st.groups[i].group_name; }
            else {
                let friend = st.friends[i];
                row.title = if friend.display_name.len > 0 { friend.display_name } else { friend.nickname };
                row.account = friend.account;
            }
            if row.title.len == 0 { row.title = id; }
            st.recipients.push(row);
        }
    }
}

fn forward_selected(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    if st.fwd_target.len == 0 || st.fwd_id.len == 0 { return false; }
    let target = st.fwd_target;
    for i in st.messages.len {
        let m = st.messages[i];
        if m.msg_id[..] != st.fwd_id[..] || m.is_recalled || m.rejected { continue; }
        var content: u8[>..] = [];
        if m.msg_type[..] == message::MSG_TEXT {
            var original: u8[>..] = [];
            if !json_codec::body_str(m.raw_content[..], "content", original) { original.append(m.text[..]); }
            message::build_text_payload(original[..], false, "", "", false, content);
        } else if m.msg_type[..] == message::MSG_FILE || m.msg_type[..] == message::MSG_IMG {
            let c = make_api(st);
            var bytes: u8[>..] = [];
            if !attachments::download(c, m.msg_id[..], m.file_size, bytes) { return false; }
            var thumb: u8[>..] = [];
            if m.photo_w > 0 && !attachments::download(c, m.msg_id[..], 4 + 4 * m.photo_w * m.photo_h, thumb, true) { thumb.clear(); }
            return publish_attachment(st, wsc, target[..], st.fwd_channel, m.file_name[..], m.msg_type[..] == message::MSG_IMG, bytes[..], thumb[..]);
        }
        if content.len == 0 || content.len > 4096 { return false; }
        return publish_message(st, wsc, target[..], st.fwd_channel, m.msg_type[..], content[..]);
    }
    return false;
}

fn has_mention_token(txt: const u8[:], tok: const u8[:]) -> bool {
    var pos: i64 = 0;
    while pos + tok.len <= txt.len {
        let hit = find(txt[pos..], tok);
        if hit < 0 { return false; }
        let after = pos + hit + tok.len;
        if after == txt.len || txt[after] == ' ' || txt[after] == '\n' || txt[after] == '\t' || txt[after] == '\r' {
            return true;
        }
        pos = after;
    }
    return false;
}

fn edit_allowed(mine: bool, recalled: bool, confirmed: bool, text: bool) -> bool
    ensures eligible: result == (mine && !recalled && confirmed && text)
{
    return mine && !recalled && confirmed && text;
}

fn can_edit_text(m: const ChatMessage&) -> bool {
    return edit_allowed(m.is_send, m.is_recalled, m.msg_id.len > 0, m.msg_type[..] == message::MSG_TEXT);
}

fn begin_text_edit(st: KChatState&, index: i64) -> bool {
    if index < 0 || index >= st.messages.len || !in_current_chat(st, st.messages[index]) ||
       !can_edit_text(st.messages[index]) { return false; }
    if st.has_reply || st.has_editing || st.in_composer.len > 0 || st.pending_edit.len > 0 ||
       draft_attachment_count(st) > 0 {
        notify_toast(st, message::tr(st.zh, "Finish your draft first", "请先处理当前草稿"));
        return false;
    }
    clear_draft_translation(st);
    reset_cursor(st);
    st.has_editing = true;
    st.editing_msg_id = st.messages[index].msg_id;
    st.in_composer = st.messages[index].text;
    st.drafts_dirty = true;
    return true;
}

fn cancel_text_edit(st: KChatState&) {
    if !st.has_editing || st.pending_edit[..] == st.editing_msg_id[..] { return; }
    st.has_editing = false;
    st.editing_msg_id.clear();
    st.in_composer.clear();
    clear_draft_translation(st);
    trim_mentions(st, 0);
    reset_cursor(st);
    st.drafts_dirty = true;
}

// A selected member named "all" must not become a group broadcast.
fn broadcast_token(st: const KChatState&, token: const u8[:]) -> bool {
    if st.active_ch_type != 2 || (st.group_role != 1 && st.group_role != 2) || token.len == 0 { return false; }
    let text = st.in_composer[..];
    var start: i64 = 0;
    while start < text.len {
        let offset = find(text[start..], token);
        if offset < 0 { break; }
        let at = start + offset;
        let end = at + token.len;
        if end == text.len || text[end] == ' ' || text[end] == '\t' || text[end] == '\n' || text[end] == '\r' {
            var selected = false;
            for m in st.mentions {
                if m.group_id[..] == st.active_target[..] && at >= m.start && at < m.end { selected = true; break; }
            }
            if !selected { return true; }
        }
        start = end;
    }
    return false;
}

fn active_mute(flag: bool, until: i64, now: i64) -> bool
    ensures exact: result == (flag && (until == 0 || until > now))
{
    return flag && (until == 0 || now < until);
}

const GROUP_SILENT:  i32 = 1;
const MEMBER_SILENT: i32 = 2;

// Mirror ext_repo::is_group_send_muted for the currently known membership.
// The server decides on publication, including changes not yet delivered here.
fn speech_limit(role: i32, group_muted: bool, allowed: bool, muted: bool) -> i32
    ensures range: result >= 0 && result <= 2
    ensures individual: (result == MEMBER_SILENT) == (role < 2 && muted)
    ensures group_rule: (result == GROUP_SILENT) == (role == 0 && group_muted && !allowed && !muted)
    ensures free: (result == 0) == (role >= 2 || (!muted && (role != 0 || !group_muted || allowed)))
{
    if role >= 2 { return 0; }
    if muted { return MEMBER_SILENT; }
    if role == 0 && group_muted && !allowed { return GROUP_SILENT; }
    return 0;
}

fn current_speech_limit(st: const KChatState&, now: i64) -> i32 {
    if !st.session.active || !st.has_active_conv || st.active_ch_type != 2 || st.session.user_id.len == 0 { return 0; }
    for i in st.group_members.len {
        if st.group_members[i].user_id[..] != st.session.user_id[..] { continue; }
        let u = st.group_members[i];
        return speech_limit(st.group_role, st.group_silent, u.is_allow, active_mute(u.is_mute, u.mute_until, now));
    }
    return speech_limit(st.group_role, st.group_silent, false, false);
}

fn speech_label(limit: i32, zh: bool) -> const u8[:] {
    if limit == MEMBER_SILENT { return message::tr(zh, "You are muted in this group", "你已被禁言"); }
    if limit == GROUP_SILENT { return message::tr(zh, "Group is muted", "全员禁言中"); }
    return "";
}

fn speech_blocked(st: KChatState&) -> bool {
    let limit = current_speech_limit(st, ws_client::now_ms());
    if limit == 0 { return false; }
    notify_toast(st, speech_label(limit, st.zh));
    return true;
}

fn send_composer(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    if !st.session.active || !st.has_active_conv { return false; }
    if speech_blocked(st) { return false; }
    let txt = trim(st.in_composer[..]);
    let with_files = !st.has_editing && draft_attachment_count(st) > 0;
    if txt.len == 0 && !with_files { return false; }
    if with_files && draft_attachment_busy(st) { return false; }

    var payload: u8[>..] = [];
    let mention_all = broadcast_token(st, "@所有人") || broadcast_token(st, "@all") || broadcast_token(st, "@All");
    if st.has_editing {
        var original: i64 = -1;
        for i in st.messages.len {
            if st.messages[i].msg_id[..] == st.editing_msg_id[..] && in_current_chat(st, st.messages[i]) && can_edit_text(st.messages[i]) {
                original = i;
                break;
            }
        }
        if original < 0 {
            notify_toast(st, message::tr(st.zh, "Original message unavailable", "原消息不可用，请先加载原消息"));
            return false;
        }
        let m = st.messages[original];
        message::build_text_payload(txt, m.quoted_id.len > 0, m.quoted_id[..], m.reply_preview[..], mention_all, payload);
    } else {
        message::build_text_payload(txt, st.has_reply, st.reply_msg_id[..], st.reply_preview[..], mention_all, payload);
    }

    if st.active_ch_type == 2 && !mention_all && find(txt, "@") >= 0 {
        var ids: u8[>..] = [];
        for i in st.mentions.len {
            let item = st.mentions[i];
            if item.group_id[..] != st.active_target[..] || !valid_mention_span(st.in_composer[..], item.start, item.end) { continue; }
            var duplicate = false;
            for j in i {
                if st.mentions[j].group_id[..] == item.group_id[..] && st.mentions[j].user_id[..] == item.user_id[..] {
                    duplicate = true;
                    break;
                }
            }
            if duplicate { continue; }
            if ids.len > 0 { ids.push(','); }
            json::format_string(ids, item.user_id[..]);
        }
        if ids.len > 0 {
            payload.resize(payload.len - 1, 0);
            payload.append(",\"mention_ids\":[");
            payload.append(ids[..]);
            payload.append("]}");
        }
    }
    if payload.len > 4096 {
        notify_toast(st, message::tr(st.zh, "Message too long", "消息过长，请分段发送"));
        return false;
    }
    if with_files {
        if txt.len == 0 { payload.clear(); }
        return start_draft_attachments(st, wsc, payload[..]);
    }
    if st.has_editing && st.editing_msg_id.len > 0 {
        var q: u8[>..] = [];
        protocol::enc_modify_msg(st.editing_msg_id[..], message::MSG_TEXT, payload[..], q);
        if !st.demo {
            if st.pending_edit.len > 0 { return false; }
            if !ws_client::query(wsc, "modify_msg", "modify_msg", "", q[..]) {
                notify_toast(st, message::tr(st.zh, "Edit not sent", "编辑未提交"));
                return false;
            }
            st.pending_edit = st.editing_msg_id;
            st.edit_snapshot = st.in_composer;
            return true;
        }
        for i in st.messages.len {
            if st.messages[i].msg_id[..] == st.editing_msg_id[..] {
                st.messages[i].text.clear();
                let tl = text_prefix(txt, 2048);
                st.messages[i].text.append(txt[..tl]);
                set4096(st.messages[i].raw_content, payload[..]);
                st.messages[i].is_edited = true;
                if st.top_msg_id[..] == st.editing_msg_id[..] { set256(st.top_msg_text, txt); }
            }
        }
        st.has_editing = false;
        st.editing_msg_id.clear();
        trim_mentions(st, 0);
        reset_cursor(st);
        st.in_composer.clear();
        clear_draft_for(st, st.active_target[..], st.active_ch_type);
        st.drafts_dirty = true;
        notify_toast(st, message::tr(st.zh, "Message edited", "消息已编辑"));
        return true;
    }

    let ok = publish_message(st, wsc, st.active_target[..], st.active_ch_type, message::MSG_TEXT, payload[..]);
    if !ok { return false; }
    st.has_reply = false;
    st.reply_msg_id.clear();
    st.reply_preview.clear();
    trim_mentions(st, 0);
    reset_cursor(st);
    st.in_composer.clear();
    clear_draft_for(st, st.active_target[..], st.active_ch_type);
    clear_draft_translation(st);
    st.drafts_dirty = true;
    return ok;
}

fn removal_allowed(active: bool, same: bool, idle: bool, channel: i32, size: i64) -> bool
    ensures exact: result == (active && same && idle && (channel == 1 || channel == 2) && size > 0 && size <= 128)
{
    return active && same && idle && (channel == 1 || channel == 2) && size > 0 && size <= 128;
}

fn removal_expired(start: i64, now: i64) -> bool
    ensures exact: result == (start >= 0 && now >= start && now - start >= 15000)
{
    return start >= 0 && now >= start && now - start >= 15000;
}

fn removal_confirmed(code: i32, committed: bool, same_owner: bool, unchanged: bool) -> bool
    ensures exact: result == (code == 0 && committed && same_owner && unchanged)
{
    return code == 0 && committed && same_owner && unchanged;
}

fn removal_snapshot(st: const KChatState&, index: i64) -> Removal {
    if index < 0 || index >= st.conversations.len { return Removal { .. }; }
    let c = st.conversations[index];
    return Removal { owner: st.session.user_id, target: c.target_id, channel: c.channel_type,
        latest: c.latest_id, sort_time: c.sort_time, .. };
}

fn removal_index(st: const KChatState&, item: const Removal&) -> i64 {
    if !st.session.active || item.owner.len == 0 || st.session.user_id[..] != item.owner[..] { return -1; }
    for i in st.conversations.len {
        let c = st.conversations[i];
        if c.target_id[..] == item.target[..] && c.channel_type == item.channel &&
           c.latest_id[..] == item.latest[..] && c.sort_time == item.sort_time { return i; }
    }
    return -1;
}

// Hiding a chat does not erase messages, outbox items, or unsent drafts.
fn finish_removal(st: KChatState&, code: i32, committed: bool) {
    let item = st.removal;
    st.removal = Removal { .. };
    let i = removal_index(st, item);
    let same = st.session.active && item.owner.len > 0 && item.owner[..] == st.session.user_id[..];
    if !same { return; }
    if !removal_confirmed(code, committed, same, i >= 0) {
        notify_toast(st, message::tr(st.zh, "Removal unconfirmed. Check the chat list.", "未能确认删除，请核对会话列表"));
        return;
    }
    for j in i + 1..st.conversations.len { st.conversations[j - 1] = st.conversations[j]; }
    st.conversations.pop();
    clear_scroll(st, item.target[..], item.channel);
    notify_toast(st, message::tr(st.zh, "Chat removed", "已删除会话"));
}

fn request_removal(st: KChatState&, wsc: ws_client::WsClient&, item: const Removal&) -> bool {
    if !removal_allowed(st.session.active, removal_index(st, item) >= 0, st.removal.target.len == 0, item.channel, item.target.len) {
        notify_toast(st, message::tr(st.zh, "Chat changed. Try again.", "会话已变化，请重新操作"));
        return false;
    }
    if st.demo {
        st.removal = item;
        finish_removal(st, 0, true);
        return true;
    }
    if !st.ws_connected || !wsc.connected || st.removal_seq == 9223372036854775807 {
        notify_toast(st, message::tr(st.zh, "Offline. Try again when connected.", "连接已断开，请重连后再试"));
        return false;
    }
    st.removal_seq += 1;
    let tag = str("remove_chat:", st.removal_seq);
    var q: u8[>..] = [];
    protocol::enc_remove_chat(item.target[..], item.channel, item.latest[..], item.sort_time, q);
    if !ws_client::query(wsc, tag, "del_convers", "", q[..]) {
        notify_toast(st, message::tr(st.zh, "Could not remove chat", "删除会话失败"));
        return false;
    }
    st.removal = item;
    set128(st.removal.tag, tag);
    st.removal.started = ws_client::mono_ms();
    return true;
}

fn finish_clear(st: KChatState&, success: bool) {
    if st.clear_target.len == 0 { return; }
    let tid = st.clear_target;
    let ch = st.clear_channel;
    st.clear_target.clear();
    if !success { notify_toast(st, message::tr(st.zh, "Clear failed", "清空失败")); return; }
    reset_lookup(st);
    var keep: i64 = 0;
    for i in st.messages.len {
        if st.messages[i].conv_target[..] == tid[..] && st.messages[i].channel_type == ch &&
           (st.demo || st.messages[i].msg_id.len > 0) { continue; }
        if keep != i { st.messages[keep] = st.messages[i]; }
        keep += 1;
    }
    st.messages.resize(keep, ChatMessage { .. });
    for i in st.conversations.len {
        if st.conversations[i].target_id[..] == tid[..] && st.conversations[i].channel_type == ch {
            st.conversations[i].latest_id.clear();
            st.conversations[i].preview.clear();
            st.conversations[i].mentioned = false;
            st.conversations[i].unread_count = 0;
            st.conversations[i].unread_tag = false;
        }
    }
    for i in st.drafts.len {
        if st.drafts[i].target[..] == tid[..] && st.drafts[i].channel == ch {
            st.drafts[i].reply_id.clear();
            st.drafts[i].preview.clear();
            st.drafts[i].edit_id.clear();
            st.drafts[i].replying = false;
        }
    }
    if st.active_target[..] == tid[..] && st.active_ch_type == ch {
        reset_location(st);
        invalidate_search(st);
        st.view_epoch += 1;
        st.history_busy = false;
        st.history_before = 0;
        st.history_watermark = 0;
        st.unread_divider_count = 0;
        st.top_msg_id.clear();
        st.top_msg_text.clear();
        st.message_menu.clear();
        st.has_reply = false;
        st.reply_msg_id.clear();
        st.reply_preview.clear();
        st.has_editing = false;
        st.editing_msg_id.clear();
    }
    notify_toast(st, message::tr(st.zh, "History cleared", "已清空聊天记录"));
}

fn request_clear(st: KChatState&, wsc: ws_client::WsClient&) {
    if st.clear_target.len > 0 || !st.has_active_conv { return; }
    if !st.confirm_clear { st.confirm_clear = true; return; }
    st.confirm_clear = false;
    st.clear_target = st.active_target;
    st.clear_channel = st.active_ch_type;
    if st.demo { finish_clear(st, true); return; }
    var q: u8[>..] = [];
    protocol::enc_clean_hismsg(st.active_target[..], st.active_ch_type, q);
    if !ws_client::query(wsc, "clean_his", "clean_hismsg", "", q[..]) { finish_clear(st, false); }
}

fn recall_message(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:]) {
    if msg_id.len == 0 { return; }
    var q: u8[>..] = [];
    protocol::enc_recall_msg(msg_id, q);
    if !st.demo {
        if !ws_client::query(wsc, "recall", "recall_msg", "", q[..]) {
            notify_toast(st, message::tr(st.zh, "Recall not sent", "撤回未提交"));
        }
        return;
    }
    if st.located[..] == msg_id { reset_location(st); }
    for i in st.messages.len {
        if st.messages[i].msg_id[..] == msg_id { st.messages[i].is_recalled = true; }
    }
    notify_toast(st, message::tr(st.zh, "Message recalled", "消息已撤回"));
}

fn delete_message(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:]) {
    if msg_id.len == 0 { return; }
    var q: u8[>..] = [];
    protocol::enc_del_msg(msg_id, q);
    if !st.demo {
        if st.pending_delete.len > 0 { return; }
        if !ws_client::query(wsc, "del_msg", "del_msg", "", q[..]) {
            notify_toast(st, message::tr(st.zh, "Delete not sent", "删除未提交"));
            return;
        }
        set128(st.pending_delete, msg_id);
        return;
    }
    remove_message(st, msg_id);
}

fn remove_message(st: KChatState&, msg_id: const u8[:]) {
    reset_lookup(st);
    if st.located[..] == msg_id || st.seek_id[..] == msg_id { reset_location(st); }
    if st.return_results || st.search_hits.len > 0 { invalidate_search(st); }
    if st.top_msg_id[..] == msg_id { st.top_msg_id.clear(); st.top_msg_text.clear(); }
    var dst: i64 = 0;
    for i in st.messages.len {
        if st.messages[i].msg_id[..] != msg_id {
            if dst != i { st.messages[dst] = st.messages[i]; }
            dst += 1;
        }
    }
    st.messages.resize(dst, ChatMessage { .. });
    for i in st.conversations.len {
        if st.conversations[i].latest_id[..] == msg_id {
            st.conversations[i].latest_id.clear();
            st.conversations[i].preview.clear();
        }
    }
    notify_toast(st, message::tr(st.zh, "Message deleted", "消息已删除"));
}

fn toggle_reaction(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:], emoji: const u8[:]) {
    if msg_id.len == 0 || emoji.len == 0 || emoji.len > 64 { return; }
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
        if !st.demo && !ws_client::query(wsc, "del_ext", "del_msg_exset", "", q[..]) {
            notify_toast(st, message::tr(st.zh, "Reaction not sent", "回应未发送"));
            return;
        }
        let last = st.reactions.len - 1;
        if found != last { st.reactions[found] = st.reactions[last]; }
        st.reactions.resize(last, ReactionEntry { .. });
    } else {
        if !st.demo && !ws_client::query(wsc, "set_ext", "msg_exset", "", q[..]) {
            notify_toast(st, message::tr(st.zh, "Reaction not sent", "回应未发送"));
            return;
        }
        var r = ReactionEntry { .. };
        set128(r.msg_id, msg_id);
        let el = text_prefix(emoji[..], 64);
        r.emoji.append(emoji[..el]);
        set128(r.user_id, uid);
        st.reactions.push(r);
    }
}

fn may_pin(channel: i32, role: i32, confirmed: bool, recalled: bool) -> bool
    ensures permission: result == (confirmed && !recalled && (channel == 1 || (channel == 2 && role >= 1)))
{
    return confirmed && !recalled && (channel == 1 || (channel == 2 && role >= 1));
}

fn pin_message(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:], preview: const u8[:]) {
    if !st.has_active_conv || msg_id.len == 0 { return; }
    if !may_pin(st.active_ch_type, st.group_role, true, false) {
        notify_toast(st, message::tr(st.zh, "Only admins can pin messages", "仅群主或管理员可置顶消息"));
        return;
    }
    var q: u8[>..] = [];
    protocol::enc_top_msg(st.active_target[..], st.active_ch_type, msg_id, q);
    if !st.demo && !ws_client::query(wsc, "set_top", "set_top_msg", "", q[..]) {
        notify_toast(st, message::tr(st.zh, "Could not pin message", "置顶消息失败"));
        return;
    }
    set128(st.top_msg_id, msg_id);
    set256(st.top_msg_text, preview);
    notify_toast(st, message::tr(st.zh, "Pinned to conversation", "已置顶该消息"));
}

fn unpin_message(st: KChatState&, wsc: ws_client::WsClient&) {
    if !st.has_active_conv || st.top_msg_id.len == 0 { return; }
    var q: u8[>..] = [];
    if !may_pin(st.active_ch_type, st.group_role, true, false) { return; }
    protocol::enc_top_msg(st.active_target[..], st.active_ch_type, st.top_msg_id[..], q);
    if !st.demo && !ws_client::query(wsc, "del_top", "del_top_msg", "", q[..]) {
        notify_toast(st, message::tr(st.zh, "Could not unpin message", "取消置顶失败"));
        return;
    }
    st.top_msg_id.clear();
    st.top_msg_text.clear();
    notify_toast(st, message::tr(st.zh, "Message unpinned", "已取消置顶"));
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
            return c.undisturb;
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

fn favorite_index(st: const KChatState&, mid: const u8[:]) -> i64 {
    for i in st.favorites.len { if st.favorites[i].msg.msg_id[..] == mid { return i; } }
    return -1;
}

fn favorite_message(st: KChatState&, wsc: ws_client::WsClient&, msg_id: const u8[:]) {
    if msg_id.len == 0 { return; }
    let index = favorite_index(st, msg_id);
    var q: u8[>..] = [];
    protocol::enc_favorite_msg(msg_id, q);
    if !st.demo && !ws_client::query(wsc, if index < 0 { "add_fav" } else { "del_fav" },
        if index < 0 { "add_favorite_msgs" } else { "del_favorite_msgs" }, "", q[..]) {
        notify_toast(st, message::tr(st.zh, "Could not update favorites", "收藏更新失败"));
        return;
    }
    if index >= 0 {
        for i in index + 1..st.favorites.len { st.favorites[i - 1] = st.favorites[i]; }
        st.favorites.resize(st.favorites.len - 1, protocol::FavoriteMsgPb { .. });
        notify_toast(st, message::tr(st.zh, "Removed from favorites", "已取消收藏"));
        return;
    }
    for m in st.messages {
        if m.msg_id[..] == msg_id {
            var fav = protocol::FavoriteMsgPb { created_time: ws_client::now_ms(), .. };
            set128(fav.msg.msg_id, m.msg_id[..]);
            set128(fav.msg.sender_id, m.sender_id[..]);
            set128(fav.msg.sender_name, if m.sender_name.len > 0 { m.sender_name[..] } else { m.sender_id[..] });
            set128(fav.msg.target_id, m.conv_target[..]);
            fav.msg.channel_type = m.channel_type;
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
    notify_toast(st, message::tr(st.zh, "Saved to Favorites", "已收藏消息"));
}

fn menu_conversation(st: const KChatState&) -> i64 {
    if st.menu_target.len == 0 { return -1; }
    for i in st.conversations.len {
        if st.conversations[i].channel_type == st.menu_channel && st.conversations[i].target_id[..] == st.menu_target[..] { return i; }
    }
    return -1;
}

fn toggle_unread(st: KChatState&, wsc: ws_client::WsClient&, i: i64) {
    if i < 0 || i >= st.conversations.len { return; }
    let c = st.conversations[i];
    let mark = c.unread_count == 0 && !c.unread_tag;
    var q: u8[>..] = [];
    if mark { protocol::enc_mark_unread(c.target_id[..], c.channel_type, q); }
    else { protocol::enc_conver_action(c.target_id[..], c.channel_type, false, false, q); }
    let topic = if mark { "mark_unread" } else { "clear_unread" };
    if !st.demo && !ws_client::query(wsc, topic, topic, "", q[..]) {
        notify_toast(st, message::tr(st.zh, "Could not update unread status", "未读状态更新失败"));
        return;
    }
    st.conversations[i].unread_tag = mark;
    if !mark {
        st.conversations[i].unread_count = 0;
        st.conversations[i].mentioned = false;
    }
}

fn toggle_conv_top(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32) {
    for i in st.conversations.len {
        if st.conversations[i].target_id[..] == target_id && st.conversations[i].channel_type == ch_type {
            let enabled = !st.conversations[i].is_top;
            var q: u8[>..] = [];
            protocol::enc_conver_action(target_id, ch_type, true, enabled, q);
            if !st.demo && !ws_client::query(wsc, "top_convers", "top_convers", "", q[..]) {
                notify_toast(st, message::tr(st.zh, "Could not update chat", "会话设置更新失败"));
                return;
            }
            st.conversations[i].is_top = enabled;
            sort_conversations(st);
            return;
        }
    }
}

fn toggle_conv_mute(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32) {
    for i in st.conversations.len {
        if st.conversations[i].target_id[..] == target_id && st.conversations[i].channel_type == ch_type {
            let enabled = !st.conversations[i].undisturb;
            var q: u8[>..] = [];
            protocol::enc_undisturb(target_id, ch_type, enabled, q);
            if !st.demo && !ws_client::query(wsc, "undisturb", "undisturb_convers", "", q[..]) {
                notify_toast(st, message::tr(st.zh, "Could not update chat", "会话设置更新失败"));
                return;
            }
            st.conversations[i].undisturb = enabled;
            return;
        }
    }
}

// ---- WS Event Ingestion ----

fn handle_query_ack(st: KChatState&, wsc: ws_client::WsClient&, tag: const u8[:], code: i32, data: const u8[:]) {
    if starts_with(tag, "remove_chat:") {
        if st.removal.tag[..] != tag || st.removal.target.len == 0 { return; }
        // Older servers return an empty response even on a failed write. Reconcile from the list.
        finish_removal(st, code, data == "\x08\x01");
        var q: u8[>..] = [];
        protocol::enc_qry_convers(100, q);
        let _ = ws_client::query(wsc, "qry_convers", "qry_convers", "", q[..]);
        return;
    }
    if starts_with(tag, "lookup:") { accept_lookup(st, tag, code, data); return; }
    if starts_with(tag, "mention:") { accept_mention_page(st, tag, code, data); return; }
    if starts_with(tag, "search:") { accept_search(st, tag, code, data); return; }
    if starts_with(tag, "media:") {
        let _ = media_queue::receive(st.media_requests, st.media_bytes, tag, code, data);
        return;
    }
    if tag == "modify_msg" && st.pending_edit.len > 0 {
        if code == 0 {
            if st.editing_msg_id[..] == st.pending_edit[..] && st.in_composer[..] == st.edit_snapshot[..] {
                trim_mentions(st, 0);
                reset_cursor(st);
                st.in_composer.clear();
                st.has_editing = false;
                st.editing_msg_id.clear();
                st.drafts_dirty = true;
            }
            for i in st.drafts.len {
                if st.drafts[i].edit_id[..] == st.pending_edit[..] && st.drafts[i].text[..] == st.edit_snapshot[..] {
                    st.drafts[i].text.clear();
                    st.drafts[i].edit_id.clear();
                    st.drafts_dirty = true;
                }
            }
            notify_toast(st, message::tr(st.zh, "Message edited", "消息已编辑"));
        }
        st.pending_edit.clear();
        st.edit_snapshot.clear();
    }
    if tag == "del_msg" && st.pending_delete.len > 0 {
        let mid = st.pending_delete;
        st.pending_delete.clear();
        if code == 0 { remove_message(st, mid[..]); }
    }
    if tag == "clean_his" { finish_clear(st, code == 0); return; }
    let recent = tag == str("recent:", st.view_epoch);
    let preview = tag == str("unread:", st.view_epoch);
    let older = preview || tag == str("older:", st.view_epoch);
    if recent || older {
        if !st.has_active_conv || !st.history_busy { return; }
        st.history_busy = false;
        if code != 0 { stop_mention_seek(st, false); st.seek_id.clear(); notify_toast(st, message::tr(st.zh, "History unavailable", "历史消息加载失败")); return; }
        accept_history(st, wsc, data, older, preview);
        if st.seek_id.len > 0 { continue_location(st, wsc); }
        return;
    }
    if tag == "add_fav" || tag == "del_fav" {
        var q: u8[>..] = [];
        protocol::enc_qry_favorites(50, q);
        let _ = ws_client::query(wsc, "qry_favs", "qry_favorite_msgs", "", q[..]);
    }
    if code != 0 {
        if tag == "mark_unread" || tag == "clear_unread" || tag == "top_convers" || tag == "undisturb" {
            var q: u8[>..] = [];
            protocol::enc_qry_convers(50, q);
            let _ = ws_client::query(wsc, "qry_convers", "qry_convers", "", q[..]);
        }
        notify_toast(st, str(message::tr(st.zh, "Request failed ", "请求失败 "), code));
        return;
    }
    if tag == "qry_convers" {
        var list: protocol::ConversationPb[>..] = [];
        protocol::decode_conversations_list(data, list);
        st.conversations.clear();
        for c in list {
            var ci = ConversationItem {
                channel_type: c.channel_type,
                latest_id:    c.latest_id,
                sort_time:    c.sort_time,
                unread_count: c.unread_count,
                read_seq:     c.read_seq,
                is_top:       c.is_top,
                undisturb:    c.undisturb,
                unread_tag:   c.unread_tag,
                mention_type: c.mention_type,
                member_count: c.member_count,
                is_mute:      c.is_mute,
                ..
            };
            set128(ci.target_id, c.target_id[..]);
            if viewing_latest(st) && c.target_id[..] == st.active_target[..] && c.channel_type == st.active_ch_type {
                ci.unread_count = 0;
                ci.mention_type = 0;
            }
            set128(ci.title, c.title[..]);
            if ci.channel_type == 1 {
                let idx = friend_index(st, ci.target_id[..]);
                if idx >= 0 && st.friends[idx].display_name.len > 0 { ci.title = st.friends[idx].display_name; }
            }
            var prev: u8[>..] = [];
            message::parse_message_preview(c.latest_type[..], c.latest_content[..], prev, st.zh);
            var had_mtype: i32 = 0;
            for old_c in st.conversations {
                if old_c.target_id[..] == ci.target_id[..] && old_c.channel_type == ci.channel_type {
                    had_mtype = old_c.mention_type;
                    break;
                }
            }
            if ci.channel_type == 2 && ci.unread_count > 0 {
                let lk = mentions_kind(c.latest_content[..], st.session.user_id[..]);
                if lk > ci.mention_type { ci.mention_type = lk; }
                if had_mtype > ci.mention_type { ci.mention_type = had_mtype; }
            } else {
                ci.mention_type = 0;
            }
            ci.mentioned = ci.mention_type > 0;
            set256(ci.preview, prev[..]);
            st.conversations.push(ci);
        }
        sort_conversations(st);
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
                let el = text_prefix(it.key[..], 64);
                r.emoji.append(it.key[..el]);
                set128(r.user_id, it.user_id[..]);
                set128(r.nickname, if it.nickname.len > 0 { it.nickname[..] } else { it.user_id[..] });
                st.reactions.push(r);
            }
        }
    } else if tag == "qry_favs" {
        protocol::decode_favorite_msgs(data, st.favorites);
    } else if st.has_active_conv && tag == str("top:", st.view_epoch) {
        var top_dm = protocol::DownMsgPb { .. };
        if protocol::decode_top_msg(data, top_dm) {
            var prev: u8[>..] = [];
            message::parse_message_preview(top_dm.msg_type[..], top_dm.msg_content[..], prev, st.zh);
            st.top_msg_id = top_dm.msg_id;
            set256(st.top_msg_text, prev[..]);
        } else {
            st.top_msg_id.clear();
            st.top_msg_text.clear();
        }
    } else if tag == "sync_msgs" {
        var synced: protocol::DownMsgPb[>..] = [];
        var max_t:  i64                      = 0;
        var is_fin = true;
        protocol::decode_sync_msgs_resp(data, synced, max_t, is_fin);
        let prev_sync = st.last_sync_ms;
        for dm in synced {
            var cm = ChatMessage { .. };
            down_msg_to_chat(dm, st.session.user_id[..], cm, st.zh);
            if cm.msg_time > st.last_sync_ms { st.last_sync_ms = cm.msg_time; }
            var found = false;
            for i in st.messages.len {
                if same_message(st.messages[i], cm) { st.messages[i] = cm; found = true; break; }
            }
            if !found { st.messages.push(cm); }
            if cm.is_recalled && cm.msg_id[..] == st.top_msg_id[..] {
                st.top_msg_id.clear();
                st.top_msg_text.clear();
            }
        }
        if max_t > st.last_sync_ms { st.last_sync_ms = max_t; }
        if !is_fin && synced.len > 0 && st.last_sync_ms > prev_sync {
            var sq: u8[>..] = [];
            protocol::enc_sync_msgs(st.last_sync_ms, sq);
            let _ = ws_client::query(wsc, "sync_msgs", "sync_msgs", "", sq[..]);
        }
    } else if tag == "qry_merged" {
        var items: protocol::DownMsgPb[>..] = [];
        protocol::decode_down_msgs_list(data, items);
        st.merged_msgs.clear();
        for dm in items {
            var cm = ChatMessage { .. };
            down_msg_to_chat(dm, st.session.user_id[..], cm, st.zh);
            st.merged_msgs.push(cm);
        }
        st.modal = MODAL_MERGED;
    } else if starts_with(tag, "readdet:") {
        if tag[8..] != st.read_detail_id[..] { return; }
        var rd = protocol::ReadDetailPb { .. };
        protocol::decode_read_detail(data, rd);
        st.read_detail_cnt = rd.read_count;
        st.read_detail_mem = rd.member_count;
        st.read_users.clear();
        for u in rd.read_users { st.read_users.push(u); }
        st.unread_users.clear();
        for u in rd.unread_users { st.unread_users.push(u); }
        st.modal = MODAL_READ_DETAIL;
    }
}

// The gateway emits a numeric flag. Retain the current state on an
// invalid value, and accept the old extra field only when flag is absent.
fn synced_switch(current: bool, flag: i64) -> bool
    ensures enabled: flag != 1 || result
    ensures disabled: flag != 0 || !result
    ensures malformed: flag == 0 || flag == 1 || result == current
{
    if flag == 1 { return true; }
    if flag == 0 { return false; }
    return current;
}

fn handle_ws_event(st: KChatState&, wsc: ws_client::WsClient&, ev: const ws_client::WsEvent&) {
    if ev.kind == ws_client::EV_CONNECTED {
        if st.lookup_term.len > 0 { reset_lookup(st); }
        let was_reconnect = st.session.ws_session_id.len > 0;
        if was_reconnect { let _ = refresh_contacts(st); }
        st.ws_connected = true;
        st.connected_since_ms = ws_client::mono_ms();
        st.reconnect_next_ms = 0;
        st.ws_last_error.clear();
        set128(st.ws_status_text, message::tr(st.zh, "Connected", "已连接"));
        set128(st.session.ws_session_id, ev.session[..]);
        refresh_ws_bootstrap(st, wsc);
        if was_reconnect && st.last_sync_ms > 0 {
            var sq: u8[>..] = [];
            protocol::enc_sync_msgs(st.last_sync_ms, sq);
            let _ = ws_client::query(wsc, "sync_msgs", "sync_msgs", "", sq[..]);
        }
        // Auto-retry any uncertain messages from before disconnect using idempotent client_uid
        for i in st.messages.len {
            if st.messages[i].is_send && st.messages[i].msg_id.len == 0 && st.messages[i].uncertain && !st.messages[i].rejected {
                let _ = retry_message(st, wsc, i);
            }
        }
        // A history refresh may already contain the message. Obtain its
        // acknowledgement again so a stale disk record is removed as well.
        for oi in st.outbox.len {
            let oe = st.outbox[oi];
            var in_msgs = false;
            for m in st.messages {
                if m.is_send && m.msg_id.len == 0 && m.client_uid[..] == oe.client_uid[..] { in_msgs = true; break; }
            }
            if !in_msgs && oe.client_uid.len > 0 && oe.target_id.len > 0 {
                let topic = if oe.channel == 2 { "g_msg" } else { "p_msg" };
                if ws_client::publish(wsc, topic, oe.target_id[..], oe.msg_type[..], oe.msg_content[..], 3, oe.client_uid[..]) {
                    st.outbox[oi].retry_at_ms = 0;
                }
            }
        }
        // Reconnect refreshes the active conversation even while another tab is
        // visible. viewing_latest() defers read receipts until the chat is visible.
        if st.has_active_conv {
            load_conversation_details(st, wsc, st.active_target[..], st.active_ch_type);
        }
    } else if ev.kind == ws_client::EV_DISCONNECTED {
        if st.removal.target.len > 0 { finish_removal(st, 1, false); }
        st.media_requests.clear();
        st.media_bytes.clear();
        if st.draft_upload_id != 0 { fail_draft_upload(st); }
        for i in st.draft_attachments.len {
            if st.draft_attachments[i].sending {
                st.draft_attachments[i].sending = false;
                st.draft_attachments[i].failed = true;
                st.draft_attachments[i].caption.clear();
                st.draft_attachments[i].draft.clear();
            }
        }
        if st.lookup_term.len > 0 { reset_lookup(st); }
        let lost_at = ws_client::mono_ms();
        if st.ws_connected && stable_connection(lost_at, st.connected_since_ms) { st.reconnect_attempts = 0; }
        st.connected_since_ms = 0;
        st.ws_connected = false;
        st.ws_rtt_ms = 0;
        schedule_retry(st, lost_at);
        invalidate_search(st);
        st.pending_edit.clear();
        st.pending_delete.clear();
        st.edit_snapshot.clear();
        st.clear_target.clear();
        st.confirm_clear = false;
        st.history_busy = false;
        stop_mention_seek(st, false);
        st.seek_id.clear();
        for i in st.messages.len {
            if st.messages[i].is_send && st.messages[i].msg_id.len == 0 && !st.messages[i].rejected {
                st.messages[i].uncertain = true;
            }
        }
        var s: u8[>..] = [];
        s.append(message::tr(st.zh, "Disconnected: ", "已断开: "));
        s.append(ev.reason[..]);
        set128(st.ws_status_text, s[..]);
        if ev.reason.len > 0 { set128(st.ws_last_error, ev.reason[..]); }
    } else if ev.kind == ws_client::EV_ONLINE_STATUS {
        set_user_online(st, ev.user_id[..], ev.online);
    } else if ev.kind == ws_client::EV_PUBLISH_ACK || ev.kind == ws_client::EV_TEXT_TIMEOUT {
        if ev.client_uid.len == 0 { return; }
        let timed_out = ev.kind == ws_client::EV_TEXT_TIMEOUT;
        if !timed_out && st.draft_publish_uid[..] == ev.client_uid[..] {
            accept_draft_ack(st, wsc, ev);
            return;
        }
        if timed_out || outbox::requires_retry(ev.code, ev.msg_id.len > 0) {
            for i in st.outbox.len {
                if st.outbox[i].client_uid[..] != ev.client_uid[..] { continue; }
                let delay = retry::retry_delay_ms(st.outbox[i].retry_delay_ms);
                st.outbox[i].retry_delay_ms = delay;
                st.outbox[i].retry_at_ms = retry::after_ms(ws_client::mono_ms(), delay);
                for j in st.messages.len {
                    if st.messages[j].is_send && st.messages[j].client_uid[..] == ev.client_uid[..] && st.messages[j].msg_id.len == 0 {
                        st.messages[j].uncertain = true;
                    }
                }
                if delay == 1000 {
                    notify_toast(st, message::tr(st.zh, "Delivery unconfirmed. Retrying…", "发送尚未确认，将自动重试"));
                }
                return;
            }
            if timed_out { return; }
        }
        var okeep: i64 = 0;
        for oi in st.outbox.len {
            if st.outbox[oi].client_uid[..] == ev.client_uid[..] {
                st.outbox_dirty = true;
                continue;
            }
            if okeep != oi { st.outbox[okeep] = st.outbox[oi]; }
            okeep += 1;
        }
        if okeep != st.outbox.len { st.outbox.resize(okeep, preferences::OutboxEntry { .. }); }
        var idx: i64 = -1;
        for pos in st.messages.len {
            let i = st.messages.len - 1 - pos;
            if st.messages[i].is_send && st.messages[i].msg_id.len == 0 && st.messages[i].client_uid[..] == ev.client_uid[..] {
                idx = i;
                break;
            }
        }
        if idx < 0 { return; }
        if ev.code != 0 {
            var hint: u8[>..] = [];
            if ev.code == 12007 { hint.append(message::tr(st.zh, "Blocked by content filter (12007)", "消息触发敏感词拦截 (12007)")); }
            else if ev.code == 12005 { hint.append(message::tr(st.zh, "Blocked by recipient (12005)", "已被对方拉黑 (12005)")); }
            else if ev.code == 12010 { hint.append(message::tr(st.zh, "Account is muted (12010)", "已被全局禁言 (12010)")); }
            else if ev.code == 13003 { hint.append(message::tr(st.zh, "Group is muted (13003)", "群组已开启禁言 (13003)")); }
            else { hint.append(message::tr(st.zh, "Send failed [", "发送失败 [")); format(hint, ev.code); hint.push(']'); }
            notify_toast(st, hint[..]);
            st.messages[idx].rejected = true;
            st.messages[idx].uncertain = false;
        } else {
            mark_lookup_stale(st);
            set128(st.messages[idx].msg_id, ev.msg_id[..]);
            st.messages[idx].msg_seq = ev.msg_seq;
            st.messages[idx].msg_time = ev.timestamp;
            st.messages[idx].uncertain = false;
            st.messages[idx].rejected = false;
            if st.messages[idx].forwarded {
                notify_toast(st, message::tr(st.zh, "Forwarded", "已转发"));
                var listed = false;
                for c in st.conversations {
                    if c.channel_type == st.messages[idx].channel_type && c.target_id[..] == st.messages[idx].conv_target[..] { listed = true; break; }
                }
                if !listed {
                    var q: u8[>..] = [];
                    protocol::enc_qry_convers(100, q);
                    let _ = ws_client::query(wsc, "qry_convers", "qry_convers", "", q[..]);
                }
            }
            for i in st.conversations.len {
                if st.conversations[i].latest_id[..] == ev.client_uid[..] {
                    st.conversations[i].latest_id = ev.msg_id;
                    st.conversations[i].sort_time = ev.timestamp;
                }
            }
        }
    } else if ev.kind == ws_client::EV_READ_RECEIPTS {
        var receipts: protocol::DownMsgPb[>..] = [];
        protocol::decode_down_msgs_list(ws_client::reply_data(wsc, ev), receipts);
        for r in receipts {
            for pos in st.messages.len {
                let i = st.messages.len - 1 - pos;
                if st.messages[i].is_send && st.messages[i].msg_id[..] == r.msg_id[..] {
                    st.messages[i].is_read = true;
                    st.messages[i].read_count = r.read_count;
                    break;
                }
            }
        }
    } else if ev.kind == ws_client::EV_MESSAGE_UPDATE {
        mark_lookup_stale(st);
        var changed = ChatMessage { .. };
        down_msg_to_chat(ev.down_msg, st.session.user_id[..], changed, st.zh);
        if changed.msg_time > st.last_sync_ms { st.last_sync_ms = changed.msg_time; }
        if st.finding || st.return_results {
            for hit in st.search_hits {
                if same_message(hit, changed) { invalidate_search(st); break; }
            }
        }
        if changed.is_recalled && (st.located[..] == changed.msg_id[..] || st.seek_id[..] == changed.msg_id[..]) { reset_location(st); }
        if changed.is_recalled && st.has_reply && st.reply_msg_id[..] == changed.msg_id[..] {
            st.has_reply = false;
            st.reply_msg_id.clear();
            st.reply_preview.clear();
        }
        if changed.is_recalled && st.has_editing && st.editing_msg_id[..] == changed.msg_id[..] {
            st.has_editing = false;
            st.editing_msg_id.clear();
            st.pending_edit.clear();
        }
        if changed.is_recalled {
            for i in st.drafts.len {
                if st.drafts[i].reply_id[..] == changed.msg_id[..] {
                    st.drafts[i].replying = false;
                    st.drafts[i].reply_id.clear();
                    st.drafts[i].preview.clear();
                }
                if st.drafts[i].edit_id[..] == changed.msg_id[..] {
                    st.drafts[i].edit_id.clear();
                }
            }
        }
        if changed.is_recalled && st.attachment_mid.len > 0 && changed.msg_id[..] == st.attachment_mid[..] {
            clear_attachment(st);
            st.modal = MODAL_NONE;
            notify_toast(st, message::tr(st.zh, "Attachment recalled", "附件已撤回"));
        }
        if changed.msg_id[..] == st.top_msg_id[..] {
            if changed.is_recalled { st.top_msg_id.clear(); st.top_msg_text.clear(); }
            else { set256(st.top_msg_text, changed.text[..]); }
        }
        for i in st.messages.len {
            if same_message(st.messages[i], changed) { changed.context_only = st.messages[i].context_only; st.messages[i] = changed; break; }
        }
        for i in st.conversations.len {
            if st.conversations[i].target_id[..] == changed.conv_target[..] &&
               st.conversations[i].channel_type == changed.channel_type && st.conversations[i].latest_id[..] == changed.msg_id[..] {
                set256(st.conversations[i].preview, changed.text[..]);
            }
        }
    } else if ev.kind == ws_client::EV_INCOMING_MSG {
        mark_lookup_stale(st);
        var cm = ChatMessage { .. };
        down_msg_to_chat(ev.down_msg, st.session.user_id[..], cm, st.zh);
        if cm.msg_time > st.last_sync_ms { st.last_sync_ms = cm.msg_time; }
        // Clear typing indicator once the sender delivers a message
        if st.typing_until > 0 && cm.sender_id[..] == st.typing_sender[..] {
            st.typing_until = 0;
            st.typing_target.clear();
            st.typing_sender.clear();
        }
        var tkeep: i64 = 0;
        for ti in st.typing_entries.len {
            if st.typing_entries[ti].sender_id[..] == cm.sender_id[..] && st.typing_entries[ti].target[..] == cm.conv_target[..] { continue; }
            if tkeep != ti { st.typing_entries[tkeep] = st.typing_entries[ti]; }
            tkeep += 1;
        }
        if tkeep != st.typing_entries.len { st.typing_entries.resize(tkeep, TypingEntry { .. }); }
        let current = in_current_chat(st, cm);
        let is_active = current && viewing_latest(st);
        let is_sys = cm.msg_type[..] == message::MSG_SYS;

        var updated = false;
        for i in st.messages.len {
            if same_message(st.messages[i], cm) {
                st.messages[i] = cm;
                updated = true;
                break;
            }
        }
        if !updated { st.messages.push(cm); }
        if !updated && current && !is_active && !cm.is_send && !is_sys { st.read_pending = true; }

        let mkind: i32 = if !is_active && !cm.is_send && !is_sys && cm.channel_type == 2 { mentions_kind(cm.raw_content[..], st.session.user_id[..]) } else { 0 };
        let mentioned = mkind > 0;
        var conv_muted = false;
        var conv_found = false;
        for i in st.conversations.len {
            if st.conversations[i].target_id[..] == cm.conv_target[..] && st.conversations[i].channel_type == cm.channel_type {
                conv_muted = st.conversations[i].undisturb;
                if cm.msg_time >= st.conversations[i].sort_time {
                    st.conversations[i].latest_id = cm.msg_id;
                    set256(st.conversations[i].preview, cm.text[..]);
                    st.conversations[i].sort_time = cm.msg_time;
                }
                if !updated && !cm.is_send && !is_sys {
                    if is_active { st.conversations[i].unread_tag = false; }
                    else { st.conversations[i].unread_count += 1; }
                }
                if mkind > st.conversations[i].mention_type { st.conversations[i].mention_type = mkind; }
                if mentioned { st.conversations[i].mentioned = true; }
                conv_found = true;
                break;
            }
        }
        if !conv_found {
            var ci = ConversationItem {
                channel_type: cm.channel_type,
                latest_id:    cm.msg_id,
                sort_time:    cm.msg_time,
                unread_count: if is_active || cm.is_send || is_sys { 0 } else { 1 },
                mention_type: mkind,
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
            if ci.channel_type == 1 {
                let idx = friend_index(st, ci.target_id[..]);
                if idx >= 0 && st.friends[idx].display_name.len > 0 { ci.title = st.friends[idx].display_name; }
            }
            ci.mentioned = mentioned;
            set256(ci.preview, cm.text[..]);
            st.conversations.push(ci);
        }
        sort_conversations(st);

        if !updated && !cm.is_send && !is_sys && !st.notify_dnd && !conv_muted {
            if !st.notify_mention_only || cm.channel_type != 2 || mkind > 0 {
                if !is_active || !st.window_focused {
                    var n_title: u8[>..] = [];
                    var n_sub:   u8[>..] = [];
                    var n_body:  u8[>..] = [];
                    if st.notify_preview {
                        if cm.channel_type == 2 {
                            var gtitle: u8[>..] = [];
                            for c_it in st.conversations {
                                if c_it.channel_type == 2 && c_it.target_id[..] == cm.conv_target[..] {
                                    gtitle.append(c_it.title[..]);
                                    break;
                                }
                            }
                            if gtitle.len > 0 { n_title.append(gtitle[..]); }
                            else if ev.down_msg.group_name.len > 0 { n_title.append(ev.down_msg.group_name[..]); }
                            else { n_title.append("KChat"); }
                            if mkind == 1 { n_sub.append(message::tr(st.zh, "[@All] ", "[有人@全体] ")); }
                            else if mkind == 2 { n_sub.append(message::tr(st.zh, "[@Me] ", "[有人@我] ")); }
                            n_sub.append(resolve_user_name(st, cm.sender_id[..], cm.sender_name[..], true));
                        } else {
                            var dtitle: u8[>..] = [];
                            for c_it in st.conversations {
                                if c_it.channel_type == 1 && c_it.target_id[..] == cm.conv_target[..] {
                                    dtitle.append(c_it.title[..]);
                                    break;
                                }
                            }
                            let resolved_dm = resolve_user_name(st, cm.conv_target[..], if dtitle.len > 0 { dtitle[..] } else { cm.sender_name[..] }, false);
                            n_title.append(if resolved_dm.len > 0 { resolved_dm } else { cm.sender_id[..] });
                        }
                        if cm.text.len > 0 { n_body.append(cm.text[..]); }
                        else { n_body.append(message::tr(st.zh, "New message", "收到一条新消息")); }
                    } else {
                        n_title.append("KChat");
                        n_body.append(message::tr(st.zh, "You have a new message", "收到一条新消息"));
                    }
                    let s_name = resolve_user_name(st, cm.sender_id[..], if cm.sender_name.len > 0 { cm.sender_name[..] } else if cm.channel_type == 1 && n_title.len > 0 { n_title[..] } else { cm.sender_id[..] }, cm.channel_type == 2);
                    queue_notification(st, n_title[..], n_sub[..], n_body[..],
                        cm.conv_target[..], cm.channel_type, !st.window_focused, false,
                        cm.sender_id[..], s_name);
                }
            }
        }

        if !updated && is_active && !cm.is_send && cm.msg_id.len > 0 {
            var q: u8[>..] = [];
            protocol::enc_mark_read_one(cm.msg_id[..], q);
            let _ = ws_client::query(wsc, "mark_read", "mark_read", "", q[..]);
            protocol::enc_conver_action(cm.conv_target[..], cm.channel_type, false, false, q);
            let _ = ws_client::query(wsc, "clear_unread", "clear_unread", "", q[..]);
        }
    } else if ev.kind == ws_client::EV_GROUP_UPDATE {
        let raw = ws_client::reply_data(wsc, ev);
        var gid: u8[>..] = []; var kind: u8[>..] = [];
        let _ = json_codec::body_str(raw, "group_id", gid);
        let _ = json_codec::body_str(raw, "kind", kind);
        if defer_group_metadata(st, gid[..], kind[..]) { return; }
        if st.async_net_enabled && kind[..] != "dissolved" {
            st.async_groups_pending = true;
            return;
        }
        let c = make_api(st);
        var err:    u8[>..]                    = [];
        var groups: api_client::GroupItem[>..] = [];
        if api_client::list_my_groups(c, groups, err) {
            st.groups.clear();
            st.groups.append(groups[..]);
        } else if kind[..] != "dissolved" { return; }
        let gi = group_index(st, gid[..]);
        if gi < 0 || kind[..] == "dissolved" {
            let was_active = st.has_active_conv && st.active_ch_type == 2 && st.active_target[..] == gid[..];
            cleanup_group_local_state(st, gid[..]);
            var keep: i64 = 0;
            for i in st.conversations.len {
                if st.conversations[i].channel_type == 2 && st.conversations[i].target_id[..] == gid[..] { continue; }
                if keep != i { st.conversations[keep] = st.conversations[i]; }
                keep += 1;
            }
            st.conversations.resize(keep, ConversationItem { .. });
            if was_active {
                st.has_active_conv = false;
                st.inspector_open = false;
                notify_toast(st, if kind[..] == "dissolved" { message::tr(st.zh, "Group was dissolved", "该群聊已解散") }
                    else { message::tr(st.zh, "You were removed from the group", "你已不在该群聊中") });
            }
        } else {
            let gname = st.groups[gi].group_name;
            for ci in st.conversations.len {
                if st.conversations[ci].channel_type == 2 && st.conversations[ci].target_id[..] == gid[..] {
                    set128(st.conversations[ci].title, gname[..]);
                    st.conversations[ci].member_count = st.groups[gi].member_count as! i32;
                }
            }
            if st.has_active_conv && st.active_ch_type == 2 && st.active_target[..] == gid[..] {
                set128(st.active_title, gname[..]);
                st.group_role = st.groups[gi].my_role;
                refresh_notice(st);
                if !st.async_net_enabled && api_client::list_group_members(c, gid[..], st.group_members, err) {
                    apply_friend_remarks_to_group(st);
                    sync_group_faces(st);
                }
            }
            if kind[..] == "created" || kind[..] == "invited" {
                var q: u8[>..] = [];
                protocol::enc_qry_convers(100, q);
                let _ = ws_client::query(wsc, "qry_convers", "qry_convers", "", q[..]);
            }
        }
    } else if ev.kind == ws_client::EV_MSG_META {
        let raw = ws_client::reply_data(wsc, ev);
        let ct = json_codec::body_i64(raw, "channel_type", 1) as! i32;
        var tid: u8[>..] = []; var mid: u8[>..] = []; var kind: u8[>..] = [];
        var ek:  u8[>..] = []; var actor: u8[>..] = []; var aname: u8[>..] = [];
        let _ = json_codec::body_str(raw, "target_id", tid);
        let _ = json_codec::body_str(raw, "msg_id", mid);
        let _ = json_codec::body_str(raw, "kind", kind);
        let _ = json_codec::body_str(raw, "key", ek);
        let _ = json_codec::body_str(raw, "actor_id", actor);
        let _ = json_codec::body_str(raw, "actor_name", aname);
        if kind[..] == "react_add" && mid.len > 0 && ek.len > 0 && actor.len > 0 {
            var exists = false;
            for r in st.reactions {
                if r.msg_id[..] == mid[..] && r.emoji[..] == ek[..] && r.user_id[..] == actor[..] { exists = true; break; }
            }
            if !exists {
                var r = ReactionEntry { .. };
                set128(r.msg_id, mid[..]);
                let el = text_prefix(ek[..], 64);
                r.emoji.append(ek[..el]);
                set128(r.user_id, actor[..]);
                set128(r.nickname, if aname.len > 0 { aname[..] } else { actor[..] });
                st.reactions.push(r);
            }
        } else if kind[..] == "react_del" && mid.len > 0 && ek.len > 0 && actor.len > 0 {
            for i in st.reactions.len {
                if st.reactions[i].msg_id[..] == mid[..] && st.reactions[i].emoji[..] == ek[..] && st.reactions[i].user_id[..] == actor[..] {
                    let last = st.reactions.len - 1;
                    if i != last { st.reactions[i] = st.reactions[last]; }
                    st.reactions.resize(last, ReactionEntry { .. });
                    break;
                }
            }
        } else if kind[..] == "pin" || kind[..] == "unpin" {
            let match_active = st.has_active_conv && st.active_ch_type == ct &&
                (if ct == 2 { st.active_target[..] == tid[..] } else { st.active_target[..] == tid[..] || st.active_target[..] == actor[..] });
            if match_active {
                if kind[..] == "unpin" {
                    st.top_msg_id.clear();
                    st.top_msg_text.clear();
                } else {
                    var q: u8[>..] = [];
                    protocol::enc_top_msg(st.active_target[..], st.active_ch_type, "", q);
                    let _ = ws_client::query(wsc, str("top:", st.view_epoch), "get_top_msg", "", q[..]);
                }
            }
        }
    } else if ev.kind == ws_client::EV_TYPING {
        let raw = ws_client::reply_data(wsc, ev);
        let ct = json_codec::body_i64(raw, "channel_type", 1) as! i32;
        var tid: u8[>..] = []; var sid: u8[>..] = []; var sname: u8[>..] = [];
        let _ = json_codec::body_str(raw, "target_id", tid);
        let _ = json_codec::body_str(raw, "sender_id", sid);
        let _ = json_codec::body_str(raw, "sender_name", sname);
        if sid.len > 0 && sid[..] != st.session.user_id[..] {
            let eff_target = if ct == 2 { tid[..] } else { sid[..] };
            let until = ws_client::now_ms() + 5000;
            st.typing_channel = ct;
            set128(st.typing_target, eff_target);
            set128(st.typing_sender, sid[..]);
            st.typing_until = until;
            var found_t = false;
            for ti in st.typing_entries.len {
                if st.typing_entries[ti].channel == ct && st.typing_entries[ti].target[..] == eff_target {
                    set128(st.typing_entries[ti].sender_id, sid[..]);
                    set128(st.typing_entries[ti].sender_name, if sname.len > 0 { sname[..] } else { sid[..] });
                    st.typing_entries[ti].until_ms = until;
                    found_t = true;
                    break;
                }
            }
            if !found_t && st.typing_entries.len < 16 {
                var te = TypingEntry { channel: ct, until_ms: until, .. };
                set128(te.target, eff_target);
                set128(te.sender_id, sid[..]);
                set128(te.sender_name, if sname.len > 0 { sname[..] } else { sid[..] });
                st.typing_entries.push(te);
            }
        }
    } else if ev.kind == ws_client::EV_CONV_SYNC {
        let raw = ws_client::reply_data(wsc, ev);
        var nodes: json::Node[>..] = [];
        var dec:   u8[>..]         = [];
        let root, perr = json::parse(raw, nodes, dec);
        if perr.len > 0 || !root { return; }
        var kind: u8[>..] = []; var tid: u8[>..] = [];
        if !json_codec::j_str(root, "kind", kind) { return; }
        let _ = json_codec::j_str(root, "target_id", tid);
        let ct = json_codec::j_i64(root, "channel_type", 1);
        if kind[..] == "del_msg" {
            // Current gateways send the message ID as target_id on channel 0.
            if ct == 0 && tid.len > 0 { remove_message(st, tid[..]); }
            else {
                var mid: u8[>..] = [];
                if json_codec::j_str(root, "extra", mid) && mid.len > 0 { remove_message(st, mid[..]); }
            }
            return;
        }
        if tid.len == 0 || (ct != 1 && ct != 2) { return; }
        let has_flag = json::member(root, "flag");
        let flag = if has_flag { json_codec::j_i64(root, "flag", -1) } else { json_codec::j_i64(root, "extra", -1) };
        if kind[..] == "clear_unread" {
            for ci in st.conversations.len {
                if st.conversations[ci].target_id[..] == tid[..] && st.conversations[ci].channel_type == ct {
                    st.conversations[ci].unread_count = 0;
                    st.conversations[ci].unread_tag = false;
                    st.conversations[ci].mentioned = false;
                    st.conversations[ci].mention_type = 0;
                    break;
                }
            }
        } else if kind[..] == "mark_unread" {
            for ci in st.conversations.len {
                if st.conversations[ci].target_id[..] == tid[..] && st.conversations[ci].channel_type == ct {
                    let mark = if !has_flag && !json::member(root, "extra") { 1 } else { flag };
                    st.conversations[ci].unread_tag = synced_switch(st.conversations[ci].unread_tag, mark);
                    break;
                }
            }
        } else if kind[..] == "top_convers" {
            for ci in st.conversations.len {
                if st.conversations[ci].target_id[..] == tid[..] && st.conversations[ci].channel_type == ct {
                    st.conversations[ci].is_top = synced_switch(st.conversations[ci].is_top, flag);
                    break;
                }
            }
            sort_conversations(st);
        } else if kind[..] == "undisturb" || kind[..] == "undisturb_convers" {
            for ci in st.conversations.len {
                if st.conversations[ci].target_id[..] == tid[..] && st.conversations[ci].channel_type == ct {
                    st.conversations[ci].undisturb = synced_switch(st.conversations[ci].undisturb, flag);
                    break;
                }
            }
        } else if kind[..] == "del_convers" {
            var q: u8[>..] = [];
            protocol::enc_qry_convers(100, q);
            let _ = ws_client::query(wsc, "qry_convers", "qry_convers", "", q[..]);
        }
    } else if ev.kind == ws_client::EV_QUERY_ACK {
        handle_query_ack(st, wsc, ev.tag[..], ev.code, ws_client::reply_data(wsc, ev));
    }
}

fn pump_ws(st: KChatState&, wsc: ws_client::WsClient&, timeout_ms: i32) -> bool {
    st.media_only = false;
    if !st.session.active || st.demo { return false; }
    if st.removal.target.len > 0 && removal_expired(st.removal.started, ws_client::mono_ms()) {
        finish_removal(st, 1, false);
        var q: u8[>..] = [];
        protocol::enc_qry_convers(100, q);
        let _ = ws_client::query(wsc, "qry_convers", "qry_convers", "", q[..]);
        return true;
    }
    if st.ws_connected && !wsc.connected {
        let lost = ws_client::WsEvent { kind: ws_client::EV_DISCONNECTED, reason: "offline", .. };
        handle_ws_event(st, wsc, lost);
        return true;
    }
    if st.online_sub_dirty && wsc.connected {
        subscribe_presence(st, wsc);
    }
    if wsc.last_rtt_ms > 0 { st.ws_rtt_ms = wsc.last_rtt_ms; }
    var evs: ws_client::WsEvent[>..] = [];
    let _ = ws_client::poll(wsc, timeout_ms, evs);
    if st.outbox.len > 0 { ws_client::expire_text_acks(wsc, ws_client::mono_ms(), evs); }
    if evs.len == 0 { return st.outbox.len > 0 && retry_pending(st, wsc, ws_client::mono_ms()); }
    var contacts_changed = false;
    st.media_only = true;
    for ev in evs {
        if ev.kind != ws_client::EV_QUERY_ACK || !starts_with(ev.tag[..], "media:") { st.media_only = false; }
        if ev.kind == ws_client::EV_CONTACTS { contacts_changed = true; }
        else { handle_ws_event(st, wsc, ev); }
    }
    // Process receipts before resending. A busy stream of incoming frames
    // must not starve a retry, even when every event was a media response.
    if st.outbox.len > 0 && retry_pending(st, wsc, ws_client::mono_ms()) { st.media_only = false; }
    if contacts_changed {
        let prev_in = incoming_count(st);
        mark_lookup_stale(st);
        let _ = refresh_contacts(st);
        refresh_blocked_users(st);
        let cur_in = incoming_count(st);
        if cur_in > prev_in && !st.notify_dnd {
            var req_sub:  u8[>..] = [];
            var req_body: u8[>..] = [];
            if st.notify_preview {
                var req_uid: u8[>..] = [];
                for r in st.requests {
                    if !r.outgoing {
                        req_uid.append(r.user_id[..]);
                        req_sub.append(if r.nickname.len > 0 { r.nickname[..] } else { r.user_id[..] });
                        if r.greeting.len > 0 { req_body.append(r.greeting[..]); }
                        else { req_body.append(message::tr(st.zh, "Wants to add you as a contact", "请求添加你为好友")); }
                        break;
                    }
                }
            }
            if req_body.len == 0 {
                req_body.append(message::tr(st.zh, "You have a new friend request", "收到一条新的好友申请"));
            }
            var req_sender_id: u8[>..] = [];
            for r in st.requests { if !r.outgoing { req_sender_id.append(r.user_id[..]); break; } }
            queue_notification(st, message::tr(st.zh, "New friend request", "新的好友申请"),
                req_sub[..], req_body[..], "", 3, !st.window_focused, false, req_sender_id[..], req_sub[..]);
        }
    }
    return true;
}

// Seed deterministic demo data for offline UI verification & smoke tests.
fn seed_demo_state(st: KChatState&) {
    st.demo = true;
    st.read_pending = false;
    st.reading_older = false;
    st.located.clear();
    st.seek_id.clear();
    st.scroll_offsets.clear();
    st.scroll_restore_pending = false;
    st.scroll_restore_y = 0;
    st.preedit.clear();
    st.preedit_start = 0;
    st.preedit_len = 0;
    st.in_composer.clear();
    st.draft_cursor = -1;
    st.draft_anchor = -1;
    st.drafts.clear();
    st.mentions.clear();
    st.mention_start = -1;
    st.has_reply = false;
    st.has_editing = false;
    st.session = Session { active: true, .. };
    set512(st.session.server_url, "http://127.0.0.1:9000");
    set64(st.session.org_id, DEFAULT_ROUTE);
    set128(st.session.app_key, "appkey");
    set128(st.session.user_id, "alice");
    set128(st.session.nickname, "Alice");
    set64(st.session.wallet_address, "0x71c7656ec7ab88b098defb751b7401b5f6d8976f");
    st.pay_avail = [1288500000, 500000000, 1250000000, 2888000000, 5000000, 18500000000];
    st.pay_locked = [0, 0, 0, 0, 0, 0];
    st.pay_usd_price_micro = [1000000, 1000000, 3000000000, 250000, 95000000000, 180000000];
    st.pay_total_usd_cents = 0;
    for a in crypto_pay::ASSET_COUNT {
        st.pay_usd_cents[a] = crypto_pay::usd_cents_for_minor(st.pay_avail[a], a, st.pay_usd_price_micro[a]);
        st.pay_total_usd_cents += st.pay_usd_cents[a];
    }
    st.pay_ledger.clear();
    st.pay_demo_txs.clear();
    st.pay_demo_pkts.clear();
    st.pay_demo_claims.clear();
    st.pay_wallet_dirty = false;
    st.pay_wallet_loading = false;
    st.pay_wallet_spinning = false;
    st.pay_wallet_spin_until_ms = 0;
    st.pay_wallet_fetched_ms = 0;
    st.pay_wallet_etag.clear();
    st.pay_active_claims.clear();
    set128(st.in_nick, "Alice");
    set512(st.group_announce, "欢迎来到 Kense Core。");
    set512(st.in_announcement, "欢迎来到 Kense Core。");
    st.ws_connected = true;
    set128(st.ws_status_text, "已连接");

    st.conversations.clear();
    var c1 = ConversationItem { channel_type: 1, sort_time: 1730000000000, unread_count: 2, is_top: true, .. };
    set128(c1.target_id, "bob");
    set128(c1.title, "Bob");
    set256(c1.preview, "下午的发布说明我看过了。");
    st.conversations.push(c1);

    var c2 = ConversationItem { channel_type: 2, sort_time: 1729999900000, unread_count: 0, member_count: 4, .. };
    set128(c2.target_id, "grp_core");
    set128(c2.title, "Kense Core");
    set256(c2.preview, "Kense Core 本周可以发版。");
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
    m1.text.append("下午的发布说明我看过了。");
    st.messages.push(m1);

    var m2 = ChatMessage { channel_type: 1, msg_time: 1730000010000, is_send: true, is_read: true, .. };
    set128(m2.conv_target, "bob");
    set128(m2.msg_id, "msg-demo-2");
    set128(m2.sender_id, "alice");
    set128(m2.sender_name, "Alice");
    set64(m2.msg_type, message::MSG_TEXT);
    m2.text.append("好，我这边也同步给团队。");
    st.messages.push(m2);

    var m3 = ChatMessage { channel_type: 2, msg_time: 1729999900000, is_send: false, .. };
    set128(m3.conv_target, "grp_core");
    set128(m3.msg_id, "msg-demo-3");
    set128(m3.sender_id, "bob");
    set128(m3.sender_name, "Bob");
    set64(m3.msg_type, message::MSG_TEXT);
    m3.text.append("Kense Core 本周可以发版。");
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
    set128(f1.account, "0x3c44cdddb6a900fa2b585dd299e03d12fa4293bc");
    st.friends.push(f1);
    set_user_online(st, "bob", true);

    st.groups.clear();
    var g1 = api_client::GroupItem { member_count: 4, my_role: 1, .. };
    set128(g1.group_id, "grp_core");
    set128(g1.group_name, "Kense Core");
    g1.faces.push(api_client::GroupFace { uid: "alice", name: "Alice", .. });
    g1.faces.push(api_client::GroupFace { uid: "bob", name: "Bob", .. });
    g1.faces.push(api_client::GroupFace { uid: "sky", name: "林晓蓝", .. });
    g1.faces.push(api_client::GroupFace { uid: "iris", name: "陈小紫", .. });
    st.groups.push(g1);

    st.favorites.clear();
    var fv = protocol::FavoriteMsgPb { created_time: 1730000000000, .. };
    set128(fv.msg.msg_id, "msg-demo-1");
    set128(fv.msg.sender_id, "bob");
    set128(fv.msg.sender_name, "Bob");
    set128(fv.msg.target_id, "bob");
    fv.msg.channel_type = 1;
    set64(fv.msg.msg_type, message::MSG_TEXT);
    var fpl: u8[>..] = [];
    message::build_text_payload("下午的发布说明我看过了。", false, "", "", false, fpl);
    set4096(fv.msg.msg_content, fpl[..]);
    st.favorites.push(fv);

}

const DRAFT_ATTACHMENT_BYTES: i64 = 67108864;

fn draft_attachment_fits(used: i64, size: i64, thumb: i64, total: i64, local: i64) -> bool
    ensures valid_file: !result || (size > 0 && size <= 52428800 && thumb >= 0)
    ensures bounded_memory: !result || (used >= 0 && used + size + thumb <= DRAFT_ATTACHMENT_BYTES)
    ensures bounded_items: !result || (total >= 0 && total < 32 && local >= 0 && local < 9)
{
    if total < 0 || total >= 32 || local < 0 || local >= 9 { return false; }
    if size <= 0 || size > 52428800 || thumb < 0 || thumb > DRAFT_ATTACHMENT_BYTES { return false; }
    return used >= 0 && used <= DRAFT_ATTACHMENT_BYTES - size - thumb;
}

fn current_draft_attachment(st: const KChatState&, item: const DraftAttachment&) -> bool {
    return st.session.active && st.has_active_conv && item.owner[..] == st.session.user_id[..] &&
        item.channel == st.active_ch_type && item.target[..] == st.active_target[..];
}

fn draft_attachment_count(st: const KChatState&) -> i64 {
    var count: i64 = 0;
    for item in st.draft_attachments {
        if current_draft_attachment(st, item) { count += 1; }
    }
    return count;
}

fn draft_attachment_index(st: const KChatState&, ordinal: i64) -> i64 {
    var n: i64 = 0;
    for i in st.draft_attachments.len {
        if !current_draft_attachment(st, st.draft_attachments[i]) { continue; }
        if ordinal == n { return i; }
        n += 1;
    }
    return -1;
}

fn draft_attachment_busy(st: const KChatState&) -> bool {
    for item in st.draft_attachments {
        if item.sending && current_draft_attachment(st, item) { return true; }
    }
    return false;
}

fn draft_attachment_thumbnail(st: const KChatState&, i: i64) -> const u8[:] {
    if i < 0 || i >= st.draft_attachments.len { return ""; }
    let item = st.draft_attachments[i];
    let start = item.start + item.size;
    return st.draft_attachment_data[start..start + item.thumb_size];
}

fn draft_attachment_bytes(st: const KChatState&, i: i64) -> const u8[:] {
    if i < 0 || i >= st.draft_attachments.len { return ""; }
    let item = st.draft_attachments[i];
    return st.draft_attachment_data[item.start..item.start + item.size];
}

// Removals can leave holes between live ranges. Each slot starts after the
// previous one, so one forward pass can reclaim them without a second buffer.
fn draft_bytes_used(st: const KChatState&) -> i64 {
    var used: i64 = 0;
    for item in st.draft_attachments { used += item.size + item.thumb_size; }
    return used;
}

fn compact_draft_bytes(st: KChatState&) {
    var cursor: i64 = 0;
    for i in st.draft_attachments.len {
        let start = st.draft_attachments[i].start;
        let count = st.draft_attachments[i].size + st.draft_attachments[i].thumb_size;
        if cursor < start {
            copy_from(st.draft_attachment_data[cursor..cursor + count], st.draft_attachment_data[start..start + count]);
            st.draft_attachments[i].start = cursor;
        }
        cursor += count;
    }
    st.draft_attachment_data.resize(cursor, 0);
}

fn queue_attachment(st: KChatState&, send_now: bool = false) -> bool {
    if !st.session.active || !st.has_active_conv || st.active_target.len == 0 ||
       st.choosing_avatar || st.choosing_group_avatar || viewing_attachment(st) ||
       !attachments::valid_name(st.attachment_name[..]) || st.attachment_loading {
        set128(st.err_modal, message::tr(st.zh, "Select a chat and a valid file", "请选择会话和有效文件"));
    } else if st.has_editing {
        set128(st.err_modal, message::tr(st.zh, "Finish editing the message first", "请先完成消息编辑"));
    } else if !draft_attachment_fits(draft_bytes_used(st), st.attachment_bytes.len, st.attachment_thumb.len,
                                    st.draft_attachments.len, draft_attachment_count(st)) {
        set128(st.err_modal, message::tr(st.zh, "Up to 9 items per chat, 50 MiB each and 64 MiB total", "每个会话最多 9 个附件，单个限 50 MiB，共限 64 MiB"));
    } else {
        if st.draft_attachment_data.len > DRAFT_ATTACHMENT_BYTES - st.attachment_bytes.len - st.attachment_thumb.len {
            compact_draft_bytes(st);
        }
        st.draft_attachment_seq += 1;
        var item = DraftAttachment {
            id:   st.draft_attachment_seq, owner: st.session.user_id, target: st.active_target, channel: st.active_ch_type,
            name: st.attachment_name, image: st.attachment_image, start: st.draft_attachment_data.len, sending: send_now,
            size: st.attachment_bytes.len, thumb_size: st.attachment_thumb.len, ..
        };
        set128(item.client_uid, str("kc-att-", time::wall_ns(), "-", item.id));
        st.draft_attachment_data.append(st.attachment_bytes[..]);
        st.draft_attachment_data.append(st.attachment_thumb[..]);
        st.draft_attachments.push(item);
        clear_attachment(st);
        st.err_modal.clear();
        return true;
    }
    notify_toast(st, st.err_modal[..]);
    return false;
}

// Move metadata only. ACKs and deleting a draft must not copy other files on
// the UI thread. Reclaim the tail now, and internal gaps only on demand.
fn discard_draft_attachment(st: KChatState&, i: i64) {
    if i < 0 || i >= st.draft_attachments.len { return; }
    for j in (i + 1)..st.draft_attachments.len {
        st.draft_attachments[j - 1] = st.draft_attachments[j];
    }
    st.draft_attachments.resize(st.draft_attachments.len - 1, DraftAttachment { .. });
    if st.draft_attachments.len == 0 {
        st.draft_attachment_data.clear();
    } else {
        let last = st.draft_attachments[st.draft_attachments.len - 1];
        st.draft_attachment_data.resize(last.start + last.size + last.thumb_size, 0);
    }
}

fn remove_draft_attachment(st: KChatState&, i: i64) -> bool {
    if i < 0 || i >= st.draft_attachments.len || st.draft_attachments[i].sending ||
       !current_draft_attachment(st, st.draft_attachments[i]) { return false; }
    discard_draft_attachment(st, i);
    return true;
}

fn reset_draft_upload(st: KChatState&) {
    st.draft_upload_id = 0;
    st.draft_upload_seq = 0;
    st.draft_upload_started = 0;
    st.draft_publish_uid.clear();
    st.draft_publish_kind.clear();
    st.draft_publish_body.clear();
    st.att_upload_name.clear();
    st.att_upload_target.clear();
    st.att_upload_channel = 0;
    st.att_upload_total = 0;
    st.att_upload_pct = 0;
    st.att_upload_sent = 0;
    st.att_upload_bps = 0;
}

fn draft_upload_index(st: const KChatState&) -> i64 {
    if st.draft_upload_id == 0 || !st.session.active { return -1; }
    for i in st.draft_attachments.len {
        let item = st.draft_attachments[i];
        if item.id == st.draft_upload_id && item.sending && item.owner[..] == st.session.user_id[..] &&
           item.target[..] == st.att_upload_target[..] && item.channel == st.att_upload_channel { return i; }
    }
    return -1;
}

fn fail_draft_upload(st: KChatState&) {
    for i in st.draft_attachments.len {
        if st.draft_attachments[i].sending && st.draft_attachments[i].target[..] == st.att_upload_target[..] &&
           st.draft_attachments[i].channel == st.att_upload_channel {
            st.draft_attachments[i].failed = true;
            st.draft_attachments[i].sending = false;
            st.draft_attachments[i].caption.clear();
            st.draft_attachments[i].draft.clear();
        }
    }
    reset_draft_upload(st);
    notify_toast(st, message::tr(st.zh, "Unsent attachments kept. Check the chat before retrying.", "未确认的附件已保留，请检查会话后重试"));
}

fn begin_draft_upload(st: KChatState&) -> i64 {
    if st.draft_upload_id != 0 || !st.session.active { return -1; }
    for i in st.draft_attachments.len {
        let item = st.draft_attachments[i];
        if !item.sending || item.owner[..] != st.session.user_id[..] { continue; }
        st.draft_upload_id = item.id;
        st.draft_upload_started = ws_client::mono_ms();
        st.att_upload_target = item.target;
        st.att_upload_channel = item.channel;
        st.att_upload_name = item.name;
        st.att_upload_total = item.size + item.thumb_size;
        return i;
    }
    return -1;
}

fn expire_draft_upload(st: KChatState&, now: i64) -> bool {
    if st.draft_upload_id == 0 { return false; }
    let timeout: i64 = if st.draft_publish_uid.len > 0 { 30000 } else { 120000 };
    if now - st.draft_upload_started < timeout { return false; }
    fail_draft_upload(st);
    return true;
}

// Keep the bytes until the server accepts the publish. An explicit retry reuses
// the same client UID, including when the write succeeded but its ACK was lost.
fn publish_draft_upload(st: KChatState&, wsc: ws_client::WsClient&, file_ref: const u8[:],
                        thumb_ref: const u8[:], width: i64, height: i64) -> bool {
    let idx = draft_upload_index(st);
    if idx < 0 || st.draft_publish_uid.len > 0 { return false; }
    let item = st.draft_attachments[idx];
    var kind: u8[>..] = [];
    var body: u8[>..] = [];
    message::build_file_payload(item.name[..], file_ref, item.size, item.image, kind, body, thumb_ref, width, height);
    let topic = if item.channel == 2 { "g_msg" } else { "p_msg" };
    if !wsc.connected || !starts_with(file_ref, "attachment:") ||
       !ws_client::publish(wsc, topic, item.target[..], kind[..], body[..], 3, item.client_uid[..]) {
        fail_draft_upload(st);
        return false;
    }
    st.draft_publish_uid = item.client_uid;
    set64(st.draft_publish_kind, kind[..]);
    set4096(st.draft_publish_body, body[..]);
    st.draft_upload_started = ws_client::mono_ms();
    st.att_upload_pct = 100;
    return true;
}

// Headless callers use the same ACK-driven queue without a desktop worker.
fn upload_next_draft_sync(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    let i = begin_draft_upload(st);
    if i < 0 { return true; }
    let client = make_api(st);
    var file_ref: u8[>..] = [];
    if !wsc.connected || !attachments::upload(client, draft_attachment_bytes(st, i), file_ref) {
        fail_draft_upload(st);
        return false;
    }
    var thumb_ref: u8[>..] = [];
    let thumb = draft_attachment_thumbnail(st, i);
    let w, h = thumbnail::dimensions(thumb);
    if w > 0 { let _ = attachments::upload(client, thumb, thumb_ref); }
    return publish_draft_upload(st, wsc, file_ref[..], thumb_ref[..], w, h);
}

fn start_draft_attachments(st: KChatState&, wsc: ws_client::WsClient&, payload: const u8[:]) -> bool {
    if st.demo || !wsc.connected {
        notify_toast(st, message::tr(st.zh, "Connect to send attachments", "请联网后发送附件"));
        return false;
    }
    var last: i64 = -1;
    for i in st.draft_attachments.len {
        if !current_draft_attachment(st, st.draft_attachments[i]) { continue; }
        st.draft_attachments[i].sending = true;
        st.draft_attachments[i].failed = false;
        last = i;
    }
    if last < 0 { return false; }
    set4096(st.draft_attachments[last].caption, payload);
    st.draft_attachments[last].draft = st.in_composer;
    st.draft_attachments[last].reply_id = st.reply_msg_id;
    return st.async_net_enabled || upload_next_draft_sync(st, wsc);
}

fn finish_draft_caption(st: KChatState&, wsc: ws_client::WsClient&, item: const DraftAttachment&) {
    if item.caption.len == 0 { return; }
    // Never substitute another chat's composer, nor erase edits made during the upload.
    let active = current_draft_attachment(st, item);
    var unchanged = false;
    if active {
        unchanged = !st.has_editing && st.in_composer[..] == item.draft[..] && st.reply_msg_id[..] == item.reply_id[..];
    } else {
        for d in st.drafts {
            if d.target[..] == item.target[..] && d.channel == item.channel && d.edit_id.len == 0 &&
               d.text[..] == item.draft[..] && d.reply_id[..] == item.reply_id[..] { unchanged = true; break; }
        }
    }
    if !unchanged || !wsc.connected {
        notify_toast(st, message::tr(st.zh, "Attachments sent. Review the draft before sending text.", "附件已发送，请核对草稿后发送文字"));
        return;
    }
    if !publish_message(st, wsc, item.target[..], item.channel, message::MSG_TEXT, item.caption[..]) { return; }
    if item.channel == 2 { trim_group_mentions(st, item.target[..], 0); }
    if active {
        st.has_reply = false;
        st.reply_msg_id.clear();
        st.reply_preview.clear();
        reset_cursor(st);
        st.in_composer.clear();
        clear_draft_translation(st);
    }
    clear_draft_for(st, item.target[..], item.channel);
    st.drafts_dirty = true;
}

fn accept_draft_ack(st: KChatState&, wsc: ws_client::WsClient&, ev: const ws_client::WsEvent&) {
    let i = draft_upload_index(st);
    if i < 0 || st.draft_publish_uid.len == 0 || ev.client_uid[..] != st.draft_publish_uid[..] { return; }
    if ev.code != 0 || ev.msg_id.len == 0 { fail_draft_upload(st); return; }
    let item = st.draft_attachments[i];
    var found = false;
    for m in st.messages {
        if m.msg_id[..] == ev.msg_id[..] { found = true; break; }
    }
    if !found {
        var msg = ChatMessage { conv_target: item.target, channel_type: item.channel, msg_id: ev.msg_id,
            client_uid: item.client_uid, msg_time: ev.timestamp, msg_seq: ev.msg_seq, is_send: true, .. };
        record_outgoing(st, msg, item.target[..], item.channel, st.draft_publish_kind[..], st.draft_publish_body[..]);
    }
    if current_draft_attachment(st, item) && !st.finding { st.jump_pending = true; }
    mark_lookup_stale(st);
    discard_draft_attachment(st, i);
    reset_draft_upload(st);
    finish_draft_caption(st, wsc, item);
    if !st.async_net_enabled { let _ = upload_next_draft_sync(st, wsc); }
}

fn viewing_attachment(st: const KChatState&) -> bool {
    return st.attachment_mid.len > 0;
}

fn clear_attachment(st: KChatState&) {
    st.attachment_pasted = false;
    st.attachment_name.clear();
    st.attachment_bytes.clear();
    st.attachment_thumb.clear();
    st.attachment_mid.clear();
    st.attachment_image = false;
    st.attachment_loading = false;
    st.attachment_sending = false;
    st.async_att_dl_pending = false;
    st.async_att_dl_mid.clear();
    st.async_att_dl_size = 0;
    st.async_att_dl_name.clear();
    st.async_att_dl_image = false;
    st.async_att_send_pending = false;
    st.async_att_portrait_pending = false;
    st.attachment_revision += 1;
}

// Keep the most recently downloaded attachment in memory so the synchronous
// path has the same cache semantics as the asynchronous worker. The cache is
// bounded by the attachment limit and is cleared with the authenticated
// session reset.
fn remember_attachment(st: KChatState&) {
    if st.attachment_mid.len == 0 || st.attachment_bytes.len == 0 || st.attachment_bytes.len > attachments::LIMIT { return; }
    st.attachment_cache_mid = st.attachment_mid;
    st.attachment_cache_bytes.clear();
    st.attachment_cache_bytes.append(st.attachment_bytes[..]);
}

fn browse_files(st: KChatState&, folder: const u8[:]) -> bool {
    if !attachments::browse(folder, st.file_entries, st.file_folder) {
        set128(st.err_modal, message::tr(st.zh, "Folder unavailable", "无法读取该目录"));
        return false;
    }
    clear_attachment(st);
    st.picker_query.clear();
    st.err_modal.clear();
    st.file_page = 0;
    return true;
}

// Paste only stages bytes. Upload follows the same explicit confirmation as a local file.
fn stage_pasted_image(st: KChatState&, bytes: const u8[:]) -> bool {
    if !st.session.active || !st.has_active_conv || st.nav != NAV_CHATS || st.finding || st.modal != MODAL_NONE { return false; }
    if bytes.len == 0 || bytes.len > attachments::LIMIT { return false; }
    let png = starts_with(bytes, "\x89PNG\r\n\x1a\n");
    if !png && !starts_with(bytes, "\xff\xd8\xff") { return false; }
    clear_attachment(st);
    st.choosing_avatar = false;
    st.attachment_bytes.append(bytes);
    set128(st.attachment_name, str("KChat-", ws_client::now_ms(), if png { ".png" } else { ".jpg" }));
    st.attachment_image = true;
    st.attachment_pasted = true;
    return true;
}

fn stage_attachment(st: KChatState&, index: i64) -> bool {
    if index < 0 || index >= st.file_entries.len { return false; }
    let entry = st.file_entries[index];
    if entry.directory {
        let next = str(st.file_folder[..], if st.file_folder[..] == "/" { "" } else { "/" }, entry.name[..]);
        return browse_files(st, next);
    }
    clear_attachment(st);
    if !attachments::read_local(st.file_folder[..], entry.name[..], st.attachment_bytes) {
        st.attachment_bytes.clear();
        set128(st.err_modal, message::tr(st.zh, "Unreadable, empty, name too long or over 50 MiB", "无法读取、空文件、名称过长或超过 50 MiB"));
        return false;
    }
    set128(st.attachment_name, entry.name[..]);
    st.attachment_image = starts_with(st.attachment_bytes[..], "\x89PNG\r\n\x1a\n") || starts_with(st.attachment_bytes[..], "\xff\xd8\xff");
    st.err_modal.clear();
    return true;
}

fn publish_attachment(st: KChatState&, wsc: ws_client::WsClient&, target: const u8[:], channel: i32,
                      name: const u8[:], image: bool, bytes: const u8[:], thumb: const u8[:] = "") -> bool {
    if !st.session.active || !wsc.connected || target.len == 0 || !attachments::valid_name(name) { return false; }
    let c = make_api(st);
    var ref: u8[>..] = [];
    if !attachments::upload(c, bytes, ref) { return false; }
    var kind:    u8[>..] = [];
    var content: u8[>..] = [];
    let w, h = thumbnail::dimensions(thumb);
    var key: u8[>..] = [];
    if image && w > 0 { let _ = attachments::upload(c, thumb, key); }
    message::build_file_payload(name, ref[..], bytes.len, image, kind, content, key[..], w, h);
    return publish_message(st, wsc, target, channel, kind[..], content[..]);
}

fn begin_retrieve_attachment(st: KChatState&, index: i64) -> bool {
    if index < 0 || index >= st.messages.len { return false; }
    let m = st.messages[index];
    if m.is_recalled || !starts_with(m.file_url[..], "attachment:") || !attachments::valid_name(m.file_name[..]) || m.file_size <= 0 {
        return false;
    }
    clear_attachment(st);
    st.attachment_mid = m.msg_id;
    st.attachment_name = m.file_name;
    st.attachment_image = m.msg_type[..] == message::MSG_IMG;
    st.attachment_loading = true;
    st.async_att_dl_pending = true;
    st.async_att_dl_mid = m.msg_id;
    st.async_att_dl_size = m.file_size;
    st.async_att_dl_name = m.file_name;
    st.async_att_dl_image = st.attachment_image;
    return true;
}

fn retrieve_attachment(st: KChatState&, index: i64) -> bool {
    if index < 0 || index >= st.messages.len { return false; }
    let m = st.messages[index];
    if m.is_recalled || !starts_with(m.file_url[..], "attachment:") || !attachments::valid_name(m.file_name[..]) { return false; }
    let cache_hit = m.msg_id.len > 0 && m.msg_id[..] == st.attachment_cache_mid[..] && st.attachment_cache_bytes.len > 0 &&
                    (m.file_size <= 0 || st.attachment_cache_bytes.len == m.file_size);
    clear_attachment(st);
    if cache_hit {
        st.attachment_bytes.append(st.attachment_cache_bytes[..]);
        st.attachment_mid = m.msg_id;
        st.attachment_name = m.file_name;
        st.attachment_image = m.msg_type[..] == message::MSG_IMG;
        return true;
    }
    let c = make_api(st);
    if !attachments::download(c, m.msg_id[..], m.file_size, st.attachment_bytes) {
        clear_attachment(st);
        return false;
    }
    st.attachment_mid = m.msg_id;
    st.attachment_name = m.file_name;
    st.attachment_image = m.msg_type[..] == message::MSG_IMG;
    remember_attachment(st);
    return true;
}

fn save_portrait(st: KChatState&) -> bool {
    let w, h = thumbnail::dimensions(st.attachment_thumb[..]);
    if !st.session.active || w == 0 || w != h || w > 144 { return false; }
    let c = make_api(st);
    var key: u8[>..] = [];
    var err: u8[>..] = [];
    if !attachments::upload(c, st.attachment_thumb[..], key) { return false; }
    let ref = str("portrait:", key[11..]);
    if st.choosing_group_avatar && st.has_active_conv && st.active_ch_type == 2 {
        if !api_client::update_group(c, st.active_target[..], "", ref, err) { return false; }
        let gi = group_index(st, st.active_target[..]);
        if gi >= 0 { set512(st.groups[gi].group_portrait, ref); }
        st.choosing_group_avatar = false;
        notify_toast(st, message::tr(st.zh, "Group avatar updated", "群头像已更新"));
        return true;
    }
    if !api_client::update_profile(c, st.session.nickname[..], ref, err) { return false; }
    set512(st.session.avatar, ref);
    st.in_avatar = st.session.avatar;
    return true;
}

fn split_file_path(full_path: const u8[:], dir_out: u8[>..]&, name_out: u8[>..]&) {
    dir_out.clear();
    name_out.clear();
    var sep: i64 = -1;
    for i in full_path.len {
        if full_path[i] == '/' || full_path[i] == '\\' { sep = i; }
    }
    if sep > 0 {
        dir_out.append(full_path[..sep]);
        if dir_out.len == 2 && dir_out[1] == ':' { dir_out.push('/'); }
    } else if sep == 0 {
        dir_out.push('/');
    } else {
        dir_out.push('.');
    }
    if sep >= 0 { name_out.append(full_path[sep + 1..]); }
    else { name_out.append(full_path); }
}

fn stage_file_path(st: KChatState&, full_path: const u8[:]) -> bool {
    if full_path.len == 0 { return false; }
    var dir:  u8[>..] = [];
    var name: u8[>..] = [];
    split_file_path(full_path, dir, name);
    clear_attachment(st);
    if !attachments::read_local(dir[..], name[..], st.attachment_bytes) {
        st.attachment_bytes.clear();
        set128(st.err_modal, message::tr(st.zh, "Unreadable, empty, name too long or over 50 MiB", "无法读取、空文件、名称过长或超过 50 MiB"));
        return false;
    }
    set128(st.attachment_name, name[..]);
    st.attachment_image = starts_with(st.attachment_bytes[..], "\x89PNG\r\n\x1a\n") || starts_with(st.attachment_bytes[..], "\xff\xd8\xff");
    st.err_modal.clear();
    return true;
}

fn refresh_sessions(st: KChatState&) -> bool {
    if !st.session.active || st.demo { return false; }
    if st.async_net_enabled {
        st.async_sessions_pending = true;
        return true;
    }
    let c = make_api(st);
    var err: u8[>..] = [];
    return api_client::list_sessions(c, st.sessions, err);
}

fn revoke_user_session(st: KChatState&, session_id: const u8[:], others_only: bool) -> bool {
    if !st.session.active || st.demo { return false; }
    let c = make_api(st);
    var err: u8[>..] = [];
    if !api_client::revoke_session(c, session_id, others_only, err) {
        notify_toast(st, if err.len > 0 { err[..] } else { message::tr(st.zh, "Revoke failed", "注销设备失败") });
        return false;
    }
    let _ = refresh_sessions(st);
    notify_toast(st, if others_only { message::tr(st.zh, "Signed out other devices", "已注销其他设备") } else { message::tr(st.zh, "Device signed out", "已注销该设备") });
    return true;
}

fn set_member_mute(st: KChatState&, member_id: const u8[:], is_mute: bool, duration_sec: i64) -> bool {
    if !st.has_active_conv || st.active_ch_type != 2 || member_id.len == 0 { return false; }
    if !st.demo {
        let c = make_api(st);
        var err: u8[>..] = [];
        if !api_client::set_member_mute(c, st.active_target[..], member_id, is_mute, duration_sec, err) {
            notify_toast(st, if err.len > 0 { err[..] } else { message::tr(st.zh, "Mute update failed", "禁言操作失败") });
            return false;
        }
        let _ = api_client::list_group_members(c, st.active_target[..], st.group_members, err);
        apply_friend_remarks_to_group(st);
    } else {
        for i in st.group_members.len {
            if st.group_members[i].user_id[..] == member_id {
                st.group_members[i].is_mute = is_mute;
                st.group_members[i].mute_until = if is_mute && duration_sec > 0 { ws_client::now_ms() + duration_sec * 1000 } else { 0 };
                break;
            }
        }
    }
    notify_toast(st, if is_mute { message::tr(st.zh, "Member muted", "已禁言该成员") } else { message::tr(st.zh, "Member unmuted", "已解除禁言") });
    return true;
}

fn save_group_nickname(st: KChatState&, display_name: const u8[:]) -> bool {
    if !st.has_active_conv || st.active_ch_type != 2 { return false; }
    let clean = trim(display_name);
    if !st.demo {
        let c = make_api(st);
        var err: u8[>..] = [];
        if !api_client::set_member_display_name(c, st.active_target[..], "", clean, err) {
            notify_toast(st, if err.len > 0 { err[..] } else { message::tr(st.zh, "Could not save group nickname", "群昵称保存失败") });
            return false;
        }
        let _ = api_client::list_group_members(c, st.active_target[..], st.group_members, err);
        apply_friend_remarks_to_group(st);
    }
    st.editing_group_nick = false;
    notify_toast(st, message::tr(st.zh, "Group nickname updated", "群昵称已更新"));
    return true;
}

fn is_msg_selected(st: const KChatState&, mid: const u8[:]) -> bool {
    if mid.len == 0 { return false; }
    for it in st.selected_mids {
        if it.val[..] == mid { return true; }
    }
    return false;
}

fn toggle_select_msg(st: KChatState&, mid: const u8[:]) {
    if mid.len == 0 { return; }
    for i in st.selected_mids.len {
        if st.selected_mids[i].val[..] == mid {
            for j in i + 1..st.selected_mids.len { st.selected_mids[j - 1] = st.selected_mids[j]; }
            st.selected_mids.resize(st.selected_mids.len - 1, api_client::StrItem { .. });
            return;
        }
    }
    if st.selected_mids.len < 50 {
        st.selected_mids.push(api_client::make_str_item(mid));
    }
}

fn exit_multi_select(st: KChatState&) {
    st.multi_select = false;
    st.merge_forward_mode = false;
    st.selected_mids.clear();
}

fn batch_delete_selected(st: KChatState&, wsc: ws_client::WsClient&) {
    if st.selected_mids.len == 0 { return; }
    var mids_nl: u8[>..] = [];
    for i in st.selected_mids.len {
        if i > 0 { mids_nl.push('\n'); }
        mids_nl.append(st.selected_mids[i].val[..]);
    }
    if !st.demo {
        var q: u8[>..] = [];
        protocol::enc_del_msgs_nl(mids_nl[..], q);
        if !ws_client::query(wsc, "del_msgs", "del_msg", "", q[..]) {
            notify_toast(st, message::tr(st.zh, "Batch delete failed", "批量删除失败"));
            return;
        }
    }
    for it in st.selected_mids { remove_message(st, it.val[..]); }
    exit_multi_select(st);
    notify_toast(st, message::tr(st.zh, "Messages deleted", "已删除所选消息"));
}

fn merge_forward_selected(st: KChatState&, wsc: ws_client::WsClient&, target_id: const u8[:], ch_type: i32) -> bool {
    if st.selected_mids.len == 0 || target_id.len == 0 || target_speech_blocked(st, target_id, ch_type) { return false; }
    let conv_t = resolve_conv_title(st, st.active_target[..], st.active_ch_type, st.active_title[..]);
    var title: u8[>..] = [];
    if st.zh { format(title, conv_t, " 的聊天记录"); }
    else { format(title, "Chat with ", conv_t); }
    if !st.demo {
        let c = make_api(st);
        var out_mid: u8[>..] = [];
        var err:     u8[>..] = [];
        if !api_client::merge_forward(c, target_id, ch_type, title[..], st.selected_mids[..], out_mid, err) {
            notify_toast(st, if err.len > 0 { err[..] } else { message::tr(st.zh, "Merge forward failed", "合并转发失败") });
            return false;
        }
        var q: u8[>..] = [];
        protocol::enc_qry_convers(100, q);
        let _ = ws_client::query(wsc, "qry_convers", "qry_convers", "", q[..]);
    }
    exit_multi_select(st);
    st.modal = MODAL_NONE;
    notify_toast(st, message::tr(st.zh, "Merged messages forwarded", "已合并转发"));
    return true;
}

fn open_merged_card(st: KChatState&, wsc: ws_client::WsClient&, parent_mid: const u8[:], title: const u8[:]) {
    if parent_mid.len == 0 { return; }
    set128(st.merged_title, if title.len > 0 { title } else { message::tr(st.zh, "Chat History", "聊天记录") });
    if st.demo {
        st.merged_msgs.clear();
        for m in st.messages {
            if in_current_chat(st, m) && m.msg_type[..] == message::MSG_TEXT && st.merged_msgs.len < 4 {
                st.merged_msgs.push(m);
            }
        }
        st.modal = MODAL_MERGED;
        return;
    }
    var q: u8[>..] = [];
    protocol::enc_qry_merged(parent_mid, q);
    if !ws_client::query(wsc, "qry_merged", "qry_merged_msgs", parent_mid, q[..]) {
        notify_toast(st, message::tr(st.zh, "Could not load chat history", "无法加载合并消息"));
    }
}

fn typing_label_for(st: const KChatState&, target_id: const u8[:], ch_type: i32, now_ms: i64, out: u8[>..]&) -> bool {
    out.clear();
    for te in st.typing_entries {
        if te.channel == ch_type && te.target[..] == target_id && te.until_ms > now_ms {
            if ch_type == 2 {
                let sname = resolve_user_name(st, te.sender_id[..], te.sender_name[..], true);
                if st.zh { format(out, sname, " 正在输入…"); }
                else { format(out, sname, " is typing…"); }
            } else {
                out.append(message::tr(st.zh, "Typing…", "正在输入…"));
            }
            return true;
        }
    }
    return false;
}

fn find_link_preview(st: const KChatState&, url: const u8[:]) -> i64 {
    if url.len == 0 { return -1; }
    for i in st.link_previews.len {
        if st.link_previews[i].url[..] == url { return i; }
    }
    return -1;
}

fn upsert_link_preview(st: KChatState&, lp: const link_preview::Preview&) {
    if lp.url.len == 0 { return; }
    for i in st.link_previews.len {
        if st.link_previews[i].url[..] == lp.url[..] {
            st.link_previews[i] = lp;
            return;
        }
    }
    if st.link_previews.len >= 64 {
        for i in 1..st.link_previews.len {
            st.link_previews[i - 1] = st.link_previews[i];
        }
        st.link_previews[st.link_previews.len - 1] = lp;
        return;
    }
    st.link_previews.push(lp);
}

fn msg_translate_key(m: const ChatMessage&) -> const u8[:] {
    return if m.msg_id.len > 0 { m.msg_id[..] } else { m.client_uid[..] };
}

fn find_translation(st: const KChatState&, key: const u8[:]) -> i64 {
    if key.len == 0 { return -1; }
    for i in st.translations.len {
        if st.translations[i].msg_key[..] == key { return i; }
    }
    return -1;
}

fn upsert_translation(st: KChatState&, tr: const translator::Translation&) {
    if tr.msg_key.len == 0 { return; }
    for i in st.translations.len {
        if st.translations[i].msg_key[..] == tr.msg_key[..] {
            st.translations[i] = tr;
            return;
        }
    }
    if st.translations.len >= 64 {
        for i in 1..st.translations.len {
            st.translations[i - 1] = st.translations[i];
        }
        st.translations[st.translations.len - 1] = tr;
        return;
    }
    st.translations.push(tr);
}

// Toggles existing ready translation visibility, or marks loading and queues async translate.
fn trigger_translate_msg(st: KChatState&, msg_idx: i64) -> bool {
    if msg_idx < 0 || msg_idx >= st.messages.len { return false; }
    let m = st.messages[msg_idx];
    if m.msg_type[..] != message::MSG_TEXT || m.is_recalled || trim(m.text[..]).len == 0 { return false; }
    let key = msg_translate_key(m);
    if key.len == 0 { return false; }
    let existing = find_translation(st, key);
    if existing >= 0 {
        if st.translations[existing].status == translator::STATUS_READY {
            st.translations[existing].hidden = !st.translations[existing].hidden;
            return true;
        }
        if st.translations[existing].status == translator::STATUS_LOADING {
            return true;
        }
    }
    let target = translator::detect_target_lang(m.text[..], st.zh, st.lang);
    var stub = translator::Translation { target_lang: target, status: translator::STATUS_LOADING, hidden: false, .. };
    translator::cpy128(stub.msg_key, key);
    if st.demo {
        stub.status = translator::STATUS_READY;
        stub.provider = translator::PROVIDER_ZHIPU;
        if target == translator::TARGET_EN {
            translator::cpy2048(stub.translated, str("[EN] ", m.text[..]));
        } else {
            translator::cpy2048(stub.translated, str("[译] ", m.text[..]));
        }
        upsert_translation(st, stub);
        return true;
    }
    upsert_translation(st, stub);
    st.pending_tr_idx = msg_idx;
    return true;
}

fn set_language(st: KChatState&, lang: i32, manual: bool = true) {
    let clamped = if lang >= message::LANG_EN && lang <= message::LANG_FA { lang } else { message::LANG_EN };
    st.lang = clamped;
    st.zh = clamped == message::LANG_ZH;
    if manual { st.lang_manual = true; }
    st.rtl = message::resolve_rtl(st.rtl_mode, st.lang);
    message::set_active_lang(st.lang);
}

fn set_rtl_mode(st: KChatState&, mode: i32) {
    let clamped = if mode >= message::RTL_AUTO && mode <= message::RTL_RTL { mode } else { message::RTL_AUTO };
    st.rtl_mode = clamped;
    st.rtl = message::resolve_rtl(st.rtl_mode, st.lang);
}

fn make_quote_preview(m: const ChatMessage&, zh: bool, out: u8[>..]&) {
    out.clear();
    if m.msg_type[..] == message::MSG_IMG {
        out.append(message::tr(zh, "[Photo]", "[图片]"));
        if m.file_name.len > 0 { out.push(' '); out.append(m.file_name[..]); }
        return;
    }
    if m.msg_type[..] == message::MSG_FILE {
        out.append(message::tr(zh, "[File]", "[文件]"));
        if m.file_name.len > 0 { out.push(' '); out.append(m.file_name[..]); }
        return;
    }
    if m.msg_type[..] == message::MSG_MERGE {
        out.append(message::tr(zh, "[Chat History]", "[聊天记录]"));
        return;
    }
    message::single_line_preview(m.text[..], out, 200);
    if out.len == 0 { out.append(message::tr(zh, "[Message]", "[消息]")); }
}

fn cancel_voice_state(st: KChatState&) {
    st.voice_phase = voice::PHASE_IDLE;
    st.voice_start_ms = 0;
    st.voice_finalizing_ms = 0;
    st.voice_note_quick_send = false;
    st.voice_hold_mode = false;
    st.voice_discard = false;
    st.voice_send_on_done = false;
    st.voice_levels.clear();
    st.voice_note_owner.clear();
    st.voice_target.clear();
    st.voice_ch_type = 0;
    st.voice_elapsed_sec = 0;
}

fn voice_destination_valid(signed_in: bool, nav: i32, modal: i32, finding: bool, active: bool, same_chat: bool) -> bool
    ensures available: result == (signed_in && nav == NAV_CHATS && modal == MODAL_NONE && !finding && active && same_chat)
{
    return signed_in && nav == NAV_CHATS && modal == MODAL_NONE && !finding && active && same_chat;
}

fn voice_text_room(length: i64, left: i64, right: i64, separator: i64) -> i64
    ensures bounded: result >= 0 && result <= 2048
    ensures valid_range: result == 0 || (left >= 0 && left <= right && right <= length && length <= 2048)
    ensures fits: result == 0 || length - (right - left) + separator + result == 2048
{
    if length < 0 || length > 2048 || left < 0 || right < left || right > length || separator < 0 || separator > 1 { return 0; }
    let room = 2048 - length + (right - left);
    return if room > separator { room - separator } else { 0 };
}

// Ignore stale callbacks without cancelling a newer recording. Consume the current result only once.
fn apply_voice_transcript(st: KChatState&, serial: i64, spoken: const u8[:]) -> bool {
    if !voice::pending_transcript(serial, st.voice_serial, st.voice_phase) { return false; }
    let same_chat = st.active_target.len > 0 && st.active_target[..] == st.voice_target[..] && st.active_ch_type == st.voice_ch_type;
    let should_send = st.voice_send_on_done;
    cancel_voice_state(st);
    if !voice_destination_valid(st.session.active, st.nav, st.modal, st.finding, st.has_active_conv, same_chat) { return false; }
    let clean = trim(spoken);
    if clean.len == 0 {
        notify_toast(st, message::tr(st.zh, "No speech recognized", "未识别到语音内容"));
        return false;
    }
    let left, right = draft_range(st);
    let space = left > 0 && st.in_composer[left - 1] < 128 && st.in_composer[left - 1] != ' ' &&
        st.in_composer[left - 1] != '\n' && clean[0] < 128 && clean[0] != ',' && clean[0] != '.' && clean[0] != '!' && clean[0] != '?';
    let room = voice_text_room(st.in_composer.len, left, right, if space { 1 } else { 0 });
    let take = translator::utf8_safe_cap(clean, room);
    if take == 0 {
        notify_toast(st, message::tr(st.zh, "No room for dictation", "输入框剩余空间不足"));
        return false;
    }
    var insertion: u8[>..] = [];
    if space { insertion.push(' '); }
    insertion.append(clean[..take]);
    if !replace_draft(st, left, right, insertion[..]) { return false; }
    st.mention_start = -1;
    st.mention_cursor = 0;
    st.drafts_dirty = true;
    if st.draft_tr_open || st.voice_auto_translate {
        let tgt = if st.draft_tr_open { st.draft_tr_target } else { 0 };
        let _ = open_draft_translation(st, tgt);
        st.voice_send_on_done = false;
    } else {
        st.voice_send_on_done = should_send && take == clean.len;
    }
    return true;
}

fn set_voice_engine(st: KChatState&, engine: i32) {
    st.voice_engine = if engine >= voice::ENGINE_AUTO && engine <= voice::ENGINE_ZHIPU { engine } else { voice::ENGINE_AUTO };
}

fn set_voice_device(st: KChatState&, dev: const u8[:]) {
    set128(st.voice_device, dev);
}

// ---- Pre-send Composer Quick Translation ----
fn clear_draft_translation(st: KChatState&) {
    st.draft_tr_open = false;
    st.draft_tr_status = translator::STATUS_NONE;
    st.draft_tr_due_ms = 0;
    st.draft_tr_pending = false;
    st.draft_tr_source.clear();
    st.draft_tr_text.clear();
    st.draft_tr_err.clear();
}

fn open_draft_translation(st: KChatState&, target_override: i32 = 0) -> bool {
    let raw = trim(st.in_composer[..]);
    if raw.len == 0 {
        clear_draft_translation(st);
        notify_toast(st, message::tr(st.zh, "Type a message first to translate", "请先输入要翻译的内容"));
        return false;
    }
    let tgt = if target_override == translator::TARGET_EN || target_override == translator::TARGET_ZH || target_override == translator::TARGET_FA {
        target_override
    } else if st.draft_tr_open && (st.draft_tr_target == translator::TARGET_EN || st.draft_tr_target == translator::TARGET_ZH || st.draft_tr_target == translator::TARGET_FA) {
        st.draft_tr_target
    } else {
        translator::detect_target_lang(raw, st.zh, st.lang)
    };
    st.draft_tr_open = true;
    st.draft_tr_target = tgt;
    st.draft_tr_due_ms = 0;
    st.draft_tr_err.clear();
    translator::cpy2048(st.draft_tr_source, raw);
    st.draft_tr_seq += 1;
    if st.demo {
        st.draft_tr_status = translator::STATUS_READY;
        st.draft_tr_pending = false;
        let pfx = if tgt == translator::TARGET_EN { "[EN] " }
            else if tgt == translator::TARGET_FA { "[FA] " }
            else { "[译] " };
        translator::cpy2048(st.draft_tr_text, str(pfx, raw));
        return true;
    }
    st.draft_tr_status = translator::STATUS_LOADING;
    st.draft_tr_pending = true;
    return true;
}

fn apply_draft_translation_result(st: KChatState&, seq: i64, ok: bool, text: const u8[:], err: const u8[:]) -> bool {
    if !st.draft_tr_open || seq != st.draft_tr_seq { return false; }
    st.draft_tr_pending = false;
    if ok && trim(text).len > 0 {
        translator::cpy2048(st.draft_tr_text, trim(text));
        st.draft_tr_err.clear();
        st.draft_tr_status = translator::STATUS_READY;
    } else {
        st.draft_tr_status = translator::STATUS_FAILED;
        translator::cpy128(st.draft_tr_err, if err.len > 0 { err } else { "Translation failed" });
    }
    return true;
}

fn schedule_draft_retranslate(st: KChatState&, now_ms: i64) -> bool {
    if !st.draft_tr_open { return false; }
    let raw = trim(st.in_composer[..]);
    if raw.len == 0 {
        clear_draft_translation(st);
        return true;
    }
    if raw == st.draft_tr_source[..] { return false; }
    st.draft_tr_due_ms = now_ms + 450;
    return false;
}

fn tick_draft_translation(st: KChatState&, now_ms: i64) -> bool {
    if !st.draft_tr_open || st.draft_tr_due_ms <= 0 || now_ms < st.draft_tr_due_ms { return false; }
    st.draft_tr_due_ms = 0;
    let raw = trim(st.in_composer[..]);
    if raw.len == 0 {
        clear_draft_translation(st);
        return true;
    }
    if raw == st.draft_tr_source[..] { return false; }
    return open_draft_translation(st, st.draft_tr_target);
}

fn build_draft_send_text(st: const KChatState&, out: u8[>..]&) -> bool {
    out.clear();
    if st.draft_tr_status != translator::STATUS_READY || trim(st.draft_tr_text[..]).len == 0 { return false; }
    if st.draft_tr_bilingual {
        translator::compose_bilingual(st.in_composer[..], st.draft_tr_text[..], out);
    } else {
        out.append(trim(st.draft_tr_text[..]));
    }
    return out.len > 0;
}

fn replace_draft_with_translation(st: KChatState&) -> bool {
    var next: u8[>..] = [];
    if !build_draft_send_text(st, next) { return false; }
    trim_mentions(st, 0);
    st.in_composer.clear();
    let cap = text_prefix(next[..], 2048);
    if cap > 0 { st.in_composer.append(next[..cap]); }
    reset_cursor(st);
    st.drafts_dirty = true;
    clear_draft_translation(st);
    return true;
}

fn send_draft_translation(st: KChatState&, wsc: ws_client::WsClient&) -> bool {
    var out_txt: u8[>..] = [];
    if !build_draft_send_text(st, out_txt) { return false; }
    var backup: u8[>..] = [];
    backup.append(st.in_composer[..]);
    st.in_composer.clear();
    let cap = text_prefix(out_txt[..], 2048);
    if cap > 0 { st.in_composer.append(out_txt[..cap]); }
    let ok = send_composer(st, wsc);
    if !ok {
        st.in_composer.clear();
        st.in_composer.append(backup[..]);
        return false;
    }
    clear_draft_translation(st);
    return true;
}
