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

fn link(dark: bool) -> kgpui::Color { return if dark { hex(0x87afff) } else { hex(0x245bc4) }; }

fn accent_color(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_BLUE {
        return hex(LOGO_BLUE);
    }
    if accent == ACCENT_VIOLET {
        return if dark { hex(0x6d4aff) } else { hex(0x7142b6) };
    }
    if accent == ACCENT_TEAL {
        return if dark { hex(0x0b7c71) } else { hex(0x08776d) };
    }
    if accent == ACCENT_ROSE {
        return if dark { hex(0xc73869) } else { hex(0xb93c67) };
    }
    if accent == ACCENT_AMBER {
        return if dark { hex(0xa6600a) } else { hex(0x955a08) };
    }
    return if dark { hex(0x4c566e) } else { hex(0x171717) };
}

fn accent_hover_color(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_BLUE { return hex(0x285fee); }
    if accent == ACCENT_VIOLET { return if dark { hex(0x5e3ce8) } else { hex(0x5f3799) }; }
    if accent == ACCENT_TEAL { return if dark { hex(0x096b61) } else { hex(0x06645c) }; }
    if accent == ACCENT_ROSE { return if dark { hex(0xb02e5b) } else { hex(0x9d3257) }; }
    if accent == ACCENT_AMBER { return if dark { hex(0x8f5208) } else { hex(0x7c4b07) }; }
    return if dark { hex(0x5c6884) } else { hex(0x262626) };
}

fn accent_pressed_color(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_BLUE { return hex(0x204fc8); }
    if accent == ACCENT_VIOLET { return if dark { hex(0x5b3dd6) } else { hex(0x4e2d80) }; }
    if accent == ACCENT_TEAL { return if dark { hex(0x097368) } else { hex(0x055049) }; }
    if accent == ACCENT_ROSE { return if dark { hex(0xad2f58) } else { hex(0x832948) }; }
    if accent == ACCENT_AMBER { return if dark { hex(0x99580a) } else { hex(0x663e06) }; }
    return if dark { hex(0x424b61) } else { hex(0x0a0a0a) };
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
    let on_prim = hex(0xffffff);
    if dark {
        return Palette {
            dark:            true,
            canvas:          hex(0x121622),
            sidebar:         hex(0x0f121b),
            rail:            hex(0x0b0d13),
            rail_hover:      hex(0x161b29),
            rail_ink:        hex(0xf0f3fa),
            rail_muted:      hex(0x7c86a2),
            panel:           hex(0x121622),
            card:            hex(0x121622),
            tray:            hex(0x161b29),
            chip:            hex(0x1d2436),
            hover:           hex(0x171d2c),
            bubble_in:       hex(0x1a1f2d),
            brand_soft:      hex(0x161b29),
            line:            hex(0x1d2335),
            line_strong:     hex(0x29324a),
            strong:          hex(0xf3f5fb),
            ink:             hex(0xdfe4f0),
            muted:           hex(0x8c96b0),
            faint:           hex(0x5d667e),
            primary:         prim,
            primary_hover:   prim_hv,
            primary_pressed: prim_pr,
            on_primary:      on_prim,
            green_ink:       hex(0x4ade80),
            amber_ink:       hex(0xfbbf24),
            danger:          hex(0xff6b6b),
        };
    }
    return Palette {
        dark:            false,
        canvas:          hex(0xf6f7fb),
        sidebar:         hex(0xeef1f6),
        rail:            hex(0xe5e9f2),
        rail_hover:      hex(0xd8deec),
        rail_ink:        hex(0x171717),
        rail_muted:      hex(0x737373),
        panel:           hex(0xffffff),
        card:            hex(0xffffff),
        tray:            hex(0xf2f4f9),
        chip:            hex(0xe6ebf4),
        hover:           hex(0xe2e7f2),
        bubble_in:       hex(0xf5f5f5),
        brand_soft:      hex(0xf2f4f9),
        line:            hex(0xe1e6f0),
        line_strong:     hex(0xcbd3e3),
        strong:          hex(0x171717),
        ink:             hex(0x171717),
        muted:           hex(0x525252),
        faint:           hex(0x737373),
        primary:         prim,
        primary_hover:   prim_hv,
        primary_pressed: prim_pr,
        on_primary:      on_prim,
        green_ink:       hex(0x16a34a),
        amber_ink:       hex(0xd97706),
        danger:          hex(0xb42318),
    };
}

fn tr(zh: bool, en_text: const u8[:], zh_text: const u8[:]) -> const u8[:] {
    return if zh { zh_text } else { en_text };
}

fn font_scale(level: i32) -> f32 {
    if level <= 0 { return 0.90; }
    if level >= 2 { return 1.12; }
    return 1.0;
}

fn code_bg(dark: bool) -> kgpui::Color {
    return if dark { hex(0x0b0e17) } else { hex(0xeceff5) };
}

fn code_ink(dark: bool) -> kgpui::Color {
    return if dark { hex(0xc8e0ff) } else { hex(0x1f2937) };
}
