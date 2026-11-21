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

  group('Throttle', () {
    late DateTime t;
    late Throttle throttle;

    setUp(() {
      t = DateTime(2026, 11, 17, 12);
      throttle = Throttle(const Duration(seconds: 60), now: () => t);
    });

    test('runs at most once per interval', () {
      expect(throttle.tryAcquire(), isTrue);
      t = t.add(const Duration(seconds: 30));
      expect(throttle.tryAcquire(), isFalse);
      t = t.add(const Duration(seconds: 29));
      expect(throttle.tryAcquire(), isFalse);
      t = t.add(const Duration(seconds: 1));
      expect(throttle.tryAcquire(), isTrue);
    });

    test('force always runs and restarts the interval', () {
      expect(throttle.tryAcquire(), isTrue);
      t = t.add(const Duration(seconds: 10));
      expect(throttle.tryAcquire(force: true), isTrue);
      t = t.add(const Duration(seconds: 55));
      expect(throttle.tryAcquire(), isFalse);
    });

    test('a clock set backwards does not block it', () {
      expect(throttle.tryAcquire(), isTrue);
      t = t.subtract(const Duration(hours: 2));
      expect(throttle.tryAcquire(), isTrue);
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
