// KChat Server Infrastructure Layer: Extended KBoot ORM Repository (Stats, Logs, Interceptors, Webhooks,
// Msg Extensions, Favorites, Top Msgs, Conversation Tags, Read Receipts, Status Subs, and RTC Rooms.

namespace ext_repo;

import std;
import json;
import kboot_ddd;
import http.client;
import kboot_orm;
import server.domain.plugin_card;
import server.domain.types;
import server.domain.plugin_delivery;
import server.domain.protocol;
import server.domain.json_codec;
import server.domain.token;
import server.infrastructure.chat_repo;

// ---- Daily Statistics & Server Logs ----

fn date_bucket_str(ts_ms: i64, out: u8[>..]&) {
    out.clear();
    let day_num = ts_ms / 86400000;
    format(out, "d", day_num);
}

// stat_daily is superseded by live queries in admin_metrics; keep signature as zero-cost no-op.
fn record_stat(db: const kboot_orm::Db&, app_key: const u8[:], stat_type: const u8[:],
               ch_type: i32, delta: i64) {
    let _ = db; let _ = app_key; let _ = stat_type; let _ = ch_type; let _ = delta;
}

fn record_connect_log(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                      session: const u8[:], log_kind: const u8[:], action: const u8[:],
                      method: const u8[:], target_id: const u8[:], code: i32,
                      client_ip: const u8[:], platform: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO connect_logs(app_key, user_id, session, log_kind, action, method, target_id, code, client_ip, platform, created_time) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, session);
    let _ = kboot_orm::sqlite_bind_text(st, 4, log_kind);
    let _ = kboot_orm::sqlite_bind_text(st, 5, action);
    let _ = kboot_orm::sqlite_bind_text(st, 6, method);
    let _ = kboot_orm::sqlite_bind_text(st, 7, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 8, code);
    let _ = kboot_orm::sqlite_bind_text(st, 9, client_ip);
    let _ = kboot_orm::sqlite_bind_text(st, 10, platform);
    let _ = kboot_orm::sqlite_bind_int(st, 11, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_step(st);
}

fn query_connect_logs_json(db: const kboot_orm::Db&, app_key: const u8[:], log_kind: const u8[:],
                           user_id: const u8[:], session: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    out.append("{\"items\":[");
    let sql = if session.len > 0 && user_id.len > 0 {
        "SELECT id, user_id, session, action, method, target_id, code, client_ip, platform, created_time FROM connect_logs WHERE app_key = ? AND log_kind = ? AND session = ? AND user_id = ? ORDER BY id DESC LIMIT 100"
    } else if session.len > 0 {
        "SELECT id, user_id, session, action, method, target_id, code, client_ip, platform, created_time FROM connect_logs WHERE app_key = ? AND log_kind = ? AND session = ? ORDER BY id DESC LIMIT 100"
    } else if user_id.len > 0 {
        "SELECT id, user_id, session, action, method, target_id, code, client_ip, platform, created_time FROM connect_logs WHERE app_key = ? AND log_kind = ? AND user_id = ? ORDER BY id DESC LIMIT 100"
    } else {
        "SELECT id, user_id, session, action, method, target_id, code, client_ip, platform, created_time FROM connect_logs WHERE app_key = ? AND log_kind = ? ORDER BY id DESC LIMIT 100"
    };
    let st, e = kboot_orm::db_prepare(db, sql);
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st,1,app_key) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,2,log_kind) != kboot_orm::SQLITE_OK { return false; }
    if session.len > 0 && kboot_orm::sqlite_bind_text(st,3,session) != kboot_orm::SQLITE_OK { return false; }
    if user_id.len > 0 && kboot_orm::sqlite_bind_text(st,if session.len > 0 { 4 } else { 3 },user_id) != kboot_orm::SQLITE_OK { return false; }
    var first = true;
    var step = kboot_orm::sqlite_step(st);
    var uid: u8[>..] = []; var sess: u8[>..] = []; var act: u8[>..] = [];
    var mth: u8[>..] = []; var tid: u8[>..] = []; var ip: u8[>..] = []; var plat: u8[>..] = [];
    while step == kboot_orm::SQLITE_ROW {
        if !first { out.push(','); }
        first = false;
        chat_repo::col_str(st, 1, uid); chat_repo::col_str(st, 2, sess); chat_repo::col_str(st, 3, act);
        chat_repo::col_str(st, 4, mth); chat_repo::col_str(st, 5, tid); chat_repo::col_str(st, 7, ip); chat_repo::col_str(st, 8, plat);
        out.push('{');
        json_codec::jb_i64(out, "id", kboot_orm::sqlite_col_int(st, 0), false);
        json_codec::jb_str(out, "user_id", uid[..], true);
        json_codec::jb_str(out, "session", sess[..], true);
        json_codec::jb_str(out, "action", act[..], true);
        json_codec::jb_str(out, "method", mth[..], true);
        json_codec::jb_str(out, "target_id", tid[..], true);
        json_codec::jb_i64(out, "code", kboot_orm::sqlite_col_int(st, 6), true);
        json_codec::jb_str(out, "client_ip", ip[..], true);
        json_codec::jb_str(out, "platform", plat[..], true);
        json_codec::jb_i64(out, "timestamp", kboot_orm::sqlite_col_int(st, 9), true);
        out.push('}');
        step = kboot_orm::sqlite_step(st);
    }
    out.append("]}");
    return step == kboot_orm::SQLITE_DONE;
}

// ---- Global Mute & Group Mute Checks ----

// Lightweight 5s empty-table presence cache to avoid DB hits on every WS message.
var g_mute_checked_ms: i64 = 0;
var g_mute_any: bool = true;
var g_int_checked_ms: i64 = 0;
var g_int_any: bool = true;

fn invalidate_policy_caches() {
    g_mute_checked_ms = 0;
    g_mute_any = true;
    g_int_checked_ms = 0;
    g_int_any = true;
}

fn is_globally_muted(db: const kboot_orm::Db&, app_key: const u8[:], ch_type: i32, user_id: const u8[:]) -> bool {
    let now = kboot_ddd::now_ms();
    if !g_mute_any && now - g_mute_checked_ms < 5000 { return false; }
    if now - g_mute_checked_ms >= 5000 {
        let sc, ec = kboot_orm::db_prepare(db, "SELECT 1 FROM global_mute_members LIMIT 1");
        if ec.is_ok() {
            defer kboot_orm::sqlite_finalize(sc);
            g_mute_any = kboot_orm::sqlite_step(sc) == kboot_orm::SQLITE_ROW;
            g_mute_checked_ms = now;
            if !g_mute_any { return false; }
        }
    }
    let scope = if ch_type == 2 { "group" } else { "private" };
    let st, e = kboot_orm::db_prepare(db, "SELECT 1 FROM global_mute_members WHERE app_key = ? AND scope = ? AND user_id = ? LIMIT 1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, scope);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
}

fn is_group_send_muted(db: const kboot_orm::Db&, app_key: const u8[:], group_id: const u8[:], user_id: const u8[:]) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "SELECT g.is_mute, gm.role, gm.is_mute, gm.is_allow, gm.mute_until FROM groups g JOIN group_members gm ON gm.app_key = g.app_key AND gm.group_id = g.group_id WHERE g.app_key = ? AND g.group_id = ? AND gm.member_id = ? LIMIT 1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, group_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, user_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    let g_mute = kboot_orm::sqlite_col_int(st, 0);
    let role = kboot_orm::sqlite_col_int(st, 1);
    let m_mute = kboot_orm::sqlite_col_int(st, 2);
    let m_allow = kboot_orm::sqlite_col_int(st, 3);
    let m_until = kboot_orm::sqlite_col_int(st, 4);
    if role >= 2 { return false; }
    let now = kboot_ddd::now_ms();
    if m_mute != 0 && (m_until == 0 || m_until > now) { return true; }
    if g_mute != 0 && role == 0 && m_allow == 0 { return true; }
    return false;
}

