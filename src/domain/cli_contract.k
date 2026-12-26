// Stable KChat command descriptions, validation and output policy. No transport or I/O.
namespace cli_contract;
import std;
import json;
import src.domain.json_codec;

struct Operation {
    name: u8[..64] = "",
    summary: u8[..256] = "",
    schema: u8[..1024] = "",
    writes: bool = false,
    authenticated: bool = false,
}

fn add(ops: Operation[>..]&, name: const u8[:], summary: const u8[:], schema: const u8[:], writes: bool, authenticated: bool) {
    assert(name.len > 0 && name.len <= 64 && find(name, ".") > 0);
    assert(summary.len > 0 && summary.len <= 256 && schema.len <= 1024);
    for op in ops { assert(op.name[..] != name); }
    var op = Operation { writes: writes, authenticated: authenticated, .. };
    op.name.append(name);
    op.summary.append(summary);
    op.schema.append(schema);
    ops.push(op);
}

fn allowed(writes: bool, confirmed: bool, dry_run: bool) -> bool
    ensures no_dry_run_effects: !dry_run || !result
    ensures no_implicit_write: !writes || confirmed || !result
    ensures allow_explicit: dry_run || (writes && !confirmed) || result
{
    return !dry_run && (!writes || confirmed);
}

fn session_allowed(active: bool, same_server: bool, retired: bool) -> bool
    ensures isolate_credentials: !result || (active && same_server && !retired)
    ensures allow_current: !active || !same_server || retired || result
{
    return active && same_server && !retired;
}

fn sensitive(key: const u8[:]) -> bool {
    var name: u8[>..] = [];
    for ch in key {
        if ch != '_' && ch != '-' { name.push(ch); }
    }
    to_lower(name[..]);
    let k = name[..];
    return ends_with(k, "token") || ends_with(k, "secret") || ends_with(k, "password") ||
        ends_with(k, "authorization") || ends_with(k, "apikey") || ends_with(k, "privatekey") ||
        k == "conf" || ends_with(k, "auth") || k == "signature" || k == "cookie" || k == "setcookie" || k == "mnemonic";
}

recursive fn encode_node(n: json::Node?, out: u8[>..]&, depth: i64) -> bool {
    guard n else { return false; }
    if depth > 48 { return false; }
    var object = false;
    match n.val {
        Null => { out.append("null"); return true; },
        Bool b => { out.append(if b.v { "true" } else { "false" }); return true; },
        Int i => { format(out, i.v); return true; },
        Num f => { json::format_number(out, f.v); return true; },
        Str s => { json::format_string(out, s.s); return true; },
        Arr => {},
        Obj => { object = true; },
    }
    out.push(if object { '{' } else { '[' });
    var comma = false;
    var item = n.first;
    while item {
        if !object || !sensitive(item.key) {
            if comma { out.push(','); }
            if object { json_codec::jb_key(out, item.key, false); }
            if !encode_node(item, out, depth + 1) { return false; }
            comma = true;
        }
        item .= item.next;
    }
    out.push(if object { '}' } else { ']' });
    return true;
}

fn encode_public(n: json::Node?, out: u8[>..]&) -> bool {
    return encode_node(n, out, 0);
}

fn has_type(value: json::Node?, kind: const u8[:]) -> bool {
    guard value else { return false; }
    match value.val {
        Str txt => { return kind == "string" && find(txt.s, "\x00") < 0; },
        Int => { return kind == "integer"; },
        Bool => { return kind == "boolean"; },
        Arr => {
            if kind != "array" { return false; }
            var item = value.first;
            while item {
                let v, ok = json::as_string(item);
                if !ok || trim(v).len == 0 || find(v, "\x00") >= 0 { return false; }
                item .= item.next;
            }
            return true;
        },
        Obj => { return kind == "object"; },
        _ => { return false; },
    }
}

fn next_field(schema: const u8[:], pos: i64&) -> const u8[:], const u8[:], bool {
    let start = pos;
    while pos < schema.len && schema[pos] != ':' { pos += 1; }
    assert(pos > start && pos < schema.len);
    let opt = schema[pos - 1] == '?';
    let stop = if opt { pos - 1 } else { pos };
    pos += 1;
    let begin = pos;
    while pos < schema.len && schema[pos] != ',' { pos += 1; }
    let end = pos;
    if pos < schema.len { pos += 1; }
    return schema[start..stop], schema[begin..end], opt;
}

fn validate(schema: const u8[:], input: const u8[:], err: u8[>..]&) -> bool {
    if input.len == 0 || input.len > 1048576 { err.append("Expected 1 to 1048576 bytes of JSON"); return false; }
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, issue = json::parse(input, nodes, dec);
    if issue.len != 0 || !root || !has_type(root, "object") {
        err.append("Expected a JSON object"); return false;
    }
    var pos: i64 = 0;
    var found: i64 = 0;
    while pos < schema.len {
        let key, kind, optional = next_field(schema, pos);
        let value = json::member(root, key);
        if value {
            found += 1;
            if !has_type(value, kind) { format(err, "Expected ", key, " to be ", kind); return false; }
            if key == "files" {
                match value.val {
                    Arr a => { if a.count < 1 || a.count > 9 { err.append("Expected 1 to 9 file paths"); return false; } },
                    _ => { return false; },
                }
            }
            let v, str_ok = json::as_string(value);
            if str_ok && !optional && trim(v).len == 0 { format(err, "Empty field: ", key); return false; }
        } else if !optional { format(err, "Missing field: ", key); return false; }
    }
    match root.val {
        Obj o => {
            if o.count != found { err.append("Unknown or duplicate field. See the command inputSchema."); return false; }
        },
        _ => { return false; },
    }
    return true;
}

fn describe(op: const Operation&, out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out, "name", op.name[..], false);
    json_codec::jb_str(out, "description", op.summary[..], true);
    json_codec::jb_bool(out, "requiresConfirmation", op.writes, true);
    json_codec::jb_bool(out, "requiresSession", op.authenticated, true);
    json_codec::jb_bool(out, "requiresAdmin", starts_with(op.name[..], "admin."), true);
    out.append(",\"inputSchema\":{\"type\":\"object\",\"additionalProperties\":false,\"properties\":{");
    var required: u8[>..] = [];
    var pos: i64 = 0;
    while pos < op.schema.len {
        if pos > 0 { out.push(','); }
        let key, kind, optional = next_field(op.schema[..], pos);
        json_codec::jb_key(out, key, false);
        out.push('{');
        json_codec::jb_str(out, "type", kind, false);
        if !optional && kind == "string" { out.append(",\"minLength\":1"); }
        if kind == "array" {
            out.append(",\"items\":{\"type\":\"string\",\"minLength\":1}");
            if key == "files" { out.append(",\"minItems\":1,\"maxItems\":9"); }
        }
        out.push('}');
        if !optional {
            if required.len > 0 { required.push(','); }
            json::format_string(required, key);
        }
    }
    out.append("},\"required\":[");
    out.append(required[..]);
    out.append("]}}");
}
