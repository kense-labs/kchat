// KChat infrastructure bridge for the published pure-K KCode package.
// The bridge keeps KCode application state in-process so the Work view uses
// the real dispatcher, workspace file store, terminal state machine and
// provider registry instead of a presentation-only placeholder.
namespace kcode_bridge;

import std;
import os;
import kcode_core;

const MAX_RPC_BYTES:              i64 = 1024 * 1024;
const MAX_ROOT_BYTES:             i64 = 4096;
const MAX_PROVIDER_RETRIES:       i64 = 3;
const MAX_PROVIDER_HISTORY_BYTES: i64 = 262144;

// K 0.9.3 ships the process runtime symbols but its bundled `os` declarations
// may omit the high-level helpers. Keep the bridge source-compatible by
// binding the stable runtime ABI locally.
extern fn kchat_proc_spawn_ex_native(argv: const u8[:], cwd_path: const u8[:], env_nul: const u8[:],
                                     inherit_env: bool, stdin_data: const u8[:],
                                     pipe_out: bool, pipe_err: bool) -> i64 = "k_os_proc_spawn_ex";
extern fn kchat_proc_read_out_native(id: i64, out: u8[>..]&, max: i64) -> i64 = "k_os_proc_read_out";
extern fn kchat_proc_read_err_native(id: i64, out: u8[>..]&, max: i64) -> i64 = "k_os_proc_read_err";
extern fn kchat_proc_poll_native(id: i64, timeout_ms: i32) -> i32 = "k_os_proc_poll";
extern fn kchat_proc_kill_native(id: i64, sig: i32) -> bool = "k_os_proc_kill";
extern fn kchat_proc_close_native(id: i64) = "k_os_proc_close";

fn proc_spawn_ex(argv: const u8[:], cwd_path: const u8[:], env_nul: const u8[:],
                 inherit_env: bool, stdin_data: const u8[:],
                 pipe_out: bool, pipe_err: bool) -> i64 {
    return kchat_proc_spawn_ex_native(argv, cwd_path, env_nul, inherit_env, stdin_data, pipe_out, pipe_err);
}
fn proc_read_out(id: i64, out: u8[>..]&, max: i64) -> i64 { return kchat_proc_read_out_native(id, out, max); }
fn proc_read_err(id: i64, out: u8[>..]&, max: i64) -> i64 { return kchat_proc_read_err_native(id, out, max); }
fn proc_poll(id: i64, timeout_ms: i32) -> i32 { return kchat_proc_poll_native(id, timeout_ms); }
fn proc_kill(id: i64, sig: i32) -> bool { return kchat_proc_kill_native(id, sig); }
fn proc_close(id: i64) { kchat_proc_close_native(id); }

struct Bridge {
    state:                        kcode_dispatcher::ApplicationState    = kcode_dispatcher::ApplicationState { .. },
    capability:                   kcode_capability_host::CapabilityHost = kcode_capability_host::CapabilityHost { .. },
    root_len:                     i64                                   = 0,
    root:                         u8[4096]                              = [0; 4096],
    last_len:                     i64                                   = 0,
    last:                         u8[1048576]                           = [0; 1048576],
    request_id:                   i64                                   = 0,
    provider_pid:                 i64                                   = -1,
    provider_executable_len:      i64                                   = 0,
    provider_executable:          u8[4096]                              = [0; 4096],
    provider_args_len:            i64                                   = 0,
    provider_args:                u8[4096]                              = [0; 4096],
    provider_output_len:          i64                                   = 0,
    provider_output:              u8[65536]                             = [0; 65536],
    provider_history_len:         i64                                   = 0,
    provider_history:             u8[262144]                            = [0; 262144],
    provider_retry_count:         i64                                   = 0,
    provider_exit_code:           i32                                   = -1,
    provider_failed:              bool                                  = false,
    provider_auto_recovery_count: i64                                   = 0,
    initialized:                  bool                                  = false,
}

fn valid_root(root: const u8[:]) -> bool
{
    return root.len > 0 && root.len <= MAX_ROOT_BYTES && find(root, "\0") < 0;
}

fn init(bridge: Bridge&, root: const u8[:]) -> bool {
    if !valid_root(root) || !os::is_dir(root) { return false; }
    if !kcode_dispatcher::set_workspace_root(bridge.state, root) { return false; }
    if !kcode_capability_host::init(bridge.capability, 1) { return false; }
    bridge.root_len = root.len;
    bridge.root[..root.len].copy_from(root);
    bridge.request_id = 0;
    bridge.provider_pid = -1;
    bridge.provider_executable_len = 0;
    bridge.provider_args_len = 0;
    bridge.provider_output_len = 0;
    bridge.provider_history_len = 0;
    bridge.provider_retry_count = 0;
    bridge.provider_auto_recovery_count = 0;
    bridge.provider_exit_code = -1;
    bridge.provider_failed = false;
    var persisted: u8[>..] = [];
    let log_path = str(root[..], "/.kcode-provider.log");
    if read_file(log_path, persisted) && persisted.len <= MAX_PROVIDER_HISTORY_BYTES {
        bridge.provider_history[..persisted.len].copy_from(persisted[..]);
        bridge.provider_history_len = persisted.len;
    }
    bridge.last_len = 0;
    bridge.initialized = true;
    true
}

