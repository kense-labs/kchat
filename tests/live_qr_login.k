// Live QR desktop login through kfik :9000.
namespace live_qr_login;

import std;
import tests.live_wallet;
import time;
import src.infrastructure.api_client;
import src.infrastructure.ws_client;

fn run() {
    let server = "http://127.0.0.1:9000";
    var setting = api_client::ServerSetting { .. };
    var err: u8[>..] = [];
    assert(api_client::resolve_org(server, "100001", setting, err));
    let base = api_client::make_client(server, setting.app_key[..], "");
    var priv: u8[>..] = [];
    var addr: u8[>..] = [];
    live_wallet::make_test_privkey(time::wall_ns() / 1000000, "qr-login", priv, addr);
    var phone = api_client::AuthResult { .. };
    assert(live_wallet::wallet_login_e2e(base, priv[..], addr[..], phone, err, "qr-phone"));
    let phone_api = api_client::make_client(server, setting.app_key[..], phone.authorization[..]);

    var ticket: u8[>..] = [];
    var secret: u8[>..] = [];
    var payload: u8[>..] = [];
    var origin: u8[>..] = [];
    assert(api_client::qr_create(base, "KChat Desktop", ticket, secret, payload, origin, err));
    assert(payload.len > 0 && find(payload[..], "poll_secret") < 0 && find(payload[..], secret[..]) < 0);

    var status: u8[>..] = [];
    var claimed = api_client::AuthResult { .. };
    assert(!api_client::qr_poll(base, ticket[..], "", false, status, claimed, err));
    assert(!api_client::qr_poll(base, ticket[..], "wrong-secret-value-000", false, status, claimed, err));

    var device: u8[>..] = [];
    var scan_origin: u8[>..] = [];
    var expires: i64 = 0;
    assert(api_client::qr_scan(phone_api, ticket[..], device, scan_origin, expires, err));
    assert(api_client::qr_authorize(phone_api, ticket[..], err));

    status.clear();
    claimed = api_client::AuthResult { .. };
    assert(api_client::qr_poll(base, ticket[..], secret[..], false, status, claimed, err));
    assert(status[..] == "authorized");
    assert(claimed.user_id[..] == phone.user_id[..]);
    assert(claimed.authorization[..] != phone.authorization[..]);

    let desk = api_client::make_client(server, setting.app_key[..], claimed.authorization[..]);
    var me = api_client::UserItem { .. };
    assert(api_client::get_user_info(desk, claimed.user_id[..], me, err));
    assert(me.user_id[..] == phone.user_id[..]);

    var ws = ws_client::WsClient { .. };
    assert(ws_client::connect(ws, "127.0.0.1:9000", setting.app_key[..], claimed.kchat_token[..], "qr-desktop", err));
    ws_client::disconnect(ws);

    var sessions: api_client::SessionItem[>..] = [];
    assert(api_client::list_sessions(phone_api, sessions, err));
    var desk_sid: u8[>..] = [];
    var saw_desktop = false;
    for s in sessions {
        if s.platform[..] == "desktop" && !s.is_current {
            saw_desktop = true;
            desk_sid.clear();
            desk_sid.append(s.session_id[..]);
        }
    }
    assert(saw_desktop && desk_sid.len > 0);
    assert(api_client::revoke_session(phone_api, desk_sid[..], false, err));
    assert(!api_client::get_user_info(desk, claimed.user_id[..], me, err));
    print("live_qr_login: ticket, scan, authorize, poll, ws and revoke passed\n");
}
