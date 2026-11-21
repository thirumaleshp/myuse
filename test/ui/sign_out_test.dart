import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/ui/settings_screen.dart';

void main() {
  test('syncs, then signs out', () async {
    final log = <String>[];
    await signOutAfterSync(
      sync: () async => log.add('sync'),
      signOut: () async => log.add('signOut'),
    );
    expect(log, ['sync', 'signOut']);
  });

  test('a failed sync still signs out', () async {
    final log = <String>[];
    await signOutAfterSync(
      sync: () async => throw Exception('offline'),
      signOut: () async => log.add('signOut'),
    );
    expect(log, ['signOut']);
  });

  test('a hanging sync is abandoned after 5 s', () {
    fakeAsync((async) {
      final log = <String>[];
      signOutAfterSync(
        sync: () => Completer<void>().future,
        signOut: () async => log.add('signOut'),
      );
      async.elapse(const Duration(seconds: 4));
      expect(log, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(log, ['signOut']);
    });
  });
}
