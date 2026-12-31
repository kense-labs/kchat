import std;
import src.domain.mobile_qr;
import src.domain.qr_decode;
import src.domain.qr_login_payload;
import src.domain.image_decode;
import src.domain.qr_album;

fn fill_payload(n: i64, out: u8[>..]&) {
    out.clear();
    out.append("kchat://qr-login/");
    while out.len < n {
        out.push('A');
    }
    if out.len > n { out.resize(n, 0); }
}

fn render(grid: const u8[:], side: i64, scale: i64, quiet: i64, rgba: u8[>..]&, w: i64&, h: i64&) {
    rgba.clear();
    let dim = (side + quiet * 2) * scale;
    w = dim;
    h = dim;
    var y: i64 = 0;
    while y < dim {
        var x: i64 = 0;
        while x < dim {
            let mx = x / scale - quiet;
            let my = y / scale - quiet;
            var dark = false;
            if mx >= 0 && my >= 0 && mx < side && my < side {
                dark = grid[my * side + mx] != 0;
            }
            let v: u8 = if dark { 17 } else { 255 };
            rgba.push(v); rgba.push(v); rgba.push(v); rgba.push(255);
            x += 1;
        }
        y += 1;
    }
}

fn rotate10(src: const u8[:], w: i64, h: i64, dst: u8[>..]&) {
    dst.clear();
    // Approximate +10 degrees with a shear so the test stays integer-only.
    var y: i64 = 0;
    while y < h {
        var x: i64 = 0;
        while x < w {
            let sx = x + (y - h / 2) / 6;
            let sy = y - (x - w / 2) / 6;
            var v: u8 = 255;
            if sx >= 0 && sy >= 0 && sx < w && sy < h {
                v = src[(sy * w + sx) * 4];
            }
            dst.push(v); dst.push(v); dst.push(v); dst.push(255);
            x += 1;
        }
        y += 1;
    }
}

fn perspective(src: const u8[:], w: i64, h: i64, dst: u8[>..]&) {
    dst.clear();
    var y: i64 = 0;
    while y < h {
        var x: i64 = 0;
        while x < w {
            let sx = x + (y * 4 / h);
            let sy = y;
            var v: u8 = 255;
            if sx >= 0 && sy >= 0 && sx < w && sy < h {
                v = src[(sy * w + sx) * 4];
            }
            dst.push(v); dst.push(v); dst.push(v); dst.push(255);
            x += 1;
        }
        y += 1;
    }
}

fn add_noise(src: const u8[:], dst: u8[>..]&) {
    dst.clear();
    var i: i64 = 0;
    while i < src.len {
        var v = src[i];
        if i % 17 == 0 && i % 4 != 3 {
            if v > 200 { v = 180; } else { v = 40; }
        }
        dst.push(v);
        i += 1;
    }
}

fn scale_rgba(src: const u8[:], w: i64, h: i64, num: i64, den: i64, dst: u8[>..]&, ow: i64&, oh: i64&) {
    dst.clear();
    ow = w * num / den;
    oh = h * num / den;
    if ow < 1 { ow = 1; }
    if oh < 1 { oh = 1; }
    var y: i64 = 0;
    while y < oh {
        var x: i64 = 0;
        while x < ow {
            let sx = x * den / num;
            let sy = y * den / num;
            let i = (sy * w + sx) * 4;
            dst.push(src[i]); dst.push(src[i + 1]); dst.push(src[i + 2]); dst.push(255);
            x += 1;
        }
        y += 1;
    }
}

fn expect_decode(rgba: const u8[:], w: i64, h: i64, want: const u8[:]) {
    var got: u8[>..] = [];
    assert(qr_decode::decode_qr_rgba(rgba, w, h, got));
    assert(got[..] == want);
}