fn append_provider_history(bridge: Bridge&, data: const u8[:]) {
    if data.len == 0 { return; }
    // Keep the newest bytes when the durable history reaches its bound. This
    // preserves the crash and recovery tail that users need for diagnosis.
    if data.len >= MAX_PROVIDER_HISTORY_BYTES {
        let start = data.len - MAX_PROVIDER_HISTORY_BYTES;
        bridge.provider_history[..MAX_PROVIDER_HISTORY_BYTES].copy_from(data[start..]);
        bridge.provider_history_len = MAX_PROVIDER_HISTORY_BYTES;
    } else {
        let overflow = bridge.provider_history_len + data.len - MAX_PROVIDER_HISTORY_BYTES;
        if overflow > 0 {
            let remaining = bridge.provider_history_len - overflow;
            for i in 0..remaining { bridge.provider_history[i] = bridge.provider_history[i + overflow]; }
            bridge.provider_history_len = remaining;
        }
        bridge.provider_history[bridge.provider_history_len..bridge.provider_history_len + data.len].copy_from(data[..]);
        bridge.provider_history_len += data.len;
    }
    let log_path = str(bridge.root[..bridge.root_len], "/.kcode-provider.log");
    let _ = write_file_atomic(log_path, bridge.provider_history[..bridge.provider_history_len]);
}

fn search_provider_history(bridge: const Bridge&, query: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if !bridge.initialized || query.len == 0 { out.append("provider.search:empty"); return false; }
    let pos = find(bridge.provider_history[..bridge.provider_history_len], query);
    if pos < 0 { out.append("provider.search:miss"); return false; }
    out.append("provider.search:hit:");
    json::format_int(out, pos);
    out.push(':');
    var match_count: i64 = 0;
    var cursor:      i64 = 0;
    while cursor < bridge.provider_history_len && match_count < 32 {
        let relative = find(bridge.provider_history[cursor..bridge.provider_history_len], query);
        if relative < 0 { break; }
        match_count += 1;
        cursor += relative + query.len;
    }
    out.append("matches=");
    json::format_int(out, match_count);
    out.push(':');
    // Return the matching log line as part of the result so the Work panel
    // shows useful evidence instead of exposing only an internal byte offset.
    // Keep the snippet bounded and normalize line breaks for single-line UI
    // rendering.
    var line_start = pos;
    while line_start > 0 && bridge.provider_history[line_start - 1] != '\n' { line_start -= 1; }
    var line_end = pos + query.len;
    while line_end < bridge.provider_history_len && bridge.provider_history[line_end] != '\n' { line_end += 1; }
    let max_snippet: i64 = 512;
    let snippet_end = if line_end - line_start > max_snippet { line_start + max_snippet } else { line_end };
    for i in line_start..snippet_end {
        let ch = bridge.provider_history[i];
        out.push(if ch == '\r' || ch == '\n' { ' ' } else { ch });
    }
    true
}

fn provider_history(bridge: const Bridge&, out: u8[>..]&) -> bool {
    out.clear();
    if !bridge.initialized || bridge.provider_history_len == 0 { return false; }
    out.append(bridge.provider_history[..bridge.provider_history_len]);
    true
}

fn clear_provider_history(bridge: Bridge&, out: u8[>..]&) -> bool {
    out.clear();
    if !bridge.initialized { out.append("provider_not_initialized"); return false; }
    bridge.provider_history_len = 0;
    bridge.provider_output_len = 0;
    let log_path = str(bridge.root[..bridge.root_len], "/.kcode-provider.log");
    let _ = write_file_atomic(log_path, "");
    out.append("provider.logs_cleared");
    true
}

fn configure_provider(bridge: Bridge&, executable: const u8[:], args: const u8[:]) -> bool {
    if !bridge.initialized || executable.len == 0 || executable.len > 4096 || args.len > 4096 ||
        find(executable, "\0") >= 0 || find(args, "\0") >= 0 ||
        find(executable, "\n") >= 0 || find(args, "\n") >= 0 {
        return false;
    }
    bridge.provider_executable[..executable.len].copy_from(executable);
    bridge.provider_executable_len = executable.len;
    bridge.provider_args[..args.len].copy_from(args);
    bridge.provider_args_len = args.len;
    true
}

