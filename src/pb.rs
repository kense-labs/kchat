//! Pure-Rust Protobuf3 wire codec and JuggleIM binary WebSocket protocol.
//!
//! Wire-compatible with `im-server/src/pb.k` and `im-server/src/ws_hub.k`.

pub const PROTO_ID: &str = "jug9le1m";

pub const CMD_CONNECT: i32 = 0;
pub const CMD_CONNECT_ACK: i32 = 1;
pub const CMD_DISCONNECT: i32 = 2;
pub const CMD_PUBLISH: i32 = 3;
pub const CMD_PUBLISH_ACK: i32 = 4;
pub const CMD_QUERY: i32 = 5;
pub const CMD_QUERY_ACK: i32 = 6;
pub const CMD_PING: i32 = 8;
pub const CMD_PONG: i32 = 9;

pub const QOS_NO_ACK: i32 = 0;
pub const QOS_NEED_ACK: i32 = 1;

pub const WIRE_VARINT: u32 = 0;
pub const WIRE_64BIT: u32 = 1;
pub const WIRE_LEN: u32 = 2;
pub const WIRE_32BIT: u32 = 5;

pub fn put_varint(out: &mut Vec<u8>, mut v: u64) {
    while v >= 0x80 {
        out.push(((v & 0x7f) | 0x80) as u8);
        v >>= 7;
    }
    out.push((v & 0x7f) as u8);
}

pub fn put_tag(out: &mut Vec<u8>, field_num: u32, wire_type: u32) {
    put_varint(out, ((field_num as u64) << 3) | (wire_type as u64));
}

pub fn put_i64(out: &mut Vec<u8>, field_num: u32, val: i64) {
    if val == 0 {
        return;
    }
    put_tag(out, field_num, WIRE_VARINT);
    put_varint(out, val as u64);
}

pub fn put_i32(out: &mut Vec<u8>, field_num: u32, val: i32) {
    if val == 0 {
        return;
    }
    put_tag(out, field_num, WIRE_VARINT);
    put_varint(out, val as u64);
}

pub fn put_i32_always(out: &mut Vec<u8>, field_num: u32, val: i32) {
    put_tag(out, field_num, WIRE_VARINT);
    put_varint(out, val as u64);
}

pub fn put_bytes(out: &mut Vec<u8>, field_num: u32, data: &[u8]) {
    if data.is_empty() {
        return;
    }
    put_tag(out, field_num, WIRE_LEN);
    put_varint(out, data.len() as u64);
    out.extend_from_slice(data);
}

pub fn put_str(out: &mut Vec<u8>, field_num: u32, s: &str) {
    put_bytes(out, field_num, s.as_bytes());
}

pub fn read_varint(buf: &[u8], pos: &mut usize) -> Option<u64> {
    let mut res: u64 = 0;
    let mut shift: u32 = 0;
    while *pos < buf.len() && shift < 64 {
        let b = buf[*pos];
        *pos += 1;
        res |= ((b & 0x7f) as u64) << shift;
        if (b & 0x80) == 0 {
            return Some(res);
        }
        shift += 7;
    }
    None
}

pub fn read_tag(buf: &[u8], pos: &mut usize) -> Option<(u32, u32)> {
    if *pos >= buf.len() {
        return None;
    }
    let v = read_varint(buf, pos)?;
    let fnum = (v >> 3) as u32;
    let wtype = (v & 7) as u32;
    if fnum == 0 {
        return None;
    }
    Some((fnum, wtype))
}

pub fn read_len_slice<'a>(buf: &'a [u8], pos: &mut usize) -> Option<&'a [u8]> {
    let len = read_varint(buf, pos)? as usize;
    let end = pos.checked_add(len)?;
    if end > buf.len() {
        return None;
    }
    let sl = &buf[*pos..end];
    *pos = end;
    Some(sl)
}

pub fn skip_field(buf: &[u8], pos: &mut usize, wire_type: u32) -> bool {
    match wire_type {
        WIRE_VARINT => read_varint(buf, pos).is_some(),
        WIRE_64BIT => {
            if pos.checked_add(8).is_some_and(|e| e <= buf.len()) {
                *pos += 8;
                true
            } else {
                false
            }
        }
        WIRE_LEN => read_len_slice(buf, pos).is_some(),
        WIRE_32BIT
            if pos.checked_add(4).is_some_and(|e| e <= buf.len()) => {
                *pos += 4;
                true
            }
        _ => false,
    }
}

