//! Root KChat GPUI application view, background WebSocket event pump, and shared actions.

mod auth;
mod chat;
mod contacts;
mod modals;
mod settings;
mod workspace;

use crate::{
    api::{ApiClient, GroupItem, MiniAppItem, UserItem},
    model::{
        AuthMode, ChatMessage, ContactsTab, ConvFilter, ConvKey, ConversationItem, GroupDetailState,
        ModalKind, NavSection, RtcRoomView, Session, build_file_payload, build_text_payload,
        conv_pb_to_item, down_msg_to_chat_msg, merge_reactions, parse_message_preview,
    },
    pb,
    theme::{KuiAccent, apply_accent, kense_mark, toggle_language, toggle_theme_mode, tr},
    ws::{WsEvent, WsHandle},
};
use gpui::{prelude::*, *};
use kui::{
    components::{
        input::Input,
        password_field::PasswordField,
        pro_chrome::{
            ProPalette, ProPresence, ProTone, pro_badge, pro_icon_btn, pro_mark_selected,
            pro_person_avatar, pro_pill_indicator, pro_rolling_number, pro_selection_sensor,
            pro_toast_banner, pro_view_transition_fill,
        },
    },
    foundation::{Theme, ThemeMode},
    primitives::{
        control::UiLanguage,
        editor::{EditEvent, Editor, InputMode},
        field::FieldEvent,
        pro_icons::{ProIcon, pro_icon},
    },
};
use std::collections::{HashMap, HashSet};
use web_time::Instant;

pub struct KChatApp {
    // Theme & global chrome
    pub accent: KuiAccent,
    pub nav: NavSection,
    pub toast: Option<(SharedString, Instant)>,
    pub modal: Option<ModalKind>,
    pub ws_connected: bool,
    pub ws_status_text: String,

    // Auth state
    pub auth_mode: AuthMode,
    pub auth_busy: bool,
    pub auth_error: Option<String>,
    pub auth_server_ok: Option<String>,
    pub session: Option<Session>,
    pub ws: Option<WsHandle>,
    pub _ws_task: Option<Task<()>>,

    // Native KUI Form Fields (Auth)
    pub in_server: Entity<Input>,
    pub in_org: Entity<Input>,
    pub in_account: Entity<Input>,
    pub in_password: Entity<PasswordField>,
    pub in_confirm_password: Entity<PasswordField>,

    // Editors (Chat & Search)
    pub ed_conv_search: Entity<Editor>,
    pub ed_msg_search: Entity<Editor>,
    pub ed_composer: Entity<Editor>,

    // Editors (Contacts, Modals, Inspector) + Native KUI Form Fields (Settings)
    pub ed_user_search: Entity<Editor>,
    pub ed_group_name: Entity<Editor>,
    pub ed_announcement: Entity<Editor>,
    pub ed_friend_alias: Entity<Editor>,
    pub in_nick: Entity<Input>,
    pub in_avatar: Entity<Input>,
    pub in_old_pass: Entity<PasswordField>,
    pub in_new_pass: Entity<PasswordField>,
    pub ed_feedback: Entity<Editor>,
    pub ed_cmd: Entity<Editor>,
    pub ed_tag_name: Entity<Editor>,

    // Chat data
    pub conv_filter: ConvFilter,
    pub active_tag_filter: Option<String>,
    pub conversations: Vec<ConversationItem>,
    pub active_conv: Option<ConvKey>,
    pub messages: HashMap<ConvKey, Vec<ChatMessage>>,
    pub pinned_msgs: HashMap<ConvKey, ChatMessage>,
    pub online_map: HashMap<String, bool>,
    pub user_tags: Vec<pb::ConverTagPb>,
    pub conv_scroll: ScrollHandle,
    pub msg_scroll: ScrollHandle,
    pub prev_msg_len: usize,

    // Chat UI overlays & transient state
    pub inspector_open: bool,
    pub msg_search_open: bool,
    pub emoji_picker_open: bool,
    pub react_target_msg: Option<String>,
    pub reply_to: Option<(String, String)>,       // (msg_id, preview)
    pub editing_msg: Option<(String, String)>,    // (msg_id, original_text)
    pub selected_group_members: HashSet<String>,  // for CreateGroup modal
    pub active_group_detail: Option<GroupDetailState>,
    pub client_seq: u64,

    // Contacts & Workspace data
    pub contacts_tab: ContactsTab,
    pub friends: Vec<UserItem>,
    pub groups: Vec<GroupItem>,
    pub search_users_result: Vec<UserItem>,
    pub favorites: Vec<pb::FavoriteMsgPb>,
    pub mini_apps: Vec<MiniAppItem>,

    _subs: Vec<Subscription>,
    _form_subs: Vec<Subscription>,
}

/// Renders a raw KUI `Editor` with guaranteed full-height layout and click-to-focus.
/// Without `.h_full()` on the inner flex child, `Editor`'s `.size_full()` canvas collapses to 0px.
pub fn editor_box(
    ed: &Entity<Editor>,
    height: f32,
    leading: Option<ProIcon>,
    bg: Hsla,
    border: Hsla,
    muted: Hsla,
) -> Div {
    let target = ed.clone();
    div()
        .h(px(height))
        .w_full()
        .min_w_0()
        .px(px(10.))
        .rounded(px(8.))
        .bg(bg)
        .border_1()
        .border_color(border)
        .cursor(CursorStyle::IBeam)
        .flex()
        .items_center()
        .gap(px(7.))
        .on_mouse_down(MouseButton::Left, move |_, w, cx| {
            target.update(cx, |e, cx| e.focus(w, cx));
            w.request_virtual_keyboard();
        })
        .when_some(leading, |d, ic| d.child(pro_icon(ic, 13.5, muted)))
        .child(div().flex_1().min_w_0().h_full().child(ed.clone()))
}

struct FormFieldsBundle {
    in_server: Entity<Input>,
    in_org: Entity<Input>,
    in_account: Entity<Input>,
    in_password: Entity<PasswordField>,
    in_confirm_password: Entity<PasswordField>,
    in_nick: Entity<Input>,
    in_avatar: Entity<Input>,
    in_old_pass: Entity<PasswordField>,
    in_new_pass: Entity<PasswordField>,
    subs: Vec<Subscription>,
}

