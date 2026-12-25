import 'dart:math' as math;
import 'dart:typed_data';

/// Builds artificial practice audio with a known number of catches.
class Synth {
  Synth({this.rate = 16000, int seed = 1, required double seconds})
    : _rnd = math.Random(seed),
      out = Float64List((seconds * rate).round());

  final int rate;
  final math.Random _rnd;
  final Float64List out;

  double gauss() =>
      math.sqrt(-2 * math.log(1 - _rnd.nextDouble())) *
      math.cos(2 * math.pi * _rnd.nextDouble());

  double uniform(double a, double b) => a + (b - a) * _rnd.nextDouble();

  /// Low-heavy room noise.
  void room(double level) {
    var low = 0.0;
    for (var i = 0; i < out.length; i++) {
      low += 0.05 * (gauss() - low);
      out[i] += level * (3 * low + 0.3 * gauss());
    }
  }

  /// A dull burst of noise, like a ball landing in a hand.
  void thud(
    double at, {
    double level = 0.1,
    double cutoff = 2000,
    double decay = 0.018,
  }) {
    final a = 1 - math.exp(-2 * math.pi * cutoff / rate);
    var y1 = 0.0, y2 = 0.0;
    final start = (at * rate).round();
    for (var i = 0; i < rate * decay * 8; i++) {
      if (start + i < 0 || start + i >= out.length) continue;
      final t = i / rate;
      y1 += a * (gauss() - y1);
      y2 += a * (y1 - y2);
      out[start + i] +=
          3 * level * y2 * math.exp(-t / decay) * math.min(1, t / 0.002);
    }
  }

  /// Juggles and returns the time of the last catch.
  double juggle(
    double from,
    int catches,
    double perSecond, {
    double jitter = 0.05,
    double swing = 0.06,
    double weakHand = 0.6,
    double missing = 0,
    double level = 0.1,
    double drift = 0,
    double throwLevel = 0.05,
    double throwPhase = 0.3,
  }) {
    var beat = from;
    var last = from;
    for (var i = 0; i < catches; i++) {
      final period = 1 / (perSecond * (1 + drift * i / catches));
      final left = i.isEven;
      last = beat + period * ((left ? 0 : swing) + jitter * gauss());
      if (i == 0 || i == catches - 1 || _rnd.nextDouble() >= missing) {
        thud(
          last,
          level: level * (left ? 1 : weakHand) * math.exp(0.25 * gauss()),
          cutoff: left ? 2200 : 1600,
          decay: uniform(0.012, 0.022),
        );
      }
      // The much quieter throw.
      thud(last + throwPhase * period, level: level * throwLevel, cutoff: 1000);
      beat += period;
    }
    return last;
  }

  /// A ball hitting the floor and bouncing out.
  void drop(double at) {
    var t = at, gap = 0.28, level = 0.4;
    for (var i = 0; i < 4; i++) {
      thud(t, level: level, cutoff: 900, decay: 0.03);
      t += gap;
      gap *= 0.6;
      level *= 0.4;
    }
  }

  /// Voiced syllables at an irregular speaking pace.
  void babble(double from, double to, {double level = 0.08}) {
    var t = from;
    while (t < to) {
      final length = uniform(0.07, 0.25);
      final pitch = uniform(100, 180);
      final formant = uniform(400, 2200);
      final start = (t * rate).round();
      for (var i = 0; i < length * rate; i++) {
        if (start + i >= out.length) break;
        final x = i / rate;
        var v = 0.0;
        for (var h = 1; h <= 16; h++) {
          final f = h * pitch;
          v +=
              math.exp(-math.pow((f - formant) / 500, 2)) *
              math.sin(2 * math.pi * f * x);
        }
        out[start + i] += level * v * math.sin(math.pi * x / length);
      }
      t +=
          length +
          (_rnd.nextDouble() < 0.15 ? uniform(0.2, 0.7) : uniform(0.01, 0.09));
    }
  }

  /// Juggles a siteswap. Held balls (2) and empty hands (0) make no sound.
  /// Returns the number of audible catches.
  int siteswap(String pattern, int beats, double perSecond) {
    var audible = 0;
    for (var beat = 0; beat < beats; beat++) {
      final n = int.parse(pattern[beat % pattern.length]);
      if (n == 0 || n == 2) continue;
      final dwell = n == 1 ? 0.75 : 1.3;
      final spread = 0.05 * (1 + 0.25 * (n - 3).abs());
      final at = beat + n - dwell + spread * gauss();
      thud(2 + at / perSecond, level: beat.isEven ? 0.1 : 0.07);
      audible++;
    }
    return audible;
  }
}
