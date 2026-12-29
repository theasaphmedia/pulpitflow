import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/plan_model.dart';
import '../../../data/models/sermon_model.dart';
import '../../../data/services/plan_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/sermon_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import '../widgets/plan_gate.dart';

/// The reading plans a church's pastor has written from their sermons.
/// Unlike a plan from a library, each one carries on from what was preached,
/// and no plan ever says a reader is behind.
class PlansScreen extends ConsumerWidget {
  const PlansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final mineAsync = ref.watch(myChurchProvider);
    final mine = mineAsync.value;
    if (mine == null) {
      return mineAsync.isLoading
          ? _Waiting(colors: c)
          : ChurchNotice.join(
              context,
              c,
              eyebrow: 'Reading plans',
              body:
                  'Your pastor’s reading plans appear here once you join '
                  'your church.',
            );
    }
    final churchId = mine.church.id;
    final plans = ref.watch(plansProvider(churchId));
    final done = ref.watch(planProgressProvider(churchId)).value ?? const {};
    final leads = mine.role.leads;
    final readers = leads
        ? ref.watch(planReadersProvider(churchId)).value ?? const {}
        : const <String, int>{};

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: c.accent,
          onRefresh: () {
            ref
              ..invalidate(planProgressProvider(churchId))
              ..invalidate(planReadersProvider(churchId));
            return ref.refresh(plansProvider(churchId).future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              PulpitPageHeader(
                colors: c,
                eyebrow: 'Reading plans · ${mine.church.name}',
                title: 'Sunday,',
                accent: 'all week',
                subtitle: leads
                    ? 'Turn a sermon into daily readings for your church.'
                    : 'Daily readings from your pastor, at your own pace.',
                onBack: () => churchBack(context),
              ),
              const SizedBox(height: 20),
              if (leads)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: PlanGate(
                    colors: c,
                    mine: mine,
                    needed: 'make reading plans',
                    child: churchPrimaryButton(
                      c,
                      'Make a Plan',
                      () => _choose(context, c),
                    ),
                  ),
                ),
              ...plans.when(
                loading: () => [
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (_, _) => [
                  _note(
                    c,
                    'The plans didn’t load. Check your connection, then pull '
                    'down to try again.',
                  ),
                ],
                data: (list) => [
                  if (list.isEmpty)
                    _note(
                      c,
                      leads
                          ? 'No plans yet. Your first one can come straight '
                                'from last Sunday’s sermon.'
                          : 'No plans yet. When your pastor shares one, it '
                                'appears here.',
                    ),
                  for (final p in list)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: _PlanCard(
                        colors: c,
                        plan: p,
                        done: done[p.id] ?? const {},
                        readers: readers[p.id],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _note(PulpitColors c, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
    child: Text(text, style: PulpitType.body(c)),
  );

  /// Which sermon the plan comes from, or none.
  Future<void> _choose(BuildContext context, PulpitColors c) {
    HapticFeedback.selectionClick();
    void open(String path) {
      Navigator.pop(context);
      context.push(path);
    }

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(0, 24, 0, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Text(
                'Which sermon is it from?',
                style: PulpitType.title(c),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                'Each scripture in the sermon becomes a day. You check every '
                'word before your church sees it.',
                style: PulpitType.label(c),
              ),
            ),
            Consumer(
              builder: (context, ref, _) {
                final all = ref.watch(sermonProvider);
                final sermons = [
                  for (final s in all.value ?? const <Sermon>[])
                    if (s.scriptureCount > 0) s,
                ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
                if (sermons.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                    child: Text(
                      all.isLoading
                          ? 'Finding your sermons…'
                          : 'None of your sermons has a scripture in it yet.',
                      style: PulpitType.body(c),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final s in sermons.take(30))
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                        ),
                        title: Text(
                          s.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: PulpitType.title(c, size: 16),
                        ),
                        subtitle: Text(
                          s.scriptureCount == 1
                              ? '1 scripture'
                              : '${s.scriptureCount} scriptures',
                          style: PulpitType.caption(c),
                        ),
                        trailing: Icon(
                          PhosphorIconsLight.caretRight,
                          size: 16,
                          color: c.textSecondary,
                        ),
                        onTap: () => open('/church/plans/edit?sermon=${s.id}'),
                      ),
                  ],
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: churchSecondaryButton(
                c,
                'Start With a Blank Plan',
                () => open('/church/plans/edit'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.colors});
  final PulpitColors colors;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: colors.background,
    body: Center(child: CircularProgressIndicator(color: colors.accent)),
  );
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.colors,
    required this.plan,
    required this.done,
    this.readers,
  });

  final PulpitColors colors;
  final ChurchPlan plan;
  final Set<int> done;
  final int? readers;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final total = plan.days.length;
    final read = plan.doneCount(done);
    final next = plan.nextDay(done);
    final status = read == 0
        ? total == 1
              ? '1 day'
              : '$total days'
        : next == null
        ? 'Finished'
        : 'Day $next of $total';
    return ChurchCard(
      colors: c,
      onTap: () {
        HapticFeedback.selectionClick();
        context.push('/church/plans/${plan.id}');
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              status,
              if (readers != null)
                readers == 1 ? '1 reading' : '$readers reading',
            ].join(' · ').toUpperCase(),
            style: PulpitType.eyebrow(
              read > 0 && next != null ? c.accent : c.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            plan.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: PulpitType.title(c, size: 20),
          ),
          if (plan.author != null) ...[
            const SizedBox(height: 4),
            Text(plan.author!, style: PulpitType.caption(c)),
          ],
          const SizedBox(height: 16),
          PlanBar(colors: c, total: total, done: done),
        ],
      ),
    );
  }
}

/// One mark for each day; finished days are filled, in whatever order they
/// were read.
class PlanBar extends StatelessWidget {
  const PlanBar({
    super.key,
    required this.colors,
    required this.total,
    required this.done,
    this.off,
  });

