// Pure-K KCode Domain Layer: workspaces, sessions, transcripts, real Claude/Codex
// NDJSON wire parsers, 7-billet command orchestration resolver, 13 built-in tactical
// skills catalog, Git/K-verify parsers, path safety, and JSON persistence codec.
// Zero I/O, zero OS/UI dependencies — verifiable directly via `k verify`.

namespace kcode_model;

import std;
import json;
import .json_codec;

// Supported coding-agent harnesses (full KCode roster: 8 harnesses)
const HARNESS_CLAUDE:   i32 = 0;
const HARNESS_CODEX:    i32 = 1;
const HARNESS_OPENCODE: i32 = 2;
const HARNESS_CUSTOM:   i32 = 3;
const HARNESS_CURSOR:   i32 = 4;
const HARNESS_DEVIN:    i32 = 5;
const HARNESS_HERMES:   i32 = 6;
const HARNESS_PI:       i32 = 7;
const HARNESS_COUNT:    i32 = 8;
const HARNESS_AUTO:     i32 = -1;

// Execution permission modes (exact 4-tier parity with real KCode AccessMode)
const ACCESS_SUPERVISED: i32 = 0; // 需批准: ask before commands & file edits
const ACCESS_AUTO_EDIT:  i32 = 1; // 自动接受编辑: auto-apply edits, ask before commands
const ACCESS_AUTO:       i32 = 2; // 自动: agent reviews risk, asks only when risky
const ACCESS_FULL:       i32 = 3; // 完全访问: run commands & edits without asking

// Inspector width & multi-file tab / attachment bounds
const INSPECTOR_MIN_W:       i64 = 300;
const INSPECTOR_MAX_W:       i64 = 720;
const INSPECTOR_DEFAULT_W:   i64 = 420;
const MAX_WORK_ATTACHMENTS:  i64 = 8;
const MAX_OPEN_FILE_TABS:    i64 = 8;
const MAX_PROMPT_HISTORY:    i64 = 64;

// Reasoning effort levels
const EFFORT_LOW:    i32 = 0;
const EFFORT_MEDIUM: i32 = 1;
const EFFORT_HIGH:   i32 = 2;
const EFFORT_MAX:    i32 = 3;
const EFFORT_COUNT:  i32 = 4;

// KCode Settings navigation pages (full parity with Rust KCode Settings)
const SET_TAB_GENERAL:       i32 = 0;
const SET_TAB_PROVIDERS:     i32 = 1;
const SET_TAB_ORCHESTRATION: i32 = 2;
const SET_TAB_SKILLS:        i32 = 3;
const SET_TAB_MCP:           i32 = 4;
const SET_TAB_PROJECTS:      i32 = 5;
const SET_TAB_ARCHIVED:      i32 = 6;
const SET_TAB_GITHUB:        i32 = 7;
const SET_TAB_SHORTCUTS:     i32 = 8;
const SET_TAB_COUNT:         i32 = 9;

const MAX_OPEN_SESSION_TABS: i32 = 6;
const MAX_NAV_HISTORY:       i32 = 24;
const MAX_TERM_TABS:         i32 = 4;

// Sidebar thread filter tabs (matches KChat's familiar filter bar)
const THREAD_FILTER_ALL:      i32 = 0;
const THREAD_FILTER_ACTIVE:   i32 = 1;
const THREAD_FILTER_ARCHIVED: i32 = 2;
const THREAD_FILTER_COUNT:    i32 = 3;

// MCP server transport kinds & bounds
const MCP_STDIO:       i32 = 0;
const MCP_HTTP:        i32 = 1;
const MAX_MCP_SERVERS: i64 = 24;

// Goal mode token budget bounds
const MIN_GOAL_BUDGET: i64 = 10000;
const MAX_GOAL_BUDGET: i64 = 2000000;

// Built-in KCode `/` slash command catalog size
const SLASH_CMD_COUNT: i32 = 15;

// Transcript item roles
const ROLE_USER:      i32 = 0;
const ROLE_ASSISTANT: i32 = 1;
const ROLE_TOOL:      i32 = 2;
const ROLE_THINKING:  i32 = 3;
const ROLE_SYSTEM:    i32 = 4;
const ROLE_ERROR:     i32 = 5;

// Tool execution status
const TOOL_RUNNING: i32 = 0;
const TOOL_OK:      i32 = 1;
const TOOL_ERR:     i32 = 2;

// Normalized agent stream event kinds
const EVT_NONE:             i32 = 0;
const EVT_SESSION_INIT:     i32 = 1;
const EVT_TEXT_DELTA:       i32 = 2;
const EVT_ASSISTANT_TEXT:   i32 = 3;
const EVT_THINKING_DELTA:   i32 = 4;
const EVT_TOOL_START:       i32 = 5;
const EVT_TOOL_DONE:        i32 = 6;
const EVT_TURN_RESULT:      i32 = 7;
const EVT_ERROR:            i32 = 8;
const EVT_APPROVAL_REQUEST: i32 = 9;

// Approval state machine constants
const APPROVAL_NONE:     i32 = 0;
const APPROVAL_PENDING:  i32 = 1;
const APPROVAL_APPROVED: i32 = 2;
const APPROVAL_DENIED:   i32 = 3;

// Concurrency & queue bounds
const MAX_CONCURRENT_AGENTS: i64 = 6;
const MAX_QUEUED_PROMPTS:    i64 = 16;
const PTY_MIN_ROWS:          i32 = 10;
const PTY_MAX_ROWS:          i32 = 200;
const PTY_MIN_COLS:          i32 = 40;
const PTY_MAX_COLS:          i32 = 300;

// 7-billet command orchestration constants (Kburn topology)
const BILLET_COUNT: i32 = 7;
const BILLET_O:     i32 = 0; // Commander (orchestrate_only)
const BILLET_B:     i32 = 1; // Assault (code_ok)
const BILLET_R:     i32 = 2; // Recon (code_ok)
const BILLET_M:     i32 = 3; // Integrator (glue_ok)
const BILLET_S:     i32 = 4; // Chief of Staff (docs_ok)
const BILLET_I:     i32 = 5; // Intel Specialist (code_ok)
const BILLET_D:     i32 = 6; // Archivist (docs_only)

const BILLET_STATUS_AUTO:        i32 = 0;
const BILLET_STATUS_CUSTOM:      i32 = 1;
const BILLET_STATUS_FALLBACK:    i32 = 2;
const BILLET_STATUS_UNAVAILABLE: i32 = 3;

// Built-in tactical skills (12 Kburn + klang)
const SKILL_COUNT:   i32 = 13;
const PHASE_SETUP:   i32 = 0;
const PHASE_EXECUTE: i32 = 1;
const PHASE_REVIEW:  i32 = 2;

// Workbench primary tabs
const TAB_CHAT:          i32 = 0;
const TAB_FILES:         i32 = 1;
const TAB_GIT:           i32 = 2;
const TAB_TERMINAL:      i32 = 3;
const TAB_ORCHESTRATION: i32 = 4;
const TAB_TOOLCHAIN:     i32 = 5;
const TAB_COUNT:         i32 = 6;

// Git sub-tabs
const GIT_TAB_CHANGES:  i32 = 0;
const GIT_TAB_HISTORY:  i32 = 1;
const GIT_TAB_BRANCHES: i32 = 2;
const GIT_TAB_PRS:      i32 = 3;

// Safety bounds
const MAX_PATH_BYTES:     i64 = 1024;
const MAX_PROMPT_BYTES:   i64 = 16384;
const MAX_ITEM_TEXT:      i64 = 8192;
const MAX_TRANSCRIPT_LEN: i64 = 600;
const MAX_SESSIONS:       i64 = 64;
const MAX_WORKSPACES:     i64 = 24;
const MAX_TERMINAL_BYTES: i64 = 131072;
const MAX_TOKENS:         i64 = 1_000_000_000_000;

struct HarnessInfo {
    kind:       i32       = HARNESS_CLAUDE,
    available:  bool      = false,
    executable: u8[..512] = "",
    version:    u8[..128] = "",
}

struct Workspace {
    id:          u8[..64]   = "",
    name:        u8[..128]  = "",
    root_path:   u8[..1024] = "",
    branch:      u8[..128]  = "",
    is_git:      bool       = false,
    dirty_count: i64        = 0,
}

struct TranscriptItem {
    session_id:   u8[..64]   = "",
    role:         i32        = ROLE_ASSISTANT,
    tool_status:  i32        = TOOL_OK,
    tool_name:    u8[..64]   = "",
    tool_summary: u8[..256]  = "",
    tool_input:   u8[..2048] = "",
    tool_output:  u8[..4096] = "",
    duration_ms:  i64        = 0,
    expanded:     bool       = false,
    text:         u8[..8192] = "",
    timestamp_ms: i64        = 0,
}

struct AgentSession {
    id:                  u8[..64]  = "",
    workspace_id:        u8[..64]  = "",
    parent_session_id:   u8[..64]  = "",
    title:               u8[..128] = "",
    harness:             i32       = HARNESS_CLAUDE,
    model:               u8[..128] = "",
    access_mode:         i32       = ACCESS_AUTO_EDIT,
    effort:              i32       = EFFORT_MEDIUM,
    k_first:             bool      = true,
    plan_mode:           bool      = false,
    pinned:              bool      = false,
    auto_titled:         bool      = false,
    checkout_worktree:   bool      = false,
    worktree_branch:     u8[..128] = "",
    archived:            bool      = false,
    goal_enabled:        bool      = false,
    goal_budget_tokens:  i64       = 100000,
    external_session_id: u8[..128] = "",
    running:             bool      = false,
    streamed_text:       bool      = false,
    unread:              bool      = false,
    auto_approve_session: bool      = false,
    has_approval:        bool      = false,
    queued_count:        i32       = 0,
    created_ms:          i64       = 0,
    updated_ms:          i64       = 0,
    input_tokens:        i64       = 0,
    cache_read_tokens:   i64       = 0,
    output_tokens:       i64       = 0,
    cost_micro_usd:      i64       = 0,
}

struct WorkAttachment {
    path:       u8[..1024] = "",
    name:       u8[..128]  = "",
    size_bytes: i64        = 0,
    is_image:   bool       = false,
}

struct OpenFileTab {
    rel_path:    u8[..1024] = "",
    lang:        u8[..32]   = "TEXT",
    line_anchor: i64        = 0,
    dirty:       bool       = false,
}

struct AnsiSpan {
    start:   i64  = 0,
    end:     i64  = 0,
    fg_code: i32  = -1,
    bold:    bool = false,
    dim:     bool = false,
}

struct McpServerConfig {
    id:        u8[..64]  = "",
    name:      u8[..64]  = "",
    transport: i32       = MCP_HTTP,
    target:    u8[..512] = "",
    args:      u8[..512] = "",
    enabled:   bool      = false,
    builtin:   bool      = false,
}

struct KCodeSettings {
    default_access_mode:     i32       = ACCESS_AUTO_EDIT,
    default_effort:          i32       = EFFORT_MEDIUM,
    default_k_first:         bool      = true,
    send_with_cmd_enter:     bool      = false,
    compact_mode:            bool      = true,
    escape_stops_run:        bool      = true,
    keep_running_after_quit: bool      = false,
    commit_credit:           bool      = true,
    native_subagents:        bool      = true,
    code_mode:               bool      = true,
    kcode_mcp_only:          bool      = false,
    desktop_notifications:   bool      = true,
    sound_chimes:            bool      = true,
    worktree_custom_dir:     u8[..512] = "",
}

struct PendingApproval {
    state:          i32        = APPROVAL_NONE,
    session_id:     u8[..64]   = "",
    request_id:     u8[..128]  = "",
    tool_name:      u8[..64]   = "",
    tool_summary:   u8[..256]  = "",
    raw_input_json: u8[..4096] = "",
}

struct QueuedPrompt {
    session_id: u8[..64]   = "",
    text:       u8[..4096] = "",
}

struct WorktreeItem {
    path:    u8[..1024] = "",
    branch:  u8[..128]  = "",
    head:    u8[..32]   = "",
    is_main: bool       = false,
}

struct StreamEvent {
    kind:           i32        = EVT_NONE,
    session_id:     u8[..128]  = "",
    model:          u8[..128]  = "",
    request_id:     u8[..128]  = "",
    tool_name:      u8[..64]   = "",
    tool_summary:   u8[..256]  = "",
    raw_input_json: u8[..4096] = "",
    is_error:          bool       = false,
    input_tokens:      i64        = 0,
    cache_read_tokens: i64        = 0,
    output_tokens:     i64        = 0,
    cost_micro_usd:    i64        = 0,
    text:              u8[..8192] = "",
}

struct FileEntry {
    name:   u8[..256]  = "",
    rel:    u8[..1024] = "",
    is_dir: bool       = false,
    size:   i64        = 0,
}

struct SearchHit {
    file:    u8[..512] = "",
    line:    i64       = 0,
    snippet: u8[..256] = "",
}

struct GitChange {
    status:    u8[..8]   = "",
    path:      u8[..512] = "",
    staged:    bool      = false,
    unstaged:  bool      = false,
    untracked: bool      = false,
}

struct GitCommit {
    hash:    u8[..32]  = "",
    subject: u8[..256] = "",
}

struct PullRequestItem {
    number: i64       = 0,
    title:  u8[..256] = "",
    state:  u8[..24]  = "",
    branch: u8[..128] = "",
    author: u8[..64]  = "",
}

struct BilletResolution {
    role:    i32 = BILLET_O,
    status:  i32 = BILLET_STATUS_UNAVAILABLE,
    harness: i32 = HARNESS_AUTO,
}

struct VerifySummary {
    parsed:          bool = false,
    passed:          bool = false,
    obligations:     i64  = 0,
    compiler_proved: i64  = 0,
    smt_verified:    i64  = 0,
    failed:          i64  = 0,
    unknown:         i64  = 0,
}

// ---------------------------------------------------------------------------
// UTF-8 safe bounded copy helpers
// ---------------------------------------------------------------------------

