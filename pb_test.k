// Pure-K unit tests for Protobuf3 wire codec, 8-byte XOR obfuscation, and message payload helpers.

import std;
import src.domain.protocol;
import src.domain.message;
import server.domain.eth_wallet;

fn test_varint_edges() {
    let vals = [0 as u64, 1, 127, 128, 300, 16383, 16384, 1000000, 1730000000000];
    for v in vals {
        var buf: u8[>..] = [];
        protocol::put_varint(buf, v);
        var pos: i64 = 0;
        let dec, ok = protocol::read_varint(buf[..], pos);
        assert(ok);
        assert(dec == v);
        assert(pos == buf.len);
    }
}

fn test_ws_frame_xor_roundtrip() {
    let obf: u8[8] = [0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88];
    var conn: u8[>..] = [];
    protocol::encode_connect_body("kchat", "tok-123", "dev-01", conn);

    var frame: u8[>..] = [];
    protocol::encode_ws_msg(protocol::CMD_CONNECT, protocol::QOS_NEED_ACK, conn[..], true, obf, frame);

    var dec = protocol::WsFrame { .. };
    assert(protocol::decode_ws_msg(frame[..], true, obf, dec));
    assert(dec.version == 1);
    assert(dec.cmd == protocol::CMD_CONNECT);
    assert(dec.qos == protocol::QOS_NEED_ACK);
    assert(dec.body[..] == conn[..]);
}

fn test_payload_and_preview_helpers() {
    var pay: u8[>..] = [];
    message::build_text_payload("Hello KChat", true, "m-1", "Alice: hi", true, pay);
    assert(find(pay[..], "\"content\":\"Hello KChat\"") >= 0);
    assert(find(pay[..], "\"reply_msg_id\":\"m-1\"") >= 0);
    assert(find(pay[..], "\"mention_all\":true") >= 0);

    var prev: u8[>..] = [];
    message::parse_message_preview(message::MSG_TEXT, pay[..], prev);
    assert(prev[..] == "Hello KChat");
    message::parse_message_preview(message::MSG_CARD, "{\"title\":\"Review notes\"}",prev,false);
    assert(prev[..] == "[Card] Review notes");
    message::parse_message_preview(message::MSG_CARD, "{}",prev,true);
    assert(prev[..] == "[卡片]");

    var mtype: u8[>..] = [];
    var fpay: u8[>..] = [];
    message::build_file_payload("photo.png", "http://127.0.0.1:9000/kchat/files/1", 2048, true, mtype, fpay);
    assert(mtype[..] == message::MSG_IMG);
    message::parse_message_preview(mtype[..], fpay[..], prev);
    assert(prev[..] == "[图片] photo.png");

    message::parse_message_preview(message::MSG_RECALL, "", prev);
    assert(prev[..] == "[已撤回消息]");

    var fmt: u8[>..] = [];
    message::format_bytes(512, fmt);
    assert(fmt[..] == "512 B");
    message::format_bytes(4096, fmt);
    assert(fmt[..] == "4 KB");
}

fn test_query_encoders_nonempty() {
    var buf: u8[>..] = [];
    protocol::enc_qry_convers(50, buf);
    assert(buf.len > 0);
    protocol::enc_qry_hismsgs("bob", 1, 0, 20, buf);
    assert(buf.len > 0);
    protocol::enc_conver_action("bob", 1, true, true, buf);
    assert(buf.len > 0);
    protocol::enc_msg_ext("m1", "+1", "+1", buf);
    assert(buf.len > 0);
    protocol::enc_rtc_req(1, "room-1", "bob", buf);
    assert(buf.len > 0);
    protocol::enc_typing("bob", 1, buf);
    assert(buf.len > 0);
    protocol::enc_sync_msgs(1730000000000, buf);
    assert(buf.len > 0);
}

fn test_bilingual_previews() {
    var prev: u8[>..] = [];
    var mtype: u8[>..] = [];
    var fpay: u8[>..] = [];
    message::build_file_payload("spec.pdf", "attachment:m9", 1024, false, mtype, fpay);
    message::parse_message_preview(mtype[..], fpay[..], prev, true);
    assert(prev[..] == "[文件] spec.pdf");
    message::parse_message_preview(mtype[..], fpay[..], prev, false);
    assert(prev[..] == "[File] spec.pdf");
    message::parse_message_preview(message::MSG_RECALL, "", prev, false);
    assert(prev[..] == "[Recalled]");
}

