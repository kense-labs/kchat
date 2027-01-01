// KChat Server Infrastructure Layer: Atomic Crypto Ledger, Transfers & Red Packets Repository.
// All balance mutations run inside explicit DB transactions with strict CHECK constraints
// and idempotency keys. Uses only ANSI/dialect-safe SQL compatible with SQLite & PostgreSQL.

namespace pay_repo;

import std;
import kboot_ddd;
import kboot_orm;
import server.domain.crypto_pay;
import server.domain.json_codec;
import server.infrastructure.price_cache;
import server.infrastructure.id_gen;

struct TransferRecord {
    transfer_id:  u8[..64]  = "",
    client_tx_id: u8[..64]  = "",
    sender_id:    u8[..128] = "",
    recipient_id: u8[..128] = "",
    asset:        i32       = 0,
    amount_minor: i64       = 0,
    memo:         u8[..256] = "",
    status:       i32       = 0,
    msg_id:       u8[..128] = "",
    created_time: i64       = 0,
    expires_time: i64       = 0,
    settled_time: i64       = 0,
}

struct RedPacketRecord {
    packet_id:       u8[..64]  = "",
    client_tx_id:    u8[..64]  = "",
    sender_id:       u8[..128] = "",
    target_id:       u8[..128] = "",
    channel_type:    i32       = 1,
    kind:            i32       = 0,
    asset:           i32       = 0,
    total_minor:     i64       = 0,
    remaining_minor: i64       = 0,
    total_count:     i64       = 1,
    claimed_count:   i64       = 0,
    greeting:        u8[..256] = "",
    status:          i32       = 0,
    msg_id:          u8[..128] = "",
    created_time:    i64       = 0,
    expires_time:    i64       = 0,
}

struct ClaimRecord {
    claimer_id:   u8[..128] = "",
    claimer_name: u8[..128] = "",
    amount_minor: i64       = 0,
    is_best_luck: bool      = false,
    claimed_time: i64       = 0,
}

struct ExpiredNotice {
    app_key:      u8[..64]  = "",
    sender_id:    u8[..128] = "",
    target_id:    u8[..128] = "",
    channel_type: i32       = 1,
    is_packet:    bool      = false,
    ref_id:       u8[..64]  = "",
    msg_id:       u8[..128] = "",
    asset:        i32       = 0,
    refund_minor: i64       = 0,
}

fn copy_col(stmt: u64, col: i32, out: u8[>..]&) {
    out.clear();
    let _ = kboot_orm::sqlite_col_text(stmt, col, out);
}

fn set64(dst: u8[..64]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 64 { 64 } else { src.len };
    dst.append(src[..n]);
}

fn set128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 128 { 128 } else { src.len };
    dst.append(src[..n]);
}

fn set256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 256 { 256 } else { src.len };
    dst.append(src[..n]);
}

struct WalletAddrSlot {
    db_handle: u64     = 0,
    app_key:   u8[..64]  = "",
    user_id:   u8[..128] = "",
    address:   u8[..64]  = "",
}

var g_wallet_addr_cache: WalletAddrSlot[>..] = [];

// Single-query lookup for a user's bound EVM wallet address (wallet_identities or 0x login_account),
// with bounded L1 cache (128 slots) since bound wallet addresses are immutable per user.
fn find_user_wallet_address(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    for i in g_wallet_addr_cache.len {
        if g_wallet_addr_cache[i].db_handle == db.handle &&
           g_wallet_addr_cache[i].app_key[..] == app_key &&
           g_wallet_addr_cache[i].user_id[..] == user_id {
            out.append(g_wallet_addr_cache[i].address[..]);
            return out.len > 0;
        }
    }
    let st, err = kboot_orm::db_prepare(db,
        "SELECT COALESCE((SELECT address FROM wallet_identities WHERE app_key=? AND user_id=? ORDER BY is_linked DESC, created_time ASC LIMIT 1), (SELECT CASE WHEN login_account LIKE '0x%' AND length(login_account)=42 THEN login_account ELSE '' END FROM users WHERE app_key=? AND user_id=? LIMIT 1), '')");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 4, user_id);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
    if ok { copy_col(st, 0, out); }
    kboot_orm::sqlite_finalize(st);
    if ok && out.len > 0 {
        if g_wallet_addr_cache.len >= 128 { g_wallet_addr_cache.clear(); }
        var sl = WalletAddrSlot { db_handle: db.handle, .. };
        set64(sl.app_key, app_key);
        set128(sl.user_id, user_id);
        set64(sl.address, out[..]);
        g_wallet_addr_cache.push(sl);
    }
    return ok && out.len > 0;
}

// Single-query lookup returning both nickname and bound wallet address (eliminates 3x N+1 in transfer formatting).
fn load_user_nick_and_wallet(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                             nick_out: u8[>..]&, addr_out: u8[>..]&) {
    nick_out.clear();
    addr_out.clear();
    let st, err = kboot_orm::db_prepare(db,
        "SELECT COALESCE(u.nickname,''), COALESCE((SELECT w.address FROM wallet_identities w WHERE w.app_key=? AND w.user_id=? ORDER BY w.is_linked DESC, w.created_time ASC LIMIT 1), CASE WHEN u.login_account LIKE '0x%' AND length(u.login_account)=42 THEN u.login_account ELSE '' END) FROM users u WHERE u.app_key=? AND u.user_id=? LIMIT 1");
    if !err.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 4, user_id);
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        copy_col(st, 0, nick_out);
        copy_col(st, 1, addr_out);
    }
    kboot_orm::sqlite_finalize(st);
}

// In-process L1 wallet JSON cache (64 slots, 10s TTL, exact write-through invalidation on every mutation).
struct WalletCacheSlot {
    db_handle: u64       = 0,
    app_key:   u8[..64]  = "",
    user_id:   u8[..128] = "",
    ts_ms:     i64       = 0,
    etag:      u8[..64]  = "",
    body_start: i64      = 0,
    body_len:   i64      = 0,
}

root struct WalletCache {
    slots: WalletCacheSlot[>..<] = [],
    blobs: u8[>..<]              = [],
}

var g_wallet_cache = WalletCache { .. };

fn wallet_etag_for(json_body: const u8[:], etag_out: u8[>..]&) {
    etag_out.clear();
    format(etag_out, "W/\"", json_body.len, "-", hash(json_body), "\"");
}

fn wallet_cache_get(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                    now: i64, out_json: u8[>..]&, out_etag: u8[>..]&) -> bool {
    out_json.clear();
    out_etag.clear();
    for i in g_wallet_cache.slots.len {
        let s = g_wallet_cache.slots[i];
        if s.db_handle == db.handle && s.ts_ms > 0 && (now - s.ts_ms) < 10000 &&
           s.app_key[..] == app_key && s.user_id[..] == user_id &&
           s.body_start >= 0 && s.body_start + s.body_len <= g_wallet_cache.blobs.len {
            out_json.append(g_wallet_cache.blobs[s.body_start..s.body_start + s.body_len]);
            out_etag.append(s.etag[..]);
            return true;
        }
    }
    return false;
}

