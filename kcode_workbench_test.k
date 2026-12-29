// Comprehensive unit + live OS integration test for Pure-K KCode Workbench:
// - Claude Code bidirectional stream-json (incl. control_request/can_use_tool) & Codex JSONL parsing
// - ANSI escape stripper, Git worktree porcelain parser & branch safety checks
// - 7-billet orchestration resolver & 13 built-in tactical skills
// - Real OS discovery (`claude`, `codex`, `k`, `k lsp`, `git`, `rg`)
// - Real workspace files, `rg`/`grep` search, path traversal rejection
// - Real Git status, diff, log, structured worktrees
// - Real interactive POSIX PTY shell (`openpty` + `posix_spawnp` + resize + Ctrl-C)
// - Real concurrent multi-session agent pool + follow-up prompt auto-drain + split-pane + approvals
// - Real non-blocking `k verify --solver builtin --stats` toolchain runner
// - Persistence round-trip + optional live Claude bidirectional & live Codex CLI E2E (`KCODE_LIVE_AGENT=1`)

import std;
import os;
import src.domain.kcode_model;
import src.infrastructure.kcode_pty;
import src.infrastructure.kcode_runtime;
import src.application.kcode_workbench;

fn test_wire_parsers() {
    // 1. Claude Code bidirectional stream-json sequence
    var ev = kcode_model::StreamEvent { .. };
    assert(kcode_model::parse_claude_line(
        "{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"cl-sess-42\",\"model\":\"claude-sonnet-4-6\"}", ev));
    assert(ev.kind == kcode_model::EVT_SESSION_INIT && ev.session_id[..] == "cl-sess-42" && ev.model[..] == "claude-sonnet-4-6");

    assert(kcode_model::parse_claude_line(
        "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"Hello \"}}}", ev));
    assert(ev.kind == kcode_model::EVT_TEXT_DELTA && ev.text[..] == "Hello ");

    assert(kcode_model::parse_claude_line(
        "{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"name\":\"Read\",\"input\":{\"file_path\":\"src/main.k\"}}]}}", ev));
    assert(ev.kind == kcode_model::EVT_TOOL_START && ev.tool_name[..] == "Read" && ev.tool_summary[..] == "src/main.k");

    // Interactive tool approval request (`control_request` / `can_use_tool`)
    assert(kcode_model::parse_claude_line(
        "{\"type\":\"control_request\",\"request_id\":\"req-7\",\"request\":{\"subtype\":\"can_use_tool\",\"tool_name\":\"Bash\",\"input\":{\"command\":\"git status\"}}}", ev));
    assert(ev.kind == kcode_model::EVT_APPROVAL_REQUEST && ev.request_id[..] == "req-7" && ev.tool_name[..] == "Bash");
    assert(find(ev.tool_summary[..], "git status") >= 0 && find(ev.raw_input_json[..], "git status") >= 0);

    // Outbound bidirectional frames
    var frame: u8[>..] = [];
    kcode_model::build_claude_user_line("hello \"world\"", "u-1", 1, frame);
    assert(find(frame[..], "\"priority\":\"next\"") >= 0 && find(frame[..], "hello \\\"world\\\"") >= 0);
    kcode_model::build_claude_user_line("steer now", "u-2", 2, frame);
    assert(find(frame[..], "\"priority\":\"now\"") >= 0);
    kcode_model::build_claude_control_allow_line("req-7", ev.raw_input_json[..], frame);
    assert(find(frame[..], "\"behavior\":\"allow\"") >= 0 && find(frame[..], "\"request_id\":\"req-7\"") >= 0);
    kcode_model::build_claude_control_deny_line("req-7", "no", frame);
    assert(find(frame[..], "\"behavior\":\"deny\"") >= 0);
    kcode_model::build_claude_interrupt_line("stop-1", frame);
    assert(find(frame[..], "\"subtype\":\"interrupt\"") >= 0);

    assert(kcode_model::parse_claude_line(
        "{\"type\":\"user\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"content\":\"ok\",\"is_error\":false}]}}", ev));
    assert(ev.kind == kcode_model::EVT_TOOL_DONE && !ev.is_error);

    assert(kcode_model::parse_claude_line(
        "{\"type\":\"result\",\"subtype\":\"success\",\"session_id\":\"cl-sess-42\",\"is_error\":false,\"result\":\"Done!\",\"usage\":{\"input_tokens\":120,\"cache_read_input_tokens\":30,\"output_tokens\":45},\"total_cost_usd\":0.0125}", ev));
    assert(ev.kind == kcode_model::EVT_TURN_RESULT && ev.input_tokens == 150 && ev.output_tokens == 45 && ev.cost_micro_usd == 12500);

    // 2. Codex exec --json sequence
    assert(kcode_model::parse_codex_line("{\"type\":\"thread.started\",\"thread_id\":\"th-99\"}", ev));
    assert(ev.kind == kcode_model::EVT_SESSION_INIT && ev.session_id[..] == "th-99");

    assert(kcode_model::parse_codex_line(
        "{\"type\":\"item.started\",\"item\":{\"type\":\"command_execution\",\"command\":\"k test\"}}", ev));
    assert(ev.kind == kcode_model::EVT_TOOL_START && ev.tool_name[..] == "Bash" && ev.tool_summary[..] == "k test");

    assert(kcode_model::parse_codex_line(
        "{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"All tests pass.\"}}", ev));
    assert(ev.kind == kcode_model::EVT_ASSISTANT_TEXT && ev.text[..] == "All tests pass.");

    assert(kcode_model::parse_codex_line(
        "{\"type\":\"turn.completed\",\"usage\":{\"input_tokens\":500,\"output_tokens\":80}}", ev));
    assert(ev.kind == kcode_model::EVT_TURN_RESULT && ev.input_tokens == 500 && ev.output_tokens == 80);

    // 3. ANSI escape sequence stripping
    var clean: u8[>..] = [];
    kcode_model::strip_ansi_append("\x1b[32mPASS\x1b[0m \x1b]0;title\x07ok\r\n", clean);
    assert(clean[..] == "PASS ok\n");

    // 4. Git worktree porcelain parser
    var wts: kcode_model::WorktreeItem[>..] = [];
    kcode_model::parse_git_worktree_porcelain(
        "worktree /repo/main\nHEAD 1234567890abcdef\nbranch refs/heads/main\n\nworktree /repo/wt1\nHEAD fedcba9876543210\nbranch refs/heads/feat/pty\n\n", wts);
    assert(wts.len == 2 && wts[0].is_main && wts[0].branch[..] == "main" && !wts[1].is_main && wts[1].branch[..] == "feat/pty");

    // 5. NDJSON framing across partial chunks
    var buf: u8[>..] = [];
    buf.append("{\"a\":1}\n{\"b\":2}");
    var line: u8[>..] = [];
    assert(kcode_model::drain_ndjson_line(buf, line) && line[..] == "{\"a\":1}");
    assert(!kcode_model::drain_ndjson_line(buf, line));
    buf.append("\n");
    assert(kcode_model::drain_ndjson_line(buf, line) && line[..] == "{\"b\":2}");
    assert(buf.len == 0);
}

