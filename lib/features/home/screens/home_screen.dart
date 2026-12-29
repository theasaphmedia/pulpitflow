import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/share_origin.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/models/scripture_model.dart';
import '../../../data/models/sermon_model.dart';
import '../../../data/services/bible_api_service.dart';
import '../../../data/services/live_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/notification_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/sermon_provider.dart';
import '../../../shared/state/days_with_god_provider.dart';
import '../../../shared/state/rhythm_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../../../shared/widgets/wide_layout.dart';
import '../../church/widgets/live_now_card.dart';
import '../widgets/church_next.dart';

/// The pastor's Studio: the app's landing screen.
///
/// Order, top to bottom:
/// 1. An editorial greeting: big light type, the name in gold italic.
/// 2. This week, with a gold dot on each day met with God.
/// 3. Your day with God: Morning Word, Midday Prayer, Night Watch.
/// 4. Today's verse, set like Scripture rather than like a notification.
/// 5. The sermon that matters now, with Start Preaching one tap away.
/// 6. Quick actions (the tab bar is hidden on Home, see AppShell), then
///    recent sermons.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  ScripturePassage? _votd;
  bool _votdLoading = true;

  @override
  void initState() {
    super.initState();
    _loadVOTD();
  }

  Future<void> _loadVOTD() async {
    try {
      final passage = await scriptureService.getVerseOfTheDay();
      if (mounted) {
        setState(() {
          _votd = passage;
          _votdLoading = false;
        });
        ref.read(daysWithGodProvider.notifier).markToday();
      }
    } catch (_) {
      if (mounted) setState(() => _votdLoading = false);
    }
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  /// The next sermon scheduled for today or later; otherwise the one edited
  /// most recently.
  Sermon? _featured(List<Sermon> sermons) {
    if (sermons.isEmpty) return null;
    final today = DateUtils.dateOnly(DateTime.now());
    final upcoming =
        sermons
            .where(
              (s) =>
                  s.scheduledDate != null &&
                  s.status != SermonStatus.preached &&
                  !DateUtils.dateOnly(s.scheduledDate!).isBefore(today),
            )
            .toList()
          ..sort((a, b) => a.scheduledDate!.compareTo(b.scheduledDate!));
    if (upcoming.isNotEmpty) return upcoming.first;
    return sermons.reduce((a, b) => a.updatedAt.isAfter(b.updatedAt) ? a : b);
  }

  void _openRhythm(BuildContext context, PulpitColors colors, RhythmSlot slot) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _RhythmSheet(
        colors: colors,
        slot: slot,
        onKeep: () {
          ref.read(rhythmProvider.notifier).keep(slot);
          ref.read(daysWithGodProvider.notifier).markToday();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final colors = PulpitColors.of(theme);
    final days = ref.watch(daysWithGodProvider).value;
    final sermonsAsync = ref.watch(sermonProvider);
    final sermons = sermonsAsync.value ?? const <Sermon>[];
    final sermonsLoading = sermonsAsync.value == null && sermonsAsync.isLoading;
    final profile = ref.watch(profileProvider).value;
    final name = profile?.displayName ?? 'Minister';
    final member = profile?.isMember ?? false;
    final church = ref.watch(myChurchProvider);
    final live = ref.watch(churchLiveProvider).value;
    final showLive =
        live != null &&
        church.value != null &&
        live.startedBy != liveService.uid;
    final locale = Localizations.localeOf(context).toString();

    final featured = _featured(sermons);
    final recent = [...sermons]
      ..removeWhere((s) => s.id == featured?.id)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final header = _Header(
      colors: colors,
      eyebrow: DateFormat(
        'EEEE · d MMMM',
        locale,
      ).format(DateTime.now()).toUpperCase(),
      greeting: _greeting,
      name: name,
      days: days,
      palette: theme.palette,
      unread: ref.watch(unreadProvider),
    );
    final liveCard = showLive
        ? LiveNowCard(
            colors: colors,
            live: live,
            churchName: church.value!.church.name,
          ).animate().fadeIn(duration: 400.ms)
        : null;
    final week = _WeekStrip(colors: colors, days: days, locale: locale);
    final rhythm = _RhythmBlock(
      palette: theme.palette,
      kept: ref.watch(rhythmProvider).value ?? const <RhythmSlot>{},
      onOpen: (slot) => _openRhythm(context, colors, slot),
    ).animate().fadeIn(duration: 400.ms);
    final verse = _VerseCard(
      colors: colors,
      palette: theme.palette,
      loading: _votdLoading,
      passage: _votd,
    ).animate().fadeIn(duration: 400.ms);
    // Hidden until the church tables exist on the server.
    final churchCard = church.hasError
        ? null
        : _ChurchCard(
            colors: colors,
            mine: church.value,
            loading: church.isLoading,
            member: member,
          ).animate().fadeIn(duration: 400.ms);
    final next = ref.watch(churchNextProvider);
    final nextCard = ChurchNext.hasAny(next)
        ? ChurchNext(
            colors: colors,
            next: next,
          ).animate().fadeIn(duration: 400.ms)
        : null;
    final hero = member
        ? null
        : _HeroCard(
                colors: colors,
                sermon: featured,
                loading: sermonsLoading,
                locale: locale,
              )
              .animate()
              .fadeIn(duration: 400.ms)
              .slideY(begin: 0.04, end: 0, curve: PulpitMotion.curve);
    final quick = _QuickActions(
      colors: colors,
      member: member,
    ).animate().fadeIn(duration: 400.ms, delay: 80.ms);
    Widget? recents(int count) => member || recent.isEmpty
        ? null
        : _RecentSermons(
            colors: colors,
            sermons: recent.take(count).toList(),
            total: sermons.length,
            locale: locale,
          ).animate().fadeIn(duration: 400.ms, delay: 200.ms);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // Desktop: the sermon and the verse lead on the left; the week,
            // the rhythm and the church keep to a column on the right. The
            // menu already holds the quick actions.
            if (box.maxWidth >= 860) {
              return PageColumn(
                maxWidth: 1160,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(32, 28, 32, 48),
                  children: [
                    header,
                    const SizedBox(height: 28),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _stack([
                            liveCard,
                            hero,
                            verse,
                            recents(5),
                          ], gap: 20),
                        ),
                        const SizedBox(width: 28),
                        SizedBox(
                          width: 340,
                          child: _stack([
                            week,
                            rhythm,
                            churchCard,
                            nextCard,
                          ], gap: 20),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }
            final recentThree = recents(3);
            return ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
              children: [
                header,
                if (liveCard != null) ...[const SizedBox(height: 20), liveCard],
                const SizedBox(height: 20),
                week,
                const SizedBox(height: 16),
                rhythm,
                const SizedBox(height: 16),
                verse,
                if (churchCard != null) ...[
                  const SizedBox(height: 16),
                  churchCard,
                ],
                if (nextCard != null) ...[const SizedBox(height: 12), nextCard],
                if (hero != null) ...[const SizedBox(height: 16), hero],
                const SizedBox(height: 20),
                quick,
                if (recentThree != null) ...[
                  const SizedBox(height: 28),
                  recentThree,
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  static Widget _stack(List<Widget?> items, {required double gap}) {
    final shown = items.nonNulls.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, w) in shown.indexed) ...[
          if (i > 0) SizedBox(height: gap),
          w,
        ],
      ],
    );
  }
}

// ── Header ──────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.eyebrow,
    required this.greeting,
    required this.name,
    required this.days,
    required this.palette,
    required this.unread,
  });

  /// Notifications waiting.
  final int unread;
  final PulpitColors colors;
  final String eyebrow;
  final String greeting;
  final String name;
  final DaysWithGod? days;
  final PulpitPalette palette;

  @override
  Widget build(BuildContext context) {
    final total = days?.total ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                eyebrow,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PulpitType.eyebrow(colors.textSecondary),
              ),
            ),
            if (total > 0)
              DaysWithGodBadge(
                days: total,
                colors: colors,
                palette: palette,
                activeToday: days!.today,
                onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '$total ${total == 1 ? 'day' : 'days'} with God. '
                      'Miss a day and the flame waits for you; it never resets.',
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            _RoundIconButton(
              colors: colors,
              icon: PhosphorIconsLight.bell,
              label: unread == 0
                  ? 'Notifications'
                  : 'Notifications, $unread unread',
              dot: unread > 0,
              onTap: () => context.push('/notifications'),
            ),
            const SizedBox(width: 8),
            _RoundIconButton(
              colors: colors,
              icon: PhosphorIconsLight.user,
              label: 'Profile',
              onTap: () => context.go('/profile'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Semantics(
          header: true,
          label: '$greeting, $name',
          child: ExcludeSemantics(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '$greeting,\n'),
                  TextSpan(text: name, style: PulpitType.accentItalic(colors)),
                  if (total > 0)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 32,
                              height: 1,
                              color: colors.textSecondary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Day $total',
                              style: PulpitType.label(
                                colors,
                              ).copyWith(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: PulpitType.headline(colors),
            ),
          ),
        ),
      ],
    );
  }
}

