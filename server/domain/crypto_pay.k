// KChat Server Domain Layer: Cryptocurrency Payment & Ledger Invariants (Zero I/O).
// Mirrors client domain bounds and adds server-side EIP-191 signature verification.

namespace server_pay;

import std;
import .eth_wallet;

const ASSET_USDT: i32 = 0; // 6 decimals (TRC-20 / ERC-20)
const ASSET_USDC: i32 = 1; // 6 decimals (ERC-20 / Base)
const ASSET_ETH:  i32 = 2; // 9 decimals (Gwei)
const ASSET_TRX:  i32 = 3; // 6 decimals (TRON SUN)
const ASSET_BTC:  i32 = 4; // 8 decimals (Bitcoin satoshi)
const ASSET_SOL:  i32 = 5; // 9 decimals (Solana lamport)
const ASSET_COUNT: i32 = 6;

const UNIT_STABLE: i64 = 1000000;
const UNIT_BTC:    i64 = 100000000;
const UNIT_ETH:    i64 = 1000000000;
const MAX_STABLE_MINOR: i64 = 1000000000000;
const MAX_ETH_MINOR:    i64 = 1000000000000;
const MAX_PACKET_COUNT: i64 = 100;
const DEFAULT_TTL_MS:   i64 = 86400000;

const TX_PENDING:  i32 = 0;
const TX_ACCEPTED: i32 = 1;
const TX_DECLINED: i32 = 2;
const TX_EXPIRED:  i32 = 3;

const RP_DIRECT: i32 = 0;
const RP_LUCKY:  i32 = 1;
const RP_EQUAL:  i32 = 2;

const RP_OPEN:        i32 = 0;
const RP_CLAIMED_OUT: i32 = 1;
const RP_EXPIRED:     i32 = 2;

fn valid_asset(asset: i32) -> bool
    ensures exact: result == (asset >= ASSET_USDT && asset < ASSET_COUNT)
{
    return asset >= ASSET_USDT && asset < ASSET_COUNT;
}

fn asset_decimals(asset: i32) -> i64
    requires valid: asset >= ASSET_USDT && asset < ASSET_COUNT
    ensures range: result == 6 || result == 8 || result == 9
{
    if asset == ASSET_ETH || asset == ASSET_SOL { return 9; }
    if asset == ASSET_BTC { return 8; }
    return 6;
}

fn asset_unit(asset: i32) -> i64
    requires valid: asset >= ASSET_USDT && asset < ASSET_COUNT
    ensures positive: result == UNIT_STABLE || result == UNIT_BTC || result == UNIT_ETH
{
    if asset == ASSET_ETH || asset == ASSET_SOL { return UNIT_ETH; }
    if asset == ASSET_BTC { return UNIT_BTC; }
    return UNIT_STABLE;
}

fn asset_min_dp(asset: i32) -> i64 {
    if asset == ASSET_ETH || asset == ASSET_BTC || asset == ASSET_SOL { return 4; }
    return 2;
}

fn asset_code(asset: i32) -> const u8[:] {
    if asset == ASSET_USDC { return "USDC"; }
    if asset == ASSET_ETH  { return "ETH"; }
    if asset == ASSET_TRX  { return "TRX"; }
    if asset == ASSET_BTC  { return "BTC"; }
    if asset == ASSET_SOL  { return "SOL"; }
    return "USDT";
}

fn asset_network(asset: i32) -> const u8[:] {
    if asset == ASSET_USDC { return "ERC-20 / Base"; }
    if asset == ASSET_ETH  { return "Ethereum"; }
    if asset == ASSET_TRX  { return "TRON"; }
    if asset == ASSET_BTC  { return "Bitcoin"; }
    if asset == ASSET_SOL  { return "Solana"; }
    return "TRC-20 / ERC-20";
}

