// Pure-K Protobuf3 wire encoder/decoder + KChat binary WebSocket protocol & obfuscation.

namespace protocol;

import std;

const WIRE_VARINT: i32 = 0;
const WIRE_64BIT:  i32 = 1;
const WIRE_LEN:    i32 = 2;
const WIRE_32BIT:  i32 = 5;

const PROTO_ID = "kchat1v1";

const CMD_CONNECT:       i32 = 0;
const CMD_CONNECT_ACK:   i32 = 1;
const CMD_DISCONNECT:    i32 = 2;
const CMD_PUBLISH:       i32 = 3;
const CMD_PUBLISH_ACK:   i32 = 4;
const CMD_QUERY:         i32 = 5;
const CMD_QUERY_ACK:     i32 = 6;
const CMD_QUERY_CONFIRM: i32 = 7;
const CMD_PING:          i32 = 8;
const CMD_PONG:          i32 = 9;

const QOS_NO_ACK:   i32 = 0;
const QOS_NEED_ACK: i32 = 1;

// ---- Low-level Protobuf3 primitives ----

fn put_varint(out: u8[>..]&, val: u64) {
    var v = val;
    while v >= 0x80 {
        out.push(((v & 0x7f) | 0x80) as! u8);
        v >>= 7;
    }
    out.push((v & 0x7f) as! u8);
}

fn put_tag(out: u8[>..]&, field_num: i32, wire_type: i32) {
    put_varint(out, (((field_num as u64) << 3) | (wire_type as u64)));
}

fn put_i64(out: u8[>..]&, field_num: i32, val: i64) {
    if val == 0 { return; }
    put_tag(out, field_num, WIRE_VARINT);
    put_varint(out, val as! u64);
}

fn put_i32(out: u8[>..]&, field_num: i32, val: i32) {
    if val == 0 { return; }
    put_tag(out, field_num, WIRE_VARINT);
    put_varint(out, val as! u64);
}

fn put_i32_always(out: u8[>..]&, field_num: i32, val: i32) {
    put_tag(out, field_num, WIRE_VARINT);
    put_varint(out, val as! u64);
}

fn put_bool(out: u8[>..]&, field_num: i32, val: bool) {
    if !val { return; }
    put_tag(out, field_num, WIRE_VARINT);
    out.push(1);
}

fn put_bytes(out: u8[>..]&, field_num: i32, data: const u8[:]) {
    if data.len == 0 { return; }
    put_tag(out, field_num, WIRE_LEN);
    put_varint(out, data.len as! u64);
    out.append(data);
}

fn put_bytes_always(out: u8[>..]&, field_num: i32, data: const u8[:]) {
    put_tag(out, field_num, WIRE_LEN);
    put_varint(out, data.len as! u64);
    out.append(data);
}

fn read_varint(buf: const u8[:], pos: i64&) -> u64, bool {
    var result: u64 = 0;
    var shift: u64 = 0;
    while pos < buf.len && shift < 64 {
        let b = buf[pos];
        pos += 1;
        result |= ((b & 0x7f) as u64) << shift;
        if (b & 0x80) == 0 { return result, true; }
        shift += 7;
    }
    return 0, false;
}

fn read_tag(buf: const u8[:], pos: i64&, field_num: i32&, wire_type: i32&) -> bool {
    if pos >= buf.len { return false; }
    let v, ok = read_varint(buf, pos);
    if !ok { return false; }
    field_num = (v >> 3) as! i32;
    wire_type = (v & 7) as! i32;
    return field_num > 0;
}

fn read_len_slice(buf: const u8[:], pos: i64&) -> const u8[:], bool {
    let n, ok = read_varint(buf, pos);
    if !ok { return "", false; }
    let len = n as! i64;
    if len < 0 || pos + len > buf.len { return "", false; }
    let sl = buf[pos..pos + len];
    pos += len;
    return sl, true;
}

fn skip_field(buf: const u8[:], pos: i64&, wire_type: i32) -> bool {
    if wire_type == WIRE_VARINT {
        let _, ok = read_varint(buf, pos);
        return ok;
    } else if wire_type == WIRE_64BIT {
        if pos + 8 > buf.len { return false; }
        pos += 8;
        return true;
    } else if wire_type == WIRE_LEN {
        let _, ok = read_len_slice(buf, pos);
        return ok;
    } else if wire_type == WIRE_32BIT {
        if pos + 4 > buf.len { return false; }
        pos += 4;
        return true;
    }
    return false;
}

