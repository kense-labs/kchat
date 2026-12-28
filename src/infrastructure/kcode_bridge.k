// KChat infrastructure bridge for the published pure-K KCode package.
// The bridge keeps KCode application state in-process so the Work view uses
// the real dispatcher, workspace file store, terminal state machine and
// provider registry instead of a presentation-only placeholder.
namespace kcode_bridge;

import std;
import os;
import kcode_core;

const MAX_RPC_BYTES: i64 = 1024 * 1024;
const MAX_ROOT_BYTES: i64 = 4096;
const MAX_PROVIDER_RETRIES: i64 = 3;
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
    state:       kcode_dispatcher::ApplicationState = kcode_dispatcher::ApplicationState { .. },
    capability:  kcode_capability_host::CapabilityHost = kcode_capability_host::CapabilityHost { .. },
    root_len:    i64 = 0,
    root:        u8[4096] = [0; 4096],
    last_len:    i64 = 0,
    last:        u8[1048576] = [0; 1048576],
    request_id:  i64 = 0,
    provider_pid: i64 = -1,
    provider_executable_len: i64 = 0,
    provider_executable: u8[4096] = [0; 4096],
    provider_args_len: i64 = 0,
    provider_args: u8[4096] = [0; 4096],
    provider_output_len: i64 = 0,
    provider_output: u8[65536] = [0; 65536],
    provider_history_len: i64 = 0,
    provider_history: u8[262144] = [0; 262144],
    provider_retry_count: i64 = 0,
    provider_exit_code: i32 = -1,
    provider_failed: bool = false,
    provider_auto_recovery_count: i64 = 0,
    initialized: bool = false,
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
    if bridge.provider_history_len + data.len > MAX_PROVIDER_HISTORY_BYTES {
        bridge.provider_history_len = 0;
        let marker = "[provider log history cleared at capacity]\n";
        bridge.provider_history[..marker.len].copy_from(marker);
        bridge.provider_history_len = marker.len;
    }
    let room = MAX_PROVIDER_HISTORY_BYTES - bridge.provider_history_len;
    let take = if data.len > room { room } else { data.len };
    if take > 0 {
        bridge.provider_history[bridge.provider_history_len..bridge.provider_history_len + take].copy_from(data[..take]);
        bridge.provider_history_len += take;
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
                let marker = "provider.auto_recovered\n";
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

fn dispatch(bridge: Bridge&, method: const u8[:], params: const u8[:], out: u8[>..]&) -> bool {
    if !bridge.initialized || method.len == 0 || params.len > MAX_RPC_BYTES { return false; }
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
