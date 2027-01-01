// KChat Client Infrastructure Layer: Concurrent Non-blocking Background HTTP Worker Pool.
// Keeps ALL WAN HTTP calls (health, KChat Wallet auth start & poll, bootstrap contacts/groups/settings,
// group settings & members, blocked users, sessions, user search) completely off the UI render loop
// so KUI springs and smooth scrolling stay locked at 60/120fps with zero main-thread freezes.

namespace async_net;

import std;
import os;
import json;
import sync;
import channel;
import src.domain.json_codec;
import src.domain.release_info;
import src.domain.link_preview;
import src.domain.translator;
import src.domain.voice;
import src.domain.thumbnail;
import src.infrastructure.api_client;
import src.infrastructure.push_host;
import src.infrastructure.device_vault;
import src.infrastructure.attachments;
import src.infrastructure.link_fetcher;
import src.infrastructure.translate_client;
import src.infrastructure.voice_client;
import src.infrastructure.dictation;
import ffi;
import kasr;
import src.infrastructure.updater;
import src.domain.qr_album;

// Request kinds
const REQ_SHUTDOWN:      i32 = 0;
const REQ_HEALTH:        i32 = 1;
const REQ_WALLET_POLL:   i32 = 2;
const REQ_SYNC_SETTINGS: i32 = 3;
const REQ_AUTH_START:    i32 = 4;
const REQ_GROUP_SYNC:    i32 = 5;
const REQ_BLOCKED:       i32 = 6;
const REQ_SESSIONS:      i32 = 7;
const REQ_CONTACTS:      i32 = 8;
const REQ_GROUPS:        i32 = 9;
const REQ_SETTINGS_PULL: i32 = 10;
const REQ_SEARCH_USERS:  i32 = 11;
const REQ_UPDATE_CHECK:  i32 = 12;
const REQ_UPDATE_APPLY:  i32 = 13;
const REQ_ATT_UPLOAD:    i32 = 14;
const REQ_ATT_PORTRAIT:  i32 = 15;
const REQ_ATT_DOWNLOAD:  i32 = 16;
const REQ_LINK_PREVIEW:  i32 = 17;
const REQ_TRANSLATE:     i32 = 18;
const REQ_VOICE_ASR:     i32 = 19;
const REQ_VOICE_DL:      i32 = 20;
const REQ_FEEDBACK: i32 = 22;
const REQ_SIGN_OUT_DEVICE: i32 = 23;
const REQ_SIGN_OUT_OTHERS: i32 = 24;
const REQ_FRIEND_APPLY: i32 = 25;
const REQ_FRIEND_CANCEL: i32 = 26;
const REQ_FRIEND_ACCEPT: i32 = 27;
const REQ_FRIEND_DECLINE: i32 = 28;
const REQ_FRIEND_REMOVE: i32 = 29;
const REQ_USER_BLOCK: i32 = 30;
const REQ_USER_UNBLOCK: i32 = 31;
const REQ_GROUP_ALIAS: i32 = 33;
const REQ_GROUP_NOTICE: i32 = 34;
const REQ_GROUP_TITLE: i32 = 35;
const REQ_GROUP_MUTE: i32 = 36;
const REQ_MEMBER_MUTE: i32 = 37;
const REQ_MEMBER_UNMUTE: i32 = 38;
const REQ_MEMBER_PROMOTE: i32 = 39;
const REQ_MEMBER_DEMOTE: i32 = 40;
const REQ_MEMBER_TRANSFER: i32 = 41;
const REQ_MEMBER_REMOVE: i32 = 42;
const REQ_LOGOUT: i32 = 32;
const REQ_NICKNAME: i32 = 43;
const REQ_WALLET_IMPORT: i32 = 44;
const REQ_PUSH_TOKEN: i32 = 45;
const REQ_RESTORE_SESSION: i32 = 46;
const REQ_QR_CREATE: i32 = 47;
const REQ_QR_POLL: i32 = 48;
const REQ_QR_SCAN: i32 = 49;
const REQ_QR_AUTHORIZE: i32 = 50;
const REQ_QR_CANCEL: i32 = 51;
const REQ_QR_ALBUM_DECODE: i32 = 52;
const REQ_PAY_WALLET: i32 = 53;

// Streamed response kinds (pure value packets — zero heap pointers crossed between threads)
const RESP_HEALTH:        i32 = 1;
const RESP_WALLET_POLL:   i32 = 2;
const RESP_SYNC_SETTINGS: i32 = 3;
const RESP_AUTH_START:    i32 = 4;
const RESP_GROUP_NOTICE:  i32 = 5;
const RESP_GROUP_MEMBER:  i32 = 6;
const RESP_BLOCKED_ITEM:  i32 = 7;
const RESP_SESSION_ITEM:  i32 = 8;
const RESP_FRIEND_ITEM:   i32 = 9;
const RESP_REQUEST_ITEM:  i32 = 10;
const RESP_ONLINE_ITEM:   i32 = 11;
const RESP_CONTACTS_DONE: i32 = 12;
const RESP_GROUP_ITEM:    i32 = 13;
const RESP_GROUPS_DONE:   i32 = 14;
const RESP_SETTINGS_PULL: i32 = 15;
const RESP_SEARCH_ITEM:   i32 = 16;
const RESP_SEARCH_DONE:   i32 = 17;
const RESP_UPDATE_CHECK:    i32 = 18;
const RESP_UPDATE_APPLY:    i32 = 19;
const RESP_UPDATE_PROGRESS: i32 = 20;
const RESP_ATT_UPLOAD:      i32 = 21;
const RESP_ATT_PORTRAIT:    i32 = 22;
const RESP_ATT_DOWNLOAD:    i32 = 23;
const RESP_ATT_PROGRESS:    i32 = 24;
const RESP_LINK_PREVIEW:    i32 = 25;
const RESP_TRANSLATE:       i32 = 26;
const RESP_FEEDBACK: i32 = 32;
const RESP_CONTACT_CHANGE: i32 = 33;
const RESP_GROUP_EDIT: i32 = 35;
const RESP_MEMBER_CHANGE: i32 = 36;
const RESP_LOGOUT: i32 = 34;
const RESP_NICKNAME: i32 = 37;
const RESP_WALLET_IMPORT: i32 = 38;
const RESP_PUSH_TOKEN: i32 = 39;
const RESP_RESTORE_SESSION: i32 = 40;
const RESP_QR_CREATE: i32 = 41;
const RESP_QR_POLL: i32 = 42;
const RESP_QR_SCAN: i32 = 43;
const RESP_QR_AUTHORIZE: i32 = 44;
const RESP_QR_CANCEL: i32 = 45;
const RESP_QR_ALBUM_DECODE: i32 = 46;
const RESP_PAY_BALANCE: i32 = 47;
const RESP_PAY_LEDGER: i32 = 48;

const UPD_STAGE_PREPARE:        i32 = 1;
const UPD_STAGE_DOWNLOAD:       i32 = 2;
const UPD_STAGE_VERIFY_INSTALL: i32 = 3;
const UPD_STAGE_DONE:           i32 = 4;

struct NetReq {
    auth_seq: i64 = 0,
    setup: bool = false,
    kind:       i32      = 0,
    seq:        i64      = 0,
    server_url: u8[..256] = "",
    app_key:    u8[..128] = "",
    auth_token: u8[..512] = "",
    arg1:       u8[..128] = "",
    arg2:       u8[..128] = "",
    arg3:       u8[..64]  = "",
    payload:    u8[..2000] = "",
}

struct NetResp {
    auth_seq: i64 = 0,
    kind:        i32                     = 0,
    seq:         i64                     = 0,
    ok:          bool                    = false,
    done:        bool                    = false,
    flag_a:      bool                    = false,
    flag_b:      bool                    = false,
    int_a:       i32                     = 0,
    int_b:       i32                     = 0,
    num_a:       i64                     = 0,
    server_url:  u8[..256]               = "",
    status:      u8[..64]                = "",
    arg1:        u8[..128]               = "",
    arg2:        u8[..256]               = "",
    registration_id: u8[..24]            = "",
    source_name: u8[..64]                = "",
    profile:     u8[..32]                = "",
    text:        u8[..512]               = "",
    err:         u8[..256]               = "",
    auth:        api_client::AuthResult  = api_client::AuthResult { .. },
    user:        api_client::UserItem    = api_client::UserItem { .. },
    group:       api_client::GroupItem   = api_client::GroupItem { .. },
    session:     api_client::SessionItem = api_client::SessionItem { .. },
}

struct UpdateReq {
    kind:            i32                        = 0,
    seq:             i64                        = 0,
    api_url:         u8[..256]                  = "",
    fallback_url:    u8[..256]                  = "",
    current_ver:     u8[..32]                   = "",
    install_target:  u8[..256]                  = "",
    // The blocking request channel uses a 4 KiB native task frame. Send
    // only install metadata back to the worker, never the Markdown body.
    target:               u8[..32]  = "",
    latest_version:       u8[..32]  = "",
    asset_name:           u8[..128] = "",
    asset_api_url:        u8[..256] = "",
    asset_browser_url:    u8[..256] = "",
    asset_size:           i64       = 0,
    checksum_api_url:     u8[..256] = "",
    checksum_browser_url: u8[..256] = "",
}

struct UpdateResp {
    kind:             i32                        = 0,
    seq:              i64                        = 0,
    ok:               bool                       = false,
    progress_pct:     i32                        = 0,
    progress_stage:   i32                        = 0,
    downloaded_bytes: i64                        = 0,
    total_bytes:      i64                        = 0,
    speed_bps:        i64                        = 0,
    err:              u8[..256]                  = "",
    release:          release_info::ReleaseCheck = release_info::ReleaseCheck { .. },
    update_apply:     updater::UpdateApplyResult = updater::UpdateApplyResult { .. },
}

struct AttReq {
    kind:         i32      = 0,
    seq:          i64      = 0,
    server_url:   u8[..256] = "",
    app_key:      u8[..128] = "",
    auth_token:   u8[..512] = "",
    target:       u8[..128] = "",
    channel:      i32      = 0,
    name:         u8[..128] = "",
    mid:          u8[..128] = "",
    size:         i64      = 0,
    image:        bool     = false,
    group_avatar: bool     = false,
    nickname:     u8[..128] = "",
    data_path:    u8[..256] = "",
    thumb_path:   u8[..256] = "",
    out_path:     u8[..256] = "",
}

struct AttResp {
    kind:         i32      = 0,
    seq:          i64      = 0,
    ok:           bool     = false,
    target:       u8[..128] = "",
    channel:      i32      = 0,
    name:         u8[..128] = "",
    mid:          u8[..128] = "",
    size:         i64      = 0,
    image:        bool     = false,
    group_avatar: bool     = false,
    file_ref:     u8[..128] = "",
    thumb_ref:    u8[..128] = "",
    thumb_w:      i64      = 0,
    thumb_h:      i64      = 0,
    out_path:     u8[..256] = "",
    err:          u8[..256] = "",
    progress_pct: i32       = 0,
    sent_bytes:   i64       = 0,
    total_bytes:  i64       = 0,
    speed_bps:    i64       = 0,
}

struct LinkReq {
    auth_seq: i64 = 0,
    kind:        i32       = 0,
    url:         u8[..512] = "",
    allow_local: bool      = false,
}

struct LinkResp {
    auth_seq: i64 = 0,
    kind:    i32                   = 0,
    preview: link_preview::Preview = link_preview::Preview { .. },
}

struct TranslateReq {
    auth_seq: i64 = 0,
    kind:        i32       = 0,
    msg_key:     u8[..128] = "",
    text:        u8[..2048] = "",
    target_lang: i32       = 0,
    api_key:     u8[..128] = "",
}

struct TranslateResp {
    auth_seq: i64 = 0,
    kind:        i32                     = 0,
    translation: translator::Translation = translator::Translation { .. },
}

