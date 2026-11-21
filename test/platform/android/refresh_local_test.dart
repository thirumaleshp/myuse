import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/day.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/data/local_store.dart';
import 'package:myuse/platform/android/android_channel.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeCollector extends AndroidCollector {
  final bool granted;
  final collected = <DateTime>[];
  FakeCollector(this.granted);

  @override
  Future<bool> hasPermission() async => granted;

  @override
  Future<Map<DateTime, List<AppUsage>>> collectDays(List<DateTime> days) async {
    collected.addAll(days);
    return {
      for (final d in days)
        d: [AppUsage(appId: 'a', appName: 'A', seconds: 10)],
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

  test('granted, 2 days: writes today and yesterday', () async {
    final c = FakeCollector(true);
    await androidRefreshLocal(store, c, days: 2)();
    final days = lastDays(2);
    expect(c.collected, days);
    for (final d in days) {
      expect(await store.dayTotals(d), hasLength(1));
    }
  });

  test('granted, 7 days: writes today and the 6 days before', () async {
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
}