fn parse_asset(code: const u8[:]) -> i32 {
    if code == "USDT" || code == "usdt" { return ASSET_USDT; }
    if code == "USDC" || code == "usdc" { return ASSET_USDC; }
    if code == "ETH"  || code == "eth"  { return ASSET_ETH; }
    if code == "TRX"  || code == "trx"  || code == "TRON" || code == "tron" { return ASSET_TRX; }
    if code == "BTC"  || code == "btc"  { return ASSET_BTC; }
    if code == "SOL"  || code == "sol"  { return ASSET_SOL; }
    return -1;
}

fn max_amount_minor(asset: i32) -> i64
    requires valid: asset >= ASSET_USDT && asset < ASSET_COUNT
    ensures positive: result > 0 && result <= MAX_STABLE_MINOR
{
    return if asset == ASSET_ETH { MAX_ETH_MINOR } else { MAX_STABLE_MINOR };
}

fn valid_transfer(asset: i32, amount_minor: i64) -> bool
    ensures requires_asset: !result || (asset >= ASSET_USDT && asset < ASSET_COUNT)
    ensures positive: !result || amount_minor >= 1
    ensures bounded: !result || amount_minor <= MAX_STABLE_MINOR
{
    if asset < ASSET_USDT || asset >= ASSET_COUNT { return false; }
    let cap = if asset == ASSET_ETH { MAX_ETH_MINOR } else { MAX_STABLE_MINOR };
    return amount_minor >= 1 && amount_minor <= cap;
}

fn valid_red_packet(asset: i32, kind: i32, total_minor: i64, count: i64, is_group: bool) -> bool
    ensures requires_asset: !result || (asset >= ASSET_USDT && asset < ASSET_COUNT)
    ensures positive_count: !result || (count >= 1 && count <= MAX_PACKET_COUNT)
    ensures enough_for_all: !result || total_minor >= count
{
    if asset < ASSET_USDT || asset >= ASSET_COUNT { return false; }
    let cap = if asset == ASSET_ETH { MAX_ETH_MINOR } else { MAX_STABLE_MINOR };
    if total_minor < 1 || total_minor > cap { return false; }
    if count < 1 || count > MAX_PACKET_COUNT { return false; }
    if total_minor < count { return false; }
    if is_group {
        if kind != RP_LUCKY && kind != RP_EQUAL { return false; }
        if kind == RP_EQUAL && (total_minor % count) != 0 { return false; }
        return true;
    }
    return kind == RP_DIRECT && count == 1;
}

fn double_mean_upper(remaining: i64, left: i64) -> i64
    requires enough: remaining >= left && left >= 1 && remaining <= MAX_STABLE_MINOR
    ensures at_least_one: result >= 1
    ensures preserves_rest: result <= remaining - (left - 1)
    ensures last_takes_all: left != 1 || result == remaining
{
    if left == 1 { return remaining; }
    let max_safe = remaining - (left - 1);
    let twice_avg = (remaining / left) * 2;
    let candidate = if twice_avg < 1 { 1 } else { twice_avg };
    return if candidate > max_safe { max_safe } else { candidate };
}

fn lucky_share(remaining: i64, left: i64, entropy: u64) -> i64
    requires enough: remaining >= left && left >= 1 && remaining <= MAX_STABLE_MINOR
    ensures at_least_one: result >= 1
    ensures preserves_rest: result <= remaining - (left - 1)
    ensures last_takes_all: left != 1 || result == remaining
{
    if left == 1 { return remaining; }
    let upper = double_mean_upper(remaining, left);
    if upper <= 1 { return 1; }
    let max_safe = remaining - (left - 1);
    let pick = 1 + ((entropy % (upper as u64)) as i64);
    if pick < 1 { return 1; }
    return if pick > max_safe { max_safe } else { pick };
}

fn equal_share(remaining: i64, left: i64) -> i64
    requires enough: remaining >= left && left >= 1 && remaining <= MAX_STABLE_MINOR
    ensures at_least_one: result >= 1
    ensures preserves_rest: result <= remaining - (left - 1)
    ensures last_takes_all: left != 1 || result == remaining
{
    if left == 1 { return remaining; }
    let max_safe = remaining - (left - 1);
    let s = remaining / left;
    let clamped = if s < 1 { 1 } else { s };
    return if clamped > max_safe { max_safe } else { clamped };
}

