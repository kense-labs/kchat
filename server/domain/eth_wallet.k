// KChat Server Domain Layer: 100% Pure-K Ethereum Wallet Crypto (Keccak-256 + secp256k1 ecrecover & EIP-191).
// Zero I/O, zero external native crypto dependencies.

namespace eth_wallet;

import std;

// ---- Keccak-256 (Ethereum original padding 0x01, rate = 136 bytes) ----

const KECCAK_RC: u64[24] = [
    0x0000000000000001, 0x0000000000008082, 0x800000000000808a, 0x8000000080008000,
    0x000000000000808b, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
    0x000000000000008a, 0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
    0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
    0x8000000000008002, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
    0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008,
];

const KECCAK_RHO: i64[24] = [
    1, 3, 6, 10, 15, 21, 28, 36, 45, 55, 2, 14,
    27, 41, 56, 8, 25, 43, 62, 18, 39, 61, 20, 44,
];

const KECCAK_PI: i64[24] = [
    10, 7, 11, 17, 18, 3, 5, 16, 8, 21, 24, 4,
    15, 23, 19, 13, 12, 2, 20, 14, 22, 9, 6, 1,
];

fn rotl64(x: u64, n: i64) -> u64 {
    let r = (n & 63) as u64;
    if r == 0 { return x; }
    return (x << r) | (x >> (64 - r));
}

fn keccak_f1600(st: u64[25]&) {
    var bc: u64[5] = [0, 0, 0, 0, 0];
    for round in 24 {
        // Theta
        for i in 5 {
            bc[i] = st[i] ^ st[i + 5] ^ st[i + 10] ^ st[i + 15] ^ st[i + 20];
        }
        for i in 5 {
            let t = bc[(i + 4) % 5] ^ rotl64(bc[(i + 1) % 5], 1);
            for j in 5 {
                st[i + j * 5] = st[i + j * 5] ^ t;
            }
        }
        // Rho + Pi
        var t = st[1];
        for i in 24 {
            let j = KECCAK_PI[i];
            bc[0] = st[j];
            st[j] = rotl64(t, KECCAK_RHO[i]);
            t = bc[0];
        }
        // Chi
        for j in 5 {
            let base = j * 5;
            for i in 5 { bc[i] = st[base + i]; }
            for i in 5 {
                st[base + i] = bc[i] ^ ((~bc[(i + 1) % 5]) & bc[(i + 2) % 5]);
            }
        }
        // Iota
        st[0] = st[0] ^ KECCAK_RC[round];
    }
}

fn keccak256(data: const u8[:], out: u8[32]&) {
    var st: u64[25] = [0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0];
    let rate: i64 = 136;
    var offset: i64 = 0;
    while offset + rate <= data.len {
        for i in 17 {
            let p = offset + i * 8;
            var lane: u64 = 0;
            for b in 8 {
                lane = lane | ((data[p + b] as u64) << ((b * 8) as u64));
            }
            st[i] = st[i] ^ lane;
        }
        keccak_f1600(st);
        offset += rate;
    }
    var blk: u8[>..] = [];
    blk.resize(136, 0);
    let rem = data.len - offset;
    for i in rem { blk[i] = data[offset + i]; }
    blk[rem] = blk[rem] ^ 0x01;
    blk[rate - 1] = blk[rate - 1] ^ 0x80;
    for i in 17 {
        let p = i * 8;
        var lane: u64 = 0;
        for b in 8 {
            lane = lane | ((blk[p + b] as u64) << ((b * 8) as u64));
        }
        st[i] = st[i] ^ lane;
    }
    keccak_f1600(st);
    for i in 4 {
        let lane = st[i];
        for b in 8 {
            out[i * 8 + b] = ((lane >> ((b * 8) as u64)) & 0xff) as! u8;
        }
    }
}

// EIP-191 personal_sign hash: keccak256("\x19Ethereum Signed Message:\n" || len(msg) || msg)
fn personal_sign_hash(msg: const u8[:], out: u8[32]&) {
    var buf: u8[>..] = [];
    buf.push(0x19);
    buf.append("Ethereum Signed Message:\n");
    format(buf, msg.len);
    buf.append(msg);
    keccak256(buf[..], out);
}

