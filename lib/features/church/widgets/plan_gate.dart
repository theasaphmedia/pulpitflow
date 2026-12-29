import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../shared/state/church_provider.dart';
import 'church_ui.dart';

/// Whether this church's plan is running. Unknown counts as running: the
/// database checks again when something is posted.
bool watchPlan(WidgetRef ref, String churchId) =>
    ref.watch(churchPlanProvider(churchId)).value?.active ?? true;

/// The leaders' button to add something, or why they can't just now.
class PlanGate extends ConsumerWidget {
  const PlanGate({
    super.key,
    required this.colors,
    required this.mine,
    required this.needed,
    required this.child,
  });

  final PulpitColors colors;
  final MyChurch mine;

  /// Finishes "Renew it to …".
  final String needed;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      watchPlan(ref, mine.church.id)
      ? child
      : PlanEndedCard(colors: colors, mine: mine, needed: needed);
}

class PlanEndedCard extends StatelessWidget {
  const PlanEndedCard({
    super.key,
    required this.colors,
    required this.mine,
    required this.needed,
  });

  final PulpitColors colors;
  final MyChurch mine;
  final String needed;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final leads = mine.role.leads;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your church’s plan has ended',
            style: PulpitType.title(c, size: 18),
          ),
          const SizedBox(height: 4),
          Text(
            leads
                ? 'Renew it to $needed. Everything you’ve already shared stays.'
                : 'Your lead pastor can renew it to $needed. Everything '
                      'already shared stays.',
            style: PulpitType.label(c),
          ),
          if (leads) ...[
            const SizedBox(height: 14),
            churchPrimaryButton(
              c,
              'See Your Plan',
              () => context.push('/church/plan'),
            ),
          ],
        ],
      ),
    );
  }
}

/// The page shown when a leader opens something to add while the plan is over.
Widget planEndedPage(
  BuildContext context,
  PulpitColors c, {
  required String eyebrow,
  required String needed,
}) => ChurchNotice(
  colors: c,
  eyebrow: eyebrow,
  title: 'Your church’s plan has',
  accent: 'ended',
  body: 'Renew it to $needed. Everything you’ve already shared stays.',
  action: 'See Your Plan',
  onAction: () => context.pushReplacement('/church/plan'),
);
