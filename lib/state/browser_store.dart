import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ffi/native_bridge.dart';
import '../models/browser_tab.dart';
import '../models/download_item.dart';
import '../services/notification_service.dart';

enum AppSection { browse, tabs, downloads, settings }

/// Single source of truth for tabs, downloads, protection state and settings.
class BrowserStore extends ChangeNotifier {
  BrowserStore({required this.native, required this.downloadsDir}) {
    _tabs.add(BrowserTab(id: _newId()));
  }

  final NativeBridge native;
  final String downloadsDir;

  static const searchEngines = ['Google', 'DuckDuckGo', 'Bing', 'Brave'];

  final List<BrowserTab> _tabs = [];
  int _activeIndex = 0;
  AppSection section = AppSection.browse;

  bool adblockEnabled = true;
  bool notificationsEnabled = true;
  String searchEngine = 'Google';
  List<DownloadItem> downloads = const [];
  int blockedCount = 0;
  bool coreOnline = false;

  Timer? _timer;
  bool _polling = false;
  final Map<int, String> _knownStatus = {};
  final Map<int, DateTime> _lastProgressPing = {};

  List<BrowserTab> get tabs => List.unmodifiable(_tabs);
  int get activeIndex => _activeIndex;
  BrowserTab get activeTab => _tabs[_activeIndex];

  List<DownloadItem> get activeDownloads =>
      downloads.where((d) => d.isPending).toList(growable: false);
  List<DownloadItem> get finishedDownloads =>
      downloads.where((d) => !d.isPending).toList(growable: false);

  String get downloadsLabel {
    final count = activeDownloads.length;
    return count == 0 ? 'No active downloads' : '$count active';
  }

  static String _newId() => DateTime.now().microsecondsSinceEpoch.toString();

  // ---- Lifecycle -----------------------------------------------------------

  Future<void> bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    adblockEnabled = prefs.getBool('adblock') ?? true;
    notificationsEnabled = prefs.getBool('notifications') ?? true;
    searchEngine = prefs.getString('searchEngine') ?? 'Google';

    coreOnline = native.isAvailable;
    if (coreOnline) {
      native.setAdblockEnabled(adblockEnabled);
    }

    if (notificationsEnabled) {
      await NotificationService.instance.requestPermissions();
    }

    await _poll();
    _timer = Timer.periodic(const Duration(milliseconds: 700), (_) => _poll());
    notifyListeners();
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final items = native.listDownloads();
      final count = native.blockedCount();
      var changed = false;

      if (!listEquals(items.map((e) => e.id).toList(),
          downloads.map((e) => e.id).toList())) {
        changed = true;
      }
      if (!_sameProgress(items)) changed = true;

      downloads = items;
      if (count != blockedCount) {
        blockedCount = count;
        changed = true;
      }

      for (final item in items) {
        final previous = _knownStatus[item.id];
        if (previous != null && previous != item.status) {
          if (item.isCompleted) {
            _lastProgressPing.remove(item.id);
            if (notificationsEnabled) {
              await NotificationService.instance.showCompleted(item);
            }
            changed = true;
          } else if (item.isFailed) {
            _lastProgressPing.remove(item.id);
            if (notificationsEnabled) {
              await NotificationService.instance.showFailed(item);
            }
            changed = true;
          }
        }
        _knownStatus[item.id] = item.status;

        if (item.isRunning && notificationsEnabled) {
          final last = _lastProgressPing[item.id];
          final now = DateTime.now();
          if (last == null ||
              now.difference(last) > const Duration(seconds: 2)) {
            _lastProgressPing[item.id] = now;
            await NotificationService.instance.showProgress(item);
          }
        }
      }