// ---- 256-bit unsigned integer arithmetic (8 x u32 little-endian limbs) ----

struct U256 {
    d: u32[8] = [0, 0, 0, 0, 0, 0, 0, 0],
}

fn u256_zero() -> U256 { return U256 { d: [0, 0, 0, 0, 0, 0, 0, 0] }; }
fn u256_one() -> U256 { return U256 { d: [1, 0, 0, 0, 0, 0, 0, 0] }; }

fn u256_p() -> U256 {
    return U256 { d: [0xFFFFFC2F, 0xFFFFFFFE, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF] };
}

fn u256_p_sqrt_exp() -> U256 {
    // (P + 1) / 4
    return U256 { d: [0xBFFFFF0C, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0x3FFFFFFF] };
}

fn u256_p_minus_2() -> U256 {
    return U256 { d: [0xFFFFFC2D, 0xFFFFFFFE, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF] };
}

fn u256_n() -> U256 {
    return U256 { d: [0xD0364141, 0xBFD25E8C, 0xAF48A03B, 0xBAAEDCE6, 0xFFFFFFFE, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF] };
}

fn u256_n_minus_2() -> U256 {
    return U256 { d: [0xD036413F, 0xBFD25E8C, 0xAF48A03B, 0xBAAEDCE6, 0xFFFFFFFE, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF] };
}

fn u256_gx() -> U256 {
    return U256 { d: [0x16F81798, 0x59F2815B, 0x2DCE28D9, 0x029BFCDB, 0xCE870B07, 0x55A06295, 0xF9DCBBAC, 0x79BE667E] };
}

fn u256_gy() -> U256 {
    return U256 { d: [0xFB10D4B8, 0x9C47D08F, 0xA6855419, 0xFD17B448, 0x0E1108A8, 0x5DA4FBFC, 0x26A3C465, 0x483ADA77] };
}

fn u256_is_zero(a: U256) -> bool {
    for i in 8 { if a.d[i] != 0 { return false; } }
    return true;
}

fn u256_cmp(a: U256, b: U256) -> i32 {
    for k in 8 {
        let i = 7 - k;
        if a.d[i] < b.d[i] { return -1; }
        if a.d[i] > b.d[i] { return 1; }
    }
    return 0;
}

fn u256_from_be(b: const u8[:]) -> U256 {
    var out = u256_zero();
    if b.len < 32 { return out; }
    for i in 8 {
        let p = (7 - i) * 4;
        out.d[i] = (((b[p] as u32) << 24) | ((b[p + 1] as u32) << 16) | ((b[p + 2] as u32) << 8) | b[p + 3]);
    }
    return out;
}

fn u256_to_be(a: U256, out: u8[32]&) {
    for i in 8 {
        let v = a.d[7 - i];
        let p = i * 4;
        out[p]     = ((v >> 24) & 0xff) as! u8;
        out[p + 1] = ((v >> 16) & 0xff) as! u8;
        out[p + 2] = ((v >> 8) & 0xff) as! u8;
        out[p + 3] = (v & 0xff) as! u8;
    }
}

fn u256_add_raw(a: U256, b: U256, out: U256&) -> u64 {
    var carry: u64 = 0;
    for i in 8 {
        let s = (a.d[i] as u64) + b.d[i] + carry;
        out.d[i] = (s & 0xffffffff) as! u32;
        carry = s >> 32;
    }
    return carry;
}

fn u256_sub_raw(a: U256, b: U256, out: U256&) -> u64 {
    var borrow: u64 = 0;
    for i in 8 {
        let av = a.d[i] as u64;
        let bv = b.d[i] + borrow;
        if av >= bv {
            out.d[i] = (av - bv) as! u32;
            borrow = 0;
        } else {
            out.d[i] = ((av + 0x100000000) - bv) as! u32;
            borrow = 1;
        }
    }
    return borrow;
}

fn u256_bit(a: U256, idx: i64) -> bool {
    let limb = idx / 32;
    let shift = (idx % 32) as u32;
    return ((a.d[limb] >> shift) & 1) != 0;
}

// ---- Modular arithmetic mod P (secp256k1 prime field) ----

