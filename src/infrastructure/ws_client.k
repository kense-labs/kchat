// KChat Client Infrastructure Layer: Pure-K RFC 6455 Binary WebSocket Client targeting kfik (`/kchat/ws`).
// Supports non-blocking polling from the GUI frame loop or blocking waits in E2E tests.

namespace ws_client;

import std;
import net;
import tls;
import channel;
import sync;
import base64;
import time;
import json;
import src.domain.protocol;
import src.domain.json_codec;
import src.domain.message;
import src.domain.outbox;
import src.domain.retry;

const EV_CONTACTS:       i32 = 9;
const EV_GROUP_UPDATE:   i32 = 10;
const EV_MSG_META:       i32 = 11;
const EV_TYPING:         i32 = 12;
const EV_CONV_SYNC:      i32 = 13;
const EV_TEXT_TIMEOUT:   i32 = 14;
const EV_CONNECTED:      i32 = 1;
const EV_DISCONNECTED:  i32 = 2;
const EV_INCOMING_MSG:  i32 = 3;
const EV_ONLINE_STATUS: i32 = 4;
const EV_PUBLISH_ACK:   i32 = 5;
const EV_READ_RECEIPTS: i32 = 8;
const EV_MESSAGE_UPDATE: i32 = 7;
const EV_QUERY_ACK:     i32 = 6;
const HEARTBEAT_INTERVAL_MS: i64 = 20000;
const HEARTBEAT_TIMEOUT_MS:  i64 = 10000;

struct WsEvent {
    kind:       i32           = 0,
    code:       i32           = 0,
    user_id:    u8[..128]     = "",
    session:    u8[..128]     = "",
    reason:     u8[..256]     = "",
    online:     bool          = false,
    client_uid: u8[..128]     = "",
    msg_id:     u8[..128]     = "",
    msg_seq:    i64           = 0,
    timestamp:  i64           = 0,
    tag:        u8[..128]     = "",
    data_start: i64           = 0,
    data_end:   i64           = 0,
    down_msg:   protocol::DownMsgPb = protocol::DownMsgPb { .. },
}

struct PendingTag {
    index: i32       = 0,
    value: u8[..128] = "",
    ack_deadline_ms: i64 = 0,
}

fn ws_set128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 128 { 128 } else { src.len };
    dst.append(src[..n]);
}

fn ws_set256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 256 { 256 } else { src.len };
    dst.append(src[..n]);
}

// The worker only opens a transport. A login, logout or manual reconnect
// invalidates it before any account credentials can be sent.
struct Upgrade {
    socket:   i64         = -1,
    tls_conn: tls::Conn   = tls::Conn { .. },
    is_tls:   bool        = false,
    tail:     u8[..2048]  = "",
    err:      u8[..256]   = "",
}

root struct WsClient {
    dial_reply: channel::Channel<Upgrade> = channel::Channel<Upgrade> { id: 0 },
    dial_thread: i64 = -1,
    dial_current: bool = false,
    last_dial_err: u8[..256] = "",
    sock:           i64              = -1,
    tls_conn:       tls::Conn        = tls::Conn { .. },
    is_tls:         bool             = false,
    use_tls:        bool             = false,
    connected:      bool             = false,
    handshaken:     bool             = false,
    host:           u8[>..]          = [],
    port:           i32              = 9000,
    app_key:        u8[>..]          = [],
    kchat_token:       u8[>..]          = [],
    device_id:      u8[>..]          = [],
    obf:            u8[8]            = [0x4b, 0x43, 0x48, 0x41, 0x54, 0x2d, 0x4b, 0x31],
    next_idx:       i32              = 1,
    mask_seed:      u32              = 0x12345678,
    last_ping_ms:      i64              = 0,
    last_ping_sent_ms: i64              = 0,
    last_rtt_ms:       i32              = 0,
    // The UI frame loop owns both buffers. Never resize tx_active
    // while TLS may require a retry with the identical buffer and length.
    nonblocking_tx: bool = false,
    tx_active: u8[>..] = [],
    tx_next: u8[>..] = [],
    tx_offset: i64 = 0,
    tx_progress_ms: i64 = 0,
    tx_ping: bool = false,
    last_retry_ms:     i64              = 0,
    // Query bytes live until the next poll. Events carry offsets, never pointers into a growing buffer.
    replies:        u8[>..]          = [],
    rx_buf:         u8[>..]          = [],
    pending_pub:    PendingTag[>..]  = [],
    pending_qry:    PendingTag[>..]  = [],
}

// On focus return, advance the next ping without replacing an outstanding
// pong deadline or bypassing queued frames. Ignore rapid focus changes.
fn resume_probe_due(connected: bool, pending: bool, now: i64, last: i64) -> bool
    ensures idle: !result || (connected && !pending)
    ensures interval: result == (connected && !pending && last >= 0 && now >= last && now - last >= 5000)
{
    return connected && !pending && last >= 0 && now >= last && now - last >= 5000;
}

