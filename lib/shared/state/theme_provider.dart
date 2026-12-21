import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/app_theme.dart';

class ThemeNotifier extends Notifier<PulpitTheme> {
  static const _key = 'pulpitTheme';
  static const defaultTheme = PulpitTheme.gloryLight;

  @override
  PulpitTheme build() {
    _loadTheme();
    return defaultTheme;
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    final theme = PulpitThemeExtension.fromSaved(saved);
    if (theme == null) return;
    state = theme;
    // Rewrite retired names (sacred*/grace*) so the migration runs once.
    if (saved != theme.name) await prefs.setString(_key, theme.name);
  }

  Future<void> setTheme(PulpitTheme theme) async {
    state = theme;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, theme.name);
  }

  /// Keeps the palette and switches between light and dark.
  Future<void> toggleTheme() => setTheme(state.flipped);
}

final themeProvider = NotifierProvider<ThemeNotifier, PulpitTheme>(
  ThemeNotifier.new,
);
