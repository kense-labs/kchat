// KChat Server Application Layer: Crypto Red Packet & Transfer Use Cases.
// Enforces EIP-191 wallet confirmation signatures, conversation permissions,
// atomic ledger transitions, and real-time WebSocket message & receipt delivery.

namespace pay_service;

import std;
import os;
import kboot_ddd;
import kboot_orm;
import server.domain.types;
import server.domain.crypto_pay;
import server.domain.json_codec;
import server.infrastructure.chat_repo;
import server.infrastructure.pay_repo;
import server.infrastructure.ws_hub;
import server.application.messaging_service;

struct Reply {
    http_status: i32       = 200,
    code:        i32       = 200,
    msg:         u8[..256] = "",
    data_json:   u8[>..]   = [],
}

fn fail_reply(out: Reply&, status: i32, code: i32, msg: const u8[:]) {
    out.http_status = status;
    out.code = code;
    out.msg.clear();
    let n = if msg.len > 256 { 256 } else { msg.len };
    out.msg.append(msg[..n]);
    out.data_json.clear();
}

fn ok_reply(out: Reply&, json_data: const u8[:]) {
    out.http_status = 200;
    out.code = 200;
    out.msg.clear();
    out.data_json.clear();
    out.data_json.append(json_data);
}

fn faucet_enabled() -> bool {
    var v: u8[>..] = [];
    if env("KCHAT_PAY_FAUCET", v) && (v[..] == "1" || v[..] == "true") { return true; }
    var dev: u8[>..] = [];
    if env("KCHAT_DEV_MODE", dev) && (dev[..] == "1" || dev[..] == "true") { return true; }
    return false;
}

fn format_transfer_json(db: const kboot_orm::Db&, app_key: const u8[:], t: const pay_repo::TransferRecord&, out: u8[>..]&) {
    out.clear();
    var atxt: u8[>..] = [];
    server_pay::format_minor(t.amount_minor, t.asset, atxt);
    var s_nick: u8[>..] = [];
    var s_addr: u8[>..] = [];
    var r_nick: u8[>..] = [];
    var r_addr: u8[>..] = [];
    pay_repo::load_user_nick_and_wallet(db, app_key, t.sender_id[..], s_nick, s_addr);
    pay_repo::load_user_nick_and_wallet(db, app_key, t.recipient_id[..], r_nick, r_addr);

    out.push('{');
    json_codec::jb_str(out, "transfer_id", t.transfer_id[..], false);
    json_codec::jb_str(out, "sender_id", t.sender_id[..], true);
    json_codec::jb_str(out, "sender_name", if s_nick.len > 0 { s_nick[..] } else { t.sender_id[..] }, true);
    json_codec::jb_str(out, "sender_wallet", s_addr[..], true);
    json_codec::jb_str(out, "recipient_id", t.recipient_id[..], true);
    json_codec::jb_str(out, "recipient_name", if r_nick.len > 0 { r_nick[..] } else { t.recipient_id[..] }, true);
    json_codec::jb_str(out, "recipient_wallet", r_addr[..], true);
    json_codec::jb_i64(out, "asset_id", t.asset, true);
    json_codec::jb_str(out, "asset", server_pay::asset_code(t.asset), true);
    json_codec::jb_i64(out, "amount_minor", t.amount_minor, true);
    json_codec::jb_str(out, "amount_text", atxt[..], true);
    json_codec::jb_str(out, "memo", t.memo[..], true);
    json_codec::jb_i64(out, "status", t.status, true);
    json_codec::jb_str(out, "msg_id", t.msg_id[..], true);
    json_codec::jb_i64(out, "created_time", t.created_time, true);
    json_codec::jb_i64(out, "expires_time", t.expires_time, true);
    json_codec::jb_i64(out, "settled_time", t.settled_time, true);
    out.push('}');
}