fn utf8_prefix(src: const u8[:], cap: i64) -> i64
    requires nonneg_cap: cap >= 0
    ensures bounded: result >= 0 && result <= src.len && result <= cap
{
    if src.len <= cap { return src.len; }
    var end = cap;
    while end > 0 && (src[end] & 0xc0) == 0x80
        invariant valid_end: end >= 0 && end <= cap && end <= src.len
    {
        end -= 1;
    }
    return end;
}

fn copy8(dst: u8[..8]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 8);
    if n > 0 { dst.append(src[..n]); }
}

fn copy32(dst: u8[..32]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 32);
    if n > 0 { dst.append(src[..n]); }
}

fn copy64(dst: u8[..64]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 64);
    if n > 0 { dst.append(src[..n]); }
}

fn copy128(dst: u8[..128]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 128);
    if n > 0 { dst.append(src[..n]); }
}

fn copy256(dst: u8[..256]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 256);
    if n > 0 { dst.append(src[..n]); }
}

fn copy512(dst: u8[..512]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 512);
    if n > 0 { dst.append(src[..n]); }
}

fn copy1024(dst: u8[..1024]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 1024);
    if n > 0 { dst.append(src[..n]); }
}

fn copy4096(dst: u8[..4096]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 4096);
    if n > 0 { dst.append(src[..n]); }
}

fn copy8192(dst: u8[..8192]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 8192);
    if n > 0 { dst.append(src[..n]); }
}

fn append8192(dst: u8[..8192]&, src: const u8[:]) -> i64 {
    let room = 8192 - dst.len;
    if room <= 0 || src.len == 0 { return 0; }
    let n = utf8_prefix(src, room);
    if n > 0 { dst.append(src[..n]); }
    return n;
}

// ---------------------------------------------------------------------------
// Verified domain guards & state transitions
// ---------------------------------------------------------------------------

fn valid_harness(h: i32) -> bool
    ensures range: result == (h >= 0 && h < HARNESS_COUNT)
{
    return h >= 0 && h < HARNESS_COUNT;
}

fn valid_override(h: i32) -> bool
    ensures range: result == (h == HARNESS_AUTO || (h >= 0 && h < HARNESS_COUNT))
{
    return h == HARNESS_AUTO || (h >= 0 && h < HARNESS_COUNT);
}

fn valid_access_mode(mode: i32) -> bool
    ensures range: result == (mode >= ACCESS_SUPERVISED && mode <= ACCESS_FULL)
{
    return mode >= ACCESS_SUPERVISED && mode <= ACCESS_FULL;
}

fn next_access_mode(mode: i32) -> i32
    requires valid: mode >= ACCESS_SUPERVISED && mode <= ACCESS_FULL
    ensures still_valid: result >= ACCESS_SUPERVISED && result <= ACCESS_FULL
    ensures changes: result != mode
{
    if mode == ACCESS_SUPERVISED { return ACCESS_AUTO_EDIT; }
    if mode == ACCESS_AUTO_EDIT { return ACCESS_AUTO; }
    if mode == ACCESS_AUTO { return ACCESS_FULL; }
    return ACCESS_SUPERVISED;
}

fn clamp_inspector_width(w: i64) -> i64
    ensures bounded: result >= INSPECTOR_MIN_W && result <= INSPECTOR_MAX_W
    ensures preserves_valid: w < INSPECTOR_MIN_W || w > INSPECTOR_MAX_W || result == w
{
    if w < INSPECTOR_MIN_W { return INSPECTOR_MIN_W; }
    if w > INSPECTOR_MAX_W { return INSPECTOR_MAX_W; }
    return w;
}

fn copy2048(dst: u8[..2048]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 2048);
    if n > 0 { dst.append(src[..n]); }
}

fn valid_tab(tab: i32) -> bool
    ensures range: result == (tab >= 0 && tab < TAB_COUNT)
{
    return tab >= 0 && tab < TAB_COUNT;
}

fn clamp_tab(tab: i32) -> i32
    ensures bounded: result >= 0 && result < TAB_COUNT
    ensures preserves_valid: tab < 0 || tab >= TAB_COUNT || result == tab
{
    if tab < 0 || tab >= TAB_COUNT { return TAB_CHAT; }
    return tab;
}

fn valid_billet(role: i32) -> bool
    ensures range: result == (role >= 0 && role < BILLET_COUNT)
{
    return role >= 0 && role < BILLET_COUNT;
}

fn next_billet_override(current: i32) -> i32
    requires valid: current == HARNESS_AUTO || (current >= 0 && current < HARNESS_COUNT)
    ensures still_valid: result == HARNESS_AUTO || (result >= 0 && result < HARNESS_COUNT)
    ensures changes: result != current
{
    if current == HARNESS_AUTO { return HARNESS_CLAUDE; }
    if current + 1 < HARNESS_COUNT { return current + 1; }
    return HARNESS_AUTO;
}

fn harness_bit(h: i32) -> i32
    requires valid: h >= 0 && h < HARNESS_COUNT
    ensures positive: result >= 1 && result <= 128
{
    if h == HARNESS_CLAUDE { return 1; }
    if h == HARNESS_CODEX { return 2; }
    if h == HARNESS_OPENCODE { return 4; }
    if h == HARNESS_CUSTOM { return 8; }
    if h == HARNESS_CURSOR { return 16; }
    if h == HARNESS_DEVIN { return 32; }
    if h == HARNESS_HERMES { return 64; }
    return 128;
}

fn harness_is_available(avail_mask: i32, h: i32) -> bool
    requires valid: h >= 0 && h < HARNESS_COUNT
{
    return (avail_mask & harness_bit(h)) != 0;
}

// Primary and secondary preferred harness for each Kburn billet.
fn billet_primary_harness(role: i32) -> i32
    requires valid: role >= 0 && role < BILLET_COUNT
    ensures valid_h: result == HARNESS_CLAUDE || result == HARNESS_CODEX
{
    if role == BILLET_B || role == BILLET_M { return HARNESS_CODEX; }
    return HARNESS_CLAUDE;
}

fn billet_secondary_harness(role: i32) -> i32
    requires valid: role >= 0 && role < BILLET_COUNT
    ensures valid_h: result == HARNESS_CLAUDE || result == HARNESS_CODEX
    ensures distinct: result != (if role == BILLET_B || role == BILLET_M { HARNESS_CODEX } else { HARNESS_CLAUDE })
{
    if role == BILLET_B || role == BILLET_M { return HARNESS_CLAUDE; }
    return HARNESS_CODEX;
}

fn pick_available_fallback(role: i32, has_claude: bool, has_codex: bool, has_opencode: bool, has_custom: bool) -> i32
    requires valid: role >= 0 && role < BILLET_COUNT
    ensures valid_choice: result == HARNESS_AUTO || (result >= 0 && result < HARNESS_COUNT)
    ensures chosen_available: (result != HARNESS_CLAUDE || has_claude) && (result != HARNESS_CODEX || has_codex) && (result != HARNESS_OPENCODE || has_opencode) && (result != HARNESS_CUSTOM || has_custom)
    ensures none_only_when_empty: result != HARNESS_AUTO || (!has_claude && !has_codex && !has_opencode && !has_custom)
{
    if role == BILLET_B || role == BILLET_M {
        if has_codex { return HARNESS_CODEX; }
        if has_claude { return HARNESS_CLAUDE; }
    } else {
        if has_claude { return HARNESS_CLAUDE; }
        if has_codex { return HARNESS_CODEX; }
    }
    if has_opencode { return HARNESS_OPENCODE; }
    if has_custom { return HARNESS_CUSTOM; }
    return HARNESS_AUTO;
}

fn is_override_available(override_h: i32, has_claude: bool, has_codex: bool, has_opencode: bool, has_custom: bool) -> bool
    requires valid_ovr: override_h == HARNESS_AUTO || (override_h >= 0 && override_h < HARNESS_COUNT)
    ensures auto_is_false: override_h != HARNESS_AUTO || !result
    ensures requires_avail: !result || ((override_h == HARNESS_CLAUDE && has_claude) || (override_h == HARNESS_CODEX && has_codex) || (override_h == HARNESS_OPENCODE && has_opencode) || (override_h == HARNESS_CUSTOM && has_custom))
{
    if override_h == HARNESS_CLAUDE { return has_claude; }
    if override_h == HARNESS_CODEX { return has_codex; }
    if override_h == HARNESS_OPENCODE { return has_opencode; }
    if override_h == HARNESS_CUSTOM { return has_custom; }
    return false;
}

fn resolve_billet_harness(override_h: i32, ovr_ok: bool, fallback_h: i32) -> i32
    requires valid_ovr: override_h == HARNESS_AUTO || (override_h >= 0 && override_h < HARNESS_COUNT)
    requires valid_fb: fallback_h == HARNESS_AUTO || (fallback_h >= 0 && fallback_h < HARNESS_COUNT)
    requires ovr_not_auto: !ovr_ok || override_h != HARNESS_AUTO
    ensures ready_in_range: result == HARNESS_AUTO || (result >= 0 && result < HARNESS_COUNT)
    ensures honors_override: !ovr_ok || result == override_h
    ensures uses_fallback: ovr_ok || result == fallback_h
{
    if ovr_ok { return override_h; }
    return fallback_h;
}

fn resolve_billet_status(override_h: i32, ovr_ok: bool, has_fallback: bool) -> i32
    requires valid_ovr: override_h == HARNESS_AUTO || (override_h >= 0 && override_h < HARNESS_COUNT)
    requires ovr_implies_not_auto: !ovr_ok || override_h != HARNESS_AUTO
    ensures valid_status: result >= BILLET_STATUS_AUTO && result <= BILLET_STATUS_UNAVAILABLE
    ensures custom_when_ok: !ovr_ok || result == BILLET_STATUS_CUSTOM
    ensures unavailable_when_none: (ovr_ok || has_fallback) || result == BILLET_STATUS_UNAVAILABLE
    ensures fallback_when_overridden: (ovr_ok || !has_fallback || override_h == HARNESS_AUTO) || result == BILLET_STATUS_FALLBACK
{
    if ovr_ok { return BILLET_STATUS_CUSTOM; }
    if !has_fallback { return BILLET_STATUS_UNAVAILABLE; }
    if override_h != HARNESS_AUTO { return BILLET_STATUS_FALLBACK; }
    return BILLET_STATUS_AUTO;
}

fn pick_extra_fallback(has_cursor: bool, has_devin: bool, has_hermes: bool, has_pi: bool) -> i32
    ensures valid_choice: result == HARNESS_AUTO || (result >= HARNESS_CURSOR && result < HARNESS_COUNT)
    ensures chosen_available: (result != HARNESS_CURSOR || has_cursor) && (result != HARNESS_DEVIN || has_devin) && (result != HARNESS_HERMES || has_hermes) && (result != HARNESS_PI || has_pi)
    ensures none_only_when_empty: result != HARNESS_AUTO || (!has_cursor && !has_devin && !has_hermes && !has_pi)
{
    if has_cursor { return HARNESS_CURSOR; }
    if has_devin { return HARNESS_DEVIN; }
    if has_hermes { return HARNESS_HERMES; }
    if has_pi { return HARNESS_PI; }
    return HARNESS_AUTO;
}

fn is_extra_override_available(override_h: i32, has_cursor: bool, has_devin: bool, has_hermes: bool, has_pi: bool) -> bool
    requires valid_ovr: override_h == HARNESS_AUTO || (override_h >= 0 && override_h < HARNESS_COUNT)
    ensures auto_is_false: override_h != HARNESS_AUTO || !result
    ensures requires_avail: !result || ((override_h == HARNESS_CURSOR && has_cursor) || (override_h == HARNESS_DEVIN && has_devin) || (override_h == HARNESS_HERMES && has_hermes) || (override_h == HARNESS_PI && has_pi))
{
    if override_h == HARNESS_CURSOR { return has_cursor; }
    if override_h == HARNESS_DEVIN { return has_devin; }
    if override_h == HARNESS_HERMES { return has_hermes; }
    if override_h == HARNESS_PI { return has_pi; }
    return false;
}

fn resolve_billet_8(
    role: i32, override_h: i32,
    has_claude: bool, has_codex: bool, has_opencode: bool, has_custom: bool,
    has_cursor: bool, has_devin: bool, has_hermes: bool, has_pi: bool,
) -> BilletResolution {
    if role < 0 || role >= BILLET_COUNT {
        return BilletResolution { role: BILLET_O, status: BILLET_STATUS_UNAVAILABLE, harness: HARNESS_AUTO };
    }
    let ovr = if valid_override(override_h) { override_h } else { HARNESS_AUTO };
    let ovr_ok = is_override_available(ovr, has_claude, has_codex, has_opencode, has_custom) ||
                 is_extra_override_available(ovr, has_cursor, has_devin, has_hermes, has_pi);
    let fb_core = pick_available_fallback(role, has_claude, has_codex, has_opencode, has_custom);
    let fb = if fb_core != HARNESS_AUTO { fb_core } else { pick_extra_fallback(has_cursor, has_devin, has_hermes, has_pi) };
    return BilletResolution {
        role: role,
        status: resolve_billet_status(ovr, ovr_ok, fb != HARNESS_AUTO),
        harness: resolve_billet_harness(ovr, ovr_ok, fb),
    };
}

fn resolve_billet(role: i32, override_h: i32, has_claude: bool, has_codex: bool, has_opencode: bool, has_custom: bool) -> BilletResolution {
    return resolve_billet_8(role, override_h, has_claude, has_codex, has_opencode, has_custom, false, false, false, false);
}

fn add_tokens_bounded(current: i64, delta: i64) -> i64
    requires nonneg_cur: current >= 0 && current <= MAX_TOKENS
    requires nonneg_delta: delta >= 0
    ensures bounded: result >= current && result <= MAX_TOKENS
{
    if delta >= MAX_TOKENS - current { return MAX_TOKENS; }
    return current + delta;
}

fn can_admit_agent(active_count: i64) -> bool
    requires nonneg: active_count >= 0
    ensures bounded: result == (active_count < MAX_CONCURRENT_AGENTS)
{
    return active_count < MAX_CONCURRENT_AGENTS;
}

