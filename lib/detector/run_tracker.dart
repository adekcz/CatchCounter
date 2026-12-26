import 'dart:math' as math;

import 'onset_detector.dart';

/// One uninterrupted stretch of juggling. Times are in stream seconds.
class DetectedRun {
  const DetectedRun({
    required this.start,
    required this.end,
    required this.catches,
    required this.heard,
    this.confidence = 1,
    this.experimental = false,
  });

  /// First and last catch.
  final double start, end;

  /// Catches including ones that were not heard but must have happened for the
  /// rhythm to continue.
  final int catches;

  /// Catches that were actually heard.
  final int heard;

  /// How steady the rhythm was, at most 1.
  final double confidence;

  /// Found by the less certain detector for uneven patterns.
  final bool experimental;

  double get duration => end - start;
  double get catchesPerSecond => duration > 0 ? (catches - 1) / duration : 0;

  @override
  String toString() =>
      'DetectedRun(${start.toStringAsFixed(2)}-${end.toStringAsFixed(2)}, '
      '$catches catches, $heard heard)';
}

/// Turns a sequence of onsets into runs.
abstract interface class Tracker {
  /// The run in progress, once it is convincing enough to show.
  DetectedRun? get current;

  /// Adds an onset. Returns runs that ended because of it.
  List<DetectedRun> add(Onset onset);

  /// Tells the tracker that [now] has been reached without further onsets.
  List<DetectedRun> advance(double now);

  /// Ends the stream.
  List<DetectedRun> flush();
}

/// Finds steady rhythms in a sequence of onsets.
///
/// Many hypotheses ("this onset continues that rhythm") are followed at once.
/// Each onset that lands on the beat raises a hypothesis' score; bad timing,
/// missed beats and unexplained sounds in between lower it. A run ends at the
/// point where the score was highest, so the clatter of a drop or talking right
/// after it is not counted.
class RunTracker implements Tracker {
  RunTracker({this.minCatches = 10, this.endGap = 1.3});

  /// Shorter runs are discarded.
  final int minCatches;

  /// Silence, in seconds, that ends a run.
  final double endGap;

  // 2.2 to 10 catches per second. Walking (about 2 steps/s) stays outside.
  static const _minPeriod = 0.10, _maxPeriod = 0.45;
  static const _maxMissed = 4;
  static const _beam = 80;
  static const _giveUp = 4.5;
  static const _liveScore = 4.0;

  /// Loudness, relative to the louder hand, that still counts fully.
  static const _loud = 0.25;

  /// Loudness, relative to the louder hand, above which a sound is not a catch
  /// but a ball hitting the floor. Those were 13 to 36 times as loud as catches
  /// in real recordings, while catches stayed below 4.
  static const _bang = 7.0;

  final _recent = <Onset>[];
  var _nodes = <_Node>[];
  _Node? _leader;

  @override
  DetectedRun? get current {
    final best = _leader?.best;
    if (best == null || best.score < _liveScore || !_steady(best)) return null;
    return best.toRun();
  }

  @override
  List<DetectedRun> add(Onset onset) {
    final ended = advance(onset.time);
    ended.addAll(_extend(onset));
    return ended;
  }

  @override
  List<DetectedRun> advance(double now) {
    final best = _leader?.best;
    if (best == null || now - best.time <= endGap) return [];
    // A few untidy catches are not the end while the rhythm still goes on.
    final goesOn =
        now - best.time <= 2.5 * endGap &&
        _nodes.any(
          (n) =>
              n.best == best &&
              n != best &&
              now - n.time <= (_maxMissed + 1.5) * n.period,
        );
    if (!goesOn) return _finish();
    return [];
  }

  @override
  List<DetectedRun> flush() {
    final ended = <DetectedRun>[];
    while (_leader != null) {
      ended.addAll(_finish());
    }
    return ended;
  }

