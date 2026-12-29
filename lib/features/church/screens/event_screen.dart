import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/share_origin.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/event_model.dart';
import '../../../data/services/event_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import 'events_screen.dart';

/// One event: what it is, saving a place, and for leaders, who is coming.
class EventScreen extends ConsumerWidget {
  const EventScreen({super.key, required this.eventId});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final c = PulpitColors.of(theme);
    final church = ref.watch(myChurchProvider);
    final mine = church.value;
    final id = mine?.church.id;
    final events = id == null ? null : ref.watch(eventsProvider(id));
    final event = events?.value?.where((e) => e.id == eventId).firstOrNull;
    if (event == null) {
      if (events?.isLoading ?? church.isLoading) {
        return Scaffold(
          backgroundColor: c.background,
          body: Center(child: CircularProgressIndicator(color: c.accent)),
        );
      }
      return ChurchNotice(
        colors: c,
        eyebrow: 'Events',
        title: 'This event isn’t',
        accent: 'here',
        body:
            'It may have been taken down, or your connection dropped before '
            'it loaded.',
        action: 'See All Events',
        onAction: () => context.pushReplacement('/church/events'),
      );
    }
    final taken = ref.watch(eventPlacesProvider(id!)).value?[eventId] ?? 0;
    final myPlaces = ref.watch(myEventsProvider(id));
    final me = myPlaces.value?[eventId];
    final leads = mine!.role.leads;
    final full = event.left(taken) == 0;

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
                  IconButton(
                    tooltip: 'Share event',
                    onPressed: () => Share.share(
                      [
                        event.title,
                        eventWhen(context, event.startsAt),
                        if (event.place?.isNotEmpty == true) event.place!,
                        mine.church.name,
                      ].join('\n'),
                      subject: event.title,
                      sharePositionOrigin: shareOrigin(),
                    ),
                    icon: Icon(
                      PhosphorIconsLight.shareNetwork,
                      size: 22,
                      color: c.textPrimary,
                    ),
                  ),
                  if (leads) ...[
                    IconButton(
                      tooltip: 'Edit event',
                      onPressed: () =>
                          context.push('/church/events/edit?event=$eventId'),
                      icon: Icon(
                        PhosphorIconsLight.pencilSimple,
                        size: 22,
                        color: c.textPrimary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove event',
                      onPressed: () => _remove(context, ref, c, event),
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
                      eventWhen(context, event.startsAt).toUpperCase(),
                      style: PulpitType.eyebrow(LivingLight.inkSoft),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      event.title,
                      style: PulpitFonts.display(
                        fontSize: 32,
                        fontWeight: FontWeight.w300,
                        height: 1.1,
                        letterSpacing: -0.6,
                        color: LivingLight.ink,
                      ),
                    ),
                    if (event.place?.isNotEmpty == true) ...[
                      const SizedBox(height: 14),
                      Text(
                        event.place!,
                        style: PulpitFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.5,
                          color: LivingLight.tones(theme.palette).glow,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (event.about?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Text(event.about!, style: PulpitType.body(c)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: _place(context, ref, c, event, me, full, taken),
            ),
            if (leads && event.registration)
              _Guests(colors: c, event: event, title: event.title),
          ],
        ),
      ),
    );
  }

  Widget _place(
    BuildContext context,
    WidgetRef ref,
    PulpitColors c,
    ChurchEvent event,
    EventPerson? me,
    bool full,
    int taken,
  ) {
    void open() => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _JoinSheet(colors: c, event: event, me: me),
    );

