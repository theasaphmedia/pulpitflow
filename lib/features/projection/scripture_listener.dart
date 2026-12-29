import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../core/constants/scripture_reference.dart';
import '../../core/constants/spoken_reference.dart';
import '../../core/full_screen.dart';

enum ListenState { needsSetup, settingUp, off, starting, listening }

/// Listens to the preacher on the media computer and picks out the
/// scriptures they mention. Everything happens on this computer: the sound is
/// turned into words here, and neither is saved or sent anywhere.
class ScriptureListener extends ChangeNotifier {
  ScriptureListener() {
    _check();
  }

  static bool get supported => FullScreen.supported;

  /// Sound to use in place of the microphone.
  @visibleForTesting
  static Stream<Uint8List> Function()? testSound;

  static const _deviceKey = 'pf_media_desk_microphone';
  static const _autoKey = 'pf_media_desk_auto_scripture';

  final _refs = SpokenReferences();
  final _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _sound;
  Isolate? _worker;

  /// Samples sent to the worker and not yet turned into words.
  int _waiting = 0;
  SendPort? _toWorker;
  ReceivePort? _fromWorker;
  Timer? _quiet;
  CancelToken? _download;
  bool _closed = false;

  ListenState state = ListenState.off;

  /// How much of the setup download is done, from 0 to 1.
  double progress = 0;

  /// The latest words heard.
  String words = '';

  /// True after several seconds with no sound at all.
  bool silent = false;

  /// True when this computer can't turn sound into words as fast as it comes.
  bool behind = false;
  String? problem;
  List<InputDevice> microphones = const [];
  String? microphone;

  /// Put scriptures up as soon as they're heard, without a click.
  bool automatic = false;

  /// Called with each scripture as it's heard.
  void Function(ScriptureRef ref)? onHeard;

  /// The passage in view, so "verse thirty" can be understood.
  set context(ScriptureRef ref) => _refs.context = ref;

  Future<void> _check() async {
    if (!supported) return;
    final prefs = await SharedPreferences.getInstance();
    automatic = prefs.getBool(_autoKey) ?? false;
    microphone = prefs.getString(_deviceKey);
    if (!await _SpeechModel.ready()) state = ListenState.needsSetup;
    _changed();
  }

  // ── Setup ─────────────────────────────────────────────────────────────────

  static String get setupSize => '${(_SpeechModel.bytes / 1000000).round()} MB';

  Future<void> setUp() async {
    if (state != ListenState.needsSetup) return;
    state = ListenState.settingUp;
    progress = 0;
    problem = null;
    _changed();
    final cancel = _download = CancelToken();
    try {
      await _SpeechModel.download(cancel, (p) {
        // Redrawing for every packet would be wasteful.
        if (p - progress < 0.01 && p < 1) return;
        progress = p;
        _changed();
      });
      state = ListenState.off;
    } catch (_) {
      state = ListenState.needsSetup;
      if (!cancel.isCancelled) {
        problem =
            'The download didn’t finish. Check the internet and try again.';
      }
    }
    _changed();
  }

  void cancelSetUp() => _download?.cancel();

  // ── Listening ─────────────────────────────────────────────────────────────

  Future<void> start() async {
    if (state != ListenState.off) return;
    state = ListenState.starting;
    problem = null;
    words = '';
    silent = behind = false;
    _waiting = 0;
    _changed();
    try {
      await _startWorker();
      final sound = testSound?.call() ?? await _openMicrophone();
      if (_closed || state != ListenState.starting) return _shutDown();
      _sound = sound.listen(
        _onSound,
        onError: (_) => _fail('The microphone stopped. Start listening again.'),
      );
      state = ListenState.listening;
      _waitForSound();
      _changed();
    } on _NoMicrophone {
      await _fail(
        'No microphone is available. Plug one in, then check Windows Settings, '
        'Privacy, Microphone.',
      );
    } catch (_) {
      await _fail('Listening didn’t start. Try again.');
    }
  }