fn test_eth_wallet_crypto() {
    // 1. Official Ethereum Keccak-256 vectors (0x01 padding)
    var h: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    var hex: u8[>..] = [];
    eth_wallet::keccak256("", h);
    eth_wallet::bytes_to_hex(h[..], hex);
    assert(hex[..] == "c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470");

    hex.clear();
    eth_wallet::keccak256("abc", h);
    eth_wallet::bytes_to_hex(h[..], hex);
    assert(hex[..] == "4e03657aea45a94fc7d47ba826c8d667c0d1e6e33a64a036ec44f58fa12d6c45");

    // 2. Official secp256k1 privkey = 1 -> Ethereum address
    var priv1: u8[32] = [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
    priv1[31] = 1;
    var addr1: u8[>..] = [];
    assert(eth_wallet::address_from_privkey(priv1[..], addr1));
    assert(addr1[..] == "0x7e5f4552091a69125d5dfcb7b8c2659029395bdf");

    // 3. EIP-191 personal_sign + secp256k1 ecrecover roundtrip & tamper rejection
    var sig: u8[>..] = [];
    let msg = "KChat Wallet Sign-In\nWorkspace: 100001\nNonce: deadbeef";
    assert(eth_wallet::sign_personal(priv1[..], msg, sig));
    assert(sig.len == 132);
    assert(eth_wallet::verify_personal_sign(msg, addr1[..], sig[..]));
    assert(eth_wallet::verify_personal_sign(msg, "0x7E5F4552091A69125D5DFCB7B8C2659029395BDF", sig[..]));
    assert(!eth_wallet::verify_personal_sign("Tampered message", addr1[..], sig[..]));
    assert(!eth_wallet::verify_personal_sign(msg, "0x0000000000000000000000000000000000000001", sig[..]));

    // Tamper signature byte
    var bad_sig: u8[>..] = [];
    bad_sig.append(sig[..]);
    bad_sig[10] = if bad_sig[10] == 'a' { 'b' } else { 'a' };
    assert(!eth_wallet::verify_personal_sign(msg, addr1[..], bad_sig[..]));
}

fn test_phase2_protocol_codecs() {
    // ConversationPb field 22 (mention_type) roundtrip
    var conv_raw: u8[>..] = [];
    protocol::put_bytes(conv_raw, 2, "grp_1");
    protocol::put_i32(conv_raw, 3, 2);
    protocol::put_i32(conv_raw, 22, 1);
    var conv = protocol::ConversationPb { .. };
    protocol::decode_conversation(conv_raw[..], conv);
    assert(conv.target_id[..] == "grp_1" && conv.channel_type == 2 && conv.mention_type == 1);

    // SyncMsgsRespPb pagination (max_t=1730000123456, is_finished=false)
    var sync_raw: u8[>..] = [];
    protocol::put_i64(sync_raw, 2, 1730000123456);
    protocol::put_i32_always(sync_raw, 3, 0);
    var msgs: protocol::DownMsgPb[>..] = [];
    var max_t: i64 = 0;
    var finished = true;
    protocol::decode_sync_msgs_resp(sync_raw[..], msgs, max_t, finished);
    assert(!finished && max_t == 1730000123456);

    // MsgExtItemPb nested UserInfoPb nickname
    var uinfo_raw: u8[>..] = [];
    protocol::put_bytes(uinfo_raw, 1, "u_sky");
    protocol::put_bytes(uinfo_raw, 2, "林晓蓝");
    var ext_raw: u8[>..] = [];
    protocol::put_bytes(ext_raw, 1, "+1");
    protocol::put_bytes(ext_raw, 2, "+1");
    protocol::put_bytes(ext_raw, 4, uinfo_raw[..]);
    var msg_ext: u8[>..] = [];
    protocol::put_bytes(msg_ext, 1, "m1");
    protocol::put_bytes(msg_ext, 2, ext_raw[..]);
    var ext_wrap: u8[>..] = [];
    protocol::put_bytes(ext_wrap, 1, msg_ext[..]);
    var items: protocol::MsgExtItemPb[>..] = [];
    protocol::decode_msg_exset_resp(ext_wrap[..], items);
    assert(items.len == 1 && items[0].user_id[..] == "u_sky" && items[0].nickname[..] == "林晓蓝");
}

fn test_sys_and_merge_formatters() {
    var out: u8[>..] = [];
    message::format_sys_message("{\"action\":\"member_invited\",\"actor_name\":\"Alice\",\"target_name\":\"Bob\"}", true, out);
    assert(find(out[..], "Alice") >= 0 && find(out[..], "Bob") >= 0);
    message::format_sys_message("{\"action\":\"group_renamed\",\"actor_name\":\"Alice\",\"detail\":\"Kense Core\"}", false, out);
    assert(find(out[..], "Kense Core") >= 0);
    message::format_sys_message("{\"action\":\"member_muted\",\"actor_name\":\"Alice\",\"target_name\":\"Bob\"}", true, out);
    assert(find(out[..], "禁言") >= 0);
    message::format_merge_preview("{\"title\":\"Squad History\",\"preview\":[\"Alice: hi\",\"Bob: ok\"],\"count\":2}", true, out);
    assert(find(out[..], "Squad History") >= 0);
}

fn test_parse_preview_sys_merge() {
    var prev: u8[>..] = [];
    message::parse_message_preview(message::MSG_SYS, "{\"action\":\"group_created\",\"actor_name\":\"Alice\",\"detail\":\"Core\"}", prev, true);
    assert(prev.len > 0 && find(prev[..], "Alice") >= 0);
    message::parse_message_preview(message::MSG_MERGE, "{\"title\":\"Chat Log\",\"count\":3}", prev, false);
    assert(find(prev[..], "Chat Log") >= 0);
}

fn test_batch_del_and_merged_wire() {
    var buf: u8[>..] = [];
    protocol::enc_del_msgs_nl("m1\nm2\nm3", buf);
    assert(buf.len > 0);
    protocol::enc_qry_merged("merge_parent_1", buf);
    assert(buf.len > 0);
}

fn main() {
    test_varint_edges();
    test_ws_frame_xor_roundtrip();
    test_payload_and_preview_helpers();
    test_query_encoders_nonempty();
    test_bilingual_previews();
    test_eth_wallet_crypto();
    test_phase2_protocol_codecs();
    test_sys_and_merge_formatters();
    test_parse_preview_sys_merge();
    test_batch_del_and_merged_wire();
    print("pb_test: 10/10 passed\n");
}
