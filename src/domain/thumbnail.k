namespace thumbnail;
import std;

// Two big-endian 16-bit dimensions followed by tightly packed RGBA8.
// Never run an image codec on automatically fetched chat content.
const SIDE: i64 = 384;
const MAX_BYTES: i64 = 4+4*SIDE*SIDE;

fn dimensions(bytes: const u8[:]) -> i64,i64 {
    if bytes.len < 8 || bytes.len > MAX_BYTES { return 0,0; }
    let w = (bytes[0] as i64)*256+bytes[1];
    let h = (bytes[2] as i64)*256+bytes[3];
    if w < 1 || h < 1 || w > SIDE || h > SIDE || bytes.len != 4+w*h*4 { return 0,0; }
    return w,h;
}

fn build(pixels: const u8[:], width: i64, height: i64, portrait: bool, out: u8[>..]&) {
    out.clear();
    if width < 1 || height < 1 || width > 65535 || height > 65535 || pixels.len != width*height*4 { return; }
    let short = if width < height { width } else { height };
    let sw = if portrait { short } else { width };
    let sh = if portrait { short } else { height };
    let limit = if portrait { 144 } else { SIDE };
    let longest = if sw > sh { sw } else { sh };
    let span = if longest > limit { limit } else { longest };
    let w = (sw*span+longest/2)/longest;
    let h = (sh*span+longest/2)/longest;
    if w < 1 || h < 1 { return; }
    out.resize(4 + w * h * 4, 0);
    out[0] = (w / 256) as! u8;
    out[1] = (w % 256) as! u8;
    out[2] = (h / 256) as! u8;
    out[3] = (h % 256) as! u8;
    for y in h {
        let sy = (height - sh) / 2 + (2 * y + 1) * sh / (2 * h);
        let row_src = sy * width;
        let row_dst = 4 + y * w * 4;
        for x in w {
            let sx = (width - sw) / 2 + (2 * x + 1) * sw / (2 * w);
            let offset = (row_src + sx) * 4;
            let dst = row_dst + x * 4;
            out[dst]     = pixels[offset];
            out[dst + 1] = pixels[offset + 1];
            out[dst + 2] = pixels[offset + 2];
            out[dst + 3] = pixels[offset + 3];
        }
    }
}