  Future<Stream<Uint8List>> _openMicrophone() async {
    if (!await _recorder.hasPermission()) throw _NoMicrophone();
    microphones = await _recorder.listInputDevices();
    if (microphones.isEmpty) throw _NoMicrophone();
    return _recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        // A microphone that's been unplugged falls back to the usual one.
        device: microphones.where((d) => d.id == microphone).firstOrNull,
      ),
    );
  }

  void _onSound(Uint8List pcm) {
    // Copied, so the samples start on an even byte whatever the source did.
    final samples = Uint8List.fromList(
      pcm.length.isEven ? pcm : pcm.sublist(0, pcm.length - 1),
    );
    _toWorker?.send(TransferableTypedData.fromList([samples]));
    final view = Int16List.sublistView(samples);
    _waiting += view.length;
    var loudest = 0;
    for (var i = 0; i < view.length; i += 8) {
      loudest = max(loudest, view[i].abs());
    }
    if (loudest > 200) _waitForSound();
  }

  void _keepUp(int heard) {
    _waiting -= heard;
    // Shown at six seconds late, and cleared once it has caught up.
    final late = _waiting > 16000 * (behind ? 2 : 6);
    if (late == behind) return;
    behind = late;
    _changed();
  }

  void _waitForSound() {
    _quiet?.cancel();
    if (silent) {
      silent = false;
      _changed();
    }
    _quiet = Timer(const Duration(seconds: 8), () {
      silent = true;
      _changed();
    });
  }

  Future<void> _startWorker() async {
    final ready = Completer<void>();
    final port = _fromWorker = ReceivePort();
    port.listen((m) {
      switch (m) {
        case final SendPort p:
          _toWorker = p;
          if (!ready.isCompleted) ready.complete();
        case (final String text, final bool done):
          _onWords(text, done);
        case final int heard:
          _keepUp(heard);
        default:
          // An error, or the worker ending by itself.
          if (!ready.isCompleted) {
            ready.completeError(StateError('$m'));
          } else if (state == ListenState.listening) {
            _fail('Listening stopped. Start it again.');
          }
      }
    });
    _worker = await Isolate.spawn(
      _listen,
      (port.sendPort, (await _SpeechModel.folder()).path),
      onError: port.sendPort,
      onExit: port.sendPort,
    );
    await ready.future.timeout(const Duration(seconds: 90));
  }

  void _onWords(String text, bool done) {
    if (text.trim().isEmpty) return;
    words = text.toLowerCase().trim();
    for (final ref in _refs.hear(text, done: done)) {
      onHeard?.call(ref);
    }
    _changed();
  }

  Future<void> stop() async {
    if (state != ListenState.listening && state != ListenState.starting) return;
    state = ListenState.off;
    await _shutDown();
    _changed();
  }

  Future<void> _fail(String message) async {
    problem = message;
    state = ListenState.off;
    await _shutDown();
    _changed();
  }

  Future<void> _shutDown() async {
    _quiet?.cancel();
    silent = false;
    final sound = _sound;
    _sound = null;
    _fromWorker?.close();
    _fromWorker = null;
    // Asked to finish, so it gives the model's memory back.
    _toWorker == null ? _worker?.kill() : _toWorker!.send(null);
    _toWorker = null;
    _worker = null;
    await sound?.cancel();
    try {
      if (await _recorder.isRecording()) await _recorder.stop();
    } catch (_) {
      // Already stopped.
    }
  }

  // ── Choices ───────────────────────────────────────────────────────────────

  Future<void> useMicrophone(InputDevice device) async {
    microphone = device.id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_deviceKey, device.id);
    if (state == ListenState.listening) {
      await stop();
      await start();
    }
  }

  Future<void> setAutomatic(bool on) async {
    automatic = on;
    _changed();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoKey, on);
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _download?.cancel();
    _shutDown().whenComplete(_recorder.dispose);
    super.dispose();
  }
}

class _NoMicrophone implements Exception {}

// ── The speech model ────────────────────────────────────────────────────────

/// NVIDIA's Nemotron streaming recogniser for English, which runs offline.
/// Downloaded once from its publisher (NVIDIA Open Model License) and each file
/// checked against its fingerprint. Smaller ones were tried on a real sermon
/// and missed most of the references.
class _SpeechModel {
  static const _from =
      'https://huggingface.co/csukuangfj2/'
      'sherpa-onnx-nemotron-speech-streaming-en-0.6b-560ms-int8-2026-04-25/'
      'resolve/main';

