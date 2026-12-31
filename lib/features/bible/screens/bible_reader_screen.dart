import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/bible_books.dart';
import '../../../core/constants/highlight_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/scripture_model.dart';
import '../../../data/services/scripture_service.dart';
import '../../../shared/state/theme_provider.dart';
import '../../editor/widgets/scripture_sheet.dart';
import '../../library/screens/concordance_screen.dart';
import '../../library/screens/highlights_screen.dart';
import '../data/highlights_service.dart';
import '../widgets/bible_nav_panel.dart';
import '../widgets/scripture_overlay.dart';

const List<Map<String, String>> _kBibleTranslations = [
  {'code': 'KJV', 'name': 'King James Version'},
  {'code': 'NIV', 'name': 'New International Version'},
  {'code': 'AMP', 'name': 'Amplified Bible'},
  {'code': 'ESV', 'name': 'English Standard Version'},
  {'code': 'NLT', 'name': 'New Living Translation'},
  {'code': 'NKJV', 'name': 'New King James Version'},
];

/// A flat global chapter index: a list of (book name, chapter number) tuples
/// spanning every chapter of every book in [bibleBooks]. Used by the PageView
/// to enable smooth swipe-paging across book boundaries.
class _ChapterPos {
  final String book;
  final int chapter;
  const _ChapterPos(this.book, this.chapter);
}

final List<_ChapterPos> _kGlobalChapterIndex = () {
  final list = <_ChapterPos>[];
  for (final book in bibleBooks) {
    for (var i = 1; i <= book.chapters.length; i++) {
      list.add(_ChapterPos(book.name, i));
    }
  }
  return list;
}();

int _indexFor(String book, int chapter) {
  final idx = _kGlobalChapterIndex.indexWhere(
    (p) => p.book == book && p.chapter == chapter,
  );
  return idx < 0 ? 0 : idx;
}

/// Full-screen Bible reader with swipe-paging across all 66 books.
class BibleReaderScreen extends ConsumerStatefulWidget {
  final String? initialBook;
  final int? initialChapter;
  final String? initialTranslation;
  final int? initialVerse;
  final void Function(String reference, String translation)? onAddToSermon;

  const BibleReaderScreen({
    super.key,
    this.initialBook,
    this.initialChapter,
    this.initialTranslation,
    this.initialVerse,
    this.onAddToSermon,
    this.embedded = false,
  });

  /// True beside the sermon editor on desktop: no Back button, no book list.
  final bool embedded;

  @override
  ConsumerState<BibleReaderScreen> createState() => _BibleReaderScreenState();
}

class _BibleReaderScreenState extends ConsumerState<BibleReaderScreen> {
  late PageController _pageController;
  late int _currentPage;
  late String _translation;
  int? _initialTargetVerse;

  // Per-page caches so swiping back doesn't refetch.
  final Map<int, List<ScriptureVerse>> _chapterCache = {};
  final Map<int, bool> _loadingPages = {};

  // verseNumber -> colorKey for whichever chapter is currently on screen.
  // HighlightsService and its Supabase table already existed but were never
  // actually wired to any screen — this is the read side of finally using it.
  Map<int, String> _currentHighlights = {};

  // ── Verse selection ──────────────────────────────────────────────────────
  // Replaces the old long-press-only "verse menu" bottom sheet (which had
  // grown to 5-6 stacked buttons and started overflowing off small screens).
  // Tapping a verse now selects it immediately and shows a compact action
  // bar in the footer's place — tapping further verses extends the
  // selection to as many as the pastor wants, YouVersion-style but with
  // highlight + translation compare unified into the same bar instead of
  // being separate flows.
  Set<int> _selectedVerses = {};

  // Verse numbers whose highlight was just toggled by an explicit user
  // action (as opposed to highlight data simply finishing its async load on
  // chapter open) — drives the one-shot pulse animation in [_VerseRow].
  // Cleared a beat after the pulse would have finished playing.
  Set<int> _justChangedVerses = {};

  static const String _kBookKey = 'bible_reader_book';
  static const String _kChapterKey = 'bible_reader_chapter';
  static const String _kTranslationKey = 'bible_reader_translation';

  _ChapterPos get _currentPos => _kGlobalChapterIndex[_currentPage];
  String get _book => _currentPos.book;
  int get _chapter => _currentPos.chapter;

