// Pure-K QR decoder for album stills. Zero I/O, zero FFI.
// Supports byte-mode symbols, ECC reconstruction for versions 4-L and 7-L,
// all eight masks, and bounded work on malformed rasters.

namespace qr_decode;

import std;

const MAX_SIDE: i64 = 800;
const MAX_QR: i64 = 57;

fn clampi(v: i64, lo: i64, hi: i64) -> i64 {
    if v < lo { return lo; }
    if v > hi { return hi; }
    return v;
}

fn abs64(v: i64) -> i64 {
    return if v < 0 { 0 - v } else { v };
}

fn gf_mul(x: u8, y: u8) -> u8 {
    var a: i32 = x;
    var b: i32 = y;
    var p: i32 = 0;
    for i in 8 {
        if (b & 1) != 0 { p = p ^ a; }
        b = b >> 1;
        a = a << 1;
        if a >= 256 { a = a ^ 0x11d; }
    }
    return p as! u8;
}

fn gf_pow(x: u8, n: i64) -> u8 {
    var r: u8 = 1;
    if x == 0 { return if n == 0 { 1 } else { 0 }; }
    var e = n % 255;
    if e < 0 { e += 255; }
    for i in e {
        r = gf_mul(r, x);
        let _ = i;
    }
    return r;
}

fn gf_inv(x: u8) -> u8 {
    if x == 0 { return 0; }
    return gf_pow(x, 254);
}

fn downsample(rgba: const u8[:], w: i64, h: i64, out: u8[>..]&, ow: i64&, oh: i64&) -> bool {
    out.clear();
    ow = 0;
    oh = 0;
    if w <= 0 || h <= 0 || rgba.len != w * h * 4 { return false; }
    var tw = w;
    var th = h;
    if w > MAX_SIDE || h > MAX_SIDE {
        if w >= h {
            tw = MAX_SIDE;
            th = h * MAX_SIDE / w;
        } else {
            th = MAX_SIDE;
            tw = w * MAX_SIDE / h;
        }
        if tw < 1 { tw = 1; }
        if th < 1 { th = 1; }
    }
    var y: i64 = 0;
    while y < th
        invariant 0 <= y && y <= th
        decreases th - y
    {
        var x: i64 = 0;
        while x < tw
            invariant 0 <= x && x <= tw
            decreases tw - x
        {
            let x0 = x * w / tw;
            let x1 = (x + 1) * w / tw;
            let y0 = y * h / th;
            let y1 = (y + 1) * h / th;
            var sr: i64 = 0;
            var sg: i64 = 0;
            var sb: i64 = 0;
            var n: i64 = 0;
            var yy = y0;
            while yy < y1 && yy < h
                invariant y0 <= yy && yy <= h
                decreases h - yy
            {
                var xx = x0;
                while xx < x1 && xx < w
                    invariant x0 <= xx && xx <= w
                    decreases w - xx
                {
                    let i = (yy * w + xx) * 4;
                    if i + 3 >= rgba.len { return false; }
                    sr += rgba[i];
                    sg += rgba[i + 1];
                    sb += rgba[i + 2];
                    n += 1;
                    xx += 1;
                }
                yy += 1;
            }
            if n <= 0 { n = 1; }
            out.push((sr / n) as! u8);
            out.push((sg / n) as! u8);
            out.push((sb / n) as! u8);
            out.push(255);
            x += 1;
        }
        y += 1;
    }
    ow = tw;
    oh = th;
    return out.len == tw * th * 4;
}

fn to_gray(rgba: const u8[:], w: i64, h: i64, gray: u8[>..]&) -> bool {
    gray.clear();
    if w <= 0 || h <= 0 || rgba.len != w * h * 4 { return false; }
    let n = w * h;
    for i in n {
        let p = i * 4;
        let y = ((rgba[p] as i64) * 77 + (rgba[p + 1] as i64) * 150 + (rgba[p + 2] as i64) * 29) / 256;
        gray.push(y as! u8);
    }
    return gray.len == n;
}

fn otsu_threshold(gray: const u8[:]) -> u8 {
    var hist: i64[256] = [0; 256];
    for v in gray { hist[v as i64] += 1; }
    let total = gray.len;
    if total <= 0 { return 127; }
    var sum: i64 = 0;
    for i in 256 { sum += i * hist[i]; }
    var sum_b: i64 = 0;
    var w_b: i64 = 0;
    var best: i64 = 0;
    var thresh: i64 = 127;
    var t: i64 = 0;
    while t < 256
        invariant 0 <= t && t <= 256
        decreases 256 - t
    {
        w_b += hist[t];
        if w_b != 0 {
            let w_f = total - w_b;
            if w_f != 0 {
                sum_b += t * hist[t];
                let m_b = sum_b / w_b;
                let m_f = (sum - sum_b) / w_f;
                let diff = m_b - m_f;
                let between = w_b * w_f * diff * diff;
                if between > best {
                    best = between;
                    thresh = t;
                }
            }
        }
        t += 1;
    }
    return thresh as! u8;
}

