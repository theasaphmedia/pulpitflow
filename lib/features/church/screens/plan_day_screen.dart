import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/scripture_reference.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/scripture_model.dart';
import '../../../data/services/bible_api_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';

/// One day of a plan on one page: the scripture itself, then the pastor's
/// thought. Nothing to open, nothing to swipe through.
class PlanDayScreen extends ConsumerWidget {
  const PlanDayScreen({super.key, required this.planId, required this.day});

  final String planId;
  final int day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final church = ref.watch(myChurchProvider);
    final churchId = church.value?.church.id;
    final plans = churchId == null ? null : ref.watch(plansProvider(churchId));
    final plan = plans?.value?.where((p) => p.id == planId).firstOrNull;
    if (plan == null || day < 1 || day > plan.days.length) {
      if (plans?.isLoading ?? church.isLoading) {
        return Scaffold(
          backgroundColor: c.background,
          body: Center(child: CircularProgressIndicator(color: c.accent)),
        );
      }
      return ChurchNotice(
        colors: c,
        eyebrow: 'Reading plans',
        title: 'This reading isn’t',
        accent: 'here',
        body: 'Your pastor may have changed the plan.',
        action: 'See All Plans',
        onAction: () => context.pushReplacement('/church/plans'),
      );
    }

    final today = plan.days[day - 1];
    final done =
        ref.watch(planProgressProvider(churchId!)).value?[planId] ??
        const <int>{};
    final isDone = done.contains(day);
    final last = day == plan.days.length;
    final translation =
        ref.watch(profileProvider).value?.defaultTranslation ?? 'KJV';

    Future<void> finish() async {
      HapticFeedback.mediumImpact();
      final saving = ref
          .read(planProgressProvider(churchId).notifier)
          .setDone(plan, day, true);
      final messenger = ScaffoldMessenger.of(context);
      if (last) {
        churchBack(context);
      } else {
        context.pushReplacement('/church/plans/$planId/day/${day + 1}');
      }
      if (!await saving) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Day $day wasn’t saved as read. Check your connection, then '
              'mark it again.',
            ),
          ),
        );
      }
    }

    Future<void> undo() async {
      HapticFeedback.selectionClick();
      final ok = await ref
          .read(planProgressProvider(churchId).notifier)
          .setDone(plan, day, false);
      if (!ok && context.mounted) {
        churchSnack(context, 'That didn’t save. Try again in a moment.');
      }
    }

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          // Each day starts at the top, not where the last one was left.
          key: ValueKey(day),
          padding: const EdgeInsets.only(bottom: 48),
          children: [
            PulpitPageHeader(
              colors: c,
              eyebrow: 'Day $day of ${plan.days.length} · ${plan.title}',
              title: today.label,
              size: 32,
              onBack: () => churchBack(context),
            ),
            const SizedBox(height: 8),
            for (final p in today.passages)
              _Passage(
                key: ValueKey('$p $translation'),
                colors: c,
                reference: p,
                translation: translation,
              ),
            if (today.thought?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(height: 1, color: c.border),
                    const SizedBox(height: 22),
                    Text(
                      (plan.author == null
                              ? 'A thought for today'
                              : 'From ${plan.author}')
                          .toUpperCase(),
                      style: PulpitType.eyebrow(c.accent),
                    ),
                    const SizedBox(height: 10),
                    SelectableText(
                      today.thought!,
                      style: PulpitType.body(c).copyWith(height: 1.65),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 32, 20, 0),
              child: Column(
                children: [
                  churchPrimaryButton(
                    c,
                    isDone
                        ? last
                              ? 'Back to the Plan'
                              : 'Go to Day ${day + 1}'
                        : last
                        ? 'Finish the Plan'
                        : 'Done, Go to Day ${day + 1}',
                    isDone
                        ? () => last
                              ? churchBack(context)
                              : context.pushReplacement(
                                  '/church/plans/$planId/day/${day + 1}',
                                )
                        : finish,
                  ),
                  if (isDone) ...[
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: undo,
                      child: Text(
                        'Mark as Unread',
                        style: PulpitFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Passage extends StatefulWidget {
  const _Passage({
    super.key,
    required this.colors,
    required this.reference,
    required this.translation,
  });

  final PulpitColors colors;
  final String reference;
  final String translation;

  @override
  State<_Passage> createState() => _PassageState();
}

class _PassageState extends State<_Passage> {
  late Future<List<ScriptureVerse>> _verses = _load();

  Future<List<ScriptureVerse>> _load() async {
    final ref = parseScriptureRef(widget.reference);
    if (ref?.chapter == null) return const [];
    if (!ref!.hasVerses) {
      return scriptureService.getChapter(
        ref.book.name,
        ref.chapter!,
        widget.translation,
      );
    }
    final p = await scriptureService.getPassage(ref.label, widget.translation);
    return p?.verses ?? const [];
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.reference} · ${widget.translation}'.toUpperCase(),
            style: PulpitType.eyebrow(c.textSecondary),
          ),
          const SizedBox(height: 12),
          FutureBuilder(
            future: _verses,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return SizedBox(
                  height: 160,
                  child: Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.accent,
                    ),
                  ),
                );
              }
              final verses = snap.data ?? const <ScriptureVerse>[];
              if (verses.isEmpty) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.reference} didn’t load. Check your '
                      'connection, or read it in your own Bible.',
                      style: PulpitType.body(c),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => setState(() => _verses = _load()),
                      child: const Text('Try Again'),
                    ),
                  ],
                );
              }
              return SelectableText.rich(
                TextSpan(
                  children: [
                    for (final v in verses) ...[
                      if (verses.length > 1)
                        TextSpan(
                          text: '${v.verseNumber}\u00A0',
                          style: PulpitFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: c.accent,
                          ),
                        ),
                      TextSpan(text: '${v.text.trim()} '),
                    ],
                  ],
                ),
                style: PulpitFonts.scripture(
                  fontSize: 20,
                  height: 1.65,
                  color: c.textPrimary,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
