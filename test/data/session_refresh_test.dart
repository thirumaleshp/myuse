import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/data/session_refresh.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _url = 'https://abcd1234.supabase.co';

/// A JWT-shaped token whose payload carries [exp] (seconds since epoch).
String _jwt(int exp) {
  String b64(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${b64({'alg': 'HS256'})}.${b64({'exp': exp})}.sig';
}

Session _session(
  String refresh, {
  Duration expiresIn = const Duration(hours: 1),
}) {
  final exp = DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000;
  return Session(
    accessToken: _jwt(exp),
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
}

String _json(Session s) => jsonEncode(s.toJson());

void main() {
  test('persist key matches supabase_flutter', () {
    expect(persistSessionKey(_url), 'sb-abcd1234-auth-token');
  });

  test('auth options turn supabase auto refresh off', () {
    final o = myuseAuthOptions(_url);
    expect(o.autoRefreshToken, isFalse);
    expect(o.localStorage, isA<StartupSessionStorage>());
  });

  test('adopts only a stored session with a different refresh token', () {
    final current = _session('r1');
    expect(storedSessionDiffers(current, _json(_session('r2'))), isTrue);
    expect(storedSessionDiffers(current, _json(_session('r1'))), isFalse);
    expect(storedSessionDiffers(current, null), isFalse);
    expect(storedSessionDiffers(null, _json(_session('r2'))), isFalse);
  });

  test('storedSessionExpired', () {
    expect(storedSessionExpired(_json(_session('r'))), isFalse);
    expect(
      storedSessionExpired(
        _json(_session('r', expiresIn: const Duration(hours: -1))),
      ),
      isTrue,
    );
    expect(storedSessionExpired('not json'), isTrue);
  });

  group('StartupSessionStorage', () {
    Future<StartupSessionStorage> storageWith(String stored) async {
      SharedPreferences.setMockInitialValues({persistSessionKey(_url): stored});
      final s = StartupSessionStorage(_url);
      await s.initialize();
      return s;
    }

    test('passes a valid session through', () async {
      final stored = _json(_session('r'));
      final s = await storageWith(stored);
      expect(await s.hasAccessToken(), isTrue);
      expect(await s.accessToken(), stored);
    });

    test('hides an expired session but keeps it stored', () async {
      final stored = _json(_session('r', expiresIn: const Duration(hours: -1)));
      final s = await storageWith(stored);
      expect(await s.hasAccessToken(), isFalse);
      expect(await s.accessToken(), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(persistSessionKey(_url)), stored);
    });
  });

  test('resume adopts, then starts auto refresh, then syncs', () async {
    final log = <String>[];
    await resumeInOrder(
      adopt: () async {
        await Future<void>.delayed(Duration.zero);
        log.add('adopt');
      },
      startAutoRefresh: () => log.add('start'),
      sync: () async => log.add('sync'),
    );
    expect(log, ['adopt', 'start', 'sync']);
  });
}