fn can_enqueue_prompt(queued_len: i64) -> bool
    requires nonneg: queued_len >= 0
    ensures bounded: result == (queued_len < MAX_QUEUED_PROMPTS)
{
    return queued_len < MAX_QUEUED_PROMPTS;
}

fn valid_split_secondary(primary: i64, secondary: i64, total: i64) -> bool
    requires nonneg_total: total >= 0
    ensures distinct_in_range: result == (secondary >= 0 && secondary < total && secondary != primary)
{
    return secondary >= 0 && secondary < total && secondary != primary;
}

fn next_approval_state(state: i32, allow: bool) -> i32
    requires valid: state >= APPROVAL_NONE && state <= APPROVAL_DENIED
    ensures still_valid: result >= APPROVAL_NONE && result <= APPROVAL_DENIED
    ensures resolves_pending: state != APPROVAL_PENDING || (result == (if allow { APPROVAL_APPROVED } else { APPROVAL_DENIED }))
    ensures stable_when_idle: state == APPROVAL_PENDING || result == state
{
    if state != APPROVAL_PENDING { return state; }
    return if allow { APPROVAL_APPROVED } else { APPROVAL_DENIED };
}

fn clamp_pty_rows(rows: i32) -> i32
    ensures bounded: result >= PTY_MIN_ROWS && result <= PTY_MAX_ROWS
{
    if rows < PTY_MIN_ROWS { return PTY_MIN_ROWS; }
    if rows > PTY_MAX_ROWS { return PTY_MAX_ROWS; }
    return rows;
}

fn clamp_pty_cols(cols: i32) -> i32
    ensures bounded: result >= PTY_MIN_COLS && result <= PTY_MAX_COLS
{
    if cols < PTY_MIN_COLS { return PTY_MIN_COLS; }
    if cols > PTY_MAX_COLS { return PTY_MAX_COLS; }
    return cols;
}

// Rejects empty branch names, leading '-', "..", spaces, control chars, or git metacharacters.
fn is_safe_branch_name(name: const u8[:]) -> bool
    ensures non_empty: !result || (name.len > 0 && name.len <= 128)
    ensures no_leading_dash: !result || (name[0] != '-' && name[0] != '/' && name[0] != '.')
{
    if name.len == 0 || name.len > 128 { return false; }
    if name[0] == '-' || name[0] == '/' || name[0] == '.' { return false; }
    if name[name.len - 1] == '/' || name[name.len - 1] == '.' { return false; }
    var i: i64 = 0;
    while i < name.len
        invariant bounded_i: i >= 0 && i <= name.len
    {
        let b = name[i];
        if b <= 32 || b == 127 || b == '~' || b == '^' || b == ':' || b == '?' || b == '*' || b == '[' || b == '\\' {
            return false;
        }
        if i + 1 < name.len && b == '.' && name[i + 1] == '.' { return false; }
        i += 1;
    }
    return true;
}

// Rejects empty paths, absolute paths, NUL bytes, backslashes, and `..` traversal segments.
fn is_safe_rel_path(path: const u8[:]) -> bool
    ensures non_empty: !result || (path.len > 0 && path.len <= MAX_PATH_BYTES)
    ensures not_abs: !result || path[0] != '/'
{
    if path.len == 0 || path.len > MAX_PATH_BYTES { return false; }
    if path[0] == '/' || path[0] == '\\' { return false; }
    var seg_start: i64 = 0;
    var i:         i64 = 0;
    while i < path.len
        invariant bounded_i: i >= 0 && i <= path.len
        invariant bounded_seg: seg_start >= 0 && seg_start <= i
    {
        if path[i] == 0 || path[i] == '\\' { return false; }
        if path[i] == '/' {
            let seg_len = i - seg_start;
            if seg_len == 2 && path[seg_start] == '.' && path[seg_start + 1] == '.' {
                return false;
            }
            seg_start = i + 1;
        }
        i += 1;
    }
    let tail_len = path.len - seg_start;
    if tail_len == 2 && path[seg_start] == '.' && path[seg_start + 1] == '.' {
        return false;
    }
    return true;
}

fn is_valid_abs_dir_path(path: const u8[:]) -> bool
    ensures bounded: !result || (path.len > 0 && path.len <= MAX_PATH_BYTES && path[0] == '/')
{
    if path.len == 0 || path.len > MAX_PATH_BYTES || path[0] != '/' { return false; }
    var i: i64 = 0;
    while i < path.len
        invariant bounded_i: i >= 0 && i <= path.len
    {
        if path[i] == 0 || path[i] == '\n' || path[i] == '\r' { return false; }
        i += 1;
    }
    return true;
}

// Computes the parent of a relative workspace path. Returns false if already at root.
fn parent_rel_path(rel: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if rel.len == 0 || rel == "." { return false; }
    var end = rel.len;
    while end > 0 && rel[end - 1] == '/' { end -= 1; }
    if end == 0 { return false; }
    var slash: i64 = -1;
    var i:     i64 = 0;
    while i < end {
        if rel[i] == '/' { slash = i; }
        i += 1;
    }
    if slash <= 0 {
        out.append(".");
        return true;
    }
    out.append(rel[..slash]);
    return true;
}

// Extracts one complete `\n`-terminated line from `buf` into `out_line` (stripping `\r`).
fn drain_ndjson_line(buf: u8[>..]&, out_line: u8[>..]&) -> bool {
    out_line.clear();
    let nl = find(buf[..], "\n");
    if nl < 0 { return false; }
    var line_end = nl;
    if line_end > 0 && buf[line_end - 1] == '\r' { line_end -= 1; }
    if line_end > 0 { out_line.append(buf[..line_end]); }
    let consume = nl + 1;
    let rem = buf.len - consume;
    if rem > 0 {
        var rest: u8[>..] = [];
        rest.append(buf[consume..]);
        buf.clear();
        buf.append(rest[..]);
    } else {
        buf.clear();
    }
    return true;
}

// ---------------------------------------------------------------------------
// Labels & Bilingual Catalogs
// ---------------------------------------------------------------------------

fn harness_label(h: i32) -> const u8[:] {
    if h == HARNESS_CLAUDE { return "Claude"; }
    if h == HARNESS_CODEX { return "Codex"; }
    if h == HARNESS_OPENCODE { return "OpenCode"; }
    if h == HARNESS_CUSTOM { return "Custom"; }
    if h == HARNESS_CURSOR { return "Cursor"; }
    if h == HARNESS_DEVIN { return "Devin"; }
    if h == HARNESS_HERMES { return "Hermes"; }
    if h == HARNESS_PI { return "Pi"; }
    return "Auto";
}

fn harness_cli_name(h: i32) -> const u8[:] {
    if h == HARNESS_CLAUDE { return "claude"; }
    if h == HARNESS_CODEX { return "codex"; }
    if h == HARNESS_OPENCODE { return "opencode"; }
    if h == HARNESS_CURSOR { return "cursor-agent"; }
    if h == HARNESS_DEVIN { return "devin"; }
    if h == HARNESS_HERMES { return "hermes"; }
    if h == HARNESS_PI { return "pi"; }
    return "custom";
}

fn access_mode_label(mode: i32, zh: bool) -> const u8[:] {
    if mode == ACCESS_SUPERVISED { return if zh { "需批准" } else { "Supervised" }; }
    if mode == ACCESS_AUTO_EDIT { return if zh { "自动接受编辑" } else { "Auto Edit" }; }
    if mode == ACCESS_AUTO { return if zh { "自动" } else { "Auto" }; }
    return if zh { "完全访问" } else { "Full Access" };
}

fn access_mode_desc(mode: i32, zh: bool) -> const u8[:] {
    if mode == ACCESS_SUPERVISED {
        return if zh { "运行命令和更改文件前先询问。" } else { "Ask before running commands or editing files." };
    }
    if mode == ACCESS_AUTO_EDIT {
        return if zh { "自动应用代码编辑，执行其他命令前询问。" } else { "Apply file edits automatically; ask before commands." };
    }
    if mode == ACCESS_AUTO {
        return if zh { "由智能体评估风险：安全操作直接执行，高风险再询问。" } else { "Agent reviews risk: safe actions run, risky ones ask." };
    }
    return if zh { "运行命令和编辑文件时直接执行不询问。" } else { "Run commands and edit files without asking." };
}

fn effort_desc(effort: i32, zh: bool) -> const u8[:] {
    if effort == EFFORT_LOW { return if zh { "快速响应，适合轻量提问与简单修改。" } else { "Fast replies for lightweight edits." }; }
    if effort == EFFORT_HIGH { return if zh { "更深入规划与推理，适合复杂架构改动。" } else { "Deeper reasoning for complex changes." }; }
    if effort == EFFORT_MAX { return if zh { "最大思考预算，适合攻克疑难问题。" } else { "Maximum thinking budget for hard problems." }; }
    return if zh { "均衡速度与质量，日常开发默认推荐。" } else { "Balanced speed and quality for everyday work." };
}

fn billet_code(role: i32) -> const u8[:] {
    if role == BILLET_O { return "O"; }
    if role == BILLET_B { return "B"; }
    if role == BILLET_R { return "R"; }
    if role == BILLET_M { return "M"; }
    if role == BILLET_S { return "S"; }
    if role == BILLET_I { return "I"; }
    return "D";
}

fn billet_name(role: i32, zh: bool) -> const u8[:] {
    if role == BILLET_O { return if zh { "行动指挥官" } else { "Commander" }; }
    if role == BILLET_B { return if zh { "突击队长" } else { "Assault" }; }
    if role == BILLET_R { return if zh { "翼侧侦察兵" } else { "Recon" }; }
    if role == BILLET_M { return if zh { "战术集结官" } else { "Integrator" }; }
    if role == BILLET_S { return if zh { "作战参谋长" } else { "Chief of Staff" }; }
    if role == BILLET_I { return if zh { "情报技术专家" } else { "Intel Specialist" }; }
    return if zh { "战地记录官" } else { "Archivist" };
}

fn billet_policy_label(role: i32, zh: bool) -> const u8[:] {
    if role == BILLET_O { return if zh { "仅编排调度" } else { "orchestrate_only" }; }
    if role == BILLET_B || role == BILLET_R || role == BILLET_I { return if zh { "允许写代码" } else { "code_ok" }; }
    if role == BILLET_M { return if zh { "集成胶水代码" } else { "glue_ok" }; }
    if role == BILLET_S { return if zh { "评审与文档" } else { "docs_ok" }; }
    return if zh { "仅文档记录" } else { "docs_only" };
}

fn billet_status_label(status: i32, zh: bool) -> const u8[:] {
    if status == BILLET_STATUS_CUSTOM { return if zh { "自定义" } else { "Custom" }; }
    if status == BILLET_STATUS_AUTO { return if zh { "自动" } else { "Auto" }; }
    if status == BILLET_STATUS_FALLBACK { return if zh { "回退" } else { "Fallback" }; }
    return if zh { "不可用" } else { "Unavailable" };
}

fn parse_billet_code(code: const u8[:]) -> i32 {
    let c = trim(code);
    if c.len != 1 { return -1; }
    let b = c[0];
    if b == 'O' || b == 'o' { return BILLET_O; }
    if b == 'B' || b == 'b' { return BILLET_B; }
    if b == 'R' || b == 'r' { return BILLET_R; }
    if b == 'M' || b == 'm' { return BILLET_M; }
    if b == 'S' || b == 's' { return BILLET_S; }
    if b == 'I' || b == 'i' { return BILLET_I; }
    if b == 'D' || b == 'd' { return BILLET_D; }
    return -1;
}

fn billet_system_prompt(role: i32) -> const u8[:] {
    if role == BILLET_O {
        return "[Billet O · Commander | Policy: orchestrate_only] Plan, decompose, and coordinate sub-tasks; do not directly edit production source files unless explicitly overridden.\n\nTask: ";
    }
    if role == BILLET_B {
        return "[Billet B · Assault | Policy: code_ok] Implement the core production code changes cleanly, concisely, and with real verification tests.\n\nTask: ";
    }
    if role == BILLET_R {
        return "[Billet R · Recon | Policy: code_ok] Execute parallel flank/edge-case fixes, exploratory prototypes, and targeted regression tests.\n\nTask: ";
    }
    if role == BILLET_M {
        return "[Billet M · Integrator | Policy: glue_ok] Wire modules together, resolve interface glue/conflicts, and run end-to-end integration checks.\n\nTask: ";
    }
    if role == BILLET_S {
        return "[Billet S · Chief of Staff | Policy: docs_ok] Review diffs, contracts, architecture invariants, and update technical documentation.\n\nTask: ";
    }
    if role == BILLET_I {
        return "[Billet I · Intel Specialist | Policy: code_ok] Perform deep root-cause debugging, profiling, security/formal verification analysis, and surgical fixes.\n\nTask: ";
    }
    return "[Billet D · Archivist | Policy: docs_only] Summarize decisions, changelogs, release notes, and documentation without modifying code.\n\nTask: ";
}

fn skill_name(idx: i32) -> const u8[:] {
    if idx == 0 { return "$k-init"; }
    if idx == 1 { return "$k-goal"; }
    if idx == 2 { return "$k-plan"; }
    if idx == 3 { return "$k-task"; }
    if idx == 4 { return "$k-go"; }
    if idx == 5 { return "$k-loop"; }
    if idx == 6 { return "$k-yolo"; }
    if idx == 7 { return "$k-status"; }
    if idx == 8 { return "$k-progress"; }
    if idx == 9 { return "$k-review"; }
    if idx == 10 { return "$k-wiki"; }
    if idx == 11 { return "$k-clean"; }
    return "$klang";
}

fn skill_phase(idx: i32) -> i32 {
    if idx <= 3 { return PHASE_SETUP; }
    if idx <= 6 { return PHASE_EXECUTE; }
    return PHASE_REVIEW;
}

