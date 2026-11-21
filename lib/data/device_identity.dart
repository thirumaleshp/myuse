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

  /// True for an upload error that by itself proves the stored device row is
  /// gone: an FK violation (23503).
  static bool isStaleDeviceError(Object e) =>
      e is PostgrestException && e.code == '23503';

  /// True for an RLS violation (42501). An upload whose device row was deleted
  /// gets this (the insert policy checks the device before the FK does), but
  /// so does one sent without a valid session, so alone it proves nothing.
  static bool _isRlsError(Object e) =>
      e is PostgrestException && e.code == '42501';

  /// Whether upload error [e] means the stored device is stale. An FK
  /// violation always does. An RLS violation does only when [deviceVisible]
  /// confirms the device row is no longer visible to this user; if that check
  /// fails, the device is kept. Never throws.
  static Future<bool> confirmStale(
    Object e, {
    required Future<bool> Function() deviceVisible,
  }) async {
    if (isStaleDeviceError(e)) return true;
    if (!_isRlsError(e)) return false;
    debugPrint('Upload denied by RLS ($e); checking the device row');
    try {
      return !await deviceVisible();
    } catch (err) {
      debugPrint('Device check failed ($err); keeping the device');
      return false;
    }
  }

  /// Drops the stored device id so the next app start registers a new one.
  static Future<void> forget() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_idKey);
    await prefs.remove(_userKey);
  }

  /// Calls [forget] when [confirmStale] says [e] means the stored device is
  /// stale, and returns whether it did. Never throws.
  static Future<bool> forgetIfStale(
    Object e, {
    required Future<bool> Function() deviceVisible,
  }) async {
    if (!await confirmStale(e, deviceVisible: deviceVisible)) return false;
    debugPrint('Stored device is stale ($e); it will re-register');
    try {
      await forget();
    } catch (err) {
      debugPrint('Forgetting the stale device failed: $err');
    }
    return true;
  }
}

/// Thrown by an upload whose stored device turned out to be stale; the id has
/// been forgotten, so re-resolving the device id registers a new one.
class StaleDeviceException implements Exception {
  final Object cause;
  const StaleDeviceException(this.cause);

  @override
  String toString() => 'StaleDeviceException: $cause';
}
