// KChat Client Domain Layer: Message Types, Payload Builders, Preview Parser & Pure Helpers (Zero I/O).

namespace message;

import std;
import src.domain.json_codec;

const MSG_TEXT   = "kchat:text";
const MSG_IMG    = "kchat:img";
const MSG_FILE   = "kchat:file";
const MSG_RECALL_INFO = "kchat:recallinfo";
const MSG_RECALL = "kchat:recall";
const MSG_ONLINE = "kchat:online";
const MSG_SYS    = "kchat:sys";
const MSG_MERGE  = "kchat:merge";

const ACCENT_NEUTRAL: i32 = 0;
const ACCENT_BLUE:    i32 = 1;
const ACCENT_VIOLET:  i32 = 2;
const ACCENT_TEAL:    i32 = 3;
const ACCENT_ROSE:    i32 = 4;
const ACCENT_AMBER:   i32 = 5;

fn tr(zh: bool, en: const u8[:], zh_str: const u8[:]) -> const u8[:] {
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
