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
import '../../../data/services/preach_session_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../church/widgets/church_ui.dart';
import '../media_desk.dart';
import '../screen_window.dart';
import '../widgets/media_desk_view.dart';
import '../widgets/screen_view.dart';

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
  late final MediaDesk _desk = MediaDesk()..addListener(_output);
  late final ScreenWindow _window = ScreenWindow();
  PreachPayload? get _payload => _desk.pastor;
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

  /// Sends what should be showing to the projector window.
  void _output() {
    _window.send(_desk.frame.copyWith(theme: ref.read(themeProvider)));
    if (mounted) setState(() {});
  }

  /// Why the desk's controls aren't open to this person, or null when they
  /// are. Following the pastor by code is free for everyone. While we can't
  /// tell, the desk stays open: a service never waits on a connection.
  String? _deskClosed({bool watch = false}) {
    final church = watch
        ? ref.watch(myChurchProvider)
        : ref.read(myChurchProvider);
    if (church.isLoading || church.hasError) return null;
    final mine = church.value;
    if (mine == null) {
      return 'Songs, notices and scripture listening are for a church’s team. '
          'Sign in and join your church to use them.';
    }
    final plan = churchPlanProvider(mine.church.id);
    if ((watch ? ref.watch(plan) : ref.read(plan)).value?.active ?? true) {
      return null;
    }
    return 'Your church’s plan has ended, so songs, notices and scripture '
        'listening are off. You can still show the pastor’s sermon here.';
  }

  /// Wide windows open on the controls. A phone or tablet opens on the big
  /// screen, one tap from the controls.
  _Phase get _openPhase =>
      MediaQuery.sizeOf(context).width >= kWideLayout &&
          _deskClosed() == null
      ? _Phase.desk
      : _Phase.display;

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
    _window.dispose();
    _desk.dispose();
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
          _lastSeq = payload.seq;
          _connected = true;
          if (_phase == _Phase.enterCode) _phase = _openPhase;
        });
        _desk.followed(payload);
      }
    }, onStatusChange: _handleStatusChange);

    _joinedCode = code;

    // Give Supabase 4 seconds to receive first broadcast; if nothing arrives,
    // still switch to display mode (the preacher may not have scrolled yet).
    await Future.delayed(const Duration(seconds: 4));
    if (mounted && _phase == _Phase.enterCode) {
      setState(() {
        _phase = _openPhase;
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
    if (_manualDisconnect || _phase == _Phase.enterCode) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && !_manualDisconnect && _phase != _Phase.enterCode) {
        _join();
      }
    });
  }

  Future<void> _disconnect() async {
    HapticFeedback.mediumImpact();
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    await _leaveChannel();
    if (!mounted) return;
    setState(() {
      _connected = false;
      _joinedCode = '';
      _codeCtrl.clear();
      if (_phase == _Phase.display) _phase = _Phase.enterCode;
    });
    _desk.pastorLeft();
  }

  Future<void> _askDisconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disconnect from the pastor?'),
        content: const Text(
          'The screen stops following their sermon. Anything you put up '
          'yourself stays.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (ok == true) await _disconnect();
  }

  /// Connects from the desk, for services that open it before the sermon.
  Future<void> _askCode() async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const _CodeDialog(),
    );
    if (code == null || !mounted) return;
    _codeCtrl.text = code;
    await _join();
  }

  Future<void> _leaveDesk() async {
    if (_window.isOpen) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Leave the media desk?'),
          content: const Text('The projector screen closes too.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Stay'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Leave'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    context.canPop() ? context.pop() : context.go('/');
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final pulpitTheme = ref.watch(themeProvider);
    final colors = PulpitColors.of(pulpitTheme);
    ref.listen(themeProvider, (_, _) => _output());

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    return Scaffold(
      backgroundColor: colors.background,
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        child: switch (_phase) {
          _Phase.enterCode => PageColumn(
            maxWidth: 520,
            child: _buildCodeEntry(colors),
          ),
          _Phase.display => _buildDisplay(colors),
          _Phase.desk => MediaDeskView(
            key: const ValueKey('desk'),
            desk: _desk,
            window: _window,
            colors: colors,
            code: _joinedCode,
            connected: _connected,
            connecting: _connecting,
            onConnect: _askCode,
            onDisconnect: _askDisconnect,
            onFill: () => setState(() {
              _phase = _Phase.display;
              _showBar = false;
            }),
            onBack: _leaveDesk,
          ),
        },
      ),
    );
  }

  // ── Code entry ─────────────────────────────────────────────────────────────

  Widget _buildCodeEntry(PulpitColors colors) {
    final closed = _deskClosed(watch: true);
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
                '${FullScreen.supported ? ' You get the controls here, and the projector gets its own clean screen.' : ''}',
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

            const SizedBox(height: 10),
            if (closed == null)
              churchSecondaryButton(
                colors,
                'Open the Desk Without a Code',
                () => setState(() => _phase = _Phase.desk),
              ),
            const SizedBox(height: 10),
            Text(
              closed ??
                  'For songs and notices before the sermon. You can connect to '
                      'the pastor from there.',
              textAlign: TextAlign.center,
              style: PulpitType.caption(colors),
            ),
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
            ScreenView(frame: _desk.frame, colors: colors),

            // Waiting overlay when no payload yet
            if (_payload == null && _desk.following && !_desk.blank)
              IgnorePointer(child: _buildWaiting(colors)),

            // Minimal top bar (session info + disconnect)
            AnimatedPositioned(
              duration: const Duration(milliseconds: 260),
              top: _showBar ? 0 : -(80 + MediaQuery.of(context).padding.top),
              left: 0,
              right: 0,
              child: _buildTopBar(colors),
            ),

            // Reconnecting banner — the channel dropped after we'd already
            // shown a payload, so _buildWaiting (above) won't fire. Without
            // this, a dropped socket looks identical to the preacher simply
            // not scrolling: stale content, no indication anything is wrong.
            if (_joinedCode.isNotEmpty && _payload != null && !_connected)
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
              if (_joinedCode.isNotEmpty)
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
                          color: _connected
                              ? Colors.green
                              : colors.textSecondary,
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
              const SizedBox(width: 10),
              if (_deskClosed(watch: true) == null)
                TextButton.icon(
                  onPressed: () => setState(() => _phase = _Phase.desk),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Controls'),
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
              if (_joinedCode.isNotEmpty)
                GestureDetector(
                  onTap: _disconnect,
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
                  _joinedCode.isEmpty
                      ? 'Tap for controls'
                      : 'Connected to session $_joinedCode',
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
}

enum _Phase { enterCode, desk, display }

class _CodeDialog extends StatefulWidget {
  const _CodeDialog();

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _done() {
    final code = _code.text.trim().toUpperCase();
    if (code.length != 6) {
      setState(() => _error = 'The code has 6 characters.');
      return;
    }
    Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Connect to the pastor'),
    content: TextField(
      controller: _code,
      autofocus: true,
      autocorrect: false,
      maxLength: 6,
      textCapitalization: TextCapitalization.characters,
      decoration: InputDecoration(
        labelText: 'Code on the pastor’s phone',
        counterText: '',
        errorText: _error,
      ),
      onChanged: (_) => setState(() => _error = null),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: _done, child: const Text('Connect')),
    ],
  );
}
