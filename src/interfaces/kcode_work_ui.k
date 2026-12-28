// Pure-K KChat Work Page Presentation Layer (KGPUI):
// Complete Pure-K equivalent of https://github.com/kense-labs/kcode fused natively
// into KChat's desktop design language:
//   - Left Sidebar: sits FLUSH against KChat's ActivityBar, collapsible (`◧`),
//     and smoothly draggable via KChat's native sidebar splitter (`st.sidebar_width`).
//     Mirrors KChat's own 48dp Search+Action header, 34dp All/Active/Archived filter
//     tabs, and familiar conversation list geometry so learning cost is near zero.
//   - Center Stage: looks and feels like KChat's native Chat view (47dp ChatHeader,
//     hairline divider, right-aligned user bubbles, left-aligned agent message cards
//     with Markdown + syntax highlighting, live interactive tool-approval card,
//     live `/` slash command & `$` tactical skill completion bar, and a KChat-style
//     ComposerInset dock with Access / Effort / Goal Mode / Harness / K-First).
//   - Complete KCode 7-Page Settings (`⚙`): General, Providers, 7-Billet Orchestration,
//     13 Tactical Skills, MCP Servers (built-in presets + custom stdio/HTTP), Projects,
//     and Archived threads.
//   - On-Demand Right Inspector Drawer (CLOSED by default): Git Diff/Worktrees,
//     Files/Search/Editor, real Interactive POSIX PTY, and live K Toolchain (`k verify`).

namespace kcode_work_ui;

import std;
import kgpui;
import src.domain.kcode_model;
import src.application.kcode_workbench;
import src.infrastructure.kcode_runtime;
import src.interfaces.theme;
import src.interfaces.syntax;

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

// Collision-free action IDs (7000..7999 — zero overlap with 6100..6399 or 8000!)
const ACT_MIN:                   i64 = 7000;
const ACT_MAX:                   i64 = 7999;
const ACT_TAB_BASE:              i64 = 7000; // 7000..7005
const ACT_CHAT_SEND:             i64 = 7020;
const ACT_CHAT_STOP:             i64 = 7021;
const ACT_CHAT_NEW:              i64 = 7022;
const ACT_CHAT_CLEAR:            i64 = 7023;
const ACT_HARNESS_BASE:          i64 = 7024; // 7024..7027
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

const ACT_GIT_REFRESH:           i64 = 7080;
const ACT_GIT_SUB_CHANGES:       i64 = 7081;
const ACT_GIT_SUB_HISTORY:       i64 = 7082;
const ACT_GIT_SUB_BRANCHES:      i64 = 7083;
const ACT_GIT_FULL_DIFF:         i64 = 7084;
const ACT_GIT_SEARCH:            i64 = 7085;
const ACT_WT_CREATE:             i64 = 7086;

const ACT_SETTING_TOGGLE_BASE:   i64 = 7090; // 7090..7099 (10 KCode boolean settings)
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
const ACT_SLASH_CMD_BASE:        i64 = 7110; // 7110..7119

const ACT_TC_CHECK:              i64 = 7120;
const ACT_TC_TEST:               i64 = 7121;
const ACT_TC_VERIFY:             i64 = 7122;
const ACT_TC_BUILD:              i64 = 7123;
const ACT_TC_FORMAT:             i64 = 7124;
const ACT_TC_STOP:               i64 = 7125;

// Dynamic list item action ranges (disjoint within 7130..7999)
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
const ACT_SKILL_USE_BASE:        i64 = 7890; // 7890..7902 (13)
const ACT_TERM_HIST_BASE:        i64 = 7920; // 7920..7931 (12)
const ACT_WT_OPEN_BASE:          i64 = 7940; // 7940..7955 (16)
const ACT_WT_REMOVE_BASE:        i64 = 7960; // 7960..7975 (16)

// Dedicated KGPUI scroll container IDs (unique across all views)
const SCROLL_SESSIONS:       i64 = 19010;
const SCROLL_TRANSCRIPT:     i64 = 19020;
const SCROLL_TRANSCRIPT_SEC: i64 = 19021;
const SCROLL_FILES:          i64 = 19030;
const SCROLL_CODE_VIEW:      i64 = 19040;
const SCROLL_GIT_LIST:       i64 = 19050;
const SCROLL_GIT_DIFF:       i64 = 19060;
const SCROLL_WORKTREES:      i64 = 19061;
const SCROLL_TERMINAL:       i64 = 19070;
const SCROLL_ORCHESTRATION:  i64 = 19080;
const SCROLL_TOOLCHAIN:      i64 = 19090;

fn dp(v: f32, dpi: f32) -> f32 { return v * dpi; }

fn is_work_field(field: i32) -> bool {
    return field >= FLD_CHAT_INPUT && field <= FLD_RENAME_TITLE;
}

fn is_work_action(act: i64) -> bool {
    return act >= ACT_MIN && act <= ACT_MAX;
}

// ---------------------------------------------------------------------------
// Text Input / Backspace / Clear / Enter Dispatch for Work Fields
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
    return false;
}

