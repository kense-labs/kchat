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
    assert(kcode_bridge::dispatch(host, "terminal.open", "{}", out));
    assert(find(out[..], "opened") >= 0);
    assert(kcode_bridge::dispatch(host, "terminal.write", "{\"text\":\"echo KCode\"}", out));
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
    assert(!kcode_bridge::search_provider_history(restored, "missing-provider-log", out));
    assert(find(out[..], "provider.search:miss") >= 0);
    if !provider_done { assert(kcode_bridge::stop_provider(host, out)); }
    assert(kcode_bridge::configure_provider(host, "/bin/false", ""));
    assert(kcode_bridge::run_provider(host, out));
    var provider_failed = false;
    for _ in 100 {
        if kcode_bridge::poll_provider(host, out) {
            if find(out[..], "provider.failed") >= 0 { provider_failed = true; }
        }
        if provider_failed { break; }
    }
    assert(provider_failed);
    assert(kcode_bridge::provider_history(host, out));
    assert(find(out[..], "provider.failed") >= 0);
    assert(find(out[..], "provider.auto_recovered") >= 0);
    for _ in 100 {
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
    for _ in 100 {
        if kcode_bridge::poll_provider(host, out) && find(out[..], "provider.failed") >= 0 { break; }
    }
    for _ in 100 {
        if host.provider_pid < 0 { break; }
        let _ = kcode_bridge::poll_provider(host, out);
    }
    assert(kcode_bridge::retry_provider(host, out));
    assert(find(out[..], "provider.retry:1") >= 0);
    for _ in 100 { if kcode_bridge::poll_provider(host, out) && find(out[..], "provider.failed") >= 0 { break; } }
    assert(kcode_bridge::configure_provider(host, "/bin/echo", "restarted"));
    assert(kcode_bridge::restart_provider(host, out));
    assert(find(out[..], "provider.restarted") >= 0);
    let _ = kcode_bridge::stop_provider(host, out);
    let _ = unsetenv("KCODE_PROVIDER_EXECUTABLE");
}
