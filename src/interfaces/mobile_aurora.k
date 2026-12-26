// KChat Mobile Interface Layer: Pure-K Procedural Aurora & Splash Intro Engine.
// Faithfully unifies KChat Desktop's signature atmospheric craft (brand.k + ui.k) on Android & iOS:
// - Portrait-optimized KCode/KChat pixel-decode sunrise intro shader (render_intro_bg)
// - Portrait-optimized obsidian organza-silk aurora login backdrop (render_auth_bg)
// - PC-aligned iridescent violet/coral/periwinkle silk Heat-Flow CTA capsule shader (render_heat_pill)
// - Staggered constellation easing & choreography math (zero kgpui / WebView dependencies).

namespace mobile_aurora;

import std;
import math;

const BG_W:   i32 = 96;
const BG_H:   i32 = 176;
const HEAT_W: i32 = 108;
const HEAT_H: i32 = 22;

const STAGE_REVEAL: i32 = 0; // 0..1.7s pixel-decode wave & constellation fly-in
const STAGE_READY:  i32 = 1; // >=1.7s CTA interactive & ambient floating drift
const STAGE_LEAVE:  i32 = 2; // 520ms obsidian convergence handoff to Auth
const STAGE_DONE:   i32 = 3; // Handoff finished

fn clamp_alpha_byte(a: i32) -> u32
    ensures upper: result <= 255
{
    if a < 0 { return 0; }
    if a > 255 { return 255; }
    return a as! u32;
}

fn compute_intro_stage(elapsed_ms: i64, leaving: bool, leave_elapsed_ms: i64) -> i32
    requires non_neg_elapsed: elapsed_ms >= 0
    requires non_neg_leave: leave_elapsed_ms >= 0
    ensures valid_stage: result >= STAGE_REVEAL && result <= STAGE_DONE
    ensures done_when_settled: !(leaving && leave_elapsed_ms >= 520) || result == STAGE_DONE
{
    if leaving {
        if leave_elapsed_ms >= 520 { return STAGE_DONE; }
        return STAGE_LEAVE;
    }
    if elapsed_ms >= 1650 { return STAGE_READY; }
    return STAGE_REVEAL;
}

fn hf_clamp(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { return lo; }
    if v > hi { return hi; }
    return v;
}

fn hf_fract(v: f32) -> f32 {
    return v - (floor(v as f64) as f32);
}

