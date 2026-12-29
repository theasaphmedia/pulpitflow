import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../state/notification_provider.dart';
import '../state/profile_provider.dart';
import '../state/theme_provider.dart';
import 'wide_layout.dart';

/// Puts the desktop menu beside [child] on wide windows; phones get [child]
/// alone.
class DesktopFrame extends ConsumerWidget {
  const DesktopFrame({super.key, required this.path, required this.child});

  /// The open page's path, to mark its place in the menu.
  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= kWideLayout;
    return Row(
      children: [
        if (wide)
          _DesktopMenu(
            colors: PulpitColors.of(ref.watch(themeProvider)),
            path: path,
            member: ref.watch(profileProvider).value?.isMember ?? false,
          ),
        // Keyed so the page keeps its state when the menu comes and goes.
        Expanded(key: const ValueKey('page'), child: child),
      ],
    );
  }
}

typedef _Item = (String path, IconData icon, IconData active, String label);

class _DesktopMenu extends StatelessWidget {
  const _DesktopMenu({
    required this.colors,
    required this.path,
    required this.member,
  });

  final PulpitColors colors;
  final String path;
  final bool member;

  static const _tabs = {
    '/',
    '/sermons',
    '/bible',
    '/word-study',
    '/idea-bank',
    '/profile',
  };

  static const _Item _sermons = (
    '/sermons',
    PhosphorIconsLight.notebook,
    PhosphorIconsFill.notebook,
    'Sermons',
  );
  static const _Item _ideas = (
    '/idea-bank',
    PhosphorIconsLight.lightbulb,
    PhosphorIconsFill.lightbulb,
    'Ideas',
  );

  void _open(BuildContext context, String to) {
    if (to == path) return;
    if (_tabs.contains(to)) {
      context.go(to);
    } else if (_tabs.contains(path)) {
      context.push(to);
    } else {
      // From one side page to another: swap, so Back still leads home.
      context.pushReplacement(to);
    }
  }

  static const _inChurch = {
    '/church/community',
    '/church/clips',
    '/church/plans',
    '/church/events',
  };

  bool _selected(String to) => _inChurch.contains(to)
      ? path.startsWith(to)
      : to == '/church'
      ? path.startsWith(to) && !_inChurch.any(path.startsWith)
      : to == '/settings'
      ? path.startsWith(to)
      : path == to;

  @override
  Widget build(BuildContext context) {
    final groups = <(String?, List<_Item>)>[
      (
        null,
        [
          ('/', PhosphorIconsLight.house, PhosphorIconsFill.house, 'Home'),
          if (!member) _sermons,
          (
            '/bible',
            PhosphorIconsLight.bookOpenText,
            PhosphorIconsFill.bookOpenText,
            'Bible',
          ),
          (
            '/word-study',
            PhosphorIconsLight.translate,
            PhosphorIconsFill.translate,
            'Word Study',
          ),
          if (!member) _ideas,
        ],
      ),
      (
        'CHURCH',
        const [
          (
            '/church',
            PhosphorIconsLight.church,
            PhosphorIconsFill.church,
            'My Church',
          ),
          (
            '/church/plans',
            PhosphorIconsLight.bookmarkSimple,
            PhosphorIconsFill.bookmarkSimple,
            'Plans',
          ),
          (
            '/church/events',
            PhosphorIconsLight.calendarBlank,
            PhosphorIconsFill.calendarBlank,
            'Events',
          ),
          (
            '/church/community',
            PhosphorIconsLight.chatsCircle,
            PhosphorIconsFill.chatsCircle,
            'Community',
          ),
          (
            '/church/clips',
            PhosphorIconsLight.filmStrip,
            PhosphorIconsFill.filmStrip,
            'Clips',
          ),
          (
            '/projection',
            PhosphorIconsLight.projectorScreen,
            PhosphorIconsFill.projectorScreen,
            'Projection',
          ),
        ],
      ),
      (
        'YOU',
        const [
          (
            '/notifications',
            PhosphorIconsLight.bell,
            PhosphorIconsFill.bell,
            'Notifications',
          ),
          (
            '/profile',
            PhosphorIconsLight.user,
            PhosphorIconsFill.user,
            'Profile',
          ),
          (
            '/settings',
            PhosphorIconsLight.gear,
            PhosphorIconsFill.gear,
            'Settings',
          ),
        ],
      ),
    ];

    return Material(
      color: colors.surface,
      child: Container(
        width: 216,
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: colors.border, width: 0.5)),
        ),
        child: SafeArea(
          right: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 20, 12, 20),
            children: [
              for (final (heading, items) in groups) ...[
                if (heading != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 22, 12, 8),
                    child: Text(
                      heading,
                      style: PulpitType.eyebrow(colors.textSecondary),
                    ),
                  ),
                for (final (to, icon, active, label) in items)
                  _row(context, to, _selected(to) ? active : icon, label),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, String to, IconData icon, String label) {
    final on = _selected(to);
    final ink = on ? colors.textPrimary : colors.textSecondary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? colors.card : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _open(context, to),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: ink),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PulpitFonts.inter(
                        fontSize: 14,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                        color: ink,
                      ),
                    ),
                  ),
                  if (to == '/notifications') _Unread(colors: colors),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How many notifications are waiting.
class _Unread extends ConsumerWidget {
  const _Unread({required this.colors});

  final PulpitColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(unreadProvider);
    if (n == 0) return const SizedBox.shrink();
    return Semantics(
      label: '$n unread',
      excludeSemantics: true,
      child: Text(
        n >= 50 ? '50+' : '$n',
        style: PulpitFonts.inter(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: colors.accent,
        ),
      ),
    );
  }
}