fn wallet_cache_put(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                    now: i64, json_body: const u8[:], etag_out: u8[>..]&) {
    wallet_etag_for(json_body, etag_out);
    if g_wallet_cache.slots.len >= 64 || g_wallet_cache.blobs.len + json_body.len > 524288 {
        g_wallet_cache.slots.clear();
        g_wallet_cache.blobs.clear();
    }
    let start = g_wallet_cache.blobs.len;
    g_wallet_cache.blobs.append(json_body);
    var et_fix: u8[..64] = "";
    set64(et_fix, etag_out[..]);
    for i in g_wallet_cache.slots.len {
        if g_wallet_cache.slots[i].db_handle == db.handle &&
           g_wallet_cache.slots[i].app_key[..] == app_key &&
           g_wallet_cache.slots[i].user_id[..] == user_id {
            g_wallet_cache.slots[i].ts_ms = now;
            g_wallet_cache.slots[i].etag = et_fix;
            g_wallet_cache.slots[i].body_start = start;
            g_wallet_cache.slots[i].body_len = json_body.len;
            return;
        }
    }
    var sl = WalletCacheSlot { db_handle: db.handle, ts_ms: now, body_start: start, body_len: json_body.len, etag: et_fix, .. };
    set64(sl.app_key, app_key);
    set128(sl.user_id, user_id);
    g_wallet_cache.slots.push(sl);
}

fn wallet_cache_invalidate(app_key: const u8[:], user_id: const u8[:]) {
    for i in g_wallet_cache.slots.len {
        if g_wallet_cache.slots[i].app_key[..] == app_key && g_wallet_cache.slots[i].user_id[..] == user_id {
            g_wallet_cache.slots[i].ts_ms = 0;
        }
    }
}

fn wallet_cache_invalidate_all() {
    for i in g_wallet_cache.slots.len {
        g_wallet_cache.slots[i].ts_ms = 0;
    }
}

fn ensure_account_in_tx(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], asset: i32, now: i64) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO wallet_accounts(app_key,user_id,asset,available_minor,locked_minor,updated_time) VALUES(?,?,?,0,0,?) ON CONFLICT DO NOTHING");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 3, asset);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let rc = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
    return rc == kboot_orm::SQLITE_DONE;
}

fn read_available_in_tx(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], asset: i32) -> i64 {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT available_minor FROM wallet_accounts WHERE app_key=? AND user_id=? AND asset=? LIMIT 1");
    if !err.is_ok() { return 0; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 3, asset);
    var v: i64 = 0;
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        v = kboot_orm::sqlite_col_int(st, 0);
    }
    kboot_orm::sqlite_finalize(st);
    return v;
}

fn append_ledger_in_tx(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                       asset: i32, kind: const u8[:], ref_id: const u8[:],
                       delta_avail: i64, delta_locked: i64, now: i64) -> bool {
    var eid: u8[>..] = [];
    eid.append("le_");
    id_gen::rand_alnum(18, eid);
    let bal = read_available_in_tx(db, app_key, user_id, asset);
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO wallet_ledger_entries(app_key,entry_id,user_id,asset,kind,ref_id,delta_available,delta_locked,balance_after,created_time) VALUES(?,?,?,?,?,?,?,?,?,?)");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, eid[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, asset);
    let _ = kboot_orm::sqlite_bind_text(st, 5, kind);
    let _ = kboot_orm::sqlite_bind_text(st, 6, ref_id);
    let _ = kboot_orm::sqlite_bind_int(st, 7, delta_avail);
    let _ = kboot_orm::sqlite_bind_int(st, 8, delta_locked);
    let _ = kboot_orm::sqlite_bind_int(st, 9, bal);
    let _ = kboot_orm::sqlite_bind_int(st, 10, now);
    let rc = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
    return rc == kboot_orm::SQLITE_DONE;
}

fn consume_nonce_in_tx(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], nonce: const u8[:], now: i64) -> bool {
    if nonce.len == 0 { return true; }
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO pay_nonces(app_key,user_id,nonce,created_time) VALUES(?,?,?,?) ON CONFLICT DO NOTHING RETURNING 1");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, nonce);
    let _ = kboot_orm::sqlite_bind_int(st, 4, now);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
    kboot_orm::sqlite_finalize(st);
    return ok;
}

// Dev/test faucet credit
fn faucet_credit(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                 asset: i32, amount_minor: i64, now: i64) -> bool {
    if !server_pay::valid_transfer(asset, amount_minor) { return false; }
    if !kboot_orm::db_begin(db).is_ok() { return false; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    if !ensure_account_in_tx(db, app_key, user_id, asset, now) { return false; }
    let st, err = kboot_orm::db_prepare(db,
        "UPDATE wallet_accounts SET available_minor=available_minor+?, updated_time=? WHERE app_key=? AND user_id=? AND asset=? RETURNING 1");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_int(st, 1, amount_minor);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 4, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 5, asset);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
    kboot_orm::sqlite_finalize(st);
    if !ok { return false; }
    if !append_ledger_in_tx(db, app_key, user_id, asset, "faucet_credit", "faucet", amount_minor, 0, now) { return false; }
    committed = kboot_orm::db_commit(db).is_ok();
    return committed;
}

// Read multi-asset balances and recent ledger entries into JSON string.
fn get_wallet_json(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var avail: i64[6] = [0, 0, 0, 0, 0, 0];
    var locked: i64[6] = [0, 0, 0, 0, 0, 0];
    let st, err = kboot_orm::db_prepare(db,
        "SELECT asset, available_minor, locked_minor FROM wallet_accounts WHERE app_key=? AND user_id=?");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        let a = kboot_orm::sqlite_col_int(st, 0) as! i32;
        if a >= 0 && a < server_pay::ASSET_COUNT {
            avail[a] = kboot_orm::sqlite_col_int(st, 1);
            locked[a] = kboot_orm::sqlite_col_int(st, 2);
        }
    }
    kboot_orm::sqlite_finalize(st);

    var addr: u8[>..] = [];
    let _ = find_user_wallet_address(db, app_key, user_id, addr);

    var prices: i64[6] = [0, 0, 0, 0, 0, 0];
    var usd_avail: i64[6] = [0, 0, 0, 0, 0, 0];
    var total_usd_cents: i64 = 0;
    for a in server_pay::ASSET_COUNT {
        let pm = price_cache::price_micro_usd(a);
        prices[a] = pm;
        let av_non_neg = if avail[a] > 0 { avail[a] } else { 0 };
        let lk_non_neg = if locked[a] > 0 { locked[a] } else { 0 };
        usd_avail[a] = server_pay::usd_cents_for_minor(av_non_neg, a, pm);
        let lk_usd = server_pay::usd_cents_for_minor(lk_non_neg, a, pm);
        total_usd_cents += usd_avail[a] + lk_usd;
    }
    var total_usd_txt: u8[>..] = [];
    server_pay::format_usd_cents(total_usd_cents, total_usd_txt);

    out.push('{');
    json_codec::jb_str(out, "wallet_address", addr[..], false);
    json_codec::jb_i64(out, "total_usd_cents", total_usd_cents, true);
    json_codec::jb_str(out, "total_usd_text", total_usd_txt[..], true);
    json_codec::jb_i64(out, "prices_updated_ms", price_cache::updated_ms(), true);
    out.append(",\"balances\":[");
    for a in server_pay::ASSET_COUNT {
        if a > 0 { out.push(','); }
        var atxt: u8[>..] = [];
        var ltxt: u8[>..] = [];
        var utxt: u8[>..] = [];
        server_pay::format_minor(avail[a], a, atxt);
        server_pay::format_minor(locked[a], a, ltxt);
        server_pay::format_usd_cents(usd_avail[a], utxt);
        out.push('{');
        json_codec::jb_i64(out, "asset_id", a, false);
        json_codec::jb_str(out, "asset", server_pay::asset_code(a), true);
        json_codec::jb_str(out, "network", server_pay::asset_network(a), true);
        json_codec::jb_i64(out, "available_minor", avail[a], true);
        json_codec::jb_i64(out, "locked_minor", locked[a], true);
        json_codec::jb_str(out, "available_text", atxt[..], true);
        json_codec::jb_str(out, "locked_text", ltxt[..], true);
        json_codec::jb_i64(out, "usd_price_micro", prices[a], true);
        json_codec::jb_i64(out, "usd_cents", usd_avail[a], true);
        json_codec::jb_str(out, "usd_text", utxt[..], true);
        out.push('}');
    }
    out.append("],\"ledger\":[");
    let st2, e2 = kboot_orm::db_prepare(db,
        "SELECT entry_id, asset, kind, ref_id, delta_available, delta_locked, balance_after, created_time FROM wallet_ledger_entries WHERE app_key=? AND user_id=? ORDER BY id DESC LIMIT 40");
    if e2.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st2, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st2, 2, user_id);
        var idx: i64 = 0;
        var eid: u8[>..] = [];
        var kind: u8[>..] = [];
        var rid: u8[>..] = [];
        var dtxt: u8[>..] = [];
        while kboot_orm::sqlite_step(st2) == kboot_orm::SQLITE_ROW {
            if idx > 0 { out.push(','); }
            copy_col(st2, 0, eid);
            let asset = kboot_orm::sqlite_col_int(st2, 1) as! i32;
            copy_col(st2, 2, kind);
            copy_col(st2, 3, rid);
            let da = kboot_orm::sqlite_col_int(st2, 4);
            let dl = kboot_orm::sqlite_col_int(st2, 5);
            let ba = kboot_orm::sqlite_col_int(st2, 6);
            let ct = kboot_orm::sqlite_col_int(st2, 7);
            server_pay::format_minor(da, asset, dtxt);
            out.push('{');
            json_codec::jb_str(out, "entry_id", eid[..], false);
            json_codec::jb_str(out, "asset", server_pay::asset_code(asset), true);
            json_codec::jb_i64(out, "asset_id", asset, true);
            json_codec::jb_str(out, "kind", kind[..], true);
            json_codec::jb_str(out, "ref_id", rid[..], true);
            json_codec::jb_i64(out, "delta_available", da, true);
            json_codec::jb_i64(out, "delta_locked", dl, true);
            json_codec::jb_str(out, "delta_text", dtxt[..], true);
            json_codec::jb_i64(out, "balance_after", ba, true);
            json_codec::jb_i64(out, "created_time", ct, true);
            out.push('}');
            idx += 1;
        }
        kboot_orm::sqlite_finalize(st2);
    }
    out.append("]}");
    return true;
}