  @override
  void initState() {
    super.initState();
    _translation = widget.initialTranslation ?? 'KJV';
    _initialTargetVerse = widget.initialVerse;

    final initialBook = widget.initialBook ?? 'John';
    final initialChapter = widget.initialChapter ?? 1;
    _currentPage = _indexFor(initialBook, initialChapter);
    _pageController = PageController(initialPage: _currentPage);

    // Restore previously saved position only when caller didn't supply one.
    if (widget.initialBook == null) {
      _restorePosition();
    }
    _loadPage(_currentPage);
    // Prefetch neighbours for snappy swipe.
    _loadPage(_currentPage - 1);
    _loadPage(_currentPage + 1);
    _loadHighlights();
  }

  Future<void> _loadHighlights() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;
    try {
      final map = await highlightsService.fetchHighlights(
        userId: userId,
        book: _book,
        chapter: _chapter,
      );
      if (mounted) setState(() => _currentHighlights = map);
    } catch (_) {
      // Not signed in / offline — just show no highlights rather than error.
    }
  }

  Future<void> _restorePosition() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final book = prefs.getString(_kBookKey);
      final chapter = prefs.getInt(_kChapterKey);
      final translation = prefs.getString(_kTranslationKey);
      if (!mounted || book == null) return;
      final page = _indexFor(book, chapter ?? 1);
      setState(() {
        _translation = translation ?? _translation;
        _currentPage = page;
      });
      _pageController.jumpToPage(page);
      _loadPage(page);
      _loadPage(page - 1);
      _loadPage(page + 1);
    } catch (_) {}
  }

  Future<void> _savePosition() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kBookKey, _book);
      await prefs.setInt(_kChapterKey, _chapter);
      await prefs.setString(_kTranslationKey, _translation);
    } catch (_) {}
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  int _cacheKey(int page) => page * 100 + _translationIndex();
  int _translationIndex() =>
      _kBibleTranslations.indexWhere((t) => t['code'] == _translation);

  Future<void> _loadPage(int page) async {
    if (page < 0 || page >= _kGlobalChapterIndex.length) return;
    final key = _cacheKey(page);
    if (_chapterCache.containsKey(key) || _loadingPages[key] == true) return;
    _loadingPages[key] = true;
    try {
      final pos = _kGlobalChapterIndex[page];
      final verses = await scriptureService.getChapter(
        pos.book,
        pos.chapter,
        _translation,
      );
      if (!mounted) return;
      setState(() {
        _chapterCache[key] = verses;
        _loadingPages[key] = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingPages[key] = false);
    }
  }

  void _onPageChanged(int page) {
    HapticFeedback.selectionClick();
    setState(() {
      _currentPage = page;
      _selectedVerses = {};
    });
    _savePosition();
    // Prefetch neighbours.
    _loadPage(page - 1);
    _loadPage(page + 1);
    _currentHighlights = {};
    _loadHighlights();
  }

  Future<void> _switchTranslation(String code) async {
    if (code == _translation) return;
    HapticFeedback.selectionClick();
    setState(() => _translation = code);
    _loadPage(_currentPage);
    _loadPage(_currentPage - 1);
    _loadPage(_currentPage + 1);
    _savePosition();
  }

  void _jumpTo(String book, int chapter, {int? verse}) {
    final page = _indexFor(book, chapter);
    setState(() {
      _currentPage = page;
      _initialTargetVerse = verse;
      _selectedVerses = {};
    });
    // Straight to the chapter: animating would page through every chapter
    // in between (dozens of them) and land after the verse scroll gave up.
    _pageController.jumpToPage(page);
    _loadPage(page);
    _savePosition();
    _currentHighlights = {};
    _loadHighlights();
  }

  // ── Verse selection handlers ─────────────────────────────────────────────

  void _onVerseTap(ScriptureVerse verse) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedVerses.contains(verse.verseNumber)) {
        _selectedVerses.remove(verse.verseNumber);
      } else {
        _selectedVerses.add(verse.verseNumber);
      }
    });
  }

  void _clearSelection() => setState(() => _selectedVerses = {});

  List<ScriptureVerse> get _currentChapterVerses =>
      _chapterCache[_cacheKey(_currentPage)] ?? const [];

  /// Selected verse objects, in verse-number order, actually resolved
  /// against the loaded chapter (not just the bare numbers).
  List<ScriptureVerse> _resolvedSelectedVerses() {
    final byNumber = {for (final v in _currentChapterVerses) v.verseNumber: v};
    final nums = _selectedVerses.toList()..sort();
    return [
      for (final n in nums)
        if (byNumber[n] != null) byNumber[n]!,
    ];
  }

  /// Groups selected verse numbers into contiguous runs, e.g. {1,2,3,7} ->
  /// [(1,3), (7,7)] — lets "Genesis 3:1-3, 7" read as a real reference
  /// instead of one row per verse, while still supporting arbitrary,
  /// non-contiguous multi-select.
  List<(int, int)> _contiguousRuns() {
    final nums = _selectedVerses.toList()..sort();
    final runs = <(int, int)>[];
    for (final n in nums) {
      if (runs.isNotEmpty && runs.last.$2 == n - 1) {
        runs[runs.length - 1] = (runs.last.$1, n);
      } else {
        runs.add((n, n));
      }
    }
    return runs;
  }

  List<String> _selectionRefs() => _contiguousRuns()
      .map(
        (r) => r.$1 == r.$2
            ? '$_book $_chapter:${r.$1}'
            : '$_book $_chapter:${r.$1}-${r.$2}',
      )
      .toList();

  String _selectionLabel() {
    final refs = _selectionRefs();
    if (refs.isEmpty) return '';
    return refs.map((r) => r.replaceFirst('$_book $_chapter:', '')).join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = PulpitColors.of(ref.watch(themeProvider));
    final selecting = _selectedVerses.isNotEmpty;

    // With a mouse the chapter arrows live in the header, clear of the text.
    Widget reader({required bool headerArrows}) => Column(
      children: [
        _buildHeader(colors, arrows: headerArrows),
        Expanded(
          child: Stack(
            children: [
              PageView.builder(
                controller: _pageController,
                physics: const BouncingScrollPhysics(),
                onPageChanged: _onPageChanged,
                itemCount: _kGlobalChapterIndex.length,
                // Plain flat swipe between chapters, by Solomon's call.
                itemBuilder: (context, page) => _buildChapterPage(page, colors),
              ),
              if (!selecting && !headerArrows) ...[
                Positioned(
                  left: 16,
                  bottom: 16,
                  child: _chapterArrow(colors, back: true),
                ),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: _chapterArrow(colors, back: false),
                ),
              ],
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(0, 0.15),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                  child: selecting
                      ? _buildSelectionBar(colors)
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = !widget.embedded && box.maxWidth >= 760;
            final page = Row(
              children: [
                if (wide)
                  BibleNavPanel(
                    colors: colors,
                    book: _book,
                    chapter: _chapter,
                    onOpen: _jumpTo,
                  ),
                // Lines stay a comfortable length however wide the window.
                Expanded(
                  key: const ValueKey('reader'),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: reader(headerArrows: wide || widget.embedded),
                    ),
                  ),
                ),
              ],
            );
            if (!wide) return page;
            return CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                    _turnChapter(back: true),
                const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                    _turnChapter(back: false),
              },
              child: Focus(autofocus: true, child: page),
            );
          },
        ),
      ),
    );
  }

  void _turnChapter({required bool back}) {
    HapticFeedback.selectionClick();
    back
        ? _pageController.previousPage(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          )
        : _pageController.nextPage(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
  }

  /// Floating round arrows in the bottom corners: the chapter turns without
  /// a toolbar strip eating reading space.
  Widget _chapterArrow(PulpitColors colors, {required bool back}) {
    final enabled = back
        ? _currentPage > 0
        : _currentPage < _kGlobalChapterIndex.length - 1;
    return AnimatedOpacity(
      opacity: enabled ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: IgnorePointer(
        ignoring: !enabled,
        child: Material(
          color: colors.card,
          shape: CircleBorder(side: BorderSide(color: colors.border)),
          clipBehavior: Clip.antiAlias,
          child: IconButton(
            tooltip: back ? 'Previous chapter' : 'Next chapter',
            onPressed: () => _turnChapter(back: back),
            icon: Icon(
              back
                  ? PhosphorIconsLight.caretLeft
                  : PhosphorIconsLight.caretRight,
              size: 20,
              color: colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  /// Floats over the text once a verse is tapped: the passage, highlight
  /// colours, then what you can do with it.
  Widget _buildSelectionBar(PulpitColors colors) {
    final count = _selectedVerses.length;
    final canAdd = widget.onAddToSermon != null;
    final currentColorKey = count == 1
        ? _currentHighlights[_selectedVerses.first]
        : null;

    return Container(
      key: const ValueKey('selection'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: colors.isDark ? 0.45 : 0.12),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$_book $_chapter:${_selectionLabel()}'
                      .replaceAll('-', '–')
                      .toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitType.eyebrow(colors.accent),
                ),
              ),
              Text(
                '${count == 1 ? '1 verse' : '$count verses'} · $_translation',
                style: PulpitType.caption(colors),
              ),
              IconButton(
                tooltip: 'Clear selection',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  HapticFeedback.lightImpact();
                  _clearSelection();
                },
                icon: Icon(
                  PhosphorIconsLight.x,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final entry in kHighlightColors.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Semantics(
                      button: true,
                      selected: currentColorKey == entry.key,
                      label: 'Highlight ${entry.key}',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _applyHighlight(entry.key),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: entry.value,
                            shape: BoxShape.circle,
                            border: currentColorKey == entry.key
                                ? Border.all(
                                    color: colors.textPrimary,
                                    width: 2,
                                  )
                                : null,
                          ),
                          child: currentColorKey == entry.key
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 15,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                if (currentColorKey != null)
                  IconButton(
                    tooltip: 'Remove highlight',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _applyHighlight(null),
                    icon: Icon(
                      PhosphorIconsLight.eraser,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Row(
              children: [
                _selectionAction(
                  colors,
                  icon: PhosphorIconsLight.copy,
                  label: 'Copy',
                  onTap: _copySelection,
                ),
                _selectionAction(
                  colors,
                  icon: PhosphorIconsLight.columns,
                  label: 'Compare',
                  onTap: _compareSelectionTranslations,
                ),
                if (count == 1)
                  _selectionAction(
                    colors,
                    icon: PhosphorIconsLight.link,
                    label: 'Cross-refs',
                    onTap: () {
                      final scriptureRef =
                          '$_book $_chapter:${_selectedVerses.first}';
                      _clearSelection();
                      showScriptureOverlay(
                        context: context,
                        reference: scriptureRef,
                        translation: _translation,
                        onAddToSermon: widget.onAddToSermon,
                      );
                    },
                  ),
                if (canAdd) ...[
                  const SizedBox(width: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.isDark
                          ? const Color(0xFFF1EBDF)
                          : colors.textPrimary,
                      foregroundColor: colors.isDark
                          ? const Color(0xFF17130C)
                          : colors.background,
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: PulpitFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      _addSelectionToSermon();
                    },
                    child: const Text('Add to Sermon'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _selectionAction(
    PulpitColors colors, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: colors.textPrimary),
              const SizedBox(height: 4),
              Text(
                label,
                style: PulpitFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One pill holds where you are: tap the book and chapter to go anywhere,
  /// tap the version to change it. Highlights and Concordance sit beside it.
  Widget _buildHeader(PulpitColors colors, {required bool arrows}) {
    final canPop = !widget.embedded && Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(canPop ? 4 : 16, 6, 6, 4),
      child: Row(
        children: [
          if (canPop)
            IconButton(
              tooltip: widget.onAddToSermon != null ? 'Back to sermon' : 'Back',
              onPressed: () {
                HapticFeedback.lightImpact();
                _savePosition();
                Navigator.of(context).pop();
              },
              icon: Icon(
                PhosphorIconsLight.caretLeft,
                size: 22,
                color: colors.textPrimary,
              ),
            ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Material(
                color: colors.card,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        _showGoTo(colors);
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 150),
                          child: Text(
                            '$_book $_chapter',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PulpitFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(width: 1, height: 18, color: colors.border),
                    InkWell(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        _showTranslationPicker(colors);
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 11, 14, 11),
                        child: Text(
                          _translation,
                          style: PulpitFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.accent,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (arrows) ...[
            IconButton(
              tooltip: 'Previous chapter',
              onPressed: _currentPage > 0
                  ? () => _turnChapter(back: true)
                  : null,
              icon: const Icon(PhosphorIconsLight.caretLeft, size: 20),
              color: colors.textPrimary,
            ),
            IconButton(
              tooltip: 'Next chapter',
              onPressed: _currentPage < _kGlobalChapterIndex.length - 1
                  ? () => _turnChapter(back: false)
                  : null,
              icon: const Icon(PhosphorIconsLight.caretRight, size: 20),
              color: colors.textPrimary,
            ),
          ],
          IconButton(
            tooltip: 'Search the Bible',
            onPressed: () {
              HapticFeedback.lightImpact();
              _showGoTo(colors);
            },
            icon: Icon(
              PhosphorIconsLight.magnifyingGlass,
              size: 22,
              color: colors.textPrimary,
            ),
          ),
          IconButton(
            tooltip: 'Highlights',
            onPressed: () {
              HapticFeedback.lightImpact();
              _savePosition();
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => HighlightsScreen(
                    onJumpTo: (book, chapter, verse) {
                      _jumpTo(book, chapter, verse: verse);
                    },
                  ),
                ),
              );
            },
            icon: Icon(
              PhosphorIconsLight.highlighter,
              size: 22,
              color: colors.textPrimary,
            ),
          ),
          IconButton(
            tooltip: 'Concordance',
            onPressed: () {
              HapticFeedback.lightImpact();
              _savePosition();
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ConcordanceScreen()),
              );
            },
            icon: Icon(
              PhosphorIconsLight.listMagnifyingGlass,
              size: 22,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChapterPage(int page, PulpitColors colors) {
    final pos = _kGlobalChapterIndex[page];
    final key = _cacheKey(page);
    final verses = _chapterCache[key];
    final loading = _loadingPages[key] ?? false;
    final hasNext = page < _kGlobalChapterIndex.length - 1;
    final next = hasNext ? _kGlobalChapterIndex[page + 1] : null;

    // Auto-scroll to target verse on the *current* page only.
    final targetVerse = page == _currentPage ? _initialTargetVerse : null;

    return _ChapterPage(
      key: ValueKey('$page-$_translation'),
      book: pos.book,
      chapter: pos.chapter,
      translation: _translation,
      verses: verses ?? const [],
      loading: loading && verses == null,
      colors: colors,
      targetVerse: targetVerse,
      highlights: page == _currentPage ? _currentHighlights : const {},
      selectedVerses: page == _currentPage ? _selectedVerses : const {},
      justChangedVerses: page == _currentPage ? _justChangedVerses : const {},
      nextLabel: next == null ? null : '${next.book} ${next.chapter}',
      onNext: next == null ? null : () => _turnChapter(back: false),
      onVerseTap: _onVerseTap,
      onVerseConsumed: () {
        if (_initialTargetVerse != null) {
          setState(() => _initialTargetVerse = null);
        }
      },
    );
  }

  /// Opens a sheet showing the same verse/passage rendered across every
  /// translation the app supports, fetched in parallel. Lets a pastor see at
  /// a glance how KJV phrases something versus NLT, without re-navigating
  /// the picker six times.
  void _showTranslationComparison(String scriptureRef, PulpitColors colors) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          _TranslationCompareSheet(reference: scriptureRef, colors: colors),
    );
  }

  /// Applies (or clears, if [colorKey] is null) a highlight color to every
  /// verse currently selected — shared by the new selection action bar so
  /// highlighting works the same whether one verse or many are selected.
  Future<void> _applyHighlight(String? colorKey) async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Sign in to keep highlights across your devices.'),
        ),
      );
      return;
    }
    HapticFeedback.selectionClick();
    final touchedVerses = Set<int>.from(_selectedVerses);
    try {
      for (final verseNum in _selectedVerses) {
        if (colorKey == null) {
          await highlightsService.removeHighlight(
            userId: userId,
            book: _book,
            chapter: _chapter,
            verse: verseNum,
          );
        } else {
          await highlightsService.upsertHighlight(
            userId: userId,
            book: _book,
            chapter: _chapter,
            verse: verseNum,
            color: colorKey,
          );
        }
      }
      if (mounted) {
        // _VerseRow paints the accent selection tint over the highlight
        // color whenever isSelected is true (so an actively-selected verse
        // doesn't look like it already has a random highlight color). Since
        // this method never used to clear selection afterward, the verse
        // stayed visually "selected" — the highlight color (and the pulse
        // meant to announce it) were both firing correctly but invisibly,
        // painted underneath the selection outline. Deselecting here is
        // what actually reveals them.
        setState(() {
          _justChangedVerses = touchedVerses;
          _selectedVerses = {};
        });
        await _loadHighlights();
        // Pulse plays over ~420ms; give it a little headroom then clear so
        // the flag doesn't linger and false-trigger on some later unrelated
        // rebuild (e.g. switching translation) for the same verse numbers.
        Future.delayed(const Duration(milliseconds: 600), () {
          if (mounted) setState(() => _justChangedVerses = {});
        });
      }
    } catch (_) {
      if (mounted) {
        final colors = PulpitColors.of(ref.read(themeProvider));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not save highlight — check your connection',
              style: PulpitFonts.inter(color: Colors.white),
            ),
            backgroundColor: colors.error,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            margin: const EdgeInsets.all(16),
          ),
        );
      }
    }
  }

  void _copySelection() {
    final verses = _resolvedSelectedVerses();
    if (verses.isEmpty) return;
    final label = _selectionLabel();
    final text =
        '$_book $_chapter:$label ($_translation)\n${verses.map((v) => '${v.verseNumber} ${v.text}').join(' ')}';
    Clipboard.setData(ClipboardData(text: text));
    final colors = PulpitColors.of(ref.read(themeProvider));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Copied $_book $_chapter:$label',
          style: PulpitFonts.inter(color: colors.background),
        ),
        backgroundColor: colors.accent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 2),
      ),
    );
    _clearSelection();
  }

  void _addSelectionToSermon() {
    final refs = _selectionRefs();
    for (final refStr in refs) {
      widget.onAddToSermon?.call(refStr, _translation);
    }
    final colors = PulpitColors.of(ref.read(themeProvider));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${refs.length == 1 ? refs.first : '${refs.length} references'} added to sermon',
          style: PulpitFonts.inter(color: colors.background),
        ),
        backgroundColor: colors.accent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 2),
      ),
    );
    _clearSelection();
  }

  void _compareSelectionTranslations() {
    final refs = _selectionRefs();
    if (refs.isEmpty) return;
    final colors = PulpitColors.of(ref.read(themeProvider));
    _showTranslationComparison(refs.first, colors);
  }

  /// "Go to": the same smart search as adding scripture to a sermon.
  /// Type "rom 8 28", a book, or any words, and land on that verse.
  void _showGoTo(PulpitColors colors) {
    showScriptureSheet(
      context: context,
      colors: colors,
      translation: _translation,
      sermonRefs: const [],
      onInsert: (_, _) {},
      onOpenChapter: (book, chapter, verse, translation) {
        if (translation != _translation) _switchTranslation(translation);
        _jumpTo(book, chapter, verse: verse);
      },
    );
  }

  void _showTranslationPicker(PulpitColors colors) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Container(
        // Six translation rows + header comfortably clear the default
        // (~9/16-screen) bottom-sheet cap on smaller phones, which pushed
        // the last 1-2 rows off-screen with no way to reach them — hence
        // isScrollControlled + an explicit height cap + SingleChildScrollView
        // instead of letting Column's intrinsic height decide.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(sheetContext).size.height * 0.8,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.all(24),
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
              const SizedBox(height: 20),
              Text(
                'Translation',
                style: PulpitFonts.cormorantGaramond(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              ..._kBibleTranslations.map((t) {
                final isSelected = t['code'] == _translation;
                return GestureDetector(
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _switchTranslation(t['code']!);
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? colors.accent.withValues(alpha: 0.1)
                          : colors.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected ? colors.accent : colors.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t['code']!,
                                style: PulpitFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: isSelected
                                      ? colors.accent
                                      : colors.textPrimary,
                                ),
                              ),
                              Text(
                                t['name']!,
                                style: PulpitFonts.inter(
                                  fontSize: 11,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          Icon(
                            Icons.check_circle_rounded,
                            color: colors.accent,
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// Single-chapter page, scrolling its own list. Kept as a separate widget so
/// PageView's lazy build + the chapter-level scroll state are isolated per
/// page. Also has a one-shot scroll-to-verse on first build when [targetVerse]
/// is non-null.
/// One chapter, set as continuous text the way a printed Bible reads: the
/// book as an eyebrow, the chapter as a large light numeral, then every
/// verse flowing on with small accent verse numbers. Tap any verse to
/// select it; highlights sit behind the words like ink on paper.
class _ChapterPage extends StatefulWidget {
  final String book;
  final int chapter;
  final String translation;
  final List<ScriptureVerse> verses;
  final bool loading;
  final PulpitColors colors;
  final int? targetVerse;
  final Map<int, String> highlights;
  final Set<int> selectedVerses;
  final Set<int> justChangedVerses;
  final String? nextLabel;
  final VoidCallback? onNext;
  final void Function(ScriptureVerse verse) onVerseTap;
  final VoidCallback onVerseConsumed;

  const _ChapterPage({
    super.key,
    required this.book,
    required this.chapter,
    required this.translation,
    required this.verses,
    required this.loading,
    required this.colors,
    required this.onVerseTap,
    required this.onVerseConsumed,
    this.targetVerse,
    this.highlights = const {},
    this.selectedVerses = const {},
    this.justChangedVerses = const {},
    this.nextLabel,
    this.onNext,
  });

  @override
  State<_ChapterPage> createState() => _ChapterPageState();
}

class _ChapterPageState extends State<_ChapterPage> {
  final ScrollController _scroll = ScrollController();
  final Map<int, TapGestureRecognizer> _taps = {};
  final GlobalKey _textKey = GlobalKey();
  bool _consumedTarget = false;

  // The verse just jumped to, tinted for a moment so the eye finds it.
  int? _foundVerse;
  Timer? _foundTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeScrollToTarget());
  }

  @override
  void didUpdateWidget(covariant _ChapterPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new verse chosen in the chapter already open.
    if (widget.targetVerse != null &&
        widget.targetVerse != oldWidget.targetVerse) {
      _consumedTarget = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeScrollToTarget());
  }

  /// Scrolls so the target verse sits near the top. The verse's place is
  /// read from the laid-out paragraph itself, so it lands on the right line.
  void _maybeScrollToTarget() {
    if (_consumedTarget || !mounted) return;
    final v = widget.targetVerse;
    if (v == null) {
      _consumedTarget = true;
      return;
    }
    final box = _textKey.currentContext?.findRenderObject();
    if (box is! RenderParagraph || !_scroll.hasClients) return;

    // Some translations leave a verse out: land on the next one instead.
    var offset = 0;
    var found = v;
    for (final verse in widget.verses) {
      found = verse.verseNumber;
      if (found >= v) break;
      offset += _numberText(verse).length + _verseText(verse).length;
    }
    final caret = box.getOffsetForCaret(
      TextPosition(offset: offset),
      Rect.zero,
    );
    final top = box.localToGlobal(caret, ancestor: context.findRenderObject());
    final target = v <= 1 ? 0.0 : _scroll.offset + top.dy - 24;
    _consumedTarget = true;
    _scroll.animateTo(
      target.clamp(0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
    );
    setState(() => _foundVerse = found);
    _foundTimer?.cancel();
    _foundTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _foundVerse = null);
    });
    widget.onVerseConsumed();
  }

  static String _numberText(ScriptureVerse v) => '${v.verseNumber}\u2009';
  static String _verseText(ScriptureVerse v) => '${v.text.trim()} ';

  TapGestureRecognizer _tapFor(ScriptureVerse v) => _taps.putIfAbsent(
    v.verseNumber,
    () => TapGestureRecognizer()..onTap = () => widget.onVerseTap(v),
  );

  @override
  void dispose() {
    _foundTimer?.cancel();
    for (final t in _taps.values) {
      t.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;

    if (widget.loading) {
      return Center(
        child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
      );
    }
    if (widget.verses.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            '${widget.book} ${widget.chapter} isn’t available offline yet. Connect to the internet to read it.',
            textAlign: TextAlign.center,
            style: PulpitType.label(c),
          ),
        ),
      );
    }

    final spans = <InlineSpan>[];
    for (final v in widget.verses) {
      final n = v.verseNumber;
      final selected = widget.selectedVerses.contains(n);
      final hlKey = widget.highlights[n];
      final hl = hlKey == null ? null : kHighlightColors[hlKey];
      final flash = widget.justChangedVerses.contains(n);
      final tap = _tapFor(v);
      spans
        ..add(
          TextSpan(
            text: _numberText(v),
            recognizer: tap,
            style: PulpitFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: c.accent,
            ),
          ),
        )
        ..add(
          TextSpan(
            text: _verseText(v),
            recognizer: tap,
            semanticsLabel: 'Verse $n. ${v.text.trim()}',
            style: TextStyle(
              backgroundColor: selected || (hl == null && n == _foundVerse)
                  ? c.accent.withValues(alpha: 0.16)
                  : hl?.withValues(
                      alpha: flash ? 0.5 : (c.isDark ? 0.3 : 0.35),
                    ),
              decoration: selected ? TextDecoration.underline : null,
              decorationColor: c.accent,
              decorationStyle: TextDecorationStyle.dotted,
              decorationThickness: 2,
            ),
          ),
        );
    }

    return ListView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 200),
      children: [
        Text(
          widget.book.toUpperCase(),
          style: PulpitType.eyebrow(c.textSecondary),
        ),
        Text(
          '${widget.chapter}',
          style: PulpitFonts.display(
            fontSize: 76,
            fontWeight: FontWeight.w300,
            height: 1.05,
            letterSpacing: -2,
            color: c.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Text.rich(
          key: _textKey,
          TextSpan(children: spans),
          style: PulpitFonts.scripture(
            fontSize: 19,
            height: 1.75,
            color: c.textPrimary,
          ),
        ),
        if (widget.onNext != null) ...[
          const SizedBox(height: 40),
          Material(
            color: c.card,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onNext,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'NEXT CHAPTER',
                            style: PulpitType.eyebrow(c.textSecondary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.nextLabel!,
                            style: PulpitFonts.display(
                              fontSize: 22,
                              fontWeight: FontWeight.w300,
                              color: c.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      PhosphorIconsLight.arrowRight,
                      size: 22,
                      color: c.accent,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Sheet body for "Compare Translations" — fetches [reference] in every
/// supported translation in parallel and renders each as its own card so a
/// pastor can scan wording differences at a glance.
class _TranslationCompareSheet extends StatefulWidget {
  final String reference;
  final PulpitColors colors;

  const _TranslationCompareSheet({
    required this.reference,
    required this.colors,
  });

  @override
  State<_TranslationCompareSheet> createState() =>
      _TranslationCompareSheetState();
}

class _TranslationCompareSheetState extends State<_TranslationCompareSheet> {
  bool _loading = true;
  final Map<String, ScripturePassage?> _passages = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait(
      _kBibleTranslations.map(
        (t) => scriptureService.getPassage(widget.reference, t['code']!),
      ),
    );
    if (!mounted) return;
    setState(() {
      for (var i = 0; i < _kBibleTranslations.length; i++) {
        _passages[_kBibleTranslations[i]['code']!] = results[i];
      }
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.82,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Icon(Icons.translate_rounded, size: 18, color: colors.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.reference,
                      style: PulpitFonts.cormorantGaramond(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: _loading
                  ? Padding(
                      padding: const EdgeInsets.all(40),
                      child: Center(
                        child: CircularProgressIndicator(color: colors.accent),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                      itemCount: _kBibleTranslations.length,
                      itemBuilder: (ctx, i) {
                        final t = _kBibleTranslations[i];
                        final passage = _passages[t['code']];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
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
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.accent.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      t['code']!,
                                      style: PulpitFonts.inter(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: colors.accent,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      t['name']!,
                                      style: PulpitFonts.inter(
                                        fontSize: 11,
                                        color: colors.textSecondary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                passage?.fullText ??
                                    'Not available for this reference',
                                style: PulpitFonts.cormorantGaramond(
                                  fontSize: 16,
                                  color: passage != null
                                      ? colors.textPrimary
                                      : colors.textSecondary.withValues(
                                          alpha: 0.6,
                                        ),
                                  height: 1.6,
                                  fontStyle: passage == null
                                      ? FontStyle.italic
                                      : FontStyle.normal,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
