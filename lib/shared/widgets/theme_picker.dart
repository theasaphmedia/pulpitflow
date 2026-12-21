import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../state/theme_provider.dart';

/// Opens the theme sheet: pick a palette (Glory or Heavenly), then Light or
/// Dark. Changes apply live so the sheet itself previews the choice.
Future<void> showPulpitThemePicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _ThemePickerSheet(),
  );
}

class _ThemePickerSheet extends ConsumerWidget {
  const _ThemePickerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(themeProvider);
    final c = PulpitColors.of(current);
    final notifier = ref.read(themeProvider.notifier);

    void choose(PulpitTheme t) {
      if (t == current) return;
      HapticFeedback.selectionClick();
      notifier.setTheme(t);
    }

    return AnimatedContainer(
      duration: PulpitMotion.slow,
      curve: PulpitMotion.curve,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Theme',
                style: PulpitFonts.cormorantGaramond(
                  fontSize: 30,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose a palette, then light or dark.',
                style: PulpitFonts.inter(fontSize: 14, color: c.textSecondary),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  for (final p in PulpitPalette.values) ...[
                    if (p != PulpitPalette.values.first)
                      const SizedBox(width: 12),
                    Expanded(
                      child: _PaletteCard(
                        palette: p,
                        selected: current.palette == p,
                        colors: c,
                        onTap: () => choose(
                          PulpitThemeExtension.of(p, dark: current.isDark),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              _BrightnessToggle(
                isDark: current.isDark,
                colors: c,
                onChanged: (dark) => choose(
                  PulpitThemeExtension.of(current.palette, dark: dark),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.textPrimary,
                    foregroundColor: c.background,
                    shape: const StadiumBorder(),
                    textStyle: PulpitFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaletteCard extends StatelessWidget {
  final PulpitPalette palette;
  final bool selected;
  final PulpitColors colors;
  final VoidCallback onTap;

  const _PaletteCard({
    required this.palette,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final sample = PulpitColors.of(
      PulpitThemeExtension.of(palette, dark: false),
    );
    final name = palette == PulpitPalette.glory ? 'Glory' : 'Heavenly';
    final note = palette == PulpitPalette.glory ? 'Gold chrome' : 'Blue chrome';

    return Semantics(
      button: true,
      selected: selected,
      label: '$name theme, $note',
      child: Material(
        color: colors.card,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: PulpitMotion.standard,
            curve: PulpitMotion.curve,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected ? colors.accent : colors.border,
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 56,
                  decoration: BoxDecoration(
                    gradient: sample.chromeGradient,
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        style: PulpitFonts.cormorantGaramond(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    AnimatedOpacity(
                      opacity: selected ? 1 : 0,
                      duration: PulpitMotion.fast,
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 20,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
                Text(
                  note,
                  style: PulpitFonts.inter(
                    fontSize: 12,
                    color: colors.textSecondary,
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

class _BrightnessToggle extends StatelessWidget {
  final bool isDark;
  final PulpitColors colors;
  final ValueChanged<bool> onChanged;

  const _BrightnessToggle({
    required this.isDark,
    required this.colors,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget option(String label, IconData icon, bool dark) {
      final selected = isDark == dark;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(dark),
            child: AnimatedContainer(
              duration: PulpitMotion.standard,
              curve: PulpitMotion.curve,
              height: 44,
              decoration: BoxDecoration(
                color: selected ? colors.card : Colors.transparent,
                borderRadius: BorderRadius.circular(22),
                boxShadow: selected
                    ? PulpitElevation.cardPressed(colors)
                    : null,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: selected ? colors.textPrimary : colors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: PulpitFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: selected
                          ? colors.textPrimary
                          : colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          option('Light', Icons.light_mode_rounded, false),
          option('Dark', Icons.dark_mode_rounded, true),
        ],
      ),
    );
  }
}
