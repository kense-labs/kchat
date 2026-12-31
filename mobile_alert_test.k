import std;
import os;
import src.infrastructure.push_host;

fn check_publication(dir: const u8[:]) {
    let owner = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    let id = "0123456789ABCDefghijklmn";
    var value: u8[>..] = [];
    assert(push_host::write(dir, "available", "1"));
    assert(push_host::opt_in(dir, owner));
    assert(push_host::write(dir, "status", "ready"));
    assert(push_host::write(dir, "token", "current"));
    assert(!push_host::bind(dir, owner, "old", id));
    assert(!push_host::bind(dir, owner, "current", "0123456789ABCDefghijklm_"));
    assert(!push_host::flag(dir, "bound") && !push_host::read(dir, "registration", 24, value));
    assert(push_host::write(dir, "owner", "different"));
    assert(!push_host::bind(dir, owner, "current", id));
    assert(push_host::write(dir, "owner", owner));
    assert(push_host::write(dir, "status", "denied"));
    assert(!push_host::bind(dir, owner, "current", id));
    assert(!push_host::flag(dir, "bound") && !push_host::read(dir, "registration", 24, value));
    assert(push_host::write(dir, "status", "ready"));
    // A directory blocks the atomic rename even in a privileged test process.
    let path = str(dir, "/kmobile_push_registration");
    assert(os::delete_file(path[..]) && os::make_dir_all(path[..]));
    assert(!push_host::bind(dir, owner, "current", id) && !push_host::flag(dir, "bound"));
    assert(os::remove_dir_all(path[..]));
    assert(push_host::bind(dir, owner, "current", id));
    assert(push_host::flag(dir, "bound") && push_host::read(dir, "registration", 24, value) && value[..] == id);
    assert(push_host::reset(dir));
    assert(!push_host::bind(dir, owner, "current", id));
    assert(!push_host::flag(dir, "bound") && !push_host::read(dir, "registration", 24, value));
}

fn main() {
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-alert-", dir));
    defer { let _ = os::remove_dir_all(dir[..]); };
    assert(!push_host::save_alert("", true, false));
    var mode: u8[>..] = [];
    assert(!push_host::read(dir[..], "alert", 1, mode));
    assert(push_host::save_alert(dir[..], true, false));
    assert(push_host::read(dir[..], "alert", 1, mode) && mode[..] == "2");
    assert(!push_host::flag(dir[..], "consent") && !push_host::flag(dir[..], "bound"));
    assert(!push_host::save_mention_only("", true));
    assert(push_host::save_mention_only(dir[..], false));
    assert(push_host::read(dir[..], "mention_only", 1, mode) && mode[..] == "0");
    assert(push_host::save_mention_only(dir[..], true));
    assert(push_host::flag(dir[..], "mention_only"));
    assert(push_host::write(dir[..], "registration", "0123456789ABCDefghijklmn"));
    assert(push_host::write(dir[..], "bound", "1"));
    for sound in [true, false] {
        assert(push_host::save_alert(dir[..], sound, true));
        assert(push_host::read(dir[..], "alert", 1, mode) && mode[..] == "0");
    }
    assert(push_host::save_alert(dir[..], false, false));
    assert(push_host::flag(dir[..], "bound"));
    assert(push_host::reset(dir[..]));
    assert(!push_host::flag(dir[..], "bound"));
    assert(!push_host::read(dir[..], "registration", 24, mode));
    assert(push_host::flag(dir[..], "mention_only"));
    assert(push_host::read(dir[..], "alert", 1, mode) && mode[..] == "1");
    assert(push_host::write(dir[..], "alert", "broken"));
    assert(push_host::save_alert(dir[..], true, false));
    assert(push_host::read(dir[..], "alert", 1, mode) && mode[..] == "2");
    check_publication(dir[..]);
    print("mobile alert preferences and push registration passed\n");
}