// ---- KChat 8-byte XOR Obfuscation (8-byte XOR stream obfuscation) ----

fn fixed_conn_prefix() -> u8[8] {
    // Protobuf(ConnectMsgBody { protoId = "kchat1v1" }): tag=0x0a, len=0x08, "kchat1" (first 8 bytes)
    var buf: u8[>..] = [];
    put_bytes(buf, 1, PROTO_ID);
    var out: u8[8] = [0; 8];
    for i in 8 {
        if i < buf.len { out[i] = buf[i]; }
    }
    return out;
}

fn calc_obf_code(connect_payload: const u8[:]) -> u8[8] {
    let fixed = fixed_conn_prefix();
    var code: u8[8] = [0; 8];
    if connect_payload.len > 8 {
        for i in 8 {
            code[i] = connect_payload[i] ^ fixed[i];
        }
    }
    return code;
}

fn apply_obf(code: const u8[8]&, data: u8[:]) {
    for i in data.len {
        data[i] = data[i] ^ code[i & 7];
    }
}

// ---- KChat KChatWsEnvelope envelope ----

root struct WsFrameMsg {
    version: i32 = 1,
    cmd:     i32 = 0,
    qos:     i32 = 0,
    payload: u8[>..] = [],
    body:    u8[>..] = [],
}

fn decode_ws_msg(raw: const u8[:], out: WsFrameMsg&) -> bool {
    out.version = 1;
    out.cmd = 0;
    out.qos = 0;
    out.payload.clear();
    out.body.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnum: i32 = 0;
        var wtype: i32 = 0;
        if !read_tag(raw, pos, fnum, wtype) { return false; }
        if fnum == 1 && wtype == WIRE_VARINT {
            let v, ok = read_varint(raw, pos);
            if !ok { return false; }
            out.version = v as! i32;
        } else if fnum == 2 && wtype == WIRE_VARINT {
            let v, ok = read_varint(raw, pos);
            if !ok { return false; }
            out.cmd = v as! i32;
        } else if fnum == 3 && wtype == WIRE_VARINT {
            let v, ok = read_varint(raw, pos);
            if !ok { return false; }
            out.qos = v as! i32;
        } else if fnum == 4 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if !ok { return false; }
            out.payload.clear();
            out.payload.append(sl);
        } else if fnum >= 11 && fnum <= 18 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if !ok { return false; }
            out.body.clear();
            out.body.append(sl);
        } else {
            if !skip_field(raw, pos, wtype) { return false; }
        }
    }
    return true;
}

fn encode_ws_msg(cmd: i32, qos: i32, body_pb: const u8[:], has_obf: bool, obf: const u8[8]&, out: u8[>..]&) {
    out.clear();
    put_i32(out, 1, 1); // version = 1
    put_i32(out, 2, cmd);
    put_i32(out, 3, qos);
    if cmd == CMD_PONG || cmd == CMD_PING {
        return;
    }
    if has_obf {
        var enc: u8[>..] = [];
        enc.append(body_pb);
        apply_obf(obf, enc[..]);
        put_bytes(out, 4, enc[..]);
    } else {
        // oneof field number = 11 + cmd (Connect=11, ConnectAck=12, Disconnect=13, Publish=14, PubAck=15, Qry=16, QryAck=17, QryConfirm=18)
        let oneof_fnum = 11 + cmd;
        put_bytes(out, oneof_fnum, body_pb);
    }
}

// ---- ConnectMsgBody / ConnectAckMsgBody ----

root struct ConnectBody {
    proto_id:    u8[>..] = [],
    sdk_version: u8[>..] = [],
    appkey:      u8[>..] = [],
    token:       u8[>..] = [],
    device_id:   u8[>..] = [],
    platform:    u8[>..] = [],
    instance_id: u8[>..] = [],
    language:    u8[>..] = [],
}

fn decode_connect_body(raw: const u8[:], out: ConnectBody&) -> bool {
    var pos: i64 = 0;
    while pos < raw.len {
        var fnum: i32 = 0; var wtype: i32 = 0;
        if !read_tag(raw, pos, fnum, wtype) { return false; }
        if wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if !ok { return false; }
            if fnum == 1 { out.proto_id.clear(); out.proto_id.append(sl); }
            else if fnum == 2 { out.sdk_version.clear(); out.sdk_version.append(sl); }
            else if fnum == 3 { out.appkey.clear(); out.appkey.append(sl); }
            else if fnum == 4 { out.token.clear(); out.token.append(sl); }
            else if fnum == 5 { out.device_id.clear(); out.device_id.append(sl); }
            else if fnum == 6 { out.platform.clear(); out.platform.append(sl); }
            else if fnum == 17 { out.instance_id.clear(); out.instance_id.append(sl); }
            else if fnum == 18 { out.language.clear(); out.language.append(sl); }
        } else {
            if !skip_field(raw, pos, wtype) { return false; }
        }
    }
    return true;
}

