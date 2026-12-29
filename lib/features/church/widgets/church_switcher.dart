import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../shared/state/church_provider.dart';
import 'church_ui.dart';

/// The churches someone belongs to, and the way to another.
Future<void> showChurchSwitcher(
  BuildContext context,
  WidgetRef ref,
  PulpitColors c,
  MyChurch mine, {
  required bool member,
}) async {
  HapticFeedback.selectionClick();
  // By name, so the list keeps its order as you switch.
  final all = [mine, ...mine.others]
    ..sort((a, b) => a.church.name.compareTo(b.church.name));
  final pick = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.surface,
    constraints: BoxConstraints(
      maxWidth: 640,
      maxHeight: MediaQuery.sizeOf(context).height * 0.8,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Your churches', style: PulpitType.title(c, size: 20)),
            const SizedBox(height: 4),
            Text(
              'Home and your church page show the one you choose.',
              style: PulpitType.label(c),
            ),
            const SizedBox(height: 10),
            for (final m in all)
              ListTile(
                contentPadding: EdgeInsets.zero,
                selected: m == mine,
                onTap: () => Navigator.pop(ctx, m.church.id),
                title: Text(
                  m.church.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                subtitle: Text(
                  [
                    m.role.label,
                    if (m.church.place.isNotEmpty) m.church.place,
                  ].join(' · '),
                  style: PulpitType.caption(c),
                ),
                trailing: m == mine
                    ? Icon(PhosphorIconsFill.checkCircle, color: c.accent)
                    : null,
              ),
            const SizedBox(height: 14),
            churchSecondaryButton(
              c,
              'Join Another Church',
              () => Navigator.pop(ctx, '/church/find'),
            ),
            if (!member) ...[
              const SizedBox(height: 10),
              churchSecondaryButton(
                c,
                'Set Up Another Church',
                () => Navigator.pop(ctx, '/church/setup'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  if (pick.startsWith('/')) {
    context.push(pick);
  } else {
    await ref.read(myChurchProvider.notifier).open(pick);
  }
}
