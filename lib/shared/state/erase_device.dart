import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/local/sermon_storage.dart';
import 'days_with_god_provider.dart';
import 'editor_font_provider.dart';
import 'idea_provider.dart';
import 'onboarding_provider.dart';
import 'profile_provider.dart';
import 'rhythm_provider.dart';
import 'sermon_provider.dart';
import 'theme_provider.dart';

/// Signs out and removes everything the app keeps on this device, once the
/// account itself is gone. The next person to sign in starts fresh.
Future<void> eraseDevice(ProviderContainer container) async {
  try {
    await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
  } catch (_) {
    // The session died with the account; there's nothing left to end.
  }
  await sermonStorage.eraseAll();
  await (await SharedPreferences.getInstance()).clear();
  await onboardingNotifierInstance.reset();
  container
    ..invalidate(sermonProvider)
    ..invalidate(ideaProvider)
    ..invalidate(profileProvider)
    ..invalidate(daysWithGodProvider)
    ..invalidate(rhythmProvider)
    ..invalidate(editorFontProvider)
    ..invalidate(themeProvider);
}
