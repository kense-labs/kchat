//! Real-time RFC 6455 binary WebSocket client for pure-K `im-server` (`/im`).
//!
//! Runs on a dedicated background thread so the GPUI render loop never blocks on network I/O.

use crate::pb;
use async_channel::{Receiver, Sender};
use base64::{Engine as _, engine::general_purpose::STANDARD as B64};
use std::{
    collections::HashMap,
    io::{Read, Write},
    net::TcpStream,
    sync::{
        Arc,
        atomic::{AtomicBool, AtomicI32, Ordering},
        mpsc,
    },
    thread,
    time::{Duration, Instant},
};

#[allow(dead_code)]
#[derive(Clone, Debug)]
pub enum WsEvent {
    Connected {
        user_id: String,
        session: String,
    },
    Disconnected(String),
    IncomingMsg(Box<pb::DownMsgPb>),
    OnlineStatus {
        user_id: String,
        online: bool,
    },
    PublishAck {
        client_uid: String,
        code: i32,
        msg_id: String,
        msg_seq: i64,
        timestamp: i64,
    },
    QueryAck {
        tag: String,
        code: i32,
        data: Vec<u8>,
    },
}

#[derive(Debug)]
enum WsCmd {
    Publish {
        topic: String,
        target_id: String,
        msg_type: String,
        msg_content: String,
        flags: i32,
        client_uid: String,
    },
    Query {
        tag: String,
        topic: String,
        target_id: String,
        data: Vec<u8>,
    },
    Disconnect,
}

#[derive(Clone)]
pub struct WsHandle {
    tx: mpsc::Sender<WsCmd>,
    alive: Arc<AtomicBool>,
}

impl WsHandle {
    pub fn connect(
        ws_host_port: String,
        app_key: String,
        im_token: String,
        device_id: String,
    ) -> (Self, Receiver<WsEvent>) {
        let (ev_tx, ev_rx) = async_channel::unbounded();
        let (cmd_tx, cmd_rx) = mpsc::channel();
        let alive = Arc::new(AtomicBool::new(true));
        let alive_bg = alive.clone();

        thread::Builder::new()
            .name("kchat-ws".into())
            .spawn(move || {
                ws_loop(ws_host_port, app_key, im_token, device_id, cmd_rx, ev_tx, alive_bg);
            })
            .ok();

        (Self { tx: cmd_tx, alive }, ev_rx)
    }

    pub fn publish(
        &self,
        topic: impl Into<String>,
        target_id: impl Into<String>,
        msg_type: impl Into<String>,
        msg_content: impl Into<String>,
        flags: i32,
        client_uid: impl Into<String>,
    ) {
        let _ = self.tx.send(WsCmd::Publish {
            topic: topic.into(),
            target_id: target_id.into(),
            msg_type: msg_type.into(),
            msg_content: msg_content.into(),
            flags,
            client_uid: client_uid.into(),
        });
    }

    pub fn query(
        &self,
        tag: impl Into<String>,
        topic: impl Into<String>,
        target_id: impl Into<String>,
        data: Vec<u8>,
    ) {
        let _ = self.tx.send(WsCmd::Query {
            tag: tag.into(),
            topic: topic.into(),
            target_id: target_id.into(),
            data,
        });
    }

    pub fn disconnect(&self) {
        self.alive.store(false, Ordering::SeqCst);
        let _ = self.tx.send(WsCmd::Disconnect);
    }
}

fn strip_scheme(addr: &str) -> &str {
    addr.trim()
        .trim_start_matches("ws://")
        .trim_start_matches("wss://")
        .trim_start_matches("http://")
        .trim_start_matches("https://")
        .split('/')
        .next()
        .unwrap_or("127.0.0.1:9003")
}

