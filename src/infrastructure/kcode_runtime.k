// Pure-K KCode Infrastructure Layer: real OS discovery, non-blocking streaming
// Claude Code / Codex / OpenCode / Custom agent runners, persistent-cwd
// non-blocking terminal runner, live K toolchain (`k check`/`test`/`verify`/`build`),
// real Git status/diff/log/branches/worktrees, workspace file I/O & `rg` search,
// and atomic local state persistence.

namespace kcode_runtime;

import std;
import os;
import ffi;
import json;
import src.domain.kcode_model;
import src.infrastructure.kcode_pty;

extern fn rt_proc_spawn_ex(argv: const u8[:], cwd_path: const u8[:], env_nul: const u8[:],
                           inherit_env: bool, stdin_data: const u8[:],
                           pipe_out: bool, pipe_err: bool) -> i64 = "k_os_proc_spawn_ex";
extern fn rt_proc_read_out(id: i64, out: u8[>..]&, max: i64) -> i64 = "k_os_proc_read_out";
extern fn rt_proc_read_err(id: i64, out: u8[>..]&, max: i64) -> i64 = "k_os_proc_read_err";
extern fn rt_proc_poll(id: i64, timeout_ms: i32) -> i32 = "k_os_proc_poll";
extern fn rt_proc_wait(id: i64) -> i32 = "k_os_proc_wait";
extern fn rt_proc_kill(id: i64, sig: i32) -> bool = "k_os_proc_kill";
extern fn rt_proc_close(id: i64) = "k_os_proc_close";
extern ptr fn call_setenv(fp: u64, name: const u8&, value: const u8&, overwrite: i32) -> i32;

var g_path_enriched: bool = false;

fn path_contains_entry(path_env: const u8[:], dir: const u8[:]) -> bool {
    if dir.len == 0 { return true; }
    var pos: i64 = 0;
    while pos < path_env.len {
        var end = pos;
        while end < path_env.len && path_env[end] != ':' { end += 1; }
        if end - pos == dir.len && path_env[pos..end] == dir { return true; }
        pos = end + 1;
    }
    return false;
}

fn append_path_if_dir(cur: u8[>..]&, dir: const u8[:]) {
    if dir.len == 0 || !os::is_dir(dir) || path_contains_entry(cur[..], dir) { return; }
    if cur.len > 0 { cur.push(':'); }
    cur.append(dir);
}

// Ensures macOS LaunchServices `.app` bundles inherit real developer CLI directories in PATH
// so spawned agents (`claude`/`codex`), Bash tool calls, and PTY shells can invoke `k`, `rg`, `git`, `node`, etc.
fn ensure_developer_path() {
    if g_path_enriched { return; }
    g_path_enriched = true;
    var cur: u8[>..] = [];
    let _ = env("PATH", cur);
    var next: u8[>..] = [];
    var home: u8[>..] = [];
    if env("HOME", home) && home.len > 0 {
        let h = home[..];
        let p1 = str(h, "/.local/bin"); append_path_if_dir(next, p1[..]);
        let p2 = str(h, "/.klang/current"); append_path_if_dir(next, p2[..]);
        let p3 = str(h, "/.cargo/bin"); append_path_if_dir(next, p3[..]);
        let p4 = str(h, "/.bun/bin"); append_path_if_dir(next, p4[..]);
        let p5 = str(h, "/.npm-global/bin"); append_path_if_dir(next, p5[..]);
        let p6 = str(h, "/.volta/bin"); append_path_if_dir(next, p6[..]);
        let p7 = str(h, "/.opencode/bin"); append_path_if_dir(next, p7[..]);
    }
    append_path_if_dir(next, "/opt/homebrew/bin");
    append_path_if_dir(next, "/opt/homebrew/sbin");
    append_path_if_dir(next, "/usr/local/bin");
    if cur.len > 0 {
        var pos: i64 = 0;
        while pos < cur.len {
            var end = pos;
            while end < cur.len && cur[end] != ':' { end += 1; }
            if end > pos && !path_contains_entry(next[..], cur[pos..end]) {
                if next.len > 0 { next.push(':'); }
                next.append(cur[pos..end]);
            }
            pos = end + 1;
        }
    }
    if next.len == 0 { return; }
    let lib = kcode_pty::ensure_libc();
    if lib == 0 { return; }
    let fp = ffi::dlsym(lib, "setenv");
    if fp == 0 { return; }
    var key_c: u8[>..] = [];
    key_c.append("PATH");
    key_c.push(0);
    next.push(0);
    let _ = call_setenv(fp, key_c[0], next[0], 1);
}

struct ToolEnv {
    harnesses:       kcode_model::HarnessInfo[8] = [kcode_model::HarnessInfo { .. }; 8],
    k_available:     bool                        = false,
    k_lsp_available: bool                        = false,
    k_path:          u8[..512]                   = "",
    k_version:       u8[..128]                   = "",
    git_path:        u8[..512]                   = "",
    rg_path:         u8[..512]                   = "",
    gh_path:         u8[..512]                   = "",
    probed:          bool                        = false,
}

struct AgentProcess {
    active:      bool                   = false,
    use_bidi:    bool                   = false,
    pid:         i64                    = -1,
    bidi:        kcode_pty::BidiProcess = kcode_pty::BidiProcess { .. },
    harness:     i32                    = kcode_model::HARNESS_CLAUDE,
    session_id:  u8[..64]               = "",
    started_ms:  i64                    = 0,
    tool_active: bool                   = false,
    line_buf:    u8[..65536]            = "",
}

struct StreamProcess {
    pid:        i64       = -1,
    exit_code:  i32       = 0,
    running:    bool      = false,
    action:     u8[..64]  = "",
    cwd:        u8[..1024] = "",
}

fn push_arg(argv: u8[>..]&, arg: const u8[:]) {
    argv.append(arg);
    argv.push(0);
}

fn push_split_args(argv: u8[>..]&, raw: const u8[:]) {
    var i: i64 = 0;
    while i < raw.len {
        while i < raw.len && (raw[i] == ' ' || raw[i] == '\t') { i += 1; }
        if i >= raw.len { break; }
        let s = i;
        while i < raw.len && raw[i] != ' ' && raw[i] != '\t' { i += 1; }
        if i > s { push_arg(argv, raw[s..i]); }
    }
}

// Fast bounded command runner (for git / --version / rg). Never freezes indefinitely.
fn run_capture(argv: const u8[:], cwd_path: const u8[:], max_bytes: i64, max_iters: i64,
               out: u8[>..]&, err_out: u8[>..]&) -> bool, i32 {
    out.clear();
    err_out.clear();
    let pid = rt_proc_spawn_ex(argv, cwd_path, "", true, "", true, true);
    if pid < 0 { return false, -1; }
    var chunk: u8[>..] = [];
    var exited = false;
    var iter: i64 = 0;
    while iter < max_iters {
        let st = rt_proc_poll(pid, 10);
        let n = rt_proc_read_out(pid, chunk, 32768);
        if n > 0 && out.len < max_bytes {
            let room = max_bytes - out.len;
            let take = if n > room { room } else { n };
            out.append(chunk[..take]);
        }
        chunk.clear();
        let ne = rt_proc_read_err(pid, chunk, 16384);
        if ne > 0 && err_out.len < 32768 {
            let room = 32768 - err_out.len;
            let take = if ne > room { room } else { ne };
            err_out.append(chunk[..take]);
        }
        chunk.clear();
        if st >= 0 && (st & 4) != 0 {
            // Drain any remaining pipe bytes after process exit
            let n2 = rt_proc_read_out(pid, chunk, 32768);
            if n2 > 0 && out.len < max_bytes {
                let room = max_bytes - out.len;
                let take = if n2 > room { room } else { n2 };
                out.append(chunk[..take]);
            }
            chunk.clear();
            let ne2 = rt_proc_read_err(pid, chunk, 16384);
            if ne2 > 0 && err_out.len < 32768 {
                let room = 32768 - err_out.len;
                let take = if ne2 > room { room } else { ne2 };
                err_out.append(chunk[..take]);
            }
            exited = true;
            break;
        }
        iter += 1;
    }
    let code = if exited { rt_proc_wait(pid) } else { let _ = rt_proc_kill(pid, 15); rt_proc_wait(pid) };
    rt_proc_close(pid);
    return exited && code == 0, code;
}