fn field_clear(wb: kcode_workbench::Workbench&, field: i32) -> bool {
    if field == FLD_CHAT_INPUT { if wb.chat_input.len == 0 { return false; } wb.chat_input.clear(); return true; }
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
        let room = 4096 - wb.chat_input.len;
        if room > 0 { wb.chat_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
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
    return false;
}

fn field_backspace(wb: kcode_workbench::Workbench&, field: i32) -> bool {
    if field == FLD_CHAT_INPUT { pop_utf8_4096(wb.chat_input); return true; }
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
    return false;
}

fn handle_return(wb: kcode_workbench::Workbench&, field: i32, shift: bool, now_ms: i64) -> bool {
    if field == FLD_CHAT_INPUT {
        if shift { return field_input(wb, FLD_CHAT_INPUT, "\n"); }
        wb.show_skill_picker = false;
        return kcode_workbench::send_prompt(wb, wb.chat_input[..], now_ms);
    }
    if field == FLD_TERMINAL { return kcode_workbench::run_terminal(wb, wb.terminal_input[..]); }
    if field == FLD_FILE_QUERY { return kcode_workbench::search_files(wb, wb.file_query[..]); }
    if field == FLD_GIT_QUERY { return kcode_workbench::load_git_history(wb, wb.git_query[..]); }
    if field == FLD_WORKSPACE_PATH {
        let ok = kcode_workbench::add_or_switch_workspace(wb, wb.workspace_input[..]);
        if ok { wb.show_ws_switcher = false; }
        return ok;
    }
    if field == FLD_VERIFY_ENTRY { return kcode_workbench::run_toolchain(wb, "verify"); }
    if field == FLD_WORKTREE_BRANCH { return kcode_workbench::create_worktree(wb, wb.worktree_branch_input[..]); }
    if field == FLD_MCP_NAME || field == FLD_MCP_TARGET || field == FLD_MCP_ARGS {
        return kcode_workbench::add_custom_mcp_server(wb);
    }
    if field == FLD_RENAME_TITLE { return kcode_workbench::rename_active_session(wb, wb.rename_input[..]); }
    if field == FLD_FILE_BODY { return field_input(wb, FLD_FILE_BODY, "\n"); }
    return false;
}

// ---------------------------------------------------------------------------
// Action Dispatcher
// ---------------------------------------------------------------------------

fn open_inspector_tab(wb: kcode_workbench::Workbench&, tab: i32, active_field: i32&) {
    wb.settings_open = false;
    wb.inspector_open = true;
    wb.inspector_tab = tab;
    wb.active_tab = tab;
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

    // Mode routing (maps onto Chat-First stage + On-Demand Inspector Drawer + 7-page Settings)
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
        wb.sidebar_collapsed = !wb.sidebar_collapsed;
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
        wb.active_tab = if wb.settings_open { kcode_model::TAB_ORCHESTRATION } else { kcode_model::TAB_CHAT };
        return true;
    }
    if act >= ACT_SET_TAB_BASE && act < ACT_SET_TAB_BASE + kcode_model::SET_TAB_COUNT {
        wb.settings_open = true;
        wb.settings_tab = kcode_model::clamp_settings_tab((act - ACT_SET_TAB_BASE) as i32);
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
        if wb.show_skill_picker { wb.show_harness_bar = false; }
        return true;
    }
    if act == ACT_HARNESS_BAR_TOGGLE {
        wb.show_harness_bar = !wb.show_harness_bar;
        if wb.show_harness_bar { wb.show_skill_picker = false; }
        return true;
    }

    // Chat, Effort, Goal Mode, Fork, Rename, Split-Pane & Approvals
    let target_sidx = kcode_workbench::active_target_session(wb);
    let has_target = target_sidx >= 0 && target_sidx < wb.sessions.len;

    if act == ACT_CHAT_SEND {
        wb.show_skill_picker = false;
        let _ = kcode_workbench::send_prompt(wb, wb.chat_input[..], now_ms);
        return true;
    }
    if act == ACT_CHAT_STOP { let _ = kcode_workbench::stop_active_agent(wb); return true; }
    if act == ACT_CHAT_NEW {
        let h = if has_target { wb.sessions[target_sidx].harness } else { kcode_workbench::default_available_harness(wb) };
        let _ = kcode_workbench::new_session(wb, h);
        wb.settings_open = false;
        wb.active_tab = kcode_model::TAB_CHAT;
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
    if act == ACT_SPLIT_TOGGLE { wb.settings_open = false; let _ = kcode_workbench::toggle_split_chat(wb); return true; }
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

    // KCode Settings toggles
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

    // Slash command clicks from live `/` completion bar
    if act >= ACT_SLASH_CMD_BASE && act < ACT_SLASH_CMD_BASE + kcode_model::SLASH_CMD_COUNT {
        let cmd = kcode_model::slash_cmd_name((act - ACT_SLASH_CMD_BASE) as i32);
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
        if kcode_workbench::add_or_switch_workspace(wb, wb.workspace_input[..]) { wb.show_ws_switcher = false; }
        return true;
    }
    if act == ACT_ENV_REFRESH {
        let _ = kcode_workbench::refresh_files(wb);
        let _ = kcode_workbench::refresh_git(wb);
        return true;
    }

    // Files & Search controls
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

    // Git & Worktree controls
    if act == ACT_GIT_REFRESH {
        let _ = kcode_workbench::refresh_git(wb);
        if wb.git_subtab == kcode_model::GIT_TAB_HISTORY { let _ = kcode_workbench::load_git_history(wb, wb.git_query[..]); }
        else if wb.git_subtab == kcode_model::GIT_TAB_BRANCHES { let _ = kcode_workbench::load_git_branches(wb); }
        else { let _ = kcode_workbench::load_full_git_diff(wb); }
        return true;
    }
    if act == ACT_GIT_SUB_CHANGES { wb.git_subtab = kcode_model::GIT_TAB_CHANGES; let _ = kcode_workbench::refresh_git(wb); return true; }
    if act == ACT_GIT_SUB_HISTORY { let _ = kcode_workbench::load_git_history(wb, wb.git_query[..]); return true; }
    if act == ACT_GIT_SUB_BRANCHES { let _ = kcode_workbench::load_git_branches(wb); return true; }
    if act == ACT_GIT_FULL_DIFF { let _ = kcode_workbench::load_full_git_diff(wb); return true; }
    if act == ACT_GIT_SEARCH { let _ = kcode_workbench::load_git_history(wb, wb.git_query[..]); return true; }
    if act == ACT_WT_CREATE { let _ = kcode_workbench::create_worktree(wb, wb.worktree_branch_input[..]); return true; }

    // Interactive PTY Terminal controls
    if act == ACT_TERM_RUN { let _ = kcode_workbench::run_terminal(wb, wb.terminal_input[..]); return true; }
    if act == ACT_TERM_STOP || act == ACT_TERM_CTRL_C { let _ = kcode_workbench::send_pty_ctrl_c(wb); return true; }
    if act == ACT_TERM_RESTART_PTY { let _ = kcode_workbench::restart_pty(wb); return true; }
    if act == ACT_TERM_CLEAR { wb.terminal_output.clear(); return true; }
    if act == ACT_TERM_QUICK_STATUS { let _ = kcode_workbench::run_terminal(wb, "git status -sb"); return true; }
    if act == ACT_TERM_QUICK_KVER { let _ = kcode_workbench::run_terminal(wb, "k --version"); return true; }
    if act == ACT_TERM_QUICK_LS { let _ = kcode_workbench::run_terminal(wb, "ls -la"); return true; }

    // K Toolchain controls
    if act == ACT_TC_CHECK { let _ = kcode_workbench::run_toolchain(wb, "check"); return true; }
    if act == ACT_TC_TEST { let _ = kcode_workbench::run_toolchain(wb, "test"); return true; }
    if act == ACT_TC_VERIFY { let _ = kcode_workbench::run_toolchain(wb, "verify"); return true; }
    if act == ACT_TC_BUILD { let _ = kcode_workbench::run_toolchain(wb, "build"); return true; }
    if act == ACT_TC_FORMAT { let _ = kcode_workbench::run_toolchain(wb, "format"); return true; }
    if act == ACT_TC_STOP { let _ = kcode_runtime::stop_stream_proc(wb.toolchain_proc); return true; }

    // Dynamic list items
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
        return true;
    }
    if act >= ACT_SESSION_DELETE_BASE && act < ACT_SESSION_DELETE_BASE + 64 {
        let _ = kcode_workbench::delete_session(wb, act - ACT_SESSION_DELETE_BASE);
        return true;
    }
    if act >= ACT_SESSION_ARCHIVE_BASE && act < ACT_SESSION_ARCHIVE_BASE + 64 {
        let _ = kcode_workbench::toggle_archive_session(wb, act - ACT_SESSION_ARCHIVE_BASE);
        return true;
    }
    if act >= ACT_WORKSPACE_SELECT_BASE && act < ACT_WORKSPACE_SELECT_BASE + 24 {
        let _ = kcode_workbench::select_workspace(wb, act - ACT_WORKSPACE_SELECT_BASE);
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
            let _ = kcode_workbench::open_file(wb, f[..]);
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
    if act >= ACT_SKILL_USE_BASE && act < ACT_SKILL_USE_BASE + kcode_model::SKILL_COUNT {
        let _ = kcode_workbench::apply_skill_to_composer(wb, (act - ACT_SKILL_USE_BASE) as i32, zh);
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
        return true;
    }
    if act >= ACT_WT_REMOVE_BASE && act < ACT_WT_REMOVE_BASE + 16 {
        let _ = kcode_workbench::remove_worktree(wb, act - ACT_WT_REMOVE_BASE);
        return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// KChat-Consistent UI Primitives
// ---------------------------------------------------------------------------

fn pill_btn(id: i64, active: bool, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let bg = if active { p.primary } else { p.tray };
    let fg = if active { p.on_primary } else { p.ink };
    return kgpui::div(id)
        .h(dp(25, dpi)).px(dp(9, dpi)).rounded(dp(6, dpi)).flex_none()
        .bg(kgpui::rgba(bg)).hover(kgpui::rgba(if active { p.primary_hover } else { p.hover }))
        .outline(kgpui::rgba(if active { p.primary } else { p.line }), dp(1, dpi))
        .foreground(fg, dp(11.5, dpi)).font_weight(if active { 600 } else { 500 })
        .on_click(action);
}

fn ghost_chip(id: i64, active: bool, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    return kgpui::div(id)
        .h(dp(26, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
        .bg(kgpui::rgba(if active { p.chip } else { p.card }, if active { 1.0 } else { 0.0 }))
        .hover(kgpui::rgba(p.hover))
        .foreground(if active { p.strong } else { p.muted }, dp(11.5, dpi))
        .font_weight(if active { 600 } else { 500 })
        .on_click(action);
}

fn compact_input(id: i64, field_id: i32, active_field: i32, has_val: bool, h_dp: f32,
                 p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let focused = active_field == field_id;
    let border = if focused { p.primary } else { p.line_strong };
    return kgpui::div(id)
        .h(dp(h_dp, dpi)).flex_1().px(dp(10, dpi)).rounded(dp(8, dpi))
        .text_left().truncate()
        .bg(kgpui::rgba(if p.dark { p.tray } else { p.card })).hover(kgpui::rgba(if focused { if p.dark { p.tray } else { p.card } } else { p.hover }))
        .outline(kgpui::rgba(border), dp(if focused { 1.5 } else { 1.0 }, dpi))
        .foreground(if has_val { p.ink } else { p.faint }, dp(12, dpi))
        .on_click(FLD_FIELD_BASE + field_id);
}

fn harness_avatar_code(harness: i32) -> const u8[:] {
    if harness == kcode_model::HARNESS_CLAUDE { return "CL"; }
    if harness == kcode_model::HARNESS_CODEX { return "CX"; }
    if harness == kcode_model::HARNESS_OPENCODE { return "OC"; }
    return "AI";
}

fn harness_avatar_color(harness: i32, p: const theme::Palette&) -> kgpui::Color {
    if harness == kcode_model::HARNESS_CLAUDE { return theme::hex(0xd97706); }
    if harness == kcode_model::HARNESS_CODEX { return theme::hex(0x059669); }
    if harness == kcode_model::HARNESS_OPENCODE { return theme::hex(0x2563eb); }
    return p.primary;
}

fn render_toggle_row(parent: kgpui::Elements&, pid: i64, base_id: i64, title: const u8[:],
                     desc: const u8[:], on: bool, action: i64, p: const theme::Palette&, dpi: f32) {
    let _ = parent.container(pid, kgpui::div(base_id).row(dp(10, dpi)).items_center().w_full().min_h(dp(44, dpi)).flex_none()
        .px(dp(12, dpi)).py(dp(8, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.sidebar))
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
                .bg(kgpui::rgba(theme::hex(0xffffff)));
            let _ = t.child(tp, if on { knob.right(dp(2, dpi)) } else { knob.left(dp(2, dpi)) }, "");
        };
    };
}

fn render_highlighted_code_lines(parent: kgpui::Elements&, pid: i64, base_id: i64, body: const u8[:],
                                 lang_upper: const u8[:], max_lines: i64, show_ln: bool,
                                 p: const theme::Palette&, dpi: f32) {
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
        if show_ln {
            let _ = parent.container(pid, kgpui::div(base_id + ln * 3).row(dp(8, dpi)).w_full().min_h(dp(17, dpi)).flex_none(), "CodeRow") { row, rp =>
                let _ = row.child(rp, kgpui::div(base_id + ln * 3 + 1).w(dp(32, dpi)).flex_none().text_right().foreground(p.faint, dp(10.5, dpi)).font_mono(), str(ln + 1));
                let cel = row.child(rp, kgpui::div(base_id + ln * 3 + 2).flex_1().text_left().whitespace_normal().foreground(theme::code_ink(p.dark), dp(11.5, dpi)).font_mono(), disp[..]);
                if syn_spans.len > 0 && kgpui::valid_highlights(disp[..], syn_spans[..]) {
                    let _ = row.styled_text(cel, syn_spans[..]);
                }
            };
        } else {
            let cel = parent.child(pid, kgpui::div(base_id + ln).w_full().min_h(dp(17, dpi)).flex_none().text_left().whitespace_normal().foreground(theme::code_ink(p.dark), dp(12, dpi)).font_mono(), disp[..]);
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
                .text_left().bg(kgpui::rgba(if p.dark { theme::hex(0x1b1c22) } else { theme::hex(0xe9eaef) }))
                .foreground(p.muted, dp(10.5, dpi)).font_weight(600).font_mono(), lang_up[..]);
            let _ = cb.container(cbp, kgpui::div(blk_id + 2).column(dp(2, dpi)).w_full().padding(dp(10, dpi), dp(8, dpi)), "MdCodeLines") { cl, clp =>
                render_highlighted_code_lines(cl, clp, 19300000 + pane_off + item_idx * 300 + seg * 40, code_body, lang_up[..], 36, false, p, dpi);
            };
        };
        seg += 1;
        if close_rel < 0 { break; }
        pos = code_e + 3;
        while pos < text.len && (text[pos] == '\r' || text[pos] == '\n') { pos += 1; }
    }
}

// ---------------------------------------------------------------------------
// KChat-Consistent Flush, Collapsible & Draggable Left Sidebar
// ---------------------------------------------------------------------------

fn render_left_rail(root: kgpui::Elements&, rp: i64, wb: const kcode_workbench::Workbench&,
                    active_field: i32, sidebar_w: f32, split_hot: bool,
                    zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = root.container(rp, kgpui::div(19001).relative().column(0).w(dp(sidebar_w, dpi)).h_full().flex_none()
        .bg(kgpui::rgba(p.sidebar)), "KCodeSidebar") { sb, sbp =>

        // 48dp Header identical to KChat's ConvHead (Search threads + New Chat + Collapse)
        let _ = sb.container(sbp, kgpui::div(19002).row(dp(6, dpi)).items_center().px(dp(12, dpi))
            .bg(kgpui::rgba(p.sidebar)).h(dp(48, dpi)).w_full().flex_none(), "KCodeSideHead") { hd, hp =>
            let sph = if wb.thread_query.len > 0 { wb.thread_query[..] } else { theme::tr(zh, "Search threads", "搜索对话") };
            let _ = hd.child(hp, compact_input(19015, FLD_THREAD_SEARCH, active_field, wb.thread_query.len > 0, 26.0, p, dpi), sph);
            let btn_bg = if p.dark { p.tray } else { p.card };
            let _ = hd.child(hp, kgpui::div(19017).w(dp(26, dpi)).h(dp(26, dpi)).rounded(dp(8, dpi)).flex_none()
                .bg(kgpui::rgba(btn_bg)).hover(kgpui::rgba(p.hover)).outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                .foreground(p.strong, dp(14, dpi)).font_weight(600)
                .on_click(ACT_CHAT_NEW), "+", theme::tr(zh, "New chat", "新建对话"));
            let _ = hd.child(hp, kgpui::div(19016).w(dp(26, dpi)).h(dp(26, dpi)).rounded(dp(8, dpi)).flex_none()
                .bg(kgpui::rgba(btn_bg)).hover(kgpui::rgba(p.hover)).outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                .foreground(p.muted, dp(12, dpi))
                .on_click(ACT_SIDEBAR_COLLAPSE), "◧", theme::tr(zh, "Collapse sidebar", "收起侧边栏"));
        };

        // 34dp Filter Tab Bar matching KChat's All / Unread / Groups / Pinned strip
        let _ = sb.container(sbp, kgpui::div(19013).row(dp(2, dpi)).items_center().px(dp(10, dpi)).h(dp(34, dpi)).w_full().flex_none(), "ThreadFilters") { fr, fp =>
            let labels = [
                theme::tr(zh, "All", "全部"),
                theme::tr(zh, "Active", "运行中"),
                theme::tr(zh, "Archived", "归档"),
            ];
            for fi in 3 {
                let on = wb.thread_filter == (fi as i32);
                let _ = fr.child(fp, kgpui::div(19041 + fi).flex_1().h(dp(28, dpi)).rounded(dp(6, dpi))
                    .bg(kgpui::rgba(if on { p.chip } else { p.sidebar }, if on { 1.0 } else { 0.0 }))
                    .hover(kgpui::rgba(p.hover))
                    .foreground(if on { p.strong } else { p.muted }, dp(12, dpi)).font_weight(if on { 600 } else { 500 })
                    .on_click(ACT_THREAD_FILTER_BASE + fi), labels[fi]);
            }
        };
        let _ = sb.child(sbp, kgpui::div(19014).h(dp(1, dpi)).w_full().flex_none().bg(kgpui::rgba(p.line)), "");

        // Compact Workspace Project Selector Strip
        if wb.active_workspace >= 0 && wb.active_workspace < wb.workspaces.len {
            let ws = wb.workspaces[wb.active_workspace];
            let _ = sb.container(sbp, kgpui::div(19005).row(dp(6, dpi)).items_center().w_full().h(dp(32, dpi)).flex_none()
                .px(dp(12, dpi)).hover(kgpui::rgba(p.hover)).on_click(ACT_WS_SWITCHER_TOGGLE), "ProjRow") { pr, prp =>
                let _ = pr.child(prp, kgpui::div(19006).flex_1().text_left().truncate()
                    .foreground(p.strong, dp(12, dpi)).font_weight(600), str("▾ ", ws.name[..]));
                if ws.is_git {
                    var br_txt: u8[>..] = [];
                    br_txt.append(ws.branch[..]);
                    if ws.dirty_count > 0 { br_txt.append(str(" · ", ws.dirty_count, "Δ")); }
                    let _ = pr.child(prp, kgpui::div(19007).flex_none()
                        .foreground(if ws.dirty_count > 0 { p.amber_ink } else { p.faint }, dp(10.5, dpi)).font_mono(), br_txt[..]);
                }
            };
        }

        if wb.show_ws_switcher {
            let _ = sb.container(sbp, kgpui::div(19008).row(dp(4, dpi)).items_center().w_full().h(dp(32, dpi)).flex_none().px(dp(10, dpi)), "WsSwitch") { sw, swp =>
                let ph = if wb.workspace_input.len > 0 { wb.workspace_input[..] } else { theme::tr(zh, "/path/to/repo", "输入项目绝对路径") };
                let _ = sw.child(swp, compact_input(19009, FLD_WORKSPACE_PATH, active_field, wb.workspace_input.len > 0, 26.0, p, dpi), ph);
                let _ = sw.child(swp, pill_btn(19011, true, ACT_WS_APPLY, p, dpi), theme::tr(zh, "Open", "打开"));
            };
        }

        if wb.workspaces.len > 1 {
            let _ = sb.container(sbp, kgpui::div(19012).row(dp(4, dpi)).w_full().h(dp(26, dpi)).flex_none().px(dp(10, dpi)).overflow_hidden(), "WsChips") { ch, chp =>
                for i in wb.workspaces.len {
                    if i >= 4 { break; }
                    let act = i == wb.active_workspace;
                    let _ = ch.child(chp, ghost_chip(19100 + i, act, ACT_WORKSPACE_SELECT_BASE + i, p, dpi), wb.workspaces[i].name[..]);
                }
            };
        }

        // Scrollable KChat-styled Thread List
        let wid = kcode_workbench::active_workspace_id(wb);
        let split_ok = kcode_workbench::has_valid_split(wb);
        let tq = trim(wb.thread_query[..]);
        let row_h: f32 = if wb.settings.compact_mode { 44.0 } else { 56.0 };
        let _ = sb.container(sbp, kgpui::div(SCROLL_SESSIONS).column(0).flex_1().w_full()
            .track_scroll().overflow_hidden(), "SessList") { sl, slp =>
            var shown_rows: i64 = 0;
            for i in wb.sessions.len {
                let s = wb.sessions[i];
                if s.workspace_id[..] != wid { continue; }
                if wb.thread_filter == kcode_model::THREAD_FILTER_ARCHIVED {
                    if !s.archived { continue; }
                } else if wb.thread_filter == kcode_model::THREAD_FILTER_ACTIVE {
                    if s.archived || (!s.running && !s.has_approval && s.queued_count == 0) { continue; }
                } else {
                    if s.archived { continue; }
                }
                if tq.len > 0 && find(s.title[..], tq) < 0 && find(kcode_model::harness_label(s.harness), tq) < 0 {
                    continue;
                }
                shown_rows += 1;
                let is_pri = i == wb.active_session && !wb.settings_open;
                let is_sec = split_ok && i == wb.secondary_session && !wb.settings_open;
                let highlighted = is_pri || is_sec;
                let row_id = 19110000 + i * 10;
                let _ = sl.container(slp, kgpui::div(row_id).relative().row(dp(10, dpi)).items_center().w_full().h(dp(row_h, dpi)).flex_none()
                    .px(dp(12, dpi))
                    .bg(kgpui::rgba(if highlighted { p.chip } else { p.sidebar }))
                    .hover(kgpui::rgba(if highlighted { p.chip } else { p.hover }))
                    .on_click(ACT_SESSION_SELECT_BASE + i), "SessRow") { sr, srp =>
                    // KChat-style circular avatar with live status dot
                    let av_col = harness_avatar_color(s.harness, p);
                    let _ = sr.container(srp, kgpui::div(row_id + 1).relative().w(dp(32, dpi)).h(dp(32, dpi)).rounded_full().flex_none()
                        .bg(kgpui::rgba(av_col)), "SessAv") { av, avp =>
                        let _ = av.child(avp, kgpui::div(row_id + 2).w_full().h_full().foreground(theme::hex(0xffffff), dp(11, dpi)).font_weight(700),
                            harness_avatar_code(s.harness));
                        let dot_col = if s.has_approval { p.danger }
                            else if s.running { p.amber_ink }
                            else if s.unread { p.primary }
                            else if s.external_session_id.len > 0 { p.green_ink }
                            else { p.faint };
                        let _ = av.child(avp, kgpui::div(row_id + 3).absolute().right(dp(-1, dpi)).bottom(dp(-1, dpi))
                            .w(dp(9, dpi)).h(dp(9, dpi)).rounded_full().bg(kgpui::rgba(dot_col))
                            .outline(kgpui::rgba(if highlighted { p.chip } else { p.sidebar }), dp(1.5, dpi)), "");
                    };

                    // Two-line KChat-style thread metadata
                    let _ = sr.container(srp, kgpui::div(row_id + 4).column(dp(2, dpi)).flex_1().overflow_hidden(), "SessMeta") { sm, smp =>
                        let _ = sm.container(smp, kgpui::div(row_id + 5).row(dp(4, dpi)).items_center().w_full().h(dp(18, dpi)), "SessTop") { stp, stpp =>
                            let _ = stp.child(stpp, kgpui::div(row_id + 6).flex_1().h(dp(18, dpi)).text_left().truncate()
                                .foreground(p.strong, dp(13, dpi)).font_weight(if highlighted { 600 } else { 500 }), s.title[..]);
                            if s.has_approval {
                                let _ = stp.child(stpp, kgpui::div(row_id + 7).px(dp(4, dpi)).h(dp(15, dpi)).rounded(dp(4, dpi)).flex_none()
                                    .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(9.5, dpi)).font_weight(700), "!");
                            } else if s.queued_count > 0 {
                                let _ = stp.child(stpp, kgpui::div(row_id + 7).px(dp(4, dpi)).h(dp(15, dpi)).rounded(dp(4, dpi)).flex_none()
                                    .bg(kgpui::rgba(p.tray)).foreground(p.amber_ink, dp(9.5, dpi)).font_mono().font_weight(600), str("Q", s.queued_count));
                            } else if is_sec {
                                let _ = stp.child(stpp, kgpui::div(row_id + 7).px(dp(4, dpi)).h(dp(15, dpi)).rounded(dp(4, dpi)).flex_none()
                                    .bg(kgpui::rgba(p.card)).foreground(p.muted, dp(9.5, dpi)).font_weight(700), "R");
                            }
                        };
                        var sub: u8[>..] = [];
                        sub.append(kcode_model::harness_label(s.harness));
                        if s.running { sub.append(theme::tr(zh, " · working…", " · 响应中…")); }
                        else if s.goal_enabled {
                            let used = kcode_model::add_tokens_bounded(s.input_tokens, s.output_tokens);
                            let pct = kcode_model::goal_usage_pct(used, kcode_model::clamp_goal_budget(s.goal_budget_tokens));
                            sub.append(str(" · 🎯 ", pct, "%"));
                        } else if s.input_tokens + s.output_tokens > 0 {
                            sub.append(str(" · ", (s.input_tokens + s.output_tokens) / 1000, "k tok"));
                        } else if s.external_session_id.len > 0 {
                            sub.append(theme::tr(zh, " · resumable", " · 可续聊"));
                        }
                        let _ = sm.child(smp, kgpui::div(row_id + 8).w_full().h(dp(16, dpi)).text_left().truncate()
                            .foreground(if s.running { p.amber_ink } else { p.muted }, dp(11.5, dpi)), sub[..]);
                    };

                    // Subtle archive & delete buttons
                    let _ = sr.child(srp, kgpui::div(row_id + 9).w(dp(20, dpi)).h(dp(20, dpi)).rounded(dp(4, dpi)).flex_none()
                        .hover(kgpui::rgba(p.hover)).foreground(p.faint, dp(12, dpi))
                        .on_click(if s.archived { ACT_SESSION_DELETE_BASE + i } else { ACT_SESSION_ARCHIVE_BASE + i }),
                        if s.archived { "×" } else { "⊟" }, if s.archived { theme::tr(zh, "Delete", "删除") } else { theme::tr(zh, "Archive", "归档") });
                };
            }
            if shown_rows == 0 {
                let _ = sl.child(slp, kgpui::div(190180).w_full().h(dp(48, dpi)).foreground(p.faint, dp(12, dpi)),
                    theme::tr(zh, "No matching threads", "暂无匹配的对话"));
            }
        };

        // Bottom Sidebar Footer (`● Local` + `⚙ KCode Settings`)
        let _ = sb.child(sbp, kgpui::div(190030).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");
        let _ = sb.container(sbp, kgpui::div(19003).row(dp(6, dpi)).items_center().w_full().h(dp(38, dpi)).flex_none().px(dp(12, dpi)), "RailFoot") { rf, rfp =>
            let live_cnt = kcode_workbench::running_agent_count(wb);
            let dot_c = if wb.status_is_error { p.danger } else if live_cnt > 0 { p.amber_ink } else { p.green_ink };
            let _ = rf.child(rfp, kgpui::div(19004).w(dp(8, dpi)).h(dp(8, dpi)).rounded_full().flex_none().bg(kgpui::rgba(dot_c)), "");
            let foot: u8[>..] = if live_cnt > 0 {
                str(live_cnt, "/", kcode_model::MAX_CONCURRENT_AGENTS, " ", theme::tr(zh, "live", "运行中"))
            } else if wb.status_banner.len > 0 {
                wb.status_banner[..]
            } else {
                theme::tr(zh, "Local KCode", "本地引擎")
            };
            let _ = rf.child(rfp, kgpui::div(19018).flex_1().h(dp(18, dpi)).text_left().truncate()
                .foreground(if wb.status_is_error { p.danger } else { p.muted }, dp(11.5, dpi)), foot[..]);
            let _ = rf.child(rfp, kgpui::div(19124).h(dp(26, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                .bg(kgpui::rgba(if wb.settings_open { p.chip } else { p.sidebar }))
                .hover(kgpui::rgba(p.hover)).foreground(if wb.settings_open { p.strong } else { p.muted }, dp(12, dpi)).font_weight(500)
                .on_click(ACT_SETTINGS_TOGGLE), theme::tr(zh, "⚙ Settings", "⚙ 设置"));
        };

        // Native KChat-identical draggable right-edge splitter (`19019`, handled by main.k!)
        let _ = sb.child(sbp, kgpui::div(19019).absolute().right(0).top(0)
            .w(dp(if split_hot { 2 } else { 1 }, dpi)).h_full()
            .bg(kgpui::rgba(if split_hot { p.primary } else { p.line })), "");
    };
}

// ---------------------------------------------------------------------------
// Center KChat-Style Chat Stage (Header + Bubbles + Slash/Skill Bar + ComposerInset)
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

    let _ = parent.container(pid, kgpui::div(19260 + pane_idx * 20).column(dp(6, dpi)).flex_1().h_full().overflow_hidden()
        .rounded(dp(if is_split { 10 } else { 0 }, dpi))
        .outline(kgpui::rgba(if is_split && is_focused { p.primary } else { p.line }), dp(if is_split { if is_focused { 1.5 } else { 1.0 } } else { 0.0 }, dpi))
        .padding(dp(if is_split { 8 } else { 0 }, dpi), dp(if is_split { 8 } else { 0 }, dpi)), "ChatPane") { pane, pnp =>

        if is_split && valid_s {
            let focus_act = if pane_idx == 0 { ACT_PANE_FOCUS_PRIMARY } else { ACT_PANE_FOCUS_SECONDARY };
            let _ = pane.container(pnp, kgpui::div(19261 + pane_idx * 20).row(dp(6, dpi)).items_center().w_full().h(dp(24, dpi)).flex_none()
                .px(dp(8, dpi)).rounded(dp(6, dpi))
                .bg(kgpui::rgba(if is_focused { p.chip } else { p.tray }))
                .hover(kgpui::rgba(p.hover)).on_click(focus_act), "PaneHead") { ph, php =>
                let side_lbl = if pane_idx == 0 { "L" } else { "R" };
                let _ = ph.child(php, kgpui::div(19262 + pane_idx * 20).px(dp(5, dpi)).h(dp(16, dpi)).rounded(dp(4, dpi)).flex_none()
                    .bg(kgpui::rgba(if is_focused { p.primary } else { p.card }))
                    .foreground(if is_focused { p.on_primary } else { p.muted }, dp(9.5, dpi)).font_weight(700), side_lbl);
                let _ = ph.child(php, kgpui::div(19263 + pane_idx * 20).flex_1().text_left().truncate()
                    .foreground(p.strong, dp(11.5, dpi)).font_weight(600), wb.sessions[sidx].title[..]);
                let _ = ph.child(php, kgpui::div(19264 + pane_idx * 20).flex_none()
                    .foreground(if running { p.amber_ink } else { p.muted }, dp(10, dpi)).font_mono(),
                    kcode_model::harness_label(cur_h));
            };
        }

        let pad_x = if is_split { 10.0 } else { 20.0 };
        let _ = pane.container(pnp, kgpui::div(scroll_id).column(dp(12, dpi)).flex_1().w_full()
            .padding(dp(pad_x, dpi), dp(14, dpi)).track_scroll().overflow_hidden(), "Transcript") { tr, trp =>
            var shown: i64 = 0;
            for i in wb.items.len {
                let it = wb.items[i];
                if it.session_id[..] != sid { continue; }
                shown += 1;
                let cid = 19400000 + pane_off + i * 10;
                if it.role == kcode_model::ROLE_USER {
                    // KChat-familiar right-aligned outgoing message bubble
                    let out_bg = if p.dark { theme::hex(0x1e334f) } else { theme::hex(0xe8f2ff) };
                    let _ = tr.container(trp, kgpui::div(cid).row(0).w_full().flex_none(), "UserWrap") { uw, uwp =>
                        let _ = uw.child(uwp, kgpui::div(cid + 1).w(dp(if is_split { 28 } else { 88 }, dpi)).flex_none(), "");
                        let _ = uw.container(uwp, kgpui::div(cid + 2).column(0).flex_1()
                            .padding(dp(13, dpi), dp(9, dpi)).rounded(dp(12, dpi)).bg(kgpui::rgba(out_bg)), "UserBubble") { ub, ubp =>
                            let _ = ub.child(ubp, kgpui::div(cid + 3).w_full().text_left().whitespace_normal()
                                .foreground(p.strong, dp(13.5, dpi)), it.text[..]);
                        };
                    };
                } else if it.role == kcode_model::ROLE_TOOL {
                    let st_col = if it.tool_status == kcode_model::TOOL_RUNNING { p.amber_ink }
                        else if it.tool_status == kcode_model::TOOL_ERR { p.danger } else { p.muted };
                    let glyph = if it.tool_status == kcode_model::TOOL_RUNNING { "◌" }
                        else if it.tool_status == kcode_model::TOOL_ERR { "✕" } else { "›" };
                    var line_txt: u8[>..] = [];
                    line_txt.append(glyph);
                    line_txt.append(" ");
                    line_txt.append(it.tool_name[..]);
                    if it.tool_summary.len > 0 {
                        line_txt.append(" · ");
                        line_txt.append(it.tool_summary[..]);
                    }
                    let _ = tr.child(trp, kgpui::div(cid).w_full().h(dp(20, dpi)).flex_none().pl(dp(38, dpi))
                        .text_left().truncate().foreground(st_col, dp(11.5, dpi)).font_mono(), line_txt[..]);
                } else if it.role == kcode_model::ROLE_THINKING {
                    let _ = tr.container(trp, kgpui::div(cid).column(dp(2, dpi)).w_full().flex_none()
                        .pl(dp(38, dpi)).py(dp(2, dpi)), "ThinkMsg") { tk, tkp =>
                        let _ = tk.child(tkp, kgpui::div(cid + 1).w_full().text_left().whitespace_normal()
                            .foreground(p.faint, dp(11.5, dpi)), it.text[..]);
                    };
                } else if it.role == kcode_model::ROLE_ERROR {
                    let _ = tr.container(trp, kgpui::div(cid).column(dp(3, dpi)).w_full().flex_none()
                        .padding(dp(12, dpi), dp(9, dpi)).rounded(dp(10, dpi)).bg(kgpui::rgba(p.sidebar))
                        .outline(kgpui::rgba(p.danger), dp(1, dpi)), "ErrMsg") { em, emp =>
                        let _ = em.child(emp, kgpui::div(cid + 1).w_full().text_left().whitespace_normal()
                            .foreground(p.danger, dp(12, dpi)).font_mono(), it.text[..]);
                    };
                } else if it.role == kcode_model::ROLE_SYSTEM {
                    let _ = tr.child(trp, kgpui::div(cid).w_full().h(dp(20, dpi)).flex_none()
                        .foreground(p.faint, dp(11, dpi)), it.text[..]);
                } else {
                    // KChat-familiar incoming message: left avatar + clean rounded bubble with Markdown
                    let _ = tr.container(trp, kgpui::div(cid).row(dp(10, dpi)).items_start().w_full().flex_none(), "AsstRow") { ar, arp =>
                        let _ = ar.child(arp, kgpui::div(cid + 1).w(dp(28, dpi)).h(dp(28, dpi)).rounded_full().flex_none()
                            .bg(kgpui::rgba(harness_avatar_color(cur_h, p)))
                            .foreground(theme::hex(0xffffff), dp(10.5, dpi)).font_weight(700), harness_avatar_code(cur_h));
                        let _ = ar.container(arp, kgpui::div(cid + 2).column(dp(6, dpi)).flex_1()
                            .padding(dp(12, dpi), dp(10, dpi)).rounded(dp(12, dpi)).bg(kgpui::rgba(p.sidebar))
                            .outline(kgpui::rgba(p.line), dp(1, dpi)), "AsstBubble") { am, amp =>
                            render_markdown_body(am, amp, pane_off, i, it.text[..], p, dpi);
                        };
                    };
                }
            }
            if shown == 0 {
                let eb = 19265 + pane_idx * 20;
                let _ = tr.container(trp, kgpui::div(eb).column(dp(10, dpi)).w_full().padding(dp(12, dpi), dp(40, dpi)), "EmptyChat") { ec, ecp =>
                    let _ = ec.child(ecp, kgpui::div(eb + 1).w_full().h(dp(26, dpi)).text_left().foreground(p.strong, dp(18, dpi)).font_weight(700),
                        theme::tr(zh, "KCode Agent Workspace", "KCode 智能体工作区"));
                    let _ = ec.child(ecp, kgpui::div(eb + 2).w_full().text_left().whitespace_normal().foreground(p.muted, dp(13, dpi)),
                        theme::tr(zh, "Chat directly with local Claude Code & Codex agents. Type `/` for commands, `$` for 13 Kburn skills, or click Inspect for Diff, Files, PTY & K Verify.",
                                  "像在 KChat 聊天一样直接指挥本地 Claude Code 与 Codex 智能体。输入 `/` 执行快捷命令、输入 `$` 调用 13 个战术技能，或点击右上角「检查器」按需查看 Diff、文件、PTY 与 K 验证。"));
                    if pane_idx == 0 {
                        let _ = ec.container(ecp, kgpui::div(eb + 3).row(dp(6, dpi)).w_full().h(dp(30, dpi)), "QuickSkills") { qs, qsp =>
                            let _ = qs.child(qsp, pill_btn(eb + 4, false, ACT_SKILL_USE_BASE + 2, p, dpi), "$k-plan");
                            let _ = qs.child(qsp, pill_btn(eb + 5, false, ACT_SKILL_USE_BASE + 4, p, dpi), "$k-go");
                            let _ = qs.child(qsp, pill_btn(eb + 6, false, ACT_SKILL_USE_BASE + 7, p, dpi), "$k-status");
                            let _ = qs.child(qsp, pill_btn(eb + 7, false, ACT_SKILL_USE_BASE + 9, p, dpi), "$k-review");
                            let _ = qs.child(qsp, pill_btn(eb + 8, false, ACT_SKILL_USE_BASE + 12, p, dpi), "$klang");
                        };
                    }
                };
            }
            if running {
                let _ = tr.child(trp, kgpui::div(19279 + pane_idx * 20).w_full().h(dp(22, dpi)).flex_none().pl(dp(38, dpi)).text_left()
                    .foreground(p.amber_ink, dp(12, dpi)).font_weight(500),
                    theme::tr(zh, "● Working…", "● 智能体正在思考与执行…"));
            }
        };
    };
}

fn render_chat_stage(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                     active_field: i32, zh: bool, p: const theme::Palette&, dpi: f32) {
    let target_sidx = kcode_workbench::active_target_session(wb);
    let has_s = target_sidx >= 0 && target_sidx < wb.sessions.len;
    let cur_h = if has_s { wb.sessions[target_sidx].harness } else { kcode_model::HARNESS_CLAUDE };
    let cur_am = if has_s { wb.sessions[target_sidx].access_mode } else { kcode_model::ACCESS_AUTO_EDIT };
    let cur_ef = if has_s { wb.sessions[target_sidx].effort } else { kcode_model::EFFORT_MEDIUM };
    let cur_kf = if has_s { wb.sessions[target_sidx].k_first } else { true };
    let running = has_s && wb.sessions[target_sidx].running;
    let bidi_live = has_s && kcode_workbench::is_session_bidi_running(wb, target_sidx);
    let split_ok = kcode_workbench::has_valid_split(wb);
    let goal_on = has_s && wb.sessions[target_sidx].goal_enabled;

    // 47dp KChat-identical ChatHeader
    let _ = main.container(mp, kgpui::div(19201).row(dp(6, dpi)).items_center().w_full().h(dp(47, dpi)).flex_none()
        .pl(dp(12, dpi)).pr(dp(14, dpi)).bg(kgpui::rgba(p.card)), "ChatTopBar") { tb, tbp =>
        if wb.sidebar_collapsed {
            let _ = tb.child(tbp, ghost_chip(19203, false, ACT_SIDEBAR_COLLAPSE, p, dpi), "◧", theme::tr(zh, "Expand sidebar", "展开侧边栏"));
        }
        // Two-line KChat HeaderIdentity (Title + Online/Status subtitle)
        let _ = tb.container(tbp, kgpui::div(19204).column(0).items_start().justify_center().flex_1().overflow_hidden().h(dp(38, dpi)), "HeaderIdentity") { hi, hip =>
            if wb.renaming_session {
                let _ = hi.container(hip, kgpui::div(19205).row(dp(4, dpi)).items_center().w(dp(260, dpi)).h(dp(26, dpi)), "RenameBox") { rb, rbp =>
                    let _ = rb.child(rbp, compact_input(19206, FLD_RENAME_TITLE, active_field, wb.rename_input.len > 0, 24.0, p, dpi), theme::tr(zh, "Thread title…", "输入新标题…"));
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
                if has_s && wb.sessions[target_sidx].model.len > 0 {
                    sub.append(" · ");
                    sub.append(wb.sessions[target_sidx].model[..]);
                }
                if running { sub.append(theme::tr(zh, " · Working…", " · 正在响应…")); }
                else if has_s && wb.sessions[target_sidx].external_session_id.len > 0 { sub.append(theme::tr(zh, " · Resumable", " · 可续聊")); }
                let _ = hs.child(hsp, kgpui::div(192230).text_left().truncate().foreground(p.muted, dp(11, dpi)), sub[..]);
            };
        };

        // Compact header controls: Goal Mode + Fork + Split + Inspector Drawer
        if goal_on && has_s {
            let used = kcode_model::add_tokens_bounded(wb.sessions[target_sidx].input_tokens, wb.sessions[target_sidx].output_tokens);
            let bud = kcode_model::clamp_goal_budget(wb.sessions[target_sidx].goal_budget_tokens);
            let pct = kcode_model::goal_usage_pct(used, bud);
            let _ = tb.child(tbp, pill_btn(192240, true, ACT_GOAL_BUDGET_CYCLE, p, dpi), str("🎯 ", pct, "% / ", bud / 1000, "k"));
        } else {
            let _ = tb.child(tbp, ghost_chip(192240, false, ACT_GOAL_TOGGLE, p, dpi), theme::tr(zh, "🎯 Goal", "🎯 目标"));
        }
        let _ = tb.child(tbp, ghost_chip(192241, false, ACT_CHAT_FORK, p, dpi), theme::tr(zh, "⑂ Fork", "⑂ 分支"));
        let _ = tb.child(tbp, ghost_chip(19226, split_ok, ACT_SPLIT_TOGGLE, p, dpi), theme::tr(zh, "Split", "分屏"));
        if split_ok {
            let _ = tb.child(tbp, ghost_chip(19227, false, ACT_SPLIT_NEXT, p, dpi), theme::tr(zh, "Swap R", "换右栏"));
        }
        let _ = tb.child(tbp, ghost_chip(19215, wb.inspector_open, ACT_DRAWER_TOGGLE, p, dpi),
            if wb.inspector_open { theme::tr(zh, "◫ Close", "◫ 收起") } else { theme::tr(zh, "◫ Inspect", "◫ 检查器") });
    };
    let _ = main.child(mp, kgpui::div(19202).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");

    // Transcript Canvas: Single or Side-by-Side Split
    if split_ok {
        let _ = main.container(mp, kgpui::div(19228).row(dp(10, dpi)).flex_1().w_full().padding(dp(12, dpi), dp(10, dpi)).overflow_hidden(), "SplitChatRow") { sr, srp =>
            render_transcript_pane(sr, srp, SCROLL_TRANSCRIPT, 0, wb.active_session, wb.focused_pane == 0, true, wb, zh, p, dpi);
            render_transcript_pane(sr, srp, SCROLL_TRANSCRIPT_SEC, 1, wb.secondary_session, wb.focused_pane == 1, true, wb, zh, p, dpi);
        };
    } else {
        render_transcript_pane(main, mp, SCROLL_TRANSCRIPT, 0, wb.active_session, true, false, wb, zh, p, dpi);
    }

    // KChat-style Bottom ComposerInset Dock
    let _ = main.container(mp, kgpui::div(19239).column(dp(6, dpi)).w_full().flex_none()
        .px(dp(12, dpi)).pb(dp(10, dpi)).pt(dp(4, dpi)), "BottomDock") { dk, dkp =>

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
                let _ = ac.child(acp, kgpui::div(19255).h(dp(28, dpi)).px(dp(12, dpi)).rounded(dp(7, dpi)).flex_none()
                    .bg(kgpui::rgba(p.green_ink)).foreground(p.on_primary, dp(11.5, dpi)).font_weight(700)
                    .on_click(ACT_APPROVAL_ALLOW), theme::tr(zh, "Approve", "批准"));
                let _ = ac.child(acp, kgpui::div(19256).h(dp(28, dpi)).px(dp(12, dpi)).rounded(dp(7, dpi)).flex_none()
                    .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(11.5, dpi)).font_weight(700)
                    .on_click(ACT_APPROVAL_DENY), theme::tr(zh, "Deny", "拒绝"));
            };
        }

        // Live `/` Slash Command Completion Strip (auto-appears when typing `/`)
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

        // Live `$` Skill Picker Strip (auto-appears when typing `$` or clicking `+`)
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

        // Inline Harness & Model Picker Strip
        if wb.show_harness_bar {
            let _ = dk.container(dkp, kgpui::div(19209).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "HarnessStrip") { hs, hsp =>
                for h in kcode_model::HARNESS_COUNT {
                    let hi = h as i32;
                    let avail = wb.env.harnesses[h].available || hi == kcode_model::HARNESS_CUSTOM;
                    let lbl: u8[>..] = str(if avail { "● " } else { "○ " }, kcode_model::harness_label(hi));
                    let _ = hs.child(hsp, pill_btn(19210 + h, cur_h == hi, ACT_HARNESS_BASE + h, p, dpi), lbl[..]);
                }
                let mod_ph = if wb.model_input.len > 0 { wb.model_input[..] } else { theme::tr(zh, "Model override", "指定模型") };
                let _ = hs.child(hsp, compact_input(19225, FLD_MODEL, active_field, wb.model_input.len > 0, 26.0, p, dpi), mod_ph);
            };
        }

        // KChat-native Composer Box (`rounded(8dp)`, `bg(dark ? 0x18181c : 0xffffff)`, toolbar + input + Send)
        let comp_bg = if p.dark { theme::hex(0x18181c) } else { theme::hex(0xffffff) };
        let comp_focused = active_field == FLD_CHAT_INPUT;
        let _ = dk.container(dkp, kgpui::div(19240).column(dp(6, dpi)).w_full().flex_none()
            .padding(dp(10, dpi), dp(8, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(comp_bg))
            .outline(kgpui::rgba(if comp_focused { p.primary } else { p.line_strong }), dp(1, dpi)), "KChatWorkComposer") { cp, cpp =>

            // Composer prompt input row
            let _ = cp.container(cpp, kgpui::div(19249).row(dp(8, dpi)).items_center().w_full().min_h(dp(34, dpi)), "CompInputRow") { ir, irp =>
                let ph: u8[>..] = if wb.chat_input.len > 0 {
                    wb.chat_input[..]
                } else if running && bidi_live {
                    theme::tr(zh, "Steer running Claude turn live… (Enter)", "实时插话纠偏…（回车发送）")
                } else if running {
                    theme::tr(zh, "Queue follow-up prompt… (Enter)", "输入下一轮排队指令…（回车排队）")
                } else {
                    theme::tr(zh, "Message your coding agent… (`/` commands, `$` skills)", "像聊天一样输入任务指令…（输入 `/` 快捷命令，`$` 战术技能）")
                };
                let _ = ir.child(irp, kgpui::div(19241).min_h(dp(30, dpi)).flex_1().px(dp(4, dpi))
                    .text_left().whitespace_normal()
                    .foreground(if wb.chat_input.len > 0 { p.ink } else { p.faint }, dp(13.5, dpi))
                    .on_click(FLD_FIELD_BASE + FLD_CHAT_INPUT), ph[..]);
                if running {
                    let send_lbl: u8[>..] = if bidi_live {
                        theme::tr(zh, "Steer", "插话")
                    } else if has_s && wb.sessions[target_sidx].queued_count > 0 {
                        str(theme::tr(zh, "Queue", "排队"), " ", wb.sessions[target_sidx].queued_count)
                    } else {
                        theme::tr(zh, "Queue", "排队")
                    };
                    let _ = ir.child(irp, kgpui::div(19243).h(dp(30, dpi)).px(dp(12, dpi)).rounded(dp(7, dpi)).flex_none()
                        .bg(kgpui::rgba(if bidi_live { p.primary } else { p.amber_ink }))
                        .foreground(p.on_primary, dp(12, dpi)).font_weight(600)
                        .on_click(ACT_CHAT_SEND), send_lbl[..]);
                    let _ = ir.child(irp, kgpui::div(19242).h(dp(30, dpi)).px(dp(12, dpi)).rounded(dp(7, dpi)).flex_none()
                        .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(12, dpi)).font_weight(600)
                        .on_click(ACT_CHAT_STOP), theme::tr(zh, "Stop", "停止"));
                } else {
                    let _ = ir.child(irp, kgpui::div(19242).h(dp(30, dpi)).px(dp(14, dpi)).rounded(dp(7, dpi)).flex_none()
                        .bg(kgpui::rgba(if wb.chat_input.len > 0 { p.primary } else { p.line_strong }))
                        .hover(kgpui::rgba(p.primary_hover))
                        .foreground(p.on_primary, dp(12, dpi)).font_weight(600)
                        .on_click(ACT_CHAT_SEND), theme::tr(zh, "Send", "发送"));
                }
            };

            // Integrated KChat-style composer bottom action bar (Agent Controls + On-Demand Tools)
            let _ = cp.container(cpp, kgpui::div(19245).row(dp(4, dpi)).items_center().w_full().h(dp(26, dpi)).overflow_hidden(), "CompToolbar") { cb, cbp =>
                let _ = cb.child(cbp, ghost_chip(19244, wb.show_skill_picker, ACT_SKILL_PICKER_TOGGLE, p, dpi), theme::tr(zh, "+ Skills", "+ 技能"));
                let _ = cb.child(cbp, ghost_chip(19216, false, ACT_ACCESS_CYCLE, p, dpi), kcode_model::access_mode_label(cur_am, zh));
                let _ = cb.child(cbp, ghost_chip(19246, false, ACT_EFFORT_CYCLE, p, dpi), kcode_model::effort_label(cur_ef, zh));
                let _ = cb.child(cbp, ghost_chip(19217, cur_kf, ACT_KFIRST_TOGGLE, p, dpi), "K-First");
                let _ = cb.child(cbp, ghost_chip(19248, wb.show_harness_bar, ACT_HARNESS_BAR_TOGGLE, p, dpi), kcode_model::harness_label(cur_h));
                let _ = cb.child(cbp, kgpui::div(19247).flex_1(), "");
                if has_s && (wb.sessions[target_sidx].input_tokens > 0 || wb.sessions[target_sidx].output_tokens > 0) {
                    let tok_str = str(wb.sessions[target_sidx].input_tokens, "in/", wb.sessions[target_sidx].output_tokens, "out");
                    let _ = cb.child(cbp, kgpui::div(19219).px(dp(4, dpi)).h(dp(20, dpi)).flex_none()
                        .foreground(p.faint, dp(10.5, dpi)).font_mono(), tok_str);
                }
                let _ = cb.child(cbp, ghost_chip(19122, wb.inspector_open && wb.inspector_tab == kcode_model::TAB_GIT, ACT_TAB_BASE + kcode_model::TAB_GIT, p, dpi), theme::tr(zh, "Diff", "变更"));
                let _ = cb.child(cbp, ghost_chip(19121, wb.inspector_open && wb.inspector_tab == kcode_model::TAB_FILES, ACT_TAB_BASE + kcode_model::TAB_FILES, p, dpi), theme::tr(zh, "Files", "文件"));
                let _ = cb.child(cbp, ghost_chip(19123, wb.inspector_open && wb.inspector_tab == kcode_model::TAB_TERMINAL, ACT_TAB_BASE + kcode_model::TAB_TERMINAL, p, dpi), if wb.pty.alive { "PTY ●" } else { "PTY" });
                let _ = cb.child(cbp, ghost_chip(19125, wb.inspector_open && wb.inspector_tab == kcode_model::TAB_TOOLCHAIN, ACT_TAB_BASE + kcode_model::TAB_TOOLCHAIN, p, dpi), if wb.env.k_lsp_available { "K·LSP" } else { "K" });
            };
        };
    };
}

// ---------------------------------------------------------------------------
// On-Demand Right Inspector Drawer (Diff/Worktrees, Files/Search, PTY, K Toolchain)
// ---------------------------------------------------------------------------

fn render_files_panel(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                      active_field: i32, zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = main.container(mp, kgpui::div(19300).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "FilesTop") { ft, ftp =>
        let _ = ft.child(ftp, pill_btn(19301, false, ACT_FILE_UP, p, dpi), "↑");
        let _ = ft.child(ftp, pill_btn(19302, false, ACT_FILE_REFRESH, p, dpi), "↻");
        let qph = if wb.file_query.len > 0 { wb.file_query[..] } else { theme::tr(zh, "Search code (rg)…", "搜索代码 (rg)…") };
        let _ = ft.child(ftp, compact_input(19304, FLD_FILE_QUERY, active_field, wb.file_query.len > 0, 26.0, p, dpi), qph);
        let _ = ft.child(ftp, pill_btn(19305, wb.search_active, ACT_FILE_SEARCH, p, dpi), theme::tr(zh, "Find", "搜索"));
        if wb.search_active { let _ = ft.child(ftp, pill_btn(19306, false, ACT_FILE_SEARCH_CLEAR, p, dpi), "×"); }
    };
    let _ = main.container(mp, kgpui::div(19310).column(dp(8, dpi)).flex_1().w_full().overflow_hidden(), "FilesSplit") { sp, spp =>
        let _ = sp.container(spp, kgpui::div(SCROLL_FILES).column(dp(2, dpi)).w_full().h(dp(190, dpi)).flex_none()
            .padding(dp(6, dpi), dp(6, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.card))
            .outline(kgpui::rgba(p.line), dp(1, dpi)).track_scroll().overflow_hidden(), "FileList") { fl, flp =>
            if wb.search_active {
                for i in wb.search_hits.len {
                    if i >= 55 { break; }
                    let h = wb.search_hits[i];
                    let _ = fl.child(flp, kgpui::div(19500000 + i).h(dp(26, dpi)).w_full().px(dp(6, dpi)).rounded(dp(5, dpi)).flex_none()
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
                    let _ = fl.child(flp, kgpui::div(19510000 + i).h(dp(24, dpi)).w_full().px(dp(6, dpi)).rounded(dp(5, dpi)).flex_none()
                        .text_left().truncate().bg(kgpui::rgba(if active { p.chip } else { p.card }, if active { 1.0 } else { 0.0 }))
                        .hover(kgpui::rgba(p.hover)).foreground(if e.is_dir { p.strong } else { p.ink }, dp(11.5, dpi)).font_mono()
                        .on_click(ACT_FILE_ENTRY_BASE + i), label[..]);
                }
            }
        };
        let _ = sp.container(spp, kgpui::div(19320).column(dp(6, dpi)).flex_1().w_full().padding(dp(8, dpi), dp(8, dpi))
            .rounded(dp(8, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)), "CodePane") { cp, cpp =>
            let _ = cp.container(cpp, kgpui::div(19321).row(dp(5, dpi)).items_center().w_full().h(dp(26, dpi)).flex_none(), "CodeHead") { ch, chp =>
                let title: u8[>..] = if wb.open_file_path.len > 0 { str(wb.open_file_path[..], if wb.open_file_dirty { " *" } else { "" }) }
                    else { theme::tr(zh, "Select a file", "点击上方文件查看") };
                let _ = ch.child(chp, kgpui::div(19322).flex_1().text_left().truncate().foreground(p.strong, dp(11.5, dpi)).font_weight(600).font_mono(), title[..]);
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
                    render_highlighted_code_lines(cs, csp, 19550000, wb.open_file_body[..], wb.open_file_lang[..], 200, true, p, dpi);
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
                    active_field: i32, zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = main.container(mp, kgpui::div(19400).row(dp(4, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "GitTop") { gt, gtp =>
        let _ = gt.child(gtp, pill_btn(19401, wb.git_subtab == kcode_model::GIT_TAB_CHANGES, ACT_GIT_SUB_CHANGES, p, dpi),
            str(theme::tr(zh, "Diff", "变更"), " (", wb.git_changes.len, ")"));
        let _ = gt.child(gtp, pill_btn(19402, wb.git_subtab == kcode_model::GIT_TAB_HISTORY, ACT_GIT_SUB_HISTORY, p, dpi), theme::tr(zh, "Log", "历史"));
        let _ = gt.child(gtp, pill_btn(19403, wb.git_subtab == kcode_model::GIT_TAB_BRANCHES, ACT_GIT_SUB_BRANCHES, p, dpi),
            str(theme::tr(zh, "Worktrees", "工作树"), " (", wb.worktrees.len, ")"));
        let _ = gt.child(gtp, kgpui::div(19404).flex_1(), "");
        let _ = gt.child(gtp, pill_btn(19405, false, ACT_GIT_REFRESH, p, dpi), "↻");
    };

    if wb.git_subtab == kcode_model::GIT_TAB_BRANCHES {
        let _ = main.container(mp, kgpui::div(19420).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "WtCreateBar") { wb_bar, wbp =>
            let wph = if wb.worktree_branch_input.len > 0 { wb.worktree_branch_input[..] } else { theme::tr(zh, "New branch (e.g. feat/x)", "新工作树分支名") };
            let _ = wb_bar.child(wbp, compact_input(19421, FLD_WORKTREE_BRANCH, active_field, wb.worktree_branch_input.len > 0, 26.0, p, dpi), wph);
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
                    .padding(dp(8, dpi), dp(7, dpi)).rounded(dp(7, dpi)).bg(kgpui::rgba(p.sidebar))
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

    if wb.git_subtab == kcode_model::GIT_TAB_HISTORY {
        let _ = main.container(mp, kgpui::div(19409).row(dp(5, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none(), "GitHistFilter") { hf, hfp =>
            let gph = if wb.git_query.len > 0 { wb.git_query[..] } else { theme::tr(zh, "Filter commits…", "筛选提交…") };
            let _ = hf.child(hfp, compact_input(19406, FLD_GIT_QUERY, active_field, wb.git_query.len > 0, 26.0, p, dpi), gph);
            let _ = hf.child(hfp, pill_btn(19407, false, ACT_GIT_SEARCH, p, dpi), theme::tr(zh, "Go", "查"));
        };
    }

    let _ = main.container(mp, kgpui::div(19410).column(dp(8, dpi)).flex_1().w_full().overflow_hidden(), "GitSplit") { gs, gsp =>
        let _ = gs.container(gsp, kgpui::div(SCROLL_GIT_LIST).column(dp(2, dpi)).w_full().h(dp(180, dpi)).flex_none()
            .padding(dp(6, dpi), dp(6, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.card))
            .outline(kgpui::rgba(p.line), dp(1, dpi)).track_scroll().overflow_hidden(), "GitList") { gl, glp =>
            if wb.git_subtab == kcode_model::GIT_TAB_CHANGES {
                for i in wb.git_changes.len {
                    if i >= 80 { break; }
                    let ch = wb.git_changes[i];
                    let active = i == wb.selected_change;
                    let rid = 19620000 + i * 4;
                    let _ = gl.container(glp, kgpui::div(rid).row(dp(5, dpi)).items_center().w_full().h(dp(26, dpi)).flex_none()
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
            } else {
                for i in wb.git_commits.len {
                    if i >= 60 { break; }
                    let c = wb.git_commits[i];
                    let active = i == wb.selected_commit;
                    let _ = gl.child(glp, kgpui::div(19650000 + i).h(dp(26, dpi)).w_full().px(dp(6, dpi)).rounded(dp(5, dpi)).flex_none()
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

fn render_terminal_panel(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                         active_field: i32, zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = main.container(mp, kgpui::div(19500).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "TermTop") { tt, ttp =>
        let pty_lbl: u8[>..] = if wb.pty.alive { str("PTY ● ", wb.pty.rows, "×", wb.pty.cols) } else { "PTY ○" };
        let _ = tt.child(ttp, kgpui::div(19507).px(dp(6, dpi)).h(dp(22, dpi)).rounded(dp(5, dpi)).flex_none()
            .bg(kgpui::rgba(p.chip)).foreground(if wb.pty.alive { p.green_ink } else { p.muted }, dp(10, dpi)).font_weight(700).font_mono(), pty_lbl[..]);
        let _ = tt.child(ttp, kgpui::div(19501).flex_1().text_left().truncate().foreground(p.muted, dp(10.5, dpi)).font_mono(), wb.terminal_cwd[..]);
        let _ = tt.child(ttp, kgpui::div(19505).h(dp(24, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
            .bg(kgpui::rgba(if wb.pty.alive || wb.term_proc.running { p.danger } else { p.tray }))
            .foreground(if wb.pty.alive || wb.term_proc.running { p.on_primary } else { p.muted }, dp(10.5, dpi)).font_weight(600)
            .on_click(ACT_TERM_CTRL_C), "Ctrl-C");
        let _ = tt.child(ttp, pill_btn(19508, false, ACT_TERM_RESTART_PTY, p, dpi), "↻");
        let _ = tt.child(ttp, pill_btn(19506, false, ACT_TERM_CLEAR, p, dpi), theme::tr(zh, "Clear", "清"));
    };
    let _ = main.container(mp, kgpui::div(SCROLL_TERMINAL).column(dp(2, dpi)).flex_1().w_full()
        .padding(dp(10, dpi), dp(8, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(theme::hex(0x111318)))
        .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).track_scroll().overflow_hidden(), "TermOut") { to, top =>
        let body: u8[>..] = if wb.terminal_output.len > 0 { wb.terminal_output[..] }
            else { theme::tr(zh, "Interactive POSIX PTY ready (openpty + posix_spawnp).\n", "交互式 POSIX PTY 终端已就绪。\n") };
        let _ = to.child(top, kgpui::div(19510).w_full().text_left().whitespace_normal()
            .foreground(theme::hex(0xe5e7eb), dp(11.5, dpi)).font_mono(), body[..]);
    };
    let _ = main.container(mp, kgpui::div(19530).row(dp(5, dpi)).items_center().w_full().h(dp(34, dpi)).flex_none(), "TermInput") { ti, tip =>
        let _ = ti.child(tip, kgpui::div(19531).w(dp(14, dpi)).flex_none().foreground(p.green_ink, dp(13, dpi)).font_weight(700).font_mono(), "$");
        let tph = if wb.terminal_input.len > 0 { wb.terminal_input[..] } else { theme::tr(zh, "Shell command…", "输入命令…") };
        let _ = ti.child(tip, compact_input(19532, FLD_TERMINAL, active_field, wb.terminal_input.len > 0, 32.0, p, dpi), tph);
        let _ = ti.child(tip, pill_btn(19533, true, ACT_TERM_RUN, p, dpi), theme::tr(zh, "Run", "跑"));
    };
}

fn render_toolchain_panel(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                          active_field: i32, zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = main.container(mp, kgpui::div(19800).row(dp(6, dpi)).w_full().h(dp(58, dpi)).flex_none(), "TcCards") { row, rp =>
        let _ = row.container(rp, kgpui::div(19801).column(dp(2, dpi)).flex_1().padding(dp(8, dpi), dp(6, dpi))
            .rounded(dp(7, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)), "TcCard1") { c, cp =>
            let _ = c.child(cp, kgpui::div(19802).w_full().text_left().foreground(p.muted, dp(10, dpi)),
                if wb.env.k_lsp_available { "K · k lsp ready" } else { "K Compiler" });
            let ver: u8[>..] = if wb.env.k_available { wb.env.k_version[..] } else { theme::tr(zh, "Not found", "未安装") };
            let _ = c.child(cp, kgpui::div(19803).w_full().text_left().truncate().foreground(if wb.env.k_available { p.green_ink } else { p.danger }, dp(12, dpi)).font_weight(700).font_mono(), ver[..]);
        };
        let _ = row.container(rp, kgpui::div(19807).column(dp(2, dpi)).flex_1().padding(dp(8, dpi), dp(6, dpi))
            .rounded(dp(7, dpi)).bg(kgpui::rgba(p.card)).outline(kgpui::rgba(p.line), dp(1, dpi)), "TcCard3") { c, cp =>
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
        let eph = if wb.verify_entry.len > 0 { wb.verify_entry[..] } else { "main.k" };
        let _ = tb.child(tbp, compact_input(19811, FLD_VERIFY_ENTRY, active_field, wb.verify_entry.len > 0, 26.0, p, dpi), eph);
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
                           active_field: i32, zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = root.container(rp, kgpui::div(19095).column(dp(8, dpi)).w(dp(410, dpi)).h_full().flex_none()
        .padding(dp(10, dpi), dp(10, dpi)).bg(kgpui::rgba(p.sidebar))
        .outline(kgpui::rgba(p.line), dp(1, dpi)), "InspectorDrawer") { dr, drp =>
        let _ = dr.container(drp, kgpui::div(19096).row(dp(4, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none(), "DrawerTabs") { dt, dtp =>
            let _ = dt.child(dtp, pill_btn(19091, wb.inspector_tab == kcode_model::TAB_GIT, ACT_TAB_BASE + kcode_model::TAB_GIT, p, dpi), theme::tr(zh, "Diff", "变更"));
            let _ = dt.child(dtp, pill_btn(19092, wb.inspector_tab == kcode_model::TAB_FILES, ACT_TAB_BASE + kcode_model::TAB_FILES, p, dpi), theme::tr(zh, "Files", "文件"));
            let _ = dt.child(dtp, pill_btn(19093, wb.inspector_tab == kcode_model::TAB_TERMINAL, ACT_TAB_BASE + kcode_model::TAB_TERMINAL, p, dpi), "PTY");
            let _ = dt.child(dtp, pill_btn(19094, wb.inspector_tab == kcode_model::TAB_TOOLCHAIN, ACT_TAB_BASE + kcode_model::TAB_TOOLCHAIN, p, dpi), "K");
            let _ = dt.child(dtp, kgpui::div(19097).flex_1(), "");
            let _ = dt.child(dtp, kgpui::div(19098).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(5, dpi)).flex_none()
                .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(13, dpi)).on_click(ACT_DRAWER_TOGGLE), "×");
        };
        if wb.inspector_tab == kcode_model::TAB_FILES { render_files_panel(dr, drp, wb, active_field, zh, p, dpi); }
        else if wb.inspector_tab == kcode_model::TAB_TERMINAL { render_terminal_panel(dr, drp, wb, active_field, zh, p, dpi); }
        else if wb.inspector_tab == kcode_model::TAB_TOOLCHAIN { render_toolchain_panel(dr, drp, wb, active_field, zh, p, dpi); }
        else { render_git_panel(dr, drp, wb, active_field, zh, p, dpi); }
    };
}

// ---------------------------------------------------------------------------
// Complete KCode 7-Page Settings Suite (Full Parity with Rust KCode Settings)
// ---------------------------------------------------------------------------

fn render_billet_card(parent: kgpui::Elements&, pid: i64, role: i32, wb: const kcode_workbench::Workbench&,
                      zh: bool, p: const theme::Palette&, dpi: f32) {
    let res = kcode_model::resolve_billet(role, wb.billet_overrides[role],
        wb.env.harnesses[0].available, wb.env.harnesses[1].available,
        wb.env.harnesses[2].available, wb.env.harnesses[3].available);
    let st_col = if res.status == kcode_model::BILLET_STATUS_CUSTOM { p.primary }
        else if res.status == kcode_model::BILLET_STATUS_AUTO { p.green_ink }
        else if res.status == kcode_model::BILLET_STATUS_FALLBACK { p.amber_ink }
        else { p.danger };
    let cid = 19700 + role * 8;
    let _ = parent.container(pid, kgpui::div(cid).column(dp(4, dpi)).flex_1().padding(dp(10, dpi), dp(8, dpi))
        .rounded(dp(9, dpi)).bg(kgpui::rgba(p.sidebar)).hover(kgpui::rgba(p.hover))
        .outline(kgpui::rgba(p.line_strong), dp(1, dpi)).on_click(ACT_BILLET_CYCLE_BASE + role), "BilletCard") { bc, bcp =>
        let _ = bc.container(bcp, kgpui::div(cid + 1).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi)), "BilletHead") { bh, bhp =>
            let _ = bh.child(bhp, kgpui::div(cid + 2).w(dp(20, dpi)).h(dp(20, dpi)).rounded(dp(5, dpi)).flex_none()
                .bg(kgpui::rgba(p.primary)).foreground(p.on_primary, dp(11, dpi)).font_weight(700), kcode_model::billet_code(role));
            let _ = bh.child(bhp, kgpui::div(cid + 3).flex_1().text_left().truncate().foreground(p.strong, dp(12, dpi)).font_weight(600),
                kcode_model::billet_name(role, zh));
            let _ = bh.child(bhp, kgpui::div(cid + 4).px(dp(5, dpi)).h(dp(17, dpi)).rounded(dp(4, dpi)).flex_none()
                .bg(kgpui::rgba(p.tray)).foreground(st_col, dp(10, dpi)).font_weight(600), kcode_model::billet_status_label(res.status, zh));
        };
        let _ = bc.child(bcp, kgpui::div(cid + 5).w_full().h(dp(16, dpi)).text_left().truncate()
            .foreground(p.muted, dp(10.5, dpi)).font_mono(), kcode_model::billet_policy_label(role, zh));
        let h_lbl: u8[>..] = if res.harness == kcode_model::HARNESS_AUTO {
            theme::tr(zh, "No agent installed", "未检测到可用智能体")
        } else {
            str(theme::tr(zh, "Bound: ", "绑定: "), kcode_model::harness_label(res.harness),
                if wb.billet_overrides[role] == kcode_model::HARNESS_AUTO { " (Auto)" } else { "" })
        };
        let _ = bc.child(bcp, kgpui::div(cid + 6).w_full().h(dp(16, dpi)).text_left().truncate()
            .foreground(p.ink, dp(11, dpi)).font_weight(500), h_lbl[..]);
    };
}

fn render_settings_view(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                        active_field: i32, zh: bool, p: const theme::Palette&, dpi: f32) {
    // 47dp KChat-aligned Settings Header
    let _ = main.container(mp, kgpui::div(19607).row(dp(8, dpi)).items_center().w_full().h(dp(47, dpi)).flex_none()
        .px(dp(14, dpi)).bg(kgpui::rgba(p.card)), "SettingsTop") { st, stp =>
        if wb.sidebar_collapsed {
            let _ = st.child(stp, ghost_chip(196070, false, ACT_SIDEBAR_COLLAPSE, p, dpi), "◧");
        }
        let _ = st.child(stp, pill_btn(19608, false, ACT_SETTINGS_TOGGLE, p, dpi), theme::tr(zh, "← Back to Chat", "← 返回对话"));
        let _ = st.child(stp, kgpui::div(19609).flex_1().text_left().foreground(p.strong, dp(14.5, dpi)).font_weight(700),
            theme::tr(zh, "KCode Settings", "KCode 设置"));
    };
    let _ = main.child(mp, kgpui::div(19610).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(p.line)), "");

    // Horizontal KCode Settings Page Selector + Content Scroll Area
    let _ = main.container(mp, kgpui::div(19611).row(0).flex_1().w_full().overflow_hidden(), "SettingsBody") { sb, sbp =>
        // Left KCode Settings Page Menu (exact Rust KCode settings nav structure!)
        let _ = sb.container(sbp, kgpui::div(19612).column(dp(3, dpi)).w(dp(168, dpi)).h_full().flex_none()
            .padding(dp(10, dpi), dp(12, dpi)).bg(kgpui::rgba(p.sidebar)), "SetNav") { sn, snp =>
            for ti in kcode_model::SET_TAB_COUNT {
                let on = wb.settings_tab == ti;
                let _ = sn.child(snp, kgpui::div(19620 + ti).h(dp(32, dpi)).w_full().px(dp(10, dpi)).rounded(dp(7, dpi))
                    .text_left().bg(kgpui::rgba(if on { p.chip } else { p.sidebar }, if on { 1.0 } else { 0.0 }))
                    .hover(kgpui::rgba(p.hover))
                    .foreground(if on { p.strong } else { p.muted }, dp(12.5, dpi)).font_weight(if on { 600 } else { 500 })
                    .on_click(ACT_SET_TAB_BASE + ti), kcode_model::settings_tab_label(ti, zh));
            }
        };
        let _ = sb.child(sbp, kgpui::div(19613).w(dp(1, dpi)).h_full().flex_none().bg(kgpui::rgba(p.line)), "");

        // Right Active Settings Page Content
        let _ = sb.container(sbp, kgpui::div(SCROLL_ORCHESTRATION).column(dp(10, dpi)).flex_1().h_full()
            .padding(dp(20, dpi), dp(16, dpi)).track_scroll().overflow_hidden(), "SetPage") { sc, scp =>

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
                    .padding(dp(12, dpi), dp(10, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi)), "WtDirBox") { wd, wdp =>
                    let _ = wd.child(wdp, kgpui::div(19873).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(600),
                        theme::tr(zh, "Custom Git Worktrees Directory", "Git Worktrees 自定义目录"));
                    let wph = if wb.settings.worktree_custom_dir.len > 0 { wb.settings.worktree_custom_dir[..] } else { "~/.kcode/worktrees (default)" };
                    let _ = wd.child(wdp, compact_input(19874, FLD_WT_CUSTOM_DIR, active_field, wb.settings.worktree_custom_dir.len > 0, 28.0, p, dpi), wph);
                };

            } else if wb.settings_tab == kcode_model::SET_TAB_PROVIDERS {
                let _ = sc.container(scp, kgpui::div(19631).row(dp(8, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none(), "ProvHead") { ph, php =>
                    let _ = ph.child(php, kgpui::div(19632).flex_1().text_left().foreground(p.strong, dp(15, dpi)).font_weight(700),
                        theme::tr(zh, "Local Coding Agents & Engine Settings", "本地编程智能体与引擎设置"));
                    let _ = ph.child(php, pill_btn(19633, false, ACT_REPROBE_ENV, p, dpi), theme::tr(zh, "↻ Re-Probe", "↻ 重新检测"));
                };
                for h in kcode_model::HARNESS_COUNT {
                    let hi = h as i32;
                    let info = wb.env.harnesses[h];
                    let hid = 19880 + h * 4;
                    let _ = sc.container(scp, kgpui::div(hid).row(dp(8, dpi)).items_center().w_full().h(dp(46, dpi)).flex_none()
                        .px(dp(12, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi)), "ProvRow") { pr, prp =>
                        let _ = pr.child(prp, kgpui::div(hid + 1).w(dp(26, dpi)).h(dp(26, dpi)).rounded_full().flex_none()
                            .bg(kgpui::rgba(harness_avatar_color(hi, p))).foreground(theme::hex(0xffffff), dp(10.5, dpi)).font_weight(700), harness_avatar_code(hi));
                        let _ = pr.container(prp, kgpui::div(hid + 2).column(dp(1, dpi)).flex_1().overflow_hidden(), "PrInfo") { pi, pip =>
                            let _ = pi.child(pip, kgpui::div(hid + 3).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(600), kcode_model::harness_label(hi));
                            let detail: u8[>..] = if info.available && info.version.len > 0 { str(info.version[..], " · ", info.executable[..]) }
                                else if info.available { info.executable[..] }
                                else { theme::tr(zh, "Not installed on this machine", "本机未检测到此 CLI") };
                            let _ = pi.child(pip, kgpui::div(19900 + h).w_full().text_left().truncate().foreground(if info.available { p.green_ink } else { p.faint }, dp(11, dpi)).font_mono(), detail[..]);
                        };
                    };
                }
                // Agent Engine Toggles (exact Rust KCode Providers page!)
                render_toggle_row(sc, scp, 19910, theme::tr(zh, "Native Subagents", "原生子智能体（Native Subagents）"),
                    theme::tr(zh, "Allow harnesses to spawn native subagents during complex tasks.", "允许智能体在复杂任务中拉起原生子智能体协作。"), wb.settings.native_subagents, ACT_SETTING_TOGGLE_BASE + 7, p, dpi);
                render_toggle_row(sc, scp, 19916, theme::tr(zh, "Code Mode", "代码优先模式（Code Mode）"),
                    theme::tr(zh, "Prioritize concise patch & verification workflows over long prose.", "优先以精准改码与验证闭环推进任务。"), wb.settings.code_mode, ACT_SETTING_TOGGLE_BASE + 8, p, dpi);
                render_toggle_row(sc, scp, 19922, theme::tr(zh, "KCode MCP Only (strict)", "仅使用 KCode 托管 MCP（严格模式）"),
                    theme::tr(zh, "Pass --strict-mcp-config to Claude so only KCode MCP servers load.", "启动 Claude 时传入 --strict-mcp-config，隔离外部 MCP。"), wb.settings.kcode_mcp_only, ACT_SETTING_TOGGLE_BASE + 9, p, dpi);

                // Defaults & Custom CLI Row
                let _ = sc.container(scp, kgpui::div(19928).row(dp(6, dpi)).items_center().w_full().h(dp(34, dpi)).flex_none(), "DefRow") { dr, drp =>
                    let _ = dr.child(drp, kgpui::div(19929).flex_none().foreground(p.muted, dp(12, dpi)), theme::tr(zh, "New chat defaults:", "新会话默认:"));
                    let _ = dr.child(drp, pill_btn(19930, false, ACT_DEF_ACCESS_CYCLE, p, dpi), kcode_model::access_mode_label(wb.settings.default_access_mode, zh));
                    let _ = dr.child(drp, pill_btn(19931, false, ACT_DEF_EFFORT_CYCLE, p, dpi), kcode_model::effort_label(wb.settings.default_effort, zh));
                    let _ = dr.child(drp, pill_btn(19932, wb.settings.default_k_first, ACT_DEF_KFIRST_TOGGLE, p, dpi), "K-First");
                };
                let _ = sc.container(scp, kgpui::div(19222).row(dp(6, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "CustomCfg") { cc, ccp =>
                    let exec_ph = if wb.custom_exec.len > 0 { wb.custom_exec[..] } else { theme::tr(zh, "Custom CLI path", "自定义 CLI 路径") };
                    let _ = cc.child(ccp, compact_input(19223, FLD_CUSTOM_EXEC, active_field, wb.custom_exec.len > 0, 28.0, p, dpi), exec_ph);
                    let args_ph = if wb.custom_args.len > 0 { wb.custom_args[..] } else { theme::tr(zh, "Extra args", "附加参数") };
                    let _ = cc.child(ccp, compact_input(19224, FLD_CUSTOM_ARGS, active_field, wb.custom_args.len > 0, 28.0, p, dpi), args_ph);
                    let mod_ph = if wb.model_input.len > 0 { wb.model_input[..] } else { theme::tr(zh, "Model override", "指定模型") };
                    let _ = cc.child(ccp, compact_input(19225, FLD_MODEL, active_field, wb.model_input.len > 0, 28.0, p, dpi), mod_ph);
                };

            } else if wb.settings_tab == kcode_model::SET_TAB_ORCHESTRATION {
                let _ = sc.child(scp, kgpui::div(19600).w_full().h(dp(22, dpi)).flex_none().text_left()
                    .foreground(p.strong, dp(15, dpi)).font_weight(700),
                    theme::tr(zh, "7-Billet Command Orchestration (Click any billet to cycle harness)", "7 岗位多智能体指挥编排（点击任意岗位切换智能体绑定）"));
                let _ = sc.container(scp, kgpui::div(19601).row(dp(8, dpi)).w_full().h(dp(76, dpi)).flex_none(), "Tier1") { t1, t1p =>
                    render_billet_card(t1, t1p, kcode_model::BILLET_O, wb, zh, p, dpi);
                };
                let _ = sc.container(scp, kgpui::div(19602).row(dp(8, dpi)).w_full().h(dp(76, dpi)).flex_none(), "Tier2") { t2, t2p =>
                    render_billet_card(t2, t2p, kcode_model::BILLET_B, wb, zh, p, dpi);
                    render_billet_card(t2, t2p, kcode_model::BILLET_R, wb, zh, p, dpi);
                };
                let _ = sc.container(scp, kgpui::div(19603).row(dp(8, dpi)).w_full().h(dp(76, dpi)).flex_none(), "Tier3") { t3, t3p =>
                    render_billet_card(t3, t3p, kcode_model::BILLET_M, wb, zh, p, dpi);
                    render_billet_card(t3, t3p, kcode_model::BILLET_S, wb, zh, p, dpi);
                };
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
                    let _ = sc.container(scp, kgpui::div(sid).row(dp(8, dpi)).items_center().w_full().h(dp(36, dpi)).flex_none()
                        .px(dp(10, dpi)).rounded(dp(7, dpi)).bg(kgpui::rgba(p.sidebar)).hover(kgpui::rgba(p.hover))
                        .outline(kgpui::rgba(p.line), dp(1, dpi)).on_click(ACT_SKILL_USE_BASE + i), "SkillRow") { sr, srp =>
                        let _ = sr.child(srp, kgpui::div(sid + 1).w(dp(86, dpi)).flex_none().text_left().foreground(p.primary, dp(12, dpi)).font_weight(700).font_mono(), kcode_model::skill_name(i));
                        let _ = sr.child(srp, kgpui::div(sid + 2).px(dp(6, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none().bg(kgpui::rgba(p.tray)).foreground(p.muted, dp(10, dpi)), ph_lbl);
                        let _ = sr.child(srp, kgpui::div(sid + 3).flex_1().text_left().truncate().foreground(p.ink, dp(12, dpi)), kcode_model::skill_summary(i, zh));
                    };
                }

            } else if wb.settings_tab == kcode_model::SET_TAB_MCP {
                let _ = sc.child(scp, kgpui::div(19634).w_full().text_left().foreground(p.strong, dp(15, dpi)).font_weight(700),
                    theme::tr(zh, "MCP Servers (Auto-attached via --mcp-config)", "MCP 服务管理（自动生成 --mcp-config 挂载给智能体）"));
                // Add custom MCP server form
                let _ = sc.container(scp, kgpui::div(19635).row(dp(5, dpi)).items_center().w_full().h(dp(32, dpi)).flex_none(), "McpAdd") { ma, map =>
                    let _ = ma.child(map, pill_btn(19636, false, ACT_MCP_TRANSPORT_TOGGLE, p, dpi), if wb.mcp_transport_input == kcode_model::MCP_STDIO { "Stdio" } else { "HTTP" });
                    let _ = ma.child(map, compact_input(19637, FLD_MCP_NAME, active_field, wb.mcp_name_input.len > 0, 28.0, p, dpi), if wb.mcp_name_input.len > 0 { wb.mcp_name_input[..] } else { theme::tr(zh, "Name", "名称") });
                    let _ = ma.child(map, compact_input(19638, FLD_MCP_TARGET, active_field, wb.mcp_target_input.len > 0, 28.0, p, dpi), if wb.mcp_target_input.len > 0 { wb.mcp_target_input[..] } else { theme::tr(zh, "Command or https://…", "命令或 URL") });
                    let _ = ma.child(map, compact_input(19639, FLD_MCP_ARGS, active_field, wb.mcp_args_input.len > 0, 28.0, p, dpi), if wb.mcp_args_input.len > 0 { wb.mcp_args_input[..] } else { theme::tr(zh, "Args (opt)", "参数（可选）") });
                    let _ = ma.child(map, pill_btn(19640, true, ACT_MCP_ADD, p, dpi), theme::tr(zh, "+ Add", "+ 添加"));
                };
                for mi in wb.mcp_servers.len {
                    if mi >= 24 { break; }
                    let m = wb.mcp_servers[mi];
                    let mid = 19710000 + mi * 6;
                    let _ = sc.container(scp, kgpui::div(mid).row(dp(8, dpi)).items_center().w_full().h(dp(44, dpi)).flex_none()
                        .px(dp(12, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi)), "McpRow") { mr, mrp =>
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
                    let ph = if wb.workspace_input.len > 0 { wb.workspace_input[..] } else { theme::tr(zh, "Add project absolute path…", "输入新项目绝对路径…") };
                    let _ = pa.child(pap, compact_input(19643, FLD_WORKSPACE_PATH, active_field, wb.workspace_input.len > 0, 28.0, p, dpi), ph);
                    let _ = pa.child(pap, pill_btn(19644, true, ACT_WS_APPLY, p, dpi), theme::tr(zh, "+ Add Project", "+ 添加项目"));
                };
                for wi in wb.workspaces.len {
                    if wi >= 24 { break; }
                    let w = wb.workspaces[wi];
                    let wid2 = 19720000 + wi * 6;
                    let is_act = wi == wb.active_workspace;
                    let _ = sc.container(scp, kgpui::div(wid2).row(dp(8, dpi)).items_center().w_full().h(dp(48, dpi)).flex_none()
                        .px(dp(12, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.sidebar))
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
                // Archived Threads page
                let _ = sc.child(scp, kgpui::div(19645).w_full().text_left().foreground(p.strong, dp(15, dpi)).font_weight(700),
                    theme::tr(zh, "Archived Conversations", "已归档的智能体对话"));
                var arch_n: i64 = 0;
                for si in wb.sessions.len {
                    let s = wb.sessions[si];
                    if !s.archived { continue; }
                    arch_n += 1;
                    let aid = 19730000 + si * 5;
                    let _ = sc.container(scp, kgpui::div(aid).row(dp(8, dpi)).items_center().w_full().h(dp(44, dpi)).flex_none()
                        .px(dp(12, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line), dp(1, dpi)), "ArchRow") { ar, arp =>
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
}

// ---------------------------------------------------------------------------
// Root Entrypoint for KChat's Work Page (`NAV_KCODE`)
// ---------------------------------------------------------------------------

fn render(ac: kgpui::Elements&, acp: i64, wb: const kcode_workbench::Workbench&,
          active_field: i32, sidebar_w: f32, split_hot: bool,
          zh: bool, p: const theme::Palette&, dpi: f32) {
    let _ = ac.container(acp, kgpui::div(19000).row(0).flex_1().w_full().h_full()
        .bg(kgpui::rgba(p.card)), "KCodeWorkbench") { root, rp =>
        if !wb.sidebar_collapsed {
            render_left_rail(root, rp, wb, active_field, sidebar_w, split_hot, zh, p, dpi);
        }
        let _ = root.container(rp, kgpui::div(19099).column(0).flex_1().h_full().overflow_hidden()
            .bg(kgpui::rgba(p.card)), "KCodeStage") { main, mp =>
            if wb.settings_open {
                render_settings_view(main, mp, wb, active_field, zh, p, dpi);
            } else {
                render_chat_stage(main, mp, wb, active_field, zh, p, dpi);
            }
        };
        if wb.inspector_open && !wb.settings_open {
            render_inspector_drawer(root, rp, wb, active_field, zh, p, dpi);
        }
    };
}
