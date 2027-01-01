// KChat Server Infrastructure Layer: Cached Crypto Spot Price Feed (USD).
// Keeps in-process micro-USD (1 USD = 1_000_000) prices for all supported assets,
// refreshed periodically in the background reactor tick so GET /kchat/v1/pay/wallet
// never blocks on external market HTTP calls.

namespace price_cache;

import std;
import os;
import channel;
import http.client;
import json;
import kboot_ddd;
import server.domain.crypto_pay;

const DEFAULT_TTL_MS: i64 = 60000;
const RETRY_BACKOFF_MS: i64 = 30000;
const MAX_PRICE_MICRO: i64 = 1000000000000; // $1,000,000 per coin cap

struct PriceSnapshot {
    prices:     i64[6] = [1000000, 1000000, 3000000000, 250000, 95000000000, 180000000],
    updated_ms: i64    = 0,
}

// Order matches server_pay::ASSET_* (USDT=0, USDC=1, ETH=2, TRX=3, BTC=4, SOL=5)
var g_prices_micro: i64[6] = [
    1000000,        // USDT  $1.00
    1000000,        // USDC  $1.00
    3000000000,     // ETH   $3,000.00 (fallback until first live fetch)
    250000,         // TRX   $0.25
    95000000000,    // BTC   $95,000.00
    180000000,      // SOL   $180.00
];
var g_updated_ms: i64 = 0;
var g_last_attempt_ms: i64 = 0;
var g_price_ch: channel::Channel<PriceSnapshot> = channel::Channel<PriceSnapshot> { .. };
var g_price_started: bool = false;

fn price_micro_usd(asset: i32) -> i64
    requires valid: asset >= server_pay::ASSET_USDT && asset < server_pay::ASSET_COUNT
    ensures non_neg: result >= 0
{
    let v = g_prices_micro[asset];
    return if v < 0 { 0 } else { v };
}

fn updated_ms() -> i64 {
    return g_updated_ms;
}

// Parse a decimal USD string (e.g. "95432.18", "0.2543") into exact micro-USD (1 USD = 1_000_000).
fn parse_price_micro_usd(raw: const u8[:]) -> i64, bool {
    let s = trim(raw);
    if s.len == 0 || s.len > 24 { return 0, false; }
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
            if whole > 1000000 { return 0, false; }
            whole = whole * 10 + d;
        } else if frac_digits < 6 {
            frac = frac * 10 + d;
            frac_digits += 1;
        }
    }
    if !seen_digit { return 0, false; }
    while frac_digits < 6 {
        frac *= 10;
        frac_digits += 1;
    }
    let total = whole * 1000000 + frac;
    if total <= 0 || total > MAX_PRICE_MICRO { return 0, false; }
    return total, true;
}

fn feed_disabled() -> bool {
    var v: u8[>..] = [];
    if env("KCHAT_PRICE_FEED", v) {
        let t = trim(v[..]);
        if t == "off" || t == "0" || t == "false" || t == "disabled" { return true; }
    }
    return false;
}

fn fetch_url_json(url: const u8[:], body_out: u8[>..]&) -> bool {
    body_out.clear();
    var req = http::Request { .. };
    req.method.clear(); req.method.append("GET");
    req.url.clear(); req.url.append(url);
    req.allow_private = false;
    req.follow_redirects = true;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 2000;
    req.timeout_ms = 3500;
    req.max_response_bytes = 65536;
    req.headers.append("User-Agent: KChat-Server/1.0\r\nAccept: application/json\r\n");
    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    if !http::request(req, resp, herr) { return false; }
    if resp.status < 200 || resp.status >= 300 || resp.body.len == 0 { return false; }
    body_out.append(resp.body[..]);
    return true;
}

