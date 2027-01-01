// KChat Client Application Layer: Crypto Red Packet & Transfer Controller.
// Supports both live server settlement (with local EIP-191 device wallet confirmation)
// and deterministic offline demo simulation.

namespace pay_controller;

import std;
import json;
import src.domain.crypto_pay;
import src.domain.json_codec;
import src.domain.message;
import src.infrastructure.api_client;
import src.infrastructure.device_vault;
import src.infrastructure.preferences;
import src.infrastructure.ws_client;
import src.application.chat_state;

fn tr(zh: bool, en: const u8[:], cn: const u8[:]) -> const u8[:] {
    return if zh { cn } else { en };
}

fn parse_wallet_body(st: chat_state::KChatState&, body: const u8[:]) -> bool {
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, err = json::parse(body, nodes, dec);
    if err.len > 0 || !root { return false; }
    let data = json::member(root, "data");
    if !data { return false; }
    let bals = json::member(data, "balances");
    var computed_total: i64 = 0;
    if bals {
        json::each(bals) { b =>
            let aid = json_codec::j_i64(b, "asset_id", -1);
            if aid >= 0 && aid < crypto_pay::ASSET_COUNT {
                st.pay_avail[aid] = json_codec::j_i64(b, "available_minor", 0);
                st.pay_locked[aid] = json_codec::j_i64(b, "locked_minor", 0);
                let pm = json_codec::j_i64(b, "usd_price_micro", -1);
                if pm >= 0 { st.pay_usd_price_micro[aid] = pm; }
                let uc = json_codec::j_i64(b, "usd_cents", -1);
                if uc >= 0 {
                    st.pay_usd_cents[aid] = uc;
                } else {
                    let av = if st.pay_avail[aid] > 0 { st.pay_avail[aid] } else { 0 };
                    st.pay_usd_cents[aid] = crypto_pay::usd_cents_for_minor(av, aid as! i32, st.pay_usd_price_micro[aid]);
                }
                let lk = if st.pay_locked[aid] > 0 { st.pay_locked[aid] } else { 0 };
                computed_total += st.pay_usd_cents[aid] + crypto_pay::usd_cents_for_minor(lk, aid as! i32, st.pay_usd_price_micro[aid]);
            }
        };
    }
    let tot_usd = json_codec::j_i64(data, "total_usd_cents", -1);
    st.pay_total_usd_cents = if tot_usd >= 0 { tot_usd } else { computed_total };
    let led = json::member(data, "ledger");
    if led {
        st.pay_ledger.clear();
        json::each(led) { row =>
            var item = chat_state::PayLedgerItem { .. };
            var s: u8[>..] = [];
            json_codec::j_str_def(row, "entry_id", "", s); chat_state::set64(item.entry_id, s[..]);
            item.asset = json_codec::j_i64(row, "asset_id", 0) as! i32;
            json_codec::j_str_def(row, "kind", "", s); chat_state::set64(item.kind, s[..]);
            json_codec::j_str_def(row, "ref_id", "", s); chat_state::set64(item.ref_id, s[..]);
            item.delta_minor = json_codec::j_i64(row, "delta_available", 0);
            item.balance_after = json_codec::j_i64(row, "balance_after", 0);
            item.created_time = json_codec::j_i64(row, "created_time", 0);
            st.pay_ledger.push(item);
        };
    }
    return true;
}

