// Runs the detector on a recording, to check and tune it against real juggling:
//
//   ffmpeg -i video.mp4 -ac 1 -ar 16000 -c:a pcm_s16le out.wav
//   dart run tool/analyze.dart out.wav [--onsets] [--uneven]
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:catch_counter/detector/juggling_detector.dart';

void main(List<String> args) {
  final paths = args.where((a) => !a.startsWith('--')).toList();
  if (paths.length != 1) {
    stderr.writeln(
      'Usage: dart run tool/analyze.dart file.wav [--onsets] [--uneven]',
    );
    exit(64);
  }
  final (rate, pcm) = _readWav(File(paths.single).readAsBytesSync());
  final detector = JugglingDetector(
    sampleRate: rate,
    unevenPatterns: args.contains('--uneven'),
  );
  final samples = Pcm16Decoder().decode(pcm);
  final runs = <DetectedRun>[];
  Onset? seen;
  final chunk = rate ~/ 50;
  for (var i = 0; i < samples.length; i += chunk) {
    runs.addAll(
      detector.add(
        Float64List.sublistView(
          samples,
          i,
          math.min(i + chunk, samples.length),
        ),
      ),
    );
    if (args.contains('--onsets') && detector.lastOnset != seen) {
      stdout.writeln(seen = detector.lastOnset);
    }
  }
  runs.addAll(detector.finish());
  stdout.writeln('${detector.time.toStringAsFixed(1)} s of audio');
  for (final r in runs) {
    stdout.writeln(
      'start ${r.start.toStringAsFixed(1)} s, '
      'duration ${r.duration.toStringAsFixed(1)} s, '
      '${r.catches} catches (${r.heard} heard), '
      '${r.catchesPerSecond.toStringAsFixed(2)}/s, '
      '${r.experimental ? 'experimental' : 'steadiness ${r.confidence.toStringAsFixed(2)}'}',
    );
  }
  if (runs.isEmpty) stdout.writeln('No juggling found.');
}

(int, Uint8List) _readWav(Uint8List b) {
  final data = ByteData.sublistView(b);
  String tag(int at) => String.fromCharCodes(b.sublist(at, at + 4));
  if (b.length < 12 || tag(0) != 'RIFF' || tag(8) != 'WAVE') {
    throw const FormatException('Not a WAV file');
  }
  var rate = 0;
  for (var at = 12; at + 8 <= b.length;) {
    final size = data.getUint32(at + 4, Endian.little);
    if (tag(at) == 'fmt ') {
      final channels = data.getUint16(at + 10, Endian.little);
      final bits = data.getUint16(at + 22, Endian.little);
      if (channels != 1 || bits != 16) {
        throw const FormatException('Convert to mono 16-bit PCM first');
      }
      rate = data.getUint32(at + 12, Endian.little);
    } else if (tag(at) == 'data') {
      if (rate == 0) throw const FormatException('Missing format header');
      final end = math.min(at + 8 + size, b.length);
      return (rate, Uint8List.sublistView(b, at + 8, end));
    }
    at += 8 + size + (size & 1);
  }
  throw const FormatException('No audio data');
}