// ---- Custom Interceptors & Event Subscription Webhooks ----

fn matcher_ok(pattern: const u8[:], value: const u8[:]) -> bool {
    if pattern.len == 0 || pattern == "*" { return true; }
    return pattern == value;
}

fn interceptor_blocks(itype: i64, conf: const u8[:], msg_content: const u8[:]) -> bool {
    if itype != 1 { return false; }
    var kw: u8[>..] = [];
    if json_codec::body_str(conf, "block_keyword", kw) && kw.len > 0 {
        return find(msg_content, kw[..]) >= 0;
    }
    return json_codec::body_bool(conf, "block_all", false);
}

// Returns true if a custom interceptor blocks the message (single LEFT JOIN, zero N+1, 5s empty cache).
fn check_interceptors(db: const kboot_orm::Db&, app_key: const u8[:], ch_type: i32,
                      msg_type: const u8[:], sender_id: const u8[:], target_id: const u8[:],
                      msg_content: const u8[:]) -> bool {
    let now = kboot_ddd::now_ms();
    if !g_int_any && now - g_int_checked_ms < 5000 { return false; }
    if now - g_int_checked_ms >= 5000 {
        let sc, ec = kboot_orm::db_prepare(db, "SELECT 1 FROM interceptors LIMIT 1");
        if ec.is_ok() {
            defer kboot_orm::sqlite_finalize(sc);
            g_int_any = kboot_orm::sqlite_step(sc) == kboot_orm::SQLITE_ROW;
            g_int_checked_ms = now;
            if !g_int_any { return false; }
        }
    }
    let st, e = kboot_orm::db_prepare(db,
        "SELECT i.id, i.interceptor_type, i.conf_json, c.interceptor_id, COALESCE(c.channel_type_matcher,''), COALESCE(c.msg_type_matcher,''), COALESCE(c.sender_id_matcher,''), COALESCE(c.receiver_id_matcher,'') FROM interceptors i LEFT JOIN interceptor_conditions c ON c.app_key = i.app_key AND c.interceptor_id = i.id WHERE i.app_key = ? ORDER BY i.sort ASC, i.id ASC");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    var ch_str: u8[>..] = []; format(ch_str, ch_type);
    var cur_id: i64 = -1;
    var cur_type: i64 = 0;
    var cur_conf: u8[>..] = [];
    var has_cond = false;
    var matched = false;
    var cm: u8[>..] = []; var mm: u8[>..] = []; var sm: u8[>..] = []; var rm: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        let iid = kboot_orm::sqlite_col_int(st, 0);
        if cur_id != -1 && iid != cur_id {
            if (!has_cond || matched) && interceptor_blocks(cur_type, cur_conf[..], msg_content) { return true; }
            has_cond = false;
            matched = false;
        }
        if iid != cur_id {
            cur_id = iid;
            cur_type = kboot_orm::sqlite_col_int(st, 1);
            chat_repo::col_str(st, 2, cur_conf);
        }
        if kboot_orm::sqlite_col_int(st, 3) != 0 {
            has_cond = true;
            if !matched {
                chat_repo::col_str(st, 4, cm); chat_repo::col_str(st, 5, mm);
                chat_repo::col_str(st, 6, sm); chat_repo::col_str(st, 7, rm);
                if matcher_ok(cm[..], ch_str[..]) && matcher_ok(mm[..], msg_type) &&
                   matcher_ok(sm[..], sender_id) && matcher_ok(rm[..], target_id) {
                    matched = true;
                }
            }
        }
    }
    if cur_id != -1 && (!has_cond || matched) && interceptor_blocks(cur_type, cur_conf[..], msg_content) {
        return true;
    }
    return false;
}

fn parse_http_url(url: const u8[:], host_out: u8[>..]&, port_out: i32&, path_out: u8[>..]&) -> bool {
    host_out.clear();
    path_out.clear();
    port_out = 80;
    if !starts_with(url, "http://") { return false; }
    let rest = url[7..];
    let sl = find(rest, "/");
    var hostport = if sl >= 0 { rest[..sl] } else { rest };
    if sl >= 0 { path_out.append(rest[sl..]); } else { path_out.push('/'); }
    let col = find(hostport, ":");
    if col >= 0 {
        host_out.append(hostport[..col]);
        let pv, ok = parse_int(hostport[col + 1..]);
        if !ok || pv <= 0 || pv > 65535 { return false; }
        port_out = pv as! i32;
    } else {
        host_out.append(hostport);
    }
    return host_out.len > 0;
}

fn deliver_event_webhook(db: const kboot_orm::Db&, app_key: const u8[:], event_type: const u8[:],
                         payload_json: const u8[:], error: u8[>..]&) -> i32 {
    error.clear();
    var cfg: u8[>..] = [];
    var url: u8[>..] = [];
    if !chat_repo::get_app_config(db, app_key, "event_sub_config", cfg) ||
       !json_codec::body_str(cfg[..], "event_sub_url", url) {
        error.append("configuration_unavailable");
        return types::OUTBOX_PENDING;
    }
    if trim(url[..]).len == 0 { return plugin_delivery::SUPPRESSED; }
    var auth: u8[>..] = [];
    json_codec::body_str_def(cfg[..], "event_sub_auth", "", auth);

    var body: u8[>..] = [];
    body.push('{');
    json_codec::jb_str(body, "app_key", app_key, false);
    json_codec::jb_str(body, "event_type", event_type, true);
    json_codec::jb_i64(body, "timestamp", kboot_ddd::now_ms(), true);
    json_codec::jb_raw(body, "payload", payload_json, true);
    body.push('}');

    var req = http::Request { .. };
    req.method.clear(); req.method.append("POST");
    req.url.clear(); req.url.append(url[..]);
    req.allow_private = true;
    req.connect_timeout_ms = 1000;
    req.timeout_ms = 1000;
    req.headers.append("Content-Type: application/json\r\n");
    if auth.len > 0 {
        req.headers.append("Authorization: ");
        req.headers.append(auth[..]);
        req.headers.append("\r\n");
    }
    req.body.append(body[..]);
    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    let ok = http::request(req, resp, herr);
    if plugin_delivery::accepted(ok, resp.status) { return types::OUTBOX_DELIVERED; }
    // Never persist request details, authorization or the response body.
    if ok { format(error, "http_", resp.status); } else { error.append("transport_error"); }
    return types::OUTBOX_PENDING;
}

// ---- Async Plugin Event Outbox & Plugin Registry ----

