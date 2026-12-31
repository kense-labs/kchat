// Pure-K PNG and baseline JPEG decoder for album QR stills. Zero I/O, zero FFI.
// Malformed input fails closed and never indexes past the source buffer.

namespace image_decode;

import std;

const MAX_DIM: i64 = 4096;
const MAX_PIXELS: i64 = 4096 * 4096;
const MAX_BYTES: i64 = 20971520;

fn be32(b: const u8[:], i: i64) -> i64 {
    if i < 0 || i + 4 > b.len { return -1; }
    return ((b[i] as i64) << 24) | ((b[i + 1] as i64) << 16) | ((b[i + 2] as i64) << 8) | (b[i + 3] as i64);
}

fn paeth(a: i64, b: i64, c: i64) -> i64 {
    let p = a + b - c;
    let pa = if p > a { p - a } else { a - p };
    let pb = if p > b { p - b } else { b - p };
    let pc = if p > c { p - c } else { c - p };
    if pa <= pb && pa <= pc { return a; }
    if pb <= pc { return b; }
    return c;
}

struct BitReader {
    data_off: i64 = 0,
    data_len: i64 = 0,
    bitpos: i64 = 0,
}

fn br_bits(src: const u8[:], br: BitReader&, n: i64, out: i64&) -> bool {
    out = 0;
    if n < 0 || n > 24 { return false; }
    var i: i64 = 0;
    while i < n
        invariant 0 <= i && i <= n
        decreases n - i
    {
        let byte_i = br.data_off + (br.bitpos / 8);
        if byte_i < br.data_off || byte_i >= br.data_off + br.data_len || byte_i >= src.len { return false; }
        let bit = (src[byte_i] >> (br.bitpos % 8)) & 1;
        out = out | ((bit as i64) << i);
        br.bitpos += 1;
        i += 1;
    }
    return true;
}

fn br_align(br: BitReader&) {
    if (br.bitpos % 8) != 0 { br.bitpos += 8 - (br.bitpos % 8); }
}

struct Huff {
    counts: i64[16] = [0; 16],
    symbols: i64[288] = [0; 288],
    nsym: i64 = 0,
}

fn huff_build(counts: const i64[:], symbols: const i64[:], h: Huff&) -> bool {
    h.nsym = 0;
    for i in 16 { h.counts[i] = if i < counts.len { counts[i] } else { 0 }; }
    var total: i64 = 0;
    for i in 16 { total += h.counts[i]; }
    if total <= 0 || total > 288 || symbols.len < total { return false; }
    for i in total { h.symbols[i] = symbols[i]; }
    h.nsym = total;
    return true;
}

fn huff_decode(src: const u8[:], br: BitReader&, h: const Huff&, sym: i64&) -> bool {
    var code: i64 = 0;
    var first: i64 = 0;
    var index: i64 = 0;
    var len: i64 = 1;
    while len <= 16
        invariant 1 <= len && len <= 17
        decreases 17 - len
    {
        var bit: i64 = 0;
        if !br_bits(src, br, 1, bit) { return false; }
        code = (code << 1) | bit;
        let count = h.counts[len - 1];
        if code - first < count {
            let si = index + (code - first);
            if si < 0 || si >= h.nsym { return false; }
            sym = h.symbols[si];
            return true;
        }
        index += count;
        first = (first + count) << 1;
        len += 1;
    }
    return false;
}

fn fixed_lit(h: Huff&) {
    var counts: i64[16] = [0; 16];
    var symbols: i64[288] = [0; 288];
    counts[6] = 24;
    counts[7] = 152;
    counts[8] = 112;
    var n: i64 = 0;
    var s: i64 = 256;
    while s <= 279 { symbols[n] = s; n += 1; s += 1; }
    s = 0;
    while s <= 143 { symbols[n] = s; n += 1; s += 1; }
    s = 280;
    while s <= 287 { symbols[n] = s; n += 1; s += 1; }
    s = 144;
    while s <= 255 { symbols[n] = s; n += 1; s += 1; }
    let _ = huff_build(counts[..], symbols[..n], h);
}

