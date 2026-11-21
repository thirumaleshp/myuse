import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:myuse/core/models.dart';
import 'package:myuse/data/device_identity.dart';
import 'package:myuse/data/sync_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Records every request and answers each with [status] and [body] (by
/// default 200 and an empty JSON list).
class RecordingHttp extends http.BaseClient {
  final requests = <http.BaseRequest>[];
  int status = 200;
  Object body = const [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }
}

/// A JWT-shaped token that expires in an hour.
String _jwt() {
  String b64(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(hours: 1));
  return '${b64({'alg': 'HS256'})}.'
      '${b64({'exp': exp.millisecondsSinceEpoch ~/ 1000, 'sub': 'usr'})}.sig';
}

/// A repository signed in as `usr` whose requests go to [recorder].
Future<SyncRepository> _recordedRepo(RecordingHttp recorder) async {
  final client = SupabaseClient(
    'https://abcd.supabase.co',
    'anon',
    httpClient: recorder,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  final session = Session(
    accessToken: _jwt(),
    refreshToken: 'r',
    tokenType: 'bearer',
    user: const User(
      id: 'usr',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
    ),
  );
  await client.auth.setInitialSession(jsonEncode(session.toJson()));
  return SyncRepository(client);
}

void main() {
  test('payload has one row per app with dayKey and ids', () {
    final rows = SyncRepository.buildUpsertPayload(
      deviceId: 'dev',
      userId: 'usr',
      day: DateTime(2026, 11, 17),
      apps: const [
        AppUsage(appId: 'a', appName: 'A', seconds: 5),
        AppUsage(appId: 'b', appName: 'B', seconds: 7),
      ],
    );
    expect(rows, hasLength(2));
    for (final r in rows) {
      expect(r.keys.toSet(), {
        'device_id',
        'user_id',
        'day',
        'app_id',
        'app_name',
        'seconds',
      });
      expect(r['day'], '2026-11-17');
      expect(r['device_id'], 'dev');
      expect(r['user_id'], 'usr');
    }
    expect(rows[1]['seconds'], 7);
  });

  group('upsertDay against a recorded HTTP client', () {
    final day = DateTime(2026, 11, 17);
    late RecordingHttp recorder;
    late SyncRepository repo;

    setUp(() async {
      recorder = RecordingHttp();
      repo = await _recordedRepo(recorder);
    });

    List<http.BaseRequest> to(String method) => [
      for (final r in recorder.requests)
        if (r.method == method && r.url.path.endsWith('/app_usage')) r,
    ];

    test('replace deletes the apps no longer on this device', () async {
      await repo.upsertDay('dev', day, const [
        AppUsage(appId: 'a', appName: 'A', seconds: 5),
        AppUsage(appId: 'b', appName: 'B', seconds: 7),
      ], replace: true);
      expect(to('POST'), hasLength(1));
      final delete = to('DELETE').single;
      expect(delete.url.queryParameters, {
        'device_id': 'eq.dev',
        'day': 'eq.2026-11-17',
        'app_id': 'not.in.("a","b")',
      });
      // The upsert lands before the delete.
      expect(recorder.requests.first.method, 'POST');
    });

    test('replace with no apps clears the device day', () async {
      await repo.upsertDay('dev', day, const [], replace: true);
      expect(to('POST'), isEmpty);
      expect(to('DELETE').single.url.queryParameters, {
        'device_id': 'eq.dev',
        'day': 'eq.2026-11-17',
      });
    });

    test('without replace nothing is deleted', () async {
      await repo.upsertDay('dev', day, const [
        AppUsage(appId: 'a', appName: 'A', seconds: 5),
      ]);
      expect(to('POST'), hasLength(1));
      expect(to('DELETE'), isEmpty);
      await repo.upsertDay('dev', day, const []);
      expect(recorder.requests, hasLength(1));
    });

    group('an FK violation', () {
      const apps = [AppUsage(appId: 'a', appName: 'A', seconds: 5)];

      setUp(() {
        recorder
          ..status = 409
          ..body = {'code': '23503', 'message': 'fk', 'details': null};
      });

      test('forgets the stored device it was uploaded as', () async {
        SharedPreferences.setMockInitialValues({
          'device_id': 'dev',
          'device_user': 'usr',
        });
        await expectLater(
          repo.upsertDay('dev', day, apps),
          throwsA(isA<StaleDeviceException>()),
        );
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('device_id'), isNull);
      });

      test('keeps a newer stored device', () async {
        // A late failure of the previous account's sign-out sync, after the
        // next user confirmed their own device.
        SharedPreferences.setMockInitialValues({
          'device_id': 'new',
          'device_user': 'u2',
        });
        await expectLater(
          repo.upsertDay('old', day, apps),
          throwsA(isA<StaleDeviceException>()),
        );
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('device_id'), 'new');
      });
    });
  });

  test('registerDevice ignores a row that already exists', () async {
    final recorder = RecordingHttp();
    final repo = await _recordedRepo(recorder);
    await repo.registerDevice('dev', 'My PC', 'windows');
    final post = recorder.requests.single as http.Request;
    expect(post.method, 'POST');
    expect(post.url.path, endsWith('/devices'));
    // An upsert on the id that leaves an existing row alone, so a retry after
    // a lost response neither fails nor creates a second row.
    expect(post.url.queryParameters['on_conflict'], 'id');
    expect(
      post.headers['Prefer']!.split(',').map((p) => p.trim()),
      contains('resolution=ignore-duplicates'),
    );
    expect(jsonDecode(post.body), {
      'id': 'dev',
      'user_id': 'usr',
      'name': 'My PC',
      'platform': 'windows',
    });
  });

  test('parseDevices and parseUsageRows skip bad rows', () {
    final devices = SyncRepository.parseDevices([
      {'id': 'a', 'name': 'P', 'platform': 'android'},
      {'id': null, 'name': 'P', 'platform': 'android'},
    ]);
    expect(devices.map((d) => d.id), ['a']);
    final rows = SyncRepository.parseUsageRows([
      {
        'device_id': 'a',
        'day': '2026-11-17',
        'app_id': 'x',
        'app_name': 'X',
        'seconds': 12.0,
      },
      {
        'device_id': 'a',
        'day': '2026-11-17',
        'app_id': 'y',
        'app_name': 'Y',
        'seconds': 'oops',
      },
    ]);
    expect(rows, hasLength(1));
    expect(rows.single.seconds, 12);
  });
}
