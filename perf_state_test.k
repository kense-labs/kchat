// Offline regression and latency probe. Build with k build perf_state_test.k -O3.
// Input preparation and validation are outside the measured sections.
import std;
import time;
import src.application.chat_state;
import src.infrastructure.api_client;
import src.infrastructure.ws_client;
import src.domain.protocol;
import src.domain.link_preview;
import src.domain.voice;
import src.domain.translator;

fn measure_conversations() {
    var st = chat_state::KChatState { .. };
    var unordered: i64 = 0;
    var sorted: i64 = 0;
    for round in 12 {
        st.conversations.clear();
        for i in 1000 {
            let ts = (i * 89 + round) % 173;
            st.conversations.push(chat_state::ConversationItem {
                sort_time: ts, unread_count: i, is_top: i % 17 == 0, ..
            });
        }
        let start = time::monotonic_ns();
        chat_state::sort_conversations(st);
        let stop = time::monotonic_ns();
        unordered += stop - start;
        for i in 1..st.conversations.len {
            let a = st.conversations[i-1];
            let b = st.conversations[i];
            assert(a.is_top || !b.is_top);
            if a.is_top == b.is_top {
                assert(a.sort_time >= b.sort_time);
                if a.sort_time == b.sort_time { assert(a.unread_count < b.unread_count); }
            }
        }
        let ordered_start = time::monotonic_ns();
        for pass in 50 { chat_state::sort_conversations(st); }
        sorted += time::monotonic_ns() - ordered_start;
        assert(st.conversations.len == 1000 && st.conversations[0].is_top);
    }
    print("1000 conversations ns/sort mixed=", unordered / 12, " sorted=", sorted / 600, "\n");
}

fn measure_files() {
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.session.user_id = "owner";
    st.has_active_conv = true;
    st.active_target = "test";
    st.active_ch_type = 1;
    var elapsed: i64 = 0;
    for round in 5 {
        for i in 8 {
            st.attachment_name = "bytes.dat";
            st.attachment_bytes.resize(8388608, (i+1) as! u8);
            assert(chat_state::queue_attachment(st));
        }
        assert(st.draft_attachment_data.len == 67108864);
        let start = time::monotonic_ns();
        assert(chat_state::remove_draft_attachment(st, 0));
        elapsed += time::monotonic_ns() - start;
        assert(st.draft_attachments.len == 7);
        for j in 7 {
            let data = chat_state::draft_attachment_bytes(st, j);
            assert(data.len == 8388608 && data[0] == j+2 && data[8388607] == j+2);
        }
        st.attachment_name = "next.dat";
        st.attachment_bytes.resize(8388608, 42);
        assert(chat_state::queue_attachment(st));
        assert(st.draft_attachment_data.len <= 67108864);
        for j in 7 {
            let data = chat_state::draft_attachment_bytes(st, j);
            assert(data.len == 8388608 && data[0] == j+2 && data[8388607] == j+2);
        }
        assert(chat_state::draft_attachment_bytes(st, 7)[0] == 42);
        assert(chat_state::remove_draft_attachment(st, 3));
        assert(chat_state::draft_attachment_bytes(st, 3)[0] == 6);
        while st.draft_attachments.len > 0 {
            assert(chat_state::remove_draft_attachment(st, st.draft_attachments.len - 1));
        }
        assert(st.draft_attachment_data.len == 0);
    }
    print("64 MiB queue ns/remove head=", elapsed / 5, "\n");
}

fn check_overlapping_files() {
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.session.user_id = "owner";
    st.has_active_conv = true;
    st.active_target = "one";
    for i in 5 {
        st.attachment_name = "entry.dat";
        st.attachment_bytes.append(str("data", i));
        st.attachment_bytes.resize(1000*i + 5, (i+44) as! u8);
        st.attachment_thumb.append(str("thumb", i));
        assert(chat_state::queue_attachment(st));
    }
    assert(chat_state::remove_draft_attachment(st, 0));
    assert(chat_state::remove_draft_attachment(st, 1));
    assert(st.draft_attachment_data.len > chat_state::draft_bytes_used(st));
    chat_state::compact_draft_bytes(st);
    assert(st.draft_attachment_data.len == chat_state::draft_bytes_used(st));
    for j in 3 {
        let original = if j == 0 { 1 } else { j + 2 };
        let data = chat_state::draft_attachment_bytes(st, j);
        assert(data.len == 1000*original + 5 && data[..5] == str("data", original));
        for k in 5..data.len { assert(data[k] == original+44); }
        assert(chat_state::draft_attachment_thumbnail(st, j) == str("thumb", original));
    }
}