#[allow(clippy::too_many_arguments)]
fn build_form_fields(
    server_val: &str,
    org_val: &str,
    account_val: &str,
    password_val: &str,
    confirm_val: &str,
    nick_val: &str,
    avatar_val: &str,
    old_pass_val: &str,
    new_pass_val: &str,
    w: &mut Window,
    cx: &mut Context<KChatApp>,
) -> FormFieldsBundle {
    let in_server = cx.new(|cx| {
        let lbl = tr(cx, "Server URL", "服务地址");
        Input::new("auth-server", lbl, w, cx)
            .with_placeholder("http://127.0.0.1:9003", cx)
            .with_value(server_val, w, cx)
    });
    let in_org = cx.new(|cx| {
        let lbl = tr(cx, "Org ID", "组织 ID");
        Input::new("auth-org", lbl, w, cx)
            .with_placeholder("100001", cx)
            .with_value(org_val, w, cx)
    });
    let in_account = cx.new(|cx| {
        let lbl = tr(cx, "Account", "账号");
        let ph = tr(cx, "Enter username, e.g. alice", "输入用户名，例如 alice");
        Input::new("auth-account", lbl, w, cx)
            .with_placeholder(ph, cx)
            .with_value(account_val, w, cx)
    });
    let in_password = cx.new(|cx| {
        let lbl = tr(cx, "Password", "密码");
        let ph = tr(cx, "At least 6 characters", "输入密码（注册至少 6 位）");
        PasswordField::new("auth-password", lbl, w, cx)
            .with_placeholder(ph, cx)
            .with_value(password_val, w, cx)
    });
    let in_confirm_password = cx.new(|cx| {
        let lbl = tr(cx, "Confirm password", "确认密码");
        let ph = tr(cx, "Re-enter password", "再次输入密码以确认");
        PasswordField::new("auth-confirm-password", lbl, w, cx)
            .with_placeholder(ph, cx)
            .with_value(confirm_val, w, cx)
    });

    let in_nick = cx.new(|cx| {
        let lbl = tr(cx, "Display name", "昵称");
        let ph = tr(cx, "Your public display name", "输入展示昵称");
        Input::new("set-nick", lbl, w, cx)
            .with_placeholder(ph, cx)
            .with_value(nick_val, w, cx)
    });
    let in_avatar = cx.new(|cx| {
        let lbl = tr(cx, "Avatar URL", "头像链接");
        let ph = tr(cx, "Optional https:// image URL", "可选，https:// 开头图片地址");
        Input::new("set-avatar", lbl, w, cx)
            .with_placeholder(ph, cx)
            .with_value(avatar_val, w, cx)
    });
    let in_old_pass = cx.new(|cx| {
        let lbl = tr(cx, "Current password", "当前密码");
        let ph = tr(cx, "Enter current password", "输入当前密码");
        PasswordField::new("set-old-pass", lbl, w, cx)
            .with_placeholder(ph, cx)
            .with_value(old_pass_val, w, cx)
    });
    let in_new_pass = cx.new(|cx| {
        let lbl = tr(cx, "New password", "新密码");
        let ph = tr(cx, "At least 6 characters", "至少 6 位新密码");
        PasswordField::new("set-new-pass", lbl, w, cx)
            .with_placeholder(ph, cx)
            .with_value(new_pass_val, w, cx)
    });

    let mut subs = Vec::new();
    subs.push(cx.subscribe_in(&in_server, w, |this, _, ev: &FieldEvent, w, cx| {
        match ev {
            FieldEvent::Blurred => {
                this.validate_server_field(cx);
            }
            FieldEvent::Changed(_) => {
                this.auth_server_ok = None;
                this.auth_error = None;
                if this.in_server.read(cx).value(cx).trim().starts_with("http") {
                    this.validate_server_field(cx);
                }
            }
            FieldEvent::Submitted => this.submit_auth(w, cx),
            _ => {}
        }
        cx.notify();
    }));
    subs.push(cx.subscribe_in(&in_org, w, |this, _, ev: &FieldEvent, w, cx| {
        match ev {
            FieldEvent::Blurred => {
                this.validate_org_field(cx);
            }
            FieldEvent::Changed(_) => {
                this.auth_server_ok = None;
                this.auth_error = None;
                this.validate_org_field(cx);
            }
            FieldEvent::Submitted => this.submit_auth(w, cx),
            _ => {}
        }
        cx.notify();
    }));
    subs.push(cx.subscribe_in(&in_account, w, |this, _, ev: &FieldEvent, w, cx| {
        match ev {
            FieldEvent::Blurred => {
                this.validate_account_field(cx);
            }
            FieldEvent::Changed(_) => {
                this.auth_error = None;
                if !this.in_account.read(cx).value(cx).is_empty() {
                    this.validate_account_field(cx);
                }
            }
            FieldEvent::Submitted => this.submit_auth(w, cx),
            _ => {}
        }
        cx.notify();
    }));
    subs.push(cx.subscribe_in(&in_password, w, |this, _, ev: &FieldEvent, w, cx| {
        match ev {
            FieldEvent::Blurred => {
                this.validate_password_field(cx);
            }
            FieldEvent::Changed(_) => {
                this.auth_error = None;
                if !this.in_password.read(cx).value(cx).is_empty() {
                    this.validate_password_field(cx);
                }
                if this.auth_mode == AuthMode::Register
                    && !this.in_confirm_password.read(cx).value(cx).is_empty()
                {
                    this.validate_confirm_password_field(cx);
                }
            }
            FieldEvent::Submitted => this.submit_auth(w, cx),
            _ => {}
        }
        cx.notify();
    }));
    subs.push(cx.subscribe_in(&in_confirm_password, w, |this, _, ev: &FieldEvent, w, cx| {
        match ev {
            FieldEvent::Blurred => {
                if this.auth_mode == AuthMode::Register {
                    this.validate_confirm_password_field(cx);
                }
            }
            FieldEvent::Changed(_) => {
                this.auth_error = None;
                if this.auth_mode == AuthMode::Register {
                    this.validate_confirm_password_field(cx);
                }
            }
            FieldEvent::Submitted => this.submit_auth(w, cx),
            _ => {}
        }
        cx.notify();
    }));
    subs.push(cx.subscribe_in(&in_nick, w, |this, _, ev: &FieldEvent, _, cx| {
        if matches!(ev, FieldEvent::Blurred | FieldEvent::Changed(_)) {
            this.validate_nick_field(cx);
            cx.notify();
        }
    }));
    subs.push(cx.subscribe_in(&in_avatar, w, |this, _, ev: &FieldEvent, _, cx| {
        if matches!(ev, FieldEvent::Blurred | FieldEvent::Changed(_)) {
            this.validate_avatar_field(cx);
            cx.notify();
        }
    }));
    subs.push(cx.subscribe_in(&in_old_pass, w, |this, _, ev: &FieldEvent, _, cx| {
        if matches!(ev, FieldEvent::Blurred | FieldEvent::Changed(_)) {
            this.validate_old_pass_field(cx);
            cx.notify();
        }
    }));
    subs.push(cx.subscribe_in(&in_new_pass, w, |this, _, ev: &FieldEvent, _, cx| {
        if matches!(ev, FieldEvent::Blurred | FieldEvent::Changed(_)) {
            this.validate_new_pass_field(cx);
            cx.notify();
        }
    }));

    FormFieldsBundle {
        in_server,
        in_org,
        in_account,
        in_password,
        in_confirm_password,
        in_nick,
        in_avatar,
        in_old_pass,
        in_new_pass,
        subs,
    }
}

fn make_editor(
    placeholder: &str,
    initial: &str,
    mode: InputMode,
    w: &mut Window,
    cx: &mut Context<KChatApp>,
) -> Entity<Editor> {
    let ph: SharedString = placeholder.to_string().into();
    let init = initial.to_string();
    cx.new(|cx| {
        let mut e = Editor::new(ph.clone(), mode, w, cx);
        e.set_placeholder(ph);
        e.font_size = 13.5;
        if !init.is_empty() {
            e.set_value(init, w, cx);
        }
        e
    })
}

