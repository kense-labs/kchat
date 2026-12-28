// KChat Mobile Domain Layer (ZERO I/O):
// Formally verified mobile navigation stack, safe-area & soft-keyboard viewport layout,
// touch gesture classification, inertial scroll physics, and bounded image LRU cache policy.

namespace mobile_nav;

import std;

// Screen routes
const SCREEN_AUTH:            i32 = 0;
const SCREEN_TABS:            i32 = 1;
const SCREEN_CHAT:            i32 = 2;
const SCREEN_SERVER_CFG:      i32 = 3;
const SCREEN_SEARCH:          i32 = 4;
const SCREEN_GROUP_INFO:      i32 = 5;
const SCREEN_IMAGE_VIEWER:    i32 = 6;
const SCREEN_CREATE_GRP:      i32 = 7;
const SCREEN_ADD_FRIEND:      i32 = 8;
const SCREEN_SETTINGS_DETAIL: i32 = 9;
const SCREEN_PROFILE_CARD:    i32 = 10;
const SCREEN_CHAT_INFO:       i32 = 11;
const SCREEN_FAVORITES:       i32 = 12;
const SCREEN_SESSIONS:        i32 = 13;
const SCREEN_FORWARD_PICK:    i32 = 14;
const SCREEN_MERGED_VIEW:     i32 = 15;
const SCREEN_QR_CARD:         i32 = 16;
const SCREEN_BLOCKED:         i32 = 17;
const SCREEN_MESSAGE_DETAILS: i32 = 18;
const SCREEN_MEMBERS: i32 = 19;
const SCREEN_DOCUMENT:        i32 = 20;
const SCREEN_FEEDBACK:        i32 = 21;
const SCREEN_TRADE:           i32 = 22;
const SCREEN_MENTIONS:        i32 = 23;
const SCREEN_GROUP_EDIT:      i32 = 24;
const SCREEN_MAX_ID:          i32 = 24;

// Hold-to-Talk voice gesture zones (WeChat physical drag-to-cancel / drag-to-transcribe)
const VOICE_HOLD_IDLE:   i32 = 0;
const VOICE_HOLD_RECORD: i32 = 1;
const VOICE_HOLD_CANCEL: i32 = 2;
const VOICE_HOLD_ASR:    i32 = 3;

// Bottom navigation tabs (when SCREEN_TABS is active — WeChat 4-tab rhythm)
const TAB_CHATS:    i32 = 0;
const TAB_CONTACTS: i32 = 1;
const TAB_ACTIVITY: i32 = 2;
const TAB_ME:       i32 = 3;

// Touch phases (matching KMOB v3 Android/iOS host ABI)
const TOUCH_DOWN:   i32 = 0;
const TOUCH_MOVE:   i32 = 1;
const TOUCH_UP:     i32 = 2;
const TOUCH_CANCEL: i32 = 3;

// Gesture classification outcomes
const GESTURE_NONE:       i32 = 0;
const GESTURE_TAP:        i32 = 1;
const GESTURE_LONG_PRESS: i32 = 2;
const GESTURE_SCROLL:     i32 = 3;

// Bounded constants
const NAV_MAX_DEPTH:    i32 = 8;
const IMG_MAX_SLOTS:    i32 = 120; // leaves headroom inside Android's 128-entry Bitmap LRU
const HEADER_H_PT:      i32 = 52;
const TABBAR_H_PT:      i32 = 58;
const COMPOSER_MIN_PT:  i32 = 58;
const COMPOSER_MAX_PT:  i32 = 224; // editor plus optional strips share this budget
const COMPOSER_INPUT_MIN_PT: i32 = 38;
const COMPOSER_INPUT_MAX_PT: i32 = 82;

struct NavStack {
    items: i32[8] = [0; 8],
    depth: i32 = 1,
}

struct ChatLayout {
    header_y:    i32 = 0,
    header_h:    i32 = 52,
    list_y:      i32 = 52,
    list_h:      i32 = 0,
    composer_y:  i32 = 0,
    composer_h:  i32 = 58,
    bottom_pad:  i32 = 0,
}

struct ImgSlot {
    key:      u8[..128] = "",
    image_id: i32       = 0,
    last_seq: i64       = 0,
    ready:    bool      = false,
    loading:  bool      = false,
    retry_ms: i64       = 0,
}

