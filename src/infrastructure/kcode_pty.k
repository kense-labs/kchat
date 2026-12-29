// Pure-K POSIX Bidirectional Pipe & Interactive PTY Adapter (Multi-Thread Safe).
// Uses `posix_spawnp` + `posix_spawn_file_actions_*` + `openpty` directly via
// system libc FFI — zero `fork()` inside multi-threaded GUI processes and zero C files.

namespace kcode_pty;

import std;
import ffi;
import src.domain.kcode_model;

// macOS/BSD POSIX constants (verified against macOS SDK headers)
const POLLIN:             i16 = 1;
const WNOHANG:            i32 = 1;
const POSIX_SPAWN_SETSID: i16 = 0x0400;
const TIOCSWINSZ_MACOS:   u64 = 0x80087467;
const TIOCSWINSZ_LINUX:   u64 = 0x5414;

struct WinSize {
    ws_row:    u16 = 28,
    ws_col:    u16 = 100,
    ws_xpixel: u16 = 0,
    ws_ypixel: u16 = 0,
}

struct PollFd {
    fd:      i32 = -1,
    events:  i16 = 0,
    revents: i16 = 0,
}

struct PipeFds {
    r: i32 = -1,
    w: i32 = -1,
}

extern fn c_pipe(fds: PipeFds&) -> i32 = "pipe";
extern fn c_close(fd: i32) -> i32 = "close";
extern fn c_read(fd: i32, buf: u8&, count: u64) -> i64 = "read";
extern fn c_write(fd: i32, buf: const u8&, count: u64) -> i64 = "write";
extern fn c_poll(fds: PollFd&, nfds: u32, timeout_ms: i32) -> i32 = "poll";
extern fn c_waitpid(pid: i32, status: i32&, options: i32) -> i32 = "waitpid";
extern fn c_kill(pid: i32, sig: i32) -> i32 = "kill";
extern fn c_openpty(master: i32&, slave: i32&, name: u64, termp: u64, winp: WinSize&) -> i32 = "openpty";

extern fn c_fa_init(actions: u64&) -> i32 = "posix_spawn_file_actions_init";
extern fn c_fa_destroy(actions: u64&) -> i32 = "posix_spawn_file_actions_destroy";
extern fn c_fa_adddup2(actions: u64&, fd: i32, newfd: i32) -> i32 = "posix_spawn_file_actions_adddup2";
extern fn c_fa_addclose(actions: u64&, fd: i32) -> i32 = "posix_spawn_file_actions_addclose";
extern fn c_fa_addchdir_np(actions: u64&, path: const u8&) -> i32 = "posix_spawn_file_actions_addchdir_np";
extern fn c_attr_init(attr: u64&) -> i32 = "posix_spawnattr_init";
extern fn c_attr_destroy(attr: u64&) -> i32 = "posix_spawnattr_destroy";
extern fn c_attr_setflags(attr: u64&, flags: i16) -> i32 = "posix_spawnattr_setflags";
extern fn c_posix_spawnp(pid: i32&, file: const u8&, actions: const u64&, attr: const u64&,
                         argv: u64, envp: u64) -> i32 = "posix_spawnp";

extern ptr fn get_environ_ptr(fp: u64) -> u64;
extern ptr fn call_ioctl_ws(fp: u64, fd: i32, req: u64, ws: WinSize&) -> i32;

var g_libc:     u64 = 0;
var g_ioctl_fn: u64 = 0;

fn ensure_libc() -> u64 {
    if g_libc != 0 { return g_libc; }
    if is_macos_platform() {
        g_libc = ffi::dlopen("/usr/lib/libSystem.B.dylib");
    } else {
        g_libc = ffi::dlopen("libc.so.6");
    }
    return g_libc;
}

fn resolve_ioctl_fn() -> u64 {
    if g_ioctl_fn != 0 { return g_ioctl_fn; }
    let lib = ensure_libc();
    if lib == 0 { return 0; }
    if is_macos_platform() {
        g_ioctl_fn = ffi::dlsym(lib, "__ioctl");
    }
    if g_ioctl_fn == 0 {
        g_ioctl_fn = ffi::dlsym(lib, "ioctl");
    }
    return g_ioctl_fn;
}

