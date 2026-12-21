import 'package:flutter/material.dart';

/// The app's themes: two palettes (Glory gold, Heavenly blue chrome), each
/// in light and dark. Old saved names (sacred*/grace*) are migrated in
/// [PulpitThemeExtension.fromSaved].
enum PulpitTheme { gloryLight, gloryDark, heavenlyLight, heavenlyDark }

enum PulpitPalette { glory, heavenly }

extension PulpitThemeExtension on PulpitTheme {
  PulpitPalette get palette =>
      (this == PulpitTheme.gloryLight || this == PulpitTheme.gloryDark)
      ? PulpitPalette.glory
      : PulpitPalette.heavenly;

  bool get isDark =>
      this == PulpitTheme.gloryDark || this == PulpitTheme.heavenlyDark;

  /// The same palette in the other brightness.
  PulpitTheme get flipped => PulpitThemeExtension.of(palette, dark: !isDark);

  static PulpitTheme of(PulpitPalette palette, {required bool dark}) {
    switch (palette) {
      case PulpitPalette.glory:
        return dark ? PulpitTheme.gloryDark : PulpitTheme.gloryLight;
      case PulpitPalette.heavenly:
        return dark ? PulpitTheme.heavenlyDark : PulpitTheme.heavenlyLight;
    }
  }

  /// Reads a saved theme name, mapping the retired themes to Glory.
  static PulpitTheme? fromSaved(String? name) {
    switch (name) {
      case null:
        return null;
      case 'sacredDark':
      case 'graceDark':
        return PulpitTheme.gloryDark;
      case 'sacredLight':
      case 'graceLight':
        return PulpitTheme.gloryLight;
    }
    for (final t in PulpitTheme.values) {
      if (t.name == name) return t;
    }
    return null;
  }

  String get displayName {
    switch (this) {
      case PulpitTheme.gloryLight:
        return 'Glory Light';
      case PulpitTheme.gloryDark:
        return 'Glory Dark';
      case PulpitTheme.heavenlyLight:
        return 'Heavenly Light';
      case PulpitTheme.heavenlyDark:
        return 'Heavenly Dark';
    }
  }

  String get description {
    switch (this) {
      case PulpitTheme.gloryLight:
        return 'Warm ivory and gold';
      case PulpitTheme.gloryDark:
        return 'Night and gold';
      case PulpitTheme.heavenlyLight:
        return 'Cloud white and blue chrome';
      case PulpitTheme.heavenlyDark:
        return 'Firmament and blue chrome';
    }
  }

  List<Color> get previewGradient {
    final c = PulpitColors.of(this);
    return [c.background, c.card];
  }
}

class PulpitColors {
  final Color background;
  final Color surface;
  final Color card;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;

  /// The palette's action colour: buttons, active icons, links. Chosen to
  /// read clearly as text on [background] (4.5:1 or better).
  final Color accent;
  final Color accentSoft;

  /// Foreground for text and icons placed on a solid [accent] fill.
  final Color onAccent;
  final Color chipBackground;
  final Color chipBorder;
  final Color error;
  final Color success;
  final bool isDark;

  /// The polished metallic sheen (gold or blue chrome). Use it sparingly,
  /// only for moments that deserve it: live cards, the main call to action,
  /// verified marks.
  final List<Color> chrome;

  const PulpitColors({
    required this.background,
    required this.surface,
    required this.card,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.chipBackground,
    required this.chipBorder,
    required this.error,
    required this.success,
    required this.isDark,
    required this.chrome,
  });

  static const List<Color> _goldChrome = [
    Color(0xFF8A6420),
    Color(0xFFD9B566),
    Color(0xFFFFF3D1),
    Color(0xFFC59A45),
    Color(0xFF7A5518),
    Color(0xFFE3C47F),
  ];

  static const List<Color> _blueChrome = [
    Color(0xFF5C7FB8),
    Color(0xFFA9C3E8),
    Color(0xFFF2F7FD),
    Color(0xFF8EAEDB),
    Color(0xFF3E5F97),
    Color(0xFFB7CDEC),
  ];

  /// Stops matching [chrome] for a [LinearGradient].
  static const List<double> chromeStops = [0, 0.22, 0.40, 0.58, 0.78, 1];

  LinearGradient get chromeGradient => LinearGradient(
    begin: const Alignment(-1, -0.6),
    end: const Alignment(1, 0.6),
    colors: chrome,
    stops: chromeStops,
  );

