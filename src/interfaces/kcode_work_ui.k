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
const FLD_CMD_PALETTE:     i32 = 81;
const FLD_PLUS_SEARCH:     i32 = 82;
const FLD_GOAL_BUDGET:     i32 = 83;
const FLD_ARCHIVED_SEARCH: i32 = 84;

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
const ACT_SLASH_CMD_BASE:        i64 = 7904; // 7904..7918 (15 slash cmds)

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

// Extended action IDs (8200..12199 — zero overlap with ui.k 200..6500 & fields 8000..8099!)
const ACT_EXT_MIN:                   i64 = 8200;
const ACT_EXT_MAX:                   i64 = 12199;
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
const ACT_SCROLL_BOTTOM:             i64 = 8219;
const ACT_ACCESS_SET_BASE:           i64 = 8220; // 8220..8223 (4 tiers)
const ACT_APPROVAL_ALWAYS:           i64 = 8224;
const ACT_FIND_PREV:                 i64 = 8225;
const ACT_FIND_NEXT:                 i64 = 8226;
const ACT_CTX_RENAME:                i64 = 8227;
const ACT_CTX_FORK:                  i64 = 8228;
const ACT_CTX_SPLIT:                 i64 = 8229;
const ACT_EFFORT_SET_BASE:           i64 = 8230; // 8230..8233 (4 levels)
const ACT_PR_FILTER_BASE:            i64 = 8234; // 8234..8236 (Mine/Review/All)
const ACT_PR_PAGE_CLOSE:             i64 = 8237;
const ACT_INSPECTOR_EXPAND:          i64 = 8238;
const ACT_MODEL_EXPAND_TOGGLE:       i64 = 8239;
const ACT_GOAL_BUDGET_SET_BASE:      i64 = 8240; // 8240..8245 (6 budgets)
const ACT_MCP_ADD_TOGGLE:            i64 = 8246;
const ACT_SIDEBAR_SORT_TOGGLE:       i64 = 8247;
const ACT_ARCHIVED_CLEAR_ALL:        i64 = 8248;
const ACT_QUICK_PROMPT_BASE:         i64 = 8250; // 8250..8253 (4 starter cards)
const ACT_PLUS_ACTION_BASE:          i64 = 8254; // 8254..8259 (6 plus-menu commands)
const ACT_WS_COLLAPSE_BASE:          i64 = 8260; // 8260..8283 (24)
const ACT_QUEUE_EDIT_BASE:           i64 = 8284; // 8284..8291 (8)
const ACT_QUEUE_STEER_BASE:          i64 = 8292; // 8292..8299 (8)
const ACT_FILE_TAB_SELECT_BASE:      i64 = 8300; // 8300..8307 (8)
const ACT_FILE_TAB_CLOSE_BASE:       i64 = 8310; // 8310..8317 (8)
const ACT_ATTACH_REMOVE_BASE:        i64 = 8320; // 8320..8327 (8)
const ACT_QUEUE_REMOVE_BASE:         i64 = 8328; // 8328..8335 (8)
const ACT_BILLET_EDIT_BASE:          i64 = 8340; // 8340..8346 (7)
const ACT_BILLET_MODAL_HARNESS_BASE: i64 = 8350; // 8350..8358 (Auto + 8 harnesses)
const ACT_PR_PAGE_OPEN:              i64 = 8359;
const ACT_CMD_PALETTE_TOGGLE:        i64 = 8360;
const ACT_CMD_PALETTE_CLOSE:         i64 = 8361;
const ACT_CMD_PALETTE_SCOPE_BASE:    i64 = 8362; // 8362..8366 (5 scopes)
const ACT_CMD_PALETTE_EXEC_BASE:     i64 = 8370; // 8370..8399 (30 palette entries)
const ACT_SESSION_PIN_BASE:          i64 = 8400; // 8400..8463 (64)
const ACT_SESSION_MENU_BASE:         i64 = 8470; // 8470..8533 (64)
const ACT_ACTIVITY_GROUP_BASE:       i64 = 8534; // 8534..8597 (64)
const ACT_TOOL_TOGGLE_BASE:          i64 = 8600; // 8600..9099 (500)
const ACT_TOOL_OPEN_FILE_BASE:       i64 = 9100; // 9100..9599 (500)
const ACT_COPY_ITEM_BASE:            i64 = 9600; // 9600..10099 (500, handled in main.k)
const ACT_COPY_CODE_BASE:            i64 = 10100; // 10100..12099 (500*4 code blocks, handled in main.k)
const ACT_NAV_BACK:                  i64 = 12100;
const ACT_NAV_FORWARD:               i64 = 12101;
const ACT_OPEN_TAB_SELECT_BASE:      i64 = 12102; // 12102..12107 (6)
const ACT_OPEN_TAB_CLOSE_BASE:       i64 = 12108; // 12108..12113 (6)
const ACT_TERM_TAB_NEW:              i64 = 12114;
const ACT_TERM_TAB_SELECT_BASE:      i64 = 12115; // 12115..12118 (4)
const ACT_TERM_TAB_CLOSE_BASE:       i64 = 12119; // 12119..12122 (4)
const ACT_INSPECTOR_HOME_TOGGLE:     i64 = 12123;
const ACT_GITHUB_OPEN_PRS_TOGGLE:    i64 = 12124;
const ACT_SETTINGS_GENERAL_OPEN:     i64 = 12125;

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
    return field >= FLD_CHAT_INPUT && field <= FLD_ARCHIVED_SEARCH;
}

fn is_work_action(act: i64) -> bool {
    return (act >= ACT_MIN && act <= ACT_MAX) || (act >= ACT_EXT_MIN && act <= ACT_EXT_MAX);
}

// ---------------------------------------------------------------------------
// Text Input / Backspace / Clear / Enter / Escape Dispatch for Work Fields
// ---------------------------------------------------------------------------