fn hf_smooth(e0: f32, e1: f32, x: f32) -> f32 {
    let t = hf_clamp((x - e0) / (e1 - e0), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

fn hf_mix(a: f32, b: f32, t: f32) -> f32 {
    return a + (b - a) * t;
}

fn hf_hash(x: f32, y: f32) -> f32 {
    var px = hf_fract(x * 123.34);
    var py = hf_fract(y * 456.21);
    let d = px * (px + 45.32) + py * (py + 45.32);
    px += d;
    py += d;
    return hf_fract(px * py);
}

fn hf_noise(x: f32, y: f32) -> f32 {
    let ix = floor(x as f64) as f32;
    let iy = floor(y as f64) as f32;
    var fx = x - ix;
    var fy = y - iy;
    fx = fx * fx * (3.0 - 2.0 * fx);
    fy = fy * fy * (3.0 - 2.0 * fy);
    let a = hf_hash(ix, iy);
    let b = hf_hash(ix + 1.0, iy);
    let c = hf_hash(ix, iy + 1.0);
    let d = hf_hash(ix + 1.0, iy + 1.0);
    return hf_mix(hf_mix(a, b, fx), hf_mix(c, d, fx), fy);
}

fn hf_fbm(x0: f32, y0: f32) -> f32 {
    var x = x0;
    var y = y0;
    var v: f32 = 0.0;
    var a: f32 = 0.58;
    for _ in 3 {
        v += a * hf_noise(x, y);
        let nx = (0.82 * x + 0.57 * y) * 1.86 + 8.17;
        let ny = (-0.57 * x + 0.82 * y) * 1.86 + 8.17;
        x = nx;
        y = ny;
        a *= 0.48;
    }
    return v;
}

fn hf_byte(v: f32) -> u8 {
    let c = hf_clamp(v, 0.0, 1.0) * 255.0 + 0.5;
    if c <= 0.0 { return 0; }
    if c >= 255.0 { return 255; }
    return c as! u8;
}

fn ease_out4(u: f32) -> f32 {
    let t = 1.0 - hf_clamp(u, 0.0, 1.0);
    let t2 = t * t;
    return 1.0 - t2 * t2;
}

fn ease_out_expo(u: f32) -> f32 {
    let c = hf_clamp(u, 0.0, 1.0);
    if c >= 0.999 { return 1.0; }
    return 1.0 - (pow(2.0, (-10.0 * c) as f64) as f32);
}

fn intro_tile_alpha(t_sec: f32, lp: f32, idx: i32) -> f32 {
    let delays: f32[7] = [0.42, 0.58, 0.70, 0.82, 0.92, 1.02, 1.12];
    let d = if idx >= 0 && idx < 7 { delays[idx] } else { 0.75 };
    let enter = ease_out4((t_sec - d) / 0.72);
    let leave_fade = 1.0 - hf_clamp(lp * 1.55, 0.0, 1.0);
    return enter * leave_fade;
}

fn intro_cta_alpha(t_sec: f32, lp: f32) -> f32 {
    let enter = ease_out_expo((t_sec - 1.65) / 0.65);
    let leave_fade = 1.0 - hf_clamp(lp * 2.2, 0.0, 1.0);
    return enter * leave_fade;
}

// Portrait-optimized KChat first-launch splash backdrop:
// - 0..1.8s: ragged pixel-block decode curtain sweeps upward from deep obsidian night
// - 0.5..3.0s: cobalt blue-hour -> KChat dawn horizon + rose-magenta & sapphire silk ribbons
// - leave_p 0..1: converges smoothly to obsidian #090A0E for zero-flash handoff into Auth.
fn render_intro_bg(t_sec: f32, leave_p: f32, ptr_x: f32, ptr_y: f32, out: u8[>..]&) {
    let tw = BG_W as i64;
    let th = BG_H as i64;
    let need = tw * th * 4;
    if out.len != need { out.resize(need, 0); }

    let inv_w = 1.0 / (tw as f32);
    let inv_h = 1.0 / (th as f32);
    let t = if t_sec < 0.0 { 0.0 } else { t_sec };
    let lp = hf_clamp(leave_p, 0.0, 1.0);
    let lp_ease = lp * lp * (3.0 - 2.0 * lp);

    let sweep_u = hf_clamp(t / 1.85, 0.0, 1.0);
    let sweep_ease = 1.0 - (1.0 - sweep_u) * (1.0 - sweep_u) * (1.0 - sweep_u);
    let front: f32 = sweep_ease * 1.38;
    let blue_h = hf_smooth(0.35, 1.65, t);
    let sunrise = hf_smooth(1.10, 2.65, t);
    let pan_x = (0.03 - 0.05 * hf_clamp(t / 8.0, 0.0, 1.0)) + (ptr_x - 0.5) * 0.04;
    let pan_y = (ptr_y - 0.5) * 0.025;

    for ix in tw {
        let u = (ix + 0.5) * inv_w;
        let bx = (ix / 3) as f32;
        let col_rag = (hf_hash(bx, 11.3) - 0.5) * 0.14 + 0.035 * (sin((bx * 0.50 + t * 1.2) as f64) as f32);
        let u_pan = u + pan_x;
        let w_arc0 = 0.64 - 0.10 * (sin((u_pan * 3.14159) as f64) as f32) + 0.022 * (sin((u_pan * 6.8 + t * 0.55) as f64) as f32) + pan_y;
        let w_arc1 = 0.55 - 0.08 * (cos((u_pan * 2.8 - 0.6) as f64) as f32) + 0.018 * (sin((u_pan * 5.6 - t * 0.48) as f64) as f32) + pan_y * 0.7;
        let w_arc2 = 0.75 - 0.07 * (sin((u_pan * 4.0 + 0.9) as f64) as f32) + 0.016 * (cos((u_pan * 5.2 + t * 0.62) as f64) as f32) - pan_y * 0.6;
        let left_warm = hf_smooth(0.78, 0.08, u);
        let right_cool = hf_smooth(0.22, 0.92, u);
        let dx_c = (u - 0.5) * 1.2;
        let dx_c2 = dx_c * dx_c;
        let hor_r = 0.15 + 0.25 * left_warm;
        let hor_g = 0.09 + 0.11 * left_warm + 0.07 * right_cool;
        let hor_b = 0.22 + 0.24 * right_cool;
        let r0_k = 0.34 + 0.66 * blue_h;
        let r1_k = 0.28 + 0.72 * sunrise;
        let r2_k = 0.22 + 0.78 * sunrise;
        let r0_r = 0.08 + 0.15 * left_warm;
        let r1_r = 0.24 * left_warm;
        let r1_g = 0.11 * left_warm + 0.14 * right_cool;
        let r1_b = 0.20 + 0.30 * right_cool;
        let r2_g = 0.15 * right_cool;

        for iy in th {
            let v = (iy + 0.5) * inv_h;
            let by = (iy / 4) as f32;
            let cell_h = hf_hash(bx, by);
            let y_up = 1.0 - v;
            let edge = front + col_rag + (cell_h - 0.5) * 0.11;
            let rev = hf_smooth(edge + 0.22, edge - 0.06, y_up);
            let band = hf_smooth(edge + 0.20, edge + 0.04, y_up) * hf_smooth(edge - 0.10, edge + 0.02, y_up);

            // Base twilight night sky (#070912 -> #0f1630)
            var r: f32 = hf_mix(0.028, 0.058, v);
            var g: f32 = hf_mix(0.034, 0.086, v);
            var b: f32 = hf_mix(0.066, 0.195, v);

            // Blue-hour cobalt glow
            let bh_glow = blue_h * (0.34 + 0.66 * hf_smooth(0.10, 0.88, v));
            r += bh_glow * 0.045;
            g += bh_glow * 0.118;
            b += bh_glow * 0.350;

            // Dawn horizon glow
            let hor_d = v - 0.72;
            let horizon = sunrise / (1.0 + hor_d * hor_d * 20.0);
            r += horizon * hor_r;
            g += horizon * hor_g;
            b += horizon * hor_b;

            // Flowing optical silk filaments
            let d0 = v - w_arc0;
            let d1 = v - w_arc1;
            let d2 = v - w_arc2;
            let rib0 = r0_k / (1.0 + d0 * d0 * 165.0);
            let rib1 = r1_k / (1.0 + d1 * d1 * 240.0);
            let rib2 = r2_k / (1.0 + d2 * d2 * 200.0);

            r += rib0 * r0_r + rib1 * r1_r + rib2 * 0.06;
            g += rib0 * 0.16 + rib1 * r1_g + rib2 * r2_g;
            b += rib0 * 0.44 + rib1 * r1_b + rib2 * 0.38;

            // Center calm vignette behind headline
            let dy_c = (v - 0.46) * 1.6;
            let calm = 1.0 - 0.32 / (1.0 + (dx_c2 + dy_c * dy_c) * 4.2);
            r *= calm;
            g *= calm;
            b *= calm;

            // Pixel-decode shimmer curtain
            let cell_shimmer = band * (0.45 + 0.55 * hf_hash(bx + 3.1, by + (floor((t * 9.0) as f64) as f32) * 0.13));
            r = hf_mix(0.024, r, rev) + cell_shimmer * 0.14;
            g = hf_mix(0.028, g, rev) + cell_shimmer * 0.22;
            b = hf_mix(0.052, b, rev) + cell_shimmer * 0.48;

            if lp_ease > 0.001 {
                r = hf_mix(r, 0.036, lp_ease);
                g = hf_mix(g, 0.038, lp_ease);
                b = hf_mix(b, 0.052, lp_ease);
            }

            r = r / (1.0 + r * 0.52);
            g = g / (1.0 + g * 0.52);
            b = b / (1.0 + b * 0.52);
            let grain = (hf_hash(ix, iy) - 0.5) * 0.007;

            let off = (iy * tw + ix) * 4;
            out[off]     = hf_byte(r + grain);
            out[off + 1] = hf_byte(g + grain);
            out[off + 2] = hf_byte(b + grain);
            out[off + 3] = 255;
        }
    }

    // 22 subtle twilight stars in upper & lower sky (masked out of headline band v in 0.38..0.60)
    let star_vis = (1.0 - lp_ease) * hf_smooth(0.15, 0.85, t);
    if star_vis > 0.05 {
        for m in 22 {
            let mf = m as f32;
            let su = hf_fract(mf * 0.3819 + 0.07);
            let sv = 0.05 + hf_fract(mf * 0.6180 + 0.19) * 0.30;
            let twk = (0.35 + 0.65 * (sin((t * (1.4 + (m % 5) * 0.35) + mf * 2.9) as f64) as f32)) * star_vis * 0.56;
            if twk <= 0.05 { continue; }
            let cx = (su * tw) as! i64;
            let cy = (sv * th) as! i64;
            if cx >= 1 && cx < tw - 1 && cy >= 1 && cy < th - 1 {
                let off = (cy * tw + cx) * 4;
                out[off]     = hf_byte((out[off] / 255.0) + twk * 0.78);
                out[off + 1] = hf_byte((out[off + 1] / 255.0) + twk * 0.86);
                out[off + 2] = hf_byte((out[off + 2] / 255.0) + twk);
            }
        }
    }
}

// Portrait-optimized obsidian organza-silk aurora for KChat Mobile Auth screen:
// Exact visual sibling of Desktop brand::render_auth_bg — deep velvety obsidian #090A0E center
// framed by warm rose-magenta + amber-gold folded silk (upper/left) & electric sapphire + ice-cyan
// optical waves (lower/right), keeping hero logo, tagline & thumb-zone CTA razor-legible.
fn render_auth_bg(t_sec: f32, ptr_x: f32, ptr_y: f32, out: u8[>..]&) {
    let tw = BG_W as i64;
    let th = BG_H as i64;
    let need = tw * th * 4;
    if out.len != need { out.resize(need, 0); }

    let t = t_sec;
    let px_shift = (ptr_x - 0.5) * 0.045;
    let py_shift = (ptr_y - 0.5) * 0.030;
    let inv_w = 1.0 / (tw as f32);
    let inv_h = 1.0 / (th as f32);

    // 10 portrait-tuned interlaced organza silk folds:
    // 0..4: upper-left warm rose-magenta & amber-gold silk ("Humans")
    // 5..9: lower-right electric sapphire & ice-cyan optical waves ("Intelligence")
    var ry: f32[10] = [0.0; 10];
    var r_env: f32[10] = [0.0; 10];
    let r_veil: f32[10]  = [160.0, 210.0, 145.0, 220.0, 260.0, 165.0, 205.0, 150.0, 230.0, 270.0];
    let r_sharp: f32[10] = [9500.0, 12500.0, 8200.0, 13000.0, 15000.0, 10000.0, 12500.0, 8800.0, 14000.0, 16500.0];
    let r_side: f32[10]  = [1.0, -1.0, 1.0, -1.0, 1.0, 1.0, -1.0, 1.0, -1.0, 1.0];

    for ix in tw {
        let u = (ix + 0.5) * inv_w;
        let ul = u + px_shift;
        let ur = (1.0 - u) - px_shift;

        // Portrait diagonal framing: warm ribbons rich on left/top-left; cool ribbons rich on right/bottom-right
        let l_main = hf_smooth(0.86, 0.0, u);
        let l_sub  = hf_smooth(0.76, 0.0, u);
        let r_main = hf_smooth(0.14, 1.0, u);
        let r_sub  = hf_smooth(0.24, 1.0, u);

        // Warm upper/mid-left organza S-curves sweeping diagonally from top-left
        ry[0] = 0.20 + 0.14 * u + 0.075 * (sin((ul * 4.4 - t * 0.42 + 0.30) as f64) as f32) + py_shift;
        ry[1] = 0.25 + 0.12 * u + 0.068 * (sin((ul * 3.9 - t * 0.36 + 1.25) as f64) as f32) + py_shift * 1.1;
        ry[2] = 0.15 + 0.16 * u + 0.080 * (sin((ul * 3.5 - t * 0.32 + 2.40) as f64) as f32) + py_shift * 0.85;
        ry[3] = 0.30 + 0.10 * u + 0.062 * (cos((ul * 4.8 - t * 0.44 + 2.05) as f64) as f32) + py_shift * 1.2;
        ry[4] = 0.54 + 0.06 * u + 0.055 * (sin((ul * 4.2 - t * 0.35 + 3.15) as f64) as f32) + py_shift * 0.9;

        // Cool mid/lower-right optical silk counter-curves sweeping around bottom-right
        ry[5] = 0.62 - 0.12 * (1.0 - u) + 0.072 * (sin((ur * 4.3 - t * 0.46 + 0.85) as f64) as f32) - py_shift;
        ry[6] = 0.68 - 0.10 * (1.0 - u) + 0.064 * (sin((ur * 3.8 - t * 0.39 + 1.95) as f64) as f32) - py_shift * 1.1;
        ry[7] = 0.74 - 0.14 * (1.0 - u) + 0.070 * (cos((ur * 3.6 - t * 0.33 + 3.30) as f64) as f32) - py_shift * 0.85;
        ry[8] = 0.57 - 0.09 * (1.0 - u) + 0.058 * (sin((ur * 5.0 - t * 0.43 + 2.65) as f64) as f32) - py_shift * 1.2;
        ry[9] = 0.82 - 0.08 * (1.0 - u) + 0.050 * (cos((ur * 4.6 - t * 0.48 + 0.25) as f64) as f32) - py_shift * 0.9;

        for k in 5 {
            let sh_l = 0.68 + 0.32 * (sin((u * 5.2 - t * 0.74 + k * 1.23) as f64) as f32);
            let base_l = if k < 2 { l_main * 0.94 } else { l_sub * 0.84 };
            r_env[k] = base_l * sh_l;
            let sh_r = 0.68 + 0.32 * (sin(((1.0 - u) * 5.4 - t * 0.80 + k * 1.31) as f64) as f32);
            let base_r = if k < 2 { r_main * 0.98 } else { r_sub * 0.88 };
            r_env[k + 5] = base_r * sh_r;
        }

        let neb_l = l_sub * (0.032 + 0.010 * (sin((t * 0.40 + u * 2.0) as f64) as f32));
        let neb_r = r_sub * (0.040 + 0.012 * (cos((t * 0.37 + (1.0 - u) * 2.1) as f64) as f32));
        let dx_c = (u - 0.5) * 1.35;
        let dx_c2 = dx_c * dx_c;

        for iy in th {
            let v = (iy + 0.5) * inv_h;
            let dy_hero = (v - 0.36) * 1.8;
            let dy_cta = (v - 0.80) * 2.1;
            let hero_calm = 1.0 - 0.66 / (1.0 + (dx_c2 + dy_hero * dy_hero) * 4.2);
            let cta_calm  = 1.0 - 0.48 / (1.0 + (dx_c2 + dy_cta * dy_cta) * 4.8);
            let wm = hero_calm * cta_calm;

            let v_neb_l = 1.0 / (1.0 + (v - 0.28) * (v - 0.28) * 7.0);
            let v_neb_r = 1.0 / (1.0 + (v - 0.68) * (v - 0.68) * 6.0);

            // Deep obsidian floor (#090a0e)
            var r: f32 = 0.035 + neb_l * v_neb_l * 1.45;
            var g: f32 = 0.037 + neb_l * v_neb_l * 0.30 + neb_r * v_neb_r * 0.52;
            var b: f32 = 0.052 + neb_l * v_neb_l * 0.72 + neb_r * v_neb_r * 1.85;

            var rose_v: f32 = 0.0; var rose_e: f32 = 0.0;
            var gold_v: f32 = 0.0; var gold_e: f32 = 0.0;
            for k in 5 {
                let e = r_env[k];
                if e <= 0.0001 { continue; }
                let d = v - ry[k];
                let d2 = d * d;
                let w_mul = if d * r_side[k] > 0.0 { r_veil[k] } else { r_veil[k] * 6.5 };
                let veil = e / (1.0 + d2 * w_mul);
                let edge = e / (1.0 + d2 * r_sharp[k]);
                if k < 3 { rose_v += veil; rose_e += edge; }
                else { gold_v += veil; gold_e += edge; }
            }
            r += (rose_v * 0.24 + rose_e * 0.62 + gold_v * 0.26 + gold_e * 0.68) * wm;
            g += (rose_v * 0.072 + rose_e * 0.26 + gold_v * 0.135 + gold_e * 0.40) * wm;
            b += (rose_v * 0.155 + rose_e * 0.44 + gold_v * 0.065 + gold_e * 0.22) * wm;

            var saph_v: f32 = 0.0; var saph_e: f32 = 0.0;
            var cyan_v: f32 = 0.0; var cyan_e: f32 = 0.0;
            for k in 5..10 {
                let e = r_env[k];
                if e <= 0.0001 { continue; }
                let d = v - ry[k];
                let d2 = d * d;
                let w_mul = if d * r_side[k] > 0.0 { r_veil[k] } else { r_veil[k] * 6.5 };
                let veil = e / (1.0 + d2 * w_mul);
                let edge = e / (1.0 + d2 * r_sharp[k]);
                if k < 8 { saph_v += veil; saph_e += edge; }
                else { cyan_v += veil; cyan_e += edge; }
            }
            r += (saph_v * 0.042 + saph_e * 0.24 + cyan_v * 0.068 + cyan_e * 0.42) * wm;
            g += (saph_v * 0.110 + saph_e * 0.45 + cyan_v * 0.160 + cyan_e * 0.64) * wm;
            b += (saph_v * 0.300 + saph_e * 0.80 + cyan_v * 0.305 + cyan_e * 0.90) * wm;

            r = r / (1.0 + r * 0.56);
            g = g / (1.0 + g * 0.56);
            b = b / (1.0 + b * 0.56);
            let grain = (hf_hash(ix, iy) - 0.5) * 0.007;

            let off = (iy * tw + ix) * 4;
            out[off]     = hf_byte(r + grain);
            out[off + 1] = hf_byte(g + grain);
            out[off + 2] = hf_byte(b + grain);
            out[off + 3] = 255;
        }
    }

    // 18 subtle starlight glints along the upper-left & mid-right silk ribbons (strictly above CTA zone v < 0.72)
    for m in 18 {
        let mf = m as f32;
        let cool = (m % 2) != 0;
        let speed: f32 = 0.018 + (m % 5) * 0.005;
        let prog = hf_fract(mf * 0.237 + t * speed);
        let u = if cool { 0.94 - prog * 0.40 } else { 0.06 + prog * 0.40 };
        let v_base = if cool { 0.48 + hf_fract(mf * 0.618 + 0.11) * 0.20 } else { 0.12 + hf_fract(mf * 0.618 + 0.11) * 0.26 };
        let v = v_base + 0.018 * (sin((t * 0.60 + mf * 2.3) as f64) as f32);
        // Keep a clean halo around the centered KChat logo + wordmark
        if u > 0.24 && u < 0.76 && v > 0.22 && v < 0.54 { continue; }
        let fade = hf_smooth(0.0, 0.20, prog) * hf_smooth(1.0, 0.70, prog);
        let twk = (0.45 + 0.55 * (sin((t * 2.1 + mf * 3.7) as f64) as f32)) * fade * 0.50;
        if twk <= 0.05 { continue; }
        let cx = (u * tw) as! i64;
        let cy = (v * th) as! i64;
        if cx >= 1 && cx < tw - 1 && cy >= 1 && cy < th - 1 {
            let off = (cy * tw + cx) * 4;
            let ar = if cool { twk * 0.62 } else { twk * 1.00 };
            let ag = if cool { twk * 0.84 } else { twk * 0.78 };
            let ab = if cool { twk * 1.00 } else { twk * 0.58 };
            out[off]     = hf_byte((out[off] / 255.0) + ar);
            out[off + 1] = hf_byte((out[off + 1] / 255.0) + ag);
            out[off + 2] = hf_byte((out[off + 2] / 255.0) + ab);
        }
    }
}

// PC-aligned isotropic 2D FBM Silk-Mesh Heat-Flow CTA capsule (exact Desktop brand.k flow + hover
// reactivity in sRGB space: velvety amethyst-violet / orchid-rose / soft coral-peach / powdery sky-periwinkle,
// zero fake horizontal banding, zero dark blotches, premultiplied RGBA for Android Skia & iOS CoreGraphics).
fn render_heat_pill(t_sec: f32, ptr_x: f32, ptr_y: f32, hover: f32, pressed: bool, alpha_mul: f32, out: u8[>..]&) {
    let tw = HEAT_W as i64;
    let th = HEAT_H as i64;
    let need = tw * th * 4;
    if out.len != need { out.resize(need, 0); }

    let wf = tw as f32;
    let hf = th as f32;
    let aspect: f32 = 5.5;
    let hov = hf_clamp(hover, 0.0, 1.0);
    let t = t_sec * (0.40 + hov * 0.28);
    let px_p = (ptr_x - 0.5) * aspect;
    let py_p = ptr_y - 0.5;
    let shade: f32 = if pressed { 0.86 } else { 1.0 };
    let am_f = hf_clamp(alpha_mul, 0.0, 1.0);
    let am_b = hf_byte(am_f);
    // Premultiply RGB by alpha for Android Skia ARGB_8888 & iOS CoreGraphics premultiplied RGBA
    let pm = shade * am_f;

    for iy in th {
        let fy = (iy as f32) + 0.5;
        let uv_y = 1.0 - fy / hf;
        let py = uv_y - 0.5;
        // Pure white top-edge glass sheen (top ~2px, matching Desktop brand.k top_spec — zero color banding!)
        let top_spec = hf_smooth(0.84, 1.0, uv_y) * 0.08;

        for ix in tw {
            let fx = (ix as f32) + 0.5;
            let off = (iy * tw + ix) * 4;
            if am_b == 0 {
                out[off] = 0; out[off + 1] = 0; out[off + 2] = 0; out[off + 3] = 0;
                continue;
            }
            let uv_x = fx / wf;
            let px = (uv_x - 0.5) * aspect;
            // True 2D isotropic FBM domain warp matching Desktop brand.k (swirls organically top-to-bottom!)
            let wx = hf_fbm(px * 0.82 + t * 0.36, py * 0.82 - t * 0.28);
            let wy = hf_fbm(px * 0.96 - t * 0.24 + 4.7, py * 0.96 + t * 0.34 + 4.7);
            let fpx = px * 0.70 + wx * 1.62 + 0.22 * t;
            let fpy = py * 0.70 + wy * 1.62 - 0.36 * t;
            let w1 = 0.5 + 0.5 * (sin((fpx * 2.5 + fpy * 2.1 + wx * 1.5) as f64) as f32);
            let w2 = 0.5 + 0.5 * (cos((fpx * 1.8 - fpy * 2.7 - wy * 1.4) as f64) as f32);
            let caustic = w1 * 0.54 + w2 * 0.46;
            let field = caustic * 0.64 + hf_fbm(fpx * 0.92, fpy * 0.92) * 0.36;

            let dpx = px - px_p;
            let dpy = py - py_p;
            let ptr_heat = (exp((-(dpx * dpx + dpy * dpy) * 1.9) as f64) as f32) * (0.10 + hov * 0.30);
            let heat = hf_clamp((field - 0.27) * 1.85 + ptr_heat, 0.0, 1.0);

            let t1 = hf_smooth(0.08, 0.32, heat);
            let t2 = hf_smooth(0.30, 0.54, heat);
            let t3 = hf_smooth(0.52, 0.75, heat);
            let t4 = hf_smooth(0.73, 0.94, heat);
            // Powdery velvet PC palette: amethyst -> orchid-rose -> warm rose-coral -> soft peach-coral -> soft periwinkle
            var r = hf_mix(0.48, 0.70, t1);
            var g = hf_mix(0.21, 0.27, t1);
            var b = hf_mix(0.57, 0.49, t1);
            r = hf_mix(r, 0.87, t2); g = hf_mix(g, 0.43, t2); b = hf_mix(b, 0.45, t2);
            r = hf_mix(r, 0.95, t3); g = hf_mix(g, 0.56, t3); b = hf_mix(b, 0.45, t3);
            r = hf_mix(r, 0.45, t4); g = hf_mix(g, 0.61, t4); b = hf_mix(b, 0.90, t4);

            out[off]     = hf_byte(hf_clamp(r + top_spec, 0.0, 1.0) * pm);
            out[off + 1] = hf_byte(hf_clamp(g + top_spec, 0.0, 1.0) * pm);
            out[off + 2] = hf_byte(hf_clamp(b + top_spec, 0.0, 1.0) * pm);
            out[off + 3] = am_b;
        }
    }
}