fn parse_transfer_body(body: const u8[:], out: chat_state::PayTransferDetail&) -> bool {
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, err = json::parse(body, nodes, dec);
    if err.len > 0 || !root { return false; }
    let data = json::member(root, "data");
    if !data { return false; }
    out = chat_state::PayTransferDetail { .. };
    var s: u8[>..] = [];
    json_codec::j_str_def(data, "transfer_id", "", s); chat_state::set64(out.transfer_id, s[..]);
    json_codec::j_str_def(data, "sender_id", "", s); chat_state::set128(out.sender_id, s[..]);
    json_codec::j_str_def(data, "sender_name", "", s); chat_state::set128(out.sender_name, s[..]);
    json_codec::j_str_def(data, "sender_wallet", "", s); chat_state::set64(out.sender_wallet, s[..]);
    json_codec::j_str_def(data, "recipient_id", "", s); chat_state::set128(out.recipient_id, s[..]);
    json_codec::j_str_def(data, "recipient_name", "", s); chat_state::set128(out.recipient_name, s[..]);
    json_codec::j_str_def(data, "recipient_wallet", "", s); chat_state::set64(out.recipient_wallet, s[..]);
    out.asset = json_codec::j_i64(data, "asset_id", 0) as! i32;
    out.amount_minor = json_codec::j_i64(data, "amount_minor", 0);
    json_codec::j_str_def(data, "memo", "", s); chat_state::set256(out.memo, s[..]);
    out.status = json_codec::j_i64(data, "status", 0) as! i32;
    out.created_time = json_codec::j_i64(data, "created_time", 0);
    out.settled_time = json_codec::j_i64(data, "settled_time", 0);
    return out.transfer_id.len > 0;
}

fn parse_packet_body(body: const u8[:], out: chat_state::PayPacketDetail&, claims_out: chat_state::PayClaimItem[>..]&) -> bool {
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, err = json::parse(body, nodes, dec);
    if err.len > 0 || !root { return false; }
    let data = json::member(root, "data");
    if !data { return false; }
    out = chat_state::PayPacketDetail { .. };
    claims_out.clear();
    var s: u8[>..] = [];
    json_codec::j_str_def(data, "packet_id", "", s); chat_state::set64(out.packet_id, s[..]);
    json_codec::j_str_def(data, "sender_id", "", s); chat_state::set128(out.sender_id, s[..]);
    json_codec::j_str_def(data, "sender_name", "", s); chat_state::set128(out.sender_name, s[..]);
    json_codec::j_str_def(data, "target_id", "", s); chat_state::set128(out.target_id, s[..]);
    out.channel_type = json_codec::j_i64(data, "channel_type", 1) as! i32;
    out.kind = json_codec::j_i64(data, "kind", 0) as! i32;
    out.asset = json_codec::j_i64(data, "asset_id", 0) as! i32;
    out.total_minor = json_codec::j_i64(data, "total_minor", 0);
    out.remaining_minor = json_codec::j_i64(data, "remaining_minor", 0);
    out.total_count = json_codec::j_i64(data, "total_count", 1);
    out.claimed_count = json_codec::j_i64(data, "claimed_count", 0);
    json_codec::j_str_def(data, "greeting", "", s); chat_state::set256(out.greeting, s[..]);
    out.status = json_codec::j_i64(data, "status", 0) as! i32;
    out.my_claimed_minor = json_codec::j_i64(data, "my_claimed_minor", 0);
    out.created_time = json_codec::j_i64(data, "created_time", 0);
    let cl = json::member(data, "claims");
    if cl {
        json::each(cl) { c =>
            var item = chat_state::PayClaimItem { .. };
            var cs: u8[>..] = [];
            chat_state::set64(item.packet_id, out.packet_id[..]);
            json_codec::j_str_def(c, "claimer_id", "", cs); chat_state::set128(item.claimer_id, cs[..]);
            json_codec::j_str_def(c, "claimer_name", "", cs); chat_state::set128(item.claimer_name, cs[..]);
            item.amount_minor = json_codec::j_i64(c, "amount_minor", 0);
            item.is_best_luck = json_codec::j_bool(c, "is_best_luck", false);
            item.claimed_time = json_codec::j_i64(c, "claimed_time", 0);
            claims_out.push(item);
        };
    }
    return out.packet_id.len > 0;
}

fn refresh_wallet(st: chat_state::KChatState&) -> bool {
    if st.demo { return true; }
    if !st.session.active { return false; }
    let c = chat_state::make_api(st);
    var body: u8[>..] = [];
    var err: u8[>..] = [];
    if !api_client::pay_wallet_raw(c, body, err) { return false; }
    return parse_wallet_body(st, body[..]);
}