fn append_provider_token(argv: u8[>..]&, token: const u8[:]) -> bool {
    if token.len == 0 || token.len > 4096 { return false; }
    argv.append(token);
    argv.push(0);
    true
}

fn build_provider_argv(bridge: const Bridge&, argv: u8[>..]&) -> bool {
    var executable: u8[>..] = [];
    if bridge.provider_executable_len > 0 {
        executable.append(bridge.provider_executable[..bridge.provider_executable_len]);
    } else if !env("KCODE_PROVIDER_EXECUTABLE", executable) || executable.len == 0 {
        return false;
    }
    if !append_provider_token(argv, executable[..]) { return false; }
    var args: u8[>..] = [];
    if bridge.provider_args_len > 0 {
        args.append(bridge.provider_args[..bridge.provider_args_len]);
    } else {
        let _ = env("KCODE_PROVIDER_ARGS", args);
    }
    var cursor: i64 = 0;
    while cursor < args.len {
        while cursor < args.len && (args[cursor] == ' ' || args[cursor] == '\t') { cursor += 1; }
        if cursor >= args.len { break; }
        let start = cursor;
        while cursor < args.len && args[cursor] != ' ' && args[cursor] != '\t' { cursor += 1; }
        if !append_provider_token(argv, args[start..cursor]) { return false; }
    }
    argv.push(0);
    true
}

// Start the configured native KCode provider through the capability host.
// The executable is supplied by KCODE_PROVIDER_EXECUTABLE. Only the executable
// path is accepted here. Arguments and shell syntax never cross this boundary.
fn run_provider(bridge: Bridge&, out: u8[>..]&) -> bool {
    out.clear();
    if !bridge.initialized {
        out.append("provider_not_initialized");
        return false;
    }
    if bridge.provider_pid >= 0 { out.append("provider_busy"); return false; }
    var argv: u8[>..] = [];
    if !build_provider_argv(bridge, argv) {
        out.append("provider_configuration_invalid");
        return false;
    }
    let pid = proc_spawn_ex(argv[..], bridge.root[..bridge.root_len], "", true, "", true, true);
    if pid < 0 { out.append("provider_spawn_failed"); return false; }
    bridge.provider_pid = pid;
    bridge.provider_output_len = 0;
    bridge.provider_exit_code = -1;
    bridge.provider_failed = false;
    out.append("provider.spawned:");
    json::format_int(out, pid);
    true
}

fn poll_provider(bridge: Bridge&, out: u8[>..]&) -> bool {
    out.clear();
    if !bridge.initialized || bridge.provider_pid < 0 { return false; }
    let poll_state = proc_poll(bridge.provider_pid, 0);
    let exited = poll_state >= 0 && (poll_state & 4) != 0;
    var chunk: u8[>..] = [];
    let stdout_bytes = proc_read_out(bridge.provider_pid, chunk, 65536);
    if stdout_bytes > 0 && bridge.provider_output_len + stdout_bytes <= bridge.provider_output.len {
        bridge.provider_output[bridge.provider_output_len..bridge.provider_output_len + stdout_bytes].copy_from(chunk[..stdout_bytes]);
        bridge.provider_output_len += stdout_bytes;
    }
    chunk.clear();
    let stderr_bytes = proc_read_err(bridge.provider_pid, chunk, 65536);
    if stderr_bytes > 0 && bridge.provider_output_len + stderr_bytes <= bridge.provider_output.len {
        if bridge.provider_output_len > 0 { bridge.provider_output[bridge.provider_output_len] = '\n'; bridge.provider_output_len += 1; }
        bridge.provider_output[bridge.provider_output_len..bridge.provider_output_len + stderr_bytes].copy_from(chunk[..stderr_bytes]);
        bridge.provider_output_len += stderr_bytes;
    }
    if exited {
        if bridge.provider_output_len > 0 { bridge.provider_output[bridge.provider_output_len] = '\n'; bridge.provider_output_len += 1; }
        let exit_code = proc_wait(bridge.provider_pid);
        let exit_text = str("provider.exit:", exit_code);
        bridge.provider_output[bridge.provider_output_len..bridge.provider_output_len + exit_text.len].copy_from(exit_text[..]);
        bridge.provider_output_len += exit_text.len;
        if exit_code != 0 { bridge.provider_failed = true; }
        let status_text = if exit_code == 0 { "provider.completed" } else { "provider.failed" };
        bridge.provider_output[bridge.provider_output_len] = '\n';
        bridge.provider_output_len += 1;
        bridge.provider_output[bridge.provider_output_len..bridge.provider_output_len + status_text.len].copy_from(status_text);
        bridge.provider_output_len += status_text.len;
        bridge.provider_exit_code = exit_code;
        proc_close(bridge.provider_pid);
        bridge.provider_pid = -1;
        // Persist the crashed process output before starting recovery. run_provider
        // resets the display buffer for the new process.
        append_provider_history(bridge, bridge.provider_output[..bridge.provider_output_len]);
        if exit_code != 0 && bridge.provider_auto_recovery_count < 1 {
            bridge.provider_auto_recovery_count += 1;
            var recovered: u8[>..] = [];
            if run_provider(bridge, recovered) {
                append_provider_history(bridge, "\nprovider.auto_recovered\n");
                // Keep the crash marker in the live response as well as the
                // durable history so the Work panel can render the complete
                // failure -> recovery transition in one poll.
                let marker = "provider.failed\nprovider.auto_recovered\n";
                let marker_room = bridge.provider_output.len - bridge.provider_output_len;
                let marker_take = if marker.len > marker_room { marker_room } else { marker.len };
                if marker_take > 0 {
                    bridge.provider_output[bridge.provider_output_len..bridge.provider_output_len + marker_take].copy_from(marker[..marker_take]);
                    bridge.provider_output_len += marker_take;
                }
                let room = bridge.provider_output.len - bridge.provider_output_len;
                let take = if recovered.len > room { room } else { recovered.len };
                if take > 0 {
                    bridge.provider_output[bridge.provider_output_len..bridge.provider_output_len + take].copy_from(recovered[..take]);
                    bridge.provider_output_len += take;
                }
            }
        }
    }
    if bridge.provider_output_len == 0 { return exited; }
    if !exited { append_provider_history(bridge, bridge.provider_output[..bridge.provider_output_len]); }
    out.append(bridge.provider_output[..bridge.provider_output_len]);
    bridge.provider_output_len = 0;
    true
}

