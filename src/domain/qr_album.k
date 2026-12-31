// Pure album QR recognition. Bytes in, payload text out. Zero I/O.

namespace qr_album;

import std;
import src.domain.image_decode;
import src.domain.qr_decode;

const MAX_BYTES: i64 = 20971520;

fn acceptable_size(n: i64) -> bool
    ensures exact: result == (n > 0 && n <= 20971520)
{
    return n > 0 && n <= MAX_BYTES;
}

fn recognize(bytes: const u8[:], text: u8[>..]&) -> bool {
    text.clear();
    if !acceptable_size(bytes.len) { return false; }
    var rgba: u8[>..] = [];
    var w: i64 = 0;
    var h: i64 = 0;
    if !image_decode::decode_album(bytes, rgba, w, h) { return false; }
    return qr_decode::decode_qr_rgba(rgba[..], w, h, text) && text.len > 0;
}
