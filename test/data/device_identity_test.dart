import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/data/device_identity.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _fk = PostgrestException(message: 'fk', code: '23503');
const _rls = PostgrestException(message: 'rls', code: '42501');

void main() {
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
