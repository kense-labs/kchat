// CLI execution adapter for KChat Crypto Red Packet & Transfer (/kchat/v1/pay/*).
namespace cli_pay;

import std;
import os;
import json;
import hex;
import src.domain.cli_contract;
import src.domain.crypto_pay;
import src.domain.json_codec;
import src.domain.social_commands;
import src.infrastructure.api_client;
import src.infrastructure.device_vault;
import src.infrastructure.preferences;
import src.application.cli_social;

fn gen_hex_id(prefix: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append(prefix);
    var rnd: u8[12] = [0; 12];
    let _ = random_bytes(rnd[..]);
    var h: u8[>..] = [];
    hex::encode(h, rnd[..]);
    out.append(h[..]);
}

fn execute(name: const u8[:], input: const u8[:], session: const preferences::SavedSession&,
           dir: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear();
    err.clear();
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, parse_err = json::parse(input, nodes, decoded);
    if parse_err.len > 0 || !root {
        err.append("Invalid arguments for pay operation");
        return false;
    }
    if session.authorization.len == 0 || session.app_key.len == 0 {
        err.append("Sign in first");
        return false;
    }
    let c = api_client::make_client(session.server_url[..], session.app_key[..], session.authorization[..]);
    var response: u8[>..] = [];
    var detail: u8[>..] = [];
    var ok = false;

    if name == "pay.wallet" {
        ok = api_client::pay_wallet_raw(c, response, detail);
    } else if name == "pay.sweep" {
        ok = api_client::pay_sweep_raw(c, response, detail);
    } else if name == "pay.faucet" {
        let asset_s = cli_social::field(root, "asset");
        let amount_s = cli_social::field(root, "amount");
        let asset = crypto_pay::parse_asset(asset_s);
        let minor, aok = crypto_pay::parse_amount_minor(amount_s, asset);
        if asset < 0 || !aok || minor <= 0 {
            err.append("Invalid asset or amount");
            return false;
        }
        ok = api_client::pay_faucet_raw(c, crypto_pay::asset_code(asset), minor, response, detail);
    } else if name == "pay.transfer" {
        let recip = cli_social::field(root, "recipientId");
        let asset_s = cli_social::field(root, "asset");
        let amount_s = cli_social::field(root, "amount");
        let memo = cli_social::field(root, "memo");
        let pass = cli_social::field(root, "password");
        let sig_in = cli_social::field(root, "signature");
        let nonce_in = cli_social::field(root, "nonce");
        let ctx_in = cli_social::field(root, "clientTxId");
        let ttl_ms = json_codec::j_i64(root, "ttlMs", 0);
        let asset = crypto_pay::parse_asset(asset_s);
        let minor, aok = crypto_pay::parse_amount_minor(amount_s, asset);
        if !social_commands::valid_id(recip) || asset < 0 || !aok || minor <= 0 {
            err.append("Invalid recipientId, asset, or amount");
            return false;
        }
        var nonce: u8[>..] = [];
        if nonce_in.len > 0 { nonce.append(nonce_in); } else { gen_hex_id("nc_", nonce); }
        var ctx_id: u8[>..] = [];
        if ctx_in.len > 0 { ctx_id.append(ctx_in); } else { gen_hex_id("tx_", ctx_id); }
        var sig: u8[>..] = [];
        if sig_in.len > 0 {
            sig.append(sig_in);
        } else {
            var sign_msg: u8[>..] = [];
            crypto_pay::build_pay_sign_message("transfer", asset, minor, recip, 1, nonce[..], sign_msg);
            if !device_vault::sign_pay_confirmation(dir, session.server_url[..], session.org_id[..], "desktop", pass, sign_msg[..], sig) {
                err.append("Failed to sign transfer with device wallet");
                return false;
            }
        }
        ok = api_client::pay_create_transfer_raw(
            c, recip, crypto_pay::asset_code(asset), minor, memo, ctx_id[..], nonce[..], sig[..], ttl_ms, response, detail);
    } else if name == "pay.transfer-get" {
        let tid = cli_social::field(root, "transferId");
        if !social_commands::valid_id(tid) { err.append("Invalid transferId"); return false; }
        ok = api_client::pay_get_transfer_raw(c, tid, response, detail);
    } else if name == "pay.transfer-accept" || name == "pay.transfer-decline" {
        let tid = cli_social::field(root, "transferId");
        if !social_commands::valid_id(tid) { err.append("Invalid transferId"); return false; }
        ok = api_client::pay_settle_transfer_raw(c, tid, name == "pay.transfer-accept", response, detail);
    } else if name == "pay.red-packet" {
        let target = cli_social::field(root, "targetId");
        let ch = json_codec::j_i64(root, "channelType", 0);
        let kind = json_codec::j_i64(root, "kind", if ch == 2 { 1 } else { 0 });
        let asset_s = cli_social::field(root, "asset");
        let amount_s = cli_social::field(root, "amount");
        let count = json_codec::j_i64(root, "count", 1);
        let greeting = cli_social::field(root, "greeting");
        let pass = cli_social::field(root, "password");
        let sig_in = cli_social::field(root, "signature");
        let nonce_in = cli_social::field(root, "nonce");
        let ctx_in = cli_social::field(root, "clientTxId");
        let ttl_ms = json_codec::j_i64(root, "ttlMs", 0);
        let asset = crypto_pay::parse_asset(asset_s);
        let minor, aok = crypto_pay::parse_amount_minor(amount_s, asset);
        if !social_commands::valid_id(target) || (ch != 1 && ch != 2) ||
           !crypto_pay::valid_red_packet(asset, kind as! i32, minor, count, ch == 2) || !aok {
            err.append("Invalid red packet arguments");
            return false;
        }
        var nonce: u8[>..] = [];
        if nonce_in.len > 0 { nonce.append(nonce_in); } else { gen_hex_id("nc_", nonce); }
        var ctx_id: u8[>..] = [];
        if ctx_in.len > 0 { ctx_id.append(ctx_in); } else { gen_hex_id("rp_", ctx_id); }
        var sig: u8[>..] = [];
        if sig_in.len > 0 {
            sig.append(sig_in);
        } else {
            var sign_msg: u8[>..] = [];
            crypto_pay::build_pay_sign_message("red_packet", asset, minor, target, count, nonce[..], sign_msg);
            if !device_vault::sign_pay_confirmation(dir, session.server_url[..], session.org_id[..], "desktop", pass, sign_msg[..], sig) {
                err.append("Failed to sign red packet with device wallet");
                return false;
            }
        }
        ok = api_client::pay_create_red_packet_raw(
            c, target, ch as! i32, kind as! i32, crypto_pay::asset_code(asset), minor, count,
            greeting, ctx_id[..], nonce[..], sig[..], ttl_ms, response, detail);
    } else if name == "pay.red-packet-get" {
        let pid = cli_social::field(root, "packetId");
        if !social_commands::valid_id(pid) { err.append("Invalid packetId"); return false; }
        ok = api_client::pay_get_red_packet_raw(c, pid, response, detail);
    } else if name == "pay.red-packet-claim" {
        let pid = cli_social::field(root, "packetId");
        if !social_commands::valid_id(pid) { err.append("Invalid packetId"); return false; }
        ok = api_client::pay_claim_red_packet_raw(c, pid, response, detail);
    } else {
        err.append("Unknown pay operation");
        return false;
    }

    if !ok {
        let code = json_codec::body_i64(response[..], "code", 0);
        if detail.len > 0 && find(detail[..], session.authorization[..]) < 0 {
            err.append(detail[..]);
        } else if code > 0 {
            format(err, "KChat pay rejected the request (code ", code, ")");
        } else {
            err.append("KChat pay request failed");
        }
        return false;
    }
    var resp_nodes: json::Node[>..] = [];
    var resp_decoded: u8[>..] = [];
    let envelope, response_err = json::parse(response[..], resp_nodes, resp_decoded);
    if response_err.len > 0 || !cli_contract::encode_public(json::member(envelope, "data"), out) ||
       find(out[..], session.authorization[..]) >= 0 ||
       (session.kchat_token.len > 0 && find(out[..], session.kchat_token[..]) >= 0) {
        out.clear();
        err.append("Invalid KChat response");
        return false;
    }
    return true;
}
