import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/scripture_model.dart';
import '../../../data/services/bible_api_service.dart';
import '../../../shared/state/sermon_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';

// ── Helpers ────────────────────────────────────────────────────────────────────

// Must match the list in bible_api_service.dart exactly.
const List<String> _votdRefs = [
  'John 3:16',
  'Romans 8:28',
  'Philippians 4:13',
  'Jeremiah 29:11',
  'Isaiah 40:31',
  'Psalm 23:1',
  'Proverbs 3:5-6',
  'Romans 5:1',
  'Ephesians 2:8',
  'Hebrews 11:1',
  'Matthew 6:33',
  'Joshua 1:9',
  'Romans 8:38-39',
  'Psalm 46:1',
  '2 Timothy 1:7',
  'Galatians 2:20',
  'John 14:6',
  'Philippians 4:7',
  'Isaiah 41:10',
  'Psalm 119:105',
  'Romans 12:2',
  'Colossians 3:23',
  '1 Corinthians 10:13',
  'Matthew 11:28',
  'John 15:5',
  '2 Corinthians 5:17',
  'Psalm 27:1',
  'Romans 1:16',
  'Ephesians 6:10',
  'James 1:5',
];

String _refForDate(DateTime date) {
  final dayOfYear = date.difference(DateTime(date.year, 1, 1)).inDays;
  return _votdRefs[dayOfYear % _votdRefs.length];
}

String _monthName(int month) => const [
  '',
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
][month];

// ── Screen ─────────────────────────────────────────────────────────────────────

class VotdHistoryScreen extends ConsumerStatefulWidget {
  const VotdHistoryScreen({super.key});

  @override
  ConsumerState<VotdHistoryScreen> createState() => _VotdHistoryScreenState();
}

class _VotdHistoryScreenState extends ConsumerState<VotdHistoryScreen> {
  /// Generates the last [count] days starting from today.
  List<DateTime> get _days {
    final today = DateTime.now();
    return List.generate(
      30,
      (i) => DateTime(today.year, today.month, today.day - i),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pulpitTheme = ref.watch(themeProvider);
    final colors = PulpitColors.of(pulpitTheme);
    final days = _days;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(context, colors),
            Expanded(
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
                itemCount: days.length,
                itemBuilder: (context, i) {
                  final day = days[i];
                  final ref = _refForDate(day);
                  final isToday = i == 0;
                  return _VotdDayCard(
                    date: day,
                    reference: ref,
                    isToday: isToday,
                    colors: colors,
                    index: i,
                  ).animate().fadeIn(
                    delay: Duration(milliseconds: 20 * (i % 15)),
                    duration: 300.ms,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, PulpitColors colors) {
    return PulpitPageHeader(
      colors: colors,
      eyebrow: 'Verse of the day · last 30 days',
      title: 'A month of',
      accent: 'mornings',
      onBack: context.canPop()
          ? () {
              HapticFeedback.lightImpact();
              context.pop();
            }
          : null,
    );
  }
}

// ── Day Card ────────────────────────────────────────────────────────────────────

class _VotdDayCard extends ConsumerStatefulWidget {
  final DateTime date;
  final String reference;
  final bool isToday;
  final PulpitColors colors;
  final int index;

  const _VotdDayCard({
    required this.date,
    required this.reference,
    required this.isToday,
    required this.colors,
    required this.index,
  });

  @override
  ConsumerState<_VotdDayCard> createState() => _VotdDayCardState();
}

class _VotdDayCardState extends ConsumerState<_VotdDayCard> {
  bool _expanded = false;
  bool _loading = false;
  ScripturePassage? _passage;

  // ignore: unused_element
  String get _dateLabel {
    if (widget.isToday) return 'Today';
    final d = widget.date;
    return '${_monthName(d.month)} ${d.day}';
  }

  Future<void> _loadPassage() async {
    if (_passage != null || _loading) return;
    setState(() => _loading = true);
    try {
      final p = await scriptureService.getPassage(widget.reference, 'KJV');
      if (mounted) setState(() => _passage = p);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: widget.isToday
              ? colors.accent.withValues(alpha: 0.5)
              : colors.border,
        ),
      ),
      child: Column(
        children: [
          // Header row
          GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _expanded = !_expanded);
              if (_expanded) _loadPassage();
            },
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.isToday
                              ? 'TODAY'
                              : _monthName(widget.date.month).toUpperCase(),
                          style: PulpitType.eyebrow(
                            widget.isToday
                                ? colors.accent
                                : colors.textSecondary,
                          ).copyWith(fontSize: 10),
                        ),
                        Text(
                          '${widget.date.day}',
                          style: PulpitFonts.display(
                            fontSize: 26,
                            fontWeight: FontWeight.w300,
                            height: 1.05,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.reference,
                      style: PulpitFonts.scripture(
                        fontSize: 17,
                        fontWeight: FontWeight.w500,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      PhosphorIconsLight.caretDown,
                      color: colors.textSecondary,
                      size: 18,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Expanded content
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: _expanded
                ? Column(
                    children: [
                      Divider(height: 1, color: colors.border),
                      // Passage text
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                        child: _loading
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  child: CircularProgressIndicator(
                                    color: colors.accent,
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : _passage != null
                            ? Text(
                                _passage!.displayText,
                                style: PulpitFonts.scripture(
                                  fontSize: 16,
                                  color: colors.textPrimary,
                                  height: 1.55,
                                ),
                              )
                            : Text(
                                'This verse couldn’t load. Check your connection.',
                                style: PulpitType.caption(colors),
                              ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: colors.isDark
                                      ? const Color(0xFFF1EBDF)
                                      : colors.textPrimary,
                                  foregroundColor: colors.isDark
                                      ? const Color(0xFF17130C)
                                      : colors.background,
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  textStyle: PulpitFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                onPressed: () => _preachThis(context),
                                child: const Text('Preach This'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: colors.textPrimary,
                                  minimumSize: const Size(0, 44),
                                  side: BorderSide(color: colors.border),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  textStyle: PulpitFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  context.push(
                                    '/word-study?word=${_firstKeyword(widget.reference)}',
                                  );
                                },
                                child: const Text('Word Study'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  /// Creates a new sermon seeded from this verse and navigates to the editor.
  Future<void> _preachThis(BuildContext context) async {
    HapticFeedback.mediumImpact();
    final sermon = await ref
        .read(sermonProvider.notifier)
        .addSermon(widget.reference, 'KJV');
    if (context.mounted) {
      context.push('/sermons/${sermon.id}/edit');
    }
  }

  /// Extracts the book name from a reference as the word-study seed.
  String _firstKeyword(String ref) {
    // e.g. "John 3:16" → "John", "1 Corinthians 10:13" → "Corinthians"
    final parts = ref.split(' ');
    if (parts.length >= 2) {
      // Skip numeric book prefixes like "1", "2"
      final candidate = parts.first;
      if (int.tryParse(candidate) != null && parts.length > 1) {
        return parts[1];
      }
      return candidate;
    }
    return ref;
  }
}
