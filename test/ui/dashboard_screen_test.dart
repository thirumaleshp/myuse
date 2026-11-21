import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/day.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/data/local_store.dart';
import 'package:myuse/data/sync_service.dart';
import 'package:myuse/home_widgets/widget_bridge.dart';
import 'package:myuse/home_widgets/widget_providers.dart';
import 'package:myuse/ui/dashboard_data.dart';
import 'package:myuse/ui/dashboard_screen.dart';
import 'package:myuse/ui/providers.dart';
import 'package:myuse/ui/theme.dart';
import 'package:myuse/ui/widgets/device_status.dart';
import 'package:myuse/ui/widgets/total_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeSource implements DashboardSource {
  final List<DeviceInfo> devices;
  final List<UsageRow> rows;
  int deviceFetches = 0;
  final rowFetches = <(DateTime, DateTime)>[];
  FakeSource(this.devices, this.rows);

  @override
  Future<List<DeviceInfo>> fetchDevices() async {
    deviceFetches++;
    return devices;
  }

  @override
  Future<List<UsageRow>> fetchRows(DateTime from, DateTime to) async {
    rowFetches.add((from, to));
    return rows;
  }
}

class ThrowingSource implements DashboardSource {
  @override
  Future<List<DeviceInfo>> fetchDevices() async => throw Exception('offline');

  @override
  Future<List<UsageRow>> fetchRows(DateTime from, DateTime to) async =>
      throw Exception('offline');
}

final _today = dayOf(DateTime.now());
final _devices = [
  DeviceInfo(
    id: 'pc',
    name: 'My PC',
    platform: 'windows',
    lastSeenAt: DateTime.now().subtract(const Duration(minutes: 2)),
  ),
  const DeviceInfo(id: 'ph', name: 'My Phone', platform: 'android'),
];
final _rows = [
  UsageRow(
    deviceId: 'pc',
    day: _today,
    appId: 'chrome.exe',
    appName: 'chrome.exe',
    seconds: 3600,
  ),
  UsageRow(
    deviceId: 'ph',
    day: _today,
    appId: 'com.google.android.youtube',
    appName: 'YouTube',
    seconds: 1800,
  ),
];

Widget _app(DashboardSource source) => ProviderScope(
  overrides: [
    dashboardSourceProvider.overrideWithValue(source),
    // Signed out: no per-user cache is read or written.
    currentUserIdProvider.overrideWithValue(() => null),
  ],
  child: MaterialApp(theme: lightTheme, home: const DashboardScreen()),
);

void main() {
  _cacheTests();
  _localTests();
  _refreshButtonTest();
  _publishTests();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('formatDuration', () {
    expect(formatDuration(21720), '6h 02m');
    expect(formatDuration(2880), '48m');
    expect(formatDuration(30), '<1m');
  });

  test('formatAgo', () {
    final now = DateTime(2026, 1, 10, 12);
    expect(formatAgo(null, now), 'never');
    expect(
      formatAgo(now.subtract(const Duration(seconds: 30)), now),
      'just now',
    );
    expect(
      formatAgo(now.subtract(const Duration(minutes: 11)), now),
      '11 min ago',
    );
    expect(formatAgo(now.subtract(const Duration(hours: 5)), now), '5 h ago');
    expect(formatAgo(now.subtract(const Duration(days: 3)), now), '3 d ago');
  });

  testWidgets('today shows total and top app', (tester) async {
    await tester.pumpWidget(_app(FakeSource(_devices, _rows)));
    await tester.pumpAndSettle();
    expect(find.text('1h 30m'), findsOneWidget);
    expect(find.text('chrome.exe'), findsOneWidget);
    expect(find.text('Offline — showing last synced data'), findsNothing);
    expect(find.text('synced 2 min ago'), findsOneWidget);
    expect(find.text('synced never'), findsOneWidget);
  });
}

/// Lets real (FFI database) async work finish between frames.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

