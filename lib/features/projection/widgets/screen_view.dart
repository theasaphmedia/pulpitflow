import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../core/theme/app_theme.dart';
import '../screen_frame.dart';

/// Draws a [ScreenFrame] to fill its box, with text as large as will fit.
/// The projector window and the desk's small preview both use it, so the
/// preview is a true picture of the big screen.
class ScreenView extends StatelessWidget {
  const ScreenView({
    super.key,
    required this.frame,
    required this.colors,
    this.preview = false,
  });

  final ScreenFrame frame;
  final PulpitColors colors;

  /// Shows a still in place of a video, so it isn't heard twice.
  final bool preview;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: frame.kind == FrameKind.picture || frame.kind == FrameKind.video
          ? Colors.black
          : colors.background,
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        layoutBuilder: (current, previous) =>
            Stack(fit: StackFit.expand, children: [...previous, ?current]),
        child: KeyedSubtree(key: ValueKey(frame.id), child: _content()),
      ),
    );
  }

  Widget _content() => switch (frame.kind) {
    FrameKind.blank => const SizedBox.expand(),
    FrameKind.words => _Fitted(
      colors: colors,
      heading: frame.heading,
      centered: frame.centered,
      largest: 0.13,
      style: PulpitFonts.display(
        fontWeight: FontWeight.w500,
        height: 1.35,
        color: colors.textPrimary,
      ),
      span: (_) => TextSpan(text: frame.text),
    ),
    FrameKind.scripture => _Fitted(
      colors: colors,
      heading: frame.heading,
      largest: 0.1,
      style: PulpitFonts.scripture(height: 1.45, color: colors.textPrimary),
      span: (size) => TextSpan(
        // Until the verses arrive, the reference alone.
        text: frame.verses.isEmpty ? frame.text : null,
        children: [
          for (final v in frame.verses) ...[
            if (v.verseNumber > 0)
              TextSpan(
                text: '${v.verseNumber} ',
                style: PulpitFonts.inter(
                  fontSize: size * 0.5,
                  fontWeight: FontWeight.w700,
                  color: colors.accent,
                ),
              ),
            TextSpan(text: '${v.text.trim()} '),
          ],
        ],
      ),
    ),
    FrameKind.picture => Image.file(
      File(frame.path),
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const _Missing('This picture can’t be opened'),
    ),
    FrameKind.video =>
      preview
          ? const _Missing('Video', icon: Icons.play_circle_outline_rounded)
          : _Video(frame: frame),
  };
}

class _Missing extends StatelessWidget {
  const _Missing(this.label, {this.icon = Icons.broken_image_outlined});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 40, color: Colors.white70),
        const SizedBox(height: 8),
        Text(
          label,
          style: PulpitFonts.inter(fontSize: 14, color: Colors.white70),
        ),
      ],
    ),
  );
}

/// Text at the largest size that fits the box, so one line fills the wall
/// and a long passage still shows whole.
class _Fitted extends StatelessWidget {
  const _Fitted({
    required this.colors,
    required this.heading,
    required this.style,
    required this.span,
    required this.largest,
    this.centered = false,
  });

  final PulpitColors colors;
  final String heading;
  final TextStyle style;
  final InlineSpan Function(double size) span;

  /// Largest text size, as a share of the screen's height.
  final double largest;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        final pad = EdgeInsets.symmetric(
          horizontal: box.maxWidth * 0.07,
          vertical: h * 0.08,
        );
        final headSize = (h * 0.032).clamp(6.0, 40.0);
        final headRoom = heading.isEmpty ? 0.0 : headSize * 3;
        final width = box.maxWidth - pad.horizontal;
        final height = h - pad.vertical - headRoom;
        if (width <= 0 || height <= 0) return const SizedBox.shrink();

        final align = centered ? TextAlign.center : TextAlign.start;
        TextSpan at(double size) => TextSpan(
          style: style.copyWith(fontSize: size),
          children: [span(size)],
        );
        bool fits(double size) {
          final p = TextPainter(
            text: at(size),
            textAlign: align,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: width);
          final ok = p.height <= height && p.width <= width;
          p.dispose();
          return ok;
        }

        var low = h * 0.02;
        var high = h * largest;
        if (fits(high)) {
          low = high;
        } else {
          for (var i = 0; i < 9; i++) {
            final mid = (low + high) / 2;
            fits(mid) ? low = mid : high = mid;
          }
        }

        return Padding(
          padding: pad,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: centered
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              if (heading.isNotEmpty)
                SizedBox(
                  height: headRoom,
                  child: Text(
                    heading,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textScaler: TextScaler.noScaling,
                    style: PulpitFonts.inter(
                      fontSize: headSize,
                      fontWeight: FontWeight.w700,
                      color: colors.accent,
                    ),
                  ),
                ),
              Flexible(
                child: SizedBox(
                  width: width,
                  child: Text.rich(
                    at(low),
                    textAlign: align,
                    textScaler: TextScaler.noScaling,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Video extends StatefulWidget {
  const _Video({required this.frame});

  final ScreenFrame frame;

  @override
  State<_Video> createState() => _VideoState();
}

class _VideoState extends State<_Video> {
  late final _player = VideoPlayerController.file(File(widget.frame.path));
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await _player.initialize();
      if (!mounted) return;
      setState(() => _ready = true);
      if (widget.frame.playing) await _player.play();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void didUpdateWidget(_Video old) {
    super.didUpdateWidget(old);
    if (!_ready) return;
    if (widget.frame.run != old.frame.run) _player.seekTo(Duration.zero);
    widget.frame.playing ? _player.play() : _player.pause();
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const _Missing('This video can’t be played');
    if (!_ready) return const SizedBox.expand();
    return Center(
      child: AspectRatio(
        aspectRatio: _player.value.aspectRatio,
        child: VideoPlayer(_player),
      ),
    );
  }
}
