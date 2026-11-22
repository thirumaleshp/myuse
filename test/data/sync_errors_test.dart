import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/log.dart';
import 'package:myuse/data/device_identity.dart';
import 'package:myuse/data/sync_errors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('syncFailureReason', () {
    test('network failures', () {
      expect(syncFailureReason(const SocketException('down')), 'no network');
      expect(syncFailureReason(TimeoutException('slow')), 'no network');
      expect(syncFailureReason(const HttpException('reset')), 'no network');
      expect(
        syncFailureReason(AuthRetryableFetchException(message: 'x')),
        'no network',
      );
    });

    test('auth failures', () {
      expect(syncFailureReason(StateError('Not signed in')), 'not signed in');
      expect(syncFailureReason(AuthSessionMissingException()), 'not signed in');
      expect(
        syncFailureReason(
          const PostgrestException(message: 'jwt expired', code: 'PGRST301'),
        ),
        'not signed in',
      );
    });

    test('RLS denial', () {
      expect(
        syncFailureReason(
          const PostgrestException(message: 'rls', code: '42501'),
        ),
        'permission denied',
      );
    });

    test('other server errors carry their code', () {
      expect(
        syncFailureReason(const PostgrestException(message: 'x', code: '500')),
        'server error 500',
      );
      expect(
        syncFailureReason(const PostgrestException(message: 'x')),
        'server error',
      );
    });

    test('a stale device', () {
      expect(
        syncFailureReason(
          const StaleDeviceException(
            PostgrestException(message: 'fk', code: '23503'),
          ),
        ),
        'device was removed',
      );
    });

    test('anything else falls back to the exception type', () {
      expect(syncFailureReason(const FormatException('x')), 'FormatException');
      expect(syncFailureReason(Exception('x')), 'Exception');
      expect(syncFailureReason(StateError('other')), 'StateError');
    });
  });

  test('logError prints the error and only the first stack frames', () {
    final lines = <String>[];
    final original = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) => lines.add(message!);
    addTearDown(() => debugPrint = original);

    final stack = StackTrace.fromString(
      List.generate(20, (i) => '#$i frame$i').join('\n'),
    );
    logError('Sync failed', Exception('boom'), stack);
    expect(lines, hasLength(1));
    expect(lines.single, startsWith('Sync failed: Exception: boom\n#0 frame0'));
    expect(lines.single, contains('#4 frame4'));
    expect(lines.single, isNot(contains('#5 frame5')));

    lines.clear();
    logError('Sync failed', Exception('boom'));
    expect(lines.single, 'Sync failed: Exception: boom');
  });
}