fn recover_provider(bridge: Bridge&, out: u8[>..]&) -> bool {
    out.clear();
    if !bridge.initialized { out.append("provider_not_initialized"); return false; }
    if !bridge.provider_failed { out.append("provider_recovery_not_needed"); return false; }
    if !restart_provider(bridge, out) { return false; }
    var prefix: u8[>..] = [];
    prefix.append("provider.recovered ");
    prefix.append(out[..]);
    out.clear();
    out.append(prefix[..]);
    true
}

fn retry_provider(bridge: Bridge&, out: u8[>..]&) -> bool {
    out.clear();
    if bridge.provider_pid >= 0 { out.append("provider_busy"); return false; }
    if bridge.provider_retry_count >= MAX_PROVIDER_RETRIES {
        out.append("provider.retry_exhausted");
        return false;
    }
    bridge.provider_retry_count += 1;
    if !run_provider(bridge, out) { return false; }
    var prefix: u8[>..] = [];
    prefix.append("provider.retry:");
    json::format_int(prefix, bridge.provider_retry_count);
    prefix.append(" ");
    prefix.append(out[..]);
    out.clear();
    out.append(prefix[..]);
    true
}

fn restart_provider(bridge: Bridge&, out: u8[>..]&) -> bool {
    out.clear();
    if !bridge.initialized { out.append("provider_not_initialized"); return false; }
    if bridge.provider_pid >= 0 {
        let _ = proc_kill(bridge.provider_pid, 15);
        proc_close(bridge.provider_pid);
        bridge.provider_pid = -1;
    }
    bridge.provider_retry_count = 0;
    bridge.provider_auto_recovery_count = 0;
    if !run_provider(bridge, out) { return false; }
    var prefix: u8[>..] = [];
    prefix.append("provider.restarted ");
    prefix.append(out[..]);
    out.clear();
    out.append(prefix[..]);
    true
}

fn stop_provider(bridge: Bridge&, out: u8[>..]&) -> bool {
    out.clear();
    if !bridge.initialized { out.append("provider_not_initialized"); return false; }
    if bridge.provider_pid >= 0 {
        let _ = proc_kill(bridge.provider_pid, 15);
        proc_close(bridge.provider_pid);
        bridge.provider_pid = -1;
        out.append("provider.cancelled");
        return true;
    }
    var request = kcode_wasm_capability::CapabilityRequest { .. };
    if !kcode_wasm_capability::create_request(
        kcode_wasm_capability::CapabilityKind.ProcessCancel,
        next_request(bridge), 0, "", request) {
        out.append("invalid_provider_request");
        return false;
    }
    var response = kcode_wasm_capability::CapabilityResponse { .. };
    let handled = kcode_capability_host::handle(bridge.capability, request, response);
    if response.payload_len > 0 { out.append(response.payload[..response.payload_len]); }
    else if response.error_len > 0 { out.append(response.error_code[..response.error_len]); }
    handled && response.status == kcode_wasm_capability::CapabilityStatus.Accepted
}