  final PulpitColors colors;
  final int total;
  final Set<int> done;
  final Color? off;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${done.where((d) => d <= total).length} of $total days read',
    child: Row(
      children: [
        for (var d = 1; d <= total; d++)
          Expanded(
            child: Container(
              height: 4,
              margin: EdgeInsets.only(right: d == total ? 0 : 3),
              decoration: BoxDecoration(
                color: done.contains(d) ? colors.accent : off ?? colors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
      ],
    ),
  );
}

// ── One plan ─────────────────────────────────────────────────────────────────

class PlanScreen extends ConsumerWidget {
  const PlanScreen({super.key, required this.planId});

  final String planId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final c = PulpitColors.of(theme);
    final mine = ref.watch(myChurchProvider).value;
    final churchId = mine?.church.id;
    final plans = churchId == null ? null : ref.watch(plansProvider(churchId));
    final plan = plans?.value?.where((p) => p.id == planId).firstOrNull;
    if (plan == null) {
      if (plans?.isLoading ?? ref.watch(myChurchProvider).isLoading) {
        return _Waiting(colors: c);
      }
      return ChurchNotice(
        colors: c,
        eyebrow: 'Reading plans',
        title: 'This plan isn’t',
        accent: 'here',
        body:
            'It may have been removed, or your connection dropped before it '
            'loaded.',
        action: 'See All Plans',
        onAction: () => context.pushReplacement('/church/plans'),
      );
    }
    final done =
        ref.watch(planProgressProvider(churchId!)).value?[planId] ??
        const <int>{};
    final next = plan.nextDay(done);
    final read = plan.doneCount(done);
    final leads = mine!.role.leads;

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 48),
          children: [
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Back',
                    onPressed: () => churchBack(context),
                    icon: Icon(
                      PhosphorIconsLight.caretLeft,
                      size: 22,
                      color: c.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  if (leads) ...[
                    IconButton(
                      tooltip: 'Edit plan',
                      onPressed: () =>
                          context.push('/church/plans/edit?plan=$planId'),
                      icon: Icon(
                        PhosphorIconsLight.pencilSimple,
                        size: 22,
                        color: c.textPrimary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove plan',
                      onPressed: () => _remove(context, ref, c, plan),
                      icon: Icon(
                        PhosphorIconsLight.trash,
                        size: 22,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: LivingLight(
                palette: theme.palette,
                radius: 16,
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (plan.author == null
                              ? mine.church.name
                              : 'From ${plan.author}')
                          .toUpperCase(),
                      style: PulpitType.eyebrow(LivingLight.inkSoft),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      plan.title,
                      style: PulpitFonts.display(
                        fontSize: 32,
                        fontWeight: FontWeight.w300,
                        height: 1.1,
                        letterSpacing: -0.6,
                        color: LivingLight.ink,
                      ),
                    ),
                    if (plan.intro?.isNotEmpty == true) ...[
                      const SizedBox(height: 14),
                      Text(
                        plan.intro!,
                        style: PulpitFonts.inter(
                          fontSize: 15,
                          height: 1.55,
                          color: LivingLight.ink,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    PlanBar(
                      colors: c,
                      total: plan.days.length,
                      done: done,
                      off: LivingLight.ink.withValues(alpha: 0.2),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: next == null
                  ? Text(
                      'You’ve read every day. Open any of them again below.',
                      style: PulpitType.label(c),
                    )
                  : churchPrimaryButton(
                      c,
                      read == 0 ? 'Start Day $next' : 'Read Day $next',
                      () => context.push('/church/plans/$planId/day/$next'),
                    ),
            ),
            for (final (i, d) in plan.days.indexed)
              _DayRow(
                colors: c,
                number: i + 1,
                day: d,
                done: done.contains(i + 1),
                onTap: () => context.push('/church/plans/$planId/day/${i + 1}'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    PulpitColors c,
    ChurchPlan plan,
  ) async {
    final ok = await confirmRemove(
      context,
      c,
      title: 'Remove “${plan.title}”?',
      body:
          'It goes for everyone, along with the days they’ve read. This '
          'can’t be undone.',
      action: 'Remove Plan',
    );
    if (!ok) return;
    try {
      await planService.remove(plan);
      if (context.mounted) churchBack(context);
      ref.invalidate(plansProvider(plan.churchId));
    } catch (_) {
      if (context.mounted) {
        churchSnack(context, 'The plan is still there. Try again in a moment.');
      }
    }
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.colors,
    required this.number,
    required this.day,
    required this.done,
    required this.onTap,
  });

  final PulpitColors colors;
  final int number;
  final PlanDay day;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final titled = day.title?.isNotEmpty == true;
    return Semantics(
      button: true,
      label: 'Day $number, ${day.label}${done ? ', read' : ''}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            children: [
              SizedBox(
                width: 40,
                child: Text(
                  '$number',
                  style: PulpitFonts.display(
                    fontSize: 22,
                    fontWeight: FontWeight.w300,
                    color: done ? c.textSecondary : c.accent,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      day.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PulpitFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    if (titled) ...[
                      const SizedBox(height: 2),
                      Text(
                        day.passages.join(' · '),
                        style: PulpitType.caption(c),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                done
                    ? PhosphorIconsFill.checkCircle
                    : PhosphorIconsLight.circle,
                size: 24,
                color: done ? c.accent : c.border,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