struct ImgLru {
    slots:    ImgSlot[120] = [ImgSlot { .. }; 120],
    count:    i32          = 0,
    next_id:  i32          = 1,
    next_seq: i64          = 1,
}

// --- Formally Verified Domain Contracts (Native K Builtin SMT) ---

fn is_valid_screen(s: i32) -> bool
    ensures exact: result == (s >= 0 && s <= SCREEN_MAX_ID)
{
    return s >= 0 && s <= SCREEN_MAX_ID;
}

// Classify physical finger offset while holding "按住说话":
// - Slide up >= 48dp -> Cancel zone
// - Slide right >= 64dp -> Voice-to-Text / Translate (ASR) zone
// - Otherwise -> Normal voice clip recording
// Explicit targets take precedence over the direction of the drag.
fn voice_target(zone: i32, left: bool, right: bool) -> i32
    requires valid: zone >= VOICE_HOLD_RECORD && zone <= VOICE_HOLD_ASR
    ensures cancel: !left || result == VOICE_HOLD_CANCEL
    ensures text: left || !right || result == VOICE_HOLD_ASR
    ensures gesture: left || right || result == zone
{
    if left { return VOICE_HOLD_CANCEL; }
    if right { return VOICE_HOLD_ASR; }
    return zone;
}

fn classify_voice_hold_zone(dx: i32, dy: i32) -> i32
    requires bounded_d: dx >= -4096 && dx <= 4096 && dy >= -4096 && dy <= 4096
    ensures valid_zone: result >= VOICE_HOLD_RECORD && result <= VOICE_HOLD_ASR
    ensures up_cancels: !(dy <= -48) || result == VOICE_HOLD_CANCEL
    ensures right_transcribes: !(dy > -48 && dx >= 64) || result == VOICE_HOLD_ASR
{
    if dy <= -48 { return VOICE_HOLD_CANCEL; }
    if dx >= 64 { return VOICE_HOLD_ASR; }
    return VOICE_HOLD_RECORD;
}

// Clamp horizontal swipe-left reveal distance on conversation rows (0 = closed, max_w = open).
fn clamp_swipe_reveal(offset: i32, max_w: i32) -> i32
    requires valid_max: max_w >= 0 && max_w <= 360
    ensures lower: result >= 0
    ensures upper: result <= max_w
{
    if offset < 0 { return 0; }
    if offset > max_w { return max_w; }
    return offset;
}

// Snap swipe reveal open or closed based on midpoint threshold.
fn snap_swipe_reveal(offset: i32, max_w: i32) -> i32
    requires valid_max: max_w >= 0 && max_w <= 360
    ensures binary_snap: result == 0 || result == max_w
{
    if max_w == 0 { return 0; }
    if offset >= (max_w + 1) / 2 { return max_w; }
    return 0;
}

// Group avatar collage column count (1 for <=1 face, 2 for 2..4 faces, 3 for 5..9 faces).
fn group_collage_cols(member_count: i32) -> i32
    ensures valid_cols: result >= 1 && result <= 3
    ensures small_is_two: !(member_count >= 2 && member_count <= 4) || result == 2
    ensures large_is_three: !(member_count >= 5) || result == 3
{
    if member_count <= 1 { return 1; }
    if member_count <= 4 { return 2; }
    return 3;
}

fn conversation_row_height(compact: bool) -> i32
    ensures regular_row: compact || result == 72
    ensures compact_row: !compact || result == 64
    ensures avatar_and_badge_fit: result >= 60
{
    return if compact { 64 } else { 72 };
}

fn message_spacing(compact: bool) -> i32
    ensures regular_gap: compact || result == 14
    ensures compact_gap: !compact || result == 8
{
    return if compact { 8 } else { 14 };
}

// Clamp mobile font scale level (0=small, 1=standard, 2=large).
fn clamp_font_level(level: i32) -> i32
    ensures valid_lvl: result >= 0 && result <= 2
    ensures preserves: !(level >= 0 && level <= 2) || result == level
{
    if level < 0 { return 0; }
    if level > 2 { return 2; }
    return level;
}

