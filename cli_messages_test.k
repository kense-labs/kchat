import std;
import json;
import src.application.cli_messages;
import src.application.cli_runner;
import src.domain.cli_contract;
import src.domain.message_commands;
import src.domain.protocol;
import src.domain.message;
import src.infrastructure.preferences;

fn main() {
    var ops: cli_contract::Operation[>..] = [];
    message_commands::register(ops);
    assert(ops.len >= 40);
    for op in ops {
        assert(op.authenticated);
        if op.name[..] == "messages.send" || op.name[..] == "messages.mark-read" || op.name[..] == "conversations.clear-history" {
            assert(op.writes && !cli_contract::allowed(op.writes, false, false));
        }
    }
    assert(message_commands::valid_channel(1) && message_commands::valid_channel(2));
    assert(!message_commands::valid_channel(0) && !message_commands::valid_channel(4294967297));
    assert(message_commands::valid_page(100, 1, 0) && message_commands::valid_page(1, 0, 1));
    assert(!message_commands::valid_page(101, 0, 0) && !message_commands::valid_page(1, 1, 1));
    assert(!message_commands::valid_text_size(2049, 2050) && !message_commands::valid_text_size(2048, 4097));
    var err: u8[>..] = [];
    var data: u8[>..] = [];
    var nodes: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, perr = json::parse("{\"beforeSeq\":17,\"limit\":3}", nodes, dec);
    assert(perr.len == 0 && root);
    assert(cli_messages::encode_query("messages.history", root, "peer", 1, "", data, err) == "qry_hismsgs");
    var expected: u8[>..] = [];
    protocol::enc_qry_hismsgs("peer", 1, 0, 3, expected, 17);
    assert(data[..] == expected[..]);
    var saved = preferences::SavedSession { .. };
    var out: u8[>..] = [];
    assert(!cli_messages::execute("messages.send", "{\"target\":\"peer\",\"text\":\"hello\"}", saved, out, err));
    assert(out.len == 0 && find(err[..], "session") >= 0);
    assert(!cli_messages::execute("messages.history", "{\"target\":\"peer\",\"channel\":3}", saved, out, err));
    assert(out.len == 0 && find(err[..], "channel") >= 0);
    var catalog = cli_runner::Catalog { .. };
    cli_runner::catalog(catalog);
    var seen: i64 = 0;
    for i in catalog.gateway_end..catalog.messages_end {
        let name = catalog.ops[i].name[..];
        if name == "messages.compose" {
            let batch = "{\"target\":\"peer\",\"files\":[\"a.png\",\"b.txt\"],\"text\":\"Hello\"}";
            assert(cli_runner::execute(catalog,i,batch,"","",false,false,false,out) == 3);
            assert(cli_runner::execute(catalog,i,batch,"","",true,true,false,out) == 0);
            assert(find(out[..],"\"executed\":false") >= 0);
            seen += 1;
        }
    }
    assert(seen == 1);
    out.clear();
    assert(!cli_messages::matches_ack(5, 6, true) && !cli_messages::matches_ack(5, 5, false));
    var body: u8[>..] = [];
    message::build_text_payload("hello \"chat\"\n新", false, "", "", false, body);
    var dm = protocol::DownMsgPb { msg_id: "test", sender_id: "peer", .. };
    dm.msg_type.append(message::MSG_TEXT);
    dm.msg_content.append(body[..]);
    cli_messages::render_message(dm, "me", out);
    var got: u8[>..] = [];
    assert(json_codec::body_str(out[..], "text", got) && got[..] == "hello \"chat\"\n新");
    print("cli_messages_test: passed\n");
}