fn enqueue_plugin_event(
    db: const kboot_orm::Db&,
    app_key: const u8[:],
    plugin_id: const u8[:],
    event_type: const u8[:],
    msg_id: const u8[:],
    sender_id: const u8[:],
    target_id: const u8[:],
    ch_type: i32,
    payload_json: const u8[:],
) -> bool {
    let now = kboot_ddd::now_ms();
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO plugin_event_outbox(app_key, plugin_id, event_type, msg_id, sender_id, target_id, channel_type, payload_json, status, attempts, next_attempt_ms, last_error, created_time, updated_time) VALUES(?, ?, ?, ?, ?, ?, ?, ?, 0, 0, ?, '', ?, ?)");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, plugin_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, event_type);
    let _ = kboot_orm::sqlite_bind_text(st, 4, msg_id);
    let _ = kboot_orm::sqlite_bind_text(st, 5, sender_id);
    let _ = kboot_orm::sqlite_bind_text(st, 6, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 7, ch_type);
    let _ = kboot_orm::sqlite_bind_text(st, 8, payload_json);
    let _ = kboot_orm::sqlite_bind_int(st, 9, now);
    let _ = kboot_orm::sqlite_bind_int(st, 10, now);
    let _ = kboot_orm::sqlite_bind_int(st, 11, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

// Both the signed service API and WebSocket clients use the same retryable queue.
fn enqueue_webhook(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:], sender_id: const u8[:],
                   target_id: const u8[:], ch_type: i32, msg_type: const u8[:]) {
    var wcfg: u8[>..] = [];
    var url: u8[>..] = [];
    if chat_repo::get_app_config(db, app_key, "event_sub_config", wcfg) &&
       json_codec::body_str(wcfg[..], "event_sub_url", url) && trim(url[..]).len > 0 {
        var wh_pay: u8[>..] = [];
        wh_pay.push('{');
        json_codec::jb_str(wh_pay, "msg_id", msg_id, false);
        json_codec::jb_str(wh_pay, "sender_id", sender_id, true);
        json_codec::jb_str(wh_pay, "target_id", target_id, true);
        json_codec::jb_i64(wh_pay, "channel_type", ch_type, true);
        json_codec::jb_str(wh_pay, "msg_type", msg_type, true);
        wh_pay.push('}');
        let _ = enqueue_plugin_event(db, app_key, "__webhook__", "msg_send", msg_id, sender_id, target_id, ch_type, wh_pay[..]);
    }
}

fn enqueue_matching_plugin_events(
    db: const kboot_orm::Db&,
    app_key: const u8[:],
    msg_id: const u8[:],
    sender_id: const u8[:],
    target_id: const u8[:],
    ch_type: i32,
    msg_type: const u8[:],
    msg_content: const u8[:],
) {
    enqueue_webhook(db, app_key, msg_id, sender_id, target_id, ch_type, msg_type);
    // Prevent plugin self-echo loops (ignore card replies and bot senders)
    if msg_type != types::MSG_TEXT { return; }
    var text: u8[>..] = [];
    if !json_codec::body_str(msg_content, "content", text) || !starts_with(text[..], "/plugin ") || text.len <= 8 { return; }
    let command = text[8..];
    if !plugin_card::valid_id(command) { return; }

    let st, e = kboot_orm::db_prepare(db,
        "SELECT p.plugin_id,p.bot_user_id FROM plugins p LEFT JOIN plugin_bindings b ON b.app_key=p.app_key AND b.plugin_id=p.plugin_id AND b.channel_id=? AND b.channel_type=? WHERE p.app_key=? AND p.plugin_id=? AND p.enabled=1 AND COALESCE(b.enabled,1)=1");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st,1,target_id) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,2,ch_type) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,3,app_key) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,4,command) != kboot_orm::SQLITE_OK { return; }
    var pid: u8[>..] = [];
    var buid: u8[>..] = [];
    var ev_pay: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        chat_repo::col_str(st, 0, pid);
        chat_repo::col_str(st, 1, buid);
        if pid.len == 0 || sender_id == buid[..] { continue; }
        ev_pay.clear();
        ev_pay.push('{');
        json_codec::jb_str(ev_pay, "msgId", msg_id, false);
        json_codec::jb_str(ev_pay, "senderId", sender_id, true);
        json_codec::jb_str(ev_pay, "targetId", target_id, true);
        json_codec::jb_i64(ev_pay, "channelType", ch_type, true);
        json_codec::jb_str(ev_pay, "text", text[..], true);
        json_codec::jb_bool(ev_pay, "autoPush", false, true);
        ev_pay.push('}');
        let ev_kind = "slash_cmd";
        let _ = enqueue_plugin_event(db, app_key, pid[..], ev_kind, msg_id, sender_id, target_id, ch_type, ev_pay[..]);
    }
}

