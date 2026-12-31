namespace plugin_card;

import json;

fn valid_length(size: i64, limit: i64) -> bool
    ensures bounded: result == (size > 0 && size <= limit)
{
    return size > 0 && size <= limit;
}

fn id_byte(b: u8, first: bool, after_dot: bool, last: bool) -> bool
    ensures initial: !first || result == (b >= 'a' && b <= 'z')
    ensures separator: b != '.' || result == (!first && !after_dot && !last)
    ensures alphabet: !result || (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b == '.' || b == '-' || b == '_'
{
    if b >= 'a' && b <= 'z' { return true; }
    if first { return false; }
    if b == '.' { return !after_dot && !last; }
    return (b >= '0' && b <= '9') || b == '-' || b == '_';
}

fn valid_id(id: const u8[:]) -> bool {
    if !valid_length(id.len,64) { return false; }
    for i in id.len {
        if !id_byte(id[i],i == 0,i > 0 && id[i-1] == '.',i == id.len-1) { return false; }
    }
    return true;
}

// Clients display only inert card titles. Do not interpret plugin actions.
fn valid(wire: const u8[:]) -> bool {
    if !valid_length(wire.len,4096) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(wire,nodes,decoded);
    guard root else { return false; }
    if err.len > 0 { return false; }
    let version, vok = json::as_i64(json::member(root,"v"));
    let plugin, pok = json::as_string(json::member(root,"pluginId"));
    let kind, kok = json::as_string(json::member(root,"cardType"));
    let title, tok = json::as_string(json::member(root,"title"));
    return vok && version == 1 && pok && valid_id(plugin) && kok && valid_length(kind.len,32) &&
           tok && valid_length(title.len,96);
}
