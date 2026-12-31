// Versioned, app-private encrypted sign-in key. Never accept a transaction
// or an arbitrary message from the network for this key to sign.
namespace device_vault;

import std;
import os;
import crypto;
import server.domain.eth_wallet;
import src.domain.device_wallet;
import src.domain.crypto_pay;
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

fn use_legacy_scope(ios: bool, native_record: bool, legacy_record: bool) -> bool
    ensures exact: result == (ios && !native_record && legacy_record)
    ensures prefer_current: !native_record || !result
{
    return ios && !native_record && legacy_record;
}

// Older iOS builds used the Android namespace inside the iOS app sandbox.
// Preserve that record's authenticated scope. The platform sent to the
// server is independent and new wallets use the current platform.
fn local_scope(dir: const u8[:], server: const u8[:], org: const u8[:], platform: const u8[:],
               id: u8[>..]&) -> bool {
    scope_id(server,org,platform,id);
    if dir.len == 0 { return false; }
    let native_record = file_exists(str(dir,"/wallets/",id[..],"/key.v1"));
    if platform != "ios" || native_record { return native_record; }
    var legacy: u8[>..] = [];
    scope_id(server,org,"android",legacy);
    let legacy_record = file_exists(str(dir,"/wallets/",legacy[..],"/key.v1"));
    if !use_legacy_scope(platform == "ios",native_record,legacy_record) { return false; }
    id.clear();
    id.append(legacy[..]);
    return true;
}

fn exists(dir: const u8[:], server: const u8[:], org: const u8[:], platform: const u8[:]) -> bool {
    var id: u8[>..] = [];
    return local_scope(dir,server,org,platform,id);
}

fn valid_record(size: i64) -> bool
    ensures exact_size: result == (size == 80)
{
    // magic + 16-byte salt + 12-byte nonce + 32-byte ciphertext + 16-byte tag
    return size == 80;
}

fn read_exact(path: const u8[:], size: i64, out: u8[>..]&) -> bool {
    out.clear();
    if path.len == 0 || stat_kind(path, false) != 1 || stat_size(path, false) != size { return false; }
    let reader = os_reader::open(path);
    if reader == 0 { return false; }
    defer os_reader::close(reader);
    while out.len < size {
        if os_reader::read(reader, out, size - out.len) <= 0 { out.clear(); return false; }
    }
    if os_reader::read(reader, out, 1) != 0 { out.clear(); return false; }
    return true;
}

fn valid_backup(backup: const u8[:]) -> bool {
    return device_wallet::backup_shape(backup.len, backup.len >= 4 && backup[..4] == "KCB1",
                                       backup.len >= 72 && backup[68..72] == "KCW1");
}

fn read_backup(source: const u8[:], backup: u8[>..]&) -> bool {
    if !read_exact(source, 148, backup) || !valid_backup(backup[..]) { backup.clear(); return false; }
    return true;
}

fn create_private_folder(folder: const u8[:]) -> bool {
    if !os_detail::make_dir_exclusive(folder) { return false; }
    var host: u8[>..] = [];
    if !host_os(host) || (host[..] != "windows" && !chmod(folder,448)) {
        let _ = delete_dir(folder);
        return false;
    }
    return true;
}

// Creating a fresh private folder keeps setup, restore and repeated exports
// from replacing any existing file, even across concurrent KChat processes.
fn persist_record(folder: const u8[:], path: const u8[:], bytes: const u8[:]) -> bool {
    if !create_private_folder(folder) { return false; }
    if !write_file_atomic(path,bytes) { let _ = delete_dir(folder); return false; }
    var saved: u8[>..] = [];
    if read_exact(path,bytes.len,saved) && saved[..] == bytes { return true; }
    let _ = delete_file(path);
    let _ = delete_dir(folder);
    return false;
}

fn export_backup(dir: const u8[:], server: const u8[:], org: const u8[:], platform: const u8[:],
                 out_path: u8[>..]&, destination: const u8[:] = "") -> bool {
    out_path.clear();
    var scope: u8[>..] = [];
    if !local_scope(dir,server,org,platform,scope) { return false; }
    let src = str(dir,"/wallets/",scope[..],"/key.v1");
    var record: u8[>..] = [];
    if dir.len == 0 || !read_exact(src,80,record) || !valid_record(record.len) || record[..4] != "KCW1" { return false; }
    var root: u8[>..] = [];
    if destination.len == 0 { format(root,dir,"/wallet_backups"); } else { root.append(destination); }
    if !make_dir_all(root[..]) { return false; }
    var backup: u8[>..] = [];
    backup.append("KCB1"); backup.append(scope[..]); backup.append(record[..]);
    var nonce: u8[8] = [0; 8];
    if !random_bytes(nonce[..]) { return false; }
    var suffix: u8[>..] = [];
    crypto::sha256_hex(nonce[..],suffix);
    let folder = str(root[..],"/KChat-Wallet-",suffix[..12]);
    let path = str(folder,"/kchat-wallet-",scope[..],".kcb");
    if !persist_record(folder,path,backup[..]) { return false; }
    out_path.append(path);
    return true;
}

