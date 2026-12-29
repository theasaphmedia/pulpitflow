import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../../data/services/notification_service.dart';
import '../../data/services/push_service.dart';
import '../../shared/state/church_provider.dart';
import '../../shared/state/notification_provider.dart';
import '../../shared/state/theme_provider.dart';
import '../../shared/widgets/brand.dart';
import '../church/widgets/church_ui.dart';

/// "Just now", "12 min ago", "3 h ago", "Yesterday", then the date.
String notificationTime(DateTime at, DateTime now, String locale) {
  final ago = now.difference(at);
  if (ago.inMinutes < 1) return 'Just now';
  if (ago.inHours < 1) return '${ago.inMinutes} min ago';
  final today = DateTime(now.year, now.month, now.day);
  if (!at.isBefore(today)) return '${ago.inHours} h ago';
  if (!at.isBefore(DateTime(now.year, now.month, now.day - 1))) {
    return 'Yesterday';
  }
  return DateFormat.MMMd(locale).format(at);
}

/// Everything that has happened in someone's churches, newest first.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  static const _icons = {
    'live': PhosphorIconsLight.broadcast,
    'notice': PhosphorIconsLight.megaphone,
    'chat': PhosphorIconsLight.chatsCircle,
    'event': PhosphorIconsLight.calendarBlank,
    'plan': PhosphorIconsLight.bookmarkSimple,
    'clip': PhosphorIconsLight.filmStrip,
    'report': PhosphorIconsLight.flag,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final inbox = ref.watch(notificationsProvider);
    final unread = ref.watch(unreadProvider);
    final push = ref.watch(pushStateProvider).value;

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 48),
          children: [
            PulpitPageHeader(
              colors: c,
              eyebrow: 'Notifications',
              title: 'What’s',
              accent: 'happening',
              subtitle: 'From your church, as it happens.',
              onBack: () => churchBack(context),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: unread == 0
                        ? null
                        : () => _markRead(context, ref, null),
                    child: const Text('Mark All Read'),
                  ),
                  TextButton(
                    onPressed: () => context.push('/settings/notifications'),
                    child: const Text('Choose What You Get'),
                  ),
                ],
              ),
            ),
            if (push == PushState.off)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: PushCard(colors: c),
              ),
            ...inbox.when(
              loading: () => [
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
              error: (_, _) => [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Your notifications didn’t load. Check your '
                        'connection.',
                        style: PulpitType.label(c),
                      ),
                      const SizedBox(height: 14),
                      churchSecondaryButton(
                        c,
                        'Try Again',
                        () => ref.invalidate(notificationsProvider),
                      ),
                    ],
                  ),
                ),
              ],
              data: (list) => [
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                    child: Text(
                      'Nothing yet. When your church goes live, plans an '
                      'event or posts a notice, it appears here.',
                      style: PulpitType.body(c),
                    ),
                  ),
                for (final n in list) _row(context, ref, c, n),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    PulpitColors c,
    AppNotification n,
  ) {
    final when = notificationTime(
      n.at,
      DateTime.now(),
      Localizations.localeOf(context).toString(),
    );
    return Semantics(
      button: true,
      label:
          '${n.read ? '' : 'Unread. '}${n.title}. '
          '${n.body.isEmpty ? '' : '${n.body}. '}$when',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _open(context, ref, n),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.accent.withValues(alpha: n.read ? 0.07 : 0.16),
                ),
                child: Icon(
                  _icons[n.kind] ?? PhosphorIconsLight.church,
                  size: 20,
                  color: n.read ? c.textSecondary : c.accent,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PulpitFonts.inter(
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: n.read ? FontWeight.w500 : FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    if (n.body.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        n.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PulpitType.label(c),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(when, style: PulpitType.caption(c)),
                  ],
                ),
              ),
              // Keeps its room when read, so the words don't shift.
              Container(
                width: 9,
                height: 9,
                margin: const EdgeInsets.only(left: 12, top: 6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: n.read ? Colors.transparent : c.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _markRead(
    BuildContext context,
    WidgetRef ref,
    String? id,
  ) async {
    try {
      await notificationService.markRead(id);
    } catch (_) {
      if (id == null && context.mounted) {
        churchSnack(context, 'That didn’t save. Check your connection.');
      }
    }
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    AppNotification n,
  ) async {
    HapticFeedback.selectionClick();
    if (!n.read) _markRead(context, ref, n.id);
    // Its page is about one church, which may not be the open one.
    if (n.churchId case final id?) {
      await ref.read(myChurchProvider.notifier).open(id);
    }
    if (context.mounted) context.push(n.link);
  }
}

/// Asks to show notifications on the phone itself.
class PushCard extends ConsumerWidget {
  const PushCard({super.key, required this.colors});

  final PulpitColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = colors;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Know when your church goes live',
            style: PulpitType.title(c, size: 18),
          ),
          const SizedBox(height: 4),
          Text(
            'Get these on your phone even when the app is closed.',
            style: PulpitType.label(c),
          ),
          const SizedBox(height: 14),
          churchPrimaryButton(c, 'Turn On Phone Notifications', () async {
            final state = await pushService.turnOn();
            ref.invalidate(pushStateProvider);
            if (state == PushState.blocked && context.mounted) {
              churchSnack(
                context,
                'You can allow them any time in your phone’s settings.',
              );
            }
          }),
        ],
      ),
    );
  }
}
