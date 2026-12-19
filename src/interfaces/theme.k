// KChat Client Interfaces Layer: KChat Visual Palette, 6 Accent Themes & Light/Dark Tokens.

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
    canvas:       kgpui::Color = kgpui::Color { 250, 250, 250 },
    sidebar:      kgpui::Color = kgpui::Color { 244, 244, 245 },
    panel:        kgpui::Color = kgpui::Color { 255, 255, 255 },
    card:         kgpui::Color = kgpui::Color { 255, 255, 255 },
    tray:         kgpui::Color = kgpui::Color { 244, 244, 245 },
    chip:         kgpui::Color = kgpui::Color { 235, 235, 238 },
    hover:        kgpui::Color = kgpui::Color { 236, 236, 240 },
    line:         kgpui::Color = kgpui::Color { 228, 228, 231 },
    line_strong:  kgpui::Color = kgpui::Color { 200, 200, 206 },
    strong:       kgpui::Color = kgpui::Color { 9, 9, 11 },
    ink:          kgpui::Color = kgpui::Color { 24, 24, 27 },
    muted:        kgpui::Color = kgpui::Color { 113, 113, 122 },
    faint:        kgpui::Color = kgpui::Color { 161, 161, 170 },
    primary:      kgpui::Color = kgpui::Color { 24, 24, 27 },
    on_primary:   kgpui::Color = kgpui::Color { 255, 255, 255 },
    green_ink:    kgpui::Color = kgpui::Color { 21, 128, 61 },
    amber_ink:    kgpui::Color = kgpui::Color { 180, 83, 9 },
    danger:       kgpui::Color = kgpui::Color { 220, 38, 38 },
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
        return if dark { hex(0x3b82f6) } else { hex(0x2563eb) };
    }
    if accent == ACCENT_VIOLET {
        return if dark { hex(0x8b5cf6) } else { hex(0x7c3aed) };
    }
    if accent == ACCENT_TEAL {
        return if dark { hex(0x14b8a6) } else { hex(0x0d9488) };
    }
    if accent == ACCENT_ROSE {
        return if dark { hex(0xf43f5e) } else { hex(0xe11d48) };
    }
    if accent == ACCENT_AMBER {
        return if dark { hex(0xf59e0b) } else { hex(0xd97706) };
    }
    return if dark { kgpui::gray(245) } else { kgpui::gray(18) };
}

fn accent_label(accent: i32) -> const u8[:] {
    if accent == ACCENT_BLUE { return "Blue"; }
    if accent == ACCENT_VIOLET { return "Violet"; }
    if accent == ACCENT_TEAL { return "Teal"; }
    if accent == ACCENT_ROSE { return "Rose"; }
    if accent == ACCENT_AMBER { return "Amber"; }
    return "Neutral";
}

fn palette(dark: bool, accent: i32) -> Palette {
    let prim = accent_color(accent, dark);
    let on_prim = if accent == ACCENT_NEUTRAL && dark { kgpui::gray(12) } else { kgpui::gray(255) };
    if dark {
        return Palette {
            dark:        true,
            canvas:      hex(0x09090b),
            sidebar:     hex(0x111114),
            panel:       hex(0x141418),
            card:        hex(0x1b1b20),
            tray:        hex(0x222228),
            chip:        hex(0x2a2a32),
            hover:       hex(0x26262e),
            line:        hex(0x2c2c34),
            line_strong: hex(0x3f3f4a),
            strong:      hex(0xfafafa),
            ink:         hex(0xe4e4e7),
            muted:       hex(0xa1a1aa),
            faint:       hex(0x71717a),
            primary:     prim,
            on_primary:  on_prim,
            green_ink:   hex(0x4ade80),
            amber_ink:   hex(0xfbbf24),
            danger:      hex(0xf87171),
        };
    }
    return Palette {
        dark:        false,
        canvas:      hex(0xfafafa),
        sidebar:     hex(0xf4f4f5),
        panel:       hex(0xffffff),
        card:        hex(0xffffff),
        tray:        hex(0xf4f4f5),
        chip:        hex(0xebebee),
        hover:       hex(0xececf0),
        line:        hex(0xe4e4e7),
        line_strong: hex(0xc8c8ce),
        strong:      hex(0x09090b),
        ink:         hex(0x18181b),
        muted:       hex(0x71717a),
        faint:       hex(0xa1a1aa),
        primary:     prim,
        on_primary:  on_prim,
        green_ink:   hex(0x15803d),
        amber_ink:   hex(0xb45309),
        danger:      hex(0xdc2626),
    };
}

fn tr(zh: bool, en_text: const u8[:], zh_text: const u8[:]) -> const u8[:] {
    return if zh { zh_text } else { en_text };
}