fn probe_on_resume(c: WsClient&, now: i64) {
    if resume_probe_due(c.connected, c.last_ping_sent_ms != 0 || c.tx_ping, now, c.last_ping_ms) {
        c.last_ping_ms = now - HEARTBEAT_INTERVAL_MS;
    }
}

fn reply_data(c: const WsClient&, ev: const WsEvent&) -> const u8[:] {
    return c.replies[ev.data_start..ev.data_end];
}

fn now_ms() -> i64 {
    return time::wall_ns() / 1000000;
}

fn mono_ms() -> i64 {
    return time::monotonic_ns() / 1000000;
}

fn heartbeat_expired(now: i64, sent: i64) -> bool
    requires non_negative_clock: now >= 0 && sent >= 0
    ensures exact_timeout: result == (sent > 0 && now >= sent && now - sent >= HEARTBEAT_TIMEOUT_MS)
{
    return sent > 0 && now >= sent && now - sent >= HEARTBEAT_TIMEOUT_MS;
}

// The navigator can fall back to the HTTP/HTTPS gateway URL. Bare legacy hosts use :9000.
fn gateway_port(explicit_port: i64, plain_url: bool, tls_url: bool = false) -> i32
    ensures valid_port: result >= 1 && result <= 65535
    ensures explicit: explicit_port < 1 || explicit_port > 65535 || result == explicit_port
    ensures fallback_tls: (explicit_port >= 1 && explicit_port <= 65535) || !tls_url || result == 443
    ensures fallback_plain: (explicit_port >= 1 && explicit_port <= 65535) || tls_url || !plain_url || result == 80
    ensures fallback_bare: (explicit_port >= 1 && explicit_port <= 65535) || tls_url || plain_url || result == 9000
{
    if explicit_port > 0 && explicit_port <= 65535 { return explicit_port as! i32; }
    if tls_url { return 443; }
    return if plain_url { 80 } else { 9000 };
}

fn parse_endpoint(raw: const u8[:], host_out: u8[>..]&, port_out: i32&, tls_out: bool&) {
    host_out.clear();
    var s = trim(raw);
    let plain_url = starts_with(s, "ws://") || starts_with(s, "http://");
    let tls_url = starts_with(s, "wss://") || starts_with(s, "https://");
    var explicit_port: i64 = 0;
    if starts_with(s, "ws://") { s = s[5..]; }
    else if starts_with(s, "wss://") { s = s[6..]; }
    else if starts_with(s, "http://") { s = s[7..]; }
    else if starts_with(s, "https://") { s = s[8..]; }
    let sl = find(s, "/");
    if sl >= 0 { s = s[..sl]; }
    let col = rfind(s, ":");
    if col > 0 {
        host_out.append(s[..col]);
        let pv, ok = parse_int(s[col + 1..]);
        if ok { explicit_port = pv; }
    } else if s.len > 0 {
        host_out.append(s);
    } else {
        host_out.append("127.0.0.1");
    }
    port_out = gateway_port(explicit_port, plain_url, tls_url);
    tls_out = tls_url;
}

fn parse_host_port(raw: const u8[:], host_out: u8[>..]&, port_out: i32&) {
    var unused_tls = false;
    parse_endpoint(raw, host_out, port_out, unused_tls);
}

fn close_upgrade(u: Upgrade&) {
    if u.is_tls {
        tls::conn_close(u.tls_conn, true);
        u.is_tls = false;
    }
    if u.socket > 0 {
        net::close(u.socket);
        u.socket = -1;
    }
}

fn transport_write_all(sock: i64, is_tls: bool, tc: tls::Conn, data: const u8[:], timeout_ms: i32 = 4000) -> bool {
    if sock <= 0 { return false; }
    if !is_tls { return net::write_all(sock, data); }
    let deadline = mono_ms() + timeout_ms;
    var off: i64 = 0;
    while off < data.len {
        let n = tls::write_some(tc, data[off..]);
        if n > 0 { off += n; continue; }
        if n == -1 { return false; }
        let rem = deadline - mono_ms();
        if rem <= 0 { return false; }
        let need_ev: i32 = if n == -2 { 1 } else { 2 };
        let pr = net::poll_multi(sock, need_ev, 0, 0, rem as! i32);
        if pr <= 0 { return false; }
    }
    return true;
}

