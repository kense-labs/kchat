namespace cli_messages;

import std;
import json;
import time;
import src.domain.json_codec;
import src.domain.message;
import src.domain.link_preview;
import src.domain.message_commands;
import src.domain.protocol;
import src.application.chat_state;
import src.infrastructure.preferences;
import src.infrastructure.ws_client;
import src.infrastructure.api_client;
import src.infrastructure.attachments;

const ACK_TIMEOUT_MS: i64 = 10000;

fn fail(err: u8[>..]&, reason: const u8[:]) -> bool {
    err.clear();
    err.append(reason);
    return false;
}

fn matches_ack(expected: i32, received: i32, correlated: bool) -> bool
    ensures no_unrelated_ack: !result || (expected == received && correlated)
    ensures accept_correlated: expected != received || !correlated || result
{
    return expected == received && correlated;
}

// A dedicated connection has exactly one in-flight request. Never dispatch desktop
// push handlers here: a read-only command must not acknowledge or publish messages.
fn await_event(ws: ws_client::WsClient&, kind: i32, correlation: const u8[:],
               ack: ws_client::WsEvent&, err: u8[>..]&) -> bool {
    let start = ws_client::mono_ms();
    var events: ws_client::WsEvent[>..] = [];
    while ws_client::mono_ms() - start < ACK_TIMEOUT_MS {
        let ok = ws_client::poll(ws, 100, events);
        for ev in events {
            if ev.kind == ws_client::EV_DISCONNECTED {
                if ev.code != 0 { return fail(err, str("WebSocket session rejected, code ", ev.code)); }
                return fail(err, "WebSocket closed before acknowledgement. Check state before retrying.");
            }
            let correlated = if kind == ws_client::EV_QUERY_ACK { ev.tag[..] == correlation }
                else if kind == ws_client::EV_PUBLISH_ACK { ev.client_uid[..] == correlation }
                else { kind == ws_client::EV_CONNECTED };
            if !matches_ack(kind, ev.kind, correlated) { continue; }
            if ev.code != 0 { return fail(err, str("KChat rejected the request, code ", ev.code)); }
            if kind == ws_client::EV_CONNECTED && ev.user_id[..] != correlation {
                return fail(err, "WebSocket identity does not match the saved session");
            }
            ack = ev;
            return true;
        }
        if !ok { return fail(err, "WebSocket unavailable. Check state before retrying."); }
    }
    return fail(err, "Timed out waiting for acknowledgement. Check state before retrying.");
}

fn request(ws: ws_client::WsClient&, topic: const u8[:], target: const u8[:],
           data: const u8[:], ack: ws_client::WsEvent&, err: u8[>..]&) -> bool {
    if !ws_client::query(ws, topic, topic, target, data) {
        return fail(err, "Could not transmit request. Check state before retrying.");
    }
    return await_event(ws, ws_client::EV_QUERY_ACK, topic, ack, err);
}

fn valid_field(value: const u8[:], max_bytes: i64) -> bool {
    if value.len == 0 || value.len > max_bytes || trim(value).len != value.len { return false; }
    for ch in value { if ch < 32 || ch == 127 { return false; } }
    return true;
}

fn build_text(root: json::Node?, channel: i32, data: u8[>..]&, err: u8[>..]&) -> bool {
    var text: u8[>..] = [];
    var reply: u8[>..] = [];
    var preview: u8[>..] = [];
    if !json_codec::j_str(root, "text", text) || trim(text[..]).len == 0 || text.len > 2048 {
        return fail(err, "Text must contain 1 to 2048 UTF-8 bytes and cannot be blank");
    }
    if json_codec::j_str(root, "replyTo", reply) && !valid_field(reply[..], 128) {
        return fail(err, "Invalid replyTo message ID");
    }
    if json_codec::j_str(root, "replyPreview", preview) && (preview.len > 256 || reply.len == 0) {
        return fail(err, "replyPreview requires replyTo and is limited to 256 bytes");
    }
    let mention_all = json_codec::j_bool(root, "mentionAll", false);
    if mention_all && channel != 2 { return fail(err, "mentionAll requires a group"); }
    message::build_text_payload(text[..], reply.len > 0, reply[..], preview[..], mention_all, data);
    if !message_commands::valid_text_size(text.len, data.len) { return fail(err, "Encoded message exceeds 4096 bytes"); }
    return true;
}

