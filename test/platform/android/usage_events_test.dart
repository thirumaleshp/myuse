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
}
