import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/church_model.dart';
import '../../data/models/giving_model.dart';
import '../../data/services/church_service.dart';
import '../../data/services/clip_service.dart';
import '../../data/services/community_service.dart';
import '../../data/services/giving_service.dart';
import '../../data/services/live_service.dart';
import 'auth_provider.dart';

/// The signed-in user's church, or null if they haven't joined or set one up.
class MyChurchNotifier extends AsyncNotifier<MyChurch?> {
  @override
  Future<MyChurch?> build() async {
    ref.watch(currentUserProvider);
    try {
      return await churchService.myChurch();
    } catch (e) {
      // Most likely the churches migration isn't on this database yet.
      if (kDebugMode) debugPrint('MyChurchNotifier: $e');
      rethrow;
    }
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(churchService.myChurch);
    ref.invalidate(churchMembersProvider);
  }
}

final myChurchProvider = AsyncNotifierProvider<MyChurchNotifier, MyChurch?>(
  MyChurchNotifier.new,
);

final churchMembersProvider = FutureProvider.family<List<ChurchMember>, String>(
  (ref, churchId) => churchService.members(churchId),
);

/// The sermon being preached live in the user's church right now, if any.
/// Errors (for instance before the live-sessions migration) read as "not
/// live" so nothing on Home breaks.
final churchLiveProvider = StreamProvider<LiveSession?>((ref) {
  final mine = ref.watch(myChurchProvider).value;
  if (mine == null) return Stream.value(null);
  return liveService.watch(mine.church.id).handleError((Object e) {
    if (kDebugMode) debugPrint('churchLiveProvider: $e');
  });
});

/// How to give to a church, in the lead pastor's order.
final givingProvider = FutureProvider.family<List<GivingOption>, String>(
  (ref, churchId) => givingService.list(churchId),
);

/// A church's groups: Announcements, Church Family and any leaders added.
final churchGroupsProvider = FutureProvider.family<List<ChurchGroup>, String>(
  (ref, churchId) => communityService.groups(churchId),
);

/// The latest messages in a group, kept live.
final groupMessagesProvider =
    StreamProvider.family<List<ChurchMessage>, String>(
      (ref, groupId) => communityService.messages(groupId),
    );

/// A church's short videos, newest first.
final clipsProvider = FutureProvider.family<List<ChurchClip>, String>(
  (ref, churchId) => clipService.list(churchId),
);
