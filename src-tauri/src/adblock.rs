//! Ad blocking engine (network rules + cosmetic CSS) built on the `adblock` crate.
//!
//! The engine is owned by one worker thread. Commands are forwarded to it.

use adblock::engine::Engine;
use adblock::lists::{FilterSet, ParseOptions};
use adblock::request::Request;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{channel, Sender};
use std::sync::Mutex;
use std::thread;
use std::time::Duration;

const SEED_LIST: &str = include_str!("../assets/filters.txt");
const CACHE_FILE: &str = "adblock_engine.bin";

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

pub struct AdBlockService {
    tx: Mutex<Sender<Cmd>>,
    enabled: AtomicBool,
    blocked: AtomicU64,
}

impl AdBlockService {
    pub fn new(dir: &Path) -> Self {
        let (tx, rx) = channel::<Cmd>();
        let dir = dir.to_path_buf();
        let _ = thread::Builder::new()
            .name("infinity-adblock".into())
            .spawn(move || {
                let mut holder = Holder::load(&dir);
                while let Ok(cmd) = rx.recv() {
                    match cmd {
                        Cmd::Block {
                            url,
                            source,
                            kind,
                            reply,
                        } => {
                            let _ = reply.send(holder.should_block(&url, &source, &kind));
                        }
                        Cmd::Css { url, reply } => {
                            let _ = reply.send(holder.cosmetic_css(&url));
                        }
                        Cmd::Reload { reply } => {
                            let _ = reply.send(holder.reload());
                        }
                    }
                }
            });

        Self {
            tx: Mutex::new(tx),
            enabled: AtomicBool::new(true),
            blocked: AtomicU64::new(0),
        }
    }

    pub fn should_block(&self, url: &str, source: &str, kind: &str) -> bool {
        if !self.enabled.load(Ordering::Relaxed) {
            return false;
        }
        let (reply, answer) = channel();
        let sent = self
            .tx
            .lock()
            .ok()
            .map(|tx| {
                tx.send(Cmd::Block {
                    url: url.to_string(),
                    source: source.to_string(),
                    kind: kind.to_string(),
                    reply,
                })
                .is_ok()
            })
            .unwrap_or(false);
        if !sent {
            return false;
        }
        let matched = answer.recv_timeout(Duration::from_millis(800)).unwrap_or(false);
        if matched {
            self.blocked.fetch_add(1, Ordering::Relaxed);
        }
        matched
    }

    pub fn cosmetic_css(&self, url: &str) -> String {
        let (reply, answer) = channel();
        let sent = self
            .tx
            .lock()
            .ok()
            .map(|tx| {
                tx.send(Cmd::Css {
                    url: url.to_string(),
                    reply,
                })
                .is_ok()
            })
            .unwrap_or(false);
        if !sent {
            return String::new();
        }
        answer.recv_timeout(Duration::from_millis(1200)).unwrap_or_default()
    }

    pub fn reload(&self) -> bool {
        let (reply, answer) = channel();
        let sent = self
            .tx
            .lock()
            .ok()
            .map(|tx| tx.send(Cmd::Reload { reply }).is_ok())
            .unwrap_or(false);
        if !sent {
            return false;
        }
        answer.recv_timeout(Duration::from_secs(5)).unwrap_or(false)
    }

    pub fn set_enabled(&self, value: bool) {
        self.enabled.store(value, Ordering::Relaxed);
    }

    pub fn enabled(&self) -> bool {
        self.enabled.load(Ordering::Relaxed)
    }

    pub fn blocked(&self) -> u64 {
        self.blocked.load(Ordering::Relaxed)
    }
}

struct Holder {
    engine: Engine,
    dir: PathBuf,
}

