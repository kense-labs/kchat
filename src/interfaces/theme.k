// KChat Client Interfaces Layer: Kense OS Zeron Palette, 6 Accent Themes & Avatar Colors.

namespace theme;

import kgpui;
import src.domain.message;

const ACCENT_NEUTRAL: i32 = 0;
const LOGO_BLUE: i64 = 0x336fff;
const ACCENT_BLUE:    i32 = 1;
const ACCENT_VIOLET:  i32 = 2;
const ACCENT_TEAL:    i32 = 3;
const ACCENT_ROSE:    i32 = 4;
const ACCENT_AMBER:   i32 = 5;

struct Palette {
    dark:         bool         = false,
    canvas:       kgpui::Color = kgpui::Color { 245, 245, 245 },
    sidebar:      kgpui::Color = kgpui::Color { 245, 245, 245 },
    rail:         kgpui::Color = kgpui::Color { 245, 245, 245 },
    rail_hover:   kgpui::Color = kgpui::Color { 224, 224, 224 },
    rail_ink:     kgpui::Color = kgpui::Color { 23, 23, 23 },
    rail_muted:   kgpui::Color = kgpui::Color { 115, 115, 115 },
    panel:        kgpui::Color = kgpui::Color { 255, 255, 255 },
    card:         kgpui::Color = kgpui::Color { 255, 255, 255 },
    tray:         kgpui::Color = kgpui::Color { 245, 245, 245 },
    chip:         kgpui::Color = kgpui::Color { 238, 238, 238 },
    hover:        kgpui::Color = kgpui::Color { 224, 224, 224 },
    bubble_in:    kgpui::Color = kgpui::Color { 245, 245, 245 },
    brand_soft:   kgpui::Color = kgpui::Color { 245, 245, 245 },
    line:         kgpui::Color = kgpui::Color { 229, 229, 229 },
    line_strong:  kgpui::Color = kgpui::Color { 212, 212, 212 },
    strong:       kgpui::Color = kgpui::Color { 23, 23, 23 },
    ink:          kgpui::Color = kgpui::Color { 23, 23, 23 },
    muted:        kgpui::Color = kgpui::Color { 82, 82, 82 },
    faint:           kgpui::Color = kgpui::Color { 115, 115, 115 },
    primary:         kgpui::Color = kgpui::Color { 23, 23, 23 },
    primary_hover:   kgpui::Color = kgpui::Color { 38, 38, 38 },
    primary_pressed: kgpui::Color = kgpui::Color { 10, 10, 10 },
    on_primary:      kgpui::Color = kgpui::Color { 255, 255, 255 },
    green_ink:       kgpui::Color = kgpui::Color { 22, 163, 74 },
    amber_ink:       kgpui::Color = kgpui::Color { 217, 119, 6 },
    danger:          kgpui::Color = kgpui::Color { 180, 35, 24 },
}

fn hex(v: i64) -> kgpui::Color {
    return kgpui::Color {
        ((v >> 16) & 0xff) as! u8,
        ((v >> 8) & 0xff) as! u8,
        (v & 0xff) as! u8,
    };
}

fn link(dark: bool) -> kgpui::Color { return if dark { hex(0x9bc0ff) } else { hex(0x245bc4) }; }

fn rail_bg_hex(dark: bool) -> i64
    ensures result == (if dark { 0x171b22 } else { 0xf1f4f8 })
{
    return if dark { 0x171b22 } else { 0xf1f4f8 };
}

fn rail_selected_hex(dark: bool) -> i64
    ensures result == (if dark { 0x343d4d } else { 0xdfe5ee })
{
    return if dark { 0x343d4d } else { 0xdfe5ee };
}

fn rail_border_hex(dark: bool) -> i64
    ensures result == (if dark { 0x2a313c } else { 0xe2e7ef })
{
    return if dark { 0x2a313c } else { 0xe2e7ef };
}

fn rail_icon_hex(active: bool, dark: bool) -> i64
    ensures active || result == (if dark { 0xa3aec2 } else { 0x667188 })
    ensures !active || result == (if dark { 0xf9f9f9 } else { 0x0a0a0a })
{
    if active { return if dark { 0xf9f9f9 } else { 0x0a0a0a }; }
    return if dark { 0xa3aec2 } else { 0x667188 };
}

fn accent_primary_hex(accent: i32, dark: bool) -> i64
    ensures result >= 0 && result <= 0xffffff
    ensures accent != ACCENT_NEUTRAL || result == (if dark { 0xe8e8e8 } else { 0x1a1a1a })
{
    if accent == ACCENT_BLUE   { return LOGO_BLUE; }
    if accent == ACCENT_VIOLET { return if dark { 0x6d4aff } else { 0x7142b6 }; }
    if accent == ACCENT_TEAL   { return if dark { 0x0b7c71 } else { 0x08776d }; }
    if accent == ACCENT_ROSE   { return if dark { 0xc73869 } else { 0xb93c67 }; }
    if accent == ACCENT_AMBER  { return if dark { 0xa6600a } else { 0x955a08 }; }
    return if dark { 0xe8e8e8 } else { 0x1a1a1a };
}

