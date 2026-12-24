/// `m:ss.t`, or `h:mm:ss` from one hour up.
String formatDuration(Duration d) {
  final tenths = d.inMilliseconds ~/ 100;
  final s = tenths ~/ 10;
  String two(int n) => n.toString().padLeft(2, '0');
  return s >= 3600
      ? '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}'
      : '${s ~/ 60}:${two(s % 60)}.${tenths % 10}';
}
