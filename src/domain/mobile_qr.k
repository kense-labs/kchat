// Contact cards use byte mode in QR versions 4-L and 7-L. These two layouts
// cover the complete 128-byte ID range with the same 20 parity bytes per block.
namespace mobile_qr;

import std;

const LINK_PREFIX: const u8[:] = "kchat://user/";

fn id_byte(c: u8) -> bool
    ensures unreserved: result == ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') ||
        (c >= 'a' && c <= 'z') || c == '-' || c == '.' || c == '_' || c == '~')
{
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
        c == '-' || c == '.' || c == '_' || c == '~';
}

fn valid_id(uid: const u8[:]) -> bool {
    if uid.len < 1 || uid.len > 128 || uid == "." || uid == ".." { return false; }
    // A card carries exactly one unescaped URI path segment.
    var i: i64 = 0;
    while i < uid.len
        invariant 0 <= i && i <= uid.len
        decreases uid.len - i
    {
        if !id_byte(uid[i]) { return false; }
        i += 1;
    }
    return true;
}

fn side_for(bytes: i64) -> i64
    ensures small: (result == 33) == (bytes > 0 && bytes <= 78)
    ensures large: (result == 45) == (bytes > 78 && bytes <= 154)
    ensures reject: (result == 0) == (bytes <= 0 || bytes > 154)
{
    if bytes <= 0 || bytes > 154 { return 0; }
    if bytes <= 78 { return 33; }
    return 45;
}

fn complete(side: i64, words: i64, bits: i64) -> bool
    ensures small: side != 33 || (result == (words == 100 && bits == 807))
    ensures large: side != 45 || (result == (words == 196 && bits == 1568))
    ensures layout: !result || side == 33 || side == 45
{
    // Version 4 ends with seven remainder bits, version 7 has none.
    return (side == 33 && words == 100 && bits == 807) ||
           (side == 45 && words == 196 && bits == 1568);
}

fn multiply(x: u8, y: u8) -> u8 {
    var a: i32 = x;
    var b: i32 = y;
    var p: i32 = 0;
    for i in 8 {
        if (b & 1) != 0 { p = p ^ a; }
        b = b >> 1;
        a = a << 1;
        if a >= 256 { a = a ^ 0x11d; }
    }
    return p as! u8;
}

fn parity(data: const u8[:], generator: const u8[20]&, out: u8[20]&) {
    for v in data {
        let factor = v ^ out[0];
        for j in 20 {
            let next: u8 = if j < 19 { out[j + 1] } else { 0 };
            out[j] = next ^ multiply(generator[j],factor);
        }
    }
}

fn codewords(payload: const u8[:], side: i64, words: u8[>..]&) {
    // Four mode bits + eight size bits + body + a four-bit terminator.
    var data: u8[>..] = [];
    data.push(0x40 | ((payload.len >> 4) as! u8));
    var prev = payload.len as! u8;
    for v in payload {
        data.push(((prev & 15) << 4) | (v >> 4));
        prev = v;
    }
    data.push((prev & 15) << 4);
    let capacity: i64 = if side == 33 { 80 } else { 156 };
    let padding = capacity - data.len;
    for i in padding { data.push(if i % 2 == 0 { 0xec } else { 0x11 }); }

    // Reed-Solomon generator with consecutive roots 1, 2, 4, ... in GF(256).
    var generator: u8[20] = [0;20];
    generator[19] = 1;
    var root: u8 = 1;
    for i in 20 {
        for j in 20 {
            generator[j] = multiply(generator[j],root);
            if j < 19 { generator[j] = generator[j] ^ generator[j + 1]; }
        }
        root = multiply(root,2);
    }
    var first: u8[20] = [0;20];
    if side == 33 {
        parity(data[..],generator,first);
        words.append(data[..]);
        words.append(first[..]);
        return;
    }
    var second: u8[20] = [0;20];
    parity(data[..78],generator,first);
    parity(data[78..],generator,second);
    for i in 78 { words.push(data[i]); words.push(data[i + 78]); }
    for i in 20 { words.push(first[i]); words.push(second[i]); }
}