fn check_candidate(dir: const u8[:], name: const u8[:], out: u8[>..]&) -> bool {
    if dir.len == 0 || name.len == 0 { return false; }
    var p: u8[>..] = [];
    p.append(dir);
    if p[p.len - 1] != '/' { p.push('/'); }
    p.append(name);
    if os::file_exists(p[..]) && !os::is_dir(p[..]) {
        out.clear();
        out.append(p[..]);
        return true;
    }
    return false;
}

fn find_executable(name: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if name.len == 0 { return false; }
    if name[0] == '/' {
        if os::file_exists(name) && !os::is_dir(name) {
            out.append(name);
            return true;
        }
        return false;
    }
    var home: u8[>..] = [];
    if env("HOME", home) && home.len > 0 {
        if check_candidate(str(home[..], "/.local/bin"), name, out) { return true; }
        if check_candidate(str(home[..], "/.klang/current"), name, out) { return true; }
        if check_candidate(str(home[..], "/.cargo/bin"), name, out) { return true; }
        if check_candidate(str(home[..], "/.bun/bin"), name, out) { return true; }
        if check_candidate(str(home[..], "/.npm-global/bin"), name, out) { return true; }
        if check_candidate(str(home[..], "/.volta/bin"), name, out) { return true; }
        if check_candidate(str(home[..], "/.opencode/bin"), name, out) { return true; }
    }
    if check_candidate("/opt/homebrew/bin", name, out) { return true; }
    if check_candidate("/usr/local/bin", name, out) { return true; }
    if check_candidate("/usr/bin", name, out) { return true; }
    if check_candidate("/bin", name, out) { return true; }
    var path_env: u8[>..] = [];
    if env("PATH", path_env) && path_env.len > 0 {
        var pos: i64 = 0;
        while pos < path_env.len {
            var end = pos;
            while end < path_env.len && path_env[end] != ':' { end += 1; }
            if end > pos && check_candidate(path_env[pos..end], name, out) { return true; }
            pos = end + 1;
        }
    }
    return false;
}

fn probe_cli_version(exe: const u8[:], out_ver: u8[..128]&) {
    out_ver.clear();
    if exe.len == 0 { return; }
    var argv: u8[>..] = [];
    push_arg(argv, exe);
    push_arg(argv, "--version");
    argv.push(0);
    var stdout: u8[>..] = [];
    var stderr: u8[>..] = [];
    let ok, _ = run_capture(argv[..], "", 512, 120, stdout, stderr);
    if !ok && stdout.len == 0 { return; }
    let raw = if stdout.len > 0 { stdout[..] } else { stderr[..] };
    let nl = find(raw, "\n");
    let line = trim(if nl >= 0 { raw[..nl] } else { raw });
    kcode_model::copy128(out_ver, line);
}

fn discover_environment(env_out: ToolEnv&, custom_exec: const u8[:]) {
    ensure_developer_path();
    env_out = ToolEnv { .. };
    env_out.harnesses[0].kind = kcode_model::HARNESS_CLAUDE;
    env_out.harnesses[1].kind = kcode_model::HARNESS_CODEX;
    env_out.harnesses[2].kind = kcode_model::HARNESS_OPENCODE;
    env_out.harnesses[3].kind = kcode_model::HARNESS_CUSTOM;
    env_out.harnesses[4].kind = kcode_model::HARNESS_CURSOR;
    env_out.harnesses[5].kind = kcode_model::HARNESS_DEVIN;
    env_out.harnesses[6].kind = kcode_model::HARNESS_HERMES;
    env_out.harnesses[7].kind = kcode_model::HARNESS_PI;

    var found: u8[>..] = [];
    if find_executable("claude", found) {
        env_out.harnesses[0].available = true;
        kcode_model::copy512(env_out.harnesses[0].executable, found[..]);
        probe_cli_version(found[..], env_out.harnesses[0].version);
    }
    if find_executable("codex", found) {
        env_out.harnesses[1].available = true;
        kcode_model::copy512(env_out.harnesses[1].executable, found[..]);
        probe_cli_version(found[..], env_out.harnesses[1].version);
    }
    if find_executable("opencode", found) {
        env_out.harnesses[2].available = true;
        kcode_model::copy512(env_out.harnesses[2].executable, found[..]);
    }
    if custom_exec.len > 0 && find_executable(custom_exec, found) {
        env_out.harnesses[3].available = true;
        kcode_model::copy512(env_out.harnesses[3].executable, found[..]);
    }
    if find_executable("cursor-agent", found) || find_executable("agent", found) {
        env_out.harnesses[4].available = true;
        kcode_model::copy512(env_out.harnesses[4].executable, found[..]);
    }
    if find_executable("devin", found) {
        env_out.harnesses[5].available = true;
        kcode_model::copy512(env_out.harnesses[5].executable, found[..]);
    }
    if find_executable("hermes", found) {
        env_out.harnesses[6].available = true;
        kcode_model::copy512(env_out.harnesses[6].executable, found[..]);
    }
    if find_executable("pi", found) {
        env_out.harnesses[7].available = true;
        kcode_model::copy512(env_out.harnesses[7].executable, found[..]);
    }

    if find_executable("k", found) {
        env_out.k_available = true;
        kcode_model::copy512(env_out.k_path, found[..]);
        probe_cli_version(found[..], env_out.k_version);
        // Probe `k lsp --help` support cleanly
        var lsp_argv: u8[>..] = [];
        push_arg(lsp_argv, found[..]);
        push_arg(lsp_argv, "lsp");
        push_arg(lsp_argv, "--help");
        lsp_argv.push(0);
        var lo: u8[>..] = [];
        var le: u8[>..] = [];
        let ok_l, _ = run_capture(lsp_argv[..], "", 512, 80, lo, le);
        env_out.k_lsp_available = ok_l || find(lo[..], "lsp") >= 0 || find(le[..], "lsp") >= 0;
    }
    if find_executable("git", found) { kcode_model::copy512(env_out.git_path, found[..]); }
    else { kcode_model::copy512(env_out.git_path, "/usr/bin/git"); }
    if find_executable("rg", found) { kcode_model::copy512(env_out.rg_path, found[..]); }
    if find_executable("gh", found) { kcode_model::copy512(env_out.gh_path, found[..]); }
    env_out.probed = true;
}

// ---------------------------------------------------------------------------
// Real Non-Blocking Streaming Agent Drivers (Claude Code / Codex / OpenCode / Custom)
// ---------------------------------------------------------------------------

