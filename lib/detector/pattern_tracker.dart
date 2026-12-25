import 'dart:math' as math;

import 'onset_detector.dart';
import 'run_tracker.dart';

/// Adds the runs of [PatternTracker] to those of [RunTracker], which stay exactly
/// as they are without it.
class CombinedTracker implements Tracker {
  CombinedTracker({required int minCatches, required double endGap})
    : _main = RunTracker(minCatches: minCatches, endGap: endGap),
      _extra = PatternTracker(minCatches: minCatches, endGap: endGap),
      // By then the main tracker has decided about everything before.
      _patience = 3 * endGap;

  final RunTracker _main;
  final PatternTracker _extra;
  final double _patience;
  final _found = <DetectedRun>[]; // recent runs of the main tracker
  final _waiting = <DetectedRun>[]; // runs of the other one

  @override
  DetectedRun? get current => _main.current ?? _extra.current;

  @override
  List<DetectedRun> add(Onset onset) =>
      _merge(_main.add(onset), _extra.add(onset), onset.time);

  @override
  List<DetectedRun> advance(double now) =>
      _merge(_main.advance(now), _extra.advance(now), now);

  @override
  List<DetectedRun> flush() =>
      _merge(_main.flush(), _extra.flush(), double.infinity);

  List<DetectedRun> _merge(
    List<DetectedRun> main,
    List<DetectedRun> extra,
    double now,
  ) {
    _found.addAll(main);
    _waiting.addAll(extra);
    final result = [...main];
    _waiting.removeWhere((run) {
      bool overlaps(DetectedRun r) => r.start < run.end && run.start < r.end;
      if (_found.any(overlaps)) return true;
      final active = _main.current;
      if (active != null && overlaps(active)) return false;
      if (now - run.end < _patience) return false;
      result.add(run);
      return true;
    });
    if (_waiting.isEmpty && _extra.current == null) {
      _found.removeWhere((r) => now - r.end > 60);
    }
    return result;
  }
}

/// Experimental: finds juggling with an uneven rhythm, such as siteswaps with
/// held balls or empty hands.
///
/// [RunTracker] expects a catch on every beat. This one only expects that the
/// sequence of sounds repeats itself after some time, whatever it looks like in
/// between. That is weaker evidence, so it needs more catches, and it counts
/// the catches it hears without filling in missing ones.
class PatternTracker implements Tracker {
  PatternTracker({int minCatches = 10, this.endGap = 1.3})
    : minCatches = math.max(minCatches, _window);

  final int minCatches;
  final double endGap;

  static const _window = 16; // catches examined together
  static const _precision = 0.030; // seconds
  static const _shortest = 0.30, _longest = 2.5; // repetition, in seconds

  /// How much of the sequence has to repeat to start and to continue a run.
  static const _toStart = 0.48;
  static const _toContinue = 0.33;

  /// Typical [Onset.strength] of catches near the phone. Speech, which often
  /// repeats itself by chance, rarely gets there.
  static const _sharp = 2.6;

  final _sounds = <Onset>[];
  double? _start, _end;

  @override
  DetectedRun? get current => _start == null ? null : _run();

  @override
  List<DetectedRun> add(Onset onset) {
    final ended = advance(onset.time);
    _sounds.add(onset);
    if (_start == null) {
      _sounds.removeWhere((s) => s.time < onset.time - 12);
    }
    _examine();
    return ended;
  }

  @override
  List<DetectedRun> advance(double now) {
    final end = _end;
    if (end != null) {
      final silent = now - _sounds.last.time > endGap;
      return silent || now - end > 2.5 * endGap ? _finish() : [];
    }
    if (_sounds.isNotEmpty && now - _sounds.last.time > endGap) _sounds.clear();
    return [];
  }

  @override
  List<DetectedRun> flush() => _end == null ? [] : _finish();

  List<DetectedRun> _finish() {
    final run = _run();
    _sounds.removeWhere((s) => s.time <= run.end);
    _start = _end = null;
    return [if (run.catches >= minCatches) run];
  }

  DetectedRun _run() {
    final heard = _catches(
      _sounds.where((s) => s.time >= _start! && s.time <= _end!).toList(),
    ).length;
    return DetectedRun(
      start: _start!,
      end: _end!,
      catches: heard,
      heard: heard,
      experimental: true,
    );
  }

  /// Leaves out throws, rustling and balls hitting the floor, judging by the
  /// loudness of the sounds around each one.
  static List<Onset> _catches(List<Onset> sounds) {
    final result = <Onset>[];
    for (var i = 0; i < sounds.length; i++) {
      final from = math.max(0, math.min(i - 12, sounds.length - 25));
      final near = [for (final s in sounds.skip(from).take(25)) s.loudness]
        ..sort();
      final relative = sounds[i].loudness / near[near.length * 3 ~/ 4];
      if (relative > 0.3 && relative < 7) result.add(sounds[i]);
    }
    return result;
  }

  void _examine() {
    final recent = _sounds.sublist(math.max(0, _sounds.length - 3 * _window));
    final catches = _catches(recent);
    if (catches.length < _window) return;
    final window = catches.sublist(catches.length - _window);
    final strengths = [for (final s in window) s.strength]..sort();
    if (strengths[_window ~/ 2] < _sharp) return;
    final times = [for (final s in window) s.time];
    final span = times.last - times.first;
    final density = (_window - 1) / span;
    if (density < 1.5 || density > 10) return;

    var bestShare = 0.0, bestLag = 0.0;
    for (
      var lag = _shortest;
      lag <= math.min(_longest, span * 0.6);
      lag += 0.01
    ) {
      var sum = 0.0, n = 0;
      for (final t in times) {
        if (t + lag > times.last + 2 * _precision) break;
        sum += _match(times, t + lag);
        n++;
      }
      if (n < 6) break;
      // What remains after the matches that chance alone would give.
      final chance = 1 - math.exp(-2.5 * _precision * density);
      final share = (sum / n - chance) / (1 - chance) - 0.6 / math.sqrt(n);
      if (share > bestShare) {
        bestShare = share;
        bestLag = lag;
      }
    }
    if (bestShare < (_start == null ? _toStart : _toContinue)) return;

    // The first and the last catch have to be part of the repetition.
    _start ??= times.firstWhere(
      (t) => _match(times, t + bestLag) > 0.3,
      orElse: () => times.first,
    );
    if (_match(times, times.last - bestLag) > 0.3) _end = times.last;
    _end ??= times.last;
  }

  /// 1 if there is a sound exactly at [t], falling to 0 further away.
  static double _match(List<double> times, double t) {
    var nearest = double.infinity;
    for (final s in times) {
      nearest = math.min(nearest, (s - t).abs());
    }
    return math.exp(-0.5 * math.pow(nearest / _precision, 2));
  }
}
