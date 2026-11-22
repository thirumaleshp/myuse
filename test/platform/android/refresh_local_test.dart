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
    // Simulate days that have no record at all (e.g. after clearAll), except
    // days[4], collected after it ended.
    await store.clearAll();
    await store.replaceDay(
      days[4],
      const [AppUsage(appId: 'a', appName: 'A', seconds: 10)],
      complete: true,
    );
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

  test('a complete older day not uploaded yet is left to the upload', () async {
    // Collected after it ended, so there is nothing more to collect; the
    // sync uploads what is stored.
    final days = lastDays(7);
    await androidRefreshLocal(store, FakeCollector(true), days: 7)();
    await syncAll();
    await store.markDirty(days[3]);
    final c = FakeCollector(true);
    await androidRefreshLocal(store, c, days: 7)();
    expect(c.collected, lastDays(2));
    expect(await store.unsyncedDays(), contains(days[3]));
  });

  group('complete days', () {
    // A fixed clock, so these don't depend on when the test runs.
    final x = DateTime(2026, 11, 10);
    DateTime dayAt(int offset) => DateTime(x.year, x.month, x.day + offset);
    DateTime Function() clock(int offset, int hour) =>
        () => DateTime(x.year, x.month, x.day + offset, hour);

    test('every day before today is marked complete', () async {
      await androidRefreshLocal(
        store,
        FakeCollector(true),
        days: 7,
        now: clock(0, 12),
      )();
      expect(await store.completeDays(), {
        for (var i = 1; i < 7; i++) dayAt(-i),
      });
    });

    test('a day collected as today is collected again and grows', () async {
      // Collected at noon on x, then the phone is off all of the next day,
      // so x was never collected after it ended.
      await androidRefreshLocal(
        store,
        FakeCollector(true)..seconds[x] = 100,
        days: 7,
        now: clock(0, 12),
      )();
      await syncAll();

      final later = FakeCollector(true)..seconds[x] = 300;
      await androidRefreshLocal(store, later, days: 7, now: clock(2, 9))();
      expect(later.collected, [dayAt(2), dayAt(1), x]);
      expect((await store.dayTotals(x)).single.seconds, 300);
      expect(await store.unsyncedDays(), contains(x));
      expect(await store.completeDays(), contains(x));

      final again = FakeCollector(true);
      await androidRefreshLocal(store, again, days: 7, now: clock(2, 10))();
      expect(again.collected, [dayAt(2), dayAt(1)]);
    });

    test('an incomplete older day still never shrinks', () async {
      await androidRefreshLocal(
        store,
        FakeCollector(true)..seconds[x] = 300,
        days: 7,
        now: clock(0, 12),
      )();
      // Android trimmed the start of x's events.
      final later = FakeCollector(true)..seconds[x] = 200;
      await androidRefreshLocal(store, later, days: 7, now: clock(2, 9))();
      expect(later.collected, contains(x));
      expect((await store.dayTotals(x)).single.seconds, 300);
      // Kept as is, but complete: collecting it again would not help.
      expect(await store.completeDays(), contains(x));
    });

    test('an incomplete day older than the range is left alone', () async {
      await androidRefreshLocal(
        store,
        FakeCollector(true),
        days: 7,
        now: clock(0, 12),
      )();
      final c = FakeCollector(true);
      await androidRefreshLocal(store, c, days: 7, now: clock(7, 12))();
      expect(c.collected, [for (var i = 0; i < 7; i++) dayAt(7 - i)]);
    });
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
