import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/log.dart';
import '../ui/dashboard_data.dart';
import '../ui/providers.dart';
import 'widget_bridge.dart';
import 'widget_publisher.dart';

/// The bridge to the home-screen widgets; overridden in tests.
final widgetBridgeProvider = Provider<WidgetBridge>(
  (ref) => HomeWidgetBridge(),
);

/// Whether widget publishing applies; overridden in tests.
final isAndroidProvider = Provider<bool>((ref) => Platform.isAndroid);

/// Whether a user is signed in right now; read at write time by the
/// publisher. Overridden in tests.
final isSignedInProvider = Provider<bool Function()>(
  (ref) =>
      () => Supabase.instance.client.auth.currentSession != null,
);

/// Publishes the widget snapshot from the app's providers. Android only.
/// Never throws, so callers can fire-and-forget.
Future<void> publishWidgetsFromRef(WidgetRef ref) async {
  try {
    if (!ref.read(isAndroidProvider)) return;
    String? deviceId;
    try {
      deviceId = await ref.read(deviceIdProvider.future);
    } catch (e, st) {
      logError('Widget publish: no device id', e, st);
      deviceId = null;
    }
    // The dashboard's (possibly just reloaded) data, so the snapshot doesn't
    // fetch the same rows again. If it is offline or missing, publishSnapshot
    // tries its own fetch and then falls back to local totals.
    WeekData? week;
    try {
      week = await ref.read(weekDataProvider.future);
    } catch (e, st) {
      logError('Widget publish: no dashboard data', e, st);
    }
    // Reading through a disposed widget's ref throws; caught below.
    await publishSnapshot(
      bridge: ref.read(widgetBridgeProvider),
      source: ref.read(dashboardSourceProvider),
      store: ref.read(localStoreProvider),
      deviceId: deviceId,
      isSignedIn: ref.read(isSignedInProvider),
      week: week,
    );
  } catch (e, st) {
    logError('Widget publish failed', e, st);
  }
}
