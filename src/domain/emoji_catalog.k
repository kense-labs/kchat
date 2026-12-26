// KChat Client Domain Layer: Shared 200-Emoji Catalog & Bilingual Search (Zero I/O).
// Shared identically by Desktop (`emoji.k`) and Mobile (`mobile_ui_chat.k`).

namespace emoji_catalog;

import std;

const COUNT: i32 = 200;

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

fn clamp_index(idx: i32) -> i32
    ensures in_bounds: result >= 0 && result < COUNT
    ensures preserves: !(idx >= 0 && idx < COUNT) || result == idx
{
    if idx < 0 { return 0; }
    if idx >= COUNT { return COUNT - 1; }
    return idx;
}

fn glyph_at(idx: i32) -> const u8[:] {
    return ITEMS[clamp_index(idx)];
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    let limit = hay.len - needle.len + 1;
    for i in limit {
        var ok = true;
        for j in needle.len {
            var a = hay[i + j];
            var b = needle[j];
            if a >= 'A' && a <= 'Z' { a += 32; }
            if b >= 'A' && b <= 'Z' { b += 32; }
            if a != b { ok = false; break; }
        }
        if ok { return true; }
    }
    return false;
}

fn clamp_max_hits(n: i32) -> i32
    ensures non_neg: result >= 0
    ensures bounded: result <= COUNT
    ensures preserves: !(n >= 0 && n <= COUNT) || result == n
{
    if n < 0 { return 0; }
    if n > COUNT { return COUNT; }
    return n;
}

fn search(query: const u8[:], out: i32[>..]&, max_hits: i32 = 200) -> i32 {
    out.clear();
    let lim = clamp_max_hits(max_hits);
    if lim == 0 { return 0; }
    let q = trim(query);
    var cnt: i32 = 0;
    for i in COUNT {
        if cnt >= lim { break; }
        if q.len == 0 || ITEMS[i] == q || contains_ci(TERMS[i], q) {
            out.push(i);
            cnt += 1;
        }
    }
    return cnt;
}
