// Pure-K JuggleIM cryptography: AES-128-CBC (PKCS7), SHA-1 hex, HS256 Admin JWT,
// and JuggleIM Protobuf+AES-128-CBC TokenWrap/TokenValue codec.

namespace crypto_im;

import std;
import os;
import hex;
import base64;
import crypto;
import jwt;
import kboot_realtime;
import .pb;

// Constant-time byte comparison (no early exit on mismatch; verified by CBMC).
fn const_time_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    var diff: u8 = 0;
    for i in a.len {
        diff = diff | (a[i] ^ b[i]);
    }
    return diff == 0;
}

// Strict PKCS#7 unpadding length validator (verified by CBMC).
// Returns unpadded length >= 0 on valid padding, or -1 on invalid padding.
fn pkcs7_unpad_len(buf: const u8[:]) -> i64 {
    if buf.len == 0 || (buf.len % 16) != 0 { return -1; }
    let pad_n = buf[buf.len - 1] as i64;
    if pad_n <= 0 || pad_n > 16 || pad_n > buf.len { return -1; }
    var bad: u8 = 0;
    let p_u8 = pad_n as! u8;
    for i in pad_n {
        bad = bad | (buf[buf.len - 1 - i] ^ p_u8);
    }
    if bad != 0 { return -1; }
    return buf.len - pad_n;
}

// ---- SHA-1 lowercase hex ----

fn sha1_hex(data: const u8[:], out: u8[>..]&) {
    let dig = kboot_realtime::sha1(data);
    hex::encode(out, dig[..]);
}

// ---- Random alphanumeric IDs & MsgID ----

const ALNUM = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";

fn rand_alnum(n: i64, out: u8[>..]&) {
    var rnd: u8[>..] = [];
    rnd.resize(n, 0);
    let _ = random_bytes(rnd[..]);
    for i in n {
        out.push(ALNUM[(rnd[i] as i64) % 62]);
    }
}

fn generate_msg_id(ts_ms: i64, channel_type: i32, out: u8[>..]&) {
    var r: u8[>..] = [];
    rand_alnum(6, r);
    // Compact unique ID <= 20 chars matching JuggleIM conventions
    format(out, ts_ms, channel_type, r[..]);
}

// ---- Pure-K AES-128 Inverse S-box & Block Decrypt (matching FIPS 197 + Go crypto/aes) ----

fn aes_inv_sbox_ct(x: u8) -> u8 {
    let r1 = (x << 1) | (x >> 7);
    let r3 = (x << 3) | (x >> 5);
    let r6 = (x << 6) | (x >> 2);
    let s = r1 ^ r3 ^ r6 ^ 0x05;
    // Multiplicative inverse in GF(2^8): s^254
    let s2 = crypto::gf256_mul(s, s);
    let s3 = crypto::gf256_mul(s2, s);
    let s6 = crypto::gf256_mul(s3, s3);
    let s12 = crypto::gf256_mul(s6, s6);
    let s14 = crypto::gf256_mul(s12, s2);
    let s15 = crypto::gf256_mul(s14, s);
    let s30 = crypto::gf256_mul(s15, s15);
    let s60 = crypto::gf256_mul(s30, s30);
    let s120 = crypto::gf256_mul(s60, s60);
    let s240 = crypto::gf256_mul(s120, s120);
    return crypto::gf256_mul(s240, s14);
}