fn encode_connect_ack(code: i32, user_id: const u8[:], session: const u8[:], ts_ms: i64, ext: const u8[:], out: u8[>..]&) {
    out.clear();
    put_i32(out, 1, code);
    put_bytes(out, 2, user_id);
    put_bytes(out, 3, session);
    put_i64(out, 4, ts_ms);
    put_bytes(out, 5, ext);
}

// ---- PublishMsgBody / PublishAckMsgBody ----

root struct PublishBody {
    index:     i32 = 0,
    topic:     u8[>..] = [],
    target_id: u8[>..] = [],
    timestamp: i64 = 0,
    data:      u8[>..] = [],
}

fn decode_publish_body(raw: const u8[:], out: PublishBody&) -> bool {
    out.index = 0; out.topic.clear(); out.target_id.clear(); out.timestamp = 0; out.data.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnum: i32 = 0; var wtype: i32 = 0;
        if !read_tag(raw, pos, fnum, wtype) { return false; }
        if fnum == 1 && wtype == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.index = v as! i32;
        } else if fnum == 2 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.topic.append(sl);
        } else if fnum == 3 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.target_id.append(sl);
        } else if fnum == 4 && wtype == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.timestamp = v as! i64;
        } else if fnum == 5 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.data.append(sl);
        } else {
            if !skip_field(raw, pos, wtype) { return false; }
        }
    }
    return true;
}

fn encode_publish_body(index: i32, topic: const u8[:], target_id: const u8[:], ts_ms: i64, data: const u8[:], out: u8[>..]&) {
    out.clear();
    put_i32(out, 1, index);
    put_bytes(out, 2, topic);
    put_bytes(out, 3, target_id);
    put_i64(out, 4, ts_ms);
    put_bytes(out, 5, data);
}

fn encode_publish_ack(index: i32, code: i32, msg_id: const u8[:], ts_ms: i64, msg_seq: i64, member_count: i32, client_msg_id: const u8[:], out: u8[>..]&) {
    out.clear();
    put_i32(out, 1, index);
    put_i32(out, 2, code);
    put_bytes(out, 3, msg_id);
    put_i64(out, 4, ts_ms);
    put_i64(out, 5, msg_seq);
    put_i32(out, 6, member_count);
    put_bytes(out, 7, client_msg_id);
}

// ---- QueryMsgBody / QueryAckMsgBody ----

root struct QueryBody {
    index:     i32 = 0,
    topic:     u8[>..] = [],
    target_id: u8[>..] = [],
    timestamp: i64 = 0,
    data:      u8[>..] = [],
}

fn decode_query_body(raw: const u8[:], out: QueryBody&) -> bool {
    out.index = 0; out.topic.clear(); out.target_id.clear(); out.timestamp = 0; out.data.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnum: i32 = 0; var wtype: i32 = 0;
        if !read_tag(raw, pos, fnum, wtype) { return false; }
        if fnum == 1 && wtype == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.index = v as! i32;
        } else if fnum == 2 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.topic.append(sl);
        } else if fnum == 3 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.target_id.append(sl);
        } else if fnum == 4 && wtype == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.timestamp = v as! i64;
        } else if fnum == 5 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.data.append(sl);
        } else {
            if !skip_field(raw, pos, wtype) { return false; }
        }
    }
    return true;
}

fn encode_query_ack(index: i32, code: i32, ts_ms: i64, data: const u8[:], out: u8[>..]&) {
    out.clear();
    put_i32(out, 1, index);
    put_i32(out, 2, code);
    put_i64(out, 3, ts_ms);
    put_bytes(out, 4, data);
}

// ---- UpMsg & DownMsg (appmessages.proto) ----

root struct UpMsg {
    msg_type:    u8[>..] = [],
    msg_content: u8[>..] = [],
    flags:       i32 = 0,
    client_uid:  u8[>..] = [],
    sub_channel: u8[>..] = [],
    msg_time:    i64 = 0,
}