fn fp_add(a: U256, b: U256) -> U256 {
    let p = u256_p();
    var r = u256_zero();
    let carry = u256_add_raw(a, b, r);
    if carry != 0 || u256_cmp(r, p) >= 0 {
        var r2 = u256_zero();
        let _ = u256_sub_raw(r, p, r2);
        return r2;
    }
    return r;
}

fn fp_sub(a: U256, b: U256) -> U256 {
    let p = u256_p();
    var r = u256_zero();
    let borrow = u256_sub_raw(a, b, r);
    if borrow != 0 {
        var r2 = u256_zero();
        let _ = u256_add_raw(r, p, r2);
        return r2;
    }
    return r;
}

fn fp_neg(a: U256) -> U256 {
    if u256_is_zero(a) { return a; }
    var r = u256_zero();
    let _ = u256_sub_raw(u256_p(), a, r);
    return r;
}

fn fp_mul(a: U256, b: U256) -> U256 {
    var prod: u64[16] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    for i in 8 {
        var carry: u64 = 0;
        let ai = a.d[i] as u64;
        for j in 8 {
            let cur = prod[i + j] + ai * b.d[j] + carry;
            prod[i + j] = cur & 0xffffffff;
            carry = cur >> 32;
        }
        prod[i + 8] = prod[i + 8] + carry;
    }
    // Fold high 256 bits using 2^256 == 2^32 + 977 (mod P)
    var acc: u64[10] = [0,0,0,0,0,0,0,0,0,0];
    for i in 8 { acc[i] = prod[i]; }
    var carry: u64 = 0;
    for i in 8 {
        let hi = prod[i + 8];
        let v = acc[i] + hi * 977 + carry;
        acc[i] = v & 0xffffffff;
        carry = v >> 32;
    }
    acc[8] = acc[8] + carry;
    carry = 0;
    for i in 8 {
        let v = acc[i + 1] + prod[i + 8] + carry;
        acc[i + 1] = v & 0xffffffff;
        carry = v >> 32;
    }
    acc[9] = acc[9] + carry;

    // Second fold for acc[8..10]
    let h0 = acc[8];
    let h1 = acc[9];
    acc[8] = 0;
    acc[9] = 0;
    let s0 = acc[0] + h0 * 977;
    acc[0] = s0 & 0xffffffff;
    let s1 = acc[1] + h0 + h1 * 977 + (s0 >> 32);
    acc[1] = s1 & 0xffffffff;
    let s2 = acc[2] + h1 + (s1 >> 32);
    acc[2] = s2 & 0xffffffff;
    var c2 = s2 >> 32;
    for i in 3..8 {
        let s = acc[i] + c2;
        acc[i] = s & 0xffffffff;
        c2 = s >> 32;
    }

    var r = u256_zero();
    for i in 8 { r.d[i] = acc[i] as! u32; }
    let p = u256_p();
    while c2 > 0 {
        var r2 = u256_zero();
        let b1 = u256_sub_raw(r, p, r2);
        r = r2;
        if b1 != 0 { c2 -= 1; }
    }
    while u256_cmp(r, p) >= 0 {
        var r2 = u256_zero();
        let _ = u256_sub_raw(r, p, r2);
        r = r2;
    }
    return r;
}

fn fp_sqr(a: U256) -> U256 { return fp_mul(a, a); }

fn fp_pow(base: U256, exp: U256) -> U256 {
    var result = u256_one();
    var b = base;
    for i in 256 {
        if u256_bit(exp, i) { result = fp_mul(result, b); }
        b = fp_sqr(b);
    }
    return result;
}

fn fp_inv(a: U256) -> U256 { return fp_pow(a, u256_p_minus_2()); }

fn fp_sqrt(a: U256, out: U256&) -> bool {
    let y = fp_pow(a, u256_p_sqrt_exp());
    if u256_cmp(fp_sqr(y), a) != 0 { return false; }
    out = y;
    return true;
}

// ---- Modular arithmetic mod N (secp256k1 group order) ----

fn fn_mod(a: U256) -> U256 {
    let n = u256_n();
    var r = a;
    while u256_cmp(r, n) >= 0 {
        var r2 = u256_zero();
        let _ = u256_sub_raw(r, n, r2);
        r = r2;
    }
    return r;
}