    if (event.started) {
      return Text('This event has begun.', style: PulpitType.label(c));
    }
    if (!event.registration) {
      return Text(
        'You don’t need to sign up. Just come.',
        style: PulpitType.body(c).copyWith(fontWeight: FontWeight.w600),
      );
    }
    if (me != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(PhosphorIconsFill.checkCircle, size: 24, color: c.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  me.party == 1
                      ? 'Your place is saved'
                      : 'Places saved for ${me.party}',
                  style: PulpitType.title(c, size: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          churchSecondaryButton(c, 'Change or Cancel', open),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eventStatus(event, taken, going: false),
          style: PulpitType.eyebrow(
            full ? c.textSecondary : c.accent,
          ).copyWith(fontSize: 13, letterSpacing: 0.2),
        ),
        const SizedBox(height: 12),
        if (full)
          Text(
            'Every place is taken. If someone cancels, it opens up here.',
            style: PulpitType.label(c),
          )
        else
          churchPrimaryButton(c, 'Save My Place', open),
      ],
    );
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    PulpitColors c,
    ChurchEvent event,
  ) async {
    final ok = await confirmRemove(
      context,
      c,
      title: 'Remove “${event.title}”?',
      body:
          'It goes for everyone, along with the list of who’s coming. This '
          'can’t be undone.',
      action: 'Remove Event',
    );
    if (!ok) return;
    try {
      await eventService.remove(event);
      if (context.mounted) churchBack(context);
      ref.invalidate(eventsProvider(event.churchId));
    } catch (_) {
      if (context.mounted) {
        churchSnack(
          context,
          'The event is still there. Try again in a moment.',
        );
      }
    }
  }
}

// ── Saving a place ───────────────────────────────────────────────────────────

class _JoinSheet extends ConsumerStatefulWidget {
  const _JoinSheet({required this.colors, required this.event, this.me});

  final PulpitColors colors;
  final ChurchEvent event;
  final EventPerson? me;

  @override
  ConsumerState<_JoinSheet> createState() => _JoinSheetState();
}

class _JoinSheetState extends ConsumerState<_JoinSheet> {
  late final _name = TextEditingController(
    text: widget.me?.name ?? ref.read(profileProvider).value?.fullName?.trim(),
  );
  late final _phone = TextEditingController(text: widget.me?.phone);
  late int _party = widget.me?.party ?? 1;
  String? _nameError;
  String? _phoneError;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _refresh() {
    final id = widget.event.churchId;
    ref
      ..invalidate(myEventsProvider(id))
      ..invalidate(eventPlacesProvider(id))
      ..invalidate(eventPeopleProvider(widget.event.id!));
  }

  Future<void> _save() async {
    setState(() {
      _error = null;
      _nameError = _name.text.trim().length < 2 ? 'Enter your name.' : null;
      _phoneError = isPhone(_phone.text)
          ? null
          : 'Enter a phone number, like 0801 234 5678.';
    });
    if (_nameError != null || _phoneError != null) return;
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    try {
      final result = await eventService.join(
        widget.event,
        name: _name.text,
        phone: _phone.text,
        party: _party,
      );
      if (!mounted) return;
      _refresh();
      if (result == JoinResult.joined) return Navigator.pop(context);
      setState(() {
        _busy = false;
        _error = result == JoinResult.full
            ? 'There aren’t enough places left for $_party. Try a smaller '
                  'number.'
            : 'This event has closed to new names.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            'Your place wasn’t saved. Check your connection, then try again.';
      });
    }
  }

