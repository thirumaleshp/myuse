import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/day.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/data/local_store.dart';
import 'package:myuse/platform/android/android_channel.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeCollector extends AndroidCollector {
  final bool granted;
  final collected = <DateTime>[];

  /// Seconds of app 'a' per collected day; 10 unless set, no usage when 0.
  final seconds = <DateTime, int>{};
  FakeCollector(this.granted);

  @override
  Future<bool> hasPermission() async => granted;

  @override
  Future<Map<DateTime, List<AppUsage>>> collectDays(List<DateTime> days) async {
    collected.addAll(days);
    return {
      for (final d in days)
        d: [
          if ((seconds[d] ?? 10) > 0)
            AppUsage(appId: 'a', appName: 'A', seconds: seconds[d] ?? 10),
        ],
    };
  }
}

void main() {
  late LocalStore store;
  setUp(() async {
    sqfliteFfiInit();
    store = await LocalStore.open(path: inMemoryDatabasePath);
  });

  List<DateTime> lastDays(int n) {
    final today = dayOf(DateTime.now());
    return [
      for (var i = 0; i < n; i++)
        DateTime(today.year, today.month, today.day - i),
    ];
  }

  Future<void> syncAll() async {
    for (final d in await store.unsyncedDays()) {
      await store.markSynced(d);
    }
  }

  test('granted, 2 days: writes today and yesterday', () async {
    final c = FakeCollector(true);
    await androidRefreshLocal(store, c, days: 2)();
    final days = lastDays(2);
    expect(c.collected, days);
    for (final d in days) {
      expect(await store.dayTotals(d), hasLength(1));
    }
  });

  test('granted, 7 days, nothing collected yet: writes all 7', () async {
    final c = FakeCollector(true);
    await androidRefreshLocal(store, c, days: 7)();
    final days = lastDays(7);
    expect(c.collected, days);
    expect(await store.unsyncedDays(), days.reversed.toList());
  });

  test('not granted: writes nothing', () async {
    final c = FakeCollector(false);
    await androidRefreshLocal(store, c, days: 7)();
    expect(c.collected, isEmpty);
    expect(await store.unsyncedDays(), isEmpty);
  });

  test('older days already collected and synced are left alone', () async {
    await androidRefreshLocal(store, FakeCollector(true), days: 7)();
    await syncAll();
    final c = FakeCollector(true);
    await androidRefreshLocal(store, c, days: 7)();
    expect(c.collected, lastDays(2));
  });

  test('an older day never collected is collected', () async {
    final days = lastDays(7);
    await androidRefreshLocal(store, FakeCollector(true), days: 7)();
    await syncAll();
    // Simulate a day that has no record at all (e.g. after clearAll).
    await store.clearAll();
    await store.replaceDay(days[4], const [
      AppUsage(appId: 'a', appName: 'A', seconds: 10),
    ]);
    await syncAll();
    final c = FakeCollector(true);
    await androidRefreshLocal(store, c, days: 7)();
    expect(c.collected, [...days.take(4), ...days.skip(5)]);
  });

  test('an older day with no usage is collected only once', () async {
    final days = lastDays(7);
    await androidRefreshLocal(
      store,
      FakeCollector(true)..seconds[days[3]] = 0,
      days: 7,
    )();
    await syncAll();
    final c = FakeCollector(true)..seconds[days[3]] = 0;
    await androidRefreshLocal(store, c, days: 7)();
    expect(c.collected, lastDays(2));
  });

  test('an older day not uploaded yet is collected again', () async {
    // Collected mid-day while offline, then not opened for days: the tail
    // of that day is still missing and it never reached the server.
    final days = lastDays(7);
    await androidRefreshLocal(store, FakeCollector(true), days: 7)();
    await syncAll();
    await store.markDirty(days[3]);
    final c = FakeCollector(true);
    await androidRefreshLocal(store, c, days: 7)();
    expect(c.collected, [days[0], days[1], days[3]]);
  });

  test('an older day never shrinks', () async {
    final days = lastDays(7);
    final first = FakeCollector(true)..seconds[days[3]] = 500;
    await androidRefreshLocal(store, first, days: 7)();
    // Android trimmed the start of that day's events.
    final again = FakeCollector(true)..seconds[days[3]] = 200;
    await androidRefreshLocal(store, again, days: 7)();
    expect(again.collected, contains(days[3]));
    expect((await store.dayTotals(days[3])).single.seconds, 500);
  });

  test('an older day can grow', () async {
    final days = lastDays(7);
    await androidRefreshLocal(
      store,
      FakeCollector(true)..seconds[days[3]] = 200,
      days: 7,
    )();
    await androidRefreshLocal(
      store,
      FakeCollector(true)..seconds[days[3]] = 500,
      days: 7,
    )();
    expect((await store.dayTotals(days[3])).single.seconds, 500);
  });

  test('today and yesterday always take the fresh numbers', () async {
    final days = lastDays(2);
    await androidRefreshLocal(
      store,
      FakeCollector(true)
        ..seconds[days[0]] = 500
        ..seconds[days[1]] = 500,
      days: 2,
    )();
    await androidRefreshLocal(
      store,
      FakeCollector(true)
        ..seconds[days[0]] = 100
        ..seconds[days[1]] = 100,
      days: 2,
    )();
    expect((await store.dayTotals(days[0])).single.seconds, 100);
    expect((await store.dayTotals(days[1])).single.seconds, 100);
  });
}