fn current_environ() -> u64 {
    let lib = ensure_libc();
    if lib != 0 {
        if is_macos_platform() {
            let fn_ptr = ffi::dlsym(lib, "_NSGetEnviron");
            if fn_ptr != 0 {
                let env_pp = get_environ_ptr(fn_ptr);
                if env_pp != 0 { return ffi::load_u64(env_pp); }
            }
        } else {
            let env_sym = ffi::dlsym(lib, "environ");
            if env_sym != 0 { return ffi::load_u64(env_sym); }
        }
    }
    return 0;
}

fn is_macos_platform() -> bool {
    var hos: u8[>..] = [];
    if host_os(hos) && hos[..] == "linux" { return false; }
    return true;
}

fn fd_has_readable_data(fd: i32) -> bool {
    if fd < 0 { return false; }
    var pfd = PollFd { fd: fd, events: POLLIN, revents: 0 };
    let rc = c_poll(pfd, 1, 0);
    return rc > 0 && (pfd.revents & POLLIN) != 0;
}

// Builds a NUL-terminated char*[] array on the heap from a NUL-separated argv slice (ending with \0\0).
// Returns (ptr_array_addr, arg_count). Caller frees ptr_array_addr and flat_copy_addr.
fn build_c_argv(argv_nul: const u8[:]) -> u64, u64, i64 {
    if argv_nul.len < 2 { return 0, 0, 0; }
    var count: i64 = 0;
    var pos:   i64 = 0;
    while pos < argv_nul.len && argv_nul[pos] != 0 {
        count += 1;
        while pos < argv_nul.len && argv_nul[pos] != 0 { pos += 1; }
        pos += 1;
    }
    if count <= 0 || count > 128 { return 0, 0, 0; }

    let flat = ffi::alloc(argv_nul.len);
    if flat == 0 { return 0, 0, 0; }
    for i in argv_nul.len {
        ffi::store_u8(flat + (i as u64), argv_nul[i]);
    }
    let ptrs = ffi::alloc((count + 1) * 8);
    if ptrs == 0 {
        ffi::free(flat);
        return 0, 0, 0;
    }
    var idx: i64 = 0;
    pos = 0;
    while pos < argv_nul.len && argv_nul[pos] != 0 && idx < count {
        ffi::store_u64(ptrs + ((idx * 8) as u64), flat + (pos as u64));
        idx += 1;
        while pos < argv_nul.len && argv_nul[pos] != 0 { pos += 1; }
        pos += 1;
    }
    ffi::store_u64(ptrs + ((count * 8) as u64), 0);
    return ptrs, flat, count;
}

fn decode_wait_exit_code(status: i32) -> i32 {
    let sig = status & 0x7f;
    if sig == 0 { return (status >> 8) & 0xff; }
    return 128 + sig;
}

// ---------------------------------------------------------------------------
// Bidirectional Pipe Process (stdin + stdout + stderr, non-blocking)
// ---------------------------------------------------------------------------

struct BidiProcess {
    pid:       i32  = -1,
    stdin_fd:  i32  = -1,
    stdout_fd: i32  = -1,
    stderr_fd: i32  = -1,
    alive:     bool = false,
}

