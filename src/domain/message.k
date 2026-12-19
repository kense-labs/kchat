// KChat Client Domain Layer: Message Types, Payload Builders, Preview Parser & Pure Helpers (Zero I/O).

namespace message;

import std;
import src.domain.json_codec;

const MSG_TEXT   = "kchat:text";
const MSG_IMG    = "kchat:img";
const MSG_FILE   = "kchat:file";
const MSG_RECALL = "kchat:recall";
const MSG_ONLINE = "kchat:online";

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

fn build_file_payload(name: const u8[:], url: const u8[:], size: i64, is_image: bool, mtype_out: u8[>..]&, payload_out: u8[>..]&) {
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
    payload_out.push('}');
}

fn parse_message_preview(msg_type: const u8[:], raw: const u8[:], out: u8[>..]&) {
    out.clear();
    if msg_type == MSG_RECALL {
        out.append("[已撤回消息]");
        return;
    }
    var tmp: u8[>..] = [];
    if msg_type == MSG_IMG {
        if json_codec::body_str(raw, "name", tmp) && tmp.len > 0 {
            out.append("[图片] ");
            out.append(tmp[..]);
        } else {
            out.append("[图片]");
        }
        return;
    }
    if msg_type == MSG_FILE {
        if json_codec::body_str(raw, "name", tmp) && tmp.len > 0 {
            out.append("[文件] ");
            out.append(tmp[..]);
        } else {
            out.append("[文件]");
        }
        return;
    }
    if json_codec::body_str(raw, "content", tmp) {
        out.append(tmp[..]);
        return;
    }
    out.append(raw);
}