/// A store whose dashboard cache holds [_devices]/[_rows] for [cachedFor].
Future<LocalStore> _storeWithCache(
  WidgetTester tester, {
  String? cachedFor,
}) async {
  sqfliteFfiInit();
  late LocalStore store;
  await tester.runAsync(() async {
    store = await LocalStore.open(path: inMemoryDatabasePath);
    if (cachedFor != null) {
      await store.writeDashCache(cachedFor, encodeCache(_devices, _rows));
    }
  });
  return store;
}

Widget _appWithStore(
  DashboardSource source,
  LocalStore store, {
  String user = 'u1',
}) => ProviderScope(
  overrides: [
    dashboardSourceProvider.overrideWithValue(source),
    localStoreProvider.overrideWithValue(store),
    currentUserIdProvider.overrideWithValue(() => user),
  ],
  child: MaterialApp(theme: lightTheme, home: const DashboardScreen()),
);

void _cacheTests() {
  testWidgets("offline shows the user's cached data and banner", (
    tester,
  ) async {
    final store = await _storeWithCache(tester, cachedFor: 'u1');
    await tester.pumpWidget(_appWithStore(ThrowingSource(), store));
    await _settle(tester);
    expect(find.text('Offline — showing last synced data'), findsOneWidget);
    expect(find.text('1h 30m'), findsOneWidget);
    expect(find.text('chrome.exe'), findsOneWidget);
  });

  testWidgets("offline never shows another user's cache", (tester) async {
    final store = await _storeWithCache(tester, cachedFor: 'u2');
    await tester.pumpWidget(_appWithStore(ThrowingSource(), store));
    await _settle(tester);
    expect(find.text('Offline — showing last synced data'), findsNothing);
    expect(find.text('chrome.exe'), findsNothing);
    expect(find.text('1h 30m'), findsNothing);
  });

  testWidgets('a successful load caches the week for the user', (tester) async {
    final store = await _storeWithCache(tester);
    await tester.pumpWidget(_appWithStore(FakeSource(_devices, _rows), store));
    await _settle(tester);
    String? cached;
    await tester.runAsync(() async => cached = await store.readDashCache('u1'));
    expect(cached, encodeCache(_devices, _rows));
  });
}

void _localTests() {
  testWidgets('offline replaces this device rows with local totals', (
    tester,
  ) async {
    final store = await _storeWithCache(tester, cachedFor: 'u1');
    await tester.runAsync(() async {
      await store.replaceDay(_today, [
        const AppUsage(appId: 'code.exe', appName: 'code.exe', seconds: 600),
      ]);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dashboardSourceProvider.overrideWithValue(ThrowingSource()),
          deviceIdProvider.overrideWith((ref) => 'pc'),
          localStoreProvider.overrideWithValue(store),
          currentUserIdProvider.overrideWithValue(() => 'u1'),
        ],
        child: MaterialApp(theme: lightTheme, home: const DashboardScreen()),
      ),
    );
    await _settle(tester);
    expect(find.text('Offline — showing last synced data'), findsOneWidget);
    // Local pc 10m + cached ph 30m; the stale cached pc 1h is gone.
    expect(find.text('40m'), findsOneWidget);
    expect(find.text('code.exe'), findsOneWidget);
    expect(find.text('chrome.exe'), findsNothing);
    expect(find.text('YouTube'), findsOneWidget);
  });

  testWidgets('no cache and fetch fails shows retry', (tester) async {
    await tester.pumpWidget(_app(ThrowingSource()));
    await tester.pumpAndSettle();
    expect(
      find.text("Couldn't load usage. Pull down or tap Retry."),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
  });
}

class CountingSync implements SyncService {
  int calls = 0;

  @override
  Future<void> syncNow() async => calls++;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Returns [first] on the first fetchRows, [later] afterwards.
class ChangingSource implements DashboardSource {
  final List<UsageRow> first;
  final List<UsageRow> later;
  int fetches = 0;
  ChangingSource(this.first, this.later);

  @override
  Future<List<DeviceInfo>> fetchDevices() async => _devices;

