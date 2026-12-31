import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/constants/bible_books.dart';
import '../../../core/constants/scripture_data.dart';
import '../../../core/constants/scripture_reference.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/scripture_model.dart';
import '../../../data/services/bible_api_service.dart';

/// Opens the "Add scripture" sheet. [onInsert] gets one reference for the
/// whole passage, e.g. "Romans 8:28-30", never one call per verse.
Future<void> showScriptureSheet({
  required BuildContext context,
  required PulpitColors colors,
  required String translation,
  required List<String> sermonRefs,
  required void Function(String ref, String translation) onInsert,
  void Function(String book, int chapter, int? verse, String translation)?
  onOpenChapter,
}) {
  HapticFeedback.lightImpact();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: colors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.94,
      child: ScriptureSheet(
        colors: colors,
        translation: translation,
        sermonRefs: sermonRefs,
        onInsert: onInsert,
        onOpenChapter: onOpenChapter,
      ),
    ),
  );
}

/// Two views in one sheet:
/// * Find: one search box that reads references ("rom 8 28-30"), books
///   ("Isaiah") or words ("cast your cares"), showing the verse text.
/// * Read: the chapter as text. Tap a verse, then tap the last verse of the
///   passage to take the whole range.
class ScriptureSheet extends StatefulWidget {
  const ScriptureSheet({
    super.key,
    required this.colors,
    required this.translation,
    required this.sermonRefs,
    required this.onInsert,
    this.onOpenChapter,
  });

  final PulpitColors colors;
  final String translation;
  final List<String> sermonRefs;
  final void Function(String ref, String translation) onInsert;

  /// Set by the Bible reader: the sheet becomes "Go to". Choosing a chapter
  /// or passage opens it in the reader instead of reading it in the sheet.
  final void Function(String book, int chapter, int? verse, String translation)?
  onOpenChapter;

  bool get goTo => onOpenChapter != null;

  @override
  State<ScriptureSheet> createState() => _ScriptureSheetState();
}

enum _View { find, books, chapters, verses, read }

