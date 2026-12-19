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
    sidebar:      kgpui::Color = kgpui::Color { 248, 248, 250 },
    rail:         kgpui::Color = kgpui::Color { 20, 20, 19 },
    rail_hover:   kgpui::Color = kgpui::Color { 38, 38, 42 },
    rail_ink:     kgpui::Color = kgpui::Color { 245, 245, 247 },
    rail_muted:   kgpui::Color = kgpui::Color { 161, 161, 170 },
    panel:        kgpui::Color = kgpui::Color { 255, 255, 255 },
    card:         kgpui::Color = kgpui::Color { 255, 255, 255 },
    tray:         kgpui::Color = kgpui::Color { 242, 243, 247 },
    chip:         kgpui::Color = kgpui::Color { 234, 236, 242 },
    hover:        kgpui::Color = kgpui::Color { 236, 238, 244 },
    bubble_in:    kgpui::Color = kgpui::Color { 241, 242, 246 },
    brand_soft:   kgpui::Color = kgpui::Color { 238, 240, 255 },
    line:         kgpui::Color = kgpui::Color { 228, 228, 231 },
    line_strong:  kgpui::Color = kgpui::Color { 204, 206, 214 },
    strong:       kgpui::Color = kgpui::Color { 20, 20, 19 },
    ink:          kgpui::Color = kgpui::Color { 24, 24, 27 },
    muted:        kgpui::Color = kgpui::Color { 113, 113, 122 },
    faint:           kgpui::Color = kgpui::Color { 161, 161, 170 },
    primary:         kgpui::Color = kgpui::Color { 78, 96, 255 },
    primary_hover:   kgpui::Color = kgpui::Color { 63, 81, 245 },
    primary_pressed: kgpui::Color = kgpui::Color { 51, 68, 220 },
    on_primary:      kgpui::Color = kgpui::Color { 255, 255, 255 },
    green_ink:       kgpui::Color = kgpui::Color { 22, 163, 74 },
    amber_ink:       kgpui::Color = kgpui::Color { 217, 119, 6 },
    danger:          kgpui::Color = kgpui::Color { 220, 38, 38 },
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
        return if dark { hex(0x6373ff) } else { hex(0x4e60ff) };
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
    return if dark { kgpui::gray(242) } else { hex(0x141413) };
}

fn accent_hover_color(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_BLUE { return if dark { hex(0x7482ff) } else { hex(0x3f51f5) }; }
    if accent == ACCENT_VIOLET { return if dark { hex(0x9b72fa) } else { hex(0x6d28d9) }; }
    if accent == ACCENT_TEAL { return if dark { hex(0x2dd4bf) } else { hex(0x0f766e) }; }
    if accent == ACCENT_ROSE { return if dark { hex(0xfb7185) } else { hex(0xbe123c) }; }
    if accent == ACCENT_AMBER { return if dark { hex(0xfbbf24) } else { hex(0xb45309) }; }
    return if dark { kgpui::gray(224) } else { hex(0x292927) };
}

fn accent_pressed_color(accent: i32, dark: bool) -> kgpui::Color {
    if accent == ACCENT_BLUE { return if dark { hex(0x5263f0) } else { hex(0x3344dc) }; }
    if accent == ACCENT_VIOLET { return if dark { hex(0x7c3aed) } else { hex(0x5b21b6) }; }
    if accent == ACCENT_TEAL { return if dark { hex(0x0d9488) } else { hex(0x115e59) }; }
    if accent == ACCENT_ROSE { return if dark { hex(0xe11d48) } else { hex(0x9f1239) }; }
    if accent == ACCENT_AMBER { return if dark { hex(0xd97706) } else { hex(0x92400e) }; }
    return if dark { kgpui::gray(204) } else { hex(0x0a0a09) };
}

fn accent_label(accent: i32) -> const u8[:] {
    if accent == ACCENT_BLUE { return "Kense Blue"; }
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
    if idx == 0 { return hex(0x4e60ff); }
    if idx == 1 { return hex(0x0d9488); }
    if idx == 2 { return hex(0x7c3aed); }
    if idx == 3 { return hex(0xe11d48); }
    if idx == 4 { return hex(0xd97706); }
    return hex(0x2563eb);
}

fn palette(dark: bool, accent: i32) -> Palette {
    let prim = accent_color(accent, dark);
    let prim_hv = accent_hover_color(accent, dark);
    let prim_pr = accent_pressed_color(accent, dark);
    let on_prim = if accent == ACCENT_NEUTRAL && dark { kgpui::gray(14) } else { kgpui::gray(255) };
    if dark {
        return Palette {
            dark:            true,
            canvas:          hex(0x0b0b0f),
            sidebar:         hex(0x131319),
            rail:            hex(0x09090d),
            rail_hover:      hex(0x20202a),
            rail_ink:        hex(0xf4f4f6),
            rail_muted:      hex(0x9898a6),
            panel:           hex(0x16161d),
            card:            hex(0x1b1b24),
            tray:            hex(0x22222c),
            chip:            hex(0x2b2b37),
            hover:           hex(0x272733),
            bubble_in:       hex(0x23232e),
            brand_soft:      hex(0x1f2340),
            line:            hex(0x2c2c38),
            line_strong:     hex(0x404052),
            strong:          hex(0xfafafc),
            ink:             hex(0xe7e7ee),
            muted:           hex(0x9e9ead),
            faint:           hex(0x707080),
            primary:         prim,
            primary_hover:   prim_hv,
            primary_pressed: prim_pr,
            on_primary:      on_prim,
            green_ink:       hex(0x4ade80),
            amber_ink:       hex(0xfbbf24),
            danger:          hex(0xf87171),
        };
    }
    return Palette {
        dark:            false,
        canvas:          hex(0xf5f5f5),
        sidebar:         hex(0xf8f8fa),
        rail:            hex(0x141413),
        rail_hover:      hex(0x28282b),
        rail_ink:        hex(0xfafafa),
        rail_muted:      hex(0xa1a1aa),
        panel:           hex(0xffffff),
        card:            hex(0xffffff),
        tray:            hex(0xf2f3f7),
        chip:            hex(0xeaecef),
        hover:           hex(0xebedf2),
        bubble_in:       hex(0xf1f2f6),
        brand_soft:      hex(0xeef0ff),
        line:            hex(0xe4e4e7),
        line_strong:     hex(0xc8cad4),
        strong:          hex(0x141413),
        ink:             hex(0x18181b),
        muted:           hex(0x71717a),
        faint:           hex(0xa1a1aa),
        primary:         prim,
        primary_hover:   prim_hv,
        primary_pressed: prim_pr,
        on_primary:      on_prim,
        green_ink:       hex(0x16a34a),
        amber_ink:       hex(0xd97706),
        danger:          hex(0xdc2626),
    };
}

fn tr(zh: bool, en_text: const u8[:], zh_text: const u8[:]) -> const u8[:] {
    return if zh { zh_text } else { en_text };
}
