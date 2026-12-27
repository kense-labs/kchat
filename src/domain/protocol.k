// KChat Client Domain Layer: Pure-K Protobuf3 Wire Codec & 8-Byte XOR Obfuscation (Zero I/O).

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
    put_varint(out, ((field_num as u64) << 3) | (wire_type as u64));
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

fn put_bytes(out: u8[>..]&, field_num: i32, data: const u8[:]) {
    if data.len == 0 { return; }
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
    let slen = n as! i64;
    if slen < 0 || pos + slen > buf.len { return "", false; }
    let sl = buf[pos..pos + slen];
    pos += slen;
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

fn apply_obf(code: const u8[8]&, data: u8[:]) {
    for i in data.len {
        data[i] = data[i] ^ code[i & 7];
    }
}

// ---- ImWebsocketMsg envelope ----

root struct WsFrame {
    version: i32     = 1,
    cmd:     i32     = 0,
    qos:     i32     = 0,
    body:    u8[>..] = [],
}

fn encode_ws_msg(cmd: i32, qos: i32, body_pb: const u8[:], has_obf: bool, obf: const u8[8]&, out: u8[>..]&) {
    out.clear();
    put_i32(out, 1, 1);
    put_i32(out, 2, cmd);
    put_i32(out, 3, qos);
    if cmd == CMD_PING || cmd == CMD_PONG {
        return;
    }
    if has_obf {
        var enc: u8[>..] = [];
        enc.append(body_pb);
        apply_obf(obf, enc[..]);
        put_bytes(out, 4, enc[..]);
    } else {
        put_bytes(out, 11 + cmd, body_pb);
    }
}

fn decode_ws_msg(raw: const u8[:], has_obf: bool, obf: const u8[8]&, out: WsFrame&) -> bool {
    out.version = 1;
    out.cmd = 0;
    out.qos = 0;
    out.body.clear();
    var payload: u8[>..] = [];
    var plain: u8[>..] = [];
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { return false; }
        if fnm == 1 && wt == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.version = v as! i32;
        } else if fnm == 2 && wt == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.cmd = v as! i32;
        } else if fnm == 3 && wt == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.qos = v as! i32;
        } else if fnm == 4 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            payload.clear();
            payload.append(sl);
        } else if fnm >= 11 && fnm <= 18 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            plain.clear();
            plain.append(sl);
        } else {
            if !skip_field(raw, pos, wt) { return false; }
        }
    }
    if payload.len > 0 {
        if has_obf { apply_obf(obf, payload[..]); }
        out.body.append(payload[..]);
    } else {
        out.body.append(plain[..]);
    }
    return true;
}

// ---- Connect / ConnectAck ----

fn encode_connect_body(app_key: const u8[:], token: const u8[:], device_id: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, PROTO_ID);
    put_bytes(out, 2, "kchat-k-1.0");
    put_bytes(out, 3, app_key);
    put_bytes(out, 4, token);
    put_bytes(out, 5, device_id);
    put_bytes(out, 6, "Desktop-K");
}

root struct ConnectAck {
    code:      i32     = 0,
    user_id:   u8[>..] = [],
    session:   u8[>..] = [],
    timestamp: i64     = 0,
}

fn decode_connect_ack(raw: const u8[:], out: ConnectAck&) -> bool {
    out.code = 0; out.user_id.clear(); out.session.clear(); out.timestamp = 0;
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { return false; }
        if fnm == 1 && wt == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.code = v as! i32;
        } else if fnm == 2 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.user_id.clear(); out.user_id.append(sl);
        } else if fnm == 3 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.session.clear(); out.session.append(sl);
        } else if fnm == 4 && wt == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.timestamp = v as! i64;
        } else {
            if !skip_field(raw, pos, wt) { return false; }
        }
    }
    return true;
}

// ---- Publish / PublishAck / UpMsg ----

