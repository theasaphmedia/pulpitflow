import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/desktop_frame.dart';
import '../../shared/widgets/wide_layout.dart';

/// Fade + scale — default for most screens.
CustomTransitionPage<T> fadeScalePage<T>({
  required BuildContext context,
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut);
      final scale = Tween<double>(
        begin: 0.94,
        end: 1.0,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: fade,
        child: ScaleTransition(scale: scale, child: child),
      );
    },
  );
}

/// Slide up — for full-screen modals (preaching, bible reader).
CustomTransitionPage<T> slideUpPage<T>({
  required BuildContext context,
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 400),
    reverseTransitionDuration: const Duration(milliseconds: 300),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final slide = Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
      final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut);
      return FadeTransition(
        opacity: fade,
        child: SlideTransition(position: slide, child: child),
      );
    },
  );
}

/// Slide right — for drill-down navigation (list → detail). On wide windows
/// the page keeps to a readable column.
///
/// [maxWidth] is for pages with a desktop layout of their own; [menu] is off
/// for the sermon editor, which wants the whole window.
CustomTransitionPage<T> slideRightPage<T>({
  required BuildContext context,
  required GoRouterState state,
  required Widget child,
  double maxWidth = 760,
  bool menu = true,
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: menu
        ? DesktopFrame(
            path: state.uri.path,
            child: PageColumn(maxWidth: maxWidth, child: child),
          )
        : child,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 250),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      // On desktop the menu stays put, so pages fade in beside it rather
      // than sliding the whole window across.
      if (MediaQuery.sizeOf(context).width >= kWideLayout) {
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        );
      }
      final slide = Tween<Offset>(
        begin: const Offset(1.0, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
      // Secondary — outgoing screen slides slightly left
      final secondarySlide =
          Tween<Offset>(
            begin: Offset.zero,
            end: const Offset(-0.15, 0),
          ).animate(
            CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeIn),
          );
      return SlideTransition(
        position: secondarySlide,
        child: SlideTransition(position: slide, child: child),
      );
    },
  );
}
