import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../downloads/downloads_page.dart';
import '../settings/settings_page.dart';
import '../state/browser_store.dart';
import '../theme/app_theme.dart';
import 'browser_view.dart';
import 'tabs_page.dart';

class BrowserShell extends StatelessWidget {
  const BrowserShell({super.key, required this.store});

  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final section = store.section;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            final tab = store.activeTab;
            if (section != AppSection.browse) {
              store.setSection(AppSection.browse);
            } else if (tab.canGoBack) {
              store.goBack(tab);
            } else {
              SystemNavigator.pop();
            }
          },
          child: Scaffold(
            backgroundColor: AppColors.background,
            extendBody: true,
            body: AuroraBackground(
              child: Stack(
                children: [
                  Offstage(
                    offstage: section != AppSection.browse,
                    child: _TabStack(store: store),
                  ),
                  if (section == AppSection.tabs)
                    Positioned.fill(child: TabsPage(store: store)),
                  if (section == AppSection.downloads)
                    Positioned.fill(child: DownloadsPage(store: store)),
                  if (section == AppSection.settings)
                    Positioned.fill(child: SettingsPage(store: store)),
                ],
              ),
            ),
            bottomNavigationBar: _BottomNav(store: store),
          ),
        );
      },
    );
  }
}

class _TabStack extends StatelessWidget {
  const _TabStack({required this.store});

  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    final tabs = store.tabs;
    return IndexedStack(
      index: store.activeIndex.clamp(0, tabs.length - 1),
      children: [
        for (final tab in tabs)
          BrowserView(key: ValueKey(tab.id), tab: tab, store: store),
      ],
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.store});

  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    final activeDownloads = store.activeDownloads.length;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Container(
          height: 66,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: const Color(0xF2101726),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              _NavItem(
                icon: Icons.explore_rounded,
                label: 'Browse',
                selected: store.section == AppSection.browse,
                onTap: () => store.setSection(AppSection.browse),
              ),
              _NavItem(
                icon: Icons.layers_rounded,
                label: 'Tabs',
                badge: store.tabs.length,
                selected: store.section == AppSection.tabs,
                onTap: () => store.setSection(AppSection.tabs),
              ),
              _NavItem(
                icon: Icons.download_rounded,
                label: 'Downloads',
                badge: activeDownloads == 0 ? null : activeDownloads,
                selected: store.section == AppSection.downloads,
                onTap: () => store.setSection(AppSection.downloads),
              ),
              _NavItem(
                icon: Icons.tune_rounded,
                label: 'Settings',
                selected: store.section == AppSection.settings,
                onTap: () => store.setSection(AppSection.settings),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: selected ? AppColors.brandGradient : null,
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: AppColors.violet.withValues(alpha: 0.35),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      icon,
                      size: 20,
                      color: selected
                          ? Colors.white
                          : AppColors.muted.withValues(alpha: 0.9),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : AppColors.muted,
                      ),
                    ),
                  ],
                ),
                if (badge != null)
                  Positioned(
                    top: 5,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: selected ? Colors.white : AppColors.pink,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$badge',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: selected ? AppColors.violet : Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