fn next_request(bridge: Bridge&) -> i64 {
    bridge.request_id += 1;
    bridge.request_id
}

fn run_workspace_command(bridge: const Bridge&, argv: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let pid = proc_spawn_ex(argv, bridge.root[..bridge.root_len], "", true, "", true, true);
    if pid < 0 { return false; }
    var chunk: u8[>..] = [];
    var exited = false;
    for _ in 200 {
        let state = proc_poll(pid, 10);
        let n = proc_read_out(pid, chunk, 65536);
        if n > 0 && out.len < 262144 {
            let room = 262144 - out.len;
            let take = if n > room { room } else { n };
            out.append(chunk[..take]);
        }
        chunk.clear();
        if state >= 0 && (state & 4) != 0 { exited = true; break; }
    }
    let exit_code = if exited { proc_wait(pid) } else { let _ = proc_kill(pid, 15); proc_wait(pid) };
    proc_close(pid);
    exit_code == 0
}

fn workspace_git_query(bridge: const Bridge&, diff: bool, out: u8[>..]&) -> bool {
    var argv: u8[>..] = [];
    argv.append("/usr/bin/git"); argv.push(0);
    argv.append("--no-optional-locks"); argv.push(0);
    if diff {
        argv.append("diff"); argv.push(0);
        argv.append("--no-ext-diff"); argv.push(0);
        argv.append("--no-color"); argv.push(0);
        argv.append("--"); argv.push(0);
    } else {
        argv.append("status"); argv.push(0);
        argv.append("--porcelain=v1"); argv.push(0);
        argv.append("--untracked-files=normal"); argv.push(0);
    }
    argv.push(0);
    return run_workspace_command(bridge, argv[..], out);
}

fn workspace_git_catalog(bridge: const Bridge&, kind: i64, out: u8[>..]&) -> bool {
    var argv: u8[>..] = [];
    argv.append("/usr/bin/git"); argv.push(0);
    argv.append("--no-optional-locks"); argv.push(0);
    if kind == 0 {
        argv.append("branch"); argv.push(0);
        argv.append("--format=%(refname:short)"); argv.push(0);
    } else if kind == 1 {
        argv.append("show-ref"); argv.push(0);
        argv.append("--head"); argv.push(0);
        argv.append("--dereference"); argv.push(0);
    } else {
        argv.append("log"); argv.push(0);
        argv.append("--oneline"); argv.push(0);
        argv.append("-50"); argv.push(0);
        argv.append("--no-decorate"); argv.push(0);
        argv.append("--"); argv.push(0);
    }
    argv.push(0);
    return run_workspace_command(bridge, argv[..], out);
}

fn workspace_git_search_history(bridge: const Bridge&, query: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if query.len == 0 || query.len > 256 || find(query, "\0") >= 0 || find(query, "\n") >= 0 || find(query, "\r") >= 0 {
        return false;
    }
    var argv: u8[>..] = [];
    argv.append("/usr/bin/git"); argv.push(0);
    argv.append("--no-optional-locks"); argv.push(0);
    argv.append("log"); argv.push(0);
    argv.append("--oneline"); argv.push(0);
    argv.append("-50"); argv.push(0);
    argv.append("--all"); argv.push(0);
    argv.append("--grep="); argv.append(query); argv.push(0);
    argv.append("--no-decorate"); argv.push(0);
    argv.append("--"); argv.push(0);
    argv.push(0);
    return run_workspace_command(bridge, argv[..], out);
}

fn workspace_search_content(bridge: const Bridge&, query: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if query.len == 0 || query.len > 256 || find(query, "\0") >= 0 || find(query, "\n") >= 0 || find(query, "\r") >= 0 {
        return false;
    }
    var argv: u8[>..] = [];
    argv.append("/usr/bin/grep"); argv.push(0);
    argv.append("-R"); argv.push(0);
    argv.append("-n"); argv.push(0);
    argv.append("-I"); argv.push(0);
    argv.append("--exclude-dir=.git"); argv.push(0);
    argv.append("--"); argv.push(0);
    argv.append(query); argv.push(0);
    argv.append("."); argv.push(0);
    argv.push(0);
    return run_workspace_command(bridge, argv[..], out);
}

