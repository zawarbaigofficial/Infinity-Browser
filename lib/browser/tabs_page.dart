import 'package:flutter/material.dart';

import '../state/browser_store.dart';
import '../theme/app_theme.dart';

/// Tab switcher with live titles and one-tap close.
class TabsPage extends StatelessWidget {
  const TabsPage({super.key, required this.store});

  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    final tabs = store.tabs;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tabs',
                        style: Theme.of(context).textTheme.displaySmall),
                    Text(
                      '${tabs.length} open',
                      style:
                          const TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  ],
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: () => store.addTab(),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.violet,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('New tab'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.only(bottom: 120),
                itemCount: tabs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final tab = tabs[index];
                  final active = index == store.activeIndex;
                  return GlassCard(
                    radius: 20,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    borderColor: active
                        ? AppColors.violet.withValues(alpha: 0.6)
                        : AppColors.border,
                    gradient: active
                        ? LinearGradient(
                            colors: [
                              AppColors.violet.withValues(alpha: 0.22),
                              Colors.white.withValues(alpha: 0.03),
                            ],
                          )
                        : null,
                    onTap: () => store.selectTab(index),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: Colors.white.withValues(alpha: 0.06),
                          ),
                          child: Icon(
                            tab.isBlank
                                ? Icons.add_rounded
                                : Icons.public_rounded,
                            size: 20,
                            color:
                                tab.isBlank ? AppColors.muted : AppColors.mint,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tab.displayTitle,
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
                                tab.isBlank ? 'Start page' : tab.host,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => store.closeTab(index),
                          icon: const Icon(Icons.close_rounded, size: 18),
                          color: AppColors.muted,
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