fn binarize(gray: const u8[:], thresh: u8, bits: u8[>..]&) {
    bits.clear();
    for v in gray { bits.push(if v <= thresh { 1 } else { 0 }); }
}

struct Finder {
    x: i64 = 0,
    y: i64 = 0,
    module: i64 = 0,
}

fn ratio_ok(a: i64, b: i64, c: i64, d: i64, e: i64) -> bool {
    let total = a + b + c + d + e;
    if total < 7 { return false; }
    let unit = total / 7;
    if unit < 1 { return false; }
    let tol = unit;
    return abs64(a - unit) <= tol && abs64(b - unit) <= tol && abs64(c - 3 * unit) <= 3 * tol &&
           abs64(d - unit) <= tol && abs64(e - unit) <= tol;
}

fn confirm_vertical(bits: const u8[:], w: i64, h: i64, x: i64, y: i64, module: i64,
                    cy: i64&, vmod: i64&) -> bool {
    cy = y;
    vmod = module;
    if x < 0 || x >= w || y < 0 || y >= h || module < 1 { return false; }
    if bits[y * w + x] == 0 { return false; }
    var top = y;
    var bot = y;
    for step in h {
        if top > 0 && bits[(top - 1) * w + x] == 1 && (y - top) < module * 3 { top -= 1; }
        if bot + 1 < h && bits[(bot + 1) * w + x] == 1 && (bot - y) < module * 3 { bot += 1; }
        let _ = step;
    }
    let mid_run = bot - top + 1;
    if mid_run < 1 { return false; }
    var above_light: i64 = 0;
    var above_dark: i64 = 0;
    var p = top - 1;
    for step in h {
        if p >= 0 && bits[p * w + x] == 0 && above_light < module * 3 {
            above_light += 1;
            p -= 1;
        }
        let _ = step;
    }
    for step in h {
        if p >= 0 && bits[p * w + x] == 1 && above_dark < module * 3 {
            above_dark += 1;
            p -= 1;
        }
        let _ = step;
    }
    var below_light: i64 = 0;
    var below_dark: i64 = 0;
    p = bot + 1;
    for step in h {
        if p < h && bits[p * w + x] == 0 && below_light < module * 3 {
            below_light += 1;
            p += 1;
        }
        let _ = step;
    }
    for step in h {
        if p < h && bits[p * w + x] == 1 && below_dark < module * 3 {
            below_dark += 1;
            p += 1;
        }
        let _ = step;
    }
    if !ratio_ok(above_dark, above_light, mid_run, below_light, below_dark) { return false; }
    let total = above_dark + above_light + mid_run + below_light + below_dark;
    vmod = total / 7;
    if vmod < 1 { vmod = 1; }
    if abs64(vmod - module) > module { return false; }
    cy = (top + bot) / 2;
    return true;
}

fn remember_finder(found: Finder[>..]&, f: Finder) {
    var merged = false;
    var fi: i64 = 0;
    while fi < found.len
        invariant 0 <= fi && fi <= found.len
        decreases found.len - fi
    {
        if abs64(found[fi].x - f.x) <= f.module * 2 && abs64(found[fi].y - f.y) <= f.module * 2 {
            found[fi].x = (found[fi].x + f.x) / 2;
            found[fi].y = (found[fi].y + f.y) / 2;
            found[fi].module = (found[fi].module + f.module) / 2;
            merged = true;
            break;
        }
        fi += 1;
    }
    if !merged && found.len < 192 { found.push(f); }
}

fn filter_finders(found: Finder[>..]&) {
    if found.len < 3 { return; }
    var modules: i64[>..] = [];
    for f in found { modules.push(f.module); }
    // Insertion sort is bounded by the finder cap.
    var i: i64 = 1;
    while i < modules.len
        invariant 1 <= i && i <= modules.len
        decreases modules.len - i
    {
        let key = modules[i];
        var j = i;
        while j > 0 && modules[j - 1] > key
            invariant 0 <= j && j <= i
            decreases j
        {
            modules[j] = modules[j - 1];
            j -= 1;
        }
        modules[j] = key;
        i += 1;
    }
    let median = modules[modules.len / 2];
    var kept: Finder[>..] = [];
    for f in found {
        if abs64(f.module - median) * 2 <= median + 2 { kept.push(f); }
    }
    if kept.len >= 3 {
        found.clear();
        found.append(kept[..]);
    }
}