fn spawn_bidi(argv_nul: const u8[:], cwd_path: const u8[:], out: BidiProcess&) -> bool {
    out = BidiProcess { .. };
    let argv_ptrs, argv_flat, argc = build_c_argv(argv_nul);
    if argv_ptrs == 0 || argc <= 0 { return false; }
    defer {
        ffi::free(argv_ptrs);
        ffi::free(argv_flat);
    }

    var in_fds  = PipeFds { .. };
    var out_fds = PipeFds { .. };
    var err_fds = PipeFds { .. };
    if c_pipe(in_fds) != 0 { return false; }
    if c_pipe(out_fds) != 0 {
        let _ = c_close(in_fds.r); let _ = c_close(in_fds.w);
        return false;
    }
    if c_pipe(err_fds) != 0 {
        let _ = c_close(in_fds.r); let _ = c_close(in_fds.w);
        let _ = c_close(out_fds.r); let _ = c_close(out_fds.w);
        return false;
    }

    var actions: u64 = 0;
    var attr:    u64 = 0;
    let fa_ok = c_fa_init(actions) == 0;
    let at_ok = c_attr_init(attr) == 0;
    if !fa_ok || !at_ok {
        if fa_ok { let _ = c_fa_destroy(actions); }
        if at_ok { let _ = c_attr_destroy(attr); }
        let _ = c_close(in_fds.r); let _ = c_close(in_fds.w);
        let _ = c_close(out_fds.r); let _ = c_close(out_fds.w);
        let _ = c_close(err_fds.r); let _ = c_close(err_fds.w);
        return false;
    }
    defer {
        let _ = c_fa_destroy(actions);
        let _ = c_attr_destroy(attr);
    }

    let _ = c_fa_adddup2(actions, in_fds.r, 0);
    let _ = c_fa_adddup2(actions, out_fds.w, 1);
    let _ = c_fa_adddup2(actions, err_fds.w, 2);
    let _ = c_fa_addclose(actions, in_fds.r);
    let _ = c_fa_addclose(actions, in_fds.w);
    let _ = c_fa_addclose(actions, out_fds.r);
    let _ = c_fa_addclose(actions, out_fds.w);
    let _ = c_fa_addclose(actions, err_fds.r);
    let _ = c_fa_addclose(actions, err_fds.w);

    var c_cwd: u8[>..] = [];
    if cwd_path.len > 0 {
        c_cwd.append(cwd_path);
        c_cwd.push(0);
        let _ = c_fa_addchdir_np(actions, c_cwd[0]);
    }

    var exe_c: u8[>..] = [];
    var k: i64 = 0;
    while k < argv_nul.len && argv_nul[k] != 0 { exe_c.push(argv_nul[k]); k += 1; }
    exe_c.push(0);

    var pid: i32 = -1;
    let rc = c_posix_spawnp(pid, exe_c[0], actions, attr, argv_ptrs, current_environ());

    // Close child ends in parent unconditionally
    let _ = c_close(in_fds.r);
    let _ = c_close(out_fds.w);
    let _ = c_close(err_fds.w);

    if rc != 0 || pid <= 0 {
        let _ = c_close(in_fds.w);
        let _ = c_close(out_fds.r);
        let _ = c_close(err_fds.r);
        return false;
    }

    out.pid = pid;
    out.stdin_fd = in_fds.w;
    out.stdout_fd = out_fds.r;
    out.stderr_fd = err_fds.r;
    out.alive = true;
    return true;
}

fn bidi_write_stdin(p: BidiProcess&, data: const u8[:]) -> bool {
    if !p.alive || p.stdin_fd < 0 || data.len == 0 { return false; }
    var off: i64 = 0;
    while off < data.len {
        let rem = data.len - off;
        let n = c_write(p.stdin_fd, data[off], rem as u64);
        if n <= 0 { return false; }
        off += n;
    }
    return true;
}

fn bidi_close_stdin(p: BidiProcess&) {
    if p.stdin_fd >= 0 {
        let _ = c_close(p.stdin_fd);
        p.stdin_fd = -1;
    }
}

fn read_fd_nonblock(fd: i32, out: u8[>..]&, max_reads: i64) -> i64 {
    if fd < 0 { return 0; }
    var total: i64 = 0;
    var buf: u8[8192] = [0; 8192];
    for _ in max_reads {
        if !fd_has_readable_data(fd) { break; }
        let n = c_read(fd, buf[0], 8192);
        if n <= 0 { break; }
        out.append(buf[..n]);
        total += n;
    }
    return total;
}