fn transport_read_chunk(sock: i64, is_tls: bool, tc: tls::Conn, out: u8[>..]&, max: i64, timeout_ms: i32) -> i64 {
    if !is_tls { return net::read(sock, out, max); }
    let deadline = mono_ms() + timeout_ms;
    loop {
        if tls::pending(tc) > 0 {
            let n = tls::read_some(tc, out, max);
            if n >= 0 { return n; }
            if n == -1 { return -1; }
        }
        let n = tls::read_some(tc, out, max);
        if n >= 0 { return n; }
        if n == -1 { return -1; }
        let rem = deadline - mono_ms();
        if rem <= 0 { return -1; }
        let need_ev: i32 = if n == -3 { 2 } else { 1 };
        let pr = net::poll_multi(sock, need_ev, 0, 0, rem as! i32);
        if pr <= 0 { return -1; }
    }
}

const TX_LIMIT: i64 = 4194304;

fn tx_fits(used: i64, incoming: i64) -> bool
    requires valid_sizes: used >= 0 && incoming >= 0
    ensures capacity: result == (used <= TX_LIMIT && incoming <= TX_LIMIT - used)
{
    return used <= TX_LIMIT && incoming <= TX_LIMIT - used;
}

// One nonblocking syscall per attempt. A slow peer must not hold the UI
// thread or allow unbounded growth. Fail via the normal disconnect path.
fn flush_tx(c: WsClient&) -> bool {
    if c.tx_active.len == 0 {
        if c.tx_next.len == 0 { return true; }
        c.tx_active.append(c.tx_next[..]);
        c.tx_next.clear();
    }
    let pending = c.tx_active[c.tx_offset..];
    let n = if c.is_tls { tls::write_some(c.tls_conn, pending) } else { net::write_some(c.sock, pending) };
    let now = mono_ms();
    if (!c.is_tls && n == 0) || (c.is_tls && (n == -2 || n == -3)) {
        return !heartbeat_expired(now, c.tx_progress_ms);
    }
    if n <= 0 || n > pending.len { return false; }
    c.tx_progress_ms = now;
    c.tx_offset += n;
    if c.tx_offset == c.tx_active.len {
        c.tx_active.clear();
        c.tx_offset = 0;
        if c.tx_ping {
            c.tx_ping = false;
            c.last_ping_ms = now;
            c.last_ping_sent_ms = now;
        }
    }
    return true;
}

fn write_ws_frame(c: WsClient&, opcode: u8, payload: const u8[:]) -> bool {
    if c.sock <= 0 { return false; }
    c.mask_seed = ((c.mask_seed as u64) + 1) as! u32;
    let seed = c.mask_seed;
    var hdr: u8[>..] = [];
    hdr.push(0x80 | (opcode & 0x0f));
    let n = payload.len;
    if n < 126 {
        hdr.push((0x80 | (n as! u8)));
    } else if n <= 65535 {
        hdr.push(0x80 | 126);
        hdr.push(((n >> 8) & 0xff) as! u8);
        hdr.push((n & 0xff) as! u8);
    } else {
        hdr.push(0x80 | 127);
        let u = n as! u64;
        for shift in 8 {
            let s = (7 - shift) * 8;
            hdr.push(((u >> (s as u64)) & 0xff) as! u8);
        }
    }
    let m32 = (((seed as u64) * 2654435761) & 0xffffffff) as! u32;
    var mask: u8[4] = [
        ((m32 >> 24) & 0xff) as! u8,
        ((m32 >> 16) & 0xff) as! u8,
        ((m32 >> 8) & 0xff) as! u8,
        (m32 & 0xff) as! u8,
    ];
    for j in 4 { hdr.push(mask[j]); }
    for i in payload.len {
        hdr.push(payload[i] ^ mask[i & 3]);
    }
    if !c.nonblocking_tx { return transport_write_all(c.sock, c.is_tls, c.tls_conn, hdr[..]); }
    let used = c.tx_active.len - c.tx_offset + c.tx_next.len;
    if !tx_fits(used, hdr.len) { return false; }
    c.tx_next.append(hdr[..]);
    if used > 0 { return true; }
    c.tx_progress_ms = mono_ms();
    return flush_tx(c);
}

fn find_header_end(buf: const u8[:]) -> i64 {
    if buf.len < 4 { return -1; }
    for i in (buf.len - 3) {
        if buf[i] == '\r' && buf[i + 1] == '\n' && buf[i + 2] == '\r' && buf[i + 3] == '\n' {
            return i;
        }
    }
    return -1;
}

fn disconnect(c: WsClient&) {
    c.dial_current = false;
    if c.is_tls {
        tls::conn_close(c.tls_conn, false);
        c.is_tls = false;
    }
    if c.sock > 0 {
        net::close(c.sock);
        c.sock = -1;
    }
    c.tx_active.clear();
    c.tx_next.clear();
    c.tx_offset = 0;
    c.tx_progress_ms = 0;
    c.tx_ping = false;
    c.connected = false;
    c.handshaken = false;
    c.rx_buf.clear();
    c.pending_pub.clear();
    c.pending_qry.clear();
    c.last_ping_sent_ms = 0;
    c.last_rtt_ms = 0;
}