// Parse Binance ticker array into target prices array. Returns count updated.
fn parse_binance_into(body: const u8[:], prices: i64[6]&) -> i32 {
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, err = json::parse(body, nodes, dec);
    if err.len > 0 || !root { return 0; }
    var updated: i32 = 0;
    json::each(root) { item =>
        let sn = json::member(item, "symbol");
        let pn = json::member(item, "price");
        if sn && pn {
            let sym, sok = json::as_string(sn);
            let ps, pok = json::as_string(pn);
            if sok && pok {
                let micro, ok = parse_price_micro_usd(ps);
                if ok {
                    var aid: i32 = -1;
                    if sym == "ETHUSDT" { aid = server_pay::ASSET_ETH; }
                    else if sym == "TRXUSDT" { aid = server_pay::ASSET_TRX; }
                    else if sym == "BTCUSDT" { aid = server_pay::ASSET_BTC; }
                    else if sym == "SOLUSDT" { aid = server_pay::ASSET_SOL; }
                    if aid >= 0 && aid < server_pay::ASSET_COUNT {
                        if prices[aid] != micro {
                            prices[aid] = micro;
                            updated += 1;
                        }
                    }
                }
            }
        }
    };
    return updated;
}

fn read_coingecko_into(root: json::Node?, key: const u8[:], aid: i32, prices: i64[6]&) -> i32 {
    let coin = json::member(root, key);
    if !coin { return 0; }
    let usd = json::member(coin, "usd");
    if !usd { return 0; }
    let num_s, sok = json::as_string(usd);
    if sok {
        let micro, ok = parse_price_micro_usd(num_s);
        if ok && prices[aid] != micro {
            prices[aid] = micro;
            return 1;
        }
        return 0;
    }
    let fv, ok = json::as_f64(usd);
    if !ok || fv <= 0.0 { return 0; }
    let micro = (fv * 1000000.0 + 0.5) as! i64;
    if micro > 0 && micro <= MAX_PRICE_MICRO && prices[aid] != micro {
        prices[aid] = micro;
        return 1;
    }
    return 0;
}

// Parse CoinGecko simple price JSON into target prices array.
fn parse_coingecko_into(body: const u8[:], prices: i64[6]&) -> i32 {
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, err = json::parse(body, nodes, dec);
    if err.len > 0 || !root { return 0; }
    var updated: i32 = 0;
    updated += read_coingecko_into(root, "ethereum", server_pay::ASSET_ETH, prices);
    updated += read_coingecko_into(root, "tron", server_pay::ASSET_TRX, prices);
    updated += read_coingecko_into(root, "bitcoin", server_pay::ASSET_BTC, prices);
    updated += read_coingecko_into(root, "solana", server_pay::ASSET_SOL, prices);
    return updated;
}

// Background OS thread: fetches live spot prices off the single-threaded connect reactor (0ms stall).
thread_fn price_worker(ch: channel::Channel<PriceSnapshot>) {
    var cur = PriceSnapshot { .. };
    var body: u8[>..] = [];
    while true {
        var fetched = false;
        if fetch_url_json("https://api.binance.com/api/v3/ticker/price?symbols=%5B%22ETHUSDT%22,%22TRXUSDT%22,%22BTCUSDT%22,%22SOLUSDT%22%5D", body) {
            let _ = parse_binance_into(body[..], cur.prices);
            fetched = true;
        } else if fetch_url_json("https://api.coingecko.com/api/v3/simple/price?ids=ethereum,tron,bitcoin,solana&vs_currencies=usd", body) {
            let _ = parse_coingecko_into(body[..], cur.prices);
            fetched = true;
        }
        if fetched {
            cur.updated_ms = kboot_ddd::now_ms();
            let _ = channel::try_send<PriceSnapshot>(ch, cur);
            sleep_ms(DEFAULT_TTL_MS);
        } else {
            sleep_ms(RETRY_BACKOFF_MS);
        }
    }
}

fn start_background_fetcher() {
    if g_price_started || feed_disabled() { return; }
    g_price_ch = channel::open<PriceSnapshot>(4);
    let _ = thread_spawn(price_worker, g_price_ch);
    g_price_started = true;
}

// Non-blocking 0us drain called from the connect reactor tick. Returns true if any price changed.
fn poll_updates() -> bool {
    if !g_price_started { return false; }
    var changed = false;
    while true {
        let snap, st = channel::try_recv<PriceSnapshot>(g_price_ch);
        if st <= 0 { break; }
        for a in server_pay::ASSET_COUNT {
            if snap.prices[a] > 0 && snap.prices[a] <= MAX_PRICE_MICRO && g_prices_micro[a] != snap.prices[a] {
                g_prices_micro[a] = snap.prices[a];
                changed = true;
            }
        }
        if snap.updated_ms > g_updated_ms {
            g_updated_ms = snap.updated_ms;
        }
    }
    return changed;
}
