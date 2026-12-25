import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:catch_counter/app/format.dart';
import 'package:catch_counter/app/listener_controller.dart';
import 'package:catch_counter/app/microphone.dart';
import 'package:catch_counter/app/run_entry.dart';
import 'package:catch_counter/app/run_store.dart';
import 'package:catch_counter/main.dart';

import 'support/synth.dart';

class FakeMicrophone implements Microphone {
  FakeMicrophone({this.allowed = true});

  final bool allowed;
  final audio = StreamController<Uint8List>(sync: true);

  @override
  int get sampleRate => 16000;
  @override
  Future<Stream<Uint8List>?> start() async => allowed ? audio.stream : null;
  @override
  Future<void> stop() async {}

  void play(Synth s, double from, double to) {
    final a = (from * s.rate).round(), b = (to * s.rate).round();
    final pcm = Int16List(b - a);
    for (var i = a; i < b; i++) {
      pcm[i - a] = (s.out[i].clamp(-1.0, 1.0) * 32767).round();
    }
    final bytes = Uint8List.sublistView(pcm);
    for (var i = 0; i < bytes.length; i += 3200) {
      audio.add(
        Uint8List.sublistView(bytes, i, (i + 3200).clamp(0, bytes.length)),
      );
    }
  }
}

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('juggle');
    file = File('${dir.path}/runs.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('formats durations', () {
    expect(formatDuration(const Duration(milliseconds: 9870)), '0:09.8');
    expect(formatDuration(const Duration(minutes: 12, seconds: 3)), '12:03.0');
    expect(formatDuration(const Duration(hours: 1, seconds: 5)), '1:00:05');
  });

  test('history survives a restart', () async {
    final store = RunStore(file);
    await store.setPattern('5 balls');
    await store.addRun(
      start: DateTime(2026, 1, 2, 3, 4),
      duration: const Duration(seconds: 30),
      catches: 150,
    );
    await store.setSettings(const DetectionSettings(minCatches: 20));

    final again = RunStore(file);
    await again.load();
    expect(again.runs.single.catches, 150);
    expect(again.runs.single.start, DateTime(2026, 1, 2, 3, 4));
    expect(again.longest('5 balls')!.duration.inSeconds, 30);
    expect(again.settings.minCatches, 20);
    expect(again.pattern, '5 balls');
  });

  test('experimental runs count as best only once confirmed', () async {
    final store = RunStore(file);
    await store.addRun(
      start: DateTime(2026),
      duration: const Duration(seconds: 30),
      catches: 100,
      uncertain: true,
    );
    expect(store.longest(''), isNull);
    final again = RunStore(file);
    await again.load();
    expect(again.runs.single.uncertain, isTrue);
    await again.update(again.runs.single.copyWith(uncertain: false));
    expect(again.longest('')!.catches, 100);
  });

  test('an unreadable history is set aside, not overwritten', () async {
    file.writeAsStringSync('{"runs": [');
    final store = RunStore(file);
    await store.load();
    await store.setPattern('x');
    expect(store.runs, isEmpty);
    final kept = dir.listSync().where((f) => f.path.contains('unreadable'));
    expect(File(kept.single.path).readAsStringSync(), '{"runs": [');
  });

  test('stopping in the middle of a run saves it', () async {
    final store = RunStore(file);
    final mic = FakeMicrophone();
    final controller = ListenerController(mic, store);
    await controller.start();
    final s = Synth(seconds: 20)..room(0.003);
    s.juggle(1, 80, 4);
    mic.play(s, 0, 11);
    expect(controller.current, isNotNull);
    await controller.stop();
    expect(store.runs.single.catches, closeTo(40, 3));
    await store.setPattern(''); // waits for pending writes
  });

  testWidgets('shows a live run, then lists it', (tester) async {
    // Real file access does not complete inside testWidgets; not needed here.
    final store = RunStore(file);
    final mic = FakeMicrophone();
    final controller = ListenerController(mic, store);
    await tester.pumpWidget(
      CatchCounterApp(store: store, controller: controller),
    );
    expect(find.text('Not listening'), findsOneWidget);

    await tester.tap(find.text('Start listening'));
    await tester.pump();
    expect(find.text('Listening for juggling'), findsOneWidget);

    final s = Synth(seconds: 20)..room(0.003);
    s.juggle(1, 50, 4);
    mic.play(s, 0, 8);
    await tester.pump();
    expect(find.textContaining('catches per second'), findsOneWidget);

    mic.play(s, 8, 20);
    await tester.pump();
    expect(find.text('Listening for juggling'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(store.runs.single.catches, closeTo(50, 3));
    expect(find.text('${store.runs.single.catches} catches'), findsOneWidget);
  });

  testWidgets('explains a refused microphone', (tester) async {
    final store = RunStore(file);
    await tester.pumpWidget(
      CatchCounterApp(
        store: store,
        controller: ListenerController(FakeMicrophone(allowed: false), store),
      ),
    );
    await tester.tap(find.text('Start listening'));
    await tester.pump();
    expect(find.textContaining('Microphone access is off'), findsOneWidget);
  });

  testWidgets('uneven patterns are off until switched on', (tester) async {
    final store = RunStore(file);
    await tester.pumpWidget(
      CatchCounterApp(
        store: store,
        controller: ListenerController(FakeMicrophone(), store),
      ),
    );
    expect(store.settings.unevenPatterns, isFalse);
    await tester.tap(find.byTooltip('Detection settings'));
    await tester.pumpAndSettle();
    final option = find.text('Uneven patterns (experimental)');
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(store.settings.unevenPatterns, isTrue);
    expect(tester.takeException(), isNull);
  });
}
