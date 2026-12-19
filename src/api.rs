//! HTTP client for pure-K `im-server` `/jim/*`, `/navigator/*`, and `/files/*` endpoints.

use serde::Deserialize;
use serde_json::{Value, json};
use std::time::Duration;

#[derive(Clone, Debug)]
pub struct ApiClient {
    pub base_url: String,
    pub app_key: String,
    pub auth_token: String,
}

#[derive(Clone, Debug, Deserialize)]
pub struct ServerSetting {
    pub app_key: String,
    #[serde(default)]
    pub im_servers: Vec<String>,
    #[serde(default)]
    pub app_servers: Vec<String>,
}

#[derive(Clone, Debug)]
pub struct AuthResult {
    pub user_id: String,
    pub nickname: String,
    pub avatar: String,
    pub authorization: String,
    pub im_token: String,
}

#[allow(dead_code)]
#[derive(Clone, Debug, Default, Deserialize)]
pub struct UserItem {
    #[serde(default)]
    pub user_id: String,
    #[serde(default)]
    pub nickname: String,
    #[serde(default)]
    pub avatar: String,
    #[serde(default)]
    pub display_name: String,
}

#[allow(dead_code)]
#[derive(Clone, Debug, Default, Deserialize)]
pub struct GroupItem {
    #[serde(default)]
    pub group_id: String,
    #[serde(default)]
    pub group_name: String,
    #[serde(default)]
    pub group_portrait: String,
    #[serde(default)]
    pub member_count: i64,
    #[serde(default)]
    pub my_role: i32,
}

#[allow(dead_code)]
#[derive(Clone, Debug, Default, Deserialize)]
pub struct MiniAppItem {
    #[serde(default)]
    pub app_id: String,
    #[serde(default)]
    pub app_name: String,
    #[serde(default)]
    pub app_icon: String,
    #[serde(default)]
    pub app_url: String,
}

#[allow(dead_code)]
#[derive(Clone, Debug)]
pub struct UploadedFile {
    pub file_id: String,
    pub url: String,
    pub size: usize,
}

fn agent() -> ureq::Agent {
    ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(4))
        .timeout(Duration::from_secs(10))
        .build()
}

fn parse_envelope(v: Value) -> Result<Value, String> {
    let code = v.get("code").and_then(Value::as_i64).unwrap_or(-1);
    if code != 0 {
        let msg = v
            .get("msg")
            .and_then(Value::as_str)
            .unwrap_or("request failed");
        return Err(format!("{msg} (code {code})"));
    }
    Ok(v.get("data").cloned().unwrap_or(Value::Null))
}

impl ApiClient {
    pub fn new(base_url: impl Into<String>, app_key: impl Into<String>, auth_token: impl Into<String>) -> Self {
        Self {
            base_url: base_url.into().trim_end_matches('/').to_string(),
            app_key: app_key.into(),
            auth_token: auth_token.into(),
        }
    }

    fn get_json(&self, path: &str) -> Result<Value, String> {
        let url = format!("{}{}", self.base_url, path);
        let mut req = agent().get(&url);
        if !self.app_key.is_empty() {
            req = req.set("appkey", &self.app_key);
        }
        if !self.auth_token.is_empty() {
            req = req.set("Authorization", &self.auth_token);
        }
        let resp = req.call().map_err(|e| format!("HTTP GET {path}: {e}"))?;
        let val: Value = resp.into_json().map_err(|e| format!("JSON parse: {e}"))?;
        parse_envelope(val)
    }

    fn post_json(&self, path: &str, body: Value) -> Result<Value, String> {
        let url = format!("{}{}", self.base_url, path);
        let mut req = agent().post(&url).set("Content-Type", "application/json");
        if !self.app_key.is_empty() {
            req = req.set("appkey", &self.app_key);
        }
        if !self.auth_token.is_empty() {
            req = req.set("Authorization", &self.auth_token);
        }
        let resp = req.send_json(body).map_err(|e| format!("HTTP POST {path}: {e}"))?;
        let val: Value = resp.into_json().map_err(|e| format!("JSON parse: {e}"))?;
        parse_envelope(val)
    }

    /// Resolve organization ID (`no`, e.g. `100001`) via `/jim/serverinfos`.
    pub fn resolve_org(base_url: &str, org_id: &str) -> Result<ServerSetting, String> {
        let c = Self::new(base_url, "", "");
        let data = c.get_json(&format!("/jim/serverinfos?no={org_id}"))?;
        let plain = data
            .get("server_info_plain")
            .and_then(Value::as_str)
            .ok_or_else(|| "组织不存在 (server_info_plain empty)".to_string())?;
        serde_json::from_str::<ServerSetting>(plain)
            .map_err(|e| format!("invalid server_info_plain: {e}"))
    }

