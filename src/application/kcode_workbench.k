// Pure-K KCode Application Layer: unified workbench state & use-case controller
// for KChat's Work page. Orchestrates multi-workspace sessions, a concurrent
// multi-session agent pool (up to 6 live Claude/Codex/OpenCode/Custom agents),
// split-pane live chat, bidirectional live steer & follow-up prompt queues,
// interactive tool-approval cards, real POSIX PTY terminal, structured Git
// worktrees/status/diff/history, files & search, 7-billet command orchestration,
// 13 built-in tactical skills, and live K toolchain + `k lsp` checks.

namespace kcode_workbench;

import std;
import os;
import src.domain.kcode_model;
import src.domain.workspace_motion;
import src.infrastructure.kcode_pty;
import src.infrastructure.kcode_runtime;

struct TermHistEntry {
    cmd: u8[..256] = "",
}

struct PromptHistEntry {
    text: u8[..1024] = "",
}

struct ChatUndoEntry {
    text:   u8[..4096] = "",
    cursor: i64        = 0,
}

const CONFIRM_NONE:      i32 = 0;
const CONFIRM_SESSION:   i32 = 1;
const CONFIRM_WORKSPACE: i32 = 2;
const CONFIRM_WORKTREE:  i32 = 3;
const CONFIRM_MCP:       i32 = 4;

// Mutually exclusive Work Popover identifiers
const POP_NONE:         i32 = 0;
const POP_ACCESS:       i32 = 1;
const POP_MODEL:        i32 = 2;
const POP_BRANCH:       i32 = 3;
const POP_GOAL:         i32 = 4;
const POP_PLUS_MENU:    i32 = 5;
const POP_SIDEBAR_OPTS: i32 = 6;
const POP_SESSION_MENU: i32 = 7;
const POP_BILLET_EDIT:  i32 = 8;
const POP_CONTEXT_MENU: i32 = 9;

struct NavEntry {
    kind: i32 = 0, // 0=chat, 1=prs, 2=settings
    arg:  i32 = 0,
    sid:  u8[..64] = "",
}

struct TermTabSlot {
    title:  u8[..32] = "Terminal",
    output: u8[..8192] = "",
}

struct OpenSessionTab {
    sid: u8[..64] = "",
}

root struct Workbench {
    initialized:           bool                              = false,
    active_tab:            i32                               = kcode_model::TAB_CHAT,
    inspector_open:        bool                              = false,
    inspector_tab:         i32                               = kcode_model::TAB_GIT,
    inspector_width:       f32                               = 420.0,
    workspace_panel_progress: i32                           = 0,
    workspace_panel_kind:     i32                           = 0, // 0=none, 1=settings, 2=inspector
    workspace_panel_last_ms:  i64                           = 0,
    resizing_inspector:    bool                              = false,
    hover_inspector_split: bool                              = false,
    settings_open:         bool                              = false,
    settings_tab:          i32                               = kcode_model::SET_TAB_GENERAL,
    settings_query:        u8[..128]                         = "",
    sidebar_collapsed:     bool                              = false,
    sidebar_search_open:   bool                              = false,
    sidebar_grouped:       bool                              = true,
    collapsed_ws:          bool[24]                          = [false; 24],
    open_popover:          i32                               = POP_NONE,
    popover_target_idx:    i64                               = -1,
    thread_filter:         i32                               = kcode_model::THREAD_FILTER_ALL,
    thread_query:          u8[..128]                         = "",
    show_ws_switcher:      bool                              = false,
    show_skill_picker:     bool                              = false,
    show_harness_bar:      bool                              = false,
    renaming_session:      bool                              = false,
    rename_input:          u8[..128]                         = "",
    git_subtab:            i32                               = kcode_model::GIT_TAB_CHANGES,
    git_commit_msg:        u8[..256]                         = "",
    transcript_find_open:  bool                              = false,
    transcript_find_query: u8[..128]                         = "",
    state_path:            u8[..1024]                        = "",
    env:                   kcode_runtime::ToolEnv            = kcode_runtime::ToolEnv { .. },
    settings:              kcode_model::KCodeSettings        = kcode_model::KCodeSettings { .. },
    mcp_servers:           kcode_model::McpServerConfig[>..] = [],
    mcp_name_input:        u8[..64]                          = "",
    mcp_target_input:      u8[..512]                         = "",
    mcp_args_input:        u8[..512]                         = "",
    mcp_transport_input:   i32                               = kcode_model::MCP_STDIO,

    // Multi-workspace & multi-session state
    workspaces:            kcode_model::Workspace[>..]       = [],
    active_workspace:      i64                               = 0,
    sessions:              kcode_model::AgentSession[>..]    = [],
    active_session:        i64                               = 0,
    split_chat_open:       bool                              = false,
    secondary_session:     i64                               = -1,
    focused_pane:          i32                               = 0,
    items:                 kcode_model::TranscriptItem[>..]  = [],
    next_id_seq:           i64                               = 1,
    billet_overrides:      i32[7]                            = [-1; 7],
    billet_models:         kcode_model::BilletModelSlot[7]   = [kcode_model::BilletModelSlot { .. }; 7],
    billet_model_input:    u8[..128]                         = "",
    attachments:           kcode_model::WorkAttachment[>..]  = [],
    prompt_history:        PromptHistEntry[>..]              = [],
    prompt_hist_cursor:    i64                               = -1,
    prompt_draft_saved:    u8[..4096]                        = "",
    chat_undo_ring:        ChatUndoEntry[16]                 = [ChatUndoEntry { .. }; 16],
    chat_undo_count:       i32                               = 0,
    chat_undo_pos:         i32                               = 0,
    transcript_detached:     bool                            = false,
    transcript_detached_sec: bool                            = false,
    scroll_bottom_req:     bool                              = false,
    completion_idx:        i32                               = 0,
    confirm_kind:          i32                               = CONFIRM_NONE,
    confirm_idx:           i64                               = -1,
    confirm_until_ms:      i64                               = 0,
    find_match_idx:        i32                               = 0,
    activity_expanded:     bool[64]                          = [false; 64],
    context_menu_x:        f32                               = 0.0,
    context_menu_y:        f32                               = 0.0,
    context_menu_kind:     i32                               = 0,
    context_menu_idx:      i64                               = -1,
    tooltip_id:            i64                               = 0,
    tooltip_x:             f32                               = 0.0,
    tooltip_y:             f32                               = 0.0,
    cmd_palette_open:      bool                              = false,
    cmd_palette_query:     u8[..128]                         = "",
    cmd_palette_scope:     i32                               = 0,
    cmd_palette_idx:       i32                               = 0,
    plus_query:            u8[..64]                          = "",
    goal_budget_input:     u8[..32]                          = "",
    pr_page_open:          bool                              = false,
    pr_filter:             i32                               = 2,
    inspector_expanded:    bool                              = false,
    selected_billet:       i32                               = 0,
    mcp_add_open:          bool                              = false,
    model_picker_expanded: bool                              = false,
    sidebar_sort_created:  bool                              = false,
    archived_query:        u8[..128]                         = "",
    github_open_prs_in_app: bool                             = true,
    inspector_home:        bool                              = false,
    open_session_tabs:     OpenSessionTab[>..]               = [],
    nav_history:           NavEntry[>..]                     = [],
    nav_cursor:            i32                               = -1,
    term_tab_count:        i32                               = 1,
    active_term_tab:       i32                               = 0,
    term_tabs:             TermTabSlot[4]                    = [TermTabSlot { .. }; 4],
    open_files:            kcode_model::OpenFileTab[>..]     = [],
    active_file_tab:       i32                               = -1,
    open_file_anchor_line: i64                               = 0,

    // Concurrent multi-session agent pool, live approvals & follow-up queues
    agent_procs:           kcode_runtime::AgentProcess[>..]  = [],
    approvals:             kcode_model::PendingApproval[>..] = [],
    queued_prompts:        kcode_model::QueuedPrompt[>..]    = [],

    // Interactive POSIX PTY + fallback streaming processes
    pty:                   kcode_pty::InteractivePty         = kcode_pty::InteractivePty { .. },
    pty_mode:              bool                              = true,
    term_proc:             kcode_runtime::StreamProcess      = kcode_runtime::StreamProcess { .. },
    toolchain_proc:        kcode_runtime::StreamProcess      = kcode_runtime::StreamProcess { .. },

    // Chat UI input & config
    chat_input:            u8[..4096]                        = "",
    chat_cursor:           i64                               = -1,
    chat_anchor:           i64                               = -1,
    workspace_input:       u8[..1024]                        = "",
    model_input:           u8[..128]                         = "",
    custom_exec:           u8[..512]                         = "",
    custom_args:           u8[..512]                         = "",
    status_banner:         u8[..256]                         = "",
    status_is_error:       bool                              = false,
    show_custom_cfg:       bool                              = false,

    // Files & Search state
    current_dir:           u8[..1024]                        = ".",
    file_entries:          kcode_model::FileEntry[>..]       = [],
    open_file_path:        u8[..1024]                        = "",
    open_file_lang:        u8[..32]                          = "TEXT",
    open_file_editing:     bool                              = false,
    open_file_dirty:       bool                              = false,
    file_query:            u8[..256]                         = "",
    search_hits:           kcode_model::SearchHit[>..]       = [],
    search_active:         bool                              = false,

    // Git & Worktrees & GitHub PRs state
    git_changes:           kcode_model::GitChange[>..]       = [],
    selected_change:       i64                               = -1,
    git_commits:           kcode_model::GitCommit[>..]       = [],
    selected_commit:       i64                               = -1,
    git_query:             u8[..256]                         = "",
    worktrees:             kcode_model::WorktreeItem[>..]    = [],
    worktree_branch_input: u8[..128]                         = "",
    gh_prs:                kcode_model::PullRequestItem[>..] = [],
    selected_pr:           i64                               = -1,
    gh_pr_err:             u8[..256]                         = "",

    // Pending desktop notification / chime event (consumed by main.k)
    notify_pending:        bool                              = false,
    notify_title:          u8[..128]                         = "",
    notify_body:           u8[..256]                         = "",
    notify_kind:           i32                               = 0,

    // Terminal state
    terminal_cwd:          u8[..1024]                        = "",
    terminal_input:        u8[..1024]                        = "",
    terminal_history:      TermHistEntry[>..]                = [],

    // K Toolchain state
    verify_entry:          u8[..512]                         = "main.k",
    has_k_manifest:        bool                              = false,
    verify_summary:        kcode_model::VerifySummary        = kcode_model::VerifySummary { .. },
    toolchain_exit:        i32                               = 0,
    toolchain_done:        bool                              = false,

    // Dynamic heap-backed text buffers
    open_file_body:        u8[>..]                           = [],
    git_diff_text:         u8[>..]                           = [],
    git_branches_text:     u8[>..]                           = [],
    toolchain_output:      u8[>..]                           = [],
    terminal_output:       u8[>..]                           = [],
}

var g_wb = Workbench { .. };

fn ensure_initialized(wb: Workbench&, skip_probe: bool) {
    if wb.initialized { return; }
    var root: u8[>..] = [];
    let _ = cwd(root);
    let _ = init(wb, root[..], "", skip_probe);
}

fn set_status(wb: Workbench&, msg: const u8[:], is_err: bool) {
    kcode_model::copy256(wb.status_banner, msg);
    wb.status_is_error = is_err;
}

fn dir_basename(path: const u8[:], out: u8[..128]&) {
    out.clear();
    var end = path.len;
    while end > 1 && path[end - 1] == '/' { end -= 1; }
    var slash: i64 = -1;
    for i in end {
        if path[i] == '/' { slash = i; }
    }
    let name = if slash >= 0 && slash + 1 < end { path[slash + 1..end] } else { path[..end] };
    kcode_model::copy128(out, name);
}

fn active_root(wb: const Workbench&) -> const u8[:] {
    if wb.active_workspace >= 0 && wb.active_workspace < wb.workspaces.len {
        return wb.workspaces[wb.active_workspace].root_path[..];
    }
    return "";
}

fn workspace_root_by_id(wb: const Workbench&, wid: const u8[:]) -> const u8[:] {
    for i in wb.workspaces.len {
        if wb.workspaces[i].id[..] == wid { return wb.workspaces[i].root_path[..]; }
    }
    return active_root(wb);
}

fn active_workspace_id(wb: const Workbench&) -> const u8[:] {
    if wb.active_workspace >= 0 && wb.active_workspace < wb.workspaces.len {
        return wb.workspaces[wb.active_workspace].id[..];
    }
    return "";
}

fn has_active_session(wb: const Workbench&) -> bool {
    return wb.active_session >= 0 && wb.active_session < wb.sessions.len;
}

fn has_valid_split(wb: const Workbench&) -> bool {
    return wb.split_chat_open &&
           kcode_model::valid_split_secondary(wb.active_session, wb.secondary_session, wb.sessions.len);
}

fn active_target_session(wb: const Workbench&) -> i64 {
    if has_valid_split(wb) && wb.focused_pane == 1 {
        return wb.secondary_session;
    }
    return wb.active_session;
}

fn running_agent_count(wb: const Workbench&) -> i64 {
    return wb.agent_procs.len;
}

fn has_active_background_work(wb: const Workbench&) -> bool {
    return wb.agent_procs.len > 0 || wb.pty.alive || wb.term_proc.running || wb.toolchain_proc.running;
}

fn active_agent_started_ms(wb: const Workbench&, sid: const u8[:]) -> i64 {
    let pidx = find_agent_proc(wb, sid);
    if pidx >= 0 { return wb.agent_procs[pidx].started_ms; }
    return 0;
}

fn clamp_chat_cursor(cursor: i64, len: i64) -> i64
    requires non_neg_len: len >= 0
    ensures in_bounds: result >= 0 && result <= len
    ensures preserves_valid: !(cursor >= 0 && cursor <= len) || result == cursor
{
    if cursor < 0 || cursor > len { return len; }
    return cursor;
}

fn chat_cursor_at(wb: const Workbench&) -> i64 {
    return clamp_chat_cursor(wb.chat_cursor, wb.chat_input.len);
}

fn chat_draft_range(wb: const Workbench&) -> i64, i64 {
    let cur = chat_cursor_at(wb);
    if wb.chat_anchor < 0 { return cur, cur; }
    let anc = if wb.chat_anchor > wb.chat_input.len { wb.chat_input.len } else { wb.chat_anchor };
    if anc < cur { return anc, cur; }
    return cur, anc;
}

fn clear_chat_draft(wb: Workbench&) {
    wb.chat_input.clear();
    wb.chat_cursor = -1;
    wb.chat_anchor = -1;
    wb.prompt_hist_cursor = -1;
}