fn encode_publish_body(index: i32, topic: const u8[:], target_id: const u8[:], ts_ms: i64, data: const u8[:], out: u8[>..]&) {
    out.clear();
    put_i32(out, 1, index);
    put_bytes(out, 2, topic);
    put_bytes(out, 3, target_id);
    put_i64(out, 4, ts_ms);
    put_bytes(out, 5, data);
}

fn encode_up_msg(msg_type: const u8[:], msg_content: const u8[:], flags: i32, client_uid: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, msg_type);
    put_bytes(out, 2, msg_content);
    put_i32(out, 3, flags);
    put_bytes(out, 4, client_uid);
}

root struct PublishBody {
    index:     i32     = 0,
    topic:     u8[>..] = [],
    target_id: u8[>..] = [],
    timestamp: i64     = 0,
    data:      u8[>..] = [],
}

fn decode_publish_body(raw: const u8[:], out: PublishBody&) -> bool {
    out.index = 0; out.topic.clear(); out.target_id.clear(); out.timestamp = 0; out.data.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { return false; }
        if fnm == 1 && wt == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.index = v as! i32;
        } else if fnm == 2 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.topic.append(sl);
        } else if fnm == 3 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.target_id.append(sl);
        } else if fnm == 4 && wt == WIRE_VARINT {
            let v, ok = read_varint(raw, pos); if !ok { return false; }
            out.timestamp = v as! i64;
        } else if fnm == 5 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos); if !ok { return false; }
            out.data.append(sl);
        } else {
            if !skip_field(raw, pos, wt) { return false; }
        }
    }
    return true;
}

root struct PublishAck {
    index:         i32     = 0,
    code:          i32     = 0,
    msg_id:        u8[>..] = [],
    timestamp:     i64     = 0,
    msg_seq:       i64     = 0,
    member_count:  i32     = 0,
    client_msg_id: u8[>..] = [],
}

fn decode_publish_ack(raw: const u8[:], out: PublishAck&) -> bool {
    out.index = 0; out.code = 0; out.msg_id.clear(); out.timestamp = 0;
    out.msg_seq = 0; out.member_count = 0; out.client_msg_id.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { return false; }
        if fnm == 1 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if !ok { return false; } out.index = v as! i32; }
        else if fnm == 2 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if !ok { return false; } out.code = v as! i32; }
        else if fnm == 3 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if !ok { return false; } out.msg_id.append(sl); }
        else if fnm == 4 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if !ok { return false; } out.timestamp = v as! i64; }
        else if fnm == 5 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if !ok { return false; } out.msg_seq = v as! i64; }
        else if fnm == 6 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if !ok { return false; } out.member_count = v as! i32; }
        else if fnm == 7 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if !ok { return false; } out.client_msg_id.append(sl); }
        else { if !skip_field(raw, pos, wt) { return false; } }
    }
    return true;
}

// ---- Query / QueryAck ----

fn encode_query_body(index: i32, topic: const u8[:], target_id: const u8[:], ts_ms: i64, data: const u8[:], out: u8[>..]&) {
    out.clear();
    put_i32(out, 1, index);
    put_bytes(out, 2, topic);
    put_bytes(out, 3, target_id);
    put_i64(out, 4, ts_ms);
    put_bytes(out, 5, data);
}

root struct QueryAck {
    index:     i32     = 0,
    code:      i32     = 0,
    timestamp: i64     = 0,
    data:      u8[>..] = [],
}

fn decode_query_ack(raw: const u8[:], out: QueryAck&) -> bool {
    out.index = 0; out.code = 0; out.timestamp = 0; out.data.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { return false; }
        if fnm == 1 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if !ok { return false; } out.index = v as! i32; }
        else if fnm == 2 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if !ok { return false; } out.code = v as! i32; }
        else if fnm == 3 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if !ok { return false; } out.timestamp = v as! i64; }
        else if fnm == 4 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if !ok { return false; } out.data.append(sl); }
        else { if !skip_field(raw, pos, wt) { return false; } }
    }
    return true;
}