fn consider_runs(bits: const u8[:], w: i64, h: i64, y: i64, end_x: i64,
                 r0: i64, r1: i64, r2: i64, r3: i64, r4: i64, oldest_dark: bool,
                 found: Finder[>..]&) {
    if !oldest_dark { return; }
    if !ratio_ok(r0, r1, r2, r3, r4) { return; }
    let total = r0 + r1 + r2 + r3 + r4;
    var module = total / 7;
    if module < 1 { module = 1; }
    let mid = end_x - r4 - r3 - r2 / 2;
    var cy: i64 = 0;
    var vmod: i64 = 0;
    if !confirm_vertical(bits[..], w, h, mid, y, module, cy, vmod) { return; }
    var cx: i64 = 0;
    var hmod: i64 = 0;
    if !confirm_horizontal(bits[..], w, h, mid, cy, vmod, cx, hmod) { return; }
    var f = Finder { .. };
    f.x = cx;
    f.y = cy;
    f.module = (hmod + vmod) / 2;
    if f.module < 1 { f.module = 1; }
    remember_finder(found, f);
}

fn confirm_horizontal(bits: const u8[:], w: i64, h: i64, x: i64, y: i64, module: i64,
                      cx: i64&, hmod: i64&) -> bool {
    cx = x;
    hmod = module;
    if x < 0 || x >= w || y < 0 || y >= h || module < 1 { return false; }
    if bits[y * w + x] == 0 { return false; }
    var left = x;
    var right = x;
    for step in w {
        if left > 0 && bits[y * w + left - 1] == 1 && (x - left) < module * 3 { left -= 1; }
        if right + 1 < w && bits[y * w + right + 1] == 1 && (right - x) < module * 3 { right += 1; }
        let _ = step;
    }
    let mid_run = right - left + 1;
    var left_light: i64 = 0;
    var left_dark: i64 = 0;
    var p = left - 1;
    for step in w {
        if p >= 0 && bits[y * w + p] == 0 && left_light < module * 3 { left_light += 1; p -= 1; }
        let _ = step;
    }
    for step in w {
        if p >= 0 && bits[y * w + p] == 1 && left_dark < module * 3 { left_dark += 1; p -= 1; }
        let _ = step;
    }
    var right_light: i64 = 0;
    var right_dark: i64 = 0;
    p = right + 1;
    for step in w {
        if p < w && bits[y * w + p] == 0 && right_light < module * 3 { right_light += 1; p += 1; }
        let _ = step;
    }
    for step in w {
        if p < w && bits[y * w + p] == 1 && right_dark < module * 3 { right_dark += 1; p += 1; }
        let _ = step;
    }
    if !ratio_ok(left_dark, left_light, mid_run, right_light, right_dark) { return false; }
    let total = left_dark + left_light + mid_run + right_light + right_dark;
    hmod = total / 7;
    if hmod < 1 { hmod = 1; }
    if abs64(hmod - module) > module { return false; }
    cx = (left + right) / 2;
    return true;
}

fn scan_finders(bits: const u8[:], w: i64, h: i64, found: Finder[>..]&) {
    found.clear();
    if w <= 0 || h <= 0 || bits.len != w * h { return; }
    for y in h {
        var r0: i64 = 0;
        var r1: i64 = 0;
        var r2: i64 = 0;
        var r3: i64 = 0;
        var r4: i64 = 0;
        var k0: u8 = 0;
        var k1: u8 = 0;
        var k2: u8 = 0;
        var k3: u8 = 0;
        var k4: u8 = 0;
        var filled: i64 = 0;
        var cur_len: i64 = 0;
        var cur_color: u8 = bits[y * w];
        for x in w {
            let bit = bits[y * w + x];
            if bit == cur_color {
                cur_len += 1;
            } else {
                r0 = r1; r1 = r2; r2 = r3; r3 = r4; r4 = cur_len;
                k0 = k1; k1 = k2; k2 = k3; k3 = k4; k4 = cur_color;
                if filled < 5 { filled += 1; }
                if filled == 5 {
                    consider_runs(bits[..], w, h, y, x, r0, r1, r2, r3, r4, k0 != 0, found);
                }
                cur_color = bit;
                cur_len = 1;
            }
        }
        r0 = r1; r1 = r2; r2 = r3; r3 = r4; r4 = cur_len;
        k0 = k1; k1 = k2; k2 = k3; k3 = k4; k4 = cur_color;
        if filled < 5 { filled += 1; }
        if filled == 5 {
            consider_runs(bits[..], w, h, y, w, r0, r1, r2, r3, r4, k0 != 0, found);
        }
    }
}

