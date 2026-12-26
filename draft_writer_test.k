// k test --build --locked --offline --debug --timeout 30 draft_writer_test.k
import std;
import os;
import src.infrastructure.preferences;
import src.infrastructure.draft_writer;

fn wait_for_write(w: draft_writer::Writer&) -> bool {
    let deadline = clock_ns() + 5000000000;
    while w.busy || w.pending {
        assert(clock_ns() < deadline);
        if !draft_writer::poll(w) { return false; }
        sleep_ms(1);
    }
    return true;
}

fn sample_draft(sd: preferences::SavedDrafts&, text: const u8[:]) {
    var item = preferences::DraftEntry { target: "demo", channel: 2, .. };
    item.text.append(text);
    sd.drafts.clear();
    sd.drafts.push(item);
}

fn check_snapshot(dir: const u8[:]) {
    var w = draft_writer::Writer { .. };
    var src = preferences::SavedDrafts { .. };
    assert(!draft_writer::submit(w, src));
    assert(!draft_writer::start(w, "") && draft_writer::stop(w));
    assert(draft_writer::start(w, dir));
    assert(!draft_writer::start(w, dir));
    sample_draft(src, "语音 \"test\"\nline 2");
    src.recent_faces.push(5);
    src.saved_faces.push(12);
    let sync_dir = str(dir, "/sync");
    assert(preferences::save_drafts(sync_dir[..], src));
    assert(draft_writer::submit(w, src));
    assert(draft_writer::poll(w) && w.busy);
    sample_draft(src, "unsubmitted change");
    assert(wait_for_write(w));
    var want: u8[>..] = [];
    var got: u8[>..] = [];
    assert(read_file(str(sync_dir[..], "/drafts.json"), want));
    assert(read_file(str(dir, "/drafts.json"), got) && want[..] == got[..]);
    var disk = preferences::SavedDrafts { .. };
    assert(preferences::load_drafts(dir, disk));
    assert(disk.drafts.len == 1 && disk.drafts[0].text[..] == "语音 \"test\"\nline 2");
    assert(disk.drafts[0].target[..] == "demo" && disk.drafts[0].channel == 2);
    assert(disk.recent_faces.len == 1 && disk.recent_faces[0] == 5);
    assert(disk.saved_faces.len == 1 && disk.saved_faces[0] == 12);
    assert(draft_writer::submit(w, src) && draft_writer::poll(w) && w.busy);
    // Do not poll: even a completed ACK cannot clear subsequent submissions.
    for i in 200 {
        sample_draft(src, str("edit-", i));
        assert(draft_writer::submit(w, src));
    }
    assert(w.busy && w.pending && wait_for_write(w));
    assert(preferences::load_drafts(dir, disk));
    assert(disk.drafts.len == 1 && disk.drafts[0].text[..] == "edit-199");
    // Exit immediately while an older write and a logout are both pending.
    assert(draft_writer::submit(w, src) && draft_writer::poll(w));
    var logout = preferences::SavedDrafts { .. };
    assert(draft_writer::submit(w, logout));
    assert(draft_writer::stop(w) && draft_writer::stop(w));
    assert(preferences::load_drafts(dir, disk));
    assert(disk.drafts.len == 0 && disk.recent_faces.len == 0 && disk.saved_faces.len == 0);
    assert(draft_writer::start(w, dir));
    sample_draft(src, "new account");
    assert(draft_writer::submit(w, src) && draft_writer::poll(w));
    assert(draft_writer::stop(w));
    assert(preferences::load_drafts(dir, disk));
    assert(disk.drafts.len == 1 && disk.drafts[0].text[..] == "new account");
    // A transcription arriving after the last poll must still be flushed.
    assert(draft_writer::start(w, dir));
    sample_draft(src, "last frame");
    assert(draft_writer::submit(w, src) && draft_writer::stop(w));
    assert(preferences::load_drafts(dir, disk));
    assert(disk.drafts.len == 1 && disk.drafts[0].text[..] == "last frame");
}

fn check_retry(path: const u8[:]) {
    // A regular file where a directory is needed deterministically fails
    // even under privileged test runners. Never modify actual preferences.
    assert(write_file_atomic(path, "blocked"));
    var w = draft_writer::Writer { .. };
    var src = preferences::SavedDrafts { .. };
    var disk = preferences::SavedDrafts { .. };
    assert(draft_writer::start(w, path));
    sample_draft(src, "failed");
    assert(draft_writer::submit(w, src) && draft_writer::poll(w));
    assert(!wait_for_write(w) && w.pending && !w.busy);
    assert(w.retry_at_ms > 0 && draft_writer::poll(w) && !w.busy);
    sample_draft(src, "latest");
    assert(draft_writer::submit(w, src));
    assert(delete_file(path));
    assert(wait_for_write(w) && draft_writer::stop(w));
    assert(preferences::load_drafts(path, disk));
    assert(disk.drafts.len == 1 && disk.drafts[0].text[..] == "latest");
    assert(remove_dir_all(path) && write_file_atomic(path, "blocked again"));
    assert(draft_writer::start(w, path));
    assert(draft_writer::submit(w, src) && draft_writer::poll(w));
    assert(!draft_writer::stop(w) && w.pending);
    assert(delete_file(path) && draft_writer::stop(w));
    assert(preferences::load_drafts(path, disk));
    assert(disk.drafts.len == 1 && disk.drafts[0].text[..] == "latest");
}

fn main() {
    assert(draft_writer::keep_snapshot(true, true));
    assert(draft_writer::keep_snapshot(false, false));
    assert(draft_writer::keep_snapshot(true, false));
    assert(!draft_writer::keep_snapshot(false, true));
    assert(!draft_writer::ready(true, true, 20, 20));
    assert(!draft_writer::ready(true, false, 19, 20));
    assert(!draft_writer::ready(false, false, 21, 20));
    assert(draft_writer::ready(true, false, 20, 20));
    var root: u8[>..] = [];
    assert(os::create_temp_dir("kchat-draft-writer", root));
    defer { let _ = os::remove_dir_all(root[..]); };
    check_snapshot(str(root[..], "/snapshots"));
    check_retry(str(root[..], "/retry"));
    write_stdout("Draft writer snapshot, ordering, shutdown and retry checks passed\n");
}
