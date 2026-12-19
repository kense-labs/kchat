// KChat Client Interfaces Layer: Official Kense OS Geometric Mark (KenseMark) Vector Rasterizer.
// Matches `kense/packages/kense-ui/src/icons.tsx` KenseMark (viewBox 0 0 100 100).

namespace brand;

import std;
import kgpui;

const ASSET_KENSE_LOGO_LIGHT: i64 = 9001; // White KenseMark for dark obsidian surfaces
const ASSET_KENSE_LOGO_DARK:  i64 = 9002; // Ink KenseMark for light surfaces

const KENSE_MARK_SVG_PATH = "M33.8 14.6V46.7L47.0 35.8L52.2 41.3L38.0 54.0H57.4L85.8 86.4H57.3L34.0 61.2V72.5L17.6 86.8H14.2V34.0Z M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z";

fn rasterize_kense_mark(size_px: i64, tint: kgpui::Color, out_rgba: u8[>..]&) -> bool {
    out_rgba.clear();
    if size_px < 8 || size_px > 512 { return false; }
    var path = kgpui::SvgPath { .. };
    let scale = (size_px as f32) / 100.0;
    if !path.svg_path(KENSE_MARK_SVG_PATH, scale, kgpui::Point { 0, 0 }) {
        return false;
    }
    var mask = kgpui::StrokeMask { .. };
    if !mask.reset(size_px, size_px) || !mask.fill_svg(path) {
        return false;
    }
    mask.tint(tint);
    out_rgba.append(mask.rgba[..]);
    return out_rgba.len == size_px * size_px * 4;
}
