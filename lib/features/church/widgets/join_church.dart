import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/church_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/theme_provider.dart';
import 'church_ui.dart';
import 'verified.dart';

/// Asks, then joins [church] and opens it. Someone who already belongs to it
/// goes straight there. [onBusy] is told while it's working.
Future<void> joinChurch(
  BuildContext context,
  WidgetRef ref,
  Church church, {
  ValueChanged<bool>? onBusy,
}) async {
  final c = PulpitColors.of(ref.read(themeProvider));
  final notifier = ref.read(myChurchProvider.notifier);
  final mine = ref.read(myChurchProvider).value;
  if (mine != null &&
      [mine, ...mine.others].any((m) => m.church.id == church.id)) {
    await notifier.open(church.id);
    if (context.mounted) context.go('/church');
    return;
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surface,
      title: Text('Join ${church.name}?', style: PulpitType.title(c, size: 20)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            mine != null
                ? 'You’ll stay part of ${mine.church.name} and can switch '
                      'between them from your church page.'
                : 'Its team will see your name in the members list.',
            style: PulpitType.label(c),
          ),
          if (!church.verified) ...[
            const SizedBox(height: 16),
            UnverifiedNote(
              colors: c,
              text:
                  'We haven’t verified this church. Join if your pastor '
                  'gave you its code or told you about it.',
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Not Now'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Join Church'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  HapticFeedback.mediumImpact();
  onBusy?.call(true);
  try {
    final name = ref.read(profileProvider).value?.fullName;
    await churchService.join(church, displayName: name);
    await notifier.refresh();
    if (!context.mounted) return;
    context.go('/church');
  } catch (_) {
    if (!context.mounted) return;
    onBusy?.call(false);
    churchSnack(
      context,
      'We couldn’t join ${church.name} just now. Try again in a moment.',
    );
  }
}