const RESP_VOICE_ASR:         i32 = 27;
const RESP_VOICE_DL_PROGRESS: i32 = 28;
const RESP_VOICE_DL_DONE:     i32 = 29;

struct VoiceReq {
    kind:       i32               = 0,
    serial:     i64               = 0,
    model_idx:  i32               = 0,
    cancel_tok: sync::CancelToken = sync::cancel_token_none(),
    models_dir: u8[..256]         = "",
    auth_seq:   i64               = 0,
    backend:    i32               = voice::ENGINE_KASR,
    audio:      u64               = 0,
    size_bytes: i64               = 0,
    recording:  u8[..512]         = "",
    decoder:    u64               = 0,
    asset_reader: u64             = 0,
    lang_hint:  u8[..16]          = "",
    api_key:    u8[..128]         = "",
}

struct VoiceResp {
    auth_seq:    i64        = 0,
    kind:       i32        = 0,
    serial:     i64        = 0,
    model_idx:  i32        = 0,
    ok:         bool       = false,
    done_bytes: i64        = 0,
    total_bytes: i64       = 0,
    speed_bps:  i64        = 0,
    text:       u8[..2048] = "",
    err:        u8[..128]  = "",
}

struct Worker {
    started:         bool                         = false,
    tid_a:           i64                          = 0,
    tid_b:           i64                          = 0,
    tid_upd:         i64                          = 0,
    tid_att:         i64                          = 0,
    tid_link:        i64                          = 0,
    tid_tr:          i64                          = 0,
    tid_voice:       i64                          = 0,
    req_ch:          channel::Channel<NetReq>     = channel::Channel<NetReq> { id: 0 },
    resp_ch:         channel::Channel<NetResp>    = channel::Channel<NetResp> { id: 0 },
    upd_req_ch:      channel::Channel<UpdateReq>  = channel::Channel<UpdateReq> { id: 0 },
    upd_resp_ch:     channel::Channel<UpdateResp> = channel::Channel<UpdateResp> { id: 0 },
    att_req_ch:      channel::Channel<AttReq>     = channel::Channel<AttReq> { id: 0 },
    att_resp_ch:     channel::Channel<AttResp>    = channel::Channel<AttResp> { id: 0 },
    link_req_ch:     channel::Channel<LinkReq>    = channel::Channel<LinkReq> { id: 0 },
    link_resp_ch:    channel::Channel<LinkResp>   = channel::Channel<LinkResp> { id: 0 },
    tr_req_ch:       channel::Channel<TranslateReq>  = channel::Channel<TranslateReq> { id: 0 },
    tr_resp_ch:      channel::Channel<TranslateResp> = channel::Channel<TranslateResp> { id: 0 },
    voice_req_ch:    channel::Channel<VoiceReq>      = channel::Channel<VoiceReq> { id: 0 },
    voice_resp_ch:   channel::Channel<VoiceResp>     = channel::Channel<VoiceResp> { id: 0 },
    voice_dl_cancel: sync::CancelToken               = sync::cancel_token_none(),
    att_tmp_dir:     u8[..256]                    = "",
    health_seq:      i64                          = 0,
    auth_seq:        i64                          = 0,
    restore_seq:     i64                          = 0,
    group_seq:       i64                          = 0,
    contacts_seq:    i64                          = 0,
    groups_seq:      i64                          = 0,
    blocked_seq:     i64                          = 0,
    sessions_seq:    i64                          = 0,
    search_seq:      i64                          = 0,
    settings_seq: i64 = 0,
    push_seq: i64 = 0,
    nickname_seq: i64 = 0,
    wallet_import_seq: i64 = 0,
    group_edit_seq: i64 = 0,
    pay_wallet_seq: i64 = 0,
    member_change_seq: i64 = 0,
    feedback_seq: i64 = 0,
    contact_change_seq: i64 = 0,
    update_seq:      i64                          = 0,
    att_up_seq:      i64                          = 0,
    att_dl_seq:      i64                          = 0,
    health_inflight: bool                         = false,
    poll_inflight:   bool                         = false,
    qr_seq:          i64                          = 0,
    qr_poll_inflight: bool                        = false,
    qr_create_inflight: bool                      = false,
    auth_inflight:   bool                         = false,
    update_inflight: bool                         = false,
}

fn cpy64(dst: u8[..64]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 64 { 64 } else { src.len };
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 128 { 128 } else { src.len };
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 256 { 256 } else { src.len };
    if n > 0 { dst.append(src[0..n]); }
}

fn cpy512(dst: u8[..512]&, src: const u8[:]) {
    dst.clear();
    let n = if src.len > 512 { 512 } else { src.len };
    if n > 0 { dst.append(src[0..n]); }
}

fn reply_is_progress(kind: i32) -> bool
    ensures only_progress: !result || kind == RESP_UPDATE_PROGRESS || kind == RESP_ATT_PROGRESS || kind == RESP_VOICE_DL_PROGRESS
    ensures skip_redundant: result || (kind != RESP_UPDATE_PROGRESS && kind != RESP_ATT_PROGRESS && kind != RESP_VOICE_DL_PROGRESS)
{
    return kind == RESP_UPDATE_PROGRESS || kind == RESP_ATT_PROGRESS || kind == RESP_VOICE_DL_PROGRESS;
}

// Only dedicated workers may wait for capacity. The UI always posts and polls without waiting.
// Intermediate progress is replaceable. Every item and terminal reply stays in FIFO order.
fn deliver<T>(ch: channel::Channel<T>, reply: T) -> bool {
    if reply_is_progress(reply.kind) {
        return channel::try_send<T>(ch, reply) >= 0;
    }
    return channel::send_blocking<T>(ch, reply);
}

