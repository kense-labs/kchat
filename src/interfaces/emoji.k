// Unicode text on the wire. Color artwork stays in the local system font.
namespace emoji;
import std;
import os;
import kgpui;
import kgpui.desktop;

const ITEMS = [
    "🙂","🥺","😍","😳","😎","😭","😌","🤐","😴","😫",
    "😰","😡","😉","😁","🤫","🙁","🙄","😆","🥲","🫢",
    "😊","😮","🤔","😒","😤","😄","😇","🤣","🤯","🤨",
    "😵","😱","💀","😔","🤗","😅","😧","🥱","😬","😚",
    "😏","😑","😢","😋","😘","😥","😀","😷","😲","😂",
    "😨","😞","😩","🧐","🤦","😜","😐","😪","🤤","🥳",
    "👍","👌","👏","🙏","🙌","✌","👋","💪","👊","🤞",
    "😈","🤩","🥰","😻","😹","🙈","🐶","🐱","🐼","🐰",
    "❤","💔","💕","💯","🔥","🌹","🌞","🌙","⭐","🌈",
    "🎉","🎁","🎂","🍰","🍻","☕","🍉","🍎","🍔","🍕",
    "💡","🚀","🏆","⚡","✅","❌","❓","💬","📌","⏰",
    // International & overseas classic faces, gestures, hearts, food & work reactions
    "🥹","🫠","🫡","🫣","🤭","🫤","🫥","🫨","🤓","🤪",
    "😛","🤑","🤠","🤡","🤬","😠","🥵","🥶","🥴","🤢",
    "🤮","🤧","👻","👽","🤖","💩","😺","😸","🙀","🙉",
    "👎","🤝","🫶","🫰","🤙","🤘","🤌","👀","🤷","🙇",
    "✋","👆","👇","👉","👈","🧠","🫂","💃","🕺","🧘",
    "🧡","💛","💚","💙","💜","🖤","🤍","✨","🎊","🎈",
    "🌟","💫","💥","🎯","💎","👑","🍀","🌸","🌻","🌍",
    "🦄","🦊","🐸","🥂","🍷","🧋","🍩","🌮","🍜","🥑",
    "🍿","💻","📱","📈","🔒","🔑","🐛","📦","🚧","🎵"
];
const TERMS = [
    "微笑 smile","委屈 please","爱心喜欢 love","发呆惊讶 blush","酷墨镜 cool","大哭 cry","害羞安心 calm","闭嘴 zip","睡觉 sleep","大哭累 tired",
    "冷汗 sweat","生气 angry","眨眼 wink","呲牙笑 grin","嘘 quiet","难过 sad","白眼 roll","大笑 laugh","含泪笑 tear","捂嘴惊讶 gasp",
    "开心微笑 happy","惊讶 wow","思考疑问 think","无语 bored","生气气愤 angry","开心大笑 smile","天使 angel","笑哭 lol","震惊 shock","疑问 doubt",
    "晕 dizzy","惊恐 scream","骷髅 skull","失落 sad","拥抱 hug","汗笑 sweat","担心 worry","困 yawn","尴尬 awkward","亲亲 kiss",
    "坏笑 smirk","无语 blank","流泪 cry","美味 yum","飞吻 kiss","伤心泪 tear","笑 smile","口罩 mask","惊讶 surprise","笑哭 joy",
    "害怕 scared","难过 sad","累 tired","观察 look","捂脸 facepalm","吐舌 wink","无语 neutral","困 sleep","流口水 hungry","庆祝 party",
    "赞棒好 thumbs up like","好的 ok","鼓掌 clap","谢谢祈祷 thanks","举手庆祝 cheer","胜利耶 peace","再见 hi wave","加油肌肉 strong","拳头 fist","好运 luck",
    "恶魔 devil","崇拜星星 star","喜欢爱 love","猫爱 cat","猫笑哭 cat","捂脸 monkey","狗 dog","猫 cat","熊猫 panda","兔子 rabbit",
    "红心爱 heart","心碎 broken","心爱 love","满分 100","火 hot fire","玫瑰花 rose","太阳 sun","月亮 moon","星星 star","彩虹 rainbow",
    "庆祝礼花 party","礼物 gift","生日蛋糕 cake","蛋糕 cake","啤酒干杯 beer","咖啡 coffee","西瓜 melon","苹果 apple","汉堡 burger","披萨 pizza",
    "灯泡 idea","火箭 rocket","奖杯 trophy","闪电 lightning","对勾 ok","错误 no","问号 question","消息 chat","置顶 pin","闹钟 clock",
    "感动泪目 holding tears","融化尴尬 melting","敬礼收到 salute o7","偷看 peek","偷笑 giggle","无奈 meh","隐身 dotted","震惊颤抖 shaking","书呆子极客 nerd","滑稽搞怪 zany",
    "吐舌调皮 tongue","财迷 money","牛仔 cowboy","小丑 clown","爆粗生气 cursing","愤怒 mad","好热 hot","好冷 cold freezing","微醺迷糊 woozy","恶心 nauseated",
    "呕吐 vomit","打喷嚏感冒 sneeze","幽灵鬼 ghost","外星人 alien","机器人 robot bot","便便 poop","开心猫 cat","大笑猫 grin cat","吓到猫 weary cat","不听猴 monkey",
    "踩反对 thumbs down dislike","握手合作 handshake deal","比心 heart hands","手指比心 snap","打电话酷 shaka call","摇滚 rock on","绝了捏手 chef kiss","围观在看 eyes looking","摊手 shrug","鞠躬感谢 bow",
    "举手停 hand stop","向上指 up","向下指 down","向右指 right","向左指 left","大脑聪明 brain","拥抱安慰 hug people","跳舞 dance woman","跳舞 dance man","冥想放松 yoga zen",
    "橙心 orange heart","黄心 yellow heart","绿心 green heart","蓝心 blue heart","紫心 purple heart","黑心 black heart","白心 white heart","闪亮星星 sparkles magic","彩带庆祝 confetti","气球 balloon",
    "闪耀星星 glowing star","流星 dizzy star","爆炸 boom collision","靶心命中 target bullseye","钻石 gem diamond","皇冠王者 crown king","四叶草好运 clover luck","樱花 blossom","向日葵 sunflower","地球世界 earth globe",
    "独角兽 unicorn","狐狸 fox","青蛙 frog","香槟干杯 cheers champagne","红酒 wine","奶茶 boba tea","甜甜圈 donut","墨西哥卷饼 taco","拉面 ramen","牛油果 avocado",
    "爆米花 popcorn","笔记本电脑 laptop code","手机 phone mobile","上涨趋势 chart stonks","锁安全 lock security","钥匙 key","虫子缺陷 bug dev","包裹发布 package ship","施工中 wip construction","音乐 music note"
];