fn skill_summary(idx: i32, zh: bool) -> const u8[:] {
    if idx == 0 { return if zh { "初始化 Kense 工程与 K 项目骨架" } else { "Initialize Kense project & K skeleton" }; }
    if idx == 1 { return if zh { "设定目标与验收标准，长程推进" } else { "Define goal, acceptance criteria & budget" }; }
    if idx == 2 { return if zh { "拆分设计方案与有序实施计划" } else { "Break down design & execution plan" }; }
    if idx == 3 { return if zh { "将计划拆解为可验证的原子任务" } else { "Decompose plan into verifiable tasks" }; }
    if idx == 4 { return if zh { "按计划执行当前任务并完成验证" } else { "Execute active task with verification" }; }
    if idx == 5 { return if zh { "持续迭代循环直到全部门禁通过" } else { "Iterate in loop until all gates pass" }; }
    if idx == 6 { return if zh { "全自主端到端冲刺交付" } else { "Autonomous end-to-end execution sprint" }; }
    if idx == 7 { return if zh { "汇总仓库、构建与测试态势简报" } else { "Summarize repo, build & test status" }; }
    if idx == 8 { return if zh { "追踪阶段里程碑与剩余风险项" } else { "Track milestone progress & blockers" }; }
    if idx == 9 { return if zh { "全面代码评审：逻辑、安全、性能与边界" } else { "Deep code review: logic, safety & edge cases" }; }
    if idx == 10 { return if zh { "提炼架构、接口与排障知识库" } else { "Distill architecture & runbook wiki" }; }
    if idx == 11 { return if zh { "清理死代码、临时产物与技术债" } else { "Clean dead code, artifacts & tech debt" }; }
    return if zh { "纯 K 语言规范、契约证明与零 vendor 约束" } else { "Pure-K idioms, k verify proofs & zero vendor" };
}

fn skill_prompt(idx: i32, zh: bool) -> const u8[:] {
    if idx == 0 { return if zh { "$k-init 请检查当前工作区结构，补齐 k.kcl、DDD 分层与基础构建检查。" } else { "$k-init Inspect the workspace layout, k.kcl, DDD layers, and baseline checks." }; }
    if idx == 1 { return if zh { "$k-goal 明确本次目标的验收标准、关键风险与端到端验证路径：" } else { "$k-goal Define acceptance criteria, risks, and E2E verification for: " }; }
    if idx == 2 { return if zh { "$k-plan 阅读相关源码，输出最小完整的架构与分步实现计划：" } else { "$k-plan Read the relevant code and propose the smallest complete step-by-step plan for: " }; }
    if idx == 3 { return if zh { "$k-task 将当前计划拆分为独立可测试的任务清单并标出依赖。" } else { "$k-task Break the current plan into independently verifiable tasks with dependencies." }; }
    if idx == 4 { return if zh { "$k-go 按当前计划实施下一个关键任务，完成后运行编译、测试与 k verify。" } else { "$k-go Implement the next planned task and run build, tests, and k verify." }; }
    if idx == 5 { return if zh { "$k-loop 持续修复并验证，直到全部检查、单元测试与 E2E 门禁全部通过。" } else { "$k-loop Keep fixing and verifying until all checks, tests, and E2E gates pass." }; }
    if idx == 6 { return if zh { "$k-yolo 端到端独立完成本项需求，包括实现、边界处理、测试和验证：" } else { "$k-yolo Complete end-to-end with implementation, edge cases, and verification: " }; }
    if idx == 7 { return if zh { "$k-status 检查当前 git status、最近提交、构建与测试状态，输出简明态势报告。" } else { "$k-status Inspect git status, recent commits, build/test health, and summarize." }; }
    if idx == 8 { return if zh { "$k-progress 对比已完成项与剩余缺口，列出当前阻塞点和下一步建议。" } else { "$k-progress Compare completed vs remaining work and list blockers and next steps." }; }
    if idx == 9 { return if zh { "$k-review 审查当前改动：找出逻辑漏洞、边界缺陷、安全风险和多余复杂度。" } else { "$k-review Audit current changes for logic bugs, edge cases, security risks, and bloat." }; }
    if idx == 10 { return if zh { "$k-wiki 总结当前模块的架构、关键数据流和排障手册。" } else { "$k-wiki Summarize architecture, key data flows, and troubleshooting notes." }; }
    if idx == 11 { return if zh { "$k-clean 识别并清理未使用的代码、冗余状态和临时文件，保持所有测试通过。" } else { "$k-clean Remove unused code, redundant state, and temp artifacts while keeping tests green." }; }
    return if zh { "$klang 请严格使用纯 K 语言（零 vendor/，声明式 k.kcl，附带 requires/ensures 契约并通过 k verify --solver builtin --stats）实现：" } else { "$klang Implement in pure K (zero vendor/, declarative k.kcl, requires/ensures contracts passing k verify --solver builtin --stats): " };
}

fn k_first_system_prompt() -> const u8[:] {
    return "Follow Kense engineering rules: prefer pure K (klang >= 0.8.3) unless working in an existing foreign-language repository; never copy dependencies into vendor/; write meaningful requires/ensures contracts on new K logic and verify with `k verify <entry.k> --solver builtin --stats`; verify with real tests.";
}

// ---------------------------------------------------------------------------
// File Extension -> KChat syntax::lang_id upper-case language tag
// ---------------------------------------------------------------------------

fn ext_to_syntax_lang(path: const u8[:], out: u8[>..]&) {
    out.clear();
    var dot: i64 = -1;
    var i:   i64 = 0;
    while i < path.len {
        if path[i] == '.' { dot = i; }
        else if path[i] == '/' { dot = -1; }
        i += 1;
    }
    if dot < 0 || dot + 1 >= path.len { out.append("TEXT"); return; }
    let ext = path[dot + 1..];
    if ext == "k" || ext == "kcl" { out.append("K"); return; }
    if ext == "rs" { out.append("RUST"); return; }
    if ext == "py" { out.append("PYTHON"); return; }
    if ext == "ts" || ext == "tsx" { out.append("TS"); return; }
    if ext == "js" || ext == "jsx" || ext == "mjs" { out.append("JS"); return; }
    if ext == "json" { out.append("JSON"); return; }
    if ext == "sh" || ext == "bash" || ext == "zsh" { out.append("BASH"); return; }
    if ext == "sql" { out.append("SQL"); return; }
    if ext == "c" || ext == "h" || ext == "cpp" || ext == "cc" { out.append("C"); return; }
    if ext == "go" { out.append("GO"); return; }
    if ext == "luau" || ext == "lua" { out.append("LUA"); return; }
    if ext == "md" { out.append("MD"); return; }
    if ext == "toml" || ext == "yaml" || ext == "yml" { out.append("YAML"); return; }
    out.append("CODE");
}

// ---------------------------------------------------------------------------
// Real Claude Code (`claude -p --output-format stream-json`) NDJSON Parser
// ---------------------------------------------------------------------------

fn summarize_tool_input(input: json::Node?, out: u8[..256]&) {
    out.clear();
    if !input { return; }
    var val: u8[>..] = [];
    if json_codec::j_str(input, "command", val) && val.len > 0 { copy256(out, val[..]); return; }
    if json_codec::j_str(input, "file_path", val) && val.len > 0 { copy256(out, val[..]); return; }
    if json_codec::j_str(input, "path", val) && val.len > 0 { copy256(out, val[..]); return; }
    if json_codec::j_str(input, "pattern", val) && val.len > 0 { copy256(out, val[..]); return; }
    if json_codec::j_str(input, "query", val) && val.len > 0 { copy256(out, val[..]); return; }
    if json_codec::j_str(input, "description", val) && val.len > 0 { copy256(out, val[..]); }
}

fn parse_claude_line(line: const u8[:], out: StreamEvent&) -> bool {
    out = StreamEvent { .. };
    let trimmed = trim(line);
    if trimmed.len < 2 || trimmed[0] != '{' { return false; }
    var nodes: json::Node[>..] = [];
    var dec:   u8[>..]         = [];
    let root, err = json::parse(trimmed, nodes, dec);
    if err.len > 0 || !root { return false; }

    var kind: u8[>..] = [];
    if !json_codec::j_str(root, "type", kind) { return false; }

    if kind[..] == "system" {
        var sub: u8[>..] = [];
        let _ = json_codec::j_str(root, "subtype", sub);
        if sub[..] == "init" || find(trimmed, "\"session_id\"") >= 0 {
            out.kind = EVT_SESSION_INIT;
            var tmp: u8[>..] = [];
            if json_codec::j_str(root, "session_id", tmp) { copy128(out.session_id, tmp[..]); }
            if json_codec::j_str(root, "model", tmp) { copy128(out.model, tmp[..]); }
            return out.session_id.len > 0 || out.model.len > 0;
        }
        return false;
    }

    if kind[..] == "stream_event" {
        let ev = json::member(root, "event");
        if !ev { return false; }
        var ev_type: u8[>..] = [];
        if !json_codec::j_str(ev, "type", ev_type) { return false; }
        if ev_type[..] == "content_block_delta" {
            let delta = json::member(ev, "delta");
            if !delta { return false; }
            var dt: u8[>..] = [];
            if !json_codec::j_str(delta, "type", dt) { return false; }
            if dt[..] == "text_delta" {
                var tmp_t: u8[>..] = [];
                if json_codec::j_str(delta, "text", tmp_t) && tmp_t.len > 0 {
                    out.kind = EVT_TEXT_DELTA;
                    copy8192(out.text, tmp_t[..]);
                    return true;
                }
            } else if dt[..] == "thinking_delta" {
                var tmp_th: u8[>..] = [];
                if json_codec::j_str(delta, "thinking", tmp_th) && tmp_th.len > 0 {
                    out.kind = EVT_THINKING_DELTA;
                    copy8192(out.text, tmp_th[..]);
                    return true;
                }
            }
        } else if ev_type[..] == "content_block_start" {
            let cb = json::member(ev, "content_block");
            var cbt: u8[>..] = [];
            if cb && json_codec::j_str(cb, "type", cbt) && cbt[..] == "tool_use" {
                out.kind = EVT_TOOL_START;
                var tn: u8[>..] = [];
                if json_codec::j_str(cb, "name", tn) { copy64(out.tool_name, tn[..]); }
                summarize_tool_input(json::member(cb, "input"), out.tool_summary);
                return out.tool_name.len > 0;
            }
        }
        return false;
    }

    if kind[..] == "assistant" {
        var sid: u8[>..] = [];
        if json_codec::j_str(root, "session_id", sid) { copy128(out.session_id, sid[..]); }
        let msg = json::member(root, "message");
        if !msg { return false; }
        let content = json::member(msg, "content");
        if !content { return false; }
        var collected: u8[>..] = [];
        var found_tool = false;
        json::each(content) { blk =>
            if !found_tool {
                var bt: u8[>..] = [];
                if json_codec::j_str(blk, "type", bt) {
                    if bt[..] == "tool_use" {
                        var tn: u8[>..] = [];
                        if json_codec::j_str(blk, "name", tn) && tn.len > 0 {
                            out.kind = EVT_TOOL_START;
                            copy64(out.tool_name, tn[..]);
                            summarize_tool_input(json::member(blk, "input"), out.tool_summary);
                            var raw_in: u8[>..] = [];
                            extract_raw_object_field(trimmed, "input", raw_in);
                            if raw_in.len > 0 { copy4096(out.raw_input_json, raw_in[..]); }
                            found_tool = true;
                        }
                    } else if bt[..] == "text" {
                        var t: u8[>..] = [];
                        if json_codec::j_str(blk, "text", t) && t.len > 0 {
                            if collected.len > 0 { collected.push('\n'); }
                            collected.append(t[..]);
                        }
                    }
                }
            }
        };
        if found_tool { return true; }
        if collected.len > 0 {
            out.kind = EVT_ASSISTANT_TEXT;
            copy8192(out.text, collected[..]);
            return true;
        }
        return false;
    }

    if kind[..] == "user" {
        let msg = json::member(root, "message");
        if !msg { return false; }
        let content = json::member(msg, "content");
        if !content { return false; }
        var found_res = false;
        json::each(content) { blk =>
            if !found_res {
                var bt: u8[>..] = [];
                if json_codec::j_str(blk, "type", bt) && bt[..] == "tool_result" {
                    out.kind = EVT_TOOL_DONE;
                    out.is_error = json_codec::j_bool(blk, "is_error", false);
                    var body: u8[>..] = [];
                    if json_codec::j_str(blk, "content", body) && body.len > 0 {
                        copy256(out.tool_summary, body[..]);
                        copy8192(out.text, body[..]);
                    }
                    found_res = true;
                }
            }
        };
        return found_res;
    }

    // 5. control_request -> live interactive tool approval (`can_use_tool`)
    if kind[..] == "control_request" {
        var req_id: u8[>..] = [];
        let _ = json_codec::j_str(root, "request_id", req_id);
        let req = json::member(root, "request");
        if req_id.len > 0 && req {
            var sub: u8[>..] = [];
            if json_codec::j_str(req, "subtype", sub) && sub[..] == "can_use_tool" {
                out.kind = EVT_APPROVAL_REQUEST;
                copy128(out.request_id, req_id[..]);
                var tn: u8[>..] = [];
                if json_codec::j_str(req, "tool_name", tn) { copy64(out.tool_name, tn[..]); }
                let inp = json::member(req, "input");
                summarize_tool_input(inp, out.tool_summary);
                // Preserve exact raw JSON slice of `"input":{...}` so allow response returns faithful updatedInput
                var raw_in: u8[>..] = [];
                extract_raw_object_field(trimmed, "input", raw_in);
                if raw_in.len == 0 { raw_in.append("{}"); }
                copy4096(out.raw_input_json, raw_in[..]);
                return true;
            }
        }
        return false;
    }

    if kind[..] == "result" {
        out.kind = EVT_TURN_RESULT;
        var sid: u8[>..] = [];
        if json_codec::j_str(root, "session_id", sid) { copy128(out.session_id, sid[..]); }
        out.is_error = json_codec::j_bool(root, "is_error", false);
        var res_txt: u8[>..] = [];
        if json_codec::j_str(root, "result", res_txt) { copy8192(out.text, res_txt[..]); }
        let usage = json::member(root, "usage");
        if usage {
            let inp = json_codec::j_i64(usage, "input_tokens", 0);
            let cache_read = json_codec::j_i64(usage, "cache_read_input_tokens", 0);
            let outp = json_codec::j_i64(usage, "output_tokens", 0);
            out.input_tokens = if inp + cache_read > 0 { inp + cache_read } else { 0 };
            out.cache_read_tokens = if cache_read > 0 { cache_read } else { 0 };
            out.output_tokens = if outp > 0 { outp } else { 0 };
        }
        let cost_n = json::member(root, "total_cost_usd");
        let cost_f, cok = json::as_f64(cost_n);
        if cok && cost_f > 0.0 {
            out.cost_micro_usd = (cost_f * 1_000_000.0) as i64;
        }
        return true;
    }

    return false;
}

