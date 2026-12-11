# Infinity Browser

A fast, private, ad-free browser. The app is **Rust only** (Tauri v2) and uses
the operating system webview to render pages. There is no Flutter or Dart.

## Features

- Liquid-glass interface with a compact toolbar and a horizontally scrolling menu.
- Home screen with a search box, selectable search engines and quick links.
- Tabs (persisted), bookmarks, history, downloads and a settings panel.
- Password vault: Argon2id key derivation + AES-256-GCM encryption, unlocked by a master password.
- Ad blocking: `adblock` filter engine compiles the filter list; cosmetic filters and common ad slots are removed from every page, and script pop-ups are blocked.
- Download manager with pause, resume, cancel and delete (resumable HTTP, SQLite state).
- Light, dark and system themes plus an accent colour.
- App icon: the Infinity mark.

## Structure

```
src-tauri/
  Cargo.toml
  tauri.conf.json
  capabilities/default.json
  assets/filters.txt      seed filter list
  assets/early.js         pop-up blocking (runs first)
  assets/chrome.js        toolbar, menu, panels, home (injected into every page)
  src/lib.rs              setup + Tauri commands
  src/adblock.rs          filter engine worker
  src/downloads.rs        resumable downloads + SQLite
  src/store.rs            settings, bookmarks, history, vault metadata
  src/vault.rs            Argon2id + AES-256-GCM
src/
  index.html              home page shell
```

## How it works

Tauri starts one webview. The Rust backend injects `early.js` when a page starts
and `chrome.js` when it finishes. `chrome.js` draws the browser controls in a
Shadow DOM, so page CSS cannot break them. It calls Rust commands through
`window.__TAURI__` for bookmarks, history, downloads, settings and the vault.

The vault and password commands are limited to the local app page, except
saving a login, which must match the page's own origin.

## Build

Windows (from a Windows machine):

```powershell
npm install -g @tauri-apps/cli@^2
tauri icon src-tauri/icons/icon.png
tauri build
```

The installer is in `src-tauri/target/release/bundle/nsis/`.

Android (needs JDK 17, Android SDK and NDK 27):

```bash
npm install -g @tauri-apps/cli@^2
rustup target add aarch64-linux-android armv7-linux-androideabi i686-linux-android x86_64-linux-android
tauri icon src-tauri/icons/icon.png
tauri android init
export NDK_HOME="$ANDROID_HOME/ndk/27.0.12077973"
tauri android build --apk --target aarch64
```

The APK targets arm64 devices (almost all phones).

A plain `tauri android build` makes an **unsigned** APK, and Android will not
install it. The GitHub workflow signs the APK after the build with `zipalign`
and `apksigner`. It uses the sideload key in `ci/` (`android-signing.pk8` and
`android-signing.x509.pem`). This key is public and is only for side-loading.
Do not use it for Google Play. To use your own key, replace those two files.
If you keep the same key, a new APK installs over the old one.

GitHub Actions does both: `.github/workflows/build-windows.yml` and
`.github/workflows/build-android.yml`. Each uploads an artifact. The Android
artifact holds only the signed APK, `infinity-browser-arm64.apk`.

## Filter lists

Add uBlock/AdBlock-format `.txt` files to `<app data>/filters/`. Settings →
Reload filter lists rebuilds the engine.

## Limits

- Network-level ad blocking is not enabled in this build. Cosmetic filters,
  common ad-slot removal and pop-up blocking run. The `adblock` engine already
  answers network rules (`should_block`), so request interception can be wired
  to the platform webview later.
- The password vault cannot autofill forms yet; it can save logins and reveal
  or copy them from the Passwords panel.