// Keep the native message editor large enough for wrapped text while bounding
// it so a long draft cannot hide the conversation or the send controls.
fn clamp_composer_input_height(measured_h: i32) -> i32
    ensures short_input: measured_h >= COMPOSER_INPUT_MIN_PT - 8 || result == COMPOSER_INPUT_MIN_PT
    ensures long_input: measured_h <= COMPOSER_INPUT_MAX_PT - 8 || result == COMPOSER_INPUT_MAX_PT
    ensures lower: result >= COMPOSER_INPUT_MIN_PT
    ensures upper: result <= COMPOSER_INPUT_MAX_PT
    ensures preserves_in_range: !(measured_h >= COMPOSER_INPUT_MIN_PT - 8 && measured_h <= COMPOSER_INPUT_MAX_PT - 8) || result == measured_h + 8
{
    if measured_h < COMPOSER_INPUT_MIN_PT - 8 { return COMPOSER_INPUT_MIN_PT; }
    if measured_h > COMPOSER_INPUT_MAX_PT - 8 { return COMPOSER_INPUT_MAX_PT; }
    return measured_h + 8;
}

fn clamp_tab(t: i32) -> i32
    ensures lower: result >= 0
    ensures upper: result <= 3
    ensures preserves: !(t >= 0 && t <= 3) || result == t
{
    if t < 0 { return 0; }
    if t > 3 { return 3; }
    return t;
}

fn chat_row_limit(offset: i64, height: i64) -> i64
    requires offset_range: offset >= 0 && offset <= 2147483647
    requires viewport: height >= 0 && height <= 4096
    ensures overscan: result >= 8
    ensures covers_viewport: result * 30 >= offset + height
{
    let distance = offset;
    return distance / 30 + height / 30 + 10;
}

fn clamp_scroll(y: i32, max_y: i32) -> i32
    requires non_neg_max: max_y >= 0
    ensures lower: result >= 0
    ensures upper: result <= max_y
{
    if y < 0 { return 0; }
    if y > max_y { return max_y; }
    return y;
}

fn decay_vel_16ms(vel: i32) -> i32
    requires bounded_vel: vel >= -4000 && vel <= 4000
    ensures shrinks_pos: vel <= 0 || result < vel
    ensures shrinks_neg: vel >= 0 || result > vel
{
    if vel > -2 && vel < 2 { return 0; }
    return (vel * 88) / 100;
}

fn clamp_pinch_scale(scale_milli: i32) -> i32
    ensures lower: result >= 500
    ensures upper: result <= 4000
    ensures preserves: !(scale_milli >= 500 && scale_milli <= 4000) || result == scale_milli
{
    if scale_milli < 500 { return 500; }
    if scale_milli > 4000 { return 4000; }
    return scale_milli;
}

fn classify_touch_end(dx: i32, dy: i32, held_ms: i32, moved_far: bool) -> i32
    requires non_neg_held: held_ms >= 0 && held_ms <= 600000
    ensures valid_gesture: result >= GESTURE_NONE && result <= GESTURE_SCROLL
    ensures moved_is_scroll: !moved_far || result == GESTURE_SCROLL
{
    if moved_far { return GESTURE_SCROLL; }
    if dx < -12 || dx > 12 || dy < -12 || dy > 12 { return GESTURE_SCROLL; }
    if held_ms >= 420 { return GESTURE_LONG_PRESS; }
    return GESTURE_TAP;
}

// Compute chat room vertical layout guaranteeing zero overlap with top notch/status bar
// and keeping the composer strictly docked above the live Android IME soft keyboard.
fn nonnegative_gap(high: i32, low: i32) -> i32
    requires non_negative_inputs: high >= 0 && low >= 0
    ensures lower: result >= 0
    ensures within_high: result <= high
    ensures exact_gap: (high > low && result == high - low) || (high <= low && result == 0)
{
    if high > low { return high - low; }
    return 0;
}

fn keyboard_top(view_h: i32, safe_bottom: i32, kb_h: i32) -> i32
    requires dimensions: view_h >= 0 && safe_bottom >= 0 && kb_h >= 0
    ensures bounds: result >= 0 && result <= view_h
    ensures keyboard: kb_h > view_h || result <= view_h - kb_h
    ensures dock: result == 0 || result == view_h - kb_h || result == view_h - safe_bottom
{
    let inset = if kb_h > safe_bottom { kb_h } else { safe_bottom };
    if inset >= view_h { return 0; }
    return view_h - inset;
}

