import 'package:flutter/material.dart';

import '../models/download_item.dart';
import '../state/browser_store.dart';
import '../theme/app_theme.dart';

/// Live download queue powered by the Rust download manager.
class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key, required this.store});

  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    final active = store.activeDownloads;
    final finished = store.finishedDownloads;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Downloads',
                        style: Theme.of(context).textTheme.displaySmall),
                    const SizedBox(height: 2),
                    Text(
                      store.downloadsLabel,
                      style:
                          const TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  ],
                ),
                const Spacer(),
                if (finished.isNotEmpty)
                  IconButton(
                    tooltip: 'Clear finished',
                    onPressed: () => store.clearFinished(),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.06),
                    ),
                    icon: const Icon(Icons.cleaning_services_rounded, size: 19),
                  ),
              ],
            ),
          ),
          Expanded(
            child: active.isEmpty && finished.isEmpty
                ? const _EmptyState()
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
                    children: [
                      if (active.isNotEmpty) ...[
                        const _SectionLabel('IN PROGRESS'),
                        const SizedBox(height: 10),
                        for (final item in active) ...[
                          _ActiveCard(item: item, store: store),
                          const SizedBox(height: 12),
                        ],
                        const SizedBox(height: 12),
                      ],
                      if (finished.isNotEmpty) ...[
                        const _SectionLabel('HISTORY'),
                        const SizedBox(height: 10),
                        for (final item in finished) ...[
                          _HistoryCard(item: item, store: store),
                          const SizedBox(height: 10),
                        ],
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.4,
        color: AppColors.muted,
      ),
    );
  }
}

class _ActiveCard extends StatelessWidget {
  const _ActiveCard({required this.item, required this.store});

  final DownloadItem item;
  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _FileBadge(name: item.fileName, color: AppColors.violet),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.isPaused
                          ? 'Paused • ${item.sizeLabel}'
                          : '${item.sizeLabel} • ${item.percent}%',
                      style:
                          const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                item.isPaused ? 'Paused' : '${item.percent}%',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: item.isPaused ? AppColors.amber : AppColors.mint,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _GradientBar(
            value: item.progress,
            colors: item.isPaused
                ? const [AppColors.amber, Color(0xFFFFE08A)]
                : const [AppColors.violetSoft, AppColors.mint],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (item.isPaused)
                _MiniAction(
                  icon: Icons.play_arrow_rounded,
                  label: 'Resume',
                  color: AppColors.mint,
                  onTap: () => store.resumeDownload(item.id),
                )
              else
                _MiniAction(
                  icon: Icons.pause_rounded,
                  label: 'Pause',
                  color: AppColors.amber,
                  onTap: () => store.pauseDownload(item.id),
                ),
              const SizedBox(width: 14),
              _MiniAction(
                icon: Icons.close_rounded,
                label: 'Cancel',
                color: AppColors.pink,
                onTap: () => _confirmCancel(context),
              ),
              const Spacer(),
              Text(
                item.destPath.split('/').length > 1
                    ? '.../${item.destPath.split('/').last}'
                    : item.fileName,
                style: const TextStyle(fontSize: 11, color: AppColors.muted),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmCancel(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surfaceHigh,
        title: const Text('Cancel download?'),
        content: Text('${item.fileName} will be removed from this device.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel download'),
          ),
        ],
      ),
    );
    if (confirmed == true) await store.cancelDownload(item.id);
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.item, required this.store});

  final DownloadItem item;
  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    final color = item.isCompleted
        ? AppColors.mint
        : item.isFailed
            ? AppColors.pink
            : AppColors.muted;
    final status = item.isCompleted
        ? 'Completed'
        : item.isFailed
            ? 'Failed'
            : item.isCancelled
                ? 'Cancelled'
                : item.status;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          _FileBadge(name: item.fileName, color: color, small: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  item.isCompleted
                      ? '${DownloadItem.formatBytes(item.downloadedBytes)} • $status'
                      : '$status • ${item.error ?? 'No data kept'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: color),
                ),
              ],
            ),
          ),
          if (item.isFailed || item.isPaused)
            IconButton(
              tooltip: 'Retry',
              visualDensity: VisualDensity.compact,
              onPressed: () => store.resumeDownload(item.id),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              color: AppColors.muted,
            ),
          IconButton(
            tooltip: 'Delete',
            visualDensity: VisualDensity.compact,
            onPressed: () => store.removeDownload(item.id),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            color: AppColors.muted,
          ),
        ],
      ),
    );
  }
}

class _FileBadge extends StatelessWidget {
  const _FileBadge(
      {required this.name, required this.color, this.small = false});

  final String name;
  final Color color;
  final bool small;

  IconData get _icon {
    final lower = name.toLowerCase();
    if (RegExp(r'\.(png|jpe?g|gif|webp|svg)$').hasMatch(lower)) {
      return Icons.image_rounded;
    }
    if (RegExp(r'\.(mp4|mkv|webm|mov|avi)$').hasMatch(lower)) {
      return Icons.movie_rounded;
    }
    if (RegExp(r'\.(mp3|wav|m4a|ogg|flac)$').hasMatch(lower)) {
      return Icons.audiotrack_rounded;
    }
    if (RegExp(r'\.(pdf)$').hasMatch(lower)) {
      return Icons.picture_as_pdf_rounded;
    }
    if (RegExp(r'\.(zip|rar|7z|tar|gz)$').hasMatch(lower)) {
      return Icons.folder_zip_rounded;
    }
    if (RegExp(r'\.(apk|exe|dmg)$').hasMatch(lower)) {
      return Icons.android_rounded;
    }
    return Icons.insert_drive_file_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final size = small ? 36.0 : 44.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(small ? 12 : 14),
      ),
      child: Icon(_icon, color: color, size: small ? 18 : 22),
    );
  }
}

class _GradientBar extends StatelessWidget {
  const _GradientBar({required this.value, required this.colors});

  final double value;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: SizedBox(
        height: 7,
        child: Stack(
          children: [
            Container(color: Colors.white.withValues(alpha: 0.07)),
            FractionallySizedBox(
              widthFactor: v == 0 ? 0.02 : v,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: colors),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [
                    AppColors.violet.withValues(alpha: 0.28),
                    AppColors.mint.withValues(alpha: 0.12),
                  ],
                ),
                border:
                    Border.all(color: AppColors.violet.withValues(alpha: 0.35)),
              ),
              child: const Icon(
                Icons.download_rounded,
                size: 40,
                color: AppColors.violetSoft,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Nothing downloading yet',
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            const Text(
              'Tap a file link while browsing. The Rust engine fetches it in the background and keeps progress here.',
              textAlign: TextAlign.center,
              style:
                  TextStyle(fontSize: 13, color: AppColors.muted, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
