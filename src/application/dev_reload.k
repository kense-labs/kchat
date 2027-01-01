// KChat Application Layer: Debug Launch & Stateful Dev-Mode Page Hot Reload.
// Active only when --dev / --debug is enabled. Preserves live navigation, active
// conversation, modal, pay asset, theme, and composer draft across hot rebuilds.

namespace dev_reload;

import std;
import os;
import src.domain.crypto_pay;
import src.domain.json_codec;
import src.application.chat_state;
import src.infrastructure.ws_client;

// Dedicated exit status telling scripts/dev.sh --hot-reload to immediately relaunch
// the freshly built binary and restore the saved page snapshot.
const EXIT_HOT_RELOAD: i32 = 75;

fn parse_page_arg(name: const u8[:]) -> i32
    ensures valid_or_none: result == -1 || result == chat_state::NAV_CHATS || result == chat_state::NAV_CONTACTS || result == chat_state::NAV_WALLET
{
    if name == "chats" || name == "chat" { return chat_state::NAV_CHATS; }
    if name == "contacts" || name == "friends" || name == "groups" { return chat_state::NAV_CONTACTS; }
    if name == "wallet" || name == "pay" { return chat_state::NAV_WALLET; }
    return -1;
}

fn parse_modal_arg(name: const u8[:]) -> i32
    ensures valid_or_none: result == -1 || (result >= chat_state::MODAL_CREATE_GRP && result <= chat_state::MODAL_WALLET_SUMMARY)
{
    if name == "red-packet" || name == "red_packet" || name == "rp" { return chat_state::MODAL_SEND_RED_PACKET; }
    if name == "transfer" || name == "tx" { return chat_state::MODAL_SEND_TRANSFER; }
    if name == "wallet" { return chat_state::MODAL_WALLET_SUMMARY; }
    if name == "create-group" || name == "group" { return chat_state::MODAL_CREATE_GRP; }
    if name == "invite" { return chat_state::MODAL_INVITE; }
    if name == "favorites" || name == "fav" { return chat_state::MODAL_FAVORITES; }
    return -1;
}

fn serialize_state(st: const chat_state::KChatState&, active_field: i32, out: u8[>..]&) {
    out.clear();
    out.push('{');
    json_codec::jb_i64(out, "nav", st.nav, false);
    json_codec::jb_i64(out, "contacts_tab", st.contacts_tab, true);
    json_codec::jb_str(out, "active_target", st.active_target[..], true);
    json_codec::jb_i64(out, "active_ch_type", st.active_ch_type, true);
    json_codec::jb_i64(out, "modal", st.modal, true);
    json_codec::jb_i64(out, "pay_asset", st.pay_asset, true);
    json_codec::jb_i64(out, "pay_kind", st.pay_kind, true);
    json_codec::jb_bool(out, "inspector_open", st.inspector_open, true);
    json_codec::jb_bool(out, "finding", st.finding, true);
    json_codec::jb_bool(out, "dark", st.dark, true);
    json_codec::jb_bool(out, "zh", st.zh, true);
    json_codec::jb_i64(out, "active_field", active_field, true);
    json_codec::jb_str(out, "draft", st.in_composer[..], true);
    out.push('}');
}

fn apply_state(st: chat_state::KChatState&, wsc: ws_client::WsClient&, active_field: i32&, raw: const u8[:]) -> bool {
    if raw.len < 2 || raw[0] != '{' { return false; }
    let nav = json_codec::body_i64(raw, "nav", -1) as! i32;
    if nav == chat_state::NAV_CHATS || nav == chat_state::NAV_CONTACTS || nav == chat_state::NAV_WALLET {
        st.nav = nav;
    }
    let ctab = json_codec::body_i64(raw, "contacts_tab", -1) as! i32;
    if ctab >= 0 && ctab <= 3 { st.contacts_tab = ctab; }

    var tgt: u8[>..] = [];
    let ch_type = json_codec::body_i64(raw, "active_ch_type", 0) as! i32;
    if json_codec::body_str(raw, "active_target", tgt) && tgt.len > 0 && (ch_type == 1 || ch_type == 2) {
        chat_state::select_conversation(st, wsc, tgt[..], ch_type);
    }

    let modal = json_codec::body_i64(raw, "modal", 0) as! i32;
    if modal >= chat_state::MODAL_NONE && modal <= chat_state::MODAL_WALLET_SUMMARY {
        st.modal = modal;
    }
    let pa = json_codec::body_i64(raw, "pay_asset", -1) as! i32;
    if crypto_pay::valid_asset(pa) { st.pay_asset = pa; }
    let pk = json_codec::body_i64(raw, "pay_kind", -1) as! i32;
    if pk == crypto_pay::RP_LUCKY || pk == crypto_pay::RP_EQUAL { st.pay_kind = pk; }

    st.inspector_open = json_codec::body_bool(raw, "inspector_open", st.inspector_open);
    st.finding = json_codec::body_bool(raw, "finding", st.finding);
    st.dark = json_codec::body_bool(raw, "dark", st.dark);
    st.zh = json_codec::body_bool(raw, "zh", st.zh);

    let fld = json_codec::body_i64(raw, "active_field", -1) as! i32;
    if fld >= 0 && fld <= 64 { active_field = fld; }

    var draft: u8[>..] = [];
    if json_codec::body_str(raw, "draft", draft) && draft.len > 0 {
        st.in_composer.clear();
        let take = if draft.len > 2048 { 2048 } else { draft.len };
        st.in_composer.append(draft[..take]);
        chat_state::reset_cursor(st);
    }
    return true;
}

fn save_snapshot(path: const u8[:], st: const chat_state::KChatState&, active_field: i32) -> bool {
    if path.len == 0 { return false; }
    var buf: u8[>..] = [];
    serialize_state(st, active_field, buf);
    return write_file(path, buf[..]);
}

fn load_snapshot(path: const u8[:], st: chat_state::KChatState&, wsc: ws_client::WsClient&, active_field: i32&) -> bool {
    if path.len == 0 { return false; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) || raw.len == 0 { return false; }
    let _ = os::delete_file(path);
    return apply_state(st, wsc, active_field, raw[..]);
}

fn read_signal(path: const u8[:], out: u8[>..]&) {
    out.clear();
    if path.len == 0 { return; }
    let _ = read_file(path, out);
}

fn signal_changed(path: const u8[:], last_sig: const u8[:]) -> bool {
    if path.len == 0 { return false; }
    var cur: u8[>..] = [];
    if !read_file(path, cur) || cur.len == 0 { return false; }
    return cur[..] != last_sig;
}
