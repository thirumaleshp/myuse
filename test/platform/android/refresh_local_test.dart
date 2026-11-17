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
  Future<List<AppUsage>> collectDay(DateTime day) async {
    collected.add(day);
    return [AppUsage(appId: 'a', appName: 'A', seconds: 10)];
  }
}

void main() {
  late LocalStore store;
  setUp(() async {
    sqfliteFfiInit();
    store = await LocalStore.open(path: inMemoryDatabasePath);
  });

  test('granted: writes today and yesterday', () async {
    final c = FakeCollector(true);
    await androidRefreshLocal(store, c)();
    final today = dayOf(DateTime.now());
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    expect(c.collected, [today, yesterday]);
    expect(await store.dayTotals(today), hasLength(1));
    expect(await store.dayTotals(yesterday), hasLength(1));
  });

  test('not granted: writes nothing', () async {
    final c = FakeCollector(false);
    await androidRefreshLocal(store, c)();
    expect(c.collected, isEmpty);
    expect(await store.unsyncedDays(), isEmpty);
  });
}