fn accent_on_primary_hex(accent: i32, dark: bool) -> i64
    ensures result == (if dark && accent == ACCENT_NEUTRAL { 0x111111 } else { 0xffffff })
{
    return if dark && accent == ACCENT_NEUTRAL { 0x111111 } else { 0xffffff };
}

fn accent_ink(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_VIOLET { return if dark { hex(0xa78bfa) } else { hex(0x6d28d9) }; }
    if accent == ACCENT_TEAL { return if dark { hex(0x2dd4bf) } else { hex(0x0f766e) }; }
    if accent == ACCENT_ROSE { return if dark { hex(0xfb7185) } else { hex(0xbe123c) }; }
    if accent == ACCENT_AMBER { return if dark { hex(0xfbbf24) } else { hex(0xb45309) }; }
    if accent == ACCENT_NEUTRAL { return if dark { hex(0xf2f2f2) } else { hex(0x0a0a0a) }; }
    return if dark { hex(0x7aa7ff) } else { hex(0x2557d6) };
}

fn draft_red(dark: bool) -> kgpui::Color {
    return if dark { hex(0xf87171) } else { hex(0xdc2626) };
}

fn accent_color(accent: i32, dark: bool) -> kgpui::Color {
    return hex(accent_primary_hex(accent, dark));
}

fn accent_hover_color(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_BLUE { return hex(0x285fee); }
    if accent == ACCENT_VIOLET { return if dark { hex(0x5e3ce8) } else { hex(0x5f3799) }; }
    if accent == ACCENT_TEAL { return if dark { hex(0x096b61) } else { hex(0x06645c) }; }
    if accent == ACCENT_ROSE { return if dark { hex(0xb02e5b) } else { hex(0x9d3257) }; }
    if accent == ACCENT_AMBER { return if dark { hex(0x8f5208) } else { hex(0x7c4b07) }; }
    return if dark { hex(0xffffff) } else { hex(0x000000) };
}

fn accent_pressed_color(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_BLUE { return hex(0x204fc8); }
    if accent == ACCENT_VIOLET { return if dark { hex(0x5b3dd6) } else { hex(0x4e2d80) }; }
    if accent == ACCENT_TEAL { return if dark { hex(0x097368) } else { hex(0x055049) }; }
    if accent == ACCENT_ROSE { return if dark { hex(0xad2f58) } else { hex(0x832948) }; }
    if accent == ACCENT_AMBER { return if dark { hex(0x99580a) } else { hex(0x663e06) }; }
    return if dark { hex(0xc4c4c4) } else { hex(0x3d3d3d) };
}

fn accent_label(accent: i32, zh: bool = false) -> const u8[:] {
    if accent == ACCENT_BLUE { return tr(zh, "Blue", "蓝色"); }
    if accent == ACCENT_VIOLET { return tr(zh, "Violet", "紫色"); }
    if accent == ACCENT_TEAL { return tr(zh, "Teal", "青色"); }
    if accent == ACCENT_ROSE { return tr(zh, "Rose", "玫红"); }
    if accent == ACCENT_AMBER { return tr(zh, "Amber", "琥珀"); }
    return tr(zh, "Ink", "墨黑");
}

fn avatar_color(name: const u8[:]) -> kgpui::Color {
    var h: u32 = 2166136261;
    for b in name {
        h = (h ^ b) * 16777619;
    }
    let idx = (h % 8) as i32;
    if idx == 0 { return hex(0x245bc4); }
    if idx == 1 { return hex(0x08776d); }
    if idx == 2 { return hex(0x7142b6); }
    if idx == 3 { return hex(0x2762cc); }
    if idx == 4 { return hex(0x955a08); }
    if idx == 5 { return hex(0xb93c67); }
    if idx == 6 { return hex(0x217a53); }
    return hex(0x7844c4);
}

