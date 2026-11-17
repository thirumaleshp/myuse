import 'package:flutter/services.dart';
import 'package:myuse_usage/myuse_usage.dart';

import '../../core/day.dart';
import '../../core/models.dart';
import '../../data/local_store.dart';
import 'usage_events.dart';

class AndroidCollector {
  final MethodChannel _channel;

  AndroidCollector({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(myuseUsageChannel);

  Future<bool> hasPermission() async =>
      await _channel.invokeMethod<bool>('hasPermission') ?? false;

  Future<void> openPermissionSettings() =>
      _channel.invokeMethod<void>('openSettings');

  /// Per-app foreground seconds for [day], sorted by seconds descending.
  Future<List<AppUsage>> collectDay(DateTime day) async {
    final start = dayOf(day);
    final nextDay = DateTime(start.year, start.month, start.day + 1);
    final now = DateTime.now();
    final end = nextDay.isBefore(now) ? nextDay : now;
    final startMs = start.millisecondsSinceEpoch;
    final endMs = end.millisecondsSinceEpoch;
    if (endMs <= startMs) return const [];

    final raw =
        await _channel.invokeListMethod<Map>('queryEvents', {
          'startMs': startMs,
          'endMs': endMs,
        }) ??
        const <Map>[];
    final events = [
      for (final m in raw)
        UsageEvent(
          packageName: m['pkg'] as String,
          type: (m['type'] as num).toInt(),
          timestampMs: (m['ts'] as num).toInt(),
        ),
    ];

    final excluded = ((await _channel.invokeListMethod<String>(
              'excludedPackages',
            )) ??
            const <String>[])
        .toSet();
    final seconds = foregroundSeconds(events, startMs: startMs, endMs: endMs)
      ..removeWhere((pkg, s) => s <= 0 || excluded.contains(pkg));
    if (seconds.isEmpty) return const [];

    final labels =
        await _channel.invokeMapMethod<String, String>('appLabels', {
          'packages': seconds.keys.toList(),
        }) ??
        const <String, String>{};

    final result = [
      for (final e in seconds.entries)
        AppUsage(
          appId: e.key,
          appName: labels[e.key] ?? e.key,
          seconds: e.value,
        ),
    ]..sort((a, b) => b.seconds.compareTo(a.seconds));
    return result;
  }
}

/// The Android `refreshLocal` for SyncService: re-collects the last [days]
/// days (today first) into [store] when usage access is granted. The worker
/// uses 2; app open and resume use 7, since Android keeps about a week of
/// events and a phone may not have synced for days.
Future<void> Function() androidRefreshLocal(
  LocalStore store,
  AndroidCollector collector, {
  required int days,
}) => () async {
  if (!await collector.hasPermission()) return;
  final today = dayOf(DateTime.now());
  for (var i = 0; i < days; i++) {
    final day = DateTime(today.year, today.month, today.day - i);
    await store.replaceDay(day, await collector.collectDay(day));
  }
};
