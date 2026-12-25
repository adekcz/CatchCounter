/// A saved run.
class RunEntry {
  const RunEntry({
    required this.id,
    required this.start,
    required this.duration,
    required this.catches,
    this.pattern = '',
    this.uncertain = false,
  });

  final int id;
  final DateTime start;
  final Duration duration;
  final int catches;

  /// What was being juggled, in the user's words, e.g. "5 balls".
  final String pattern;

  /// Found by the experimental detector and not confirmed by the user yet.
  final bool uncertain;

  double get catchesPerSecond => duration.inMilliseconds == 0
      ? 0
      : (catches - 1) * 1000 / duration.inMilliseconds;

  RunEntry copyWith({int? catches, String? pattern, bool? uncertain}) =>
      RunEntry(
        id: id,
        start: start,
        duration: duration,
        catches: catches ?? this.catches,
        pattern: pattern ?? this.pattern,
        uncertain: uncertain ?? this.uncertain,
      );

  Map<String, Object> toJson() => {
    'id': id,
    'start': start.toUtc().toIso8601String(),
    'durationMs': duration.inMilliseconds,
    'catches': catches,
    'pattern': pattern,
    'uncertain': uncertain,
  };

  factory RunEntry.fromJson(Map<String, dynamic> json) => RunEntry(
    id: json['id'] as int,
    start: DateTime.parse(json['start'] as String).toLocal(),
    duration: Duration(milliseconds: json['durationMs'] as int),
    catches: json['catches'] as int,
    pattern: json['pattern'] as String? ?? '',
    uncertain: json['uncertain'] as bool? ?? false,
  );
}

class DetectionSettings {
  const DetectionSettings({
    this.minCatches = 10,
    this.endGapSeconds = 1.3,
    this.threshold = 0.3,
    this.unevenPatterns = false,
  });

  final int minCatches;
  final double endGapSeconds;
  final double threshold;

  /// Also use the experimental detector for patterns with an uneven rhythm.
  final bool unevenPatterns;

  DetectionSettings copyWith({
    int? minCatches,
    double? endGapSeconds,
    double? threshold,
    bool? unevenPatterns,
  }) => DetectionSettings(
    minCatches: minCatches ?? this.minCatches,
    endGapSeconds: endGapSeconds ?? this.endGapSeconds,
    threshold: threshold ?? this.threshold,
    unevenPatterns: unevenPatterns ?? this.unevenPatterns,
  );

  Map<String, Object> toJson() => {
    'minCatches': minCatches,
    'endGapSeconds': endGapSeconds,
    'threshold': threshold,
    'unevenPatterns': unevenPatterns,
  };

  factory DetectionSettings.fromJson(Map<String, dynamic> json) =>
      DetectionSettings(
        minCatches: json['minCatches'] as int,
        endGapSeconds: (json['endGapSeconds'] as num).toDouble(),
        threshold: (json['threshold'] as num).toDouble(),
        unevenPatterns: json['unevenPatterns'] as bool? ?? false,
      );
}