fn upsert_plugin(
    db: const kboot_orm::Db&,
    app_key: const u8[:],
    plugin_id: const u8[:],
    name: const u8[:],
    endpoint_url: const u8[:],
    manifest_json: const u8[:],
    enabled: bool,
    bot_user_id: const u8[:],
) -> bool {
    if !plugin_card::valid_id(plugin_id) || endpoint_url.len == 0 { return false; }
    let now = kboot_ddd::now_ms();
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO plugins(app_key, plugin_id, name, endpoint_url, manifest_json, enabled, bot_user_id, updated_time) VALUES(?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, plugin_id) DO UPDATE SET name=excluded.name, endpoint_url=excluded.endpoint_url, manifest_json=excluded.manifest_json, enabled=excluded.enabled, bot_user_id=excluded.bot_user_id, updated_time=excluded.updated_time");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, plugin_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, name);
    let _ = kboot_orm::sqlite_bind_text(st, 4, endpoint_url);
    let _ = kboot_orm::sqlite_bind_text(st, 5, manifest_json);
    let _ = kboot_orm::sqlite_bind_int(st, 6, if enabled { 1 } else { 0 });
    let _ = kboot_orm::sqlite_bind_text(st, 7, bot_user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 8, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn toggle_plugin(db: const kboot_orm::Db&, app_key: const u8[:], plugin_id: const u8[:], enabled: bool) -> bool {
    let st, e = kboot_orm::db_prepare(db, "UPDATE plugins SET enabled = ?, updated_time = ? WHERE app_key = ? AND plugin_id = ? RETURNING plugin_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_int(st, 1, if enabled { 1 } else { 0 });
    let _ = kboot_orm::sqlite_bind_int(st, 2, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 4, plugin_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

// Recheck at dispatch time so disabling a binding also affects queued retries.
// An empty endpoint indicates deliberate suppression. A failed read is retryable.
fn plugin_endpoint(db: const kboot_orm::Db&, app: const u8[:], plugin: const u8[:], target: const u8[:],
                   channel_type: i32, endpoint: u8[>..]&, bot: u8[>..]&) -> bool {
    endpoint.clear();
    bot.clear();
    let st,e = kboot_orm::db_prepare(db,
        "SELECT p.endpoint_url,p.bot_user_id,p.enabled,COALESCE(b.enabled,-1) FROM plugins p LEFT JOIN plugin_bindings b ON b.app_key=p.app_key AND b.plugin_id=p.plugin_id AND b.channel_id=? AND b.channel_type=? WHERE p.app_key=? AND p.plugin_id=?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st,1,target) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,2,channel_type) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,3,app) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_text(st,4,plugin) != kboot_orm::SQLITE_OK { return false; }
    let step = kboot_orm::sqlite_step(st);
    if step == kboot_orm::SQLITE_DONE { return true; }
    if step != kboot_orm::SQLITE_ROW { return false; }
    if plugin_delivery::channel_enabled(kboot_orm::sqlite_col_int(st,2) == 1, kboot_orm::sqlite_col_int(st,3)) {
        chat_repo::col_str(st,0,endpoint);
        chat_repo::col_str(st,1,bot);
        if endpoint.len == 0 { return false; }
    }
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn set_plugin_binding(db: const kboot_orm::Db&, app_key: const u8[:], plugin_id: const u8[:], channel_id: const u8[:], ch_type: i32, enabled: bool) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO plugin_bindings(app_key, plugin_id, channel_id, channel_type, enabled, updated_time) VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, plugin_id, channel_id, channel_type) DO UPDATE SET enabled=excluded.enabled, updated_time=excluded.updated_time");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, plugin_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, channel_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, ch_type);
    let _ = kboot_orm::sqlite_bind_int(st, 5, if enabled { 1 } else { 0 });
    let _ = kboot_orm::sqlite_bind_int(st, 6, kboot_ddd::now_ms());
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

fn list_plugins_json(db: const kboot_orm::Db&, app_key: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db,
        "SELECT plugin_id, name, endpoint_url, enabled, bot_user_id, updated_time FROM plugins WHERE app_key = ? ORDER BY plugin_id ASC LIMIT 100");
    var first = true;
    if e.is_ok() {
        defer kboot_orm::sqlite_finalize(st);
        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
        var pid: u8[>..] = []; var nm: u8[>..] = []; var ep: u8[>..] = []; var bu: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            chat_repo::col_str(st, 0, pid);
            chat_repo::col_str(st, 1, nm);
            chat_repo::col_str(st, 2, ep);
            let en = kboot_orm::sqlite_col_int(st, 3) != 0;
            chat_repo::col_str(st, 4, bu);
            let ut = kboot_orm::sqlite_col_int(st, 5);
            out.push('{');
            json_codec::jb_str(out, "plugin_id", pid[..], false);
            json_codec::jb_str(out, "name", nm[..], true);
            json_codec::jb_str(out, "endpoint_url", ep[..], true);
            json_codec::jb_bool(out, "enabled", en, true);
            json_codec::jb_str(out, "bot_user_id", bu[..], true);
            json_codec::jb_i64(out, "updated_time", ut, true);
            out.push('}');
        }
    }
    out.append("]}");
}

fn list_bots_json(db: const kboot_orm::Db&, app_key: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"items\":[");
    let st, e = kboot_orm::db_prepare(db,
        "SELECT user_id, nickname, user_portrait, ext_fields FROM users WHERE app_key = ? AND user_type = 1 ORDER BY user_id ASC LIMIT 100");
    var first = true;
    if e.is_ok() {
        defer kboot_orm::sqlite_finalize(st);
        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
        var uid: u8[>..] = []; var nick: u8[>..] = []; var port: u8[>..] = []; var ext: u8[>..] = [];
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            if !first { out.push(','); }
            first = false;
            chat_repo::col_str(st, 0, uid);
            chat_repo::col_str(st, 1, nick);
            chat_repo::col_str(st, 2, port);
            chat_repo::col_str(st, 3, ext);
            out.push('{');
            json_codec::jb_str(out, "user_id", uid[..], false);
            json_codec::jb_str(out, "nickname", nick[..], true);
            json_codec::jb_str(out, "avatar", port[..], true);
            json_codec::jb_raw(out, "ext", if ext.len > 0 { ext[..] } else { "{}" }, true);
            out.push('}');
        }
    }
    out.append("]}");
}

// ---- Message Extensions (msg_exset / del_msg_exset / qry_msg_exset) ----

fn bump_msg_updated_time(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:], now: i64) {
    let st, e = kboot_orm::db_prepare(db, "UPDATE messages SET updated_time = ? WHERE app_key = ? AND msg_id = ?");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_int(st, 1, now);
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 3, msg_id);
    let _ = kboot_orm::sqlite_step(st);
}

fn set_msg_ext(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:],
               key: const u8[:], val: const u8[:], user_id: const u8[:]) -> bool {
    if key.len == 0 || key.len > 32 || val.len > 64 { return false; }
    let now = kboot_ddd::now_ms();
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO msg_exts(app_key, msg_id, ext_key, ext_val, user_id, updated_time) VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, msg_id, ext_key, user_id) DO UPDATE SET ext_val = excluded.ext_val, updated_time = excluded.updated_time");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, key);
    let _ = kboot_orm::sqlite_bind_text(st, 4, val);
    let _ = kboot_orm::sqlite_bind_text(st, 5, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 6, now);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE { return false; }
    bump_msg_updated_time(db, app_key, msg_id, now);
    return true;
}

fn del_msg_ext(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:],
               key: const u8[:], user_id: const u8[:]) -> bool {
    if key.len == 0 || key.len > 32 { return false; }
    let now = kboot_ddd::now_ms();
    let st, e = kboot_orm::db_prepare(db,
        "DELETE FROM msg_exts WHERE app_key = ? AND msg_id = ? AND ext_key = ? AND user_id = ?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, key);
    let _ = kboot_orm::sqlite_bind_text(st, 4, user_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_DONE { return false; }
    bump_msg_updated_time(db, app_key, msg_id, now);
    return true;
}

fn qry_msg_ext_for_id_pb(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:], out: u8[>..]&) {
    out.clear();
    protocol::put_bytes(out, 1, msg_id);
    let st, e = kboot_orm::db_prepare(db,
        "SELECT e.ext_key, e.ext_val, e.user_id, e.updated_time, COALESCE(u.nickname, e.user_id), COALESCE(u.user_portrait, ''), COALESCE(u.updated_time, 0), COALESCE(u.user_type, 0) FROM msg_exts e LEFT JOIN users u ON u.app_key = e.app_key AND u.user_id = e.user_id WHERE e.app_key = ? AND e.msg_id = ? ORDER BY e.updated_time ASC");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
    var ek: u8[>..] = []; var ev: u8[>..] = []; var uid: u8[>..] = [];
    var nick: u8[>..] = []; var port: u8[>..] = [];
    var item: u8[>..] = []; var upb: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        chat_repo::col_str(st, 0, ek); chat_repo::col_str(st, 1, ev); chat_repo::col_str(st, 2, uid);
        let ts = kboot_orm::sqlite_col_int(st, 3);
        chat_repo::col_str(st, 4, nick); chat_repo::col_str(st, 5, port);
        let ut = kboot_orm::sqlite_col_int(st, 6);
        let utype = kboot_orm::sqlite_col_int(st, 7) as! i32;
        protocol::encode_user_info_pb(uid[..], nick[..], port[..], ut, utype, upb);
        item.clear();
        protocol::put_bytes(item, 1, ek[..]);
        protocol::put_bytes(item, 2, ev[..]);
        protocol::put_i64(item, 3, ts);
        protocol::put_bytes(item, 4, upb[..]);
        protocol::put_bytes(out, 2, item[..]);
    }
}

