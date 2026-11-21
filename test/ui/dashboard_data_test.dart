import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/data/local_store.dart';
import 'package:myuse/ui/dashboard_data.dart';
import 'package:myuse/ui/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Offline implements Exception {}

/// A source whose every fetch fails, as when offline.
class _OfflineSource implements DashboardSource {
  int fetches = 0;

  @override
  Future<List<DeviceInfo>> fetchDevices() async {
    fetches++;
    throw _Offline();
  }

  @override
  Future<List<UsageRow>> fetchRows(DateTime from, DateTime to) async {
    fetches++;
    throw _Offline();
  }
}

void main() {
  final today = DateTime(2026, 11, 17);
  final from = DateTime(2026, 11, 11);
  const pc = DeviceInfo(id: 'pc', name: 'PC', platform: 'windows');

  UsageRow row(DateTime day, int s) =>
      UsageRow(deviceId: 'pc', day: day, appId: 'a', appName: 'A', seconds: s);

  final week = WeekData(
    from: from,
    to: today,
    devices: const [pc],
    rows: [row(from, 10), row(DateTime(2026, 11, 16), 20), row(today, 30)],
    offline: true,
  );

  test('the week range keeps every row', () {
    final d = week.forRange(DashRange.week);
    expect(d.range, DashRange.week);
    expect((d.from, d.to), (from, today));
    expect(d.rows, hasLength(3));
    expect(d.summary.totalSeconds, 60);
    expect(d.devices, [pc]);
    expect(d.offline, isTrue);
  });

  test('the old SharedPreferences cache keys are removed', () async {
    SharedPreferences.setMockInitialValues({
      'dash_cache_today': '{}',
      'dash_cache_week': '{}',
      'other': 'kept',
    });
    await removeLegacyDashCache();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'other'});
    // Nothing left to remove is fine too.
    await removeLegacyDashCache();
  });

  test('the today range is the week filtered to today', () {
    final d = week.forRange(DashRange.today);
    expect(d.range, DashRange.today);
    expect((d.from, d.to), (today, today));
    expect(d.rows.map((r) => r.seconds), [30]);
    expect(d.summary.totalSeconds, 30);
    expect(d.offline, isTrue);
  });

  group('weekDataProvider offline', () {
    late _OfflineSource source;

    setUp(() => source = _OfflineSource());

    /// Holds the week like the dashboard does.
    ProviderContainer hold(List<Override> overrides) {
      final c = ProviderContainer(
        overrides: [
          dashboardSourceProvider.overrideWithValue(source),
          ...overrides,
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(weekDataProvider, (_, _) {});
      addTearDown(sub.close);
      return c;
    }

    test('with no cache fails fast instead of retrying', () async {
      final c = hold([currentUserIdProvider.overrideWithValue(() => null)]);
      await expectLater(
        c.read(weekDataProvider.future).timeout(const Duration(seconds: 2)),
        throwsA(isA<_Offline>()),
      );
      // Longer than Riverpod's default first retry delay (200 ms).
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(source.fetches, 1);
    });

    test('with a cache still shows it', () async {
      sqfliteFfiInit();
      final store = await LocalStore.open(path: inMemoryDatabasePath);
      await store.writeDashCache(
        'u1',
        encodeCache(const [pc], [row(today, 30)]),
      );
      final c = hold([
        localStoreProvider.overrideWithValue(store),
        currentUserIdProvider.overrideWithValue(() => 'u1'),
        deviceIdProvider.overrideWith((ref) => 'ph'),
      ]);
      final w = await c
          .read(weekDataProvider.future)
          .timeout(const Duration(seconds: 2));
      expect(w.offline, isTrue);
      expect(w.devices.map((d) => d.id), ['pc']);
      expect(w.rows.map((r) => (r.deviceId, r.seconds)), [('pc', 30)]);
    });
  });
}