fn build_agent_argv(
    env_info:        const ToolEnv&,
    harness:         i32,
    cwd_path:        const u8[:],
    prompt:          const u8[:],
    model:           const u8[:],
    access_mode:     i32,
    effort:          i32,
    k_first:         bool,
    resume_id:       const u8[:],
    mcp_config_path: const u8[:],
    strict_mcp:      bool,
    custom_exec:     const u8[:],
    custom_args:     const u8[:],
    out_argv:        u8[>..]&,
    out_err:         u8[>..]&,
    plan_mode:       bool = false,
) -> bool {
    out_argv.clear();
    out_err.clear();
    if prompt.len == 0 || prompt.len > kcode_model::MAX_PROMPT_BYTES {
        out_err.append("Prompt is empty or exceeds size limit");
        return false;
    }

    if harness == kcode_model::HARNESS_CLAUDE {
        if !env_info.harnesses[0].available || env_info.harnesses[0].executable.len == 0 {
            out_err.append("Claude Code CLI (`claude`) not found in PATH");
            return false;
        }
        push_arg(out_argv, env_info.harnesses[0].executable[..]);
        push_arg(out_argv, "--print");
        push_arg(out_argv, "--input-format");
        push_arg(out_argv, "stream-json");
        push_arg(out_argv, "--output-format");
        push_arg(out_argv, "stream-json");
        push_arg(out_argv, "--verbose");
        push_arg(out_argv, "--include-partial-messages");
        push_arg(out_argv, "--permission-prompt-tool");
        push_arg(out_argv, "stdio");
        push_arg(out_argv, "--permission-mode");
        if plan_mode {
            push_arg(out_argv, "plan");
        } else if access_mode == kcode_model::ACCESS_FULL {
            push_arg(out_argv, "bypassPermissions");
        } else if access_mode == kcode_model::ACCESS_AUTO_EDIT || access_mode == kcode_model::ACCESS_AUTO {
            push_arg(out_argv, "acceptEdits");
        } else {
            push_arg(out_argv, "default");
        }
        if kcode_model::valid_effort(effort) && effort != kcode_model::EFFORT_MEDIUM {
            push_arg(out_argv, "--effort");
            push_arg(out_argv, kcode_model::effort_cli_name(effort));
        }
        if model.len > 0 {
            push_arg(out_argv, "--model");
            push_arg(out_argv, model);
        }
        if resume_id.len > 0 {
            push_arg(out_argv, "--resume");
            push_arg(out_argv, resume_id);
        }
        if mcp_config_path.len > 0 {
            push_arg(out_argv, "--mcp-config");
            push_arg(out_argv, mcp_config_path);
            if strict_mcp { push_arg(out_argv, "--strict-mcp-config"); }
        }
        if k_first {
            push_arg(out_argv, "--append-system-prompt");
            push_arg(out_argv, kcode_model::k_first_system_prompt());
        }
        out_argv.push(0);
        return true;
    }

    if harness == kcode_model::HARNESS_CODEX {
        if !env_info.harnesses[1].available || env_info.harnesses[1].executable.len == 0 {
            out_err.append("Codex CLI (`codex`) not found in PATH");
            return false;
        }
        push_arg(out_argv, env_info.harnesses[1].executable[..]);
        push_arg(out_argv, "exec");
        if resume_id.len > 0 {
            push_arg(out_argv, "resume");
        }
        push_arg(out_argv, "--json");
        push_arg(out_argv, "--skip-git-repo-check");
        if resume_id.len == 0 && cwd_path.len > 0 {
            push_arg(out_argv, "--cd");
            push_arg(out_argv, cwd_path);
        }
        if plan_mode {
            if resume_id.len == 0 {
                push_arg(out_argv, "--sandbox");
                push_arg(out_argv, "read-only");
            }
        } else if access_mode == kcode_model::ACCESS_FULL {
            push_arg(out_argv, "--dangerously-bypass-approvals-and-sandbox");
        } else if access_mode == kcode_model::ACCESS_AUTO_EDIT || access_mode == kcode_model::ACCESS_AUTO {
            if resume_id.len == 0 {
                push_arg(out_argv, "--sandbox");
                push_arg(out_argv, "workspace-write");
            }
            push_arg(out_argv, "--approvals-reviewer");
            push_arg(out_argv, "auto-review");
        } else if resume_id.len == 0 {
            push_arg(out_argv, "--sandbox");
            push_arg(out_argv, "read-only");
        }
        if kcode_model::valid_effort(effort) && effort != kcode_model::EFFORT_MEDIUM {
            push_arg(out_argv, "--effort");
            push_arg(out_argv, if effort == kcode_model::EFFORT_MAX { "high" } else { kcode_model::effort_cli_name(effort) });
        }
        if model.len > 0 {
            push_arg(out_argv, "--model");
            push_arg(out_argv, model);
        }
        if resume_id.len > 0 {
            push_arg(out_argv, resume_id);
        }
        push_arg(out_argv, prompt);
        out_argv.push(0);
        return true;
    }

    if harness == kcode_model::HARNESS_OPENCODE {
        if !env_info.harnesses[2].available || env_info.harnesses[2].executable.len == 0 {
            out_err.append("OpenCode CLI (`opencode`) not found in PATH");
            return false;
        }
        push_arg(out_argv, env_info.harnesses[2].executable[..]);
        push_arg(out_argv, "run");
        push_arg(out_argv, "--format");
        push_arg(out_argv, "json");
        if model.len > 0 {
            push_arg(out_argv, "--model");
            push_arg(out_argv, model);
        }
        push_arg(out_argv, prompt);
        out_argv.push(0);
        return true;
    }

    if harness == kcode_model::HARNESS_CURSOR {
        if !env_info.harnesses[4].available || env_info.harnesses[4].executable.len == 0 {
            out_err.append("Cursor Agent CLI (`cursor-agent`) not found in PATH");
            return false;
        }
        push_arg(out_argv, env_info.harnesses[4].executable[..]);
        push_arg(out_argv, "-p");
        push_arg(out_argv, "--output-format");
        push_arg(out_argv, "stream-json");
        if model.len > 0 {
            push_arg(out_argv, "--model");
            push_arg(out_argv, model);
        }
        push_arg(out_argv, prompt);
        out_argv.push(0);
        return true;
    }

    if harness == kcode_model::HARNESS_DEVIN {
        if !env_info.harnesses[5].available || env_info.harnesses[5].executable.len == 0 {
            out_err.append("Devin CLI (`devin`) not found in PATH");
            return false;
        }
        push_arg(out_argv, env_info.harnesses[5].executable[..]);
        push_arg(out_argv, "-p");
        if model.len > 0 {
            push_arg(out_argv, "--model");
            push_arg(out_argv, model);
        }
        push_arg(out_argv, prompt);
        out_argv.push(0);
        return true;
    }

    if harness == kcode_model::HARNESS_HERMES {
        if !env_info.harnesses[6].available || env_info.harnesses[6].executable.len == 0 {
            out_err.append("Hermes CLI (`hermes`) not found in PATH");
            return false;
        }
        push_arg(out_argv, env_info.harnesses[6].executable[..]);
        push_arg(out_argv, "-q");
        push_arg(out_argv, prompt);
        out_argv.push(0);
        return true;
    }

    if harness == kcode_model::HARNESS_PI {
        if !env_info.harnesses[7].available || env_info.harnesses[7].executable.len == 0 {
            out_err.append("Pi CLI (`pi`) not found in PATH");
            return false;
        }
        push_arg(out_argv, env_info.harnesses[7].executable[..]);
        push_arg(out_argv, "-p");
        if model.len > 0 {
            push_arg(out_argv, "--model");
            push_arg(out_argv, model);
        }
        push_arg(out_argv, prompt);
        out_argv.push(0);
        return true;
    }

    // Custom CLI runner
    var exe: u8[>..] = [];
    if custom_exec.len > 0 {
        if !find_executable(custom_exec, exe) {
            out_err.append(str("Custom executable not found: ", custom_exec));
            return false;
        }
    } else if env_info.harnesses[3].executable.len > 0 {
        exe.append(env_info.harnesses[3].executable[..]);
    } else {
        out_err.append("Configure a custom executable path first");
        return false;
    }
    push_arg(out_argv, exe[..]);
    push_split_args(out_argv, custom_args);
    push_arg(out_argv, prompt);
    out_argv.push(0);
    return true;
}

