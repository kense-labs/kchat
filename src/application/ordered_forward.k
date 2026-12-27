// One in-flight message per confirmed mobile forward operation.
namespace ordered_forward;
import std;
import src.domain.message;
import src.application.chat_state;
import src.application.mobile_session;
import src.infrastructure.ws_client;
import src.infrastructure.async_net;
import src.infrastructure.attachments;

struct Batch {
    target: u8[..128] = "",
    channel: i32 = 0,
    owner: u8[..128] = "",
    cursor: i64 = 0,
    upload: i64 = 0,
    pending: u8[..128] = "",
    since: i64 = 0,
    items: chat_state::ChatMessage[>..] = [],
}

fn valid_count(n: i64) -> bool
    ensures exact: result == (n > 0 && n <= 50)
{
    return n > 0 && n <= 50;
}

fn advance(cursor: i64, count: i64, confirmed: bool) -> i64
    requires bounds: cursor >= 0 && cursor < count && count <= 50
    ensures range: result >= cursor && result <= count
    ensures acknowledged: !confirmed || result == cursor + 1
    ensures waiting: confirmed || result == cursor
{
    return if confirmed { cursor + 1 } else { cursor };
}

fn expired(now: i64, start: i64) -> bool
    ensures exact: result == (start >= 0 && now >= start && now - start >= 120000)
{
    return start >= 0 && now >= start && now - start >= 120000;
}

fn reset(b: Batch&) {
    b.items.clear();
    b.target.clear();
    b.owner.clear();
    b.channel = 0;
    b.cursor = 0;
    b.upload = 0;
    b.pending.clear();
    b.since = 0;
}

fn supported(m: const chat_state::ChatMessage&) -> bool {
    if m.msg_id.len == 0 || m.is_recalled || m.rejected { return false; }
    if m.msg_type[..] == message::MSG_TEXT { return m.text.len > 0; }
    return (m.msg_type[..] == message::MSG_IMG || m.msg_type[..] == message::MSG_FILE) &&
        m.file_size > 0 && m.file_size <= attachments::LIMIT;
}

fn begin(b: Batch&, st: const chat_state::KChatState&, target: const u8[:], channel: i32, many: bool,
         single: const chat_state::ChatMessage&) -> bool {
    if b.items.len > 0 || !mobile_session::recipient_available(st,target,channel) { return false; }
    if many {
        if !valid_count(st.selected_mids.len) { return false; }
        // Selection order can differ from timeline order. Validate everything
        // before sending and copy rows so history updates cannot change the plan.
        for m in st.messages {
            if !chat_state::in_current_chat(st,m) || !chat_state::is_msg_selected(st,m.msg_id[..]) { continue; }
            if !supported(m) { reset(b); return false; }
            for old in b.items { if old.msg_id[..] == m.msg_id[..] { reset(b); return false; } }
            b.items.push(m);
        }
        if b.items.len != st.selected_mids.len { reset(b); return false; }
    } else {
        if !supported(single) { return false; }
        b.items.push(single);
    }
    chat_state::set128(b.target,target);
    b.channel = channel;
    b.owner = st.session.user_id;
    b.since = ws_client::mono_ms();
    return true;
}

fn stop(b: Batch&, st: chat_state::KChatState&) {
    chat_state::notify_toast(st,str(message::tr(st.zh,"Forwarding stopped · confirmed ","转发中止，已确认 "),b.cursor,"/",b.items.len)[..]);
    reset(b);
}

fn accepted(b: Batch&, st: chat_state::KChatState&) {
    b.cursor = advance(b.cursor,b.items.len,true);
    b.pending.clear();
    b.since = ws_client::mono_ms();
    if b.cursor == b.items.len {
        chat_state::notify_toast(st,message::tr(st.zh,"Forwarded","已转发"));
        reset(b);
    }
}

fn publish(b: Batch&, st: chat_state::KChatState&, ws: ws_client::WsClient&, kind: const u8[:], payload: const u8[:]) {
    if payload.len == 0 || payload.len > 4096 || !chat_state::publish_message(st,ws,b.target[..],b.channel,kind,payload) {
        stop(b,st);
        return;
    }
    let last = st.messages.len - 1;
    st.messages[last].forwarded = true;
    b.pending = st.messages[last].client_uid;
    b.since = ws_client::mono_ms();
    if st.demo { accepted(b,st); }
}

fn recalled(st: const chat_state::KChatState&, mid: const u8[:]) -> bool {
    for m in st.messages { if m.msg_id[..] == mid && m.is_recalled { return true; } }
    return false;
}

fn upload_result(b: Batch&, st: chat_state::KChatState&, ws: ws_client::WsClient&, r: const async_net::AttResp&) {
    if b.items.len == 0 || b.upload == 0 || b.upload != r.seq || r.mid[..] != b.items[b.cursor].msg_id[..] ||
       r.target[..] != b.target[..] || r.channel != b.channel { return; }
    b.upload = 0;
    if !r.ok || !st.session.active || st.session.user_id[..] != b.owner[..] || !ws.connected ||
       recalled(st,r.mid[..]) || expired(ws_client::mono_ms(),b.since) { stop(b,st); return; }
    var kind: u8[>..] = [];
    var content: u8[>..] = [];
    message::build_file_payload(r.name[..],r.file_ref[..],r.size,r.image,kind,content,r.thumb_ref[..],r.thumb_w,r.thumb_h);
    publish(b,st,ws,kind[..],content[..]);
}

fn pump(b: Batch&, st: chat_state::KChatState&, ws: ws_client::WsClient&, net: async_net::Worker&) {
    if b.items.len == 0 { return; }
    if !st.session.active || b.owner[..] != st.session.user_id[..] { reset(b); return; }
    if expired(ws_client::mono_ms(),b.since) { stop(b,st); return; }
    if b.upload != 0 { return; }
    if b.pending.len > 0 {
        for pos in st.messages.len {
            let i = st.messages.len - 1 - pos;
            if st.messages[i].client_uid[..] != b.pending[..] || !st.messages[i].is_send ||
               st.messages[i].conv_target[..] != b.target[..] || st.messages[i].channel_type != b.channel { continue; }
            if st.messages[i].rejected { stop(b,st); }
            else if st.messages[i].msg_id.len > 0 { accepted(b,st); }
            return;
        }
        return;
    }
    let src = b.items[b.cursor];
    if recalled(st,src.msg_id[..]) { stop(b,st); return; }
    if src.msg_type[..] == message::MSG_TEXT {
        var payload: u8[>..] = [];
        message::build_text_payload(src.text[..],false,"","",false,payload);
        publish(b,st,ws,message::MSG_TEXT,payload[..]);
    } else if st.demo {
        var copy = src;
        copy.channel_type = b.channel;
        copy.conv_target = b.target;
        copy.sender_id = st.session.user_id;
        copy.sender_name = st.session.nickname;
        copy.is_send = true;
        copy.forwarded = true;
        copy.msg_time = ws_client::now_ms();
        copy.quoted_id.clear();
        copy.reply_preview.clear();
        chat_state::set128(copy.msg_id,str("forward-",copy.msg_time,"-",st.messages.len)[..]);
        st.messages.push(copy);
        accepted(b,st);
    } else if ws.connected {
        if !async_net::request_att_forward(net,st.session.server_url[..],st.session.app_key[..],st.session.authorization[..],
            b.target[..],b.channel,src.msg_id[..],src.file_name[..],src.file_size,src.msg_type[..] == message::MSG_IMG) {
            stop(b,st);
            return;
        }
        b.upload = net.att_up_seq;
    }
}