// ---- Favorite Messages ----

fn add_favorite_msg(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], msg_id: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO favorite_msgs(app_key, user_id, msg_id, created_time) VALUES(?, ?, ?, ?) ON CONFLICT DO NOTHING");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, msg_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_step(st);
}

fn del_favorite_msg(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], msg_id: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db, "DELETE FROM favorite_msgs WHERE app_key = ? AND user_id = ? AND msg_id = ?");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, msg_id);
    let _ = kboot_orm::sqlite_step(st);
}

fn qry_favorite_msgs_pb(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], limit: i64, out: u8[>..]&) {
    out.clear();
    let lim = if limit > 0 && limit <= 100 { limit } else { 50 };
    let st, e = kboot_orm::db_prepare(db,
        "SELECT msg_id, created_time FROM favorite_msgs WHERE app_key = ? AND user_id = ? ORDER BY created_time DESC LIMIT ?");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 3, lim);
    var mid: u8[>..] = []; var dpb: u8[>..] = []; var fitem: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        chat_repo::col_str(st, 0, mid);
        let ct = kboot_orm::sqlite_col_int(st, 1);
        if chat_repo::load_latest_msg_down_pb(db, app_key, user_id, mid[..], dpb) {
            fitem.clear();
            protocol::put_bytes(fitem, 1, dpb[..]);
            protocol::put_i64(fitem, 2, ct);
            protocol::put_bytes(out, 1, fitem[..]);
        }
    }
}

// ---- Top Messages ----

fn set_top_msg(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
               target_id: const u8[:], ch_type: i32, msg_id: const u8[:]) {
    var cid: u8[>..] = [];
    types::make_conver_id(user_id, target_id, ch_type, cid);
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO top_msgs(app_key, conver_id, channel_type, msg_id, operator_id, created_time) VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, conver_id, channel_type) DO UPDATE SET msg_id = excluded.msg_id, operator_id = excluded.operator_id, created_time = excluded.created_time");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, cid[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 3, ch_type);
    let _ = kboot_orm::sqlite_bind_text(st, 4, msg_id);
    let _ = kboot_orm::sqlite_bind_text(st, 5, user_id);
    let _ = kboot_orm::sqlite_bind_int(st, 6, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_step(st);
}

fn del_top_msg(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
               target_id: const u8[:], ch_type: i32) {
    var cid: u8[>..] = [];
    types::make_conver_id(user_id, target_id, ch_type, cid);
    let st, e = kboot_orm::db_prepare(db,
        "DELETE FROM top_msgs WHERE app_key = ? AND conver_id = ? AND channel_type = ?");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, cid[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 3, ch_type);
    let _ = kboot_orm::sqlite_step(st);
}

fn get_top_msg_pb(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                  target_id: const u8[:], ch_type: i32, out: u8[>..]&) {
    out.clear();
    var cid: u8[>..] = [];
    types::make_conver_id(user_id, target_id, ch_type, cid);
    let st, e = kboot_orm::db_prepare(db,
        "SELECT msg_id, operator_id, created_time FROM top_msgs WHERE app_key = ? AND conver_id = ? AND channel_type = ? LIMIT 1");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, cid[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 3, ch_type);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return; }
    var mid: u8[>..] = []; chat_repo::col_str(st, 0, mid);
    var op: u8[>..] = []; chat_repo::col_str(st, 1, op);
    let ct = kboot_orm::sqlite_col_int(st, 2);
    var dpb: u8[>..] = []; var opb: u8[>..] = [];
    if chat_repo::load_latest_msg_down_pb(db, app_key, user_id, mid[..], dpb) {
        protocol::put_bytes(out, 1, dpb[..]);
    }
    chat_repo::encode_user_pb_by_id(db, app_key, op[..], opb);
    protocol::put_bytes(out, 2, opb[..]);
    protocol::put_i64(out, 3, ct);
}

// ---- Conversation Tags ----

fn create_user_conver_tag(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                          tag: const u8[:], tag_name: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO user_conver_tags(app_key, user_id, tag, tag_name, tag_type, tag_order) VALUES(?, ?, ?, ?, 0, 0) ON CONFLICT(app_key, user_id, tag) DO UPDATE SET tag_name = excluded.tag_name");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, tag);
    let _ = kboot_orm::sqlite_bind_text(st, 4, tag_name);
    let _ = kboot_orm::sqlite_step(st);
}

fn del_user_conver_tag(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], tag: const u8[:]) {
    let st1, e1 = kboot_orm::db_prepare(db, "DELETE FROM user_conver_tags WHERE app_key = ? AND user_id = ? AND tag = ?");
    if e1.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st1, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st1, 2, user_id);
        let _ = kboot_orm::sqlite_bind_text(st1, 3, tag);
        let _ = kboot_orm::sqlite_step(st1);
        kboot_orm::sqlite_finalize(st1);
    }
    let st2, e2 = kboot_orm::db_prepare(db, "DELETE FROM conver_tag_rels WHERE app_key = ? AND user_id = ? AND tag = ?");
    if e2.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st2, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st2, 2, user_id);
        let _ = kboot_orm::sqlite_bind_text(st2, 3, tag);
        let _ = kboot_orm::sqlite_step(st2);
        kboot_orm::sqlite_finalize(st2);
    }
}

fn tag_add_conver(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                  tag: const u8[:], target_id: const u8[:], ch_type: i32) {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO conver_tag_rels(app_key, user_id, tag, target_id, channel_type, sub_channel, created_time) VALUES(?, ?, ?, ?, ?, '', ?) ON CONFLICT DO NOTHING");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, tag);
    let _ = kboot_orm::sqlite_bind_text(st, 4, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 5, ch_type);
    let _ = kboot_orm::sqlite_bind_int(st, 6, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_step(st);
}

fn tag_del_conver(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:],
                  tag: const u8[:], target_id: const u8[:], ch_type: i32) {
    let st, e = kboot_orm::db_prepare(db,
        "DELETE FROM conver_tag_rels WHERE app_key = ? AND user_id = ? AND tag = ? AND target_id = ? AND channel_type = ?");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, tag);
    let _ = kboot_orm::sqlite_bind_text(st, 4, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 5, ch_type);
    let _ = kboot_orm::sqlite_step(st);
}

fn qry_user_conver_tags_pb(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) {
    out.clear();
    let st, e = kboot_orm::db_prepare(db,
        "SELECT tag, tag_name, tag_type, tag_order FROM user_conver_tags WHERE app_key = ? AND user_id = ? ORDER BY tag_order ASC, tag ASC");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    var t: u8[>..] = []; var tn: u8[>..] = []; var tpb: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        chat_repo::col_str(st, 0, t); chat_repo::col_str(st, 1, tn);
        tpb.clear();
        protocol::put_bytes(tpb, 1, t[..]);
        protocol::put_bytes(tpb, 2, tn[..]);
        protocol::put_i32(tpb, 3, kboot_orm::sqlite_col_int(st, 2) as! i32);
        protocol::put_i32(tpb, 4, kboot_orm::sqlite_col_int(st, 3) as! i32);
        protocol::put_bytes(out, 1, tpb[..]);
    }
}

// ---- Read Receipts & Read Detail ----