fn test_roundtrip(n: i64) {
    var payload: u8[>..] = [];
    fill_payload(n, payload);
    var grid: u8[>..] = [];
    let side = mobile_qr::encode_payload(payload[..], grid);
    assert(side == mobile_qr::side_for(n));
    var rgba: u8[>..] = [];
    var w: i64 = 0;
    var h: i64 = 0;
    render(grid[..], side, 8, 4, rgba, w, h);
    expect_decode(rgba[..], w, h, payload[..]);

    var half: u8[>..] = [];
    var hw: i64 = 0;
    var hh: i64 = 0;
    scale_rgba(rgba[..], w, h, 1, 2, half, hw, hh);
    expect_decode(half[..], hw, hh, payload[..]);

    var dbl: u8[>..] = [];
    var dw: i64 = 0;
    var dh: i64 = 0;
    scale_rgba(rgba[..], w, h, 2, 1, dbl, dw, dh);
    expect_decode(dbl[..], dw, dh, payload[..]);

    var rot: u8[>..] = [];
    rotate10(rgba[..], w, h, rot);
    expect_decode(rot[..], w, h, payload[..]);

    var persp: u8[>..] = [];
    perspective(rgba[..], w, h, persp);
    expect_decode(persp[..], w, h, payload[..]);

    var noisy: u8[>..] = [];
    add_noise(rgba[..], noisy);
    expect_decode(noisy[..], w, h, payload[..]);
}

fn test_payload_helpers() {
    var ticket: u8[>..] = [];
    ticket.append("AbCdEfGhIjKlMnOpQrStUvWx");
    var origin: u8[>..] = [];
    origin.append("https://chat.example.com");
    var payload: u8[>..] = [];
    assert(qr_login_payload::build_payload(ticket[..], origin[..], payload));
    var t2: u8[>..] = [];
    var o2: u8[>..] = [];
    assert(qr_login_payload::parse_payload(payload[..], t2, o2));
    assert(t2[..] == ticket[..] && o2[..] == origin[..]);
    assert(qr_login_payload::same_origin("https://Chat.Example.com:443/", "https://chat.example.com"));
    assert(!qr_login_payload::same_origin("https://a.example", "https://b.example"));
    var code: u8[>..] = [];
    qr_login_payload::verify_code(ticket[..], code);
    assert(code.len == 7 && code[3] == ' ');
    var bad: u8[>..] = [];
    assert(!qr_login_payload::parse_payload("kchat://user/abc", t2, o2));
    assert(!qr_login_payload::build_payload("bad id", origin[..], bad));
}

fn test_malformed() {
    var out: u8[>..] = [];
    var empty: u8[>..] = [];
    assert(!qr_decode::decode_qr_rgba(empty[..], 0, 0, out));
    var tiny: u8[16] = [0; 16];
    assert(!qr_decode::decode_qr_rgba(tiny[..], 2, 2, out));
    var junk: u8[>..] = [];
    junk.resize(40 * 40 * 4, 128);
    assert(!qr_decode::decode_qr_rgba(junk[..], 40, 40, out));
    assert(!qr_decode::decode_qr_rgba(junk[..40], 40, 40, out));
}

fn test_encode_card_unchanged() {
    // Same checksums mobile_test uses for Core Image reference cards.
    let lengths: i64[4] = [11, 65, 66, 128];
    let checksums: i64[4] = [215401430, 912243626, 187827133, 608313283];
    for i in 4 {
        var uid: u8[>..] = [];
        if i == 0 { uid.append("kABC123def4"); }
        else { uid.resize(lengths[i], if i == 1 { 120 } else if i == 2 { 121 } else { 90 }); }
        var grid: u8[>..] = [];
        let side = mobile_qr::encode_card(uid[..], grid);
        assert(side == (if i < 2 { 33 } else { 45 }));
        var checksum: i64 = 0;
        for cell in grid { checksum = (checksum * 131 + cell) % 1000000007; }
        assert(checksum == checksums[i]);
    }
}

fn put_be32(out: u8[>..]&, v: u32) {
    out.push(((v >> 24) & 255) as! u8);
    out.push(((v >> 16) & 255) as! u8);
    out.push(((v >> 8) & 255) as! u8);
    out.push((v & 255) as! u8);
}

