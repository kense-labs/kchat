// Offline regression and latency probe. Reproduce the UI CI compiler flags with
// k build --locked --offline --debug -O2 --cc "$PWD/scripts/ci/ui-test-cc.sh" perf_state_test.k -o build/state_latency
// Input preparation and validation are outside the measured sections.
import std;
import time;
import tests.application.latency;
import src.application.chat_state;
import src.infrastructure.api_client;
import src.infrastructure.ws_client;
import src.domain.protocol;
import src.domain.link_preview;
import src.domain.voice;
import src.domain.translator;

fn check_percentiles() {
    let sizes: i64[5] = [20,39,40,41,600];
    let expected: i64[5] = [19,38,38,39,570];
    for i in sizes.len {
        var decreasing: i64[>..] = [];
        for j in sizes[i] { decreasing.push(sizes[i]-j); }
        assert(latency::p95_ns(decreasing) == expected[i]);
    }
}

fn check_sort_parity() {
    var st = chat_state::KChatState { .. };
    var expected: chat_state::ConversationItem[>..] = [];
    for size in [0,1,2,3,7,16,17,32,63,127,512,1000] {
        for pattern in 4 {
            st.conversations.clear();
            expected.clear();
            for i in size {
                let ts = if pattern == 0 { i } else if pattern == 1 { -i } else if pattern == 2 { 0 } else { (i*131 + 99) % 41 };
                var c = chat_state::ConversationItem {
                    sort_time: ts, read_seq: i*9, is_top: pattern == 3 && i%11 == 0, mentioned: i%3 == 0, ..
                };
                chat_state::set128(c.target_id,str("id-",i));
                chat_state::set256(c.preview,str("聊天内容 ",i));
                st.conversations.push(c);
                expected.push(c);
            }
            stable_sort(expected[..]) { a,b =>
                chat_state::conversation_before(a.is_top,a.sort_time,b.is_top,b.sort_time)
            };
            chat_state::sort_conversations(st);
            assert(st.conversations.len == size);
            for i in size {
                let a = st.conversations[i];
                let b = expected[i];
                assert(a.target_id[..] == b.target_id[..] && a.preview[..] == b.preview[..]);
                assert(a.mentioned == b.mentioned && a.read_seq == b.read_seq && a.sort_time == b.sort_time && a.is_top == b.is_top);
            }
        }
    }
}

fn check_search_parity() {
    var a: u8[1] = [0];
    var b: u8[1] = [0];
    for i in 256 {
        for j in 256 {
            a[0] = i as! u8;
            b[0] = j as! u8;
            let matched = chat_state::matches_ci(a[..],b[..]);
            to_lower(a[..]); to_lower(b[..]);
            assert(matched == (a[0] == b[0]));
        }
    }
    var long_term: u8[>..] = [];
    long_term.resize(129,65);
    long_term.append("aB");
    let long_value = str("中文",long_term[..],"cd");
    let values: const u8[:][6] = ["","AaAAAab","编号aB😀A","Ä中[Z]","t\0c",long_value[..]];
    let queries: const u8[:][10] = ["","aAab","编号AB","😀a","ä中","[z]","\0C","ABcd","bcde",long_term[..]];
    for value in values {
        for query in queries {
            var full: u8[>..] = []; full.append(value); to_lower(full[..]);
            var term: u8[>..] = []; term.append(query); to_lower(term[..]);
            assert(chat_state::matches_ci(value,query) == (query.len == 0 || find(full[..],term[..]) >= 0));
        }
    }
}

fn measure_conversations() {
    var st = chat_state::KChatState { .. };
    var unordered: i64 = 0;
    var sorted: i64 = 0;
    var mixed_samples: i64[>..] = [];
    var sorted_samples: i64[>..] = [];
    for round in 41 {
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
        if round != 0 {
            unordered += stop - start;
            mixed_samples.push(stop - start);
        }
        for i in 1..st.conversations.len {
            let a = st.conversations[i-1];
            let b = st.conversations[i];
            assert(a.is_top || !b.is_top);
            if a.is_top == b.is_top {
                assert(a.sort_time >= b.sort_time);
                if a.sort_time == b.sort_time { assert(a.unread_count < b.unread_count); }
            }
        }
        for pass in 15 {
            let ordered_start = time::monotonic_ns();
            chat_state::sort_conversations(st);
            let elapsed = time::monotonic_ns() - ordered_start;
            if round != 0 { sorted += elapsed; sorted_samples.push(elapsed); }
        }
        assert(st.conversations.len == 1000 && st.conversations[0].is_top);
    }
    print("1000 conversations ns/sort mixed=",unordered / mixed_samples.len,
        " sorted=",sorted / sorted_samples.len," p95_mixed=",latency::p95_ns(mixed_samples),
        " p95_sorted=",latency::p95_ns(sorted_samples)," samples=",mixed_samples.len,"/",sorted_samples.len,"\n");
}

fn measure_local_search() {
    var st = chat_state::KChatState { .. };
    st.session.active = true;
    st.has_active_conv = true;
    st.active_target = "room";
    st.active_ch_type = 2;
    for i in 1000 {
        var m = chat_state::ChatMessage { .. };
        chat_state::set128(m.msg_id,str("message-",i));
        m.channel_type = 2;
        m.conv_target = st.active_target;
        m.sender_name = "sender";
        m.msg_type = "kchat:text";
        m.text.append("聊天记录中的普通内容。Status update and summary. ");
        if i % 5 == 0 { m.text.append("Project 进度"); }
        if i % 7 == 0 { m.text.append(" https://example.test/article"); }
        if i % 2 == 0 { m.text.append("A longer paragraph about today's tasks, timing and remaining issues in the current conversation."); }
        st.messages.push(m);
    }
    let queries: const u8[:][4] = ["PROJECT","进度","absent",""];
    let counts: i64[4] = [200,200,0,143];
    for kind in 4 {
        st.find_tab = if kind == 3 { 3 } else { 0 };
        var samples: i64[>..] = [];
        var total: i64 = 0;
        for run in 41 {
            var found: i64 = 0;
            let start = time::monotonic_ns();
            for i in st.messages.len {
                if chat_state::history_match(st,st.messages[i],queries[kind]) { found += 1; }
            }
            let elapsed = time::monotonic_ns() - start;
            assert(found == counts[kind]);
            if run != 0 { samples.push(elapsed); total += elapsed; }
        }
        print("1000 messages local search query=",if kind == 3 { "links" } else { queries[kind] },
              " matches=",counts[kind]," mean_ns=",total/samples.len," p95_ns=",latency::p95_ns(samples),
              " samples=",samples.len,"\n");
    }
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
    chat_state::set_voice_engine(st, voice::ENGINE_SYSTEM);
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
    assert(st.voice_engine == voice::ENGINE_SYSTEM && st.link_previews[0].title[..] == "测试");
    assert(translator::parse_draft_seq(key[..]) == st.draft_tr_seq);
}

fn main() {
    check_percentiles();
    check_sort_parity();
    check_search_parity();
    measure_conversations();
    measure_local_search();
    measure_files();
    check_overlapping_files();
    check_presence_batches();
    check_composer_during_sort();
}
