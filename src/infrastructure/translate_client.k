// KChat Client Infrastructure Layer: Non-blocking Message Translation Client.
// Primary: Zhipu AI free GLM-4-Flash API (https://open.bigmodel.cn/api/paas/v4/chat/completions)
// when ZHIPU_API_KEY / Settings key is configured; seamless zero-config free fallback otherwise.

namespace translate_client;

import std;
import os;
import http.client;
import src.infrastructure.http_bridge;
import src.domain.translator;

const ZHIPU_ENDPOINT: const u8[:] = "https://open.bigmodel.cn/api/paas/v4/chat/completions";
const ZHIPU_DEFAULT_MODEL: const u8[:] = "glm-4-flash";

fn resolve_zhipu_key(pref_key: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let p = trim(pref_key);
    if p.len > 0 {
        out.append(p);
        return true;
    }
    var ev: u8[>..] = [];
    if env("ZHIPU_API_KEY", ev) && trim(ev[..]).len > 0 {
        out.append(trim(ev[..]));
        return true;
    }
    ev.clear();
    if env("BIGMODEL_API_KEY", ev) && trim(ev[..]).len > 0 {
        out.append(trim(ev[..]));
        return true;
    }
    return false;
}

fn call_zhipu(text: const u8[:], target_lang: i32, api_key: const u8[:],
              out_text: u8[>..]&, err_out: u8[>..]&,
              endpoint_override: const u8[:] = "", allow_local: bool = false) -> i32 {
    out_text.clear();
    err_out.clear();
    var model: u8[>..] = [];
    if !env("ZHIPU_MODEL", model) || trim(model[..]).len == 0 {
        model.clear();
        model.append(ZHIPU_DEFAULT_MODEL);
    }
    var payload: u8[>..] = [];
    translator::build_zhipu_request(text, target_lang, trim(model[..]), payload);

    var req = http::Request { .. };
    req.method.clear(); req.method.append("POST");
    req.url.clear(); req.url.append(if endpoint_override.len > 0 { endpoint_override } else { ZHIPU_ENDPOINT });
    req.allow_private = allow_local;
    req.follow_redirects = false;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 4000;
    req.timeout_ms = 12000;
    req.max_response_bytes = 262144;
    req.headers.append("Content-Type: application/json\r\nAccept: application/json\r\nAccept-Encoding: identity\r\n");
    if api_key.len > 0 {
        req.headers.append("Authorization: Bearer ");
        req.headers.append(api_key);
        req.headers.append("\r\n");
    }
    req.body.append(payload[..]);

    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    if !http_bridge::request(req, resp, herr) {
        let n = translator::utf8_safe_cap(herr[..], 128);
        if n > 0 { err_out.append(herr[0..n]); }
        return 0;
    }
    if resp.status >= 200 && resp.status < 300 {
        if translator::parse_zhipu_response(resp.body[..], out_text, err_out) {
            return 200;
        }
    } else {
        let _ = translator::parse_zhipu_response(resp.body[..], out_text, err_out);
    }
    return resp.status;
}

fn call_mymemory(text: const u8[:], target_lang: i32, out_text: u8[>..]&, err_out: u8[>..]&) -> bool {
    out_text.clear();
    err_out.clear();
    var enc: u8[>..] = [];
    translator::url_encode(text, enc, 480);
    if enc.len == 0 { return false; }
    let pair = if target_lang == translator::TARGET_FA {
        if find(text, "\xe4") >= 0 || find(text, "\xe5") >= 0 || find(text, "\xe6") >= 0 || find(text, "\xe7") >= 0 || find(text, "\xe8") >= 0 || find(text, "\xe9") >= 0 {
            "zh-CN%7Cfa"
        } else {
            "en%7Cfa"
        }
    } else if target_lang == translator::TARGET_EN {
        if find(text, "\xd8") >= 0 || find(text, "\xd9") >= 0 || find(text, "\xda") >= 0 || find(text, "\xdb") >= 0 {
            "fa%7Cen"
        } else {
            "zh-CN%7Cen"
        }
    } else {
        if find(text, "\xd8") >= 0 || find(text, "\xd9") >= 0 || find(text, "\xda") >= 0 || find(text, "\xdb") >= 0 {
            "fa%7Czh-CN"
        } else {
            "en%7Czh-CN"
        }
    };
    var url: u8[>..] = [];
    url.append("https://api.mymemory.translated.net/get?q=");
    url.append(enc[..]);
    url.append("&langpair=");
    url.append(pair);

    var req = http::Request { .. };
    req.method.clear(); req.method.append("GET");
    req.url.clear(); req.url.append(url[..]);
    req.allow_private = false;
    req.follow_redirects = true;
    req.use_env_proxy = true;
    req.connect_timeout_ms = 3500;
    req.timeout_ms = 8000;
    req.max_response_bytes = 131072;
    req.headers.append("Accept: application/json\r\nAccept-Encoding: identity\r\n");

    var resp = http::Response { .. };
    var herr: u8[>..] = [];
    if !http_bridge::request(req, resp, herr) || resp.status < 200 || resp.status >= 300 {
        let n = translator::utf8_safe_cap(herr[..], 128);
        if n > 0 { err_out.append(herr[0..n]); }
        return false;
    }
    return translator::parse_mymemory_response(resp.body[..], out_text);
}

fn translate(text: const u8[:], target_lang: i32, pref_key: const u8[:],
             out_text: u8[>..]&, provider_out: i32&, err_out: u8[>..]&,
             endpoint_override: const u8[:] = "", allow_local: bool = false) -> bool {
    out_text.clear();
    err_out.clear();
    provider_out = translator::PROVIDER_NONE;
    let body = trim(text);
    if body.len == 0 { return false; }

    var key: u8[>..] = [];
    let has_key = resolve_zhipu_key(pref_key, key);
    if has_key || endpoint_override.len > 0 {
        let status = call_zhipu(body, target_lang, key[..], out_text, err_out, endpoint_override, allow_local);
        if status == 200 && out_text.len > 0 {
            provider_out = translator::PROVIDER_ZHIPU;
            return true;
        }
        if status == 401 || status == 403 {
            if err_out.len == 0 { err_out.append("Invalid Zhipu API Key"); }
            return false;
        }
        if endpoint_override.len > 0 { return false; }
    }

    if call_mymemory(body, target_lang, out_text, err_out) && out_text.len > 0 {
        provider_out = translator::PROVIDER_FREE;
        return true;
    }
    return false;
}