fn load_transfer_row(st: u64, out: TransferRecord&) {
    var b: u8[>..] = [];
    copy_col(st, 0, b); set64(out.transfer_id, b[..]);
    copy_col(st, 1, b); set64(out.client_tx_id, b[..]);
    copy_col(st, 2, b); set128(out.sender_id, b[..]);
    copy_col(st, 3, b); set128(out.recipient_id, b[..]);
    out.asset = kboot_orm::sqlite_col_int(st, 4) as! i32;
    out.amount_minor = kboot_orm::sqlite_col_int(st, 5);
    copy_col(st, 6, b); set256(out.memo, b[..]);
    out.status = kboot_orm::sqlite_col_int(st, 7) as! i32;
    copy_col(st, 8, b); set128(out.msg_id, b[..]);
    out.created_time = kboot_orm::sqlite_col_int(st, 9);
    out.expires_time = kboot_orm::sqlite_col_int(st, 10);
    out.settled_time = kboot_orm::sqlite_col_int(st, 11);
}

fn find_transfer(db: const kboot_orm::Db&, app_key: const u8[:], transfer_id: const u8[:], out: TransferRecord&) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT transfer_id,client_tx_id,sender_id,recipient_id,asset,amount_minor,memo,status,msg_id,created_time,expires_time,settled_time FROM crypto_transfers WHERE app_key=? AND transfer_id=? LIMIT 1");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, transfer_id);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
    if ok { load_transfer_row(st, out); }
    kboot_orm::sqlite_finalize(st);
    return ok;
}

// Atomic transfer creation: returns 0=ok, 1=replayed(idempotent), 2=insufficient_funds, 3=nonce_replayed, -1=db_error
fn create_transfer_atomic(db: const kboot_orm::Db&, app_key: const u8[:], sender_id: const u8[:],
                          recipient_id: const u8[:], asset: i32, amount_minor: i64,
                          memo: const u8[:], client_tx_id: const u8[:], nonce: const u8[:],
                          ttl_ms: i64, now: i64, out: TransferRecord&) -> i32 {
    if !kboot_orm::db_begin(db).is_ok() { return -1; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }

    if client_tx_id.len > 0 {
        let std, ed = kboot_orm::db_prepare(db,
            "SELECT transfer_id,client_tx_id,sender_id,recipient_id,asset,amount_minor,memo,status,msg_id,created_time,expires_time,settled_time FROM crypto_transfers WHERE app_key=? AND sender_id=? AND client_tx_id=? LIMIT 1");
        if ed.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(std, 1, app_key);
            let _ = kboot_orm::sqlite_bind_text(std, 2, sender_id);
            let _ = kboot_orm::sqlite_bind_text(std, 3, client_tx_id);
            let dup = kboot_orm::sqlite_step(std) == kboot_orm::SQLITE_ROW;
            if dup { load_transfer_row(std, out); }
            kboot_orm::sqlite_finalize(std);
            if dup {
                committed = kboot_orm::db_commit(db).is_ok();
                return 1;
            }
        }
    }
    if !consume_nonce_in_tx(db, app_key, sender_id, nonce, now) { return 3; }
    if !ensure_account_in_tx(db, app_key, sender_id, asset, now) { return -1; }

    let st_deb, edb = kboot_orm::db_prepare(db,
        "UPDATE wallet_accounts SET available_minor=available_minor-?, locked_minor=locked_minor+?, updated_time=? WHERE app_key=? AND user_id=? AND asset=? AND available_minor>=? RETURNING 1");
    if !edb.is_ok() { return -1; }
    let _ = kboot_orm::sqlite_bind_int(st_deb, 1, amount_minor);
    let _ = kboot_orm::sqlite_bind_int(st_deb, 2, amount_minor);
    let _ = kboot_orm::sqlite_bind_int(st_deb, 3, now);
    let _ = kboot_orm::sqlite_bind_text(st_deb, 4, app_key);
    let _ = kboot_orm::sqlite_bind_text(st_deb, 5, sender_id);
    let _ = kboot_orm::sqlite_bind_int(st_deb, 6, asset);
    let _ = kboot_orm::sqlite_bind_int(st_deb, 7, amount_minor);
    let ok_deb = kboot_orm::sqlite_step(st_deb) == kboot_orm::SQLITE_ROW;
    kboot_orm::sqlite_finalize(st_deb);
    if !ok_deb { return 2; }

    var tid: u8[>..] = [];
    tid.append("tx_");
    id_gen::rand_alnum(18, tid);
    let eff_ttl = if ttl_ms > 0 { ttl_ms } else { server_pay::DEFAULT_TTL_MS };
    let exp = now + eff_ttl;

    let st_ins, eins = kboot_orm::db_prepare(db,
        "INSERT INTO crypto_transfers(app_key,transfer_id,client_tx_id,sender_id,recipient_id,asset,amount_minor,memo,status,msg_id,created_time,expires_time,settled_time) VALUES(?,?,?,?,?,?,?,?,0,'',?,?,0) ON CONFLICT DO NOTHING RETURNING 1");
    if !eins.is_ok() { return -1; }
    let _ = kboot_orm::sqlite_bind_text(st_ins, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st_ins, 2, tid[..]);
    let _ = kboot_orm::sqlite_bind_text(st_ins, 3, client_tx_id);
    let _ = kboot_orm::sqlite_bind_text(st_ins, 4, sender_id);
    let _ = kboot_orm::sqlite_bind_text(st_ins, 5, recipient_id);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 6, asset);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 7, amount_minor);
    let _ = kboot_orm::sqlite_bind_text(st_ins, 8, memo);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 9, now);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 10, exp);
    let ok_ins = kboot_orm::sqlite_step(st_ins) == kboot_orm::SQLITE_ROW;
    kboot_orm::sqlite_finalize(st_ins);
    if !ok_ins {
        if client_tx_id.len > 0 {
            let _ = kboot_orm::db_rollback(db);
            committed = true;
            let std2, ed2 = kboot_orm::db_prepare(db,
                "SELECT transfer_id,client_tx_id,sender_id,recipient_id,asset,amount_minor,memo,status,msg_id,created_time,expires_time,settled_time FROM crypto_transfers WHERE app_key=? AND sender_id=? AND client_tx_id=? LIMIT 1");
            if ed2.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(std2, 1, app_key);
                let _ = kboot_orm::sqlite_bind_text(std2, 2, sender_id);
                let _ = kboot_orm::sqlite_bind_text(std2, 3, client_tx_id);
                let dup2 = kboot_orm::sqlite_step(std2) == kboot_orm::SQLITE_ROW;
                if dup2 { load_transfer_row(std2, out); }
                kboot_orm::sqlite_finalize(std2);
                if dup2 { return 1; }
            }
        }
        return -1;
    }

    if !append_ledger_in_tx(db, app_key, sender_id, asset, "transfer_send_lock", tid[..], -amount_minor, amount_minor, now) {
        return -1;
    }
    committed = kboot_orm::db_commit(db).is_ok();
    if !committed { return -1; }

    set64(out.transfer_id, tid[..]);
    set64(out.client_tx_id, client_tx_id);
    set128(out.sender_id, sender_id);
    set128(out.recipient_id, recipient_id);
    out.asset = asset;
    out.amount_minor = amount_minor;
    set256(out.memo, memo);
    out.status = server_pay::TX_PENDING;
    out.msg_id.clear();
    out.created_time = now;
    out.expires_time = exp;
    out.settled_time = 0;
    return 0;
}

