namespace mobile_drafts;

import std;
import src.application.chat_state;
import src.infrastructure.draft_writer;
import src.infrastructure.preferences;
import src.infrastructure.updater;

struct Store {
    observed: u8[..2048] = "",
    changed_at: i64 = 0,
    dirty: bool = false,
}

fn due(now: i64, changed_at: i64, dirty: bool, urgent: bool) -> bool
    requires valid_clock: now >= 0 && changed_at >= 0
    ensures immediate: !urgent || result
    ensures idle: dirty || urgent || !result
    ensures debounce: urgent || result == (dirty && now >= changed_at && now - changed_at >= 350)
{
    return urgent || (dirty && now >= changed_at && now - changed_at >= 350);
}

fn account_dir(base: const u8[:], session: const chat_state::Session&, out: u8[>..]&) {
    out.clear();
    if base.len == 0 || !session.active || session.user_id.len == 0 || session.server_url.len == 0 { return; }
    let identity = str(session.server_url.len, "/", session.server_url[..], session.org_id.len, "/",
                       session.org_id[..], session.app_key.len, "/", session.app_key[..], session.user_id[..]);
    var key: u8[>..] = [];
    updater::compute_sha256_hex(identity[..], key);
    out.append(str(base, "/accounts/", key[..]));
}

fn start(store: Store&, writer: draft_writer::Writer&, st: chat_state::KChatState&, base: const u8[:]) -> bool {
    if st.demo || writer.dir.len > 0 { return false; }
    var dir: u8[>..] = [];
    account_dir(base, st.session, dir);
    if dir.len == 0 { return false; }
    if !draft_writer::start(writer, dir[..]) {
        let _ = draft_writer::stop(writer);
        return false;
    }
    var saved = preferences::SavedDrafts { .. };
    if preferences::load_drafts(dir[..], saved) {
        chat_state::import_drafts(st, saved);
        st.outbox.clear();
        for item in saved.queued { st.outbox.push(item); }
    }
    st.drafts_dirty = false;
    st.outbox_dirty = false;
    return true;
}

fn pump(store: Store&, writer: draft_writer::Writer&, st: chat_state::KChatState&, now: i64, force: bool = false) -> bool {
    if writer.dir.len == 0 || st.demo || !st.session.active || writer.thread_id < 0 { return true; }
    if store.observed[..] != st.in_composer[..] {
        store.observed = st.in_composer;
        store.changed_at = now;
        store.dirty = true;
    }
    if due(now, store.changed_at, store.dirty, force || st.outbox_dirty || st.drafts_dirty) {
        var saved = preferences::SavedDrafts { .. };
        chat_state::export_drafts(st, saved);
        for item in st.outbox { saved.queued.push(item); }
        if !draft_writer::submit(writer, saved) { return false; }
        store.dirty = false;
        st.drafts_dirty = false;
        st.outbox_dirty = false;
    }
    return draft_writer::poll(writer);
}

fn close(store: Store&, writer: draft_writer::Writer&, st: chat_state::KChatState&, now: i64) -> bool {
    if writer.dir.len == 0 { return true; }
    let _ = pump(store, writer, st, now, true);
    let ok = draft_writer::stop(writer);
    if !ok {
        // A failed final flush must never be reused by another account.
        writer.dir.clear();
        writer.latest.clear();
        writer.pending = false;
        writer.retry_at_ms = 0;
    }
    store.observed.clear();
    store.dirty = false;
    store.changed_at = 0;
    return ok;
}
