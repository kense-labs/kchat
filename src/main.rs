//! KChat — Native GPUI desktop IM client built with KUI for pure-K `im-server`.

mod api;
mod model;
mod pb;
mod theme;
mod ui;
mod ws;

use kui::foundation::init;
use kui::primitives::control::UiLanguage;

#[cfg(feature = "native")]
fn run_native() {
    use gpui::prelude::*;
    use gpui::{App, Bounds, TitlebarOptions, WindowBounds, WindowOptions, px, size};

    gpui_platform::application().run(|cx: &mut App| {
        init(cx);
        cx.set_global(UiLanguage::Chinese);
        let bounds = Bounds::centered(None, size(px(1240.), px(800.)), cx);
        cx.open_window(
            WindowOptions {
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                titlebar: Some(TitlebarOptions {
                    title: Some("KChat".into()),
                    appears_transparent: false,
                    traffic_light_position: None,
                }),
                ..Default::default()
            },
            |w, cx| cx.new(|cx| ui::KChatApp::new(w, cx)),
        )
        .expect("open KChat desktop window");
        cx.activate(true);
    });
}

#[cfg(not(feature = "native"))]
fn run_smoke() {
    use gpui::TestAppContext;

    let mut cx = TestAppContext::single();
    cx.update(|cx| {
        init(cx);
        cx.set_global(UiLanguage::Chinese);
    });
    let (_, _w) = cx.add_window_view(ui::KChatApp::new);
    println!("kchat headless smoke ok");
}

fn main() {
    #[cfg(feature = "native")]
    {
        if std::env::args().any(|a| a == "--smoke") {
            println!("kchat native binary ready");
            return;
        }
        run_native();
    }
    #[cfg(not(feature = "native"))]
    {
        run_smoke();
    }
}

#[cfg(all(test, feature = "test-support"))]
mod tests {
    use super::*;
    use gpui::TestAppContext;

    #[test]
    fn kchat_renders_auth_and_all_workspace_sections() {
        let mut cx = TestAppContext::single();
        cx.update(|cx| {
            init(cx);
            cx.set_global(UiLanguage::Chinese);
        });
        let (view, win) = cx.add_window_view(ui::KChatApp::new);
        win.update(|w, cx| {
            view.update(cx, |app, cx| {
                app.set_auth_mode_for_test(model::AuthMode::Register);
                cx.notify();
            });
            w.refresh();
        });
        win.run_until_parked();

        win.update(|w, cx| {
            view.update(cx, |app, cx| {
                app.seed_demo_state_for_test(w, cx);
                cx.notify();
            });
            w.refresh();
        });
        win.run_until_parked();

        for tab in [
            model::NavSection::Chats,
            model::NavSection::Contacts,
            model::NavSection::Workspace,
            model::NavSection::Settings,
        ] {
            win.update(|w, cx| {
                view.update(cx, |app, cx| {
                    app.nav = tab;
                    cx.notify();
                });
                w.refresh();
            });
            win.run_until_parked();
        }

        // Test KUI theme + all 6 accents + dark mode + reduced motion
        win.update(|w, cx| {
            theme::toggle_theme_mode(cx);
            for acc in theme::KuiAccent::ALL {
                view.update(cx, |app, cx| {
                    app.accent = acc;
                    theme::apply_accent(acc, cx);
                    cx.notify();
                });
            }
            theme::toggle_reduced_motion(cx);
            w.refresh();
        });
        win.run_until_parked();

        // Exercise Inspector drawer and every ModalKind
        for modal in [
            model::ModalKind::NewChat,
            model::ModalKind::CreateGroup,
            model::ModalKind::InviteGroup { group_id: "g1".into() },
            model::ModalKind::ForwardMsg {
                msg_type: "jg:text".into(),
                raw_content: "{\"content\":\"fwd\"}".into(),
                preview: "fwd".into(),
            },
            model::ModalKind::ReadDetail {
                msg_id: "m1".into(),
                detail: pb::ReadDetailPb::default(),
            },
            model::ModalKind::RtcCall(model::RtcRoomView {
                room_id: "r1".into(),
                room_type: 1,
                peer_name: "Bob".into(),
                owner_id: "alice".into(),
                members: vec![("alice".into(), "Alice".into(), 2)],
                joined: true,
            }),
            model::ModalKind::CommandPalette,
            model::ModalKind::CreateTag,
        ] {
            win.update(|w, cx| {
                view.update(cx, |app, cx| {
                    app.nav = model::NavSection::Chats;
                    app.inspector_open = true;
                    app.modal = Some(modal);
                    cx.notify();
                });
                w.refresh();
            });
            win.run_until_parked();
        }
    }

