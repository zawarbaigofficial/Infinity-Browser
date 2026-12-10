//! Infinity Browser - Rust backend and commands.

mod adblock;
mod downloads;
mod store;
mod vault;

use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use adblock::AdBlockService;
use downloads::{DownloadManager, DownloadRow};
use store::{Bookmark, HistoryItem, Store};
use tauri::{Manager, State, Webview};
use vault::Vault;

const EARLY_JS: &str = include_str!("../assets/early.js");
const CHROME_JS: &str = include_str!("../assets/chrome.js");

struct AppState {
    store: Store,
    adblock: AdBlockService,
    downloads: Arc<DownloadManager>,
    vault: Mutex<Vault>,
}

fn caller_is_local(webview: &Webview) -> bool {
    webview
        .url()
        .map(|u| u.scheme() == "tauri" || u.host_str() == Some("tauri.localhost"))
        .unwrap_or(false)
}

fn caller_matches_origin(webview: &Webview, origin: &str) -> bool {
    if caller_is_local(webview) {
        return true;
    }
    if let Ok(url) = webview.url() {
        let host = url.host_str().unwrap_or("");
        if origin == host
            || origin == format!("{}://{}", url.scheme(), host)
            || origin == url.origin().ascii_serialization()
        {
            return true;
        }
    }
    false
}

#[tauri::command]
fn settings_get(state: State<AppState>, key: String) -> Option<serde_json::Value> {
    state.store.get_setting(&key)
}

#[tauri::command]
fn settings_set(state: State<AppState>, key: String, value: serde_json::Value) -> Result<(), String> {
    state.store.set_setting(&key, value)
}

#[tauri::command]
fn bookmarks_list(state: State<AppState>) -> Vec<Bookmark> {
    state.store.bookmarks()
}

#[tauri::command]
fn bookmark_add(state: State<AppState>, title: String, url: String) -> Result<Bookmark, String> {
    state.store.add_bookmark(title, url)
}

#[tauri::command]
fn bookmark_remove(state: State<AppState>, id: String) -> Result<(), String> {
    state.store.remove_bookmark(&id)
}

#[tauri::command]
fn history_list(state: State<AppState>) -> Vec<HistoryItem> {
    state.store.history()
}

#[tauri::command]
fn history_add(state: State<AppState>, title: String, url: String) -> Result<(), String> {
    state.store.add_history(title, url)
}

#[tauri::command]
fn history_clear(state: State<AppState>) -> Result<(), String> {
    state.store.clear_history()
}

#[tauri::command]
fn history_remove(state: State<AppState>, id: String) -> Result<(), String> {
    state.store.remove_history(&id)
}

#[tauri::command]
fn vault_status(state: State<AppState>) -> serde_json::Value {
    serde_json::json!({
        "configured": state.store.vault_meta().is_some(),
        "unlocked": state.vault.lock().map(|v| v.is_unlocked()).unwrap_or(false),
    })
}

#[tauri::command]
fn vault_setup(state: State<AppState>, webview: Webview, master: String) -> Result<(), String> {
    if !caller_is_local(&webview) {
        return Err("Open the home page to create the password vault.".to_string());
    }
    if master.chars().count() < 6 {
        return Err("Use at least 6 characters.".to_string());
    }
    let (meta, key) = vault::create(&master)?;
    state.store.set_vault_meta(meta)?;
    *state.vault.lock().map_err(|e| e.to_string())? = Vault::unlocked(key);
    Ok(())
}

#[tauri::command]
fn vault_unlock(state: State<AppState>, webview: Webview, master: String) -> Result<(), String> {
    if !caller_is_local(&webview) {
        return Err("Open the home page to unlock the vault.".to_string());
    }
    let meta = state.store.vault_meta().ok_or("No vault set up yet.")?;
    let key = vault::unlock(&master, &meta)?;
    *state.vault.lock().map_err(|e| e.to_string())? = Vault::unlocked(key);
    Ok(())
}

#[tauri::command]
fn vault_lock(state: State<AppState>) -> Result<(), String> {
    *state.vault.lock().map_err(|e| e.to_string())? = Vault::default();
    Ok(())
}

#[tauri::command]
fn password_add(
    state: State<AppState>,
    webview: Webview,
    origin: String,
    username: String,
    password: String,
) -> Result<(), String> {
    if !caller_matches_origin(&webview, &origin) {
        return Err("This page cannot save passwords for another site.".to_string());
    }
    let key = state
        .vault
        .lock()
        .map_err(|e| e.to_string())?
        .key()
        .ok_or("Unlock the vault first.")?;
    let (nonce, ciphertext) = vault::encrypt(&key, password.as_bytes())?;
    state.store.upsert_password(
        &origin,
        &username,
        &vault::b64(&nonce),
        &vault::b64(&ciphertext),
    )
}

