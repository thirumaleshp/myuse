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