fn dist2(a: Finder, b: Finder) -> i64 {
    let dx = a.x - b.x;
    let dy = a.y - b.y;
    return dx * dx + dy * dy;
}

fn pick_corners(found: const Finder[:], tl: Finder&, tr: Finder&, bl: Finder&) -> bool {
    if found.len < 3 { return false; }
    var best_span: i64 = -1;
    var best_cost: i64 = 9223372036854775807;
    var chosen = false;
    var a: i64 = 0;
    while a < found.len
        invariant 0 <= a && a <= found.len
        decreases found.len - a
    {
        var b = a + 1;
        while b < found.len
            invariant a < b && b <= found.len
            decreases found.len - b
        {
            var c = b + 1;
            while c < found.len
                invariant b < c && c <= found.len
                decreases found.len - c
            {
                var corners: Finder[3] = [found[a], found[b], found[c]];
                var k: i64 = 0;
                while k < 3
                    invariant 0 <= k && k <= 3
                    decreases 3 - k
                {
                    let o1 = (k + 1) % 3;
                    let o2 = (k + 2) % 3;
                    let vx1 = corners[o1].x - corners[k].x;
                    let vy1 = corners[o1].y - corners[k].y;
                    let vx2 = corners[o2].x - corners[k].x;
                    let vy2 = corners[o2].y - corners[k].y;
                    let leg1 = vx1 * vx1 + vy1 * vy1;
                    let leg2 = vx2 * vx2 + vy2 * vy2;
                    if leg1 >= 64 && leg2 >= 64 {
                        let dot = abs64(vx1 * vx2 + vy1 * vy2);
                        let leg_delta = abs64(leg1 - leg2);
                        let mod_delta = abs64(corners[0].module - corners[1].module) +
                                        abs64(corners[1].module - corners[2].module) +
                                        abs64(corners[0].module - corners[2].module);
                        let shorter = if leg1 < leg2 { leg1 } else { leg2 };
                        // Reject triples whose legs differ by more than about 35% or whose angle is far from square.
                        if leg_delta * 8 <= shorter * 3 && dot * 4 <= shorter && mod_delta <= 6 {
                            let cost = leg_delta + dot + mod_delta * 32;
                            if cost * 16 <= shorter {
                                var trial_tl = corners[k];
                                var trial_tr = corners[o1];
                                var trial_bl = corners[o2];
                                if trial_tr.x < trial_bl.x || (trial_tr.x == trial_bl.x && trial_tr.y > trial_bl.y) {
                                    let tmp = trial_tr; trial_tr = trial_bl; trial_bl = tmp;
                                }
                                if trial_tr.y > trial_bl.y + trial_tl.module && abs64(trial_tr.x - trial_tl.x) < abs64(trial_bl.x - trial_tl.x) {
                                    let tmp = trial_tr; trial_tr = trial_bl; trial_bl = tmp;
                                }
                                let side = estimate_side(trial_tl, trial_tr, trial_bl);
                                if (side == 33 || side == 45) && (shorter > best_span || (shorter == best_span && cost < best_cost)) {
                                    best_span = shorter;
                                    best_cost = cost;
                                    tl = trial_tl;
                                    tr = trial_tr;
                                    bl = trial_bl;
                                    chosen = true;
                                }
                            }
                        }
                    }
                    k += 1;
                }
                c += 1;
            }
            b += 1;
        }
        a += 1;
    }
    return chosen && tl.module > 0 && tr.module > 0 && bl.module > 0 && dist2(tr, bl) > dist2(tl, tr);
}

fn sample_modules(bits: const u8[:], w: i64, h: i64, tl: Finder, tr: Finder, bl: Finder,
                  side: i64, grid: u8[>..]&) -> bool {
    grid.clear();
    if side < 21 || side > MAX_QR { return false; }
    let brx = tr.x + bl.x - tl.x;
    let bry = tr.y + bl.y - tl.y;
    var my: i64 = 0;
    while my < side
        invariant 0 <= my && my <= side
        decreases side - my
    {
        var mx: i64 = 0;
        while mx < side
            invariant 0 <= mx && mx <= side
            decreases side - mx
        {
            // Finder centers sit on modules 3 and side-4, not on the outer modules.
            let den = side - 7;
            let u = mx - 3;
            let v = my - 3;
            let topx = tl.x * den + (tr.x - tl.x) * u;
            let topy = tl.y * den + (tr.y - tl.y) * u;
            let botx = bl.x * den + (brx - bl.x) * u;
            let boty = bl.y * den + (bry - bl.y) * u;
            let px = (topx * (den - v) + botx * v) / (den * den);
            let py = (topy * (den - v) + boty * v) / (den * den);
            let sx = clampi(px, 0, w - 1);
            let sy = clampi(py, 0, h - 1);
            grid.push(bits[sy * w + sx]);
            mx += 1;
        }
        my += 1;
    }
    return grid.len == side * side;
}

