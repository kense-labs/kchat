// kgpui ends the current input batch on blur. A macOS activation and its
// first click may arrive in that same graphics frame.
namespace pointer_input;

import std;
import gfx;
import kgpui;
import kgpui.desktop;

fn resume_index(previous: i64, index: i64, lost: bool, gained: bool) -> i64
    requires valid_index: index >= 0 && previous >= -1 && previous <= index
    ensures valid_result: result >= -1 && result <= index
    ensures cancel: !lost || result == 0
    ensures first_gain: lost || !gained || previous != 0 || result == index
    ensures keep: lost || (gained && previous == 0) || result == previous
{
    if lost { return 0; }
    if gained && previous == 0 { return index; }
    return previous;
}

// -1 means no blur, 0 means waiting for focus and a positive index is the
// first gain after the last blur. Never replay the pre-blur prefix.
fn resume_frame(host: desktop::Host&, tree: kgpui::Tree&, bindings: const kgpui::Binding[:], events: const gfx::Event[:], focused: bool) {
    if !focused || events.len < 3 { return; }
    var start: i64 = -1;
    for i in events.len {
        let kind = events[i].kind;
        start = resume_index(start, i, kind == gfx::EVENT_FOCUS_LOST, kind == gfx::EVENT_FOCUS_GAINED);
    }
    if start <= 0 || start >= events.len - 1 { return; }
    var actions: i64[>..<] = [];
    var routes: desktop::EditRoute[>..<] = [];
    let changed = desktop::route_with_edits(tree, host.state, host.pointer, actions, bindings, events[start..], true, routes);
    host.actions.append(actions[..]);
    if host.routes.len == events.len && routes.len == events.len - start {
        for i in routes.len { host.routes[start + i] = routes[i]; }
    }
    if changed { host.dirty = true; }
}

// The rail never owns a text drag or a splitter. kgpui has already required
// a matching press/release on the button. An earlier consumed gesture in
// this frame must not discard that independent click.
fn allow_action(consumed: bool, rail: bool) -> bool
    ensures independent: !rail || result
    ensures other: rail || result == !consumed
{
    return !consumed || rail;
}
