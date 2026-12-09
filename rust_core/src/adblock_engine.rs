//! Network + cosmetic ad blocking engine built on `adblock`.
//!
//! The engine is not `Send`/`Sync`, so it is owned by one worker thread.
//! All FFI calls are forwarded to that thread.

use adblock::engine::Engine;
use adblock::lists::{FilterSet, ParseOptions};
use adblock::request::Request;
use std::fs;
use std::path::{Path, PathBuf};

const SEED_LIST: &str = include_str!("../assets/filters.txt");
const CACHE_FILE: &str = "adblock_engine.bin";

pub struct AdBlocker {
    engine: Engine,
    data_dir: PathBuf,
}

impl AdBlocker {
    /// Load a cached engine if it is valid, otherwise compile the seed list
    /// plus any user lists in `<data_dir>/filters/*.txt`.
    pub fn load(data_dir: &Path) -> Self {
        let cache = data_dir.join(CACHE_FILE);
        let mut engine = Engine::default();

        if cache_is_fresh(data_dir, &cache) {
            if let Ok(bytes) = fs::read(&cache) {
                if !bytes.is_empty() && engine.deserialize(&bytes).is_ok() {
                    return Self {
                        engine,
                        data_dir: data_dir.to_path_buf(),
                    };
                }
            }
        }

        Self::compile(data_dir)
    }

    /// Rebuild the engine from the filter files, ignoring the cache.
    fn compile(data_dir: &Path) -> Self {
        let cache = data_dir.join(CACHE_FILE);
        let mut set = FilterSet::new(false);
        set.add_filter_list(SEED_LIST.to_string(), ParseOptions::default());

        if let Ok(entries) = fs::read_dir(data_dir.join("filters")) {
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
        if let Some(parent) = cache.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let _ = fs::write(&cache, engine.serialize());

        Self {
            engine,
            data_dir: data_dir.to_path_buf(),
        }
    }

    /// True when the request should never reach the network.
    pub fn should_block(&self, url: &str, source_url: &str, resource_type: &str) -> bool {
        let request = match Request::new(url, source_url, normalize_type(resource_type), "GET") {
            Ok(request) => request,
            Err(_) => return false,
        };
        let result = self.engine.check_network_request(&request);
        result.filter.is_some() && result.exception.is_none()
    }

    /// CSS that hides ad slots for this URL. Empty string when nothing matches.
    pub fn cosmetic_css(&self, page_url: &str) -> String {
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

        // Scriptlets are cosmetic JS from the filter list (e.g. anti-adblock fixes).
        if !resources.injected_script.is_empty() {
            css.push_str("/* scriptlet available */\n");
        }

        css
    }

    pub fn reload(&mut self) -> bool {
        let fresh = Self::compile(&self.data_dir);
        self.engine = fresh.engine;
        true
    }
}

/// Cache is usable only when it is newer than every filter file.
fn cache_is_fresh(data_dir: &Path, cache: &Path) -> bool {
    let cache_time = match fs::metadata(cache).and_then(|m| m.modified()) {
        Ok(t) => t,
        Err(_) => return false,
    };
    if let Ok(entries) = fs::read_dir(data_dir.join("filters")) {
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

/// Normalize WebView resource type names to the strings `adblock` expects.
pub fn normalize_type(raw: &str) -> &'static str {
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

/// Hides ad containers that stay visible after their network request is blocked.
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
[id^="google_ads_"] { display: none !important; }
"#;
