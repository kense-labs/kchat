// KChat Server Interfaces Layer: Embedded Web App at / via unified kfik gateway.

namespace web_console;

import kboot_http;

fn try_serve(req: const kboot_http::Request&, resp: kboot_http::Response&) -> bool {
    if req.method[..] != "GET" && req.method[..] != "HEAD" {
        return false;
    }
    let p = req.path[..];
    if p == "/" || p == "/index.html" {
        kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
        kboot_http::resp_set_header(resp, "Referrer-Policy", "no-referrer");
        kboot_http::resp_set_header(resp, "Cache-Control", "no-cache");
        kboot_http::resp_set_header(
            resp,
            "Content-Security-Policy",
            "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self' http://127.0.0.1:47391 wss: ws: https:; frame-ancestors 'none'",
        );
        kboot_http::resp_bytes(resp, 200, "text/html; charset=utf-8", embed_file("../../web/index.html"));
        return true;
    }
    if p == "/web/app.css" {
        kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
        kboot_http::resp_set_header(resp, "Cache-Control", "public, max-age=300");
        kboot_http::resp_bytes(resp, 200, "text/css; charset=utf-8", embed_file("../../web/app.css"));
        return true;
    }
    if p == "/web/wallet-crypto.js" {
        kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
        kboot_http::resp_set_header(resp, "Cache-Control", "public, max-age=300");
        kboot_http::resp_bytes(resp, 200, "text/javascript; charset=utf-8", embed_file("../../web/wallet-crypto.js"));
        return true;
    }
    if p == "/web/app.js" {
        kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
        kboot_http::resp_set_header(resp, "Cache-Control", "public, max-age=300");
        kboot_http::resp_bytes(resp, 200, "text/javascript; charset=utf-8", embed_file("../../web/app.js"));
        return true;
    }
    if p == "/favicon.ico" {
        kboot_http::resp_set_header(resp, "X-Content-Type-Options", "nosniff");
        kboot_http::resp_set_header(resp, "Cache-Control", "public, max-age=86400");
        kboot_http::resp_bytes(resp, 200, "image/png", embed_file("../../assets/kchat-flat-128.png"));
        return true;
    }
    return false;
}
