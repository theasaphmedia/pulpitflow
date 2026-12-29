import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/event_model.dart';
import '../../../data/models/plan_model.dart';
import '../../../shared/state/church_provider.dart';
import '../../church/screens/events_screen.dart';

typedef NextInChurch = ({ChurchPlan? plan, int? day, ChurchEvent? event});

/// The plan Home offers: one already begun, or the newest if it's unread.
/// [plans] come newest first.
ChurchPlan? planForHome(List<ChurchPlan> plans, Map<String, Set<int>> done) {
  Set<int> of(ChurchPlan p) => done[p.id] ?? const {};
  final begun = plans
      .where((p) => p.doneCount(of(p)) > 0 && p.nextDay(of(p)) != null)
      .firstOrNull;
  if (begun != null) return begun;
  final newest = plans.firstOrNull;
  return newest?.nextDay(newest.id == null ? const {} : of(newest)) == null
      ? null
      : newest;
}

/// The next reading and the next event in the reader's church, for Home.
final churchNextProvider = Provider<NextInChurch>((ref) {
  final id = ref.watch(myChurchProvider).value?.church.id;
  if (id == null) return (plan: null, day: null, event: null);
  final done = ref.watch(planProgressProvider(id)).value;
  final plans = ref.watch(plansProvider(id)).value;
  // Without the progress, Home could offer a day already read.
  final plan = done == null || plans == null ? null : planForHome(plans, done);
  final event = ref
      .watch(eventsProvider(id))
      .value
      ?.where((e) => !e.started)
      .firstOrNull;
  return (
    plan: plan,
    day: plan?.nextDay(done?[plan.id] ?? const {}),
    event: event,
  );
});

class ChurchNext extends StatelessWidget {
  const ChurchNext({super.key, required this.colors, required this.next});

  final PulpitColors colors;
  final NextInChurch next;

  static bool hasAny(NextInChurch n) => n.plan != null || n.event != null;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final plan = next.plan;
    final event = next.event;
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (plan != null)
            _row(
              context,
              icon: PhosphorIconsLight.bookmarkSimple,
              eyebrow: 'Day ${next.day} of ${plan.days.length}',
              title: plan.days[next.day! - 1].label,
              body: plan.title,
              to: '/church/plans/${plan.id}/day/${next.day}',
            ),
          if (plan != null && event != null)
            Container(height: 1, color: c.border),
          if (event != null)
            _row(
              context,
              icon: PhosphorIconsLight.calendarBlank,
              eyebrow: 'Coming up',
              title: event.title,
              body: eventWhen(context, event.startsAt),
              to: '/church/events/${event.id}',
            ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String eyebrow,
    required String title,
    required String body,
    required String to,
  }) {
    final c = colors;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          context.push(to);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Icon(icon, size: 26, color: c.accent),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      eyebrow.toUpperCase(),
                      style: PulpitType.eyebrow(c.textSecondary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PulpitType.title(c, size: 17),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PulpitType.caption(c),
                    ),
                  ],
                ),
              ),
              Icon(
                PhosphorIconsLight.caretRight,
                size: 16,
                color: c.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
