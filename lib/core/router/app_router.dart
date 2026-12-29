import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/screens/auth_screen.dart';
import '../../features/bible/screens/bible_reader_screen.dart';
import '../../features/church/screens/branches_screen.dart';
import '../../features/church/screens/church_hub_screen.dart';
import '../../features/church/screens/church_plan_screen.dart';
import '../../features/church/screens/church_reviews_screen.dart';
import '../../features/church/screens/church_setup_screen.dart';
import '../../features/church/screens/clips_screen.dart';
import '../../features/church/screens/community_screen.dart';
import '../../features/church/screens/find_church_screen.dart';
import '../../features/church/screens/event_editor_screen.dart';
import '../../features/church/screens/event_screen.dart';
import '../../features/church/screens/events_screen.dart';
import '../../features/church/screens/give_screen.dart';
import '../../features/church/screens/near_churches_screen.dart';
import '../../features/church/screens/plan_day_screen.dart';
import '../../features/church/screens/plan_editor_screen.dart';
import '../../features/church/screens/plans_screen.dart';
import '../../features/church/screens/listen_screen.dart';
import '../../features/church/screens/team_plans_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/ideas/screens/idea_bank_screen.dart';
import '../../features/library/screens/concordance_screen.dart';
import '../../features/library/screens/votd_history_screen.dart';
import '../../features/notifications/notification_settings_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/onboarding/screens/onboarding_screen.dart';
import '../../features/sermons/screens/sermon_list_screen.dart';
import '../../features/editor/screens/sermon_editor_screen.dart';
import '../../features/preaching/screens/preaching_screen.dart';
import '../../features/profile/screens/profile_screen.dart';
import '../../features/projection/screens/projectionist_screen.dart';
import '../../features/settings/screens/blocked_people_screen.dart';
import '../../features/settings/screens/delete_account_screen.dart';
import '../../features/settings/screens/partners_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../../features/church/screens/reports_screen.dart';
import '../../features/church/screens/verify_church_screen.dart';
import '../../features/splash/splash_screen.dart';
import '../../features/word_study/screens/word_study_screen.dart';
import '../../shared/state/onboarding_provider.dart';
import '../../shared/widgets/app_shell.dart';
import '../../shared/widgets/desktop_frame.dart';
import '../../shared/widgets/wide_layout.dart';
import '../preview.dart';
import 'transitions.dart';

export '../preview.dart' show kPulpitPreview;

class _GoRouterRefreshStream extends ChangeNotifier {
  _GoRouterRefreshStream(Stream<dynamic> stream) {
    notifyListeners();
    _sub = stream.asBroadcastStream().listen((_) => notifyListeners());
  }

  late final StreamSubscription<dynamic> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final supabase = Supabase.instance.client;
  final authRefresh = _GoRouterRefreshStream(supabase.auth.onAuthStateChange);
  final onboarding = onboardingNotifierInstance;

  ref.onDispose(authRefresh.dispose);