fn drain_bounded_line(buf: u8[..65536]&, out_line: u8[>..]&) -> bool {
    out_line.clear();
    let nl = find(buf[..], "\n");
    if nl < 0 { return false; }
    var line_end = nl;
    if line_end > 0 && buf[line_end - 1] == '\r' { line_end -= 1; }
    if line_end > 0 { out_line.append(buf[..line_end]); }
    let consume = nl + 1;
    let rem = buf.len - consume;
    if rem > 0 {
        var rest: u8[>..] = [];
        rest.append(buf[consume..]);
        buf.clear();
        let take = kcode_model::utf8_prefix(rest[..], 65536);
        if take > 0 { buf.append(rest[..take]); }
    } else {
        buf.clear();
    }
    return true;
}

fn append_line_buf(buf: u8[..65536]&, chunk: const u8[:]) {
    let room = 65536 - buf.len;
    if room <= 0 || chunk.len == 0 { return; }
    let take = if chunk.len > room { room } else { chunk.len };
    buf.append(chunk[..take]);
}

fn start_agent(
    proc:            AgentProcess&,
    env_info:        const ToolEnv&,
    session_id:      const u8[:],
    harness:         i32,
    cwd_path:        const u8[:],
    prompt:          const u8[:],
    model:           const u8[:],
    access_mode:     i32,
    effort:          i32,
    k_first:         bool,
    resume_id:       const u8[:],
    mcp_config_path: const u8[:],
    strict_mcp:      bool,
    custom_exec:     const u8[:],
    custom_args:     const u8[:],
    now_ms:          i64,
    err_out:         u8[>..]&,
    plan_mode:       bool = false,
) -> bool {
    if proc.active {
        err_out.clear();
        err_out.append("Agent slot already active");
        return false;
    }
    var argv: u8[>..] = [];
    if !build_agent_argv(env_info, harness, cwd_path, prompt, model, access_mode, effort, k_first, resume_id, mcp_config_path, strict_mcp, custom_exec, custom_args, argv, err_out, plan_mode) {
        return false;
    }

    if harness == kcode_model::HARNESS_CLAUDE {
        var bidi = kcode_pty::BidiProcess { .. };
        if !kcode_pty::spawn_bidi(argv[..], cwd_path, bidi) {
            err_out.clear();
            err_out.append("Failed to spawn bidirectional Claude process");
            return false;
        }
        var line: u8[>..] = [];
        kcode_model::build_claude_user_line(prompt, str("turn-", now_ms), 0, line);
        if !kcode_pty::bidi_write_stdin(bidi, line[..]) {
            let _ = kcode_pty::bidi_stop(bidi);
            err_out.clear();
            err_out.append("Failed to write prompt to Claude stdin");
            return false;
        }
        proc = AgentProcess {
            active:     true,
            use_bidi:   true,
            pid:        bidi.pid,
            bidi:       bidi,
            harness:    harness,
            started_ms: now_ms,
            ..
        };
        kcode_model::copy64(proc.session_id, session_id);
        return true;
    }

    let pid = rt_proc_spawn_ex(argv[..], cwd_path, "", true, "", true, true);
    if pid < 0 {
        err_out.clear();
        err_out.append("Failed to spawn agent process");
        return false;
    }
    proc = AgentProcess {
        active:     true,
        use_bidi:   false,
        pid:        pid,
        harness:    harness,
        started_ms: now_ms,
        ..
    };
    kcode_model::copy64(proc.session_id, session_id);
    return true;
}

fn steer_agent(proc: AgentProcess&, prompt: const u8[:], uuid: const u8[:]) -> bool {
    if !proc.active || !proc.use_bidi || !proc.bidi.alive { return false; }
    var line: u8[>..] = [];
    kcode_model::build_claude_user_line(prompt, uuid, if proc.tool_active { 2 } else { 1 }, line);
    return kcode_pty::bidi_write_stdin(proc.bidi, line[..]);
}

fn respond_agent_approval(proc: AgentProcess&, request_id: const u8[:], allow: bool, raw_input_json: const u8[:]) -> bool {
    if !proc.active || !proc.use_bidi || !proc.bidi.alive { return false; }
    var line: u8[>..] = [];
    if allow {
        kcode_model::build_claude_control_allow_line(request_id, raw_input_json, line);
    } else {
        kcode_model::build_claude_control_deny_line(request_id, "Denied by user in KChat KCode", line);
    }
    return kcode_pty::bidi_write_stdin(proc.bidi, line[..]);
}

fn parse_agent_line(harness: i32, line: const u8[:], out: kcode_model::StreamEvent&) -> bool {
    if harness == kcode_model::HARNESS_CLAUDE {
        if kcode_model::parse_claude_line(line, out) { return true; }
        return false;
    }
    if harness == kcode_model::HARNESS_CODEX {
        if kcode_model::parse_codex_line(line, out) { return true; }
        return false;
    }
    if line.len > 0 && line[0] == '{' {
        if kcode_model::parse_claude_line(line, out) { return true; }
        if kcode_model::parse_codex_line(line, out) { return true; }
    }
    if line.len > 0 {
        out = kcode_model::StreamEvent { kind: kcode_model::EVT_TEXT_DELTA, .. };
        var ln: u8[>..] = [];
        ln.append(line);
        ln.push('\n');
        kcode_model::copy8192(out.text, ln[..]);
        return true;
    }
    return false;
}

// Polls active agent process non-blockingly. Returns (any_activity, finished, exit_code).
fn poll_agent(
    proc:       AgentProcess&,
    out_events: kcode_model::StreamEvent[>..]&,
    out_stderr: u8[>..]&,
) -> bool, bool, i32 {
    out_events.clear();
    out_stderr.clear();
    if !proc.active { return false, false, 0; }

    var activity = false;
    var exited = false;
    var exit_code: i32 = 0;

    if proc.use_bidi {
        var so: u8[>..] = [];
        let act, done, code = kcode_pty::bidi_poll(proc.bidi, so, out_stderr);
        activity = act;
        exited = done;
        exit_code = code;
        if so.len > 0 { append_line_buf(proc.line_buf, so[..]); }
    } else {
        if proc.pid < 0 { proc.active = false; return false, true, -1; }
        let poll_st = rt_proc_poll(proc.pid, 0);
        exited = poll_st >= 0 && (poll_st & 4) != 0;
        var chunk: u8[>..] = [];
        for _ in 4 {
            let n = rt_proc_read_out(proc.pid, chunk, 32768);
            if n <= 0 { break; }
            activity = true;
            append_line_buf(proc.line_buf, chunk[..n]);
            chunk.clear();
        }
        chunk.clear();
        let ne = rt_proc_read_err(proc.pid, chunk, 16384);
        if ne > 0 {
            activity = true;
            out_stderr.append(chunk[..ne]);
        }
    }

    var line: u8[>..] = [];
    var saw_result = false;
    while drain_bounded_line(proc.line_buf, line) {
        var ev = kcode_model::StreamEvent { .. };
        if parse_agent_line(proc.harness, line[..], ev) {
            if ev.kind == kcode_model::EVT_TOOL_START { proc.tool_active = true; }
            else if ev.kind == kcode_model::EVT_TOOL_DONE { proc.tool_active = false; }
            else if ev.kind == kcode_model::EVT_TURN_RESULT { saw_result = true; proc.tool_active = false; }
            out_events.push(ev);
        }
    }

    // In bidirectional Claude stream-json mode, close stdin once `result` arrives so the process exits cleanly.
    if proc.use_bidi && saw_result && !exited {
        kcode_pty::bidi_close_stdin(proc.bidi);
    }

    if exited {
        if proc.line_buf.len > 0 {
            var ev = kcode_model::StreamEvent { .. };
            if parse_agent_line(proc.harness, proc.line_buf[..], ev) {
                out_events.push(ev);
            }
            proc.line_buf.clear();
        }
        if !proc.use_bidi && proc.pid >= 0 {
            exit_code = rt_proc_wait(proc.pid);
            rt_proc_close(proc.pid);
        }
        proc.pid = -1;
        proc.active = false;
        return true, true, exit_code;
    }
    return activity || out_events.len > 0, false, 0;
}