  static PulpitColors of(PulpitTheme theme) {
    switch (theme) {
      case PulpitTheme.gloryLight:
        return const PulpitColors(
          background: Color(0xFFF6F3EC),
          surface: Color(0xFFFBF9F4),
          card: Color(0xFFFFFFFF),
          border: Color(0xFFE4DED2),
          textPrimary: Color(0xFF17150F),
          textSecondary: Color(0xFF6B655A),
          accent: Color(0xFF8A6420),
          accentSoft: Color(0x1A8A6420),
          onAccent: Color(0xFFFFFFFF),
          chipBackground: Color(0xFFEFE7D6),
          chipBorder: Color(0x408A6420),
          error: Color(0xFFB42318),
          success: Color(0xFF3F7D4E),
          isDark: false,
          chrome: _goldChrome,
        );
      case PulpitTheme.gloryDark:
        return const PulpitColors(
          background: Color(0xFF0E0D0B),
          surface: Color(0xFF15130F),
          card: Color(0xFF1A1813),
          border: Color(0xFF2A261E),
          textPrimary: Color(0xFFF3EEE4),
          textSecondary: Color(0xFFA39C8E),
          accent: Color(0xFFD4AF61),
          accentSoft: Color(0x1FD4AF61),
          onAccent: Color(0xFF0E0D0B),
          chipBackground: Color(0x1FD4AF61),
          chipBorder: Color(0x40D4AF61),
          error: Color(0xFFFF8A80),
          success: Color(0xFF9FBF86),
          isDark: true,
          chrome: _goldChrome,
        );
      case PulpitTheme.heavenlyLight:
        return const PulpitColors(
          background: Color(0xFFEEF3FA),
          surface: Color(0xFFF7FAFE),
          card: Color(0xFFFFFFFF),
          border: Color(0xFFD6E1F0),
          textPrimary: Color(0xFF0C1A2E),
          textSecondary: Color(0xFF56677F),
          accent: Color(0xFF2C5FB3),
          accentSoft: Color(0x1A2C5FB3),
          onAccent: Color(0xFFFFFFFF),
          chipBackground: Color(0xFFE3ECF8),
          chipBorder: Color(0x402C5FB3),
          error: Color(0xFFB42318),
          success: Color(0xFF2F7D5B),
          isDark: false,
          chrome: _blueChrome,
        );
      case PulpitTheme.heavenlyDark:
        return const PulpitColors(
          background: Color(0xFF070D18),
          surface: Color(0xFF0C1524),
          card: Color(0xFF0F1A2B),
          border: Color(0xFF1E2C44),
          textPrimary: Color(0xFFEAF1FB),
          textSecondary: Color(0xFF93A6C2),
          accent: Color(0xFF8FB4E8),
          accentSoft: Color(0x1F8FB4E8),
          onAccent: Color(0xFF070D18),
          chipBackground: Color(0xFF1A2A44),
          chipBorder: Color(0x408FB4E8),
          error: Color(0xFFFF8A80),
          success: Color(0xFF8CCBA8),
          isDark: true,
          chrome: _blueChrome,
        );
    }
  }

  ThemeData toThemeData() {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    return ThemeData(
      brightness: brightness,
      useMaterial3: true,
      fontFamily: 'PlusJakartaSans',
      scaffoldBackgroundColor: background,
      canvasColor: background,
      cardColor: card,
      dividerColor: border,
      splashFactory: InkSparkle.splashFactory,
      highlightColor: Colors.transparent,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: accent,
        onPrimary: onAccent,
        secondary: accent,
        onSecondary: onAccent,
        error: error,
        onError: isDark ? background : Colors.white,
        surface: surface,
        onSurface: textPrimary,
        onSurfaceVariant: textSecondary,
        outline: border,
        outlineVariant: border,
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: accent,
        selectionColor: accent.withValues(alpha: 0.25),
        selectionHandleColor: accent,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? card : textPrimary,
        contentTextStyle: TextStyle(
          fontFamily: 'PlusJakartaSans',
          color: isDark ? textPrimary : background,
          fontSize: 14,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? onAccent : textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : border,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
    );
  }
}

/// Shared elevation (shadow) tokens. Before this, every card/surface in the
/// app used a flat color + 1px border for depth — no shadows anywhere in
/// the theme, which is a big part of why the whole app reads as flat/
/// "beginner" rather than premium. These are deliberately soft/warm (low
/// opacity, larger blur) so they read as gentle lift rather than the harsh
/// drop-shadows of a typical Material default — consistent with keeping the
/// warm/sacred identity while still having real depth.
class PulpitElevation {
  /// Resting state for cards in a list (sermon cards, highlight rows, etc).
  static List<BoxShadow> card(PulpitColors colors) => [
    BoxShadow(
      color: colors.isDark
          ? Colors.black.withValues(alpha: 0.30)
          : colors.textPrimary.withValues(alpha: 0.05),
      blurRadius: 18,
      offset: const Offset(0, 4),
    ),
  ];

