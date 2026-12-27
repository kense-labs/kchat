// Ephemeral test identities for isolated local KAct databases only.
namespace live_wallet;
import std;
import server.domain.eth_wallet;
import src.infrastructure.api_client;

fn make_test_privkey(ts: i64, label: const u8[:], priv_out: u8[>..]&, addr_out: u8[>..]&) {
    var seed: u8[>..] = [];
    seed.append("kchat-e2e-");
    seed.append(label);
    seed.push(':');
    format(seed, ts);
    var h: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    eth_wallet::keccak256(seed[..], h);
    priv_out.clear();
    priv_out.append(h[..]);
    assert(eth_wallet::address_from_privkey(priv_out[..], addr_out));
}

fn wallet_login_e2e(api: const api_client::ApiClient&, priv_be: const u8[:], addr: const u8[:],
                    auth_out: api_client::AuthResult&, err: u8[>..]&, device_id: const u8[:] = "") -> bool {
    var ch = api_client::WalletChallenge { .. };
    if !api_client::wallet_challenge(api, ch, err) { return false; }
    var sig: u8[>..] = [];
    if !eth_wallet::sign_personal(priv_be, ch.message[..], sig) {
        err.clear(); err.append("sign_personal failed");
        return false;
    }
    return api_client::wallet_verify(api, ch.challenge_id[..], addr, sig[..], auth_out, err, device_id);
}
