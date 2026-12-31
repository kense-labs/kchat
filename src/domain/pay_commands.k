// CLI contract registration for KChat Crypto Red Packet & Transfer commands.
namespace pay_commands;

import std;
import src.domain.cli_contract;

fn register(ops: cli_contract::Operation[>..]&) {
    cli_contract::add(ops, "pay.wallet", "Get your KChat crypto wallet balances and recent ledger", "", false, true);
    cli_contract::add(ops, "pay.faucet", "Credit test funds to your wallet (requires KCHAT_PAY_FAUCET=1)", "asset:string,amount:string", true, true);
    cli_contract::add(ops, "pay.transfer", "Send a 1v1 crypto transfer with EIP-191 confirmation", "recipientId:string,asset:string,amount:string,memo?:string,password?:string,signature?:string,nonce?:string,clientTxId?:string,ttlMs?:integer", true, true);
    cli_contract::add(ops, "pay.transfer-get", "Get status and details of a crypto transfer", "transferId:string", false, true);
    cli_contract::add(ops, "pay.transfer-accept", "Accept and receive a pending crypto transfer", "transferId:string", true, true);
    cli_contract::add(ops, "pay.transfer-decline", "Decline and refund a pending crypto transfer", "transferId:string", true, true);
    cli_contract::add(ops, "pay.red-packet", "Send a 1v1 or group crypto red packet with EIP-191 confirmation", "targetId:string,channelType:integer,kind?:integer,asset:string,amount:string,count:integer,greeting?:string,password?:string,signature?:string,nonce?:string,clientTxId?:string,ttlMs?:integer", true, true);
    cli_contract::add(ops, "pay.red-packet-get", "Get status and claim leaderboard of a red packet", "packetId:string", false, true);
    cli_contract::add(ops, "pay.red-packet-claim", "Claim a share from an active red packet", "packetId:string", true, true);
    cli_contract::add(ops, "pay.sweep", "Expire and refund overdue pending transfers and red packets", "", true, true);
}
