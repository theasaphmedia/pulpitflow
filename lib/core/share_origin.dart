import 'dart:ui';

/// Where the share sheet points on iPad, which refuses to open it without a
/// position: the lower middle of the window. Other platforms ignore this.
Rect shareOrigin() {
  final view = PlatformDispatcher.instance.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  return Rect.fromCenter(
    center: Offset(size.width / 2, size.height * 0.75),
    width: 2,
    height: 2,
  );
}
