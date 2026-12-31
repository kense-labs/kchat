// KChat CLI integration against a disposable kact + kfik development stack.
// Use exactly the loopback gateway. This never loads the desktop profile.
import std;
import os;
import json;
import server.domain.eth_wallet;
import src.domain.json_codec;
import src.domain.social_commands;
import src.infrastructure.api_client;
import src.infrastructure.cli_profile;
import src.infrastructure.preferences;
import src.application.cli_runner;

const ORIGIN = "http://127.0.0.1:9000";
const OTHER_ORIGIN = "http://127.0.0.1:9001";

fn run(c: const cli_runner::Catalog&, dir: const u8[:], name: const u8[:], input: const u8[:],
       out: u8[>..]&, confirmed: bool = false, expected: i32 = 0,
       gateway: const u8[:] = ORIGIN, dry_run: bool = false) {
    assert(gateway == ORIGIN || (gateway == OTHER_ORIGIN && expected == 4));
    var index: i64 = -1;
    for i in c.ops.len {
        if c.ops[i].name[..] == name { index = i; break; }
    }
    assert(index >= 0);
    out.clear();
    let code = cli_runner::execute(c, index, input, dir, gateway, confirmed, dry_run, false, out);
    // Never log arbitrary error text, input, response, profile contents or keys.
    if code != expected { print("cli_live failed in ", name, ", exit ", code, "\n"); }
    assert(code == expected);
    assert(json_codec::body_bool(out[..], "ok", code != 0) == (code == 0));
    assert(find(out[..], "\"authorization\"") < 0 && find(out[..], "\"pollSecret\"") < 0 &&
           find(out[..], "\"kchat_token\"") < 0 && find(out[..], "\"app_secret\"") < 0);
    var stored = preferences::SavedSession { .. };
    if preferences::load_session(dir, stored) {
        assert(stored.server_url[..] == ORIGIN);
        assert(find(out[..], stored.authorization[..]) < 0 && find(out[..], stored.kchat_token[..]) < 0);
    }
}

// Extract the wallet prompt from the same page used by the desktop sign-in.
fn prompt(html: const u8[:], out: u8[>..]&) {
    let tag = "const MSG=";
    let pos = find(html, tag);
    assert(pos >= 0);
    let start = pos + tag.len;
    let end = find(html[start..], ";document.");
    assert(end > 0);
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, issue = json::parse(html[start..start + end], nodes, decoded);
    let msg, ok = json::as_string(root);
    assert(issue.len == 0 && ok && starts_with(msg, "KChat Wallet Sign-In\n"));
    out.append(msg);
}

fn login(c: const cli_runner::Catalog&, dir: const u8[:], session: preferences::SavedSession&) {
    var reply: u8[>..] = [];
    run(c, dir, "auth.login", "{}", reply, true);
    let queued = str(dir,"/outbox.json");
    let retired = str(dir,"/outbox-retired.json");
    let orphan = "{\"version\":1,\"items\":[{\"client_uid\":\"previous-login\",\"target_id\":\"old-peer\"}]}";
    assert(write_file(queued[..],orphan));
    var connect: u8[>..] = [];
    assert(json_codec::data_str(reply[..], "connectUrl", connect));
    let prefix = str(ORIGIN, "/kchat/v1/auth/wallet/connect?id=");
    assert(starts_with(connect[..], prefix[..]));
    let id = connect[prefix.len..];
    assert(social_commands::valid_id(id));
    var pending: u8[>..] = [];
    var secret: u8[>..] = [];
    assert(cli_profile::load_pending(dir, pending));
    assert(json_codec::body_str(pending[..], "pollSecret", secret) && secret.len > 0);
    assert(find(reply[..], secret[..]) < 0);
    run(c, dir, "auth.poll", "{}", reply, true);
    assert(find(reply[..], "\"status\":\"pending\"") >= 0);
    assert(!preferences::load_session(dir, session));
    assert(file_exists(queued[..]) && !file_exists(retired[..]));

    var key: u8[32] = [0; 32];
    var address: u8[>..] = [];
    assert(random_bytes(key[..]) && eth_wallet::address_from_privkey(key[..], address));
    let client = api_client::make_client(ORIGIN, "kchat", "");
    var html: u8[>..] = [];
    var err: u8[>..] = [];
    assert(api_client::do_http(client, "GET", connect[ORIGIN.len..], "", "", "", html, err));
    var msg: u8[>..] = [];
    prompt(html[..], msg);
    var signature: u8[>..] = [];
    assert(eth_wallet::sign_personal(key[..], msg[..], signature));
    var auth = api_client::AuthResult { .. };
    assert(api_client::wallet_verify(client, id, address[..], signature[..], auth, err));
    run(c, dir, "auth.poll", "{}", reply, true);
    assert(find(reply[..], "\"status\":\"authorized\"") >= 0 && find(reply[..], secret[..]) < 0);
    assert(!cli_profile::load_pending(dir, pending) && preferences::load_session(dir, session));
    var archived: u8[>..] = [];
    assert(!file_exists(queued[..]) && read_file(retired[..],archived) && archived[..] == orphan);
    assert(session.user_id[..] == auth.user_id[..] && social_commands::valid_id(session.user_id[..]));
    assert(session.wallet_address[..] == address[..] && session.authorization.len > 0 &&
           session.authorization[..] != auth.authorization[..]);
    // Never open any externally advertised WebSocket server from the login.
    assert(session.ws_host[..] == "127.0.0.1:9000" || session.ws_host[..] == "localhost:9000" || session.ws_host[..] == ORIGIN);
}

