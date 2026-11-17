import 'day.dart';
import 'models.dart';

class RankedApp {
  final String deviceId;
  final String platform;
  final String appId;
  final String appName;
  final int seconds;

  const RankedApp({
    required this.deviceId,
    required this.platform,
    required this.appId,
    required this.appName,
    required this.seconds,
  });
}

class DashboardSummary {
  final int totalSeconds;
  final Map<String, int> secondsByDevice;
  final List<RankedApp> topApps;
  final Map<DateTime, Map<String, int>> secondsByDayByDevice;

  const DashboardSummary({
    required this.totalSeconds,
    required this.secondsByDevice,
    required this.topApps,
    required this.secondsByDayByDevice,
  });
}

/// Aggregates [rows] for the inclusive day range [from]..[to].
DashboardSummary summarize(
  List<UsageRow> rows,
  List<DeviceInfo> devices, {
  required DateTime from,
  required DateTime to,
}) {
  final start = dayOf(from);
  final end = dayOf(to);
  final platformById = {for (final d in devices) d.id: d.platform};

  final byDay = <DateTime, Map<String, int>>{};
  for (var d = start; !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1)) {
    byDay[d] = <String, int>{};
  }

  var total = 0;
  final byDevice = <String, int>{};
  final apps = <String, RankedApp>{};

  for (final r in rows) {
    final day = dayOf(r.day);
    if (day.isBefore(start) || day.isAfter(end)) continue;
    total += r.seconds;
    byDevice[r.deviceId] = (byDevice[r.deviceId] ?? 0) + r.seconds;
    final dayMap = byDay[day]!;
    dayMap[r.deviceId] = (dayMap[r.deviceId] ?? 0) + r.seconds;

    final key = '${r.deviceId}\u0000${r.appId}';
    final prev = apps[key];
    apps[key] = RankedApp(
      deviceId: r.deviceId,
      platform: platformById[r.deviceId] ?? 'unknown',
      appId: r.appId,
      appName: prev?.appName ?? r.appName,
      seconds: (prev?.seconds ?? 0) + r.seconds,
    );
  }

  final top = apps.values.toList()
    ..sort((a, b) {
      final c = b.seconds.compareTo(a.seconds);
      return c != 0 ? c : a.appName.compareTo(b.appName);
    });

  return DashboardSummary(
    totalSeconds: total,
    secondsByDevice: byDevice,
    topApps: top,
    secondsByDayByDevice: byDay,
  );
}
