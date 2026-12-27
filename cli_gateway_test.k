// Only isolated local fixtures and an in-memory transport are used here.
import std;
import os;
import src.infrastructure.preferences;
import src.application.cli_gateway;
import src.application.cli_runner;
import src.infrastructure.http_bridge;

fn expect_bytes(path: const u8[:], expected: const u8[:]) {
    var bytes: u8[>..] = [];
    assert(read_file(path,bytes) && bytes[..] == expected);
}

fn main() {
    for bits in 16 {
        let rotate = (bits & 1) != 0;
        let active = (bits & 2) != 0;
        let matches = (bits & 4) != 0;
        let isolated = (bits & 8) != 0;
        let expected = if rotate { active && matches } else { !active && isolated };
        assert(cli_gateway::may_save_session(rotate,active,matches,isolated) == expected);
    }
    var root: u8[>..] = [];
    assert(os::create_temp_dir("kchat-gateway-test-",root));
    defer { assert(os::remove_dir_all(root[..])); };
    let dir = root[..];
    let queue = str(dir,"/outbox.json");
    let archive = str(dir,"/outbox-retired.json");
    let dated = str(dir,"/outbox-retired-42.json");
    let session = str(dir,"/session.json");
    let alice = preferences::SavedSession { server_url: "https://chat.invalid", app_key: "test", user_id: "alice",
        authorization: "fixture-a", kchat_token: "fixture-a", .. };
    var bob = alice;
    bob.user_id.clear();
    bob.user_id.append("bob");
    var err: u8[>..] = [];
    var out: u8[>..] = [];
    assert(write_file(queue[..],"old queue") && write_file(archive[..],"first") && write_file(dated[..],"second"));
    assert(!cli_gateway::save_login(dir,alice,42,err) && !file_exists(session[..]));
    expect_bytes(queue[..],"old queue");
    expect_bytes(archive[..],"first");
    expect_bytes(dated[..],"second");
    assert(cli_gateway::save_login(dir,alice,43,err) && !file_exists(queue[..]));
    expect_bytes(str(dir,"/outbox-retired-43.json"),"old queue");
    assert(write_file(queue[..],"alice queue"));
    assert(!cli_gateway::save_login(dir,bob,44,err));
    expect_bytes(queue[..],"alice queue");

    http_bridge::test_net_reset();
    http_bridge::test_net_route("POST","/kchat/v1/auth/refresh",200,"application/json",
        "{\"code\":0,\"data\":{\"kchat_token\":\"rotated\"}}");
    http_bridge::test_net_route("POST","/kchat/v1/auth/logout",200,"application/json","{\"code\":0,\"data\":null}");
    http_bridge::test_net_enable(true);
    defer { http_bridge::test_net_reset(); };
    var current = preferences::SavedSession { .. };
    var cli = cli_runner::Catalog { .. };
    cli_runner::catalog(cli);
    var refresh: i64 = -1;
    var logout: i64 = -1;
    for i in cli.ops.len {
        if cli.ops[i].name[..] == "auth.refresh" { refresh = i; }
        if cli.ops[i].name[..] == "auth.logout" { logout = i; }
    }
    assert(cli_runner::execute(cli,refresh,"{}",dir,"",true,false,false,out) == 0);
    expect_bytes(queue[..],"alice queue");
    assert(preferences::load_session(dir,current) && current.user_id[..] == "alice" && current.authorization[..] == "rotated");
    // A stale command must never replace or clear a newly selected login.
    assert(!cli_gateway::execute("auth.refresh","{}",bob,dir,out,err));
    assert(!cli_gateway::execute("auth.logout","{}",alice,dir,out,err));
    expect_bytes(queue[..],"alice queue");
    assert(cli_runner::execute(cli,logout,"{}",dir,"",true,false,false,out) == 0);
    assert(http_bridge::test_net_hits() == 4 && !file_exists(queue[..]) && !file_exists(session[..]));
    expect_bytes(archive[..],"first");
    expect_bytes(dated[..],"second");
    assert(cli_gateway::save_login(dir,bob,45,err) && !file_exists(queue[..]));
    assert(preferences::load_session(dir,current) && current.user_id[..] == "bob");
    print("cli_gateway_test passed login isolation, archive collisions, rotation and logout\n");
}
