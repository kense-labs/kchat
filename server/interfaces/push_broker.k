// Invoked in the broker process, never by the WebSocket or HTTP send path.
namespace push_broker;

import std;
import http.client;
import kboot_ddd;
import kboot_orm;
import server.domain.json_codec;
import server.domain.push_delivery;
import server.infrastructure.fcm;
import server.infrastructure.id_gen;
import server.infrastructure.push_outbox;

// Query the authenticated session, not a device label or another logged-in
// device belonging to the same user. Unknown presence is retryable.
fn presence(ws_port: i32, item: const push_outbox::Claim&) -> i32 {
    if ws_port <= 0 || ws_port > 65535 { return -1; }
    var req = http::Request { .. };
    req.method.clear(); req.method.append("POST");
    req.url.append(str("http://127.0.0.1:",ws_port,"/kchat/internal/session-status"));
    req.allow_private = true;
    req.connect_timeout_ms = 500;
    req.timeout_ms = 1500;
    var secret: u8[>..] = [];
    id_gen::internal_api_secret(secret);
    format(req.headers,"Content-Type: application/json\r\nX-KChat-Internal-Secret: ",secret[..],"\r\n");
    req.body.push('{');
    json_codec::jb_str(req.body,"appKey",item.app[..],false);
    json_codec::jb_str(req.body,"userId",item.user[..],true);
    json_codec::jb_str(req.body,"sessionId",item.sid[..],true);
    req.body.push('}');
    var resp = http::Response { .. };
    var error: u8[>..] = [];
    if !http::request(req,resp,error) || resp.status != 200 { return -1; }
    if resp.body[..] == "{\"online\":true}" { return 1; }
    if resp.body[..] == "{\"online\":false}" { return 0; }
    return -1;
}

fn dispatch(db: const kboot_orm::Db&, ws_port: i32, item: const push_outbox::Claim&, now: i64) {
    let state = presence(ws_port,item);
    var token: u8[>..] = [];
    let checked = max(now,kboot_ddd::now_ms());
    var audience: i32 = 0;
    let known = push_outbox::current_token(db,item,checked,token,audience);
    var error: u8[>..] = [];
    var code: i32 = 0;
    var retry_ms: i64 = 0;
    if push_delivery::can_deliver(known && token.len > 0,state) {
        code = fcm::send(token[..],item.id,item.registration[..],audience,retry_ms);
        if code == push_delivery::UNREGISTERED {
            let _ = push_outbox::invalidate(db,item);
            error.append("unregistered");
        } else if code == 0 { error.append("provider_unavailable"); }
        else if code != 200 { format(error,"http_",code); }
    } else if state == 1 || (known && token.len == 0) {
        let _ = push_outbox::finish(db,item,push_delivery::SUPPRESSED,checked,checked,"");
        return;
    } else {
        error.append("recipient_unavailable");
    }
    let attempt = clamp(item.attempt,1,push_delivery::OUTBOX_MAX_ATTEMPTS);
    let status = push_delivery::next_status(attempt,code);
    let finished = max(checked,kboot_ddd::now_ms());
    var due = finished;
    if status == push_delivery::OUTBOX_PENDING {
        let delay = push_delivery::backoff_ms(attempt,code == 429);
        due = push_delivery::after_ms(finished,clamp(retry_ms,delay,push_delivery::DAY_MS));
    }
    let _ = push_outbox::finish(db,item,status,finished,due,error[..]);
}

fn poll(db: const kboot_orm::Db&, ws_port: i32, now: i64) {
    if !fcm::enabled() { return; }
    var ids: i64[>..] = [];
    push_outbox::due_ids(db,now,ids);
    for id in ids {
        var item = push_outbox::Claim { .. };
        let claimed_at = max(now,kboot_ddd::now_ms());
        if push_outbox::claim(db,id,claimed_at,item) { dispatch(db,ws_port,item,claimed_at); }
    }
}