fn attach_transfer_msg_id(db: const kboot_orm::Db&, app_key: const u8[:], transfer_id: const u8[:], msg_id: const u8[:]) {
    let st, err = kboot_orm::db_prepare(db, "UPDATE crypto_transfers SET msg_id=? WHERE app_key=? AND transfer_id=?");
    if !err.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, msg_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 3, transfer_id);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

// Atomic transfer settlement (accept=true -> TX_ACCEPTED, accept=false -> TX_DECLINED).
// Returns: 0=settled, 1=not_found, 2=forbidden, 3=already_settled, 4=expired, -1=db_error
fn settle_transfer_atomic(db: const kboot_orm::Db&, app_key: const u8[:], transfer_id: const u8[:],
                          actor_id: const u8[:], accept: bool, now: i64, out: TransferRecord&) -> i32 {
    if !kboot_orm::db_begin(db).is_ok() { return -1; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }

    if !find_transfer(db, app_key, transfer_id, out) { return 1; }
    if out.recipient_id[..] != actor_id { return 2; }
    if out.status != server_pay::TX_PENDING { return 3; }
    if now >= out.expires_time { return 4; }

    let next_st = if accept { server_pay::TX_ACCEPTED } else { server_pay::TX_DECLINED };
    let st_u, eu = kboot_orm::db_prepare(db,
        "UPDATE crypto_transfers SET status=?, settled_time=? WHERE app_key=? AND transfer_id=? AND status=0 RETURNING 1");
    if !eu.is_ok() { return -1; }
    let _ = kboot_orm::sqlite_bind_int(st_u, 1, next_st);
    let _ = kboot_orm::sqlite_bind_int(st_u, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st_u, 3, app_key);
    let _ = kboot_orm::sqlite_bind_text(st_u, 4, transfer_id);
    let ok_u = kboot_orm::sqlite_step(st_u) == kboot_orm::SQLITE_ROW;
    kboot_orm::sqlite_finalize(st_u);
    if !ok_u { return 3; }

    if accept {
        // Sender: locked -= amt; Recipient: available += amt
        let st_s, es = kboot_orm::db_prepare(db,
            "UPDATE wallet_accounts SET locked_minor=locked_minor-?, updated_time=? WHERE app_key=? AND user_id=? AND asset=? AND locked_minor>=? RETURNING 1");
        if !es.is_ok() { return -1; }
        let _ = kboot_orm::sqlite_bind_int(st_s, 1, out.amount_minor);
        let _ = kboot_orm::sqlite_bind_int(st_s, 2, now);
        let _ = kboot_orm::sqlite_bind_text(st_s, 3, app_key);
        let _ = kboot_orm::sqlite_bind_text(st_s, 4, out.sender_id[..]);
        let _ = kboot_orm::sqlite_bind_int(st_s, 5, out.asset);
        let _ = kboot_orm::sqlite_bind_int(st_s, 6, out.amount_minor);
        let ok_s = kboot_orm::sqlite_step(st_s) == kboot_orm::SQLITE_ROW;
        kboot_orm::sqlite_finalize(st_s);
        if !ok_s { return -1; }

        if !ensure_account_in_tx(db, app_key, out.recipient_id[..], out.asset, now) { return -1; }
        let st_r, er = kboot_orm::db_prepare(db,
            "UPDATE wallet_accounts SET available_minor=available_minor+?, updated_time=? WHERE app_key=? AND user_id=? AND asset=? RETURNING 1");
        if !er.is_ok() { return -1; }
        let _ = kboot_orm::sqlite_bind_int(st_r, 1, out.amount_minor);
        let _ = kboot_orm::sqlite_bind_int(st_r, 2, now);
        let _ = kboot_orm::sqlite_bind_text(st_r, 3, app_key);
        let _ = kboot_orm::sqlite_bind_text(st_r, 4, out.recipient_id[..]);
        let _ = kboot_orm::sqlite_bind_int(st_r, 5, out.asset);
        let ok_r = kboot_orm::sqlite_step(st_r) == kboot_orm::SQLITE_ROW;
        kboot_orm::sqlite_finalize(st_r);
        if !ok_r { return -1; }

        if !append_ledger_in_tx(db, app_key, out.sender_id[..], out.asset, "transfer_settled", transfer_id, 0, -out.amount_minor, now) { return -1; }
        if !append_ledger_in_tx(db, app_key, out.recipient_id[..], out.asset, "transfer_received", transfer_id, out.amount_minor, 0, now) { return -1; }
    } else {
        // Declined: return locked to sender available
        let st_s, es = kboot_orm::db_prepare(db,
            "UPDATE wallet_accounts SET locked_minor=locked_minor-?, available_minor=available_minor+?, updated_time=? WHERE app_key=? AND user_id=? AND asset=? AND locked_minor>=? RETURNING 1");
        if !es.is_ok() { return -1; }
        let _ = kboot_orm::sqlite_bind_int(st_s, 1, out.amount_minor);
        let _ = kboot_orm::sqlite_bind_int(st_s, 2, out.amount_minor);
        let _ = kboot_orm::sqlite_bind_int(st_s, 3, now);
        let _ = kboot_orm::sqlite_bind_text(st_s, 4, app_key);
        let _ = kboot_orm::sqlite_bind_text(st_s, 5, out.sender_id[..]);
        let _ = kboot_orm::sqlite_bind_int(st_s, 6, out.asset);
        let _ = kboot_orm::sqlite_bind_int(st_s, 7, out.amount_minor);
        let ok_s = kboot_orm::sqlite_step(st_s) == kboot_orm::SQLITE_ROW;
        kboot_orm::sqlite_finalize(st_s);
        if !ok_s { return -1; }
        if !append_ledger_in_tx(db, app_key, out.sender_id[..], out.asset, "transfer_declined_refund", transfer_id, out.amount_minor, -out.amount_minor, now) { return -1; }
    }

    committed = kboot_orm::db_commit(db).is_ok();
    if !committed { return -1; }
    out.status = next_st;
    out.settled_time = now;
    return 0;
}