fn prepare_connection(c: WsClient&, ws_addr: const u8[:], app_key: const u8[:], kchat_token: const u8[:], device_id: const u8[:]) {
    disconnect(c);
    c.last_dial_err.clear();
    parse_endpoint(ws_addr, c.host, c.port, c.use_tls);
    c.app_key.clear(); c.app_key.append(app_key);
    c.kchat_token.clear(); c.kchat_token.append(kchat_token);
    c.device_id.clear(); c.device_id.append(device_id);
    c.next_idx = 1;
    c.last_retry_ms = mono_ms();
}

fn upgrade_transport(host: const u8[:], port: i32, use_tls: bool, result: Upgrade&, err: u8[>..]&) -> bool {
    let sock = net::connect_tcp(host, port, 4000);
    if sock <= 0 {
        err.append("TCP connect failed to ");
        err.append(host);
        err.push(':');
        format(err, port);
        return false;
    }
    if !net::set_timeout(sock, 4000, 4000) {
        net::close(sock);
        err.append("WS timeout setup failed");
        return false;
    }

    var tc = tls::Conn { .. };
    if use_tls {
        tc = tls::client_open(sock, host, "", "", "", true);
        if !tls::conn_valid(tc) {
            net::close(sock);
            err.append("WSS TLS init failed");
            return false;
        }
        let hr = tls::handshake(tc, 4000, 0, 0);
        if hr != 1 {
            var terr: u8[>..] = [];
            tls::last_error(tc, terr);
            tls::conn_close(tc, true);
            net::close(sock);
            err.append("WSS TLS handshake failed");
            if terr.len > 0 {
                err.append(": ");
                err.append(terr[..]);
            }
            return false;
        }
    }

    let key_raw: u8[16] = [
        0x4b, 0x43, 0x68, 0x61, 0x74, 0x2d, 0x4b, 0x55,
        0x49, 0x2d, 0x44, 0x65, 0x73, 0x6b, 0x30, 0x32,
    ];
    var key_b64: u8[>..] = [];
    base64::encode(key_b64, key_raw[..]);

    var req: u8[>..] = [];
    req.append("GET /kchat/ws HTTP/1.1\r\nHost: ");
    req.append(host);
    if (!use_tls && port != 80) || (use_tls && port != 443) {
        req.push(':');
        format(req, port);
    }
    req.append("\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: ");
    req.append(key_b64[..]);
    req.append("\r\nSec-WebSocket-Version: 13\r\n\r\n");

    if !transport_write_all(sock, use_tls, tc, req[..], 4000) {
        if use_tls { tls::conn_close(tc, true); }
        net::close(sock);
        err.append("WS upgrade write failed");
        return false;
    }

    var hdr_buf: u8[>..] = [];
    var hdr_end: i64 = -1;
    let started = mono_ms();
    while hdr_end < 0 {
        let elapsed = mono_ms() - started;
        if elapsed >= 4000 {
            if use_tls { tls::conn_close(tc, true); }
            net::close(sock);
            err.append("WS upgrade timed out");
            return false;
        }
        let n = transport_read_chunk(sock, use_tls, tc, hdr_buf, 2048, (4000 - elapsed) as! i32);
        if n <= 0 {
            if use_tls { tls::conn_close(tc, true); }
            net::close(sock);
            err.append("WS upgrade closed by server");
            return false;
        }
        hdr_end = find_header_end(hdr_buf[..]);
        if hdr_buf.len > 16384 {
            if use_tls { tls::conn_close(tc, true); }
            net::close(sock);
            err.append("WS upgrade response too large");
            return false;
        }
    }
    if find(hdr_buf[..hdr_end], "101") < 0 {
        if use_tls { tls::conn_close(tc, true); }
        net::close(sock);
        err.append("WS upgrade rejected (no 101)");
        return false;
    }

    result.socket = sock;
    result.tls_conn = tc;
    result.is_tls = use_tls;
    // Only the final read can contain bytes beyond the header terminator.
    if hdr_end + 4 < hdr_buf.len { result.tail.append(hdr_buf[hdr_end + 4..]); }
    return true;
}

thread_fn upgrade_worker(address: u8[..256], port: i32, use_tls: bool, reply: channel::Channel<Upgrade>) {
    var result = Upgrade { .. };
    var err: u8[>..] = [];
    if !upgrade_transport(address[..], port, use_tls, result, err) {
        ws_set256(result.err, err[..]);
    }
    if channel::try_send<Upgrade>(reply, result) <= 0 { close_upgrade(result); }
    channel::close<Upgrade>(reply);
}

