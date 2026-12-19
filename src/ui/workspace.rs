//! Workspace & Favorites view: Mini-App Directory, Saved Favorites, Conversation Tags, and Feedback.

use super::{KChatApp, editor_box};
use crate::{
    model::{ModalKind, default_workspace_apps, format_time_short, parse_message_preview},
    pb,
    theme::tr,
};
use gpui::{prelude::*, *};
use kui::{
    components::pro_chrome::{
        ProBtnStyle, ProPalette, pro_btn, pro_empty_state, pro_icon_btn,
    },
    primitives::pro_icons::{ProIcon, pro_icon},
};

impl KChatApp {
    pub fn render_workspace_view(&mut self, _w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let server_url = self
            .session
            .as_ref()
            .map(|s| s.server_url.clone())
            .unwrap_or_else(|| "http://127.0.0.1:9003".into());
        let apps = default_workspace_apps(&self.mini_apps, &server_url);
        let favs = self.favorites.clone();
        let tags = self.user_tags.clone();

        div()
            .id("workspace-scroll")
            .size_full()
            .overflow_y_scroll()
            .p(px(24.))
            .flex()
            .flex_col()
            .gap(px(24.))
            // Header
            .child(
                div()
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(
                        div()
                            .flex()
                            .flex_col()
                            .gap(px(2.))
                            .child(div().text_size(px(18.)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(tr(cx, "Workspace & Favorites", "工作台与收藏")))
                            .child(div().text_size(px(13.)).text_color(p.muted).child(tr(cx, "Applications, saved messages, conversation tags, and feedback", "组织应用目录、收藏消息、会话标签与意见反馈"))),
                    )
                    .child(pro_btn(
                        "ws-refresh-btn",
                        tr(cx, "Sync", "刷新"),
                        Some(ProIcon::Refresh),
                        ProBtnStyle::Secondary,
                        true,
                        cx,
                        |this, _, cx| {
                            if let Some(ws) = &this.ws {
                                ws.query("qry_favs", "qry_favorite_msgs", "", pb::enc_qry_convers(50));
                                ws.query("qry_tags", "qry_user_conver_tags", "", Vec::new());
                            }
                            this.refresh_http_data(cx);
                            this.notify_toast(tr(cx, "Workspace synced", "工作台已刷新"), cx);
                        },
                    )),
            )
            // Applications Grid
            .child(
                div()
                    .flex()
                    .flex_col()
                    .gap(px(10.))
                    .child(div().text_size(px(13.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(tr(cx, "Applications", "应用目录")))
                    .child(
                        div()
                            .flex()
                            .flex_wrap()
                            .gap(px(10.))
                            .children(apps.into_iter().map(|app| {
                                let url = app.app_url.clone();
                                let name = app.app_name.clone();
                                div()
                                    .id(SharedString::from(format!("mini-app-{}", app.app_id)))
                                    .w(px(220.))
                                    .p(px(14.))
                                    .rounded(px(10.))
                                    .bg(p.card)
                                    .border_1()
                                    .border_color(p.line)
                                    .cursor_pointer()
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        if !url.is_empty() {
                                            let _ = open::that(&url);
                                            this.notify_toast(format!("Opening {name}…"), cx);
                                        }
                                    }))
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
                                                    .size(px(32.))
                                                    .rounded(px(8.))
                                                    .bg(p.tray)
                                                    .border_1()
                                                    .border_color(p.line)
                                                    .flex()
                                                    .items_center()
                                                    .justify_center()
                                                    .child(pro_icon(ProIcon::Globe, 15., p.ink)),
                                            )
                                            .child(
                                                div()
                                                    .flex()
                                                    .flex_col()
                                                    .child(div().text_size(px(13.5)).font_weight(FontWeight::MEDIUM).text_color(p.strong).child(app.app_name.clone()))
                                                    .child(div().text_size(px(11.)).text_color(p.muted).truncate().child(app.app_url.clone())),
                                            ),
                                    )
                                    .child(pro_icon(ProIcon::ExternalArrow, 13., p.muted))
                            })),
                    ),
            )
            // Conversation Tags section
            .child(
                div()
                    .p(px(16.))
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
                            .child(div().text_size(px(13.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(tr(cx, "Conversation tags", "会话分组标签")))
                            .child(pro_btn("ws-new-tag", tr(cx, "New tag", "新建标签"), Some(ProIcon::Plus), ProBtnStyle::Secondary, true, cx, |this, w, cx| {
                                this.ed_tag_name.update(cx, |e, cx| e.set_value("", w, cx));
                                this.modal = Some(ModalKind::CreateTag);
                                cx.notify();
                            })),
                    )
                    .child(
                        div()
                            .flex()
                            .flex_wrap()
                            .gap(px(8.))
                            .when(tags.is_empty(), |d| {
                                d.child(div().text_size(px(12.5)).text_color(p.muted).child(tr(cx, "No tags yet. Create tags to organize your conversations.", "暂无标签，点击右上角创建会话分组标签。")))
                            })
                            .children(tags.into_iter().map(|t| {
                                let tid = t.tag.clone();
                                div()
                                    .px(px(10.))
                                    .py(px(4.))
                                    .rounded_full()
                                    .bg(p.tray)
                                    .border_1()
                                    .border_color(p.line)
                                    .flex()
                                    .items_center()
                                    .gap(px(6.))
                                    .child(div().text_size(px(12.5)).text_color(p.ink).child(format!("#{}", t.tag_name)))
                                    .child(pro_icon_btn(
                                        SharedString::from(format!("del-tag-{}", t.tag)),
                                        "Delete tag",
                                        ProIcon::Close,
                                        18.,
                                        false,
                                        cx,
                                        move |this, _, cx| {
                                            if let Some(ws) = &this.ws {
                                                ws.query("del_tag", "del_user_conver_tags", "", pb::enc_user_conver_tag(&tid, ""));
                                            }
                                            this.user_tags.retain(|x| x.tag != tid);
                                            if this.active_tag_filter.as_deref() == Some(tid.as_str()) {
                                                this.active_tag_filter = None;
                                            }
                                            cx.notify();
                                        },
                                    ))
                            })),
                    ),
            )
            // Favorite Messages section
            .child(
                div()
                    .flex()
                    .flex_col()
                    .gap(px(10.))
                    .child(div().text_size(px(13.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(format!("{} ({})", tr(cx, "Saved messages", "收藏消息"), favs.len())))
                    .when(favs.is_empty(), |d| {
                        d.child(pro_empty_state(
                            ProIcon::Star,
                            tr(cx, "No saved messages", "暂无收藏消息"),
                            tr(cx, "Click the star action on any message in a chat to save it here", "在任意聊天消息下方点击星标即可收藏到这里"),
                            None,
                            cx,
                        ))
                    })
                    .children(favs.into_iter().map(|fav| {
                        let mid = fav.msg.msg_id.clone();
                        let preview = parse_message_preview(&fav.msg.msg_type, &fav.msg.msg_content);
                        let sender = fav
                            .msg
                            .sender_info
                            .as_ref()
                            .map(|u| if !u.nickname.is_empty() { u.nickname.clone() } else { u.user_id.clone() })
                            .unwrap_or_else(|| fav.msg.sender_id.clone());
                        let time_s = format_time_short(fav.msg.msg_time);
                        div()
                            .p(px(12.))
                            .rounded(px(9.))
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .flex()
                            .items_center()
                            .justify_between()
                            .gap(px(10.))
                            .child(
                                div()
                                    .flex_1()
                                    .min_w_0()
                                    .flex()
                                    .flex_col()
                                    .gap(px(3.))
                                    .child(
                                        div()
                                            .flex()
                                            .items_center()
                                            .gap(px(8.))
                                            .child(div().text_size(px(12.5)).font_weight(FontWeight::MEDIUM).text_color(p.strong).child(sender))
                                            .child(div().text_size(px(11.5)).text_color(p.muted).child(time_s)),
                                    )
                                    .child(div().text_size(px(13.)).text_color(p.ink).child(preview)),
                            )
                            .child(pro_icon_btn(
                                SharedString::from(format!("rm-fav-{mid}")),
                                "Remove favorite",
                                ProIcon::Trash,
                                28.,
                                false,
                                cx,
                                move |this, _, cx| {
                                    if let Some(ws) = &this.ws {
                                        ws.query("del_fav", "del_favorite_msgs", "", pb::enc_favorite_msg(&mid));
                                    }
                                    this.favorites.retain(|x| x.msg.msg_id != mid);
                                    cx.notify();
                                },
                            ))
                    })),
            )
            // Feedback card
            .child(
                div()
                    .p(px(16.))
                    .rounded(px(10.))
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex()
                    .flex_col()
                    .gap(px(10.))
                    .child(div().text_size(px(13.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(tr(cx, "Feedback", "意见反馈")))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(8.))
                            .child(
                                div().flex_1().min_w_0().child(editor_box(
                                    &self.ed_feedback,
                                    36.,
                                    None,
                                    p.panel,
                                    p.line_strong,
                                    p.muted,
                                )),
                            )
                            .child(pro_btn(
                                "ws-send-fb",
                                tr(cx, "Submit", "提交反馈"),
                                Some(ProIcon::Check),
                                ProBtnStyle::Primary,
                                false,
                                cx,
                                |this, w, cx| {
                                    let content = this.ed_feedback.read(cx).value().trim().to_string();
                                    if content.is_empty() {
                                        return;
                                    }
                                    if let Some(api) = this.api_client()
                                        && api.submit_feedback(&content).is_ok() {
                                            this.ed_feedback.update(cx, |e, cx| e.set_value("", w, cx));
                                            this.notify_toast(tr(cx, "Feedback submitted", "反馈已提交"), cx);
                                        }
                                    cx.notify();
                                },
                            )),
                    ),
            )
    }
}
