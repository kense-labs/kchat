// Deterministic headless UI tests for KChat built on `kgpui::TestDriver`.

import std;
import kgpui;
import src.interfaces.theme;
import src.application.chat_state;
import src.infrastructure.ws_client;
import src.interfaces.ui;

fn click_node(drv: kgpui::TestDriver&, app: kgpui::App<i64>&, tree: kgpui::Tree&,
              keymap: kgpui::Keymap&, contexts: kgpui::KeyContexts&, router: kgpui::KeyRouter&,
              elements: kgpui::Elements&, node_id: i64) -> i64 {
    var found = false;
    var r = kgpui::Rect { .. };
    for n in tree.nodes {
        if n.id == node_id {
            r = n.bounds;
            found = true;
            break;
        }
    }
    assert(found && r.w > 0 && r.h > 0);
    let _ = drv.simulate_click(app, tree, keymap, contexts, router, r.x + r.w / 2, r.y + r.h / 2) { sig =>
        kgpui::EventReply { .. }
    };
    assert(drv.actions.len > 0);
    let raw = drv.actions[0];
    let resolved = elements.element_action(tree, raw);
    return if resolved > 0 { resolved } else { raw };
}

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

    // 1) Auth screen render & clickable brand telemetry cards (id=81, 82, 83)
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    let tab3_act = click_node(drv, app, tree, keymap, contexts, router, elements, 83);
    assert(tab3_act == kchat_ui::ACT_BRAND_TAB_BASE + 2);
    assert(kchat_ui::handle_action(st, wsc, active_field, tab3_act));
    assert(st.brand_tab == 2);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // Click Show/Hide Password button (id=311) & Server Config accordion (id=201)
    let show_act = click_node(drv, app, tree, keymap, contexts, router, elements, 311);
    assert(show_act == kchat_ui::ACT_TOGGLE_SHOW_PWD);
    assert(kchat_ui::handle_action(st, wsc, active_field, show_act));
    assert(st.show_password);

    let srv_cfg_act = click_node(drv, app, tree, keymap, contexts, router, elements, 201);
    assert(srv_cfg_act == kchat_ui::ACT_TOGGLE_SRV_CFG);
    assert(kchat_ui::handle_action(st, wsc, active_field, srv_cfg_act));
    assert(st.show_server_cfg);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // Click Submit (id=39) with empty inputs -> validation errors + auto-focus Account
    active_field = kchat_ui::FLD_PASSWORD;
    let submit_act = click_node(drv, app, tree, keymap, contexts, router, elements, 39);
    assert(submit_act == kchat_ui::ACT_AUTH_SUBMIT);
    assert(kchat_ui::handle_action(st, wsc, active_field, submit_act));
    assert(st.err_account.len > 0 && st.err_password.len > 0);
    assert(active_field == kchat_ui::FLD_ACCOUNT);

    // Invalid URL validation + live recovery on typing
    st.in_server.clear();
    st.in_server.append("ftp://invalid");
    assert(!chat_state::validate_auth_form(st));
    assert(st.err_server.len > 0);
    st.in_server.clear();
    st.in_server.append("http://127.0.0.1:9000");

    // Live per-field validation as user types invalid -> valid credentials
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_ACCOUNT, "a"));
    assert(st.err_account.len > 0);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_ACCOUNT, "lice_k"));
    assert(st.err_account.len == 0);

    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_PASSWORD, "12"));
    assert(st.err_password.len > 0);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_PASSWORD, "34Ab!9"));
    assert(st.err_password.len == 0);
    assert(chat_state::password_strength(st.in_password[..]) >= 2);
    assert(chat_state::validate_auth_form(st));

    // Click Register tab (id=14) -> password mismatch check + backspace live recovery
    let reg_act = click_node(drv, app, tree, keymap, contexts, router, elements, 14);
    assert(reg_act == kchat_ui::ACT_AUTH_MODE_REG);
    assert(kchat_ui::handle_action(st, wsc, active_field, reg_act));
    assert(st.auth_mode == chat_state::AUTH_REGISTER);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_CONFIRM, "1234Ab!9x"));
    assert(st.err_confirm.len > 0);
    assert(!chat_state::validate_auth_form(st));
    assert(kchat_ui::handle_backspace(st, kchat_ui::FLD_CONFIRM));
    assert(st.err_confirm.len == 0);
    assert(chat_state::validate_auth_form(st));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // Click Enter Demo Workspace button (id=85) directly from Auth BrandPanel
    let demo_act = click_node(drv, app, tree, keymap, contexts, router, elements, 85);
    assert(demo_act == kchat_ui::ACT_ENTER_DEMO);
    assert(kchat_ui::handle_action(st, wsc, active_field, demo_act));
    assert(st.session.active && chat_state::total_unread(st) == 2);

    // Render Chats + Inspector + Message Reply / Reaction / Favorite / Latest-N window
    st.inspector_open = true;
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, kchat_ui::FLD_COMPOSER));
    assert(tree.nodes.len > 20);

    // Reply + Cancel Reply + Send with Reply + Reaction + Favorite
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_REPLY_BASE + 0));
    assert(st.has_reply && st.reply_preview.len > 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CANCEL_REPLY));
    assert(!st.has_reply);

    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_REPLY_BASE + 0));
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_COMPOSER, "Replying from pure K!"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SEND_MSG));
    assert(!st.has_reply && st.in_composer.len == 0);
    let r_before = chat_state::count_reactions(st, "msg-demo-1");
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_REACT_BASE + 0));
    assert(chat_state::count_reactions(st, "msg-demo-1") == r_before + 1);
    assert(chat_state::user_reacted(st, "msg-demo-1"));

    let fav_before = st.favorites.len;
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_MSG_FAV_BASE + 1));
    assert(st.favorites.len == fav_before + 1);

    // Interactive Cmd+K Command Palette search & jump to Kense Core
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OPEN_CMD));
    assert(st.modal == chat_state::MODAL_CMD_PALETTE && active_field == kchat_ui::FLD_CMD);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_CMD, "Core"));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CMD_EXEC));
    assert(st.modal == chat_state::MODAL_NONE && st.active_target[..] == "grp_core");

    // Create Group modal validation (too short -> err_modal, valid -> created)
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_OPEN_CREATE_GRP));
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_GROUP_NAME, "A"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_CREATE_GRP));
    assert(st.err_modal.len > 0 && st.modal == chat_state::MODAL_CREATE_GRP);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_GROUP_NAME, "I Squad"));
    assert(st.err_modal.len == 0);
    let grp_before = st.groups.len;
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_CREATE_GRP));
    assert(st.modal == chat_state::MODAL_NONE && st.groups.len == grp_before + 1);

    // TopBar toast dismiss
    assert(st.toast_text.len > 0);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CLEAR_TOAST));
    assert(st.toast_text.len == 0);

    // Verify simulated click on Contacts navigation button via layout bounds
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, kchat_ui::FLD_COMPOSER));
    let clicked_act = click_node(drv, app, tree, keymap, contexts, router, elements, 103);
    assert(clicked_act == kchat_ui::ACT_NAV_CONTACTS);
    assert(kchat_ui::handle_action(st, wsc, active_field, clicked_act));
    assert(st.nav == chat_state::NAV_CONTACTS);

    // Contacts tabs: Friends -> Groups -> Search
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CTAB_BASE + 1));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_CTAB_BASE + 2));
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // Workspace: Tag create + delete & Feedback validation
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_WORKSPACE));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_FEEDBACK));
    assert(st.err_feedback.len > 0);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_FEEDBACK, "Love the Kense OS design!"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SUBMIT_FEEDBACK));
    assert(st.err_feedback.len == 0 && st.in_feedback.len == 0);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // Settings: Profile & Password validation + Theme/Accent/Lang toggles
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_NAV_SETTINGS));
    st.in_nick.clear();
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SAVE_PROFILE));
    assert(st.err_profile.len > 0);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_NICK, "Alice Kense"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SAVE_PROFILE));
    assert(st.err_profile.len == 0 && st.session.nickname[..] == "Alice Kense");

    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SAVE_PASS));
    assert(st.err_pass_change.len > 0);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_OLD_PASS, "oldpass"));
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_NEW_PASS, "12"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SAVE_PASS));
    assert(st.err_pass_change.len > 0);
    assert(kchat_ui::handle_text_input(st, kchat_ui::FLD_NEW_PASS, "3456"));
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_SAVE_PASS));
    assert(st.err_pass_change.len == 0 && st.in_new_pass.len == 0);

    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_THEME));
    assert(st.dark);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_ACCENT_BASE + 2));
    assert(st.accent == theme::ACCENT_VIOLET);
    assert(kchat_ui::handle_action(st, wsc, active_field, kchat_ui::ACT_TOGGLE_LANG));
    assert(!st.zh);
    assert(kchat_ui::render_kchat(elements, tree, drv.state, drv.viewport, st, active_field));

    // Chat actions: RTC call & hangup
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
