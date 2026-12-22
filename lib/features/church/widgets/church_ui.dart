import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// The cream primary and outlined secondary buttons used across the app.
Widget churchPrimaryButton(
  PulpitColors c,
  String label,
  VoidCallback? onTap, {
  bool busy = false,
}) {
  final cream = c.isDark ? const Color(0xFFF1EBDF) : c.textPrimary;
  final ink = c.isDark ? const Color(0xFF17130C) : c.background;
  return FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: cream,
      foregroundColor: ink,
      disabledBackgroundColor: cream.withValues(alpha: 0.6),
      minimumSize: const Size.fromHeight(52),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: PulpitFonts.inter(fontSize: 15, fontWeight: FontWeight.w700),
    ),
    onPressed: busy ? null : onTap,
    child: busy
        ? SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: ink),
          )
        : Text(label),
  );
}

Widget churchSecondaryButton(PulpitColors c, String label, VoidCallback onTap) {
  return OutlinedButton(
    style: OutlinedButton.styleFrom(
      foregroundColor: c.textPrimary,
      minimumSize: const Size.fromHeight(52),
      side: BorderSide(color: c.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: PulpitFonts.inter(fontSize: 15, fontWeight: FontWeight.w600),
    ),
    onPressed: onTap,
    child: Text(label),
  );
}

/// Round initial for a person in a list.
class PersonInitial extends StatelessWidget {
  const PersonInitial({super.key, required this.colors, required this.name});

  final PulpitColors colors;
  final String name;

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.accent.withValues(alpha: 0.14),
      ),
      child: Text(
        letter,
        style: PulpitFonts.display(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: colors.accent,
        ),
      ),
    );
  }
}

/// Small upper-case label above a form field.
Widget churchFieldLabel(PulpitColors c, String text) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Text(text, style: PulpitType.eyebrow(c.textSecondary)),
);

/// The filled, rounded text field used in church forms.
Widget churchTextField(
  PulpitColors c,
  TextEditingController ctrl,
  String hint, {
  String? error,
  ValueChanged<String>? onChanged,
  int maxLines = 1,
  int? maxLength,
  TextInputType? keyboardType,
  TextCapitalization capitalization = TextCapitalization.none,
  bool autocorrect = true,
  List<String>? autofillHints,
}) {
  return TextField(
    controller: ctrl,
    maxLines: maxLines,
    minLines: 1,
    maxLength: maxLength,
    keyboardType: keyboardType,
    textCapitalization: capitalization,
    autocorrect: autocorrect,
    enableSuggestions: autocorrect,
    autofillHints: autofillHints,
    onChanged: onChanged,
    style: PulpitFonts.inter(
      fontSize: 16,
      fontWeight: FontWeight.w500,
      color: c.textPrimary,
    ),
    decoration: InputDecoration(
      hintText: '$hint…',
      hintStyle: PulpitFonts.inter(fontSize: 16, color: c.textSecondary),
      errorText: error,
      counterText: '',
      filled: true,
      fillColor: c.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.accent, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.error, width: 1.4),
      ),
    ),
  );
}