fn stop_agent(proc: AgentProcess&) -> bool {
    if !proc.active { return false; }
    if proc.use_bidi {
        var intr: u8[>..] = [];
        kcode_model::build_claude_interrupt_line("kcode-stop", intr);
        let _ = kcode_pty::bidi_write_stdin(proc.bidi, intr[..]);
        let _ = kcode_pty::bidi_stop(proc.bidi);
    } else if proc.pid >= 0 {
        let _ = rt_proc_kill(proc.pid, 15);
        let _ = rt_proc_wait(proc.pid);
        rt_proc_close(proc.pid);
    }
    proc.pid = -1;
    proc.active = false;
    proc.line_buf.clear();
    return true;
}

// ---------------------------------------------------------------------------
// Non-Blocking Streaming Shell Terminal (with persistent cwd)
// ---------------------------------------------------------------------------

fn resolve_cd_target(current_cwd: const u8[:], target_raw: const u8[:], out_dir: u8[>..]&) -> bool {
    out_dir.clear();
    let target = trim(target_raw);
    if target.len == 0 || target == "~" {
        var home: u8[>..] = [];
        if env("HOME", home) && os::is_dir(home[..]) {
            out_dir.append(home[..]);
            return true;
        }
        return false;
    }
    var candidate: u8[>..] = [];
    if target[0] == '/' {
        candidate.append(target);
    } else if target == ".." {
        var end = current_cwd.len;
        while end > 1 && current_cwd[end - 1] == '/' { end -= 1; }
        var slash: i64 = 0;
        for i in end {
            if current_cwd[i] == '/' { slash = i; }
        }
        if slash == 0 { candidate.push('/'); }
        else { candidate.append(current_cwd[..slash]); }
    } else {
        candidate.append(current_cwd);
        if candidate.len > 0 && candidate[candidate.len - 1] != '/' { candidate.push('/'); }
        candidate.append(target);
    }
    if os::is_dir(candidate[..]) {
        out_dir.append(candidate[..]);
        return true;
    }
    return false;
}

fn start_terminal_cmd(proc: StreamProcess&, command: const u8[:], cwd_path: const u8[:], out_note: u8[>..]&) -> bool {
    out_note.clear();
    if proc.pid >= 0 {
        out_note.append("A terminal command is already running");
        return false;
    }
    let cmd = trim(command);
    if cmd.len == 0 { return false; }
    // Handle built-in `cd` directly so working directory persists across commands!
    if cmd == "cd" || starts_with(cmd, "cd ") {
        let arg = if cmd.len > 3 { trim(cmd[3..]) } else { "" };
        var next_dir: u8[>..] = [];
        if resolve_cd_target(cwd_path, arg, next_dir) {
            kcode_model::copy1024(proc.cwd, next_dir[..]);
            out_note.append(str("cwd -> ", next_dir[..]));
            return true;
        }
        out_note.append(str("cd: directory not found: ", arg));
        return false;
    }
    var argv: u8[>..] = [];
    push_arg(argv, "/bin/sh");
    push_arg(argv, "-c");
    push_arg(argv, cmd);
    argv.push(0);
    let pid = rt_proc_spawn_ex(argv[..], cwd_path, "", true, "", true, true);
    if pid < 0 {
        out_note.append("Failed to spawn shell command");
        return false;
    }
    proc.pid = pid;
    proc.running = true;
    proc.exit_code = 0;
    kcode_model::copy64(proc.action, "shell");
    kcode_model::copy1024(proc.cwd, cwd_path);
    return true;
}

fn poll_stream_proc(proc: StreamProcess&, out_chunk: u8[>..]&) -> bool, bool, i32 {
    out_chunk.clear();
    if proc.pid < 0 { return false, false, 0; }
    let st = rt_proc_poll(proc.pid, 0);
    let exited = st >= 0 && (st & 4) != 0;
    var tmp: u8[>..] = [];
    for _ in 4 {
        let n = rt_proc_read_out(proc.pid, tmp, 32768);
        if n <= 0 { break; }
        out_chunk.append(tmp[..n]);
        tmp.clear();
    }
    tmp.clear();
    let ne = rt_proc_read_err(proc.pid, tmp, 16384);
    if ne > 0 { out_chunk.append(tmp[..ne]); }
    if exited {
        tmp.clear();
        let n2 = rt_proc_read_out(proc.pid, tmp, 32768);
        if n2 > 0 { out_chunk.append(tmp[..n2]); }
        tmp.clear();
        let ne2 = rt_proc_read_err(proc.pid, tmp, 16384);
        if ne2 > 0 { out_chunk.append(tmp[..ne2]); }
        let code = rt_proc_wait(proc.pid);
        rt_proc_close(proc.pid);
        proc.pid = -1;
        proc.running = false;
        proc.exit_code = code;
        return true, true, code;
    }
    return out_chunk.len > 0, false, 0;
}

fn stop_stream_proc(proc: StreamProcess&) -> bool {
    if proc.pid < 0 { return false; }
    let _ = rt_proc_kill(proc.pid, 15);
    let _ = rt_proc_wait(proc.pid);
    rt_proc_close(proc.pid);
    proc.pid = -1;
    proc.running = false;
    proc.exit_code = -15;
    return true;
}

// ---------------------------------------------------------------------------
// Real Non-Blocking K Toolchain Runner (`k check` / `k test` / `k verify` / `k build` / `k format`)
// ---------------------------------------------------------------------------

fn start_k_toolchain(
    proc:     StreamProcess&,
    env_info: const ToolEnv&,
    cwd_path: const u8[:],
    action:   const u8[:],
    entry:    const u8[:],
    err_out:  u8[>..]&,
) -> bool {
    err_out.clear();
    if proc.pid >= 0 {
        err_out.append("K toolchain command already running");
        return false;
    }
    if !env_info.k_available || env_info.k_path.len == 0 {
        err_out.append("K compiler (`k`) not found in PATH");
        return false;
    }
    let target = if entry.len > 0 { entry } else { "main.k" };
    if !kcode_model::is_safe_rel_path(target) {
        err_out.append("Invalid K entry file path");
        return false;
    }
    var argv: u8[>..] = [];
    push_arg(argv, env_info.k_path[..]);
    if action == "check" {
        push_arg(argv, "check");
        push_arg(argv, target);
    } else if action == "test" {
        push_arg(argv, "test");
    } else if action == "verify" {
        push_arg(argv, "verify");
        push_arg(argv, target);
        push_arg(argv, "--solver");
        push_arg(argv, "builtin");
        push_arg(argv, "--stats");
    } else if action == "build" {
        push_arg(argv, "build");
        push_arg(argv, target);
    } else if action == "format" {
        push_arg(argv, "format");
        push_arg(argv, "--check");
        push_arg(argv, target);
    } else {
        err_out.append("Unknown K toolchain action");
        return false;
    }
    argv.push(0);
    let pid = rt_proc_spawn_ex(argv[..], cwd_path, "", true, "", true, true);
    if pid < 0 {
        err_out.append("Failed to spawn K compiler");
        return false;
    }
    proc.pid = pid;
    proc.running = true;
    proc.exit_code = 0;
    kcode_model::copy64(proc.action, action);
    kcode_model::copy1024(proc.cwd, cwd_path);
    return true;
}

