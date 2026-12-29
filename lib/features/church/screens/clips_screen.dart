import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/share_origin.dart';
import 'package:video_player/video_player.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/clip_service.dart';
import '../../../data/services/safety_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/safety_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../widgets/safety_actions.dart';
import '../widgets/church_ui.dart';
import '../widgets/plan_gate.dart';

/// Short videos from the user's church, one at a time, swiped upward.
/// The lead pastor, preachers and media team can post.
class ClipsScreen extends ConsumerStatefulWidget {
  const ClipsScreen({super.key, this.startId});

  /// Open on this clip, for leaders looking at a report.
  final String? startId;

  @override
  ConsumerState<ClipsScreen> createState() => _ClipsScreenState();
}

class _ClipsScreenState extends ConsumerState<ClipsScreen> {
  final _pages = PageController();
  int _index = 0;
  bool _muted = false;
  bool _turning = false;
  late String? _startId = widget.startId;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// One clip up or down, for the mouse wheel and arrow keys: a wheel only
  /// nudges a paging list, so desktop users would otherwise be stuck.
  void _turn(int delta, int count) {
    final target = (_index + delta).clamp(0, count - 1);
    if (_turning || target == _index || !_pages.hasClients) return;
    _turning = true;
    _pages
        .animateToPage(
          target,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() => _turning = false);
  }