fn replace_chat_draft(wb: Workbench&, start: i64, end: i64, text: const u8[:]) -> bool {
    let lo = if start < 0 { 0 } else if start > wb.chat_input.len { wb.chat_input.len } else { start };
    let hi = if end < lo { lo } else if end > wb.chat_input.len { wb.chat_input.len } else { end };
    let tail_len = wb.chat_input.len - hi;
    let room = 4096 - lo - tail_len;
    if room < 0 { return false; }
    let take = kcode_model::utf8_prefix(text, room);
    if take == 0 && lo == hi && text.len > 0 { return false; }
    var next: u8[..4096] = "";
    if lo > 0 { next.append(wb.chat_input[..lo]); }
    if take > 0 { next.append(text[..take]); }
    if hi < wb.chat_input.len { next.append(wb.chat_input[hi..]); }
    wb.chat_input = next;
    let new_pos = lo + take;
    wb.chat_cursor = if new_pos >= wb.chat_input.len { -1 } else { new_pos };
    wb.chat_anchor = -1;
    wb.prompt_hist_cursor = -1;
    return true;
}

fn find_agent_proc(wb: const Workbench&, sid: const u8[:]) -> i64 {
    for i in wb.agent_procs.len {
        if wb.agent_procs[i].active && wb.agent_procs[i].session_id[..] == sid {
            return i;
        }
    }
    return -1;
}

fn find_session_approval(wb: const Workbench&, sid: const u8[:]) -> i64 {
    for i in wb.approvals.len {
        if wb.approvals[i].state == kcode_model::APPROVAL_PENDING && wb.approvals[i].session_id[..] == sid {
            return i;
        }
    }
    return -1;
}

fn is_session_bidi_running(wb: const Workbench&, sidx: i64) -> bool {
    if sidx < 0 || sidx >= wb.sessions.len { return false; }
    let pidx = find_agent_proc(wb, wb.sessions[sidx].id[..]);
    return pidx >= 0 && wb.agent_procs[pidx].use_bidi && wb.agent_procs[pidx].bidi.alive;
}

fn default_available_harness(wb: const Workbench&) -> i32 {
    for h in kcode_model::HARNESS_COUNT {
        if wb.env.harnesses[h].available { return h as i32; }
    }
    return kcode_model::HARNESS_CLAUDE;
}

fn resolve_billet_for_wb(wb: const Workbench&, role: i32) -> kcode_model::BilletResolution {
    if !kcode_model::valid_billet(role) {
        return kcode_model::BilletResolution { role: kcode_model::BILLET_O, status: kcode_model::BILLET_STATUS_UNAVAILABLE, harness: kcode_model::HARNESS_AUTO };
    }
    return kcode_model::resolve_billet_8(
        role, wb.billet_overrides[role],
        wb.env.harnesses[0].available, wb.env.harnesses[1].available,
        wb.env.harnesses[2].available, wb.env.harnesses[3].available,
        wb.env.harnesses[4].available, wb.env.harnesses[5].available,
        wb.env.harnesses[6].available, wb.env.harnesses[7].available);
}

fn push_notification(wb: Workbench&, title: const u8[:], body: const u8[:], kind: i32) {
    wb.notify_pending = true;
    kcode_model::copy128(wb.notify_title, title);
    kcode_model::copy256(wb.notify_body, body);
    wb.notify_kind = kind;
}

fn take_notification(wb: Workbench&, out_title: u8[>..]&, out_body: u8[>..]&, out_kind: i32&) -> bool {
    out_title.clear();
    out_body.clear();
    out_kind = 0;
    if !wb.notify_pending { return false; }
    wb.notify_pending = false;
    out_title.append(wb.notify_title[..]);
    out_body.append(wb.notify_body[..]);
    out_kind = wb.notify_kind;
    wb.notify_title.clear();
    wb.notify_body.clear();
    wb.notify_kind = 0;
    return true;
}

fn save_state(wb: const Workbench&) {
    if wb.state_path.len == 0 { return; }
    var encoded: u8[>..] = [];
    kcode_model::encode_workbench_json(
        wb.workspaces[..], wb.active_workspace,
        wb.sessions[..], wb.active_session,
        wb.items[..], wb.billet_overrides,
        wb.settings, wb.mcp_servers[..], encoded, wb.billet_models);
    let _ = kcode_runtime::save_state_file(wb.state_path[..], encoded[..]);
}

fn append_terminal_text(wb: Workbench&, chunk: const u8[:]) {
    if chunk.len == 0 { return; }
    if chunk.len >= kcode_model::MAX_TERMINAL_BYTES {
        let start = chunk.len - kcode_model::MAX_TERMINAL_BYTES;
        wb.terminal_output.clear();
        wb.terminal_output.append(chunk[start..]);
        return;
    }
    let total = wb.terminal_output.len + chunk.len;
    if total > kcode_model::MAX_TERMINAL_BYTES {
        let drop = total - kcode_model::MAX_TERMINAL_BYTES;
        var kept: u8[>..] = [];
        kept.append(wb.terminal_output[drop..]);
        wb.terminal_output.clear();
        wb.terminal_output.append(kept[..]);
    }
    wb.terminal_output.append(chunk);
}

fn append_toolchain_text(wb: Workbench&, chunk: const u8[:]) {
    if chunk.len == 0 { return; }
    let cap: i64 = 32768;
    let room = cap - wb.toolchain_output.len;
    if room <= 0 { return; }
    let take = kcode_model::utf8_prefix(chunk, room);
    if take > 0 { wb.toolchain_output.append(chunk[..take]); }
}

fn detect_k_manifest(wb: Workbench&) {
    let root = active_root(wb);
    if root.len == 0 { wb.has_k_manifest = false; return; }
    wb.has_k_manifest = os::file_exists(str(root, "/k.kcl"));
    if os::file_exists(str(root, "/src/domain/kcode_model.k")) {
        if wb.verify_entry.len == 0 || wb.verify_entry[..] == "main.k" {
            kcode_model::copy512(wb.verify_entry, "src/domain/kcode_model.k");
        }
    } else if os::file_exists(str(root, "/main.k")) {
        kcode_model::copy512(wb.verify_entry, "main.k");
    }
}

fn refresh_files(wb: Workbench&) -> bool {
    let root = active_root(wb);
    if root.len == 0 { return false; }
    let dir = if wb.current_dir.len > 0 { wb.current_dir[..] } else { "." };
    return kcode_runtime::list_directory(root, dir, wb.file_entries);
}

fn refresh_git(wb: Workbench&) -> bool {
    let root = active_root(wb);
    if root.len == 0 { return false; }
    var is_git = false;
    var branch: u8[..128] = "";
    let ok = kcode_runtime::git_refresh(wb.env, root, is_git, branch, wb.git_changes);
    if wb.active_workspace >= 0 && wb.active_workspace < wb.workspaces.len {
        wb.workspaces[wb.active_workspace].is_git = is_git;
        wb.workspaces[wb.active_workspace].branch = branch;
        wb.workspaces[wb.active_workspace].dirty_count = wb.git_changes.len;
    }
    if wb.selected_change >= wb.git_changes.len { wb.selected_change = -1; }
    return ok;
}

fn sync_session_badges(wb: Workbench&, sidx: i64) {
    if sidx < 0 || sidx >= wb.sessions.len { return; }
    let sid = wb.sessions[sidx].id;
    wb.sessions[sidx].has_approval = find_session_approval(wb, sid[..]) >= 0;
    var qc: i32 = 0;
    for q in wb.queued_prompts {
        if q.session_id[..] == sid[..] { qc += 1; }
    }
    wb.sessions[sidx].queued_count = qc;
}

fn remove_agent_proc(wb: Workbench&, idx: i64) {
    if idx < 0 || idx >= wb.agent_procs.len { return; }
    var kept: kcode_runtime::AgentProcess[>..] = [];
    for i in wb.agent_procs.len {
        if i != idx { kept.push(wb.agent_procs[i]); }
    }
    wb.agent_procs.clear();
    for p in kept { wb.agent_procs.push(p); }
}

fn clear_session_approvals(wb: Workbench&, sid: const u8[:]) {
    var kept: kcode_model::PendingApproval[>..] = [];
    for a in wb.approvals {
        if a.session_id[..] != sid { kept.push(a); }
    }
    wb.approvals.clear();
    for a in kept { wb.approvals.push(a); }
}

fn clear_session_queue(wb: Workbench&, sid: const u8[:]) {
    var kept: kcode_model::QueuedPrompt[>..] = [];
    for q in wb.queued_prompts {
        if q.session_id[..] != sid { kept.push(q); }
    }
    wb.queued_prompts.clear();
    for q in kept { wb.queued_prompts.push(q); }
}

fn pop_session_queued_prompt(wb: Workbench&, sid: const u8[:], out_prompt: u8[>..]&) -> bool {
    out_prompt.clear();
    var popped = false;
    var kept: kcode_model::QueuedPrompt[>..] = [];
    for q in wb.queued_prompts {
        if !popped && q.session_id[..] == sid {
            out_prompt.append(q.text[..]);
            popped = true;
        } else {
            kept.push(q);
        }
    }
    wb.queued_prompts.clear();
    for q in kept { wb.queued_prompts.push(q); }
    return popped;
}

fn ensure_session_for_workspace(wb: Workbench&) {
    let wid = active_workspace_id(wb);
    if wid.len == 0 { return; }
    if has_active_session(wb) && wb.sessions[wb.active_session].workspace_id[..] == wid {
        wb.sessions[wb.active_session].unread = false;
        return;
    }
    var i = wb.sessions.len - 1;
    while i >= 0 {
        if wb.sessions[i].workspace_id[..] == wid {
            wb.active_session = i;
            wb.sessions[i].unread = false;
            kcode_model::copy128(wb.model_input, wb.sessions[i].model[..]);
            if wb.secondary_session == i { wb.split_chat_open = false; wb.secondary_session = -1; wb.focused_pane = 0; }
            return;
        }
        i -= 1;
    }
    let _ = new_session(wb, default_available_harness(wb));
}

fn touch_open_session_tab(wb: Workbench&, sid: const u8[:]) {
    if sid.len == 0 { return; }
    for i in wb.open_session_tabs.len {
        if wb.open_session_tabs[i].sid[..] == sid { return; }
    }
    if wb.open_session_tabs.len >= kcode_model::MAX_OPEN_SESSION_TABS {
        var next: OpenSessionTab[>..] = [];
        for i in 1..wb.open_session_tabs.len { next.push(wb.open_session_tabs[i]); }
        wb.open_session_tabs.clear();
        for t in next { wb.open_session_tabs.push(t); }
    }
    var nt = OpenSessionTab { .. };
    kcode_model::copy64(nt.sid, sid);
    wb.open_session_tabs.push(nt);
}

fn close_open_session_tab(wb: Workbench&, slot: i64) -> bool {
    if slot < 0 || slot >= wb.open_session_tabs.len { return false; }
    let closed_sid = wb.open_session_tabs[slot].sid;
    var next: OpenSessionTab[>..] = [];
    for i in wb.open_session_tabs.len {
        if i != slot { next.push(wb.open_session_tabs[i]); }
    }
    wb.open_session_tabs.clear();
    for t in next { wb.open_session_tabs.push(t); }
    if has_active_session(wb) && wb.sessions[wb.active_session].id[..] == closed_sid[..] && wb.open_session_tabs.len > 0 {
        let fallback_sid = wb.open_session_tabs[wb.open_session_tabs.len - 1].sid;
        for si in wb.sessions.len {
            if wb.sessions[si].id[..] == fallback_sid[..] {
                wb.active_session = si;
                break;
            }
        }
    }
    return true;
}

// Keep the workspace drawer mounted while it settles out so the close gesture
// has the same spatial continuity as the open gesture. The progress domain is
// integer milli-units so the contract can be checked by K's builtin prover.
fn tick_workspace_panel(wb: Workbench&, now_ms: i64, reduced_motion: bool) -> bool
    requires now_nonnegative: now_ms >= 0
{
    wb.workspace_panel_progress = workspace_motion::clamp_milli(wb.workspace_panel_progress);
    let target_open = wb.inspector_open;
    if target_open {
        wb.workspace_panel_kind = 2;
    }
    if wb.workspace_panel_last_ms <= 0 {
        wb.workspace_panel_last_ms = now_ms;
        wb.workspace_panel_progress = 0;
        if !target_open { wb.workspace_panel_kind = 0; }
        return target_open;
    }
    let raw_dt = now_ms - wb.workspace_panel_last_ms;
    wb.workspace_panel_last_ms = now_ms;
    let dt: i32 = if raw_dt < 1 { 1 } else if raw_dt > 32 { 32 } else { raw_dt as! i32 };
    let next = workspace_motion::clamp_milli(workspace_motion::step_progress(wb.workspace_panel_progress, target_open, dt, 180, 140, reduced_motion));
    if next == wb.workspace_panel_progress { return false; }
    wb.workspace_panel_progress = next;
    if next == 0 && !target_open { wb.workspace_panel_kind = 0; }
    return true;
}

fn nav_record(wb: Workbench&, kind: i32, arg: i32, sid: const u8[:]) {
    if wb.nav_cursor >= 0 && wb.nav_cursor < wb.nav_history.len {
        let cur = wb.nav_history[wb.nav_cursor];
        if cur.kind == kind && cur.arg == arg && cur.sid[..] == sid { return; }
        if (wb.nav_cursor as i64) + 1 < wb.nav_history.len {
            var trimmed: NavEntry[>..] = [];
            for i in (wb.nav_cursor as i64) + 1 { trimmed.push(wb.nav_history[i]); }
            wb.nav_history.clear();
            for e in trimmed { wb.nav_history.push(e); }
        }
    }
    if wb.nav_history.len >= kcode_model::MAX_NAV_HISTORY {
        var shifted: NavEntry[>..] = [];
        for i in 1..wb.nav_history.len { shifted.push(wb.nav_history[i]); }
        wb.nav_history.clear();
        for e in shifted { wb.nav_history.push(e); }
    }
    var ne = NavEntry { kind: kind, arg: arg, .. };
    kcode_model::copy64(ne.sid, sid);
    wb.nav_history.push(ne);
    wb.nav_cursor = (wb.nav_history.len - 1) as i32;
}

fn apply_nav_entry(wb: Workbench&, e: const NavEntry&) {
    close_all_popovers(wb);
    wb.cmd_palette_open = false;
    if e.kind == 1 {
        wb.settings_open = false;
        wb.pr_page_open = true;
    } else if e.kind == 2 {
        wb.settings_open = true;
        wb.pr_page_open = false;
        wb.settings_tab = kcode_model::clamp_settings_tab(e.arg);
    } else {
        wb.settings_open = false;
        wb.pr_page_open = false;
        wb.active_tab = kcode_model::TAB_CHAT;
        if e.sid.len > 0 {
            for si in wb.sessions.len {
                if wb.sessions[si].id[..] == e.sid[..] {
                    wb.active_session = si;
                    break;
                }
            }
        }
    }
}