fn format_packet_json(db: const kboot_orm::Db&, app_key: const u8[:], viewer_id: const u8[:],
                      p: const pay_repo::RedPacketRecord&, out: u8[>..]&) {
    out.clear();
    var ttxt: u8[>..] = [];
    var rtxt: u8[>..] = [];
    server_pay::format_minor(p.total_minor, p.asset, ttxt);
    server_pay::format_minor(p.remaining_minor, p.asset, rtxt);
    var s_rec = types::UserRecord { .. };
    let _ = chat_repo::find_user(db, app_key, p.sender_id[..], s_rec);

    var claims: pay_repo::ClaimRecord[>..] = [];
    pay_repo::list_packet_claims(db, app_key, p.packet_id[..], claims);
    var my_claimed: i64 = 0;
    for c in claims {
        if c.claimer_id[..] == viewer_id { my_claimed = c.amount_minor; break; }
    }
    var mtxt: u8[>..] = [];
    if my_claimed > 0 { server_pay::format_minor(my_claimed, p.asset, mtxt); }

    out.push('{');
    json_codec::jb_str(out, "packet_id", p.packet_id[..], false);
    json_codec::jb_str(out, "sender_id", p.sender_id[..], true);
    json_codec::jb_str(out, "sender_name", if s_rec.nickname.len > 0 { s_rec.nickname[..] } else { p.sender_id[..] }, true);
    json_codec::jb_str(out, "target_id", p.target_id[..], true);
    json_codec::jb_i64(out, "channel_type", p.channel_type, true);
    json_codec::jb_i64(out, "kind", p.kind, true);
    json_codec::jb_i64(out, "asset_id", p.asset, true);
    json_codec::jb_str(out, "asset", server_pay::asset_code(p.asset), true);
    json_codec::jb_i64(out, "total_minor", p.total_minor, true);
    json_codec::jb_str(out, "total_text", ttxt[..], true);
    json_codec::jb_i64(out, "remaining_minor", p.remaining_minor, true);
    json_codec::jb_str(out, "remaining_text", rtxt[..], true);
    json_codec::jb_i64(out, "total_count", p.total_count, true);
    json_codec::jb_i64(out, "claimed_count", p.claimed_count, true);
    json_codec::jb_str(out, "greeting", p.greeting[..], true);
    json_codec::jb_i64(out, "status", p.status, true);
    json_codec::jb_str(out, "msg_id", p.msg_id[..], true);
    json_codec::jb_i64(out, "my_claimed_minor", my_claimed, true);
    json_codec::jb_str(out, "my_claimed_text", mtxt[..], true);
    json_codec::jb_i64(out, "created_time", p.created_time, true);
    json_codec::jb_i64(out, "expires_time", p.expires_time, true);
    out.append(",\"claims\":[");
    for i in claims.len {
        if i > 0 { out.push(','); }
        let c = claims[i];
        var ctxt: u8[>..] = [];
        server_pay::format_minor(c.amount_minor, p.asset, ctxt);
        out.push('{');
        json_codec::jb_str(out, "claimer_id", c.claimer_id[..], false);
        json_codec::jb_str(out, "claimer_name", if c.claimer_name.len > 0 { c.claimer_name[..] } else { c.claimer_id[..] }, true);
        json_codec::jb_i64(out, "amount_minor", c.amount_minor, true);
        json_codec::jb_str(out, "amount_text", ctxt[..], true);
        json_codec::jb_bool(out, "is_best_luck", c.is_best_luck, true);
        json_codec::jb_i64(out, "claimed_time", c.claimed_time, true);
        out.push('}');
    }
    out.append("]}");
}