// Query topics form a closed list. Raw protocol topics and arbitrary frames are never accepted.
fn encode_query(name: const u8[:], root: json::Node?, target: const u8[:], channel: i32,
                mid: const u8[:], data: u8[>..]&, err: u8[>..]&) -> const u8[:] {
    let limit = json_codec::j_i64(root, "limit", 50);
    let before_seq = json_codec::j_i64(root, "beforeSeq", 0);
    let before_time = json_codec::j_i64(root, "beforeTime", 0);
    let since = json_codec::j_i64(root, "since", 0);
    if !message_commands::valid_page(limit, before_seq, before_time) || since < 0 {
        err.append("Use limit 1 to 100, nonnegative cursors and only one of beforeSeq or beforeTime");
        return "";
    }
    let count = limit as! i32;
    if name == "messages.history" {
        protocol::enc_qry_hismsgs(target, channel, before_time, count, data, before_seq);
        return "qry_hismsgs";
    }
    if name == "messages.search" || name == "messages.search-all" {
        var query: u8[>..] = [];
        let _ = json_codec::j_str(root, "query", query);
        let category = json_codec::j_i64(root, "category", 0);
        if query.len > 128 || category < 0 || category > 3 || (trim(query[..]).len == 0 && category == 0) {
            err.append("Use a query up to 128 bytes or a search category from 1 to 3"); return "";
        }
        if name == "messages.search-all" { data.append(query[..]); return "qry_search_chats"; }
        protocol::enc_search_history(target, channel, before_seq, query[..], category, count, data);
        return "qry_search_history";
    }
    if name == "messages.get" {
        protocol::put_bytes(data, 3, mid);
        return "qry_hismsg_by_ids";
    }
    if name == "messages.sync" { protocol::enc_sync_msgs(since, data); return "sync_msgs"; }
    if name == "messages.merged" { protocol::enc_qry_merged(mid, data); return "qry_merged_msgs"; }
    if name == "messages.recall" { protocol::enc_recall_msg(mid, data); return "recall_msg"; }
    if name == "messages.delete" { protocol::enc_del_msg(mid, data); return "del_msg"; }
    if name == "messages.edit" {
        var body: u8[>..] = [];
        if !build_text(root, channel, body, err) { return ""; }
        protocol::enc_modify_msg(mid, message::MSG_TEXT, body[..], data);
        return "modify_msg";
    }
    if name == "messages.mark-read" { protocol::enc_mark_read_one(mid, data); return "mark_read"; }
    if name == "messages.read-detail" {
        protocol::enc_qry_read_detail(target, channel, mid, data); return "qry_read_detail";
    }
    if name == "messages.reactions" { protocol::enc_qry_msg_exset_one(mid, data); return "qry_msg_exset"; }
    if name == "messages.react" || name == "messages.unreact" {
        var emoji: u8[>..] = [];
        if !json_codec::j_str(root, "emoji", emoji) || !valid_field(emoji[..], 32) {
            err.append("An emoji of up to 32 UTF-8 bytes is required"); return "";
        }
        protocol::enc_msg_ext(mid, emoji[..], emoji[..], data);
        return if name == "messages.react" { "msg_exset" } else { "del_msg_exset" };
    }
    if name == "messages.pin" || name == "messages.unpin" || name == "messages.pinned" {
        protocol::enc_top_msg(target, channel, mid, data);
        if name == "messages.pin" { return "set_top_msg"; }
        return if name == "messages.unpin" { "del_top_msg" } else { "get_top_msg" };
    }
    if name == "favorites.list" { protocol::enc_qry_favorites(count, data); return "qry_favorite_msgs"; }
    if name == "favorites.add" || name == "favorites.remove" {
        protocol::enc_favorite_msg(mid, data);
        return if name == "favorites.add" { "add_favorite_msgs" } else { "del_favorite_msgs" };
    }
    if name == "conversations.list" || name == "conversations.sync" || name == "conversations.pinned" {
        protocol::enc_qry_convers(count, data);
        protocol::put_i64(data, 1, if name == "conversations.sync" { since } else { before_time });
        if name == "conversations.sync" { return "sync_convers"; }
        return if name == "conversations.pinned" { "qry_top_convers" } else { "qry_convers" };
    }
    if name == "conversations.add" { protocol::enc_add_conver(target, channel, data); return "add_conver"; }
    if name == "conversations.get" || name == "conversations.clear-history" {
        protocol::enc_clean_hismsg(target, channel, data);
        return if name == "conversations.get" { "qry_conver" } else { "clean_hismsg" };
    }
    if name == "conversations.unread-count" { return "qry_total_unread_count"; }
    if name == "conversations.clear-all-unread" { return "clear_total_unread"; }
    if name == "conversations.mark-unread" { protocol::enc_mark_unread(target, channel, data); return "mark_unread"; }
    let enabled = json_codec::j_bool(root, "enabled", false);
    if name == "conversations.mute" { protocol::enc_undisturb(target, channel, enabled, data); return "undisturb_convers"; }
    if name == "conversations.pin" || name == "conversations.delete" || name == "conversations.clear-unread" {
        protocol::enc_conver_action(target, channel, name == "conversations.pin", enabled, data);
        if name == "conversations.pin" { return "top_convers"; }
        return if name == "conversations.delete" { "del_convers" } else { "clear_unread" };
    }
    if name == "conversation-tags.list" { return "qry_user_conver_tags"; }
    if starts_with(name, "conversation-tags.") {
        var tag: u8[>..] = [];
        var label: u8[>..] = [];
        if !json_codec::j_str(root, "tag", tag) || !valid_field(tag[..], 64) {
            err.append("A tag ID of up to 64 bytes is required"); return "";
        }
        if name == "conversation-tags.create" || name == "conversation-tags.delete" {
            if name == "conversation-tags.create" && (!json_codec::j_str(root, "name", label) || !valid_field(label[..], 128)) {
                err.append("A tag name of up to 128 bytes is required"); return "";
            }
            protocol::enc_user_conver_tag(tag[..], label[..], data);
            return if name == "conversation-tags.create" { "create_user_conver_tags" } else { "del_user_conver_tags" };
        }
        if name == "conversation-tags.attach" || name == "conversation-tags.detach" {
            protocol::enc_tag_conver(tag[..], "", target, channel, data);
            return if name == "conversation-tags.attach" { "tag_add_convers" } else { "tag_del_convers" };
        }
    }
    err.append("Unknown messaging operation");
    return "";
}