class _ScriptureSheetState extends State<ScriptureSheet> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;

  late String _translation = widget.translation;
  _View _view = _View.find;

  // Find
  ScriptureRef? _parsed;
  ScripturePassage? _preview;
  bool _previewLoading = false;
  List<ScriptureSearchHit> _hits = const [];
  bool _searching = false;
  int _searchToken = 0;

  // Read
  BibleBook? _book;
  int _chapter = 1;
  List<ScriptureVerse> _verses = const [];
  bool _chapterLoading = false;
  int? _selStart;
  int? _selEnd;
  final Map<int, GlobalKey> _verseKeys = {};

  PulpitColors get c => widget.colors;

  @override
  void initState() {
    super.initState();
    _query.addListener(_onQuery);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ── Find ─────────────────────────────────────────────────────────────────

  void _onQuery() {
    final text = _query.text.trim();
    final parsed = text.isEmpty ? null : parseScriptureRef(text);
    setState(() {
      _parsed = parsed;
      if (parsed?.hasVerses != true) _preview = null;
      if (parsed != null || text.length < 3) _hits = const [];
    });
    _debounce?.cancel();
    if (text.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (parsed != null && parsed.hasVerses) {
        _loadPreview(parsed);
      } else if (parsed == null && text.length >= 3) {
        _searchWords(text);
      }
    });
  }

  Future<void> _loadPreview(ScriptureRef r) async {
    setState(() => _previewLoading = true);
    final p = await scriptureService
        .getPassage(r.label, _translation)
        .catchError((_) => null);
    if (!mounted || _parsed?.label != r.label) return;
    setState(() {
      _preview = p;
      _previewLoading = false;
    });
  }

  Future<void> _searchWords(String text) async {
    final token = ++_searchToken;
    setState(() => _searching = true);
    final hits = await scriptureService
        .searchScripture(text, _translation, limit: 20)
        .catchError((_) => <ScriptureSearchHit>[]);
    if (!mounted || token != _searchToken) return;
    setState(() {
      _hits = hits;
      _searching = false;
    });
  }

  void _insert(String ref) {
    HapticFeedback.mediumImpact();
    final r = widget.goTo ? parseScriptureRef(ref) : null;
    if (r != null) {
      Navigator.of(context).pop();
      widget.onOpenChapter!(
        r.book.name,
        r.chapter ?? 1,
        r.verseStart,
        _translation,
      );
      return;
    }
    widget.onInsert(ref, _translation);
    Navigator.of(context).pop();
  }

  /// Going somewhere in the Bible, a chapter leads to its verses. Adding to
  /// a sermon, it opens as text, where verses are taken by tapping them.
  void _chooseChapter(BibleBook book, int chapter) {
    if (!widget.goTo) {
      _openChapter(book, chapter);
      return;
    }
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    setState(() {
      _book = book;
      _chapter = chapter;
      _view = _View.verses;
    });
  }

  // ── Read ─────────────────────────────────────────────────────────────────

  Future<void> _openChapter(
    BibleBook book,
    int chapter, {
    int? from,
    int? to,
  }) async {
    if (widget.goTo) {
      HapticFeedback.selectionClick();
      Navigator.of(context).pop();
      widget.onOpenChapter!(book.name, chapter, from, _translation);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _book = book;
      _chapter = chapter;
      _view = _View.read;
      _verses = const [];
      _chapterLoading = true;
      _selStart = from;
      _selEnd = to ?? from;
    });
    final verses = await scriptureService
        .getChapter(book.name, chapter, _translation)
        .catchError((_) => <ScriptureVerse>[]);
    if (!mounted || _book != book || _chapter != chapter) return;
    setState(() {
      _verses = verses;
      _chapterLoading = false;
      _verseKeys.clear();
    });
    // Open at the chosen verse, a little below the top, not at verse 1.
    if (from != null && from > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _verseKeys[from]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.15,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  /// First tap picks a verse. A tap on another verse takes everything
  /// between the two. A tap inside a taken range starts again from there;
  /// a tap on the only verse taken clears it.
  void _tapVerse(int v) {
    HapticFeedback.selectionClick();
    setState(() {
      final s = _selStart, e = _selEnd;
      if (s == null) {
        _selStart = _selEnd = v;
      } else if (s == e && v == s) {
        _selStart = _selEnd = null;
      } else if (s == e) {
        _selStart = v < s ? v : s;
        _selEnd = v < s ? s : v;
      } else {
        _selStart = _selEnd = v;
      }
    });
  }

  String? get _selectionRef {
    if (_book == null || _selStart == null) return null;
    return ScriptureRef(
      _book!,
      chapter: _chapter,
      verseStart: _selStart,
      verseEnd: _selEnd,
    ).label;
  }

  void _changeTranslation(String code) {
    if (code == _translation) return;
    setState(() => _translation = code);
    if (_view == _View.read && _book != null) {
      _openChapter(_book!, _chapter, from: _selStart, to: _selEnd);
    } else if (_parsed?.hasVerses == true) {
      _loadPreview(_parsed!);
    } else if (_query.text.trim().length >= 3) {
      _searchWords(_query.text.trim());
    }
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final body = switch (_view) {
      _View.find => _buildFind(),
      _View.books => _buildBooks(),
      _View.chapters => _buildChapters(),
      _View.verses => _buildVerses(),
      _View.read => _buildRead(),
    };
    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: c.border,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        _buildTopBar(),
        Expanded(child: body),
        if (_view == _View.read && _selectionRef != null) _buildInsertBar(),
      ],
    );
  }

  Widget _iconButton(IconData icon, String label, VoidCallback onTap) {
    return IconButton(
      tooltip: label,
      onPressed: onTap,
      icon: Icon(icon, size: 22, color: c.textPrimary),
    );
  }

  Widget _buildTopBar() {
    final String title = switch (_view) {
      _View.find => widget.goTo ? 'GO TO' : 'ADD SCRIPTURE',
      _View.books => 'BOOKS',
      _View.chapters => (_book?.name ?? '').toUpperCase(),
      _View.verses => '${_book?.name} $_chapter'.toUpperCase(),
      _View.read => '',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 12, 0),
      child: Row(
        children: [
          if (_view != _View.find)
            _iconButton(PhosphorIconsLight.caretLeft, 'Back', () {
              setState(() {
                _view = switch (_view) {
                  _View.read => _View.find,
                  _View.verses => _View.chapters,
                  _View.chapters => _View.books,
                  _ => _View.find,
                };
              });
            })
          else
            const SizedBox(width: 12),
          Expanded(
            child: _view == _View.read
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _view = _View.chapters),
                      iconAlignment: IconAlignment.end,
                      icon: Icon(
                        PhosphorIconsLight.caretDown,
                        size: 16,
                        color: c.textSecondary,
                      ),
                      label: Text(
                        '${_book?.name} $_chapter',
                        style: PulpitFonts.display(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  )
                : Text(title, style: PulpitType.eyebrow(c.textSecondary)),
          ),
          _TranslationButton(
            colors: c,
            value: _translation,
            onChanged: _changeTranslation,
          ),
          if (_view == _View.find)
            _iconButton(PhosphorIconsLight.x, 'Close', () {
              Navigator.of(context).pop();
            }),
        ],
      ),
    );
  }

  Widget _buildFind() {
    final text = _query.text.trim();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        TextField(
          controller: _query,
          focusNode: _focus,
          autofocus: true,
          textInputAction: TextInputAction.search,
          autocorrect: false,
          enableSuggestions: false,
          style: PulpitFonts.inter(
            fontSize: 17,
            fontWeight: FontWeight.w500,
            color: c.textPrimary,
          ),
          onSubmitted: (_) {
            final p = _parsed;
            if (p == null) return;
            if (p.hasVerses) {
              _insert(p.label);
            } else {
              _openChapter(p.book, p.chapter ?? 1);
            }
          },
          decoration: InputDecoration(
            hintText: 'Romans 8:28, a book, or any words…',
            hintStyle: PulpitFonts.inter(fontSize: 16, color: c.textSecondary),
            prefixIcon: Icon(
              PhosphorIconsLight.magnifyingGlass,
              size: 20,
              color: c.textPrimary,
            ),
            suffixIcon: text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    onPressed: _query.clear,
                    icon: Icon(
                      PhosphorIconsLight.xCircle,
                      size: 20,
                      color: c.textSecondary,
                    ),
                  ),
            filled: true,
            fillColor: c.card,
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.accent, width: 1.4),
            ),
          ),
        ),
        const SizedBox(height: 18),
        ..._findResults(text),
      ],
    );
  }

  List<Widget> _findResults(String text) {
    final p = _parsed;
    if (text.isEmpty) {
      return [
        if (widget.sermonRefs.isNotEmpty) ...[
          _label('In this sermon'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final r in widget.sermonRefs)
                _chip(r, () {
                  final parsed = parseScriptureRef(r);
                  if (parsed == null) return;
                  _openChapter(
                    parsed.book,
                    parsed.chapter ?? 1,
                    from: parsed.verseStart,
                    to: parsed.verseEnd,
                  );
                }),
            ],
          ),
          const SizedBox(height: 20),
        ],
        _rowButton(
          'Browse books',
          'Genesis to Revelation',
          () => setState(() => _view = _View.books),
        ),
      ];
    }
    if (p != null && p.hasVerses) {
      final verses = _preview?.verses ?? const <ScriptureVerse>[];
      return [
        _label('Passage'),
        _ResultTile(
          colors: c,
          title: p.label,
          translation: _translation,
          selected: true,
          body: _previewLoading && verses.isEmpty
              ? null
              : verses.isEmpty
              ? Text(
                  'Text not available offline. You can still insert it.',
                  style: PulpitType.caption(c),
                )
              : _versesText(verses, maxLines: 4, size: 15),
          trailing: widget.goTo ? 'Open' : 'Insert',
          onTap: () => _insert(p.label),
        ),
        const SizedBox(height: 10),
        _rowButton(
          'Read ${p.book.name} ${p.chapter}',
          'Choose verses from the chapter',
          () => _openChapter(
            p.book,
            p.chapter!,
            from: p.verseStart,
            to: p.verseEnd,
          ),
        ),
      ];
    }
    if (p != null) {
      if (p.chapter != null) {
        return [
          _rowButton(
            'Read ${p.label}',
            '${p.book.chapters[p.chapter! - 1]} verses',
            () => _openChapter(p.book, p.chapter!),
          ),
          if (widget.goTo) ...[
            const SizedBox(height: 20),
            _label('Or go to a verse'),
            _verseGrid(p.book, p.chapter!),
          ],
        ];
      }
      return [_label(p.book.name), _chapterGrid(p.book)];
    }
    if (_searching && _hits.isEmpty) {
      return [const LinearProgressIndicator(minHeight: 2)];
    }
    if (text.length < 3) return [];
    if (_hits.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'No verses found for “$text”. Try fewer words, or a reference like Romans 8:28.',
            textAlign: TextAlign.center,
            style: PulpitType.label(c),
          ),
        ),
      ];
    }
    return [
      _label('Verses with “$text”'),
      for (final h in _hits) ...[
        _ResultTile(
          colors: c,
          title: h.reference,
          translation: h.translation,
          body: Text(
            h.text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: PulpitFonts.scripture(
              fontSize: 15,
              height: 1.45,
              color: c.textPrimary,
            ),
          ),
          trailing: widget.goTo ? 'Open' : 'Insert',
          onTap: () => _insert(h.reference),
        ),
        const SizedBox(height: 8),
      ],
    ];
  }

  Widget _buildBooks() {
    final ot = bibleBooks.take(39).toList();
    final nt = bibleBooks.skip(39).toList();
    Widget grid(List<BibleBook> books) => GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      childAspectRatio: 3.4,
      children: [
        for (final b in books)
          Material(
            color: c.card,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => setState(() {
                _book = b;
                _view = _View.chapters;
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    b.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PulpitFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        _label('Old Testament'),
        grid(ot),
        const SizedBox(height: 22),
        _label('New Testament'),
        grid(nt),
      ],
    );
  }

  Widget _buildChapters() {
    final b = _book;
    if (b == null) return const SizedBox.shrink();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [_label('Chapter'), _chapterGrid(b)],
    );
  }

  Widget _buildVerses() {
    final b = _book;
    if (b == null) return const SizedBox.shrink();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        _rowButton(
          'Read Whole Chapter',
          '${b.chapters[_chapter - 1]} verses',
          () => _openChapter(b, _chapter),
        ),
        const SizedBox(height: 20),
        _label('Or go to a verse'),
        _verseGrid(b, _chapter),
      ],
    );
  }

  Widget _chapterGrid(BibleBook b) => _numberGrid(
    label: '${b.name} chapter',
    count: b.chapters.length,
    selected: b == _book && _view != _View.find ? _chapter : null,
    onTap: (i) => _chooseChapter(b, i),
  );

  Widget _verseGrid(BibleBook b, int chapter) => _numberGrid(
    label: 'Verse',
    count: b.chapters[chapter - 1],
    onTap: (v) => _openChapter(b, chapter, from: v),
  );

  Widget _numberGrid({
    required String label,
    required int count,
    required ValueChanged<int> onTap,
    int? selected,
  }) {
    return GridView.count(
      crossAxisCount: 6,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      children: [
        for (var i = 1; i <= count; i++)
          Material(
            color: i == selected ? c.textPrimary : c.card,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onTap(i),
              child: Center(
                child: Text(
                  '$i',
                  semanticsLabel: '$label $i',
                  style: PulpitFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: i == selected ? c.background : c.textPrimary,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRead() {
    final b = _book!;
    if (_chapterLoading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_verses.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'This chapter isn’t available offline yet. Connect to the internet, or type the reference to insert it.',
            textAlign: TextAlign.center,
            style: PulpitType.label(c),
          ),
        ),
      );
    }
    // Laid out in full (a chapter is at most 176 verses) so the sheet can
    // scroll straight to a verse that is not on screen yet.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(
              _selStart == null
                  ? 'Tap a verse, then tap the last verse to take the range.'
                  : _selStart == _selEnd
                  ? 'Now tap the last verse of the passage, or insert this one.'
                  : 'Tap any verse to start again.',
              style: PulpitType.caption(c),
            ),
          ),
          for (final v in _verses) _verseRow(v),
          const SizedBox(height: 16),
          Row(
            children: [
              if (_chapter > 1)
                TextButton.icon(
                  onPressed: () => _openChapter(b, _chapter - 1),
                  icon: const Icon(PhosphorIconsLight.caretLeft, size: 16),
                  label: Text('Chapter ${_chapter - 1}'),
                ),
              const Spacer(),
              if (_chapter < b.chapters.length)
                TextButton.icon(
                  onPressed: () => _openChapter(b, _chapter + 1),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(PhosphorIconsLight.caretRight, size: 16),
                  label: Text('Chapter ${_chapter + 1}'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _verseRow(ScriptureVerse v) {
    final n = v.verseNumber;
    final s = _selStart, e = _selEnd;
    final selected = s != null && e != null && n >= s && n <= e;
    return Semantics(
      key: _verseKeys.putIfAbsent(n, GlobalKey.new),
      button: true,
      selected: selected,
      label: 'Verse $n',
      child: InkWell(
        onTap: () => _tapVerse(n),
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
          decoration: BoxDecoration(
            color: selected ? c.accent.withValues(alpha: 0.14) : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.top,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 5, top: 2),
                    child: Text(
                      '$n',
                      style: PulpitFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: selected ? c.accent : c.textSecondary,
                      ),
                    ),
                  ),
                ),
                TextSpan(text: v.text.trim()),
              ],
            ),
            style:
                PulpitFonts.scripture(
                  fontSize: 18,
                  height: 1.6,
                  color: c.textPrimary,
                ).copyWith(
                  decoration: selected ? TextDecoration.underline : null,
                  decorationColor: c.accent,
                  decorationThickness: 1.6,
                ),
          ),
        ),
      ),
    );
  }

  Widget _buildInsertBar() {
    final ref = _selectionRef!;
    final count = (_selEnd ?? _selStart!) - _selStart! + 1;
    final bool dark = c.isDark;
    final barBg = dark ? const Color(0xFFF1EBDF) : c.textPrimary;
    final barInk = dark ? const Color(0xFF17130C) : c.background;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
        decoration: BoxDecoration(
          color: barBg,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    ref.replaceAll('-', '–'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PulpitFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: barInk,
                    ),
                  ),
                  Text(
                    '$count ${count == 1 ? 'verse' : 'verses'} · $_translation',
                    style: PulpitFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: barInk.withValues(alpha: 0.65),
                    ),
                  ),
                ],
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: barInk,
                foregroundColor: barBg,
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: PulpitFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: () => _insert(ref),
              child: const Text('Insert Passage'),
            ),
          ],
        ),
      ),
    );
  }

  // ── Small pieces ─────────────────────────────────────────────────────────

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(t.toUpperCase(), style: PulpitType.eyebrow(c.textSecondary)),
  );

  Widget _chip(String t, VoidCallback onTap) => Material(
    color: c.card,
    borderRadius: BorderRadius.circular(10),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Text(
          t,
          style: PulpitFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: c.textPrimary,
          ),
        ),
      ),
    ),
  );

  Widget _rowButton(String title, String sub, VoidCallback onTap) => Material(
    color: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: c.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: PulpitFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
            ),
            Text(sub, style: PulpitType.caption(c)),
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

  Widget _versesText(
    List<ScriptureVerse> verses, {
    int? maxLines,
    double size = 16,
  }) {
    return Text.rich(
      TextSpan(
        children: [
          for (final v in verses) ...[
            TextSpan(
              text: '${v.verseNumber} ',
              style: PulpitFonts.inter(
                fontSize: size * 0.68,
                fontWeight: FontWeight.w700,
                color: c.accent,
              ),
            ),
            TextSpan(text: '${v.text.trim()} '),
          ],
        ],
      ),
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: PulpitFonts.scripture(
        fontSize: size,
        height: 1.5,
        color: c.textPrimary,
      ),
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.colors,
    required this.title,
    required this.translation,
    required this.body,
    required this.trailing,
    required this.onTap,
    this.selected = false,
  });

  final PulpitColors colors;
  final String title;
  final String translation;
  final Widget? body;
  final String trailing;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Material(
      color: selected ? c.accent.withValues(alpha: 0.10) : c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? c.accent : c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title.replaceAll('-', '–').toUpperCase(),
                      style: PulpitType.eyebrow(
                        selected ? c.accent : c.textPrimary,
                      ).copyWith(fontSize: 12),
                    ),
                  ),
                  Text(translation, style: PulpitType.eyebrow(c.textSecondary)),
                  const SizedBox(width: 10),
                  Text(
                    trailing,
                    style: PulpitFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: c.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              body ?? const LinearProgressIndicator(minHeight: 2),
            ],
          ),
        ),
      ),
    );
  }
}

class _TranslationButton extends StatelessWidget {
  const _TranslationButton({
    required this.colors,
    required this.value,
    required this.onChanged,
  });

  final PulpitColors colors;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Translation',
      initialValue: value,
      onSelected: onChanged,
      color: colors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      itemBuilder: (_) => [
        for (final t in availableTranslations)
          PopupMenuItem(
            value: t.code,
            child: Text(
              '${t.shortName} · ${t.name}',
              style: PulpitFonts.inter(fontSize: 14, color: colors.textPrimary),
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              style: PulpitFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              PhosphorIconsLight.caretDown,
              size: 12,
              color: colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
