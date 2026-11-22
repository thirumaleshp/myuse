import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';

import '../core/log.dart';
import '../core/error_capture.dart';
import '../data/local_store.dart';
import '../data/session_refresh.dart';
import '../data/sync_repository.dart';
import '../data/sync_service.dart';
import '../home_widgets/widget_bridge.dart';
import '../home_widgets/widget_publisher.dart';
import '../platform/android/android_channel.dart';
import '../ui/dashboard_data.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// Background isolate entry point for the 15-minute sync. Always returns true:
/// a false result makes Workmanager retry, and retry storms are unwanted.
@pragma('vm:entry-point')
void androidWorkerDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    installErrorCapture('worker');
    if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) return true;
    try {
      await Supabase.initialize(
        url: _supabaseUrl,
        // ignore: deprecated_member_use
        anonKey: _supabaseAnonKey,
        authOptions: myuseAuthOptions(_supabaseUrl),
      );
      // No auto refresh in this short task. An expired session is restored
      // here and refreshed on demand by the first request (the client's
      // access-token lookup goes through auth.getSession(), which refreshes an
      // expired session).
      await adoptPersistedSession(_supabaseUrl, atStartup: true);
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
        refreshLocal: androidRefreshLocal(store, collector, days: 2),
        replaceDays: true,
      );
      try {
        await service.syncNow();
      } catch (e, st) {
        logError('Background sync failed', e, st);
      }
      // Also after a failed sync: publish falls back to local totals offline.
      // It never throws.
      await publishSnapshot(
        bridge: HomeWidgetBridge(),
        source: DashboardSource.fromRepo(SyncRepository(client)),
        store: store,
        deviceId: deviceId,
        isSignedIn: () => client.auth.currentSession != null,
      );
    } catch (e, st) {
      logError('Background sync failed', e, st);
    }
    return true;
  });
}