// ---------------------------------------------------------------------------
// Workspace Files, Search (`rg` / `grep`) & Git Operations
// ---------------------------------------------------------------------------

fn join_workspace_path(root: const u8[:], rel: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if !kcode_model::is_valid_abs_dir_path(root) { return false; }
    if rel == "." || rel.len == 0 {
        out.append(root);
        return true;
    }
    if !kcode_model::is_safe_rel_path(rel) { return false; }
    out.append(root);
    if out[out.len - 1] != '/' { out.push('/'); }
    out.append(rel);
    return true;
}

fn should_skip_entry(name: const u8[:]) -> bool {
    return name == ".git" || name == "target" || name == "node_modules" || name == ".DS_Store" || name == ".k";
}

fn bytes_gt(a: const u8[:], b: const u8[:]) -> bool {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in n {
        if a[i] != b[i] { return a[i] > b[i]; }
    }
    return a.len > b.len;
}

fn list_directory(root: const u8[:], rel_dir: const u8[:], out: kcode_model::FileEntry[>..]&) -> bool {
    out.clear();
    var abs: u8[>..] = [];
    if !join_workspace_path(root, rel_dir, abs) || !os::is_dir(abs[..]) { return false; }
    var raw: u8[>..] = [];
    if !os::list_dir(abs[..], raw) { return false; }

    var dirs:  kcode_model::FileEntry[>..] = [];
    var files: kcode_model::FileEntry[>..] = [];
    var pos:   i64                         = 0;
    while pos < raw.len && (dirs.len + files.len) < 200 {
        var end = pos;
        while end < raw.len && raw[end] != '\n' { end += 1; }
        let name = trim(raw[pos..end]);
        pos = end + 1;
        if name.len == 0 || should_skip_entry(name) { continue; }
        var item = kcode_model::FileEntry { .. };
        kcode_model::copy256(item.name, name);
        var rel_buf: u8[>..] = [];
        if rel_dir.len > 0 && rel_dir != "." {
            rel_buf.append(rel_dir);
            if rel_buf[rel_buf.len - 1] != '/' { rel_buf.push('/'); }
        }
        rel_buf.append(name);
        kcode_model::copy1024(item.rel, rel_buf[..]);
        var full: u8[>..] = [];
        full.append(abs[..]);
        if full[full.len - 1] != '/' { full.push('/'); }
        full.append(name);
        item.is_dir = os::is_dir(full[..]);
        if item.is_dir { dirs.push(item); } else { files.push(item); }
    }
    // Simple insertion sort by name (directories first, then files)
    for i in 1..dirs.len {
        let cur = dirs[i];
        var j = i - 1;
        while j >= 0 && bytes_gt(dirs[j].name[..], cur.name[..]) {
            dirs[j + 1] = dirs[j];
            j -= 1;
        }
        dirs[j + 1] = cur;
    }
    for i in 1..files.len {
        let cur = files[i];
        var j = i - 1;
        while j >= 0 && bytes_gt(files[j].name[..], cur.name[..]) {
            files[j + 1] = files[j];
            j -= 1;
        }
        files[j + 1] = cur;
    }
    for d in dirs { out.push(d); }
    for f in files { out.push(f); }
    return true;
}

fn read_workspace_file(root: const u8[:], rel: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var abs: u8[>..] = [];
    if !join_workspace_path(root, rel, abs) || os::is_dir(abs[..]) { return false; }
    var raw: u8[>..] = [];
    if !os::read_file(abs[..], raw) { return false; }
    let take = if raw.len > 131072 { 131072 } else { raw.len };
    out.append(raw[..take]);
    return true;
}

fn write_workspace_file(root: const u8[:], rel: const u8[:], content: const u8[:]) -> bool {
    var abs: u8[>..] = [];
    if !join_workspace_path(root, rel, abs) { return false; }
    return os::write_file_atomic(abs[..], content);
}

fn search_workspace(env_info: const ToolEnv&, root: const u8[:], query: const u8[:],
                    out_hits: kcode_model::SearchHit[>..]&) -> bool {
    out_hits.clear();
    let q = trim(query);
    if q.len == 0 || q.len > 256 || find(q, "\0") >= 0 || find(q, "\n") >= 0 { return false; }
    var argv: u8[>..] = [];
    if env_info.rg_path.len > 0 {
        push_arg(argv, env_info.rg_path[..]);
        push_arg(argv, "--no-heading");
        push_arg(argv, "--line-number");
        push_arg(argv, "--color");
        push_arg(argv, "never");
        push_arg(argv, "--max-count");
        push_arg(argv, "5");
        push_arg(argv, "--max-filesize");
        push_arg(argv, "256K");
        push_arg(argv, "--fixed-strings");
        push_arg(argv, "--");
        push_arg(argv, q);
        push_arg(argv, ".");
    } else {
        push_arg(argv, "/usr/bin/grep");
        push_arg(argv, "-R");
        push_arg(argv, "-n");
        push_arg(argv, "-I");
        push_arg(argv, "-F");
        push_arg(argv, "--exclude-dir=.git");
        push_arg(argv, "--exclude-dir=target");
        push_arg(argv, "--exclude-dir=build");
        push_arg(argv, "--");
        push_arg(argv, q);
        push_arg(argv, ".");
    }
    argv.push(0);
    var stdout: u8[>..] = [];
    var stderr: u8[>..] = [];
    let _, code = run_capture(argv[..], root, 131072, 250, stdout, stderr);
    if stdout.len > 0 {
        kcode_model::parse_search_hits(stdout[..], out_hits);
    }
    return code == 0 || code == 1;
}

fn git_refresh(env_info: const ToolEnv&, root: const u8[:],
               out_is_git: bool&, out_branch: u8[..128]&, out_changes: kcode_model::GitChange[>..]&) -> bool {
    out_is_git = false;
    out_branch.clear();
    out_changes.clear();
    let git = if env_info.git_path.len > 0 { env_info.git_path[..] } else { "/usr/bin/git" };

    var argv_br: u8[>..] = [];
    push_arg(argv_br, git);
    push_arg(argv_br, "--no-optional-locks");
    push_arg(argv_br, "rev-parse");
    push_arg(argv_br, "--abbrev-ref");
    push_arg(argv_br, "HEAD");
    argv_br.push(0);
    var out_b: u8[>..] = [];
    var err_b: u8[>..] = [];
    let ok_b, _ = run_capture(argv_br[..], root, 512, 150, out_b, err_b);
    if !ok_b { return false; }
    out_is_git = true;
    kcode_model::copy128(out_branch, trim(out_b[..]));

    var argv_st: u8[>..] = [];
    push_arg(argv_st, git);
    push_arg(argv_st, "--no-optional-locks");
    push_arg(argv_st, "status");
    push_arg(argv_st, "--porcelain=v1");
    push_arg(argv_st, "--untracked-files=normal");
    argv_st.push(0);
    var out_s: u8[>..] = [];
    var err_s: u8[>..] = [];
    let ok_s, _ = run_capture(argv_st[..], root, 65536, 200, out_s, err_s);
    if ok_s {
        kcode_model::parse_git_status_porcelain(out_s[..], out_changes);
    }
    return true;
}