thread_fn net_worker(req_ch: channel::Channel<NetReq>, resp_ch: channel::Channel<NetResp>) {
    loop {
        var req, ok = channel::recv_blocking<NetReq>(req_ch);
        if !ok || req.kind == REQ_SHUTDOWN || channel::is_closed<NetReq>(req_ch) { break; }
        var err: u8[>..] = [];

        if req.kind == REQ_HEALTH {
            var resp = NetResp { kind: RESP_HEALTH, seq: req.seq, done: true, server_url: req.server_url, .. };
            resp.ok = api_client::health_check(req.server_url[..], err);
            cpy256(resp.err, err[..]);
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_RESTORE_SESSION {
            let client = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            var resp = NetResp { auth_seq:req.auth_seq, kind:RESP_RESTORE_SESSION, seq:req.seq, done:true,
                server_url:req.server_url, arg1:req.arg1, .. };
            var servers: api_client::StrItem[>..] = [];
            var nav_err: u8[>..] = [];
            resp.ok = api_client::navigator_servers(client, req.payload[..], servers, nav_err);
            if resp.ok {
                if servers.len > 0 { resp.arg2 = servers[0].val; }
                var profile = api_client::UserItem { .. };
                if api_client::get_user_info(client, req.arg1[..], profile, err) {
                    if profile.user_id[..] == req.arg1[..] { resp.user = profile; }
                } else if restore_rejected(err[..]) {
                    resp.ok = false;
                }
                if !resp.ok { resp.flag_a = restore_rejected(err[..]); }
            } else if restore_rejected(nav_err[..]) {
                // Explicit credential rejection from discovery: stop retrying and clear the session.
                resp.flag_a = true;
                cpy256(resp.err, nav_err[..]);
            } else {
                // Navigator discovery can fail on a non-auth error (503, proxy rewrite, unreachable
                // endpoint) while HTTPS API and credentials are still healthy. Confirm the session
                // with get_user_info before falling back to the saved WS hint. A fully offline
                // device fails both calls and keeps session.json while backing off in WAITING.
                var profile = api_client::UserItem { .. };
                var info_err: u8[>..] = [];
                let info_ok = api_client::get_user_info(client, req.arg1[..], profile, info_err);
                if info_ok && profile.user_id[..] == req.arg1[..] {
                    resp.ok = true;
                    resp.flag_a = false;
                    resp.user = profile;
                    // Keep resp.arg2 empty so activate_wallet_session uses saved ws_host or server_url.
                } else {
                    resp.ok = false;
                    if info_ok { resp.flag_a = false; } else { resp.flag_a = restore_rejected(info_err[..]); }
                    var detail: u8[>..] = [];
                    detail.append("nav: ");
                    detail.append(nav_err[..]);
                    detail.append(" | profile: ");
                    if info_ok { detail.append("user_id mismatch"); } else { detail.append(info_err[..]); }
                    cpy256(resp.err, detail[..]);
                }
            }
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_WALLET_IMPORT {
            defer secure_zero(req.arg2[..]);
            var resp = NetResp { auth_seq:req.auth_seq,kind:RESP_WALLET_IMPORT,seq:req.seq,done:true,.. };
            if req.payload.len > 148 {
                resp.ok = device_vault::import_backup_bytes(req.payload[148..],req.server_url[..],req.arg1[..],
                    req.arg3[..],req.payload[..148],req.arg2[..]);
            }
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_NICKNAME {
            var resp = NetResp { auth_seq:req.auth_seq,kind:RESP_NICKNAME,seq:req.seq,done:true,.. };
            let c = api_client::make_client(req.server_url[..],req.app_key[..],req.auth_token[..]);
            // Empty avatar means preserve the server's current portrait.
            resp.ok = api_client::update_profile(c,req.arg1[..],"",err);
            cpy256(resp.err,err[..]);
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_AUTH_START {
            defer secure_zero(req.arg2[..]);
            var resp = NetResp { kind: RESP_AUTH_START, seq: req.seq, done: true, server_url: req.server_url, .. };
            var setting = api_client::ServerSetting { .. };
            if !api_client::resolve_org(req.server_url[..], req.arg1[..], setting, err) {
                cpy256(resp.err, err[..]);
                if !deliver<NetResp>(resp_ch, resp) { return; }
                continue;
            }
            let base_api = api_client::make_client(req.server_url[..], setting.app_key[..], "");
            var ch = api_client::WalletChallenge { .. };
            if !api_client::wallet_challenge(base_api, ch, err) {
                cpy256(resp.err, err[..]);
                if !deliver<NetResp>(resp_ch, resp) { return; }
                continue;
            }
            if req.arg3.len > 0 {
                var address: u8[>..] = [];
                var pairing = false;
                if !device_vault::authenticate(base_api, ch, req.payload[..], req.arg1[..], req.arg3[..],
                                                req.arg2[..], req.setup, address, pairing, err) {
                    cpy256(resp.err, err[..]);
                    if !deliver<NetResp>(resp_ch, resp) { return; }
                    continue;
                }
                resp.flag_a = pairing;
                cpy64(resp.auth.address, address[..]);
            }
            resp.ok = true;
            cpy128(resp.arg1, setting.app_key[..]);
            if setting.ws_servers.len > 0 { cpy256(resp.arg2, setting.ws_servers[0].val[..]); }
            else { cpy256(resp.arg2, req.server_url[..]); }
            cpy64(resp.status, ch.challenge_id[..]);
            cpy512(resp.text, ch.poll_secret[..]);
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_WALLET_POLL {
            var resp = NetResp { kind: RESP_WALLET_POLL, seq: req.seq, done: true, server_url: req.server_url, .. };
            let c = api_client::make_client(req.server_url[..], req.app_key[..], "");
            var status: u8[>..] = [];
            resp.ok = api_client::wallet_poll(c, req.arg1[..], req.arg2[..], status, resp.auth, err, req.arg3[..],req.payload[..]);
            cpy64(resp.status, status[..]);
            cpy256(resp.err, err[..]);
            // Resolve navigator WS server off the UI thread as soon as wallet authorizes!
            if resp.ok && status[..] == "authorized" && resp.auth.kchat_token.len > 0 {
                let authed_api = api_client::make_client(req.server_url[..], req.app_key[..], resp.auth.authorization[..]);
                var nav_servers: api_client::StrItem[>..] = [];
                var nerr: u8[>..] = [];
                if api_client::navigator_servers(authed_api, resp.auth.kchat_token[..], nav_servers, nerr) && nav_servers.len > 0 {
                    cpy256(resp.arg2, nav_servers[0].val[..]);
                }
            }
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_QR_CREATE {
            var resp = NetResp { kind: RESP_QR_CREATE, seq: req.seq, done: true, server_url: req.server_url, .. };
            var setting = api_client::ServerSetting { .. };
            if !api_client::resolve_org(req.server_url[..], req.arg1[..], setting, err) {
                cpy256(resp.err, err[..]);
                if !deliver<NetResp>(resp_ch, resp) { return; }
                continue;
            }
            let c = api_client::make_client(req.server_url[..], setting.app_key[..], "");
            var ticket: u8[>..] = [];
            var secret: u8[>..] = [];
            var payload: u8[>..] = [];
            var origin: u8[>..] = [];
            resp.ok = api_client::qr_create(c, "KChat Desktop", ticket, secret, payload, origin, err);
            cpy128(resp.arg1, setting.app_key[..]);
            cpy256(resp.arg2, origin[..]);
            cpy64(resp.status, ticket[..]);
            cpy64(resp.source_name, secret[..]);
            cpy512(resp.text, payload[..]);
            cpy256(resp.err, err[..]);
            secure_zero(secret[..]);
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_QR_POLL {
            defer secure_zero(req.arg2[..]);
            var resp = NetResp { kind: RESP_QR_POLL, seq: req.seq, done: true, server_url: req.server_url, .. };
            cpy128(resp.arg1, req.arg1[..]);
            let c = api_client::make_client(req.server_url[..], req.app_key[..], "");
            var status: u8[>..] = [];
            resp.ok = api_client::qr_poll(c, req.arg1[..], req.arg2[..], req.arg3[..] == "cancel", status, resp.auth, err);
            cpy64(resp.status, status[..]);
            cpy256(resp.err, err[..]);
            if resp.ok && status[..] == "authorized" && resp.auth.kchat_token.len > 0 {
                let authed = api_client::make_client(req.server_url[..], req.app_key[..], resp.auth.authorization[..]);
                var nav_servers: api_client::StrItem[>..] = [];
                var nerr: u8[>..] = [];
                if api_client::navigator_servers(authed, resp.auth.kchat_token[..], nav_servers, nerr) && nav_servers.len > 0 {
                    cpy256(resp.arg2, nav_servers[0].val[..]);
                }
            }
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_QR_ALBUM_DECODE {
            var resp = NetResp { kind: RESP_QR_ALBUM_DECODE, seq: req.seq, done: true, .. };
            var bytes: u8[>..] = [];
            var text: u8[>..] = [];
            let path = req.payload[..];
            if path.len > 0 && read_file(path, bytes) && qr_album::recognize(bytes[..], text) {
                resp.ok = true;
                cpy512(resp.text, text[..]);
            } else {
                cpy256(resp.err, "qr album decode failed");
            }
            if path.len > 0 { let _ = os::delete_file(path); }
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_QR_SCAN || req.kind == REQ_QR_AUTHORIZE || req.kind == REQ_QR_CANCEL {
            var resp = NetResp { kind: if req.kind == REQ_QR_SCAN { RESP_QR_SCAN } else if req.kind == REQ_QR_AUTHORIZE { RESP_QR_AUTHORIZE } else { RESP_QR_CANCEL }, seq: req.seq, done: true, .. };
            cpy128(resp.arg1, req.arg1[..]);
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            if req.kind == REQ_QR_SCAN {
                var device: u8[>..] = [];
                var origin: u8[>..] = [];
                var expires: i64 = 0;
                resp.ok = api_client::qr_scan(c, req.arg1[..], device, origin, expires, err);
                cpy64(resp.source_name, device[..]);
                cpy256(resp.arg2, origin[..]);
                resp.num_a = expires;
            } else if req.kind == REQ_QR_AUTHORIZE {
                resp.ok = api_client::qr_authorize(c, req.arg1[..], err);
            } else {
                resp.ok = api_client::qr_cancel(c, req.arg1[..], err);
            }
            cpy256(resp.err, err[..]);
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_PAY_WALLET {
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            var body: u8[>..] = [];
            var new_etag: u8[>..] = [];
            var not_mod = false;
            var ok = api_client::pay_wallet_conditional(c, req.arg1[..], body, new_etag, not_mod, err);
            var total_usd_cents: i64 = -1;
            if ok && !not_mod {
                var nodes: json::Node[>..] = [];
                var dec: u8[>..] = [];
                let root, perr = json::parse(body[..], nodes, dec);
                if perr.len == 0 && root {
                    let data = json::member(root, "data");
                    if data {
                        total_usd_cents = json_codec::j_i64(data, "total_usd_cents", -1);
                        let bals = json::member(data, "balances");
                        if bals {
                            json::each(bals) { b =>
                                let aid = json_codec::j_i64(b, "asset_id", -1);
                                if aid >= 0 && aid < 6 {
                                    var br = NetResp {
                                        auth_seq: req.auth_seq, kind: RESP_PAY_BALANCE, seq: req.seq,
                                        ok: true, done: false, int_a: aid as! i32,
                                        num_a: json_codec::j_i64(b, "available_minor", 0), ..
                                    };
                                    var lks: u8[>..] = [];
                                    format(lks, json_codec::j_i64(b, "locked_minor", 0));
                                    cpy64(br.status, lks[..]);
                                    var pms: u8[>..] = [];
                                    format(pms, json_codec::j_i64(b, "usd_price_micro", -1));
                                    cpy128(br.arg1, pms[..]);
                                    var ucs: u8[>..] = [];
                                    format(ucs, json_codec::j_i64(b, "usd_cents", -1));
                                    cpy256(br.arg2, ucs[..]);
                                    let _ = deliver<NetResp>(resp_ch, br);
                                }
                            };
                        }
                        let led = json::member(data, "ledger");
                        if led {
                            json::each(led) { row =>
                                var lr = NetResp {
                                    auth_seq: req.auth_seq, kind: RESP_PAY_LEDGER, seq: req.seq,
                                    ok: true, done: false,
                                    int_a: json_codec::j_i64(row, "asset_id", 0) as! i32,
                                    num_a: json_codec::j_i64(row, "delta_available", 0), ..
                                };
                                var s: u8[>..] = [];
                                json_codec::j_str_def(row, "entry_id", "", s); cpy128(lr.arg1, s[..]);
                                json_codec::j_str_def(row, "kind", "", s); cpy64(lr.status, s[..]);
                                json_codec::j_str_def(row, "ref_id", "", s); cpy256(lr.arg2, s[..]);
                                let _ = deliver<NetResp>(resp_ch, lr);
                            };
                        }
                    }
                } else { ok = false; }
            }
            var fin = NetResp {
                auth_seq: req.auth_seq, kind: RESP_PAY_BALANCE, seq: req.seq,
                ok: ok, done: true, flag_a: not_mod, num_a: total_usd_cents, ..
            };
            cpy64(fin.status, new_etag[..]);
            cpy256(fin.err, err[..]);
            if !deliver<NetResp>(resp_ch, fin) { return; }

        } else if req.kind >= REQ_FRIEND_APPLY && req.kind <= REQ_USER_UNBLOCK {
            let c = api_client::make_client(req.server_url[..],req.app_key[..],req.auth_token[..]);
            let uid = req.arg1[..];
            var resp = NetResp { kind:RESP_CONTACT_CHANGE, seq:req.seq, done:true, int_a:req.kind, arg1:req.arg1, .. };
            if req.kind == REQ_FRIEND_APPLY { resp.ok = api_client::apply_friend(c,uid,err,req.payload[..]); }
            else if req.kind == REQ_FRIEND_CANCEL { resp.ok = api_client::cancel_friend_apply(c,uid,err); }
            else if req.kind == REQ_FRIEND_ACCEPT || req.kind == REQ_FRIEND_DECLINE {
                resp.ok = api_client::confirm_friend(c,uid,req.kind == REQ_FRIEND_ACCEPT,err);
            } else if req.kind == REQ_FRIEND_REMOVE { resp.ok = api_client::delete_friend(c,uid,err); }
            else if req.kind == REQ_USER_BLOCK { resp.ok = api_client::block_user(c,uid,err); }
            else if req.kind == REQ_USER_UNBLOCK { resp.ok = api_client::unblock_user(c,uid,err); }
            if !deliver<NetResp>(resp_ch,resp) { return; }
        } else if req.kind >= REQ_MEMBER_MUTE && req.kind <= REQ_MEMBER_REMOVE {
            let c = api_client::make_client(req.server_url[..],req.app_key[..],req.auth_token[..]);
            let gid = req.arg1[..];
            let uid = req.arg2[..];
            var resp = NetResp { kind:RESP_MEMBER_CHANGE,seq:req.seq,done:true,int_a:req.kind,arg1:req.arg1,.. };
            cpy256(resp.arg2,uid);
            if req.kind == REQ_MEMBER_MUTE || req.kind == REQ_MEMBER_UNMUTE {
                resp.ok = api_client::set_member_mute(c,gid,uid,req.kind == REQ_MEMBER_MUTE,if req.kind == REQ_MEMBER_MUTE { 600 } else { 0 },err);
            } else if req.kind == REQ_MEMBER_PROMOTE || req.kind == REQ_MEMBER_DEMOTE {
                resp.ok = api_client::set_group_admin(c,gid,uid,req.kind == REQ_MEMBER_PROMOTE,err);
            } else if req.kind == REQ_MEMBER_TRANSFER { resp.ok = api_client::transfer_group_owner(c,gid,uid,err); }
            else if req.kind == REQ_MEMBER_REMOVE { resp.ok = api_client::kick_group_member(c,gid,uid,err); }
            if !deliver<NetResp>(resp_ch,resp) { return; }
        } else if req.kind >= REQ_GROUP_ALIAS && req.kind <= REQ_GROUP_MUTE {
            let c = api_client::make_client(req.server_url[..],req.app_key[..],req.auth_token[..]);
            var resp = NetResp { kind:RESP_GROUP_EDIT, seq:req.seq, done:true, int_a:req.kind, arg1:req.arg1, .. };
            if req.kind == REQ_GROUP_TITLE { resp.ok = api_client::update_group(c,req.arg1[..],req.payload[..],"",err); }
            else if req.kind == REQ_GROUP_MUTE { resp.ok = api_client::set_group_mute(c,req.arg1[..],req.payload[..] == "1",err); }
            else if req.kind == REQ_GROUP_NOTICE { resp.ok = api_client::set_group_announcement(c,req.arg1[..],req.payload[..],err); }
            else { resp.ok = api_client::set_member_display_name(c,req.arg1[..],"",req.payload[..],err); }
            if !deliver<NetResp>(resp_ch,resp) { return; }
        } else if req.kind == REQ_FEEDBACK {
            var resp = NetResp { kind: RESP_FEEDBACK, seq: req.seq, done: true, server_url: req.server_url, arg1: req.arg1, .. };
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            resp.ok = api_client::submit_feedback(c, req.payload[..], err);
            cpy256(resp.err, err[..]);
            if !deliver<NetResp>(resp_ch, resp) { return; }
        } else if req.kind == REQ_LOGOUT {
            let c = api_client::make_client(req.server_url[..],req.app_key[..],req.auth_token[..]);
            let revoked = api_client::logout_server(c,err);
            if !deliver<NetResp>(resp_ch,NetResp { kind:RESP_LOGOUT,seq:req.seq,ok:revoked,done:true,.. }) { return; }
        } else if req.kind == REQ_PUSH_TOKEN {
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            // The request frame is limited to 4 KiB. Read the token in
            // the worker, only if the consent, owner and digest still match.
            var token: u8[>..] = [];
            var valid = req.arg1.len == 0;
            if !valid {
                var value: u8[>..] = [];
                var digest: u8[>..] = [];
                if push_host::consented(req.payload[..], req.arg2[..]) &&
                   push_host::read(req.payload[..], "status", 32, value) && value[..] == "ready" &&
                   push_host::read(req.payload[..], "token", 4096, token) {
                    updater::compute_sha256_hex(token[..], digest);
                    valid = digest[..] == req.arg1[..];
                }
            }
            var registration_id: u8[..24] = "";
            let ok = valid && api_client::update_push_token(c, token[..], registration_id, err);
            if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_PUSH_TOKEN, auth_seq: req.auth_seq,
                seq: req.seq, done: true, ok: ok, registration_id: registration_id, .. }) { return; }
        } else if req.kind == REQ_SYNC_SETTINGS {
            var resp = NetResp { auth_seq:req.auth_seq,kind: RESP_SYNC_SETTINGS, seq: req.seq,  done: true, .. };
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            resp.ok = api_client::set_user_settings(c, req.payload[..], err);
            cpy256(resp.err, err[..]);
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_GROUP_SYNC {
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            var ann: u8[>..] = [];
            var role: i32 = -1;
            var silent = false;
            let ok_set = api_client::group_settings(c, req.arg1[..], ann, role, silent, err);
            var nresp = NetResp { kind: RESP_GROUP_NOTICE, seq: req.seq, ok: ok_set, done: true, flag_a: silent, int_a: role, .. };
            cpy128(nresp.arg1, req.arg1[..]);
            cpy512(nresp.text, ann[..]);
            if !deliver<NetResp>(resp_ch, nresp) { return; }

            var members: api_client::UserItem[>..] = [];
            let ok_mem = api_client::list_group_members(c, req.arg1[..], members, err);
            if ok_mem {
                for m in members {
                    var mr = NetResp { kind: RESP_GROUP_MEMBER, seq: req.seq, ok: true, done: false, user: m, .. };
                    cpy128(mr.arg1, req.arg1[..]);
                    if !deliver<NetResp>(resp_ch, mr) { return; }
                }
            }
            var mdone = NetResp { kind: RESP_GROUP_MEMBER, seq: req.seq, ok: ok_mem, done: true, .. };
            cpy128(mdone.arg1, req.arg1[..]);
            if !deliver<NetResp>(resp_ch, mdone) { return; }

        } else if req.kind == REQ_BLOCKED {
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            var blocked: api_client::UserItem[>..] = [];
            let ok_b = api_client::list_blocked_users(c, blocked, err);
            if ok_b {
                for u in blocked {
                    if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_BLOCKED_ITEM, seq: req.seq, ok: true, done: false, user: u, .. }) { return; }
                }
            }
            if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_BLOCKED_ITEM, seq: req.seq, ok: ok_b, done: true, .. }) { return; }

        } else if req.kind == REQ_SESSIONS || req.kind == REQ_SIGN_OUT_DEVICE || req.kind == REQ_SIGN_OUT_OTHERS {
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            // Refresh even after a lost response. Never infer success solely from a list change.
            var signed_out = false;
            if req.kind != REQ_SESSIONS {
                signed_out = api_client::revoke_session(c,req.arg3[..],req.kind == REQ_SIGN_OUT_OTHERS,err);
                err.clear();
            }
            var sess: api_client::SessionItem[>..] = [];
            let ok_s = api_client::list_sessions(c, sess, err);
            if ok_s {
                for s in sess {
                    if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_SESSION_ITEM, seq: req.seq, ok: true, done: false, session: s, .. }) { return; }
                }
            }
            if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_SESSION_ITEM, seq: req.seq, ok: ok_s, done: true, flag_a: signed_out, .. }) { return; }

        } else if req.kind == REQ_CONTACTS {
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            var friends: api_client::UserItem[>..] = [];
            var pending: api_client::UserItem[>..] = [];
            let ok_f = api_client::list_friends(c, friends, err);
            let ok_r = api_client::list_requests(c, pending, err);
            // An unavailable request list must not replace the last successful snapshot with an empty one.
            let ok_c = ok_f && ok_r;
            if ok_f {
                for f in friends {
                    if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_FRIEND_ITEM, seq: req.seq, ok: true, done: false, user: f, .. }) { return; }
                }
                if ok_r {
                    for r in pending {
                        if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_REQUEST_ITEM, seq: req.seq, ok: true, done: false, user: r, .. }) { return; }
                    }
                }
            }
            // Deliver friends/remarks immediately without blocking behind online-status round-trip
            if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_CONTACTS_DONE, seq: req.seq, ok: ok_c, done: true, .. }) { return; }
            if ok_f && friends.len > 0 {
                var uids: api_client::StrItem[>..] = [];
                for f in friends { uids.push(api_client::make_str_item(f.user_id[..])); }
                var onl: api_client::OnlineItem[>..] = [];
                if api_client::query_online_status(c, uids[..], onl, err) {
                    for o in onl {
                        var orsp = NetResp { kind: RESP_ONLINE_ITEM, seq: req.seq, ok: true, flag_a: o.is_online, .. };
                        cpy128(orsp.arg1, o.user_id[..]);
                        if !deliver<NetResp>(resp_ch, orsp) { return; }
                    }
                }
            }

        } else if req.kind == REQ_GROUPS {
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            var grps: api_client::GroupItem[>..] = [];
            let ok_g = api_client::list_my_groups(c, grps, err);
            if ok_g {
                for g in grps {
                    if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_GROUP_ITEM, seq: req.seq, ok: true, done: false, group: g, .. }) { return; }
                }
            }
            if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_GROUPS_DONE, seq: req.seq, ok: ok_g, done: true, .. }) { return; }

        } else if req.kind == REQ_SETTINGS_PULL {
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            var raw: u8[>..] = [];
            let ok_p = api_client::get_user_settings(c, raw, err);
            var resp = NetResp { auth_seq:req.auth_seq,kind: RESP_SETTINGS_PULL, seq: req.seq,  ok: ok_p && raw.len <= 512, done: true, .. };
            if resp.ok { cpy512(resp.text, raw[..]); }
            if !deliver<NetResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_SEARCH_USERS {
            let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);
            var found: api_client::UserItem[>..] = [];
            let ok_u = api_client::search_users(c, req.arg1[..], found, err);
            if ok_u {
                for u in found {
                    if !deliver<NetResp>(resp_ch, NetResp { kind: RESP_SEARCH_ITEM, seq: req.seq, ok: true, done: false, user: u, .. }) { return; }
                }
            }
            var done_r = NetResp { kind: RESP_SEARCH_DONE, seq: req.seq, ok: ok_u, done: true, .. };
            cpy256(done_r.err, err[..]);
            if !deliver<NetResp>(resp_ch, done_r) { return; }


        }
    }
}

