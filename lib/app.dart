import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pulpitflow/core/theme/app_theme.dart';
import 'package:pulpitflow/core/router/app_router.dart';
import 'package:pulpitflow/data/services/push_service.dart';
import 'package:pulpitflow/shared/state/auth_provider.dart';
import 'package:pulpitflow/shared/state/church_provider.dart';
import 'package:pulpitflow/shared/state/theme_provider.dart';

class PulpitFlowApp extends ConsumerStatefulWidget {
  const PulpitFlowApp({super.key});

  @override
  ConsumerState<PulpitFlowApp> createState() => _PulpitFlowAppState();
}

class _PulpitFlowAppState extends ConsumerState<PulpitFlowApp> {
  late final _router = ref.read(appRouterProvider);

  /// A page from a tapped notification, waiting for the app to be ready.
  String? _pending;

  @override
  void initState() {
    super.initState();
    // Whoever signs in on this phone gets their notifications on it.
    ref.listenManual(currentUserProvider.select((u) => u?.id), (_, id) {
      if (id != null) pushService.register();
    }, fireImmediately: true);
    _router.routerDelegate.addListener(_openPending);
    pushService.onTap((link, churchId) async {
      if (churchId != null) {
        await ref.read(myChurchProvider.notifier).open(churchId);
      }
      _pending = link;
      _openPending();
    });
  }

  @override
  void dispose() {
    _router.routerDelegate.removeListener(_openPending);
    super.dispose();
  }

  void _openPending() {
    final at = _router.routerDelegate.currentConfiguration.uri.path;
    if (_pending == null ||
        const {'', '/splash', '/auth', '/onboarding'}.contains(at)) {
      return;
    }
    final link = _pending!;
    _pending = null;
    // After this frame: the router may be in the middle of moving.
    WidgetsBinding.instance.addPostFrameCallback((_) => _router.push(link));
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    final pulpitTheme = ref.watch(themeProvider);
    final colors = PulpitColors.of(pulpitTheme);

    return MaterialApp.router(
      title: 'PulpitFlow',
      debugShowCheckedModeBanner: false,
      theme: colors.toThemeData(),
      routerConfig: _router,
    );
  }
}