fn verify_download(c: const cli_runner::Catalog&, dir: const u8[:], mid: const u8[:], path: const u8[:], expected: const u8[:]) {
    var input: u8[>..] = [];
    input.push('{');
    json_codec::jb_str(input, "messageId", mid, false);
    json_codec::jb_i64(input, "size", expected.len, true);
    json_codec::jb_str(input, "output", path, true);
    input.push('}');
    var reply: u8[>..] = [];
    run(c, dir, "files.download", input[..], reply, true);
    var bytes: u8[>..] = [];
    assert(read_file(path, bytes) && bytes[..] == expected);
}

fn check_compose(c: const cli_runner::Catalog&, root: const u8[:], sender: const u8[:], recipient: const u8[:],
                 sender_id: const u8[:], recipient_id: const u8[:]) {
    let note = "KChat CLI document\n";
    let png = embed_file("assets/kchat-flat-128.png");
    let first = str(root, "/cli-note.txt");
    let second = str(root, "/cli-photo.png");
    assert(write_file(first[..], note) && !file_exists(second[..]));
    var input: u8[>..] = [];
    input.push('{');
    json_codec::jb_str(input, "target", recipient_id, false);
    json_codec::jb_str(input, "text", "CLI compose caption", true);
    input.append(",\"files\":[");
    json::format_string(input, first[..]);
    input.push(',');
    json::format_string(input, second[..]);
    input.append("]}");

    // A readable first file cannot be published before validating the second.
    let query = str("{\"target\":\"", sender_id, "\",\"limit\":100}");
    var before: u8[>..] = [];
    var reply: u8[>..] = [];
    run(c, recipient, "messages.history", query[..], before);
    run(c, sender, "messages.compose", input[..], reply, true, 5);
    run(c, recipient, "messages.history", query[..], reply);
    assert(reply[..] == before[..]);

    assert(write_file(second[..], png));
    var sent: u8[>..] = [];
    run(c, sender, "messages.compose", input[..], sent, true);
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let envelope, issue = json::parse(sent[..], nodes, decoded);
    assert(issue.len == 0);
    let receipts = json::member(json::member(envelope, "data"), "deliveries");
    guard receipts else { assert(false); return; }
    match receipts.val { Arr a => { assert(a.count == 3); }, _ => { assert(false); }, }
    run(c, recipient, "messages.history", query[..], reply);
    var previous: i64 = 0;
    var index: i64 = 0;
    var row = receipts.first;
    while row {
        let mid, ok = json::as_string(json::member(row, "messageId"));
        let seq = json_codec::j_i64(row, "sequence", 0);
        assert(ok && social_commands::valid_id(mid) && seq > previous && find(reply[..], mid) >= 0);
        var received: u8[>..] = [];
        run(c, recipient, "messages.get", str("{\"messageId\":\"", mid, "\"}"), received);
        assert(find(received[..], mid) >= 0);
        if index == 0 {
            assert(find(received[..], "\"type\":\"kchat:file\"") >= 0 && find(received[..], "cli-note.txt") >= 0);
            verify_download(c, recipient, mid, str(root, "/received-note.txt"), note);
        } else if index == 1 {
            assert(find(received[..], "\"type\":\"kchat:img\"") >= 0 && find(received[..], "cli-photo.png") >= 0);
            verify_download(c, recipient, mid, str(root, "/received-photo.png"), png);
        } else {
            assert(find(received[..], "\"type\":\"kchat:text\"") >= 0 && find(received[..], "CLI compose caption") >= 0);
        }
        previous = seq;
        index += 1;
        row .= row.next;
    }
    assert(index == 3);
    print("cli_live passed missing-file preflight, ordered compose, attachment and image round trips\n");
}