fn render_message(dm: const protocol::DownMsgPb&, user: const u8[:], out: u8[>..]&) {
    var msg = chat_state::ChatMessage { .. };
    chat_state::down_msg_to_chat(dm, user, msg, false);
    out.push('{');
    json_codec::jb_str(out, "messageId", msg.msg_id[..], false);
    json_codec::jb_str(out, "clientUid", msg.client_uid[..], true);
    json_codec::jb_i64(out, "sequence", msg.msg_seq, true);
    json_codec::jb_i64(out, "timestamp", msg.msg_time, true);
    json_codec::jb_str(out, "target", msg.conv_target[..], true);
    json_codec::jb_i64(out, "channel", msg.channel_type, true);
    json_codec::jb_str(out, "senderId", msg.sender_id[..], true);
    json_codec::jb_str(out, "senderName", msg.sender_name[..], true);
    json_codec::jb_str(out, "type", msg.msg_type[..], true);
    json_codec::jb_str(out, "text", msg.text[..], true);
    json_codec::jb_bool(out, "outgoing", msg.is_send, true);
    json_codec::jb_bool(out, "read", msg.is_read, true);
    json_codec::jb_i64(out, "readCount", msg.read_count, true);
    json_codec::jb_bool(out, "edited", msg.is_edited, true);
    json_codec::jb_bool(out, "recalled", msg.is_recalled, true);
    if msg.quoted_id.len > 0 {
        json_codec::jb_str(out, "replyTo", msg.quoted_id[..], true);
        json_codec::jb_str(out, "replyPreview", msg.reply_preview[..], true);
    }
    if msg.file_name.len > 0 {
        json_codec::jb_str(out, "fileName", msg.file_name[..], true);
        json_codec::jb_i64(out, "fileSize", msg.file_size, true);
    }
    if msg.msg_type[..] == message::MSG_CARD && dm.msg_content.len > 0 {
        out.append(",\"card\":");
        out.append(dm.msg_content[..]);
    }
    out.push('}');
}

