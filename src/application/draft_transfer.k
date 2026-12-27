// Desktop and mobile retain the same draft until its WebSocket publish is acknowledged.
namespace draft_transfer;
import std;
import src.application.chat_state;
import src.infrastructure.async_net;
import src.infrastructure.ws_client;

fn matches(pending: i64, reply: i64, upload: bool, progress: bool) -> bool
    ensures exact: result == (pending > 0 && pending == reply && (upload || progress))
{
    return pending > 0 && pending == reply && (upload || progress);
}

fn receive(st: chat_state::KChatState&, wsc: ws_client::WsClient&, aresp: const async_net::AttResp&) -> bool {
    if !matches(st.draft_upload_seq,aresp.seq,aresp.kind == async_net::RESP_ATT_UPLOAD,
                aresp.kind == async_net::RESP_ATT_PROGRESS) { return false; }
    if aresp.kind == async_net::RESP_ATT_PROGRESS {
        st.att_upload_pct = aresp.progress_pct;
        st.att_upload_sent = aresp.sent_bytes;
        if aresp.total_bytes > 0 { st.att_upload_total = aresp.total_bytes; }
        st.att_upload_bps = aresp.speed_bps;
    } else {
        let upload_idx = chat_state::draft_upload_index(st);
        st.draft_upload_seq = 0;
        if aresp.ok && upload_idx >= 0 && aresp.target[..] == st.att_upload_target[..] &&
           aresp.channel == st.att_upload_channel && aresp.name[..] == st.att_upload_name[..] &&
           aresp.size == st.draft_attachments[upload_idx].size && aresp.image == st.draft_attachments[upload_idx].image {
            let _ = chat_state::publish_draft_upload(st, wsc, aresp.file_ref[..], aresp.thumb_ref[..], aresp.thumb_w, aresp.thumb_h);
        } else {
            chat_state::fail_draft_upload(st);
        }
    }
    return true;
}

fn pump(st: chat_state::KChatState&, wsc: ws_client::WsClient&, net_worker: async_net::Worker&) -> bool {
    var changed = false;
    if chat_state::expire_draft_upload(st, ws_client::mono_ms()) { changed = true; }
    let upload_i = if !st.attachment_sending && !st.async_att_portrait_pending { chat_state::begin_draft_upload(st) } else { -1 };
    if upload_i >= 0 {
        if wsc.connected && async_net::request_att_upload(net_worker, st.session.server_url[..], st.session.app_key[..], st.session.authorization[..],
            st.att_upload_target[..], st.att_upload_channel, st.att_upload_name[..], st.draft_attachments[upload_i].image,
            chat_state::draft_attachment_bytes(st, upload_i), chat_state::draft_attachment_thumbnail(st, upload_i)) {
            st.draft_upload_seq = net_worker.att_up_seq;
        } else { chat_state::fail_draft_upload(st); }
        changed = true;
    }
    return changed;
}
