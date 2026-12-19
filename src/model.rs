//! Domain state models and message payload helpers for KChat.

use crate::api::{GroupItem, MiniAppItem, UserItem};
use crate::pb;
use chrono::{Local, TimeZone};
use serde_json::{Value, json};
use std::collections::HashMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NavSection {
    Chats,
    Contacts,
    Workspace,
    Settings,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ConvFilter {
    All,
    Unread,
    Groups,
    Pinned,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ContactsTab {
    Friends,
    Groups,
    SearchAdd,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AuthMode {
    Login,
    Register,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct ConvKey {
    pub target_id: String,
    pub channel_type: i32, // 1 = Private, 2 = Group, 4 = System
}

impl ConvKey {
    pub fn new(target_id: impl Into<String>, channel_type: i32) -> Self {
        Self {
            target_id: target_id.into(),
            channel_type,
        }
    }

    pub fn id_str(&self) -> String {
        format!("{}:{}", self.channel_type, self.target_id)
    }

    pub fn topic(&self) -> &'static str {
        if self.channel_type == 2 { "g_msg" } else { "p_msg" }
    }
}

#[derive(Clone, Debug)]
pub struct Session {
    pub server_url: String,
    pub org_id: String,
    pub app_key: String,
    pub ws_host: String,
    pub user_id: String,
    pub nickname: String,
    pub avatar: String,
    pub authorization: String,
    pub im_token: String,
    pub ws_session_id: String,
}

#[derive(Clone, Debug)]
pub struct ConversationItem {
    pub key: ConvKey,
    pub title: String,
    pub preview: String,
    pub sort_time: i64,
    pub unread_count: i64,
    pub is_top: bool,
    pub undisturb: bool,
    pub unread_tag: bool,
    pub member_count: i32,
    pub is_mute: bool,
    pub tags: Vec<String>,
}

#[derive(Clone, Debug)]
pub struct ReactionBadge {
    pub emoji: String,
    pub users: Vec<String>,
}

#[allow(dead_code)]
#[derive(Clone, Debug)]
pub struct ChatMessage {
    pub msg_id: String,
    pub client_uid: String,
    pub target_id: String,
    pub channel_type: i32,
    pub sender_id: String,
    pub sender_name: String,
    pub msg_type: String,
    pub raw_content: String,
    pub text: String,
    pub reply_preview: Option<String>,
    pub file_name: Option<String>,
    pub file_url: Option<String>,
    pub file_size: Option<usize>,
    pub msg_time: i64,
    pub msg_seq: i64,
    pub is_send: bool,
    pub is_recalled: bool,
    pub is_edited: bool,
    pub is_read: bool,
    pub read_count: i32,
    pub member_count: i32,
    pub reactions: Vec<ReactionBadge>,
}

#[allow(dead_code)]
#[derive(Clone, Debug)]
pub struct RtcRoomView {
    pub room_id: String,
    pub room_type: i32, // 0 = audio, 1 = video
    pub peer_name: String,
    pub owner_id: String,
    pub members: Vec<(String, String, i32)>, // (uid, name, state: 1=invited, 2=joined)
    pub joined: bool,
}

#[allow(dead_code)]
#[derive(Clone, Debug)]
pub enum ModalKind {
    NewChat,
    CreateGroup,
    InviteGroup {
        group_id: String,
    },
    ForwardMsg {
        msg_type: String,
        raw_content: String,
        preview: String,
    },
    ReadDetail {
        msg_id: String,
        detail: pb::ReadDetailPb,
    },
    RtcCall(RtcRoomView),
    CommandPalette,
    CreateTag,
}

#[allow(dead_code)]
#[derive(Clone, Debug)]
pub struct GroupDetailState {
    pub group_id: String,
    pub announcement: String,
    pub is_mute: bool,
    pub my_role: i32,
    pub members: Vec<UserItem>,
}

pub fn format_time_short(ts_ms: i64) -> String {
    if ts_ms <= 0 {
        return String::new();
    }
    let Some(dt) = Local.timestamp_millis_opt(ts_ms).single() else {
        return String::new();
    };
    let now = Local::now();
    if dt.date_naive() == now.date_naive() {
        dt.format("%H:%M").to_string()
    } else {
        dt.format("%m/%d %H:%M").to_string()
    }
}

pub fn format_bytes(n: usize) -> String {
    if n < 1024 {
        format!("{n} B")
    } else if n < 1024 * 1024 {
        format!("{:.1} KB", n as f64 / 1024.0)
    } else {
        format!("{:.1} MB", n as f64 / (1024.0 * 1024.0))
    }
}

pub fn build_text_payload(text: &str, reply_preview: Option<&str>, edited: bool) -> String {
    let mut obj = json!({ "content": text });
    if let Some(rp) = reply_preview {
        obj["reply_preview"] = json!(rp);
    }
    if edited {
        obj["edited"] = json!(true);
    }
    obj.to_string()
}

pub fn build_file_payload(name: &str, url: &str, size: usize, is_image: bool) -> (String, String) {
    if is_image {
        (
            "jg:img".to_string(),
            json!({ "url": url, "name": name, "size": size, "content": format!("[图片] {name}") }).to_string(),
        )
    } else {
        (
            "jg:file".to_string(),
            json!({ "url": url, "name": name, "size": size, "content": format!("[文件] {name}") }).to_string(),
        )
    }
}

pub fn parse_message_preview(msg_type: &str, raw: &str) -> String {
    if msg_type == "jg:recallinfo" {
        return "撤回了一条消息".to_string();
    }
    if let Ok(v) = serde_json::from_str::<Value>(raw) {
        if msg_type == "jg:img" {
            let name = v.get("name").and_then(Value::as_str).unwrap_or("image");
            return format!("[图片] {name}");
        }
        if msg_type == "jg:file" {
            let name = v.get("name").and_then(Value::as_str).unwrap_or("file");
            return format!("[文件] {name}");
        }
        if let Some(c) = v.get("content").and_then(Value::as_str) {
            return c.to_string();
        }
    }
    raw.to_string()
}

pub fn down_msg_to_chat_msg(d: &pb::DownMsgPb, my_uid: &str) -> ChatMessage {
    let is_recalled = d.msg_type == "jg:recallinfo";
    let mut text = parse_message_preview(&d.msg_type, &d.msg_content);
    let mut reply_preview = None;
    let mut file_name = None;
    let mut file_url = None;
    let mut file_size = None;
    let mut is_edited = false;

    if let Ok(v) = serde_json::from_str::<Value>(&d.msg_content) {
        if let Some(c) = v.get("content").and_then(Value::as_str)
            && !is_recalled {
                text = c.to_string();
            }
        reply_preview = v.get("reply_preview").and_then(Value::as_str).map(ToString::to_string);
        file_name = v.get("name").and_then(Value::as_str).map(ToString::to_string);
        file_url = v.get("url").and_then(Value::as_str).map(ToString::to_string);
        file_size = v.get("size").and_then(Value::as_u64).map(|x| x as usize);
        is_edited = v.get("edited").and_then(Value::as_bool).unwrap_or(false);
    }

    let sender_name = d
        .sender_info
        .as_ref()
        .map(|u| if !u.nickname.is_empty() { u.nickname.clone() } else { u.user_id.clone() })
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| d.sender_id.clone());

    ChatMessage {
        msg_id: d.msg_id.clone(),
        client_uid: d.client_uid.clone(),
        target_id: d.target_id.clone(),
        channel_type: d.channel_type,
        sender_id: d.sender_id.clone(),
        sender_name,
        msg_type: d.msg_type.clone(),
        raw_content: d.msg_content.clone(),
        text,
        reply_preview,
        file_name,
        file_url,
        file_size,
        msg_time: d.msg_time,
        msg_seq: d.msg_seq,
        is_send: d.is_send || d.sender_id == my_uid,
        is_recalled,
        is_edited,
        is_read: d.is_read,
        read_count: d.read_count,
        member_count: d.member_count,
        reactions: Vec::new(),
    }
}

pub fn conv_pb_to_item(c: &pb::ConversationPb) -> ConversationItem {
    let title = if c.channel_type == 2 {
        c.group_info
            .as_ref()
            .map(|g| if !g.group_name.is_empty() { g.group_name.clone() } else { g.group_id.clone() })
            .unwrap_or_else(|| c.target_id.clone())
    } else {
        c.target_user
            .as_ref()
            .map(|u| if !u.nickname.is_empty() { u.nickname.clone() } else { u.user_id.clone() })
            .unwrap_or_else(|| c.target_id.clone())
    };
    let preview = c
        .latest_msg
        .as_ref()
        .map(|m| parse_message_preview(&m.msg_type, &m.msg_content))
        .unwrap_or_default();
    let member_count = c.group_info.as_ref().map(|g| g.member_count).unwrap_or(0);
    let is_mute = c.group_info.as_ref().map(|g| g.is_mute != 0).unwrap_or(false);
    ConversationItem {
        key: ConvKey::new(&c.target_id, c.channel_type),
        title,
        preview,
        sort_time: c.sort_time,
        unread_count: c.unread_count,
        is_top: c.is_top,
        undisturb: c.undisturb,
        unread_tag: c.unread_tag,
        member_count,
        is_mute,
        tags: Vec::new(),
    }
}

pub fn merge_reactions(items: &[pb::MsgExtItemPb]) -> Vec<ReactionBadge> {
    let mut map: HashMap<String, Vec<String>> = HashMap::new();
    for it in items {
        let emoji = if !it.value.is_empty() { it.value.clone() } else { it.key.clone() };
        let uname = if !it.user.nickname.is_empty() {
            it.user.nickname.clone()
        } else {
            it.user.user_id.clone()
        };
        let list = map.entry(emoji).or_default();
        if !list.contains(&uname) {
            list.push(uname);
        }
    }
    let mut out: Vec<ReactionBadge> = map
        .into_iter()
        .map(|(emoji, users)| ReactionBadge { emoji, users })
        .collect();
    out.sort_by(|a, b| a.emoji.cmp(&b.emoji));
    out
}

pub fn quick_emojis() -> &'static [&'static str] {
    &["👍", "❤️", "😄", "🎉", "🔥", "👀", "🙏", "💯", "🚀", "✨", "🤔", "👏"]
}

pub fn default_workspace_apps(server_apps: &[MiniAppItem], server_url: &str) -> Vec<MiniAppItem> {
    let mut list = server_apps.to_vec();
    if list.is_empty() {
        list.push(MiniAppItem {
            app_id: "admin-console".into(),
            app_name: "IM 管理后台".into(),
            app_icon: String::new(),
            app_url: "http://127.0.0.1:8090/".into(),
        });
        list.push(MiniAppItem {
            app_id: "webim-client".into(),
            app_name: "WebIM 网页端".into(),
            app_icon: String::new(),
            app_url: format!("{}/", server_url.trim_end_matches('/')),
        });
    }
    list
}

#[allow(dead_code)]
pub fn find_friend_name(friends: &[UserItem], uid: &str) -> Option<String> {
    friends.iter().find(|f| f.user_id == uid).map(|f| {
        if !f.display_name.is_empty() {
            f.display_name.clone()
        } else if !f.nickname.is_empty() {
            f.nickname.clone()
        } else {
            f.user_id.clone()
        }
    })
}

#[allow(dead_code)]
pub fn find_group_name(groups: &[GroupItem], gid: &str) -> Option<String> {
    groups.iter().find(|g| g.group_id == gid).map(|g| g.group_name.clone())
}
