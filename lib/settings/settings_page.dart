import 'package:flutter/material.dart';

import '../state/browser_store.dart';
import '../theme/app_theme.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.store});

  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
        children: [
          Text('Settings', style: Theme.of(context).textTheme.displaySmall),
          const SizedBox(height: 2),
          const Text(
            'Make Infinity yours',
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 22),
          _ProtectionCard(store: store),
          const SizedBox(height: 14),
          GlassCard(
            child: Column(
              children: [
                _SwitchRow(
                  icon: Icons.notifications_active_rounded,
                  color: AppColors.amber,
                  title: 'Download notifications',
                  subtitle: 'Progress and finished files',
                  value: store.notificationsEnabled,
                  onChanged: store.setNotificationsEnabled,
                ),
                const Divider(color: AppColors.border, height: 22),
                _SwitchRow(
                  icon: Icons.bolt_rounded,
                  color: AppColors.violetSoft,
                  title: 'Native core',
                  subtitle: store.coreOnline
                      ? 'rust_core ${store.native.version()} connected'
                      : 'Library not loaded on this build',
                  value: store.coreOnline,
                  onChanged: null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.travel_explore_rounded,
                        size: 18, color: AppColors.mint),
                    SizedBox(width: 8),
                    Text(
                      'Search engine',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final engine in BrowserStore.searchEngines)
                      ChoiceChip(
                        label: Text(engine),
                        selected: store.searchEngine == engine,
                        onSelected: (_) => store.setSearchEngine(engine),
                        backgroundColor: Colors.white.withValues(alpha: 0.04),
                        selectedColor: AppColors.violet.withValues(alpha: 0.9),
                        side: BorderSide(
                          color: store.searchEngine == engine
                              ? Colors.transparent
                              : AppColors.border,
                        ),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: store.searchEngine == engine
                              ? Colors.white
                              : AppColors.muted,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Storage',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  store.downloadsDir,
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Pill(
                      label: '${store.downloads.length} files',
                      icon: Icons.folder_rounded,
                      color: AppColors.mint,
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () async {
                        await store.clearFinished();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('History cleared')),
                        );
                      },
                      icon:
                          const Icon(Icons.cleaning_services_rounded, size: 16),
                      label: const Text('Clear history'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.violetSoft,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          GlassCard(
            gradient: LinearGradient(
              colors: [
                AppColors.violet.withValues(alpha: 0.25),
                AppColors.mint.withValues(alpha: 0.08),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: AppColors.brandGradient,
                  ),
                  child: const Icon(Icons.all_inclusive_rounded,
                      color: Colors.white, size: 24),
                ),
                const SizedBox(width: 12),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Infinity Browser',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'v0.1.0 • Flutter UI + Rust core',
                      style: TextStyle(fontSize: 11, color: AppColors.muted),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProtectionCard extends StatelessWidget {
  const _ProtectionCard({required this.store});

  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      gradient: LinearGradient(
        colors: [
          AppColors.violet.withValues(alpha: 0.22),
          AppColors.mint.withValues(alpha: 0.06),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderColor: AppColors.violet.withValues(alpha: 0.32),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: store.adblockEnabled
                      ? AppColors.mintGradient
                      : const LinearGradient(
                          colors: [AppColors.muted, AppColors.muted],
                        ),
                ),
                child: const Icon(Icons.shield_rounded,
                    color: Color(0xFF04231B), size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Ad blocking',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${store.blockedCount} requests blocked this session',
                      style:
                          const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              Switch(
                value: store.adblockEnabled,
                onChanged: store.setAdblockEnabled,
                activeTrackColor: AppColors.mint.withValues(alpha: 0.5),
                activeThumbColor: AppColors.mint,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Seed list + your own lists in /filters',
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final ok = store.reloadFilters();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok ? 'Filters reloaded' : 'Core not available',
                      ),
                    ),
                  );
                },
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.mint,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Text('Reload'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeTrackColor: AppColors.mint.withValues(alpha: 0.5),
          activeThumbColor: AppColors.mint,
        ),
      ],
    );
  }
}
