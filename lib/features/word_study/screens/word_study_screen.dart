import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/router/app_router.dart' show kPulpitPreview;
import '../../../core/theme/app_theme.dart';
import '../../../data/services/lexicon_service.dart';
import '../../../data/services/word_study_service.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';

class WordStudyScreen extends ConsumerStatefulWidget {
  /// If launched from the editor/reader, a word can be pre-filled.
  final String? initialWord;
  const WordStudyScreen({super.key, this.initialWord});

  @override
  ConsumerState<WordStudyScreen> createState() => _WordStudyScreenState();
}

class _WordStudyScreenState extends ConsumerState<WordStudyScreen> {
  late final TextEditingController _searchCtrl;
  final FocusNode _focusNode = FocusNode();

  WordStudyResult? _result;
  bool _loading = false;
  String? _error;
  List<String> _recentSearches = [];

  // Offline lexicon matches, shown at once; the full (AI) study is layered
  // on when the study service answers.
  List<LexiconEntry> _matches = const [];
  int _pick = 0;
  bool _showLexicon = false;
  bool _aiPending = false;
  bool _aiFailed = false;
  int _searchId = 0;

  static const _kRecentKey = 'word_study_recent';
  static const _kMaxRecent = 10;

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController(text: widget.initialWord ?? '');
    _loadRecent();
    lexiconService.preload();
    if (widget.initialWord != null && widget.initialWord!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _search());
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _recentSearches = prefs.getStringList(_kRecentKey) ?? [];
    });
  }

  Future<void> _saveRecent(String word) async {
    final prefs = await SharedPreferences.getInstance();
    final updated = [
      word,
      ..._recentSearches.where((w) => w.toLowerCase() != word.toLowerCase()),
    ].take(_kMaxRecent).toList();
    await prefs.setStringList(_kRecentKey, updated);
    if (mounted) setState(() => _recentSearches = updated);
  }

  Future<void> _search() async {
    final word = _searchCtrl.text.trim();
    if (word.isEmpty) return;
    final id = ++_searchId;

    _focusNode.unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
      _matches = const [];
      _pick = 0;
      _showLexicon = false;
      _aiPending = false;
      _aiFailed = false;
    });

    // 1. The lexicon in the app: instant, offline, free.
    var matches = const <LexiconEntry>[];
    try {
      matches = await lexiconService.search(word);
    } catch (e) {
      debugPrint('Lexicon search failed: $e');
    }
    if (!mounted || id != _searchId) return;
    if (matches.isNotEmpty) {
      setState(() {
        _matches = matches;
        _showLexicon = true;
        _loading = false;
        _aiPending = true;
      });
      _saveRecent(word);
    }

    // 2. The full study (definition, significance, pulpit notes), if the
    // study service can answer. It never replaces the page under the
    // reader: the lexicon view offers it with a card instead.
    try {
      final result = await wordStudyService.study(word);
      if (!mounted || id != _searchId) return;
      if (matches.isEmpty) await _saveRecent(word);
      if (!mounted || id != _searchId) return;
      setState(() {
        _result = result;
        _loading = false;
        _aiPending = false;
      });
    } catch (e) {
      if (!mounted || id != _searchId) return;
      // Design preview builds only: with no backend, show a sample study
      // for "agape" so the result layout can be checked.
      if (kPulpitPreview && word.toLowerCase() == 'agape') {
        setState(() {
          _result = WordStudyResult.fromJson(_kPreviewAgape);
          _loading = false;
          _aiPending = false;
        });
        return;
      }
      setState(() {
        _loading = false;
        _aiPending = false;
        _aiFailed = true;
        if (matches.isEmpty) _error = _friendlyError(e);
      });
    }
  }

  /// Plain words for the pastor; never a raw exception or server address.
  static String _friendlyError(Object e) {
    final raw = e.toString();
    // Edge Function errors arrive as FunctionException(status: …,
    // details: {error: <plain message>}, …): show only the plain message.
    final served = RegExp(r'error:\s*([^}]+)\}').firstMatch(raw);
    if (raw.startsWith('FunctionException') && served != null) {
      return served.group(1)!.trim();
    }
    final offline = RegExp(
      r'fetch|socket|network|connection|timed? ?out|uri=|host',
      caseSensitive: false,
    ).hasMatch(raw);
    if (offline) return 'We couldn’t reach the study service.';
    final message = raw.replaceFirst('Exception: ', '').trim();
    return message.length > 120 || message.isEmpty
        ? 'Something went wrong on our side.'
        : message;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final colors = PulpitColors.of(theme);
    final palette = theme.palette;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(colors),
            Expanded(
              child: ListView(
                // A fresh list per view, so each opens at the top.
                key: ValueKey(
                  _showLexicon && _matches.isNotEmpty
                      ? 'lex-${_matches[_pick].id}'
                      : 'study-${_result?.word}-${_error != null}',
                ),
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 48),
                children: [
                  if (_result == null &&
                      _matches.isEmpty &&
                      !_loading &&
                      _error == null) ...[
                    Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'Beneath the\n'),
                          TextSpan(
                            text: 'English',
                            style: PulpitType.accentItalic(colors, size: 36),
                          ),
                        ],
                      ),
                      style: PulpitType.headline(colors, size: 36),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Type an English word, a Hebrew or Greek word, or a Strong’s number. The lexicon answers at once, even offline.',
                      style: PulpitType.label(colors),
                    ),
                    const SizedBox(height: 18),
                  ],
                  _buildSearchField(colors),
                  const SizedBox(height: 22),
                  if (_loading)
                    _buildLoading(colors)
                  else if (_matches.isNotEmpty &&
                      (_showLexicon || _result == null))
                    ..._buildLexicon(colors, palette)
                  else if (_error != null)
                    _buildError(colors)
                  else if (_result != null)
                    ..._buildResult(colors, palette, _result!)
                  else
                    ..._buildStart(colors, palette),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(PulpitColors colors) {
    final canPop = context.canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(canPop ? 4 : 20, 4, 4, 0),
      child: Row(
        children: [
          if (canPop)
            IconButton(
              tooltip: 'Back',
              onPressed: () {
                HapticFeedback.lightImpact();
                context.pop();
              },
              icon: Icon(
                PhosphorIconsLight.caretLeft,
                size: 22,
                color: colors.textPrimary,
              ),
            ),
          Expanded(
            child: Text(
              'WORD STUDY · HEBREW & GREEK',
              style: PulpitType.eyebrow(colors.textSecondary),
            ),
          ),
          if (_result != null || _matches.isNotEmpty) ...[
            IconButton(
              tooltip: 'New study',
              onPressed: _reset,
              icon: Icon(
                PhosphorIconsLight.magnifyingGlass,
                size: 22,
                color: colors.textPrimary,
              ),
            ),
            IconButton(
              tooltip: 'Copy study',
              onPressed: () {
                HapticFeedback.lightImpact();
                _copyResult();
              },
              icon: Icon(
                PhosphorIconsLight.copy,
                size: 22,
                color: colors.textPrimary,
              ),
            ),
          ] else
            const SizedBox(height: 48),
        ],
      ),
    );
  }

  void _reset() {
    HapticFeedback.selectionClick();
    _searchCtrl.clear();
    _searchId++;
    setState(() {
      _result = null;
      _error = null;
      _matches = const [];
      _showLexicon = false;
      _aiPending = false;
      _aiFailed = false;
    });
    _focusNode.requestFocus();
  }

  void _studyWord(String word) {
    HapticFeedback.selectionClick();
    _searchCtrl.text = word;
    _search();
  }

  // ── Search field ─────────────────────────────────────────────────────────

  Widget _buildSearchField(PulpitColors colors) {
    final hasText = _searchCtrl.text.trim().isNotEmpty;
    return TextField(
      controller: _searchCtrl,
      focusNode: _focusNode,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      onSubmitted: (_) => _search(),
      onChanged: (_) => setState(() {}),
      style: PulpitFonts.inter(
        fontSize: 17,
        fontWeight: FontWeight.w500,
        color: colors.textPrimary,
      ),
      decoration: InputDecoration(
        hintText: 'grace, or “world in John 3:16”…',
        hintStyle: PulpitFonts.inter(fontSize: 16, color: colors.textSecondary),
        prefixIcon: Icon(
          PhosphorIconsLight.magnifyingGlass,
          size: 20,
          color: colors.textPrimary,
        ),
        suffixIcon: hasText
            ? Padding(
                padding: const EdgeInsets.all(6),
                child: IconButton.filled(
                  tooltip: 'Study this word',
                  style: IconButton.styleFrom(
                    backgroundColor: colors.isDark
                        ? const Color(0xFFF1EBDF)
                        : colors.textPrimary,
                    foregroundColor: colors.isDark
                        ? const Color(0xFF17130C)
                        : colors.background,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () {
                    HapticFeedback.mediumImpact();
                    _search();
                  },
                  icon: const Icon(PhosphorIconsLight.arrowRight, size: 18),
                ),
              )
            : null,
        filled: true,
        fillColor: colors.card,
        contentPadding: const EdgeInsets.symmetric(vertical: 16),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.accent, width: 1.4),
        ),
      ),
    );
  }

  // ── States ───────────────────────────────────────────────────────────────

  Widget _buildLoading(PulpitColors colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: Column(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colors.accent,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Reading the Hebrew and Greek…',
            style: PulpitType.label(colors),
          ),
        ],
      ),
    );
  }

  Widget _buildError(PulpitColors colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        children: [
          Icon(PhosphorIconsLight.warningCircle, size: 36, color: colors.error),
          const SizedBox(height: 12),
          Text(
            'This study didn’t finish',
            style: PulpitFonts.inter(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${_error ?? 'Something went wrong.'} Check your connection, then try again.',
            textAlign: TextAlign.center,
            style: PulpitType.label(colors),
          ),
          const SizedBox(height: 18),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.isDark
                  ? const Color(0xFFF1EBDF)
                  : colors.textPrimary,
              foregroundColor: colors.isDark
                  ? const Color(0xFF17130C)
                  : colors.background,
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 22),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: PulpitFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: () {
              HapticFeedback.lightImpact();
              _search();
            },
            child: const Text('Try Again'),
          ),
        ],
      ),
    );
  }

  // Four words a pastor reaches for, shown in their own script.
  static const _starters = [
    ('ἀγάπη', 'agape', 'Self-giving love', 'GREEK'),
    ('λόγος', 'logos', 'The Word', 'GREEK'),
    ('חֶסֶד', 'hesed', 'Covenant kindness', 'HEBREW'),
    ('שָׁלוֹם', 'shalom', 'Peace made whole', 'HEBREW'),
  ];

  List<Widget> _buildStart(PulpitColors colors, PulpitPalette palette) {
    final t = BlockTones.of(palette);
    return [
      Container(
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
              child: Text(
                'WORDS WORTH A SERMON',
                style: PulpitType.eyebrow(t.onBlock),
              ),
            ),
            GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                mainAxisExtent: 132,
              ),
              children: [
                for (final w in _starters)
                  Material(
                    color: t.tile,
                    borderRadius: BorderRadius.circular(8),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _studyWord(w.$2),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(w.$4, style: PulpitType.eyebrow(t.tileSoft)),
                            const Spacer(),
                            Text(
                              w.$1,
                              maxLines: 1,
                              style: PulpitFonts.scripture(
                                fontSize: 26,
                                color: t.tileText,
                                height: 1.1,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              w.$2,
                              style: PulpitFonts.scripture(
                                fontSize: 13,
                                fontStyle: FontStyle.italic,
                                color: t.ring,
                              ),
                            ),
                            Text(
                              w.$3,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PulpitFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: t.tileSoft,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 26),
      Text('IN A VERSE', style: PulpitType.eyebrow(colors.textSecondary)),
      const SizedBox(height: 10),
      for (final q in const ['world in John 3:16', 'blood in Hebrews 9:22'])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _rowButton(colors, q, PhosphorIconsLight.bookOpen),
        ),
      const SizedBox(height: 18),
      Text('MORE TO STUDY', style: PulpitType.eyebrow(colors.textSecondary)),
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final w in const [
            'grace',
            'faith',
            'covenant',
            'repentance',
            'glory',
            'righteousness',
          ])
            _chip(colors, w),
        ],
      ),
      if (_recentSearches.isNotEmpty) ...[
        const SizedBox(height: 26),
        Text('RECENT', style: PulpitType.eyebrow(colors.textSecondary)),
        const SizedBox(height: 6),
        for (final w in _recentSearches)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _studyWord(w),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
              child: Row(
                children: [
                  Icon(
                    PhosphorIconsLight.clockCounterClockwise,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      w,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PulpitFonts.inter(
                        fontSize: 15,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  Icon(
                    PhosphorIconsLight.arrowUpLeft,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
      ],
    ];
  }

  Widget _rowButton(PulpitColors colors, String text, IconData icon) {
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _studyWord(text),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          child: Row(
            children: [
              Icon(icon, size: 18, color: colors.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  style: PulpitFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              Icon(
                PhosphorIconsLight.caretRight,
                size: 16,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(PulpitColors colors, String word, {VoidCallback? onTap}) {
    return Material(
      color: colors.card,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap ?? () => _studyWord(word),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Text(
            word,
            style: PulpitFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  // ── Result ───────────────────────────────────────────────────────────────

  List<Widget> _buildResult(
    PulpitColors colors,
    PulpitPalette palette,
    WordStudyResult r,
  ) {
    final glow = LivingLight.tones(palette).glow;
    final t = BlockTones.of(palette);
    final meta = [
      r.originalLanguage,
      if (r.strongsNumber.isNotEmpty) r.strongsNumber,
    ].join(' · ').toUpperCase();

    return [
      LivingLight(
        palette: palette,
        radius: 16,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(meta, style: PulpitType.eyebrow(LivingLight.inkSoft)),
            const SizedBox(height: 10),
            if (r.originalScript.isNotEmpty)
              Text(
                r.originalScript,
                style: PulpitFonts.scripture(
                  fontSize: 46,
                  height: 1.1,
                  color: LivingLight.ink,
                ),
              ),
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(
                children: [
                  if (r.transliteration.isNotEmpty)
                    TextSpan(
                      text: r.transliteration,
                      style: PulpitFonts.scripture(
                        fontStyle: FontStyle.italic,
                        color: glow,
                      ),
                    ),
                  TextSpan(
                    text: r.transliteration.isNotEmpty
                        ? '  ·  “${r.word}”'
                        : '“${r.word}”',
                  ),
                ],
              ),
              style: PulpitFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: LivingLight.inkSoft,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              height: 1,
              color: LivingLight.ink.withValues(alpha: 0.15),
            ),
            const SizedBox(height: 14),
            Text(
              'ROOT MEANING',
              style: PulpitType.eyebrow(LivingLight.inkSoft),
            ),
            const SizedBox(height: 6),
            Text(
              r.rootMeaning,
              style: PulpitFonts.scripture(
                fontSize: 19,
                height: 1.45,
                color: LivingLight.ink,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 28),
      _section(colors, 'Definition', _prose(colors, r.fullDefinition)),
      _section(
        colors,
        'Why it matters',
        _prose(colors, r.theologicalSignificance),
      ),
      if (r.preachersInsight.isNotEmpty) ...[
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          decoration: BoxDecoration(
            color: t.block,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('FOR THE PULPIT', style: PulpitType.eyebrow(t.onBlock)),
              const SizedBox(height: 8),
              Text(
                '“${r.preachersInsight}”',
                style: PulpitFonts.scripture(
                  fontSize: 19,
                  fontStyle: FontStyle.italic,
                  height: 1.5,
                  color: t.onBlock,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
      if (r.keyUsages.isNotEmpty)
        _section(
          colors,
          'Where it appears',
          Column(
            children: [
              for (var i = 0; i < r.keyUsages.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 34,
                        child: Text(
                          (i + 1).toString().padLeft(2, '0'),
                          style: PulpitFonts.display(
                            fontSize: 20,
                            fontWeight: FontWeight.w300,
                            color: colors.accent,
                            height: 1.2,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          r.keyUsages[i],
                          style: PulpitFonts.inter(
                            fontSize: 15,
                            height: 1.55,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      if (r.relatedWords.isNotEmpty)
        _section(
          colors,
          'Related words',
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final w in r.relatedWords)
                _chip(
                  colors,
                  w,
                  onTap: () => _studyWord(
                    w.contains('(') ? w.substring(0, w.indexOf('(')).trim() : w,
                  ),
                ),
            ],
          ),
        ),
      if (_matches.isNotEmpty)
        _section(
          colors,
          'In the lexicon',
          Column(
            children: [
              for (var i = 0; i < _matches.length && i < 4; i++)
                _matchRow(colors, i),
            ],
          ),
        ),
    ];
  }

  // ── Lexicon entry ────────────────────────────────────────────────────────

  List<Widget> _buildLexicon(PulpitColors colors, PulpitPalette palette) {
    final e = _matches[_pick];
    final glow = LivingLight.tones(palette).glow;
    final meta = [
      e.language,
      e.strongs,
      if (e.partOfSpeech.isNotEmpty) e.partOfSpeech,
    ].join(' · ').toUpperCase();
    final lemma = e.lemma.split(',').first.trim();

    return [
      LivingLight(
        palette: palette,
        radius: 16,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(meta, style: PulpitType.eyebrow(LivingLight.inkSoft)),
            const SizedBox(height: 10),
            Text(
              lemma,
              style: PulpitFonts.scripture(
                fontSize: 46,
                height: 1.15,
                color: LivingLight.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              e.transliteration,
              style: PulpitFonts.scripture(
                fontSize: 18,
                fontStyle: FontStyle.italic,
                color: glow,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              height: 1,
              color: LivingLight.ink.withValues(alpha: 0.15),
            ),
            const SizedBox(height: 14),
            Text('IN A WORD', style: PulpitType.eyebrow(LivingLight.inkSoft)),
            const SizedBox(height: 6),
            Text(
              _sentence(e.gloss),
              style: PulpitFonts.scripture(
                fontSize: 21,
                height: 1.35,
                color: LivingLight.ink,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _fullStudyCard(colors),
      const SizedBox(height: 28),
      _section(colors, 'The lexicon entry', _definition(colors, e)),
      if (_matches.length > 1)
        _section(
          colors,
          'Other matches',
          Column(
            children: [
              for (var i = 0; i < _matches.length; i++)
                if (i != _pick) _matchRow(colors, i),
            ],
          ),
        ),
      Text(
        '${LexiconService.credit} Works offline.',
        style: PulpitType.caption(colors),
      ),
    ];
  }

  static String _sentence(String gloss) {
    final g = gloss.trim();
    if (g.isEmpty) return g;
    return g[0].toUpperCase() + g.substring(1);
  }

  /// The study-service state, under the lexicon hero.
  Widget _fullStudyCard(PulpitColors colors) {
    if (_result != null) {
      return Material(
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.accent.withValues(alpha: 0.5)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _showLexicon = false);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(
              children: [
                Icon(
                  PhosphorIconsLight.sparkle,
                  size: 22,
                  color: colors.accent,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your full study is ready',
                        style: PulpitFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        'Why it matters, where it appears, and a line for the pulpit.',
                        style: PulpitType.caption(colors),
                      ),
                    ],
                  ),
                ),
                Icon(
                  PhosphorIconsLight.caretRight,
                  size: 16,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      );
    }
    final pending = _aiPending;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: pending
                ? Padding(
                    padding: const EdgeInsets.all(3),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.accent,
                    ),
                  )
                : Icon(
                    PhosphorIconsLight.bookOpenText,
                    size: 22,
                    color: colors.textSecondary,
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                pending
                    ? 'Preparing the full study: why it matters and what to preach…'
                    : _aiFailed
                    ? 'The full study isn’t available right now. This entry comes '
                          'from the lexicon in the app, so it always works, even offline.'
                    : '',
                style: PulpitType.label(colors),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static final _outline = RegExp(
    r'^(\d+[a-z]?\d*[a-z]?\)|\d+\.|\([a-z]\)|[IVX]+\.)\s*',
  );
  static final _hasScript = RegExp(
    r'[\u0370-\u03FF\u1F00-\u1FFF\u0590-\u05FF]',
  );

  /// Lexicon text with its numbered outline (1, 1a, 1a1) indented.
  Widget _definition(PulpitColors colors, LexiconEntry e) {
    final lines = e.definition
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          Builder(
            builder: (_) {
              final m = _outline.firstMatch(line);
              final marker = m?.group(1) ?? '';
              final depth = m == null
                  ? 0
                  : marker.startsWith('(')
                  ? 1
                  : marker.endsWith('.')
                  ? 0
                  : (marker.length - 2).clamp(0, 3);
              final body = m == null ? line : line.substring(m.end);
              final startsInScript =
                  line.isNotEmpty && _hasScript.hasMatch(line[0]);
              return Padding(
                padding: EdgeInsets.only(left: depth * 14.0, bottom: 6),
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (m != null)
                        TextSpan(
                          text:
                              '${marker.replaceAll(')', '').replaceAll('(', '')}  ',
                          style: PulpitFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.accent,
                          ),
                        ),
                      TextSpan(
                        text: body,
                        style: startsInScript
                            ? PulpitFonts.scripture(
                                fontSize: 17,
                                color: colors.textPrimary,
                              )
                            : null,
                      ),
                    ],
                  ),
                  style: PulpitFonts.inter(
                    fontSize: 15,
                    height: 1.55,
                    color: depth == 0
                        ? colors.textPrimary
                        : colors.textSecondary,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _matchRow(PulpitColors colors, int i) {
    final e = _matches[i];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() {
              _pick = i;
              _showLexicon = true;
            });
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    e.lemma.split(',').first.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PulpitFonts.scripture(
                      fontSize: 20,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.transliteration,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PulpitFonts.scripture(
                          fontSize: 15,
                          fontStyle: FontStyle.italic,
                          color: colors.accent,
                        ),
                      ),
                      Text(
                        e.gloss,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PulpitType.caption(colors),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${e.language.substring(0, 3).toUpperCase()} ${e.strongs}',
                  style: PulpitType.eyebrow(colors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(PulpitColors colors, String title, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.toUpperCase(), style: PulpitType.eyebrow(colors.accent)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _prose(PulpitColors colors, String text) => Text(
    text,
    style: PulpitFonts.inter(
      fontSize: 15.5,
      height: 1.65,
      color: colors.textPrimary,
    ),
  );

  void _copyResult() {
    if (_showLexicon && _matches.isNotEmpty || _result == null) {
      if (_matches.isEmpty) return;
      final e = _matches[_pick];
      _copyText(
        'WORD STUDY: ${e.gloss.toUpperCase()}\n'
        '${e.lemma} (${e.transliteration}) · ${e.language} · ${e.strongs}\n\n'
        '${e.definition}\n\n${LexiconService.credit}',
      );
      return;
    }
    final r = _result!;
    final text =
        '''
WORD STUDY: ${r.word.toUpperCase()}
${r.originalScript} (${r.transliteration}) · ${r.originalLanguage} · ${r.strongsNumber}

ROOT MEANING
${r.rootMeaning}

DEFINITION
${r.fullDefinition}

THEOLOGICAL SIGNIFICANCE
${r.theologicalSignificance}

PREACHER'S INSIGHT
"${r.preachersInsight}"

KEY USAGES
${r.keyUsages.map((u) => '• $u').join('\n')}

RELATED WORDS
${r.relatedWords.join(', ')}
''';
    _copyText(text);
  }

  void _copyText(String text) {
    Clipboard.setData(ClipboardData(text: text));
    final colors = PulpitColors.of(ref.read(themeProvider));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Word study copied',
          style: PulpitFonts.inter(color: colors.background),
        ),
        backgroundColor: colors.accent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}

/// Sample study shown only in design preview builds (see [kPulpitPreview]).
const Map<String, dynamic> _kPreviewAgape = {
  'word': 'love',
  'original_language': 'Greek',
  'transliteration': 'agapē',
  'original_script': 'ἀγάπη',
  'strongs_number': 'G26',
  'root_meaning':
      'A love that chooses the good of the other, whatever it costs.',
  'full_definition':
      'Agapē is love as a settled choice rather than a passing feeling. '
      'The New Testament writers took a rare Greek word and filled it with '
      'the love God showed at the cross.',
  'theological_significance':
      'It describes God’s own nature (1 John 4:8) and becomes the mark of '
      'his people. It is given before it is deserved.',
  'key_usages': [
    'John 3:16: God so loved the world that he gave.',
    '1 Corinthians 13: love is patient, love is kind.',
    '1 John 4:8: God is love.',
  ],
  'related_words': ['phileō (friendship)', 'storgē (family affection)'],
  'preachers_insight':
      'Agapē is not how God feels about you on a good day. It is what he '
      'decided about you before you had a good day.',
};