fn fixed_dist(h: Huff&) {
    var counts: i64[16] = [0; 16];
    var symbols: i64[32] = [0; 32];
    counts[4] = 32;
    for i in 32 { symbols[i] = i; }
    let _ = huff_build(counts[..], symbols[..], h);
}

fn inflate_block(src: const u8[:], br: BitReader&, lit: const Huff&, dist: const Huff&, out: u8[>..]&) -> bool {
    let lens: i64[29] = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258];
    let lext: i64[29] = [0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0];
    let dists: i64[30] = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577];
    let dext: i64[30] = [0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13];
    var steps: i64 = 0;
    while steps < 8000000
        invariant 0 <= steps && steps <= 8000000
        decreases 8000000 - steps
    {
        steps += 1;
        var sym: i64 = 0;
        if !huff_decode(src, br, lit, sym) { return false; }
        if sym < 256 {
            if out.len >= MAX_PIXELS * 8 { return false; }
            out.push(sym as! u8);
        } else if sym == 256 {
            return true;
        } else {
            let li = sym - 257;
            if li < 0 || li >= 29 { return false; }
            var extra: i64 = 0;
            if lext[li] > 0 && !br_bits(src, br, lext[li], extra) { return false; }
            let length = lens[li] + extra;
            var dsym: i64 = 0;
            if !huff_decode(src, br, dist, dsym) { return false; }
            if dsym < 0 || dsym >= 30 { return false; }
            extra = 0;
            if dext[dsym] > 0 && !br_bits(src, br, dext[dsym], extra) { return false; }
            let distance = dists[dsym] + extra;
            if distance <= 0 || distance > out.len { return false; }
            for k in 258 {
                if k >= length { break; }
                if out.len >= MAX_PIXELS * 8 { return false; }
                out.push(out[out.len - distance]);
            }
        }
    }
    return false;
}