fn bidi_poll(p: BidiProcess&, out_stdout: u8[>..]&, out_stderr: u8[>..]&) -> bool, bool, i32 {
    out_stdout.clear();
    out_stderr.clear();
    if !p.alive || p.pid <= 0 { return false, false, 0; }

    let n_out = read_fd_nonblock(p.stdout_fd, out_stdout, 8);
    let n_err = read_fd_nonblock(p.stderr_fd, out_stderr, 4);

    var status: i32 = 0;
    let w = c_waitpid(p.pid, status, WNOHANG);
    if w == p.pid {
        // Final drain after exit
        let _ = read_fd_nonblock(p.stdout_fd, out_stdout, 16);
        let _ = read_fd_nonblock(p.stderr_fd, out_stderr, 8);
        bidi_close_stdin(p);
        if p.stdout_fd >= 0 { let _ = c_close(p.stdout_fd); p.stdout_fd = -1; }
        if p.stderr_fd >= 0 { let _ = c_close(p.stderr_fd); p.stderr_fd = -1; }
        p.pid = -1;
        p.alive = false;
        return true, true, decode_wait_exit_code(status);
    }
    return n_out > 0 || n_err > 0, false, 0;
}

fn bidi_stop(p: BidiProcess&) -> bool {
    if !p.alive || p.pid <= 0 { return false; }
    bidi_close_stdin(p);
    let _ = c_kill(p.pid, 15);
    var status: i32 = 0;
    for _ in 25 {
        if c_waitpid(p.pid, status, WNOHANG) == p.pid { break; }
        sleep_ms(10);
    }
    if c_waitpid(p.pid, status, WNOHANG) == 0 {
        let _ = c_kill(p.pid, 9);
        let _ = c_waitpid(p.pid, status, 0);
    }
    if p.stdout_fd >= 0 { let _ = c_close(p.stdout_fd); p.stdout_fd = -1; }
    if p.stderr_fd >= 0 { let _ = c_close(p.stderr_fd); p.stderr_fd = -1; }
    p.pid = -1;
    p.alive = false;
    return true;
}

// ---------------------------------------------------------------------------
// Real Interactive POSIX PTY Shell (`openpty` + `posix_spawnp`)
// ---------------------------------------------------------------------------

struct InteractivePty {
    pid:       i32  = -1,
    master_fd: i32  = -1,
    rows:      i32  = 28,
    cols:      i32  = 100,
    alive:     bool = false,
}

fn pty_open_shell(pty: InteractivePty&, cwd_path: const u8[:], rows: i32, cols: i32) -> bool {
    if pty.alive { let _ = pty_close(pty); }
    pty = InteractivePty { .. };
    let r = kcode_model::clamp_pty_rows(rows);
    let c = kcode_model::clamp_pty_cols(cols);
    var ws = WinSize { ws_row: r as u16, ws_col: c as u16, ws_xpixel: 0, ws_ypixel: 0 };

    var master_fd: i32 = -1;
    var slave_fd:  i32 = -1;
    if c_openpty(master_fd, slave_fd, 0, 0, ws) != 0 || master_fd < 0 || slave_fd < 0 {
        return false;
    }

    var actions: u64 = 0;
    var attr:    u64 = 0;
    if c_fa_init(actions) != 0 || c_attr_init(attr) != 0 {
        let _ = c_close(master_fd);
        let _ = c_close(slave_fd);
        return false;
    }
    defer {
        let _ = c_fa_destroy(actions);
        let _ = c_attr_destroy(attr);
    }

    let _ = c_attr_setflags(attr, POSIX_SPAWN_SETSID);
    let _ = c_fa_adddup2(actions, slave_fd, 0);
    let _ = c_fa_adddup2(actions, slave_fd, 1);
    let _ = c_fa_adddup2(actions, slave_fd, 2);
    let _ = c_fa_addclose(actions, master_fd);
    let _ = c_fa_addclose(actions, slave_fd);

    var c_cwd: u8[>..] = [];
    if cwd_path.len > 0 {
        c_cwd.append(cwd_path);
        c_cwd.push(0);
        let _ = c_fa_addchdir_np(actions, c_cwd[0]);
    }

    // Use `/bin/sh -i` (or `/bin/zsh -f -i` without slow rc plugins) so PTY prompt is instant & clean
    var shell_argv: u8[>..] = [];
    shell_argv.append("/bin/sh"); shell_argv.push(0);
    shell_argv.append("-i"); shell_argv.push(0);
    shell_argv.push(0);
    let ptrs, flat, argc = build_c_argv(shell_argv[..]);
    if ptrs == 0 || argc <= 0 {
        let _ = c_close(master_fd);
        let _ = c_close(slave_fd);
        return false;
    }
    defer {
        ffi::free(ptrs);
        ffi::free(flat);
    }

    var exe_c: u8[>..] = [];
    exe_c.append("/bin/sh");
    exe_c.push(0);
    var pid: i32 = -1;
    let rc = c_posix_spawnp(pid, exe_c[0], actions, attr, ptrs, current_environ());
    let _ = c_close(slave_fd);
    if rc != 0 || pid <= 0 {
        let _ = c_close(master_fd);
        return false;
    }
    pty.pid = pid;
    pty.master_fd = master_fd;
    pty.rows = r;
    pty.cols = c;
    pty.alive = true;
    return true;
}