fn render_conversation(c: const protocol::ConversationPb&, out: u8[>..]&) {
    var preview: u8[>..] = [];
    message::parse_message_preview(c.latest_type[..], c.latest_content[..], preview, false);
    out.push('{');
    json_codec::jb_str(out, "target", c.target_id[..], false);
    json_codec::jb_i64(out, "channel", c.channel_type, true);
    json_codec::jb_str(out, "title", c.title[..], true);
    json_codec::jb_i64(out, "sortTime", c.sort_time, true);
    json_codec::jb_i64(out, "unreadCount", c.unread_count, true);
    json_codec::jb_bool(out, "markedUnread", c.unread_tag, true);
    json_codec::jb_bool(out, "pinned", c.is_top, true);
    json_codec::jb_bool(out, "muted", c.undisturb, true);
    json_codec::jb_str(out, "latestMessageId", c.latest_id[..], true);
    json_codec::jb_str(out, "latestType", c.latest_type[..], true);
    let end = link_preview::utf8_safe_prefix(preview[..], 256);
    json_codec::jb_str(out, "preview", preview[..end], true);
    json_codec::jb_bool(out, "previewTruncated", end < preview.len, true);
    out.push('}');
}

fn render_users(users: const protocol::UserInfoPb[:], out: u8[>..]&) {
    out.push('[');
    for i in users.len {
        if i > 0 { out.push(','); }
        out.push('{');
        json_codec::jb_str(out, "userId", users[i].user_id[..], false);
        json_codec::jb_str(out, "nickname", users[i].nickname[..], true);
        out.push('}');
    }
    out.push(']');
}