    #[test]
    fn kchat_auth_and_settings_inputs_type_and_validate() {
        let mut cx = TestAppContext::single();
        cx.update(|cx| {
            init(cx);
            cx.set_global(UiLanguage::Chinese);
        });
        let (view, win) = cx.add_window_view(ui::KChatApp::new);
        win.run_until_parked();

        // 1. Account input is focused on launch and receives real keystrokes
        win.simulate_input("alice");
        win.run_until_parked();
        let acc_val = win.update(|_, cx| view.read(cx).in_account.read(cx).value(cx).to_string());
        assert_eq!(acc_val, "alice");

        // 2. Empty password fails form validation
        let valid_empty_pw = win.update(|w, cx| view.update(cx, |app, cx| app.validate_auth_form(w, cx)));
        assert!(!valid_empty_pw, "empty password must fail validation");

        // 3. Invalid server URL and Org ID fail validation
        win.update(|w, cx| {
            view.update(cx, |app, cx| {
                app.in_server.update(cx, |f, cx| f.set_value("ftp://invalid", w, cx));
                app.in_org.update(cx, |f, cx| f.set_value("bad org!", w, cx));
                assert!(!app.validate_server_field(cx));
                assert!(!app.validate_org_field(cx));
                app.in_server.update(cx, |f, cx| f.set_value("http://127.0.0.1:9003", w, cx));
                app.in_org.update(cx, |f, cx| f.set_value("100001", w, cx));
                assert!(app.validate_server_field(cx));
                assert!(app.validate_org_field(cx));
            });
        });

        // 4. Typing into PasswordField works and enforces length + confirm-password match in Register mode
        win.update(|w, cx| {
            view.update(cx, |app, cx| {
                app.in_password.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
            });
        });
        win.simulate_input("pass1234");
        win.run_until_parked();
        let valid_login = win.update(|w, cx| view.update(cx, |app, cx| app.validate_auth_form(w, cx)));
        assert!(valid_login, "valid login credentials must pass");

        win.update(|w, cx| {
            view.update(cx, |app, cx| {
                app.set_auth_mode_for_test(model::AuthMode::Register);
                assert!(!app.validate_confirm_password_field(cx), "empty confirm must fail");
                app.in_confirm_password.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
            });
        });
        win.simulate_input("mismatch");
        win.run_until_parked();
        let valid_mismatch = win.update(|w, cx| view.update(cx, |app, cx| app.validate_auth_form(w, cx)));
        assert!(!valid_mismatch, "mismatched confirm password must fail");

        win.update(|w, cx| {
            view.update(cx, |app, cx| {
                app.in_confirm_password.update(cx, |f, cx| f.set_value("pass1234", w, cx));
            });
        });
        let valid_reg = win.update(|w, cx| view.update(cx, |app, cx| app.validate_auth_form(w, cx)));
        assert!(valid_reg, "matching register form must pass");

        // 5. Language toggle preserves all typed values
        win.update(|w, cx| view.update(cx, |app, cx| app.switch_language(w, cx)));
        win.run_until_parked();
        win.update(|_, cx| {
            let app = view.read(cx);
            assert_eq!(app.in_account.read(cx).value(cx), "alice");
            assert_eq!(app.in_password.read(cx).value(cx), "pass1234");
            assert_eq!(app.in_org.read(cx).value(cx), "100001");
        });

        // 6. Settings profile & password validation + chat composer real typing
        win.update(|w, cx| {
            view.update(cx, |app, cx| {
                app.seed_demo_state_for_test(w, cx);
                assert!(!app.validate_nick_field(cx));
                app.in_nick.update(cx, |f, cx| f.set_value("Alice", w, cx));
                assert!(app.validate_nick_field(cx));
                app.in_avatar.update(cx, |f, cx| f.set_value("bad-url", w, cx));
                assert!(!app.validate_avatar_field(cx));
                app.in_avatar.update(cx, |f, cx| f.set_value("https://kense.dev/a.png", w, cx));
                assert!(app.validate_avatar_field(cx));

                app.in_old_pass.update(cx, |f, cx| f.set_value("oldpass", w, cx));
                app.in_new_pass.update(cx, |f, cx| f.set_value("oldpass", w, cx));
                assert!(!app.validate_new_pass_field(cx), "same new password must fail");
                app.in_new_pass.update(cx, |f, cx| f.set_value("newpass9", w, cx));
                assert!(app.validate_new_pass_field(cx));

                app.ed_composer.update(cx, |e, cx| e.focus(w, cx));
            });
            w.refresh();
        });
        win.simulate_input("Hello KChat");
        win.run_until_parked();
        let comp_val = win.update(|_, cx| view.read(cx).ed_composer.read(cx).value().to_string());
        assert_eq!(comp_val, "Hello KChat");
    }

