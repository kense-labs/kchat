namespace wallet_backup;

import std;
import src.application.chat_state;
import src.domain.message;
import src.infrastructure.async_net;
import src.infrastructure.device_vault;
import src.infrastructure.preferences;

fn select_backup(st: chat_state::KChatState&, path: const u8[:]) -> bool {
    if !st.restoring_wallet || st.wallet_import_seq > 0 || st.session.active { return false; }
    st.auth_error.clear();
    st.wallet_backup_path.clear();
    if path.len == 0 || path.len > 4096 || find(path, "\0") >= 0 {
        chat_state::set256(st.auth_error,message::tr(st.zh,"Choose a single .kcb file.","请选择一个 .kcb 文件。"));
        return false;
    }
    st.wallet_backup_path.append(path);
    return true;
}

fn start_restore(st: chat_state::KChatState&, worker: async_net::Worker&) -> bool {
    if !st.wallet_import_requested || !st.restoring_wallet || st.wallet_import_seq > 0 ||
       st.demo || st.session.active || st.wallet_pending { return false; }
    st.wallet_import_requested = false;
    defer chat_state::clear_wallet_input(st);
    let dir = preferences::directory();
    let server = trim(st.in_server[..]);
    let org = chat_state::login_route(st);
    if device_vault::exists(dir[..],server,org,"desktop") {
        chat_state::set256(st.auth_error,message::tr(st.zh,"This device wallet already exists.","本机已有钱包，不能覆盖。"));
        return false;
    }
    var backup: u8[>..] = [];
    if !device_vault::read_backup(st.wallet_backup_path[..],backup) {
        chat_state::set256(st.auth_error,message::tr(st.zh,"Select a valid KChat .kcb file.","请选择有效的 KChat .kcb 文件。"));
        return false;
    }
    if !async_net::request_wallet_import_bytes(worker,server,org,"desktop",dir[..],backup[..],st.in_password[..]) {
        chat_state::set256(st.auth_error,message::tr(st.zh,"Could not start restore. Try again.","暂时无法恢复，请重试。"));
        return false;
    }
    st.wallet_import_seq = worker.wallet_import_seq;
    return true;
}

fn current_restore(restoring: bool, active: bool, current_auth: i64, response_auth: i64,
                   expected: i64, response: i64) -> bool
    ensures pending: !result || (restoring && !active && expected > 0)
    ensures matches: !result || (current_auth == response_auth && expected == response)
    ensures accepted: !restoring || active || current_auth != response_auth || expected <= 0 || expected != response || result
{
    return restoring && !active && current_auth == response_auth && expected > 0 && expected == response;
}

fn receive(st: chat_state::KChatState&, worker: const async_net::Worker&, reply: const async_net::NetResp&) -> bool {
    if reply.kind != async_net::RESP_WALLET_IMPORT || !reply.done ||
       !current_restore(st.restoring_wallet,st.session.active,worker.auth_seq,reply.auth_seq,st.wallet_import_seq,reply.seq) { return false; }
    st.wallet_import_seq = 0;
    chat_state::clear_wallet_input(st);
    if !reply.ok || !chat_state::has_device_key(st,"desktop") {
        chat_state::set256(st.auth_error,message::tr(st.zh,
            "Check the original password, desktop backup and server address. Existing wallets cannot be replaced.",
            "请检查原密码、桌面备份和服务器地址。本机已有的钱包不能覆盖。"));
        return true;
    }
    st.restoring_wallet = false;
    st.wallet_backup_path.clear();
    st.device_form = true;
    st.device_setup = false;
    st.auth_error.clear();
    chat_state::set256(st.wallet_notice,message::tr(st.zh,"Wallet restored. Unlock to sign in.","钱包已恢复，请解锁登录。"));
    return true;
}

fn export_desktop(st: chat_state::KChatState&, destination: const u8[:], path: u8[>..]&) -> bool {
    path.clear();
    if st.demo || st.wallet_pending || st.restoring_wallet || destination.len == 0 { return false; }
    let dir = preferences::directory();
    let server = if st.session.active { st.session.server_url[..] } else { trim(st.in_server[..]) };
    let org = if st.session.active { st.session.org_id[..] } else { chat_state::login_route(st) };
    return device_vault::export_backup(dir[..],server,org,"desktop",path,destination);
}

fn export_mobile(st: const chat_state::KChatState&, platform: const u8[:], path: u8[>..]&) -> bool {
    path.clear();
    if st.session.active || !st.device_form || st.device_setup { return false; }
    return device_vault::export_backup(preferences::directory(), trim(st.in_server[..]),
        chat_state::login_route(st), platform, path, "");
}

fn read_picked_backup(source: const u8[:], backup: u8[>..]&) -> bool {
    backup.clear();
    return device_vault::read_backup(source, backup) && backup.len == 148;
}

fn start_mobile_restore(st: chat_state::KChatState&, worker: async_net::Worker&,
                        platform: const u8[:], backup: const u8[:]) -> bool {
    if backup.len != 148 || !st.device_form || st.session.active || st.wallet_pending { return false; }
    if !async_net::request_wallet_import_bytes(worker, trim(st.in_server[..]), chat_state::login_route(st),
            platform, preferences::directory(), backup, st.in_password[..]) {
        chat_state::set256(st.auth_error, message::tr(st.zh, "Enter the backup password and retry.", "请输入备份密码后重试。"));
        chat_state::clear_wallet_input(st);
        return false;
    }
    st.auth_error.clear();
    chat_state::clear_wallet_input(st);
    return true;
}