impl Holder {
    fn load(dir: &Path) -> Self {
        let cache = dir.join(CACHE_FILE);
        let mut engine = Engine::default();

        if cache_is_fresh(dir, &cache) {
            if let Ok(bytes) = fs::read(&cache) {
                if !bytes.is_empty() && engine.deserialize(&bytes).is_ok() {
                    return Self {
                        engine,
                        dir: dir.to_path_buf(),
                    };
                }
            }
        }
        Self::compile(dir)
    }

    fn compile(dir: &Path) -> Self {
        let cache = dir.join(CACHE_FILE);
        let mut set = FilterSet::new(false);
        set.add_filter_list(SEED_LIST.to_string(), ParseOptions::default());

        if let Ok(entries) = fs::read_dir(dir.join("filters")) {
            for entry in entries.flatten() {
                let path = entry.path();
                if path.extension().and_then(|e| e.to_str()) == Some("txt") {
                    if let Ok(text) = fs::read_to_string(&path) {
                        set.add_filter_list(text, ParseOptions::default());
                    }
                }
            }
        }

        let engine = Engine::new_with_filter_set(set);
        let _ = fs::create_dir_all(dir);
        let _ = fs::write(&cache, engine.serialize());

        Self {
            engine,
            dir: dir.to_path_buf(),
        }
    }

    fn should_block(&self, url: &str, source: &str, kind: &str) -> bool {
        let request = match Request::new(url, source, normalize_type(kind), "GET") {
            Ok(request) => request,
            Err(_) => return false,
        };
        let result = self.engine.check_network_request(&request);
        result.filter.is_some() && result.exception.is_none()
    }

    fn cosmetic_css(&self, page_url: &str) -> String {
        let resources = self.engine.url_cosmetic_resources(page_url);
        let mut css = String::new();

        if !resources.hide_selectors.is_empty() {
            let selectors = resources
                .hide_selectors
                .iter()
                .filter(|s| !s.contains('\n'))
                .cloned()
                .collect::<Vec<_>>()
                .join(",\n");
            if !selectors.is_empty() {
                css.push_str(&selectors);
                css.push_str(" { display: none !important; }\n");
            }
        }
        css.push_str(EMPTY_SLOT_CSS);
        css
    }

    fn reload(&mut self) -> bool {
        let fresh = Self::compile(&self.dir);
        self.engine = fresh.engine;
        true
    }
}

fn cache_is_fresh(dir: &Path, cache: &Path) -> bool {
    let cache_time = match fs::metadata(cache).and_then(|m| m.modified()) {
        Ok(time) => time,
        Err(_) => return false,
    };
    if let Ok(entries) = fs::read_dir(dir.join("filters")) {
        for entry in entries.flatten() {
            if let Ok(modified) = entry.metadata().and_then(|m| m.modified()) {
                if modified > cache_time {
                    return false;
                }
            }
        }
    }
    true
}

fn normalize_type(raw: &str) -> &'static str {
    match raw.to_ascii_lowercase().as_str() {
        "document" | "main_frame" | "mainframe" => "document",
        "subdocument" | "sub_frame" | "iframe" => "subdocument",
        "stylesheet" | "style" | "css" => "stylesheet",
        "script" | "javascript" => "script",
        "image" | "img" => "image",
        "font" => "font",
        "media" | "video" | "audio" => "media",
        "xmlhttprequest" | "xhr" | "fetch" => "xmlhttprequest",
        "websocket" => "websocket",
        "ping" => "ping",
        _ => "other",
    }
}

const EMPTY_SLOT_CSS: &str = r#"
ins.adsbygoogle,
[id^="google_ads_iframe"],
[id^="div-gpt-ad"],
iframe[src*="doubleclick.net"],
iframe[src*="googlesyndication.com"],
[data-ad-slot],
[data-ad-client],
.ad-slot,
.ad-container,
.ad-wrapper,
.adsbygoogle,
.ad-banner,
.advertisement,
.sponsored,
.sponsored-content,
.sponsored-post,
.taboola,
.outbrain,
[id^="google_ads_"] { display: none !important; height: 0 !important; }
"#;
