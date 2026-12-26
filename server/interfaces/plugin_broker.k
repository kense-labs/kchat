// KChat Server Interfaces Layer: Async Plugin Outbox Broker (:9005).
// Drains `plugin_event_outbox` off the WebSocket reactor thread with bounded exponential backoff,
// delivers slash/cashtag events to registered plugins (e.g. `kense.ktrade` on :9010),
// and publishes returned `kchat:card` envelopes back into the originating conversation.

namespace plugin_broker;

import std;
import json;
import http.client;
import kboot_ddd;
import kboot_http;
import kboot_orm;
import kense_plugin_protocol;
import server.domain.types;
import server.domain.json_codec;
import server.infrastructure.chat_repo;
import server.infrastructure.ext_repo;
import server.interfaces.api_gateway;
import server.interfaces.http_envelope;

struct BrokerStats {
    delivered: i64 = 0,
    retried:   i64 = 0,
    dead:      i64 = 0,
    cards_sent:i64 = 0,
}

fn deliver_cards_from_response(
    db: const kboot_orm::Db&,
    ws_port: i32,
    app_key: const u8[:],
    bot_user_id: const u8[:],
    sender_id: const u8[:],
    target_id: const u8[:],
    ch_type: i32,
    resp_body: const u8[:],
    stats: BrokerStats&,
) -> i64 {
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, _ = json::parse(resp_body, nodes, decoded);
    guard root else { return 0; }
    let cards = json::member(root, "cards");
    guard cards else { return 0; }

    var sent: i64 = 0;
    let bot = if bot_user_id.len > 0 { bot_user_id } else { "ktrade-bot" };
    // For private chats, reply back to the sender as the target; for group chats, reply to group target_id.
    let reply_target = if ch_type == 1 { sender_id } else { target_id };
    var it = cards.first;
    var recips: u8[>..] = [];
    var wire: u8[>..] = [];
    while it && sent < 3 {
        var env = kplugin::PluginCardEnvelope { .. };
        let pid, pid_ok = json::as_string(json::member(it, "pluginId"));
        let ct, ct_ok = json::as_string(json::member(it, "cardType"));
        if pid_ok && ct_ok && kplugin::validate_plugin_id(pid) {
            kplugin::copy_trunc_str64(env.plugin_id, pid);
            kplugin::copy_trunc_str32(env.card_type, ct);
            let t, tok = json::as_string(json::member(it, "title")); if tok { kplugin::copy_trunc_str96(env.title, t); }
            let sub, sok = json::as_string(json::member(it, "subtitle")); if sok { kplugin::copy_trunc_str128(env.subtitle, sub); }
            let sum, sumok = json::as_string(json::member(it, "summary")); if sumok { kplugin::copy_trunc_str256(env.summary, sum); }
            let sb, sbok = json::as_string(json::member(it, "sourceBadge")); if sbok { kplugin::copy_trunc_str32(env.source_badge, sb); }
            let su, suok = json::as_string(json::member(it, "snapshotUrl")); if suok { kplugin::copy_trunc_str160(env.snapshot_url, su); }
            let gm, gmok = json::as_i64(json::member(it, "generatedAtMs")); if gmok && gm >= 0 { env.generated_at_ms = gm; }

            let metrics = json::member(it, "metrics");
            if metrics {
                var mit = metrics.first;
                while mit && env.metric_count < kplugin::MAX_CARD_METRICS {
                    let ml, mlok = json::as_string(json::member(mit, "l"));
                    let mv, mvok = json::as_string(json::member(mit, "v"));
                    let mt, mtok = json::as_i64(json::member(mit, "t"));
                    if mlok && mvok {
                        let _ = kplugin::card_add_metric(env, ml, mv, if mtok { mt as! i32 } else { 0 });
                    }
                    mit .= mit.next;
                }
            }
            let actions = json::member(it, "actions");
            if actions {
                var ait = actions.first;
                while ait && env.action_count < kplugin::MAX_CARD_ACTIONS {
                    let aid, aidok = json::as_string(json::member(ait, "id"));
                    let al, alok = json::as_string(json::member(ait, "label"));
                    let ak, akok = json::as_string(json::member(ait, "kind"));
                    let ap, apok = json::as_string(json::member(ait, "payload"));
                    if aidok && alok && akok {
                        let _ = kplugin::card_add_action(env, aid, al, ak, if apok { ap } else { "" });
                    }
                    ait .= ait.next;
                }
            }
            let rec_n = json::member(it, "recipe");
            if rec_n {
                let _ = kplugin::decode_recipe_node(rec_n, env.recipe);
            }
            if kplugin::encode_card_envelope(env, wire) {
                recips.clear();
                var sres = types::SentMsgResult { .. };
                if chat_repo::send_message(db, app_key, bot, reply_target, ch_type, types::MSG_CARD, wire[..], 3, "", "", "", recips, sres) {
                    ext_repo::record_stat(db, app_key, "msg", ch_type, 1);
                    api_gateway::notify_ws_push(ws_port, app_key, bot, reply_target, ch_type, sres.msg_id[..], recips[..]);
                    sent += 1;
                    stats.cards_sent += 1;
                }
            }
        }
        it .= it.next;
    }
    return sent;
}