fn request_wallet_refresh(st: chat_state::KChatState&, force: bool) {
    let now = ws_client::mono_ms();
    if st.demo {
        if force {
            st.pay_wallet_spinning = true;
            st.pay_wallet_spin_until_ms = now + 480;
        }
        return;
    }
    if !st.session.active { return; }
    if force && (st.pay_wallet_dirty || st.pay_wallet_loading) { return; }
    if force || st.pay_wallet_fetched_ms == 0 || (now - st.pay_wallet_fetched_ms) >= 15000 {
        st.pay_wallet_dirty = true;
        st.pay_wallet_loading = true;
        if force || st.pay_wallet_fetched_ms == 0 {
            st.pay_wallet_spinning = true;
        }
        if force { st.pay_wallet_spin_until_ms = now + 480; }
    }
}

fn open_send_transfer(st: chat_state::KChatState&) {
    st.pay_amount_in.clear();
    st.pay_memo_in.clear();
    st.pay_pass_in.clear();
    st.pay_err.clear();
    st.modal = chat_state::MODAL_SEND_TRANSFER;
    request_wallet_refresh(st, false);
}

fn open_send_red_packet(st: chat_state::KChatState&) {
    st.pay_amount_in.clear();
    st.pay_count_in.clear();
    st.pay_count_in.append(if st.active_ch_type == 2 { "3" } else { "1" });
    st.pay_kind = if st.active_ch_type == 2 { crypto_pay::RP_LUCKY } else { crypto_pay::RP_DIRECT };
    st.pay_memo_in.clear();
    st.pay_pass_in.clear();
    st.pay_err.clear();
    st.modal = chat_state::MODAL_SEND_RED_PACKET;
    request_wallet_refresh(st, false);
}

fn open_wallet_summary(st: chat_state::KChatState&) {
    st.pay_return_modal = st.modal;
    st.modal = chat_state::MODAL_WALLET_SUMMARY;
    request_wallet_refresh(st, true);
}

fn update_pay_message_status(st: chat_state::KChatState&, ref_id: const u8[:], is_packet: bool, next_status: i32) {
    let key = if is_packet { "packet_id" } else { "transfer_id" };
    let target_type = if is_packet { message::MSG_RED_PACKET } else { message::MSG_TRANSFER };
    for i in st.messages.len {
        if st.messages[i].msg_type[..] != target_type { continue; }
        var rid: u8[>..] = [];
        if !json_codec::body_str(st.messages[i].raw_content[..], key, rid) || rid[..] != ref_id { continue; }
        // Rebuild raw_content with updated status
        var raw: u8[>..] = [];
        var sym: u8[>..] = [];
        var txt: u8[>..] = [];
        let aid = json_codec::body_i64(st.messages[i].raw_content[..], "asset_id", 0);
        let _ = json_codec::body_str(st.messages[i].raw_content[..], "asset", sym);
        raw.push('{');
        json_codec::jb_str(raw, key, ref_id, false);
        json_codec::jb_i64(raw, "asset_id", aid, true);
        json_codec::jb_str(raw, "asset", sym[..], true);
        if is_packet {
            let kind = json_codec::body_i64(st.messages[i].raw_content[..], "kind", 0);
            let tot = json_codec::body_i64(st.messages[i].raw_content[..], "total_minor", 0);
            let cnt = json_codec::body_i64(st.messages[i].raw_content[..], "total_count", 1);
            let _ = json_codec::body_str(st.messages[i].raw_content[..], "total_text", txt);
            var gr: u8[>..] = [];
            let _ = json_codec::body_str(st.messages[i].raw_content[..], "greeting", gr);
            json_codec::jb_i64(raw, "kind", kind, true);
            json_codec::jb_i64(raw, "total_minor", tot, true);
            json_codec::jb_str(raw, "total_text", txt[..], true);
            json_codec::jb_i64(raw, "total_count", cnt, true);
            json_codec::jb_str(raw, "greeting", gr[..], true);
        } else {
            let amt = json_codec::body_i64(st.messages[i].raw_content[..], "amount_minor", 0);
            let _ = json_codec::body_str(st.messages[i].raw_content[..], "amount_text", txt);
            var mo: u8[>..] = [];
            let _ = json_codec::body_str(st.messages[i].raw_content[..], "memo", mo);
            json_codec::jb_i64(raw, "amount_minor", amt, true);
            json_codec::jb_str(raw, "amount_text", txt[..], true);
            json_codec::jb_str(raw, "memo", mo[..], true);
        }
        json_codec::jb_i64(raw, "status", next_status, true);
        raw.push('}');
        chat_state::set4096(st.messages[i].raw_content, raw[..]);
    }
}

