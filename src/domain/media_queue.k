// Correlate bounded, out-of-order portrait and message thumbnail replies.
// A slot owns its byte range until the render thread releases it.
namespace media_queue;
import std;
import src.domain.thumbnail;

const CAPACITY: i64 = 589828; // 384 * 384 * 4 + 4. Checked against the wire format below.
const WINDOW: i64 = 4;
const TIMEOUT_MS: i64 = 12000;

struct Request {
    id: u8[..128] = "",
    ref: u8[..128] = "",
    tag: u8[..128] = "",
    version: i64 = 0,
    sent: i64 = 0,
    ready: bool = false,
    size: i64 = 0,
}

fn offset(index: i64) -> i64
    requires slot: index >= 0 && index < WINDOW
    ensures bounded: result >= 0 && result + CAPACITY <= WINDOW * CAPACITY
    ensures disjoint: result == index * CAPACITY
{
    return index * CAPACITY;
}

fn response_size(ok: bool, length: i64) -> i64
    ensures bounded: result >= 0 && result <= CAPACITY
    ensures reject: (ok && length > 0 && length <= CAPACITY) || result == 0
    ensures retain: !ok || length <= 0 || length > CAPACITY || result == length
{
    if !ok || length <= 0 || length > CAPACITY { return 0; }
    return length;
}

fn available(slots: const Request[:], id: const u8[:], ref: const u8[:]) -> i64 {
    if id.len == 0 || id.len > 128 || ref.len > 128 || slots.len > WINDOW { return -1; }
    var next: i64 = -1;
    for i in slots.len {
        if slots[i].id[..] == id && slots[i].ref[..] == ref { return -1; }
        if next < 0 && slots[i].tag.len == 0 { next = i; }
    }
    if next < 0 && slots.len < WINDOW { return slots.len; }
    return next;
}

fn register(slots: Request[>..]&, id: const u8[:], ref: const u8[:], tag: const u8[:], version: i64, now: i64) -> bool {
    let i = available(slots[..],id,ref);
    if i < 0 || i >= WINDOW || tag.len == 0 || tag.len > 128 { return false; }
    for slot in slots { if slot.tag[..] == tag { return false; } }
    var req = Request { version: version, sent: now, .. };
    req.id.append(id);
    req.ref.append(ref);
    req.tag.append(tag);
    if i == slots.len { slots.push(req); } else { slots[i] = req; }
    return true;
}

fn receive(slots: Request[>..]&, bytes: u8[>..]&, tag: const u8[:], code: i32, payload: const u8[:]) -> bool {
    assert(CAPACITY == thumbnail::MAX_BYTES);
    if tag.len == 0 || slots.len > WINDOW { return false; }
    for i in slots.len {
        if slots[i].tag[..] != tag || slots[i].ready { continue; }
        let size = response_size(code == 0, payload.len);
        if size > 0 && i >= 0 && i < WINDOW {
            let start = offset(i);
            if bytes.len < start + size { bytes.resize(start + size, 0); }
            for j in size { bytes[start+j] = payload[j]; }
        }
        slots[i].size = size;
        slots[i].ready = true;
        return true;
    }
    return false;
}

fn expired(sent: i64, now: i64) -> bool
    ensures valid_clock: !result || (sent >= 0 && now >= sent)
    ensures elapsed: !result || now - sent >= TIMEOUT_MS
    ensures due: sent < 0 || now < sent || now - sent < TIMEOUT_MS || result
{
    return sent >= 0 && now >= sent && now - sent >= TIMEOUT_MS;
}

// Oldest completed request wins even when earlier slots were reused this frame.
fn next_ready(slots: const Request[:], now: i64) -> i64 {
    var next: i64 = -1;
    for i in slots.len {
        if slots[i].tag.len == 0 || (!slots[i].ready && !expired(slots[i].sent,now)) { continue; }
        if next < 0 || slots[i].version < slots[next].version { next = i; }
    }
    return next;
}

fn needs_paint(slots: const Request[:], now: i64) -> bool {
    return next_ready(slots,now) >= 0;
}
