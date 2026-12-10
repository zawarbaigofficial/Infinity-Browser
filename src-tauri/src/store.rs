//! JSON-backed state: settings, bookmarks, history, vault metadata, passwords.

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Serialize, Deserialize, Clone, Default)]
pub struct Bookmark {
    pub id: String,
    pub title: String,
    pub url: String,
    pub created_at: u64,
}

#[derive(Serialize, Deserialize, Clone, Default)]
pub struct HistoryItem {
    pub id: String,
    pub title: String,
    pub url: String,
    pub visited_at: u64,
}

#[derive(Serialize, Deserialize, Clone, Default)]
pub struct VaultMeta {
    pub salt: String,
    pub nonce: String,
    pub verifier: String,
    pub created_at: u64,
}

#[derive(Serialize, Deserialize, Clone, Default)]
pub struct PasswordEntry {
    pub id: String,
    pub origin: String,
    pub username: String,
    pub nonce: String,
    pub ciphertext: String,
    pub created_at: u64,
    pub updated_at: u64,
}

#[derive(Serialize, Deserialize, Clone, Default)]
struct Data {
    settings: Map<String, Value>,
    bookmarks: Vec<Bookmark>,
    history: Vec<HistoryItem>,
    vault: Option<VaultMeta>,
    passwords: Vec<PasswordEntry>,
}

pub struct Store {
    path: PathBuf,
    data: Mutex<Data>,
}

pub fn now_millis() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

fn new_id() -> String {
    format!("{}-{}", now_millis(), rand::random::<u32>())
}

impl Store {
    pub fn new(dir: &Path) -> Result<Self, String> {
        fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        let path = dir.join("infinity-state.json");
        let data = fs::read_to_string(&path)
            .ok()
            .and_then(|text| serde_json::from_str(&text).ok())
            .unwrap_or_default();
        Ok(Self {
            path,
            data: Mutex::new(data),
        })
    }

    fn save(&self, data: &Data) -> Result<(), String> {
        let text = serde_json::to_string_pretty(data).map_err(|e| e.to_string())?;
        let tmp = self.path.with_extension("json.tmp");
        fs::write(&tmp, text).map_err(|e| e.to_string())?;
        fs::rename(&tmp, &self.path).map_err(|e| e.to_string())
    }

    pub fn get_setting(&self, key: &str) -> Option<Value> {
        self.data
            .lock()
            .ok()
            .and_then(|d| d.settings.get(key).cloned())
    }

    pub fn set_setting(&self, key: &str, value: Value) -> Result<(), String> {
        let mut data = self.data.lock().map_err(|e| e.to_string())?;
        data.settings.insert(key.to_string(), value);
        self.save(&data)
    }

    pub fn bookmarks(&self) -> Vec<Bookmark> {
        self.data
            .lock()
            .map(|d| d.bookmarks.clone())
            .unwrap_or_default()
    }

    pub fn add_bookmark(&self, title: String, url: String) -> Result<Bookmark, String> {
        let mut data = self.data.lock().map_err(|e| e.to_string())?;
        let title = if title.trim().is_empty() {
            url.clone()
        } else {
            title
        };
        if let Some(existing) = data.bookmarks.iter_mut().find(|b| b.url == url) {
            existing.title = title;
            let out = existing.clone();
            self.save(&data)?;
            return Ok(out);
        }
        let bookmark = Bookmark {
            id: new_id(),
            title,
            url,
            created_at: now_millis(),
        };
        data.bookmarks.insert(0, bookmark.clone());
        self.save(&data)?;
        Ok(bookmark)
    }

    pub fn remove_bookmark(&self, id: &str) -> Result<(), String> {
        let mut data = self.data.lock().map_err(|e| e.to_string())?;
        data.bookmarks.retain(|b| b.id != id);
        self.save(&data)
    }

    pub fn history(&self) -> Vec<HistoryItem> {
        self.data
            .lock()
            .map(|d| d.history.clone())
            .unwrap_or_default()
    }

    pub fn add_history(&self, title: String, url: String) -> Result<(), String> {
        if url.is_empty() {
            return Ok(());
        }
        let mut data = self.data.lock().map_err(|e| e.to_string())?;
        if let Some(first) = data.history.first() {
            if first.url == url {
                return Ok(());
            }
        }
        data.history.insert(
            0,
            HistoryItem {
                id: new_id(),
                title: if title.trim().is_empty() {
                    url.clone()
                } else {
                    title
                },
                url,
                visited_at: now_millis(),
            },
        );
        data.history.truncate(5000);
        self.save(&data)
    }

    pub fn clear_history(&self) -> Result<(), String> {
        let mut data = self.data.lock().map_err(|e| e.to_string())?;
        data.history.clear();
        self.save(&data)
    }

    pub fn remove_history(&self, id: &str) -> Result<(), String> {
        let mut data = self.data.lock().map_err(|e| e.to_string())?;
        data.history.retain(|h| h.id != id);
        self.save(&data)
    }

    pub fn vault_meta(&self) -> Option<VaultMeta> {
        self.data.lock().ok().and_then(|d| d.vault.clone())
    }

    pub fn set_vault_meta(&self, meta: VaultMeta) -> Result<(), String> {
        let mut data = self.data.lock().map_err(|e| e.to_string())?;
        data.vault = Some(meta);
        self.save(&data)
    }

    pub fn upsert_password(
        &self,
        origin: &str,
        username: &str,
        nonce: &str,
        ciphertext: &str,
    ) -> Result<(), String> {
        let mut data = self.data.lock().map_err(|e| e.to_string())?;
        if let Some(entry) = data
            .passwords
            .iter_mut()
            .find(|p| p.origin == origin && p.username == username)
        {
            entry.nonce = nonce.to_string();
            entry.ciphertext = ciphertext.to_string();
            entry.updated_at = now_millis();
        } else {
            data.passwords.push(PasswordEntry {
                id: new_id(),
                origin: origin.to_string(),
                username: username.to_string(),
                nonce: nonce.to_string(),
                ciphertext: ciphertext.to_string(),
                created_at: now_millis(),
                updated_at: now_millis(),
            });
        }
        self.save(&data)
    }

    pub fn password_summaries(&self) -> Vec<Value> {
        self.data
            .lock()
            .map(|d| {
                d.passwords
                    .iter()
                    .map(|p| {
                        serde_json::json!({
                            "id": p.id,
                            "origin": p.origin,
                            "username": p.username,
                            "updated_at": p.updated_at,
                        })
                    })
                    .collect()
            })
            .unwrap_or_default()
    }

    pub fn password(&self, id: &str) -> Option<PasswordEntry> {
        self.data
            .lock()
            .ok()
            .and_then(|d| d.passwords.iter().find(|p| p.id == id).cloned())
    }

    pub fn remove_password(&self, id: &str) -> Result<(), String> {
        let mut data = self.data.lock().map_err(|e| e.to_string())?;
        data.passwords.retain(|p| p.id != id);
        self.save(&data)
    }
}
