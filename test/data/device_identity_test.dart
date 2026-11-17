import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/data/device_identity.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('FK and RLS violations mean the stored device is stale', () {
    expect(
      DeviceIdentity.isStaleDeviceError(
        const PostgrestException(message: 'fk', code: '23503'),
      ),
      isTrue,
    );
    expect(
      DeviceIdentity.isStaleDeviceError(
        const PostgrestException(message: 'rls', code: '42501'),
      ),
      isTrue,
    );
    expect(
      DeviceIdentity.isStaleDeviceError(
        const PostgrestException(message: 'other', code: '500'),
      ),
      isFalse,
    );
    expect(DeviceIdentity.isStaleDeviceError(Exception('net')), isFalse);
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