fn alignment_centers(version: i64, out: i64[>..]&) {
    out.clear();
    if version <= 1 { return; }
    if version == 2 { out.push(6); out.push(18); return; }
    if version == 3 { out.push(6); out.push(22); return; }
    if version == 4 { out.push(6); out.push(26); return; }
    if version == 5 { out.push(6); out.push(30); return; }
    if version == 6 { out.push(6); out.push(34); return; }
    if version == 7 { out.push(6); out.push(22); out.push(38); return; }
    out.push(6);
    out.push(17 + 4 * version - 7);
}

fn is_function(side: i64, x: i64, y: i64) -> bool {
    if x < 0 || y < 0 || x >= side || y >= side { return true; }
    if x <= 8 && y <= 8 { return true; }
    if x >= side - 8 && y <= 8 { return true; }
    if x <= 8 && y >= side - 8 { return true; }
    if x == 6 || y == 6 { return true; }
    let version = (side - 17) / 4;
    if version >= 7 {
        if (x >= side - 11 && y <= 5) || (y >= side - 11 && x <= 5) { return true; }
    }
    var centers: i64[>..] = [];
    alignment_centers(version, centers);
    var i: i64 = 0;
    while i < centers.len
        invariant 0 <= i && i <= centers.len
        decreases centers.len - i
    {
        var j: i64 = 0;
        while j < centers.len
            invariant 0 <= j && j <= centers.len
            decreases centers.len - j
        {
            let cx = centers[i];
            let cy = centers[j];
            let skip = (cx <= 8 && cy <= 8) || (cx >= side - 8 && cy <= 8) || (cx <= 8 && cy >= side - 8);
            if !skip && abs64(x - cx) <= 2 && abs64(y - cy) <= 2 { return true; }
            j += 1;
        }
        i += 1;
    }
    return false;
}

fn mask_bit(mask: i64, x: i64, y: i64) -> bool {
    if mask == 0 { return (x + y) % 2 == 0; }
    if mask == 1 { return y % 2 == 0; }
    if mask == 2 { return x % 3 == 0; }
    if mask == 3 { return (x + y) % 3 == 0; }
    if mask == 4 { return (y / 2 + x / 3) % 2 == 0; }
    if mask == 5 { return (x * y) % 2 + (x * y) % 3 == 0; }
    if mask == 6 { return ((x * y) % 2 + (x * y) % 3) % 2 == 0; }
    return ((x + y) % 2 + (x * y) % 3) % 2 == 0;
}

fn bch_format(data: i64) -> i64 {
    var d = data << 10;
    var g: i64 = 0x537;
    var i: i64 = 4;
    while i >= 0
        invariant i >= -1 && i <= 4
        decreases i + 1
    {
        if ((d >> (i + 10)) & 1) != 0 { d = d ^ (g << i); }
        i -= 1;
    }
    return ((data << 10) | d) ^ 0x5412;
}

fn decode_format(bits: i64, ecc: i64&, mask: i64&) -> bool {
    var best: i64 = 99;
    var best_data: i64 = -1;
    var data: i64 = 0;
    while data < 32
        invariant 0 <= data && data <= 32
        decreases 32 - data
    {
        let code = bch_format(data);
        var diff: i64 = 0;
        var b: i64 = 0;
        while b < 15
            invariant 0 <= b && b <= 15
            decreases 15 - b
        {
            if (((code >> b) & 1) != ((bits >> b) & 1)) { diff += 1; }
            b += 1;
        }
        if diff < best {
            best = diff;
            best_data = data;
        }
        data += 1;
    }
    if best > 3 || best_data < 0 { return false; }
    ecc = best_data >> 3;
    mask = best_data & 7;
    return true;
}