// Bounded copy helpers for fixed-capacity string fields in nested structs.
fn set_s64(dst: u8[..64]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 64 { 64 } else { src.len };
    dst.append(src[..n]);
}

fn set_s128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 128 { 128 } else { src.len };
    dst.append(src[..n]);
}

fn set_s512(dst: u8[..512]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 512 { 512 } else { src.len };
    dst.append(src[..n]);
}

fn set_s4096(dst: u8[..4096]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 4096 { 4096 } else { src.len };
    dst.append(src[..n]);
}

// ---- Domain PB decoders ----

struct UserInfoPb {
    user_id:  u8[..128] = "",
    nickname: u8[..128] = "",
    portrait: u8[..512] = "",
}

fn decode_user_info(raw: const u8[:], out: UserInfoPb&) {
    out = UserInfoPb { .. };
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s128(out.user_id, sl); } }
        else if fnm == 2 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s128(out.nickname, sl); } }
        else if fnm == 3 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s512(out.portrait, sl); } }
        else { if !skip_field(raw, pos, wt) { break; } }
    }
}

struct GroupInfoPb {
    group_id:     u8[..128] = "",
    group_name:   u8[..128] = "",
    portrait:     u8[..512] = "",
    is_mute:      i32       = 0,
    member_count: i32       = 0,
}

fn decode_group_info(raw: const u8[:], out: GroupInfoPb&) {
    out = GroupInfoPb { .. };
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s128(out.group_id, sl); } }
        else if fnm == 2 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s128(out.group_name, sl); } }
        else if fnm == 3 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s512(out.portrait, sl); } }
        else if fnm == 4 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.is_mute = v as! i32; } }
        else if fnm == 8 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.member_count = v as! i32; } }
        else { if !skip_field(raw, pos, wt) { break; } }
    }
}

struct DownMsgPb {
    target_id:    u8[..128]  = "",
    channel_type: i32        = 1,
    msg_type:     u8[..64]   = "",
    sender_id:    u8[..128]  = "",
    msg_id:       u8[..128]  = "",
    msg_seq:      i64        = 0,
    msg_content:  u8[..4096] = "",
    msg_time:     i64        = 0,
    flags:        i32        = 0,
    is_send:      bool       = false,
    client_uid:   u8[..128]  = "",
    is_read:      bool       = false,
    member_count: i32        = 0,
    read_count:   i32        = 0,
    unread_index: i64        = 0,
    sender_name:  u8[..128]  = "",
    target_name:  u8[..128]  = "",
    group_name:   u8[..128]  = "",
}

fn decode_down_msg(raw: const u8[:], out: DownMsgPb&) {
    out = DownMsgPb { .. };
    var pos: i64 = 0;
    var uinfo = UserInfoPb { .. };
    var ginfo = GroupInfoPb { .. };
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s128(out.target_id, sl); } }
        else if fnm == 2 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.channel_type = v as! i32; } }
        else if fnm == 3 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s64(out.msg_type, sl); } }
        else if fnm == 4 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s128(out.sender_id, sl); } }
        else if fnm == 5 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s128(out.msg_id, sl); } }
        else if fnm == 6 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.msg_seq = v as! i64; } }
        else if fnm == 7 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s4096(out.msg_content, sl); } }
        else if fnm == 8 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.msg_time = v as! i64; } }
        else if fnm == 9 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.flags = v as! i32; } }
        else if fnm == 10 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.is_send = v != 0; } }
        else if fnm == 12 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s128(out.client_uid, sl); } }
        else if fnm == 15 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.is_read = v != 0; } }
        else if fnm == 17 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if ok { decode_user_info(sl, uinfo); set_s128(out.target_name, uinfo.nickname[..]); }
        } else if fnm == 18 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if ok { decode_group_info(sl, ginfo); set_s128(out.group_name, ginfo.group_name[..]); }
        } else if fnm == 21 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.member_count = v as! i32; } }
        else if fnm == 22 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.read_count = v as! i32; } }
        else if fnm == 23 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.unread_index = v as! i64; } }
        else if fnm == 38 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if ok { decode_user_info(sl, uinfo); set_s128(out.sender_name, uinfo.nickname[..]); }
        } else { if !skip_field(raw, pos, wt) { break; } }
    }
}

