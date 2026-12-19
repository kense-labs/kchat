//! Three-column KUI Chat Workspace: Conversation List + Real-time Message Thread + Collapsible Inspector Drawer.

use super::{KChatApp, editor_box};
use crate::{
    model::{
        ChatMessage, ConvFilter, ConvKey, ModalKind, format_bytes, format_time_short, quick_emojis,
    },
    pb,
    theme::tr,
};
use gpui::{prelude::*, *};
use kui::{
    components::pro_chrome::{
        ProBtnStyle, ProPalette, ProPresence, ProTone, pro_badge, pro_btn, pro_card_shadow,
        pro_empty_state, pro_fold, pro_icon_btn, pro_mark_selected, pro_person_avatar,
        pro_pill_indicator, pro_popover_presence, pro_presence, pro_rolling_number,
        pro_selection_sensor, pro_switch, pro_view_transition_fill,
    },
    primitives::pro_icons::{ProIcon, pro_icon},
};

impl KChatApp {
    pub fn render_chats_view(&mut self, w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .size_full()
            .flex()
            .child(self.render_conv_sidebar(cx))
            .child(self.render_chat_stage(w, cx))
            .child(self.render_inspector_drawer(cx))
    }

    fn render_conv_sidebar(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let filter_sensor = pro_selection_sensor();
        let filter_key = match self.conv_filter {
            ConvFilter::All => "all",
            ConvFilter::Unread => "unread",
            ConvFilter::Groups => "groups",
            ConvFilter::Pinned => "pinned",
        };
        let search_q = self.ed_conv_search.read(cx).value().trim().to_lowercase();

        let filtered: Vec<_> = self
            .conversations
            .iter()
            .filter(|c| {
                if !search_q.is_empty()
                    && !c.title.to_lowercase().contains(&search_q)
                    && !c.preview.to_lowercase().contains(&search_q)
                    && !c.key.target_id.to_lowercase().contains(&search_q)
                {
                    return false;
                }
                if let Some(tag) = &self.active_tag_filter
                    && !c.tags.contains(tag) {
                        return false;
                    }
                match self.conv_filter {
                    ConvFilter::All => true,
                    ConvFilter::Unread => c.unread_count > 0 || c.unread_tag,
                    ConvFilter::Groups => c.key.channel_type == 2,
                    ConvFilter::Pinned => c.is_top,
                }
            })
            .cloned()
            .collect();

        let tabs: [(ConvFilter, &str, &str); 4] = [
            (ConvFilter::All, "all", tr(cx, "All", "全部")),
            (ConvFilter::Unread, "unread", tr(cx, "Unread", "未读")),
            (ConvFilter::Groups, "groups", tr(cx, "Groups", "群聊")),
            (ConvFilter::Pinned, "pinned", tr(cx, "Pinned", "置顶")),
        ];

        div()
            .w(px(286.))
            .h_full()
            .flex_none()
            .bg(p.side_tint)
            .border_r_1()
            .border_color(p.line)
            .flex()
            .flex_col()
            // Sidebar header + New Chat / Create Group buttons
            .child(
                div()
                    .px(px(14.))
                    .pt(px(12.))
                    .pb(px(8.))
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(
                        div()
                            .text_size(px(15.))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(p.strong)
                            .child(tr(cx, "Messages", "消息")),
                    )
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(4.))
                            .child(pro_icon_btn(
                                "btn-new-chat",
                                "New chat",
                                ProIcon::NewChat,
                                28.,
                                false,
                                cx,
                                |this, _, cx| {
                                    this.refresh_http_data(cx);
                                    this.modal = Some(ModalKind::NewChat);
                                    cx.notify();
                                },
                            ))
                            .child(pro_icon_btn(
                                "btn-new-group",
                                "Create group",
                                ProIcon::Plus,
                                28.,
                                false,
                                cx,
                                |this, w, cx| {
                                    this.refresh_http_data(cx);
                                    this.selected_group_members.clear();
                                    this.ed_group_name.update(cx, |e, cx| e.set_value("", w, cx));
                                    this.modal = Some(ModalKind::CreateGroup);
                                    cx.notify();
                                },
                            )),
                    ),
            )
            // Search input
            .child(
                div()
                    .px(px(12.))
                    .pb(px(8.))
                    .child(editor_box(
                        &self.ed_conv_search,
                        32.,
                        Some(ProIcon::Search),
                        p.panel,
                        p.line,
                        p.muted,
                    )),
            )
            // Sliding pill filter strip
            .child(
                div()
                    .px(px(12.))
                    .pb(px(8.))
                    .child(
                        div()
                            .relative()
                            .p(px(2.))
                            .rounded(px(8.))
                            .bg(p.tray)
                            .border_1()
                            .border_color(p.line)
                            .flex()
                            .gap(px(2.))
                            .child(pro_pill_indicator(
                                "conv-filter-pill",
                                filter_key,
                                filter_sensor.clone(),
                                6.,
                                p.card,
                                Some(p.line),
                                false,
                            ))
                            .children(tabs.into_iter().map(|(flt, k, lbl)| {
                                let sel = self.conv_filter == flt;
                                div()
                                    .id(SharedString::from(format!("cflt-{k}")))
                                    .flex_1()
                                    .h(px(24.))
                                    .relative()
                                    .rounded(px(6.))
                                    .cursor_pointer()
                                    .flex()
                                    .items_center()
                                    .justify_center()
                                    .text_size(px(11.5))
                                    .font_weight(if sel { FontWeight::MEDIUM } else { FontWeight::NORMAL })
                                    .text_color(if sel { p.strong } else { p.muted })
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.conv_filter = flt;
                                        cx.notify();
                                    }))
                                    .when(sel, |d| d.child(pro_mark_selected(&filter_sensor)))
                                    .child(lbl)
                            })),
                    ),
            )
            // Optional user conversation tag pills
            .when(!self.user_tags.is_empty(), |d| {
                let tags = self.user_tags.clone();
                let active_t = self.active_tag_filter.clone();
                d.child(
                    div()
                        .px(px(12.))
                        .pb(px(8.))
                        .flex()
                        .flex_wrap()
                        .gap(px(4.))
                        .children(tags.into_iter().map(|tg| {
                            let is_on = active_t.as_deref() == Some(tg.tag.as_str());
                            let t_id = tg.tag.clone();
                            div()
                                .id(SharedString::from(format!("tag-flt-{}", tg.tag)))
                                .px(px(8.))
                                .py(px(2.))
                                .rounded_full()
                                .cursor_pointer()
                                .bg(if is_on { p.primary } else { p.chip })
                                .text_color(if is_on { p.on_primary } else { p.text })
                                .text_size(px(11.))
                                .on_click(cx.listener(move |this, _, _, cx| {
                                    if this.active_tag_filter.as_deref() == Some(t_id.as_str()) {
                                        this.active_tag_filter = None;
                                    } else {
                                        this.active_tag_filter = Some(t_id.clone());
                                    }
                                    cx.notify();
                                }))
                                .child(format!("#{}", tg.tag_name))
                        })),
                )
            })
            // Conversation list
            .child(
                div()
                    .id("conv-list-scroll")
                    .track_scroll(&self.conv_scroll)
                    .flex_1()
                    .min_h_0()
                    .overflow_y_scroll()
                    .px(px(8.))
                    .pb(px(10.))
                    .flex()
                    .flex_col()
                    .gap(px(2.))
                    .when(filtered.is_empty(), |d| {
                        d.child(pro_empty_state(
                            ProIcon::Thread,
                            tr(cx, "No conversations", "暂无会话"),
                            tr(cx, "Start a chat from Contacts or press +", "点击右上角发起新聊天或创建群聊"),
                            None,
                            cx,
                        ))
                    })
                    .children(filtered.into_iter().map(|conv| {
                        let is_sel = self.active_conv.as_ref() == Some(&conv.key);
                        let key = conv.key.clone();
                        let online = conv.key.channel_type == 1
                            && self.online_map.get(&conv.key.target_id).copied().unwrap_or(false);
                        let presence = if online { Some(ProPresence::Online) } else { None };
                        let time_str = format_time_short(conv.sort_time);
                        let preview = if conv.preview.is_empty() {
                            if conv.key.channel_type == 2 {
                                tr(cx, "Group chat", "群聊会话").to_string()
                            } else {
                                tr(cx, "No messages yet", "暂无消息").to_string()
                            }
                        } else {
                            conv.preview.clone()
                        };

                        div()
                            .id(SharedString::from(format!("conv-row-{}", conv.key.id_str())))
                            .px(px(10.))
                            .py(px(9.))
                            .rounded(px(8.))
                            .cursor_pointer()
                            .bg(if is_sel { p.select } else { transparent_black() })
                            .hover(|s| s.bg(if is_sel { p.select } else { p.hover }))
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.select_conversation(key.clone(), cx);
                            }))
                            .flex()
                            .items_center()
                            .gap(px(10.))
                            .child(pro_person_avatar(
                                &conv.title,
                                38.,
                                conv.key.channel_type == 2,
                                presence,
                                cx,
                            ))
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
                                            .justify_between()
                                            .gap(px(6.))
                                            .child(
                                                div()
                                                    .flex_1()
                                                    .min_w_0()
                                                    .flex()
                                                    .items_center()
                                                    .gap(px(4.))
                                                    .child(
                                                        div()
                                                            .text_size(px(13.5))
                                                            .font_weight(FontWeight::MEDIUM)
                                                            .text_color(p.strong)
                                                            .truncate()
                                                            .child(conv.title.clone()),
                                                    )
                                                    .when(conv.is_top, |d| d.child(pro_icon(ProIcon::Pin, 11., p.muted)))
                                                    .when(conv.undisturb, |d| d.child(pro_icon(ProIcon::Bell, 11., p.faint))),
                                            )
                                            .child(
                                                div()
                                                    .text_size(px(11.))
                                                    .text_color(p.muted)
                                                    .flex_none()
                                                    .child(time_str),
                                            ),
                                    )
                                    .child(
                                        div()
                                            .flex()
                                            .items_center()
                                            .justify_between()
                                            .gap(px(6.))
                                            .child(
                                                div()
                                                    .flex_1()
                                                    .min_w_0()
                                                    .text_size(px(12.))
                                                    .text_color(p.muted)
                                                    .truncate()
                                                    .child(preview),
                                            )
                                            .when(conv.unread_count > 0 || conv.unread_tag, |d| {
                                                let n = conv.unread_count.max(1);
                                                d.child(
                                                    div()
                                                        .min_w(px(18.))
                                                        .h(px(18.))
                                                        .px(px(5.))
                                                        .rounded_full()
                                                        .bg(if conv.undisturb { p.chip_hover } else { p.primary })
                                                        .flex()
                                                        .items_center()
                                                        .justify_center()
                                                        .child(pro_rolling_number(
                                                            SharedString::from(format!("conv-unr-{}", conv.key.id_str())),
                                                            n.min(99) as f64,
                                                            0,
                                                            "",
                                                            if n > 99 { "+" } else { "" },
                                                            10.5,
                                                            FontWeight::SEMIBOLD,
                                                            if conv.undisturb { p.muted } else { p.on_primary },
                                                        )),
                                                )
                                            }),
                                    ),
                            )
                    })),
            )
    }

    fn render_chat_stage(&mut self, w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let Some(active_key) = self.active_conv.clone() else {
            return div()
                .flex_1()
                .min_w_0()
                .h_full()
                .flex()
                .items_center()
                .justify_center()
                .child(pro_empty_state(
                    ProIcon::Thread,
                    tr(cx, "Select a conversation", "选择一个会话开始聊天"),
                    tr(cx, "Real-time messaging powered by pure-K im-server & KUI", "基于纯 K 语言 im-server 实时通信 · 按 ⌘K 快速跳转"),
                    None,
                    cx,
                ))
                .into_any_element();
        };

        let conv = self
            .conversations
            .iter()
            .find(|c| c.key == active_key)
            .cloned();
        let title = conv
            .as_ref()
            .map(|c| c.title.clone())
            .unwrap_or_else(|| active_key.target_id.clone());
        let is_group = active_key.channel_type == 2;
        let peer_online = !is_group
            && self.online_map.get(&active_key.target_id).copied().unwrap_or(false);
        let subtitle = if is_group {
            let cnt = self
                .active_group_detail
                .as_ref()
                .map(|g| g.members.len())
                .unwrap_or_else(|| conv.as_ref().map(|c| c.member_count as usize).unwrap_or(0));
            format!("{} {}", cnt, tr(cx, "members", "位成员"))
        } else if peer_online {
            tr(cx, "Online", "在线").to_string()
        } else {
            tr(cx, "Offline", "离线").to_string()
        };

        let pinned = self.pinned_msgs.get(&active_key).cloned();
        let msg_search_q = if self.msg_search_open {
            self.ed_msg_search.read(cx).value().trim().to_lowercase()
        } else {
            String::new()
        };
        let all_msgs = self.messages.get(&active_key).cloned().unwrap_or_default();
        let msgs: Vec<ChatMessage> = if msg_search_q.is_empty() {
            all_msgs
        } else {
            all_msgs
                .into_iter()
                .filter(|m| m.text.to_lowercase().contains(&msg_search_q) || m.sender_name.to_lowercase().contains(&msg_search_q))
                .collect()
        };

        if msgs.len() != self.prev_msg_len {
            self.msg_scroll.scroll_to_bottom();
            self.prev_msg_len = msgs.len();
        }

        let msg_elements: Vec<AnyElement> = msgs
            .into_iter()
            .enumerate()
            .map(|(idx, m)| self.render_message_bubble(idx, m, &active_key, cx).into_any_element())
            .collect();
        let msgs_empty = msg_elements.is_empty();

        let thread_content = div()
            .size_full()
            .flex()
            .flex_col()
            // Chat Header
            .child(
                div()
                    .h(px(56.))
                    .px(px(18.))
                    .flex_none()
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
                            .child(pro_person_avatar(
                                &title,
                                32.,
                                is_group,
                                if peer_online { Some(ProPresence::Online) } else { None },
                                cx,
                            ))
                            .child(
                                div()
                                    .flex()
                                    .flex_col()
                                    .child(
                                        div()
                                            .flex()
                                            .items_center()
                                            .gap(px(6.))
                                            .child(
                                                div()
                                                    .text_size(px(14.5))
                                                    .font_weight(FontWeight::SEMIBOLD)
                                                    .text_color(p.strong)
                                                    .child(title.clone()),
                                            )
                                            .when(is_group, |d| {
                                                d.child(pro_badge(tr(cx, "Group", "群聊"), ProTone::Neutral, false, cx))
                                            }),
                                    )
                                    .child(
                                        div()
                                            .text_size(px(11.5))
                                            .text_color(if peer_online { p.green_ink } else { p.muted })
                                            .child(subtitle),
                                    ),
                            ),
                    )
                    // Header Actions: Search in Chat, Audio Call, Video Call, Inspector Drawer
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(4.))
                            .child(pro_icon_btn(
                                "hdr-search-msg",
                                "Search messages",
                                ProIcon::Search,
                                30.,
                                self.msg_search_open,
                                cx,
                                |this, w, cx| {
                                    this.msg_search_open = !this.msg_search_open;
                                    if this.msg_search_open {
                                        this.ed_msg_search.update(cx, |e, cx| e.focus(w, cx));
                                    } else {
                                        this.ed_msg_search.update(cx, |e, cx| e.set_value("", w, cx));
                                    }
                                    cx.notify();
                                },
                            ))
                            .child(pro_icon_btn(
                                "hdr-audio-call",
                                "Voice call",
                                ProIcon::Mic,
                                30.,
                                false,
                                cx,
                                |this, _, cx| {
                                    this.start_rtc_call(0, cx);
                                },
                            ))
                            .child(pro_icon_btn(
                                "hdr-video-call",
                                "Video call",
                                ProIcon::Play,
                                30.,
                                false,
                                cx,
                                |this, _, cx| {
                                    this.start_rtc_call(1, cx);
                                },
                            ))
                            .child(pro_icon_btn(
                                "hdr-inspector",
                                "Conversation details",
                                ProIcon::SidebarRight,
                                30.,
                                self.inspector_open,
                                cx,
                                |this, _, cx| {
                                    this.inspector_open = !this.inspector_open;
                                    if this.inspector_open
                                        && let Some(k) = this.active_conv.clone() {
                                            this.load_conversation_details(&k);
                                        }
                                    cx.notify();
                                },
                            )),
                    ),
            )
            // Collapsible in-chat search bar (`pro_fold`)
            .child(pro_fold("chat-search-fold", self.msg_search_open, 44., 0., {
                let ed = self.ed_msg_search.clone();
                let line = p.line;
                let subtle = p.subtle;
                let panel = p.panel;
                let muted = p.muted;
                move || {
                    div()
                        .w_full()
                        .h(px(44.))
                        .px(px(18.))
                        .bg(subtle)
                        .border_b_1()
                        .border_color(line)
                        .flex()
                        .items_center()
                        .child(editor_box(&ed, 30., Some(ProIcon::Search), panel, line, muted))
                        .into_any_element()
                }
            }))
            // Collapsible pinned message banner (`pro_fold`)
            .child(pro_fold("chat-pin-fold", pinned.is_some(), 38., 0., {
                let pin_text = pinned
                    .as_ref()
                    .map(|m| format!("{}: {}", m.sender_name, m.text))
                    .unwrap_or_default();
                let key_del = active_key.clone();
                let unpin_btn = pro_icon_btn("unpin-msg-btn", "Unpin", ProIcon::Close, 24., false, cx, move |this, _, cx| {
                    if let Some(ws) = &this.ws {
                        ws.query("del_top_msg", "del_top_msg", "", pb::enc_top_msg(&key_del.target_id, key_del.channel_type, ""));
                    }
                    this.pinned_msgs.remove(&key_del);
                    cx.notify();
                });
                let subtle = p.subtle;
                let line = p.line;
                let muted = p.muted;
                let ink = p.ink;
                move || {
                    div()
                        .w_full()
                        .px(px(18.))
                        .py(px(6.))
                        .bg(subtle)
                        .border_b_1()
                        .border_color(line)
                        .flex()
                        .items_center()
                        .justify_between()
                        .gap(px(8.))
                        .child(
                            div()
                                .flex_1()
                                .min_w_0()
                                .flex()
                                .items_center()
                                .gap(px(6.))
                                .child(pro_icon(ProIcon::Pin, 12., muted))
                                .child(div().text_size(px(12.)).text_color(ink).truncate().child(pin_text)),
                        )
                        .child(unpin_btn)
                        .into_any_element()
                }
            }))
            // Message timeline
            .child(
                div()
                    .id("msg-list-scroll")
                    .track_scroll(&self.msg_scroll)
                    .flex_1()
                    .min_h_0()
                    .overflow_y_scroll()
                    .px(px(20.))
                    .py(px(16.))
                    .flex()
                    .flex_col()
                    .gap(px(12.))
                    .when(msgs_empty, |d| {
                        d.child(pro_empty_state(
                            ProIcon::Sparkles,
                            tr(cx, "No messages yet", "还没有消息"),
                            tr(cx, "Send a text, image, or file below to start the conversation", "在下方发送文字、图片或文件开始对话"),
                            None,
                            cx,
                        ))
                    })
                    .children(msg_elements),
            )
            // Composer Area (KUI ChatComposer style)
            .child(self.render_composer(w, cx));

        div()
            .flex_1()
            .min_w_0()
            .h_full()
            .flex()
            .child(pro_view_transition_fill(
                "chat-conv-tx",
                active_key.id_str(),
                thread_content,
            ))
            .into_any_element()
    }

    fn render_message_bubble(
        &mut self,
        idx: usize,
        m: ChatMessage,
        active_key: &ConvKey,
        cx: &mut Context<Self>,
    ) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let dark = p.dark;
        let mid = m.msg_id.clone();
        let is_react_open = self.react_target_msg.as_deref() == Some(mid.as_str()) && !mid.is_empty();
        let time_str = format_time_short(m.msg_time);

        if m.is_recalled {
            return div()
                .w_full()
                .py(px(2.))
                .flex()
                .justify_center()
                .child(
                    div()
                        .px(px(10.))
                        .py(px(3.))
                        .rounded_full()
                        .bg(p.chip)
                        .text_size(px(11.5))
                        .text_color(p.muted)
                        .child(format!("{} {}", m.sender_name, tr(cx, "recalled a message", "撤回了一条消息"))),
                )
                .into_any_element();
        }

        let bubble_bg = if m.is_send { p.primary } else { p.tray };
        let bubble_fg = if m.is_send { p.on_primary } else { p.ink };

        let msg_for_reply = m.clone();
        let msg_for_fwd = m.clone();
        let msg_for_edit = m.clone();
        let mid_fav = mid.clone();
        let mid_pin = mid.clone();
        let mid_rec = mid.clone();
        let mid_del = mid.clone();
        let mid_rd = mid.clone();
        let mid_react = mid.clone();
        let copy_txt = m.text.clone();
        let key_pin = active_key.clone();
        let key_del = active_key.clone();
        let key_rd = active_key.clone();

        type MsgActionFn = Box<dyn Fn(&mut KChatApp, &mut Window, &mut Context<KChatApp>)>;
        let action_chip = |id_tag: &'static str, icon: ProIcon, title_str: &'static str, on_act: MsgActionFn| {
            div()
                .id((id_tag, idx))
                .size(px(24.))
                .rounded(px(6.))
                .cursor_pointer()
                .aria_label(title_str)
                .hover(|s| s.bg(p.chip_hover))
                .flex()
                .items_center()
                .justify_center()
                .on_click(cx.listener(move |this, _, w, cx| on_act(this, w, cx)))
                .child(pro_icon(icon, 12., p.muted))
        };

        let mut actions = div()
            .flex()
            .items_center()
            .gap(px(2.))
            .child(action_chip(
                "act-reply",
                ProIcon::ArrowLeft,
                "Reply",
                Box::new(move |this, w, cx| {
                    this.editing_msg = None;
                    this.reply_to = Some((
                        msg_for_reply.msg_id.clone(),
                        format!("{}: {}", msg_for_reply.sender_name, msg_for_reply.text),
                    ));
                    this.ed_composer.update(cx, |e, cx| e.focus(w, cx));
                    cx.notify();
                }),
            ))
            .child(action_chip(
                "act-react",
                ProIcon::Sparkles,
                "React",
                Box::new(move |this, _, cx| {
                    if mid_react.is_empty() {
                        return;
                    }
                    if this.react_target_msg.as_deref() == Some(mid_react.as_str()) {
                        this.react_target_msg = None;
                    } else {
                        this.react_target_msg = Some(mid_react.clone());
                    }
                    cx.notify();
                }),
            ))
            .child(action_chip(
                "act-copy",
                ProIcon::Copy,
                "Copy",
                Box::new(move |this, _, cx| {
                    cx.write_to_clipboard(ClipboardItem::new_string(copy_txt.clone()));
                    this.notify_toast(tr(cx, "Copied to clipboard", "已复制到剪贴板"), cx);
                }),
            ))
            .child(action_chip(
                "act-fwd",
                ProIcon::ArrowRight,
                "Forward",
                Box::new(move |this, _, cx| {
                    this.modal = Some(ModalKind::ForwardMsg {
                        msg_type: msg_for_fwd.msg_type.clone(),
                        raw_content: msg_for_fwd.raw_content.clone(),
                        preview: msg_for_fwd.text.clone(),
                    });
                    cx.notify();
                }),
            ))
            .child(action_chip(
                "act-fav",
                ProIcon::Star,
                "Favorite",
                Box::new(move |this, _, cx| {
                    if !mid_fav.is_empty() {
                        if let Some(ws) = &this.ws {
                            ws.query("add_fav", "add_favorite_msgs", "", pb::enc_favorite_msg(&mid_fav));
                        }
                        this.notify_toast(tr(cx, "Saved to Favorites", "已收藏消息"), cx);
                    }
                }),
            ))
            .child(action_chip(
                "act-pin",
                ProIcon::Pin,
                "Pin",
                Box::new(move |this, _, cx| {
                    if !mid_pin.is_empty() {
                        if let Some(ws) = &this.ws {
                            ws.query("set_top", "set_top_msg", "", pb::enc_top_msg(&key_pin.target_id, key_pin.channel_type, &mid_pin));
                            ws.query(format!("topmsg:{}", key_pin.id_str()), "get_top_msg", "", pb::enc_top_msg(&key_pin.target_id, key_pin.channel_type, ""));
                        }
                        this.notify_toast(tr(cx, "Pinned to conversation", "已置顶该消息"), cx);
                    }
                }),
            ));

        if m.is_send && !mid.is_empty() {
            actions = actions
                .child(action_chip(
                    "act-edit",
                    ProIcon::Note,
                    "Edit",
                    Box::new(move |this, w, cx| {
                        this.reply_to = None;
                        this.editing_msg = Some((msg_for_edit.msg_id.clone(), msg_for_edit.text.clone()));
                        let txt = msg_for_edit.text.clone();
                        this.ed_composer.update(cx, |e, cx| {
                            e.set_value(txt, w, cx);
                            e.focus(w, cx);
                        });
                        cx.notify();
                    }),
                ))
                .child(action_chip(
                    "act-recall",
                    ProIcon::Undo,
                    "Recall",
                    Box::new(move |this, _, cx| {
                        if let Some(ws) = &this.ws {
                            ws.query("recall", "recall_msg", "", pb::enc_recall_msg(&mid_rec));
                        }
                        for list in this.messages.values_mut() {
                            if let Some(msg) = list.iter_mut().find(|x| x.msg_id == mid_rec) {
                                msg.is_recalled = true;
                            }
                        }
                        this.notify_toast(tr(cx, "Message recalled", "消息已撤回"), cx);
                        cx.notify();
                    }),
                ))
                .child(action_chip(
                    "act-rd",
                    ProIcon::Eye,
                    "Read status",
                    Box::new(move |this, _, _cx| {
                        if let Some(ws) = &this.ws {
                            ws.query(
                                format!("readdet:{mid_rd}"),
                                "qry_read_detail",
                                "",
                                pb::enc_qry_read_detail(&key_rd.target_id, key_rd.channel_type, &mid_rd),
                            );
                        }
                    }),
                ));
        }

        if !mid.is_empty() {
            actions = actions.child(action_chip(
                "act-del",
                ProIcon::Trash,
                "Delete",
                Box::new(move |this, _, cx| {
                    if let Some(ws) = &this.ws {
                        ws.query("del_msg", "del_msg", "", pb::enc_del_msg(&mid_del));
                    }
                    if let Some(list) = this.messages.get_mut(&key_del) {
                        list.retain(|x| x.msg_id != mid_del);
                    }
                    this.notify_toast(tr(cx, "Message deleted", "消息已删除"), cx);
                    cx.notify();
                }),
            ));
        }

        let mut bubble_col = div()
            .max_w(px(540.))
            .flex()
            .flex_col()
            .gap(px(4.))
            .when(m.is_send, |d| d.items_end())
            // Author + timestamp row
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap(px(6.))
                    .child(
                        div()
                            .text_size(px(11.5))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(p.text)
                            .child(m.sender_name.clone()),
                    )
                    .child(div().text_size(px(11.)).text_color(p.faint).child(time_str))
                    .when(m.is_edited, |d| {
                        d.child(div().text_size(px(10.5)).text_color(p.faint).child(tr(cx, "(edited)", "(已编辑)")))
                    })
                    .when(m.is_send && (m.is_read || m.read_count > 0), |d| {
                        d.child(
                            div()
                                .text_size(px(10.5))
                                .text_color(p.green_ink)
                                .child(if m.channel_type == 2 && m.read_count > 0 {
                                    format!("{} {}", m.read_count, tr(cx, "read", "人已读"))
                                } else {
                                    tr(cx, "Read", "已读").to_string()
                                }),
                        )
                    }),
            )
            // Message bubble body
            .child(
                div()
                    .px(px(12.))
                    .py(px(8.))
                    .rounded(px(10.))
                    .bg(bubble_bg)
                    .text_color(bubble_fg)
                    .border_1()
                    .border_color(if m.is_send { transparent_black() } else { p.line })
                    .flex()
                    .flex_col()
                    .gap(px(6.))
                    .when_some(m.reply_preview.clone(), |d, rp| {
                        d.child(
                            div()
                                .px(px(8.))
                                .py(px(4.))
                                .rounded(px(6.))
                                .bg(if m.is_send { hsla(0., 0., 1., 0.14) } else { p.chip })
                                .border_l_2()
                                .border_color(if m.is_send { p.on_primary } else { p.primary })
                                .text_size(px(11.5))
                                .child(rp),
                        )
                    })
                    .child(
                        div()
                            .text_size(px(13.5))
                            .line_height(px(20.))
                            .child(m.text.clone()),
                    )
                    .when_some(m.file_url.clone(), |d, furl| {
                        let fname = m.file_name.clone().unwrap_or_else(|| "file".into());
                        let fsz = m.file_size.map(format_bytes).unwrap_or_default();
                        d.child(
                            div()
                                .id(("file-open", idx))
                                .px(px(9.))
                                .py(px(6.))
                                .rounded(px(7.))
                                .bg(if m.is_send { hsla(0., 0., 1., 0.16) } else { p.card })
                                .border_1()
                                .border_color(if m.is_send { hsla(0., 0., 1., 0.25) } else { p.line })
                                .cursor_pointer()
                                .flex()
                                .items_center()
                                .gap(px(8.))
                                .on_click(cx.listener(move |this, _, _, cx| {
                                    let _ = open::that(&furl);
                                    this.notify_toast(tr(cx, "Opening attachment…", "正在打开附件…"), cx);
                                }))
                                .child(pro_icon(ProIcon::Download, 13., bubble_fg))
                                .child(div().text_size(px(12.)).font_weight(FontWeight::MEDIUM).child(fname))
                                .when(!fsz.is_empty(), |r| r.child(div().text_size(px(11.)).opacity(0.75).child(fsz))),
                        )
                    }),
            )
            // Reaction chips
            .when(!m.reactions.is_empty(), |d| {
                let reactions = m.reactions.clone();
                let r_mid = mid.clone();
                d.child(
                    div()
                        .flex()
                        .flex_wrap()
                        .gap(px(4.))
                        .children(reactions.into_iter().enumerate().map(|(ri, r)| {
                            let em = r.emoji.clone();
                            let rmid = r_mid.clone();
                            div()
                                .id(("react-chip", idx * 32 + ri))
                                .px(px(7.))
                                .py(px(2.))
                                .rounded_full()
                                .bg(p.card)
                                .border_1()
                                .border_color(p.line)
                                .cursor_pointer()
                                .hover(|s| s.bg(p.hover))
                                .text_size(px(11.5))
                                .text_color(p.text)
                                .on_click(cx.listener(move |this, _, _, cx| {
                                    this.toggle_reaction(rmid.clone(), em.clone(), cx);
                                }))
                                .child(format!("{} {}", r.emoji, r.users.len()))
                        })),
                )
            })
            // Inline message action toolbar
            .child(actions);

        // Reaction popover (`pro_popover_presence`)
        if is_react_open {
            let rmid = mid.clone();
            let card = p.card;
            let line = p.line;
            let hover = p.hover;
            let emojis: Vec<AnyElement> = quick_emojis()
                .iter()
                .enumerate()
                .map(|(ei, &em)| {
                    let rmid_c = rmid.clone();
                    let em_s = em.to_string();
                    div()
                        .id(("pick-react", idx * 16 + ei))
                        .size(px(26.))
                        .rounded(px(6.))
                        .cursor_pointer()
                        .hover(move |s| s.bg(hover))
                        .flex()
                        .items_center()
                        .justify_center()
                        .text_size(px(14.))
                        .on_click(cx.listener(move |this, _, _, cx| {
                            this.toggle_reaction(rmid_c.clone(), em_s.clone(), cx);
                        }))
                        .child(em)
                        .into_any_element()
                })
                .collect();
            bubble_col = bubble_col.child(pro_popover_presence(("react-pop", idx), true, move || {
                div()
                    .p(px(4.))
                    .rounded(px(9.))
                    .bg(card)
                    .border_1()
                    .border_color(line)
                    .shadow(pro_card_shadow(dark))
                    .flex()
                    .gap(px(2.))
                    .children(emojis)
                    .into_any_element()
            }));
        }

        div()
            .w_full()
            .flex()
            .items_start()
            .gap(px(10.))
            .when(m.is_send, |d| d.flex_row_reverse())
            .child(pro_person_avatar(&m.sender_name, 30., false, None, cx))
            .child(bubble_col)
            .into_any_element()
    }

    fn render_composer(&mut self, _w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let dark = p.dark;
        let banner_text = if let Some((_, ref orig)) = self.editing_msg {
            Some(format!("{}: {}", tr(cx, "Editing", "正在编辑"), orig))
        } else {
            self.reply_to
                .as_ref()
                .map(|(_, rp)| format!("{}: {}", tr(cx, "Replying to", "回复"), rp))
        };
        let has_banner = banner_text.is_some();

        let emoji_pop_items: Vec<AnyElement> = quick_emojis()
            .iter()
            .enumerate()
            .map(|(i, &em)| {
                let em_s = em.to_string();
                let hover = p.hover;
                div()
                    .id(("comp-emoji", i))
                    .size(px(30.))
                    .rounded(px(7.))
                    .cursor_pointer()
                    .hover(move |s| s.bg(hover))
                    .flex()
                    .items_center()
                    .justify_center()
                    .text_size(px(16.))
                    .on_click(cx.listener(move |this, _, w, cx| {
                        let cur = this.ed_composer.read(cx).value().to_string();
                        let next = format!("{cur}{em_s}");
                        this.ed_composer.update(cx, |e, cx| {
                            e.set_value(next, w, cx);
                            e.focus(w, cx);
                        });
                        this.emoji_picker_open = false;
                        cx.notify();
                    }))
                    .child(em)
                    .into_any_element()
            })
            .collect();

        div()
            .px(px(18.))
            .pb(px(14.))
            .pt(px(8.))
            .flex_none()
            .relative()
            .flex()
            .flex_col()
            .gap(px(6.))
            // Floating Emoji Popover (`pro_popover_presence`)
            .child(pro_popover_presence("comp-emoji-pop", self.emoji_picker_open, {
                let card = p.card;
                let line = p.line;
                move || {
                    div()
                        .p(px(6.))
                        .rounded(px(10.))
                        .bg(card)
                        .border_1()
                        .border_color(line)
                        .shadow(pro_card_shadow(dark))
                        .flex()
                        .flex_wrap()
                        .gap(px(3.))
                        .children(emoji_pop_items)
                        .into_any_element()
                }
            }))
            // Reply / Edit banner (`pro_fold`)
            .child(pro_fold("comp-banner-fold", has_banner, 30., 4., {
                let text = banner_text.unwrap_or_default();
                let close_btn = pro_icon_btn("comp-cancel-banner", "Cancel", ProIcon::Close, 22., false, cx, |this, _, cx| {
                    this.reply_to = None;
                    this.editing_msg = None;
                    cx.notify();
                });
                let tray = p.tray;
                let line = p.line;
                let txt_c = p.text;
                move || {
                    div()
                        .w_full()
                        .px(px(10.))
                        .py(px(5.))
                        .rounded(px(8.))
                        .bg(tray)
                        .border_1()
                        .border_color(line)
                        .flex()
                        .items_center()
                        .justify_between()
                        .gap(px(8.))
                        .child(div().flex_1().min_w_0().text_size(px(12.)).text_color(txt_c).truncate().child(text))
                        .child(close_btn)
                        .into_any_element()
                }
            }))
            // KUI Composer Card
            .child(
                div()
                    .p(px(10.))
                    .rounded(px(10.))
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line_strong)
                    .shadow(pro_card_shadow(dark))
                    .flex()
                    .flex_col()
                    .gap(px(8.))
                    .child({
                        let comp_ed = self.ed_composer.clone();
                        div()
                            .h(px(36.))
                            .w_full()
                            .min_w_0()
                            .px(px(4.))
                            .cursor(CursorStyle::IBeam)
                            .flex()
                            .items_center()
                            .on_mouse_down(MouseButton::Left, move |_, w, cx| {
                                comp_ed.update(cx, |e, cx| e.focus(w, cx));
                                w.request_virtual_keyboard();
                            })
                            .child(div().flex_1().min_w_0().h_full().child(self.ed_composer.clone()))
                    })
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap(px(4.))
                                    .child(pro_icon_btn(
                                        "comp-attach",
                                        "Upload file or image",
                                        ProIcon::Paperclip,
                                        28.,
                                        false,
                                        cx,
                                        |this, _, cx| {
                                            this.pick_and_send_file(cx);
                                        },
                                    ))
                                    .child(pro_icon_btn(
                                        "comp-emoji-btn",
                                        "Emoji",
                                        ProIcon::Sparkles,
                                        28.,
                                        self.emoji_picker_open,
                                        cx,
                                        |this, _, cx| {
                                            this.emoji_picker_open = !this.emoji_picker_open;
                                            cx.notify();
                                        },
                                    ))
                                    .when(self.active_conv.as_ref().is_some_and(|k| k.channel_type == 2), |d| {
                                        d.child(pro_btn(
                                            "comp-mention-all",
                                            "@所有人",
                                            None,
                                            ProBtnStyle::Ghost,
                                            true,
                                            cx,
                                            |this, w, cx| {
                                                let cur = this.ed_composer.read(cx).value().to_string();
                                                this.ed_composer.update(cx, |e, cx| {
                                                    e.set_value(format!("{cur}@所有人 "), w, cx);
                                                    e.focus(w, cx);
                                                });
                                            },
                                        ))
                                    }),
                            )
                            .child(pro_btn(
                                "comp-send-btn",
                                if self.editing_msg.is_some() {
                                    tr(cx, "Save", "保存修改")
                                } else {
                                    tr(cx, "Send", "发送")
                                },
                                Some(ProIcon::ArrowUp),
                                ProBtnStyle::Primary,
                                true,
                                cx,
                                |this, w, cx| {
                                    this.send_composer_message(w, cx);
                                },
                            )),
                    ),
            )
    }

    fn render_inspector_drawer(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let open = self.inspector_open && self.active_conv.is_some();
        let active_key = self.active_conv.clone();
        let conv = active_key
            .as_ref()
            .and_then(|k| self.conversations.iter().find(|c| c.key == *k).cloned());

        let inner: AnyElement = match (active_key, conv) {
            (Some(key), Some(conv)) => {
                let is_group = key.channel_type == 2;
                let k_top = key.clone();
                let cur_top = conv.is_top;
                let k_und = key.clone();
                let cur_und = conv.undisturb;
                let k_clr = key.clone();
                let k_del = key.clone();

                let mut body = div()
                    .id("inspector-scroll")
                    .w(px(292.))
                    .h_full()
                    .bg(p.side_tint)
                    .border_l_1()
                    .border_color(p.line)
                    .p(px(14.))
                    .overflow_y_scroll()
                    .flex()
                    .flex_col()
                    .gap(px(14.))
                    // Drawer header
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .text_size(px(14.))
                                    .font_weight(FontWeight::SEMIBOLD)
                                    .text_color(p.strong)
                                    .child(tr(cx, "Details", "会话详情")),
                            )
                            .child(pro_icon_btn("insp-close", "Close", ProIcon::Close, 26., false, cx, |this, _, cx| {
                                this.inspector_open = false;
                                cx.notify();
                            })),
                    )
                    // Identity summary card
                    .child(
                        div()
                            .p(px(12.))
                            .rounded(px(9.))
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .flex()
                            .items_center()
                            .gap(px(10.))
                            .child(pro_person_avatar(&conv.title, 40., is_group, None, cx))
                            .child(
                                div()
                                    .flex_1()
                                    .min_w_0()
                                    .flex()
                                    .flex_col()
                                    .child(div().text_size(px(14.)).font_weight(FontWeight::SEMIBOLD).text_color(p.strong).truncate().child(conv.title.clone()))
                                    .child(div().text_size(px(11.5)).text_color(p.muted).truncate().child(format!("ID: {}", key.target_id))),
                            ),
                    )
                    // Switches: Pin conversation, Do Not Disturb
                    .child(
                        div()
                            .p(px(12.))
                            .rounded(px(9.))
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
                                    .child(div().text_size(px(13.)).text_color(p.ink).child(tr(cx, "Pin conversation", "置顶会话")))
                                    .child(pro_switch("sw-top-conv", "Pin conversation", cur_top, cx, move |this, _, cx| {
                                        let next = !cur_top;
                                        if let Some(c) = this.conversations.iter_mut().find(|c| c.key == k_top) {
                                            c.is_top = next;
                                        }
                                        this.sort_conversations();
                                        if let Some(ws) = &this.ws {
                                            ws.query("top_convers", "top_convers", "", pb::enc_conver_action(&k_top.target_id, k_top.channel_type, Some(next), None));
                                        }
                                        cx.notify();
                                    })),
                            )
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .child(div().text_size(px(13.)).text_color(p.ink).child(tr(cx, "Mute notifications", "消息免打扰")))
                                    .child(pro_switch("sw-undisturb", "Mute notifications", cur_und, cx, move |this, _, cx| {
                                        let next = !cur_und;
                                        if let Some(c) = this.conversations.iter_mut().find(|c| c.key == k_und) {
                                            c.undisturb = next;
                                        }
                                        if let Some(ws) = &this.ws {
                                            ws.query("undisturb", "undisturb_convers", "", pb::enc_undisturb(&k_und.target_id, k_und.channel_type, next));
                                        }
                                        cx.notify();
                                    })),
                            ),
                    );

                // Conversation Tag selector
                let tags = self.user_tags.clone();
                let conv_tags = conv.tags.clone();
                body = body.child(
                    div()
                        .p(px(12.))
                        .rounded(px(9.))
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line)
                        .flex()
                        .flex_col()
                        .gap(px(8.))
                        .child(
                            div()
                                .flex()
                                .items_center()
                                .justify_between()
                                .child(div().text_size(px(12.5)).font_weight(FontWeight::MEDIUM).text_color(p.text).child(tr(cx, "Conversation tags", "会话标签")))
                                .child(pro_icon_btn("insp-new-tag", "Create tag", ProIcon::Plus, 22., false, cx, |this, w, cx| {
                                    this.ed_tag_name.update(cx, |e, cx| e.set_value("", w, cx));
                                    this.modal = Some(ModalKind::CreateTag);
                                    cx.notify();
                                })),
                        )
                        .child(
                            div()
                                .flex()
                                .flex_wrap()
                                .gap(px(5.))
                                .children(tags.into_iter().map(|tg| {
                                    let assigned = conv_tags.contains(&tg.tag);
                                    let t_key = key.clone();
                                    let t_id = tg.tag.clone();
                                    let t_name = tg.tag_name.clone();
                                    div()
                                        .id(SharedString::from(format!("insp-tag-{}", tg.tag)))
                                        .px(px(8.))
                                        .py(px(3.))
                                        .rounded_full()
                                        .cursor_pointer()
                                        .bg(if assigned { p.primary } else { p.chip })
                                        .text_color(if assigned { p.on_primary } else { p.text })
                                        .text_size(px(11.5))
                                        .on_click(cx.listener(move |this, _, _, cx| {
                                            if let Some(c) = this.conversations.iter_mut().find(|c| c.key == t_key) {
                                                if assigned {
                                                    c.tags.retain(|x| x != &t_id);
                                                } else {
                                                    c.tags.push(t_id.clone());
                                                }
                                            }
                                            if let Some(ws) = &this.ws {
                                                let topic = if assigned { "tag_del_convers" } else { "tag_add_convers" };
                                                ws.query(topic, topic, "", pb::enc_tag_conver(&t_id, &t_name, &t_key.target_id, t_key.channel_type));
                                            }
                                            cx.notify();
                                        }))
                                        .child(format!("#{}", tg.tag_name))
                                })),
                        ),
                );

                // Group Management Section vs Private Friend Section
                if is_group {
                    let gdet = self.active_group_detail.clone();
                    let gid = key.target_id.clone();
                    let gid_ann = gid.clone();
                    let gid_mute = gid.clone();
                    let gid_quit = gid.clone();
                    let gid_dis = gid.clone();
                    let is_mute = gdet.as_ref().is_some_and(|g| g.is_mute);
                    let ann_text = gdet.as_ref().map(|g| g.announcement.clone()).unwrap_or_default();
                    let members = gdet.as_ref().map(|g| g.members.clone()).unwrap_or_default();

                    body = body
                        // Group announcement + mute switch
                        .child(
                            div()
                                .p(px(12.))
                                .rounded(px(9.))
                                .bg(p.card)
                                .border_1()
                                .border_color(p.line)
                                .flex()
                                .flex_col()
                                .gap(px(8.))
                                .child(
                                    div()
                                        .flex()
                                        .items_center()
                                        .justify_between()
                                        .child(div().text_size(px(13.)).text_color(p.ink).child(tr(cx, "Mute all members", "全员禁言")))
                                        .child(pro_switch("sw-grp-mute", "Group mute", is_mute, cx, move |this, _, cx| {
                                            let next = !is_mute;
                                            if let Some(api) = this.api_client()
                                                && api.set_group_mute(&gid_mute, next).is_ok() {
                                                    if let Some(g) = &mut this.active_group_detail {
                                                        g.is_mute = next;
                                                    }
                                                    this.notify_toast(
                                                        if next { tr(cx, "Group muted", "已开启全员禁言") } else { tr(cx, "Group unmuted", "已关闭全员禁言") },
                                                        cx,
                                                    );
                                                }
                                            cx.notify();
                                        })),
                                )
                                .child(div().text_size(px(12.)).text_color(p.muted).child(if ann_text.is_empty() {
                                    tr(cx, "No group announcement", "暂无群公告").to_string()
                                } else {
                                    format!("{}: {ann_text}", tr(cx, "Announcement", "群公告"))
                                }))
                                .child(editor_box(
                                    &self.ed_announcement,
                                    32.,
                                    None,
                                    p.panel,
                                    p.line,
                                    p.muted,
                                ))
                                .child(pro_btn(
                                    "btn-save-ann",
                                    tr(cx, "Update announcement", "更新群公告"),
                                    Some(ProIcon::Megaphone),
                                    ProBtnStyle::Secondary,
                                    true,
                                    cx,
                                    move |this, w, cx| {
                                        let txt = this.ed_announcement.read(cx).value().trim().to_string();
                                        if let Some(api) = this.api_client()
                                            && api.set_group_announcement(&gid_ann, &txt).is_ok() {
                                                if let Some(g) = &mut this.active_group_detail {
                                                    g.announcement = txt;
                                                }
                                                this.ed_announcement.update(cx, |e, cx| e.set_value("", w, cx));
                                                this.notify_toast(tr(cx, "Announcement updated", "群公告已更新"), cx);
                                            }
                                        cx.notify();
                                    },
                                )),
                        )
                        // Group members list
                        .child(
                            div()
                                .p(px(12.))
                                .rounded(px(9.))
                                .bg(p.card)
                                .border_1()
                                .border_color(p.line)
                                .flex()
                                .flex_col()
                                .gap(px(6.))
                                .child(
                                    div()
                                        .flex()
                                        .items_center()
                                        .justify_between()
                                        .child(
                                            div()
                                                .text_size(px(12.5))
                                                .font_weight(FontWeight::MEDIUM)
                                                .text_color(p.text)
                                                .child(format!("{} ({})", tr(cx, "Members", "群成员"), members.len())),
                                        )
                                        .child(pro_icon_btn(
                                            "insp-inv-grp",
                                            "Invite members",
                                            ProIcon::Plus,
                                            22.,
                                            false,
                                            cx,
                                            {
                                                let gid_inv = gid.clone();
                                                move |this, _, cx| {
                                                    this.refresh_http_data(cx);
                                                    this.selected_group_members.clear();
                                                    this.modal = Some(ModalKind::InviteGroup { group_id: gid_inv.clone() });
                                                    cx.notify();
                                                }
                                            },
                                        )),
                                )
                                .children(members.into_iter().take(20).map(|mu| {
                                    let nm = if !mu.nickname.is_empty() { mu.nickname.clone() } else { mu.user_id.clone() };
                                    let muid = mu.user_id.clone();
                                    let gid_adm = gid.clone();
                                    div()
                                        .py(px(3.))
                                        .flex()
                                        .items_center()
                                        .justify_between()
                                        .child(
                                            div()
                                                .flex()
                                                .items_center()
                                                .gap(px(8.))
                                                .child(pro_person_avatar(&nm, 24., false, None, cx))
                                                .child(div().text_size(px(12.5)).text_color(p.ink).child(nm)),
                                        )
                                        .child(pro_icon_btn(
                                            SharedString::from(format!("grp-adm-{}", mu.user_id)),
                                            "Set admin",
                                            ProIcon::Shield,
                                            22.,
                                            false,
                                            cx,
                                            move |this, _, cx| {
                                                if let Some(api) = this.api_client() {
                                                    let _ = api.set_group_admin(&gid_adm, &muid, true);
                                                    this.notify_toast(tr(cx, "Granted group admin", "已设为群管理员"), cx);
                                                }
                                            },
                                        ))
                                })),
                        )
                        // Group danger actions: Quit / Dissolve
                        .child(
                            div()
                                .flex()
                                .gap(px(8.))
                                .child(pro_btn("btn-quit-grp", tr(cx, "Leave group", "退出群聊"), None, ProBtnStyle::Danger, true, cx, move |this, _, cx| {
                                    if let Some(api) = this.api_client()
                                        && api.quit_group(&gid_quit).is_ok() {
                                            this.conversations.retain(|c| c.key.target_id != gid_quit);
                                            this.active_conv = None;
                                            this.inspector_open = false;
                                            this.refresh_http_data(cx);
                                            this.notify_toast(tr(cx, "Left group", "已退出群聊"), cx);
                                        }
                                    cx.notify();
                                }))
                                .child(pro_btn("btn-dis-grp", tr(cx, "Dissolve", "解散群"), None, ProBtnStyle::Danger, true, cx, move |this, _, cx| {
                                    if let Some(api) = this.api_client()
                                        && api.dissolve_group(&gid_dis).is_ok() {
                                            this.conversations.retain(|c| c.key.target_id != gid_dis);
                                            this.active_conv = None;
                                            this.inspector_open = false;
                                            this.refresh_http_data(cx);
                                            this.notify_toast(tr(cx, "Group dissolved", "群聊已解散"), cx);
                                        }
                                    cx.notify();
                                })),
                        );
                } else {
                    // Private chat: Friend display name alias
                    let fid_alias = key.target_id.clone();
                    body = body.child(
                        div()
                            .p(px(12.))
                            .rounded(px(9.))
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .flex()
                            .flex_col()
                            .gap(px(8.))
                            .child(div().text_size(px(12.5)).font_weight(FontWeight::MEDIUM).text_color(p.text).child(tr(cx, "Friend remark", "好友备注")))
                            .child(editor_box(
                                &self.ed_friend_alias,
                                32.,
                                None,
                                p.panel,
                                p.line,
                                p.muted,
                            ))
                            .child(pro_btn(
                                "btn-save-alias",
                                tr(cx, "Save remark", "保存备注"),
                                Some(ProIcon::Check),
                                ProBtnStyle::Secondary,
                                true,
                                cx,
                                move |this, w, cx| {
                                    let alias = this.ed_friend_alias.read(cx).value().trim().to_string();
                                    if let Some(api) = this.api_client()
                                        && api.set_friend_display_name(&fid_alias, &alias).is_ok() {
                                            if !alias.is_empty()
                                                && let Some(c) = this.conversations.iter_mut().find(|c| c.key.target_id == fid_alias && c.key.channel_type == 1) {
                                                    c.title = alias;
                                                }
                                            this.ed_friend_alias.update(cx, |e, cx| e.set_value("", w, cx));
                                            this.notify_toast(tr(cx, "Remark updated", "备注已更新"), cx);
                                        }
                                    cx.notify();
                                },
                            )),
                    );
                }

                // Clear history & Delete conversation
                body = body.child(
                    div()
                        .flex()
                        .flex_col()
                        .gap(px(6.))
                        .child(pro_btn("btn-clean-his", tr(cx, "Clear chat history", "清空聊天记录"), Some(ProIcon::Trash), ProBtnStyle::Secondary, true, cx, move |this, _, cx| {
                            if let Some(ws) = &this.ws {
                                ws.query("clean_his", "clean_hismsg", "", pb::enc_clean_hismsg(&k_clr.target_id, k_clr.channel_type));
                            }
                            this.messages.insert(k_clr.clone(), Vec::new());
                            this.notify_toast(tr(cx, "History cleared", "聊天记录已清空"), cx);
                            cx.notify();
                        }))
                        .child(pro_btn("btn-del-conv", tr(cx, "Delete conversation", "删除会话"), Some(ProIcon::Close), ProBtnStyle::Danger, true, cx, move |this, _, cx| {
                            if let Some(ws) = &this.ws {
                                ws.query("del_conv", "del_convers", "", pb::enc_conver_action(&k_del.target_id, k_del.channel_type, None, None));
                            }
                            this.conversations.retain(|c| c.key != k_del);
                            this.active_conv = None;
                            this.inspector_open = false;
                            cx.notify();
                        })),
                );

                body.into_any_element()
            }
            _ => div().into_any_element(),
        };

        pro_presence("inspector-drawer", open, 0.22, 0.18, move |amt| {
            div()
                .w(px(292. * amt))
                .h_full()
                .flex_none()
                .overflow_hidden()
                .opacity(amt)
                .child(inner)
                .into_any_element()
        })
    }
}
