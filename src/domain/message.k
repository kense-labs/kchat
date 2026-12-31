// KChat Client Domain Layer: Message Types, Payload Builders, Preview Parser & Pure Helpers (Zero I/O).

namespace message;

import std;
import src.domain.json_codec;
import src.domain.i18n_fa;

const MSG_TEXT   = "kchat:text";
const MSG_IMG    = "kchat:img";
const MSG_FILE   = "kchat:file";
const MSG_RECALL_INFO = "kchat:recallinfo";
const MSG_RECALL = "kchat:recall";
const MSG_ONLINE = "kchat:online";
const MSG_SYS    = "kchat:sys";
const MSG_MERGE  = "kchat:merge";
const MSG_CARD       = "kchat:card";
const MSG_STREAM     = "kchat:stream";
const MSG_TRANSFER   = "kchat:transfer";
const MSG_RED_PACKET = "kchat:red_packet";

const ACCENT_NEUTRAL: i32 = 0;
const ACCENT_BLUE:    i32 = 1;
const ACCENT_VIOLET:  i32 = 2;
const ACCENT_TEAL:    i32 = 3;
const ACCENT_ROSE:    i32 = 4;
const ACCENT_AMBER:   i32 = 5;

// Interface languages & layout direction modes
const LANG_EN:  i32 = 0;
const LANG_ZH:  i32 = 1;
const LANG_FA:  i32 = 2;

const RTL_AUTO: i32 = 0;
const RTL_LTR:  i32 = 1;
const RTL_RTL:  i32 = 2;

var active_lang: i32 = LANG_ZH;

fn set_active_lang(lang: i32) {
    active_lang = if lang >= LANG_EN && lang <= LANG_FA { lang } else { LANG_EN };
}

// Resolves effective RTL direction from user preference and active language.
fn resolve_rtl(rtl_mode: i32, lang: i32) -> bool
    ensures forced_rtl: rtl_mode != RTL_RTL || result
    ensures forced_ltr: rtl_mode != RTL_LTR || !result
    ensures auto_fa_rtl: !(rtl_mode == RTL_AUTO && lang == LANG_FA) || result
    ensures auto_non_fa_ltr: !(rtl_mode == RTL_AUTO && lang != LANG_FA) || !result
{
    if rtl_mode == RTL_RTL { return true; }
    if rtl_mode == RTL_LTR { return false; }
    return lang == LANG_FA;
}

// The desktop line breaker also recognizes NEL, LINE SEPARATOR and
// PARAGRAPH SEPARATOR. Consume those as a unit so UTF-8 stays intact.
fn preview_space_bytes(first: u8, second: u8, third: u8) -> i64
    ensures bounded: result >= 0 && result <= 3
    ensures ascii: (result == 1) == (first == 32 || (first >= 9 && first <= 13))
    ensures next_line: (result == 2) == (first == 0xc2 && second == 0x85)
    ensures unicode_break: (result == 3) == (first == 0xe2 && second == 0x80 && (third == 0xa8 || third == 0xa9))
{
    if first == 32 || (first >= 9 && first <= 13) { return 1; }
    if first == 0xc2 && second == 0x85 { return 2; }
    if first == 0xe2 && second == 0x80 && (third == 0xa8 || third == 0xa9) { return 3; }
    return 0;
}

// Normalize only the displayed copy. Leave message and draft bytes unchanged.
fn single_line_preview(src: const u8[:], out: u8[>..]&, max_bytes: i64)
    requires max_bytes >= 0
{
    out.clear();
    var prev_space = true;
    var skip: i64 = 0;
    for i in src.len {
        if out.len >= max_bytes { break; }
        if skip > 0 { skip -= 1; continue; }
        let b = src[i];
        let next: u8 = if (b == 0xc2 || b == 0xe2) && src.len - i >= 2 { src[i+1] } else { 0 };
        let last: u8 = if b == 0xe2 && src.len - i >= 3 { src[i+2] } else { 0 };
        let space = preview_space_bytes(b, next, last);
        if space > 0 {
            skip = space - 1;
            if !prev_space {
                out.push(' ');
                prev_space = true;
            }
        } else if b >= 32 {
            out.push(b);
            prev_space = false;
        }
    }
    if out.len > 0 {
        var n = out.len;
        var cont: i64 = 0;
        while n > 0 && (out[n - 1] & 0xc0) == 0x80 && cont < 4 {
            n -= 1;
            cont += 1;
        }
        if n > 0 {
            let lead = out[n - 1];
            let need: i64 = if (lead & 0x80) == 0 { 1 }
                else if (lead & 0xe0) == 0xc0 { 2 }
                else if (lead & 0xf0) == 0xe0 { 3 }
                else if (lead & 0xf8) == 0xf0 { 4 }
                else { 1 };
            if cont + 1 < need {
                out.resize(n - 1, 0);
            }
        }
    }
    while out.len > 0 && out[out.len - 1] == ' ' { out.pop(); }
}

