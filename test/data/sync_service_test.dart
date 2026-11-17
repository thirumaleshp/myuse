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
  int touches = 0;

  @override
  Future<void> upsertDay(
    String deviceId,
    DateTime day,
    List<AppUsage> apps,
  ) async {
    await onUpsert?.call();
    if (fail) throw Exception('network');
    upserts.add(day);
  }

  @override
  Future<void> touchDevice(String deviceId) async => touches++;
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

  test('failed upsert leaves day dirty', () async {
    fake.fail = true;
    await svc.syncNow();
    expect(await store.unsyncedDays(), [day]);
    expect(fake.touches, 0);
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