fn index_of(cluster: const u8[:]) -> i64
    ensures result >= -1 && result < ITEMS.len
{
    if cluster.len < 3 { return -1; }
    let b0 = cluster[0];
    if b0 != 0xe2 && b0 != 0xf0 { return -1; }
    for i in ITEMS.len { if cluster == ITEMS[i] { return i; } }
    if cluster.len >= 6 && cluster[cluster.len-3] == 0xef && cluster[cluster.len-2] == 0xb8 && cluster[cluster.len-1] == 0x8f {
        let base = cluster[..cluster.len-3];
        for i in ITEMS.len { if base == ITEMS[i] { return i; } }
    }
    return -1;
}

fn be16(b: const u8[:], at: i64) -> i64 {
    if at < 0 || at + 2 > b.len { return 0; }
    return (b[at] as i64) * 256 + b[at+1];
}
fn be32(b: const u8[:], at: i64) -> i64 { return be16(b, at) * 65536 + be16(b, at + 2); }
fn table(b: const u8[:], tag: const u8[:]) -> i64 {
    let face = be32(b, 12);
    for i in be16(b, face + 4) {
        let p = face + 12 + i * 16;
        if p + 16 > b.len { break; }
        if b[p..p+4] == tag { return be32(b, p+8); }
    }
    return 0;
}
fn glyph(b: const u8[:], map: i64, cp: i64) -> i64 {
    let groups = be32(b, map + 12);
    if map + 16 + groups * 12 > b.len { return 0; }
    for i in groups {
        let p = map + 16 + i * 12;
        if cp < be32(b,p) { break; }
        if cp <= be32(b,p+4) { return cp - be32(b,p) + be32(b,p+8); }
    }
    return 0;
}

