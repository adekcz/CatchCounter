import 'package:catch_counter/detector/onset_detector.dart';
import 'package:catch_counter/detector/run_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/recordings.dart';

/// Expected values were read off the spectrograms of the recordings.
void main() {
  List<DetectedRun> track(String name) {
    final tracker = RunTracker();
    final runs = <DetectedRun>[];
    for (final (ms, loudness) in recordings[name]!) {
      runs.addAll(tracker.add(Onset(ms / 1000, 1, loudness / 1000)));
    }
    return runs..addAll(tracker.flush());
  }

  test('an attempt of about 8 catches is too short to save', () {
    expect(track('short attempt with speech'), isEmpty);
  });

  for (final (name, start, end, catches) in [
    ('clean run', 3.17, 9.3, 27),
    ('clean run with double sounds', 2.34, 13.35, 48),
    ('run ending in a loud drop', 3.5, 26.51, 98),
    ('run with speech and a loud drop', 3.32, 23.25, 87),
  ]) {
    test(name, () {
      final run = track(name).single;
      expect(run.start, closeTo(start, 0.1));
      expect(run.end, closeTo(end, 0.3));
      expect(run.catches, closeTo(catches, 1));
    });
  }
}