fn test_orchestration_and_safety() {
    let r_o = kcode_model::resolve_billet(kcode_model::BILLET_O, kcode_model::HARNESS_AUTO, true, true, false, false);
    assert(r_o.status == kcode_model::BILLET_STATUS_AUTO && r_o.harness == kcode_model::HARNESS_CLAUDE);

    let r_b = kcode_model::resolve_billet(kcode_model::BILLET_B, kcode_model::HARNESS_AUTO, true, true, false, false);
    assert(r_b.status == kcode_model::BILLET_STATUS_AUTO && r_b.harness == kcode_model::HARNESS_CODEX);

    let r_fb = kcode_model::resolve_billet(kcode_model::BILLET_O, kcode_model::HARNESS_OPENCODE, false, true, false, false);
    assert(r_fb.status == kcode_model::BILLET_STATUS_FALLBACK && r_fb.harness == kcode_model::HARNESS_CODEX);

    let r_none = kcode_model::resolve_billet(kcode_model::BILLET_D, kcode_model::HARNESS_AUTO, false, false, false, false);
    assert(r_none.status == kcode_model::BILLET_STATUS_UNAVAILABLE && r_none.harness == kcode_model::HARNESS_AUTO);

    // Path, branch, pool & approval bounds
    assert(kcode_model::is_safe_rel_path("src/domain/kcode_model.k"));
    assert(!kcode_model::is_safe_rel_path("../etc/passwd"));
    assert(!kcode_model::is_safe_rel_path("/abs/path"));
    assert(kcode_model::is_safe_branch_name("feat/pty-pool_1"));
    assert(!kcode_model::is_safe_branch_name("-bad"));
    assert(!kcode_model::is_safe_branch_name("a..b"));
    assert(!kcode_model::is_safe_branch_name("has space"));
    assert(kcode_model::can_admit_agent(5) && !kcode_model::can_admit_agent(6));
    assert(kcode_model::can_enqueue_prompt(15) && !kcode_model::can_enqueue_prompt(16));
    assert(kcode_model::next_approval_state(kcode_model::APPROVAL_PENDING, true) == kcode_model::APPROVAL_APPROVED);
    assert(kcode_model::next_approval_state(kcode_model::APPROVAL_PENDING, false) == kcode_model::APPROVAL_DENIED);
    assert(kcode_model::clamp_pty_rows(5) == 10 && kcode_model::clamp_pty_cols(500) == 300);
}