  List<DetectedRun> _extend(Onset o) {
    final fresh = <_Node>[];
    for (final node in _nodes) {
      final next = _continue(node, o);
      if (next != null) fresh.add(next);
    }
    for (final from in _recent) {
      final dt = o.time - from.time;
      if (dt >= _minPeriod && dt <= _maxPeriod) fresh.add(_Node.pair(from, o));
    }
    _recent.add(o);

    _nodes
      ..addAll(fresh)
      ..removeWhere(
        (n) =>
            o.time - n.time > (_maxMissed + 1.5) * n.period ||
            n.score < n.best.score - _giveUp,
      )
      ..sort((a, b) => b.score.compareTo(a.score));
    // Paths that reached the same onset at nearly the same tempo have the same
    // future, so only the best of them is worth following.
    final seen = <(double, int)>{};
    _nodes = _nodes
        .where((n) => seen.add((n.time, (math.log(n.period) / 0.05).round())))
        .take(_beam)
        .toList();

    var leader = _leader;
    for (final n in _nodes) {
      if (leader == null || n.best.score > leader.best.score) leader = n;
    }
    _leader = leader;
    final keepFrom = leader == null ? o.time - 1 : leader.best.time - 0.001;
    _recent.removeWhere((r) => r.time < math.min(keepFrom, o.time - 1));

    return [];
  }

  List<DetectedRun> _finish() {
    final best = _leader!.best;
    final valid = best.catches >= minCatches && _steady(best);
    var later = _recent.where((r) => r.time > best.time + 0.001).toList();
    final slow = valid ? _slowFinish(best, later) : const <Onset>[];
    if (slow.isNotEmpty) {
      later = later.where((r) => r.time > slow.last.time).toList();
    }
    _leader = null;
    _nodes = [];
    _recent.clear();
    final ended = <DetectedRun>[if (valid) best.toRun(slow)];
    // Whatever came after the end may already be the start of the next run.
    for (final o in later) {
      ended.addAll(add(o));
    }
    return ended;
  }

  /// The last few catches, which often come more slowly than the rhythm allows
  /// because no further throws depend on them.
  static List<Onset> _slowFinish(_Node end, List<Onset> later) {
    final result = <Onset>[];
    var last = end.time;
    for (final o in later) {
      final relative = o.loudness / end.loudness;
      final beats = (o.time - last) / end.period;
      if (result.length == 3 || beats > 1.45 || relative > _bang) break;
      if (beats < 0.7 || relative < 0.4) continue;
      result.add(o);
      last = o.time;
    }
    return result;
  }

  /// Speech can keep a beat for a few seconds by chance, so the shorter the
  /// run, the steadier it has to be.
  bool _steady(_Node n) =>
      n.score >= 0.4 * n.catches + 3.2 && n.heard >= 0.6 * n.catches;

  static const _openingLength = 9;

  /// How many sounds before the first catch were taken into the rhythm, such as
  /// a rustle while getting ready. They are much quieter than what the same
  /// hand, so every second catch, does afterwards.
  static int _falseStart(List<_Sound> opening) {
    var n = 0;
    while (n < 3) {
      final sameHand = [
        for (var i = n + 2; i < opening.length; i += 2) opening[i].loudness,
      ]..sort();
      final usual = sameHand[sameHand.length ~/ 3];
      if (opening[n].loudness >= 0.4 * usual) break;
      n++;
    }
    return n;
  }