fn pty_write(pty: InteractivePty&, data: const u8[:]) -> bool {
    if !pty.alive || pty.master_fd < 0 || data.len == 0 { return false; }
    var off: i64 = 0;
    while off < data.len {
        let n = c_write(pty.master_fd, data[off], (data.len - off) as u64);
        if n <= 0 { return false; }
        off += n;
    }
    return true;
}

fn pty_send_ctrl_c(pty: InteractivePty&) -> bool {
    if !pty.alive || pty.pid <= 0 { return false; }
    var ctrl_c: u8[1] = [3];
    let ok = pty_write(pty, ctrl_c[..]);
    // Also deliver SIGINT to the PTY process group so foreground jobs stop even without TIOCSCTTY
    let _ = c_kill(-pty.pid, 2);
    return ok;
}

fn pty_resize(pty: InteractivePty&, rows: i32, cols: i32) -> bool {
    if !pty.alive || pty.master_fd < 0 { return false; }
    let r = kcode_model::clamp_pty_rows(rows);
    let c = kcode_model::clamp_pty_cols(cols);
    var ws = WinSize { ws_row: r as u16, ws_col: c as u16, ws_xpixel: 0, ws_ypixel: 0 };
    let fp = resolve_ioctl_fn();
    if fp == 0 { return false; }
    let req = if is_macos_platform() { TIOCSWINSZ_MACOS } else { TIOCSWINSZ_LINUX };
    if call_ioctl_ws(fp, pty.master_fd, req, ws) != 0 { return false; }
    pty.rows = r;
    pty.cols = c;
    if pty.pid > 0 { let _ = c_kill(-pty.pid, 28); } // SIGWINCH
    return true;
}

fn pty_poll(pty: InteractivePty&, out_clean: u8[>..]&) -> bool, bool, i32 {
    out_clean.clear();
    if !pty.alive || pty.master_fd < 0 || pty.pid <= 0 { return false, false, 0; }
    var raw: u8[>..] = [];
    let n = read_fd_nonblock(pty.master_fd, raw, 8);
    if n > 0 { kcode_model::sanitize_pty_keep_sgr_append(raw[..], out_clean); }

    var status: i32 = 0;
    let w = c_waitpid(pty.pid, status, WNOHANG);
    if w == pty.pid {
        raw.clear();
        let n2 = read_fd_nonblock(pty.master_fd, raw, 8);
        if n2 > 0 { kcode_model::sanitize_pty_keep_sgr_append(raw[..], out_clean); }
        let _ = c_close(pty.master_fd);
        pty.master_fd = -1;
        pty.pid = -1;
        pty.alive = false;
        return true, true, decode_wait_exit_code(status);
    }
    return n > 0, false, 0;
}

fn pty_close(pty: InteractivePty&) -> bool {
    if !pty.alive { return false; }
    if pty.pid > 0 {
        let _ = c_kill(pty.pid, 1); // SIGHUP
        let _ = c_kill(pty.pid, 15);
        var status: i32 = 0;
        for _ in 15 {
            if c_waitpid(pty.pid, status, WNOHANG) == pty.pid { break; }
            sleep_ms(10);
        }
        if c_waitpid(pty.pid, status, WNOHANG) == 0 {
            let _ = c_kill(pty.pid, 9);
            let _ = c_waitpid(pty.pid, status, 0);
        }
    }
    if pty.master_fd >= 0 { let _ = c_close(pty.master_fd); }
    pty.pid = -1;
    pty.master_fd = -1;
    pty.alive = false;
    return true;
}
