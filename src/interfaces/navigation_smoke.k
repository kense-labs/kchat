// Opt-in, local demo only. Send events to this app's own window, without
// moving the hardware cursor or updating SDL's cached motion position.
namespace navigation_smoke_test;

import std;
import gfx;
import kgpui;
import kgpui.macos;

extern ptr fn mouse_event(fp: u64, cls: u64, sel: u64, kind: u64, point: macos::NativePoint, flags: u64,
    timestamp: f64, number: u64, ctx: u64, serial: i64, clicks: i64, pressure: f32) -> u64;
extern ptr fn post_event(fp: u64, app: u64, sel: u64, event: u64, front: u8);

fn native_click(window: u64, tree: const kgpui::Tree&, id: i64, release_outside: bool) {
    assert(window != 0);
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let app = macos::get(macos::cls("NSApplication"), "sharedApplication");
    macos::notify1(macos::system.msg, app, macos::selector("activateIgnoringOtherApps:"), 1);
    macos::notify1(macos::system.msg, window, macos::selector("makeKeyAndOrderFront:"), 0);
    for _ in 30 {
        if macos::get(window, "isKeyWindow") != 0 { break; }
        sleep_ms(10);
    }
    assert(macos::get(window, "isKeyWindow") != 0);
    let num = macos::get(window, "windowNumber");
    let view = macos::get(window, "contentView");
    let bounds = macos::ax_rect(macos::system.msg_stret, view, macos::selector("bounds"));
    let dim = gfx::screen_size();
    for n in tree.nodes {
        if n.id != id { continue; }
        assert(dim.x > 0 && dim.y > 0 && n.bounds.w > 0 && n.bounds.h > 0);
        let x = (n.bounds.x + n.bounds.w * 0.5) * bounds.w / dim.x;
        let y = (n.bounds.y + n.bounds.h * 0.5) * bounds.h / dim.y;
        // Prepend in reverse so no unrelated mouse motion can split this pair.
        for i in 2 {
            let pt = macos::NativePoint { if i == 0 && release_outside { -8.0 } else { x }, bounds.h - y };
            let ev = mouse_event(macos::system.msg, macos::cls("NSEvent"),
                macos::selector("mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:"),
                if i == 0 { 2 } else { 1 }, pt, 0, 0.0, num, 0, id, 1, 1.0);
            assert(ev != 0);
            post_event(macos::system.msg, app, macos::selector("postEvent:atStart:"), ev, 1);
        }
        return;
    }
    assert(false);
}
