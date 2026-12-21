// KChat Server Interfaces Layer: Navigator Service (:9002, /kchat/nav/*).

namespace nav_gateway;

import std;
import json;
import kboot_http;
import kboot_orm;
import server.domain.types;
import server.domain.json_codec;
import server.application.auth_service;
import server.interfaces.http_envelope;

fn dispatch(db: const kboot_orm::Db&, gateway_port: i32, req: const kboot_http::Request&, resp: kboot_http::Response&) {
    http_envelope::cors_headers(req, resp);
    if req.method[..] == "OPTIONS" {
        kboot_http::resp_empty(resp, 204);
        return;
    }
    let p = req.path[..];
    if p == "/health" || p == "/healthz" {
        kboot_http::resp_json(resp, 200, "{\"status\":\"ok\",\"service\":\"kchat-nav\"}");
        return;
    }
    if !starts_with(p, "/kchat/nav/") {
        http_envelope::err_json(resp, 404, 10000, "not found");
        return;
    }

    let app_key = http_envelope::header_app(req);
    let token_str = http_envelope::header_token(req);
    if app_key.len == 0 || token_str.len == 0 {
        http_envelope::err_json(resp, 200, 11004, "token illegal");
        return;
    }
    var app = types::AppInfo { .. };
    if !auth_service::resolve_workspace(db, app_key, "", app) {
        http_envelope::err_json(resp, 200, 11003, "workspace not found");
        return;
    }
    var user_id: u8[>..] = [];
    var sid: u8[>..] = [];
    if !auth_service::verify_user_session(db, token_str, app_key, app.app_secure_key[..], user_id, sid) {
        http_envelope::err_json(resp, 200, 11005, "token auth fail");
        return;
    }
    if chat_repo::is_user_banned(db, app_key, user_id[..]) {
        http_envelope::err_json(resp, 403, 11010, "user banned");
        return;
    }

    if p == "/kchat/nav/general" && req.method[..] == "GET" {
        var srv: u8[>..] = [];
        if app.ws_url.len > 0 {
            srv.append(app.ws_url[..]);
        } else {
            format(srv, "127.0.0.1:", gateway_port);
        }
        var data: u8[>..] = [];
        data.push('{');
        json_codec::jb_str(data, "app_key", app_key, false);
        json_codec::jb_str(data, "user_id", user_id[..], true);
        data.append(",\"servers\":[");
        json::format_string(data, srv[..]);
        data.append("]}");
        http_envelope::ok_json(resp, data[..]);
        return;
    }

    if p == "/kchat/nav/upload-log" || p == "/kchat/nav/upload-log-plain" || p == "/kchat/nav/log-status" {
        http_envelope::ok_null(resp);
        return;
    }

    http_envelope::err_json(resp, 404, 10000, "not found");
}