fn pop_utf8_32(s: u8[..32]&) {
    if s.len == 0 { return; }
    var n = s.len - 1;
    while n > 0 && (s[n] & 0xc0) == 0x80 { n -= 1; }
    var tmp: u8[>..] = [];
    if n > 0 { tmp.append(s[..n]); }
    s.clear();
    if tmp.len > 0 { s.append(tmp[..]); }
}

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
    if field == FLD_CMD_PALETTE { out.append(wb.cmd_palette_query[..]); return out.len > 0; }
    if field == FLD_PLUS_SEARCH { out.append(wb.plus_query[..]); return out.len > 0; }
    if field == FLD_GOAL_BUDGET { out.append(wb.goal_budget_input[..]); return out.len > 0; }
    if field == FLD_ARCHIVED_SEARCH { out.append(wb.archived_query[..]); return out.len > 0; }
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
    if field == FLD_CMD_PALETTE { return wb.cmd_palette_query.len > 0; }
    if field == FLD_PLUS_SEARCH { return wb.plus_query.len > 0; }
    if field == FLD_GOAL_BUDGET { return wb.goal_budget_input.len > 0; }
    if field == FLD_ARCHIVED_SEARCH { return wb.archived_query.len > 0; }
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
    if field == FLD_CMD_PALETTE { if wb.cmd_palette_query.len == 0 { return false; } wb.cmd_palette_query.clear(); wb.cmd_palette_idx = 0; return true; }
    if field == FLD_PLUS_SEARCH { if wb.plus_query.len == 0 { return false; } wb.plus_query.clear(); return true; }
    if field == FLD_GOAL_BUDGET { if wb.goal_budget_input.len == 0 { return false; } wb.goal_budget_input.clear(); return true; }
    if field == FLD_ARCHIVED_SEARCH { if wb.archived_query.len == 0 { return false; } wb.archived_query.clear(); return true; }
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
        kcode_workbench::chat_undo_push(wb);
        wb.completion_idx = 0;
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
        if room > 0 {
            wb.transcript_find_query.append(clean[..kcode_model::utf8_prefix(clean[..], room)]);
            wb.find_match_idx = 0;
        }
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
    if field == FLD_CMD_PALETTE {
        let room = 128 - wb.cmd_palette_query.len;
        if room > 0 {
            wb.cmd_palette_query.append(clean[..kcode_model::utf8_prefix(clean[..], room)]);
            wb.cmd_palette_idx = 0;
        }
        return true;
    }
    if field == FLD_PLUS_SEARCH {
        let room = 64 - wb.plus_query.len;
        if room > 0 { wb.plus_query.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_GOAL_BUDGET {
        let room = 32 - wb.goal_budget_input.len;
        if room > 0 { wb.goal_budget_input.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
        return true;
    }
    if field == FLD_ARCHIVED_SEARCH {
        let room = 128 - wb.archived_query.len;
        if room > 0 { wb.archived_query.append(clean[..kcode_model::utf8_prefix(clean[..], room)]); }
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
    if left == right { return false; }
    kcode_workbench::chat_undo_push(wb);
    wb.completion_idx = 0;
    if !kcode_workbench::replace_chat_draft(wb, left, right, "") { return false; }
    chat_snap_cursor(wb);
    return true;
}

fn chat_erase_word(wb: kcode_workbench::Workbench&) -> bool {
    let a, b = kcode_workbench::chat_draft_range(wb);
    var left = a;
    let right = b;
    if left == right { left = composer::word_prev(wb.chat_input[..], left); }
    if left == right { return false; }
    kcode_workbench::chat_undo_push(wb);
    wb.completion_idx = 0;
    if !kcode_workbench::replace_chat_draft(wb, left, right, "") { return false; }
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
    if field == FLD_TRANSCRIPT_FIND { pop_utf8_128(wb.transcript_find_query); wb.find_match_idx = 0; return true; }
    if field == FLD_GIT_COMMIT_MSG { pop_utf8_256(wb.git_commit_msg); return true; }
    if field == FLD_BILLET_MODEL { pop_utf8_128(wb.billet_model_input); return true; }
    if field == FLD_SETTINGS_SEARCH { pop_utf8_128(wb.settings_query); return true; }
    if field == FLD_CMD_PALETTE { pop_utf8_128(wb.cmd_palette_query); wb.cmd_palette_idx = 0; return true; }
    if field == FLD_PLUS_SEARCH { pop_utf8_64(wb.plus_query); return true; }
    if field == FLD_GOAL_BUDGET { pop_utf8_32(wb.goal_budget_input); return true; }
    if field == FLD_ARCHIVED_SEARCH { pop_utf8_128(wb.archived_query); return true; }
    return false;
}

// ---------------------------------------------------------------------------
// Live `/` Command & `$` Skill Completion Engine + Transcript Find Helpers
// ---------------------------------------------------------------------------

fn active_dollar_token(wb: const kcode_workbench::Workbench&, out: u8[..64]&) -> bool {
    out.clear();
    let cur = kcode_workbench::chat_cursor_at(wb);
    if cur <= 0 || cur > wb.chat_input.len { return false; }
    var i = cur - 1;
    while i >= 0 {
        let ch = wb.chat_input[i];
        if ch == '$' {
            if i == 0 || wb.chat_input[i - 1] == ' ' || wb.chat_input[i - 1] == '\n' || wb.chat_input[i - 1] == '\t' {
                kcode_model::copy64(out, wb.chat_input[i..cur]);
                return true;
            }
            return false;
        }
        if ch == ' ' || ch == '\n' || ch == '\t' { return false; }
        i -= 1;
    }
    return false;
}

fn completion_mode(wb: const kcode_workbench::Workbench&) -> i32 {
    let ci = trim(wb.chat_input[..]);
    if ci.len > 0 && ci[0] == '/' && find(ci, " ") < 0 { return 1; }
    var tok: u8[..64] = "";
    if active_dollar_token(wb, tok) { return 2; }
    return 0;
}

fn completion_collect(wb: const kcode_workbench::Workbench&, mode: i32, indices: i32[>..]&) {
    indices.clear();
    if mode == 1 {
        let ci = trim(wb.chat_input[..]);
        for si in kcode_model::SLASH_CMD_COUNT {
            let cname = kcode_model::slash_cmd_name(si);
            if ci.len > 1 && find(cname, ci) < 0 { continue; }
            indices.push(si);
            if indices.len >= 7 { break; }
        }
        return;
    }
    if mode == 2 {
        var tok: u8[..64] = "";
        let has_tok = active_dollar_token(wb, tok);
        for si in kcode_model::SKILL_COUNT {
            let sname = kcode_model::skill_name(si);
            if has_tok && tok.len > 1 && find(sname, tok[..]) < 0 { continue; }
            indices.push(si);
            if indices.len >= 7 { break; }
        }
    }
}

fn completion_move(wb: kcode_workbench::Workbench&, delta: i32) -> bool {
    let mode = completion_mode(wb);
    if mode == 0 { return false; }
    var idxs: i32[>..] = [];
    completion_collect(wb, mode, idxs);
    if idxs.len == 0 { return false; }
    let d: i32 = if delta > 0 { 1 } else if delta < 0 { -1 } else { 0 };
    wb.completion_idx = kcode_model::wrap_index(wb.completion_idx, d, idxs.len as i32);
    return true;
}

fn completion_accept(wb: kcode_workbench::Workbench&, active_field: i32&, zh: bool, now_ms: i64) -> bool {
    let mode = completion_mode(wb);
    if mode == 0 { return false; }
    var idxs: i32[>..] = [];
    completion_collect(wb, mode, idxs);
    if idxs.len == 0 { return false; }
    let sel = kcode_model::clamp_completion_index(wb.completion_idx, idxs.len as i32);
    let chosen = idxs[sel];
    wb.completion_idx = 0;
    if mode == 1 {
        let cmd = kcode_model::slash_cmd_name(chosen);
        if cmd == "/dispatch" || cmd == "/rename" {
            kcode_workbench::chat_undo_push(wb);
            wb.chat_input.clear();
            wb.chat_input.append(if cmd == "/dispatch" { "/dispatch B " } else { "/rename " });
            wb.chat_cursor = -1;
            wb.chat_anchor = -1;
            active_field = FLD_CHAT_INPUT;
            return true;
        }
        wb.chat_input.clear();
        wb.chat_cursor = -1;
        wb.chat_anchor = -1;
        let _ = kcode_workbench::try_execute_slash_command(wb, cmd, now_ms);
        return true;
    }
    let _ = kcode_workbench::insert_skill_token(wb, chosen, zh);
    active_field = FLD_CHAT_INPUT;
    return true;
}

fn collect_find_matches(wb: const kcode_workbench::Workbench&, sidx: i64, fq: const u8[:], out: i64[>..]&) {
    out.clear();
    if fq.len == 0 || sidx < 0 || sidx >= wb.sessions.len { return; }
    let sid = wb.sessions[sidx].id[..];
    for i in wb.items.len {
        let it = wb.items[i];
        if it.session_id[..] != sid { continue; }
        if find(it.text[..], fq) >= 0 || find(it.tool_name[..], fq) >= 0 || find(it.tool_summary[..], fq) >= 0 {
            out.push(i);
        }
    }
}

fn extract_code_block(wb: const kcode_workbench::Workbench&, code_key: i64, out: u8[>..]&) -> bool {
    out.clear();
    let item_idx = code_key / 4;
    let target_blk = code_key % 4;
    if item_idx < 0 || item_idx >= wb.items.len || target_blk < 0 { return false; }
    let text = wb.items[item_idx].text[..];
    var pos: i64 = 0;
    var blk: i64 = 0;
    while pos < text.len && blk <= target_blk {
        let fence = find(text[pos..], "```");
        if fence < 0 { return false; }
        let fstart = pos + fence;
        var code_s = fstart + 3;
        while code_s < text.len && text[code_s] != '\n' { code_s += 1; }
        if code_s < text.len && text[code_s] == '\n' { code_s += 1; }
        let close_rel = find(text[code_s..], "```");
        let code_e = if close_rel >= 0 { code_s + close_rel } else { text.len };
        if blk == target_blk {
            out.append(text[code_s..code_e]);
            return out.len > 0;
        }
        blk += 1;
        if close_rel < 0 { return false; }
        pos = code_e + 3;
    }
    return false;
}

fn tooltip_for_id(id: i64, zh: bool) -> const u8[:] {
    if id == 19016 { return theme::tr(zh, "Collapse sidebar (⌘B)", "收起侧栏 (⌘B)"); }
    if id == 190075 { return theme::tr(zh, "Open project folder (⌘O)", "打开项目文件夹 (⌘O)"); }
    if id == 190076 { return theme::tr(zh, "Add project path", "输入项目路径"); }
    if id == 190155 { return theme::tr(zh, "Sidebar view options", "侧栏显示选项"); }
    if id == 19124 { return theme::tr(zh, "Work settings (⌘,)", "工作区设置 (⌘,)"); }
    if id == 19203 || id == 196070 { return theme::tr(zh, "Expand sidebar (⌘B)", "展开侧栏 (⌘B)"); }
    if id == 192239 { return theme::tr(zh, "Find in chat (⌘F)", "在对话中查找 (⌘F)"); }
    if id == 192241 { return theme::tr(zh, "Fork conversation", "分支对话"); }
    if id == 19226 { return theme::tr(zh, "Split view", "分屏对比"); }
    if id == 19227 { return theme::tr(zh, "Swap right pane", "切换右侧会话"); }
    if id == 19215 { return theme::tr(zh, "Toggle Inspector (⌘J)", "开关检查器 (⌘J)"); }
    if id == 192440 { return theme::tr(zh, "Modes, skills, files & MCP", "模式、技能、文件与 MCP"); }
    if id == 19246 { return theme::tr(zh, "Project & Git Worktree", "项目与 Git 工作树"); }
    if id == 192240 { return theme::tr(zh, "Context & Goal budget", "上下文与目标预算"); }
    if id == 19301 { return theme::tr(zh, "Parent directory", "上级目录"); }
    if id == 19302 || id == 19405 { return theme::tr(zh, "Refresh", "刷新"); }
    if id == 19508 { return theme::tr(zh, "Restart PTY", "重启 PTY"); }
    if id == 19506 { return theme::tr(zh, "Clear terminal", "清屏"); }
    if id == 19098 { return theme::tr(zh, "Close Inspector (⌘J)", "关闭检查器 (⌘J)"); }
    if id == 190985 { return theme::tr(zh, "Expand / restore Inspector full stage", "全屏展开 / 恢复检查器"); }
    if id == 190052 { return theme::tr(zh, "Back", "后退"); }
    if id == 190053 { return theme::tr(zh, "Forward", "前进"); }
    return "";
}

// ---------------------------------------------------------------------------
// ⌘K 5-Scope Command Palette Engine (All / Sessions / Commands / Files / Settings)
// ---------------------------------------------------------------------------

struct PaletteEntry {
    scope: i32,          // PALETTE_SCOPE_SESSIONS..SETTINGS
    kind: i32,           // 1=session, 2=action, 3=file, 4=setting_tab
    arg: i64,            // session idx / action id / file entry idx / settings tab
    title: u8[..96],
    subtitle: u8[..96],
    shortcut: u8[..16],
}

fn copy96(dst: u8[..96]&, src: const u8[:]) {
    dst.clear();
    if src.len > 0 { dst.append(src[..kcode_model::utf8_prefix(src, 96)]); }
}

fn copy16(dst: u8[..16]&, src: const u8[:]) {
    dst.clear();
    if src.len > 0 { dst.append(src[..kcode_model::utf8_prefix(src, 16)]); }
}

fn palette_matches_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if find(hay, needle) >= 0 { return true; }
    var hl: u8[>..] = [];
    var nl: u8[>..] = [];
    for b in hay { hl.push(if b >= 'A' && b <= 'Z' { b + 32 } else { b }); }
    for b in needle { nl.push(if b >= 'A' && b <= 'Z' { b + 32 } else { b }); }
    return find(hl[..], nl[..]) >= 0;
}

fn palette_push(out: PaletteEntry[>..]&, scope: i32, kind: i32, arg: i64,
                title: const u8[:], subtitle: const u8[:], shortcut: const u8[:],
                want_scope: i32, q: const u8[:], counts: i64[5]&) {
    if !palette_matches_ci(title, q) && !palette_matches_ci(subtitle, q) { return; }
    counts[0] += 1;
    if scope >= 1 && scope < 5 { counts[scope] += 1; }
    if want_scope != kcode_model::PALETTE_SCOPE_ALL && want_scope != scope { return; }
    if out.len >= 30 { return; }
    var e = PaletteEntry { scope: scope, kind: kind, arg: arg, .. };
    copy96(e.title, title);
    copy96(e.subtitle, subtitle);
    copy16(e.shortcut, shortcut);
    out.push(e);
}

fn palette_collect_items(wb: const kcode_workbench::Workbench&, zh: bool,
                         out: PaletteEntry[>..]&, counts: i64[5]&) {
    out.clear();
    for ci in 5 { counts[ci] = 0; }
    let q = trim(wb.cmd_palette_query[..]);
    let sc = kcode_model::clamp_palette_scope(wb.cmd_palette_scope);

    // 1. Sessions
    for si in wb.sessions.len {
        let s = wb.sessions[si];
        if s.archived { continue; }
        palette_push(out, kcode_model::PALETTE_SCOPE_SESSIONS, 1, si,
            s.title[..], kcode_model::harness_label(s.harness), "", sc, q, counts);
    }

    // 2. Commands
    palette_push(out, kcode_model::PALETTE_SCOPE_COMMANDS, 2, ACT_CHAT_NEW,
        theme::tr(zh, "New chat", "新建对话"),
        theme::tr(zh, "Start a fresh agent conversation", "开启一段新的智能体对话"), "⌘N", sc, q, counts);
    palette_push(out, kcode_model::PALETTE_SCOPE_COMMANDS, 2, ACT_PR_PAGE_OPEN,
        theme::tr(zh, "Pull requests", "查看拉取请求 (PR)"),
        theme::tr(zh, "Open Pull Requests board", "打开拉取请求主视图"), "", sc, q, counts);
    palette_push(out, kcode_model::PALETTE_SCOPE_COMMANDS, 2, ACT_DRAWER_TOGGLE,
        theme::tr(zh, "Toggle Inspector", "开关右侧检查器"),
        theme::tr(zh, "Diff, Files, PTY terminal & K verify", "查看代码变更、文件、终端与 K 验证"), "⌘J", sc, q, counts);
    palette_push(out, kcode_model::PALETTE_SCOPE_COMMANDS, 2, ACT_SPLIT_TOGGLE,
        theme::tr(zh, "Toggle Split View", "切换分屏对比"),
        theme::tr(zh, "Compare two agent conversations side by side", "并排运行与对照两个对话"), "", sc, q, counts);
    palette_push(out, kcode_model::PALETTE_SCOPE_COMMANDS, 2, ACT_SIDEBAR_COLLAPSE,
        theme::tr(zh, "Toggle Sidebar", "展开 / 收起侧栏"),
        theme::tr(zh, "Maximize main workspace stage", "扩大主工作舞台"), "⌘B", sc, q, counts);
    palette_push(out, kcode_model::PALETTE_SCOPE_COMMANDS, 2, ACT_PLAN_MODE_TOGGLE,
        theme::tr(zh, "Toggle Plan Mode", "切换只读计划模式"),
        theme::tr(zh, "Read-only planning before editing", "先阅读与规划方案，确认前不改文件"), "", sc, q, counts);
    palette_push(out, kcode_model::PALETTE_SCOPE_COMMANDS, 2, ACT_TAB_BASE + kcode_model::TAB_TOOLCHAIN,
        theme::tr(zh, "K Formal Verification", "K 原生形式化验证"),
        theme::tr(zh, "Run k verify --solver builtin --stats", "运行 k check / k verify / k test"), "", sc, q, counts);
    palette_push(out, kcode_model::PALETTE_SCOPE_COMMANDS, 2, ACT_TAB_BASE + kcode_model::TAB_ORCHESTRATION,
        theme::tr(zh, "7-Billet Orchestration Topology", "打开 7 岗位指挥拓扑"),
        theme::tr(zh, "Configure O/B/R/M/S/I/D agent bindings", "配置 7 个战术席位的智能体与模型"), "", sc, q, counts);
    palette_push(out, kcode_model::PALETTE_SCOPE_COMMANDS, 2, ACT_CHAT_FORK,
        theme::tr(zh, "Fork current thread", "分支当前对话"),
        theme::tr(zh, "Clone transcript into a new branch thread", "从当前对话派生独立分支"), "", sc, q, counts);

    // 3. Files (open tabs + current workspace file entries)
    for fi in wb.file_entries.len {
        if fi >= 24 { break; }
        let fe = wb.file_entries[fi];
        if fe.is_dir { continue; }
        palette_push(out, kcode_model::PALETTE_SCOPE_FILES, 3, fi,
            fe.name[..], fe.rel[..], "", sc, q, counts);
    }

    // 4. Settings pages
    for ti in kcode_model::SET_TAB_COUNT {
        palette_push(out, kcode_model::PALETTE_SCOPE_SETTINGS, 4, ti,
            kcode_model::settings_tab_label(ti, zh),
            theme::tr(zh, "Work Settings", "工作区设置"), if ti == 0 { "⌘," } else { "" }, sc, q, counts);
    }
}

fn palette_move(wb: kcode_workbench::Workbench&, delta: i32, zh: bool) -> bool {
    if !wb.cmd_palette_open { return false; }
    var items: PaletteEntry[>..] = [];
    var counts: i64[5] = [0, 0, 0, 0, 0];
    palette_collect_items(wb, zh, items, counts);
    if items.len == 0 { return false; }
    let d: i32 = if delta > 0 { 1 } else if delta < 0 { -1 } else { 0 };
    wb.cmd_palette_idx = kcode_model::wrap_index(wb.cmd_palette_idx, d, items.len as i32);
    return true;
}

fn palette_cycle_scope(wb: kcode_workbench::Workbench&) -> bool {
    if !wb.cmd_palette_open { return false; }
    wb.cmd_palette_scope = kcode_model::next_palette_scope(wb.cmd_palette_scope);
    wb.cmd_palette_idx = 0;
    return true;
}

fn palette_exec_idx(wb: kcode_workbench::Workbench&, idx: i64, active_field: i32&, zh: bool, now_ms: i64) -> bool {
    var items: PaletteEntry[>..] = [];
    var counts: i64[5] = [0, 0, 0, 0, 0];
    palette_collect_items(wb, zh, items, counts);
    if items.len == 0 { return false; }
    let sel = if idx >= 0 && idx < items.len { idx } else { kcode_model::clamp_completion_index(wb.cmd_palette_idx, items.len as i32) as i64 };
    let e = items[sel];
    wb.cmd_palette_open = false;
    wb.cmd_palette_query.clear();
    wb.cmd_palette_idx = 0;
    if e.kind == 1 {
        let _ = kcode_workbench::select_session(wb, e.arg);
        wb.settings_open = false;
        wb.pr_page_open = false;
        wb.active_tab = kcode_model::TAB_CHAT;
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if e.kind == 2 {
        let cmd_act = e.arg;
        if cmd_act == ACT_CHAT_NEW {
            let cur_s = kcode_workbench::active_target_session(wb);
            let h = if cur_s >= 0 && cur_s < wb.sessions.len { wb.sessions[cur_s].harness } else { kcode_workbench::default_available_harness(wb) };
            let _ = kcode_workbench::new_session(wb, h);
            wb.settings_open = false;
            wb.pr_page_open = false;
            wb.active_tab = kcode_model::TAB_CHAT;
            active_field = FLD_CHAT_INPUT;
        } else if cmd_act == ACT_PR_PAGE_OPEN {
            wb.pr_page_open = true;
            wb.settings_open = false;
            let _ = kcode_workbench::load_gh_prs(wb);
        } else if cmd_act == ACT_DRAWER_TOGGLE {
            wb.settings_open = false;
            wb.inspector_open = !wb.inspector_open;
            if wb.inspector_open { open_inspector_tab(wb, wb.inspector_tab, active_field); }
            else { wb.active_tab = kcode_model::TAB_CHAT; }
        } else if cmd_act == ACT_SPLIT_TOGGLE {
            wb.settings_open = false;
            wb.pr_page_open = false;
            let _ = kcode_workbench::toggle_split_chat(wb);
        } else if cmd_act == ACT_SIDEBAR_COLLAPSE {
            wb.sidebar_collapsed = !wb.sidebar_collapsed;
        } else if cmd_act == ACT_PLAN_MODE_TOGGLE {
            let cur_s = kcode_workbench::active_target_session(wb);
            if cur_s >= 0 && cur_s < wb.sessions.len {
                wb.sessions[cur_s].plan_mode = !wb.sessions[cur_s].plan_mode;
                kcode_workbench::save_state(wb);
            }
        } else if cmd_act == ACT_TAB_BASE + kcode_model::TAB_TOOLCHAIN {
            open_inspector_tab(wb, kcode_model::TAB_TOOLCHAIN, active_field);
        } else if cmd_act == ACT_TAB_BASE + kcode_model::TAB_ORCHESTRATION {
            wb.settings_open = true;
            wb.pr_page_open = false;
            wb.settings_tab = kcode_model::SET_TAB_ORCHESTRATION;
            wb.active_tab = kcode_model::TAB_ORCHESTRATION;
        } else if cmd_act == ACT_CHAT_FORK {
            let _ = kcode_workbench::fork_active_session(wb, now_ms);
        }
        return true;
    }
    if e.kind == 3 {
        if e.arg >= 0 && e.arg < wb.file_entries.len {
            let rel = wb.file_entries[e.arg].rel;
            open_inspector_tab(wb, kcode_model::TAB_FILES, active_field);
            let _ = kcode_workbench::open_file_in_tab(wb, rel[..], 0);
        }
        return true;
    }
    if e.kind == 4 {
        wb.settings_open = true;
        wb.pr_page_open = false;
        wb.settings_tab = kcode_model::clamp_settings_tab(e.arg as i32);
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    return false;
}

fn context_at(wb: kcode_workbench::Workbench&, tree: const kgpui::Tree&, x: f32, y: f32, dpi: f32) -> bool {
    let was_open = wb.open_popover == kcode_workbench::POP_CONTEXT_MENU;
    if was_open {
        wb.open_popover = kcode_workbench::POP_NONE;
        wb.context_menu_kind = 0;
        wb.context_menu_idx = -1;
    }
    var list_hit = false;
    var tr_hit = false;
    for n in tree.nodes {
        if n.id == SCROLL_SESSIONS && x >= n.bounds.x && x <= n.bounds.x + n.bounds.w && y >= n.bounds.y && y <= n.bounds.y + n.bounds.h {
            list_hit = true;
        }
        if (n.id == SCROLL_TRANSCRIPT || n.id == SCROLL_TRANSCRIPT_SEC) &&
           x >= n.bounds.x && x <= n.bounds.x + n.bounds.w && y >= n.bounds.y && y <= n.bounds.y + n.bounds.h {
            tr_hit = true;
        }
    }
    if list_hit {
        for n in tree.nodes {
            if n.id >= 19110000 && n.id < 19111000 && (n.id - 19110000) % 10 == 0 &&
               x >= n.bounds.x && x <= n.bounds.x + n.bounds.w && y >= n.bounds.y && y <= n.bounds.y + n.bounds.h {
                let si = (n.id - 19110000) / 10;
                if si >= 0 && si < wb.sessions.len {
                    wb.open_popover = kcode_workbench::POP_CONTEXT_MENU;
                    wb.context_menu_kind = 1;
                    wb.context_menu_idx = si;
                    wb.context_menu_x = x / dpi;
                    wb.context_menu_y = y / dpi;
                    return true;
                }
            }
        }
    }
    if tr_hit {
        for n in tree.nodes {
            if n.id >= 19400000 && n.id < 19499999 && (n.id - 19400000) % 16 == 0 &&
               x >= n.bounds.x && x <= n.bounds.x + n.bounds.w && y >= n.bounds.y && y <= n.bounds.y + n.bounds.h {
                let mi = (n.id - 19400000) / 16;
                if mi >= 0 && mi < wb.items.len {
                    wb.open_popover = kcode_workbench::POP_CONTEXT_MENU;
                    wb.context_menu_kind = 2;
                    wb.context_menu_idx = mi;
                    wb.context_menu_x = x / dpi;
                    wb.context_menu_y = y / dpi;
                    return true;
                }
            }
        }
    }
    return was_open;
}

fn handle_return(wb: kcode_workbench::Workbench&, field: i32, shift: bool, modified_enter: bool, now_ms: i64) -> bool {
    if field == FLD_CHAT_INPUT {
        let want_newline = if wb.settings.send_with_cmd_enter { !modified_enter } else { shift };
        if want_newline { return field_input(wb, FLD_CHAT_INPUT, "\n"); }
        if !shift && !modified_enter && completion_mode(wb) > 0 {
            var tmp_f = field;
            if completion_accept(wb, tmp_f, false, now_ms) { return true; }
        }
        kcode_workbench::close_all_popovers(wb);
        wb.scroll_bottom_req = true;
        wb.transcript_detached = false;
        return kcode_workbench::send_prompt(wb, wb.chat_input[..], now_ms);
    }
    if field == FLD_TRANSCRIPT_FIND {
        var matches: i64[>..] = [];
        let sidx = kcode_workbench::active_target_session(wb);
        collect_find_matches(wb, sidx, trim(wb.transcript_find_query[..]), matches);
        if matches.len > 0 {
            let delta: i32 = if shift { -1 } else { 1 };
            wb.find_match_idx = kcode_model::wrap_index(wb.find_match_idx, delta, matches.len as i32);
            return true;
        }
        return false;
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
        let role = if kcode_model::valid_billet(wb.selected_billet) { wb.selected_billet } else { wb.popover_target_idx as i32 };
        if kcode_model::valid_billet(role) {
            let _ = kcode_workbench::set_billet_binding(wb, role, wb.billet_overrides[role], wb.billet_model_input[..]);
            return true;
        }
        return false;
    }
    if field == FLD_CMD_PALETTE {
        var tmp_af = field;
        return palette_exec_idx(wb, -1, tmp_af, true, now_ms);
    }
    if field == FLD_GOAL_BUDGET {
        let sidx = kcode_workbench::active_target_session(wb);
        if sidx >= 0 && sidx < wb.sessions.len {
            let txt = trim(wb.goal_budget_input[..]);
            var val: i64 = 0;
            for b in txt {
                if b >= '0' && b <= '9' && val < 10000000 { val = val * 10 + (b - '0'); }
            }
            if val > 0 {
                if val < 10000 { val = val * 1000; }
                wb.sessions[sidx].goal_enabled = true;
                wb.sessions[sidx].goal_budget_tokens = kcode_model::clamp_goal_budget(val);
                kcode_workbench::save_state(wb);
                return true;
            }
        }
        return false;
    }
    if field == FLD_FILE_BODY { return field_input(wb, FLD_FILE_BODY, "\n"); }
    return false;
}

fn handle_escape(wb: kcode_workbench::Workbench&, active_field: i32&) -> bool {
    if wb.cmd_palette_open {
        wb.cmd_palette_open = false;
        wb.cmd_palette_query.clear();
        wb.cmd_palette_idx = 0;
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if wb.confirm_kind != kcode_workbench::CONFIRM_NONE {
        kcode_workbench::clear_confirm(wb);
        return true;
    }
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
    if wb.pr_page_open {
        wb.pr_page_open = false;
        active_field = FLD_CHAT_INPUT;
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
    wb.inspector_home = false;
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
    if act == ACT_SCROLL_BOTTOM {
        wb.transcript_detached = false;
        wb.transcript_detached_sec = false;
        wb.scroll_bottom_req = true;
        return true;
    }
    if act == ACT_APPROVAL_ALWAYS {
        var resolved = false;
        if has_target { resolved = kcode_workbench::approve_always_session(wb, target_sidx, now_ms); }
        if !resolved && kcode_workbench::has_active_session(wb) {
            resolved = kcode_workbench::approve_always_session(wb, wb.active_session, now_ms);
        }
        if !resolved && kcode_workbench::has_valid_split(wb) {
            let _ = kcode_workbench::approve_always_session(wb, wb.secondary_session, now_ms);
        }
        return true;
    }
    if act == ACT_FIND_PREV || act == ACT_FIND_NEXT {
        var matches: i64[>..] = [];
        collect_find_matches(wb, target_sidx, trim(wb.transcript_find_query[..]), matches);
        if matches.len > 0 {
            let delta: i32 = if act == ACT_FIND_PREV { -1 } else { 1 };
            wb.find_match_idx = kcode_model::wrap_index(wb.find_match_idx, delta, matches.len as i32);
        }
        return true;
    }
    if act == ACT_CTX_RENAME {
        let ci = wb.context_menu_idx;
        kcode_workbench::close_all_popovers(wb);
        if ci >= 0 && ci < wb.sessions.len {
            let _ = kcode_workbench::select_session(wb, ci);
            wb.settings_open = false;
            wb.renaming_session = true;
            kcode_model::copy128(wb.rename_input, wb.sessions[ci].title[..]);
            active_field = FLD_RENAME_TITLE;
        }
        return true;
    }
    if act == ACT_CTX_FORK {
        let ci = wb.context_menu_idx;
        kcode_workbench::close_all_popovers(wb);
        if ci >= 0 && ci < wb.sessions.len {
            let _ = kcode_workbench::select_session(wb, ci);
            let _ = kcode_workbench::fork_active_session(wb, now_ms);
        }
        return true;
    }
    if act == ACT_CTX_SPLIT {
        let ci = wb.context_menu_idx;
        kcode_workbench::close_all_popovers(wb);
        if ci >= 0 && ci < wb.sessions.len {
            wb.settings_open = false;
            wb.split_chat_open = true;
            wb.secondary_session = ci;
            if wb.secondary_session == wb.active_session && wb.sessions.len > 1 {
                wb.secondary_session = (ci + 1) % wb.sessions.len;
            }
            wb.focused_pane = 1;
        }
        return true;
    }
    if act == ACT_CMD_PALETTE_TOGGLE {
        wb.cmd_palette_open = !wb.cmd_palette_open;
        kcode_workbench::close_all_popovers(wb);
        if wb.cmd_palette_open {
            wb.cmd_palette_query.clear();
            wb.cmd_palette_idx = 0;
            if wb.file_entries.len == 0 { let _ = kcode_workbench::refresh_files(wb); }
            active_field = FLD_CMD_PALETTE;
        } else {
            active_field = FLD_CHAT_INPUT;
        }
        return true;
    }
    if act == ACT_CMD_PALETTE_CLOSE {
        wb.cmd_palette_open = false;
        wb.cmd_palette_query.clear();
        wb.cmd_palette_idx = 0;
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act >= ACT_CMD_PALETTE_SCOPE_BASE && act < ACT_CMD_PALETTE_SCOPE_BASE + kcode_model::PALETTE_SCOPE_COUNT {
        wb.cmd_palette_scope = kcode_model::clamp_palette_scope((act - ACT_CMD_PALETTE_SCOPE_BASE) as i32);
        wb.cmd_palette_idx = 0;
        return true;
    }
    if act >= ACT_CMD_PALETTE_EXEC_BASE && act < ACT_CMD_PALETTE_EXEC_BASE + 30 {
        return palette_exec_idx(wb, act - ACT_CMD_PALETTE_EXEC_BASE, active_field, zh, now_ms);
    }
    if act == ACT_NAV_BACK { return kcode_workbench::nav_go_back(wb); }
    if act == ACT_NAV_FORWARD { return kcode_workbench::nav_go_forward(wb); }
    if act >= ACT_OPEN_TAB_SELECT_BASE && act < ACT_OPEN_TAB_SELECT_BASE + kcode_model::MAX_OPEN_SESSION_TABS {
        let slot = act - ACT_OPEN_TAB_SELECT_BASE;
        if slot >= 0 && slot < wb.open_session_tabs.len {
            let sid = wb.open_session_tabs[slot].sid;
            for si in wb.sessions.len {
                if wb.sessions[si].id[..] == sid[..] {
                    let _ = kcode_workbench::select_session(wb, si);
                    wb.settings_open = false;
                    wb.pr_page_open = false;
                    wb.inspector_expanded = false;
                    wb.active_tab = kcode_model::TAB_CHAT;
                    active_field = FLD_CHAT_INPUT;
                    break;
                }
            }
        }
        return true;
    }
    if act >= ACT_OPEN_TAB_CLOSE_BASE && act < ACT_OPEN_TAB_CLOSE_BASE + kcode_model::MAX_OPEN_SESSION_TABS {
        let _ = kcode_workbench::close_open_session_tab(wb, act - ACT_OPEN_TAB_CLOSE_BASE);
        return true;
    }
    if act == ACT_TERM_TAB_NEW {
        let _ = kcode_workbench::term_tab_new(wb);
        wb.inspector_home = false;
        wb.inspector_tab = kcode_model::TAB_TERMINAL;
        active_field = FLD_TERMINAL;
        return true;
    }
    if act >= ACT_TERM_TAB_SELECT_BASE && act < ACT_TERM_TAB_SELECT_BASE + kcode_model::MAX_TERM_TABS {
        let _ = kcode_workbench::term_tab_select(wb, (act - ACT_TERM_TAB_SELECT_BASE) as i32);
        wb.inspector_home = false;
        wb.inspector_tab = kcode_model::TAB_TERMINAL;
        return true;
    }
    if act >= ACT_TERM_TAB_CLOSE_BASE && act < ACT_TERM_TAB_CLOSE_BASE + kcode_model::MAX_TERM_TABS {
        let _ = kcode_workbench::term_tab_close(wb, (act - ACT_TERM_TAB_CLOSE_BASE) as i32);
        return true;
    }
    if act == ACT_INSPECTOR_HOME_TOGGLE {
        wb.inspector_home = !wb.inspector_home;
        return true;
    }
    if act == ACT_GITHUB_OPEN_PRS_TOGGLE {
        wb.github_open_prs_in_app = !wb.github_open_prs_in_app;
        return true;
    }
    if act == ACT_SETTINGS_GENERAL_OPEN {
        wb.settings_open = true;
        wb.pr_page_open = false;
        wb.settings_tab = kcode_model::SET_TAB_GENERAL;
        kcode_workbench::nav_record(wb, 2, kcode_model::SET_TAB_GENERAL, "");
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act == ACT_PR_PAGE_OPEN || act == ACT_OPEN_PRS_QUICK {
        wb.pr_page_open = true;
        wb.settings_open = false;
        wb.cmd_palette_open = false;
        wb.inspector_expanded = false;
        kcode_workbench::nav_record(wb, 1, 0, "");
        kcode_workbench::close_all_popovers(wb);
        let _ = kcode_workbench::load_gh_prs(wb);
        return true;
    }
    if act == ACT_PR_PAGE_CLOSE {
        wb.pr_page_open = false;
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act >= ACT_PR_FILTER_BASE && act < ACT_PR_FILTER_BASE + kcode_model::PR_FILTER_COUNT {
        wb.pr_filter = kcode_model::clamp_pr_filter((act - ACT_PR_FILTER_BASE) as i32);
        return true;
    }
    if act == ACT_INSPECTOR_EXPAND {
        if !wb.inspector_open { wb.inspector_open = true; }
        wb.inspector_expanded = !wb.inspector_expanded;
        return true;
    }
    if act == ACT_MODEL_EXPAND_TOGGLE {
        wb.model_picker_expanded = !wb.model_picker_expanded;
        return true;
    }
    if act == ACT_MCP_ADD_TOGGLE {
        wb.mcp_add_open = !wb.mcp_add_open;
        if wb.mcp_add_open { active_field = FLD_MCP_NAME; }
        return true;
    }
    if act == ACT_SIDEBAR_SORT_TOGGLE {
        wb.sidebar_sort_created = !wb.sidebar_sort_created;
        return true;
    }
    if act == ACT_ARCHIVED_CLEAR_ALL {
        if kcode_workbench::arm_or_confirm_delete(wb, kcode_workbench::CONFIRM_SESSION, 9999, now_ms) {
            let _ = kcode_workbench::clear_archived_sessions(wb);
        }
        return true;
    }
    if act >= ACT_PLUS_ACTION_BASE && act < ACT_PLUS_ACTION_BASE + 6 {
        let pa = act - ACT_PLUS_ACTION_BASE;
        if pa == 0 {
            if has_target { wb.sessions[target_sidx].plan_mode = !wb.sessions[target_sidx].plan_mode; kcode_workbench::save_state(wb); }
            kcode_workbench::close_all_popovers(wb);
        } else if pa == 1 {
            kcode_workbench::close_all_popovers(wb);
            kcode_workbench::chat_undo_push(wb);
            let _ = kcode_workbench::insert_skill_token(wb, 7, zh); // $k-debug / diagnose
            active_field = FLD_CHAT_INPUT;
        } else if pa == 2 {
            kcode_workbench::close_all_popovers(wb);
            wb.settings_open = false;
            wb.pr_page_open = false;
            let _ = kcode_workbench::toggle_split_chat(wb);
        } else if pa == 3 {
            kcode_workbench::close_all_popovers(wb);
            if has_target { wb.sessions[target_sidx].access_mode = kcode_model::ACCESS_SUPERVISED; kcode_workbench::save_state(wb); }
        } else if pa == 4 {
            kcode_workbench::close_all_popovers(wb);
            wb.show_skill_picker = true;
            active_field = FLD_CHAT_INPUT;
        } else {
            kcode_workbench::close_all_popovers(wb);
            wb.settings_open = true;
            wb.pr_page_open = false;
            wb.settings_tab = kcode_model::SET_TAB_MCP;
        }
        return true;
    }
    if act == ACT_GIT_COMMIT { let _ = kcode_workbench::commit_git_changes(wb); return true; }
    if act == ACT_BILLET_RESET_ALL { kcode_workbench::reset_all_billets(wb); return true; }
    if act == ACT_BILLET_MODAL_SAVE {
        let role = if kcode_model::valid_billet(wb.selected_billet) { wb.selected_billet } else { wb.popover_target_idx as i32 };
        if kcode_model::valid_billet(role) {
            let _ = kcode_workbench::set_billet_binding(wb, role, wb.billet_overrides[role], wb.billet_model_input[..]);
        }
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act == ACT_BILLET_MODAL_RESET {
        let role = if kcode_model::valid_billet(wb.selected_billet) { wb.selected_billet } else { wb.popover_target_idx as i32 };
        if kcode_model::valid_billet(role) {
            let _ = kcode_workbench::set_billet_binding(wb, role, kcode_model::HARNESS_AUTO, "");
            wb.billet_model_input.clear();
        }
        kcode_workbench::close_all_popovers(wb);
        return true;
    }
    if act >= ACT_QUICK_PROMPT_BASE && act < ACT_QUICK_PROMPT_BASE + 4 {
        let idx = act - ACT_QUICK_PROMPT_BASE;
        kcode_workbench::close_all_popovers(wb);
        kcode_workbench::chat_undo_push(wb);
        kcode_model::copy4096(wb.chat_input, quick_starter_prompt(idx, zh));
        wb.chat_cursor = -1;
        wb.chat_anchor = -1;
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
        let role = (act - ACT_BILLET_EDIT_BASE) as i32;
        wb.selected_billet = role;
        wb.popover_target_idx = role;
        kcode_model::copy128(wb.billet_model_input, wb.billet_models[role].model[..]);
        active_field = FLD_BILLET_MODEL;
        return true;
    }
    if act >= ACT_BILLET_MODAL_HARNESS_BASE && act < ACT_BILLET_MODAL_HARNESS_BASE + 9 {
        let role = if kcode_model::valid_billet(wb.selected_billet) { wb.selected_billet } else { wb.popover_target_idx as i32 };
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
    if act >= ACT_QUEUE_EDIT_BASE && act < ACT_QUEUE_EDIT_BASE + 8 {
        let _ = kcode_workbench::edit_queued_prompt(wb, act - ACT_QUEUE_EDIT_BASE);
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act >= ACT_QUEUE_STEER_BASE && act < ACT_QUEUE_STEER_BASE + 8 {
        let _ = kcode_workbench::steer_queued_prompt(wb, act - ACT_QUEUE_STEER_BASE, now_ms);
        return true;
    }
    if act >= ACT_QUEUE_REMOVE_BASE && act < ACT_QUEUE_REMOVE_BASE + 8 {
        let _ = kcode_workbench::remove_queued_prompt(wb, act - ACT_QUEUE_REMOVE_BASE);
        return true;
    }
    if act >= ACT_ACTIVITY_GROUP_BASE && act < ACT_ACTIVITY_GROUP_BASE + 64 {
        let _ = kcode_workbench::toggle_activity_group(wb, act - ACT_ACTIVITY_GROUP_BASE);
        return true;
    }
    if act >= ACT_COPY_CODE_BASE && act < ACT_COPY_CODE_BASE + 2000 {
        return true;
    }
    if act >= ACT_TOOL_OPEN_FILE_BASE && act < ACT_TOOL_OPEN_FILE_BASE + 500 {
        let idx = act - ACT_TOOL_OPEN_FILE_BASE;
        if idx >= 0 && idx < wb.items.len {
            var rel: u8[..512] = "";
            var ln: i64 = 0;
            let found = kcode_model::extract_repo_path_ref(wb.items[idx].tool_summary[..], rel, ln) ||
                        kcode_model::extract_repo_path_ref(wb.items[idx].tool_input[..], rel, ln) ||
                        kcode_model::extract_repo_path_ref(wb.items[idx].text[..], rel, ln);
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
            wb.pr_page_open = false;
            wb.active_tab = kcode_model::TAB_CHAT;
            active_field = FLD_CHAT_INPUT;
        } else if tab == kcode_model::TAB_ORCHESTRATION {
            wb.settings_open = true;
            wb.pr_page_open = false;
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
        wb.inspector_open = !wb.inspector_open;
        if wb.inspector_open {
            wb.inspector_home = false;
            let tab = wb.inspector_tab;
            if tab == kcode_model::TAB_FILES && wb.file_entries.len == 0 { let _ = kcode_workbench::refresh_files(wb); }
            else if tab == kcode_model::TAB_GIT { let _ = kcode_workbench::refresh_git(wb); }
            else if tab == kcode_model::TAB_TERMINAL { active_field = FLD_TERMINAL; }
        } else {
            wb.inspector_expanded = false;
            if !wb.settings_open { wb.active_tab = kcode_model::TAB_CHAT; }
        }
        return true;
    }
    if act == ACT_SETTINGS_TOGGLE {
        wb.settings_open = !wb.settings_open;
        if wb.settings_open {
            wb.pr_page_open = false;
            kcode_workbench::nav_record(wb, 2, wb.settings_tab, "");
        }
        kcode_workbench::close_all_popovers(wb);
        wb.active_tab = if wb.settings_open { kcode_model::TAB_ORCHESTRATION } else { kcode_model::TAB_CHAT };
        return true;
    }
    if act >= ACT_SET_TAB_BASE && act < ACT_SET_TAB_BASE + kcode_model::SET_TAB_COUNT {
        wb.settings_open = true;
        wb.pr_page_open = false;
        wb.settings_tab = kcode_model::clamp_settings_tab((act - ACT_SET_TAB_BASE) as i32);
        kcode_workbench::nav_record(wb, 2, wb.settings_tab, "");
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
        wb.pr_page_open = false;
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
        if cmd == "/dispatch" || cmd == "/rename" {
            kcode_workbench::chat_undo_push(wb);
            wb.chat_input.clear();
            wb.chat_input.append(if cmd == "/dispatch" { "/dispatch B " } else { "/rename " });
            wb.chat_cursor = -1;
            wb.chat_anchor = -1;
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
        let mi = act - ACT_MCP_REMOVE_BASE;
        if kcode_workbench::arm_or_confirm_delete(wb, kcode_workbench::CONFIRM_MCP, mi, now_ms) {
            let _ = kcode_workbench::remove_mcp_server(wb, mi);
        }
        return true;
    }
    if act >= ACT_SESSION_SELECT_BASE && act < ACT_SESSION_SELECT_BASE + 64 {
        let _ = kcode_workbench::select_session(wb, act - ACT_SESSION_SELECT_BASE);
        wb.settings_open = false;
        wb.pr_page_open = false;
        wb.active_tab = kcode_model::TAB_CHAT;
        wb.transcript_detached = false;
        wb.scroll_bottom_req = true;
        kcode_workbench::close_all_popovers(wb);
        active_field = FLD_CHAT_INPUT;
        return true;
    }
    if act >= ACT_SESSION_DELETE_BASE && act < ACT_SESSION_DELETE_BASE + 64 {
        let si = act - ACT_SESSION_DELETE_BASE;
        if kcode_workbench::arm_or_confirm_delete(wb, kcode_workbench::CONFIRM_SESSION, si, now_ms) {
            let _ = kcode_workbench::delete_session(wb, si);
            kcode_workbench::close_all_popovers(wb);
        }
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
        let wi = act - ACT_WORKSPACE_REMOVE_BASE;
        if kcode_workbench::arm_or_confirm_delete(wb, kcode_workbench::CONFIRM_WORKSPACE, wi, now_ms) {
            let _ = kcode_workbench::remove_workspace(wb, wi);
        }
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
        if wb.pr_page_open {
            wb.inspector_open = true;
            wb.inspector_tab = kcode_model::TAB_GIT;
            wb.git_subtab = kcode_model::GIT_TAB_PRS;
        }
        return true;
    }
    if act >= ACT_SKILL_USE_BASE && act < ACT_SKILL_USE_BASE + kcode_model::SKILL_COUNT {
        let sk = (act - ACT_SKILL_USE_BASE) as i32;
        wb.settings_open = false;
        wb.active_tab = kcode_model::TAB_CHAT;
        let _ = kcode_workbench::insert_skill_token(wb, sk, zh);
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
        let wti = act - ACT_WT_REMOVE_BASE;
        if kcode_workbench::arm_or_confirm_delete(wb, kcode_workbench::CONFIRM_WORKTREE, wti, now_ms) {
            let _ = kcode_workbench::remove_worktree(wb, wti);
        }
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

struct WorkTokens {
    frame_bg:        kgpui::Color,
    pane_bg:         kgpui::Color,
    pane_border:     kgpui::Color,
    group_bg:        kgpui::Color,
    composer_bg:     kgpui::Color,
    composer_border: kgpui::Color,
    popover_bg:      kgpui::Color,
    row_active:      kgpui::Color,
    row_hover:       kgpui::Color,
    accent:          kgpui::Color,
    accent_soft:     kgpui::Color,
    hairline:        kgpui::Color,
    badge_bg:        kgpui::Color,
    cta_bg:          kgpui::Color,
    cta_fg:          kgpui::Color,
}

fn work_tokens(p: const theme::Palette&) -> WorkTokens {
    if p.dark {
        return WorkTokens {
            frame_bg:        theme::hex(0x0e0e10),
            pane_bg:         theme::hex(0x161619),
            pane_border:     theme::hex(0x27272c),
            group_bg:        theme::hex(0x1c1c20),
            composer_bg:     theme::hex(0x1f1f24),
            composer_border: theme::hex(0x34343c),
            popover_bg:      theme::hex(0x222227),
            row_active:      theme::hex(0x28282f),
            row_hover:       theme::hex(0x222228),
            accent:          theme::hex(0x9277b0),
            accent_soft:     theme::hex(0x2a2335),
            hairline:        theme::hex(0x26262c),
            badge_bg:        theme::hex(0x2a2a31),
            cta_bg:          theme::hex(0xf4f4f6),
            cta_fg:          theme::hex(0x121215),
        };
    }
    return WorkTokens {
        frame_bg:        theme::hex(0xf5f5f7),
        pane_bg:         theme::hex(0xfdfdfd),
        pane_border:     theme::hex(0xe6e6e8),
        group_bg:        theme::hex(0xf6f6f7),
        composer_bg:     theme::hex(0xffffff),
        composer_border: theme::hex(0xe2e2e7),
        popover_bg:      theme::hex(0xffffff),
        row_active:      theme::hex(0xebebed),
        row_hover:       theme::hex(0xf2f2f4),
        accent:          theme::hex(0x7a55c4),
        accent_soft:     theme::hex(0xefeaf9),
        hairline:        theme::hex(0xe6e6e8),
        badge_bg:        theme::hex(0xededf0),
        cta_bg:          theme::hex(0x1a1a1f),
        cta_fg:          theme::hex(0xffffff),
    };
}

fn work_stage_bg(p: const theme::Palette&) -> kgpui::Color {
    return work_tokens(p).pane_bg;
}

fn work_card_bg(p: const theme::Palette&) -> kgpui::Color {
    return work_tokens(p).composer_bg;
}

fn work_border(p: const theme::Palette&) -> kgpui::Color {
    return work_tokens(p).composer_border;
}

fn inset_group_bg(p: const theme::Palette&) -> kgpui::Color {
    return work_tokens(p).group_bg;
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
    let tk = work_tokens(p);
    let bg = if active { tk.accent_soft } else { tk.badge_bg };
    let hv = if active { tk.accent_soft } else { tk.row_active };
    let fg = if active { tk.accent } else { p.ink };
    return kgpui::div(id)
        .h(dp(26, dpi)).px(dp(10, dpi)).rounded(dp(7, dpi)).flex_none()
        .bg(kgpui::rgba(bg)).hover(kgpui::rgba(hv))
        .foreground(fg, dp(11.5, dpi)).font_weight(if active { 600 } else { 500 })
        .on_click(action);
}

fn soft_cta_btn(id: i64, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let tk = work_tokens(p);
    return kgpui::div(id)
        .h(dp(26, dpi)).px(dp(11, dpi)).rounded(dp(7, dpi)).flex_none()
        .bg(kgpui::rgba(tk.cta_bg)).hover(kgpui::rgba(tk.accent))
        .foreground(tk.cta_fg, dp(11.5, dpi)).font_weight(600)
        .on_click(action);
}

fn ghost_chip(id: i64, active: bool, action: i64, p: const theme::Palette&, dpi: f32) -> kgpui::Element {
    let tk = work_tokens(p);
    return kgpui::div(id)
        .h(dp(26, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
        .bg(kgpui::rgba(tk.row_active, if active { 1.0 } else { 0.0 }))
        .hover(kgpui::rgba(tk.row_hover))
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
    let tk = work_tokens(p);
    let focused = active_field == field_id;
    let border = if focused { tk.accent } else { tk.pane_border };
    let fill = tk.composer_bg;
    return kgpui::div(id)
        .h(dp(h_dp, dpi)).flex_1().px(dp(9, dpi)).rounded(dp(8, dpi))
        .text_left().truncate()
        .bg(kgpui::rgba(fill)).hover(kgpui::rgba(if focused { fill } else { tk.row_hover }))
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
    let tk = work_tokens(p);
    let _ = parent.container(pid, kgpui::div(base_id).row(dp(10, dpi)).items_center().w_full().min_h(dp(44, dpi)).flex_none()
        .px(dp(14, dpi)).py(dp(9, dpi))
        .hover(kgpui::rgba(tk.row_hover))
        .on_click(action), "SettingSwitchRow") { r, rp =>
        let _ = r.container(rp, kgpui::div(base_id + 1).column(dp(2, dpi)).flex_1(), "SwMeta") { m, mp =>
            let _ = m.child(mp, kgpui::div(base_id + 2).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(500), title);
            if desc.len > 0 {
                let _ = m.child(mp, kgpui::div(base_id + 3).w_full().text_left().whitespace_normal().foreground(p.muted, dp(11, dpi)), desc);
            }
        };
        let _ = r.container(rp, kgpui::div(base_id + 4).relative().w(dp(38, dpi)).h(dp(22, dpi)).rounded_full().flex_none()
            .bg(kgpui::rgba(if on { tk.accent } else { p.line_strong })), "SwTrack") { t, tp =>
            let knob = kgpui::div(base_id + 5).absolute().top(dp(2, dpi)).w(dp(18, dpi)).h(dp(18, dpi)).rounded_full()
                .bg(kgpui::rgba(theme::hex(0xffffff)));
            let _ = t.child(tp, if on { knob.right(dp(2, dpi)) } else { knob.left(dp(2, dpi)) }, "");
        };
    };
}

fn render_group_hairline(parent: kgpui::Elements&, pid: i64, id: i64, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = parent.child(pid, kgpui::div(id).w_full().h(dp(1, dpi)).flex_none().bg(kgpui::rgba(tk.hairline)), "");
}

fn ansi_fg_color(fg: i32, bold: bool, dim: bool, dark: bool) -> kgpui::Color {
    if !dark {
        if fg == 0 { return theme::hex(0x1f2937); }
        if fg == 1 || fg == 9 { return theme::hex(0xdc2626); }
        if fg == 2 || fg == 10 { return theme::hex(0x15803d); }
        if fg == 3 || fg == 11 { return theme::hex(0xb45309); }
        if fg == 4 || fg == 12 { return theme::hex(0x2563eb); }
        if fg == 5 || fg == 13 { return theme::hex(0x7c3aed); }
        if fg == 6 || fg == 14 { return theme::hex(0x0e7490); }
        if fg == 7 || fg == 15 { return theme::hex(0x111827); }
        if fg == 8 || dim { return theme::hex(0x6b7280); }
        return theme::hex(0x111827);
    }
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

fn emit_inline_md_line(parent: kgpui::Elements&, pid: i64, el: kgpui::Element,
                       raw: const u8[:], p: const theme::Palette&) {
    if find(raw, "`") < 0 {
        let _ = parent.child(pid, el, raw);
        return;
    }
    var plain: u8[>..] = [];
    var hspans: kgpui::TextHighlight[>..] = [];
    var i: i64 = 0;
    while i < raw.len {
        if raw[i] == '`' {
            let rel = find(raw[i + 1..], "`");
            if rel > 0 {
                let st = plain.len;
                plain.append(raw[i + 1..i + 1 + rel]);
                let en = plain.len;
                let style = kgpui::HighlightStyle {
                    has_color: true,
                    color: if p.dark { theme::hex(0xc4b5fd) } else { theme::hex(0x5b21b6) },
                    ..
                };
                hspans.push(kgpui::TextHighlight { st, en, style });
                i += rel + 2;
                continue;
            }
        }
        plain.push(raw[i]);
        i += 1;
    }
    let cel = parent.child(pid, el, plain[..]);
    if hspans.len > 0 && kgpui::valid_highlights(plain[..], hspans[..]) {
        let _ = parent.styled_text(cel, hspans[..]);
    }
}

fn render_markdown_prose_lines(parent: kgpui::Elements&, pid: i64, base_id: i64, text: const u8[:],
                               p: const theme::Palette&, dpi: f32) {
    var pos: i64 = 0;
    var ln: i64 = 0;
    while pos < text.len && ln < 40 {
        var end = pos;
        while end < text.len && text[end] != '\n' { end += 1; }
        let line = trim(text[pos..end]);
        if line.len > 0 {
            let lid = base_id + ln * 3;
            if starts_with(line, "### ") {
                emit_inline_md_line(parent, pid, kgpui::div(lid).w_full().flex_none().pt(dp(4, dpi))
                    .text_left().whitespace_normal().foreground(p.strong, dp(13.5, dpi)).font_weight(700), line[4..], p);
            } else if starts_with(line, "## ") {
                emit_inline_md_line(parent, pid, kgpui::div(lid).w_full().flex_none().pt(dp(5, dpi))
                    .text_left().whitespace_normal().foreground(p.strong, dp(14.5, dpi)).font_weight(700), line[3..], p);
            } else if starts_with(line, "# ") {
                emit_inline_md_line(parent, pid, kgpui::div(lid).w_full().flex_none().pt(dp(6, dpi))
                    .text_left().whitespace_normal().foreground(p.strong, dp(16, dpi)).font_weight(700), line[2..], p);
            } else if starts_with(line, "> ") {
                let _ = parent.container(pid, kgpui::div(lid).row(dp(8, dpi)).w_full().flex_none()
                    .pl(dp(8, dpi)).py(dp(2, dpi)), "MdQuote") { qb, qbp =>
                    let _ = qb.child(qbp, kgpui::div(lid + 1).w(dp(2, dpi)).h_full().flex_none().bg(kgpui::rgba(p.line_strong)), "");
                    emit_inline_md_line(qb, qbp, kgpui::div(lid + 2).flex_1().text_left().whitespace_normal()
                        .foreground(p.muted, dp(13, dpi)), line[2..], p);
                };
            } else if starts_with(line, "- ") || starts_with(line, "* ") {
                emit_inline_md_line(parent, pid, kgpui::div(lid).w_full().flex_none().pl(dp(10, dpi))
                    .text_left().whitespace_normal().foreground(p.ink, dp(13.5, dpi)), str("• ", line[2..]), p);
            } else {
                emit_inline_md_line(parent, pid, kgpui::div(lid).w_full().flex_none()
                    .text_left().whitespace_normal().foreground(p.ink, dp(13.5, dpi)), line, p);
            }
            ln += 1;
        }
        if end >= text.len { break; }
        pos = end + 1;
    }
}

fn render_markdown_body(parent: kgpui::Elements&, pid: i64, pane_off: i64, item_idx: i64, text: const u8[:],
                        zh: bool, p: const theme::Palette&, dpi: f32) {
    var pos: i64 = 0;
    var seg: i64 = 0;
    var code_blk: i64 = 0;
    while pos < text.len && seg < 16 {
        let fence = find(text[pos..], "```");
        if fence < 0 {
            let tail = trim(text[pos..]);
            if tail.len > 0 {
                render_markdown_prose_lines(parent, pid, 19200000 + pane_off + item_idx * 2400 + seg * 150, tail, p, dpi);
            }
            break;
        }
        let fstart = pos + fence;
        if fstart > pos {
            let prose = trim(text[pos..fstart]);
            if prose.len > 0 {
                render_markdown_prose_lines(parent, pid, 19200000 + pane_off + item_idx * 2400 + seg * 150, prose, p, dpi);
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
        let blk_id = 19250000 + pane_off + item_idx * 100 + seg * 6;
        let _ = parent.container(pid, kgpui::div(blk_id).column(0).w_full().flex_none().rounded(dp(8, dpi)).overflow_hidden()
            .bg(kgpui::rgba(theme::code_bg(p.dark))).outline(kgpui::rgba(p.line_strong), dp(1, dpi)), "MdCode") { cb, cbp =>
            let _ = cb.container(cbp, kgpui::div(blk_id + 1).row(dp(6, dpi)).items_center().w_full().h(dp(24, dpi)).px(dp(10, dpi)).flex_none()
                .bg(kgpui::rgba(if p.dark { theme::hex(0x1b1c22) } else { theme::hex(0xededf1) })), "MdCodeHdr") { ch, chp =>
                let _ = ch.child(chp, kgpui::div(blk_id + 3).flex_1().text_left()
                    .foreground(p.muted, dp(10.5, dpi)).font_weight(600).font_mono(), lang_up[..]);
                if item_idx < 500 && code_blk < 4 {
                    let _ = ch.child(chp, kgpui::div(blk_id + 4).h(dp(18, dpi)).px(dp(6, dpi)).rounded(dp(4, dpi)).flex_none()
                        .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(10, dpi))
                        .on_click(ACT_COPY_CODE_BASE + item_idx * 4 + code_blk), theme::tr(zh, "Copy", "复制"));
                }
            };
            let _ = cb.container(cbp, kgpui::div(blk_id + 2).column(dp(2, dpi)).w_full().padding(dp(10, dpi), dp(8, dpi)), "MdCodeLines") { cl, clp =>
                render_highlighted_code_lines(cl, clp, 19300000 + pane_off + item_idx * 300 + seg * 40, code_body, lang_up[..], 36, false, 0, p, dpi);
            };
        };
        code_blk += 1;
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
    let tk = work_tokens(p);
    let highlighted = is_pri || is_sec;
    let row_h: f32 = if compact { 30.0 } else { 42.0 };
    let row_id = 19110000 + i * 10;
    let row_bg = if highlighted { tk.row_active } else { tk.pane_bg };
    let pad_l: f32 = if indented { 20.0 } else { 8.0 };

    let _ = sl.container(slp, kgpui::div(row_id).relative().row(dp(7, dpi)).items_center().w_full().h(dp(row_h, dpi)).flex_none()
        .pl(dp(pad_l, dpi)).pr(dp(6, dpi)).rounded(dp(8, dpi))
        .bg(kgpui::rgba(row_bg, if highlighted { 1.0 } else { 0.0 }))
        .hover(kgpui::rgba(if highlighted { row_bg } else { tk.row_hover }))
        .on_click(ACT_SESSION_SELECT_BASE + i), "SessRow") { sr, srp =>

        // Minimal 6dp semantic status dot (no heavy IM contact avatar, no line slicing selected pill)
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

fn render_settings_rail_body(sb: kgpui::Elements&, sbp: i64, wb: const kcode_workbench::Workbench&,
                             active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let sq = trim(wb.settings_query[..]);
    let _ = sb.container(sbp, kgpui::div(19612).column(dp(3, dpi)).flex_1().w_full()
        .px(dp(8, dpi)).pt(dp(10, dpi)).pb(dp(6, dpi)).track_scroll().overflow_hidden(), "SetNav") { sn, snp =>
        // Top "← 返回对话" row (replaces redundant SettingsTop bar)
        let _ = sn.container(snp, kgpui::div(19608).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none()
            .px(dp(8, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(tk.row_hover))
            .on_click(ACT_SETTINGS_TOGGLE), theme::tr(zh, "Back to chat", "返回对话")) { bk, bkp =>
            wk_icon(bk, bkp, 923, WK_IC_INK, 147, 13.5, dpi);
            let _ = bk.child(bkp, kgpui::div(196081).flex_1().text_left().truncate()
                .foreground(p.strong, dp(12.5, dpi)).font_weight(500), theme::tr(zh, "Back to chat", "返回对话"));
        };
        var sdisp: u8[>..] = [];
        let shas = format_field_text(wb.settings_query[..], theme::tr(zh, "Search settings…", "搜索设置…"), active_field == FLD_SETTINGS_SEARCH, preedit, sdisp);
        let _ = sn.child(snp, compact_input(19614, FLD_SETTINGS_SEARCH, active_field, shas, 28.0, p, dpi).my(dp(4, dpi)).flex_none(), sdisp[..]);

        let _ = sn.child(snp, kgpui::div(198201).w_full().h(dp(20, dpi)).px(dp(9, dpi)).flex_none().text_left()
            .foreground(p.faint, dp(10.5, dpi)).font_weight(600), theme::tr(zh, "PERSONAL", "个人"));
        render_settings_nav_item(sn, snp, kcode_model::SET_TAB_GENERAL, 946, wb, sq, zh, p, dpi);
        render_settings_nav_item(sn, snp, kcode_model::SET_TAB_SHORTCUTS, 948, wb, sq, zh, p, dpi);
        render_settings_nav_item(sn, snp, kcode_model::SET_TAB_SKILLS, 949, wb, sq, zh, p, dpi);

        let _ = sn.child(snp, kgpui::div(198202).w_full().h(dp(24, dpi)).pt(dp(6, dpi)).px(dp(9, dpi)).flex_none().text_left()
            .foreground(p.faint, dp(10.5, dpi)).font_weight(600), theme::tr(zh, "DEVICE", "设备"));
        render_settings_nav_item(sn, snp, kcode_model::SET_TAB_PROVIDERS, 953, wb, sq, zh, p, dpi);
        render_settings_nav_item(sn, snp, kcode_model::SET_TAB_ORCHESTRATION, 944, wb, sq, zh, p, dpi);
        render_settings_nav_item(sn, snp, kcode_model::SET_TAB_MCP, 962, wb, sq, zh, p, dpi);
        render_settings_nav_item(sn, snp, kcode_model::SET_TAB_PROJECTS, 947, wb, sq, zh, p, dpi);

        let _ = sn.child(snp, kgpui::div(198203).w_full().h(dp(24, dpi)).pt(dp(6, dpi)).px(dp(9, dpi)).flex_none().text_left()
            .foreground(p.faint, dp(10.5, dpi)).font_weight(600), theme::tr(zh, "WORKSPACE", "工作区"));
        render_settings_nav_item(sn, snp, kcode_model::SET_TAB_ARCHIVED, 945, wb, sq, zh, p, dpi);

        let _ = sn.child(snp, kgpui::div(198204).w_full().h(dp(24, dpi)).pt(dp(6, dpi)).px(dp(9, dpi)).flex_none().text_left()
            .foreground(p.faint, dp(10.5, dpi)).font_weight(600), theme::tr(zh, "PLUGINS", "插件"));
        render_settings_nav_item(sn, snp, kcode_model::SET_TAB_GITHUB, 943, wb, sq, zh, p, dpi);
    };
}

fn render_left_rail(root: kgpui::Elements&, rp: i64, wb: const kcode_workbench::Workbench&,
                    active_field: i32, preedit: const u8[:], sidebar_w: f32, split_hot: bool,
                    zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = root.container(rp, kgpui::div(19001).relative().column(0).w(dp(sidebar_w, dpi)).h_full().flex_none()
        .rounded(dp(12, dpi)).bg(kgpui::rgba(tk.pane_bg))
        .outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "KCodeSidebar") { sb, sbp =>

        if wb.settings_open {
            // Rust KCode Settings Navigation Takeover (zero 3-rail squeeze!)
            render_settings_rail_body(sb, sbp, wb, active_field, preedit, zh, p, dpi);
        } else {
            // 1. Rust KCode Top Action Stack (px=8dp, pt=10dp, SLOT=30dp rows, no noisy hairlines)
            let _ = sb.container(sbp, kgpui::div(19002).column(dp(2, dpi)).w_full().flex_none()
                .px(dp(8, dpi)).pt(dp(10, dpi)).pb(dp(6, dpi)), "KCodeSideTop") { st, stp =>
                let _ = st.container(stp, kgpui::div(19017).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none()
                    .px(dp(8, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(tk.row_hover))
                    .on_click(ACT_CHAT_NEW), theme::tr(zh, "New chat", "新建对话")) { nb, nbp =>
                    wk_icon(nb, nbp, 922, WK_IC_INK, 101, 14.0, dpi);
                    let _ = nb.child(nbp, kgpui::div(190171).flex_1().text_left().truncate()
                        .foreground(p.strong, dp(12.5, dpi)).font_weight(500), theme::tr(zh, "New chat", "新建对话"));
                    let _ = nb.child(nbp, kgpui::div(190172).flex_none().foreground(p.faint, dp(10.5, dpi)), "⌘N");
                };

                let search_shown = wb.sidebar_search_open || wb.thread_query.len > 0 || active_field == FLD_THREAD_SEARCH;
                let _ = st.container(stp, kgpui::div(190152).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none()
                    .px(dp(8, dpi)).rounded(dp(8, dpi))
                    .bg(kgpui::rgba(tk.row_active, if wb.cmd_palette_open || search_shown { 1.0 } else { 0.0 }))
                    .hover(kgpui::rgba(tk.row_hover)).on_click(ACT_CMD_PALETTE_TOGGLE), theme::tr(zh, "Search", "搜索")) { sr, srp =>
                    wk_icon(sr, srp, 916, if wb.cmd_palette_open || search_shown { WK_IC_INK } else { WK_IC_MUTED }, 103, 13.5, dpi);
                    let _ = sr.child(srp, kgpui::div(190153).flex_1().text_left().truncate()
                        .foreground(if wb.cmd_palette_open || search_shown { p.strong } else { p.ink }, dp(12.5, dpi)), theme::tr(zh, "Search", "搜索"));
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

                let pr_on = wb.pr_page_open && !wb.settings_open;
                let _ = st.container(stp, kgpui::div(190151).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none()
                    .px(dp(8, dpi)).rounded(dp(8, dpi))
                    .bg(kgpui::rgba(tk.row_active, if pr_on { 1.0 } else { 0.0 }))
                    .hover(kgpui::rgba(tk.row_hover))
                    .on_click(ACT_PR_PAGE_OPEN), theme::tr(zh, "Pull requests", "拉取请求")) { prb, prbp =>
                    wk_icon(prb, prbp, 943, if pr_on { WK_IC_INK } else { WK_IC_MUTED }, 104, 13.5, dpi);
                    let _ = prb.child(prbp, kgpui::div(190156).flex_1().text_left().truncate()
                        .foreground(if pr_on { p.strong } else { p.ink }, dp(12.5, dpi))
                        .font_weight(if pr_on { 500 } else { 400 }), theme::tr(zh, "Pull requests", "拉取请求"));
                };
            };

            // 2. Scrollable Pinned + Project Tree / Sessions List
            let split_ok = kcode_workbench::has_valid_split(wb);
            let tq = trim(wb.thread_query[..]);
            let _ = sb.container(sbp, kgpui::div(SCROLL_SESSIONS).column(dp(2, dpi)).flex_1().w_full()
                .px(dp(8, dpi)).py(dp(4, dpi)).track_scroll().overflow_hidden(), "SessList") { sl, slp =>
                var shown_rows: i64 = 0;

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
                        let is_pri = i == wb.active_session && !wb.settings_open && !wb.pr_page_open;
                        let is_sec = split_ok && i == wb.secondary_session && !wb.settings_open && !wb.pr_page_open;
                        render_kcode_thread_row(sl, slp, i, shown_rows, wb, s, is_pri, is_sec, split_ok, false, wb.settings.compact_mode, zh, p, dpi);
                        shown_rows += 1;
                    }
                }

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
                        let _ = sw.child(swp, soft_cta_btn(19011, ACT_WS_APPLY, p, dpi), theme::tr(zh, "Open", "打开"));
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
                        let pid = 191000 + wi * 10;
                        let _ = sl.container(slp, kgpui::div(pid).row(dp(7, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none()
                            .px(dp(6, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(tk.row_hover))
                            .on_click(ACT_WS_COLLAPSE_BASE + wi), "ProjGroupHead") { pg, pgp =>
                            let _ = pg.container(pgp, kgpui::div(pid + 1).items_center().justify_center()
                                .w(dp(18, dpi)).h(dp(18, dpi)).rounded(dp(5, dpi)).flex_none()
                                .bg(kgpui::rgba(if is_act_ws { tk.row_active } else { tk.badge_bg })), "ProjTile") { pt, ptp =>
                                wk_icon(pt, ptp, 947, if is_act_ws { WK_IC_INK } else { WK_IC_MUTED }, 350 + wi, 11.0, dpi);
                            };
                            let _ = pg.child(pgp, kgpui::div(pid + 2).flex_1().text_left().truncate()
                                .foreground(if is_act_ws { p.strong } else { p.ink }, dp(12.5, dpi)).font_weight(500), ws.name[..]);
                            if ws.is_git && ws.branch.len > 0 {
                                var br_txt: u8[>..] = [];
                                br_txt.append(ws.branch[..]);
                                if ws.dirty_count > 0 { br_txt.append(str(" · ", ws.dirty_count, "Δ")); }
                                let _ = pg.child(pgp, kgpui::div(pid + 3).px(dp(5, dpi)).h(dp(17, dpi)).rounded(dp(5, dpi)).flex_none()
                                    .bg(kgpui::rgba(tk.badge_bg)).foreground(p.faint, dp(10, dpi)).font_mono(), br_txt[..]);
                            }
                            if collapsed && ws_cnt > 0 {
                                let _ = pg.child(pgp, kgpui::div(pid + 4).flex_none().foreground(p.faint, dp(10.5, dpi)), str(ws_cnt));
                            }
                        };
                        if !collapsed {
                            for i in wb.sessions.len {
                                let s = wb.sessions[i];
                                if s.workspace_id[..] != ws.id[..] || s.pinned || !matches_sidebar_thread(wb, s, tq) { continue; }
                                let is_pri = i == wb.active_session && !wb.settings_open && !wb.pr_page_open;
                                let is_sec = split_ok && i == wb.secondary_session && !wb.settings_open && !wb.pr_page_open;
                                render_kcode_thread_row(sl, slp, i, shown_rows, wb, s, is_pri, is_sec, split_ok, true, wb.settings.compact_mode, zh, p, dpi);
                                shown_rows += 1;
                            }
                        }
                    }
                } else {
                    for i in wb.sessions.len {
                        let s = wb.sessions[i];
                        if s.pinned || !matches_sidebar_thread(wb, s, tq) { continue; }
                        let is_pri = i == wb.active_session && !wb.settings_open && !wb.pr_page_open;
                        let is_sec = split_ok && i == wb.secondary_session && !wb.settings_open && !wb.pr_page_open;
                        render_kcode_thread_row(sl, slp, i, shown_rows, wb, s, is_pri, is_sec, split_ok, false, wb.settings.compact_mode, zh, p, dpi);
                        shown_rows += 1;
                    }
                }

                if shown_rows == 0 {
                    let _ = sl.child(slp, kgpui::div(190180).w_full().h(dp(40, dpi)).px(dp(8, dpi)).text_left().foreground(p.faint, dp(11.5, dpi)),
                        theme::tr(zh, "No matching threads", "暂无匹配的对话"));
                }
            };

            if wb.open_popover == kcode_workbench::POP_SESSION_MENU && wb.popover_target_idx >= 0 && wb.popover_target_idx < wb.sessions.len {
                let ti = wb.popover_target_idx;
                let ts = wb.sessions[ti];
                let _ = sb.container(sbp, kgpui::div(190270).column(dp(4, dpi)).w_full().flex_none()
                    .padding(dp(8, dpi), dp(8, dpi)).bg(kgpui::rgba(tk.popover_bg))
                    .outline(kgpui::rgba(tk.pane_border), dp(1, dpi)), "SessMenuPop") { sm, smp =>
                    let _ = sm.container(smp, kgpui::div(190271).row(dp(4, dpi)).items_center().w_full().h(dp(20, dpi)), "SmHead") { sh, shp =>
                        let _ = sh.child(shp, kgpui::div(190272).flex_1().text_left().truncate().foreground(p.strong, dp(11, dpi)).font_weight(600), ts.title[..]);
                        wk_icon_only(sh, shp, 190273, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 201, 20.0, 11.0, "Close", p, dpi);
                    };
                    let _ = sm.container(smp, kgpui::div(190274).row(dp(4, dpi)).w_full().h(dp(26, dpi)), "SmActs") { sa, sap =>
                        let _ = sa.child(sap, pill_btn(190275, ts.pinned, ACT_SESSION_PIN_BASE + ti, p, dpi).flex_1(),
                            if ts.pinned { theme::tr(zh, "Unpin", "取消置顶") } else { theme::tr(zh, "Pin", "置顶") });
                        let _ = sa.child(sap, pill_btn(190276, false, ACT_SESSION_ARCHIVE_BASE + ti, p, dpi).flex_1(),
                            if ts.archived { theme::tr(zh, "Restore", "恢复") } else { theme::tr(zh, "Archive", "归档") });
                        let del_armed = wb.confirm_kind == kcode_workbench::CONFIRM_SESSION && wb.confirm_idx == ti;
                        let _ = sa.child(sap, kgpui::div(190277).h(dp(26, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                            .bg(kgpui::rgba(p.danger)).foreground(theme::hex(0xffffff), dp(11, dpi)).font_weight(600)
                            .on_click(ACT_SESSION_DELETE_BASE + ti),
                            if del_armed { theme::tr(zh, "Confirm?", "确认删除?") } else { theme::tr(zh, "Del", "删") });
                    };
                };
            }
        }

        // 4. Rust KCode Quiet Borderless Footer (clickable `● 本地` + Settings Gear)
        let _ = sb.container(sbp, kgpui::div(19003).row(dp(6, dpi)).items_center().w_full().h(dp(40, dpi)).flex_none().px(dp(8, dpi)), "RailFoot") { rf, rfp =>
            let live_cnt = kcode_workbench::running_agent_count(wb);
            let dot_c = if wb.status_is_error { p.danger } else if live_cnt > 0 { p.amber_ink } else { p.green_ink };
            let _ = rf.container(rfp, kgpui::div(190031).row(dp(7, dpi)).items_center().flex_1().h(dp(28, dpi))
                .px(dp(6, dpi)).rounded(dp(7, dpi)).hover(kgpui::rgba(tk.row_hover))
                .on_click(ACT_SETTINGS_GENERAL_OPEN), "LocalHostBtn") { lh, lhp =>
                let _ = lh.child(lhp, kgpui::div(19004).w(dp(8, dpi)).h(dp(8, dpi)).rounded_full().flex_none().bg(kgpui::rgba(dot_c)), "");
                let foot: u8[>..] = if live_cnt > 0 {
                    str(live_cnt, "/", kcode_model::MAX_CONCURRENT_AGENTS, " ", theme::tr(zh, "live", "运行中"))
                } else if wb.status_banner.len > 0 {
                    wb.status_banner[..]
                } else {
                    theme::tr(zh, "Local", "本地")
                };
                let _ = lh.child(lhp, kgpui::div(19018).flex_1().h(dp(18, dpi)).text_left().truncate()
                    .foreground(if wb.status_is_error { p.danger } else { p.ink }, dp(12, dpi)).font_weight(500), foot[..]);
            };
            wk_icon_only(rf, rfp, 19124, false, ACT_SETTINGS_TOGGLE, 946,
                if wb.settings_open { WK_IC_INK } else { WK_IC_MUTED },
                106, 26.0, 14.0, theme::tr(zh, "Settings", "设置"), p, dpi);
        };

        // Native draggable right-edge splitter (`19019`, handled by main.k)
        let _ = sb.child(sbp, kgpui::div(19019).absolute().right(0).top(0)
            .w(dp(if split_hot { 2 } else { 1 }, dpi)).h_full()
            .bg(kgpui::rgba(if split_hot { tk.accent } else { tk.pane_border })), "");
    };
}

fn render_check_menu_row(parent: kgpui::Elements&, pid: i64, id: i64, label: const u8[:],
                         checked: bool, action: i64, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = parent.container(pid, kgpui::div(id).row(dp(8, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none()
        .px(dp(8, dpi)).rounded(dp(6, dpi)).hover(kgpui::rgba(tk.row_hover))
        .on_click(action), "CheckMenuRow") { r, rp =>
        let _ = r.child(rp, kgpui::div(id + 1000).flex_1().text_left().truncate()
            .foreground(if checked { p.strong } else { p.ink }, dp(12, dpi))
            .font_weight(if checked { 500 } else { 400 }), label);
        if checked {
            let _ = r.child(rp, kgpui::div(id + 2000).flex_none().foreground(tk.accent, dp(12, dpi)).font_weight(700), "✓");
        }
    };
}

fn render_sidebar_opts_popover(root: kgpui::Elements&, rp: i64, wb: const kcode_workbench::Workbench&,
                               zh: bool, p: const theme::Palette&, dpi: f32) {
    if wb.open_popover != kcode_workbench::POP_SIDEBAR_OPTS { return; }
    let tk = work_tokens(p);
    let _ = root.container(rp, kgpui::div(190280).absolute().left(dp(92, dpi)).top(dp(40, dpi))
        .column(dp(3, dpi)).w(dp(224, dpi)).padding(dp(8, dpi), dp(8, dpi)).rounded(dp(12, dpi))
        .bg(kgpui::rgba(tk.popover_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)), "SideOptsPop") { so, sop =>
        let _ = so.child(sop, kgpui::div(1902801).w_full().px(dp(8, dpi)).h(dp(18, dpi)).text_left()
            .foreground(p.faint, dp(10.5, dpi)).font_weight(600), theme::tr(zh, "Group by", "分组方式"));
        render_check_menu_row(so, sop, 190285, theme::tr(zh, "By project", "按项目分组"), wb.sidebar_grouped, ACT_SIDEBAR_GROUPED_TOGGLE, p, dpi);
        render_check_menu_row(so, sop, 1902802, theme::tr(zh, "Flat list", "无分组"), !wb.sidebar_grouped, ACT_SIDEBAR_GROUPED_TOGGLE, p, dpi);
        render_group_hairline(so, sop, 1902803, p, dpi);
        let _ = so.child(sop, kgpui::div(1902804).w_full().px(dp(8, dpi)).h(dp(18, dpi)).text_left()
            .foreground(p.faint, dp(10.5, dpi)).font_weight(600), theme::tr(zh, "Sort by", "排序方式"));
        render_check_menu_row(so, sop, 1902805, theme::tr(zh, "Last updated", "上次更新"), !wb.sidebar_sort_created, ACT_SIDEBAR_SORT_TOGGLE, p, dpi);
        render_check_menu_row(so, sop, 1902806, theme::tr(zh, "Created time", "创建时间"), wb.sidebar_sort_created, ACT_SIDEBAR_SORT_TOGGLE, p, dpi);
        render_group_hairline(so, sop, 1902807, p, dpi);
        let _ = so.child(sop, kgpui::div(190287).w_full().px(dp(8, dpi)).h(dp(18, dpi)).text_left()
            .foreground(p.faint, dp(10.5, dpi)).font_weight(600), theme::tr(zh, "Filter", "筛选范围"));
        let flbls = [theme::tr(zh, "All active", "全部对话"), theme::tr(zh, "Running", "运行中"), theme::tr(zh, "Archived", "已归档")];
        for fi in 3 {
            render_check_menu_row(so, sop, 190288 + fi, flbls[fi], wb.thread_filter == (fi as i32), ACT_THREAD_FILTER_BASE + fi, p, dpi);
        }
        render_group_hairline(so, sop, 1902808, p, dpi);
        let _ = so.container(sop, kgpui::div(190286).row(dp(8, dpi)).items_center().w_full().h(dp(28, dpi))
            .px(dp(8, dpi)).rounded(dp(6, dpi)).hover(kgpui::rgba(tk.row_hover))
            .on_click(ACT_SETTING_TOGGLE_BASE + 1), "SoCompact") { sc, scp =>
            let _ = sc.child(scp, kgpui::div(1902809).flex_1().text_left().foreground(p.strong, dp(12, dpi)).font_weight(500),
                theme::tr(zh, "Compact list", "紧凑模式"));
            let on = wb.settings.compact_mode;
            let _ = sc.container(scp, kgpui::div(1902810).relative().w(dp(34, dpi)).h(dp(19, dpi)).rounded_full().flex_none()
                .bg(kgpui::rgba(if on { tk.accent } else { p.line_strong })), "SoSw") { sw, swp =>
                let kb = kgpui::div(1902811).absolute().top(dp(2, dpi)).w(dp(15, dpi)).h(dp(15, dpi)).rounded_full().bg(kgpui::rgba(theme::hex(0xffffff)));
                let _ = sw.child(swp, if on { kb.right(dp(2, dpi)) } else { kb.left(dp(2, dpi)) }, "");
            };
        };
    };
}

// ---------------------------------------------------------------------------
// Semantic Two-Line Popover Cards (Anchored Cleanly Above WeChat Composer)
// ---------------------------------------------------------------------------

fn render_composer_popover(dk: kgpui::Elements&, dkp: i64, wb: const kcode_workbench::Workbench&,
                           target_sidx: i64, has_s: bool, cur_h: i32, cur_am: i32, cur_ef: i32,
                           cur_kf: bool, cur_plan: bool, goal_on: bool, active_field: i32,
                           preedit: const u8[:], anchor_below: bool, zh: bool, p: const theme::Palette&, dpi: f32) {
    let pop = wb.open_popover;
    if pop == kcode_workbench::POP_NONE || pop == kcode_workbench::POP_SIDEBAR_OPTS ||
       pop == kcode_workbench::POP_SESSION_MENU || pop == kcode_workbench::POP_BILLET_EDIT ||
       pop == kcode_workbench::POP_CONTEXT_MENU {
        return;
    }
    let tk = work_tokens(p);

    // Transparent click-outside scrim inside KCodeStage (only in bottom-docked chat; centered slot wraps narrowly)
    if !anchor_below {
        let _ = dk.child(dkp, kgpui::div(1929000).absolute().left(0).top(0).right(0).bottom(0)
            .on_click(ACT_POP_CLOSE), "");
    }

    let is_right = pop == kcode_workbench::POP_MODEL || pop == kcode_workbench::POP_GOAL;
    let pop_w: f32 = if pop == kcode_workbench::POP_PLUS_MENU { 312.0 }
        else if pop == kcode_workbench::POP_ACCESS { 348.0 }
        else if pop == kcode_workbench::POP_MODEL || pop == kcode_workbench::POP_BRANCH { 348.0 }
        else { 332.0 };
    // Empty home opens cleanly BELOW the centered Composer (plenty of empty space, zero top-edge clipping);
    // active chat opens cleanly ABOVE the bottom-docked Composer + metadata bar.
    let v_off: f32 = if anchor_below { 150.0 } else if pop == kcode_workbench::POP_PLUS_MENU { 162.0 } else { 156.0 };
    let base0 = kgpui::div(192900).absolute()
        .column(dp(3, dpi)).w(dp(pop_w, dpi))
        .padding(dp(10, dpi), dp(8, dpi)).rounded(dp(12, dpi))
        .bg(kgpui::rgba(tk.popover_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi));
    let base_box = if anchor_below { base0.top(dp(v_off, dpi)) } else { base0.bottom(dp(v_off, dpi)) };
    let anchored_box = if is_right {
        base_box.right(dp(16, dpi))
    } else if pop == kcode_workbench::POP_BRANCH {
        base_box.left(dp(110, dpi))
    } else {
        base_box.left(dp(16, dpi))
    };

    let _ = dk.container(dkp, anchored_box, "WorkPopoverCard") { pc, pcp =>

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
                let _ = pc.container(pcp, kgpui::div(rid).row(dp(8, dpi)).items_center().w_full().min_h(dp(34, dpi))
                    .px(dp(10, dpi)).py(dp(3, dpi)).rounded(dp(8, dpi))
                    .bg(kgpui::rgba(tk.row_active, if sel { 1.0 } else { 0.0 })).hover(kgpui::rgba(tk.row_hover))
                    .on_click(ACT_ACCESS_SET_BASE + m), "AccOpt") { ar, arp =>
                    let _ = ar.container(arp, kgpui::div(rid + 1).column(dp(1, dpi)).flex_1(), "AccTxt") { at, atp =>
                        let _ = at.child(atp, kgpui::div(rid + 2).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(if sel { 600 } else { 500 }),
                            kcode_model::access_mode_label(mi, zh));
                        let _ = at.child(atp, kgpui::div(rid + 3).w_full().text_left().foreground(p.muted, dp(11, dpi)),
                            kcode_model::access_mode_desc(mi, zh));
                    };
                    if sel {
                        let _ = ar.child(arp, kgpui::div(rid + 40).flex_none().foreground(tk.accent, dp(13, dpi)).font_weight(700), "✓");
                    }
                };
            }
            render_group_hairline(pc, pcp, 192929, p, dpi);
            render_toggle_row(pc, pcp, 192930,
                theme::tr(zh, "Plan Mode (Read-only)", "计划模式（只读规划）"),
                theme::tr(zh, "Propose a plan before editing files.", "修改代码前先阅读并给出计划。"),
                cur_plan, ACT_PLAN_MODE_TOGGLE, p, dpi);

        } else if pop == kcode_workbench::POP_MODEL {
            let _ = pc.container(pcp, kgpui::div(192940).row(dp(6, dpi)).items_center().w_full().h(dp(24, dpi)), "ModHdr") { mh, mhp =>
                let _ = mh.child(mhp, kgpui::div(192941).flex_1().text_left().foreground(p.strong, dp(12, dpi)).font_weight(600),
                    str(kcode_model::harness_label(cur_h), " · ", kcode_model::effort_label(cur_ef, zh)));
                let _ = mh.child(mhp, ghost_chip(1929405, wb.model_picker_expanded, ACT_MODEL_EXPAND_TOGGLE, p, dpi),
                    if wb.model_picker_expanded { theme::tr(zh, "Collapse ▴", "收起 ▴") } else { theme::tr(zh, "All 8 agents ▾", "全部 8 引擎 ▾") });
                wk_icon_only(mh, mhp, 192942, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 216, 20.0, 11.0, "Close", p, dpi);
            };
            let _ = pc.container(pcp, kgpui::div(19209).row(dp(4, dpi)).items_center().w_full().h(dp(28, dpi)).overflow_hidden(), "ModelHarnessRow1") { hs, hsp =>
                for h in 4 {
                    let hi = h as i32;
                    let avail = wb.env.harnesses[h].available;
                    let lbl: u8[>..] = str(if avail { "● " } else { "○ " }, kcode_model::harness_label(hi));
                    let _ = hs.child(hsp, pill_btn(192100 + h, cur_h == hi, ACT_HARNESS_BASE + h, p, dpi).flex_1(), lbl[..]);
                }
            };
            if wb.model_picker_expanded {
                let _ = pc.container(pcp, kgpui::div(192092).row(dp(4, dpi)).items_center().w_full().h(dp(28, dpi)).overflow_hidden(), "ModelHarnessRow2") { hs2, hs2p =>
                    for h in 4..kcode_model::HARNESS_COUNT {
                        let hi = h as i32;
                        let avail = wb.env.harnesses[h].available || hi == kcode_model::HARNESS_CUSTOM;
                        let lbl: u8[>..] = str(if avail { "● " } else { "○ " }, kcode_model::harness_label(hi));
                        let _ = hs2.child(hs2p, pill_btn(192100 + h, cur_h == hi, ACT_HARNESS_BASE + h, p, dpi).flex_1(), lbl[..]);
                    }
                };
            }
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
            // Rust KCode `m08_attach_pop`: Searchable Action & Mode Menu
            let pq = trim(wb.plus_query[..]);
            let _ = pc.container(pcp, kgpui::div(192990).row(dp(6, dpi)).items_center().w_full().h(dp(28, dpi)), "PlusSearchRow") { psr, psrp =>
                var pdisp: u8[>..] = [];
                let phas = format_field_text(wb.plus_query[..], theme::tr(zh, "Search modes, skills, or actions…", "搜索模式、技能或操作…"), active_field == FLD_PLUS_SEARCH, preedit, pdisp);
                let _ = psr.child(psrp, compact_input(192991, FLD_PLUS_SEARCH, active_field, phas, 26.0, p, dpi), pdisp[..]);
                wk_icon_only(psr, psrp, 192993, false, ACT_POP_CLOSE, 920, WK_IC_MUTED, 220, 22.0, 11.0, "Close", p, dpi);
            };
            // Section 1: Modes & Goal
            let m_titles = [
                theme::tr(zh, "Plan mode", "计划模式"),
                theme::tr(zh, "Diagnose & debug", "调试排障 ($k-debug)"),
                theme::tr(zh, "Multi-task split", "多任务分屏"),
                theme::tr(zh, "Ask / supervised", "询问审批模式"),
                theme::tr(zh, "Commands & skills", "命令与 13 战术技能"),
            ];
            let m_descs = [
                if cur_plan { theme::tr(zh, "Active · read-only", "已开启 · 只读规划") } else { theme::tr(zh, "Read-only planning", "先规划不改文件") },
                theme::tr(zh, "Insert diagnostic skill", "载入排障诊断技能"),
                theme::tr(zh, "Side-by-side agents", "并排运行两个对话"),
                theme::tr(zh, "Approve each tool", "逐项审批高危操作"),
                theme::tr(zh, "Browse all 13 skills", "浏览全部战术技能"),
            ];
            for mi in 5 {
                if !palette_matches_ci(m_titles[mi], pq) && !palette_matches_ci(m_descs[mi], pq) { continue; }
                let rid = 1929910 + mi * 4;
                let _ = pc.container(pcp, kgpui::div(rid).row(dp(8, dpi)).items_center().w_full().h(dp(30, dpi))
                    .px(dp(8, dpi)).rounded(dp(7, dpi)).hover(kgpui::rgba(tk.row_hover))
                    .on_click(ACT_PLUS_ACTION_BASE + mi), "PlusModeRow") { mr, mrp =>
                    let _ = mr.child(mrp, kgpui::div(rid + 1).flex_1().text_left().truncate()
                        .foreground(p.strong, dp(12, dpi)).font_weight(500), m_titles[mi]);
                    let _ = mr.child(mrp, kgpui::div(rid + 2).flex_none().foreground(p.faint, dp(10.5, dpi)), m_descs[mi]);
                };
            }
            // Inline Goal budget quick row
            if palette_matches_ci(theme::tr(zh, "Goal budget tokens", "目标 预算"), pq) {
                let _ = pc.container(pcp, kgpui::div(1929940).row(dp(6, dpi)).items_center().w_full().h(dp(30, dpi))
                    .px(dp(8, dpi)).rounded(dp(7, dpi)), "PlusGoalRow") { gr, grp =>
                    let _ = gr.child(grp, kgpui::div(1929941).flex_none().foreground(p.strong, dp(12, dpi)).font_weight(500),
                        theme::tr(zh, "Goal budget", "目标预算"));
                    var gdisp: u8[>..] = [];
                    let ghas = format_field_text(wb.goal_budget_input[..], theme::tr(zh, "e.g. 200k + Enter", "如 200k 回车确认"), active_field == FLD_GOAL_BUDGET, preedit, gdisp);
                    let _ = gr.child(grp, compact_input(1929942, FLD_GOAL_BUDGET, active_field, ghas, 24.0, p, dpi), gdisp[..]);
                    let _ = gr.child(grp, pill_btn(1929943, goal_on, ACT_GOAL_TOGGLE, p, dpi).h(dp(24, dpi)),
                        if goal_on { theme::tr(zh, "On", "开") } else { theme::tr(zh, "Off", "关") });
                };
            }
            render_group_hairline(pc, pcp, 1929950, p, dpi);
            // Section 2: Local Files & MCP
            let _ = pc.container(pcp, kgpui::div(1929951).row(dp(6, dpi)).items_center().w_full().h(dp(28, dpi)), "PlusAttachRow") { par, parp =>
                let _ = par.child(parp, pill_btn(1929952, false, ACT_WORK_ATTACH, p, dpi).flex_1(),
                    theme::tr(zh, "Attach local file…", "附加本地文件…"));
                let _ = par.child(parp, pill_btn(1929953, false, ACT_PLUS_ACTION_BASE + 5, p, dpi).flex_1(),
                    theme::tr(zh, "Manage MCP…", "管理 MCP…"));
            };
            let _ = pc.container(pcp, kgpui::div(192997).row(dp(4, dpi)).items_center().w_full().h(dp(26, dpi)).overflow_hidden(), "PlusSkills") { ps, psp =>
                let picks: i32[6] = [0, 2, 4, 7, 9, 12];
                for pi in 6 {
                    let sk = picks[pi];
                    let _ = ps.child(psp, ghost_chip(1929980 + pi, false, ACT_SKILL_USE_BASE + sk, p, dpi), kcode_model::skill_name(sk));
                }
            };
        }
    };
}

// ---------------------------------------------------------------------------
// WeChat-Style Transcript Pane (Right User Bubbles + Left Agent Bubbles + Tool Cards)
// ---------------------------------------------------------------------------

fn render_tool_or_think_item(tr: kgpui::Elements&, trp: i64, i: i64, cid: i64, pane_idx: i64,
                             it: const kcode_model::TranscriptItem&, find_hit: bool, active_hit: bool,
                             tool_slot: i64&, zh: bool, p: const theme::Palette&, dpi: f32) {
    let bcol = if active_hit { p.primary } else if find_hit { p.amber_ink } else { p.line };
    let bw: f32 = if active_hit { 2.0 } else if find_hit { 1.5 } else { 1.0 };
    if it.role == kcode_model::ROLE_TOOL {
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
            .outline(kgpui::rgba(bcol), dp(bw, dpi)), "ToolCard") { card, cap =>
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
            .outline(kgpui::rgba(bcol), dp(bw, dpi));
        let th_btn = if can_t { th_hdr.on_click(ACT_TOOL_TOGGLE_BASE + i) } else { th_hdr };
        let _ = tr.container(trp, kgpui::div(cid).column(dp(4, dpi)).w_full().flex_none(), "ThinkMsg") { tk, tkp =>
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
    }
}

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
    var fmatches: i64[>..] = [];
    collect_find_matches(wb, sidx, fq, fmatches);
    let active_match_item: i64 = if fmatches.len > 0 {
        fmatches[kcode_model::clamp_completion_index(wb.find_match_idx, fmatches.len as i32)]
    } else { -1 };

    // Collect indices for this session so we can group consecutive thinking/tool steps cleanly
    var s_items: i64[>..] = [];
    for i in wb.items.len {
        if wb.items[i].session_id[..] == sid { s_items.push(i); }
    }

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
            var tool_slot: i64 = 0;
            var grp_slot: i64 = 0;
            var pos_s: i64 = 0;
            while pos_s < s_items.len {
                let i = s_items[pos_s];
                let it = wb.items[i];

                // Aggregate consecutive ROLE_TOOL / ROLE_THINKING runs (>= 2 steps) into a calm collapsible group
                if it.role == kcode_model::ROLE_TOOL || it.role == kcode_model::ROLE_THINKING {
                    var run_end = pos_s + 1;
                    while run_end < s_items.len {
                        let nr = wb.items[s_items[run_end]].role;
                        if nr == kcode_model::ROLE_TOOL || nr == kcode_model::ROLE_THINKING { run_end += 1; } else { break; }
                    }
                    let run_len = run_end - pos_s;
                    if run_len >= 2 && grp_slot < 64 {
                        let gslot = grp_slot;
                        grp_slot += 1;
                        let is_live_tail = running && run_end == s_items.len;
                        var grp_hit = false;
                        var last_tool: u8[..64] = "";
                        for k in pos_s..run_end {
                            let gi = s_items[k];
                            let git = wb.items[gi];
                            if git.tool_name.len > 0 { kcode_model::copy64(last_tool, git.tool_name[..]); }
                            if fq.len > 0 && (find(git.text[..], fq) >= 0 || find(git.tool_name[..], fq) >= 0 || find(git.tool_summary[..], fq) >= 0) {
                                grp_hit = true;
                            }
                        }
                        let is_open = is_live_tail || wb.activity_expanded[gslot] || grp_hit;
                        let gid = 19480000 + pane_off + gslot * 16;
                        let _ = tr.container(trp, kgpui::div(gid).column(dp(6, dpi)).w_full().flex_none(), "ActGroup") { ag, agp =>
                            let _ = ag.container(agp, kgpui::div(gid + 1).row(dp(6, dpi)).items_center().w_full().h(dp(26, dpi))
                                .px(dp(10, dpi)).rounded(dp(7, dpi)).bg(kgpui::rgba(inset_group_bg(p)))
                                .hover(kgpui::rgba(p.hover)).outline(kgpui::rgba(if grp_hit { p.primary } else { p.line }), dp(1, dpi))
                                .on_click(ACT_ACTIVITY_GROUP_BASE + gslot), "ActGrpHdr") { ah, ahp =>
                                let _ = ah.child(ahp, kgpui::div(gid + 2).w(dp(12, dpi)).flex_none().foreground(p.faint, dp(10, dpi)),
                                    if is_open { "▾" } else { "▸" });
                                let _ = ah.child(ahp, kgpui::div(gid + 3).w(dp(7, dpi)).h(dp(7, dpi)).rounded_full().flex_none()
                                    .bg(kgpui::rgba(if is_live_tail { p.amber_ink } else { p.green_ink })), "");
                                let glbl: u8[>..] = if is_live_tail {
                                    str(theme::tr(zh, "Working · ", "执行中 · "), run_len, theme::tr(zh, " steps", " 步"))
                                } else {
                                    str(theme::tr(zh, "Worked · ", "已完成 · "), run_len, theme::tr(zh, " steps", " 步"))
                                };
                                let _ = ah.child(ahp, kgpui::div(gid + 4).flex_none().foreground(p.strong, dp(11.5, dpi)).font_weight(600), glbl[..]);
                                if last_tool.len > 0 {
                                    let _ = ah.child(ahp, kgpui::div(gid + 5).flex_1().text_left().truncate()
                                        .foreground(p.faint, dp(10.5, dpi)).font_mono(), last_tool[..]);
                                }
                            };
                            if is_open {
                                let _ = ag.container(agp, kgpui::div(gid + 6).column(dp(6, dpi)).w_full().pl(dp(12, dpi)), "ActGrpBody") { ab, abp =>
                                    for k in pos_s..run_end {
                                        let gi = s_items[k];
                                        let git = wb.items[gi];
                                        let gcid = 19400000 + pane_off + gi * 16;
                                        let ghit = fq.len > 0 && (find(git.text[..], fq) >= 0 || find(git.tool_name[..], fq) >= 0 || find(git.tool_summary[..], fq) >= 0);
                                        render_tool_or_think_item(ab, abp, gi, gcid, pane_idx, git, ghit, gi == active_match_item, tool_slot, zh, p, dpi);
                                    }
                                };
                            }
                        };
                        pos_s = run_end;
                        continue;
                    }
                }

                let cid = 19400000 + pane_off + i * 16;
                let find_hit = fq.len > 0 && (find(it.text[..], fq) >= 0 || find(it.tool_name[..], fq) >= 0 || find(it.tool_summary[..], fq) >= 0);
                let active_hit = i == active_match_item;
                let bcol = if active_hit { p.primary } else if find_hit { p.amber_ink } else { p.line };
                let bw: f32 = if active_hit { 2.0 } else if find_hit { 1.5 } else { 1.0 };

                if it.role == kcode_model::ROLE_USER {
                    let out_bg = if p.dark { theme::hex(0x323238) } else { theme::hex(0xf0f1f4) };
                    let _ = tr.container(trp, kgpui::div(cid).row(0).w_full().flex_none(), "UserWrap") { uw, uwp =>
                        let _ = uw.child(uwp, kgpui::div(cid + 1).w(dp(if is_split { 28 } else { 88 }, dpi)).flex_none(), "");
                        let _ = uw.container(uwp, kgpui::div(cid + 2).column(0).flex_1()
                            .padding(dp(12, dpi), dp(9, dpi)).rounded(dp(12, dpi)).bg(kgpui::rgba(out_bg))
                            .outline(kgpui::rgba(if active_hit || find_hit { bcol } else { work_border(p) }), dp(bw, dpi)), "UserBubble") { ub, ubp =>
                            let _ = ub.child(ubp, kgpui::div(cid + 3).w_full().text_left().whitespace_normal()
                                .foreground(p.strong, dp(13.5, dpi)), it.text[..]);
                        };
                    };
                } else if it.role == kcode_model::ROLE_TOOL || it.role == kcode_model::ROLE_THINKING {
                    render_tool_or_think_item(tr, trp, i, cid, pane_idx, it, find_hit, active_hit, tool_slot, zh, p, dpi);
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
                    var asst_ref: u8[..512] = "";
                    var asst_ln: i64 = 0;
                    let has_asst_ref = i < 500 && kcode_model::extract_repo_path_ref(it.text[..], asst_ref, asst_ln);
                    let _ = tr.container(trp, kgpui::div(cid).row(dp(10, dpi)).items_start().w_full().flex_none(), "AsstRow") { ar, arp =>
                        let _ = ar.child(arp, kgpui::div(cid + 1).w(dp(30, dpi)).h(dp(30, dpi)).rounded(dp(7, dpi)).flex_none()
                            .bg(kgpui::rgba(p.tray)).outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                            .foreground(p.strong, dp(10.5, dpi)).font_weight(700), harness_avatar_code(cur_h));
                        let _ = ar.container(arp, kgpui::div(cid + 2).column(dp(6, dpi)).flex_1()
                            .padding(dp(12, dpi), dp(10, dpi)).rounded(dp(12, dpi)).bg(kgpui::rgba(inset_group_bg(p)))
                            .outline(kgpui::rgba(if active_hit || find_hit { bcol } else { work_border(p) }), dp(bw, dpi)), "AsstBubble") { am, amp =>
                            render_markdown_body(am, amp, pane_off, i, it.text[..], zh, p, dpi);
                            if i < 500 {
                                let _ = am.container(amp, kgpui::div(cid + 11).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi)), "AsstFoot") { af, afp =>
                                    if has_asst_ref {
                                        let ref_lbl: u8[>..] = if asst_ln > 0 { str(asst_ref[..], ":", asst_ln) } else { asst_ref[..] };
                                        let _ = af.child(afp, kgpui::div(cid + 14).h(dp(20, dpi)).px(dp(7, dpi)).rounded(dp(5, dpi)).flex_none()
                                            .bg(kgpui::rgba(p.tray)).hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(10, dpi)).font_mono()
                                            .on_click(ACT_TOOL_OPEN_FILE_BASE + i), ref_lbl[..]);
                                    }
                                    let _ = af.child(afp, kgpui::div(cid + 12).flex_1(), "");
                                    let _ = af.child(afp, kgpui::div(cid + 13).h(dp(20, dpi)).px(dp(7, dpi)).rounded(dp(5, dpi)).flex_none()
                                        .hover(kgpui::rgba(p.hover)).foreground(p.faint, dp(10.5, dpi))
                                        .on_click(ACT_COPY_ITEM_BASE + i), theme::tr(zh, "Copy", "复制"));
                                };
                            }
                        };
                    };
                }
                pos_s += 1;
            }

            if s_items.len == 0 && is_split {
                let eb = 19265 + pane_idx * 20;
                let _ = tr.container(trp, kgpui::div(eb).column(dp(10, dpi)).items_center().justify_center().flex_1().w_full()
                    .padding(dp(20, dpi), dp(40, dpi)), "EmptyChat") { ec, ecp =>
                    let _ = ec.child(ecp, kgpui::div(eb + 1).w_full().h(dp(22, dpi)).text_center()
                        .foreground(p.muted, dp(13.5, dpi)).font_weight(500),
                        theme::tr(zh, "Click header to focus this pane", "点击上方标题栏切换焦点后发送指令"));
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

fn session_item_count(wb: const kcode_workbench::Workbench&, sidx: i64) -> i64 {
    if sidx < 0 || sidx >= wb.sessions.len { return 0; }
    let sid = wb.sessions[sidx].id[..];
    var cnt: i64 = 0;
    for i in wb.items.len {
        if wb.items[i].session_id[..] == sid { cnt += 1; }
    }
    return cnt;
}

fn render_composer_stack(dk: kgpui::Elements&, dkp: i64, wb: const kcode_workbench::Workbench&,
                         target_sidx: i64, has_s: bool, cur_h: i32, cur_am: i32, cur_ef: i32,
                         cur_kf: bool, cur_plan: bool, running: bool, bidi_live: bool,
                         split_ok: bool, goal_on: bool, active_field: i32, preedit: const u8[:],
                         zh: bool, p: const theme::Palette&, dpi: f32) {
    // 1. Live Interactive Multi-line Tool-Approval Card (with Always Allow + Pending Count)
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
        var pending_cnt: i64 = 0;
        for ai in wb.approvals.len {
            if wb.approvals[ai].session_id[..] == ap.session_id[..] &&
               wb.approvals[ai].state == kcode_model::APPROVAL_PENDING { pending_cnt += 1; }
        }
        let _ = dk.container(dkp, kgpui::div(19250).column(dp(6, dpi)).w_full().flex_none()
            .padding(dp(12, dpi), dp(9, dpi)).rounded(dp(10, dpi)).bg(kgpui::rgba(p.sidebar))
            .outline(kgpui::rgba(p.amber_ink), dp(1.5, dpi)), "ApprovalCard") { ac, acp =>
            let _ = ac.container(acp, kgpui::div(19252).row(dp(7, dpi)).items_center().w_full().h(dp(26, dpi)), "ApHead") { ah, ahp =>
                let _ = ah.child(ahp, kgpui::div(19251).px(dp(7, dpi)).h(dp(20, dpi)).rounded(dp(5, dpi)).flex_none()
                    .bg(kgpui::rgba(p.amber_ink)).foreground(p.on_primary, dp(10, dpi)).font_weight(700),
                    theme::tr(zh, "APPROVE?", "需审批"));
                let _ = ah.child(ahp, kgpui::div(19253).flex_1().h(dp(18, dpi)).text_left().truncate()
                    .foreground(p.strong, dp(12.5, dpi)).font_weight(700).font_mono(), ap.tool_name[..]);
                if pending_cnt > 1 {
                    let _ = ah.child(ahp, kgpui::div(19258).px(dp(6, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none()
                        .bg(kgpui::rgba(p.tray)).foreground(p.muted, dp(10, dpi)).font_mono(), str("1/", pending_cnt));
                }
                let _ = ah.child(ahp, kgpui::div(19255).h(dp(26, dpi)).px(dp(10, dpi)).rounded(dp(6, dpi)).flex_none()
                    .bg(kgpui::rgba(p.green_ink)).foreground(p.on_primary, dp(11, dpi)).font_weight(700)
                    .on_click(ACT_APPROVAL_ALLOW), theme::tr(zh, "Approve", "批准"));
                let _ = ah.child(ahp, kgpui::div(19257).h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(6, dpi)).flex_none()
                    .bg(kgpui::rgba(p.tray)).hover(kgpui::rgba(p.hover)).outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                    .foreground(p.strong, dp(11, dpi)).font_weight(600)
                    .on_click(ACT_APPROVAL_ALWAYS), theme::tr(zh, "Always", "本会话自动批准"));
                let _ = ah.child(ahp, kgpui::div(19256).h(dp(26, dpi)).px(dp(10, dpi)).rounded(dp(6, dpi)).flex_none()
                    .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(11, dpi)).font_weight(700)
                    .on_click(ACT_APPROVAL_DENY), theme::tr(zh, "Deny", "拒绝"));
            };
            let ap_detail: u8[>..] = if ap.tool_summary.len > 0 && ap.raw_input_json.len > 0 && ap.raw_input_json[..] != ap.tool_summary[..] {
                str(ap.tool_summary[..], "\n", ap.raw_input_json[..])
            } else if ap.tool_summary.len > 0 {
                ap.tool_summary[..]
            } else {
                ap.raw_input_json[..]
            };
            if ap_detail.len > 0 {
                let _ = ac.child(acp, kgpui::div(19254).w_full().max_h(dp(72, dpi)).overflow_hidden()
                    .padding(dp(8, dpi), dp(6, dpi)).rounded(dp(6, dpi))
                    .bg(kgpui::rgba(theme::code_bg(p.dark))).text_left().whitespace_normal()
                    .foreground(theme::code_ink(p.dark), dp(11, dpi)).font_mono(), ap_detail[..]);
            }
        };
    }

    // 2. Visual Queue Tray (queued follow-up prompts with Steer / Edit / Remove)
    if has_s && wb.queued_prompts.len > 0 {
        let target_sid = wb.sessions[target_sidx].id[..];
        var q_matches: i64[>..] = [];
        for qi in wb.queued_prompts.len {
            if wb.queued_prompts[qi].session_id[..] == target_sid { q_matches.push(qi); }
        }
        if q_matches.len > 0 {
            let _ = dk.container(dkp, kgpui::div(192700).column(dp(4, dpi)).w_full().flex_none()
                .padding(dp(10, dpi), dp(7, dpi)).rounded(dp(8, dpi))
                .bg(kgpui::rgba(inset_group_bg(p))).outline(kgpui::rgba(p.line), dp(1, dpi)), "QueueTray") { qt, qtp =>
                let _ = qt.child(qtp, kgpui::div(192701).w_full().h(dp(16, dpi)).text_left()
                    .foreground(p.muted, dp(10.5, dpi)).font_weight(600),
                    str(theme::tr(zh, "Queued follow-ups", "排队中的后续指令"), " (", q_matches.len, ")"));
                for slot in q_matches.len {
                    if slot >= 8 { break; }
                    let gqi = q_matches[slot];
                    let qrid = 192710 + slot * 6;
                    let _ = qt.container(qtp, kgpui::div(qrid).row(dp(6, dpi)).items_center().w_full().h(dp(24, dpi)), "QueueRow") { qr, qrp =>
                        let _ = qr.child(qrp, kgpui::div(qrid + 1).px(dp(5, dpi)).h(dp(16, dpi)).rounded(dp(4, dpi)).flex_none()
                            .bg(kgpui::rgba(p.tray)).foreground(p.faint, dp(9.5, dpi)).font_mono(), str("#", slot + 1));
                        let _ = qr.child(qrp, kgpui::div(qrid + 2).flex_1().h(dp(17, dpi)).text_left().truncate()
                            .foreground(p.ink, dp(11.5, dpi)), wb.queued_prompts[gqi].text[..]);
                        let _ = qr.child(qrp, ghost_chip(qrid + 3, false, ACT_QUEUE_STEER_BASE + gqi, p, dpi).h(dp(20, dpi)),
                            theme::tr(zh, "Steer", "插队"));
                        let _ = qr.child(qrp, ghost_chip(qrid + 4, false, ACT_QUEUE_EDIT_BASE + gqi, p, dpi).h(dp(20, dpi)),
                            theme::tr(zh, "Edit", "编辑"));
                        let _ = qr.child(qrp, kgpui::div(qrid + 5).w(dp(18, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none()
                            .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(11, dpi))
                            .on_click(ACT_QUEUE_REMOVE_BASE + gqi), "×");
                    };
                }
            };
        }
    }

    // 3. Live `/` Slash Command Completion Strip (keyboard ↑/↓/Tab/Enter navigable)
    let cmode = completion_mode(wb);
    if cmode == 1 {
        var sl_idxs: i32[>..] = [];
        completion_collect(wb, 1, sl_idxs);
        if sl_idxs.len > 0 {
            let sel = kcode_model::clamp_completion_index(wb.completion_idx, sl_idxs.len as i32);
            let _ = dk.container(dkp, kgpui::div(192290).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none().overflow_hidden(), "SlashBar") { sb, sbp =>
                for k in sl_idxs.len {
                    let si = sl_idxs[k];
                    let _ = sb.child(sbp, pill_btn(192300 + si, k == sel, ACT_SLASH_CMD_BASE + si, p, dpi), kcode_model::slash_cmd_name(si));
                }
                let _ = sb.child(sbp, kgpui::div(192319).flex_1().text_left().truncate().pl(dp(6, dpi))
                    .foreground(p.faint, dp(11, dpi)), kcode_model::slash_cmd_desc(sl_idxs[sel], zh));
            };
        }
    }

    // 4. Live `$` Skill Picker Strip (dynamically filtered + keyboard navigable, preserves 19229/19230)
    if wb.show_skill_picker || cmode == 2 {
        var sk_idxs: i32[>..] = [];
        if cmode == 2 {
            completion_collect(wb, 2, sk_idxs);
        } else {
            let picks: i32[6] = [0, 2, 4, 7, 9, 12];
            for pi in 6 { sk_idxs.push(picks[pi]); }
        }
        if sk_idxs.len > 0 {
            let sel = if cmode == 2 { kcode_model::clamp_completion_index(wb.completion_idx, sk_idxs.len as i32) } else { -1 };
            let _ = dk.container(dkp, kgpui::div(19229).row(dp(5, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none().overflow_hidden(), "SkillStrip") { ss, ssp =>
                for pi in sk_idxs.len {
                    let sk = sk_idxs[pi];
                    let _ = ss.child(ssp, pill_btn(19230 + pi, cmode == 2 && pi == sel, ACT_SKILL_USE_BASE + sk, p, dpi), kcode_model::skill_name(sk));
                }
                let _ = ss.child(ssp, ghost_chip(19236, false, ACT_SET_TAB_BASE + kcode_model::SET_TAB_SKILLS, p, dpi), theme::tr(zh, "All 13…", "全部 13 个…"));
            };
        }
    }

    // 5. Inline Harness Bar (preserves 19209/192100)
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

    // 6. Floating composer popovers are anchored cleanly inside KCodeStage (zero layout shift!)

    // 7. Authentic KCode Composer Box (`19240`): 22dp Pill Card (Writing area + Left `+` / Right `↑`)
    //    followed by borderless external metadata strip (Permission · Project › Branch | Model · Effort + Context Pill)
    let tk = work_tokens(p);
    let comp_focused = active_field == FLD_CHAT_INPUT;
    let card_outline = if comp_focused { tk.accent } else { tk.composer_border };
    let _ = dk.container(dkp, kgpui::div(19240).column(dp(8, dpi)).w_full().flex_none(), "KCodeComposerWrap") { cp, cpp =>

        let _ = cp.container(cpp, kgpui::div(192400).column(dp(6, dpi)).w_full().flex_none()
            .padding(dp(14, dpi), dp(12, dpi)).rounded(dp(22, dpi))
            .bg(kgpui::rgba(tk.composer_bg)).outline(kgpui::rgba(card_outline), dp(1, dpi)), "ComposerSurface") { cs, csp =>

            if wb.attachments.len > 0 {
                let _ = cs.container(csp, kgpui::div(192401).row(dp(5, dpi)).items_center().w_full().h(dp(24, dpi)).overflow_hidden(), "AttachChips") { ac, acp =>
                    for ai in wb.attachments.len {
                        if ai >= 8 { break; }
                        let att = wb.attachments[ai];
                        let cid = 192410 + ai * 3;
                        let _ = ac.container(acp, kgpui::div(cid).row(dp(4, dpi)).items_center().h(dp(22, dpi)).px(dp(7, dpi))
                            .rounded(dp(6, dpi)).bg(kgpui::rgba(tk.badge_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).flex_none(), "AttChip") { ch, chp =>
                            let _ = ch.child(chp, kgpui::div(cid + 1).max_w(dp(140, dpi)).truncate().foreground(p.ink, dp(11, dpi)).font_mono(), att.name[..]);
                            let _ = ch.child(chp, kgpui::div(cid + 2).w(dp(14, dpi)).h(dp(14, dpi)).rounded(dp(3, dpi))
                                .hover(kgpui::rgba(tk.row_hover)).foreground(p.muted, dp(11, dpi))
                                .on_click(ACT_ATTACH_REMOVE_BASE + ai), "×");
                        };
                    }
                };
            }

            var shown_draft: u8[>..] = [];
            if comp_focused && preedit.len > 0 {
                let cur = kcode_workbench::chat_cursor_at(wb);
                if cur > 0 { shown_draft.append(wb.chat_input[..cur]); }
                shown_draft.append(preedit);
                if cur < wb.chat_input.len { shown_draft.append(wb.chat_input[cur..]); }
            } else if wb.chat_input.len > 0 {
                shown_draft.append(wb.chat_input[..]);
            }
            let _ = cs.container(csp, kgpui::div(SCROLL_CHAT_INPUT).relative().column(0).w_full().min_h(dp(56, dpi)).max_h(dp(164, dpi))
                .px(dp(4, dpi)).py(dp(2, dpi)).track_scroll().overflow_hidden()
                .on_click(FLD_FIELD_BASE + FLD_CHAT_INPUT), "DraftWrap") { dw, dwp =>
                if shown_draft.len == 0 {
                    let ph: u8[>..] = if running && bidi_live {
                        theme::tr(zh, "Steer running agent live…", "实时插话纠偏…")
                    } else if running {
                        theme::tr(zh, "Queue a follow-up prompt…", "输入下一轮排队指令…")
                    } else {
                        theme::tr(zh, "Ask anything… Type / for commands or $ for skills", "输入任何任务… 输入 / 执行命令，输入 $ 调用技能")
                    };
                    let _ = dw.child(dwp, kgpui::div(192416).absolute().left(dp(8, dpi)).right(dp(4, dpi)).top(dp(2, dpi)).h(dp(22, dpi))
                        .text_left().foreground(p.faint, dp(14, dpi)), ph[..]);
                }
                let _ = dw.child(dwp, kgpui::div(19241).w_full().min_h(dp(22, dpi)).flex_none().px(dp(4, dpi))
                    .text_left().whitespace_normal().foreground(p.ink, dp(14, dpi))
                    .on_click(FLD_FIELD_BASE + FLD_CHAT_INPUT), shown_draft[..]);
            };

            // Inside Composer Bottom Action Bar: ONLY Left circular `+` (`192440` inside `19244`) & Right circular `↑` / `■`
            let _ = cs.container(csp, kgpui::div(19249).row(dp(6, dpi)).items_center().w_full().h(dp(30, dpi)), "CompActionRow") { ir, irp =>
                let plus_on = wb.open_popover == kcode_workbench::POP_PLUS_MENU;
                let _ = ir.container(irp, kgpui::div(19244).items_center().justify_center().flex_none(), "PlusWrap") { pw, pwp =>
                    let _ = pw.container(pwp, kgpui::div(192440).items_center().justify_center()
                        .w(dp(28, dpi)).h(dp(28, dpi)).rounded_full().flex_none()
                        .bg(kgpui::rgba(if plus_on { tk.row_active } else { tk.badge_bg })).hover(kgpui::rgba(tk.row_hover))
                        .on_click(ACT_POP_PLUS), theme::tr(zh, "Modes, skills, files & MCP", "模式、技能、文件与 MCP")) { ab, abp =>
                        wk_icon(ab, abp, 922, WK_IC_INK, 131, 13.5, dpi);
                    };
                };
                if cur_plan {
                    let _ = ir.child(irp, kgpui::div(192441).h(dp(22, dpi)).px(dp(8, dpi)).rounded_full().flex_none()
                        .bg(kgpui::rgba(tk.accent_soft)).foreground(tk.accent, dp(11, dpi)).font_weight(600)
                        .on_click(ACT_PLAN_MODE_TOGGLE), theme::tr(zh, "Plan", "计划模式"));
                }
                let _ = ir.child(irp, kgpui::div(19247).flex_1(), "");
                if running {
                    let send_lbl: u8[>..] = if bidi_live {
                        theme::tr(zh, "Steer", "插话")
                    } else if has_s && wb.sessions[target_sidx].queued_count > 0 {
                        str(theme::tr(zh, "Queue", "排队"), " ", wb.sessions[target_sidx].queued_count)
                    } else {
                        theme::tr(zh, "Queue", "排队")
                    };
                    let _ = ir.child(irp, kgpui::div(19243).h(dp(28, dpi)).px(dp(11, dpi)).rounded(dp(14, dpi)).flex_none()
                        .bg(kgpui::rgba(if bidi_live { tk.accent } else { p.amber_ink }))
                        .foreground(theme::hex(0xffffff), dp(11.5, dpi)).font_weight(600)
                        .on_click(ACT_CHAT_SEND), send_lbl[..]);
                    let _ = ir.container(irp, kgpui::div(19242).items_center().justify_center()
                        .w(dp(28, dpi)).h(dp(28, dpi)).rounded_full().flex_none()
                        .bg(kgpui::rgba(p.danger)).on_click(ACT_CHAT_STOP), theme::tr(zh, "Stop", "停止")) { stb, stbp =>
                        wk_icon(stb, stbp, 961, WK_IC_WHITE, 130, 12.0, dpi);
                    };
                } else {
                    let has_txt = wb.chat_input.len > 0;
                    let _ = ir.container(irp, kgpui::div(19242).items_center().justify_center()
                        .w(dp(28, dpi)).h(dp(28, dpi)).rounded_full().flex_none()
                        .bg(kgpui::rgba(if has_txt { tk.cta_bg } else { tk.badge_bg }))
                        .hover(kgpui::rgba(if has_txt { tk.accent } else { tk.row_hover }))
                        .on_click(ACT_CHAT_SEND), theme::tr(zh, "Send", "发送")) { sb, sbp =>
                        wk_icon(sb, sbp, 940, if has_txt { if p.dark { WK_IC_INK } else { WK_IC_WHITE } } else { WK_IC_MUTED }, 130, 14.0, dpi);
                    };
                }
            };
        };

        // Quiet KCode External Metadata Strip (Access · Project › Branch | Model · Effort + Context Pill)
        let narrow_meta = wb.inspector_open || split_ok;
        let _ = cp.container(cpp, kgpui::div(19245).row(dp(4, dpi)).items_center().w_full().h(dp(26, dpi)).px(dp(6, dpi)).overflow_hidden(), "CompMetaFoot") { cb, cbp =>
            let am_short = if cur_plan {
                theme::tr(zh, "Plan mode", "只读规划")
            } else if cur_am == kcode_model::ACCESS_FULL {
                theme::tr(zh, "Full access", "全权自动")
            } else if cur_am == kcode_model::ACCESS_AUTO_EDIT || cur_am == kcode_model::ACCESS_AUTO {
                theme::tr(zh, "Auto-edit", "自动接受编辑")
            } else {
                theme::tr(zh, "Supervised", "逐项询问")
            };
            wk_icon_chip(cb, cbp, 19216, wb.open_popover == kcode_workbench::POP_ACCESS || cur_plan, ACT_POP_ACCESS, 965, 133, am_short, p, dpi);

            var ws_br: u8[>..] = [];
            if wb.active_workspace >= 0 && wb.active_workspace < wb.workspaces.len {
                ws_br.append(wb.workspaces[wb.active_workspace].name[..]);
                if wb.workspaces[wb.active_workspace].is_git && wb.workspaces[wb.active_workspace].branch.len > 0 {
                    ws_br.append(" › ");
                    ws_br.append(wb.workspaces[wb.active_workspace].branch[..]);
                }
            } else {
                ws_br.append(theme::tr(zh, "Workspace", "工作区"));
            }
            wk_icon_chip(cb, cbp, 19246, wb.open_popover == kcode_workbench::POP_BRANCH, ACT_POP_BRANCH, 947, 135, ws_br[..], p, dpi);

            let _ = cb.child(cbp, kgpui::div(192471).flex_1(), "");

            var mod_lbl: u8[>..] = [];
            if wb.model_input.len > 0 {
                mod_lbl.append(wb.model_input[..kcode_model::utf8_prefix(wb.model_input[..], 24)]);
            } else {
                mod_lbl.append(kcode_model::harness_default_model_short(cur_h));
            }
            if !narrow_meta {
                mod_lbl.append("  ");
                mod_lbl.append(kcode_model::effort_label(cur_ef, zh));
            }
            wk_icon_chip(cb, cbp, 19248, wb.open_popover == kcode_workbench::POP_MODEL, ACT_POP_MODEL, 953, 134, mod_lbl[..], p, dpi);

            let used = if has_s { kcode_model::add_tokens_bounded(wb.sessions[target_sidx].input_tokens, wb.sessions[target_sidx].output_tokens) } else { 0 };
            let bud = if has_s { kcode_model::clamp_goal_budget(wb.sessions[target_sidx].goal_budget_tokens) } else { 200000 };
            let pct = kcode_model::goal_usage_pct(used, bud);
            let ctx_on = goal_on || wb.open_popover == kcode_workbench::POP_GOAL;
            let show_pct = goal_on || pct > 0;
            let _ = cb.container(cbp, kgpui::div(192240).row(dp(4, dpi)).items_center().justify_center()
                .h(dp(24, dpi)).px(dp(6, dpi)).rounded_full().flex_none()
                .bg(kgpui::rgba(if ctx_on { tk.accent_soft } else { tk.pane_bg }, if ctx_on { 1.0 } else { 0.0 }))
                .hover(kgpui::rgba(tk.row_hover)).on_click(ACT_POP_GOAL), "CtxMeter") { gm, gmp =>
                let _ = gm.child(gmp, kgpui::div(1922401).w(dp(11, dpi)).h(dp(11, dpi)).rounded_full().flex_none()
                    .outline(kgpui::rgba(if goal_on || pct > 0 { tk.accent } else { p.faint }), dp(1.5, dpi)), "");
                if show_pct {
                    let _ = gm.child(gmp, kgpui::div(1922402).flex_none()
                        .foreground(if ctx_on { tk.accent } else { p.muted }, dp(10.5, dpi)).font_mono(), str(pct, "%"));
                }
            };
        };
    };
}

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

    let empty_single = !split_ok && !wb.transcript_find_open && session_item_count(wb, target_sidx) == 0 && !running;
    if empty_single {
        // Pure serene Rust KCode empty home (`01_main.png`): NO inner ChatTopBar, NO repo line, ONLY centered Composer
        let tk = work_tokens(p);
        let _ = main.container(mp, kgpui::div(19265).column(0).items_center().justify_center().flex_1().w_full()
            .pl(dp(28, dpi)).pr(dp(28, dpi)).pt(dp(24, dpi)).pb(dp(96, dpi)).bg(kgpui::rgba(tk.pane_bg)).overflow_hidden(), "EmptyCenteredStage") { ec, ecp =>
            let _ = ec.container(ecp, kgpui::div(19239).relative().column(dp(6, dpi)).w_full().max_w(dp(660, dpi)).flex_none(), "CenteredComposerSlot") { dk, dkp =>
                render_composer_stack(dk, dkp, wb, target_sidx, has_s, cur_h, cur_am, cur_ef, cur_kf, cur_plan, running, bidi_live, false, goal_on, active_field, preedit, zh, p, dpi);
                render_composer_popover(dk, dkp, wb, target_sidx, has_s, cur_h, cur_am, cur_ef, cur_kf, cur_plan, goal_on, active_field, preedit, true, zh, p, dpi);
            };
        };
        return;
    }

    // 42dp Active Conversation Header (global sidebar & inspector toggles live in WorkTopChrome)
    let _ = main.container(mp, kgpui::div(19201).row(dp(8, dpi)).items_center().w_full().h(dp(42, dpi)).flex_none()
        .overflow_hidden().pl(dp(14, dpi)).pr(dp(14, dpi)).bg(kgpui::rgba(work_stage_bg(p))), "ChatTopBar") { tb, tbp =>
        let _ = tb.container(tbp, kgpui::div(19204).row(dp(7, dpi)).items_center().flex_1().overflow_hidden().h(dp(28, dpi)), "HeaderIdentity") { hi, hip =>
            let sdot = if running { p.amber_ink } else if has_s && wb.sessions[target_sidx].external_session_id.len > 0 { p.green_ink } else { p.faint };
            let _ = hi.child(hip, kgpui::div(19220).w(dp(7, dpi)).h(dp(7, dpi)).rounded_full().flex_none().bg(kgpui::rgba(sdot)), "");
            if wb.renaming_session {
                let _ = hi.container(hip, kgpui::div(19205).row(dp(4, dpi)).items_center().w(dp(260, dpi)).h(dp(26, dpi)), "RenameBox") { rb, rbp =>
                    var rdisp: u8[>..] = [];
                    let rhas = format_field_text(wb.rename_input[..], theme::tr(zh, "Thread title…", "输入新标题…"), active_field == FLD_RENAME_TITLE, preedit, rdisp);
                    let _ = rb.child(rbp, compact_input(19206, FLD_RENAME_TITLE, active_field, rhas, 24.0, p, dpi), rdisp[..]);
                    let _ = rb.child(rbp, soft_cta_btn(19207, ACT_RENAME_COMMIT, p, dpi), theme::tr(zh, "Save", "保存"));
                };
            } else {
                let title = if has_s { wb.sessions[target_sidx].title[..] } else { "KCode" };
                let _ = hi.child(hip, kgpui::div(19218).h(dp(26, dpi)).px(dp(6, dpi)).rounded(dp(6, dpi)).text_left().truncate()
                    .hover(kgpui::rgba(p.hover)).foreground(p.strong, dp(13.5, dpi)).font_weight(600)
                    .on_click(ACT_RENAME_TOGGLE), title, theme::tr(zh, "Click to rename", "点击重命名"));
            }
            if running {
                let _ = hi.child(hip, kgpui::div(192230).px(dp(7, dpi)).h(dp(20, dpi)).rounded(dp(6, dpi)).flex_none()
                    .bg(kgpui::rgba(inset_group_bg(p))).foreground(p.amber_ink, dp(10.5, dpi)).font_weight(500),
                    theme::tr(zh, "Working…", "运行中…"));
            }
        };

        wk_icon_only(tb, tbp, 192239, false, ACT_TRANSCRIPT_FIND_TOGGLE, 916,
            if wb.transcript_find_open { WK_IC_INK } else { WK_IC_MUTED }, 111, 26.0, 13.5,
            theme::tr(zh, "Find in chat (⌘F)", "查找聊天记录 (⌘F)"), p, dpi);
        wk_icon_only(tb, tbp, 192241, false, ACT_CHAT_FORK, 943, WK_IC_MUTED, 112, 26.0, 13.5,
            theme::tr(zh, "Fork thread", "分支对话"), p, dpi);
        wk_icon_only(tb, tbp, 19226, false, ACT_SPLIT_TOGGLE, 944,
            if split_ok { WK_IC_INK } else { WK_IC_MUTED }, 113, 26.0, 13.5,
            theme::tr(zh, "Split view", "分屏对比"), p, dpi);
        if split_ok {
            wk_icon_only(tb, tbp, 19227, false, ACT_SPLIT_NEXT, 929, WK_IC_MUTED, 114, 26.0, 13.0,
                theme::tr(zh, "Swap right pane", "切换右栏"), p, dpi);
        }
    };
    render_group_hairline(main, mp, 19202, p, dpi);

    // Inline `Cmd+F` Find Bar with match count + Prev/Next jump
    if wb.transcript_find_open {
        let fq = trim(wb.transcript_find_query[..]);
        var fmatches: i64[>..] = [];
        collect_find_matches(wb, target_sidx, fq, fmatches);
        let fcur = if fmatches.len > 0 { kcode_model::clamp_completion_index(wb.find_match_idx, fmatches.len as i32) + 1 } else { 0 };
        let _ = main.container(mp, kgpui::div(19280).row(dp(6, dpi)).items_center().w_full().h(dp(36, dpi)).flex_none()
            .px(dp(14, dpi)).bg(kgpui::rgba(p.sidebar)), "FindBar") { fb, fbp =>
            var fdisp: u8[>..] = [];
            let fhas = format_field_text(wb.transcript_find_query[..], theme::tr(zh, "Find in conversation…", "在当前对话中搜索…"), active_field == FLD_TRANSCRIPT_FIND, preedit, fdisp);
            let _ = fb.child(fbp, compact_input(19281, FLD_TRANSCRIPT_FIND, active_field, fhas, 24.0, p, dpi), fdisp[..]);
            if fq.len > 0 {
                let _ = fb.child(fbp, kgpui::div(19286).px(dp(6, dpi)).h(dp(20, dpi)).rounded(dp(4, dpi)).flex_none()
                    .bg(kgpui::rgba(p.tray)).foreground(if fmatches.len == 0 { p.danger } else { p.muted }, dp(10.5, dpi)).font_mono(),
                    str(fcur, " / ", fmatches.len));
            }
            let _ = fb.child(fbp, kgpui::div(19284).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(5, dpi)).flex_none()
                .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(12, dpi)).on_click(ACT_FIND_PREV), "↑");
            let _ = fb.child(fbp, kgpui::div(19285).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(5, dpi)).flex_none()
                .hover(kgpui::rgba(p.hover)).foreground(p.muted, dp(12, dpi)).on_click(ACT_FIND_NEXT), "↓");
            wk_icon_only(fb, fbp, 19282, false, ACT_TRANSCRIPT_FIND_CLEAR, 920, WK_IC_MUTED, 116, 24.0, 12.0, "Close", p, dpi);
        };
        render_group_hairline(main, mp, 19283, p, dpi);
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

    // Floating Jump-to-Bottom Pill when user scrolled up
    if wb.transcript_detached && !split_ok {
        let _ = main.container(mp, kgpui::div(192378).row(0).items_center().justify_center().w_full().h(dp(28, dpi)).flex_none().pb(dp(4, dpi)), "JumpBottomBar") { jb, jbp =>
            let _ = jb.child(jbp, kgpui::div(192379).h(dp(24, dpi)).px(dp(12, dpi)).rounded(dp(12, dpi)).flex_none()
                .bg(kgpui::rgba(p.sidebar)).hover(kgpui::rgba(p.hover)).outline(kgpui::rgba(p.line_strong), dp(1, dpi))
                .foreground(p.strong, dp(11, dpi)).font_weight(600)
                .on_click(ACT_SCROLL_BOTTOM), theme::tr(zh, "↓ Back to latest", "↓ 回到底部"));
        };
    }

    // Bottom Composer Dock (Centered max-w 780dp KCode card floating over stage)
    let _ = main.container(mp, kgpui::div(19239).column(dp(6, dpi)).items_center().w_full().flex_none()
        .px(dp(16, dpi)).pt(dp(4, dpi)).pb(dp(10, dpi)).bg(kgpui::rgba(work_stage_bg(p))), "BottomDock") { dk_o, dko =>
        let _ = dk_o.container(dko, kgpui::div(192390).column(dp(6, dpi)).w_full().max_w(dp(780, dpi)).flex_none(), "BottomDockInner") { dk, dkp =>
            render_composer_stack(dk, dkp, wb, target_sidx, has_s, cur_h, cur_am, cur_ef, cur_kf, cur_plan, running, bidi_live, split_ok, goal_on, active_field, preedit, zh, p, dpi);
        };
    };
    render_composer_popover(main, mp, wb, target_sidx, has_s, cur_h, cur_am, cur_ef, cur_kf, cur_plan, goal_on, active_field, preedit, false, zh, p, dpi);
}

// ---------------------------------------------------------------------------
// Phase 2: Dedicated Pull Requests Main Stage (`m03_prs`) & ⌘K Command Palette (`m02_search`)
// ---------------------------------------------------------------------------

fn render_pr_page(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                  zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = main.container(mp, kgpui::div(190700).column(0).flex_1().w_full().h_full()
        .bg(kgpui::rgba(tk.pane_bg)).overflow_hidden(), "PrMainPage") { prp, pp =>
        // Clean header matching Rust KCode (`m03_prs.png`): Title + muted subtitle + borderless refresh
        let _ = prp.container(pp, kgpui::div(190701).row(dp(8, dpi)).items_start().w_full().flex_none()
            .px(dp(24, dpi)).pt(dp(20, dpi)).pb(dp(10, dpi)), "PrHead") { ph, php =>
            let _ = ph.container(php, kgpui::div(190706).column(dp(4, dpi)).flex_1(), "PrTitleCol") { tc, tcp =>
                let _ = tc.child(tcp, kgpui::div(190703).w_full().text_left().foreground(p.strong, dp(22, dpi)).font_weight(600),
                    theme::tr(zh, "Pull requests", "拉取请求"));
                let _ = tc.child(tcp, kgpui::div(190707).w_full().text_left().foreground(p.muted, dp(12.5, dpi)),
                    theme::tr(zh, "Inspect open pull requests in the current project's GitHub repository.", "查看当前项目 GitHub 仓库中打开的拉取请求。"));
            };
            wk_icon_only(ph, php, 190704, false, ACT_GIT_SUB_PRS, 917, WK_IC_MUTED, 231, 28.0, 13.5,
                theme::tr(zh, "Refresh PRs", "刷新拉取请求"), p, dpi);
        };

        // Compact inline project selector
        let _ = prp.container(pp, kgpui::div(190710).row(dp(6, dpi)).items_center().w_full().h(dp(34, dpi)).flex_none()
            .px(dp(24, dpi)).overflow_hidden(), "PrWsRow") { pw, pwp =>
            wk_icon(pw, pwp, 947, WK_IC_MUTED, 234, 12.5, dpi);
            for wi in wb.workspaces.len {
                if wi >= 6 { break; }
                let act = wi == wb.active_workspace;
                let _ = pw.child(pwp, kgpui::div(190711 + wi).h(dp(26, dpi)).px(dp(10, dpi)).rounded(dp(7, dpi)).flex_none()
                    .bg(kgpui::rgba(if act { tk.row_active } else { tk.pane_bg }, if act { 1.0 } else { 0.0 }))
                    .hover(kgpui::rgba(tk.row_hover))
                    .foreground(if act { p.strong } else { p.muted }, dp(12, dpi)).font_weight(if act { 600 } else { 400 })
                    .on_click(ACT_WORKSPACE_SELECT_BASE + wi), wb.workspaces[wi].name[..]);
            }
        };

        let pf = kcode_model::clamp_pr_filter(wb.pr_filter);
        let tab_lbls = [
            theme::tr(zh, "Created by me", "我创建的"),
            theme::tr(zh, "Review requested", "待我审查"),
            theme::tr(zh, "All", "全部"),
        ];
        let _ = prp.container(pp, kgpui::div(190720).row(dp(18, dpi)).items_end().w_full().h(dp(36, dpi)).flex_none()
            .px(dp(24, dpi)), "PrTabs") { pt, ptp =>
            for ti in 3 {
                let on = pf == (ti as i32);
                let _ = pt.container(ptp, kgpui::div(190721 + ti * 3).column(dp(6, dpi)).items_center().flex_none()
                    .on_click(ACT_PR_FILTER_BASE + ti), "PrTab") { tb, tbp =>
                    let _ = tb.child(tbp, kgpui::div(190722 + ti * 3).px(dp(2, dpi)).h(dp(22, dpi))
                        .foreground(if on { p.strong } else { p.muted }, dp(13, dpi)).font_weight(if on { 600 } else { 400 }), tab_lbls[ti]);
                    let _ = tb.child(tbp, kgpui::div(190723 + ti * 3).w_full().h(dp(2, dpi))
                        .bg(kgpui::rgba(if on { p.strong } else { tk.pane_bg }, if on { 1.0 } else { 0.0 })), "");
                };
            }
        };
        render_group_hairline(prp, pp, 190730, p, dpi);

        // PR List or Calm Centered Empty State
        let _ = prp.container(pp, kgpui::div(190740).column(dp(6, dpi)).flex_1().w_full()
            .padding(dp(24, dpi), dp(16, dpi)).track_scroll().overflow_hidden(), "PrBody") { pb, pbp =>
            if wb.gh_prs.len == 0 {
                let _ = pb.container(pbp, kgpui::div(190741).column(dp(10, dpi)).items_center().justify_center().flex_1().w_full(), "PrEmpty") { pe, pep =>
                    let _ = pe.container(pep, kgpui::div(190742).items_center().justify_center()
                        .w(dp(44, dpi)).h(dp(44, dpi)).rounded(dp(12, dpi)).flex_none()
                        .bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)), "PrEmptyIcon") { pi, pip =>
                        wk_icon(pi, pip, 943, WK_IC_MUTED, 233, 20.0, dpi);
                    };
                    let _ = pe.child(pep, kgpui::div(190743).w_full().text_center().foreground(p.strong, dp(14.5, dpi)).font_weight(600),
                        theme::tr(zh, "No open pull requests", "暂无拉取请求"));
                    let msg: u8[>..] = if wb.gh_pr_err.len > 0 { wb.gh_pr_err[..] }
                        else { theme::tr(zh, "Open PRs from GitHub CLI (gh) will appear here. Click any PR to inspect its diff.", "通过本机 GitHub CLI (gh) 获取当前项目打开的 PR，点击任意项即可在右侧查看 Diff。") };
                    let _ = pe.child(pep, kgpui::div(190744).max_w(dp(420, dpi)).text_center().whitespace_normal()
                        .foreground(p.muted, dp(12, dpi)), msg[..]);
                };
            } else {
                let _ = pb.container(pbp, kgpui::div(190745).column(0).w_full().flex_none()
                    .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "PrGroup") { pg, pgp =>
                    for i in wb.gh_prs.len {
                        if i >= 20 { break; }
                        let pr = wb.gh_prs[i];
                        let rid = 19740000 + i * 8;
                        if i > 0 { render_group_hairline(pg, pgp, rid + 7, p, dpi); }
                        let active = i == wb.selected_pr;
                        let _ = pg.container(pgp, kgpui::div(rid).row(dp(10, dpi)).items_center().w_full().min_h(dp(50, dpi)).flex_none()
                            .px(dp(14, dpi)).py(dp(8, dpi))
                            .bg(kgpui::rgba(tk.row_active, if active { 1.0 } else { 0.0 })).hover(kgpui::rgba(tk.row_hover))
                            .on_click(ACT_GIT_PR_BASE + i), "PrRow") { r, rp2 =>
                            let _ = r.child(rp2, kgpui::div(rid + 1).w(dp(8, dpi)).h(dp(8, dpi)).rounded_full().flex_none()
                                .bg(kgpui::rgba(p.green_ink)), "");
                            let _ = r.container(rp2, kgpui::div(rid + 2).column(dp(2, dpi)).flex_1().overflow_hidden(), "PrMeta") { m, mp2 =>
                                let _ = m.child(mp2, kgpui::div(rid + 3).w_full().text_left().truncate()
                                    .foreground(p.strong, dp(13, dpi)).font_weight(500), pr.title[..]);
                                var sub: u8[>..] = [];
                                sub.append(str("#", pr.number));
                                if pr.author.len > 0 { sub.append(str(" · @", pr.author[..])); }
                                if pr.branch.len > 0 { sub.append(str(" · ", pr.branch[..])); }
                                let _ = m.child(mp2, kgpui::div(rid + 4).w_full().text_left().truncate()
                                    .foreground(p.muted, dp(11, dpi)).font_mono(), sub[..]);
                            };
                            let _ = r.child(rp2, kgpui::div(rid + 5).px(dp(7, dpi)).h(dp(20, dpi)).rounded_full().flex_none()
                                .bg(kgpui::rgba(tk.badge_bg)).foreground(p.muted, dp(10.5, dpi)),
                                theme::tr(zh, "View diff ›", "看 Diff ›"));
                        };
                    }
                };
            }
        };
    };
}

fn render_command_palette(root: kgpui::Elements&, rp: i64, wb: const kcode_workbench::Workbench&,
                          active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    if !wb.cmd_palette_open { return; }
    let tk = work_tokens(p);
    var items: PaletteEntry[>..] = [];
    var counts: i64[5] = [0, 0, 0, 0, 0];
    palette_collect_items(wb, zh, items, counts);
    let sel_idx = if items.len > 0 { kcode_model::clamp_completion_index(wb.cmd_palette_idx, items.len as i32) } else { 0 };
    let cur_sc = kcode_model::clamp_palette_scope(wb.cmd_palette_scope);

    // Click-outside scrim matching Rust KCode (`m02_search.png`)
    let _ = root.container(rp, kgpui::div(1908000).absolute().left(0).top(0).right(0).bottom(0)
        .column(0).items_center().pt(dp(58, dpi))
        .bg(kgpui::rgba(theme::hex(0x000000), if p.dark { 0.45 } else { 0.20 }))
        .on_click(ACT_CMD_PALETTE_CLOSE), "CmdPalScrim") { sc, scp =>
        let _ = sc.container(scp, kgpui::div(190800).column(0).w(dp(620, dpi)).max_h(dp(476, dpi)).flex_none()
            .rounded(dp(16, dpi)).bg(kgpui::rgba(tk.popover_bg))
            .outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "CmdPalModal") { md, mdp =>

            // 1. Clean Search Bar (no extra Esc pill)
            let _ = md.container(mdp, kgpui::div(190801).row(dp(10, dpi)).items_center().w_full().h(dp(48, dpi)).flex_none()
                .px(dp(16, dpi)), "CmdPalInputRow") { ir, irp =>
                wk_icon(ir, irp, 916, WK_IC_MUTED, 235, 15.0, dpi);
                var qdisp: u8[>..] = [];
                let qhas = format_field_text(wb.cmd_palette_query[..],
                    theme::tr(zh, "Search conversations, commands, files, settings…", "搜索对话、命令、文件或设置…"),
                    active_field == FLD_CMD_PALETTE, preedit, qdisp);
                let _ = ir.child(irp, kgpui::div(190802).flex_1().h(dp(30, dpi)).text_left().truncate()
                    .foreground(if qhas { p.strong } else { p.faint }, dp(14.5, dpi))
                    .on_click(FLD_FIELD_BASE + FLD_CMD_PALETTE), qdisp[..]);
            };
            render_group_hairline(md, mdp, 190804, p, dpi);

            // 2. 5 Monochrome Scope Pills + visual [⇥] hint
            let sc_lbls = [
                theme::tr(zh, "All", "全部"),
                theme::tr(zh, "Sessions", "对话"),
                theme::tr(zh, "Commands", "命令"),
                theme::tr(zh, "Files", "文件"),
                theme::tr(zh, "Settings", "设置"),
            ];
            let _ = md.container(mdp, kgpui::div(190805).row(dp(4, dpi)).items_center().w_full().h(dp(38, dpi)).flex_none()
                .px(dp(14, dpi)), "CmdPalScopes") { sr, srp =>
                for si in 5 {
                    let on = cur_sc == (si as i32);
                    let lbl: u8[>..] = str(sc_lbls[si], " ", counts[si]);
                    let _ = sr.child(srp, kgpui::div(190806 + si).h(dp(24, dpi)).px(dp(9, dpi)).rounded(dp(7, dpi)).flex_none()
                        .bg(kgpui::rgba(if on { tk.row_active } else { tk.popover_bg }, if on { 1.0 } else { 0.0 }))
                        .hover(kgpui::rgba(tk.row_hover))
                        .foreground(if on { p.strong } else { p.muted }, dp(11.5, dpi))
                        .font_weight(if on { 600 } else { 500 })
                        .on_click(ACT_CMD_PALETTE_SCOPE_BASE + si), lbl[..]);
                }
                let _ = sr.child(srp, kgpui::div(190812).flex_1(), "");
                let _ = sr.child(srp, kgpui::div(1908130).px(dp(5, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none()
                    .bg(kgpui::rgba(tk.badge_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi))
                    .foreground(p.muted, dp(10, dpi)).font_mono(), "⇥");
                let _ = sr.child(srp, kgpui::div(190813).flex_none().foreground(p.faint, dp(10.5, dpi)),
                    theme::tr(zh, "Next scope", "下一个范围"));
            };
            render_group_hairline(md, mdp, 190814, p, dpi);

            // 3. Scrollable Grouped Results list with clean vector icons
            let _ = md.container(mdp, kgpui::div(190815).column(dp(2, dpi)).flex_1().w_full()
                .padding(dp(8, dpi), dp(6, dpi)).track_scroll().overflow_hidden(), "CmdPalList") { pl, plp =>
                if items.len == 0 {
                    let _ = pl.child(plp, kgpui::div(190816).w_full().h(dp(44, dpi)).text_center()
                        .foreground(p.faint, dp(12.5, dpi)), theme::tr(zh, "No matching results", "暂无匹配结果"));
                } else {
                    var last_kind: i32 = -1;
                    for idx in items.len {
                        if idx >= 30 { break; }
                        let e = items[idx];
                        if cur_sc == kcode_model::PALETTE_SCOPE_ALL && e.kind != last_kind {
                            let sec_lbl = if e.kind == 1 { theme::tr(zh, "CONVERSATIONS", "对话") }
                                else if e.kind == 2 { theme::tr(zh, "COMMANDS", "命令") }
                                else if e.kind == 3 { theme::tr(zh, "FILES", "文件") }
                                else { theme::tr(zh, "SETTINGS", "设置") };
                            let _ = pl.child(plp, kgpui::div(1908170 + idx).w_full().h(dp(22, dpi)).pt(dp(4, dpi)).px(dp(10, dpi)).flex_none()
                                .text_left().foreground(p.faint, dp(10.5, dpi)).font_weight(600), sec_lbl);
                            last_kind = e.kind;
                        }
                        let is_sel = (idx as i32) == sel_idx;
                        let rid = 1908300 + idx * 6;
                        let ic_id: i64 = if e.kind == 1 { 949 } else if e.kind == 2 { 943 } else if e.kind == 3 { 947 } else { 946 };
                        let _ = pl.container(plp, kgpui::div(rid).row(dp(9, dpi)).items_center().w_full().h(dp(34, dpi)).flex_none()
                            .px(dp(10, dpi)).rounded(dp(8, dpi))
                            .bg(kgpui::rgba(tk.row_active, if is_sel { 1.0 } else { 0.0 }))
                            .hover(kgpui::rgba(tk.row_hover))
                            .on_click(ACT_CMD_PALETTE_EXEC_BASE + idx), "CmdPalRow") { row, rowp =>
                            if idx < 28 {
                                wk_icon(row, rowp, ic_id, if is_sel { WK_IC_INK } else { WK_IC_MUTED }, 450 + idx, 13.0, dpi);
                            } else {
                                let _ = row.child(rowp, kgpui::div(rid + 1).w(dp(13, dpi)).flex_none()
                                    .foreground(if is_sel { p.strong } else { p.faint }, dp(11, dpi)), "•");
                            }
                            let _ = row.child(rowp, kgpui::div(rid + 2).flex_1().text_left().truncate()
                                .foreground(p.strong, dp(12.5, dpi)).font_weight(if is_sel { 600 } else { 400 }), e.title[..]);
                            if e.subtitle.len > 0 {
                                let _ = row.child(rowp, kgpui::div(rid + 3).max_w(dp(200, dpi)).text_right().truncate()
                                    .foreground(p.faint, dp(11, dpi)), e.subtitle[..]);
                            }
                            if e.shortcut.len > 0 {
                                let _ = row.child(rowp, kgpui::div(rid + 4).px(dp(5, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none()
                                    .bg(kgpui::rgba(tk.badge_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi))
                                    .foreground(p.muted, dp(10, dpi)).font_mono(), e.shortcut[..]);
                            }
                        };
                    }
                }
            };
            render_group_hairline(md, mdp, 190895, p, dpi);
            // 4. Visual keycap footer (`↵ 打开` | `↑ ↓ 导航` `esc 关闭`)
            let _ = md.container(mdp, kgpui::div(190896).row(dp(6, dpi)).items_center().w_full().h(dp(34, dpi)).flex_none()
                .px(dp(14, dpi)), "CmdPalFoot") { ft, ftp =>
                let _ = ft.child(ftp, kgpui::div(1908961).px(dp(5, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none()
                    .bg(kgpui::rgba(tk.badge_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi))
                    .foreground(p.muted, dp(10, dpi)).font_mono(), "↵");
                let _ = ft.child(ftp, kgpui::div(190897).flex_1().text_left().foreground(p.faint, dp(11, dpi)),
                    theme::tr(zh, "Open", "打开"));
                let _ = ft.child(ftp, kgpui::div(1908962).px(dp(5, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none()
                    .bg(kgpui::rgba(tk.badge_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi))
                    .foreground(p.muted, dp(10, dpi)).font_mono(), "↑ ↓");
                let _ = ft.child(ftp, kgpui::div(1908963).flex_none().foreground(p.faint, dp(11, dpi)),
                    theme::tr(zh, "Navigate", "导航"));
                let _ = ft.child(ftp, kgpui::div(1908964).px(dp(5, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none()
                    .bg(kgpui::rgba(tk.badge_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi))
                    .foreground(p.muted, dp(10, dpi)).font_mono(), "esc");
                let _ = ft.child(ftp, kgpui::div(1908965).flex_none().foreground(p.faint, dp(11, dpi)),
                    theme::tr(zh, "Close", "关闭"));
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
            .padding(dp(8, dpi), dp(8, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(work_tokens(p).group_bg))
            .outline(kgpui::rgba(work_tokens(p).pane_border), dp(1, dpi)).track_scroll().overflow_hidden(), "WtList") { wl, wlp =>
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
                            let wt_armed = wb.confirm_kind == kcode_workbench::CONFIRM_WORKTREE && wb.confirm_idx == i;
                            let _ = wa.child(wap, kgpui::div(19690000 + i).h(dp(25, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                                .bg(kgpui::rgba(p.danger)).foreground(p.on_primary, dp(11, dpi)).font_weight(600)
                                .on_click(ACT_WT_REMOVE_BASE + i),
                                if wt_armed { theme::tr(zh, "Confirm?", "确认移除?") } else { theme::tr(zh, "Remove", "移除") });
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
            let _ = cb.child(cbp, soft_cta_btn(194097, ACT_GIT_COMMIT, p, dpi), theme::tr(zh, "Commit", "提交"));
        };
    } else if wb.git_subtab == kcode_model::GIT_TAB_HISTORY {
        let _ = main.container(mp, kgpui::div(19409).row(dp(5, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none(), "GitHistFilter") { hf, hfp =>
            var gdisp: u8[>..] = [];
            let ghas = format_field_text(wb.git_query[..], theme::tr(zh, "Filter commits…", "筛选提交…"), active_field == FLD_GIT_QUERY, preedit, gdisp);
            let _ = hf.child(hfp, compact_input(19406, FLD_GIT_QUERY, active_field, ghas, 26.0, p, dpi), gdisp[..]);
            let _ = hf.child(hfp, pill_btn(19407, false, ACT_GIT_SEARCH, p, dpi), theme::tr(zh, "Go", "查"));
        };
    }

    let g_tk = work_tokens(p);
    let _ = main.container(mp, kgpui::div(19410).column(dp(8, dpi)).flex_1().w_full().overflow_hidden(), "GitSplit") { gs, gsp =>
        let _ = gs.container(gsp, kgpui::div(SCROLL_GIT_LIST).column(dp(2, dpi)).w_full().h(dp(170, dpi)).flex_none()
            .padding(dp(6, dpi), dp(6, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(g_tk.group_bg))
            .outline(kgpui::rgba(g_tk.pane_border), dp(1, dpi)).track_scroll().overflow_hidden(), "GitList") { gl, glp =>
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

fn render_ansi_terminal_lines(to: kgpui::Elements&, top: i64, body: const u8[:], p: const theme::Palette&, dpi: f32) {
    var plain: u8[>..] = [];
    var aspans: kcode_model::AnsiSpan[>..] = [];
    var hspans: kgpui::TextHighlight[>..] = [];
    var pos: i64 = 0;
    var ln: i64 = 0;
    let base_fg = if p.dark { theme::hex(0xe5e7eb) } else { p.ink };
    while pos <= body.len && ln < 180 {
        var end = pos;
        while end < body.len && body[end] != '\n' { end += 1; }
        let raw_ln = body[pos..end];
        kcode_model::parse_ansi_sgr_line(raw_ln, plain, aspans);
        if plain.len == 0 { plain.push(' '); }
        hspans.clear();
        for sp in aspans {
            if sp.start >= 0 && sp.end > sp.start && sp.end <= plain.len {
                let col = ansi_fg_color(sp.fg_code, sp.bold, sp.dim, p.dark);
                let style = kgpui::HighlightStyle { has_color: true, color: col, weight: if sp.bold { 700 } else { 0 }, .. };
                hspans.push(kgpui::TextHighlight { sp.start, sp.end, style });
            }
        }
        let cel = to.child(top, kgpui::div(195100 + ln).w_full().min_h(dp(16, dpi)).flex_none()
            .text_left().whitespace_normal().foreground(base_fg, dp(11.5, dpi)).font_mono(), plain[..]);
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
    let tk = work_tokens(p);
    // Multi-terminal tab strip (`i05_inspector_terminal.png`): Terminal 1..N + '+' + controls
    let tcnt = if wb.term_tab_count < 1 { 1 } else if wb.term_tab_count > kcode_model::MAX_TERM_TABS { kcode_model::MAX_TERM_TABS } else { wb.term_tab_count };
    let atab = kcode_model::clamp_term_tab(wb.active_term_tab, tcnt);
    let _ = main.container(mp, kgpui::div(19500).row(dp(4, dpi)).items_center().w_full().h(dp(30, dpi)).flex_none(), "TermTop") { tt, ttp =>
        for ti in tcnt {
            let on = (ti as i32) == atab;
            let tid = 19541 + ti * 3;
            let _ = tt.container(ttp, kgpui::div(tid).row(dp(4, dpi)).items_center().h(dp(24, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                .bg(kgpui::rgba(if on { tk.row_active } else { tk.pane_bg }, if on { 1.0 } else { 0.0 }))
                .hover(kgpui::rgba(tk.row_hover))
                .on_click(ACT_TERM_TAB_SELECT_BASE + ti), "TermTab") { tb, tbp =>
                let _ = tb.child(tbp, kgpui::div(tid + 1).flex_none()
                    .foreground(if on { p.strong } else { p.muted }, dp(11, dpi)).font_weight(if on { 600 } else { 400 }),
                    str(theme::tr(zh, "Terminal ", "终端 "), ti + 1));
                if tcnt > 1 {
                    let _ = tb.child(tbp, kgpui::div(tid + 2).w(dp(14, dpi)).h(dp(14, dpi)).rounded(dp(3, dpi)).flex_none()
                        .hover(kgpui::rgba(tk.badge_bg)).foreground(p.faint, dp(10.5, dpi))
                        .on_click(ACT_TERM_TAB_CLOSE_BASE + ti), "×");
                }
            };
        }
        if tcnt < kcode_model::MAX_TERM_TABS {
            let _ = tt.child(ttp, kgpui::div(19559).w(dp(22, dpi)).h(dp(22, dpi)).rounded(dp(5, dpi)).flex_none()
                .hover(kgpui::rgba(tk.row_hover)).foreground(p.muted, dp(13, dpi))
                .on_click(ACT_TERM_TAB_NEW), "+");
        }
        let _ = tt.child(ttp, kgpui::div(19501).flex_1().text_left().truncate().foreground(p.faint, dp(10.5, dpi)).font_mono(), wb.terminal_cwd[..]);
        let pty_lbl: u8[>..] = if wb.pty.alive { "●" } else { "○" };
        let _ = tt.child(ttp, kgpui::div(19507).w(dp(16, dpi)).h(dp(20, dpi)).flex_none()
            .foreground(if wb.pty.alive { p.green_ink } else { p.faint }, dp(10, dpi)), pty_lbl[..]);
        let _ = tt.child(ttp, kgpui::div(19505).h(dp(22, dpi)).px(dp(7, dpi)).rounded(dp(5, dpi)).flex_none()
            .bg(kgpui::rgba(if wb.pty.alive || wb.term_proc.running { p.danger } else { tk.badge_bg }))
            .foreground(if wb.pty.alive || wb.term_proc.running { theme::hex(0xffffff) } else { p.muted }, dp(10, dpi)).font_weight(600)
            .on_click(ACT_TERM_CTRL_C), "Ctrl-C");
        wk_icon_only(tt, ttp, 19508, false, ACT_TERM_RESTART_PTY, 917, WK_IC_MUTED, 157, 22.0, 12.0, theme::tr(zh, "Restart PTY", "重启 PTY"), p, dpi);
        wk_icon_only(tt, ttp, 19506, false, ACT_TERM_CLEAR, 964, WK_IC_MUTED, 158, 22.0, 12.0, theme::tr(zh, "Clear", "清屏"), p, dpi);
    };
    let _ = main.container(mp, kgpui::div(SCROLL_TERMINAL).column(dp(1, dpi)).flex_1().w_full()
        .padding(dp(10, dpi), dp(8, dpi)).rounded(dp(8, dpi)).bg(kgpui::rgba(tk.group_bg))
        .outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).track_scroll().overflow_hidden(), "TermOut") { to, top =>
        let body: u8[>..] = if wb.terminal_output.len > 0 { wb.terminal_output[..] }
            else { theme::tr(zh, "Interactive POSIX PTY ready (ANSI 16-color).\n", "交互式 POSIX PTY 终端已就绪（支持 ANSI 16 色）。\n") };
        render_ansi_terminal_lines(to, top, body[..], p, dpi);
    };
    let _ = main.container(mp, kgpui::div(19530).row(dp(5, dpi)).items_center().w_full().h(dp(34, dpi)).flex_none(), "TermInput") { ti, tip =>
        let _ = ti.child(tip, kgpui::div(19531).w(dp(14, dpi)).flex_none().foreground(p.green_ink, dp(13, dpi)).font_weight(700).font_mono(), "$");
        var tdisp: u8[>..] = [];
        let thas = format_field_text(wb.terminal_input[..], theme::tr(zh, "Shell command…", "输入命令…"), active_field == FLD_TERMINAL, preedit, tdisp);
        let _ = ti.child(tip, compact_input(19532, FLD_TERMINAL, active_field, thas, 30.0, p, dpi), tdisp[..]);
        let _ = ti.child(tip, soft_cta_btn(19533, ACT_TERM_RUN, p, dpi), theme::tr(zh, "Run", "执行"));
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

fn render_inspector_home(dr: kgpui::Elements&, drp: i64, zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let tabs: i32[4] = [kcode_model::TAB_GIT, kcode_model::TAB_FILES, kcode_model::TAB_TERMINAL, kcode_model::TAB_TOOLCHAIN];
    let icons: i64[4] = [943, 947, 948, 904];
    let titles = [
        theme::tr(zh, "Changes", "变更"),
        theme::tr(zh, "Files", "文件"),
        theme::tr(zh, "Terminal", "终端"),
        theme::tr(zh, "K Verify", "K 验证"),
    ];
    let subs = [
        theme::tr(zh, "Inspect working tree diffs, commits & PRs", "查看当前工作区 Diff、提交与拉取请求"),
        theme::tr(zh, "Browse project directory and inspect source", "浏览项目文件树与高亮源码"),
        theme::tr(zh, "Open interactive POSIX PTY shell tabs", "打开交互式多标签 POSIX 终端"),
        theme::tr(zh, "Run k check / k verify / k test / k build", "执行原生 k verify 形式化验证与测试"),
    ];
    let _ = dr.container(drp, kgpui::div(190988).column(dp(6, dpi)).items_center().justify_center().flex_1().w_full()
        .padding(dp(20, dpi), dp(16, dpi)), "InspHome") { ih, ihp =>
        let _ = ih.container(ihp, kgpui::div(190989).column(dp(4, dpi)).w_full().max_w(dp(340, dpi)), "InspHomeList") { il, ilp =>
            let _ = il.child(ilp, kgpui::div(190990).w_full().h(dp(22, dpi)).px(dp(10, dpi)).text_left()
                .foreground(p.faint, dp(11, dpi)).font_weight(600), theme::tr(zh, "OPEN", "打开"));
            for i in 4 {
                let rid = 190991 + i * 3;
                let _ = il.container(ilp, kgpui::div(rid).row(dp(10, dpi)).items_center().w_full().min_h(dp(42, dpi)).flex_none()
                    .px(dp(10, dpi)).py(dp(6, dpi)).rounded(dp(8, dpi)).hover(kgpui::rgba(tk.row_hover))
                    .on_click(ACT_TAB_BASE + tabs[i]), "InspHomeRow") { r, rp2 =>
                    wk_icon(r, rp2, icons[i], WK_IC_MUTED, 240 + i, 15.0, dpi);
                    let _ = r.container(rp2, kgpui::div(rid + 1).column(dp(1, dpi)).flex_1(), "InspHomeTxt") { t, tp =>
                        let _ = t.child(tp, kgpui::div(rid + 2).w_full().text_left().foreground(p.strong, dp(13, dpi)).font_weight(500), titles[i]);
                        let _ = t.child(tp, kgpui::div(rid + 20).w_full().text_left().truncate().foreground(p.muted, dp(11, dpi)), subs[i]);
                    };
                };
            }
        };
    };
}

fn render_inspector_drawer(root: kgpui::Elements&, rp: i64, wb: const kcode_workbench::Workbench&,
                           active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let base_w = kcode_model::clamp_inspector_width(wb.inspector_width as! i64) as f32;
    let split_hot = wb.hover_inspector_split || wb.resizing_inspector;
    let d0 = kgpui::div(19095).relative().column(dp(8, dpi)).h_full()
        .rounded(dp(12, dpi)).overflow_hidden().padding(dp(12, dpi), dp(10, dpi))
        .bg(kgpui::rgba(tk.pane_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi));
    let d1 = if wb.inspector_expanded { d0.flex_1() } else { d0.w(dp(base_w, dpi)).flex_none() };
    let _ = root.container(rp, d1, "InspectorDrawer") { dr, drp =>
        if !wb.inspector_expanded {
            let _ = dr.child(drp, kgpui::div(INSPECTOR_SPLITTER_ID).absolute().left(0).top(0)
                .w(dp(if split_hot { 2 } else { 1 }, dpi)).h_full()
                .bg(kgpui::rgba(if split_hot { tk.accent } else { tk.pane_border })), "");
        }

        // Sleek underline TabStrip (`变更 · 文件 · 终端 · K 验证`) + '+' Launcher Home toggle
        let _ = dr.container(drp, kgpui::div(19096).row(dp(12, dpi)).items_end().w_full().h(dp(32, dpi)).flex_none(), "DrawerTabs") { dt, dtp =>
            let tabs: i32[4] = [kcode_model::TAB_GIT, kcode_model::TAB_FILES, kcode_model::TAB_TERMINAL, kcode_model::TAB_TOOLCHAIN];
            let tlbls = [theme::tr(zh, "Changes", "变更"), theme::tr(zh, "Files", "文件"), theme::tr(zh, "Terminal", "终端"), theme::tr(zh, "K Verify", "K 验证")];
            for ti in 4 {
                let on = !wb.inspector_home && wb.inspector_tab == tabs[ti];
                let tid = 19091 + ti;
                let _ = dt.container(dtp, kgpui::div(tid).column(dp(5, dpi)).items_center().flex_none()
                    .on_click(ACT_TAB_BASE + tabs[ti]), "InspTab") { tb, tbp =>
                    let _ = tb.child(tbp, kgpui::div(190910 + ti).h(dp(20, dpi))
                        .foreground(if on { p.strong } else { p.muted }, dp(12.5, dpi))
                        .font_weight(if on { 600 } else { 400 }), tlbls[ti]);
                    let _ = tb.child(tbp, kgpui::div(190915 + ti).w_full().h(dp(2, dpi))
                        .bg(kgpui::rgba(if on { p.strong } else { tk.pane_bg }, if on { 1.0 } else { 0.0 })), "");
                };
            }
            let _ = dt.child(dtp, kgpui::div(190987).w(dp(22, dpi)).h(dp(22, dpi)).mb(dp(4, dpi)).rounded(dp(5, dpi)).flex_none()
                .bg(kgpui::rgba(if wb.inspector_home { tk.row_active } else { tk.pane_bg }, if wb.inspector_home { 1.0 } else { 0.0 }))
                .hover(kgpui::rgba(tk.row_hover)).foreground(if wb.inspector_home { p.strong } else { p.muted }, dp(13, dpi))
                .on_click(ACT_INSPECTOR_HOME_TOGGLE), "+");
            let _ = dt.child(dtp, kgpui::div(19097).flex_1(), "");
        };
        render_group_hairline(dr, drp, 190986, p, dpi);
        if wb.inspector_home {
            render_inspector_home(dr, drp, zh, p, dpi);
        } else if wb.inspector_tab == kcode_model::TAB_FILES {
            render_files_panel(dr, drp, wb, active_field, preedit, zh, p, dpi);
        } else if wb.inspector_tab == kcode_model::TAB_TERMINAL {
            render_terminal_panel(dr, drp, wb, active_field, preedit, zh, p, dpi);
        } else if wb.inspector_tab == kcode_model::TAB_TOOLCHAIN {
            render_toolchain_panel(dr, drp, wb, active_field, preedit, zh, p, dpi);
        } else {
            render_git_panel(dr, drp, wb, active_field, preedit, zh, p, dpi);
        }
    };
}

// ---------------------------------------------------------------------------
// Phase 3: Inset Grouped Settings (`s01..s09`) + Flagship 7-Billet Command Topology
// ---------------------------------------------------------------------------

fn render_billet_card(parent: kgpui::Elements&, pid: i64, role: i32, sel_role: i32,
                      wb: const kcode_workbench::Workbench&, zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let res = kcode_workbench::resolve_billet_for_wb(wb, role);
    let st_col = if res.status == kcode_model::BILLET_STATUS_CUSTOM { tk.accent }
        else if res.status == kcode_model::BILLET_STATUS_AUTO { p.green_ink }
        else if res.status == kcode_model::BILLET_STATUS_FALLBACK { p.amber_ink }
        else { p.danger };
    let cid = 19700 + role * 10;
    let is_sel = role == sel_role;
    let _ = parent.container(pid, kgpui::div(cid).column(dp(2, dpi)).flex_1().padding(dp(9, dpi), dp(5, dpi))
        .rounded(dp(10, dpi)).bg(kgpui::rgba(if is_sel { tk.accent_soft } else { tk.composer_bg }))
        .hover(kgpui::rgba(if is_sel { tk.accent_soft } else { tk.row_hover }))
        .outline(kgpui::rgba(if is_sel { tk.accent } else { tk.pane_border }), dp(if is_sel { 1.5 } else { 1.0 }, dpi))
        .on_click(ACT_BILLET_EDIT_BASE + role), "BilletCard") { bc, bcp =>
        // Line 1: Code badge + Role name + Status pill
        let _ = bc.container(bcp, kgpui::div(cid + 1).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi)), "BilletHead") { bh, bhp =>
            let _ = bh.child(bhp, kgpui::div(cid + 2).w(dp(20, dpi)).h(dp(20, dpi)).rounded(dp(5, dpi)).flex_none()
                .bg(kgpui::rgba(if is_sel { tk.accent } else { tk.badge_bg }))
                .foreground(if is_sel { theme::hex(0xffffff) } else { p.strong }, dp(10.5, dpi)).font_weight(700),
                kcode_model::billet_code(role));
            let _ = bh.child(bhp, kgpui::div(cid + 3).flex_1().text_left().truncate().foreground(p.strong, dp(12.5, dpi)).font_weight(600),
                kcode_model::billet_name(role, zh));
            let _ = bh.child(bhp, kgpui::div(cid + 4).px(dp(6, dpi)).h(dp(16, dpi)).rounded_full().flex_none()
                .bg(kgpui::rgba(if is_sel { tk.pane_bg } else { tk.badge_bg }))
                .foreground(st_col, dp(9.5, dpi)).font_weight(600),
                kcode_model::billet_status_label(res.status, zh));
        };
        // Line 2: Capability chip + Flow notation
        let _ = bc.container(bcp, kgpui::div(cid + 5).row(dp(5, dpi)).items_center().w_full().h(dp(16, dpi)), "BilletSub") { bs2, bs2p =>
            let _ = bs2.child(bs2p, kgpui::div(cid + 8).px(dp(5, dpi)).h(dp(15, dpi)).rounded(dp(4, dpi)).flex_none()
                .bg(kgpui::rgba(if is_sel { tk.pane_bg } else { tk.badge_bg }))
                .foreground(p.muted, dp(9.5, dpi)).font_weight(500),
                kcode_model::billet_capability_label(role, zh));
            let _ = bs2.child(bs2p, kgpui::div(cid + 7).flex_1().text_left().truncate()
                .foreground(p.faint, dp(10, dpi)).font_mono(),
                kcode_model::billet_flow_label(role, zh));
        };
        // Line 3: Calm binding strip (no redundant per-card dispatch button)
        var h_lbl: u8[>..] = [];
        if res.harness == kcode_model::HARNESS_AUTO {
            h_lbl.append(theme::tr(zh, "No agent installed", "未检测到可用智能体"));
        } else {
            h_lbl.append(kcode_model::harness_label(res.harness));
            if wb.billet_models[role].model.len > 0 {
                h_lbl.append(" · ");
                h_lbl.append(wb.billet_models[role].model[..]);
            } else if wb.billet_overrides[role] == kcode_model::HARNESS_AUTO {
                h_lbl.append(theme::tr(zh, " · Auto", " · 自动选择"));
            }
        }
        let _ = bc.container(bcp, kgpui::div(cid + 9).row(dp(6, dpi)).items_center().w_full().h(dp(20, dpi))
            .px(dp(7, dpi)).rounded(dp(5, dpi)).bg(kgpui::rgba(if is_sel { tk.pane_bg } else { tk.group_bg })), "BilletBindStrip") { bs, bsp =>
            let _ = bs.child(bsp, kgpui::div(cid + 6).flex_1().text_left().truncate()
                .foreground(if res.harness == kcode_model::HARNESS_AUTO { p.danger } else { p.ink }, dp(10.5, dpi)).font_weight(500).font_mono(), h_lbl[..]);
        };
    };
}

fn render_phase_bus_connector(sc: kgpui::Elements&, scp: i64, id: i64, label: const u8[:],
                              fork_from_one: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let stem_col = p.line_strong;
    let _ = sc.container(scp, kgpui::div(id).column(0).items_center().w_full().h(dp(33, dpi)).flex_none(), "TopoBus") { cn, cnp =>
        if fork_from_one {
            let _ = cn.child(cnp, kgpui::div(id + 1).w(dp(1.5, dpi)).h(dp(5, dpi)).bg(kgpui::rgba(stem_col)), "");
        } else {
            let _ = cn.container(cnp, kgpui::div(id + 1).row(dp(10, dpi)).w_full().h(dp(5, dpi)), "TopoTopStems") { ts, tsp =>
                let _ = ts.container(tsp, kgpui::div(id + 10).flex_1().items_center().justify_center(), "StemL") { sl, slp =>
                    let _ = sl.child(slp, kgpui::div(id + 11).w(dp(1.5, dpi)).h_full().bg(kgpui::rgba(stem_col)), "");
                };
                let _ = ts.container(tsp, kgpui::div(id + 12).flex_1().items_center().justify_center(), "StemR") { sr, srp =>
                    let _ = sr.child(srp, kgpui::div(id + 13).w(dp(1.5, dpi)).h_full().bg(kgpui::rgba(stem_col)), "");
                };
            };
        }
        let _ = cn.container(cnp, kgpui::div(id + 2).row(dp(8, dpi)).items_center().w_full().h(dp(16, dpi)), "TopoBusRow") { br, brp =>
            let _ = br.child(brp, kgpui::div(id + 3).flex_1().h(dp(1, dpi)).bg(kgpui::rgba(stem_col)), "");
            let _ = br.child(brp, kgpui::div(id + 4).px(dp(9, dpi)).h(dp(15, dpi)).rounded_full().flex_none()
                .bg(kgpui::rgba(tk.accent_soft))
                .foreground(tk.accent, dp(9.5, dpi)).font_weight(600), label);
            let _ = br.child(brp, kgpui::div(id + 5).flex_1().h(dp(1, dpi)).bg(kgpui::rgba(stem_col)), "");
        };
        let _ = cn.container(cnp, kgpui::div(id + 6).row(dp(10, dpi)).w_full().h(dp(12, dpi)), "TopoDropArrows") { da, dap =>
            let _ = da.child(dap, kgpui::div(id + 7).flex_1().text_center().foreground(tk.accent, dp(10.5, dpi)).font_weight(700), "↓");
            let _ = da.child(dap, kgpui::div(id + 8).flex_1().text_center().foreground(tk.accent, dp(10.5, dpi)).font_weight(700), "↓");
        };
    };
}

fn render_settings_nav_item(sn: kgpui::Elements&, snp: i64, ti: i32, icon_id: i64,
                            wb: const kcode_workbench::Workbench&, sq: const u8[:],
                            zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let lbl = kcode_model::settings_tab_label(ti, zh);
    if sq.len > 0 && !palette_matches_ci(lbl, sq) { return; }
    let on = wb.settings_tab == ti;
    let _ = sn.container(snp, kgpui::div(19620 + ti).row(dp(8, dpi)).items_center().h(dp(30, dpi)).w_full().flex_none()
        .px(dp(9, dpi)).rounded(dp(8, dpi))
        .bg(kgpui::rgba(tk.row_active, if on { 1.0 } else { 0.0 }))
        .hover(kgpui::rgba(if on { tk.row_active } else { tk.row_hover }))
        .on_click(ACT_SET_TAB_BASE + ti), "SetTabRow") { tr, trp =>
        wk_icon(tr, trp, icon_id, if on { WK_IC_INK } else { WK_IC_MUTED }, 160 + ti, 13.5, dpi);
        let _ = tr.child(trp, kgpui::div(196200 + ti).flex_1().text_left().truncate()
            .foreground(if on { p.strong } else { p.muted }, dp(12.5, dpi))
            .font_weight(if on { 600 } else { 400 }), lbl);
    };
}

fn render_settings_general(sc: kgpui::Elements&, scp: i64, wb: const kcode_workbench::Workbench&,
                           active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = sc.container(scp, kgpui::div(198209).column(dp(3, dpi)).w_full().flex_none(), "GenHead") { gh, ghp =>
        let _ = gh.child(ghp, kgpui::div(19630).w_full().text_left().foreground(p.strong, dp(20, dpi)).font_weight(600),
            theme::tr(zh, "General", "通用设置"));
        let _ = gh.child(ghp, kgpui::div(198208).w_full().text_left().foreground(p.muted, dp(12.5, dpi)),
            theme::tr(zh, "Configure interaction shortcuts, Git behavior, and completion notifications.", "配置对话交互、本机 Git 工作树与任务通知偏好。"));
    };
    let _ = sc.child(scp, kgpui::div(198218).w_full().text_left().foreground(p.faint, dp(11, dpi)).font_weight(600),
        theme::tr(zh, "INTERACTION & CHAT", "交互与对话"));
    let _ = sc.container(scp, kgpui::div(198210).column(0).w_full().flex_none()
        .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "GenGrp1") { g1, g1p =>
        render_toggle_row(g1, g1p, 19830, theme::tr(zh, "Send with Cmd/Ctrl + Enter", "使用 ⌘/Ctrl + Enter 发送"),
            theme::tr(zh, "Enter inserts a newline; Cmd/Ctrl + Enter sends the prompt.", "开启后回车换行，⌘/Ctrl + Enter 发送指令。"), wb.settings.send_with_cmd_enter, ACT_SETTING_TOGGLE_BASE + 0, p, dpi);
        render_group_hairline(g1, g1p, 198211, p, dpi);
        render_toggle_row(g1, g1p, 19836, theme::tr(zh, "Compact thread list", "紧凑会话列表模式"),
            theme::tr(zh, "Fit more agent threads in the sidebar.", "缩小侧边栏会话行高，一屏显示更多对话。"), wb.settings.compact_mode, ACT_SETTING_TOGGLE_BASE + 1, p, dpi);
        render_group_hairline(g1, g1p, 198212, p, dpi);
        render_toggle_row(g1, g1p, 19842, theme::tr(zh, "Escape stops running agent", "按 Esc 停止当前智能体"),
            theme::tr(zh, "Press Esc to interrupt an active turn.", "运行中按 Esc 快速发送中断信号。"), wb.settings.escape_stops_run, ACT_SETTING_TOGGLE_BASE + 2, p, dpi);
        render_group_hairline(g1, g1p, 198213, p, dpi);
        render_toggle_row(g1, g1p, 19848, theme::tr(zh, "Keep agents running after quit", "退出后保持后台运行"),
            theme::tr(zh, "Keep background agent tasks alive when window closes.", "关闭窗口时不立即终止未完成的后台任务。"), wb.settings.keep_running_after_quit, ACT_SETTING_TOGGLE_BASE + 3, p, dpi);
    };
    let _ = sc.child(scp, kgpui::div(198219).w_full().text_left().foreground(p.faint, dp(11, dpi)).font_weight(600),
        theme::tr(zh, "GIT (ON THIS COMPUTER)", "Git（在此电脑上）"));
    let _ = sc.container(scp, kgpui::div(198214).column(0).w_full().flex_none()
        .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "GenGrp2") { g2, g2p =>
        render_toggle_row(g2, g2p, 19854, theme::tr(zh, "Git commit credit (Co-Authored-By)", "Git 提交保留智能体署名"),
            theme::tr(zh, "Allow coding agents to include attribution trailers in commits.", "允许智能体提交代码时附带协作署名。"), wb.settings.commit_credit, ACT_SETTING_TOGGLE_BASE + 4, p, dpi);
        render_group_hairline(g2, g2p, 198217, p, dpi);
        let _ = g2.container(g2p, kgpui::div(19872).column(dp(6, dpi)).w_full().flex_none()
            .padding(dp(14, dpi), dp(10, dpi)), "WtDirBox") { wd, wdp =>
            let _ = wd.child(wdp, kgpui::div(19873).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(500),
                theme::tr(zh, "Custom Git Worktrees Directory", "Git Worktrees 自定义目录"));
            var wddisp: u8[>..] = [];
            let wdhas = format_field_text(wb.settings.worktree_custom_dir[..], "~/.kcode/worktrees (default)", active_field == FLD_WT_CUSTOM_DIR, preedit, wddisp);
            let _ = wd.child(wdp, compact_input(19874, FLD_WT_CUSTOM_DIR, active_field, wdhas, 28.0, p, dpi), wddisp[..]);
        };
    };
    let _ = sc.child(scp, kgpui::div(1982191).w_full().text_left().foreground(p.faint, dp(11, dpi)).font_weight(600),
        theme::tr(zh, "NOTIFICATIONS", "通知"));
    let _ = sc.container(scp, kgpui::div(1982192).column(0).w_full().flex_none()
        .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "GenGrp3") { g3, g3p =>
        render_toggle_row(g3, g3p, 19860, theme::tr(zh, "Desktop completion notifications", "任务完成桌面通知"),
            theme::tr(zh, "Notify when background agent turns finish or need approval.", "后台会话完成或需要审批时发送提醒。"), wb.settings.desktop_notifications, ACT_SETTING_TOGGLE_BASE + 5, p, dpi);
        render_group_hairline(g3, g3p, 198216, p, dpi);
        render_toggle_row(g3, g3p, 19866, theme::tr(zh, "Sound chimes", "完成提示音效"),
            theme::tr(zh, "Play a subtle sound on completion or tool approval request.", "任务完成或弹出审批请求时播放提示音。"), wb.settings.sound_chimes, ACT_SETTING_TOGGLE_BASE + 6, p, dpi);
    };
}

fn render_settings_providers(sc: kgpui::Elements&, scp: i64, wb: const kcode_workbench::Workbench&,
                             active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = sc.container(scp, kgpui::div(19631).row(dp(8, dpi)).items_start().w_full().flex_none(), "ProvHead") { ph, php =>
        let _ = ph.container(php, kgpui::div(196310).column(dp(3, dpi)).flex_1(), "ProvTitleCol") { pt, ptp =>
            let _ = pt.child(ptp, kgpui::div(19632).w_full().text_left().foreground(p.strong, dp(20, dpi)).font_weight(600),
                theme::tr(zh, "Providers", "提供方与本地智能体"));
            let _ = pt.child(ptp, kgpui::div(196320).w_full().text_left().foreground(p.muted, dp(12.5, dpi)),
                theme::tr(zh, "Manage local coding agent CLIs, default execution policy, and model overrides.", "检测本机编码智能体 CLI，并配置默认权限、引擎选项与自定义参数。"));
        };
        wk_icon_pill(ph, php, 19633, false, ACT_REPROBE_ENV, 917, 170, theme::tr(zh, "Re-Probe", "重新检测"), p, dpi);
    };
    for h in kcode_model::HARNESS_COUNT {
        let info = wb.env.harnesses[h];
        if !info.available { continue; }
        let hid = 198800 + h * 10;
        let _ = sc.container(scp, kgpui::div(hid).row(dp(10, dpi)).items_center().w_full().min_h(dp(50, dpi)).flex_none()
            .px(dp(14, dpi)).py(dp(8, dpi)).rounded(dp(10, dpi))
            .bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)), "ProvInstCard") { pr, prp =>
            let _ = pr.child(prp, kgpui::div(hid + 1).w(dp(28, dpi)).h(dp(28, dpi)).rounded(dp(7, dpi)).flex_none()
                .bg(kgpui::rgba(tk.accent_soft)).foreground(tk.accent, dp(10.5, dpi)).font_weight(700), harness_avatar_code(h));
            let _ = pr.container(prp, kgpui::div(hid + 2).column(dp(2, dpi)).flex_1().overflow_hidden(), "PrInfo") { pi, pip =>
                let _ = pi.child(pip, kgpui::div(hid + 3).w_full().text_left().foreground(p.strong, dp(13, dpi)).font_weight(600), kcode_model::harness_label(h));
                let detail: u8[>..] = if info.version.len > 0 { str(info.version[..], " · ", info.executable[..]) } else { info.executable[..] };
                let _ = pi.child(pip, kgpui::div(hid + 4).w_full().text_left().truncate().foreground(p.muted, dp(11, dpi)).font_mono(), detail[..]);
            };
            let _ = pr.child(prp, kgpui::div(hid + 5).px(dp(8, dpi)).h(dp(20, dpi)).rounded_full().flex_none()
                .bg(kgpui::rgba(tk.badge_bg)).foreground(p.green_ink, dp(10.5, dpi)).font_weight(600),
                theme::tr(zh, "Ready", "已就绪"));
        };
    }
    var uninst_n: i64 = 0;
    for h in kcode_model::HARNESS_COUNT {
        if !wb.env.harnesses[h].available { uninst_n += 1; }
    }
    if uninst_n > 0 {
        let _ = sc.child(scp, kgpui::div(198220).w_full().text_left().foreground(p.faint, dp(11, dpi)).font_weight(600),
            theme::tr(zh, "MORE AGENTS", "更多智能体"));
        let _ = sc.container(scp, kgpui::div(198221).column(0).w_full().flex_none()
            .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "ProvMoreGrp") { pm, pmp =>
            var u_idx: i64 = 0;
            for h in kcode_model::HARNESS_COUNT {
                let hi = h as i32;
                if wb.env.harnesses[h].available { continue; }
                let hid = 198800 + h * 10;
                if u_idx > 0 { render_group_hairline(pm, pmp, hid + 9, p, dpi); }
                let _ = pm.container(pmp, kgpui::div(hid).row(dp(10, dpi)).items_center().w_full().h(dp(44, dpi)).flex_none()
                    .px(dp(14, dpi)), "ProvRow") { pr, prp =>
                    let _ = pr.child(prp, kgpui::div(hid + 1).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi)).flex_none()
                        .bg(kgpui::rgba(tk.badge_bg)).foreground(p.faint, dp(10, dpi)).font_weight(700), harness_avatar_code(hi));
                    let _ = pr.child(prp, kgpui::div(hid + 3).flex_1().text_left().foreground(p.ink, dp(12.5, dpi)).font_weight(500), kcode_model::harness_label(hi));
                    let _ = pr.child(prp, kgpui::div(hid + 4).flex_none().foreground(p.faint, dp(11, dpi)),
                        theme::tr(zh, "Not installed", "未检测到 CLI"));
                };
                u_idx += 1;
            }
        };
    }
    let _ = sc.child(scp, kgpui::div(198222).w_full().text_left().foreground(p.faint, dp(11, dpi)).font_weight(600),
        theme::tr(zh, "ENGINE & DEFAULTS", "引擎选项与默认配置"));
    let _ = sc.container(scp, kgpui::div(198223).column(0).w_full().flex_none()
        .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "ProvOptGrp") { po, pop =>
        render_toggle_row(po, pop, 19910, theme::tr(zh, "Native Subagents", "原生子智能体（Native Subagents）"),
            theme::tr(zh, "Allow harnesses to spawn native subagents during complex tasks.", "允许智能体在复杂任务中拉起原生子智能体协作。"), wb.settings.native_subagents, ACT_SETTING_TOGGLE_BASE + 7, p, dpi);
        render_group_hairline(po, pop, 198224, p, dpi);
        render_toggle_row(po, pop, 19916, theme::tr(zh, "Code Mode", "代码优先模式（Code Mode）"),
            theme::tr(zh, "Prioritize concise patch & verification workflows over long prose.", "优先以精准改码与验证闭环推进任务。"), wb.settings.code_mode, ACT_SETTING_TOGGLE_BASE + 8, p, dpi);
        render_group_hairline(po, pop, 198225, p, dpi);
        render_toggle_row(po, pop, 19922, theme::tr(zh, "KCode MCP Only (strict)", "仅使用 KCode 托管 MCP（严格模式）"),
            theme::tr(zh, "Pass --strict-mcp-config to Claude so only KCode MCP servers load.", "启动 Claude 时传入 --strict-mcp-config，隔离外部 MCP。"), wb.settings.kcode_mcp_only, ACT_SETTING_TOGGLE_BASE + 9, p, dpi);
        render_group_hairline(po, pop, 198226, p, dpi);
        let _ = po.container(pop, kgpui::div(19928).row(dp(6, dpi)).items_center().w_full().h(dp(42, dpi)).flex_none().px(dp(14, dpi)), "DefRow") { dr, drp =>
            let _ = dr.child(drp, kgpui::div(19929).flex_1().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(500), theme::tr(zh, "New chat defaults", "新会话默认"));
            let _ = dr.child(drp, pill_btn(19930, false, ACT_DEF_ACCESS_CYCLE, p, dpi), kcode_model::access_mode_label(wb.settings.default_access_mode, zh));
            let _ = dr.child(drp, pill_btn(19931, false, ACT_DEF_EFFORT_CYCLE, p, dpi), kcode_model::effort_label(wb.settings.default_effort, zh));
            let _ = dr.child(drp, pill_btn(19932, wb.settings.default_k_first, ACT_DEF_KFIRST_TOGGLE, p, dpi), "K-First");
        };
        render_group_hairline(po, pop, 198227, p, dpi);
        // Clean 2-row custom CLI / model override form
        let _ = po.container(pop, kgpui::div(19222).column(dp(6, dpi)).w_full().flex_none().padding(dp(14, dpi), dp(10, dpi)), "CustomCfg") { cc, ccp =>
            let _ = cc.container(ccp, kgpui::div(192221).row(dp(6, dpi)).items_center().w_full().h(dp(28, dpi)), "CustomRow1") { r1, r1p =>
                var exdisp: u8[>..] = [];
                let exhas = format_field_text(wb.custom_exec[..], theme::tr(zh, "Custom CLI path (optional)", "自定义 CLI 路径（可选）"), active_field == FLD_CUSTOM_EXEC, preedit, exdisp);
                let _ = r1.child(r1p, compact_input(19223, FLD_CUSTOM_EXEC, active_field, exhas, 28.0, p, dpi), exdisp[..]);
                var ardisp: u8[>..] = [];
                let arhas = format_field_text(wb.custom_args[..], theme::tr(zh, "Extra args", "附加参数"), active_field == FLD_CUSTOM_ARGS, preedit, ardisp);
                let _ = r1.child(r1p, compact_input(19224, FLD_CUSTOM_ARGS, active_field, arhas, 28.0, p, dpi), ardisp[..]);
            };
            let _ = cc.container(ccp, kgpui::div(192222).row(dp(6, dpi)).items_center().w_full().h(dp(28, dpi)), "CustomRow2") { r2, r2p =>
                var modisp: u8[>..] = [];
                let mohas = format_field_text(wb.model_input[..], theme::tr(zh, "Global model override (e.g. claude-opus-4-6)", "全局模型覆盖（如 claude-opus-4-6）"), active_field == FLD_MODEL, preedit, modisp);
                let _ = r2.child(r2p, compact_input(19225, FLD_MODEL, active_field, mohas, 28.0, p, dpi), modisp[..]);
            };
        };
    };
}

fn render_settings_orchestration(sc: kgpui::Elements&, scp: i64, wb: const kcode_workbench::Workbench&,
                                 active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let sel_role: i32 = if kcode_model::valid_billet(wb.selected_billet) { wb.selected_billet } else { kcode_model::BILLET_O };
    var ready_cnt: i64 = 0;
    var custom_cnt: i64 = 0;
    for ri in kcode_model::BILLET_COUNT {
        let rr = kcode_workbench::resolve_billet_for_wb(wb, ri);
        if rr.harness != kcode_model::HARNESS_AUTO { ready_cnt += 1; }
        if rr.status == kcode_model::BILLET_STATUS_CUSTOM { custom_cnt += 1; }
    }
    let auto_cnt = kcode_model::BILLET_COUNT - custom_cnt;

    let _ = sc.container(scp, kgpui::div(19600).row(dp(8, dpi)).items_start().w_full().flex_none(), "OrchHead") { oh, ohp =>
        let _ = oh.container(ohp, kgpui::div(196000).column(dp(3, dpi)).flex_1(), "OrchTitleCol") { ot, otp =>
            let _ = ot.child(otp, kgpui::div(196001).w_full().text_left().foreground(p.strong, dp(20, dpi)).font_weight(600),
                theme::tr(zh, "Orchestration Topology", "编排拓扑（7 岗位指挥链）"));
            let _ = ot.child(otp, kgpui::div(196003).w_full().text_left().foreground(p.muted, dp(12.5, dpi)),
                theme::tr(zh, "Click any billet node to bind a specific agent harness or model override.", "点击任意节点配置专属代理或模型；所有改动实时生效。"));
        };
        let _ = oh.child(ohp, pill_btn(196002, false, ACT_BILLET_RESET_ALL, p, dpi), theme::tr(zh, "Restore defaults", "全部恢复默认"));
    };

    let _ = sc.container(scp, kgpui::div(196100).column(dp(1, dpi)).w_full().flex_none()
        .padding(dp(12, dpi), dp(7, dpi)).rounded(dp(12, dpi))
        .bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)), "TopoCanvas") { tc, tcp =>
        let _ = tc.container(tcp, kgpui::div(196101).row(dp(8, dpi)).items_center().w_full().h(dp(18, dpi)).mb(dp(3, dpi)).flex_none(), "TopoStatBar") { ts, tsp =>
            let _ = ts.child(tsp, kgpui::div(196102).px(dp(8, dpi)).h(dp(17, dpi)).rounded_full().flex_none()
                .bg(kgpui::rgba(tk.badge_bg))
                .foreground(if ready_cnt == 7 { p.green_ink } else { p.amber_ink }, dp(10, dpi)).font_weight(600),
                str("● ", ready_cnt, "/7 ", theme::tr(zh, "ready", "已就绪")));
            let _ = ts.child(tsp, kgpui::div(196103).flex_1().text_left().foreground(p.muted, dp(10.5, dpi)),
                str(custom_cnt, theme::tr(zh, " custom · ", " 项自定义 · "), auto_cnt, theme::tr(zh, " auto", " 项自动")));
            let _ = ts.child(tsp, kgpui::div(196104).flex_none().foreground(p.faint, dp(10, dpi)),
                theme::tr(zh, "Click node to configure", "点击席位配置代理"));
        };
        // Pyramid Apex: Tier 1 (O) centered at max 300dp
        let _ = tc.container(tcp, kgpui::div(19601).row(0).justify_center().w_full().min_h(dp(58, dpi)).flex_none(), "Tier1") { t1, t1p =>
            let _ = t1.container(t1p, kgpui::div(196019).row(0).w_full().max_w(dp(300, dpi)), "Tier1Slot") { s1, s1p =>
                render_billet_card(s1, s1p, kcode_model::BILLET_O, sel_role, wb, zh, p, dpi);
            };
        };
        render_phase_bus_connector(tc, tcp, 196110, theme::tr(zh, "Tactical Dispatch · Parallel Execution", "战术派单 · 并行突击"), true, p, dpi);
        let _ = tc.container(tcp, kgpui::div(19602).row(dp(10, dpi)).w_full().min_h(dp(58, dpi)).flex_none(), "Tier2") { t2, t2p =>
            render_billet_card(t2, t2p, kcode_model::BILLET_B, sel_role, wb, zh, p, dpi);
            render_billet_card(t2, t2p, kcode_model::BILLET_R, sel_role, wb, zh, p, dpi);
        };
        render_phase_bus_connector(tc, tcp, 196130, theme::tr(zh, "Convergence · Verification & Review", "战果汇合 · 验收复盘"), false, p, dpi);
        let _ = tc.container(tcp, kgpui::div(19603).row(dp(10, dpi)).w_full().min_h(dp(58, dpi)).flex_none(), "Tier3") { t3, t3p =>
            render_billet_card(t3, t3p, kcode_model::BILLET_M, sel_role, wb, zh, p, dpi);
            render_billet_card(t3, t3p, kcode_model::BILLET_S, sel_role, wb, zh, p, dpi);
        };
        render_phase_bus_connector(tc, tcp, 196150, theme::tr(zh, "Escalation Support & Field Documentation", "支援升级与战地归档支路"), false, p, dpi);
        let _ = tc.container(tcp, kgpui::div(19604).row(dp(10, dpi)).w_full().min_h(dp(58, dpi)).flex_none(), "Tier4") { t4, t4p =>
            render_billet_card(t4, t4p, kcode_model::BILLET_I, sel_role, wb, zh, p, dpi);
            render_billet_card(t4, t4p, kcode_model::BILLET_D, sel_role, wb, zh, p, dpi);
        };
    };

    // Quiet permanent Selected Billet config card (fits cleanly inside 740dp viewport)
    let cur_ov = wb.billet_overrides[sel_role];
    let _ = sc.container(scp, kgpui::div(196050).column(dp(5, dpi)).w_full().flex_none()
        .padding(dp(12, dpi), dp(8, dpi)).rounded(dp(12, dpi)).bg(kgpui::rgba(tk.group_bg))
        .outline(kgpui::rgba(tk.pane_border), dp(1, dpi)), "BilletEditModal") { bm, bmp =>
        let _ = bm.container(bmp, kgpui::div(196051).row(dp(8, dpi)).items_start().w_full(), "BmHdr") { bh, bhp =>
            let _ = bh.container(bhp, kgpui::div(1960510).column(dp(2, dpi)).flex_1(), "BmTitleCol") { bt, btp =>
                let _ = bt.child(btp, kgpui::div(196052).w_full().text_left().foreground(p.strong, dp(13.5, dpi)).font_weight(600),
                    str("[", kcode_model::billet_code(sel_role), "] ", kcode_model::billet_name(sel_role, zh)));
                let _ = bt.child(btp, kgpui::div(1960520).w_full().text_left().foreground(p.muted, dp(11.5, dpi)),
                    str(kcode_model::billet_capability_label(sel_role, zh), " · ", kcode_model::billet_flow_label(sel_role, zh), " · ", kcode_model::billet_policy_label(sel_role, zh)));
            };
            let _ = bh.child(bhp, pill_btn(196064, false, ACT_BILLET_MODAL_RESET, p, dpi), theme::tr(zh, "Restore auto", "恢复自动"));
        };
        let _ = bm.container(bmp, kgpui::div(196054).row(dp(5, dpi)).items_center().w_full().h(dp(28, dpi)).overflow_hidden(), "BmHarnesses1") { bh2, bh2p =>
            let _ = bh2.child(bh2p, pill_btn(196055, cur_ov == kcode_model::HARNESS_AUTO, ACT_BILLET_MODAL_HARNESS_BASE, p, dpi).flex_1(),
                theme::tr(zh, "Auto", "自动"));
            for h in 4 {
                let _ = bh2.child(bh2p, pill_btn(196056 + h, cur_ov == (h as i32), ACT_BILLET_MODAL_HARNESS_BASE + 1 + h, p, dpi).flex_1(),
                    kcode_model::harness_label(h as i32));
            }
        };
        let _ = bm.container(bmp, kgpui::div(196065).row(dp(5, dpi)).items_center().w_full().h(dp(28, dpi)).overflow_hidden(), "BmHarnesses2") { bh3, bh3p =>
            for h in 4..kcode_model::HARNESS_COUNT {
                let _ = bh3.child(bh3p, pill_btn(196070 + h, cur_ov == (h as i32), ACT_BILLET_MODAL_HARNESS_BASE + 1 + h, p, dpi).flex_1(),
                    kcode_model::harness_label(h as i32));
            }
        };
        let _ = bm.container(bmp, kgpui::div(196061).row(dp(6, dpi)).items_center().w_full().h(dp(30, dpi)), "BmModel") { bm2, bm2p =>
            var bdisp: u8[>..] = [];
            let bhas = format_field_text(wb.billet_model_input[..], theme::tr(zh, "Optional model ID (e.g. claude-opus-4-6)", "可选岗位专属模型 ID…"), active_field == FLD_BILLET_MODEL, preedit, bdisp);
            let _ = bm2.child(bm2p, compact_input(196062, FLD_BILLET_MODEL, active_field, bhas, 28.0, p, dpi), bdisp[..]);
            let _ = bm2.child(bm2p, soft_cta_btn(196063, ACT_BILLET_MODAL_SAVE, p, dpi), theme::tr(zh, "Save", "保存"));
            let _ = bm2.child(bm2p, pill_btn(196053, true, ACT_BILLET_DISPATCH_BASE + sel_role, p, dpi), theme::tr(zh, "Dispatch →", "立即派发 →"));
        };
    };
}

fn render_settings_skills(sc: kgpui::Elements&, scp: i64, zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = sc.container(scp, kgpui::div(198229).column(dp(3, dpi)).w_full().flex_none(), "SkillHead") { sh, shp =>
        let _ = sh.child(shp, kgpui::div(19606).w_full().text_left().foreground(p.strong, dp(20, dpi)).font_weight(600),
            theme::tr(zh, "Tactical Skills", "战术技能（13 个内置）"));
        let _ = sh.child(shp, kgpui::div(198228).w_full().text_left().foreground(p.muted, dp(12.5, dpi)),
            theme::tr(zh, "Click any skill to insert its trigger token into the active composer.", "点击任意技能即可插入触发词到当前对话输入框。"));
    };
    let _ = sc.container(scp, kgpui::div(198230).column(0).w_full().flex_none()
        .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "SkillGrp") { sg, sgp =>
        for i in kcode_model::SKILL_COUNT {
            let sid = 19780 + i * 4;
            if i > 0 { render_group_hairline(sg, sgp, 198240 + i, p, dpi); }
            let phase = kcode_model::skill_phase(i);
            let ph_lbl = if phase == kcode_model::PHASE_SETUP { theme::tr(zh, "Setup", "规划") }
                else if phase == kcode_model::PHASE_EXECUTE { theme::tr(zh, "Execute", "执行") }
                else { theme::tr(zh, "Review", "评审") };
            let _ = sg.container(sgp, kgpui::div(sid).row(dp(8, dpi)).items_center().w_full().h(dp(40, dpi)).flex_none()
                .px(dp(14, dpi)).hover(kgpui::rgba(tk.row_hover)).on_click(ACT_SKILL_USE_BASE + i), "SkillRow") { sr, srp =>
                let _ = sr.child(srp, kgpui::div(sid + 1).w(dp(88, dpi)).flex_none().text_left().foreground(p.strong, dp(12, dpi)).font_weight(600).font_mono(), kcode_model::skill_name(i));
                let _ = sr.child(srp, kgpui::div(sid + 2).px(dp(6, dpi)).h(dp(18, dpi)).rounded(dp(4, dpi)).flex_none().bg(kgpui::rgba(tk.badge_bg)).foreground(p.muted, dp(10, dpi)), ph_lbl);
                let _ = sr.child(srp, kgpui::div(sid + 3).flex_1().text_left().truncate().foreground(p.muted, dp(12, dpi)), kcode_model::skill_summary(i, zh));
            };
        }
    };
}

fn render_settings_mcp(sc: kgpui::Elements&, scp: i64, wb: const kcode_workbench::Workbench&,
                       active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = sc.container(scp, kgpui::div(198259).column(dp(3, dpi)).w_full().flex_none(), "McpHead") { mh, mhp =>
        let _ = mh.child(mhp, kgpui::div(19634).w_full().text_left().foreground(p.strong, dp(20, dpi)).font_weight(600),
            theme::tr(zh, "MCP Servers", "MCP 服务管理"));
        let _ = mh.child(mhp, kgpui::div(198258).w_full().text_left().foreground(p.muted, dp(12.5, dpi)),
            theme::tr(zh, "Connect external tools and documentation servers over stdio or HTTP.", "通过 Stdio 或 HTTP 为本地编码智能体挂载外部工具与文档服务。"));
    };
    let _ = sc.container(scp, kgpui::div(198260).column(0).w_full().flex_none()
        .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "McpGrp") { mg, mgp =>
        for mi in wb.mcp_servers.len {
            if mi >= 24 { break; }
            let m = wb.mcp_servers[mi];
            let mid = 19710000 + mi * 6;
            if mi > 0 { render_group_hairline(mg, mgp, mid + 500, p, dpi); }
            let _ = mg.container(mgp, kgpui::div(mid).row(dp(10, dpi)).items_center().w_full().h(dp(48, dpi)).flex_none()
                .px(dp(14, dpi)), "McpRow") { mr, mrp =>
                let _ = mr.container(mrp, kgpui::div(mid + 1).column(dp(2, dpi)).flex_1().overflow_hidden(), "McpMeta") { mm, mmp =>
                    let _ = mm.child(mmp, kgpui::div(mid + 2).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(500), m.name[..]);
                    let _ = mm.child(mmp, kgpui::div(mid + 3).w_full().text_left().truncate().foreground(p.muted, dp(10.5, dpi)).font_mono(),
                        str(if m.transport == kcode_model::MCP_STDIO { "stdio · " } else { "http · " }, m.target[..]));
                };
                let _ = mr.container(mrp, kgpui::div(mid + 4).relative().w(dp(36, dpi)).h(dp(20, dpi)).rounded_full().flex_none()
                    .bg(kgpui::rgba(if m.enabled { tk.accent } else { p.line_strong }))
                    .on_click(ACT_MCP_TOGGLE_BASE + mi), "McpSw") { sw, swp =>
                    let kb = kgpui::div(mid + 600).absolute().top(dp(2, dpi)).w(dp(16, dpi)).h(dp(16, dpi)).rounded_full().bg(kgpui::rgba(theme::hex(0xffffff)));
                    let _ = sw.child(swp, if m.enabled { kb.right(dp(2, dpi)) } else { kb.left(dp(2, dpi)) }, "");
                };
                if !m.builtin {
                    let m_armed = wb.confirm_kind == kcode_workbench::CONFIRM_MCP && wb.confirm_idx == mi;
                    let _ = mr.child(mrp, kgpui::div(mid + 5).h(dp(24, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                        .bg(kgpui::rgba(p.danger, if m_armed { 1.0 } else { 0.0 })).hover(kgpui::rgba(tk.row_hover))
                        .foreground(if m_armed { theme::hex(0xffffff) } else { p.danger }, dp(11, dpi)).on_click(ACT_MCP_REMOVE_BASE + mi),
                        if m_armed { theme::tr(zh, "Confirm?", "确认?") } else { "×" });
                }
            };
        }
        render_group_hairline(mg, mgp, 198261, p, dpi);
        let _ = mg.container(mgp, kgpui::div(198262).row(dp(8, dpi)).items_center().w_full().h(dp(42, dpi)).flex_none()
            .px(dp(14, dpi)).hover(kgpui::rgba(tk.row_hover)).on_click(ACT_MCP_ADD_TOGGLE), "McpAddToggleRow") { mat, matp =>
            let _ = mat.child(matp, kgpui::div(198263).flex_1().text_left().foreground(tk.accent, dp(12.5, dpi)).font_weight(500),
                theme::tr(zh, "+ Custom MCP server", "+ 自定义服务器"));
            let _ = mat.child(matp, kgpui::div(198264).flex_none().foreground(p.faint, dp(12, dpi)),
                if wb.mcp_add_open { "▾" } else { "›" });
        };
        if wb.mcp_add_open {
            render_group_hairline(mg, mgp, 198265, p, dpi);
            // Clean 2-row MCP custom server form (preserves IDs 19635..19640)
            let _ = mg.container(mgp, kgpui::div(19635).column(dp(6, dpi)).w_full().flex_none()
                .padding(dp(14, dpi), dp(10, dpi)), "McpAdd") { ma, map =>
                let _ = ma.container(map, kgpui::div(196351).row(dp(6, dpi)).items_center().w_full().h(dp(28, dpi)), "McpAddRow1") { r1, r1p =>
                    let _ = r1.child(r1p, pill_btn(19636, false, ACT_MCP_TRANSPORT_TOGGLE, p, dpi), if wb.mcp_transport_input == kcode_model::MCP_STDIO { "Stdio" } else { "HTTP" });
                    var mndisp: u8[>..] = [];
                    let mnhas = format_field_text(wb.mcp_name_input[..], theme::tr(zh, "Server name", "服务名称"), active_field == FLD_MCP_NAME, preedit, mndisp);
                    let _ = r1.child(r1p, compact_input(19637, FLD_MCP_NAME, active_field, mnhas, 28.0, p, dpi), mndisp[..]);
                };
                let _ = ma.container(map, kgpui::div(196352).row(dp(6, dpi)).items_center().w_full().h(dp(28, dpi)), "McpAddRow2") { r2, r2p =>
                    var mtdisp: u8[>..] = [];
                    let mthas = format_field_text(wb.mcp_target_input[..], theme::tr(zh, "Command or https://…", "命令或 URL"), active_field == FLD_MCP_TARGET, preedit, mtdisp);
                    let _ = r2.child(r2p, compact_input(19638, FLD_MCP_TARGET, active_field, mthas, 28.0, p, dpi), mtdisp[..]);
                    var madisp: u8[>..] = [];
                    let mahas = format_field_text(wb.mcp_args_input[..], theme::tr(zh, "Args (opt)", "参数（可选）"), active_field == FLD_MCP_ARGS, preedit, madisp);
                    let _ = r2.child(r2p, compact_input(19639, FLD_MCP_ARGS, active_field, mahas, 28.0, p, dpi), madisp[..]);
                    let _ = r2.child(r2p, soft_cta_btn(19640, ACT_MCP_ADD, p, dpi), theme::tr(zh, "Add", "添加"));
                };
            };
        }
    };
}

fn render_settings_projects(sc: kgpui::Elements&, scp: i64, wb: const kcode_workbench::Workbench&,
                            active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = sc.container(scp, kgpui::div(198270).row(dp(8, dpi)).items_start().w_full().flex_none(), "ProjHead") { ph, php =>
        let _ = ph.container(php, kgpui::div(198269).column(dp(3, dpi)).flex_1(), "ProjTitleCol") { pt, ptp =>
            let _ = pt.child(ptp, kgpui::div(19641).w_full().text_left().foreground(p.strong, dp(20, dpi)).font_weight(600),
                theme::tr(zh, "Projects", "项目工作区"));
            let _ = pt.child(ptp, kgpui::div(198268).w_full().text_left().foreground(p.muted, dp(12.5, dpi)),
                theme::tr(zh, "Switch active repository roots or add local project folders.", "管理本地代码仓库工作区，快速切换活跃项目根目录。"));
        };
        let _ = ph.child(php, kgpui::div(196440).h(dp(28, dpi)).px(dp(12, dpi)).rounded(dp(8, dpi)).flex_none()
            .bg(kgpui::rgba(tk.cta_bg)).hover(kgpui::rgba(tk.accent))
            .foreground(tk.cta_fg, dp(12, dpi)).font_weight(600)
            .on_click(ACT_WS_PICK_FOLDER), theme::tr(zh, "+ Add project", "+ 添加项目"));
    };
    let _ = sc.container(scp, kgpui::div(19642).row(dp(6, dpi)).items_center().w_full().h(dp(32, dpi)).flex_none(), "ProjAdd") { pa, pap =>
        var pdisp: u8[>..] = [];
        let phas = format_field_text(wb.workspace_input[..], theme::tr(zh, "Or paste project absolute path…", "或粘贴项目绝对路径…"), active_field == FLD_WORKSPACE_PATH, preedit, pdisp);
        let _ = pa.child(pap, compact_input(19643, FLD_WORKSPACE_PATH, active_field, phas, 28.0, p, dpi), pdisp[..]);
        let _ = pa.child(pap, soft_cta_btn(19644, ACT_WS_APPLY, p, dpi), theme::tr(zh, "Open", "打开"));
    };
    let _ = sc.container(scp, kgpui::div(198271).column(0).w_full().flex_none()
        .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "ProjGrp") { pg, pgp =>
        for wi in wb.workspaces.len {
            if wi >= 24 { break; }
            let w = wb.workspaces[wi];
            let wid2 = 19720000 + wi * 6;
            let is_act = wi == wb.active_workspace;
            if wi > 0 { render_group_hairline(pg, pgp, wid2 + 500, p, dpi); }
            let _ = pg.container(pgp, kgpui::div(wid2).row(dp(10, dpi)).items_center().w_full().h(dp(52, dpi)).flex_none()
                .px(dp(14, dpi)), "ProjCard") { pc, pcp =>
                let _ = pc.container(pcp, kgpui::div(wid2 + 600).items_center().justify_center()
                    .w(dp(26, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)).flex_none()
                    .bg(kgpui::rgba(if is_act { tk.accent_soft } else { tk.badge_bg })), "ProjIco") { pi, pip =>
                    wk_icon(pi, pip, 947, if is_act { WK_IC_INK } else { WK_IC_MUTED }, 380 + wi, 13.0, dpi);
                };
                let _ = pc.container(pcp, kgpui::div(wid2 + 1).column(dp(2, dpi)).flex_1().overflow_hidden(), "PMeta") { pm, pmp =>
                    let _ = pm.child(pmp, kgpui::div(wid2 + 2).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(500), w.name[..]);
                    let _ = pm.child(pmp, kgpui::div(wid2 + 3).w_full().text_left().truncate().foreground(p.muted, dp(10.5, dpi)).font_mono(), w.root_path[..]);
                };
                if is_act {
                    let _ = pc.child(pcp, kgpui::div(wid2 + 4).px(dp(8, dpi)).h(dp(22, dpi)).rounded_full().flex_none()
                        .bg(kgpui::rgba(tk.accent_soft)).foreground(tk.accent, dp(10.5, dpi)).font_weight(600),
                        theme::tr(zh, "Active", "使用中"));
                } else {
                    let _ = pc.child(pcp, pill_btn(wid2 + 4, false, ACT_WORKSPACE_SELECT_BASE + wi, p, dpi), theme::tr(zh, "Switch", "切换"));
                }
                if wb.workspaces.len > 1 {
                    let w_armed = wb.confirm_kind == kcode_workbench::CONFIRM_WORKSPACE && wb.confirm_idx == wi;
                    let _ = pc.child(pcp, kgpui::div(wid2 + 5).h(dp(24, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                        .bg(kgpui::rgba(p.danger, if w_armed { 1.0 } else { 0.0 })).hover(kgpui::rgba(tk.row_hover))
                        .foreground(if w_armed { theme::hex(0xffffff) } else { p.danger }, dp(11, dpi)).on_click(ACT_WORKSPACE_REMOVE_BASE + wi),
                        if w_armed { theme::tr(zh, "Confirm?", "确认?") } else { "×" });
                }
            };
        }
    };
}

fn render_settings_archived(sc: kgpui::Elements&, scp: i64, wb: const kcode_workbench::Workbench&,
                            active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    var arch_n: i64 = 0;
    for si in wb.sessions.len {
        if wb.sessions[si].archived { arch_n += 1; }
    }
    let _ = sc.container(scp, kgpui::div(198280).row(dp(8, dpi)).items_start().w_full().flex_none(), "ArchHead") { ah, ahp =>
        let _ = ah.container(ahp, kgpui::div(198279).column(dp(3, dpi)).flex_1(), "ArchTitleCol") { at, atp =>
            let _ = at.child(atp, kgpui::div(19645).w_full().text_left().foreground(p.strong, dp(20, dpi)).font_weight(600),
                theme::tr(zh, "Archived", "已归档会话"));
            let _ = at.child(atp, kgpui::div(198278).w_full().text_left().foreground(p.muted, dp(12.5, dpi)),
                str(arch_n, theme::tr(zh, " archived conversations. Restore anytime or remove permanently.", " 个已归档对话，可随时恢复或永久删除。")));
        };
        if arch_n > 0 {
            let all_armed = wb.confirm_kind == kcode_workbench::CONFIRM_SESSION && wb.confirm_idx == 9999;
            let _ = ah.child(ahp, kgpui::div(198281).h(dp(26, dpi)).px(dp(10, dpi)).rounded(dp(7, dpi)).flex_none()
                .bg(kgpui::rgba(p.danger, if all_armed { 1.0 } else { 0.0 })).hover(kgpui::rgba(tk.row_hover))
                .foreground(if all_armed { theme::hex(0xffffff) } else { p.danger }, dp(12, dpi)).font_weight(500)
                .on_click(ACT_ARCHIVED_CLEAR_ALL),
                if all_armed { theme::tr(zh, "Confirm delete all?", "确认全部删除?") } else { theme::tr(zh, "Delete all", "全部删除") });
        }
    };
    if arch_n > 0 {
        var adisp: u8[>..] = [];
        let ahas = format_field_text(wb.archived_query[..], theme::tr(zh, "Search archived conversations…", "搜索已归档对话…"), active_field == FLD_ARCHIVED_SEARCH, preedit, adisp);
        let _ = sc.child(scp, compact_input(198284, FLD_ARCHIVED_SEARCH, active_field, ahas, 30.0, p, dpi).flex_none(), adisp[..]);
    }
    let aq = trim(wb.archived_query[..]);
    if arch_n == 0 {
        let _ = sc.container(scp, kgpui::div(198282).column(dp(6, dpi)).items_center().justify_center().w_full().h(dp(110, dpi)).flex_none()
            .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)), "ArchEmpty") { ae, aep =>
            let _ = ae.child(aep, kgpui::div(19646).w_full().text_center().foreground(p.faint, dp(12.5, dpi)),
                theme::tr(zh, "No archived threads yet.", "暂无已归档对话。"));
        };
    } else {
        let _ = sc.container(scp, kgpui::div(198283).column(0).w_full().flex_none()
            .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "ArchGrp") { ag, agp =>
            var a_shown: i64 = 0;
            for si in wb.sessions.len {
                let s = wb.sessions[si];
                if !s.archived { continue; }
                if aq.len > 0 && !palette_matches_ci(s.title[..], aq) { continue; }
                let aid = 19730000 + si * 5;
                if a_shown > 0 { render_group_hairline(ag, agp, aid + 4, p, dpi); }
                let _ = ag.container(agp, kgpui::div(aid).row(dp(10, dpi)).items_center().w_full().h(dp(46, dpi)).flex_none()
                    .px(dp(14, dpi)), "ArchRow") { ar, arp =>
                    let _ = ar.child(arp, kgpui::div(aid + 500).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi)).flex_none()
                        .bg(kgpui::rgba(tk.badge_bg)).foreground(p.muted, dp(10, dpi)).font_weight(700), harness_avatar_code(s.harness));
                    let _ = ar.child(arp, kgpui::div(aid + 1).flex_1().text_left().truncate().foreground(p.strong, dp(12.5, dpi)).font_weight(500), s.title[..]);
                    let _ = ar.child(arp, pill_btn(aid + 2, false, ACT_SESSION_ARCHIVE_BASE + si, p, dpi), theme::tr(zh, "Restore", "恢复"));
                    let a_armed = wb.confirm_kind == kcode_workbench::CONFIRM_SESSION && wb.confirm_idx == si;
                    let _ = ar.child(arp, kgpui::div(aid + 3).h(dp(25, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi)).flex_none()
                        .bg(kgpui::rgba(p.danger, if a_armed { 1.0 } else { 0.0 })).hover(kgpui::rgba(tk.row_hover))
                        .foreground(if a_armed { theme::hex(0xffffff) } else { p.danger }, dp(11, dpi)).font_weight(500)
                        .on_click(ACT_SESSION_DELETE_BASE + si),
                        if a_armed { theme::tr(zh, "Confirm?", "确认删除?") } else { theme::tr(zh, "Delete", "删除") });
                };
                a_shown += 1;
            }
            if a_shown == 0 {
                let _ = ag.child(agp, kgpui::div(198285).w_full().h(dp(48, dpi)).text_center()
                    .foreground(p.faint, dp(12, dpi)), theme::tr(zh, "No archived threads match your search.", "没有匹配的已归档对话。"));
            }
        };
    }
}

fn render_settings_github(sc: kgpui::Elements&, scp: i64, wb: const kcode_workbench::Workbench&,
                          zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = sc.container(scp, kgpui::div(198290).column(dp(3, dpi)).w_full().flex_none(), "GhHead") { gh, ghp =>
        let _ = gh.child(ghp, kgpui::div(19647).w_full().text_left().foreground(p.strong, dp(20, dpi)).font_weight(600),
            "GitHub");
        let _ = gh.child(ghp, kgpui::div(198291).w_full().text_left().foreground(p.muted, dp(12.5, dpi)),
            theme::tr(zh, "Pull request integration powered by local GitHub CLI (gh).", "通过本机 GitHub CLI (gh) 集成拉取请求审查与 Diff 预览。"));
    };
    let _ = sc.container(scp, kgpui::div(198292).column(0).w_full().flex_none()
        .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "GhGrp") { gg, ggp =>
        let _ = gg.container(ggp, kgpui::div(198293).row(dp(10, dpi)).items_center().w_full().min_h(dp(50, dpi)).flex_none()
            .px(dp(14, dpi)).py(dp(8, dpi)), "GhStatusRow") { sr, srp =>
            let _ = sr.container(srp, kgpui::div(198294).column(dp(2, dpi)).flex_1(), "GhStatusMeta") { sm, smp =>
                let _ = sm.child(smp, kgpui::div(198295).w_full().text_left().foreground(p.strong, dp(12.5, dpi)).font_weight(500),
                    theme::tr(zh, "GitHub CLI (gh)", "GitHub CLI (gh)"));
                let _ = sm.child(smp, kgpui::div(198296).w_full().text_left().foreground(p.muted, dp(11, dpi)),
                    if wb.gh_pr_err.len > 0 { wb.gh_pr_err[..] } else { theme::tr(zh, "Ready to query pull requests for the active project.", "已就绪，可直接拉取当前项目的 Pull Requests。") });
            };
            let _ = sr.child(srp, pill_btn(198297, false, ACT_PR_PAGE_OPEN, p, dpi),
                theme::tr(zh, "Open PRs →", "打开拉取请求 →"));
        };
        render_group_hairline(gg, ggp, 198298, p, dpi);
        render_toggle_row(gg, ggp, 198300,
            theme::tr(zh, "Open pull requests inside KChat Work", "在应用内打开拉取请求"),
            theme::tr(zh, "View PR lists and inline diffs in the dedicated Pull requests stage.", "优先在工作区专属拉取请求视图中查看与审查 Diff。"),
            wb.github_open_prs_in_app, ACT_GITHUB_OPEN_PRS_TOGGLE, p, dpi);
    };
}

fn render_settings_shortcuts(sc: kgpui::Elements&, scp: i64, zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = sc.container(scp, kgpui::div(198310).column(dp(3, dpi)).w_full().flex_none(), "ScHead") { sh, shp =>
        let _ = sh.child(shp, kgpui::div(19648).w_full().text_left().foreground(p.strong, dp(20, dpi)).font_weight(600),
            theme::tr(zh, "Keyboard shortcuts", "快捷键"));
        let _ = sh.child(shp, kgpui::div(198311).w_full().text_left().foreground(p.muted, dp(12.5, dpi)),
            theme::tr(zh, "Navigate threads, panels, and commands without leaving the keyboard.", "无需离开键盘即可快速切换对话、面板与全局搜索。"));
    };
    let names = [
        theme::tr(zh, "Global search & Command palette", "全局搜索 / 命令面板"),
        theme::tr(zh, "New conversation", "新建对话"),
        theme::tr(zh, "Toggle left sidebar", "展开 / 收起左侧边栏"),
        theme::tr(zh, "Toggle right Inspector", "开关右侧检查器"),
        theme::tr(zh, "Open Work settings", "打开工作区设置"),
        theme::tr(zh, "Find in current conversation", "在当前对话中查找"),
        theme::tr(zh, "Open project folder", "打开项目文件夹"),
        theme::tr(zh, "Stop running agent / close overlay", "停止运行中的智能体 / 关闭浮层"),
    ];
    let keys = ["⌘ K", "⌘ N", "⌘ B", "⌘ J", "⌘ ,", "⌘ F", "⌘ O", "Esc"];
    let _ = sc.container(scp, kgpui::div(198312).column(0).w_full().flex_none()
        .rounded(dp(10, dpi)).bg(kgpui::rgba(tk.group_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi)).overflow_hidden(), "ScGrp") { sg, sgp =>
        for i in 8 {
            let rid = 198320 + i * 3;
            if i > 0 { render_group_hairline(sg, sgp, rid + 2, p, dpi); }
            let _ = sg.container(sgp, kgpui::div(rid).row(dp(10, dpi)).items_center().w_full().h(dp(42, dpi)).flex_none()
                .px(dp(14, dpi)), "ScRow") { r, rp2 =>
                let _ = r.child(rp2, kgpui::div(rid + 1).flex_1().text_left().foreground(p.strong, dp(12.5, dpi)), names[i]);
                let _ = r.child(rp2, kgpui::div(rid + 100).px(dp(7, dpi)).h(dp(22, dpi)).rounded(dp(5, dpi)).flex_none()
                    .bg(kgpui::rgba(tk.badge_bg)).outline(kgpui::rgba(tk.pane_border), dp(1, dpi))
                    .foreground(p.muted, dp(11, dpi)).font_mono(), keys[i]);
            };
        }
    };
}

fn render_settings_view(main: kgpui::Elements&, mp: i64, wb: const kcode_workbench::Workbench&,
                        active_field: i32, preedit: const u8[:], zh: bool, p: const theme::Palette&, dpi: f32) {
    // Settings nav now takes over the primary left rail (19001); main stage renders ONLY the clean centered 640dp page
    let scroll_id = SCROLL_ORCHESTRATION + wb.settings_tab;
    let _ = main.container(mp, kgpui::div(scroll_id).column(0).items_center().flex_1().w_full().h_full()
        .padding(dp(24, dpi), dp(10, dpi)).track_scroll().overflow_hidden(), "SetPage") { so, sop =>
        let _ = so.container(sop, kgpui::div(19615).column(dp(8, dpi)).w_full().max_w(dp(640, dpi)), "SetCol") { sc, scp =>
            if wb.sidebar_collapsed {
                let _ = sc.container(scp, kgpui::div(19607).row(dp(6, dpi)).items_center().w_full().h(dp(28, dpi)).flex_none(), "SetCollapsedBack") { cb, cbp =>
                    wk_icon_chip(cb, cbp, 19608, false, ACT_SETTINGS_TOGGLE, 923, 147, theme::tr(zh, "Back to chat", "返回对话"), p, dpi);
                };
            }
            if wb.settings_tab == kcode_model::SET_TAB_GENERAL {
                render_settings_general(sc, scp, wb, active_field, preedit, zh, p, dpi);
            } else if wb.settings_tab == kcode_model::SET_TAB_PROVIDERS {
                render_settings_providers(sc, scp, wb, active_field, preedit, zh, p, dpi);
            } else if wb.settings_tab == kcode_model::SET_TAB_ORCHESTRATION {
                render_settings_orchestration(sc, scp, wb, active_field, preedit, zh, p, dpi);
            } else if wb.settings_tab == kcode_model::SET_TAB_SKILLS {
                render_settings_skills(sc, scp, zh, p, dpi);
            } else if wb.settings_tab == kcode_model::SET_TAB_MCP {
                render_settings_mcp(sc, scp, wb, active_field, preedit, zh, p, dpi);
            } else if wb.settings_tab == kcode_model::SET_TAB_PROJECTS {
                render_settings_projects(sc, scp, wb, active_field, preedit, zh, p, dpi);
            } else if wb.settings_tab == kcode_model::SET_TAB_GITHUB {
                render_settings_github(sc, scp, wb, zh, p, dpi);
            } else if wb.settings_tab == kcode_model::SET_TAB_SHORTCUTS {
                render_settings_shortcuts(sc, scp, zh, p, dpi);
            } else {
                render_settings_archived(sc, scp, wb, active_field, preedit, zh, p, dpi);
            }
        };
    };
}

// ---------------------------------------------------------------------------
// Root Entrypoint for KChat's Work Page (`NAV_KCODE`): Flush WeChat Desktop Split
// ---------------------------------------------------------------------------

fn render_context_menu(root: kgpui::Elements&, rp: i64, wb: const kcode_workbench::Workbench&,
                       zh: bool, p: const theme::Palette&, dpi: f32) {
    if wb.open_popover != kcode_workbench::POP_CONTEXT_MENU { return; }
    var mx = wb.context_menu_x - 56.0;
    if mx < 8.0 { mx = 8.0; }
    var my = wb.context_menu_y;
    if my < 8.0 { my = 8.0; }
    let _ = root.container(rp, kgpui::div(190290).absolute().left(dp(mx, dpi)).top(dp(my, dpi))
        .column(dp(2, dpi)).w(dp(168, dpi)).padding(dp(5, dpi), dp(5, dpi)).rounded(dp(9, dpi))
        .bg(kgpui::rgba(p.sidebar)).outline(kgpui::rgba(p.line_strong), dp(1, dpi)), "WorkContextMenu") { cm, cmp =>
        if wb.context_menu_kind == 1 && wb.context_menu_idx >= 0 && wb.context_menu_idx < wb.sessions.len {
            let ti = wb.context_menu_idx;
            let ts = wb.sessions[ti];
            let _ = cm.child(cmp, kgpui::div(190291).w_full().h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(6, dpi))
                .text_left().hover(kgpui::rgba(p.hover)).foreground(p.ink, dp(12, dpi))
                .on_click(ACT_CTX_RENAME), theme::tr(zh, "Rename", "重命名"));
            let _ = cm.child(cmp, kgpui::div(190292).w_full().h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(6, dpi))
                .text_left().hover(kgpui::rgba(p.hover)).foreground(p.ink, dp(12, dpi))
                .on_click(ACT_SESSION_PIN_BASE + ti),
                if ts.pinned { theme::tr(zh, "Unpin", "取消置顶") } else { theme::tr(zh, "Pin to top", "置顶对话") });
            let _ = cm.child(cmp, kgpui::div(190293).w_full().h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(6, dpi))
                .text_left().hover(kgpui::rgba(p.hover)).foreground(p.ink, dp(12, dpi))
                .on_click(ACT_CTX_FORK), theme::tr(zh, "Fork thread", "分支对话"));
            let _ = cm.child(cmp, kgpui::div(190294).w_full().h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(6, dpi))
                .text_left().hover(kgpui::rgba(p.hover)).foreground(p.ink, dp(12, dpi))
                .on_click(ACT_CTX_SPLIT), theme::tr(zh, "Open in split", "分屏打开"));
            let _ = cm.child(cmp, kgpui::div(190295).w_full().h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(6, dpi))
                .text_left().hover(kgpui::rgba(p.hover)).foreground(p.ink, dp(12, dpi))
                .on_click(ACT_SESSION_ARCHIVE_BASE + ti),
                if ts.archived { theme::tr(zh, "Restore", "恢复对话") } else { theme::tr(zh, "Archive", "归档") });
            let _ = cm.child(cmp, kgpui::div(190296).w_full().h(dp(1, dpi)).my(dp(2, dpi)).bg(kgpui::rgba(p.line)), "");
            let del_armed = wb.confirm_kind == kcode_workbench::CONFIRM_SESSION && wb.confirm_idx == ti;
            let _ = cm.child(cmp, kgpui::div(190297).w_full().h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(6, dpi))
                .text_left().bg(kgpui::rgba(p.danger, if del_armed { 1.0 } else { 0.0 }))
                .hover(kgpui::rgba(if del_armed { p.danger } else { p.hover }))
                .foreground(if del_armed { p.on_primary } else { p.danger }, dp(12, dpi)).font_weight(if del_armed { 600 } else { 500 })
                .on_click(ACT_SESSION_DELETE_BASE + ti),
                if del_armed { theme::tr(zh, "Confirm delete?", "确认删除?") } else { theme::tr(zh, "Delete", "删除对话") });
        } else if wb.context_menu_kind == 2 && wb.context_menu_idx >= 0 && wb.context_menu_idx < wb.items.len {
            let mi = wb.context_menu_idx;
            if mi < 500 {
                let _ = cm.child(cmp, kgpui::div(190291).w_full().h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(6, dpi))
                    .text_left().hover(kgpui::rgba(p.hover)).foreground(p.ink, dp(12, dpi))
                    .on_click(ACT_COPY_ITEM_BASE + mi), theme::tr(zh, "Copy message", "复制消息"));
            }
            let _ = cm.child(cmp, kgpui::div(190293).w_full().h(dp(26, dpi)).px(dp(9, dpi)).rounded(dp(6, dpi))
                .text_left().hover(kgpui::rgba(p.hover)).foreground(p.ink, dp(12, dpi))
                .on_click(ACT_CHAT_FORK), theme::tr(zh, "Fork thread", "分支对话"));
        }
    };
}

fn render_work_top_chrome(root: kgpui::Elements&, rp: i64, wb: const kcode_workbench::Workbench&,
                          sb_hidden: bool, zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let can_bk = kcode_model::can_nav_back(wb.nav_cursor, wb.nav_history.len as i32);
    let can_fw = kcode_model::can_nav_forward(wb.nav_cursor, wb.nav_history.len as i32);
    let _ = root.container(rp, kgpui::div(190050).row(dp(4, dpi)).items_center().w_full().h(dp(36, dpi)).flex_none()
        .px(dp(8, dpi)).bg(kgpui::rgba(tk.frame_bg)), "WorkTopChrome") { tc, tcp =>
        // Left navigation cluster: Sidebar toggle, Back/Forward, View options
        wk_icon_only(tc, tcp, if sb_hidden { 19203 } else { 19016 }, false, ACT_SIDEBAR_COLLAPSE, 941,
            if sb_hidden { WK_IC_INK } else { WK_IC_MUTED }, 102, 26.0, 14.0,
            if sb_hidden { theme::tr(zh, "Expand sidebar (⌘B)", "展开侧栏 (⌘B)") } else { theme::tr(zh, "Collapse sidebar (⌘B)", "收起侧栏 (⌘B)") }, p, dpi);
        let _ = tc.child(tcp, kgpui::div(190052).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi)).flex_none()
            .hover(kgpui::rgba(tk.row_hover))
            .foreground(if can_bk { p.ink } else { p.faint }, dp(14, dpi))
            .on_click(ACT_NAV_BACK), "‹");
        let _ = tc.child(tcp, kgpui::div(190053).w(dp(24, dpi)).h(dp(24, dpi)).rounded(dp(6, dpi)).flex_none()
            .hover(kgpui::rgba(tk.row_hover))
            .foreground(if can_fw { p.ink } else { p.faint }, dp(14, dpi))
            .on_click(ACT_NAV_FORWARD), "›");
        wk_icon_only(tc, tcp, 190155, false, ACT_POP_SIDEBAR_OPTS, 966,
            if wb.open_popover == kcode_workbench::POP_SIDEBAR_OPTS { WK_IC_INK } else { WK_IC_MUTED }, 109, 26.0, 13.5,
            theme::tr(zh, "Sidebar view options", "侧栏显示选项"), p, dpi);

        // Opened session tab pills (bounded width so remaining top bar stays macOS-draggable)
        if wb.open_session_tabs.len > 0 {
            let _ = tc.container(tcp, kgpui::div(190060).row(dp(4, dpi)).items_center().h(dp(28, dpi)).flex_none()
                .ml(dp(4, dpi)).overflow_hidden(), "WorkSessionTabs") { st, stp =>
                for ti in wb.open_session_tabs.len {
                    if ti >= kcode_model::MAX_OPEN_SESSION_TABS { break; }
                    let tab_sid = wb.open_session_tabs[ti].sid;
                    var sidx: i64 = -1;
                    for si in wb.sessions.len {
                        if wb.sessions[si].id[..] == tab_sid[..] { sidx = si; break; }
                    }
                    if sidx < 0 || sidx >= wb.sessions.len { continue; }
                    let active = !wb.settings_open && !wb.pr_page_open && sidx == wb.active_session;
                    let tid = 190061 + ti * 3;
                    let t0 = kgpui::div(tid).row(dp(6, dpi)).items_center().h(dp(26, dpi)).max_w(dp(168, dpi))
                        .px(dp(9, dpi)).rounded(dp(7, dpi)).flex_none()
                        .bg(kgpui::rgba(if active { tk.pane_bg } else { tk.frame_bg }, if active { 1.0 } else { 0.0 }))
                        .hover(kgpui::rgba(if active { tk.pane_bg } else { tk.row_hover }))
                        .on_click(ACT_OPEN_TAB_SELECT_BASE + ti);
                    let t1 = if active { t0.outline(kgpui::rgba(tk.pane_border), dp(1, dpi)) } else { t0 };
                    let _ = st.container(stp, t1, "WorkTab") { tb, tbp =>
                        let _ = tb.child(tbp, kgpui::div(tid + 1).max_w(dp(126, dpi)).text_left().truncate()
                            .foreground(if active { p.strong } else { p.muted }, dp(12, dpi))
                            .font_weight(if active { 500 } else { 400 }), wb.sessions[sidx].title[..]);
                        if wb.open_session_tabs.len > 1 {
                            let _ = tb.child(tbp, kgpui::div(tid + 2).w(dp(15, dpi)).h(dp(15, dpi)).rounded(dp(4, dpi)).flex_none()
                                .hover(kgpui::rgba(tk.badge_bg)).foreground(p.faint, dp(11, dpi))
                                .on_click(ACT_OPEN_TAB_CLOSE_BASE + ti), "×");
                        }
                    };
                }
            };
        }

        // Center draggable window space
        let _ = tc.child(tcp, kgpui::div(190059).flex_1().h_full(), "");

        // Right Inspector controls: Full-stage expand & Drawer toggle
        let _ = tc.child(tcp, kgpui::div(190985).w(dp(26, dpi)).h(dp(26, dpi)).rounded(dp(6, dpi)).flex_none()
            .bg(kgpui::rgba(if wb.inspector_open && wb.inspector_expanded { tk.row_active } else { tk.frame_bg }, if wb.inspector_open && wb.inspector_expanded { 1.0 } else { 0.0 }))
            .hover(kgpui::rgba(tk.row_hover))
            .foreground(if wb.inspector_open && wb.inspector_expanded { p.strong } else { p.ink }, dp(15, dpi)).font_weight(600)
            .on_click(ACT_INSPECTOR_EXPAND), if wb.inspector_open && wb.inspector_expanded { "⤡" } else { "⤢" });
        wk_icon_only(tc, tcp, 19215, false, ACT_DRAWER_TOGGLE, 942,
            if wb.inspector_open { WK_IC_INK } else { WK_IC_MUTED }, 115, 26.0, 14.0,
            theme::tr(zh, "Toggle Inspector (⌘J)", "开关检查器 (⌘J)"), p, dpi);
    };
}

fn render(ac: kgpui::Elements&, acp: i64, wb: const kcode_workbench::Workbench&,
          active_field: i32, preedit: const u8[:], sidebar_w: f32, split_hot: bool,
          zh: bool, p: const theme::Palette&, dpi: f32) {
    let tk = work_tokens(p);
    let _ = ac.container(acp, kgpui::div(19000).relative().column(0).flex_1().w_full().h_full()
        .bg(kgpui::rgba(tk.frame_bg)), "KCodeWorkbench") { root, rp =>
        let auto_hide_sb = wb.split_chat_open && wb.inspector_open && !wb.settings_open && !wb.pr_page_open;
        let sb_hidden = wb.sidebar_collapsed || auto_hide_sb;
        render_work_top_chrome(root, rp, wb, sb_hidden, zh, p, dpi);

        let _ = root.container(rp, kgpui::div(190001).row(dp(6, dpi)).flex_1().w_full()
            .px(dp(6, dpi)).pb(dp(6, dpi)).overflow_hidden(), "WorkBodyRow") { body, bp =>
            if !sb_hidden {
                render_left_rail(body, bp, wb, active_field, preedit, sidebar_w, split_hot, zh, p, dpi);
            }
            if !(wb.inspector_open && wb.inspector_expanded) {
                let _ = body.container(bp, kgpui::div(19099).relative().column(0).flex_1().h_full().overflow_hidden()
                    .rounded(dp(12, dpi)).bg(kgpui::rgba(tk.pane_bg))
                    .outline(kgpui::rgba(tk.pane_border), dp(1, dpi)), "KCodeStage") { main, mp =>
                    if wb.settings_open {
                        render_settings_view(main, mp, wb, active_field, preedit, zh, p, dpi);
                    } else if wb.pr_page_open {
                        render_pr_page(main, mp, wb, zh, p, dpi);
                    } else {
                        render_chat_stage(main, mp, wb, active_field, preedit, zh, p, dpi);
                    }
                };
            }
            if wb.inspector_open {
                render_inspector_drawer(body, bp, wb, active_field, preedit, zh, p, dpi);
            }
        };
        render_sidebar_opts_popover(root, rp, wb, zh, p, dpi);
        render_context_menu(root, rp, wb, zh, p, dpi);
        render_command_palette(root, rp, wb, active_field, preedit, zh, p, dpi);
        if wb.tooltip_id > 0 && wb.open_popover == kcode_workbench::POP_NONE && !wb.cmd_palette_open {
            let tip = tooltip_for_id(wb.tooltip_id, zh);
            if tip.len > 0 {
                var tx = wb.tooltip_x - 56.0;
                if tx < 8.0 { tx = 8.0; }
                var ty = wb.tooltip_y + 10.0;
                if ty < 8.0 { ty = 8.0; }
                let _ = root.child(rp, kgpui::div(190299).absolute().left(dp(tx, dpi)).top(dp(ty, dpi))
                    .h(dp(22, dpi)).px(dp(8, dpi)).rounded(dp(6, dpi))
                    .bg(kgpui::rgba(if p.dark { theme::hex(0x2a2b32) } else { theme::hex(0x1f2329) }))
                    .outline(kgpui::rgba(tk.pane_border), dp(1, dpi))
                    .foreground(theme::hex(0xf5f6f8), dp(11, dpi)), tip);
            }
        }
    };
}