// Read only through the preferred 48-pixel strike of the system TTC, once.
fn read_icons(images: desktop::Images&, icons: kgpui::Asset[>..]&) -> i64 {
    icons.clear();
    icons.resize(ITEMS.len, kgpui::Asset { .. });
    let file = os_reader::open("/System/Library/Fonts/Apple Color Emoji.ttc");
    if file == 0 { return 0; }
    defer os_reader::close(file);
    var b: u8[>..] = [];
    while b.len < 2097152 {
        if os_reader::read(file, b, 262144) <= 0 { return 0; }
    }
    let cmap = table(b[..], "cmap");
    let sbix = table(b[..], "sbix");
    if cmap == 0 || sbix == 0 { return 0; }
    var map: i64 = 0;
    for i in be16(b[..],cmap+2) {
        let p = cmap + be32(b[..],cmap+8+i*8);
        if be16(b[..], p) == 12 { map = p; break; }
    }
    if map == 0 { return 0; }
    let strikes = be32(b[..], sbix+4);
    if strikes < 2 || strikes > 64 { return 0; }
    // Prefer the 64px Retina strike (macOS populates 100% of modern Unicode 14/15 emojis in 32px & 64px).
    var strike: i64 = 0;
    var fallback_32: i64 = 0;
    var previous: i64 = 0;
    for i in (strikes-1) {
        let p = sbix + be32(b[..],sbix+8+i*4);
        let end = sbix + be32(b[..],sbix+12+i*4);
        if end <= p || end > 100663296 { break; }
        while b.len < end {
            if os_reader::read(file, b, 524288) <= 0 { return 0; }
        }
        let ppem = be16(b[..], p);
        if ppem == 32 { fallback_32 = p; }
        previous = strike;
        strike = p;
        if ppem >= 64 { break; }
    }
    if strike == 0 { return 0; }
    var loaded: i64 = 0;
    for i in ITEMS.len {
        let cp, _ = kgpui::utf8_decode(ITEMS[i], 0);
        let id = glyph(b[..], map, cp);
        if id == 0 { continue; }
        for offset in [strike, previous, fallback_32] {
            if offset == 0 { continue; }
            let slot = offset + 4 + id * 4;
            let start = offset + be32(b[..],slot);
            let end = offset + be32(b[..],slot+4);
            if end > b.len || start + 8 >= end || b[start+4..start+8] != "png " { continue; }
            var pixels: u8[>..<] = [];
            let w,h,ok = kgpui::decode_png(pixels,b[start+8..end]);
            if !ok { continue; }
            let asset = kgpui::Asset { 31000 + i, 1, w, h };
            if desktop::upload_asset(images, asset, pixels[..]) {
                icons[i] = asset;
                loaded += 1;
                break;
            }
        }
    }
    return loaded;
}

// Use a full-width space for layout, retaining one cluster per color glyph.
struct Slot { offset: i64, index: i64 }

// Keep the original Unicode glyph whenever the platform color strike does not
// contain every emoji in a text run.  This is important on Windows and Linux,
// where the macOS Apple Color Emoji strike is unavailable.  Falling back to a
// literal smiley made every missing emoji look like `:)`.
fn assets_ready_for_slots(icons: const kgpui::Asset[:], slots: const Slot[:]) -> bool {
    for slot in slots {
        if slot.index < 0 || slot.index >= icons.len || icons[slot.index].key == 0 { return false; }
    }
    return true;
}

