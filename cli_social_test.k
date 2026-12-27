import std;
import json;
import src.application.cli_social;
import src.domain.cli_contract;
import src.domain.social_commands;
import src.infrastructure.preferences;
import src.infrastructure.http_bridge;

fn check(name: const u8[:], input: const u8[:], route: const u8[:], payload: const u8[:]) {
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, issue = json::parse(input, nodes, decoded);
    assert(issue.len == 0 && root);
    var path: u8[>..] = [];
    var body: u8[>..] = [];
    let ok = cli_social::build_request(name, root, path, body);
    if route.len == 0 { assert(!ok); return; }
    assert(ok && path[..] == route && body[..] == payload);
}

fn main() {
    var ops: cli_contract::Operation[>..] = [];
    social_commands::register(ops);
    assert(ops.len == 39);
    for op in ops {
        assert(op.authenticated);
        if op.name[..] == "sessions.revoke-others" || op.name[..] == "messages.merge-forward" || op.name[..] == "groups.dissolve" {
            assert(op.writes && !cli_contract::allowed(op.writes, false, false));
        }
    }
    assert(social_commands::valid_merge(1, 1) && social_commands::valid_merge(2, 50));
    assert(!social_commands::valid_merge(3, 1) && !social_commands::valid_merge(1, 51));
    assert(social_commands::valid_members(0, true) && social_commands::valid_members(200, false));
    assert(!social_commands::valid_members(0, false) && !social_commands::valid_members(201, true));
    assert(!social_commands::valid_duration(false, 1) && !social_commands::valid_duration(true, -1));
    assert(!social_commands::valid_duration(true, 4611686018427388));
    check("contacts.list", "{}", "/kchat/v1/friends/list", "");
    check("groups.members", "{\"groupId\":\"g\",\"keyword\":\"a&b\"}", "/kchat/v1/groups/members/list?group_id=g&keyword=a%26b", "");
    check("contacts.confirm", "{\"userId\":\"u\",\"agree\":false}", "/kchat/v1/friends/confirm", "{\"sponsor_id\":\"u\",\"is_agree\":false}");
    check("settings.set", "{\"settings\":{\"notifyDnd\":true,\"themeMode\":2}}", "/kchat/v1/users/settings/set", "{\"notify_dnd\":true,\"theme_mode\":2}");
    check("sessions.revoke-others", "{}", "/kchat/v1/auth/sessions/revoke", "{\"others_only\":true}");
    check("messages.merge-forward", "{\"targetId\":\"t\",\"channelType\":2,\"msgIds\":[\"a\",\"b\"]}", "/kchat/v1/messages/merge_forward", "{\"target_id\":\"t\",\"channel_type\":2,\"msg_ids\":[\"a\",\"b\"]}");
    check("settings.set", "{\"settings\":{\"notifyDnd\":true,\"notifyDnd\":false}}", "", "");
    check("settings.set", "{\"settings\":{\"secret\":\"key\"}}", "", "");
    check("users.online", "{\"userIds\":[1]}", "", "");
    check("users.get", "{\"userId\":\"&user_id=u\"}", "", "");
    check("users.update", "{\"avatar\":\"http://example.org/p.png\"}", "", "");
    check("groups.invite", "{\"groupId\":\"g\",\"memberIds\":[]}", "", "");
    check("unknown.proxy", "{}", "", "");
    let session = preferences::SavedSession { .. };
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    assert(!cli_social::execute("users.get", "{}", session, out, err));
    assert(out.len == 0 && err.len > 0);
    assert(cli_social::fits_url(512, 1536) && !cli_social::fits_url(513, 1) && !cli_social::fits_url(512, 1537));
    let current = preferences::SavedSession {
        server_url: "https://chat.invalid", app_key: "app", authorization: "private-value", kchat_token: "ws-private", ..
    };
    http_bridge::test_net_reset();
    http_bridge::test_net_route("GET", "/kchat/v1/users/info", 200, "application/json",
        "{\"code\":0,\"data\":{\"user_id\":\"u\",\"authorization\":\"private-value\"}}");
    http_bridge::test_net_route("POST", "/kchat/v1/friends/cancel", 200, "application/json",
        "{\"code\":0,\"data\":null}");
    http_bridge::test_net_route("GET", "/kchat/v1/friends/list", 200, "application/json",
        "{\"code\":11005,\"msg\":\"private-value\"}");
    http_bridge::test_net_route("GET", "/kchat/v1/auth/sessions", 200, "application/json",
        "{\"code\":0,\"data\":{\"label\":\"ws-private\"}}");
    http_bridge::test_net_enable(true);
    defer { http_bridge::test_net_reset(); };
    assert(cli_social::execute("users.get", "{}", current, out, err));
    assert(out[..] == "{\"user_id\":\"u\"}");
    assert(cli_social::execute("contacts.cancel", "{\"userId\":\"u\"}", current, out, err));
    assert(out[..] == "null");
    assert(!cli_social::execute("contacts.list", "{}", current, out, err));
    assert(out.len == 0 && find(err[..], "11005") >= 0 && find(err[..], "private-value") < 0);
    assert(!cli_social::execute("sessions.list", "{}", current, out, err));
    assert(out.len == 0 && find(err[..], "ws-private") < 0);
    assert(!cli_social::execute("unknown.proxy", "{}", current, out, err));
    assert(http_bridge::test_net_hits() == 4);
    print("cli_social_test: passed\n");
}