fn push_sys_notice(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:],
                   sender_id: const u8[:], target_id: const u8[:], channel_type: i32,
                   text: const u8[:]) {
    var payload: u8[>..] = [];
    payload.push('{');
    json_codec::jb_str(payload, "content", text, false);
    payload.push('}');
    var recips: u8[>..] = [];
    var sres = types::SentMsgResult { .. };
    if chat_repo::send_message(db, app_key, sender_id, target_id, channel_type, "kchat:sys",
                               payload[..], 0, "", "", "", recips, sres, false) && sres.ok {
        let _ = messaging_service::deliver_push(hub, db, app_key, sres.msg_id[..], recips[..]);
    }
}

fn get_wallet_etag(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                   now: i64, etag_out: u8[>..]&, out: Reply&) {
    var data: u8[>..] = [];
    if pay_repo::wallet_cache_get(db, app_key, user_id, now, data, etag_out) {
        ok_reply(out, data[..]);
        return;
    }
    if !pay_repo::get_wallet_json(db, app_key, user_id, data) {
        fail_reply(out, 500, 18000, "wallet unavailable");
        return;
    }
    pay_repo::wallet_cache_put(db, app_key, user_id, now, data[..], etag_out);
    ok_reply(out, data[..]);
}

fn get_wallet(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: Reply&) {
    var etag: u8[>..] = [];
    get_wallet_etag(db, app_key, user_id, kboot_ddd::now_ms(), etag, out);
}

fn faucet(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
          asset: i32, amount_minor: i64, now: i64, out: Reply&) {
    if !faucet_enabled() {
        fail_reply(out, 403, 18003, "faucet disabled");
        return;
    }
    if !server_pay::valid_transfer(asset, amount_minor) {
        fail_reply(out, 400, 10007, "invalid asset or amount");
        return;
    }
    if !pay_repo::faucet_credit(db, app_key, user_id, asset, amount_minor, now) {
        fail_reply(out, 500, 18000, "faucet credit failed");
        return;
    }
    pay_repo::wallet_cache_invalidate(app_key, user_id);
    get_wallet(db, app_key, user_id, out);
}

fn create_transfer(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:],
                   sender_id: const u8[:], recipient_id: const u8[:], asset: i32,
                   amount_minor: i64, memo: const u8[:], client_tx_id: const u8[:],
                   nonce: const u8[:], sig_hex: const u8[:], ttl_ms: i64,
                   now: i64, out: Reply&) {
    if recipient_id.len == 0 || recipient_id == sender_id {
        fail_reply(out, 400, 10007, "invalid recipient");
        return;
    }
    if !server_pay::valid_transfer(asset, amount_minor) {
        fail_reply(out, 400, 10007, "invalid asset or amount");
        return;
    }
    var r_chk = types::UserRecord { .. };
    if !chat_repo::find_user(db, app_key, recipient_id, r_chk) {
        fail_reply(out, 404, 18024, "recipient not found");
        return;
    }
    if chat_repo::is_user_blocked(db, app_key, recipient_id, sender_id) ||
       chat_repo::is_user_blocked(db, app_key, sender_id, recipient_id) {
        fail_reply(out, 403, 11011, "recipient blocked");
        return;
    }
    // Verify EIP-191 signature against sender's bound EVM wallet address
    var wallet_addr: u8[>..] = [];
    if pay_repo::find_user_wallet_address(db, app_key, sender_id, wallet_addr) {
        if !server_pay::verify_pay_signature(wallet_addr[..], "transfer", asset, amount_minor, recipient_id, 1, nonce, sig_hex) {
            fail_reply(out, 401, 18011, "invalid wallet payment signature");
            return;
        }
    } else if sig_hex.len > 0 {
        fail_reply(out, 401, 18011, "wallet address not bound");
        return;
    }

    var rec = pay_repo::TransferRecord { .. };
    let rc = pay_repo::create_transfer_atomic(db, app_key, sender_id, recipient_id, asset, amount_minor,
                                              memo, client_tx_id, nonce, ttl_ms, now, rec);
    if rc == 2 { fail_reply(out, 400, 18020, "insufficient balance"); return; }
    if rc == 3 { fail_reply(out, 409, 18021, "nonce already used"); return; }
    if rc < 0 { fail_reply(out, 500, 18000, "transfer failed"); return; }

    if rc == 0 {
        pay_repo::wallet_cache_invalidate(app_key, sender_id);
        // Post kchat:transfer chat message and push via WS
        var atxt: u8[>..] = [];
        server_pay::format_minor(amount_minor, asset, atxt);
        var mbody: u8[>..] = [];
        mbody.push('{');
        json_codec::jb_str(mbody, "transfer_id", rec.transfer_id[..], false);
        json_codec::jb_i64(mbody, "asset_id", asset, true);
        json_codec::jb_str(mbody, "asset", server_pay::asset_code(asset), true);
        json_codec::jb_i64(mbody, "amount_minor", amount_minor, true);
        json_codec::jb_str(mbody, "amount_text", atxt[..], true);
        json_codec::jb_str(mbody, "memo", memo, true);
        json_codec::jb_i64(mbody, "status", server_pay::TX_PENDING, true);
        mbody.push('}');
        var recips: u8[>..] = [];
        var sres = types::SentMsgResult { .. };
        if chat_repo::send_message(db, app_key, sender_id, recipient_id, 1, "kchat:transfer",
                                   mbody[..], 0, client_tx_id, "", "", recips, sres, true) && sres.ok {
            pay_repo::attach_transfer_msg_id(db, app_key, rec.transfer_id[..], sres.msg_id[..]);
            pay_repo::set128(rec.msg_id, sres.msg_id[..]);
            let _ = messaging_service::deliver_push(hub, db, app_key, sres.msg_id[..], recips[..]);
        }
    }
    var data: u8[>..] = [];
    format_transfer_json(db, app_key, rec, data);
    ok_reply(out, data[..]);
}

