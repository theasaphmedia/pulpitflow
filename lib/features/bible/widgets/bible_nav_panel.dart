import 'package:flutter/material.dart';

import '../../../core/constants/bible_books.dart';
import '../../../core/theme/app_theme.dart';

/// Desktop only: every book beside the text, with the open book's chapters
/// under it, so any chapter is two clicks away.
class BibleNavPanel extends StatefulWidget {
  const BibleNavPanel({
    super.key,
    required this.colors,
    required this.book,
    required this.chapter,
    required this.onOpen,
  });

  final PulpitColors colors;
  final String book;
  final int chapter;
  final void Function(String book, int chapter) onOpen;

  @override
  State<BibleNavPanel> createState() => _BibleNavPanelState();
}

class _BibleNavPanelState extends State<BibleNavPanel> {
  static const _rowHeight = 38.0;
  late String? _open = widget.book;
  late final _scroll = ScrollController(
    initialScrollOffset: _offsetOf(widget.book),
  );

  double _offsetOf(String book) {
    final i = bibleBooks.indexWhere((b) => b.name == book);
    return i <= 2 ? 0 : (i - 2) * _rowHeight;
  }

  @override
  void didUpdateWidget(covariant BibleNavPanel old) {
    super.didUpdateWidget(old);
    if (old.book == widget.book) return;
    final chosenHere = _open == widget.book;
    _open = widget.book;
    // Follow the reader into a new book, but don't move the list under a
    // pointer that has just clicked in it.
    if (!chosenHere) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.jumpTo(
          _offsetOf(widget.book).clamp(0, _scroll.position.maxScrollExtent),
        );
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Container(
      width: 236,
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: c.border, width: 0.5)),
      ),
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
        itemCount: bibleBooks.length,
        itemBuilder: (context, i) {
          final book = bibleBooks[i];
          final open = _open == book.name;
          final current = widget.book == book.name;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                button: true,
                expanded: open,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _open = open ? null : book.name),
                  child: SizedBox(
                    height: _rowHeight,
                    width: double.infinity,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          book.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PulpitFonts.inter(
                            fontSize: 14,
                            fontWeight: current
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: current ? c.textPrimary : c.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (open)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (var n = 1; n <= book.chapters.length; n++)
                        _chapter(c, book.name, n),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _chapter(PulpitColors c, String book, int n) {
    final on = widget.book == book && widget.chapter == n;
    return Semantics(
      button: true,
      selected: on,
      label: '$book chapter $n',
      excludeSemantics: true,
      child: Material(
        color: on ? c.textPrimary : c.card,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => widget.onOpen(book, n),
          child: SizedBox(
            width: 36,
            height: 32,
            child: Center(
              child: Text(
                '$n',
                style: PulpitFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: on ? c.background : c.textPrimary,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