fn git_diff(env_info: const ToolEnv&, root: const u8[:], file_path: const u8[:], untracked: bool, out_diff: u8[>..]&) -> bool {
    out_diff.clear();
    if untracked && file_path.len > 0 {
        var body: u8[>..] = [];
        if !read_workspace_file(root, file_path, body) { return false; }
        out_diff.append(str("--- /dev/null\n+++ b/", file_path, "\n@@ -0,0 +1 @@\n"));
        var pos: i64 = 0;
        var lines: i64 = 0;
        while pos < body.len && lines < 400 {
            var end = pos;
            while end < body.len && body[end] != '\n' { end += 1; }
            out_diff.push('+');
            out_diff.append(body[pos..end]);
            out_diff.push('\n');
            pos = end + 1;
            lines += 1;
        }
        return true;
    }
    let git = if env_info.git_path.len > 0 { env_info.git_path[..] } else { "/usr/bin/git" };
    var argv: u8[>..] = [];
    push_arg(argv, git);
    push_arg(argv, "--no-optional-locks");
    push_arg(argv, "diff");
    push_arg(argv, "HEAD");
    push_arg(argv, "--no-ext-diff");
    push_arg(argv, "--no-color");
    push_arg(argv, "--");
    if file_path.len > 0 { push_arg(argv, file_path); }
    argv.push(0);
    var err_b: u8[>..] = [];
    let ok, _ = run_capture(argv[..], root, 131072, 200, out_diff, err_b);
    return ok;
}

fn git_log(env_info: const ToolEnv&, root: const u8[:], query: const u8[:], out_commits: kcode_model::GitCommit[>..]&) -> bool {
    out_commits.clear();
    let git = if env_info.git_path.len > 0 { env_info.git_path[..] } else { "/usr/bin/git" };
    var argv: u8[>..] = [];
    push_arg(argv, git);
    push_arg(argv, "--no-optional-locks");
    push_arg(argv, "log");
    push_arg(argv, "--oneline");
    push_arg(argv, "-50");
    push_arg(argv, "--no-decorate");
    let q = trim(query);
    if q.len > 0 && find(q, "\0") < 0 && find(q, "\n") < 0 {
        push_arg(argv, str("--grep=", q));
    }
    push_arg(argv, "--");
    argv.push(0);
    var out_b: u8[>..] = [];
    var err_b: u8[>..] = [];
    let ok, _ = run_capture(argv[..], root, 65536, 200, out_b, err_b);
    if ok { kcode_model::parse_git_log_oneline(out_b[..], out_commits); }
    return ok;
}

fn git_show_commit(env_info: const ToolEnv&, root: const u8[:], hash: const u8[:], out_text: u8[>..]&) -> bool {
    out_text.clear();
    if hash.len == 0 || hash.len > 40 || find(hash, "\0") >= 0 { return false; }
    let git = if env_info.git_path.len > 0 { env_info.git_path[..] } else { "/usr/bin/git" };
    var argv: u8[>..] = [];
    push_arg(argv, git);
    push_arg(argv, "--no-optional-locks");
    push_arg(argv, "show");
    push_arg(argv, "--stat");
    push_arg(argv, "--patch");
    push_arg(argv, "--no-color");
    push_arg(argv, hash);
    argv.push(0);
    var err_b: u8[>..] = [];
    let ok, _ = run_capture(argv[..], root, 131072, 200, out_text, err_b);
    return ok;
}

fn git_branches_and_worktrees(env_info: const ToolEnv&, root: const u8[:], out_text: u8[>..]&) -> bool {
    out_text.clear();
    let git = if env_info.git_path.len > 0 { env_info.git_path[..] } else { "/usr/bin/git" };
    var argv_b: u8[>..] = [];
    push_arg(argv_b, git);
    push_arg(argv_b, "--no-optional-locks");
    push_arg(argv_b, "branch");
    push_arg(argv_b, "-a");
    argv_b.push(0);
    var b_out: u8[>..] = [];
    var b_err: u8[>..] = [];
    let ok_b, _ = run_capture(argv_b[..], root, 32768, 150, b_out, b_err);

    var argv_w: u8[>..] = [];
    push_arg(argv_w, git);
    push_arg(argv_w, "--no-optional-locks");
    push_arg(argv_w, "worktree");
    push_arg(argv_w, "list");
    argv_w.push(0);
    var w_out: u8[>..] = [];
    var w_err: u8[>..] = [];
    let ok_w, _ = run_capture(argv_w[..], root, 32768, 150, w_out, w_err);

    out_text.append("=== Branches ===\n");
    out_text.append(b_out[..]);
    out_text.append("\n=== Worktrees ===\n");
    out_text.append(w_out[..]);
    return ok_b || ok_w;
}

fn git_stage_file(env_info: const ToolEnv&, root: const u8[:], path: const u8[:], stage: bool) -> bool {
    if !kcode_model::is_safe_rel_path(path) { return false; }
    let git = if env_info.git_path.len > 0 { env_info.git_path[..] } else { "/usr/bin/git" };
    var argv: u8[>..] = [];
    push_arg(argv, git);
    push_arg(argv, "--no-optional-locks");
    if stage {
        push_arg(argv, "add");
        push_arg(argv, "--");
        push_arg(argv, path);
    } else {
        push_arg(argv, "restore");
        push_arg(argv, "--staged");
        push_arg(argv, "--");
        push_arg(argv, path);
    }
    argv.push(0);
    var out_b: u8[>..] = [];
    var err_b: u8[>..] = [];
    let ok, _ = run_capture(argv[..], root, 4096, 150, out_b, err_b);
    return ok;
}

fn git_commit(env_info: const ToolEnv&, root: const u8[:], message: const u8[:],
              commit_credit: bool, out_err: u8[>..]&) -> bool {
    out_err.clear();
    let msg = trim(message);
    if msg.len == 0 || msg.len > 512 {
        out_err.append("Commit message is empty or too long");
        return false;
    }
    let git = if env_info.git_path.len > 0 { env_info.git_path[..] } else { "/usr/bin/git" };
    var full_msg: u8[>..] = [];
    full_msg.append(msg);
    if commit_credit {
        full_msg.append("\n\nCo-Authored-By: KCode Agent <kcode@kense.dev>");
    }
    var argv: u8[>..] = [];
    push_arg(argv, git);
    push_arg(argv, "--no-optional-locks");
    push_arg(argv, "commit");
    push_arg(argv, "-m");
    push_arg(argv, full_msg[..]);
    argv.push(0);
    var out_b: u8[>..] = [];
    var err_b: u8[>..] = [];
    let ok, code = run_capture(argv[..], root, 16384, 150, out_b, err_b);
    if !ok || code != 0 {
        if err_b.len > 0 { out_err.append(err_b[..]); }
        else if out_b.len > 0 { out_err.append(out_b[..]); }
        else { out_err.append("git commit failed (stage changes first)"); }
        return false;
    }
    return true;
}

fn git_worktree_list(env_info: const ToolEnv&, root: const u8[:], out: kcode_model::WorktreeItem[>..]&) -> bool {
    out.clear();
    let git = if env_info.git_path.len > 0 { env_info.git_path[..] } else { "/usr/bin/git" };
    var argv: u8[>..] = [];
    push_arg(argv, git);
    push_arg(argv, "--no-optional-locks");
    push_arg(argv, "worktree");
    push_arg(argv, "list");
    push_arg(argv, "--porcelain");
    argv.push(0);
    var out_b: u8[>..] = [];
    var err_b: u8[>..] = [];
    let ok, _ = run_capture(argv[..], root, 32768, 150, out_b, err_b);
    if ok { kcode_model::parse_git_worktree_porcelain(out_b[..], out); }
    return ok;
}

