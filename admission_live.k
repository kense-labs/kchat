// A disposable wallet client for scripts/test_admin_console.py. Loopback only.
import std;
import json;
import os;
import server.domain.eth_wallet;
import server.domain.json_codec;
import kboot_http;

fn main() {
    var isolated: u8[>..] = [];
    assert(env("KCHAT_ADMIN_TEST_DB", isolated) && isolated[..] == "isolated");
    assert(arg_count() == 4);
    var port_text: u8[>..] = []; arg(1, port_text);
    let port, ok = parse_int(port_text[..]);
    assert(ok && (port == 9000 || port == 19400));
    var app: u8[>..] = []; arg(2, app);
    var label: u8[>..] = []; arg(3, label);
    assert(app.len == 16 && find(app[..], "\r") < 0 && find(app[..], "\n") < 0);
    var headers: u8[>..] = []; format(headers, "x-kchat-app: ", app[..], "\r\n");
    var rh: u8[>..] = []; var body: u8[>..] = [];
    let rc = kboot_http::client_request("127.0.0.1", port as! i32, "POST", "/kchat/v1/auth/wallet/challenge",
        "application/json", headers[..], "{}", 10000, rh, body);
    if rc == 403 { print(json_codec::body_i64(body[..], "code", -1), "\n"); return; }
    assert(rc == 200);
    var nodes: json::Node[>..] = []; var dec: u8[>..] = [];
    let root, err = json::parse(body[..], nodes, dec);
    assert(err.len == 0 && root);
    let data = json::member(root, "data");
    var message: u8[>..] = []; var cid: u8[>..] = []; var poll: u8[>..] = [];
    assert(json_codec::j_str(data, "message", message));
    assert(json_codec::j_str(data, "challenge_id", cid));
    assert(json_codec::j_str(data, "poll_secret", poll));
    var key: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    eth_wallet::keccak256(str("kchat-test-", app[..], label[..]), key);
    var addr: u8[>..] = []; var sig: u8[>..] = [];
    assert(eth_wallet::address_from_privkey(key[..], addr));
    assert(eth_wallet::sign_personal(key[..], message[..], sig));
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "address", addr[..], false);
    json_codec::jb_str(payload, "signature", sig[..], true);
    json_codec::jb_str(payload, "challenge_id", cid[..], true);
    payload.push('}');
    let result = kboot_http::client_request("127.0.0.1", port as! i32, "POST", "/kchat/v1/auth/wallet/verify",
        "application/json", headers[..], payload[..], 10000, rh, body);
    assert(result == 200 || result == 403);
    let code = json_codec::body_i64(body[..], "code", -1);
    let status = kboot_http::client_request("127.0.0.1", port as! i32, "GET",
        str("/kchat/v1/auth/wallet/poll?id=", cid[..], "&secret=", poll[..]), "application/json", headers[..], "", 10000, rh, body);
    assert(status == result && json_codec::body_i64(body[..], "code", -1) == code);
    if code != 0 { assert(find(body[..], "authorization") < 0); }
    print(code, "\n");
}