fn aes128_decrypt_block_rk(rk: const u8[:], src: const u8[:], dst: u8[:]) {
    var s: u8[16] = [0; 16];
    for i in 16 { s[i] = src[i] ^ rk[160 + i]; }
    var t: u8[16] = [0; 16];
    // Rounds 9 down to 1: InvShiftRows -> InvSubBytes -> AddRoundKey -> InvMixColumns
    for step in 9 {
        let r = 9 - step;
        let off = r * 16;
        // InvShiftRows + InvSubBytes
        t[0]  = aes_inv_sbox_ct(s[0]);  t[1]  = aes_inv_sbox_ct(s[13]); t[2]  = aes_inv_sbox_ct(s[10]); t[3]  = aes_inv_sbox_ct(s[7]);
        t[4]  = aes_inv_sbox_ct(s[4]);  t[5]  = aes_inv_sbox_ct(s[1]);  t[6]  = aes_inv_sbox_ct(s[14]); t[7]  = aes_inv_sbox_ct(s[11]);
        t[8]  = aes_inv_sbox_ct(s[8]);  t[9]  = aes_inv_sbox_ct(s[5]);  t[10] = aes_inv_sbox_ct(s[2]);  t[11] = aes_inv_sbox_ct(s[15]);
        t[12] = aes_inv_sbox_ct(s[12]); t[13] = aes_inv_sbox_ct(s[9]);  t[14] = aes_inv_sbox_ct(s[6]);  t[15] = aes_inv_sbox_ct(s[3]);
        for i in 16 { t[i] ^= rk[off + i]; }
        // InvMixColumns
        for col in 4 {
            let i = col * 4;
            let a0 = t[i]; let a1 = t[i + 1]; let a2 = t[i + 2]; let a3 = t[i + 3];
            s[i]     = crypto::gf256_mul(a0, 0x0e) ^ crypto::gf256_mul(a1, 0x0b) ^ crypto::gf256_mul(a2, 0x0d) ^ crypto::gf256_mul(a3, 0x09);
            s[i + 1] = crypto::gf256_mul(a0, 0x09) ^ crypto::gf256_mul(a1, 0x0e) ^ crypto::gf256_mul(a2, 0x0b) ^ crypto::gf256_mul(a3, 0x0d);
            s[i + 2] = crypto::gf256_mul(a0, 0x0d) ^ crypto::gf256_mul(a1, 0x09) ^ crypto::gf256_mul(a2, 0x0e) ^ crypto::gf256_mul(a3, 0x0b);
            s[i + 3] = crypto::gf256_mul(a0, 0x0b) ^ crypto::gf256_mul(a1, 0x0d) ^ crypto::gf256_mul(a2, 0x09) ^ crypto::gf256_mul(a3, 0x0e);
        }
    }
    secure_zero(t[..]);
    // Final round 0: InvShiftRows -> InvSubBytes -> AddRoundKey(0)
    dst[0]  = aes_inv_sbox_ct(s[0])  ^ rk[0];  dst[1]  = aes_inv_sbox_ct(s[13]) ^ rk[1];
    dst[2]  = aes_inv_sbox_ct(s[10]) ^ rk[2];  dst[3]  = aes_inv_sbox_ct(s[7])  ^ rk[3];
    dst[4]  = aes_inv_sbox_ct(s[4])  ^ rk[4];  dst[5]  = aes_inv_sbox_ct(s[1])  ^ rk[5];
    dst[6]  = aes_inv_sbox_ct(s[14]) ^ rk[6];  dst[7]  = aes_inv_sbox_ct(s[11]) ^ rk[7];
    dst[8]  = aes_inv_sbox_ct(s[8])  ^ rk[8];  dst[9]  = aes_inv_sbox_ct(s[5])  ^ rk[9];
    dst[10] = aes_inv_sbox_ct(s[2])  ^ rk[10]; dst[11] = aes_inv_sbox_ct(s[15]) ^ rk[11];
    dst[12] = aes_inv_sbox_ct(s[12]) ^ rk[12]; dst[13] = aes_inv_sbox_ct(s[9])  ^ rk[13];
    dst[14] = aes_inv_sbox_ct(s[6])  ^ rk[14]; dst[15] = aes_inv_sbox_ct(s[3])  ^ rk[15];
    secure_zero(s[..]);
}