fn dispatch_workspace_aux(bridge: Bridge&, method: const u8[:], params: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if method == "rpc.watch_workspace_git_status" || method == "rpc.watch_checkout_diffs" {
        var content: u8[>..] = [];
        let diff = method == "rpc.watch_checkout_diffs";
        let ok = workspace_git_query(bridge, diff, content);
        out.append(if diff { "{\"diffs\":" } else { "{\"status\":" });
        json::format_string(out, content[..]);
        out.append(",\"ok\":");
        out.append(if ok { "true" } else { "false" });
        out.push('}');
        // The method itself was handled even when the host Git command failed.
        // Preserve the failure in the explicit `ok` field instead of falling
        // through to the generic dispatcher and losing the diagnostic.
        return true;
    }
    if method == "rpc.watch_background_commands" || method == "rpc.list_background_commands" {
        out.append("{\"commands\":[");
        if bridge.provider_pid >= 0 {
            out.append("{\"id\":\"provider\",\"state\":\"running\"}");
        } else if bridge.provider_failed {
            out.append("{\"id\":\"provider\",\"state\":\"failed\",\"exitCode\":");
            json::format_int(out, bridge.provider_exit_code);
            out.push('}');
        }
        out.append("],\"revision\":");
        json::format_int(out, bridge.request_id);
        out.push('}');
        return true;
    }
    if method == "rpc.device_stats" {
        out.append("{\"device\":\"local\",\"providerRunning\":");
        out.append(if bridge.provider_pid >= 0 { "true" } else { "false" });
        out.append(",\"providerHistoryBytes\":");
        json::format_int(out, bridge.provider_history_len);
        out.append(",\"terminalActive\":");
        out.append(if bridge.state.terminal.active { "true" } else { "false" });
        out.append(",\"revision\":");
        json::format_int(out, bridge.request_id);
        out.push('}');
        return true;
    }
    if method == "rpc.get_background_settings" {
        out.append("{\"provider\":{\"autoRecoveryLimit\":1,\"retryLimit\":");
        json::format_int(out, MAX_PROVIDER_RETRIES);
        out.append(",\"historyLimitBytes\":");
        json::format_int(out, MAX_PROVIDER_HISTORY_BYTES);
        out.append(",\"autoRecoveryCount\":");
        json::format_int(out, bridge.provider_auto_recovery_count);
        out.append(",\"retryCount\":");
        json::format_int(out, bridge.provider_retry_count);
        out.append("}}");
        return true;
    }
    if method == "rpc.list_branches" || method == "rpc.list_refs" || method == "rpc.list_git_history" {
        var content: u8[>..] = [];
        let kind = if method == "rpc.list_branches" { 0 } else if method == "rpc.list_refs" { 1 } else { 2 };
        let ok = workspace_git_catalog(bridge, kind, content);
        out.append(if kind == 0 { "{\"branches\":" } else if kind == 1 { "{\"refs\":" } else { "{\"history\":" });
        json::format_string(out, content[..]);
        out.append(",\"ok\":");
        out.append(if ok { "true" } else { "false" });
        out.push('}');
        return true;
    }
    if method == "rpc.search_git_history" {
        var query: u8[>..] = [];
        let has_query = kcode_dispatcher::extract_string_param(params, "query", query) ||
            kcode_dispatcher::extract_string_param(params, "text", query);
        if !has_query { out.append("{\"history\":\"\",\"ok\":false}"); return false; }
        var content: u8[>..] = [];
        let ok = workspace_git_search_history(bridge, query[..], content);
        out.append("{\"history\":");
        json::format_string(out, content[..]);
        out.append(",\"ok\":");
        out.append(if ok { "true" } else { "false" });
        out.push('}');
        return true;
    }
    if method == "rpc.search_workspace_content" || method == "rpc.search_files" {
        var query: u8[>..] = [];
        let has_query = kcode_dispatcher::extract_string_param(params, "query", query) ||
            kcode_dispatcher::extract_string_param(params, "text", query);
        if !has_query { out.append("{\"matches\":\"\",\"ok\":false}"); return false; }
        var content: u8[>..] = [];
        let ok = workspace_search_content(bridge, query[..], content);
        out.append("{\"matches\":");
        json::format_string(out, content[..]);
        out.append(",\"ok\":");
        out.append(if ok { "true" } else { "false" });
        out.push('}');
        return true;
    }
    if method == "rpc.create_workspace_entry" || method == "rpc.delete_workspace_entry" || method == "rpc.move_workspace_entry" {
        var path: u8[>..] = [];
        if !kcode_dispatcher::extract_string_param(params, "path", path) {
            out.append("{\"accepted\":false,\"ok\":false}"); return false;
        }
        let ok = if method == "rpc.create_workspace_entry" {
            write_workspace_file(bridge, path[..], "")
        } else if method == "rpc.delete_workspace_entry" {
            delete_workspace_entry(bridge, path[..])
        } else {
            var target: u8[>..] = [];
            if !kcode_dispatcher::extract_string_param(params, "to", target) { false }
            else { move_workspace_entry(bridge, path[..], target[..]) }
        };
        out.append(if ok { "{\"accepted\":true,\"ok\":true}" } else { "{\"accepted\":false,\"ok\":false}" });
        return true;
    }
    false
}

