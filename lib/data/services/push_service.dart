// The token calls are marked as old, but they're the ones Firebase's sending
// API documents, so they stay until its replacement is.
// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';

/// Whether this device shows notifications outside the app.
enum PushState {
  /// Not a phone, or Firebase isn't set up in this build.
  unavailable,

  /// The phone can still ask its owner.
  off,

  /// The owner said no; only the phone's settings can change it.
  blocked,
  on,
}

/// Notifications on the phone itself, through Firebase. Firebase reads its
/// project from android/app/src/main/res/values/firebase.xml; until that file
/// is there, everything here quietly does nothing and the inbox still works.
class PushService {
  static final _android =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool>? _starting;
  bool _following = false;

  Future<bool> _start() => _starting ??= () async {
    if (!_android || kPulpitPreview) return false;
    try {
      await Firebase.initializeApp();
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('PushService: Firebase isn’t set up ($e)');
      return false;
    }
  }();

  Future<PushState> state() async {
    if (kPulpitPreview) return _preview;
    if (!await _start()) return PushState.unavailable;
    final s = await FirebaseMessaging.instance.getNotificationSettings();
    return _read(s);
  }

  PushState _read(NotificationSettings s) => switch (s.authorizationStatus) {
    AuthorizationStatus.authorized ||
    AuthorizationStatus.provisional => PushState.on,
    AuthorizationStatus.notDetermined => PushState.off,
    _ => PushState.blocked,
  };

  /// Asks the owner, then starts sending to this phone.
  Future<PushState> turnOn() async {
    if (kPulpitPreview) return _preview = PushState.on;
    if (!await _start()) return PushState.unavailable;
    final s = _read(await FirebaseMessaging.instance.requestPermission());
    if (s == PushState.on) await register();
    return s;
  }

  /// Links this phone to whoever is signed in, if notifications are allowed.
  Future<void> register() async {
    try {
      if (await state() != PushState.on || kPulpitPreview) return;
      if (Supabase.instance.client.auth.currentUser == null) return;
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _send(token);
      if (!_following) {
        _following = true;
        FirebaseMessaging.instance.onTokenRefresh.listen(
          (t) => _send(t).catchError((_) {}),
        );
      }
    } catch (e) {
      if (kDebugMode) debugPrint('PushService.register: $e');
    }
  }

  Future<void> _send(String token) async {
    final client = Supabase.instance.client;
    if (client.auth.currentUser == null) return;
    await client.rpc('register_device', params: {'p_token': token});
  }

  /// Stops sending to this phone. Call it before signing out.
  Future<void> forget() async {
    try {
      if (!await _start()) return;
      await () async {
        final token = await FirebaseMessaging.instance.getToken();
        if (token == null) return;
        await Supabase.instance.client.rpc(
          'forget_device',
          params: {'p_token': token},
        );
      }().timeout(const Duration(seconds: 5));
    } catch (e) {
      if (kDebugMode) debugPrint('PushService.forget: $e');
    }
  }

  /// Calls [open] with the page and church of each notification tapped,
  /// including the one that started the app.
  Future<void> onTap(void Function(String link, String? churchId) open) async {
    if (!await _start()) return;
    void handle(RemoteMessage m) {
      final link = m.data['link'];
      final church = m.data['church_id'];
      if (link is String && link.startsWith('/')) {
        open(link, church is String && church.isNotEmpty ? church : null);
      }
    }

    FirebaseMessaging.onMessageOpenedApp.listen(handle);
    final first = await FirebaseMessaging.instance.getInitialMessage();
    if (first != null) handle(first);
  }

  var _preview = PushState.off;
}

final pushService = PushService();