// The caller owns the transaction. A repeated receipt produces no second push.
fn record_new_read(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:],
                   reader_id: const u8[:], sender: u8[>..]&, count: i32&) -> bool {
    sender.clear();
    let ins, e = kboot_orm::db_prepare(db,
        "INSERT INTO user_msg_reads(app_key,msg_id,user_id,read_time) SELECT ?,?,?,? FROM messages m WHERE m.app_key=? AND m.msg_id=? AND m.is_delete=0 AND m.sender_id!=? AND ((m.channel_type!=2 AND m.target_id=?) OR (m.channel_type=2 AND EXISTS (SELECT 1 FROM group_members g WHERE g.app_key=? AND g.group_id=m.target_id AND g.member_id=?))) ON CONFLICT DO NOTHING RETURNING msg_id");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(ins);
    let _ = kboot_orm::sqlite_bind_text(ins, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(ins, 2, msg_id);
    let _ = kboot_orm::sqlite_bind_text(ins, 3, reader_id);
    let _ = kboot_orm::sqlite_bind_int(ins, 4, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_bind_text(ins, 5, app_key);
    let _ = kboot_orm::sqlite_bind_text(ins, 6, msg_id);
    let _ = kboot_orm::sqlite_bind_text(ins, 7, reader_id);
    let _ = kboot_orm::sqlite_bind_text(ins, 8, reader_id);
    let _ = kboot_orm::sqlite_bind_text(ins, 9, app_key);
    let _ = kboot_orm::sqlite_bind_text(ins, 10, reader_id);
    let result = kboot_orm::sqlite_step(ins);
    if result == kboot_orm::SQLITE_DONE { return true; }
    if result != kboot_orm::SQLITE_ROW || kboot_orm::sqlite_step(ins) != kboot_orm::SQLITE_DONE { return false; }
    let now_r = kboot_ddd::now_ms();
    let update, err = kboot_orm::db_prepare(db,
        "UPDATE messages SET is_read=1,read_count=(SELECT COUNT(*) FROM user_msg_reads WHERE app_key=? AND msg_id=?),updated_time=? WHERE app_key=? AND msg_id=? RETURNING sender_id,read_count");
    if !err.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(update);
    let _ = kboot_orm::sqlite_bind_text(update, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(update, 2, msg_id);
    let _ = kboot_orm::sqlite_bind_int(update, 3, now_r);
    let _ = kboot_orm::sqlite_bind_text(update, 4, app_key);
    let _ = kboot_orm::sqlite_bind_text(update, 5, msg_id);
    if kboot_orm::sqlite_step(update) != kboot_orm::SQLITE_ROW { return false; }
    chat_repo::col_str(update, 0, sender);
    count = kboot_orm::sqlite_col_int(update, 1) as! i32;
    return kboot_orm::sqlite_step(update) == kboot_orm::SQLITE_DONE;
}

fn record_msg_read(db: const kboot_orm::Db&, app_key: const u8[:], msg_id: const u8[:], reader_id: const u8[:]) {
    var sender: u8[>..] = [];
    var count: i32 = 0;
    if !kboot_orm::db_begin(db).is_ok() { return; }
    if !record_new_read(db, app_key, msg_id, reader_id, sender, count) || !kboot_orm::db_commit(db).is_ok() {
        let _ = kboot_orm::db_rollback(db);
    }
}

fn qry_read_detail_pb(db: const kboot_orm::Db&, app_key: const u8[:], target_id: const u8[:],
                      ch_type: i32, msg_id: const u8[:], out: u8[>..]&) {
    out.clear();
    var read_cnt: i32 = 0;
    var mem_cnt: i32 = 0;
    var item: u8[>..] = []; var upb: u8[>..] = [];
    var uid: u8[>..] = []; var nick: u8[>..] = []; var port: u8[>..] = [];

    let st, e = kboot_orm::db_prepare(db,
        "SELECT r.user_id, r.read_time, COALESCE(u.nickname, r.user_id), COALESCE(u.user_portrait, ''), COALESCE(u.updated_time, 0), COALESCE(u.user_type, 0) FROM user_msg_reads r LEFT JOIN users u ON u.app_key = r.app_key AND u.user_id = r.user_id WHERE r.app_key = ? AND r.msg_id = ? ORDER BY r.read_time ASC");
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st, 2, msg_id);
        while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
            chat_repo::col_str(st, 0, uid);
            let rt = kboot_orm::sqlite_col_int(st, 1);
            chat_repo::col_str(st, 2, nick);
            chat_repo::col_str(st, 3, port);
            let ut = kboot_orm::sqlite_col_int(st, 4);
            let utype = kboot_orm::sqlite_col_int(st, 5) as! i32;
            protocol::encode_user_info_pb(uid[..], nick[..], port[..], ut, utype, upb);
            item.clear();
            protocol::put_bytes(item, 1, upb[..]);
            protocol::put_i64(item, 2, rt);
            protocol::put_bytes(out, 3, item[..]);
            read_cnt += 1;
        }
        kboot_orm::sqlite_finalize(st);
    }

    if ch_type == 2 {
        let stm, em = kboot_orm::db_prepare(db,
            "SELECT gm.member_id, COALESCE(u.nickname, gm.member_id), COALESCE(u.user_portrait, ''), COALESCE(u.updated_time, 0), COALESCE(u.user_type, 0), CASE WHEN r.user_id IS NULL THEN 0 ELSE 1 END FROM group_members gm LEFT JOIN messages m ON m.app_key = gm.app_key AND m.msg_id = ? LEFT JOIN users u ON u.app_key = gm.app_key AND u.user_id = gm.member_id LEFT JOIN user_msg_reads r ON r.app_key = gm.app_key AND r.msg_id = ? AND r.user_id = gm.member_id WHERE gm.app_key = ? AND gm.group_id = ? AND (m.sender_id IS NULL OR gm.member_id != m.sender_id)");
        if em.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(stm, 1, msg_id);
            let _ = kboot_orm::sqlite_bind_text(stm, 2, msg_id);
            let _ = kboot_orm::sqlite_bind_text(stm, 3, app_key);
            let _ = kboot_orm::sqlite_bind_text(stm, 4, target_id);
            while kboot_orm::sqlite_step(stm) == kboot_orm::SQLITE_ROW {
                mem_cnt += 1;
                if kboot_orm::sqlite_col_int(stm, 5) == 0 {
                    chat_repo::col_str(stm, 0, uid);
                    chat_repo::col_str(stm, 1, nick);
                    chat_repo::col_str(stm, 2, port);
                    let ut = kboot_orm::sqlite_col_int(stm, 3);
                    let utype = kboot_orm::sqlite_col_int(stm, 4) as! i32;
                    protocol::encode_user_info_pb(uid[..], nick[..], port[..], ut, utype, upb);
                    item.clear();
                    protocol::put_bytes(item, 1, upb[..]);
                    protocol::put_bytes(out, 4, item[..]);
                }
            }
            kboot_orm::sqlite_finalize(stm);
        }
    } else {
        mem_cnt = 1;
    }
    protocol::put_i32(out, 1, read_cnt);
    protocol::put_i32(out, 2, mem_cnt);
}

// ---- User Status Subscriptions ----

