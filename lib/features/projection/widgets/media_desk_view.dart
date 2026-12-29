import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/scripture_reference.dart';
import '../../../core/full_screen.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/scripture_model.dart';
import '../../../shared/widgets/wide_layout.dart';
import '../../church/widgets/church_ui.dart';
import '../media_desk.dart';
import '../screen_frame.dart';
import '../screen_window.dart';
import '../scripture_listener.dart';
import 'desk_widgets.dart';
import 'listen_panel.dart';
import 'screen_view.dart';

const _versions = ['KJV', 'NKJV', 'NIV', 'ESV', 'NLT', 'AMP'];

/// The media team's controls: what's on screen now, a way back to the
/// pastor, and anything else they need to put up.
class MediaDeskView extends StatefulWidget {
  const MediaDeskView({
    super.key,
    required this.desk,
    required this.window,
    required this.colors,
    required this.code,
    required this.connected,
    required this.connecting,
    required this.onConnect,
    required this.onDisconnect,
    required this.onFill,
    required this.onBack,
  });

  final MediaDesk desk;
  final ScreenWindow window;
  final PulpitColors colors;

  /// The pastor's code, or empty before connecting.
  final String code;
  final bool connected;
  final bool connecting;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;

  /// Shows the big screen in this window instead of the controls.
  final VoidCallback onFill;
  final VoidCallback onBack;

  @override
  State<MediaDeskView> createState() => _MediaDeskViewState();
}

class _MediaDeskViewState extends State<MediaDeskView> {
  final _find = TextEditingController();
  final _findFocus = FocusNode();

  /// Holds the keyboard when nothing is being typed.
  final _root = FocusNode(debugLabel: 'media desk', skipTraversal: true);
  Timer? _typing;
  int _asked = 0;
  int _tab = 0;

  DeskItem? _found;
  List<ScriptureSearchHit> _hits = const [];
  bool _looking = false;
  String? _problem;

  final _ears = ScriptureListener();

  /// Scriptures heard from the pastor, newest first.
  List<DeskItem> _heard = const [];

  MediaDesk get desk => widget.desk;
  PulpitColors get c => widget.colors;

  @override
  void initState() {
    super.initState();
    // Listens to the whole window, so a slide clicker works whatever was
    // clicked last.
    HardwareKeyboard.instance.addHandler(_onKey);
    _ears.onHeard = _onHeard;
    desk.addListener(_shareContext);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    desk.removeListener(_shareContext);
    _ears.dispose();
    _typing?.cancel();
    _find.dispose();
    _findFocus.dispose();
    _root.dispose();
    super.dispose();
  }

  // ── Keys ──────────────────────────────────────────────────────────────────

