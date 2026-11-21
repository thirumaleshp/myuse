import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'local_store.dart';

/// What [DeviceIdentity.ensure] needs from the cloud; lets tests fake it.
abstract class DeviceRegistrar {
  /// The signed-in user's id, or null when signed out.
  String? get currentUserId;

  /// Creates the device row [id] for the signed-in user. Must be idempotent:
  /// registering an id that already exists succeeds without a second row.
  Future<void> registerDevice(String id, String name, String platform);
}

class DeviceIdentity {
  /// The confirmed device id; the worker reads this key directly.
  static const _idKey = 'device_id';
  static const _userKey = 'device_user';

  /// An id generated for a registration that has not succeeded yet, and the
  /// user it was generated for.
  static const _pendingIdKey = 'device_pending_id';
  static const _pendingUserKey = 'device_pending_user';

  /// Returns this install's device id, registering a new device when none is
  /// stored or when the signed-in user has changed.
  ///
  /// The id is generated here and saved as pending before the insert, so a
  /// retry after a failed or lost response re-sends the same id and never
  /// creates a second device row. It is confirmed only after success.
  ///
  /// When a different user than the previous one signs in, [store] is
  /// cleared first, so the previous account's unsynced local data never
  /// uploads under the new account (Android re-collects from the OS).
  static Future<String> ensure(
    DeviceRegistrar r, {
    required String platform,
    required String defaultName,
    LocalStore? store,
    @visibleForTesting String Function()? newId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final userId = r.currentUserId;
    if (userId == null) throw StateError('Not signed in');
    final id = prefs.getString(_idKey);
    final previousUser = prefs.getString(_userKey);
    if (id != null && previousUser == userId) return id;

    if (previousUser != userId) {
      // In this order, so a crash midway never hands the old user's device id
      // to the new user, and a retry doesn't clear the new user's tracking.
      await prefs.remove(_idKey);
      if (previousUser != null) {
        debugPrint('Another user signed in; clearing local usage');
        await store?.clearAll();
      }
      await prefs.setString(_userKey, userId);
    }

    var pending = prefs.getString(_pendingIdKey);
    if (pending == null || prefs.getString(_pendingUserKey) != userId) {
      pending = (newId ?? const Uuid().v4)();
      await prefs.setString(_pendingIdKey, pending);
      await prefs.setString(_pendingUserKey, userId);
    }
    await r.registerDevice(pending, defaultName, platform);
    await prefs.setString(_idKey, pending);
    await prefs.remove(_pendingIdKey);
    await prefs.remove(_pendingUserKey);
    return pending;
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

  /// Drops the stored device id so the next [ensure] registers a new one, but
  /// only while it still is [staleId]. A late failure of an upload sent as an
  /// older device (say the previous account's sign-out sync, which a timeout
  /// doesn't cancel) must not drop the id confirmed since. The user is kept:
  /// it records whose data the local store holds, so a different user
  /// signing in next still clears it.
  static Future<void> forget({required String staleId}) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_idKey) != staleId) return;
    await prefs.remove(_idKey);
  }

  /// Calls [forget] for [deviceId], the device the failed upload was sent as,
  /// when [confirmStale] says [e] means that device is stale, and returns
  /// whether it is. Never throws.
  static Future<bool> forgetIfStale(
    Object e, {
    required String deviceId,
    required Future<bool> Function() deviceVisible,
  }) async {
    if (!await confirmStale(e, deviceVisible: deviceVisible)) return false;
    debugPrint('Device $deviceId is stale ($e); it will re-register');
    try {
      await forget(staleId: deviceId);
    } catch (err) {
      debugPrint('Forgetting the stale device failed: $err');
    }
    return true;
  }
}

/// Thrown by an upload whose device turned out to be stale; its id has been
/// forgotten (unless a newer one was stored meanwhile), so re-resolving the
/// device id registers a new one or picks up the newer one.
class StaleDeviceException implements Exception {
  final Object cause;
  const StaleDeviceException(this.cause);

  @override
  String toString() => 'StaleDeviceException: $cause';
}
