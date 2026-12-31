namespace mobile_qr_login_test;

import std;
import channel;
import src.application.chat_state;
import src.application.mobile_qr_login;
import src.infrastructure.async_net;

fn check_origin() {
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.session.server_url = "https://chat.example.test";
    st.session.app_key = "kchat";
    st.session.authorization = "fixture-auth";
    var flow = mobile_qr_login::Flow { .. };
    var worker = async_net::Worker { started:true, .. };
    worker.req_ch = channel::open<async_net::NetReq>(1);
    defer channel::release<async_net::NetReq>(worker.req_ch);
    defer channel::close<async_net::NetReq>(worker.req_ch);

    let link = "kchat://qr-login/AbCdEfGhIjKlMnOpQrStUvWx?s=";
    // Observe the queue directly so that even an attempted HTTP request fails the test.
    assert(mobile_qr_login::start_scan(flow, worker, st, str(link, "https://other.example.test")) == mobile_qr_login::REJECT_ORIGIN);
    assert(mobile_qr_login::start_scan(flow, worker, st, str(link, "http://chat.example.test")) == mobile_qr_login::REJECT_ORIGIN);
    assert(mobile_qr_login::start_scan(flow, worker, st, str(link, "https://chat.example.test:8443")) == mobile_qr_login::REJECT_ORIGIN);
    assert(mobile_qr_login::start_scan(flow, worker, st, "kchat://qr-login/short") == mobile_qr_login::REJECT_PAYLOAD);
    assert(worker.qr_seq == 0 && flow.ticket.len == 0 && flow.scan_seq == 0);
    let _, queued = channel::try_recv<async_net::NetReq>(worker.req_ch);
    assert(queued == 0);

    assert(mobile_qr_login::start_scan(flow, worker, st, str(link, "https://CHAT.example.test:443")) == mobile_qr_login::ACCEPT);
    let scan, sent = channel::try_recv<async_net::NetReq>(worker.req_ch);
    assert(sent > 0 && scan.kind == async_net::REQ_QR_SCAN && scan.seq == flow.scan_seq);
    assert(scan.server_url[..] == st.session.server_url[..] && scan.auth_token[..] == st.session.authorization[..]);
    assert(scan.arg1[..] == "AbCdEfGhIjKlMnOpQrStUvWx");

    // A conflicting origin in the server response cancels on our own server.
    var reply = async_net::NetResp { ok:true, arg2:"https://other.example.test", .. };
    assert(mobile_qr_login::apply_scan(flow, worker, st, reply) == mobile_qr_login::REJECT_ORIGIN);
    let cancel, cancelled = channel::try_recv<async_net::NetReq>(worker.req_ch);
    assert(cancelled > 0 && cancel.kind == async_net::REQ_QR_CANCEL && cancel.arg1[..] == scan.arg1[..]);
    assert(cancel.server_url[..] == st.session.server_url[..] && flow.ticket.len == 0);
    assert(!mobile_qr_login::start_authorize(flow, worker, st));
}
