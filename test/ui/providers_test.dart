import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/data/local_store.dart';
import 'package:myuse/data/sync_repository.dart';
import 'package:myuse/ui/providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeRepo implements SyncRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('syncService is built once while listened to, disposed after', () async {
    sqfliteFfiInit();
    final store = await LocalStore.open(path: inMemoryDatabasePath);
    var builds = 0;
    var disposes = 0;
    final c = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        syncRepositoryProvider.overrideWithValue(FakeRepo()),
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
}
