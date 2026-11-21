import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:myuse_usage/myuse_usage.dart';

import '../../core/day.dart';
import '../../core/models.dart';
import '../../data/local_store.dart';
import 'usage_events.dart';

/// Maps platform-channel event maps, skipping (and logging) malformed ones.
List<UsageEvent> parseUsageEvents(Iterable<Object?> raw) {
  final out = <UsageEvent>[];
  for (final m in raw) {
    try {
      final e = m as Map;
      out.add(
        UsageEvent(
          packageName: e['pkg'] as String,
          type: (e['type'] as num).toInt(),
          timestampMs: (e['ts'] as num).toInt(),
        ),
      );
    } catch (err) {
      debugPrint('Skipping malformed usage event: $err');
    }
  }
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
  /// One `queryEvents` covers [earliest day start, min(now, latest day end));
  /// each day is then cut from those events with its own window, so a session
  /// across midnight is split between the days. `excludedPackages` and
  /// `appLabels` (for the union of packages) are fetched once.
  Future<Map<DateTime, List<AppUsage>>> collectDays(List<DateTime> days) async {
    final now = _now();
    final result = <DateTime, List<AppUsage>>{
      for (final d in days) dayOf(d): const [],
    };
    final windows = <DateTime, (int, int)>{};
    for (final start in result.keys) {
      final nextDay = DateTime(start.year, start.month, start.day + 1);
      final end = nextDay.isBefore(now) ? nextDay : now;
      final startMs = start.millisecondsSinceEpoch;
      final endMs = end.millisecondsSinceEpoch;
      if (endMs > startMs) windows[start] = (startMs, endMs);
    }
    if (windows.isEmpty) return result;

    final raw =
        await _channel.invokeListMethod<Object?>('queryEvents', {
          'startMs': windows.values.map((w) => w.$1).reduce(math.min),
          'endMs': windows.values.map((w) => w.$2).reduce(math.max),
        }) ??
        const [];
    final events = parseUsageEvents(raw);
    final excluded = await _excludedPackages();

    final secondsByDay = <DateTime, Map<String, int>>{
      for (final MapEntry(key: day, value: (startMs, endMs)) in windows.entries)
        day: foregroundSeconds(events, startMs: startMs, endMs: endMs)
          ..removeWhere((pkg, s) => s <= 0 || excluded.contains(pkg)),
    };
    final packages = {for (final s in secondsByDay.values) ...s.keys};
    if (packages.isEmpty) return result;
    final labels = await _appLabels(packages.toList());

    for (final MapEntry(key: day, value: seconds) in secondsByDay.entries) {
      result[day] = [
        for (final e in seconds.entries)
          AppUsage(
            appId: e.key,
            appName: labels[e.key] ?? e.key,
            seconds: e.value,
          ),
      ]..sort((a, b) => b.seconds.compareTo(a.seconds));
    }
    return result;
  }


  Future<Set<String>> _excludedPackages() async {
    final raw =
        await _channel.invokeListMethod<Object?>('excludedPackages') ??
        const [];
    return raw.whereType<String>().toSet();
  }

  Future<Map<String, String>> _appLabels(List<String> packages) async {
    final raw =
        await _channel.invokeMapMethod<Object?, Object?>('appLabels', {
          'packages': packages,
        }) ??
        const {};
    return {
      for (final MapEntry(:key, :value) in raw.entries)
        if (key is String && value is String) key: value,
    };
  }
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
