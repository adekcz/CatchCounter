import 'dart:math' as math;
import 'dart:typed_data';

/// A sudden, short sound: a candidate for a catch.
class Onset {
  const Onset(this.time, this.strength, this.loudness);

  /// Seconds since the start of the stream.
  final double time;

  /// How far the sound rises above the background, on a log scale. Typical
  /// catches are between 0.5 and 3.
  final double strength;

  /// Amplitude above the background, in arbitrary linear units.
  final double loudness;

  @override
  String toString() =>
      'Onset(${time.toStringAsFixed(3)}, ${strength.toStringAsFixed(2)})';
}

/// Turns a mono audio stream into [Onset]s.
///
/// The spectrum is split into bands, and each band is measured against its own
/// slowly adapting background level. That makes the result independent of the
/// microphone gain and deaf to steady noise such as fans. A peak in the summed
/// rise of all bands is an onset, weighted by how quickly the sound dies away
/// again: a catch is over in a few hundredths of a second, a vowel is not.
class OnsetDetector {
  OnsetDetector({required this.sampleRate, this.threshold = 0.3})
    : _hop = (sampleRate * 0.008).round(),
      _fft = _Fft(_sizeFor(sampleRate)) {
    final n = _fft.size;
    _window = Float64List(n);
    for (var i = 0; i < n; i++) {
      _window[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / n);
    }
    _ring = Float64List(n);
    const low = 200.0;
    final high = math.min(7500.0, sampleRate * 0.47);
    _edges = List.generate(_bands + 1, (b) {
      final hz = low * math.pow(high / low, b / _bands);
      return (hz * n / sampleRate).round();
    });
    for (var b = 1; b <= _bands; b++) {
      if (_edges[b] <= _edges[b - 1]) _edges[b] = _edges[b - 1] + 1;
    }
    _background = Float64List(_bands);
  }

  final int sampleRate;

  /// Minimum rise that counts as an onset. Lower is more sensitive.
  final double threshold;

  static const _bands = 20;
  static const _lag = 3; // frames compared for the rise
  static const _decayFrames = 10; // 80 ms after the peak
  static const _minSpacing = 8; // frames, 64 ms
  static const _history = 32;

  final int _hop;
  final _Fft _fft;
  late final Float64List _window;
  late final Float64List _ring;
  late final List<int> _edges;
  late final Float64List _background;

  int _samples = 0;
  int _frame = -1;
  final _levels = List.generate(_history, (_) => Float64List(_bands));
  final _flux = Float64List(_history);
  final _level = Float64List(_history);
  final _excess = Float64List(_history);
  double _fluxMean = 0;
  int _lastPeak = -1000;

  /// Seconds of audio consumed so far.
  double get time => _samples / sampleRate;

  /// Onsets are reported this long after they happen.
  double get latency => (_decayFrames + 1) * _hop / sampleRate;

  static int _sizeFor(int sampleRate) {
    var n = 64;
    while (n < sampleRate * 0.03) {
      n *= 2;
    }
    return n;
  }

  /// Feeds samples in the range -1..1 and returns onsets found meanwhile.
  List<Onset> add(Float64List samples) {
    final found = <Onset>[];
    final n = _fft.size;
    for (final s in samples) {
      _ring[_samples % n] = s;
      _samples++;
      if (_samples >= n && (_samples - n) % _hop == 0) {
        final onset = _analyseFrame();
        if (onset != null) found.add(onset);
      }
    }
    return found;
  }

  Onset? _analyseFrame() {
    final n = _fft.size;
    final start = _samples % n;
    for (var i = 0; i < n; i++) {
      _fft.re[i] = _ring[(start + i) % n] * _window[i];
      _fft.im[i] = 0;
    }
    _fft.transform();

    _frame++;
    final levels = _levels[_frame % _history];
    final before = _levels[(_frame - _lag) % _history];
    var flux = 0.0;
    var level = 0.0;
    var excess = 0.0;
    for (var b = 0; b < _bands; b++) {
      var e = 1e-9; // keeps digital silence from having infinite contrast
      for (var k = _edges[b]; k < _edges[b + 1]; k++) {
        e += _fft.re[k] * _fft.re[k] + _fft.im[k] * _fft.im[k];
      }
      e /= _edges[b + 1] - _edges[b];
      final logE = math.log(e);
      if (_frame == 0) _background[b] = logE;
      final d = logE - _background[b];
      _background[b] += d * (d < 0 ? 0.05 : 0.002);
      levels[b] = math.log(1 + math.exp(logE - _background[b]) / 4);
      level += levels[b];
      excess += math.max(0, e - math.exp(_background[b]));
      if (_frame >= _lag) flux += math.max(0, levels[b] - before[b]);
    }
    _flux[_frame % _history] = flux / _bands;
    _level[_frame % _history] = level / _bands;
    _excess[_frame % _history] = excess;
    _fluxMean += (flux / _bands - _fluxMean) * 0.01;

    return _pickPeak(_frame - _decayFrames);
  }

  Onset? _pickPeak(int f) {
    if (f < 5 || f - _lastPeak < _minSpacing) return null;
    final value = _flux[f % _history];
    if (value < threshold + _fluxMean) return null;
    for (var d = 1; d <= 5; d++) {
      if (_flux[(f - d) % _history] > value) return null;
      if (_flux[(f + d) % _history] >= value) return null;
    }
    // Level at the peak against the level about 80 ms later.
    var peak = 0.0, loudest = 1e-12;
    for (var d = 0; d <= 3; d++) {
      peak = math.max(peak, _level[(f + d) % _history]);
      loudest = math.max(loudest, _excess[(f + d) % _history]);
    }
    var tail = double.infinity;
    for (var d = 6; d <= _decayFrames; d++) {
      tail = math.min(tail, _level[(f + d) % _history]);
    }
    final decay = ((1 - tail / peak) * 1.8).clamp(0.0, 1.0);
    final strength = value * decay;
    if (strength < threshold) return null;
    _lastPeak = f;
    return Onset(
      (f * _hop + _fft.size / 2) / sampleRate,
      strength,
      math.sqrt(loudest),
    );
  }
}

/// In-place radix-2 FFT.
class _Fft {
  _Fft(this.size)
    : re = Float64List(size),
      im = Float64List(size),
      _cos = Float64List(size ~/ 2),
      _sin = Float64List(size ~/ 2) {
    for (var i = 0; i < size ~/ 2; i++) {
      _cos[i] = math.cos(2 * math.pi * i / size);
      _sin[i] = -math.sin(2 * math.pi * i / size);
    }
  }

  final int size;
  final Float64List re, im;
  final Float64List _cos, _sin;

  void transform() {
    for (var i = 1, j = 0; i < size; i++) {
      var bit = size >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final r = re[i], m = im[i];
        re[i] = re[j];
        im[i] = im[j];
        re[j] = r;
        im[j] = m;
      }
    }
    for (var len = 2; len <= size; len <<= 1) {
      final half = len >> 1, step = size ~/ len;
      for (var i = 0; i < size; i += len) {
        for (var k = 0; k < half; k++) {
          final a = i + k, b = a + half;
          final c = _cos[k * step], s = _sin[k * step];
          final r = re[b] * c - im[b] * s;
          final m = re[b] * s + im[b] * c;
          re[b] = re[a] - r;
          im[b] = im[a] - m;
          re[a] += r;
          im[a] += m;
        }
      }
    }
  }
}
