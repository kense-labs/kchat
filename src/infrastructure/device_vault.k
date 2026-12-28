// Versioned, app-private encrypted sign-in key. Never accept a transaction
// or an arbitrary message from the network for this key to sign.
namespace device_vault;

import std;
import os;
import crypto;
import server.domain.eth_wallet;
import server.domain.wallet_link;
import src.domain.device_wallet;
import src.domain.json_codec;
import src.infrastructure.api_client;

const KDF_ROUNDS: i64 = 600000;

fn scope_id(server: const u8[:], org: const u8[:], platform: const u8[:], out: u8[>..]&) {
    var end = server.len;
    while end > 0 && server[end-1] == '/' { end -= 1; }
    var scope: u8[>..] = [];
    format(scope, "KChat native wallet v1\n", platform, "\n", server[..end], "\n", org);
    out.clear();
    crypto::sha256_hex(scope[..],out);
}

fn exists(dir: const u8[:], server: const u8[:], org: const u8[:], platform: const u8[:]) -> bool {
    var id: u8[>..] = [];
    scope_id(server,org,platform,id);
    return dir.len > 0 && file_exists(str(dir,"/wallets/",id[..],"/key.v1"));
}

fn valid_record(size: i64) -> bool
    ensures exact_size: result == (size == 80)
{
    // magic + 16-byte salt + 12-byte nonce + 32-byte ciphertext + 16-byte tag
    return size == 80;
}

fn export_backup(dir: const u8[:], server: const u8[:], org: const u8[:], platform: const u8[:], out_path: u8[>..]&) -> bool {
    var scope: u8[>..] = [];
    scope_id(server,org,platform,scope);
    let src = str(dir,"/wallets/",scope[..],"/key.v1");
    var record: u8[>..] = [];
    if dir.len == 0 || !read_file(src,record) || !valid_record(record.len) || record[..4] != "KCW1" { return false; }
    let root = str(dir,"/wallet_backups");
    if !make_dir_all(root) { return false; }
    out_path.clear(); out_path.append(str(root,"/kchat-wallet-",scope[..],".kcb"));
    var backup: u8[>..] = [];
    backup.append("KCB1"); backup.append(scope[..]); backup.append(record[..]);
    return write_file_atomic(out_path[..],backup[..]);
}

fn import_backup(dir: const u8[:], server: const u8[:], org: const u8[:], platform: const u8[:], source: const u8[:]) -> bool {
    var scope: u8[>..] = [];
    scope_id(server,org,platform,scope);
    var backup: u8[>..] = [];
    if dir.len == 0 || source.len == 0 || !read_file(source,backup) || backup.len != 148 || backup[..4] != "KCB1" || backup[4..68] != scope[..] { return false; }
    let root = str(dir,"/wallets");
    let folder = str(root,"/",scope);
    if !make_dir_all(root) || file_exists(str(folder,"/key.v1")) { return false; }
    if !os_detail::make_dir_exclusive(folder) { return false; }
    var host: u8[>..] = [];
    if host_os(host) && host[..] != "windows" && !chmod(folder,448) { let _ = delete_dir(folder); return false; }
    let path = str(folder,"/key.v1");
    if !write_file_atomic(path,backup[68..]) { let _ = delete_dir(folder); return false; }
    var saved: u8[>..] = [];
    if !read_file(path,saved) || saved[..] != backup[68..] { let _ = delete_dir(folder); return false; }
    return true;
}

fn load_key(dir: const u8[:], scope: const u8[:], password: const u8[:], setup: bool, key: u8[>..]&) -> bool {
    if dir.len == 0 || scope.len != 64 || key.len != 0 { return false; }
    let root = str(dir,"/wallets");
    let folder = str(root,"/",scope);
    let path = str(folder,"/key.v1");
    if !device_wallet::accept_password(setup,file_exists(path),password.len,true) { return false; }
    var raw: u8[>..] = [];
    if setup {
        if !make_dir_all(root) { return false; }
        raw.append("KCW1");
        raw.resize(32,0);
        if !random_bytes(raw[4..]) { return false; }
    } else if !read_file(path,raw) || !valid_record(raw.len) || raw[..4] != "KCW1" { return false; }
    var wrapping: u8[>..] = [];
    defer secure_zero(wrapping[..]);
    if !crypto::pbkdf2_hmac_sha256(password,raw[4..20],KDF_ROUNDS,32,wrapping) { return false; }
    if !setup { return crypto::chacha20_poly1305_open(wrapping[..],raw[20..32],scope,raw[32..],key); }
    key.resize(32,0);
    if !random_bytes(key[..]) { return false; }
    var check: u8[>..] = [];
    if !eth_wallet::address_from_privkey(key[..],check) { return false; }
    var sealed: u8[>..] = [];
    if !crypto::chacha20_poly1305_seal(wrapping[..],raw[20..32],scope,key[..],sealed) { return false; }
    raw.append(sealed[..]);
    if !os_detail::make_dir_exclusive(folder) { return false; }
    var host: u8[>..] = [];
    if host_os(host) && host[..] != "windows" && !chmod(folder,448) { let _ = delete_dir(folder); return false; }
    if !write_file_atomic(path,raw[..]) { let _ = delete_dir(folder); return false; }
    var saved: u8[>..] = [];
    return read_file(path,saved) && saved[..] == raw[..];
}

fn authenticate(client: const api_client::ApiClient&, ch: const api_client::WalletChallenge&,
                dir: const u8[:], org: const u8[:], platform: const u8[:], password: const u8[:],
                setup: bool, create_account: bool, address: u8[>..]&, pairing: bool&, err: u8[>..]&) -> bool {
    pairing = false;
    if ch.poll_secret.len == 0 || ch.challenge_id.len == 0 || client.app_key.len == 0 ||
       !starts_with(ch.message[..],"KChat Wallet Sign-In\nWorkspace: ") { return false; }
    var scope: u8[>..] = [];
    scope_id(client.base_url[..],org,platform,scope);
    var signature: u8[>..] = [];
    {
        var key: u8[>..] = [];
        defer secure_zero(key[..]);
        if !load_key(dir,scope[..],password,setup,key) || !eth_wallet::address_from_privkey(key[..],address) {
            err.clear(); err.append("wallet_locked"); return false;
        }
        var proof: u8[>..] = [];
        wallet_link::device_message(ch.message[..],client.app_key[..],address[..],platform,proof);
        if !eth_wallet::sign_personal(key[..],proof[..],signature) { return false; }
    }
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload,"challenge_id",ch.challenge_id[..],false);
    json_codec::jb_str(payload,"pollSecret",ch.poll_secret[..],true);
    json_codec::jb_str(payload,"platform",platform,true);
    json_codec::jb_str(payload,"label",if platform == "android" { "KChat Android" } else { "KChat Desktop" },true);
    json_codec::jb_str(payload,"address",address[..],true);
    json_codec::jb_str(payload,"signature",signature[..],true);
    json_codec::jb_bool(payload,"createAccount",create_account,true);
    payload.push('}');
    var body: u8[>..] = [];
    if !api_client::post_envelope(client,"/kchat/v1/auth/wallet/device-logins",payload[..],body,err) { return false; }
    var status: u8[>..] = [];
    if !json_codec::data_str(body[..],"status",status) { return false; }
    pairing = status[..] == "pairing";
    return pairing || status[..] == "authorized";
}
