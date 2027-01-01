// KChat Client Domain Layer: Cryptocurrency Red Packet & Transfer Rules (Zero I/O).
// All amounts use exact minor integer units (i64) so value conservation and bounds
// are statically verifiable by K's builtin SMT solver.

namespace crypto_pay;

import std;

// Supported crypto assets (extensible multi-chain registry; IDs 0..2 preserved for wire/DB compat)
const ASSET_USDT: i32 = 0; // 6 decimals (TRC-20 / ERC-20, 1 USDT = 1_000_000 micro-USDT)
const ASSET_USDC: i32 = 1; // 6 decimals (ERC-20 / Base, 1 USDC = 1_000_000 micro-USDC)
const ASSET_ETH:  i32 = 2; // 9 decimals (Ethereum, 1 ETH = 1_000_000_000 Gwei)
const ASSET_TRX:  i32 = 3; // 6 decimals (TRON native, 1 TRX = 1_000_000 SUN)
const ASSET_BTC:  i32 = 4; // 8 decimals (Bitcoin native, 1 BTC = 100_000_000 satoshis)
const ASSET_SOL:  i32 = 5; // 9 decimals (Solana native, 1 SOL = 1_000_000_000 lamports)
const ASSET_COUNT: i32 = 6;

const UNIT_STABLE: i64 = 1000000;
const UNIT_BTC:    i64 = 100000000;
const UNIT_ETH:    i64 = 1000000000;

// Conservative per-tx caps (guarantee overflow-free i64 arithmetic across all proofs)
const MAX_STABLE_MINOR: i64 = 1000000000000;     // 1,000,000.000000 USDT/USDC
const MAX_ETH_MINOR:    i64 = 1000000000000;     // 1,000.000000000 ETH
const MAX_PACKET_COUNT: i64 = 100;
const DEFAULT_TTL_MS:   i64 = 86400000;          // 24 hours

// Transfer statuses
const TX_PENDING:  i32 = 0;
const TX_ACCEPTED: i32 = 1;
const TX_DECLINED: i32 = 2;
const TX_EXPIRED:  i32 = 3;

// Red packet kinds
const RP_DIRECT: i32 = 0; // 1v1 direct red packet (count == 1)
const RP_LUCKY:  i32 = 1; // Group lucky draw (double-mean random)
const RP_EQUAL:  i32 = 2; // Group equal split

// Red packet statuses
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
    ensures eth_sol_nine: (asset == ASSET_ETH || asset == ASSET_SOL) == (result == 9)
    ensures btc_eight: (asset == ASSET_BTC) == (result == 8)
{
    if asset == ASSET_ETH || asset == ASSET_SOL { return 9; }
    if asset == ASSET_BTC { return 8; }
    return 6;
}

fn asset_unit(asset: i32) -> i64
    requires valid: asset >= ASSET_USDT && asset < ASSET_COUNT
    ensures positive: result == UNIT_STABLE || result == UNIT_BTC || result == UNIT_ETH
    ensures eth_sol_unit: (asset == ASSET_ETH || asset == ASSET_SOL) == (result == UNIT_ETH)
    ensures btc_unit: (asset == ASSET_BTC) == (result == UNIT_BTC)
{
    if asset == ASSET_ETH || asset == ASSET_SOL { return UNIT_ETH; }
    if asset == ASSET_BTC { return UNIT_BTC; }
    return UNIT_STABLE;
}

fn asset_min_dp(asset: i32) -> i64 {
    if asset == ASSET_ETH || asset == ASSET_BTC || asset == ASSET_SOL { return 4; }
    return 2;
}

fn max_amount_minor(asset: i32) -> i64
    requires valid: asset >= ASSET_USDT && asset < ASSET_COUNT
    ensures positive: result > 0 && result <= MAX_STABLE_MINOR
{
    return if asset == ASSET_ETH { MAX_ETH_MINOR } else { MAX_STABLE_MINOR };
}

fn asset_code(asset: i32) -> const u8[:] {
    if asset == ASSET_USDC { return "USDC"; }
    if asset == ASSET_ETH  { return "ETH"; }
    if asset == ASSET_TRX  { return "TRX"; }
    if asset == ASSET_BTC  { return "BTC"; }
    if asset == ASSET_SOL  { return "SOL"; }
    return "USDT";
}

