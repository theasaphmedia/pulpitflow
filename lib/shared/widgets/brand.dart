import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// PulpitFlow brand pieces ("The living flame", Dec 2026):
/// the flame mark, Living Light artwork, and the Days with God counter.

/// Three tongues of fire: the Word, the Spirit, the preacher.
/// Drawn in a 100 x 104 box and scaled to [size] (its height).
class FlameMark extends StatelessWidget {
  const FlameMark({
    super.key,
    this.size = 24,
    this.palette = PulpitPalette.glory,
    this.outline,
    this.solid,
  });

  final double size;
  final PulpitPalette palette;

  /// Draw a single stroked outline in this colour (for inactive tab icons).
  final Color? outline;

  /// Draw the outer tongue in this colour with a light core (small sizes).
  final Color? solid;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size * 100 / 104,
      height: size,
      child: CustomPaint(
        painter: _FlamePainter(
          tones: FlameTones.of(palette),
          outline: outline,
          solid: solid,
        ),
      ),
    );
  }
}

class FlameTones {
  const FlameTones(this.outer, this.middle, this.core);
  final Color outer;
  final Color middle;
  final Color core;

  static FlameTones of(PulpitPalette p) => switch (p) {
    PulpitPalette.glory => const FlameTones(
      Color(0xFFC59A45),
      Color(0xFFE3C47F),
      Color(0xFFFFF3D1),
    ),
    PulpitPalette.heavenly => const FlameTones(
      Color(0xFF5C7FB8),
      Color(0xFFA9C3E8),
      Color(0xFFF2F7FD),
    ),
  };
}

Path _tongue(double s, List<double> p) {
  // p: top y, side x (right), side y, bottom y, inner half-width at base
  final top = p[0], rx = p[1], midY = p[2], bottom = p[3];
  final lx = 100 - rx;
  return Path()
    ..moveTo(50 * s, top * s)
    ..cubicTo(
      (50 + (rx - 50) * 0.33) * s,
      (top + (midY - top) * 0.5) * s,
      rx * s,
      (midY - 24) * s,
      rx * s,
      midY * s,
    )
    ..cubicTo(
      rx * s,
      (midY + 20) * s,
      (50 + (rx - 50) * 0.55) * s,
      bottom * s,
      50 * s,
      bottom * s,
    )
    ..cubicTo(
      (50 - (50 - lx) * 0.55) * s,
      bottom * s,
      lx * s,
      (midY + 20) * s,
      lx * s,
      midY * s,
    )
    ..cubicTo(
      lx * s,
      (midY - 24) * s,
      (50 - (50 - lx) * 0.33) * s,
      (top + (midY - top) * 0.5) * s,
      50 * s,
      top * s,
    )
    ..close();
}

class _FlamePainter extends CustomPainter {
  _FlamePainter({required this.tones, this.outline, this.solid});
  final FlameTones tones;
  final Color? outline;
  final Color? solid;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / 104;
    final outer = _tongue(s, const [4, 86, 68, 100]);
    final middle = _tongue(s, const [26, 72, 72, 98]);
    final core = _tongue(s, const [46, 60, 79, 96]);

    if (outline != null) {
      canvas.drawPath(
        outer,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, 8 * s)
          ..strokeJoin = StrokeJoin.round
          ..color = outline!,
      );
      return;
    }
    if (solid != null) {
      canvas.drawPath(outer, Paint()..color = solid!);
      canvas.drawPath(core, Paint()..color = tones.core);
      return;
    }
    canvas.drawPath(
      outer,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tones.middle, tones.outer],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(middle, Paint()..color = tones.middle);
    canvas.drawPath(core, Paint()..color = tones.core);
  }

  @override
  bool shouldRepaint(_FlamePainter old) =>
      old.tones != tones || old.outline != outline || old.solid != solid;
}

