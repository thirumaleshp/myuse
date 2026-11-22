import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/day.dart';
import '../core/models.dart';
import '../core/summary.dart';

/// Builds the JSON snapshot (schema v1) that the Android widgets read.
class WidgetSnapshot {
  static const Map<String, dynamic> signedOut = {'v': 1, 'signedOut': true};

  static const int _topN = 5;
  static const int _weekDays = 7;

  static Map<String, dynamic> build({
    required List<DeviceInfo> devices,
    required List<UsageRow> rows,
    required DateTime now,
  }) {
    final today = dayOf(now.toLocal());
    final from = DateTime(today.year, today.month, today.day - (_weekDays - 1));
    final week = summarize(rows, devices, from: from, to: today);
    final todaySummary = summarize(rows, devices, from: today, to: today);

    final byDevice = <String, List<Map<String, dynamic>>>{
      for (final d in devices) d.id: <Map<String, dynamic>>[],
    };
    for (final a in todaySummary.topApps) {
      final list = byDevice.putIfAbsent(a.deviceId, () => []);
      if (list.length < _topN) {
        list.add({'appName': a.appName, 'seconds': a.seconds});
      }
    }

    return {
      'v': 1,
      'generatedAt': now.toUtc().toIso8601String(),
      'day': dayKey(today),
      'devices': [
        for (final d in devices)
          {
            'id': d.id,
            'name': d.name,
            'platform': d.platform,
            'todaySeconds': todaySummary.secondsByDevice[d.id] ?? 0,
            'lastSeenAt': d.lastSeenAt?.toUtc().toIso8601String(),
          },
      ],
      'week': [
        for (var i = 0; i < _weekDays; i++)
          () {
            final day = DateTime(from.year, from.month, from.day + i);
            final m = week.secondsByDayByDevice[day] ?? const <String, int>{};
            return {
              'day': dayKey(day),
              'byDevice': {for (final d in devices) d.id: m[d.id] ?? 0},
            };
          }(),
      ],
      'topAppsAll': [
        for (final a in todaySummary.topApps.take(_topN))
          {
            'deviceId': a.deviceId,
            'platform': a.platform,
            'appName': a.appName,
            'seconds': a.seconds,
          },
      ],
      'topAppsByDevice': byDevice,
    };
  }

  /// Offline fallback: replaces only [deviceId]'s numbers in [previous] with
  /// its local totals. Returns a new map; [previous] is never mutated. A
  /// signed-out or unparseable [previous] is returned unchanged.
  static Map<String, dynamic> withLocalTotals(
    Map<String, dynamic> previous, {
    required String deviceId,
    required List<AppUsage> localToday,
    required DateTime now,
  }) {
    try {
      return _withLocalTotals(
        previous,
        deviceId: deviceId,
        localToday: localToday,
        now: now,
      );
    } catch (e) {
      debugPrint('Previous widget snapshot is malformed; kept as is: $e');
      return previous;
    }
  }

  static Map<String, dynamic> _withLocalTotals(
    Map<String, dynamic> previous, {
    required String deviceId,
    required List<AppUsage> localToday,
    required DateTime now,
  }) {
    if (previous['signedOut'] == true || previous['v'] != 1) return previous;
    final snap = jsonDecode(jsonEncode(previous)) as Map<String, dynamic>;
    parseDayKey(snap['day'] as String);
    final known = snap['devices'] as List;
    if (!known.any((d) => (d as Map)['id'] == deviceId)) return previous;
    for (final d in known) {
      (d as Map)['id'] as String;
      d['platform'] as String;
    }
    for (final e in snap['week'] as List) {
      (e as Map)['day'] as String;
      e['byDevice'] as Map;
    }
    (snap['topAppsByDevice'] as Map).cast<String, dynamic>();

    final today = dayOf(now.toLocal());
    final todayKey = dayKey(today);
    final devices = (snap['devices'] as List).cast<Map<String, dynamic>>();
    final byDevice = (snap['topAppsByDevice'] as Map).cast<String, dynamic>();
    final newDay = snap['day'] != todayKey;

    if (newDay) {
      for (final d in devices) {
        d['todaySeconds'] = 0;
      }
      for (final id in byDevice.keys.toList()) {
        byDevice[id] = <Map<String, dynamic>>[];
      }
      final oldWeek = {
        for (final e in (snap['week'] as List).cast<Map<String, dynamic>>())
          e['day'] as String: e,
      };
      snap['week'] = [
        for (var i = _weekDays - 1; i >= 0; i--)
          () {
            final key = dayKey(
              DateTime(today.year, today.month, today.day - i),
            );
            return oldWeek[key] ??
                {
                  'day': key,
                  'byDevice': {for (final d in devices) d['id'] as String: 0},
                };
          }(),
      ];
      snap['day'] = todayKey;
    }

    final total = localToday.fold<int>(0, (s, a) => s + a.seconds);
    for (final d in devices) {
      if (d['id'] == deviceId) d['todaySeconds'] = total;
    }
    final todayEntry = (snap['week'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((e) => e['day'] == todayKey, orElse: () => {});
    if (todayEntry.isNotEmpty) {
      (todayEntry['byDevice'] as Map)[deviceId] = total;
    }

    final sorted = [...localToday]
      ..sort((a, b) {
        final c = b.seconds.compareTo(a.seconds);
        return c != 0 ? c : a.appName.compareTo(b.appName);
      });
    byDevice[deviceId] = [
      for (final a in sorted.take(_topN))
        {'appName': a.appName, 'seconds': a.seconds},
    ];

    final platformById = {
      for (final d in devices) d['id'] as String: d['platform'] as String,
    };
    final all =
        <Map<String, dynamic>>[
          for (final e in byDevice.entries)
            for (final a in (e.value as List).cast<Map<String, dynamic>>())
              {
                'deviceId': e.key,
                'platform': platformById[e.key] ?? 'unknown',
                'appName': a['appName'],
                'seconds': a['seconds'],
              },
        ]..sort((a, b) {
          final c = (b['seconds'] as int).compareTo(a['seconds'] as int);
          if (c != 0) return c;
          final n = (a['appName'] as String).compareTo(b['appName'] as String);
          return n != 0
              ? n
              : (a['deviceId'] as String).compareTo(b['deviceId'] as String);
        });
    snap['topAppsAll'] = all.take(_topN).toList();
    return snap;
  }
}
