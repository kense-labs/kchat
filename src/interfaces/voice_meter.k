// Stable hit-test geometry during recording. The most recent levels are
// aligned at the trailing edge. Missing history is rendered as faint dots.
namespace voice_meter;

import std;
import kgpui;
import src.domain.voice;
import src.interfaces.theme;

const BAR_COUNT: i64 = 24;
const FIRST_BAR: i64 = 24650;
const INDICATOR: i64 = 2463;

fn sample_index(length: i64, position: i64) -> i64
    ensures inside: result == -1 || (result >= 0 && result < length)
    ensures padded: length < 0 || length > 36 || position < 0 || position >= 24 || length + position >= 24 || result == -1
    ensures newest: length <= 0 || length > 36 || position != 23 || result == length - 1
{
    if length <= 0 || length > voice::WAVE_BARS || position < 0 || position >= BAR_COUNT { return -1; }
    let index = length - BAR_COUNT + position;
    return if index < 0 { -1 } else { index };
}

fn color(dark: bool, discard: bool = false) -> kgpui::Color {
    if discard { return theme::hex(0xfa5151); }
    return if dark { theme::hex(0x10b981) } else { theme::hex(0x07c160) };
}

fn paint(scene: kgpui::Scene&, id: i64, box: kgpui::Rect, mask: kgpui::Rect,
         levels: const f32[:], phase: i32, dark: bool, reduced_motion: bool, now_ms: i64, dpi: f32, discard: bool = false, note: bool = false) {
    let frozen = phase == voice::PHASE_FINALIZING;
    if id == INDICATOR {
        let alpha: f32 = if frozen { 0.55 } else if reduced_motion || (now_ms / 380) % 2 == 0 { 1.0 } else { 0.45 };
        scene.draw(mask, box, color(dark,discard), kgpui::Paint.Fill { box.w * 0.5 }, alpha);
    } else if id >= FIRST_BAR && id < FIRST_BAR + BAR_COUNT {
        let index = sample_index(levels.len, id - FIRST_BAR);
        let height = voice::bar_height(if index < 0 { 0.0 } else { levels[index] }) * dpi;
        let alpha: f32 = if frozen { 0.50 } else if index < 0 { 0.28 } else { 0.92 };
        let rect = kgpui::Rect { box.x, box.y + (box.h - height) * 0.5, box.w, height };
        let ink = if discard { theme::hex(0xffffff) } else if note { theme::hex(0x00a465) } else { color(dark) };
        scene.draw(mask, rect, ink, kgpui::Paint.Fill { rect.w * 0.5 }, alpha);
    }
}
