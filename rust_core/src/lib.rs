//! C ABI for the Flutter layer.
//!
//! Strings are UTF-8. Every `*mut c_char` returned here must be released with
//! `browser_free_string`. All calls are safe to make from a Dart isolate.

mod adblock_engine;
mod downloader;

use adblock_engine::AdBlocker;
use downloader::DownloadManager;
use std::ffi::{c_char, CStr, CString};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{channel, Sender};
use std::sync::{Arc, Mutex, OnceLock};
use std::thread;

const VERSION: &str = "0.1.0";

enum Cmd {
    Block {
        url: String,
        source: String,
        kind: String,
        reply: Sender<bool>,
    },
    Css {
        url: String,
        reply: Sender<String>,
    },
    Reload {
        reply: Sender<bool>,
    },
}

struct Core {
    tx: Mutex<Sender<Cmd>>,
    downloads: Arc<DownloadManager>,
    blocked: AtomicU64,
    enabled: AtomicBool,
}

static CORE: OnceLock<Core> = OnceLock::new();

unsafe fn read_cstr(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        None
    } else {
        Some(CStr::from_ptr(ptr).to_string_lossy().into_owned())
    }
}

fn out_string(value: String) -> *mut c_char {
    let clean = value.replace('\0', "");
    match CString::new(clean) {
        Ok(s) => s.into_raw(),
        Err(_) => CString::new("").unwrap().into_raw(),
    }
}

/// Load the adblock engine and open the download database.
/// `data_dir` must be a writable app-private directory.
#[no_mangle]
pub extern "C" fn browser_init(data_dir: *const c_char) -> bool {
    if CORE.get().is_some() {
        return true;
    }
    let dir = match unsafe { read_cstr(data_dir) } {
        Some(d) if !d.is_empty() => PathBuf::from(d),
        _ => return false,
    };
    if std::fs::create_dir_all(&dir).is_err() {
        return false;
    }

    let downloads = match DownloadManager::new(&dir) {
        Ok(m) => Arc::new(m),
        Err(_) => return false,
    };

    let (tx, rx) = channel::<Cmd>();
    let engine_dir = dir.clone();
    thread::Builder::new()
        .name("infinity-adblock".into())
        .spawn(move || {
            let mut engine = AdBlocker::load(&engine_dir);
            while let Ok(cmd) = rx.recv() {
                match cmd {
                    Cmd::Block {
                        url,
                        source,
                        kind,
                        reply,
                    } => {
                        let _ = reply.send(engine.should_block(&url, &source, &kind));
                    }
                    Cmd::Css { url, reply } => {
                        let _ = reply.send(engine.cosmetic_css(&url));
                    }
                    Cmd::Reload { reply } => {
                        let _ = reply.send(engine.reload());
                    }
                }
            }
        })
        .ok();

    let _ = CORE.set(Core {
        tx: Mutex::new(tx),
        downloads,
        blocked: AtomicU64::new(0),
        enabled: AtomicBool::new(true),
    });
    true
}

/// Ask the engine if a subresource must be dropped before it hits the network.
#[no_mangle]
pub extern "C" fn browser_should_block(
    url: *const c_char,
    source_url: *const c_char,
    resource_type: *const c_char,
) -> bool {
    let core = match CORE.get() {
        Some(c) => c,
        None => return false,
    };
    if !core.enabled.load(Ordering::Relaxed) {
        return false;
    }
    let (url, source, kind) = match unsafe {
        (read_cstr(url), read_cstr(source_url), read_cstr(resource_type))
    } {
        (Some(u), Some(s), Some(k)) => (u, s, k),
        _ => return false,
    };
    if url.is_empty() {
        return false;
    }

    let (reply, answer) = channel();
    let sent = core
        .tx
        .lock()
        .ok()
        .map(|tx| {
            tx.send(Cmd::Block {
                url,
                source,
                kind,
                reply,
            })
            .is_ok()
        })
        .unwrap_or(false);

    if !sent {
        return false;
    }
    let matched = answer.recv_timeout(std::time::Duration::from_millis(1000)).unwrap_or(false);
    if matched {
        core.blocked.fetch_add(1, Ordering::Relaxed);
    }
    matched
}

