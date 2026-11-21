import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/platform/android/usage_events.dart';

UsageEvent e(String p, int type, int ts) =>
    UsageEvent(packageName: p, type: type, timestampMs: ts);

void main() {
  test('simple resume pause', () {
    final r = foregroundSeconds([
      e('A', UsageEvent.resumed, 0),
      e('A', UsageEvent.paused, 60000),
    ], startMs: 0, endMs: 120000);
    expect(r, {'A': 60});
  });

  test('switch closes previous', () {
    final r = foregroundSeconds([
      e('A', UsageEvent.resumed, 0),
      e('B', UsageEvent.resumed, 30000),
      e('B', UsageEvent.paused, 90000),
    ], startMs: 0, endMs: 120000);
    expect(r, {'A': 30, 'B': 60});
  });

  test('still open at end counts to endMs', () {
    final r = foregroundSeconds([
      e('A', UsageEvent.resumed, 0),
    ], startMs: 0, endMs: 120000);
    expect(r, {'A': 120});
  });

  test('paused without resume counts from start', () {
    final r = foregroundSeconds([
      e('A', UsageEvent.paused, 45000),
    ], startMs: 0, endMs: 120000);
    expect(r, {'A': 45});
  });

  test('screen off closes', () {
    final r = foregroundSeconds([
      e('A', UsageEvent.resumed, 0),
      e('', UsageEvent.screenNonInteractive, 10000),
    ], startMs: 0, endMs: 100000);
    expect(r, {'A': 10});
  });

  test('shutdown ends the session; only time up to it counts', () {
    final r = foregroundSeconds([
      e('A', UsageEvent.resumed, 0),
      e('android', UsageEvent.deviceShutdown, 10000),
      e('android', UsageEvent.deviceStartup, 50000),
      e('A', UsageEvent.resumed, 60000),
    ], startMs: 0, endMs: 100000);
    // 10 s before shutdown + 40 s after the post-boot resume.
    expect(r, {'A': 50});
  });

  test('keyguard shown closes', () {
    final r = foregroundSeconds([
      e('A', UsageEvent.resumed, 0),
      e('android', UsageEvent.keyguardShown, 15000),
    ], startMs: 0, endMs: 100000);
    expect(r, {'A': 15});
  });

  test('startup without a recorded shutdown credits no downtime', () {
    // A crash or battery pull leaves no shutdown event: the session is
    // dropped at startup rather than credited for the time the phone was off.
    final r = foregroundSeconds([
      e('A', UsageEvent.resumed, 0),
      e('B', UsageEvent.resumed, 20000),
      e('android', UsageEvent.deviceStartup, 80000),
      e('C', UsageEvent.resumed, 90000),
    ], startMs: 0, endMs: 100000);
    expect(r, {'A': 20, 'C': 10});
  });

  test('each forwarded event type number acts as specified', () {
    // The numbers the plugin forwards (UsageEvents.Event), as literals. A
    // session of A opens at 0; the event under test comes at 10 s.
    final cases = <int, Map<String, int>>{
      1: {'A': 10, 'B': 90}, // ACTIVITY_RESUMED: B takes over
      2: {'A': 10}, // ACTIVITY_PAUSED (of A): A ends
      16: {'A': 10}, // SCREEN_NON_INTERACTIVE: A ends
      17: {'A': 10}, // KEYGUARD_SHOWN: A ends
      26: {'A': 10}, // DEVICE_SHUTDOWN: A ends
      27: {}, // DEVICE_STARTUP with no shutdown: A's end is unknown, dropped
      23: {'A': 100}, // ACTIVITY_STOPPED is not forwarded: ignored
    };
    for (final MapEntry(key: type, value: expected) in cases.entries) {
      final r = foregroundSeconds([
        e('A', 1, 0),
        e(type == 2 ? 'A' : 'B', type, 10000),
      ], startMs: 0, endMs: 100000);
      expect(r, expected, reason: 'type $type');
    }
  });

  test('splits session across midnight', () {
    final d0 = DateTime(2026, 11, 10).millisecondsSinceEpoch;
    final d1 = DateTime(2026, 11, 11).millisecondsSinceEpoch;
    final d2 = DateTime(2026, 11, 12).millisecondsSinceEpoch;
    final events = [
      e('A', UsageEvent.resumed, d1 - 600000),
      e('A', UsageEvent.paused, d1 + 600000),
    ];
    expect(foregroundSeconds(events, startMs: d0, endMs: d1), {'A': 600});
    expect(foregroundSeconds(events, startMs: d1, endMs: d2), {'A': 600});
  });

  group('events at or after endMs do not touch the window', () {
    // collectDays hands every day the events of the whole multi-day query.
    final d0 = DateTime(2026, 11, 10).millisecondsSinceEpoch;
    final d1 = DateTime(2026, 11, 11).millisecondsSinceEpoch;

    test('a PAUSED on a later day gives an empty earlier day', () {
      final events = [e('A', UsageEvent.paused, d1 + 3600000)];
      expect(foregroundSeconds(events, startMs: d0, endMs: d1), isEmpty);
    });

    test('a PAUSED exactly at endMs is outside the window', () {
      final events = [e('A', UsageEvent.paused, d1)];
      expect(foregroundSeconds(events, startMs: d0, endMs: d1), isEmpty);
    });

    test('a later startup does not drop a session open at endMs', () {
      final events = [
        e('A', UsageEvent.resumed, d1 - 600000),
        e('android', UsageEvent.deviceStartup, d1 + 3600000),
      ];
      expect(foregroundSeconds(events, startMs: d0, endMs: d1), {'A': 600});
    });
  });
}