fn nav_go_back(wb: Workbench&) -> bool {
    let n = wb.nav_history.len as i32;
    if n <= 0 || n > kcode_model::MAX_NAV_HISTORY { return false; }
    if !kcode_model::can_nav_back(wb.nav_cursor, n) { return false; }
    wb.nav_cursor -= 1;
    let e = wb.nav_history[wb.nav_cursor];
    apply_nav_entry(wb, e);
    return true;
}

fn nav_go_forward(wb: Workbench&) -> bool {
    let n = wb.nav_history.len as i32;
    if n <= 0 || n > kcode_model::MAX_NAV_HISTORY { return false; }
    if !kcode_model::can_nav_forward(wb.nav_cursor, n) { return false; }
    wb.nav_cursor += 1;
    let e = wb.nav_history[wb.nav_cursor];
    apply_nav_entry(wb, e);
    return true;
}

fn sync_active_term_save(wb: Workbench&) {
    let cnt = if wb.term_tab_count < 1 { 1 } else if wb.term_tab_count > kcode_model::MAX_TERM_TABS { kcode_model::MAX_TERM_TABS } else { wb.term_tab_count };
    let idx = kcode_model::clamp_term_tab(wb.active_term_tab, cnt);
    kcode_model::copy8192(wb.term_tabs[idx].output, wb.terminal_output[..]);
}

fn term_tab_select(wb: Workbench&, idx: i32) -> bool {
    let cnt = if wb.term_tab_count < 1 { 1 } else if wb.term_tab_count > kcode_model::MAX_TERM_TABS { kcode_model::MAX_TERM_TABS } else { wb.term_tab_count };
    let next = kcode_model::clamp_term_tab(idx, cnt);
    if next == wb.active_term_tab { return false; }
    sync_active_term_save(wb);
    wb.active_term_tab = next;
    wb.terminal_output.clear();
    wb.terminal_output.append(wb.term_tabs[next].output[..]);
    return true;
}

fn term_tab_new(wb: Workbench&) -> bool {
    let cnt = if wb.term_tab_count < 1 { 1 } else if wb.term_tab_count > kcode_model::MAX_TERM_TABS { kcode_model::MAX_TERM_TABS } else { wb.term_tab_count };
    if cnt >= kcode_model::MAX_TERM_TABS { return false; }
    sync_active_term_save(wb);
    wb.term_tab_count = cnt + 1;
    wb.active_term_tab = cnt;
    wb.term_tabs[cnt].output.clear();
    kcode_model::copy32(wb.term_tabs[cnt].title, str("Terminal #", cnt + 1));
    wb.terminal_output.clear();
    return true;
}

fn term_tab_close(wb: Workbench&, idx: i32) -> bool {
    let cnt = if wb.term_tab_count < 1 { 1 } else if wb.term_tab_count > kcode_model::MAX_TERM_TABS { kcode_model::MAX_TERM_TABS } else { wb.term_tab_count };
    if cnt <= 1 || idx < 0 || idx >= cnt { return false; }
    sync_active_term_save(wb);
    var i = idx;
    while i + 1 < cnt {
        wb.term_tabs[i] = wb.term_tabs[i + 1];
        i += 1;
    }
    wb.term_tabs[cnt - 1] = TermTabSlot { .. };
    wb.term_tab_count = cnt - 1;
    wb.active_term_tab = kcode_model::clamp_term_tab(wb.active_term_tab, wb.term_tab_count);
    wb.terminal_output.clear();
    wb.terminal_output.append(wb.term_tabs[wb.active_term_tab].output[..]);
    return true;
}

fn new_session(wb: Workbench&, harness: i32) -> bool {
    let wid = active_workspace_id(wb);
    if wid.len == 0 || wb.sessions.len >= kcode_model::MAX_SESSIONS { return false; }
    let h = if kcode_model::valid_harness(harness) { harness } else { default_available_harness(wb) };
    var s = kcode_model::AgentSession {
        harness:     h,
        access_mode: wb.settings.default_access_mode,
        effort:      wb.settings.default_effort,
        k_first:     wb.settings.default_k_first,
        ..
    };
    wb.next_id_seq += 1;
    kcode_model::copy64(s.id, str("sess-", wb.next_id_seq));
    kcode_model::copy64(s.workspace_id, wid);
    kcode_model::copy128(s.title, str("Chat #", wb.next_id_seq));
    wb.sessions.push(s);
    let new_idx = wb.sessions.len - 1;
    if wb.split_chat_open && wb.focused_pane == 1 {
        wb.secondary_session = new_idx;
    } else {
        wb.active_session = new_idx;
    }
    let nsid = wb.sessions[new_idx].id;
    touch_open_session_tab(wb, nsid[..]);
    nav_record(wb, 0, 0, nsid[..]);
    wb.model_input.clear();
    save_state(wb);
    return true;
}

fn select_session(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.sessions.len { return false; }
    if wb.split_chat_open && wb.focused_pane == 1 && idx != wb.active_session {
        wb.secondary_session = idx;
        wb.sessions[idx].unread = false;
        kcode_model::copy128(wb.model_input, wb.sessions[idx].model[..]);
        save_state(wb);
        return true;
    }
    wb.active_session = idx;
    wb.sessions[idx].unread = false;
    for wi in wb.workspaces.len {
        if wb.workspaces[wi].id[..] == wb.sessions[idx].workspace_id[..] {
            if wb.active_workspace != wi {
                wb.active_workspace = wi;
                kcode_model::copy1024(wb.workspace_input, wb.workspaces[wi].root_path[..]);
            }
            break;
        }
    }
    if wb.secondary_session == idx {
        // Pick another session for secondary or close split cleanly
        var alt: i64 = -1;
        for i in wb.sessions.len {
            if i != idx { alt = i; break; }
        }
        wb.secondary_session = alt;
        if alt < 0 { wb.split_chat_open = false; wb.focused_pane = 0; }
    }
    let ssid = wb.sessions[idx].id;
    touch_open_session_tab(wb, ssid[..]);
    nav_record(wb, 0, 0, ssid[..]);
    kcode_model::copy128(wb.model_input, wb.sessions[idx].model[..]);
    save_state(wb);
    return true;
}

fn toggle_split_chat(wb: Workbench&) -> bool {
    if wb.split_chat_open {
        wb.split_chat_open = false;
        wb.focused_pane = 0;
        if has_active_session(wb) {
            kcode_model::copy128(wb.model_input, wb.sessions[wb.active_session].model[..]);
        }
        return true;
    }
    if !has_active_session(wb) { return false; }
    // Ensure at least 2 sessions exist so split chat works in 1 click
    if wb.sessions.len < 2 {
        let prev_active = wb.active_session;
        let _ = new_session(wb, wb.sessions[prev_active].harness);
        wb.secondary_session = wb.active_session;
        wb.active_session = prev_active;
    } else if !kcode_model::valid_split_secondary(wb.active_session, wb.secondary_session, wb.sessions.len) {
        let wid = active_workspace_id(wb);
        var chosen: i64 = -1;
        var i = wb.sessions.len - 1;
        while i >= 0 {
            if i != wb.active_session && wb.sessions[i].workspace_id[..] == wid {
                chosen = i;
                break;
            }
            i -= 1;
        }
        if chosen < 0 {
            for j in wb.sessions.len {
                if j != wb.active_session { chosen = j; break; }
            }
        }
        wb.secondary_session = chosen;
    }
    if kcode_model::valid_split_secondary(wb.active_session, wb.secondary_session, wb.sessions.len) {
        wb.split_chat_open = true;
        wb.sessions[wb.secondary_session].unread = false;
        return true;
    }
    return false;
}

fn cycle_secondary_session(wb: Workbench&) -> bool {
    if !wb.split_chat_open || wb.sessions.len < 2 { return false; }
    let start = if wb.secondary_session >= 0 { wb.secondary_session } else { 0 };
    for step in 1..wb.sessions.len {
        let cand = (start + step) % wb.sessions.len;
        if cand != wb.active_session {
            wb.secondary_session = cand;
            wb.sessions[cand].unread = false;
            if wb.focused_pane == 1 {
                kcode_model::copy128(wb.model_input, wb.sessions[cand].model[..]);
            }
            return true;
        }
    }
    return false;
}

fn focus_pane(wb: Workbench&, pane: i32) {
    if pane == 1 && has_valid_split(wb) {
        wb.focused_pane = 1;
        wb.sessions[wb.secondary_session].unread = false;
        kcode_model::copy128(wb.model_input, wb.sessions[wb.secondary_session].model[..]);
    } else {
        wb.focused_pane = 0;
        if has_active_session(wb) {
            wb.sessions[wb.active_session].unread = false;
            kcode_model::copy128(wb.model_input, wb.sessions[wb.active_session].model[..]);
        }
    }
}

fn delete_session(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.sessions.len { return false; }
    if wb.sessions[idx].running {
        let _ = stop_session_agent(wb, idx);
    }
    var sid: u8[..64] = wb.sessions[idx].id;
    clear_session_approvals(wb, sid[..]);
    clear_session_queue(wb, sid[..]);

    var kept_items: kcode_model::TranscriptItem[>..] = [];
    for it in wb.items {
        if it.session_id[..] != sid[..] { kept_items.push(it); }
    }
    wb.items.clear();
    for it in kept_items { wb.items.push(it); }

    var kept_sess: kcode_model::AgentSession[>..] = [];
    for i in wb.sessions.len {
        if i != idx { kept_sess.push(wb.sessions[i]); }
    }
    wb.sessions.clear();
    for s in kept_sess { wb.sessions.push(s); }

    if wb.active_session >= wb.sessions.len { wb.active_session = wb.sessions.len - 1; }
    if wb.active_session < 0 { wb.active_session = 0; }
    if wb.secondary_session == idx || wb.secondary_session >= wb.sessions.len || wb.secondary_session == wb.active_session {
        wb.split_chat_open = false;
        wb.secondary_session = -1;
        wb.focused_pane = 0;
    } else if wb.secondary_session > idx {
        wb.secondary_session -= 1;
    }
    ensure_session_for_workspace(wb);
    save_state(wb);
    return true;
}

fn clear_active_session(wb: Workbench&) -> bool {
    let sidx = active_target_session(wb);
    if sidx < 0 || sidx >= wb.sessions.len { return false; }
    if wb.sessions[sidx].running { let _ = stop_session_agent(wb, sidx); }
    let sid = wb.sessions[sidx].id;
    clear_session_approvals(wb, sid[..]);
    clear_session_queue(wb, sid[..]);
    var kept: kcode_model::TranscriptItem[>..] = [];
    for it in wb.items {
        if it.session_id[..] != sid[..] { kept.push(it); }
    }
    wb.items.clear();
    for it in kept { wb.items.push(it); }
    wb.sessions[sidx].external_session_id.clear();
    wb.sessions[sidx].input_tokens = 0;
    wb.sessions[sidx].output_tokens = 0;
    wb.sessions[sidx].cost_micro_usd = 0;
    wb.sessions[sidx].streamed_text = false;
    wb.sessions[sidx].unread = false;
    wb.sessions[sidx].has_approval = false;
    wb.sessions[sidx].queued_count = 0;
    save_state(wb);
    return true;
}

fn init(wb: Workbench&, initial_root: const u8[:], state_path_override: const u8[:], skip_probe: bool) -> bool {
    stop_all_agents(wb);
    close_pty(wb);
    let _ = kcode_runtime::stop_stream_proc(wb.term_proc);
    let _ = kcode_runtime::stop_stream_proc(wb.toolchain_proc);

    wb.initialized = false;
    wb.active_tab = kcode_model::TAB_CHAT;
    wb.inspector_open = false;
    wb.inspector_tab = kcode_model::TAB_GIT;
    wb.workspace_panel_progress = 0;
    wb.workspace_panel_kind = 0;
    wb.workspace_panel_last_ms = 0;
    wb.settings_open = false;
    wb.settings_tab = kcode_model::SET_TAB_GENERAL;
    wb.sidebar_collapsed = false;
    wb.thread_filter = kcode_model::THREAD_FILTER_ALL;
    wb.thread_query.clear();
    wb.show_ws_switcher = false;
    wb.show_skill_picker = false;
    wb.show_harness_bar = false;
    wb.renaming_session = false;
    wb.rename_input.clear();
    wb.git_subtab = kcode_model::GIT_TAB_CHANGES;
    wb.settings = kcode_model::KCodeSettings { .. };
    kcode_model::default_mcp_presets(wb.mcp_servers);
    wb.mcp_name_input.clear();
    wb.mcp_target_input.clear();
    wb.mcp_args_input.clear();
    wb.mcp_transport_input = kcode_model::MCP_STDIO;
    wb.workspaces.clear();
    wb.sessions.clear();
    wb.items.clear();
    wb.agent_procs.clear();
    wb.approvals.clear();
    wb.queued_prompts.clear();
    wb.file_entries.clear();
    wb.search_hits.clear();
    wb.git_changes.clear();
    wb.git_commits.clear();
    wb.worktrees.clear();
    wb.worktree_branch_input.clear();
    wb.gh_prs.clear();
    wb.selected_pr = -1;
    wb.gh_pr_err.clear();
    wb.notify_pending = false;
    wb.notify_title.clear();
    wb.notify_body.clear();
    wb.notify_kind = 0;
    wb.terminal_history.clear();
    wb.open_file_body.clear();
    wb.git_diff_text.clear();
    wb.git_branches_text.clear();
    wb.toolchain_output.clear();
    wb.terminal_output.clear();
    wb.billet_overrides = [-1; 7];
    wb.active_workspace = 0;
    wb.active_session = 0;
    wb.split_chat_open = false;
    wb.secondary_session = -1;
    wb.focused_pane = 0;
    wb.pty_mode = true;
    wb.next_id_seq = 1;
    wb.status_banner.clear();
    wb.status_is_error = false;
    if state_path_override.len > 0 {
        kcode_model::copy1024(wb.state_path, state_path_override);
    } else if !skip_probe {
        var sp: u8[>..] = [];
        if kcode_runtime::default_state_path(sp) { kcode_model::copy1024(wb.state_path, sp[..]); }
    } else {
        wb.state_path.clear();
    }

    if !skip_probe {
        kcode_runtime::discover_environment(wb.env, wb.custom_exec[..]);
    }

    if wb.state_path.len > 0 {
        var raw: u8[>..] = [];
        if kcode_runtime::load_state_file(wb.state_path[..], raw) {
            let _ = kcode_model::decode_workbench_json(
                raw[..], wb.workspaces, wb.active_workspace,
                wb.sessions, wb.active_session, wb.items, wb.billet_overrides,
                wb.settings, wb.mcp_servers, wb.billet_models);
            wb.next_id_seq = wb.sessions.len + wb.workspaces.len + 1;
        }
    }
    if wb.mcp_servers.len == 0 {
        kcode_model::default_mcp_presets(wb.mcp_servers);
    }

    var valid_ws: kcode_model::Workspace[>..] = [];
    for w in wb.workspaces {
        if os::is_dir(w.root_path[..]) { valid_ws.push(w); }
    }
    wb.workspaces.clear();
    for w in valid_ws { wb.workspaces.push(w); }

    var root_buf: u8[>..] = [];
    if initial_root.len > 0 && initial_root != "/" && os::is_dir(initial_root) {
        root_buf.append(initial_root);
    } else {
        var cur_d: u8[>..] = [];
        let _ = cwd(cur_d);
        if cur_d.len > 0 && cur_d[..] != "/" && os::is_dir(cur_d[..]) {
            root_buf.append(cur_d[..]);
        } else {
            let _ = env("HOME", root_buf);
        }
    }
    if wb.workspaces.len == 0 && root_buf.len > 0 && kcode_model::is_valid_abs_dir_path(root_buf[..]) {
        var w = kcode_model::Workspace { .. };
        kcode_model::copy64(w.id, "ws-1");
        dir_basename(root_buf[..], w.name);
        kcode_model::copy1024(w.root_path, root_buf[..]);
        wb.workspaces.push(w);
        wb.active_workspace = 0;
    }
    if wb.active_workspace < 0 || wb.active_workspace >= wb.workspaces.len {
        wb.active_workspace = 0;
    }

    let root = active_root(wb);
    kcode_model::copy1024(wb.workspace_input, root);
    kcode_model::copy1024(wb.terminal_cwd, root);
    kcode_model::copy1024(wb.current_dir, ".");
    ensure_session_for_workspace(wb);
    if has_active_session(wb) {
        kcode_model::copy128(wb.model_input, wb.sessions[wb.active_session].model[..]);
    }
    detect_k_manifest(wb);
    if !skip_probe && root.len > 0 {
        let _ = refresh_files(wb);
        let _ = refresh_git(wb);
    }
    wb.initialized = true;
    return true;
}