thread_fn update_worker(req_ch: channel::Channel<UpdateReq>, resp_ch: channel::Channel<UpdateResp>) {
    loop {
        let req, ok = channel::recv_blocking<UpdateReq>(req_ch);
        if !ok || req.kind == REQ_SHUTDOWN || channel::is_closed<UpdateReq>(req_ch) { break; }
        var err: u8[>..] = [];
        if req.kind == REQ_UPDATE_CHECK {
            var resp = UpdateResp { kind: RESP_UPDATE_CHECK, seq: req.seq, .. };
            resp.ok = updater::check_latest(resp.release, err, req.current_ver[..], req.api_url[..], "", req.fallback_url[..]);
            cpy256(resp.err, err[..]);
            if !deliver<UpdateResp>(resp_ch, resp) { return; }
        } else if req.kind == REQ_UPDATE_APPLY {
            var resp = UpdateResp { kind: RESP_UPDATE_APPLY, seq: req.seq, .. };
            release_info::cpy32(resp.update_apply.new_version, req.latest_version[..]);
            if release_info::is_mobile_package_asset(req.asset_name[..]) {
                let _ = deliver<UpdateResp>(resp_ch, UpdateResp {
                    kind: RESP_UPDATE_PROGRESS, seq: req.seq, ok: true,
                    progress_pct: 5, progress_stage: UPD_STAGE_PREPARE,
                    total_bytes: req.asset_size, ..
                });
                let dest_dir = if req.install_target.len > 0 { req.install_target[..] } else { "/tmp" };
                let asset = release_info::ReleaseCheck {
                    latest_version: req.latest_version, target: req.target, asset_name: req.asset_name,
                    asset_api_url: req.asset_api_url, asset_browser_url: req.asset_browser_url, asset_size: req.asset_size,
                    checksum_api_url: req.checksum_api_url, checksum_browser_url: req.checksum_browser_url, ..
                };
                var package_path: u8[>..] = [];
                var sha_hex: u8[>..] = [];
                let _ = deliver<UpdateResp>(resp_ch, UpdateResp {
                    kind: RESP_UPDATE_PROGRESS, seq: req.seq, ok: true,
                    progress_pct: 12, progress_stage: UPD_STAGE_DOWNLOAD,
                    total_bytes: req.asset_size, ..
                });
                if !updater::download_and_verify_mobile(asset, dest_dir, package_path, sha_hex, err) {
                    cpy256(resp.update_apply.err, err[..]);
                    cpy256(resp.err, err[..]);
                    if !deliver<UpdateResp>(resp_ch, resp) { return; }
                    continue;
                }
                updater::cpy512(resp.update_apply.staged_path, package_path[..]);
                release_info::cpy64(resp.update_apply.sha256, sha_hex[..]);
                resp.update_apply.ok = true;
                resp.ok = true;
                let _ = deliver<UpdateResp>(resp_ch, UpdateResp {
                    kind: RESP_UPDATE_PROGRESS, seq: req.seq, ok: true,
                    progress_pct: 100, progress_stage: UPD_STAGE_DONE,
                    downloaded_bytes: req.asset_size, total_bytes: req.asset_size, ..
                });
                if !deliver<UpdateResp>(resp_ch, resp) { return; }
                continue;
            }
            let _ = deliver<UpdateResp>(resp_ch, UpdateResp {
                kind: RESP_UPDATE_PROGRESS, seq: req.seq, ok: true,
                progress_pct: 12, progress_stage: UPD_STAGE_PREPARE, ..
            });

            var target_path: u8[>..] = [];
            var is_app = false;
            var have_target = false;
            if req.install_target.len > 0 {
                target_path.append(req.install_target[..]);
                is_app = ends_with(req.install_target[..], ".app");
                have_target = true;
            } else {
                have_target = updater::detect_self_install_target(target_path, is_app);
            }
            if !have_target {
                cpy256(resp.update_apply.err, "could not resolve current KChat install path");
                cpy256(resp.err, resp.update_apply.err[..]);
                if !deliver<UpdateResp>(resp_ch, resp) { return; }
                continue;
            }
            updater::cpy512(resp.update_apply.installed_path, target_path[..]);
            resp.update_apply.is_app_bundle = is_app;

            var stage_dir: u8[>..] = [];
            if !os::create_temp_dir("kchat-upd-", stage_dir) {
                cpy256(resp.update_apply.err, "failed to create temp update directory");
                cpy256(resp.err, resp.update_apply.err[..]);
                if !deliver<UpdateResp>(resp_ch, resp) { return; }
                continue;
            }
            defer { let _ = os::remove_dir_all(stage_dir[..]); };

            let _ = deliver<UpdateResp>(resp_ch, UpdateResp {
                kind: RESP_UPDATE_PROGRESS, seq: req.seq, ok: true,
                progress_pct: 5, progress_stage: UPD_STAGE_PREPARE,
                total_bytes: req.asset_size, ..
            });
            var archive_path: u8[>..] = [];
            var sha_hex: u8[>..] = [];
            var last_dl: i64 = 0;
            var last_tot: i64 = req.asset_size;
            var last_bps: i64 = 0;
            let asset = release_info::ReleaseCheck {
                latest_version: req.latest_version, asset_name: req.asset_name,
                asset_api_url: req.asset_api_url, asset_browser_url: req.asset_browser_url, asset_size: req.asset_size,
                checksum_api_url: req.checksum_api_url, checksum_browser_url: req.checksum_browser_url, ..
            };
            let ok_dl = updater::download_and_verify_progress(asset, stage_dir[..], archive_path, sha_hex, err) { dl, tot, bps =>
                last_dl = dl;
                if tot > 0 { last_tot = tot; }
                last_bps = bps;
                let pct: i32 = if last_tot > 0 {
                    let raw_p = 8 + ((dl * 77) / last_tot);
                    (if raw_p > 85 { 85 } else if raw_p < 8 { 8 } else { raw_p }) as! i32
                } else { 30 };
                let _ = deliver<UpdateResp>(resp_ch, UpdateResp {
                    kind: RESP_UPDATE_PROGRESS, seq: req.seq, ok: true,
                    progress_pct: pct, progress_stage: UPD_STAGE_DOWNLOAD,
                    downloaded_bytes: dl, total_bytes: last_tot, speed_bps: bps, ..
                });
            };
            if !ok_dl {
                cpy256(resp.update_apply.err, err[..]);
                cpy256(resp.err, err[..]);
                if !deliver<UpdateResp>(resp_ch, resp) { return; }
                continue;
            }
            release_info::cpy64(resp.update_apply.sha256, sha_hex[..]);

            let _ = deliver<UpdateResp>(resp_ch, UpdateResp {
                kind: RESP_UPDATE_PROGRESS, seq: req.seq, ok: true,
                progress_pct: 90, progress_stage: UPD_STAGE_VERIFY_INSTALL,
                downloaded_bytes: last_dl, total_bytes: last_tot, speed_bps: last_bps, ..
            });
            if !updater::install_archive_in_place(archive_path[..], stage_dir[..], target_path[..], is_app, err) {
                cpy256(resp.update_apply.err, err[..]);
                cpy256(resp.err, err[..]);
                if !deliver<UpdateResp>(resp_ch, resp) { return; }
                continue;
            }
            resp.update_apply.ok = true;
            resp.ok = true;
            let _ = deliver<UpdateResp>(resp_ch, UpdateResp {
                kind: RESP_UPDATE_PROGRESS, seq: req.seq, ok: true,
                progress_pct: 100, progress_stage: UPD_STAGE_DONE,
                downloaded_bytes: last_dl, total_bytes: last_tot, speed_bps: last_bps, ..
            });
            if !deliver<UpdateResp>(resp_ch, resp) { return; }
        }
    }
}

