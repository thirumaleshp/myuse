import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/data/session_refresh.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Session _session(String refresh) => Session(
  accessToken: 'a',
  refreshToken: refresh,
  tokenType: 'bearer',
  user: const User(
    id: 'u',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  ),
);

void main() {
  test('persist key matches supabase_flutter', () {
    expect(
      persistSessionKey('https://abcd1234.supabase.co'),
      'sb-abcd1234-auth-token',
    );
  });

  test('adopts only a stored session with a different refresh token', () {
    final current = _session('r1');
    expect(
      storedSessionDiffers(current, jsonEncode(_session('r2').toJson())),
      isTrue,
    );
    expect(
      storedSessionDiffers(current, jsonEncode(_session('r1').toJson())),
      isFalse,
    );
    expect(storedSessionDiffers(current, null), isFalse);
    expect(
      storedSessionDiffers(null, jsonEncode(_session('r2').toJson())),
      isFalse,
    );
  });
}
