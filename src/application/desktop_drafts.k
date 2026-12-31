namespace desktop_drafts;

import std;
import os;
import src.application.chat_state;
import src.domain.message;
import src.infrastructure.draft_writer;
import src.infrastructure.preferences;

// The active conversation lives in the composer, apart from saved drafts.
fn has_composer_draft(text_bytes: i64, replying: bool, editing: bool) -> bool
    ensures text: text_bytes <= 0 || result
    ensures context: (!replying && !editing) || result
    ensures empty: text_bytes > 0 || replying || editing || !result
{
    return text_bytes > 0 || replying || editing;
}

fn count(st: const chat_state::KChatState&) -> i64 {
    return st.drafts.len + (if has_composer_draft(st.in_composer.len, st.has_reply, st.has_editing) { 1 } else { 0 });
}

// Preserve the independent send queue, pending file uploads, and saved emoji.
// Reset the active composer too, otherwise export_drafts would recreate it.
fn clear_text(st: chat_state::KChatState&) {
    st.drafts.clear();
    chat_state::restore_draft(st);
    st.mentions.clear();
    st.preedit.clear();
    st.preedit_start = 0;
    st.preedit_len = 0;
    chat_state::clear_draft_translation(st);
    st.recent_faces.clear();
    st.drafts_dirty = true;
}

fn may_open(active: bool, demo: bool, attached: bool, has_identity: bool) -> bool
    ensures authenticated: !result || (active && !demo && has_identity)
    ensures fresh_writer: !result || !attached
    ensures eligible: !active || demo || attached || !has_identity || result
{
    return active && !demo && !attached && has_identity;
}

fn open_account(st: chat_state::KChatState&, writer: draft_writer::Writer&, base: const u8[:]) -> bool {
    let folder = preferences::account_draft_dir(base,st.session.server_url[..],st.session.org_id[..],
        st.session.app_key[..],st.session.user_id[..]);
    if !may_open(st.session.active,st.demo,writer.dir.len > 0,folder.len > 0) { return false; }
    var saved = preferences::SavedDrafts { .. };
    let exists = file_exists(str(folder[..],"/drafts.json"));
    if exists && !preferences::load_drafts(folder[..],saved) { return false; }
    if !draft_writer::start(writer,folder[..]) {
        let _ = draft_writer::stop(writer);
        return false;
    }
    if exists {
        chat_state::import_drafts(st,saved);
        if st.has_active_conv && st.in_composer.len == 0 { chat_state::restore_draft(st); }
    } else if file_exists(str(base,"/drafts.json")) {
        chat_state::notify_toast(st,message::tr(st.zh,
            "Older drafts without an account remain in the original drafts.json.",
            "旧版草稿无法确认账号，已保留在原 drafts.json 文件中。"));
    }
    return true;
}

// Finish any in-flight write before switching account directories. The final
// empty snapshot belongs to the writer's old directory, even after logout
// has cleared the in-memory session and its account identifiers.
fn clear_on_logout(writer: draft_writer::Writer&) -> bool {
    if writer.dir.len == 0 { return true; }
    let empty = preferences::SavedDrafts { .. };
    let submitted = draft_writer::submit(writer,empty);
    let stopped = draft_writer::stop(writer);
    if !stopped {
        writer.dir.clear();
        writer.latest.clear();
        writer.pending = false;
        writer.retry_at_ms = 0;
    }
    return submitted && stopped;
}
