//! Kense flagship split-canvas Login / Register screen built on KUI native `Input` / `PasswordField`.

use super::KChatApp;
use crate::{
    model::AuthMode,
    theme::{KuiAccent, apply_accent, kense_mark, toggle_theme_mode, tr},
};
use gpui::{prelude::*, *};
use kui::{
    components::pro_chrome::{
        ProBtnStyle, ProPalette, ProTone, pro_badge, pro_btn, pro_icon_btn, pro_mark_selected,
        pro_pill_indicator, pro_selection_sensor, pro_step_transition,
    },
    foundation::{Theme, ThemeMode},
    primitives::{
        control::UiLanguage,
        pro_icons::{ProIcon, pro_icon},
    },
};

impl KChatApp {
    pub fn render_auth_screen(&mut self, _w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let dark = Theme::global(cx).mode == ThemeMode::Dark;
        let is_register = self.auth_mode == AuthMode::Register;
        let tab_sensor = pro_selection_sensor();
        let mode_key = if is_register { "register" } else { "login" };
        let step_idx = if is_register { 1 } else { 0 };

        // Kense obsidian monolith palette (signature #141416 showcase on light mode, deep #0c0c0e on dark mode)
        let hero_bg = if dark { rgb(0x0c0c0e) } else { rgb(0x141416) };
        let hero_tile_bg = rgb(0x1e1e22);
        let hero_line = hsla(0., 0., 1., 0.10);
        let hero_ink = rgb(0xfafafa);
        let hero_muted = rgb(0xa1a1aa);
        let hero_faint = rgb(0x71717a);

        let pillars: [(ProIcon, &str, &str); 3] = [
            (
                ProIcon::Terminal,
                tr(cx, "100% Pure-K Server Core", "纯 K 语言实时服务端"),
                tr(
                    cx,
                    "Full im-server backend compiled from K with one-click kact orchestration.",
                    "im-server 后端 100% 由 K 语言构建，支持 kact 一键编排启动。",
                ),
            ),
            (
                ProIcon::Lock,
                tr(cx, "Binary Protobuf + XOR Realtime", "二进制 Protobuf + XOR 实时通道"),
                tr(
                    cx,
                    "Low-latency sync, read receipts, group roles, reactions, and RTC signaling.",
                    "毫秒级消息推送、已读回执、群组管理、表态收藏与音视频信令全对齐。",
                ),
            ),
            (
                ProIcon::Sparkles,
                tr(cx, "KUI Native 120Hz Interface", "KUI 原生桌面渲染引擎"),
                tr(
                    cx,
                    "Crisp monochrome editorial surfaces, six KUI palettes, and spring motion.",
                    "高对比度编辑级界面、KUI 六色主题与弹簧动效，零 WebView 开销。",
                ),
            ),
        ];

        div()
            .size_full()
            .bg(p.panel)
            .flex()
            .flex_col()
            // Top editorial brand bar
            .child(
                div()
                    .h(px(54.))
                    .w_full()
                    .flex_none()
                    .px(px(24.))
                    .bg(p.panel)
                    .border_b_1()
                    .border_color(p.line)
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(10.))
                            .child(
                                div()
                                    .size(px(28.))
                                    .rounded(px(7.))
                                    .bg(if dark { rgb(0xf4f4f5) } else { rgb(0x171717) })
                                    .flex()
                                    .items_center()
                                    .justify_center()
                                    .child(kense_mark(
                                        17.,
                                        if dark { rgb(0x111113).into() } else { rgb(0xffffff).into() },
                                    )),
                            )
                            .child(
                                div()
                                    .text_size(px(14.5))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(p.strong)
                                    .child("Kense"),
                            )
                            .child(
                                div()
                                    .text_size(px(13.))
                                    .text_color(p.faint)
                                    .child("/"),
                            )
                            .child(
                                div()
                                    .text_size(px(14.))
                                    .font_weight(FontWeight::MEDIUM)
                                    .text_color(p.text)
                                    .child("KChat"),
                            )
                            .child(pro_badge("Desktop", ProTone::Neutral, true, cx)),
                    )
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(10.))
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(6.))
                                    .px(px(9.))
                                    .py(px(5.))
                                    .rounded_full()
                                    .bg(p.tray)
                                    .border_1()
                                    .border_color(p.line)
                                    .children(KuiAccent::ALL.into_iter().map(|acc| {
                                        let active = self.accent == acc;
                                        div()
                                            .id(SharedString::from(format!("auth-acc-{}", acc.id())))
                                            .size(px(14.))
                                            .rounded_full()
                                            .cursor_pointer()
                                            .flex()
                                            .items_center()
                                            .justify_center()
                                            .when(active, |d| d.border_1().border_color(p.strong))
                                            .on_click(cx.listener(move |this, _, _, cx| {
                                                this.accent = acc;
                                                apply_accent(acc, cx);
                                                cx.notify();
                                            }))
                                            .child(
                                                div()
                                                    .size(px(if active { 8. } else { 10. }))
                                                    .rounded_full()
                                                    .bg(acc.swatch(dark)),
                                            )
                                    })),
                            )
                            .child(pro_btn(
                                "auth-lang",
                                match UiLanguage::current(cx) {
                                    UiLanguage::Chinese => "EN",
                                    UiLanguage::English => "中文",
                                },
                                None,
                                ProBtnStyle::Ghost,
                                true,
                                cx,
                                |this, w, cx| {
                                    this.switch_language(w, cx);
                                },
                            ))
                            .child(pro_icon_btn(
                                "auth-theme",
                                "Toggle theme",
                                if dark { ProIcon::Sparkles } else { ProIcon::Sliders },
                                28.,
                                dark,
                                cx,
                                |_, _, cx| {
                                    toggle_theme_mode(cx);
                                    cx.notify();
                                },
                            )),
                    ),
            )
            // Split-canvas architectural body
            .child(
                div()
                    .flex_1()
                    .min_h_0()
                    .w_full()
                    .flex()
                    // Left: Kense Obsidian Brand Showcase Panel
                    .child(
                        div()
                            .w(px(470.))
                            .flex_none()
                            .h_full()
                            .bg(hero_bg)
                            .border_r_1()
                            .border_color(hero_line)
                            .px(px(44.))
                            .py(px(38.))
                            .flex()
                            .flex_col()
                            .justify_between()
                            // Eyebrow + Hero lockup + Pillars
                            .child(
                                div()
                                    .flex()
                                    .flex_col()
                                    .gap(px(28.))
                                    .child(
                                        div()
                                            .flex()
                                            .items_center()
                                            .gap(px(8.))
                                            .child(
                                                div()
                                                    .size(px(7.))
                                                    .rounded_full()
                                                    .bg(self.accent.swatch(true)),
                                            )
                                            .child(
                                                div()
                                                    .text_size(px(11.))
                                                    .font_weight(FontWeight::SEMIBOLD)
                                                    .text_color(hero_muted)
                                                    .child("KENSE SUITE · NATIVE MESSAGING"),
                                            ),
                                    )
                                    .child(
                                        div()
                                            .flex()
                                            .flex_col()
                                            .gap(px(16.))
                                            .child(
                                                div()
                                                    .size(px(56.))
                                                    .rounded(px(14.))
                                                    .bg(hero_tile_bg)
                                                    .border_1()
                                                    .border_color(hero_line)
                                                    .flex()
                                                    .items_center()
                                                    .justify_center()
                                                    .child(kense_mark(34., rgb(0xffffff).into())),
                                            )
                                            .child(
                                                div()
                                                    .flex()
                                                    .flex_col()
                                                    .gap(px(8.))
                                                    .child(
                                                        div()
                                                            .text_size(px(30.))
                                                            .line_height(px(36.))
                                                            .font_weight(FontWeight::SEMIBOLD)
                                                            .text_color(hero_ink)
                                                            .child("KChat"),
                                                    )
                                                    .child(
                                                        div()
                                                            .text_size(px(14.5))
                                                            .line_height(px(23.))
                                                            .text_color(hero_muted)
                                                            .child(tr(
                                                                cx,
                                                                "Architectural desktop messaging crafted with KUI for the pure-K real-time communication stack.",
                                                                "基于 KUI 原生渲染体系构建的 Kense 即时通讯工作台，全功能直连纯 K 语言实时服务端。",
                                                            )),
                                                    ),
                                            ),
                                    )
                                    .child(div().h(px(1.)).w_full().bg(hero_line))
                                    .child(
                                        div()
                                            .flex()
                                            .flex_col()
                                            .gap(px(18.))
                                            .children(pillars.into_iter().map(|(ic, title, desc)| {
                                                div()
                                                    .flex()
                                                    .items_start()
                                                    .gap(px(13.))
                                                    .child(
                                                        div()
                                                            .mt(px(1.))
                                                            .size(px(30.))
                                                            .flex_none()
                                                            .rounded(px(8.))
                                                            .bg(hero_tile_bg)
                                                            .border_1()
                                                            .border_color(hero_line)
                                                            .flex()
                                                            .items_center()
                                                            .justify_center()
                                                            .child(pro_icon(ic, 14.5, hero_ink.into())),
                                                    )
                                                    .child(
                                                        div()
                                                            .flex_1()
                                                            .min_w_0()
                                                            .flex()
                                                            .flex_col()
                                                            .gap(px(3.))
                                                            .child(
                                                                div()
                                                                    .text_size(px(13.5))
                                                                    .font_weight(FontWeight::MEDIUM)
                                                                    .text_color(hero_ink)
                                                                    .child(title),
                                                            )
                                                            .child(
                                                                div()
                                                                    .text_size(px(12.))
                                                                    .line_height(px(18.))
                                                                    .text_color(hero_muted)
                                                                    .child(desc),
                                                            ),
                                                    )
                                            })),
                                    ),
                            )
                            // Bottom colophon
                            .child(
                                div()
                                    .pt(px(16.))
                                    .border_t_1()
                                    .border_color(hero_line)
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .child(
                                        div()
                                            .text_size(px(11.5))
                                            .text_color(hero_faint)
                                            .child("Kense · KUI · Pure-K im-server"),
                                    )
                                    .child(
                                        div()
                                            .px(px(8.))
                                            .py(px(3.))
                                            .rounded(px(6.))
                                            .bg(hero_tile_bg)
                                            .border_1()
                                            .border_color(hero_line)
                                            .text_size(px(11.))
                                            .font_weight(FontWeight::MEDIUM)
                                            .text_color(hero_muted)
                                            .child("ORG 100001"),
                                    ),
                            ),
                    )
                    // Right: Generous Editorial Form Workspace
                    .child(
                        div()
                            .id("auth-form-scroll")
                            .flex_1()
                            .min_w_0()
                            .h_full()
                            .overflow_y_scroll()
                            .bg(p.panel)
                            .flex()
                            .items_center()
                            .justify_center()
                            .px(px(40.))
                            .py(px(32.))
                            .child(
                                div()
                                    .w_full()
                                    .max_w(px(430.))
                                    .flex()
                                    .flex_col()
                                    .gap(px(20.))
                                    // Form heading
                                    .child(
                                        div()
                                            .flex()
                                            .flex_col()
                                            .gap(px(5.))
                                            .child(
                                                div()
                                                    .text_size(px(24.))
                                                    .line_height(px(30.))
                                                    .font_weight(FontWeight::SEMIBOLD)
                                                    .text_color(p.strong)
                                                    .child(if is_register {
                                                        tr(cx, "Create your account", "创建 KChat 账号")
                                                    } else {
                                                        tr(cx, "Sign in to workspace", "登录到工作区")
                                                    }),
                                            )
                                            .child(
                                                div()
                                                    .text_size(px(13.5))
                                                    .text_color(p.muted)
                                                    .child(if is_register {
                                                        tr(
                                                            cx,
                                                            "Register a new member on your Kense im-server instance.",
                                                            "在当前 Kense im-server 组织中注册新成员账号。",
                                                        )
                                                    } else {
                                                        tr(
                                                            cx,
                                                            "Enter your organization credentials to connect via binary WebSocket.",
                                                            "输入组织与账号凭证，通过二进制 WebSocket 接入实时会话。",
                                                        )
                                                    }),
                                            ),
                                    )
                                    // KUI sliding pill Login / Register switcher
                                    .child(
                                        div()
                                            .relative()
                                            .p(px(3.))
                                            .rounded(px(10.))
                                            .bg(p.tray)
                                            .border_1()
                                            .border_color(p.line)
                                            .flex()
                                            .gap(px(4.))
                                            .child(pro_pill_indicator(
                                                "auth-mode-pill",
                                                mode_key,
                                                tab_sensor.clone(),
                                                7.,
                                                p.card,
                                                Some(p.line),
                                                true,
                                            ))
                                            .child(
                                                div()
                                                    .id("auth-tab-login")
                                                    .flex_1()
                                                    .h(px(32.))
                                                    .relative()
                                                    .rounded(px(7.))
                                                    .cursor_pointer()
                                                    .flex()
                                                    .items_center()
                                                    .justify_center()
                                                    .text_size(px(13.))
                                                    .font_weight(FontWeight::MEDIUM)
                                                    .text_color(if !is_register { p.strong } else { p.muted })
                                                    .on_click(cx.listener(|this, _, _, cx| {
                                                        this.auth_mode = AuthMode::Login;
                                                        this.clear_auth_validation(cx);
                                                        cx.notify();
                                                    }))
                                                    .when(!is_register, |d| d.child(pro_mark_selected(&tab_sensor)))
                                                    .child(tr(cx, "Sign in", "账号登录")),
                                            )
                                            .child(
                                                div()
                                                    .id("auth-tab-register")
                                                    .flex_1()
                                                    .h(px(32.))
                                                    .relative()
                                                    .rounded(px(7.))
                                                    .cursor_pointer()
                                                    .flex()
                                                    .items_center()
                                                    .justify_center()
                                                    .text_size(px(13.))
                                                    .font_weight(FontWeight::MEDIUM)
                                                    .text_color(if is_register { p.strong } else { p.muted })
                                                    .on_click(cx.listener(|this, _, _, cx| {
                                                        this.auth_mode = AuthMode::Register;
                                                        this.clear_auth_validation(cx);
                                                        cx.notify();
                                                    }))
                                                    .when(is_register, |d| d.child(pro_mark_selected(&tab_sensor)))
                                                    .child(tr(cx, "Create account", "注册新账号")),
                                            ),
                                    )
                                    // Native KUI Input & PasswordField controls with built-in validation & eye reveal
                                    .child(pro_step_transition(
                                        "auth-form-step",
                                        step_idx,
                                        div()
                                            .flex()
                                            .flex_col()
                                            .gap(px(14.))
                                            .child(
                                                div()
                                                    .flex()
                                                    .items_start()
                                                    .gap(px(12.))
                                                    .child(div().flex_1().min_w_0().child(self.in_server.clone()))
                                                    .child(div().w(px(132.)).flex_none().child(self.in_org.clone())),
                                            )
                                            .child(self.in_account.clone())
                                            .child(self.in_password.clone())
                                            .when(is_register, |d| d.child(self.in_confirm_password.clone())),
                                    ))
                                    // Server connectivity OK notice
                                    .when_some(self.auth_server_ok.clone(), |d, ok_msg| {
                                        d.child(
                                            div()
                                                .px(px(12.))
                                                .py(px(9.))
                                                .rounded(px(8.))
                                                .bg(p.green_soft)
                                                .border_1()
                                                .border_color(p.line)
                                                .flex()
                                                .items_center()
                                                .gap(px(8.))
                                                .child(pro_icon(ProIcon::Check, 14., p.green_ink))
                                                .child(
                                                    div()
                                                        .flex_1()
                                                        .min_w_0()
                                                        .text_size(px(12.5))
                                                        .text_color(p.green_ink)
                                                        .child(ok_msg),
                                                ),
                                        )
                                    })
                                    // Global auth / network error banner
                                    .when_some(self.auth_error.clone(), |d, err| {
                                        d.child(
                                            div()
                                                .px(px(12.))
                                                .py(px(9.))
                                                .rounded(px(8.))
                                                .bg(p.red_soft)
                                                .border_1()
                                                .border_color(p.line)
                                                .flex()
                                                .items_center()
                                                .gap(px(8.))
                                                .child(pro_icon(ProIcon::AlertTriangle, 14., p.red_ink))
                                                .child(
                                                    div()
                                                        .flex_1()
                                                        .min_w_0()
                                                        .text_size(px(12.5))
                                                        .text_color(p.red_ink)
                                                        .child(err),
                                                ),
                                        )
                                    })
                                    // Primary full-width submit CTA
                                    .child(
                                        div()
                                            .id("auth-submit-btn")
                                            .h(px(42.))
                                            .w_full()
                                            .rounded(px(9.))
                                            .bg(p.primary)
                                            .text_color(p.on_primary)
                                            .cursor_pointer()
                                            .hover(|s| s.opacity(0.9))
                                            .active(|s| s.opacity(0.82))
                                            .flex()
                                            .items_center()
                                            .justify_center()
                                            .gap(px(8.))
                                            .on_click(cx.listener(|this, _, w, cx| {
                                                this.submit_auth(w, cx);
                                            }))
                                            .child(
                                                div()
                                                    .text_size(px(14.))
                                                    .font_weight(FontWeight::MEDIUM)
                                                    .child(if self.auth_busy {
                                                        tr(cx, "Connecting…", "正在连接…")
                                                    } else if is_register {
                                                        tr(cx, "Create account & enter", "注册并进入工作区")
                                                    } else {
                                                        tr(cx, "Continue to KChat", "登录并进入 KChat")
                                                    }),
                                            )
                                            .child(pro_icon(ProIcon::ArrowRight, 15., p.on_primary)),
                                    )
                                    // Utility footer: default org hint + live server check button
                                    .child(
                                        div()
                                            .pt(px(2.))
                                            .flex()
                                            .items_center()
                                            .justify_between()
                                            .child(
                                                div()
                                                    .text_size(px(12.))
                                                    .text_color(p.muted)
                                                    .child(tr(
                                                        cx,
                                                        "Enter to submit · Default Org 100001",
                                                        "按 Enter 快速提交 · 默认组织 100001",
                                                    )),
                                            )
                                            .child(pro_btn(
                                                "auth-check-srv",
                                                tr(cx, "Test server", "检测服务"),
                                                Some(ProIcon::Refresh),
                                                ProBtnStyle::Ghost,
                                                true,
                                                cx,
                                                |this, w, cx| {
                                                    this.check_auth_server(w, cx);
                                                },
                                            )),
                                    ),
                            ),
                    ),
            )
    }
}
