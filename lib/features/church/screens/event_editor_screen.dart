import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/event_model.dart';
import '../../../data/services/event_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import '../widgets/plan_gate.dart';

/// Add an event, or change one ([eventId]).
class EventEditorScreen extends ConsumerStatefulWidget {
  const EventEditorScreen({super.key, this.eventId});

  final String? eventId;

  @override
  ConsumerState<EventEditorScreen> createState() => _EventEditorScreenState();
}

class _EventEditorScreenState extends ConsumerState<EventEditorScreen> {
  final _title = TextEditingController();
  final _place = TextEditingController();
  final _about = TextEditingController();
  final _limit = TextEditingController();
  DateTime? _day;
  TimeOfDay? _time;
  bool _signUp = true;
  bool _filled = false;
  bool _saving = false;
  bool _changed = false;
  final _errors = <String, String>{};

  @override
  void dispose() {
    for (final t in [_title, _place, _about, _limit]) {
      t.dispose();
    }
    super.dispose();
  }

  bool _fill(String churchId) {
    if (_filled) return true;
    if (widget.eventId != null) {
      final e = ref
          .watch(eventsProvider(churchId))
          .value
          ?.where((e) => e.id == widget.eventId)
          .firstOrNull;
      if (e == null) return false;
      _title.text = e.title;
      _place.text = e.place ?? '';
      _about.text = e.about ?? '';
      _limit.text = e.capacity?.toString() ?? '';
      _day = DateUtils.dateOnly(e.startsAt);
      _time = TimeOfDay.fromDateTime(e.startsAt);
      _signUp = e.registration;
    }
    return _filled = true;
  }

  void _touched([String? _]) {
    if (!_changed || _errors.isNotEmpty) {
      setState(() {
        _changed = true;
        _errors.clear();
      });
    }
  }

