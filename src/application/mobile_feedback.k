namespace mobile_feedback;
import std;
import src.application.chat_state;
import src.infrastructure.async_net;

struct Form {
    draft: u8[..2048] = "",
    owner: u8[..128] = "",
    server: u8[..512] = "",
    app: u8[..128] = "",
    seq: i64 = 0,
    failed: bool = false,
    sent: bool = false,
    overflow: bool = false,
    follow: bool = false,
}

fn fits(used: i64, extra: i64) -> bool
    ensures exact: result == (used >= 0 && used <= 2000 && extra > 0 && extra <= 2000 - used)
{
    return used >= 0 && used <= 2000 && extra > 0 && extra <= 2000 - used;
}

fn can_submit(bytes: i64, seq: i64, active: bool, demo: bool, overflow: bool) -> bool
    ensures exact: result == (bytes > 0 && bytes <= 2000 && seq == 0 && active && !demo && !overflow)
{
    return bytes > 0 && bytes <= 2000 && seq == 0 && active && !demo && !overflow;
}

fn accepts(seq: i64, reply: i64, same: bool) -> bool
    ensures exact: result == (seq > 0 && reply == seq && same)
{
    return seq > 0 && reply == seq && same;
}

fn current(f: const Form&, st: const chat_state::KChatState&) -> bool {
    return st.session.active && f.owner.len > 0 && f.owner[..] == st.session.user_id[..] &&
        f.app[..] == st.session.app_key[..] && f.server[..] == st.session.server_url[..];
}

fn open_form(f: Form&, st: const chat_state::KChatState&) {
    if !current(f,st) {
        f = Form { owner: st.session.user_id, server: st.session.server_url, app: st.session.app_key, .. };
    }
    f.sent = false;
}

fn insert(f: Form&, txt: const u8[:]) {
    if f.seq != 0 || txt.len == 0 { return; }
    f.overflow = !fits(f.draft.len,txt.len);
    if !f.overflow { f.draft.append(txt); f.failed = false; f.sent = false; }
}

fn submit(f: Form&, st: const chat_state::KChatState&, w: async_net::Worker&) {
    let value = trim(f.draft[..]);
    if !can_submit(value.len,f.seq,current(f,st),st.demo,f.overflow) { return; }
    f.failed = !async_net::request_feedback(w,f.server[..],f.app[..],st.session.authorization[..],f.owner[..],value);
    if !f.failed { f.seq = w.feedback_seq; }
}

fn receive(f: Form&, st: const chat_state::KChatState&, r: const async_net::NetResp&) {
    if !accepts(f.seq,r.seq,r.kind == async_net::RESP_FEEDBACK && current(f,st) &&
        r.arg1[..] == f.owner[..] && r.server_url[..] == f.server[..]) { return; }
    f.seq = 0;
    f.failed = !r.ok;
    f.sent = r.ok;
    if r.ok { f.draft.clear(); }
}