fn check_presence_batches() {
    var st = chat_state::KChatState { .. };
    var people: api_client::UserItem[>..] = [];
    var pending: api_client::UserItem[>..] = [];
    var payload: u8[>..] = [];
    assert(chat_state::presence_batch(people[..], 0, payload) == 0 && payload.len == 0);
    for i in 1001 {
        var person = api_client::UserItem { .. };
        chat_state::set128(person.user_id, str("person-", i));
        if i == 31 { person.user_id.resize(128, 'x'); }
        people.push(person);
    }
    var start: i64 = 0;
    var requests: i64 = 0;
    while start < people.len {
        let count = chat_state::presence_batch(people[..], start, payload);
        assert(count > 0 && count <= 32 && payload.len <= 32 * 131);
        var pos: i64 = 0;
        for i in count {
            var field: i32 = 0;
            var wire: i32 = 0;
            assert(protocol::read_tag(payload[..], pos, field, wire) && field == 1 && wire == protocol::WIRE_LEN);
            let id, ok = protocol::read_len_slice(payload[..], pos);
            assert(ok && id == people[start+i].user_id[..]);
        }
        assert(pos == payload.len);
        start += count;
        requests += 1;
    }
    assert(requests == 32 && start == people.len);
    assert(chat_state::presence_batch(people[..], start, payload) == 0 && payload.len == 0);
    chat_state::apply_contacts_lists(st, people[..], pending[..]);
    assert(st.online_sub_dirty);
    var ws = ws_client::WsClient { .. };
    chat_state::subscribe_presence(st, ws);
    assert(st.online_sub_dirty); // A failed send is still due on reconnect.
    st.online_sub_dirty = false;
    people[34].nickname = "changed";
    pending.push(people[34]);
    chat_state::apply_contacts_lists(st, people[..], pending[..]);
    assert(!st.online_sub_dirty && st.requests.len == 1 && st.friends[34].nickname[..] == "changed");
    people[34].user_id = "replacement";
    chat_state::apply_contacts_lists(st, people[..], pending[..]);
    assert(st.online_sub_dirty);
    print("presence IDs=", people.len, " requests=", requests, " metadata-only requests=0\n");
}

// An incoming message can reorder the list while the user edits the draft or
// waits for an asynchronous preview. Preserve these independent state fields.
fn check_composer_during_sort() {
    var st = chat_state::KChatState { .. };
    st.in_composer = "测试草稿";
    chat_state::set_voice_model(st, voice::model_index_by_id("whisper-base"));
    assert(chat_state::open_draft_translation(st));
    assert(st.draft_tr_target == translator::TARGET_EN);
    var key: u8[>..] = [];
    translator::format_draft_key(st.draft_tr_seq, key);
    var preview = link_preview::Preview { .. };
    preview.url = "https://example.test";
    let end = link_preview::utf8_safe_prefix(st.in_composer[..], 7);
    assert(end == translator::utf8_safe_cap(st.in_composer[..], 7));
    link_preview::cpy192(preview.title, st.in_composer[..end]);
    chat_state::upsert_link_preview(st, preview);
    st.conversations.push(chat_state::ConversationItem { sort_time: 5, .. });
    st.conversations.push(chat_state::ConversationItem { sort_time: 6, .. });
    chat_state::sort_conversations(st);
    assert(st.conversations[0].sort_time == 6 && st.in_composer[..] == "测试草稿");
    assert(st.voice_model_idx == voice::MODEL_BASE && st.link_previews[0].title[..] == "测试");
    assert(translator::parse_draft_seq(key[..]) == st.draft_tr_seq);
}

fn main() {
    measure_conversations();
    measure_files();
    check_overlapping_files();
    check_presence_batches();
    check_composer_during_sort();
}