impl KChatApp {
    pub fn new(w: &mut Window, cx: &mut Context<Self>) -> Self {
        let forms = build_form_fields(
            "http://127.0.0.1:9003",
            "100001",
            "",
            "",
            "",
            "",
            "",
            "",
            "",
            w,
            cx,
        );
        // Focus Account field immediately on launch so the user can start typing right away.
        forms.in_account.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));

        let ed_conv_search = make_editor("搜索会话或消息…", "", InputMode::Search, w, cx);
        let ed_msg_search = make_editor("在当前会话中搜索…", "", InputMode::Search, w, cx);
        let ed_composer = make_editor("输入消息，Enter 发送…", "", InputMode::Single, w, cx);

        let ed_user_search = make_editor("搜索用户 ID、昵称或账号…", "", InputMode::Search, w, cx);
        let ed_group_name = make_editor("群聊名称…", "", InputMode::Single, w, cx);
        let ed_announcement = make_editor("输入群公告内容…", "", InputMode::Single, w, cx);
        let ed_friend_alias = make_editor("设置好友备注…", "", InputMode::Single, w, cx);
        let ed_feedback = make_editor("提交建议或问题反馈…", "", InputMode::Single, w, cx);
        let ed_cmd = make_editor("跳转到会话、联系人或快捷命令…", "", InputMode::Search, w, cx);
        let ed_tag_name = make_editor("新标签名称（如：工作 / VIP）", "", InputMode::Single, w, cx);

        let mut subs = Vec::new();
        subs.push(cx.subscribe_in(&ed_composer, w, |this, _, ev: &EditEvent, w, cx| {
            if *ev == EditEvent::Submitted {
                this.send_composer_message(w, cx);
            } else if *ev == EditEvent::Changed {
                cx.notify();
            }
        }));
        subs.push(cx.subscribe_in(&ed_conv_search, w, |_, _, ev: &EditEvent, _, cx| {
            if *ev == EditEvent::Changed {
                cx.notify();
            }
        }));
        subs.push(cx.subscribe_in(&ed_msg_search, w, |_, _, ev: &EditEvent, _, cx| {
            if *ev == EditEvent::Changed {
                cx.notify();
            }
        }));
        subs.push(cx.subscribe_in(&ed_user_search, w, |this, _, ev: &EditEvent, w, cx| {
            if *ev == EditEvent::Submitted {
                this.do_search_users(w, cx);
            } else if *ev == EditEvent::Changed {
                cx.notify();
            }
        }));
        subs.push(cx.subscribe_in(&ed_cmd, w, |this, _, ev: &EditEvent, _, cx| {
            if *ev == EditEvent::Escape {
                this.modal = None;
                cx.notify();
            } else if *ev == EditEvent::Changed {
                cx.notify();
            }
        }));

        Self {
            accent: KuiAccent::Neutral,
            nav: NavSection::Chats,
            toast: None,
            modal: None,
            ws_connected: false,
            ws_status_text: "离线".into(),
            auth_mode: AuthMode::Login,
            auth_busy: false,
            auth_error: None,
            auth_server_ok: None,
            session: None,
            ws: None,
            _ws_task: None,
            in_server: forms.in_server,
            in_org: forms.in_org,
            in_account: forms.in_account,
            in_password: forms.in_password,
            in_confirm_password: forms.in_confirm_password,
            ed_conv_search,
            ed_msg_search,
            ed_composer,
            ed_user_search,
            ed_group_name,
            ed_announcement,
            ed_friend_alias,
            in_nick: forms.in_nick,
            in_avatar: forms.in_avatar,
            in_old_pass: forms.in_old_pass,
            in_new_pass: forms.in_new_pass,
            ed_feedback,
            ed_cmd,
            ed_tag_name,
            conv_filter: ConvFilter::All,
            active_tag_filter: None,
            conversations: Vec::new(),
            active_conv: None,
            messages: HashMap::new(),
            pinned_msgs: HashMap::new(),
            online_map: HashMap::new(),
            user_tags: Vec::new(),
            conv_scroll: ScrollHandle::new(),
            msg_scroll: ScrollHandle::new(),
            prev_msg_len: 0,
            inspector_open: false,
            msg_search_open: false,
            emoji_picker_open: false,
            react_target_msg: None,
            reply_to: None,
            editing_msg: None,
            selected_group_members: HashSet::new(),
            active_group_detail: None,
            client_seq: 1,
            contacts_tab: ContactsTab::Friends,
            friends: Vec::new(),
            groups: Vec::new(),
            search_users_result: Vec::new(),
            favorites: Vec::new(),
            mini_apps: Vec::new(),
            _subs: subs,
            _form_subs: forms.subs,
        }
    }

    pub fn switch_language(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        toggle_language(cx);
        let sv = self.in_server.read(cx).value(cx).to_string();
        let ov = self.in_org.read(cx).value(cx).to_string();
        let av = self.in_account.read(cx).value(cx).to_string();
        let pv = self.in_password.read(cx).value(cx).to_string();
        let cv = self.in_confirm_password.read(cx).value(cx).to_string();
        let nv = self.in_nick.read(cx).value(cx).to_string();
        let avt = self.in_avatar.read(cx).value(cx).to_string();
        let op = self.in_old_pass.read(cx).value(cx).to_string();
        let np = self.in_new_pass.read(cx).value(cx).to_string();
        let forms = build_form_fields(&sv, &ov, &av, &pv, &cv, &nv, &avt, &op, &np, w, cx);
        self.in_server = forms.in_server;
        self.in_org = forms.in_org;
        self.in_account = forms.in_account;
        self.in_password = forms.in_password;
        self.in_confirm_password = forms.in_confirm_password;
        self.in_nick = forms.in_nick;
        self.in_avatar = forms.in_avatar;
        self.in_old_pass = forms.in_old_pass;
        self.in_new_pass = forms.in_new_pass;
        self._form_subs = forms.subs;
        cx.notify();
    }

    pub fn clear_auth_validation(&mut self, cx: &mut Context<Self>) {
        self.auth_error = None;
        self.in_server.update(cx, |f, cx| f.set_error("", cx));
        self.in_org.update(cx, |f, cx| f.set_error("", cx));
        self.in_account.update(cx, |f, cx| f.set_error("", cx));
        self.in_password.update(cx, |f, cx| f.set_error("", cx));
        self.in_confirm_password.update(cx, |f, cx| f.set_error("", cx));
    }

    pub fn validate_server_field(&mut self, cx: &mut Context<Self>) -> bool {
        let v = self.in_server.read(cx).value(cx).trim().to_string();
        let msg = if v.is_empty() {
            tr(cx, "Server URL is required", "请输入服务地址")
        } else if !(v.starts_with("http://") || v.starts_with("https://")) {
            tr(cx, "Must start with http:// or https://", "需以 http:// 或 https:// 开头")
        } else {
            let host = v
                .trim_start_matches("http://")
                .trim_start_matches("https://")
                .split('/')
                .next()
                .unwrap_or("");
            if host.is_empty() || host.contains(char::is_whitespace) {
                tr(cx, "Enter a valid host address", "请输入有效的服务主机地址")
            } else {
                ""
            }
        };
        let err = msg.to_string();
        self.in_server.update(cx, |f, cx| f.set_error(err, cx));
        msg.is_empty()
    }

    pub fn validate_org_field(&mut self, cx: &mut Context<Self>) -> bool {
        let v = self.in_org.read(cx).value(cx).trim().to_string();
        let msg = if v.is_empty() {
            tr(cx, "Org ID required (default 100001)", "请填写组织 ID（默认 100001）")
        } else if v.len() > 32
            || !v.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
        {
            tr(cx, "Use letters, digits, - or _", "仅支持字母、数字、- 和 _")
        } else {
            ""
        };
        let err = msg.to_string();
        self.in_org.update(cx, |f, cx| f.set_error(err, cx));
        msg.is_empty()
    }

    pub fn validate_account_field(&mut self, cx: &mut Context<Self>) -> bool {
        let v = self.in_account.read(cx).value(cx).trim().to_string();
        let is_reg = self.auth_mode == AuthMode::Register;
        let msg = if v.is_empty() {
            tr(cx, "Account is required", "请输入账号")
        } else if v.contains(char::is_whitespace) {
            tr(cx, "Account cannot contain spaces", "账号不能包含空格")
        } else if is_reg
            && (v.len() < 3
                || v.len() > 32
                || !v.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '.')))
        {
            tr(cx, "3–32 chars: letters, digits, . _ -", "注册账号需 3–32 位字母、数字或 . _ -")
        } else if !is_reg && v.len() < 2 {
            tr(cx, "Account must be at least 2 chars", "账号长度至少 2 位")
        } else {
            ""
        };
        let err = msg.to_string();
        self.in_account.update(cx, |f, cx| f.set_error(err, cx));
        msg.is_empty()
    }

    pub fn validate_password_field(&mut self, cx: &mut Context<Self>) -> bool {
        let v = self.in_password.read(cx).value(cx).to_string();
        let is_reg = self.auth_mode == AuthMode::Register;
        let min_len = if is_reg { 6 } else { 4 };
        let msg = if v.is_empty() {
            tr(cx, "Password is required", "请输入密码")
        } else if v.len() < min_len {
            if is_reg {
                tr(cx, "Password must be at least 6 characters", "注册密码至少需要 6 位字符")
            } else {
                tr(cx, "Password must be at least 4 characters", "密码长度至少 4 位字符")
            }
        } else {
            ""
        };
        let err = msg.to_string();
        self.in_password.update(cx, |f, cx| f.set_error(err, cx));
        msg.is_empty()
    }

    pub fn validate_confirm_password_field(&mut self, cx: &mut Context<Self>) -> bool {
        if self.auth_mode != AuthMode::Register {
            self.in_confirm_password.update(cx, |f, cx| f.set_error("", cx));
            return true;
        }
        let pass = self.in_password.read(cx).value(cx).to_string();
        let conf = self.in_confirm_password.read(cx).value(cx).to_string();
        let msg = if conf.is_empty() {
            tr(cx, "Please confirm your password", "请再次输入密码确认")
        } else if conf != pass {
            tr(cx, "Passwords do not match", "两次输入的密码不一致")
        } else {
            ""
        };
        let err = msg.to_string();
        self.in_confirm_password.update(cx, |f, cx| f.set_error(err, cx));
        msg.is_empty()
    }

    pub fn validate_auth_form(&mut self, w: &mut Window, cx: &mut Context<Self>) -> bool {
        let ok_server = self.validate_server_field(cx);
        let ok_org = self.validate_org_field(cx);
        let ok_account = self.validate_account_field(cx);
        let ok_password = self.validate_password_field(cx);
        let ok_confirm = self.validate_confirm_password_field(cx);

        if !ok_server {
            self.in_server.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
            return false;
        }
        if !ok_org {
            self.in_org.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
            return false;
        }
        if !ok_account {
            self.in_account.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
            return false;
        }
        if !ok_password {
            self.in_password.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
            return false;
        }
        if !ok_confirm {
            self.in_confirm_password.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
            return false;
        }
        true
    }

    pub fn check_auth_server(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        let ok_s = self.validate_server_field(cx);
        let ok_o = self.validate_org_field(cx);
        if !ok_s {
            self.in_server.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
            cx.notify();
            return;
        }
        if !ok_o {
            self.in_org.read(cx).editor().update(cx, |e, cx| e.focus(w, cx));
            cx.notify();
            return;
        }
        let server_url = self.in_server.read(cx).value(cx).trim().to_string();
        let org_id = self.in_org.read(cx).value(cx).trim().to_string();
        self.auth_error = None;
        self.auth_server_ok = None;
        match ApiClient::resolve_org(&server_url, &org_id) {
            Ok(setting) => {
                self.auth_server_ok = Some(format!(
                    "{} {} · appkey: {}",
                    tr(cx, "Server ready · Org", "服务连通正常 · 组织"),
                    org_id,
                    setting.app_key
                ));
            }
            Err(e) => {
                self.auth_error = Some(e);
            }
        }
        cx.notify();
    }

    pub fn validate_nick_field(&mut self, cx: &mut Context<Self>) -> bool {
        let v = self.in_nick.read(cx).value(cx).trim().to_string();
        let msg = if v.is_empty() {
            tr(cx, "Display name is required", "昵称不能为空")
        } else if v.chars().count() > 40 {
            tr(cx, "Max 40 characters", "昵称最多 40 个字符")
        } else {
            ""
        };
        let err = msg.to_string();
        self.in_nick.update(cx, |f, cx| f.set_error(err, cx));
        msg.is_empty()
    }

    pub fn validate_avatar_field(&mut self, cx: &mut Context<Self>) -> bool {
        let v = self.in_avatar.read(cx).value(cx).trim().to_string();
        let msg = if !v.is_empty()
            && !(v.starts_with("http://") || v.starts_with("https://") || v.starts_with('/'))
        {
            tr(cx, "Use an http(s):// or / path", "需以 http(s):// 或 / 开头")
        } else {
            ""
        };
        let err = msg.to_string();
        self.in_avatar.update(cx, |f, cx| f.set_error(err, cx));
        msg.is_empty()
    }

    pub fn validate_old_pass_field(&mut self, cx: &mut Context<Self>) -> bool {
        let v = self.in_old_pass.read(cx).value(cx).to_string();
        let msg = if v.is_empty() {
            tr(cx, "Current password is required", "请输入当前密码")
        } else {
            ""
        };
        let err = msg.to_string();
        self.in_old_pass.update(cx, |f, cx| f.set_error(err, cx));
        msg.is_empty()
    }

    pub fn validate_new_pass_field(&mut self, cx: &mut Context<Self>) -> bool {
        let old_p = self.in_old_pass.read(cx).value(cx).to_string();
        let new_p = self.in_new_pass.read(cx).value(cx).to_string();
        let msg = if new_p.is_empty() {
            tr(cx, "New password is required", "请输入新密码")
        } else if new_p.len() < 6 {
            tr(cx, "At least 6 characters", "新密码至少 6 位字符")
        } else if !old_p.is_empty() && new_p == old_p {
            tr(cx, "Must differ from current password", "新密码不能与当前密码相同")
        } else {
            ""
        };
        let err = msg.to_string();
        self.in_new_pass.update(cx, |f, cx| f.set_error(err, cx));
        msg.is_empty()
    }

    pub fn notify_toast(&mut self, msg: impl Into<SharedString>, cx: &mut Context<Self>) {
        self.toast = Some((msg.into(), Instant::now()));
        cx.notify();
    }

    pub fn api_client(&self) -> Option<ApiClient> {
        let s = self.session.as_ref()?;
        Some(ApiClient::new(&s.server_url, &s.app_key, &s.authorization))
    }

    pub fn total_unread(&self) -> i64 {
        self.conversations
            .iter()
            .filter(|c| !c.undisturb)
            .map(|c| c.unread_count)
            .sum()
    }

    pub fn submit_auth(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        if self.auth_busy {
            return;
        }
        if !self.validate_auth_form(w, cx) {
            self.auth_error = None;
            cx.notify();
            return;
        }
        let server_url = self.in_server.read(cx).value(cx).trim().to_string();
        let org_id = self.in_org.read(cx).value(cx).trim().to_string();
        let account = self.in_account.read(cx).value(cx).trim().to_string();
        let password = self.in_password.read(cx).value(cx).to_string();

        self.auth_busy = true;
        self.auth_error = None;
        self.auth_server_ok = None;
        cx.notify();

        let mode = self.auth_mode;
        let res = (|| -> Result<Session, String> {
            let setting = ApiClient::resolve_org(&server_url, &org_id)?;
            let app_server = setting
                .app_servers
                .first()
                .cloned()
                .unwrap_or_else(|| server_url.clone());
            let api = ApiClient::new(&app_server, &setting.app_key, "");
            let auth = match mode {
                AuthMode::Login => api.login(&account, &password)?,
                AuthMode::Register => api.register(&account, &password)?,
            };
            let nav_servers = api.navigator_servers(&auth.im_token).unwrap_or_default();
            let ws_host = nav_servers
                .first()
                .or_else(|| setting.im_servers.first())
                .cloned()
                .unwrap_or_else(|| "127.0.0.1:9003".into());
            Ok(Session {
                server_url: app_server,
                org_id,
                app_key: setting.app_key,
                ws_host,
                user_id: auth.user_id,
                nickname: if auth.nickname.is_empty() { account } else { auth.nickname },
                avatar: auth.avatar,
                authorization: auth.authorization,
                im_token: auth.im_token,
                ws_session_id: String::new(),
            })
        })();

        self.auth_busy = false;
        match res {
            Ok(sess) => {
                let nick = sess.nickname.clone();
                let av = sess.avatar.clone();
                self.in_nick.update(cx, |f, cx| {
                    f.set_value(nick, w, cx);
                    f.set_error("", cx);
                });
                self.in_avatar.update(cx, |f, cx| {
                    f.set_value(av, w, cx);
                    f.set_error("", cx);
                });
                self.start_session(sess, cx);
                self.notify_toast(tr(cx, "Signed in to KChat", "已登录 KChat"), cx);
            }
            Err(e) => {
                self.auth_error = Some(e);
            }
        }
        cx.notify();
    }

    pub fn start_session(&mut self, sess: Session, cx: &mut Context<Self>) {
        if let Some(old) = self.ws.take() {
            old.disconnect();
        }
        let dev_id = format!("kchat-mac-{}", sess.user_id);
        let (handle, rx) = WsHandle::connect(
            sess.ws_host.clone(),
            sess.app_key.clone(),
            sess.im_token.clone(),
            dev_id,
        );
        self.session = Some(sess);
        self.ws = Some(handle);
        self.ws_connected = false;
        self.ws_status_text = "连接中…".into();
        self.nav = NavSection::Chats;

        let task = cx.spawn(async move |this, cx| {
            while let Ok(ev) = rx.recv().await {
                if this
                    .update(cx, |app, cx| {
                        app.handle_ws_event(ev, cx);
                    })
                    .is_err()
                {
                    break;
                }
            }
        });
        self._ws_task = Some(task);
        self.refresh_http_data(cx);
    }

    pub fn logout(&mut self, cx: &mut Context<Self>) {
        if let Some(ws) = self.ws.take() {
            ws.disconnect();
        }
        self._ws_task = None;
        self.session = None;
        self.ws_connected = false;
        self.conversations.clear();
        self.messages.clear();
        self.friends.clear();
        self.groups.clear();
        self.active_conv = None;
        self.modal = None;
        self.inspector_open = false;
        self.notify_toast(tr(cx, "Signed out", "已退出登录"), cx);
        cx.notify();
    }

    pub fn refresh_http_data(&mut self, cx: &mut Context<Self>) {
        let Some(api) = self.api_client() else { return };
        if let Ok(fr) = api.list_friends() {
            let uids: Vec<String> = fr.iter().map(|u| u.user_id.clone()).collect();
            if let Ok(sts) = api.query_online_status(&uids) {
                for (uid, onl) in sts {
                    self.online_map.insert(uid, onl);
                }
            }
            if let Some(ws) = &self.ws
                && !uids.is_empty() {
                    ws.query("sub_status", "sub_user_status", "", pb::enc_user_ids(&uids));
                }
            self.friends = fr;
        }
        if let Ok(grps) = api.list_my_groups() {
            self.groups = grps;
        }
        if let Ok(apps) = api.list_applications() {
            self.mini_apps = apps;
        }
        cx.notify();
    }

    pub fn refresh_ws_bootstrap(&mut self) {
        if let Some(ws) = &self.ws {
            ws.query("qry_convers", "qry_convers", "", pb::enc_qry_convers(100));
            ws.query("qry_tags", "qry_user_conver_tags", "", Vec::new());
            ws.query("qry_favs", "qry_favorite_msgs", "", pb::enc_qry_convers(50));
            let uids: Vec<String> = self.friends.iter().map(|u| u.user_id.clone()).collect();
            if !uids.is_empty() {
                ws.query("sub_status", "sub_user_status", "", pb::enc_user_ids(&uids));
            }
        }
    }

    fn handle_ws_event(&mut self, ev: WsEvent, cx: &mut Context<Self>) {
        match ev {
            WsEvent::Connected { session, .. } => {
                self.ws_connected = true;
                self.ws_status_text = "已连接".into();
                if let Some(s) = &mut self.session {
                    s.ws_session_id = session;
                }
                self.refresh_ws_bootstrap();
                if let Some(key) = self.active_conv.clone() {
                    self.load_conversation_details(&key);
                }
            }
            WsEvent::Disconnected(reason) => {
                self.ws_connected = false;
                self.ws_status_text = format!("重连中 ({reason})");
            }
            WsEvent::OnlineStatus { user_id, online } => {
                self.online_map.insert(user_id, online);
            }
            WsEvent::PublishAck {
                client_uid,
                code,
                msg_id,
                msg_seq,
                timestamp,
            } => {
                if code != 0 {
                    let hint = match code {
                        12007 => "消息触发敏感词或拦截策略 (12007)",
                        12005 => "已被对方拉黑，无法发送 (12005)",
                        12010 => "您已被全局禁言 (12010)",
                        13003 => "当前群组已开启禁言 (13003)",
                        _ => "发送失败",
                    };
                    self.notify_toast(format!("{hint} [{code}]"), cx);
                    // Remove optimistic message on rejection
                    for list in self.messages.values_mut() {
                        list.retain(|m| m.client_uid != client_uid);
                    }
                } else {
                    for list in self.messages.values_mut() {
                        if let Some(m) = list.iter_mut().find(|m| m.client_uid == client_uid) {
                            m.msg_id = msg_id.clone();
                            m.msg_seq = msg_seq;
                            m.msg_time = timestamp;
                        }
                    }
                    if let Some(ws) = &self.ws {
                        ws.query("qry_convers", "qry_convers", "", pb::enc_qry_convers(100));
                    }
                }
            }
            WsEvent::IncomingMsg(down) => {
                let my_uid = self
                    .session
                    .as_ref()
                    .map(|s| s.user_id.as_str())
                    .unwrap_or("");
                let msg = down_msg_to_chat_msg(&down, my_uid);
                let key = ConvKey::new(&msg.target_id, msg.channel_type);
                let is_active = self.active_conv.as_ref() == Some(&key);

                let list = self.messages.entry(key.clone()).or_default();
                if let Some(existing) = list
                    .iter_mut()
                    .find(|m| (!m.msg_id.is_empty() && m.msg_id == msg.msg_id) || (!m.client_uid.is_empty() && m.client_uid == msg.client_uid))
                {
                    *existing = msg.clone();
                } else {
                    list.push(msg.clone());
                }

                // Update or insert conversation row
                if let Some(conv) = self.conversations.iter_mut().find(|c| c.key == key) {
                    conv.preview = msg.text.clone();
                    conv.sort_time = msg.msg_time;
                    if !is_active && !msg.is_send {
                        conv.unread_count += 1;
                    }
                } else {
                    let title = if key.channel_type == 2 {
                        down.group_info
                            .as_ref()
                            .map(|g| g.group_name.clone())
                            .filter(|s| !s.is_empty())
                            .unwrap_or_else(|| key.target_id.clone())
                    } else {
                        down.target_user
                            .as_ref()
                            .map(|u| u.nickname.clone())
                            .filter(|s| !s.is_empty())
                            .unwrap_or_else(|| msg.sender_name.clone())
                    };
                    self.conversations.insert(
                        0,
                        ConversationItem {
                            key: key.clone(),
                            title,
                            preview: msg.text.clone(),
                            sort_time: msg.msg_time,
                            unread_count: if is_active || msg.is_send { 0 } else { 1 },
                            is_top: false,
                            undisturb: false,
                            unread_tag: false,
                            member_count: msg.member_count,
                            is_mute: false,
                            tags: Vec::new(),
                        },
                    );
                }
                self.sort_conversations();

                if is_active && !msg.is_send && !msg.msg_id.is_empty()
                    && let Some(ws) = &self.ws {
                        ws.query("mark_read", "mark_read", "", pb::enc_mark_read(&[msg.msg_id]));
                        ws.query("clear_unread", "clear_unread", "", pb::enc_conver_action(&key.target_id, key.channel_type, None, None));
                    }
            }
            WsEvent::QueryAck { tag, code, data } => {
                self.handle_query_ack(&tag, code, &data, cx);
            }
        }
        cx.notify();
    }

    fn handle_query_ack(&mut self, tag: &str, code: i32, data: &[u8], cx: &mut Context<Self>) {
        if tag == "qry_convers" && code == 0 {
            let mut items: Vec<ConversationItem> = pb::decode_conversations_list(data)
                .iter()
                .map(conv_pb_to_item)
                .collect();
            // Preserve local tag associations
            for it in &mut items {
                if let Some(old) = self.conversations.iter().find(|c| c.key == it.key) {
                    it.tags = old.tags.clone();
                }
            }
            self.conversations = items;
            self.sort_conversations();
            if self.active_conv.is_none()
                && let Some(first) = self.conversations.first().map(|c| c.key.clone()) {
                    self.select_conversation(first, cx);
                }
            let peer_uids: Vec<String> = self
                .conversations
                .iter()
                .filter(|c| c.key.channel_type == 1)
                .map(|c| c.key.target_id.clone())
                .collect();
            if !peer_uids.is_empty()
                && let Some(ws) = &self.ws {
                    ws.query("sub_status", "sub_user_status", "", pb::enc_user_ids(&peer_uids));
                }
        } else if let Some(rest) = tag.strip_prefix("hismsgs:") {
            if code == 0 {
                let mut parts = rest.splitn(2, ':');
                let ch: i32 = parts.next().and_then(|s| s.parse().ok()).unwrap_or(1);
                let tid = parts.next().unwrap_or("");
                let key = ConvKey::new(tid, ch);
                let my_uid = self.session.as_ref().map(|s| s.user_id.as_str()).unwrap_or("");
                let mut msgs: Vec<ChatMessage> = pb::decode_down_msgs_list(data)
                    .iter()
                    .map(|d| down_msg_to_chat_msg(d, my_uid))
                    .collect();
                msgs.sort_by_key(|m| (m.msg_time, m.msg_seq));
                let mids: Vec<String> = msgs.iter().map(|m| m.msg_id.clone()).filter(|s| !s.is_empty()).collect();
                if let Some(ws) = &self.ws {
                    if !mids.is_empty() {
                        ws.query(format!("exset:{}", key.id_str()), "qry_msg_exset", "", pb::enc_qry_msg_exset(&mids));
                    }
                    let unread_mids: Vec<String> = msgs
                        .iter()
                        .filter(|m| !m.is_send && !m.msg_id.is_empty())
                        .map(|m| m.msg_id.clone())
                        .collect();
                    if !unread_mids.is_empty() {
                        ws.query("mark_read", "mark_read", "", pb::enc_mark_read(&unread_mids));
                    }
                }
                self.messages.insert(key, msgs);
            }
        } else if let Some(rest) = tag.strip_prefix("exset:") {
            if code == 0 {
                let mut parts = rest.splitn(2, ':');
                let ch: i32 = parts.next().and_then(|s| s.parse().ok()).unwrap_or(1);
                let tid = parts.next().unwrap_or("");
                let key = ConvKey::new(tid, ch);
                let map: HashMap<String, Vec<pb::MsgExtItemPb>> = pb::decode_msg_exset_resp(data).into_iter().collect();
                if let Some(msgs) = self.messages.get_mut(&key) {
                    for m in msgs {
                        if let Some(items) = map.get(&m.msg_id) {
                            m.reactions = merge_reactions(items);
                        }
                    }
                }
            }
        } else if let Some(rest) = tag.strip_prefix("topmsg:") {
            let mut parts = rest.splitn(2, ':');
            let ch: i32 = parts.next().and_then(|s| s.parse().ok()).unwrap_or(1);
            let tid = parts.next().unwrap_or("");
            let key = ConvKey::new(tid, ch);
            let my_uid = self.session.as_ref().map(|s| s.user_id.as_str()).unwrap_or("");
            if code == 0 {
                if let Some(dm) = pb::decode_top_msg(data) {
                    self.pinned_msgs.insert(key, down_msg_to_chat_msg(&dm, my_uid));
                } else {
                    self.pinned_msgs.remove(&key);
                }
            }
        } else if tag == "qry_favs" && code == 0 {
            self.favorites = pb::decode_favorite_msgs(data);
        } else if tag == "qry_tags" && code == 0 {
            self.user_tags = pb::decode_conver_tags(data);
        } else if let Some(mid) = tag.strip_prefix("readdet:") {
            if code == 0 {
                let detail = pb::decode_read_detail(data);
                self.modal = Some(ModalKind::ReadDetail {
                    msg_id: mid.to_string(),
                    detail,
                });
            }
        } else if let Some(rid) = tag.strip_prefix("rtc_qry:") {
            if code == 0 {
                let rpb = pb::decode_rtc_room(data);
                let my_uid = self.session.as_ref().map(|s| s.user_id.as_str()).unwrap_or("");
                let members: Vec<(String, String, i32)> = rpb
                    .members
                    .iter()
                    .map(|m| {
                        let nm = if !m.user.nickname.is_empty() {
                            m.user.nickname.clone()
                        } else {
                            m.user.user_id.clone()
                        };
                        (m.user.user_id.clone(), nm, m.state)
                    })
                    .collect();
                let joined = members.iter().any(|(u, _, st)| u == my_uid && *st == 2);
                let peer_name = if let Some(ModalKind::RtcCall(old)) = &self.modal {
                    old.peer_name.clone()
                } else {
                    rid.to_string()
                };
                self.modal = Some(ModalKind::RtcCall(RtcRoomView {
                    room_id: rpb.room_id,
                    room_type: rpb.room_type,
                    peer_name,
                    owner_id: rpb.owner.user_id,
                    members,
                    joined,
                }));
            } else if code == 16001 {
                self.modal = None;
                self.notify_toast(tr(cx, "Call ended", "通话已结束"), cx);
            }
        } else if tag.starts_with("rtc_create:") {
            let rid = tag.trim_start_matches("rtc_create:");
            if code == 0 {
                if let Some(ws) = &self.ws {
                    ws.query(format!("rtc_qry:{rid}"), "rtc_qry", rid, Vec::new());
                }
            } else {
                self.notify_toast(format!("无法发起通话 (code {code})"), cx);
            }
        }
    }

    pub fn sort_conversations(&mut self) {
        self.conversations.sort_by(|a, b| {
            b.is_top
                .cmp(&a.is_top)
                .then_with(|| b.sort_time.cmp(&a.sort_time))
        });
    }

    pub fn select_conversation(&mut self, key: ConvKey, cx: &mut Context<Self>) {
        self.active_conv = Some(key.clone());
        self.reply_to = None;
        self.editing_msg = None;
        self.react_target_msg = None;
        self.emoji_picker_open = false;
        self.prev_msg_len = 0;

        if let Some(c) = self.conversations.iter_mut().find(|c| c.key == key) {
            c.unread_count = 0;
            c.unread_tag = false;
        }
        self.load_conversation_details(&key);
        cx.notify();
    }

    pub fn open_or_create_conversation(&mut self, target_id: String, ch_type: i32, title: String, cx: &mut Context<Self>) {
        let key = ConvKey::new(&target_id, ch_type);
        if !self.conversations.iter().any(|c| c.key == key) {
            self.conversations.insert(
                0,
                ConversationItem {
                    key: key.clone(),
                    title,
                    preview: String::new(),
                    sort_time: chrono::Utc::now().timestamp_millis(),
                    unread_count: 0,
                    is_top: false,
                    undisturb: false,
                    unread_tag: false,
                    member_count: 0,
                    is_mute: false,
                    tags: Vec::new(),
                },
            );
            if let Some(ws) = &self.ws {
                ws.query("add_conver", "add_conver", "", pb::enc_add_conver(&target_id, ch_type));
            }
        }
        self.nav = NavSection::Chats;
        self.modal = None;
        self.select_conversation(key, cx);
    }

    pub fn load_conversation_details(&mut self, key: &ConvKey) {
        if let Some(ws) = &self.ws {
            ws.query(
                format!("hismsgs:{}", key.id_str()),
                "qry_hismsgs",
                "",
                pb::enc_qry_hismsgs(&key.target_id, key.channel_type, 0, 50),
            );
            ws.query(
                "clear_unread",
                "clear_unread",
                "",
                pb::enc_conver_action(&key.target_id, key.channel_type, None, None),
            );
            ws.query(
                format!("topmsg:{}", key.id_str()),
                "get_top_msg",
                "",
                pb::enc_top_msg(&key.target_id, key.channel_type, ""),
            );
        }
        if key.channel_type == 2 {
            if let Some(api) = self.api_client() {
                let info = api.get_group_info(&key.target_id).ok();
                let members = api.list_group_members(&key.target_id).unwrap_or_default();
                let ann = api.get_group_announcement(&key.target_id).unwrap_or_default();
                let is_mute = self
                    .conversations
                    .iter()
                    .find(|c| c.key == *key)
                    .map(|c| c.is_mute)
                    .unwrap_or(false);
                self.active_group_detail = Some(GroupDetailState {
                    group_id: key.target_id.clone(),
                    announcement: ann,
                    is_mute,
                    my_role: info.map(|g| g.my_role).unwrap_or(0),
                    members,
                });
            }
        } else {
            self.active_group_detail = None;
        }
    }

    pub fn send_composer_message(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        let text = self.ed_composer.read(cx).value().trim().to_string();
        if text.is_empty() {
            return;
        }
        let Some(key) = self.active_conv.clone() else { return };

        // Edit mode -> modify_msg
        if let Some((mid, _)) = self.editing_msg.take() {
            let payload = build_text_payload(&text, None, true);
            if let Some(ws) = &self.ws {
                ws.query("modify_msg", "modify_msg", "", pb::enc_modify_msg(&mid, "jg:text", &payload));
            }
            if let Some(list) = self.messages.get_mut(&key)
                && let Some(m) = list.iter_mut().find(|m| m.msg_id == mid) {
                    m.text = text;
                    m.raw_content = payload;
                    m.is_edited = true;
                }
            self.ed_composer.update(cx, |e, cx| e.set_value("", w, cx));
            self.notify_toast(tr(cx, "Message updated", "消息已编辑"), cx);
            cx.notify();
            return;
        }

        let reply_preview = self.reply_to.take().map(|(_, p)| p);
        let payload = build_text_payload(&text, reply_preview.as_deref(), false);
        self.publish_message(&key, "jg:text", &payload, Some(text), reply_preview, None, None, None, cx);
        self.ed_composer.update(cx, |e, cx| e.set_value("", w, cx));
        cx.notify();
    }

    #[allow(clippy::too_many_arguments)]
    pub fn publish_message(
        &mut self,
        key: &ConvKey,
        msg_type: &str,
        raw_payload: &str,
        display_text: Option<String>,
        reply_preview: Option<String>,
        file_name: Option<String>,
        file_url: Option<String>,
        file_size: Option<usize>,
        cx: &mut Context<Self>,
    ) {
        self.client_seq += 1;
        let cuid = format!("kchat-{}-{}", chrono::Utc::now().timestamp_millis(), self.client_seq);
        let now = chrono::Utc::now().timestamp_millis();
        let (my_uid, my_nick) = self
            .session
            .as_ref()
            .map(|s| (s.user_id.clone(), s.nickname.clone()))
            .unwrap_or_default();
        let preview = display_text.unwrap_or_else(|| parse_message_preview(msg_type, raw_payload));

        // Optimistic append
        self.messages.entry(key.clone()).or_default().push(ChatMessage {
            msg_id: String::new(),
            client_uid: cuid.clone(),
            target_id: key.target_id.clone(),
            channel_type: key.channel_type,
            sender_id: my_uid,
            sender_name: my_nick,
            msg_type: msg_type.to_string(),
            raw_content: raw_payload.to_string(),
            text: preview.clone(),
            reply_preview,
            file_name,
            file_url,
            file_size,
            msg_time: now,
            msg_seq: 0,
            is_send: true,
            is_recalled: false,
            is_edited: false,
            is_read: false,
            read_count: 0,
            member_count: 0,
            reactions: Vec::new(),
        });

        if let Some(c) = self.conversations.iter_mut().find(|c| c.key == *key) {
            c.preview = preview;
            c.sort_time = now;
        }
        self.sort_conversations();

        if let Some(ws) = &self.ws {
            ws.publish(key.topic(), &key.target_id, msg_type, raw_payload, 3, cuid);
        }
        cx.notify();
    }

    pub fn pick_and_send_file(&mut self, cx: &mut Context<Self>) {
        let Some(key) = self.active_conv.clone() else { return };
        let Some(api) = self.api_client() else { return };
        let Some(path) = rfd::FileDialog::new().pick_file() else { return };
        let name = path
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("attachment")
            .to_string();
        let bytes = match std::fs::read(&path) {
            Ok(b) => b,
            Err(e) => {
                self.notify_toast(format!("读取文件失败: {e}"), cx);
                return;
            }
        };
        let lower = name.to_lowercase();
        let is_img = lower.ends_with(".png")
            || lower.ends_with(".jpg")
            || lower.ends_with(".jpeg")
            || lower.ends_with(".gif")
            || lower.ends_with(".webp");
        match api.upload_file(&bytes) {
            Ok(up) => {
                let (mtype, raw) = build_file_payload(&name, &up.url, up.size, is_img);
                self.publish_message(
                    &key,
                    &mtype,
                    &raw,
                    None,
                    None,
                    Some(name),
                    Some(up.url),
                    Some(up.size),
                    cx,
                );
                self.notify_toast(tr(cx, "File uploaded and sent", "文件已上传并发送"), cx);
            }
            Err(e) => self.notify_toast(format!("上传失败: {e}"), cx),
        }
    }

    pub fn do_search_users(&mut self, _w: &mut Window, cx: &mut Context<Self>) {
        let kw = self.ed_user_search.read(cx).value().trim().to_string();
        let Some(api) = self.api_client() else { return };
        match api.search_users(&kw) {
            Ok(items) => {
                let my_uid = self.session.as_ref().map(|s| s.user_id.as_str()).unwrap_or("");
                self.search_users_result = items.into_iter().filter(|u| u.user_id != my_uid).collect();
            }
            Err(e) => self.notify_toast(e, cx),
        }
        cx.notify();
    }

    pub fn toggle_reaction(&mut self, msg_id: String, emoji: String, cx: &mut Context<Self>) {
        let Some(key) = self.active_conv.clone() else { return };
        let my_name = self
            .session
            .as_ref()
            .map(|s| s.nickname.clone())
            .unwrap_or_default();
        let already = self
            .messages
            .get(&key)
            .and_then(|list| list.iter().find(|m| m.msg_id == msg_id))
            .is_some_and(|m| m.reactions.iter().any(|r| r.emoji == emoji && r.users.contains(&my_name)));

        if let Some(ws) = &self.ws {
            let topic = if already { "del_msg_exset" } else { "msg_exset" };
            ws.query("msg_ext", topic, "", pb::enc_msg_ext(&msg_id, &emoji, &emoji));
            ws.query(
                format!("exset:{}", key.id_str()),
                "qry_msg_exset",
                "",
                pb::enc_qry_msg_exset(std::slice::from_ref(&msg_id)),
            );
        }
        self.react_target_msg = None;
        cx.notify();
    }

    pub fn start_rtc_call(&mut self, room_type: i32, cx: &mut Context<Self>) {
        let Some(key) = self.active_conv.clone() else { return };
        let peer_name = self
            .conversations
            .iter()
            .find(|c| c.key == key)
            .map(|c| c.title.clone())
            .unwrap_or_else(|| key.target_id.clone());
        let my_uid = self.session.as_ref().map(|s| s.user_id.clone()).unwrap_or_default();
        let my_nick = self.session.as_ref().map(|s| s.nickname.clone()).unwrap_or_default();
        let rid = format!("rtc-{}-{}", key.target_id, chrono::Utc::now().timestamp());
        if let Some(ws) = &self.ws {
            ws.query(
                format!("rtc_create:{rid}"),
                "rtc_create",
                &rid,
                pb::enc_rtc_req(room_type, &rid, ""),
            );
            if key.channel_type == 1 {
                ws.query(
                    format!("rtc_inv:{rid}"),
                    "rtc_invite",
                    &rid,
                    pb::enc_rtc_req(room_type, &rid, &key.target_id),
                );
            }
        }
        self.modal = Some(ModalKind::RtcCall(RtcRoomView {
            room_id: rid,
            room_type,
            peer_name,
            owner_id: my_uid.clone(),
            members: vec![(my_uid, my_nick, 2)],
            joined: true,
        }));
        cx.notify();
    }

    #[cfg(test)]
    pub fn set_auth_mode_for_test(&mut self, mode: AuthMode) {
        self.auth_mode = mode;
    }

    #[cfg(test)]
    pub fn seed_demo_state_for_test(&mut self, _w: &mut Window, _cx: &mut Context<Self>) {
        self.session = Some(Session {
            server_url: "http://127.0.0.1:9003".into(),
            org_id: "100001".into(),
            app_key: "appkey".into(),
            ws_host: "127.0.0.1:9003".into(),
            user_id: "alice".into(),
            nickname: "Alice".into(),
            avatar: String::new(),
            authorization: "tok".into(),
            im_token: "imtok".into(),
            ws_session_id: "sess-1".into(),
        });
        self.ws_connected = true;
        self.ws_status_text = "已连接".into();
        let key = ConvKey::new("bob", 1);
        self.conversations.push(ConversationItem {
            key: key.clone(),
            title: "Bob".into(),
            preview: "Hello from KChat".into(),
            sort_time: 1700000000000,
            unread_count: 2,
            is_top: true,
            undisturb: false,
            unread_tag: false,
            member_count: 0,
            is_mute: false,
            tags: vec!["work".into()],
        });
        self.active_conv = Some(key.clone());
        self.messages.insert(
            key,
            vec![ChatMessage {
                msg_id: "m1".into(),
                client_uid: "c1".into(),
                target_id: "bob".into(),
                channel_type: 1,
                sender_id: "bob".into(),
                sender_name: "Bob".into(),
                msg_type: "jg:text".into(),
                raw_content: "{\"content\":\"Hello from KChat\"}".into(),
                text: "Hello from KChat".into(),
                reply_preview: None,
                file_name: None,
                file_url: None,
                file_size: None,
                msg_time: 1700000000000,
                msg_seq: 1,
                is_send: false,
                is_recalled: false,
                is_edited: false,
                is_read: true,
                read_count: 1,
                member_count: 2,
                reactions: vec![],
            }],
        );
        self.friends.push(UserItem {
            user_id: "bob".into(),
            nickname: "Bob".into(),
            avatar: String::new(),
            display_name: "Bobby".into(),
        });
        self.groups.push(GroupItem {
            group_id: "g1".into(),
            group_name: "Kense Core".into(),
            group_portrait: String::new(),
            member_count: 5,
            my_role: 2,
        });
    }

    fn render_nav_rail(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let dark = Theme::global(cx).mode == ThemeMode::Dark;
        let nav_sensor = pro_selection_sensor();
        let active_key = match self.nav {
            NavSection::Chats => "chats",
            NavSection::Contacts => "contacts",
            NavSection::Workspace => "workspace",
            NavSection::Settings => "settings",
        };
        let total_unread = self.total_unread();
        let my_name = self
            .session
            .as_ref()
            .map(|s| s.nickname.clone())
            .unwrap_or_else(|| "K".into());

        let items: [(NavSection, &str, ProIcon, &str, i64); 4] = [
            (NavSection::Chats, "chats", ProIcon::Thread, tr(cx, "Chats", "消息"), total_unread),
            (NavSection::Contacts, "contacts", ProIcon::Users, tr(cx, "Contacts", "通讯录"), 0),
            (NavSection::Workspace, "workspace", ProIcon::Grid, tr(cx, "Workspace", "工作台"), 0),
            (NavSection::Settings, "settings", ProIcon::Settings, tr(cx, "Settings", "设置"), 0),
        ];

        div()
            .w(px(64.))
            .h_full()
            .flex_none()
            .bg(p.side_tint)
            .border_r_1()
            .border_color(p.line)
            .py(px(14.))
            .flex()
            .flex_col()
            .items_center()
            .justify_between()
            .child(
                div()
                    .flex()
                    .flex_col()
                    .items_center()
                    .gap(px(14.))
                    // Authentic Kense folded-ribbon brand tile
                    .child(
                        div()
                            .size(px(36.))
                            .rounded(px(9.))
                            .bg(if dark { rgb(0xf4f4f5) } else { rgb(0x171717) })
                            .flex()
                            .items_center()
                            .justify_center()
                            .child(kense_mark(
                                20.,
                                if dark { rgb(0x111113).into() } else { rgb(0xffffff).into() },
                            )),
                    )
                    // Sliding pill navigation items
                    .child(
                        div()
                            .relative()
                            .flex()
                            .flex_col()
                            .items_center()
                            .gap(px(6.))
                            .child(pro_pill_indicator(
                                "kchat-rail-pill",
                                active_key,
                                nav_sensor.clone(),
                                9.,
                                p.select,
                                Some(p.line),
                                false,
                            ))
                            .children(items.into_iter().map(|(sec, key, icon, label, badge_n)| {
                                let selected = self.nav == sec;
                                let fg = if selected { p.strong } else { p.muted };
                                div()
                                    .id(SharedString::from(format!("rail-item-{key}")))
                                    .relative()
                                    .size(px(42.))
                                    .rounded(px(9.))
                                    .flex()
                                    .items_center()
                                    .justify_center()
                                    .cursor_pointer()
                                    .tooltip_text(label)
                                    .hover(|s| s.bg(p.hover))
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.nav = sec;
                                        if sec == NavSection::Contacts {
                                            this.refresh_http_data(cx);
                                        } else if sec == NavSection::Workspace {
                                            if let Some(ws) = &this.ws {
                                                ws.query("qry_favs", "qry_favorite_msgs", "", pb::enc_qry_convers(50));
                                            }
                                            this.refresh_http_data(cx);
                                        }
                                        cx.notify();
                                    }))
                                    .when(selected, |d| d.child(pro_mark_selected(&nav_sensor)))
                                    .child(pro_icon(icon, 18., fg))
                                    .when(badge_n > 0, |d| {
                                        d.child(
                                            div()
                                                .absolute()
                                                .top(px(3.))
                                                .right(px(3.))
                                                .min_w(px(16.))
                                                .h(px(16.))
                                                .px(px(4.))
                                                .rounded_full()
                                                .bg(p.primary)
                                                .flex()
                                                .items_center()
                                                .justify_center()
                                                .child(pro_rolling_number(
                                                    "rail-unread-roll",
                                                    badge_n.min(99) as f64,
                                                    0,
                                                    "",
                                                    if badge_n > 99 { "+" } else { "" },
                                                    10.,
                                                    FontWeight::SEMIBOLD,
                                                    p.on_primary,
                                                )),
                                        )
                                    })
                            })),
                    ),
            )
            // Bottom controls: Cmd+K, Language, Theme, Accent indicator, User avatar
            .child(
                div()
                    .flex()
                    .flex_col()
                    .items_center()
                    .gap(px(8.))
                    .child(pro_icon_btn(
                        "rail-cmdk",
                        "Command Palette",
                        ProIcon::Search,
                        32.,
                        matches!(self.modal, Some(ModalKind::CommandPalette)),
                        cx,
                        |this, w, cx| {
                            this.ed_cmd.update(cx, |e, cx| {
                                e.set_value("", w, cx);
                                e.focus(w, cx);
                            });
                            this.modal = Some(ModalKind::CommandPalette);
                            cx.notify();
                        },
                    ))
                    .child(
                        div()
                            .id("rail-lang-btn")
                            .size(px(32.))
                            .rounded(px(7.))
                            .flex()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .text_size(px(11.))
                            .font_weight(FontWeight::MEDIUM)
                            .text_color(p.muted)
                            .hover(|s| s.bg(p.hover).text_color(p.ink))
                            .on_click(cx.listener(|this, _, w, cx| {
                                this.switch_language(w, cx);
                            }))
                            .child(match UiLanguage::current(cx) {
                                UiLanguage::Chinese => "中",
                                UiLanguage::English => "EN",
                            }),
                    )
                    .child(pro_icon_btn(
                        "rail-theme-btn",
                        "Toggle Light/Dark",
                        if dark { ProIcon::Sparkles } else { ProIcon::Sliders },
                        32.,
                        dark,
                        cx,
                        |_, _, cx| {
                            toggle_theme_mode(cx);
                            cx.notify();
                        },
                    ))
                    // Quick accent cycle dot (matching KUI website header palette)
                    .child(
                        div()
                            .id("rail-accent-cycle")
                            .size(px(28.))
                            .rounded_full()
                            .flex()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .hover(|s| s.bg(p.hover))
                            .on_click(cx.listener(|this, _, _, cx| {
                                let idx = KuiAccent::ALL
                                    .iter()
                                    .position(|&a| a == this.accent)
                                    .unwrap_or(0);
                                let next = KuiAccent::ALL[(idx + 1) % KuiAccent::ALL.len()];
                                this.accent = next;
                                apply_accent(next, cx);
                                let label = next.label(cx).to_string();
                                this.notify_toast(format!("KUI Palette: {label}"), cx);
                            }))
                            .child(
                                div()
                                    .size(px(12.))
                                    .rounded_full()
                                    .bg(self.accent.swatch(dark))
                                    .border_1()
                                    .border_color(p.line_strong),
                            ),
                    )
                    .child(
                        div()
                            .id("rail-avatar")
                            .cursor_pointer()
                            .on_click(cx.listener(|this, _, _, cx| {
                                this.nav = NavSection::Settings;
                                cx.notify();
                            }))
                            .child(pro_person_avatar(
                                &my_name,
                                32.,
                                false,
                                Some(if self.ws_connected {
                                    ProPresence::Online
                                } else {
                                    ProPresence::Away
                                }),
                                cx,
                            )),
                    ),
            )
    }

    fn render_top_status_bar(&mut self, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);
        let dark = Theme::global(cx).mode == ThemeMode::Dark;
        let org = self.session.as_ref().map(|s| s.org_id.clone()).unwrap_or_default();
        let uid = self.session.as_ref().map(|s| s.user_id.clone()).unwrap_or_default();

        div()
            .h(px(40.))
            .w_full()
            .flex_none()
            .px(px(14.))
            .bg(p.side_tint)
            .border_b_1()
            .border_color(p.line)
            .flex()
            .items_center()
            .justify_between()
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap(px(8.))
                    .child(
                        div()
                            .text_size(px(13.))
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(p.strong)
                            .child("KChat"),
                    )
                    .child(
                        div()
                            .text_size(px(12.))
                            .text_color(p.faint)
                            .child("·"),
                    )
                    .child(
                        div()
                            .text_size(px(12.))
                            .text_color(p.muted)
                            .child(format!("Org {org} · {uid}")),
                    )
                    .child(pro_badge(
                        self.ws_status_text.clone(),
                        if self.ws_connected { ProTone::Green } else { ProTone::Amber },
                        true,
                        cx,
                    )),
            )
            // Right: KUI website-style 6-palette accent switcher dots + Cmd+K pill
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap(px(10.))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap(px(5.))
                            .px(px(8.))
                            .py(px(4.))
                            .rounded_full()
                            .bg(p.tray)
                            .border_1()
                            .border_color(p.line)
                            .children(KuiAccent::ALL.into_iter().map(|acc| {
                                let active = self.accent == acc;
                                div()
                                    .id(SharedString::from(format!("top-acc-{}", acc.id())))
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
                    .child(
                        div()
                            .id("top-cmdk-pill")
                            .h(px(24.))
                            .px(px(8.))
                            .rounded(px(6.))
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .cursor_pointer()
                            .hover(|s| s.bg(p.hover))
                            .flex()
                            .items_center()
                            .gap(px(6.))
                            .on_click(cx.listener(|this, _, w, cx| {
                                this.ed_cmd.update(cx, |e, cx| {
                                    e.set_value("", w, cx);
                                    e.focus(w, cx);
                                });
                                this.modal = Some(ModalKind::CommandPalette);
                                cx.notify();
                            }))
                            .child(pro_icon(ProIcon::Search, 12., p.muted))
                            .child(
                                div()
                                    .text_size(px(11.5))
                                    .text_color(p.muted)
                                    .child("⌘K"),
                            ),
                    ),
            )
    }
}

