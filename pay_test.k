// Unit & SQLite ledger tests for KChat Crypto Red Packet & Transfer.
import std;
import os;
import kboot_ddd;
import kboot_orm;
import src.domain.crypto_pay;
import server.domain.crypto_pay;
import server.domain.eth_wallet;
import server.infrastructure.schema;
import server.infrastructure.db_dialect;
import server.infrastructure.pay_repo;

fn open_test_db(path: const u8[:]) -> kboot_orm::Db {
    var db, err = kboot_orm::db_open_sqlite(path);
    assert(err.is_ok());
    db_dialect::apply_session_pragmas(db);
    assert(schema::migrate_all(db).is_ok());
    return db;
}

fn read_bal(db: const kboot_orm::Db&, app_key: const u8[:], uid: const u8[:], asset: i32, avail: i64&, locked: i64&) {
    avail = 0; locked = 0;
    let st, err = kboot_orm::db_prepare(db,
        "SELECT available_minor, locked_minor FROM wallet_accounts WHERE app_key=? AND user_id=? AND asset=? LIMIT 1");
    assert(err.is_ok());
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, uid);
    let _ = kboot_orm::sqlite_bind_int(st, 3, asset);
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        avail = kboot_orm::sqlite_col_int(st, 0);
        locked = kboot_orm::sqlite_col_int(st, 1);
    }
    kboot_orm::sqlite_finalize(st);
}

