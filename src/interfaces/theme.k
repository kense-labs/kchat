// KChat Client Interfaces Layer: Kense OS Zeron Palette, 6 Accent Themes & Avatar Colors.

namespace theme;

import kgpui;
import src.domain.message;

const ACCENT_NEUTRAL: i32 = 0;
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

fn accent_color(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_BLUE {
        return if dark { hex(0x8bb4ff) } else { hex(0x245bc4) };
    }
    if accent == ACCENT_VIOLET {
        return if dark { hex(0xbc9cff) } else { hex(0x7142b6) };
    }
    if accent == ACCENT_TEAL {
        return if dark { hex(0x68d4c4) } else { hex(0x08776d) };
    }
    if accent == ACCENT_ROSE {
        return if dark { hex(0xff94b3) } else { hex(0xb93c67) };
    }
    if accent == ACCENT_AMBER {
        return if dark { hex(0xf4be69) } else { hex(0x955a08) };
    }
    return if dark { hex(0xffffff) } else { hex(0x171717) };
}

fn accent_hover_color(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_BLUE { return if dark { hex(0xa3c4ff) } else { hex(0x1d4ea8) }; }
    if accent == ACCENT_VIOLET { return if dark { hex(0xcdb4ff) } else { hex(0x5f3799) }; }
    if accent == ACCENT_TEAL { return if dark { hex(0x86e0d3) } else { hex(0x06645c) }; }
    if accent == ACCENT_ROSE { return if dark { hex(0xffadc4) } else { hex(0x9d3257) }; }
    if accent == ACCENT_AMBER { return if dark { hex(0xf7cd86) } else { hex(0x7c4b07) }; }
    return if dark { hex(0xe8e8e8) } else { hex(0x262626) };
}

fn accent_pressed_color(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_BLUE { return if dark { hex(0x739eea) } else { hex(0x18428f) }; }
    if accent == ACCENT_VIOLET { return if dark { hex(0xa888ee) } else { hex(0x4e2d80) }; }
    if accent == ACCENT_TEAL { return if dark { hex(0x54c0b2) } else { hex(0x055049) }; }
    if accent == ACCENT_ROSE { return if dark { hex(0xee7ea0) } else { hex(0x832948) }; }
    if accent == ACCENT_AMBER { return if dark { hex(0xe0ad58) } else { hex(0x663e06) }; }
    return if dark { hex(0xd4d4d4) } else { hex(0x0a0a0a) };
}

fn accent_label(accent: i32) -> const u8[:] {
    if accent == ACCENT_BLUE { return "Blue"; }
    if accent == ACCENT_VIOLET { return "Violet"; }
    if accent == ACCENT_TEAL { return "Teal"; }
    if accent == ACCENT_ROSE { return "Rose"; }
    if accent == ACCENT_AMBER { return "Amber"; }
    return "Ink";
}

fn avatar_color(name: const u8[:]) -> kgpui::Color {
    var h: u32 = 2166136261;
    for b in name {
        h = (h ^ b) * 16777619;
    }
    let idx = (h % 6) as i32;
    if idx == 0 { return hex(0x245bc4); }
    if idx == 1 { return hex(0x08776d); }
    if idx == 2 { return hex(0x7142b6); }
    if idx == 3 { return hex(0xb93c67); }
    if idx == 4 { return hex(0x955a08); }
    return hex(0x3f3f46);
}

fn palette(dark: bool, accent: i32) -> Palette {
    let prim = accent_color(accent, dark);
    let prim_hv = accent_hover_color(accent, dark);
    let prim_pr = accent_pressed_color(accent, dark);
    let on_prim = if accent == ACCENT_NEUTRAL && dark { hex(0x171717) } else { hex(0xffffff) };
    if dark {
        return Palette {
            dark:            true,
            canvas:          hex(0x1b1b1b),
            sidebar:         hex(0x1b1b1b),
            rail:            hex(0x1b1b1b),
            rail_hover:      hex(0x333333),
            rail_ink:        hex(0xf9f9f9),
            rail_muted:      hex(0xa3a3a3),
            panel:           hex(0x1f1f1f),
            card:            hex(0x1f1f1f),
            tray:            hex(0x292929),
            chip:            hex(0x333333),
            hover:           hex(0x333333),
            bubble_in:       hex(0x292929),
            brand_soft:      hex(0x292929),
            line:            hex(0x2a2a2a),
            line_strong:     hex(0x404040),
            strong:          hex(0xf9f9f9),
            ink:             hex(0xf9f9f9),
            muted:           hex(0xa3a3a3),
            faint:           hex(0x737373),
            primary:         prim,
            primary_hover:   prim_hv,
            primary_pressed: prim_pr,
            on_primary:      on_prim,
            green_ink:       hex(0x4ade80),
            amber_ink:       hex(0xfbbf24),
            danger:          hex(0xf97066),
        };
    }
    return Palette {
        dark:            false,
        canvas:          hex(0xf5f5f5),
        sidebar:         hex(0xf5f5f5),
        rail:            hex(0xf5f5f5),
        rail_hover:      hex(0xe0e0e0),
        rail_ink:        hex(0x171717),
        rail_muted:      hex(0x737373),
        panel:           hex(0xffffff),
        card:            hex(0xffffff),
        tray:            hex(0xf5f5f5),
        chip:            hex(0xeeeeee),
        hover:           hex(0xe0e0e0),
        bubble_in:       hex(0xf5f5f5),
        brand_soft:      hex(0xf5f5f5),
        line:            hex(0xe5e5e5),
        line_strong:     hex(0xd4d4d4),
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
