import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';

import '../core/day.dart';
import '../data/local_store.dart';
import '../data/sync_repository.dart';
import '../data/sync_service.dart';
import '../platform/android/android_channel.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// Background isolate entry point for the 15-minute sync. Always returns true:
/// a false result makes Workmanager retry, and retry storms are unwanted.
@pragma('vm:entry-point')
void androidWorkerDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) return true;
    try {
      // ignore: deprecated_member_use
      await Supabase.initialize(url: _supabaseUrl, anonKey: _supabaseAnonKey);
      final client = Supabase.instance.client;
      if (client.auth.currentSession == null) return true;

      final prefs = await SharedPreferences.getInstance();
      final deviceId = prefs.getString('device_id');
      // Registration is the foreground app's job, not the worker's.
      if (deviceId == null) return true;

      final store = await LocalStore.open();
      final collector = AndroidCollector();
      final service = SyncService(
        repo: SyncRepository(client),
        store: store,
        deviceId: deviceId,
        refreshLocal: () async {
          if (!await collector.hasPermission()) return;
          final today = dayOf(DateTime.now());
          final yesterday = DateTime(today.year, today.month, today.day - 1);
          for (final day in [today, yesterday]) {
            await store.replaceDay(day, await collector.collectDay(day));
          }
        },
      );
      await service.syncNow();
    } catch (e) {
      debugPrint('Background sync failed: $e');
    }
    return true;
  });
}
