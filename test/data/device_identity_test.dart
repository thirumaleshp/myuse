import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/data/device_identity.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
      deviceVisible: () async => true,
    );
    expect(forgot, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('device_id'), isNull);
  });

  test('forget clears the stored device id and user', () async {
    SharedPreferences.setMockInitialValues({
      'device_id': 'dev',
      'device_user': 'usr',
      'other': 'kept',
    });
    await DeviceIdentity.forget();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('device_id'), isNull);
    expect(prefs.getString('device_user'), isNull);
    expect(prefs.getString('other'), 'kept');
  });
}