  @override
  Future<List<UsageRow>> fetchRows(DateTime from, DateTime to) async =>
      fetches++ == 0 ? first : later;
}

void _refreshButtonTest() {
  testWidgets('refresh button syncs and reloads data', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final sync = CountingSync();
    final source = ChangingSource(_rows, [
      UsageRow(
        deviceId: 'pc',
        day: _today,
        appId: 'code.exe',
        appName: 'code.exe',
        seconds: 7200,
      ),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dashboardSourceProvider.overrideWithValue(source),
          syncServiceProvider.overrideWith((ref) async => sync),
          currentUserIdProvider.overrideWithValue(() => null),
        ],
        child: MaterialApp(theme: lightTheme, home: const DashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1h 30m'), findsOneWidget);

    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(sync.calls, 1);
    expect(find.text('2h 00m'), findsWidgets);
    expect(find.text('1h 30m'), findsNothing);
    expect(source.fetches, greaterThan(1));
    expect(find.text('code.exe'), findsOneWidget);
  });
}

class _FakeBridge implements WidgetBridge {
  final data = <String, String>{};
  final writes = <String>[];
  int updates = 0;

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    writes.add(key);
    data[key] = value;
  }

  @override
  Future<void> remove(String key) async => data.remove(key);

  @override
  Future<void> updateAll() async => updates++;
}

class _FailingSync implements SyncService {
  final Object error;
  int calls = 0;

  _FailingSync([Object? error]) : error = error ?? Exception('offline');

  @override
  Future<void> syncNow() async {
    calls++;
    throw error;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void _publishTests() {
  Future<_FakeBridge> pumpWithBridge(
    WidgetTester tester,
    SyncService sync, {
    bool android = true,
    FakeSource? source,
  }) async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    late LocalStore store;
    await tester.runAsync(() async {
      store = await LocalStore.open(path: inMemoryDatabasePath);
    });
    final bridge = _FakeBridge();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dashboardSourceProvider.overrideWithValue(
            source ?? FakeSource(_devices, _rows),
          ),
          syncServiceProvider.overrideWith((ref) async => sync),
          currentUserIdProvider.overrideWithValue(() => null),
          deviceIdProvider.overrideWith((ref) => 'pc'),
          localStoreProvider.overrideWithValue(store),
          widgetBridgeProvider.overrideWithValue(bridge),
          isAndroidProvider.overrideWithValue(android),
          isSignedInProvider.overrideWithValue(() => true),
        ],
        child: MaterialApp(theme: lightTheme, home: const DashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return bridge;
  }

  testWidgets('refresh button publishes the widget snapshot', (tester) async {
    final bridge = await pumpWithBridge(tester, CountingSync());
    expect(bridge.writes, isEmpty);

    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(bridge.writes, ['widget_snapshot']);
    expect(bridge.updates, 1);
  });

  testWidgets('pull-to-refresh publishes even when sync fails', (tester) async {
    final sync = _FailingSync();
    final bridge = await pumpWithBridge(tester, sync);

    await tester.fling(find.text('1h 30m'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(sync.calls, 1);
    expect(bridge.writes, ['widget_snapshot']);
    expect(bridge.updates, 1);
  });

  testWidgets('one week fetch serves both tabs and the widgets', (
    tester,
  ) async {
    final source = FakeSource(_devices, _rows);
    final bridge = await pumpWithBridge(tester, CountingSync(), source: source);
    final week = (DateTime(_today.year, _today.month, _today.day - 6), _today);
    expect(source.deviceFetches, 1);
    expect(source.rowFetches, [week]);

    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    expect(source.rowFetches, [week]);

    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(bridge.writes, ['widget_snapshot']);
    expect(source.deviceFetches, 2);
    expect(source.rowFetches, [week, week]);
  });

  testWidgets('a failed refresh names the reason in the snackbar', (
    tester,
  ) async {
    await pumpWithBridge(
      tester,
      _FailingSync(const SocketException('Failed host lookup')),
    );
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(
      find.text('Sync failed: no network — showing last data'),
      findsOneWidget,
    );
  });

  testWidgets('refresh does not publish off Android', (tester) async {
    final sync = CountingSync();
    final bridge = await pumpWithBridge(tester, sync, android: false);

    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(sync.calls, 1);
    expect(bridge.writes, isEmpty);
  });
}