fn push_demo_ledger(st: chat_state::KChatState&, asset: i32, kind: const u8[:], ref_id: const u8[:], delta: i64) {
    var item = chat_state::PayLedgerItem { asset: asset, delta_minor: delta, balance_after: st.pay_avail[asset], created_time: ws_client::now_ms(), .. };
    chat_state::set64(item.entry_id, str("demo_", st.client_seq));
    chat_state::set64(item.kind, kind);
    chat_state::set64(item.ref_id, ref_id);
    // Prepend newest
    var next: chat_state::PayLedgerItem[>..] = [];
    next.push(item);
    for e in st.pay_ledger { if next.len < 40 { next.push(e); } }
    st.pay_ledger.clear();
    st.pay_ledger.append(next[..]);
}

fn append_local_pay_msg(st: chat_state::KChatState&, msg_type: const u8[:], raw_json: const u8[:]) {
    st.client_seq += 1;
    var m = chat_state::ChatMessage {
        channel_type: st.active_ch_type,
        msg_time: ws_client::now_ms(),
        is_send: true,
        ..
    };
    chat_state::set128(m.msg_id, str("paymsg_", st.client_seq));
    chat_state::set128(m.conv_target, st.active_target[..]);
    chat_state::set128(m.sender_id, st.session.user_id[..]);
    chat_state::set128(m.sender_name, st.session.nickname[..]);
    chat_state::set64(m.msg_type, msg_type);
    chat_state::set4096(m.raw_content, raw_json);
    var prev: u8[>..] = [];
    message::parse_message_preview(msg_type, raw_json, prev, st.zh);
    chat_state::set2048(m.text, prev[..]);
    st.messages.push(m);
    for i in st.conversations.len {
        if st.conversations[i].target_id[..] == st.active_target[..] && st.conversations[i].channel_type == st.active_ch_type {
            chat_state::set256(st.conversations[i].preview, prev[..]);
            st.conversations[i].sort_time = m.msg_time;
            break;
        }
    }
}