fn load_packet_row(st: u64, out: RedPacketRecord&) {
    var b: u8[>..] = [];
    copy_col(st, 0, b); set64(out.packet_id, b[..]);
    copy_col(st, 1, b); set64(out.client_tx_id, b[..]);
    copy_col(st, 2, b); set128(out.sender_id, b[..]);
    copy_col(st, 3, b); set128(out.target_id, b[..]);
    out.channel_type = kboot_orm::sqlite_col_int(st, 4) as! i32;
    out.kind = kboot_orm::sqlite_col_int(st, 5) as! i32;
    out.asset = kboot_orm::sqlite_col_int(st, 6) as! i32;
    out.total_minor = kboot_orm::sqlite_col_int(st, 7);
    out.remaining_minor = kboot_orm::sqlite_col_int(st, 8);
    out.total_count = kboot_orm::sqlite_col_int(st, 9);
    out.claimed_count = kboot_orm::sqlite_col_int(st, 10);
    copy_col(st, 11, b); set256(out.greeting, b[..]);
    out.status = kboot_orm::sqlite_col_int(st, 12) as! i32;
    copy_col(st, 13, b); set128(out.msg_id, b[..]);
    out.created_time = kboot_orm::sqlite_col_int(st, 14);
    out.expires_time = kboot_orm::sqlite_col_int(st, 15);
}

fn find_red_packet(db: const kboot_orm::Db&, app_key: const u8[:], packet_id: const u8[:], out: RedPacketRecord&) -> bool {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT packet_id,client_tx_id,sender_id,target_id,channel_type,kind,asset,total_minor,remaining_minor,total_count,claimed_count,greeting,status,msg_id,created_time,expires_time FROM red_packets WHERE app_key=? AND packet_id=? LIMIT 1");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, packet_id);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
    if ok { load_packet_row(st, out); }
    kboot_orm::sqlite_finalize(st);
    return ok;
}

// Atomic red packet creation: returns 0=ok, 1=replayed, 2=insufficient_funds, 3=nonce_replayed, -1=db_error
fn create_red_packet_atomic(db: const kboot_orm::Db&, app_key: const u8[:], sender_id: const u8[:],
                            target_id: const u8[:], channel_type: i32, kind: i32, asset: i32,
                            total_minor: i64, total_count: i64, greeting: const u8[:],
                            client_tx_id: const u8[:], nonce: const u8[:], ttl_ms: i64,
                            now: i64, out: RedPacketRecord&) -> i32 {
    if !kboot_orm::db_begin(db).is_ok() { return -1; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }

    if client_tx_id.len > 0 {
        let std, ed = kboot_orm::db_prepare(db,
            "SELECT packet_id,client_tx_id,sender_id,target_id,channel_type,kind,asset,total_minor,remaining_minor,total_count,claimed_count,greeting,status,msg_id,created_time,expires_time FROM red_packets WHERE app_key=? AND sender_id=? AND client_tx_id=? LIMIT 1");
        if ed.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(std, 1, app_key);
            let _ = kboot_orm::sqlite_bind_text(std, 2, sender_id);
            let _ = kboot_orm::sqlite_bind_text(std, 3, client_tx_id);
            let dup = kboot_orm::sqlite_step(std) == kboot_orm::SQLITE_ROW;
            if dup { load_packet_row(std, out); }
            kboot_orm::sqlite_finalize(std);
            if dup {
                committed = kboot_orm::db_commit(db).is_ok();
                return 1;
            }
        }
    }
    if !consume_nonce_in_tx(db, app_key, sender_id, nonce, now) { return 3; }
    if !ensure_account_in_tx(db, app_key, sender_id, asset, now) { return -1; }

    let st_deb, edb = kboot_orm::db_prepare(db,
        "UPDATE wallet_accounts SET available_minor=available_minor-?, locked_minor=locked_minor+?, updated_time=? WHERE app_key=? AND user_id=? AND asset=? AND available_minor>=? RETURNING 1");
    if !edb.is_ok() { return -1; }
    let _ = kboot_orm::sqlite_bind_int(st_deb, 1, total_minor);
    let _ = kboot_orm::sqlite_bind_int(st_deb, 2, total_minor);
    let _ = kboot_orm::sqlite_bind_int(st_deb, 3, now);
    let _ = kboot_orm::sqlite_bind_text(st_deb, 4, app_key);
    let _ = kboot_orm::sqlite_bind_text(st_deb, 5, sender_id);
    let _ = kboot_orm::sqlite_bind_int(st_deb, 6, asset);
    let _ = kboot_orm::sqlite_bind_int(st_deb, 7, total_minor);
    let ok_deb = kboot_orm::sqlite_step(st_deb) == kboot_orm::SQLITE_ROW;
    kboot_orm::sqlite_finalize(st_deb);
    if !ok_deb { return 2; }

    var pid: u8[>..] = [];
    pid.append("rp_");
    id_gen::rand_alnum(18, pid);
    let eff_ttl = if ttl_ms > 0 { ttl_ms } else { server_pay::DEFAULT_TTL_MS };
    let exp = now + eff_ttl;

    let st_ins, eins = kboot_orm::db_prepare(db,
        "INSERT INTO red_packets(app_key,packet_id,client_tx_id,sender_id,target_id,channel_type,kind,asset,total_minor,remaining_minor,total_count,claimed_count,greeting,status,msg_id,created_time,expires_time) VALUES(?,?,?,?,?,?,?,?,?,?,?,0,?,0,'',?,?) ON CONFLICT DO NOTHING RETURNING 1");
    if !eins.is_ok() { return -1; }
    let _ = kboot_orm::sqlite_bind_text(st_ins, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st_ins, 2, pid[..]);
    let _ = kboot_orm::sqlite_bind_text(st_ins, 3, client_tx_id);
    let _ = kboot_orm::sqlite_bind_text(st_ins, 4, sender_id);
    let _ = kboot_orm::sqlite_bind_text(st_ins, 5, target_id);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 6, channel_type);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 7, kind);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 8, asset);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 9, total_minor);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 10, total_minor);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 11, total_count);
    let _ = kboot_orm::sqlite_bind_text(st_ins, 12, greeting);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 13, now);
    let _ = kboot_orm::sqlite_bind_int(st_ins, 14, exp);
    let ok_ins = kboot_orm::sqlite_step(st_ins) == kboot_orm::SQLITE_ROW;
    kboot_orm::sqlite_finalize(st_ins);
    if !ok_ins {
        if client_tx_id.len > 0 {
            let _ = kboot_orm::db_rollback(db);
            committed = true;
            let std2, ed2 = kboot_orm::db_prepare(db,
                "SELECT packet_id,client_tx_id,sender_id,target_id,channel_type,kind,asset,total_minor,remaining_minor,total_count,claimed_count,greeting,status,msg_id,created_time,expires_time FROM red_packets WHERE app_key=? AND sender_id=? AND client_tx_id=? LIMIT 1");
            if ed2.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(std2, 1, app_key);
                let _ = kboot_orm::sqlite_bind_text(std2, 2, sender_id);
                let _ = kboot_orm::sqlite_bind_text(std2, 3, client_tx_id);
                let dup2 = kboot_orm::sqlite_step(std2) == kboot_orm::SQLITE_ROW;
                if dup2 { load_packet_row(std2, out); }
                kboot_orm::sqlite_finalize(std2);
                if dup2 { return 1; }
            }
        }
        return -1;
    }

    if !append_ledger_in_tx(db, app_key, sender_id, asset, "red_packet_send_lock", pid[..], -total_minor, total_minor, now) {
        return -1;
    }
    committed = kboot_orm::db_commit(db).is_ok();
    if !committed { return -1; }

    set64(out.packet_id, pid[..]);
    set64(out.client_tx_id, client_tx_id);
    set128(out.sender_id, sender_id);
    set128(out.target_id, target_id);
    out.channel_type = channel_type;
    out.kind = kind;
    out.asset = asset;
    out.total_minor = total_minor;
    out.remaining_minor = total_minor;
    out.total_count = total_count;
    out.claimed_count = 0;
    set256(out.greeting, greeting);
    out.status = server_pay::RP_OPEN;
    out.msg_id.clear();
    out.created_time = now;
    out.expires_time = exp;
    return 0;
}