fn decode_down_msgs_list(raw: const u8[:], out: DownMsgPb[>..]&) {
    var mt: i64 = 0;
    var fin = true;
    decode_sync_msgs_resp(raw, out, mt, fin);
}

fn decode_sync_msgs_resp(raw: const u8[:], out: DownMsgPb[>..]&, max_t_out: i64&, is_finished_out: bool&) {
    out.clear();
    max_t_out = 0;
    is_finished_out = true;
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if ok {
                var m = DownMsgPb { .. };
                decode_down_msg(sl, m);
                out.push(m);
            }
        } else if fnm == 2 && wt == WIRE_VARINT {
            let v, ok = read_varint(raw, pos);
            if ok { max_t_out = v as! i64; }
        } else if fnm == 3 && wt == WIRE_VARINT {
            let v, ok = read_varint(raw, pos);
            if ok { is_finished_out = v != 0; }
        } else { if !skip_field(raw, pos, wt) { break; } }
    }
}

struct ConversationPb {
    read_seq: i64 = 0,
    target_id:      u8[..128]  = "",
    channel_type:   i32        = 1,
    sort_time:      i64        = 0,
    unread_count:   i64        = 0,
    is_top:         bool       = false,
    undisturb:      bool       = false,
    unread_tag:     bool       = false,
    latest_id:      u8[..128]  = "",
    latest_type:    u8[..64]   = "",
    latest_content: u8[..4096] = "",
    title:          u8[..128]  = "",
    member_count:   i32        = 0,
    is_mute:        bool       = false,
    mention_type:   i32        = 0,
}

fn decode_conversation(raw: const u8[:], out: ConversationPb&) {
    out = ConversationPb { .. };
    var pos: i64 = 0;
    var dm = DownMsgPb { .. };
    var uinfo = UserInfoPb { .. };
    var ginfo = GroupInfoPb { .. };
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 2 && wt == WIRE_LEN { let sl, ok = read_len_slice(raw, pos); if ok { set_s128(out.target_id, sl); } }
        else if fnm == 3 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.channel_type = v as! i32; } }
        else if fnm == 4 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.sort_time = v as! i64; } }
        else if fnm == 5 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.unread_count = v as! i64; } }
        else if fnm == 6 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if ok {
                decode_down_msg(sl, dm);
                out.latest_id = dm.msg_id;
                set_s64(out.latest_type, dm.msg_type[..]);
                set_s4096(out.latest_content, dm.msg_content[..]);
            }
        } else if fnm == 7 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.read_seq = v as! i64; } }
        else if fnm == 9 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.is_top = v != 0; } }
        else if fnm == 11 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.undisturb = v != 0; } }
        else if fnm == 12 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if ok {
                decode_user_info(sl, uinfo);
                if uinfo.nickname.len > 0 { set_s128(out.title, uinfo.nickname[..]); }
            }
        } else if fnm == 13 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if ok {
                decode_group_info(sl, ginfo);
                if ginfo.group_name.len > 0 { set_s128(out.title, ginfo.group_name[..]); }
                out.member_count = ginfo.member_count;
                out.is_mute = ginfo.is_mute != 0;
            }
        } else if fnm == 17 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.unread_tag = v != 0; } }
        else if fnm == 22 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.mention_type = v as! i32; } }
        else { if !skip_field(raw, pos, wt) { break; } }
    }
    if out.title.len == 0 { set_s128(out.title, out.target_id[..]); }
}

