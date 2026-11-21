import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/data/local_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final day = DateTime(2026, 11, 17);
  late LocalStore store;

  DayAppDelta d(String id, int s, {DateTime? at, String? name}) =>
      DayAppDelta(day: at ?? day, appId: id, appName: name ?? id, seconds: s);

  setUp(() async {
    sqfliteFfiInit();
    store = await LocalStore.open(path: inMemoryDatabasePath);
  });

  test('addDeltas accumulates', () async {
    await store.addDeltas([d('chrome', 5)]);
    await store.addDeltas([d('chrome', 5)]);
    final t = await store.dayTotals(day);
    expect(t, [
      const AppUsage(appId: 'chrome', appName: 'chrome', seconds: 10),
    ]);
  });

  test('addDeltas with duplicate keys in one batch sums them', () async {
    await store.addDeltas([d('chrome', 5), d('chrome', 7), d('code', 1)]);
    final t = await store.dayTotals(day);
    expect(t.firstWhere((a) => a.appId == 'chrome').seconds, 12);
    expect(t.firstWhere((a) => a.appId == 'code').seconds, 1);
  });

  test('dayTotals sorts by seconds descending', () async {
    await store.addDeltas([d('a', 1), d('b', 9), d('c', 5)]);
    final t = await store.dayTotals(day);
    expect(t.map((e) => e.appId), ['b', 'c', 'a']);
  });

  test('replaceDay overwrites', () async {
    await store.addDeltas([d('chrome', 5), d('code', 3)]);
    await store.replaceDay(day, [
      const AppUsage(appId: 'slack', appName: 'Slack', seconds: 20),
    ]);
    final t = await store.dayTotals(day);
    expect(t, [const AppUsage(appId: 'slack', appName: 'Slack', seconds: 20)]);
  });

  group('replaceDay change detection', () {
    const slack = AppUsage(appId: 'slack', appName: 'Slack', seconds: 20);
    const code = AppUsage(appId: 'code', appName: 'Code', seconds: 5);

    test('a new day is a change and is marked dirty', () async {
      expect(await store.replaceDay(day, [slack]), isTrue);
      expect(await store.unsyncedDays(), [day]);
    });

    test('the same apps again change nothing and stay synced', () async {
      await store.replaceDay(day, [slack, code]);
      await store.markSynced(day);
      // Same set in another order.
      expect(await store.replaceDay(day, [code, slack]), isFalse);
      expect(await store.unsyncedDays(), isEmpty);
      expect(await store.dayTotals(day), [slack, code]);
    });

    test('different seconds, names or apps are a change', () async {
      await store.replaceDay(day, [slack]);
      await store.markSynced(day);
      expect(
        await store.replaceDay(day, [
          const AppUsage(appId: 'slack', appName: 'Slack', seconds: 21),
        ]),
        isTrue,
      );
      await store.markSynced(day);
      expect(
        await store.replaceDay(day, [
          const AppUsage(appId: 'slack', appName: 'Slack 2', seconds: 21),
        ]),
        isTrue,
      );
      await store.markSynced(day);
      expect(await store.replaceDay(day, [slack, code]), isTrue);
      await store.markSynced(day);
      expect(await store.replaceDay(day, [code]), isTrue);
      expect(await store.unsyncedDays(), [day]);
      expect(await store.dayTotals(day), [code]);
    });

    test('an empty day replaced with nothing is no change', () async {
      expect(await store.replaceDay(day, const []), isFalse);
      expect(await store.unsyncedDays(), isEmpty);
    });

    test('replacing with nothing records the day as collected', () async {
      await store.replaceDay(day, const []);
      expect(await store.collectedDays(), {day});
      expect(await store.unsyncedDays(), isEmpty);
    });

    test('no change leaves a pending dirty flag set', () async {
      await store.replaceDay(day, [slack]);
      expect(await store.replaceDay(day, [slack]), isFalse);
      expect(await store.unsyncedDays(), [day]);
    });
  });

  test('unsynced day stays unsynced until marked', () async {
    await store.addDeltas([d('chrome', 5)]);
    expect(await store.unsyncedDays(), [day]);
    await store.markSynced(day);
    expect(await store.unsyncedDays(), isEmpty);
    await store.addDeltas([d('chrome', 1)]);
    expect(await store.unsyncedDays(), [day]);
  });

  test('markDirty re-flags a synced day', () async {
    await store.addDeltas([d('chrome', 5)]);
    await store.markSynced(day);
    await store.markDirty(day);
    expect(await store.unsyncedDays(), [day]);
  });

  test('unsyncedDays ascending', () async {
    final d1 = DateTime(2026, 11, 15);
    await store.addDeltas([d('a', 1, at: day), d('a', 1, at: d1)]);
    expect(await store.unsyncedDays(), [d1, day]);
  });

  group('replaceDay neverShrink', () {
    const big = AppUsage(appId: 'a', appName: 'A', seconds: 50);
    const small = AppUsage(appId: 'b', appName: 'B', seconds: 20);

    test('keeps a larger stored day and leaves it clean', () async {
      await store.replaceDay(day, [big]);
      await store.markSynced(day);
      expect(await store.replaceDay(day, [small], neverShrink: true), isFalse);
      expect(await store.dayTotals(day), [big]);
      expect(await store.unsyncedDays(), isEmpty);
    });

    test('takes a larger or equal total', () async {
      await store.replaceDay(day, [small]);
      expect(await store.replaceDay(day, [big], neverShrink: true), isTrue);
      expect(await store.dayTotals(day), [big]);
      const same = AppUsage(appId: 'c', appName: 'C', seconds: 50);
      expect(await store.replaceDay(day, [same], neverShrink: true), isTrue);
      expect(await store.dayTotals(day), [same]);
    });

    test('without it a day can shrink', () async {
      await store.replaceDay(day, [big]);
      expect(await store.replaceDay(day, [small]), isTrue);
      expect(await store.dayTotals(day), [small]);
    });
  });

  test('collectedDays lists every day with a record', () async {
    final d1 = DateTime(2026, 11, 15);
    expect(await store.collectedDays(), isEmpty);
    await store.replaceDay(day, const [
      AppUsage(appId: 'a', appName: 'A', seconds: 1),
    ]);
    await store.addDeltas([d('a', 1, at: d1)]);
    await store.markSynced(d1);
    expect(await store.collectedDays(), {d1, day});
  });

  group('complete flag', () {
    const slack = AppUsage(appId: 'slack', appName: 'Slack', seconds: 20);
    const big = AppUsage(appId: 'a', appName: 'A', seconds: 50);
    const small = AppUsage(appId: 'b', appName: 'B', seconds: 20);

    test('a day is not complete unless replaceDay says so', () async {
      await store.replaceDay(day, [slack]);
      expect(await store.completeDays(), isEmpty);
      await store.replaceDay(DateTime(2026, 11, 16), [slack], complete: true);
      expect(await store.completeDays(), {DateTime(2026, 11, 16)});
    });

    test('is set even when the totals are unchanged', () async {
      await store.replaceDay(day, [slack]);
      await store.markSynced(day);
      expect(await store.replaceDay(day, [slack], complete: true), isFalse);
      expect(await store.completeDays(), {day});
      expect(await store.unsyncedDays(), isEmpty);
    });

    test('is set for an empty day', () async {
      expect(await store.replaceDay(day, const [], complete: true), isFalse);
      expect(await store.completeDays(), {day});
    });

    test('is set when neverShrink keeps the stored day', () async {
      await store.replaceDay(day, [big]);
      expect(
        await store.replaceDay(day, [small], neverShrink: true, complete: true),
        isFalse,
      );
      expect(await store.completeDays(), {day});
      expect(await store.dayTotals(day), [big]);
    });

    test('follows the latest collection', () async {
      await store.replaceDay(day, [slack], complete: true);
      await store.replaceDay(day, [slack]);
      expect(await store.completeDays(), isEmpty);
    });

    test('survives markSynced and markDirty', () async {
      await store.replaceDay(day, [small], complete: true);
      await store.markSynced(day);
      expect(await store.completeDays(), {day});
      await store.markDirty(day);
      expect(await store.unsyncedDays(), [day]);
      expect(await store.completeDays(), {day});
    });

    test('is cleared by clearAll', () async {
      await store.replaceDay(day, [slack], complete: true);
      await store.clearAll();
      expect(await store.completeDays(), isEmpty);
    });

    test('a version 2 database is upgraded in place', () async {
      final dir = await Directory.systemTemp.createTemp('myuse_v2');
      addTearDown(() => dir.delete(recursive: true));
      final path = p.join(dir.path, 'myuse.db');
      final v2 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE usage(day TEXT, app_id TEXT, app_name TEXT, '
              'seconds INTEGER, PRIMARY KEY(day, app_id))',
            );
            await db.execute(
              'CREATE TABLE day_state(day TEXT PRIMARY KEY, dirty INTEGER)',
            );
            await db.execute(
              'CREATE TABLE dash_cache(user_id TEXT PRIMARY KEY, json TEXT)',
            );
          },
        ),
      );
      await v2.insert('usage', {
        'day': '2026-11-17',
        'app_id': 'a',
        'app_name': 'A',
        'seconds': 9,
      });
      await v2.insert('day_state', {'day': '2026-11-17', 'dirty': 0});
      await v2.insert('day_state', {'day': '2026-11-16', 'dirty': 1});
      await v2.insert('dash_cache', {'user_id': 'u1', 'json': '{}'});
      await v2.close();

      final upgraded = await LocalStore.open(path: path);
      addTearDown(upgraded.close);
      expect(await upgraded.dayTotals(day), [
        const AppUsage(appId: 'a', appName: 'A', seconds: 9),
      ]);
      expect(await upgraded.collectedDays(), {day, DateTime(2026, 11, 16)});
      expect(await upgraded.unsyncedDays(), [DateTime(2026, 11, 16)]);
      expect(await upgraded.readDashCache('u1'), '{}');
      // Days collected before the upgrade are not known to be complete.
      expect(await upgraded.completeDays(), isEmpty);
      await upgraded.replaceDay(day, [slack], complete: true);
      expect(await upgraded.completeDays(), {day});
    });
  });

  group('dashboard cache', () {
    test('is kept per user', () async {
      expect(await store.readDashCache('u1'), isNull);
      await store.writeDashCache('u1', '{"a":1}');
      await store.writeDashCache('u2', '{"b":2}');
      expect(await store.readDashCache('u1'), '{"a":1}');
      expect(await store.readDashCache('u2'), '{"b":2}');
      await store.writeDashCache('u1', '{"a":3}');
      expect(await store.readDashCache('u1'), '{"a":3}');
    });

    test('an unchanged cache is not written again', () async {
      expect(await store.writeDashCache('u1', '{"a":1}'), isTrue);
      expect(await store.writeDashCache('u1', '{"a":1}'), isFalse);
      expect(await store.writeDashCache('u1', '{"a":2}'), isTrue);
    });

    test('survives clearAll (it is per user already)', () async {
      await store.writeDashCache('u1', '{"a":1}');
      await store.clearAll();
      expect(await store.readDashCache('u1'), '{"a":1}');
    });

    test('a version 1 database is upgraded in place', () async {
      final dir = await Directory.systemTemp.createTemp('myuse_v1');
      addTearDown(() => dir.delete(recursive: true));
      final path = p.join(dir.path, 'myuse.db');
      final v1 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE usage(day TEXT, app_id TEXT, app_name TEXT, '
              'seconds INTEGER, PRIMARY KEY(day, app_id))',
            );
            await db.execute(
              'CREATE TABLE day_state(day TEXT PRIMARY KEY, dirty INTEGER)',
            );
          },
        ),
      );
      await v1.insert('usage', {
        'day': '2026-11-17',
        'app_id': 'a',
        'app_name': 'A',
        'seconds': 9,
      });
      await v1.insert('day_state', {'day': '2026-11-17', 'dirty': 1});
      await v1.close();

      final upgraded = await LocalStore.open(path: path);
      addTearDown(upgraded.close);
      expect(await upgraded.dayTotals(day), [
        const AppUsage(appId: 'a', appName: 'A', seconds: 9),
      ]);
      expect(await upgraded.unsyncedDays(), [day]);
      await upgraded.writeDashCache('u1', '{}');
      expect(await upgraded.readDashCache('u1'), '{}');
    });
  });

  test('clearAll removes every day and dirty flag', () async {
    await store.addDeltas([d('a', 1), d('b', 2, at: DateTime(2026, 11, 16))]);
    await store.clearAll();
    expect(await store.dayTotals(day), isEmpty);
    expect(await store.dayTotals(DateTime(2026, 11, 16)), isEmpty);
    expect(await store.unsyncedDays(), isEmpty);
  });

  test('each open gives a fresh database', () async {
    await store.addDeltas([d('chrome', 5)]);
    final other = await LocalStore.open(path: inMemoryDatabasePath);
    expect(await other.dayTotals(day), isEmpty);
  });

  group('Android SQL', () {
    // Android runs its system SQLite (3.9-3.22 on minSdk 24); FFI bundles a
    // modern one. So each statement is run here to show it is valid against
    // the schema, and checked for the newer syntax it could slip into.
    final sql = LocalStore.androidSql;

    Future<Database> rawDb() async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      addTearDown(db.close);
      return db;
    }

    Future<void> runWrites(Database db) async {
      for (final s in sql.write) {
        final args = List.filled('?'.allMatches(s).length, '2026-11-17');
        await db.execute(s, args);
      }
    }

    test('runs on a new database', () async {
      final db = await rawDb();
      for (final s in sql.create) {
        await db.execute(s);
      }
      await runWrites(db);
    });

    test('runs on a version 1 database after the upgrades', () async {
      final db = await rawDb();
      await db.execute(
        'CREATE TABLE usage(day TEXT, app_id TEXT, app_name TEXT, '
        'seconds INTEGER, PRIMARY KEY(day, app_id))',
      );
      await db.execute(
        'CREATE TABLE day_state(day TEXT PRIMARY KEY, dirty INTEGER)',
      );
      for (final s in sql.upgrade) {
        await db.execute(s);
      }
      await runWrites(db);
    });

    test('has no UPSERT (3.24) or RETURNING (3.35)', () {
      for (final s in [...sql.create, ...sql.upgrade, ...sql.write]) {
        expect(s.toUpperCase(), isNot(contains('ON CONFLICT')));
        expect(s.toUpperCase(), isNot(contains('RETURNING')));
      }
    });
  });

  test('markDirty on a never-seen day flags it', () async {
    await store.markDirty(day);
    expect(await store.unsyncedDays(), [day]);
  });

  test('open without a path uses the app support directory', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final support = await Directory.systemTemp.createTemp('myuse_support');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationSupportDirectory') return support.path;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final s = await LocalStore.open();
    await s.replaceDay(day, const [
      AppUsage(appId: 'a', appName: 'A', seconds: 1),
    ]);
    expect(File(p.join(support.path, 'myuse.db')).existsSync(), isTrue);
  });
}