fn add_or_switch_workspace(wb: Workbench&, abs_path_raw: const u8[:]) -> bool {
    let abs_path = trim(abs_path_raw);
    if !kcode_model::is_valid_abs_dir_path(abs_path) || !os::is_dir(abs_path) {
        set_status(wb, str("Directory not found: ", abs_path), true);
        return false;
    }
    for i in wb.workspaces.len {
        if wb.workspaces[i].root_path[..] == abs_path {
            return select_workspace(wb, i);
        }
    }
    if wb.workspaces.len >= kcode_model::MAX_WORKSPACES {
        set_status(wb, "Workspace limit reached", true);
        return false;
    }
    wb.next_id_seq += 1;
    var w = kcode_model::Workspace { .. };
    kcode_model::copy64(w.id, str("ws-", wb.next_id_seq));
    dir_basename(abs_path, w.name);
    kcode_model::copy1024(w.root_path, abs_path);
    wb.workspaces.push(w);
    return select_workspace(wb, wb.workspaces.len - 1);
}

fn select_workspace(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.workspaces.len { return false; }
    wb.active_workspace = idx;
    let root = active_root(wb);
    kcode_model::copy1024(wb.workspace_input, root);
    kcode_model::copy1024(wb.terminal_cwd, root);
    kcode_model::copy1024(wb.current_dir, ".");
    wb.open_file_path.clear();
    wb.open_file_body.clear();
    wb.open_file_editing = false;
    wb.search_active = false;
    wb.search_hits.clear();
    wb.selected_change = -1;
    wb.git_diff_text.clear();
    wb.worktrees.clear();
    wb.gh_prs.clear();
    wb.selected_pr = -1;
    wb.gh_pr_err.clear();
    detect_k_manifest(wb);
    let _ = refresh_files(wb);
    let _ = refresh_git(wb);
    ensure_session_for_workspace(wb);
    save_state(wb);
    set_status(wb, str("Switched workspace: ", wb.workspaces[idx].name[..]), false);
    return true;
}

// ---------------------------------------------------------------------------
// Transcript Helpers, Concurrent Agent Pool, Steer/Queue & Live Tool Approvals
// ---------------------------------------------------------------------------

fn push_transcript_item(wb: Workbench&, session_id: const u8[:], role: i32,
                        tool_name: const u8[:], tool_summary: const u8[:], tool_status: i32,
                        text: const u8[:], now_ms: i64) {
    if wb.items.len >= kcode_model::MAX_TRANSCRIPT_LEN {
        var kept: kcode_model::TranscriptItem[>..] = [];
        for i in 40..wb.items.len { kept.push(wb.items[i]); }
        wb.items.clear();
        for it in kept { wb.items.push(it); }
    }
    var item = kcode_model::TranscriptItem {
        role:         role,
        tool_status:  tool_status,
        timestamp_ms: now_ms,
        ..
    };
    kcode_model::copy64(item.session_id, session_id);
    kcode_model::copy64(item.tool_name, tool_name);
    kcode_model::copy256(item.tool_summary, tool_summary);
    kcode_model::copy8192(item.text, text);
    wb.items.push(item);
}

fn append_streaming_text(wb: Workbench&, session_id: const u8[:], role: i32, delta: const u8[:], now_ms: i64) {
    if delta.len == 0 { return; }
    var owned: u8[>..] = [];
    owned.append(delta);
    var sid_copy: u8[..64] = "";
    kcode_model::copy64(sid_copy, session_id);
    var off: i64 = 0;
    while off < owned.len {
        let last_idx = wb.items.len - 1;
        if last_idx >= 0 && wb.items[last_idx].session_id[..] == sid_copy[..] &&
           wb.items[last_idx].role == role && wb.items[last_idx].text.len < kcode_model::MAX_ITEM_TEXT {
            let wrote = kcode_model::append8192(wb.items[last_idx].text, owned[off..]);
            if wrote <= 0 {
                push_transcript_item(wb, sid_copy[..], role, "", "", kcode_model::TOOL_OK, "", now_ms);
            } else {
                off += wrote;
            }
        } else {
            push_transcript_item(wb, sid_copy[..], role, "", "", kcode_model::TOOL_OK, "", now_ms);
        }
    }
}

fn find_session_index_by_id(wb: const Workbench&, sid: const u8[:]) -> i64 {
    for i in wb.sessions.len {
        if wb.sessions[i].id[..] == sid { return i; }
    }
    return -1;
}

fn apply_stream_event(wb: Workbench&, sidx: i64, ev: const kcode_model::StreamEvent&, now_ms: i64) {
    if sidx < 0 || sidx >= wb.sessions.len { return; }
    let sid = wb.sessions[sidx].id;

    if ev.kind == kcode_model::EVT_SESSION_INIT {
        if ev.session_id.len > 0 { kcode_model::copy128(wb.sessions[sidx].external_session_id, ev.session_id[..]); }
        if ev.model.len > 0 && wb.sessions[sidx].model.len == 0 {
            kcode_model::copy128(wb.sessions[sidx].model, ev.model[..]);
            if sidx == active_target_session(wb) { kcode_model::copy128(wb.model_input, ev.model[..]); }
        }
        return;
    }

    if ev.kind == kcode_model::EVT_TEXT_DELTA {
        wb.sessions[sidx].streamed_text = true;
        append_streaming_text(wb, sid[..], kcode_model::ROLE_ASSISTANT, ev.text[..], now_ms);
        return;
    }

    if ev.kind == kcode_model::EVT_THINKING_DELTA {
        append_streaming_text(wb, sid[..], kcode_model::ROLE_THINKING, ev.text[..], now_ms);
        return;
    }

    if ev.kind == kcode_model::EVT_ASSISTANT_TEXT {
        if ev.session_id.len > 0 { kcode_model::copy128(wb.sessions[sidx].external_session_id, ev.session_id[..]); }
        if !wb.sessions[sidx].streamed_text && ev.text.len > 0 {
            wb.sessions[sidx].streamed_text = true;
            append_streaming_text(wb, sid[..], kcode_model::ROLE_ASSISTANT, ev.text[..], now_ms);
        }
        return;
    }

    if ev.kind == kcode_model::EVT_TOOL_START {
        push_transcript_item(wb, sid[..], kcode_model::ROLE_TOOL,
            ev.tool_name[..], ev.tool_summary[..], kcode_model::TOOL_RUNNING, "", now_ms);
        if wb.items.len > 0 && ev.raw_input_json.len > 0 {
            kcode_model::copy2048(wb.items[wb.items.len - 1].tool_input, ev.raw_input_json[..]);
        }
        return;
    }

    if ev.kind == kcode_model::EVT_TOOL_DONE {
        var i = wb.items.len - 1;
        while i >= 0 {
            if wb.items[i].session_id[..] == sid[..] &&
               wb.items[i].role == kcode_model::ROLE_TOOL &&
               wb.items[i].tool_status == kcode_model::TOOL_RUNNING {
                wb.items[i].tool_status = if ev.is_error { kcode_model::TOOL_ERR } else { kcode_model::TOOL_OK };
                if wb.items[i].tool_summary.len == 0 && ev.tool_summary.len > 0 {
                    kcode_model::copy256(wb.items[i].tool_summary, ev.tool_summary[..]);
                }
                if ev.text.len > 0 {
                    kcode_model::copy4096(wb.items[i].tool_output, ev.text[..]);
                } else if ev.tool_summary.len > 0 {
                    kcode_model::copy4096(wb.items[i].tool_output, ev.tool_summary[..]);
                }
                if now_ms > wb.items[i].timestamp_ms && wb.items[i].timestamp_ms > 0 {
                    wb.items[i].duration_ms = now_ms - wb.items[i].timestamp_ms;
                }
                return;
            }
            i -= 1;
        }
        if ev.tool_name.len > 0 {
            push_transcript_item(wb, sid[..], kcode_model::ROLE_TOOL,
                ev.tool_name[..], ev.tool_summary[..],
                if ev.is_error { kcode_model::TOOL_ERR } else { kcode_model::TOOL_OK }, "", now_ms);
            if wb.items.len > 0 && ev.text.len > 0 {
                kcode_model::copy4096(wb.items[wb.items.len - 1].tool_output, ev.text[..]);
            }
        }
        return;
    }

    if ev.kind == kcode_model::EVT_APPROVAL_REQUEST {
        if wb.sessions[sidx].auto_approve_session {
            let pidx = find_agent_proc(wb, sid[..]);
            if pidx >= 0 {
                let _ = kcode_runtime::respond_agent_approval(wb.agent_procs[pidx], ev.request_id[..], true, ev.raw_input_json[..]);
            }
            push_transcript_item(wb, sid[..], kcode_model::ROLE_SYSTEM, ev.tool_name[..], ev.tool_summary[..],
                kcode_model::TOOL_OK, str("Auto-approved (session): ", ev.tool_name[..]), now_ms);
            return;
        }
        var ap = kcode_model::PendingApproval {
            state: kcode_model::APPROVAL_PENDING,
            ..
        };
        kcode_model::copy64(ap.session_id, sid[..]);
        kcode_model::copy128(ap.request_id, ev.request_id[..]);
        kcode_model::copy64(ap.tool_name, ev.tool_name[..]);
        kcode_model::copy256(ap.tool_summary, ev.tool_summary[..]);
        kcode_model::copy4096(ap.raw_input_json, ev.raw_input_json[..]);
        wb.approvals.push(ap);
        wb.sessions[sidx].has_approval = true;
        set_status(wb, str("Approval needed: ", ev.tool_name[..]), false);
        var ap_body: u8[>..] = [];
        ap_body.append(ev.tool_name[..]);
        if ev.tool_summary.len > 0 { ap_body.append(": "); ap_body.append(ev.tool_summary[..]); }
        push_notification(wb, str("KCode Approval · ", wb.sessions[sidx].title[..]), ap_body[..], 2);
        return;
    }

    if ev.kind == kcode_model::EVT_TURN_RESULT {
        if ev.session_id.len > 0 { kcode_model::copy128(wb.sessions[sidx].external_session_id, ev.session_id[..]); }
        if ev.input_tokens > 0 {
            wb.sessions[sidx].input_tokens = kcode_model::add_tokens_bounded(wb.sessions[sidx].input_tokens, ev.input_tokens);
        }
        if ev.cache_read_tokens > 0 {
            wb.sessions[sidx].cache_read_tokens = kcode_model::add_tokens_bounded(wb.sessions[sidx].cache_read_tokens, ev.cache_read_tokens);
        }
        if ev.output_tokens > 0 {
            wb.sessions[sidx].output_tokens = kcode_model::add_tokens_bounded(wb.sessions[sidx].output_tokens, ev.output_tokens);
        }
        if ev.cost_micro_usd > 0 {
            wb.sessions[sidx].cost_micro_usd += ev.cost_micro_usd;
        }
        if ev.is_error {
            let msg = if ev.text.len > 0 { ev.text[..] } else { "Agent returned an error" };
            push_transcript_item(wb, sid[..], kcode_model::ROLE_ERROR, "", "", kcode_model::TOOL_ERR, msg, now_ms);
        } else if !wb.sessions[sidx].streamed_text && ev.text.len > 0 {
            wb.sessions[sidx].streamed_text = true;
            append_streaming_text(wb, sid[..], kcode_model::ROLE_ASSISTANT, ev.text[..], now_ms);
        }
        return;
    }

    if ev.kind == kcode_model::EVT_ERROR {
        push_transcript_item(wb, sid[..], kcode_model::ROLE_ERROR, "", "", kcode_model::TOOL_ERR, ev.text[..], now_ms);
    }
}