fn begin_reconnect(c: WsClient&, addr: const u8[:], app: const u8[:], token: const u8[:], device: const u8[:]) -> bool {
    if c.dial_thread >= 0 || c.connected || c.handshaken || addr.len > 256 || token.len == 0 { return false; }
    prepare_connection(c, addr, app, token, device);
    var host: u8[..256] = [];
    if c.host.len > 256 { return false; }
    host.append(c.host[..]);
    c.dial_reply = channel::open<Upgrade>(1);
    if c.dial_reply.id == 0 { return false; }
    let tid = thread_spawn(upgrade_worker, host, c.port, c.use_tls, c.dial_reply);
    c.dial_thread = tid;
    c.dial_current = true;
    return true;
}

fn may_adopt_upgrade(current: bool, active: bool, socket: i64) -> bool
    ensures valid_session: result == (current && active && socket > 0)
{
    return current && active && socket > 0;
}

// 0 pending or cancelled, 1 adopted, -1 failed. Join only after the worker
// publishes its result, or when explicitly draining it on application exit.
fn poll_reconnect(c: WsClient&, active: bool, stopping: bool = false) -> i32 {
    if c.dial_thread < 0 { return 0; }
    if stopping { thread_wait(c.dial_thread); }
    var answer, status = channel::try_recv<Upgrade>(c.dial_reply);
    if status == 0 && !stopping { return 0; }
    if !stopping { thread_wait(c.dial_thread); }
    channel::release<Upgrade>(c.dial_reply);
    c.dial_thread = -1;
    let current = c.dial_current;
    c.dial_current = false;
    if status <= 0 || !may_adopt_upgrade(current, active && !stopping, answer.socket) {
        if status > 0 { close_upgrade(answer); }
        if current && active && !stopping {
            if answer.err.len > 0 { ws_set256(c.last_dial_err, answer.err[..]); }
            else { ws_set256(c.last_dial_err, "WS upgrade failed"); }
            return -1;
        }
        return 0;
    }
    var err: u8[>..] = [];
    if start_session(c, answer, err) { return 1; }
    ws_set256(c.last_dial_err, err[..]);
    return -1;
}

fn connect(c: WsClient&, ws_addr: const u8[:], app_key: const u8[:], kchat_token: const u8[:], device_id: const u8[:], err: u8[>..]&) -> bool {
    err.clear();
    // A blocking connect must never race an asynchronous retry worker.  The
    // worker owns its reply channel until poll_reconnect drains it.  Returning
    // here keeps that ownership explicit and lets the caller continue through
    // the normal retry state machine.
    if c.dial_thread >= 0 {
        err.append("WS reconnect already in progress");
        return false;
    }
    prepare_connection(c, ws_addr, app_key, kchat_token, device_id);
    var result = Upgrade { .. };
    if !upgrade_transport(c.host[..], c.port, c.use_tls, result, err) {
        ws_set256(c.last_dial_err, err[..]);
        return false;
    }
    if !start_session(c, result, err) {
        ws_set256(c.last_dial_err, err[..]);
        return false;
    }
    return true;
}

fn start_session(c: WsClient&, answer: const Upgrade&, err: u8[>..]&) -> bool {
    c.sock = answer.socket;
    c.tls_conn = answer.tls_conn;
    c.is_tls = answer.is_tls;
    c.rx_buf.clear();
    c.rx_buf.append(answer.tail[..]);
    c.last_ping_ms = mono_ms();

    // Send KChat CMD_CONNECT with 8-byte XOR obfuscation.
    var conn_pb: u8[>..] = [];
    protocol::encode_connect_body(c.app_key[..], c.kchat_token[..], c.device_id[..], conn_pb);
    var frame_pb: u8[>..] = [];
    protocol::encode_ws_msg(protocol::CMD_CONNECT, protocol::QOS_NEED_ACK, conn_pb[..], true, c.obf, frame_pb);
    if !write_ws_frame(c, 2, frame_pb[..]) {
        disconnect(c);
        err.append("WS connect frame send failed");
        return false;
    }
    c.handshaken = true;
    return true;
}

fn take_pending(list: PendingTag[>..]&, idx: i32, out: u8[>..]&) -> bool {
    out.clear();
    for i in list.len {
        if list[i].index == idx {
            out.append(list[i].value[..]);
            // Swap-remove
            let last = list.len - 1;
            if i != last { list[i] = list[last]; }
            list.resize(last, PendingTag { .. });
            return true;
        }
    }
    return false;
}

// The application consumes timeouts after polling, so a reply available
// on the deadline wins. Keep query and attachment correlation unchanged.
fn expire_text_acks(c: WsClient&, now_ms: i64, events: WsEvent[>..]&) {
    var keep: i64 = 0;
    for i in c.pending_pub.len {
        let tag = c.pending_pub[i];
        if outbox::ack_expired(tag.ack_deadline_ms, now_ms) {
            events.push(WsEvent { kind: EV_TEXT_TIMEOUT, client_uid: tag.value, .. });
            continue;
        }
        if keep != i { c.pending_pub[keep] = tag; }
        keep += 1;
    }
    if keep < c.pending_pub.len { c.pending_pub.resize(keep, PendingTag { .. }); }
}

