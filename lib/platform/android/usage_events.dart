/// One `UsageEvents.Event`; the plugin forwards only the types below.
class UsageEvent {
  static const int resumed = 1;
  static const int paused = 2;
  static const int screenNonInteractive = 16;
  static const int keyguardShown = 17;
  static const int deviceShutdown = 26;
  static const int deviceStartup = 27;

  final String packageName;
  final int type;
  final int timestampMs;

  const UsageEvent({
    required this.packageName,
    required this.type,
    required this.timestampMs,
  });
}

/// Whole foreground seconds per package within `[startMs, endMs)`.
///
/// [events] may run past [endMs] (collectDays passes one multi-day query to
/// every day); those later events are ignored, as if the query had ended at
/// [endMs].
Map<String, int> foregroundSeconds(
  List<UsageEvent> events, {
  required int startMs,
  required int endMs,
}) {
  final sorted = [...events]
    ..sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
  final totalsMs = <String, int>{};
  String? current;
  var openedAt = 0;
  var anyOpened = false;

  void credit(String pkg, int from, int to) {
    final f = from < startMs ? startMs : from;
    final t = to > endMs ? endMs : to;
    if (t > f) totalsMs[pkg] = (totalsMs[pkg] ?? 0) + (t - f);
  }

  void close(int at) {
    if (current != null) credit(current!, openedAt, at);
    current = null;
  }

  for (final ev in sorted) {
    // Otherwise a later day's PAUSED with no RESUMED before it would credit
    // this whole window, and a later startup would drop a session still open
    // at endMs.
    if (ev.timestampMs >= endMs) break;
    switch (ev.type) {
      case UsageEvent.resumed:
        if (current != ev.packageName) {
          close(ev.timestampMs);
          current = ev.packageName;
          openedAt = ev.timestampMs;
        }
        anyOpened = true;
      case UsageEvent.paused:
        if (current == ev.packageName) {
          close(ev.timestampMs);
        } else if (current == null && !anyOpened) {
          credit(ev.packageName, startMs, ev.timestampMs);
        }
        anyOpened = true;
      case UsageEvent.screenNonInteractive:
      case UsageEvent.keyguardShown:
      case UsageEvent.deviceShutdown:
        close(ev.timestampMs);
      case UsageEvent.deviceStartup:
        // Nothing survives a reboot. After a recorded shutdown this is a
        // no-op; without one (crash, battery pull) the end of the open session
        // is unknown, and closing here would credit the time the phone was
        // off, so the session is dropped instead.
        current = null;
    }
  }
  close(endMs);

  return {
    for (final entry in totalsMs.entries)
      if (entry.value ~/ 1000 > 0) entry.key: entry.value ~/ 1000,
  };
}