fn sub_user_status(db: const kboot_orm::Db&, app_key: const u8[:], sub_id: const u8[:], target_id: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO user_status_subs(app_key, subscriber_id, target_id, updated_time) VALUES(?, ?, ?, ?) ON CONFLICT(app_key, subscriber_id, target_id) DO UPDATE SET updated_time = excluded.updated_time");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, sub_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, target_id);
    let _ = kboot_orm::sqlite_bind_int(st, 4, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_step(st);
}

fn unsub_user_status(db: const kboot_orm::Db&, app_key: const u8[:], sub_id: const u8[:], target_id: const u8[:]) {
    let st, e = kboot_orm::db_prepare(db,
        "DELETE FROM user_status_subs WHERE app_key = ? AND subscriber_id = ? AND target_id = ?");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, sub_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, target_id);
    let _ = kboot_orm::sqlite_step(st);
}

fn list_status_subscribers(db: const kboot_orm::Db&, app_key: const u8[:], target_id: const u8[:], out_nl: u8[>..]&) {
    out_nl.clear();
    let st, e = kboot_orm::db_prepare(db,
        "SELECT subscriber_id FROM user_status_subs WHERE app_key = ? AND target_id = ?");
    if !e.is_ok() { return; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, target_id);
    var sid: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        chat_repo::col_str(st, 0, sid);
        if sid.len > 0 {
            if out_nl.len > 0 { out_nl.push('\n'); }
            out_nl.append(sid[..]);
        }
    }
}

// ---- RTC Room Signaling State Machine (Formally verified in RtcRoomLifecycle.tla) ----
// Room states: 0 = DESTROYED, 1 = ACTIVE
// Member states: 0 = NONE/LEFT, 1 = INVITED, 2 = JOINED

fn rtc_create(db: const kboot_orm::Db&, app_key: const u8[:], room_id: const u8[:],
              room_type: i32, owner_id: const u8[:], ext: const u8[:]) -> i32 {
    let now = kboot_ddd::now_ms();
    if !kboot_orm::db_begin(db).is_ok() { return 16006; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    // Check if an active room already exists (NoDuplicateActiveRoom)
    let stc, ec = kboot_orm::db_prepare(db, "SELECT state FROM rtc_rooms WHERE app_key = ? AND room_id = ? LIMIT 1");
    if ec.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(stc, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(stc, 2, room_id);
        let exists_active = (kboot_orm::sqlite_step(stc) == kboot_orm::SQLITE_ROW) && (kboot_orm::sqlite_col_int(stc, 0) == 1);
        kboot_orm::sqlite_finalize(stc);
        if exists_active { return 16002; } // RTCROOM_ROOMHASEXIST
    }
    let st1, e1 = kboot_orm::db_prepare(db,
        "INSERT INTO rtc_rooms(app_key, room_id, room_type, owner_id, state, ext, created_time, updated_time) VALUES(?, ?, ?, ?, 1, ?, ?, ?) ON CONFLICT(app_key, room_id) DO UPDATE SET room_type = excluded.room_type, owner_id = excluded.owner_id, state = 1, ext = excluded.ext, created_time = excluded.created_time, updated_time = excluded.updated_time");
    if !e1.is_ok() { return 16006; }
    let _ = kboot_orm::sqlite_bind_text(st1, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st1, 2, room_id);
    let _ = kboot_orm::sqlite_bind_int(st1, 3, room_type);
    let _ = kboot_orm::sqlite_bind_text(st1, 4, owner_id);
    let _ = kboot_orm::sqlite_bind_text(st1, 5, ext);
    let _ = kboot_orm::sqlite_bind_int(st1, 6, now);
    let _ = kboot_orm::sqlite_bind_int(st1, 7, now);
    let _ = kboot_orm::sqlite_step(st1);
    kboot_orm::sqlite_finalize(st1);

    // Clear stale members from any previously destroyed room with same id and insert creator as JOINED (2)
    let st_clr, e_clr = kboot_orm::db_prepare(db, "DELETE FROM rtc_room_members WHERE app_key = ? AND room_id = ?");
    if e_clr.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st_clr, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st_clr, 2, room_id);
        let _ = kboot_orm::sqlite_step(st_clr);
        kboot_orm::sqlite_finalize(st_clr);
    }
    let st2, e2 = kboot_orm::db_prepare(db,
        "INSERT INTO rtc_room_members(app_key, room_id, user_id, member_state, rtc_state, updated_time) VALUES(?, ?, ?, 2, 1, ?)");
    if e2.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st2, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st2, 2, room_id);
        let _ = kboot_orm::sqlite_bind_text(st2, 3, owner_id);
        let _ = kboot_orm::sqlite_bind_int(st2, 4, now);
        let _ = kboot_orm::sqlite_step(st2);
        kboot_orm::sqlite_finalize(st2);
    }
    committed = kboot_orm::db_commit(db).is_ok();
    return if committed { 0 } else { 16006 };
}

fn rtc_room_is_active(db: const kboot_orm::Db&, app_key: const u8[:], room_id: const u8[:]) -> bool {
    let st, e = kboot_orm::db_prepare(db, "SELECT state FROM rtc_rooms WHERE app_key = ? AND room_id = ? LIMIT 1");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, room_id);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_col_int(st, 0) == 1;
}