fn asset_name(asset: i32) -> const u8[:] {
    if asset == ASSET_USDC { return "USD Coin"; }
    if asset == ASSET_ETH  { return "Ethereum"; }
    if asset == ASSET_TRX  { return "TRON"; }
    if asset == ASSET_BTC  { return "Bitcoin"; }
    if asset == ASSET_SOL  { return "Solana"; }
    return "Tether USD";
}

fn asset_network(asset: i32) -> const u8[:] {
    if asset == ASSET_USDC { return "ERC-20 / Base"; }
    if asset == ASSET_ETH  { return "Ethereum"; }
    if asset == ASSET_TRX  { return "TRON"; }
    if asset == ASSET_BTC  { return "Bitcoin"; }
    if asset == ASSET_SOL  { return "Solana"; }
    return "TRC-20 / ERC-20";
}

fn asset_brand_hex(asset: i32) -> u32 {
    if asset == ASSET_USDC { return 0x2775ca; }
    if asset == ASSET_ETH  { return 0x627eea; }
    if asset == ASSET_TRX  { return 0xef0027; }
    if asset == ASSET_BTC  { return 0xf7931a; }
    if asset == ASSET_SOL  { return 0x9945ff; }
    return 0x26a17b;
}

fn asset_glyph(asset: i32) -> const u8[:] {
    if asset == ASSET_USDC { return "$"; }
    if asset == ASSET_ETH  { return "◆"; }
    if asset == ASSET_TRX  { return "◈"; }
    if asset == ASSET_BTC  { return "B"; }
    if asset == ASSET_SOL  { return "◎"; }
    return "₮";
}

fn asset_placeholder(asset: i32) -> const u8[:] {
    if asset == ASSET_ETH { return "0.05"; }
    if asset == ASSET_TRX { return "50.00"; }
    if asset == ASSET_BTC { return "0.005"; }
    if asset == ASSET_SOL { return "1.00"; }
    return "10.00";
}