fn retire_text_attempt(c: WsClient&, uid: const u8[:]) {
    for i in c.pending_pub.len {
        if c.pending_pub[i].ack_deadline_ms == 0 || c.pending_pub[i].value[..] != uid { continue; }
        let last = c.pending_pub.len - 1;
        if i != last { c.pending_pub[i] = c.pending_pub[last]; }
        c.pending_pub.resize(last, PendingTag { .. });
        return;
    }
}

fn publish(c: WsClient&, topic: const u8[:], target_id: const u8[:], msg_type: const u8[:],
           msg_content: const u8[:], flags: i32, client_uid: const u8[:]) -> bool {
    if c.sock <= 0 || !c.handshaken { return false; }
    let idx = c.next_idx;
    c.next_idx += 1;
    var pt = PendingTag { index: idx, .. };
    ws_set128(pt.value, client_uid);

    var up: u8[>..] = [];
    protocol::encode_up_msg(msg_type, msg_content, flags, client_uid, up);
    var body: u8[>..] = [];
    protocol::encode_publish_body(idx, topic, target_id, now_ms(), up[..], body);
    var frame: u8[>..] = [];
    protocol::encode_ws_msg(protocol::CMD_PUBLISH, protocol::QOS_NEED_ACK, body[..], true, c.obf, frame);
    if !write_ws_frame(c, 2, frame[..]) {
        disconnect(c);
        return false;
    }
    if msg_type == message::MSG_TEXT && client_uid.len > 0 {
        pt.ack_deadline_ms = retry::after_ms(mono_ms(), outbox::ACK_TIMEOUT_MS);
    }
    c.pending_pub.push(pt);
    return true;
}

fn query(c: WsClient&, tag: const u8[:], topic: const u8[:], target_id: const u8[:], data: const u8[:]) -> bool {
    if c.sock <= 0 || !c.handshaken { return false; }
    let idx = c.next_idx;
    c.next_idx += 1;
    var pt = PendingTag { index: idx, .. };
    ws_set128(pt.value, tag);

    var body: u8[>..] = [];
    protocol::encode_query_body(idx, topic, target_id, now_ms(), data, body);
    var frame: u8[>..] = [];
    protocol::encode_ws_msg(protocol::CMD_QUERY, protocol::QOS_NEED_ACK, body[..], true, c.obf, frame);
    if !write_ws_frame(c, 2, frame[..]) {
        disconnect(c);
        return false;
    }
    c.pending_qry.push(pt);
    return true;
}

fn try_decode_frame(buf: const u8[:], consumed: i64&, opcode_out: u8&, payload_out: u8[>..]&) -> bool {
    payload_out.clear();
    if buf.len < 2 { return false; }
    let b0 = buf[0];
    let b1 = buf[1];
    let opcode = b0 & 0x0f;
    let masked = (b1 & 0x80) != 0;
    var plen: i64 = b1 & 0x7f;
    var off: i64 = 2;
    if plen == 126 {
        if buf.len < 4 { return false; }
        plen = ((buf[2] as i64) << 8) | buf[3];
        off = 4;
    } else if plen == 127 {
        if buf.len < 10 { return false; }
        plen = 0;
        for i in 8 { plen = (plen << 8) | buf[2 + i]; }
        off = 10;
    }
    var mask: u8[4] = [0; 4];
    if masked {
        if buf.len < off + 4 { return false; }
        for i in 4 { mask[i] = buf[off + i]; }
        off += 4;
    }
    if plen < 0 || plen > buf.len - off { return false; }
    if masked {
        for i in plen { payload_out.push(buf[off + i] ^ mask[i & 3]); }
    } else if plen > 0 {
        payload_out.append(buf[off..off + plen]);
    }
    consumed += off + plen;
    opcode_out = opcode;
    return true;
}