fn render_reply(topic: const u8[:], data: const u8[:], user: const u8[:],
                out: u8[>..]&, err: u8[>..]&) -> bool {
    if topic == "qry_hismsgs" || topic == "qry_search_history" || topic == "qry_search_chats" ||
       topic == "qry_merged_msgs" || topic == "sync_msgs" || topic == "qry_hismsg_by_ids" {
        var rows: protocol::DownMsgPb[>..] = [];
        var cursor: i64 = 0;
        var finished = false;
        protocol::decode_sync_msgs_resp(data, rows, cursor, finished);
        if topic == "qry_hismsg_by_ids" {
            if rows.len != 1 { return fail(err, "Message not found or not visible"); }
            render_message(rows[0], user, out);
            return true;
        }
        if topic == "sync_msgs" {
            out.push('{');
            json_codec::jb_i64(out, "nextSince", cursor, false);
            json_codec::jb_bool(out, "finished", finished, true);
            json_codec::jb_key(out, "messages", true);
        }
        out.push('[');
        for i in rows.len {
            if i > 0 { out.push(','); }
            render_message(rows[i], user, out);
        }
        out.push(']');
        if topic == "sync_msgs" { out.push('}'); }
    } else if topic == "get_top_msg" {
        var msg = protocol::DownMsgPb { .. };
        if protocol::decode_top_msg(data, msg) { render_message(msg, user, out); }
        else { out.append("null"); }
    } else if topic == "qry_convers" || topic == "qry_top_convers" || topic == "sync_convers" {
        var rows: protocol::ConversationPb[>..] = [];
        protocol::decode_conversations_list(data, rows);
        out.push('[');
        for i in rows.len {
            if i > 0 { out.push(','); }
            render_conversation(rows[i], out);
        }
        out.push(']');
    } else if topic == "qry_conver" || topic == "add_conver" {
        var c = protocol::ConversationPb { .. };
        protocol::decode_conversation(data, c);
        if c.target_id.len == 0 { return fail(err, "Conversation not found"); }
        render_conversation(c, out);
    } else if topic == "qry_total_unread_count" {
        var total: i64 = 0;
        if data.len > 0 {
            var pos: i64 = 0;
            var field: i32 = 0;
            var wire: i32 = 0;
            if !protocol::read_tag(data, pos, field, wire) || field != 1 || wire != protocol::WIRE_VARINT {
                return fail(err, "Invalid unread count response");
            }
            let value, ok = protocol::read_varint(data, pos);
            if !ok { return fail(err, "Invalid unread count response"); }
            total = value as! i64;
        }
        out.push('{');
        json_codec::jb_i64(out, "unreadCount", total, false);
        out.push('}');
    } else if topic == "qry_read_detail" {
        var detail = protocol::ReadDetailPb { .. };
        protocol::decode_read_detail(data, detail);
        out.push('{');
        json_codec::jb_i64(out, "readCount", detail.read_count, false);
        json_codec::jb_i64(out, "memberCount", detail.member_count, true);
        json_codec::jb_key(out, "readUsers", true);
        render_users(detail.read_users[..], out);
        json_codec::jb_key(out, "unreadUsers", true);
        render_users(detail.unread_users[..], out);
        out.push('}');
    } else if topic == "qry_msg_exset" {
        var rows: protocol::MsgExtItemPb[>..] = [];
        protocol::decode_msg_exset_resp(data, rows);
        out.push('[');
        for i in rows.len {
            if i > 0 { out.push(','); }
            out.push('{');
            json_codec::jb_str(out, "messageId", rows[i].msg_id[..], false);
            json_codec::jb_str(out, "emoji", rows[i].key[..], true);
            json_codec::jb_str(out, "userId", rows[i].user_id[..], true);
            json_codec::jb_str(out, "nickname", rows[i].nickname[..], true);
            out.push('}');
        }
        out.push(']');
    } else if topic == "qry_favorite_msgs" {
        var rows: protocol::FavoriteMsgPb[>..] = [];
        protocol::decode_favorite_msgs(data, rows);
        out.push('[');
        for i in rows.len {
            if i > 0 { out.push(','); }
            out.push('{');
            json_codec::jb_i64(out, "createdTime", rows[i].created_time, false);
            json_codec::jb_key(out, "message", true);
            render_message(rows[i].msg, user, out);
            out.push('}');
        }
        out.push(']');
    } else if topic == "qry_user_conver_tags" {
        var tags: protocol::ConverTagPb[>..] = [];
        protocol::decode_conver_tags(data, tags);
        out.push('[');
        for i in tags.len {
            if i > 0 { out.push(','); }
            out.push('{');
            json_codec::jb_str(out, "tag", tags[i].tag[..], false);
            json_codec::jb_str(out, "name", tags[i].tag_name[..], true);
            out.push('}');
        }
        out.push(']');
    } else {
        out.append("{\"acknowledged\":true}");
    }
    return true;
}