fn get_transfer(db: const kboot_orm::Db&, app_key: const u8[:], viewer_id: const u8[:],
                transfer_id: const u8[:], out: Reply&) {
    var rec = pay_repo::TransferRecord { .. };
    if !pay_repo::find_transfer(db, app_key, transfer_id, rec) {
        fail_reply(out, 404, 18022, "transfer not found");
        return;
    }
    if rec.sender_id[..] != viewer_id && rec.recipient_id[..] != viewer_id {
        fail_reply(out, 403, 18003, "forbidden");
        return;
    }
    var data: u8[>..] = [];
    format_transfer_json(db, app_key, rec, data);
    ok_reply(out, data[..]);
}

fn settle_transfer(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:],
                   transfer_id: const u8[:], actor_id: const u8[:], accept: bool,
                   now: i64, out: Reply&) {
    var rec = pay_repo::TransferRecord { .. };
    let rc = pay_repo::settle_transfer_atomic(db, app_key, transfer_id, actor_id, accept, now, rec);
    if rc == 1 { fail_reply(out, 404, 18022, "transfer not found"); return; }
    if rc == 2 { fail_reply(out, 403, 18003, "only recipient can settle transfer"); return; }
    if rc == 3 { fail_reply(out, 409, 18023, "transfer already settled"); return; }
    if rc == 4 { fail_reply(out, 410, 18024, "transfer expired"); return; }
    if rc < 0 { fail_reply(out, 500, 18000, "transfer settlement failed"); return; }
    pay_repo::wallet_cache_invalidate(app_key, rec.sender_id[..]);
    pay_repo::wallet_cache_invalidate(app_key, rec.recipient_id[..]);

    var atxt: u8[>..] = [];
    server_pay::format_minor(rec.amount_minor, rec.asset, atxt);
    var au = types::UserRecord { .. };
    let _ = chat_repo::find_user(db, app_key, actor_id, au);
    let aname = if au.nickname.len > 0 { au.nickname[..] } else { actor_id };
    let notice = if accept {
        str(aname, " 已收款 ", atxt[..], " ", server_pay::asset_code(rec.asset))
    } else {
        str(aname, " 已退回转账 ", atxt[..], " ", server_pay::asset_code(rec.asset))
    };
    push_sys_notice(hub, db, app_key, actor_id, rec.sender_id[..], 1, notice[..]);

    var data: u8[>..] = [];
    format_transfer_json(db, app_key, rec, data);
    ok_reply(out, data[..]);
}