fn launch_session_turn(wb: Workbench&, sidx: i64, prompt: const u8[:], now_ms: i64) -> bool {
    if sidx < 0 || sidx >= wb.sessions.len || prompt.len == 0 { return false; }
    if !kcode_model::can_admit_agent(wb.agent_procs.len) {
        set_status(wb, "Max concurrent agents (6) reached", true);
        return false;
    }
    let sid = wb.sessions[sidx].id;
    let root = workspace_root_by_id(wb, wb.sessions[sidx].workspace_id[..]);

    if !wb.sessions[sidx].auto_titled && (starts_with(wb.sessions[sidx].title[..], "Chat #") || wb.sessions[sidx].title.len == 0) {
        var auto_t: u8[..128] = "";
        kcode_model::derive_session_title(prompt, auto_t);
        if auto_t.len > 0 {
            wb.sessions[sidx].title = auto_t;
            wb.sessions[sidx].auto_titled = true;
        }
    }
    var wire_prompt: u8[>..] = [];
    if wb.attachments.len > 0 {
        for att in wb.attachments {
            wire_prompt.append("<attached_file path=\"");
            wire_prompt.append(att.path[..]);
            wire_prompt.append("\" />\n");
        }
        wire_prompt.append(prompt);
        wb.attachments.clear();
    } else {
        wire_prompt.append(prompt);
    }
    push_transcript_item(wb, sid[..], kcode_model::ROLE_USER, "", "", kcode_model::TOOL_OK, prompt, now_ms);

    var mcp_path: u8[>..] = [];
    if wb.sessions[sidx].harness == kcode_model::HARNESS_CLAUDE {
        let _ = kcode_runtime::materialize_claude_mcp_config(wb.mcp_servers[..], mcp_path);
    }

    var proc = kcode_runtime::AgentProcess { .. };
    var err: u8[>..] = [];
    let ok = kcode_runtime::start_agent(
        proc, wb.env, sid[..], wb.sessions[sidx].harness,
        root, wire_prompt[..], wb.sessions[sidx].model[..],
        wb.sessions[sidx].access_mode, wb.sessions[sidx].effort, wb.sessions[sidx].k_first,
        wb.sessions[sidx].external_session_id[..],
        mcp_path[..], wb.settings.kcode_mcp_only,
        wb.custom_exec[..], wb.custom_args[..], now_ms, err, wb.sessions[sidx].plan_mode);
    if !ok {
        push_transcript_item(wb, sid[..], kcode_model::ROLE_ERROR, "", "", kcode_model::TOOL_ERR, err[..], now_ms);
        set_status(wb, err[..], true);
        save_state(wb);
        return false;
    }
    wb.agent_procs.push(proc);
    wb.sessions[sidx].running = true;
    wb.sessions[sidx].streamed_text = false;
    wb.sessions[sidx].unread = false;
    wb.sessions[sidx].updated_ms = now_ms;
    set_status(wb, str(kcode_model::harness_label(wb.sessions[sidx].harness), " running…"), false);
    save_state(wb);
    return true;
}

fn send_prompt(wb: Workbench&, prompt_raw: const u8[:], now_ms: i64) -> bool {
    let prompt = trim(prompt_raw);
    let sidx = active_target_session(wb);
    if prompt.len == 0 || sidx < 0 || sidx >= wb.sessions.len { return false; }

    record_prompt_history(wb, prompt);
    close_all_popovers(wb);

    // Intercept KCode built-in `/` slash commands (exact parity with Rust KCode kcode_commands)
    if prompt[0] == '/' && try_execute_slash_command(wb, prompt, now_ms) {
        clear_chat_draft(wb);
        return true;
    }

    // Check Goal Mode token budget before starting a new turn
    let total_used = kcode_model::add_tokens_bounded(wb.sessions[sidx].input_tokens, wb.sessions[sidx].output_tokens);
    let budget = kcode_model::clamp_goal_budget(wb.sessions[sidx].goal_budget_tokens);
    if kcode_model::goal_budget_exceeded(wb.sessions[sidx].goal_enabled, total_used, budget) {
        set_status(wb, "Goal Mode token budget reached — raise budget or disable Goal Mode", true);
        return false;
    }

    if !wb.env.probed {
        kcode_runtime::discover_environment(wb.env, wb.custom_exec[..]);
    }
    if wb.model_input.len > 0 {
        kcode_model::copy128(wb.sessions[sidx].model, wb.model_input[..]);
    }

    let sid = wb.sessions[sidx].id;
    let pidx = find_agent_proc(wb, sid[..]);
    if pidx >= 0 {
        // Live mid-turn steer for bidirectional Claude; FIFO queue for non-bidi harnesses
        if wb.agent_procs[pidx].use_bidi && wb.agent_procs[pidx].bidi.alive {
            wb.next_id_seq += 1;
            if kcode_runtime::steer_agent(wb.agent_procs[pidx], prompt, str("steer-", wb.next_id_seq)) {
                push_transcript_item(wb, sid[..], kcode_model::ROLE_USER, "", "", kcode_model::TOOL_OK, prompt, now_ms);
                clear_chat_draft(wb);
                set_status(wb, "Sent live mid-turn steer to Claude", false);
                save_state(wb);
                return true;
            }
        }
        if !kcode_model::can_enqueue_prompt(wb.queued_prompts.len) {
            set_status(wb, "Follow-up prompt queue is full", true);
            return false;
        }
        var qp = kcode_model::QueuedPrompt { .. };
        kcode_model::copy64(qp.session_id, sid[..]);
        kcode_model::copy4096(qp.text, prompt);
        wb.queued_prompts.push(qp);
        sync_session_badges(wb, sidx);
        clear_chat_draft(wb);
        set_status(wb, str("Queued follow-up (#", wb.sessions[sidx].queued_count, ")"), false);
        return true;
    }

    let ok = launch_session_turn(wb, sidx, prompt, now_ms);
    if ok { clear_chat_draft(wb); }
    return ok;
}

fn resolve_session_approval(wb: Workbench&, sidx: i64, allow: bool, now_ms: i64) -> bool {
    if sidx < 0 || sidx >= wb.sessions.len { return false; }
    let sid = wb.sessions[sidx].id;
    let aidx = find_session_approval(wb, sid[..]);
    if aidx < 0 { return false; }
    let ap = wb.approvals[aidx];
    let next_st = kcode_model::next_approval_state(ap.state, allow);
    if next_st != kcode_model::APPROVAL_APPROVED && next_st != kcode_model::APPROVAL_DENIED {
        return false;
    }

    let pidx = find_agent_proc(wb, sid[..]);
    if pidx >= 0 {
        let _ = kcode_runtime::respond_agent_approval(
            wb.agent_procs[pidx], ap.request_id[..], allow, ap.raw_input_json[..]);
    }

    // Remove this resolved approval
    var kept: kcode_model::PendingApproval[>..] = [];
    for i in wb.approvals.len {
        if i != aidx { kept.push(wb.approvals[i]); }
    }
    wb.approvals.clear();
    for a in kept { wb.approvals.push(a); }
    sync_session_badges(wb, sidx);

    let verb = if allow { "Approved: " } else { "Denied: " };
    push_transcript_item(wb, sid[..], kcode_model::ROLE_TOOL,
        ap.tool_name[..], str(verb, ap.tool_summary[..]),
        if allow { kcode_model::TOOL_OK } else { kcode_model::TOOL_ERR }, "", now_ms);
    set_status(wb, str(verb, ap.tool_name[..]), !allow);
    return true;
}

fn stop_session_agent(wb: Workbench&, sidx: i64) -> bool {
    if sidx < 0 || sidx >= wb.sessions.len { return false; }
    let sid = wb.sessions[sidx].id;
    let pidx = find_agent_proc(wb, sid[..]);
    if pidx < 0 { return false; }
    let _ = kcode_runtime::stop_agent(wb.agent_procs[pidx]);
    remove_agent_proc(wb, pidx);
    clear_session_approvals(wb, sid[..]);
    clear_session_queue(wb, sid[..]);
    wb.sessions[sidx].running = false;
    sync_session_badges(wb, sidx);
    push_transcript_item(wb, sid[..], kcode_model::ROLE_SYSTEM, "", "", kcode_model::TOOL_OK, "[Stopped by user]", 0);
    set_status(wb, "Agent stopped", false);
    save_state(wb);
    return true;
}

fn stop_active_agent(wb: Workbench&) -> bool {
    let sidx = active_target_session(wb);
    if stop_session_agent(wb, sidx) { return true; }
    if wb.agent_procs.len > 0 {
        let fallback_sidx = find_session_index_by_id(wb, wb.agent_procs[0].session_id[..]);
        if fallback_sidx >= 0 { return stop_session_agent(wb, fallback_sidx); }
        let _ = kcode_runtime::stop_agent(wb.agent_procs[0]);
        remove_agent_proc(wb, 0);
        return true;
    }
    return false;
}

fn stop_all_agents(wb: Workbench&) {
    for i in wb.agent_procs.len {
        let _ = kcode_runtime::stop_agent(wb.agent_procs[i]);
    }
    wb.agent_procs.clear();
    wb.approvals.clear();
    wb.queued_prompts.clear();
    for i in wb.sessions.len {
        wb.sessions[i].running = false;
        wb.sessions[i].has_approval = false;
        wb.sessions[i].queued_count = 0;
    }
}

// ---------------------------------------------------------------------------
// Files, Search, Git & Worktrees, Interactive PTY, Orchestration, Skills & K Toolchain
// ---------------------------------------------------------------------------

fn open_dir(wb: Workbench&, rel: const u8[:]) -> bool {
    kcode_model::copy1024(wb.current_dir, if rel.len > 0 { rel } else { "." });
    wb.search_active = false;
    return refresh_files(wb);
}

fn go_parent_dir(wb: Workbench&) -> bool {
    var parent: u8[>..] = [];
    if !kcode_model::parent_rel_path(wb.current_dir[..], parent) { return false; }
    return open_dir(wb, parent[..]);
}

fn open_file(wb: Workbench&, rel: const u8[:]) -> bool {
    let root = active_root(wb);
    var body: u8[>..] = [];
    if !kcode_runtime::read_workspace_file(root, rel, body) {
        set_status(wb, str("Cannot read file: ", rel), true);
        return false;
    }
    kcode_model::copy1024(wb.open_file_path, rel);
    var lang: u8[>..] = [];
    kcode_model::ext_to_syntax_lang(rel, lang);
    kcode_model::copy32(wb.open_file_lang, lang[..]);
    wb.open_file_body.clear();
    let take = kcode_model::utf8_prefix(body[..], 65536);
    if take > 0 { wb.open_file_body.append(body[..take]); }
    wb.open_file_dirty = false;
    wb.open_file_editing = false;
    sync_open_file_tab(wb, rel, lang[..], 0);
    set_status(wb, str("Opened ", rel), false);
    return true;
}

fn save_open_file(wb: Workbench&) -> bool {
    let root = active_root(wb);
    if wb.open_file_path.len == 0 { return false; }
    if !kcode_runtime::write_workspace_file(root, wb.open_file_path[..], wb.open_file_body[..]) {
        set_status(wb, str("Save failed: ", wb.open_file_path[..]), true);
        return false;
    }
    wb.open_file_dirty = false;
    let _ = refresh_git(wb);
    set_status(wb, str("Saved ", wb.open_file_path[..]), false);
    return true;
}

fn search_files(wb: Workbench&, query: const u8[:]) -> bool {
    let root = active_root(wb);
    if root.len == 0 { return false; }
    let q = trim(query);
    if q.len == 0 {
        wb.search_active = false;
        wb.search_hits.clear();
        return true;
    }
    wb.search_active = true;
    let ok = kcode_runtime::search_workspace(wb.env, root, q, wb.search_hits);
    set_status(wb, str("Search: ", wb.search_hits.len, " hits"), !ok);
    return ok;
}

fn select_git_change(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.git_changes.len { return false; }
    wb.selected_change = idx;
    var diff: u8[>..] = [];
    let ok = kcode_runtime::git_diff(wb.env, active_root(wb), wb.git_changes[idx].path[..], wb.git_changes[idx].untracked, diff);
    wb.git_diff_text.clear();
    let take = kcode_model::utf8_prefix(diff[..], 65536);
    if take > 0 { wb.git_diff_text.append(diff[..take]); }
    else { wb.git_diff_text.append("(No diff output)"); }
    return ok;
}

fn load_full_git_diff(wb: Workbench&) -> bool {
    wb.selected_change = -1;
    var diff: u8[>..] = [];
    let ok = kcode_runtime::git_diff(wb.env, active_root(wb), "", false, diff);
    wb.git_diff_text.clear();
    let take = kcode_model::utf8_prefix(diff[..], 65536);
    if take > 0 { wb.git_diff_text.append(diff[..take]); }
    else { wb.git_diff_text.append("(Working tree clean)"); }
    return ok;
}

fn toggle_stage_git_change(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.git_changes.len { return false; }
    let path = wb.git_changes[idx].path;
    let want_stage = !wb.git_changes[idx].staged;
    let ok = kcode_runtime::git_stage_file(wb.env, active_root(wb), path[..], want_stage);
    let _ = refresh_git(wb);
    let st_msg: u8[>..] = if ok { str(if want_stage { "Staged " } else { "Unstaged " }, path[..]) } else { "Git stage action failed" };
    set_status(wb, st_msg[..], !ok);
    return ok;
}

fn load_git_history(wb: Workbench&, query: const u8[:]) -> bool {
    wb.git_subtab = kcode_model::GIT_TAB_HISTORY;
    wb.selected_commit = -1;
    return kcode_runtime::git_log(wb.env, active_root(wb), query, wb.git_commits);
}

fn select_git_commit(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.git_commits.len { return false; }
    wb.selected_commit = idx;
    var txt: u8[>..] = [];
    let ok = kcode_runtime::git_show_commit(wb.env, active_root(wb), wb.git_commits[idx].hash[..], txt);
    wb.git_diff_text.clear();
    let take = kcode_model::utf8_prefix(txt[..], 65536);
    if take > 0 { wb.git_diff_text.append(txt[..take]); }
    return ok;
}

fn load_git_branches(wb: Workbench&) -> bool {
    wb.git_subtab = kcode_model::GIT_TAB_BRANCHES;
    let root = active_root(wb);
    var txt: u8[>..] = [];
    let ok_t = kcode_runtime::git_branches_and_worktrees(wb.env, root, txt);
    wb.git_branches_text.clear();
    let take = kcode_model::utf8_prefix(txt[..], 16384);
    if take > 0 { wb.git_branches_text.append(txt[..take]); }
    let ok_w = kcode_runtime::git_worktree_list(wb.env, root, wb.worktrees);
    return ok_t || ok_w;
}

fn load_gh_prs(wb: Workbench&) -> bool {
    wb.git_subtab = kcode_model::GIT_TAB_PRS;
    wb.selected_pr = -1;
    wb.gh_pr_err.clear();
    var err: u8[>..] = [];
    let ok = kcode_runtime::gh_pr_list(wb.env, active_root(wb), wb.gh_prs, err);
    if !ok {
        kcode_model::copy256(wb.gh_pr_err, err[..]);
        set_status(wb, err[..], false);
    } else {
        set_status(wb, str("Loaded ", wb.gh_prs.len, " GitHub PRs"), false);
    }
    return ok;
}