  _Node? _continue(_Node n, Onset o) {
    final dt = o.time - n.time;
    if (dt < 0.6 * n.period || dt > endGap) return null;
    final k = (dt / n.period).round().clamp(1, _maxMissed + 1);
    final expected = k * n.period;
    // The hands rarely alternate evenly, so single gaps are judged leniently
    // and a gap plus the one before it (same hand to same hand) strictly.
    final single = (dt - expected) / n.period;
    if (single.abs() > 0.45) return null;
    final pair = (dt + n.gap - expected - n.gapBeats * n.period) / n.period;
    // Patterns such as 441 repeat every three beats instead of two.
    final triple =
        pair + (n.previousGap - n.previousGapBeats * n.period) / n.period;
    final rhythm = math.min(
      math.pow(pair / 0.3, 2),
      math.pow(triple / 0.3, 2) + 0.2,
    );
    final cost = 0.4 * math.pow(single / 0.3, 2) + 0.6 * rhythm;

    var skipped = 0.0;
    for (final r in _recent.reversed) {
      if (r.time <= n.time) break;
      final relative = r.loudness / n.loudness;
      // A dropped ball nearly always ends the run, so it takes a few good
      // catches afterwards to believe that this one went on.
      skipped += relative > _bang ? 4 : math.min(1, relative);
    }
    // Throws can be audible too, but much quieter than catches. Beats that are
    // too quiet count against a rhythm, or every throw would become a catch.
    final relative = o.loudness / n.loudness;
    final hit = relative > _bang
        ? -1.0
        : (1 + math.log(relative / _loud) / math.ln2).clamp(-1.0, 1.0);
    final gain = hit - cost - 0.8 * (k - 1) - 0.5 * skipped;

    final beats = k + n.gapBeats;
    final observed = (dt + n.gap) / beats;
    final rate = math.max(0.15, 1 / n.heard);
    final period = (n.period + rate * (observed - n.period)).clamp(
      _minPeriod,
      _maxPeriod,
    );
    final opening = n.opening == null
        ? null
        : [...n.opening!, (time: o.time, loudness: o.loudness, beats: k)];
    var startTime = n.startTime;
    var early = 0;
    if (opening != null && opening.length == _openingLength) {
      early = _falseStart(opening);
      startTime = opening[early].time;
    }
    var earlyBeats = 0;
    for (var i = 1; i <= early; i++) {
      earlyBeats += opening![i].beats;
    }
    return _Node(
      startTime: startTime,
      opening: opening?.length == _openingLength ? null : opening,
      time: o.time,
      period: period,
      loudness:
          n.loudness +
          0.15 * (math.max(o.loudness, n.lastLoudness) - n.loudness),
      lastLoudness: o.loudness,
      gap: dt,
      gapBeats: k,
      previousGap: n.gap,
      previousGapBeats: n.gapBeats,
      sinceMissed: k == 1 ? n.sinceMissed + 1 : 0,
      score: n.score + gain,
      catches: n.catches + k - earlyBeats,
      heard: n.heard + 1 - early,
      previousBest: n.best,
    );
  }
}

typedef _Sound = ({double time, double loudness, int beats});

class _Node {
  _Node({
    required this.startTime,
    required this.opening,
    required this.time,
    required this.period,
    required this.loudness,
    required this.lastLoudness,
    required this.gap,
    required this.gapBeats,
    required this.previousGap,
    required this.previousGapBeats,
    required this.sinceMissed,
    required this.score,
    required this.catches,
    required this.heard,
    _Node? previousBest,
  }) {
    // A run does not end with an unheard catch. Putting the balls down shortly
    // after the last catch would look like that.
    final canEnd = sinceMissed >= 2 && score > (previousBest?.score ?? 0);
    best = canEnd || previousBest == null ? this : previousBest;
  }

  _Node.pair(Onset a, Onset b)
    : this(
        startTime: a.time,
        opening: [
          (time: a.time, loudness: a.loudness, beats: 1),
          (time: b.time, loudness: b.loudness, beats: 1),
        ],
        time: b.time,
        period: b.time - a.time,
        loudness: math.max(a.loudness, b.loudness),
        lastLoudness: b.loudness,
        gap: b.time - a.time,
        gapBeats: 1,
        previousGap: b.time - a.time,
        previousGapBeats: 1,
        sinceMissed: 2,
        score: 1,
        catches: 2,
        heard: 2,
      );

  final double startTime, time, period;

  /// The first sounds, until there are enough to tell where the run began.
  final List<_Sound>? opening;

  /// Typical loudness of the louder hand, and that of the latest catch.
  final double loudness, lastLoudness;

  /// Time and beats between the previous onset and this one.
  final double gap;
  final int gapBeats;

  /// The same for the onset before.
  final double previousGap;
  final int previousGapBeats;

  /// Catches heard in a row since the last unheard one.
  final int sinceMissed;
  final double score;
  final int catches, heard;

  /// The highest-scoring node on the path up to here.
  late final _Node best;

  DetectedRun toRun([List<Onset> extra = const []]) => DetectedRun(
    start: startTime,
    end: extra.isEmpty ? time : extra.last.time,
    catches: catches + extra.length,
    heard: heard + extra.length,
    confidence: score / catches,
  );
}
