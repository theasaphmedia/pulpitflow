import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/notification_service.dart';
import '../../data/services/push_service.dart';
import 'auth_provider.dart';

/// The signed-in person's inbox, newest first and kept live.
final notificationsProvider = StreamProvider<List<AppNotification>>((ref) {
  // The person, not the session: a refreshed sign-in is the same inbox.
  ref.watch(currentUserProvider.select((u) => u?.id));
  notificationService.tidy().catchError((Object e) {
    if (kDebugMode) debugPrint('notifications tidy: $e');
  });
  return notificationService.watch();
});

/// How many haven't been read. None while the inbox can't be reached.
final unreadProvider = Provider<int>(
  (ref) =>
      ref.watch(notificationsProvider).value?.where((n) => !n.read).length ?? 0,
);

final notificationsOffProvider = FutureProvider<Set<String>>((ref) {
  ref.watch(currentUserProvider.select((u) => u?.id));
  return notificationService.off();
});

final pushStateProvider = FutureProvider<PushState>(
  (ref) => pushService.state(),
);
