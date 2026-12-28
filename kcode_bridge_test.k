import std;
import os;
import src.infrastructure.kcode_bridge;

fn main() {
    var root: u8[>..] = [];
    assert(cwd(root));
    var host = kcode_bridge::Bridge { .. };
    assert(kcode_bridge::init(host, root[..]));
    var out: u8[>..] = [];
    assert(kcode_bridge::clear_provider_history(host, out));
    assert(kcode_bridge::dispatch(host, "rpc.local_device", "{}", out));
    assert(find(out[..], "pureK") >= 0);
    assert(kcode_bridge::dispatch(host, "agents.list_models", "{}", out));
    assert(kcode_bridge::dispatch(host, "agents.list_skills", "{}", out));
    assert(kcode_bridge::dispatch(host, "mcp.list_servers", "{}", out));
    assert(kcode_bridge::dispatch(host, "plugins.list", "{}", out));
    assert(kcode_bridge::dispatch(host, "notifications.watch", "{}", out));
    assert(find(out[..], "unread") >= 0);
    assert(kcode_bridge::dispatch(host, "klang.toolchain_info", "{}", out));
    assert(find(out[..], "pureK") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.engine_info", "{}", out));
    assert(find(out[..], "revision") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.watch_notifications", "{}", out));
    assert(find(out[..], "unread") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.list_models", "{}", out));
    assert(find(out[..], "models") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.get_klang_toolchain", "{}", out));
    assert(find(out[..], "compiler") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.list_builtin_skills", "{}", out));
    assert(find(out[..], "skills") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.watch_workspace_git_status", "{}", out));
    assert(find(out[..], "status") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.watch_checkout_diffs", "{}", out));
    assert(find(out[..], "diffs") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.list_branches", "{}", out));
    assert(find(out[..], "branches") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.list_refs", "{}", out));
    assert(find(out[..], "refs") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.list_git_history", "{}", out));
    assert(find(out[..], "history") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.search_git_history", "{\"query\":\"KCode\"}", out));
    assert(find(out[..], "history") >= 0);
    assert(!kcode_bridge::dispatch(host, "rpc.search_git_history", "{\"query\":\"bad\nquery\"}", out));
    assert(kcode_bridge::dispatch(host, "rpc.search_workspace_content", "{\"query\":\"KCode\"}", out));
    assert(find(out[..], "matches") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.create_workspace_entry", "{\"path\":\".kcode-created\"}", out));
    assert(file_exists(str(root[..], "/.kcode-created")));
    assert(kcode_bridge::dispatch(host, "rpc.delete_workspace_entry", "{\"path\":\".kcode-created\"}", out));
    assert(!file_exists(str(root[..], "/.kcode-created")));
    assert(kcode_bridge::write_workspace_file(host, ".kcode-move-source", "move-me"));
    assert(kcode_bridge::dispatch(host, "rpc.move_workspace_entry", "{\"path\":\".kcode-move-source\",\"to\":\".kcode-move-target\"}", out));
    assert(!file_exists(str(root[..], "/.kcode-move-source")) && file_exists(str(root[..], "/.kcode-move-target")));
    assert(kcode_bridge::dispatch(host, "rpc.move_workspace_entry", "{\"path\":\"../escape\",\"to\":\".kcode-bad\"}", out));
    assert(find(out[..], "\"accepted\":false") >= 0);
    assert(kcode_bridge::delete_workspace_entry(host, ".kcode-move-target"));
    assert(kcode_bridge::dispatch(host, "rpc.watch_background_commands", "{}", out));
    assert(find(out[..], "commands") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.device_stats", "{}", out));
    assert(find(out[..], "providerHistoryBytes") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.get_background_settings", "{}", out));
    assert(find(out[..], "historyLimitBytes") >= 0);
    assert(kcode_bridge::dispatch(host, "preview.open", "{}", out));
    assert(find(out[..], "\"state\":\"open\"") >= 0);
    assert(find(out[..], "http://127.0.0.1:3000") >= 0);
    assert(kcode_bridge::dispatch(host, "rpc.watch_previews", "{}", out));
    assert(find(out[..], "KChat Preview") >= 0);
    assert(kcode_bridge::dispatch(host, "preview.close", "{}", out));
    assert(kcode_bridge::dispatch(host, "terminal.open", "{}", out));
    assert(find(out[..], "opened") >= 0);
    assert(kcode_bridge::run_terminal_command(host, "printf KCode", out));
    assert(find(out[..], "KCode") >= 0);
    assert(kcode_bridge::dispatch(host, "terminal.subscribe", "{}", out));
    assert(find(out[..], "KCode") >= 0);
    assert(kcode_bridge::dispatch(host, "terminal.status", "{}", out));
    assert(find(out[..], "active\":true") >= 0);
    assert(kcode_bridge::dispatch(host, "chat.queue_message", "{\"text\":\"run KCode\",\"commandId\":\"bridge-agent\"}", out));
    assert(find(out[..], "bridge-agent") >= 0);
    assert(kcode_bridge::dispatch(host, "chat.queue_message", "{\"text\":\"run KCode\",\"commandId\":\"bridge-agent\"}", out));
    assert(find(out[..], "duplicate\":true") >= 0);
    assert(kcode_bridge::dispatch(host, "workspace.write_file", "{\"path\":\".kcode-bridge-test\",\"content\":\"ok\"}", out));
    assert(file_exists(str(root[..], "/.kcode-bridge-test")));
    assert(kcode_bridge::dispatch(host, "workspace.read_file", "{\"path\":\".kcode-bridge-test\"}", out));
    assert(find(out[..], "content") >= 0);
    assert(kcode_bridge::dispatch(host, "workspace.list_files", "{\"path\":\".\"}", out));
    assert(find(out[..], ".kcode-bridge-test") >= 0);
    assert(delete_file(str(root[..], "/.kcode-bridge-test")));
    assert(kcode_bridge::write_workspace_file(host, ".kcode-editor-test", "editable KCode content"));
    var editor_content: u8[>..] = [];
    assert(kcode_bridge::read_workspace_file(host, ".kcode-editor-test", editor_content));
    assert(editor_content[..] == "editable KCode content");
    assert(delete_file(str(root[..], "/.kcode-editor-test")));
    assert(setenv("KCODE_PROVIDER_EXECUTABLE", "/bin/echo"));
    assert(kcode_bridge::configure_provider(host, "/bin/echo", "provider-output"));
    assert(kcode_bridge::run_provider(host, out));
    assert(find(out[..], "provider.spawned") >= 0);
    var provider_done = false;
    var provider_output_seen = false;
    for _ in 1000 {
        if kcode_bridge::poll_provider(host, out) {
            if find(out[..], "provider-output") >= 0 { provider_output_seen = true; }
            provider_done = find(out[..], "provider.exit") >= 0;
            if provider_done { break; }
        }
    }
    assert(provider_output_seen);
    assert(kcode_bridge::provider_history(host, out));
    assert(find(out[..], "provider-output") >= 0);
    var restored = kcode_bridge::Bridge { .. };
    assert(kcode_bridge::init(restored, root[..]));
    assert(kcode_bridge::provider_history(restored, out));
    assert(find(out[..], "provider-output") >= 0);
    assert(kcode_bridge::search_provider_history(restored, "provider-output", out));
    assert(find(out[..], "provider.search:hit:") >= 0);
    assert(find(out[..], "matches=1") >= 0);
    assert(find(out[..], "provider-output") >= 0);
    assert(!kcode_bridge::search_provider_history(restored, "missing-provider-log", out));
    assert(find(out[..], "provider.search:miss") >= 0);
    var history_chunk: u8[4096] = ['x'; 4096];
    history_chunk[4084..4096].copy_from("history-tail");
    for _ in 80 { kcode_bridge::append_provider_history(host, history_chunk[..]); }
    assert(host.provider_history_len <= 262144);
    assert(kcode_bridge::provider_history(host, out));
    assert(find(out[..], "history-tail") >= 0);
    assert(out.len <= 262144);
    if !provider_done { assert(kcode_bridge::stop_provider(host, out)); }
    assert(kcode_bridge::configure_provider(host, "/bin/false", ""));
    assert(kcode_bridge::run_provider(host, out));
    var provider_failed = false;
    for _ in 2000 {
        if kcode_bridge::poll_provider(host, out) {
            if find(out[..], "provider.failed") >= 0 { provider_failed = true; }
        }
        if provider_failed { break; }
    }
    assert(provider_failed);
    assert(kcode_bridge::provider_history(host, out));
    assert(find(out[..], "provider.failed") >= 0);
    assert(find(out[..], "provider.auto_recovered") >= 0);
    for _ in 2000 {
        if host.provider_pid < 0 { break; }
        let _ = kcode_bridge::poll_provider(host, out);
    }
    assert(kcode_bridge::clear_provider_history(host, out));
    assert(!kcode_bridge::provider_history(host, out));
    var cleared_log: u8[>..] = [];
    assert(read_file(str(root[..], "/.kcode-provider.log"), cleared_log));
    assert(cleared_log.len == 0);
    assert(kcode_bridge::recover_provider(host, out));
    assert(find(out[..], "provider.recovered") >= 0);
    assert(kcode_bridge::stop_provider(host, out));
    assert(kcode_bridge::configure_provider(host, "/bin/false", ""));
    assert(kcode_bridge::run_provider(host, out));
    for _ in 2000 {
        if kcode_bridge::poll_provider(host, out) && find(out[..], "provider.failed") >= 0 { break; }
    }
    for _ in 2000 {
        if host.provider_pid < 0 { break; }
        let _ = kcode_bridge::poll_provider(host, out);
    }
    assert(kcode_bridge::retry_provider(host, out));
    assert(find(out[..], "provider.retry:1") >= 0);
    for _ in 2000 { if kcode_bridge::poll_provider(host, out) && find(out[..], "provider.failed") >= 0 { break; } }
    assert(kcode_bridge::configure_provider(host, "/bin/echo", "restarted"));
    assert(kcode_bridge::restart_provider(host, out));
    assert(find(out[..], "provider.restarted") >= 0);
    let _ = kcode_bridge::stop_provider(host, out);
    let _ = unsetenv("KCODE_PROVIDER_EXECUTABLE");
}