// AES-128-CBC with IV = key[0..16] and PKCS7 padding (exact match with Go im-server tools.AesEncrypt/AesDecrypt)
fn aes128_cbc_encrypt(plain: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    if key.len != 16 { return false; }
    var rk: u8[176] = [0; 176];
    crypto::aes128_expand_key(key, rk[..]);
    let pad_len = 16 - (plain.len % 16);
    var padded: u8[>..] = [];
    padded.append(plain);
    for _ in pad_len { padded.push(pad_len as! u8); }

    var prev: u8[16] = [0; 16];
    for i in 16 { prev[i] = key[i]; }
    var blk_in: u8[16] = [0; 16];
    var blk_out: u8[16] = [0; 16];
    out.clear();
    var off: i64 = 0;
    while off < padded.len {
        for i in 16 { blk_in[i] = padded[off + i] ^ prev[i]; }
        crypto::aes128_encrypt_block_rk(rk[..], blk_in[..], blk_out[..]);
        out.append(blk_out[..]);
        for i in 16 { prev[i] = blk_out[i]; }
        off += 16;
    }
    secure_zero(rk[..]);
    return true;
}

fn aes128_cbc_decrypt(cipher: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    if key.len != 16 || cipher.len == 0 || (cipher.len % 16) != 0 { return false; }
    var rk: u8[176] = [0; 176];
    crypto::aes128_expand_key(key, rk[..]);
    var prev: u8[16] = [0; 16];
    for i in 16 { prev[i] = key[i]; }
    var blk_out: u8[16] = [0; 16];
    var dec: u8[>..] = [];
    var off: i64 = 0;
    while off < cipher.len {
        aes128_decrypt_block_rk(rk[..], cipher[off..off + 16], blk_out[..]);
        for i in 16 {
            dec.push(blk_out[i] ^ prev[i]);
            prev[i] = cipher[off + i];
        }
        off += 16;
    }
    secure_zero(rk[..]);
    // Strict PKCS7 unpadding
    let unpad_len = pkcs7_unpad_len(dec[..]);
    if unpad_len < 0 { return false; }
    out.clear();
    out.append(dec[..unpad_len]);
    return true;
}

// ---- JuggleIM IM Token (TokenWrap / TokenValue Protobuf + AES-128-CBC + Base64URL) ----

root struct ImToken {
    app_key:    u8[>..] = [],
    user_id:    u8[>..] = [],
    device_id:  u8[>..] = [],
    token_time: i64 = 0,
    user_type:  i32 = 0,
}

fn generate_im_token(app_key: const u8[:], user_id: const u8[:], device_id: const u8[:],
                     token_time: i64, user_type: i32, secure_key: const u8[:], out: u8[>..]&) -> bool {
    var val_pb: u8[>..] = [];
    pb::put_bytes(val_pb, 1, user_id);
    pb::put_bytes(val_pb, 2, device_id);
    pb::put_i64(val_pb, 3, token_time);
    pb::put_i32(val_pb, 4, user_type);

    var enc: u8[>..] = [];
    if !aes128_cbc_encrypt(val_pb[..], secure_key, enc) { return false; }

    var wrap_pb: u8[>..] = [];
    pb::put_bytes(wrap_pb, 1, app_key);
    pb::put_bytes(wrap_pb, 3, enc[..]);

    out.clear();
    base64::encode_url(out, wrap_pb[..], true);
    return true;
}

fn decode_b64_any(src: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if base64::decode_url(out, src) { return true; }
    out.clear();
    if base64::decode(out, src) { return true; }
    // Handle unpadded url base64
    var padded: u8[>..] = [];
    padded.append(src);
    while (padded.len % 4) != 0 { padded.push('='); }
    out.clear();
    if base64::decode_url(out, padded[..]) { return true; }
    out.clear();
    return base64::decode(out, padded[..]);
}