  /// Pressed/active state — flatter, closer, communicates "being pushed".
  static List<BoxShadow> cardPressed(PulpitColors colors) => [
    BoxShadow(
      color: colors.isDark
          ? Colors.black.withValues(alpha: 0.25)
          : Colors.black.withValues(alpha: 0.04),
      blurRadius: 6,
      offset: const Offset(0, 1),
    ),
  ];

  /// Floating surfaces above the card layer (bottom sheets, FABs, dialogs).
  static List<BoxShadow> floating(PulpitColors colors) => [
    BoxShadow(
      color: colors.isDark
          ? Colors.black.withValues(alpha: 0.45)
          : Colors.black.withValues(alpha: 0.10),
      blurRadius: 24,
      offset: const Offset(0, 8),
    ),
  ];
}

/// Shared motion constants. Before this, animation was scattered and
/// one-off (a handful of screens each picked their own durations/curves) —
/// using the same values everywhere is what makes an app's motion feel
/// like a deliberate design language instead of an accident.
class PulpitMotion {
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration standard = Duration(milliseconds: 200);
  static const Duration slow = Duration(milliseconds: 350);
  static const Curve curve = Curves.easeOutCubic;
  static const double pressScale = 0.97;
}

// App spacing
class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
}

/// The type scale (Dec 2026). Measured against YouVersion: they win on
/// discipline, not decoration. Two text tones, three weights, big jumps
/// between a quiet grey label and a bold title, and a serif only for the
/// Word. Use these instead of picking sizes per screen.
class PulpitType {
  /// Tab screen titles: "Sermons", "Bible", "Plans".
  static TextStyle screenTitle(PulpitColors c) =>
      PulpitFonts.display(fontSize: 32, height: 1.1, color: c.textPrimary);

  /// Card and section titles: a sermon name, "Recent sermons".
  static TextStyle title(PulpitColors c, {double size = 22}) =>
      PulpitFonts.display(fontSize: size, height: 1.2, color: c.textPrimary);

  /// Editorial headline: big and light, like a magazine cover. Pair it with
  /// one warm word set in [accentItalic]. Never for Scripture.
  static TextStyle headline(PulpitColors c, {double size = 38}) =>
      PulpitFonts.display(
        fontSize: size,
        fontWeight: FontWeight.w300,
        height: 1.06,
        letterSpacing: -0.025 * size,
        color: c.textPrimary,
      );

  /// The one warm word inside a [headline]: Literata italic in the accent.
  static TextStyle accentItalic(PulpitColors c, {double size = 38}) =>
      PulpitFonts.scripture(
        fontSize: size,
        height: 1.06,
        fontStyle: FontStyle.italic,
        letterSpacing: -0.01 * size,
        color: c.accent,
      );

  /// Small tracked capitals for section and tile labels (MORNING, NGN).
  /// Pass the text already upper-cased.
  static TextStyle eyebrow(Color color) => PulpitFonts.inter(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.3,
    height: 1.3,
    color: color,
  );

  /// The quiet grey line above a title, in sentence case.
  static TextStyle label(PulpitColors c) => PulpitFonts.inter(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.4,
    color: c.textSecondary,
  );

  static TextStyle body(PulpitColors c) => PulpitFonts.inter(
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.5,
    color: c.textPrimary,
  );

  static TextStyle caption(PulpitColors c) => PulpitFonts.inter(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.35,
    color: c.textSecondary,
  );

  /// Scripture on a card or list.
  static TextStyle verse(Color color, {double size = 22}) =>
      PulpitFonts.scripture(fontSize: size, height: 1.32, color: color);
}

