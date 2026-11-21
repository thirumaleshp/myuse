import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/ui/dashboard_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final today = DateTime(2026, 11, 17);
  final from = DateTime(2026, 11, 11);
  const pc = DeviceInfo(id: 'pc', name: 'PC', platform: 'windows');

  UsageRow row(DateTime day, int s) =>
      UsageRow(deviceId: 'pc', day: day, appId: 'a', appName: 'A', seconds: s);

  final week = WeekData(
    from: from,
    to: today,
    devices: const [pc],
    rows: [row(from, 10), row(DateTime(2026, 11, 16), 20), row(today, 30)],
    offline: true,
  );

  test('the week range keeps every row', () {
    final d = week.forRange(DashRange.week);
    expect(d.range, DashRange.week);
    expect((d.from, d.to), (from, today));
    expect(d.rows, hasLength(3));
    expect(d.summary.totalSeconds, 60);
    expect(d.devices, [pc]);
    expect(d.offline, isTrue);
  });

  test('the old SharedPreferences cache keys are removed', () async {
    SharedPreferences.setMockInitialValues({
      'dash_cache_today': '{}',
      'dash_cache_week': '{}',
      'other': 'kept',
    });
    await removeLegacyDashCache();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'other'});
    // Nothing left to remove is fine too.
    await removeLegacyDashCache();
  });

  test('the today range is the week filtered to today', () {
    final d = week.forRange(DashRange.today);
    expect(d.range, DashRange.today);
    expect((d.from, d.to), (today, today));
    expect(d.rows.map((r) => r.seconds), [30]);
    expect(d.summary.totalSeconds, 30);
    expect(d.offline, isTrue);
  });
}
