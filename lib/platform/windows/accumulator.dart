import '../../core/day.dart';
import '../../core/models.dart';
import 'foreground_probe.dart';

/// Turns periodic foreground samples into per-day, per-app seconds.
class UsageAccumulator {
  static const maxGap = Duration(seconds: 15);
  static const idleLimitMs = 300000;

  DateTime? _last;
  final Map<(DateTime, String), _Entry> _acc = {};

  /// Credits the time since the previous tick to [sample]'s app. The first
  /// tick only sets the baseline.
  void tick(DateTime now, ForegroundSample sample) {
    final prev = _last;
    _last = now;
    if (prev == null) return;

    final elapsed = now.difference(prev);
    if (elapsed <= Duration.zero || elapsed > maxGap) return;
    if (sample.idleMs >= idleLimitMs) return;
    // No foreground window (Winlogon desktop, UAC prompt) is not usage.
    if (sample.noForeground || sample.appId == 'lockapp.exe') return;

    final appId = sample.appId ?? 'unknown';
    final appName = sample.appId == null ? 'Other' : (sample.appName ?? appId);

    final prevDay = dayOf(prev);
    final nowDay = dayOf(now);
    if (prevDay == nowDay) {
      _add(prevDay, appId, appName, elapsed.inMilliseconds);
    } else {
      // maxGap is far below a day, so there is at most one boundary.
      final midnight = nowDay;
      _add(prevDay, appId, appName, midnight.difference(prev).inMilliseconds);
      _add(nowDay, appId, appName, now.difference(midnight).inMilliseconds);
    }
  }

  void _add(DateTime day, String appId, String appName, int ms) {
    if (ms <= 0) return;
    final e = _acc.putIfAbsent((day, appId), () => _Entry(appName));
    e.name = appName;
    e.ms += ms;
  }

  /// Returns accumulated deltas merged by (day, appId) and clears them.
  List<DayAppDelta> drain() {
    final out = <DayAppDelta>[];
    for (final kv in _acc.entries) {
      final seconds = (kv.value.ms / 1000).round();
      if (seconds <= 0) continue;
      out.add(
        DayAppDelta(
          day: kv.key.$1,
          appId: kv.key.$2,
          appName: kv.value.name,
          seconds: seconds,
        ),
      );
    }
    _acc.clear();
    return out;
  }
}

class _Entry {
  _Entry(this.name);
  String name;
  int ms = 0;
}
