import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/preview.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/scripture_model.dart';
import '../../../data/services/preach_session_service.dart';
import '../../../data/services/scripture_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../widgets/church_ui.dart';
import '../widgets/live_now_card.dart';

/// Listening mode: a member follows the sermon on their phone while it is
/// preached. Joins the same Realtime broadcast the projector uses, shows
/// what is on screen now, and keeps every passage and point from earlier
/// in the message so nothing is missed.
class ListenScreen extends ConsumerStatefulWidget {
  const ListenScreen({
    super.key,
    required this.code,
    this.sermonTitle,
    this.churchName,
  });

  final String code;
  final String? sermonTitle;
  final String? churchName;

  @override
  ConsumerState<ListenScreen> createState() => _ListenScreenState();
}

class _ListenScreenState extends ConsumerState<ListenScreen> {
  RealtimeChannel? _channel;
  Timer? _reconnect;
  Timer? _previewTimer;
  bool _connected = false;
  int _lastSeq = -1;

  PreachPayload? _now;
  // Everything shown so far, by block index, in the order it first arrived.
  final _seen = <int, PreachPayload>{};
  final _order = <int>[];

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    if (kPulpitPreview) {
      _startPreview();
    } else {
      _join();
    }
  }

  @override
  void dispose() {
    _reconnect?.cancel();
    _previewTimer?.cancel();
    final ch = _channel;
    if (ch != null) Supabase.instance.client.removeChannel(ch);
    WakelockPlus.disable();
    super.dispose();
  }

  // ── Connection ────────────────────────────────────────────────────────────

  Future<void> _join() async {
    final old = _channel;
    if (old != null) await Supabase.instance.client.removeChannel(old);
    _lastSeq = -1;
    _channel = preachSessionService.joinSession(
      widget.code,
      _receive,
      onStatusChange: (status, _) {
        if (!mounted) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          _reconnect?.cancel();
          setState(() => _connected = true);
          return;
        }
        setState(() => _connected = false);
        _reconnect?.cancel();
        _reconnect = Timer(const Duration(seconds: 3), () {
          if (mounted) _join();
        });
      },
    );
  }

  void _receive(PreachPayload p) {
    // Delivery order isn't guaranteed; drop anything older than shown.
    if (p.seq != 0 && p.seq <= _lastSeq) return;
    if (!mounted) return;
    setState(() {
      _lastSeq = p.seq;
      _connected = true;
      _now = p;
      if (!_seen.containsKey(p.blockIndex)) _order.add(p.blockIndex);
      _seen[p.blockIndex] = p;
    });
  }

  // Preview builds play a short sample message so the screen can be seen.
  void _startPreview() {
    const blocks = <(String, String?)>[
      ('Hagar ran from Sarai into the wilderness, alone and unseen.', null),
      ('', 'Genesis 16:13'),
      ('1. God sees you in the wilderness, not only in the temple.', null),
      ('', 'Psalm 139:7-10'),
      ('2. Being seen is the beginning of being sent back with hope.', null),
      ('', 'Matthew 6:6'),
    ];
    var i = 0;
    void emit() {
      if (i >= blocks.length) return;
      final (text, ref) = blocks[i];
      _receive(
        PreachPayload(
          sermonId: 'preview',
          sermonTitle: widget.sermonTitle ?? 'The God Who Sees',
          seriesName: 'Names of God',
          blockIndex: i,
          totalBlocks: 9,
          blockText: text,
          scriptureRef: ref,
          translation: 'KJV',
          isScripture: ref != null,
          fontSize: 22,
          seq: i + 1,
        ),
      );
      i++;
    }

    emit();
    emit();
    emit();
    _previewTimer = Timer.periodic(const Duration(seconds: 5), (_) => emit());
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    // The church's live row disappears when the preacher stops: show that
    // the message has ended instead of leaving the last point frozen.
    final live = ref.watch(churchLiveProvider);
    final ended =
        !kPulpitPreview && _now != null && live.hasValue && live.value == null;

    final title = _now?.sermonTitle.trim().isNotEmpty == true
        ? _now!.sermonTitle
        : (widget.sermonTitle ?? 'Today’s message');
    final series = _now?.seriesName;
    final earlier = [
      for (final i in _order.reversed)
        if (i != _now?.blockIndex) _seen[i]!,
    ];

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _topBar(c, ended)),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if ((series ?? '').trim().isNotEmpty) ...[
                      Text(
                        series!.trim().toUpperCase(),
                        style: PulpitType.eyebrow(c.accent),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      title,
                      style: PulpitFonts.display(
                        fontSize: 30,
                        fontWeight: FontWeight.w300,
                        height: 1.15,
                        color: c.textPrimary,
                      ),
                    ),
                    if (_now != null) ...[
                      const SizedBox(height: 14),
                      _Progress(colors: c, payload: _now!),
                    ],
                    const SizedBox(height: 22),
                    if (ended) _ended(c),
                    if (_now == null)
                      _waiting(c)
                    else
                      _NowCard(
                        key: ValueKey('now_${_now!.blockIndex}'),
                        colors: c,
                        payload: _now!,
                        dimmed: ended,
                      ),
                  ],
                ),
              ),
            ),
            if (earlier.isNotEmpty) ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 30, 20, 10),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    'EARLIER IN THE MESSAGE',
                    style: PulpitType.eyebrow(c.textSecondary),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverList.separated(
                  itemCount: earlier.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: c.border),
                  itemBuilder: (_, i) =>
                      _EarlierRow(colors: c, payload: earlier[i]),
                ),
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ],
        ),
      ),
    );
  }

  Widget _topBar(PulpitColors c, bool ended) {
    final church = (widget.churchName ?? '').trim();
    final status = ended
        ? 'ENDED'
        : _connected || kPulpitPreview
        ? 'LIVE'
        : 'CONNECTING';
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 20, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () => context.canPop() ? context.pop() : context.go('/'),
            icon: Icon(PhosphorIconsLight.caretLeft, color: c.textPrimary),
          ),
          if (!ended && (_connected || kPulpitPreview))
            const LiveDot()
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.textSecondary.withValues(alpha: 0.5),
              ),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              church.isEmpty ? status : '$status · ${church.toUpperCase()}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PulpitType.eyebrow(
                ended || !(_connected || kPulpitPreview)
                    ? c.textSecondary
                    : kLiveEmber,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _waiting(PulpitColors c) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 26),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _connected ? 'You’re in.' : 'Joining the service…',
            style: PulpitFonts.display(
              fontSize: 20,
              fontWeight: FontWeight.w500,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Scripture and points appear here as the preacher reaches them. '
            'Your screen stays on while you follow.',
            style: PulpitFonts.inter(
              fontSize: 14,
              height: 1.5,
              color: c.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ended(PulpitColors c) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: c.accent.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'The message has ended',
              style: PulpitFonts.display(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Everything shown today stays below until you leave.',
              style: PulpitFonts.inter(fontSize: 13.5, color: c.textSecondary),
            ),
            const SizedBox(height: 14),
            churchSecondaryButton(c, 'Back to Home', () => context.go('/')),
          ],
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.colors, required this.payload});

  final PulpitColors colors;
  final PreachPayload payload;

  @override
  Widget build(BuildContext context) {
    final total = payload.totalBlocks < 1 ? 1 : payload.totalBlocks;
    final value = ((payload.blockIndex + 1) / total).clamp(0.0, 1.0);
    return Semantics(
      label: 'Part ${payload.blockIndex + 1} of $total',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: value,
          minHeight: 3,
          backgroundColor: colors.border,
          color: colors.accent,
        ),
      ),
    );
  }
}

