import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// A labelled button on the media desk.
class DeskButton extends StatelessWidget {
  const DeskButton({
    super.key,
    required this.colors,
    required this.icon,
    required this.label,
    required this.onTap,
    this.strong = false,
    this.dot,
    this.tooltip,
  });

  final PulpitColors colors;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool strong;
  final Color? dot;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final ink = strong
        ? (c.isDark ? const Color(0xFF17130C) : c.background)
        : c.textPrimary;
    final button = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        disabledForegroundColor: c.textSecondary.withValues(alpha: 0.5),
        backgroundColor: strong && onTap != null
            ? (c.isDark ? const Color(0xFFF1EBDF) : c.textPrimary)
            : null,
        side: BorderSide(color: c.border),
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: PulpitFonts.inter(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      onPressed: onTap,
      icon: dot == null
          ? Icon(icon, size: 18)
          : Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
            ),
      label: Text(label),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// Something that can be put on screen with one click.
class DeskRow extends StatelessWidget {
  const DeskRow({
    super.key,
    required this.colors,
    required this.title,
    required this.onTap,
    this.body,
    this.leading,
    this.trailing,
    this.selected = false,
  });

  final PulpitColors colors;
  final String title;
  final String? body;
  final Widget? leading;
  final Widget? trailing;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? c.accent.withValues(alpha: 0.12) : c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? c.accent : c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 10, trailing == null ? 14 : 2, 10),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PulpitFonts.inter(
                          fontSize: 14.5,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      if (body != null)
                        Text(
                          body!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: PulpitType.caption(c),
                        ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
