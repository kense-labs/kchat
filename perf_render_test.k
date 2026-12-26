import std;
import src.domain.media_queue;
import src.domain.thumbnail;
import src.interfaces.motion;

fn check_media_window() {
    var slots: media_queue::Request[>..] = [];
    var bytes: u8[>..] = [];
    for i in media_queue::WINDOW {
        let id = str("image-",i);
        assert(media_queue::register(slots,id[..],"",str("media:",i),i+1,100));
        assert(media_queue::available(slots[..],id[..],"") < 0);
    }
    assert(!media_queue::register(slots,"excess","","media:5",5,100));
    assert(!media_queue::needs_paint(slots[..],12099));
    assert(media_queue::needs_paint(slots[..],12100));
    assert(!media_queue::receive(slots,bytes,"media:old",0,"stale"));
    assert(media_queue::receive(slots,bytes,"media:3",0,"four"));
    assert(media_queue::receive(slots,bytes,"media:0",0,"one"));
    assert(media_queue::receive(slots,bytes,"media:2",1,"denied"));
    assert(media_queue::needs_paint(slots[..],101));
    assert(!media_queue::receive(slots,bytes,"media:3",0,"duplicate"));
    assert(slots[2].ready && slots[2].size == 0 && !slots[1].ready);
    let last = media_queue::offset(3);
    assert(bytes[last..last+4] == "four" && bytes[..3] == "one");
    slots[0] = media_queue::Request { .. };
    assert(media_queue::register(slots,"fresh","","media:6",6,102));
    assert(!media_queue::receive(slots,bytes,"media:0",0,"late"));
    assert(media_queue::response_size(true,thumbnail::MAX_BYTES+1) == 0);
    assert(media_queue::response_size(false,1) == 0);
    assert(media_queue::response_size(true,thumbnail::MAX_BYTES) == thumbnail::MAX_BYTES);
    assert(media_queue::receive(slots,bytes,"media:6",0,"new"));
    assert(media_queue::next_ready(slots[..],102) == 2);
    assert(media_queue::next_ready(slots[..],12100) == 1);
    assert(bytes[..3] == "new" && bytes[last..last+4] == "four");
    assert(bytes.len <= media_queue::WINDOW * thumbnail::MAX_BYTES);
    slots.clear();
    assert(!media_queue::receive(slots,bytes,"media:1",0,"logout"));
}

fn check_scheduling() {
    motion::reset();
    let _ = motion::push_scroll_wheel(230,0.0,96.0,1000,false);
    let moving = motion::tick_frame(0,0,1040,false,true,false);
    assert(moving.paint_dirty && moving.scroll_dirty && !moving.tree_dirty);
    let settled = motion::tick_frame(0,0,1800,false,true,false);
    assert(settled.scroll_dirty && !settled.tree_dirty && !settled.animating);
    assert(motion::engine.scrolls[0].apply_offset && motion::engine.scrolls[0].current_y == 96.0);
    let _ = motion::tick_frame(0,0,1950,false,true,false);
    let _ = motion::tick_frame(0,0,3200,false,true,false);
    assert(!motion::engine.scrolls[0].active);
    let _ = motion::push_scroll_wheel(230,96.0,-16.0,3300,false);
    assert(motion::tick_frame(0,0,3320,false,true,false).scroll_dirty);
    motion::cancel_scroll(230);
    assert(!motion::engine.scrolls[0].apply_offset);
    assert(!motion::tick_frame(0,0,3330,false,true,false).scroll_dirty);
    motion::reset();
    var rebuilt: i64 = 0;
    for i in 240 {
        if motion::tick_frame(0,0,4000 + i*1000/240,false,true,true).tree_dirty { rebuilt += 1; }
    }
    assert(rebuilt == 20);
    print("media window, late replies, scroll settling and 240 Hz typing cadence passed\n");
}
fn main() {
    check_media_window();
    check_scheduling();
}
