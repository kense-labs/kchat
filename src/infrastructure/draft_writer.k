// A single UI producer owns the latest complete JSON snapshot. Only the
// worker performs filesystem operations until shutdown. The byte channel
// owns its copy, so replacing latest never mutates an in-flight write.
namespace draft_writer;

import std;
import os;
import channel;
import src.infrastructure.preferences;

root struct Writer {
    dir: u8[>..] = [],
    latest: u8[>..] = [],
    requests: channel::ByteChannel = channel::ByteChannel { id: 0 },
    results: channel::Channel<bool> = channel::Channel<bool> { id: 0 },
    thread_id: i64 = -1,
    busy: bool = false,
    pending: bool = false,
    retry_at_ms: i64 = 0,
}

fn persist(dir: const u8[:], data: const u8[:]) -> bool {
    return dir.len > 0 && data.len > 0 && make_dir_all(dir) &&
           write_file_atomic(str(dir, "/drafts.json"), data);
}

thread_fn writer_loop(dir: u8[>..], requests: channel::ByteChannel, results: channel::Channel<bool>) {
    loop {
        let data, ok = channel::recv_async(requests).join();
        if !ok { break; }
        // Only one request is allowed before the UI consumes the result.
        if channel::try_send<bool>(results, persist(dir[..], data[..])) != 1 { break; }
    }
    channel::close<bool>(results);
}

fn start(w: Writer&, dir: const u8[:]) -> bool {
    if w.dir.len > 0 || dir.len == 0 { return false; }
    w.dir.append(dir);
    w.requests = channel::open_bytes(1, 0);
    w.results = channel::open<bool>(1);
    if w.requests.id == 0 || w.results.id == 0 { return false; }
    w.thread_id = thread_spawn(writer_loop, copy(w.dir), w.requests, w.results);
    return w.thread_id >= 0;
}

// Empty drafts (including logout) replace any queued drafts in the same
// order as ordinary edits. No caller-owned memory escapes submit().
fn submit(w: Writer&, src: const preferences::SavedDrafts&) -> bool {
    if w.dir.len == 0 { return false; }
    preferences::encode_drafts(src, w.latest);
    w.pending = true;
    return true;
}

fn keep_snapshot(newer: bool, saved: bool) -> bool
    ensures newer_survives: !newer || result
    ensures retry_failure: saved || result
    ensures release_current: result == (newer || !saved)
{
    return newer || !saved;
}

fn complete(w: Writer&, saved: bool) {
    w.busy = false;
    w.pending = keep_snapshot(w.pending, saved);
    if !w.pending { w.latest.clear(); }
}

fn ready(pending: bool, busy: bool, now_ms: i64, retry_at_ms: i64) -> bool
    ensures serialize: !result || !busy
    ensures backoff: !result || now_ms >= retry_at_ms
    ensures dispatch: result == (pending && !busy && now_ms >= retry_at_ms)
{
    return pending && !busy && now_ms >= retry_at_ms;
}

// Call once per frame, even without edits. A false result reports one
// failed attempt. Keep the latest snapshot for a rate-limited retry.
fn poll(w: Writer&) -> bool {
    if w.busy {
        let saved, status = channel::try_recv<bool>(w.results);
        if status == 0 { return true; }
        complete(w, status > 0 && saved);
        if status < 0 || !saved {
            w.retry_at_ms = clock_ns() / 1000000 + 2000;
            return false;
        }
    }
    if !w.pending { return true; }
    let now = clock_ns() / 1000000;
    if !ready(w.pending, w.busy, now, w.retry_at_ms) { return true; }
    if w.thread_id < 0 || channel::try_send(w.requests, w.latest[..]) != 1 {
        w.retry_at_ms = now + 2000;
        return false;
    }
    w.busy = true;
    w.pending = false;
    return true;
}

// Exit only. Join before the last synchronous flush so that no older
// in-flight write can replace a newer snapshot after logout or shutdown.
fn stop(w: Writer&) -> bool {
    if w.requests.id != 0 { channel::close(w.requests); }
    if w.thread_id >= 0 {
        if !thread_wait(w.thread_id) { return false; }
        w.thread_id = -1;
        if w.busy {
            let saved, status = channel::try_recv<bool>(w.results);
            complete(w, status > 0 && saved);
        }
    }
    if w.requests.id != 0 { channel::release(w.requests); w.requests.id = 0; }
    if w.results.id != 0 { channel::release<bool>(w.results); w.results.id = 0; }
    if w.pending && !persist(w.dir[..], w.latest[..]) { return false; }
    w.pending = false;
    w.latest.clear();
    w.dir.clear();
    w.retry_at_ms = 0;
    return true;
}