thread_fn att_worker(req_ch: channel::Channel<AttReq>, resp_ch: channel::Channel<AttResp>) {
    loop {
        let req, ok = channel::recv_blocking<AttReq>(req_ch);
        if !ok || req.kind == REQ_SHUTDOWN || channel::is_closed<AttReq>(req_ch) { break; }
        let c = api_client::make_client(req.server_url[..], req.app_key[..], req.auth_token[..]);

        if req.kind == REQ_ATT_UPLOAD {
            var resp = AttResp {
                kind: RESP_ATT_UPLOAD, seq: req.seq, target: req.target, channel: req.channel,
                name: req.name, mid: req.mid, image: req.image, ..
            };
            var data: u8[>..] = [];
            // Forwarding needs a fresh upload reference for the recipient.
            let read_ok = if req.mid.len > 0 { attachments::download(c, req.mid[..], req.size, data) }
                else { req.data_path.len > 0 && read_file(req.data_path[..], data) && data.len > 0 };
            if req.data_path.len > 0 { let _ = os::delete_file(req.data_path[..]); }
            var thumb: u8[>..] = [];
            let has_thumb = req.thumb_path.len > 0 && read_file(req.thumb_path[..], thumb) && thumb.len > 0;
            if req.thumb_path.len > 0 { let _ = os::delete_file(req.thumb_path[..]); }
            if read_ok {
                let total_all = data.len + (if req.image && has_thumb { thumb.len } else { 0 });
                var file_ref: u8[>..] = [];
                let up_ok = attachments::upload_stream(c, data[..], file_ref) { sent, tot, bps =>
                    let _ = tot;
                    let clamped_sent = if sent < 0 { 0 } else if sent > total_all { total_all } else { sent };
                    let pct: i32 = if total_all > 0 && total_all <= attachments::LIMIT {
                        attachments::upload_progress_pct(clamped_sent, total_all, 2, 95)
                    } else { 50 };
                    let _ = deliver<AttResp>(resp_ch, AttResp {
                        kind: RESP_ATT_PROGRESS, seq: req.seq, ok: true,
                        target: req.target, channel: req.channel, name: req.name, image: req.image,
                        progress_pct: pct, sent_bytes: clamped_sent, total_bytes: total_all, speed_bps: bps, ..
                    });
                };
                if up_ok {
                    resp.size = data.len;
                    cpy128(resp.file_ref, file_ref[..]);
                    if req.image && has_thumb {
                        let tw, th = thumbnail::dimensions(thumb[..]);
                        if tw > 0 {
                            var th_ref: u8[>..] = [];
                            let th_ok = attachments::upload_stream(c, thumb[..], th_ref) { sent, tot, bps =>
                                let _ = tot;
                                let comb = data.len + sent;
                                let clamped_comb = if comb < 0 { 0 } else if comb > total_all { total_all } else { comb };
                                let pct: i32 = if total_all > 0 && total_all <= attachments::LIMIT {
                                    attachments::upload_progress_pct(clamped_comb, total_all, 95, 99)
                                } else { 98 };
                                let _ = deliver<AttResp>(resp_ch, AttResp {
                                    kind: RESP_ATT_PROGRESS, seq: req.seq, ok: true,
                                    target: req.target, channel: req.channel, name: req.name, image: req.image,
                                    progress_pct: pct, sent_bytes: clamped_comb, total_bytes: total_all, speed_bps: bps, ..
                                });
                            };
                            if th_ok {
                                cpy128(resp.thumb_ref, th_ref[..]);
                                resp.thumb_w = tw;
                                resp.thumb_h = th;
                            }
                        }
                    }
                    resp.ok = true;
                }
            }
            if !deliver<AttResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_ATT_PORTRAIT {
            var resp = AttResp {
                kind: RESP_ATT_PORTRAIT, seq: req.seq, target: req.target, channel: req.channel,
                group_avatar: req.group_avatar, ..
            };
            var thumb: u8[>..] = [];
            let read_ok = req.thumb_path.len > 0 && read_file(req.thumb_path[..], thumb) && thumb.len > 0;
            if req.thumb_path.len > 0 { let _ = os::delete_file(req.thumb_path[..]); }
            if read_ok {
                let w, h = thumbnail::dimensions(thumb[..]);
                if w > 0 && w == h && w <= 144 {
                    var key: u8[>..] = [];
                    var err: u8[>..] = [];
                    if attachments::upload(c, thumb[..], key) && key.len > 11 {
                        let ref = str("portrait:", key[11..]);
                        if req.group_avatar {
                            if api_client::update_group(c, req.target[..], "", ref, err) {
                                cpy128(resp.file_ref, ref);
                                resp.ok = true;
                            }
                        } else {
                            if api_client::update_profile(c, req.nickname[..], ref, err) {
                                cpy128(resp.file_ref, ref);
                                resp.ok = true;
                            }
                        }
                        cpy256(resp.err, err[..]);
                    }
                }
            }
            if !deliver<AttResp>(resp_ch, resp) { return; }

        } else if req.kind == REQ_ATT_DOWNLOAD {
            var resp = AttResp {
                kind: RESP_ATT_DOWNLOAD, seq: req.seq, name: req.name, mid: req.mid,
                size: req.size, image: req.image, out_path: req.out_path, ..
            };
            var data: u8[>..] = [];
            if req.out_path.len > 0 && attachments::download(c, req.mid[..], req.size, data) {
                if write_file(req.out_path[..], data[..]) {
                    resp.ok = true;
                }
            }
            if !deliver<AttResp>(resp_ch, resp) { return; }
        }
    }
}

thread_fn link_worker(req_ch: channel::Channel<LinkReq>, resp_ch: channel::Channel<LinkResp>) {
    loop {
        let req, ok = channel::recv_blocking<LinkReq>(req_ch);
        if !ok || req.kind == REQ_SHUTDOWN || channel::is_closed<LinkReq>(req_ch) { break; }
        if req.kind == REQ_LINK_PREVIEW {
            var resp = LinkResp { auth_seq:req.auth_seq, kind: RESP_LINK_PREVIEW, .. };
            let _ = link_fetcher::fetch(req.url[..], resp.preview, req.allow_local);
            if !deliver<LinkResp>(resp_ch, resp) { return; }
        }
    }
}

thread_fn translate_worker(req_ch: channel::Channel<TranslateReq>, resp_ch: channel::Channel<TranslateResp>) {
    loop {
        let req, ok = channel::recv_blocking<TranslateReq>(req_ch);
        if !ok || req.kind == REQ_SHUTDOWN || channel::is_closed<TranslateReq>(req_ch) { break; }
        if req.kind == REQ_TRANSLATE {
            var resp = TranslateResp { auth_seq:req.auth_seq, kind: RESP_TRANSLATE, .. };
            translator::cpy128(resp.translation.msg_key, req.msg_key[..]);
            resp.translation.target_lang = req.target_lang;
            var out_txt: u8[>..] = [];
            var err_txt: u8[>..] = [];
            var prov: i32 = translator::PROVIDER_NONE;
            if translate_client::translate(req.text[..], req.target_lang, req.api_key[..], out_txt, prov, err_txt) {
                translator::cpy2048(resp.translation.translated, out_txt[..]);
                resp.translation.provider = prov;
                resp.translation.status = translator::STATUS_READY;
            } else {
                translator::cpy128(resp.translation.err, err_txt[..]);
                resp.translation.status = translator::STATUS_FAILED;
            }
            if !deliver<TranslateResp>(resp_ch, resp) { return; }
        }
    }
}

// A successful enqueue transfers exactly one buffer or temporary recording
// to this worker. Drain queued inputs on shutdown, even if publishing failed.
fn release_voice_input(req: const VoiceReq&) {
    if req.audio != 0 { ffi::free(req.audio); }
    if req.recording.len > 0 { let _ = os::delete_file(req.recording[..]); }
}

fn recognize(network: model::Model&, req: const VoiceReq&, resp: VoiceResp&) {
    var wav: u8[>..] = [];
    if req.recording.len > 0 {
        if req.backend != voice::ENGINE_KASR || req.asset_reader == 0 ||
           !dictation::decode_recording(req.recording[..], req.decoder, wav) {
            resp.err.append("Could not decode recording");
            return;
        }
    } else if !voice::accepts_worker_input(req.backend, req.size_bytes, req.serial) ||
              !ffi::bytes(req.audio, req.size_bytes, wav) {
        resp.err.append("No speech audio captured");
        return;
    }
    var text: u8[>..] = [];
    var err: u8[>..] = [];
    let success = if req.backend == voice::ENGINE_KASR {
        dictation::transcribe(network, wav[..], req.asset_reader, text, err)
    } else {
        req.backend == voice::ENGINE_ZHIPU &&
            voice_client::transcribe_wav_http(wav[..], req.lang_hint[..], req.api_key[..], text, err)
    };
    if success && text.len > 0 {
        translator::cpy2048(resp.text, text[..]);
        resp.ok = resp.text.len > 0;
    } else {
        translator::cpy128(resp.err, if err.len > 0 { err[..] } else { "No speech detected" });
    }
}

thread_fn voice_worker(req_ch: channel::Channel<VoiceReq>, resp_ch: channel::Channel<VoiceResp>) {
    var network = model::Model{};
    loop {
        var req, ok = channel::recv_blocking<VoiceReq>(req_ch);
        if !ok || req.kind == REQ_SHUTDOWN || channel::is_closed<VoiceReq>(req_ch) {
            if ok { release_voice_input(req); }
            if ok && req.cancel_tok.h != 0 { sync::cancel_token_release(req.cancel_tok); }
            break;
        }
        if req.kind == REQ_VOICE_DL {
            var resp = VoiceResp { kind: RESP_VOICE_DL_DONE, serial: req.serial, model_idx: req.model_idx, .. };
            var derr: u8[>..] = [];
            let ok_dl = voice_client::download_model_progress(req.models_dir[..], req.model_idx, req.cancel_tok, derr) { done, tot, bps =>
                var pr = VoiceResp {
                    kind: RESP_VOICE_DL_PROGRESS,
                    serial: req.serial,
                    model_idx: req.model_idx,
                    done_bytes: done,
                    total_bytes: tot,
                    speed_bps: bps,
                    ..
                };
                let _ = deliver<VoiceResp>(resp_ch, pr);
            };
            if req.cancel_tok.h != 0 { sync::cancel_token_release(req.cancel_tok); }
            if ok_dl {
                resp.ok = true;
            } else {
                translator::cpy128(resp.err, derr[..]);
            }
            if !deliver<VoiceResp>(resp_ch, resp) { return; }
        } else if req.kind == REQ_VOICE_ASR {
            var resp = VoiceResp { auth_seq: req.auth_seq, kind: RESP_VOICE_ASR, serial: req.serial, .. };
            recognize(network, req, resp);
            release_voice_input(req);
            if !deliver<VoiceResp>(resp_ch, resp) { return; }
        }
    }
}

fn start(w: Worker&, base_tmp_dir: const u8[:] = "") {
    if w.started { return; }
    w.req_ch = channel::open<NetReq>(64);
    w.resp_ch = channel::open<NetResp>(256);
    w.upd_req_ch = channel::open<UpdateReq>(8);
    w.upd_resp_ch = channel::open<UpdateResp>(64, 16384);
    w.att_req_ch = channel::open<AttReq>(16);
    w.att_resp_ch = channel::open<AttResp>(32);
    w.link_req_ch = channel::open<LinkReq>(32);
    w.link_resp_ch = channel::open<LinkResp>(32);
    w.tr_req_ch = channel::open<TranslateReq>(16);
    w.tr_resp_ch = channel::open<TranslateResp>(16);
    w.voice_req_ch = channel::open<VoiceReq>(4);
    w.voice_resp_ch = channel::open<VoiceResp>(32);
    w.voice_dl_cancel = sync::cancel_token_new();
    var tdir: u8[>..] = [];
    if base_tmp_dir.len > 0 {
        let sub = str(base_tmp_dir, "/att_tmp");
        if make_dir_all(sub[..]) { cpy256(w.att_tmp_dir, sub[..]); }
    } else if os::create_temp_dir("kchat-att-", tdir) {
        cpy256(w.att_tmp_dir, tdir[..]);
    }
    w.tid_a = thread_spawn(net_worker, w.req_ch, w.resp_ch);
    w.tid_b = thread_spawn(net_worker, w.req_ch, w.resp_ch);
    w.tid_upd = thread_spawn(update_worker, w.upd_req_ch, w.upd_resp_ch);
    w.tid_att = thread_spawn(att_worker, w.att_req_ch, w.att_resp_ch);
    w.tid_link = thread_spawn(link_worker, w.link_req_ch, w.link_resp_ch);
    w.tid_tr = thread_spawn(translate_worker, w.tr_req_ch, w.tr_resp_ch);
    w.tid_voice = thread_spawn(voice_worker, w.voice_req_ch, w.voice_resp_ch);
    w.started = true;
}

fn stop(w: Worker&) {
    if !w.started { return; }
    // Closing both directions wakes blocked senders and receivers even when every queue is full.
    // Wait for worker exits before releasing handles.
    if w.voice_dl_cancel.h != 0 { sync::cancel_token_cancel(w.voice_dl_cancel); }
    channel::close<NetReq>(w.req_ch);
    channel::close<NetResp>(w.resp_ch);
    channel::close<UpdateReq>(w.upd_req_ch);
    channel::close<UpdateResp>(w.upd_resp_ch);
    channel::close<AttReq>(w.att_req_ch);
    channel::close<AttResp>(w.att_resp_ch);
    channel::close<LinkReq>(w.link_req_ch);
    channel::close<LinkResp>(w.link_resp_ch);
    channel::close<TranslateReq>(w.tr_req_ch);
    channel::close<TranslateResp>(w.tr_resp_ch);
    channel::close<VoiceReq>(w.voice_req_ch);
    channel::close<VoiceResp>(w.voice_resp_ch);
    thread_wait(w.tid_a);
    thread_wait(w.tid_b);
    thread_wait(w.tid_upd);
    thread_wait(w.tid_att);
    thread_wait(w.tid_link);
    thread_wait(w.tid_tr);
    thread_wait(w.tid_voice);
    // Each queued download owns a token clone. A worker can exit while publishing a prior reply.
    loop {
        let pending, status = channel::try_recv<VoiceReq>(w.voice_req_ch);
        if status <= 0 { break; }
        release_voice_input(pending);
        if pending.cancel_tok.h != 0 { sync::cancel_token_release(pending.cancel_tok); }
    }
    channel::release<NetReq>(w.req_ch);
    channel::release<NetResp>(w.resp_ch);
    channel::release<UpdateReq>(w.upd_req_ch);
    channel::release<UpdateResp>(w.upd_resp_ch);
    channel::release<AttReq>(w.att_req_ch);
    channel::release<AttResp>(w.att_resp_ch);
    channel::release<LinkReq>(w.link_req_ch);
    channel::release<LinkResp>(w.link_resp_ch);
    channel::release<TranslateReq>(w.tr_req_ch);
    channel::release<TranslateResp>(w.tr_resp_ch);
    channel::release<VoiceReq>(w.voice_req_ch);
    channel::release<VoiceResp>(w.voice_resp_ch);
    sync::cancel_token_release(w.voice_dl_cancel);
    if w.att_tmp_dir.len > 0 {
        let _ = os::remove_dir_all(w.att_tmp_dir[..]);
        w.att_tmp_dir.clear();
    }
    w.started = false;
    w.health_inflight = false;
    w.poll_inflight = false;
    w.auth_inflight = false;
    w.update_inflight = false;
}

fn request_health(w: Worker&, server_url: const u8[:]) -> bool {
    if !w.started || server_url.len == 0 { return false; }
    w.health_seq += 1;
    var req = NetReq { kind: REQ_HEALTH, seq: w.health_seq, .. };
    cpy256(req.server_url, server_url);
    if channel::try_send<NetReq>(w.req_ch, req) > 0 {
        w.health_inflight = true;
        return true;
    }
    return false;
}

// Retire account-specific list requests before the next frame drains any replies.
fn retire_account(w: Worker&) {
    w.auth_seq += 1;
    w.auth_inflight = false;
    w.poll_inflight = false;
    w.contacts_seq += 1;
    w.groups_seq += 1;
    w.group_seq += 1;
    w.blocked_seq += 1;
    w.search_seq += 1;
}

fn request_logout(w: Worker&, server: const u8[:], app: const u8[:], token: const u8[:]) -> bool {
    if !w.started || server.len == 0 || server.len > 256 || app.len > 128 || token.len == 0 || token.len > 512 { return false; }
    var req = NetReq { kind:REQ_LOGOUT,seq:w.auth_seq,.. };
    cpy256(req.server_url,server);
    cpy128(req.app_key,app);
    cpy512(req.auth_token,token);
    return channel::try_send<NetReq>(w.req_ch,req) > 0;
}

fn request_auth_start(w: Worker&, server_url: const u8[:], org: const u8[:],
                      platform: const u8[:] = "", password: const u8[:] = "", setup: bool = false,
                      directory: const u8[:] = "") -> bool {
    if platform.len > 0 && (password.len == 0 || password.len > 128 || directory.len == 0 || directory.len > 512) { return false; }
    if !w.started || w.auth_inflight || server_url.len == 0 { return false; }
    w.auth_seq += 1;
    var req = NetReq { kind: REQ_AUTH_START, seq: w.auth_seq, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.arg1, org);
    defer secure_zero(req.arg2[..]);
    if platform.len > 0 {
        cpy128(req.arg2,password);
        cpy64(req.arg3,platform);
        req.payload.clear();
        let dn = if directory.len > 512 { 512 } else { directory.len };
        if dn > 0 { req.payload.append(directory[..dn]); }
        req.setup = setup;
    }
    if channel::try_send<NetReq>(w.req_ch, req) > 0 {
        w.auth_inflight = true;
        return true;
    }
    return false;
}

fn request_qr_create(w: Worker&, server_url: const u8[:], org: const u8[:]) -> bool {
    if !w.started || w.qr_create_inflight || server_url.len == 0 { return false; }
    w.qr_seq += 1;
    var req = NetReq { kind: REQ_QR_CREATE, seq: w.qr_seq, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.arg1, org);
    if channel::try_send<NetReq>(w.req_ch, req) > 0 {
        w.qr_create_inflight = true;
        return true;
    }
    return false;
}

fn request_qr_poll(w: Worker&, server_url: const u8[:], app_key: const u8[:],
                   ticket_id: const u8[:], poll_secret: const u8[:], cancel: bool, seq: i64) -> bool {
    if !w.started || ticket_id.len == 0 || poll_secret.len == 0 { return false; }
    if !cancel && w.qr_poll_inflight { return false; }
    var req = NetReq { kind: REQ_QR_POLL, seq: seq, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy128(req.arg1, ticket_id);
    cpy128(req.arg2, poll_secret);
    if cancel { req.arg3.append("cancel"); }
    if channel::try_send<NetReq>(w.req_ch, req) > 0 {
        if !cancel { w.qr_poll_inflight = true; }
        return true;
    }
    return false;
}

fn request_qr_album_decode(w: Worker&, bytes: const u8[:]) -> bool {
    if !w.started || w.att_tmp_dir.len == 0 || !qr_album::acceptable_size(bytes.len) { return false; }
    w.qr_seq += 1;
    let dpath = str(w.att_tmp_dir[..], "/qr-", w.qr_seq, ".bin");
    if !write_file(dpath, bytes) { return false; }
    var req = NetReq { kind: REQ_QR_ALBUM_DECODE, seq: w.qr_seq, .. };
    req.payload.append(dpath);
    if channel::try_send<NetReq>(w.req_ch, req) > 0 { return true; }
    let _ = os::delete_file(dpath);
    return false;
}

fn request_pay_wallet(w: Worker&, server_url: const u8[:], app_key: const u8[:], token: const u8[:], etag: const u8[:] = "") -> bool {
    if !w.started || token.len == 0 { return false; }
    w.pay_wallet_seq += 1;
    var req = NetReq { auth_seq: w.auth_seq, kind: REQ_PAY_WALLET, seq: w.pay_wallet_seq, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, token);
    cpy128(req.arg1, etag);
    return channel::try_send<NetReq>(w.req_ch, req) > 0;
}

fn request_qr_phone(w: Worker&, kind: i32, server_url: const u8[:], app_key: const u8[:],
                    token: const u8[:], ticket_id: const u8[:]) -> bool {
    if !w.started || ticket_id.len == 0 || token.len == 0 { return false; }
    if kind != REQ_QR_SCAN && kind != REQ_QR_AUTHORIZE && kind != REQ_QR_CANCEL { return false; }
    w.qr_seq += 1;
    var req = NetReq { kind: kind, seq: w.qr_seq, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, token);
    cpy128(req.arg1, ticket_id);
    return channel::try_send<NetReq>(w.req_ch, req) > 0;
}

fn request_wallet_poll(w: Worker&, server_url: const u8[:], app_key: const u8[:],
                       challenge_id: const u8[:], poll_secret: const u8[:], device_id: const u8[:] = "", platform: const u8[:] = "") -> bool {
    if !w.started || w.poll_inflight || challenge_id.len == 0 { return false; }
    var req = NetReq { kind: REQ_WALLET_POLL, seq:w.auth_seq, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy128(req.arg1, challenge_id);
    cpy128(req.arg2, poll_secret);
    cpy64(req.arg3, device_id);
    if platform == "android" || platform == "ios" { req.payload.append(platform); }
    if channel::try_send<NetReq>(w.req_ch, req) > 0 {
        w.poll_inflight = true;
        return true;
    }
    return false;
}

// Match only server responses. A transport error mentioning "token" or a
// port containing 401 is not evidence that saved credentials were revoked.
fn restore_rejected(err: const u8[:]) -> bool {
    return starts_with(err,"HTTP status 401 on ") || starts_with(err,"HTTP status 403 on ") ||
        ends_with(err," (code 11003)") || ends_with(err," (code 11004)") || ends_with(err," (code 11005)") ||
        ends_with(err," (code 11010)") || ends_with(err," (code 18004)");
}

fn request_restore_session(w: Worker&, server: const u8[:], app_key: const u8[:], user: const u8[:],
                           authorization: const u8[:], token: const u8[:]) -> bool {
    if !w.started || w.restore_seq == 9223372036854775807 || server.len == 0 || server.len > 256 ||
       app_key.len == 0 || app_key.len > 128 || user.len == 0 || user.len > 128 ||
       authorization.len == 0 || authorization.len > 512 || token.len == 0 || token.len > 512 { return false; }
    var req = NetReq { auth_seq:w.auth_seq, kind:REQ_RESTORE_SESSION, seq:w.restore_seq + 1, .. };
    cpy256(req.server_url, server);
    cpy128(req.app_key, app_key);
    cpy128(req.arg1, user);
    req.auth_token.append(authorization);
    req.payload.append(token);
    if channel::try_send<NetReq>(w.req_ch, req) <= 0 { return false; }
    w.restore_seq = req.seq;
    return true;
}

fn request_wallet_import_bytes(w: Worker&, server: const u8[:], org: const u8[:], platform: const u8[:],
                              directory: const u8[:], backup: const u8[:], password: const u8[:]) -> bool {
    if !w.started || w.wallet_import_seq == 9223372036854775807 || server.len == 0 || server.len > 256 ||
       org.len == 0 || org.len > 128 || platform.len == 0 || platform.len > 64 || directory.len == 0 ||
       directory.len > 512 || backup.len != 148 || password.len == 0 || password.len > 128 { return false; }
    var req = NetReq { auth_seq:w.auth_seq,kind:REQ_WALLET_IMPORT,seq:w.wallet_import_seq+1,.. };
    defer secure_zero(req.arg2[..]);
    cpy256(req.server_url,server);
    cpy128(req.arg1,org);
    cpy128(req.arg2,password);
    cpy64(req.arg3,platform);
    // Fixed-size KCB1 backup followed by the destination directory.
    req.payload.append(backup);
    req.payload.append(directory);
    if channel::try_send<NetReq>(w.req_ch,req) <= 0 { return false; }
    w.wallet_import_seq = req.seq;
    return true;
}

fn request_nickname(w: Worker&, c: const api_client::ApiClient&, nickname: const u8[:]) -> bool {
    if !w.started || w.nickname_seq == 9223372036854775807 || nickname.len == 0 || nickname.len > 64 ||
       c.base_url.len == 0 || c.base_url.len > 256 || c.app_key.len == 0 || c.app_key.len > 128 ||
       c.auth_token.len == 0 || c.auth_token.len > 512 { return false; }
    var req = NetReq { auth_seq:w.auth_seq,kind:REQ_NICKNAME,seq:w.nickname_seq+1,.. };
    cpy256(req.server_url,c.base_url[..]);
    cpy128(req.app_key,c.app_key[..]);
    cpy512(req.auth_token,c.auth_token[..]);
    cpy128(req.arg1,nickname);
    if channel::try_send<NetReq>(w.req_ch,req) <= 0 { return false; }
    w.nickname_seq = req.seq;
    return true;
}

fn request_push_token(w: Worker&, server: const u8[:], app: const u8[:], auth: const u8[:],
                      dir: const u8[:], owner: const u8[:], token: const u8[:]) -> bool {
    if dir.len == 0 || dir.len > 512 || owner.len != 64 { return false; }
    if !w.started || w.push_seq == 9223372036854775807 || auth.len == 0 || auth.len > 512 ||
       server.len == 0 || server.len > 256 || app.len == 0 || app.len > 128 || token.len > 4096 { return false; }
    var req = NetReq { auth_seq: w.auth_seq, kind: REQ_PUSH_TOKEN, seq: w.push_seq + 1, .. };
    req.server_url.append(server);
    req.app_key.append(app);
    req.auth_token.append(auth);
    req.payload.append(dir);
    req.arg2.append(owner);
    if token.len > 0 {
        var digest: u8[>..] = [];
        updater::compute_sha256_hex(token, digest);
        req.arg1.append(digest[..]);
    }
    if channel::try_send<NetReq>(w.req_ch, req) <= 0 { return false; }
    w.push_seq = req.seq;
    return true;
}

fn enqueue_settings(w: Worker&, kind: i32, server_url: const u8[:], app_key: const u8[:],
                    auth_token: const u8[:], payload: const u8[:]) -> bool {
    if !w.started || w.settings_seq == 9223372036854775807 || auth_token.len == 0 || auth_token.len > 512 ||
       server_url.len == 0 || server_url.len > 256 || app_key.len == 0 || app_key.len > 128 ||
       payload.len > 512 || (kind == REQ_SYNC_SETTINGS && payload.len == 0) { return false; }
    var req = NetReq { auth_seq:w.auth_seq,kind:kind,seq:w.settings_seq+1,.. };
    cpy256(req.server_url,server_url);
    cpy128(req.app_key,app_key);
    cpy512(req.auth_token,auth_token);
    req.payload.append(payload);
    if channel::try_send<NetReq>(w.req_ch,req) <= 0 { return false; }
    w.settings_seq = req.seq;
    return true;
}

fn request_sync_settings(w: Worker&, server_url: const u8[:], app_key: const u8[:],
                         auth_token: const u8[:], payload: const u8[:]) -> bool {
    return enqueue_settings(w,REQ_SYNC_SETTINGS,server_url,app_key,auth_token,payload);
}

fn request_group_sync(w: Worker&, server_url: const u8[:], app_key: const u8[:],
                      auth_token: const u8[:], group_id: const u8[:]) -> bool {
    if !w.started || w.group_seq == 9223372036854775807 || auth_token.len == 0 || group_id.len == 0 { return false; }
    var req = NetReq { kind: REQ_GROUP_SYNC, seq: w.group_seq+1, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    cpy128(req.arg1, group_id);
    if channel::try_send<NetReq>(w.req_ch,req) <= 0 { return false; }
    w.group_seq = req.seq;
    return true;
}

fn request_blocked(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:]) -> bool {
    if !w.started || auth_token.len == 0 { return false; }
    w.blocked_seq += 1;
    var req = NetReq { kind: REQ_BLOCKED, seq: w.blocked_seq, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    return channel::try_send<NetReq>(w.req_ch, req) > 0;
}

fn request_sessions(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:],
                    target: const u8[:] = "", others: bool = false) -> bool {
    if !w.started || auth_token.len == 0 || w.sessions_seq == 9223372036854775807 ||
       target.len > 64 || (others && target.len != 0) { return false; }
    w.sessions_seq += 1;
    let kind = if others { REQ_SIGN_OUT_OTHERS } else if target.len > 0 { REQ_SIGN_OUT_DEVICE } else { REQ_SESSIONS };
    var req = NetReq { kind: kind, seq: w.sessions_seq, .. };
    cpy64(req.arg3,target);
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    return channel::try_send<NetReq>(w.req_ch, req) > 0;
}

fn request_contacts(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:]) -> bool {
    if !w.started || auth_token.len == 0 { return false; }
    w.contacts_seq += 1;
    var req = NetReq { kind: REQ_CONTACTS, seq: w.contacts_seq, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    return channel::try_send<NetReq>(w.req_ch, req) > 0;
}

fn request_contact_change(w: Worker&, server: const u8[:], app: const u8[:], token: const u8[:],
                          kind: i32, uid: const u8[:], greeting: const u8[:]) -> bool {
    if !w.started || token.len == 0 || server.len > 256 || uid.len == 0 || uid.len > 128 ||
       kind < REQ_FRIEND_APPLY || kind > REQ_USER_UNBLOCK || greeting.len > 128 ||
       w.contact_change_seq == 9223372036854775807 { return false; }
    w.contact_change_seq += 1;
    var req = NetReq { kind:kind, seq:w.contact_change_seq, .. };
    cpy256(req.server_url,server);
    cpy128(req.app_key,app);
    cpy512(req.auth_token,token);
    cpy128(req.arg1,uid);
    if kind == REQ_FRIEND_APPLY { req.payload.append(greeting); }
    return channel::try_send<NetReq>(w.req_ch,req) > 0;
}

fn request_member_change(w: Worker&, server: const u8[:], app: const u8[:], token: const u8[:],
                         group: const u8[:], uid: const u8[:], kind: i32) -> bool {
    if !w.started || token.len == 0 || token.len > 512 || server.len > 256 || group.len == 0 || group.len > 128 ||
       uid.len == 0 || uid.len > 128 || kind < REQ_MEMBER_MUTE || kind > REQ_MEMBER_REMOVE ||
       w.member_change_seq == 9223372036854775807 { return false; }
    var req = NetReq { kind:kind,seq:w.member_change_seq+1,.. };
    cpy256(req.server_url,server);
    cpy128(req.app_key,app);
    cpy512(req.auth_token,token);
    cpy128(req.arg1,group);
    cpy128(req.arg2,uid);
    if channel::try_send<NetReq>(w.req_ch,req) <= 0 { return false; }
    w.member_change_seq = req.seq;
    return true;
}

fn request_group_edit(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:],
                      group: const u8[:], kind: i32, value: const u8[:]) -> bool {
    if !w.started || auth_token.len == 0 || auth_token.len > 512 || server_url.len > 256 ||
       group.len == 0 || group.len > 128 || kind < REQ_GROUP_ALIAS || kind > REQ_GROUP_MUTE ||
       value.len > 512 || (kind == REQ_GROUP_ALIAS && value.len > 48) ||
       (kind == REQ_GROUP_TITLE && (value.len == 0 || value.len > 64)) ||
       (kind == REQ_GROUP_MUTE && value != "0" && value != "1") ||
       w.group_edit_seq == 9223372036854775807 { return false; }
    var req = NetReq { kind:kind,seq:w.group_edit_seq+1,.. };
    cpy256(req.server_url,server_url);
    cpy128(req.app_key,app_key);
    cpy512(req.auth_token,auth_token);
    cpy128(req.arg1,group);
    req.payload.append(value);
    if channel::try_send<NetReq>(w.req_ch,req) <= 0 { return false; }
    w.group_edit_seq = req.seq;
    return true;
}

fn request_feedback(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:],
                    owner: const u8[:], content: const u8[:]) -> bool {
    if !w.started || auth_token.len == 0 || auth_token.len > 512 || server_url.len > 256 ||
       content.len == 0 || content.len > 2000 || w.feedback_seq == 9223372036854775807 { return false; }
    w.feedback_seq += 1;
    var req = NetReq { kind: REQ_FEEDBACK, seq: w.feedback_seq, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    cpy128(req.arg1, owner);
    req.payload.append(content);
    return channel::try_send<NetReq>(w.req_ch, req) > 0;
}

fn request_groups(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:]) -> bool {
    if !w.started || w.groups_seq == 9223372036854775807 || auth_token.len == 0 { return false; }
    var req = NetReq { kind: REQ_GROUPS, seq: w.groups_seq+1, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    if channel::try_send<NetReq>(w.req_ch,req) <= 0 { return false; }
    w.groups_seq = req.seq;
    return true;
}

fn request_settings_pull(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:]) -> bool {
    return enqueue_settings(w,REQ_SETTINGS_PULL,server_url,app_key,auth_token,"");
}

fn request_search_users(w: Worker&, server_url: const u8[:], app_key: const u8[:],
                        auth_token: const u8[:], keyword: const u8[:]) -> bool {
    if !w.started || auth_token.len == 0 || keyword.len == 0 { return false; }
    w.search_seq += 1;
    var req = NetReq { kind: REQ_SEARCH_USERS, seq: w.search_seq, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    cpy128(req.arg1, keyword);
    return channel::try_send<NetReq>(w.req_ch, req) > 0;
}

fn request_update_check(w: Worker&, api_url_override: const u8[:] = "", current_ver_override: const u8[:] = "",
                        fallback_url_override: const u8[:] = "") -> bool {
    if !w.started || w.update_inflight || w.update_seq == 9223372036854775807 { return false; }
    var req = UpdateReq { kind: REQ_UPDATE_CHECK, seq: w.update_seq + 1, .. };
    cpy256(req.api_url, api_url_override);
    cpy256(req.fallback_url, fallback_url_override);
    release_info::cpy32(req.current_ver, current_ver_override);
    if channel::try_send<UpdateReq>(w.upd_req_ch, req) > 0 {
        w.update_seq = req.seq;
        w.update_inflight = true;
        return true;
    }
    return false;
}

fn request_update_apply(w: Worker&, rel: const release_info::ReleaseCheck&, install_target_override: const u8[:] = "") -> bool {
    if !w.started || w.update_inflight || rel.asset_name.len == 0 || install_target_override.len > 256 ||
       w.update_seq == 9223372036854775807 { return false; }
    let mobile = starts_with(rel.target[..],"ios-") || starts_with(rel.target[..],"android-");
    if (mobile || release_info::is_mobile_package_asset(rel.asset_name[..])) &&
       !updater::mobile_package_matches(rel.target[..],rel.asset_name[..]) { return false; }
    var req = UpdateReq {
        kind: REQ_UPDATE_APPLY, seq: w.update_seq + 1, target: rel.target, latest_version: rel.latest_version, asset_name: rel.asset_name,
        asset_api_url: rel.asset_api_url, asset_browser_url: rel.asset_browser_url, asset_size: rel.asset_size,
        checksum_api_url: rel.checksum_api_url, checksum_browser_url: rel.checksum_browser_url, ..
    };
    cpy256(req.install_target, install_target_override);
    if channel::try_send<UpdateReq>(w.upd_req_ch, req) > 0 {
        w.update_seq = req.seq;
        w.update_inflight = true;
        return true;
    }
    return false;
}

fn poll_update(w: Worker&, out: UpdateResp&) -> bool {
    if !w.started { return false; }
    let r, st = channel::try_recv<UpdateResp>(w.upd_resp_ch);
    if st <= 0 { return false; }
    if r.kind != RESP_UPDATE_PROGRESS && r.seq == w.update_seq { w.update_inflight = false; }
    out = r;
    return true;
}

fn request_att_forward(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:],
                       target: const u8[:], channel: i32, mid: const u8[:], name: const u8[:], size: i64, image: bool) -> bool {
    if !w.started || auth_token.len == 0 || target.len == 0 || mid.len == 0 || size <= 0 || size > attachments::LIMIT { return false; }
    w.att_up_seq += 1;
    var req = AttReq { kind: REQ_ATT_UPLOAD, seq: w.att_up_seq, channel: channel, size: size, image: image, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    cpy128(req.target, target);
    cpy128(req.mid, mid);
    cpy128(req.name, name);
    return channel::try_send<AttReq>(w.att_req_ch, req) > 0;
}

fn request_att_upload(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:],
                      target: const u8[:], channel: i32, name: const u8[:], image: bool,
                      bytes: const u8[:], thumb: const u8[:]) -> bool {
    if !w.started || auth_token.len == 0 || w.att_tmp_dir.len == 0 || bytes.len == 0 { return false; }
    w.att_up_seq += 1;
    let dpath = str(w.att_tmp_dir[..], "/up-", w.att_up_seq, ".bin");
    if !write_file(dpath, bytes) { return false; }
    var req = AttReq { kind: REQ_ATT_UPLOAD, seq: w.att_up_seq, channel: channel, image: image, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    cpy128(req.target, target);
    cpy128(req.name, name);
    cpy256(req.data_path, dpath);
    if image && thumb.len > 0 {
        let tpath = str(w.att_tmp_dir[..], "/th-", w.att_up_seq, ".bin");
        if write_file(tpath, thumb) { cpy256(req.thumb_path, tpath); }
    }
    if channel::try_send<AttReq>(w.att_req_ch, req) > 0 { return true; }
    let _ = os::delete_file(dpath);
    if req.thumb_path.len > 0 { let _ = os::delete_file(req.thumb_path[..]); }
    return false;
}

fn request_att_portrait(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:],
                        target: const u8[:], nickname: const u8[:], group_avatar: bool, thumb: const u8[:]) -> bool {
    if !w.started || auth_token.len == 0 || w.att_tmp_dir.len == 0 || thumb.len == 0 { return false; }
    w.att_up_seq += 1;
    let tpath = str(w.att_tmp_dir[..], "/pt-", w.att_up_seq, ".bin");
    if !write_file(tpath, thumb) { return false; }
    var req = AttReq { kind: REQ_ATT_PORTRAIT, seq: w.att_up_seq, group_avatar: group_avatar, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    cpy128(req.target, target);
    cpy128(req.nickname, nickname);
    cpy256(req.thumb_path, tpath);
    if channel::try_send<AttReq>(w.att_req_ch, req) > 0 { return true; }
    let _ = os::delete_file(tpath);
    return false;
}

fn request_att_download(w: Worker&, server_url: const u8[:], app_key: const u8[:], auth_token: const u8[:],
                        mid: const u8[:], name: const u8[:], size: i64, image: bool) -> bool {
    if !w.started || auth_token.len == 0 || w.att_tmp_dir.len == 0 || mid.len == 0 || size <= 0 { return false; }
    w.att_dl_seq += 1;
    let opath = str(w.att_tmp_dir[..], "/dl-", w.att_dl_seq, ".bin");
    var req = AttReq { kind: REQ_ATT_DOWNLOAD, seq: w.att_dl_seq, size: size, image: image, .. };
    cpy256(req.server_url, server_url);
    cpy128(req.app_key, app_key);
    cpy512(req.auth_token, auth_token);
    cpy128(req.mid, mid);
    cpy128(req.name, name);
    cpy256(req.out_path, opath);
    return channel::try_send<AttReq>(w.att_req_ch, req) > 0;
}

fn poll_att(w: Worker&, out: AttResp&) -> bool {
    if !w.started { return false; }
    let r, st = channel::try_recv<AttResp>(w.att_resp_ch);
    if st <= 0 { return false; }
    out = r;
    return true;
}

fn request_link_preview(w: Worker&, url: const u8[:], allow_local: bool = false) -> bool {
    if !w.started || url.len == 0 || url.len > 512 { return false; }
    var req = LinkReq { auth_seq:w.auth_seq, kind: REQ_LINK_PREVIEW, allow_local: allow_local, .. };
    cpy512(req.url, url);
    return channel::try_send<LinkReq>(w.link_req_ch, req) > 0;
}

fn poll_link_preview(w: Worker&, out: LinkResp&) -> bool {
    if !w.started { return false; }
    let r, st = channel::try_recv<LinkResp>(w.link_resp_ch);
    if st <= 0 { return false; }
    out = r;
    return true;
}

fn request_translate(w: Worker&, msg_key: const u8[:], text: const u8[:], target_lang: i32, api_key: const u8[:]) -> bool {
    if !w.started || msg_key.len == 0 || text.len == 0 { return false; }
    var req = TranslateReq { auth_seq:w.auth_seq, kind: REQ_TRANSLATE, target_lang: target_lang, .. };
    translator::cpy128(req.msg_key, msg_key);
    translator::cpy2048(req.text, text);
    translator::cpy128(req.api_key, api_key);
    return channel::try_send<TranslateReq>(w.tr_req_ch, req) > 0;
}

fn poll_translate(w: Worker&, out: TranslateResp&) -> bool {
    if !w.started { return false; }
    let r, st = channel::try_recv<TranslateResp>(w.tr_resp_ch);
    if st <= 0 { return false; }
    out = r;
    return true;
}

fn request_voice_asr(w: Worker&, serial: i64, wav: const u8[:], backend: i32,
                     lang_hint: const u8[:] = "", api_key: const u8[:] = "") -> bool {
    if !w.started || !voice::accepts_worker_input(backend, wav.len, serial) { return false; }
    var req = VoiceReq { kind: REQ_VOICE_ASR, serial: serial, auth_seq: w.auth_seq, backend: backend,
                         audio: ffi::alloc(wav.len), size_bytes: wav.len, .. };
    if req.audio == 0 { return false; }
    if backend == voice::ENGINE_ZHIPU {
        if lang_hint.len <= 16 { req.lang_hint.append(lang_hint); }
        translator::cpy128(req.api_key, api_key);
    }
    if !ffi::write_bytes(req.audio, wav) || channel::try_send<VoiceReq>(w.voice_req_ch, req) <= 0 {
        release_voice_input(req);
        return false;
    }
    return true;
}

// The mobile recorder owns the path until this function returns true.
fn request_recording_asr(w: Worker&, serial: i64, path: const u8[:], decoder: u64, asset_reader: u64) -> bool {
    if !w.started || serial <= 0 || path.len == 0 || path.len > 508 || decoder == 0 || asset_reader == 0 {
        return false;
    }
    var req = VoiceReq { kind: REQ_VOICE_ASR, serial: serial, auth_seq: w.auth_seq, backend: voice::ENGINE_KASR,
                         decoder: decoder, asset_reader: asset_reader, .. };
    cpy512(req.recording, path);
    return channel::try_send<VoiceReq>(w.voice_req_ch, req) > 0;
}

fn request_voice_model_download(w: Worker&, serial: i64, models_dir: const u8[:], model_idx: i32) -> bool {
    if !w.started || models_dir.len == 0 { return false; }
    if w.voice_dl_cancel.h != 0 {
        sync::cancel_token_cancel(w.voice_dl_cancel);
        sync::cancel_token_release(w.voice_dl_cancel);
    }
    w.voice_dl_cancel = sync::cancel_token_new();
    var req = VoiceReq {
        kind: REQ_VOICE_DL,
        serial: serial,
        model_idx: model_idx,
        cancel_tok: sync::cancel_token_clone(w.voice_dl_cancel),
        ..
    };
    cpy256(req.models_dir, models_dir);
    if channel::try_send<VoiceReq>(w.voice_req_ch, req) > 0 { return true; }
    sync::cancel_token_release(req.cancel_tok);
    return false;
}

fn cancel_voice_model_download(w: Worker&) {
    if !w.started { return; }
    if w.voice_dl_cancel.h != 0 { sync::cancel_token_cancel(w.voice_dl_cancel); }
}

fn poll_voice(w: Worker&, out: VoiceResp&) -> bool {
    if !w.started { return false; }
    let r, st = channel::try_recv<VoiceResp>(w.voice_resp_ch);
    if st <= 0 { return false; }
    out = r;
    return true;
}

fn poll(w: Worker&, out: NetResp&) -> bool {
    if !w.started { return false; }
    let r, st = channel::try_recv<NetResp>(w.resp_ch);
    if st <= 0 { return false; }
    if r.kind == RESP_HEALTH && r.seq == w.health_seq { w.health_inflight = false; }
    if r.kind == RESP_WALLET_POLL && r.seq == w.auth_seq { w.poll_inflight = false; }
    if r.kind == RESP_QR_CREATE && r.seq == w.qr_seq { w.qr_create_inflight = false; }
    if r.kind == RESP_QR_POLL { w.qr_poll_inflight = false; }
    if r.kind == RESP_AUTH_START && r.seq == w.auth_seq { w.auth_inflight = false; }
    out = r;
    return true;
}