fn inflate_zlib(src: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if src.len < 6 { return false; }
    let cmf = src[0];
    let flg = src[1];
    if (cmf & 15) != 8 { return false; }
    if (((cmf as i64) << 8) | (flg as i64)) % 31 != 0 { return false; }
    if (flg & 32) != 0 { return false; }
    var br = BitReader { data_off: 2, data_len: src.len - 6, bitpos: 0, .. };
    var final_block = false;
    var blocks: i64 = 0;
    while !final_block && blocks < 4096
        invariant blocks >= 0 && blocks <= 4096
        decreases 4096 - blocks
    {
        blocks += 1;
        var hdr: i64 = 0;
        if !br_bits(src, br, 3, hdr) { return false; }
        final_block = (hdr & 1) != 0;
        let kind = (hdr >> 1) & 3;
        if kind == 0 {
            br_align(br);
            var lenv: i64 = 0;
            var nlen: i64 = 0;
            if !br_bits(src, br, 16, lenv) || !br_bits(src, br, 16, nlen) { return false; }
            if ((lenv ^ 0xffff) & 0xffff) != nlen { return false; }
            for i in 65535 {
                if i >= lenv { break; }
                var b: i64 = 0;
                if !br_bits(src, br, 8, b) { return false; }
                if out.len >= MAX_PIXELS * 8 { return false; }
                out.push(b as! u8);
            }
        } else if kind == 1 || kind == 2 {
            var lit = Huff { .. };
            var dist = Huff { .. };
            if kind == 1 {
                fixed_lit(lit);
                fixed_dist(dist);
            } else {
                var hlit: i64 = 0;
                var hdist: i64 = 0;
                var hclen: i64 = 0;
                if !br_bits(src, br, 5, hlit) || !br_bits(src, br, 5, hdist) || !br_bits(src, br, 4, hclen) { return false; }
                hlit += 257; hdist += 1; hclen += 4;
                let order: i64[19] = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15];
                var cl_counts: i64[16] = [0; 16];
                var cl_sym: i64[19] = [0; 19];
                var ci: i64 = 0;
                while ci < hclen
                    invariant 0 <= ci && ci <= hclen
                    decreases hclen - ci
                {
                    var v: i64 = 0;
                    if !br_bits(src, br, 3, v) { return false; }
                    cl_sym[order[ci]] = v;
                    if v > 0 { cl_counts[v - 1] += 1; }
                    ci += 1;
                }
                var cl_list: i64[19] = [0; 19];
                var placed: i64 = 0;
                var bits: i64 = 1;
                while bits <= 16
                    invariant 1 <= bits && bits <= 17
                    decreases 17 - bits
                {
                    var s: i64 = 0;
                    while s < 19
                        invariant 0 <= s && s <= 19
                        decreases 19 - s
                    {
                        if cl_sym[s] == bits { cl_list[placed] = s; placed += 1; }
                        s += 1;
                    }
                    bits += 1;
                }
                var cl = Huff { .. };
                if !huff_build(cl_counts[..], cl_list[..placed], cl) { return false; }
                var lens_all: i64[320] = [0; 320];
                var filled: i64 = 0;
                let need = hlit + hdist;
                var steps: i64 = 0;
                while filled < need && steps < 400
                    invariant filled >= 0 && steps >= 0 && steps <= 400
                    decreases 400 - steps
                {
                    steps += 1;
                    var sym: i64 = 0;
                    if !huff_decode(src, br, cl, sym) { return false; }
                    if sym <= 15 {
                        lens_all[filled] = sym;
                        filled += 1;
                    } else if sym == 16 {
                        if filled == 0 { return false; }
                        var rep: i64 = 0;
                        if !br_bits(src, br, 2, rep) { return false; }
                        rep += 3;
                        let prev = lens_all[filled - 1];
                        var r: i64 = 0;
                        while r < rep && filled < need { lens_all[filled] = prev; filled += 1; r += 1; }
                    } else if sym == 17 || sym == 18 {
                        var rep: i64 = 0;
                        let extra_n = if sym == 17 { 3 } else { 7 };
                        if !br_bits(src, br, extra_n, rep) { return false; }
                        rep += if sym == 17 { 3 } else { 11 };
                        var r: i64 = 0;
                        while r < rep && filled < need { lens_all[filled] = 0; filled += 1; r += 1; }
                    } else { return false; }
                }
                if filled != need { return false; }
                var lit_counts: i64[16] = [0; 16];
                var lit_list: i64[288] = [0; 288];
                var lp: i64 = 0;
                var s: i64 = 0;
                while s < hlit {
                    let lv = lens_all[s];
                    if lv > 0 && lv <= 16 { lit_counts[lv - 1] += 1; }
                    s += 1;
                }
                bits = 1;
                while bits <= 16 {
                    s = 0;
                    while s < hlit {
                        if lens_all[s] == bits { lit_list[lp] = s; lp += 1; }
                        s += 1;
                    }
                    bits += 1;
                }
                var dist_counts: i64[16] = [0; 16];
                var dist_list: i64[32] = [0; 32];
                var dp: i64 = 0;
                s = 0;
                while s < hdist {
                    let lv = lens_all[hlit + s];
                    if lv > 0 && lv <= 16 { dist_counts[lv - 1] += 1; }
                    s += 1;
                }
                bits = 1;
                while bits <= 16 {
                    s = 0;
                    while s < hdist {
                        if lens_all[hlit + s] == bits { dist_list[dp] = s; dp += 1; }
                        s += 1;
                    }
                    bits += 1;
                }
                if !huff_build(lit_counts[..], lit_list[..lp], lit) { return false; }
                if dp == 0 {
                    dist_counts[0] = 1;
                    dist_list[0] = 0;
                    dp = 1;
                }
                if !huff_build(dist_counts[..], dist_list[..dp], dist) { return false; }
            }
            if !inflate_block(src, br, lit, dist, out) { return false; }
        } else {
            return false;
        }
    }
    return final_block && out.len > 0;
}

