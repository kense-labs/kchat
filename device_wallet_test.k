import std;
import os;
import src.infrastructure.device_vault;
import server.domain.eth_wallet;

fn main() {
    var dir: u8[>..] = [];
    assert(create_temp_dir("kchat-wallet-",dir));
    var scope: u8[>..] = [];
    device_vault::scope_id("https://example.org","100001","desktop",scope);
    var key: u8[>..] = [];
    assert(device_vault::load_key(dir[..],scope[..],"disposable-test-password",true,key));
    var wrong: u8[>..] = [];
    assert(!device_vault::load_key(dir[..],scope[..],"incorrect",false,wrong) && wrong.len == 0);
    assert(!device_vault::load_key(dir[..],scope[..],"different-password",true,wrong));
    var restored: u8[>..] = [];
    assert(device_vault::load_key(dir[..],scope[..],"disposable-test-password",false,restored));
    assert(key[..] == restored[..]);
    let folder = str(dir[..],"/wallets/",scope[..]);
    let path = str(folder,"/key.v1");
    var raw: u8[>..] = [];
    assert(read_file(path,raw) && raw.len == 80 && find(raw[..],key[..]) < 0);
    raw[35] ^= 1;
    assert(write_file_atomic(path,raw[..]));
    assert(!device_vault::load_key(dir[..],scope[..],"disposable-test-password",false,wrong));
    secure_zero(key[..]); secure_zero(restored[..]);
    let _ = delete_file(path); let _ = delete_dir(folder);
    let _ = delete_dir(str(dir[..],"/wallets")); let _ = delete_dir(dir[..]);
    print("PASS device vault creation, unlock, rejection, tamper and no overwrite\n");
}