fn palette(dark: bool, accent: i32) -> Palette {
    let prim = accent_color(accent, dark);
    let prim_hv = accent_hover_color(accent, dark);
    let prim_pr = accent_pressed_color(accent, dark);
    let on_prim = hex(accent_on_primary_hex(accent, dark));
    if dark {
        return Palette {
            dark:            true,
            canvas:          hex(0x1b1b1b),
            sidebar:         hex(0x1b1b1b),
            rail:            hex(rail_bg_hex(true)),
            rail_hover:      hex(0x252c38),
            rail_ink:        hex(0xf9f9f9),
            rail_muted:      hex(0xa3aec2),
            panel:           hex(0x1f1f1f),
            card:            hex(0x292929),
            tray:            hex(0x292929),
            chip:            hex(0x2e2e2e),
            hover:           hex(0x424242),
            bubble_in:       hex(0x383838),
            brand_soft:      hex(0x2e2e2e),
            line:            hex(0x2d2d2d),
            line_strong:     hex(0x404040),
            strong:          hex(0xf9f9f9),
            ink:             hex(0xf9f9f9),
            muted:           hex(0xc2c2c2),
            faint:           hex(0x9e9e9e),
            primary:         prim,
            primary_hover:   prim_hv,
            primary_pressed: prim_pr,
            on_primary:      on_prim,
            green_ink:       hex(0x4ade80),
            amber_ink:       hex(0xfbbf24),
            danger:          hex(0xff7a7a),
        };
    }
    return Palette {
        dark:            false,
        canvas:          hex(0xf5f5f5),
        sidebar:         hex(0xf5f5f5),
        rail:            hex(rail_bg_hex(false)),
        rail_hover:      hex(0xe5eaf2),
        rail_ink:        hex(0x0a0a0a),
        rail_muted:      hex(0x667188),
        panel:           hex(0xffffff),
        card:            hex(0xffffff),
        tray:            hex(0xeeeeee),
        chip:            hex(0xeeeeee),
        hover:           hex(0xe8e8e8),
        bubble_in:       hex(0xeeeeee),
        brand_soft:      hex(0xe8e8e8),
        line:            hex(0xe4e4e4),
        line_strong:     hex(0xd1d1d1),
        strong:          hex(0x0a0a0a),
        ink:             hex(0x0a0a0a),
        muted:           hex(0x454545),
        faint:           hex(0x6b6b6b),
        primary:         prim,
        primary_hover:   prim_hv,
        primary_pressed: prim_pr,
        on_primary:      on_prim,
        green_ink:       hex(0x15803d),
        amber_ink:       hex(0xc26a00),
        danger:          hex(0xdc2626),
    };
}

fn tr(zh: bool, en_text: const u8[:], zh_text: const u8[:]) -> const u8[:] {
    return message::tr(zh, en_text, zh_text);
}

fn font_scale(level: i32) -> f32 {
    if level <= 0 { return 0.90; }
    if level >= 2 { return 1.12; }
    return 1.0;
}

fn code_bg(dark: bool) -> kgpui::Color {
    return if dark { hex(0x0d0d10) } else { hex(0xf0f0f3) };
}

fn code_ink(dark: bool) -> kgpui::Color {
    return if dark { hex(0xe2e8f0) } else { hex(0x1f2328) };
}

// Semantic @mention palette:
// - Priority mentions (@all / @所有人 / @me) use warm amber (or white on amber accent bubbles).
// - Per-user mentions hash deterministically to a 6-hue WCAG-calibrated palette so different
//   mentioned users are visually distinguishable from each other and from body copy.
fn mention_style_colors(name: const u8[:], is_priority: bool, dark: bool, outgoing: bool,
                        accent: i32) -> kgpui::Color, kgpui::Color, f32 {
    if is_priority {
        if outgoing {
            if dark && accent == ACCENT_NEUTRAL { return hex(0x92400e), hex(0x000000), 0.10; }
            let fg = if accent == ACCENT_AMBER { hex(0xffffff) } else { hex(0xfde68a) };
            return fg, hex(0x000000), 0.22;
        }
        if dark { return hex(0xfbbf24), hex(0xf59e0b), 0.16; }
        return hex(0xb45309), hex(0xf59e0b), 0.15;
    }
    var h: u32 = 2166136261;
    for b in name { h = (h ^ b) * 16777619; }
    let idx = (h % 6) as i32;
    if outgoing {
        if dark && accent == ACCENT_NEUTRAL {
            let fg = if idx == 0 { hex(0x111111) }
                else if idx == 1 { hex(0x14532d) }
                else if idx == 2 { hex(0x4c1d95) }
                else if idx == 3 { hex(0x881337) }
                else if idx == 4 { hex(0x0c4a6e) }
                else { hex(0x713f12) };
            return fg, hex(0x000000), 0.10;
        }
        let fg = if idx == 0 { hex(0xffffff) }
            else if idx == 1 { hex(0xdcfce7) }
            else if idx == 2 { hex(0xf3e8ff) }
            else if idx == 3 { hex(0xffe4e6) }
            else if idx == 4 { hex(0xe0f2fe) }
            else if accent == ACCENT_AMBER { hex(0xffffff) }
            else { hex(0xfef9c3) };
        return fg, hex(0xffffff), 0.22;
    }
    if dark {
        let c = if idx == 0 { hex(0x7dd3fc) }
            else if idx == 1 { hex(0x5eead4) }
            else if idx == 2 { hex(0xc4b5fd) }
            else if idx == 3 { hex(0xfda4af) }
            else if idx == 4 { hex(0x86efac) }
            else { hex(0x93c5fd) };
        return c, c, 0.14;
    }
    let c = if idx == 0 { hex(0x0369a1) }
        else if idx == 1 { hex(0x0f766e) }
        else if idx == 2 { hex(0x6d28d9) }
        else if idx == 3 { hex(0xbe123c) }
        else if idx == 4 { hex(0x15803d) }
        else { hex(0x1d4ed8) };
    return c, c, 0.11;
}
