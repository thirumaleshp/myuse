import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/data/device_identity.dart';
import 'package:myuse/data/local_store.dart';
import 'package:myuse/data/sync_repository.dart';
import 'package:myuse/data/sync_service.dart';
import 'package:myuse/ui/providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeRepo implements SyncRepository {
  Object? uploadError;
  int touches = 0;

  @override
  Future<void> upsertDay(
    String deviceId,
    DateTime day,
    List<AppUsage> apps, {
    bool replace = false,
  }) async {
    final e = uploadError;
    if (e != null) throw e;
  }

  @override
  Future<void> touchDevice(String deviceId) async => touches++;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late LocalStore store;
  late FakeRepo repo;

  setUp(() async {
    sqfliteFfiInit();
    store = await LocalStore.open(path: inMemoryDatabasePath);
    repo = FakeRepo();
  });

  test('syncService is built once while listened to, disposed after', () async {
    var builds = 0;
    var disposes = 0;
    final c = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        syncRepositoryProvider.overrideWithValue(repo),
        deviceIdProvider.overrideWith((ref) {
          builds++;
          ref.onDispose(() => disposes++);
          return 'dev1';
        }),
      ],
    );
    addTearDown(c.dispose);

    final sub = c.listen(syncServiceProvider, (_, _) {});
    final a = await c.read(syncServiceProvider.future);
    final b = await c.read(syncServiceProvider.future);
    expect(identical(a, b), isTrue);
    expect(a.deviceId, 'dev1');
    expect(builds, 1);
    expect(disposes, 0);

    sub.close();
    await Future<void>.delayed(Duration.zero);
    expect(disposes, 1);
  });

  group('syncWithRecovery', () {
    late int builds;
    late bool failSetup;
    late ProviderContainer c;

    setUp(() {
      builds = 0;
      failSetup = false;
      c = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          syncRepositoryProvider.overrideWithValue(repo),
          deviceIdProvider.overrideWith((ref) async {
            builds++;
            if (failSetup) throw Exception('offline');
            return 'dev$builds';
          }),
        ],
      );
      addTearDown(c.dispose);
    });

    /// Holds the service like the signed-in gate does.
    void hold() {
      final sub = c.listen(syncServiceProvider, (_, _) {});
      addTearDown(sub.close);
    }

    test('failed device setup is not retried automatically', () async {
      failSetup = true;
      hold();
      await expectLater(c.read(syncServiceProvider.future), throwsA(anything));
      // Longer than Riverpod's default first retry delay (200 ms).
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(builds, 1);
    });

    test('a failed device setup is re-resolved for the next sync', () async {
      failSetup = true;
      hold();
      await expectLater(c.read(syncServiceProvider.future), throwsA(anything));
      // A sync while still offline fails too...
      await expectLater(
        syncWithRecovery(c.read, c.invalidate),
        throwsA(anything),
      );
      // ...and whatever it left to re-run settles while still offline.
      await expectLater(c.read(syncServiceProvider.future), throwsA(anything));
      failSetup = false;
      // The first sync once back online succeeds.
      await syncWithRecovery(c.read, c.invalidate);
      expect(repo.touches, 1);
      expect((await c.read(syncServiceProvider.future)).deviceId, 'dev$builds');
    });

    test(
      'a failed sync service build is re-resolved for the next sync',
      () async {
        var failService = true;
        final c = ProviderContainer(
          overrides: [
            deviceIdProvider.overrideWith((ref) => 'dev'),
            syncServiceProvider.overrideWith((ref) async {
              final deviceId = await ref.watch(deviceIdProvider.future);
              if (failService) throw Exception('no store');
              return SyncService(repo: repo, store: store, deviceId: deviceId);
            }),
          ],
        );
        addTearDown(c.dispose);
        final sub = c.listen(syncServiceProvider, (_, _) {});
        addTearDown(sub.close);
        await expectLater(
          c.read(syncServiceProvider.future),
          throwsA(anything),
        );
        failService = false;
        await syncWithRecovery(c.read, c.invalidate);
        expect(repo.touches, 1);
      },
    );

    test('a stale device is re-resolved for the next sync', () async {
      hold();
      await syncWithRecovery(c.read, c.invalidate);
      expect((await c.read(syncServiceProvider.future)).deviceId, 'dev1');

      await store.addDeltas([
        DayAppDelta(
          day: DateTime(2026, 11, 17),
          appId: 'a',
          appName: 'A',
          seconds: 5,
        ),
      ]);
      repo.uploadError = const StaleDeviceException('fk');
      await expectLater(
        syncWithRecovery(c.read, c.invalidate),
        throwsA(isA<StaleDeviceException>()),
      );
      repo.uploadError = null;
      await syncWithRecovery(c.read, c.invalidate);
      expect((await c.read(syncServiceProvider.future)).deviceId, 'dev2');
    });

    test('an ordinary upload failure keeps the device id', () async {
      hold();
      await syncWithRecovery(c.read, c.invalidate);
      await store.addDeltas([
        DayAppDelta(
          day: DateTime(2026, 11, 17),
          appId: 'a',
          appName: 'A',
          seconds: 5,
        ),
      ]);
      repo.uploadError = Exception('network');
      await expectLater(
        syncWithRecovery(c.read, c.invalidate),
        throwsException,
      );
      expect(builds, 1);
    });
  });
}
