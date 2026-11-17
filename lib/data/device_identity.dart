import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sync_repository.dart';

class DeviceIdentity {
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
    final id = prefs.getString('device_id');
    if (id != null && prefs.getString('device_user') == userId) return id;
    final newId = await r.registerDevice(defaultName, platform);
    await prefs.setString('device_id', newId);
    await prefs.setString('device_user', userId);
    return newId;
  }
}