    pub fn login(&self, account: &str, password: &str) -> Result<AuthResult, String> {
        let data = self.post_json("/jim/login", json!({ "account": account, "password": password }))?;
        Self::parse_auth(data)
    }

    pub fn register(&self, account: &str, password: &str) -> Result<AuthResult, String> {
        let data = self.post_json("/jim/register", json!({ "account": account, "password": password }))?;
        Self::parse_auth(data)
    }

    fn parse_auth(data: Value) -> Result<AuthResult, String> {
        Ok(AuthResult {
            user_id: data.get("user_id").and_then(Value::as_str).unwrap_or("").to_string(),
            nickname: data.get("nickname").and_then(Value::as_str).unwrap_or("").to_string(),
            avatar: data.get("avatar").and_then(Value::as_str).unwrap_or("").to_string(),
            authorization: data.get("authorization").and_then(Value::as_str).unwrap_or("").to_string(),
            im_token: data.get("im_token").and_then(Value::as_str).unwrap_or("").to_string(),
        })
    }

    pub fn navigator_servers(&self, im_token: &str) -> Result<Vec<String>, String> {
        let url = format!("{}/navigator/general", self.base_url);
        let resp = agent()
            .get(&url)
            .set("x-appkey", &self.app_key)
            .set("x-token", im_token)
            .call()
            .map_err(|e| format!("navigator error: {e}"))?;
        let val: Value = resp.into_json().map_err(|e| format!("navigator json: {e}"))?;
        let data = parse_envelope(val)?;
        let servers = data
            .get("servers")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(Value::as_str)
                    .map(ToString::to_string)
                    .collect()
            })
            .unwrap_or_default();
        Ok(servers)
    }

    pub fn update_profile(&self, nickname: &str, avatar: &str) -> Result<(), String> {
        let _ = self.post_json("/jim/users/update", json!({ "nickname": nickname, "avatar": avatar }))?;
        Ok(())
    }

    pub fn update_password(&self, old_password: &str, new_password: &str) -> Result<(), String> {
        let _ = self.post_json(
            "/jim/users/updpass",
            json!({ "password": old_password, "new_password": new_password }),
        )?;
        Ok(())
    }

    pub fn search_users(&self, keyword: &str) -> Result<Vec<UserItem>, String> {
        let data = self.post_json("/jim/users/search", json!({ "keyword": keyword }))?;
        Ok(serde_json::from_value(data.get("items").cloned().unwrap_or(json!([]))).unwrap_or_default())
    }

    pub fn query_online_status(&self, user_ids: &[String]) -> Result<Vec<(String, bool)>, String> {
        if user_ids.is_empty() {
            return Ok(Vec::new());
        }
        let data = self.post_json("/jim/users/onlinestatus", json!({ "user_ids": user_ids }))?;
        let mut out = Vec::new();
        if let Some(arr) = data.get("items").and_then(Value::as_array) {
            for item in arr {
                if let Some(uid) = item.get("user_id").and_then(Value::as_str) {
                    let onl = item.get("is_online").and_then(Value::as_bool).unwrap_or(false);
                    out.push((uid.to_string(), onl));
                }
            }
        }
        Ok(out)
    }

    pub fn list_friends(&self) -> Result<Vec<UserItem>, String> {
        let data = self.get_json("/jim/friends/list")?;
        Ok(serde_json::from_value(data.get("items").cloned().unwrap_or(json!([]))).unwrap_or_default())
    }

    pub fn apply_friend(&self, friend_id: &str) -> Result<(), String> {
        let _ = self.post_json("/jim/friends/apply", json!({ "friend_id": friend_id }))?;
        Ok(())
    }

    #[allow(dead_code)]
    pub fn confirm_friend(&self, sponsor_id: &str, agree: bool) -> Result<(), String> {
        let _ = self.post_json(
            "/jim/friends/confirm",
            json!({ "sponsor_id": sponsor_id, "is_agree": agree }),
        )?;
        Ok(())
    }

    pub fn delete_friend(&self, friend_id: &str) -> Result<(), String> {
        let _ = self.post_json("/jim/friends/del", json!({ "friend_ids": [friend_id] }))?;
        Ok(())
    }

    pub fn set_friend_display_name(&self, friend_id: &str, display_name: &str) -> Result<(), String> {
        let _ = self.post_json(
            "/jim/friends/setdisplayname",
            json!({ "friend_id": friend_id, "friend_display_name": display_name }),
        )?;
        Ok(())
    }

    pub fn create_group(&self, group_name: &str, member_ids: &[String]) -> Result<GroupItem, String> {
        let data = self.post_json(
            "/jim/groups/create",
            json!({ "group_name": group_name, "member_ids": member_ids }),
        )?;
        serde_json::from_value(data).map_err(|e| format!("group parse: {e}"))
    }

    pub fn list_my_groups(&self) -> Result<Vec<GroupItem>, String> {
        let data = self.get_json("/jim/groups/mygroups")?;
        Ok(serde_json::from_value(data.get("items").cloned().unwrap_or(json!([]))).unwrap_or_default())
    }

    pub fn get_group_info(&self, group_id: &str) -> Result<GroupItem, String> {
        let data = self.get_json(&format!("/jim/groups/info?group_id={group_id}"))?;
        serde_json::from_value(data).map_err(|e| format!("group info: {e}"))
    }

    pub fn list_group_members(&self, group_id: &str) -> Result<Vec<UserItem>, String> {
        let data = self.get_json(&format!("/jim/groups/members/list?group_id={group_id}"))?;
        Ok(serde_json::from_value(data.get("items").cloned().unwrap_or(json!([]))).unwrap_or_default())
    }

    pub fn invite_group_members(&self, group_id: &str, member_ids: &[String]) -> Result<(), String> {
        let _ = self.post_json(
            "/jim/groups/invite",
            json!({ "group_id": group_id, "member_ids": member_ids }),
        )?;
        Ok(())
    }

    pub fn quit_group(&self, group_id: &str) -> Result<(), String> {
        let _ = self.post_json("/jim/groups/quit", json!({ "group_id": group_id }))?;
        Ok(())
    }

    pub fn dissolve_group(&self, group_id: &str) -> Result<(), String> {
        let _ = self.post_json("/jim/groups/dissolve", json!({ "group_id": group_id }))?;
        Ok(())
    }

    pub fn get_group_announcement(&self, group_id: &str) -> Result<String, String> {
        let data = self.get_json(&format!("/jim/groups/getgrpannouncement?group_id={group_id}"))?;
        Ok(data.get("content").and_then(Value::as_str).unwrap_or("").to_string())
    }

    pub fn set_group_announcement(&self, group_id: &str, content: &str) -> Result<(), String> {
        let _ = self.post_json(
            "/jim/groups/setgrpannouncement",
            json!({ "group_id": group_id, "content": content }),
        )?;
        Ok(())
    }

    pub fn set_group_mute(&self, group_id: &str, is_mute: bool) -> Result<(), String> {
        let _ = self.post_json(
            "/jim/groups/management/setmute",
            json!({ "group_id": group_id, "is_mute": i32::from(is_mute) }),
        )?;
        Ok(())
    }

    pub fn set_group_admin(&self, group_id: &str, user_id: &str, add: bool) -> Result<(), String> {
        let path = if add {
            "/jim/groups/management/administrators/add"
        } else {
            "/jim/groups/management/administrators/del"
        };
        let _ = self.post_json(path, json!({ "group_id": group_id, "admin_ids": [user_id] }))?;
        Ok(())
    }

    pub fn list_applications(&self) -> Result<Vec<MiniAppItem>, String> {
        let data = self.get_json("/jim/applications/list")?;
        Ok(serde_json::from_value(data.get("items").cloned().unwrap_or(json!([]))).unwrap_or_default())
    }

    pub fn submit_feedback(&self, content: &str) -> Result<(), String> {
        let _ = self.post_json("/jim/feedbacks/add", json!({ "content": content }))?;
        Ok(())
    }

    pub fn upload_file(&self, bytes: &[u8]) -> Result<UploadedFile, String> {
        let cred = self.post_json("/jim/file_cred", json!({ "file_type": 1 }))?;
        let upload_url = cred
            .get("upload_url")
            .and_then(Value::as_str)
            .ok_or_else(|| "missing upload_url".to_string())?;
        let full_up = if upload_url.starts_with("http") {
            upload_url.to_string()
        } else {
            format!("{}{}", self.base_url, upload_url)
        };
        let resp = agent()
            .post(&full_up)
            .set("Content-Type", "application/octet-stream")
            .send_bytes(bytes)
            .map_err(|e| format!("file upload error: {e}"))?;
        let val: Value = resp.into_json().map_err(|e| format!("upload json: {e}"))?;
        let data = parse_envelope(val)?;
        let file_id = data.get("file_id").and_then(Value::as_str).unwrap_or("").to_string();
        let rel_url = data.get("url").and_then(Value::as_str).unwrap_or("").to_string();
        let url = if rel_url.starts_with("http") {
            rel_url
        } else {
            format!("{}{}", self.base_url, rel_url)
        };
        Ok(UploadedFile {
            file_id,
            url,
            size: bytes.len(),
        })
    }
}