fn assets_ready_for_indices(icons: const kgpui::Asset[:], indices: const i64[:], start: i64, count: i64) -> bool {
    if start < 0 || count < 0 || start + count > indices.len { return false; }
    for i in count {
        let idx = indices[start + i];
        if idx < 0 || idx >= icons.len || icons[idx].key == 0 { return false; }
    }
    return true;
}

fn reserve_spaces(text: const u8[:], out: u8[>..]&, slots: Slot[>..]&) {
    out.clear();
    slots.clear();
    var start: i64 = 0;
    var pos: i64 = 0;
    while pos < text.len {
        if text[pos] < 0xe2 || (text[pos] > 0xe2 && text[pos] < 0xf0) { pos += 1; continue; }
        let end = kgpui::next_grapheme(text, pos);
        let idx = index_of(text[pos..end]);
        if idx >= 0 {
            out.append(text[start..pos]);
            slots.push(Slot { out.len, idx });
            out.append("　");
            start = end;
        }
        pos = end;
    }
    if start > 0 { out.append(text[start..]); }
}

fn has_emoji_lead(s: const u8[:]) -> bool {
    for b in s {
        if b == 0xe2 || b == 0xf0 { return true; }
    }
    return false;
}

// Bounded cache for mixed text+emoji shaping so hover/scroll/typing frames avoid re-shaping.
struct EmojiLayoutSlot {
    key:       u64  = 0,
    size_q:    i64  = 0,
    weight:    i64  = 0,
    scale:     i64  = 0,
    max_w_q:   i64  = 0,
    rtl:       bool = false,
    mono:      bool = false,
    raw_start: i64  = 0,
    raw_len:   i64  = 0,
    pl_start:  i64  = 0,
    pl_len:    i64  = 0,
    dx_start:  i64  = 0,
    dx_len:    i64  = 0,
    layout_w:  f32  = 0.0,
    truncated: bool = false,
    visible:   i64  = 0,
}

root struct EmojiLayoutCache {
    rev:      i64 = -1,
    slots:    EmojiLayoutSlot[>..<],
    map:      dictionary<u64, i64>,
    raw_buf:  u8[>..<],
    pl_buf:   u8[>..<],
    dx_buf:   f32[>..<],
    idx_buf:  i64[>..<],
    off_buf:  i64[>..<],
}

var emoji_layout_cache = EmojiLayoutCache { .. };

fn emoji_layout_key(raw: const u8[:], size_q: i64, weight: i64, scale: i64, max_w_q: i64, rtl: bool, mono: bool) -> u64 {
    var h: u64 = 14695981039346656037;
    h = (h ^ (size_q as u64)) * 1099511628211;
    h = (h ^ (weight as u64)) * 1099511628211;
    h = (h ^ (scale as u64)) * 1099511628211;
    let mw_u: u64 = if max_w_q >= 0 { (max_w_q + 1) as u64 } else { 0 };
    h = (h ^ mw_u) * 1099511628211;
    let fl: u64 = (if rtl { 1 } else { 0 }) | (if mono { 2 } else { 0 });
    h = (h ^ fl) * 1099511628211;
    for b in raw { h = (h ^ b) * 1099511628211; }
    return h;
}

fn reset_emoji_cache(rev: i64) {
    emoji_layout_cache.rev = rev;
    emoji_layout_cache.slots.clear();
    emoji_layout_cache.map.clear();
    emoji_layout_cache.raw_buf.clear();
    emoji_layout_cache.pl_buf.clear();
    emoji_layout_cache.dx_buf.clear();
    emoji_layout_cache.idx_buf.clear();
    emoji_layout_cache.off_buf.clear();
}

