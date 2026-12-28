// KChat Mobile Interface Layer: Cinematic Splash Intro, Desktop-Unified Obsidian Aurora Auth & Server Settings.
// Unifies KChat Desktop's atmospheric craft (pixel-decode dawn intro + 7 floating liquid-glass constellation
// tiles + obsidian organza-silk aurora + PC-aligned iridescent Heat-Flow CTA capsule) with mobile portrait ergonomics.

namespace mobile_ui_auth;

import std;
import src.domain.message;
import src.domain.mobile_motion;
import src.application.chat_state;
import src.interfaces.mobile_kmob;
import src.interfaces.mobile_host;
import src.interfaces.mobile_theme;
import src.interfaces.mobile_aurora;
import src.infrastructure.device_vault;
import src.infrastructure.preferences;

fn draw_intro_tile_icon(fb: mobile_kmob::FrameBuilder&, idx: i32, cx: i32, cy: i32, alpha_u: u32) {
    if idx == 1 {
        mobile_theme::draw_tab_icon(fb, 0, cx, cy, mobile_kmob::rgba(0x7aa7ff, alpha_u), true);
    } else if idx == 2 {
        mobile_theme::draw_translate_icon(fb, cx, cy, mobile_kmob::rgba(0xc4a7ff, alpha_u));
    } else if idx == 3 {
        mobile_theme::draw_voice_wave_icon(fb, cx, cy, mobile_kmob::rgba(0x4ade80, alpha_u));
    } else if idx == 4 {
        mobile_theme::draw_tab_icon(fb, 1, cx, cy, mobile_kmob::rgba(0xfb7185, alpha_u), true);
    } else if idx == 5 {
        mobile_theme::draw_shield_icon(fb, cx, cy, mobile_kmob::rgba(0xfbbf24, alpha_u));
    } else {
        mobile_theme::draw_sparkle_icon(fb, cx, cy, mobile_kmob::rgba(0x7dd3fc, alpha_u));
    }
}

