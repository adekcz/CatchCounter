import 'dart:async';

import 'package:flutter/foundation.dart';

import '../detector/juggling_detector.dart';
import 'microphone.dart';
import 'run_store.dart';

enum ListenState { stopped, starting, listening, denied, failed }

/// Connects the microphone to the detector and saves finished runs.
class ListenerController extends ChangeNotifier {
  ListenerController(this._microphone, this._store);

  final Microphone _microphone;
  final RunStore _store;

  ListenState _state = ListenState.stopped;
  StreamSubscription<Uint8List>? _audio;
  JugglingDetector? _detector;
  Pcm16Decoder _decoder = Pcm16Decoder();
  double _notifiedAt = 0;

  ListenState get state => _state;
  bool get isListening => _state == ListenState.listening;

  /// The run in progress.
  DetectedRun? get current => _detector?.current;

  /// Whether something that sounds like a catch was heard just now.
  bool get hearsSomething {
    final d = _detector, last = d?.lastOnset;
    return last != null && d!.time - last.time < 0.25;
  }

  Future<void> start() async {
    if (_state == ListenState.starting || isListening) return;
    _set(ListenState.starting);
    try {
      final stream = await _microphone.start();
      if (stream == null) {
        _set(ListenState.denied);
        return;
      }
      final settings = _store.settings;
      _detector = JugglingDetector(
        sampleRate: _microphone.sampleRate,
        minCatches: settings.minCatches,
        endGap: settings.endGapSeconds,
        threshold: settings.threshold,
        unevenPatterns: settings.unevenPatterns,
      );
      _decoder = Pcm16Decoder();
      _notifiedAt = 0;
      _audio = stream.listen(
        _onAudio,
        onError: (Object e) {
          debugPrint('Microphone error: $e');
          stop(ListenState.failed);
        },
        // Only reached if the system ends the stream; stop() cancels first.
        onDone: () => stop(ListenState.failed),
      );
      _set(ListenState.listening);
    } on Object catch (e) {
      debugPrint('Could not start listening: $e');
      _set(ListenState.failed);
    }
  }

  /// Stops listening. A run in progress is saved.
  Future<void> stop([ListenState then = ListenState.stopped]) async {
    final audio = _audio, detector = _detector;
    if (audio == null || detector == null) return;
    _audio = null;
    _detector = null;
    _save(detector.finish(), detector.time);
    _set(then);
    await audio.cancel();
    try {
      await _microphone.stop();
    } on Object catch (e) {
      debugPrint('Could not stop the microphone: $e');
    }
  }

  /// Applies changed settings by starting over.
  Future<void> restart() async {
    if (!isListening) return;
    await stop();
    await start();
  }

  void _onAudio(Uint8List bytes) {
    final detector = _detector;
    if (detector == null) return;
    _save(detector.add(_decoder.decode(bytes)), detector.time);
    if (detector.time - _notifiedAt >= 0.1) {
      _notifiedAt = detector.time;
      notifyListeners();
    }
  }

  void _save(List<DetectedRun> runs, double streamTime) {
    final now = DateTime.now();
    for (final run in runs) {
      _store.addRun(
        // Relative to now, as the stream may have had gaps since it began.
        start: now.subtract(_seconds(streamTime - run.start)),
        duration: _seconds(run.duration),
        catches: run.catches,
        uncertain: run.experimental,
      );
    }
  }

  static Duration _seconds(double s) =>
      Duration(milliseconds: (s * 1000).round());

  void _set(ListenState state) {
    _state = state;
    notifyListeners();
  }
}