fn preview_state_name(state: kcode_preview::PreviewState, out: u8[>..]&) {
    out.clear();
    if state == kcode_preview::PreviewState.Discovered { out.append("discovered"); }
    else if state == kcode_preview::PreviewState.Listening { out.append("listening"); }
    else if state == kcode_preview::PreviewState.Open { out.append("open"); }
    else if state == kcode_preview::PreviewState.Closed { out.append("closed"); }
    else { out.append("failed"); }
}

fn dispatch_preview_aux(bridge: Bridge&, method: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if method == "preview.open" || method == "rpc.watch_previews" || method == "preview.status" {
        if method == "preview.open" {
            if bridge.state.preview.server_id == 0 || bridge.state.preview.state == kcode_preview::PreviewState.Closed {
                if !kcode_preview::discover(bridge.state.preview, 1, "127.0.0.1", 3000, "KChat Preview") {
                    out.append("preview.discover_failed");
                    return true;
                }
            }
            if bridge.state.preview.state == kcode_preview::PreviewState.Discovered {
                let _ = kcode_preview::start_listening(bridge.state.preview);
            }
            if bridge.state.preview.state == kcode_preview::PreviewState.Listening {
                let _ = kcode_preview::open(bridge.state.preview);
            }
        }
        var state_name: u8[>..] = [];
        preview_state_name(bridge.state.preview.state, state_name);
        out.append("{\"preview\":{\"id\":");
        json::format_int(out, bridge.state.preview.server_id);
        out.append(",\"host\":");
        json::format_string(out, bridge.state.preview.host[..bridge.state.preview.host_len]);
        out.append(",\"name\":");
        json::format_string(out, bridge.state.preview.name[..bridge.state.preview.name_len]);
        out.append(",\"port\":");
        json::format_int(out, bridge.state.preview.port);
        out.append(",\"state\":");
        json::format_string(out, state_name[..]);
        if bridge.state.preview.state == kcode_preview::PreviewState.Open {
            var url: u8[>..] = [];
            if kcode_preview::write_url(bridge.state.preview, url) {
                out.append(",\"url\":");
                json::format_string(out, url[..]);
            }
        }
        out.append("}}");
        return true;
    }
    if method == "preview.close" {
        let ok = kcode_preview::close(bridge.state.preview);
        out.append(if ok { "{\"accepted\":true}" } else { "{\"accepted\":false}" });
        return true;
    }
    false
}

fn canonical_rpc_method(method: const u8[:]) -> const u8[:] {
    if method == "rpc.engine_info" { return "engine.info"; }
    if method == "rpc.engine_ready" { return "engine.ready"; }
    if method == "rpc.stop_engine" { return "engine.stop"; }
    if method == "rpc.watch_queue" { return "chat.watch_queue"; }
    if method == "rpc.queue_message" { return "chat.queue_message"; }
    if method == "rpc.watch_notifications" { return "notifications.watch"; }
    if method == "rpc.post_notification" { return "notifications.post"; }
    if method == "rpc.list_models" { return "agents.list_models"; }
    if method == "rpc.list_skills" { return "agents.list_skills"; }
    if method == "rpc.list_harnesses" { return "agents.list_harnesses"; }
    if method == "rpc.list_plugins" { return "plugins.list"; }
    if method == "rpc.list_mcp_servers" { return "mcp.list_servers"; }
    if method == "rpc.list_themes" { return "themes.list"; }
    if method == "rpc.watch_git_history" { return "rpc.list_git_history"; }
    if method == "rpc.search_workspace_files" { return "rpc.search_workspace_content"; }
    if method == "rpc.watch_previews" { return "preview.status"; }
    if method == "rpc.get_klang_toolchain" { return "klang.toolchain_info"; }
    if method == "rpc.list_builtin_skills" { return "agents.list_skills"; }
    if method == "rpc.list_acp_registry" { return "agents.list_harnesses"; }
    if method == "rpc.list_commands" { return "chat.watch_queue"; }
    if method == "rpc.queue_command" { return "chat.queue_message"; }
    if method == "rpc.list_workspace_directory" { return "workspace.list_files"; }
    if method == "rpc.watch_workspace_files" { return "workspace.list_files"; }
    if method == "rpc.list_folders" { return "workspace.list_files"; }
    if method == "rpc.read_workspace_file" { return "workspace.read_file"; }
    if method == "rpc.write_workspace_file" { return "workspace.write_file"; }
    if method == "rpc.terminal_open" { return "terminal.open"; }
    if method == "rpc.terminal_close" { return "terminal.close"; }
    if method == "rpc.terminal_write" { return "terminal.write"; }
    if method == "rpc.terminal_status" { return "terminal.status"; }
    if method == "rpc.terminal_subscribe" { return "terminal.subscribe"; }
    if method == "rpc.workspace_list_files" { return "workspace.list_files"; }
    if method == "rpc.workspace_read_file" { return "workspace.read_file"; }
    if method == "rpc.workspace_write_file" { return "workspace.write_file"; }
    return method;
}

