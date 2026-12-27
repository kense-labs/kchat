namespace chat_links;

import std;
import .link_preview;

fn valid_range(start: i64, end: i64, size: i64) -> bool
    requires message_size: size >= 0 && size <= 2048
    ensures bounded: !result || (start >= 0 && end > start && end <= size)
    ensures exact: result == (start >= 0 && start < end && end <= size)
{
    return start >= 0 && start < end && end <= size;
}

fn delimiter(s: const u8[:], i: i64) -> bool {
    let b = s[i];
    if b <= 32 || b == 127 || b == '"' || b == '<' || b == '>' || b == 96 { return true; }
    if b < 128 || i + 3 > s.len { return false; }
    let a = s[i+1];
    let c = s[i+2];
    if b == 0xe3 && a == 0x80 && c >= 0x80 && c <= 0x9f { return true; }
    if b == 0xe2 && a == 0x80 && c >= 0x80 && c <= 0xae { return true; }
    return b == 0xef && a == 0xbc && (c == 0x81 || c == 0x88 || c == 0x89 || c == 0x8c ||
        c == 0x8e || c == 0x9a || c == 0x9b || c == 0x9f);
}

// Return byte offsets into the displayed text. Opening a user-selected link
// does not depend on permission to fetch its metadata in the background.
fn next_link(s: const u8[:], from: i64, begin: i64&, end: i64&) -> bool {
    begin = -1;
    end = -1;
    if from < 0 || from >= s.len || s.len > 2048 { return false; }
    var i = from;
    while i < s.len {
        let delta = find(s[i..], "http");
        if delta < 0 { return false; }
        i += delta;
        if !starts_with(s[i..], "https://") && !starts_with(s[i..], "http://") { i += 4; continue; }
        var e = i;
        var depth: i32 = 0;
        while e < s.len && !delimiter(s,e) {
            if s[e] == '(' { depth += 1; }
            if s[e] == ')' {
                if depth == 0 { break; }
                depth -= 1;
            }
            e += 1;
        }
        while e > i {
            let c = s[e-1];
            if c != '.' && c != ',' && c != ';' && c != ':' && c != '!' && c != '?' &&
               c != ']' && c != '}' && c != 39 { break; }
            e -= 1;
        }
        if valid_range(i,e,s.len) {
            let url = s[i..e];
            var domain: u8[>..] = [];
            if find(url,"\\") < 0 && link_preview::extract_domain(url,domain) &&
               find(domain[..],".") > 0 && !ends_with(domain[..],".") {
                begin = i;
                end = e;
                return true;
            }
        }
        i += 4;
    }
    return false;
}

fn at_offset(s: const u8[:], offset: i64, out: u8[>..]&) -> bool {
    out.clear();
    var a: i64 = 0;
    var b: i64 = 0;
    if !next_link(s,offset,a,b) || a != offset { return false; }
    out.append(s[a..b]);
    return true;
}
