/* Infinity Browser chrome. Injected on every page by the Rust backend. */
(function () {
  if (window.__INFINITY_CHROME__) return;
  window.__INFINITY_CHROME__ = true;

  var TAURI = window.__TAURI__;
  var invoke = TAURI && TAURI.core && TAURI.core.invoke ? TAURI.core.invoke.bind(TAURI.core) : null;

  function call(cmd, args) {
    if (!invoke) return Promise.reject(new Error('Native bridge unavailable'));
    return Promise.resolve().then(function () { return invoke(cmd, args || {}); });
  }

  var LOCAL = location.hostname === 'tauri.localhost' || location.protocol === 'tauri:';
  var ENGINES = [
    { id: 'duckduckgo', name: 'DuckDuckGo', url: 'https://duckduckgo.com/?q=' },
    { id: 'google', name: 'Google', url: 'https://www.google.com/search?q=' },
    { id: 'brave', name: 'Brave', url: 'https://search.brave.com/search?q=' },
    { id: 'bing', name: 'Bing', url: 'https://www.bing.com/search?q=' },
    { id: 'startpage', name: 'Startpage', url: 'https://www.startpage.com/sp/search?query=' },
    { id: 'ecosia', name: 'Ecosia', url: 'https://www.ecosia.org/search?q=' },
    { id: 'yandex', name: 'Yandex', url: 'https://yandex.com/search/?text=' }
  ];
  var DEFAULTS = {
    theme: 'dark',
    accent: '#7c8cff',
    engine: 'duckduckgo',
    adblock: true,
    popupBlock: true,
    homeUrl: ''
  };
  var DEFAULT_LINKS = [
    { title: 'GitHub', url: 'https://github.com' },
    { title: 'YouTube', url: 'https://youtube.com' },
    { title: 'Reddit', url: 'https://reddit.com' },
    { title: 'Wikipedia', url: 'https://wikipedia.org' },
    { title: 'Gmail', url: 'https://mail.google.com' },
    { title: 'X', url: 'https://x.com' }
  ];

  var state = { settings: Object.assign({}, DEFAULTS), tabs: [], active: '' };
  var currentTitle = document.title || '';
  var ui = {};
  var downloadTimer = null;
  var toastTimer = null;
  var version = '0.1.0';

  function esc(value) {
    return String(value == null ? '' : value).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }
  function hostOf(url) {
    try { return new URL(url).hostname.replace(/^www\./, ''); } catch (e) { return String(url || ''); }
  }
  function engineFor(id) {
    for (var i = 0; i < ENGINES.length; i++) if (ENGINES[i].id === id) return ENGINES[i];
    return ENGINES[0];
  }
  function effectiveTheme() {
    if (state.settings.theme === 'system') {
      return window.matchMedia && window.matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark';
    }
    return state.settings.theme === 'light' ? 'light' : 'dark';
  }
  function fmtBytes(n) {
    n = Number(n || 0);
    if (n < 1024) return n + ' B';
    if (n < 1048576) return (n / 1024).toFixed(1) + ' KB';
    if (n < 1073741824) return (n / 1048576).toFixed(1) + ' MB';
    return (n / 1073741824).toFixed(2) + ' GB';
  }
  function isDownloadUrl(url) {
    try {
      var path = new URL(url).pathname.toLowerCase();
      return /\.(zip|rar|7z|tar|gz|bz2|xz|pdf|doc|docx|xls|xlsx|ppt|pptx|txt|csv|exe|msi|dmg|apk|iso|img|mp3|mp4|mkv|avi|mov|webm|flac|wav|epub|torrent)$/.test(path);
    } catch (e) { return false; }
  }
  function fileNameFrom(url) {
    try {
      var name = decodeURIComponent(new URL(url).pathname.split('/').pop() || '');
      return name || 'download';
    } catch (e) { return 'download'; }
  }
  function saveSettings() { call('settings_set', { key: 'ui', value: state.settings }).catch(function () {}); }
  function saveTabs() {
    return Promise.all([
      call('settings_set', { key: 'tabs', value: state.tabs }).catch(function () {}),
      call('settings_set', { key: 'activeTab', value: state.active }).catch(function () {})
    ]);
  }
  function toast(message) {
    if (!ui.toast) return;
    ui.toast.textContent = message;
    ui.toast.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { ui.toast.hidden = true; }, 2800);
  }

  function navigate(url) {
    if (!url) return;
    if (url === location.href) { location.reload(); return; }
    location.href = url;
  }
  function go(input) {
    var q = String(input || '').trim();
    if (!q) return;
    if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(q)) { navigate(q); return; }
    if (/^[\w.-]+\.[a-zA-Z]{2,}(\/|$)/.test(q) && !/\s/.test(q)) { navigate('https://' + q); return; }
    navigate(engineFor(state.settings.engine).url + encodeURIComponent(q));
  }
  function goHome() { navigate(state.settings.homeUrl || (LOCAL ? location.origin + '/' : 'http://tauri.localhost/')); }

  function applyTheme() {
    var theme = effectiveTheme();
    if (ui.host) {
      ui.host.setAttribute('data-theme', theme);
      ui.host.style.setProperty('--accent', state.settings.accent || DEFAULTS.accent);
    }
    document.documentElement.setAttribute('data-infinity-theme', theme);
  }

  function updateTabCount() {
    if (ui.tabcount) ui.tabcount.textContent = String(state.tabs.length || 1);
    var chips = ui.shadow ? ui.shadow.querySelectorAll('[data-engine]') : [];
    for (var i = 0; i < chips.length; i++) {
      chips[i].classList.toggle('active', chips[i].getAttribute('data-engine') === state.settings.engine);
    }
  }

  function renderChrome() {
    var host = document.createElement('div');
    host.id = '__infinity_host';
    host.style.cssText = 'all: initial; position: fixed; inset: 0 0 auto 0; z-index: 2147483647; pointer-events: none;';
    var shadow = host.attachShadow({ mode: 'open' });
    var css = [
      ':host { all: initial; }',
      ':host { --bg: 12,14,22; --fg: 238,241,255; --muted: 154,163,199; --line: rgba(255,255,255,.12); --accent: #7c8cff; }',
      ':host([data-theme="light"]) { --bg: 248,249,255; --fg: 20,22,42; --muted: 91,98,133; --line: rgba(20,30,70,.13); }',
      '* { box-sizing: border-box; }',
      'button, input, select { font-family: inherit; }',
      '.bar { position: fixed; top: 0; left: 0; right: 0; padding: 7px 8px 0; pointer-events: auto; font-family: -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif; color: rgb(var(--fg)); transition: transform .28s cubic-bezier(.2,.8,.2,1); }',
      '.bar.hidden { transform: translateY(-150%); }',
      '.row { display: flex; align-items: center; gap: 3px; padding: 5px; border-radius: 17px; background: rgba(var(--bg),.72); border: 1px solid var(--line); backdrop-filter: blur(26px) saturate(180%); -webkit-backdrop-filter: blur(26px) saturate(180%); box-shadow: 0 12px 40px rgba(0,0,0,.42), inset 0 1px 0 rgba(255,255,255,.1); }',
      '.icon, .logo { border: 0; background: transparent; color: rgb(var(--fg)); width: 34px; height: 34px; border-radius: 11px; display: grid; place-items: center; cursor: pointer; font-size: 17px; flex: none; }',
      '.icon:hover, .logo:hover { background: rgba(var(--fg),.08); }',
      '.logo { font-size: 23px; color: var(--accent); font-weight: 800; }',
      '.addr { flex: 1; min-width: 0; display: flex; align-items: center; gap: 6px; height: 34px; padding: 0 10px; border-radius: 12px; background: rgba(var(--fg),.06); border: 1px solid var(--line); }',
      '.addr input { flex: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: rgb(var(--fg)); font-size: 13.5px; }',
      '.addr .clear { border: 0; background: transparent; color: rgb(var(--muted)); cursor: pointer; font-size: 12px; }',
      '.lock { font-size: 11px; opacity: .75; }',
      '.shield { position: relative; }',
      '.badge { position: absolute; top: 1px; right: 1px; min-width: 14px; height: 14px; padding: 0 3px; border-radius: 7px; background: var(--accent); color: #fff; font-size: 9px; display: grid; place-items: center; }',
      '.chips { display: flex; gap: 5px; overflow-x: auto; padding: 6px 3px 2px; scrollbar-width: none; -webkit-overflow-scrolling: touch; }',
      '.chips::-webkit-scrollbar { display: none; }',
      '.chip { flex: none; border: 1px solid var(--line); background: rgba(var(--bg),.62); color: rgb(var(--muted)); border-radius: 999px; padding: 5px 11px; font-size: 11.5px; cursor: pointer; backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px); }',
      '.chip:hover { color: rgb(var(--fg)); }',
      '.chip.active { color: #fff; background: var(--accent); border-color: transparent; }',
      '.divider { flex: none; width: 1px; margin: 3px 2px; background: var(--line); }',
      '.bubble { position: fixed; left: 50%; bottom: 18px; transform: translate(-50%,28px) scale(.8); opacity: 0; pointer-events: none; width: 46px; height: 46px; border-radius: 16px; border: 1px solid var(--line); background: rgba(var(--bg),.85); color: var(--accent); font-size: 24px; font-weight: 800; backdrop-filter: blur(20px); box-shadow: 0 10px 30px rgba(0,0,0,.45); transition: .25s; cursor: pointer; }',
      '.bubble.show { opacity: 1; transform: translate(-50%,0) scale(1); pointer-events: auto; }',
      '.sheet { position: fixed; inset: 0; display: grid; place-items: center; padding: 20px; pointer-events: auto; }',
      '.sheet[hidden] { display: none; }',
      '.scrim { position: absolute; inset: 0; background: rgba(3,4,10,.5); backdrop-filter: blur(4px); }',
      '.panel { position: relative; width: min(620px,96vw); max-height: min(80vh,780px); display: flex; flex-direction: column; border-radius: 22px; background: rgba(var(--bg),.95); border: 1px solid var(--line); backdrop-filter: blur(30px) saturate(180%); box-shadow: 0 30px 90px rgba(0,0,0,.6); overflow: hidden; animation: pop .22s ease; }',
      '@keyframes pop { from { opacity: 0; transform: translateY(14px) scale(.98); } }',
      '.panel-head { display: flex; align-items: center; justify-content: space-between; padding: 16px 18px 10px; }',
      '.panel-head h2 { margin: 0; font-size: 16px; letter-spacing: -.01em; color: rgb(var(--fg)); }',
      '.panel-body { padding: 4px 18px 18px; overflow-y: auto; color: rgb(var(--fg)); }',
      '.item { display: flex; align-items: center; gap: 9px; padding: 10px 0; border-bottom: 1px solid var(--line); }',
      '.item:last-child { border-bottom: 0; }',
      '.item .grow { flex: 1; min-width: 0; }',
      '.item .t { font-size: 13.5px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }',
      '.item .u { font-size: 11.5px; color: rgb(var(--muted)); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }',
      '.item .actions { display: flex; gap: 6px; flex-wrap: wrap; justify-content: flex-end; }',
      '.mini { border: 1px solid var(--line); background: rgba(var(--fg),.05); color: rgb(var(--fg)); border-radius: 9px; padding: 6px 9px; font-size: 11.5px; cursor: pointer; }',
      '.mini:hover { border-color: var(--accent); }',
      '.primary { background: var(--accent); color: #fff; border: 0; border-radius: 11px; padding: 9px 14px; font-size: 12.5px; cursor: pointer; }',
      '.field { display: flex; gap: 8px; margin: 10px 0; flex-wrap: wrap; }',
      '.field input, .field select, .toggle select { flex: 1; min-width: 120px; background: rgba(var(--fg),.06); border: 1px solid var(--line); color: rgb(var(--fg)); border-radius: 10px; padding: 9px 11px; font-size: 12.5px; outline: 0; }',
      '.field input:focus, .field select:focus { border-color: var(--accent); }',
      '.toggle { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 12px 0; border-bottom: 1px solid var(--line); font-size: 13px; }',
      '.toggle select, .toggle input[type=color] { flex: none; width: auto; min-width: 120px; }',
      '.toggle input[type=color] { width: 44px; height: 32px; padding: 2px; border-radius: 9px; background: transparent; border: 1px solid var(--line); }',
      '.switch { width: 42px; height: 24px; border-radius: 999px; background: rgba(var(--fg),.16); position: relative; cursor: pointer; transition: .2s; flex: none; }',
      '.switch.on { background: var(--accent); }',
      '.switch::after { content: ""; position: absolute; top: 3px; left: 3px; width: 18px; height: 18px; border-radius: 50%; background: #fff; transition: .2s; }',
      '.switch.on::after { transform: translateX(18px); }',
      '.muted { color: rgb(var(--muted)); font-size: 12px; line-height: 1.5; }',
      '.empty { padding: 26px 4px; text-align: center; color: rgb(var(--muted)); font-size: 12.5px; }',
      '.bar-track { height: 5px; background: rgba(var(--fg),.1); border-radius: 999px; overflow: hidden; margin-top: 6px; }',
      '.bar-fill { height: 100%; background: linear-gradient(90deg,var(--accent),#b45cff); }',
      '.toast { position: fixed; left: 50%; bottom: 26px; transform: translateX(-50%); background: rgba(var(--bg),.97); color: rgb(var(--fg)); border: 1px solid var(--line); padding: 11px 16px; border-radius: 13px; font-size: 12.5px; box-shadow: 0 16px 44px rgba(0,0,0,.5); pointer-events: auto; max-width: 92vw; }',
      '.toast[hidden] { display: none; }',
      '.save { position: fixed; left: 50%; bottom: 26px; transform: translateX(-50%); width: min(420px,92vw); background: rgba(var(--bg),.98); border: 1px solid var(--line); border-radius: 16px; padding: 14px; box-shadow: 0 20px 60px rgba(0,0,0,.6); pointer-events: auto; }',
      '.save[hidden] { display: none; }',
      '.save .save-row { display: flex; gap: 8px; margin-top: 10px; justify-content: flex-end; }'
    ].join('');
    var markup = [
      '<button class="bubble" id="bubble" title="Show toolbar">∞</button>',
      '<div class="bar" id="bar">',
      '  <div class="row">',
      '    <button class="logo" id="logo" title="Home">∞</button>',
      '    <button class="icon" data-act="back" title="Back">‹</button>',
      '    <button class="icon" data-act="forward" title="Forward">›</button>',
      '    <button class="icon" data-act="reload" title="Reload">⟳</button>',
      '    <form class="addr" id="addr-form"><span class="lock" id="lock">🔒</span><input id="addr" spellcheck="false" autocomplete="off" /><button class="clear" id="addr-clear" type="button" title="Clear">✕</button></form>',
      '    <button class="icon shield" id="shield" title="Ad blocking">🛡<span class="badge" id="badge">0</span></button>',
      '    <button class="icon" data-act="downloads" title="Downloads">⇩</button>',
      '    <button class="icon" id="menu-btn" title="Menu">☰</button>',
      '  </div>',
      '  <div class="chips" id="chips">',
      '    <button class="chip" data-nav="home">⌂ Home</button>',
      '    <button class="chip" data-panel="tabs">Tabs <b id="tabcount">1</b></button>',
      '    <button class="chip" data-panel="bookmarks">★ Bookmarks</button>',
      '    <button class="chip" data-panel="history">◷ History</button>',
      '    <button class="chip" data-panel="downloads">⇩ Downloads</button>',
      '    <button class="chip" data-panel="passwords">⚿ Passwords</button>',
      '    <button class="chip" data-panel="settings">⚙ Settings</button>',
      '    <span class="divider"></span>',
      ENGINES.map(function (e) { return '<button class="chip" data-engine="' + e.id + '">' + e.name + '</button>'; }).join(''),
      '  </div>',
      '</div>',
      '<div class="sheet" id="sheet" hidden>',
      '  <div class="scrim" id="scrim"></div>',
      '  <div class="panel" role="dialog" aria-modal="true">',
      '    <div class="panel-head"><h2 id="panel-title"></h2><button class="icon" id="panel-close">✕</button></div>',
      '    <div class="panel-body" id="panel-body"></div>',
      '  </div>',
      '</div>',
      '<div class="toast" id="toast" hidden></div>',
      '<div class="save" id="save" hidden>',
      '  <div style="font-size:13px;font-weight:650">Save this login?</div>',
      '  <div class="muted" style="margin-top:4px"><span class="save-origin"></span> · <span class="save-user"></span></div>',
      '  <div class="save-row"><button class="mini" id="save-no">Not now</button><button class="primary" id="save-yes">Save password</button></div>',
      '</div>'
    ].join('');

    try {
      var sheet = new CSSStyleSheet();
      sheet.replaceSync(css);
      shadow.adoptedStyleSheets = [sheet];
      shadow.innerHTML = markup;
    } catch (e) {
      shadow.innerHTML = '<style>' + css + '</style>' + markup;
    }

    document.documentElement.appendChild(host);

    ui = {
      host: host,
      shadow: shadow,
      bar: shadow.getElementById('bar'),
      bubble: shadow.getElementById('bubble'),
      addr: shadow.getElementById('addr'),
      addrForm: shadow.getElementById('addr-form'),
      lock: shadow.getElementById('lock'),
      badge: shadow.getElementById('badge'),
      tabcount: shadow.getElementById('tabcount'),
      sheet: shadow.getElementById('sheet'),
      ptitle: shadow.getElementById('panel-title'),
      pbody: shadow.getElementById('panel-body'),
      toast: shadow.getElementById('toast'),
      save: shadow.getElementById('save'),
      saveOrigin: shadow.querySelector('.save-origin'),
      saveUser: shadow.querySelector('.save-user')
    };

    applyTheme();
    ui.addr.value = LOCAL ? 'infinity://home' : location.href;
    ui.lock.textContent = location.protocol === 'https:' ? '🔒' : (LOCAL ? '∞' : '⚠');
    updateTabCount();

    ui.addr.addEventListener('focus', function () { ui.addr.select(); });
    ui.addrForm.addEventListener('submit', function (event) {
      event.preventDefault();
      go(ui.addr.value);
    });
    shadow.getElementById('addr-clear').addEventListener('click', function () {
      ui.addr.value = '';
      ui.addr.focus();
    });
    shadow.getElementById('logo').addEventListener('click', goHome);
    shadow.getElementById('menu-btn').addEventListener('click', function () { openPanel('settings'); });
    shadow.getElementById('shield').addEventListener('click', toggleAdblock);
    shadow.getElementById('panel-close').addEventListener('click', closePanel);
    shadow.getElementById('scrim').addEventListener('click', closePanel);
    ui.bubble.addEventListener('click', function () {
      ui.bar.classList.remove('hidden');
      ui.bubble.classList.remove('show');
    });

    shadow.querySelectorAll('[data-act]').forEach(function (button) {
      button.addEventListener('click', function () {
        var act = button.getAttribute('data-act');
        if (act === 'back') history.back();
        else if (act === 'forward') history.forward();
        else if (act === 'reload') location.reload();
        else if (act === 'downloads') openPanel('downloads');
      });
    });

    shadow.getElementById('chips').addEventListener('click', function (event) {
      var node = event.target.closest ? event.target.closest('button') : null;
      if (!node) return;
      var panel = node.getAttribute('data-panel');
      var nav = node.getAttribute('data-nav');
      var engine = node.getAttribute('data-engine');
      if (panel) openPanel(panel);
      else if (nav === 'home') goHome();
      else if (engine) {
        state.settings.engine = engine;
        saveSettings();
        updateTabCount();
        if (LOCAL) renderHome();
        toast('Search set to ' + engineFor(engine).name);
      }
    });

    shadow.getElementById('save-yes').addEventListener('click', saveCurrentLogin);
    shadow.getElementById('save-no').addEventListener('click', function () { ui.save.hidden = true; });

    var lastY = 0;
    window.addEventListener('scroll', function () {
      var y = window.scrollY || document.documentElement.scrollTop || 0;
      if (!ui.bar) return;
      if (y > 90 && y > lastY) {
        ui.bar.classList.add('hidden');
        ui.bubble.classList.add('show');
      } else if (y < lastY || y < 40) {
        ui.bar.classList.remove('hidden');
        ui.bubble.classList.remove('show');
      }
      lastY = y;
    }, { passive: true });

    document.addEventListener('keydown', function (event) {
      if (event.key === 'Escape') closePanel();
    });
    document.addEventListener('submit', function (event) { maybeCaptureLogin(event); }, true);
    document.addEventListener('click', function (event) { handleLinkClick(event); }, true);
  }

  // ---------- Panels ----------

  var TITLES = {
    tabs: 'Tabs',
    bookmarks: 'Bookmarks',
    history: 'History',
    downloads: 'Downloads',
    passwords: 'Password vault',
    settings: 'Settings'
  };

  function openPanel(name) {
    if (!ui.sheet) return;
    var render = ({
      tabs: panelTabs,
      bookmarks: panelBookmarks,
      history: panelHistory,
      downloads: panelDownloads,
      passwords: panelPasswords,
      settings: panelSettings
    })[name];
    if (!render) return;
    ui.ptitle.textContent = TITLES[name] || name;
    ui.pbody.innerHTML = '<div class="empty">Loading…</div>';
    ui.sheet.hidden = false;
    render();
  }
  function closePanel() {
    if (!ui.sheet) return;
    ui.sheet.hidden = true;
    if (downloadTimer) { clearInterval(downloadTimer); downloadTimer = null; }
  }

  function itemRow(title, url, id, kind) {
    return '<div class="item"><div class="grow"><div class="t">' + esc(title) + '</div><div class="u">' + esc(url) + '</div></div>' +
      '<div class="actions"><button class="mini" data-open="' + esc(url) + '">Open</button>' +
      (id ? '<button class="mini" data-del="' + esc(id) + '" data-kind="' + kind + '">✕</button>' : '') + '</div></div>';
  }

  function bindPanelClicks() {
    ui.pbody.onclick = function (event) {
      var node = event.target.closest ? event.target.closest('button') : null;
      if (!node) return;
      var open = node.getAttribute('data-open');
      var del = node.getAttribute('data-del');
      var tab = node.getAttribute('data-tab');
      var tabclose = node.getAttribute('data-tabclose');
      var dl = node.getAttribute('data-dl');
      if (open) { navigate(open); closePanel(); return; }
      if (del) {
        var kind = node.getAttribute('data-kind');
        var cmd = kind === 'history' ? 'history_remove' : 'bookmark_remove';
        call(cmd, { id: del }).then(function () {
          if (kind === 'history') panelHistory(); else panelBookmarks();
        }).catch(function (e) { toast(String(e)); });
        return;
      }
      if (tab) { switchTab(tab); return; }
      if (tabclose) { closeTab(tabclose); return; }
      if (dl) { downloadAction(dl, Number(node.getAttribute('data-id'))); }
    };
  }

  function panelTabs() {
    bindPanelClicks();
    var html = '<div class="field"><button class="primary" id="t-new">New tab</button></div>';
    html += state.tabs.map(function (tab) {
      var active = tab.id === state.active;
      return '<div class="item"><div class="grow"><div class="t">' + esc(tab.title || 'Tab') + '</div><div class="u">' + esc(tab.url) + '</div></div>' +
        '<div class="actions"><button class="mini" data-tab="' + esc(tab.id) + '">' + (active ? 'Active' : 'Switch') + '</button>' +
        '<button class="mini" data-tabclose="' + esc(tab.id) + '">✕</button></div></div>';
    }).join('');
    ui.pbody.innerHTML = html;
    var add = ui.pbody.querySelector('#t-new');
    if (add) add.onclick = function () { newTab(state.settings.homeUrl); };
  }

  async function panelBookmarks() {
    bindPanelClicks();
    var list = [];
    try { list = await call('bookmarks_list'); } catch (e) {}
    list = Array.isArray(list) ? list : [];
    var current = LOCAL ? '' : location.href;
    ui.pbody.innerHTML =
      '<div class="field"><input id="bm-title" placeholder="Title" value="' + esc(LOCAL ? '' : currentTitle) + '">' +
      '<input id="bm-url" placeholder="https://" value="' + esc(current) + '">' +
      '<button class="primary" id="bm-add">Add</button></div>' +
      '<div id="bm-list">' + (list.length ? list.map(function (b) { return itemRow(b.title, b.url, b.id, 'bookmark'); }).join('') : '<div class="empty">No bookmarks yet.</div>') + '</div>';
    var add = ui.pbody.querySelector('#bm-add');
    if (add) add.onclick = function () {
      var title = ui.pbody.querySelector('#bm-title').value;
      var url = ui.pbody.querySelector('#bm-url').value.trim();
      if (!url) { toast('Enter a URL'); return; }
      call('bookmark_add', { title: title, url: url }).then(function () { panelBookmarks(); toast('Bookmark saved'); }).catch(function (e) { toast(String(e)); });
    };
  }

  async function panelHistory() {
    bindPanelClicks();
    var list = [];
    try { list = await call('history_list'); } catch (e) {}
    list = Array.isArray(list) ? list : [];
    ui.pbody.innerHTML =
      '<div class="field"><input id="h-search" placeholder="Search history">' +
      '<button class="mini" id="h-clear">Clear all</button></div>' +
      '<div id="h-list">' + (list.length ? list.map(function (h) { return itemRow(h.title, h.url, h.id, 'history'); }).join('') : '<div class="empty">No history yet.</div>') + '</div>';
    var search = ui.pbody.querySelector('#h-search');
    if (search) search.oninput = function () {
      var q = search.value.toLowerCase();
      var filtered = list.filter(function (h) { return (h.title + ' ' + h.url).toLowerCase().indexOf(q) >= 0; });
      ui.pbody.querySelector('#h-list').innerHTML = filtered.length ? filtered.map(function (h) { return itemRow(h.title, h.url, h.id, 'history'); }).join('') : '<div class="empty">No matches.</div>';
    };
    var clear = ui.pbody.querySelector('#h-clear');
    if (clear) clear.onclick = function () {
      call('history_clear').then(function () { panelHistory(); toast('History cleared'); }).catch(function (e) { toast(String(e)); });
    };
  }

  async function panelDownloads() {
    bindPanelClicks();
    ui.pbody.innerHTML = '<div class="field"><input id="dl-url" placeholder="Paste a file URL"><button class="primary" id="dl-add">Download</button></div><div id="dl-list" class="empty">Loading…</div>';
    var add = ui.pbody.querySelector('#dl-add');
    if (add) add.onclick = function () {
      var url = ui.pbody.querySelector('#dl-url').value.trim();
      if (!url) { toast('Enter a URL'); return; }
      call('download_start', { url: url, name: fileNameFrom(url), dir: null }).then(function (id) {
        if (Number(id) < 0) toast('Could not start'); else toast('Download started');
        refreshDownloads();
      }).catch(function (e) { toast(String(e)); });
    };
    refreshDownloads();
    if (downloadTimer) clearInterval(downloadTimer);
    downloadTimer = setInterval(refreshDownloads, 1000);
  }

  async function refreshDownloads() {
    var list = [];
    try { list = await call('downloads_list'); } catch (e) {}
    var box = ui.pbody.querySelector('#dl-list');
    if (!box) return;
    list = Array.isArray(list) ? list : [];
    if (!list.length) { box.className = 'empty'; box.innerHTML = 'No downloads yet.'; return; }
    box.className = '';
    box.innerHTML = list.map(function (d) {
      var pct = d.total_bytes > 0 ? Math.min(100, Math.round(d.downloaded_bytes * 100 / d.total_bytes)) : 0;
      var actions = '';
      if (d.status === 'running') actions += '<button class="mini" data-dl="pause" data-id="' + d.id + '">Pause</button>';
      if (d.status === 'paused' || d.status === 'failed') actions += '<button class="mini" data-dl="resume" data-id="' + d.id + '">Resume</button>';
      if (d.status !== 'completed') actions += '<button class="mini" data-dl="cancel" data-id="' + d.id + '">Cancel</button>';
      actions += '<button class="mini" data-dl="remove" data-id="' + d.id + '">✕</button>';
      var bar = d.status === 'running' ? '<div class="bar-track"><div class="bar-fill" style="width:' + pct + '%"></div></div>' : '';
      return '<div class="item"><div class="grow"><div class="t">' + esc(d.file_name) + '</div>' +
        '<div class="u">' + esc(d.status) + ' · ' + fmtBytes(d.downloaded_bytes) + (d.total_bytes ? ' / ' + fmtBytes(d.total_bytes) : '') + '</div>' +
        bar + '<div class="u">' + esc(d.dest_path) + '</div></div><div class="actions">' + actions + '</div></div>';
    }).join('');
  }

  function downloadAction(action, id) {
    var cmd = { pause: 'download_pause', resume: 'download_resume', cancel: 'download_cancel', remove: 'download_remove' }[action];
    if (!cmd) return;
    var args = action === 'remove' ? { id: id, deletefile: false } : { id: id };
    call(cmd, args).then(refreshDownloads).catch(function (e) { toast(String(e)); });
  }

  async function panelPasswords() {
    if (!LOCAL) {
      ui.pbody.innerHTML = '<div class="empty">Open the home page to manage the password vault.</div>';
      return;
    }
    var status = { configured: false, unlocked: false };
    try { status = await call('vault_status'); } catch (e) {}
    if (!status || !status.configured) {
      ui.pbody.innerHTML = '<p class="muted">Create a master password. Saved logins are encrypted with AES-256-GCM and stay on this device.</p>' +
        '<div class="field"><input id="v-pass" type="password" placeholder="Master password (6+ characters)"></div>' +
        '<div class="field"><input id="v-pass2" type="password" placeholder="Repeat master password"><button class="primary" id="v-create">Create vault</button></div>';
      var create = ui.pbody.querySelector('#v-create');
      if (create) create.onclick = function () {
        var a = ui.pbody.querySelector('#v-pass').value;
        var b = ui.pbody.querySelector('#v-pass2').value;
        if (a.length < 6) { toast('Use at least 6 characters'); return; }
        if (a !== b) { toast('Passwords do not match'); return; }
        call('vault_setup', { master: a }).then(function () { toast('Vault created'); panelPasswords(); }).catch(function (e) { toast(String(e)); });
      };
      return;
    }
    if (!status.unlocked) {
      ui.pbody.innerHTML = '<p class="muted">Enter your master password to unlock the vault.</p>' +
        '<div class="field"><input id="v-pass" type="password" placeholder="Master password"><button class="primary" id="v-unlock">Unlock</button></div>';
      var unlock = ui.pbody.querySelector('#v-unlock');
      if (unlock) unlock.onclick = function () {
        call('vault_unlock', { master: ui.pbody.querySelector('#v-pass').value }).then(function () { toast('Vault unlocked'); panelPasswords(); }).catch(function (e) { toast(String(e)); });
      };
      return;
    }
    var list = [];
    try { list = await call('password_list'); } catch (e) {}
    list = Array.isArray(list) ? list : [];
    var rows = list.length ? list.map(function (p) {
      return '<div class="item"><div class="grow"><div class="t">' + esc(p.origin) + '</div><div class="u">' + esc(p.username || 'no username') + '</div></div>' +
        '<div class="actions"><button class="mini" data-pwshow="' + esc(p.id) + '">Reveal</button>' +
        '<button class="mini" data-pwdel="' + esc(p.id) + '">✕</button></div></div>';
    }).join('') : '<div class="empty">No saved logins yet.</div>';
    ui.pbody.innerHTML =
      '<div class="field"><input id="p-origin" placeholder="site (example.com)"><input id="p-user" placeholder="username">' +
      '<input id="p-pass" type="password" placeholder="password"><button class="primary" id="p-add">Save</button></div>' +
      '<div class="field"><button class="mini" id="v-lock">Lock vault</button></div><div>' + rows + '</div>';
    ui.pbody.querySelector('#p-add').onclick = function () {
      var origin = ui.pbody.querySelector('#p-origin').value.trim();
      var user = ui.pbody.querySelector('#p-user').value.trim();
      var pass = ui.pbody.querySelector('#p-pass').value;
      if (!origin || !pass) { toast('Site and password are required'); return; }
      call('password_add', { origin: origin, username: user, password: pass }).then(function () { toast('Password saved'); panelPasswords(); }).catch(function (e) { toast(String(e)); });
    };
    ui.pbody.querySelector('#v-lock').onclick = function () {
      call('vault_lock').then(function () { toast('Vault locked'); panelPasswords(); }).catch(function (e) { toast(String(e)); });
    };
    ui.pbody.onclick = function (event) {
      var node = event.target.closest ? event.target.closest('button') : null;
      if (!node) return;
      var show = node.getAttribute('data-pwshow');
      var del = node.getAttribute('data-pwdel');
      if (show) {
        call('password_get', { id: show }).then(function (pass) {
          toast('Password: ' + pass);
          if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(pass).catch(function () {});
        }).catch(function (e) { toast(String(e)); });
      } else if (del) {
        call('password_remove', { id: del }).then(panelPasswords).catch(function (e) { toast(String(e)); });
      }
    };
  }

  async function panelSettings() {
    var s = state.settings;
    var info = { version: version };
    try { info = await call('app_info'); } catch (e) {}
    ui.pbody.innerHTML =
      '<div class="toggle"><span>Theme</span><select id="s-theme">' +
      ['dark', 'light', 'system'].map(function (t) { return '<option value="' + t + '"' + (s.theme === t ? ' selected' : '') + '>' + t + '</option>'; }).join('') +
      '</select></div>' +
      '<div class="toggle"><span>Accent colour</span><input id="s-accent" type="color" value="' + esc(s.accent) + '"></div>' +
      '<div class="toggle"><span>Search engine</span><select id="s-engine">' +
      ENGINES.map(function (e) { return '<option value="' + e.id + '"' + (s.engine === e.id ? ' selected' : '') + '>' + e.name + '</option>'; }).join('') +
      '</select></div>' +
      '<div class="toggle"><span>Ad blocking</span><div class="switch' + (s.adblock ? ' on' : '') + '" id="s-adblock"></div></div>' +
      '<div class="toggle"><span>Block pop-ups</span><div class="switch' + (s.popupBlock ? ' on' : '') + '" id="s-popup"></div></div>' +
      '<div class="toggle"><span>Reload filter lists</span><button class="mini" id="s-reload">Reload</button></div>' +
      '<div class="toggle"><span>Clear history</span><button class="mini" id="s-clear">Clear</button></div>' +
      '<p class="muted" style="margin-top:16px">' + esc(info.name || 'Infinity Browser') + ' ' + esc(info.version || version) + ' · Rust + system webview</p>';
    ui.pbody.querySelector('#s-theme').onchange = function (event) {
      state.settings.theme = event.target.value; saveSettings(); applyTheme(); if (LOCAL) renderHome();
    };
    ui.pbody.querySelector('#s-accent').oninput = function (event) {
      state.settings.accent = event.target.value; saveSettings(); applyTheme();
    };
    ui.pbody.querySelector('#s-engine').onchange = function (event) {
      state.settings.engine = event.target.value; saveSettings(); updateTabCount(); if (LOCAL) renderHome();
    };
    ui.pbody.querySelector('#s-adblock').onclick = function (event) {
      state.settings.adblock = !state.settings.adblock;
      event.currentTarget.classList.toggle('on', state.settings.adblock);
      saveSettings();
      call('adblock_set_enabled', { enabled: state.settings.adblock }).catch(function () {});
      toast('Ad blocking ' + (state.settings.adblock ? 'on' : 'off'));
    };
    ui.pbody.querySelector('#s-popup').onclick = function (event) {
      state.settings.popupBlock = !state.settings.popupBlock;
      event.currentTarget.classList.toggle('on', state.settings.popupBlock);
      saveSettings();
      toast('Pop-up blocking ' + (state.settings.popupBlock ? 'on' : 'off'));
    };
    ui.pbody.querySelector('#s-reload').onclick = function () {
      call('adblock_reload').then(function () { toast('Filters reloaded'); }).catch(function (e) { toast(String(e)); });
    };
    ui.pbody.querySelector('#s-clear').onclick = function () {
      call('history_clear').then(function () { toast('History cleared'); }).catch(function (e) { toast(String(e)); });
    };
  }

  // ---------- Tabs ----------

  function newTab(url) {
    var tab = { id: 'tab-' + Date.now() + '-' + Math.floor(Math.random() * 1000), title: 'New Tab', url: url || state.settings.homeUrl };
    state.tabs.push(tab);
    state.active = tab.id;
    updateTabCount();
    closePanel();
    saveTabs().then(function () {
      if (location.href !== tab.url) location.href = tab.url;
      else if (LOCAL) renderHome();
    });
  }
  function switchTab(id) {
    var tab = null;
    for (var i = 0; i < state.tabs.length; i++) if (state.tabs[i].id === id) tab = state.tabs[i];
    if (!tab) return;
    state.active = id;
    updateTabCount();
    closePanel();
    saveTabs().then(function () {
      if (tab.url && tab.url !== location.href) location.href = tab.url;
    });
  }
  function closeTab(id) {
    var index = -1;
    for (var i = 0; i < state.tabs.length; i++) if (state.tabs[i].id === id) index = i;
    if (index < 0) return;
    state.tabs.splice(index, 1);
    if (!state.tabs.length) state.tabs.push({ id: 'tab-' + Date.now(), title: 'New Tab', url: state.settings.homeUrl });
    if (state.active === id) {
      var next = state.tabs[Math.min(index, state.tabs.length - 1)];
      state.active = next.id;
      updateTabCount();
      saveTabs().then(function () { location.href = next.url; });
    } else {
      updateTabCount();
      saveTabs().then(function () { if (!ui.sheet.hidden) panelTabs(); });
    }
  }

  // ---------- Page helpers ----------

  function toggleAdblock() {
    state.settings.adblock = !state.settings.adblock;
    saveSettings();
    call('adblock_set_enabled', { enabled: state.settings.adblock }).catch(function () {});
    toast('Ad blocking ' + (state.settings.adblock ? 'on' : 'off'));
  }

  function applyAdblock() {
    call('adblock_stats').then(function (stats) {
      if (!stats || !ui.badge) return;
      ui.badge.textContent = stats.blocked > 999 ? '999+' : String(stats.blocked || 0);
      ui.badge.style.opacity = stats.enabled ? '1' : '.35';
    }).catch(function () {});
    if (!state.settings.adblock) return;
    call('adblock_css', { url: location.href }).then(function (css) {
      if (!css) return;
      var style = document.getElementById('__infinity_adblock');
      if (!style) {
        style = document.createElement('style');
        style.id = '__infinity_adblock';
        (document.head || document.documentElement).appendChild(style);
      }
      style.textContent = css;
    }).catch(function () {});
    try {
      var selector = 'ins.adsbygoogle,iframe[src*="doubleclick.net"],iframe[src*="googlesyndication.com"],[id^="google_ads_iframe"],[id^="div-gpt-ad"]';
      var kill = function () {
        var nodes = document.querySelectorAll(selector);
        for (var i = 0; i < nodes.length; i++) nodes[i].style.setProperty('display', 'none', 'important');
      };
      kill();
      setTimeout(kill, 1200);
    } catch (e) {}
  }

  function recordHistory() {
    if (LOCAL || !/^https?:/.test(location.href)) return;
    call('history_add', { title: currentTitle || hostOf(location.href), url: location.href }).catch(function () {});
  }

  function handleLinkClick(event) {
    var node = event.target && event.target.closest ? event.target.closest('a') : null;
    if (!node || !node.href) return;
    var href = node.href;
    if (/^(javascript|mailto|tel):/i.test(href)) return;
    if (node.hasAttribute('download') || isDownloadUrl(href)) {
      event.preventDefault();
      event.stopPropagation();
      var name = node.getAttribute('download') || fileNameFrom(href);
      call('download_start', { url: href, name: name, dir: null }).then(function (id) {
        toast(Number(id) < 0 ? 'Could not start download' : 'Download started: ' + name);
      }).catch(function () {});
      return;
    }
  }

  var pendingLogin = null;
  function maybeCaptureLogin(event) {
    var form = event.target;
    if (!form || !form.querySelector) return;
    var passInput = form.querySelector('input[type="password"]');
    if (!passInput || !passInput.value) return;
    var userInput = form.querySelector('input[type="email"],input[name*="user"],input[name*="email"],input[type="text"]');
    pendingLogin = {
      origin: location.origin,
      username: userInput ? userInput.value : '',
      password: passInput.value
    };
    setTimeout(function () {
      if (!pendingLogin) return;
      call('vault_status').then(function (status) {
        if (!status || !status.unlocked) {
          toast('Unlock the vault in Passwords to save this login.');
          return;
        }
        if (ui.save && ui.saveOrigin && ui.saveUser) {
          ui.saveOrigin.textContent = pendingLogin.origin;
          ui.saveUser.textContent = pendingLogin.username || 'no username';
          ui.save.hidden = false;
        }
      }).catch(function () {});
    }, 600);
  }
  function saveCurrentLogin() {
    if (!pendingLogin) return;
    var login = pendingLogin;
    pendingLogin = null;
    if (ui.save) ui.save.hidden = true;
    call('password_add', { origin: login.origin, username: login.username, password: login.password })
      .then(function () { toast('Login saved to the vault'); })
      .catch(function (e) { toast(String(e)); });
  }

  // ---------- Home ----------

  function renderHome() {
    var root = document.getElementById('home');
    if (!root) return;
    var engine = engineFor(state.settings.engine);
    var links = DEFAULT_LINKS;
    call('bookmarks_list').then(function (list) {
      if (Array.isArray(list) && list.length) links = list.slice(0, 8);
      drawHome(root, engine, links);
    }).catch(function () { drawHome(root, engine, links); });
  }

  function drawHome(root, engine, links) {
    root.innerHTML =
      '<div class="home"><div class="hero">' +
      '<div class="mark">∞</div>' +
      '<h1>Infinity</h1>' +
      '<p class="tag">Fast · Private · Ad-free</p>' +
      '<form class="search" id="home-search"><span class="engine">' + esc(engine.name) + '</span>' +
      '<input id="home-q" placeholder="Search ' + esc(engine.name) + ' or type a URL" autocomplete="off" spellcheck="false">' +
      '<button type="submit" title="Go">→</button></form>' +
      '<div class="engines">' + ENGINES.map(function (e) {
        return '<button data-he="' + e.id + '" class="' + (e.id === engine.id ? 'active' : '') + '">' + e.name + '</button>';
      }).join('') + '</div>' +
      '</div>' +
      '<div class="quick">' + links.map(function (link) {
        var host = hostOf(link.url);
        return '<a href="' + esc(link.url) + '"><img src="https://icons.duckduckgo.com/ip3/' + esc(host) + '.ico" alt="" onerror="this.style.visibility=\'hidden\'"><span>' + esc(link.title || host) + '</span></a>';
      }).join('') + '</div>' +
      '<div class="foot">Infinity Browser · ' + esc(engine.name) + ' · Ad blocking on</div>' +
      '</div>';

    var form = root.querySelector('#home-search');
    if (form) form.addEventListener('submit', function (event) {
      event.preventDefault();
      go(root.querySelector('#home-q').value);
    });
    var q = root.querySelector('#home-q');
    if (q) q.focus();
    root.querySelectorAll('[data-he]').forEach(function (button) {
      button.addEventListener('click', function () {
        state.settings.engine = button.getAttribute('data-he');
        saveSettings();
        updateTabCount();
        renderHome();
      });
    });
  }

  // ---------- Boot ----------

  async function boot() {
    try {
      var uiSettings = await call('settings_get', { key: 'ui' });
      if (uiSettings && typeof uiSettings === 'object') state.settings = Object.assign({}, DEFAULTS, uiSettings);
    } catch (e) {}
    try {
      var tabs = await call('settings_get', { key: 'tabs' });
      if (Array.isArray(tabs) && tabs.length) state.tabs = tabs.filter(function (t) { return t && t.id && t.url; });
    } catch (e) {}
    try {
      var active = await call('settings_get', { key: 'activeTab' });
      if (typeof active === 'string') state.active = active;
    } catch (e) {}

    if (!state.settings.homeUrl) {
      state.settings.homeUrl = LOCAL ? location.origin + '/' : 'http://tauri.localhost/';
      saveSettings();
    }
    if (!state.tabs.length) {
      state.tabs = [{ id: 'tab-' + Date.now(), title: 'New Tab', url: state.settings.homeUrl }];
    }
    var hasActive = false;
    for (var i = 0; i < state.tabs.length; i++) if (state.tabs[i].id === state.active) hasActive = true;
    if (!hasActive) state.active = state.tabs[0].id;

    var current = null;
    for (var j = 0; j < state.tabs.length; j++) if (state.tabs[j].id === state.active) current = state.tabs[j];
    if (current) {
      current.url = location.href;
      current.title = LOCAL ? 'New Tab' : (currentTitle || hostOf(location.href));
      saveTabs();
    }

    renderChrome();
    if (LOCAL) renderHome();
    applyAdblock();
    recordHistory();
    updateTabCount();
  }

  boot();
})();
