import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/state/safety_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../../church/widgets/church_ui.dart';

/// Everyone the user has blocked, with a way back.
class BlockedPeopleScreen extends ConsumerWidget {
  const BlockedPeopleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final blocked = ref.watch(blockedProvider);

    Widget note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
      child: Text(text, style: PulpitType.label(c)),
    );

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            PulpitPageHeader(
              colors: c,
              eyebrow: 'Settings',
              title: 'Blocked',
              accent: 'people',
              subtitle: 'Their messages and clips are hidden from you.',
              onBack: () =>
                  context.canPop() ? context.pop() : context.go('/settings'),
            ),
            const SizedBox(height: 12),
            ...blocked.when(
              loading: () => [
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
              error: (_, _) => [
                note('Your list didn’t load. Check your connection.'),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: churchSecondaryButton(
                    c,
                    'Try Again',
                    () => ref.invalidate(blockedProvider),
                  ),
                ),
              ],
              data: (list) => [
                if (list.isEmpty) note('You haven’t blocked anyone.'),
                for (final p in list)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
                    child: Row(
                      children: [
                        PersonInitial(colors: c, name: p.name),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PulpitFonts.inter(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            try {
                              await ref
                                  .read(blockedProvider.notifier)
                                  .unblock(p);
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '${p.name} wasn’t unblocked. Check your '
                                      'connection and try again.',
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                          child: const Text('Unblock'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