  Future<void> _cancel() async {
    setState(() => _busy = true);
    try {
      await eventService.leave(widget.event);
      if (!mounted) return;
      _refresh();
      Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Your place is still saved. Try again in a moment.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    Widget step(String tip, IconData icon, int to) => IconButton.outlined(
      tooltip: tip,
      onPressed: to < 1 || to > 10
          ? null
          : () {
              HapticFeedback.selectionClick();
              setState(() => _party = to);
            },
      style: IconButton.styleFrom(
        fixedSize: const Size(48, 48),
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        foregroundColor: c.textPrimary,
      ),
      icon: Icon(icon, size: 18),
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        24,
        20,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.me == null ? 'Save your place' : 'Your place',
            style: PulpitType.title(c),
          ),
          const SizedBox(height: 6),
          Text(
            'Your church’s leaders will see your name and number. Nobody '
            'else will.',
            style: PulpitType.label(c),
          ),
          const SizedBox(height: 20),
          churchFieldLabel(c, 'YOUR NAME'),
          churchTextField(
            c,
            _name,
            'First and last name',
            error: _nameError,
            maxLength: 120,
            capitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
          ),
          const SizedBox(height: 16),
          churchFieldLabel(c, 'PHONE NUMBER'),
          churchTextField(
            c,
            _phone,
            '0801 234 5678',
            error: _phoneError,
            maxLength: 24,
            keyboardType: TextInputType.phone,
            autocorrect: false,
            autofillHints: const [AutofillHints.telephoneNumber],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'HOW MANY ARE COMING',
                      style: PulpitType.eyebrow(c.textSecondary),
                    ),
                    const SizedBox(height: 2),
                    Text('Count yourself too', style: PulpitType.caption(c)),
                  ],
                ),
              ),
              step('One fewer', PhosphorIconsLight.minus, _party - 1),
              Semantics(
                liveRegion: true,
                child: SizedBox(
                  width: 48,
                  child: Text(
                    '$_party',
                    textAlign: TextAlign.center,
                    style: PulpitFonts.display(
                      fontSize: 22,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ),
              step('One more', PhosphorIconsLight.plus, _party + 1),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: PulpitFonts.inter(fontSize: 14, color: c.error),
              ),
            ),
          ],
          const SizedBox(height: 24),
          churchPrimaryButton(
            c,
            widget.me == null ? 'Save My Place' : 'Save Changes',
            _save,
            busy: _busy,
          ),
          if (widget.me != null) ...[
            const SizedBox(height: 6),
            Center(
              child: TextButton(
                onPressed: _busy ? null : _cancel,
                style: TextButton.styleFrom(foregroundColor: c.error),
                child: const Text('I Can’t Come Any More'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Who is coming (leaders) ──────────────────────────────────────────────────

class _Guests extends ConsumerWidget {
  const _Guests({
    required this.colors,
    required this.event,
    required this.title,
  });

  final PulpitColors colors;
  final ChurchEvent event;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = colors;
    final people = ref.watch(eventPeopleProvider(event.id!));
    final list = people.value ?? const <EventPerson>[];
    final coming = list.fold(0, (a, p) => a + p.party);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 36, 8, 0),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    list.isEmpty ? 'Who’s coming' : 'Who’s coming · $coming',
                    style: PulpitType.title(c, size: 20),
                  ),
                ),
                if (list.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => _export(context, list),
                    style: TextButton.styleFrom(foregroundColor: c.accent),
                    icon: const Icon(
                      PhosphorIconsLight.downloadSimple,
                      size: 18,
                    ),
                    label: const Text('Save List'),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            people.hasError
                ? 'The list didn’t load. Go back and open the event again.'
                : people.value == null
                ? 'Loading the list…'
                : list.isEmpty
                ? 'Names appear here as people save their places.'
                : 'Only you and your church’s other leaders can see this.',
            style: PulpitType.label(c),
          ),
        ),
        const SizedBox(height: 8),
        // Built as they scroll into view, since a big event has hundreds.
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: list.length,
          itemBuilder: (context, i) {
            final p = list[i];
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
              child: Row(
                children: [
                  PersonInitial(colors: c, name: p.name),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PulpitFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          p.party == 1
                              ? p.phone
                              : '${p.phone} · ${p.party} coming',
                          style: PulpitType.caption(c),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Call ${p.name}',
                    onPressed: () => _call(context, p),
                    icon: Icon(
                      PhosphorIconsLight.phone,
                      size: 22,
                      color: c.accent,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Future<void> _call(BuildContext context, EventPerson p) async {
    final number = p.phone.replaceAll(RegExp(r'[^0-9+]'), '');
    var ok = false;
    try {
      ok = await launchUrl(Uri(scheme: 'tel', path: number));
    } catch (_) {}
    if (ok || !context.mounted) return;
    await Clipboard.setData(ClipboardData(text: p.phone));
    if (context.mounted) churchSnack(context, '${p.phone} copied.');
  }

  Future<void> _export(BuildContext context, List<EventPerson> list) async {
    final name =
        '${title.replaceAll(RegExp(r'[^\w ]+'), '').trim().replaceAll(' ', '-')}'
        '-guests.csv';
    // The mark at the front tells Excel the names are UTF-8.
    final bytes = Uint8List.fromList([
      0xEF,
      0xBB,
      0xBF,
      ...utf8.encode(eventPeopleCsv(list)),
    ]);
    try {
      await Share.shareXFiles(
        [XFile.fromData(bytes, mimeType: 'text/csv', name: name)],
        fileNameOverrides: [name],
        sharePositionOrigin: shareOrigin(),
      );
    } catch (_) {
      if (context.mounted) {
        churchSnack(context, 'The list wasn’t saved. Try again in a moment.');
      }
    }
  }
}
