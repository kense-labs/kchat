//! KUI website theme palettes (Neutral, Blue, Violet, Teal, Rose, Amber) and bilingual helpers.
//!
//! Matches the exact palette table in `KUI/DESIGN.md`.

use gpui::{AnyElement, App, Hsla, rgb, transparent_black};
use kui::{
    foundation::{AccentPalette, Theme, ThemeMode},
    primitives::{control::UiLanguage, pro_icons::pro_svg},
};

/// Authentic Kense folded-ribbon architectural K monolith (`viewBox="0 0 64 64"`),
/// matching `KUI/website/site/src/brand_marks.rs` (`silhouette_paths("klang")`).
const KENSE_RIBBON_K_SVG: &str = r##"<path fill="currentColor" fill-opacity="0.94" d="M11 12a3 3 0 0 1 3-3h5a3 3 0 0 1 3 3v40a3 3 0 0 1-3 3h-5a3 3 0 0 1-3-3Z"/><path fill="currentColor" fill-opacity="0.54" d="M23 29.5 40.5 9H52.5L33.5 31.5H23Z"/><path fill="currentColor" fill-opacity="0.9" d="M32.5 29.5 53.5 55H40.5L23 34V29.5Z"/>"##;

pub fn kense_mark(side: f32, color: Hsla) -> AnyElement {
    pro_svg("0 0 64 64", KENSE_RIBBON_K_SVG, side, color)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum KuiAccent {
    #[default]
    Neutral,
    Blue,
    Violet,
    Teal,
    Rose,
    Amber,
}

impl KuiAccent {
    pub const ALL: [Self; 6] = [
        Self::Neutral,
        Self::Blue,
        Self::Violet,
        Self::Teal,
        Self::Rose,
        Self::Amber,
    ];

    pub fn id(self) -> &'static str {
        match self {
            Self::Neutral => "neutral",
            Self::Blue => "blue",
            Self::Violet => "violet",
            Self::Teal => "teal",
            Self::Rose => "rose",
            Self::Amber => "amber",
        }
    }

    pub fn label(self, cx: &App) -> &'static str {
        match self {
            Self::Neutral => tr(cx, "Neutral", "默认黑白"),
            Self::Blue => tr(cx, "Blue", "钴蓝"),
            Self::Violet => tr(cx, "Violet", "紫罗兰"),
            Self::Teal => tr(cx, "Teal", "青碧"),
            Self::Rose => tr(cx, "Rose", "玫瑰"),
            Self::Amber => tr(cx, "Amber", "琥珀"),
        }
    }

    pub fn swatch(self, dark: bool) -> Hsla {
        match (self, dark) {
            (Self::Neutral, false) => rgb(0x000000).into(),
            (Self::Neutral, true) => rgb(0xffffff).into(),
            (Self::Blue, false) => rgb(0x245bc4).into(),
            (Self::Blue, true) => rgb(0x8bb4ff).into(),
            (Self::Violet, false) => rgb(0x7142b6).into(),
            (Self::Violet, true) => rgb(0xbc9cff).into(),
            (Self::Teal, false) => rgb(0x08776d).into(),
            (Self::Teal, true) => rgb(0x68d4c4).into(),
            (Self::Rose, false) => rgb(0xb93c67).into(),
            (Self::Rose, true) => rgb(0xff94b3).into(),
            (Self::Amber, false) => rgb(0x955a08).into(),
            (Self::Amber, true) => rgb(0xf4be69).into(),
        }
    }

    pub fn palette(self) -> AccentPalette {
        match self {
            Self::Neutral => AccentPalette {
                light: transparent_black(),
                dark: transparent_black(),
            },
            _ => AccentPalette {
                light: self.swatch(false),
                dark: self.swatch(true),
            },
        }
    }
}

pub fn apply_accent(accent: KuiAccent, cx: &mut App) {
    Theme::global_mut(cx).set_accent(accent.palette());
}

pub fn toggle_theme_mode(cx: &mut App) {
    let next = Theme::global(cx).mode.toggle();
    Theme::global_mut(cx).set_mode(next);
}

pub fn set_theme_mode(mode: ThemeMode, cx: &mut App) {
    Theme::global_mut(cx).set_mode(mode);
}

pub fn toggle_reduced_motion(cx: &mut App) {
    let t = Theme::global_mut(cx);
    t.reduced_motion = !t.reduced_motion;
}

pub fn toggle_language(cx: &mut App) {
    let next = match UiLanguage::current(cx) {
        UiLanguage::Chinese => UiLanguage::English,
        UiLanguage::English => UiLanguage::Chinese,
    };
    cx.set_global(next);
}

pub fn tr<'a>(cx: &App, en: &'a str, zh: &'a str) -> &'a str {
    UiLanguage::current(cx).text(en, zh)
}
