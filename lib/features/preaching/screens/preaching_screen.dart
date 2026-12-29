import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/share_origin.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/constants/app_links.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/sermon_model.dart';
import '../../../data/models/scripture_model.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/live_service.dart';
import '../../../data/services/preach_session_service.dart';
import '../../../data/services/scripture_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/editor_font_provider.dart';
import '../../../shared/state/sermon_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../../bible/screens/bible_reader_screen.dart';
import '../../bible/widgets/scripture_overlay.dart';
import '../../church/widgets/live_now_card.dart';
import '../../church/widgets/plan_gate.dart';

class PreachingScreen extends ConsumerStatefulWidget {
  final String sermonId;
  const PreachingScreen({super.key, required this.sermonId});

  @override
  ConsumerState<PreachingScreen> createState() => _PreachingScreenState();
}

class _PreachingScreenState extends ConsumerState<PreachingScreen> {
  final ScrollController _scrollController = ScrollController();

  late Stopwatch _sermonTimer;
  String _timerDisplay = '00:00';

  bool _themeSuggestionShown = false;
  double _fontSize = 22.0;
  bool _controlsVisible = true;
  double _scrollProgress = 0.0;

  // ── Scripture card verse-text preview cache ───────────────────────────────────
  // Keyed by "ref|translation". bible_api_service already layers offline
  // cache + mock fallback under this, so a pastor mid-sermon won't be left
  // staring at a spinner — worst case it falls back to the reference-only
  // look this screen used before.
  final Map<String, ScripturePassage?> _scripturePreviewCache = {};

  Future<ScripturePassage?> _loadScripturePreview(
    String ref,
    String translation,
  ) async {
    final key = '$ref|$translation';
    if (_scripturePreviewCache.containsKey(key)) {
      return _scripturePreviewCache[key];
    }
    final passage = await scriptureService.getPassage(ref, translation);
    _scripturePreviewCache[key] = passage;
    return passage;
  }

  // ── Block progress tracking ──────────────────────────────────────────────────
  int _currentBlockIndex = 0;
  int _totalContentBlocks = 0;

  // ── Projection ───────────────────────────────────────────────────────────────
  bool _projectionEnabled = false;
  String _sessionCode = '';

  // Listening mode: the same broadcast, announced to the preacher's church
  // so members can follow on their phones.
  bool _liveToChurch = false;
  String? _liveChurchId;

  bool get _sharing => _projectionEnabled || _liveToChurch;

  // Throttles the network broadcast itself (the on-screen block counter
  // above still updates every frame). A fast scroll fling can fire the
  // scroll listener dozens of times per second — unthrottled, that blew
  // past Supabase Realtime's per-channel broadcast rate limit and left the
  // projection screen frozen on whatever the first message was, even
  // though the phone kept advancing normally. _broadcastSettleTimer
  // guarantees the final position always gets sent once scrolling stops,
  // even if it landed inside a throttle window.
  DateTime? _lastBroadcastAt;
  Timer? _broadcastSettleTimer;

  // Brightness cycles: dim → normal → bright
  static const _kBrightnessLevels = [0.5, 1.0, 1.4];
  int _brightnessLevelIndex = 1;
  double get _brightness => _kBrightnessLevels[_brightnessLevelIndex];

  static const _kFontKey = 'preaching_font_size';
  static const _kGoalKey = 'preaching_goal_minutes';

  // ── Timer goal ───────────────────────────────────────────────────────────────
  int _goalMinutes = 0; // 0 = no goal set

  // ── Lifecycle ────────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    WakelockPlus.enable();

    _sermonTimer = Stopwatch()..start();
    _startTimer();
    _loadFontSize();
    _loadGoal();
    _checkThemeSuggestion();
    _scrollController.addListener(_updateScrollProgress);