fn rtc_is_member(db: const kboot_orm::Db&, app_key: const u8[:], room_id: const u8[:], user_id: const u8[:]) -> bool {
    let stc, ec = kboot_orm::db_prepare(db,
        "SELECT member_state FROM rtc_room_members WHERE app_key = ? AND room_id = ? AND user_id = ? LIMIT 1");
    if !ec.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(stc);
    let _ = kboot_orm::sqlite_bind_text(stc, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(stc, 2, room_id);
    let _ = kboot_orm::sqlite_bind_text(stc, 3, user_id);
    return kboot_orm::sqlite_step(stc) == kboot_orm::SQLITE_ROW && kboot_orm::sqlite_col_int(stc, 0) >= 1;
}

fn rtc_invite(db: const kboot_orm::Db&, app_key: const u8[:], room_id: const u8[:], caller_uid: const u8[:], target_uid: const u8[:]) -> i32 {
    if !rtc_room_is_active(db, app_key, room_id) { return 16001; }
    if target_uid.len == 0 || target_uid == caller_uid { return 16010; }
    if !rtc_is_member(db, app_key, room_id, caller_uid) { return 16004; }
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO rtc_room_members(app_key, room_id, user_id, member_state, rtc_state, updated_time) VALUES(?, ?, ?, 1, 0, ?) ON CONFLICT(app_key, room_id, user_id) DO UPDATE SET member_state = CASE WHEN rtc_room_members.member_state < 1 THEN 1 ELSE rtc_room_members.member_state END, updated_time = excluded.updated_time");
    if !e.is_ok() { return 16007; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, room_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, target_uid);
    let _ = kboot_orm::sqlite_bind_int(st, 4, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_step(st);
    return 0;
}

fn rtc_accept_or_join(db: const kboot_orm::Db&, app_key: const u8[:], room_id: const u8[:], user_id: const u8[:]) -> i32 {
    if !rtc_room_is_active(db, app_key, room_id) { return 16001; }
    // OnlyInvitedOrCreatorCanJoin: verify member row exists with state >= 1
    let stc, ec = kboot_orm::db_prepare(db,
        "SELECT member_state FROM rtc_room_members WHERE app_key = ? AND room_id = ? AND user_id = ? LIMIT 1");
    if !ec.is_ok() { return 16004; }
    let _ = kboot_orm::sqlite_bind_text(stc, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(stc, 2, room_id);
    let _ = kboot_orm::sqlite_bind_text(stc, 3, user_id);
    let allowed = (kboot_orm::sqlite_step(stc) == kboot_orm::SQLITE_ROW) && (kboot_orm::sqlite_col_int(stc, 0) >= 1);
    kboot_orm::sqlite_finalize(stc);
    if !allowed { return 16004; } // RTCROOM_NOTMEMBER

    let st, e = kboot_orm::db_prepare(db,
        "UPDATE rtc_room_members SET member_state = 2, rtc_state = 1, updated_time = ? WHERE app_key = ? AND room_id = ? AND user_id = ?");
    if !e.is_ok() { return 16007; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_int(st, 1, kboot_ddd::now_ms());
    let _ = kboot_orm::sqlite_bind_text(st, 2, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 3, room_id);
    let _ = kboot_orm::sqlite_bind_text(st, 4, user_id);
    let _ = kboot_orm::sqlite_step(st);
    return 0;
}

fn rtc_leave_or_hangup(db: const kboot_orm::Db&, app_key: const u8[:], room_id: const u8[:], user_id: const u8[:]) -> i32 {
    if !kboot_orm::db_begin(db).is_ok() { return 16006; }
    var committed = false;
    defer { if !committed { let _ = kboot_orm::db_rollback(db); } }
    if !rtc_room_is_active(db, app_key, room_id) { return 16001; }
    let now = kboot_ddd::now_ms();
    let st1, e1 = kboot_orm::db_prepare(db,
        "UPDATE rtc_room_members SET member_state = 0, rtc_state = 0, updated_time = ? WHERE app_key = ? AND room_id = ? AND user_id = ?");
    if e1.is_ok() {
        let _ = kboot_orm::sqlite_bind_int(st1, 1, now);
        let _ = kboot_orm::sqlite_bind_text(st1, 2, app_key);
        let _ = kboot_orm::sqlite_bind_text(st1, 3, room_id);
        let _ = kboot_orm::sqlite_bind_text(st1, 4, user_id);
        let _ = kboot_orm::sqlite_step(st1);
        kboot_orm::sqlite_finalize(st1);
    }
    // Check remaining JOINED or INVITED members; if 0 active joined members remain, destroy room (EmptyRoomTerminatesCleanly)
    let stc, ec = kboot_orm::db_prepare(db,
        "SELECT COUNT(1) FROM rtc_room_members WHERE app_key = ? AND room_id = ? AND member_state = 2");
    var joined_cnt: i64 = 0;
    if ec.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(stc, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(stc, 2, room_id);
        if kboot_orm::sqlite_step(stc) == kboot_orm::SQLITE_ROW { joined_cnt = kboot_orm::sqlite_col_int(stc, 0); }
        kboot_orm::sqlite_finalize(stc);
    }
    if joined_cnt == 0 {
        let st2, e2 = kboot_orm::db_prepare(db, "UPDATE rtc_rooms SET state = 0, updated_time = ? WHERE app_key = ? AND room_id = ?");
        if e2.is_ok() {
            let _ = kboot_orm::sqlite_bind_int(st2, 1, now);
            let _ = kboot_orm::sqlite_bind_text(st2, 2, app_key);
            let _ = kboot_orm::sqlite_bind_text(st2, 3, room_id);
            let _ = kboot_orm::sqlite_step(st2);
            kboot_orm::sqlite_finalize(st2);
        }
        let st3, e3 = kboot_orm::db_prepare(db, "UPDATE rtc_room_members SET member_state = 0, rtc_state = 0, updated_time = ? WHERE app_key = ? AND room_id = ?");
        if e3.is_ok() {
            let _ = kboot_orm::sqlite_bind_int(st3, 1, now);
            let _ = kboot_orm::sqlite_bind_text(st3, 2, app_key);
            let _ = kboot_orm::sqlite_bind_text(st3, 3, room_id);
            let _ = kboot_orm::sqlite_step(st3);
            kboot_orm::sqlite_finalize(st3);
        }
    }
    committed = kboot_orm::db_commit(db).is_ok();
    return if committed { 0 } else { 16006 };
}

fn rtc_qry_pb(db: const kboot_orm::Db&, app_key: const u8[:], room_id: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let st, e = kboot_orm::db_prepare(db,
        "SELECT room_type, owner_id, state, ext FROM rtc_rooms WHERE app_key = ? AND room_id = ? LIMIT 1");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, room_id);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW {
        kboot_orm::sqlite_finalize(st);
        return false;
    }
    let rtype = kboot_orm::sqlite_col_int(st, 0) as! i32;
    var owner: u8[>..] = []; chat_repo::col_str(st, 1, owner);
    let state = kboot_orm::sqlite_col_int(st, 2);
    var ext: u8[>..] = []; chat_repo::col_str(st, 3, ext);
    kboot_orm::sqlite_finalize(st);
    if state != 1 { return false; }

    protocol::put_i32(out, 1, rtype);
    protocol::put_bytes(out, 2, room_id);
    var opb: u8[>..] = []; chat_repo::encode_user_pb_by_id(db, app_key, owner[..], opb);
    protocol::put_bytes(out, 3, opb[..]);
    protocol::put_bytes(out, 5, ext[..]);

    let stm, em = kboot_orm::db_prepare(db,
        "SELECT rm.user_id, rm.member_state, rm.updated_time, COALESCE(u.nickname, rm.user_id), COALESCE(u.user_portrait, ''), COALESCE(u.updated_time, 0), COALESCE(u.user_type, 0) FROM rtc_room_members rm LEFT JOIN users u ON u.app_key = rm.app_key AND u.user_id = rm.user_id WHERE rm.app_key = ? AND rm.room_id = ? AND rm.member_state > 0");
    if em.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(stm, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(stm, 2, room_id);
        var uid: u8[>..] = []; var nick: u8[>..] = []; var port: u8[>..] = [];
        var upb: u8[>..] = []; var mpb: u8[>..] = [];
        while kboot_orm::sqlite_step(stm) == kboot_orm::SQLITE_ROW {
            chat_repo::col_str(stm, 0, uid);
            let ms = kboot_orm::sqlite_col_int(stm, 1) as! i32;
            let ut = kboot_orm::sqlite_col_int(stm, 2);
            chat_repo::col_str(stm, 3, nick);
            chat_repo::col_str(stm, 4, port);
            let uut = kboot_orm::sqlite_col_int(stm, 5);
            let utype = kboot_orm::sqlite_col_int(stm, 6) as! i32;
            protocol::encode_user_info_pb(uid[..], nick[..], port[..], uut, utype, upb);
            mpb.clear();
            protocol::put_bytes(mpb, 1, upb[..]);
            protocol::put_i32(mpb, 2, ms);
            protocol::put_i64(mpb, 3, ut);
            protocol::put_bytes(out, 4, mpb[..]);
        }
        kboot_orm::sqlite_finalize(stm);
    }
    return true;
}