fn load_upload(path: const u8[:], image: bool, filename: u8[>..]&, bytes: u8[>..]&, err: u8[>..]&) -> bool {
    if path.len == 0 || find(path, "\x00") >= 0 { return fail(err, "Invalid attachment path"); }
    var slash = rfind(path, "/");
    let backslash = rfind(path, "\\");
    if backslash > slash { slash = backslash; }
    let folder = if slash < 0 { "." } else { path[..slash] };
    filename.append(path[slash+1..]);
    if !attachments::read_local(folder, filename[..], bytes) {
        return fail(err, "Expected a readable, nonempty local file up to 8 MiB with a valid filename");
    }
    if image && !starts_with(bytes[..], "\x89PNG\r\n\x1a\n") && !starts_with(bytes[..], "\xff\xd8\xff") {
        return fail(err, "Expected a PNG or JPEG image");
    }
    return true;
}

// Forwarding copies only the visible text. Attachment references are scoped to the
// original message, so retrieve the authorized bytes and create a fresh attachment.
fn load_forward(ws: ws_client::WsClient&, api: const api_client::ApiClient&, mid: const u8[:],
                body: u8[>..]&, filename: u8[>..]&, bytes: u8[>..]&, image: bool&, err: u8[>..]&) -> bool {
    var q: u8[>..] = [];
    protocol::put_bytes(q, 3, mid);
    var ack = ws_client::WsEvent { .. };
    if !request(ws, "qry_hismsg_by_ids", "", q[..], ack, err) { return false; }
    var rows: protocol::DownMsgPb[>..] = [];
    protocol::decode_down_msgs_list(ws_client::reply_data(ws, ack), rows);
    if rows.len != 1 || rows[0].msg_id[..] != mid { return fail(err, "Message not found or not visible"); }
    let raw = rows[0].msg_content[..];
    let kind = rows[0].msg_type[..];
    if kind == message::MSG_TEXT {
        var text: u8[>..] = [];
        if !json_codec::body_str(raw, "content", text) || trim(text[..]).len == 0 {
            return fail(err, "Message has no forwardable text");
        }
        message::build_text_payload(text[..], false, "", "", false, body);
        if !message_commands::valid_text_size(text.len, body.len) { return fail(err, "Forwarded text exceeds the message limit"); }
        return true;
    }
    image = kind == message::MSG_IMG;
    if !image && kind != message::MSG_FILE { return fail(err, "Only text, images and files can be forwarded"); }
    let size = json_codec::body_i64(raw, "size", 0);
    if !json_codec::body_str(raw, "name", filename) || filename.len > 128 || !attachments::valid_name(filename[..]) ||
       !attachments::download(api, mid, size, bytes) {
        return fail(err, "Unable to retrieve the source attachment");
    }
    return true;
}

fn send(ws: ws_client::WsClient&, session: const preferences::SavedSession&, target: const u8[:], channel: i32,
        client_uid: const u8[:], forward_mid: const u8[:], as_image: bool, body: u8[>..]&,
        filename: u8[>..]&, bytes: u8[>..]&, out: u8[>..]&, err: u8[>..]&) -> bool {
    let api = api_client::make_client(session.server_url[..], session.app_key[..], session.authorization[..]);
    var image = as_image;
    if forward_mid.len > 0 && !load_forward(ws, api, forward_mid, body, filename, bytes, image, err) { return false; }
    var kind: u8[>..] = [];
    if bytes.len > 0 {
        var ref: u8[>..] = [];
        if !attachments::upload(api, bytes[..], ref) { return fail(err, "Attachment upload failed"); }
        message::build_file_payload(filename[..], ref[..], bytes.len, image, kind, body);
    } else {
        kind.append(message::MSG_TEXT);
    }
    if body.len == 0 || body.len > 4096 { return fail(err, "Invalid message size"); }
    let topic = if channel == 2 { "g_msg" } else { "p_msg" };
    if !ws_client::publish(ws, topic, target, kind[..], body[..], 3, client_uid) {
        return fail(err, "Message transmission failed. Check history before retrying.");
    }
    var ack = ws_client::WsEvent { .. };
    if !await_event(ws, ws_client::EV_PUBLISH_ACK, client_uid, ack, err) { return false; }
    if ack.msg_id.len == 0 { return fail(err, "Missing message ID. Check history before retrying."); }
    out.push('{');
    json_codec::jb_str(out, "messageId", ack.msg_id[..], false);
    json_codec::jb_str(out, "clientUid", ack.client_uid[..], true);
    json_codec::jb_i64(out, "sequence", ack.msg_seq, true);
    json_codec::jb_i64(out, "timestamp", ack.timestamp, true);
    out.push('}');
    return true;
}