fn create_red_packet(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:],
                     sender_id: const u8[:], target_id: const u8[:], channel_type: i32,
                     kind: i32, asset: i32, total_minor: i64, total_count: i64,
                     greeting: const u8[:], client_tx_id: const u8[:], nonce: const u8[:],
                     sig_hex: const u8[:], ttl_ms: i64, now: i64, out: Reply&) {
    let is_group = channel_type == 2;
    if target_id.len == 0 || (!is_group && target_id == sender_id) {
        fail_reply(out, 400, 10007, "invalid target");
        return;
    }
    if !server_pay::valid_red_packet(asset, kind, total_minor, total_count, is_group) {
        fail_reply(out, 400, 10007, "invalid red packet parameters");
        return;
    }
    if is_group {
        if !chat_repo::is_member(db, app_key, target_id, sender_id) {
            fail_reply(out, 403, 18003, "not a group member");
            return;
        }
    } else {
        var r_chk = types::UserRecord { .. };
        if !chat_repo::find_user(db, app_key, target_id, r_chk) {
            fail_reply(out, 404, 18024, "recipient not found");
            return;
        }
        if chat_repo::is_user_blocked(db, app_key, target_id, sender_id) ||
           chat_repo::is_user_blocked(db, app_key, sender_id, target_id) {
            fail_reply(out, 403, 11011, "recipient blocked");
            return;
        }
    }

    var wallet_addr: u8[>..] = [];
    if pay_repo::find_user_wallet_address(db, app_key, sender_id, wallet_addr) {
        if !server_pay::verify_pay_signature(wallet_addr[..], "red_packet", asset, total_minor, target_id, total_count, nonce, sig_hex) {
            fail_reply(out, 401, 18011, "invalid wallet payment signature");
            return;
        }
    } else if sig_hex.len > 0 {
        fail_reply(out, 401, 18011, "wallet address not bound");
        return;
    }

    let eff_greet = if greeting.len > 0 { greeting } else { "恭喜发财，大吉大利" };
    var rec = pay_repo::RedPacketRecord { .. };
    let rc = pay_repo::create_red_packet_atomic(db, app_key, sender_id, target_id, channel_type, kind, asset,
                                                total_minor, total_count, eff_greet, client_tx_id, nonce,
                                                ttl_ms, now, rec);
    if rc == 2 { fail_reply(out, 400, 18020, "insufficient balance"); return; }
    if rc == 3 { fail_reply(out, 409, 18021, "nonce already used"); return; }
    if rc < 0 { fail_reply(out, 500, 18000, "red packet failed"); return; }

    if rc == 0 {
        pay_repo::wallet_cache_invalidate(app_key, sender_id);
        var ttxt: u8[>..] = [];
        server_pay::format_minor(total_minor, asset, ttxt);
        var mbody: u8[>..] = [];
        mbody.push('{');
        json_codec::jb_str(mbody, "packet_id", rec.packet_id[..], false);
        json_codec::jb_i64(mbody, "kind", kind, true);
        json_codec::jb_i64(mbody, "asset_id", asset, true);
        json_codec::jb_str(mbody, "asset", server_pay::asset_code(asset), true);
        json_codec::jb_i64(mbody, "total_minor", total_minor, true);
        json_codec::jb_str(mbody, "total_text", ttxt[..], true);
        json_codec::jb_i64(mbody, "total_count", total_count, true);
        json_codec::jb_str(mbody, "greeting", eff_greet, true);
        json_codec::jb_i64(mbody, "status", server_pay::RP_OPEN, true);
        mbody.push('}');
        var recips: u8[>..] = [];
        var sres = types::SentMsgResult { .. };
        if chat_repo::send_message(db, app_key, sender_id, target_id, channel_type, "kchat:red_packet",
                                   mbody[..], 0, client_tx_id, "", "", recips, sres, true) && sres.ok {
            pay_repo::attach_packet_msg_id(db, app_key, rec.packet_id[..], sres.msg_id[..]);
            pay_repo::set128(rec.msg_id, sres.msg_id[..]);
            let _ = messaging_service::deliver_push(hub, db, app_key, sres.msg_id[..], recips[..]);
        }
    }
    var data: u8[>..] = [];
    format_packet_json(db, app_key, sender_id, rec, data);
    ok_reply(out, data[..]);
}