fn submit_transfer(st: chat_state::KChatState&, wsc: ws_client::WsClient&) -> bool {
    st.pay_err.clear();
    if !st.has_active_conv || st.active_ch_type != 1 {
        chat_state::set256(st.pay_err, tr(st.zh, "Transfers are only available in 1-on-1 chats.", "转账仅支持单聊会话。"));
        return false;
    }
    let asset = st.pay_asset;
    let amt, ok_amt = crypto_pay::parse_amount_minor(st.pay_amount_in[..], asset);
    if !ok_amt || !crypto_pay::valid_transfer(asset, amt) {
        chat_state::set256(st.pay_err, tr(st.zh, "Enter a valid transfer amount.", "请输入有效的转账金额。"));
        return false;
    }
    if st.pay_avail[asset] < amt {
        chat_state::set256(st.pay_err, tr(st.zh, "Insufficient wallet balance.", "可用余额不足。"));
        return false;
    }
    var atxt: u8[>..] = [];
    crypto_pay::format_minor(amt, asset, atxt);
    let memo = trim(st.pay_memo_in[..]);

    if st.demo {
        st.client_seq += 1;
        let tid = str("demo_tx_", st.client_seq);
        st.pay_avail[asset] -= amt;
        st.pay_locked[asset] += amt;
        var rec = chat_state::PayTransferDetail {
            asset: asset, amount_minor: amt, status: crypto_pay::TX_PENDING,
            created_time: ws_client::now_ms(), ..
        };
        chat_state::set64(rec.transfer_id, tid[..]);
        chat_state::set128(rec.sender_id, st.session.user_id[..]);
        chat_state::set128(rec.sender_name, st.session.nickname[..]);
        chat_state::set64(rec.sender_wallet, st.session.wallet_address[..]);
        chat_state::set128(rec.recipient_id, st.active_target[..]);
        chat_state::set128(rec.recipient_name, st.active_title[..]);
        chat_state::set256(rec.memo, memo);
        st.pay_demo_txs.push(rec);
        push_demo_ledger(st, asset, "transfer_send_lock", tid[..], -amt);

        var raw: u8[>..] = [];
        raw.push('{');
        json_codec::jb_str(raw, "transfer_id", tid[..], false);
        json_codec::jb_i64(raw, "asset_id", asset, true);
        json_codec::jb_str(raw, "asset", crypto_pay::asset_code(asset), true);
        json_codec::jb_i64(raw, "amount_minor", amt, true);
        json_codec::jb_str(raw, "amount_text", atxt[..], true);
        json_codec::jb_str(raw, "memo", memo, true);
        json_codec::jb_i64(raw, "status", crypto_pay::TX_PENDING, true);
        raw.push('}');
        append_local_pay_msg(st, message::MSG_TRANSFER, raw[..]);
        st.modal = chat_state::MODAL_NONE;
        chat_state::notify_toast(st, tr(st.zh, "Transfer sent", "已发起转账"));
        return true;
    }

    // Live server flow with local EIP-191 wallet signature confirmation
    st.client_seq += 1;
    let nonce = str("n_", ws_client::now_ms(), "_", st.client_seq);
    let ctx_id = str("txc_", ws_client::now_ms(), "_", st.client_seq);
    var sign_msg: u8[>..] = [];
    crypto_pay::build_pay_sign_message("transfer", asset, amt, st.active_target[..], 1, nonce[..], sign_msg);
    var sig_hex: u8[>..] = [];
    if st.session.wallet_address.len > 0 {
        let pdir = preferences::directory();
        let wplat = if st.wallet_platform.len > 0 { st.wallet_platform[..] } else { "desktop" };
        let signed = device_vault::sign_pay_confirmation(pdir[..], st.session.server_url[..], st.session.org_id[..],
                                                         wplat, st.pay_pass_in[..], sign_msg[..], sig_hex);
        st.pay_pass_in.clear();
        if !signed {
            chat_state::set256(st.pay_err, tr(st.zh, "Incorrect wallet password or locked device key.", "钱包密码错误或本机密钥未解锁。"));
            return false;
        }
    } else {
        st.pay_pass_in.clear();
    }
    let c = chat_state::make_api(st);
    var body: u8[>..] = [];
    var err: u8[>..] = [];
    if !api_client::pay_create_transfer_raw(c, st.active_target[..], crypto_pay::asset_code(asset),
                                            amt, memo, ctx_id[..], nonce[..], sig_hex[..], 0, body, err) {
        chat_state::set256(st.pay_err, if err.len > 0 { err[..] } else { tr(st.zh, "Transfer failed.", "发起转账失败。") });
        return false;
    }
    request_wallet_refresh(st, true);
    st.pay_pass_in.clear();
    st.modal = chat_state::MODAL_NONE;
    chat_state::notify_toast(st, tr(st.zh, "Transfer sent", "已发起转账"));
    return true;
}

fn open_transfer_detail(st: chat_state::KChatState&, transfer_id: const u8[:]) -> bool {
    st.pay_err.clear();
    if st.demo {
        for t in st.pay_demo_txs {
            if t.transfer_id[..] == transfer_id {
                st.pay_active_tx = t;
                st.modal = chat_state::MODAL_TRANSFER_DETAIL;
                return true;
            }
        }
        return false;
    }
    let c = chat_state::make_api(st);
    var body: u8[>..] = [];
    var err: u8[>..] = [];
    if !api_client::pay_get_transfer_raw(c, transfer_id, body, err) ||
       !parse_transfer_body(body[..], st.pay_active_tx) {
        chat_state::notify_toast(st, if err.len > 0 { err[..] } else { tr(st.zh, "Could not load transfer.", "无法加载转账详情。") });
        return false;
    }
    st.modal = chat_state::MODAL_TRANSFER_DETAIL;
    return true;
}

