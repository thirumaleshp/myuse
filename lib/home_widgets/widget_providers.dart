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
    // Reading through a disposed widget's ref throws; caught below.
    await publishSnapshot(
      bridge: ref.read(widgetBridgeProvider),
      source: ref.read(dashboardSourceProvider),
      store: ref.read(localStoreProvider),
      deviceId: deviceId,
      isSignedIn: ref.read(isSignedInProvider),
    );
  } catch (e, st) {
    logError('Widget publish failed', e, st);
  }
}