fn fn_add(a: U256, b: U256) -> U256 {
    let n = u256_n();
    var r = u256_zero();
    let carry = u256_add_raw(a, b, r);
    if carry != 0 || u256_cmp(r, n) >= 0 {
        var r2 = u256_zero();
        let _ = u256_sub_raw(r, n, r2);
        return r2;
    }
    return r;
}

fn fn_neg(a: U256) -> U256 {
    let m = fn_mod(a);
    if u256_is_zero(m) { return m; }
    var r = u256_zero();
    let _ = u256_sub_raw(u256_n(), m, r);
    return r;
}

fn fn_mul(a: U256, b: U256) -> U256 {
    var res = u256_zero();
    var cur = fn_mod(a);
    for i in 256 {
        if u256_bit(b, i) { res = fn_add(res, cur); }
        cur = fn_add(cur, cur);
    }
    return res;
}

fn fn_pow(base: U256, exp: U256) -> U256 {
    var res = u256_one();
    var b = fn_mod(base);
    for i in 256 {
        if u256_bit(exp, i) { res = fn_mul(res, b); }
        b = fn_mul(b, b);
    }
    return res;
}

fn fn_inv(a: U256) -> U256 { return fn_pow(a, u256_n_minus_2()); }

// ---- secp256k1 Elliptic Curve Point Arithmetic (Jacobian Coordinates) ----

struct Point {
    x: U256 = U256 { .. },
    y: U256 = U256 { .. },
    z: U256 = U256 { .. },
    inf: bool = true,
}

fn point_inf() -> Point { return Point { inf: true, .. }; }

fn point_affine(x: U256, y: U256) -> Point {
    return Point { x: x, y: y, z: u256_one(), inf: false };
}

fn point_double(p: Point) -> Point {
    if p.inf || u256_is_zero(p.y) { return point_inf(); }
    let x1 = p.x;
    let y1 = p.y;
    let z1 = p.z;
    let y1_sq = fp_sqr(y1);
    let y1_4 = fp_sqr(y1_sq);
    let xy2 = fp_mul(x1, y1_sq);
    let s2 = fp_add(xy2, xy2);
    let s = fp_add(s2, s2); // 4 * x1 * y1^2
    let x1_sq = fp_sqr(x1);
    let m = fp_add(fp_add(x1_sq, x1_sq), x1_sq); // 3 * x1^2 (a = 0)
    let x3 = fp_sub(fp_sqr(m), fp_add(s, s));
    let y4_2 = fp_add(y1_4, y1_4);
    let y4_4 = fp_add(y4_2, y4_2);
    let y4_8 = fp_add(y4_4, y4_4);
    let y3 = fp_sub(fp_mul(m, fp_sub(s, x3)), y4_8);
    let yz = fp_mul(y1, z1);
    let z3 = fp_add(yz, yz);
    return Point { x: x3, y: y3, z: z3, inf: false };
}

fn point_add(p: Point, q: Point) -> Point {
    if p.inf { return q; }
    if q.inf { return p; }
    let z1z1 = fp_sqr(p.z);
    let z2z2 = fp_sqr(q.z);
    let u1 = fp_mul(p.x, z2z2);
    let u2 = fp_mul(q.x, z1z1);
    let s1 = fp_mul(p.y, fp_mul(q.z, z2z2));
    let s2 = fp_mul(q.y, fp_mul(p.z, z1z1));
    if u256_cmp(u1, u2) == 0 {
        if u256_cmp(s1, s2) == 0 { return point_double(p); }
        return point_inf();
    }
    let h = fp_sub(u2, u1);
    let r = fp_sub(s2, s1);
    let hh = fp_sqr(h);
    let hhh = fp_mul(h, hh);
    let v = fp_mul(u1, hh);
    let x3 = fp_sub(fp_sub(fp_sqr(r), hhh), fp_add(v, v));
    let y3 = fp_sub(fp_mul(r, fp_sub(v, x3)), fp_mul(s1, hhh));
    let z3 = fp_mul(fp_mul(p.z, q.z), h);
    return Point { x: x3, y: y3, z: z3, inf: false };
}

fn point_mul(p: Point, k: U256) -> Point {
    var acc = point_inf();
    var addend = p;
    for i in 256 {
        if u256_bit(k, i) { acc = point_add(acc, addend); }
        addend = point_double(addend);
    }
    return acc;
}

