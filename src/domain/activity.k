// KChat Activity domain values. Feed entries are bounded value packets so they
// can cross the background network worker without sharing heap state.
namespace activity;

import std;

struct Item {
    source:    u8[..16]  = "",
    title:     u8[..256] = "",
    summary:   u8[..512] = "",
    url:       u8[..512] = "",
    published: u8[..64]  = "",
    author:    u8[..128] = "",
}

fn copy16(dst: u8[..16]&, src: const u8[:]) { dst.clear(); let n = if src.len > 16 { 16 } else { src.len }; if n > 0 { dst.append(src[..n]); } }
fn copy64(dst: u8[..64]&, src: const u8[:]) { dst.clear(); let n = if src.len > 64 { 64 } else { src.len }; if n > 0 { dst.append(src[..n]); } }
fn copy128(dst: u8[..128]&, src: const u8[:]) { dst.clear(); let n = if src.len > 128 { 128 } else { src.len }; if n > 0 { dst.append(src[..n]); } }
fn copy256(dst: u8[..256]&, src: const u8[:]) { dst.clear(); let n = if src.len > 256 { 256 } else { src.len }; if n > 0 { dst.append(src[..n]); } }
fn copy512(dst: u8[..512]&, src: const u8[:]) { dst.clear(); let n = if src.len > 512 { 512 } else { src.len }; if n > 0 { dst.append(src[..n]); } }

fn bounded_feed_limit(requested: i64) -> i64
    ensures lower_bound: result >= 0
    ensures upper_bound: result <= 8
{
    if requested < 0 { return 0; }
    if requested > 8 { return 8; }
    return requested;
}

fn make_item(source: const u8[:], title: const u8[:], summary: const u8[:],
             url: const u8[:], published: const u8[:], author: const u8[:]) -> Item {
    var out = Item { .. };
    copy16(out.source, source);
    copy256(out.title, title);
    copy512(out.summary, summary);
    copy512(out.url, url);
    copy64(out.published, published);
    copy128(out.author, author);
    return out;
}
