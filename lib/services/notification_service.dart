import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/download_item.dart';

/// Local notifications for download progress and completion.
///
/// Works on Android (with a progress notification) and on iOS/macOS.
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _ready = false;

  /// Called when the user taps a download notification.
  void Function(int downloadId)? onDownloadTap;

  bool get isReady => _ready;

  Future<void> init() async {
    if (_ready) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const apple = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const settings = InitializationSettings(
      android: android,
      iOS: apple,
      macOS: apple,
    );

    try {
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload == null || !payload.startsWith('download:')) return;
          final id = int.tryParse(payload.substring('download:'.length));
          if (id != null) onDownloadTap?.call(id);
        },
      );
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  Future<void> requestPermissions() async {
    if (!_ready) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (_) {
      // Permission prompts are best effort.
    }
  }

  static int _notificationId(int downloadId) => 10000 + downloadId;

  AndroidNotificationDetails _androidDetails({
    required String channelId,
    required String channelName,
    String? channelDescription,
    bool ongoing = false,
    bool showProgress = false,
    int progress = 0,
  }) {
    return AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: ongoing ? Importance.low : Importance.defaultImportance,
      priority: ongoing ? Priority.low : Priority.high,
      onlyAlertOnce: ongoing,
      ongoing: ongoing,
      autoCancel: !ongoing,
      showProgress: showProgress,
      maxProgress: 100,
      progress: progress,
      indeterminate: false,
      icon: '@mipmap/ic_launcher',
    );
  }

  Future<void> showProgress(DownloadItem item) async {
    if (!_ready || !item.isRunning || item.totalBytes <= 0) return;
    try {
      await _plugin.show(
        _notificationId(item.id),
        item.fileName,
        '${item.percent}%  •  ${item.sizeLabel}',
        NotificationDetails(
          android: _androidDetails(
            channelId: 'download_progress',
            channelName: 'Download progress',
            channelDescription: 'Live progress for active downloads',
            ongoing: true,
            showProgress: true,
            progress: item.percent,
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: false,
            presentSound: false,
          ),
        ),
        payload: 'download:${item.id}',
      );
    } catch (_) {
      // Notifications must never interrupt a download.
    }
  }

  Future<void> showCompleted(DownloadItem item) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(_notificationId(item.id));
      await _plugin.show(
        _notificationId(item.id),
        'Download complete',
        '${item.fileName}  •  ${DownloadItem.formatBytes(item.downloadedBytes)}',
        NotificationDetails(
          android: _androidDetails(
            channelId: 'download_complete',
            channelName: 'Completed downloads',
            channelDescription: 'Files that finished downloading',
          ),
          iOS: const DarwinNotificationDetails(
              presentAlert: true, presentSound: true),
          macOS: const DarwinNotificationDetails(
              presentAlert: true, presentSound: true),
        ),
        payload: 'download:${item.id}',
      );
    } catch (_) {
      // Ignore.
    }
  }

  Future<void> showFailed(DownloadItem item) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(_notificationId(item.id));
      await _plugin.show(
        _notificationId(item.id),
        'Download failed',
        item.error ?? item.fileName,
        NotificationDetails(
          android: _androidDetails(
            channelId: 'download_alerts',
            channelName: 'Download alerts',
            channelDescription: 'Failed downloads',
          ),
          iOS: const DarwinNotificationDetails(presentAlert: true),
        ),
        payload: 'download:${item.id}',
      );
    } catch (_) {
      // Ignore.
    }
  }

  Future<void> cancelProgress(int downloadId) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(_notificationId(downloadId));
    } catch (_) {
      // Ignore.
    }
  }
}