fn decode_conversations_list(raw: const u8[:], out: ConversationPb[>..]&) {
    out.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_LEN {
            let sl, ok = read_len_slice(raw, pos);
            if ok {
                var c = ConversationPb { .. };
                decode_conversation(sl, c);
                out.push(c);
            }
        } else { if !skip_field(raw, pos, wt) { break; } }
    }
}

struct MsgExtItemPb {
    msg_id:   u8[..128] = "",
    key:      u8[..64]  = "",
    val:      u8[..64]  = "",
    user_id:  u8[..128] = "",
    nickname: u8[..128] = "",
}

fn decode_msg_exset_resp(raw: const u8[:], out: MsgExtItemPb[>..]&) {
    out.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_LEN {
            let msl, ok = read_len_slice(raw, pos);
            if ok {
                var mid: u8[..128] = "";
                var mp: i64 = 0;
                while mp < msl.len {
                    var mf: i32 = 0; var mw: i32 = 0;
                    if !read_tag(msl, mp, mf, mw) { break; }
                    if mf == 1 && mw == WIRE_LEN {
                        let s, sok = read_len_slice(msl, mp);
                        if sok { set_s128(mid, s); }
                    } else if mf == 2 && mw == WIRE_LEN {
                        let isl, iok = read_len_slice(msl, mp);
                        if iok {
                            var item = MsgExtItemPb { .. };
                            set_s128(item.msg_id, mid[..]);
                            var ip: i64 = 0;
                            var uinfo = UserInfoPb { .. };
                            while ip < isl.len {
                                var f: i32 = 0; var w: i32 = 0;
                                if !read_tag(isl, ip, f, w) { break; }
                                if f == 1 && w == WIRE_LEN { let s, ok2 = read_len_slice(isl, ip); if ok2 { set_s64(item.key, s); } }
                                else if f == 2 && w == WIRE_LEN { let s, ok2 = read_len_slice(isl, ip); if ok2 { set_s64(item.val, s); } }
                                else if f == 4 && w == WIRE_LEN {
                                    let s, ok2 = read_len_slice(isl, ip);
                                    if ok2 {
                                        decode_user_info(s, uinfo);
                                        set_s128(item.user_id, uinfo.user_id[..]);
                                        set_s128(item.nickname, if uinfo.nickname.len > 0 { uinfo.nickname[..] } else { uinfo.user_id[..] });
                                    }
                                } else { if !skip_field(isl, ip, w) { break; } }
                            }
                            out.push(item);
                        }
                    } else { if !skip_field(msl, mp, mw) { break; } }
                }
            }
        } else { if !skip_field(raw, pos, wt) { break; } }
    }
}

root struct ReadDetailPb {
    read_count:   i32             = 0,
    member_count: i32             = 0,
    read_users:   UserInfoPb[>..] = [],
    unread_users: UserInfoPb[>..] = [],
}

fn decode_read_detail(raw: const u8[:], out: ReadDetailPb&) {
    out.read_count = 0; out.member_count = 0;
    out.read_users.clear(); out.unread_users.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.read_count = v as! i32; } }
        else if fnm == 2 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.member_count = v as! i32; } }
        else if (fnm == 3 || fnm == 4) && wt == WIRE_LEN {
            let isl, ok = read_len_slice(raw, pos);
            if ok {
                var ip: i64 = 0;
                while ip < isl.len {
                    var f: i32 = 0; var w: i32 = 0;
                    if !read_tag(isl, ip, f, w) { break; }
                    if f == 1 && w == WIRE_LEN {
                        let usl, uok = read_len_slice(isl, ip);
                        if uok {
                            var u = UserInfoPb { .. };
                            decode_user_info(usl, u);
                            if fnm == 3 { out.read_users.push(u); }
                            else { out.unread_users.push(u); }
                        }
                    } else { if !skip_field(isl, ip, w) { break; } }
                }
            }
        } else { if !skip_field(raw, pos, wt) { break; } }
    }
}

struct FavoriteMsgPb {
    msg:          DownMsgPb = DownMsgPb { .. },
    created_time: i64       = 0,
}