    #[test]
    fn kchat_live_im_server_e2e_parity() {
        if std::env::var("KCHAT_LIVE_E2E").ok().as_deref() != Some("1") {
            return;
        }
        use std::time::{Duration, Instant};

        let server = std::env::var("KCHAT_SERVER_URL").unwrap_or_else(|_| "http://127.0.0.1:9003".into());
        let setting = api::ApiClient::resolve_org(&server, "100001").expect("resolve org 100001");
        assert_eq!(setting.app_key, "appkey");

        let ts = chrono::Utc::now().timestamp_millis();
        let a_acc = format!("kchat_a_{ts}");
        let b_acc = format!("kchat_b_{ts}");
        let base_api = api::ApiClient::new(&server, &setting.app_key, "");
        let a_auth = base_api.register(&a_acc, "pass1234").expect("register alice");
        let b_auth = base_api.register(&b_acc, "pass1234").expect("register bob");

        let a_api = api::ApiClient::new(&server, &setting.app_key, &a_auth.authorization);
        let b_api = api::ApiClient::new(&server, &setting.app_key, &b_auth.authorization);

        // Navigator + profile + friend + group + announcement + mute + file upload + feedback
        let nav = a_api.navigator_servers(&a_auth.im_token).expect("navigator");
        assert!(!nav.is_empty());
        a_api.update_profile("Alice KChat", "").expect("update profile");
        a_api.apply_friend(&b_auth.user_id).expect("add friend");
        a_api.set_friend_display_name(&b_auth.user_id, "Bob Remark").expect("friend remark");
        let friends = a_api.list_friends().expect("list friends");
        assert!(friends.iter().any(|u| u.user_id == b_auth.user_id));

        let grp = a_api.create_group("KChat Squad", std::slice::from_ref(&a_auth.user_id)).expect("create group");
        a_api.invite_group_members(&grp.group_id, std::slice::from_ref(&b_auth.user_id)).expect("invite bob");
        a_api.set_group_announcement(&grp.group_id, "Welcome to KChat!").expect("set ann");
        assert_eq!(a_api.get_group_announcement(&grp.group_id).expect("get ann"), "Welcome to KChat!");
        a_api.set_group_mute(&grp.group_id, true).expect("mute group");
        a_api.set_group_mute(&grp.group_id, false).expect("unmute group");

        let up = a_api.upload_file(b"kchat-attachment-bytes").expect("upload file");
        assert!(up.url.contains("/files/"));
        a_api.submit_feedback("KChat desktop test feedback").expect("feedback");

        // Real-time binary Protobuf+XOR WebSocket between Alice & Bob
        let ws_host = nav[0].clone();
        let (ws_a, rx_a) = ws::WsHandle::connect(ws_host.clone(), setting.app_key.clone(), a_auth.im_token.clone(), "dev-a".into());
        let (ws_b, rx_b) = ws::WsHandle::connect(ws_host, setting.app_key.clone(), b_auth.im_token.clone(), "dev-b".into());

        let wait_for = |rx: &async_channel::Receiver<ws::WsEvent>, pred: &dyn Fn(&ws::WsEvent) -> bool| -> ws::WsEvent {
            let start = Instant::now();
            while start.elapsed() < Duration::from_secs(5) {
                if let Ok(ev) = rx.try_recv()
                    && pred(&ev)
                {
                    return ev;
                }
                std::thread::sleep(Duration::from_millis(15));
            }
            panic!("timed out waiting for expected WS event");
        };

        wait_for(&rx_a, &|e| matches!(e, ws::WsEvent::Connected { .. }));
        wait_for(&rx_b, &|e| matches!(e, ws::WsEvent::Connected { .. }));

        // Alice sends private message -> Bob receives live push
        let payload = model::build_text_payload("Hello from KChat desktop!", None, false);
        ws_a.publish("p_msg", &b_auth.user_id, "jg:text", &payload, 3, "kc-1");
        let ack = wait_for(&rx_a, &|e| matches!(e, ws::WsEvent::PublishAck { client_uid, code: 0, .. } if client_uid == "kc-1"));
        let msg_id = match ack {
            ws::WsEvent::PublishAck { msg_id, .. } => msg_id,
            _ => unreachable!(),
        };
        let pushed = wait_for(&rx_b, &|e| matches!(e, ws::WsEvent::IncomingMsg(d) if d.msg_id == msg_id));
        match pushed {
            ws::WsEvent::IncomingMsg(d) => assert!(d.msg_content.contains("Hello from KChat desktop!")),
            _ => unreachable!(),
        }

        // Reactions, Favorites, Pin, Tag, Read Receipt, RTC room lifecycle via KChat WsHandle
        ws_b.query("ext", "msg_exset", "", pb::enc_msg_ext(&msg_id, "🚀", "🚀"));
        wait_for(&rx_b, &|e| matches!(e, ws::WsEvent::QueryAck { tag, code: 0, .. } if tag == "ext"));
        ws_b.query("fav", "add_favorite_msgs", "", pb::enc_favorite_msg(&msg_id));
        wait_for(&rx_b, &|e| matches!(e, ws::WsEvent::QueryAck { tag, code: 0, .. } if tag == "fav"));
        ws_a.query("pin", "set_top_msg", "", pb::enc_top_msg(&b_auth.user_id, 1, &msg_id));
        wait_for(&rx_a, &|e| matches!(e, ws::WsEvent::QueryAck { tag, code: 0, .. } if tag == "pin"));
        ws_a.query("tag", "create_user_conver_tags", "", pb::enc_user_conver_tag("vip", "VIP"));
        wait_for(&rx_a, &|e| matches!(e, ws::WsEvent::QueryAck { tag, code: 0, .. } if tag == "tag"));

        let rid = format!("kchat-rtc-{ts}");
        ws_a.query("rtc1", "rtc_create", &rid, pb::enc_rtc_req(1, &rid, ""));
        wait_for(&rx_a, &|e| matches!(e, ws::WsEvent::QueryAck { tag, code: 0, .. } if tag == "rtc1"));
        ws_a.query("rtc2", "rtc_invite", &rid, pb::enc_rtc_req(1, &rid, &b_auth.user_id));
        wait_for(&rx_a, &|e| matches!(e, ws::WsEvent::QueryAck { tag, code: 0, .. } if tag == "rtc2"));
        ws_b.query("rtc3", "rtc_accept", &rid, Vec::new());
        wait_for(&rx_b, &|e| matches!(e, ws::WsEvent::QueryAck { tag, code: 0, .. } if tag == "rtc3"));
        ws_a.query("rtc4", "rtc_hangup", &rid, Vec::new());
        wait_for(&rx_a, &|e| matches!(e, ws::WsEvent::QueryAck { tag, code: 0, .. } if tag == "rtc4"));
        ws_b.query("rtc5", "rtc_hangup", &rid, Vec::new());
        wait_for(&rx_b, &|e| matches!(e, ws::WsEvent::QueryAck { tag, code: 0, .. } if tag == "rtc5"));

        // Password update check on Bob
        b_api.update_password("pass1234", "pass5678").expect("update password");
        assert!(base_api.login(&b_acc, "pass5678").is_ok());

        ws_a.disconnect();
        ws_b.disconnect();
    }
}
