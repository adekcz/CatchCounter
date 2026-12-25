import 'dart:typed_data';

import 'onset_detector.dart';
import 'pattern_tracker.dart';
import 'run_tracker.dart';

export 'onset_detector.dart' show Onset;
export 'run_tracker.dart' show DetectedRun;

/// Audio in, juggling runs out. Has no Flutter or platform dependencies.
class JugglingDetector {
  JugglingDetector({
    required int sampleRate,
    int minCatches = 10,
    double endGap = 1.3,
    double threshold = 0.3,
    bool unevenPatterns = false,
  }) : _onsets = OnsetDetector(sampleRate: sampleRate, threshold: threshold),
       _tracker = unevenPatterns
           ? CombinedTracker(minCatches: minCatches, endGap: endGap)
           : RunTracker(minCatches: minCatches, endGap: endGap);

  final OnsetDetector _onsets;
  final Tracker _tracker;

  /// The most recent sound that could have been a catch.
  Onset? lastOnset;

  /// Seconds of audio consumed so far.
  double get time => _onsets.time;

  /// The run in progress, if any.
  DetectedRun? get current => _tracker.current;

  /// Feeds samples in the range -1..1. Returns runs that have ended.
  List<DetectedRun> add(Float64List samples) {
    final ended = <DetectedRun>[];
    for (final onset in _onsets.add(samples)) {
      lastOnset = onset;
      ended.addAll(_tracker.add(onset));
    }
    ended.addAll(_tracker.advance(_onsets.time - _onsets.latency));
    return ended;
  }

  /// Ends the stream and returns a run that was still in progress.
  List<DetectedRun> finish() => _tracker.flush();
}

/// Decodes little-endian 16-bit PCM arriving in arbitrary chunks.
class Pcm16Decoder {
  int? _carry;

  Float64List decode(Uint8List bytes) {
    final carry = _carry;
    final offset = carry == null ? 0 : 1;
    final total = bytes.length + offset;
    final out = Float64List(total ~/ 2);
    int at(int i) => i < offset ? carry! : bytes[i - offset];
    for (var i = 0; i < out.length; i++) {
      final v = at(2 * i) | at(2 * i + 1) << 8;
      out[i] = (v < 0x8000 ? v : v - 0x10000) / 0x8000;
    }
    _carry = total.isOdd ? at(total - 1) : null;
    return out;
  }
}
