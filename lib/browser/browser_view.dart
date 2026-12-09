import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/browser_tab.dart';
import '../state/browser_store.dart';
import '../theme/app_theme.dart';
import 'start_page.dart';

/// One tab: address bar, native WebView, adblock interception and cosmetics.
class BrowserView extends StatefulWidget {
  const BrowserView({super.key, required this.tab, required this.store});

  final BrowserTab tab;
  final BrowserStore store;

  @override
  State<BrowserView> createState() => _BrowserViewState();
}

class _BrowserViewState extends State<BrowserView> {
  late final TextEditingController _addressController;
  final FocusNode _addressFocus = FocusNode();

  BrowserStore get _store => widget.store;
  BrowserTab get _tab => widget.tab;

  @override
  void initState() {
    super.initState();
    _addressController = TextEditingController(text: _tab.url);
    _addressFocus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _addressController.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  void _syncAddress() {
    if (_addressFocus.hasFocus) return;
    final text = _tab.isBlank ? '' : _tab.url;
    if (_addressController.text != text) {
      _addressController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  Future<void> _submitAddress(String value) async {
    final url = value.trim();
    if (url.isEmpty) return;
    _addressFocus.unfocus();
    await _store.navigateTab(_tab, url);
  }

  Future<void> _injectCosmetics(
    InAppWebViewController controller,
    String url,
  ) async {
    final css = _store.native.cosmeticCss(url);
    if (css.isEmpty || !mounted) return;
    final script = '''
(function () {
  try {
    var id = 'infinity-adblock-styles';
    var style = document.getElementById(id);
    if (!style) {
      style = document.createElement('style');
      style.id = id;
      (document.head || document.documentElement).appendChild(style);
    }
    style.textContent = ${jsonEncode(css)};
    document.querySelectorAll('ins.adsbygoogle').forEach(function (el) {
      el.style.setProperty('display', 'none', 'important');
    });
  } catch (e) {}
})();
''';
    try {
      await controller.evaluateJavascript(source: script);
    } catch (_) {
      // Pages with strict CSP can reject injection; ignore.
    }
  }

  String _resourceType(String url) {
    final path = url.split('?').first.toLowerCase();
    if (path.endsWith('.js') || path.endsWith('.mjs')) return 'script';
    if (path.endsWith('.css')) return 'stylesheet';
    if (RegExp(r'\.(png|jpe?g|gif|webp|svg|avif|ico)$').hasMatch(path)) {
      return 'image';
    }
    if (RegExp(r'\.(woff2?|ttf|otf|eot)$').hasMatch(path)) return 'font';
    if (RegExp(r'\.(mp4|webm|mp3|m4a|ogg|m3u8)$').hasMatch(path)) {
      return 'media';
    }
    return 'xmlhttprequest';
  }

  Future<void> _handleDownload(DownloadStartRequest request) async {
    final url = request.url.toString();
    final name = (request.suggestedFilename?.isNotEmpty ?? false)
        ? request.suggestedFilename!
        : url.split('/').last.split('?').first;
    final item = await _store.startDownload(url, name);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          item == null
              ? 'Could not start the download.'
              : 'Downloading ${item.fileName}',
        ),
        action: SnackBarAction(
          label: 'VIEW',
          textColor: AppColors.mint,
          onPressed: () => _store.setSection(AppSection.downloads),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _syncAddress();
    final tab = _tab;

    return Column(
      children: [
        _AddressBar(
          tab: tab,
          store: _store,
          controller: _addressController,
          focusNode: _addressFocus,
          onSubmitted: _submitAddress,
        ),
        SizedBox(
          height: 2,
          child: tab.isLoading
              ? Stack(
                  children: [
                    Container(color: Colors.white.withValues(alpha: 0.05)),
                    FractionallySizedBox(
                      widthFactor: tab.progress <= 0 ? 0.06 : tab.progress,
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [AppColors.violetSoft, AppColors.mint],
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
        Expanded(
          child: Stack(
            children: [
              InAppWebView(
                key: ValueKey('webview-${tab.id}'),
                initialUrlRequest: URLRequest(url: WebUri('about:blank')),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  useShouldInterceptRequest: true,
                  useOnDownloadStart: true,
                  mediaPlaybackRequiresUserGesture: false,
                  allowsInlineMediaPlayback: true,
                  supportZoom: true,
                  transparentBackground: false,
                  isInspectable: true,
                ),
                onWebViewCreated: (controller) {
                  tab.controller = controller;
                  if (tab.url.isNotEmpty) {
                    controller.loadUrl(
                      urlRequest: URLRequest(url: WebUri(tab.url)),
                    );
                  }
                },
                shouldInterceptRequest: (controller, request) async {
                  if (!_store.adblockEnabled || !_store.native.isAvailable) {
                    return null;
                  }
                  if (request.isForMainFrame == true) return null;
                  final url = request.url.toString();
                  if (!url.startsWith('http')) return null;
                  final blocked = _store.native.shouldBlock(
                    url: url,
                    sourceUrl: tab.url,
                    resourceType: _resourceType(url),
                  );
                  if (!blocked) return null;
                  return WebResourceResponse(
                    contentType: 'text/plain',
                    contentEncoding: 'utf-8',
                    data: Uint8List(0),
                    headers: const {'Content-Length': '0'},
                    statusCode: 200,
                  );
                },
                onLoadStart: (controller, url) {
                  final value = url?.toString() ?? '';
                  if (value.isNotEmpty && value != 'about:blank') {
                    tab.url = value;
                    tab.isLoading = true;
                    tab.progress = 0;
                  }
                  _store.touchTab(tab);
                  _syncAddress();
                },
                onLoadStop: (controller, url) async {
                  final value = url?.toString() ?? '';
                  if (value.isNotEmpty && value != 'about:blank') {
                    tab.url = value;
                    await _injectCosmetics(controller, value);
                  }
                  tab.isLoading = false;
                  tab.progress = 1;
                  tab.canGoBack = await controller.canGoBack();
                  tab.canGoForward = await controller.canGoForward();
                  _store.touchTab(tab);
                  _syncAddress();
                },
                onProgressChanged: (controller, progress) {
                  tab.progress = progress / 100;
                  if (mounted) setState(() {});
                },
                onTitleChanged: (controller, title) {
                  tab.title = (title == null || title.trim().isEmpty)
                      ? tab.title
                      : title.trim();
                  _store.touchTab(tab);
                },
                onUpdateVisitedHistory: (controller, url, isReload) {
                  if (url == null) return;
                  tab.url = url.toString();
                  _store.touchTab(tab);
                  _syncAddress();
                },
                onReceivedError: (controller, request, error) {
                  if (request.isForMainFrame != true) return;
                  tab.isLoading = false;
                  _store.touchTab(tab);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Page error: ${error.description}')),
                  );
                },
                onDownloadStartRequest: (controller, request) {
                  _handleDownload(request);
                },
              ),
              if (tab.isBlank)
                Positioned.fill(
                  child: StartPage(store: _store),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AddressBar extends StatelessWidget {
  const _AddressBar({
    required this.tab,
    required this.store,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
  });

  final BrowserTab tab;
  final BrowserStore store;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    final secure = tab.url.startsWith('https://');
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        child: Row(
          children: [
            _RoundButton(
              icon: tab.canGoBack
                  ? Icons.arrow_back_ios_new_rounded
                  : Icons.home_rounded,
              onTap: () =>
                  tab.canGoBack ? store.goBack(tab) : store.goHome(tab),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                height: 46,
                padding: const EdgeInsets.only(left: 12, right: 4),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: focusNode.hasFocus
                        ? AppColors.violet.withValues(alpha: 0.65)
                        : AppColors.border,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      secure ? Icons.lock_rounded : Icons.search_rounded,
                      size: 15,
                      color: secure ? AppColors.mint : AppColors.muted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        focusNode: focusNode,
                        textInputAction: TextInputAction.go,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.text,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Search or enter address',
                          hintStyle: TextStyle(
                            color: AppColors.muted,
                            fontSize: 14,
                          ),
                        ),
                        onTap: () {
                          controller.selection = TextSelection(
                            baseOffset: 0,
                            extentOffset: controller.text.length,
                          );
                        },
                        onSubmitted: onSubmitted,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      color: AppColors.muted,
                      icon: Icon(
                        tab.isLoading
                            ? Icons.close_rounded
                            : Icons.refresh_rounded,
                      ),
                      onPressed: () => tab.isLoading
                          ? store.stopLoading(tab)
                          : store.reload(tab),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            _RoundButton(
              icon: Icons.layers_rounded,
              badge: '${store.tabs.length}',
              onTap: () => store.setSection(AppSection.tabs),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap, this.badge});

  final IconData icon;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: AppColors.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: SizedBox(
              width: 42,
              height: 42,
              child: Icon(icon, size: 19, color: AppColors.text),
            ),
          ),
        ),
        if (badge != null)
          Positioned(
            top: -4,
            right: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: AppColors.violet,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                badge!,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
