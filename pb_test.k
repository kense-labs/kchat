// Pure-K unit tests for Protobuf3 wire codec, 8-byte XOR obfuscation, and message payload helpers.

import std;
import src.pb;
import src.model;

fn test_varint_edges() {
    let vals = [0 as u64, 1, 127, 128, 300, 16383, 16384, 1000000, 1730000000000];
    for v in vals {
        var buf: u8[>..] = [];
        pb::put_varint(buf, v);
        var pos: i64 = 0;
        let dec, ok = pb::read_varint(buf[..], pos);
        assert(ok);
        assert(dec == v);
        assert(pos == buf.len);
    }
}

fn test_ws_frame_xor_roundtrip() {
    let obf: u8[8] = [0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88];
    var conn: u8[>..] = [];
    pb::encode_connect_body("appkey", "tok-123", "dev-01", conn);

    var frame: u8[>..] = [];
    pb::encode_ws_msg(pb::CMD_CONNECT, pb::QOS_NEED_ACK, conn[..], true, obf, frame);

    var dec = pb::WsFrame { .. };
    assert(pb::decode_ws_msg(frame[..], true, obf, dec));
    assert(dec.version == 1);
    assert(dec.cmd == pb::CMD_CONNECT);
    assert(dec.qos == pb::QOS_NEED_ACK);
    assert(dec.body[..] == conn[..]);
}

fn test_payload_and_preview_helpers() {
    var pay: u8[>..] = [];
    model::build_text_payload("Hello KChat", true, "m-1", "Alice: hi", true, pay);
    assert(find(pay[..], "\"content\":\"Hello KChat\"") >= 0);
    assert(find(pay[..], "\"reply_msg_id\":\"m-1\"") >= 0);
    assert(find(pay[..], "\"mention_all\":true") >= 0);

    var prev: u8[>..] = [];
    model::parse_message_preview("jg:text", pay[..], prev);
    assert(prev[..] == "Hello KChat");

    var mtype: u8[>..] = [];
    var fpay: u8[>..] = [];
    model::build_file_payload("photo.png", "http://127.0.0.1:9003/files/1", 2048, true, mtype, fpay);
    assert(mtype[..] == "jg:img");
    model::parse_message_preview(mtype[..], fpay[..], prev);
    assert(prev[..] == "[图片] photo.png");

    model::parse_message_preview("jg:recall", "", prev);
    assert(prev[..] == "[已撤回消息]");

    var fmt: u8[>..] = [];
    model::format_bytes(512, fmt);
    assert(fmt[..] == "512 B");
    model::format_bytes(4096, fmt);
    assert(fmt[..] == "4 KB");
}

fn test_query_encoders_nonempty() {
    var buf: u8[>..] = [];
    pb::enc_qry_convers(50, buf);
    assert(buf.len > 0);
    pb::enc_qry_hismsgs("bob", 1, 0, 20, buf);
    assert(buf.len > 0);
    pb::enc_conver_action("bob", 1, true, true, buf);
    assert(buf.len > 0);
    pb::enc_msg_ext("m1", "+1", "+1", buf);
    assert(buf.len > 0);
    pb::enc_rtc_req(1, "room-1", "bob", buf);
    assert(buf.len > 0);
}

fn main() {
    test_varint_edges();
    test_ws_frame_xor_roundtrip();
    test_payload_and_preview_helpers();
    test_query_encoders_nonempty();
    print("pb_test: 4/4 passed\n");
}
