import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/data/device_identity.dart';
import 'package:myuse/data/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _fk = PostgrestException(message: 'fk', code: '23503');
const _rls = PostgrestException(message: 'rls', code: '42501');

class FakeRegistrar implements DeviceRegistrar {
  @override
  String? currentUserId = 'u1';
  int failures = 0;
  final registered = <String>[];

  @override
  Future<void> registerDevice(String id, String name, String platform) async {
    registered.add(id);
    if (failures > 0) {
      failures--;
      throw Exception('timeout');
    }
  }
}

void main() {
  group('ensure', () {
    late FakeRegistrar repo;
    var counter = 0;
    String newId() => 'id${++counter}';

    Future<String> ensure() => DeviceIdentity.ensure(
      repo,
      platform: 'android',
      defaultName: 'My Phone',
      newId: newId,
    );

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      repo = FakeRegistrar();
      counter = 0;
    });

    test('registers once and then returns the stored id', () async {
      expect(await ensure(), 'id1');
      expect(await ensure(), 'id1');
      expect(repo.registered, ['id1']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('device_id'), 'id1');
      expect(prefs.getString('device_user'), 'u1');
      expect(prefs.getString('device_pending_id'), isNull);
    });

    test('a retry after a failed registration reuses the pending id', () async {
      repo.failures = 2;
      await expectLater(ensure(), throwsException);
      await expectLater(ensure(), throwsException);
      final prefs = await SharedPreferences.getInstance();
      // Not confirmed yet, so nothing uses it (e.g. the worker).
      expect(prefs.getString('device_id'), isNull);
      expect(await ensure(), 'id1');
      expect(repo.registered, ['id1', 'id1', 'id1']);
      expect(prefs.getString('device_id'), 'id1');
    });

    test('a pending id is never reused for another user', () async {
      repo.failures = 1;
      await expectLater(ensure(), throwsException);
      repo.currentUserId = 'u2';
      expect(await ensure(), 'id2');
      expect(repo.registered, ['id1', 'id2']);
    });

    test('a new user registers a new device', () async {
      expect(await ensure(), 'id1');
      repo.currentUserId = 'u2';
      expect(await ensure(), 'id2');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('device_user'), 'u2');
    });

    test('signed out throws a StateError and registers nothing', () async {
      repo.currentUserId = null;
      await expectLater(ensure(), throwsStateError);
      expect(repo.registered, isEmpty);
    });
  });

  group('ensure with a local store', () {
    final day = DateTime(2026, 11, 17);
    late FakeRegistrar repo;
    late LocalStore store;
    var counter = 0;

    Future<String> ensure() => DeviceIdentity.ensure(
      repo,
      platform: 'windows',
      defaultName: 'My PC',
      store: store,
      newId: () => 'id${++counter}',
    );

    Future<void> track(int seconds) => store.addDeltas([
      DayAppDelta(day: day, appId: 'a', appName: 'A', seconds: seconds),
    ]);

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      sqfliteFfiInit();
      store = await LocalStore.open(path: inMemoryDatabasePath);
      repo = FakeRegistrar();
      counter = 0;
    });

    test('the first sign-in keeps what was tracked before it', () async {
      await track(5);
      await ensure();
      expect(await store.dayTotals(day), hasLength(1));
      expect(await store.unsyncedDays(), [day]);
    });

    test('another user signing in clears the previous local data', () async {
      await ensure();
      await track(5);
      repo.currentUserId = 'u2';
      expect(await ensure(), 'id2');
      expect(await store.dayTotals(day), isEmpty);
      expect(await store.unsyncedDays(), isEmpty);
    });

    test('the same user re-registering keeps local data', () async {
      await ensure();
      await track(5);
      await DeviceIdentity.forget(staleId: 'id1');
      expect(await ensure(), 'id2');
      expect(await store.dayTotals(day), hasLength(1));
    });

    test('a forgotten device still detects the next user', () async {
      await ensure();
      await track(5);
      await DeviceIdentity.forget(staleId: 'id1');
      repo.currentUserId = 'u2';
      await ensure();
      expect(await store.dayTotals(day), isEmpty);
    });

    test('a retry after a user change does not clear again', () async {
      await ensure();
      await track(5);
      repo.currentUserId = 'u2';
      repo.failures = 1;
      await expectLater(ensure(), throwsException);
      expect(await store.dayTotals(day), isEmpty);
      // The new user's tracking between attempts is kept.
      await track(7);
      await ensure();
      expect((await store.dayTotals(day)).single.seconds, 7);
      // The old user's device id is never handed out meanwhile.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('device_id'), 'id2');
    });
  });

  test('only an FK violation by itself means the stored device is stale', () {
    expect(DeviceIdentity.isStaleDeviceError(_fk), isTrue);
    expect(DeviceIdentity.isStaleDeviceError(_rls), isFalse);
    expect(
      DeviceIdentity.isStaleDeviceError(
        const PostgrestException(message: 'other', code: '500'),
      ),
      isFalse,
    );
    expect(DeviceIdentity.isStaleDeviceError(Exception('net')), isFalse);
  });

  group('confirmStale', () {
    test('an FK violation is stale without checking the device', () async {
      var checks = 0;
      final stale = await DeviceIdentity.confirmStale(
        _fk,
        deviceVisible: () async {
          checks++;
          return true;
        },
      );
      expect(stale, isTrue);
      expect(checks, 0);
    });

    test('an RLS violation is stale when the device row is gone', () async {
      expect(
        await DeviceIdentity.confirmStale(
          _rls,
          deviceVisible: () async => false,
        ),
        isTrue,
      );
    });

    test('an RLS violation with the device still there is not stale', () async {
      expect(
        await DeviceIdentity.confirmStale(
          _rls,
          deviceVisible: () async => true,
        ),
        isFalse,
      );
    });

    test('an RLS violation whose device check fails is not stale', () async {
      expect(
        await DeviceIdentity.confirmStale(
          _rls,
          deviceVisible: () async => throw Exception('offline'),
        ),
        isFalse,
      );
    });

    test('other errors are never stale and skip the check', () async {
      var checks = 0;
      final stale = await DeviceIdentity.confirmStale(
        Exception('net'),
        deviceVisible: () async {
          checks++;
          return false;
        },
      );
      expect(stale, isFalse);
      expect(checks, 0);
    });
  });

  test('forgetIfStale keeps the device on an RLS violation', () async {
    SharedPreferences.setMockInitialValues({
      'device_id': 'dev',
      'device_user': 'usr',
    });
    final forgot = await DeviceIdentity.forgetIfStale(
      _rls,
      deviceId: 'dev',
      deviceVisible: () async => true,
    );
    expect(forgot, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('device_id'), 'dev');
  });

  test('forgetIfStale forgets on an FK violation', () async {
    SharedPreferences.setMockInitialValues({
      'device_id': 'dev',
      'device_user': 'usr',
    });
    final forgot = await DeviceIdentity.forgetIfStale(
      _fk,
      deviceId: 'dev',
      deviceVisible: () async => true,
    );
    expect(forgot, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('device_id'), isNull);
  });

  test('forgetIfStale never forgets a newer device id', () async {
    // The next user signed in and confirmed their device before the previous
    // account's sign-out sync failed late on its old device.
    SharedPreferences.setMockInitialValues({
      'device_id': 'new',
      'device_user': 'u2',
    });
    final forgot = await DeviceIdentity.forgetIfStale(
      _rls,
      deviceId: 'old',
      deviceVisible: () async => false,
    );
    // The old device is still reported stale, so its service is rebuilt...
    expect(forgot, isTrue);
    // ...but the new user's device id is kept.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('device_id'), 'new');
  });

  test('forget clears the device id but keeps whose data is local', () async {
    SharedPreferences.setMockInitialValues({
      'device_id': 'dev',
      'device_user': 'usr',
      'other': 'kept',
    });
    await DeviceIdentity.forget(staleId: 'dev');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('device_id'), isNull);
    expect(prefs.getString('device_user'), 'usr');
    expect(prefs.getString('other'), 'kept');
  });

  test('forget keeps a device id other than the stale one', () async {
    SharedPreferences.setMockInitialValues({
      'device_id': 'new',
      'device_user': 'u2',
    });
    await DeviceIdentity.forget(staleId: 'old');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('device_id'), 'new');
  });
}
