import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:catch_counter/detector/juggling_detector.dart';

import 'support/synth.dart';

List<DetectedRun> detect(Synth s, {int minCatches = 10}) {
  final d = JugglingDetector(sampleRate: s.rate, minCatches: minCatches);
  final runs = <DetectedRun>[];
  for (var i = 0; i < s.out.length; i += 700) {
    runs.addAll(
      d.add(Float64List.sublistView(s.out, i, math.min(i + 700, s.out.length))),
    );
  }
  return runs..addAll(d.finish());
}

void main() {
  // Rates seen from slow 3-ball cascades up to 7 balls.
  for (final rate in [2.7, 3.5, 5.0, 6.5]) {
    for (final seed in [1, 2, 3]) {
      test('counts 100 catches at $rate/s (seed $seed)', () {
        final s = Synth(seconds: 100 / rate + 5, seed: seed)..room(0.003);
        final end = s.juggle(2, 100, rate);
        final runs = detect(s);
        expect(runs, hasLength(1));
        expect(runs.single.catches, closeTo(100, 3));
        expect(runs.single.start, closeTo(2, 0.5));
        expect(runs.single.end, closeTo(end, 0.5));
      });
    }
  }

  test('audible throws are not counted as catches', () {
    final s = Synth(seconds: 35, seed: 2)..room(0.003);
    s.juggle(2, 100, 3.5, throwLevel: 0.3);
    final runs = detect(s);
    expect(runs, hasLength(1));
    expect(runs.single.catches, closeTo(100, 3));
  });

  test('counts both hands when one is much quieter', () {
    final s = Synth(seconds: 25, seed: 3)..room(0.003);
    s.juggle(2, 100, 5, weakHand: 0.3);
    final runs = detect(s);
    expect(runs, hasLength(1));
    expect(runs.single.catches, closeTo(100, 3));
  });

  test('fills in catches that were not heard', () {
    final s = Synth(seconds: 50, seed: 4)..room(0.003);
    s.juggle(2, 200, 4.5, missing: 0.1);
    final runs = detect(s);
    expect(runs, hasLength(1));
    expect(runs.single.catches, closeTo(200, 6));
    expect(runs.single.heard, lessThan(192));
  });

  test('follows a long endurance run that slowly changes speed', () {
    final s = Synth(seconds: 260, seed: 5)..room(0.004);
    s.juggle(3, 900, 3.4, drift: 0.2);
    final runs = detect(s);
    expect(runs, hasLength(1));
    expect(runs.single.catches, closeTo(900, 15));
  });

  test('a drop ends the run and the next start is a new entry', () {
    final s = Synth(seconds: 45, seed: 6)..room(0.003);
    final a = s.juggle(2, 60, 4);
    s.drop(a + 0.4);
    final b = s.juggle(a + 4, 40, 4);
    s.drop(b + 0.35);
    final runs = detect(s);
    expect(runs, hasLength(2));
    expect(runs[0].catches, closeTo(60, 4));
    expect(runs[1].catches, closeTo(40, 4));
  });

  test('works for a quiet, distant juggler', () {
    final s = Synth(seconds: 30, seed: 7)..room(0.004);
    s.juggle(2, 80, 4, level: 0.02);
    final runs = detect(s);
    expect(runs, hasLength(1));
    expect(runs.single.catches, closeTo(80, 5));
  });

  test('short attempts are ignored', () {
    final s = Synth(seconds: 10, seed: 8)..room(0.003);
    s.juggle(2, 6, 4);
    expect(detect(s), isEmpty);
  });

  test('silence, room noise and digital silence contain no runs', () {
    expect(detect(Synth(seconds: 20)), isEmpty);
    expect(detect(Synth(seconds: 60)..room(0.02)), isEmpty);
  });

  for (final seed in [1, 2, 3, 4]) {
    test('irregular knocks are not juggling (seed $seed)', () {
      final s = Synth(seconds: 120, seed: seed)..room(0.003);
      for (var t = 1.0; t < 118; t += -0.28 * math.log(1 - s.uniform(0, 1))) {
        s.thud(t, level: s.uniform(0.03, 0.15));
      }
      expect(detect(s), isEmpty);
    });

    test('speech-like babble is not juggling (seed $seed)', () {
      final s = Synth(seconds: 120, seed: seed)
        ..room(0.003)
        ..babble(1, 118);
      expect(detect(s), isEmpty);
    });
  }

  test('footsteps are not juggling', () {
    final s = Synth(seconds: 60, seed: 9)..room(0.003);
    s.juggle(1, 110, 1.9, swing: 0, throwLevel: 0);
    expect(detect(s), isEmpty);
  });

  test('PCM decoding survives chunks split in the middle of a sample', () {
    final whole = Uint8List.fromList([0, 0x40, 0, 0xC0, 0xFF, 0x7F]);
    final d = Pcm16Decoder();
    final got = [
      ...d.decode(Uint8List.sublistView(whole, 0, 3)),
      ...d.decode(Uint8List.sublistView(whole, 3, 4)),
      ...d.decode(Uint8List.sublistView(whole, 4)),
    ];
    expect(got, [0.5, -0.5, closeTo(1, 0.001)]);
  });
}