  static const _files = [
    (
      name: 'encoder.int8.onnx',
      bytes: 652916849,
      sha256:
          '7d932213491ad355c6e5576705dc3494731a52af87d7a1b954559340147909d8',
    ),
    (
      name: 'decoder.int8.onnx',
      bytes: 7257753,
      sha256:
          '0be9702c2f427a2b6bb241d298e0d3836a558de1f5b9fd3018f1cce6e2b3fa98',
    ),
    (
      name: 'joiner.int8.onnx',
      bytes: 1735862,
      sha256:
          'a35eac38a22ebceb04d230ed7afe0d68f446ba6914a036b97f14fece95967e23',
    ),
    (
      name: 'tokens.txt',
      bytes: 8952,
      sha256:
          'dc0b4584ab2e4ddbf888425c076c61b736e7356a015250db7d307e6f1a8188ff',
    ),
  ];

  static int get bytes => _files.fold(0, (sum, f) => sum + f.bytes);

  static Future<Directory> folder() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/speech').create(recursive: true);
  }

  static Future<bool> ready() async {
    final dir = await folder();
    for (final f in _files) {
      final file = File('${dir.path}/${f.name}');
      if (!await file.exists() || await file.length() != f.bytes) return false;
    }
    return true;
  }

  static Future<void> download(
    CancelToken cancel,
    void Function(double) onProgress,
  ) async {
    final dir = await folder();
    final dio = Dio();
    var before = 0;
    try {
      for (final f in _files) {
        final file = File('${dir.path}/${f.name}');
        if (!await file.exists() || await file.length() != f.bytes) {
          final part = File('${file.path}.part');
          final have = await part.exists() ? await part.length() : 0;
          if (have < f.bytes) {
            // Carries on from where a broken download stopped.
            await dio.download(
              '$_from/${f.name}',
              part.path,
              cancelToken: cancel,
              deleteOnError: false,
              fileAccessMode: FileAccessMode.append,
              options: Options(
                headers: {if (have > 0) 'range': 'bytes=$have-'},
              ),
              onReceiveProgress: (got, _) =>
                  onProgress((before + have + got) / bytes),
            );
          }
          if (await _fingerprint(part.path) != f.sha256) {
            await part.delete();
            throw StateError('${f.name} arrived damaged');
          }
          await part.rename(file.path);
        }
        before += f.bytes;
      }
    } finally {
      dio.close();
    }
  }

  /// Worked out on another thread, as the biggest file takes a while.
  static Future<String> _fingerprint(String path) => Isolate.run(
    () async => '${await sha256.bind(File(path).openRead()).first}',
  );
}

/// Turns sound into words, away from the screen's own thread so the desk
/// never stutters.
void _listen((SendPort, String) setup) {
  final (out, dir) = setup;
  sherpa.initBindings();
  final recogniser = sherpa.OnlineRecognizer(
    sherpa.OnlineRecognizerConfig(
      model: sherpa.OnlineModelConfig(
        transducer: sherpa.OnlineTransducerModelConfig(
          encoder: '$dir/encoder.int8.onnx',
          decoder: '$dir/decoder.int8.onnx',
          joiner: '$dir/joiner.int8.onnx',
        ),
        tokens: '$dir/tokens.txt',
        // More than four gains nothing, and the projector needs some too.
        numThreads: (Platform.numberOfProcessors ~/ 2).clamp(2, 4),
        debug: false,
      ),
      rule2MinTrailingSilence: 1.0,
      // Only a pause ends a sentence, however long it gets.
      rule3MinUtteranceLength: 1000000,
    ),
  );
  final stream = recogniser.createStream();
  final sound = ReceivePort();
  out.send(sound.sendPort);

  var last = '';

  // How much of the text belongs to sentences already passed on.
  var told = 0;
  sound.listen((m) {
    if (m == null) {
      stream.free();
      recogniser.free();
      Isolate.exit();
    }
    final pcm = (m as TransferableTypedData).materialize().asInt16List();
    final samples = Float32List(pcm.length);
    for (var i = 0; i < pcm.length; i++) {
      samples[i] = pcm[i] / 32768;
    }
    stream.acceptWaveform(samples: samples, sampleRate: 16000);
    while (recogniser.isReady(stream)) {
      recogniser.decode(stream);
    }
    final all = recogniser.getResult(stream).text;
    final text = all.substring(min(told, all.length)).trim();
    final done = text.isNotEmpty && recogniser.isEndpoint(stream);
    if (text != last || done) out.send((text, done));
    last = done ? '' : text;
    if (done) told = all.length;
    // Starting afresh loses the next word or two, which is often the name of
    // the book. So it's only done every few minutes, to keep the text short.
    if (done && told > 6000) {
      recogniser.reset(stream);
      told = 0;
    }
    out.send(pcm.length);
  });
}
