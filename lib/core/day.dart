/// Local midnight of [t].
DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// 'yyyy-MM-dd' key for [day].
String dayKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// Parses a 'yyyy-MM-dd' key into local midnight.
DateTime parseDayKey(String key) {
  final p = key.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}
