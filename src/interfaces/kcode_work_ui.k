// Pure-K KChat Work Page Presentation Layer (KGPUI):
// Authentic WeChat Desktop UI/UX consistent with KChat's Chats & Contacts pages,
// powered by the full Pure-K KCode local coding agent workbench:
//   - Flush edge-to-edge split layout (no floating outer borders or black gutters)
//   - 48dp WeChat ConvHead (Search + New Chat + Collapse) aligned with 47dp ChatHeader
//   - 34dp WeChat filter tab strip (All / Active / Archived) with crisp underline
//   - WeChat-style two-line conversation rows with monochrome agent badge & last-message preview
//   - Helpful empty state with 1-click starter prompts so users never face dead black boxes
//   - Flush WeChat bottom composer: top icon toolbar (Attach / Skills / Access+Plan / Model /
//     Project / Goal + quick Inspector shortcuts), spacious typing area with live IME preedit,
//     and crisp WeChat bottom-right "发送" button
//   - Expandable Tool Call cards with 1-click repo file jump & 1-click response copy
//   - Resizable flush Right Inspector (Multi-File tabs, Git Commit/WT/PRs, ANSI 16-color PTY, K)
//   - Complete 7-page KCode Settings with search filter & 4-tier 7-Billet orchestration topology.

namespace kcode_work_ui;

import std;
import kgpui;
import src.domain.kcode_model;
import src.application.kcode_workbench;
import src.infrastructure.kcode_runtime;
import src.interfaces.theme;
import src.interfaces.syntax;
import src.interfaces.composer;

// Collision-free field IDs (distinct from KChat's 0..42!)
const FLD_FIELD_BASE:      i64 = 8000;
const FLD_CHAT_INPUT:      i32 = 60;
const FLD_WORKSPACE_PATH:  i32 = 61;
const FLD_MODEL:           i32 = 62;
const FLD_CUSTOM_EXEC:     i32 = 63;
const FLD_CUSTOM_ARGS:     i32 = 64;
const FLD_FILE_QUERY:      i32 = 65;
const FLD_FILE_BODY:       i32 = 66;
const FLD_GIT_QUERY:       i32 = 67;
const FLD_TERMINAL:        i32 = 68;
const FLD_VERIFY_ENTRY:    i32 = 69;
const FLD_WORKTREE_BRANCH: i32 = 70;
const FLD_THREAD_SEARCH:   i32 = 71;
const FLD_MCP_NAME:        i32 = 72;
const FLD_MCP_TARGET:      i32 = 73;
const FLD_MCP_ARGS:        i32 = 74;
const FLD_WT_CUSTOM_DIR:   i32 = 75;
const FLD_RENAME_TITLE:    i32 = 76;
const FLD_TRANSCRIPT_FIND: i32 = 77;
const FLD_GIT_COMMIT_MSG:  i32 = 78;
const FLD_BILLET_MODEL:    i32 = 79;
const FLD_SETTINGS_SEARCH: i32 = 80;

// Collision-free core action IDs (7000..7999)
const ACT_MIN:                   i64 = 7000;
const ACT_MAX:                   i64 = 7999;
const ACT_TAB_BASE:              i64 = 7000; // 7000..7005
const ACT_CHAT_SEND:             i64 = 7020;
const ACT_CHAT_STOP:             i64 = 7021;
const ACT_CHAT_NEW:              i64 = 7022;
const ACT_CHAT_CLEAR:            i64 = 7023;
const ACT_HARNESS_BASE:          i64 = 7180; // 7180..7187 (8 harnesses)
const ACT_ACCESS_CYCLE:          i64 = 7030;
const ACT_KFIRST_TOGGLE:         i64 = 7031;
const ACT_CUSTOM_CFG_TOGGLE:     i64 = 7032;
const ACT_WS_APPLY:              i64 = 7033;
const ACT_ENV_REFRESH:           i64 = 7034;
const ACT_SPLIT_TOGGLE:          i64 = 7035;
const ACT_SPLIT_NEXT:            i64 = 7036;
const ACT_PANE_FOCUS_PRIMARY:    i64 = 7037;
const ACT_PANE_FOCUS_SECONDARY:  i64 = 7038;
const ACT_APPROVAL_ALLOW:        i64 = 7039;
const ACT_APPROVAL_DENY:         i64 = 7040;
const ACT_DRAWER_TOGGLE:         i64 = 7041;
const ACT_SETTINGS_TOGGLE:       i64 = 7042;
const ACT_WS_SWITCHER_TOGGLE:    i64 = 7043;
const ACT_SKILL_PICKER_TOGGLE:   i64 = 7044;
const ACT_HARNESS_BAR_TOGGLE:    i64 = 7045;
const ACT_SIDEBAR_COLLAPSE:      i64 = 7046;
const ACT_EFFORT_CYCLE:          i64 = 7047;
const ACT_GOAL_TOGGLE:           i64 = 7048;
const ACT_GOAL_BUDGET_CYCLE:     i64 = 7049;

const ACT_FILE_UP:               i64 = 7050;
const ACT_FILE_REFRESH:          i64 = 7051;
const ACT_FILE_EDIT_TOGGLE:      i64 = 7052;
const ACT_FILE_SAVE:             i64 = 7053;
const ACT_FILE_RELOAD:           i64 = 7054;
const ACT_FILE_SEARCH:           i64 = 7055;
const ACT_FILE_SEARCH_CLEAR:     i64 = 7056;

const ACT_CHAT_FORK:             i64 = 7060;
const ACT_RENAME_TOGGLE:         i64 = 7061;
const ACT_RENAME_COMMIT:         i64 = 7062;
const ACT_REPROBE_ENV:           i64 = 7063;
const ACT_MCP_TRANSPORT_TOGGLE:  i64 = 7064;
const ACT_MCP_ADD:               i64 = 7065;
const ACT_THREAD_FILTER_BASE:    i64 = 7066; // 7066..7068
const ACT_SET_TAB_BASE:          i64 = 7070; // 7070..7076

const ACT_GIT_SUB_PRS:           i64 = 7079;
const ACT_GIT_REFRESH:           i64 = 7080;
const ACT_GIT_SUB_CHANGES:       i64 = 7081;
const ACT_GIT_SUB_HISTORY:       i64 = 7082;
const ACT_GIT_SUB_BRANCHES:      i64 = 7083;
const ACT_GIT_FULL_DIFF:         i64 = 7084;
const ACT_GIT_SEARCH:            i64 = 7085;
const ACT_WT_CREATE:             i64 = 7086;

const ACT_SETTING_TOGGLE_BASE:   i64 = 7090; // 7090..7099
const ACT_DEF_ACCESS_CYCLE:      i64 = 7087;
const ACT_DEF_EFFORT_CYCLE:      i64 = 7088;
const ACT_DEF_KFIRST_TOGGLE:     i64 = 7089;

const ACT_TERM_RUN:              i64 = 7100;
const ACT_TERM_STOP:             i64 = 7101;
const ACT_TERM_CLEAR:            i64 = 7102;
const ACT_TERM_QUICK_STATUS:     i64 = 7103;
const ACT_TERM_QUICK_KVER:       i64 = 7104;
const ACT_TERM_QUICK_LS:         i64 = 7105;
const ACT_TERM_CTRL_C:           i64 = 7106;
const ACT_TERM_RESTART_PTY:      i64 = 7107;
const ACT_SLASH_CMD_BASE:        i64 = 7904; // 7904..7914

const ACT_TC_CHECK:              i64 = 7120;
const ACT_TC_TEST:               i64 = 7121;
const ACT_TC_VERIFY:             i64 = 7122;
const ACT_TC_BUILD:              i64 = 7123;
const ACT_TC_FORMAT:             i64 = 7124;
const ACT_TC_STOP:               i64 = 7125;

// Dynamic list item action ranges (7130..7999)
const ACT_MCP_TOGGLE_BASE:       i64 = 7130; // 7130..7153 (24)
const ACT_MCP_REMOVE_BASE:       i64 = 7154; // 7154..7177 (24)
const ACT_SESSION_SELECT_BASE:   i64 = 7200; // 7200..7263 (64)
const ACT_SESSION_DELETE_BASE:   i64 = 7270; // 7270..7333 (64)
const ACT_WORKSPACE_SELECT_BASE: i64 = 7340; // 7340..7363 (24)
const ACT_WORKSPACE_REMOVE_BASE: i64 = 7365; // 7365..7388 (24)
const ACT_FILE_ENTRY_BASE:       i64 = 7400; // 7400..7499 (100)
const ACT_SEARCH_HIT_BASE:       i64 = 7500; // 7500..7554 (55)
const ACT_SESSION_ARCHIVE_BASE:  i64 = 7555; // 7555..7618 (64)
const ACT_GIT_CHANGE_BASE:       i64 = 7620; // 7620..7699 (80)
const ACT_GIT_STAGE_BASE:        i64 = 7710; // 7710..7789 (80)
const ACT_GIT_COMMIT_BASE:       i64 = 7800; // 7800..7859 (60)
const ACT_BILLET_CYCLE_BASE:     i64 = 7870; // 7870..7876 (7)
const ACT_BILLET_DISPATCH_BASE:  i64 = 7878; // 7878..7884 (7)
const ACT_SKILL_USE_BASE:        i64 = 7890; // 7890..7902 (13)
const ACT_TERM_HIST_BASE:        i64 = 7920; // 7920..7931 (12)
const ACT_WT_OPEN_BASE:          i64 = 7940; // 7940..7955 (16)
const ACT_WT_REMOVE_BASE:        i64 = 7960; // 7960..7975 (16)
const ACT_GIT_PR_BASE:           i64 = 7976; // 7976..7995 (20)

// Extended action IDs (8200..10099 — zero overlap with ui.k 200..6500 & fields 8000..8099!)
const ACT_EXT_MIN:                   i64 = 8200;
const ACT_EXT_MAX:                   i64 = 10099;
const ACT_POP_CLOSE:                 i64 = 8200;
const ACT_POP_ACCESS:                i64 = 8201;
const ACT_POP_MODEL:                 i64 = 8202;
const ACT_POP_BRANCH:                i64 = 8203;
const ACT_POP_GOAL:                  i64 = 8204;
const ACT_POP_PLUS:                  i64 = 8205;
const ACT_POP_SIDEBAR_OPTS:          i64 = 8206;
const ACT_PLAN_MODE_TOGGLE:          i64 = 8207;
const ACT_SIDEBAR_SEARCH_TOGGLE:     i64 = 8208;
const ACT_SIDEBAR_GROUPED_TOGGLE:    i64 = 8209;
const ACT_TRANSCRIPT_FIND_TOGGLE:    i64 = 8210;
const ACT_TRANSCRIPT_FIND_CLEAR:     i64 = 8211;
const ACT_WORK_ATTACH:               i64 = 8212;
const ACT_GIT_COMMIT:                i64 = 8213;
const ACT_BILLET_RESET_ALL:          i64 = 8214;
const ACT_BILLET_MODAL_SAVE:         i64 = 8215;
const ACT_BILLET_MODAL_RESET:        i64 = 8216;
const ACT_OPEN_PRS_QUICK:            i64 = 8217;
const ACT_WS_PICK_FOLDER:            i64 = 8218;
const ACT_ACCESS_SET_BASE:           i64 = 8220; // 8220..8223 (4 tiers)
const ACT_EFFORT_SET_BASE:           i64 = 8230; // 8230..8233 (4 levels)
const ACT_GOAL_BUDGET_SET_BASE:      i64 = 8240; // 8240..8245 (6 budgets)
const ACT_QUICK_PROMPT_BASE:         i64 = 8250; // 8250..8253 (4 starter cards)
const ACT_WS_COLLAPSE_BASE:          i64 = 8260; // 8260..8283 (24)
const ACT_FILE_TAB_SELECT_BASE:      i64 = 8300; // 8300..8307 (8)
const ACT_FILE_TAB_CLOSE_BASE:       i64 = 8310; // 8310..8317 (8)
const ACT_ATTACH_REMOVE_BASE:        i64 = 8320; // 8320..8327 (8)
const ACT_BILLET_EDIT_BASE:          i64 = 8340; // 8340..8346 (7)
const ACT_BILLET_MODAL_HARNESS_BASE: i64 = 8350; // 8350..8358 (Auto + 8 harnesses)
const ACT_SESSION_PIN_BASE:          i64 = 8400; // 8400..8463 (64)
const ACT_SESSION_MENU_BASE:         i64 = 8470; // 8470..8533 (64)
const ACT_TOOL_TOGGLE_BASE:          i64 = 8600; // 8600..9099 (500)
const ACT_TOOL_OPEN_FILE_BASE:       i64 = 9100; // 9100..9599 (500)
const ACT_COPY_ITEM_BASE:            i64 = 9600; // 9600..10099 (500, handled in main.k)

// Dedicated KGPUI scroll container & splitter IDs
const SCROLL_SESSIONS:       i64 = 19010;
const SCROLL_TRANSCRIPT:     i64 = 19020;
const SCROLL_TRANSCRIPT_SEC: i64 = 19021;
const SCROLL_CHAT_INPUT:     i64 = 192414;
const SCROLL_FILES:          i64 = 19030;
const SCROLL_CODE_VIEW:      i64 = 19040;
const SCROLL_GIT_LIST:       i64 = 19050;
const SCROLL_GIT_DIFF:       i64 = 19060;
const SCROLL_WORKTREES:      i64 = 19061;
const SCROLL_TERMINAL:       i64 = 19070;
const SCROLL_ORCHESTRATION:  i64 = 19080;
const SCROLL_TOOLCHAIN:      i64 = 19090;
const INSPECTOR_SPLITTER_ID: i64 = 190959;

fn dp(v: f32, dpi: f32) -> f32 { return v * dpi; }

fn is_work_field(field: i32) -> bool {
    return field >= FLD_CHAT_INPUT && field <= FLD_SETTINGS_SEARCH;
}

fn is_work_action(act: i64) -> bool {
    return (act >= ACT_MIN && act <= ACT_MAX) || (act >= ACT_EXT_MIN && act <= ACT_EXT_MAX);
}

// ---------------------------------------------------------------------------
// Text Input / Backspace / Clear / Enter / Escape Dispatch for Work Fields
// ---------------------------------------------------------------------------

fn pop_utf8_64(s: u8[..64]&) {
    if s.len == 0 { return; }
    var n = s.len - 1;
    while n > 0 && (s[n] & 0xc0) == 0x80 { n -= 1; }
    var tmp: u8[>..] = [];
    if n > 0 { tmp.append(s[..n]); }
    s.clear();
    if tmp.len > 0 { s.append(tmp[..]); }
}

fn pop_utf8_128(s: u8[..128]&) {
    if s.len == 0 { return; }
    var n = s.len - 1;
    while n > 0 && (s[n] & 0xc0) == 0x80 { n -= 1; }
    var tmp: u8[>..] = [];
    if n > 0 { tmp.append(s[..n]); }
    s.clear();
    if tmp.len > 0 { s.append(tmp[..]); }
}

fn pop_utf8_256(s: u8[..256]&) {
    if s.len == 0 { return; }
    var n = s.len - 1;
    while n > 0 && (s[n] & 0xc0) == 0x80 { n -= 1; }
    var tmp: u8[>..] = [];
    if n > 0 { tmp.append(s[..n]); }
    s.clear();
    if tmp.len > 0 { s.append(tmp[..]); }
}

fn pop_utf8_512(s: u8[..512]&) {
    if s.len == 0 { return; }
    var n = s.len - 1;
    while n > 0 && (s[n] & 0xc0) == 0x80 { n -= 1; }
    var tmp: u8[>..] = [];
    if n > 0 { tmp.append(s[..n]); }
    s.clear();
    if tmp.len > 0 { s.append(tmp[..]); }
}

fn pop_utf8_1024(s: u8[..1024]&) {
    if s.len == 0 { return; }
    var n = s.len - 1;
    while n > 0 && (s[n] & 0xc0) == 0x80 { n -= 1; }
    var tmp: u8[>..] = [];
    if n > 0 { tmp.append(s[..n]); }
    s.clear();
    if tmp.len > 0 { s.append(tmp[..]); }
}

fn pop_utf8_4096(s: u8[..4096]&) {
    if s.len == 0 { return; }
    var n = s.len - 1;
    while n > 0 && (s[n] & 0xc0) == 0x80 { n -= 1; }
    var tmp: u8[>..] = [];
    if n > 0 { tmp.append(s[..n]); }
    s.clear();
    if tmp.len > 0 { s.append(tmp[..]); }
}

fn pop_utf8_dyn(s: u8[>..]&) {
    if s.len == 0 { return; }
    var n = s.len - 1;
    while n > 0 && (s[n] & 0xc0) == 0x80 { n -= 1; }
    var tmp: u8[>..] = [];
    if n > 0 { tmp.append(s[..n]); }
    s.clear();
    if tmp.len > 0 { s.append(tmp[..]); }
}

fn field_copy(wb: const kcode_workbench::Workbench&, field: i32, out: u8[>..]&) -> bool {
    out.clear();
    if field == FLD_CHAT_INPUT { out.append(wb.chat_input[..]); return out.len > 0; }
    if field == FLD_WORKSPACE_PATH { out.append(wb.workspace_input[..]); return out.len > 0; }
    if field == FLD_MODEL { out.append(wb.model_input[..]); return out.len > 0; }
    if field == FLD_CUSTOM_EXEC { out.append(wb.custom_exec[..]); return out.len > 0; }
    if field == FLD_CUSTOM_ARGS { out.append(wb.custom_args[..]); return out.len > 0; }
    if field == FLD_FILE_QUERY { out.append(wb.file_query[..]); return out.len > 0; }
    if field == FLD_FILE_BODY { out.append(wb.open_file_body[..]); return out.len > 0; }
    if field == FLD_GIT_QUERY { out.append(wb.git_query[..]); return out.len > 0; }
    if field == FLD_TERMINAL { out.append(wb.terminal_input[..]); return out.len > 0; }
    if field == FLD_VERIFY_ENTRY { out.append(wb.verify_entry[..]); return out.len > 0; }
    if field == FLD_WORKTREE_BRANCH { out.append(wb.worktree_branch_input[..]); return out.len > 0; }
    if field == FLD_THREAD_SEARCH { out.append(wb.thread_query[..]); return out.len > 0; }
    if field == FLD_MCP_NAME { out.append(wb.mcp_name_input[..]); return out.len > 0; }
    if field == FLD_MCP_TARGET { out.append(wb.mcp_target_input[..]); return out.len > 0; }
    if field == FLD_MCP_ARGS { out.append(wb.mcp_args_input[..]); return out.len > 0; }
    if field == FLD_WT_CUSTOM_DIR { out.append(wb.settings.worktree_custom_dir[..]); return out.len > 0; }
    if field == FLD_RENAME_TITLE { out.append(wb.rename_input[..]); return out.len > 0; }
    if field == FLD_TRANSCRIPT_FIND { out.append(wb.transcript_find_query[..]); return out.len > 0; }
    if field == FLD_GIT_COMMIT_MSG { out.append(wb.git_commit_msg[..]); return out.len > 0; }
    if field == FLD_BILLET_MODEL { out.append(wb.billet_model_input[..]); return out.len > 0; }
    if field == FLD_SETTINGS_SEARCH { out.append(wb.settings_query[..]); return out.len > 0; }
    return false;
}

fn field_has_value(wb: const kcode_workbench::Workbench&, field: i32) -> bool {
    if field == FLD_CHAT_INPUT { return wb.chat_input.len > 0; }
    if field == FLD_WORKSPACE_PATH { return wb.workspace_input.len > 0; }
    if field == FLD_MODEL { return wb.model_input.len > 0; }
    if field == FLD_CUSTOM_EXEC { return wb.custom_exec.len > 0; }
    if field == FLD_CUSTOM_ARGS { return wb.custom_args.len > 0; }
    if field == FLD_FILE_QUERY { return wb.file_query.len > 0; }
    if field == FLD_FILE_BODY { return wb.open_file_body.len > 0; }
    if field == FLD_GIT_QUERY { return wb.git_query.len > 0; }
    if field == FLD_TERMINAL { return wb.terminal_input.len > 0; }
    if field == FLD_VERIFY_ENTRY { return wb.verify_entry.len > 0; }
    if field == FLD_WORKTREE_BRANCH { return wb.worktree_branch_input.len > 0; }
    if field == FLD_THREAD_SEARCH { return wb.thread_query.len > 0; }
    if field == FLD_MCP_NAME { return wb.mcp_name_input.len > 0; }
    if field == FLD_MCP_TARGET { return wb.mcp_target_input.len > 0; }
    if field == FLD_MCP_ARGS { return wb.mcp_args_input.len > 0; }
    if field == FLD_WT_CUSTOM_DIR { return wb.settings.worktree_custom_dir.len > 0; }
    if field == FLD_RENAME_TITLE { return wb.rename_input.len > 0; }
    if field == FLD_TRANSCRIPT_FIND { return wb.transcript_find_query.len > 0; }
    if field == FLD_GIT_COMMIT_MSG { return wb.git_commit_msg.len > 0; }
    if field == FLD_BILLET_MODEL { return wb.billet_model_input.len > 0; }
    if field == FLD_SETTINGS_SEARCH { return wb.settings_query.len > 0; }
    return false;
}

fn field_clear(wb: kcode_workbench::Workbench&, field: i32) -> bool {
    if field == FLD_CHAT_INPUT { if wb.chat_input.len == 0 { return false; } kcode_workbench::clear_chat_draft(wb); return true; }
    if field == FLD_WORKSPACE_PATH { if wb.workspace_input.len == 0 { return false; } wb.workspace_input.clear(); return true; }
    if field == FLD_MODEL { if wb.model_input.len == 0 { return false; } wb.model_input.clear(); return true; }
    if field == FLD_CUSTOM_EXEC { if wb.custom_exec.len == 0 { return false; } wb.custom_exec.clear(); return true; }
    if field == FLD_CUSTOM_ARGS { if wb.custom_args.len == 0 { return false; } wb.custom_args.clear(); return true; }
    if field == FLD_FILE_QUERY { if wb.file_query.len == 0 { return false; } wb.file_query.clear(); return true; }
    if field == FLD_FILE_BODY { if wb.open_file_body.len == 0 { return false; } wb.open_file_body.clear(); wb.open_file_dirty = true; return true; }
    if field == FLD_GIT_QUERY { if wb.git_query.len == 0 { return false; } wb.git_query.clear(); return true; }
    if field == FLD_TERMINAL { if wb.terminal_input.len == 0 { return false; } wb.terminal_input.clear(); return true; }
    if field == FLD_VERIFY_ENTRY { if wb.verify_entry.len == 0 { return false; } wb.verify_entry.clear(); return true; }
    if field == FLD_WORKTREE_BRANCH { if wb.worktree_branch_input.len == 0 { return false; } wb.worktree_branch_input.clear(); return true; }
    if field == FLD_THREAD_SEARCH { if wb.thread_query.len == 0 { return false; } wb.thread_query.clear(); return true; }
    if field == FLD_MCP_NAME { if wb.mcp_name_input.len == 0 { return false; } wb.mcp_name_input.clear(); return true; }
    if field == FLD_MCP_TARGET { if wb.mcp_target_input.len == 0 { return false; } wb.mcp_target_input.clear(); return true; }
    if field == FLD_MCP_ARGS { if wb.mcp_args_input.len == 0 { return false; } wb.mcp_args_input.clear(); return true; }
    if field == FLD_WT_CUSTOM_DIR { if wb.settings.worktree_custom_dir.len == 0 { return false; } wb.settings.worktree_custom_dir.clear(); kcode_workbench::save_state(wb); return true; }
    if field == FLD_RENAME_TITLE { if wb.rename_input.len == 0 { return false; } wb.rename_input.clear(); return true; }
    if field == FLD_TRANSCRIPT_FIND { if wb.transcript_find_query.len == 0 { return false; } wb.transcript_find_query.clear(); return true; }
    if field == FLD_GIT_COMMIT_MSG { if wb.git_commit_msg.len == 0 { return false; } wb.git_commit_msg.clear(); return true; }
    if field == FLD_BILLET_MODEL { if wb.billet_model_input.len == 0 { return false; } wb.billet_model_input.clear(); return true; }
    if field == FLD_SETTINGS_SEARCH { if wb.settings_query.len == 0 { return false; } wb.settings_query.clear(); return true; }
    return false;
}