fn composer_origin(bottom: i32, height: i32) -> i32
    requires available: bottom >= 0 && height >= 0
    ensures bounded: result >= 0 && result <= bottom
    ensures fits: bottom < height || result == bottom - height
    ensures cropped: bottom >= height || result == 0
{
    if bottom < height { return 0; }
    return bottom - height;
}

fn compute_chat_layout(view_h: i32, safe_top: i32, bottom: i32, composer_h: i32) -> ChatLayout
    requires valid_vh: view_h >= 160 && view_h <= 4096
    requires valid_st: safe_top >= 0 && safe_top <= 160
    requires valid_bottom: bottom >= 0 && bottom <= view_h
    requires valid_ch: composer_h >= COMPOSER_MIN_PT && composer_h <= COMPOSER_MAX_PT
    ensures header_below_notch: result.header_y == safe_top
    ensures list_starts_after_header: result.list_y == result.header_y + result.header_h
    ensures list_non_neg: result.list_h >= 0
    ensures docked: result.composer_y + result.composer_h + result.bottom_pad == view_h
    ensures respects_keyboard: result.composer_y + result.composer_h == bottom
    ensures composer_above_bottom: result.composer_y + result.composer_h <= view_h
{
    let hy = safe_top;
    let hh = HEADER_H_PT;
    let ly = hy + hh;
    // Keep the editor pinned even when a landscape keyboard leaves no list space.
    let cy = composer_origin(bottom, composer_h);
    let lh = nonnegative_gap(cy, ly);
    let actual_h = bottom - cy;
    let bottom_inset = view_h - bottom;
    return ChatLayout {
        header_y: hy,
        header_h: hh,
        list_y: ly,
        list_h: lh,
        composer_y: cy,
        composer_h: actual_h,
        bottom_pad: bottom_inset,
    };
}

fn nav_reset(nav: NavStack&, root_screen: i32) {
    nav.items[0] = if is_valid_screen(root_screen) { root_screen } else { SCREEN_AUTH };
    nav.depth = 1;
}

fn nav_current(nav: const NavStack&) -> i32 {
    if nav.depth <= 0 { return SCREEN_AUTH; }
    let idx = if nav.depth > NAV_MAX_DEPTH { NAV_MAX_DEPTH - 1 } else { nav.depth - 1 };
    return nav.items[idx];
}

// Header and edge navigation leave the conversation, even with the IME open.
// A modal or multi-selection must be resolved before leaving the room.
fn chat_up_allowed(screen: i32, depth: i32, modal: bool, selecting: bool) -> bool
    ensures chat_only: !result || screen == SCREEN_CHAT
    ensures has_parent: !result || (depth > 1 && depth <= NAV_MAX_DEPTH)
    ensures modal_blocks: !modal || !result
    ensures selection_blocks: !selecting || !result
    ensures available: screen != SCREEN_CHAT || depth <= 1 || depth > NAV_MAX_DEPTH || modal || selecting || result
{
    return screen == SCREEN_CHAT && depth > 1 && depth <= NAV_MAX_DEPTH && !modal && !selecting;
}

fn nav_can_pop(nav: const NavStack&) -> bool {
    return nav.depth > 1;
}

fn nav_push(nav: NavStack&, screen: i32) -> bool {
    if !is_valid_screen(screen) { return false; }
    if nav_current(nav) == screen { return true; }
    if nav.depth >= NAV_MAX_DEPTH {
        nav.items[NAV_MAX_DEPTH - 1] = screen;
        return true;
    }
    let idx = if nav.depth < 0 { 0 } else { nav.depth };
    nav.items[idx] = screen;
    nav.depth = idx + 1;
    return true;
}

fn nav_pop(nav: NavStack&) -> bool {
    if nav.depth <= 1 { return false; }
    nav.depth -= 1;
    return true;
}

