// Pure-K unit tests for Protobuf3 wire codec, 8-byte XOR obfuscation, and message payload helpers.

import std;
import src.domain.protocol;
import src.domain.message;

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
}

fn main() {
    test_varint_edges();
    test_ws_frame_xor_roundtrip();
    test_payload_and_preview_helpers();
    test_query_encoders_nonempty();
    print("pb_test: 4/4 passed\n");
}
