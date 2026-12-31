// Phone-side QR desktop-login use case. Origin checks happen before any request.

namespace mobile_qr_login;

import std;
import src.domain.message;
import src.domain.qr_login_payload;
import src.application.chat_state;
import src.infrastructure.async_net;

const ACCEPT: i32 = 0;
const REJECT_PAYLOAD: i32 = 1;
const REJECT_ORIGIN: i32 = 2;
const REJECT_OFFLINE: i32 = 3;
const REJECT_SCAN: i32 = 4;

struct Flow {
    decode_seq: i64 = 0,
    scan_seq: i64 = 0,
    authorizing: bool = false,
    ticket: u8[..32] = "",
    device: u8[..64] = "",
    origin: u8[..256] = "",
    verify: u8[..8] = "",
    expires_time: i64 = 0,
    status: u8[..128] = "",
}

fn origin_gate(origin_len: i64, matched: bool) -> bool
    ensures empty_ok: origin_len != 0 || result
    ensures matched_ok: !matched || result
    ensures reject_foreign: !result == (origin_len != 0 && !matched)
{
    return origin_len == 0 || matched;
}

fn origin_allowed(origin: const u8[:], server_url: const u8[:]) -> bool {
    return origin_gate(origin.len, qr_login_payload::same_origin(origin, server_url));
}

fn inspect_text(text: const u8[:], server_url: const u8[:], ticket_out: u8[>..]&, origin_out: u8[>..]&) -> i32 {
    ticket_out.clear();
    origin_out.clear();
    if !qr_login_payload::parse_payload(text, ticket_out, origin_out) {
        ticket_out.clear();
        origin_out.clear();
        return REJECT_PAYLOAD;
    }
    if !origin_allowed(origin_out[..], server_url) {
        ticket_out.clear();
        origin_out.clear();
        return REJECT_ORIGIN;
    }
    return ACCEPT;
}

fn request_phone(w: async_net::Worker&, st: const chat_state::KChatState&, kind: i32, ticket_id: const u8[:]) -> bool {
    if !st.session.active || ticket_id.len == 0 || st.session.authorization.len == 0 { return false; }
    // The phone token is sent only to the logged-in server, never to a QR origin.
    return async_net::request_qr_phone(w, kind, st.session.server_url[..], st.session.app_key[..],
                                       st.session.authorization[..], ticket_id);
}

fn clear_confirm(flow: Flow&) {
    flow.authorizing = false;
    flow.ticket.clear();
    flow.device.clear();
    flow.origin.clear();
    flow.verify.clear();
    flow.expires_time = 0;
}

fn set_status(flow: Flow&, text: const u8[:]) {
    flow.status.clear();
    flow.status.append(text);
}

fn start_scan(flow: Flow&, w: async_net::Worker&, st: const chat_state::KChatState&, text: const u8[:]) -> i32 {
    var ticket: u8[>..] = [];
    var origin: u8[>..] = [];
    let verdict = inspect_text(text, st.session.server_url[..], ticket, origin);
    if verdict != ACCEPT { return verdict; }
    if !request_phone(w, st, async_net::REQ_QR_SCAN, ticket[..]) { return REJECT_OFFLINE; }
    flow.scan_seq = w.qr_seq;
    flow.ticket.clear();
    flow.ticket.append(ticket[..]);
    flow.status.clear();
    return ACCEPT;
}

fn apply_scan(flow: Flow&, w: async_net::Worker&, st: const chat_state::KChatState&,
              nresp: const async_net::NetResp&) -> i32 {
    if !nresp.ok { return REJECT_SCAN; }
    if !origin_allowed(nresp.arg2[..], st.session.server_url[..]) {
        let ticket = if nresp.arg1.len > 0 { nresp.arg1[..] } else { flow.ticket[..] };
        let _ = request_phone(w, st, async_net::REQ_QR_CANCEL, ticket);
        clear_confirm(flow);
        return REJECT_ORIGIN;
    }
    flow.device.clear();
    flow.device.append(nresp.source_name[..]);
    flow.origin.clear();
    flow.origin.append(nresp.arg2[..]);
    flow.expires_time = nresp.num_a;
    var code: u8[>..] = [];
    qr_login_payload::verify_code(flow.ticket[..], code);
    flow.verify.clear();
    flow.verify.append(code[..]);
    flow.status.clear();
    return ACCEPT;
}

fn start_authorize(flow: Flow&, w: async_net::Worker&, st: const chat_state::KChatState&) -> bool {
    if flow.authorizing || flow.ticket.len == 0 { return false; }
    if !request_phone(w, st, async_net::REQ_QR_AUTHORIZE, flow.ticket[..]) { return false; }
    flow.authorizing = true;
    flow.scan_seq = w.qr_seq;
    return true;
}

fn cancel_remote(flow: Flow&, w: async_net::Worker&, st: const chat_state::KChatState&) {
    if flow.ticket.len == 0 { return; }
    let _ = request_phone(w, st, async_net::REQ_QR_CANCEL, flow.ticket[..]);
}

fn error_text(zh: bool, err: const u8[:]) -> const u8[:] {
    if find(err, "expired") >= 0 || find(err, "not found") >= 0 {
        return message::tr(zh, "QR code expired", "二维码已过期");
    }
    if find(err, "another account") >= 0 {
        return message::tr(zh, "QR code was scanned by another account", "二维码已被其他账号扫描");
    }
    if find(err, "no longer") >= 0 || find(err, "cannot be") >= 0 || find(err, "not allowed") >= 0 {
        return message::tr(zh, "QR code was already used", "二维码已被使用");
    }
    return message::tr(zh, "Desktop login failed", "桌面登录失败");
}
