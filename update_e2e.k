// End-to-End Verification Suite for KChat GitHub Releases Updater:
// 1. Pure domain SemVer, GitHub JSON, 6-arch target mapping & SHA256SUMS checks.
// 2. Local HTTP Mock Release Server E2E:
//    - Tampered SHA-256 fails closed and preserves original binary untouched.
//    - Valid v0.2.2 archive downloads, verifies SHA-256, atomically replaces binary & sibling server in place,
//      and executing the replaced binary prints v0.2.2.
//    - Re-checking against v0.2.2 reports up-to-date (has_update == false).
//    - async_net background worker REQ_UPDATE_CHECK / REQ_UPDATE_APPLY roundtrip.
// 3. LIVE GitHub Releases E2E (when KCHAT_LIVE_UPDATE_E2E=1):
//    - Queries live https://api.github.com/repos/kense-labs/kchat/releases/latest as simulated v0.2.0.
//    - Downloads real SHA256SUMS + signed/notarized platform archive from GitHub Releases (302 auth-strip).
//    - Atomically replaces a staged v0.2.0 KChat.app bundle in place, verifies codesign --verify --deep --strict,
//      verifies Info.plist updated to the latest version, and runs the replaced binary's Metal GPU --smoke!

import std;
import os;
import time;
import net;
import src.domain.release_info;
import src.domain.voice;
import src.domain.translator;
import src.infrastructure.updater;
import src.infrastructure.async_net;

// Check the desktop identifiers and language defaults used across client upgrades.
fn test_desktop_compatibility() {
    for idx in voice::MODEL_COUNT {
        assert(voice::model_index_by_id(voice::model_id(idx)) == idx);
    }
    assert(voice::model_index_by_id("") == voice::MODEL_TINY);
    assert(translator::parse_draft_seq("__draft_tr__:0") == 0);
    assert(translator::parse_draft_seq("__draft_tr__:") == -1);
    assert(translator::detect_target_lang("Update ready", true) == translator::TARGET_ZH);
    assert(translator::detect_target_lang("更新完成", false) == translator::TARGET_EN);
}