fn settle_transfer(st: chat_state::KChatState&, wsc: ws_client::WsClient&, accept: bool) -> bool {
    st.pay_err.clear();
    let tid = st.pay_active_tx.transfer_id;
    if tid.len == 0 { return false; }
    if st.demo {
        for i in st.pay_demo_txs.len {
            if st.pay_demo_txs[i].transfer_id[..] != tid[..] { continue; }
            if st.pay_demo_txs[i].status != crypto_pay::TX_PENDING { return false; }
            let a = st.pay_demo_txs[i].asset;
            let amt = st.pay_demo_txs[i].amount_minor;
            st.pay_demo_txs[i].status = if accept { crypto_pay::TX_ACCEPTED } else { crypto_pay::TX_DECLINED };
            st.pay_demo_txs[i].settled_time = ws_client::now_ms();
            if st.pay_demo_txs[i].sender_id[..] == st.session.user_id[..] {
                st.pay_locked[a] -= amt;
                if !accept {
                    st.pay_avail[a] += amt;
                    push_demo_ledger(st, a, "transfer_declined_refund", tid[..], amt);
                } else {
                    push_demo_ledger(st, a, "transfer_settled", tid[..], 0);
                }
            } else if accept {
                st.pay_avail[a] += amt;
                push_demo_ledger(st, a, "transfer_received", tid[..], amt);
            }
            st.pay_active_tx = st.pay_demo_txs[i];
            update_pay_message_status(st, tid[..], false, st.pay_active_tx.status);
            chat_state::notify_toast(st, if accept { tr(st.zh, "Transfer accepted", "已确认收款") } else { tr(st.zh, "Transfer declined", "已退回转账") });
            return true;
        }
        return false;
    }
    let c = chat_state::make_api(st);
    var body: u8[>..] = [];
    var err: u8[>..] = [];
    if !api_client::pay_settle_transfer_raw(c, tid[..], accept, body, err) ||
       !parse_transfer_body(body[..], st.pay_active_tx) {
        chat_state::set256(st.pay_err, if err.len > 0 { err[..] } else { tr(st.zh, "Operation failed.", "操作失败。") });
        return false;
    }
    update_pay_message_status(st, tid[..], false, st.pay_active_tx.status);
    request_wallet_refresh(st, true);
    chat_state::notify_toast(st, if accept { tr(st.zh, "Transfer accepted", "已确认收款") } else { tr(st.zh, "Transfer declined", "已退回转账") });
    return true;
}