fn decode_favorite_msgs(raw: const u8[:], out: FavoriteMsgPb[>..]&) {
    out.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_LEN {
            let fsl, ok = read_len_slice(raw, pos);
            if ok {
                var item = FavoriteMsgPb { .. };
                var fp: i64 = 0;
                while fp < fsl.len {
                    var f: i32 = 0; var w: i32 = 0;
                    if !read_tag(fsl, fp, f, w) { break; }
                    if f == 1 && w == WIRE_LEN {
                        let dsl, dok = read_len_slice(fsl, fp);
                        if dok { decode_down_msg(dsl, item.msg); }
                    } else if f == 2 && w == WIRE_VARINT {
                        let v, vok = read_varint(fsl, fp);
                        if vok { item.created_time = v as! i64; }
                    } else { if !skip_field(fsl, fp, w) { break; } }
                }
                if item.msg.msg_id.len > 0 { out.push(item); }
            }
        } else { if !skip_field(raw, pos, wt) { break; } }
    }
}

fn decode_top_msg(raw: const u8[:], out: DownMsgPb&) -> bool {
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_LEN {
            let dsl, ok = read_len_slice(raw, pos);
            if ok && dsl.len > 0 {
                decode_down_msg(dsl, out);
                return out.msg_id.len > 0;
            }
        } else { if !skip_field(raw, pos, wt) { break; } }
    }
    return false;
}

struct ConverTagPb {
    tag:      u8[..64]  = "",
    tag_name: u8[..128] = "",
}

fn decode_conver_tags(raw: const u8[:], out: ConverTagPb[>..]&) {
    out.clear();
    var pos: i64 = 0;
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_LEN {
            let tsl, ok = read_len_slice(raw, pos);
            if ok {
                var item = ConverTagPb { .. };
                var tp: i64 = 0;
                while tp < tsl.len {
                    var f: i32 = 0; var w: i32 = 0;
                    if !read_tag(tsl, tp, f, w) { break; }
                    if f == 1 && w == WIRE_LEN { let s, sok = read_len_slice(tsl, tp); if sok { set_s64(item.tag, s); } }
                    else if f == 2 && w == WIRE_LEN { let s, sok = read_len_slice(tsl, tp); if sok { set_s128(item.tag_name, s); } }
                    else { if !skip_field(tsl, tp, w) { break; } }
                }
                if item.tag.len > 0 { out.push(item); }
            }
        } else { if !skip_field(raw, pos, wt) { break; } }
    }
}

struct RtcMemberPb {
    user_id:  u8[..128] = "",
    nickname: u8[..128] = "",
    state:    i32       = 0,
}

root struct RtcRoomPb {
    room_type: i32              = 0,
    room_id:   u8[..128]        = "",
    owner_id:  u8[..128]        = "",
    members:   RtcMemberPb[>..] = [],
}

fn decode_rtc_room(raw: const u8[:], out: RtcRoomPb&) {
    out.room_type = 0; out.room_id.clear(); out.owner_id.clear(); out.members.clear();
    var pos: i64 = 0;
    var uinfo = UserInfoPb { .. };
    while pos < raw.len {
        var fnm: i32 = 0; var wt: i32 = 0;
        if !read_tag(raw, pos, fnm, wt) { break; }
        if fnm == 1 && wt == WIRE_VARINT { let v, ok = read_varint(raw, pos); if ok { out.room_type = v as! i32; } }
        else if fnm == 2 && wt == WIRE_LEN { let s, ok = read_len_slice(raw, pos); if ok { set_s128(out.room_id, s); } }
        else if fnm == 3 && wt == WIRE_LEN {
            let s, ok = read_len_slice(raw, pos);
            if ok { decode_user_info(s, uinfo); set_s128(out.owner_id, uinfo.user_id[..]); }
        } else if fnm == 4 && wt == WIRE_LEN {
            let msl, ok = read_len_slice(raw, pos);
            if ok {
                var mem = RtcMemberPb { .. };
                var mp: i64 = 0;
                while mp < msl.len {
                    var f: i32 = 0; var w: i32 = 0;
                    if !read_tag(msl, mp, f, w) { break; }
                    if f == 1 && w == WIRE_LEN {
                        let usl, uok = read_len_slice(msl, mp);
                        if uok {
                            decode_user_info(usl, uinfo);
                            set_s128(mem.user_id, uinfo.user_id[..]);
                            set_s128(mem.nickname, if uinfo.nickname.len > 0 { uinfo.nickname[..] } else { uinfo.user_id[..] });
                        }
                    } else if f == 2 && w == WIRE_VARINT {
                        let v, vok = read_varint(msl, mp); if vok { mem.state = v as! i32; }
                    } else { if !skip_field(msl, mp, w) { break; } }
                }
                if mem.user_id.len > 0 { out.members.push(mem); }
            }
        } else { if !skip_field(raw, pos, wt) { break; } }
    }
}