fn read_format(grid: const u8[:], side: i64, ecc: i64&, mask: i64&) -> bool {
    var bits: i64 = 0;
    var i: i64 = 0;
    while i < 15
        invariant 0 <= i && i <= 15
        decreases 15 - i
    {
        var bit: u8 = 0;
        if i < 6 { bit = grid[i * side + 8]; }
        else if i < 8 { bit = grid[(i + 1) * side + 8]; }
        else if i == 8 { bit = grid[8 * side + 7]; }
        else { bit = grid[8 * side + 14 - i]; }
        if bit != 0 { bits = bits | (1 << i); }
        i += 1;
    }
    var bits2: i64 = 0;
    i = 0;
    while i < 15
        invariant 0 <= i && i <= 15
        decreases 15 - i
    {
        var bit: u8 = 0;
        if i < 8 { bit = grid[8 * side + side - 1 - i]; }
        else { bit = grid[(side - 15 + i) * side + 8]; }
        if bit != 0 { bits2 = bits2 | (1 << i); }
        i += 1;
    }
    if decode_format(bits, ecc, mask) { return true; }
    return decode_format(bits2, ecc, mask);
}

fn extract_bits(grid: const u8[:], side: i64, mask: i64, bits_out: u8[>..]&) {
    bits_out.clear();
    var upwards = true;
    let stripes = side / 2;
    for stripe in stripes {
        let edge = side - 1 - stripe * 2;
        let right = if edge <= 6 { edge - 1 } else { edge };
        for row in side {
            let y = if upwards { side - row - 1 } else { row };
            for col in 2 {
                let x = right - col;
                if !is_function(side, x, y) {
                    var value = grid[y * side + x];
                    if mask_bit(mask, x, y) { value = value ^ 1; }
                    bits_out.push(value);
                }
            }
        }
        upwards = !upwards;
    }
}

fn bits_to_words(bits: const u8[:], words: u8[>..]&) {
    words.clear();
    var i: i64 = 0;
    while i + 8 <= bits.len
        invariant 0 <= i && i <= bits.len
        decreases bits.len - i
    {
        var v: u8 = 0;
        var b: i64 = 0;
        while b < 8
            invariant 0 <= b && b <= 8
            decreases 8 - b
        {
            v = (v << 1) | bits[i + b];
            b += 1;
        }
        words.push(v);
        i += 8;
    }
}

fn rs_syndromes(cw: const u8[:], nsym: i64, syn: u8[>..]&) -> bool {
    syn.clear();
    var i: i64 = 0;
    var all_zero = true;
    while i < nsym
        invariant 0 <= i && i <= nsym
        decreases nsym - i
    {
        var s: u8 = 0;
        for c in cw { s = gf_mul(s, gf_pow(2, i)) ^ c; }
        syn.push(s);
        if s != 0 { all_zero = false; }
        i += 1;
    }
    return all_zero;
}