fn ws_handshake(host_port: &str) -> Result<(TcpStream, Vec<u8>), String> {
    let mut stream = TcpStream::connect(host_port).map_err(|e| format!("TCP connect {host_port}: {e}"))?;
    stream.set_read_timeout(Some(Duration::from_secs(5))).ok();
    stream.set_write_timeout(Some(Duration::from_secs(5))).ok();

    let key_bytes: [u8; 16] = [
        0x4b, 0x43, 0x68, 0x61, 0x74, 0x2d, 0x4b, 0x55,
        0x49, 0x2d, 0x44, 0x65, 0x73, 0x6b, 0x30, 0x31,
    ];
    let key = B64.encode(key_bytes);
    let req = format!(
        "GET /im HTTP/1.1\r\nHost: {host_port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
    );
    stream.write_all(req.as_bytes()).map_err(|e| format!("WS upgrade write: {e}"))?;

    let mut resp = Vec::new();
    let mut tmp = [0u8; 2048];
    loop {
        let n = stream.read(&mut tmp).map_err(|e| format!("WS upgrade read: {e}"))?;
        if n == 0 {
            return Err("WS upgrade closed by server".into());
        }
        resp.extend_from_slice(&tmp[..n]);
        if let Some(idx) = resp.windows(4).position(|w| w == b"\r\n\r\n") {
            let hdr = String::from_utf8_lossy(&resp[..idx]);
            if !hdr.contains("101") {
                return Err(format!("WS upgrade rejected: {hdr}"));
            }
            let leftover = resp[idx + 4..].to_vec();
            return Ok((stream, leftover));
        }
        if resp.len() > 16384 {
            return Err("WS upgrade header too large".into());
        }
    }
}

fn write_ws_frame(stream: &mut TcpStream, opcode: u8, payload: &[u8], mask_seed: u32) -> Result<(), String> {
    let mut hdr = Vec::with_capacity(14 + payload.len());
    hdr.push(0x80 | (opcode & 0x0f));
    let n = payload.len();
    if n < 126 {
        hdr.push(0x80 | (n as u8));
    } else if n <= 65535 {
        hdr.push(0x80 | 126);
        hdr.extend_from_slice(&(n as u16).to_be_bytes());
    } else {
        hdr.push(0x80 | 127);
        hdr.extend_from_slice(&(n as u64).to_be_bytes());
    }
    let mask = mask_seed.wrapping_mul(2654435761).to_be_bytes();
    hdr.extend_from_slice(&mask);
    for (i, &b) in payload.iter().enumerate() {
        hdr.push(b ^ mask[i & 3]);
    }
    stream.write_all(&hdr).map_err(|e| format!("WS write: {e}"))
}

fn try_decode_frame(buf: &mut Vec<u8>) -> Option<(u8, Vec<u8>)> {
    if buf.len() < 2 {
        return None;
    }
    let opcode = buf[0] & 0x0f;
    let masked = (buf[1] & 0x80) != 0;
    let mut len = (buf[1] & 0x7f) as usize;
    let mut off = 2usize;
    if len == 126 {
        if buf.len() < off + 2 {
            return None;
        }
        len = u16::from_be_bytes([buf[off], buf[off + 1]]) as usize;
        off += 2;
    } else if len == 127 {
        if buf.len() < off + 8 {
            return None;
        }
        len = u64::from_be_bytes([
            buf[off],
            buf[off + 1],
            buf[off + 2],
            buf[off + 3],
            buf[off + 4],
            buf[off + 5],
            buf[off + 6],
            buf[off + 7],
        ]) as usize;
        off += 8;
    }
    let mask_len = if masked { 4 } else { 0 };
    if buf.len() < off + mask_len + len {
        return None;
    }
    let mut pay = buf[off + mask_len..off + mask_len + len].to_vec();
    if masked {
        let mask = &buf[off..off + 4];
        for (i, b) in pay.iter_mut().enumerate() {
            *b ^= mask[i & 3];
        }
    }
    buf.drain(..off + mask_len + len);
    Some((opcode, pay))
}

