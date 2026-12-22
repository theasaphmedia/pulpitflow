import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/full_screen.dart';
import '../../core/theme/app_theme.dart';
import 'screen_frame.dart';
import 'widgets/screen_view.dart';

/// The projector window: a second copy of the app that shows only what the
/// media desk sends it. The two talk inside this computer, so it keeps
/// working if the internet drops. Windows only.
class ScreenWindow extends ChangeNotifier {
  ServerSocket? _server;
  Socket? _screen;
  ScreenFrame _frame = ScreenFrame.blank;
  bool _opening = false;
  bool _closed = false;

  static bool get supported => FullScreen.supported;
  bool get isOpen => _screen != null;
  bool get isOpening => _opening;

  Future<void> open() async {
    if (!supported || isOpen || _opening) return;
    _opening = true;
    notifyListeners();
    try {
      // Only this computer can reach it, and only with the token.
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      final rand = Random.secure();
      final token = List.generate(
        24,
        (_) => rand.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      server.listen((s) => _accept(s, token));
      await Process.start(Platform.resolvedExecutable, [
        '--screen',
        '--port=${server.port}',
        '--token=$token',
      ], mode: ProcessStartMode.detached);
      Timer(const Duration(seconds: 20), () {
        if (_opening) close();
      });
    } catch (_) {
      await close();
      rethrow;
    }
  }

  void _accept(Socket s, String token) {
    s.done.ignore();
    s
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (line != token || isOpen) return s.destroy();
            _screen = s;
            _opening = false;
            _write();
            _notify();
          },
          onError: (_) => _gone(s),
          onDone: () => _gone(s),
          cancelOnError: true,
        );
  }

  void _gone(Socket s) {
    s.destroy();
    if (_screen == s) close();
  }

  void send(ScreenFrame frame) {
    _frame = frame;
    _write();
  }

  void _write() {
    try {
      _screen?.write('${_frame.encode()}\n');
    } catch (_) {
      // The window has just closed; onDone tidies up.
    }
  }

  Future<void> close() async {
    _screen?.destroy();
    _screen = null;
    _opening = false;
    final server = _server;
    _server = null;
    _notify();
    await server?.close();
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    close();
    super.dispose();
  }
}

/// Runs this copy of the app as the projector window.
Future<void> runScreenWindow(List<String> args) async {
  String arg(String name) => args
      .firstWhere((a) => a.startsWith('--$name='), orElse: () => '--$name=')
      .substring(name.length + 3);

  final frame = ValueNotifier(ScreenFrame.blank);
  try {
    final desk = await Socket.connect(
      InternetAddress.loopbackIPv4,
      int.parse(arg('port')),
    );
    desk.write('${arg('token')}\n');
    desk
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) => frame.value = ScreenFrame.decode(line),
          // The desk closed, so this window goes with it.
          onDone: () => exit(0),
          onError: (_) => exit(0),
        );
  } catch (_) {
    exit(0);
  }

  FullScreen.listen();
  final onProjector = await FullScreen.moveToProjector();
  runApp(_ScreenApp(frame: frame));
  if (onProjector) await FullScreen.set(true);
}

class _ScreenApp extends StatelessWidget {
  const _ScreenApp({required this.frame});

  final ValueListenable<ScreenFrame> frame;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: MouseRegion(
      cursor: SystemMouseCursors.none,
      child: Material(
        child: ValueListenableBuilder(
          valueListenable: frame,
          builder: (_, f, _) =>
              ScreenView(frame: f, colors: PulpitColors.of(f.theme)),
        ),
      ),
    ),
  );
}