fn attach_packet_msg_id(db: const kboot_orm::Db&, app_key: const u8[:], packet_id: const u8[:], msg_id: const u8[:]) {
    let st, err = kboot_orm::db_prepare(db, "UPDATE red_packets SET msg_id=? WHERE app_key=? AND packet_id=?");
    if !err.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, msg_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 3, packet_id);
    let _ = kboot_orm::sqlite_step(st);
    kboot_orm::sqlite_finalize(st);
}

// Atomic red packet claim.
// Returns: 0=claimed, 1=not_found, 2=already_claimed, 3=claimed_out, 4=expired, -1=db_error
fn claim_red_packet_atomic(db: const kboot_orm::Db&, app_key: const u8[:], packet_id: const u8[:],
                           claimer_id: const u8[:], entropy: u64, now: i64,
                           out_pkt: RedPacketRecord&, claimed_minor: i64&) -> i32 {
    claimed_minor = 0;
    if !kboot_orm::db_begin(db).is_ok() { return -1; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }

    if !find_red_packet(db, app_key, packet_id, out_pkt) { return 1; }
    // Check if already claimed
    let st_chk, echk = kboot_orm::db_prepare(db,
        "SELECT amount_minor FROM red_packet_claims WHERE app_key=? AND packet_id=? AND claimer_id=? LIMIT 1");
    if echk.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st_chk, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st_chk, 2, packet_id);
        let _ = kboot_orm::sqlite_bind_text(st_chk, 3, claimer_id);
        let has = kboot_orm::sqlite_step(st_chk) == kboot_orm::SQLITE_ROW;
        if has { claimed_minor = kboot_orm::sqlite_col_int(st_chk, 0); }
        kboot_orm::sqlite_finalize(st_chk);
        if has { return 2; }
    }
    if out_pkt.status == server_pay::RP_EXPIRED || now >= out_pkt.expires_time { return 4; }
    if out_pkt.status != server_pay::RP_OPEN || out_pkt.claimed_count >= out_pkt.total_count || out_pkt.remaining_minor <= 0 {
        return 3;
    }

    let left = out_pkt.total_count - out_pkt.claimed_count;
    if out_pkt.remaining_minor < left || left < 1 || out_pkt.remaining_minor > server_pay::MAX_STABLE_MINOR {
        return -1;
    }
    let share = if out_pkt.kind == server_pay::RP_LUCKY {
        server_pay::lucky_share(out_pkt.remaining_minor, left, entropy)
    } else {
        server_pay::equal_share(out_pkt.remaining_minor, left)
    };
    let next_rem = out_pkt.remaining_minor - share;
    let next_cnt = out_pkt.claimed_count + 1;
    let next_st = if next_cnt >= out_pkt.total_count { server_pay::RP_CLAIMED_OUT } else { server_pay::RP_OPEN };

    // Conditional update protects against concurrent over-claim
    let st_u, eu = kboot_orm::db_prepare(db,
        "UPDATE red_packets SET remaining_minor=?, claimed_count=?, status=? WHERE app_key=? AND packet_id=? AND status=0 AND claimed_count=? AND remaining_minor=? RETURNING 1");
    if !eu.is_ok() { return -1; }
    let _ = kboot_orm::sqlite_bind_int(st_u, 1, next_rem);
    let _ = kboot_orm::sqlite_bind_int(st_u, 2, next_cnt);
    let _ = kboot_orm::sqlite_bind_int(st_u, 3, next_st);
    let _ = kboot_orm::sqlite_bind_text(st_u, 4, app_key);
    let _ = kboot_orm::sqlite_bind_text(st_u, 5, packet_id);
    let _ = kboot_orm::sqlite_bind_int(st_u, 6, out_pkt.claimed_count);
    let _ = kboot_orm::sqlite_bind_int(st_u, 7, out_pkt.remaining_minor);
    let ok_u = kboot_orm::sqlite_step(st_u) == kboot_orm::SQLITE_ROW;
    kboot_orm::sqlite_finalize(st_u);
    if !ok_u { return 5; }

    let st_ci, eci = kboot_orm::db_prepare(db,
        "INSERT INTO red_packet_claims(app_key,packet_id,claimer_id,amount_minor,is_best_luck,claimed_time) VALUES(?,?,?,?,0,?)");
    if !eci.is_ok() { return -1; }
    let _ = kboot_orm::sqlite_bind_text(st_ci, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st_ci, 2, packet_id);
    let _ = kboot_orm::sqlite_bind_text(st_ci, 3, claimer_id);
    let _ = kboot_orm::sqlite_bind_int(st_ci, 4, share);
    let _ = kboot_orm::sqlite_bind_int(st_ci, 5, now);
    let ok_ci = kboot_orm::sqlite_step(st_ci) == kboot_orm::SQLITE_DONE;
    kboot_orm::sqlite_finalize(st_ci);
    if !ok_ci { return 2; }

    // If all claimed and lucky group packet (total_count > 1), mark best luck winner
    if next_st == server_pay::RP_CLAIMED_OUT && out_pkt.kind == server_pay::RP_LUCKY && out_pkt.total_count > 1 {
        let st_best, ebest = kboot_orm::db_prepare(db,
            "SELECT claimer_id FROM red_packet_claims WHERE app_key=? AND packet_id=? ORDER BY amount_minor DESC, claimed_time ASC LIMIT 1");
        if ebest.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st_best, 1, app_key);
            let _ = kboot_orm::sqlite_bind_text(st_best, 2, packet_id);
            var best_uid: u8[>..] = [];
            let has_best = kboot_orm::sqlite_step(st_best) == kboot_orm::SQLITE_ROW;
            if has_best { copy_col(st_best, 0, best_uid); }
            kboot_orm::sqlite_finalize(st_best);
            if has_best && best_uid.len > 0 {
                let st_mb, emb = kboot_orm::db_prepare(db,
                    "UPDATE red_packet_claims SET is_best_luck=1 WHERE app_key=? AND packet_id=? AND claimer_id=?");
                if emb.is_ok() {
                    let _ = kboot_orm::sqlite_bind_text(st_mb, 1, app_key);
                    let _ = kboot_orm::sqlite_bind_text(st_mb, 2, packet_id);
                    let _ = kboot_orm::sqlite_bind_text(st_mb, 3, best_uid[..]);
                    let _ = kboot_orm::sqlite_step(st_mb);
                    kboot_orm::sqlite_finalize(st_mb);
                }
            }
        }
    }

    // Move share from sender locked to claimer available
    let st_s, es = kboot_orm::db_prepare(db,
        "UPDATE wallet_accounts SET locked_minor=locked_minor-?, updated_time=? WHERE app_key=? AND user_id=? AND asset=? AND locked_minor>=? RETURNING 1");
    if !es.is_ok() { return -1; }
    let _ = kboot_orm::sqlite_bind_int(st_s, 1, share);
    let _ = kboot_orm::sqlite_bind_int(st_s, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st_s, 3, app_key);
    let _ = kboot_orm::sqlite_bind_text(st_s, 4, out_pkt.sender_id[..]);
    let _ = kboot_orm::sqlite_bind_int(st_s, 5, out_pkt.asset);
    let _ = kboot_orm::sqlite_bind_int(st_s, 6, share);
    let ok_s = kboot_orm::sqlite_step(st_s) == kboot_orm::SQLITE_ROW;
    kboot_orm::sqlite_finalize(st_s);
    if !ok_s { return -1; }

    if !ensure_account_in_tx(db, app_key, claimer_id, out_pkt.asset, now) { return -1; }
    let st_r, er = kboot_orm::db_prepare(db,
        "UPDATE wallet_accounts SET available_minor=available_minor+?, updated_time=? WHERE app_key=? AND user_id=? AND asset=? RETURNING 1");
    if !er.is_ok() { return -1; }
    let _ = kboot_orm::sqlite_bind_int(st_r, 1, share);
    let _ = kboot_orm::sqlite_bind_int(st_r, 2, now);
    let _ = kboot_orm::sqlite_bind_text(st_r, 3, app_key);
    let _ = kboot_orm::sqlite_bind_text(st_r, 4, claimer_id);
    let _ = kboot_orm::sqlite_bind_int(st_r, 5, out_pkt.asset);
    let ok_r = kboot_orm::sqlite_step(st_r) == kboot_orm::SQLITE_ROW;
    kboot_orm::sqlite_finalize(st_r);
    if !ok_r { return -1; }

    if !append_ledger_in_tx(db, app_key, out_pkt.sender_id[..], out_pkt.asset, "red_packet_disbursed", packet_id, 0, -share, now) { return -1; }
    if !append_ledger_in_tx(db, app_key, claimer_id, out_pkt.asset, "red_packet_claimed", packet_id, share, 0, now) { return -1; }

    committed = kboot_orm::db_commit(db).is_ok();
    if !committed { return -1; }
    out_pkt.remaining_minor = next_rem;
    out_pkt.claimed_count = next_cnt;
    out_pkt.status = next_st;
    claimed_minor = share;
    return 0;
}