/// What is on screen in the church right now.
class _NowCard extends StatelessWidget {
  const _NowCard({
    super.key,
    required this.colors,
    required this.payload,
    this.dimmed = false,
  });

  final PulpitColors colors;
  final PreachPayload payload;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final p = payload;
    return AnimatedOpacity(
      opacity: dimmed ? 0.6 : 1,
      duration: const Duration(milliseconds: 300),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ON SCREEN NOW', style: PulpitType.eyebrow(c.accent)),
            const SizedBox(height: 14),
            if (p.isScripture && (p.scriptureRef ?? '').isNotEmpty)
              _Passage(
                colors: c,
                reference: p.scriptureRef!,
                translation: p.translation ?? 'KJV',
              )
            else
              SelectableText(
                p.blockText.trim(),
                style: PulpitFonts.inter(
                  fontSize: 19,
                  height: 1.55,
                  fontWeight: FontWeight.w500,
                  color: c.textPrimary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A passage, fetched on the phone (the preacher sends only the reference).
class _Passage extends StatefulWidget {
  const _Passage({
    required this.colors,
    required this.reference,
    required this.translation,
    this.compact = false,
  });

  final PulpitColors colors;
  final String reference;
  final String translation;
  final bool compact;

  @override
  State<_Passage> createState() => _PassageState();
}

class _PassageState extends State<_Passage> {
  late final Future<ScripturePassage?> _passage = scriptureService
      .getPassage(widget.reference, widget.translation)
      .then<ScripturePassage?>((p) => p)
      .catchError((_) => null);

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final compact = widget.compact;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${widget.reference} · ${widget.translation}',
                style: PulpitFonts.inter(
                  fontSize: compact ? 13.5 : 15,
                  fontWeight: FontWeight.w700,
                  color: compact ? c.textPrimary : c.accent,
                ),
              ),
            ),
            if (!compact)
              IconButton(
                tooltip: 'Copy passage',
                visualDensity: VisualDensity.compact,
                onPressed: () async {
                  final p = await _passage;
                  final text = p == null
                      ? widget.reference
                      : '${p.fullText.trim()}\n${widget.reference} '
                            '(${widget.translation})';
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('${widget.reference} copied')),
                    );
                  }
                },
                icon: Icon(
                  PhosphorIconsLight.copy,
                  size: 18,
                  color: c.textSecondary,
                ),
              ),
          ],
        ),
        SizedBox(height: compact ? 4 : 10),
        FutureBuilder<ScripturePassage?>(
          future: _passage,
          builder: (context, snap) {
            final verses = snap.data?.verses ?? const <ScriptureVerse>[];
            if (snap.connectionState != ConnectionState.done) {
              return Text(
                'Opening the passage…',
                style: PulpitFonts.inter(fontSize: 13, color: c.textSecondary),
              );
            }
            if (verses.isEmpty) {
              return Text(
                'Open your Bible to ${widget.reference}.',
                style: PulpitFonts.inter(fontSize: 13, color: c.textSecondary),
              );
            }
            final size = compact ? 14.5 : 20.0;
            return Text.rich(
              TextSpan(
                children: [
                  for (final v in verses) ...[
                    if (verses.length > 1)
                      TextSpan(
                        text: '${v.verseNumber} ',
                        style: PulpitFonts.inter(
                          fontSize: size * 0.6,
                          fontWeight: FontWeight.w700,
                          color: c.accent,
                        ),
                      ),
                    TextSpan(text: '${v.text.trim()} '),
                  ],
                ],
              ),
              maxLines: compact ? 3 : null,
              overflow: compact ? TextOverflow.ellipsis : null,
              style: PulpitFonts.scripture(
                fontSize: size,
                height: 1.6,
                color: compact ? c.textSecondary : c.textPrimary,
              ),
            );
          },
        ),
      ],
    );
  }
}

class _EarlierRow extends StatelessWidget {
  const _EarlierRow({required this.colors, required this.payload});

  final PulpitColors colors;
  final PreachPayload payload;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final p = payload;
    final isPassage = p.isScripture && (p.scriptureRef ?? '').isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              isPassage
                  ? PhosphorIconsLight.bookOpenText
                  : PhosphorIconsLight.quotes,
              size: 18,
              color: c.accent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: isPassage
                ? _Passage(
                    colors: c,
                    reference: p.scriptureRef!,
                    translation: p.translation ?? 'KJV',
                    compact: true,
                  )
                : Text(
                    p.blockText.trim(),
                    style: PulpitFonts.inter(
                      fontSize: 14.5,
                      height: 1.5,
                      color: c.textPrimary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
