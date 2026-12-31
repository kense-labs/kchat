// Opt-in visible demo workload. The clock here measures the client loop,
// including the swapchain wait, not the instant a drawable reaches the panel.
namespace frame_benchmark;

import std;
import time;
import kgpui;
import src.application.chat_state;
import src.interfaces.ui;

const VISIT_FRAMES: i64 = 240;
const FRAMES: i64 = VISIT_FRAMES * 2;

root struct Run {
    enabled: bool = false,
    frame: i64 = 0,
    start_ns: i64 = 0,
    submit_ns: i64 = 0,
    interval: i64[>..] = [],
    work: i64[>..] = [],
    scrolls: i64 = 0,
}

fn p95_index(n: i64) -> i64
    requires n >= 20
    ensures valid: result >= 0 && result < n
    ensures tail: n - 1 - result == n / 20
{
    return n - 1 - n / 20;
}

fn seed(st: chat_state::KChatState&) {
    assert(st.demo && st.messages.len >= 2);
    st.messages.resize(2, chat_state::ChatMessage { .. });
    for i in 2..100 {
        var m = st.messages[i % 2];
        chat_state::set128(m.msg_id, str("frame-", i));
        m.msg_time = 1730000010000 + i * 30000;
        m.text.clear();
        m.text.append(str("第 ", i, " 条消息。新版本已经准备好了，下午一起检查。KChat desktop."));
        st.messages.push(m);
    }
}

fn advance(run: Run&, st: chat_state::KChatState&, tree: kgpui::Tree&) {
    assert(st.demo && run.frame >= 0 && run.frame < FRAMES);
    let step = run.frame % VISIT_FRAMES;
    let scroll = kgpui::scroll_handle(230);
    let extent = scroll.max_offset(tree).y;
    assert(extent > 0);
    let distance = if step < 120 { step } else { 239 - step };
    let before = scroll.offset(tree).y;
    assert(scroll.set_offset(tree, kgpui::Point { 0, extent * distance / 120 }));
    if scroll.offset(tree).y != before { run.scrolls += 1; }
    if step % 16 == 0 { st.in_composer.clear(); chat_state::reset_cursor(st); }
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_COMPOSER, "测"));
}

fn submitted(run: Run&) {
    run.submit_ns = time::monotonic_ns();
    assert(run.submit_ns >= run.start_ns);
    run.work.push(run.submit_ns - run.start_ns);
}

fn begin(run: Run&) -> bool {
    let now = time::monotonic_ns();
    if run.frame > 0 {
        assert(now >= run.submit_ns && run.submit_ns >= run.start_ns);
        run.interval.push(now - run.start_ns);
        if run.frame % VISIT_FRAMES == 0 {
            assert(run.interval.len == VISIT_FRAMES && run.work.len == VISIT_FRAMES && run.scrolls >= VISIT_FRAMES - 4);
            let first_ns = run.interval[0];
            sort(run.interval[..]);
            sort(run.work[..]);
            let idx = p95_index(run.interval.len);
            print(str("KChat frame visit=", run.frame / VISIT_FRAMES, " samples=", run.interval.len,
                " scrolls=", run.scrolls, " first_us=", first_ns / 1000, " loop_p95_us=", run.interval[idx] / 1000,
                " work_p95_us=", run.work[idx] / 1000, "\n"));
            run.interval.clear();
            run.work.clear();
            run.scrolls = 0;
        }
    }
    if run.frame == FRAMES { return false; }
    run.start_ns = time::monotonic_ns();
    return true;
}