fn field_input(wb: kcode_workbench::Workbench&, field: i32, raw_text: const u8[:]) -> bool {
    if raw_text.len == 0 || !is_work_field(field) { return false; }
    if field == FLD_FILE_BODY {
        if wb.open_file_body.len + raw_text.len <= 131072 {
            wb.open_file_body.append(raw_text);
            wb.open_file_dirty = true;
            return true;
        }
        return false;
    }
    var clean: u8[>..] = [];
    for b in raw_text {
        if b == '\r' { continue; }
        if b == '\n' && field != FLD_CHAT_INPUT { clean.push(' '); }
        else if b == '\t' { clean.push(' '); }
        else { clean.push(b); }
    }
    if clean.len == 0 { return false; }
    if field == FLD_CHAT_INPUT {
        let a, b = kcode_workbench::chat_draft_range(wb);
        return kcode_workbench::replace_chat_draft(wb, a, b, clean[..]);
    }
    if field == FLD_WORKSPACE_PATH {
        let room = 1024 - wb.workspace_input.len;
        if room > 0 { wb.workspace_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_MODEL {
        let room = 128 - wb.model_input.len;
        if room > 0 { wb.model_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_CUSTOM_EXEC {
        let room = 512 - wb.custom_exec.len;
        if room > 0 { wb.custom_exec.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_CUSTOM_ARGS {
        let room = 512 - wb.custom_args.len;
        if room > 0 { wb.custom_args.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_FILE_QUERY {
        let room = 256 - wb.file_query.len;
        if room > 0 { wb.file_query.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_GIT_QUERY {
        let room = 256 - wb.git_query.len;
        if room > 0 { wb.git_query.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_TERMINAL {
        let room = 1024 - wb.terminal_input.len;
        if room > 0 { wb.terminal_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_VERIFY_ENTRY {
        let room = 512 - wb.verify_entry.len;
        if room > 0 { wb.verify_entry.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_WORKTREE_BRANCH {
        let room = 128 - wb.worktree_branch_input.len;
        if room > 0 { wb.worktree_branch_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_THREAD_SEARCH {
        let room = 128 - wb.thread_query.len;
        if room > 0 { wb.thread_query.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_MCP_NAME {
        let room = 64 - wb.mcp_name_input.len;
        if room > 0 { wb.mcp_name_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_MCP_TARGET {
        let room = 512 - wb.mcp_target_input.len;
        if room > 0 { wb.mcp_target_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_MCP_ARGS {
        let room = 512 - wb.mcp_args_input.len;
        if room > 0 { wb.mcp_args_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_WT_CUSTOM_DIR {
        let room = 512 - wb.settings.worktree_custom_dir.len;
        if room > 0 { wb.settings.worktree_custom_dir.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); kcode_workbench::save_state(wb); }
        return true;
    }
    if field == FLD_RENAME_TITLE {
        let room = 128 - wb.rename_input.len;
        if room > 0 { wb.rename_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_TRANSCRIPT_FIND {
        let room = 128 - wb.transcript_find_query.len;
        if room > 0 { wb.transcript_find_query.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_GIT_COMMIT_MSG {
        let room = 256 - wb.git_commit_msg.len;
        if room > 0 { wb.git_commit_msg.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_BILLET_MODEL {
        let room = 128 - wb.billet_model_input.len;
        if room > 0 { wb.billet_model_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_SETTINGS_SEARCH {
        let room = 128 - wb.settings_query.len;
        if room > 0 { wb.settings_query.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    return false;
}

fn chat_snap_cursor(wb: kcode_workbench::Workbench&) {
    if wb.chat_cursor < 0 { return; }
    var at: i64 = 0;
    while at < wb.chat_cursor && at < wb.chat_input.len {
        at = kgpui::next_grapheme(wb.chat_input[..], at);
    }
    wb.chat_cursor = if at >= wb.chat_input.len { -1 } else { at };
}

fn chat_place_cursor(wb: kcode_workbench::Workbench&, pos: i64, extend: bool) {
    if extend && wb.chat_anchor < 0 { wb.chat_anchor = kcode_workbench::chat_cursor_at(wb); }
    if !extend || wb.chat_anchor == pos { wb.chat_anchor = -1; }
    wb.chat_cursor = if pos >= wb.chat_input.len { -1 } else if pos < 0 { 0 } else { pos };
}

fn chat_select_all(wb: kcode_workbench::Workbench&) {
    chat_place_cursor(wb, 0, false);
    chat_place_cursor(wb, wb.chat_input.len, true);
}

fn chat_move_cursor(wb: kcode_workbench::Workbench&, forward: bool, edge: bool, extend: bool) {
    let left, right = kcode_workbench::chat_draft_range(wb);
    let pos = kcode_workbench::chat_cursor_at(wb);
    if edge { chat_place_cursor(wb, if forward { wb.chat_input.len } else { 0 }, extend); }
    else if !extend && left < right { chat_place_cursor(wb, if forward { right } else { left }, false); }
    else if !forward { chat_place_cursor(wb, composer::previous(wb.chat_input[..], pos), extend); }
    else if pos < wb.chat_input.len { chat_place_cursor(wb, kgpui::next_grapheme(wb.chat_input[..], pos), extend); }
}

fn chat_move_word(wb: kcode_workbench::Workbench&, forward: bool, extend: bool) {
    let pos = kcode_workbench::chat_cursor_at(wb);
    let target = if forward { composer::word_next(wb.chat_input[..], pos) } else { composer::word_prev(wb.chat_input[..], pos) };
    chat_place_cursor(wb, target, extend);
}

fn chat_erase(wb: kcode_workbench::Workbench&, forward: bool) -> bool {
    let a, b = kcode_workbench::chat_draft_range(wb);
    var left = a;
    var right = b;
    if left == right {
        if !forward { left = composer::previous(wb.chat_input[..], left); }
        else if right < wb.chat_input.len { right = kgpui::next_grapheme(wb.chat_input[..], right); }
    }
    if left == right || !kcode_workbench::replace_chat_draft(wb, left, right, "") { return false; }
    chat_snap_cursor(wb);
    return true;
}

fn chat_erase_word(wb: kcode_workbench::Workbench&) -> bool {
    let a, b = kcode_workbench::chat_draft_range(wb);
    var left = a;
    let right = b;
    if left == right { left = composer::word_prev(wb.chat_input[..], left); }
    if left == right || !kcode_workbench::replace_chat_draft(wb, left, right, "") { return false; }
    chat_snap_cursor(wb);
    return true;
}

fn chat_cluster_index(wb: const kcode_workbench::Workbench&, preedit_len: i64 = 0) -> i64 {
    if wb.chat_cursor < 0 && preedit_len == 0 { return -1; }
    let cur = kcode_workbench::chat_cursor_at(wb);
    var at: i64 = 0;
    var idx: i64 = 0;
    while at < cur && at < wb.chat_input.len {
        at = kgpui::next_grapheme(wb.chat_input[..], at);
        idx += 1;
    }
    return idx;
}

fn chat_hit(wb: kcode_workbench::Workbench&, ui: const kgpui::Elements&, tree: const kgpui::Tree&, x: f32, y: f32, extend: bool) {
    for i in ui.records.len {
        if ui.records[i].element.id != 19241 { continue; }
        let p = ui.records[i].paragraph;
        let box = tree.nodes[i].bounds;
        let h = if p.height > 0 { p.height } else { 18.0 };
        let rows = if p.count > 0 { p.wrapped_lines(ui.metrics, box.w) } else { 1 };
        var top = box.y + (box.h - h * rows) / 2;
        var start: i64 = 0;
        while start <= p.count {
            let end, next = composer::row_end(ui, p, box.w, start);
            if y < top + h || next > p.count {
                var j = start;
                var left = box.x;
                while j < end {
                    let w = ui.metrics[p.start + j].width;
                    if x < left + w / 2 { break; }
                    left += w;
                    j += 1;
                }
                var at: i64 = 0;
                for _ in j {
                    if at == wb.chat_input.len { break; }
                    at = kgpui::next_grapheme(wb.chat_input[..], at);
                }
                chat_place_cursor(wb, at, extend);
                return;
            }
            top += h;
            start = next;
        }
    }
}

fn chat_move_vertical(wb: kcode_workbench::Workbench&, ui: const kgpui::Elements&, tree: const kgpui::Tree&,
                      down: bool, extend: bool, dpi: f32) -> bool {
    for i in ui.records.len {
        if ui.records[i].element.id != 19241 { continue; }
        let p = ui.records[i].paragraph;
        let box = tree.nodes[i].bounds;
        if p.count == 0 { return false; }
        let idx = chat_cluster_index(wb, 0);
        let cur = composer::caret(ui, p, box, idx, dpi, false);
        let h = if p.height > 0 { p.height } else { 18.0 * dpi };
        let rows = p.wrapped_lines(ui.metrics, box.w);
        if rows <= 1 { return false; }
        let top = box.y + (box.h - h * rows) / 2;
        let target_y = if down { cur.y + h * 1.5 } else { cur.y - h * 0.5 };
        if target_y < top || target_y >= top + h * rows { return false; }
        let before_c = wb.chat_cursor;
        let before_a = wb.chat_anchor;
        chat_hit(wb, ui, tree, cur.x + 1.0, target_y, extend);
        return wb.chat_cursor != before_c || wb.chat_anchor != before_a;
    }
    return false;
}

fn field_backspace(wb: kcode_workbench::Workbench&, field: i32) -> bool {
    if field == FLD_CHAT_INPUT { return chat_erase(wb, false); }
    if field == FLD_WORKSPACE_PATH { pop_utf8_1024(wb.workspace_input); return true; }
    if field == FLD_MODEL { pop_utf8_128(wb.model_input); return true; }
    if field == FLD_CUSTOM_EXEC { pop_utf8_512(wb.custom_exec); return true; }
    if field == FLD_CUSTOM_ARGS { pop_utf8_512(wb.custom_args); return true; }
    if field == FLD_FILE_QUERY { pop_utf8_256(wb.file_query); return true; }
    if field == FLD_FILE_BODY { pop_utf8_dyn(wb.open_file_body); wb.open_file_dirty = true; return true; }
    if field == FLD_GIT_QUERY { pop_utf8_256(wb.git_query); return true; }
    if field == FLD_TERMINAL { pop_utf8_1024(wb.terminal_input); return true; }
    if field == FLD_VERIFY_ENTRY { pop_utf8_512(wb.verify_entry); return true; }
    if field == FLD_WORKTREE_BRANCH { pop_utf8_128(wb.worktree_branch_input); return true; }
    if field == FLD_THREAD_SEARCH { pop_utf8_128(wb.thread_query); return true; }
    if field == FLD_MCP_NAME { pop_utf8_64(wb.mcp_name_input); return true; }
    if field == FLD_MCP_TARGET { pop_utf8_512(wb.mcp_target_input); return true; }
    if field == FLD_MCP_ARGS { pop_utf8_512(wb.mcp_args_input); return true; }
    if field == FLD_WT_CUSTOM_DIR { pop_utf8_512(wb.settings.worktree_custom_dir); kcode_workbench::save_state(wb); return true; }
    if field == FLD_RENAME_TITLE { pop_utf8_128(wb.rename_input); return true; }
    if field == FLD_TRANSCRIPT_FIND { pop_utf8_128(wb.transcript_find_query); return true; }
    if field == FLD_GIT_COMMIT_MSG { pop_utf8_256(wb.git_commit_msg); return true; }
    if field == FLD_BILLET_MODEL { pop_utf8_128(wb.billet_model_input); return true; }
    if field == FLD_SETTINGS_SEARCH { pop_utf8_128(wb.settings_query); return true; }
    return false;
}

fn handle_return(wb: kcode_workbench::Workbench&, field: i32, shift: bool, modified_enter: bool, now_ms: i64) -> bool {
    if field == FLD_CHAT_INPUT {
        let want_newline = if wb.settings.send_with_cmd_enter { !modified_enter } else { shift };
        if want_newline { return field_input(wb, FLD_CHAT_INPUT, "\n"); }
        kcode_workbench::close_all_popovers(wb);
        return kcode_workbench::send_prompt(wb, wb.chat_input[..], now_ms);
    }
    if field == FLD_TERMINAL { return kcode_workbench::run_terminal(wb, wb.terminal_input[..]); }
    if field == FLD_FILE_QUERY { return kcode_workbench::search_files(wb, wb.file_query[..]); }
    if field == FLD_GIT_QUERY { return kcode_workbench::load_git_history(wb, wb.git_query[..]); }
    if field == FLD_GIT_COMMIT_MSG { return kcode_workbench::commit_git_changes(wb); }
    if field == FLD_WORKSPACE_PATH {
        let ok = kcode_workbench::add_or_switch_workspace(wb, wb.workspace_input[..]);
        if ok {
            wb.show_ws_switcher = false;
            kcode_workbench::close_all_popovers(wb);
        }
        return ok;
    }
    if field == FLD_VERIFY_ENTRY { return kcode_workbench::run_toolchain(wb, "verify"); }
    if field == FLD_WORKTREE_BRANCH { return kcode_workbench::create_worktree(wb, wb.worktree_branch_input[..]); }
    if field == FLD_MCP_NAME || field == FLD_MCP_TARGET || field == FLD_MCP_ARGS {
        return kcode_workbench::add_custom_mcp_server(wb);
    }
    if field == FLD_RENAME_TITLE { return kcode_workbench::rename_active_session(wb, wb.rename_input[..]); }
    if field == FLD_BILLET_MODEL {
        let role = wb.popover_target_idx as i32;
        if kcode_model::valid_billet(role) {
            let _ = kcode_workbench::set_billet_binding(wb, role, wb.billet_overrides[role], wb.billet_model_input[..]);
            kcode_workbench::close_all_popovers(wb);
            return true;
        }
        return false;
    }
    if field == FLD_FILE_BODY { return field_input(wb, FLD_FILE_BODY, "\n"); }
    return false;
}

fn handle_escape(wb: kcode_workbench::Workbench&, active_field: i32&) -> bool {
    if wb.open_popover != kcode_workbench::POP_NONE {
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if wb.transcript_find_open {
        wb.transcript_find_open = false;
        wb.transcript_find_query.clear();
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if wb.renaming_session {
        wb.renaming_session = false;
        wb.rename_input.clear();
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if wb.show_skill_picker || wb.show_harness_bar || wb.show_ws_switcher {
        wb.show_skill_picker = false;
        wb.show_harness_bar = false;
        wb.show_ws_switcher = false;
        return true;
    }
    if wb.settings_open {
        wb.settings_open = false;
        wb.active_tab = kcode_model::TAB_CHAT;
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if wb.settings.escape_stops_run && kcode_workbench::running_agent_count(wb) > 0 {
        return kcode_workbench::stop_active_agent(wb);
    }
    return false;
}

// ---------------------------------------------------------------------------
// Action Dispatcher
// ---------------------------------------------------------------------------

fn quick_starter_title(idx: i64, zh: bool) -> const u8[:] {
    if idx == 0 { return theme::tr(zh, "Explore repo", "解读当前项目结构"); }
    if idx == 1 { return theme::tr(zh, "Review changes", "检查 Git 变更并评审"); }
    if idx == 2 { return theme::tr(zh, "Run checks & tests", "运行构建与测试检查"); }
    return theme::tr(zh, "Plan a feature", "制定下一步开发计划");
}

fn quick_starter_prompt(idx: i64, zh: bool) -> const u8[:] {
    if idx == 0 { return theme::tr(zh, "Summarize this repository's directory architecture, key modules, and build commands.", "请快速梳理当前仓库的目录架构、核心模块与构建测试命令。"); }
    if idx == 1 { return theme::tr(zh, "Inspect git status and diff, then review for bugs, edge cases, or missing tests.", "请检查当前 git status 与 diff 变更，给出逻辑漏洞、边界问题与改进建议。"); }
    if idx == 2 { return theme::tr(zh, "Run the project checks and unit tests and summarize any failures or warnings.", "请运行当前项目的静态检查与测试套件，汇总结果并定位任何失败项。"); }
    return theme::tr(zh, "$k-plan Read the codebase and propose a concise step-by-step plan for our next milestone.", "$k-plan 请阅读当前代码并给出一份精简、可分步验证的下一步开发计划。");
}

fn open_inspector_tab(wb: kcode_workbench::Workbench&, tab: i32, active_field: i32&) {
    wb.settings_open = false;
    wb.inspector_open = true;
    wb.inspector_tab = tab;
    wb.active_tab = tab;
    kcode_workbench::close_all_popovers(wb);
    if tab == kcode_model::TAB_FILES {
        if wb.file_entries.len == 0 { let _ = kcode_workbench::refresh_files(wb); }
    } else if tab == kcode_model::TAB_GIT {
        let _ = kcode_workbench::refresh_git(wb);
        if wb.git_subtab == kcode_model::GIT_TAB_BRANCHES {
            let _ = kcode_workbench::load_git_branches(wb);
        } else if wb.git_diff_text.len == 0 {
            let _ = kcode_workbench::load_full_git_diff(wb);
        }
    } else if tab == kcode_model::TAB_TERMINAL {
        active_field = FLD_TERMINAL;
    }
}

fn handle_action(wb: kcode_workbench::Workbench&, act: i64, active_field: i32&, zh: bool, now_ms: i64) -> bool {
    if !is_work_action(act) { return false; }

    let target_sidx = kcode_workbench::active_target_session(wb);
    let has_target = target_sidx >= 0 && target_sidx < wb.sessions.len;

    // Extended actions (8200..9799)
    if act == ACT_POP_CLOSE { kcode_workbench::close_all_popovers(wb); return true; }
    if act == ACT_POP_ACCESS { kcode_workbench::toggle_popover(wb, kcode_workbench::POP_ACCESS); return true; }
    if act == ACT_POP_MODEL { kcode_workbench::toggle_popover(wb, kcode_workbench::POP_MODEL); return true; }
    if act == ACT_POP_BRANCH {
        kcode_workbench::toggle_popover(wb, kcode_workbench::POP_BRANCH);
        if wb.open_popover == kcode_workbench::POP_BRANCH { let _ = kcode_workbench::load_git_branches(wb); }
        return true;
    }
    if act == ACT_POP_GOAL { kcode_workbench::toggle_popover(wb, kcode_workbench::POP_GOAL); return true; }
    if act == ACT_POP_PLUS { kcode_workbench::toggle_popover(wb, kcode_workbench::POP_PLUS_MENU); return true; }
    if act == ACT_POP_SIDEBAR_OPTS { kcode_workbench::toggle_popover(wb, kcode_workbench::POP_SIDEBAR_OPTS); return true; }
    if act == ACT_PLAN_MODE_TOGGLE {
        if has_target {
            wb.sessions[target_sidx].plan_mode = !wb.sessions[target_sidx].plan_mode;
            kcode_workbench::save_state(wb);
        }
        return true;
    }
    if act == ACT_SIDEBAR_SEARCH_TOGGLE {
        wb.sidebar_search_open = !wb.sidebar_search_open;
        if wb.sidebar_search_open { active_field = FLD_THREAD_SEARCH; }
        else { wb.thread_query.clear(); active_field = FLD_CHAT_INPUT; }
        return true;
    }
    if act == ACT_SIDEBAR_GROUPED_TOGGLE {
        wb.sidebar_grouped = !wb.sidebar_grouped;
        return true;
    }
    if act == ACT_TRANSCRIPT_FIND_TOGGLE {
        wb.transcript_find_open = !wb.transcript_find_open;
        if wb.transcript_find_open { active_field = FLD_TRANSCRIPT_FIND; }
        else { wb.transcript_find_query.clear(); active_field = FLD_CHAT_INPUT; }
        return true;
    }
    if act == ACT_TRANSCRIPT_FIND_CLEAR {
        wb.transcript_find_open = false;
        wb.transcript_find_query.clear();
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act == ACT_WORK_ATTACH || act == ACT_WS_PICK_FOLDER {
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act == ACT_GIT_COMMIT { let _ = kcode_workbench::commit_git_changes(wb); return true; }
    if act == ACT_BILLET_RESET_ALL { kcode_workbench::reset_all_billets(wb); return true; }
    if act == ACT_BILLET_MODAL_SAVE {
        let role = wb.popover_target_idx as i32;
        if kcode_model::valid_billet(role) {
            let _ = kcode_workbench::set_billet_binding(wb, role, wb.billet_overrides[role], wb.billet_model_input[..]);
        }
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act == ACT_BILLET_MODAL_RESET {
        let role = wb.popover_target_idx as i32;
        if kcode_model::valid_billet(role) {
            let _ = kcode_workbench::set_billet_binding(wb, role, kcode_model::HARNESS_AUTO, "");
            wb.billet_model_input.clear();
        }
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act == ACT_OPEN_PRS_QUICK {
        wb.git_subtab = kcode_model::GIT_TAB_PRS;
        open_inspector_tab(wb, kcode_model::TAB_GIT, active_field);
        let _ = kcode_workbench::load_gh_prs(wb);
        return true;
    }
    if act >= ACT_QUICK_PROMPT_BASE && act < ACT_QUICK_PROMPT_BASE + 4 {
        let idx = act - ACT_QUICK_PROMPT_BASE;
        kcode_workbench::close_all_popovers(wb);
        let _ = kcode_workbench::send_prompt(wb, quick_starter_prompt(idx, zh), now_ms);
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act >= ACT_ACCESS_SET_BASE && act < ACT_ACCESS_SET_BASE + 4 {
        let mode = (act - ACT_ACCESS_SET_BASE) as i32;
        if has_target {
            wb.sessions[target_sidx].access_mode = mode;
            kcode_workbench::save_state(wb);
        }
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act >= ACT_EFFORT_SET_BASE && act < ACT_EFFORT_SET_BASE + 4 {
        let ef = (act - ACT_EFFORT_SET_BASE) as i32;
        if has_target {
            wb.sessions[target_sidx].effort = ef;
            kcode_workbench::save_state(wb);
        }
        return true;
    }
    if act >= ACT_GOAL_BUDGET_SET_BASE && act < ACT_GOAL_BUDGET_SET_BASE + 6 {
        let budgets: i64[6] = [50000, 100000, 200000, 500000, 1000000, 2000000];
        let bidx = act - ACT_GOAL_BUDGET_SET_BASE;
        if has_target {
            wb.sessions[target_sidx].goal_enabled = true;
            wb.sessions[target_sidx].goal_budget_tokens = budgets[bidx];
            kcode_workbench::save_state(wb);
        }
        return true;
    }
    if act >= ACT_WS_COLLAPSE_BASE && act < ACT_WS_COLLAPSE_BASE + 24 {
        let wi = act - ACT_WS_COLLAPSE_BASE;
        if wi >= 0 && wi < 24 { wb.collapsed_ws[wi] = !wb.collapsed_ws[wi]; }
        return true;
    }
    if act >= ACT_FILE_TAB_SELECT_BASE && act < ACT_FILE_TAB_SELECT_BASE + 8 {
        let _ = kcode_workbench::select_file_tab(wb, act - ACT_FILE_TAB_SELECT_BASE);
        return true;
    }
    if act >= ACT_FILE_TAB_CLOSE_BASE && act < ACT_FILE_TAB_CLOSE_BASE + 8 {
        let _ = kcode_workbench::close_file_tab(wb, act - ACT_FILE_TAB_CLOSE_BASE);
        return true;
    }
    if act >= ACT_ATTACH_REMOVE_BASE && act < ACT_ATTACH_REMOVE_BASE + 8 {
        let _ = kcode_workbench::remove_attachment(wb, act - ACT_ATTACH_REMOVE_BASE);
        return true;
    }
    if act >= ACT_BILLET_EDIT_BASE && act < ACT_BILLET_EDIT_BASE + kcode_model::BILLET_COUNT {
        let role = act - ACT_BILLET_EDIT_BASE;
        kcode_workbench::toggle_popover(wb, kcode_workbench::POP_BILLET_EDIT, role);
        if wb.open_popover == kcode_workbench::POP_BILLET_EDIT { active_field = FLD_BILLET_MODEL; }
        return true;
    }
    if act >= ACT_BILLET_MODAL_HARNESS_BASE && act < ACT_BILLET_MODAL_HARNESS_BASE + 9 {
        let role = wb.popover_target_idx as i32;
        if kcode_model::valid_billet(role) {
            let h = (act - ACT_BILLET_MODAL_HARNESS_BASE - 1) as i32;
            if kcode_model::valid_override(h) {
                wb.billet_overrides[role] = h;
                kcode_workbench::save_state(wb);
            }
        }
        return true;
    }
    if act >= ACT_SESSION_PIN_BASE && act < ACT_SESSION_PIN_BASE + 64 {
        let _ = kcode_workbench::toggle_session_pin(wb, act - ACT_SESSION_PIN_BASE);
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act >= ACT_SESSION_MENU_BASE && act < ACT_SESSION_MENU_BASE + 64 {
        kcode_workbench::toggle_popover(wb, kcode_workbench::POP_SESSION_MENU, act - ACT_SESSION_MENU_BASE);
        return true;
    }
    if act >= ACT_TOOL_TOGGLE_BASE && act < ACT_TOOL_TOGGLE_BASE + 500 {
        let _ = kcode_workbench::toggle_tool_item_expanded(wb, act - ACT_TOOL_TOGGLE_BASE);
        return true;
    }
    if act >= ACT_TOOL_OPEN_FILE_BASE && act < ACT_TOOL_OPEN_FILE_BASE + 500 {
        let idx = act - ACT_TOOL_OPEN_FILE_BASE;
        if idx >= 0 && idx < wb.items.len {
            var rel: u8[..512] = "";
            var ln: i64 = 0;
            let found = kcode_model::extract_repo_path_ref(wb.items[idx].tool_summary[..], rel, ln) ||
                        kcode_model::extract_repo_path_ref(wb.items[idx].tool_input[..], rel, ln);
            if found { let _ = kcode_workbench::open_file_in_tab(wb, rel[..], ln); }
        }
        return true;
    }
    if act >= ACT_COPY_ITEM_BASE && act < ACT_COPY_ITEM_BASE + 500 {
        return true;
    }

    // Mode routing
    if act >= ACT_TAB_BASE && act < ACT_TAB_BASE + kcode_model::TAB_COUNT {
        let tab = kcode_model::clamp_tab((act - ACT_TAB_BASE) as i32);
        if tab == kcode_model::TAB_CHAT {
            wb.settings_open = false;
            wb.active_tab = kcode_model::TAB_CHAT;
            active_field = FLD_CHAT_INPUT;
        } else if tab == kcode_model::TAB_ORCHESTRATION {
            wb.settings_open = true;
            wb.settings_tab = kcode_model::SET_TAB_ORCHESTRATION;
            wb.active_tab = kcode_model::TAB_ORCHESTRATION;
        } else {
            open_inspector_tab(wb, tab, active_field);
        }
        return true;
    }

    if act == ACT_SIDEBAR_COLLAPSE {
        if wb.split_chat_open && wb.inspector_open && !wb.sidebar_collapsed {
            wb.inspector_open = false;
            wb.active_tab = kcode_model::TAB_CHAT;
        } else {
            wb.sidebar_collapsed = !wb.sidebar_collapsed;
        }
        return true;
    }
    if act == ACT_DRAWER_TOGGLE {
        wb.settings_open = false;
        wb.inspector_open = !wb.inspector_open;
        if wb.inspector_open { open_inspector_tab(wb, wb.inspector_tab, active_field); }
        else { wb.active_tab = kcode_model::TAB_CHAT; }
        return true;
    }
    if act == ACT_SETTINGS_TOGGLE {
        wb.settings_open = !wb.settings_open;
        kcode_workbench::close_all_popovers(wb);
        wb.active_tab = if wb.settings_open { kcode_model::TAB_ORCHESTRATION } else { kcode_model::TAB_CHAT };
        return true;
    }
    if act >= ACT_SET_TAB_BASE && act < ACT_SET_TAB_BASE + kcode_model::SET_TAB_COUNT {
        wb.settings_open = true;
        wb.settings_tab = kcode_model::clamp_settings_tab((act - ACT_SET_TAB_BASE) as i32);
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act >= ACT_THREAD_FILTER_BASE && act < ACT_THREAD_FILTER_BASE + kcode_model::THREAD_FILTER_COUNT {
        wb.thread_filter = kcode_model::clamp_thread_filter((act - ACT_THREAD_FILTER_BASE) as i32);
        return true;
    }
    if act == ACT_WS_SWITCHER_TOGGLE {
        wb.show_ws_switcher = !wb.show_ws_switcher;
        if wb.show_ws_switcher { active_field = FLD_WORKSPACE_PATH; }
        return true;
    }
    if act == ACT_SKILL_PICKER_TOGGLE {
        wb.show_skill_picker = !wb.show_skill_picker;
        if wb.show_skill_picker { wb.show_harness_bar = false; wb.open_popover = kcode_workbench::POP_NONE; }
        return true;
    }
    if act == ACT_HARNESS_BAR_TOGGLE {
        wb.show_harness_bar = !wb.show_harness_bar;
        if wb.show_harness_bar { wb.show_skill_picker = false; wb.open_popover = kcode_workbench::POP_NONE; }
        return true;
    }

    if act == ACT_CHAT_SEND {
        kcode_workbench::close_all_popovers(wb);
        let _ = kcode_workbench::send_prompt(wb, wb.chat_input[..], now_ms);
        return true;
    }
    if act == ACT_CHAT_STOP { let _ = kcode_workbench::stop_active_agent(wb); return true; }
    if act == ACT_CHAT_NEW {
        let h = if has_target { wb.sessions[target_sidx].harness } else { kcode_workbench::default_available_harness(wb) };
        let _ = kcode_workbench::new_session(wb, h);
        wb.settings_open = false;
        wb.active_tab = kcode_model::TAB_CHAT;
        kcode_workbench::close_all_popovers(wb);
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act == ACT_CHAT_CLEAR { let _ = kcode_workbench::clear_active_session(wb); return true; }
    if act == ACT_CHAT_FORK { let _ = kcode_workbench::fork_active_session(wb, now_ms); return true; }
    if act == ACT_EFFORT_CYCLE { let _ = kcode_workbench::cycle_session_effort(wb); return true; }
    if act == ACT_GOAL_TOGGLE { let _ = kcode_workbench::toggle_goal_mode(wb); return true; }
    if act == ACT_GOAL_BUDGET_CYCLE { let _ = kcode_workbench::cycle_goal_budget(wb); return true; }
    if act == ACT_RENAME_TOGGLE {
        wb.renaming_session = !wb.renaming_session;
        kcode_workbench::close_all_popovers(wb);
        if wb.renaming_session && has_target {
            kcode_model::copy128(wb.rename_input, wb.sessions[target_sidx].title[..]);
            active_field = FLD_RENAME_TITLE;
        }
        return true;
    }
    if act == ACT_RENAME_COMMIT {
        let _ = kcode_workbench::rename_active_session(wb, wb.rename_input[..]);
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act == ACT_REPROBE_ENV { kcode_workbench::reprobe_environment(wb); return true; }
    if act == ACT_MCP_TRANSPORT_TOGGLE {
        wb.mcp_transport_input = if wb.mcp_transport_input == kcode_model::MCP_STDIO { kcode_model::MCP_HTTP } else { kcode_model::MCP_STDIO };
        return true;
    }
    if act == ACT_MCP_ADD { let _ = kcode_workbench::add_custom_mcp_server(wb); return true; }
    if act == ACT_SPLIT_TOGGLE { wb.settings_open = false; kcode_workbench::close_all_popovers(wb); let _ = kcode_workbench::toggle_split_chat(wb); return true; }
    if act == ACT_SPLIT_NEXT { let _ = kcode_workbench::cycle_secondary_session(wb); return true; }
    if act == ACT_PANE_FOCUS_PRIMARY { kcode_workbench::focus_pane(wb, 0); return true; }
    if act == ACT_PANE_FOCUS_SECONDARY { kcode_workbench::focus_pane(wb, 1); return true; }
    if act == ACT_APPROVAL_ALLOW || act == ACT_APPROVAL_DENY {
        let allow = act == ACT_APPROVAL_ALLOW;
        var resolved = false;
        if has_target { resolved = kcode_workbench::resolve_session_approval(wb, target_sidx, allow, now_ms); }
        if !resolved && kcode_workbench::has_active_session(wb) {
            resolved = kcode_workbench::resolve_session_approval(wb, wb.active_session, allow, now_ms);
        }
        if !resolved && kcode_workbench::has_valid_split(wb) {
            let _ = kcode_workbench::resolve_session_approval(wb, wb.secondary_session, allow, now_ms);
        }
        return true;
    }

    if act == ACT_DEF_ACCESS_CYCLE {
        wb.settings.default_access_mode = kcode_model::next_access_mode(wb.settings.default_access_mode);
        kcode_workbench::save_state(wb);
        return true;
    }
    if act == ACT_DEF_EFFORT_CYCLE {
        wb.settings.default_effort = kcode_model::next_effort_level(wb.settings.default_effort);
        kcode_workbench::save_state(wb);
        return true;
    }
    if act == ACT_DEF_KFIRST_TOGGLE {
        wb.settings.default_k_first = !wb.settings.default_k_first;
        kcode_workbench::save_state(wb);
        return true;
    }
    if act >= ACT_SETTING_TOGGLE_BASE && act < ACT_SETTING_TOGGLE_BASE + 10 {
        let idx = act - ACT_SETTING_TOGGLE_BASE;
        if idx == 0 { wb.settings.send_with_cmd_enter = !wb.settings.send_with_cmd_enter; }
        else if idx == 1 { wb.settings.compact_mode = !wb.settings.compact_mode; }
        else if idx == 2 { wb.settings.escape_stops_run = !wb.settings.escape_stops_run; }
        else if idx == 3 { wb.settings.keep_running_after_quit = !wb.settings.keep_running_after_quit; }
        else if idx == 4 { wb.settings.commit_credit = !wb.settings.commit_credit; }
        else if idx == 5 { wb.settings.desktop_notifications = !wb.settings.desktop_notifications; }
        else if idx == 6 { wb.settings.sound_chimes = !wb.settings.sound_chimes; }
        else if idx == 7 { wb.settings.native_subagents = !wb.settings.native_subagents; }
        else if idx == 8 { wb.settings.code_mode = !wb.settings.code_mode; }
        else if idx == 9 { wb.settings.kcode_mcp_only = !wb.settings.kcode_mcp_only; }
        kcode_workbench::save_state(wb);
        return true;
    }

    if act >= ACT_SLASH_CMD_BASE && act < ACT_SLASH_CMD_BASE + kcode_model::SLASH_CMD_COUNT {
        let cmd = kcode_model::slash_cmd_name((act - ACT_SLASH_CMD_BASE) as i32);
        if cmd == "/dispatch" {
            wb.chat_input.clear();
            wb.chat_input.append("/dispatch B ");
            active_field = FLD_CHAT_INPUT;
            return true;
        }
        wb.chat_input.clear();
        let _ = kcode_workbench::try_execute_slash_command(wb, cmd, now_ms);
        return true;
    }

    if act >= ACT_HARNESS_BASE && act < ACT_HARNESS_BASE + kcode_model::HARNESS_COUNT {
        let h = (act - ACT_HARNESS_BASE) as i32;
        if has_target && !wb.sessions[target_sidx].running {
            wb.sessions[target_sidx].harness = h;
            wb.sessions[target_sidx].external_session_id.clear();
            wb.show_custom_cfg = h == kcode_model::HARNESS_CUSTOM;
            kcode_workbench::save_state(wb);
        }
        return true;
    }
    if act == ACT_ACCESS_CYCLE {
        if has_target {
            wb.sessions[target_sidx].access_mode = kcode_model::next_access_mode(wb.sessions[target_sidx].access_mode);
            kcode_workbench::save_state(wb);
        }
        return true;
    }
    if act == ACT_KFIRST_TOGGLE {
        if has_target {
            wb.sessions[target_sidx].k_first = !wb.sessions[target_sidx].k_first;
            kcode_workbench::save_state(wb);
        }
        return true;
    }
    if act == ACT_CUSTOM_CFG_TOGGLE { wb.show_custom_cfg = !wb.show_custom_cfg; return true; }
    if act == ACT_WS_APPLY {
        if kcode_workbench::add_or_switch_workspace(wb, wb.workspace_input[..]) {
            wb.show_ws_switcher = false;
            kcode_workbench::close_all_popovers(wb);
        }
        return true;
    }
    if act == ACT_ENV_REFRESH {
        let _ = kcode_workbench::refresh_files(wb);
        let _ = kcode_workbench::refresh_git(wb);
        return true;
    }

    if act == ACT_FILE_UP { let _ = kcode_workbench::go_parent_dir(wb); return true; }
    if act == ACT_FILE_REFRESH { let _ = kcode_workbench::refresh_files(wb); return true; }
    if act == ACT_FILE_EDIT_TOGGLE {
        if wb.open_file_path.len > 0 {
            wb.open_file_editing = !wb.open_file_editing;
            if wb.open_file_editing { active_field = FLD_FILE_BODY; }
        }
        return true;
    }
    if act == ACT_FILE_SAVE { let _ = kcode_workbench::save_open_file(wb); return true; }
    if act == ACT_FILE_RELOAD {
        if wb.open_file_path.len > 0 {
            var p: u8[..1024] = wb.open_file_path;
            let _ = kcode_workbench::open_file(wb, p[..]);
        }
        return true;
    }
    if act == ACT_FILE_SEARCH { let _ = kcode_workbench::search_files(wb, wb.file_query[..]); return true; }
    if act == ACT_FILE_SEARCH_CLEAR {
        wb.file_query.clear();
        wb.search_active = false;
        wb.search_hits.clear();
        return true;
    }

    if act == ACT_GIT_REFRESH {
        let _ = kcode_workbench::refresh_git(wb);
        if wb.git_subtab == kcode_model::GIT_TAB_HISTORY { let _ = kcode_workbench::load_git_history(wb, wb.git_query[..]); }
        else if wb.git_subtab == kcode_model::GIT_TAB_BRANCHES { let _ = kcode_workbench::load_git_branches(wb); }
        else if wb.git_subtab == kcode_model::GIT_TAB_PRS { let _ = kcode_workbench::load_gh_prs(wb); }
        else { let _ = kcode_workbench::load_full_git_diff(wb); }
        return true;
    }
    if act == ACT_GIT_SUB_CHANGES { wb.git_subtab = kcode_model::GIT_TAB_CHANGES; let _ = kcode_workbench::refresh_git(wb); return true; }
    if act == ACT_GIT_SUB_HISTORY { let _ = kcode_workbench::load_git_history(wb, wb.git_query[..]); return true; }
    if act == ACT_GIT_SUB_BRANCHES { let _ = kcode_workbench::load_git_branches(wb); return true; }
    if act == ACT_GIT_SUB_PRS { let _ = kcode_workbench::load_gh_prs(wb); return true; }
    if act == ACT_GIT_FULL_DIFF { let _ = kcode_workbench::load_full_git_diff(wb); return true; }
    if act == ACT_GIT_SEARCH { let _ = kcode_workbench::load_git_history(wb, wb.git_query[..]); return true; }
    if act == ACT_WT_CREATE { let _ = kcode_workbench::create_worktree(wb, wb.worktree_branch_input[..]); return true; }

    if act == ACT_TERM_RUN { let _ = kcode_workbench::run_terminal(wb, wb.terminal_input[..]); return true; }
    if act == ACT_TERM_STOP || act == ACT_TERM_CTRL_C { let _ = kcode_workbench::send_pty_ctrl_c(wb); return true; }
    if act == ACT_TERM_RESTART_PTY { let _ = kcode_workbench::restart_pty(wb); return true; }
    if act == ACT_TERM_CLEAR { kcode_workbench::clear_terminal_output(wb); return true; }
    if act == ACT_TERM_QUICK_STATUS { let _ = kcode_workbench::run_terminal(wb, "git status -sb"); return true; }
    if act == ACT_TERM_QUICK_KVER { let _ = kcode_workbench::run_terminal(wb, "k --version"); return true; }
    if act == ACT_TERM_QUICK_LS { let _ = kcode_workbench::run_terminal(wb, "ls -la"); return true; }

    if act == ACT_TC_CHECK { let _ = kcode_workbench::run_toolchain(wb, "check"); return true; }
    if act == ACT_TC_TEST { let _ = kcode_workbench::run_toolchain(wb, "test"); return true; }
    if act == ACT_TC_VERIFY { let _ = kcode_workbench::run_toolchain(wb, "verify"); return true; }
    if act == ACT_TC_BUILD { let _ = kcode_workbench::run_toolchain(wb, "build"); return true; }
    if act == ACT_TC_FORMAT { let _ = kcode_workbench::run_toolchain(wb, "format"); return true; }
    if act == ACT_TC_STOP { let _ = kcode_runtime::stop_stream_proc(wb.toolchain_proc); return true; }

    if act >= ACT_MCP_TOGGLE_BASE && act < ACT_MCP_TOGGLE_BASE + 24 {
        let _ = kcode_workbench::toggle_mcp_server(wb, act - ACT_MCP_TOGGLE_BASE);
        return true;
    }
    if act >= ACT_MCP_REMOVE_BASE && act < ACT_MCP_REMOVE_BASE + 24 {
        let _ = kcode_workbench::remove_mcp_server(wb, act - ACT_MCP_REMOVE_BASE);
        return true;
    }
    if act >= ACT_SESSION_SELECT_BASE && act < ACT_SESSION_SELECT_BASE + 64 {
        let _ = kcode_workbench::select_session(wb, act - ACT_SESSION_SELECT_BASE);
        wb.settings_open = false;
        wb.active_tab = kcode_model::TAB_CHAT;
        kcode_workbench::close_all_popovers(wb);
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act >= ACT_SESSION_DELETE_BASE && act < ACT_SESSION_DELETE_BASE + 64 {
        let _ = kcode_workbench::delete_session(wb, act - ACT_SESSION_DELETE_BASE);
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act >= ACT_SESSION_ARCHIVE_BASE && act < ACT_SESSION_ARCHIVE_BASE + 64 {
        let _ = kcode_workbench::toggle_archive_session(wb, act - ACT_SESSION_ARCHIVE_BASE);
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act >= ACT_WORKSPACE_SELECT_BASE && act < ACT_WORKSPACE_SELECT_BASE + 24 {
        let _ = kcode_workbench::select_workspace(wb, act - ACT_WORKSPACE_SELECT_BASE);
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act >= ACT_WORKSPACE_REMOVE_BASE && act < ACT_WORKSPACE_REMOVE_BASE + 24 {
        let _ = kcode_workbench::remove_workspace(wb, act - ACT_WORKSPACE_REMOVE_BASE);
        return true;
    }
    if act >= ACT_FILE_ENTRY_BASE && act < ACT_FILE_ENTRY_BASE + 100 {
        let idx = act - ACT_FILE_ENTRY_BASE;
        if idx >= 0 && idx < wb.file_entries.len {
            let entry = wb.file_entries[idx];
            if entry.is_dir { let _ = kcode_workbench::open_dir(wb, entry.rel[..]); }
            else { let _ = kcode_workbench::open_file(wb, entry.rel[..]); }
        }
        return true;
    }
    if act >= ACT_SEARCH_HIT_BASE && act < ACT_SEARCH_HIT_BASE + 55 {
        let idx = act - ACT_SEARCH_HIT_BASE;
        if idx >= 0 && idx < wb.search_hits.len {
            let f = wb.search_hits[idx].file;
            let _ = kcode_workbench::open_file_in_tab(wb, f[..], wb.search_hits[idx].line);
        }
        return true;
    }
    if act >= ACT_GIT_CHANGE_BASE && act < ACT_GIT_CHANGE_BASE + 80 {
        let _ = kcode_workbench::select_git_change(wb, act - ACT_GIT_CHANGE_BASE);
        return true;
    }
    if act >= ACT_GIT_STAGE_BASE && act < ACT_GIT_STAGE_BASE + 80 {
        let _ = kcode_workbench::toggle_stage_git_change(wb, act - ACT_GIT_STAGE_BASE);
        return true;
    }
    if act >= ACT_GIT_COMMIT_BASE && act < ACT_GIT_COMMIT_BASE + 60 {
        let _ = kcode_workbench::select_git_commit(wb, act - ACT_GIT_COMMIT_BASE);
        return true;
    }
    if act >= ACT_BILLET_CYCLE_BASE && act < ACT_BILLET_CYCLE_BASE + kcode_model::BILLET_COUNT {
        let _ = kcode_workbench::cycle_billet(wb, (act - ACT_BILLET_CYCLE_BASE) as i32);
        return true;
    }
    if act >= ACT_BILLET_DISPATCH_BASE && act < ACT_BILLET_DISPATCH_BASE + kcode_model::BILLET_COUNT {
        let role = (act - ACT_BILLET_DISPATCH_BASE) as i32;
        wb.settings_open = false;
        wb.active_tab = kcode_model::TAB_CHAT;
        wb.chat_input.clear();
        wb.chat_input.append(str("/dispatch ", kcode_model::billet_code(role), " "));
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act >= ACT_GIT_PR_BASE && act < ACT_GIT_PR_BASE + 20 {
        let _ = kcode_workbench::select_gh_pr(wb, act - ACT_GIT_PR_BASE);
        return true;
    }
    if act >= ACT_SKILL_USE_BASE && act < ACT_SKILL_USE_BASE + kcode_model::SKILL_COUNT {
        let _ = kcode_workbench::apply_skill_to_composer(wb, (act - ACT_SKILL_USE_BASE) as i32, zh);
        kcode_workbench::close_all_popovers(wb);
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act >= ACT_TERM_HIST_BASE && act < ACT_TERM_HIST_BASE + 12 {
        let idx = act - ACT_TERM_HIST_BASE;
        if idx >= 0 && idx < wb.terminal_history.len {
            let cmd = wb.terminal_history[idx].cmd;
            let _ = kcode_workbench::run_terminal(wb, cmd[..]);
        }
        return true;
    }
    if act >= ACT_WT_OPEN_BASE && act < ACT_WT_OPEN_BASE + 16 {
        let _ = kcode_workbench::open_worktree_as_workspace(wb, act - ACT_WT_OPEN_BASE);
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act >= ACT_WT_REMOVE_BASE && act < ACT_WT_REMOVE_BASE + 16 {
        let _ = kcode_workbench::remove_worktree(wb, act - ACT_WT_REMOVE_BASE);
        return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// WeChat-Consistent UI Primitives & Vector Icon Helpers
// ---------------------------------------------------------------------------

const WK_IC_SLOT_BASE:  i64 = 93000000;
const WK_IC_INK:        i64 = 0;
const WK_IC_MUTED:      i64 = 1;
const WK_IC_ACCENT:     i64 = 2;
const WK_IC_WHITE:      i64 = 3;
const WK_IC_DANGER:     i64 = 4;
const WK_IC_GREEN:      i64 = 5;

fn inset_group_bg(p: const theme::Palette&) -> kgpui::Color {
    return if p.dark { theme::hex(0x1e1e22) } else { theme::hex(0xf6f6f7) };
}

fn wk_icon_slot_id(icon_id: i64, tint: i64, serial: i64) -> i64
    requires valid_icon: icon_id >= 901 && icon_id <= 999
    requires valid_tint: tint >= 0 && tint <= 9
    requires valid_serial: serial >= 100 && serial < 500
    ensures in_slot_range: result >= WK_IC_SLOT_BASE && result < WK_IC_SLOT_BASE + 500000
    ensures roundtrip_icon: 900 + (result % 100) == icon_id
    ensures roundtrip_tint: (result / 100) % 10 == tint
{
    return WK_IC_SLOT_BASE + serial * 1000 + tint * 100 + (icon_id - 900);
}

fn wk_icon(ui: kgpui::Elements&, parent: i64, icon_id: i64, tint: i64, serial: i64, sz_pt: f32, dpi: f32)
    requires valid_icon: icon_id >= 901 && icon_id <= 999
    requires valid_tint: tint >= 0 && tint <= 9
    requires valid_serial: serial >= 100 && serial < 500
{
    let sid = wk_icon_slot_id(icon_id, tint, serial);
    let _ = ui.child(parent, kgpui::div(sid).w(dp(sz_pt, dpi)).h(dp(sz_pt, dpi)).flex_none(), "");
}

fn wk_icon_chip(ui: kgpui::Elements&, parent: i64, id: i64, active: bool, action: i64,
                icon_id: i64, serial: i64, label: const u8[:], p: const theme::Palette&, dpi: f32)
    requires valid_icon: icon_id >= 901 && icon_id <= 999
    requires valid_serial: serial >= 100 && serial < 500
{
    let tint = if active { WK_IC_INK } else { WK_IC_MUTED };
    let sid = wk_icon_slot_id(icon_id, tint, serial);
    let box_el = kgpui::div(id)
        .row(dp(5, dpi)).items_center().justify_center()
        .h(dp(26, dpi)).px(dp(7, dpi)).rounded(dp(6, dpi)).flex_none()
        .bg(kgpui::rgba(p.chip, if active { 1.0 } else { 0.0 }))
        .hover(kgpui::rgba(p.hover))
        .on_click(action);
    let _ = ui.container(parent, box_el, "WkIconChip") { b, bp =>
        let _ = b.child(bp, kgpui::div(sid).w(dp(13, dpi)).h(dp(13, dpi)).flex_none(), "");
        let _ = b.child(bp, kgpui::div(sid + 2000000).h(dp(16, dpi)).flex_none()
            .foreground(if active { p.strong } else { p.muted }, dp(11.5, dpi))
            .font_weight(if active { 600 } else { 500 }), label);
    };
}

fn wk_icon_pill(ui: kgpui::Elements&, parent: i64, id: i64, active: bool, action: i64,
                icon_id: i64, serial: i64, label: const u8[:], p: const theme::Palette&, dpi: f32)
    requires valid_icon: icon_id >= 901 && icon_id <= 999
    requires valid_serial: serial >= 100 && serial < 500
{
    let bg = if active { p.primary } else { p.card };
    let fg = if active { p.on_primary } else { p.ink };
    let tint = if active { WK_IC_WHITE } else { WK_IC_MUTED };
    let sid = wk_icon_slot_id(icon_id, tint, serial);
    let box_el = kgpui::div(id)
        .row(dp(5, dpi)).items_center().justify_center()
        .h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(7, dpi)).flex_none()
        .bg(kgpui::rgba(bg)).hover(kgpui::rgba(if active { p.primary_hover } else { p.hover }))
        .outline(kgpui::rgba(if active { p.primary } else { p.line_strong }), dp(1, dpi))
        .on_click(action);
    let _ = ui.container(parent, box_el, "WkIconPill") { b, bp =>
        let _ = b.child(bp, kgpui::div(sid).w(dp(12.5, dpi)).h(dp(12.5, dpi)).flex_none(), "");
        let _ = b.child(bp, kgpui::div(sid + 2000000).h(dp(16, dpi)).flex_none()
            .foreground(fg, dp(11.5, dpi)).font_weight(if active { 600 } else { 500 }), label);
    };
}

fn wk_icon_only(ui: kgpui::Elements&, parent: i64, id: i64, bordered: bool, action: i64,
                icon_id: i64, tint: i64, serial: i64, sz_dp: f32, ic_pt: f32,
                tip: const u8[:], p: const theme::Palette&, dpi: f32)
    requires valid_icon: icon_id >= 901 && icon_id <= 999
    requires valid_tint: tint >= 0 && tint <= 9
    requires valid_serial: serial >= 100 && serial < 500
{
    let btn_bg = if p.dark { p.tray } else { p.card };
    let base = kgpui::div(id).items_center().justify_center()
        .w(dp(sz_dp, dpi)).h(dp(sz_dp, dpi)).rounded(dp(7, dpi)).flex_none()
        .hover(kgpui::rgba(p.hover)).on_click(action);
    let styled = if bordered {
        base.bg(kgpui::rgba(btn_bg)).outline(kgpui::rgba(p.line_strong), dp(1, dpi))
    } else {
        base
    };
    let _ = ui.container(parent, styled, tip) { b, bp =>
        wk_icon(b, bp, icon_id, tint, serial, ic_pt, dpi);
    };
}

fn pill_btn(id: i64, active: bool, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let bg = if active { p.primary } else { p.tray };
    let fg = if active { p.on_primary } else { p.ink };
    return kgpui::div(id)
        .h(dp(26, dpi)).px(dp(10, dpi)).rounded(dp(7, dpi)).flex_none()
        .bg(kgpui::rgba(bg)).hover(kgpui::rgba(if active { p.primary_hover } else { p.hover }))
        .outline(kgpui::rgba(if active { p.primary } else { p.line }), dp(1, dpi))
        .foreground(fg, dp(11.5, dpi)).font_weight(if active { 600 } else { 500 })
        .on_click(action);
}

fn ghost_chip(id: i64, active: bool, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return kgpui::div(id)
        .h(dp(26, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
        .bg(kgpui::rgba(p.chip, if active { 1.0 } else { 0.0 }))
        .hover(kgpui::rgba(p.hover))
        .foreground(if active { p.strong } else { p.muted }, dp(11.5, dpi))
        .font_weight(if active { 600 } else { 500 })
        .on_click(action);
}

fn format_field_text(val: const u8[:], placeholder: const u8[:], focused: bool, preedit: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if val.len > 0 || (focused && preedit.len > 0) {
        if val.len > 0 { out.append(val); }
        if focused && preedit.len > 0 { out.append(preedit); }
        return true;
    }
    out.append(placeholder);
    return false;
}

fn compact_input(id: i64, field_id: i32, active_field: i32, has_val: bool, h_dp: f32,
                 p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let focused = active_field == field_id;
    let border = if focused { p.primary } else { p.line_strong };
    let fill = if p.dark { p.tray } else { p.card };
    return kgpui::div(id)
        .h(dp(h_dp, dpi)).flex_1().px(dp(9, dpi)).rounded(dp(8, dpi))
        .text_left().truncate()
        .bg(kgpui::rgba(fill)).hover(kgpui::rgba(if focused { fill } else { p.hover }))
        .outline(kgpui::rgba(border), dp(if focused { 1.5 } else { 1.0 }, dpi))
        .foreground(if has_val { p.ink } else { p.faint }, dp(12, dpi))
        .on_click(FLD_FIELD_BASE + field_id);
}

fn harness_avatar_code(harness: i32) -> const u8[:] {
    if harness == kcode_model::HARNESS_CLAUDE { return "CL"; }
    if harness == kcode_model::HARNESS_CODEX { return "CX"; }
    if harness == kcode_model::HARNESS_OPENCODE { return "OC"; }
    if harness == kcode_model::HARNESS_CURSOR { return "CU"; }
    if harness == kcode_model::HARNESS_DEVIN { return "DV"; }
    if harness == kcode_model::HARNESS_HERMES { return "HM"; }
    if harness == kcode_model::HARNESS_PI { return "PI"; }
    return "AI";
}

fn session_preview_text(wb: const kcode_workbench::Workbench&, s: const kcode_model::AgentSession&, zh: bool, out: u8[>..]&) {
    out.clear();
    if s.running {
        out.append(str(kcode_model::harness_label(s.harness), theme::tr(zh, " · thinking & editing…", " · 正在思考与执行…")));
        return;
    }
    var i = wb.items.len - 1;
    while i >= 0 {
        let it = wb.items[i];
        if it.session_id[..] == s.id[..] {
            if it.role == kcode_model::ROLE_ASSISTANT || it.role == kcode_model::ROLE_USER || it.role == kcode_model::ROLE_ERROR {
                let t = trim(it.text[..]);
                if t.len > 0 {
                    for b in t[..kcode_model::utf8_prefix(t, 44)] {
                        out.push(if b == '\n' || b == '\r' || b == '\t' { ' ' } else { b });
                    }
                    return;
                }
            } else if it.role == kcode_model::ROLE_TOOL && it.tool_name.len > 0 {
                out.append(str(it.tool_name[..], " · ", it.tool_summary[..kcode_model::utf8_prefix(it.tool_summary[..], 32)]));
                return;
            }
        }
        i -= 1;
    }
    out.append(kcode_model::harness_label(s.harness));
    if s.external_session_id.len > 0 {
        out.append(theme::tr(zh, " · resumable", " · 可续聊"));
    } else {
        out.append(theme::tr(zh, " · ready", " · 点击开始对话"));
    }
}

fn render_toggle_row(parent: kgpui::Elements&, pid: i64, base_id: i64, title: const u8[:],
                     desc: const u8[:], on: bool, action: i64, p: const theme::Palette&, dpi: f32) {
    let _ = parent.container(pid, kgpui::div(base_id).row(dp(10, dpi)).items_center().w_full().min_h(dp(44, dpi)).flex_none()
        .px(dp(14, dpi)).py(dp(9, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p)))
        .hover(kgpui::rgba(p.hover)).outline(kgpui::rgba(p.line), dp(1, dpi))
        .on_click(action), "SettingSwitchRow") { r, rp =>
        let _ = r.container(rp, kgpui::div(base_id + 1).column(dp(2, dpi)).flex_1(), "SwMeta") { m, mp =>
            let _ = m.child(mp, kgpui::div(base_id + 2).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(600), title);
            if desc.len > 0 {
                let _ = m.child(mp, kgpui::div(base_id + 3).w_full().text_left().whitespace_normal().foreground(p.muted, dp(11, dpi)), desc);
            }
        };
        let _ = r.container(rp, kgpui::div(base_id + 4).relative().w(dp(38, dpi)).h(dp(22, dpi)).rounded_full().flex_none()
            .bg(kgpui::rgba(if on { p.primary } else { p.line_strong })), "SwTrack") { t, tp =>
            let knob = kgpui::div(base_id + 5).absolute().top(dp(2, dpi)).w(dp(18, dpi)).h(dp(18, dpi)).rounded_full()
                .bg(kgpui::rgba(if on { p.on_primary } else { theme::hex(0xffffff) }));
            let _ = t.child(tp, if on { knob.right(dp(2, dpi)) } else { knob.left(dp(2, dpi)) }, "");
        };
    };
}

fn ansi_fg_color(fg: i32, bold: bool, dim: bool) -> kgpui::Color {
    if fg == 0 { return theme::hex(0x4b5563); }
    if fg == 1 { return theme::hex(0xf87171); }
    if fg == 2 { return theme::hex(0x4ade80); }
    if fg == 3 { return theme::hex(0xfbbf24); }
    if fg == 4 { return theme::hex(0x60a5fa); }
    if fg == 5 { return theme::hex(0xc084fc); }
    if fg == 6 { return theme::hex(0x22d3ee); }
    if fg == 7 { return theme::hex(0xe5e7eb); }
    if fg == 8 { return theme::hex(0x6b7280); }
    if fg == 9 { return theme::hex(0xfca5a5); }
    if fg == 10 { return theme::hex(0x86efac); }
    if fg == 11 { return theme::hex(0xfde047); }
    if fg == 12 { return theme::hex(0x93c5fd); }
    if fg == 13 { return theme::hex(0xd8b4fe); }
    if fg == 14 { return theme::hex(0x67e8f9); }
    if fg == 15 { return theme::hex(0xffffff); }
    if dim { return theme::hex(0x9ca3af); }
    if bold { return theme::hex(0xffffff); }
    return theme::hex(0xe5e7eb);
}

fn render_highlighted_code_lines(parent: kgpui::Elements&, pid: i64, base_id: i64, body: const u8[:],
                                 lang_upper: const u8[:], max_lines: i64, show_ln: bool,
                                 anchor_line: i64, p: const theme::Palette&, dpi: f32) {
    let syn_lang = syntax::lang_id(lang_upper);
    var syn_state = syntax::LexState { .. };
    var syn_spans: kgpui::TextHighlight[>..] = [];
    var pos: i64 = 0;
    var ln:  i64 = 0;
    while pos <= body.len && ln < max_lines {
        var end = pos;
        while end < body.len && body[end] != '\n' { end += 1; }
        var disp: u8[>..] = [];
        var lead = true;
        for k in pos..end {
            let b = body[k];
            if b == '\r' { continue; }
            if lead && b == ' ' { disp.push(0xc2); disp.push(0xa0); }
            else if lead && b == '\t' {
                for _ in 4 { disp.push(0xc2); disp.push(0xa0); }
            } else {
                lead = false;
                disp.push(b);
            }
        }
        if disp.len == 0 { disp.push(0xc2); disp.push(0xa0); }
        syntax::highlight_line(disp[..], syn_lang, p.dark, syn_state, syn_spans);
        let is_anchor = anchor_line > 0 && (ln + 1) == anchor_line;
        if show_ln {
            let row_bg = if is_anchor { if p.dark { theme::hex(0x2b2d36) } else { theme::hex(0xebedf2) } } else { theme::code_bg(p.dark) };
            let _ = parent.container(pid, kgpui::div(base_id + ln * 3).row(dp(8, dpi)).w_full().min_h(dp(17, dpi)).flex_none()
                .rounded(dp(3, dpi)).bg(kgpui::rgba(row_bg, if is_anchor { 1.0 } else { 0.0 })), "CodeRow") { row, rp =>
                let _ = row.child(rp, kgpui::div(base_id + ln * 3 + 1).w(dp(32, dpi)).flex_none().text_right()
                    .foreground(if is_anchor { p.strong } else { p.faint }, dp(10.5, dpi)).font_mono()
                    .font_weight(if is_anchor { 700 } else { 400 }), str(ln + 1));
                let cel = row.child(rp, kgpui::div(base_id + ln * 3 + 2).flex_1().text_left().whitespace_normal()
                    .foreground(theme::code_ink(p.dark), dp(11.5, dpi)).font_mono(), disp[..]);
                if syn_spans.len > 0 && kgpui::valid_highlights(disp[..], syn_spans[..]) {
                    let _ = row.styled_text(cel, syn_spans[..]);
                }
            };
        } else {
            let cel = parent.child(pid, kgpui::div(base_id + ln).w_full().min_h(dp(17, dpi)).flex_none()
                .text_left().whitespace_normal().foreground(theme::code_ink(p.dark), dp(12, dpi)).font_mono(), disp[..]);
            if syn_spans.len > 0 && kgpui::valid_highlights(disp[..], syn_spans[..]) {
                let _ = parent.styled_text(cel, syn_spans[..]);
            }
        }
        ln += 1;
        if end >= body.len { break; }
        pos = end + 1;
    }
}

fn render_markdown_body(parent: kgpui::Elements&, pid: i64, pane_off: i64, item_idx: i64, text: const u8[:],
                        p: const theme::Palette&, dpi: f32) {
    var pos: i64 = 0;
    var seg: i64 = 0;
    while pos < text.len && seg < 16 {
        let fence = find(text[pos..], "```");
        if fence < 0 {
            let tail = trim(text[pos..]);
            if tail.len > 0 {
                let _ = parent.child(pid, kgpui::div(19200000 + pane_off + item_idx * 40 + seg).w_full().flex_none()
                    .text_left().whitespace_normal().foreground(p.ink, dp(13.5, dpi)), tail);
            }
            break;
        }
        let fstart = pos + fence;
        if fstart > pos {
            let prose = trim(text[pos..fstart]);
            if prose.len > 0 {
                let _ = parent.child(pid, kgpui::div(19200000 + pane_off + item_idx * 40 + seg).w_full().flex_none()
                    .text_left().whitespace_normal().foreground(p.ink, dp(13.5, dpi)), prose);
                seg += 1;
            }
        }
        var lang_s = fstart + 3;
        var lang_e = lang_s;
        while lang_e < text.len && text[lang_e] != '\n' && text[lang_e] != '\r' && lang_e - lang_s < 16 { lang_e += 1; }
        var lang_up: u8[>..] = [];
        for b in trim(text[lang_s..lang_e]) {
            if b >= 'a' && b <= 'z' { lang_up.push(b - 32); } else { lang_up.push(b); }
        }
        if lang_up.len == 0 { lang_up.append("CODE"); }
        var code_s = lang_e;
        if code_s < text.len && text[code_s] == '\r' { code_s += 1; }
        if code_s < text.len && text[code_s] == '\n' { code_s += 1; }
        let close_rel = find(text[code_s..], "```");
        let code_e = if close_rel >= 0 { code_s + close_rel } else { text.len };
        let code_body = text[code_s..code_e];
        let blk_id = 19250000 + pane_off + item_idx * 100 + seg * 5;
        let _ = parent.container(pid, kgpui::div(blk_id).column(0).w_full().flex_none().rounded(dp(8, dpi)).overflow_hidden()
            .bg(kgpui::rgba(theme::code_bg(p.dark))).outline(kgpui::rgba(p.line_strong), dp(1, dpi)), "MdCode") { cb, cbp =>
            let _ = cb.child(cbp, kgpui::div(blk_id + 1).w_full().h(dp(24, dpi)).px(dp(10, dpi)).flex_none()
                .text_left().bg(kgpui::rgba(if p.dark { theme::hex(0x1b1c22) } else { theme::hex(0xededf1) }))
                .foreground(p.muted, dp(10.5, dpi)).font_weight(600).font_mono(), lang_up[..]);
            let _ = cb.container(cbp, kgpui::div(blk_id + 2).column(dp(2, dpi)).w_full().padding(dp(10, dpi), dp(8, dpi)), "MdCodeLines") { cl, clp =>
                render_highlighted_code_lines(cl, clp, 19300000 + pane_off + item_idx * 300 + seg * 40, code_body, lang_up[..], 36, false, 0, p, dpi);
            };
        };
        seg += 1;
        if close_rel < 0 { break; }
        pos = code_e + 3;
        while pos < text.len && (text[pos] == '\r' || text[pos] == '\n') { pos += 1; }
    }
}

// ---------------------------------------------------------------------------
// Rust KCode-Aligned Left Sidebar (`ds/sidebar.luau` + `ds/session_row.luau`)
// ---------------------------------------------------------------------------

fn matches_sidebar_thread(wb: const kcode_workbench::Workbench&, s: const kcode_model::AgentSession&,
                          tq: const u8[:]) -> bool {
    if wb.thread_filter == kcode_model::THREAD_FILTER_ARCHIVED {
        if !s.archived { return false; }
    } else if wb.thread_filter == kcode_model::THREAD_FILTER_ACTIVE {
        if s.archived || (!s.running && !s.has_approval && s.queued_count == 0) { return false; }
    } else {
        if s.archived { return false; }
    }
    if tq.len > 0 && find(s.title[..], tq) < 0 && find(kcode_model::harness_label(s.harness), tq) < 0 { return false; }
    return true;
}

fn render_kcode_thread_row(sl: kgpui::Elements&, slp: i64, i: i64, slot_n: i64,
                           wb: const kcode_workbench::Workbench&, s: const kcode_model::AgentSession&,
                           is_pri: bool, is_sec: bool, split_ok: bool, indented: bool, compact: bool,
                           zh: bool, p: const theme::Palette&, dpi: f32) {
    let highlighted = is_pri || is_sec;
    let row_h: f32 = if compact { 30.0 } else { 44.0 };
    let row_id = 19110000 + i * 10;
    let row_bg = if highlighted { p.chip } else { p.sidebar };
    let pad_l: f32 = if indented { 18.0 } else { 8.0 };

    let _ = sl.container(slp, kgpui::div(row_id).relative().row(dp(7, dpi)).items_center().w_full().h(dp(row_h, dpi)).flex_none()
        .pl(dp(pad_l, dpi)).pr(dp(6, dpi)).rounded(dp(8, dpi))
        .bg(kgpui::rgba(row_bg, if highlighted { 1.0 } else { 0.0 }))
        .hover(kgpui::rgba(if highlighted { row_bg } else { p.hover }))
        .on_click(ACT_SESSION_SELECT_BASE + i), "SessRow") { sr, srp =>

        // Subtle tree trunk line under project groups (matching Rust KCode ds/session_row.luau)
        if indented {
            let _ = sr.child(srp, kgpui::div(row_id + 1).absolute().left(dp(9, dpi)).top(0)
                .w(dp(1, dpi)).h_full().bg(kgpui::rgba(p.line)), "");
        }

        // Minimal 6dp semantic status dot (no heavy IM contact avatar)
        let dot_col = if s.has_approval { p.danger }
            else if s.running { p.amber_ink }
            else if s.external_session_id.len > 0 { p.green_ink }
            else if highlighted { p.strong }
            else { p.faint };
        let _ = sr.child(srp, kgpui::div(row_id + 3).w(dp(6, dpi)).h(dp(6, dpi)).rounded_full().flex_none()
            .bg(kgpui::rgba(dot_col)), "");

        // Single-line compact (30dp) or quiet 2-line expanded (44dp) title block
        if compact {
            let _ = sr.child(srp, kgpui::div(row_id + 6).flex_1().h(dp(18, dpi)).text_left().truncate()
                .foreground(if highlighted { p.strong } else { p.ink }, dp(12.5, dpi))
                .font_weight(if highlighted { 500 } else { 400 }), s.title[..]);
        } else {
            var prev_txt: u8[>..] = [];
            session_preview_text(wb, s, zh, prev_txt);
            let _ = sr.container(srp, kgpui::div(row_id + 4).column(dp(1, dpi)).flex_1().overflow_hidden(), "SessMeta") { sm, smp =>
                let _ = sm.child(smp, kgpui::div(row_id + 6).w_full().h(dp(17, dpi)).text_left().truncate()
                    .foreground(if highlighted { p.strong } else { p.ink }, dp(12.5, dpi))
                    .font_weight(if highlighted { 500 } else { 400 }), s.title[..]);
                let _ = sm.child(smp, kgpui::div(row_id + 8).w_full().h(dp(14, dpi)).text_left().truncate()
                    .foreground(if s.running { p.amber_ink } else { p.faint }, dp(10.5, dpi)), prev_txt[..]);
            };
        }

        // Right trailing standing badge (approval / split L-R / live / token hint)
        if s.has_approval {
            let _ = sr.child(srp, kgpui::div(row_id + 7).px(dp(5, dpi)).h(dp(15, dpi)).rounded(dp(4, dpi)).flex_none()
                .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(9.5, dpi)).font_weight(700), "!");
        } else if split_ok && (is_pri || is_sec) {
            let _ = sr.child(srp, kgpui::div(row_id + 7).px(dp(5, dpi)).h(dp(15, dpi)).rounded(dp(4, dpi)).flex_none()
                .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                .foreground(p.strong, dp(9.5, dpi)).font_weight(700), if is_pri { "L" } else { "R" });
        } else if s.running {
            let _ = sr.child(srp, kgpui::div(row_id + 7).flex_none().foreground(p.amber_ink, dp(10, dpi)),
                theme::tr(zh, "live", "运行中"));
        } else if s.input_tokens + s.output_tokens >= 1000 {
            let _ = sr.child(srp, kgpui::div(row_id + 7).flex_none().foreground(p.faint, dp(10, dpi)).font_mono(),
                str((s.input_tokens + s.output_tokens) / 1000, "k"));
        }

        if slot_n >= 0 && slot_n < 44 {
            wk_icon_only(sr, srp, row_id + 9, false, ACT_SESSION_MENU_BASE + i,
                936, WK_IC_MUTED, 250 + slot_n, 20.0, 12.0,
                theme::tr(zh, "Thread actions", "对话操作"), p, dpi);
        }
    };
}

fn render_left_rail(root: kgpui::Elements&, rp: i64, wb: const kcode_workbench::Workbench&,
                    active_field: i32, preedit: const u8[:], sidebar_w: f32, split_hot: bool,
                    zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = root.container(rp, kgpui::div(19001).relative().column(0).w(dp(sidebar_w, dpi)).h_full().flex_none()
        .bg(kgpui::rgba(p.sidebar)).overflow_hidden(), "KCodeSidebar") { sb, sbp =>

        // 1. Rust KCode Top Action Stack (px=8dp, pt=10dp, SLOT=30dp rows: New chat / Search / Pull requests)
        let _ = sb.container(sbp, kgpui::div(19002).column(dp(2, dpi)).w_full().flex_none()
            .px(dp(8, dpi)).pt(dp(10, dpi)).pb(dp(6, dpi)), "KCodeSideTop") { st, stp =>

            // Row 1: "+ 新建对话  ⌘N" + quiet right collapse toggle
            let _ = st.container(stp, kgpui::div(190021).row(dp(2, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "NewChatRow") { nr, nrp =>
                let _ = nr.container(nrp, kgpui::div(19017).row(dp(8, dpi)).items_center().flex_1().h(dp(30, dpi))
                    .px(dp(8, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover))
                    .on_click(ACT_CHAT_NEW), theme::tr(zh, "New chat", "新建对话")) { nb, nbp =>
                    wk_icon(nb, nbp, 922, WK_IC_INK, 101, 14.0, dpi);
                    let _ = nb.child(nbp, kgpui::div(190171).flex_1().text_left().truncate()
                        .foreground(p.strong, dp(12.5, dpi)).font_weight(500), theme::tr(zh, "New chat", "新建对话"));
                    let _ = nb.child(nbp, kgpui::div(190172).flex_none().foreground(p.faint, dp(10.5, dpi)), "⌘N");
                };
                wk_icon_only(nr, nrp, 19016, false, ACT_SIDEBAR_COLLAPSE, 941, WK_IC_MUTED, 102, 28.0, 14.0,
                    theme::tr(zh, "Collapse sidebar", "收起侧栏"), p, dpi);
            };

            // Row 2: "🔍 搜索  ⌘K" (toggles inline search input 19015 on demand)
            let search_shown = wb.sidebar_search_open || wb.thread_query.len > 0 || active_field == FLD_THREAD_SEARCH;
            let _ = st.container(stp, kgpui::div(190152).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none()
                .px(dp(8, dpi)).rounded(dp(8, dpi))
                .bg(kgpui::rgba(p.chip, if search_shown { 0.8 } else { 0.0 }))
                .hover(kgpui::rgba(p.hover)).on_click(ACT_SIDEBAR_SEARCH_TOGGLE), theme::tr(zh, "Search", "搜索")) { sr, srp =>
                wk_icon(sr, srp, 916, if search_shown { WK_IC_INK } else { WK_IC_MUTED }, 103, 13.5, dpi);
                let _ = sr.child(srp, kgpui::div(190153).flex_1().text_left().truncate()
                    .foreground(if search_shown { p.strong } else { p.ink }, dp(12.5, dpi)), theme::tr(zh, "Search", "搜索"));
                let _ = sr.child(srp, kgpui::div(190154).flex_none().foreground(p.faint, dp(10.5, dpi)), "⌘K");
            };

            if search_shown {
                let _ = st.container(stp, kgpui::div(190158).row(dp(4, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none()
                    .px(dp(4, dpi)), "InlineSearchWrap") { isw, iswp =>
                    var sdisp: u8[>..] = [];
                    let shas = format_field_text(wb.thread_query[..], theme::tr(zh, "Filter threads…", "筛选对话…"), active_field == FLD_THREAD_SEARCH, preedit, sdisp);
                    let _ = isw.child(iswp, compact_input(19015, FLD_THREAD_SEARCH, active_field, shas, 26.0, p, dpi), sdisp[..]);
                };
            }

            // Row 3: "⑂ 拉取请求" (direct Git / PR inspector)
            let _ = st.container(stp, kgpui::div(190151).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none()
                .px(dp(8, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover))
                .on_click(ACT_OPEN_PRS_QUICK), theme::tr(zh, "Pull requests", "拉取请求")) { prb, prbp =>
                wk_icon(prb, prbp, 943, WK_IC_MUTED, 104, 13.5, dpi);
                let _ = prb.child(prbp, kgpui::div(190156).flex_1().text_left().truncate()
                    .foreground(p.ink, dp(12.5, dpi)), theme::tr(zh, "Pull requests", "拉取请求"));
            };
        };

        let _ = sb.child(sbp, kgpui::div(19014).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(p.line)), "");

        // 2. Scrollable Pinned + Project Tree / Sessions List (matching Rust KCode ds/sidebar.luau)
        let split_ok = kcode_workbench::has_valid_split(wb);
        let tq = trim(wb.thread_query[..]);
        let _ = sb.container(sbp, kgpui::div(SCROLL_SESSIONS).column(dp(2, dpi)).flex_1().w_full()
            .px(dp(8, dpi)).py(dp(6, dpi)).track_scroll().overflow_hidden(), "SessList") { sl, slp =>
            var shown_rows: i64 = 0;

            // Pinned section (only rendered when at least one pinned session matches)
            var pin_count: i64 = 0;
            for i in wb.sessions.len {
                if wb.sessions[i].pinned && matches_sidebar_thread(wb, wb.sessions[i], tq) { pin_count += 1; }
            }
            if pin_count > 0 {
                let _ = sl.child(slp, kgpui::div(190160).w_full().h(dp(22, dpi)).flex_none().px(dp(8, dpi)).text_left()
                    .foreground(p.faint, dp(11, dpi)).font_weight(500), theme::tr(zh, "Pinned", "置顶"));
                for i in wb.sessions.len {
                    let s = wb.sessions[i];
                    if !s.pinned || !matches_sidebar_thread(wb, s, tq) { continue; }
                    let is_pri = i == wb.active_session && !wb.settings_open;
                    let is_sec = split_ok && i == wb.secondary_session && !wb.settings_open;
                    render_kcode_thread_row(sl, slp, i, shown_rows, wb, s, is_pri, is_sec, split_ok, false, wb.settings.compact_mode, zh, p, dpi);
                    shown_rows += 1;
                }
            }

            // Section Header: "项目" / "Projects" (or "对话" / "Sessions" in flat mode) + folder picker & path toggle
            let sec_lbl = if wb.thread_filter == kcode_model::THREAD_FILTER_ARCHIVED { theme::tr(zh, "Archived", "已归档") }
                else if wb.thread_filter == kcode_model::THREAD_FILTER_ACTIVE { theme::tr(zh, "Running", "运行中") }
                else if wb.sidebar_grouped { theme::tr(zh, "Projects", "项目") }
                else { theme::tr(zh, "Sessions", "对话") };
            let _ = sl.container(slp, kgpui::div(19005).row(dp(2, dpi)).items_center().w_full().h(dp(24, dpi)).flex_none()
                .pl(dp(8, dpi)).pr(dp(2, dpi)), "ProjSecHead") { sh, shp =>
                let _ = sh.child(shp, kgpui::div(19006).flex_1().text_left().truncate()
                    .foreground(p.faint, dp(11, dpi)).font_weight(500), sec_lbl);
                wk_icon_only(sh, shp, 190075, false, ACT_WS_PICK_FOLDER, 963, WK_IC_MUTED, 107, 22.0, 11.5,
                    theme::tr(zh, "Open project folder…", "选择项目文件夹…"), p, dpi);
                wk_icon_only(sh, shp, 190076, false, ACT_WS_SWITCHER_TOGGLE, 922, WK_IC_MUTED, 108, 22.0, 11.5,
                    theme::tr(zh, "Add project path", "输入项目路径"), p, dpi);
            };

            if wb.show_ws_switcher {
                let _ = sl.container(slp, kgpui::div(19008).row(dp(4, dpi)).items_center().w_full().h(dp(34, dpi)).flex_none()
                    .px(dp(2, dpi)).pb(dp(4, dpi)), "WsSwitch") { sw, swp =>
                    var wdisp: u8[>..] = [];
                    let whas = format_field_text(wb.workspace_input[..], theme::tr(zh, "/path/to/repo", "输入项目路径"), active_field == FLD_WORKSPACE_PATH, preedit, wdisp);
                    let _ = sw.child(swp, compact_input(19009, FLD_WORKSPACE_PATH, active_field, whas, 26.0, p, dpi), wdisp[..]);
                    let _ = sw.child(swp, pill_btn(19011, true, ACT_WS_APPLY, p, dpi).h(dp(26, dpi)), theme::tr(zh, "Open", "打开"));
                };
            }

            if wb.sidebar_grouped {
                for wi in wb.workspaces.len {
                    if wi >= 24 { break; }
                    let ws = wb.workspaces[wi];
                    let is_act_ws = wi == wb.active_workspace;
                    let collapsed = wb.collapsed_ws[wi];
                    var ws_cnt: i64 = 0;
                    for i in wb.sessions.len {
                        let s = wb.sessions[i];
                        if s.workspace_id[..] == ws.id[..] && !s.pinned && matches_sidebar_thread(wb, s, tq) { ws_cnt += 1; }
                    }
                    // Project group header row (30dp, 18x18 rounded tile + name + monochrome branch pill)
                    let pid = 191000 + wi * 10;
                    let _ = sl.container(slp, kgpui::div(pid).row(dp(7, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none()
                        .px(dp(6, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(p.hover))
                        .on_click(ACT_WS_COLLAPSE_BASE + wi), "ProjGroupHead") { pg, pgp =>
                        let _ = pg.container(pgp, kgpui::div(pid + 1).items_center().justify_center()
                            .w(dp(18, dpi)).h(dp(18, dpi)).rounded(dp(5, dpi)).flex_none()
                            .bg(kgpui::rgba(if is_act_ws { p.chip } else { p.tray }))
                            .outline(kgpui::rgba(p.line), dp(1, dpi)), "ProjTile") { pt, ptp =>
                            wk_icon(pt, ptp, 947, if is_act_ws { WK_IC_INK } else { WK_IC_MUTED }, 310 + wi, 11.0, dpi);
                        };
                        let _ = pg.child(pgp, kgpui::div(pid + 2).flex_1().text_left().truncate()
                            .foreground(if is_act_ws { p.strong } else { p.ink }, dp(12.5, dpi)).font_weight(500), ws.name[..]);
                        if ws.is_git && ws.branch.len > 0 {
                            var br_txt: u8[>..] = [];
                            br_txt.append(ws.branch[..]);
                            if ws.dirty_count > 0 { br_txt.append(str(" · ", ws.dirty_count, "Δ")); }
                            let _ = pg.child(pgp, kgpui::div(pid + 3).px(dp(5, dpi)).h(dp(17, dpi)).rounded(dp(5, dpi)).flex_none()
                                .bg(kgpui::rgba(p.tray)).foreground(p.faint, dp(10, dpi)).font_mono(), br_txt[..]);
                        }
                        if collapsed && ws_cnt > 0 {
                            let _ = pg.child(pgp, kgpui::div(pid + 4).flex_none().foreground(p.faint, dp(10.5, dpi)), str(ws_cnt));
                        }
                    };
                    if !collapsed {
                        for i in wb.sessions.len {
                            let s = wb.sessions[i];
                            if s.workspace_id[..] != ws.id[..] || s.pinned || !matches_sidebar_thread(wb, s, tq) { continue; }
                            let is_pri = i == wb.active_session && !wb.settings_open;
                            let is_sec = split_ok && i == wb.secondary_session && !wb.settings_open;
                            render_kcode_thread_row(sl, slp, i, shown_rows, wb, s, is_pri, is_sec, split_ok, true, wb.settings.compact_mode, zh, p, dpi);
                            shown_rows += 1;
                        }
                    }
                }
            } else {
                for i in wb.sessions.len {
                    let s = wb.sessions[i];
                    if s.pinned || !matches_sidebar_thread(wb, s, tq) { continue; }
                    let is_pri = i == wb.active_session && !wb.settings_open;
                    let is_sec = split_ok && i == wb.secondary_session && !wb.settings_open;
                    render_kcode_thread_row(sl, slp, i, shown_rows, wb, s, is_pri, is_sec, split_ok, false, wb.settings.compact_mode, zh, p, dpi);
                    shown_rows += 1;
                }
            }

            if shown_rows == 0 {
                let _ = sl.child(slp, kgpui::div(190180).w_full().h(dp(40, dpi)).px(dp(8, dpi)).text_left().foreground(p.faint, dp(11.5, dpi)),
                    theme::tr(zh, "No matching threads", "暂无匹配的对话"));
            }
        };

        // 3. Inline Popovers: Thread Actions & Sidebar View Options (`ds.sidebar.view`)
        if wb.open_popover == kcode_workbench::POP_SESSION_MENU && wb.popover_target_idx >= 0 && wb.popover_target_idx < wb.sessions.len {
            let ti = wb.popover_target_idx;
            let ts = wb.sessions[ti];
            let _ = sb.container(sbp, kgpui::div(190270).column(dp(4, dpi)).w_full().flex_none()
                .padding(dp(8, dpi), dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p)))
                .outline(kgpui::rgba(p.line_strong), dp(1, dpi)), "SessMenuPop") { sm, smp =>
                let _ = sm.container(smp, kgpui::div(190271).row(dp(4, dpi)).items_center().w_full().h(dp(20, dpi)), "SmHead") { sh, shp =>
                    let _ = sh.child(shp, kgpui::div(190272).flex_1().text_left().truncate().foreground(p.strong, dp(11, dpi)).font_weight(600), ts.title[..]);
                    wk_icon_only(sh, shp, 190273, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 201, 20.0, 11.0, "Close", p, dpi);
                };
                let _ = sm.container(smp, kgpui::div(190274).row(dp(4, dpi)).w_full().h(dp(26, dpi)), "SmActs") { sa, sap =>
                    let _ = sa.child(sap, pill_btn(190275, ts.pinned, ACT_SESSION_PIN_BASE + ti, p, dpi).flex_1(),
                        if ts.pinned { theme::tr(zh, "Unpin", "取消置顶") } else { theme::tr(zh, "Pin", "置顶") });
                    let _ = sa.child(sap, pill_btn(190276, false, ACT_SESSION_ARCHIVE_BASE + ti, p, dpi).flex_1(),
                        if ts.archived { theme::tr(zh, "Restore", "恢复") } else { theme::tr(zh, "Archive", "归档") });
                    let _ = sa.child(sap, kgpui::div(190277).h(dp(26, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                        .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(11, dpi)).font_weight(600)
                        .on_click(ACT_SESSION_DELETE_BASE + ti), theme::tr(zh, "Del", "删"));
                };
            };
        }

        if wb.open_popover == kcode_workbench::POP_SIDEBAR_OPTS {
            let _ = sb.container(sbp, kgpui::div(190280).column(dp(6, dpi)).w_full().flex_none()
                .padding(dp(8, dpi), dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p)))
                .outline(kgpui::rgba(p.line_strong), dp(1, dpi)), "SideOptsPop") { so, sop =>
                let _ = so.container(sop, kgpui::div(190281).row(dp(4, dpi)).items_center().w_full().h(dp(20, dpi)), "SoHead") { sh, shp =>
                    let _ = sh.child(shp, kgpui::div(190282).flex_1().text_left().foreground(p.strong, dp(11, dpi)).font_weight(600),
                        theme::tr(zh, "View options", "显示选项"));
                    wk_icon_only(sh, shp, 190283, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 340, 20.0, 11.0, "Close", p, dpi);
                };
                let _ = so.container(sop, kgpui::div(190284).row(dp(4, dpi)).w_full().h(dp(26, dpi)), "SoTogs") { stg, stgp =>
                    let _ = stg.child(stgp, pill_btn(190285, wb.sidebar_grouped, ACT_SIDEBAR_GROUPED_TOGGLE, p, dpi).flex_1(),
                        theme::tr(zh, "By project", "按项目分组"));
                    let _ = stg.child(stgp, pill_btn(190286, wb.settings.compact_mode, ACT_SETTING_TOGGLE_BASE + 1, p, dpi).flex_1(),
                        theme::tr(zh, "Compact", "紧凑行高"));
                };
                let _ = so.container(sop, kgpui::div(190287).row(dp(4, dpi)).w_full().h(dp(26, dpi)), "SoFilts") { sfl, sflp =>
                    let flbls = [theme::tr(zh, "All", "全部"), theme::tr(zh, "Running", "运行中"), theme::tr(zh, "Archived", "已归档")];
                    for fi in 3 {
                        let _ = sfl.child(sflp, pill_btn(190288 + fi, wb.thread_filter == (fi as i32), ACT_THREAD_FILTER_BASE + fi, p, dpi).flex_1(), flbls[fi]);
                    }
                };
            };
        }

        // 4. Rust KCode Quiet Footer (`● 本地引擎` + View Options Sliders + Settings Gear)
        let _ = sb.child(sbp, kgpui::div(190030).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
        let _ = sb.container(sbp, kgpui::div(19003).row(dp(6, dpi)).items_center().w_full().h(dp(38, dpi)).flex_none().px(dp(10, dpi)), "RailFoot") { rf, rfp =>
            let live_cnt = kcode_workbench::running_agent_count(wb);
            let dot_c = if wb.status_is_error { p.danger } else if live_cnt > 0 { p.amber_ink } else { p.green_ink };
            let _ = rf.child(rfp, kgpui::div(19004).w(dp(7, dpi)).h(dp(7, dpi)).rounded_full().flex_none().bg(kgpui::rgba(dot_c)), "");
            let foot: u8[>..] = if live_cnt > 0 {
                str(live_cnt, "/", kcode_model::MAX_CONCURRENT_AGENTS, " ", theme::tr(zh, "live", "运行中"))
            } else if wb.status_banner.len > 0 {
                wb.status_banner[..]
            } else {
                theme::tr(zh, "Local engine", "本地引擎")
            };
            let _ = rf.child(rfp, kgpui::div(19018).flex_1().h(dp(18, dpi)).text_left().truncate()
                .foreground(if wb.status_is_error { p.danger } else { p.muted }, dp(11, dpi)), foot[..]);
            wk_icon_only(rf, rfp, 190155, false, ACT_POP_SIDEBAR_OPTS, 966,
                if wb.open_popover == kcode_workbench::POP_SIDEBAR_OPTS { WK_IC_INK } else { WK_IC_MUTED },
                105, 26.0, 13.0, theme::tr(zh, "View options", "显示选项"), p, dpi);
            wk_icon_only(rf, rfp, 19124, false, ACT_SETTINGS_TOGGLE, 946,
                if wb.settings_open { WK_IC_INK } else { WK_IC_MUTED },
                106, 26.0, 13.5, theme::tr(zh, "Settings", "设置"), p, dpi);
        };

        // Native draggable right-edge splitter (`19019`, handled by main.k)
        let _ = sb.child(sbp, kgpui::div(19019).absolute().right(0).top(0)
            .w(dp(if split_hot { 2 } else { 1 }, dpi)).h_full()
            .bg(kgpui::rgba(if split_hot { p.primary } else { p.line })), "");
    };
}

// ---------------------------------------------------------------------------
// Semantic Two-Line Popover Cards (Anchored Cleanly Above WeChat Composer)
// ---------------------------------------------------------------------------

fn render_composer_popover(dk: kgpui::Elements&, dkp: i64, wb: const kcode_workbench::Workbench&,
                           target_sidx: i64, has_s: bool, cur_h: i32, cur_am: i32, cur_ef: i32,
                           cur_kf: bool, cur_plan: bool, goal_on: bool, active_field: i32,
                           preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let pop = wb.open_popover;
    if pop == kcode_workbench::POP_NONE || pop == kcode_workbench::POP_SIDEBAR_OPTS ||
       pop == kcode_workbench::POP_SESSION_MENU || pop == kcode_workbench::POP_BILLET_EDIT {
        return;
    }

    let _ = dk.container(dkp, kgpui::div(192900).column(dp(4, dpi)).w_full().flex_none()
        .padding(dp(10, dpi), dp(10, dpi)).rounded(dp(10, dpi))
        .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line_strong), dp(1, dpi)), "WorkPopoverCard") { pc, pcp =>

        if pop == kcode_workbench::POP_ACCESS {
            let _ = pc.container(pcp, kgpui::div(192901).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi)), "PopHdr") { ph, php =>
                let _ = ph.child(php, kgpui::div(192902).flex_1().text_left().foreground(p.muted, dp(11, dpi)).font_weight(600),
                    theme::tr(zh, "Access & execution mode", "访问权限与执行模式"));
                wk_icon_only(ph, php, 192903, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 210, 20.0, 11.0, "Close", p, dpi);
            };
            for m in 4 {
                let mi = m as i32;
                let sel = cur_am == mi;
                let rid = 192910 + m * 4;
                let _ = pc.container(pcp, kgpui::div(rid).row(dp(8, dpi)).items_center().w_full().min_h(dp(38, dpi))
                    .px(dp(10, dpi)).py(dp(5, dpi)).rounded(dp(8, dpi))
                    .bg(kgpui::rgba(p.chip, if sel { 1.0 } else { 0.0 })).hover(kgpui::rgba(p.hover))
                    .on_click(ACT_ACCESS_SET_BASE + m), "AccOpt") { ar, arp =>
                    let _ = ar.container(arp, kgpui::div(rid + 1).column(dp(1, dpi)).flex_1(), "AccTxt") { at, atp =>
                        let _ = at.child(atp, kgpui::div(rid + 2).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(if sel { 600 } else { 500 }),
                            kcode_model::access_mode_label(mi, zh));
                        let _ = at.child(atp, kgpui::div(rid + 3).w_full().text_left().foreground(p.muted, dp(11, dpi)),
                            kcode_model::access_mode_desc(mi, zh));
                    };
                    if sel { wk_icon(ar, arp, 925, WK_IC_INK, 211 + m, 13.0, dpi); }
                };
            }
            let _ = pc.child(pcp, kgpui::div(192929).w_full().h(dp(1, dpi)).my(dp(2, dpi)).bg(kgpui::rgba(p.line)), "");
            render_toggle_row(pc, pcp, 192930,
                theme::tr(zh, "Plan Mode (Read-only planning)", "计划模式（只读规划）"),
                theme::tr(zh, "Inspect and propose a plan before editing any files.", "先阅读与规划方案，确认前不修改任何代码文件。"),
                cur_plan, ACT_PLAN_MODE_TOGGLE, p, dpi);

        } else if pop == kcode_workbench::POP_MODEL {
            let _ = pc.container(pcp, kgpui::div(192940).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi)), "ModHdr") { mh, mhp =>
                let _ = mh.child(mhp, kgpui::div(192941).flex_1().text_left().foreground(p.muted, dp(11, dpi)).font_weight(600),
                    theme::tr(zh, "Agent, Model & Reasoning Effort", "智能体、模型与推理强度"));
                wk_icon_only(mh, mhp, 192942, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 216, 20.0, 11.0, "Close", p, dpi);
            };
            let _ = pc.container(pcp, kgpui::div(19209).row(dp(4, dpi)).items_center().w_full().h(dp(30, dpi)).overflow_hidden(), "ModelHarnessRow") { hs, hsp =>
                var shown_h: i64 = 0;
                for h in kcode_model::HARNESS_COUNT {
                    let hi = h as i32;
                    let avail = wb.env.harnesses[h].available || hi == kcode_model::HARNESS_CUSTOM;
                    if h >= 4 && !avail && cur_h != hi { continue; }
                    if shown_h >= 6 { break; }
                    let lbl: u8[>..] = str(if avail { "● " } else { "○ " }, kcode_model::harness_label(hi));
                    let _ = hs.child(hsp, pill_btn(192100 + h, cur_h == hi, ACT_HARNESS_BASE + h, p, dpi), lbl[..]);
                    shown_h += 1;
                }
            };
            let _ = pc.container(pcp, kgpui::div(192943).row(dp(4, dpi)).items_center().w_full().h(dp(28, dpi)), "EffortRow") { er, erp =>
                for e in 4 {
                    let ei = e as i32;
                    let _ = er.child(erp, pill_btn(192944 + e, cur_ef == ei, ACT_EFFORT_SET_BASE + e, p, dpi).flex_1(),
                        kcode_model::effort_label(ei, zh));
                }
            };
            let _ = pc.container(pcp, kgpui::div(192950).row(dp(6, dpi)).items_center().w_full().h(dp(30, dpi)), "ModelFoot") { mf, mfp =>
                var mdisp: u8[>..] = [];
                let mhas = format_field_text(wb.model_input[..], theme::tr(zh, "Optional model ID (e.g. claude-sonnet-4-6)", "可选指定模型 ID…"), active_field == FLD_MODEL, preedit, mdisp);
                let _ = mf.child(mfp, compact_input(19225, FLD_MODEL, active_field, mhas, 26.0, p, dpi), mdisp[..]);
                wk_icon_pill(mf, mfp, 19217, cur_kf, ACT_KFIRST_TOGGLE, 904, 217, "K-First", p, dpi);
            };

        } else if pop == kcode_workbench::POP_BRANCH {
            let _ = pc.container(pcp, kgpui::div(192960).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi)), "BrHdr") { bh, bhp =>
                let _ = bh.child(bhp, kgpui::div(192961).flex_1().text_left().foreground(p.muted, dp(11, dpi)).font_weight(600),
                    theme::tr(zh, "Project Workspace & Worktree", "项目工作区与 Git 工作树"));
                wk_icon_only(bh, bhp, 192962, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 218, 20.0, 11.0, "Close", p, dpi);
            };
            let _ = pc.container(pcp, kgpui::div(192963).row(dp(4, dpi)).items_center().w_full().h(dp(28, dpi)).overflow_hidden(), "WsPick") { wp, wpp =>
                for wi in wb.workspaces.len {
                    if wi >= 5 { break; }
                    let _ = wp.child(wpp, pill_btn(192964 + wi, wi == wb.active_workspace, ACT_WORKSPACE_SELECT_BASE + wi, p, dpi), wb.workspaces[wi].name[..]);
                }
                let _ = wp.child(wpp, pill_btn(192969, false, ACT_WS_PICK_FOLDER, p, dpi), theme::tr(zh, "+ Folder…", "+ 打开文件夹…"));
            };
            let _ = pc.container(pcp, kgpui::div(192970).row(dp(5, dpi)).items_center().w_full().h(dp(28, dpi)), "WtQuick") { wq, wqp =>
                var wtdisp: u8[>..] = [];
                let wthas = format_field_text(wb.worktree_branch_input[..], theme::tr(zh, "New worktree branch…", "新建隔离工作树分支名…"), active_field == FLD_WORKTREE_BRANCH, preedit, wtdisp);
                let _ = wq.child(wqp, compact_input(192971, FLD_WORKTREE_BRANCH, active_field, wthas, 26.0, p, dpi), wtdisp[..]);
                let _ = wq.child(wqp, pill_btn(192972, true, ACT_WT_CREATE, p, dpi), "+ WT");
            };

        } else if pop == kcode_workbench::POP_GOAL {
            let in_tok = if has_s { wb.sessions[target_sidx].input_tokens } else { 0 };
            let cache_tok = if has_s { wb.sessions[target_sidx].cache_read_tokens } else { 0 };
            let out_tok = if has_s { wb.sessions[target_sidx].output_tokens } else { 0 };
            let used = kcode_model::add_tokens_bounded(in_tok, out_tok);
            let bud = if has_s { kcode_model::clamp_goal_budget(wb.sessions[target_sidx].goal_budget_tokens) } else { 200000 };
            let pct = kcode_model::goal_usage_pct(used, bud);
            let _ = pc.container(pcp, kgpui::div(192980).row(dp(6, dpi)).items_center().w_full().h(dp(22, dpi)), "GoalHdr") { gh, ghp =>
                let _ = gh.child(ghp, kgpui::div(192981).flex_1().text_left().foreground(p.strong, dp(12, dpi)).font_weight(600),
                    str(theme::tr(zh, "Context & Goal Budget · ", "上下文与目标预算 · "), pct, "%"));
                let _ = gh.child(ghp, pill_btn(192982, goal_on, ACT_GOAL_TOGGLE, p, dpi),
                    if goal_on { theme::tr(zh, "Enabled", "已开启") } else { theme::tr(zh, "Off", "关闭") });
                wk_icon_only(gh, ghp, 192983, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 219, 20.0, 11.0, "Close", p, dpi);
            };
            let _ = pc.child(pcp, kgpui::div(192984).w_full().text_left().foreground(p.muted, dp(11, dpi)).font_mono(),
                str("In ", in_tok, "  ·  Cache ", cache_tok, "  ·  Out ", out_tok, "  /  ", bud / 1000, "k"));
            let _ = pc.container(pcp, kgpui::div(192985).row(dp(4, dpi)).items_center().w_full().h(dp(26, dpi)), "GoalPresets") { gp, gpp =>
                let lbls = ["50k", "100k", "200k", "500k", "1M", "2M"];
                let vals: i64[6] = [50000, 100000, 200000, 500000, 1000000, 2000000];
                for bi in 6 {
                    let _ = gp.child(gpp, pill_btn(192986 + bi, goal_on && bud == vals[bi], ACT_GOAL_BUDGET_SET_BASE + bi, p, dpi).flex_1(), lbls[bi]);
                }
            };

        } else if pop == kcode_workbench::POP_PLUS_MENU {
            let _ = pc.container(pcp, kgpui::div(192990).row(dp(6, dpi)).items_center().w_full().h(dp(22, dpi)), "SkillHdr") { pt, ptp =>
                let _ = pt.child(ptp, kgpui::div(192992).flex_1().text_left().foreground(p.muted, dp(11, dpi)).font_weight(600),
                    theme::tr(zh, "Tactical Skills (click to insert)", "常用战术技能（点击一键载入）"));
                let _ = pt.child(ptp, ghost_chip(1929989, false, ACT_SET_TAB_BASE + kcode_model::SET_TAB_SKILLS, p, dpi), theme::tr(zh, "All 13…", "全部 13 个…"));
                wk_icon_only(pt, ptp, 192993, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 220, 20.0, 11.0, "Close", p, dpi);
            };
            let _ = pc.container(pcp, kgpui::div(192997).row(dp(4, dpi)).items_center().w_full().h(dp(28, dpi)).overflow_hidden(), "PlusSkills") { ps, psp =>
                let picks: i32[6] = [0, 2, 4, 7, 9, 12];
                for pi in 6 {
                    let sk = picks[pi];
                    let _ = ps.child(psp, pill_btn(1929980 + pi, false, ACT_SKILL_USE_BASE + sk, p, dpi), kcode_model::skill_name(sk));
                }
            };
        }
    };
}

// ---------------------------------------------------------------------------
// WeChat-Style Transcript Pane (Right User Bubbles + Left Agent Bubbles + Tool Cards)
// ---------------------------------------------------------------------------

fn render_transcript_pane(parent: kgpui::Elements&, pid: i64, scroll_id: i64, pane_idx: i64,
                          sidx: i64, is_focused: bool, is_split: bool,
                          wb: const kcode_workbench::Workbench&, zh: bool,
                          p: const theme::Palette&, dpi: f32) {
    let valid_s = sidx >= 0 && sidx < wb.sessions.len;
    let sid = if valid_s { wb.sessions[sidx].id[..] } else { "" };
    let cur_h = if valid_s { wb.sessions[sidx].harness } else { kcode_model::HARNESS_CLAUDE };
    let running = valid_s && wb.sessions[sidx].running;
    let pane_off = pane_idx * 500000;
    let fq = if wb.transcript_find_open { trim(wb.transcript_find_query[..]) } else { "" };

    let _ = parent.container(pid, kgpui::div(19260 + pane_idx * 20).column(0).flex_1().h_full().overflow_hidden(), "ChatPane") { pane, pnp =>

        if is_split && valid_s {
            let focus_act = if pane_idx == 0 { ACT_PANE_FOCUS_PRIMARY } else { ACT_PANE_FOCUS_SECONDARY };
            let _ = pane.container(pnp, kgpui::div(19261 + pane_idx * 20).row(dp(6, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none()
                .px(dp(12, dpi)).bg(kgpui::rgba(if is_focused { p.chip } else { p.sidebar }))
                .hover(kgpui::rgba(p.hover)).on_click(focus_act), "PaneHead") { ph, php =>
                let side_lbl = if pane_idx == 0 { "L" } else { "R" };
                let _ = ph.child(php, kgpui::div(19262 + pane_idx * 20).px(dp(5, dpi)).h(dp(16, dpi)).rounded(dp(4, dpi)).flex_none()
                    .bg(kgpui::rgba(if is_focused { p.primary } else { p.tray }))
                    .foreground(if is_focused { p.on_primary } else { p.muted }, dp(9.5, dpi)).font_weight(700), side_lbl);
                let _ = ph.child(php, kgpui::div(19263 + pane_idx * 20).flex_1().text_left().truncate()
                    .foreground(p.strong, dp(12, dpi)).font_weight(if is_focused { 600 } else { 500 }), wb.sessions[sidx].title[..]);
                let _ = ph.child(php, kgpui::div(19264 + pane_idx * 20).flex_none()
                    .foreground(if running { p.amber_ink } else { p.muted }, dp(10.5, dpi)).font_mono(),
                    kcode_model::harness_label(cur_h));
            };
            let _ = pane.child(pnp, kgpui::div(192645 + pane_idx * 20).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
        }

        let pad_x: f32 = if is_split { 14.0 } else { 20.0 };
        let _ = pane.container(pnp, kgpui::div(scroll_id).column(dp(12, dpi)).flex_1().w_full()
            .padding(dp(pad_x, dpi), dp(14, dpi)).track_scroll().overflow_hidden(), "Transcript") { tr, trp =>
            var shown: i64 = 0;
            var tool_slot: i64 = 0;
            for i in wb.items.len {
                let it = wb.items[i];
                if it.session_id[..] != sid { continue; }
                shown += 1;
                let cid = 19400000 + pane_off + i * 16;
                let find_hit = fq.len > 0 && (find(it.text[..], fq) >= 0 || find(it.tool_name[..], fq) >= 0 || find(it.tool_summary[..], fq) >= 0);

                if it.role == kcode_model::ROLE_USER {
                    let out_bg = if p.dark { theme::hex(0x27272b) } else { theme::hex(0xf0f1f4) };
                    let _ = tr.container(trp, kgpui::div(cid).row(0).w_full().flex_none(), "UserWrap") { uw, uwp =>
                        let _ = uw.child(uwp, kgpui::div(cid + 1).w(dp(if is_split { 28 } else { 88 }, dpi)).flex_none(), "");
                        let _ = uw.container(uwp, kgpui::div(cid + 2).column(0).flex_1()
                            .padding(dp(12, dpi), dp(9, dpi)).rounded(dp(10, dpi)).bg(kgpui::rgba(out_bg))
                            .outline(kgpui::rgba(if find_hit { p.primary } else { p.line }), dp(if find_hit { 1.5 } else { 1.0 }, dpi)), "UserBubble") { ub, ubp =>
                            let _ = ub.child(ubp, kgpui::div(cid + 3).w_full().text_left().whitespace_normal()
                                .foreground(p.strong, dp(13.5, dpi)), it.text[..]);
                        };
                    };
                } else if it.role == kcode_model::ROLE_TOOL {
                    let st_col = if it.tool_status == kcode_model::TOOL_RUNNING { p.amber_ink }
                        else if it.tool_status == kcode_model::TOOL_ERR { p.danger } else { p.green_ink };
                    let glyph = if it.tool_status == kcode_model::TOOL_RUNNING { "◌" }
                        else if it.tool_status == kcode_model::TOOL_ERR { "✕" } else { "✓" };
                    var ref_path: u8[..512] = "";
                    var ref_line: i64 = 0;
                    let has_ref = i < 500 && (kcode_model::extract_repo_path_ref(it.tool_summary[..], ref_path, ref_line) ||
                                              kcode_model::extract_repo_path_ref(it.tool_input[..], ref_path, ref_line));
                    let can_toggle = i < 500;
                    let _ = tr.container(trp, kgpui::div(cid).column(dp(6, dpi)).w_full().flex_none()
                        .padding(dp(10, dpi), dp(7, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p)))
                        .outline(kgpui::rgba(if find_hit { p.primary } else { p.line }), dp(1, dpi)), "ToolCard") { card, cap =>
                        let hdr_el = kgpui::div(cid + 1).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi))
                            .hover(kgpui::rgba(p.hover)).rounded(dp(5, dpi));
                        let hdr_act = if can_toggle { hdr_el.on_click(ACT_TOOL_TOGGLE_BASE + i) } else { hdr_el };
                        let _ = card.container(cap, hdr_act, "ToolHdr") { th, thp =>
                            let _ = th.child(thp, kgpui::div(cid + 2).w(dp(12, dpi)).flex_none().foreground(p.faint, dp(10, dpi)),
                                if it.expanded { "▾" } else { "▸" });
                            let _ = th.child(thp, kgpui::div(cid + 3).w(dp(14, dpi)).flex_none().foreground(st_col, dp(11, dpi)).font_weight(700), glyph);
                            let _ = th.child(thp, kgpui::div(cid + 4).flex_none().foreground(p.strong, dp(11.5, dpi)).font_weight(600).font_mono(), it.tool_name[..]);
                            if it.tool_summary.len > 0 {
                                let _ = th.child(thp, kgpui::div(cid + 5).flex_1().text_left().truncate()
                                    .foreground(p.muted, dp(11, dpi)).font_mono(), it.tool_summary[..]);
                            } else {
                                let _ = th.child(thp, kgpui::div(cid + 5).flex_1(), "");
                            }
                            if it.duration_ms > 0 {
                                let _ = th.child(thp, kgpui::div(cid + 6).px(dp(5, dpi)).h(dp(16, dpi)).rounded(dp(4, dpi)).flex_none()
                                    .bg(kgpui::rgba(p.tray)).foreground(p.faint, dp(9.5, dpi)).font_mono(), str(it.duration_ms, "ms"));
                            }
                            if has_ref && pane_idx == 0 && tool_slot < 44 {
                                wk_icon_chip(th, thp, cid + 7, false, ACT_TOOL_OPEN_FILE_BASE + i,
                                    963, 300 + tool_slot, theme::tr(zh, "Open", "打开"), p, dpi);
                                tool_slot += 1;
                            }
                        };
                        if it.expanded {
                            if it.tool_input.len > 0 {
                                let _ = card.child(cap, kgpui::div(cid + 8).w_full().padding(dp(8, dpi), dp(6, dpi)).rounded(dp(6, dpi))
                                    .bg(kgpui::rgba(theme::code_bg(p.dark))).text_left().whitespace_normal()
                                    .foreground(p.muted, dp(11, dpi)).font_mono(), it.tool_input[..]);
                            }
                            let out_body: u8[>..] = if it.tool_output.len > 0 { it.tool_output[..] } else { it.text[..] };
                            if out_body.len > 0 {
                                let _ = card.child(cap, kgpui::div(cid + 9).w_full().padding(dp(8, dpi), dp(6, dpi)).rounded(dp(6, dpi))
                                    .bg(kgpui::rgba(theme::code_bg(p.dark))).text_left().whitespace_normal()
                                    .foreground(theme::code_ink(p.dark), dp(11, dpi)).font_mono(), out_body[..]);
                            }
                        }
                    };
                } else if it.role == kcode_model::ROLE_THINKING {
                    let can_t = i < 500;
                    let th_hdr = kgpui::div(cid + 1).row(dp(5, dpi)).items_center().h(dp(22, dpi)).px(dp(8, dpi))
                        .rounded(dp(6, dpi)).bg(kgpui::rgba(inset_group_bg(p))).hover(kgpui::rgba(p.hover))
                        .outline(kgpui::rgba(p.line), dp(1, dpi));
                    let th_btn = if can_t { th_hdr.on_click(ACT_TOOL_TOGGLE_BASE + i) } else { th_hdr };
                    let _ = tr.container(trp, kgpui::div(cid).column(dp(4, dpi)).w_full().flex_none()
                        .pl(dp(40, dpi)), "ThinkMsg") { tk, tkp =>
                        let _ = tk.container(tkp, th_btn, "ThinkToggle") { tb, tbp =>
                            let _ = tb.child(tbp, kgpui::div(cid + 2).w(dp(11, dpi)).flex_none().foreground(p.faint, dp(10, dpi)),
                                if it.expanded { "▾" } else { "▸" });
                            let _ = tb.child(tbp, kgpui::div(cid + 3).flex_none().foreground(p.muted, dp(11, dpi)).font_weight(500),
                                theme::tr(zh, "Thought process", "思考过程"));
                            if !it.expanded && it.text.len > 0 {
                                let _ = tb.child(tbp, kgpui::div(cid + 4).flex_1().text_left().truncate()
                                    .foreground(p.faint, dp(10.5, dpi)), it.text[..]);
                            }
                        };
                        if it.expanded && it.text.len > 0 {
                            let _ = tk.child(tkp, kgpui::div(cid + 8).w_full().padding(dp(10, dpi), dp(7, dpi))
                                .rounded(dp(7, dpi)).bg(kgpui::rgba(inset_group_bg(p)))
                                .text_left().whitespace_normal().foreground(p.muted, dp(11.5, dpi)), it.text[..]);
                        }
                    };
                } else if it.role == kcode_model::ROLE_ERROR {
                    let _ = tr.container(trp, kgpui::div(cid).column(dp(4, dpi)).w_full().flex_none()
                        .padding(dp(12, dpi), dp(9, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.sidebar))
                        .outline(kgpui::rgba(p.danger), dp(1, dpi)), "ErrMsg") { em, emp =>
                        let _ = em.child(emp, kgpui::div(cid + 1).w_full().text_left().whitespace_normal()
                            .foreground(p.danger, dp(12, dpi)).font_mono(), it.text[..]);
                        if i < 500 {
                            let _ = em.container(emp, kgpui::div(cid + 11).row(dp(4, dpi)).items_center().w_full().h(dp(20, dpi)), "ErrFoot") { ef, efp =>
                                let _ = ef.child(efp, kgpui::div(cid + 12).flex_1(), "");
                                let _ = ef.child(efp, kgpui::div(cid + 13).h(dp(20, dpi)).px(dp(7, dpi)).rounded(dp(5, dpi)).flex_none()
                                    .hover(kgpui::rgba(p.hover)).foreground(p.faint, dp(10.5, dpi))
                                    .on_click(ACT_COPY_ITEM_BASE + i), theme::tr(zh, "Copy", "复制"));
                            };
                        }
                    };
                } else if it.role == kcode_model::ROLE_SYSTEM {
                    let _ = tr.child(trp, kgpui::div(cid).w_full().h(dp(20, dpi)).flex_none()
                        .foreground(p.faint, dp(11, dpi)), it.text[..]);
                } else {
                    // WeChat-style incoming agent bubble: clean monochrome square badge + rounded bubble + Copy action
                    let _ = tr.container(trp, kgpui::div(cid).row(dp(10, dpi)).items_start().w_full().flex_none(), "AsstRow") { ar, arp =>
                        let _ = ar.child(arp, kgpui::div(cid + 1).w(dp(30, dpi)).h(dp(30, dpi)).rounded(dp(7, dpi)).flex_none()
                            .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                            .foreground(p.strong, dp(10.5, dpi)).font_weight(700), harness_avatar_code(cur_h));
                        let _ = ar.container(arp, kgpui::div(cid + 2).column(dp(6, dpi)).flex_1()
                            .padding(dp(12, dpi), dp(10, dpi)).rounded(dp(10, dpi)).bg(kgpui::rgba(p.sidebar))
                            .outline(kgpui::rgba(if find_hit { p.primary } else { p.line }), dp(if find_hit { 1.5 } else { 1.0 }, dpi)), "AsstBubble") { am, amp =>
                            render_markdown_body(am, amp, pane_off, i, it.text[..], p, dpi);
                            if i < 500 {
                                let _ = am.container(amp, kgpui::div(cid + 11).row(dp(4, dpi)).items_center().w_full().h(dp(20, dpi)), "AsstFoot") { af, afp =>
                                    let _ = af.child(afp, kgpui::div(cid + 12).flex_1(), "");
                                    let _ = af.child(afp, kgpui::div(cid + 13).h(dp(20, dpi)).px(dp(7, dpi)).rounded(dp(5, dpi)).flex_none()
                                        .hover(kgpui::rgba(p.hover)).foreground(p.faint, dp(10.5, dpi))
                                        .on_click(ACT_COPY_ITEM_BASE + i), theme::tr(zh, "Copy", "复制"));
                                };
                            }
                        };
                    };
                }
            }

            // Friendly WeChat-style empty state with 1-click starter prompts (never a dead black box!)
            if shown == 0 {
                let eb = 19265 + pane_idx * 20;
                let _ = tr.container(trp, kgpui::div(eb).column(dp(14, dpi)).items_center().justify_center().flex_1().w_full()
                    .padding(dp(20, dpi), dp(40, dpi)), "EmptyChat") { ec, ecp =>
                    let _ = ec.child(ecp, kgpui::div(eb + 1).w_full().h(dp(22, dpi)).text_center()
                        .foreground(p.strong, dp(15.5, dpi)).font_weight(600),
                        if is_split {
                            theme::tr(zh, "Click header to focus this pane", "点击上方标题栏切换焦点后发送指令")
                        } else {
                            theme::tr(zh, "Start working with your local agent", "像微信聊天一样指挥本地编程助手")
                        });
                    if !is_split {
                        let _ = ec.container(ecp, kgpui::div(eb + 2).column(dp(8, dpi)).w_full().max_w(dp(460, dpi)), "QuickGrid") { qg, qgp =>
                            for row_i in 2 {
                                let _ = qg.container(qgp, kgpui::div(eb + 3 + row_i).row(dp(8, dpi)).w_full().h(dp(40, dpi)), "QuickRow") { qr, qrp =>
                                    for col_i in 2 {
                                        let qi = row_i * 2 + col_i;
                                        let _ = qr.child(qrp, kgpui::div(eb + 6 + qi).flex_1().h_full().px(dp(12, dpi))
                                            .rounded(dp(8, dpi)).bg(kgpui::rgba(p.sidebar)).hover(kgpui::rgba(p.hover))
                                            .outline(kgpui::rgba(p.line), dp(1, dpi))
                                            .foreground(p.ink, dp(12, dpi)).font_weight(500)
                                            .on_click(ACT_QUICK_PROMPT_BASE + qi), quick_starter_title(qi, zh));
                                    }
                                };
                            }
                        };
                    }
                };
            }

            if running {
                let _ = tr.container(trp, kgpui::div(19279 + pane_idx * 20).row(dp(8, dpi)).items_center().w_full().h(dp(26, dpi)).flex_none().pl(dp(40, dpi)), "RunStrip") { rs, rsp =>
                    let _ = rs.child(rsp, kgpui::div(192791 + pane_idx * 20).flex_none().text_left()
                        .foreground(p.amber_ink, dp(12, dpi)).font_weight(500),
                        str("● ", kcode_model::harness_label(cur_h), theme::tr(zh, " is working…", " 正在思考与执行…")));
                    let _ = rs.child(rsp, kgpui::div(192792 + pane_idx * 20).h(dp(20, dpi)).px(dp(8, dpi)).rounded(dp(5, dpi)).flex_none()
                        .bg(kgpui::rgba(p.tray)).hover(kgpui::rgba(p.hover)).outline(kgpui::rgba(p.line), dp(1, dpi))
                        .foreground(p.muted, dp(10.5, dpi)).on_click(ACT_CHAT_STOP),
                        theme::tr(zh, "Stop (Esc)", "停止 (Esc)"));
                };
            }
        };
    };
}

// ---------------------------------------------------------------------------
// WeChat-Consistent Center Stage (47dp ChatHeader + Transcript + Flush Bottom Composer)
// ---------------------------------------------------------------------------

fn render_chat_stage(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                     active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let target_sidx = kcode_workbench::active_target_session(wb);
    let has_s = target_sidx >= 0 && target_sidx < wb.sessions.len;
    let cur_h = if has_s { wb.sessions[target_sidx].harness } else { kcode_model::HARNESS_CLAUDE };
    let cur_am = if has_s { wb.sessions[target_sidx].access_mode } else { kcode_model::ACCESS_AUTO_EDIT };
    let cur_ef = if has_s { wb.sessions[target_sidx].effort } else { kcode_model::EFFORT_MEDIUM };
    let cur_kf = if has_s { wb.sessions[target_sidx].k_first } else { true };
    let cur_plan = has_s && wb.sessions[target_sidx].plan_mode;
    let running = has_s && wb.sessions[target_sidx].running;
    let bidi_live = has_s && kcode_workbench::is_session_bidi_running(wb, target_sidx);
    let split_ok = kcode_workbench::has_valid_split(wb);
    let goal_on = has_s && wb.sessions[target_sidx].goal_enabled;

    // 47dp WeChat ChatHeader — aligns seamlessly with the 48dp sidebar ConvHead hairline!
    let sb_hidden = wb.sidebar_collapsed || (split_ok && wb.inspector_open);
    let _ = main.container(mp, kgpui::div(19201).row(dp(6, dpi)).items_center().w_full().h(dp(47, dpi)).flex_none()
        .overflow_hidden().pl(dp(12, dpi)).pr(dp(14, dpi)).bg(kgpui::rgba(p.card)), "ChatTopBar") { tb, tbp =>
        if sb_hidden {
            wk_icon_only(tb, tbp, 19203, false, ACT_SIDEBAR_COLLAPSE, 941, WK_IC_MUTED, 110, 28.0, 14.0,
                theme::tr(zh, "Expand sidebar", "展开侧栏"), p, dpi);
        }
        let _ = tb.container(tbp, kgpui::div(19204).column(0).items_start().justify_center().flex_1().overflow_hidden().h(dp(38, dpi)), "HeaderIdentity") { hi, hip =>
            if wb.renaming_session {
                let _ = hi.container(hip, kgpui::div(19205).row(dp(4, dpi)).items_center().w(dp(260, dpi)).h(dp(26, dpi)), "RenameBox") { rb, rbp =>
                    var rdisp: u8[>..] = [];
                    let rhas = format_field_text(wb.rename_input[..], theme::tr(zh, "Thread title…", "输入新标题…"), active_field == FLD_RENAME_TITLE, preedit, rdisp);
                    let _ = rb.child(rbp, compact_input(19206, FLD_RENAME_TITLE, active_field, rhas, 24.0, p, dpi), rdisp[..]);
                    let _ = rb.child(rbp, pill_btn(19207, true, ACT_RENAME_COMMIT, p, dpi), theme::tr(zh, "Save", "保存"));
                };
            } else {
                let title = if has_s { wb.sessions[target_sidx].title[..] } else { "KCode" };
                let _ = hi.child(hip, kgpui::div(19218).h(dp(22, dpi)).px(dp(4, dpi)).rounded(dp(5, dpi)).text_left().truncate()
                    .hover(kgpui::rgba(p.hover)).foreground(p.strong, dp(14.5, dpi)).font_weight(600)
                    .on_click(ACT_RENAME_TOGGLE), title, theme::tr(zh, "Click to rename", "点击重命名"));
            }
            let _ = hi.container(hip, kgpui::div(19208).row(dp(5, dpi)).items_center().h(dp(15, dpi)).px(dp(4, dpi)), "HeaderSub") { hs, hsp =>
                let sdot = if running { p.amber_ink } else if has_s && wb.sessions[target_sidx].external_session_id.len > 0 { p.green_ink } else { p.faint };
                let _ = hs.child(hsp, kgpui::div(19220).w(dp(6, dpi)).h(dp(6, dpi)).rounded_full().flex_none().bg(kgpui::rgba(sdot)), "");
                var sub: u8[>..] = [];
                sub.append(kcode_model::harness_label(cur_h));
                if wb.active_workspace >= 0 && wb.active_workspace < wb.workspaces.len {
                    sub.append(" · ");
                    sub.append(wb.workspaces[wb.active_workspace].name[..]);
                    if wb.workspaces[wb.active_workspace].is_git && wb.workspaces[wb.active_workspace].branch.len > 0 {
                        sub.append(" (");
                        sub.append(wb.workspaces[wb.active_workspace].branch[..]);
                        sub.append(")");
                    }
                }
                if running { sub.append(theme::tr(zh, " · Working…", " · 正在响应…")); }
                let _ = hs.child(hsp, kgpui::div(192230).text_left().truncate().foreground(p.muted, dp(11, dpi)), sub[..]);
            };
        };

        // Clean 30dp WeChat-aligned header icon controls
        wk_icon_only(tb, tbp, 192239, false, ACT_TRANSCRIPT_FIND_TOGGLE, 916,
            if wb.transcript_find_open { WK_IC_INK } else { WK_IC_MUTED }, 111, 28.0, 14.0,
            theme::tr(zh, "Find in chat (⌘F)", "查找聊天记录 (⌘F)"), p, dpi);
        wk_icon_only(tb, tbp, 192241, false, ACT_CHAT_FORK, 943, WK_IC_MUTED, 112, 28.0, 14.0,
            theme::tr(zh, "Fork thread", "分支对话"), p, dpi);
        wk_icon_only(tb, tbp, 19226, false, ACT_SPLIT_TOGGLE, 944,
            if split_ok { WK_IC_INK } else { WK_IC_MUTED }, 113, 28.0, 14.0,
            theme::tr(zh, "Split view", "分屏对比"), p, dpi);
        if split_ok {
            wk_icon_only(tb, tbp, 19227, false, ACT_SPLIT_NEXT, 929, WK_IC_MUTED, 114, 28.0, 13.5,
                theme::tr(zh, "Swap right pane", "切换右栏"), p, dpi);
        }
        wk_icon_only(tb, tbp, 19215, false, ACT_DRAWER_TOGGLE, 942,
            if wb.inspector_open { WK_IC_INK } else { WK_IC_MUTED }, 115, 28.0, 14.5,
            theme::tr(zh, "Toggle Inspector (⌘J)", "检查器 (⌘J)"), p, dpi);
    };
    let _ = main.child(mp, kgpui::div(19202).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");

    // Inline `Cmd+F` Find Bar
    if wb.transcript_find_open {
        let _ = main.container(mp, kgpui::div(19280).row(dp(6, dpi)).items_center().w_full().h(dp(36, dpi)).flex_none()
            .px(dp(14, dpi)).bg(kgpui::rgba(p.sidebar)), "FindBar") { fb, fbp =>
            var fdisp: u8[>..] = [];
            let fhas = format_field_text(wb.transcript_find_query[..], theme::tr(zh, "Find in conversation…", "在当前对话中搜索…"), active_field == FLD_TRANSCRIPT_FIND, preedit, fdisp);
            let _ = fb.child(fbp, compact_input(19281, FLD_TRANSCRIPT_FIND, active_field, fhas, 24.0, p, dpi), fdisp[..]);
            wk_icon_only(fb, fbp, 19282, false, ACT_TRANSCRIPT_FIND_CLEAR, 920, WK_IC_MUTED, 116, 24.0, 12.0, "Close", p, dpi);
        };
        let _ = main.child(mp, kgpui::div(19283).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
    }

    // Main Transcript Area (Single or clean 1px-divided Split)
    if split_ok {
        let _ = main.container(mp, kgpui::div(19228).row(0).flex_1().w_full().overflow_hidden(), "SplitChatRow") { sr, srp =>
            render_transcript_pane(sr, srp, SCROLL_TRANSCRIPT, 0, wb.active_session, wb.focused_pane == 0, true, wb, zh, p, dpi);
            let _ = sr.child(srp, kgpui::div(192285).w(dp(1, dpi)).h_full().flex_none().bg(kgpui::rgba(p.line)), "");
            render_transcript_pane(sr, srp, SCROLL_TRANSCRIPT_SEC, 1, wb.secondary_session, wb.focused_pane == 1, true, wb, zh, p, dpi);
        };
    } else {
        render_transcript_pane(main, mp, SCROLL_TRANSCRIPT, 0, wb.active_session, true, false, wb, zh, p, dpi);
    }

    // Flush WeChat Bottom Composer Dock (`1px` top hairline, identical to Chats `ComposerInset`!)
    let _ = main.child(mp, kgpui::div(19238).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
    let _ = main.container(mp, kgpui::div(19239).column(dp(6, dpi)).w_full().flex_none()
        .px(dp(12, dpi)).py(dp(8, dpi)).bg(kgpui::rgba(p.card)), "BottomDock") { dk, dkp =>

        // Live Interactive Tool-Approval Card
        var ap_idx: i64 = -1;
        if has_s { ap_idx = kcode_workbench::find_session_approval(wb, wb.sessions[target_sidx].id[..]); }
        if ap_idx < 0 && kcode_workbench::has_active_session(wb) {
            ap_idx = kcode_workbench::find_session_approval(wb, wb.sessions[wb.active_session].id[..]);
        }
        if ap_idx < 0 && split_ok {
            ap_idx = kcode_workbench::find_session_approval(wb, wb.sessions[wb.secondary_session].id[..]);
        }
        if ap_idx >= 0 && ap_idx < wb.approvals.len {
            let ap = wb.approvals[ap_idx];
            let _ = dk.container(dkp, kgpui::div(19250).row(dp(8, dpi)).items_center().w_full().h(dp(44, dpi)).flex_none()
                .px(dp(12, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.sidebar))
                .outline(kgpui::rgba(p.amber_ink), dp(1.5, dpi)), "ApprovalCard") { ac, acp =>
                let _ = ac.child(acp, kgpui::div(19251).px(dp(7, dpi)).h(dp(20, dpi)).rounded(dp(5, dpi)).flex_none()
                    .bg(kgpui::rgba(p.amber_ink)).foreground(p.on_primary, dp(10, dpi)).font_weight(700),
                    theme::tr(zh, "APPROVE?", "需审批"));
                let _ = ac.container(acp, kgpui::div(19252).column(dp(1, dpi)).flex_1().overflow_hidden(), "ApInfo") { ai, aip =>
                    let _ = ai.child(aip, kgpui::div(19253).w_full().h(dp(16, dpi)).text_left().truncate()
                        .foreground(p.strong, dp(12, dpi)).font_weight(700).font_mono(), ap.tool_name[..]);
                    let _ = ai.child(aip, kgpui::div(19254).w_full().h(dp(15, dpi)).text_left().truncate()
                        .foreground(p.muted, dp(10.5, dpi)).font_mono(),
                        if ap.tool_summary.len > 0 { ap.tool_summary[..] } else { ap.raw_input_json[..] });
                };
                let _ = ac.child(acp, kgpui::div(19255).h(dp(28, dpi)).px(dp(12, dpi)).rounded(dp(6, dpi)).flex_none()
                    .bg(kgpui::rgba(p.green_ink)).foreground(p.on_primary, dp(11.5, dpi)).font_weight(700)
                    .on_click(ACT_APPROVAL_ALLOW), theme::tr(zh, "Approve", "批准"));
                let _ = ac.child(acp, kgpui::div(19256).h(dp(28, dpi)).px(dp(12, dpi)).rounded(dp(6, dpi)).flex_none()
                    .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(11.5, dpi)).font_weight(700)
                    .on_click(ACT_APPROVAL_DENY), theme::tr(zh, "Deny", "拒绝"));
            };
        }

        // Live `/` Slash Command Completion Strip
        let ci_trim = trim(wb.chat_input[..]);
        if ci_trim.len > 0 && ci_trim[0] == '/' {
            let _ = dk.container(dkp, kgpui::div(192290).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none().overflow_hidden(), "SlashBar") { sb, sbp =>
                var shown_sl: i64 = 0;
                for si in kcode_model::SLASH_CMD_COUNT {
                    let cname = kcode_model::slash_cmd_name(si);
                    if ci_trim.len > 1 && find(cname, ci_trim) < 0 { continue; }
                    if shown_sl >= 7 { break; }
                    let _ = sb.child(sbp, pill_btn(192300 + si, false, ACT_SLASH_CMD_BASE + si, p, dpi), cname);
                    shown_sl += 1;
                }
            };
        }

        // Live `$` Skill Picker Strip (preserves 19229/19230)
        if wb.show_skill_picker || (ci_trim.len > 0 && ci_trim[0] == '$') {
            let _ = dk.container(dkp, kgpui::div(19229).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none().overflow_hidden(), "SkillStrip") { ss, ssp =>
                let picks: i32[6] = [0, 2, 4, 7, 9, 12];
                for pi in 6 {
                    let sk = picks[pi];
                    let _ = ss.child(ssp, pill_btn(19230 + pi, false, ACT_SKILL_USE_BASE + sk, p, dpi), kcode_model::skill_name(sk));
                }
                let _ = ss.child(ssp, ghost_chip(19236, false, ACT_SET_TAB_BASE + kcode_model::SET_TAB_SKILLS, p, dpi), theme::tr(zh, "All 13…", "全部 13 个…"));
            };
        }

        // Inline Harness Bar (preserves 19209/192100)
        if wb.show_harness_bar && wb.open_popover != kcode_workbench::POP_MODEL {
            let _ = dk.container(dkp, kgpui::div(19209).row(dp(4, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none().overflow_hidden(), "HarnessStrip") { hs, hsp =>
                var shown_h: i64 = 0;
                for h in kcode_model::HARNESS_COUNT {
                    let hi = h as i32;
                    let avail = wb.env.harnesses[h].available || hi == kcode_model::HARNESS_CUSTOM;
                    if h >= 4 && !avail && cur_h != hi { continue; }
                    if shown_h >= 6 { break; }
                    let lbl: u8[>..] = str(if avail { "● " } else { "○ " }, kcode_model::harness_label(hi));
                    let _ = hs.child(hsp, pill_btn(192100 + h, cur_h == hi, ACT_HARNESS_BASE + h, p, dpi), lbl[..]);
                    shown_h += 1;
                }
                var mdisp2: u8[>..] = [];
                let mhas2 = format_field_text(wb.model_input[..], theme::tr(zh, "Model override", "指定模型"), active_field == FLD_MODEL, preedit, mdisp2);
                let _ = hs.child(hsp, compact_input(19225, FLD_MODEL, active_field, mhas2, 26.0, p, dpi), mdisp2[..]);
            };
        }

        // Anchored Semantic Popovers (Access+Plan / Model+Effort / Project+WT / Goal / Skills)
        render_composer_popover(dk, dkp, wb, target_sidx, has_s, cur_h, cur_am, cur_ef, cur_kf, cur_plan, goal_on, active_field, preedit, zh, p, dpi);

        // WeChat Desktop Composer Box (`19240`): Top Toolbar + Spacious Input + Bottom-Right Send
        let _ = dk.container(dkp, kgpui::div(19240).column(dp(6, dpi)).w_full().flex_none(), "WeChatWorkComposer") { cp, cpp =>

            // Row 1: Compact zero-overflow WeChat-style Top Composer Toolbar
            let _ = cp.container(cpp, kgpui::div(19245).row(dp(2, dpi)).items_center().w_full().h(dp(28, dpi)).overflow_hidden(), "CompToolbar") { cb, cbp =>
                wk_icon_only(cb, cbp, 192440, false, ACT_WORK_ATTACH, 956, WK_IC_MUTED, 131, 26.0, 14.0, theme::tr(zh, "Attach file", "添加文件"), p, dpi);
                wk_icon_chip(cb, cbp, 19244, wb.open_popover == kcode_workbench::POP_PLUS_MENU, ACT_POP_PLUS, 949, 132, theme::tr(zh, "Skills", "技能"), p, dpi);
                let am_short = if cur_plan {
                    theme::tr(zh, "Plan", "计划")
                } else if cur_am == kcode_model::ACCESS_FULL {
                    theme::tr(zh, "Full", "全权")
                } else if cur_am == kcode_model::ACCESS_AUTO_EDIT || cur_am == kcode_model::ACCESS_AUTO {
                    theme::tr(zh, "Auto", "自动")
                } else {
                    theme::tr(zh, "Ask", "询问")
                };
                wk_icon_chip(cb, cbp, 19216, wb.open_popover == kcode_workbench::POP_ACCESS || cur_plan, ACT_POP_ACCESS, 965, 133, am_short, p, dpi);
                wk_icon_chip(cb, cbp, 19248, wb.open_popover == kcode_workbench::POP_MODEL, ACT_POP_MODEL, 953, 134, kcode_model::harness_label(cur_h), p, dpi);
                wk_icon_only(cb, cbp, 19246, false, ACT_POP_BRANCH, 947,
                    if wb.open_popover == kcode_workbench::POP_BRANCH { WK_IC_INK } else { WK_IC_MUTED },
                    135, 26.0, 13.5, theme::tr(zh, "Project & Worktree", "项目与工作树"), p, dpi);
                let used = if has_s { kcode_model::add_tokens_bounded(wb.sessions[target_sidx].input_tokens, wb.sessions[target_sidx].output_tokens) } else { 0 };
                let bud = if has_s { kcode_model::clamp_goal_budget(wb.sessions[target_sidx].goal_budget_tokens) } else { 200000 };
                let pct = kcode_model::goal_usage_pct(used, bud);
                if goal_on {
                    wk_icon_chip(cb, cbp, 192240, true, ACT_POP_GOAL, 927, 136, str(pct, "%"), p, dpi);
                } else {
                    wk_icon_only(cb, cbp, 192240, false, ACT_POP_GOAL, 927,
                        if wb.open_popover == kcode_workbench::POP_GOAL { WK_IC_INK } else { WK_IC_MUTED },
                        136, 26.0, 13.5, theme::tr(zh, "Context & Goal budget", "目标预算"), p, dpi);
                }

                let _ = cb.child(cbp, kgpui::div(19247).flex_1(), "");

                if !wb.inspector_open {
                    wk_icon_chip(cb, cbp, 19122, false, ACT_TAB_BASE + kcode_model::TAB_GIT, 951, 137, theme::tr(zh, "Diff", "变更"), p, dpi);
                    wk_icon_chip(cb, cbp, 19121, false, ACT_TAB_BASE + kcode_model::TAB_FILES, 947, 138, theme::tr(zh, "Files", "文件"), p, dpi);
                    wk_icon_chip(cb, cbp, 19123, false, ACT_TAB_BASE + kcode_model::TAB_TERMINAL, 948, 139, "PTY", p, dpi);
                    wk_icon_chip(cb, cbp, 19125, false, ACT_TAB_BASE + kcode_model::TAB_TOOLCHAIN, 904, 140, "K", p, dpi);
                }
            };

            // Attached file chips (when present)
            if wb.attachments.len > 0 {
                let _ = cp.container(cpp, kgpui::div(192401).row(dp(5, dpi)).items_center().w_full().h(dp(24, dpi)).overflow_hidden(), "AttachChips") { ac, acp =>
                    for ai in wb.attachments.len {
                        if ai >= 8 { break; }
                        let att = wb.attachments[ai];
                        let cid = 192410 + ai * 3;
                        let _ = ac.container(acp, kgpui::div(cid).row(dp(4, dpi)).items_center().h(dp(22, dpi)).px(dp(7, dpi))
                            .rounded(dp(6, dpi)).bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.line), dp(1, dpi)).flex_none(), "AttChip") { ch, chp =>
                            let _ = ch.child(chp, kgpui::div(cid + 1).max_w(dp(140, dpi)).truncate().foreground(p.ink, dp(11, dpi)).font_mono(), att.name[..]);
                            let _ = ch.child(chp, kgpui::div(cid + 2).w(dp(14, dpi)).h(dp(14, dpi)).rounded(dp(3, dpi))
                                .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(11, dpi))
                                .on_click(ACT_ATTACH_REMOVE_BASE + ai), "×");
                        };
                    }
                };
            }

            // Row 2: Scrollable WeChat Writing Area with cursor-accurate IME preedit & bounded height
            let comp_focused = active_field == FLD_CHAT_INPUT;
            var shown_draft: u8[>..] = [];
            if comp_focused && preedit.len > 0 {
                let cur = kcode_workbench::chat_cursor_at(wb);
                if cur > 0 { shown_draft.append(wb.chat_input[..cur]); }
                shown_draft.append(preedit);
                if cur < wb.chat_input.len { shown_draft.append(wb.chat_input[cur..]); }
            } else if wb.chat_input.len > 0 {
                shown_draft.append(wb.chat_input[..]);
            }
            let _ = cp.container(cpp, kgpui::div(SCROLL_CHAT_INPUT).relative().column(0).w_full().min_h(dp(56, dpi)).max_h(dp(156, dpi))
                .px(dp(4, dpi)).py(dp(2, dpi)).track_scroll().overflow_hidden(), "DraftWrap") { dw, dwp =>
                if shown_draft.len == 0 {
                    let ph: u8[>..] = if running && bidi_live {
                        theme::tr(zh, "Steer running agent live…", "实时插话纠偏…")
                    } else if running {
                        theme::tr(zh, "Queue a follow-up prompt…", "输入下一轮排队指令…")
                    } else {
                        theme::tr(zh, "Type a message to your coding agent… (`/` commands, `$` skills)", "输入任务指令，按 Enter 发送…（`/` 快捷命令，`$` 战术技能）")
                    };
                    let _ = dw.child(dwp, kgpui::div(192416).absolute().left(dp(4, dpi)).right(dp(4, dpi)).top(dp(2, dpi)).h(dp(22, dpi))
                        .text_left().foreground(p.faint, dp(13.5, dpi)), ph[..]);
                }
                let _ = dw.child(dwp, kgpui::div(19241).w_full().min_h(dp(52, dpi)).flex_none().px(dp(4, dpi))
                    .text_left().whitespace_normal().foreground(p.ink, dp(14, dpi))
                    .on_click(FLD_FIELD_BASE + FLD_CHAT_INPUT), shown_draft[..]);
            };

            // Row 3: Bottom-Right WeChat Send Bar
            let _ = cp.container(cpp, kgpui::div(19249).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)), "CompSendRow") { ir, irp =>
                let hint = if wb.settings.send_with_cmd_enter {
                    theme::tr(zh, "⌘/Ctrl + Enter to send · ↑/↓ history", "⌘/Ctrl + Enter 发送 · ↑/↓ 历史指令")
                } else {
                    theme::tr(zh, "Enter to send · Shift + Enter newline · ↑/↓ history", "Enter 发送 · Shift + Enter 换行 · ↑/↓ 历史指令")
                };
                let _ = ir.child(irp, kgpui::div(192490).flex_1().px(dp(4, dpi)).text_left().truncate()
                    .foreground(p.faint, dp(11, dpi)), hint);
                if running {
                    let send_lbl: u8[>..] = if bidi_live {
                        theme::tr(zh, "Steer", "插话")
                    } else if has_s && wb.sessions[target_sidx].queued_count > 0 {
                        str(theme::tr(zh, "Queue", "排队"), " ", wb.sessions[target_sidx].queued_count)
                    } else {
                        theme::tr(zh, "Queue", "排队")
                    };
                    let _ = ir.child(irp, kgpui::div(19243).h(dp(28, dpi)).px(dp(12, dpi)).rounded(dp(6, dpi)).flex_none()
                        .bg(kgpui::rgba(if bidi_live { p.primary } else { p.amber_ink }))
                        .foreground(p.on_primary, dp(12, dpi)).font_weight(600)
                        .on_click(ACT_CHAT_SEND), send_lbl[..]);
                    let _ = ir.child(irp, kgpui::div(19242).h(dp(28, dpi)).px(dp(12, dpi)).rounded(dp(6, dpi)).flex_none()
                        .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(12, dpi)).font_weight(600)
                        .on_click(ACT_CHAT_STOP), theme::tr(zh, "Stop", "停止"));
                } else {
                    let has_txt = wb.chat_input.len > 0;
                    let _ = ir.child(irp, kgpui::div(19242).h(dp(28, dpi)).px(dp(16, dpi)).rounded(dp(6, dpi)).flex_none()
                        .bg(kgpui::rgba(if has_txt { p.primary } else { p.tray }))
                        .hover(kgpui::rgba(if has_txt { p.primary_hover } else { p.hover }))
                        .outline(kgpui::rgba(if has_txt { p.primary } else { p.line_strong }), dp(1, dpi))
                        .foreground(if has_txt { p.on_primary } else { p.muted }, dp(12.5, dpi)).font_weight(600)
                        .on_click(ACT_CHAT_SEND), theme::tr(zh, "Send", "发送"));
                }
            };
        };
    };
}

// ---------------------------------------------------------------------------
// Flush Resizable Right Inspector Drawer (Files Multi-Tab, Git Commit/WT/PR, ANSI PTY, K)
// ---------------------------------------------------------------------------

fn render_files_panel(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                      active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = main.container(mp, kgpui::div(19300).row(dp(4, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "FilesTop") { ft, ftp =>
        wk_icon_only(ft, ftp, 19301, true, ACT_FILE_UP, 957, WK_IC_INK, 150, 26.0, 12.5, theme::tr(zh, "Parent dir", "上级目录"), p, dpi);
        wk_icon_only(ft, ftp, 19302, true, ACT_FILE_REFRESH, 917, WK_IC_MUTED, 151, 26.0, 12.5, theme::tr(zh, "Refresh", "刷新"), p, dpi);
        var qdisp: u8[>..] = [];
        let qhas = format_field_text(wb.file_query[..], theme::tr(zh, "Search code (rg)…", "搜索代码 (rg)…"), active_field == FLD_FILE_QUERY, preedit, qdisp);
        let _ = ft.child(ftp, compact_input(19304, FLD_FILE_QUERY, active_field, qhas, 26.0, p, dpi), qdisp[..]);
        let _ = ft.child(ftp, pill_btn(19305, wb.search_active, ACT_FILE_SEARCH, p, dpi), theme::tr(zh, "Find", "搜"));
        if wb.search_active {
            wk_icon_only(ft, ftp, 19306, false, ACT_FILE_SEARCH_CLEAR, 920, WK_IC_MUTED, 152, 24.0, 12.0, "Clear", p, dpi);
        }
    };

    if wb.open_files.len > 0 {
        let _ = main.container(mp, kgpui::div(19309).row(dp(4, dpi)).items_center().w_full().h(dp(26, dpi)).flex_none().overflow_hidden(), "FileTabs") { ftb, ftbp =>
            for ti in wb.open_files.len {
                if ti >= 8 { break; }
                let tab = wb.open_files[ti];
                let is_act = (ti as i32) == wb.active_file_tab;
                var base: u8[..128] = "";
                kcode_workbench::dir_basename(tab.rel_path[..], base);
                let tid = 193070 + ti * 3;
                let _ = ftb.container(ftbp, kgpui::div(tid).row(dp(4, dpi)).items_center().h(dp(24, dpi)).px(dp(7, dpi))
                    .rounded(dp(6, dpi)).flex_none()
                    .bg(kgpui::rgba(if is_act { p.chip } else { p.tray }))
                    .outline(kgpui::rgba(if is_act { p.line_strong } else { p.line }), dp(1, dpi))
                    .on_click(ACT_FILE_TAB_SELECT_BASE + ti), "FileTab") { tb, tbp =>
                    let _ = tb.child(tbp, kgpui::div(tid + 1).max_w(dp(110, dpi)).truncate()
                        .foreground(if is_act { p.strong } else { p.muted }, dp(10.5, dpi)).font_mono()
                        .font_weight(if is_act { 600 } else { 400 }), base[..]);
                    let _ = tb.child(tbp, kgpui::div(tid + 2).w(dp(14, dpi)).h(dp(14, dpi)).rounded(dp(3, dpi))
                        .hover(kgpui::rgba(p.hover)).foreground(p.faint, dp(10.5, dpi))
                        .on_click(ACT_FILE_TAB_CLOSE_BASE + ti), "×");
                };
            }
        };
    }

    let _ = main.container(mp, kgpui::div(19310).column(dp(8, dpi)).flex_1().w_full().overflow_hidden(), "FilesSplit") { sp, spp =>
        let _ = sp.container(spp, kgpui::div(SCROLL_FILES).column(dp(2, dpi)).w_full().h(dp(175, dpi)).flex_none()
            .padding(dp(6, dpi), dp(6, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.card))
            .outline(kgpui::rgba(p.line), dp(1, dpi)).track_scroll().overflow_hidden(), "FileList") { fl, flp =>
            if wb.search_active {
                for i in wb.search_hits.len {
                    if i >= 55 { break; }
                    let h = wb.search_hits[i];
                    let _ = fl.child(flp, kgpui::div(19500000 + i).h(dp(24, dpi)).w_full().px(dp(6, dpi)).rounded(dp(5, dpi)).flex_none()
                        .text_left().truncate().hover(kgpui::rgba(p.hover)).foreground(p.ink, dp(11, dpi)).font_mono()
                        .on_click(ACT_SEARCH_HIT_BASE + i), str(h.file[..], ":", h.line, " ", h.snippet[..]));
                }
                if wb.search_hits.len == 0 {
                    let _ = fl.child(flp, kgpui::div(19312).w_full().h(dp(22, dpi)).text_left().foreground(p.faint, dp(11.5, dpi)),
                        theme::tr(zh, "No matches", "无匹配结果"));
                }
            } else {
                for i in wb.file_entries.len {
                    if i >= 100 { break; }
                    let e = wb.file_entries[i];
                    let active = !e.is_dir && e.rel[..] == wb.open_file_path[..];
                    let label: u8[>..] = if e.is_dir { str("▸ ", e.name[..], "/") } else { str("  ", e.name[..]) };
                    let _ = fl.child(flp, kgpui::div(19510000 + i).h(dp(23, dpi)).w_full().px(dp(6, dpi)).rounded(dp(5, dpi)).flex_none()
                        .text_left().truncate().bg(kgpui::rgba(if active { p.chip } else { p.card }, if active { 1.0 } else { 0.0 }))
                        .hover(kgpui::rgba(p.hover)).foreground(if e.is_dir { p.strong } else { p.ink }, dp(11.5, dpi)).font_mono()
                        .on_click(ACT_FILE_ENTRY_BASE + i), label[..]);
                }
            }
        };
        let _ = sp.container(spp, kgpui::div(19320).column(dp(6, dpi)).flex_1().w_full().padding(dp(8, dpi), dp(8, dpi))
            .rounded(dp(8, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)), "CodePane") { cp, cpp =>
            let _ = cp.container(cpp, kgpui::div(19321).row(dp(5, dpi)).items_center().w_full().h(dp(24, dpi)).flex_none(), "CodeHead") { ch, chp =>
                let title: u8[>..] = if wb.open_file_path.len > 0 { str(wb.open_file_path[..], if wb.open_file_dirty { " *" } else { "" }) }
                    else { theme::tr(zh, "Select a file", "点击上方文件查看") };
                let _ = ch.child(chp, kgpui::div(19322).flex_1().text_left().truncate().foreground(p.strong, dp(11, dpi)).font_weight(600).font_mono(), title[..]);
                if wb.open_file_path.len > 0 {
                    let _ = ch.child(chp, pill_btn(19324, wb.open_file_editing, ACT_FILE_EDIT_TOGGLE, p, dpi),
                        if wb.open_file_editing { theme::tr(zh, "View", "预览") } else { theme::tr(zh, "Edit", "编辑") });
                    if wb.open_file_editing || wb.open_file_dirty {
                        let _ = ch.child(chp, pill_btn(19325, true, ACT_FILE_SAVE, p, dpi), theme::tr(zh, "Save", "保存"));
                    }
                }
            };
            let _ = cp.container(cpp, kgpui::div(SCROLL_CODE_VIEW).column(dp(2, dpi)).flex_1().w_full()
                .padding(dp(8, dpi), dp(6, dpi)).rounded(dp(6, dpi)).bg(kgpui::rgba(theme::code_bg(p.dark)))
                .outline(kgpui::rgba(p.line), dp(1, dpi)).track_scroll().overflow_hidden(), "CodeScroll") { cs, csp =>
                if wb.open_file_path.len == 0 {
                    let _ = cs.child(csp, kgpui::div(19327).w_full().h(dp(22, dpi)).text_left().foreground(p.faint, dp(11.5, dpi)),
                        theme::tr(zh, "Syntax-highlighted viewer.", "纯 K 语法高亮查看器。"));
                } else if wb.open_file_editing {
                    let focused = active_field == FLD_FILE_BODY;
                    let _ = cs.child(csp, kgpui::div(19328).w_full().flex_1().text_left().whitespace_normal()
                        .outline(kgpui::rgba(if focused { p.primary } else { p.line }), dp(1, dpi))
                        .foreground(theme::code_ink(p.dark), dp(11.5, dpi)).font_mono()
                        .on_click(FLD_FIELD_BASE + FLD_FILE_BODY), wb.open_file_body[..]);
                } else {
                    render_highlighted_code_lines(cs, csp, 19550000, wb.open_file_body[..], wb.open_file_lang[..], 200, true, wb.open_file_anchor_line, p, dpi);
                }
            };
        };
    };
}

fn render_diff_lines(parent: kgpui::Elements&, pid: i64, diff_text: const u8[:], p: const theme::Palette&, dpi: f32) {
    let add_fg = if p.dark { theme::hex(0x4ade80) } else { theme::hex(0x15803d) };
    let del_fg = if p.dark { theme::hex(0xf87171) } else { theme::hex(0xb91c1c) };
    let hunk_fg = if p.dark { theme::hex(0x60a5fa) } else { theme::hex(0x1d4ed8) };
    var pos: i64 = 0;
    var ln:  i64 = 0;
    while pos <= diff_text.len && ln < 220 {
        var end = pos;
        while end < diff_text.len && diff_text[end] != '\n' { end += 1; }
        let raw = diff_text[pos..end];
        let fg = if starts_with(raw, "+") && !starts_with(raw, "+++") { add_fg }
            else if starts_with(raw, "-") && !starts_with(raw, "---") { del_fg }
            else if starts_with(raw, "@@") { hunk_fg }
            else if starts_with(raw, "diff ") || starts_with(raw, "+++") || starts_with(raw, "---") { p.strong }
            else { theme::code_ink(p.dark) };
        let disp = if raw.len > 0 { raw } else { " " };
        let _ = parent.child(pid, kgpui::div(19600000 + ln).w_full().min_h(dp(16, dpi)).flex_none()
            .text_left().whitespace_normal().foreground(fg, dp(11, dpi)).font_mono(), disp);
        ln += 1;
        if end >= diff_text.len { break; }
        pos = end + 1;
    }
}

fn render_git_panel(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                    active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = main.container(mp, kgpui::div(19400).row(dp(4, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "GitTop") { gt, gtp =>
        let _ = gt.child(gtp, pill_btn(19401, wb.git_subtab == kcode_model::GIT_TAB_CHANGES, ACT_GIT_SUB_CHANGES, p, dpi),
            str(theme::tr(zh, "Diff", "变更"), " (", wb.git_changes.len, ")"));
        let _ = gt.child(gtp, pill_btn(19402, wb.git_subtab == kcode_model::GIT_TAB_HISTORY, ACT_GIT_SUB_HISTORY, p, dpi), theme::tr(zh, "Log", "历史"));
        let _ = gt.child(gtp, pill_btn(19403, wb.git_subtab == kcode_model::GIT_TAB_BRANCHES, ACT_GIT_SUB_BRANCHES, p, dpi),
            str(theme::tr(zh, "WT", "工作树"), " (", wb.worktrees.len, ")"));
        var pr_lbl: u8[>..] = [];
        pr_lbl.append("PRs");
        if wb.gh_prs.len > 0 { pr_lbl.append(str(" (", wb.gh_prs.len, ")")); }
        let _ = gt.child(gtp, pill_btn(19408, wb.git_subtab == kcode_model::GIT_TAB_PRS, ACT_GIT_SUB_PRS, p, dpi), pr_lbl[..]);
        let _ = gt.child(gtp, kgpui::div(19404).flex_1(), "");
        wk_icon_only(gt, gtp, 19405, true, ACT_GIT_REFRESH, 917, WK_IC_MUTED, 155, 26.0, 12.5, theme::tr(zh, "Refresh", "刷新"), p, dpi);
    };

    if wb.git_subtab == kcode_model::GIT_TAB_BRANCHES {
        let _ = main.container(mp, kgpui::div(19420).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "WtCreateBar") { wb_bar, wbp =>
            var wtdisp: u8[>..] = [];
            let wthas = format_field_text(wb.worktree_branch_input[..], theme::tr(zh, "New branch (e.g. feat/x)", "新工作树分支名"), active_field == FLD_WORKTREE_BRANCH, preedit, wtdisp);
            let _ = wb_bar.child(wbp, compact_input(19421, FLD_WORKTREE_BRANCH, active_field, wthas, 26.0, p, dpi), wtdisp[..]);
            let _ = wb_bar.child(wbp, pill_btn(19422, true, ACT_WT_CREATE, p, dpi), "+ WT");
        };
        let _ = main.container(mp, kgpui::div(SCROLL_WORKTREES).column(dp(6, dpi)).flex_1().w_full()
            .padding(dp(8, dpi), dp(8, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.card))
            .outline(kgpui::rgba(p.line), dp(1, dpi)).track_scroll().overflow_hidden(), "WtList") { wl, wlp =>
            for i in wb.worktrees.len {
                if i >= 16 { break; }
                let wt = wb.worktrees[i];
                let wid_id = 19680000 + i * 8;
                let _ = wl.container(wlp, kgpui::div(wid_id).column(dp(4, dpi)).w_full().flex_none()
                    .padding(dp(8, dpi), dp(7, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.sidebar))
                    .outline(kgpui::rgba(if wt.is_main { p.green_ink } else { p.line_strong }), dp(1, dpi)), "WtCard") { wc, wcp =>
                    let _ = wc.container(wcp, kgpui::div(wid_id + 1).row(dp(5, dpi)).items_center().w_full().h(dp(20, dpi)), "WtHead") { wh, whp =>
                        let _ = wh.child(whp, kgpui::div(wid_id + 2).flex_1().text_left().truncate().foreground(p.strong, dp(12, dpi)).font_weight(700).font_mono(), wt.branch[..]);
                        if wt.is_main {
                            let _ = wh.child(whp, kgpui::div(wid_id + 3).px(dp(5, dpi)).h(dp(16, dpi)).rounded(dp(4, dpi)).flex_none()
                                .bg(kgpui::rgba(p.chip)).foreground(p.green_ink, dp(9.5, dpi)).font_weight(700), "main");
                        }
                        let _ = wh.child(whp, kgpui::div(wid_id + 4).flex_none().foreground(p.faint, dp(10, dpi)).font_mono(), wt.head[..]);
                    };
                    let _ = wc.child(wcp, kgpui::div(wid_id + 5).w_full().h(dp(15, dpi)).text_left().truncate().foreground(p.muted, dp(10.5, dpi)).font_mono(), wt.path[..]);
                    let _ = wc.container(wcp, kgpui::div(wid_id + 6).row(dp(5, dpi)).items_center().w_full().h(dp(25, dpi)), "WtActs") { wa, wap =>
                        let _ = wa.child(wap, pill_btn(wid_id + 7, false, ACT_WT_OPEN_BASE + i, p, dpi), theme::tr(zh, "Switch", "切换"));
                        if !wt.is_main {
                            let _ = wa.child(wap, kgpui::div(19690000 + i).h(dp(25, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                                .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(11, dpi)).font_weight(600)
                                .on_click(ACT_WT_REMOVE_BASE + i), theme::tr(zh, "Remove", "移除"));
                        }
                    };
                };
            }
        };
        return;
    }

    if wb.git_subtab == kcode_model::GIT_TAB_CHANGES {
        let _ = main.container(mp, kgpui::div(194095).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "GitCommitBar") { cb, cbp =>
            var cdisp: u8[>..] = [];
            let chas = format_field_text(wb.git_commit_msg[..], theme::tr(zh, "Commit staged changes…", "输入提交说明 (Commit)…"), active_field == FLD_GIT_COMMIT_MSG, preedit, cdisp);
            let _ = cb.child(cbp, compact_input(194096, FLD_GIT_COMMIT_MSG, active_field, chas, 26.0, p, dpi), cdisp[..]);
            wk_icon_pill(cb, cbp, 194097, wb.git_commit_msg.len > 0, ACT_GIT_COMMIT, 962, 156, theme::tr(zh, "Commit", "提交"), p, dpi);
        };
    } else if wb.git_subtab == kcode_model::GIT_TAB_HISTORY {
        let _ = main.container(mp, kgpui::div(19409).row(dp(5, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none(), "GitHistFilter") { hf, hfp =>
            var gdisp: u8[>..] = [];
            let ghas = format_field_text(wb.git_query[..], theme::tr(zh, "Filter commits…", "筛选提交…"), active_field == FLD_GIT_QUERY, preedit, gdisp);
            let _ = hf.child(hfp, compact_input(19406, FLD_GIT_QUERY, active_field, ghas, 26.0, p, dpi), gdisp[..]);
            let _ = hf.child(hfp, pill_btn(19407, false, ACT_GIT_SEARCH, p, dpi), theme::tr(zh, "Go", "查"));
        };
    }

    let _ = main.container(mp, kgpui::div(19410).column(dp(8, dpi)).flex_1().w_full().overflow_hidden(), "GitSplit") { gs, gsp =>
        let _ = gs.container(gsp, kgpui::div(SCROLL_GIT_LIST).column(dp(2, dpi)).w_full().h(dp(170, dpi)).flex_none()
            .padding(dp(6, dpi), dp(6, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.card))
            .outline(kgpui::rgba(p.line), dp(1, dpi)).track_scroll().overflow_hidden(), "GitList") { gl, glp =>
            if wb.git_subtab == kcode_model::GIT_TAB_CHANGES {
                for i in wb.git_changes.len {
                    if i >= 80 { break; }
                    let ch = wb.git_changes[i];
                    let active = i == wb.selected_change;
                    let rid = 19620000 + i * 4;
                    let _ = gl.container(glp, kgpui::div(rid).row(dp(5, dpi)).items_center().w_full().h(dp(25, dpi)).flex_none()
                        .px(dp(6, dpi)).rounded(dp(5, dpi)).bg(kgpui::rgba(if active { p.chip } else { p.card }, if active { 1.0 } else { 0.0 }))
                        .hover(kgpui::rgba(p.hover)).on_click(ACT_GIT_CHANGE_BASE + i), "GitChRow") { gr, grp =>
                        let col = if ch.untracked { p.green_ink } else if ch.staged { p.primary } else { p.amber_ink };
                        let _ = gr.child(grp, kgpui::div(rid + 1).w(dp(22, dpi)).flex_none().foreground(col, dp(10.5, dpi)).font_weight(700).font_mono(), ch.status[..]);
                        let _ = gr.child(grp, kgpui::div(rid + 2).flex_1().text_left().truncate().foreground(p.ink, dp(11, dpi)).font_mono(), ch.path[..]);
                        let _ = gr.child(grp, kgpui::div(rid + 3).w(dp(18, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none()
                            .bg(kgpui::rgba(p.tray)).hover(kgpui::rgba(p.chip)).foreground(p.strong, dp(11, dpi))
                            .on_click(ACT_GIT_STAGE_BASE + i), if ch.staged { "−" } else { "+" });
                    };
                }
                if wb.git_changes.len == 0 {
                    let _ = gl.child(glp, kgpui::div(19412).w_full().h(dp(22, dpi)).text_left().foreground(p.green_ink, dp(11.5, dpi)),
                        theme::tr(zh, "Working tree clean", "工作区干净"));
                }
            } else if wb.git_subtab == kcode_model::GIT_TAB_PRS {
                for i in wb.gh_prs.len {
                    if i >= 20 { break; }
                    let pr = wb.gh_prs[i];
                    let active = i == wb.selected_pr;
                    var pr_row_txt: u8[>..] = [];
                    pr_row_txt.append(str("#", pr.number, " ", pr.title[..]));
                    if pr.author.len > 0 { pr_row_txt.append(str(" · @", pr.author[..])); }
                    let _ = gl.child(glp, kgpui::div(19660000 + i).h(dp(25, dpi)).w_full().px(dp(6, dpi)).rounded(dp(5, dpi)).flex_none()
                        .text_left().truncate().bg(kgpui::rgba(if active { p.chip } else { p.card }, if active { 1.0 } else { 0.0 }))
                        .hover(kgpui::rgba(p.hover)).foreground(p.ink, dp(11, dpi)).font_mono()
                        .on_click(ACT_GIT_PR_BASE + i), pr_row_txt[..]);
                }
                if wb.gh_prs.len == 0 {
                    let msg: u8[>..] = if wb.gh_pr_err.len > 0 { wb.gh_pr_err[..] }
                        else { theme::tr(zh, "No open pull requests", "当前仓库暂无打开的 Pull Request") };
                    let _ = gl.child(glp, kgpui::div(19413).w_full().min_h(dp(22, dpi)).text_left().whitespace_normal()
                        .foreground(p.faint, dp(11, dpi)), msg[..]);
                }
            } else {
                for i in wb.git_commits.len {
                    if i >= 60 { break; }
                    let c = wb.git_commits[i];
                    let active = i == wb.selected_commit;
                    let _ = gl.child(glp, kgpui::div(19650000 + i).h(dp(25, dpi)).w_full().px(dp(6, dpi)).rounded(dp(5, dpi)).flex_none()
                        .text_left().truncate().bg(kgpui::rgba(if active { p.chip } else { p.card }, if active { 1.0 } else { 0.0 }))
                        .hover(kgpui::rgba(p.hover)).foreground(p.ink, dp(11, dpi)).font_mono()
                        .on_click(ACT_GIT_COMMIT_BASE + i), str(c.hash[..], " ", c.subject[..]));
                }
            }
        };
        let _ = gs.container(gsp, kgpui::div(SCROLL_GIT_DIFF).column(dp(2, dpi)).flex_1().w_full()
            .padding(dp(10, dpi), dp(8, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(theme::code_bg(p.dark)))
            .outline(kgpui::rgba(p.line), dp(1, dpi)).track_scroll().overflow_hidden(), "GitDiff") { gd, gdp =>
            if wb.git_diff_text.len > 0 { render_diff_lines(gd, gdp, wb.git_diff_text[..], p, dpi); }
            else {
                let _ = gd.child(gdp, kgpui::div(19415).w_full().h(dp(22, dpi)).text_left().foreground(p.faint, dp(11.5, dpi)),
                    theme::tr(zh, "Select a file or commit to view diff.", "点击上方文件查看彩色 Diff。"));
            }
        };
    };
}

fn render_ansi_terminal_lines(to: kgpui::Elements&, top: i64, body: const u8[:], dpi: f32) {
    var plain: u8[>..] = [];
    var aspans: kcode_model::AnsiSpan[>..] = [];
    var hspans: kgpui::TextHighlight[>..] = [];
    var pos: i64 = 0;
    var ln: i64 = 0;
    while pos <= body.len && ln < 180 {
        var end = pos;
        while end < body.len && body[end] != '\n' { end += 1; }
        let raw_ln = body[pos..end];
        kcode_model::parse_ansi_sgr_line(raw_ln, plain, aspans);
        if plain.len == 0 { plain.push(' '); }
        hspans.clear();
        for sp in aspans {
            if sp.start >= 0 && sp.end > sp.start && sp.end <= plain.len {
                let col = ansi_fg_color(sp.fg_code, sp.bold, sp.dim);
                let style = kgpui::HighlightStyle { has_color: true, color: col, weight: if sp.bold { 700 } else { 0 }, .. };
                hspans.push(kgpui::TextHighlight { sp.start, sp.end, style });
            }
        }
        let cel = to.child(top, kgpui::div(195100 + ln).w_full().min_h(dp(16, dpi)).flex_none()
            .text_left().whitespace_normal().foreground(theme::hex(0xe5e7eb), dp(11.5, dpi)).font_mono(), plain[..]);
        if hspans.len > 0 && kgpui::valid_highlights(plain[..], hspans[..]) {
            let _ = to.styled_text(cel, hspans[..]);
        }
        ln += 1;
        if end >= body.len { break; }
        pos = end + 1;
    }
}

fn render_terminal_panel(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                         active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = main.container(mp, kgpui::div(19500).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "TermTop") { tt, ttp =>
        let pty_lbl: u8[>..] = if wb.pty.alive { str("PTY ● ", wb.pty.rows, "×", wb.pty.cols) } else { "PTY ○" };
        let _ = tt.child(ttp, kgpui::div(19507).px(dp(6, dpi)).h(dp(22, dpi)).rounded(dp(5, dpi)).flex_none()
            .bg(kgpui::rgba(p.chip)).foreground(if wb.pty.alive { p.green_ink } else { p.muted }, dp(10, dpi)).font_weight(700).font_mono(), pty_lbl[..]);
        let _ = tt.child(ttp, kgpui::div(19501).flex_1().text_left().truncate().foreground(p.muted, dp(10.5, dpi)).font_mono(), wb.terminal_cwd[..]);
        let _ = tt.child(ttp, kgpui::div(19505).h(dp(24, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
            .bg(kgpui::rgba(if wb.pty.alive || wb.term_proc.running { p.danger } else { p.tray }))
            .foreground(if wb.pty.alive || wb.term_proc.running { p.on_primary } else { p.muted }, dp(10.5, dpi)).font_weight(600)
            .on_click(ACT_TERM_CTRL_C), "Ctrl-C");
        wk_icon_only(tt, ttp, 19508, true, ACT_TERM_RESTART_PTY, 917, WK_IC_MUTED, 157, 24.0, 12.0, theme::tr(zh, "Restart PTY", "重启 PTY"), p, dpi);
        wk_icon_only(tt, ttp, 19506, true, ACT_TERM_CLEAR, 964, WK_IC_MUTED, 158, 24.0, 12.0, theme::tr(zh, "Clear", "清屏"), p, dpi);
    };
    let _ = main.container(mp, kgpui::div(SCROLL_TERMINAL).column(dp(1, dpi)).flex_1().w_full()
        .padding(dp(10, dpi), dp(8, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(theme::hex(0x111318)))
        .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).track_scroll().overflow_hidden(), "TermOut") { to, top =>
        let body: u8[>..] = if wb.terminal_output.len > 0 { wb.terminal_output[..] }
            else { theme::tr(zh, "Interactive POSIX PTY ready (ANSI 16-color).\n", "交互式 POSIX PTY 终端已就绪（支持 ANSI 16 色）。\n") };
        render_ansi_terminal_lines(to, top, body[..], dpi);
    };
    let _ = main.container(mp, kgpui::div(19530).row(dp(5, dpi)).items_center().w_full().h(dp(34, dpi)).flex_none(), "TermInput") { ti, tip =>
        let _ = ti.child(tip, kgpui::div(19531).w(dp(14, dpi)).flex_none().foreground(p.green_ink, dp(13, dpi)).font_weight(700).font_mono(), "$");
        var tdisp: u8[>..] = [];
        let thas = format_field_text(wb.terminal_input[..], theme::tr(zh, "Shell command…", "输入命令…"), active_field == FLD_TERMINAL, preedit, tdisp);
        let _ = ti.child(tip, compact_input(19532, FLD_TERMINAL, active_field, thas, 30.0, p, dpi), tdisp[..]);
        let _ = ti.child(tip, pill_btn(19533, true, ACT_TERM_RUN, p, dpi), theme::tr(zh, "Run", "执行"));
    };
}

fn render_toolchain_panel(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                          active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = main.container(mp, kgpui::div(19800).row(dp(6, dpi)).w_full().h(dp(56, dpi)).flex_none(), "TcCards") { row, rp =>
        let _ = row.container(rp, kgpui::div(19801).column(dp(2, dpi)).flex_1().padding(dp(8, dpi), dp(6, dpi))
            .rounded(dp(8, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)), "TcCard1") { c, cp =>
            let _ = c.child(cp, kgpui::div(19802).w_full().text_left().foreground(p.muted, dp(10, dpi)),
                if wb.env.k_lsp_available { "K · k lsp ready" } else { "K Compiler" });
            let ver: u8[>..] = if wb.env.k_available { wb.env.k_version[..] } else { theme::tr(zh, "Not found", "未安装") };
            let _ = c.child(cp, kgpui::div(19803).w_full().text_left().truncate().foreground(if wb.env.k_available { p.green_ink } else { p.danger }, dp(12, dpi)).font_weight(700).font_mono(), ver[..]);
        };
        let _ = row.container(rp, kgpui::div(19807).column(dp(2, dpi)).flex_1().padding(dp(8, dpi), dp(6, dpi))
            .rounded(dp(8, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)), "TcCard3") { c, cp =>
            let _ = c.child(cp, kgpui::div(19808).w_full().text_left().foreground(p.muted, dp(10, dpi)), theme::tr(zh, "Last Proof / Gate", "最近结果"));
            let res_txt: u8[>..] = if wb.toolchain_proc.running { theme::tr(zh, "Running…", "执行中…") }
                else if wb.verify_summary.parsed {
                    str(if wb.verify_summary.passed { "PASS " } else { "FAIL " }, wb.verify_summary.smt_verified + wb.verify_summary.compiler_proved, "/", wb.verify_summary.obligations)
                } else if wb.toolchain_done {
                    if wb.toolchain_exit == 0 { "PASS (0)" } else { str("FAIL (", wb.toolchain_exit, ")") }
                } else { theme::tr(zh, "Idle", "空闲") };
            let rcol = if wb.toolchain_proc.running { p.amber_ink }
                else if wb.toolchain_done && wb.toolchain_exit == 0 && (!wb.verify_summary.parsed || wb.verify_summary.passed) { p.green_ink }
                else if wb.toolchain_done { p.danger } else { p.muted };
            let _ = c.child(cp, kgpui::div(19809).w_full().text_left().truncate().foreground(rcol, dp(12, dpi)).font_weight(700).font_mono(), res_txt[..]);
        };
    };
    let _ = main.container(mp, kgpui::div(19810).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "TcBar") { tb, tbp =>
        var edisp: u8[>..] = [];
        let ehas = format_field_text(wb.verify_entry[..], "main.k", active_field == FLD_VERIFY_ENTRY, preedit, edisp);
        let _ = tb.child(tbp, compact_input(19811, FLD_VERIFY_ENTRY, active_field, ehas, 26.0, p, dpi), edisp[..]);
        let _ = tb.child(tbp, pill_btn(19812, false, ACT_TC_CHECK, p, dpi), "check");
        let _ = tb.child(tbp, pill_btn(19813, true, ACT_TC_VERIFY, p, dpi), "verify");
        let _ = tb.child(tbp, pill_btn(19814, false, ACT_TC_TEST, p, dpi), "test");
        let _ = tb.child(tbp, pill_btn(19815, false, ACT_TC_BUILD, p, dpi), "build");
    };
    let _ = main.container(mp, kgpui::div(SCROLL_TOOLCHAIN).column(dp(2, dpi)).flex_1().w_full()
        .padding(dp(10, dpi), dp(8, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(theme::hex(0x111318)))
        .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).track_scroll().overflow_hidden(), "TcConsole") { tc, tcp =>
        let body: u8[>..] = if wb.toolchain_output.len > 0 { wb.toolchain_output[..] }
            else { theme::tr(zh, "Run `k check`, `k verify --solver builtin --stats`, `k test`, or `k build`.\n", "点击上方按钮直接运行真实 `k check` / `k verify` / `k test` / `k build`。\n") };
        let _ = tc.child(tcp, kgpui::div(19820).w_full().text_left().whitespace_normal()
            .foreground(theme::hex(0xe5e7eb), dp(11, dpi)).font_mono(), body[..]);
    };
}

fn render_inspector_drawer(root: kgpui::Elements&, rp: i64, wb: const kcode_workbench::Workbench&,
                           active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let w_dp = kcode_model::clamp_inspector_width(wb.inspector_width as! i64) as f32;
    let split_hot = wb.hover_inspector_split || wb.resizing_inspector;
    let _ = root.container(rp, kgpui::div(19095).relative().column(dp(8, dpi)).w(dp(w_dp, dpi)).h_full().flex_none()
        .overflow_hidden().padding(dp(10, dpi), dp(10, dpi)).bg(kgpui::rgba(p.sidebar)), "InspectorDrawer") { dr, drp =>
        let _ = dr.child(drp, kgpui::div(INSPECTOR_SPLITTER_ID).absolute().left(0).top(0)
            .w(dp(if split_hot { 2 } else { 1 }, dpi)).h_full()
            .bg(kgpui::rgba(if split_hot { p.primary } else { p.line })), "");

        let _ = dr.container(drp, kgpui::div(19096).row(dp(4, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none(), "DrawerTabs") { dt, dtp =>
            wk_icon_pill(dt, dtp, 19091, wb.inspector_tab == kcode_model::TAB_GIT, ACT_TAB_BASE + kcode_model::TAB_GIT, 951, 141, theme::tr(zh, "Diff", "变更"), p, dpi);
            wk_icon_pill(dt, dtp, 19092, wb.inspector_tab == kcode_model::TAB_FILES, ACT_TAB_BASE + kcode_model::TAB_FILES, 947, 142, theme::tr(zh, "Files", "文件"), p, dpi);
            wk_icon_pill(dt, dtp, 19093, wb.inspector_tab == kcode_model::TAB_TERMINAL, ACT_TAB_BASE + kcode_model::TAB_TERMINAL, 948, 143, "PTY", p, dpi);
            wk_icon_pill(dt, dtp, 19094, wb.inspector_tab == kcode_model::TAB_TOOLCHAIN, ACT_TAB_BASE + kcode_model::TAB_TOOLCHAIN, 904, 144, "K", p, dpi);
            let _ = dt.child(dtp, kgpui::div(19097).flex_1(), "");
            wk_icon_only(dt, dtp, 19098, false, ACT_DRAWER_TOGGLE, 920, WK_IC_MUTED, 145, 24.0, 12.0, theme::tr(zh, "Close", "收起"), p, dpi);
        };
        if wb.inspector_tab == kcode_model::TAB_FILES { render_files_panel(dr, drp, wb, active_field, preedit, zh, p, dpi); }
        else if wb.inspector_tab == kcode_model::TAB_TERMINAL { render_terminal_panel(dr, drp, wb, active_field, preedit, zh, p, dpi); }
        else if wb.inspector_tab == kcode_model::TAB_TOOLCHAIN { render_toolchain_panel(dr, drp, wb, active_field, preedit, zh, p, dpi); }
        else { render_git_panel(dr, drp, wb, active_field, preedit, zh, p, dpi); }
    };
}

// ---------------------------------------------------------------------------
// Flush KCode 7-Page Settings + Visual 7-Billet Topology
// ---------------------------------------------------------------------------

fn render_billet_card(parent: kgpui::Elements&, pid: i64, role: i32, wb: const kcode_workbench::Workbench&,
                      zh: bool, p: const theme::Palette&, dpi: f32) {
    let res = kcode_workbench::resolve_billet_for_wb(wb, role);
    let st_col = if res.status == kcode_model::BILLET_STATUS_CUSTOM { p.primary }
        else if res.status == kcode_model::BILLET_STATUS_AUTO { p.green_ink }
        else if res.status == kcode_model::BILLET_STATUS_FALLBACK { p.amber_ink }
        else { p.danger };
    let cid = 19700 + role * 10;
    let editing = wb.open_popover == kcode_workbench::POP_BILLET_EDIT && wb.popover_target_idx == role;
    let _ = parent.container(pid, kgpui::div(cid).column(dp(4, dpi)).flex_1().padding(dp(10, dpi), dp(8, dpi))
        .rounded(dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p))).hover(kgpui::rgba(p.hover))
        .outline(kgpui::rgba(if editing { p.primary } else { p.line_strong }), dp(if editing { 1.5 } else { 1.0 }, dpi))
        .on_click(ACT_BILLET_EDIT_BASE + role), "BilletCard") { bc, bcp =>
        let _ = bc.container(bcp, kgpui::div(cid + 1).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi)), "BilletHead") { bh, bhp =>
            let _ = bh.child(bhp, kgpui::div(cid + 2).w(dp(20, dpi)).h(dp(20, dpi)).rounded(dp(5, dpi)).flex_none()
                .bg(kgpui::rgba(p.primary)).foreground(p.on_primary, dp(11, dpi)).font_weight(700), kcode_model::billet_code(role));
            let _ = bh.child(bhp, kgpui::div(cid + 3).flex_1().text_left().truncate().foreground(p.strong, dp(12, dpi)).font_weight(600),
                kcode_model::billet_name(role, zh));
            let _ = bh.child(bhp, kgpui::div(cid + 4).px(dp(5, dpi)).h(dp(17, dpi)).rounded(dp(4, dpi)).flex_none()
                .bg(kgpui::rgba(p.tray)).foreground(st_col, dp(9.5, dpi)).font_weight(600), kcode_model::billet_status_label(res.status, zh));
            let _ = bh.child(bhp, kgpui::div(cid + 7).px(dp(6, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none()
                .bg(kgpui::rgba(p.chip)).hover(kgpui::rgba(p.hover))
                .foreground(p.strong, dp(10, dpi)).font_weight(600)
                .on_click(ACT_BILLET_DISPATCH_BASE + role), theme::tr(zh, "Dispatch", "派发"));
        };
        let _ = bc.child(bcp, kgpui::div(cid + 5).w_full().h(dp(15, dpi)).text_left().truncate()
            .foreground(p.muted, dp(10.5, dpi)).font_mono(), kcode_model::billet_policy_label(role, zh));
        var h_lbl: u8[>..] = [];
        if res.harness == kcode_model::HARNESS_AUTO {
            h_lbl.append(theme::tr(zh, "No agent installed", "未检测到可用智能体"));
        } else {
            h_lbl.append(kcode_model::harness_label(res.harness));
            if wb.billet_models[role].model.len > 0 {
                h_lbl.append(" · ");
                h_lbl.append(wb.billet_models[role].model[..]);
            } else if wb.billet_overrides[role] == kcode_model::HARNESS_AUTO {
                h_lbl.append(" (Auto)");
            }
        }
        let _ = bc.child(bcp, kgpui::div(cid + 6).w_full().h(dp(16, dpi)).text_left().truncate()
            .foreground(p.ink, dp(11, dpi)).font_weight(500), h_lbl[..]);
    };
}

fn render_topology_connector(sc: kgpui::Elements&, scp: i64, id: i64, p: const theme::Palette&, dpi: f32) {
    let _ = sc.container(scp, kgpui::div(id).column(0).items_center().w_full().h(dp(14, dpi)).flex_none(), "TopoConn") { cn, cnp =>
        let _ = cn.child(cnp, kgpui::div(id + 1).w(dp(1.5, dpi)).h(dp(7, dpi)).bg(kgpui::rgba(p.line_strong)), "");
        let _ = cn.child(cnp, kgpui::div(id + 2).w(dp(280, dpi)).h(dp(1.5, dpi)).bg(kgpui::rgba(p.line_strong)), "");
        let _ = cn.container(cnp, kgpui::div(id + 3).row(0).w(dp(280, dpi)).h(dp(6, dpi)), "TopoLegs") { lg, lgp =>
            let _ = lg.child(lgp, kgpui::div(id + 4).w(dp(1.5, dpi)).h_full().bg(kgpui::rgba(p.line_strong)), "");
            let _ = lg.child(lgp, kgpui::div(id + 5).flex_1(), "");
            let _ = lg.child(lgp, kgpui::div(id + 6).w(dp(1.5, dpi)).h_full().bg(kgpui::rgba(p.line_strong)), "");
        };
    };
}

fn render_settings_view(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                        active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = main.container(mp, kgpui::div(19607).row(dp(8, dpi)).items_center().w_full().h(dp(47, dpi)).flex_none()
        .px(dp(14, dpi)).bg(kgpui::rgba(p.card)), "SettingsTop") { st, stp =>
        if wb.sidebar_collapsed {
            wk_icon_only(st, stp, 196070, false, ACT_SIDEBAR_COLLAPSE, 941, WK_IC_MUTED, 146, 26.0, 14.0, theme::tr(zh, "Expand sidebar", "展开侧栏"), p, dpi);
        }
        wk_icon_chip(st, stp, 19608, false, ACT_SETTINGS_TOGGLE, 923, 147, theme::tr(zh, "Back to chat", "返回对话"), p, dpi);
        let _ = st.child(stp, kgpui::div(19609).flex_1().text_left().foreground(p.strong, dp(14.5, dpi)).font_weight(600),
            theme::tr(zh, "Work Settings", "工作区设置"));
    };
    let _ = main.child(mp, kgpui::div(19610).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");

    let sq = trim(wb.settings_query[..]);
    let _ = main.container(mp, kgpui::div(19611).row(0).flex_1().w_full().overflow_hidden(), "SettingsBody") { sb, sbp =>
        let _ = sb.container(sbp, kgpui::div(19612).column(dp(4, dpi)).w(dp(186, dpi)).h_full().flex_none()
            .padding(dp(10, dpi), dp(10, dpi)).bg(kgpui::rgba(p.sidebar)), "SetNav") { sn, snp =>
            var sdisp: u8[>..] = [];
            let shas = format_field_text(wb.settings_query[..], theme::tr(zh, "Search settings…", "搜索设置…"), active_field == FLD_SETTINGS_SEARCH, preedit, sdisp);
            let _ = sn.child(snp, compact_input(19614, FLD_SETTINGS_SEARCH, active_field, shas, 26.0, p, dpi).mb(dp(4, dpi)).flex_none(), sdisp[..]);
            let tab_icons: i64[7] = [946, 953, 944, 949, 962, 947, 945];
            for ti in kcode_model::SET_TAB_COUNT {
                let lbl = kcode_model::settings_tab_label(ti, zh);
                if sq.len > 0 && find(lbl, sq) < 0 { continue; }
                let on = wb.settings_tab == ti;
                let _ = sn.container(snp, kgpui::div(19620 + ti).row(dp(8, dpi)).items_center().h(dp(32, dpi)).w_full()
                    .px(dp(9, dpi)).rounded(dp(7, dpi))
                    .bg(kgpui::rgba(if on { p.chip } else { p.sidebar }, if on { 1.0 } else { 0.0 }))
                    .hover(kgpui::rgba(p.hover)).on_click(ACT_SET_TAB_BASE + ti), "SetTabRow") { tr, trp =>
                    wk_icon(tr, trp, tab_icons[ti], if on { WK_IC_INK } else { WK_IC_MUTED }, 160 + ti, 13.5, dpi);
                    let _ = tr.child(trp, kgpui::div(196200 + ti).flex_1().text_left().truncate()
                        .foreground(if on { p.strong } else { p.muted }, dp(12.5, dpi))
                        .font_weight(if on { 600 } else { 500 }), lbl);
                };
            }
        };
        let _ = sb.child(sbp, kgpui::div(19613).w(dp(1, dpi)).h_full().flex_none().bg(kgpui::rgba(p.line)), "");

        let _ = sb.container(sbp, kgpui::div(SCROLL_ORCHESTRATION).column(0).items_center().flex_1().h_full()
            .padding(dp(20, dpi), dp(18, dpi)).track_scroll().overflow_hidden(), "SetPage") { so, sop =>
            let _ = so.container(sop, kgpui::div(19615).column(dp(10, dpi)).w_full().max_w(dp(580, dpi)), "SetCol") { sc, scp =>

                if wb.settings_tab == kcode_model::SET_TAB_GENERAL {
                    let _ = sc.child(scp, kgpui::div(19630).w_full().text_left().foreground(p.strong, dp(15, dpi)).font_weight(700),
                        theme::tr(zh, "General & Git Preferences", "通用与 Git 偏好设置"));
                    render_toggle_row(sc, scp, 19830, theme::tr(zh, "Send with Cmd/Ctrl + Enter", "使用 ⌘/Ctrl + Enter 发送"),
                        theme::tr(zh, "Enter inserts a newline; Cmd/Ctrl + Enter sends the prompt.", "开启后回车换行，⌘/Ctrl + Enter 发送指令。"), wb.settings.send_with_cmd_enter, ACT_SETTING_TOGGLE_BASE + 0, p, dpi);
                    render_toggle_row(sc, scp, 19836, theme::tr(zh, "Compact thread list", "紧凑会话列表模式"),
                        theme::tr(zh, "Fit more agent threads in the sidebar.", "缩小侧边栏会话行高，一屏显示更多对话。"), wb.settings.compact_mode, ACT_SETTING_TOGGLE_BASE + 1, p, dpi);
                    render_toggle_row(sc, scp, 19842, theme::tr(zh, "Escape stops running agent", "按 Esc 停止当前智能体"),
                        theme::tr(zh, "Press Esc to interrupt an active turn.", "运行中按 Esc 快速发送中断信号。"), wb.settings.escape_stops_run, ACT_SETTING_TOGGLE_BASE + 2, p, dpi);
                    render_toggle_row(sc, scp, 19848, theme::tr(zh, "Keep agents running after quit", "退出后保持后台运行"),
                        theme::tr(zh, "Keep background agent tasks alive when window closes.", "关闭窗口时不立即终止未完成的后台任务。"), wb.settings.keep_running_after_quit, ACT_SETTING_TOGGLE_BASE + 3, p, dpi);
                    render_toggle_row(sc, scp, 19854, theme::tr(zh, "Git commit credit (Co-Authored-By)", "Git 提交保留智能体署名"),
                        theme::tr(zh, "Allow coding agents to include attribution trailers in commits.", "允许智能体提交代码时附带协作署名。"), wb.settings.commit_credit, ACT_SETTING_TOGGLE_BASE + 4, p, dpi);
                    render_toggle_row(sc, scp, 19860, theme::tr(zh, "Desktop completion notifications", "任务完成桌面通知"),
                        theme::tr(zh, "Notify when background agent turns finish or need approval.", "后台会话完成或需要审批时发送提醒。"), wb.settings.desktop_notifications, ACT_SETTING_TOGGLE_BASE + 5, p, dpi);
                    render_toggle_row(sc, scp, 19866, theme::tr(zh, "Sound chimes", "完成提示音效"),
                        theme::tr(zh, "Play a subtle sound on completion or tool approval request.", "任务完成或弹出审批请求时播放提示音。"), wb.settings.sound_chimes, ACT_SETTING_TOGGLE_BASE + 6, p, dpi);

                    let _ = sc.container(scp, kgpui::div(19872).column(dp(6, dpi)).w_full().flex_none()
                        .padding(dp(14, dpi), dp(10, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p))).outline(kgpui::rgba(p.line), dp(1, dpi)), "WtDirBox") { wd, wdp =>
                        let _ = wd.child(wdp, kgpui::div(19873).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(600),
                            theme::tr(zh, "Custom Git Worktrees Directory", "Git Worktrees 自定义目录"));
                        var wddisp: u8[>..] = [];
                        let wdhas = format_field_text(wb.settings.worktree_custom_dir[..], "~/.kcode/worktrees (default)", active_field == FLD_WT_CUSTOM_DIR, preedit, wddisp);
                        let _ = wd.child(wdp, compact_input(19874, FLD_WT_CUSTOM_DIR, active_field, wdhas, 28.0, p, dpi), wddisp[..]);
                    };

                } else if wb.settings_tab == kcode_model::SET_TAB_PROVIDERS {
                    let _ = sc.container(scp, kgpui::div(19631).row(dp(8, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none(), "ProvHead") { ph, php =>
                        let _ = ph.child(php, kgpui::div(19632).flex_1().text_left().foreground(p.strong, dp(15, dpi)).font_weight(700),
                            theme::tr(zh, "Local Coding Agents & Engine Settings", "本地编程智能体与引擎设置"));
                        wk_icon_pill(ph, php, 19633, false, ACT_REPROBE_ENV, 917, 170, theme::tr(zh, "Re-Probe", "重新检测"), p, dpi);
                    };
                    for h in kcode_model::HARNESS_COUNT {
                        let hi = h as i32;
                        let info = wb.env.harnesses[h];
                        let hid = 198800 + h * 10;
                        let _ = sc.container(scp, kgpui::div(hid).row(dp(10, dpi)).items_center().w_full().h(dp(44, dpi)).flex_none()
                            .px(dp(12, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p))).outline(kgpui::rgba(p.line), dp(1, dpi)), "ProvRow") { pr, prp =>
                            let _ = pr.child(prp, kgpui::div(hid + 1).w(dp(26, dpi)).h(dp(26, dpi)).rounded(dp(7, dpi)).flex_none()
                                .bg(kgpui::rgba(if info.available { p.primary } else { p.tray }))
                                .foreground(if info.available { p.on_primary } else { p.muted }, dp(10.5, dpi)).font_weight(700), harness_avatar_code(hi));
                            let _ = pr.container(prp, kgpui::div(hid + 2).column(dp(1, dpi)).flex_1().overflow_hidden(), "PrInfo") { pi, pip =>
                                let _ = pi.child(pip, kgpui::div(hid + 3).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(600), kcode_model::harness_label(hi));
                                let detail: u8[>..] = if info.available && info.version.len > 0 { str(info.version[..], " · ", info.executable[..]) }
                                    else if info.available { info.executable[..] }
                                    else { theme::tr(zh, "Not installed on this machine", "本机未检测到此 CLI") };
                                let _ = pi.child(pip, kgpui::div(hid + 4).w_full().text_left().truncate().foreground(if info.available { p.green_ink } else { p.faint }, dp(11, dpi)).font_mono(), detail[..]);
                            };
                        };
                    }
                    render_toggle_row(sc, scp, 19910, theme::tr(zh, "Native Subagents", "原生子智能体（Native Subagents）"),
                        theme::tr(zh, "Allow harnesses to spawn native subagents during complex tasks.", "允许智能体在复杂任务中拉起原生子智能体协作。"), wb.settings.native_subagents, ACT_SETTING_TOGGLE_BASE + 7, p, dpi);
                    render_toggle_row(sc, scp, 19916, theme::tr(zh, "Code Mode", "代码优先模式（Code Mode）"),
                        theme::tr(zh, "Prioritize concise patch & verification workflows over long prose.", "优先以精准改码与验证闭环推进任务。"), wb.settings.code_mode, ACT_SETTING_TOGGLE_BASE + 8, p, dpi);
                    render_toggle_row(sc, scp, 19922, theme::tr(zh, "KCode MCP Only (strict)", "仅使用 KCode 托管 MCP（严格模式）"),
                        theme::tr(zh, "Pass --strict-mcp-config to Claude so only KCode MCP servers load.", "启动 Claude 时传入 --strict-mcp-config，隔离外部 MCP。"), wb.settings.kcode_mcp_only, ACT_SETTING_TOGGLE_BASE + 9, p, dpi);

                    let _ = sc.container(scp, kgpui::div(19928).row(dp(6, dpi)).items_center().w_full().h(dp(34, dpi)).flex_none(), "DefRow") { dr, drp =>
                        let _ = dr.child(drp, kgpui::div(19929).flex_none().foreground(p.muted, dp(12, dpi)), theme::tr(zh, "New chat defaults:", "新会话默认:"));
                        let _ = dr.child(drp, pill_btn(19930, false, ACT_DEF_ACCESS_CYCLE, p, dpi), kcode_model::access_mode_label(wb.settings.default_access_mode, zh));
                        let _ = dr.child(drp, pill_btn(19931, false, ACT_DEF_EFFORT_CYCLE, p, dpi), kcode_model::effort_label(wb.settings.default_effort, zh));
                        let _ = dr.child(drp, pill_btn(19932, wb.settings.default_k_first, ACT_DEF_KFIRST_TOGGLE, p, dpi), "K-First");
                    };
                    let _ = sc.container(scp, kgpui::div(19222).row(dp(6, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "CustomCfg") { cc, ccp =>
                        var exdisp: u8[>..] = [];
                        let exhas = format_field_text(wb.custom_exec[..], theme::tr(zh, "Custom CLI path", "自定义 CLI 路径"), active_field == FLD_CUSTOM_EXEC, preedit, exdisp);
                        let _ = cc.child(ccp, compact_input(19223, FLD_CUSTOM_EXEC, active_field, exhas, 28.0, p, dpi), exdisp[..]);
                        var ardisp: u8[>..] = [];
                        let arhas = format_field_text(wb.custom_args[..], theme::tr(zh, "Extra args", "附加参数"), active_field == FLD_CUSTOM_ARGS, preedit, ardisp);
                        let _ = cc.child(ccp, compact_input(19224, FLD_CUSTOM_ARGS, active_field, arhas, 28.0, p, dpi), ardisp[..]);
                        var modisp: u8[>..] = [];
                        let mohas = format_field_text(wb.model_input[..], theme::tr(zh, "Model override", "指定模型"), active_field == FLD_MODEL, preedit, modisp);
                        let _ = cc.child(ccp, compact_input(19225, FLD_MODEL, active_field, mohas, 28.0, p, dpi), modisp[..]);
                    };

                } else if wb.settings_tab == kcode_model::SET_TAB_ORCHESTRATION {
                    let _ = sc.container(scp, kgpui::div(19600).row(dp(8, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none(), "OrchHead") { oh, ohp =>
                        let _ = oh.child(ohp, kgpui::div(196001).flex_1().text_left().foreground(p.strong, dp(15, dpi)).font_weight(700),
                            theme::tr(zh, "7-Billet Command Orchestration", "7 岗位多智能体指挥拓扑"));
                        let _ = oh.child(ohp, pill_btn(196002, false, ACT_BILLET_RESET_ALL, p, dpi), theme::tr(zh, "Reset All Auto", "全部重置自动"));
                    };

                    if wb.open_popover == kcode_workbench::POP_BILLET_EDIT && kcode_model::valid_billet(wb.popover_target_idx as i32) {
                        let erole = wb.popover_target_idx as i32;
                        let cur_ov = wb.billet_overrides[erole];
                        let _ = sc.container(scp, kgpui::div(196050).column(dp(6, dpi)).w_full().flex_none()
                            .padding(dp(12, dpi), dp(10, dpi)).rounded(dp(10, dpi)).bg(kgpui::rgba(p.sidebar))
                            .outline(kgpui::rgba(p.primary), dp(1.5, dpi)), "BilletEditModal") { bm, bmp =>
                            let _ = bm.container(bmp, kgpui::div(196051).row(dp(6, dpi)).items_center().w_full().h(dp(22, dpi)), "BmHdr") { bh, bhp =>
                                let _ = bh.child(bhp, kgpui::div(196052).flex_1().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(700),
                                    str("[", kcode_model::billet_code(erole), "] ", kcode_model::billet_name(erole, zh), " · ", theme::tr(zh, "Edit Binding", "编辑岗位绑定")));
                                wk_icon_only(bh, bhp, 196053, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 225, 20.0, 11.0, "Close", p, dpi);
                            };
                            let _ = bm.container(bmp, kgpui::div(196054).row(dp(4, dpi)).items_center().w_full().h(dp(28, dpi)).overflow_hidden(), "BmHarnesses") { bh2, bh2p =>
                                let _ = bh2.child(bh2p, pill_btn(196055, cur_ov == kcode_model::HARNESS_AUTO, ACT_BILLET_MODAL_HARNESS_BASE, p, dpi), "Auto");
                                for h in 4 {
                                    let _ = bh2.child(bh2p, pill_btn(196056 + h, cur_ov == (h as i32), ACT_BILLET_MODAL_HARNESS_BASE + 1 + h, p, dpi),
                                        kcode_model::harness_label(h as i32));
                                }
                            };
                            let _ = bm.container(bmp, kgpui::div(196061).row(dp(5, dpi)).items_center().w_full().h(dp(28, dpi)), "BmModel") { bm2, bm2p =>
                                var bdisp: u8[>..] = [];
                                let bhas = format_field_text(wb.billet_model_input[..], theme::tr(zh, "Optional billet model (e.g. claude-opus-4-6)", "可选岗位专属模型 ID…"), active_field == FLD_BILLET_MODEL, preedit, bdisp);
                                let _ = bm2.child(bm2p, compact_input(196062, FLD_BILLET_MODEL, active_field, bhas, 26.0, p, dpi), bdisp[..]);
                                let _ = bm2.child(bm2p, pill_btn(196063, true, ACT_BILLET_MODAL_SAVE, p, dpi), theme::tr(zh, "Save", "保存"));
                                let _ = bm2.child(bm2p, pill_btn(196064, false, ACT_BILLET_MODAL_RESET, p, dpi), theme::tr(zh, "Reset", "重置"));
                            };
                        };
                    }

                    let _ = sc.container(scp, kgpui::div(19601).row(dp(8, dpi)).w_full().h(dp(76, dpi)).flex_none(), "Tier1") { t1, t1p =>
                        render_billet_card(t1, t1p, kcode_model::BILLET_O, wb, zh, p, dpi);
                    };
                    render_topology_connector(sc, scp, 196010, p, dpi);
                    let _ = sc.container(scp, kgpui::div(19602).row(dp(8, dpi)).w_full().h(dp(76, dpi)).flex_none(), "Tier2") { t2, t2p =>
                        render_billet_card(t2, t2p, kcode_model::BILLET_B, wb, zh, p, dpi);
                        render_billet_card(t2, t2p, kcode_model::BILLET_R, wb, zh, p, dpi);
                    };
                    render_topology_connector(sc, scp, 196020, p, dpi);
                    let _ = sc.container(scp, kgpui::div(19603).row(dp(8, dpi)).w_full().h(dp(76, dpi)).flex_none(), "Tier3") { t3, t3p =>
                        render_billet_card(t3, t3p, kcode_model::BILLET_M, wb, zh, p, dpi);
                        render_billet_card(t3, t3p, kcode_model::BILLET_S, wb, zh, p, dpi);
                    };
                    render_topology_connector(sc, scp, 196030, p, dpi);
                    let _ = sc.container(scp, kgpui::div(19604).row(dp(8, dpi)).w_full().h(dp(76, dpi)).flex_none(), "Tier4") { t4, t4p =>
                        render_billet_card(t4, t4p, kcode_model::BILLET_I, wb, zh, p, dpi);
                        render_billet_card(t4, t4p, kcode_model::BILLET_D, wb, zh, p, dpi);
                    };

                } else if wb.settings_tab == kcode_model::SET_TAB_SKILLS {
                    let _ = sc.child(scp, kgpui::div(19606).w_full().h(dp(22, dpi)).flex_none().text_left()
                        .foreground(p.strong, dp(15, dpi)).font_weight(700),
                        theme::tr(zh, "13 Built-in Tactical Skills (Click to load in Chat)", "13 个内置战术技能（点击一键载入对话）"));
                    for i in kcode_model::SKILL_COUNT {
                        let sid = 19780 + i * 4;
                        let phase = kcode_model::skill_phase(i);
                        let ph_lbl = if phase == kcode_model::PHASE_SETUP { theme::tr(zh, "Setup", "规划") }
                            else if phase == kcode_model::PHASE_EXECUTE { theme::tr(zh, "Execute", "执行") }
                            else { theme::tr(zh, "Review", "评审") };
                        let _ = sc.container(scp, kgpui::div(sid).row(dp(8, dpi)).items_center().w_full().h(dp(38, dpi)).flex_none()
                            .px(dp(12, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p))).hover(kgpui::rgba(p.hover))
                            .outline(kgpui::rgba(p.line), dp(1, dpi)).on_click(ACT_SKILL_USE_BASE + i), "SkillRow") { sr, srp =>
                            let _ = sr.child(srp, kgpui::div(sid + 1).w(dp(86, dpi)).flex_none().text_left().foreground(p.strong, dp(12, dpi)).font_weight(700).font_mono(), kcode_model::skill_name(i));
                            let _ = sr.child(srp, kgpui::div(sid + 2).px(dp(6, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none().bg(kgpui::rgba(p.tray)).foreground(p.muted, dp(10, dpi)), ph_lbl);
                            let _ = sr.child(srp, kgpui::div(sid + 3).flex_1().text_left().truncate().foreground(p.ink, dp(12, dpi)), kcode_model::skill_summary(i, zh));
                        };
                    }

                } else if wb.settings_tab == kcode_model::SET_TAB_MCP {
                    let _ = sc.child(scp, kgpui::div(19634).w_full().text_left().foreground(p.strong, dp(15, dpi)).font_weight(700),
                        theme::tr(zh, "MCP Servers (Auto-attached via --mcp-config)", "MCP 服务管理（自动生成 --mcp-config 挂载给智能体）"));
                    let _ = sc.container(scp, kgpui::div(19635).row(dp(5, dpi)).items_center().w_full().h(dp(32, dpi)).flex_none(), "McpAdd") { ma, map =>
                        let _ = ma.child(map, pill_btn(19636, false, ACT_MCP_TRANSPORT_TOGGLE, p, dpi), if wb.mcp_transport_input == kcode_model::MCP_STDIO { "Stdio" } else { "HTTP" });
                        var mndisp: u8[>..] = [];
                        let mnhas = format_field_text(wb.mcp_name_input[..], theme::tr(zh, "Name", "名称"), active_field == FLD_MCP_NAME, preedit, mndisp);
                        let _ = ma.child(map, compact_input(19637, FLD_MCP_NAME, active_field, mnhas, 28.0, p, dpi), mndisp[..]);
                        var mtdisp: u8[>..] = [];
                        let mthas = format_field_text(wb.mcp_target_input[..], theme::tr(zh, "Command or https://…", "命令或 URL"), active_field == FLD_MCP_TARGET, preedit, mtdisp);
                        let _ = ma.child(map, compact_input(19638, FLD_MCP_TARGET, active_field, mthas, 28.0, p, dpi), mtdisp[..]);
                        var madisp: u8[>..] = [];
                        let mahas = format_field_text(wb.mcp_args_input[..], theme::tr(zh, "Args (opt)", "参数（可选）"), active_field == FLD_MCP_ARGS, preedit, madisp);
                        let _ = ma.child(map, compact_input(19639, FLD_MCP_ARGS, active_field, mahas, 28.0, p, dpi), madisp[..]);
                        let _ = ma.child(map, pill_btn(19640, true, ACT_MCP_ADD, p, dpi), theme::tr(zh, "+ Add", "+ 添加"));
                    };
                    for mi in wb.mcp_servers.len {
                        if mi >= 24 { break; }
                        let m = wb.mcp_servers[mi];
                        let mid = 19710000 + mi * 6;
                        let _ = sc.container(scp, kgpui::div(mid).row(dp(8, dpi)).items_center().w_full().h(dp(44, dpi)).flex_none()
                            .px(dp(12, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p))).outline(kgpui::rgba(p.line), dp(1, dpi)), "McpRow") { mr, mrp =>
                            let _ = mr.container(mrp, kgpui::div(mid + 1).column(dp(1, dpi)).flex_1().overflow_hidden(), "McpMeta") { mm, mmp =>
                                let _ = mm.child(mmp, kgpui::div(mid + 2).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(600), m.name[..]);
                                let _ = mm.child(mmp, kgpui::div(mid + 3).w_full().text_left().truncate().foreground(p.muted, dp(10.5, dpi)).font_mono(),
                                    str(if m.transport == kcode_model::MCP_STDIO { "stdio: " } else { "http: " }, m.target[..]));
                            };
                            let _ = mr.child(mrp, pill_btn(mid + 4, m.enabled, ACT_MCP_TOGGLE_BASE + mi, p, dpi), if m.enabled { theme::tr(zh, "Enabled", "已启用") } else { theme::tr(zh, "Off", "未启用") });
                            if !m.builtin {
                                let _ = mr.child(mrp, kgpui::div(mid + 5).h(dp(25, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                                    .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(11, dpi)).on_click(ACT_MCP_REMOVE_BASE + mi), "×");
                            }
                        };
                    }

                } else if wb.settings_tab == kcode_model::SET_TAB_PROJECTS {
                    let _ = sc.child(scp, kgpui::div(19641).w_full().text_left().foreground(p.strong, dp(15, dpi)).font_weight(700),
                        theme::tr(zh, "Projects & Workspaces", "项目管理与工作区"));
                    let _ = sc.container(scp, kgpui::div(19642).row(dp(6, dpi)).items_center().w_full().h(dp(32, dpi)).flex_none(), "ProjAdd") { pa, pap =>
                        var pdisp: u8[>..] = [];
                        let phas = format_field_text(wb.workspace_input[..], theme::tr(zh, "Add project absolute path…", "输入新项目绝对路径…"), active_field == FLD_WORKSPACE_PATH, preedit, pdisp);
                        let _ = pa.child(pap, compact_input(19643, FLD_WORKSPACE_PATH, active_field, phas, 28.0, p, dpi), pdisp[..]);
                        let _ = pa.child(pap, pill_btn(19644, true, ACT_WS_APPLY, p, dpi), theme::tr(zh, "+ Add", "+ 添加"));
                        let _ = pa.child(pap, pill_btn(196440, false, ACT_WS_PICK_FOLDER, p, dpi), theme::tr(zh, "Browse…", "选择文件夹…"));
                    };
                    for wi in wb.workspaces.len {
                        if wi >= 24 { break; }
                        let w = wb.workspaces[wi];
                        let wid2 = 19720000 + wi * 6;
                        let is_act = wi == wb.active_workspace;
                        let _ = sc.container(scp, kgpui::div(wid2).row(dp(8, dpi)).items_center().w_full().h(dp(48, dpi)).flex_none()
                            .px(dp(12, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p)))
                            .outline(kgpui::rgba(if is_act { p.primary } else { p.line }), dp(1, dpi)), "ProjCard") { pc, pcp =>
                            let _ = pc.container(pcp, kgpui::div(wid2 + 1).column(dp(1, dpi)).flex_1().overflow_hidden(), "PMeta") { pm, pmp =>
                                let _ = pm.child(pmp, kgpui::div(wid2 + 2).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(600), w.name[..]);
                                let _ = pm.child(pmp, kgpui::div(wid2 + 3).w_full().text_left().truncate().foreground(p.muted, dp(10.5, dpi)).font_mono(), w.root_path[..]);
                            };
                            let _ = pc.child(pcp, pill_btn(wid2 + 4, is_act, ACT_WORKSPACE_SELECT_BASE + wi, p, dpi), if is_act { theme::tr(zh, "Active", "当前") } else { theme::tr(zh, "Switch", "切换") });
                            if wb.workspaces.len > 1 {
                                let _ = pc.child(pcp, kgpui::div(wid2 + 5).h(dp(25, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                                    .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(11, dpi)).on_click(ACT_WORKSPACE_REMOVE_BASE + wi), "×");
                            }
                        };
                    }

                } else {
                    let _ = sc.child(scp, kgpui::div(19645).w_full().text_left().foreground(p.strong, dp(15, dpi)).font_weight(700),
                        theme::tr(zh, "Archived Conversations", "已归档的智能体对话"));
                    var arch_n: i64 = 0;
                    for si in wb.sessions.len {
                        let s = wb.sessions[si];
                        if !s.archived { continue; }
                        arch_n += 1;
                        let aid = 19730000 + si * 5;
                        let _ = sc.container(scp, kgpui::div(aid).row(dp(8, dpi)).items_center().w_full().h(dp(44, dpi)).flex_none()
                            .px(dp(12, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(inset_group_bg(p))).outline(kgpui::rgba(p.line), dp(1, dpi)), "ArchRow") { ar, arp =>
                            let _ = ar.child(arp, kgpui::div(aid + 1).flex_1().text_left().truncate().foreground(p.strong, dp(12.5, dpi)).font_weight(500), s.title[..]);
                            let _ = ar.child(arp, pill_btn(aid + 2, false, ACT_SESSION_ARCHIVE_BASE + si, p, dpi), theme::tr(zh, "Restore", "恢复"));
                            let _ = ar.child(arp, kgpui::div(aid + 3).h(dp(25, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                                .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(11, dpi)).on_click(ACT_SESSION_DELETE_BASE + si), theme::tr(zh, "Delete", "删除"));
                        };
                    }
                    if arch_n == 0 {
                        let _ = sc.child(scp, kgpui::div(19646).w_full().h(dp(32, dpi)).text_left().foreground(p.faint, dp(12.5, dpi)),
                            theme::tr(zh, "No archived threads yet.", "暂无已归档对话。"));
                    }
                }
            };
        };
    };
}

// ---------------------------------------------------------------------------
// Root Entrypoint for KChat's Work Page (`NAV_KCODE`): Flush WeChat Desktop Split
// ---------------------------------------------------------------------------

fn render(ac: kgpui::Elements&, acp: i64, wb: const kcode_workbench::Workbench&,
          active_field: i32, preedit: const u8[:], sidebar_w: f32, split_hot: bool,
          zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = ac.container(acp, kgpui::div(19000).row(0).flex_1().w_full().h_full()
        .bg(kgpui::rgba(p.card)), "KCodeWorkbench") { root, rp =>
        let auto_hide_sb = wb.split_chat_open && wb.inspector_open && !wb.settings_open;
        if !wb.sidebar_collapsed && !auto_hide_sb {
            render_left_rail(root, rp, wb, active_field, preedit, sidebar_w, split_hot, zh, p, dpi);
        }
        let _ = root.container(rp, kgpui::div(19099).column(0).flex_1().h_full().overflow_hidden()
            .bg(kgpui::rgba(p.card)), "KCodeStage") { main, mp =>
            if wb.settings_open {
                render_settings_view(main, mp, wb, active_field, preedit, zh, p, dpi);
            } else {
                render_chat_stage(main, mp, wb, active_field, preedit, zh, p, dpi);
            }
        };
        if wb.inspector_open && !wb.settings_open {
            render_inspector_drawer(root, rp, wb, active_field, preedit, zh, p, dpi);
        }
    };
}