/// Living Light: dawn light on night, drawn in code. Goes behind Scripture
/// (verse cards, plan covers), never behind settings or forms. Always dark,
/// in both light and dark themes, so text on it is always light.
class LivingLight extends StatelessWidget {
  const LivingLight({
    super.key,
    required this.child,
    this.palette = PulpitPalette.glory,
    this.radius = 26,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final PulpitPalette palette;
  final double radius;
  final EdgeInsetsGeometry padding;

  static const Color ink = Color(0xFFF7F1E6);
  static const Color inkSoft = Color(0xFFCFC6B5);

  /// A deep, near-black base with one soft pool of light from the top.
  /// No lines, no second glow: calm, like early light in a dark room.
  static ({Color glow, Color top, Color bottom}) tones(PulpitPalette p) =>
      switch (p) {
        PulpitPalette.glory => (
          glow: const Color(0xFFE9C987),
          top: const Color(0xFF1F1A12),
          bottom: const Color(0xFF0F0E0C),
        ),
        PulpitPalette.heavenly => (
          glow: const Color(0xFFA9C6F0),
          top: const Color(0xFF111B2E),
          bottom: const Color(0xFF080D17),
        ),
      };

  @override
  Widget build(BuildContext context) {
    final t = tones(palette);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: t.glow.withValues(alpha: 0.10)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [t.top, t.bottom],
        ),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.35, -1.25),
              radius: 1.25,
              colors: [
                t.glow.withValues(alpha: 0.22),
                t.glow.withValues(alpha: 0.07),
                t.glow.withValues(alpha: 0),
              ],
              stops: const [0, 0.45, 1],
            ),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// The solid colour block that holds dark tiles (your day with God, giving).
/// Matte old gold in Glory, soft steel blue in Heavenly: the same job as a
/// terracotta block in an editorial layout, but inside our own colour family.
class BlockTones {
  const BlockTones._({
    required this.block,
    required this.onBlock,
    required this.tile,
    required this.tileNow,
    required this.tileText,
    required this.tileSoft,
    required this.ring,
  });

  /// The block itself, and text set directly on it.
  final Color block;
  final Color onBlock;

  /// Dark tiles inside the block; [tileNow] marks the current one.
  final Color tile;
  final Color tileNow;
  final Color tileText;
  final Color tileSoft;

  /// Thin outline on the current tile.
  final Color ring;

  static BlockTones of(PulpitPalette p) => switch (p) {
    PulpitPalette.glory => const BlockTones._(
      block: Color(0xFFB08A52),
      onBlock: Color(0xFF17130C),
      tile: Color(0xFF17130C),
      tileNow: Color(0xFF2A2014),
      tileText: Color(0xFFF3EEE4),
      tileSoft: Color(0xFFB7A88C),
      ring: Color(0xFFE3C47F),
    ),
    PulpitPalette.heavenly => const BlockTones._(
      block: Color(0xFF7D98C2),
      onBlock: Color(0xFF0C1424),
      tile: Color(0xFF0C1424),
      tileNow: Color(0xFF16233A),
      tileText: Color(0xFFF1F5FB),
      tileSoft: Color(0xFFA3B4CF),
      ring: Color(0xFFB7CDEC),
    ),
  };
}

/// "Days with God": the flame and a count. Replaces the lightning-bolt
/// streak idea: missing a day dims the flame, it never resets to zero.
class DaysWithGodBadge extends StatelessWidget {
  const DaysWithGodBadge({
    super.key,
    required this.days,
    required this.colors,
    required this.palette,
    this.activeToday = true,
    this.onTap,
  });

  final int days;
  final PulpitColors colors;
  final PulpitPalette palette;
  final bool activeToday;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: '$days days with God',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  opacity: activeToday ? 1 : 0.45,
                  child: FlameMark(size: 20, palette: palette),
                ),
                const SizedBox(width: 5),
                Text(
                  '$days',
                  style: PulpitFonts.display(
                    fontSize: 17,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
