import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/plan_model.dart';
import '../../../data/services/plan_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/sermon_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import '../widgets/plan_gate.dart';

/// Where a pastor checks a plan drafted from a sermon ([sermonId]), writes
/// one from nothing, or changes one already shared ([planId]).
class PlanEditorScreen extends ConsumerStatefulWidget {
  const PlanEditorScreen({super.key, this.sermonId, this.planId});

  final String? sermonId;
  final String? planId;

  @override
  ConsumerState<PlanEditorScreen> createState() => _PlanEditorScreenState();
}

class _DayFields {
  _DayFields([PlanDay day = const PlanDay()])
    : title = TextEditingController(text: day.title),
      passages = TextEditingController(text: day.passages.join('; ')),
      thought = TextEditingController(text: day.thought);

  final TextEditingController title;
  final TextEditingController passages;
  final TextEditingController thought;
  final box = GlobalKey();
  String? error;

  void dispose() {
    title.dispose();
    passages.dispose();
    thought.dispose();
  }
}

class _PlanEditorScreenState extends ConsumerState<PlanEditorScreen> {
  final _title = TextEditingController();
  final _intro = TextEditingController();
  final _days = <_DayFields>[];
  final _titleBox = GlobalKey();
  bool _filled = false;
  bool _saving = false;
  bool _changed = false;
  String? _titleError;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _intro.dispose();
    for (final d in _days) {
      d.dispose();
    }
    super.dispose();
  }

  /// Fills the form once what it starts from has loaded. Returns false while
  /// that is still on its way.
  bool _fill(String churchId) {
    if (_filled) return true;
    if (widget.planId != null) {
      final plan = ref
          .watch(plansProvider(churchId))
          .value
          ?.where((p) => p.id == widget.planId)
          .firstOrNull;
      if (plan == null) return false;
      _title.text = plan.title;
      _intro.text = plan.intro ?? '';
      _days.addAll(plan.days.map(_DayFields.new));
    } else if (widget.sermonId != null) {
      final sermons = ref.watch(sermonProvider);
      if (sermons.value == null) return false;
      final sermon = sermons.value!
          .where((s) => s.id == widget.sermonId)
          .firstOrNull;
      if (sermon != null) {
        final t = sermon.title.trim();
        _title.text = t.length > 100 ? t.substring(0, 100) : t;
        _days.addAll(planDaysFromSermon(sermon).map(_DayFields.new));
        _changed = true;
      }
    }
    if (_days.isEmpty) _days.add(_DayFields());
    _filled = true;
    return true;
  }

  void _touched([String? _]) {
    if (!_changed) setState(() => _changed = true);
  }

  void _show(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = key.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.1,
          duration: MediaQuery.disableAnimationsOf(ctx)
              ? Duration.zero
              : PulpitMotion.slow,
        );
      }
    });
  }

  Future<void> _save(String churchId) async {
    GlobalKey? wrong;
    final days = <PlanDay>[];
    setState(() {
      _error = null;
      _titleError = _title.text.trim().length < 2
          ? 'Give the plan a name.'
          : null;
      if (_titleError != null) wrong = _titleBox;
      for (final d in _days) {
        final typed = parsePassages(d.passages.text);
        d.error = typed.bad.isNotEmpty
            ? 'We couldn’t find “${typed.bad.first}”. Write it like Romans '
                  '8:1-4.'
            : typed.passages.isEmpty
            ? 'Add something to read, like Psalm 23.'
            : null;
        if (d.error != null) wrong ??= d.box;
        days.add(
          PlanDay(
            title: d.title.text.trim(),
            passages: typed.passages,
            thought: d.thought.text.trim(),
          ),
        );
      }
    });
    if (wrong != null) return _show(wrong!);

    HapticFeedback.mediumImpact();
    setState(() => _saving = true);
    try {
      await planService.save(
        ChurchPlan(
          id: widget.planId,
          churchId: churchId,
          title: _title.text.trim(),
          intro: _intro.text.trim(),
          author: _author,
          days: days,
        ),
      );
      ref.invalidate(plansProvider(churchId));
      if (!mounted) return;
      setState(() => _changed = false);
      // Let PopScope see there is nothing left to lose.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      churchSnack(
        context,
        widget.planId == null
            ? 'Your church can read it now.'
            : 'Changes saved.',
      );
      context.canPop() ? context.pop() : context.go('/church/plans');
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            'The plan wasn’t saved. Check your connection, then try again. '
            'Nothing you typed is lost.';
      });
    }
  }

  String? get _author {
    if (widget.planId != null) {
      final id = ref.read(myChurchProvider).value?.church.id;
      return id == null
          ? null
          : ref
                .read(plansProvider(id))
                .value
                ?.where((p) => p.id == widget.planId)
                .firstOrNull
                ?.author;
    }
    final name = ref.read(profileProvider).value?.displayName.trim() ?? '';
    return name.isEmpty
        ? null
        : name.length > 120
        ? name.substring(0, 120)
        : name;
  }

  Future<void> _leave(PulpitColors c) async {
    final ok = await confirmRemove(
      context,
      c,
      title: 'Leave without saving?',
      body: 'What you’ve written in this plan will be lost.',
      action: 'Leave',
    );
    if (!ok || !mounted) return;
    setState(() => _changed = false);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) churchBack(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final church = ref.watch(myChurchProvider);
    final mine = church.value;
    if (mine == null || !mine.role.leads) {
      if (church.isLoading) return _waiting(c);
      return ChurchNotice(
        colors: c,
        eyebrow: 'Reading plans',
        title: 'Plans come from your church’s',
        accent: 'leaders',
        body: mine == null
            ? 'Set up your church, or join it, before you share a plan.'
            : 'Ask your lead pastor to make you a preacher if you should be '
                  'writing plans.',
        action: 'Go to My Church',
        onAction: () => context.pushReplacement('/church'),
      );
    }
    final churchId = mine.church.id;
    // Not once they've started: the save says so then, and keeps their work.
    if (widget.planId == null && !_changed && !watchPlan(ref, churchId)) {
      return planEndedPage(
        context,
        c,
        eyebrow: 'Reading plans',
        needed: 'make reading plans',
      );
    }
    if (!_fill(churchId)) {
      final plans = widget.planId == null
          ? null
          : ref.watch(plansProvider(churchId));
      if (plans == null || plans.isLoading) return _waiting(c);
      return ChurchNotice(
        colors: c,
        eyebrow: 'Reading plans',
        title: 'This plan isn’t',
        accent: 'here',
        body: 'It may have been removed, or your connection dropped.',
        action: 'See All Plans',
        onAction: () => context.pushReplacement('/church/plans'),
      );
    }
    final editing = widget.planId != null;
    final fromSermon = widget.sermonId != null;

    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_saving) _leave(c);
      },
      child: Scaffold(
        backgroundColor: c.background,
        body: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PulpitPageHeader(
                  colors: c,
                  eyebrow: editing ? 'Edit plan' : 'New reading plan',
                  title: editing ? 'Change your' : 'Make it',
                  accent: editing ? 'plan' : 'yours',
                  subtitle: fromSermon
                      ? 'We drafted this from your sermon. Read each day and '
                            'change what you like before you share it.'
                      : 'Each day is something to read and a short thought '
                            'from you.',
                  onBack: () => Navigator.maybePop(context),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      KeyedSubtree(
                        key: _titleBox,
                        child: churchFieldLabel(c, 'PLAN NAME'),
                      ),
                      churchTextField(
                        c,
                        _title,
                        'e.g. Hope That Holds',
                        error: _titleError,
                        onChanged: _touched,
                        maxLength: 100,
                        capitalization: TextCapitalization.words,
                      ),
                      const SizedBox(height: 18),
                      churchFieldLabel(c, 'A WORD TO BEGIN (OPTIONAL)'),
                      churchTextField(
                        c,
                        _intro,
                        'Why you want your church to read this',
                        onChanged: _touched,
                        maxLines: 5,
                        maxLength: 600,
                        capitalization: TextCapitalization.sentences,
                      ),
                      const SizedBox(height: 28),
                      for (final (i, d) in _days.indexed) _dayCard(c, i, d),
                      if (_days.length < ChurchPlan.maxDays)
                        churchSecondaryButton(c, 'Add a Day', () {
                          final d = _DayFields();
                          setState(() {
                            _days.add(d);
                            _changed = true;
                          });
                          _show(d.box);
                        }),
                      if (_error != null) ...[
                        const SizedBox(height: 18),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            style: PulpitFonts.inter(
                              fontSize: 14,
                              color: c.error,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      churchPrimaryButton(
                        c,
                        editing ? 'Save Changes' : 'Share With My Church',
                        () => _save(churchId),
                        busy: _saving,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _waiting(PulpitColors c) => Scaffold(
    backgroundColor: c.background,
    body: Center(child: CircularProgressIndicator(color: c.accent)),
  );

  Widget _dayCard(PulpitColors c, int i, _DayFields d) {
    Widget tool(String tip, IconData icon, VoidCallback? onTap) => IconButton(
      tooltip: tip,
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      color: c.textSecondary,
      disabledColor: c.border,
    );
    void move(int to) => setState(() {
      _days.insert(to, _days.removeAt(i));
      _changed = true;
    });

    return Container(
      key: d.box,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'DAY ${i + 1}',
                  style: PulpitType.eyebrow(c.accent),
                ),
              ),
              tool(
                'Move day ${i + 1} up',
                PhosphorIconsLight.arrowUp,
                i == 0 ? null : () => move(i - 1),
              ),
              tool(
                'Move day ${i + 1} down',
                PhosphorIconsLight.arrowDown,
                i == _days.length - 1 ? null : () => move(i + 1),
              ),
              tool(
                'Remove day ${i + 1}',
                PhosphorIconsLight.trash,
                _days.length == 1 ? null : () => _removeDay(i),
              ),
            ],
          ),
          churchFieldLabel(c, 'READ'),
          churchTextField(
            c,
            d.passages,
            'Romans 8:1-4; Psalm 23',
            error: d.error,
            onChanged: _touched,
            maxLines: 2,
            maxLength: 200,
            capitalization: TextCapitalization.words,
            autocorrect: false,
          ),
          const SizedBox(height: 14),
          churchFieldLabel(c, 'NAME FOR THE DAY (OPTIONAL)'),
          churchTextField(
            c,
            d.title,
            'No condemnation',
            onChanged: _touched,
            maxLength: 80,
            capitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: 14),
          churchFieldLabel(c, 'YOUR THOUGHT (OPTIONAL)'),
          churchTextField(
            c,
            d.thought,
            'A few lines to think and pray about',
            onChanged: _touched,
            maxLines: 10,
            maxLength: 1500,
            capitalization: TextCapitalization.sentences,
          ),
        ],
      ),
    );
  }

  void _removeDay(int i) {
    HapticFeedback.selectionClick();
    final d = _days[i];
    setState(() {
      _days.removeAt(i);
      _changed = true;
    });
    var kept = false;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Day ${i + 1} removed.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              if (!mounted) return;
              kept = true;
              setState(() => _days.insert(i.clamp(0, _days.length), d));
            },
          ),
        ),
      ).closed.then((_) {
        if (!kept) d.dispose();
      });
  }
}
