import 'package:flutter/foundation.dart';

import 'day.dart';

class AppUsage {
  final String appId;
  final String appName;
  final int seconds;

  const AppUsage({
    required this.appId,
    required this.appName,
    required this.seconds,
  });

  @override
  bool operator ==(Object other) =>
      other is AppUsage &&
      other.appId == appId &&
      other.appName == appName &&
      other.seconds == seconds;

  @override
  int get hashCode => Object.hash(appId, appName, seconds);
}

class DeviceInfo {
  final String id;
  final String name;

  /// 'android' or 'windows'.
  final String platform;
  final DateTime? lastSeenAt;

  const DeviceInfo({
    required this.id,
    required this.name,
    required this.platform,
    this.lastSeenAt,
  });

  /// Parses an externally sourced row; returns null (and logs) if malformed.
  static DeviceInfo? tryFromJson(Object? r) {
    try {
      final m = r as Map;
      final seen = m['last_seen_at'];
      return DeviceInfo(
        id: m['id'] as String,
        name: m['name'] as String,
        platform: m['platform'] as String,
        lastSeenAt: seen == null ? null : DateTime.parse(seen as String),
      );
    } catch (e) {
      debugPrint('Skipping malformed device row: $e');
      return null;
    }
  }
}

class UsageRow {
  final String deviceId;
  final DateTime day;
  final String appId;
  final String appName;
  final int seconds;

  const UsageRow({
    required this.deviceId,
    required this.day,
    required this.appId,
    required this.appName,
    required this.seconds,
  });

  /// Parses an externally sourced row; returns null (and logs) if malformed.
  static UsageRow? tryFromJson(Object? r) {
    try {
      final m = r as Map;
      return UsageRow(
        deviceId: m['device_id'] as String,
        day: parseDayKey(m['day'] as String),
        appId: m['app_id'] as String,
        appName: m['app_name'] as String,
        seconds: (m['seconds'] as num).toInt(),
      );
    } catch (e) {
      debugPrint('Skipping malformed usage row: $e');
      return null;
    }
  }
}

class DayAppDelta {
  final DateTime day;
  final String appId;
  final String appName;
  final int seconds;

  const DayAppDelta({
    required this.day,
    required this.appId,
    required this.appName,
    required this.seconds,
  });
}
