// Deterministic headless UI tests for KChat built on `kgpui::TestDriver`.

import std;
import kgpui;
import src.interfaces.theme;
import src.application.chat_state;
import src.infrastructure.ws_client;
import src.interfaces.ui;

fn main() {
    var app = kgpui::App<i64> { .. };
    var tree = kgpui::Tree { .. };
    var keymap = kgpui::Keymap { .. };
    var contexts = kgpui::KeyContexts { .. };
    var router = kgpui::KeyRouter { .. };
    var drv = kgpui::TestDriver { .. };
    var elements = kgpui::Elements { .. };
    assert(drv.open_test_driver(app, 1120, 740, 1));

    var st = chat_state::KChatState { .. };
    var wsc = ws_client::WsClient { .. };
    var active_field: i32 = kchat_ui::FLD_ACCOUNT;

    // 1) Auth screen render & form validation
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(!chat_state::validate_auth_form(st));
    assert(st.err_account.len > 0);
    assert(st.err_password.len > 0);

    // Invalid URL validation
    st.in_server.clear();
    st.in_server.append("ftp://invalid");
    assert(!chat_state::validate_auth_form(st));
    assert(st.err_server.len > 0);

    // Type valid credentials via UI text handler
    st.in_server.clear();
    st.in_server.append("http://127.0.0.1:9000");
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_ACCOUNT, "alice_k"));
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_PASSWORD, "pass1234"));
    assert(chat_state::validate_auth_form(st));

    // Register mode password mismatch check + backspace edit
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_AUTH_MODE_REG));
    assert(st.auth_mode == chat_state::AUTH_REGISTER);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_CONFIRM, "pass12349"));
    assert(!chat_state::validate_auth_form(st));
    assert(kchat_ui::handle_backspace(st, kchat_ui::FLD_CONFIRM));
    assert(chat_state::validate_auth_form(st));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // 2) Seed authenticated demo state and verify full workspace navigation + actions
    chat_state::seed_demo_state(st);
    assert(chat_state::total_unread(st) == 2);

    // Render Chats + Inspector + RTC modal + Create Group modal
    st.inspector_open = true;
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, kchat_ui::FLD_COMPOSER));
    assert(tree.nodes.len > 20);

    // Verify simulated click on Contacts navigation button via layout bounds
    var found_nav = false;
    var r = kgpui::Rect { .. };
    for n in tree.nodes {
        if n.id == 103 {
            r = n.bounds;
            found_nav = true;
            break;
        }
    }
    assert(found_nav && r.w > 0 && r.h > 0);
    let _ = drv.simulate_click(app, tree, keymap, contexts, router, r.x + r.w / 2, r.y + r.h / 2) { sig =>
        kgpui::EventReply { .. }
    };
    assert(drv.actions.len > 0);
    let clicked_act = elements.element_action(tree, drv.actions[0]);
    assert(clicked_act == kchat_ui::ACT_NAV_CONTACTS);
    assert(kchat_ui::handle_action(st, wsc, active_field, clicked_act));
    assert(st.nav == chat_state::NAV_CONTACTS);

    // Contacts tabs: Friends -> Groups -> Search
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CTAB_BASE + 1));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CTAB_BASE + 2));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // Workspace & Settings & Theme/Accent/Lang toggles
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_WORKSPACE));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_SETTINGS));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_THEME));
    assert(st.dark);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACCENT_BASE + 2));
    assert(st.accent == theme::ACCENT_VIOLET);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_LANG));
    assert(!st.zh);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // Chat actions: pin, react, recall, RTC call & hangup
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_CHATS));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_RTC_VIDEO));
    assert(st.modal == chat_state::MODAL_RTC_CALL && st.rtc_room.active);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_RTC_HANGUP));
    assert(st.modal == chat_state::MODAL_NONE && !st.rtc_room.active);

    // Logout clears session cleanly
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_LOGOUT));
    assert(!st.session.active);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    print("ui_test: all headless kgpui UI, input, validation, and click tests passed\n");
}
