import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/day.dart';
import '../data/local_store.dart';
import '../ui/dashboard_data.dart';
import 'widget_bridge.dart';
import 'widget_snapshot.dart';

const widgetSnapshotKey = 'widget_snapshot';

/// Builds the snapshot from the cloud and writes it for the widgets. When the
/// fetch fails, only this device's numbers are refreshed from the local store
/// on top of the previous snapshot. Never throws.
Future<void> publishSnapshot({
  required WidgetBridge bridge,
  required DashboardSource source,
  required LocalStore store,
  required String? deviceId,
  DateTime Function() now = DateTime.now,
}) async {
  try {
    final (from, to) = rangeBounds(DashRange.week, now());
    Map<String, dynamic>? snapshot;
    try {
      final devices = await source.fetchDevices();
      final rows = await source.fetchRows(from, to);
      snapshot = WidgetSnapshot.build(devices: devices, rows: rows, now: now());
    } catch (e) {
      debugPrint('Widget fetch failed, using local totals: $e');
      snapshot = await _offlineSnapshot(bridge, store, deviceId, now);
    }
    if (snapshot == null) return;
    await bridge.write(widgetSnapshotKey, jsonEncode(snapshot));
    await bridge.updateAll();
  } catch (e) {
    debugPrint('Widget publish failed: $e');
  }
}

Future<Map<String, dynamic>?> _offlineSnapshot(
  WidgetBridge bridge,
  LocalStore store,
  String? deviceId,
  DateTime Function() now,
) async {
  if (deviceId == null) return null;
  final raw = await bridge.read(widgetSnapshotKey);
  if (raw == null) return null;
  final previous = jsonDecode(raw) as Map<String, dynamic>;
  final t = now();
  return WidgetSnapshot.withLocalTotals(
    previous,
    deviceId: deviceId,
    localToday: await store.dayTotals(dayOf(t.toLocal())),
    now: t,
  );
}

/// Replaces the snapshot with the signed-out marker. Never throws.
Future<void> publishSignedOut(WidgetBridge bridge) async {
  try {
    await bridge.write(widgetSnapshotKey, jsonEncode(WidgetSnapshot.signedOut));
    await bridge.updateAll();
  } catch (e) {
    debugPrint('Widget sign-out publish failed: $e');
  }
}