fn git_worktree_add(env_info: const ToolEnv&, root: const u8[:], branch: const u8[:],
                    custom_base_dir: const u8[:], out_path: u8[>..]&, out_err: u8[>..]&) -> bool {
    out_path.clear();
    out_err.clear();
    let br = trim(branch);
    if !kcode_model::is_safe_branch_name(br) {
        out_err.append("Invalid branch name");
        return false;
    }
    var wt_base: u8[>..] = [];
    let cdir = trim(custom_base_dir);
    if cdir.len > 0 && kcode_model::is_valid_abs_dir_path(cdir) {
        wt_base.append(cdir);
    } else {
        var home: u8[>..] = [];
        if !env("HOME", home) || home.len == 0 {
            out_err.append("HOME not set");
            return false;
        }
        wt_base.append(str(home[..], "/.kcode/worktrees"));
    }
    let _ = make_dir_all(wt_base[..]);
    var safe_dir: u8[>..] = [];
    for b in br {
        safe_dir.push(if b == '/' { '-' } else { b });
    }
    out_path.append(wt_base[..]);
    if out_path.len > 0 && out_path[out_path.len - 1] != '/' { out_path.push('/'); }
    out_path.append(safe_dir[..]);

    let git = if env_info.git_path.len > 0 { env_info.git_path[..] } else { "/usr/bin/git" };
    var argv: u8[>..] = [];
    push_arg(argv, git);
    push_arg(argv, "--no-optional-locks");
    push_arg(argv, "worktree");
    push_arg(argv, "add");
    push_arg(argv, "-b");
    push_arg(argv, br);
    push_arg(argv, out_path[..]);
    argv.push(0);
    var out_b: u8[>..] = [];
    let ok, _ = run_capture(argv[..], root, 8192, 200, out_b, out_err);
    if ok { return true; }
    // If branch already exists, attach without -b
    argv.clear();
    push_arg(argv, git);
    push_arg(argv, "--no-optional-locks");
    push_arg(argv, "worktree");
    push_arg(argv, "add");
    push_arg(argv, out_path[..]);
    push_arg(argv, br);
    argv.push(0);
    out_b.clear();
    out_err.clear();
    let ok2, _ = run_capture(argv[..], root, 8192, 200, out_b, out_err);
    return ok2;
}

fn git_worktree_remove(env_info: const ToolEnv&, root: const u8[:], wt_path: const u8[:], out_err: u8[>..]&) -> bool {
    out_err.clear();
    if !kcode_model::is_valid_abs_dir_path(wt_path) {
        out_err.append("Invalid worktree path");
        return false;
    }
    let git = if env_info.git_path.len > 0 { env_info.git_path[..] } else { "/usr/bin/git" };
    var argv: u8[>..] = [];
    push_arg(argv, git);
    push_arg(argv, "--no-optional-locks");
    push_arg(argv, "worktree");
    push_arg(argv, "remove");
    push_arg(argv, wt_path);
    argv.push(0);
    var out_b: u8[>..] = [];
    let ok, _ = run_capture(argv[..], root, 4096, 150, out_b, out_err);
    return ok;
}

// ---------------------------------------------------------------------------
// Real GitHub Pull Requests Panel Adapter (`gh pr list` / `gh pr view` / `diff`)
// ---------------------------------------------------------------------------

fn gh_pr_list(env_info: const ToolEnv&, root: const u8[:], out_prs: kcode_model::PullRequestItem[>..]&, out_err: u8[>..]&) -> bool {
    out_prs.clear();
    out_err.clear();
    if env_info.gh_path.len == 0 {
        out_err.append("GitHub CLI (`gh`) not found in PATH");
        return false;
    }
    var argv: u8[>..] = [];
    push_arg(argv, env_info.gh_path[..]);
    push_arg(argv, "pr");
    push_arg(argv, "list");
    push_arg(argv, "--json");
    push_arg(argv, "number,title,state,headRefName,author");
    push_arg(argv, "--limit");
    push_arg(argv, "20");
    argv.push(0);
    var out_b: u8[>..] = [];
    let ok, _ = run_capture(argv[..], root, 65536, 300, out_b, out_err);
    if !ok {
        if out_err.len == 0 { out_err.append("No GitHub pull requests (or repository not linked to GitHub)"); }
        return false;
    }
    kcode_model::parse_gh_pr_list_json(out_b[..], out_prs);
    return true;
}

fn gh_pr_view(env_info: const ToolEnv&, root: const u8[:], number: i64, out_text: u8[>..]&) -> bool {
    out_text.clear();
    if env_info.gh_path.len == 0 || number <= 0 { return false; }
    let num_s = str(number);
    var argv: u8[>..] = [];
    push_arg(argv, env_info.gh_path[..]);
    push_arg(argv, "pr");
    push_arg(argv, "view");
    push_arg(argv, num_s);
    argv.push(0);
    var view_out: u8[>..] = [];
    var err_out: u8[>..] = [];
    let ok1, _ = run_capture(argv[..], root, 32768, 300, view_out, err_out);
    if view_out.len > 0 { out_text.append(view_out[..]); }

    argv.clear();
    push_arg(argv, env_info.gh_path[..]);
    push_arg(argv, "pr");
    push_arg(argv, "diff");
    push_arg(argv, num_s);
    argv.push(0);
    var diff_out: u8[>..] = [];
    err_out.clear();
    let ok2, _ = run_capture(argv[..], root, 49152, 300, diff_out, err_out);
    if diff_out.len > 0 {
        if out_text.len > 0 { out_text.append("\n--- PR Diff ---\n"); }
        out_text.append(diff_out[..]);
    }
    return ok1 || ok2;
}

// ---------------------------------------------------------------------------
// Atomic Local State Persistence
// ---------------------------------------------------------------------------

fn default_state_path(out: u8[>..]&) -> bool {
    out.clear();
    var home: u8[>..] = [];
    if !env("HOME", home) || home.len == 0 { return false; }
    let dir = str(home[..], "/.kcode");
    if !os::is_dir(dir) { let _ = make_dir_all(dir); }
    out.append(dir);
    out.append("/kchat-workbench.json");
    return true;
}

fn save_state_file(path: const u8[:], payload: const u8[:]) -> bool {
    if path.len == 0 { return false; }
    return os::write_file_atomic(path, payload);
}

fn default_mcp_config_path(out: u8[>..]&) -> bool {
    out.clear();
    var home: u8[>..] = [];
    if !env("HOME", home) || home.len == 0 { return false; }
    let dir = str(home[..], "/.kcode");
    if !os::is_dir(dir) { let _ = make_dir_all(dir); }
    out.append(dir);
    out.append("/kchat-mcp-config.json");
    return true;
}

fn materialize_claude_mcp_config(servers: const kcode_model::McpServerConfig[:], out_path: u8[>..]&) -> bool {
    out_path.clear();
    var payload: u8[>..] = [];
    let count = kcode_model::encode_claude_mcp_config_json(servers, payload);
    if count <= 0 { return false; }
    if !default_mcp_config_path(out_path) { return false; }
    return os::write_file_atomic(out_path[..], payload[..]);
}

fn load_state_file(path: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if path.len == 0 || !os::file_exists(path) { return false; }
    return os::read_file(path, out);
}
