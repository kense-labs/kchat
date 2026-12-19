//! Spring-animated modal dialogs (`pro_modal_appear`): NewChat, CreateGroup, Forward, ReadDetail, RTC Call, Command Palette, CreateTag.

use super::{KChatApp, editor_box};
use crate::{
    model::{ModalKind, NavSection},
    pb,
    theme::{toggle_theme_mode, tr},
};
use gpui::{prelude::*, *};
use kui::{
    components::pro_chrome::{
        ProBtnStyle, ProPalette, ProTone, pro_badge, pro_btn, pro_card_shadow, pro_icon_btn,
        pro_modal_appear, pro_person_avatar,
    },
    primitives::pro_icons::{ProIcon, pro_icon},
};

impl KChatApp {
    pub fn render_modal(&mut self, modal: ModalKind, _w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let dark = p.dark;

        let (step_key, title, width, body): (&str, String, f32, AnyElement) = match modal {
            ModalKind::NewChat => {
                let friends = self.friends.clone();
                let groups = self.groups.clone();
                let content = div()
                    .id("m-newchat-scroll")
                    .max_h(px(360.))
                    .overflow_y_scroll()
                    .flex()
                    .flex_col()
                    .gap(px(6.))
                    .children(friends.into_iter().map(|u| {
                        let nm = if !u.display_name.is_empty() { u.display_name.clone() } else if !u.nickname.is_empty() { u.nickname.clone() } else { u.user_id.clone() };
                        let uid = u.user_id.clone();
                        let nm2 = nm.clone();
                        div()
                            .id(SharedString::from(format!("nc-u-{}", u.user_id)))
                            .px(px(10.))
                            .py(px(8.))
                            .rounded(px(8.))
                            .cursor_pointer()
                            .hover(|s| s.bg(p.hover))
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.open_or_create_conversation(uid.clone(), 1, nm2.clone(), cx);
                            }))
                            .flex()
                            .items_center()
                            .gap(px(10.))
                            .child(pro_person_avatar(&nm, 30., false, None, cx))
                            .child(div().text_size(px(13.5)).text_color(p.strong).child(nm))
                            .child(div().text_size(px(11.5)).text_color(p.muted).child(u.user_id))
                    }))
                    .children(groups.into_iter().map(|g| {
                        let gid = g.group_id.clone();
                        let gn = g.group_name.clone();
                        let gn2 = gn.clone();
                        div()
                            .id(SharedString::from(format!("nc-g-{}", g.group_id)))
                            .px(px(10.))
                            .py(px(8.))
                            .rounded(px(8.))
                            .cursor_pointer()
                            .hover(|s| s.bg(p.hover))
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.open_or_create_conversation(gid.clone(), 2, gn2.clone(), cx);
                            }))
                            .flex()
                            .items_center()
                            .gap(px(10.))
                            .child(pro_person_avatar(&gn, 30., true, None, cx))
                            .child(div().text_size(px(13.5)).text_color(p.strong).child(gn))
                            .child(pro_badge(tr(cx, "Group", "群聊"), ProTone::Neutral, false, cx))
                    }))
                    .into_any_element();
                ("new-chat", tr(cx, "Start a conversation", "发起新会话").into(), 420., content)
            }

            ModalKind::CreateGroup => {
                let friends = self.friends.clone();
                let selected = self.selected_group_members.clone();
                let content = div()
                    .flex()
                    .flex_col()
                    .gap(px(12.))
                    .child(editor_box(
                        &self.ed_group_name,
                        36.,
                        None,
                        p.panel,
                        p.line_strong,
                        p.muted,
                    ))
                    .child(div().text_size(px(12.)).text_color(p.muted).child(format!(
                        "{} ({} {})",
                        tr(cx, "Select members", "选择群成员"),
                        selected.len(),
                        tr(cx, "selected", "已选")
                    )))
                    .child(
                        div()
                            .id("m-cg-scroll")
                            .max_h(px(220.))
                            .overflow_y_scroll()
                            .flex()
                            .flex_col()
                            .gap(px(4.))
                            .children(friends.into_iter().map(|u| {
                                let nm = if !u.nickname.is_empty() { u.nickname.clone() } else { u.user_id.clone() };
                                let checked = selected.contains(&u.user_id);
                                let uid = u.user_id.clone();
                                div()
                                    .id(SharedString::from(format!("cg-u-{}", u.user_id)))
                                    .px(px(10.))
                                    .py(px(7.))
                                    .rounded(px(8.))
                                    .cursor_pointer()
                                    .bg(if checked { p.select } else { transparent_black() })
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        if this.selected_group_members.contains(&uid) {
                                            this.selected_group_members.remove(&uid);
                                        } else {
                                            this.selected_group_members.insert(uid.clone());
                                        }
                                        cx.notify();
                                    }))
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .child(
                                        div()
                                            .flex()
                                            .items_center()
                                            .gap(px(8.))
                                            .child(pro_person_avatar(&nm, 26., false, None, cx))
                                            .child(div().text_size(px(13.)).text_color(p.ink).child(nm)),
                                    )
                                    .when(checked, |d| d.child(pro_icon(ProIcon::Check, 14., p.primary)))
                            })),
                    )
                    .child(
                        div()
                            .flex()
                            .justify_end()
                            .gap(px(8.))
                            .child(pro_btn("cg-cancel", tr(cx, "Cancel", "取消"), None, ProBtnStyle::Ghost, true, cx, |this, _, cx| {
                                this.modal = None;
                                cx.notify();
                            }))
                            .child(pro_btn("cg-submit", tr(cx, "Create group", "创建群聊"), Some(ProIcon::Check), ProBtnStyle::Primary, true, cx, |this, _, cx| {
                                let name = this.ed_group_name.read(cx).value().trim().to_string();
                                let gname = if name.is_empty() { "New Group".into() } else { name };
                                let mut mems: Vec<String> = this.selected_group_members.iter().cloned().collect();
                                if let Some(s) = &this.session
                                    && !mems.contains(&s.user_id) {
                                        mems.push(s.user_id.clone());
                                    }
                                if let Some(api) = this.api_client() {
                                    match api.create_group(&gname, &mems) {
                                        Ok(g) => {
                                            this.refresh_http_data(cx);
                                            this.open_or_create_conversation(g.group_id, 2, g.group_name, cx);
                                            this.notify_toast(tr(cx, "Group created", "群聊创建成功"), cx);
                                        }
                                        Err(e) => this.notify_toast(e, cx),
                                    }
                                }
                                cx.notify();
                            })),
                    )
                    .into_any_element();
                ("create-group", tr(cx, "Create group chat", "创建群聊").into(), 430., content)
            }

            ModalKind::ForwardMsg { msg_type, raw_content, preview } => {
                let convs = self.conversations.clone();
                let content = div()
                    .flex()
                    .flex_col()
                    .gap(px(10.))
                    .child(
                        div()
                            .px(px(10.))
                            .py(px(8.))
                            .rounded(px(8.))
                            .bg(p.tray)
                            .text_size(px(12.5))
                            .text_color(p.text)
                            .child(preview),
                    )
                    .child(
                        div()
                            .id("m-fwd-scroll")
                            .max_h(px(280.))
                            .overflow_y_scroll()
                            .flex()
                            .flex_col()
                            .gap(px(4.))
                            .children(convs.into_iter().map(|c| {
                                let k = c.key.clone();
                                let mt = msg_type.clone();
                                let rc = raw_content.clone();
                                div()
                                    .id(SharedString::from(format!("fwd-c-{}", c.key.id_str())))
                                    .px(px(10.))
                                    .py(px(8.))
                                    .rounded(px(8.))
                                    .cursor_pointer()
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.publish_message(&k, &mt, &rc, None, None, None, None, None, cx);
                                        this.modal = None;
                                        this.notify_toast(tr(cx, "Message forwarded", "消息已转发"), cx);
                                        cx.notify();
                                    }))
                                    .flex()
                                    .items_center()
                                    .gap(px(10.))
                                    .child(pro_person_avatar(&c.title, 28., c.key.channel_type == 2, None, cx))
                                    .child(div().text_size(px(13.)).text_color(p.strong).child(c.title))
                            })),
                    )
                    .into_any_element();
                ("forward", tr(cx, "Forward message", "转发消息").into(), 400., content)
            }

            ModalKind::ReadDetail { detail, .. } => {
                let content = div()
                    .flex()
                    .flex_col()
                    .gap(px(12.))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(10.))
                            .child(pro_badge(format!("{} {}", detail.read_count, tr(cx, "read", "已读")), ProTone::Green, true, cx))
                            .child(pro_badge(format!("{} {}", detail.unread_users.len(), tr(cx, "unread", "未读")), ProTone::Neutral, false, cx)),
                    )
                    .child(
                        div()
                            .flex()
                            .flex_col()
                            .gap(px(6.))
                            .child(div().text_size(px(12.)).font_weight(FontWeight::MEDIUM).text_color(p.text).child(tr(cx, "Read by", "已读成员")))
                            .children(detail.read_users.into_iter().map(|u| {
                                let nm = if !u.nickname.is_empty() { u.nickname } else { u.user_id };
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(8.))
                                    .child(pro_person_avatar(&nm, 24., false, None, cx))
                                    .child(div().text_size(px(13.)).text_color(p.ink).child(nm))
                            })),
                    )
                    .when(!detail.unread_users.is_empty(), |d| {
                        d.child(
                            div()
                                .flex()
                                .flex_col()
                                .gap(px(6.))
                                .child(div().text_size(px(12.)).font_weight(FontWeight::MEDIUM).text_color(p.muted).child(tr(cx, "Unread", "未读成员")))
                                .children(detail.unread_users.into_iter().map(|u| {
                                    let nm = if !u.nickname.is_empty() { u.nickname } else { u.user_id };
                                    div()
                                        .flex()
                                        .items_center()
                                        .gap(px(8.))
                                        .child(pro_person_avatar(&nm, 24., false, None, cx))
                                        .child(div().text_size(px(13.)).text_color(p.muted).child(nm))
                                })),
                        )
                    })
                    .into_any_element();
                ("read-detail", tr(cx, "Read receipt details", "消息已读详情").into(), 380., content)
            }

            ModalKind::RtcCall(room) => {
                let rid_ref = room.room_id.clone();
                let rid_hang = room.room_id.clone();
                let rtype_lbl = if room.room_type == 1 {
                    tr(cx, "Video Call Room", "视频通话房间")
                } else {
                    tr(cx, "Voice Call Room", "语音通话房间")
                };
                let content = div()
                    .flex()
                    .flex_col()
                    .items_center()
                    .gap(px(14.))
                    .child(pro_person_avatar(&room.peer_name, 56., false, None, cx))
                    .child(
                        div()
                            .flex()
                            .flex_col()
                            .items_center()
                            .gap(px(4.))
                            .child(div().text_size(px(16.)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(room.peer_name.clone()))
                            .child(pro_badge(format!("{} · {}", rtype_lbl, room.room_id), ProTone::Green, true, cx)),
                    )
                    .child(
                        div()
                            .w_full()
                            .p(px(10.))
                            .rounded(px(8.))
                            .bg(p.tray)
                            .flex()
                            .flex_col()
                            .gap(px(6.))
                            .child(div().text_size(px(12.)).text_color(p.muted).child(tr(cx, "Participants", "房间成员")))
                            .children(room.members.into_iter().map(|(_, nm, st)| {
                                div()
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .child(div().text_size(px(13.)).text_color(p.ink).child(nm))
                                    .child(pro_badge(
                                        if st == 2 { tr(cx, "Joined", "已加入") } else { tr(cx, "Ringing", "呼叫中") },
                                        if st == 2 { ProTone::Green } else { ProTone::Amber },
                                        true,
                                        cx,
                                    ))
                            })),
                    )
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(10.))
                            .child(pro_btn("rtc-refresh", tr(cx, "Refresh", "刷新状态"), Some(ProIcon::Refresh), ProBtnStyle::Secondary, true, cx, move |this, _, _| {
                                if let Some(ws) = &this.ws {
                                    ws.query(format!("rtc_qry:{rid_ref}"), "rtc_qry", &rid_ref, Vec::new());
                                }
                            }))
                            .child(pro_btn("rtc-hangup", tr(cx, "Hang up", "挂断通话"), Some(ProIcon::Close), ProBtnStyle::Danger, false, cx, move |this, _, cx| {
                                if let Some(ws) = &this.ws {
                                    ws.query("rtc_hangup", "rtc_hangup", &rid_hang, Vec::new());
                                }
                                this.modal = None;
                                this.notify_toast(tr(cx, "Call ended", "已挂断通话"), cx);
                                cx.notify();
                            })),
                    )
                    .into_any_element();
                ("rtc-call", rtype_lbl.into(), 380., content)
            }

            ModalKind::CommandPalette => {
                let q = self.ed_cmd.read(cx).value().trim().to_lowercase();
                let convs: Vec<_> = self
                    .conversations
                    .iter()
                    .filter(|c| q.is_empty() || c.title.to_lowercase().contains(&q))
                    .take(6)
                    .cloned()
                    .collect();
                let content = div()
                    .flex()
                    .flex_col()
                    .gap(px(10.))
                    .child(editor_box(
                        &self.ed_cmd,
                        38.,
                        Some(ProIcon::Search),
                        p.panel,
                        p.line_strong,
                        p.muted,
                    ))
                    .child(
                        div()
                            .flex()
                            .flex_col()
                            .gap(px(3.))
                            .children(convs.into_iter().map(|c| {
                                let k = c.key.clone();
                                div()
                                    .id(SharedString::from(format!("cmd-c-{}", c.key.id_str())))
                                    .px(px(10.))
                                    .py(px(7.))
                                    .rounded(px(7.))
                                    .cursor_pointer()
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.nav = NavSection::Chats;
                                        this.modal = None;
                                        this.select_conversation(k.clone(), cx);
                                    }))
                                    .flex()
                                    .items_center()
                                    .gap(px(8.))
                                    .child(pro_person_avatar(&c.title, 22., c.key.channel_type == 2, None, cx))
                                    .child(div().text_size(px(13.)).text_color(p.strong).child(c.title))
                            }))
                            .child(
                                div()
                                    .id("cmd-toggle-theme")
                                    .px(px(10.))
                                    .py(px(7.))
                                    .rounded(px(7.))
                                    .cursor_pointer()
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        toggle_theme_mode(cx);
                                        this.modal = None;
                                        cx.notify();
                                    }))
                                    .flex()
                                    .items_center()
                                    .gap(px(8.))
                                    .child(pro_icon(ProIcon::Sliders, 14., p.muted))
                                    .child(div().text_size(px(13.)).text_color(p.ink).child(tr(cx, "Toggle Light / Dark theme", "切换明暗主题"))),
                            )
                            .child(
                                div()
                                    .id("cmd-toggle-lang")
                                    .px(px(10.))
                                    .py(px(7.))
                                    .rounded(px(7.))
                                    .cursor_pointer()
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(|this, _, w, cx| {
                                        this.switch_language(w, cx);
                                        this.modal = None;
                                        cx.notify();
                                    }))
                                    .flex()
                                    .items_center()
                                    .gap(px(8.))
                                    .child(pro_icon(ProIcon::Globe, 14., p.muted))
                                    .child(div().text_size(px(13.)).text_color(p.ink).child(tr(cx, "Switch Chinese / English", "切换中英文界面"))),
                            )
                            .child(
                                div()
                                    .id("cmd-open-settings")
                                    .px(px(10.))
                                    .py(px(7.))
                                    .rounded(px(7.))
                                    .cursor_pointer()
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.nav = NavSection::Settings;
                                        this.modal = None;
                                        cx.notify();
                                    }))
                                    .flex()
                                    .items_center()
                                    .gap(px(8.))
                                    .child(pro_icon(ProIcon::Settings, 14., p.muted))
                                    .child(div().text_size(px(13.)).text_color(p.ink).child(tr(cx, "Open Settings", "打开设置"))),
                            ),
                    )
                    .into_any_element();
                ("cmd-k", tr(cx, "Quick Jump (⌘K)", "快捷命令面板 (⌘K)").into(), 460., content)
            }

            ModalKind::CreateTag => {
                let content = div()
                    .flex()
                    .flex_col()
                    .gap(px(12.))
                    .child(editor_box(
                        &self.ed_tag_name,
                        36.,
                        None,
                        p.panel,
                        p.line_strong,
                        p.muted,
                    ))
                    .child(
                        div()
                            .flex()
                            .justify_end()
                            .gap(px(8.))
                            .child(pro_btn("tag-cancel", tr(cx, "Cancel", "取消"), None, ProBtnStyle::Ghost, true, cx, |this, _, cx| {
                                this.modal = None;
                                cx.notify();
                            }))
                            .child(pro_btn("tag-ok", tr(cx, "Create", "创建标签"), Some(ProIcon::Check), ProBtnStyle::Primary, true, cx, |this, _, cx| {
                                let name = this.ed_tag_name.read(cx).value().trim().to_string();
                                if !name.is_empty() {
                                    let tid = format!("t{}", chrono::Utc::now().timestamp_millis());
                                    if let Some(ws) = &this.ws {
                                        ws.query("create_tag", "create_user_conver_tags", "", pb::enc_user_conver_tag(&tid, &name));
                                    }
                                    this.user_tags.push(pb::ConverTagPb { tag: tid, tag_name: name });
                                    this.modal = None;
                                    this.notify_toast(tr(cx, "Tag created", "标签已创建"), cx);
                                }
                                cx.notify();
                            })),
                    )
                    .into_any_element();
                ("create-tag", tr(cx, "New conversation tag", "新建会话标签").into(), 380., content)
            }

            ModalKind::InviteGroup { group_id } => {
                let friends = self.friends.clone();
                let selected = self.selected_group_members.clone();
                let gid_submit = group_id.clone();
                let content = div()
                    .flex()
                    .flex_col()
                    .gap(px(12.))
                    .child(
                        div()
                            .id("m-inv-scroll")
                            .max_h(px(240.))
                            .overflow_y_scroll()
                            .flex()
                            .flex_col()
                            .gap(px(4.))
                            .children(friends.into_iter().map(|u| {
                                let nm = if !u.nickname.is_empty() { u.nickname.clone() } else { u.user_id.clone() };
                                let checked = selected.contains(&u.user_id);
                                let uid = u.user_id.clone();
                                div()
                                    .id(SharedString::from(format!("inv-u-{}", u.user_id)))
                                    .px(px(10.))
                                    .py(px(7.))
                                    .rounded(px(8.))
                                    .cursor_pointer()
                                    .bg(if checked { p.select } else { transparent_black() })
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        if this.selected_group_members.contains(&uid) {
                                            this.selected_group_members.remove(&uid);
                                        } else {
                                            this.selected_group_members.insert(uid.clone());
                                        }
                                        cx.notify();
                                    }))
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .child(
                                        div()
                                            .flex()
                                            .items_center()
                                            .gap(px(8.))
                                            .child(pro_person_avatar(&nm, 26., false, None, cx))
                                            .child(div().text_size(px(13.)).text_color(p.ink).child(nm)),
                                    )
                                    .when(checked, |d| d.child(pro_icon(ProIcon::Check, 14., p.primary)))
                            })),
                    )
                    .child(
                        div()
                            .flex()
                            .justify_end()
                            .gap(px(8.))
                            .child(pro_btn("inv-cancel", tr(cx, "Cancel", "取消"), None, ProBtnStyle::Ghost, true, cx, |this, _, cx| {
                                this.modal = None;
                                cx.notify();
                            }))
                            .child(pro_btn("inv-ok", tr(cx, "Invite", "邀请入群"), Some(ProIcon::Check), ProBtnStyle::Primary, true, cx, move |this, _, cx| {
                                let mems: Vec<String> = this.selected_group_members.iter().cloned().collect();
                                if !mems.is_empty()
                                    && let Some(api) = this.api_client() {
                                        match api.invite_group_members(&gid_submit, &mems) {
                                            Ok(()) => {
                                                let k = crate::model::ConvKey::new(&gid_submit, 2);
                                                this.load_conversation_details(&k);
                                                this.modal = None;
                                                this.notify_toast(tr(cx, "Members invited", "已邀请成员入群"), cx);
                                            }
                                            Err(e) => this.notify_toast(e, cx),
                                        }
                                    }
                                cx.notify();
                            })),
                    )
                    .into_any_element();
                ("invite-group", tr(cx, "Invite members to group", "邀请好友加入群聊").into(), 400., content)
            }
        };

        let dialog = div()
            .w(px(width))
            .p(px(20.))
            .rounded(px(12.))
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .shadow(pro_card_shadow(dark))
            .flex()
            .flex_col()
            .gap(px(14.))
            .on_mouse_down(MouseButton::Left, |_, _, cx| {
                cx.stop_propagation();
            })
            .child(
                div()
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(div().text_size(px(15.)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).child(title))
                    .child(pro_icon_btn("modal-close", "Close modal", ProIcon::Close, 26., false, cx, |this, _, cx| {
                        this.modal = None;
                        cx.notify();
                    })),
            )
            .child(body);

        div()
            .id("modal-backdrop")
            .size_full()
            .on_mouse_down(MouseButton::Left, cx.listener(|this, _, _, cx| {
                this.modal = None;
                cx.notify();
            }))
            .child(pro_modal_appear("kchat-modal", step_key, 0.36, dialog))
    }
}
