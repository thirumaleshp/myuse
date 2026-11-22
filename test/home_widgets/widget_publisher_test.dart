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
  void Function()? onFetchRows;

  @override
  Future<List<DeviceInfo>> fetchDevices() async {
    if (fail) throw Exception('network');
    return devices;
  }

  @override
  Future<List<UsageRow>> fetchRows(DateTime from, DateTime to) async {
    if (fail) throw Exception('network');
    range = (from, to);
    onFetchRows?.call();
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
  late bool signedIn;

  UsageRow row(String dev, String app, int s) =>
      UsageRow(deviceId: dev, day: today, appId: app, appName: app, seconds: s);

  Future<void> publish({String? deviceId = 'ph'}) => publishSnapshot(
    bridge: bridge,
    source: source,
    store: store,
    deviceId: deviceId,
    now: () => now,
    isSignedIn: () => signedIn,
  );

  setUp(() async {
    sqfliteFfiInit();
    store = await LocalStore.open(path: inMemoryDatabasePath);
    bridge = FakeBridge();
    signedIn = true;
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
    expect(jsonDecode(bridge.data['widget_snapshot']!), {
      ...expected,
      'selfId': 'ph',
    });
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

  test('the offline fallback names this device too', () async {
    await publish();
    // A snapshot written before snapshots named the device.
    final old =
        jsonDecode(bridge.data['widget_snapshot']!) as Map<String, dynamic>
          ..remove('selfId');
    bridge.data['widget_snapshot'] = jsonEncode(old);
    source.fail = true;
    await publish();
    expect(
      (jsonDecode(bridge.data['widget_snapshot']!) as Map)['selfId'],
      'ph',
    );
  });

  test('no device id, no selfId', () async {
    await publish(deviceId: null);
    expect(
      (jsonDecode(bridge.data['widget_snapshot']!) as Map).containsKey(
        'selfId',
      ),
      isFalse,
    );
  });

  test('fetch failure without previous writes nothing', () async {
    source.fail = true;
    await publish();
    expect(bridge.data, isEmpty);
    expect(bridge.updates, 0);
  });

  test('corrupt previous snapshot is logged and nothing is written', () async {
    bridge.data['widget_snapshot'] = '{not json';
    source.fail = true;
    await publish();
    expect(bridge.data['widget_snapshot'], '{not json');
    expect(bridge.updates, 0);
  });

  test('non-object previous snapshot writes nothing', () async {
    bridge.data['widget_snapshot'] = '[1,2]';
    source.fail = true;
    await publish();
    expect(bridge.data['widget_snapshot'], '[1,2]');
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

  test('signed out mid-fetch writes nothing', () async {
    source.onFetchRows = () => signedIn = false;
    await publish();
    expect(bridge.data, isEmpty);
    expect(bridge.updates, 0);
  });

  test('signed out mid-fetch keeps the signed-out marker', () async {
    await publishSignedOut(bridge);
    final marker = bridge.data['widget_snapshot'];
    source.onFetchRows = () => signedIn = false;
    await publish();
    expect(bridge.data['widget_snapshot'], marker);
    expect(bridge.updates, 1);
  });

  group('with the dashboard week data', () {
    Future<void> publishWith(WeekData week) => publishSnapshot(
      bridge: bridge,
      source: source,
      store: store,
      deviceId: 'ph',
      now: () => now,
      isSignedIn: () => signedIn,
      week: week,
    );

    WeekData weekData({bool offline = false, DateTime? to}) => WeekData(
      from: DateTime(2026, 11, 11),
      to: to ?? today,
      devices: const [ph],
      rows: [row('ph', 'maps', 120)],
      offline: offline,
    );

    test('online data is used without fetching again', () async {
      await publishWith(weekData());
      expect(source.range, isNull);
      expect(jsonDecode(bridge.data['widget_snapshot']!), {
        ...WidgetSnapshot.build(
          devices: const [ph],
          rows: [row('ph', 'maps', 120)],
          now: now,
        ),
        'selfId': 'ph',
      });
    });

    test('offline data falls back to fetching', () async {
      await publishWith(weekData(offline: true));
      expect(source.range, (DateTime(2026, 11, 11), today));
    });

    test("another day's data falls back to fetching", () async {
      await publishWith(weekData(to: DateTime(2026, 11, 16)));
      expect(source.range, (DateTime(2026, 11, 11), today));
    });
  });

  test('reads the clock once per publish', () async {
    var calls = 0;
    await publishSnapshot(
      bridge: bridge,
      source: source,
      store: store,
      deviceId: 'ph',
      isSignedIn: () => true,
      now: () {
        calls++;
        return now;
      },
    );
    expect(calls, 1);
  });
}