fn test_domain_logic() {
    // 1. SemVer parsing & ordering
    assert(release_info::is_newer_version("0.2.0", "v0.2.1"));
    assert(release_info::is_newer_version("0.2.1-rc.1", "0.2.1"));
    assert(release_info::is_newer_version("0.2.9", "0.10.0"));
    assert(release_info::is_newer_version("0.9.9", "1.0.0"));
    assert(!release_info::is_newer_version("0.2.1", "v0.2.1"));
    assert(!release_info::is_newer_version("0.2.1", "v0.2.0"));
    assert(!release_info::is_newer_version("0.2.1", "0.2.1-rc.1"));
    assert(!release_info::is_newer_version("0.2.1", "not-a-semver"));

    // 2. All 6 platform target normalizations & archive suffixes
    var tgt: u8[>..] = [];
    assert(release_info::normalize_target("macos", "arm64", tgt) && tgt[..] == "darwin-arm64");
    assert(release_info::expected_archive_suffix(tgt[..]) == "-darwin-arm64.tar.gz");
    assert(release_info::normalize_target("darwin", "x86_64", tgt) && tgt[..] == "darwin-x64");
    assert(release_info::expected_archive_suffix(tgt[..]) == "-darwin-x64.tar.gz");
    assert(release_info::normalize_target("linux", "aarch64", tgt) && tgt[..] == "linux-arm64");
    assert(release_info::expected_archive_suffix(tgt[..]) == "-linux-arm64.tar.gz");
    assert(release_info::normalize_target("linux", "amd64", tgt) && tgt[..] == "linux-x64");
    assert(release_info::expected_archive_suffix(tgt[..]) == "-linux-x64.tar.gz");
    assert(release_info::normalize_target("windows", "arm64", tgt) && tgt[..] == "win32-arm64");
    assert(release_info::expected_archive_suffix(tgt[..]) == "-win32-arm64.zip");
    assert(release_info::normalize_target("win32", "x64", tgt) && tgt[..] == "win32-x64");
    assert(release_info::expected_archive_suffix(tgt[..]) == "-win32-x64.zip");

    // 3. GitHub Release JSON parsing (valid + draft rejection)
    let sample = "{\"tag_name\":\"v0.2.1\",\"draft\":false,\"prerelease\":false,\"html_url\":\"https://github.com/kense-labs/kchat/releases/tag/v0.2.1\",\"body\":\"Release notes\",\"assets\":[{\"name\":\"SHA256SUMS\",\"url\":\"https://api.github.com/repos/kense-labs/kchat/releases/assets/1\",\"browser_download_url\":\"https://github.com/kense-labs/kchat/releases/download/v0.2.1/SHA256SUMS\",\"size\":1024},{\"name\":\"KChat-v0.2.1-darwin-arm64.tar.gz\",\"url\":\"https://api.github.com/repos/kense-labs/kchat/releases/assets/2\",\"browser_download_url\":\"https://github.com/kense-labs/kchat/releases/download/v0.2.1/KChat-v0.2.1-darwin-arm64.tar.gz\",\"size\":6100000}]}";
    var rel = release_info::ReleaseCheck { .. };
    var err: u8[>..] = [];
    assert(release_info::parse_github_release(sample, "0.2.0", "darwin-arm64", rel, err));
    assert(rel.has_update && rel.latest_version[..] == "0.2.1" && rel.asset_name[..] == "KChat-v0.2.1-darwin-arm64.tar.gz");
    assert(rel.checksum_api_url.len > 0 && rel.asset_api_url.len > 0);
    var long_body: u8[>..] = [];
    for i in 80 { long_body.append("- **截图** 与 [说明](https://example.org/notes)\\n"); }
    let at = find(sample, "Release notes");
    assert(at > 0);
    let extended = str(sample[..at], long_body[..], "末行", sample[at + 13..]);
    assert(release_info::parse_github_release(extended, "0.2.0", "darwin-arm64", rel, err));
    assert(rel.notes.len > 3000 && starts_with(rel.notes[..], "- **截图**") && ends_with(rel.notes[..], "\n末行"));
    // Already on 0.2.1 -> has_update == false
    assert(release_info::parse_github_release(sample, "0.2.1", "darwin-arm64", rel, err));
    assert(!rel.has_update);
    // Draft release must be rejected
    let draft_json = "{\"tag_name\":\"v0.9.0\",\"draft\":true,\"assets\":[]}";
    assert(!release_info::parse_github_release(draft_json, "0.2.0", "darwin-arm64", rel, err));

    // 4. SHA256SUMS parser & Android target normalization / progress clamp
    let sums = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  KChat-v0.2.1-linux-x64.tar.gz\nBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB *KChat-v0.2.1-darwin-arm64.tar.gz\n";
    var hex64: u8[>..] = [];
    assert(release_info::lookup_sha256sum(sums, "KChat-v0.2.1-darwin-arm64.tar.gz", hex64));
    assert(hex64[..] == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
    assert(!release_info::lookup_sha256sum(sums, "missing.tar.gz", hex64));
    assert(release_info::clamp_download_pct(0, 1000) == 0);
    assert(release_info::clamp_download_pct(500, 1000) == 50);
    assert(release_info::clamp_download_pct(1500, 1000) == 100);
    var atgt: u8[>..] = [];
    assert(release_info::normalize_target("android", "arm64-v8a", atgt) && atgt[..] == "android-arm64");
    assert(release_info::normalize_target("android", "x86_64", atgt) && atgt[..] == "android-universal");

    // 5. Install target resolution (.app bundle vs standalone binary)
    var dst: u8[>..] = [];
    var is_app = false;
    assert(updater::resolve_install_target("/Applications/KChat.app/Contents/MacOS/kchat", dst, is_app));
    assert(is_app && dst[..] == "/Applications/KChat.app");
    assert(updater::resolve_install_target("/usr/local/bin/kchat", dst, is_app));
    assert(!is_app && dst[..] == "/usr/local/bin/kchat");

    // 6. Server update feed URL normalization & GitHub host isolation (never leak token to non-GitHub hosts)
    var f_url: u8[>..] = [];
    updater::normalize_feed_url("http://212.74.39.37/", f_url);
    assert(f_url[..] == "http://212.74.39.37/kchat/v1/updates/latest");
    updater::normalize_feed_url("http://212.74.39.37/kchat/v1/updates/latest", f_url);
    assert(f_url[..] == "http://212.74.39.37/kchat/v1/updates/latest");
    updater::normalize_feed_url("https://api.github.com/repos/kense-labs/kchat/releases/latest", f_url);
    assert(f_url[..] == "https://api.github.com/repos/kense-labs/kchat/releases/latest");
    assert(updater::is_github_url("https://api.github.com/repos/kense-labs/kchat/releases/latest"));
    assert(updater::is_github_url("https://objects.githubusercontent.com/foo"));
    assert(!updater::is_github_url("http://212.74.39.37/kchat/v1/updates/latest"));
    assert(!updater::is_github_url("https://evil-github.com.attacker.test/x"));

    print("update_e2e: [1/3] domain SemVer, 6-arch target, JSON & SHA256SUMS tests PASSED\n");
}

fn run_capture(argv: const u8[:], out: u8[>..]&) -> i32 {
    out.clear();
    let h = proc_spawn_ex(argv, "", "", true, "", true, true);
    if h < 0 { return -1; }
    var chunk: u8[>..] = [];
    loop {
        chunk.clear();
        let n = proc_read_out(h, chunk, 4096);
        if n > 0 { out.append(chunk[..]); }
        let st = proc_poll(h, 50);
        if st < 0 || (st & 4) != 0 { break; }
    }
    chunk.clear();
    let _ = proc_read_out(h, chunk, 4096);
    if chunk.len > 0 { out.append(chunk[..]); }
    let rc = proc_wait(h);
    proc_close(h);
    return rc;
}

// Serve only the requested release fixture on an ephemeral loopback port.
// The production background updater performs both HTTP requests.
fn serve_update_file(listener: i64, path: const u8[:], body: const u8[:]) {
    let peer = net::accept(listener,5000);
    assert(peer > 0);
    defer net::close(peer);
    assert(net::set_timeout(peer,2000,2000));
    var req: u8[>..] = [];
    while find(req[..],"\r\n\r\n") < 0 {
        assert(net::read(peer,req,2048) > 0 && req.len <= 16384);
    }
    assert(starts_with(req[..],str("GET /",path," HTTP/")));
    let header = str("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: ",body.len,"\r\n\r\n");
    assert(net::write_all(peer,header[..]) && net::write_all(peer,body));
}

fn wait_for_package(w: async_net::Worker&, reply: async_net::UpdateResp&) {
    for i in 500 {
        if async_net::poll_update(w,reply) && reply.kind == async_net::RESP_UPDATE_APPLY {
            assert(reply.seq == w.update_seq && !w.update_inflight);
            return;
        }
        sleep_ms(10);
    }
    assert(false);
}

fn test_mobile_packages() {
    var dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-mobile-update-",dir));
    defer { let _ = os::remove_dir_all(dir[..]); }
    let listener = net::listen_tcp("127.0.0.1",0);
    assert(listener > 0);
    defer net::close(listener);
    let origin = str("http://127.0.0.1:",net::local_port(listener),"/");
    var w = async_net::Worker { .. };
    async_net::start(w);
    defer async_net::stop(w);
    var reply = async_net::UpdateResp { .. };
    var bytes: u8[>..] = [];
    bytes.resize(256,65);
    var sum: u8[>..] = [];
    updater::compute_sha256_hex(bytes[..],sum);
    let targets: const u8[:][3] = ["ios-arm64","ios-arm64","android-arm64"];
    let names: const u8[:][3] = ["KChat-v0.2.2-ios-iloader.ipa","KChat-v0.2.2-ios.ipa","KChat-v0.2.2-android-arm64.apk"];
    for i in 3 {
        let name = names[i];
        let target = targets[i];
        let json = str("{\"tag_name\":\"v0.2.2\",\"assets\":[{\"name\":\"SHA256SUMS\",\"browser_download_url\":\"",origin[..],
                       "SHA256SUMS\"},{\"name\":\"",name,"\",\"size\":256,\"browser_download_url\":\"",origin[..],name,"\"}]}");
        var rel = release_info::ReleaseCheck { .. };
        var err: u8[>..] = [];
        assert(release_info::parse_github_release(json[..],"0.2.1",target,rel,err));
        assert(rel.has_update && rel.asset_name[..] == name && rel.target[..] == target);
        let manifest = str(sum[..],"  ",name,"\n");
        let dest = str(dir[..],"/",name);
        for attempt in 2 {
            assert(async_net::request_update_apply(w,rel,dir[..]));
            serve_update_file(listener,"SHA256SUMS",manifest[..]);
            if attempt == 0 { serve_update_file(listener,name,bytes[..]); }
            wait_for_package(w,reply);
            assert(reply.ok && reply.update_apply.ok && reply.update_apply.staged_path[..] == dest[..]);
            assert(reply.update_apply.installed_path.len == 0 && reply.update_apply.sha256[..] == sum[..]);
            var disk: u8[>..] = [];
            assert(read_file(dest[..],disk) && disk[..] == bytes[..]);
        }
        // A stale cache and a new download must both meet the current manifest.
        assert(async_net::request_update_apply(w,rel,dir[..]));
        serve_update_file(listener,"SHA256SUMS",str("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb  ",name,"\n"));
        serve_update_file(listener,name,bytes[..]);
        wait_for_package(w,reply);
        assert(!reply.ok && !reply.update_apply.ok && find(reply.err[..],"mismatch") >= 0);
        assert(reply.update_apply.staged_path.len == 0 && !file_exists(dest[..]));
        rel.checksum_browser_url.clear();
        assert(async_net::request_update_apply(w,rel,dir[..]));
        wait_for_package(w,reply);
        assert(!reply.ok && find(reply.err[..],"SHA256SUMS") >= 0);
        release_info::cpy32(rel.target,if i == 2 { "ios-arm64" } else { "android-arm64" });
        assert(!async_net::request_update_apply(w,rel,dir[..]));
    }
    assert(!updater::mobile_package_matches("ios-arm64","KChat-../sub/invalid-ios.ipa"));
    assert(!updater::valid_mobile_file(63,63) && !updater::valid_mobile_file(256,257));
    print("update_e2e: IPA and APK staging, cache, checksum failure and platform checks PASSED\n");
}

fn test_mock_server_e2e() {
    var mock_url: u8[>..] = [];
    var bad_url: u8[>..] = [];
    var fake_bin: u8[>..] = [];
    var fake_srv: u8[>..] = [];
    if !env("KCHAT_MOCK_UPDATE_URL", mock_url) || mock_url.len == 0 { return; }
    let _ = env("KCHAT_MOCK_BAD_URL", bad_url);
    assert(env("KCHAT_MOCK_BIN", fake_bin) && fake_bin.len > 0);
    let _ = env("KCHAT_MOCK_SRV", fake_srv);

    // A. Tampered SHA-256 release must FAIL CLOSED and leave original binary untouched
    if bad_url.len > 0 {
        var brel = release_info::ReleaseCheck { .. };
        var berr: u8[>..] = [];
        assert(updater::check_latest(brel, berr, "0.2.1", bad_url[..], ""));
        assert(brel.has_update && brel.latest_version[..] == "0.2.2");
        var bres = updater::UpdateApplyResult { .. };
        assert(!updater::apply_release(brel, bres, fake_bin[..], 0, ""));
        assert(find(bres.err[..], "SHA-256 mismatch") >= 0);
        // Verify original v0.2.1 binary is still intact
        var out_before: u8[>..] = [];
        var av0: u8[>..] = []; updater::push_arg(av0, fake_bin[..]); av0.push(0);
        assert(run_capture(av0[..], out_before) == 0 && trim(out_before[..]) == "kchat-mock-v0.2.1");
    }

    // B. Valid v0.2.2 release via async_net background worker (full non-blocking pipeline!)
    var w = async_net::Worker { .. };
    async_net::start(w);
    defer async_net::stop(w);
    assert(async_net::request_update_check(w, mock_url[..], "0.2.1"));
    var resp = async_net::UpdateResp { .. };
    var got_check = false;
    for _ in 200 {
        if async_net::poll_update(w, resp) && resp.kind == async_net::RESP_UPDATE_CHECK {
            got_check = true;
            break;
        }
        sleep_ms(20);
    }
    assert(got_check && resp.ok && resp.release.has_update && resp.release.latest_version[..] == "0.2.2");

    // Compare the worker's Markdown with a direct read of the same release below.
    let received_notes = resp.release.notes;
    assert(async_net::request_update_apply(w, resp.release, fake_bin[..]));
    var got_apply = false;
    for _ in 400 {
        if async_net::poll_update(w, resp) && resp.kind == async_net::RESP_UPDATE_APPLY {
            got_apply = true;
            break;
        }
        sleep_ms(20);
    }
    assert(got_apply && resp.ok && resp.update_apply.ok && resp.update_apply.sha256.len == 64);

    // Execute the replaced binary and verify it is now v0.2.2!
    var out_after: u8[>..] = [];
    var av1: u8[>..] = []; updater::push_arg(av1, fake_bin[..]); av1.push(0);
    assert(run_capture(av1[..], out_after) == 0 && trim(out_after[..]) == "kchat-mock-v0.2.2");
    if fake_srv.len > 0 {
        var srv_after: u8[>..] = [];
        var avs: u8[>..] = []; updater::push_arg(avs, fake_srv[..]); avs.push(0);
        assert(run_capture(avs[..], srv_after) == 0 && trim(srv_after[..]) == "kchat-server-mock-v0.2.2");
    }

    // C. Re-checking as v0.2.2 must now report up-to-date (has_update == false)
    var rel2 = release_info::ReleaseCheck { .. };
    var err2: u8[>..] = [];
    assert(updater::check_latest(rel2, err2, "0.2.2", mock_url[..], ""));
    assert(!rel2.has_update && rel2.latest_version[..] == "0.2.2");
    assert(received_notes[..] == rel2.notes[..]);

    print("update_e2e: [2/3] mock HTTP release tampered-rollback + async atomic replace E2E PASSED\n");
}

fn test_weight_install() {
    assert(updater::valid_weight_file(1, 49852403));
    assert(!updater::valid_weight_file(3, 49852403) && !updater::valid_weight_file(1, 49852402));
    assert(updater::can_stage_weights(0, 0, 0) && updater::can_stage_weights(2, 1, 0));
    assert(!updater::can_stage_weights(3, 1, 0) && !updater::can_stage_weights(2, 3, 0));
    assert(!updater::can_stage_weights(2, 1, 1));
    assert(!updater::safe_package_name("KChat-../sub/archive.zip"));
    assert(!updater::safe_package_name("KChat-..\\sub\\archive.zip"));

    var stage: u8[>..] = [];
    assert(os::create_temp_dir("kchat-model-", stage));
    defer { let _ = os::remove_dir_all(stage[..]); }
    var archive: u8[>..] = [];
    var hash: u8[>..] = [];
    var error: u8[>..] = [];
    var release = release_info::ReleaseCheck { .. };
    release.asset_name.append("KChat-v0.2.2-linux-x64.tar.gz");
    assert(!updater::download_and_verify(release, stage[..], archive, hash, error));
    assert(find(error[..], "SHA256SUMS") >= 0 && archive.len == 0);

    let target = str(stage[..], "/installed/kchat");
    let weights = str(stage[..], "/installed/kasr/zh.tzf");
    let backup = str(weights[..], ".kchat_old");
    let mac = str(stage[..], "/KChat.app/Contents/MacOS");
    let client = str(mac[..], "/kchat");
    let resources = str(stage[..], "/KChat.app/Contents/Resources/kasr");
    let model = str(resources[..], "/zh.tzf");
    assert(os::make_dir_all(mac[..]) && os::make_dir_all(resources[..]));
    assert(os::make_dir_all(str(stage[..], "/installed/kasr")));
    assert(write_file(client[..], "new client") && write_file(target[..], "old client"));
    assert(write_file(weights[..], "old model"));
    error.clear();
    assert(!updater::replace_standalone(client[..], target[..], false, error) && find(error[..], "KASR") >= 0);
    assert(write_file(model[..], "wrong size"));
    assert(!updater::replace_standalone(client[..], target[..], false, error));
    var previous: u8[>..] = [];
    assert(read_file(target[..], previous) && previous[..] == "old client");
    previous.clear();
    assert(read_file(weights[..], previous) && previous[..] == "old model" && !file_exists(backup[..]));

    // The loopback suite supplies real weights. Reject same-size corruption
    // and redirects, then force the executable swap to fail after staging.
    var fixture: u8[>..] = [];
    if !env("KCHAT_TEST_WEIGHTS", fixture) || fixture.len == 0 { return; }
    var contents: u8[>..] = [];
    assert(read_file(fixture[..], contents) && contents.len == 49852403);
    contents[0] = 0;
    assert(write_file(model[..], contents[..]));
    error.clear();
    assert(!updater::replace_standalone(client[..], target[..], false, error) && find(error[..], "SHA-256") >= 0);
    assert(os::delete_file(model[..]) && symlink(fixture[..], model[..]));
    assert(!updater::replace_standalone(client[..], target[..], false, error));
    assert(os::delete_file(model[..]) && os::copy_file(fixture[..], model[..]));
    let blocked = str(target[..], ".kchat_new");
    assert(os::make_dir(blocked[..]));
    error.clear();
    assert(!updater::replace_standalone(client[..], target[..], false, error));
    assert(find(error[..], "stage replacement binary") >= 0 && !file_exists(backup[..]));
    previous.clear();
    assert(read_file(target[..], previous) && previous[..] == "old client");
    previous.clear();
    assert(read_file(weights[..], previous) && previous[..] == "old model");
    assert(os::delete_dir(blocked[..]));
    error.clear();
    assert(updater::replace_standalone(client[..], target[..], false, error));
    previous.clear();
    assert(read_file(target[..], previous) && previous[..] == "new client");
    assert(updater::read_weights(str(stage[..], "/installed/kasr"), contents) && !file_exists(backup[..]));
    print("PASS standalone KASR checksum, links, rollback and app resource installation\n");
}

fn test_bundle_install() {
    var fixtures: u8[>..] = [];
    if !env("KCHAT_TEST_APP_FIXTURES", fixtures) || fixtures.len == 0 { return; }
    var stage: u8[>..] = [];
    assert(os::create_temp_dir("kchat-bundle-", stage));
    defer { let _ = os::remove_dir_all(stage[..]); };
    let target = str(stage[..], "/installed/KChat.app");
    let marker = str(target[..], "/previous");
    assert(os::make_dir_all(target[..]) && os::write_file(marker[..], "installed"));
    var error: u8[>..] = [];
    let unsigned = str(fixtures[..], "/unsigned.tar.gz");
    assert(!updater::install_archive_in_place(unsigned[..], stage[..], target[..], true, error));
    assert(find(error[..], "codesign verification failed") >= 0 && os::file_exists(marker[..]));
    let valid = str(fixtures[..], "/signed.tar.gz");
    assert(updater::install_archive_in_place(valid[..], stage[..], target[..], true, error));
    assert(!os::file_exists(marker[..]) && os::file_exists(str(target[..], "/Contents/MacOS/kchat")));
    print("PASS macOS bundle signature check, original retained on failure and replaced on success\n");
}

fn test_live_github_release_e2e() {
    var live_flag: u8[>..] = [];
    if !(env("KCHAT_LIVE_UPDATE_E2E", live_flag) && live_flag[..] == "1") { return; }

    var rel = release_info::ReleaseCheck { .. };
    var err: u8[>..] = [];
    assert(updater::check_latest(rel, err, "0.2.0"));
    assert(rel.has_update);
    assert(release_info::is_newer_version("0.2.0", rel.latest_version[..]));
    assert(rel.asset_name.len > 0 && (rel.checksum_api_url.len > 0 || rel.checksum_browser_url.len > 0));
    print(str("update_e2e: [live] detected GitHub Release ", rel.tag_name[..], " asset=", rel.asset_name[..], "\n"));

    // Create a staged fake v0.2.0 KChat.app bundle and replace it in-place from LIVE GitHub Release!
    var work_dir: u8[>..] = [];
    assert(os::create_temp_dir("kchat-live-upd-", work_dir));
    defer { let _ = os::remove_dir_all(work_dir[..]); };

    var fake_app: u8[>..] = [];
    fake_app.append(work_dir[..]);
    fake_app.append("/KChat.app");
    var fake_macos: u8[>..] = [];
    fake_macos.append(fake_app[..]);
    fake_macos.append("/Contents/MacOS");
    assert(os::make_dir_all(fake_macos[..]));
    assert(os::write_file(str(fake_app[..], "/Contents/Info.plist")[..], "<string>0.2.0</string>"));
    assert(os::write_file(str(fake_macos[..], "/kchat")[..], "#!/bin/sh\necho old-0.2.0\n"));

    // Drive the LIVE download + verify + atomic replace through async_net::Worker (exact GUI background pipeline!)
    var w = async_net::Worker { .. };
    async_net::start(w);
    defer async_net::stop(w);
    assert(async_net::request_update_apply(w, rel, fake_app[..]));
    var uresp = async_net::UpdateResp { .. };
    var prog_events: i32 = 0;
    var max_pct: i32 = 0;
    var max_dl_bytes: i64 = 0;
    var max_tot_bytes: i64 = 0;
    var got_apply = false;
    for _ in 3000 {
        if async_net::poll_update(w, uresp) {
            if uresp.kind == async_net::RESP_UPDATE_PROGRESS {
                prog_events += 1;
                if uresp.progress_pct > max_pct { max_pct = uresp.progress_pct; }
                if uresp.downloaded_bytes > max_dl_bytes { max_dl_bytes = uresp.downloaded_bytes; }
                if uresp.total_bytes > max_tot_bytes { max_tot_bytes = uresp.total_bytes; }
            } else if uresp.kind == async_net::RESP_UPDATE_APPLY {
                got_apply = true;
                break;
            }
        }
        sleep_ms(20);
    }
    if !got_apply || !uresp.ok || !uresp.update_apply.ok {
        print(str("update_e2e: LIVE apply_release FAILED: ", uresp.err[..], "\n"));
        assert(false);
    }
    assert(prog_events >= 5 && max_pct == 100 && max_dl_bytes > 1000000 && max_tot_bytes >= max_dl_bytes);
    print(str("update_e2e: [live] streamed ", max_dl_bytes, "/", max_tot_bytes, " bytes across ", prog_events, " live progress ticks\n"));
    let res = uresp.update_apply;
    assert(res.ok && res.is_app_bundle && res.sha256.len == 64);

    // Verify Info.plist now reflects the newly installed release version
    var plist: u8[>..] = [];
    assert(os::read_file(str(fake_app[..], "/Contents/Info.plist")[..], plist));
    assert(find(plist[..], rel.latest_version[..]) >= 0);

    // Run the replaced signed/notarized binary's real Metal GPU --smoke check!
    var smoke_out: u8[>..] = [];
    var sm_argv: u8[>..] = [];
    updater::push_arg(sm_argv, str(fake_app[..], "/Contents/MacOS/kchat")[..]);
    updater::push_arg(sm_argv, "--smoke");
    sm_argv.push(0);
    let sm_rc = run_capture(sm_argv[..], smoke_out);
    assert(sm_rc == 0);
    assert(find(smoke_out[..], "smoke passed") >= 0);

    print(str("update_e2e: [3/3] LIVE GitHub Release ", rel.tag_name[..],
              " download + SHA-256 (", res.sha256[0..12], "..) + codesign + atomic KChat.app replace + Metal --smoke PASSED!\n"));
}

fn main() {
    test_domain_logic();
    test_desktop_compatibility();
    test_weight_install();
    test_mobile_packages();
    test_mock_server_e2e();
    test_bundle_install();
    test_live_github_release_e2e();
    print("update_e2e: ALL PASS\n");
}