fn ws_loop(
    ws_host_port: String,
    app_key: String,
    im_token: String,
    device_id: String,
    cmd_rx: mpsc::Receiver<WsCmd>,
    ev_tx: Sender<WsEvent>,
    alive: Arc<AtomicBool>,
) {
    let host_port = strip_scheme(&ws_host_port).to_string();
    let obf: [u8; 8] = [0x13, 0x37, 0x55, 0xAA, 0x42, 0x99, 0xC1, 0x07];
    let seq_idx = AtomicI32::new(1);

    while alive.load(Ordering::SeqCst) {
        let (mut stream, mut rx_buf) = match ws_handshake(&host_port) {
            Ok(ok) => ok,
            Err(e) => {
                let _ = ev_tx.send_blocking(WsEvent::Disconnected(e));
                for _ in 0..20 {
                    if !alive.load(Ordering::SeqCst) {
                        return;
                    }
                    if matches!(cmd_rx.try_recv(), Ok(WsCmd::Disconnect)) {
                        return;
                    }
                    thread::sleep(Duration::from_millis(100));
                }
                continue;
            }
        };

        // Send Connect frame
        let conn_body = pb::encode_connect_body(&app_key, &im_token, &device_id);
        let wire = pb::encode_ws_msg(pb::CMD_CONNECT, pb::QOS_NO_ACK, &conn_body, &obf);
        if let Err(e) = write_ws_frame(&mut stream, 2, &wire, 1) {
            let _ = ev_tx.send_blocking(WsEvent::Disconnected(e));
            continue;
        }

        stream.set_read_timeout(Some(Duration::from_millis(25))).ok();
        let mut pending_queries: HashMap<i32, String> = HashMap::new();
        let mut pending_pubs: HashMap<i32, String> = HashMap::new();
        let mut last_ping = Instant::now();
        let mut mask_n: u32 = 2;
        let mut tmp = [0u8; 16384];
        let mut disconnected_reason = String::new();

        'session: while alive.load(Ordering::SeqCst) {
            // 1. Drain outbound commands
            while let Ok(cmd) = cmd_rx.try_recv() {
                mask_n = mask_n.wrapping_add(1);
                match cmd {
                    WsCmd::Disconnect => {
                        let disc = pb::encode_ws_msg(pb::CMD_DISCONNECT, pb::QOS_NO_ACK, &[], &obf);
                        let _ = write_ws_frame(&mut stream, 2, &disc, mask_n);
                        return;
                    }
                    WsCmd::Publish {
                        topic,
                        target_id,
                        msg_type,
                        msg_content,
                        flags,
                        client_uid,
                    } => {
                        let idx = seq_idx.fetch_add(1, Ordering::Relaxed);
                        pending_pubs.insert(idx, client_uid.clone());
                        let up = pb::encode_up_msg(&msg_type, &msg_content, flags, &client_uid);
                        let body = pb::encode_publish_body(idx, &topic, &target_id, &up);
                        let w = pb::encode_ws_msg(pb::CMD_PUBLISH, pb::QOS_NEED_ACK, &body, &obf);
                        if let Err(e) = write_ws_frame(&mut stream, 2, &w, mask_n) {
                            disconnected_reason = e;
                            break 'session;
                        }
                    }
                    WsCmd::Query {
                        tag,
                        topic,
                        target_id,
                        data,
                    } => {
                        let idx = seq_idx.fetch_add(1, Ordering::Relaxed);
                        pending_queries.insert(idx, tag);
                        let body = pb::encode_query_body(idx, &topic, &target_id, &data);
                        let w = pb::encode_ws_msg(pb::CMD_QUERY, pb::QOS_NEED_ACK, &body, &obf);
                        if let Err(e) = write_ws_frame(&mut stream, 2, &w, mask_n) {
                            disconnected_reason = e;
                            break 'session;
                        }
                    }
                }
            }

            // 2. Heartbeat ping every 20s
            if last_ping.elapsed() >= Duration::from_secs(20) {
                last_ping = Instant::now();
                mask_n = mask_n.wrapping_add(1);
                let ping = pb::encode_ws_msg(pb::CMD_PING, pb::QOS_NO_ACK, &[], &obf);
                if let Err(e) = write_ws_frame(&mut stream, 2, &ping, mask_n) {
                    disconnected_reason = e;
                    break 'session;
                }
            }

            // 3. Read incoming bytes (short timeout so commands stay ultra-responsive)
            match stream.read(&mut tmp) {
                Ok(0) => {
                    disconnected_reason = "server closed connection".into();
                    break 'session;
                }
                Ok(n) => rx_buf.extend_from_slice(&tmp[..n]),
                Err(e)
                    if matches!(
                        e.kind(),
                        std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
                    ) => {}
                Err(e) => {
                    disconnected_reason = format!("read error: {e}");
                    break 'session;
                }
            }

            // 4. Decode all complete frames
            while let Some((op, pay)) = try_decode_frame(&mut rx_buf) {
                match op {
                    8 => {
                        disconnected_reason = "WS close frame".into();
                        break 'session;
                    }
                    9 => {
                        mask_n = mask_n.wrapping_add(1);
                        let _ = write_ws_frame(&mut stream, 10, &pay, mask_n);
                    }
                    1 | 2 => {
                        let Some(frame) = pb::decode_ws_msg(&pay, &obf) else {
                            continue;
                        };
                        match frame.cmd {
                            pb::CMD_CONNECT_ACK => {
                                if let Some(ack) = pb::decode_connect_ack(&frame.body) {
                                    if ack.code == 0 {
                                        let _ = ev_tx.send_blocking(WsEvent::Connected {
                                            user_id: ack.user_id,
                                            session: ack.session,
                                        });
                                    } else {
                                        disconnected_reason =
                                            format!("connect rejected (code {}: {})", ack.code, ack.ext);
                                        break 'session;
                                    }
                                }
                            }
                            pb::CMD_PUBLISH_ACK => {
                                if let Some(ack) = pb::decode_publish_ack(&frame.body) {
                                    let cuid = if !ack.client_uid.is_empty() {
                                        ack.client_uid
                                    } else {
                                        pending_pubs.remove(&ack.index).unwrap_or_default()
                                    };
                                    let _ = ev_tx.send_blocking(WsEvent::PublishAck {
                                        client_uid: cuid,
                                        code: ack.code,
                                        msg_id: ack.msg_id,
                                        msg_seq: ack.msg_seq,
                                        timestamp: ack.timestamp,
                                    });
                                }
                            }
                            pb::CMD_PUBLISH => {
                                if let Some(spub) = pb::decode_publish_body(&frame.body) {
                                    let down = pb::decode_down_msg(&spub.data);
                                    if down.msg_type == "jg:online" {
                                        let online = down.msg_content.contains("true");
                                        let _ = ev_tx.send_blocking(WsEvent::OnlineStatus {
                                            user_id: down.sender_id,
                                            online,
                                        });
                                    } else if !down.msg_id.is_empty() {
                                        let _ = ev_tx.send_blocking(WsEvent::IncomingMsg(Box::new(down)));
                                    }
                                }
                            }
                            pb::CMD_QUERY_ACK => {
                                if let Some(qack) = pb::decode_query_ack(&frame.body)
                                    && let Some(tag) = pending_queries.remove(&qack.index) {
                                        let _ = ev_tx.send_blocking(WsEvent::QueryAck {
                                            tag,
                                            code: qack.code,
                                            data: qack.data,
                                        });
                                    }
                            }
                            pb::CMD_DISCONNECT => {
                                disconnected_reason = "kicked or disconnected by server".into();
                                break 'session;
                            }
                            _ => {}
                        }
                    }
                    _ => {}
                }
            }
        }

        let _ = ev_tx.send_blocking(WsEvent::Disconnected(disconnected_reason));
        for _ in 0..20 {
            if !alive.load(Ordering::SeqCst) {
                return;
            }
            if matches!(cmd_rx.try_recv(), Ok(WsCmd::Disconnect)) {
                return;
            }
            thread::sleep(Duration::from_millis(100));
        }
    }
}
