import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:window_manager/legacy.dart';
import 'package:workmanager/workmanager.dart';

import 'app.dart';
import 'background/android_worker.dart';
import 'background/windows_shell.dart';
import 'core/log.dart';
import 'core/error_capture.dart';
import 'data/local_store.dart';
import 'data/session_refresh.dart';
import 'home_widgets/widget_bridge.dart';
import 'home_widgets/widget_config_app.dart';
import 'platform/windows/foreground_probe.dart';
import 'platform/windows/win_tracker.dart';
import 'ui/dashboard_data.dart';
import 'ui/providers.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main(List<String> args) async {
  // WidgetConfigActivity starts Flutter on `/widget-config?id=…&size=…`. On
  // Windows the route is always `/`.
  if (Platform.isAndroid) {
    final route = PlatformDispatcher.instance.defaultRouteName;
    if (route.startsWith('/widget-config')) {
      WidgetsFlutterBinding.ensureInitialized();
      installErrorCapture('widget-config');
      _runWidgetConfig(route);
      return;
    }
  }
  WidgetsFlutterBinding.ensureInitialized();
  installErrorCapture('app');
  try {
    await _start(args);
  } catch (e, st) {
    logError('Startup failed', e, st);
    runApp(MissingConfigApp(message: "MyUse couldn't start: $e"));
    await _showWindowAfterFailure();
  }
}

/// The widget settings screen only: no tracker, Supabase or shell.
void _runWidgetConfig(String route) {
  const channel = MethodChannel('myuse/widget_config');
  final parsed = WidgetConfigApp.parseRoute(route);
  if (parsed == null) {
    // The activity validates the id first, so this is not expected.
    fireAndForget(
      'Finishing widget config',
      () => channel.invokeMethod<void>('finish', {'saved': false}),
    );
    return;
  }
  runApp(
    WidgetConfigApp(
      id: parsed.id,
      size: parsed.size,
      bridge: HomeWidgetBridge(),
      channel: channel,
    ),
  );
}

/// With --minimized the runner keeps the window hidden and only the tray
/// would reveal it, but the tray is set up after the point that failed. Show
/// the window so the error is visible rather than the app silently idling.
Future<void> _showWindowAfterFailure() async {
  if (!Platform.isWindows) return;
  try {
    // The legacy 0.5.x-style API, as in windows_shell.dart.
    // ignore: deprecated_member_use
    final wm = windowManager;
    await wm.ensureInitialized();
    await wm.show();
    await wm.focus();
  } catch (e) {
    debugPrint('Showing the window after startup failure failed: $e');
  }
}

Future<void> _start(List<String> args) async {
  if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) {
    runApp(const MissingConfigApp());
    await _showWindowAfterFailure();
    return;
  }

  // Store and tracker come up before Supabase so a Supabase failure can't
  // stop local tracking.
  final store = await LocalStore.open();
  await removeLegacyDashCache();
  WinTracker? tracker;
  if (Platform.isWindows) {
    // Tracking is independent of auth: signing out stops syncing only.
    tracker = WinTracker(probe: probeForeground, flush: store.addDeltas)
      ..start();
  }

  // anonKey is deprecated in favour of publishableKey, but we pass the legacy
  // anon key from SUPABASE_ANON_KEY, which is what the project provides.
  await Supabase.initialize(
    url: _supabaseUrl,
    // ignore: deprecated_member_use
    anonKey: _supabaseAnonKey,
    authOptions: myuseAuthOptions(_supabaseUrl),
  );
  // Token refresh is ours to start (see session_refresh.dart): adopt the
  // persisted session first (on Android the worker may have rotated it; on
  // every platform this restores an expired one), then start refreshing. On
  // Windows it then simply keeps running while the app lives in the tray;
  // on Android the signed-in gate stops it on pause and restarts it on resume.
  await adoptPersistedSession(_supabaseUrl, atStartup: true);
  Supabase.instance.client.auth.startAutoRefresh();

  final container = ProviderContainer(
    overrides: [
      localStoreProvider.overrideWithValue(store),
      winTrackerProvider.overrideWithValue(tracker),
    ],
  );

  if (Platform.isWindows && tracker != null) {
    await initWindowsShell(
      tracker: tracker,
      syncNow: () => _syncCurrentSession(container),
      onShown: () => container.invalidate(weekDataProvider),
      args: args,
    );
  }
  if (Platform.isAndroid) {
    await Workmanager().initialize(androidWorkerDispatcher);
    await Workmanager().registerPeriodicTask(
      'myuse-sync',
      'sync',
      frequency: const Duration(minutes: 15),
      // No network constraint: offline, the task still refreshes this phone's
      // numbers and the widget (publishing falls back to local totals). update,
      // not keep, so a task already scheduled on the phone takes the new
      // settings; keep would leave its old network constraint in place.
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  }

  runApp(
    UncontrolledProviderScope(container: container, child: const MyUseApp()),
  );
}

/// Syncs through the signed-in session's service, if there is one, then
/// reloads the dashboard. Never throws, so timers and the quit path can call it directly.
Future<void> _syncCurrentSession(ProviderContainer container) async {
  try {
    if (Supabase.instance.client.auth.currentSession == null) return;
    await syncWithRecovery(container.read, container.invalidate);
    container.invalidate(weekDataProvider);
  } catch (e, st) {
    logError('Background sync failed', e, st);
  }
}