fn is_rtl_codepoint(cp: u32) -> bool
    ensures cjk_fullwidth_never_rtl: cp < 0xff00 || cp > 0xffff || !result
    ensures ascii_never_rtl: cp > 0x7f || !result
    ensures cjk_ideograph_never_rtl: cp < 0x4e00 || cp > 0x9fff || !result
    ensures persian_arabic_is_rtl: cp < 0x0600 || cp > 0x06ff || result
    ensures hebrew_is_rtl: cp < 0x0590 || cp > 0x05ff || result
{
    return (cp >= 0x0590 && cp <= 0x05ff) ||
           (cp >= 0x0600 && cp <= 0x06ff) ||
           (cp >= 0x0750 && cp <= 0x077f) ||
           (cp >= 0x08a0 && cp <= 0x08ff) ||
           (cp >= 0xfb1d && cp <= 0xfdff) ||
           (cp >= 0xfe70 && cp <= 0xfefc);
}

// Determine alignment by the first strong letter in supported scripts.
// A later Persian word must not reverse an English or Chinese paragraph.
// Decodes full UTF-8 codepoints so CJK fullwidth punctuation (U+FF00..U+FFFF: ？，！：) never triggers RTL.
fn has_rtl_script(text: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < text.len {
        let b0: u32 = text[i];
        if b0 < 0x80 {
            if (b0 >= 65 && b0 <= 90) || (b0 >= 97 && b0 <= 122) { return false; }
            i += 1;
        } else if (b0 & 0xe0) == 0xc0 && i + 1 < text.len {
            let b1: u32 = text[i + 1];
            if (b1 & 0xc0) == 0x80 {
                let cp: u32 = ((b0 & 0x1f) << 6) | (b1 & 0x3f);
                if (cp >= 0xc0 && cp <= 0x058f) || (cp >= 0x3040 && cp <= 0xd7af) { return false; }
                if is_rtl_codepoint(cp) && !(cp >= 0x0660 && cp <= 0x0669) && !(cp >= 0x06f0 && cp <= 0x06f9) { return true; }
                i += 2;
            } else {
                i += 1;
            }
        } else if (b0 & 0xf0) == 0xe0 && i + 2 < text.len {
            let b1: u32 = text[i + 1];
            let b2: u32 = text[i + 2];
            if (b1 & 0xc0) == 0x80 && (b2 & 0xc0) == 0x80 {
                let cp: u32 = ((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f);
                if (cp >= 0xc0 && cp <= 0x058f) || (cp >= 0x3040 && cp <= 0xd7af) { return false; }
                if is_rtl_codepoint(cp) && !(cp >= 0x0660 && cp <= 0x0669) && !(cp >= 0x06f0 && cp <= 0x06f9) { return true; }
                i += 3;
            } else {
                i += 1;
            }
        } else if (b0 & 0xf8) == 0xf0 && i + 3 < text.len {
            i += 4;
        } else {
            i += 1;
        }
    }
    return false;
}

fn tr(zh: bool, en: const u8[:], zh_str: const u8[:]) -> const u8[:] {
    if active_lang == LANG_FA {
        return i18n_fa::lookup(en);
    }
    return if zh { zh_str } else { en };
}

fn format_bytes(sz: i64, out: u8[>..]&) {
    out.clear();
    if sz < 1024 {
        format(out, sz);
        out.append(" B");
    } else if sz < 1048576 {
        format(out, sz / 1024);
        out.append(" KB");
    } else {
        format(out, sz / 1048576);
        out.append(" MB");
    }
}

fn build_text_payload(text: const u8[:], has_reply: bool, reply_id: const u8[:], reply_preview: const u8[:], mention_all: bool, out: u8[>..]&) {
    out.clear();
    out.push('{');
    json_codec::jb_str(out, "content", text, false);
    if has_reply && reply_id.len > 0 {
        json_codec::jb_str(out, "reply_msg_id", reply_id, true);
        json_codec::jb_str(out, "reply_preview", reply_preview, true);
    }
    if mention_all {
        json_codec::jb_bool(out, "mention_all", true, true);
    }
    out.push('}');
}

fn build_file_payload(name: const u8[:], url: const u8[:], size: i64, is_image: bool, mtype_out: u8[>..]&, payload_out: u8[>..]&, thumb: const u8[:] = "", w: i64 = 0, h: i64 = 0) {
    mtype_out.clear();
    payload_out.clear();
    if is_image {
        mtype_out.append(MSG_IMG);
    } else {
        mtype_out.append(MSG_FILE);
    }
    payload_out.push('{');
    json_codec::jb_str(payload_out, "name", name, false);
    json_codec::jb_str(payload_out, "url", url, true);
    json_codec::jb_i64(payload_out, "size", size, true);
    if is_image && thumb.len > 0 {
        json_codec::jb_str(payload_out,"thumbnail",thumb,true);
        json_codec::jb_i64(payload_out,"width",w,true);
        json_codec::jb_i64(payload_out,"height",h,true);
    }
    payload_out.push('}');
}

fn format_sys_message(raw: const u8[:], zh: bool, out: u8[>..]&) {
    out.clear();
    var act: u8[>..] = []; var actor: u8[>..] = []; var target: u8[>..] = []; var detail: u8[>..] = [];
    let _ = json_codec::body_str(raw, "action", act);
    let _ = json_codec::body_str(raw, "actor_name", actor);
    let _ = json_codec::body_str(raw, "target_name", target);
    let _ = json_codec::body_str(raw, "detail", detail);
    if actor.len == 0 { let _ = json_codec::body_str(raw, "actor_id", actor); }
    if target.len == 0 { let _ = json_codec::body_str(raw, "target_id", target); }
    let a = act[..];
    if a == "group_created" {
        if zh { format(out, actor[..], " 创建了群聊 ", detail[..]); }
        else { format(out, actor[..], " created group ", detail[..]); }
    } else if a == "group_renamed" {
        if zh { format(out, actor[..], " 将群名称修改为「", detail[..], "」"); }
        else { format(out, actor[..], " renamed the group to \"", detail[..], "\""); }
    } else if a == "group_avatar_updated" {
        if zh { format(out, actor[..], " 更新了群头像"); }
        else { format(out, actor[..], " updated the group avatar"); }
    } else if a == "member_invited" {
        if zh { format(out, actor[..], " 邀请了 ", target[..], " 加入群聊"); }
        else { format(out, actor[..], " invited ", target[..], " to the group"); }
    } else if a == "member_kicked" {
        if zh { format(out, actor[..], " 将 ", target[..], " 移出了群聊"); }
        else { format(out, actor[..], " removed ", target[..], " from the group"); }
    } else if a == "member_left" {
        if zh { format(out, actor[..], " 退出了群聊"); }
        else { format(out, actor[..], " left the group"); }
    } else if a == "owner_transferred" {
        if zh { format(out, actor[..], " 将群主转让给了 ", target[..]); }
        else { format(out, actor[..], " transferred ownership to ", target[..]); }
    } else if a == "announcement_updated" {
        if zh { format(out, actor[..], " 发布了群公告：", detail[..]); }
        else { format(out, actor[..], " updated announcement: ", detail[..]); }
    } else if a == "announcement_cleared" {
        if zh { format(out, actor[..], " 清空了群公告"); }
        else { format(out, actor[..], " cleared the group announcement"); }
    } else if a == "group_muted" {
        if zh { format(out, actor[..], " 开启了全员禁言"); }
        else { format(out, actor[..], " muted all members"); }
    } else if a == "group_unmuted" {
        if zh { format(out, actor[..], " 关闭了全员禁言"); }
        else { format(out, actor[..], " unmuted the group"); }
    } else if a == "member_muted" {
        if zh { format(out, actor[..], " 禁言了 ", target[..]); }
        else { format(out, actor[..], " muted ", target[..]); }
    } else if a == "member_unmuted" {
        if zh { format(out, actor[..], " 解除了 ", target[..], " 的禁言"); }
        else { format(out, actor[..], " unmuted ", target[..]); }
    } else if a == "admin_added" {
        if zh { format(out, actor[..], " 将 ", target[..], " 设为管理员"); }
        else { format(out, actor[..], " promoted ", target[..], " to admin"); }
    } else if a == "admin_removed" {
        if zh { format(out, actor[..], " 取消了 ", target[..], " 的管理员身份"); }
        else { format(out, actor[..], " removed admin role from ", target[..]); }
    } else {
        out.append(tr(zh, "Group event", "群聊系统消息"));
    }
}

fn format_merge_preview(raw: const u8[:], zh: bool, out: u8[>..]&) {
    out.clear();
    var title: u8[>..] = [];
    let _ = json_codec::body_str(raw, "title", title);
    let cnt = json_codec::body_i64(raw, "count", 0);
    if title.len > 0 {
        if zh { format(out, "[聊天记录] ", title[..]); }
        else { format(out, "[Chat History] ", title[..]); }
    } else if cnt > 0 {
        if zh { format(out, "[聊天记录] ", cnt, " 条消息"); }
        else { format(out, "[Chat History] ", cnt, " messages"); }
    } else {
        out.append(tr(zh, "[Chat History]", "[聊天记录]"));
    }
}

fn parse_message_preview(msg_type: const u8[:], raw: const u8[:], out: u8[>..]&, zh: bool = true) {
    out.clear();
    if msg_type == MSG_RECALL || msg_type == MSG_RECALL_INFO {
        out.append(tr(zh, "[Recalled]", "[已撤回消息]"));
        return;
    }
    if msg_type == MSG_SYS {
        format_sys_message(raw, zh, out);
        return;
    }
    if msg_type == MSG_MERGE {
        format_merge_preview(raw, zh, out);
        return;
    }
    if msg_type == MSG_CARD {
        var title: u8[>..] = [];
        out.append(tr(zh, "[Card]", "[卡片]"));
        if json_codec::body_str(raw, "title", title) && title.len > 0 { out.append(" "); out.append(title[..]); }
        return;
    }
    if msg_type == MSG_TRANSFER {
        var amt: u8[>..] = [];
        var sym: u8[>..] = [];
        out.append(tr(zh, "[Transfer]", "[转账]"));
        if json_codec::body_str(raw, "amount_text", amt) && amt.len > 0 {
            out.append(" "); out.append(amt[..]);
            if json_codec::body_str(raw, "asset", sym) && sym.len > 0 { out.append(" "); out.append(sym[..]); }
        }
        return;
    }
    if msg_type == MSG_RED_PACKET {
        var greet: u8[>..] = [];
        out.append(tr(zh, "[Red Packet]", "[红包]"));
        if json_codec::body_str(raw, "greeting", greet) && greet.len > 0 { out.append(" "); out.append(greet[..]); }
        return;
    }
    var tmp: u8[>..] = [];
    if msg_type == MSG_IMG {
        if json_codec::body_str(raw, "name", tmp) && tmp.len > 0 {
            out.append(tr(zh, "[Image] ", "[图片] "));
            out.append(tmp[..]);
        } else {
            out.append(tr(zh, "[Image]", "[图片]"));
        }
        return;
    }
    if msg_type == MSG_FILE {
        if json_codec::body_str(raw, "name", tmp) && tmp.len > 0 {
            out.append(tr(zh, "[File] ", "[文件] "));
            out.append(tmp[..]);
        } else {
            out.append(tr(zh, "[File]", "[文件]"));
        }
        return;
    }
    if json_codec::body_str(raw, "content", tmp) {
        out.append(tmp[..]);
        return;
    }
    out.append(raw);
}

// WeChat-aligned contact display name precedence (proved by builtin SMT solver):
// - Self:    (in_group ? group_nick : none) > nickname > fallback > uid
// - Contact: remark > (in_group ? group_nick : none) > nickname > fallback > uid
const NAME_SRC_NONE:       i32 = 0;
const NAME_SRC_REMARK:     i32 = 1;
const NAME_SRC_GROUP_NICK: i32 = 2;
const NAME_SRC_NICKNAME:   i32 = 3;
const NAME_SRC_FALLBACK:   i32 = 4;
const NAME_SRC_UID:        i32 = 5;

fn pick_contact_name_source(is_self: bool, in_group: bool, has_remark: bool,
                            has_group_nick: bool, has_nickname: bool,
                            has_fallback: bool, has_uid: bool) -> i32
    ensures range: result >= NAME_SRC_NONE && result <= NAME_SRC_UID
    ensures self_no_remark: !is_self || result != NAME_SRC_REMARK
    ensures remark_wins: is_self || !has_remark || result == NAME_SRC_REMARK
    ensures group_nick_requires_group: in_group || result != NAME_SRC_GROUP_NICK
    ensures non_empty_when_any: (!has_remark || is_self) && (!in_group || !has_group_nick) && !has_nickname && !has_fallback && !has_uid || result != NAME_SRC_NONE
{
    if !is_self && has_remark { return NAME_SRC_REMARK; }
    if in_group && has_group_nick { return NAME_SRC_GROUP_NICK; }
    if has_nickname { return NAME_SRC_NICKNAME; }
    if has_fallback { return NAME_SRC_FALLBACK; }
    if has_uid { return NAME_SRC_UID; }
    return NAME_SRC_NONE;
}

// WeChat profile subtitle rule: show "Nickname: <nick>" beneath bold primary title
// only when a non-self contact has an explicit remark that differs from their nickname.
fn show_profile_nickname_sub(is_self: bool, has_remark: bool, has_nickname: bool, remark_eq_nick: bool) -> bool
    ensures self_hidden: !is_self || !result
    ensures requires_both: !result || (has_remark && has_nickname && !remark_eq_nick)
{
    return !is_self && has_remark && has_nickname && !remark_eq_nick;
}