fn rs_decode_block(cw: u8[>..]&, nsym: i64) -> bool {
    var syn: u8[>..] = [];
    if rs_syndromes(cw[..], nsym, syn) { return true; }
    // Berlekamp-Massey
    var C: u8[>..] = [];
    var B: u8[>..] = [];
    C.push(1);
    B.push(1);
    var L: i64 = 0;
    var m: i64 = 1;
    var b: u8 = 1;
    var n: i64 = 0;
    while n < nsym
        invariant 0 <= n && n <= nsym
        decreases nsym - n
    {
        var d = syn[n];
        var i: i64 = 1;
        let lim = if L < 0 { 0 } else { if L > 32 { 32 } else { L } };
        while i <= lim
            invariant 1 <= i && i <= lim + 1
            decreases lim + 1 - i
        {
            if i < C.len && n - i >= 0 { d = d ^ gf_mul(C[i], syn[n - i]); }
            i += 1;
        }
        if d == 0 {
            m += 1;
        } else if 2 * L <= n {
            var T: u8[>..] = [];
            T.append(C[..]);
            let coef = gf_mul(d, gf_inv(b));
            while C.len < B.len + m { C.push(0); }
            var j: i64 = 0;
            while j < B.len
                invariant 0 <= j && j <= B.len
                decreases B.len - j
            {
                C[j + m] = C[j + m] ^ gf_mul(coef, B[j]);
                j += 1;
            }
            L = n + 1 - L;
            B.clear();
            B.append(T[..]);
            b = d;
            m = 1;
        } else {
            let coef = gf_mul(d, gf_inv(b));
            while C.len < B.len + m { C.push(0); }
            var j: i64 = 0;
            while j < B.len
                invariant 0 <= j && j <= B.len
                decreases B.len - j
            {
                C[j + m] = C[j + m] ^ gf_mul(coef, B[j]);
                j += 1;
            }
            m += 1;
        }
        n += 1;
    }
    if L <= 0 { return false; }
    // Chien search
    var err_pos: i64[>..] = [];
    var loc: i64 = 0;
    while loc < cw.len
        invariant 0 <= loc && loc <= cw.len
        decreases cw.len - loc
    {
        var sum: u8 = 0;
        var k: i64 = 0;
        while k < C.len
            invariant 0 <= k && k <= C.len
            decreases C.len - k
        {
            sum = sum ^ gf_mul(C[k], gf_pow(2, k * loc));
            k += 1;
        }
        // Evaluate at alpha^{-loc} = alpha^{255-loc}
        sum = 0;
        k = 0;
        let root_pow = (255 - (loc % 255)) % 255;
        while k < C.len
            invariant 0 <= k && k <= C.len
            decreases C.len - k
        {
            sum = sum ^ gf_mul(C[k], gf_pow(2, (k * root_pow) % 255));
            k += 1;
        }
        if sum == 0 { err_pos.push(cw.len - 1 - loc); }
        loc += 1;
    }
    if err_pos.len != L { return false; }
    // Forney: compute error magnitudes via Gaussian-less direct solve for small L.
    // Use erasure-style: for each error position, brute is too slow; apply polynomial derivative.
    var omega: u8[>..] = [];
    // Omega = S * Lambda mod x^nsym
    var si: i64 = 0;
    while si < nsym
        invariant 0 <= si && si <= nsym
        decreases nsym - si
    {
        var v: u8 = 0;
        var t: i64 = 0;
        while t <= si
            invariant 0 <= t && t <= si + 1
            decreases si + 1 - t
        {
            let lam = if t < C.len { C[t] } else { 0 };
            v = v ^ gf_mul(lam, syn[si - t]);
            t += 1;
        }
        omega.push(v);
        si += 1;
    }
    var e: i64 = 0;
    while e < err_pos.len
        invariant 0 <= e && e <= err_pos.len
        decreases err_pos.len - e
    {
        let pos = err_pos[e];
        if pos < 0 || pos >= cw.len { return false; }
        let xinv_pow = (pos % 255);
        // Xi = alpha^{pos} if pos from the right... use standard: error locator root at X = alpha^{n-1-pos}
        let power = (cw.len - 1 - pos) % 255;
        var x: u8 = gf_pow(2, power);
        var xinv: u8 = gf_inv(x);
        var num: u8 = 0;
        var oi: i64 = 0;
        while oi < omega.len
            invariant 0 <= oi && oi <= omega.len
            decreases omega.len - oi
        {
            num = num ^ gf_mul(omega[oi], gf_pow(xinv, oi));
            oi += 1;
        }
        var den: u8 = 0;
        var li: i64 = 1;
        while li < C.len
            invariant 1 <= li && li <= C.len + 1
            decreases C.len - li
        {
            if (li % 2) == 1 { den = den ^ gf_mul(C[li], gf_pow(xinv, li - 1)); }
            li += 1;
        }
        if den == 0 { return false; }
        let mag = gf_mul(num, gf_inv(den));
        cw[pos] = cw[pos] ^ mag;
        e += 1;
        let _ = xinv_pow;
    }
    var syn2: u8[>..] = [];
    return rs_syndromes(cw[..], nsym, syn2);
}

fn deinterleave_v4(words: const u8[:], data: u8[>..]&) -> bool {
    data.clear();
    if words.len < 100 { return false; }
    var cw: u8[>..] = [];
    var i: i64 = 0;
    while i < 100
        invariant 0 <= i && i <= 100
        decreases 100 - i
    {
        cw.push(words[i]);
        i += 1;
    }
    if !rs_decode_block(cw, 20) { return false; }
    i = 0;
    while i < 80
        invariant 0 <= i && i <= 80
        decreases 80 - i
    {
        data.push(cw[i]);
        i += 1;
    }
    return true;
}

fn deinterleave_v7(words: const u8[:], data: u8[>..]&) -> bool {
    data.clear();
    if words.len < 196 { return false; }
    var b0: u8[>..] = [];
    var b1: u8[>..] = [];
    var i: i64 = 0;
    while i < 78
        invariant 0 <= i && i <= 78
        decreases 78 - i
    {
        b0.push(words[i * 2]);
        b1.push(words[i * 2 + 1]);
        i += 1;
    }
    i = 0;
    while i < 20
        invariant 0 <= i && i <= 20
        decreases 20 - i
    {
        b0.push(words[156 + i * 2]);
        b1.push(words[156 + i * 2 + 1]);
        i += 1;
    }
    if !rs_decode_block(b0, 20) || !rs_decode_block(b1, 20) { return false; }
    i = 0;
    while i < 78
        invariant 0 <= i && i <= 78
        decreases 78 - i
    {
        data.push(b0[i]);
        i += 1;
    }
    i = 0;
    while i < 78
        invariant 0 <= i && i <= 78
        decreases 78 - i
    {
        data.push(b1[i]);
        i += 1;
    }
    return true;
}