fn select_gh_pr(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.gh_prs.len { return false; }
    wb.selected_pr = idx;
    var txt: u8[>..] = [];
    let ok = kcode_runtime::gh_pr_view(wb.env, active_root(wb), wb.gh_prs[idx].number, txt);
    wb.git_diff_text.clear();
    let take = kcode_model::utf8_prefix(txt[..], 65536);
    if take > 0 { wb.git_diff_text.append(txt[..take]); }
    else { wb.git_diff_text.append("(Unable to fetch PR details)"); }
    return ok;
}

fn create_worktree(wb: Workbench&, branch_raw: const u8[:]) -> bool {
    let br = trim(branch_raw);
    if !kcode_model::is_safe_branch_name(br) {
        set_status(wb, "Invalid branch name (use letters, digits, /, -, _)", true);
        return false;
    }
    var wt_path: u8[>..] = [];
    var err: u8[>..] = [];
    if !kcode_runtime::git_worktree_add(wb.env, active_root(wb), br, wb.settings.worktree_custom_dir[..], wt_path, err) {
        let msg: u8[>..] = if err.len > 0 { trim(err[..]) } else { "Failed to create worktree" };
        set_status(wb, msg[..], true);
        return false;
    }
    wb.worktree_branch_input.clear();
    let _ = load_git_branches(wb);
    set_status(wb, str("Created worktree: ", br), false);
    return true;
}

fn open_worktree_as_workspace(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.worktrees.len { return false; }
    var path_copy: u8[..1024] = wb.worktrees[idx].path;
    return add_or_switch_workspace(wb, path_copy[..]);
}

fn remove_worktree(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.worktrees.len { return false; }
    if wb.worktrees[idx].is_main {
        set_status(wb, "Cannot remove main worktree", true);
        return false;
    }
    var path_copy: u8[..1024] = wb.worktrees[idx].path;
    var err: u8[>..] = [];
    if !kcode_runtime::git_worktree_remove(wb.env, active_root(wb), path_copy[..], err) {
        let msg: u8[>..] = if err.len > 0 { trim(err[..]) } else { "Worktree removal failed (uncommitted changes?)" };
        set_status(wb, msg[..], true);
        return false;
    }
    let _ = load_git_branches(wb);
    set_status(wb, "Worktree removed", false);
    return true;
}

// Interactive POSIX PTY terminal helpers

fn open_pty_terminal(wb: Workbench&) -> bool {
    let dir = if wb.terminal_cwd.len > 0 { wb.terminal_cwd[..] } else { active_root(wb) };
    if kcode_pty::pty_open_shell(wb.pty, dir, 28, 100) {
        append_terminal_text(wb, str("[PTY shell started in ", dir, "]\n"));
        return true;
    }
    return false;
}

fn close_pty(wb: Workbench&) {
    let _ = kcode_pty::pty_close(wb.pty);
}

fn send_pty_ctrl_c(wb: Workbench&) -> bool {
    if wb.pty.alive {
        append_terminal_text(wb, "^C\n");
        return kcode_pty::pty_send_ctrl_c(wb.pty);
    }
    if wb.term_proc.pid >= 0 {
        let ok = kcode_runtime::stop_stream_proc(wb.term_proc);
        if ok { append_terminal_text(wb, "^C [terminated]\n"); }
        return ok;
    }
    return false;
}

fn restart_pty(wb: Workbench&) -> bool {
    close_pty(wb);
    let ok = open_pty_terminal(wb);
    let msg: u8[>..] = if ok { "Interactive PTY restarted" } else { "Failed to start PTY shell" };
    set_status(wb, msg[..], !ok);
    return ok;
}

fn run_terminal(wb: Workbench&, cmd_raw: const u8[:]) -> bool {
    let cmd = trim(cmd_raw);
    if cmd.len == 0 { return false; }
    let dir = if wb.terminal_cwd.len > 0 { wb.terminal_cwd[..] } else { active_root(wb) };

    // Record in command history (avoid consecutive duplicates)
    if wb.terminal_history.len == 0 || wb.terminal_history[wb.terminal_history.len - 1].cmd[..] != cmd {
        if wb.terminal_history.len >= 12 {
            var kept: TermHistEntry[>..] = [];
            for i in 1..wb.terminal_history.len { kept.push(wb.terminal_history[i]); }
            wb.terminal_history.clear();
            for h in kept { wb.terminal_history.push(h); }
        }
        var he = TermHistEntry { .. };
        kcode_model::copy256(he.cmd, cmd);
        wb.terminal_history.push(he);
    }

    if wb.pty_mode {
        if !wb.pty.alive {
            let _ = open_pty_terminal(wb);
        }
        if wb.pty.alive {
            var line: u8[>..] = [];
            line.append(cmd);
            line.push('\n');
            if kcode_pty::pty_write(wb.pty, line[..]) {
                // Keep displayed terminal_cwd aligned on simple `cd <target>`
                if cmd == "cd" || starts_with(cmd, "cd ") {
                    let arg = if cmd.len > 3 { trim(cmd[3..]) } else { "" };
                    var next_dir: u8[>..] = [];
                    if kcode_runtime::resolve_cd_target(dir, arg, next_dir) {
                        kcode_model::copy1024(wb.terminal_cwd, next_dir[..]);
                    }
                }
                wb.terminal_input.clear();
                return true;
            }
        }
    }

    // Fallback: non-blocking one-shot shell command
    append_terminal_text(wb, str("$ ", cmd, "\n"));
    var note: u8[>..] = [];
    let ok = kcode_runtime::start_terminal_cmd(wb.term_proc, cmd, dir, note);
    if note.len > 0 {
        append_terminal_text(wb, str(note[..], "\n"));
        if ok && wb.term_proc.cwd.len > 0 {
            kcode_model::copy1024(wb.terminal_cwd, wb.term_proc.cwd[..]);
        }
    }
    wb.terminal_input.clear();
    if !ok { set_status(wb, note[..], true); }
    return ok;
}

fn run_toolchain(wb: Workbench&, action: const u8[:]) -> bool {
    let root = active_root(wb);
    if root.len == 0 { return false; }
    if !wb.env.probed { kcode_runtime::discover_environment(wb.env, wb.custom_exec[..]); }
    wb.toolchain_output.clear();
    wb.toolchain_done = false;
    wb.toolchain_exit = 0;
    wb.verify_summary = kcode_model::VerifySummary { .. };
    var err: u8[>..] = [];
    let ok = kcode_runtime::start_k_toolchain(wb.toolchain_proc, wb.env, root, action, wb.verify_entry[..], err);
    if !ok {
        append_toolchain_text(wb, err[..]);
        wb.toolchain_done = true;
        wb.toolchain_exit = 1;
        set_status(wb, err[..], true);
        return false;
    }
    append_toolchain_text(wb, str("$ k ", action, " ", wb.verify_entry[..], "\n"));
    set_status(wb, str("Running k ", action, "…"), false);
    return true;
}

fn cycle_billet(wb: Workbench&, role: i32) -> bool {
    if !kcode_model::valid_billet(role) { return false; }
    wb.billet_overrides[role] = kcode_model::next_billet_override(wb.billet_overrides[role]);
    save_state(wb);
    return true;
}

fn apply_skill_to_composer(wb: Workbench&, idx: i32, zh: bool) -> bool {
    if idx < 0 || idx >= kcode_model::SKILL_COUNT { return false; }
    wb.active_tab = kcode_model::TAB_CHAT;
    wb.settings_open = false;
    wb.show_skill_picker = false;
    chat_undo_push(wb);
    clear_chat_draft(wb);
    let p = kcode_model::skill_prompt(idx, zh);
    let take = kcode_model::utf8_prefix(p, 4096);
    if take > 0 { wb.chat_input.append(p[..take]); }
    wb.chat_cursor = wb.chat_input.len;
    wb.chat_anchor = -1;
    return true;
}

// Non-destructive `$skill` completion: replaces the active `$query` token at/before cursor
// (or inserts at cursor if draft is non-empty), preserving the rest of the user's prompt.
fn insert_skill_token(wb: Workbench&, idx: i32, zh: bool) -> bool {
    if idx < 0 || idx >= kcode_model::SKILL_COUNT { return false; }
    wb.show_skill_picker = false;
    wb.completion_idx = 0;
    let sname = kcode_model::skill_name(idx);
    if wb.chat_input.len == 0 {
        chat_undo_push(wb);
        return apply_skill_to_composer(wb, idx, zh);
    }
    chat_undo_push(wb);
    let cur = wb.chat_input[..];
    let cpos = chat_cursor_at(wb);
    var tok_start: i64 = -1;
    var tok_end: i64 = cpos;
    if cpos > 0 && cpos <= cur.len {
        var i = cpos - 1;
        while i >= 0 {
            let ch = cur[i];
            if ch == '$' {
                if i == 0 || cur[i - 1] == ' ' || cur[i - 1] == '\n' || cur[i - 1] == '\t' {
                    tok_start = i;
                }
                break;
            }
            if ch == ' ' || ch == '\n' || ch == '\t' { break; }
            i -= 1;
        }
    }
    if tok_start >= 0 {
        while tok_end < cur.len && cur[tok_end] != ' ' && cur[tok_end] != '\n' && cur[tok_end] != '\t' { tok_end += 1; }
    } else {
        tok_start = cpos;
        tok_end = cpos;
    }
    var rebuilt: u8[>..] = [];
    if tok_start > 0 { rebuilt.append(cur[..tok_start]); }
    if tok_start > 0 && cur[tok_start - 1] != ' ' && cur[tok_start - 1] != '\n' && cur[tok_start - 1] != '\t' {
        rebuilt.push(' ');
    }
    rebuilt.append(sname);
    let after_name = rebuilt.len;
    if tok_end < cur.len {
        if cur[tok_end] != ' ' { rebuilt.push(' '); }
        rebuilt.append(cur[tok_end..]);
    } else {
        rebuilt.push(' ');
    }
    let take = kcode_model::utf8_prefix(rebuilt[..], 4096);
    wb.chat_input.clear();
    if take > 0 { wb.chat_input.append(rebuilt[..take]); }
    let new_cur = after_name + 1;
    wb.chat_cursor = if new_cur < wb.chat_input.len { new_cur } else { -1 };
    wb.chat_anchor = -1;
    return true;
}

fn chat_undo_push(wb: Workbench&) {
    let cur_pos = chat_cursor_at(wb);
    if wb.chat_undo_pos > 0 {
        let prev = wb.chat_undo_ring[(wb.chat_undo_pos - 1) % 16];
        if prev.text[..] == wb.chat_input[..] { return; }
    }
    if wb.chat_undo_pos >= 16 {
        for i in 15 { wb.chat_undo_ring[i] = wb.chat_undo_ring[i + 1]; }
        wb.chat_undo_pos = 15;
    }
    var ent = ChatUndoEntry { cursor: cur_pos, .. };
    kcode_model::copy4096(ent.text, wb.chat_input[..]);
    wb.chat_undo_ring[wb.chat_undo_pos] = ent;
    wb.chat_undo_pos += 1;
    wb.chat_undo_count = wb.chat_undo_pos;
}

fn chat_undo_apply(wb: Workbench&, redo: bool) -> bool {
    if !redo {
        if wb.chat_undo_pos <= 0 { return false; }
        // Save current state at top slot for redo if we are at the frontier
        if wb.chat_undo_pos == wb.chat_undo_count && wb.chat_undo_pos < 16 {
            var cur = ChatUndoEntry { cursor: chat_cursor_at(wb), .. };
            kcode_model::copy4096(cur.text, wb.chat_input[..]);
            wb.chat_undo_ring[wb.chat_undo_pos] = cur;
            wb.chat_undo_count = wb.chat_undo_pos + 1;
        }
        wb.chat_undo_pos -= 1;
        let ent = wb.chat_undo_ring[wb.chat_undo_pos];
        kcode_model::copy4096(wb.chat_input, ent.text[..]);
        wb.chat_cursor = clamp_chat_cursor(ent.cursor, wb.chat_input.len);
        wb.chat_anchor = -1;
        return true;
    }
    if wb.chat_undo_pos + 1 >= wb.chat_undo_count { return false; }
    wb.chat_undo_pos += 1;
    let ent = wb.chat_undo_ring[wb.chat_undo_pos];
    kcode_model::copy4096(wb.chat_input, ent.text[..]);
    wb.chat_cursor = clamp_chat_cursor(ent.cursor, wb.chat_input.len);
    wb.chat_anchor = -1;
    return true;
}

fn clear_confirm(wb: Workbench&) {
    wb.confirm_kind = CONFIRM_NONE;
    wb.confirm_idx = -1;
    wb.confirm_until_ms = 0;
}

fn is_confirm_armed(wb: const Workbench&, kind: i32, idx: i64, now_ms: i64) -> bool {
    return wb.confirm_kind == kind && wb.confirm_idx == idx && (now_ms <= 0 || now_ms <= wb.confirm_until_ms);
}

fn arm_or_confirm_delete(wb: Workbench&, kind: i32, idx: i64, now_ms: i64) -> bool {
    if is_confirm_armed(wb, kind, idx, now_ms) {
        clear_confirm(wb);
        return true;
    }
    wb.confirm_kind = kind;
    wb.confirm_idx = idx;
    wb.confirm_until_ms = if now_ms > 0 { now_ms + 4500 } else { 4500 };
    return false;
}

fn approve_always_session(wb: Workbench&, sidx: i64, now_ms: i64) -> bool {
    if sidx < 0 || sidx >= wb.sessions.len { return false; }
    wb.sessions[sidx].auto_approve_session = true;
    var resolved = false;
    while resolve_session_approval(wb, sidx, true, now_ms) { resolved = true; }
    save_state(wb);
    return resolved;
}

fn remove_queued_prompt(wb: Workbench&, qidx: i64) -> bool {
    if qidx < 0 || qidx >= wb.queued_prompts.len { return false; }
    let sid = wb.queued_prompts[qidx].session_id;
    var next: kcode_model::QueuedPrompt[>..] = [];
    for i in wb.queued_prompts.len {
        if i != qidx { next.push(wb.queued_prompts[i]); }
    }
    wb.queued_prompts.clear();
    for q in next { wb.queued_prompts.push(q); }
    let sidx = find_session_index_by_id(wb, sid[..]);
    if sidx >= 0 { sync_session_badges(wb, sidx); }
    return true;
}

fn edit_queued_prompt(wb: Workbench&, qidx: i64) -> bool {
    if qidx < 0 || qidx >= wb.queued_prompts.len { return false; }
    let txt = wb.queued_prompts[qidx].text;
    let _ = remove_queued_prompt(wb, qidx);
    chat_undo_push(wb);
    kcode_model::copy4096(wb.chat_input, txt[..]);
    wb.chat_cursor = wb.chat_input.len;
    wb.chat_anchor = -1;
    return true;
}

