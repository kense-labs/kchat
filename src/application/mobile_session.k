// Translate mobile navigation and lifecycle into the shared read-receipt policy.
namespace mobile_session;

import std;
import src.domain.mobile_nav;
import src.application.chat_state;
import src.infrastructure.ws_client;

fn chat_visible(in_chat: bool, background: bool, covered: bool) -> bool
    ensures exact: result == (in_chat && !background && !covered)
    ensures hidden: !(background || covered) || !result
{
    return in_chat && !background && !covered;
}

fn above_tail(offset: i32, jumping: bool) -> bool
    ensures exact: result == (jumping || offset > 2)
{
    return jumping || offset > 2;
}

// Apply before draining socket frames. A selected conversation can remain
// active behind another route or while the Android activity is paused.
fn update_visibility(st: chat_state::KChatState&, screen: i32, background: bool, covered: bool, offset: i32, jumping: bool) {
    if screen == mobile_nav::SCREEN_CHAT { st.nav = chat_state::NAV_CHATS; }
    st.window_focused = chat_visible(screen == mobile_nav::SCREEN_CHAT,background,covered);
    st.reading_older = above_tail(offset,jumping);
}

fn may_redial(active: bool, demo: bool, connected: bool, dialing: bool, handshaken: bool) -> bool
    ensures exact: result == (active && !demo && !connected && !dialing && !handshaken)
    ensures single_attempt: !(dialing || handshaken || connected) || !result
{
    return active && !demo && !connected && !dialing && !handshaken;
}

fn retry_now(st: chat_state::KChatState&, ws: ws_client::WsClient&) -> bool {
    if !may_redial(st.session.active, st.demo, st.ws_connected || ws.connected, ws.dial_thread >= 0, ws.handshaken) { return false; }
    return chat_state::request_reconnect(st,ws);
}

fn notify_outside_chat(visible: bool, current: bool, quiet: bool, pending: bool) -> bool
    ensures exact: result == (pending && !quiet && !(visible && current))
{
    return pending && !quiet && !(visible && current);
}

fn valid_recipient(active: bool, size: i64, channel: i32) -> bool
    ensures exact: result == (active && size > 0 && size <= 128 && (channel == 1 || channel == 2))
{
    return active && size > 0 && size <= 128 && (channel == 1 || channel == 2);
}

// The picker is a snapshot. Check identity again at confirmation, never
// dereference a row number against a newly sorted live inbox.
fn recipient_available(st: const chat_state::KChatState&, target: const u8[:], channel: i32) -> bool {
    if !valid_recipient(st.session.active,target.len,channel) { return false; }
    for c in st.conversations {
        if c.channel_type == channel && c.target_id[..] == target { return true; }
    }
    if channel == 1 {
        for f in st.friends { if f.user_id[..] == target { return true; } }
    } else {
        for group in st.groups { if group.group_id[..] == target { return true; } }
    }
    return false;
}

fn confirm_logout(active: bool, foreground: bool, on_profile_tab: bool, same_account: bool, same_login: bool) -> bool
    ensures exact: result == (active && foreground && on_profile_tab && same_account && same_login)
    ensures reject_stale: (same_account && same_login) || !result
    ensures visible: !result || (foreground && on_profile_tab)
{
    return active && foreground && on_profile_tab && same_account && same_login;
}

fn current_reply(active: bool, generation: i64, reply: i64) -> bool
    ensures exact: result == (active && generation >= 0 && reply == generation)
{
    return active && generation >= 0 && reply == generation;
}

// Only a second Back press within the visible warning window may leave with unsent files.
fn warn_before_exit(count: i64, warned_ms: i64, now_ms: i64) -> bool
    ensures no_files: count > 0 || !result
    ensures first_warning: count <= 0 || warned_ms > 0 || result
    ensures confirmed: result || count <= 0 || (warned_ms > 0 && now_ms >= warned_ms && now_ms - warned_ms <= 2500)
{
    if count <= 0 { return false; }
    if warned_ms <= 0 || now_ms < warned_ms { return true; }
    return now_ms - warned_ms > 2500;
}
