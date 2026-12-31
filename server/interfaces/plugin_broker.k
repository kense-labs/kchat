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
import server.domain.plugin_delivery;
import server.infrastructure.plugin_outbox;
import server.infrastructure.chat_repo;
import server.infrastructure.ext_repo;
import server.interfaces.api_gateway;
import server.interfaces.push_broker;
import server.interfaces.http_envelope;

struct BrokerStats {
    delivered: i64 = 0,
    retried:   i64 = 0,
    dead:      i64 = 0,
    suppressed: i64 = 0,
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

fn dispatch_event(db: const kboot_orm::Db&, event: const plugin_outbox::Event&,
                  bot: u8[>..]&, resp: http::Response&, error: u8[>..]&) -> i32 {
    if event.plugin_id[..] == "__webhook__" {
        return ext_repo::deliver_event_webhook(db,event.app_key[..],event.event_type[..],event.payload[..],error);
    }
    var endpoint: u8[>..] = [];
    if !ext_repo::plugin_endpoint(db,event.app_key[..],event.plugin_id[..],event.target_id[..],
                                 event.channel_type,endpoint,bot) {
        error.append("configuration_unavailable");
        return types::OUTBOX_PENDING;
    }
    if endpoint.len == 0 { return plugin_delivery::SUPPRESSED; }
    if !ends_with(endpoint[..], "/v1/events") {
        if !ends_with(endpoint[..], "/") { endpoint.push('/'); }
        endpoint.append("v1/events");
    }
    var req = http::Request { .. };
    req.method.clear(); req.method.append("POST");
    req.url.clear(); req.url.append(endpoint[..]);
    req.allow_private = true;
    req.connect_timeout_ms = 2000;
    req.timeout_ms = 4000;
    req.headers.append("Content-Type: application/json\r\nX-KChat-Plugin-Event: ");
    req.headers.append(event.event_type[..]);
    req.headers.append("\r\n");
    req.body.append(event.payload[..]);
    var http_error: u8[>..] = [];
    let ok = http::request(req, resp, http_error);
    if !plugin_delivery::accepted(ok,resp.status) {
        if ok { format(error, "http_", resp.status); } else { error.append("transport_error"); }
        return types::OUTBOX_PENDING;
    }
    return types::OUTBOX_DELIVERED;
}

fn poll_outbox(db: const kboot_orm::Db&, ws_port: i32, now: i64, stats: BrokerStats&) {
    push_broker::poll(db,ws_port,now);
    var ids: i64[>..] = [];
    plugin_outbox::due_ids(db,now,ids);
    for i in ids.len {
        var event = plugin_outbox::Event { .. };
        let claimed_at = max(now,kboot_ddd::now_ms());
        if !plugin_outbox::claim(db,ids[i],claimed_at,event) { continue; }
        if event.exhausted { stats.dead += 1; continue; }
        if event.reclaimed { stats.retried += 1; }
        var error: u8[>..] = [];
        var bot: u8[>..] = [];
        var response = http::Response { .. };
        let outcome = dispatch_event(db,event,bot,response,error);
        let cur_att = clamp(event.attempts,0,types::OUTBOX_MAX_ATTEMPTS);
        let failed = outcome == types::OUTBOX_PENDING;
        let next_att = if failed { min(types::OUTBOX_MAX_ATTEMPTS,cur_att + 1) } else { cur_att };
        let status = if failed { types::outbox_next_status(next_att,false) } else { outcome };
        let finished = max(claimed_at,kboot_ddd::now_ms());
        let delay_ms = if status == types::OUTBOX_PENDING { types::outbox_backoff_ms(next_att) } else { 0 };
        let due = plugin_delivery::deadline(finished,delay_ms);
        if !plugin_outbox::finish(db,ids[i],claimed_at,finished,status,next_att,due,error[..]) { continue; }
        if status == types::OUTBOX_DELIVERED {
            stats.delivered += 1;
            // A superseded lease cannot publish a second set of cards.
            if response.body.len > 0 {
                let _ = deliver_cards_from_response(db,ws_port,event.app_key[..],bot[..],event.sender_id[..],
                                                    event.target_id[..],event.channel_type,response.body[..],stats);
            }
        }
        else if status == plugin_delivery::SUPPRESSED { stats.suppressed += 1; }
        else if status == types::OUTBOX_DEAD { stats.dead += 1; }
        else { stats.retried += 1; }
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
        format(out, "{\"delivered\":", stats.delivered, ",\"retried\":", stats.retried, ",\"dead\":", stats.dead, ",\"suppressed\":", stats.suppressed, ",\"cards_sent\":", stats.cards_sent, "}");
        kboot_http::resp_json(resp, 200, out[..]);
        return;
    }
    http_envelope::err_json(resp, 404, 10000, "not found");
}