  return GoRouter(
    initialLocation: '/splash',
    debugLogDiagnostics: false,
    // Refresh on both auth changes AND onboarding completion
    refreshListenable: Listenable.merge([authRefresh, onboarding]),
    redirect: (context, state) {
      final session = supabase.auth.currentSession;
      // Design preview builds (--dart-define=PULPIT_PREVIEW=true) act as
      // signed in so every screen can be viewed without a backend. Release
      // builds never set this flag.
      final isLoggedIn = session != null || kPulpitPreview;
      final loc = state.matchedLocation;
      final isSplash = loc == '/splash';
      final isAuth = loc == '/auth';
      final isOnboarding = loc == '/onboarding';
      final isProjection = loc == '/projection';

      // Always let splash finish its own animation sequence
      if (isSplash) return null;

      // Preview builds may open sign-in and onboarding directly by URL
      // so they can be designed; real builds keep the guards below.
      if (kPulpitPreview && (isAuth || isOnboarding)) return null;

      // Projection screen is publicly accessible (projectionist may not have an account)
      if (isProjection) return null;

      // Not logged in → auth screen
      if (!isLoggedIn && !isAuth) return '/auth';

      // Logged in but trying to reach auth → go home
      if (isLoggedIn && isAuth) {
        return onboarding.isLoaded && !onboarding.isComplete
            ? '/onboarding'
            : '/';
      }

      // Logged in, onboarding loaded and not complete → onboarding
      if (isLoggedIn &&
          !isOnboarding &&
          onboarding.isLoaded &&
          !onboarding.isComplete) {
        return '/onboarding';
      }

      // Logged in, onboarding complete but still on onboarding screen → home
      if (isLoggedIn && isOnboarding && onboarding.isComplete) {
        return '/';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        pageBuilder: (context, state) => fadeScalePage(
          context: context,
          state: state,
          child: const SplashScreen(),
        ),
      ),
      GoRoute(
        path: '/auth',
        pageBuilder: (context, state) => fadeScalePage(
          context: context,
          state: state,
          child: const PageColumn(maxWidth: 520, child: AuthScreen()),
        ),
      ),
      GoRoute(
        path: '/onboarding',
        pageBuilder: (context, state) => fadeScalePage(
          context: context,
          state: state,
          child: const PageColumn(maxWidth: 520, child: OnboardingScreen()),
        ),
      ),
      // ── Bottom-nav shell ────────────────────────────────────────────────
      // Home / Sermons / Bible / Word Study / Idea Bank / Profile all live
      // as branches here so they're always one tap away. Before this, the
      // app opened straight into Sermons at '/' with no way to see
      // "everywhere else" at a glance — Solomon's ask was for a landing
      // page the reader decides from, so Home now owns '/' and Sermons
      // moved to '/sermons'.
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/sermons',
                builder: (context, state) =>
                    const PageColumn(child: SermonListScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/bible',
                builder: (context, state) => const BibleReaderScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/word-study',
                builder: (context, state) {
                  final word = state.uri.queryParameters['word'];
                  return PageColumn(child: WordStudyScreen(initialWord: word));
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/idea-bank',
                builder: (context, state) =>
                    const PageColumn(child: IdeaBankScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) =>
                    const PageColumn(child: ProfileScreen()),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/sermons/:id/edit',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id']!;
          final highlightBlock = state.uri.queryParameters['highlightBlock'];
          return slideRightPage(
            context: context,
            state: state,
            menu: false,
            child: SermonEditorScreen(
              sermonId: id,
              highlightBlockId: highlightBlock,
            ),
          );
        },
      ),
      GoRoute(
        path: '/sermons/:id/preach',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id']!;
          return slideUpPage(
            context: context,
            state: state,
            child: PreachingScreen(sermonId: id),
          );
        },
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const SettingsScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/blocked',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const BlockedPeopleScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/delete-account',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const DeleteAccountScreen(),
        ),
      ),
      GoRoute(
        path: '/church/reports',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const ReportsScreen(),
        ),
      ),
      GoRoute(
        path: '/projection',
        pageBuilder: (context, state) => slideUpPage(
          context: context,
          state: state,
          // ?code= lets a shared link (see the preacher-side "Share" button
          // on the session code card) pre-fill and auto-connect instead of
          // requiring the projectionist to type the 6 characters by hand.
          child: ProjectionistScreen(
            initialCode: state.uri.queryParameters['code'],
          ),
        ),
      ),
      GoRoute(
        path: '/church',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const ChurchHubScreen(),
        ),
      ),
      GoRoute(
        path: '/church/find',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const FindChurchScreen(),
        ),
      ),
      GoRoute(
        path: '/church/setup',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: ChurchSetupScreen(
            editing: state.uri.queryParameters['edit'] == '1',
          ),
        ),
      ),
      GoRoute(
        path: '/church/verify',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const VerifyChurchScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/church-reviews',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const ChurchReviewsScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/church-plans',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const TeamPlansScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/notifications',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const NotificationSettingsScreen(),
        ),
      ),
      GoRoute(
        path: '/settings/partners',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const PartnersScreen(),
        ),
      ),
      GoRoute(
        path: '/notifications',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const NotificationsScreen(),
        ),
      ),
      GoRoute(
        path: '/church/branches',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const BranchesScreen(),
        ),
      ),
      GoRoute(
        path: '/church/plan',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const ChurchPlanScreen(),
        ),
      ),
      GoRoute(
        path: '/church/near',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const NearChurchesScreen(),
        ),
      ),
      GoRoute(
        path: '/church/give',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const GiveScreen(),
        ),
      ),
      GoRoute(
        path: '/church/plans',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const PlansScreen(),
        ),
      ),
      GoRoute(
        path: '/church/plans/edit',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: PlanEditorScreen(
            sermonId: state.uri.queryParameters['sermon'],
            planId: state.uri.queryParameters['plan'],
          ),
        ),
      ),
      GoRoute(
        path: '/church/plans/:id',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: PlanScreen(planId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/church/plans/:id/day/:day',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: PlanDayScreen(
            planId: state.pathParameters['id']!,
            day: int.tryParse(state.pathParameters['day']!) ?? 0,
          ),
        ),
      ),
      GoRoute(
        path: '/church/events',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const EventsScreen(),
        ),
      ),
      GoRoute(
        path: '/church/events/edit',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: EventEditorScreen(
            eventId: state.uri.queryParameters['event'],
          ),
        ),
      ),
      GoRoute(
        path: '/church/events/:id',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: EventScreen(eventId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/church/clips',
        pageBuilder: (context, state) => slideUpPage(
          context: context,
          state: state,
          child: DesktopFrame(
            path: '/church/clips',
            child: PageColumn(
              maxWidth: 480,
              background: Colors.black,
              child: ClipsScreen(startId: state.uri.queryParameters['clip']),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/church/community',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          maxWidth: double.infinity,
          child: const CommunityScreen(),
        ),
      ),
      GoRoute(
        path: '/church/community/:groupId',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          maxWidth: double.infinity,
          child: CommunityScreen(groupId: state.pathParameters['groupId']!),
        ),
      ),
      GoRoute(
        path: '/listen',
        pageBuilder: (context, state) {
          final q = state.uri.queryParameters;
          return slideUpPage(
            context: context,
            state: state,
            child: PageColumn(
              child: ListenScreen(
                code: (q['code'] ?? '').toUpperCase(),
                sermonTitle: q['title'],
                churchName: q['church'],
              ),
            ),
          );
        },
      ),
      GoRoute(
        path: '/concordance',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const ConcordanceScreen(),
        ),
      ),
      GoRoute(
        path: '/votd-history',
        pageBuilder: (context, state) => slideRightPage(
          context: context,
          state: state,
          child: const VotdHistoryScreen(),
        ),
      ),
    ],
  );
});