// ── This week ───────────────────────────────────────────────────────────────

/// Monday to Sunday of the current week. Today is filled; a gold dot marks
/// each day met with God. Grace over weeks, never a number shouting at you.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.colors,
    required this.days,
    required this.locale,
  });

  final PulpitColors colors;
  final DaysWithGod? days;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final dayName = DateFormat('EEE', locale);
    final fullName = DateFormat('EEEE d MMMM', locale);
    return Row(
      children: [
        for (var i = 0; i < 7; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(
            child: Builder(
              builder: (context) {
                final d = monday.add(Duration(days: i));
                final isToday = d == today;
                final met = days?.on(d) ?? false;
                return Semantics(
                  label:
                      '${fullName.format(d)}${isToday ? ', today' : ''}'
                      '${met ? ', met with God' : ''}',
                  child: ExcludeSemantics(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(0, 8, 0, 7),
                      decoration: BoxDecoration(
                        color: isToday ? colors.textPrimary : colors.card,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          Text(
                            dayName.format(d).toUpperCase(),
                            maxLines: 1,
                            style: PulpitType.eyebrow(
                              isToday
                                  ? colors.background
                                  : colors.textSecondary,
                            ).copyWith(fontSize: 10, letterSpacing: 0.6),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${d.day}',
                            style:
                                PulpitFonts.display(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: isToday
                                      ? colors.background
                                      : colors.textPrimary,
                                ).copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: met ? colors.accent : Colors.transparent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

// ── Your day with God ───────────────────────────────────────────────────────

class _RhythmBlock extends StatelessWidget {
  const _RhythmBlock({
    required this.palette,
    required this.kept,
    required this.onOpen,
  });

  final PulpitPalette palette;
  final Set<RhythmSlot> kept;
  final ValueChanged<RhythmSlot> onOpen;

  @override
  Widget build(BuildContext context) {
    final t = BlockTones.of(palette);
    final now = DateTime.now();
    final current = RhythmSlot.at(now);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.block,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'YOUR DAY WITH GOD',
                    style: PulpitType.eyebrow(t.onBlock),
                  ),
                ),
                Text(
                  '${kept.length} of 3 kept',
                  style: PulpitFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: t.onBlock.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final slot in RhythmSlot.values) ...[
                  if (slot != RhythmSlot.morning) const SizedBox(width: 8),
                  Expanded(
                    child: _RhythmTile(
                      tones: t,
                      slot: slot,
                      passage: slot.refFor(now),
                      isNow: slot == current,
                      kept: kept.contains(slot),
                      onTap: () => onOpen(slot),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RhythmTile extends StatelessWidget {
  const _RhythmTile({
    required this.tones,
    required this.slot,
    required this.passage,
    required this.isNow,
    required this.kept,
    required this.onTap,
  });

  final BlockTones tones;
  final RhythmSlot slot;
  final String passage;
  final bool isNow;
  final bool kept;
  final VoidCallback onTap;

  String get _state {
    if (kept) return 'Kept';
    if (isNow) return 'Now';
    final h = slot.hour.toString().padLeft(2, '0');
    return '$h:00';
  }

  @override
  Widget build(BuildContext context) {
    final t = tones;
    return Semantics(
      button: true,
      label: '${slot.title}, $passage, $_state',
      child: ExcludeSemantics(
        child: Material(
          color: isNow ? t.tileNow : t.tile,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: isNow
                ? BorderSide(color: t.ring.withValues(alpha: 0.9))
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 11, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    slot.label.toUpperCase(),
                    style: PulpitType.eyebrow(isNow ? t.ring : t.tileSoft),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    passage,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: PulpitFonts.scripture(
                      fontSize: 15,
                      height: 1.2,
                      color: t.tileText,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Spacer(),
                  Row(
                    children: [
                      if (kept) ...[
                        Icon(
                          PhosphorIconsFill.checkCircle,
                          size: 14,
                          color: t.ring,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          _state,
                          style: PulpitFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: kept ? t.ring : t.tileSoft,
                          ),
                        ),
                      ),
                      Icon(
                        PhosphorIconsLight.arrowRight,
                        size: 14,
                        color: t.tileSoft,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One moment: the passage, a line of prayer, and Amen to keep it.
class _RhythmSheet extends StatefulWidget {
  const _RhythmSheet({
    required this.colors,
    required this.slot,
    required this.onKeep,
  });

  final PulpitColors colors;
  final RhythmSlot slot;
  final VoidCallback onKeep;

  @override
  State<_RhythmSheet> createState() => _RhythmSheetState();
}

class _RhythmSheetState extends State<_RhythmSheet> {
  late final String _ref = widget.slot.refFor(DateTime.now());
  ScripturePassage? _passage;
  bool _loading = true;

  static const _prayers = {
    RhythmSlot.morning:
        'Lord, before the day speaks, let Your Word speak first. Lead me today.',
    RhythmSlot.midday:
        'Father, in the middle of this day I stop to remember You. Steady my heart.',
    RhythmSlot.night:
        'Thank You for keeping me today. I lie down in peace, for You watch over me.',
  };

  @override
  void initState() {
    super.initState();
    scriptureService
        .getPassage(_ref, 'KJV')
        .then((p) {
          if (mounted) {
            setState(() {
              _passage = p;
              _loading = false;
            });
          }
        })
        .catchError((_) {
          if (mounted) setState(() => _loading = false);
        });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final text = _passage?.verses.map((v) => v.text.trim()).join(' ');
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          12,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              widget.slot.title.toUpperCase(),
              style: PulpitType.eyebrow(c.textSecondary),
            ),
            const SizedBox(height: 6),
            Text(_ref, style: PulpitType.headline(c, size: 30)),
            const SizedBox(height: 16),
            if (_loading)
              const LinearProgressIndicator(minHeight: 2)
            else
              Text(
                (text == null || text.isEmpty)
                    ? 'Open $_ref in your Bible and read it slowly.'
                    : text,
                style: PulpitType.verse(c.textPrimary, size: 20),
              ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(12),
                border: Border(left: BorderSide(color: c.accent, width: 3)),
              ),
              child: Text(
                _prayers[widget.slot]!,
                style: PulpitFonts.scripture(
                  fontSize: 16,
                  height: 1.45,
                  fontStyle: FontStyle.italic,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: c.textPrimary,
                  foregroundColor: c.background,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: PulpitFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  widget.onKeep();
                  Navigator.of(context).pop();
                },
                child: const Text('Amen'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.colors,
    required this.icon,
    required this.label,
    required this.onTap,
    this.dot = false,
  });

  final PulpitColors colors;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// A small mark for something new.
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Material(
        color: colors.card,
        shape: CircleBorder(side: BorderSide(color: colors.border)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox(
            width: 44,
            height: 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 20, color: colors.textPrimary),
                if (dot)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.accent,
                        border: Border.all(color: colors.card, width: 1.5),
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

// ── Hero: the sermon that matters now ───────────────────────────────────────

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.colors,
    required this.sermon,
    required this.loading,
    required this.locale,
  });

  final PulpitColors colors;
  final Sermon? sermon;
  final bool loading;
  final String locale;

  // The hero is always a deep "night" panel: ink on light themes, a raised
  // card on dark themes. Its foreground is therefore always light.
  Color get _bg => colors.isDark ? colors.card : colors.textPrimary;
  Color get _fg => colors.isDark ? colors.textPrimary : colors.background;
  Color get _muted => _fg.withValues(alpha: 0.62);
  Color get _line => _fg.withValues(alpha: 0.14);

  String _eyebrow(Sermon s) {
    final date = s.scheduledDate;
    if (date == null || s.status == SermonStatus.preached) {
      return 'Continue writing';
    }
    final today = DateUtils.dateOnly(DateTime.now());
    final days = DateUtils.dateOnly(date).difference(today).inDays;
    if (days == 0) return 'Preaching today';
    if (days == 1) return 'Preaching tomorrow';
    if (days > 1 && days < 7) {
      return 'Preaching this ${DateFormat('EEEE', locale).format(date)}';
    }
    if (days >= 7) {
      return 'Preaching ${DateFormat('EEE d MMM', locale).format(date)}';
    }
    return 'Continue writing';
  }

  @override
  Widget build(BuildContext context) {
    final s = sermon;
    return Container(
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(14),
        border: colors.isDark ? Border.all(color: colors.border) : null,
        boxShadow: PulpitElevation.floating(colors),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: s != null
                ? _filled(context, s)
                : loading
                ? const SizedBox(height: 190)
                : _empty(context),
          ),
        ],
      ),
    );
  }

  Widget _empty(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrowText('Your first message'),
        const SizedBox(height: 10),
        Text(
          'Write the sermon God has put on your heart',
          style: PulpitFonts.cormorantGaramond(
            fontSize: 28,
            fontWeight: FontWeight.w600,
            height: 1.1,
            color: _fg,
          ),
        ),
        const SizedBox(height: 18),
        _ChromeButton(
          colors: colors,
          label: 'Start a Sermon',
          icon: PhosphorIconsLight.plus,
          onTap: () => context.go('/sermons'),
        ),
      ],
    );
  }

  Widget _filled(BuildContext context, Sermon s) {
    final minutes = s.wordCount >= 50 ? (s.wordCount / 130).ceil() : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _eyebrowText(_eyebrow(s))),
            _StatusPill(status: s.status, fg: _fg),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          s.title.isEmpty ? 'Untitled sermon' : s.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: PulpitFonts.cormorantGaramond(
            fontSize: 30,
            fontWeight: FontWeight.w600,
            height: 1.05,
            color: _fg,
          ),
        ),
        if (s.series != null && s.series!.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            s.series!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PulpitFonts.inter(fontSize: 13, color: _muted),
          ),
        ],
        const SizedBox(height: 16),
        Container(height: 1, color: _line),
        const SizedBox(height: 14),
        Row(
          children: [
            _stat('${s.blocks.length}', 'sections'),
            _stat('${s.scriptureCount}', 'scriptures'),
            _stat(minutes == null ? '—' : '$minutes min', 'to preach'),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: _ChromeButton(
                colors: colors,
                label: 'Start Preaching',
                icon: PhosphorIconsFill.play,
                onTap: () => context.push('/sermons/${s.id}/preach'),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 52,
              child: OutlinedButton(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  context.push('/sermons/${s.id}/edit');
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: _fg,
                  side: BorderSide(color: _fg.withValues(alpha: 0.28)),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  textStyle: PulpitFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('Edit'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _eyebrowText(String text) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: PulpitFonts.inter(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: _muted,
    ),
  );

  Widget _stat(String value, String label) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: PulpitFonts.inter(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: _fg,
          ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
        const SizedBox(height: 2),
        Text(label, style: PulpitFonts.inter(fontSize: 12, color: _muted)),
      ],
    ),
  );
}

/// The primary call to action: one solid, quiet metal tone, no streaks.
class _ChromeButton extends StatelessWidget {
  const _ChromeButton({
    required this.colors,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final PulpitColors colors;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF14120D);
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          height: 52,
          decoration: ShapeDecoration(
            color: colors.chrome.length > 1 ? colors.chrome[1] : colors.accent,
            shape: const StadiumBorder(),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () {
              HapticFeedback.mediumImpact();
              onTap();
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: ink),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: PulpitFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: ink,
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

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status, required this.fg});

  final SermonStatus status;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final (label, dot) = switch (status) {
      SermonStatus.draft => ('Draft', fg.withValues(alpha: 0.55)),
      SermonStatus.ready => ('Ready', const Color(0xFF9FBF86)),
      SermonStatus.preached => ('Preached', const Color(0xFFD4AF61)),
    };
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: PulpitFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: fg.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Your church ─────────────────────────────────────────────────────────────

class _ChurchCard extends StatelessWidget {
  const _ChurchCard({
    required this.colors,
    required this.mine,
    required this.loading,
    required this.member,
  });

  final PulpitColors colors;
  final MyChurch? mine;
  final bool loading;
  final bool member;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final church = mine?.church;
    final String eyebrow;
    final String title;
    final String body;
    if (church != null) {
      eyebrow = 'YOUR CHURCH';
      title = church.name;
      final n = church.memberCount;
      body = [
        if (church.place.isNotEmpty) church.place,
        if (n != null) n == 1 ? '1 member' : '$n members',
      ].join(' · ');
    } else if (loading) {
      eyebrow = 'YOUR CHURCH';
      title = 'Finding your church…';
      body = '';
    } else if (member) {
      eyebrow = 'YOUR CHURCH';
      title = 'Find your church';
      body = 'Join it to follow its sermons and its people.';
    } else {
      eyebrow = 'NEW · YOUR CHURCH';
      title = 'Bring your church with you';
      body = 'Set it up and share a code so members can join.';
    }
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: loading && church == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                context.push('/church');
              },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Icon(PhosphorIconsLight.church, size: 26, color: c.accent),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(eyebrow, style: PulpitType.eyebrow(c.textSecondary)),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PulpitFonts.display(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    if (body.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PulpitType.caption(c),
                      ),
                    ],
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

// ── Quick actions (also Home's navigation) ──────────────────────────────────

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.colors, this.member = false});

  final PulpitColors colors;
  final bool member;

  // Tabs switch with go; pages that sit on top of Home are pushed.
  static const _tabs = {'/sermons', '/bible', '/word-study', '/idea-bank'};

  @override
  Widget build(BuildContext context) {
    // Members don't write sermons: their church's clips, community and
    // giving take those places. The church itself is the card above.
    final items = member
        ? const [
            (PhosphorIconsLight.bookOpenText, 'Bible', '/bible'),
            (PhosphorIconsLight.filmStrip, 'Clips', '/church/clips'),
            (PhosphorIconsLight.chatsCircle, 'Community', '/church/community'),
            (PhosphorIconsLight.handHeart, 'Give', '/church/give'),
          ]
        : const [
            (PhosphorIconsLight.notebook, 'Sermons', '/sermons'),
            (PhosphorIconsLight.bookOpenText, 'Bible', '/bible'),
            (PhosphorIconsLight.translate, 'Word Study', '/word-study'),
            (PhosphorIconsLight.lightbulb, 'Ideas', '/idea-bank'),
          ];
    return Row(
      children: [
        for (final (icon, label, path) in items)
          Expanded(
            child: Semantics(
              button: true,
              label: label,
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (_tabs.contains(path)) {
                    context.go(path);
                  } else {
                    context.push(path);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: colors.border),
                        ),
                        child: Icon(icon, size: 26, color: colors.textPrimary),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PulpitFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ── Verse of the day ────────────────────────────────────────────────────────

class _VerseCard extends StatefulWidget {
  const _VerseCard({
    required this.colors,
    required this.palette,
    required this.loading,
    required this.passage,
  });

  final PulpitColors colors;
  final PulpitPalette palette;
  final bool loading;
  final ScripturePassage? passage;

  @override
  State<_VerseCard> createState() => _VerseCardState();
}

class _VerseCardState extends State<_VerseCard> {
  bool _amen = false;

  PulpitColors get colors => widget.colors;

  @override
  Widget build(BuildContext context) {
    final p = widget.passage;
    if (!widget.loading && p == null) return const SizedBox.shrink();

    final text = p == null
        ? ''
        : (p.verses.isNotEmpty ? p.verses.first.text : p.fullText).trim();

    return LivingLight(
      palette: widget.palette,
      radius: 14,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p == null
                ? 'Verse of the day'
                : 'Verse of the day \u00B7 ${p.translation}',
            style: PulpitFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: LivingLight.inkSoft,
            ),
          ),
          if (p != null) ...[
            const SizedBox(height: 2),
            Text(
              p.reference,
              style: PulpitFonts.display(
                fontSize: 28,
                height: 1.15,
                color: LivingLight.ink,
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (p == null)
            _skeleton()
          else
            Text(
              text,
              maxLines: 7,
              overflow: TextOverflow.ellipsis,
              style: PulpitType.verse(LivingLight.ink),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              _action(
                label: 'Amen',
                icon: FlameMark(
                  size: 18,
                  palette: widget.palette,
                  outline: _amen ? null : LivingLight.ink,
                ),
                selected: _amen,
                onTap: p == null
                    ? null
                    : () {
                        HapticFeedback.mediumImpact();
                        setState(() => _amen = !_amen);
                      },
              ),
              _action(
                label: 'Share',
                icon: const Icon(
                  PhosphorIconsLight.export,
                  size: 18,
                  color: LivingLight.ink,
                ),
                onTap: p == null
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        SharePlus.instance.share(
                          ShareParams(
                            sharePositionOrigin: shareOrigin(),
                            text:
                                '\u201C$text\u201D\n${p.reference} (${p.translation})',
                          ),
                        );
                      },
              ),
              _action(
                label: 'Past Verses',
                icon: const Icon(
                  PhosphorIconsLight.clockCounterClockwise,
                  size: 18,
                  color: LivingLight.ink,
                ),
                onTap: p == null ? null : () => context.push('/votd-history'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _action({
    required String label,
    required Widget icon,
    required VoidCallback? onTap,
    bool selected = false,
  }) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 56,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon,
                const SizedBox(height: 4),
                ExcludeSemantics(
                  child: Text(
                    label,
                    style: PulpitFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: LivingLight.ink,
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

  Widget _skeleton() {
    Widget bar(double widthFactor) => FractionallySizedBox(
      widthFactor: widthFactor,
      child: Container(
        height: 16,
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: LivingLight.ink.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
    return Semantics(
      label: 'Loading verse of the day',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [bar(1), bar(0.92), bar(0.6)],
      ),
    );
  }
}

// ── Recent sermons ──────────────────────────────────────────────────────────

class _RecentSermons extends StatelessWidget {
  const _RecentSermons({
    required this.colors,
    required this.sermons,
    required this.total,
    required this.locale,
  });

  final PulpitColors colors;
  final List<Sermon> sermons;
  final int total;
  final String locale;

  String _subtitle(Sermon s) {
    final ref = s.scriptureRefs.isNotEmpty ? s.scriptureRefs.first : null;
    final String when;
    if (s.status == SermonStatus.preached) {
      when =
          'preached ${DateFormat('d MMM', locale).format(s.scheduledDate ?? s.updatedAt)}';
    } else if (s.scheduledDate != null) {
      when = 'for ${DateFormat('d MMM', locale).format(s.scheduledDate!)}';
    } else {
      when = 'edited ${DateFormat('d MMM', locale).format(s.updatedAt)}';
    }
    return ref == null ? when : '$ref \u00B7 $when';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                'Your sermons',
                style: PulpitFonts.inter(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ),
            TextButton(
              onPressed: () => context.go('/sermons'),
              style: TextButton.styleFrom(
                foregroundColor: colors.accent,
                minimumSize: const Size(44, 44),
                textStyle: PulpitFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text('See All $total'),
            ),
          ],
        ),
        for (final s in sermons)
          InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              context.push('/sermons/${s.id}/edit');
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: colors.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.title.isEmpty ? 'Untitled sermon' : s.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PulpitFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _subtitle(s),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PulpitFonts.inter(
                            fontSize: 13,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _ListStatus(status: s.status, colors: colors),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ListStatus extends StatelessWidget {
  const _ListStatus({required this.status, required this.colors});

  final SermonStatus status;
  final PulpitColors colors;

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      SermonStatus.draft => 'Draft',
      SermonStatus.ready => 'Ready',
      SermonStatus.preached => 'Preached',
    };
    final highlighted = status != SermonStatus.draft;
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: highlighted
            ? colors.chipBackground
            : colors.border.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Text(
        label,
        style: PulpitFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: highlighted ? colors.accent : colors.textSecondary,
        ),
      ),
    );
  }
}
