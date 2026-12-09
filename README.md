# Infinity Browser

A fast, ad-free mobile browser. Flutter draws the UI, `flutter_inappwebview`
renders pages, and a Rust core does ad blocking and downloads through
`dart:ffi`.

## What is inside

```
rust_core/
  Cargo.toml
  assets/filters.txt        seed filter list (uBlock syntax)
  src/adblock_engine.rs      Engine, cache, cosmetic CSS
  src/downloader.rs         resumable HTTP downloads + SQLite state
  src/lib.rs                C ABI used by dart:ffi
  build_android.sh          cross-compile for Android ABIs
lib/
  main.dart                 startup, native init, notifications
  ffi/native_bridge.dart    FFI bindings (no JNI boilerplate)
  models/                   tab + download models
  state/browser_store.dart  tabs, downloads, settings, 700 ms poll
  browser/browser_view.dart WebView, shouldInterceptRequest, cosmetics
  browser/start_page.dart   new-tab search screen
  browser/tabs_page.dart    tab switcher
  browser/browser_shell.dart bottom navigation + tab stack
  downloads/downloads_page.dart
  settings/settings_page.dart
  services/notification_service.dart
  theme/app_theme.dart      dark aurora theme
```

## How the parts connect

**Start up.** Dart passes the app support directory to `browser_init`. Rust
creates the folder, opens `downloads.db` (SQLite, WAL not needed for this
volume), and starts one adblock worker thread. The engine compiles
`assets/filters.txt` plus every `*.txt` in `<data>/filters/` on first launch
and caches the binary engine in `adblock_engine.bin`.

**Ad blocking.** On Android, `shouldInterceptRequest` runs for each
subresource. Dart asks Rust `browser_should_block(url, source, type)`. When
true, the WebView returns `WebResourceResponse` with zero bytes, so the
request never reaches the network. Main-frame documents are never blocked.
On iOS, `shouldInterceptRequest` is not reliable; use a `WKContentRuleList`
(or the same cosmetic CSS/UserScript at document end) — the Rust engine still
answers `browser_cosmetic_css`.

**Cosmetic filtering.** After `onLoadStop`, Dart asks Rust for the CSS for the
page URL and injects one `<style>` element. This hides specific selectors from
the filter list and collapses common empty ad slots
(`ins.adsbygoogle`, `[id^="div-gpt-ad"]`, ...).

**Downloads.** `onDownloadStartRequest` calls
`browser_start_download(url, name, dir)`. Rust inserts a row, then streams the
file on a Tokio runtime. If a partial file exists it sends
`Range: bytes=<offset>-` and appends a `206` response; a `200` response
restarts the file. Status changes (`running`, `paused`, `completed`, `failed`,
`cancelled`) are written to SQLite at most twice per second.

**Progress and notifications.** Dart polls `browser_downloads_json()` every
700 ms, rebuilds the downloads screen and shows local notifications
(`flutter_local_notifications`): an ongoing progress notification for active
files on Android, plus a completion or failure alert on Android, iOS and macOS.

## Build

Rust (host check):

```bash
cd rust_core
cargo check
```

Android native library:

```bash
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
export ANDROID_NDK_HOME=$HOME/Android/Sdk/ndk/<version>
cd rust_core && chmod +x build_android.sh && ./build_android.sh release
```

This copies `librust_core.so` into
`android/app/src/main/jniLibs/<abi>/`. Then:

```bash
flutter pub get
flutter run
```

The app still starts if the library is missing; the UI shows "Native core
offline" and downloads cannot start.

Windows desktop (from a Windows machine with the Flutter Windows toolchain):

```powershell
rustup target add x86_64-pc-windows-msvc
flutter pub get
cargo build --manifest-path rust_core/Cargo.toml --target x86_64-pc-windows-msvc --release
flutter build windows --release
powershell -File rust_core/build_windows.ps1   # copies rust_core.dll next to the exe
```

The result is `build/windows/x64/runner/Release/`. The `Build Windows Desktop`
GitHub Actions workflow does the same and uploads `infinity-browser-windows.zip`.

**iOS.** Add the static library (`cargo build --target aarch64-apple-ios`)
to the Runner target, then set `NativeBridge` to `DynamicLibrary.process()`.
Use `WKContentRuleList` for network blocking as noted above.

## Filter lists

Put any uBlock/AdBlock-format `.txt` list in the app data folder under
`filters/`. Settings → Reload rebuilds the engine immediately. The engine
cache is reused on launch only while it is newer than every filter file. The
seed list is intentionally small; add EasyList for full coverage.

## Notes and limits

- `browser_should_block` is a synchronous FFI call. Keep filter lists
  reasonable (tens of thousands of rules are fine) and call it only for
  subresources.
- Pause/resume is cooperative: the current chunk finishes before the file is
  closed.
- Cleartext HTTP is enabled for developer convenience; turn it off for release.
- Android release signing uses the debug key until you add your own keystore.