struct PendingFile {
    name: u8[..128] = "",
    start: i64 = 0,
    size: i64 = 0,
    photo: bool = false,
}

// Freeze every input before opening a socket. An unreadable last file must not
// leave a partially delivered batch. Keep the same limits as a desktop draft.
fn stage_files(files: json::Node?, items: PendingFile[>..]&, data: u8[>..]&, err: u8[>..]&) -> bool {
    guard files else { err.append("Expected 1 to 9 file paths"); return false; }
    var entry = files.first;
    var bytes: u8[>..] = [];
    var detail: u8[>..] = [];
    while entry {
        let path, ok = json::as_string(entry);
        if !ok || items.len >= 9 { err.append("Expected 1 to 9 file paths"); return false; }
        var name: u8[>..] = [];
        bytes.clear();
        if !load_upload(path, false, name, bytes, detail) { err.append(detail[..]); return false; }
        if name.len > 128 || !chat_state::draft_attachment_fits(data.len,bytes.len,0,items.len,items.len) {
            err.append("Attachment size, file count or filename limit exceeded"); return false;
        }
        let image = starts_with(bytes[..], "\x89PNG\r\n\x1a\n") || starts_with(bytes[..], "\xff\xd8\xff");
        var item = PendingFile { start: data.len, size: bytes.len, photo: image, .. };
        item.name.append(name[..]);
        data.append(bytes[..]);
        items.push(item);
        entry .= entry.next;
    }
    if items.len == 0 { err.append("Expected at least one file"); return false; }
    return true;
}

fn deliver_batch(ws: ws_client::WsClient&, session: const preferences::SavedSession&, target: const u8[:],
                 channel: i32, uid: const u8[:], items: const PendingFile[:], data: const u8[:],
                 caption: const u8[:], out: u8[>..]&, err: u8[>..]&) -> bool {
    var bytes: u8[>..] = [];
    out.append("{\"deliveries\":[");
    let total = if caption.len > 0 { items.len + 1 } else { items.len };
    for i in total {
        var body: u8[>..] = [];
        var name: u8[>..] = [];
        var image = false;
        bytes.clear();
        if i < items.len {
            let file = items[i];
            image = file.photo;
            name.append(file.name[..]);
            bytes.append(data[file.start..file.start + file.size]);
        } else { body.append(caption); }
        let part = str(uid, "-", i + 1);
        var ack: u8[>..] = [];
        if !send(ws,session,target,channel,part[..],"",image,body,name,bytes,ack,err) {
            format(err, " Confirmed ", i, " of ", total, ". Check history before retrying.");
            out.append("]}");
            return false;
        }
        if i > 0 { out.push(','); }
        out.append(ack[..]);
    }
    out.append("]}");
    return true;
}