fn dispatch_im_frame(c: WsClient&, raw: const u8[:], events: WsEvent[>..]&) {
    var wf = protocol::WsFrame { .. };
    if !protocol::decode_ws_msg(raw, true, c.obf, wf) { return; }

    if wf.cmd == protocol::CMD_CONNECT_ACK {
        var ack = protocol::ConnectAck { .. };
        if protocol::decode_connect_ack(wf.body[..], ack) {
            if ack.code == 0 {
                c.connected = true;
                var ev = WsEvent { kind: EV_CONNECTED, code: 0, .. };
                ws_set128(ev.user_id, ack.user_id[..]);
                ws_set128(ev.session, ack.session[..]);
                events.push(ev);
            } else {
                var ev = WsEvent { kind: EV_DISCONNECTED, code: ack.code, .. };
                var rs: u8[>..] = [];
                rs.append("connect_ack error ");
                format(rs, ack.code);
                ws_set256(ev.reason, rs[..]);
                events.push(ev);
                disconnect(c);
            }
        }
    } else if wf.cmd == protocol::CMD_PUBLISH_ACK {
        var ack = protocol::PublishAck { .. };
        if protocol::decode_publish_ack(wf.body[..], ack) {
            var ev = WsEvent {
                kind: EV_PUBLISH_ACK,
                code: ack.code,
                msg_seq: ack.msg_seq,
                timestamp: ack.timestamp,
                ..
            };
            ws_set128(ev.msg_id, ack.msg_id[..]);
            var cuid: u8[>..] = [];
            let current = take_pending(c.pending_pub, ack.index, cuid);
            if !outbox::accept_ack(current, ack.code, ack.msg_id.len > 0, ack.client_msg_id.len > 0) { return; }
            if current && cuid.len > 0 {
                ws_set128(ev.client_uid, cuid[..]);
            } else {
                ws_set128(ev.client_uid, ack.client_msg_id[..]);
                if !current { retire_text_attempt(c, ev.client_uid[..]); }
            }
            events.push(ev);
        }
    } else if wf.cmd == protocol::CMD_QUERY_ACK {
        var ack = protocol::QueryAck { .. };
        if protocol::decode_query_ack(wf.body[..], ack) {
            var ev = WsEvent {
                kind: EV_QUERY_ACK,
                code: ack.code,
                timestamp: ack.timestamp,
                ..
            };
            var tag_tmp: u8[>..] = [];
            let _ = take_pending(c.pending_qry, ack.index, tag_tmp);
            ws_set128(ev.tag, tag_tmp[..]);
            ev.data_start = c.replies.len;
            c.replies.append(ack.data[..]);
            ev.data_end = c.replies.len;
            events.push(ev);
        }
    } else if wf.cmd == protocol::CMD_PUBLISH {
        var pub_b = protocol::PublishBody { .. };
        if protocol::decode_publish_body(wf.body[..], pub_b) {
            if pub_b.topic[..] == "contacts_changed" {
                events.push(WsEvent { kind: EV_CONTACTS, .. });
                return;
            }
            if pub_b.topic[..] == "group_changed" || pub_b.topic[..] == "msg_meta" || pub_b.topic[..] == "typing" || pub_b.topic[..] == "conv_sync" {
                let kind = if pub_b.topic[..] == "group_changed" { EV_GROUP_UPDATE }
                           else if pub_b.topic[..] == "msg_meta" { EV_MSG_META }
                           else if pub_b.topic[..] == "conv_sync" { EV_CONV_SYNC }
                           else { EV_TYPING };
                var ev = WsEvent { kind: kind, .. };
                ev.data_start = c.replies.len;
                c.replies.append(pub_b.data[..]);
                ev.data_end = c.replies.len;
                events.push(ev);
                return;
            }
            if pub_b.topic[..] == "read_receipts" {
                var receipt = WsEvent { kind: EV_READ_RECEIPTS, .. };
                receipt.data_start = c.replies.len;
                c.replies.append(pub_b.data[..]);
                receipt.data_end = c.replies.len;
                events.push(receipt);
                return;
            }
            var dm = protocol::DownMsgPb { .. };
            protocol::decode_down_msg(pub_b.data[..], dm);
            if dm.msg_type[..] == message::MSG_ONLINE {
                var uid: u8[>..] = [];
                if json_codec::body_str(dm.msg_content[..], "user_id", uid) && uid.len > 0 {
                    let onl = json_codec::body_bool(dm.msg_content[..], "is_online", false);
                    var ev = WsEvent { kind: EV_ONLINE_STATUS, online: onl, .. };
                    ws_set128(ev.user_id, uid[..]);
                    events.push(ev);
                }
            } else if dm.msg_id.len > 0 || dm.msg_content.len > 0 {
                var ev = WsEvent { kind: if pub_b.topic[..] == "msg_update" { EV_MESSAGE_UPDATE } else { EV_INCOMING_MSG }, .. };
                ev.down_msg = dm;
                events.push(ev);
            }
        }
    } else if wf.cmd == protocol::CMD_PING {
        var pong: u8[>..] = [];
        protocol::encode_ws_msg(protocol::CMD_PONG, protocol::QOS_NO_ACK, "", false, c.obf, pong);
        if !write_ws_frame(c, 2, pong[..]) { fail_write(c, events); }
    } else if wf.cmd == protocol::CMD_PONG {
        if c.last_ping_sent_ms > 0 {
            let rtt = mono_ms() - c.last_ping_sent_ms;
            if rtt >= 0 && rtt < 60000 { c.last_rtt_ms = rtt as! i32; }
            c.last_ping_sent_ms = 0;
        }
    }
}