fn poll_outbox(db: const kboot_orm::Db&, ws_port: i32, now: i64, stats: BrokerStats&) {
    let st, err = kboot_orm::db_prepare(db,
        "SELECT id, app_key, plugin_id, event_type, sender_id, target_id, channel_type, payload_json, attempts FROM plugin_event_outbox WHERE status = 0 AND next_attempt_ms <= ? ORDER BY id ASC LIMIT 8");
    if !err.is_ok() { return; }
    let _ = kboot_orm::sqlite_bind_int(st, 1, now);

    var ids: i64[>..] = [];
    var app_keys: u8[..64][>..] = [];
    var plugin_ids: u8[..64][>..] = [];
    var ev_types: u8[..32][>..] = [];
    var senders: u8[..64][>..] = [];
    var targets: u8[..64][>..] = [];
    var ch_types: i32[>..] = [];
    var payloads: u8[..4096][>..] = [];
    var attempts: i32[>..] = [];

    var tmp: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        ids.push(kboot_orm::sqlite_col_int(st, 0));
        var ak: u8[..64] = ""; chat_repo::col_str(st, 1, tmp); kplugin::copy_trunc_str64(ak, tmp[..]); app_keys.push(ak);
        var pid: u8[..64] = ""; chat_repo::col_str(st, 2, tmp); kplugin::copy_trunc_str64(pid, tmp[..]); plugin_ids.push(pid);
        var evt: u8[..32] = ""; chat_repo::col_str(st, 3, tmp); kplugin::copy_trunc_str32(evt, tmp[..]); ev_types.push(evt);
        var snd: u8[..64] = ""; chat_repo::col_str(st, 4, tmp); kplugin::copy_trunc_str64(snd, tmp[..]); senders.push(snd);
        var tgt: u8[..64] = ""; chat_repo::col_str(st, 5, tmp); kplugin::copy_trunc_str64(tgt, tmp[..]); targets.push(tgt);
        ch_types.push(kboot_orm::sqlite_col_int(st, 6) as! i32);
        var pay: u8[..4096] = ""; chat_repo::col_str(st, 7, tmp);
        let pn = min(tmp.len, 4096);
        if pn > 0 { pay.append(tmp[0..pn]); }
        payloads.push(pay);
        attempts.push(kboot_orm::sqlite_col_int(st, 8) as! i32);
    }
    kboot_orm::sqlite_finalize(st);

    for i in ids.len {
        let row_id = ids[i];
        let ak = app_keys[i][..];
        let pid = plugin_ids[i][..];
        let cur_att = clamp(attempts[i], 0, types::OUTBOX_MAX_ATTEMPTS);

        // Claim row atomically (status 0 -> 1)
        let claim, ce = kboot_orm::db_prepare(db, "UPDATE plugin_event_outbox SET status = 1, updated_time = ? WHERE id = ? AND status = 0");
        if ce.is_ok() {
            let _ = kboot_orm::sqlite_bind_int(claim, 1, now);
            let _ = kboot_orm::sqlite_bind_int(claim, 2, row_id);
            let _ = kboot_orm::sqlite_step(claim);
            kboot_orm::sqlite_finalize(claim);
        }

        var delivered = false;
        var err_msg: u8[>..] = [];

        if pid == "__webhook__" {
            ext_repo::deliver_event_webhook(db, ak, ev_types[i][..], payloads[i][..]);
            delivered = true;
        } else {
            var ep_url: u8[>..] = [];
            var bot_uid: u8[>..] = [];
            var enabled: i64 = 0;
            let pst, pe = kboot_orm::db_prepare(db, "SELECT endpoint_url, bot_user_id, enabled FROM plugins WHERE app_key = ? AND plugin_id = ? LIMIT 1");
            if pe.is_ok() {
                let _ = kboot_orm::sqlite_bind_text(pst, 1, ak);
                let _ = kboot_orm::sqlite_bind_text(pst, 2, pid);
                if kboot_orm::sqlite_step(pst) == kboot_orm::SQLITE_ROW {
                    chat_repo::col_str(pst, 0, ep_url);
                    chat_repo::col_str(pst, 1, bot_uid);
                    enabled = kboot_orm::sqlite_col_int(pst, 2);
                }
                kboot_orm::sqlite_finalize(pst);
            }
            if enabled == 0 || ep_url.len == 0 {
                delivered = true; // plugin disabled; retire event cleanly
            } else {
                var full_url: u8[>..] = [];
                full_url.append(ep_url[..]);
                if !ends_with(full_url[..], "/v1/events") {
                    if ends_with(full_url[..], "/") { full_url.append("v1/events"); }
                    else { full_url.append("/v1/events"); }
                }
                var req = http::Request { .. };
                req.method.clear(); req.method.append("POST");
                req.url.clear(); req.url.append(full_url[..]);
                req.allow_private = true;
                req.connect_timeout_ms = 2000;
                req.timeout_ms = 4000;
                req.headers.append("Content-Type: application/json\r\nX-KChat-Plugin-Event: ");
                req.headers.append(ev_types[i][..]);
                req.headers.append("\r\n");
                req.body.append(payloads[i][..]);
                var resp = http::Response { .. };
                let ok = http::request(req, resp, err_msg);
                if ok && resp.status >= 200 && resp.status < 300 {
                    delivered = true;
                    let _ = deliver_cards_from_response(
                        db, ws_port, ak, bot_uid[..], senders[i][..], targets[i][..], ch_types[i], resp.body[..], stats
                    );
                } else if err_msg.len == 0 {
                    format(err_msg, "http_", resp.status);
                }
            }
        }

        let next_att = if delivered { cur_att } else { min(types::OUTBOX_MAX_ATTEMPTS, cur_att + 1) };
        let next_st = types::outbox_next_status(next_att, delivered);
        let backoff = types::outbox_backoff_ms(next_att);
        let next_due = if next_st == types::OUTBOX_PENDING { now + backoff } else { now };
        if delivered { stats.delivered += 1; }
        else if next_st == types::OUTBOX_DEAD { stats.dead += 1; }
        else { stats.retried += 1; }

        let upd, ue = kboot_orm::db_prepare(db,
            "UPDATE plugin_event_outbox SET status = ?, attempts = ?, next_attempt_ms = ?, last_error = ?, updated_time = ? WHERE id = ?");
        if ue.is_ok() {
            let _ = kboot_orm::sqlite_bind_int(upd, 1, next_st);
            let _ = kboot_orm::sqlite_bind_int(upd, 2, next_att);
            let _ = kboot_orm::sqlite_bind_int(upd, 3, next_due);
            let _ = kboot_orm::sqlite_bind_text(upd, 4, err_msg[..]);
            let _ = kboot_orm::sqlite_bind_int(upd, 5, now);
            let _ = kboot_orm::sqlite_bind_int(upd, 6, row_id);
            let _ = kboot_orm::sqlite_step(upd);
            kboot_orm::sqlite_finalize(upd);
        }
    }
}

fn dispatch(stats: const BrokerStats&, req: const kboot_http::Request&, resp: kboot_http::Response&) {
    http_envelope::cors_headers(req, resp);
    if req.method[..] == "OPTIONS" { kboot_http::resp_empty(resp, 204); return; }
    let p = req.path[..];
    if p == "/health" || p == "/healthz" {
        kboot_http::resp_json(resp, 200, "{\"status\":\"ok\",\"service\":\"kchat-plugin-broker\"}");
        return;
    }
    if p == "/kchat/broker/stats" {
        var out: u8[>..] = [];
        format(out, "{\"delivered\":", stats.delivered, ",\"retried\":", stats.retried, ",\"dead\":", stats.dead, ",\"cards_sent\":", stats.cards_sent, "}");
        kboot_http::resp_json(resp, 200, out[..]);
        return;
    }
    http_envelope::err_json(resp, 404, 10000, "not found");
}