fn png_decode(bytes: const u8[:], rgba: u8[>..]&, w: i64&, h: i64&) -> bool {
    rgba.clear(); w = 0; h = 0;
    if bytes.len < 33 || bytes.len > MAX_BYTES { return false; }
    if bytes[0] != 0x89 || bytes[1] != 'P' || bytes[2] != 'N' || bytes[3] != 'G' { return false; }
    var pos: i64 = 8;
    var width: i64 = 0;
    var height: i64 = 0;
    var depth: i64 = 0;
    var color: i64 = 0;
    var idat: u8[>..] = [];
    var seen_hdr = false;
    var chunks: i64 = 0;
    while pos + 12 <= bytes.len && chunks < 4096
        invariant chunks >= 0 && chunks <= 4096
        decreases 4096 - chunks
    {
        chunks += 1;
        let len = be32(bytes, pos);
        if len < 0 || pos + 12 + len > bytes.len { return false; }
        let t0 = bytes[pos + 4];
        let t1 = bytes[pos + 5];
        let t2 = bytes[pos + 6];
        let t3 = bytes[pos + 7];
        if t0 == 'I' && t1 == 'H' && t2 == 'D' && t3 == 'R' {
            if len != 13 { return false; }
            width = be32(bytes, pos + 8);
            height = be32(bytes, pos + 12);
            depth = bytes[pos + 16];
            color = bytes[pos + 17];
            if bytes[pos + 20] != 0 { return false; }
            seen_hdr = true;
        } else if t0 == 'I' && t1 == 'D' && t2 == 'A' && t3 == 'T' {
            if idat.len + len > MAX_BYTES { return false; }
            idat.append(bytes[pos + 8..pos + 8 + len]);
        } else if t0 == 'I' && t1 == 'E' && t2 == 'N' && t3 == 'D' {
            break;
        }
        pos += 12 + len;
    }
    if !seen_hdr || width < 1 || height < 1 || width > MAX_DIM || height > MAX_DIM { return false; }
    if width * height > MAX_PIXELS || depth != 8 { return false; }
    var bpp: i64 = 0;
    if color == 0 { bpp = 1; }
    else if color == 2 { bpp = 3; }
    else if color == 4 { bpp = 2; }
    else if color == 6 { bpp = 4; }
    else { return false; }
    var raw: u8[>..] = [];
    if !inflate_zlib(idat[..], raw) { return false; }
    let stride = width * bpp;
    if raw.len < (stride + 1) * height { return false; }
    var prev: u8[>..] = [];
    var cur: u8[>..] = [];
    prev.resize(stride, 0);
    cur.resize(stride, 0);
    var y: i64 = 0;
    while y < height
        invariant 0 <= y && y <= height
        decreases height - y
    {
        let row = y * (stride + 1);
        let filter = raw[row];
        var x: i64 = 0;
        while x < stride
            invariant 0 <= x && x <= stride
            decreases stride - x
        {
            let v = raw[row + 1 + x] as i64;
            let left = if x >= bpp { cur[x - bpp] as i64 } else { 0 };
            let up = prev[x] as i64;
            let ul = if x >= bpp { prev[x - bpp] as i64 } else { 0 };
            var recon = v;
            if filter == 1 { recon = (v + left) & 255; }
            else if filter == 2 { recon = (v + up) & 255; }
            else if filter == 3 { recon = (v + ((left + up) / 2)) & 255; }
            else if filter == 4 { recon = (v + paeth(left, up, ul)) & 255; }
            else if filter != 0 { return false; }
            cur[x] = recon as! u8;
            x += 1;
        }
        prev.clear();
        prev.append(cur[..]);
        var px: i64 = 0;
        while px < width
            invariant 0 <= px && px <= width
            decreases width - px
        {
            let i = px * bpp;
            var r: u8 = 0; var g: u8 = 0; var bl: u8 = 0; var al: u8 = 255;
            if color == 0 { r = prev[i]; g = r; bl = r; }
            else if color == 2 { r = prev[i]; g = prev[i + 1]; bl = prev[i + 2]; }
            else if color == 4 { r = prev[i]; g = r; bl = r; al = prev[i + 1]; }
            else { r = prev[i]; g = prev[i + 1]; bl = prev[i + 2]; al = prev[i + 3]; }
            rgba.push(r); rgba.push(g); rgba.push(bl); rgba.push(al);
            px += 1;
        }
        y += 1;
    }
    w = width; h = height;
    return rgba.len == width * height * 4;
}