fn main() {
    test_wire_parsers();
    test_orchestration_and_safety();

    var root: u8[>..] = [];
    assert(cwd(root));
    let state_file = str(root[..], "/build/.kcode-workbench-test.json");
    let _ = os::delete_file(state_file);

    var wb = kcode_workbench::Workbench { .. };
    defer {
        kcode_workbench::stop_all_agents(wb);
        kcode_workbench::close_pty(wb);
    }
    assert(kcode_workbench::init(wb, root[..], state_file, false));
    assert(wb.initialized && wb.workspaces.len == 1 && wb.sessions.len == 1);
    assert(wb.env.probed && wb.env.k_available);
    assert(wb.file_entries.len > 0);
    assert(wb.workspaces[0].is_git);

    // File open & search
    assert(kcode_workbench::open_file(wb, "k.kcl"));
    assert(wb.open_file_lang[..] == "K" && find(wb.open_file_body[..], "kchat") >= 0);
    assert(kcode_workbench::search_files(wb, "kcode_workbench"));
    assert(wb.search_hits.len > 0);

    // Git history, branches & structured worktrees
    assert(kcode_workbench::load_git_history(wb, ""));
    assert(wb.git_commits.len > 0);
    assert(kcode_workbench::select_git_commit(wb, 0));
    assert(wb.git_diff_text.len > 0);
    assert(kcode_workbench::load_git_branches(wb));
    assert(find(wb.git_branches_text[..], "Branches") >= 0);
    assert(wb.worktrees.len >= 1 && wb.worktrees[0].is_main);

    // Real online GitHub adapter: exercise `gh pr list` against the active repo.
    // An empty open-PR result is valid, but the adapter must complete without a
    // fabricated fixture or a parser-only shortcut.
    assert(wb.env.gh_path.len > 0);
    var live_gh_prs: kcode_model::PullRequestItem[>..] = [];
    var live_gh_err: u8[>..] = [];
    assert(kcode_runtime::gh_pr_list(wb.env, root[..], live_gh_prs, live_gh_err));

    // Real Interactive POSIX PTY Terminal: persistent `cd`, resize, and Ctrl-C recovery!
    assert(kcode_workbench::run_terminal(wb, "cd src"));
    assert(wb.pty.alive && ends_with(wb.terminal_cwd[..], "/src"));
    assert(kcode_pty::pty_resize(wb.pty, 32, 120) && wb.pty.rows == 32 && wb.pty.cols == 120);
    assert(kcode_workbench::run_terminal(wb, "pwd"));
    for _ in 200 {
        let _ = kcode_workbench::pump(wb, 100);
        if find(wb.terminal_output[..], "/src") >= 0 { break; }
        sleep_ms(10);
    }
    assert(find(wb.terminal_output[..], "/src") >= 0);
    assert(kcode_workbench::run_terminal(wb, "sleep 5"));
    sleep_ms(60);
    assert(kcode_workbench::send_pty_ctrl_c(wb));
    sleep_ms(60);
    assert(kcode_workbench::run_terminal(wb, "echo PTY_RECOVERED_OK"));
    for _ in 200 {
        let _ = kcode_workbench::pump(wb, 120);
        if find(wb.terminal_output[..], "PTY_RECOVERED_OK") >= 0 { break; }
        sleep_ms(10);
    }
    assert(find(wb.terminal_output[..], "PTY_RECOVERED_OK") >= 0);

    // Real multi-terminal tab switching preserves each tab's PTY transcript.
    assert(kcode_workbench::run_terminal(wb, "printf TERM_TAB_A\\n"));
    for _ in 200 {
        let _ = kcode_workbench::pump(wb, 520);
        if find(wb.terminal_output[..], "TERM_TAB_A") >= 0 { break; }
        sleep_ms(10);
    }
    assert(find(wb.terminal_output[..], "TERM_TAB_A") >= 0);
    assert(kcode_workbench::term_tab_new(wb));
    assert(kcode_workbench::run_terminal(wb, "printf TERM_TAB_B\\n"));
    for _ in 200 {
        let _ = kcode_workbench::pump(wb, 560);
        if find(wb.terminal_output[..], "TERM_TAB_B") >= 0 { break; }
        sleep_ms(10);
    }
    assert(find(wb.terminal_output[..], "TERM_TAB_B") >= 0);
    assert(kcode_workbench::term_tab_select(wb, 0));
    assert(find(wb.terminal_output[..], "TERM_TAB_A") >= 0 && find(wb.terminal_output[..], "TERM_TAB_B") < 0);
    assert(kcode_workbench::term_tab_select(wb, 1));
    assert(find(wb.terminal_output[..], "TERM_TAB_B") >= 0);
    kcode_workbench::close_pty(wb);
    assert(!wb.pty.alive);

    // Real non-blocking K Toolchain `k verify`
    kcode_model::copy512(wb.verify_entry, "src/domain/kcode_model.k");
    assert(kcode_workbench::run_toolchain(wb, "verify"));
    for _ in 2000 {
        let _ = kcode_workbench::pump(wb, 200);
        if wb.toolchain_proc.pid < 0 { break; }
        sleep_ms(10);
    }
    assert(wb.toolchain_done && wb.toolchain_exit == 0);
    assert(wb.verify_summary.parsed && wb.verify_summary.passed && wb.verify_summary.obligations >= 40 && wb.verify_summary.failed == 0);

    // Real Concurrent 2-Agent Pool + Split-Pane Chat + Follow-Up Queue Auto-Drain!
    assert(kcode_workbench::toggle_split_chat(wb));
    assert(kcode_workbench::has_valid_split(wb) && wb.sessions.len == 2);
    wb.sessions[0].harness = kcode_model::HARNESS_CUSTOM;
    wb.sessions[1].harness = kcode_model::HARNESS_CUSTOM;
    kcode_model::copy512(wb.custom_exec, "/bin/sh");
    kcode_model::copy512(wb.custom_args, "-c");

    // Start Agent A on Pane 0 (session 0)
    kcode_workbench::focus_pane(wb, 0);
    assert(kcode_workbench::send_prompt(wb, "sleep 0.15; echo AGENT_A_TURN1", 300));
    // Enqueue a follow-up prompt on session 0 while Agent A is still running!
    assert(kcode_workbench::send_prompt(wb, "echo AGENT_A_QUEUED_TURN2", 305));
    assert(wb.sessions[0].queued_count == 1);

    // Start Agent B simultaneously on Pane 1 (session 1)
    kcode_workbench::focus_pane(wb, 1);
    assert(kcode_workbench::send_prompt(wb, "sleep 0.12; echo AGENT_B_CONCURRENT", 310));
    assert(wb.agent_procs.len == 2);

    // Pump until both concurrent agents AND the auto-drained queued Turn 2 complete
    for _ in 500 {
        let _ = kcode_workbench::pump(wb, 350);
        if wb.agent_procs.len == 0 && wb.queued_prompts.len == 0 { break; }
        sleep_ms(10);
    }
    assert(wb.agent_procs.len == 0 && !wb.sessions[0].running && !wb.sessions[1].running && wb.sessions[0].queued_count == 0);
    var saw_a1 = false;
    var saw_a2 = false;
    var saw_b = false;
    for it in wb.items {
        if it.role == kcode_model::ROLE_ASSISTANT {
            if find(it.text[..], "AGENT_A_TURN1") >= 0 { saw_a1 = true; }
            if find(it.text[..], "AGENT_A_QUEUED_TURN2") >= 0 { saw_a2 = true; }
            if find(it.text[..], "AGENT_B_CONCURRENT") >= 0 { saw_b = true; }
        }
    }
    assert(saw_a1 && saw_a2 && saw_b);

    // Live interactive approval state machine verification
    var ap_ev = kcode_model::StreamEvent {
        kind: kcode_model::EVT_APPROVAL_REQUEST,
        ..
    };
    kcode_model::copy128(ap_ev.request_id, "req-test-1");
    kcode_model::copy64(ap_ev.tool_name, "Bash");
    kcode_model::copy256(ap_ev.tool_summary, "k test");
    kcode_model::copy4096(ap_ev.raw_input_json, "{\"command\":\"k test\"}");
    kcode_workbench::apply_stream_event(wb, 0, ap_ev, 360);
    assert(wb.sessions[0].has_approval && wb.approvals.len == 1);
    assert(kcode_workbench::resolve_session_approval(wb, 0, true, 365));
    assert(!wb.sessions[0].has_approval && wb.approvals.len == 0);

    // Billet cycling, skill injection, Goal Mode, Effort, Fork, Archive, MCP & Slash Commands
    assert(kcode_workbench::cycle_billet(wb, kcode_model::BILLET_O));
    assert(wb.billet_overrides[0] == kcode_model::HARNESS_CLAUDE);
    assert(kcode_workbench::apply_skill_to_composer(wb, 12, true));
    assert(find(wb.chat_input[..], "$klang") >= 0);

    // Effort, Goal Mode, Slash Commands (`/rename`, `/fork`, `/goal`), Archive & MCP Config
    assert(kcode_workbench::cycle_session_effort(wb));
    assert(kcode_workbench::try_execute_slash_command(wb, "/rename Parity Thread", 370));
    assert(wb.sessions[kcode_workbench::active_target_session(wb)].title[..] == "Parity Thread");
    assert(kcode_workbench::try_execute_slash_command(wb, "/goal", 371));
    assert(wb.sessions[kcode_workbench::active_target_session(wb)].goal_enabled);
    assert(kcode_workbench::try_execute_slash_command(wb, "/fork", 372));
    assert(wb.sessions.len == 3 && starts_with(wb.sessions[2].title[..], "Fork: "));
    assert(kcode_workbench::toggle_archive_session(wb, 2));
    assert(wb.sessions[2].archived);
    assert(wb.mcp_servers.len >= 8);
    kcode_model::copy64(wb.mcp_name_input, "local-dev");
    kcode_model::copy512(wb.mcp_target_input, "/usr/bin/env");
    kcode_model::copy512(wb.mcp_args_input, "mcp-serve");
    assert(kcode_workbench::add_custom_mcp_server(wb));
    var mcp_json: u8[>..] = [];
    assert(kcode_model::encode_claude_mcp_config_json(wb.mcp_servers[..], mcp_json) >= 1);
    assert(find(mcp_json[..], "\"command\":\"/usr/bin/env\"") >= 0);
    wb.settings.compact_mode = true;
    wb.settings.kcode_mcp_only = true;
    kcode_workbench::save_state(wb);

    // Persistence round-trip into fresh Workbench instance (workspaces, sessions, settings, MCP, archive, goal)
    var restored = kcode_workbench::Workbench { .. };
    assert(kcode_workbench::init(restored, root[..], state_file, true));
    assert(restored.workspaces.len == 1 && restored.sessions.len == 3);
    assert(restored.billet_overrides[0] == kcode_model::HARNESS_CLAUDE);
    assert(restored.settings.compact_mode && restored.settings.kcode_mcp_only);
    assert(restored.mcp_servers.len >= 9 && restored.sessions[2].archived);
    assert(restored.items.len >= 6);

    // Clean up dummy custom MCP server before live Claude test
    assert(kcode_workbench::remove_mcp_server(wb, wb.mcp_servers.len - 1));
    wb.settings.kcode_mcp_only = false;

    // 8-harness resolution, GitHub PR JSON parser, notification queue & billet dispatch validation
    let r_cursor = kcode_model::resolve_billet_8(kcode_model::BILLET_I, kcode_model::HARNESS_CURSOR,
        false, false, false, false, true, false, false, false);
    assert(r_cursor.status == kcode_model::BILLET_STATUS_CUSTOM && r_cursor.harness == kcode_model::HARNESS_CURSOR);
    assert(kcode_model::parse_billet_code("B") == kcode_model::BILLET_B);
    assert(kcode_model::parse_billet_code("d") == kcode_model::BILLET_D);
    assert(kcode_model::parse_billet_code("X") == -1);
    var parsed_prs: kcode_model::PullRequestItem[>..] = [];
    kcode_model::parse_gh_pr_list_json(
        "[{\"number\":42,\"title\":\"Pure-K KCode Work Page\",\"state\":\"OPEN\",\"headRefName\":\"feat/kcode\",\"author\":{\"login\":\"roylin\"}}]",
        parsed_prs);
    assert(parsed_prs.len == 1 && parsed_prs[0].number == 42 && parsed_prs[0].author[..] == "roylin" && parsed_prs[0].branch[..] == "feat/kcode");
    kcode_workbench::push_notification(wb, "KCode Test", "Turn finished", 1);
    var nt: u8[>..] = [];
    var nb: u8[>..] = [];
    var nk: i32 = 0;
    assert(kcode_workbench::take_notification(wb, nt, nb, nk) && nk == 1 && nt[..] == "KCode Test" && nb[..] == "Turn finished");
    assert(!kcode_workbench::take_notification(wb, nt, nb, nk));
    // Verify `/dispatch B ...` opens a split billet session bound to the billet's prompt & policy
    let prev_sess_cnt = wb.sessions.len;
    let prev_custom_exec = wb.custom_exec;
    kcode_model::copy512(wb.custom_exec, "/bin/echo");
    wb.env.harnesses[3].available = true;
    kcode_model::copy512(wb.env.harnesses[3].executable, "/bin/echo");
    wb.billet_overrides[kcode_model::BILLET_B] = kcode_model::HARNESS_CUSTOM;
    assert(kcode_workbench::try_execute_slash_command(wb, "/dispatch B audit kcode_pty", 390));
    assert(wb.sessions.len == prev_sess_cnt + 1);
    let disp_idx = wb.sessions.len - 1;
    assert(starts_with(wb.sessions[disp_idx].title[..], "[B] Assault"));
    for _ in 200 {
        let _ = kcode_workbench::pump(wb, 395);
        if !wb.sessions[disp_idx].running { break; }
        sleep_ms(5);
    }
    assert(!wb.sessions[disp_idx].running);
    assert(kcode_workbench::take_notification(wb, nt, nb, nk) && nk == 1);
    wb.custom_exec = prev_custom_exec;
    wb.billet_overrides[kcode_model::BILLET_B] = kcode_model::HARNESS_AUTO;

    // Phase 1-3 domain & workbench regression checks:
    // auto-title, safe repo path extraction, ANSI SGR 16-color parser, inspector width clamping,
    // popover mutual exclusion, prompt history Up/Down, attachments, multi-file tabs & billet models
    var auto_t: u8[..128] = "";
    kcode_model::derive_session_title("$k-plan   refactor   kcode_work_ui.k   cleanly", auto_t);
    assert(auto_t[..] == "refactor kcode_work_ui.k cleanly");

    var ref_p: u8[..512] = "";
    var ref_ln: i64 = 0;
    assert(kcode_model::extract_repo_path_ref("Read src/domain/kcode_model.k:42 ok", ref_p, ref_ln));
    assert(ref_p[..] == "src/domain/kcode_model.k" && ref_ln == 42);
    assert(!kcode_model::extract_repo_path_ref("cat ../etc/passwd", ref_p, ref_ln));
    assert(!kcode_model::extract_repo_path_ref("open https://example.com/a.k", ref_p, ref_ln));

    var ansi_plain: u8[>..] = [];
    var ansi_spans: kcode_model::AnsiSpan[>..] = [];
    kcode_model::parse_ansi_sgr_line("\x1b[1;32mPASS\x1b[0m ok", ansi_plain, ansi_spans);
    assert(ansi_plain[..] == "PASS ok" && ansi_spans.len == 1);
    assert(ansi_spans[0].start == 0 && ansi_spans[0].end == 4 && ansi_spans[0].fg_code == 2 && ansi_spans[0].bold);

    kcode_workbench::set_inspector_width(wb, 100.0);
    assert(wb.inspector_width == 300.0);
    kcode_workbench::set_inspector_width(wb, 999.0);
    assert(wb.inspector_width == 720.0);
    kcode_workbench::set_inspector_width(wb, 420.0);
    assert(wb.inspector_width == 420.0);

    // Work drawer uses an interruptible Aster-style enter/exit transition.
    wb.inspector_open = false;
    wb.workspace_panel_progress = 0;
    wb.workspace_panel_kind = 0;
    wb.workspace_panel_last_ms = 0;
    assert(!kcode_workbench::tick_workspace_panel(wb, 1000, false));
    wb.inspector_open = true;
    assert(kcode_workbench::tick_workspace_panel(wb, 1016, false));
    assert(wb.workspace_panel_kind == 2 && wb.workspace_panel_progress > 0 && wb.workspace_panel_progress < 1000);
    for i in 80 {
        let _ = kcode_workbench::tick_workspace_panel(wb, 1032 + i * 16, false);
    }
    assert(wb.workspace_panel_progress == 1000);
    wb.inspector_open = false;
    assert(kcode_workbench::tick_workspace_panel(wb, 2216, false));
    assert(wb.workspace_panel_progress < 1000 && wb.workspace_panel_progress > 0);
    for i in 80 {
        let _ = kcode_workbench::tick_workspace_panel(wb, 2232 + i * 16, false);
    }
    assert(wb.workspace_panel_progress == 0 && wb.workspace_panel_kind == 0);

    kcode_workbench::toggle_popover(wb, kcode_workbench::POP_ACCESS);
    assert(wb.open_popover == kcode_workbench::POP_ACCESS);
    kcode_workbench::toggle_popover(wb, kcode_workbench::POP_MODEL);
    assert(wb.open_popover == kcode_workbench::POP_MODEL);
    kcode_workbench::toggle_popover(wb, kcode_workbench::POP_MODEL);
    assert(wb.open_popover == kcode_workbench::POP_NONE);

    kcode_workbench::record_prompt_history(wb, "first prompt");
    kcode_workbench::record_prompt_history(wb, "second prompt");
    kcode_model::copy4096(wb.chat_input, "draft typing");
    assert(kcode_workbench::navigate_prompt_history(wb, true) && wb.chat_input[..] == "second prompt");
    assert(kcode_workbench::navigate_prompt_history(wb, true) && wb.chat_input[..] == "first prompt");
    assert(kcode_workbench::navigate_prompt_history(wb, false) && wb.chat_input[..] == "second prompt");
    assert(kcode_workbench::navigate_prompt_history(wb, false) && wb.chat_input[..] == "draft typing");

    assert(kcode_workbench::add_attachment(wb, "/tmp/demo_shot.png", 1234));
    assert(wb.attachments.len == 1 && wb.attachments[0].is_image && wb.attachments[0].name[..] == "demo_shot.png");
    assert(kcode_workbench::remove_attachment(wb, 0) && wb.attachments.len == 0);

    assert(kcode_workbench::open_file_in_tab(wb, "k.kcl", 3));
    assert(wb.open_files.len >= 1 && wb.open_file_anchor_line == 3);
    assert(kcode_workbench::close_file_tab(wb, wb.active_file_tab));

    assert(kcode_workbench::set_billet_binding(wb, kcode_model::BILLET_B, kcode_model::HARNESS_CLAUDE, "claude-sonnet-4-6"));
    assert(wb.billet_overrides[kcode_model::BILLET_B] == kcode_model::HARNESS_CLAUDE && wb.billet_models[kcode_model::BILLET_B].model[..] == "claude-sonnet-4-6");
    kcode_workbench::reset_all_billets(wb);
    assert(wb.billet_overrides[kcode_model::BILLET_B] == kcode_model::HARNESS_AUTO && wb.billet_models[kcode_model::BILLET_B].model.len == 0);

    // Work composer cursor & mid-string editing + collapsible thinking toggle + background work detection
    kcode_workbench::clear_chat_draft(wb);
    assert(kcode_workbench::replace_chat_draft(wb, 0, 0, "hello world"));
    assert(wb.chat_input[..] == "hello world" && kcode_workbench::chat_cursor_at(wb) == 11);
    assert(kcode_workbench::replace_chat_draft(wb, 6, 6, "KChat "));
    assert(wb.chat_input[..] == "hello KChat world" && wb.chat_cursor == 12);
    assert(kcode_workbench::replace_chat_draft(wb, 6, 12, ""));
    assert(wb.chat_input[..] == "hello world" && wb.chat_cursor == 6);
    kcode_workbench::clear_chat_draft(wb);
    assert(!kcode_workbench::has_active_background_work(wb));
    let t_sid = wb.sessions[wb.active_session].id;
    kcode_workbench::push_transcript_item(wb, t_sid[..], kcode_model::ROLE_THINKING, "", "", kcode_model::TOOL_OK, "internal reasoning", 999);
    let th_i = wb.items.len - 1;
    assert(!wb.items[th_i].expanded);
    assert(kcode_workbench::toggle_tool_item_expanded(wb, th_i) && wb.items[th_i].expanded);
    assert(kcode_workbench::toggle_tool_item_expanded(wb, th_i) && !wb.items[th_i].expanded);

    // Optional real live Claude Code bidirectional + --resume AND live Codex CLI E2E (KCODE_LIVE_AGENT=1)
    var live_flag: u8[>..] = [];
    if env("KCODE_LIVE_AGENT", live_flag) && live_flag[..] == "1" {
        if wb.env.harnesses[0].available {
            assert(kcode_workbench::new_session(wb, kcode_model::HARNESS_CLAUDE));
            let sidx = kcode_workbench::active_target_session(wb);
            wb.sessions[sidx].k_first = false;
            let ok_cl1 = kcode_workbench::send_prompt(wb, "Reply with exactly one word: KCODE_BIDI_OK", 400);
            if !ok_cl1 { print(str("CLAUDE SEND_PROMPT FAILED: ", wb.status_banner[..], "\n")); }
            assert(ok_cl1);
            for _ in 6000 {
                let _ = kcode_workbench::pump(wb, 450);
                if !wb.sessions[sidx].running { break; }
                sleep_ms(10);
            }
            assert(!wb.sessions[sidx].running && wb.sessions[sidx].external_session_id.len > 0);
            assert(wb.sessions[sidx].input_tokens > 0 && wb.sessions[sidx].output_tokens > 0);
            let first_sid = wb.sessions[sidx].external_session_id;
            // Turn 2: verify real bidirectional --resume continuity
            assert(kcode_workbench::send_prompt(wb, "Reply with exactly one word: KCODE_BIDI_RESUME_OK", 500));
            for _ in 6000 {
                let _ = kcode_workbench::pump(wb, 550);
                if !wb.sessions[sidx].running { break; }
                sleep_ms(10);
            }
            assert(!wb.sessions[sidx].running && wb.sessions[sidx].external_session_id[..] == first_sid[..]);
            print(str("PASS live Claude Code bidirectional stream-json + --resume E2E (session=",
                      wb.sessions[sidx].external_session_id[..],
                      ", in=", wb.sessions[sidx].input_tokens, ", out=", wb.sessions[sidx].output_tokens, ")\n"));
        }

        if wb.env.harnesses[1].available {
            assert(kcode_workbench::new_session(wb, kcode_model::HARNESS_CODEX));
            let cidx = kcode_workbench::active_target_session(wb);
            wb.sessions[cidx].k_first = false;
            assert(kcode_workbench::send_prompt(wb, "Reply with exactly one word: KCODE_CODEX_OK", 600));
            for _ in 6000 {
                let _ = kcode_workbench::pump(wb, 650);
                if !wb.sessions[cidx].running { break; }
                sleep_ms(10);
            }
            assert(!wb.sessions[cidx].running);
            var saw_codex_text = false;
            for it in wb.items {
                if it.session_id[..] == wb.sessions[cidx].id[..] && it.role == kcode_model::ROLE_ASSISTANT && it.text.len > 0 {
                    saw_codex_text = true;
                }
            }
            assert(wb.sessions[cidx].external_session_id.len > 0 && saw_codex_text);
            let codex_tid = wb.sessions[cidx].external_session_id;
            // Turn 2: verify real Codex CLI `exec resume <thread_id>` continuity
            assert(kcode_workbench::send_prompt(wb, "Reply with exactly one word: KCODE_CODEX_RESUME_OK", 700));
            for _ in 6000 {
                let _ = kcode_workbench::pump(wb, 750);
                if !wb.sessions[cidx].running { break; }
                sleep_ms(10);
            }
            assert(!wb.sessions[cidx].running && wb.sessions[cidx].external_session_id[..] == codex_tid[..]);
            print(str("PASS live Codex CLI exec --json + resume E2E (thread=", wb.sessions[cidx].external_session_id[..],
                      ", in=", wb.sessions[cidx].input_tokens, ", out=", wb.sessions[cidx].output_tokens, ")\n"));
        }
    }

    // Phase A + Phase B Workbench Contracts: billetModels persistence, undo/redo,
    // non-destructive `$` skill insert, 2-step delete arming, always-approve, queue edit/remove, activity groups
    assert(kcode_workbench::set_billet_binding(wb, kcode_model::BILLET_B, kcode_model::HARNESS_CODEX, "o3-pro"));
    var jbuf: u8[>..] = [];
    kcode_model::encode_workbench_json(wb.workspaces[..], wb.active_workspace, wb.sessions[..],
        wb.active_session, wb.items[..], wb.billet_overrides, wb.settings, wb.mcp_servers[..], jbuf, wb.billet_models);
    assert(find(jbuf[..], "\"billetModels\"") >= 0 && find(jbuf[..], "o3-pro") >= 0);
    var dec_ws: kcode_model::Workspace[>..] = [];
    var dec_ss: kcode_model::AgentSession[>..] = [];
    var dec_it: kcode_model::TranscriptItem[>..] = [];
    var dec_ov: i32[7] = [-1; 7];
    var dec_set = kcode_model::KCodeSettings { .. };
    var dec_mcp: kcode_model::McpServerConfig[>..] = [];
    var dec_bm: kcode_model::BilletModelSlot[7] = [kcode_model::BilletModelSlot { .. }; 7];
    var dec_aw: i64 = 0;
    var dec_as: i64 = 0;
    assert(kcode_model::decode_workbench_json(jbuf[..], dec_ws, dec_aw, dec_ss, dec_as, dec_it, dec_ov, dec_set, dec_mcp, dec_bm));
    assert(dec_bm[kcode_model::BILLET_B].model[..] == "o3-pro");

    // Chat undo / redo ring
    kcode_model::copy4096(wb.chat_input, "first draft");
    wb.chat_cursor = -1;
    kcode_workbench::chat_undo_push(wb);
    kcode_model::copy4096(wb.chat_input, "second draft");
    assert(kcode_workbench::chat_undo_apply(wb, false));
    assert(wb.chat_input[..] == "first draft");
    assert(kcode_workbench::chat_undo_apply(wb, true));
    assert(wb.chat_input[..] == "second draft");

    // Non-destructive `$` skill token replacement
    kcode_model::copy4096(wb.chat_input, "fix auth $k-p quickly");
    wb.chat_cursor = 13;
    assert(kcode_workbench::insert_skill_token(wb, 2, false));
    assert(find(wb.chat_input[..], "fix auth ") >= 0 && find(wb.chat_input[..], "$k-plan ") >= 0 && find(wb.chat_input[..], "quickly") >= 0);

    // Two-step destructive confirmation arming & expiry
    assert(!kcode_workbench::arm_or_confirm_delete(wb, kcode_workbench::CONFIRM_SESSION, 0, 1000));
    assert(kcode_workbench::is_confirm_armed(wb, kcode_workbench::CONFIRM_SESSION, 0, 2000));
    assert(!kcode_workbench::is_confirm_armed(wb, kcode_workbench::CONFIRM_SESSION, 0, 9000));
    assert(kcode_workbench::arm_or_confirm_delete(wb, kcode_workbench::CONFIRM_SESSION, 0, 2000));
    assert(wb.confirm_kind == kcode_workbench::CONFIRM_NONE);

    // Session-scoped Always-Approve auto-approves subsequent approval requests
    let aa_sidx = kcode_workbench::active_target_session(wb);
    var aa_ev = kcode_model::StreamEvent { kind: kcode_model::EVT_APPROVAL_REQUEST, .. };
    kcode_model::copy128(aa_ev.request_id, "req-aa-1");
    kcode_model::copy64(aa_ev.tool_name, "Bash");
    kcode_model::copy256(aa_ev.tool_summary, "k check");
    kcode_workbench::apply_stream_event(wb, aa_sidx, aa_ev, 2100);
    assert(wb.approvals.len == 1);
    assert(kcode_workbench::approve_always_session(wb, aa_sidx, 2105));
    assert(wb.approvals.len == 0 && wb.sessions[aa_sidx].auto_approve_session);
    kcode_model::copy128(aa_ev.request_id, "req-aa-2");
    kcode_workbench::apply_stream_event(wb, aa_sidx, aa_ev, 2110);
    assert(wb.approvals.len == 0);

    // Queue tray edit & remove + activity group toggle
    var qtmp = kcode_model::QueuedPrompt { .. };
    kcode_model::copy64(qtmp.session_id, wb.sessions[aa_sidx].id[..]);
    kcode_model::copy4096(qtmp.text, "queued alpha");
    wb.queued_prompts.push(qtmp);
    kcode_model::copy4096(qtmp.text, "queued beta");
    wb.queued_prompts.push(qtmp);
    assert(kcode_workbench::edit_queued_prompt(wb, 0));
    assert(wb.chat_input[..] == "queued alpha" && wb.queued_prompts.len == 1);
    assert(kcode_workbench::remove_queued_prompt(wb, 0) && wb.queued_prompts.len == 0);
    assert(kcode_workbench::toggle_activity_group(wb, 0) && wb.activity_expanded[0]);

    // KCode Redesign domain & workbench checks: palette scopes, PR filters, billet metadata, bulk archived clear
    assert(kcode_model::clamp_palette_scope(-1) == kcode_model::PALETTE_SCOPE_ALL);
    assert(kcode_model::clamp_palette_scope(99) == kcode_model::PALETTE_SCOPE_ALL);
    assert(kcode_model::clamp_palette_scope(kcode_model::PALETTE_SCOPE_SETTINGS) == kcode_model::PALETTE_SCOPE_SETTINGS);
    assert(kcode_model::next_palette_scope(kcode_model::PALETTE_SCOPE_SETTINGS) == kcode_model::PALETTE_SCOPE_ALL);
    assert(kcode_model::clamp_pr_filter(-1) == kcode_model::PR_FILTER_ALL);
    assert(kcode_model::clamp_pr_filter(kcode_model::PR_FILTER_MINE) == kcode_model::PR_FILTER_MINE);
    assert(kcode_model::clamp_pr_filter(9) == kcode_model::PR_FILTER_ALL);
    assert(kcode_model::billet_capability_label(kcode_model::BILLET_O, true).len > 0);
    assert(kcode_model::billet_flow_label(kcode_model::BILLET_B, false).len > 0);
    assert(kcode_workbench::new_session(wb, kcode_model::HARNESS_CLAUDE));
    let arch_idx = wb.sessions.len - 1;
    wb.sessions[arch_idx].archived = true;
    assert(kcode_workbench::clear_archived_sessions(wb) >= 1);

    // V2 checks: nav history overflow-safety, open session tabs, multi-terminal tabs
    assert(!kcode_model::can_nav_forward(2147483647, 2));
    assert(kcode_model::clamp_term_tab(-1, 2) == 0 && kcode_model::clamp_term_tab(5, 2) == 1);
    wb.nav_history.clear();
    wb.nav_cursor = -1;
    kcode_workbench::nav_record(wb, 0, 0, "s-a");
    kcode_workbench::nav_record(wb, 1, 0, "");
    kcode_workbench::nav_record(wb, 2, kcode_model::SET_TAB_GITHUB, "");
    assert(wb.nav_history.len == 3 && wb.nav_cursor == 2);
    assert(kcode_workbench::nav_go_back(wb) && wb.pr_page_open && wb.nav_cursor == 1);
    assert(kcode_workbench::nav_go_forward(wb) && wb.settings_open && wb.settings_tab == kcode_model::SET_TAB_GITHUB);
    wb.open_session_tabs.clear();
    kcode_workbench::touch_open_session_tab(wb, wb.sessions[0].id[..]);
    if wb.sessions.len > 1 {
        kcode_workbench::touch_open_session_tab(wb, wb.sessions[1].id[..]);
        assert(wb.open_session_tabs.len == 2);
        assert(kcode_workbench::close_open_session_tab(wb, 1) && wb.open_session_tabs.len == 1);
    }
    let old_tc = wb.term_tab_count;
    assert(kcode_workbench::term_tab_new(wb) && wb.term_tab_count == old_tc + 1 && wb.active_term_tab == old_tc);
    assert(kcode_workbench::term_tab_select(wb, 0) && wb.active_term_tab == 0);
    assert(kcode_workbench::term_tab_close(wb, 1) && wb.term_tab_count == old_tc);

    let _ = os::delete_file(state_file);
    print("PASS kcode_workbench_test (bidi Claude, Codex, PTY, concurrent pool, queue, approvals, worktrees, k verify, persistence)\n");
}