// ---------------------------------------------------------------------------
// Real Codex (`codex exec --json`) NDJSON Parser
// ---------------------------------------------------------------------------

fn parse_codex_line(line: const u8[:], out: StreamEvent&) -> bool {
    out = StreamEvent { .. };
    let trimmed = trim(line);
    if trimmed.len < 2 || trimmed[0] != '{' { return false; }
    var nodes: json::Node[>..] = [];
    var dec:   u8[>..]         = [];
    let root, err = json::parse(trimmed, nodes, dec);
    if err.len > 0 || !root { return false; }

    var kind: u8[>..] = [];
    if !json_codec::j_str(root, "type", kind) { return false; }

    if kind[..] == "thread.started" {
        out.kind = EVT_SESSION_INIT;
        var tid: u8[>..] = [];
        if json_codec::j_str(root, "thread_id", tid) { copy128(out.session_id, tid[..]); }
        return out.session_id.len > 0;
    }

    if kind[..] == "item.started" || kind[..] == "item.updated" || kind[..] == "item.completed" {
        let item = json::member(root, "item");
        if !item { return false; }
        var itype: u8[>..] = [];
        if !json_codec::j_str(item, "type", itype) { return false; }

        if itype[..] == "agent_message" || itype[..] == "agentMessage" {
            var mtxt: u8[>..] = [];
            if kind[..] == "item.completed" && json_codec::j_str(item, "text", mtxt) && mtxt.len > 0 {
                out.kind = EVT_ASSISTANT_TEXT;
                copy8192(out.text, mtxt[..]);
                return true;
            }
            return false;
        }
        if itype[..] == "reasoning" {
            var rtxt: u8[>..] = [];
            if kind[..] == "item.completed" && json_codec::j_str(item, "text", rtxt) && rtxt.len > 0 {
                out.kind = EVT_THINKING_DELTA;
                copy8192(out.text, rtxt[..]);
                return true;
            }
            return false;
        }
        if itype[..] == "command_execution" || itype[..] == "commandExecution" {
            copy64(out.tool_name, "Bash");
            var cmd: u8[>..] = [];
            if json_codec::j_str(item, "command", cmd) { copy256(out.tool_summary, cmd[..]); }
            if kind[..] == "item.started" {
                out.kind = EVT_TOOL_START;
                return true;
            }
            if kind[..] == "item.completed" {
                out.kind = EVT_TOOL_DONE;
                let ec = json_codec::j_i64(item, "exit_code", 0);
                out.is_error = ec != 0;
                return true;
            }
            return false;
        }
        if itype[..] == "file_change" || itype[..] == "fileChange" {
            if kind[..] == "item.completed" {
                out.kind = EVT_TOOL_DONE;
                copy64(out.tool_name, "Edit");
                let changes = json::member(item, "changes");
                if changes {
                    var paths: u8[>..] = [];
                    var cnt: i64 = 0;
                    json::each(changes) { ch =>
                        if cnt < 4 {
                            var p: u8[>..] = [];
                            if json_codec::j_str(ch, "path", p) {
                                if paths.len > 0 { paths.append(", "); }
                                paths.append(p[..]);
                                cnt += 1;
                            }
                        }
                    };
                    copy256(out.tool_summary, paths[..]);
                }
                return true;
            }
            return false;
        }
        if itype[..] == "mcp_tool_call" {
            var tn: u8[>..] = [];
            if json_codec::j_str(item, "tool", tn) && tn.len > 0 { copy64(out.tool_name, tn[..]); }
            else { copy64(out.tool_name, "MCP"); }
            var sv: u8[>..] = [];
            if json_codec::j_str(item, "server", sv) { copy256(out.tool_summary, sv[..]); }
            out.kind = if kind[..] == "item.completed" { EVT_TOOL_DONE } else { EVT_TOOL_START };
            return true;
        }
        return false;
    }

    if kind[..] == "turn.completed" {
        out.kind = EVT_TURN_RESULT;
        let usage = json::member(root, "usage");
        if usage {
            let inp = json_codec::j_i64(usage, "input_tokens", 0);
            let outp = json_codec::j_i64(usage, "output_tokens", 0);
            out.input_tokens = if inp > 0 { inp } else { 0 };
            out.output_tokens = if outp > 0 { outp } else { 0 };
        }
        return true;
    }

    if kind[..] == "turn.failed" || kind[..] == "error" {
        out.kind = EVT_ERROR;
        out.is_error = true;
        var etxt: u8[>..] = [];
        let err_obj = json::member(root, "error");
        if err_obj { let _ = json_codec::j_str(err_obj, "message", etxt); }
        if etxt.len == 0 { let _ = json_codec::j_str(root, "message", etxt); }
        if etxt.len == 0 { etxt.append("Codex turn failed"); }
        copy8192(out.text, etxt[..]);
        return true;
    }

    return false;
}

// ---------------------------------------------------------------------------
// Git Porcelain, Log, Search & K Verify Output Parsers
// ---------------------------------------------------------------------------

fn parse_git_status_porcelain(raw: const u8[:], out: GitChange[>..]&) {
    out.clear();
    var pos: i64 = 0;
    while pos < raw.len && out.len < 200 {
        var end = pos;
        while end < raw.len && raw[end] != '\n' { end += 1; }
        var le = end;
        if le > pos && raw[le - 1] == '\r' { le -= 1; }
        if le - pos >= 4 {
            let x = raw[pos];
            let y = raw[pos + 1];
            let path = raw[pos + 3..le];
            if path.len > 0 {
                var item = GitChange { .. };
                var st_buf: u8[>..] = [];
                st_buf.push(x);
                st_buf.push(y);
                copy8(item.status, st_buf[..]);
                copy512(item.path, path);
                item.untracked = x == '?' && y == '?';
                item.staged = !item.untracked && x != ' ';
                item.unstaged = !item.untracked && y != ' ';
                out.push(item);
            }
        }
        pos = end + 1;
    }
}

fn parse_git_log_oneline(raw: const u8[:], out: GitCommit[>..]&) {
    out.clear();
    var pos: i64 = 0;
    while pos < raw.len && out.len < 80 {
        var end = pos;
        while end < raw.len && raw[end] != '\n' { end += 1; }
        var le = end;
        if le > pos && raw[le - 1] == '\r' { le -= 1; }
        if le > pos {
            let line = raw[pos..le];
            let sp = find(line, " ");
            var c = GitCommit { .. };
            if sp > 0 && sp + 1 < line.len {
                copy32(c.hash, line[..sp]);
                copy256(c.subject, line[sp + 1..]);
            } else {
                copy256(c.subject, line);
            }
            out.push(c);
        }
        pos = end + 1;
    }
}

fn parse_search_hits(raw: const u8[:], out: SearchHit[>..]&) {
    out.clear();
    var pos: i64 = 0;
    while pos < raw.len && out.len < 120 {
        var end = pos;
        while end < raw.len && raw[end] != '\n' { end += 1; }
        var le = end;
        if le > pos && raw[le - 1] == '\r' { le -= 1; }
        if le > pos {
            let line = raw[pos..le];
            let c1 = find(line, ":");
            if c1 > 0 && c1 + 1 < line.len {
                let rest = line[c1 + 1..];
                let c2 = find(rest, ":");
                if c2 > 0 {
                    let ln, lok = parse_int(rest[..c2]);
                    if lok && ln > 0 {
                        var hit = SearchHit { line: ln, .. };
                        let fstart = if starts_with(line, "./") { 2 } else { 0 };
                        copy512(hit.file, line[fstart..c1]);
                        copy256(hit.snippet, trim(rest[c2 + 1..]));
                        out.push(hit);
                    }
                }
            }
        }
        pos = end + 1;
    }
}

fn extract_key_int(raw: const u8[:], key: const u8[:]) -> i64, bool {
    let at = find(raw, key);
    if at < 0 { return 0, false; }
    let s = at + key.len;
    var e = s;
    while e < raw.len && raw[e] >= '0' && raw[e] <= '9' { e += 1; }
    if e == s { return 0, false; }
    let v, ok = parse_int(raw[s..e]);
    return v, ok;
}

fn parse_k_verify_stats(raw: const u8[:], exit_ok: bool) -> VerifySummary {
    var out = VerifySummary { passed: exit_ok, .. };
    let ob, ok1 = extract_key_int(raw, "obligations=");
    let cp, ok2 = extract_key_int(raw, "compiler_proved=");
    let smt, ok3 = extract_key_int(raw, "smt_verified=");
    let fl, ok4 = extract_key_int(raw, "failed=");
    let uk, ok5 = extract_key_int(raw, "unknown=");
    if ok1 || ok2 || ok3 || ok4 || ok5 {
        out.parsed = true;
        out.obligations = ob;
        out.compiler_proved = cp;
        out.smt_verified = smt;
        out.failed = fl;
        out.unknown = uk;
        out.passed = exit_ok && fl == 0 && uk == 0;
    }
    return out;
}

// ---------------------------------------------------------------------------
// Local Persistence JSON Codec (Workspaces, Sessions, Transcripts, Billets)
// ---------------------------------------------------------------------------

struct BilletModelSlot {
    model: u8[..128] = "",
}

fn clamp_completion_index(idx: i32, count: i32) -> i32
    requires bounded_count: count >= 0 && count <= 1024
    ensures zero_when_empty: count > 0 || result == 0
    ensures valid_when_nonempty: count == 0 || (result >= 0 && result < count)
{
    if count <= 0 { return 0; }
    if idx < 0 { return 0; }
    if idx >= count { return count - 1; }
    return idx;
}

fn wrap_index(idx: i32, delta: i32, count: i32) -> i32
    requires bounded_args: count >= 0 && count <= 1024 && delta >= -1 && delta <= 1
    ensures zero_when_empty: count > 0 || result == 0
    ensures valid_when_nonempty: count == 0 || (result >= 0 && result < count)
{
    if count <= 0 { return 0; }
    if delta > 0 {
        if idx < 0 {
            if count <= 1 { return 0; }
            return 1;
        }
        if idx >= count - 1 { return 0; }
        return idx + 1;
    }
    if delta < 0 {
        if idx <= 0 { return count - 1; }
        if idx >= count {
            if count <= 1 { return 0; }
            return count - 2;
        }
        return idx - 1;
    }
    if idx < 0 { return 0; }
    if idx >= count { return count - 1; }
    return idx;
}

fn encode_workbench_json(
    workspaces:       const Workspace[:],
    active_workspace: i64,
    sessions:         const AgentSession[:],
    active_session:   i64,
    items:            const TranscriptItem[:],
    billet_overrides: const i32[7],
    settings:         const KCodeSettings&,
    mcp_servers:      const McpServerConfig[:],
    out:              u8[>..]&,
    billet_models:    const BilletModelSlot[7] = [BilletModelSlot { .. }; 7],
) {
    out.clear();
    out.append("{\"version\":1,\"activeWorkspace\":");
    json::format_int(out, active_workspace);
    out.append(",\"activeSession\":");
    json::format_int(out, active_session);
    out.append(",\"billets\":[");
    for b in 7 {
        if b > 0 { out.push(','); }
        json::format_int(out, billet_overrides[b]);
    }
    out.append("],\"billetModels\":[");
    for bm in 7 {
        if bm > 0 { out.push(','); }
        json::format_string(out, billet_models[bm].model[..]);
    }
    out.append("],\"settings\":{");
    json_codec::jb_i64(out, "defaultAccessMode", settings.default_access_mode, false);
    json_codec::jb_i64(out, "defaultEffort", settings.default_effort, true);
    json_codec::jb_bool(out, "defaultKFirst", settings.default_k_first, true);
    json_codec::jb_bool(out, "sendWithCmdEnter", settings.send_with_cmd_enter, true);
    json_codec::jb_bool(out, "compactMode", settings.compact_mode, true);
    json_codec::jb_bool(out, "escapeStopsRun", settings.escape_stops_run, true);
    json_codec::jb_bool(out, "keepRunningAfterQuit", settings.keep_running_after_quit, true);
    json_codec::jb_bool(out, "commitCredit", settings.commit_credit, true);
    json_codec::jb_bool(out, "nativeSubagents", settings.native_subagents, true);
    json_codec::jb_bool(out, "codeMode", settings.code_mode, true);
    json_codec::jb_bool(out, "kcodeMcpOnly", settings.kcode_mcp_only, true);
    json_codec::jb_bool(out, "desktopNotifications", settings.desktop_notifications, true);
    json_codec::jb_bool(out, "soundChimes", settings.sound_chimes, true);
    json_codec::jb_str(out, "worktreeCustomDir", settings.worktree_custom_dir[..], true);
    out.append("},\"mcpServers\":[");
    for mi in mcp_servers.len {
        if mi > 0 { out.push(','); }
        let m = mcp_servers[mi];
        out.push('{');
        json_codec::jb_str(out, "id", m.id[..], false);
        json_codec::jb_str(out, "name", m.name[..], true);
        json_codec::jb_i64(out, "transport", m.transport, true);
        json_codec::jb_str(out, "target", m.target[..], true);
        json_codec::jb_str(out, "args", m.args[..], true);
        json_codec::jb_bool(out, "enabled", m.enabled, true);
        json_codec::jb_bool(out, "builtin", m.builtin, true);
        out.push('}');
    }
    out.append("],\"workspaces\":[");
    for i in workspaces.len {
        if i > 0 { out.push(','); }
        out.push('{');
        json_codec::jb_str(out, "id", workspaces[i].id[..], false);
        json_codec::jb_str(out, "name", workspaces[i].name[..], true);
        json_codec::jb_str(out, "rootPath", workspaces[i].root_path[..], true);
        out.push('}');
    }
    out.append("],\"sessions\":[");
    for i in sessions.len {
        if i > 0 { out.push(','); }
        let s = sessions[i];
        out.push('{');
        json_codec::jb_str(out, "id", s.id[..], false);
        json_codec::jb_str(out, "workspaceId", s.workspace_id[..], true);
        json_codec::jb_str(out, "parentSessionId", s.parent_session_id[..], true);
        json_codec::jb_str(out, "title", s.title[..], true);
        json_codec::jb_i64(out, "harness", s.harness, true);
        json_codec::jb_str(out, "model", s.model[..], true);
        json_codec::jb_i64(out, "accessMode", s.access_mode, true);
        json_codec::jb_i64(out, "effort", s.effort, true);
        json_codec::jb_bool(out, "kFirst", s.k_first, true);
        json_codec::jb_bool(out, "planMode", s.plan_mode, true);
        json_codec::jb_bool(out, "pinned", s.pinned, true);
        json_codec::jb_bool(out, "autoTitled", s.auto_titled, true);
        json_codec::jb_bool(out, "archived", s.archived, true);
        json_codec::jb_bool(out, "goalEnabled", s.goal_enabled, true);
        json_codec::jb_i64(out, "goalBudgetTokens", s.goal_budget_tokens, true);
        json_codec::jb_str(out, "externalSessionId", s.external_session_id[..], true);
        json_codec::jb_i64(out, "inputTokens", s.input_tokens, true);
        json_codec::jb_i64(out, "cacheReadTokens", s.cache_read_tokens, true);
        json_codec::jb_i64(out, "outputTokens", s.output_tokens, true);
        json_codec::jb_i64(out, "costMicroUsd", s.cost_micro_usd, true);
        out.push('}');
    }
    out.append("],\"items\":[");
    let start_item = if items.len > 200 { items.len - 200 } else { 0 };
    for j in start_item..items.len {
        if j > start_item { out.push(','); }
        let it = items[j];
        out.push('{');
        json_codec::jb_str(out, "sessionId", it.session_id[..], false);
        json_codec::jb_i64(out, "role", it.role, true);
        json_codec::jb_i64(out, "toolStatus", it.tool_status, true);
        json_codec::jb_str(out, "toolName", it.tool_name[..], true);
        json_codec::jb_str(out, "toolSummary", it.tool_summary[..], true);
        json_codec::jb_str(out, "toolInput", it.tool_input[..], true);
        json_codec::jb_str(out, "toolOutput", it.tool_output[..], true);
        json_codec::jb_i64(out, "durationMs", it.duration_ms, true);
        json_codec::jb_str(out, "text", it.text[..], true);
        out.push('}');
    }
    out.append("]}");
}

