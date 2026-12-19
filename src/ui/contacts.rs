//! Contacts directory view: Friends, Groups, Online Presence, and User Search / Add Friend.

use super::{KChatApp, editor_box};
use crate::{
    model::{ContactsTab, ModalKind},
    theme::tr,
};
use gpui::{prelude::*, *};
use kui::{
    components::pro_chrome::{
        ProBtnStyle, ProPalette, ProPresence, pro_btn, pro_empty_state, pro_mark_selected,
        pro_person_avatar, pro_pill_indicator, pro_selection_sensor, pro_view_transition_fill,
    },
    primitives::pro_icons::ProIcon,
};

impl KChatApp {
    pub fn render_contacts_view(&mut self, _w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let sensor = pro_selection_sensor();
        let tab_key = match self.contacts_tab {
            ContactsTab::Friends => "friends",
            ContactsTab::Groups => "groups",
            ContactsTab::SearchAdd => "search",
        };
        let tabs = [
            (ContactsTab::Friends, "friends", format!("{} ({})", tr(cx, "Friends", "好友"), self.friends.len())),
            (ContactsTab::Groups, "groups", format!("{} ({})", tr(cx, "Groups", "群组"), self.groups.len())),
            (ContactsTab::SearchAdd, "search", tr(cx, "Find & Add", "查找添加").to_string()),
        ];

        let tab_body: AnyElement = match self.contacts_tab {
            ContactsTab::Friends => {
                let friends = self.friends.clone();
                div()
                    .id("contacts-friends-scroll")
                    .size_full()
                    .overflow_y_scroll()
                    .p(px(20.))
                    .flex()
                    .flex_col()
                    .gap(px(8.))
                    .when(friends.is_empty(), |d| {
                        d.child(pro_empty_state(
                            ProIcon::Users,
                            tr(cx, "No friends yet", "暂无好友"),
                            tr(cx, "Switch to Find & Add to search and add contacts", "切换到「查找添加」搜索并添加好友"),
                            None,
                            cx,
                        ))
                    })
                    .children(friends.into_iter().map(|u| {
                        let title = if !u.display_name.is_empty() {
                            u.display_name.clone()
                        } else if !u.nickname.is_empty() {
                            u.nickname.clone()
                        } else {
                            u.user_id.clone()
                        };
                        let online = self.online_map.get(&u.user_id).copied().unwrap_or(false);
                        let uid_chat = u.user_id.clone();
                        let title_chat = title.clone();
                        let uid_del = u.user_id.clone();

                        div()
                            .px(px(14.))
                            .py(px(10.))
                            .rounded(px(9.))
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(12.))
                                    .child(pro_person_avatar(
                                        &title,
                                        36.,
                                        false,
                                        if online { Some(ProPresence::Online) } else { None },
                                        cx,
                                    ))
                                    .child(
                                        div()
                                            .flex()
                                            .flex_col()
                                            .child(div().text_size(px(14.)).font_weight(FontWeight::MEDIUM).text_color(p.strong).child(title))
                                            .child(div().text_size(px(12.)).text_color(if online { p.green_ink } else { p.muted }).child(format!(
                                                "{} · {}",
                                                u.user_id,
                                                if online { tr(cx, "Online", "在线") } else { tr(cx, "Offline", "离线") }
                                            ))),
                                    ),
                            )
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(6.))
                                    .child(pro_btn(
                                        SharedString::from(format!("f-chat-{}", u.user_id)),
                                        tr(cx, "Message", "发消息"),
                                        Some(ProIcon::Thread),
                                        ProBtnStyle::Primary,
                                        true,
                                        cx,
                                        move |this, _, cx| {
                                            this.open_or_create_conversation(uid_chat.clone(), 1, title_chat.clone(), cx);
                                        },
                                    ))
                                    .child(pro_btn(
                                        SharedString::from(format!("f-del-{}", u.user_id)),
                                        tr(cx, "Remove", "删除"),
                                        None,
                                        ProBtnStyle::Danger,
                                        true,
                                        cx,
                                        move |this, _, cx| {
                                            if let Some(api) = this.api_client()
                                                && api.delete_friend(&uid_del).is_ok() {
                                                    this.friends.retain(|x| x.user_id != uid_del);
                                                    this.notify_toast(tr(cx, "Friend removed", "已删除好友"), cx);
                                                }
                                            cx.notify();
                                        },
                                    )),
                            )
                    }))
                    .into_any_element()
            }
            ContactsTab::Groups => {
                let groups = self.groups.clone();
                div()
                    .id("contacts-groups-scroll")
                    .size_full()
                    .overflow_y_scroll()
                    .p(px(20.))
                    .flex()
                    .flex_col()
                    .gap(px(8.))
                    .when(groups.is_empty(), |d| {
                        d.child(pro_empty_state(
                            ProIcon::Users,
                            tr(cx, "No groups yet", "暂未加入群组"),
                            tr(cx, "Create a new group chat to collaborate with multiple members", "点击右上角「创建群聊」新建群组"),
                            None,
                            cx,
                        ))
                    })
                    .children(groups.into_iter().map(|g| {
                        let gid = g.group_id.clone();
                        let gname = g.group_name.clone();
                        div()
                            .px(px(14.))
                            .py(px(10.))
                            .rounded(px(9.))
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(12.))
                                    .child(pro_person_avatar(&g.group_name, 36., true, None, cx))
                                    .child(
                                        div()
                                            .flex()
                                            .flex_col()
                                            .child(div().text_size(px(14.)).font_weight(FontWeight::MEDIUM).text_color(p.strong).child(g.group_name.clone()))
                                            .child(div().text_size(px(12.)).text_color(p.muted).child(format!(
                                                "{} · {} {}",
                                                g.group_id,
                                                g.member_count,
                                                tr(cx, "members", "人")
                                            ))),
                                    ),
                            )
                            .child(pro_btn(
                                SharedString::from(format!("g-open-{}", g.group_id)),
                                tr(cx, "Open chat", "进入群聊"),
                                Some(ProIcon::ArrowRight),
                                ProBtnStyle::Primary,
                                true,
                                cx,
                                move |this, _, cx| {
                                    this.open_or_create_conversation(gid.clone(), 2, gname.clone(), cx);
                                },
                            ))
                    }))
                    .into_any_element()
            }
            ContactsTab::SearchAdd => {
                let results = self.search_users_result.clone();
                div()
                    .id("contacts-search-scroll")
                    .size_full()
                    .overflow_y_scroll()
                    .p(px(20.))
                    .flex()
                    .flex_col()
                    .gap(px(12.))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(8.))
                            .child(
                                div().flex_1().min_w_0().child(editor_box(
                                    &self.ed_user_search,
                                    36.,
                                    Some(ProIcon::Search),
                                    p.card,
                                    p.line_strong,
                                    p.muted,
                                )),
                            )
                            .child(pro_btn(
                                "btn-search-users",
                                tr(cx, "Search", "搜索用户"),
                                Some(ProIcon::Search),
                                ProBtnStyle::Primary,
                                false,
                                cx,
                                |this, w, cx| {
                                    this.do_search_users(w, cx);
                                },
                            )),
                    )
                    .when(results.is_empty(), |d| {
                        d.child(pro_empty_state(
                            ProIcon::User,
                            tr(cx, "Find people in your organization", "搜索组织内的成员"),
                            tr(cx, "Leave empty and click Search to list registered users", "输入关键词或留空点击搜索以查看已注册用户"),
                            None,
                            cx,
                        ))
                    })
                    .children(results.into_iter().map(|u| {
                        let nm = if !u.nickname.is_empty() { u.nickname.clone() } else { u.user_id.clone() };
                        let is_friend = self.friends.iter().any(|f| f.user_id == u.user_id);
                        let uid_add = u.user_id.clone();
                        let uid_chat = u.user_id.clone();
                        let nm_chat = nm.clone();

                        div()
                            .px(px(14.))
                            .py(px(10.))
                            .rounded(px(9.))
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(12.))
                                    .child(pro_person_avatar(&nm, 34., false, None, cx))
                                    .child(
                                        div()
                                            .flex()
                                            .flex_col()
                                            .child(div().text_size(px(13.5)).font_weight(FontWeight::MEDIUM).text_color(p.strong).child(nm))
                                            .child(div().text_size(px(12.)).text_color(p.muted).child(u.user_id.clone())),
                                    ),
                            )
                            .child(if is_friend {
                                pro_btn(
                                    SharedString::from(format!("su-chat-{}", u.user_id)),
                                    tr(cx, "Chat", "发消息"),
                                    Some(ProIcon::Thread),
                                    ProBtnStyle::Secondary,
                                    true,
                                    cx,
                                    move |this, _, cx| {
                                        this.open_or_create_conversation(uid_chat.clone(), 1, nm_chat.clone(), cx);
                                    },
                                )
                            } else {
                                pro_btn(
                                    SharedString::from(format!("su-add-{}", u.user_id)),
                                    tr(cx, "Add friend", "加为好友"),
                                    Some(ProIcon::Plus),
                                    ProBtnStyle::Primary,
                                    true,
                                    cx,
                                    move |this, _, cx| {
                                        if let Some(api) = this.api_client()
                                            && api.apply_friend(&uid_add).is_ok() {
                                                this.refresh_http_data(cx);
                                                this.notify_toast(tr(cx, "Friend added", "已添加好友"), cx);
                                            }
                                        cx.notify();
                                    },
                                )
                            })
                    }))
                    .into_any_element()
            }
        };

        div()
            .size_full()
            .flex()
            .flex_col()
            // Contacts Header
            .child(
                div()
                    .h(px(58.))
                    .px(px(20.))
                    .border_b_1()
                    .border_color(p.line)
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(16.))
                            .child(
                                div()
                                    .text_size(px(16.))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(p.strong)
                                    .child(tr(cx, "Contacts", "通讯录")),
                            )
                            .child(
                                div()
                                    .relative()
                                    .p(px(3.))
                                    .rounded(px(8.))
                                    .bg(p.tray)
                                    .border_1()
                                    .border_color(p.line)
                                    .flex()
                                    .gap(px(2.))
                                    .child(pro_pill_indicator(
                                        "contacts-tab-pill",
                                        tab_key,
                                        sensor.clone(),
                                        6.,
                                        p.card,
                                        Some(p.line),
                                        false,
                                    ))
                                    .children(tabs.into_iter().map(|(tb, k, lbl)| {
                                        let sel = self.contacts_tab == tb;
                                        div()
                                            .id(SharedString::from(format!("ctab-{k}")))
                                            .px(px(12.))
                                            .h(px(26.))
                                            .relative()
                                            .rounded(px(6.))
                                            .cursor_pointer()
                                            .flex()
                                            .items_center()
                                            .text_size(px(12.5))
                                            .font_weight(if sel { FontWeight::MEDIUM } else { FontWeight::NORMAL })
                                            .text_color(if sel { p.strong } else { p.muted })
                                            .on_click(cx.listener(move |this, _, w, cx| {
                                                this.contacts_tab = tb;
                                                if tb == ContactsTab::SearchAdd {
                                                    this.do_search_users(w, cx);
                                                }
                                                cx.notify();
                                            }))
                                            .when(sel, |d| d.child(pro_mark_selected(&sensor)))
                                            .child(lbl)
                                    })),
                            ),
                    )
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(8.))
                            .child(pro_btn(
                                "ct-refresh",
                                tr(cx, "Refresh", "刷新"),
                                Some(ProIcon::Refresh),
                                ProBtnStyle::Secondary,
                                true,
                                cx,
                                |this, _, cx| {
                                    this.refresh_http_data(cx);
                                    this.notify_toast(tr(cx, "Contacts refreshed", "通讯录已刷新"), cx);
                                },
                            ))
                            .child(pro_btn(
                                "ct-create-grp",
                                tr(cx, "New group", "创建群聊"),
                                Some(ProIcon::Plus),
                                ProBtnStyle::Primary,
                                true,
                                cx,
                                |this, w, cx| {
                                    this.selected_group_members.clear();
                                    this.ed_group_name.update(cx, |e, cx| e.set_value("", w, cx));
                                    this.modal = Some(ModalKind::CreateGroup);
                                    cx.notify();
                                },
                            )),
                    ),
            )
            .child(
                div()
                    .flex_1()
                    .min_h_0()
                    .child(pro_view_transition_fill("contacts-body-tx", tab_key, tab_body)),
            )
    }
}