      if (changed) notifyListeners();
    } finally {
      _polling = false;
    }
  }

  bool _sameProgress(List<DownloadItem> items) {
    if (items.length != downloads.length) return false;
    for (var i = 0; i < items.length; i++) {
      if (items[i].downloadedBytes != downloads[i].downloadedBytes ||
          items[i].status != downloads[i].status ||
          items[i].totalBytes != downloads[i].totalBytes) {
        return false;
      }
    }
    return true;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // ---- Tabs ----------------------------------------------------------------

  void setSection(AppSection next) {
    if (section == next) return;
    section = next;
    notifyListeners();
  }

  BrowserTab addTab({String url = ''}) {
    final tab = BrowserTab(id: _newId(), url: url);
    _tabs.add(tab);
    _activeIndex = _tabs.length - 1;
    section = AppSection.browse;
    notifyListeners();
    return tab;
  }

  void closeTab(int index) {
    if (index < 0 || index >= _tabs.length) return;
    _tabs.removeAt(index);
    if (_tabs.isEmpty) {
      _tabs.add(BrowserTab(id: _newId()));
      _activeIndex = 0;
    } else if (_activeIndex >= _tabs.length) {
      _activeIndex = _tabs.length - 1;
    } else if (index < _activeIndex) {
      _activeIndex--;
    }
    notifyListeners();
  }

  void selectTab(int index) {
    if (index < 0 || index >= _tabs.length) return;
    _activeIndex = index;
    section = AppSection.browse;
    notifyListeners();
  }

  // ---- Navigation ----------------------------------------------------------

  String buildSearchUrl(String query) {
    final q = Uri.encodeComponent(query);
    switch (searchEngine) {
      case 'DuckDuckGo':
        return 'https://duckduckgo.com/?q=$q';
      case 'Bing':
        return 'https://www.bing.com/search?q=$q';
      case 'Brave':
        return 'https://search.brave.com/search?q=$q';
      default:
        return 'https://www.google.com/search?q=$q';
    }
  }

  String resolveInput(String raw) {
    final input = raw.trim();
    if (input.isEmpty) return '';
    if (input == 'about:blank') return input;
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(input)) return input;
    if (input.startsWith('localhost') || input.startsWith('127.0.0.1')) {
      return 'http://$input';
    }
    final looksLikeHost =
        RegExp(r'^[^\s/]+\.[a-zA-Z]{2,}(:\d+)?(/.*)?$').hasMatch(input);
    if (looksLikeHost) return 'https://$input';
    return buildSearchUrl(input);
  }

  Future<void> navigate(String raw) async {
    final url = resolveInput(raw);
    if (url.isEmpty) return;
    final tab = activeTab;
    _openInTab(tab, url);
  }

  /// Navigate a specific tab (used from the address bar).
  Future<void> navigateTab(BrowserTab tab, String raw) async {
    final url = resolveInput(raw);
    if (url.isEmpty) return;
    _openInTab(tab, url);
  }

  void _openInTab(BrowserTab tab, String url) {
    tab.url = url;
    tab.title = Uri.tryParse(url)?.host ?? url;
    tab.isLoading = true;
    tab.progress = 0;
    section = AppSection.browse;
    notifyListeners();
    tab.controller?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  void goBack(BrowserTab tab) => tab.controller?.goBack();
  void goForward(BrowserTab tab) => tab.controller?.goForward();
  void reload(BrowserTab tab) => tab.controller?.reload();

  void stopLoading(BrowserTab tab) => tab.controller?.stopLoading();

  Future<void> goHome(BrowserTab tab) async {
    tab.url = '';
    tab.title = 'New tab';
    tab.isLoading = false;
    tab.progress = 0;
    notifyListeners();
    await tab.controller?.loadUrl(
      urlRequest: URLRequest(url: WebUri('about:blank')),
    );
  }

  void touchTab(BrowserTab tab) => notifyListeners();

  // ---- Downloads -----------------------------------------------------------

  Future<DownloadItem?> startDownload(String url, String suggestedName) async {
    var name = suggestedName.trim();
    if (name.isEmpty) {
      final path = Uri.tryParse(url)?.pathSegments;
      name = (path != null && path.isNotEmpty && path.last.isNotEmpty)
          ? path.last
          : 'download';
    }
    final id =
        native.startDownload(url: url, fileName: name, destDir: downloadsDir);
    if (id < 0) return null;
    await _poll();
    notifyListeners();
    return native.getDownload(id);
  }

  Future<void> pauseDownload(int id) async {
    native.pauseDownload(id);
    await _poll();
    notifyListeners();
  }

  Future<void> resumeDownload(int id) async {
    native.resumeDownload(id);
    await _poll();
    notifyListeners();
  }

  Future<void> cancelDownload(int id) async {
    native.cancelDownload(id);
    await NotificationService.instance.cancelProgress(id);
    await _poll();
    notifyListeners();
  }

  Future<void> removeDownload(int id, {bool deleteFile = true}) async {
    native.deleteDownload(id, deleteFile: deleteFile);
    await NotificationService.instance.cancelProgress(id);
    await _poll();
    notifyListeners();
  }

  Future<void> clearFinished() async {
    for (final item in finishedDownloads) {
      native.deleteDownload(item.id, deleteFile: false);
    }
    await _poll();
    notifyListeners();
  }

  // ---- Settings ------------------------------------------------------------

  Future<void> setAdblockEnabled(bool value) async {
    adblockEnabled = value;
    native.setAdblockEnabled(value);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('adblock', value);
  }

  Future<void> setNotificationsEnabled(bool value) async {
    notificationsEnabled = value;
    notifyListeners();
    if (value) {
      await NotificationService.instance.requestPermissions();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notifications', value);
  }

  Future<void> setSearchEngine(String engine) async {
    if (!searchEngines.contains(engine)) return;
    searchEngine = engine;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('searchEngine', engine);
  }

  bool reloadFilters() {
    final ok = native.reloadFilters();
    notifyListeners();
    return ok;
  }
}