fn decode_workbench_json(
    raw:              const u8[:],
    workspaces:       Workspace[>..]&,
    active_workspace: i64&,
    sessions:         AgentSession[>..]&,
    active_session:   i64&,
    items:            TranscriptItem[>..]&,
    billet_overrides: i32[7]&,
    settings:         KCodeSettings&,
    mcp_servers:      McpServerConfig[>..]&,
    billet_models:    BilletModelSlot[7]&,
) -> bool {
    if raw.len < 2 { return false; }
    var nodes: json::Node[>..] = [];
    var dec:   u8[>..]         = [];
    let root, err = json::parse(raw, nodes, dec);
    if err.len > 0 || !root { return false; }
    if json_codec::j_i64(root, "version", 0) != 1 { return false; }

    let billets = json::member(root, "billets");
    if billets {
        var bidx: i64 = 0;
        json::each(billets) { bn =>
            if bidx < 7 {
                let v, ok = json::as_i64(bn);
                let vi = v as i32;
                if ok && valid_override(vi) { billet_overrides[bidx] = vi; }
                bidx += 1;
            }
        };
    }

    let bmodels = json::member(root, "billetModels");
    if bmodels {
        var bmidx: i64 = 0;
        json::each(bmodels) { mn =>
            if bmidx < 7 {
                let s, ok = json::as_string(mn);
                if ok { copy128(billet_models[bmidx].model, s); }
                bmidx += 1;
            }
        };
    }

    let st_node = json::member(root, "settings");
    if st_node {
        let dam = json_codec::j_i64(st_node, "defaultAccessMode", ACCESS_AUTO_EDIT) as i32;
        settings.default_access_mode = if valid_access_mode(dam) { dam } else { ACCESS_AUTO_EDIT };
        let def = json_codec::j_i64(st_node, "defaultEffort", EFFORT_MEDIUM) as i32;
        settings.default_effort = if valid_effort(def) { def } else { EFFORT_MEDIUM };
        settings.default_k_first = json_codec::j_bool(st_node, "defaultKFirst", true);
        settings.send_with_cmd_enter = json_codec::j_bool(st_node, "sendWithCmdEnter", false);
        settings.compact_mode = json_codec::j_bool(st_node, "compactMode", true);
        settings.escape_stops_run = json_codec::j_bool(st_node, "escapeStopsRun", true);
        settings.keep_running_after_quit = json_codec::j_bool(st_node, "keepRunningAfterQuit", false);
        settings.commit_credit = json_codec::j_bool(st_node, "commitCredit", true);
        settings.native_subagents = json_codec::j_bool(st_node, "nativeSubagents", true);
        settings.code_mode = json_codec::j_bool(st_node, "codeMode", true);
        settings.kcode_mcp_only = json_codec::j_bool(st_node, "kcodeMcpOnly", false);
        settings.desktop_notifications = json_codec::j_bool(st_node, "desktopNotifications", true);
        settings.sound_chimes = json_codec::j_bool(st_node, "soundChimes", true);
        var wdir: u8[>..] = [];
        if json_codec::j_str(st_node, "worktreeCustomDir", wdir) { copy512(settings.worktree_custom_dir, wdir[..]); }
    }

    let mcp_arr = json::member(root, "mcpServers");
    if mcp_arr {
        mcp_servers.clear();
        json::each(mcp_arr) { mn =>
            if mcp_servers.len < MAX_MCP_SERVERS {
                var m = McpServerConfig { .. };
                var tmp: u8[>..] = [];
                if json_codec::j_str(mn, "id", tmp) { copy64(m.id, tmp[..]); }
                if json_codec::j_str(mn, "name", tmp) { copy64(m.name, tmp[..]); }
                let tr = json_codec::j_i64(mn, "transport", MCP_HTTP) as i32;
                m.transport = if tr == MCP_STDIO { MCP_STDIO } else { MCP_HTTP };
                if json_codec::j_str(mn, "target", tmp) { copy512(m.target, tmp[..]); }
                if json_codec::j_str(mn, "args", tmp) { copy512(m.args, tmp[..]); }
                m.enabled = json_codec::j_bool(mn, "enabled", false);
                m.builtin = json_codec::j_bool(mn, "builtin", false);
                if m.id.len > 0 && m.name.len > 0 { mcp_servers.push(m); }
            }
        };
    }

    workspaces.clear();
    let ws_arr = json::member(root, "workspaces");
    if ws_arr {
        json::each(ws_arr) { node =>
            if workspaces.len < MAX_WORKSPACES {
                var w = Workspace { .. };
                var tmp: u8[>..] = [];
                if json_codec::j_str(node, "id", tmp) { copy64(w.id, tmp[..]); }
                if json_codec::j_str(node, "name", tmp) { copy128(w.name, tmp[..]); }
                if json_codec::j_str(node, "rootPath", tmp) { copy1024(w.root_path, tmp[..]); }
                if w.id.len > 0 && is_valid_abs_dir_path(w.root_path[..]) {
                    workspaces.push(w);
                }
            }
        };
    }

    sessions.clear();
    let sess_arr = json::member(root, "sessions");
    if sess_arr {
        json::each(sess_arr) { node =>
            if sessions.len < MAX_SESSIONS {
                var s = AgentSession { .. };
                var tmp: u8[>..] = [];
                if json_codec::j_str(node, "id", tmp) { copy64(s.id, tmp[..]); }
                if json_codec::j_str(node, "workspaceId", tmp) { copy64(s.workspace_id, tmp[..]); }
                if json_codec::j_str(node, "parentSessionId", tmp) { copy64(s.parent_session_id, tmp[..]); }
                if json_codec::j_str(node, "title", tmp) { copy128(s.title, tmp[..]); }
                let h = json_codec::j_i64(node, "harness", 0) as i32;
                s.harness = if valid_harness(h) { h } else { HARNESS_CLAUDE };
                if json_codec::j_str(node, "model", tmp) { copy128(s.model, tmp[..]); }
                let am = json_codec::j_i64(node, "accessMode", ACCESS_AUTO_EDIT) as i32;
                s.access_mode = if valid_access_mode(am) { am } else { ACCESS_AUTO_EDIT };
                let ef = json_codec::j_i64(node, "effort", EFFORT_MEDIUM) as i32;
                s.effort = if valid_effort(ef) { ef } else { EFFORT_MEDIUM };
                s.k_first = json_codec::j_bool(node, "kFirst", true);
                s.plan_mode = json_codec::j_bool(node, "planMode", false);
                s.pinned = json_codec::j_bool(node, "pinned", false);
                s.auto_titled = json_codec::j_bool(node, "autoTitled", false);
                s.archived = json_codec::j_bool(node, "archived", false);
                s.goal_enabled = json_codec::j_bool(node, "goalEnabled", false);
                s.goal_budget_tokens = clamp_goal_budget(json_codec::j_i64(node, "goalBudgetTokens", 100000));
                if json_codec::j_str(node, "externalSessionId", tmp) { copy128(s.external_session_id, tmp[..]); }
                let in_tok = json_codec::j_i64(node, "inputTokens", 0);
                let cache_tok = json_codec::j_i64(node, "cacheReadTokens", 0);
                let out_tok = json_codec::j_i64(node, "outputTokens", 0);
                let cost = json_codec::j_i64(node, "costMicroUsd", 0);
                s.input_tokens = if in_tok >= 0 && in_tok <= MAX_TOKENS { in_tok } else { 0 };
                s.cache_read_tokens = if cache_tok >= 0 && cache_tok <= MAX_TOKENS { cache_tok } else { 0 };
                s.output_tokens = if out_tok >= 0 && out_tok <= MAX_TOKENS { out_tok } else { 0 };
                s.cost_micro_usd = if cost >= 0 { cost } else { 0 };
                if s.id.len > 0 { sessions.push(s); }
            }
        };
    }

    items.clear();
    let item_arr = json::member(root, "items");
    if item_arr {
        json::each(item_arr) { itn =>
            if items.len < MAX_TRANSCRIPT_LEN {
                var it = TranscriptItem { .. };
                var tmp: u8[>..] = [];
                if json_codec::j_str(itn, "sessionId", tmp) { copy64(it.session_id, tmp[..]); }
                it.role = json_codec::j_i64(itn, "role", ROLE_ASSISTANT) as i32;
                it.tool_status = json_codec::j_i64(itn, "toolStatus", TOOL_OK) as i32;
                if json_codec::j_str(itn, "toolName", tmp) { copy64(it.tool_name, tmp[..]); }
                if json_codec::j_str(itn, "toolSummary", tmp) { copy256(it.tool_summary, tmp[..]); }
                if json_codec::j_str(itn, "toolInput", tmp) { copy2048(it.tool_input, tmp[..]); }
                if json_codec::j_str(itn, "toolOutput", tmp) { copy4096(it.tool_output, tmp[..]); }
                let dur = json_codec::j_i64(itn, "durationMs", 0);
                it.duration_ms = if dur >= 0 { dur } else { 0 };
                if json_codec::j_str(itn, "text", tmp) { copy8192(it.text, tmp[..]); }
                if it.session_id.len > 0 { items.push(it); }
            }
        };
    }

    let aw = json_codec::j_i64(root, "activeWorkspace", 0);
    active_workspace = if aw >= 0 && aw < workspaces.len { aw } else { 0 };
    let as_idx = json_codec::j_i64(root, "activeSession", 0);
    active_session = if as_idx >= 0 && as_idx < sessions.len { as_idx } else { 0 };
    return true;
}

// ---------------------------------------------------------------------------
// Bidirectional Claude Wire Builders, Raw Input Extractor, ANSI Stripper & Worktrees
// ---------------------------------------------------------------------------

// Extracts the balanced JSON object `{...}` following `"key":` from raw JSON.
fn extract_raw_object_field(raw: const u8[:], key: const u8[:], out: u8[>..]&) {
    out.clear();
    let needle = str("\"", key, "\":");
    let at = find(raw, needle[..]);
    if at < 0 { return; }
    var pos = at + needle.len;
    while pos < raw.len && (raw[pos] == ' ' || raw[pos] == '\t') { pos += 1; }
    if pos >= raw.len || raw[pos] != '{' { return; }
    let start = pos;
    var depth: i64 = 0;
    var in_str = false;
    var esc = false;
    while pos < raw.len {
        let b = raw[pos];
        if in_str {
            if esc { esc = false; }
            else if b == '\\' { esc = true; }
            else if b == '"' { in_str = false; }
        } else {
            if b == '"' { in_str = true; }
            else if b == '{' { depth += 1; }
            else if b == '}' {
                depth -= 1;
                if depth == 0 {
                    out.append(raw[start..pos + 1]);
                    return;
                }
            }
        }
        pos += 1;
    }
}

fn build_claude_user_line(prompt: const u8[:], uuid: const u8[:], steer_mode: i32, out: u8[>..]&) {
    // steer_mode: 0 = normal turn, 1 = steer "next", 2 = steer "now"
    out.clear();
    out.append("{\"type\":\"user\",\"uuid\":");
    json::format_string(out, uuid);
    if steer_mode == 2 { out.append(",\"priority\":\"now\""); }
    else if steer_mode == 1 { out.append(",\"priority\":\"next\""); }
    out.append(",\"message\":{\"role\":\"user\",\"content\":");
    json::format_string(out, prompt);
    out.append("},\"parent_tool_use_id\":null}\n");
}