fn point_to_affine(p: Point, x_out: U256&, y_out: U256&) -> bool {
    if p.inf || u256_is_zero(p.z) { return false; }
    let zi = fp_inv(p.z);
    let zi2 = fp_sqr(zi);
    let zi3 = fp_mul(zi2, zi);
    x_out = fp_mul(p.x, zi2);
    y_out = fp_mul(p.y, zi3);
    return true;
}

// ---- Hex & Ethereum address helpers ----

fn hex_nibble(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return (c - '0') as! i32; }
    if c >= 'a' && c <= 'f' { return (c - 'a' + 10) as! i32; }
    if c >= 'A' && c <= 'F' { return (c - 'A' + 10) as! i32; }
    return -1;
}

fn hex_to_bytes(s: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let raw = if s.len >= 2 && s[0] == '0' && (s[1] == 'x' || s[1] == 'X') { s[2..] } else { s };
    if raw.len == 0 || (raw.len % 2) != 0 { return false; }
    var i: i64 = 0;
    while i < raw.len {
        let hi = hex_nibble(raw[i]);
        let lo = hex_nibble(raw[i + 1]);
        if hi < 0 || lo < 0 { out.clear(); return false; }
        out.push(((hi << 4) | lo) as! u8);
        i += 2;
    }
    return true;
}

fn bytes_to_hex(b: const u8[:], out: u8[>..]&) {
    let digits = "0123456789abcdef";
    for x in b {
        out.push(digits[(x >> 4) as i64]);
        out.push(digits[(x & 0x0f) as i64]);
    }
}