// Pure-K UTF-8 text height fallback for headless/non-Android previews (matches ~1.35x line height).
fn estimate_text_size_pt(text: const u8[:], font_pt: i32, max_w: i32, out_w: i32&, out_h: i32&) {
    let fpt = if font_pt < 10 { 10 } else if font_pt > 48 { 48 } else { font_pt };
    let mw = if max_w < 32 { 32 } else { max_w };
    let line_h = (fpt * 14) / 10 + 2;
    var lines: i32 = 1;
    var cur_w: i32 = 0;
    var peak_w: i32 = 0;
    var i: i64 = 0;
    while i < text.len {
        let b = text[i];
        if b == '\n' {
            if cur_w > peak_w { peak_w = cur_w; }
            cur_w = 0;
            lines += 1;
            i += 1;
            continue;
        }
        var cw: i32 = (fpt * 52) / 100;
        var adv: i64 = 1;
        if b >= 0xf0 {
            cw = fpt + 1;
            adv = 4;
        } else if b >= 0xe0 {
            cw = (fpt * 92) / 100;
            adv = 3;
        } else if b >= 0xc0 {
            cw = (fpt * 65) / 100;
            adv = 2;
        } else if b == ' ' {
            cw = (fpt * 32) / 100;
        }
        if cur_w + cw > mw && cur_w > 0 {
            if cur_w > peak_w { peak_w = cur_w; }
            cur_w = cw;
            lines += 1;
        } else {
            cur_w += cw;
        }
        i += adv;
    }
    if cur_w > peak_w { peak_w = cur_w; }
    if peak_w > mw { peak_w = mw; }
    if peak_w < 1 { peak_w = 1; }
    out_w = peak_w;
    out_h = lines * line_h;
}

// Build MetaMask Mobile universal dApp deep-link from a KChat wallet connect URL.
// Example: https://212.74.39.37/kchat/v1/auth/wallet/connect?... -> https://link.metamask.io/dapp/212.74.39.37/kchat/v1/auth/wallet/connect?...
// Rejects plaintext http:// loopback/LAN targets because MetaMask Universal Links force HTTPS.
fn build_metamask_dapp_url(connect_url: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let u = trim(connect_url);
    if u.len < 8 { return false; }
    var rest = u;
    var is_plain_http = false;
    if starts_with(u, "https://") {
        rest = u[8..];
    } else if starts_with(u, "http://") {
        rest = u[7..];
        is_plain_http = true;
    } else {
        return false;
    }
    if rest.len == 0 { return false; }
    if is_plain_http && (starts_with(rest, "localhost") || starts_with(rest, "127.") ||
                         starts_with(rest, "10.") || starts_with(rest, "192.168.")) {
        return false;
    }
    out.append("https://link.metamask.io/dapp/");
    out.append(rest);
    return true;
}

// Bounded image LRU lookup / allocation (returns image_id 1..120, optionally outputs evicted image_id > 0).
fn lru_find(lru: const ImgLru&, key: const u8[:]) -> i64 {
    if key.len == 0 { return -1; }
    for i in lru.count {
        if lru.slots[i].key[..] == key { return i as i64; }
    }
    return -1;
}

fn lru_clear(lru: ImgLru&) {
    lru.count = 0;
    lru.next_id = 1;
    lru.next_seq = 1;
}

fn lru_touch_or_alloc(lru: ImgLru&, key: const u8[:], evicted_id: i32&) -> i64 {
    evicted_id = 0;
    let existing = lru_find(lru, key);
    if existing >= 0 {
        lru.next_seq += 1;
        lru.slots[existing].last_seq = lru.next_seq;
        return existing;
    }
    lru.next_seq += 1;
    let seq = lru.next_seq;
    let cap_k = if key.len > 128 { 128 } else { key.len };
    if lru.count < IMG_MAX_SLOTS {
        let idx = lru.count;
        let id = lru.next_id;
        lru.next_id += 1;
        var sl = ImgSlot { image_id: id, last_seq: seq, ready: false, loading: false, .. };
        sl.key.append(key[..cap_k]);
        lru.slots[idx] = sl;
        lru.count = idx + 1;
        return idx as i64;
    }
    var victim: i64 = 0;
    var best_seq = lru.slots[0].last_seq;
    for i in 1..lru.count {
        if lru.slots[i].last_seq < best_seq {
            best_seq = lru.slots[i].last_seq;
            victim = i;
        }
    }
    evicted_id = lru.slots[victim].image_id;
    let reuse_id = lru.slots[victim].image_id;
    var sl = ImgSlot { image_id: reuse_id, last_seq: seq, ready: false, loading: false, .. };
    sl.key.append(key[..cap_k]);
    lru.slots[victim] = sl;
    return victim;
}

