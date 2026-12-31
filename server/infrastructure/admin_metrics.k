// Historical aggregates use committed rows and UTC time buckets. Do not expose
// any individual's identity or message content to the statistics projection.
namespace admin_metrics;

import std;
import http.client;
import kboot_orm;
import kboot_ddd;
import server.domain.json_codec;
import server.domain.observability;

fn projection(kind: const u8[:]) -> const u8[:] {
    if kind == "useractivity" {
        return "SELECT created_time/86400000,0,COUNT(DISTINCT user_id) FROM connect_logs WHERE app_key=? AND created_time BETWEEN ? AND ? AND log_kind='userconnect' AND action='connect' AND code=0 AND user_id<>'' GROUP BY 1 ORDER BY 1 DESC";
    }
    if kind == "connect" {
        return "SELECT created_time/86400000,0,COUNT(*) FROM connect_logs WHERE app_key=? AND created_time BETWEEN ? AND ? AND log_kind='userconnect' AND action='connect' AND code=0 AND user_id<>'' GROUP BY 1 ORDER BY 1 DESC";
    }
    if kind == "userreg" {
        return "SELECT created_time/86400000,0,COUNT(*) FROM users WHERE app_key=? AND created_time BETWEEN ? AND ? AND user_type=0 GROUP BY 1 ORDER BY 1 DESC";
    }
    if kind == "msgrealtime" {
        return "SELECT msg_time/60000,channel_type,COUNT(*) FROM messages WHERE app_key=? AND msg_time BETWEEN ? AND ? AND msg_type<>'kchat:sys' GROUP BY 1,2 ORDER BY 1 DESC,2";
    }
    if kind == "msg" {
        return "SELECT msg_time/86400000,channel_type,COUNT(*) FROM messages WHERE app_key=? AND msg_time BETWEEN ? AND ? AND msg_type<>'kchat:sys' GROUP BY 1,2 ORDER BY 1 DESC,2";
    }
    return "";
}

fn statistics(db: const kboot_orm::Db&, app: const u8[:], kind: const u8[:], now: i64, out: u8[>..]&) -> bool {
    out.clear();
    let sql = projection(kind);
    if sql.len == 0 || app.len == 0 || now < 0 { return false; }
    let minutes = kind == "msgrealtime";
    let width = if minutes { observability::MINUTE_MS } else { observability::DAY_MS };
    let start = observability::first_bucket_ms(now - now % width,width);
    let st,e = kboot_orm::db_prepare(db,sql);
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    if kboot_orm::sqlite_bind_text(st,1,app) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,2,start) != kboot_orm::SQLITE_OK ||
       kboot_orm::sqlite_bind_int(st,3,now) != kboot_orm::SQLITE_OK { return false; }
    format(out,"{\"intervalMs\":",width,",\"items\":[");
    var first = true;
    var step = kboot_orm::sqlite_step(st);
    while step == kboot_orm::SQLITE_ROW {
        if !first { out.push(','); }
        first = false;
        let bucket = kboot_orm::sqlite_col_int(st,0);
        out.push('{');
        json_codec::jb_str(out,"time_mark",str(if minutes { "m" } else { "d" },bucket),false);
        json_codec::jb_i64(out,"channel_type",kboot_orm::sqlite_col_int(st,1),true);
        json_codec::jb_i64(out,"count",kboot_orm::sqlite_col_int(st,2),true);
        out.push('}');
        step = kboot_orm::sqlite_step(st);
    }
    out.append("]}");
    return step == kboot_orm::SQLITE_DONE;
}

// The existing /metrics is a snapshot of the connect process. It does not
// claim per-app scope or model historical CPU and memory readings.
fn sample(ws_port: i32, out: u8[>..]&) -> bool {
    out.clear();
    if ws_port <= 0 || ws_port > 65535 { return false; }
    var req = http::Request { .. };
    req.url.append(str("http://127.0.0.1:",ws_port,"/metrics"));
    req.allow_private = true;
    req.connect_timeout_ms = 500;
    req.timeout_ms = 1500;
    req.max_response_bytes = 4096;
    var resp = http::Response { .. };
    var err: u8[>..] = [];
    if !http::request(req,resp,err) || resp.status != 200 { return false; }
    let active = json_codec::body_i64(resp.body[..],"active_connections",-1);
    let total = json_codec::body_i64(resp.body[..],"total_connections",-1);
    let messages = json_codec::body_i64(resp.body[..],"total_messages",-1);
    if !observability::valid_sample(active,total,messages) { return false; }
    out.append("{\"items\":[{\"node_name\":\"kchat-connect\",\"host\":\"127.0.0.1\",\"scope\":\"process\"");
    json_codec::jb_i64(out,"ws_port",ws_port,true);
    json_codec::jb_i64(out,"activeConnections",active,true);
    json_codec::jb_i64(out,"totalConnections",total,true);
    json_codec::jb_i64(out,"totalMessages",messages,true);
    json_codec::jb_i64(out,"sampledAtMs",kboot_ddd::now_ms(),true);
    out.append("}]}");
    return true;
}
