import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/day.dart';
import '../core/models.dart';
import 'device_identity.dart';

/// What [SyncService] needs from the cloud; lets tests fake the network.
abstract class UsageUploader {
  /// Uploads [apps] as [deviceId]'s totals for [day]. With [replace], server
  /// rows of that device and day whose app is not in [apps] are deleted too.
  Future<void> upsertDay(
    String deviceId,
    DateTime day,
    List<AppUsage> apps, {
    bool replace = false,
  });
  Future<void> touchDevice(String deviceId);
}

class SyncRepository implements UsageUploader, DeviceRegistrar {
  final SupabaseClient _c;
  SyncRepository(this._c);

  static const _pageSize = 1000;

  @override
  String? get currentUserId => _c.auth.currentUser?.id;

  String get _userId {
    final user = _c.auth.currentUser;
    if (user == null) throw StateError('Not signed in');
    return user.id;
  }

  static List<Map<String, dynamic>> buildUpsertPayload({
    required String deviceId,
    required String userId,
    required DateTime day,
    required List<AppUsage> apps,
  }) => [
    for (final a in apps)
      {
        'device_id': deviceId,
        'user_id': userId,
        'day': dayKey(day),
        'app_id': a.appId,
        'app_name': a.appName,
        'seconds': a.seconds,
      },
  ];

  /// Idempotent: a row with [id] that already exists (an earlier attempt
  /// whose response was lost) is left as it is.
  @override
  Future<void> registerDevice(String id, String name, String platform) async {
    await _c
        .from('devices')
        .upsert(
          {'id': id, 'user_id': _userId, 'name': name, 'platform': platform},
          onConflict: 'id',
          ignoreDuplicates: true,
        );
  }

  /// With [replace] (Android, whose days are re-collected whole), the upsert
  /// is followed by deleting the device's rows for [day] whose app is no
  /// longer in [apps], so an app that dropped out doesn't linger. Windows
  /// accumulates and never deletes.
  @override
  Future<void> upsertDay(
    String deviceId,
    DateTime day,
    List<AppUsage> apps, {
    bool replace = false,
  }) async {
    if (apps.isEmpty && !replace) return;
    final payload = buildUpsertPayload(
      deviceId: deviceId,
      userId: _userId,
      day: day,
      apps: apps,
    );
    try {
      if (payload.isNotEmpty) {
        await _c
            .from('app_usage')
            .upsert(payload, onConflict: 'device_id,day,app_id');
      }
      if (replace) {
        var stale = _c
            .from('app_usage')
            .delete()
            .eq('device_id', deviceId)
            .eq('day', dayKey(day));
        if (apps.isNotEmpty) {
          stale = stale.not('app_id', 'in', [for (final a in apps) a.appId]);
        }
        await stale;
      }
    } on PostgrestException catch (e) {
      final forgot = await DeviceIdentity.forgetIfStale(
        e,
        deviceVisible: () => _deviceVisible(deviceId),
      );
      if (forgot) throw StaleDeviceException(e);
      rethrow;
    }
  }

  /// Whether this user can still see device [id] (RLS hides other users').
  Future<bool> _deviceVisible(String id) async {
    final row = await _c
        .from('devices')
        .select('id')
        .eq('id', id)
        .maybeSingle();
    return row != null;
  }

  @override
  Future<void> touchDevice(String deviceId) async {
    await _c
        .from('devices')
        .update({'last_seen_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', deviceId);
  }

  Future<List<DeviceInfo>> fetchDevices() async {
    final rows = await _c.from('devices').select().order('created_at');
    return [
      for (final r in rows)
        DeviceInfo(
          id: r['id'] as String,
          name: r['name'] as String,
          platform: r['platform'] as String,
          lastSeenAt: r['last_seen_at'] == null
              ? null
              : DateTime.parse(r['last_seen_at'] as String),
        ),
    ];
  }

  Future<List<UsageRow>> fetchRows(DateTime from, DateTime to) async {
    final out = <UsageRow>[];
    var offset = 0;
    while (true) {
      final page = await _c
          .from('app_usage')
          .select()
          .gte('day', dayKey(from))
          .lte('day', dayKey(to))
          .order('day')
          .order('device_id')
          .order('app_id')
          .range(offset, offset + _pageSize - 1);
      for (final r in page) {
        out.add(
          UsageRow(
            deviceId: r['device_id'] as String,
            day: parseDayKey(r['day'] as String),
            appId: r['app_id'] as String,
            appName: r['app_name'] as String,
            seconds: r['seconds'] as int,
          ),
        );
      }
      if (page.length < _pageSize) break;
      offset += _pageSize;
    }
    return out;
  }

  Future<void> renameDevice(String id, String name) async {
    await _c.from('devices').update({'name': name}).eq('id', id);
  }
}