fn import_backup_bytes(dir: const u8[:], server: const u8[:], org: const u8[:], platform: const u8[:],
                       backup: const u8[:], password: const u8[:]) -> bool {
    if dir.len == 0 || server.len == 0 || org.len == 0 || platform.len == 0 { return false; }
    var scope: u8[>..] = [];
    if local_scope(dir,server,org,platform,scope) { return false; }
    // A legacy iOS backup must still authenticate with its original
    // server, organization, scope and password. Never rewrite its header.
    if platform == "ios" && valid_backup(backup) && backup[4..68] != scope[..] {
        scope_id(server,org,"android",scope);
    }
    let root = str(dir,"/wallets");
    let folder = str(root,"/",scope[..]);
    let path = str(folder,"/key.v1");
    if !device_wallet::can_restore(valid_backup(backup), backup.len >= 68 && backup[4..68] == scope[..],
                                   stat_kind(folder,false) > 0, password.len) { return false; }
    let raw = backup[68..];
    // Verify the original authenticated record and the wallet key before
    // creating the destination. An invalid backup must not block setup.
    var wrapping: u8[>..] = [];
    var key: u8[>..] = [];
    defer secure_zero(wrapping[..]);
    defer secure_zero(key[..]);
    var address: u8[>..] = [];
    if !crypto::pbkdf2_hmac_sha256(password,raw[4..20],KDF_ROUNDS,32,wrapping) ||
       !crypto::chacha20_poly1305_open(wrapping[..],raw[20..32],scope[..],raw[32..],key) ||
       key.len != 32 || !eth_wallet::address_from_privkey(key[..],address) { return false; }
    return make_dir_all(root) && persist_record(folder,path,raw);
}

fn import_backup(dir: const u8[:], server: const u8[:], org: const u8[:], platform: const u8[:],
                 source: const u8[:], password: const u8[:]) -> bool {
    var backup: u8[>..] = [];
    return read_backup(source,backup) && import_backup_bytes(dir,server,org,platform,backup[..],password);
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
    } else if !read_exact(path,80,raw) || !valid_record(raw.len) || raw[..4] != "KCW1" { return false; }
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
    return persist_record(folder,path,raw[..]);
}

fn authenticate(client: const api_client::ApiClient&, ch: const api_client::WalletChallenge&,
                dir: const u8[:], org: const u8[:], platform: const u8[:], password: const u8[:],
                setup: bool, address: u8[>..]&, pairing: bool&, err: u8[>..]&) -> bool {
    pairing = false;
    if ch.poll_secret.len == 0 || ch.challenge_id.len == 0 || client.app_key.len == 0 ||
       !starts_with(ch.message[..],"KChat Wallet Sign-In\nWorkspace: ") { return false; }
    var scope: u8[>..] = [];
    let _ = local_scope(dir,client.base_url[..],org,platform,scope);
    var signature: u8[>..] = [];
    {
        var key: u8[>..] = [];
        defer secure_zero(key[..]);
        if !load_key(dir,scope[..],password,setup,key) || !eth_wallet::address_from_privkey(key[..],address) {
            err.clear(); err.append("wallet_locked"); return false;
        }
        var proof: u8[>..] = [];
        format(proof, "KChat device sign-in\nApplication: ", client.app_key[..], "\nPlatform: ", platform,
               "\nDevice wallet: ", address[..], "\n\n", ch.message[..]);
        if !eth_wallet::sign_personal(key[..],proof[..],signature) { return false; }
    }
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload,"challenge_id",ch.challenge_id[..],false);
    json_codec::jb_str(payload,"pollSecret",ch.poll_secret[..],true);
    json_codec::jb_str(payload,"platform",platform,true);
    json_codec::jb_str(payload,"label",if platform == "android" { "KChat Android" } else if platform == "ios" { "KChat iOS" } else { "KChat Desktop" },true);
    json_codec::jb_str(payload,"address",address[..],true);
    json_codec::jb_str(payload,"signature",signature[..],true);
    payload.push('}');
    var body: u8[>..] = [];
    if !api_client::post_envelope(client,"/kchat/v1/auth/wallet/device-logins",payload[..],body,err) { return false; }
    var status: u8[>..] = [];
    if !json_codec::data_str(body[..],"status",status) { return false; }
    return status[..] == "authorized";
}

// Explicit user-confirmed EIP-191 payment signature.
// Only signs locally constructed `KChat Pay v1` messages; never signs arbitrary network input.
fn sign_pay_confirmation(dir: const u8[:], server: const u8[:], org: const u8[:], platform: const u8[:],
                         password: const u8[:], pay_message: const u8[:], sig_hex_out: u8[>..]&) -> bool {
    sig_hex_out.clear();
    if !crypto_pay::valid_pay_sign_message(pay_message) || password.len == 0 { return false; }
    var scope: u8[>..] = [];
    if !local_scope(dir, server, org, platform, scope) { return false; }
    var key: u8[>..] = [];
    defer secure_zero(key[..]);
    if !load_key(dir, scope[..], password, false, key) { return false; }
    return eth_wallet::sign_personal(key[..], pay_message, sig_hex_out);
}
