// FCM HTTP v1 data-only delivery. The deployment rotates a short-lived OAuth
// access token file. No service account key or message content enters this adapter.
namespace fcm;

import std;
import os;
import json;
import http.client;
import server.domain.json_codec;
import server.domain.push_delivery;

fn configuration(project: u8[>..]&, path: u8[>..]&, test_port: i32&) -> bool {
    project.clear();
    path.clear();
    test_port = 0;
    if !env("KCHAT_FCM_PROJECT_ID",project) || project.len == 0 || project.len > 128 { return false; }
    for b in project {
        if (b < 'a' || b > 'z') && (b < '0' || b > '9') && b != '-' { return false; }
    }
    var port: u8[>..] = [];
    let _ = env("KCHAT_FCM_ACCESS_TOKEN_FILE",path);
    if env("KCHAT_FCM_TEST_PORT",port) {
        // Never send real OAuth credentials to a test receiver.
        var flag: u8[>..] = [];
        if project[..] != "kchat-fixture" || path.len > 0 || !env("KCHAT_PUSH_TEST",flag) || flag[..] != "isolated" {
            return false;
        }
        let n,ok = parse_int(port[..]);
        if !ok || n <= 1024 || n > 65535 { return false; }
        test_port = n as! i32;
        return true;
    }
    return path.len > 0;
}

fn enabled() -> bool {
    var project: u8[>..] = [];
    var path: u8[>..] = [];
    var port: i32 = 0;
    return configuration(project,path,port);
}

fn build_request(token: const u8[:], id: i64, registration: const u8[:], audience: i32, req: http::Request&) -> bool {
    if !push_delivery::valid_token(token) || id <= 0 || !push_delivery::valid_registration(registration) { return false; }
    if audience != push_delivery::DIRECT && audience != push_delivery::GROUP && audience != push_delivery::MENTION { return false; }
    var project: u8[>..] = [];
    var path: u8[>..] = [];
    var port: i32 = 0;
    if !configuration(project,path,port) { return false; }
    req.method.clear(); req.method.append("POST");
    req.url.clear();
    req.allow_private = port > 0;
    req.follow_redirects = false;
    req.timeout_ms = 5000;
    req.connect_timeout_ms = 1500;
    req.max_response_bytes = 65536;
    req.headers.clear();
    req.headers.append("Content-Type: application/json\r\nAuthorization: Bearer ");
    if port > 0 {
        req.url.append(str("http://127.0.0.1:",port));
        req.headers.append("local-fixture");
    } else {
        let n = stat_size(path[..],true);
        var oauth: u8[>..] = [];
        if n <= 0 || n > 16384 || !read_file(path[..],oauth) { return false; }
        let access = trim(oauth[..]);
        if access.len == 0 || access.len > 16384 { return false; }
        for c in access { if c < 33 || c > 126 { return false; } }
        req.url.append("https://fcm.googleapis.com");
        req.headers.append(access);
    }
    req.headers.append("\r\n");
    req.url.append(str("/v1/projects/",project[..],"/messages:send"));
    req.body.clear();
    req.body.append("{\"message\":{");
    json_codec::jb_str(req.body,"token",token,false);
    format(req.body,",\"data\":{\"kind\":\"message\",\"notificationId\":\"",id,"\"");
    json_codec::jb_str(req.body,"registrationId",registration,true);
    json_codec::jb_str(req.body,"audience",if audience == push_delivery::DIRECT { "direct" }
        else if audience == push_delivery::GROUP { "group" } else { "mention" },true);
    req.body.append("},\"android\":{\"priority\":\"HIGH\"}}}");
    return true;
}

fn unregistered(body: const u8[:]) -> bool {
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root,err = json::parse(body,nodes,decoded);
    if err.len > 0 || !root { return false; }
    let details = json::member(json::member(root,"error"),"details");
    guard details else { return false; }
    var item = details.first;
    while item {
        let code,ok = json::as_string(json::member(item,"errorCode"));
        if ok && code == "UNREGISTERED" { return true; }
        item .= item.next;
    }
    return false;
}

fn retry_after_ms(headers: const u8[:]) -> i64 {
    var start: i64 = 0;
    while start < headers.len {
        let nl = find(headers[start..],"\n");
        let end = if nl < 0 { headers.len } else { start + nl };
        let line = trim(headers[start..end]);
        let colon = find(line,":");
        if colon > 0 && http::eq_ci(line[..colon],"Retry-After") {
            let seconds,ok = parse_int(trim(line[colon+1..]));
            if ok && seconds > 0 { return min(seconds,86400)*1000; }
        }
        if nl < 0 { break; }
        start = end + 1;
    }
    return 0;
}

fn send(token: const u8[:], id: i64, registration: const u8[:], audience: i32, retry_ms: i64&) -> i32 {
    retry_ms = 0;
    var req = http::Request { .. };
    if !build_request(token,id,registration,audience,req) { return 0; }
    var resp = http::Response { .. };
    var error: u8[>..] = [];
    if !http::request(req,resp,error) { return 0; }
    if resp.status == 200 {
        var name: u8[>..] = [];
        if !json_codec::body_str(resp.body[..],"name",name) || name.len == 0 { return 0; }
        return 200;
    }
    if resp.status == 404 && unregistered(resp.body[..]) { return push_delivery::UNREGISTERED; }
    retry_ms = retry_after_ms(resp.headers_raw[..]);
    return resp.status;
}