fn build_claude_control_allow_line(request_id: const u8[:], raw_input_json: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"type\":\"control_response\",\"response\":{\"subtype\":\"success\",\"request_id\":");
    json::format_string(out, request_id);
    out.append(",\"response\":{\"behavior\":\"allow\",\"updatedInput\":");
    out.append(if raw_input_json.len >= 2 && raw_input_json[0] == '{' { raw_input_json } else { "{}" });
    out.append("}}}\n");
}

fn build_claude_control_deny_line(request_id: const u8[:], reason: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"type\":\"control_response\",\"response\":{\"subtype\":\"success\",\"request_id\":");
    json::format_string(out, request_id);
    out.append(",\"response\":{\"behavior\":\"deny\",\"message\":");
    json::format_string(out, if reason.len > 0 { reason } else { "Denied by user in KChat KCode" });
    out.append("}}}\n");
}

fn build_claude_interrupt_line(request_id: const u8[:], out: u8[>..]&) {
    out.clear();
    out.append("{\"type\":\"control_request\",\"request_id\":");
    json::format_string(out, request_id);
    out.append(",\"request\":{\"subtype\":\"interrupt\",\"cancel_queued\":true}}\n");
}

// Strips VT100/ANSI CSI/OSC escape sequences and handles backspace/CR cleanly for PTY output.
fn strip_ansi_append(raw: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < raw.len {
        let b = raw[i];
        if b == 27 { // ESC
            if i + 1 < raw.len && raw[i + 1] == '[' {
                // CSI sequence: ESC [ ... final byte 0x40..0x7E
                i += 2;
                while i < raw.len && !(raw[i] >= 0x40 && raw[i] <= 0x7e) { i += 1; }
                if i < raw.len { i += 1; }
                continue;
            }
            if i + 1 < raw.len && raw[i + 1] == ']' {
                // OSC sequence: ESC ] ... BEL (0x07) or ST (ESC \)
                i += 2;
                while i < raw.len {
                    if raw[i] == 7 { i += 1; break; }
                    if raw[i] == 27 && i + 1 < raw.len && raw[i + 1] == '\\' { i += 2; break; }
                    i += 1;
                }
                continue;
            }
            // Other 2-byte ESC sequence (e.g. ESC =, ESC >)
            i += if i + 1 < raw.len { 2 } else { 1 };
            continue;
        }
        if b == '\r' {
            i += 1;
            continue;
        }
        if b == 8 { // Backspace
            if out.len > 0 && out[out.len - 1] != '\n' { out.pop(); }
            i += 1;
            continue;
        }
        if b == 7 { // BEL
            i += 1;
            continue;
        }
        out.push(b);
        i += 1;
    }
}

fn parse_git_worktree_porcelain(raw: const u8[:], out: WorktreeItem[>..]&) {
    out.clear();
    var cur = WorktreeItem { .. };
    var has_cur = false;
    var pos: i64 = 0;
    while pos <= raw.len && out.len < 32 {
        var end = pos;
        while end < raw.len && raw[end] != '\n' { end += 1; }
        var le = end;
        if le > pos && raw[le - 1] == '\r' { le -= 1; }
        let line = raw[pos..le];
        if line.len == 0 {
            if has_cur && cur.path.len > 0 {
                cur.is_main = out.len == 0;
                out.push(cur);
            }
            cur = WorktreeItem { .. };
            has_cur = false;
        } else if starts_with(line, "worktree ") {
            if has_cur && cur.path.len > 0 {
                cur.is_main = out.len == 0;
                out.push(cur);
            }
            cur = WorktreeItem { .. };
            copy1024(cur.path, trim(line[9..]));
            has_cur = true;
        } else if starts_with(line, "HEAD ") {
            let h = trim(line[5..]);
            let take = if h.len > 10 { 10 } else { h.len };
            copy32(cur.head, h[..take]);
        } else if starts_with(line, "branch ") {
            let b = trim(line[7..]);
            let short = if starts_with(b, "refs/heads/") { b[11..] } else { b };
            copy128(cur.branch, short);
        } else if line == "detached" {
            copy128(cur.branch, "(detached)");
        }
        if end >= raw.len { break; }
        pos = end + 1;
    }
    if has_cur && cur.path.len > 0 && out.len < 32 {
        cur.is_main = out.len == 0;
        out.push(cur);
    }
}

// ---------------------------------------------------------------------------
// Verified KCode Effort, Goal Budget, Settings, MCP & Slash Command Helpers
// ---------------------------------------------------------------------------

fn valid_effort(effort: i32) -> bool
    ensures range: result == (effort >= EFFORT_LOW && effort <= EFFORT_MAX)
{
    return effort >= EFFORT_LOW && effort <= EFFORT_MAX;
}

fn next_effort_level(effort: i32) -> i32
    requires in_range: effort >= EFFORT_LOW && effort <= EFFORT_MAX
    ensures still_valid: result >= EFFORT_LOW && result <= EFFORT_MAX
    ensures changes: result != effort
{
    if effort == EFFORT_LOW { return EFFORT_MEDIUM; }
    if effort == EFFORT_MEDIUM { return EFFORT_HIGH; }
    if effort == EFFORT_HIGH { return EFFORT_MAX; }
    return EFFORT_LOW;
}

const PALETTE_SCOPE_ALL:      i32 = 0;
const PALETTE_SCOPE_SESSIONS: i32 = 1;
const PALETTE_SCOPE_COMMANDS: i32 = 2;
const PALETTE_SCOPE_FILES:    i32 = 3;
const PALETTE_SCOPE_SETTINGS: i32 = 4;
const PALETTE_SCOPE_COUNT:    i32 = 5;

const PR_FILTER_MINE:   i32 = 0;
const PR_FILTER_REVIEW: i32 = 1;
const PR_FILTER_ALL:    i32 = 2;
const PR_FILTER_COUNT:  i32 = 3;

fn clamp_palette_scope(s: i32) -> i32
    ensures bounded: result >= 0 && result < PALETTE_SCOPE_COUNT
    ensures preserves: s < 0 || s >= PALETTE_SCOPE_COUNT || result == s
{
    if s < 0 || s >= PALETTE_SCOPE_COUNT { return PALETTE_SCOPE_ALL; }
    return s;
}

fn next_palette_scope(s: i32) -> i32
    ensures bounded: result >= 0 && result < PALETTE_SCOPE_COUNT
{
    if s < 0 || s >= PALETTE_SCOPE_COUNT - 1 { return PALETTE_SCOPE_ALL; }
    return s + 1;
}

fn clamp_pr_filter(f: i32) -> i32
    ensures bounded: result >= 0 && result < PR_FILTER_COUNT
    ensures preserves: f < 0 || f >= PR_FILTER_COUNT || result == f
{
    if f < 0 || f >= PR_FILTER_COUNT { return PR_FILTER_ALL; }
    return f;
}

fn clamp_nav_cursor(cur: i32, len: i32) -> i32
    requires non_neg_len: len >= 0 && len <= MAX_NAV_HISTORY
    ensures bounded: (len == 0 && result == -1) || (len > 0 && result >= 0 && result < len)
{
    if len == 0 { return -1; }
    if cur < 0 { return 0; }
    if cur >= len { return len - 1; }
    return cur;
}

fn can_nav_back(cur: i32, len: i32) -> bool
    requires non_neg_len: len >= 0 && len <= MAX_NAV_HISTORY
    ensures exact: result == (len > 1 && cur > 0 && cur < len)
{
    return len > 1 && cur > 0 && cur < len;
}

fn can_nav_forward(cur: i32, len: i32) -> bool
    requires non_neg_len: len >= 0 && len <= MAX_NAV_HISTORY
    ensures exact: result == (len > 1 && cur >= 0 && cur < len - 1)
{
    return len > 1 && cur >= 0 && cur < len - 1;
}

fn clamp_term_tab(idx: i32, count: i32) -> i32
    requires valid_cnt: count >= 1 && count <= MAX_TERM_TABS
    ensures bounded: result >= 0 && result < count
{
    if idx < 0 { return 0; }
    if idx >= count { return count - 1; }
    return idx;
}

fn harness_default_model_short(h: i32) -> const u8[:] {
    if h == HARNESS_CLAUDE { return "Claude · Sonnet"; }
    if h == HARNESS_CODEX { return "Codex · GPT-5"; }
    if h == HARNESS_OPENCODE { return "OpenCode"; }
    if h == HARNESS_CURSOR { return "Cursor Agent"; }
    if h == HARNESS_DEVIN { return "Devin"; }
    if h == HARNESS_HERMES { return "Hermes"; }
    if h == HARNESS_PI { return "Pi"; }
    return "Custom";
}

fn billet_capability_label(role: i32, zh: bool) -> const u8[:] {
    if role == BILLET_O { return if zh { "仅指挥" } else { "Command only" }; }
    if role == BILLET_B || role == BILLET_R { return if zh { "可写代码" } else { "Code write" }; }
    if role == BILLET_M { return if zh { "仅集成" } else { "Integrate" }; }
    if role == BILLET_S { return if zh { "复盘与文档" } else { "Review & docs" }; }
    if role == BILLET_I { return if zh { "专项支援" } else { "Specialist" }; }
    return if zh { "仅文档" } else { "Docs only" };
}

fn billet_flow_label(role: i32, zh: bool) -> const u8[:] {
    if role == BILLET_O { return if zh { "统筹 B · R" } else { "Leads B · R" }; }
    if role == BILLET_B || role == BILLET_R { return "← O · ⇢ I"; }
    if role == BILLET_M || role == BILLET_S { return "← B + R"; }
    if role == BILLET_I { return if zh { "⇠ B · R 升级支援" } else { "⇠ B · R Escalation" }; }
    return if zh { "旁路 · O / M / S" } else { "Sidecar · O/M/S" };
}

fn clamp_settings_tab(tab: i32) -> i32
    ensures bounded: result >= 0 && result < SET_TAB_COUNT
    ensures preserves: tab < 0 || tab >= SET_TAB_COUNT || result == tab
{
    if tab < 0 || tab >= SET_TAB_COUNT { return SET_TAB_GENERAL; }
    return tab;
}

fn clamp_thread_filter(f: i32) -> i32
    ensures bounded: result >= 0 && result < THREAD_FILTER_COUNT
    ensures preserves: f < 0 || f >= THREAD_FILTER_COUNT || result == f
{
    if f < 0 || f >= THREAD_FILTER_COUNT { return THREAD_FILTER_ALL; }
    return f;
}

fn clamp_goal_budget(tokens: i64) -> i64
    ensures bounded: result >= MIN_GOAL_BUDGET && result <= MAX_GOAL_BUDGET
{
    if tokens < MIN_GOAL_BUDGET { return MIN_GOAL_BUDGET; }
    if tokens > MAX_GOAL_BUDGET { return MAX_GOAL_BUDGET; }
    return tokens;
}

fn next_goal_budget(tokens: i64) -> i64
    ensures bounded: result >= MIN_GOAL_BUDGET && result <= MAX_GOAL_BUDGET
{
    if tokens < 50000 { return 50000; }
    if tokens < 100000 { return 100000; }
    if tokens < 250000 { return 250000; }
    if tokens < 500000 { return 500000; }
    if tokens < 1000000 { return 1000000; }
    return 50000;
}

fn goal_usage_pct(used: i64, budget: i64) -> i32
    requires valid_budget: budget >= MIN_GOAL_BUDGET && budget <= MAX_GOAL_BUDGET
    requires valid_used: used >= 0 && used <= MAX_TOKENS
    ensures bounded: result >= 0 && result <= 100
{
    if used <= 0 { return 0; }
    if used >= budget { return 100; }
    let pct = (used * 100) / budget;
    if pct < 0 { return 0; }
    if pct > 100 { return 100; }
    return pct as i32;
}

fn goal_budget_exceeded(enabled: bool, used: i64, budget: i64) -> bool
    requires valid_budget: budget >= MIN_GOAL_BUDGET && budget <= MAX_GOAL_BUDGET
    requires valid_used: used >= 0 && used <= MAX_TOKENS
    ensures exact: result == (enabled && used >= budget)
{
    return enabled && used >= budget;
}

fn can_add_mcp_server(count: i64) -> bool
    ensures exact: result == (count >= 0 && count < MAX_MCP_SERVERS)
{
    return count >= 0 && count < MAX_MCP_SERVERS;
}

fn effort_label(effort: i32, zh: bool) -> const u8[:] {
    if effort == EFFORT_LOW { return if zh { "低推理" } else { "Low" }; }
    if effort == EFFORT_HIGH { return if zh { "高推理" } else { "High" }; }
    if effort == EFFORT_MAX { return if zh { "极限推理" } else { "Max" }; }
    return if zh { "中推理" } else { "Medium" };
}

fn effort_cli_name(effort: i32) -> const u8[:] {
    if effort == EFFORT_LOW { return "low"; }
    if effort == EFFORT_HIGH { return "high"; }
    if effort == EFFORT_MAX { return "max"; }
    return "medium";
}

fn settings_tab_label(tab: i32, zh: bool) -> const u8[:] {
    if tab == SET_TAB_GENERAL { return if zh { "通用" } else { "General" }; }
    if tab == SET_TAB_PROVIDERS { return if zh { "提供方" } else { "Providers" }; }
    if tab == SET_TAB_ORCHESTRATION { return if zh { "编排" } else { "Orchestration" }; }
    if tab == SET_TAB_SKILLS { return if zh { "战术技能" } else { "Skills" }; }
    if tab == SET_TAB_MCP { return if zh { "MCP" } else { "MCP Servers" }; }
    if tab == SET_TAB_PROJECTS { return if zh { "项目" } else { "Projects" }; }
    if tab == SET_TAB_ARCHIVED { return if zh { "已归档" } else { "Archived" }; }
    if tab == SET_TAB_GITHUB { return "GitHub"; }
    return if zh { "快捷键" } else { "Shortcuts" };
}