fn album_png(rgba: const u8[:], w: i64, h: i64, png: u8[>..]&) {
    png.clear();
    var raw: u8[>..] = [];
    for y in 512 {
        if y >= h { break; }
        raw.push(0);
        for x in 512 {
            if x >= w { break; }
            let i = (y * w + x) * 4;
            raw.push(rgba[i]); raw.push(rgba[i + 1]); raw.push(rgba[i + 2]); raw.push(rgba[i + 3]);
        }
    }
    var z: u8[>..] = [];
    z.push(0x78); z.push(0x01);
    var off: i64 = 0;
    for _blk in 64 {
        if off >= raw.len { break; }
        var n = raw.len - off;
        if n > 65535 { n = 65535; }
        z.push(if off + n >= raw.len { 1 } else { 0 });
        z.push((n & 255) as! u8);
        z.push(((n >> 8) & 255) as! u8);
        let nn = (n ^ 0xffff) & 0xffff;
        z.push((nn & 255) as! u8);
        z.push(((nn >> 8) & 255) as! u8);
        for i in 65535 {
            if i >= n { break; }
            z.push(raw[off + i]);
        }
        off += n;
    }
    var a: u32 = 1;
    var b: u32 = 0;
    for px in raw { a = (a + px) % 65521; b = (b + a) % 65521; }
    put_be32(z, (b << 16) | a);
    png.append([0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a]);
    var ihdr: u8[>..] = [];
    put_be32(ihdr, w as! u32); put_be32(ihdr, h as! u32);
    ihdr.push(8); ihdr.push(6); ihdr.push(0); ihdr.push(0); ihdr.push(0);
    put_be32(png, 13); png.append("IHDR"); png.append(ihdr[..]); put_be32(png, 0);
    put_be32(png, z.len as! u32); png.append("IDAT"); png.append(z[..]); put_be32(png, 0);
    put_be32(png, 0); png.append("IEND"); put_be32(png, 0);
}

fn test_album_png() {
    var payload: u8[>..] = [];
    assert(qr_login_payload::build_payload("AbCdEfGhIjKlMnOpQrStUvWx", "https://chat.example.com", payload));
    var grid: u8[>..] = [];
    let side = mobile_qr::encode_payload(payload[..], grid);
    var rgba: u8[>..] = [];
    var w: i64 = 0;
    var h: i64 = 0;
    render(grid[..], side, 4, 4, rgba, w, h);
    var png: u8[>..] = [];
    album_png(rgba[..], w, h, png);
    var decoded: u8[>..] = [];
    var dw: i64 = 0;
    var dh: i64 = 0;
    assert(image_decode::decode_album(png[..], decoded, dw, dh) && dw == w && dh == h);
    var text: u8[>..] = [];
    assert(qr_decode::decode_qr_rgba(decoded[..], dw, dh, text) && text[..] == payload[..]);
    var album_text: u8[>..] = [];
    assert(qr_album::recognize(png[..], album_text) && album_text[..] == payload[..]);
    assert(!qr_album::acceptable_size(0) && qr_album::acceptable_size(1));
    var junk: u8[>..] = [];
    junk.append([0x89, 'P', 'N', 'G']);
    assert(!image_decode::decode_album(junk[..], decoded, dw, dh));
    var badjpg: u8[>..] = [];
    badjpg.append([0xff, 0xd8, 0xff, 0xd9]);
    assert(!image_decode::decode_album(badjpg[..], decoded, dw, dh));
}

fn main() {
    test_payload_helpers();
    test_malformed();
    test_encode_card_unchanged();
    test_album_png();
    test_roundtrip(41);
    test_roundtrip(70);
    test_roundtrip(78);
    test_roundtrip(79);
    test_roundtrip(154);
    print("qr_codec_test: payload helpers, malformed rasters and encode/decode roundtrips passed\n");
}