// Draw centered CTA label + optically centered vector right chevron matching PC KChat glyph rhythm
fn draw_cta_label_with_chevron(fb: mobile_kmob::FrameBuilder&, x: i32, y: i32, w: i32, h: i32,
                               label: const u8[:], rtl: bool, alpha_u: u32) {
    var tw: i32 = 0; var th: i32 = 0;
    mobile_host::measure_text(label, 15, 600, w - 40, tw, th);
    let gap: i32 = 8;
    let chev_w: i32 = 6;
    let tot_w = tw + gap + chev_w;
    let lx = x + (w - tot_w) / 2;
    let cy = y + h / 2 - 1;
    let sh_a = (alpha_u * 58) / 100;
    let sh_c = mobile_kmob::rgba(0x230837, sh_a);
    let fg_c = mobile_kmob::rgba(0xffffff, alpha_u);
    mobile_kmob::text(fb, lx, y + 1, tw + 2, h, label, 15, 600, sh_c, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    mobile_kmob::text(fb, lx, y, tw + 2, h, label, 15, 600, fg_c, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    let ch_x = lx + tw + gap + 2;
    mobile_kmob::line(fb, ch_x - 2, cy - 5 + 1, ch_x + 3, cy + 1, 19, sh_c);
    mobile_kmob::line(fb, ch_x + 3, cy + 1, ch_x - 2, cy + 5 + 1, 19, sh_c);
    mobile_kmob::line(fb, ch_x - 2, cy - 5, ch_x + 3, cy, 19, fg_c);
    mobile_kmob::line(fb, ch_x + 3, cy, ch_x - 2, cy + 5, 19, fg_c);
}

// =========================================================================
// 1. Cinematic First-Launch / Replayable Splash Intro (Portrait Optimized)
// =========================================================================

fn render_intro_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                       st: const chat_state::KChatState&, ui: const mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let dt_ms = if ui.now_ms > ui.intro_started_ms { ui.now_ms - ui.intro_started_ms } else { 0 };
    let t: f32 = dt_ms / 1000.0;
    let l_ms = if ui.intro_leaving && ui.now_ms > ui.intro_leave_ms { ui.now_ms - ui.intro_leave_ms } else { 0 };
    let lp: f32 = if ui.intro_leaving { mobile_aurora::hf_clamp(l_ms / 520.0, 0.0, 1.0) } else { 0.0 };
    let leave_fade: f32 = 1.0 - mobile_aurora::hf_clamp(lp * 1.8, 0.0, 1.0);
    let leave_out: f32 = lp * lp;

    // 1. Live Procedural Dawn Pixel-Decode Backdrop (edge-to-edge under transparent status/nav bars)
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x090a0e));
    if ui.bg_uploaded {
        mobile_kmob::image(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::AUTH_BG_IMAGE_ID, mobile_kmob::FIT_COVER);
    }

    let safe_h = ui.h - ui.safe_top - ui.safe_bottom;
    let wf = ui.w as f32;
    let hf = safe_h as f32;
    let top_f = ui.safe_top as f32;

    // 2. 7 Floating Liquid-Glass Constellation Tiles: [0] Hero Official KChat Logo + [1..6] 52dp Glass Cards
    // Tight portrait trajectory (fly_x <= 36dp, clamped >= 16dp from edges) guarantees ZERO viewport clipping!
    let rel_x: f32[7] = [ 0.00, -0.32,  0.32, -0.35,  0.35, -0.29,  0.29];
    let rel_y: f32[7] = [ 0.27,  0.16,  0.17,  0.32,  0.33,  0.76,  0.74];
    let sizes: f32[7] = [ 80.0,  52.0,  52.0,  52.0,  52.0,  52.0,  52.0];
    let fly_x: f32[7] = [  0.0, -32.0,  32.0, -36.0,  36.0, -28.0,  28.0];
    let fly_y: f32[7] = [-46.0, -32.0, -36.0,   8.0, -10.0,  46.0,  42.0];
    let dly:   f32[7] = [ 0.36,  0.50,  0.60,  0.70,  0.80,  0.90,  1.00];
    let dr_dx: f32[7] = [  0.0,   3.2,  -3.0,   2.8,  -3.2,   2.6,  -2.8];
    let dr_dy: f32[7] = [ -5.0,  -7.0,  -6.5,  -6.0,  -7.5,  -6.0,  -6.8];
    let freq:  f32[7] = [ 0.72,  0.62,  0.68,  0.58,  0.66,  0.54,  0.64];

    for i in 7 {
        let u = (t - dly[i]) / 0.68;
        let e = mobile_aurora::ease_out4(u);
        let a = mobile_aurora::intro_tile_alpha(t, lp, i as! i32);
        if a > 0.04 {
            let sc: f32 = 0.76 + 0.24 * e - 0.10 * leave_out;
            let sz_f = sizes[i] * sc;
            let sz: i32 = sz_f as! i32;
            let drift_t = if t > dly[i] + 0.40 { t - (dly[i] + 0.40) } else { 0.0 };
            let phase = (i as f32) * 1.17;
            let dx = dr_dx[i] * (sin((drift_t * freq[i] + phase) as f64) as f32);
            let dy = dr_dy[i] * (0.5 - 0.5 * (cos((drift_t * freq[i] * 0.92 + phase) as f64) as f32));
            let cx_f = wf * (0.5 + rel_x[i]) + fly_x[i] * (1.0 - e) + fly_x[i] * 0.35 * leave_out + dx;
            let cy_f = top_f + hf * rel_y[i] + fly_y[i] * (1.0 - e) + fly_y[i] * 0.35 * leave_out + dy;
            var tx: i32 = (cx_f - sz_f * 0.5) as! i32;
            if tx < 16 { tx = 16; }
            if tx + sz > ui.w - 16 { tx = ui.w - 16 - sz; }
            let ty: i32 = (cy_f - sz_f * 0.5) as! i32;
            let rad: i32 = (sz * 25) / 100;
            let alpha_u = mobile_aurora::clamp_alpha_byte((a * 255.0) as! i32);

            if i == 0 {
                // Hero Official Full-Bleed KChat Logo with subtle cobalt glow & specular rim
                let sh_a = mobile_aurora::clamp_alpha_byte((a * 120.0) as! i32);
                mobile_kmob::shadow(fb, tx + 3, ty + 7, sz - 6, sz - 4, rad, 16, mobile_kmob::rgba(0x142c82, sh_a));
                if ui.logo_uploaded {
                    mobile_kmob::image(fb, tx, ty, sz, sz, rad, mobile_kmob::APP_ICON_IMAGE_ID, mobile_kmob::FIT_COVER);
                } else {
                    mobile_kmob::rect_grad(fb, tx, ty, sz, sz, rad, p.primary, p.primary_deep);
                    mobile_kmob::text(fb, tx, ty, sz, sz, "K", 36, 700, mobile_kmob::rgba(0xffffff, alpha_u), mobile_kmob::ALIGN_CENTER, true, false, true);
                }
                mobile_kmob::rect(fb, tx, ty, sz, sz, rad, 0, mobile_kmob::rgba(0xffffff, mobile_aurora::clamp_alpha_byte((a * 42.0) as! i32)), 1);
            } else {
                // True Luminous Dark Liquid-Glass Card (shows dawn aurora bleeding through!)
                let glass_fill = mobile_kmob::rgba(0x161d3a, mobile_aurora::clamp_alpha_byte((a * 172.0) as! i32));
                let glass_rim  = mobile_kmob::rgba(0xffffff, mobile_aurora::clamp_alpha_byte((a * 86.0) as! i32));
                let sh_a = mobile_aurora::clamp_alpha_byte((a * 72.0) as! i32);
                mobile_kmob::shadow(fb, tx + 2, ty + 5, sz - 4, sz - 2, rad, 12, mobile_kmob::rgba(0x05091c, sh_a));
                mobile_kmob::rect(fb, tx, ty, sz, sz, rad, glass_fill, glass_rim, 1);
                draw_intro_tile_icon(fb, i as! i32, tx + sz / 2, ty + sz / 2, alpha_u);
            }
        }
    }

    // 3. Staggered 3-Part Editorial Headline (tight 0px-gap continuous CJK "连接人与智能"!)
    let title_y: i32 = ui.safe_top + (safe_h * 43) / 100;
    let w0_e = mobile_aurora::ease_out_expo((t - 1.10) / 0.68);
    let w1_e = mobile_aurora::ease_out_expo((t - 1.24) / 0.68);
    let w2_e = mobile_aurora::ease_out_expo((t - 1.38) / 0.68);
    let w0_a = mobile_aurora::clamp_alpha_byte((w0_e * leave_fade * 255.0) as! i32);
    let w1_a = mobile_aurora::clamp_alpha_byte((w1_e * leave_fade * 255.0) as! i32);
    let w2_a = mobile_aurora::clamp_alpha_byte((w2_e * leave_fade * 255.0) as! i32);
    let w0_dy: i32 = ((1.0 - w0_e) * 16.0) as! i32;
    let w1_dy: i32 = ((1.0 - w1_e) * 16.0) as! i32;
    let w2_dy: i32 = ((1.0 - w2_e) * 16.0) as! i32;

    if st.lang == message::LANG_FA {
        if w0_a > 4 {
            let fa_h = message::tr(false, "Connecting Humans & Intelligence", "连接人与智能");
            mobile_kmob::text(fb, 24, title_y + w0_dy + 1, ui.w - 48, 48, fa_h, 24, 700, mobile_kmob::rgba(0x02030c, w0_a / 4), mobile_kmob::ALIGN_CENTER, true, true, true);
            mobile_kmob::text(fb, 24, title_y + w0_dy, ui.w - 48, 48, fa_h, 24, 700, mobile_kmob::rgba(0xf4f6ff, w0_a), mobile_kmob::ALIGN_CENTER, true, true, true);
        }
    } else if zh {
        // Measure exact platform font widths (PingFang SC on iOS, Noto Sans CJK on Android) -> 0px gap!
        let h_pt: i32 = 34;
        var mw0: i32 = 68; var mw1: i32 = 68; var mw2: i32 = 68; var mh: i32 = 46;
        mobile_host::measure_text("连接", h_pt, 700, 200, mw0, mh);
        mobile_host::measure_text("人与", h_pt, 700, 200, mw1, mh);
        mobile_host::measure_text("智能", h_pt, 700, 200, mw2, mh);
        let sw0: i32 = if mw0 >= 40 && mw0 <= 96 { mw0 } else { 68 };
        let sw1: i32 = if mw1 >= 40 && mw1 <= 96 { mw1 } else { 68 };
        let sw2: i32 = if mw2 >= 40 && mw2 <= 96 { mw2 } else { 68 };
        let start_x: i32 = (ui.w - (sw0 + sw1 + sw2)) / 2;
        if w0_a > 4 {
            mobile_kmob::text(fb, start_x, title_y + w0_dy + 1, sw0 + 2, 46, "连接", h_pt, 700, mobile_kmob::rgba(0x02030c, w0_a / 4), mobile_kmob::ALIGN_LEFT, true, false, true);
            mobile_kmob::text(fb, start_x, title_y + w0_dy, sw0 + 2, 46, "连接", h_pt, 700, mobile_kmob::rgba(0xf4f6ff, w0_a), mobile_kmob::ALIGN_LEFT, true, false, true);
        }
        if w1_a > 4 {
            mobile_kmob::text(fb, start_x + sw0, title_y + w1_dy + 1, sw1 + 2, 46, "人与", h_pt, 700, mobile_kmob::rgba(0x02030c, w1_a / 4), mobile_kmob::ALIGN_LEFT, true, false, true);
            mobile_kmob::text(fb, start_x + sw0, title_y + w1_dy, sw1 + 2, 46, "人与", h_pt, 700, mobile_kmob::rgba(0xf4f6ff, w1_a), mobile_kmob::ALIGN_LEFT, true, false, true);
        }
        if w2_a > 4 {
            mobile_kmob::text(fb, start_x + sw0 + sw1, title_y + w2_dy + 1, sw2 + 2, 46, "智能", h_pt, 700, mobile_kmob::rgba(0x02030c, w2_a / 4), mobile_kmob::ALIGN_LEFT, true, false, true);
            mobile_kmob::text(fb, start_x + sw0 + sw1, title_y + w2_dy, sw2 + 2, 46, "智能", h_pt, 700, mobile_kmob::rgba(0xb4c2ff, w2_a), mobile_kmob::ALIGN_LEFT, true, false, true);
        }
    } else {
        let h_pt: i32 = 28;
        let w0: i32 = 114; let w1: i32 = 96; let w2: i32 = 62;
        let start_x: i32 = (ui.w - (w0 + w1 + w2)) / 2;
        if w0_a > 4 {
            mobile_kmob::text(fb, start_x, title_y + w0_dy + 1, w0, 44, "Connect", h_pt, 700, mobile_kmob::rgba(0x02030c, w0_a / 4), mobile_kmob::ALIGN_CENTER, true, false, true);
            mobile_kmob::text(fb, start_x, title_y + w0_dy, w0, 44, "Connect", h_pt, 700, mobile_kmob::rgba(0xf4f6ff, w0_a), mobile_kmob::ALIGN_CENTER, true, false, true);
        }
        if w1_a > 4 {
            mobile_kmob::text(fb, start_x + w0, title_y + w1_dy + 1, w1, 44, "People", h_pt, 700, mobile_kmob::rgba(0x02030c, w1_a / 4), mobile_kmob::ALIGN_CENTER, true, false, true);
            mobile_kmob::text(fb, start_x + w0, title_y + w1_dy, w1, 44, "People", h_pt, 700, mobile_kmob::rgba(0xf4f6ff, w1_a), mobile_kmob::ALIGN_CENTER, true, false, true);
        }
        if w2_a > 4 {
            mobile_kmob::text(fb, start_x + w0 + w1, title_y + w2_dy + 1, w2, 44, "& AI", h_pt, 700, mobile_kmob::rgba(0x02030c, w2_a / 4), mobile_kmob::ALIGN_CENTER, true, false, true);
            mobile_kmob::text(fb, start_x + w0 + w1, title_y + w2_dy, w2, 44, "& AI", h_pt, 700, mobile_kmob::rgba(0xb4c2ff, w2_a), mobile_kmob::ALIGN_CENTER, true, false, true);
        }
    }

    // High-contrast WCAG AAA subtitle (rgba(255,255,255,228))
    let sub_a = mobile_aurora::clamp_alpha_byte((mobile_aurora::ease_out_expo((t - 1.44) / 0.62) * leave_fade * 228.0) as! i32);
    if sub_a > 4 {
        let sub_l = message::tr(zh, "KChat · Intelligent Native Messaging", "KChat · 纯 K 原生智能通信");
        mobile_kmob::text(fb, 24, title_y + 52, ui.w - 48, 22, sub_l, 13, 400, mobile_kmob::rgba(0xffffff, sub_a), mobile_kmob::ALIGN_CENTER, true, rtl, true);
    }

    // 4. Desktop-Aligned Sculpted Heat-Flow CTA Capsule ("开始使用 >") with tactile press inset
    let cta_af = mobile_aurora::intro_cta_alpha(t, lp);
    if cta_af > 0.02 {
        let cta_w: i32 = 240;
        let cta_h: i32 = 50;
        let cta_u = mobile_aurora::ease_out_expo((t - 1.65) / 0.65);
        let cta_press = mobile_theme::is_pressed(ui, mobile_theme::ACT_INTRO_ENTER);
        let pdx: i32 = if cta_press { 2 } else { 0 };
        let pdy: i32 = if cta_press { 1 } else { 0 };
        let cta_x = (ui.w - cta_w) / 2 + pdx;
        let cta_y: i32 = title_y + 92 + ((1.0 - cta_u) * 14.0) as! i32 + pdy;
        let draw_w = cta_w - pdx * 2;
        let draw_h = cta_h - pdy * 2;
        let cta_a = mobile_aurora::clamp_alpha_byte((cta_af * 255.0) as! i32);
        let sh_a = mobile_aurora::clamp_alpha_byte((cta_af * 120.0) as! i32);
        mobile_kmob::shadow(fb, cta_x + 6, cta_y + 6, draw_w - 12, draw_h - 4, 25, 16, mobile_kmob::rgba(0x000000, sh_a));
        if ui.heat_uploaded {
            mobile_kmob::image(fb, cta_x, cta_y, draw_w, draw_h, 25, mobile_kmob::HEAT_PILL_IMAGE_ID, mobile_kmob::FIT_STRETCH);
        } else {
            mobile_kmob::rect_grad(fb, cta_x, cta_y, draw_w, draw_h, 25, mobile_kmob::rgba(0xb2447e, cta_a), mobile_kmob::rgba(0x7a3692, cta_a));
        }
        mobile_kmob::rect(fb, cta_x, cta_y, draw_w, draw_h, 25, 0, mobile_kmob::rgba(0xffffff, mobile_aurora::clamp_alpha_byte((cta_af * 108.0) as! i32)), 1);
        let cta_l = message::tr(zh, "Get Started", "开始使用");
        draw_cta_label_with_chevron(fb, cta_x, cta_y, draw_w, draw_h, cta_l, rtl, cta_a);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_INTRO_ENTER, 0, cta_x - 8, cta_y - 6, cta_w + 16, cta_h + 12, mobile_kmob::ROLE_BUTTON, "intro_start", cta_l);
    }

    // 5. Top-Right Frosted Glass Skip Pill (34dp visual / 48dp hit target, unified with Login top bar!)
    let skip_af = mobile_aurora::hf_clamp((t - 0.15) / 0.35, 0.0, 1.0) * leave_fade;
    if skip_af > 0.02 {
        let sk_w: i32 = 66;
        let sk_h: i32 = 34;
        let sk_x: i32 = if rtl { 16 } else { ui.w - 16 - sk_w };
        let sk_y: i32 = ui.safe_top + 10;
        let sk_bg = mobile_kmob::rgba(0x161822, mobile_aurora::clamp_alpha_byte((skip_af * 188.0) as! i32));
        let sk_rim = mobile_kmob::rgba(0xffffff, mobile_aurora::clamp_alpha_byte((skip_af * 40.0) as! i32));
        let sk_fg = mobile_kmob::rgba(0xe2e6f5, mobile_aurora::clamp_alpha_byte((skip_af * 255.0) as! i32));
        let sk_l = message::tr(zh, "Skip", "跳过");
        mobile_kmob::rect(fb, sk_x, sk_y, sk_w, sk_h, 17, sk_bg, sk_rim, 1);
        mobile_kmob::text(fb, sk_x, sk_y, sk_w, sk_h, sk_l, 12, 500, sk_fg, mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_INTRO_ENTER, 0, sk_x - 8, sk_y - 7, sk_w + 16, 48, mobile_kmob::ROLE_BUTTON, "intro_skip", sk_l);
    }
}