fn list_packet_claims(db: const kboot_orm::Db&, app_key: const u8[:], packet_id: const u8[:], out: ClaimRecord[>..]&) {
    out.clear();
    let st, err = kboot_orm::db_prepare(db,
        "SELECT c.claimer_id, COALESCE(u.nickname, ''), c.amount_minor, c.is_best_luck, c.claimed_time FROM red_packet_claims c LEFT JOIN users u ON u.app_key=c.app_key AND u.user_id=c.claimer_id WHERE c.app_key=? AND c.packet_id=? ORDER BY c.claimed_time ASC");
    if !err.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, packet_id);
    var uid: u8[>..] = [];
    var uname: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        var r = ClaimRecord { .. };
        copy_col(st, 0, uid);
        copy_col(st, 1, uname);
        set128(r.claimer_id, uid[..]);
        set128(r.claimer_name, uname[..]);
        r.amount_minor = kboot_orm::sqlite_col_int(st, 2);
        r.is_best_luck = kboot_orm::sqlite_col_int(st, 3) != 0;
        r.claimed_time = kboot_orm::sqlite_col_int(st, 4);
        out.push(r);
    }
    kboot_orm::sqlite_finalize(st);
}

// Sweep expired transfers and red packets (up to 32 each per pass) and refund locked funds atomically.
fn sweep_expired(db: const kboot_orm::Db&, now: i64, notices: ExpiredNotice[>..]&, app_key_filter: const u8[:] = "") -> i64 {
    notices.clear();
    var refunded: i64 = 0;

    // 1. Expired transfers
    var exp_tids: u8[>..] = [];
    var exp_tapps: u8[>..] = [];
    let sql_t = if app_key_filter.len > 0 {
        "SELECT app_key, transfer_id FROM crypto_transfers WHERE status=0 AND expires_time<=? AND app_key=? LIMIT 32"
    } else {
        "SELECT app_key, transfer_id FROM crypto_transfers WHERE status=0 AND expires_time<=? LIMIT 32"
    };
    let st_t, et = kboot_orm::db_prepare(db, sql_t);
    if et.is_ok() {
        let _ = kboot_orm::sqlite_bind_int(st_t, 1, now);
        if app_key_filter.len > 0 { let _ = kboot_orm::sqlite_bind_text(st_t, 2, app_key_filter); }
        var ak: u8[>..] = [];
        var id: u8[>..] = [];
        while kboot_orm::sqlite_step(st_t) == kboot_orm::SQLITE_ROW {
            copy_col(st_t, 0, ak);
            copy_col(st_t, 1, id);
            if exp_tids.len > 0 { exp_tids.push('\n'); exp_tapps.push('\n'); }
            exp_tids.append(id[..]);
            exp_tapps.append(ak[..]);
        }
        kboot_orm::sqlite_finalize(st_t);
    }
    var pos: i64 = 0;
    var apos: i64 = 0;
    while pos < exp_tids.len {
        let nl = find(exp_tids[pos..], "\n");
        let end = if nl < 0 { exp_tids.len } else { pos + nl };
        let anl = find(exp_tapps[apos..], "\n");
        let aend = if anl < 0 { exp_tapps.len } else { apos + anl };
        let tid = exp_tids[pos..end];
        let ak = exp_tapps[apos..aend];
        if tid.len > 0 && ak.len > 0 && kboot_orm::db_begin(db).is_ok() {
            var committed = false;
            var rec = TransferRecord { .. };
            if find_transfer(db, ak, tid, rec) && rec.status == server_pay::TX_PENDING && now >= rec.expires_time {
                let stu, eu = kboot_orm::db_prepare(db,
                    "UPDATE crypto_transfers SET status=3, settled_time=? WHERE app_key=? AND transfer_id=? AND status=0 RETURNING 1");
                if eu.is_ok() {
                    let _ = kboot_orm::sqlite_bind_int(stu, 1, now);
                    let _ = kboot_orm::sqlite_bind_text(stu, 2, ak);
                    let _ = kboot_orm::sqlite_bind_text(stu, 3, tid);
                    let ok = kboot_orm::sqlite_step(stu) == kboot_orm::SQLITE_ROW;
                    kboot_orm::sqlite_finalize(stu);
                    if ok {
                        let sts, es = kboot_orm::db_prepare(db,
                            "UPDATE wallet_accounts SET locked_minor=locked_minor-?, available_minor=available_minor+?, updated_time=? WHERE app_key=? AND user_id=? AND asset=? AND locked_minor>=? RETURNING 1");
                        if es.is_ok() {
                            let _ = kboot_orm::sqlite_bind_int(sts, 1, rec.amount_minor);
                            let _ = kboot_orm::sqlite_bind_int(sts, 2, rec.amount_minor);
                            let _ = kboot_orm::sqlite_bind_int(sts, 3, now);
                            let _ = kboot_orm::sqlite_bind_text(sts, 4, ak);
                            let _ = kboot_orm::sqlite_bind_text(sts, 5, rec.sender_id[..]);
                            let _ = kboot_orm::sqlite_bind_int(sts, 6, rec.asset);
                            let _ = kboot_orm::sqlite_bind_int(sts, 7, rec.amount_minor);
                            let oks = kboot_orm::sqlite_step(sts) == kboot_orm::SQLITE_ROW;
                            kboot_orm::sqlite_finalize(sts);
                            if oks && append_ledger_in_tx(db, ak, rec.sender_id[..], rec.asset, "transfer_expired_refund", tid, rec.amount_minor, -rec.amount_minor, now) {
                                committed = kboot_orm::db_commit(db).is_ok();
                                if committed {
                                    refunded += 1;
                                    var n = ExpiredNotice { channel_type: 1, is_packet: false, asset: rec.asset, refund_minor: rec.amount_minor, .. };
                                    set64(n.app_key, ak);
                                    set128(n.sender_id, rec.sender_id[..]);
                                    set128(n.target_id, rec.recipient_id[..]);
                                    set64(n.ref_id, tid);
                                    set128(n.msg_id, rec.msg_id[..]);
                                    notices.push(n);
                                }
                            }
                        }
                    }
                }
            }
            if !committed { let _ = kboot_orm::db_rollback(db); }
        }
        if nl < 0 { break; }
        pos = end + 1;
        apos = aend + 1;
    }

    // 2. Expired red packets
    var exp_pids: u8[>..] = [];
    var exp_papps: u8[>..] = [];
    let sql_p = if app_key_filter.len > 0 {
        "SELECT app_key, packet_id FROM red_packets WHERE status=0 AND expires_time<=? AND app_key=? LIMIT 32"
    } else {
        "SELECT app_key, packet_id FROM red_packets WHERE status=0 AND expires_time<=? LIMIT 32"
    };
    let st_p, ep = kboot_orm::db_prepare(db, sql_p);
    if ep.is_ok() {
        let _ = kboot_orm::sqlite_bind_int(st_p, 1, now);
        if app_key_filter.len > 0 { let _ = kboot_orm::sqlite_bind_text(st_p, 2, app_key_filter); }
        var ak: u8[>..] = [];
        var id: u8[>..] = [];
        while kboot_orm::sqlite_step(st_p) == kboot_orm::SQLITE_ROW {
            copy_col(st_p, 0, ak);
            copy_col(st_p, 1, id);
            if exp_pids.len > 0 { exp_pids.push('\n'); exp_papps.push('\n'); }
            exp_pids.append(id[..]);
            exp_papps.append(ak[..]);
        }
        kboot_orm::sqlite_finalize(st_p);
    }
    pos = 0;
    apos = 0;
    while pos < exp_pids.len {
        let nl = find(exp_pids[pos..], "\n");
        let end = if nl < 0 { exp_pids.len } else { pos + nl };
        let anl = find(exp_papps[apos..], "\n");
        let aend = if anl < 0 { exp_papps.len } else { apos + anl };
        let pid = exp_pids[pos..end];
        let ak = exp_papps[apos..aend];
        if pid.len > 0 && ak.len > 0 && kboot_orm::db_begin(db).is_ok() {
            var committed = false;
            var rec = RedPacketRecord { .. };
            if find_red_packet(db, ak, pid, rec) && rec.status == server_pay::RP_OPEN && now >= rec.expires_time {
                let stu, eu = kboot_orm::db_prepare(db,
                    "UPDATE red_packets SET status=2, remaining_minor=0 WHERE app_key=? AND packet_id=? AND status=0 AND remaining_minor=? AND claimed_count=? RETURNING 1");
                if eu.is_ok() {
                    let _ = kboot_orm::sqlite_bind_text(stu, 1, ak);
                    let _ = kboot_orm::sqlite_bind_text(stu, 2, pid);
                    let _ = kboot_orm::sqlite_bind_int(stu, 3, rec.remaining_minor);
                    let _ = kboot_orm::sqlite_bind_int(stu, 4, rec.claimed_count);
                    let ok = kboot_orm::sqlite_step(stu) == kboot_orm::SQLITE_ROW;
                    kboot_orm::sqlite_finalize(stu);
                    if ok {
                        var ok_ref = true;
                        if rec.remaining_minor > 0 {
                            let sts, es = kboot_orm::db_prepare(db,
                                "UPDATE wallet_accounts SET locked_minor=locked_minor-?, available_minor=available_minor+?, updated_time=? WHERE app_key=? AND user_id=? AND asset=? AND locked_minor>=? RETURNING 1");
                            if es.is_ok() {
                                let _ = kboot_orm::sqlite_bind_int(sts, 1, rec.remaining_minor);
                                let _ = kboot_orm::sqlite_bind_int(sts, 2, rec.remaining_minor);
                                let _ = kboot_orm::sqlite_bind_int(sts, 3, now);
                                let _ = kboot_orm::sqlite_bind_text(sts, 4, ak);
                                let _ = kboot_orm::sqlite_bind_text(sts, 5, rec.sender_id[..]);
                                let _ = kboot_orm::sqlite_bind_int(sts, 6, rec.asset);
                                let _ = kboot_orm::sqlite_bind_int(sts, 7, rec.remaining_minor);
                                ok_ref = kboot_orm::sqlite_step(sts) == kboot_orm::SQLITE_ROW;
                                kboot_orm::sqlite_finalize(sts);
                                if ok_ref {
                                    ok_ref = append_ledger_in_tx(db, ak, rec.sender_id[..], rec.asset, "red_packet_expired_refund", pid, rec.remaining_minor, -rec.remaining_minor, now);
                                }
                            } else {
                                ok_ref = false;
                            }
                        }
                        if ok_ref {
                            committed = kboot_orm::db_commit(db).is_ok();
                            if committed {
                                refunded += 1;
                                var n = ExpiredNotice { channel_type: rec.channel_type, is_packet: true, asset: rec.asset, refund_minor: rec.remaining_minor, .. };
                                set64(n.app_key, ak);
                                set128(n.sender_id, rec.sender_id[..]);
                                set128(n.target_id, rec.target_id[..]);
                                set64(n.ref_id, pid);
                                set128(n.msg_id, rec.msg_id[..]);
                                notices.push(n);
                            }
                        }
                    }
                }
            }
            if !committed { let _ = kboot_orm::db_rollback(db); }
        }
        if nl < 0 { break; }
        pos = end + 1;
        apos = aend + 1;
    }

    return refunded;
}

// Reserved EVM on-chain deposit/withdraw bridge intent persistence.
fn record_settlement_intent(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                            direction: const u8[:], chain_id: i64, asset: i32,
                            amount_minor: i64, address: const u8[:], now: i64, id_out: u8[>..]&) -> bool {
    id_out.clear();
    id_out.append("cs_");
    id_gen::rand_alnum(18, id_out);
    let st, err = kboot_orm::db_prepare(db,
        "INSERT INTO chain_settlements(app_key,settlement_id,user_id,direction,chain_id,asset,amount_minor,address,tx_hash,status,created_time,updated_time) VALUES(?,?,?,?,?,?,?,?,'',0,?,?)");
    if !err.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, id_out[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 4, direction);
    let _ = kboot_orm::sqlite_bind_int(st, 5, chain_id);
    let _ = kboot_orm::sqlite_bind_int(st, 6, asset);
    let _ = kboot_orm::sqlite_bind_int(st, 7, amount_minor);
    let _ = kboot_orm::sqlite_bind_text(st, 8, address);
    let _ = kboot_orm::sqlite_bind_int(st, 9, now);
    let _ = kboot_orm::sqlite_bind_int(st, 10, now);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
    kboot_orm::sqlite_finalize(st);
    return ok;
}
