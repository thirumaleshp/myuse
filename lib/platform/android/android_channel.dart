import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:myuse_usage/myuse_usage.dart';

import '../../core/day.dart';
import '../../core/models.dart';
import '../../data/local_store.dart';

/// One window's apps from the plugin's `usageByWindow`, skipping (and
/// logging) malformed entries, sorted by seconds descending.
List<AppUsage> parseWindowUsage(Object? raw) {
  if (raw is! List) {
    debugPrint('Skipping malformed window usage: $raw');
    return [];
  }
  final out = <AppUsage>[];
  for (final m in raw) {
    try {
      final e = m as Map;
      final pkg = e['pkg'] as String;
      final seconds = (e['seconds'] as num).toInt();
      if (pkg.isEmpty || seconds <= 0) continue;
      final label = e['label'];
      out.add(
        AppUsage(
          appId: pkg,
          appName: label is String && label.isNotEmpty ? label : pkg,
          seconds: seconds,
        ),
      );
    } catch (err) {
      debugPrint('Skipping malformed app usage: $err');
    }
  }
  out.sort((a, b) {
    final c = b.seconds.compareTo(a.seconds);
    return c != 0 ? c : a.appName.compareTo(b.appName);
  });
  return out;
}

class AndroidCollector {
  final MethodChannel _channel;
  final DateTime Function() _now;

  /// [now] is injectable for tests.
  AndroidCollector({MethodChannel? channel, DateTime Function()? now})
    : _channel = channel ?? const MethodChannel(myuseUsageChannel),
      _now = now ?? DateTime.now;

  Future<bool> hasPermission() async =>
      await _channel.invokeMethod<bool>('hasPermission') ?? false;

  Future<void> openPermissionSettings() =>
      _channel.invokeMethod<void>('openSettings');

  /// Per-app foreground seconds for [day], sorted by seconds descending.
  Future<List<AppUsage>> collectDay(DateTime day) async =>
      (await collectDays([day]))[dayOf(day)] ?? const [];

  /// Per-app foreground seconds for each of [days], keyed by local midnight
  /// and sorted by seconds descending.
  ///
  /// One plugin call covers every day: it queries the events for [earliest
  /// day start, min(now, latest day end)) once and cuts each day from them
  /// with its own window, so a session across midnight is split between the
  /// days. The counting itself is the plugin's UsageCounter, which the
  /// home-screen widgets share.
  Future<Map<DateTime, List<AppUsage>>> collectDays(List<DateTime> days) async {
    final now = _now();
    final result = <DateTime, List<AppUsage>>{
      for (final d in days) dayOf(d): const [],
    };
    final windows = <(DateTime, int, int)>[];
    for (final start in result.keys) {
      final nextDay = DateTime(start.year, start.month, start.day + 1);
      final end = nextDay.isBefore(now) ? nextDay : now;
      final startMs = start.millisecondsSinceEpoch;
      final endMs = end.millisecondsSinceEpoch;
      if (endMs > startMs) windows.add((start, startMs, endMs));
    }
    if (windows.isEmpty) return result;

    final raw =
        await _channel.invokeListMethod<Object?>('usageByWindow', {
          'windows': [
            for (final (_, startMs, endMs) in windows) [startMs, endMs],
          ],
        }) ??
        const [];
    for (var i = 0; i < windows.length && i < raw.length; i++) {
      result[windows[i].$1] = parseWindowUsage(raw[i]);
    }
    return result;
  }
}

/// Battery optimisation, which can delay or skip MyUse's background updates
/// (the 15-minute sync and the widget refresh).
class AndroidBattery {
  final MethodChannel _channel;

  AndroidBattery({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(myuseUsageChannel);

  /// True when MyUse is exempt, so its background updates run on time.
  Future<bool> isUnrestricted() async =>
      await _channel.invokeMethod<bool>('ignoresBatteryOptimizations') ?? false;

  /// Opens the screen where the user can exempt MyUse.
  Future<void> openSettings() =>
      _channel.invokeMethod<void>('openBatteryOptimizationSettings');
}

/// The Android `refreshLocal` for SyncService, when usage access is granted.
///
/// Today and yesterday are re-collected every time. An older day within the
/// last [days] (the worker uses 2, app open and resume 7, since Android keeps
/// about a week of events) is collected only when it isn't complete: never
/// collected, or last collected before it ended (while it was today, with no
/// refresh the day after), so its tail is missing. Android trims old events,
/// so an older day never shrinks. [now] is injectable for tests.
Future<void> Function() androidRefreshLocal(
  LocalStore store,
  AndroidCollector collector, {
  required int days,
  DateTime Function() now = DateTime.now,
}) => () async {
  if (!await collector.hasPermission()) return;
  final today = dayOf(now());
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  final complete = await store.completeDays();
  final wanted = [
    for (var i = 0; i < days; i++)
      if (DateTime(today.year, today.month, today.day - i) case final day
          when i < 2 || !complete.contains(day))
        day,
  ];
  final usage = await collector.collectDays(wanted);
  for (final day in wanted) {
    await store.replaceDay(
      day,
      usage[day] ?? const [],
      neverShrink: day.isBefore(yesterday),
      // Collected after it ended: [today] was read before collecting, so the
      // collector's window for an earlier day reached its next midnight.
      complete: day.isBefore(today),
    );
  }
};
