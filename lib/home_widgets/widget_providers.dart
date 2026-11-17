import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// Publishes the widget snapshot from the app's providers. Android only.
/// Never throws, so callers can fire-and-forget.
Future<void> publishWidgetsFromRef(WidgetRef ref) async {
  try {
    if (!ref.read(isAndroidProvider)) return;
    String? deviceId;
    try {
      deviceId = await ref.read(deviceIdProvider.future);
    } catch (_) {
      deviceId = null;
    }
    // Reading through a disposed widget's ref throws; caught below.
    await publishSnapshot(
      bridge: ref.read(widgetBridgeProvider),
      source: ref.read(dashboardSourceProvider),
      store: ref.read(localStoreProvider),
      deviceId: deviceId,
    );
  } catch (e) {
    debugPrint('Widget publish failed: $e');
  }
}