fn submit_red_packet(st: chat_state::KChatState&, wsc: ws_client::WsClient&) -> bool {
    st.pay_err.clear();
    if !st.has_active_conv { return false; }
    let is_group = st.active_ch_type == 2;
    let asset = st.pay_asset;
    let total, ok_amt = crypto_pay::parse_amount_minor(st.pay_amount_in[..], asset);
    var count: i64 = 1;
    if is_group {
        let cv, ok_c = parse_int(trim(st.pay_count_in[..]));
        if !ok_c || cv < 1 || cv > crypto_pay::MAX_PACKET_COUNT {
            chat_state::set256(st.pay_err, tr(st.zh, "Count must be between 1 and 100.", "红包个数须为 1~100。"));
            return false;
        }
        count = cv;
    }
    let kind = if is_group { if st.pay_kind == crypto_pay::RP_EQUAL { crypto_pay::RP_EQUAL } else { crypto_pay::RP_LUCKY } } else { crypto_pay::RP_DIRECT };
    if !ok_amt || !crypto_pay::valid_red_packet(asset, kind, total, count, is_group) {
        chat_state::set256(st.pay_err, tr(st.zh, "Check asset, amount and packet count.", "请检查金额与红包个数是否有效。"));
        return false;
    }
    if st.pay_avail[asset] < total {
        chat_state::set256(st.pay_err, tr(st.zh, "Insufficient wallet balance.", "可用余额不足。"));
        return false;
    }
    let greet = if trim(st.pay_memo_in[..]).len > 0 { trim(st.pay_memo_in[..]) } else { tr(st.zh, "Best wishes!", "恭喜发财，大吉大利") };
    var ttxt: u8[>..] = [];
    crypto_pay::format_minor(total, asset, ttxt);

    if st.demo {
        st.client_seq += 1;
        let pid = str("demo_rp_", st.client_seq);
        st.pay_avail[asset] -= total;
        st.pay_locked[asset] += total;
        var pkt = chat_state::PayPacketDetail {
            channel_type: st.active_ch_type, kind: kind, asset: asset,
            total_minor: total, remaining_minor: total, total_count: count,
            claimed_count: 0, status: crypto_pay::RP_OPEN,
            created_time: ws_client::now_ms(), ..
        };
        chat_state::set64(pkt.packet_id, pid[..]);
        chat_state::set128(pkt.sender_id, st.session.user_id[..]);
        chat_state::set128(pkt.sender_name, st.session.nickname[..]);
        chat_state::set128(pkt.target_id, st.active_target[..]);
        chat_state::set256(pkt.greeting, greet);
        st.pay_demo_pkts.push(pkt);
        push_demo_ledger(st, asset, "red_packet_send_lock", pid[..], -total);

        var raw: u8[>..] = [];
        raw.push('{');
        json_codec::jb_str(raw, "packet_id", pid[..], false);
        json_codec::jb_i64(raw, "kind", kind, true);
        json_codec::jb_i64(raw, "asset_id", asset, true);
        json_codec::jb_str(raw, "asset", crypto_pay::asset_code(asset), true);
        json_codec::jb_i64(raw, "total_minor", total, true);
        json_codec::jb_str(raw, "total_text", ttxt[..], true);
        json_codec::jb_i64(raw, "total_count", count, true);
        json_codec::jb_str(raw, "greeting", greet, true);
        json_codec::jb_i64(raw, "status", crypto_pay::RP_OPEN, true);
        raw.push('}');
        append_local_pay_msg(st, message::MSG_RED_PACKET, raw[..]);
        st.modal = chat_state::MODAL_NONE;
        chat_state::notify_toast(st, tr(st.zh, "Red packet sent", "红包已发出"));
        return true;
    }

    st.client_seq += 1;
    let nonce = str("n_", ws_client::now_ms(), "_", st.client_seq);
    let ctx_id = str("rpc_", ws_client::now_ms(), "_", st.client_seq);
    var sign_msg: u8[>..] = [];
    crypto_pay::build_pay_sign_message("red_packet", asset, total, st.active_target[..], count, nonce[..], sign_msg);
    var sig_hex: u8[>..] = [];
    if st.session.wallet_address.len > 0 {
        let pdir = preferences::directory();
        let wplat = if st.wallet_platform.len > 0 { st.wallet_platform[..] } else { "desktop" };
        let signed = device_vault::sign_pay_confirmation(pdir[..], st.session.server_url[..], st.session.org_id[..],
                                                         wplat, st.pay_pass_in[..], sign_msg[..], sig_hex);
        st.pay_pass_in.clear();
        if !signed {
            chat_state::set256(st.pay_err, tr(st.zh, "Incorrect wallet password or locked device key.", "钱包密码错误或本机密钥未解锁。"));
            return false;
        }
    } else {
        st.pay_pass_in.clear();
    }
    let c = chat_state::make_api(st);
    var body: u8[>..] = [];
    var err: u8[>..] = [];
    if !api_client::pay_create_red_packet_raw(c, st.active_target[..], st.active_ch_type, kind,
                                              crypto_pay::asset_code(asset), total, count, greet,
                                              ctx_id[..], nonce[..], sig_hex[..], 0, body, err) {
        chat_state::set256(st.pay_err, if err.len > 0 { err[..] } else { tr(st.zh, "Failed to send red packet.", "发送红包失败。") });
        return false;
    }
    request_wallet_refresh(st, true);
    st.pay_pass_in.clear();
    st.modal = chat_state::MODAL_NONE;
    chat_state::notify_toast(st, tr(st.zh, "Red packet sent", "红包已发出"));
    return true;
}

