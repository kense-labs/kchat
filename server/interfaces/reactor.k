// Self-contained pure-K HTTP/1.1 + WS-detach + tick reactor loop built directly on kboot_http.

namespace reactor;

import std;
import os;
import kboot_ddd;
import kboot_http;

fn compact_partial(p_fds: const i64[256]&, p_off: i64[256]&, p_len: const i64[256]&, p_arena: u8[>..]&) {
    var comp: u8[>..] = [];
    for s in 256 {
        if p_fds[s] > 0 && p_len[s] > 0 {
            let noff = comp.len;
            comp.append(p_arena[p_off[s]..p_off[s] + p_len[s]]);
            p_off[s] = noff;
        }
    }
    p_arena.clear();
    p_arena.append(comp[..]);
}

fn serve<OnStep>(host: const u8[:], port: i32, tick_interval_ms: i32) -> i32 {
    let rh = kboot_http::reactor_open_raw(host, port, 0);
    if rh == 0 {
        write_stderr(str("fatal: failed binding reactor on ", host, ":", port, "\n"));
        return 1;
    }
    defer kboot_http::reactor_close(rh);

    let scfg = kboot_http::ServerConfig {
        host: kboot_ddd::clip(host, 63),
        port: port,
        max_body_bytes: 52428800,
        keepalive_enabled: true,
        keepalive_max_requests: 0,
        keepalive_timeout_ms: 60000,
        ..
    };
    var drain_scfg = scfg;
    drain_scfg.keepalive_enabled = false;

    kboot_http::reactor_set_keepalive_timeout(rh, scfg.keepalive_timeout_ms);
    kboot_http::reactor_set_read_timeout(rh, scfg.read_timeout_ms);

    // Partial request buffering must hold a complete maximum-size upload while
    // the HTTP parser waits for the next socket read.
    let p_arena_cap: i64 = 52428800;
    var last_tick = kboot_ddd::now_ms();
    let wait_ms: i32 = if tick_interval_ms > 0 && tick_interval_ms < 100 { tick_interval_ms } else { 100 };

    var req = kboot_http::Request { .. };
    var resp = kboot_http::Response { .. };
    var read_buf: u8[>..] = [];
    var wire_buf: u8[>..] = [];
    var ready_fds: i64[128] = [0; 128];
    var ev_fds: i64[128] = [0; 128];

    var p_fds: i64[256] = [-1; 256];
    var p_off: i64[256] = [0; 256];
    var p_len: i64[256] = [0; 256];
    var p_more: bool[256] = [false; 256];
    var p_sent_100: bool[256] = [false; 256];
    var p_arena: u8[>..] = [];
    var p_active: i32 = 0;
    var p_live_bytes: i64 = 0;

    var draining = false;
    var drain_deadline: i64 = 0;

    loop {
        if !draining && is_cancelled() {
            draining = true;
            kboot_http::reactor_stop_accept(rh);
            drain_deadline = kboot_ddd::now_ms() + 2000;
        }
        if draining {
            if kboot_http::reactor_active_conns(rh) <= 0 || kboot_ddd::now_ms() >= drain_deadline {
                break;
            }
        }

        var has_more = false;
        if p_active > 0 {
            for s in 256 {
                if p_fds[s] > 0 && p_more[s] { has_more = true; break; }
            }
        }
        let poll_ms: i32 = if has_more { 0 } else if draining { 50 } else { wait_ms };
        var nready = kboot_http::reactor_wait_raw(rh, poll_ms, ready_fds, 128);

        loop {
            let nev = kboot_http::reactor_take_evicted(rh, ev_fds);
            if nev <= 0 { break; }
            if p_active > 0 {
                for ei in nev {
                    let efd = ev_fds[ei];
                    for s in 256 {
                        if p_fds[s] == efd {
                            p_fds[s] = -1;
                            p_live_bytes -= p_len[s];
                            p_len[s] = 0;
                            p_more[s] = false;
                            p_sent_100[s] = false;
                            p_active -= 1;
                            break;
                        }
                    }
                }
            }
        }

        if has_more && nready < 128 {
            for s in 256 {
                if p_fds[s] > 0 && p_more[s] && nready < 128 {
                    let mfd = p_fds[s];
                    var dup = false;
                    for ri in nready {
                        if ready_fds[ri] == mfd { dup = true; break; }
                    }
                    if !dup {
                        ready_fds[nready] = mfd;
                        nready += 1;
                    }
                }
            }
        }

        for ri in nready {
            let fd = ready_fds[ri];
            if fd <= 0 { continue; }
            read_buf.clear();
            wire_buf.clear();

            var sent_100 = false;
            if p_active > 0 {
                for s in 256 {
                    if p_fds[s] == fd {
                        read_buf.append(p_arena[p_off[s]..p_off[s] + p_len[s]]);
                        sent_100 = p_sent_100[s];
                        p_fds[s] = -1;
                        p_live_bytes -= p_len[s];
                        p_len[s] = 0;
                        p_more[s] = false;
                        p_sent_100[s] = false;
                        p_active -= 1;
                        if p_active == 0 {
                            p_arena.clear();
                            p_live_bytes = 0;
                        }
                        break;
                    }
                }
            }

            var alive = true;
            var parked = false;
            var streamed = false;
            var burst: i32 = 0;
            var raw_pos: i64 = 0;
            while alive && burst < 64 {
                let will_close = draining || kboot_http::reactor_peer_will_close(rh, fd, scfg.keepalive_max_requests);
                let eff_cfg = if will_close { drain_scfg } else { scfg };
                let st = kboot_http::serve_step_pipe_ex(fd, eff_cfg, read_buf, raw_pos, wire_buf, req, resp, sent_100) { rq, rs =>
                    let req_now = if tick_interval_ms > 0 { kboot_ddd::now_ms() } else { 0 };
                    OnStep(false, rq, rs, req_now);
                };
                if st == 1 {
                    burst += 1;
                    kboot_http::reactor_mark_peer_partial(rh, fd, 0);
                    if !kboot_http::reactor_inc_peer_reqs(rh, fd, scfg.keepalive_max_requests) {
                        alive = false;
                        break;
                    }
                    if raw_pos >= read_buf.len { break; }
                } else if st == 2 {
                    parked = true;
                    kboot_http::reactor_mark_peer_partial(rh, fd, 1);
                    break;
                } else if st == 3 {
                    streamed = true;
                    break;
                } else {
                    alive = false;
                    break;
                }
            }

            if wire_buf.len > 0 {
                if !streamed {
                    if kboot_http::fast_send(fd, wire_buf[..]) == 0 { alive = false; }
                }
                wire_buf.clear();
            }

            if streamed {
                kboot_http::reactor_detach_peer(rh, fd);
            } else if !alive {
                kboot_http::reactor_close_peer(rh, fd);
            } else if raw_pos < read_buf.len {
                let rem_len = read_buf.len - raw_pos;
                var placed = false;
                if p_live_bytes + rem_len <= p_arena_cap {
                    if p_arena.len + rem_len > p_arena_cap {
                        compact_partial(p_fds, p_off, p_len, p_arena);
                    }
                    for s in 256 {
                        if p_fds[s] < 0 {
                            p_fds[s] = fd;
                            p_off[s] = p_arena.len;
                            p_len[s] = rem_len;
                            p_more[s] = !parked;
                            p_sent_100[s] = sent_100;
                            p_arena.append(read_buf[raw_pos..]);
                            p_active += 1;
                            p_live_bytes += rem_len;
                            placed = true;
                            break;
                        }
                    }
                }
                if !placed {
                    let _ = kboot_http::fast_send(fd,
                        "HTTP/1.1 503 Service Unavailable\r\nContent-Type: application/json\r\nContent-Length: 27\r\nConnection: close\r\n\r\n{\"error\":\"buffer_overload\"}");
                    kboot_http::reactor_close_peer(rh, fd);
                }
            }
        }

        if p_active == 0 {
            if p_arena.len > 0 { p_arena.clear(); }
            p_live_bytes = 0;
        } else if p_arena.len > 65536 && p_arena.len > p_live_bytes * 2 {
            compact_partial(p_fds, p_off, p_len, p_arena);
        }

        if !draining && tick_interval_ms > 0 {
            let now = kboot_ddd::now_ms();
            if now - last_tick >= tick_interval_ms {
                last_tick = now;
                OnStep(true, req, resp, now);
            }
        }
    }
    return 0;
}