fn parse_gh_pr_list_json(raw: const u8[:], out: PullRequestItem[>..]&) {
    out.clear();
    let trimmed = trim(raw);
    if trimmed.len < 2 || trimmed[0] != '[' { return; }
    var nodes: json::Node[>..] = [];
    var dec:   u8[>..]         = [];
    let root, err = json::parse(trimmed, nodes, dec);
    if err.len > 0 || !root { return; }
    json::each(root) { item =>
        if out.len < 20 {
            var pr = PullRequestItem { .. };
            pr.number = json_codec::j_i64(item, "number", 0);
            var tmp: u8[>..] = [];
            if json_codec::j_str(item, "title", tmp) { copy256(pr.title, tmp[..]); }
            if json_codec::j_str(item, "state", tmp) { copy24_state(pr.state, tmp[..]); }
            if json_codec::j_str(item, "headRefName", tmp) { copy128(pr.branch, tmp[..]); }
            let auth = json::member(item, "author");
            if auth {
                if json_codec::j_str(auth, "login", tmp) { copy64(pr.author, tmp[..]); }
            }
            if pr.number > 0 { out.push(pr); }
        }
    };
}

fn copy24_state(dst: u8[..24]&, src: const u8[:]) {
    dst.clear();
    let n = utf8_prefix(src, 24);
    if n > 0 { dst.append(src[..n]); }
}

fn slash_cmd_name(idx: i32) -> const u8[:] {
    if idx == 0 { return "/new"; }
    if idx == 1 { return "/model"; }
    if idx == 2 { return "/files"; }
    if idx == 3 { return "/git"; }
    if idx == 4 { return "/terminal"; }
    if idx == 5 { return "/verify"; }
    if idx == 6 { return "/fork"; }
    if idx == 7 { return "/goal"; }
    if idx == 8 { return "/settings"; }
    if idx == 9 { return "/dispatch"; }
    if idx == 10 { return "/stop"; }
    if idx == 11 { return "/clear"; }
    if idx == 12 { return "/archive"; }
    if idx == 13 { return "/prs"; }
    return "/rename ";
}

fn slash_cmd_desc(idx: i32, zh: bool) -> const u8[:] {
    if idx == 0 { return if zh { "新建智能体对话" } else { "Start a new agent thread" }; }
    if idx == 1 { return if zh { "切换引擎、模型与推理强度" } else { "Choose agent, model & effort" }; }
    if idx == 2 { return if zh { "打开右侧文件与代码搜索" } else { "Open project files & rg search" }; }
    if idx == 3 { return if zh { "打开右侧 Git 变更、PR 与 Worktrees" } else { "Open Git diff, PRs & worktrees" }; }
    if idx == 4 { return if zh { "打开右侧交互式 PTY 终端" } else { "Open interactive POSIX PTY" }; }
    if idx == 5 { return if zh { "运行 K 工具链与形式化验证" } else { "Open K toolchain & k verify" }; }
    if idx == 6 { return if zh { "从当前对话分支出新会话" } else { "Fork current thread into a branch" }; }
    if idx == 7 { return if zh { "开关目标模式与 Token 预算" } else { "Toggle Goal Mode token budget" }; }
    if idx == 8 { return if zh { "打开完整 KCode 设置" } else { "Open full KCode Settings" }; }
    if idx == 9 { return if zh { "按 7 岗位编排派发子任务 (/dispatch B ...)" } else { "Dispatch a billet task (/dispatch B ...)" }; }
    if idx == 10 { return if zh { "停止当前正在运行的智能体" } else { "Stop active agent run" }; }
    if idx == 11 { return if zh { "清空当前会话消息记录" } else { "Clear active thread transcript" }; }
    if idx == 12 { return if zh { "归档当前对话" } else { "Archive active thread" }; }
    if idx == 13 { return if zh { "打开右侧 Pull Requests 面板" } else { "Open Pull Requests panel" }; }
    return if zh { "重命名当前对话 (/rename 新标题)" } else { "Rename active thread (/rename title)" };
}

fn push_mcp_preset(out: McpServerConfig[>..]&, id: const u8[:], name: const u8[:],
                   transport: i32, target: const u8[:], args: const u8[:], enabled: bool) {
    if out.len >= MAX_MCP_SERVERS { return; }
    var m = McpServerConfig {
        transport: transport,
        enabled:   enabled,
        builtin:   true,
        ..
    };
    copy64(m.id, id);
    copy64(m.name, name);
    copy512(m.target, target);
    copy512(m.args, args);
    out.push(m);
}

fn default_mcp_presets(out: McpServerConfig[>..]&) {
    out.clear();
    push_mcp_preset(out, "klang", "K Language (klang)", MCP_STDIO, "k", "lsp", true);
    push_mcp_preset(out, "linear", "Linear", MCP_HTTP, "https://mcp.linear.app/mcp", "", false);
    push_mcp_preset(out, "notion", "Notion", MCP_HTTP, "https://mcp.notion.com/mcp", "", false);
    push_mcp_preset(out, "sentry", "Sentry", MCP_HTTP, "https://mcp.sentry.dev/mcp", "", false);
    push_mcp_preset(out, "supabase", "Supabase", MCP_HTTP, "https://mcp.supabase.com/mcp", "", false);
    push_mcp_preset(out, "cloudflare", "Cloudflare", MCP_HTTP, "https://bindings.mcp.cloudflare.com/mcp", "", false);
    push_mcp_preset(out, "vercel", "Vercel", MCP_HTTP, "https://mcp.vercel.com", "", false);
    push_mcp_preset(out, "stripe", "Stripe", MCP_HTTP, "https://mcp.stripe.com", "", false);
}

fn encode_claude_mcp_config_json(servers: const McpServerConfig[:], out: u8[>..]&) -> i64 {
    out.clear();
    out.append("{\"mcpServers\":{");
    var written: i64 = 0;
    for s in servers {
        if !s.enabled || s.name.len == 0 || s.target.len == 0 { continue; }
        // Skip built-in `k lsp` placeholder from Claude MCP JSON (it's an LSP, not stdio MCP unless configured)
        if s.builtin && s.id[..] == "klang" && s.args[..] == "lsp" { continue; }
        if written > 0 { out.push(','); }
        json::format_string(out, s.id[..]);
        out.append(":{");
        if s.transport == MCP_STDIO {
            json_codec::jb_str(out, "command", s.target[..], false);
            out.append(",\"args\":[");
            var ai: i64 = 0;
            var arg_cnt: i64 = 0;
            while ai < s.args.len {
                while ai < s.args.len && (s.args[ai] == ' ' || s.args[ai] == '\t') { ai += 1; }
                if ai >= s.args.len { break; }
                let st = ai;
                while ai < s.args.len && s.args[ai] != ' ' && s.args[ai] != '\t' { ai += 1; }
                if arg_cnt > 0 { out.push(','); }
                json::format_string(out, s.args[st..ai]);
                arg_cnt += 1;
            }
            out.push(']');
        } else {
            json_codec::jb_str(out, "type", "http", false);
            json_codec::jb_str(out, "url", s.target[..], true);
        }
        out.push('}');
        written += 1;
    }
    out.append("}}");
    return written;
}

// ---------------------------------------------------------------------------
// Phase 1-3 Pure-K Helpers: Auto-Title, Safe Path Extraction, ANSI SGR Parser
// ---------------------------------------------------------------------------

fn derive_session_title(prompt: const u8[:], out: u8[..128]&) {
    out.clear();
    var clean: u8[>..] = [];
    var prev_sp = true;
    for b in prompt {
        let is_ws = b == ' ' || b == '\t' || b == '\r' || b == '\n';
        if is_ws {
            if !prev_sp { clean.push(' '); prev_sp = true; }
        } else {
            clean.push(b);
            prev_sp = false;
        }
    }
    let s0 = trim(clean[..]);
    if s0.len == 0 { return; }
    var s = s0;
    if s.len > 1 && (s[0] == '$' || s[0] == '/') {
        let sp = find(s, " ");
        if sp > 0 && sp + 1 < s.len {
            let rest = trim(s[sp + 1..]);
            if rest.len >= 3 { s = rest; }
        }
    }
    let n = utf8_prefix(s, 48);
    if n > 0 { out.append(s[..n]); }
    if n < s.len { out.append("…"); }
}

fn is_path_delim(b: u8) -> bool {
    return b == ' ' || b == '\t' || b == '\r' || b == '\n' ||
           b == '"' || b == '\'' || b == '`' || b == '(' || b == ')' ||
           b == '[' || b == ']' || b == '{' || b == '}' || b == ',' || b == ';';
}

// Extracts the first safe relative repo file path (with optional `:line`) from text.
fn extract_repo_path_ref(text: const u8[:], out_path: u8[..512]&, out_line: i64&) -> bool {
    out_path.clear();
    out_line = 0;
    var i: i64 = 0;
    while i < text.len {
        while i < text.len && is_path_delim(text[i]) { i += 1; }
        if i >= text.len { break; }
        let start = i;
        while i < text.len && !is_path_delim(text[i]) { i += 1; }
        var tok = text[start..i];
        while tok.len > 0 && (tok[tok.len - 1] == '.' || tok[tok.len - 1] == ':') {
            tok = tok[..tok.len - 1];
        }
        if tok.len < 3 { continue; }
        var colon: i64 = -1;
        for k in tok.len {
            if tok[k] == ':' { colon = k; break; }
        }
        let raw_path = if colon > 0 { tok[..colon] } else { tok };
        if raw_path.len < 3 || raw_path.len > 512 { continue; }
        if find(raw_path, "://") >= 0 { continue; }
        var last_sl: i64 = -1;
        var last_dot: i64 = -1;
        for k in raw_path.len {
            if raw_path[k] == '/' { last_sl = k; }
            if raw_path[k] == '.' { last_dot = k; }
        }
        if last_dot <= last_sl + 1 || last_dot >= raw_path.len - 1 { continue; }
        if !is_safe_rel_path(raw_path) { continue; }
        var ln: i64 = 0;
        if colon > 0 && colon + 1 < tok.len {
            for k in (colon + 1)..tok.len {
                let d = tok[k];
                if d >= '0' && d <= '9' && ln < 1000000 {
                    ln = ln * 10 + (d - '0');
                } else {
                    break;
                }
            }
        }
        copy512(out_path, raw_path);
        out_line = ln;
        return true;
    }
    return false;
}

// Sanitizes PTY output while preserving ANSI SGR (`ESC [ ... m`) color/weight sequences.
fn sanitize_pty_keep_sgr_append(raw: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < raw.len {
        let b = raw[i];
        if b == 27 {
            if i + 1 < raw.len && raw[i + 1] == '[' {
                let seq_start = i;
                var j = i + 2;
                while j < raw.len && !(raw[j] >= 0x40 && raw[j] <= 0x7e) { j += 1; }
                if j < raw.len {
                    if raw[j] == 'm' && (j - seq_start) <= 24 {
                        out.append(raw[seq_start..j + 1]);
                    }
                    i = j + 1;
                } else {
                    i = raw.len;
                }
                continue;
            }
            if i + 1 < raw.len && raw[i + 1] == ']' {
                i += 2;
                while i < raw.len {
                    if raw[i] == 7 { i += 1; break; }
                    if raw[i] == 27 && i + 1 < raw.len && raw[i + 1] == '\\' { i += 2; break; }
                    i += 1;
                }
                continue;
            }
            i += if i + 1 < raw.len { 2 } else { 1 };
            continue;
        }
        if b == '\r' || b == 7 { i += 1; continue; }
        if b == 8 {
            if out.len > 0 && out[out.len - 1] != '\n' { out.pop(); }
            i += 1;
            continue;
        }
        out.push(b);
        i += 1;
    }
}

fn clamp_sgr_fg(code: i32) -> i32
    ensures valid: result == -1 || (result >= 0 && result <= 15)
{
    if code >= 30 && code <= 37 { return code - 30; }
    if code >= 90 && code <= 97 { return 8 + (code - 90); }
    return -1;
}

// Parses one PTY line containing ANSI SGR (`ESC [ ... m`) into plain text + color spans.
fn parse_ansi_sgr_line(raw: const u8[:], out_plain: u8[>..]&, out_spans: AnsiSpan[>..]&) {
    out_plain.clear();
    out_spans.clear();
    var fg: i32 = -1;
    var bold = false;
    var dim = false;
    var span_start: i64 = 0;
    var i: i64 = 0;
    while i < raw.len {
        if raw[i] == 27 && i + 1 < raw.len && raw[i + 1] == '[' {
            if out_plain.len > span_start && (fg >= 0 || bold || dim) && out_spans.len < 64 {
                out_spans.push(AnsiSpan { start: span_start, end: out_plain.len, fg_code: fg, bold: bold, dim: dim });
            }
            var j = i + 2;
            while j < raw.len && !(raw[j] >= 0x40 && raw[j] <= 0x7e) { j += 1; }
            if j < raw.len && raw[j] == 'm' {
                let params = raw[i + 2..j];
                if params.len == 0 {
                    fg = -1; bold = false; dim = false;
                } else {
                    var p: i64 = 0;
                    var cur: i32 = 0;
                    var has_d = false;
                    while p <= params.len {
                        let ch: u8 = if p < params.len { params[p] } else { ';' };
                        if ch >= '0' && ch <= '9' {
                            if cur < 1000 { cur = cur * 10 + (ch - '0'); }
                            has_d = true;
                        } else if ch == ';' {
                            let code = if has_d { cur } else { 0 };
                            if code == 0 { fg = -1; bold = false; dim = false; }
                            else if code == 1 { bold = true; }
                            else if code == 2 { dim = true; }
                            else if code == 22 { bold = false; dim = false; }
                            else if code == 39 { fg = -1; }
                            else {
                                let mapped = clamp_sgr_fg(code);
                                if mapped >= 0 { fg = mapped; }
                            }
                            cur = 0;
                            has_d = false;
                        }
                        p += 1;
                    }
                }
                i = j + 1;
            } else {
                i = if j < raw.len { j + 1 } else { raw.len };
            }
            span_start = out_plain.len;
            continue;
        }
        out_plain.push(raw[i]);
        i += 1;
    }
    if out_plain.len > span_start && (fg >= 0 || bold || dim) && out_spans.len < 64 {
        out_spans.push(AnsiSpan { start: span_start, end: out_plain.len, fg_code: fg, bold: bold, dim: dim });
    }
}