fn normalize_address(raw: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let s = trim(raw);
    if s.len != 42 || s[0] != '0' || (s[1] != 'x' && s[1] != 'X') { return false; }
    out.append("0x");
    for i in 2..42 {
        let c = s[i];
        if (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') { out.push(c); }
        else if c >= 'A' && c <= 'F' { out.push(c + 32); }
        else { out.clear(); return false; }
    }
    return true;
}

fn short_address(addr: const u8[:], out: u8[>..]&) {
    out.clear();
    if addr.len == 42 {
        out.append(addr[..6]);
        out.append("…");
        out.append(addr[38..]);
    } else {
        out.append(addr);
    }
}

fn pubkey_to_address(qx: U256, qy: U256, out: u8[>..]&) {
    var xb: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    var yb: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    u256_to_be(qx, xb);
    u256_to_be(qy, yb);
    var pub64: u8[>..] = [];
    pub64.append(xb[..]);
    pub64.append(yb[..]);
    var h: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    keccak256(pub64[..], h);
    out.clear();
    out.append("0x");
    bytes_to_hex(h[12..32], out);
}

fn address_from_privkey(priv_be: const u8[:], out: u8[>..]&) -> bool {
    if priv_be.len != 32 { return false; }
    let d = u256_from_be(priv_be);
    if u256_is_zero(d) || u256_cmp(d, u256_n()) >= 0 { return false; }
    let g = point_affine(u256_gx(), u256_gy());
    let pub_pt = point_mul(g, d);
    var qx = u256_zero();
    var qy = u256_zero();
    if !point_to_affine(pub_pt, qx, qy) { return false; }
    pubkey_to_address(qx, qy, out);
    return true;
}

// Recover Ethereum address (lowercase 0x...) from 32-byte digest and 65-byte signature (r||s||v).
fn ecrecover_address(digest: const u8[:], sig65: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if digest.len != 32 || sig65.len != 65 { return false; }
    let r = u256_from_be(sig65[0..32]);
    let s = u256_from_be(sig65[32..64]);
    let n = u256_n();
    if u256_is_zero(r) || u256_cmp(r, n) >= 0 { return false; }
    if u256_is_zero(s) || u256_cmp(s, n) >= 0 { return false; }

    let v_raw = sig65[64] as i32;
    var recid: i32 = -1;
    if v_raw == 27 || v_raw == 28 { recid = v_raw - 27; }
    else if v_raw == 0 || v_raw == 1 { recid = v_raw; }
    else if v_raw >= 35 { recid = (v_raw - 35) & 1; }
    else { return false; }

    let p = u256_p();
    var x = r;
    if u256_cmp(x, p) >= 0 { return false; }

    // y^2 = x^3 + 7 (mod p)
    let x3 = fp_mul(fp_sqr(x), x);
    let seven = U256 { d: [7, 0, 0, 0, 0, 0, 0, 0] };
    let rhs = fp_add(x3, seven);
    var y = u256_zero();
    if !fp_sqrt(rhs, y) { return false; }
    let odd = (y.d[0] & 1) as i32;
    if odd != (recid & 1) { y = fp_neg(y); }

    let z = fn_mod(u256_from_be(digest));
    let r_inv = fn_inv(r);
    let u1 = fn_mul(fn_neg(z), r_inv);
    let u2 = fn_mul(s, r_inv);

    let g = point_affine(u256_gx(), u256_gy());
    let r_pt = point_affine(x, y);
    let q = point_add(point_mul(g, u1), point_mul(r_pt, u2));
    var qx = u256_zero();
    var qy = u256_zero();
    if !point_to_affine(q, qx, qy) { return false; }
    pubkey_to_address(qx, qy, out);
    return true;
}

// Verify KChat Wallet `personal_sign` hex signature (0x + 130 hex chars) against expected address.
fn verify_personal_sign(message: const u8[:], address: const u8[:], sig_hex: const u8[:]) -> bool {
    var norm_addr: u8[>..] = [];
    if !normalize_address(address, norm_addr) { return false; }
    var sig: u8[>..] = [];
    if !hex_to_bytes(sig_hex, sig) || sig.len != 65 { return false; }
    var digest: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    personal_sign_hash(message, digest);
    var recovered: u8[>..] = [];
    if !ecrecover_address(digest[..], sig[..], recovered) { return false; }
    return recovered[..] == norm_addr[..];
}

// Deterministic EIP-191 personal_sign (for pure-K tests & E2E verification).
fn sign_personal(priv_be: const u8[:], message: const u8[:], sig_hex_out: u8[>..]&) -> bool {
    sig_hex_out.clear();
    if priv_be.len != 32 { return false; }
    let d = u256_from_be(priv_be);
    let n = u256_n();
    if u256_is_zero(d) || u256_cmp(d, n) >= 0 { return false; }

    var digest: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    personal_sign_hash(message, digest);
    let z = fn_mod(u256_from_be(digest[..]));

    // Deterministic nonce k = keccak256("kchat-det-k" || priv_be || digest || ctr) mod n
    let g = point_affine(u256_gx(), u256_gy());
    for ctr in 1..64 {
        var seed: u8[>..] = [];
        seed.append("kchat-det-k");
        seed.append(priv_be);
        seed.append(digest[..]);
        seed.push(ctr as! u8);
        var kh: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
        keccak256(seed[..], kh);
        let k = fn_mod(u256_from_be(kh[..]));
        secure_zero(seed[..]);
        secure_zero(kh[..]);
        if u256_is_zero(k) { continue; }
        let r_pt = point_mul(g, k);
        var rx = u256_zero();
        var ry = u256_zero();
        if !point_to_affine(r_pt, rx, ry) { continue; }
        let r = fn_mod(rx);
        if u256_is_zero(r) { continue; }
        var recid: u8 = (ry.d[0] & 1) as! u8;
        if u256_cmp(rx, n) >= 0 { continue; }
        let k_inv = fn_inv(k);
        var s = fn_mul(k_inv, fn_add(z, fn_mul(r, d)));
        if u256_is_zero(s) { continue; }
        // Canonical low-s (EIP-2): if s > n/2 then s = n - s and flip recid
        let half_n = U256 { d: [0x681B20A0, 0xDFE92F46, 0x57A4501D, 0x5D576E73, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0x7FFFFFFF] };
        if u256_cmp(s, half_n) > 0 {
            s = fn_neg(s);
            recid = recid ^ 1;
        }
        var rb: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
        var sb: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
        u256_to_be(r, rb);
        u256_to_be(s, sb);
        sig_hex_out.append("0x");
        bytes_to_hex(rb[..], sig_hex_out);
        bytes_to_hex(sb[..], sig_hex_out);
        var vb: u8[1] = [27 + recid];
        bytes_to_hex(vb[..], sig_hex_out);
        return true;
    }
    return false;
}
