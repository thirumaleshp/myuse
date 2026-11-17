import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/data/local_store.dart';
import 'package:myuse/home_widgets/widget_bridge.dart';
import 'package:myuse/home_widgets/widget_publisher.dart';
import 'package:myuse/home_widgets/widget_snapshot.dart';
import 'package:myuse/ui/dashboard_data.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeBridge implements WidgetBridge {
  final data = <String, String>{};
  int updates = 0;
  bool throwOnWrite = false;

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    if (throwOnWrite) throw Exception('write');
    data[key] = value;
  }

  @override
  Future<void> remove(String key) async => data.remove(key);

  @override
  Future<void> updateAll() async => updates++;
}

class FakeSource implements DashboardSource {
  bool fail = false;
  List<DeviceInfo> devices = const [];
  List<UsageRow> rows = const [];
  (DateTime, DateTime)? range;

  @override
  Future<List<DeviceInfo>> fetchDevices() async {
    if (fail) throw Exception('network');
    return devices;
  }

  @override
  Future<List<UsageRow>> fetchRows(DateTime from, DateTime to) async {
    if (fail) throw Exception('network');
    range = (from, to);
    return rows;
  }
}

void main() {
  final now = DateTime(2026, 11, 17, 14, 5);
  final today = DateTime(2026, 11, 17);
  const ph = DeviceInfo(id: 'ph', name: 'Phone', platform: 'android');
  const pc = DeviceInfo(id: 'pc', name: 'PC', platform: 'windows');
  late LocalStore store;
  late FakeBridge bridge;
  late FakeSource source;

  UsageRow row(String dev, String app, int s) =>
      UsageRow(deviceId: dev, day: today, appId: app, appName: app, seconds: s);

  Future<void> publish({String? deviceId = 'ph'}) => publishSnapshot(
    bridge: bridge,
    source: source,
    store: store,
    deviceId: deviceId,
    now: () => now,
  );

  setUp(() async {
    sqfliteFfiInit();
    store = await LocalStore.open(path: inMemoryDatabasePath);
    bridge = FakeBridge();
    source = FakeSource()
      ..devices = [ph, pc]
      ..rows = [row('ph', 'yt', 600), row('pc', 'code', 3600)];
  });

  test('publish writes snapshot and updates widgets', () async {
    await publish();
    final expected = WidgetSnapshot.build(
      devices: source.devices,
      rows: source.rows,
      now: now,
    );
    expect(jsonDecode(bridge.data['widget_snapshot']!), expected);
    expect(bridge.updates, 1);
    expect(source.range, (DateTime(2026, 11, 11), today));
  });

  test('fetch failure falls back to local totals over previous', () async {
    await publish();
    final before =
        jsonDecode(bridge.data['widget_snapshot']!) as Map<String, dynamic>;
    await store.addDeltas([
      DayAppDelta(day: today, appId: 'maps', appName: 'Maps', seconds: 90),
    ]);
    source.fail = true;
    await publish();
    final after =
        jsonDecode(bridge.data['widget_snapshot']!) as Map<String, dynamic>;
    int secs(Map<String, dynamic> s, String id) =>
        ((s['devices'] as List).firstWhere(
              (d) => d['id'] == id,
            ))['todaySeconds']
            as int;
    expect(secs(after, 'ph'), 90);
    expect(secs(after, 'pc'), secs(before, 'pc'));
    expect(after['generatedAt'], before['generatedAt']);
    expect(bridge.updates, 2);
  });

  test('fetch failure without previous writes nothing', () async {
    source.fail = true;
    await publish();
    expect(bridge.data, isEmpty);
    expect(bridge.updates, 0);
  });

  test('fetch failure with null deviceId writes nothing', () async {
    await publish();
    source.fail = true;
    final before = bridge.data['widget_snapshot'];
    await publish(deviceId: null);
    expect(bridge.data['widget_snapshot'], before);
  });

  test('publishSignedOut writes signedOut', () async {
    await publishSignedOut(bridge);
    expect(jsonDecode(bridge.data['widget_snapshot']!), {
      'v': 1,
      'signedOut': true,
    });
    expect(bridge.updates, 1);
  });

  test('publish never throws', () async {
    bridge.throwOnWrite = true;
    await publish();
    await publishSignedOut(bridge);
    source.fail = true;
    await publish();
  });
}