  Future<void> _pickDay() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _day ?? today,
      firstDate: _day != null && _day!.isBefore(today) ? _day! : today,
      lastDate: DateTime(today.year + 3, 12, 31),
    );
    if (picked == null || !mounted) return;
    _touched();
    setState(() => _day = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 10, minute: 0),
    );
    if (picked == null || !mounted) return;
    _touched();
    setState(() => _time = picked);
  }

  Future<void> _save(String churchId) async {
    final day = _day;
    final time = _time;
    final starts = day == null || time == null
        ? null
        : DateTime(day.year, day.month, day.day, time.hour, time.minute);
    final limit = int.tryParse(_limit.text.trim());
    setState(() {
      _errors.clear();
      if (_title.text.trim().length < 2) {
        _errors['title'] = 'Give the event a name.';
      }
      if (starts == null) {
        _errors['when'] = 'Choose the day and the time.';
      } else if (widget.eventId == null && starts.isBefore(DateTime.now())) {
        _errors['when'] = 'That time has passed. Choose a later one.';
      }
      if (_signUp &&
          _limit.text.trim().isNotEmpty &&
          (limit == null || limit < 1 || limit > 100000)) {
        _errors['limit'] = 'Enter a number, or leave it empty for no limit.';
      }
    });
    if (_errors.isNotEmpty) return;

    HapticFeedback.mediumImpact();
    setState(() => _saving = true);
    try {
      await eventService.save(
        ChurchEvent(
          id: widget.eventId,
          churchId: churchId,
          title: _title.text.trim(),
          startsAt: starts!,
          place: _place.text.trim(),
          about: _about.text.trim(),
          registration: _signUp,
          capacity: _signUp ? limit : null,
        ),
      );
      ref.invalidate(eventsProvider(churchId));
      if (!mounted) return;
      setState(() => _changed = false);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      churchSnack(
        context,
        widget.eventId == null
            ? 'Your church can see it now.'
            : 'Changes saved.',
      );
      context.canPop() ? context.pop() : context.go('/church/events');
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors['save'] =
            'The event wasn’t saved. Check your connection, then try again.';
      });
    }
  }

  Future<void> _leave(PulpitColors c) async {
    final ok = await confirmRemove(
      context,
      c,
      title: 'Leave without saving?',
      body: 'What you’ve written about this event will be lost.',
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
        eyebrow: 'Events',
        title: 'Events come from your church’s',
        accent: 'leaders',
        body: 'Ask your lead pastor or a preacher to add this one.',
        action: 'See All Events',
        onAction: () => context.pushReplacement('/church/events'),
      );
    }
    final churchId = mine.church.id;
    // Not once they've started: the save says so then, and keeps their work.
    if (widget.eventId == null && !_changed && !watchPlan(ref, churchId)) {
      return planEndedPage(context, c, eyebrow: 'Events', needed: 'add events');
    }
    if (!_fill(churchId)) {
      if (ref.watch(eventsProvider(churchId)).isLoading) return _waiting(c);
      return ChurchNotice(
        colors: c,
        eyebrow: 'Events',
        title: 'This event isn’t',
        accent: 'here',
        body: 'It may have been taken down, or your connection dropped.',
        action: 'See All Events',
        onAction: () => context.pushReplacement('/church/events'),
      );
    }
    final editing = widget.eventId != null;
    final locale = Localizations.localeOf(context).toString();
    Widget error(String key) => _errors[key] == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _errors[key]!,
                style: PulpitFonts.inter(fontSize: 13, color: c.error),
              ),
            ),
          );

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
                  eyebrow: editing ? 'Edit event' : 'New event',
                  title: editing ? 'Change the' : 'What’s',
                  accent: editing ? 'details' : 'coming up?',
                  subtitle: editing
                      ? 'Tell people who’ve saved a place if the day or the '
                            'time moves.'
                      : 'Everyone in your church will see it.',
                  onBack: () => Navigator.maybePop(context),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      churchFieldLabel(c, 'EVENT NAME'),
                      churchTextField(
                        c,
                        _title,
                        'e.g. Prayer Breakfast',
                        error: _errors['title'],
                        onChanged: _touched,
                        maxLength: 100,
                        capitalization: TextCapitalization.words,
                      ),
                      const SizedBox(height: 18),
                      churchFieldLabel(c, 'WHEN'),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: _Pick(
                              colors: c,
                              icon: PhosphorIconsLight.calendarBlank,
                              text: _day == null
                                  ? 'Choose a day'
                                  : DateFormat.yMMMEd(locale).format(_day!),
                              chosen: _day != null,
                              onTap: _pickDay,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: _Pick(
                              colors: c,
                              icon: PhosphorIconsLight.clock,
                              text: _time?.format(context) ?? 'Time',
                              chosen: _time != null,
                              onTap: _pickTime,
                            ),
                          ),
                        ],
                      ),
                      error('when'),
                      const SizedBox(height: 18),
                      churchFieldLabel(c, 'WHERE'),
                      churchTextField(
                        c,
                        _place,
                        'Main Auditorium',
                        onChanged: _touched,
                        maxLines: 2,
                        maxLength: 200,
                        capitalization: TextCapitalization.words,
                      ),
                      const SizedBox(height: 18),
                      churchFieldLabel(c, 'ABOUT IT (OPTIONAL)'),
                      churchTextField(
                        c,
                        _about,
                        'What to expect, what to bring, who it’s for',
                        onChanged: _touched,
                        maxLines: 6,
                        maxLength: 1000,
                        capitalization: TextCapitalization.sentences,
                      ),
                      const SizedBox(height: 14),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _signUp,
                        activeTrackColor: c.accent,
                        onChanged: (v) {
                          _touched();
                          setState(() => _signUp = v);
                        },
                        title: Text(
                          'Ask people to save a place',
                          style: PulpitFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'You get their names and phone numbers to follow up.',
                          style: PulpitType.caption(c),
                        ),
                      ),
                      if (_signUp) ...[
                        const SizedBox(height: 12),
                        churchFieldLabel(c, 'MOST PEOPLE (OPTIONAL)'),
                        churchTextField(
                          c,
                          _limit,
                          'No limit',
                          error: _errors['limit'],
                          onChanged: _touched,
                          maxLength: 6,
                          keyboardType: TextInputType.number,
                          autocorrect: false,
                        ),
                      ],
                      error('save'),
                      const SizedBox(height: 28),
                      churchPrimaryButton(
                        c,
                        editing ? 'Save Changes' : 'Tell My Church',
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
}

class _Pick extends StatelessWidget {
  const _Pick({
    required this.colors,
    required this.icon,
    required this.text,
    required this.chosen,
    required this.onTap,
  });

  final PulpitColors colors;
  final IconData icon;
  final String text;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Semantics(
      button: true,
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            child: Row(
              children: [
                Icon(icon, size: 20, color: c.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PulpitFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: chosen ? c.textPrimary : c.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
