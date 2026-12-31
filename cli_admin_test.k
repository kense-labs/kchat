import std;
import json;
import src.application.cli_admin;
import src.domain.cli_contract;
import src.domain.admin_commands;
import src.infrastructure.preferences;
import src.infrastructure.cli_admin_env;

fn check(name: const u8[:], input: const u8[:], route: const u8[:], payload: const u8[:]) {
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, issue = json::parse(input, nodes, decoded);
    assert(issue.len == 0 && root);
    var path: u8[>..] = [];
    var body: u8[>..] = [];
    var err: u8[>..] = [];
    let ok = cli_admin::build_request(name, root, path, body, err);
    if route.len == 0 { assert(!ok); return; }
    assert(ok && path[..] == route && body[..] == payload);
}

fn main() {
    var ops: cli_contract::Operation[>..] = [];
    admin_commands::register(ops);
    assert(ops.len == 39);
    for op in ops {
        assert(!op.authenticated && starts_with(op.name[..], "admin."));
        assert(find(op.schema[..], "token") < 0 && find(op.schema[..], "password") < 0);
        if op.name[..] == "admin.delete-account" || op.name[..] == "admin.set-webhook" || op.name[..] == "admin.create-app" {
            assert(op.writes && !cli_contract::allowed(op.writes, false, false));
        }
    }
    assert(cli_admin_env::valid_password_lengths(false, 0, 512));
    assert(!cli_admin_env::valid_password_lengths(false, 1, 512));
    assert(!cli_admin_env::valid_password_lengths(true, 0, 16));
    assert(cli_admin_env::valid_password_lengths(true, 8, 16));
    let origin = "https://chat.example.org";
    let token = "abc.def.ghi";
    assert(cli_admin::bound(origin, origin, token));
    assert(cli_admin::bound("http://127.0.0.1:9000", "http://127.0.0.1:9000", token));
    assert(!cli_admin::bound("https://attacker.example.org", origin, token));
    assert(!cli_admin::bound("http://chat.example.org", "http://chat.example.org", token));
    assert(!cli_admin::bound(origin, origin, "a.b.c\r\nHeader: value"));
    assert(!cli_admin::valid_url("https://valid.example@attacker.example", true));
    assert(!cli_admin::valid_url("https://chat.example.org/path", true));
    assert(!cli_admin::valid_url("http://localhost.attacker.example", true));
    assert(!admin_commands::valid_role(2) && admin_commands::valid_role(1));
    assert(!admin_commands::valid_type(4294967296));
    assert(!admin_commands::valid_rule(0, false) && !admin_commands::valid_rule(2, true));
    check("admin.address", "{}", "/admin/api/common/address", "");
    check("admin.list-apps", "{\"limit\":1,\"offset\":\"43\"}", "/admin/api/apps/list?limit=1&offset=43", "");
    check("admin.list-users", "{\"appKey\":\"app\",\"limit\":20}", "/admin/api/apps/users/list?app_key=app&limit=20", "");
    check("admin.list-words", "{\"appKey\":\"app\",\"offset\":\"0\"}", "", "");
    check("admin.list-accounts", "{\"limit\":201}", "", "");
    check("admin.list-apps", "{}", "/admin/api/apps/list", "");
    check("admin.list-users", "{\"appKey\":\"app\",\"userId\":\"u\"}", "/admin/api/apps/users/list?app_key=app&user_id=u", "");
    check("admin.get-app", "{\"appKey\":\"a&other=key\"}", "", "");
    check("admin.list-history", "{\"appKey\":\"app\",\"targetId\":\"t\",\"fromId\":\"u\",\"channelType\":1}", "/admin/api/apps/historymsgs/list?app_key=app&from_id=u&target_id=t&channel_type=1", "");
    check("admin.ban-user", "{\"appKey\":\"app\",\"userId\":\"u\"}", "/admin/api/apps/users/ban", "{\"app_key\":\"app\",\"items\":[{\"user_id\":\"u\"}]}");
    check("admin.delete-account", "{\"account\":\"admin\"}", "", "");
    check("admin.delete-message", "{\"appKey\":\"app\",\"msgId\":\"m\"}", "/admin/api/apps/historymsgs/del", "{\"app_key\":\"app\",\"msgs\":[{\"msg_id\":\"m\"}]}");
    check("admin.set-config", "{\"appKey\":\"app\",\"configs\":{\"mode\":1,\"enabled\":true}}", "/admin/api/apps/configs/set", "{\"app_key\":\"app\",\"configs\":{\"mode\":1,\"enabled\":true}}");
    check("admin.set-config", "{\"appKey\":\"app\",\"configs\":{\"token\":1}}", "", "");
    check("admin.add-interceptor", "{\"appKey\":\"app\",\"name\":\"rule\"}", "", "");
    check("admin.stats", "{\"appKey\":\"app\",\"kind\":\"../../login\"}", "", "");
    check("admin.imapiagent", "{\"appKey\":\"app\",\"path\":\"/login\"}", "", "");
    var out: u8[>..] = [];
    assert(cli_admin::public_result("admin.get-app", "{\"code\":0,\"data\":{\"app_key\":\"app\",\"app_secret\":\"unavailable\",\"details\":{\"token\":\"private\"}}}", out));
    assert(out[..] == "{\"app_key\":\"app\",\"details\":{}}");
    out.clear();
    assert(cli_admin::public_result("admin.get-webhook", "{\"code\":0,\"data\":{\"event_sub_auth\":\"credential\",\"event_sub_url\":\"private\"}}", out));
    assert(out[..] == "{\"enabled\":true,\"authenticated\":true}");
    let session = preferences::SavedSession { .. };
    var err: u8[>..] = [];
    assert(!cli_admin::execute("admin.list-apps", "{}", session, out, err));
    assert(out.len == 0 && err.len > 0);
    print("cli_admin_test: passed\n");
}
