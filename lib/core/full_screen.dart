import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// F11 fills the screen on Windows, title bar and taskbar included, for the
/// computer that feeds the projector. F11 again or Esc brings the window back.
class FullScreen {
  static const _channel = MethodChannel('pulpitflow/window');
  static bool _on = false;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static void listen() {
    if (supported) HardwareKeyboard.instance.addHandler(_onKey);
  }

  static bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    if (e.logicalKey == LogicalKeyboardKey.f11) {
      set(!_on);
      return true;
    }
    if (_on && e.logicalKey == LogicalKeyboardKey.escape) {
      set(false);
      return true;
    }
    return false;
  }

  static Future<void> set(bool on) async {
    if (!supported) return;
    _on = on;
    await _channel.invokeMethod<void>('setFullScreen', on);
  }
}