fn steer_queued_prompt(wb: Workbench&, qidx: i64, now_ms: i64) -> bool {
    if qidx < 0 || qidx >= wb.queued_prompts.len { return false; }
    let sid = wb.queued_prompts[qidx].session_id;
    let txt = wb.queued_prompts[qidx].text;
    let sidx = find_session_index_by_id(wb, sid[..]);
    if sidx < 0 { return false; }
    let _ = remove_queued_prompt(wb, qidx);
    let pidx = find_agent_proc(wb, sid[..]);
    if pidx >= 0 && wb.agent_procs[pidx].use_bidi && wb.agent_procs[pidx].bidi.alive {
        wb.next_id_seq += 1;
        if kcode_runtime::steer_agent(wb.agent_procs[pidx], txt[..], str("steer-", wb.next_id_seq)) {
            push_transcript_item(wb, sid[..], kcode_model::ROLE_USER, "", "", kcode_model::TOOL_OK, txt[..], now_ms);
            set_status(wb, "Steered queued prompt live", false);
            save_state(wb);
            return true;
        }
    }
    let _ = stop_active_agent(wb);
    return launch_session_turn(wb, sidx, txt[..], now_ms);
}

fn toggle_activity_group(wb: Workbench&, slot: i64) -> bool {
    if slot < 0 || slot >= 64 { return false; }
    wb.activity_expanded[slot] = !wb.activity_expanded[slot];
    return true;
}

// Non-blocking per-frame pump: drains all concurrent agents, interactive PTY,
// fallback shell terminal, and K toolchain processes.
fn pump(wb: Workbench&, now_ms: i64) -> bool {
    if !wb.initialized { return false; }
    var changed = false;

    if wb.confirm_kind != CONFIRM_NONE && now_ms > wb.confirm_until_ms {
        clear_confirm(wb);
        changed = true;
    }

    // 1. Poll every active agent in the concurrent pool (iterate back-to-front so removal is safe)
    var pi = wb.agent_procs.len - 1;
    var any_agent_finished = false;
    while pi >= 0 {
        var events: kcode_model::StreamEvent[>..] = [];
        var err_txt: u8[>..] = [];
        let sid_copy = wb.agent_procs[pi].session_id;
        let act, done, code = kcode_runtime::poll_agent(wb.agent_procs[pi], events, err_txt);
        if act || done {
            changed = true;
            let sidx = find_session_index_by_id(wb, sid_copy[..]);
            for ev in events {
                apply_stream_event(wb, sidx, ev, now_ms);
            }
            if done {
                any_agent_finished = true;
                remove_agent_proc(wb, pi);
                clear_session_approvals(wb, sid_copy[..]);
                if sidx >= 0 {
                    wb.sessions[sidx].running = false;
                    wb.sessions[sidx].updated_ms = now_ms;
                    let visible = sidx == wb.active_session || (has_valid_split(wb) && sidx == wb.secondary_session);
                    if !visible { wb.sessions[sidx].unread = true; }
                    if code != 0 && !wb.sessions[sidx].streamed_text {
                        let msg: u8[>..] = if err_txt.len > 0 { trim(err_txt[..]) } else { str("Agent exited with code ", code) };
                        push_transcript_item(wb, sid_copy[..], kcode_model::ROLE_ERROR, "", "", kcode_model::TOOL_ERR, msg[..], now_ms);
                    }
                    sync_session_badges(wb, sidx);
                    // Auto-drain next queued follow-up prompt for this session!
                    var next_q: u8[>..] = [];
                    if pop_session_queued_prompt(wb, sid_copy[..], next_q) {
                        sync_session_badges(wb, sidx);
                        let _ = launch_session_turn(wb, sidx, next_q[..], now_ms);
                    } else {
                        let done_msg: u8[>..] = if code == 0 { "Agent turn completed" } else { str("Agent exited: ", code) };
                        set_status(wb, done_msg[..], code != 0);
                        push_notification(wb, str("KCode · ", wb.sessions[sidx].title[..]), done_msg[..], 1);
                    }
                }
            }
        }
        pi -= 1;
    }
    if any_agent_finished {
        let _ = refresh_git(wb);
        save_state(wb);
    }

    // 2. Poll real interactive POSIX PTY terminal
    if wb.pty.alive {
        var pty_chunk: u8[>..] = [];
        let act, done, code = kcode_pty::pty_poll(wb.pty, pty_chunk);
        if act || done {
            changed = true;
            if pty_chunk.len > 0 { append_terminal_text(wb, pty_chunk[..]); }
            if done {
                append_terminal_text(wb, str("\n[PTY shell exited: ", code, "]\n"));
            }
        }
    }

    // 3. Poll fallback one-shot streaming shell terminal
    if wb.term_proc.pid >= 0 {
        var chunk: u8[>..] = [];
        let act, done, code = kcode_runtime::poll_stream_proc(wb.term_proc, chunk);
        if act || done {
            changed = true;
            if chunk.len > 0 { append_terminal_text(wb, chunk[..]); }
            if done {
                if code != 0 { append_terminal_text(wb, str("[exit ", code, "]\n")); }
                let _ = refresh_git(wb);
            }
        }
    }

    // 4. Poll streaming K toolchain command
    if wb.toolchain_proc.pid >= 0 {
        var chunk: u8[>..] = [];
        let act, done, code = kcode_runtime::poll_stream_proc(wb.toolchain_proc, chunk);
        if act || done {
            changed = true;
            if chunk.len > 0 { append_toolchain_text(wb, chunk[..]); }
            if done {
                wb.toolchain_done = true;
                wb.toolchain_exit = code;
                if wb.toolchain_proc.action[..] == "verify" {
                    wb.verify_summary = kcode_model::parse_k_verify_stats(wb.toolchain_output[..], code == 0);
                } else {
                    wb.verify_summary = kcode_model::VerifySummary { parsed: false, passed: code == 0, .. };
                }
                set_status(wb, str("k ", wb.toolchain_proc.action[..], if code == 0 { " passed" } else { " failed" }), code != 0);
            }
        }
    }

    return changed;
}

// ---------------------------------------------------------------------------
// Full KCode Agent Lifecycle, Goal Mode, MCP, Projects & Slash Commands
// ---------------------------------------------------------------------------

fn cycle_session_effort(wb: Workbench&) -> bool {
    let sidx = active_target_session(wb);
    if sidx < 0 || sidx >= wb.sessions.len { return false; }
    let cur = if kcode_model::valid_effort(wb.sessions[sidx].effort) { wb.sessions[sidx].effort } else { kcode_model::EFFORT_MEDIUM };
    wb.sessions[sidx].effort = kcode_model::next_effort_level(cur);
    save_state(wb);
    return true;
}

fn toggle_goal_mode(wb: Workbench&) -> bool {
    let sidx = active_target_session(wb);
    if sidx < 0 || sidx >= wb.sessions.len { return false; }
    wb.sessions[sidx].goal_enabled = !wb.sessions[sidx].goal_enabled;
    wb.sessions[sidx].goal_budget_tokens = kcode_model::clamp_goal_budget(wb.sessions[sidx].goal_budget_tokens);
    let msg: u8[>..] = if wb.sessions[sidx].goal_enabled {
        str("Goal Mode enabled (", wb.sessions[sidx].goal_budget_tokens / 1000, "k budget)")
    } else {
        "Goal Mode disabled"
    };
    set_status(wb, msg[..], false);
    save_state(wb);
    return true;
}

fn cycle_goal_budget(wb: Workbench&) -> bool {
    let sidx = active_target_session(wb);
    if sidx < 0 || sidx >= wb.sessions.len { return false; }
    wb.sessions[sidx].goal_budget_tokens = kcode_model::next_goal_budget(wb.sessions[sidx].goal_budget_tokens);
    wb.sessions[sidx].goal_enabled = true;
    set_status(wb, str("Goal budget: ", wb.sessions[sidx].goal_budget_tokens / 1000, "k tokens"), false);
    save_state(wb);
    return true;
}

fn rename_active_session(wb: Workbench&, title_raw: const u8[:]) -> bool {
    let sidx = active_target_session(wb);
    let t = trim(title_raw);
    if sidx < 0 || sidx >= wb.sessions.len || t.len == 0 { return false; }
    kcode_model::copy128(wb.sessions[sidx].title, t);
    wb.renaming_session = false;
    wb.rename_input.clear();
    set_status(wb, str("Renamed thread: ", t), false);
    save_state(wb);
    return true;
}

fn fork_active_session(wb: Workbench&, now_ms: i64) -> bool {
    let src = active_target_session(wb);
    if src < 0 || src >= wb.sessions.len || wb.sessions.len >= kcode_model::MAX_SESSIONS { return false; }
    let parent = wb.sessions[src];
    var forked = kcode_model::AgentSession {
        harness:            parent.harness,
        access_mode:        parent.access_mode,
        effort:             parent.effort,
        k_first:            parent.k_first,
        goal_enabled:       parent.goal_enabled,
        goal_budget_tokens: parent.goal_budget_tokens,
        created_ms:         now_ms,
        updated_ms:         now_ms,
        ..
    };
    wb.next_id_seq += 1;
    kcode_model::copy64(forked.id, str("sess-", wb.next_id_seq));
    kcode_model::copy64(forked.workspace_id, parent.workspace_id[..]);
    kcode_model::copy64(forked.parent_session_id, parent.id[..]);
    kcode_model::copy128(forked.model, parent.model[..]);
    kcode_model::copy128(forked.title, str("Fork: ", parent.title[..]));
    wb.sessions.push(forked);
    let new_idx = wb.sessions.len - 1;

    // Clone existing transcript items into the forked thread
    var clones: kcode_model::TranscriptItem[>..] = [];
    for it in wb.items {
        if it.session_id[..] == parent.id[..] {
            var cp = it;
            kcode_model::copy64(cp.session_id, forked.id[..]);
            clones.push(cp);
        }
    }
    for cp in clones {
        if wb.items.len < kcode_model::MAX_TRANSCRIPT_LEN { wb.items.push(cp); }
    }
    push_transcript_item(wb, forked.id[..], kcode_model::ROLE_SYSTEM, "", "", kcode_model::TOOL_OK,
        str("[Forked from ", parent.title[..], "]"), now_ms);

    if wb.split_chat_open && wb.focused_pane == 1 {
        wb.secondary_session = new_idx;
    } else {
        wb.active_session = new_idx;
    }
    set_status(wb, str("Forked thread: ", forked.title[..]), false);
    save_state(wb);
    return true;
}

fn toggle_archive_session(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.sessions.len { return false; }
    if wb.sessions[idx].running { let _ = stop_session_agent(wb, idx); }
    let now_arch = !wb.sessions[idx].archived;
    wb.sessions[idx].archived = now_arch;
    if now_arch && idx == wb.active_session {
        // Select another unarchived session in the workspace if available
        let wid = active_workspace_id(wb);
        var found: i64 = -1;
        var i = wb.sessions.len - 1;
        while i >= 0 {
            if i != idx && !wb.sessions[i].archived && wb.sessions[i].workspace_id[..] == wid {
                found = i;
                break;
            }
            i -= 1;
        }
        if found >= 0 {
            wb.active_session = found;
        } else {
            let _ = new_session(wb, default_available_harness(wb));
        }
    }
    set_status(wb, if now_arch { "Thread archived" } else { "Thread restored" }, false);
    save_state(wb);
    return true;
}

fn toggle_mcp_server(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.mcp_servers.len { return false; }
    wb.mcp_servers[idx].enabled = !wb.mcp_servers[idx].enabled;
    set_status(wb, str("MCP ", wb.mcp_servers[idx].name[..], if wb.mcp_servers[idx].enabled { " enabled" } else { " disabled" }), false);
    save_state(wb);
    return true;
}

fn add_custom_mcp_server(wb: Workbench&) -> bool {
    let name = trim(wb.mcp_name_input[..]);
    let target = trim(wb.mcp_target_input[..]);
    if name.len == 0 || target.len == 0 {
        set_status(wb, "MCP server name and command/URL are required", true);
        return false;
    }
    if !kcode_model::can_add_mcp_server(wb.mcp_servers.len) {
        set_status(wb, "MCP server limit reached (24)", true);
        return false;
    }
    wb.next_id_seq += 1;
    var m = kcode_model::McpServerConfig {
        transport: wb.mcp_transport_input,
        enabled:   true,
        builtin:   false,
        ..
    };
    kcode_model::copy64(m.id, str("mcp-", wb.next_id_seq));
    kcode_model::copy64(m.name, name);
    kcode_model::copy512(m.target, target);
    kcode_model::copy512(m.args, trim(wb.mcp_args_input[..]));
    wb.mcp_servers.push(m);
    wb.mcp_name_input.clear();
    wb.mcp_target_input.clear();
    wb.mcp_args_input.clear();
    set_status(wb, str("Added MCP server: ", name), false);
    save_state(wb);
    return true;
}

fn remove_mcp_server(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.mcp_servers.len || wb.mcp_servers[idx].builtin { return false; }
    var kept: kcode_model::McpServerConfig[>..] = [];
    for i in wb.mcp_servers.len {
        if i != idx { kept.push(wb.mcp_servers[i]); }
    }
    wb.mcp_servers.clear();
    for m in kept { wb.mcp_servers.push(m); }
    set_status(wb, "Removed custom MCP server", false);
    save_state(wb);
    return true;
}

fn remove_workspace(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.workspaces.len || wb.workspaces.len <= 1 { return false; }
    var kept: kcode_model::Workspace[>..] = [];
    for i in wb.workspaces.len {
        if i != idx { kept.push(wb.workspaces[i]); }
    }
    wb.workspaces.clear();
    for w in kept { wb.workspaces.push(w); }
    if wb.active_workspace >= wb.workspaces.len { wb.active_workspace = wb.workspaces.len - 1; }
    let _ = select_workspace(wb, wb.active_workspace);
    set_status(wb, "Workspace removed", false);
    return true;
}

fn reprobe_environment(wb: Workbench&) {
    kcode_runtime::discover_environment(wb.env, wb.custom_exec[..]);
    set_status(wb, "Re-probed local agents & K toolchain", false);
}