fn parse_token_wrap_appkey(token_str: const u8[:], app_key_out: u8[>..]&, cipher_out: u8[>..]&) -> bool {
    var wrap_raw: u8[>..] = [];
    if !decode_b64_any(token_str, wrap_raw) { return false; }
    app_key_out.clear();
    cipher_out.clear();
    var pos: i64 = 0;
    while pos < wrap_raw.len {
        var fnum: i32 = 0; var wtype: i32 = 0;
        if !pb::read_tag(wrap_raw[..], pos, fnum, wtype) { return false; }
        if fnum == 1 && wtype == pb::WIRE_LEN {
            let sl, ok = pb::read_len_slice(wrap_raw[..], pos); if !ok { return false; }
            app_key_out.append(sl);
        } else if fnum == 3 && wtype == pb::WIRE_LEN {
            let sl, ok = pb::read_len_slice(wrap_raw[..], pos); if !ok { return false; }
            cipher_out.append(sl);
        } else {
            if !pb::skip_field(wrap_raw[..], pos, wtype) { return false; }
        }
    }
    return app_key_out.len > 0 && cipher_out.len > 0;
}

fn parse_im_token(token_str: const u8[:], secure_key: const u8[:], out: ImToken&) -> bool {
    var cipher: u8[>..] = [];
    if !parse_token_wrap_appkey(token_str, out.app_key, cipher) { return false; }
    var plain: u8[>..] = [];
    if !aes128_cbc_decrypt(cipher[..], secure_key, plain) { return false; }

    out.user_id.clear();
    out.device_id.clear();
    out.token_time = 0;
    out.user_type = 0;
    var pos: i64 = 0;
    while pos < plain.len {
        var fnum: i32 = 0; var wtype: i32 = 0;
        if !pb::read_tag(plain[..], pos, fnum, wtype) { return false; }
        if fnum == 1 && wtype == pb::WIRE_LEN {
            let sl, ok = pb::read_len_slice(plain[..], pos); if !ok { return false; }
            out.user_id.append(sl);
        } else if fnum == 2 && wtype == pb::WIRE_LEN {
            let sl, ok = pb::read_len_slice(plain[..], pos); if !ok { return false; }
            out.device_id.append(sl);
        } else if fnum == 3 && wtype == pb::WIRE_VARINT {
            let v, ok = pb::read_varint(plain[..], pos); if !ok { return false; }
            out.token_time = v as! i64;
        } else if fnum == 4 && wtype == pb::WIRE_VARINT {
            let v, ok = pb::read_varint(plain[..], pos); if !ok { return false; }
            out.user_type = v as! i32;
        } else {
            if !pb::skip_field(plain[..], pos, wtype) { return false; }
        }
    }
    return out.user_id.len > 0;
}

// ---- Admin Console HS256 JWT (default secret "jug9le1m") ----

fn admin_jwt_secret(out: u8[>..]&) {
    out.clear();
    var env_sec: u8[>..] = [];
    if env("ADMIN_SECRET", env_sec) && env_sec.len > 0 {
        out.append(env_sec[..]);
    } else {
        out.append("jug9le1m");
    }
}

fn sign_admin_jwt(account: const u8[:], now_sec: i64, out: u8[>..]&) -> bool {
    var sec: u8[>..] = [];
    admin_jwt_secret(sec);
    var payload: u8[>..] = [];
    format(payload, "{\"Account\":\"", account, "\",\"iss\":\"aabbcc\",\"sub\":\"user token\",\"iat\":", now_sec, ",\"exp\":", now_sec + 86400, "}");
    out.clear();
    return jwt::sign_hs256(payload[..], sec[..], out);
}

fn verify_admin_jwt(token: const u8[:], now_sec: i64, account_out: u8[>..]&) -> bool {
    var sec: u8[>..] = [];
    admin_jwt_secret(sec);
    var pay: u8[>..] = [];
    var err: u8[>..] = [];
    if !jwt::verify(token, sec[..], jwt::ALG_HS256, now_sec, pay, err) {
        return false;
    }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse(pay[..], nodes, dec);
    if perr.len > 0 || !root { return false; }
    let acc_node = json::member(root, "Account");
    let acc, ok = json::as_string(acc_node);
    if !ok || acc.len == 0 { return false; }
    account_out.append(acc);
    return true;
}
