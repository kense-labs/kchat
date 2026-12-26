namespace host_platform;

import std;
import os;

// K reports Darwin on Apple desktops. Accept the legacy spelling as well.
fn is_macos_name(name: const u8[:]) -> bool {
    return name == "darwin" || name == "macos" || name == "osx";
}

fn is_macos() -> bool {
    var name: u8[>..] = [];
    return host_os(name) && is_macos_name(name[..]);
}