/// Locally-bundled fonts, as a drop-in replacement for the equivalent
/// `GoogleFonts.xxx()` calls this app used everywhere for headings.
///
/// `GoogleFonts.cormorantGaramond()` fetches the font file over the network
/// the first time each weight is used per device — fine on a fast
/// connection, a real problem for a pastor prepping somewhere with no
/// signal (see main.dart's `GoogleFonts.config.allowRuntimeFetching = false`
/// for the interim fix, and the memory notes for why). This bundles the
/// actual font files as local assets instead, so this specific typeface
/// always renders correctly and instantly with zero network dependency.
/// Signature intentionally mirrors `GoogleFonts.cormorantGaramond()`'s most
/// commonly used parameters so it's a mechanical find/replace at call
/// sites (`GoogleFonts.cormorantGaramond(` → `PulpitFonts.cormorantGaramond(`).
class PulpitFonts {
  /// Brand type system (Dec 2026, "The living flame"):
  /// * UI and headings: Plus Jakarta Sans (bundled), see [inter].
  /// * Scripture and long reading: Literata (bundled), see [scripture].
  /// * Cormorant Garamond only for the wordmark, see [cormorantClassic].
  ///
  /// [cormorantGaramond] stays as the old call-site name so the 75 existing
  /// uses keep compiling, but it now routes by weight: w600 and heavier was
  /// always a heading, so it becomes bold Jakarta; lighter was Scripture or
  /// quotes, so it becomes Literata. Cormorant's small x-height made those
  /// call sites ask for big sizes, so sizes are scaled to 0.86 to match.
  static const double _serifScale = 0.86;

  static TextStyle cormorantGaramond({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? letterSpacing,
    double? height,
    FontStyle? fontStyle,
  }) {
    final w = fontWeight ?? FontWeight.w400;
    final size = fontSize == null ? null : fontSize * _serifScale;
    if (w.value >= 600 && fontStyle != FontStyle.italic) {
      return display(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: color,
        letterSpacing: letterSpacing,
        height: height,
      );
    }
    return scripture(
      fontSize: size,
      fontWeight: w.value >= 600 ? FontWeight.w700 : FontWeight.w400,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontStyle: fontStyle,
    );
  }

  /// Real Cormorant Garamond: the wordmark and the optional editor font.
  static TextStyle cormorantClassic({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? letterSpacing,
    double? height,
    FontStyle? fontStyle,
  }) {
    return TextStyle(
      fontFamily: 'CormorantGaramond',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontStyle: fontStyle,
    );
  }

  /// Confident headings: Plus Jakarta Sans ExtraBold with tight tracking.
  static TextStyle display({
    double? fontSize,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double? letterSpacing,
    double? height,
  }) {
    return TextStyle(
      fontFamily: 'PlusJakartaSans',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing:
          letterSpacing ?? (fontSize == null ? null : -0.015 * fontSize),
      height: height,
    );
  }

  /// The Word: Literata, a serif drawn for long reading on screens.
  static TextStyle scripture({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? letterSpacing,
    double? height,
    FontStyle? fontStyle,
  }) {
    return TextStyle(
      fontFamily: 'Literata',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontStyle: fontStyle,
    );
  }

  /// The app's UI font (~400 call sites). Historically named for Inter;
  /// now Plus Jakarta Sans, bundled so it works offline.
  static TextStyle inter({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? letterSpacing,
    double? height,
    FontStyle? fontStyle,
    TextDecoration? decoration,
    Color? decorationColor,
  }) {
    return TextStyle(
      fontFamily: 'PlusJakartaSans',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontStyle: fontStyle,
      decoration: decoration,
      decorationColor: decorationColor,
    );
  }

  /// The four alternate "Editor Font" choices in Settings (see
  /// editor_font_provider.dart). Same story as cormorantGaramond/inter:
  /// bundled locally so picking one of these doesn't silently fall back to
  /// the system font now that GoogleFonts.config.allowRuntimeFetching is
  /// disabled. Only Regular/Bold/Italic are bundled for each — every actual
  /// call site in this app uses the default weight, so that's full coverage
  /// of what's really exercised today.
  static TextStyle lora({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? letterSpacing,
    double? height,
    FontStyle? fontStyle,
  }) {
    return TextStyle(
      fontFamily: 'Lora',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontStyle: fontStyle,
    );
  }

  static TextStyle merriweather({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? letterSpacing,
    double? height,
    FontStyle? fontStyle,
  }) {
    return TextStyle(
      fontFamily: 'Merriweather',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontStyle: fontStyle,
    );
  }

  static TextStyle playfairDisplay({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? letterSpacing,
    double? height,
    FontStyle? fontStyle,
  }) {
    return TextStyle(
      fontFamily: 'PlayfairDisplay',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontStyle: fontStyle,
    );
  }

  static TextStyle literata({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? letterSpacing,
    double? height,
    FontStyle? fontStyle,
  }) {
    return TextStyle(
      fontFamily: 'Literata',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontStyle: fontStyle,
    );
  }
}
