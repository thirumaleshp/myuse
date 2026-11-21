import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/day.dart';
import '../core/log.dart';
import '../core/models.dart';
import '../core/summary.dart';
import '../data/sync_repository.dart';
import 'providers.dart';

enum DashRange { today, week }

/// What the dashboard needs from the cloud; tests override it with fake data.
abstract class DashboardSource {
  /// Reads straight from a [SyncRepository] (used by the background worker).
  factory DashboardSource.fromRepo(SyncRepository repo) = _DirectSource;

  Future<List<DeviceInfo>> fetchDevices();
  Future<List<UsageRow>> fetchRows(DateTime from, DateTime to);
}

final dashboardSourceProvider = Provider<DashboardSource>(
  (ref) => _RepoSource(ref),
);

class _DirectSource implements DashboardSource {
  final SyncRepository _repo;
  _DirectSource(this._repo);

  @override
  Future<List<DeviceInfo>> fetchDevices() => _repo.fetchDevices();

  @override
  Future<List<UsageRow>> fetchRows(DateTime from, DateTime to) =>
      _repo.fetchRows(from, to);
}

class _RepoSource implements DashboardSource {
  final Ref _ref;
  _RepoSource(this._ref);

  @override
  Future<List<DeviceInfo>> fetchDevices() =>
      _ref.read(syncRepositoryProvider).fetchDevices();

  @override
  Future<List<UsageRow>> fetchRows(DateTime from, DateTime to) =>
      _ref.read(syncRepositoryProvider).fetchRows(from, to);
}

class DashboardData {
  final DashRange range;
  final DateTime from;
  final DateTime to;
  final List<DeviceInfo> devices;
  final List<UsageRow> rows;

  /// True when the cloud fetch failed and cached data is shown.
  final bool offline;

  const DashboardData({
    required this.range,
    required this.from,
    required this.to,
    required this.devices,
    required this.rows,
    required this.offline,
  });

  DashboardSummary get summary => summarize(rows, devices, from: from, to: to);
}

/// Devices and the last 7 days of rows, fetched once and shared by both
/// dashboard ranges and the widget snapshot.
class WeekData {
  /// The inclusive range: 6 days ago through [to] (today when fetched).
  final DateTime from;
  final DateTime to;
  final List<DeviceInfo> devices;
  final List<UsageRow> rows;

  /// True when the cloud fetch failed and cached data is shown.
  final bool offline;

  const WeekData({
    required this.from,
    required this.to,
    required this.devices,
    required this.rows,
    required this.offline,
  });

  /// The dashboard view of [range]: the whole week, or its last day.
  DashboardData forRange(DashRange range) {
    final start = range == DashRange.week ? from : to;
    return DashboardData(
      range: range,
      from: start,
      to: to,
      devices: devices,
      rows: [
        for (final r in rows)
          if (!dayOf(r.day).isBefore(start) && !dayOf(r.day).isAfter(to)) r,
      ],
      offline: offline,
    );
  }
}

/// Inclusive day range: today, or the last 7 days including today.
(DateTime, DateTime) rangeBounds(DashRange range, DateTime now) {
  final today = dayOf(now);
  final from = range == DashRange.today
      ? today
      : DateTime(today.year, today.month, today.day - 6);
  return (from, today);
}

const _cacheKey = 'dash_cache_week';

String encodeCache(List<DeviceInfo> devices, List<UsageRow> rows) =>
    jsonEncode({
      'devices': [
        for (final d in devices)
          {
            'id': d.id,
            'name': d.name,
            'platform': d.platform,
            'last_seen_at': d.lastSeenAt?.toIso8601String(),
          },
      ],
      'rows': [
        for (final r in rows)
          {
            'device_id': r.deviceId,
            'day': dayKey(r.day),
            'app_id': r.appId,
            'app_name': r.appName,
            'seconds': r.seconds,
          },
      ],
    });

(List<DeviceInfo>, List<UsageRow>) decodeCache(String json) {
  final m = jsonDecode(json) as Map<String, dynamic>;
  final devices = [
    for (final d in m['devices'] as List)
      DeviceInfo(
        id: d['id'] as String,
        name: d['name'] as String,
        platform: d['platform'] as String,
        lastSeenAt: d['last_seen_at'] == null
            ? null
            : DateTime.parse(d['last_seen_at'] as String),
      ),
  ];
  final rows = [
    for (final r in m['rows'] as List)
      UsageRow(
        deviceId: r['device_id'] as String,
        day: parseDayKey(r['day'] as String),
        appId: r['app_id'] as String,
        appName: r['app_name'] as String,
        seconds: r['seconds'] as int,
      ),
  ];
  return (devices, rows);
}

/// Fetches devices and the 7-day rows once for the whole dashboard (and the
/// widget snapshot). When the fetch fails, the cached copy is used with this
/// device's rows replaced by its local totals. Invalidate this to reload.
final weekDataProvider = FutureProvider.autoDispose<WeekData>((ref) async {
  final (from, to) = rangeBounds(DashRange.week, DateTime.now());
  final source = ref.watch(dashboardSourceProvider);
  try {
    final devices = await source.fetchDevices();
    final rows = await source.fetchRows(from, to);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, encodeCache(devices, rows));
    } catch (e, st) {
      // Caching is best effort.
      logError('Caching dashboard data failed', e, st);
    }
    return WeekData(
      from: from,
      to: to,
      devices: devices,
      rows: rows,
      offline: false,
    );
  } catch (e, st) {
    logError('Dashboard fetch failed, trying the cache', e, st);
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cacheKey);
    if (cached == null) rethrow;
    final (devices, rows) = decodeCache(cached);
    return WeekData(
      from: from,
      to: to,
      devices: devices,
      rows: await _withLocalRows(ref, rows, from, to),
      offline: true,
    );
  }
});

/// One dashboard range, derived synchronously from [weekDataProvider] (so
/// switching tabs never fetches). To reload, invalidate [weekDataProvider].
final dashboardDataProvider = Provider.autoDispose
    .family<AsyncValue<DashboardData>, DashRange>(
      (ref, range) =>
          ref.watch(weekDataProvider).whenData((w) => w.forRange(range)),
    );

/// Replaces this device's cached rows with the local store's day totals.
/// If the device id or local store is unavailable, the cache is used as is.
Future<List<UsageRow>> _withLocalRows(
  Ref ref,
  List<UsageRow> cached,
  DateTime from,
  DateTime to,
) async {
  try {
    final deviceId = await ref.read(deviceIdProvider.future);
    final store = ref.read(localStoreProvider);
    final local = <UsageRow>[];
    for (
      var d = from;
      !d.isAfter(to);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      for (final a in await store.dayTotals(d)) {
        local.add(
          UsageRow(
            deviceId: deviceId,
            day: d,
            appId: a.appId,
            appName: a.appName,
            seconds: a.seconds,
          ),
        );
      }
    }
    return [...cached.where((r) => r.deviceId != deviceId), ...local];
  } catch (e, st) {
    logError('Merging local rows failed', e, st);
    return cached;
  }
}