fn decode_up_msg(raw: const u8[:], out: UpMsg&) -> bool {
    out.msg_type.clear(); out.msg_content.clear(); out.flags = 0;
    out.client_uid.clear(); out.sub_channel.clear(); out.msg_time = 0;
    var pos: i64 = 0;
    while pos < raw.len {
        var fnum: i32 = 0; var wtype: i32 = 0;
        if !read_tag(raw, pos, fnum, wtype) { return false; }
        if fnum == 1 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.msg_type.append(sl);
        } else if fnum == 2 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.msg_content.append(sl);
        } else if fnum == 3 && wtype == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.flags = v as! i32;
        } else if fnum == 4 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.client_uid.append(sl);
        } else if fnum == 13 && wtype == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.sub_channel.append(sl);
        } else if fnum == 51 && wtype == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.msg_time = v as! i64;
        } else {
            if !skip_field(raw, pos, wtype) { return false; }
        }
    }
    return true;
}

fn encode_user_info_pb(user_id: const u8[:], nickname: const u8[:], portrait: const u8[:],
                       updated_time: i64, user_type: i32, out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, user_id);
    put_bytes(out, 2, nickname);
    put_bytes(out, 3, portrait);
    put_i64(out, 5, updated_time);
    put_i32(out, 8, user_type);
}

fn encode_group_info_pb(group_id: const u8[:], group_name: const u8[:], portrait: const u8[:],
                        is_mute: i32, updated_time: i64, member_count: i32, out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, group_id);
    put_bytes(out, 2, group_name);
    put_bytes(out, 3, portrait);
    put_i32(out, 4, is_mute);
    put_i64(out, 6, updated_time);
    put_i32(out, 8, member_count);
}

fn encode_down_msg_pb(target_id: const u8[:], channel_type: i32, msg_type: const u8[:],
                      sender_id: const u8[:], msg_id: const u8[:], msg_seq: i64,
                      msg_content: const u8[:], msg_time: i64, flags: i32, is_send: bool,
                      client_uid: const u8[:], is_read: bool, member_count: i32, read_count: i32,
                      unread_index: i64, sender_info_pb: const u8[:], target_user_pb: const u8[:],
                      group_info_pb: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, target_id);
    put_i32(out, 2, channel_type);
    put_bytes(out, 3, msg_type);
    put_bytes(out, 4, sender_id);
    put_bytes(out, 5, msg_id);
    put_i64(out, 6, msg_seq);
    put_bytes(out, 7, msg_content);
    put_i64(out, 8, msg_time);
    put_i32(out, 9, flags);
    put_bool(out, 10, is_send);
    put_bytes(out, 12, client_uid);
    put_bool(out, 15, is_read);
    put_bytes(out, 17, target_user_pb);
    put_bytes(out, 18, group_info_pb);
    put_i32(out, 21, member_count);
    put_i32(out, 22, read_count);
    put_i64(out, 23, unread_index);
    put_bytes(out, 38, sender_info_pb);
}

fn conversation_profile_field(channel: i32) -> i32
    ensures group_profile: channel != 2 || result == 13
    ensures user_profile: channel == 2 || result == 12
{
    return if channel == 2 { 13 } else { 12 };
}

// A page query can provide both nested records directly. Point lookups use the
// same wire encoding, including the omission of unavailable latest messages.
fn encode_conversation_pb(user_id: const u8[:], target_id: const u8[:], ch_type: i32, sort_time: i64,
                           unread_cnt: i64, msg_pb: const u8[:], read_idx: i64, unread_idx: i64,
                           is_top: i32, top_time: i64, undisturb: i32, is_del: i32, unread_tag: i32,
                           sub_channel: const u8[:], mention_type: i32, profile: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, user_id);
    put_bytes(out, 2, target_id);
    put_i32(out, 3, ch_type);
    put_i64(out, 4, sort_time);
    put_i64(out, 5, unread_cnt);
    put_bytes(out, 6, msg_pb);
    put_i64(out, 7, read_idx);
    put_i32(out, 9, is_top);
    put_i64(out, 10, top_time);
    put_i32(out, 11, undisturb);
    put_bytes(out, conversation_profile_field(ch_type), profile);
    put_i64(out, 14, sort_time);
    put_i32(out, 15, is_del);
    put_i64(out, 16, unread_idx);
    put_i32(out, 17, unread_tag);
    put_bytes(out, 21, sub_channel);
    if mention_type > 0 { put_i32(out, 22, mention_type); }
}