// ---- Query Request Encoders ----

fn enc_qry_convers(count: i32, out: u8[>..]&) {
    out.clear();
    put_i32(out, 2, count);
}

fn enc_qry_hismsgs(target_id: const u8[:], ch_type: i32, start_time: i64, count: i32, out: u8[>..]&, before_seq: i64 = 0) {
    out.clear();
    put_bytes(out, 1, target_id);
    put_i32_always(out, 2, ch_type);
    put_i64(out, 3, start_time);
    put_i32(out, 4, count);
    // Exclusive cursor for older messages, including those sharing a millisecond.
    put_i64(out, 6, before_seq);
}

fn enc_search_history(target: const u8[:], channel: i32, before: i64, term: const u8[:], category: i64, count: i32, out: u8[>..]&) {
    enc_qry_hismsgs(target,channel,0,count,out,before);
    put_bytes(out,7,term);
    put_i64(out,8,category);
}

fn enc_conver_action(target_id: const u8[:], ch_type: i32, has_top: bool, is_top: bool, out: u8[>..]&) {
    out.clear();
    var c: u8[>..] = [];
    put_bytes(c, 2, target_id);
    put_i32_always(c, 3, ch_type);
    if has_top { put_i32_always(c, 9, if is_top { 1 } else { 0 }); }
    put_bytes(out, 1, c[..]);
}

// Optional revision fields are ignored by earlier gateways.
fn enc_remove_chat(target: const u8[:], channel: i32, latest: const u8[:], sort_time: i64, out: u8[>..]&) {
    var item: u8[>..] = [];
    put_bytes(item,2,target);
    put_i32_always(item,3,channel);
    if latest.len > 0 { put_bytes(item,100,latest); }
    else if sort_time > 0 { put_i64(item,101,sort_time); }
    out.clear();
    put_bytes(out,1,item[..]);
}

fn enc_mark_unread(target_id: const u8[:], ch_type: i32, out: u8[>..]&) {
    out.clear();
    var item: u8[>..] = [];
    put_bytes(item,2,target_id);
    put_i32_always(item,3,ch_type);
    put_i32_always(item,17,1);
    put_bytes(out,1,item[..]);
}

fn enc_undisturb(target_id: const u8[:], ch_type: i32, undisturb: bool, out: u8[>..]&) {
    out.clear();
    var item: u8[>..] = [];
    put_bytes(item, 1, target_id);
    put_i32_always(item, 2, ch_type);
    put_i32_always(item, 3, if undisturb { 1 } else { 0 });
    put_bytes(out, 2, item[..]);
}

fn enc_add_conver(target_id: const u8[:], ch_type: i32, out: u8[>..]&) {
    out.clear();
    put_bytes(out, 2, target_id);
    put_i32_always(out, 3, ch_type);
}

fn enc_clean_hismsg(target_id: const u8[:], ch_type: i32, out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, target_id);
    put_i32_always(out, 2, ch_type);
}

