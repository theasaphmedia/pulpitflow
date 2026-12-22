import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../state/profile_provider.dart';
import '../state/theme_provider.dart';

/// Root scaffold for the 6 main destinations of the app, wired in as a
/// [StatefulShellRoute] in app_router.dart.
///
/// Why this exists: before this, Sermons was the only reachable screen from
/// a cold start — Bible, Word Study, Idea Bank, and Profile/Settings were
/// all fully built screens with registered routes but *zero* tap target
/// anywhere in the UI that led to them. `StatefulShellRoute.indexedStack`
/// keeps each tab's navigation state (scroll position, nested pushes)
/// alive when switching tabs, unlike a plain IndexedStack you'd wire up
/// by hand. Home was added later as the app's landing destination — see
/// home_screen.dart — pushing every other branch's path over by one.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  // Bottom nav visibility, driven by scroll direction from whatever
  // scrollable is active in the current tab. NotificationListener catches
  // ScrollNotification bubbling up from ANY descendant scroll view (a
  // ListView, GridView, PageView, etc. several Navigator pushes deep inside
  // navigationShell) without each individual screen needing to know about
  // this — scroll notifications propagate up the widget tree regardless of
  // how many tabs/pages are nested underneath.
  bool _navVisible = true;

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Arriving in a section always shows the bar: a list too short to
    // scroll could otherwise never bring it back.
    if (oldWidget.navigationShell.currentIndex !=
        widget.navigationShell.currentIndex) {
      _navVisible = true;
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is UserScrollNotification) {
      final direction = notification.direction;
      if (direction == ScrollDirection.reverse && _navVisible) {
        // Scrolling down (revealing more content below) — hide.
        setState(() => _navVisible = false);
      } else if (direction == ScrollDirection.forward && !_navVisible) {
        // Scrolling up (back toward the top) — reveal.
        setState(() => _navVisible = true);
      }
    }
    return false; // Let the notification keep bubbling.
  }

  @override
  Widget build(BuildContext context) {
    final colors = PulpitColors.of(ref.watch(themeProvider));
    // Home (index 0) is the landing hub — its own destination tiles are the
    // primary way to navigate from there, so the tab bar stays hidden on
    // Home and only appears once the user taps into an actual section.
    // Tapping "Home" from inside any section collapses it again. Solomon's
    // framing: "the itemized icons... are great... when user goes to one
    // of them, the tabs below now appear so user can navigate easily."
    final isHome = widget.navigationShell.currentIndex == 0;
    final showNav = !isHome && _navVisible;
    // Members don't write sermons, so their bar has no Sermons tab.
    final member = ref.watch(profileProvider).value?.isMember ?? false;

    return Scaffold(
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: widget.navigationShell,
      ),
      bottomNavigationBar: ClipRect(
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          heightFactor: showNav ? 1.0 : 0.0,
          child: Container(
            decoration: BoxDecoration(
              color: colors.background.withValues(alpha: 0.97),
              border: Border(top: BorderSide(color: colors.border, width: 0.5)),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: 64,
                child: Row(
                  children: [
                    // Ideas (branch 4) is reached from Home and the
                    // sermon list; five labelled tabs read better than six
                    // icon-only ones on a 360 dp phone.
                    for (final (index, icon, activeIcon, label) in const [
                      (
                        0,
                        PhosphorIconsLight.house,
                        PhosphorIconsFill.house,
                        'Home',
                      ),
                      (
                        1,
                        PhosphorIconsLight.notebook,
                        PhosphorIconsFill.notebook,
                        'Sermons',
                      ),
                      (
                        2,
                        PhosphorIconsLight.bookOpenText,
                        PhosphorIconsFill.bookOpenText,
                        'Bible',
                      ),
                      (
                        3,
                        PhosphorIconsLight.translate,
                        PhosphorIconsFill.translate,
                        'Study',
                      ),
                      (
                        5,
                        PhosphorIconsLight.user,
                        PhosphorIconsFill.user,
                        'You',
                      ),
                    ])
                      if (!(member && index == 1))
                        _NavItem(
                          icon: icon,
                          activeIcon: activeIcon,
                          label: label,
                          selected:
                              widget.navigationShell.currentIndex == index,
                          colors: colors,
                          onTap: () => _onTap(index),
                        ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _onTap(int index) {
    // Every other tab-switch/toggle surface in the app fires selectionClick
    // on tap — this was the one bottom-nav-shaped hole in that pattern.
    HapticFeedback.selectionClick();
    // Switching tabs should always bring the nav back — otherwise tapping a
    // tab while it's hidden would be a dead tap target.
    if (!_navVisible) setState(() => _navVisible = true);
    // goBranch with initialLocation:true when re-tapping the already-active
    // tab resets that branch back to its root (e.g. tapping "Sermons" again
    // while deep in a scroll position pops back to the top) — standard
    // bottom-nav behavior.
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final PulpitColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Calm and legible, like the best Bible apps: a filled icon and full
    // white label when active, a light icon and grey label when not. No
    // bounce, no pill; the change of weight is the signal.
    final color = selected ? colors.textPrimary : colors.textSecondary;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                child: Icon(
                  selected ? activeIcon : icon,
                  key: ValueKey(selected),
                  size: 24,
                  color: color,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                style: PulpitFonts.inter(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