    // Seed block count after first frame so the counter badge renders immediately
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final sermons = ref.read(sermonProvider).value;
      final sermon = sermons?.firstWhere(
        (s) => s.id == widget.sermonId,
        orElse: () => Sermon(title: ''),
      );
      if (sermon != null && mounted) {
        final count = sermon.blocks
            .where(
              (b) => !(b.type == BlockType.text && b.content.trim().isEmpty),
            )
            .length;
        setState(() => _totalContentBlocks = count);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_updateScrollProgress);
    _scrollController.dispose();
    _broadcastSettleTimer?.cancel();
    _sermonTimer.stop();
    WakelockPlus.disable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    // Stop any active projection session when leaving the screen
    preachSessionService.stopSession();
    final liveChurch = _liveChurchId;
    if (_liveToChurch && liveChurch != null) {
      liveService.end(liveChurch).catchError((_) {});
    }
    super.dispose();
  }

  // ── Font size ────────────────────────────────────────────────────────────────

  Future<void> _loadFontSize() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() => _fontSize = prefs.getDouble(_kFontKey) ?? 22.0);
  }

  Future<void> _saveFontSize(double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kFontKey, value);
  }

  // ── Timer goal ───────────────────────────────────────────────────────────────

  Future<void> _loadGoal() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() => _goalMinutes = prefs.getInt(_kGoalKey) ?? 0);
  }

  Future<void> _saveGoal(int value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kGoalKey, value);
  }

  /// Returns a goal-aware color for the timer chip.
  /// Green = comfortably within goal, orange = within 3 min, red = over goal.
  Color _timerColor(PulpitColors colors) {
    if (_goalMinutes == 0) return colors.textSecondary;
    final elapsed = _sermonTimer.elapsed.inMinutes;
    if (elapsed > _goalMinutes) return colors.error;
    if (elapsed >= _goalMinutes - 3) {
      return colors.isDark ? const Color(0xFFF9A35C) : const Color(0xFFC2410C);
    }
    return colors.success;
  }

  // ── Brightness ───────────────────────────────────────────────────────────────

  // ignore: unused_element
  void _cycleBrightness() {
    HapticFeedback.selectionClick();
    setState(() {
      _brightnessLevelIndex =
          (_brightnessLevelIndex + 1) % _kBrightnessLevels.length;
    });
  }

  IconData get _brightnessIcon {
    switch (_brightnessLevelIndex) {
      case 0:
        return Icons.brightness_3_rounded; // dim — crescent
      case 1:
        return Icons.brightness_5_rounded; // normal — half sun
      case 2:
        return Icons.brightness_7_rounded; // bright — full sun
      default:
        return Icons.brightness_5_rounded;
    }
  }

  // ── Scroll progress ──────────────────────────────────────────────────────────

  /// Maps a 0..1 scroll fraction to a block index, weighting each block's
  /// share of the range by its content length instead of splitting evenly
  /// by count. A sermon with several short intro/scripture blocks followed
  /// by one long body of text renders that long block as the vast majority
  /// of actual scrollable height — an even 1/N split badly undercounts it,
  /// so the reported block index (and therefore the projection screen)
  /// barely moves while the preacher scrolls through the long block. This
  /// was the real cause behind "projection stuck on an early block/scripture
  /// card while the phone keeps advancing" — confirmed 2026-07-24 by
  /// watching a live web session sit on block 2/5 while scrolling continued
  /// through THE BLESSING's ~9000-word closing block.
  int _weightedBlockIndex(double progress, List<SermonBlock> blocks) {
    if (blocks.length <= 1) return 0;
    final weights = blocks.map((b) {
      if (b.type == BlockType.scripture) {
        return 220.0; // rough avg. verse length
      }
      final len = b.content.trim().length;
      return len == 0 ? 40.0 : len.toDouble();
    }).toList();
    final total = weights.fold<double>(0, (a, b) => a + b);
    final target = progress.clamp(0.0, 1.0) * total;
    double cumulative = 0;
    for (var i = 0; i < weights.length; i++) {
      cumulative += weights[i];
      if (target <= cumulative) return i;
    }
    return weights.length - 1;
  }

  void _updateScrollProgress() {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    if (max <= 0) return;
    final progress = (_scrollController.offset / max).clamp(0.0, 1.0);
    if ((progress - _scrollProgress).abs() > 0.004) {
      // Compute current block index from progress
      final sermons = ref.read(sermonProvider).value;
      final sermon = sermons?.firstWhere(
        (s) => s.id == widget.sermonId,
        orElse: () => Sermon(title: ''),
      );
      final contentBlocks =
          sermon?.blocks
              .where(
                (b) => !(b.type == BlockType.text && b.content.trim().isEmpty),
              )
              .toList() ??
          [];
      final total = contentBlocks.length;
      final idx = _weightedBlockIndex(progress, contentBlocks);
      setState(() {
        _scrollProgress = progress;
        _currentBlockIndex = idx;
        _totalContentBlocks = total;
      });

      final now = DateTime.now();
      final dueForBroadcast =
          _lastBroadcastAt == null ||
          now.difference(_lastBroadcastAt!) > const Duration(milliseconds: 150);
      _broadcastSettleTimer?.cancel();
      if (dueForBroadcast) {
        _lastBroadcastAt = now;
        _broadcastCurrentState();
      } else {
        _broadcastSettleTimer = Timer(
          const Duration(milliseconds: 200),
          _broadcastCurrentState,
        );
      }
    }
  }

  // ── Projection broadcast ─────────────────────────────────────────────────────

  /// Derives the "current" visible block from scroll position and broadcasts it.
  void _broadcastCurrentState() {
    if (!_sharing || !preachSessionService.isActive) return;

    final sermons = ref.read(sermonProvider).value;
    if (sermons == null) return;

    final sermon = sermons.firstWhere(
      (s) => s.id == widget.sermonId,
      orElse: () => Sermon(title: ''),
    );

    // Only broadcast non-empty blocks
    final visibleBlocks = sermon.blocks
        .where((b) => !(b.type == BlockType.text && b.content.trim().isEmpty))
        .toList();

    if (visibleBlocks.isEmpty) return;

    final total = visibleBlocks.length;
    final idx = _weightedBlockIndex(_scrollProgress, visibleBlocks);
    final block = visibleBlocks[idx];

    preachSessionService.broadcast(
      PreachPayload(
        sermonId: sermon.id,
        sermonTitle: sermon.title,
        seriesName: sermon.series,
        blockIndex: idx,
        totalBlocks: total,
        blockText: block.content,
        scriptureRef: block.scriptureRef,
        translation: block.translation ?? sermon.defaultTranslation,
        isScripture: block.type == BlockType.scripture,
        fontSize: _fontSize,
      ),
    );
  }

  // ── Timer ────────────────────────────────────────────────────────────────────

  void _startTimer() {
    Future.doWhile(() async {
      await Future.delayed(const Duration(seconds: 1));
      if (!mounted) return false;
      final elapsed = _sermonTimer.elapsed;
      final m = elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
      final s = elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
      if (mounted) setState(() => _timerDisplay = '$m:$s');
      return mounted;
    });
  }

  // ── Theme auto-suggestion ────────────────────────────────────────────────────

  void _checkThemeSuggestion() {
    if (_themeSuggestionShown) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final brightness = MediaQuery.of(context).platformBrightness;
      final pulpitTheme = ref.read(themeProvider);
      final isDark = pulpitTheme.isDark;

      if (brightness == Brightness.dark && !isDark) {
        _showThemeSuggestion(suggestDark: true);
      } else if (brightness == Brightness.light && isDark) {
        _showThemeSuggestion(suggestDark: false);
      }
      _themeSuggestionShown = true;
    });
  }

  void _showThemeSuggestion({required bool suggestDark}) {
    final colors = PulpitColors.of(ref.read(themeProvider));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: colors.card,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 120),
        duration: const Duration(seconds: 5),
        content: Row(
          children: [
            Icon(
              suggestDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
              color: colors.accent,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                suggestDark
                    ? 'Switch to Dark theme for better visibility?'
                    : 'Switch to Light theme?',
                style: PulpitFonts.inter(
                  fontSize: 13,
                  color: colors.textPrimary,
                ),
              ),
            ),
            GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                ScaffoldMessenger.of(context).hideCurrentSnackBar();
                ref
                    .read(themeProvider.notifier)
                    .setTheme(
                      PulpitThemeExtension.of(
                        ref.read(themeProvider).palette,
                        dark: suggestDark,
                      ),
                    );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colors.accent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Switch',
                  style: PulpitFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.background,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Actions ──────────────────────────────────────────────────────────────────

  void _toggleControls() {
    HapticFeedback.lightImpact();
    setState(() => _controlsVisible = !_controlsVisible);
  }

  void _openBibleReader() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BibleReaderScreen(onAddToSermon: _addVerseToSermon),
      ),
    );
  }

  void _openOverlay(String scriptureRef, String translation) {
    HapticFeedback.mediumImpact();
    showScriptureOverlay(
      context: context,
      reference: scriptureRef,
      translation: translation,
      onAddToSermon: _addVerseToSermon,
    );
  }

  Future<void> _addVerseToSermon(
    String scriptureRef,
    String translation,
  ) async {
    final sermons = ref.read(sermonProvider).value;
    if (sermons == null) return;

    final sermon = sermons.firstWhere(
      (s) => s.id == widget.sermonId,
      orElse: () => Sermon(title: 'Not Found'),
    );

    final newBlock = SermonBlock.scripture(
      scriptureRef,
      translation: translation,
    );
    final updated = sermon.copyWith(
      blocks: [...sermon.blocks, newBlock, SermonBlock.text('')],
    );
    await ref.read(sermonProvider.notifier).updateSermon(updated);

    if (mounted) {
      final colors = PulpitColors.of(ref.read(themeProvider));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$scriptureRef added to sermon',
            style: PulpitFonts.inter(color: colors.background),
          ),
          backgroundColor: colors.accent,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 120),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _endSermon(Sermon sermon) async {
    HapticFeedback.mediumImpact();
    final colors = PulpitColors.of(ref.read(themeProvider));
    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: EdgeInsets.fromLTRB(
          24,
          16,
          24,
          MediaQuery.of(ctx).viewInsets.bottom + 32,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 28),
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.mic_off_rounded,
                size: 30,
                color: colors.accent,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'End Sermon',
              style: PulpitFonts.cormorantGaramond(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'You preached for $_timerDisplay.',
              style: PulpitFonts.inter(
                fontSize: 14,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  HapticFeedback.mediumImpact();
                  Navigator.pop(ctx);
                  final updated = sermon.copyWith(
                    status: SermonStatus.preached,
                  );
                  await ref.read(sermonProvider.notifier).updateSermon(updated);
                  if (mounted) {
                    await _showReflectionNotes(updated);
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: _onAccent(colors.accent),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  'Mark as Preached & Exit',
                  style: PulpitFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  Navigator.pop(ctx);
                  if (mounted) context.pop();
                },
                child: Text(
                  'Just Exit',
                  style: PulpitFonts.inter(
                    fontSize: 14,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Reflection notes ─────────────────────────────────────────────────────────

  /// Shows a reflection notes sheet after marking a sermon as preached.
  /// Saves the notes, then exits the screen.
  Future<void> _showReflectionNotes(Sermon sermon) async {
    final colors = PulpitColors.of(ref.read(themeProvider));
    final notesCtrl = TextEditingController(text: sermon.notes ?? '');

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(
            24,
            16,
            24,
            MediaQuery.of(ctx).viewInsets.bottom + 32,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.edit_note_rounded,
                      color: colors.accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Reflection Notes',
                        style: PulpitFonts.cormorantGaramond(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        'How did the sermon go?',
                        style: PulpitFonts.inter(
                          fontSize: 12,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
              TextField(
                controller: notesCtrl,
                autofocus: true,
                maxLines: 5,
                style: PulpitFonts.inter(
                  fontSize: 14,
                  color: colors.textPrimary,
                  height: 1.6,
                ),
                decoration: InputDecoration(
                  hintText:
                      'What worked well? What would you do differently? '
                      'How did the congregation respond?',
                  hintStyle: PulpitFonts.inter(
                    fontSize: 13,
                    color: colors.textSecondary.withValues(alpha: 0.6),
                    height: 1.6,
                  ),
                  filled: true,
                  fillColor: colors.card,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.accent, width: 1.5),
                  ),
                  contentPadding: const EdgeInsets.all(16),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        Navigator.pop(ctx);
                        if (mounted) context.pop();
                      },
                      child: Text(
                        'Skip',
                        style: PulpitFonts.inter(
                          fontSize: 14,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: () async {
                        HapticFeedback.mediumImpact();
                        final text = notesCtrl.text.trim();
                        if (text.isNotEmpty) {
                          final withNotes = sermon.copyWith(notes: text);
                          await ref
                              .read(sermonProvider.notifier)
                              .updateSermon(withNotes);
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) context.pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.accent,
                        foregroundColor: _onAccent(colors.accent),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                      child: Text(
                        'Save & Exit',
                        style: PulpitFonts.inter(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    notesCtrl.dispose();
  }

  // ── Contrast helper ──────────────────────────────────────────────────────────

  static Color _onAccent(Color bg) =>
      bg.computeLuminance() > 0.4 ? const Color(0xFF1A1A1A) : Colors.white;

  // ── Build ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final sermonAsync = ref.watch(sermonProvider);
    final pulpitTheme = ref.watch(themeProvider);
    final colors = PulpitColors.of(pulpitTheme);

    return sermonAsync.when(
      loading: () => _buildLoadingScreen(colors),
      error: (e, _) => _buildLoadingScreen(colors),
      data: (sermons) {
        final sermon = sermons.firstWhere(
          (s) => s.id == widget.sermonId,
          orElse: () => Sermon(title: 'Not Found'),
        );

        return Scaffold(
          backgroundColor: colors.background,
          body: ColorFiltered(
            colorFilter: ColorFilter.matrix([
              _brightness,
              0,
              0,
              0,
              0,
              0,
              _brightness,
              0,
              0,
              0,
              0,
              0,
              _brightness,
              0,
              0,
              0,
              0,
              0,
              1,
              0,
            ]),
            child: Stack(
              children: [
                // ── Sermon content (tap toggles controls) ──────────────────
                GestureDetector(
                  onTap: _toggleControls,
                  child: _buildSermonContent(sermon, colors),
                ),

                // ── Header: timer, section, Bible, progress ────────────────
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _buildHeader(colors),
                ),

                // ── Bottom controls — fade on tap ───────────────────────────
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: AnimatedOpacity(
                    opacity: _controlsVisible ? 1.0 : 0.0,
                    duration: PulpitMotion.slow,
                    curve: PulpitMotion.curve,
                    child: IgnorePointer(
                      ignoring: !_controlsVisible,
                      child: _buildBottomControls(sermon, colors),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Progress bar ─────────────────────────────────────────────────────────────

  Widget _buildHeader(PulpitColors colors) {
    final top = MediaQuery.of(context).padding.top;
    final total = _totalContentBlocks;
    final timerCol = _projectionEnabled ? colors.success : _timerColor(colors);
    final overGoal =
        _goalMinutes > 0 && _sermonTimer.elapsed.inMinutes > _goalMinutes;

    return DecoratedBox(
      // Fades the scrolling manuscript out beneath the header.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colors.background,
            colors.background,
            colors.background.withValues(alpha: 0),
          ],
          stops: const [0, 0.72, 1],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, top + 12, 16, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: 'Time preaching $_timerDisplay',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _timerDisplay,
                          style:
                              PulpitFonts.inter(
                                fontSize: 26,
                                fontWeight: FontWeight.w600,
                                color: overGoal ? timerCol : colors.textPrimary,
                                height: 1.1,
                              ).copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            if (_goalMinutes > 0 || _projectionEnabled) ...[
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: timerCol,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: Text(
                                _headerSubtitle(total),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PulpitFonts.inter(
                                  fontSize: 12,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _roundButton(
                  colors: colors,
                  icon: Icons.menu_book_outlined,
                  label: 'Open Bible',
                  onTap: _openBibleReader,
                ),
              ],
            ),
            if (total > 1) ...[
              const SizedBox(height: 14),
              _buildProgress(colors, total),
            ],
          ],
        ),
      ),
    );
  }

  /// Lets a lead pastor or preacher open the message to their church's
  /// phones. Hidden for anyone without a church they lead.
  Widget _liveToChurchCard(
    Sermon sermon,
    PulpitColors colors,
    StateSetter setSheet,
  ) {
    final MyChurch? mine = ref.read(myChurchProvider).value;
    if (mine == null || !mine.role.leads) return const SizedBox.shrink();
    return Consumer(
      builder: (context, ref, _) => _liveToChurchContent(
        sermon,
        colors,
        setSheet,
        mine,
        // A service that's already live is never cut short.
        _liveToChurch || watchPlan(ref, mine.church.id),
      ),
    );
  }

  Widget _liveToChurchContent(
    Sermon sermon,
    PulpitColors colors,
    StateSetter setSheet,
    MyChurch mine,
    bool planOn,
  ) {
    final name = mine.church.name;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _liveToChurch
                ? kLiveEmber.withValues(alpha: 0.6)
                : colors.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (_liveToChurch)
                  const LiveDot()
                else
                  Icon(Icons.groups_outlined, size: 16, color: colors.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Go Live to $name',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PulpitFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                Transform.scale(
                  scale: 0.82,
                  child: Switch(
                    value: _liveToChurch,
                    activeThumbColor: kLiveEmber,
                    onChanged: !planOn
                        ? null
                        : (on) async {
                            HapticFeedback.selectionClick();
                            await _setLiveToChurch(on, sermon, mine);
                            setSheet(() {});
                          },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                !planOn
                    ? 'Your church’s plan has ended. Renew it from your '
                          'church page to go live again.'
                    : _liveToChurch
                    ? 'Your members can follow along from Home. Scripture and '
                          'points appear on their phones as you reach them.'
                    : 'Members see a Live Now card and follow along on their '
                          'phones. Your notes appear as they do on screen.',
                style: PulpitFonts.inter(
                  fontSize: 12,
                  height: 1.45,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setLiveToChurch(bool on, Sermon sermon, MyChurch mine) async {
    final churchId = mine.church.id;
    if (on) {
      final code = preachSessionService.isActive
          ? preachSessionService.activeCode!
          : await preachSessionService.startSession();
      try {
        await liveService.goLive(
          churchId: churchId,
          code: code,
          sermonTitle: sermon.title,
          seriesName: sermon.series,
        );
      } catch (e) {
        if (!_projectionEnabled) await preachSessionService.stopSession();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Couldn’t reach your church. Check your connection and '
                'try again.',
              ),
            ),
          );
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _liveToChurch = true;
        _liveChurchId = churchId;
        _sessionCode = code;
      });
      _broadcastCurrentState();
    } else {
      setState(() {
        _liveToChurch = false;
        _liveChurchId = null;
      });
      liveService.end(churchId).catchError((_) {});
      if (!_projectionEnabled) {
        await preachSessionService.stopSession();
        if (mounted) setState(() => _sessionCode = '');
      }
    }
  }

  String _headerSubtitle(int total) {
    final parts = <String>[];
    if (_liveToChurch) {
      parts.add('Live to church');
    } else if (_projectionEnabled) {
      parts.add('On screen');
    } else if (_goalMinutes > 0) {
      parts.add('of $_goalMinutes min');
    }
    final passages = _scripturePosition();
    if (passages != null) parts.add(passages);
    return parts.isEmpty ? 'Preaching' : parts.join(' \u00B7 ');
  }

  /// "Scripture 2 of 4": which passage the preacher is on or heading to.
  /// Plain text between passages is not counted as its own section.
  String? _scripturePosition() {
    final sermon = ref
        .read(sermonProvider)
        .value
        ?.where((s) => s.id == widget.sermonId)
        .firstOrNull;
    if (sermon == null) return null;
    final content = sermon.blocks
        .where((b) => !(b.type == BlockType.text && b.content.trim().isEmpty))
        .toList();
    final total = content.where((b) => b.type == BlockType.scripture).length;
    if (total == 0) return null;
    final upTo = (_currentBlockIndex + 1).clamp(0, content.length);
    final seen = content
        .take(upTo)
        .where((b) => b.type == BlockType.scripture)
        .length;
    return 'Scripture ${seen.clamp(1, total)} of $total';
  }

  Widget _buildProgress(PulpitColors colors, int total) {
    // Segments for short sermons; a smooth bar once segments get too thin.
    if (total <= 20) {
      return Row(
        children: [
          for (var i = 0; i < total; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: AnimatedContainer(
                duration: PulpitMotion.standard,
                curve: PulpitMotion.curve,
                height: 3,
                decoration: BoxDecoration(
                  color: i <= _currentBlockIndex
                      ? colors.accent
                      : colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ],
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: LinearProgressIndicator(
        value: _scrollProgress,
        minHeight: 3,
        backgroundColor: colors.border,
        valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
      ),
    );
  }

  Widget _roundButton({
    required PulpitColors colors,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? foreground,
    Color? background,
    Color? borderColor,
    double size = 48,
  }) {
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: background ?? colors.card,
          shape: CircleBorder(
            side: BorderSide(color: borderColor ?? colors.border),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () {
              HapticFeedback.lightImpact();
              onTap();
            },
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                icon,
                size: 20,
                color: foreground ?? colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Block counter badge ───────────────────────────────────────────────────────

  Widget _buildLoadingScreen(PulpitColors colors) {
    return Scaffold(
      backgroundColor: colors.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: colors.accent),
            const SizedBox(height: 20),
            Text(
              'Preparing sermon...',
              style: PulpitFonts.cormorantGaramond(
                fontSize: 18,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Timer chip — top-left, always visible ───────────────────────────────────

  // ── Bible chip — top-right, always visible ───────────────────────────────────

  // ── Shared frosted glass chip shell ─────────────────────────────────────────

  // ── Bottom pill — ← | ⚙ | End (frosted, toggles with controls) ─────────────

  Widget _buildBottomControls(Sermon sermon, PulpitColors colors) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            colors.background,
            colors.background,
            colors.background.withValues(alpha: 0),
          ],
          stops: const [0, 0.6, 1],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 32, 20, bottom + 16),
        child: Row(
          children: [
            _roundButton(
              colors: colors,
              icon: Icons.arrow_back_rounded,
              label: 'Back to sermon',
              size: 56,
              onTap: () => context.pop(),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 56,
                child: OutlinedButton.icon(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    _showPreachSettings(sermon, colors);
                  },
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Settings'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.textPrimary,
                    backgroundColor: colors.card,
                    side: BorderSide(color: colors.border),
                    shape: const StadiumBorder(),
                    textStyle: PulpitFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              height: 56,
              child: FilledButton(
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  _endSermon(sermon);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: colors.error.withValues(alpha: 0.14),
                  foregroundColor: colors.error,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  textStyle: PulpitFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('End'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Preaching settings sheet ─────────────────────────────────────────────────

  void _showPreachSettings(Sermon sermon, PulpitColors colors) {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      // Was a fixed, non-scrollable Column — fine until "Project to Screen"
      // is toggled on, which adds the code box + share-text and pushed
      // "Sermon Goal" off the bottom of the sheet on shorter phones
      // (reported: "BOTTOM OVERFLOWED BY 49 PIXELS" on the SM A125F).
      // isScrollControlled lets the sheet grow past the default ~half-screen
      // cap, and the SingleChildScrollView below means it scrolls instead of
      // hard-overflowing if content still exceeds that on very short screens.
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.9,
          ),
          padding: EdgeInsets.fromLTRB(
            24,
            16,
            24,
            MediaQuery.of(ctx).viewInsets.bottom + 32,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Handle
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Preaching Settings',
                  style: PulpitFonts.cormorantGaramond(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 24),

                // ── Font size ──────────────────────────────────
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.format_size_rounded,
                        size: 16,
                        color: colors.accent,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Font Size',
                        style: PulpitFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: colors.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      // A−
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          final v = (_fontSize - 2).clamp(16.0, 40.0);
                          setState(() => _fontSize = v);
                          setSheet(() {});
                          _saveFontSize(v);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: colors.background,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: colors.border),
                          ),
                          child: Icon(
                            Icons.text_decrease_rounded,
                            size: 16,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${_fontSize.toInt()}',
                        style: PulpitFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      // A+
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          final v = (_fontSize + 2).clamp(16.0, 40.0);
                          setState(() => _fontSize = v);
                          setSheet(() {});
                          _saveFontSize(v);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: colors.background,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: colors.border),
                          ),
                          child: Icon(
                            Icons.text_increase_rounded,
                            size: 16,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // ── Brightness ─────────────────────────────────
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.border),
                  ),
                  child: Row(
                    children: [
                      Icon(_brightnessIcon, size: 16, color: colors.accent),
                      const SizedBox(width: 10),
                      Text(
                        'Brightness',
                        style: PulpitFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: colors.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      // Three level buttons
                      ...List.generate(3, (i) {
                        final labels = ['Dim', 'Normal', 'Bright'];
                        final isSelected = _brightnessLevelIndex == i;
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _brightnessLevelIndex = i);
                            setSheet(() {});
                          },
                          child: Container(
                            margin: const EdgeInsets.only(left: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? colors.accent
                                  : colors.background,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSelected
                                    ? colors.accent
                                    : colors.border,
                              ),
                            ),
                            child: Text(
                              labels[i],
                              style: PulpitFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: isSelected
                                    ? _onAccent(colors.accent)
                                    : colors.textSecondary,
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // ── Project to screen ──────────────────────────
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _projectionEnabled
                          ? const Color(0xFF4CAF50)
                          : colors.border,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _projectionEnabled
                                ? Icons.cast_connected_rounded
                                : Icons.cast_rounded,
                            size: 16,
                            color: _projectionEnabled
                                ? const Color(0xFF4CAF50)
                                : colors.accent,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Project to Screen',
                            style: PulpitFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: colors.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Transform.scale(
                            scale: 0.82,
                            child: Switch(
                              value: _projectionEnabled,
                              activeThumbColor: const Color(0xFF4CAF50),
                              onChanged: (val) async {
                                HapticFeedback.selectionClick();
                                if (val) {
                                  final code = preachSessionService.isActive
                                      ? preachSessionService.activeCode!
                                      : await preachSessionService
                                            .startSession();
                                  setState(() {
                                    _projectionEnabled = true;
                                    _sessionCode = code;
                                  });
                                  setSheet(() {});
                                  // Immediately send the current state
                                  _broadcastCurrentState();
                                } else {
                                  // The church may still be following on
                                  // the same session.
                                  if (!_liveToChurch) {
                                    await preachSessionService.stopSession();
                                  }
                                  setState(() {
                                    _projectionEnabled = false;
                                    if (!_liveToChurch) _sessionCode = '';
                                  });
                                  setSheet(() {});
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      if (_projectionEnabled && _sessionCode.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: colors.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colors.border),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.wifi_tethering_rounded,
                                size: 14,
                                color: Color(0xFF4CAF50),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Code: ',
                                style: PulpitFonts.inter(
                                  fontSize: 13,
                                  color: colors.textSecondary,
                                ),
                              ),
                              Text(
                                _sessionCode,
                                style: PulpitFonts.inter(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: colors.accent,
                                  letterSpacing: 4,
                                ),
                              ),
                              const Spacer(),
                              // Real share sheet — sends the full join link
                              // (buildProjectionJoinLink) so the projectionist
                              // taps a link instead of having the 6 characters
                              // read aloud and re-typed by hand.
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  SharePlus.instance.share(
                                    ShareParams(
                                      sharePositionOrigin: shareOrigin(),
                                      text:
                                          'Connect to the sermon projection: '
                                          '${buildProjectionJoinLink(_sessionCode)}',
                                    ),
                                  );
                                },
                                child: Icon(
                                  Icons.ios_share_rounded,
                                  size: 16,
                                  color: colors.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 14),
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  Clipboard.setData(
                                    ClipboardData(text: _sessionCode),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Code $_sessionCode copied',
                                        style: PulpitFonts.inter(
                                          color: colors.background,
                                        ),
                                      ),
                                      backgroundColor: colors.accent,
                                      behavior: SnackBarBehavior.floating,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      margin: const EdgeInsets.fromLTRB(
                                        16,
                                        0,
                                        16,
                                        100,
                                      ),
                                      duration: const Duration(seconds: 2),
                                    ),
                                  );
                                },
                                child: Icon(
                                  Icons.copy_rounded,
                                  size: 16,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Share the link or code with your projectionist',
                          style: PulpitFonts.inter(
                            fontSize: 11,
                            color: colors.textSecondary,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                        const SizedBox(height: 12),
                        // Same-room handoff alternative to reading the code
                        // aloud — scan instead of type. Kept small/inline
                        // since the sheet is already scrollable (see the
                        // isScrollControlled fix above).
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: colors.border),
                            ),
                            child: QrImageView(
                              data: buildProjectionJoinLink(_sessionCode),
                              size: 96,
                              backgroundColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // ── Live to church ─────────────────────────────
                _liveToChurchCard(sermon, colors, setSheet),

                // ── Timer goal ─────────────────────────────────
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.flag_rounded,
                            size: 16,
                            color: colors.accent,
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Sermon Goal',
                                style: PulpitFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: colors.textPrimary,
                                ),
                              ),
                              Text(
                                _goalMinutes == 0
                                    ? 'No goal set'
                                    : '$_goalMinutes min target',
                                style: PulpitFonts.inter(
                                  fontSize: 11,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          // −5 button
                          GestureDetector(
                            onTap: _goalMinutes > 0
                                ? () {
                                    HapticFeedback.selectionClick();
                                    final v = (_goalMinutes - 5).clamp(0, 90);
                                    setState(() => _goalMinutes = v);
                                    setSheet(() {});
                                    _saveGoal(v);
                                  }
                                : null,
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: _goalMinutes > 0
                                    ? colors.background
                                    : colors.background.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colors.border),
                              ),
                              child: Icon(
                                Icons.remove_rounded,
                                size: 14,
                                color: _goalMinutes > 0
                                    ? colors.textSecondary
                                    : colors.textSecondary.withValues(
                                        alpha: 0.3,
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 44,
                            child: Text(
                              _goalMinutes == 0 ? 'Off' : '$_goalMinutes',
                              textAlign: TextAlign.center,
                              style: PulpitFonts.inter(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: _goalMinutes == 0
                                    ? colors.textSecondary
                                    : colors.accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          // +5 button
                          GestureDetector(
                            onTap: _goalMinutes < 90
                                ? () {
                                    HapticFeedback.selectionClick();
                                    final v = _goalMinutes == 0
                                        ? 15
                                        : (_goalMinutes + 5).clamp(5, 90);
                                    setState(() => _goalMinutes = v);
                                    setSheet(() {});
                                    _saveGoal(v);
                                  }
                                : null,
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: colors.background,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colors.border),
                              ),
                              child: Icon(
                                Icons.add_rounded,
                                size: 14,
                                color: _goalMinutes < 90
                                    ? colors.textSecondary
                                    : colors.textSecondary.withValues(
                                        alpha: 0.3,
                                      ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      // Color legend — only when goal is set
                      if (_goalMinutes > 0) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _goalDot(const Color(0xFF22C55E), 'On track'),
                            const SizedBox(width: 12),
                            _goalDot(const Color(0xFFF97316), 'Within 3 min'),
                            const SizedBox(width: 12),
                            _goalDot(const Color(0xFFEF4444), 'Over goal'),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _goalDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: PulpitFonts.inter(
            fontSize: 10,
            color: color,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  // ── Sermon content ───────────────────────────────────────────────────────────

  Widget _buildSermonContent(Sermon sermon, PulpitColors colors) {
    // ref.watch (not ref.read) so the preaching screen reflects a font
    // change made in Settings without needing to be re-opened — read()
    // only reflects the value at whatever moment this last happened to
    // rebuild for some other reason.
    final editorFont = ref.watch(editorFontProvider);
    return SingleChildScrollView(
      controller: _scrollController,
      physics: const ClampingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        24,
        MediaQuery.of(context).padding.top + 116, // below the header
        24,
        180, // room for the bottom controls
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            sermon.title,
            style: PulpitType.headline(colors, size: _fontSize + 16),
          ).animate().fadeIn(duration: 500.ms).slideY(begin: 0.1, end: 0),
          const SizedBox(height: 8),
          const SizedBox(height: 14),
          Container(
            width: 56,
            height: 3,
            decoration: BoxDecoration(
              gradient: colors.chromeGradient,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 32),
          ...sermon.blocks.asMap().entries.map((entry) {
            final index = entry.key;
            final block = entry.value;
            final delay = Duration(milliseconds: 100 + index * 50);

            if (block.type == BlockType.text) {
              return _buildTextBlock(
                block,
                colors,
                editorFont,
              ).animate().fadeIn(duration: 500.ms, delay: delay);
            } else {
              return _buildScriptureChip(
                    block,
                    sermon.defaultTranslation,
                    colors,
                  )
                  .animate()
                  .fadeIn(duration: 400.ms, delay: delay)
                  .scale(
                    begin: const Offset(0.95, 0.95),
                    end: const Offset(1, 1),
                  );
            }
          }),
        ],
      ),
    );
  }

  Widget _buildTextBlock(
    SermonBlock block,
    PulpitColors colors,
    EditorFont editorFont,
  ) {
    if (block.content.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        block.content,
        style: editorFont.bodyStyle(
          fontSize: _fontSize,
          color: colors.textPrimary,
          height: 1.9,
        ),
      ),
    );
  }

  /// Scripture gets the stage: a Living Light panel the width of the
  /// screen, the reference as a light headline, every verse numbered in
  /// large Literata. Your words around it stay in your notes font.
  Widget _buildScriptureChip(
    SermonBlock block,
    String defaultTranslation,
    PulpitColors colors,
  ) {
    final scriptureRef = block.scriptureRef ?? block.content;
    final translation = block.translation ?? defaultTranslation;
    final palette = ref.read(themeProvider).palette;
    final split = scriptureRef.lastIndexOf(' ');
    final bookPart = split > 0
        ? scriptureRef.substring(0, split)
        : scriptureRef;
    final numberPart = split > 0
        ? scriptureRef.substring(split + 1).replaceAll('-', '–')
        : '';
    final canProject = _sharing && preachSessionService.isActive;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: LivingLight(
        palette: palette,
        radius: 20,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'READ ALOUD',
                    style: PulpitType.eyebrow(LivingLight.inkSoft),
                  ),
                ),
                Text(
                  translation,
                  style: PulpitType.eyebrow(LivingLight.inkSoft),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: numberPart.isEmpty ? bookPart : '$bookPart '),
                  if (numberPart.isNotEmpty)
                    TextSpan(
                      text: numberPart,
                      style: PulpitFonts.scripture(
                        fontStyle: FontStyle.italic,
                        color: LivingLight.tones(palette).glow,
                      ),
                    ),
                ],
              ),
              style: PulpitFonts.display(
                fontSize: _fontSize + 8,
                fontWeight: FontWeight.w300,
                height: 1.1,
                letterSpacing: -0.4,
                color: LivingLight.ink,
              ),
            ),
            const SizedBox(height: 14),
            FutureBuilder<ScripturePassage?>(
              future: _loadScripturePreview(scriptureRef, translation),
              builder: (ctx, snap) {
                final verses = snap.data?.verses ?? const <ScriptureVerse>[];
                if (verses.isEmpty) {
                  return snap.connectionState == ConnectionState.waiting
                      ? const LinearProgressIndicator(minHeight: 2)
                      : Text(
                          'Passage text unavailable offline. Read from your Bible.',
                          style: PulpitType.caption(
                            colors,
                          ).copyWith(color: LivingLight.inkSoft),
                        );
                }
                return Text.rich(
                  TextSpan(
                    children: [
                      for (final v in verses) ...[
                        TextSpan(
                          text: '${v.verseNumber} ',
                          style: PulpitFonts.inter(
                            fontSize: (_fontSize * 0.55).clamp(11.0, 22.0),
                            fontWeight: FontWeight.w700,
                            color: LivingLight.tones(palette).glow,
                          ),
                        ),
                        TextSpan(text: '${v.text.trim()} '),
                      ],
                    ],
                  ),
                  style: PulpitFonts.scripture(
                    fontSize: _fontSize + 3,
                    height: 1.5,
                    color: LivingLight.ink,
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (canProject) ...[
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFF1EBDF),
                        foregroundColor: const Color(0xFF17130C),
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        textStyle: PulpitFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: () => _projectScripture(block, translation),
                      child: const Text('Show on Screen'),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: LivingLight.ink,
                      minimumSize: const Size(0, 46),
                      side: BorderSide(
                        color: LivingLight.ink.withValues(alpha: 0.25),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: PulpitFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: () => _openOverlay(scriptureRef, translation),
                    child: const Text('Other Translations'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Sends this passage to the media desk now, ahead of the scroll position.
  void _projectScripture(SermonBlock block, String translation) {
    HapticFeedback.mediumImpact();
    final sermon = ref
        .read(sermonProvider)
        .value
        ?.where((s) => s.id == widget.sermonId)
        .firstOrNull;
    if (sermon == null) return;
    final visible = sermon.blocks
        .where((b) => !(b.type == BlockType.text && b.content.trim().isEmpty))
        .toList();
    final idx = visible.indexWhere((b) => b.id == block.id);
    preachSessionService.broadcast(
      PreachPayload(
        sermonId: sermon.id,
        sermonTitle: sermon.title,
        seriesName: sermon.series,
        blockIndex: idx < 0 ? 0 : idx,
        totalBlocks: visible.length,
        blockText: block.content,
        scriptureRef: block.scriptureRef,
        translation: translation,
        isScripture: true,
        fontSize: _fontSize,
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${block.scriptureRef ?? 'Scripture'} is on screen'),
      ),
    );
  }
}
