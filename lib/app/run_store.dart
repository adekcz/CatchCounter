import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'run_entry.dart';

/// Runs and settings, kept in a single JSON file on the device.
class RunStore extends ChangeNotifier {
  RunStore(this._file);

  final File _file;
  final _runs = <RunEntry>[];
  DetectionSettings _settings = const DetectionSettings();
  String _pattern = '';
  Future<void> _writing = Future.value();

  /// Set when the latest change could not be written.
  Object? saveError;

  /// Newest first.
  List<RunEntry> get runs => List.unmodifiable(_runs);
  DetectionSettings get settings => _settings;

  /// The pattern given to new runs.
  String get pattern => _pattern;

  /// Patterns used so far, most recent first.
  List<String> get patterns =>
      {for (final r in _runs) r.pattern}.where((p) => p.isNotEmpty).toList();

  RunEntry? longest(String pattern) => _runs
      .where((r) => r.pattern == pattern && !r.uncertain)
      .fold(null, (a, b) => a == null || b.duration > a.duration ? b : a);

  Future<void> load() async {
    if (!await _file.exists()) return;
    try {
      final json =
          jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      final runs = [
        for (final r in json['runs'] as List)
          RunEntry.fromJson(r as Map<String, dynamic>),
      ]..sort((a, b) => b.start.compareTo(a.start));
      _settings = DetectionSettings.fromJson(
        json['settings'] as Map<String, dynamic>,
      );
      _pattern = json['pattern'] as String;
      _runs.addAll(runs);
    } on Object catch (e) {
      // Never overwrite a history that could not be read.
      debugPrint('Could not read history: $e');
      final stamp = DateTime.now().millisecondsSinceEpoch;
      await _file.rename('${_file.path}.unreadable-$stamp');
    }
    notifyListeners();
  }

  Future<void> addRun({
    required DateTime start,
    required Duration duration,
    required int catches,
    bool uncertain = false,
  }) {
    final id = _runs.fold(0, (m, r) => math.max(m, r.id)) + 1;
    return restore(
      RunEntry(
        id: id,
        start: start,
        duration: duration,
        catches: catches,
        pattern: _pattern,
        uncertain: uncertain,
      ),
    );
  }

  /// Puts a run back that was removed.
  Future<void> restore(RunEntry run) {
    _runs
      ..add(run)
      ..sort((a, b) => b.start.compareTo(a.start));
    return _changed();
  }

  Future<void> update(RunEntry run) {
    final i = _runs.indexWhere((r) => r.id == run.id);
    if (i < 0) return Future.value();
    _runs[i] = run;
    return _changed();
  }

  Future<void> remove(RunEntry run) {
    _runs.removeWhere((r) => r.id == run.id);
    return _changed();
  }

  Future<void> setSettings(DetectionSettings value) {
    _settings = value;
    return _changed();
  }

  Future<void> setPattern(String value) {
    _pattern = value.trim();
    return _changed();
  }

  Future<void> _changed() {
    notifyListeners();
    final json = jsonEncode({
      'settings': _settings.toJson(),
      'pattern': _pattern,
      'runs': [for (final r in _runs) r.toJson()],
    });
    return _writing = _writing.then((_) => _write(json));
  }

  Future<void> _write(String json) async {
    final hadError = saveError != null;
    try {
      // Written aside and renamed, so a crash cannot leave half a file.
      final temp = File('${_file.path}.tmp');
      await temp.writeAsString(json, flush: true);
      await temp.rename(_file.path);
      saveError = null;
    } on Object catch (e) {
      debugPrint('Could not save: $e');
      saveError = e;
    }
    if (hadError != (saveError != null)) notifyListeners();
  }
}