/// CSS text that hides ad slots for the given page. Free with `browser_free_string`.
#[no_mangle]
pub extern "C" fn browser_cosmetic_css(url: *const c_char) -> *mut c_char {
    let core = match CORE.get() {
        Some(c) => c,
        None => return out_string(String::new()),
    };
    let url = match unsafe { read_cstr(url) } {
        Some(u) => u,
        None => return out_string(String::new()),
    };
    let (reply, answer) = channel();
    if core
        .tx
        .lock()
        .map(|tx| tx.send(Cmd::Css { url, reply }).is_ok())
        .unwrap_or(false)
    {
        if let Ok(css) = answer.recv_timeout(std::time::Duration::from_millis(1500)) {
            return out_string(css);
        }
    }
    out_string(String::new())
}

#[no_mangle]
pub extern "C" fn browser_reload_filters() -> bool {
    let core = match CORE.get() {
        Some(c) => c,
        None => return false,
    };
    let (reply, answer) = channel();
    if core
        .tx
        .lock()
        .map(|tx| tx.send(Cmd::Reload { reply }).is_ok())
        .unwrap_or(false)
    {
        return answer.recv_timeout(std::time::Duration::from_secs(5)).unwrap_or(false);
    }
    false
}

#[no_mangle]
pub extern "C" fn browser_set_adblock_enabled(enabled: bool) -> bool {
    match CORE.get() {
        Some(core) => {
            core.enabled.store(enabled, Ordering::Relaxed);
            true
        }
        None => false,
    }
}

#[no_mangle]
pub extern "C" fn browser_adblock_enabled() -> bool {
    CORE.get()
        .map(|c| c.enabled.load(Ordering::Relaxed))
        .unwrap_or(false)
}

#[no_mangle]
pub extern "C" fn browser_blocked_count() -> u64 {
    CORE.get()
        .map(|c| c.blocked.load(Ordering::Relaxed))
        .unwrap_or(0)
}

/// Start a download. Returns the new id, or -1 on failure.
#[no_mangle]
pub extern "C" fn browser_start_download(
    url: *const c_char,
    file_name: *const c_char,
    dest_dir: *const c_char,
) -> i64 {
    let core = match CORE.get() {
        Some(c) => c,
        None => return -1,
    };
    let (url, name, dir) = match unsafe {
        (
            read_cstr(url),
            read_cstr(file_name),
            read_cstr(dest_dir),
        )
    } {
        (Some(u), Some(n), Some(d)) => (u, n, d),
        _ => return -1,
    };
    core.downloads.start(&url, &name, Some(&dir))
}

#[no_mangle]
pub extern "C" fn browser_pause_download(id: i64) -> bool {
    CORE.get().map(|c| c.downloads.pause(id)).unwrap_or(false)
}

#[no_mangle]
pub extern "C" fn browser_resume_download(id: i64) -> bool {
    CORE.get().map(|c| c.downloads.resume(id)).unwrap_or(false)
}

#[no_mangle]
pub extern "C" fn browser_cancel_download(id: i64) -> bool {
    CORE.get().map(|c| c.downloads.cancel(id)).unwrap_or(false)
}

#[no_mangle]
pub extern "C" fn browser_delete_download(id: i64, delete_file: bool) -> bool {
    CORE.get()
        .map(|c| c.downloads.remove(id, delete_file))
        .unwrap_or(false)
}

/// JSON array of all download rows. Free with `browser_free_string`.
#[no_mangle]
pub extern "C" fn browser_downloads_json() -> *mut c_char {
    let rows = CORE
        .get()
        .map(|c| c.downloads.list())
        .unwrap_or_default();
    out_string(serde_json::to_string(&rows).unwrap_or_else(|_| "[]".into()))
}

/// JSON object for one download, or `null`.
#[no_mangle]
pub extern "C" fn browser_download_json(id: i64) -> *mut c_char {
    let value = CORE
        .get()
        .and_then(|c| c.downloads.get(id).ok())
        .and_then(|row| serde_json::to_string(&row).ok())
        .unwrap_or_else(|| "null".into());
    out_string(value)
}

#[no_mangle]
pub extern "C" fn browser_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

#[no_mangle]
pub extern "C" fn browser_version() -> *mut c_char {
    out_string(VERSION.to_string())
}
