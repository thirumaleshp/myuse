import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/platform/windows/foreground_probe.dart';
import 'package:myuse/platform/windows/win_tracker.dart';

const _chrome = ForegroundSample(
  appId: 'chrome.exe',
  appName: 'Chrome',
  idleMs: 0,
);

int _total(List<List<DayAppDelta>> batches) =>
    batches.expand((b) => b).fold(0, (a, d) => a + d.seconds);

void main() {
  test('stop flushes final tick', () {
    fakeAsync((async) {
      final batches = <List<DayAppDelta>>[];
      final t = WinTracker(
        probe: () => _chrome,
        now: async.getClock(DateTime(2026, 3, 10, 12)).now,
        flush: (d) async => batches.add(d),
      );
      t.start();
      async.elapse(const Duration(seconds: 5));
      var done = false;
      t.stop().then((_) => done = true);
      async.flushMicrotasks();
      expect(done, isTrue);
      expect(_total(batches), 5);
    });
  });

  test('flush every 30s', () {
    fakeAsync((async) {
      final batches = <List<DayAppDelta>>[];
      final t = WinTracker(
        probe: () => _chrome,
        now: async.getClock(DateTime(2026, 3, 10, 12)).now,
        flush: (d) async => batches.add(d),
      );
      t.start();
      async.elapse(const Duration(seconds: 30));
      async.flushMicrotasks();
      expect(batches, isNotEmpty);
      t.stop();
      async.flushMicrotasks();
    });
  });

  test('failed flush is retried', () {
    fakeAsync((async) {
      final batches = <List<DayAppDelta>>[];
      var calls = 0;
      final t = WinTracker(
        probe: () => _chrome,
        now: async.getClock(DateTime(2026, 3, 10, 12)).now,
        flush: (d) async {
          calls++;
          if (calls == 1) throw Exception('boom');
          batches.add(d);
        },
      );
      t.start();
      async.elapse(const Duration(seconds: 30)); // first flush fails
      async.flushMicrotasks();
      expect(batches, isEmpty);
      async.elapse(const Duration(seconds: 30)); // retried with new data
      async.flushMicrotasks();
      expect(batches, hasLength(1));
      expect(_total(batches), 60); // 12 ticks of 5s, none lost
      t.stop();
      async.flushMicrotasks();
    });
  });

  test('probe exception does not stop tracking', () {
    fakeAsync((async) {
      final batches = <List<DayAppDelta>>[];
      var n = 0;
      final t = WinTracker(
        now: async.getClock(DateTime(2026, 3, 10, 12)).now,
        probe: () {
          n++;
          if (n == 2) throw StateError('probe');
          return _chrome;
        },
        flush: (d) async => batches.add(d),
      );
      t.start();
      async.elapse(const Duration(seconds: 20));
      t.stop();
      async.flushMicrotasks();
      expect(n, greaterThan(3));
      expect(_total(batches), greaterThan(0));
    });
  });
}