fn main() {
    // 1. Decimal parsing & formatting (USDT/USDC 6 dec, ETH 9 dec)
    let u1, ok1 = crypto_pay::parse_amount_minor("10.5", crypto_pay::ASSET_USDT);
    assert(ok1 && u1 == 10500000);
    var f1: u8[>..] = [];
    crypto_pay::format_minor(u1, crypto_pay::ASSET_USDT, f1);
    assert(f1[..] == "10.50");

    let e1, ok2 = crypto_pay::parse_amount_minor("0.125", crypto_pay::ASSET_ETH);
    assert(ok2 && e1 == 125000000);
    crypto_pay::format_minor(e1, crypto_pay::ASSET_ETH, f1);
    assert(f1[..] == "0.1250");

    // Reject negative, zero, non-numeric, and excess non-zero precision
    let _, bad1 = crypto_pay::parse_amount_minor("-1.0", crypto_pay::ASSET_USDT);
    let _, bad2 = crypto_pay::parse_amount_minor("0", crypto_pay::ASSET_USDT);
    let _, bad3 = crypto_pay::parse_amount_minor("1.0000001", crypto_pay::ASSET_USDT);
    let _, bad4 = crypto_pay::parse_amount_minor("abc", crypto_pay::ASSET_ETH);
    assert(!bad1 && !bad2 && !bad3 && !bad4);

    // 2. Double-mean lucky split conservation across 1000 runs
    var seed: u64 = 0x9E3779B97F4A7C15;
    for run in 1000 {
        let total: i64 = 5000000 + run * 137;
        let count: i64 = 2 + (run % 9);
        var rem = total;
        var sum: i64 = 0;
        for step in count {
            seed = seed * 6364136223846793005 + 1442695040888963407;
            let share = crypto_pay::lucky_share(rem, count - step, seed);
            assert(share >= 1 && share <= rem - (count - step - 1));
            rem -= share;
            sum += share;
        }
        assert(rem == 0 && sum == total);
    }

    // 3. EIP-191 payment confirmation signing & verification
    var priv: u8[32] = [0; 32];
    priv[31] = 7;
    var addr: u8[>..] = [];
    assert(eth_wallet::address_from_privkey(priv[..], addr));
    var sign_msg: u8[>..] = [];
    crypto_pay::build_pay_sign_message("transfer", crypto_pay::ASSET_USDT, 25000000, "bob", 1, "nc_1", sign_msg);
    assert(crypto_pay::valid_pay_sign_message(sign_msg[..]));
    var sig: u8[>..] = [];
    assert(eth_wallet::sign_personal(priv[..], sign_msg[..], sig));
    assert(server_pay::verify_pay_signature(addr[..], "transfer", server_pay::ASSET_USDT, 25000000, "bob", 1, "nc_1", sig[..]));
    // Tampered amount, target, or nonce must fail
    assert(!server_pay::verify_pay_signature(addr[..], "transfer", server_pay::ASSET_USDT, 26000000, "bob", 1, "nc_1", sig[..]));
    assert(!server_pay::verify_pay_signature(addr[..], "transfer", server_pay::ASSET_USDT, 25000000, "eve", 1, "nc_1", sig[..]));
    assert(!server_pay::verify_pay_signature(addr[..], "transfer", server_pay::ASSET_USDT, 25000000, "bob", 1, "nc_2", sig[..]));

    // 4. Atomic SQLite ledger: transfer lock/accept/decline/idempotency/nonce/expiry + group lucky red packet
    var dir: u8[>..] = [];
    if !env("KCHAT_TEST_DIR", dir) || dir.len == 0 {
        assert(create_temp_dir("kchat-pay-", dir));
    }
    let db_path = str(dir[..], "/kchat_pay_test.db");
    var db = open_test_db(db_path[..]);
    defer { kboot_orm::db_close(db); }

    let app = "kchat";
    let now: i64 = 1700000000000;
    assert(pay_repo::faucet_credit(db, app, "alice", server_pay::ASSET_USDT, 100000000, now));
    var av: i64 = 0; var lk: i64 = 0;
    read_bal(db, app, "alice", server_pay::ASSET_USDT, av, lk);
    assert(av == 100000000 && lk == 0);

    // 4a. Transfer create + idempotency + nonce replay + accept
    var tx1 = pay_repo::TransferRecord { .. };
    assert(pay_repo::create_transfer_atomic(db, app, "alice", "bob", server_pay::ASSET_USDT, 25000000, "coffee", "ctx_1", "n_1", 86400000, now, tx1) == 0);
    read_bal(db, app, "alice", server_pay::ASSET_USDT, av, lk);
    assert(av == 75000000 && lk == 25000000);
    // Idempotent retry with same client_tx_id returns 1 (existing transfer) without double-debit
    var tx1_dup = pay_repo::TransferRecord { .. };
    assert(pay_repo::create_transfer_atomic(db, app, "alice", "bob", server_pay::ASSET_USDT, 25000000, "coffee", "ctx_1", "n_1", 86400000, now, tx1_dup) == 1);
    assert(tx1_dup.transfer_id[..] == tx1.transfer_id[..]);
    read_bal(db, app, "alice", server_pay::ASSET_USDT, av, lk);
    assert(av == 75000000 && lk == 25000000);
    // Different client_tx_id reusing nonce n_1 must fail
    var tx_bad = pay_repo::TransferRecord { .. };
    assert(pay_repo::create_transfer_atomic(db, app, "alice", "bob", server_pay::ASSET_USDT, 1000000, "replay", "ctx_bad", "n_1", 86400000, now, tx_bad) != 0);
    // Non-recipient cannot accept
    var tx_set = pay_repo::TransferRecord { .. };
    assert(pay_repo::settle_transfer_atomic(db, app, tx1.transfer_id[..], "alice", true, now + 1000, tx_set) == 2);
    // Recipient accepts
    assert(pay_repo::settle_transfer_atomic(db, app, tx1.transfer_id[..], "bob", true, now + 1000, tx_set) == 0);
    assert(tx_set.status == server_pay::TX_ACCEPTED);
    read_bal(db, app, "alice", server_pay::ASSET_USDT, av, lk);
    assert(av == 75000000 && lk == 0);
    read_bal(db, app, "bob", server_pay::ASSET_USDT, av, lk);
    assert(av == 25000000 && lk == 0);

    // 4b. Transfer decline refunds sender
    var tx2 = pay_repo::TransferRecord { .. };
    assert(pay_repo::create_transfer_atomic(db, app, "alice", "bob", server_pay::ASSET_USDT, 10000000, "refund me", "ctx_2", "n_2", 86400000, now, tx2) == 0);
    assert(pay_repo::settle_transfer_atomic(db, app, tx2.transfer_id[..], "bob", false, now + 1000, tx_set) == 0);
    assert(tx_set.status == server_pay::TX_DECLINED);
    read_bal(db, app, "alice", server_pay::ASSET_USDT, av, lk);
    assert(av == 75000000 && lk == 0);

    // 4c. Group lucky red packet: 5 claims conserve exact total & mark best luck; 6th & duplicate rejected
    var pkt = pay_repo::RedPacketRecord { .. };
    assert(pay_repo::create_red_packet_atomic(db, app, "alice", "grp_1", 2, server_pay::RP_LUCKY, server_pay::ASSET_USDT, 20000000, 5, "Happy!", "rp_1", "n_3", 86400000, now, pkt) == 0);
    read_bal(db, app, "alice", server_pay::ASSET_USDT, av, lk);
    assert(av == 55000000 && lk == 20000000);
    var claim_sum: i64 = 0;
    let claimers: const u8[:][5] = ["u1", "u2", "u3", "u4", "u5"];
    for i in 5 {
        var got: i64 = 0;
        var cur = pay_repo::RedPacketRecord { .. };
        let rc = pay_repo::claim_red_packet_atomic(db, app, pkt.packet_id[..], claimers[i], (i as u64 + 1) * 99991, now + 500 + i, cur, got);
        assert(rc == 0 && got >= 1);
        claim_sum += got;
    }
    assert(claim_sum == 20000000);
    // Duplicate claim & 6th claim rejected
    var dup_got: i64 = 0;
    var cur2 = pay_repo::RedPacketRecord { .. };
    assert(pay_repo::claim_red_packet_atomic(db, app, pkt.packet_id[..], "u1", 123, now + 600, cur2, dup_got) != 0);
    assert(pay_repo::claim_red_packet_atomic(db, app, pkt.packet_id[..], "u6", 123, now + 600, cur2, dup_got) != 0);
    var claims: pay_repo::ClaimRecord[>..] = [];
    pay_repo::list_packet_claims(db, app, pkt.packet_id[..], claims);
    assert(claims.len == 5);
    var best_cnt: i64 = 0;
    for cl in claims {
        if cl.is_best_luck { best_cnt += 1; }
    }
    assert(best_cnt == 1);
    read_bal(db, app, "alice", server_pay::ASSET_USDT, av, lk);
    assert(av == 55000000 && lk == 0);

    // 4e. TRON (TRX, 6-decimal SUN) + BTC (8-decimal sat) + SOL (9-decimal lamport) registry & atomic ledger check
    assert(crypto_pay::parse_asset("TRX") == crypto_pay::ASSET_TRX && crypto_pay::parse_asset("TRON") == crypto_pay::ASSET_TRX);
    assert(server_pay::parse_asset("TRX") == server_pay::ASSET_TRX && server_pay::parse_asset("tron") == server_pay::ASSET_TRX);
    assert(crypto_pay::parse_asset("BTC") == crypto_pay::ASSET_BTC && crypto_pay::parse_asset("SOL") == crypto_pay::ASSET_SOL);
    let trx_minor, trx_ok = crypto_pay::parse_amount_minor("88.50", crypto_pay::ASSET_TRX);
    assert(trx_ok && trx_minor == 88500000);
    let btc_minor, btc_ok = crypto_pay::parse_amount_minor("0.0025", crypto_pay::ASSET_BTC);
    assert(btc_ok && btc_minor == 250000);
    var fmt_trx: u8[>..] = [];
    crypto_pay::format_minor(trx_minor, crypto_pay::ASSET_TRX, fmt_trx);
    assert(fmt_trx[..] == "88.50");
    var fmt_btc: u8[>..] = [];
    crypto_pay::format_minor(btc_minor, crypto_pay::ASSET_BTC, fmt_btc);
    assert(fmt_btc[..] == "0.0025");
    assert(pay_repo::faucet_credit(db, app, "alice", server_pay::ASSET_TRX, 200000000, now));
    var tx_trx = pay_repo::TransferRecord { .. };
    assert(pay_repo::create_transfer_atomic(db, app, "alice", "bob", server_pay::ASSET_TRX, 88500000, "TRON transfer", "ctx_trx_1", "n_trx_1", 86400000, now, tx_trx) == 0);
    assert(pay_repo::settle_transfer_atomic(db, app, tx_trx.transfer_id[..], "bob", true, now + 500, tx_set) == 0);
    read_bal(db, app, "alice", server_pay::ASSET_TRX, av, lk);
    assert(av == 111500000 && lk == 0);
    read_bal(db, app, "bob", server_pay::ASSET_TRX, av, lk);
    assert(av == 88500000 && lk == 0);

    // 4d. Expiry sweep refunds both overdue transfer and partially claimed red packet
    var tx3 = pay_repo::TransferRecord { .. };
    assert(pay_repo::create_transfer_atomic(db, app, "alice", "bob", server_pay::ASSET_USDT, 5000000, "exp", "ctx_3", "n_4", 1000, now, tx3) == 0);
    var pkt2 = pay_repo::RedPacketRecord { .. };
    assert(pay_repo::create_red_packet_atomic(db, app, "alice", "grp_1", 2, server_pay::RP_EQUAL, server_pay::ASSET_USDT, 10000000, 2, "exp rp", "rp_2", "n_5", 1000, now, pkt2) == 0);
    var got_p2: i64 = 0;
    assert(pay_repo::claim_red_packet_atomic(db, app, pkt2.packet_id[..], "u1", 1, now + 100, cur2, got_p2) == 0 && got_p2 == 5000000);
    var notices: pay_repo::ExpiredNotice[>..] = [];
    let swept = pay_repo::sweep_expired(db, now + 2000, notices);
    assert(swept == 2 && notices.len == 2);
    // Alice started at 55M -> locked 5M (tx3) + 10M (pkt2) -> u1 claimed 5M -> sweep refunds 5M + 5M = 10M -> avail 50M, locked 0
    read_bal(db, app, "alice", server_pay::ASSET_USDT, av, lk);
    assert(av == 50000000 && lk == 0);

    // 4f. Cached USD valuation & formatting (client + server domain + get_wallet_json)
    assert(crypto_pay::usd_cents_for_minor(10500000, crypto_pay::ASSET_USDT, 1000000) == 1050);
    assert(crypto_pay::usd_cents_for_minor(100000000, crypto_pay::ASSET_TRX, 254300) == 2543);
    assert(crypto_pay::usd_cents_for_minor(5000000, crypto_pay::ASSET_BTC, 95000000000) == 475000);
    assert(server_pay::usd_cents_for_minor(1250000000, server_pay::ASSET_ETH, 3000000000) == 375000);
    var usd_s: u8[>..] = [];
    crypto_pay::format_usd_cents(475000, usd_s);
    assert(usd_s[..] == "$4,750.00");
    crypto_pay::format_usd_price(254300, usd_s);
    assert(usd_s[..] == "$0.2543");
    var wjson: u8[>..] = [];
    assert(pay_repo::get_wallet_json(db, app, "alice", wjson));
    assert(find(wjson[..], "\"total_usd_cents\":") >= 0);
    assert(find(wjson[..], "\"usd_price_micro\":") >= 0);
    assert(find(wjson[..], "\"usd_cents\":") >= 0);

    print("pay_test: all crypto pay domain, EIP-191, USD valuation, and atomic SQLite ledger tests passed\n");
}