fn format_minor(minor: i64, asset: i32, out: u8[>..]&) {
    out.clear();
    let neg = minor < 0;
    let abs_v = if neg { -minor } else { minor };
    let aid = if valid_asset(asset) { asset } else { ASSET_USDT };
    let unit = asset_unit(aid);
    let decs = asset_decimals(aid);
    let whole = abs_v / unit;
    let frac = abs_v % unit;
    if neg { out.push('-'); }
    format(out, whole);
    var digits: u8[>..] = [];
    var f = frac;
    for _ in decs {
        digits.push('0' + ((f % 10) as! u8));
        f /= 10;
    }
    let min_keep = asset_min_dp(aid);
    var keep: i64 = decs;
    while keep > min_keep && digits[decs - keep] == '0' { keep -= 1; }
    out.push('.');
    for i in keep { out.push(digits[decs - 1 - i]); }
}

// Exact overflow-free conversion from minor token units + micro-USD price to USD cents (1 USD = 100 cents).
fn usd_cents_for_minor(minor: i64, asset: i32, price_micro_usd: i64) -> i64
    requires valid: asset >= ASSET_USDT && asset < ASSET_COUNT
    requires non_neg: minor >= 0 && price_micro_usd >= 0
{
    if minor == 0 || price_micro_usd == 0 { return 0; }
    let max_m = MAX_STABLE_MINOR * 1000;
    let m = if minor > max_m { max_m } else { minor };
    let p = if price_micro_usd > 1000000000000 { 1000000000000 } else { price_micro_usd };
    let unit = asset_unit(asset);
    let whole = m / unit;
    let rem = m % unit;
    let p_cents = p / 10000;
    let p_sub = p % 10000;
    let whole_cents = whole * p_cents + (whole * p_sub) / 10000;
    let frac_cents = (rem * p_cents) / unit + ((rem / 100) * p_sub) / (unit * 100);
    let total = whole_cents + frac_cents;
    return if total < 0 { 0 } else { total };
}

// Format USD cents as "$1,234.56" (with thousands separators).
fn format_usd_cents(cents: i64, out: u8[>..]&) {
    out.clear();
    let neg = cents < 0;
    let abs_c = if neg { -cents } else { cents };
    let whole = abs_c / 100;
    let frac = abs_c % 100;
    if neg { out.push('-'); }
    out.push('$');
    var wbuf: u8[>..] = [];
    format(wbuf, whole);
    for i in wbuf.len {
        let rem_digits = wbuf.len - i;
        if i > 0 && (rem_digits % 3) == 0 { out.push(','); }
        out.push(wbuf[i]);
    }
    out.push('.');
    out.push('0' + ((frac / 10) as! u8));
    out.push('0' + ((frac % 10) as! u8));
}

fn build_pay_sign_message(action: const u8[:], asset: i32, amount_minor: i64,
                          target_id: const u8[:], count: i64, nonce: const u8[:],
                          out: u8[>..]&) {
    out.clear();
    var amt_str: u8[>..] = [];
    format_minor(amount_minor, asset, amt_str);
    format(out, "KChat Pay v1\nAction: ", action, "\nAsset: ", asset_code(asset),
           "\nAmount: ", amt_str[..], "\nTarget: ", target_id,
           "\nCount: ", count, "\nNonce: ", nonce);
}

fn verify_pay_signature(address: const u8[:], action: const u8[:], asset: i32, amount_minor: i64,
                        target_id: const u8[:], count: i64, nonce: const u8[:], sig_hex: const u8[:]) -> bool {
    if address.len == 0 || nonce.len == 0 || sig_hex.len == 0 { return false; }
    var msg: u8[>..] = [];
    build_pay_sign_message(action, asset, amount_minor, target_id, count, nonce, msg);
    return eth_wallet::verify_personal_sign(msg[..], address, sig_hex);
}
