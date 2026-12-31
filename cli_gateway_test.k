// Only isolated local fixtures and an in-memory transport are used here.
import std;
import os;
import src.infrastructure.preferences;
import src.application.cli_gateway;
import src.application.cli_runner;
import src.application.chat_state;
import src.infrastructure.http_bridge;

fn expect_bytes(path: const u8[:], expected: const u8[:]) {
    var bytes: u8[>..] = [];
    assert(read_file(path,bytes) && bytes[..] == expected);
}

fn test_server_only() {
    var root: u8[>..] = [];
    assert(os::create_temp_dir("kchat-server-route-",root));
    defer { assert(os::remove_dir_all(root[..])); };
    let dir = root[..];
    let server = "https://chat.invalid";
    let legacy = "legacy-private";
    assert(write_file(str(dir,"/desktop.json"),
        "{\"version\":1,\"accent\":0,\"server_url\":\"https://chat.invalid/\",\"org_id\":\"legacy-private\"}"));
    var prefs = preferences::Desktop { .. };
    assert(preferences::load(dir,prefs) && prefs.route_alias[..] == legacy);
    assert(preferences::save(dir,prefs) && preferences::load(dir,prefs));
    var st = chat_state::KChatState { async_net_enabled:true, .. };
    st.in_org.clear();
    assert(chat_state::validate_auth_form(st) && chat_state::login_route(st) == chat_state::DEFAULT_ROUTE);
    chat_state::remember_route(st,prefs.route_server[..],prefs.route_alias[..]);
    chat_state::set256(st.in_server,server);
    assert(chat_state::login_route(st) == legacy && chat_state::start_wallet_login(st));
    chat_state::cancel_wallet_login(st);
    chat_state::set256(st.in_server,"https://chat.invalid:8443");
    assert(chat_state::login_route(st) == chat_state::DEFAULT_ROUTE);
    chat_state::set256(st.in_server,"https://chat.invalid/other");
    assert(chat_state::login_route(st) == chat_state::DEFAULT_ROUTE);
    chat_state::set256(st.in_server,"https://chat.invalid//");
    assert(chat_state::login_route(st) == legacy);
    chat_state::remember_route(st,server,chat_state::DEFAULT_ROUTE);
    assert(chat_state::login_route(st) == chat_state::DEFAULT_ROUTE);
    assert(!chat_state::use_saved_route(false,1) && !chat_state::use_saved_route(true,65));
    assert(chat_state::use_saved_route(true,64) && !chat_state::use_saved_route(true,0));

    http_bridge::test_net_reset();
    defer { http_bridge::test_net_reset(); };
    http_bridge::test_net_route("GET","/kchat/v1/serverinfos?no=legacy-private",200,"application/json",
        "{\"code\":0,\"data\":{\"server_info_plain\":\"{\\\"app_key\\\":\\\"restored\\\"}\"}}");
    http_bridge::test_net_route("GET","/kchat/v1/serverinfos?no=100001",200,"application/json",
        "{\"code\":0,\"data\":{\"server_info_plain\":\"{\\\"app_key\\\":\\\"default\\\"}\"}}");
    http_bridge::test_net_route("POST","/kchat/v1/auth/wallet/challenge",200,"application/json",
        "{\"code\":0,\"data\":{\"challenge_id\":\"test\",\"poll_secret\":\"fixture\",\"message\":\"test\"}}");
    http_bridge::test_net_enable(true);
    var cli = cli_runner::Catalog { .. };
    cli_runner::catalog(cli);
    var out: u8[>..] = [];
    var tested: i64 = 0;
    for i in cli.gateway_end {
        let name = cli.ops[i].name[..];
        if name != "auth.login" && name != "gateway.resolve" { continue; }
        tested += 1;
        assert(cli.ops[i].schema.len == 0);
        assert(cli_runner::execute(cli,i,"{\"orgId\":\"other\"}",dir,"",true,false,false,out) == 2);
        assert(cli_runner::execute(cli,i,"{}",dir,"",true,false,false,out) == 0);
        assert(find(out[..],"orgId") < 0 && find(out[..],legacy) < 0);
        if name == "gateway.resolve" {
            assert(find(out[..],"restored") >= 0);
            assert(cli_runner::execute(cli,i,"{}",dir,"https://new.invalid",true,false,false,out) == 0);
            assert(find(out[..],"default") >= 0);
        } else { assert(find(out[..],"connectUrl") >= 0 && find(out[..],"fixture") < 0); }
    }
    assert(tested == 2 && http_bridge::test_net_hits() == 4);
    let session = preferences::SavedSession { server_url:"https://chat.invalid",org_id:"legacy-private",
        app_key:"test",user_id:"alice",authorization:"test",kchat_token:"test",.. };
    assert(preferences::save_session(dir,session));
    for i in cli.gateway_end {
        let name = cli.ops[i].name[..];
        if name != "auth.status" && name != "gateway.show" { continue; }
        tested += 1;
        assert(cli_runner::execute(cli,i,"{}",dir,"",true,false,false,out) == 0);
        assert(find(out[..],"alice") >= 0 && find(out[..],"orgId") < 0 && find(out[..],legacy) < 0);
    }
    assert(tested == 4);
}

fn main() {
    test_server_only();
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
    let alice = preferences::SavedSession { server_url: "https://chat.invalid", org_id:"legacy-only", app_key: "test", user_id: "alice",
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
    var prefs = preferences::Desktop { .. };
    assert(preferences::load(dir,prefs) && prefs.route_server[..] == alice.server_url[..] &&
           prefs.route_alias[..] == "legacy-only" && prefs.server_url[..] == alice.server_url[..]);
    expect_bytes(archive[..],"first");
    expect_bytes(dated[..],"second");
    assert(cli_gateway::save_login(dir,bob,45,err) && !file_exists(queue[..]));
    assert(preferences::load_session(dir,current) && current.user_id[..] == "bob");
    print("cli_gateway_test passed login isolation, archive collisions, rotation and logout\n");
}