fn get_red_packet(db: const kboot_orm::Db&, app_key: const u8[:], viewer_id: const u8[:],
                  packet_id: const u8[:], out: Reply&) {
    var rec = pay_repo::RedPacketRecord { .. };
    if !pay_repo::find_red_packet(db, app_key, packet_id, rec) {
        fail_reply(out, 404, 18025, "red packet not found");
        return;
    }
    if rec.channel_type == 2 {
        if !chat_repo::is_member(db, app_key, rec.target_id[..], viewer_id) {
            fail_reply(out, 403, 18003, "forbidden");
            return;
        }
    } else if rec.sender_id[..] != viewer_id && rec.target_id[..] != viewer_id {
        fail_reply(out, 403, 18003, "forbidden");
        return;
    }
    var data: u8[>..] = [];
    format_packet_json(db, app_key, viewer_id, rec, data);
    ok_reply(out, data[..]);
}

fn claim_red_packet(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:],
                    packet_id: const u8[:], claimer_id: const u8[:], now: i64, out: Reply&) {
    var pre = pay_repo::RedPacketRecord { .. };
    if !pay_repo::find_red_packet(db, app_key, packet_id, pre) {
        fail_reply(out, 404, 18025, "red packet not found");
        return;
    }
    if pre.channel_type == 2 {
        if !chat_repo::is_member(db, app_key, pre.target_id[..], claimer_id) {
            fail_reply(out, 403, 18003, "not a group member");
            return;
        }
    } else {
        if pre.target_id[..] != claimer_id {
            fail_reply(out, 403, 18003, "only recipient can claim direct red packet");
            return;
        }
    }

    var rec = pay_repo::RedPacketRecord { .. };
    var claimed_minor: i64 = 0;
    var rc: i32 = 5;
    for attempt in 5 {
        var rnd: u8[8] = [0; 8];
        let _ = random_bytes(rnd[..]);
        var entropy: u64 = 0;
        for i in 8 { entropy = (entropy << 8) | rnd[i]; }
        rc = pay_repo::claim_red_packet_atomic(db, app_key, packet_id, claimer_id, entropy, now, rec, claimed_minor);
        if rc != 5 { break; }
    }
    if rc == 1 { fail_reply(out, 404, 18025, "red packet not found"); return; }
    if rc == 2 { fail_reply(out, 409, 18026, "already claimed"); return; }
    if rc == 3 || rc == 5 { fail_reply(out, 410, 18027, "red packet claimed out"); return; }
    if rc == 4 { fail_reply(out, 410, 18028, "red packet expired"); return; }
    if rc < 0 { fail_reply(out, 500, 18000, "claim failed"); return; }
    pay_repo::wallet_cache_invalidate(app_key, claimer_id);
    pay_repo::wallet_cache_invalidate(app_key, rec.sender_id[..]);

    var cu = types::UserRecord { .. };
    let _ = chat_repo::find_user(db, app_key, claimer_id, cu);
    let cname = if cu.nickname.len > 0 { cu.nickname[..] } else { claimer_id };
    let notice = if rec.status == server_pay::RP_CLAIMED_OUT && rec.total_count > 1 {
        str(cname, " 领取了红包（已全部领完）")
    } else {
        str(cname, " 领取了红包")
    };
    let dest = if rec.channel_type == 2 { rec.target_id[..] } else { rec.sender_id[..] };
    push_sys_notice(hub, db, app_key, claimer_id, dest, rec.channel_type, notice[..]);

    var data: u8[>..] = [];
    format_packet_json(db, app_key, claimer_id, rec, data);
    ok_reply(out, data[..]);
}

