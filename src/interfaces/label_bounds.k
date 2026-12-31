// Preserve clipping and alignment when handing an unbounded label to the
// desktop glyph cache. Its width key accepts only nonnegative values.
namespace label_bounds;

import std;
import kgpui;
import kgpui.desktop;
import src.interfaces.ui;

fn valid_span(start: i64, length: i64, capacity: i64) -> bool
    ensures inside: !result || (start >= 0 && start <= capacity && length >= 0 && length <= capacity - start)
    ensures covered: start < 0 || start > capacity || length < 0 || length > capacity - start || result
{
    return start >= 0 && start <= capacity && length >= 0 && length <= capacity - start;
}

fn expand(rect: kgpui::Rect&, clip: kgpui::Rect&, width: f32, left: bool, right: bool) {
    if width <= rect.w { return; }
    clip = kgpui::intersection(clip, rect);
    rect.x -= kgpui::label_offset(width - rect.w, left, right);
    rect.w = width;
}

fn prepare(scene: kgpui::Scene&, fonts: desktop::Fonts) {
    if fonts.faces.len == 0 || fonts.scale < 1 || fonts.scale > 8 { return; }
    for i in scene.commands.len {
        var c = scene.commands[i];
        match c.paint {
            Text t => {
                if t.ellipsis || c.rect.w <= 0 || c.rect.h <= 0 { continue; }
                assert(valid_span(t.start, t.length, scene.bytes.len));
                let text = scene.bytes[t.start..t.start + t.length];
                let size = if t.size > 0 { t.size } else { fonts.default_size };
                let mono = t.mono && fonts.mono_faces.len > 0;
                let scale = fonts.scale;
                var width = kchat_ui::measured_label_width(text, size, t.weight, scale, t.rtl, mono);
                if width < 0 {
                    let faces = if mono { fonts.mono_faces } else { fonts.faces };
                    var layout = kgpui::LabelLayout { .. };
                    if layout.layout_weighted(faces, text, size * scale, t.weight, -1,
                                              if t.rtl { kgpui::Direction.Rtl } else { kgpui::Direction.Ltr }) {
                        width = layout.width / scale;
                    }
                }
                // Keep the original clip even if a long label begins outside
                // its box. One physical pixel covers measurement rounding.
                if width > 0 { expand(c.rect, c.clip, width + 1.0 / scale, t.left, t.right); }
                c.paint = kgpui::Paint.Text { t.start, t.length, t.size, t.left, true, t.rtl, t.weight, t.right, t.mono };
                scene.commands[i] = c;
            },
            _ => {},
        }
    }
}
