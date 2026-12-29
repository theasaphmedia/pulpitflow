import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/event_model.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import '../widgets/plan_gate.dart';

/// "Sat, Jan 3, 8:00 AM", in the reader's own language and clock.
String eventWhen(BuildContext context, DateTime at) => DateFormat.MMMEd(
  Localizations.localeOf(context).toString(),
).add_jm().format(at);

/// What a member needs to know about places, in a few words.
String eventStatus(ChurchEvent e, int taken, {required bool going}) {
  if (going) return 'You’re going';
  if (e.started) return 'Past';
  if (!e.registration) return 'Just come';
  final left = e.left(taken);
  if (left == null) return 'Open to all';
  if (left == 0) return 'Full';
  return left == 1 ? '1 place left' : '$left places left';
}

/// What's coming up in the church, and what has just been.
class EventsScreen extends ConsumerWidget {
  const EventsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final church = ref.watch(myChurchProvider);
    final mine = church.value;
    if (mine == null) {
      return church.isLoading
          ? Scaffold(
              backgroundColor: c.background,
              body: Center(child: CircularProgressIndicator(color: c.accent)),
            )
          : ChurchNotice.join(
              context,
              c,
              eyebrow: 'Events',
              body:
                  'Your church’s events appear here once you join, and you '
                  'can save your place in them.',
            );
    }
    final id = mine.church.id;
    final events = ref.watch(eventsProvider(id));
    final places = ref.watch(eventPlacesProvider(id)).value ?? const {};
    final going = ref.watch(myEventsProvider(id)).value ?? const {};
    final leads = mine.role.leads;

    Widget card(ChurchEvent e) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: _EventCard(
        colors: c,
        event: e,
        status: eventStatus(
          e,
          places[e.id] ?? 0,
          going: going.containsKey(e.id) && !e.started,
        ),
        strong: going.containsKey(e.id) && !e.started,
      ),
    );

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: c.accent,
          onRefresh: () {
            ref
              ..invalidate(eventPlacesProvider(id))
              ..invalidate(myEventsProvider(id));
            return ref.refresh(eventsProvider(id).future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              PulpitPageHeader(
                colors: c,
                eyebrow: 'Events · ${mine.church.name}',
                title: 'Be',
                accent: 'together',
                subtitle: leads
                    ? 'Tell your church what’s coming and see who’s joining.'
                    : 'See what’s coming up and save your place.',
                onBack: () => churchBack(context),
              ),
              const SizedBox(height: 20),
              if (leads)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: PlanGate(
                    colors: c,
                    mine: mine,
                    needed: 'add events',
                    child: churchPrimaryButton(
                      c,
                      'Add an Event',
                      () => context.push('/church/events/edit'),
                    ),
                  ),
                ),
              ...events.when(
                loading: () => [
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (_, _) => [
                  _note(
                    c,
                    'The events didn’t load. Check your connection, then '
                    'pull down to try again.',
                  ),
                ],
                data: (list) {
                  final next = list.where((e) => !e.started).toList();
                  final past = list.where((e) => e.started).toList().reversed;
                  return [
                    if (next.isEmpty)
                      _note(
                        c,
                        leads
                            ? 'Nothing planned yet. Add your next event and '
                                  'your church sees it straight away.'
                            : 'Nothing planned just now. New events appear '
                                  'here.',
                      ),
                    for (final e in next) card(e),
                    if (past.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                        child: Text(
                          'RECENT',
                          style: PulpitType.eyebrow(c.textSecondary),
                        ),
                      ),
                      for (final e in past) card(e),
                    ],
                  ];
                },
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
}

class _EventCard extends StatelessWidget {
  const _EventCard({
    required this.colors,
    required this.event,
    required this.status,
    required this.strong,
  });

  final PulpitColors colors;
  final ChurchEvent event;
  final String status;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final locale = Localizations.localeOf(context).toString();
    final ink = event.started ? c.textSecondary : c.textPrimary;
    return ChurchCard(
      colors: c,
      onTap: () {
        HapticFeedback.selectionClick();
        context.push('/church/events/${event.id}');
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: SizedBox(
              width: 58,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    DateFormat.d(locale).format(event.startsAt),
                    style: PulpitFonts.display(
                      fontSize: 36,
                      fontWeight: FontWeight.w300,
                      height: 1,
                      color: event.started ? c.textSecondary : c.accent,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    DateFormat.MMM(locale).format(event.startsAt).toUpperCase(),
                    style: PulpitType.eyebrow(c.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitType.title(c, size: 18).copyWith(color: ink),
                ),
                const SizedBox(height: 6),
                Text(
                  eventWhen(context, event.startsAt),
                  style: PulpitType.label(c),
                ),
                if (event.place?.isNotEmpty == true)
                  Text(
                    event.place!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PulpitType.label(c),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (strong) ...[
                      Icon(
                        PhosphorIconsFill.checkCircle,
                        size: 16,
                        color: c.accent,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      status,
                      style: PulpitFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: strong ? c.accent : c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