fn open_red_packet(st: chat_state::KChatState&, packet_id: const u8[:]) -> bool {
    st.pay_err.clear();
    if st.demo {
        for p in st.pay_demo_pkts {
            if p.packet_id[..] == packet_id {
                st.pay_active_pkt = p;
                st.pay_active_claims.clear();
                for cl in st.pay_demo_claims {
                    if cl.packet_id[..] == packet_id { st.pay_active_claims.push(cl); }
                }
                st.modal = chat_state::MODAL_OPEN_RED_PACKET;
                return true;
            }
        }
        return false;
    }
    let c = chat_state::make_api(st);
    var body: u8[>..] = [];
    var err: u8[>..] = [];
    if !api_client::pay_get_red_packet_raw(c, packet_id, body, err) ||
       !parse_packet_body(body[..], st.pay_active_pkt, st.pay_active_claims) {
        chat_state::notify_toast(st, if err.len > 0 { err[..] } else { tr(st.zh, "Could not load red packet.", "无法加载红包详情。") });
        return false;
    }
    st.modal = chat_state::MODAL_OPEN_RED_PACKET;
    return true;
}

fn claim_red_packet(st: chat_state::KChatState&, wsc: ws_client::WsClient&) -> bool {
    st.pay_err.clear();
    let pid = st.pay_active_pkt.packet_id;
    if pid.len == 0 { return false; }
    if st.demo {
        for i in st.pay_demo_pkts.len {
            if st.pay_demo_pkts[i].packet_id[..] != pid[..] { continue; }
            if st.pay_demo_pkts[i].my_claimed_minor > 0 || st.pay_demo_pkts[i].status != crypto_pay::RP_OPEN { return false; }
            let left = st.pay_demo_pkts[i].total_count - st.pay_demo_pkts[i].claimed_count;
            let rem = st.pay_demo_pkts[i].remaining_minor;
            if left < 1 || rem < left || rem > crypto_pay::MAX_STABLE_MINOR { return false; }
            let ent = (ws_client::now_ms() as u64) * 6364136223846793005 + 1442695040888963407;
            let share = if st.pay_demo_pkts[i].kind == crypto_pay::RP_LUCKY {
                crypto_pay::lucky_share(rem, left, ent)
            } else {
                crypto_pay::equal_share(rem, left)
            };
            st.pay_demo_pkts[i].remaining_minor -= share;
            st.pay_demo_pkts[i].claimed_count += 1;
            st.pay_demo_pkts[i].my_claimed_minor = share;
            if st.pay_demo_pkts[i].claimed_count >= st.pay_demo_pkts[i].total_count {
                st.pay_demo_pkts[i].status = crypto_pay::RP_CLAIMED_OUT;
            }
            var cl = chat_state::PayClaimItem {
                amount_minor: share, is_best_luck: st.pay_demo_pkts[i].status == crypto_pay::RP_CLAIMED_OUT,
                claimed_time: ws_client::now_ms(), ..
            };
            chat_state::set64(cl.packet_id, pid[..]);
            chat_state::set128(cl.claimer_id, st.session.user_id[..]);
            chat_state::set128(cl.claimer_name, st.session.nickname[..]);
            st.pay_demo_claims.push(cl);
            st.pay_active_claims.clear();
            for dc in st.pay_demo_claims {
                if dc.packet_id[..] == pid[..] { st.pay_active_claims.push(dc); }
            }
            let a = st.pay_demo_pkts[i].asset;
            if st.pay_demo_pkts[i].sender_id[..] == st.session.user_id[..] {
                st.pay_locked[a] -= share;
            }
            st.pay_avail[a] += share;
            push_demo_ledger(st, a, "red_packet_claimed", pid[..], share);
            st.pay_active_pkt = st.pay_demo_pkts[i];
            update_pay_message_status(st, pid[..], true, st.pay_active_pkt.status);
            return true;
        }
        return false;
    }
    let c = chat_state::make_api(st);
    var body: u8[>..] = [];
    var err: u8[>..] = [];
    if !api_client::pay_claim_red_packet_raw(c, pid[..], body, err) ||
       !parse_packet_body(body[..], st.pay_active_pkt, st.pay_active_claims) {
        chat_state::set256(st.pay_err, if err.len > 0 { err[..] } else { tr(st.zh, "Could not claim red packet.", "领取红包失败。") });
        return false;
    }
    update_pay_message_status(st, pid[..], true, st.pay_active_pkt.status);
    request_wallet_refresh(st, true);
    return true;
}
