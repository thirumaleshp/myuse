import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/background/windows_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('startHidden detects --minimized', () {
    expect(startHidden(['--minimized']), isTrue);
    expect(startHidden(['a', '--minimized']), isTrue);
    expect(startHidden([]), isFalse);
    expect(startHidden(['--other']), isFalse);
  });

  test('autostart is enabled on first run only', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(await shouldEnableAutostartOnFirstRun(prefs), isTrue);
    expect(await shouldEnableAutostartOnFirstRun(prefs), isFalse);
    expect(prefs.getBool('autostart_initialised'), isTrue);
  });

  test('quitSequence runs tracker, sync, teardown in order', () async {
    final log = <String>[];
    await quitSequence(
      stopTracker: () async => log.add('stop'),
      syncNow: () async => log.add('sync'),
      teardown: () async => log.add('teardown'),
    );
    expect(log, ['stop', 'sync', 'teardown']);
  });

  test('sync error still runs teardown', () async {
    final log = <String>[];
    await quitSequence(
      stopTracker: () async => log.add('stop'),
      syncNow: () async => throw Exception('offline'),
      teardown: () async => log.add('teardown'),
    );
    expect(log, ['stop', 'teardown']);
  });

  test('sync timeout after 10 s still runs teardown', () {
    fakeAsync((async) {
      final log = <String>[];
      quitSequence(
        stopTracker: () async => log.add('stop'),
        syncNow: () => Completer<void>().future,
        teardown: () async => log.add('teardown'),
      );
      async.elapse(const Duration(seconds: 9));
      expect(log, ['stop']);
      async.elapse(const Duration(seconds: 2));
      expect(log, ['stop', 'teardown']);
    });
  });

  test('stopTracker throwing still runs sync and teardown', () async {
    final log = <String>[];
    await quitSequence(
      stopTracker: () async => throw Exception('boom'),
      syncNow: () async => log.add('sync'),
      teardown: () async => log.add('teardown'),
    );
    expect(log, ['sync', 'teardown']);
  });
}