trait TooltipExt {
    fn tooltip_text(self, _label: &str) -> Self;
}
impl TooltipExt for Stateful<Div> {
    fn tooltip_text(self, label: &str) -> Self {
        self.aria_label(SharedString::from(label.to_string()))
    }
}

impl Render for KChatApp {
    fn render(&mut self, w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = ProPalette::get(cx);

        // Expire old toast automatically
        if let Some((_, ts)) = &self.toast
            && ts.elapsed().as_secs_f32() > 3.2 {
                self.toast = None;
            }

        let body: AnyElement = if self.session.is_none() {
            self.render_auth_screen(w, cx).into_any_element()
        } else {
            let nav_key = match self.nav {
                NavSection::Chats => "sec-chats",
                NavSection::Contacts => "sec-contacts",
                NavSection::Workspace => "sec-workspace",
                NavSection::Settings => "sec-settings",
            };
            let content: AnyElement = match self.nav {
                NavSection::Chats => self.render_chats_view(w, cx).into_any_element(),
                NavSection::Contacts => self.render_contacts_view(w, cx).into_any_element(),
                NavSection::Workspace => self.render_workspace_view(w, cx).into_any_element(),
                NavSection::Settings => self.render_settings_view(w, cx).into_any_element(),
            };

            div()
                .size_full()
                .bg(p.page)
                .flex()
                .flex_col()
                .child(self.render_top_status_bar(cx))
                .child(
                    div()
                        .flex_1()
                        .min_h_0()
                        .w_full()
                        .flex()
                        .child(self.render_nav_rail(cx))
                        .child(
                            div()
                                .flex_1()
                                .min_w_0()
                                .min_h_0()
                                .p(px(8.))
                                .bg(p.page)
                                .flex()
                                .child(
                                    div()
                                        .flex_1()
                                        .min_w_0()
                                        .min_h_0()
                                        .rounded(px(10.))
                                        .bg(p.panel)
                                        .border_1()
                                        .border_color(p.line)
                                        .overflow_hidden()
                                        .flex()
                                        .child(pro_view_transition_fill("kchat-main-tx", nav_key, content)),
                                ),
                        ),
                )
                .into_any_element()
        };

        div()
            .id("kchat-root")
            .size_full()
            .relative()
            .bg(p.page)
            .text_color(p.ink)
            .on_key_down(cx.listener(|this, ev: &KeyDownEvent, w, cx| {
                if ev.keystroke.key == "escape" {
                    if this.modal.is_some() {
                        this.modal = None;
                        cx.notify();
                    } else if this.emoji_picker_open || this.react_target_msg.is_some() {
                        this.emoji_picker_open = false;
                        this.react_target_msg = None;
                        cx.notify();
                    }
                } else if ev.keystroke.modifiers.platform && ev.keystroke.key == "k" && this.session.is_some() {
                    this.ed_cmd.update(cx, |e, cx| {
                        e.set_value("", w, cx);
                        e.focus(w, cx);
                    });
                    this.modal = Some(ModalKind::CommandPalette);
                    cx.notify();
                }
            }))
            .child(body)
            .when_some(self.modal.clone(), |d, modal| {
                d.child(
                    div()
                        .absolute()
                        .inset_0()
                        .child(self.render_modal(modal, w, cx)),
                )
            })
            .child(
                div()
                    .absolute()
                    .bottom(px(16.))
                    .left_0()
                    .right_0()
                    .flex()
                    .justify_center()
                    .child(pro_toast_banner(self.toast.clone())),
            )
    }
}
