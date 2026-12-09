import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// One browser tab: its page state plus the native web view controller.
class BrowserTab {
  BrowserTab({required this.id, this.url = '', this.title = 'New tab'});

  final String id;
  String url;
  String title;
  double progress = 0;
  bool isLoading = false;
  bool canGoBack = false;
  bool canGoForward = false;
  InAppWebViewController? controller;

  bool get isBlank => url.isEmpty;
  bool get hasStarted => url.isNotEmpty;

  String get host {
    if (url.isEmpty) return '';
    final uri = Uri.tryParse(url);
    return uri?.host.replaceFirst('www.', '') ?? url;
  }

  String get displayTitle {
    if (isBlank) return 'New tab';
    if (title.isNotEmpty && title != url) return title;
    return host.isEmpty ? title : host;
  }
}
