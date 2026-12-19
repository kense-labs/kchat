//! KUI Website-style Settings view: Profile, Password (native KUI Input/PasswordField + validation),
//! KUI Appearance (Light/Dark + 6 Accents + Motion), Diagnostics.

use super::KChatApp;
use crate::theme::{
    KuiAccent, apply_accent, set_theme_mode, toggle_reduced_motion, tr,
};
use gpui::{prelude::*, *};
use kui::{
    components::pro_chrome::{
        ProBtnStyle, ProPalette, ProTone, pro_badge, pro_btn, pro_person_avatar, pro_switch,
    },
    foundation::{Theme, ThemeMode},
    primitives::{control::UiLanguage, pro_icons::ProIcon},
};

impl KChatApp {
    pub fn render_settings_view(&mut self, _w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let theme = Theme::global(cx);
        let dark = theme.mode == ThemeMode::Dark;
        let reduced_motion = theme.reduced_motion;
        let sess = self.session.clone();

        div()
            .id("settings-scroll")
            .size_full()
            .overflow_y_scroll()
            .p(px(24.))
            .flex()
            .flex_col()
            .gap(px(20.))
            .max_w(px(760.))
            // Header
            .child(
                div()
                    .flex()
                    .flex_col()
                    .gap(px(2.))
                    .child(div().text_size(px(18.)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(tr(cx, "Settings", "设置")))
                    .child(div().text_size(px(13.)).text_color(p.muted).child(tr(cx, "Account profile, KUI appearance & motion, and connection diagnostics", "个人资料、KUI 主题与动效风格、安全与连接诊断"))),
            )
            // KUI Appearance & Motion card (aligned with KUI Website header controls)
            .child(
                div()
                    .p(px(18.))
                    .rounded(px(10.))
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex()
                    .flex_col()
                    .gap(px(14.))
                    .child(div().text_size(px(14.)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(tr(cx, "KUI Appearance & Motion", "KUI 外观与动效")))
                    // Dark mode capsule switch
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .flex()
                                    .flex_col()
                                    .child(div().text_size(px(13.)).font_weight(FontWeight::MEDIUM).text_color(p.ink).child(tr(cx, "Dark mode", "深色模式")))
                                    .child(div().text_size(px(12.)).text_color(p.muted).child(tr(cx, "Pure black & white editorial contrast", "纯黑白高对比度编辑级表面"))),
                            )
                            .child(pro_switch("set-dark-sw", "Dark mode", dark, cx, move |_, _, cx| {
                                set_theme_mode(if dark { ThemeMode::Light } else { ThemeMode::Dark }, cx);
                                cx.notify();
                            })),
                    )
                    // 6-Palette Accent Swatch selector (KUI DESIGN.md exact table)
                    .child(
                        div()
                            .flex()
                            .flex_col()
                            .gap(px(8.))
                            .child(div().text_size(px(13.)).font_weight(FontWeight::MEDIUM).text_color(p.ink).child(tr(cx, "Accent palette", "强调色板（KUI 官网六色）")))
                            .child(
                                div()
                                    .flex()
                                    .flex_wrap()
                                    .gap(px(8.))
                                    .children(KuiAccent::ALL.into_iter().map(|acc| {
                                        let active = self.accent == acc;
                                        div()
                                            .id(SharedString::from(format!("set-acc-{}", acc.id())))
                                            .px(px(10.))
                                            .py(px(6.))
                                            .rounded(px(8.))
                                            .cursor_pointer()
                                            .bg(if active { p.select } else { p.tray })
                                            .border_1()
                                            .border_color(if active { p.strong } else { p.line })
                                            .flex()
                                            .items_center()
                                            .gap(px(7.))
                                            .on_click(cx.listener(move |this, _, _, cx| {
                                                this.accent = acc;
                                                apply_accent(acc, cx);
                                                cx.notify();
                                            }))
                                            .child(
                                                div()
                                                    .size(px(12.))
                                                    .rounded_full()
                                                    .bg(acc.swatch(dark))
                                                    .border_1()
                                                    .border_color(p.line_strong),
                                            )
                                            .child(div().text_size(px(12.5)).font_weight(FontWeight::MEDIUM).text_color(p.ink).child(acc.label(cx)))
                                    })),
                            ),
                    )
                    // Reduced motion switch
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .flex()
                                    .flex_col()
                                    .child(div().text_size(px(13.)).font_weight(FontWeight::MEDIUM).text_color(p.ink).child(tr(cx, "Reduced motion", "减弱动态效果")))
                                    .child(div().text_size(px(12.)).text_color(p.muted).child(tr(cx, "Collapse KUI spring durations to zero", "将 KUI 弹簧动效时长折叠为 0ms"))),
                            )
                            .child(pro_switch("set-rm-sw", "Reduced motion", reduced_motion, cx, |_, _, cx| {
                                toggle_reduced_motion(cx);
                                cx.notify();
                            })),
                    )
                    // Language toggle
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(div().text_size(px(13.)).font_weight(FontWeight::MEDIUM).text_color(p.ink).child(tr(cx, "Interface language", "界面语言")))
                            .child(pro_btn(
                                "set-lang-btn",
                                match UiLanguage::current(cx) {
                                    UiLanguage::Chinese => "简体中文 (切换 English)",
                                    UiLanguage::English => "English (Switch to 中文)",
                                },
                                Some(ProIcon::Globe),
                                ProBtnStyle::Secondary,
                                true,
                                cx,
                                |this, w, cx| {
                                    this.switch_language(w, cx);
                                },
                            )),
                    ),
            )
            // Profile card using native KUI Input fields with live validation
            .child(
                div()
                    .p(px(18.))
                    .rounded(px(10.))
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex()
                    .flex_col()
                    .gap(px(14.))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(12.))
                            .child(pro_person_avatar(
                                sess.as_ref().map(|s| s.nickname.as_str()).unwrap_or("K"),
                                42.,
                                false,
                                None,
                                cx,
                            ))
                            .child(
                                div()
                                    .flex()
                                    .flex_col()
                                    .child(div().text_size(px(14.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(sess.as_ref().map(|s| s.nickname.clone()).unwrap_or_default()))
                                    .child(div().text_size(px(12.)).text_color(p.muted).child(format!(
                                        "User ID: {}",
                                        sess.as_ref().map(|s| s.user_id.as_str()).unwrap_or("-")
                                    ))),
                            ),
                    )
                    .child(self.in_nick.clone())
                    .child(self.in_avatar.clone())
                    .child(
                        div()
                            .flex()
                            .justify_end()
                            .child(pro_btn("set-save-prof", tr(cx, "Save profile", "保存资料"), Some(ProIcon::Check), ProBtnStyle::Primary, true, cx, |this, w, cx| {
                                let ok_nick = this.validate_nick_field(cx);
                                let ok_av = this.validate_avatar_field(cx);
                                if !ok_nick {
                                    this.in_nick.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
                                    cx.notify();
                                    return;
                                }
                                if !ok_av {
                                    this.in_avatar.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
                                    cx.notify();
                                    return;
                                }
                                let nick = this.in_nick.read(cx).value(cx).trim().to_string();
                                let av = this.in_avatar.read(cx).value(cx).trim().to_string();
                                if let Some(api) = this.api_client() {
                                    match api.update_profile(&nick, &av) {
                                        Ok(()) => {
                                            if let Some(s) = &mut this.session {
                                                s.nickname = nick;
                                                s.avatar = av;
                                            }
                                            this.notify_toast(tr(cx, "Profile saved", "个人资料已更新"), cx);
                                        }
                                        Err(e) => this.notify_toast(e, cx),
                                    }
                                }
                                cx.notify();
                            })),
                    ),
            )
            // Security / Password card using native KUI PasswordField with eye toggle & validation
            .child(
                div()
                    .p(px(18.))
                    .rounded(px(10.))
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex()
                    .flex_col()
                    .gap(px(14.))
                    .child(div().text_size(px(14.)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(tr(cx, "Security & Password", "账号安全")))
                    .child(
                        div()
                            .flex()
                            .items_start()
                            .gap(px(12.))
                            .child(div().flex_1().min_w_0().child(self.in_old_pass.clone()))
                            .child(div().flex_1().min_w_0().child(self.in_new_pass.clone())),
                    )
                    .child(
                        div()
                            .flex()
                            .justify_end()
                            .child(pro_btn("set-upd-pass", tr(cx, "Update password", "修改密码"), Some(ProIcon::Lock), ProBtnStyle::Secondary, true, cx, |this, w, cx| {
                                let ok_old = this.validate_old_pass_field(cx);
                                let ok_new = this.validate_new_pass_field(cx);
                                if !ok_old {
                                    this.in_old_pass.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
                                    cx.notify();
                                    return;
                                }
                                if !ok_new {
                                    this.in_new_pass.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
                                    cx.notify();
                                    return;
                                }
                                let old_p = this.in_old_pass.read(cx).value(cx).to_string();
                                let new_p = this.in_new_pass.read(cx).value(cx).to_string();
                                if let Some(api) = this.api_client() {
                                    match api.update_password(&old_p, &new_p) {
                                        Ok(()) => {
                                            this.in_old_pass.update(cx, |f, cx| {
                                                f.set_value("", w, cx);
                                                f.set_error("", cx);
                                            });
                                            this.in_new_pass.update(cx, |f, cx| {
                                                f.set_value("", w, cx);
                                                f.set_error("", cx);
                                            });
                                            this.notify_toast(tr(cx, "Password updated", "密码修改成功"), cx);
                                        }
                                        Err(e) => this.notify_toast(e, cx),
                                    }
                                }
                                cx.notify();
                            })),
                    ),
            )
            // Connection Diagnostics & Sign Out
            .child(
                div()
                    .p(px(18.))
                    .rounded(px(10.))
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex()
                    .flex_col()
                    .gap(px(10.))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(div().text_size(px(14.)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(tr(cx, "Connection & Session", "连接诊断与会话")))
                            .child(pro_badge(
                                self.ws_status_text.clone(),
                                if self.ws_connected { ProTone::Green } else { ProTone::Amber },
                                true,
                                cx,
                            )),
                    )
                    .when_some(sess, |d, s| {
                        d.child(
                            div()
                                .text_size(px(12.))
                                .text_color(p.muted)
                                .child(format!(
                                    "Server: {} · WS: {} · AppKey: {} · Session: {}",
                                    s.server_url,
                                    s.ws_host,
                                    s.app_key,
                                    if s.ws_session_id.is_empty() { "-" } else { &s.ws_session_id }
                                )),
                        )
                    })
                    .child(
                        div()
                            .pt(px(4.))
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(pro_btn("set-reconn", tr(cx, "Reconnect WS", "重连实时通道"), Some(ProIcon::Refresh), ProBtnStyle::Secondary, true, cx, |this, _, cx| {
                                if let Some(s) = this.session.clone() {
                                    this.start_session(s, cx);
                                    this.notify_toast(tr(cx, "Reconnecting…", "正在重新连接…"), cx);
                                }
                            }))
                            .child(pro_btn("set-logout", tr(cx, "Sign out", "退出登录"), Some(ProIcon::Close), ProBtnStyle::Danger, true, cx, |this, _, cx| {
                                this.logout(cx);
                            })),
                    ),
            )
    }
}