fn lru_insert(lru: ImgLru&, key: const u8[:], ready: bool, evicted_id: i32&) -> i32 {
    if key.len == 0 { evicted_id = 0; return 0; }
    let idx = lru_touch_or_alloc(lru, key, evicted_id);
    if idx < 0 || idx >= IMG_MAX_SLOTS { return 0; }
    lru.slots[idx].ready = ready;
    lru.slots[idx].loading = !ready;
    return lru.slots[idx].image_id;
}

fn may_manage_member(role: i32, other: i32, same: bool, owner_only: bool) -> bool
    ensures rank: !result || (role > other && other >= 0 && role <= 2)
    ensures no_self: !same || !result
    ensures ownership: !result || !owner_only || role == 2
    ensures allowed: result == (!same && other >= 0 && role > other && role <= 2 && (!owner_only || role == 2))
{
    return !same && other >= 0 && role > other && role <= 2 && (!owner_only || role == 2);
}

fn strip_room(available: i32, input_h: i32) -> i32
    requires editor: input_h >= COMPOSER_INPUT_MIN_PT && input_h <= COMPOSER_INPUT_MAX_PT
    ensures nonnegative: result >= 0
    ensures bounded: result + input_h + 20 <= COMPOSER_MAX_PT
    ensures cropped: available >= input_h + 20 || result == 0
    ensures exact: !(available >= input_h + 20 && available <= COMPOSER_MAX_PT) || result + input_h + 20 == available
    ensures full: available <= COMPOSER_MAX_PT || result + input_h + 20 == COMPOSER_MAX_PT
{
    if available <= input_h + 20 { return 0; }
    if available > COMPOSER_MAX_PT { return COMPOSER_MAX_PT - input_h - 20; }
    return available - input_h - 20;
}

// The chat offset counts points from the bottom. Compensate only for
// newly appended rows behind the reader, using wide math before clamping.
fn anchored_scroll(offset: i32, added: i32, limit: i32) -> i32
    requires offsets: offset >= 0 && added >= 0 && limit >= 0
    ensures bounded: result >= 0 && result <= limit
    ensures tail: offset > 2 || result == 0
    ensures anchored: !(offset > 2 && offset <= limit && added <= limit - offset) || result == offset + added
    ensures capped: !(offset > 2 && (offset > limit || added > limit - offset)) || result == limit
{
    if offset <= 2 { return 0; }
    if offset > limit || added > limit - offset { return limit; }
    return offset + added;
}

fn history_scope(chat: bool, details: bool, active: bool) -> bool
    ensures exact: result == (active && (chat || details))
{
    return active && (chat || details);
}

fn rotate_photo(turns: i32) -> i32
    requires valid_rotation: turns >= 0 && turns <= 3
    ensures in_range: result >= 0 && result <= 3
    ensures clockwise: turns == 3 || result == turns + 1
    ensures reset: (result == 0) == (turns == 3)
{
    if turns == 3 { return 0; }
    return turns + 1;
}

fn valid_photo_action(action: i32, size: i64) -> bool
    ensures allowed: result == ((action == 1 || action == 2 || action == 3) && size > 0 && size <= 16777216)
{
    return action >= 1 && action <= 3 && size > 0 && size <= 16777216;
}

fn can_export_photo(viewer: bool, visible: bool, same: bool, bytes: i64) -> bool
    ensures exact: result == (viewer && visible && same && bytes > 0)
    ensures identity: !same || !result || visible
{
    return viewer && visible && same && bytes > 0;
}

// Reconstruct the bottom offset from the saved top edge of a visible row.
// Widen before addition so even an extreme stored coordinate can be clamped.
fn restored_offset(below: i32, height: i32, top: i32, viewport: i32, limit: i32) -> i32
    requires nonnegative: below >= 0 && height >= 0 && viewport >= 0 && limit >= 0
    ensures bounded: result >= 0 && result <= limit
    ensures position: result == 0 || result == limit || result == (below as i64) + height + top - viewport
    ensures lower: result != 0 || limit == 0 || (below as i64) + height + top - viewport <= 0
    ensures upper: result != limit || limit == 0 || (below as i64) + height + top - viewport >= limit
{
    let offset = (below as i64) + height + top - viewport;
    if offset <= 0 { return 0; }
    if offset >= limit { return limit; }
    return offset as! i32;
}