fn execute(name: const u8[:], input: const u8[:], session: const preferences::SavedSession&,
           out: u8[>..]&, err: u8[>..]&) -> bool {
    out.clear();
    err.clear();
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, parse_err = json::parse(input, nodes, decoded);
    if parse_err.len != 0 || !root { return fail(err, "Invalid command input"); }
    let ch = json_codec::j_i64(root, "channel", 1);
    if !message_commands::valid_channel(ch) { return fail(err, "Use channel 1 for a peer or 2 for a group"); }
    let channel = ch as! i32;
    var target: u8[>..] = [];
    var mid: u8[>..] = [];
    if json_codec::j_str(root, "target", target) && !valid_field(target[..], 128) { return fail(err, "Invalid target ID"); }
    if json_codec::j_str(root, "messageId", mid) && !valid_field(mid[..], 128) { return fail(err, "Invalid message ID"); }

    var batch: PendingFile[>..] = [];
    let publish = name == "messages.compose" || name == "messages.send" || name == "messages.send-image" || name == "messages.send-file" || name == "messages.forward";
    var data: u8[>..] = [];
    var filename: u8[>..] = [];
    var bytes: u8[>..] = [];
    var client_uid: u8[>..] = [];
    var topic: u8[>..] = [];
    if publish {
        if target.len == 0 { return fail(err, "Target ID required"); }
        if !json_codec::j_str(root, "clientUid", client_uid) { format(client_uid, "kchat-", time::wall_ns(), "-", time::monotonic_ns()); }
        if !valid_field(client_uid[..], 128) { return fail(err, "Invalid clientUid"); }
        if name == "messages.compose" {
            if client_uid.len > 125 { return fail(err,"Use at most 125 bytes for a batch clientUid"); }
            if json::member(root,"text") && !build_text(root,channel,data,err) { return false; }
            if !stage_files(json::member(root,"files"),batch,bytes,err) { return false; }
        } else if name == "messages.send" {
            if !build_text(root, channel, data, err) { return false; }
        } else if name == "messages.forward" {
            if mid.len == 0 { return fail(err, "Source message ID required"); }
        } else {
            var path: u8[>..] = [];
            if !json_codec::j_str(root, "path", path) { return fail(err, "Attachment path required"); }
            if !load_upload(path[..], name == "messages.send-image", filename, bytes, err) { return false; }
        }
    } else {
        topic.append(encode_query(name, root, target[..], channel, mid[..], data, err));
        if topic.len == 0 { return false; }
    }

    if session.user_id.len == 0 || session.app_key.len == 0 || session.kchat_token.len == 0 ||
       session.authorization.len == 0 || session.server_url.len == 0 || chat_state::is_previous_gateway(session.server_url[..]) {
        return fail(err, "A current KChat session is required");
    }
    let addr = if session.ws_host.len > 0 { session.ws_host[..] } else { session.server_url[..] };
    if starts_with(addr, "wss://") || starts_with(addr, "https://") {
        return fail(err, "The native WebSocket client does not support TLS");
    }
    var ws = ws_client::WsClient { .. };
    defer ws_client::disconnect(ws);
    var connect_err: u8[>..] = [];
    let dev = str("kchat-cli-", time::wall_ns());
    if !ws_client::connect(ws, addr, session.app_key[..], session.kchat_token[..], dev, connect_err) {
        return fail(err, "Could not connect to the KChat WebSocket endpoint");
    }
    var ack = ws_client::WsEvent { .. };
    if !await_event(ws, ws_client::EV_CONNECTED, session.user_id[..], ack, err) { return false; }
    if batch.len > 0 {
        return deliver_batch(ws,session,target[..],channel,client_uid[..],batch[..],bytes[..],data[..],out,err);
    }
    if publish {
        return send(ws, session, target[..], channel, client_uid[..], if name == "messages.forward" { mid[..] } else { "" },
                    name == "messages.send-image", data, filename, bytes, out, err);
    }
    let rpc_target = if name == "messages.merged" { mid[..] } else { "" };
    if !request(ws, topic[..], rpc_target, data[..], ack, err) { return false; }
    return render_reply(topic[..], ws_client::reply_data(ws, ack), session.user_id[..], out, err);
}
