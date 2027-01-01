// KChat Server Interfaces Layer: Async Plugin Outbox Broker (:9005).
// Drains `plugin_event_outbox` off the WebSocket reactor thread with bounded exponential backoff,
// delivers explicit plugin commands to registered plugins,
// and publishes returned `kchat:card` envelopes back into the originating conversation.

namespace plugin_broker;

import std;
import server.domain.json_codec;
import json;
import http.client;
import kboot_ddd;
import kboot_http;
import kboot_orm;
import server.domain.plugin_card;
import server.domain.types;
import server.domain.plugin_delivery;
import server.infrastructure.plugin_outbox;
import server.infrastructure.chat_repo;
import server.infrastructure.ext_repo;
import server.infrastructure.schema;
import server.interfaces.api_gateway;
import server.interfaces.push_broker;
import server.interfaces.http_envelope;

struct BrokerStats {
    delivered:    i64 = 0,
    retried:      i64 = 0,
    dead:         i64 = 0,
    suppressed:   i64 = 0,
    cards_sent:   i64 = 0,
    next_poll_ms: i64 = 0,
    idle_streak:  i32 = 0,
}

fn next_idle_backoff_ms(streak: i32) -> i64
    requires streak >= 0
    ensures bounded: result >= 250 && result <= 2000
{
    if streak <= 1 { return 250; }
    if streak == 2 { return 500; }
    if streak == 3 { return 1000; }
    return 2000;
}

fn deliver_cards_from_response(
    db: const kboot_orm::Db&,
    ws_port: i32,
    app_key: const u8[:],
    plugin_id: const u8[:],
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
    let bot = if bot_user_id.len > 0 { bot_user_id } else { "plugin-bot" };
    // For private chats, reply back to the sender as the target; for group chats, reply to group target_id.
    let reply_target = if ch_type == 1 { sender_id } else { target_id };
    var it = cards.first;
    var recips: u8[>..] = [];
    var wire: u8[>..] = [];
    while it && sent < 3 {
        let pid, pid_ok = json::as_string(json::member(it, "pluginId"));
        let ct, ct_ok = json::as_string(json::member(it, "cardType"));
        let title, title_ok = json::as_string(json::member(it, "title"));
        if pid_ok && pid == plugin_id && ct_ok && title_ok {
            wire.clear();
            wire.append("{\"v\":1");
            json_codec::jb_str(wire,"pluginId",pid,true);
            json_codec::jb_str(wire,"cardType",ct,true);
            json_codec::jb_str(wire,"title",title,true);
            wire.push('}');
            if plugin_card::valid(wire[..]) {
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
    schema::prune_stale_data(db, now);
    push_broker::poll(db,ws_port,now);
    var ids: i64[>..] = [];
    plugin_outbox::due_ids(db,now,ids);
    if ids.len == 0 {
        if stats.idle_streak < 4 { stats.idle_streak += 1; }
        stats.next_poll_ms = now + next_idle_backoff_ms(stats.idle_streak);
        return;
    }
    stats.idle_streak = 0;
    stats.next_poll_ms = now + 250;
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
                let _ = deliver_cards_from_response(db,ws_port,event.app_key[..],event.plugin_id[..],bot[..],event.sender_id[..],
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