// A value of 2 marks a module still available for payload or parity.
fn pattern(grid: u8[:], n: i64, cx: i64, cy: i64, radius: i64) {
    for row in (radius * 2 + 1) {
        let y = cy + row - radius;
        if y < 0 || y >= n { continue; }
        let dy = if y < cy { cy - y } else { y - cy };
        for col in (radius * 2 + 1) {
            let x = cx + col - radius;
            if x < 0 || x >= n { continue; }
            let dx = if x < cx { cx - x } else { x - cx };
            let d = if dx > dy { dx } else { dy };
            let dark = if radius == 4 { d == 3 || d <= 1 } else { d == 2 || d == 0 };
            grid[y * n + x] = if dark { 1 } else { 0 };
        }
    }
}

fn function_modules(grid: u8[:], n: i64) {
    for i in n {
        let color: u8 = if i % 2 == 0 { 1 } else { 0 };
        grid[6 * n + i] = color;
        grid[i * n + 6] = color;
    }
    pattern(grid,n,3,3,4);
    pattern(grid,n,n-4,3,4);
    pattern(grid,n,3,n-4,4);
    pattern(grid,n,n-7,n-7,2);
    if n == 45 {
        pattern(grid,n,6,22,2);
        pattern(grid,n,22,6,2);
        pattern(grid,n,22,22,2);
        pattern(grid,n,22,38,2);
        pattern(grid,n,38,22,2);
        // Version 7 with its BCH check bits.
        let version: i64 = 0x07c94;
        for i in 18 {
            let bit = ((version >> i) & 1) as! u8;
            let x = n - 11 + i % 3;
            let y = i / 3;
            grid[y * n + x] = bit;
            grid[x * n + y] = bit;
        }
    }
    // Two copies of the masked format word for level L and mask 0.
    let format_bits: i64 = 0x77c4;
    for i in 15 {
        let bit = ((format_bits >> i) & 1) as! u8;
        if i < 6 { grid[i * n + 8] = bit; }
        else if i < 8 { grid[(i + 1) * n + 8] = bit; }
        else if i == 8 { grid[8 * n + 7] = bit; }
        else { grid[8 * n + 14 - i] = bit; }
        if i < 8 { grid[8 * n + n - 1 - i] = bit; }
        else { grid[(n - 15 + i) * n + 8] = bit; }
    }
    grid[(n - 8) * n + 8] = 1;
}

fn place(grid: u8[:], n: i64, words: const u8[:]) -> i64 {
    var bit: i64 = 0;
    var upwards = true;
    for stripe in (n / 2) {
        let edge = n - 1 - stripe * 2;
        // Skip the timing column.
        let right = if edge <= 6 { edge - 1 } else { edge };
        for row in n {
            let y = if upwards { n - row - 1 } else { row };
            for col in 2 {
                let x = right - col;
                let index = y * n + x;
                if grid[index] != 2 { continue; }
                var value: u8 = 0;
                if bit / 8 < words.len { value = (words[bit / 8] >> (7 - bit % 8)) & 1; }
                if (x + y) % 2 == 0 { value = value ^ 1; }
                grid[index] = value;
                bit += 1;
            }
        }
        upwards = !upwards;
    }
    return bit;
}

fn encode_payload(payload: const u8[:], grid: u8[>..]&) -> i64 {
    grid.clear();
    let side = side_for(payload.len);
    if side == 0 { return 0; }
    var words: u8[>..] = [];
    codewords(payload[..],side,words);
    grid.resize(side * side,2);
    function_modules(grid[..],side);
    let bits = place(grid[..],side,words[..]);
    if !complete(side,words.len,bits) { grid.clear(); return 0; }
    return side;
}

fn encode_card(uid: const u8[:], grid: u8[>..]&) -> i64 {
    grid.clear();
    if !valid_id(uid) { return 0; }
    let payload = str(LINK_PREFIX,uid);
    return encode_payload(payload[..], grid);
}
