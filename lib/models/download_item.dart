import 'dart:convert';

/// Mirrors the `DownloadRow` struct in rust_core/src/downloader.rs.
class DownloadItem {
  const DownloadItem({
    required this.id,
    required this.url,
    required this.fileName,
    required this.destPath,
    required this.status,
    required this.totalBytes,
    required this.downloadedBytes,
    this.mime,
    this.error,
    this.createdAt,
  });

  final int id;
  final String url;
  final String fileName;
  final String destPath;
  final String status;
  final int totalBytes;
  final int downloadedBytes;
  final String? mime;
  final String? error;
  final DateTime? createdAt;

  bool get isRunning => status == 'running';
  bool get isPaused => status == 'paused';
  bool get isCompleted => status == 'completed';
  bool get isFailed => status == 'failed';
  bool get isCancelled => status == 'cancelled';
  bool get isPending => isRunning || isPaused;

  double get progress {
    if (totalBytes <= 0) return 0;
    return (downloadedBytes / totalBytes).clamp(0.0, 1.0);
  }

  int get percent => (progress * 100).round();

  String get sizeLabel {
    if (totalBytes <= 0) return formatBytes(downloadedBytes);
    return '${formatBytes(downloadedBytes)} / ${formatBytes(totalBytes)}';
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final digits = value >= 100 || unit == 0 ? 0 : 1;
    return '${value.toStringAsFixed(digits)} ${units[unit]}';
  }

  factory DownloadItem.fromJson(Map<String, dynamic> json) {
    final created = json['created_at'] as int?;
    return DownloadItem(
      id: (json['id'] as num?)?.toInt() ?? -1,
      url: json['url'] as String? ?? '',
      fileName: json['file_name'] as String? ?? 'download',
      destPath: json['dest_path'] as String? ?? '',
      status: json['status'] as String? ?? 'failed',
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      downloadedBytes: (json['downloaded_bytes'] as num?)?.toInt() ?? 0,
      mime: json['mime'] as String?,
      error: json['error'] as String?,
      createdAt: created == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(created * 1000),
    );
  }

  static List<DownloadItem> listFromJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(DownloadItem.fromJson)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }
}
