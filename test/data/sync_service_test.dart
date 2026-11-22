import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/data/local_store.dart';
import 'package:myuse/data/sync_repository.dart';
import 'package:myuse/data/sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeUploader implements UsageUploader {
  bool fail = false;
  Future<void> Function()? onUpsert;
  final upserts = <DateTime>[];
  final replaceFlags = <bool>[];
  int touches = 0;

  @override
  Future<void> upsertDay(
    String deviceId,
    DateTime day,
    List<AppUsage> apps, {
    bool replace = false,
  }) async {
    await onUpsert?.call();
    if (fail) throw Exception('network');
    upserts.add(day);
    replaceFlags.add(replace);
  }

  @override
  Future<void> touchDevice(String deviceId) async => touches++;
}

/// Delegates to a real store; dayTotals throws once when [failDayTotals].
class FlakyStore implements LocalStore {
  final LocalStore inner;
  bool failDayTotals = false;
  FlakyStore(this.inner);

  @override
  Future<List<AppUsage>> dayTotals(DateTime day) async {
    if (failDayTotals) {
      failDayTotals = false;
      throw StateError('db');
    }
    return inner.dayTotals(day);
  }

  @override
  Future<void> addDeltas(List<DayAppDelta> d) => inner.addDeltas(d);
  @override
  Future<bool> replaceDay(
    DateTime day,
    List<AppUsage> a, {
    bool neverShrink = false,
    bool complete = false,
  }) => inner.replaceDay(day, a, neverShrink: neverShrink, complete: complete);
  @override
  Future<Set<DateTime>> collectedDays() => inner.collectedDays();
  @override
  Future<Set<DateTime>> completeDays() => inner.completeDays();
  @override
  Future<List<DateTime>> unsyncedDays() => inner.unsyncedDays();
  @override
  Future<void> markSynced(DateTime day) => inner.markSynced(day);
  @override
  Future<void> markDirty(DateTime day) => inner.markDirty(day);
  @override
  Future<void> clearAll() => inner.clearAll();
  @override
  Future<String?> readDashCache(String userId) => inner.readDashCache(userId);
  @override
  Future<bool> writeDashCache(String userId, String json) =>
      inner.writeDashCache(userId, json);
  @override
  Future<void> close() => inner.close();
}

void main() {
  final day = DateTime(2026, 11, 17);
  late LocalStore store;
  late FakeUploader fake;
  late SyncService svc;

  DayAppDelta delta(int s) =>
      DayAppDelta(day: day, appId: 'chrome', appName: 'Chrome', seconds: s);

  setUp(() async {
    sqfliteFfiInit();
    store = await LocalStore.open(path: inMemoryDatabasePath);
    fake = FakeUploader();
    svc = SyncService(repo: fake, store: store, deviceId: 'dev');
    await store.addDeltas([delta(5)]);
  });

  test('sync marks days synced on success', () async {
    await svc.syncNow();
    expect(await store.unsyncedDays(), isEmpty);
    expect(fake.upserts, [day]);
    expect(fake.touches, 1);
  });

  test('uploads add to the server day unless replaceDays is set', () async {
    await svc.syncNow();
    expect(fake.replaceFlags, [false]);

    await store.addDeltas([delta(1)]);
    final android = SyncService(
      repo: fake,
      store: store,
      deviceId: 'dev',
      replaceDays: true,
    );
    await android.syncNow();
    expect(fake.replaceFlags, [false, true]);
  });

  test('failed upsert leaves day dirty', () async {
    fake.fail = true;
    await expectLater(svc.syncNow(), throwsException);
    expect(await store.unsyncedDays(), [day]);
    expect(fake.touches, 0);
  });

  test('dayTotals failure re-dirties day', () async {
    final flaky = FlakyStore(store)..failDayTotals = true;
    final s = SyncService(repo: fake, store: flaky, deviceId: 'dev');
    await expectLater(s.syncNow(), throwsStateError);
    expect(await store.unsyncedDays(), [day]);
    await s.syncNow();
    expect(await store.unsyncedDays(), isEmpty);
    expect(fake.upserts, [day]);
  });

  test('failure on first day does not upload later days', () async {
    final later = DateTime(2026, 11, 18);
    await store.addDeltas([
      DayAppDelta(day: later, appId: 'a', appName: 'A', seconds: 1),
    ]);
    fake.fail = true;
    await expectLater(svc.syncNow(), throwsException);
    expect(fake.upserts, isEmpty);
    expect(await store.unsyncedDays(), [day, later]);
  });

  test('syncNow can run again after a failure', () async {
    fake.fail = true;
    await expectLater(svc.syncNow(), throwsException);
    fake.fail = false;
    await svc.syncNow();
    expect(await store.unsyncedDays(), isEmpty);
    expect(fake.upserts, [day]);
  });

  test('delta arriving after read keeps day dirty', () async {
    fake.onUpsert = () => store.addDeltas([delta(3)]);
    await svc.syncNow();
    expect(await store.unsyncedDays(), [day]);
  });

  test('refreshLocal runs before syncing', () async {
    var ran = false;
    final s = SyncService(
      repo: fake,
      store: store,
      deviceId: 'dev',
      refreshLocal: () async => ran = true,
    );
    await s.syncNow();
    expect(ran, isTrue);
  });

  test('refreshLocal failure still uploads dirty days', () async {
    final s = SyncService(
      repo: fake,
      store: store,
      deviceId: 'dev',
      refreshLocal: () async => throw Exception('MissingPluginException'),
    );
    await s.syncNow();
    expect(fake.upserts, [day]);
    expect(fake.touches, 1);
    expect(await store.unsyncedDays(), isEmpty);
  });

  test('refreshLocal failure plus upload failure still throws', () async {
    fake.fail = true;
    final s = SyncService(
      repo: fake,
      store: store,
      deviceId: 'dev',
      refreshLocal: () async => throw StateError('refresh'),
    );
    await expectLater(s.syncNow(), throwsException);
    expect(await store.unsyncedDays(), [day]);
  });

  test('concurrent syncNow returns the in-flight future', () async {
    final gate = Completer<void>();
    fake.onUpsert = () => gate.future;
    final a = svc.syncNow();
    final b = svc.syncNow();
    expect(identical(a, b), isTrue);
    gate.complete();
    await a;
    expect(fake.upserts, hasLength(1));
    await svc.syncNow(); // a new run is allowed afterwards
  });
}
