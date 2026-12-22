import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/full_screen.dart';
import '../../../shared/widgets/wide_layout.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/scripture_model.dart';
import '../../../data/services/bible_api_service.dart';
import '../../../data/services/preach_session_service.dart';
import '../../../shared/state/theme_provider.dart';

class ProjectionistScreen extends ConsumerStatefulWidget {
  const ProjectionistScreen({super.key, this.initialCode});

  /// Pre-fills and auto-connects when arriving via a shared link (e.g.
  /// `/projection?code=7N2RYT` from the preacher's "Share" button) instead
  /// of requiring the code to be typed by hand.
  final String? initialCode;

  @override
  ConsumerState<ProjectionistScreen> createState() =>
      _ProjectionistScreenState();
}

class _ProjectionistScreenState extends ConsumerState<ProjectionistScreen> {
  // ── State machine ─────────────────────────────────────────────────────────
  _Phase _phase = _Phase.enterCode;

  final TextEditingController _codeCtrl = TextEditingController();
  String? _codeError;
  bool _connecting = false;

  RealtimeChannel? _channel;
  PreachPayload? _payload;
  bool _connected = false;
  String _joinedCode = '';
  int _lastSeq = -1;

  // ── Reconnection ──────────────────────────────────────────────────────────
  // subscribe() previously had no status callback at all, so a socket that
  // silently dropped (screen lock, backgrounding, wifi handoff) was
  // invisible: _connected latched true on the first payload and never got
  // re-evaluated, leaving the screen frozen on stale content behind a green
  // "connected" dot. _manualDisconnect distinguishes that failure from the
  // user deliberately tapping Disconnect, so we only auto-retry the former.
  bool _manualDisconnect = false;
  Timer? _reconnectTimer;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    final code = widget.initialCode?.trim();
    if (code != null && code.length == 6) {
      _codeCtrl.text = code.toUpperCase();
      // Auto-connect on the frame after first build rather than inline here
      // — _join() touches Supabase + setState, both of which want a fully
      // mounted widget tree first.
      WidgetsBinding.instance.addPostFrameCallback((_) => _join());
    }
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _reconnectTimer?.cancel();
    _leaveChannel();
    super.dispose();
  }

  Future<void> _leaveChannel() async {
    if (_channel != null) {
      await Supabase.instance.client.removeChannel(_channel!);
      _channel = null;
    }
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> _join() async {
    final code = _codeCtrl.text.trim().toUpperCase();
    if (code.length != 6) {
      setState(
        () => _codeError =
            'Enter the 6-character code from the preacher\'s device',
      );
      return;
    }
    _reconnectTimer?.cancel();
    _manualDisconnect = false;
    setState(() {
      _codeError = null;
      _connecting = true;
    });

    await _leaveChannel();
    _lastSeq = -1;
    _channel = preachSessionService.joinSession(code, (payload) {
      // Broadcast delivery order isn't guaranteed (HTTP vs WebSocket
      // transport can race). Drop anything that isn't newer than what
      // we've already shown so a late, stale message can't undo progress.
      if (payload.seq != 0 && payload.seq <= _lastSeq) return;
      if (mounted) {
        setState(() {
          _payload = payload;
          _lastSeq = payload.seq;
          _connected = true;
          if (_phase != _Phase.display) _phase = _Phase.display;
        });
      }
    }, onStatusChange: _handleStatusChange);

    _joinedCode = code;

    // Give Supabase 4 seconds to receive first broadcast; if nothing arrives,
    // still switch to display mode (the preacher may not have scrolled yet).
    await Future.delayed(const Duration(seconds: 4));
    if (mounted && _phase != _Phase.display) {
      setState(() {
        _phase = _Phase.display;
        _connecting = false;
      });
    } else if (mounted) {
      setState(() => _connecting = false);
    }
  }

  /// Reacts to the underlying Realtime channel's status. `subscribed` means
  /// the socket is live; `closed` / `channelError` / `timedOut` mean it
  /// dropped. Once we've already shown a payload, a drop no longer routes
  /// through _buildWaiting() (that only shows before the first payload), so
  /// without this the screen would just sit frozen on stale content — this
  /// is what makes that state visible and self-healing instead.
  void _handleStatusChange(RealtimeSubscribeStatus status, Object? error) {
    if (!mounted) return;
    if (status == RealtimeSubscribeStatus.subscribed) {
      _reconnectTimer?.cancel();
      if (!_connected) setState(() => _connected = true);
      return;
    }
    // closed / channelError / timedOut
    setState(() => _connected = false);
    if (_manualDisconnect || _phase != _Phase.display) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && !_manualDisconnect && _phase == _Phase.display) {
        _join();
      }
    });
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final pulpitTheme = ref.watch(themeProvider);
    final colors = PulpitColors.of(pulpitTheme);

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    return Scaffold(
      backgroundColor: colors.background,
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        child: _phase == _Phase.enterCode
            ? PageColumn(maxWidth: 520, child: _buildCodeEntry(colors))
            : _buildDisplay(colors),
      ),
    );
  }

  // ── Code entry ─────────────────────────────────────────────────────────────

  Widget _buildCodeEntry(PulpitColors colors) {
    final mq = MediaQuery.of(context);
    return Container(
      key: const ValueKey('code_entry'),
      color: colors.background,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          mq.padding.top + 4,
          20,
          mq.viewInsets.bottom + 40,
        ),
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Transform.translate(
                offset: const Offset(-12, 0),
                child: IconButton(
                  tooltip: 'Back',
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    context.pop();
                  },
                  icon: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 18,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'PROJECTION · FOR THE MEDIA DESK',
                style: PulpitType.eyebrow(colors.textSecondary),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Put the sermon\non the '),
                    TextSpan(
                      text: 'big screen',
                      style: PulpitType.accentItalic(colors, size: 34),
                    ),
                  ],
                ),
                style: PulpitType.headline(colors, size: 34),
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'On the preacher’s phone, open Preach and tap Project to Screen. '
                'Type the six-letter code it shows.'
                '${FullScreen.supported ? ' Press F11 to fill the screen and Esc to come back.' : ''}',
                style: PulpitType.label(colors),
              ),
            ),
            const SizedBox(height: 28),

            // Code field
            TextField(
              controller: _codeCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              textAlign: TextAlign.center,
              maxLength: 6,
              style: PulpitFonts.inter(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: colors.textPrimary,
                letterSpacing: 6,
              ),
              decoration: InputDecoration(
                counterText: '',
                hintText: 'ABCD12',
                hintStyle: PulpitFonts.inter(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: colors.textSecondary.withValues(alpha: 0.3),
                  letterSpacing: 6,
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
                  borderSide: BorderSide(color: colors.accent, width: 1.4),
                ),
                errorText: _codeError,
                errorStyle: PulpitFonts.inter(
                  fontSize: 12,
                  color: colors.error,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 20,
                ),
              ),
              onChanged: (_) => setState(() => _codeError = null),
              onSubmitted: (_) => _join(),
            ).animate().fadeIn(duration: 400.ms, delay: 200.ms),

            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _connecting
                    ? null
                    : () {
                        HapticFeedback.mediumImpact();
                        _join();
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.isDark
                      ? const Color(0xFFF1EBDF)
                      : colors.textPrimary,
                  foregroundColor: colors.isDark
                      ? const Color(0xFF17130C)
                      : colors.background,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: _connecting
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: colors.isDark
                              ? const Color(0xFF17130C)
                              : colors.background,
                        ),
                      )
                    : Text(
                        'Connect',
                        style: PulpitFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ).animate().fadeIn(duration: 400.ms, delay: 250.ms),

            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  // ── Live display ───────────────────────────────────────────────────────────

  Widget _buildDisplay(PulpitColors colors) {
    return GestureDetector(
      key: const ValueKey('display'),
      // Tap anywhere to toggle the minimal top bar
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _showBar = !_showBar);
      },
      child: Container(
        color: colors.background,
        child: Stack(
          children: [
            // Main content
            _buildContent(colors),

            // Minimal top bar (session info + disconnect)
            AnimatedPositioned(
              duration: const Duration(milliseconds: 260),
              top: _showBar ? 0 : -(80 + MediaQuery.of(context).padding.top),
              left: 0,
              right: 0,
              child: _buildTopBar(colors),
            ),

            // Waiting overlay when no payload yet
            if (_payload == null) _buildWaiting(colors),

            // Reconnecting banner — the channel dropped after we'd already
            // shown a payload, so _buildWaiting (above) won't fire. Without
            // this, a dropped socket looks identical to the preacher simply
            // not scrolling: stale content, no indication anything is wrong.
            if (_payload != null && !_connected)
              Positioned(
                top: MediaQuery.of(context).padding.top + 12,
                left: 0,
                right: 0,
                child: Center(child: _buildReconnectingPill(colors)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildReconnectingPill(PulpitColors colors) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: colors.surface.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.error.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.error,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Reconnecting…',
                style: PulpitFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.error,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _showBar = true;

  Widget _buildTopBar(PulpitColors colors) {
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: EdgeInsets.fromLTRB(
            20,
            MediaQuery.of(context).padding.top + 10,
            20,
            10,
          ),
          decoration: BoxDecoration(
            color: colors.surface.withValues(alpha: 0.75),
            border: Border(
              bottom: BorderSide(
                color: colors.border.withValues(alpha: 0.3),
                width: 0.5,
              ),
            ),
          ),
          child: Row(
            children: [
              // Session code chip
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: colors.accent.withValues(alpha: 0.4),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _connected ? Colors.green : colors.textSecondary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _joinedCode,
                      style: PulpitFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: colors.accent,
                        letterSpacing: 2,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              // Block progress
              if (_payload != null)
                Text(
                  '${_payload!.blockIndex + 1} / ${_payload!.totalBlocks}',
                  style: PulpitFonts.inter(
                    fontSize: 12,
                    color: colors.textSecondary,
                  ),
                ),
              const SizedBox(width: 14),
              // Disconnect
              GestureDetector(
                onTap: () async {
                  HapticFeedback.mediumImpact();
                  _manualDisconnect = true;
                  _reconnectTimer?.cancel();
                  await _leaveChannel();
                  if (mounted) {
                    setState(() {
                      _phase = _Phase.enterCode;
                      _payload = null;
                      _connected = false;
                      _codeCtrl.clear();
                    });
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colors.border),
                  ),
                  child: Text(
                    'Disconnect',
                    style: PulpitFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWaiting(PulpitColors colors) {
    return Container(
          color: colors.background,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(color: colors.accent),
                const SizedBox(height: 24),
                Text(
                  'Waiting for the preacher…',
                  style: PulpitFonts.display(
                    fontSize: 24,
                    fontWeight: FontWeight.w300,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Connected to session $_joinedCode',
                  style: PulpitFonts.inter(
                    fontSize: 13,
                    color: colors.textSecondary.withValues(alpha: 0.6),
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
          ),
        )
        .animate(onPlay: (c) => c.repeat())
        .shimmer(
          duration: 2200.ms,
          color: colors.accent.withValues(alpha: 0.04),
        );
  }

  Widget _buildContent(PulpitColors colors) {
    final p = _payload;
    if (p == null) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        40,
        MediaQuery.of(context).padding.top + 80,
        40,
        MediaQuery.of(context).padding.bottom + 40,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Sermon title + series (small, top)
          if (p.sermonTitle.isNotEmpty) ...[
            Row(
              children: [
                if (p.seriesName != null && p.seriesName!.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: colors.accent.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      p.seriesName!,
                      style: PulpitFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colors.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    p.sermonTitle,
                    style: PulpitFonts.inter(
                      fontSize: 12,
                      color: colors.textSecondary,
                      letterSpacing: 0.5,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 32),
          ],

          // Main content block. Wrapped in Expanded + a scroll view instead
          // of relying on a trailing Spacer to fill the remaining space —
          // a long text block at a large projection font size had no bound
          // and no way to scroll, so it would blow past the screen height
          // and throw a RenderFlex overflow (visible as the black/yellow
          // "overflowed" stripes) live on the projection screen mid-sermon.
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.06),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: p.isScripture
                      ? _buildScriptureBlock(p, colors)
                      : _buildTextBlock(p, colors),
                ),
              ),
            ),
          ),

          // Block progress dots at bottom
          const SizedBox(height: 24),
          _buildProgressDots(p, colors),
        ],
      ),
    );
  }

  Widget _buildTextBlock(PreachPayload p, PulpitColors colors) {
    return Container(
      key: ValueKey('block_${p.blockIndex}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Accent rule
          Container(
            width: 48,
            height: 3,
            decoration: BoxDecoration(
              color: colors.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            p.blockText,
            style: PulpitFonts.display(
              fontSize: p.fontSize,
              fontWeight: FontWeight.w400,
              color: colors.textPrimary,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScriptureBlock(PreachPayload p, PulpitColors colors) {
    return _ProjectedScripture(
      key: ValueKey('block_${p.blockIndex}_${p.scriptureRef}'),
      reference: p.scriptureRef ?? '',
      translation: p.translation ?? 'KJV',
      fontSize: p.fontSize,
      colors: colors,
    );
  }

  Widget _buildProgressDots(PreachPayload p, PulpitColors colors) {
    final total = p.totalBlocks.clamp(1, 40);
    final current = p.blockIndex.clamp(0, total - 1);
    // Show at most 20 dots; collapse if longer
    final showDots = total <= 20;

    if (showDots) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(total, (i) {
          final isActive = i == current;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: isActive ? 18 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: isActive
                  ? colors.accent
                  : colors.border.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(3),
            ),
          );
        }),
      );
    }

    // Progress bar for long sermons
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: total > 1 ? current / (total - 1) : 1.0,
            minHeight: 4,
            backgroundColor: colors.border.withValues(alpha: 0.3),
            valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Block ${current + 1} of $total',
          style: PulpitFonts.inter(fontSize: 11, color: colors.textSecondary),
        ),
      ],
    );
  }
}

enum _Phase { enterCode, display }

/// A scripture block on the big screen: the reference, then the verses
/// themselves, fetched here because the preacher sends only the reference.
class _ProjectedScripture extends StatefulWidget {
  const _ProjectedScripture({
    super.key,
    required this.reference,
    required this.translation,
    required this.fontSize,
    required this.colors,
  });

  final String reference;
  final String translation;
  final double fontSize;
  final PulpitColors colors;

  @override
  State<_ProjectedScripture> createState() => _ProjectedScriptureState();
}

class _ProjectedScriptureState extends State<_ProjectedScripture> {
  late final Future<ScripturePassage?> _passage = scriptureService
      .getPassage(widget.reference, widget.translation)
      .then<ScripturePassage?>((p) => p)
      .catchError((_) => null);

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final size = widget.fontSize.clamp(20.0, 64.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.reference.toUpperCase()} · ${widget.translation}',
          style: PulpitType.eyebrow(c.accent).copyWith(fontSize: 14),
        ),
        const SizedBox(height: 18),
        FutureBuilder<ScripturePassage?>(
          future: _passage,
          builder: (context, snap) {
            final verses = snap.data?.verses ?? const <ScriptureVerse>[];
            if (verses.isEmpty) {
              // Still loading, or offline: the reference alone, large.
              return Text(
                widget.reference,
                style: PulpitFonts.scripture(
                  fontSize: size * 1.2,
                  color: c.textPrimary,
                ),
              );
            }
            return Text.rich(
              TextSpan(
                children: [
                  for (final v in verses) ...[
                    if (verses.length > 1)
                      TextSpan(
                        text: '${v.verseNumber} ',
                        style: PulpitFonts.inter(
                          fontSize: size * 0.5,
                          fontWeight: FontWeight.w700,
                          color: c.accent,
                        ),
                      ),
                    TextSpan(text: '${v.text.trim()} '),
                  ],
                ],
              ),
              style: PulpitFonts.scripture(
                fontSize: size,
                height: 1.5,
                color: c.textPrimary,
              ),
            );
          },
        ),
      ],
    );
  }
}