fn fail_write(c: WsClient&, events: WsEvent[>..]&) {
    var lost = WsEvent { kind: EV_DISCONNECTED, .. };
    lost.reason.append("socket write stalled or failed");
    events.push(lost);
    disconnect(c);
}

// Non-blocking (timeout_ms == 0) or short-wait poll of the WebSocket connection.
fn poll(c: WsClient&, timeout_ms: i32, events: WsEvent[>..]&) -> bool {
    events.clear();
    c.replies.clear();
    if c.sock <= 0 { return false; }

    if c.nonblocking_tx && !flush_tx(c) {
        fail_write(c, events);
        return false;
    }

    // A pong may already be queued when the client resumes the frame loop.
    // Consume it before evaluating the deadline, without replacing a pending ping.
    if !drain_frames(c, events) { return false; }
    let overdue = c.connected && heartbeat_expired(mono_ms(), c.last_ping_sent_ms);
    if events.len == 0 || overdue {
        let wait_ms = if overdue || (c.connected && mono_ms() - c.last_ping_ms >= HEARTBEAT_INTERVAL_MS) { 0 } else { timeout_ms };
        if !read_available(c, wait_ms, events) { return false; }
    }
    let now = mono_ms();
    if c.connected && heartbeat_expired(now, c.last_ping_sent_ms) {
        var ev = WsEvent { kind: EV_DISCONNECTED, .. };
        ev.reason.append("heartbeat timeout");
        events.push(ev);
        disconnect(c);
        return false;
    }
    if c.connected && c.tx_active.len == 0 && c.tx_next.len == 0 && c.last_ping_sent_ms == 0 && now - c.last_ping_ms >= HEARTBEAT_INTERVAL_MS {
        var ping: u8[>..] = [];
        protocol::encode_ws_msg(protocol::CMD_PING, protocol::QOS_NO_ACK, "", false, c.obf, ping);
        if !write_ws_frame(c, 2, ping[..]) {
            var ev = WsEvent { kind: EV_DISCONNECTED, .. };
            ev.reason.append("ping write failed");
            events.push(ev);
            disconnect(c);
            return false;
        }
        // A blocked write has its own stall deadline. Start the pong
        // deadline only when the entire ping has reached the transport.
        if c.tx_active.len > 0 { c.tx_ping = true; }
        else { c.last_ping_ms = now; c.last_ping_sent_ms = now; }
    }

    return true;
}

fn read_available(c: WsClient&, timeout_ms: i32, events: WsEvent[>..]&) -> bool {
    let has_tls_pending = c.is_tls && tls::pending(c.tls_conn) > 0;
    if !has_tls_pending {
        let ready = net::poll_read(c.sock, timeout_ms);
        if ready < 0 {
            var ev = WsEvent { kind: EV_DISCONNECTED, .. };
            ev.reason.append("poll error");
            events.push(ev);
            disconnect(c);
            return false;
        }
        if ready == 0 { return true; }
    }

    var reads = 0;
    while reads < 16 {
        let n = if c.is_tls { tls::read_some(c.tls_conn, c.rx_buf, 16384) } else { net::read_some(c.sock, c.rx_buf, 16384) };
        if n <= 0 && reads > 0 { break; }
        if n == 0 {
            var ev = WsEvent { kind: EV_DISCONNECTED, .. };
            ev.reason.append("EOF");
            events.push(ev);
            disconnect(c);
            return false;
        }
        if n == -2 || (c.is_tls && n == -3) { break; }
        if n < 0 {
            var ev = WsEvent { kind: EV_DISCONNECTED, .. };
            ev.reason.append("socket read error");
            events.push(ev);
            disconnect(c);
            return false;
        }
        reads += 1;
        if !(c.is_tls && tls::pending(c.tls_conn) > 0) && net::poll_read(c.sock, 0) <= 0 { break; }
    }

    return drain_frames(c, events);
}

// Shift only the trailing incomplete frame, once per batch.
fn drain_frames(c: WsClient&, events: WsEvent[>..]&) -> bool {
    var op: u8 = 0;
    var pay: u8[>..] = [];
    var consumed: i64 = 0;
    while try_decode_frame(c.rx_buf[consumed..], consumed, op, pay) {
        if op == 2 || op == 1 {
            dispatch_im_frame(c, pay[..], events);
            if c.sock <= 0 { return false; }
        } else if op == 9 {
            if !write_ws_frame(c, 10, pay[..]) { fail_write(c, events); return false; }
        } else if op == 8 {
            var ev = WsEvent { kind: EV_DISCONNECTED, .. };
            ev.reason.append("server closed");
            events.push(ev);
            disconnect(c);
            return false;
        }
    }
    if consumed > 0 {
        let remaining = c.rx_buf.len - consumed;
        for i in remaining { c.rx_buf[i] = c.rx_buf[consumed + i]; }
        c.rx_buf.resize(remaining, 0);
    }
    return true;
}
