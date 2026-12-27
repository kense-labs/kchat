// The worker owns the temporary download until its response is accepted.
// The document screen owns it thereafter, until back, recall or logout.
namespace mobile_document;
import std;
import os;
import src.application.chat_state;
import src.domain.message;
import src.infrastructure.attachments;
import src.infrastructure.async_net;

const DOCUMENT_LIMIT: i64 = attachments::LIMIT;
const OPEN: i32 = 1;
const SAVE: i32 = 2;
const SHARE: i32 = 3;

struct Document {
    mid: u8[..128] = "",
    name: u8[..128] = "",
    owner: u8[..128] = "",
    target: u8[..128] = "",
    channel: i32 = 0,
    size: i64 = 0,
    path: u8[..256] = "",
    seq: i64 = 0,
    index: i64 = -1,
}

fn admissible(size: i64, recalled: bool, sent: bool, attachment: bool) -> bool
    ensures exact: result == (size > 0 && size <= DOCUMENT_LIMIT && !recalled && sent && attachment)
{
    return size > 0 && size <= DOCUMENT_LIMIT && !recalled && sent && attachment;
}

fn accepts(pending: i64, reply: i64, same: bool, expected: i64, actual: i64, ok: bool) -> bool
    ensures bound: !result || (pending > 0 && reply == pending && actual > 0 && actual <= DOCUMENT_LIMIT)
    ensures exact: result == (pending > 0 && pending == reply && same && expected > 0 && expected <= DOCUMENT_LIMIT && actual == expected && ok)
{
    return pending > 0 && pending == reply && same && expected > 0 && expected <= DOCUMENT_LIMIT && actual == expected && ok;
}

fn can_use(action: i32, present: bool, seq: i64, current: bool) -> bool
    ensures exact: result == (action >= OPEN && action <= SHARE && present && seq == 0 && current)
{
    return action >= OPEN && action <= SHARE && present && seq == 0 && current;
}

fn close(d: Document&) {
    if d.path.len > 0 { let _ = os::delete_file(d.path[..]); }
    d = Document { .. };
}

fn available(st: const chat_state::KChatState&, m: const chat_state::ChatMessage&) -> bool {
    return st.session.active && !st.demo && chat_state::in_current_chat(st,m) &&
        m.msg_type[..] == message::MSG_FILE && attachments::valid_name(m.file_name[..]) &&
        admissible(m.file_size,m.is_recalled,m.msg_id.len > 0 && !m.rejected,starts_with(m.file_url[..],"attachment:"));
}

fn select(d: Document&, st: const chat_state::KChatState&, index: i64) -> bool {
    if index < 0 || index >= st.messages.len || !available(st,st.messages[index]) { return false; }
    close(d);
    let m = st.messages[index];
    d.index = index;
    d.mid = m.msg_id;
    d.name = m.file_name;
    d.size = m.file_size;
    d.target = m.conv_target;
    d.channel = m.channel_type;
    d.owner = st.session.user_id;
    return true;
}

fn current(d: Document&, st: const chat_state::KChatState&) -> bool {
    if d.mid.len == 0 || !st.session.active || st.session.user_id[..] != d.owner[..] ||
       st.active_ch_type != d.channel || st.active_target[..] != d.target[..] { return false; }
    if d.index < 0 || d.index >= st.messages.len || st.messages[d.index].msg_id[..] != d.mid[..] {
        d.index = -1;
        for i in st.messages.len {
            if st.messages[i].msg_id[..] == d.mid[..] { d.index = i; break; }
        }
    }
    if d.index < 0 { return false; }
    let m = st.messages[d.index];
    return available(st,m) && m.file_size == d.size && m.file_name[..] == d.name[..];
}

fn download(d: Document&, st: const chat_state::KChatState&, worker: async_net::Worker&) {
    if !current(d,st) || d.seq != 0 || d.path.len > 0 { return; }
    if async_net::request_att_download(worker,st.session.server_url[..],st.session.app_key[..],
        st.session.authorization[..],d.mid[..],d.name[..],d.size,false) { d.seq = worker.att_dl_seq; }
}

fn receive(d: Document&, st: const chat_state::KChatState&, r: const async_net::AttResp&) -> bool {
    if r.image || d.seq <= 0 || d.seq != r.seq { return false; }
    if accepts(d.seq,r.seq,d.mid[..] == r.mid[..] && d.name[..] == r.name[..],d.size,r.size,r.ok) &&
        r.out_path.len > 0 && current(d,st) && file_exists(r.out_path[..]) {
        d.path = r.out_path;
    } else if r.out_path.len > 0 { let _ = os::delete_file(r.out_path[..]); }
    d.seq = 0;
    return true;
}