// UI display order puts TRON (TRX) in the top row alongside USDT & USDC.
fn display_asset(slot: i64) -> i32
    requires bounded: slot >= 0 && slot < ASSET_COUNT
    ensures valid: result >= ASSET_USDT && result < ASSET_COUNT
{
    if slot == 0 { return ASSET_USDT; }
    if slot == 1 { return ASSET_USDC; }
    if slot == 2 { return ASSET_TRX; }
    if slot == 3 { return ASSET_ETH; }
    if slot == 4 { return ASSET_BTC; }
    return ASSET_SOL;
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
    ensures direct_single: !result || kind != RP_DIRECT || (!is_group && count == 1)
    ensures group_kind: !result || !is_group || (kind == RP_LUCKY || kind == RP_EQUAL)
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

// Double-mean random upper bound for lucky red packets.
// Guarantees every remaining claimer receives at least 1 minor unit.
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

// Deterministic share from an unbiased u64 entropy sample.
fn lucky_share(remaining: i64, left: i64, entropy: u64) -> i64
    requires enough: remaining >= left && left >= 1 && remaining <= MAX_STABLE_MINOR
    ensures at_least_one: result >= 1
    ensures preserves_rest: result <= remaining - (left - 1)
    ensures last_takes_all: left != 1 || result == remaining
{
    if left == 1 { return remaining; }
    let upper = double_mean_upper(remaining, left);
    if upper <= 1 { return 1; }
    let span = (entropy % (upper as u64)) as i64;
    return 1 + span;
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

// Transfer state transition guard
fn can_transition_transfer(current: i32, target: i32, is_recipient: bool, expired: bool) -> bool
    ensures only_from_pending: !result || current == TX_PENDING
    ensures recipient_only_settle: !result || (target != TX_ACCEPTED && target != TX_DECLINED) || (is_recipient && !expired)
    ensures expired_only_when_due: !result || target != TX_EXPIRED || expired
{
    if current != TX_PENDING { return false; }
    if target == TX_ACCEPTED || target == TX_DECLINED {
        return is_recipient && !expired;
    }
    if target == TX_EXPIRED {
        return expired;
    }
    return false;
}

// Red packet claim guard
fn can_claim_packet(status: i32, remaining: i64, total_count: i64, claimed_count: i64,
                    already_claimed: bool, expired: bool) -> bool
    ensures open_only: !result || status == RP_OPEN
    ensures no_double_claim: !result || !already_claimed
    ensures not_expired: !result || !expired
    ensures has_slot: !result || (claimed_count >= 0 && claimed_count < total_count && remaining >= total_count - claimed_count)
{
    if status != RP_OPEN || already_claimed || expired { return false; }
    if total_count < 1 || claimed_count < 0 || claimed_count >= total_count { return false; }
    return remaining >= total_count - claimed_count;
}

// Refund eligibility guard (24h expiry)
fn can_refund_expired(status: i32, remaining: i64, now_ms: i64, expires_ms: i64) -> bool
    ensures only_open_or_pending: !result || status == 0
    ensures positive_remaining: !result || remaining > 0
    ensures past_deadline: !result || now_ms >= expires_ms
{
    return status == 0 && remaining > 0 && now_ms >= expires_ms;
}

// Ledger conservation check: debiting available into locked preserves total balance.
fn can_lock_funds(available: i64, locked: i64, amount: i64) -> bool
    ensures non_negative_after: !result || (available - amount >= 0 && locked + amount >= locked)
    ensures positive_amount: !result || amount >= 1
{
    if amount < 1 || amount > MAX_STABLE_MINOR { return false; }
    if available < amount || locked < 0 { return false; }
    return locked <= MAX_STABLE_MINOR * 1000 - amount;
}

// Format minor units into human-readable decimal string (e.g. 10500000 USDT -> "10.50", 125000000 Gwei -> "0.125").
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
    // Trim trailing zeros, keeping registry-defined minimum decimal places
    let min_keep = asset_min_dp(aid);
    var keep: i64 = decs;
    while keep > min_keep && digits[decs - keep] == '0' {
        keep -= 1;
    }
    out.push('.');
    for i in keep {
        out.push(digits[decs - 1 - i]);
    }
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

// Format micro-USD spot price per 1 coin (e.g. $0.2543 for TRX, $95,000.00 for BTC).
fn format_usd_price(price_micro_usd: i64, out: u8[>..]&) {
    out.clear();
    let p = if price_micro_usd < 0 { 0 } else { price_micro_usd };
    if p < 1000000 {
        let scaled = p / 100; // 4 decimal places
        out.append("$0.");
        out.push('0' + (((scaled / 1000) % 10) as! u8));
        out.push('0' + (((scaled / 100) % 10) as! u8));
        out.push('0' + (((scaled / 10) % 10) as! u8));
        out.push('0' + ((scaled % 10) as! u8));
        return;
    }
    format_usd_cents(p / 10000, out);
}

// Parse user-typed decimal amount into exact minor units. Rejects negative, overflow, or excess precision.
fn parse_amount_minor(text: const u8[:], asset: i32) -> i64, bool {
    if !valid_asset(asset) { return 0, false; }
    let s = trim(text);
    if s.len == 0 || s.len > 24 { return 0, false; }
    let decs = asset_decimals(asset);
    let unit = asset_unit(asset);
    let cap = max_amount_minor(asset);
    var whole: i64 = 0;
    var frac: i64 = 0;
    var frac_digits: i64 = 0;
    var seen_dot = false;
    var seen_digit = false;
    for b in s {
        if b == '.' {
            if seen_dot { return 0, false; }
            seen_dot = true;
            continue;
        }
        if b < '0' || b > '9' { return 0, false; }
        seen_digit = true;
        let d = (b - '0') as i64;
        if !seen_dot {
            if whole > (cap / unit) { return 0, false; }
            whole = whole * 10 + d;
            if whole > (cap / unit) { return 0, false; }
        } else {
            if frac_digits >= decs {
                if d != 0 { return 0, false; } // Reject silent truncation of non-zero sub-minor digits
                continue;
            }
            frac = frac * 10 + d;
            frac_digits += 1;
        }
    }
    if !seen_digit { return 0, false; }
    while frac_digits < decs {
        frac *= 10;
        frac_digits += 1;
    }
    let total = whole * unit + frac;
    if total < 1 || total > cap { return 0, false; }
    return total, true;
}

// Deterministic, human-readable EIP-191 payment confirmation message.
// Constructed locally by the client and reconstructed independently by the server.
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

fn valid_pay_sign_message(msg: const u8[:]) -> bool {
    return starts_with(msg, "KChat Pay v1\nAction: ") && msg.len <= 512;
}
