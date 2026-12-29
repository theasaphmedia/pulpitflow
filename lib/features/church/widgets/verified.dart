import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';

/// The badge PulpitFlow gives a church it has checked.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(PhosphorIconsFill.sealCheck, size: 17, color: color),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          'Verified church',
          style: PulpitFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    ],
  );
}

/// A calm word of care wherever someone is about to trust a church that
/// hasn't been checked.
class UnverifiedNote extends StatelessWidget {
  const UnverifiedNote({super.key, required this.colors, required this.text});

  final PulpitColors colors;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: colors.accent.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(PhosphorIconsLight.info, size: 20, color: colors.accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: PulpitFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1.45,
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    ),
  );
}
