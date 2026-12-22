import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/safety_service.dart';
import 'auth_provider.dart';

/// People the signed-in user has blocked.
class BlockedNotifier extends AsyncNotifier<List<BlockedPerson>> {
  @override
  Future<List<BlockedPerson>> build() async {
    ref.watch(currentUserProvider);
    try {
      return await safetyService.blocked();
    } catch (e) {
      if (kDebugMode) debugPrint('BlockedNotifier: $e');
      rethrow;
    }
  }

  Future<void> block(BlockedPerson p) async {
    await safetyService.block(p);
    state = AsyncData([p, ...?state.value?.where((b) => b.userId != p.userId)]);
  }

  Future<void> unblock(BlockedPerson p) async {
    await safetyService.unblock(p);
    state = AsyncData([...?state.value?.where((b) => b.userId != p.userId)]);
  }
}

final blockedProvider =
    AsyncNotifierProvider<BlockedNotifier, List<BlockedPerson>>(
      BlockedNotifier.new,
    );

/// Just the ids, for hiding posts.
final blockedIdsProvider = Provider<Set<String>>(
  (ref) => {
    for (final b in ref.watch(blockedProvider).value ?? const <BlockedPerson>[])
      b.userId,
  },
);

/// Open reports in a church, for its leaders.
final reportsProvider = FutureProvider.family<List<ReportedPost>, String>(
  (ref, churchId) => safetyService.openReports(churchId),
);