// =========================================================================
// 2. Desktop-Unified Obsidian Organza-Silk Aurora Login Screen (Mobile Optimized)
// =========================================================================

fn render_auth_screen(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                      st: const chat_state::KChatState&, ui: const mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let mgn: i32 = 24;
    let cw = ui.w - mgn * 2;

    // 1. Live Procedural Obsidian Organza-Silk Aurora Backdrop (#090A0E floor)
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x090a0e));
    if ui.bg_uploaded {
        mobile_kmob::image(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::AUTH_BG_IMAGE_ID, mobile_kmob::FIT_COVER);
    }

    // 2. Clean Floating Top-Right Dark-Glass Language Pill (34dp visual / 48dp hit target)
    let gy = ui.safe_top + 10;
    let glass_bg = mobile_kmob::rgba(0x161822, 186);
    let glass_rim = mobile_kmob::rgba(0xffffff, 38);

    let cur_lang = mobile_theme::lang_short_label(st.lang);
    var lw: i32 = 0; var lh: i32 = 0;
    mobile_host::measure_text(cur_lang, 12, 500, 110, lw, lh);
    let lp_w: i32 = lw + 26;
    let lp_x: i32 = if rtl { 16 } else { ui.w - 16 - lp_w };
    mobile_kmob::rect(fb, lp_x, gy, lp_w, 34, 17, glass_bg, glass_rim, 1);
    mobile_kmob::text(fb, lp_x, gy, lp_w, 34, cur_lang, 12, 500, mobile_kmob::rgba(0xe8ebf5), mobile_kmob::ALIGN_CENTER, true, st.lang == message::LANG_FA, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_LANG_SHEET, 0, lp_x - 6, gy - 7, lp_w + 12, 48, mobile_kmob::ROLE_BUTTON, "auth_lang_btn", cur_lang);

    // 3. Desktop-Unified Hero Brand + Sculpted MetaMask CTA Centerpiece (mobile thumb-zone balanced at 29% safe_h)
    let safe_h = ui.h - ui.safe_top - ui.safe_bottom;
    var cy = ui.safe_top + (safe_h * 29) / 100;
    if cy < ui.safe_top + 92 { cy = ui.safe_top + 92; }
    let editing = st.device_form && !st.wallet_pending;
    let compact = editing && ui.kb_height > 0;
    let local_wallet_exists = device_vault::exists(preferences::directory(), trim(st.in_server[..]), trim(st.in_org[..]), "android");
    if st.device_form { cy = ui.safe_top + (if compact { 52 } else { safe_h * 14 / 100 }); }
    let logo_sz: i32 = if compact { 44 } else { 84 };
    let lx = (ui.w - logo_sz) / 2;
    mobile_kmob::shadow(fb, lx + 4, cy + 8, logo_sz - 8, logo_sz - 4, 20, 20, mobile_kmob::rgba(0x2042b8, 138));
    if ui.logo_uploaded {
        mobile_kmob::image(fb, lx, cy, logo_sz, logo_sz, 20, mobile_kmob::APP_ICON_IMAGE_ID, mobile_kmob::FIT_COVER);
    } else {
        mobile_kmob::rect_grad(fb, lx, cy, logo_sz, logo_sz, 20, p.primary, p.primary_deep);
        mobile_kmob::text(fb, lx, cy, logo_sz, logo_sz, "K", 40, 700, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
    }
    // Crisp 1dp glass specular rim separating the dark-navy icon edge cleanly from obsidian
    mobile_kmob::rect(fb, lx, cy, logo_sz, logo_sz, 20, 0, mobile_kmob::rgba(0xffffff, 42), 1);
    cy += logo_sz + 16;

    if !compact {
    mobile_kmob::text(fb, mgn, cy + 1, cw, 36, "KChat", 28, 700, mobile_kmob::rgba(0x000000, 96), mobile_kmob::ALIGN_CENTER, true, false, true);
    mobile_kmob::text(fb, mgn, cy, cw, 36, "KChat", 28, 700, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, false, true);
    cy += 38;

    }
    let tag_l = if editing && st.wallet_migration_requested { message::tr(zh,"Link your MetaMask account to this device","将 MetaMask 账号绑定到本机") }
        else if editing && st.device_setup { message::tr(zh,"Set a password for this device","设置本机钱包密码") }
        else if editing { message::tr(zh,"Unlock your device wallet","解锁本机钱包") }
        else { message::tr(zh, "Connecting Humans & Intelligence", "连接人与智能") };
    mobile_kmob::text(fb, mgn, cy, cw, 22, tag_l, 14, 400, mobile_kmob::rgba(0xb8bdd0), mobile_kmob::ALIGN_CENTER, true, rtl, true);
    cy += if editing { 32 } else { 56 };
    if editing {
        let count: i64 = if st.device_setup { 2 } else { 1 };
        for ix in count {
            let field = if ix == 0 { mobile_theme::MFLD_WALLET } else { mobile_theme::MFLD_CONFIRM };
            let value = if ix == 0 { st.in_password[..] } else { st.in_confirm[..] };
            let hint = if ix == 1 { message::tr(zh,"Confirm password","确认密码") }
                else if st.device_setup { message::tr(zh,"Local password · 12+ characters","本机钱包密码 · 至少 12 位") }
                else { message::tr(zh,"Wallet password","钱包密码") };
            var mask: u8[>..] = [];
            for c in value { if (c & 192) != 128 { mask.append("•"); } }
            mobile_kmob::rect(fb,mgn,cy,cw,44,14,mobile_kmob::rgba(0x20212b,235),
                if ui.focused_field == field { mobile_kmob::rgba(0x89acff) } else { mobile_kmob::rgba(0xffffff,40) },1);
            mobile_kmob::text(fb,mgn+15,cy,cw-30,44,if value.len == 0 { hint } else { mask[..] },14,400,
                mobile_kmob::rgba(0xcdd3e2),mobile_kmob::ALIGN_LEFT,true,rtl,true);
            mobile_kmob::add_hit(fb,mobile_theme::ACT_FOCUS_FIELD,field,mgn,cy,cw,44,mobile_kmob::ROLE_TEXT_INPUT,
                if ix == 0 { "wallet_password" } else { "wallet_confirm" },hint);
            cy += 55;
        }
    }

    // 4. Desktop-Aligned Sculpted MetaMask Heat-Flow Hero Capsule (276x50dp, 5.5:1 Desktop proportion + tactile press squeeze!)
    let pill_w: i32 = if cw < 276 { cw } else { 276 };
    let pill_h: i32 = 50;
    let cta_press = mobile_theme::is_pressed(ui, mobile_theme::ACT_LOGIN_METAMASK);
    let pdx: i32 = if cta_press { 2 } else { 0 };
    let pdy: i32 = if cta_press { 1 } else { 0 };
    let px = (ui.w - pill_w) / 2 + pdx;
    let py = cy + pdy;
    let draw_w = pill_w - pdx * 2;
    let draw_h = pill_h - pdy * 2;
    let cta_lbl = if st.wallet_pending && st.wallet_connect_url.len == 0 { message::tr(zh,"Signing in…","登录中…") }
        else if st.wallet_pending { message::tr(zh,"Reopen wallet","重新打开钱包") }
        else if editing && st.wallet_migration_requested { message::tr(zh,"Create device wallet and migrate","创建本机钱包并迁移") }
        else if editing && st.device_setup { message::tr(zh,"Create KChat wallet","创建 KChat 钱包") }
        else if editing { message::tr(zh,"Unlock and sign in","解锁并登录") }
        else if local_wallet_exists { message::tr(zh,"Unlock KChat Wallet","解锁 KChat 钱包") }
        else { message::tr(zh,"Create KChat Wallet","创建 KChat 钱包") };
    mobile_kmob::shadow(fb, px + 6, py + 6, draw_w - 12, draw_h - 4, 25, 16, mobile_kmob::rgba(0x000000, 128));
    if ui.heat_uploaded {
        mobile_kmob::image(fb, px, py, draw_w, draw_h, 25, mobile_kmob::HEAT_PILL_IMAGE_ID, mobile_kmob::FIT_STRETCH);
    } else {
        mobile_kmob::rect_grad(fb, px, py, draw_w, draw_h, 25, mobile_kmob::rgba(0xb2447e), mobile_kmob::rgba(0x7a3692));
    }
    mobile_kmob::rect(fb, px, py, draw_w, draw_h, 25, 0, mobile_kmob::rgba(0xffffff, 108), 1);
    draw_cta_label_with_chevron(fb, px, py, draw_w, draw_h, cta_lbl, rtl, 255);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_LOGIN_METAMASK, 0, (ui.w - pill_w) / 2 - 8, cy - 6, pill_w + 16, pill_h + 12, mobile_kmob::ROLE_BUTTON, "auth_metamask", cta_lbl);
    cy += pill_h + 18;

    if !editing && !local_wallet_exists {
        let migrate = message::tr(zh,"I already use MetaMask · migrate","我已有 MetaMask 账号 · 迁移到本机");
        let mw: i32 = if cw < 276 { cw } else { 276 };
        let mx = (ui.w - mw) / 2;
        mobile_kmob::rect(fb, mx, cy, mw, 44, 22, mobile_kmob::rgba(0x171a27, 220), mobile_kmob::rgba(0x8fb1ff, 125), 1);
        mobile_kmob::text(fb, mx, cy, mw, 44, migrate, 13, 500, mobile_kmob::rgba(0xcfe0ff), mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_WALLET_MIGRATE, 0, mx - 8, cy - 6, mw + 16, 56, mobile_kmob::ROLE_BUTTON, "wallet_migrate_first_use", migrate);
        cy += 58;
    }

    if !editing {
        let imp = message::tr(zh,"Import KChat wallet backup","导入 KChat 钱包备份");
        mobile_kmob::text(fb,mgn,cy,cw,28,imp,12,500,mobile_kmob::rgba(0x9bc0ff),mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_WALLET_IMPORT,0,mgn,cy-4,cw,36,mobile_kmob::ROLE_BUTTON,"wallet_import",imp);
        cy += 34;
    } else if !st.device_setup {
        let exp = message::tr(zh,"Export encrypted backup","导出加密备份");
        mobile_kmob::text(fb,mgn,cy,cw,28,exp,12,500,mobile_kmob::rgba(0x9bc0ff),mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_WALLET_EXPORT,0,mgn,cy-4,cw,36,mobile_kmob::ROLE_BUTTON,"wallet_export",exp);
        cy += 34;
    }

    if st.device_form {
        if st.device_setup && !st.wallet_migration_requested {
            let migrate = message::tr(zh,"Already have an account? Migrate","已有账号？迁移原钱包");
            mobile_kmob::text(fb,mgn,cy,cw,28,migrate,12,500,mobile_kmob::rgba(0x9bc0ff),mobile_kmob::ALIGN_CENTER,true,rtl,true);
            mobile_kmob::add_hit(fb,mobile_theme::ACT_WALLET_MIGRATE,0,mgn,cy-4,cw,36,mobile_kmob::ROLE_BUTTON,"wallet_migrate",migrate);
            cy += 34;
        } else if st.device_setup && st.wallet_migration_requested {
            let selected = message::tr(zh,"Migration selected · original wallet approval required","已选择迁移 · 需要原钱包确认");
            mobile_kmob::text(fb,mgn,cy,cw,28,selected,12,500,mobile_kmob::rgba(0xf0c98a),mobile_kmob::ALIGN_CENTER,true,rtl,true);
            cy += 34;
        }
        let back = message::tr(zh,"Back","返回");
        mobile_kmob::text(fb,mgn,cy,cw,32,back,13,500,mobile_kmob::rgba(0xc0cff6),mobile_kmob::ALIGN_CENTER,true,rtl,true);
        mobile_kmob::add_hit(fb,mobile_theme::ACT_WALLET_BACK,0,mgn,cy-4,cw,40,mobile_kmob::ROLE_BUTTON,"wallet_back",back);
        cy += 38;
    }
    if st.device_address.len == 42 && st.wallet_connect_url.len > 0 {
        mobile_kmob::text(fb,8,cy,ui.w-16,22,st.device_address[..],11,400,mobile_kmob::rgba(0xc9dfff),mobile_kmob::ALIGN_CENTER,true,false,true);
        cy += 24;
    }

    // Desktop-aligned inline WalletPending status & compact actions directly beneath the Hero CTA
    if st.wallet_pending {
        let w_st = if st.server_status.len > 0 { st.server_status[..] } else {
            message::tr(zh, "Waiting for one-time migration approval…", "请完成一次性迁移授权…")
        };
        mobile_kmob::text(fb, mgn, cy, cw, 20, w_st, 12, 400, mobile_kmob::rgba(0x9a9aa6), mobile_kmob::ALIGN_CENTER, true, rtl, true);
        cy += 28;
        if st.wallet_connect_url.len > 0 {
            let bw1: i32 = 108; let bw2: i32 = 108; let bgap: i32 = 10;
            let bx = (ui.w - (bw1 + bw2 + bgap)) / 2;
            let open_b = message::tr(zh, "Approve Migration", "确认迁移");
            let copy_b = message::tr(zh, "Copy Link", "复制链接");
            mobile_kmob::rect(fb, bx, cy, bw1, 34, 17, mobile_kmob::rgba(0x1b1d28, 224), mobile_kmob::rgba(0xffffff, 34), 1);
            mobile_kmob::text(fb, bx, cy, bw1, 34, open_b, 12, 500, mobile_kmob::rgba(0xe2e4f0), mobile_kmob::ALIGN_CENTER, true, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_LOGIN_BROWSER, 0, bx - 4, cy - 6, bw1 + 8, 46, mobile_kmob::ROLE_BUTTON, "auth_open_browser", open_b);

            mobile_kmob::rect(fb, bx + bw1 + bgap, cy, bw2, 34, 17, mobile_kmob::rgba(0x1b1d28, 224), mobile_kmob::rgba(0xffffff, 34), 1);
            mobile_kmob::text(fb, bx + bw1 + bgap, cy, bw2, 34, copy_b, 12, 500, mobile_kmob::rgba(0x9bc0ff), mobile_kmob::ALIGN_CENTER, true, rtl, true);
            mobile_kmob::add_hit(fb, mobile_theme::ACT_COPY_WALLET_URL, 0, bx + bw1 + bgap - 4, cy - 6, bw2 + 8, 46, mobile_kmob::ROLE_BUTTON, "auth_copy_url", copy_b);
            cy += 46;
        }
    }

    if st.auth_error.len > 0 {
        mobile_kmob::rect(fb, mgn + 8, cy, cw - 16, 42, 12, mobile_kmob::rgba(0xef4444, 42), mobile_kmob::rgba(0xff7a7a, 96), 1);
        mobile_kmob::text(fb, mgn + 18, cy + 4, cw - 36, 34, st.auth_error[..], 12, 500, mobile_kmob::rgba(0xffa6a6), mobile_kmob::ALIGN_CENTER, false, rtl, true);
    }

    // 5. Quiet Minimal Mobile Footer Links (preserves Desktop's iconic single-hero-CTA composition!)
    let fy = ui.h - ui.safe_bottom - 44;
    let demo_l = message::tr(zh, "Offline Preview", "离线预览");
    let srv_l  = message::tr(zh, "Server API Settings", "服务 API 设置");
    var dw: i32 = 0; var dh: i32 = 0;
    var sw: i32 = 0; var sh_t: i32 = 0;
    mobile_host::measure_text(demo_l, 13, 500, cw / 2, dw, dh);
    mobile_host::measure_text(srv_l, 13, 500, cw / 2, sw, sh_t);
    let dot_w: i32 = 26;
    let tot_fw = dw + dot_w + sw;
    let fx = (ui.w - tot_fw) / 2;
    let demo_col = if mobile_theme::is_pressed(ui, mobile_theme::ACT_DEMO_MODE) { mobile_kmob::rgba(0xffffff) } else { mobile_kmob::rgba(0xa8b0c8) };
    let srv_col  = if mobile_theme::is_pressed(ui, mobile_theme::ACT_OPEN_SERVER_CFG) { mobile_kmob::rgba(0xffffff) } else { mobile_kmob::rgba(0x9bc0ff) };
    mobile_kmob::text(fb, fx, fy, dw + 4, 28, demo_l, 13, 500, demo_col, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_DEMO_MODE, 0, fx - 12, fy - 10, dw + 24, 48, mobile_kmob::ROLE_BUTTON, "auth_demo", demo_l);
    mobile_kmob::text(fb, fx + dw, fy, dot_w, 28, "·", 13, 500, mobile_kmob::rgba(0xffffff, 108), mobile_kmob::ALIGN_CENTER, true, false, true);
    mobile_kmob::text(fb, fx + dw + dot_w, fy, sw + 4, 28, srv_l, 13, 500, srv_col, mobile_kmob::ALIGN_LEFT, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_OPEN_SERVER_CFG, 0, fx + dw + dot_w - 10, fy - 10, sw + 24, 48, mobile_kmob::ROLE_BUTTON, "auth_server_cfg", srv_l);

    // Sleek Obsidian Dark Action-Sheet Language Picker (Animated slide-up/down + fade scrim)
    let lp: i32 = if ui.motion.last_tick_ms == 0 {
        if ui.lang_sheet_open { 1000 } else { 0 }
    } else {
        ui.motion.lang_sheet_p
    };
    if lp > 0 {
        let e = mobile_motion::ease_ios_decel(lp);
        let sa = mobile_motion::scale_alpha_u8(156, mobile_motion::ease_smooth(lp));
        let sh: i32 = 228 + ui.safe_bottom;
        let drag_y = if ui.lang_sheet_open && ui.motion.sheet_drag_y > 0 { ui.motion.sheet_drag_y } else { 0 };
        let dy: i32 = (sh * (1000 - e)) / 1000 + drag_y;
        let sy = ui.h - sh;
        let saved_hits = fb.accept_hits;
        if !ui.lang_sheet_open { fb.accept_hits = false; }
        if sa > 0 {
            mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x000000, sa as! u32));
            mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_SHEET, 0, 0, 0, ui.w, ui.h, mobile_kmob::ROLE_REGION, "lang_scrim", "Close");
        }
        mobile_kmob::layer_begin(fb, 0, 0, ui.w, ui.h, 255);
        mobile_kmob::layer_translate(fb, 0, dy);
        mobile_kmob::rect_asym(fb, 0, sy, ui.w, sh, 18, 18, 0, 0, mobile_kmob::rgba(0x181a24));
        let lopts: const u8[:][3] = ["简体中文", "English", "فارسی"];
        let lvals: i32[3] = [message::LANG_ZH, message::LANG_EN, message::LANG_FA];
        for li in 3 {
            let ry = sy + (li as! i32) * 54;
            let active = st.lang == lvals[li];
            mobile_kmob::text(fb, 20, ry, ui.w - 40, 54, lopts[li], 16, if active { 600 } else { 400 }, if active { mobile_kmob::rgba(0x7aa7ff) } else { mobile_kmob::rgba(0xf4f5fa) }, mobile_kmob::ALIGN_CENTER, true, li == 2, true);
            if li < 2 { mobile_kmob::line(fb, 0, ry + 53, ui.w, ry + 53, 6, mobile_kmob::rgba(0xffffff, 22)); }
            mobile_kmob::add_hit(fb, mobile_theme::ACT_SET_LANG_BASE + (li as! i32), li as! i32, 0, ry, ui.w, 54, mobile_kmob::ROLE_BUTTON, "lang_opt", lopts[li]);
        }
        mobile_kmob::rect(fb, 0, sy + 162, ui.w, 8, 0, mobile_kmob::rgba(0x0e1017));
        let c_lbl = message::tr(zh, "Cancel", "取消");
        mobile_kmob::text(fb, 0, sy + 170, ui.w, 54, c_lbl, 16, 400, mobile_kmob::rgba(0xb8bdd0), mobile_kmob::ALIGN_CENTER, true, rtl, true);
        mobile_kmob::add_hit(fb, mobile_theme::ACT_CLOSE_SHEET, 0, 0, sy + 170, ui.w, 54, mobile_kmob::ROLE_BUTTON, "lang_cancel", c_lbl);
        mobile_kmob::layer_end(fb);
        fb.accept_hits = saved_hits;
    }
}