fn main() {
    var requested: u8[>..] = [];
    if env("KCHAT_SERVER_URL", requested) && requested.len > 0 &&
       requested[..] != ORIGIN && requested[..] != "http://localhost:9000" {
        print("cli_live requires a disposable local gateway on 127.0.0.1:9000\n");
        exit(2);
    }
    var root: u8[>..] = [];
    assert(os::create_temp_dir("kchat-cli-live-", root));
    defer { assert(os::remove_dir_all(root[..])); };
    let a = str(root[..], "/alice");
    let b = str(root[..], "/bob");
    var c = cli_runner::Catalog { .. };
    cli_runner::catalog(c);
    var reply: u8[>..] = [];
    run(c, a[..], "gateway.health", "{}", reply);
    assert(find(reply[..], "\"healthy\":true") >= 0);
    run(c, a[..], "gateway.resolve", "{}", reply);
    assert(find(reply[..], "\"appKey\":\"kchat\"") >= 0);
    var alice = preferences::SavedSession { .. };
    var bob = preferences::SavedSession { .. };
    login(c, a[..], alice);
    login(c, b[..], bob);
    let aid = alice.user_id[..];
    let bid = bob.user_id[..];
    assert(aid != bid && alice.authorization[..] != bob.authorization[..]);
    run(c, a[..], "users.get", "{}", reply, false, 4, OTHER_ORIGIN);
    assert(find(reply[..], "gateway_mismatch") >= 0);
    run(c, a[..], "users.update", "{\"nickname\":\"forbidden\"}", reply, false, 3);
    run(c, a[..], "users.update", "{\"nickname\":\"preview\"}", reply, false, 0, ORIGIN, true);
    assert(find(reply[..], "\"executed\":false") >= 0);
    run(c, a[..], "users.get", "{}", reply);
    assert(find(reply[..], aid) >= 0 && find(reply[..], "forbidden") < 0 && find(reply[..], "preview") < 0);
    run(c, a[..], "users.update", "{\"nickname\":\"CLI Alice\"}", reply, true);
    run(c, b[..], "users.get", str("{\"userId\":\"", aid, "\"}"), reply);
    assert(find(reply[..], "CLI Alice") >= 0);
    run(c, a[..], "users.search", str("{\"keyword\":\"", bob.wallet_address[..], "\"}"), reply);
    assert(find(reply[..], bid) >= 0);
    run(c, a[..], "settings.set", "{\"settings\":{\"notifyDnd\":true,\"themeMode\":2}}", reply, true);
    run(c, a[..], "settings.get", "{}", reply);
    assert(find(reply[..], "\"notify_dnd\":true") >= 0);
    run(c, b[..], "settings.get", "{}", reply);
    assert(find(reply[..], "\"notify_dnd\":true") < 0);
    print("cli_live passed wallet login, profile isolation, write guards and settings\n");

    run(c, a[..], "contacts.apply", str("{\"userId\":\"", bid, "\",\"greeting\":\"CLI friend\"}"), reply, true);
    run(c, b[..], "contacts.requests", "{}", reply);
    assert(find(reply[..], aid) >= 0 && find(reply[..], "CLI friend") >= 0);
    run(c, b[..], "contacts.confirm", str("{\"userId\":\"", aid, "\",\"agree\":true}"), reply, true);
    run(c, a[..], "contacts.set-name", str("{\"userId\":\"", bid, "\",\"displayName\":\"CLI Bob\"}"), reply, true);
    run(c, a[..], "contacts.list", "{}", reply);
    assert(find(reply[..], bid) >= 0 && find(reply[..], "CLI Bob") >= 0);
    run(c, a[..], "groups.create", str("{\"groupName\":\"CLI group\",\"memberIds\":[\"", bid, "\"]}"), reply, true);
    var gid: u8[>..] = [];
    assert(json_codec::data_str(reply[..], "group_id", gid) && social_commands::valid_id(gid[..]));
    let group = str("{\"groupId\":\"", gid[..], "\"}");
    run(c, b[..], "groups.members", group[..], reply);
    assert(find(reply[..], aid) >= 0 && find(reply[..], bid) >= 0);
    run(c, a[..], "groups.set-announcement", str("{\"groupId\":\"", gid[..], "\",\"content\":\"CLI notice\"}"), reply, true);
    run(c, b[..], "groups.settings", group[..], reply);
    assert(find(reply[..], "CLI notice") >= 0);
    run(c, a[..], "groups.set-admin", str("{\"groupId\":\"", gid[..], "\",\"userId\":\"", bid, "\",\"add\":true}"), reply, true);
    run(c, b[..], "groups.get", group[..], reply);
    assert(json_codec::data_i64(reply[..], "my_role", -1) == 1);
    print("cli_live passed mutual contacts and group management\n");

    run(c, a[..], "messages.send", str("{\"target\":\"", bid, "\",\"text\":\"CLI direct message\"}"), reply, true);
    var mid: u8[>..] = [];
    assert(json_codec::data_str(reply[..], "messageId", mid) && social_commands::valid_id(mid[..]));
    run(c, b[..], "messages.history", str("{\"target\":\"", aid, "\",\"limit\":10}"), reply);
    assert(find(reply[..], mid[..]) >= 0 && find(reply[..], "CLI direct message") >= 0);
    run(c, b[..], "messages.send", str("{\"target\":\"", gid[..], "\",\"channel\":2,\"text\":\"CLI group message\"}"), reply, true);
    var group_mid: u8[>..] = [];
    assert(json_codec::data_str(reply[..], "messageId", group_mid) && group_mid.len > 0);
    run(c, a[..], "messages.history", str("{\"target\":\"", gid[..], "\",\"channel\":2}"), reply);
    assert(find(reply[..], group_mid[..]) >= 0 && find(reply[..], "CLI group message") >= 0);
    run(c, a[..], "messages.merge-forward", str("{\"targetId\":\"", bid, "\",\"channelType\":1,\"msgIds\":[\"", mid[..], "\"]}"), reply, true);
    var merged: u8[>..] = [];
    assert(json_codec::data_str(reply[..], "msg_id", merged) && social_commands::valid_id(merged[..]));
    run(c, b[..], "messages.merged", str("{\"messageId\":\"", merged[..], "\"}"), reply);
    assert(find(reply[..], mid[..]) >= 0 && find(reply[..], "CLI direct message") >= 0);
    print("cli_live passed WebSocket sends, direct and group history, merged forwarding\n");

    check_compose(c, root[..], a[..], b[..], aid, bid);

    run(c, a[..], "groups.dissolve", group[..], reply, true);
    run(c, a[..], "contacts.delete", str("{\"userId\":\"", bid, "\"}"), reply, true);
    run(c, a[..], "sessions.list", "{}", reply);
    assert(find(reply[..], "\"is_current\":true") >= 0);
    let queued = str(a[..],"/outbox.json");
    let owned = "{\"version\":1,\"items\":[{\"client_uid\":\"same-login\",\"target_id\":\"peer\"}]}";
    assert(write_file(queued[..],owned));
    run(c, a[..], "auth.refresh", "{}", reply, true);
    var retained: u8[>..] = [];
    assert(read_file(queued[..],retained) && retained[..] == owned);
    var refreshed = preferences::SavedSession { .. };
    assert(preferences::load_session(a[..], refreshed) && refreshed.user_id[..] == aid);
    assert(refreshed.authorization[..] != alice.authorization[..] && refreshed.kchat_token[..] != alice.kchat_token[..]);
    var err: u8[>..] = [];
    var data: u8[>..] = [];
    let stale = api_client::make_client(ORIGIN, "kchat", alice.authorization[..]);
    assert(!api_client::get_envelope(stale, "/kchat/v1/users/info", data, err));
    run(c, a[..], "users.get", "{}", reply);
    assert(find(reply[..], aid) >= 0);
    run(c, a[..], "auth.logout", "{}", reply, true);
    assert(!file_exists(queued[..]));
    let retired = api_client::make_client(ORIGIN, "kchat", refreshed.authorization[..]);
    assert(!api_client::get_envelope(retired, "/kchat/v1/users/info", data, err));
    assert(!preferences::load_session(a[..], refreshed));
    run(c, a[..], "users.get", "{}", reply, false, 4);
    assert(find(reply[..], "sign_in_required") >= 0);
    run(c, b[..], "users.get", "{}", reply);
    assert(find(reply[..], bid) >= 0);
    run(c, b[..], "auth.logout", "{}", reply, true);
    assert(!preferences::load_session(b[..], refreshed));
    print("cli_live passed token rotation, revocation and independent logout\n");

    // Read-only admin check requires explicit opt-in and a local admin token.
    var opt_in: u8[>..] = [];
    if env("KCHAT_CLI_LIVE_ADMIN", opt_in) && opt_in[..] == "1" {
        run(c, a[..], "admin.get-app", "{\"appKey\":\"kchat\"}", reply);
        assert(find(reply[..], "\"app_key\":\"kchat\"") >= 0);
        print("cli_live passed local admin read and secret redaction\n");
    }
    print("cli_live: passed\n");
}