  /// Arrows and slide clickers move through what's on screen; Esc goes back
  /// to the pastor; Ctrl+F jumps to the scripture box.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    // A sheet, menu or dialog is open.
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.keyF &&
        HardwareKeyboard.instance.isControlPressed) {
      setState(() => _tab = 0);
      _findFocus.requestFocus();
      return true;
    }
    if (key == LogicalKeyboardKey.f2 && _heard.isNotEmpty) {
      _showRef(_heard.first.ref!);
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      // While this window is full screen, Esc leaves full screen first.
      if (FullScreen.on || (desk.following && !desk.blank)) return false;
      desk.backToPastor();
      return true;
    }
    if (key == LogicalKeyboardKey.pageDown ||
        (!_typingWords && key == LogicalKeyboardKey.arrowRight)) {
      _step(desk.next);
      return true;
    }
    if (key == LogicalKeyboardKey.pageUp ||
        (!_typingWords && key == LogicalKeyboardKey.arrowLeft)) {
      _step(desk.previous);
      return true;
    }
    return false;
  }

  bool get _typingWords {
    final focus = FocusManager.instance.primaryFocus?.context;
    // An empty scripture box has nowhere for the arrows to go.
    return focus != null &&
        !(_findFocus.hasFocus && _find.text.isEmpty) &&
        (focus.widget is EditableText ||
            focus.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  /// These keys change slides, so they mustn't also scroll or move the highlight between
  /// buttons, where the next Space would press one.
  KeyEventResult _keepArrows(FocusNode _, KeyEvent e) =>
      e.logicalKey == LogicalKeyboardKey.pageDown ||
          e.logicalKey == LogicalKeyboardKey.pageUp ||
          !_typingWords &&
              (e.logicalKey == LogicalKeyboardKey.arrowRight ||
                  e.logicalKey == LogicalKeyboardKey.arrowLeft)
      ? KeyEventResult.handled
      : KeyEventResult.ignored;

  Future<void> _step(Future<bool> Function() move) async {
    if (!await move()) _noPassage();
  }

  void _noPassage() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'That passage didn’t load, so the screen hasn’t changed. Check the '
          'internet connection.',
        ),
      ),
    );
  }

  // ── Listening ─────────────────────────────────────────────────────────────

  ScriptureRef? _shared;

  /// Tells the listener which passage is in view, so it understands the
  /// pastor saying "look at verse thirty".
  void _shareContext() {
    final notes = desk.pastor?.scriptureRef;
    final ref =
        desk.live?.ref ?? (notes == null ? null : parseScriptureRef(notes));
    if (ref?.chapter == null || ref!.label == _shared?.label) return;
    _shared = ref;
    _ears.context = ref;
  }

  Future<void> _onHeard(ScriptureRef ref) async {
    // "Romans 8" again, while verse 28 of it is up: nothing new.
    final last = _heard.firstOrNull?.ref;
    if (!ref.hasVerses &&
        last?.book == ref.book &&
        last?.chapter == ref.chapter) {
      return;
    }
    final item = await desk.find(ref);
    if (item == null || !mounted) return;
    setState(() {
      _heard = [
        item,
        for (final h in _heard)
          // "Romans 8", then "verse 28": the fuller one replaces it.
          if (h.title != item.title &&
              !(h.ref!.book == ref.book &&
                  h.ref!.chapter == ref.chapter &&
                  (!h.ref!.hasVerses || h.ref!.verseStart == ref.verseStart)))
            h,
      ].take(8).toList();
    });
    if (_ears.automatic && ref.hasVerses && desk.live?.title != item.title) {
      desk.show(item);
    }
  }

  void _searchWords(String words) {
    _find.text = words;
    setState(() => _tab = 0);
    _typed(words);
  }

  // ── Finding scripture ─────────────────────────────────────────────────────

  void _typed(String text) {
    _typing?.cancel();
    final ask = ++_asked;
    if (text.trim().length < 2 && desk.read(text) == null) {
      setState(() {
        _found = null;
        _hits = const [];
        _looking = false;
        _problem = null;
      });
      return;
    }
    _typing = Timer(const Duration(milliseconds: 350), () => _look(text, ask));
  }

  Future<void> _look(String text, int ask) async {
    setState(() {
      _looking = true;
      _problem = null;
    });
    final ref = desk.read(text);
    final found = ref == null ? null : await desk.find(ref);
    final hits = ref == null && text.trim().length >= 4
        ? await desk.search(text)
        : const <ScriptureSearchHit>[];
    if (!mounted || ask != _asked) return;
    setState(() {
      _looking = false;
      _found = found;
      _hits = hits;
      _problem = found != null || hits.isNotEmpty
          ? null
          : ref != null
          ? '${ref.label} didn’t load. Check the internet connection.'
          : 'Nothing found. Try a reference, like “rom 8 28”, or a few words '
                'from the verse.';
    });
  }

  Future<void> _submit() async {
    final ref = desk.read(_find.text);
    if (ref == null) {
      _findFocus.requestFocus();
      return;
    }
    await _showRef(ref);
  }

  Future<void> _showRef(ScriptureRef ref) async {
    _typing?.cancel();
    _asked++;
    setState(() => _looking = true);
    final ok = await desk.showScripture(ref);
    if (!mounted) return;
    setState(() {
      _looking = false;
      if (ok) {
        _find.clear();
        _found = null;
        _hits = const [];
        _problem = null;
      }
    });
    if (!ok) _noPassage();
    // Ready for the next one straight away.
    _findFocus.requestFocus();
  }

  void _showHit(ScriptureSearchHit hit) {
    final ref = parseScriptureRef(hit.reference);
    if (ref != null && ref.hasVerses) {
      _showRef(ref);
    } else {
      desk.show(
        DeskItem(
          hit.reference,
          scriptureSlides('${hit.reference} · ${hit.translation}', [
            ScriptureVerse(verseNumber: 0, text: hit.text),
          ]),
        ),
      );
    }
  }

  // ── Library ───────────────────────────────────────────────────────────────

  Future<void> _editWords([SavedItem? item]) async {
    final saved = await showModalBottomSheet<SavedItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _WordsSheet(colors: c, item: item),
    );
    if (saved != null) await desk.save(saved);
  }

  Future<void> _addFiles() async {
    const videos = ['mp4', 'mov', 'wmv', 'avi', 'mkv', 'webm', 'm4v'];
    const pictures = ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp'];
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowMultiple: true,
        allowedExtensions: [...pictures, ...videos],
      );
      for (final f in picked?.files ?? const <PlatformFile>[]) {
        final path = f.path;
        if (path == null) continue;
        final ext = (f.extension ?? '').toLowerCase();
        await desk.save(
          SavedItem(
            id: const Uuid().v4(),
            title: f.name,
            kind: videos.contains(ext) ? FrameKind.video : FrameKind.picture,
            path: path,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Those files didn’t open. Try again.')),
      );
    }
  }

  Future<void> _remove(SavedItem item) async {
    final at = desk.library.indexOf(item);
    await desk.remove(item);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${item.title} removed'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => desk.restore(item, at),
        ),
      ),
    );
  }

  Future<void> _openProjector() async {
    try {
      await widget.window.open();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('The projector screen didn’t open. Try again.'),
        ),
      );
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _root,
      autofocus: true,
      onKeyEvent: _keepArrows,
      child: ListenableBuilder(
        listenable: Listenable.merge([desk, widget.window, _ears]),
        builder: (context, _) => SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= kWideLayout;
              final screen = [
                _preview(wide ? box.maxHeight * 0.44 : double.infinity),
                if (widget.code.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _pastorBar(),
                ],
                const SizedBox(height: 14),
                _transport(),
              ];
              return Column(
                children: [
                  _header(wide),
                  Divider(height: 1, color: c.border),
                  Expanded(
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                flex: 6,
                                child: ListView(
                                  primary: false,
                                  padding: const EdgeInsets.all(20),
                                  children: [...screen, ..._slides()],
                                ),
                              ),
                              VerticalDivider(width: 1, color: c.border),
                              Expanded(
                                flex: 5,
                                child: ListView(
                                  primary: false,
                                  padding: const EdgeInsets.all(20),
                                  children: _shelf(),
                                ),
                              ),
                            ],
                          )
                        : ListView(
                            primary: false,
                            padding: EdgeInsets.fromLTRB(
                              20,
                              16,
                              20,
                              32 + MediaQuery.viewInsetsOf(context).bottom,
                            ),
                            children: [
                              ...screen,
                              const SizedBox(height: 24),
                              ..._shelf(),
                              ..._slides(),
                            ],
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _header(bool wide) {
    final open = widget.window.isOpen;
    final output = ScreenWindow.supported
        ? DeskButton(
            colors: c,
            icon: open
                ? PhosphorIconsLight.xCircle
                : PhosphorIconsLight.projectorScreen,
            label: widget.window.isOpening
                ? 'Opening…'
                : open
                ? 'Close Projector'
                : 'Open Projector',
            strong: !open,
            onTap: widget.window.isOpening
                ? null
                : open
                ? widget.window.close
                : _openProjector,
          )
        : DeskButton(
            colors: c,
            icon: PhosphorIconsLight.arrowsOut,
            label: 'Fill Screen',
            strong: true,
            onTap: widget.onFill,
          );
    final code = widget.code.isEmpty
        ? DeskButton(
            colors: c,
            icon: PhosphorIconsLight.plugsConnected,
            label: widget.connecting ? 'Connecting…' : 'Connect to Pastor',
            onTap: widget.connecting ? null : widget.onConnect,
          )
        : DeskButton(
            colors: c,
            icon: PhosphorIconsLight.plugsConnected,
            dot: widget.connected ? c.success : c.error,
            label: widget.connected ? widget.code : 'Reconnecting…',
            tooltip: 'Disconnect from the pastor',
            onTap: widget.onDisconnect,
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: widget.onBack,
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 18,
              color: c.textPrimary,
            ),
          ),
          if (wide) ...[
            const SizedBox(width: 4),
            Text('Media desk', style: PulpitType.title(c)),
          ],
          const SizedBox(width: 12),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [code, output],
            ),
          ),
        ],
      ),
    );
  }

  Widget _preview(double tallest) {
    final what = desk.blank
        ? 'Blank screen'
        : desk.following
        ? (widget.code.isEmpty ? 'Nothing yet' : 'Following the pastor')
        : desk.live!.title;
    final empty = desk.following && !desk.blank && desk.pastor == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              ScreenWindow.supported && !widget.window.isOpen
                  ? 'PREVIEW'
                  : 'ON SCREEN',
              style: PulpitType.eyebrow(c.textSecondary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                what,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PulpitFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: tallest),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: desk.following ? c.border : c.accent,
                  width: desk.following ? 1 : 2,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ScreenView(frame: desk.frame, colors: c, preview: true),
                    if (empty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            widget.code.isEmpty
                                ? 'Nothing on screen yet. Put something up, or '
                                      'connect to the pastor.'
                                : 'Waiting for the pastor. You can put something '
                                      'up meanwhile.',
                            textAlign: TextAlign.center,
                            style: PulpitType.label(c),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (ScreenWindow.supported && widget.window.isOpen)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Wrong display? Press Windows + P and choose Extend, then close '
              'and reopen the projector.',
              style: PulpitType.caption(c),
            ),
          ),
      ],
    );
  }

  /// Where the pastor is, and the way back to them.
  Widget _pastorBar() {
    final now = desk.pastorNow;
    final p = desk.pastor;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p == null
                      ? 'PASTOR'
                      : 'PASTOR · ${p.blockIndex + 1} OF ${p.totalBlocks}',
                  style: PulpitType.eyebrow(c.textSecondary),
                ),
                const SizedBox(height: 3),
                Text(
                  now ?? 'Waiting for their next move',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (!desk.following) ...[
            const SizedBox(width: 12),
            DeskButton(
              colors: c,
              icon: PhosphorIconsLight.arrowUUpLeft,
              label: 'Back to Pastor',
              strong: true,
              tooltip: 'Esc',
              onTap: desk.backToPastor,
            ),
          ],
        ],
      ),
    );
  }

  Widget _transport() {
    final f = desk.live?.slides[desk.index];
    final video = f?.kind == FrameKind.video;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (video) ...[
          DeskButton(
            colors: c,
            icon: f!.playing
                ? PhosphorIconsLight.pause
                : PhosphorIconsLight.play,
            label: f.playing ? 'Pause' : 'Play',
            onTap: desk.togglePlaying,
          ),
          DeskButton(
            colors: c,
            icon: PhosphorIconsLight.arrowCounterClockwise,
            label: 'Start Again',
            onTap: desk.restartVideo,
          ),
        ] else ...[
          DeskButton(
            colors: c,
            icon: PhosphorIconsLight.caretLeft,
            label: 'Previous',
            tooltip: 'Left arrow or Page Up',
            onTap: desk.canPrevious ? () => _step(desk.previous) : null,
          ),
          DeskButton(
            colors: c,
            icon: PhosphorIconsLight.caretRight,
            label:
                desk.live?.ref?.hasVerses == true &&
                    desk.index == desk.live!.slides.length - 1
                ? 'Next Verse'
                : 'Next',
            tooltip: 'Right arrow or Page Down',
            onTap: desk.canNext ? () => _step(desk.next) : null,
          ),
        ],
        DeskButton(
          colors: c,
          icon: desk.blank
              ? PhosphorIconsLight.eye
              : PhosphorIconsLight.eyeSlash,
          label: desk.blank ? 'Show Again' : 'Blank Screen',
          onTap: desk.toggleBlank,
        ),
        if (widget.code.isEmpty)
          DeskButton(
            colors: c,
            icon: PhosphorIconsLight.x,
            label: 'Clear',
            tooltip: 'Esc',
            onTap: desk.following ? null : desk.backToPastor,
          ),
      ],
    );
  }

  /// Every slide of a song or long passage, to jump straight to one.
  List<Widget> _slides() {
    final item = desk.live;
    if (item == null || item.slides.length < 2) return const [];
    return [
      const SizedBox(height: 20),
      Text('SLIDES', style: PulpitType.eyebrow(c.textSecondary)),
      const SizedBox(height: 8),
      for (final (i, s) in item.slides.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: DeskRow(
            colors: c,
            selected: i == desk.index && !desk.blank,
            leading: Text(
              '${i + 1}',
              style: PulpitFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: c.accent,
              ),
            ),
            title: s.kind == FrameKind.scripture
                ? s.verses.map((v) => '${v.verseNumber} ${v.text}').join(' ')
                : s.text,
            onTap: () => desk.show(item, slide: i),
          ),
        ),
    ];
  }

  List<Widget> _shelf() => [
    if (ScriptureListener.supported) ...[
      ListenPanel(
        colors: c,
        listener: _ears,
        heard: _heard,
        onShow: _showRef,
        onSearch: _searchWords,
      ),
      const SizedBox(height: 18),
    ],
    Row(
      children: [
        for (final (i, label) in [
          'Scripture',
          'Words',
          if (!kIsWeb) 'Media',
        ].indexed) ...[
          Expanded(
            child: Semantics(
              selected: _tab == i,
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  backgroundColor: _tab == i ? c.card : null,
                  foregroundColor: _tab == i ? c.textPrimary : c.textSecondary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(
                      color: _tab == i ? c.border : Colors.transparent,
                    ),
                  ),
                  textStyle: PulpitFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: () {
                  _root.requestFocus();
                  setState(() => _tab = i);
                },
                child: Text(label),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ],
    ),
    const SizedBox(height: 18),
    ...switch (_tab) {
      0 => _scripture(),
      1 => _words(),
      _ => _media(),
    },
  ];

  List<Widget> _scripture() {
    final found = _found;
    return [
      TextField(
        controller: _find,
        focusNode: _findFocus,
        autofocus: MediaQuery.sizeOf(context).width >= kWideLayout,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.go,
        onChanged: _typed,
        onSubmitted: (_) => _submit(),
        onTapOutside: (_) => _root.requestFocus(),
        style: PulpitFonts.inter(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: c.textPrimary,
        ),
        decoration: InputDecoration(
          labelText: 'Scripture',
          floatingLabelBehavior: FloatingLabelBehavior.always,
          labelStyle: PulpitType.label(c),
          hintText: 'rom 8 28, or words from the verse…',
          hintStyle: PulpitFonts.inter(fontSize: 16, color: c.textSecondary),
          filled: true,
          fillColor: c.card,
          suffixIcon: _looking
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : null,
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
      const SizedBox(height: 8),
      Text(
        desk.recent.isEmpty
            ? 'Press Enter to put it on screen.'
            : 'Press Enter to put it on screen. For another verse of '
                  '${desk.recent.first.book.name} '
                  '${desk.recent.first.chapter}, type the number alone.',
        style: PulpitType.caption(c),
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final v in _versions)
            ChoiceChip(
              label: Text(v),
              selected: desk.translation == v,
              showCheckmark: false,
              labelStyle: PulpitFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: desk.translation == v ? c.onAccent : c.textPrimary,
              ),
              selectedColor: c.accent,
              backgroundColor: c.card,
              side: BorderSide(
                color: desk.translation == v ? c.accent : c.border,
              ),
              onSelected: (_) async {
                if (!await desk.setTranslation(v)) _noPassage();
                if (_find.text.isNotEmpty) _typed(_find.text);
              },
            ),
        ],
      ),
      const SizedBox(height: 18),
      if (_problem != null)
        Semantics(
          liveRegion: true,
          child: Text(_problem!, style: PulpitType.label(c)),
        ),
      if (found != null)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                found.slides.first.heading,
                style: PulpitFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                found.slides.first.verses.map((v) => v.text.trim()).join(' '),
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: PulpitType.verse(c.textPrimary, size: 17),
              ),
              if (found.slides.length > 1) ...[
                const SizedBox(height: 6),
                Text(
                  '${found.slides.length} slides',
                  style: PulpitType.caption(c),
                ),
              ],
              const SizedBox(height: 14),
              churchPrimaryButton(
                c,
                'Put on Screen',
                () => _showRef(found.ref!),
              ),
            ],
          ),
        ),
      for (final h in _hits)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: DeskRow(
            colors: c,
            title: h.reference,
            body: h.text,
            onTap: () => _showHit(h),
          ),
        ),
      if (_find.text.isEmpty && desk.recent.isNotEmpty) ...[
        Text('SHOWN TODAY', style: PulpitType.eyebrow(c.textSecondary)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final r in desk.recent)
              ActionChip(
                label: Text(r.label),
                labelStyle: PulpitFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
                backgroundColor: c.card,
                side: BorderSide(color: c.border),
                onPressed: () => _showRef(r),
              ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _words() {
    final items = [
      for (final x in desk.library)
        if (x.kind == FrameKind.words) x,
    ];
    return [
      churchSecondaryButton(c, 'Add Song or Notice', _editWords),
      const SizedBox(height: 14),
      if (items.isEmpty)
        Text(
          'Save lyrics and notices here before the service, then put them up '
          'with one click. They stay on this device.',
          style: PulpitType.label(c),
        ),
      for (final x in items)
        _saved(
          x,
          body: x.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
          onEdit: () => _editWords(x),
        ),
    ];
  }

  List<Widget> _media() {
    final items = [
      for (final x in desk.library)
        if (x.kind != FrameKind.words) x,
    ];
    return [
      churchSecondaryButton(c, 'Add Pictures or Videos', _addFiles),
      const SizedBox(height: 14),
      if (items.isEmpty)
        Text(
          'Add welcome slides, flyers and videos from this computer. Keep the '
          'files where they are, because the app opens them from there.',
          style: PulpitType.label(c),
        ),
      for (final x in items)
        _saved(x, body: x.kind == FrameKind.video ? 'Video' : 'Picture'),
    ];
  }

  Widget _saved(SavedItem x, {required String body, VoidCallback? onEdit}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: DeskRow(
          colors: c,
          selected: desk.live?.id == x.id,
          title: x.title,
          body: body,
          onTap: () => desk.show(x.toDesk()),
          trailing: PopupMenuButton<VoidCallback>(
            tooltip: 'More for ${x.title}',
            icon: Icon(
              PhosphorIconsLight.dotsThreeVertical,
              color: c.textSecondary,
            ),
            onSelected: (run) => run(),
            itemBuilder: (_) => [
              if (onEdit != null)
                PopupMenuItem(value: onEdit, child: const Text('Edit')),
              PopupMenuItem(
                value: () => _remove(x),
                child: const Text('Remove'),
              ),
            ],
          ),
        ),
      );
}

class _WordsSheet extends StatefulWidget {
  const _WordsSheet({required this.colors, this.item});

  final PulpitColors colors;
  final SavedItem? item;

  @override
  State<_WordsSheet> createState() => _WordsSheetState();
}

class _WordsSheetState extends State<_WordsSheet> {
  late final _title = TextEditingController(text: widget.item?.title);
  late final _text = TextEditingController(text: widget.item?.text);
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final text = _text.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Type or paste the words first.');
      return;
    }
    final title = _title.text.trim();
    Navigator.pop(
      context,
      SavedItem(
        id: widget.item?.id ?? const Uuid().v4(),
        title: title.isEmpty ? text.split('\n').first.trim() : title,
        kind: FrameKind.words,
        text: text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Song or notice', style: PulpitType.title(c)),
                const SizedBox(height: 16),
                churchFieldLabel(c, 'TITLE'),
                churchTextField(
                  c,
                  _title,
                  'Welcome, or the song’s name',
                  capitalization: TextCapitalization.sentences,
                ),
                const SizedBox(height: 16),
                churchFieldLabel(c, 'WORDS'),
                churchTextField(
                  c,
                  _text,
                  'Leave an empty line between slides',
                  maxLines: 12,
                  error: _error,
                  capitalization: TextCapitalization.sentences,
                  keyboardType: TextInputType.multiline,
                  onChanged: (_) => setState(() => _error = null),
                ),
                const SizedBox(height: 8),
                Text(switch (wordSlides(_text.text).length) {
                  0 => 'Each block of words becomes a slide.',
                  1 => '1 slide',
                  final n => '$n slides',
                }, style: PulpitType.caption(c)),
                const SizedBox(height: 16),
                churchPrimaryButton(c, 'Save', _save),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