fn sweep_expired_for_app(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&, app_key: const u8[:], now: i64) -> i64 {
    var notices: pay_repo::ExpiredNotice[>..] = [];
    let cnt = pay_repo::sweep_expired(db, now, notices, app_key);
    for n in notices {
        pay_repo::wallet_cache_invalidate(n.app_key[..], n.sender_id[..]);
        var rtxt: u8[>..] = [];
        server_pay::format_minor(n.refund_minor, n.asset, rtxt);
        let msg = if n.is_packet {
            str("红包已过期，剩余 ", rtxt[..], " ", server_pay::asset_code(n.asset), " 已原路退回")
        } else {
            str("转账已过期，", rtxt[..], " ", server_pay::asset_code(n.asset), " 已原路退回")
        };
        push_sys_notice(hub, db, n.app_key[..], n.sender_id[..], n.target_id[..], n.channel_type, msg[..]);
    }
    return cnt;
}

fn sweep_expired(hub: ws_hub::KChatWsHub&, db: const kboot_orm::Db&, now: i64) -> i64 {
    return sweep_expired_for_app(hub, db, "", now);
}

// Reserved EVM on-chain deposit/withdrawal bridge endpoints
fn create_deposit_intent(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                         chain_id: i64, asset: i32, amount_minor: i64, now: i64, out: Reply&) {
    if !server_pay::valid_transfer(asset, amount_minor) {
        fail_reply(out, 400, 10007, "invalid asset or amount");
        return;
    }
    var addr: u8[>..] = [];
    let _ = pay_repo::find_user_wallet_address(db, app_key, user_id, addr);
    var sid: u8[>..] = [];
    if !pay_repo::record_settlement_intent(db, app_key, user_id, "deposit", chain_id, asset, amount_minor, addr[..], now, sid) {
        fail_reply(out, 500, 18000, "deposit intent failed");
        return;
    }
    var data: u8[>..] = [];
    data.push('{');
    json_codec::jb_str(data, "settlement_id", sid[..], false);
    json_codec::jb_str(data, "direction", "deposit", true);
    json_codec::jb_str(data, "status", "awaiting_chain_rpc", true);
    json_codec::jb_str(data, "deposit_address", addr[..], true);
    data.push('}');
    ok_reply(out, data[..]);
}

fn create_withdrawal(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                     chain_id: i64, asset: i32, amount_minor: i64, to_address: const u8[:],
                     now: i64, out: Reply&) {
    if !server_pay::valid_transfer(asset, amount_minor) || to_address.len != 42 || !starts_with(to_address, "0x") {
        fail_reply(out, 400, 10007, "invalid withdrawal parameters");
        return;
    }
    var sid: u8[>..] = [];
    if !pay_repo::record_settlement_intent(db, app_key, user_id, "withdraw", chain_id, asset, amount_minor, to_address, now, sid) {
        fail_reply(out, 500, 18000, "withdrawal request failed");
        return;
    }
    var data: u8[>..] = [];
    data.push('{');
    json_codec::jb_str(data, "settlement_id", sid[..], false);
    json_codec::jb_str(data, "direction", "withdraw", true);
    json_codec::jb_str(data, "status", "queued_for_chain_rpc", true);
    json_codec::jb_str(data, "to_address", to_address, true);
    data.push('}');
    ok_reply(out, data[..]);
}