fn enc_recall_msg(msg_id: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 3, msg_id);
}

fn enc_modify_msg(msg_id: const u8[:], msg_type: const u8[:], msg_content: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 3, msg_id);
    put_bytes(out, 6, msg_content);
    put_bytes(out, 7, msg_type);
}

fn enc_del_msg(msg_id: const u8[:], out: u8[>..]&) {
    out.clear();
    var m: u8[>..] = [];
    put_bytes(m, 1, msg_id);
    put_bytes(out, 4, m[..]);
}

fn enc_del_msgs_nl(mids_nl: const u8[:], out: u8[>..]&) {
    out.clear();
    var pos: i64 = 0;
    var m: u8[>..] = [];
    while pos < mids_nl.len {
        let nl = find(mids_nl[pos..], "\n");
        let end = if nl < 0 { mids_nl.len } else { pos + nl };
        let mid = mids_nl[pos..end];
        if mid.len > 0 {
            m.clear();
            put_bytes(m, 1, mid);
            put_bytes(out, 4, m[..]);
        }
        if nl < 0 { break; }
        pos = end + 1;
    }
}

fn enc_qry_merged(parent_mid: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, parent_mid);
}

fn enc_mark_read_one(msg_id: const u8[:], out: u8[>..]&) {
    out.clear();
    var m: u8[>..] = [];
    put_bytes(m, 1, msg_id);
    put_bytes(out, 3, m[..]);
}

fn enc_qry_read_detail(target_id: const u8[:], ch_type: i32, msg_id: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, target_id);
    put_i32_always(out, 2, ch_type);
    put_bytes(out, 3, msg_id);
}

fn enc_msg_ext(msg_id: const u8[:], key: const u8[:], val: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 3, msg_id);
    var e: u8[>..] = [];
    put_bytes(e, 1, key);
    put_bytes(e, 2, val);
    put_bytes(out, 4, e[..]);
}

fn enc_qry_msg_exset_one(msg_id: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 3, msg_id);
}

fn enc_favorite_msg(msg_id: const u8[:], out: u8[>..]&) {
    out.clear();
    var item: u8[>..] = [];
    put_bytes(item, 4, msg_id);
    put_bytes(out, 1, item[..]);
}

fn enc_qry_favorites(limit: i32, out: u8[>..]&) {
    out.clear();
    put_i32(out, 1, limit);
}

fn enc_top_msg(target_id: const u8[:], ch_type: i32, msg_id: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, target_id);
    put_i32_always(out, 2, ch_type);
    put_bytes(out, 3, msg_id);
}

fn enc_typing(target_id: const u8[:], ch_type: i32, out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, target_id);
    put_i32_always(out, 2, ch_type);
}

fn enc_sync_msgs(sync_time: i64, out: u8[>..]&) {
    out.clear();
    put_i64(out, 1, sync_time);
}

fn enc_user_conver_tag(tag: const u8[:], tag_name: const u8[:], out: u8[>..]&) {
    out.clear();
    var t: u8[>..] = [];
    put_bytes(t, 1, tag);
    put_bytes(t, 2, tag_name);
    put_bytes(out, 1, t[..]);
}

fn enc_tag_conver(tag: const u8[:], tag_name: const u8[:], target_id: const u8[:], ch_type: i32, out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, tag);
    put_bytes(out, 2, tag_name);
    var c: u8[>..] = [];
    put_bytes(c, 1, target_id);
    put_i32_always(c, 2, ch_type);
    put_bytes(out, 11, c[..]);
}

fn enc_user_id_one(uid: const u8[:], out: u8[>..]&) {
    out.clear();
    put_bytes(out, 1, uid);
}

fn enc_rtc_req(room_type: i32, room_id: const u8[:], target_user: const u8[:], out: u8[>..]&) {
    out.clear();
    put_i32_always(out, 1, room_type);
    put_bytes(out, 2, room_id);
    put_bytes(out, 3, target_user);
}
