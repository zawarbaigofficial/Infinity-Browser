import 'package:flutter/material.dart';

import '../state/browser_store.dart';
import '../theme/app_theme.dart';

class _Shortcut {
  const _Shortcut(this.label, this.url, this.icon, this.color);

  final String label;
  final String url;
  final IconData icon;
  final Color color;
}

const _shortcuts = <_Shortcut>[
  _Shortcut('Google', 'https://www.google.com', Icons.search_rounded,
      Color(0xFF6C9EFF)),
  _Shortcut('YouTube', 'https://www.youtube.com',
      Icons.play_circle_fill_rounded, Color(0xFFFF6B6B)),
  _Shortcut(
      'GitHub', 'https://github.com', Icons.code_rounded, Color(0xFFB9C2D6)),
  _Shortcut('Wikipedia', 'https://www.wikipedia.org', Icons.public_rounded,
      Color(0xFF8B93AB)),
  _Shortcut('Reddit', 'https://www.reddit.com', Icons.forum_rounded,
      Color(0xFFFF8A3D)),
  _Shortcut(
      'X', 'https://x.com', Icons.alternate_email_rounded, Color(0xFF9C85FF)),
];

/// New-tab screen with a search field, shortcuts and live protection stats.
class StartPage extends StatelessWidget {
  const StartPage({super.key, required this.store});

  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    final blocked = store.blockedCount;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0B1120), AppColors.background],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const _InfinityMark(),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Infinity',
                        style:
                            Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.6,
                                ),
                      ),
                      const Text(
                        'Browse without limits',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: AppColors.brandGradient,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.violet.withValues(alpha: 0.4),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.person_rounded,
                        color: Colors.white, size: 22),
                  ),
                ],
              ),
              const SizedBox(height: 34),
              Text(
                'Where to next?',
                style: Theme.of(context).textTheme.displaySmall,
              ),
              const SizedBox(height: 6),
              const Text(
                'Search the web or type an address.',
                style: TextStyle(fontSize: 14, color: AppColors.muted),
              ),
              const SizedBox(height: 20),
              _SearchBox(store: store),
              const SizedBox(height: 24),
              _ProtectionCard(blocked: blocked),
              const SizedBox(height: 26),
              Row(
                children: [
                  Text(
                    'Shortcuts',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  Text(
                    store.tabs.length > 1
                        ? '${store.tabs.length} tabs open'
                        : '1 tab open',
                    style:
                        const TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _shortcuts.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.05,
                ),
                itemBuilder: (context, index) {
                  final item = _shortcuts[index];
                  return _ShortcutTile(
                    shortcut: item,
                    onTap: () => store.navigate(item.url),
                  );
                },
              ),
              const SizedBox(height: 26),
              GlassCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    const Icon(Icons.bolt_rounded,
                        color: AppColors.amber, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        store.coreOnline
                            ? 'Rust core ${store.native.version()} • adblock + resumable downloads'
                            : 'Native core offline — build rust_core for your device',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchBox extends StatefulWidget {
  const _SearchBox({required this.store});

  final BrowserStore store;

  @override
  State<_SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<_SearchBox> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit(String value) {
    if (value.trim().isEmpty) return;
    widget.store.navigate(value);
    _controller.clear();
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [Color(0xFF1B2340), Color(0xFF141A2B)],
        ),
        border: Border.all(
          color: _focus.hasFocus
              ? AppColors.violet.withValues(alpha: 0.7)
              : AppColors.border,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.violet.withValues(alpha: 0.18),
            blurRadius: 26,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        textInputAction: TextInputAction.go,
        onSubmitted: _submit,
        onTap: () => setState(() {}),
        style: const TextStyle(fontSize: 15, color: AppColors.text),
        decoration: InputDecoration(
          hintText: 'Search or enter address',
          hintStyle: const TextStyle(color: AppColors.muted, fontSize: 15),
          prefixIcon: const Icon(Icons.search_rounded, color: AppColors.muted),
          suffixIcon: Padding(
            padding: const EdgeInsets.all(6),
            child: Material(
              borderRadius: BorderRadius.circular(14),
              color: AppColors.violet,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _submit(_controller.text),
                child: const SizedBox(
                  width: 44,
                  child: Icon(Icons.arrow_forward_rounded,
                      color: Colors.white, size: 20),
                ),
              ),
            ),
          ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 18),
        ),
      ),
    );
  }
}

class _ProtectionCard extends StatelessWidget {
  const _ProtectionCard({required this.blocked});

  final int blocked;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [
            AppColors.violet.withValues(alpha: 0.22),
            AppColors.mint.withValues(alpha: 0.08),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: AppColors.violet.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: AppColors.mintGradient,
              boxShadow: [
                BoxShadow(
                  color: AppColors.mint.withValues(alpha: 0.35),
                  blurRadius: 18,
                ),
              ],
            ),
            child: const Icon(Icons.shield_rounded,
                color: Color(0xFF04231B), size: 26),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$blocked',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                ),
                const Text(
                  'ads & trackers blocked this session',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const Pill(label: 'ON', icon: Icons.bolt_rounded),
        ],
      ),
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({required this.shortcut, required this.onTap});

  final _Shortcut shortcut;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      radius: 20,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: shortcut.color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(shortcut.icon, color: shortcut.color, size: 21),
          ),
          const SizedBox(height: 10),
          Text(
            shortcut.label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfinityMark extends StatelessWidget {
  const _InfinityMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        gradient: AppColors.brandGradient,
        boxShadow: [
          BoxShadow(
            color: AppColors.violet.withValues(alpha: 0.45),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: const Icon(Icons.all_inclusive_rounded,
          color: Colors.white, size: 26),
    );
  }
}
