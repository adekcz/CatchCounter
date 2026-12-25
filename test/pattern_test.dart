import 'package:catch_counter/detector/juggling_detector.dart';
import 'package:catch_counter/detector/pattern_tracker.dart';
import 'package:catch_counter/detector/run_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/recordings.dart';
import 'support/synth.dart';

List<DetectedRun> detect(Synth s, {required bool uneven}) {
  final d = JugglingDetector(sampleRate: s.rate, unevenPatterns: uneven);
  return [...d.add(s.out), ...d.finish()];
}

void main() {
  for (final pattern in ['744', '534', '753', '645']) {
    test('$pattern is even enough for the main detector', () {
      final s = Synth(seconds: 21)..room(0.003);
      final catches = s.siteswap(pattern, 60, 4);
      final run = detect(s, uneven: false).single;
      expect(run.catches, closeTo(catches, 3));
      expect(run.experimental, isFalse);
    });
  }

  for (final pattern in ['423', '330']) {
    test('$pattern needs the experimental detector', () {
      final s = Synth(seconds: 21)..room(0.003);
      final catches = s.siteswap(pattern, 60, 4);
      expect(detect(s, uneven: false), isEmpty);
      final run = detect(s, uneven: true).single;
      expect(run.catches, closeTo(catches, 3));
      expect(run.experimental, isTrue);
    });
  }

  test('the experimental detector never changes what the main one finds', () {
    for (final MapEntry(key: name, value: sounds) in recordings.entries) {
      List<String> track(Tracker t) => [
        for (final (ms, loudness) in sounds)
          ...t.add(Onset(ms / 1000, 5, loudness / 1000)),
        ...t.flush(),
      ].where((r) => !r.experimental).map((r) => '$r').toList();
      expect(
        track(CombinedTracker(minCatches: 10, endGap: 1.3)),
        track(RunTracker()),
        reason: name,
      );
    }
  });
}
