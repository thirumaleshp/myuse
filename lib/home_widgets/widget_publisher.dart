import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/day.dart';
import '../core/log.dart';
import '../data/local_store.dart';
import '../ui/dashboard_data.dart';
import 'widget_bridge.dart';
import 'widget_snapshot.dart';

const widgetSnapshotKey = 'widget_snapshot';

/// Builds the snapshot from the cloud and writes it for the widgets. When the
/// fetch fails, only this device's numbers are refreshed from the local store
/// on top of the previous snapshot. Never throws.
///
/// [week], the dashboard's data, is used instead of fetching when it was
/// fetched online for the week ending today. The worker has no providers and
/// passes none.
///
/// [isSignedIn] is checked again just before writing: a sign-out during the
/// fetch has already written the signed-out marker, which must not be
/// overwritten with the previous user's numbers.
Future<void> publishSnapshot({
  required WidgetBridge bridge,
  required DashboardSource source,
  required LocalStore store,
  required String? deviceId,
  required bool Function() isSignedIn,
  WeekData? week,
  DateTime Function() now = DateTime.now,
}) async {
  try {
    // One instant for the range, the snapshot and the offline fallback.
    final t = now();
    final (from, to) = rangeBounds(DashRange.week, t);
    Map<String, dynamic>? snapshot;
    try {
      if (week != null && !week.offline && week.to == to) {
        snapshot = WidgetSnapshot.build(
          devices: week.devices,
          rows: week.rows,
          now: t,
        );
      } else {
        final devices = await source.fetchDevices();
        final rows = await source.fetchRows(from, to);
        snapshot = WidgetSnapshot.build(devices: devices, rows: rows, now: t);
      }
    } catch (e, st) {
      logError('Widget fetch failed, using local totals', e, st);
      snapshot = await _offlineSnapshot(bridge, store, deviceId, t);
    }
    if (snapshot == null) return;
    // Names this phone's row, so the widget can refresh it on its own from
    // the phone's usage when no publish has run for a while.
    if (deviceId != null && snapshot['signedOut'] != true) {
      snapshot = {...snapshot, 'selfId': deviceId};
    }
    if (!isSignedIn()) {
      debugPrint('Signed out during widget publish; not writing');
      return;
    }
    await bridge.write(widgetSnapshotKey, jsonEncode(snapshot));
    await bridge.updateAll();
  } catch (e, st) {
    logError('Widget publish failed', e, st);
  }
}

Future<Map<String, dynamic>?> _offlineSnapshot(
  WidgetBridge bridge,
  LocalStore store,
  String? deviceId,
  DateTime t,
) async {
  if (deviceId == null) return null;
  final raw = await bridge.read(widgetSnapshotKey);
  if (raw == null) return null;
  final Map<String, dynamic> previous;
  try {
    previous = jsonDecode(raw) as Map<String, dynamic>;
  } catch (e) {
    debugPrint('Previous widget snapshot is corrupt, not using it: $e');
    return null;
  }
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
