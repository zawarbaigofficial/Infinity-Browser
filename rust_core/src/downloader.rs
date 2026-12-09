//! Resumable HTTP downloads with SQLite state tracking.
//!
//! Each download runs on a Tokio runtime owned by the manager. Pause/resume/
//! cancel are cooperative flags checked while the response body streams.

use futures_util::StreamExt;
use rusqlite::{params, Connection, OptionalExtension};
use serde::Serialize;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tokio::io::AsyncWriteExt;
use tokio::runtime::Runtime;

pub const STATUS_RUNNING: &str = "running";
pub const STATUS_PAUSED: &str = "paused";
pub const STATUS_COMPLETED: &str = "completed";
pub const STATUS_FAILED: &str = "failed";
pub const STATUS_CANCELLED: &str = "cancelled";

const SCHEMA: &str = r#"
CREATE TABLE IF NOT EXISTS downloads (
    id               INTEGER PRIMARY KEY AUTOINCREMENT,
    url              TEXT    NOT NULL,
    file_name        TEXT    NOT NULL,
    dest_path        TEXT    NOT NULL,
    mime             TEXT,
    total_bytes      INTEGER NOT NULL DEFAULT 0,
    downloaded_bytes INTEGER NOT NULL DEFAULT 0,
    status           TEXT    NOT NULL,
    error            TEXT,
    created_at       INTEGER NOT NULL,
    updated_at       INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_downloads_created ON downloads(created_at DESC);
"#;

#[derive(Serialize, Clone, Debug)]
pub struct DownloadRow {
    pub id: i64,
    pub url: String,
    pub file_name: String,
    pub dest_path: String,
    pub mime: Option<String>,
    pub total_bytes: i64,
    pub downloaded_bytes: i64,
    pub status: String,
    pub error: Option<String>,
    pub created_at: i64,
    pub updated_at: i64,
}

#[derive(Clone)]
struct Control {
    paused: Arc<AtomicBool>,
    cancelled: Arc<AtomicBool>,
}

impl Control {
    fn new() -> Self {
        Self {
            paused: Arc::new(AtomicBool::new(false)),
            cancelled: Arc::new(AtomicBool::new(false)),
        }
    }
}

pub struct DownloadManager {
    root: PathBuf,
    db_path: PathBuf,
    rt: Runtime,
    client: reqwest::Client,
    controls: Mutex<HashMap<i64, Control>>,
}

impl DownloadManager {
    pub fn new(root: &Path) -> Result<Self, String> {
        fs::create_dir_all(root.join("downloads")).map_err(|e| e.to_string())?;
        let db_path = root.join("downloads.db");
        let conn = Connection::open(&db_path).map_err(|e| e.to_string())?;
        conn.execute_batch(SCHEMA).map_err(|e| e.to_string())?;
        // A previous app session cannot still be running these.
        let _ = conn.execute(
            "UPDATE downloads SET status = ?1 WHERE status = ?2",
            params![STATUS_PAUSED, STATUS_RUNNING],
        );

        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .map_err(|e| e.to_string())?;

        let client = reqwest::Client::builder()
            .user_agent("Mozilla/5.0 (Linux; Android 14) InfinityBrowser/0.1")
            .connect_timeout(Duration::from_secs(20))
            .build()
            .map_err(|e| e.to_string())?;

        Ok(Self {
            root: root.to_path_buf(),
            db_path,
            rt,
            client,
            controls: Mutex::new(HashMap::new()),
        })
    }

    fn conn(&self) -> Result<Connection, String> {
        Connection::open(&self.db_path).map_err(|e| e.to_string())
    }

    /// Start a download and return its id (-1 on failure).
    pub fn start(self: &Arc<Self>, url: &str, file_name: &str, dest_dir: Option<&str>) -> i64 {
        if url.is_empty() {
            return -1;
        }
        let safe_name = sanitize_file_name(file_name);
        let dir = dest_dir
            .filter(|d| !d.is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| self.root.join("downloads"));
        if fs::create_dir_all(&dir).is_err() {
            return -1;
        }
        let path = unique_path(&dir, &safe_name);
        let now = now_secs();

        let insert = || -> Result<i64, rusqlite::Error> {
            let conn = Connection::open(&self.db_path)?;
            conn.execute(
                "INSERT INTO downloads
                 (url, file_name, dest_path, total_bytes, downloaded_bytes, status, created_at, updated_at)
                 VALUES (?1, ?2, ?3, 0, 0, ?4, ?5, ?5)",
                params![
                    url,
                    safe_name,
                    path.to_string_lossy(),
                    STATUS_RUNNING,
                    now
                ],
            )?;
            Ok(conn.last_insert_rowid())
        };

        let id = match insert() {
            Ok(id) => id,
            Err(_) => return -1,
        };
        self.spawn(id, url.to_string(), path);
        id
    }

    fn spawn(self: &Arc<Self>, id: i64, url: String, path: PathBuf) {
        let control = Control::new();
        self.controls.lock().unwrap().insert(id, control.clone());
        let me = Arc::clone(self);
        self.rt.spawn(async move {
            me.run(id, url, path, control).await;
        });
    }

    pub fn pause(&self, id: i64) -> bool {
        if let Some(c) = self.controls.lock().unwrap().get(&id) {
            c.paused.store(true, Ordering::SeqCst);
            return true;
        }
        false
    }

    pub fn cancel(&self, id: i64) -> bool {
        let control = self.controls.lock().unwrap().remove(&id);
        match control {
            Some(c) => {
                c.cancelled.store(true, Ordering::SeqCst);
                c.paused.store(false, Ordering::SeqCst);
                true
            }
            None => {
                // No live task: clean up the row and the partial file directly.
                if let Ok(row) = self.get(id) {
                    let _ = fs::remove_file(&row.dest_path);
                    let _ = self.set_state(id, STATUS_CANCELLED, None, row.downloaded_bytes, row.total_bytes);
                }
                true
            }
        }
    }

    pub fn resume(self: &Arc<Self>, id: i64) -> bool {
        let row = match self.get(id) {
            Ok(row) => row,
            Err(_) => return false,
        };
        if row.status == STATUS_COMPLETED {
            return false;
        }
        let control = Control::new();
        self.controls.lock().unwrap().insert(id, control.clone());
        let me = Arc::clone(self);
        let path = PathBuf::from(row.dest_path);
        let url = row.url;
        self.rt.spawn(async move {
            me.run(id, url, path, control).await;
        });
        true
    }

    pub fn remove(&self, id: i64, delete_file: bool) -> bool {
        if let Ok(row) = self.get(id) {
            if delete_file {
                let _ = fs::remove_file(&row.dest_path);
            }
        }
        match self.conn() {
            Ok(conn) => conn
                .execute("DELETE FROM downloads WHERE id = ?1", params![id])
                .is_ok(),
            Err(_) => false,
        }
    }

    pub fn list(&self) -> Vec<DownloadRow> {
        let conn = match self.conn() {
            Ok(c) => c,
            Err(_) => return Vec::new(),
        };
        let mut stmt = match conn.prepare(
            "SELECT id, url, file_name, dest_path, mime, total_bytes, downloaded_bytes,
                    status, error, created_at, updated_at
             FROM downloads ORDER BY created_at DESC, id DESC",
        ) {
            Ok(s) => s,
            Err(_) => return Vec::new(),
        };
        let rows = stmt.query_map([], map_row);
        match rows {
            Ok(iter) => iter.filter_map(|r| r.ok()).collect(),
            Err(_) => Vec::new(),
        }
    }

    pub fn get(&self, id: i64) -> Result<DownloadRow, String> {
        let conn = self.conn()?;
        conn.query_row(
            "SELECT id, url, file_name, dest_path, mime, total_bytes, downloaded_bytes,
                    status, error, created_at, updated_at
             FROM downloads WHERE id = ?1",
            params![id],
            map_row,
        )
        .optional()
        .map_err(|e| e.to_string())?
        .ok_or_else(|| "download not found".to_string())
    }

    fn set_state(
        &self,
        id: i64,
        status: &str,
        error: Option<&str>,
        downloaded: i64,
        total: i64,
    ) {
        if let Ok(conn) = self.conn() {
            let _ = conn.execute(
                "UPDATE downloads
                 SET status = ?1, error = ?2, downloaded_bytes = ?3, total_bytes = ?4, updated_at = ?5
                 WHERE id = ?6",
                params![status, error, downloaded, total, now_secs(), id],
            );
        }
    }

    fn set_progress(&self, id: i64, downloaded: i64, total: i64) {
        if let Ok(conn) = self.conn() {
            let _ = conn.execute(
                "UPDATE downloads SET downloaded_bytes = ?1, total_bytes = ?2, updated_at = ?3 WHERE id = ?4",
                params![downloaded, total, now_secs(), id],
            );
        }
    }

    async fn run(&self, id: i64, url: String, path: PathBuf, control: Control) {
        let result = self.stream(id, &url, &path, &control).await;
        self.controls.lock().unwrap().remove(&id);

        if control.cancelled.load(Ordering::SeqCst) {
            let _ = fs::remove_file(&path);
            self.set_state(id, STATUS_CANCELLED, None, 0, 0);
            return;
        }
        if control.paused.load(Ordering::SeqCst) {
            let downloaded = fs::metadata(&path).map(|m| m.len() as i64).unwrap_or(0);
            let total = self.get(id).map(|r| r.total_bytes).unwrap_or(0);
            self.set_state(id, STATUS_PAUSED, None, downloaded, total);
            return;
        }
        match result {
            Ok(()) => {
                let size = fs::metadata(&path).map(|m| m.len() as i64).unwrap_or(0);
                self.set_state(id, STATUS_COMPLETED, None, size, size);
            }
            Err(err) => {
                let downloaded = fs::metadata(&path).map(|m| m.len() as i64).unwrap_or(0);
                self.set_state(id, STATUS_FAILED, Some(&err), downloaded, 0);
            }
        }
    }

    async fn stream(
        &self,
        id: i64,
        url: &str,
        path: &Path,
        control: &Control,
    ) -> Result<(), String> {
        let mut existing = fs::metadata(path).map(|m| m.len()).unwrap_or(0);

        // Already complete? Do not re-download.
        if let Ok(row) = self.get(id) {
            if row.total_bytes > 0 && existing >= row.total_bytes as u64 {
                return Ok(());
            }
        }

        let mut request = self.client.get(url);
        if existing > 0 {
            request = request.header("Range", format!("bytes={}-", existing));
        }
        let response = request.send().await.map_err(|e| e.to_string())?;
        let status = response.status();
        if !status.is_success() {
            return Err(format!("HTTP {}", status.as_u16()));
        }

        let partial = status.as_u16() == 206;
        if !partial {
            existing = 0;
        }
        let total = existing as i64 + response.content_length().unwrap_or(0) as i64;

        let mut file = tokio::fs::OpenOptions::new()
            .create(true)
            .write(true)
            .append(partial && existing > 0)
            .truncate(!(partial && existing > 0))
            .open(path)
            .await
            .map_err(|e| e.to_string())?;

        let mut downloaded = existing as i64;
        self.set_progress(id, downloaded, total);

        let mut stream = response.bytes_stream();
        let mut last_write = Instant::now();
        let mut last_flush = Instant::now();

        while let Some(chunk) = stream.next().await {
            if control.cancelled.load(Ordering::SeqCst) || control.paused.load(Ordering::SeqCst) {
                let _ = file.flush().await;
                return Ok(());
            }
            let chunk = chunk.map_err(|e| e.to_string())?;
            file.write_all(&chunk).await.map_err(|e| e.to_string())?;
            downloaded += chunk.len() as i64;
            last_write = Instant::now();

            // Keep SQLite writes light: at most twice per second.
            if last_flush.elapsed() >= Duration::from_millis(500) {
                let _ = file.flush().await;
                self.set_progress(id, downloaded, total);
                last_flush = Instant::now();
            }
        }

        let _ = file.flush().await;
        let _ = last_write;
        self.set_progress(id, downloaded, if total > 0 { total } else { downloaded });
        Ok(())
    }
}

fn map_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<DownloadRow> {
    Ok(DownloadRow {
        id: row.get(0)?,
        url: row.get(1)?,
        file_name: row.get(2)?,
        dest_path: row.get(3)?,
        mime: row.get(4)?,
        total_bytes: row.get(5)?,
        downloaded_bytes: row.get(6)?,
        status: row.get(7)?,
        error: row.get(8)?,
        created_at: row.get(9)?,
        updated_at: row.get(10)?,
    })
}

fn sanitize_file_name(name: &str) -> String {
    let trimmed = name.trim();
    let base = if trimmed.is_empty() {
        "download"
    } else {
        trimmed
    };
    let cleaned: String = base
        .chars()
        .map(|c| match c {
            '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|' => '_',
            c if c.is_control() => '_',
            c => c,
        })
        .collect();
    if cleaned.trim().is_empty() {
        "download".to_string()
    } else {
        cleaned
    }
}

fn unique_path(dir: &Path, name: &str) -> PathBuf {
    let candidate = dir.join(name);
    if !candidate.exists() {
        return candidate;
    }
    let path = Path::new(name);
    let stem = path
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("download");
    let ext = path.extension().and_then(|s| s.to_str()).unwrap_or("");
    for n in 1..10_000 {
        let file = if ext.is_empty() {
            format!("{stem} ({n})")
        } else {
            format!("{stem} ({n}).{ext}")
        };
        let candidate = dir.join(file);
        if !candidate.exists() {
            return candidate;
        }
    }
    dir.join(name)
}

fn now_secs() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}