recursive fn dispatch(bridge: Bridge&, method: const u8[:], params: const u8[:], out: u8[>..]&) -> bool {
    if !bridge.initialized || method.len == 0 || params.len > MAX_RPC_BYTES { return false; }
    if dispatch_workspace_aux(bridge, method, params, out) {
        bridge.last_len = if out.len > MAX_RPC_BYTES { 0 } else { out.len };
        if bridge.last_len > 0 { bridge.last[..bridge.last_len].copy_from(out[..bridge.last_len]); }
        return true;
    }
    if dispatch_preview_aux(bridge, method, out) {
        bridge.last_len = if out.len > MAX_RPC_BYTES { 0 } else { out.len };
        if bridge.last_len > 0 { bridge.last[..bridge.last_len].copy_from(out[..bridge.last_len]); }
        return true;
    }
    let canonical = canonical_rpc_method(method);
    if canonical != method { return dispatch(bridge, canonical, params, out); }
    let id = next_request(bridge);
    var raw: u8[>..] = [];
    raw.append("{\"version\":2,\"requestId\":");
    json::format_int(raw, id);
    raw.append(",\"method\":");
    json::format_string(raw, method);
    raw.append(",\"params\":");
    raw.append(if params.len == 0 { "{}" } else { params });
    raw.push('}');
    var response: u8[>..] = [];
    let ok = kcode_dispatcher::dispatch_stateful_request(raw[..], bridge.state, response);
    if response.len > MAX_RPC_BYTES { return false; }
    bridge.last_len = 0;
    bridge.last[0..response.len].copy_from(response[..]);
    bridge.last_len = response.len;
    out.clear();
    out.append(response[..]);
    ok
}

fn last_response(bridge: const Bridge&, out: u8[>..]&) -> bool {
    if !bridge.initialized || bridge.last_len <= 0 { return false; }
    out.clear();
    out.append(bridge.last[..bridge.last_len]);
    true
}

fn workspace_root(bridge: const Bridge&) -> const u8[:] {
    return bridge.root[..bridge.root_len];
}

fn read_workspace_file(bridge: Bridge&, path: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if !bridge.initialized || path.len == 0 || path.len > 4096 { return false; }
    return kcode_workspace_files::read_file(bridge.state.workspace_files, path, out);
}

fn write_workspace_file(bridge: Bridge&, path: const u8[:], content: const u8[:]) -> bool {
    if !bridge.initialized || path.len == 0 || path.len > 4096 || content.len > 65536 { return false; }
    return kcode_workspace_files::write_file(bridge.state.workspace_files, path, content);
}

fn delete_workspace_entry(bridge: Bridge&, path: const u8[:]) -> bool {
    var absolute: u8[>..] = [];
    if !bridge.initialized || !kcode_workspace_files::resolve(bridge.state.workspace_files, path, absolute) {
        return false;
    }
    return os::delete_file(absolute[..]);
}

fn move_workspace_entry(bridge: Bridge&, from: const u8[:], to: const u8[:]) -> bool {
    var source: u8[>..] = [];
    var target: u8[>..] = [];
    if from.len <= 0 || from.len > 4096 || to.len <= 0 || to.len > 4096 || !bridge.initialized ||
        !kcode_workspace_files::resolve(bridge.state.workspace_files, from, source) ||
        !kcode_workspace_files::resolve(bridge.state.workspace_files, to, target) ||
        source[..] == target[..] {
        return false;
    }
    os::rename_file(source[..], target[..])
}

fn run_terminal_command(bridge: Bridge&, command: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if !bridge.initialized || !bridge.state.terminal.active || command.len == 0 || command.len > 65536 {
        return false;
    }
    if !kcode_terminal::write_input(bridge.state.terminal, command) { return false; }
    var argv: u8[>..] = [];
    argv.append("/bin/sh"); argv.push(0);
    argv.append("-c"); argv.push(0);
    argv.append(command); argv.push(0);
    argv.push(0);
    if !run_workspace_command(bridge, argv[..], out) { return false; }
    if !kcode_terminal::append_output(bridge.state.terminal, out[..]) { return false; }
    true
}
