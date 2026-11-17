import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sync_repository.dart';

class DeviceIdentity {
  static const _idKey = 'device_id';
  static const _userKey = 'device_user';

  /// Returns this install's device id, registering a new device when none is
  /// stored or when the signed-in user has changed.
  static Future<String> ensure(
    SyncRepository r, {
    required String platform,
    required String defaultName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) throw StateError('Not signed in');
    final id = prefs.getString(_idKey);
    if (id != null && prefs.getString(_userKey) == userId) return id;
    final newId = await r.registerDevice(defaultName, platform);
    await prefs.setString(_idKey, newId);
    await prefs.setString(_userKey, userId);
    return newId;
  }

  /// True for an upload error meaning the stored device row is gone (FK
  /// violation) or no longer ours (RLS violation).
  static bool isStaleDeviceError(Object e) =>
      e is PostgrestException && (e.code == '23503' || e.code == '42501');

  /// Drops the stored device id so the next app start registers a new one.
  static Future<void> forget() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_idKey);
    await prefs.remove(_userKey);
  }

  /// Calls [forget] when [e] is a stale-device error. Never throws.
  static Future<void> forgetIfStale(Object e) async {
    if (!isStaleDeviceError(e)) return;
    debugPrint('Stored device is stale ($e); it will re-register next start');
    try {
      await forget();
    } catch (err) {
      debugPrint('Forgetting the stale device failed: $err');
    }
  }
}
