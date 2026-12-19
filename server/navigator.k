// Pure-K Navigator Gateway (:9002, /navigator/*).

namespace navigator;

import std;
import json;
import kboot_ddd;
import kboot_http;
import kboot_orm;
import .crypto_im;
import .json_util;
import .store;

fn dispatch(db: const kboot_orm::Db&, ws_port: i32, req: const kboot_http::Request&, resp: kboot_http::Response&) {
    json_util::cors_headers(req, resp);
    if req.method[..] == "OPTIONS" {
        kboot_http::resp_empty(resp, 204);
        return;
    }
    let p = req.path[..];
    if p == "/health" || p == "/healthz" {
        kboot_http::resp_json(resp, 200, "{\"status\":\"ok\",\"service\":\"navigator\"}");
        return;
    }
    if !starts_with(p, "/navigator/") {
        json_util::err_json(resp, 404, 10000, "not found");
        return;
    }

    // Token auth: x-appkey + x-token
    let appkey = trim(kboot_http::req_header(req, "x-appkey"));
    let token_str = trim(kboot_http::req_header(req, "x-token"));
    if appkey.len == 0 || token_str.len == 0 {
        json_util::err_json(resp, 200, 11004, "token illegal");
        return;
    }
    var app = store::AppInfo { .. };
    if !store::find_app_by_key(db, appkey, app) {
        json_util::err_json(resp, 200, 11003, "app not existed");
        return;
    }
    var tok = crypto_im::ImToken { .. };
    if !crypto_im::parse_im_token(token_str, app.app_secure_key[..], tok) || tok.app_key[..] != appkey {
        json_util::err_json(resp, 200, 11005, "token auth fail");
        return;
    }

    if p == "/navigator/general" && req.method[..] == "GET" {
        var srv: u8[>..] = [];
        if app.ws_url.len > 0 {
            srv.append(app.ws_url[..]);
        } else {
            format(srv, "127.0.0.1:", ws_port);
        }
        var data: u8[>..] = [];
        data.push('{');
        json_util::jb_str(data, "app_key", appkey, false);
        json_util::jb_str(data, "user_id", tok.user_id[..], true);
        data.append(",\"servers\":[");
        json::format_string(data, srv[..]);
        data.append("]}");
        json_util::ok_json(resp, data[..]);
        return;
    }

    if p == "/navigator/upload-log" || p == "/navigator/upload-log-plain" || p == "/navigator/log-status" {
        json_util::ok_null(resp);
        return;
    }

    json_util::err_json(resp, 404, 10000, "not found");
}