fn parse_byte_mode(data: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if data.len < 2 { return false; }
    var bits: u8[>..] = [];
    for v in data {
        var b: i64 = 7;
        while b >= 0
            invariant b >= -1 && b <= 7
            decreases b + 1
        {
            bits.push((v >> b) & 1);
            b -= 1;
        }
    }
    if bits.len < 12 { return false; }
    let mode = (bits[0] << 3) | (bits[1] << 2) | (bits[2] << 1) | bits[3];
    if mode != 4 { return false; }
    var length: i64 = 0;
    var i: i64 = 0;
    while i < 8
        invariant 0 <= i && i <= 8
        decreases 8 - i
    {
        length = (length << 1) | bits[4 + i];
        i += 1;
    }
    if length < 1 || length > 256 { return false; }
    if 12 + length * 8 > bits.len { return false; }
    i = 0;
    while i < length
        invariant 0 <= i && i <= length
        decreases length - i
    {
        var v: u8 = 0;
        var b: i64 = 0;
        while b < 8
            invariant 0 <= b && b <= 8
            decreases 8 - b
        {
            v = (v << 1) | bits[12 + i * 8 + b];
            b += 1;
        }
        if v < 0x20 && v != '\t' { return false; }
        out.push(v);
        i += 1;
    }
    return out.len == length;
}

fn isqrt(n: i64) -> i64 {
    if n <= 0 { return 0; }
    var x = n;
    var y = (x + 1) / 2;
    var steps: i64 = 0;
    while y < x && steps < 64
        invariant steps >= 0 && steps <= 64
        decreases 64 - steps
    {
        x = y;
        y = (x + n / x) / 2;
        steps += 1;
    }
    return x;
}

fn estimate_side(tl: Finder, tr: Finder, bl: Finder) -> i64 {
    let dx = tr.x - tl.x;
    let dy = tr.y - tl.y;
    let dist = isqrt(dx * dx + dy * dy);
    var module = (tl.module + tr.module + bl.module) / 3;
    if module < 1 { module = 1; }
    var side = dist / module + 7;
    // Snap to 17+4v
    if side < 21 { side = 21; }
    let version = (side - 17 + 2) / 4;
    side = 17 + 4 * version;
    if side > MAX_QR { return 0; }
    return side;
}

fn decode_qr_rgba(rgba: const u8[:], w: i64, h: i64, out: u8[>..]&) -> bool {
    out.clear();
    if w < 21 || h < 21 || w > 4096 || h > 4096 { return false; }
    if rgba.len != w * h * 4 { return false; }
    var scaled: u8[>..] = [];
    var sw: i64 = 0;
    var sh: i64 = 0;
    if !downsample(rgba, w, h, scaled, sw, sh) { return false; }
    var gray: u8[>..] = [];
    if !to_gray(scaled[..], sw, sh, gray) { return false; }
    let thresh = otsu_threshold(gray[..]);
    var bits: u8[>..] = [];
    binarize(gray[..], thresh, bits);
    var found: Finder[>..] = [];
    scan_finders(bits[..], sw, sh, found);
    filter_finders(found);
    var tl = Finder { .. };
    var tr = Finder { .. };
    var bl = Finder { .. };
    if !pick_corners(found[..], tl, tr, bl) { return false; }
    var side = estimate_side(tl, tr, bl);
    if side == 0 { return false; }
    var grid: u8[>..] = [];
    if !sample_modules(bits[..], sw, sh, tl, tr, bl, side, grid) { return false; }
    var ecc: i64 = 0;
    var mask: i64 = 0;
    if !read_format(grid[..], side, ecc, mask) {
        // Encoder always writes L/mask 0; still try that pair if BCH fails on a clean render.
        ecc = 1;
        mask = 0;
    }
    var payload_bits: u8[>..] = [];
    extract_bits(grid[..], side, mask, payload_bits);
    var words: u8[>..] = [];
    bits_to_words(payload_bits[..], words);
    var data: u8[>..] = [];
    var ok = false;
    if side == 33 { ok = deinterleave_v4(words[..], data); }
    else if side == 45 { ok = deinterleave_v7(words[..], data); }
    if !ok { return false; }
    return parse_byte_mode(data[..], out);
}