fn jpeg_decode(bytes: const u8[:], rgba: u8[>..]&, w: i64&, h: i64&) -> bool {
    rgba.clear(); w = 0; h = 0;
    if bytes.len < 4 || bytes[0] != 0xff || bytes[1] != 0xd8 { return false; }
    var qt: i64[256] = [0; 256];
    var dc_bits: i64[32] = [0; 32];
    var dc_sym: i64[32] = [0; 32];
    var ac_bits: i64[32] = [0; 32];
    var ac_sym: i64[512] = [0; 512];
    var width: i64 = 0;
    var height: i64 = 0;
    var ncomp: i64 = 0;
    var samp_h: i64[3] = [1; 3];
    var samp_v: i64[3] = [1; 3];
    var qid: i64[3] = [0; 3];
    var pos: i64 = 2;
    var marker_steps: i64 = 0;
    var entropy: i64 = -1;
    var restart: i64 = 0;
    var dc_tab: i64[3] = [0; 3];
    var ac_tab: i64[3] = [0; 3];
    while pos + 1 < bytes.len && marker_steps < 4096
        invariant marker_steps >= 0 && marker_steps <= 4096
        decreases 4096 - marker_steps
    {
        marker_steps += 1;
        if bytes[pos] != 0xff { return false; }
        while pos < bytes.len && bytes[pos] == 0xff { pos += 1; }
        if pos >= bytes.len { return false; }
        let marker = bytes[pos];
        pos += 1;
        if marker == 0xd9 { break; }
        if marker == 0xda {
            if pos + 2 > bytes.len { return false; }
            let seglen = ((bytes[pos] as i64) << 8) | (bytes[pos + 1] as i64);
            if seglen < 8 || pos + seglen > bytes.len { return false; }
            let ns = bytes[pos + 2];
            if ns != ncomp { return false; }
            for c in 3 {
                if c >= ncomp { break; }
                let sel = bytes[pos + 4 + c * 2];
                dc_tab[c] = (sel as i64) >> 4;
                ac_tab[c] = (sel as i64) & 15;
                if dc_tab[c] > 1 || ac_tab[c] > 1 { return false; }
            }
            entropy = pos + seglen;
            break;
        }
        if marker == 0x01 || (marker >= 0xd0 && marker <= 0xd8) { continue; }
        if pos + 2 > bytes.len { return false; }
        let seglen = ((bytes[pos] as i64) << 8) | (bytes[pos + 1] as i64);
        if seglen < 2 || pos + seglen > bytes.len { return false; }
        let body = pos + 2;
        let body_len = seglen - 2;
        if marker == 0xdb {
            var i: i64 = 0;
            for _qt in 16 {
                if i >= body_len { break; }
                if body + i >= bytes.len { return false; }
                let info = bytes[body + i];
                let precision = (info as i64) >> 4;
                let id = (info as i64) & 15;
                if precision != 0 || id > 3 { return false; }
                i += 1;
                for k in 64 {
                    if body + i >= bytes.len { return false; }
                    qt[id * 64 + k] = bytes[body + i];
                    i += 1;
                }
            }
            if i != body_len { return false; }
        } else if marker == 0xc0 {
            if body_len < 6 { return false; }
            if bytes[body] != 8 { return false; }
            height = ((bytes[body + 1] as i64) << 8) | (bytes[body + 2] as i64);
            width = ((bytes[body + 3] as i64) << 8) | (bytes[body + 4] as i64);
            ncomp = bytes[body + 5];
            if ncomp != 1 && ncomp != 3 { return false; }
            if body_len < 6 + ncomp * 3 { return false; }
            var c: i64 = 0;
            while c < ncomp
                invariant 0 <= c && c <= ncomp
                decreases ncomp - c
            {
                let samp = bytes[body + 7 + c * 3];
                samp_h[c] = samp >> 4;
                samp_v[c] = samp & 15;
                qid[c] = bytes[body + 8 + c * 3];
                if samp_h[c] < 1 || samp_v[c] < 1 || samp_h[c] > 2 || samp_v[c] > 2 { return false; }
                c += 1;
            }
        } else if marker == 0xc4 {
            var i: i64 = 0;
            for _ht in 8 {
                if i >= body_len { break; }
                if body + i >= bytes.len { return false; }
                let info = bytes[body + i];
                let cls = (info as i64) >> 4;
                let id = (info as i64) & 15;
                if id > 1 || cls > 1 { return false; }
                i += 1;
                var total: i64 = 0;
                var b: i64 = 0;
                while b < 16
                    invariant 0 <= b && b <= 16
                    decreases 16 - b
                {
                    if body + i >= bytes.len { return false; }
                    let cnt = bytes[body + i] as i64;
                    if cls == 0 { dc_bits[id * 16 + b] = cnt; }
                    else { ac_bits[id * 16 + b] = cnt; }
                    total += cnt;
                    i += 1;
                    b += 1;
                }
                var s: i64 = 0;
                while s < total
                    invariant 0 <= s && s <= total
                    decreases total - s
                {
                    if body + i >= bytes.len { return false; }
                    if cls == 0 {
                        if s >= 16 { return false; }
                        dc_sym[id * 16 + s] = bytes[body + i];
                    } else {
                        if s >= 256 { return false; }
                        ac_sym[id * 256 + s] = bytes[body + i];
                    }
                    i += 1;
                    s += 1;
                }
            }
        } else if marker == 0xdd {
            if body_len < 2 { return false; }
            restart = ((bytes[body] as i64) << 8) | (bytes[body + 1] as i64);
        } else if marker == 0xc2 {
            return false;
        }
        pos += seglen;
    }
    if entropy < 0 || width < 1 || height < 1 || width > MAX_DIM || height > MAX_DIM { return false; }
    if width * height > MAX_PIXELS || ncomp == 0 { return false; }
    // Decode entropy with a bit reader that skips stuffed 0x00 after 0xff.
    var bitbuf: i64 = 0;
    var bitcnt: i64 = 0;
    var epos = entropy;
    var max_h = samp_h[0];
    var max_v = samp_v[0];
    if ncomp == 3 {
        if samp_h[1] > max_h { max_h = samp_h[1]; }
        if samp_h[2] > max_h { max_h = samp_h[2]; }
        if samp_v[1] > max_v { max_v = samp_v[1]; }
        if samp_v[2] > max_v { max_v = samp_v[2]; }
    }
    let mcu_w = max_h * 8;
    let mcu_h = max_v * 8;
    let mcus_x = (width + mcu_w - 1) / mcu_w;
    let mcus_y = (height + mcu_h - 1) / mcu_h;
    var planes: u8[>..] = [];
    planes.resize(width * height * ncomp, 0);
    var pred: i64[3] = [0; 3];
    var mcu_i: i64 = 0;
    for my in 512 {
        if my >= mcus_y { break; }
        for mx in 512 {
            if mx >= mcus_x { break; }
            if restart > 0 && mcu_i > 0 && (mcu_i % restart) == 0 {
                bitcnt = 0;
                if epos + 1 >= bytes.len || bytes[epos] != 0xff { return false; }
                let rst = bytes[epos + 1];
                if rst < 0xd0 || rst > 0xd7 { return false; }
                epos += 2;
                pred[0] = 0; pred[1] = 0; pred[2] = 0;
            }
            mcu_i += 1;
            for c in 3 {
                if c >= ncomp { break; }
                for vy in 2 {
                    if vy >= samp_v[c] { break; }
                    for hx in 2 {
                        if hx >= samp_h[c] { break; }
                        var coeffs: i64[64] = [0; 64];
                        var dcsym: i64 = 0;
                        if !jpeg_huff(bytes, epos, bitbuf, bitcnt, dc_bits, dc_sym, dc_tab[c], true, dcsym) { return false; }
                        var diff: i64 = 0;
                        if dcsym > 0 && !jpeg_bits(bytes, epos, bitbuf, bitcnt, dcsym, diff) { return false; }
                        if dcsym > 0 && diff < (1 << (dcsym - 1)) { diff -= (1 << dcsym) - 1; }
                        pred[c] += diff;
                        coeffs[0] = pred[c] * qt[qid[c] * 64];
                        var k: i64 = 1;
                        var ac_done = false;
                        for _ac in 63 {
                            if ac_done || k >= 64 { break; }
                            var ac: i64 = 0;
                            if !jpeg_huff(bytes, epos, bitbuf, bitcnt, ac_bits, ac_sym, ac_tab[c], false, ac) { return false; }
                            if ac == 0 { ac_done = true; break; }
                            let run = ac >> 4;
                            let size = ac & 15;
                            k += run;
                            if size == 0 || k >= 64 { return false; }
                            var val: i64 = 0;
                            if !jpeg_bits(bytes, epos, bitbuf, bitcnt, size, val) { return false; }
                            if val < (1 << (size - 1)) { val -= (1 << size) - 1; }
                            let zz = jpeg_zigzag(k);
                            coeffs[zz] = val * qt[qid[c] * 64 + zz];
                            k += 1;
                        }
                        var spatial: i64[64] = [0; 64];
                        jpeg_idct(coeffs, spatial);
                        for py in 8 {
                            for px in 8 {
                                let cx = mx * samp_h[c] * 8 + hx * 8 + px;
                                let cy = my * samp_v[c] * 8 + vy * 8 + py;
                                var sample = spatial[py * 8 + px] + 128;
                                if sample < 0 { sample = 0; }
                                if sample > 255 { sample = 255; }
                                let x0 = cx * max_h / samp_h[c];
                                let x1 = (cx + 1) * max_h / samp_h[c];
                                let y0 = cy * max_v / samp_v[c];
                                let y1 = (cy + 1) * max_v / samp_v[c];
                                for sy in 4 {
                                    let yy = y0 + sy;
                                    if sy >= y1 - y0 || yy >= height { break; }
                                    for sx in 4 {
                                        let xx = x0 + sx;
                                        if sx >= x1 - x0 || xx >= width { break; }
                                        planes[(yy * width + xx) * ncomp + c] = sample as! u8;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    for y in 4096 {
        if y >= height { break; }
        for x in 4096 {
            if x >= width { break; }
            let i = (y * width + x) * ncomp;
            if ncomp == 1 {
                let g = planes[i];
                rgba.push(g); rgba.push(g); rgba.push(g); rgba.push(255);
            } else {
                let yy = planes[i] as i64;
                let cb = planes[i + 1] as i64 - 128;
                let cr = planes[i + 2] as i64 - 128;
                var r = yy + (cr * 359) / 256;
                var g = yy - (cb * 88 + cr * 183) / 256;
                var bch = yy + (cb * 454) / 256;
                if r < 0 { r = 0; } if r > 255 { r = 255; }
                if g < 0 { g = 0; } if g > 255 { g = 255; }
                if bch < 0 { bch = 0; } if bch > 255 { bch = 255; }
                rgba.push(r as! u8); rgba.push(g as! u8); rgba.push(bch as! u8); rgba.push(255);
            }
        }
    }
    w = width; h = height;
    return rgba.len == width * height * 4;
}

fn jpeg_zigzag(i: i64) -> i64 {
    let z: i64[64] = [
        0,1,8,16,9,2,3,10,17,24,32,25,18,11,4,5,
        12,19,26,33,40,48,41,34,27,20,13,6,7,14,21,28,
        35,42,49,56,57,50,43,36,29,22,15,23,30,37,44,51,
        58,59,52,45,38,31,39,46,53,60,61,54,47,55,62,63
    ];
    if i < 0 || i >= 64 { return 0; }
    return z[i];
}

fn jpeg_fill(bytes: const u8[:], epos: i64&, bitbuf: i64&, bitcnt: i64&) -> bool {
    for _skip in 8 {
        if epos >= bytes.len { return false; }
        let b = bytes[epos];
        epos += 1;
        if b != 0xff {
            bitbuf = b;
            bitcnt = 8;
            return true;
        }
        if epos >= bytes.len { return false; }
        let nxt = bytes[epos];
        if nxt == 0x00 {
            epos += 1;
            bitbuf = 0xff;
            bitcnt = 8;
            return true;
        }
        return false;
    }
    return false;
}

fn jpeg_bits(bytes: const u8[:], epos: i64&, bitbuf: i64&, bitcnt: i64&, n: i64, out: i64&) -> bool {
    out = 0;
    if n < 0 || n > 16 { return false; }
    for _i in 16 {
        if _i >= n { break; }
        if bitcnt == 0 && !jpeg_fill(bytes, epos, bitbuf, bitcnt) { return false; }
        bitcnt -= 1;
        out = (out << 1) | ((bitbuf >> bitcnt) & 1);
    }
    return true;
}

fn jpeg_huff(bytes: const u8[:], epos: i64&, bitbuf: i64&, bitcnt: i64&, bits: const i64[:], syms: const i64[:],
             table: i64, dc: bool, sym: i64&) -> bool {
    if table < 0 || table > 1 { return false; }
    var code: i64 = 0;
    var first: i64 = 0;
    var index: i64 = 0;
    var len: i64 = 1;
    while len <= 16
        invariant 1 <= len && len <= 17
        decreases 17 - len
    {
        var bit: i64 = 0;
        if !jpeg_bits(bytes, epos, bitbuf, bitcnt, 1, bit) { return false; }
        code = (code << 1) | bit;
        let count = bits[table * 16 + len - 1];
        if code - first < count {
            let si = index + (code - first);
            let base = if dc { table * 16 } else { table * 256 };
            if si < 0 || base + si >= syms.len { return false; }
            sym = syms[base + si];
            return true;
        }
        index += count;
        first = (first + count) << 1;
        len += 1;
    }
    return false;
}

fn jpeg_idct(coeffs: const i64[:], out: i64[64]&) {
    // Separable integer IDCT, sufficient for album QR sampling.
    var tmp: i64[64] = [0; 64];
    var y: i64 = 0;
    while y < 8
        invariant 0 <= y && y <= 8
        decreases 8 - y
    {
        var x: i64 = 0;
        while x < 8
            invariant 0 <= x && x <= 8
            decreases 8 - x
        {
            var sum: i64 = 0;
            var u: i64 = 0;
            while u < 8
                invariant 0 <= u && u <= 8
                decreases 8 - u
            {
                let cu = if u == 0 { 181 } else { 256 };
                sum += cu * coeffs[y * 8 + u] * jpeg_cos(x, u);
                u += 1;
            }
            tmp[y * 8 + x] = sum / 2048;
            x += 1;
        }
        y += 1;
    }
    var x2: i64 = 0;
    while x2 < 8
        invariant 0 <= x2 && x2 <= 8
        decreases 8 - x2
    {
        var y2: i64 = 0;
        while y2 < 8
            invariant 0 <= y2 && y2 <= 8
            decreases 8 - y2
        {
            var sum: i64 = 0;
            var v: i64 = 0;
            while v < 8
                invariant 0 <= v && v <= 8
                decreases 8 - v
            {
                let cv = if v == 0 { 181 } else { 256 };
                sum += cv * tmp[v * 8 + x2] * jpeg_cos(y2, v);
                v += 1;
            }
            out[y2 * 8 + x2] = sum / 2048;
            y2 += 1;
        }
        x2 += 1;
    }
}

fn jpeg_cos(x: i64, u: i64) -> i64 {
    // cos((2x+1)u pi / 16) scaled by 256, rounded.
    let table: i64[64] = [
        256,256,256,256,256,256,256,256,
        251,213,142,50,-50,-142,-213,-251,
        237,98,-98,-237,-237,-98,98,237,
        213,-50,-251,-142,142,251,50,-213,
        181,-181,-181,181,181,-181,-181,181,
        142,-251,50,213,-213,-50,251,-142,
        98,-237,237,-98,-98,237,-237,98,
        50,-142,213,-251,251,-213,142,-50
    ];
    if x < 0 || x > 7 || u < 0 || u > 7 { return 0; }
    return table[u * 8 + x];
}

fn decode_album(bytes: const u8[:], rgba: u8[>..]&, w: i64&, h: i64&) -> bool {
    rgba.clear(); w = 0; h = 0;
    if bytes.len < 4 || bytes.len > MAX_BYTES { return false; }
    if bytes[0] == 0x89 && bytes[1] == 'P' { return png_decode(bytes, rgba, w, h); }
    if bytes[0] == 0xff && bytes[1] == 0xd8 { return jpeg_decode(bytes, rgba, w, h); }
    return false;
}