pub fn apply_obf(obf: &[u8; 8], data: &mut [u8]) {
    for (i, b) in data.iter_mut().enumerate() {
        *b ^= obf[i & 7];
    }
}

/// Encode an `ImWebsocketMsg` envelope with JuggleIM 8-byte XOR payload obfuscation.
pub fn encode_ws_msg(cmd: i32, qos: i32, body: &[u8], obf: &[u8; 8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(body.len() + 16);
    put_i32(&mut out, 1, 1);
    put_i32(&mut out, 2, cmd);
    put_i32(&mut out, 3, qos);
    if cmd == CMD_PING || cmd == CMD_PONG {
        return out;
    }
    if !body.is_empty() {
        let mut enc = body.to_vec();
        apply_obf(obf, &mut enc);
        put_bytes(&mut out, 4, &enc);
    }
    out
}

#[derive(Clone, Debug, Default)]
pub struct WsFrame {
    pub cmd: i32,
    pub qos: i32,
    pub body: Vec<u8>,
}

pub fn decode_ws_msg(raw: &[u8], obf: &[u8; 8]) -> Option<WsFrame> {
    let mut frame = WsFrame::default();
    let mut pos = 0;
    while pos < raw.len() {
        let (fnum, wt) = read_tag(raw, &mut pos)?;
        match (fnum, wt) {
            (2, WIRE_VARINT) => frame.cmd = read_varint(raw, &mut pos)? as i32,
            (3, WIRE_VARINT) => frame.qos = read_varint(raw, &mut pos)? as i32,
            (4, WIRE_LEN) => {
                let mut enc = read_len_slice(raw, &mut pos)?.to_vec();
                apply_obf(obf, &mut enc);
                frame.body = enc;
            }
            (11..=18, WIRE_LEN) => {
                frame.body = read_len_slice(raw, &mut pos)?.to_vec();
            }
            _ => {
                if !skip_field(raw, &mut pos, wt) {
                    return None;
                }
            }
        }
    }
    Some(frame)
}

pub fn encode_connect_body(app_key: &str, token: &str, device_id: &str) -> Vec<u8> {
    let mut b = Vec::new();
    put_str(&mut b, 1, PROTO_ID);
    put_str(&mut b, 2, "kchat-0.1.0");
    put_str(&mut b, 3, app_key);
    put_str(&mut b, 4, token);
    put_str(&mut b, 5, device_id);
    put_str(&mut b, 6, "Desktop");
    b
}

#[derive(Clone, Debug, Default)]
pub struct ConnectAck {
    pub code: i32,
    pub user_id: String,
    pub session: String,
    pub timestamp: i64,
    pub ext: String,
}

pub fn decode_connect_ack(raw: &[u8]) -> Option<ConnectAck> {
    let mut ack = ConnectAck::default();
    let mut pos = 0;
    while pos < raw.len() {
        let (fnum, wt) = read_tag(raw, &mut pos)?;
        match (fnum, wt) {
            (1, WIRE_VARINT) => ack.code = read_varint(raw, &mut pos)? as i32,
            (2, WIRE_LEN) => ack.user_id = String::from_utf8_lossy(read_len_slice(raw, &mut pos)?).into_owned(),
            (3, WIRE_LEN) => ack.session = String::from_utf8_lossy(read_len_slice(raw, &mut pos)?).into_owned(),
            (4, WIRE_VARINT) => ack.timestamp = read_varint(raw, &mut pos)? as i64,
            (5, WIRE_LEN) => ack.ext = String::from_utf8_lossy(read_len_slice(raw, &mut pos)?).into_owned(),
            _ => {
                if !skip_field(raw, &mut pos, wt) {
                    return None;
                }
            }
        }
    }
    Some(ack)
}

pub fn encode_publish_body(index: i32, topic: &str, target_id: &str, data: &[u8]) -> Vec<u8> {
    let mut b = Vec::new();
    put_i32(&mut b, 1, index);
    put_str(&mut b, 2, topic);
    put_str(&mut b, 3, target_id);
    put_bytes(&mut b, 5, data);
    b
}

pub fn encode_up_msg(msg_type: &str, msg_content: &str, flags: i32, client_uid: &str) -> Vec<u8> {
    let mut b = Vec::new();
    put_str(&mut b, 1, msg_type);
    put_str(&mut b, 2, msg_content);
    put_i32(&mut b, 3, flags);
    put_str(&mut b, 4, client_uid);
    b
}

#[derive(Clone, Debug, Default)]
pub struct PublishBody {
    pub index: i32,
    pub topic: String,
    pub target_id: String,
    pub timestamp: i64,
    pub data: Vec<u8>,
}

pub fn decode_publish_body(raw: &[u8]) -> Option<PublishBody> {
    let mut p = PublishBody::default();
    let mut pos = 0;
    while pos < raw.len() {
        let (fnum, wt) = read_tag(raw, &mut pos)?;
        match (fnum, wt) {
            (1, WIRE_VARINT) => p.index = read_varint(raw, &mut pos)? as i32,
            (2, WIRE_LEN) => p.topic = String::from_utf8_lossy(read_len_slice(raw, &mut pos)?).into_owned(),
            (3, WIRE_LEN) => p.target_id = String::from_utf8_lossy(read_len_slice(raw, &mut pos)?).into_owned(),
            (4, WIRE_VARINT) => p.timestamp = read_varint(raw, &mut pos)? as i64,
            (5, WIRE_LEN) => p.data = read_len_slice(raw, &mut pos)?.to_vec(),
            _ => {
                if !skip_field(raw, &mut pos, wt) {
                    return None;
                }
            }
        }
    }
    Some(p)
}

#[derive(Clone, Debug, Default)]
pub struct PublishAck {
    pub index: i32,
    pub code: i32,
    pub msg_id: String,
    pub timestamp: i64,
    pub msg_seq: i64,
    pub member_count: i32,
    pub client_uid: String,
}

pub fn decode_publish_ack(raw: &[u8]) -> Option<PublishAck> {
    let mut a = PublishAck::default();
    let mut pos = 0;
    while pos < raw.len() {
        let (fnum, wt) = read_tag(raw, &mut pos)?;
        match (fnum, wt) {
            (1, WIRE_VARINT) => a.index = read_varint(raw, &mut pos)? as i32,
            (2, WIRE_VARINT) => a.code = read_varint(raw, &mut pos)? as i32,
            (3, WIRE_LEN) => a.msg_id = String::from_utf8_lossy(read_len_slice(raw, &mut pos)?).into_owned(),
            (4, WIRE_VARINT) => a.timestamp = read_varint(raw, &mut pos)? as i64,
            (5, WIRE_VARINT) => a.msg_seq = read_varint(raw, &mut pos)? as i64,
            (6, WIRE_VARINT) => a.member_count = read_varint(raw, &mut pos)? as i32,
            (7, WIRE_LEN) => a.client_uid = String::from_utf8_lossy(read_len_slice(raw, &mut pos)?).into_owned(),
            _ => {
                if !skip_field(raw, &mut pos, wt) {
                    return None;
                }
            }
        }
    }
    Some(a)
}

pub fn encode_query_body(index: i32, topic: &str, target_id: &str, data: &[u8]) -> Vec<u8> {
    let mut b = Vec::new();
    put_i32(&mut b, 1, index);
    put_str(&mut b, 2, topic);
    put_str(&mut b, 3, target_id);
    put_bytes(&mut b, 5, data);
    b
}

#[derive(Clone, Debug, Default)]
pub struct QueryAck {
    pub index: i32,
    pub code: i32,
    pub timestamp: i64,
    pub data: Vec<u8>,
}

pub fn decode_query_ack(raw: &[u8]) -> Option<QueryAck> {
    let mut q = QueryAck::default();
    let mut pos = 0;
    while pos < raw.len() {
        let (fnum, wt) = read_tag(raw, &mut pos)?;
        match (fnum, wt) {
            (1, WIRE_VARINT) => q.index = read_varint(raw, &mut pos)? as i32,
            (2, WIRE_VARINT) => q.code = read_varint(raw, &mut pos)? as i32,
            (3, WIRE_VARINT) => q.timestamp = read_varint(raw, &mut pos)? as i64,
            (4, WIRE_LEN) => q.data = read_len_slice(raw, &mut pos)?.to_vec(),
            _ => {
                if !skip_field(raw, &mut pos, wt) {
                    return None;
                }
            }
        }
    }
    Some(q)
}

#[derive(Clone, Debug, Default)]
pub struct UserInfoPb {
    pub user_id: String,
    pub nickname: String,
    pub portrait: String,
}

pub fn decode_user_info(raw: &[u8]) -> UserInfoPb {
    let mut u = UserInfoPb::default();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        match (fnum, wt) {
            (1, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { u.user_id = String::from_utf8_lossy(s).into_owned(); },
            (2, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { u.nickname = String::from_utf8_lossy(s).into_owned(); },
            (3, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { u.portrait = String::from_utf8_lossy(s).into_owned(); },
            _ => { if !skip_field(raw, &mut pos, wt) { break; } }
        }
    }
    u
}

#[derive(Clone, Debug, Default)]
pub struct GroupInfoPb {
    pub group_id: String,
    pub group_name: String,
    pub portrait: String,
    pub is_mute: i32,
    pub member_count: i32,
}

pub fn decode_group_info(raw: &[u8]) -> GroupInfoPb {
    let mut g = GroupInfoPb::default();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        match (fnum, wt) {
            (1, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { g.group_id = String::from_utf8_lossy(s).into_owned(); },
            (2, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { g.group_name = String::from_utf8_lossy(s).into_owned(); },
            (3, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { g.portrait = String::from_utf8_lossy(s).into_owned(); },
            (4, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { g.is_mute = v as i32; },
            (8, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { g.member_count = v as i32; },
            _ => { if !skip_field(raw, &mut pos, wt) { break; } }
        }
    }
    g
}

#[derive(Clone, Debug, Default)]
pub struct DownMsgPb {
    pub target_id: String,
    pub channel_type: i32,
    pub msg_type: String,
    pub sender_id: String,
    pub msg_id: String,
    pub msg_seq: i64,
    pub msg_content: String,
    pub msg_time: i64,
    pub flags: i32,
    pub is_send: bool,
    pub client_uid: String,
    pub is_read: bool,
    pub member_count: i32,
    pub read_count: i32,
    pub sender_info: Option<UserInfoPb>,
    pub target_user: Option<UserInfoPb>,
    pub group_info: Option<GroupInfoPb>,
}

pub fn decode_down_msg(raw: &[u8]) -> DownMsgPb {
    let mut m = DownMsgPb::default();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        match (fnum, wt) {
            (1, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { m.target_id = String::from_utf8_lossy(s).into_owned(); },
            (2, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { m.channel_type = v as i32; },
            (3, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { m.msg_type = String::from_utf8_lossy(s).into_owned(); },
            (4, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { m.sender_id = String::from_utf8_lossy(s).into_owned(); },
            (5, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { m.msg_id = String::from_utf8_lossy(s).into_owned(); },
            (6, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { m.msg_seq = v as i64; },
            (7, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { m.msg_content = String::from_utf8_lossy(s).into_owned(); },
            (8, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { m.msg_time = v as i64; },
            (9, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { m.flags = v as i32; },
            (10, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { m.is_send = v != 0; },
            (12, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { m.client_uid = String::from_utf8_lossy(s).into_owned(); },
            (15, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { m.is_read = v != 0; },
            (17, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { m.target_user = Some(decode_user_info(s)); },
            (18, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { m.group_info = Some(decode_group_info(s)); },
            (21, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { m.member_count = v as i32; },
            (22, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { m.read_count = v as i32; },
            (38, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { m.sender_info = Some(decode_user_info(s)); },
            _ => { if !skip_field(raw, &mut pos, wt) { break; } }
        }
    }
    m
}

pub fn decode_down_msgs_list(raw: &[u8]) -> Vec<DownMsgPb> {
    let mut out = Vec::new();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        if fnum == 1 && wt == WIRE_LEN {
            if let Some(s) = read_len_slice(raw, &mut pos) {
                out.push(decode_down_msg(s));
            }
        } else if !skip_field(raw, &mut pos, wt) {
            break;
        }
    }
    out
}

#[derive(Clone, Debug, Default)]
pub struct ConversationPb {
    pub target_id: String,
    pub channel_type: i32,
    pub sort_time: i64,
    pub unread_count: i64,
    pub latest_msg: Option<DownMsgPb>,
    pub is_top: bool,
    pub undisturb: bool,
    pub unread_tag: bool,
    pub target_user: Option<UserInfoPb>,
    pub group_info: Option<GroupInfoPb>,
}

pub fn decode_conversation(raw: &[u8]) -> ConversationPb {
    let mut c = ConversationPb::default();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        match (fnum, wt) {
            (2, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { c.target_id = String::from_utf8_lossy(s).into_owned(); },
            (3, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { c.channel_type = v as i32; },
            (4, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { c.sort_time = v as i64; },
            (5, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { c.unread_count = v as i64; },
            (6, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { c.latest_msg = Some(decode_down_msg(s)); },
            (9, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { c.is_top = v != 0; },
            (11, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { c.undisturb = v != 0; },
            (12, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { c.target_user = Some(decode_user_info(s)); },
            (13, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { c.group_info = Some(decode_group_info(s)); },
            (17, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { c.unread_tag = v != 0; },
            _ => { if !skip_field(raw, &mut pos, wt) { break; } }
        }
    }
    c
}

pub fn decode_conversations_list(raw: &[u8]) -> Vec<ConversationPb> {
    let mut out = Vec::new();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        if fnum == 1 && wt == WIRE_LEN {
            if let Some(s) = read_len_slice(raw, &mut pos) {
                out.push(decode_conversation(s));
            }
        } else if !skip_field(raw, &mut pos, wt) {
            break;
        }
    }
    out
}

#[derive(Clone, Debug, Default)]
pub struct MsgExtItemPb {
    pub key: String,
    pub value: String,
    pub user: UserInfoPb,
}

pub fn decode_msg_exset_resp(raw: &[u8]) -> Vec<(String, Vec<MsgExtItemPb>)> {
    let mut out = Vec::new();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        if fnum == 1 && wt == WIRE_LEN {
            if let Some(entry) = read_len_slice(raw, &mut pos) {
                let mut mid = String::new();
                let mut items = Vec::new();
                let mut ep = 0;
                while ep < entry.len() {
                    let Some((ef, ew)) = read_tag(entry, &mut ep) else { break };
                    if ef == 1 && ew == WIRE_LEN {
                        if let Some(s) = read_len_slice(entry, &mut ep) {
                            mid = String::from_utf8_lossy(s).into_owned();
                        }
                    } else if ef == 2 && ew == WIRE_LEN {
                        if let Some(isl) = read_len_slice(entry, &mut ep) {
                            let mut item = MsgExtItemPb::default();
                            let mut ip = 0;
                            while ip < isl.len() {
                                let Some((f, w)) = read_tag(isl, &mut ip) else { break };
                                match (f, w) {
                                    (1, WIRE_LEN) => if let Some(s) = read_len_slice(isl, &mut ip) { item.key = String::from_utf8_lossy(s).into_owned(); },
                                    (2, WIRE_LEN) => if let Some(s) = read_len_slice(isl, &mut ip) { item.value = String::from_utf8_lossy(s).into_owned(); },
                                    (4, WIRE_LEN) => if let Some(s) = read_len_slice(isl, &mut ip) { item.user = decode_user_info(s); },
                                    _ => { if !skip_field(isl, &mut ip, w) { break; } }
                                }
                            }
                            items.push(item);
                        }
                    } else if !skip_field(entry, &mut ep, ew) {
                        break;
                    }
                }
                if !mid.is_empty() {
                    out.push((mid, items));
                }
            }
        } else if !skip_field(raw, &mut pos, wt) {
            break;
        }
    }
    out
}

#[derive(Clone, Debug, Default)]
pub struct ReadDetailPb {
    pub read_count: i32,
    pub member_count: i32,
    pub read_users: Vec<UserInfoPb>,
    pub unread_users: Vec<UserInfoPb>,
}

pub fn decode_read_detail(raw: &[u8]) -> ReadDetailPb {
    let mut rd = ReadDetailPb::default();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        match (fnum, wt) {
            (1, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { rd.read_count = v as i32; },
            (2, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { rd.member_count = v as i32; },
            (3, WIRE_LEN) | (4, WIRE_LEN) => {
                if let Some(isl) = read_len_slice(raw, &mut pos) {
                    let mut ip = 0;
                    while ip < isl.len() {
                        let Some((f, w)) = read_tag(isl, &mut ip) else { break };
                        if f == 1 && w == WIRE_LEN {
                            if let Some(usl) = read_len_slice(isl, &mut ip) {
                                let u = decode_user_info(usl);
                                if fnum == 3 { rd.read_users.push(u); } else { rd.unread_users.push(u); }
                            }
                        } else if !skip_field(isl, &mut ip, w) {
                            break;
                        }
                    }
                }
            }
            _ => { if !skip_field(raw, &mut pos, wt) { break; } }
        }
    }
    rd
}

#[derive(Clone, Debug, Default)]
pub struct FavoriteMsgPb {
    pub msg: DownMsgPb,
    pub created_time: i64,
}

pub fn decode_favorite_msgs(raw: &[u8]) -> Vec<FavoriteMsgPb> {
    let mut out = Vec::new();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        if fnum == 1 && wt == WIRE_LEN {
            if let Some(isl) = read_len_slice(raw, &mut pos) {
                let mut fav = FavoriteMsgPb::default();
                let mut ip = 0;
                while ip < isl.len() {
                    let Some((f, w)) = read_tag(isl, &mut ip) else { break };
                    match (f, w) {
                        (1, WIRE_LEN) => if let Some(s) = read_len_slice(isl, &mut ip) { fav.msg = decode_down_msg(s); },
                        (2, WIRE_VARINT) => if let Some(v) = read_varint(isl, &mut ip) { fav.created_time = v as i64; },
                        _ => { if !skip_field(isl, &mut ip, w) { break; } }
                    }
                }
                if !fav.msg.msg_id.is_empty() {
                    out.push(fav);
                }
            }
        } else if !skip_field(raw, &mut pos, wt) {
            break;
        }
    }
    out
}

pub fn decode_top_msg(raw: &[u8]) -> Option<DownMsgPb> {
    let mut pos = 0;
    while pos < raw.len() {
        let (fnum, wt) = read_tag(raw, &mut pos)?;
        if fnum == 1 && wt == WIRE_LEN {
            let s = read_len_slice(raw, &mut pos)?;
            let m = decode_down_msg(s);
            if !m.msg_id.is_empty() {
                return Some(m);
            }
        } else if !skip_field(raw, &mut pos, wt) {
            break;
        }
    }
    None
}

#[derive(Clone, Debug, Default)]
pub struct ConverTagPb {
    pub tag: String,
    pub tag_name: String,
}

pub fn decode_conver_tags(raw: &[u8]) -> Vec<ConverTagPb> {
    let mut out = Vec::new();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        if fnum == 1 && wt == WIRE_LEN {
            if let Some(tsl) = read_len_slice(raw, &mut pos) {
                let mut t = ConverTagPb::default();
                let mut tp = 0;
                while tp < tsl.len() {
                    let Some((f, w)) = read_tag(tsl, &mut tp) else { break };
                    match (f, w) {
                        (1, WIRE_LEN) => if let Some(s) = read_len_slice(tsl, &mut tp) { t.tag = String::from_utf8_lossy(s).into_owned(); },
                        (2, WIRE_LEN) => if let Some(s) = read_len_slice(tsl, &mut tp) { t.tag_name = String::from_utf8_lossy(s).into_owned(); },
                        _ => { if !skip_field(tsl, &mut tp, w) { break; } }
                    }
                }
                if !t.tag.is_empty() {
                    out.push(t);
                }
            }
        } else if !skip_field(raw, &mut pos, wt) {
            break;
        }
    }
    out
}

#[derive(Clone, Debug, Default)]
pub struct RtcMemberPb {
    pub user: UserInfoPb,
    pub state: i32, // 1=INVITED, 2=JOINED
}

#[derive(Clone, Debug, Default)]
pub struct RtcRoomPb {
    pub room_type: i32,
    pub room_id: String,
    pub owner: UserInfoPb,
    pub members: Vec<RtcMemberPb>,
}

pub fn decode_rtc_room(raw: &[u8]) -> RtcRoomPb {
    let mut r = RtcRoomPb::default();
    let mut pos = 0;
    while pos < raw.len() {
        let Some((fnum, wt)) = read_tag(raw, &mut pos) else { break };
        match (fnum, wt) {
            (1, WIRE_VARINT) => if let Some(v) = read_varint(raw, &mut pos) { r.room_type = v as i32; },
            (2, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { r.room_id = String::from_utf8_lossy(s).into_owned(); },
            (3, WIRE_LEN) => if let Some(s) = read_len_slice(raw, &mut pos) { r.owner = decode_user_info(s); },
            (4, WIRE_LEN) => if let Some(msl) = read_len_slice(raw, &mut pos) {
                let mut m = RtcMemberPb::default();
                let mut mp = 0;
                while mp < msl.len() {
                    let Some((f, w)) = read_tag(msl, &mut mp) else { break };
                    match (f, w) {
                        (1, WIRE_LEN) => if let Some(s) = read_len_slice(msl, &mut mp) { m.user = decode_user_info(s); },
                        (2, WIRE_VARINT) => if let Some(v) = read_varint(msl, &mut mp) { m.state = v as i32; },
                        _ => { if !skip_field(msl, &mut mp, w) { break; } }
                    }
                }
                r.members.push(m);
            },
            _ => { if !skip_field(raw, &mut pos, wt) { break; } }
        }
    }
    r
}

// ---- Query Request Encoders ----

pub fn enc_qry_convers(count: i32) -> Vec<u8> {
    let mut b = Vec::new();
    put_i32(&mut b, 2, count);
    b
}

pub fn enc_qry_hismsgs(target_id: &str, ch_type: i32, start_time: i64, count: i32) -> Vec<u8> {
    let mut b = Vec::new();
    put_str(&mut b, 1, target_id);
    put_i32(&mut b, 2, ch_type);
    put_i64(&mut b, 3, start_time);
    put_i32(&mut b, 4, count);
    b
}

pub fn enc_conver_action(target_id: &str, ch_type: i32, is_top: Option<bool>, unread_tag: Option<bool>) -> Vec<u8> {
    let mut c = Vec::new();
    put_str(&mut c, 2, target_id);
    put_i32(&mut c, 3, ch_type);
    if let Some(t) = is_top {
        put_i32_always(&mut c, 9, i32::from(t));
    }
    if let Some(u) = unread_tag {
        put_i32_always(&mut c, 17, i32::from(u));
    }
    let mut b = Vec::new();
    put_bytes(&mut b, 1, &c);
    b
}

pub fn enc_undisturb(target_id: &str, ch_type: i32, undisturb: bool) -> Vec<u8> {
    let mut item = Vec::new();
    put_str(&mut item, 1, target_id);
    put_i32(&mut item, 2, ch_type);
    put_i32_always(&mut item, 3, i32::from(undisturb));
    let mut b = Vec::new();
    put_bytes(&mut b, 2, &item);
    b
}

pub fn enc_add_conver(target_id: &str, ch_type: i32) -> Vec<u8> {
    let mut b = Vec::new();
    put_str(&mut b, 2, target_id);
    put_i32(&mut b, 3, ch_type);
    b
}

pub fn enc_clean_hismsg(target_id: &str, ch_type: i32) -> Vec<u8> {
    let mut b = Vec::new();
    put_str(&mut b, 1, target_id);
    put_i32(&mut b, 2, ch_type);
    b
}

pub fn enc_recall_msg(msg_id: &str) -> Vec<u8> {
    let mut b = Vec::new();
    put_str(&mut b, 3, msg_id);
    b
}

pub fn enc_modify_msg(msg_id: &str, msg_type: &str, msg_content: &str) -> Vec<u8> {
    let mut b = Vec::new();
    put_str(&mut b, 3, msg_id);
    put_str(&mut b, 6, msg_content);
    put_str(&mut b, 7, msg_type);
    b
}

pub fn enc_del_msg(msg_id: &str) -> Vec<u8> {
    let mut m = Vec::new();
    put_str(&mut m, 1, msg_id);
    let mut b = Vec::new();
    put_bytes(&mut b, 4, &m);
    b
}

pub fn enc_mark_read(msg_ids: &[String]) -> Vec<u8> {
    let mut b = Vec::new();
    for mid in msg_ids {
        let mut m = Vec::new();
        put_str(&mut m, 1, mid);
        put_bytes(&mut b, 3, &m);
    }
    b
}

pub fn enc_qry_read_detail(target_id: &str, ch_type: i32, msg_id: &str) -> Vec<u8> {
    let mut b = Vec::new();
    put_str(&mut b, 1, target_id);
    put_i32(&mut b, 2, ch_type);
    put_str(&mut b, 3, msg_id);
    b
}

pub fn enc_msg_ext(msg_id: &str, key: &str, val: &str) -> Vec<u8> {
    let mut e = Vec::new();
    put_str(&mut e, 1, key);
    put_str(&mut e, 2, val);
    let mut b = Vec::new();
    put_str(&mut b, 3, msg_id);
    put_bytes(&mut b, 4, &e);
    b
}

pub fn enc_qry_msg_exset(msg_ids: &[String]) -> Vec<u8> {
    let mut b = Vec::new();
    for mid in msg_ids {
        put_str(&mut b, 3, mid);
    }
    b
}

pub fn enc_favorite_msg(msg_id: &str) -> Vec<u8> {
    let mut item = Vec::new();
    put_str(&mut item, 4, msg_id);
    let mut b = Vec::new();
    put_bytes(&mut b, 1, &item);
    b
}

pub fn enc_top_msg(target_id: &str, ch_type: i32, msg_id: &str) -> Vec<u8> {
    let mut b = Vec::new();
    put_str(&mut b, 1, target_id);
    put_i32(&mut b, 2, ch_type);
    put_str(&mut b, 3, msg_id);
    b
}

pub fn enc_user_conver_tag(tag: &str, tag_name: &str) -> Vec<u8> {
    let mut t = Vec::new();
    put_str(&mut t, 1, tag);
    put_str(&mut t, 2, tag_name);
    let mut b = Vec::new();
    put_bytes(&mut b, 1, &t);
    b
}

pub fn enc_tag_conver(tag: &str, tag_name: &str, target_id: &str, ch_type: i32) -> Vec<u8> {
    let mut c = Vec::new();
    put_str(&mut c, 1, target_id);
    put_i32(&mut c, 2, ch_type);
    let mut b = Vec::new();
    put_str(&mut b, 1, tag);
    put_str(&mut b, 2, tag_name);
    put_bytes(&mut b, 11, &c);
    b
}

pub fn enc_user_ids(uids: &[String]) -> Vec<u8> {
    let mut b = Vec::new();
    for u in uids {
        put_str(&mut b, 1, u);
    }
    b
}

pub fn enc_rtc_req(room_type: i32, room_id: &str, target_user: &str) -> Vec<u8> {
    let mut b = Vec::new();
    put_i32(&mut b, 1, room_type);
    put_str(&mut b, 2, room_id);
    put_str(&mut b, 3, target_user);
    b
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ws_frame_xor_roundtrip() {
        let obf = [0x13, 0x37, 0x55, 0xAA, 0x42, 0x99, 0xC1, 0x07];
        let body = encode_connect_body("appkey", "tok123", "dev1");
        let wire = encode_ws_msg(CMD_CONNECT, QOS_NO_ACK, &body, &obf);
        let decoded = decode_ws_msg(&wire, &obf).expect("decode frame");
        assert_eq!(decoded.cmd, CMD_CONNECT);
        assert_eq!(decoded.body, body);
    }

    #[test]
    fn varint_edges() {
        let mut buf = Vec::new();
        for &v in &[0u64, 1, 127, 128, 16384, u64::MAX] {
            put_varint(&mut buf, v);
        }
        let mut pos = 0;
        for &v in &[0u64, 1, 127, 128, 16384, u64::MAX] {
            assert_eq!(read_varint(&buf, &mut pos), Some(v));
        }
        assert_eq!(pos, buf.len());
    }
}