// =========================================================================
// 3. Service API Settings (Obsidian Inset-Glass Cards from Auth / Adaptive from Me)
// =========================================================================

fn render_server_cfg(fb: mobile_kmob::FrameBuilder&, p: const mobile_theme::Palette&,
                     st: const chat_state::KChatState&, ui: const mobile_theme::MobileUiState&) {
    let zh = st.zh;
    let rtl = st.rtl;
    let al = if rtl { mobile_kmob::ALIGN_RIGHT } else { mobile_kmob::ALIGN_LEFT };
    let from_auth = !st.session.active;

    // 1. Unified Obsidian Aurora Backdrop when opened from Auth (subtle veiled aurora!)
    mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, if from_auth { mobile_kmob::rgba(0x090a0e) } else { p.bg });
    if from_auth && ui.bg_uploaded {
        mobile_kmob::image(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::AUTH_BG_IMAGE_ID, mobile_kmob::FIT_COVER);
        mobile_kmob::rect(fb, 0, 0, ui.w, ui.h, 0, mobile_kmob::rgba(0x090a0e, 206));
    }

    // 2. Symmetric 16dp Header with Capsule '保存' Pill
    let hy = ui.safe_top;
    let hh: i32 = 52;
    let bx_back: i32 = if rtl { ui.w - 24 } else { 24 };
    mobile_theme::draw_back_chevron(fb, bx_back, hy + hh / 2, if from_auth { 0xffffffff } else { p.strong }, rtl);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_BACK, 0, if rtl { ui.w - 56 } else { 0 }, hy, 56, hh, mobile_kmob::ROLE_BUTTON, "srv_back", "Back");

    mobile_kmob::text(fb, 68, hy, ui.w - 136, hh, message::tr(zh, "Server API Settings", "服务 API 设置"), 17, 600, if from_auth { 0xffffffff } else { p.strong }, mobile_kmob::ALIGN_CENTER, true, rtl, true);

    let save_lbl = message::tr(zh, "Save", "保存");
    let sw: i32 = 62;
    let sx: i32 = if rtl { 16 } else { ui.w - 16 - sw };
    let dirty_srv = (st.in_server[..] != st.session.server_url[..] && st.session.server_url.len > 0) || ui.focused_field == mobile_theme::MFLD_SERVER_URL || ui.focused_field == mobile_theme::MFLD_ORG_ID;
    let save_bg = if !from_auth || dirty_srv { p.primary } else { mobile_kmob::rgba(0xffffff, 26) };
    let save_rim = if !from_auth || dirty_srv { 0 } else { mobile_kmob::rgba(0xffffff, 42) };
    mobile_kmob::rect(fb, sx, hy + 9, sw, 34, 17, save_bg, save_rim, if save_rim != 0 { 1 } else { 0 });
    mobile_kmob::text(fb, sx, hy + 9, sw, 34, save_lbl, 13, 600, 0xffffffff, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_SAVE_SERVER, 0, sx - 6, hy + 2, sw + 12, 48, mobile_kmob::ROLE_BUTTON, "srv_save", save_lbl);

    var y: i32 = hy + hh + 14;
    let mgn: i32 = 16;
    let cw = ui.w - mgn * 2;

    // 3. Inset Frosted Glass Card with Real Editable Stacked Input Boxes (Desktop AuthServerPanel style!)
    let card_bg = if from_auth { mobile_kmob::rgba(0x181b28, 224) } else { p.surface };
    let card_rim = if from_auth { mobile_kmob::rgba(0xffffff, 34) } else { p.divider };
    let inp_bg = if from_auth { mobile_kmob::rgba(0x0b0d14, 232) } else { p.tonal };
    let inp_rim = if from_auth { mobile_kmob::rgba(0xffffff, 28) } else { p.divider };
    let lbl_col = if from_auth { mobile_kmob::rgba(0x9ea5bc) } else { p.muted };
    let val_col = if from_auth { mobile_kmob::rgba(0xf4f5fa) } else { p.strong };

    let card_h: i32 = 192;
    mobile_kmob::rect(fb, mgn, y, cw, card_h, 18, card_bg, card_rim, 1);

    // Field 1: Service API URL
    let f1 = ui.focused_field == mobile_theme::MFLD_SERVER_URL;
    mobile_kmob::text(fb, mgn + 16, y + 14, cw - 32, 18, message::tr(zh, "Service API URL", "服务 API 地址"), 12, 500, lbl_col, al, true, rtl, true);
    mobile_kmob::rect(fb, mgn + 14, y + 36, cw - 28, 44, 12, inp_bg, if f1 { p.primary } else { inp_rim }, 1);
    var srv_disp: u8[>..] = [];
    srv_disp.append(st.in_server[..]);
    if f1 && ui.ime_composing.len > 0 { srv_disp.append(ui.ime_composing[..]); }
    mobile_kmob::text(fb, mgn + 26, y + 36, cw - 52, 44, srv_disp[..], 14, 400, val_col, mobile_kmob::ALIGN_LEFT, true, false, true);
    if f1 {
        var cw1: i32 = 0; var ch1: i32 = 0;
        mobile_host::measure_text(srv_disp[..], 14, 400, cw - 52, cw1, ch1);
        let cx1 = if mgn + 26 + cw1 + 2 < mgn + cw - 24 { mgn + 26 + cw1 + 2 } else { mgn + cw - 26 };
        mobile_kmob::rect(fb, cx1, y + 48, 2, 20, 1, p.primary);
    }
    mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_SERVER_URL, mgn + 10, y + 32, cw - 20, 52, mobile_kmob::ROLE_TEXT_INPUT, "in_server_url", srv_disp[..]);

    // Field 2: Workspace ID
    let f2 = ui.focused_field == mobile_theme::MFLD_ORG_ID;
    mobile_kmob::text(fb, mgn + 16, y + 94, cw - 32, 18, message::tr(zh, "Workspace ID", "工作区号"), 12, 500, lbl_col, al, true, rtl, true);
    mobile_kmob::rect(fb, mgn + 14, y + 116, cw - 28, 44, 12, inp_bg, if f2 { p.primary } else { inp_rim }, 1);
    var org_disp: u8[>..] = [];
    org_disp.append(st.in_org[..]);
    if f2 && ui.ime_composing.len > 0 { org_disp.append(ui.ime_composing[..]); }
    mobile_kmob::text(fb, mgn + 26, y + 116, cw - 52, 44, org_disp[..], 14, 400, val_col, mobile_kmob::ALIGN_LEFT, true, false, true);
    if f2 {
        var cw2: i32 = 0; var ch2: i32 = 0;
        mobile_host::measure_text(org_disp[..], 14, 400, cw - 52, cw2, ch2);
        let cx2 = if mgn + 26 + cw2 + 2 < mgn + cw - 24 { mgn + 26 + cw2 + 2 } else { mgn + cw - 26 };
        mobile_kmob::rect(fb, cx2, y + 128, 2, 20, 1, p.primary);
    }
    mobile_kmob::add_hit(fb, mobile_theme::ACT_FOCUS_FIELD, mobile_theme::MFLD_ORG_ID, mgn + 10, y + 112, cw - 20, 52, mobile_kmob::ROLE_TEXT_INPUT, "in_org_id", org_disp[..]);
    mobile_kmob::text(fb, mgn + 16, y + 166, cw - 32, 18, message::tr(zh, "Supports http:// or https:// private KChat gateways", "支持 http:// 或 https:// 私有 KChat 网关"), 11, 400, mobile_kmob::rgba(0x7c839b), al, true, rtl, true);
    y += card_h + 14;

    // 4. Unified Obsidian Glass Gateway Status Pill (clean user-facing label, zero internal jargon!)
    let gw_dot = if st.gateway_online == 1 { mobile_kmob::rgba(0x4ade80) }
        else if st.gateway_online == -1 { mobile_kmob::rgba(0xff7a7a) }
        else { mobile_kmob::rgba(0xfbbf24) };
    let gw_msg = if st.gateway_online == 1 {
        message::tr(zh, "Gateway Online · Ready to sign in", "网关已连通 · 可正常登录")
    } else if st.gateway_online == -1 {
        message::tr(zh, "Gateway Unreachable · Check address", "网关未连通 · 请检查地址")
    } else {
        message::tr(zh, "Testing gateway connectivity…", "正在检测网关连通性…")
    };
    mobile_kmob::rect(fb, mgn, y, cw, 44, 14, card_bg, card_rim, 1);
    mobile_kmob::rect(fb, mgn + 16, y + 18, 8, 8, 4, gw_dot);
    mobile_kmob::text(fb, mgn + 32, y, cw - 48, 44, gw_msg, 13, 500, val_col, al, true, rtl, true);
    y += 58;

    // 5. Equal-Height 52dp Capsule Action Pills: Test Connection (frosted glass) + Reset Default (destructive glass)
    let test_lbl = message::tr(zh, "Test Gateway Connection", "测试网关连通性");
    mobile_kmob::rect(fb, mgn, y, cw, 52, 26, if from_auth { mobile_kmob::rgba(0x20253a, 224) } else { p.primary_bg }, if from_auth { mobile_kmob::rgba(0x7aa7ff, 92) } else { p.primary }, 1);
    mobile_kmob::text(fb, mgn, y, cw, 52, test_lbl, 15, 600, if from_auth { mobile_kmob::rgba(0x9bc0ff) } else { p.primary_fg }, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_TEST_SERVER, 0, mgn, y, cw, 52, mobile_kmob::ROLE_BUTTON, "btn_test_srv", test_lbl);
    y += 66;

    let rst_lbl = message::tr(zh, "Reset to Default Gateway", "恢复默认配置");
    mobile_kmob::rect(fb, mgn, y, cw, 52, 26, mobile_kmob::rgba(0xef4444, if from_auth { 24 } else { 18 }), mobile_kmob::rgba(0xff7a7a, if from_auth { 68 } else { 54 }), 1);
    mobile_kmob::text(fb, mgn, y, cw, 52, rst_lbl, 15, 500, if from_auth { mobile_kmob::rgba(0xfca5a5) } else { p.danger }, mobile_kmob::ALIGN_CENTER, true, rtl, true);
    mobile_kmob::add_hit(fb, mobile_theme::ACT_RESET_SERVER, 0, mgn, y, cw, 52, mobile_kmob::ROLE_BUTTON, "btn_reset_srv", rst_lbl);
}
