import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../data/services/notification_service.dart';
import '../../data/services/push_service.dart';
import '../../shared/state/notification_provider.dart';
import '../../shared/state/theme_provider.dart';
import '../../shared/widgets/brand.dart';
import '../church/widgets/church_ui.dart';
import 'notifications_screen.dart';

/// Which notifications someone gets, in the app and on their phone alike.
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends ConsumerState<NotificationSettingsScreen> {
  /// What's showing, ahead of the save.
  Set<String>? _off;
  Future<void> _saving = Future.value();

  void _set(String kind, bool on) {
    HapticFeedback.selectionClick();
    final next = {..._off!};
    on ? next.remove(kind) : next.add(kind);
    setState(() => _off = next);
    // One after another, so quick taps are saved in the order they came.
    _saving = _saving.then((_) async {
      try {
        await notificationService.setOff(next);
        ref.invalidate(notificationsOffProvider);
      } catch (_) {
        if (!mounted) return;
        setState(() {
          final back = {..._off!};
          on ? back.add(kind) : back.remove(kind);
          _off = back;
        });
        churchSnack(context, 'That didn’t save. Check your connection.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final saved = ref.watch(notificationsOffProvider);
    if (saved.hasValue) _off ??= saved.value;
    final off = _off;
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
              title: 'Only what',
              accent: 'you want',
              subtitle: 'This is for every church you belong to.',
              onBack: () => churchBack(context),
            ),
            const SizedBox(height: 20),
            if (push == PushState.off)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: PushCard(colors: c),
              ),
            if (push == PushState.blocked)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Text(
                  'Your phone isn’t showing notifications from PulpitFlow. '
                  'You can allow them in your phone’s settings. They still '
                  'appear here in the app.',
                  style: PulpitType.label(c),
                ),
              ),
            if (off == null)
              Padding(
                padding: const EdgeInsets.all(20),
                child: saved.hasError
                    ? churchSecondaryButton(
                        c,
                        'Try Again',
                        () => ref.invalidate(notificationsOffProvider),
                      )
                    : const Center(child: CircularProgressIndicator()),
              )
            else
              for (final (kind, title, body) in notificationKinds)
                SwitchListTile(
                  contentPadding: const EdgeInsets.fromLTRB(20, 4, 14, 4),
                  value: !off.contains(kind),
                  onChanged: (on) => _set(kind, on),
                  title: Text(
                    title,
                    style: PulpitFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  subtitle: Text(body, style: PulpitType.caption(c)),
                ),
          ],
        ),
      ),
    );
  }
}