fn paint(scene: kgpui::Scene&, icons: const kgpui::Asset[:], fonts: const desktop::Fonts&) -> i64 {
    // Fast zero-allocation exit when no Text command contains a potential emoji lead byte.
    var any_candidate = false;
    for c in scene.commands {
        match c.paint {
            Text t => {
                if has_emoji_lead(scene.bytes[t.start..t.start+t.length]) {
                    any_candidate = true;
                    break;
                }
            },
            _ => {},
        }
    }
    if !any_candidate { return 0; }
    // No native color assets are available on this host.  Leave the Unicode
    // text command untouched so the platform font can render the emoji.
    var has_asset = false;
    for icon in icons {
        if icon.key != 0 { has_asset = true; break; }
    }
    if !has_asset { return 0; }
    if emoji_layout_cache.rev != fonts.revision {
        reset_emoji_cache(fonts.revision);
    }

    var commands: kgpui::Command[>..] = [];
    var plain: u8[>..] = [];
    var slots: Slot[>..] = [];
    var drawn: i64 = 0;
    var mutated = false;
    for c in scene.commands {
        commands.push(c);
        match c.paint {
            Text t => {
                let raw = scene.bytes[t.start..t.start+t.length];
                if !has_emoji_lead(raw) { continue; }
                let size = if t.size > 0 { t.size } else { fonts.default_size };
                let r = c.rect;
                let clip = kgpui::intersection(c.clip, r);
                let scale = fonts.scale;
                let size_q = ((size * scale) * 64.0 + 0.5) as! i64;
                let max_w_q: i64 = if t.ellipsis { ((r.w * scale) * 8.0 + 0.5) as! i64 } else { -1 };
                let use_mono = t.mono && fonts.mono_faces.len > 0;
                // Check mixed-text emoji layout cache first (avoids both reserve_spaces & layout_weighted on hit!)
                var cache_hit = false;
                if raw.len <= 256 {
                    let ek = emoji_layout_key(raw, size_q, t.weight, scale, max_w_q, t.rtl, use_mono);
                    let found = emoji_layout_cache.map.get(ek);
                    if found {
                        let ei: i64 = found;
                        if ei >= 0 && ei < emoji_layout_cache.slots.len {
                            let sl = emoji_layout_cache.slots[ei];
                            if sl.key == ek && sl.size_q == size_q && sl.weight == t.weight &&
                               sl.scale == scale && sl.max_w_q == max_w_q && sl.rtl == t.rtl && sl.mono == use_mono &&
                               sl.raw_len == raw.len &&
                               emoji_layout_cache.raw_buf[sl.raw_start..sl.raw_start + sl.raw_len] == raw {
                                cache_hit = true;
                                if sl.dx_len == 0 { continue; }
                                if !assets_ready_for_indices(icons, emoji_layout_cache.idx_buf[..], sl.dx_start, sl.dx_len) {
                                    // Re-render the original Unicode run with the
                                    // platform font when one asset is unavailable.
                                    continue;
                                }
                                if sl.dx_len == 1 && sl.pl_len == 3 {
                                    let sidx = emoji_layout_cache.idx_buf[sl.dx_start];
                                    let left = r.x + kgpui::label_offset(r.w - size, t.left, t.right);
                                    let box = kgpui::Rect { left, r.y + (r.h - size) * 0.5, size, size };
                                    let mask = kgpui::intersection(clip, box);
                                    if mask.w > 0 && mask.h > 0 {
                                        if sidx < icons.len && icons[sidx].key != 0 {
                                            commands[commands.len - 1] = kgpui::Command { mask, box, kgpui::gray(255), kgpui::Paint.Asset { icons[sidx].key, 1 }, c.opacity };
                                            drawn += 1;
                                            mutated = true;
                                        }
                                    } else {
                                        commands.resize(commands.len - 1, kgpui::Command { .. });
                                        mutated = true;
                                    }
                                    continue;
                                }
                                let left = r.x + kgpui::label_offset(r.w - sl.layout_w / scale, t.left, t.right);
                                commands[commands.len-1].paint = kgpui::Paint.Text { scene.bytes.len, sl.pl_len, t.size, t.left, t.ellipsis, t.rtl, t.weight, t.right, t.mono };
                                scene.bytes.append(emoji_layout_cache.pl_buf[sl.pl_start..sl.pl_start + sl.pl_len]);
                                mutated = true;
                                let esize = size * 1.24;
                                let eclip = kgpui::intersection(c.clip, kgpui::Rect { r.x - esize * 0.35, r.y - esize * 0.35, r.w + esize * 0.70, r.h + esize * 0.70 });
                                for si in sl.dx_len {
                                    let dx = emoji_layout_cache.dx_buf[sl.dx_start + si];
                                    let soff = emoji_layout_cache.off_buf[sl.dx_start + si];
                                    let sidx = emoji_layout_cache.idx_buf[sl.dx_start + si];
                                    if dx < 0 || (sl.truncated && soff >= sl.visible) { continue; }
                                    let ex = left + dx / scale - (esize - size) * 0.5;
                                    let box = kgpui::Rect { ex, r.y + (r.h - esize) * 0.5, esize, esize };
                                    let mask = kgpui::intersection(eclip, box);
                                    if mask.w <= 0 || mask.h <= 0 { continue; }
                                    if sidx < icons.len && icons[sidx].key != 0 {
                                        commands.push(kgpui::Command { mask, box, kgpui::gray(255), kgpui::Paint.Asset { icons[sidx].key, 1 }, c.opacity });
                                        drawn += 1;
                                    }
                                }
                            }
                        }
                    }
                }
                if cache_hit { continue; }
                reserve_spaces(raw, plain, slots);
                if slots.len == 0 {
                    if raw.len <= 256 {
                        if emoji_layout_cache.slots.len >= 512 || emoji_layout_cache.raw_buf.len + raw.len > 65536 {
                            reset_emoji_cache(fonts.revision);
                        }
                        let ek = emoji_layout_key(raw, size_q, t.weight, scale, max_w_q, t.rtl, use_mono);
                        let rs = emoji_layout_cache.raw_buf.len;
                        emoji_layout_cache.raw_buf.append(raw);
                        let ei = emoji_layout_cache.slots.len;
                        emoji_layout_cache.slots.push(EmojiLayoutSlot { ek, size_q, t.weight, scale, max_w_q, t.rtl, use_mono, rs, raw.len, 0, 0, 0, 0, 0.0, false, 0 });
                        let _ = emoji_layout_cache.map.insert(ek, ei);
                    }
                    continue;
                }
                if !assets_ready_for_slots(icons, slots[..]) {
                    // Keep mixed text and emoji in its original Unicode form
                    // when this host lacks one of the color assets.
                    continue;
                }
                // Zero-shaping fast path for single-emoji cells (emoji picker grid, reaction buttons)
                if slots.len == 1 && plain.len == 3 {
                    let sidx = slots[0].index;
                    if raw.len <= 256 {
                        if emoji_layout_cache.slots.len >= 512 || emoji_layout_cache.raw_buf.len + raw.len > 65536 {
                            reset_emoji_cache(fonts.revision);
                        }
                        let ek = emoji_layout_key(raw, size_q, t.weight, scale, max_w_q, t.rtl, use_mono);
                        let rs = emoji_layout_cache.raw_buf.len;
                        emoji_layout_cache.raw_buf.append(raw);
                        let ds = emoji_layout_cache.dx_buf.len;
                        emoji_layout_cache.dx_buf.push(0.0);
                        emoji_layout_cache.idx_buf.push(sidx);
                        emoji_layout_cache.off_buf.push(0);
                        let ei = emoji_layout_cache.slots.len;
                        emoji_layout_cache.slots.push(EmojiLayoutSlot { ek, size_q, t.weight, scale, max_w_q, t.rtl, use_mono, rs, raw.len, 0, 3, ds, 1, size * scale, false, 3 });
                        let _ = emoji_layout_cache.map.insert(ek, ei);
                    }
                    let left = r.x + kgpui::label_offset(r.w - size, t.left, t.right);
                    let box = kgpui::Rect { left, r.y + (r.h - size) * 0.5, size, size };
                    let mask = kgpui::intersection(clip, box);
                    // Replace the text command in-place instead of drawing an invisible space + asset
                    if mask.w > 0 && mask.h > 0 {
                        if sidx < icons.len && icons[sidx].key != 0 {
                            commands[commands.len - 1] = kgpui::Command { mask, box, kgpui::gray(255), kgpui::Paint.Asset { icons[sidx].key, 1 }, c.opacity };
                            drawn += 1;
                            mutated = true;
                        }
                    } else {
                        commands.resize(commands.len - 1, kgpui::Command { .. });
                        mutated = true;
                    }
                    continue;
                }
                let active_faces = if use_mono { fonts.mono_faces } else { fonts.faces };
                var layout = kgpui::LabelLayout { .. };
                if !layout.layout_weighted(active_faces, plain[..], size * scale, t.weight,
                    if t.ellipsis { r.w * scale } else { -1.0 }, if t.rtl { kgpui::Direction.Rtl } else { kgpui::Direction.Ltr }) { continue; }
                let left = r.x + kgpui::label_offset(r.w - layout.width / scale, t.left, t.right);
                commands[commands.len-1].paint = kgpui::Paint.Text { scene.bytes.len, plain.len, t.size, t.left, t.ellipsis, t.rtl, t.weight, t.right, t.mono };
                scene.bytes.append(plain[..]);
                mutated = true;
                var cache_slot_ds: i64 = -1;
                if raw.len <= 256 {
                    if emoji_layout_cache.slots.len >= 512 || emoji_layout_cache.raw_buf.len + raw.len > 65536 ||
                       emoji_layout_cache.pl_buf.len + plain.len > 65536 || emoji_layout_cache.dx_buf.len + slots.len > 4096 {
                        reset_emoji_cache(fonts.revision);
                    }
                    cache_slot_ds = emoji_layout_cache.dx_buf.len;
                }
                let esize = size * 1.24;
                let eclip = kgpui::intersection(c.clip, kgpui::Rect { r.x - esize * 0.35, r.y - esize * 0.35, r.w + esize * 0.70, r.h + esize * 0.70 });
                for slot in slots {
                    let dx = layout.label_caret(slot.offset);
                    if cache_slot_ds >= 0 {
                        emoji_layout_cache.dx_buf.push(dx);
                        emoji_layout_cache.idx_buf.push(slot.index);
                        emoji_layout_cache.off_buf.push(slot.offset);
                    }
                    if dx < 0 || (layout.truncated && slot.offset >= layout.visible) { continue; }
                    let ex = left + dx / scale - (esize - size) * 0.5;
                    let box = kgpui::Rect { ex, r.y + (r.h - esize) * 0.5, esize, esize };
                    let mask = kgpui::intersection(eclip, box);
                    if mask.w <= 0 || mask.h <= 0 { continue; }
                    if slot.index < icons.len && icons[slot.index].key != 0 {
                        commands.push(kgpui::Command { mask, box, kgpui::gray(255), kgpui::Paint.Asset { icons[slot.index].key, 1 }, c.opacity });
                        drawn += 1;
                    }
                }
                if cache_slot_ds >= 0 {
                    let ek = emoji_layout_key(raw, size_q, t.weight, scale, max_w_q, t.rtl, use_mono);
                    let rs = emoji_layout_cache.raw_buf.len;
                    emoji_layout_cache.raw_buf.append(raw);
                    let ps = emoji_layout_cache.pl_buf.len;
                    emoji_layout_cache.pl_buf.append(plain[..]);
                    let ei = emoji_layout_cache.slots.len;
                    emoji_layout_cache.slots.push(EmojiLayoutSlot {
                        ek, size_q, t.weight, scale, max_w_q, t.rtl, use_mono,
                        rs, raw.len, ps, plain.len, cache_slot_ds, slots.len,
                        layout.width, layout.truncated, layout.visible
                    });
                    let _ = emoji_layout_cache.map.insert(ek, ei);
                }
            },
            _ => {},
        }
    }
    if mutated {
        scene.commands.clear();
        scene.commands.append(commands[..]);
    }
    return drawn;
}