fn dispatch_billet(wb: Workbench&, role: i32, task_raw: const u8[:], now_ms: i64) -> bool {
    let task = trim(task_raw);
    if !kcode_model::valid_billet(role) || task.len == 0 {
        set_status(wb, "Usage: /dispatch <O|B|R|M|S|I|D> <task>", true);
        return false;
    }
    if !wb.env.probed {
        kcode_runtime::discover_environment(wb.env, wb.custom_exec[..]);
    }
    let res = resolve_billet_for_wb(wb, role);
    let harness = if res.harness != kcode_model::HARNESS_AUTO { res.harness } else { default_available_harness(wb) };
    let prev_active = wb.active_session;
    if !new_session(wb, harness) { return false; }
    let new_idx = wb.sessions.len - 1;
    if new_idx < 0 || new_idx >= wb.sessions.len { return false; }

    let code = kcode_model::billet_code(role);
    let bname = kcode_model::billet_name(role, false);
    let task_short = task[..kcode_model::utf8_prefix(task, 48)];
    kcode_model::copy128(wb.sessions[new_idx].title, str("[", code, "] ", bname, " · ", task_short));
    if wb.billet_models[role].model.len > 0 {
        kcode_model::copy128(wb.sessions[new_idx].model, wb.billet_models[role].model[..]);
    }

    // If caller already had a different active session, show the dispatched billet in Split Pane side-by-side!
    if prev_active >= 0 && prev_active < wb.sessions.len && prev_active != new_idx {
        wb.active_session = prev_active;
        wb.secondary_session = new_idx;
        wb.split_chat_open = true;
        wb.focused_pane = 1;
    } else {
        wb.active_session = new_idx;
        wb.focused_pane = 0;
    }
    wb.settings_open = false;
    wb.active_tab = kcode_model::TAB_CHAT;

    var full_prompt: u8[>..] = [];
    full_prompt.append(kcode_model::billet_system_prompt(role));
    full_prompt.append(task);
    return launch_session_turn(wb, new_idx, full_prompt[..], now_ms);
}

fn try_execute_slash_command(wb: Workbench&, cmd_raw: const u8[:], now_ms: i64) -> bool {
    let cmd = trim(cmd_raw);
    if cmd.len < 2 || cmd[0] != '/' { return false; }
    if cmd == "/new" {
        let sidx = active_target_session(wb);
        let h = if sidx >= 0 && sidx < wb.sessions.len { wb.sessions[sidx].harness } else { default_available_harness(wb) };
        let _ = new_session(wb, h);
        return true;
    }
    if cmd == "/model" {
        wb.show_harness_bar = true;
        return true;
    }
    if cmd == "/files" {
        wb.settings_open = false;
        wb.inspector_open = true;
        wb.inspector_tab = kcode_model::TAB_FILES;
        wb.active_tab = kcode_model::TAB_FILES;
        let _ = refresh_files(wb);
        return true;
    }
    if cmd == "/git" {
        wb.settings_open = false;
        wb.inspector_open = true;
        wb.inspector_tab = kcode_model::TAB_GIT;
        wb.active_tab = kcode_model::TAB_GIT;
        let _ = refresh_git(wb);
        return true;
    }
    if cmd == "/terminal" {
        wb.settings_open = false;
        wb.inspector_open = true;
        wb.inspector_tab = kcode_model::TAB_TERMINAL;
        wb.active_tab = kcode_model::TAB_TERMINAL;
        return true;
    }
    if cmd == "/verify" {
        wb.settings_open = false;
        wb.inspector_open = true;
        wb.inspector_tab = kcode_model::TAB_TOOLCHAIN;
        wb.active_tab = kcode_model::TAB_TOOLCHAIN;
        let _ = run_toolchain(wb, "verify");
        return true;
    }
    if cmd == "/settings" {
        wb.settings_open = true;
        wb.active_tab = kcode_model::TAB_ORCHESTRATION;
        return true;
    }
    if cmd == "/fork" {
        let _ = fork_active_session(wb, now_ms);
        return true;
    }
    if cmd == "/goal" {
        let _ = toggle_goal_mode(wb);
        return true;
    }
    if cmd == "/stop" {
        let _ = stop_active_agent(wb);
        return true;
    }
    if cmd == "/clear" {
        let _ = clear_active_session(wb);
        return true;
    }
    if cmd == "/archive" {
        let _ = toggle_archive_session(wb, active_target_session(wb));
        return true;
    }
    if cmd == "/dispatch" {
        wb.settings_open = true;
        wb.settings_tab = kcode_model::SET_TAB_ORCHESTRATION;
        wb.active_tab = kcode_model::TAB_ORCHESTRATION;
        return true;
    }
    if starts_with(cmd, "/dispatch ") {
        let rest = trim(cmd[10..]);
        let sp = find(rest, " ");
        if sp <= 0 {
            set_status(wb, "Usage: /dispatch <O|B|R|M|S|I|D> <task>", true);
            return true;
        }
        let role = kcode_model::parse_billet_code(rest[..sp]);
        if role < 0 {
            set_status(wb, "Unknown billet code (use O, B, R, M, S, I, D)", true);
            return true;
        }
        let _ = dispatch_billet(wb, role, rest[sp + 1..], now_ms);
        return true;
    }
    if starts_with(cmd, "/rename ") {
        return rename_active_session(wb, cmd[8..]);
    }
    return false;
}

// ---------------------------------------------------------------------------
// Phase 1-3 Workbench Controllers: Popovers, Multi-File Tabs, Attachments,
// Prompt History, Tool Cards, Pinning, 7-Billet Models & Git Commit
// ---------------------------------------------------------------------------

fn close_all_popovers(wb: Workbench&) {
    wb.open_popover = POP_NONE;
    wb.popover_target_idx = -1;
    wb.show_skill_picker = false;
    wb.show_harness_bar = false;
    wb.plus_query.clear();
    wb.model_picker_expanded = false;
}

fn clear_archived_sessions(wb: Workbench&) -> i64 {
    var kept: kcode_model::AgentSession[>..] = [];
    var removed: i64 = 0;
    for s in wb.sessions {
        if s.archived { removed += 1; } else { kept.push(s); }
    }
    if removed == 0 { return 0; }
    wb.sessions.clear();
    for s in kept { wb.sessions.push(s); }
    if wb.sessions.len == 0 {
        let _ = new_session(wb, default_available_harness(wb));
    } else if wb.active_session >= wb.sessions.len {
        wb.active_session = 0;
    }
    save_state(wb);
    return removed;
}

fn toggle_popover(wb: Workbench&, pop: i32, target_idx: i64 = -1) {
    if wb.open_popover == pop && wb.popover_target_idx == target_idx {
        close_all_popovers(wb);
        return;
    }
    close_all_popovers(wb);
    wb.open_popover = pop;
    wb.popover_target_idx = target_idx;
    if pop == POP_MODEL { wb.show_harness_bar = true; }
    if pop == POP_BILLET_EDIT && kcode_model::valid_billet(target_idx as i32) {
        kcode_model::copy128(wb.billet_model_input, wb.billet_models[target_idx].model[..]);
    }
}

fn set_inspector_width(wb: Workbench&, w_dp: f32) {
    wb.inspector_width = kcode_model::clamp_inspector_width(w_dp as! i64);
}

fn sync_open_file_tab(wb: Workbench&, rel: const u8[:], lang: const u8[:], line_anchor: i64) {
    for i in wb.open_files.len {
        if wb.open_files[i].rel_path[..] == rel {
            wb.open_files[i].line_anchor = line_anchor;
            wb.active_file_tab = i as i32;
            wb.open_file_anchor_line = line_anchor;
            return;
        }
    }
    if wb.open_files.len >= kcode_model::MAX_OPEN_FILE_TABS {
        var kept: kcode_model::OpenFileTab[>..] = [];
        for i in 1..wb.open_files.len { kept.push(wb.open_files[i]); }
        wb.open_files.clear();
        for t in kept { wb.open_files.push(t); }
    }
    var tab = kcode_model::OpenFileTab { line_anchor: line_anchor, dirty: false, .. };
    kcode_model::copy1024(tab.rel_path, rel);
    kcode_model::copy32(tab.lang, lang);
    wb.open_files.push(tab);
    wb.active_file_tab = (wb.open_files.len - 1) as i32;
    wb.open_file_anchor_line = line_anchor;
}

fn open_file_in_tab(wb: Workbench&, rel: const u8[:], line_anchor: i64) -> bool {
    if !kcode_model::is_safe_rel_path(rel) { return false; }
    if !open_file(wb, rel) { return false; }
    wb.open_file_anchor_line = line_anchor;
    if wb.active_file_tab >= 0 && wb.active_file_tab < wb.open_files.len {
        wb.open_files[wb.active_file_tab].line_anchor = line_anchor;
    }
    wb.settings_open = false;
    wb.inspector_open = true;
    wb.inspector_tab = kcode_model::TAB_FILES;
    wb.active_tab = kcode_model::TAB_FILES;
    close_all_popovers(wb);
    return true;
}

fn select_file_tab(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.open_files.len { return false; }
    let rel = wb.open_files[idx].rel_path;
    let ln = wb.open_files[idx].line_anchor;
    if !open_file(wb, rel[..]) { return false; }
    wb.open_file_anchor_line = ln;
    wb.active_file_tab = idx as i32;
    return true;
}

fn close_file_tab(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.open_files.len { return false; }
    var kept: kcode_model::OpenFileTab[>..] = [];
    for i in wb.open_files.len {
        if i != idx { kept.push(wb.open_files[i]); }
    }
    wb.open_files.clear();
    for t in kept { wb.open_files.push(t); }
    if wb.open_files.len == 0 {
        wb.active_file_tab = -1;
        wb.open_file_path.clear();
        wb.open_file_body.clear();
        wb.open_file_anchor_line = 0;
        return true;
    }
    let next_idx = if idx < wb.open_files.len { idx } else { wb.open_files.len - 1 };
    return select_file_tab(wb, next_idx);
}

fn toggle_session_pin(wb: Workbench&, sidx: i64) -> bool {
    if sidx < 0 || sidx >= wb.sessions.len { return false; }
    wb.sessions[sidx].pinned = !wb.sessions[sidx].pinned;
    save_state(wb);
    return true;
}

fn toggle_tool_item_expanded(wb: Workbench&, item_idx: i64) -> bool {
    if item_idx < 0 || item_idx >= wb.items.len { return false; }
    let r = wb.items[item_idx].role;
    if r != kcode_model::ROLE_TOOL && r != kcode_model::ROLE_THINKING { return false; }
    wb.items[item_idx].expanded = !wb.items[item_idx].expanded;
    return true;
}

fn record_prompt_history(wb: Workbench&, prompt: const u8[:]) {
    let p = trim(prompt);
    if p.len == 0 { return; }
    if wb.prompt_history.len > 0 && wb.prompt_history[wb.prompt_history.len - 1].text[..] == p {
        wb.prompt_hist_cursor = -1;
        return;
    }
    if wb.prompt_history.len >= kcode_model::MAX_PROMPT_HISTORY {
        var kept: PromptHistEntry[>..] = [];
        for i in 1..wb.prompt_history.len { kept.push(wb.prompt_history[i]); }
        wb.prompt_history.clear();
        for h in kept { wb.prompt_history.push(h); }
    }
    var he = PromptHistEntry { .. };
    kcode_model::copy1024(he.text, p);
    wb.prompt_history.push(he);
    wb.prompt_hist_cursor = -1;
    wb.prompt_draft_saved.clear();
}

fn navigate_prompt_history(wb: Workbench&, up: bool) -> bool {
    if wb.prompt_history.len == 0 { return false; }
    if up {
        if wb.prompt_hist_cursor < 0 {
            kcode_model::copy4096(wb.prompt_draft_saved, wb.chat_input[..]);
            wb.prompt_hist_cursor = wb.prompt_history.len - 1;
        } else if wb.prompt_hist_cursor > 0 {
            wb.prompt_hist_cursor -= 1;
        } else {
            return false;
        }
        kcode_model::copy4096(wb.chat_input, wb.prompt_history[wb.prompt_hist_cursor].text[..]);
        wb.chat_cursor = -1;
        wb.chat_anchor = -1;
        return true;
    } else {
        if wb.prompt_hist_cursor < 0 { return false; }
        if wb.prompt_hist_cursor + 1 < wb.prompt_history.len {
            wb.prompt_hist_cursor += 1;
            kcode_model::copy4096(wb.chat_input, wb.prompt_history[wb.prompt_hist_cursor].text[..]);
        } else {
            wb.prompt_hist_cursor = -1;
            kcode_model::copy4096(wb.chat_input, wb.prompt_draft_saved[..]);
        }
        wb.chat_cursor = -1;
        wb.chat_anchor = -1;
        return true;
    }
}

fn add_attachment(wb: Workbench&, abs_path: const u8[:], size_bytes: i64) -> bool {
    let p = trim(abs_path);
    if p.len == 0 || wb.attachments.len >= kcode_model::MAX_WORK_ATTACHMENTS { return false; }
    for a in wb.attachments {
        if a.path[..] == p { return true; }
    }
    var att = kcode_model::WorkAttachment { size_bytes: size_bytes, .. };
    kcode_model::copy1024(att.path, p);
    dir_basename(p, att.name);
    let low = p;
    att.is_image = ends_with(low, ".png") || ends_with(low, ".jpg") || ends_with(low, ".jpeg") || ends_with(low, ".webp") || ends_with(low, ".gif");
    wb.attachments.push(att);
    return true;
}

fn remove_attachment(wb: Workbench&, idx: i64) -> bool {
    if idx < 0 || idx >= wb.attachments.len { return false; }
    var kept: kcode_model::WorkAttachment[>..] = [];
    for i in wb.attachments.len {
        if i != idx { kept.push(wb.attachments[i]); }
    }
    wb.attachments.clear();
    for a in kept { wb.attachments.push(a); }
    return true;
}

fn set_billet_binding(wb: Workbench&, role: i32, harness: i32, model: const u8[:]) -> bool {
    if !kcode_model::valid_billet(role) || !kcode_model::valid_override(harness) { return false; }
    wb.billet_overrides[role] = harness;
    kcode_model::copy128(wb.billet_models[role].model, trim(model));
    save_state(wb);
    return true;
}

fn reset_all_billets(wb: Workbench&) {
    for r in kcode_model::BILLET_COUNT {
        wb.billet_overrides[r] = kcode_model::HARNESS_AUTO;
        wb.billet_models[r].model.clear();
    }
    save_state(wb);
}

fn commit_git_changes(wb: Workbench&) -> bool {
    let root = active_root(wb);
    if root.len == 0 { return false; }
    var err: u8[>..] = [];
    let ok = kcode_runtime::git_commit(wb.env, root, wb.git_commit_msg[..], wb.settings.commit_credit, err);
    if ok {
        wb.git_commit_msg.clear();
        let _ = refresh_git(wb);
        set_status(wb, "Git commit succeeded", false);
    } else {
        set_status(wb, if err.len > 0 { err[..] } else { "Git commit failed" }, true);
    }
    return ok;
}

fn clear_terminal_output(wb: Workbench&) {
    wb.terminal_output.clear();
}