#[tauri::command]
fn password_list(state: State<AppState>, webview: Webview) -> Result<Vec<serde_json::Value>, String> {
    if !caller_is_local(&webview) {
        return Err("Open the home page to view saved passwords.".to_string());
    }
    if !state
        .vault
        .lock()
        .map_err(|e| e.to_string())?
        .is_unlocked()
    {
        return Err("Unlock the vault first.".to_string());
    }
    Ok(state.store.password_summaries())
}

#[tauri::command]
fn password_get(state: State<AppState>, webview: Webview, id: String) -> Result<String, String> {
    if !caller_is_local(&webview) {
        return Err("Open the home page to view saved passwords.".to_string());
    }
    let key = state
        .vault
        .lock()
        .map_err(|e| e.to_string())?
        .key()
        .ok_or("Unlock the vault first.")?;
    let entry = state.store.password(&id).ok_or("Not found.")?;
    let nonce = vault::unb64(&entry.nonce)?;
    let ciphertext = vault::unb64(&entry.ciphertext)?;
    let plain = vault::decrypt(&key, &nonce, &ciphertext)?;
    String::from_utf8(plain).map_err(|e| e.to_string())
}

#[tauri::command]
fn password_remove(state: State<AppState>, webview: Webview, id: String) -> Result<(), String> {
    if !caller_is_local(&webview) {
        return Err("Open the home page to manage saved passwords.".to_string());
    }
    state.store.remove_password(&id)
}

#[tauri::command]
fn downloads_list(state: State<AppState>) -> Vec<DownloadRow> {
    state.downloads.list()
}

#[tauri::command]
fn download_start(state: State<AppState>, url: String, name: String, dir: Option<String>) -> i64 {
    state.downloads.start(&url, &name, dir.as_deref())
}

#[tauri::command]
fn download_pause(state: State<AppState>, id: i64) -> bool {
    state.downloads.pause(id)
}

#[tauri::command]
fn download_resume(state: State<AppState>, id: i64) -> bool {
    state.downloads.resume(id)
}

#[tauri::command]
fn download_cancel(state: State<AppState>, id: i64) -> bool {
    state.downloads.cancel(id)
}

#[tauri::command]
fn download_remove(state: State<AppState>, id: i64, deletefile: bool) -> bool {
    state.downloads.remove(id, deletefile)
}

#[tauri::command]
fn adblock_css(state: State<AppState>, url: String) -> String {
    state.adblock.cosmetic_css(&url)
}

#[tauri::command]
fn adblock_stats(state: State<AppState>) -> serde_json::Value {
    serde_json::json!({
        "enabled": state.adblock.enabled(),
        "blocked": state.adblock.blocked(),
    })
}

#[tauri::command]
fn adblock_set_enabled(state: State<AppState>, enabled: bool) {
    state.adblock.set_enabled(enabled);
}

#[tauri::command]
fn adblock_reload(state: State<AppState>) -> bool {
    state.adblock.reload()
}

#[tauri::command]
fn app_info() -> serde_json::Value {
    serde_json::json!({
        "name": "Infinity Browser",
        "version": env!("CARGO_PKG_VERSION"),
    })
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .setup(|app| {
            let data = app
                .path()
                .app_data_dir()
                .unwrap_or_else(|_| PathBuf::from("."));
            let _ = std::fs::create_dir_all(&data);

            let store = Store::new(&data)
                .map_err(|e| std::io::Error::new(std::io::ErrorKind::Other, e))?;
            let adblock = AdBlockService::new(&data);
            let downloads = Arc::new(
                DownloadManager::new(&data)
                    .map_err(|e| std::io::Error::new(std::io::ErrorKind::Other, e))?,
            );

            app.manage(AppState {
                store,
                adblock,
                downloads,
                vault: Mutex::new(Vault::default()),
            });
            Ok(())
        })
        .on_page_load(|webview, payload| {
            use tauri::webview::PageLoadEvent;
            match payload.event() {
                PageLoadEvent::Started => {
                    let _ = webview.eval(EARLY_JS);
                }
                PageLoadEvent::Finished => {
                    let _ = webview.eval(CHROME_JS);
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            settings_get,
            settings_set,
            bookmarks_list,
            bookmark_add,
            bookmark_remove,
            history_list,
            history_add,
            history_clear,
            history_remove,
            vault_status,
            vault_setup,
            vault_unlock,
            vault_lock,
            password_add,
            password_list,
            password_get,
            password_remove,
            downloads_list,
            download_start,
            download_pause,
            download_resume,
            download_cancel,
            download_remove,
            adblock_css,
            adblock_stats,
            adblock_set_enabled,
            adblock_reload,
            app_info
        ])
        .run(tauri::generate_context!())
        .expect("error while running Infinity Browser");
}