  KeyEventResult _onKey(KeyEvent e, int count) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowDown ||
        e.logicalKey == LogicalKeyboardKey.pageDown) {
      _turn(1, count);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowUp ||
        e.logicalKey == LogicalKeyboardKey.pageUp) {
      _turn(-1, count);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Jumps to the reported clip the first time the list arrives.
  void _openStart(List<ChurchClip> list) {
    if (_startId == null) return;
    final i = list.indexWhere((x) => x.id == _startId);
    _startId = null;
    if (i <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pages.hasClients) _pages.jumpToPage(i);
    });
  }

  void _back() => context.canPop() ? context.pop() : context.go('/');

  void _toFirst() {
    if (!mounted) return;
    setState(() => _index = 0);
    if (_pages.hasClients) _pages.jumpToPage(0);
  }

  Future<void> _post(MyChurch mine) async {
    final posted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PostClipSheet(
        colors: PulpitColors.of(ref.read(themeProvider)),
        church: mine.church,
        posterName: ref.read(profileProvider).value?.fullName,
      ),
    );
    if (posted == true) {
      ref.invalidate(clipsProvider(mine.church.id));
      if (_pages.hasClients) _pages.jumpToPage(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final mine = ref.watch(myChurchProvider).value;
    final posts =
        mine != null && (mine.role.leads || mine.role == ChurchRole.media);
    final planOver = posts && !watchPlan(ref, mine.church.id);
    final canPost = posts && !planOver;
    final clips = mine == null
        ? null
        : ref.watch(clipsProvider(mine.church.id)).whenData((list) {
            final blocked = ref.watch(blockedIdsProvider);
            final shown = [
              for (final clip in list)
                // A leader still sees the clip they came to review.
                if (!blocked.contains(clip.postedBy) ||
                    clip.id == widget.startId)
                  clip,
            ];
            _openStart(shown);
            return shown;
          });

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: mine == null
                  ? _Notice(
                      colors: c,
                      title: 'Short videos from your church',
                      body:
                          'Join your church to watch sermon moments, '
                          'testimonies and notices its team shares.',
                      action: (
                        'Find My Church',
                        () => context.push('/church/find'),
                      ),
                    )
                  : clips!.when(
                      loading: () => const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                      error: (_, _) => _Notice(
                        colors: c,
                        title: 'Clips didn’t load',
                        body: 'Check your connection and try again.',
                        action: (
                          'Try Again',
                          () => ref.invalidate(clipsProvider(mine.church.id)),
                        ),
                      ),
                      data: (list) => list.isEmpty
                          ? _Notice(
                              colors: c,
                              title: canPost
                                  ? 'Post your first clip'
                                  : 'No clips yet',
                              body: planOver
                                  ? 'Your church’s plan has ended. Renew it '
                                        'to post clips.'
                                  : canPost
                                  ? 'Share a sermon moment, a testimony or a '
                                        'notice, up to 3 minutes. Everyone '
                                        'at ${mine.church.name} can watch.'
                                  : 'When ${mine.church.name}’s team posts '
                                        'sermon moments and notices, they '
                                        'appear here.',
                              action: canPost
                                  ? ('Post a Clip', () => _post(mine))
                                  : planOver && mine.role.leads
                                  ? (
                                      'See Your Plan',
                                      () => context.push('/church/plan'),
                                    )
                                  : null,
                            )
                          : Focus(
                              autofocus: true,
                              onKeyEvent: (_, e) => _onKey(e, list.length),
                              child: PageView.builder(
                                controller: _pages,
                                scrollDirection: Axis.vertical,
                                // Mouse and trackpad swipe too, for the web
                                // and Windows versions.
                                scrollBehavior: ScrollConfiguration.of(context)
                                    .copyWith(
                                      dragDevices: PointerDeviceKind.values
                                          .toSet(),
                                    ),
                                itemCount: list.length,
                                onPageChanged: (i) =>
                                    setState(() => _index = i),
                                itemBuilder: (_, i) => Listener(
                                  // Registered inside the list, so it wins
                                  // the wheel over the list's own scrolling.
                                  onPointerSignal: (e) {
                                    if (e is PointerScrollEvent) {
                                      GestureBinding
                                          .instance
                                          .pointerSignalResolver
                                          .register(
                                            e,
                                            (_) => _turn(
                                              e.scrollDelta.dy > 0 ? 1 : -1,
                                              list.length,
                                            ),
                                          );
                                    }
                                  },
                                  child: _ClipPage(
                                    key: ValueKey(list[i].id),
                                    clip: list[i],
                                    churchName: mine.church.name,
                                    // Only the clip on screen and the next one
                                    // hold a player; the rest stay idle.
                                    active: i == _index,
                                    warm: i == _index + 1,
                                    muted: _muted,
                                    canDelete:
                                        list[i].postedBy == clipService.uid ||
                                        mine.role.leads,
                                    mine: list[i].postedBy == clipService.uid,
                                    onDeleted: () {
                                      _toFirst();
                                      ref.invalidate(
                                        clipsProvider(mine.church.id),
                                      );
                                    },
                                    onBlocked: _toFirst,
                                  ),
                                ),
                              ),
                            ),
                    ),
            ),
            // Top bar over the video.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: _back,
                        icon: const Icon(
                          PhosphorIconsLight.caretLeft,
                          color: Colors.white,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          mine == null
                              ? 'CLIPS'
                              : 'CLIPS · ${mine.church.name.toUpperCase()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PulpitType.eyebrow(Colors.white70),
                        ),
                      ),
                      if (clips?.value?.isNotEmpty == true)
                        IconButton(
                          tooltip: _muted ? 'Turn sound on' : 'Mute',
                          onPressed: () => setState(() => _muted = !_muted),
                          icon: Icon(
                            _muted
                                ? PhosphorIconsLight.speakerSlash
                                : PhosphorIconsLight.speakerHigh,
                            color: Colors.white,
                          ),
                        ),
                      if (posts && clips?.value?.isNotEmpty == true)
                        IconButton(
                          tooltip: 'Post a clip',
                          onPressed: planOver
                              ? () => churchSnack(
                                  context,
                                  'Your church’s plan has ended. Renew it to '
                                  'post clips.',
                                )
                              : () => _post(mine),
                          icon: const Icon(
                            PhosphorIconsLight.plusCircle,
                            color: Colors.white,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.colors,
    required this.title,
    required this.body,
    this.action,
  });

  final PulpitColors colors;
  final String title;
  final String body;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PhosphorIconsLight.filmStrip, size: 44, color: colors.accent),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: PulpitFonts.display(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: PulpitFonts.inter(
                fontSize: 14,
                height: 1.5,
                color: Colors.white70,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 22),
              // The feed is always dark, whatever the app theme.
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFF1EBDF),
                  foregroundColor: const Color(0xFF17130C),
                  minimumSize: const Size(220, 52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: PulpitFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: action!.$2,
                child: Text(action!.$1),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One clip filling the screen, with its caption over the bottom.
class _ClipPage extends StatefulWidget {
  const _ClipPage({
    super.key,
    required this.clip,
    required this.churchName,
    required this.active,
    required this.warm,
    required this.muted,
    required this.canDelete,
    required this.mine,
    required this.onDeleted,
    required this.onBlocked,
  });

  final ChurchClip clip;
  final String churchName;
  final bool active;
  final bool warm;
  final bool muted;
  final bool canDelete;
  final bool mine;
  final VoidCallback onDeleted;
  final VoidCallback onBlocked;

  @override
  State<_ClipPage> createState() => _ClipPageState();
}

class _ClipPageState extends State<_ClipPage> {
  VideoPlayerController? _player;
  bool _failed = false;
  bool _pausedByUser = false;

  @override
  void initState() {
    super.initState();
    if (widget.active || widget.warm) _load();
  }

  @override
  void didUpdateWidget(covariant _ClipPage old) {
    super.didUpdateWidget(old);
    if ((widget.active || widget.warm) && _player == null && !_failed) _load();
    if (!widget.active && !widget.warm && _player != null) _unload();
    _sync();
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final url = await clipService.url(widget.clip);
      final p = VideoPlayerController.networkUrl(Uri.parse(url));
      _player = p;
      await p.initialize();
      await p.setLooping(true);
      if (!mounted) return;
      setState(() {});
      _sync();
    } catch (e) {
      debugPrint('Clip ${widget.clip.id} would not load: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _unload() {
    final p = _player;
    _player = null;
    p?.dispose();
    _pausedByUser = false;
  }

  void _sync() {
    final p = _player;
    if (p == null || !p.value.isInitialized) return;
    p.setVolume(widget.muted ? 0 : 1);
    if (widget.active && !_pausedByUser) {
      p.play();
    } else {
      p.pause();
    }
  }

  void _toggle() {
    final p = _player;
    if (p == null || !p.value.isInitialized) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pausedByUser = p.value.isPlaying;
      p.value.isPlaying ? p.pause() : p.play();
    });
  }

  Future<void> _more() async {
    final clip = widget.clip;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1A1712),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(
                PhosphorIconsLight.shareNetwork,
                color: Colors.white,
              ),
              title: const Text(
                'Share Caption',
                style: TextStyle(color: Colors.white),
              ),
              onTap: () => Navigator.pop(ctx, 'share'),
            ),
            if (!widget.mine) ...[
              ListTile(
                leading: const Icon(
                  PhosphorIconsLight.flag,
                  color: Colors.white,
                ),
                title: const Text(
                  'Report Clip',
                  style: TextStyle(color: Colors.white),
                ),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
              ListTile(
                leading: const Icon(
                  PhosphorIconsLight.prohibit,
                  color: Colors.white,
                ),
                title: Text(
                  'Block ${clip.name}',
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () => Navigator.pop(ctx, 'block'),
              ),
            ],
            if (widget.canDelete)
              ListTile(
                leading: const Icon(
                  PhosphorIconsLight.trash,
                  color: Color(0xFFE8664A),
                ),
                title: const Text(
                  'Remove Clip',
                  style: TextStyle(color: Color(0xFFE8664A)),
                ),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'share') {
      final text = [
        if ((clip.caption ?? '').isNotEmpty) clip.caption!,
        if ((clip.scriptureRef ?? '').isNotEmpty) clip.scriptureRef!,
        '— ${widget.churchName}, on PulpitFlow',
      ].join('\n');
      await SharePlus.instance.share(
        ShareParams(sharePositionOrigin: shareOrigin(), text: text),
      );
    } else if (choice == 'report') {
      await reportPost(
        context,
        kind: ReportKind.clip,
        contentId: clip.id,
        churchId: clip.churchId,
        authorName: clip.name,
        excerpt: clip.caption,
      );
    } else if (choice == 'block') {
      final onBlocked = widget.onBlocked;
      if (await blockAuthor(context, userId: clip.postedBy, name: clip.name)) {
        onBlocked();
      }
    } else if (choice == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Remove this clip?'),
          content: const Text(
            'It’s deleted for everyone in the church. This can’t be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep It'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      try {
        await clipService.delete(clip);
        widget.onDeleted();
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('That clip didn’t remove. Try again.'),
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final clip = widget.clip;
    final p = _player;
    final ready = p != null && p.value.isInitialized;
    final ago = _ago(clip.createdAt);

    return Semantics(
      label: 'Clip from ${clip.name}, $ago. ${clip.caption ?? ''}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (ready)
              FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: p.value.size.width,
                  height: p.value.size.height,
                  child: VideoPlayer(p),
                ),
              )
            else
              Center(
                child: _failed
                    ? Text(
                        'This clip wouldn’t play.',
                        style: PulpitFonts.inter(color: Colors.white70),
                      )
                    : const CircularProgressIndicator(color: Colors.white54),
              ),
            if (ready && !p.value.isPlaying && widget.active)
              const Center(
                child: Icon(
                  PhosphorIconsFill.playCircle,
                  size: 72,
                  color: Colors.white70,
                ),
              ),
            // Shade so the caption stays readable over bright video.
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 260,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0xCC000000)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 20,
              right: 64,
              bottom: 28,
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${clip.name} · $ago',
                      style: PulpitFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    if ((clip.caption ?? '').isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        clip.caption!,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: PulpitFonts.inter(
                          fontSize: 15,
                          height: 1.45,
                          color: Colors.white,
                        ),
                      ),
                    ],
                    if ((clip.scriptureRef ?? '').isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              PhosphorIconsLight.bookOpenText,
                              size: 14,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              clip.scriptureRef!,
                              style: PulpitFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Positioned(
              right: 8,
              bottom: 24,
              child: SafeArea(
                top: false,
                child: IconButton(
                  tooltip: 'More',
                  onPressed: _more,
                  icon: const Icon(
                    PhosphorIconsLight.dotsThreeVertical,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
              ),
            ),
            if (ready)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: VideoProgressIndicator(
                  p,
                  allowScrubbing: true,
                  padding: EdgeInsets.zero,
                  colors: const VideoProgressColors(
                    playedColor: Colors.white,
                    bufferedColor: Colors.white24,
                    backgroundColor: Colors.white10,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    if (d.inDays == 1) return 'yesterday';
    if (d.inDays < 7) return '${d.inDays} days ago';
    return '${(d.inDays / 7).floor()} wk ago';
  }
}

/// Pick a video, add a caption, post it to the church.
class _PostClipSheet extends StatefulWidget {
  const _PostClipSheet({
    required this.colors,
    required this.church,
    required this.posterName,
  });

  final PulpitColors colors;
  final Church church;
  final String? posterName;

  @override
  State<_PostClipSheet> createState() => _PostClipSheetState();
}

class _PostClipSheetState extends State<_PostClipSheet> {
  final _caption = TextEditingController();
  final _ref = TextEditingController();
  PlatformFile? _file;
  bool _posting = false;
  String? _error;

  @override
  void dispose() {
    _caption.dispose();
    _ref.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.video,
      withData: true,
    );
    final f = result?.files.single;
    if (f == null) return;
    setState(() {
      _file = f;
      _error = f.size > ClipService.maxBytes
          ? 'That video is over 50 MB. Trim it or export it smaller.'
          : null;
    });
  }

  Future<void> _post() async {
    final f = _file;
    if (f == null || f.bytes == null) {
      setState(() => _error = 'Choose a video first.');
      return;
    }
    setState(() {
      _posting = true;
      _error = null;
    });
    try {
      await clipService.post(
        churchId: widget.church.id,
        bytes: f.bytes!,
        fileName: f.name,
        caption: _caption.text,
        scriptureRef: _ref.text,
        displayName: widget.posterName,
      );
      if (mounted) Navigator.pop(context, true);
    } on ClipError catch (e) {
      if (mounted) {
        setState(() {
          _posting = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _posting = false;
          _error =
              'The clip didn’t post. Check your connection and try '
              'again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final f = _file;
    final mb = f == null ? null : (f.size / (1024 * 1024)).toStringAsFixed(1);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Post a clip',
              style: PulpitFonts.display(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Up to 3 minutes and 50 MB. Everyone at ${widget.church.name} '
              'can watch.',
              style: PulpitFonts.inter(fontSize: 13, color: c.textSecondary),
            ),
            const SizedBox(height: 18),
            Material(
              color: c.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: c.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _posting ? null : _pick,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(
                        f == null
                            ? PhosphorIconsLight.filmStrip
                            : PhosphorIconsFill.checkCircle,
                        size: 26,
                        color: c.accent,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f == null ? 'Choose a Video' : f.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PulpitFonts.inter(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary,
                              ),
                            ),
                            Text(
                              f == null
                                  ? 'From your gallery or files'
                                  : '$mb MB · tap to choose another',
                              style: PulpitType.caption(c),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            churchFieldLabel(c, 'CAPTION'),
            churchTextField(
              c,
              _caption,
              'A line from the message',
              capitalization: TextCapitalization.sentences,
              maxLines: 3,
              maxLength: 300,
            ),
            const SizedBox(height: 16),
            churchFieldLabel(c, 'SCRIPTURE (OPTIONAL)'),
            churchTextField(
              c,
              _ref,
              'John 3:16',
              capitalization: TextCapitalization.words,
              maxLength: 60,
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: PulpitFonts.inter(fontSize: 13, color: c.error),
                ),
              ),
            ],
            const SizedBox(height: 20),
            churchPrimaryButton(
              c,
              _posting ? 'Posting…' : 'Post Clip',
              _post,
              busy: _posting,
            ),
            if (_posting) ...[
              const SizedBox(height: 10),
              Text(
                'Uploading and checking the video. Keep this open.',
                textAlign: TextAlign.center,
                style: PulpitFonts.inter(
                  fontSize: 12.5,
                  color: c.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
