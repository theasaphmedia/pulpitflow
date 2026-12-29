import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/church_model.dart';
import '../../data/models/event_model.dart';
import '../../data/models/giving_model.dart';
import '../../data/models/plan_model.dart';
import '../../data/models/subscription_model.dart';
import '../../data/models/verification_model.dart';
import '../../data/services/branch_service.dart';
import '../../data/services/church_service.dart';
import '../../data/services/clip_service.dart';
import '../../data/services/community_service.dart';
import '../../data/services/event_service.dart';
import '../../data/services/giving_service.dart';
import '../../data/services/live_service.dart';
import '../../data/services/partner_service.dart';
import '../../data/services/plan_service.dart';
import '../../data/services/subscription_service.dart';
import '../../data/services/verification_service.dart';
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

  /// Switches to another church this person belongs to.
  Future<void> open(String churchId) async {
    if (state.value?.church.id == churchId) return;
    await churchService.open(churchId);
    await refresh();
  }
}

final myChurchProvider = AsyncNotifierProvider<MyChurchNotifier, MyChurch?>(
  MyChurchNotifier.new,
);

final churchMembersProvider = FutureProvider.family<List<ChurchMember>, String>(
  (ref, churchId) => churchService.members(churchId),
);

/// Whether a church's plan is running. Anything that can't be checked counts
/// as running, so a dropped connection never stops a service; the database
/// has the last word.
final churchPlanProvider = FutureProvider.family<ChurchPlanStatus, String>((
  ref,
  churchId,
) {
  ref.watch(currentUserProvider);
  return subscriptionService.plan(churchId);
});

final planSettingsProvider = FutureProvider<PlanSettings>(
  (ref) => subscriptionService.settings(),
);

/// Every church's plan, for the PulpitFlow team.
final churchPlanListProvider = FutureProvider.autoDispose<List<ChurchPlanRow>>(
  (ref) => subscriptionService.list(),
);

/// The open church's main church, branches and requests.
final branchInfoProvider = FutureProvider<BranchInfo>((ref) async {
  final church = ref.watch(myChurchProvider).value?.church;
  if (church == null) return const BranchInfo();
  return branchService.info(church);
});

final partnersProvider = FutureProvider<List<Partner>>(
  (ref) => partnerService.list(),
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

/// Reading plans a church's leaders have shared, newest first.
final plansProvider = FutureProvider.family<List<ChurchPlan>, String>(
  (ref, churchId) => planService.list(churchId),
);

/// The days the signed-in reader has finished, by plan.
class PlanProgressNotifier extends AsyncNotifier<Map<String, Set<int>>> {
  PlanProgressNotifier(this.churchId);

  final String churchId;

  @override
  Future<Map<String, Set<int>>> build() {
    ref.watch(currentUserProvider);
    return planService.progress(churchId);
  }

  /// Shows at once, and goes back to how it was if it can't be saved.
  /// Returns whether it was saved.
  Future<bool> setDone(ChurchPlan plan, int day, bool done) async {
    void apply(bool on) {
      final now = state.value ?? const <String, Set<int>>{};
      final days = {...?now[plan.id]};
      on ? days.add(day) : days.remove(day);
      state = AsyncData({...now, plan.id!: days});
    }

    apply(done);
    try {
      await planService.setDone(plan, day, done);
      ref.invalidate(planReadersProvider(churchId));
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('PlanProgressNotifier: $e');
      apply(!done);
      return false;
    }
  }
}

final planProgressProvider =
    AsyncNotifierProvider.family<
      PlanProgressNotifier,
      Map<String, Set<int>>,
      String
    >(PlanProgressNotifier.new);

/// How many people are reading each plan (leaders only).
final planReadersProvider = FutureProvider.family<Map<String, int>, String>(
  (ref, churchId) => planService.readers(churchId),
);

/// Where a church's request for its badge stands (lead pastor only).
final verificationProvider = FutureProvider.family<ChurchVerification, String>((
  ref,
  churchId,
) async {
  final v = await verificationService.status(churchId);
  // The badge came while the app was open: bring in the church that has it.
  final church = ref.mounted ? ref.read(myChurchProvider).value?.church : null;
  if (v.status == VerificationStatus.approved &&
      church?.id == churchId &&
      church?.verified == false) {
    await ref.read(myChurchProvider.notifier).refresh();
  }
  return v;
});

/// Whether the signed-in person checks churches for PulpitFlow.
final isReviewerProvider = FutureProvider<bool>((ref) {
  ref.watch(currentUserProvider);
  return verificationService.isReviewer();
});

/// Churches waiting to be checked, then the ones already verified. Loaded
/// afresh each time the page opens.
final churchReviewsProvider = FutureProvider.autoDispose<List<ChurchReview>>(
  (ref) => verificationService.reviewList(),
);

final eventsProvider = FutureProvider.family<List<ChurchEvent>, String>(
  (ref, churchId) => eventService.list(churchId),
);

/// Places taken at each event.
final eventPlacesProvider = FutureProvider.family<Map<String, int>, String>(
  (ref, churchId) => eventService.places(churchId),
);

/// The events the signed-in person is going to.
final myEventsProvider =
    FutureProvider.family<Map<String, EventPerson>, String>((ref, churchId) {
      ref.watch(currentUserProvider);
      return eventService.mine(churchId);
    });

/// Everyone coming to an event (leaders only).
final eventPeopleProvider = FutureProvider.family<List<EventPerson>, String>(
  (ref, eventId) => eventService.people(eventId),
);
