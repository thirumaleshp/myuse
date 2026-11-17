import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/core/summary.dart';

UsageRow row(String dev, DateTime day, String app, int s) =>
    UsageRow(deviceId: dev, day: day, appId: app, appName: app, seconds: s);

void main() {
  const devices = [
    DeviceInfo(id: 'pc', name: 'PC', platform: 'windows'),
    DeviceInfo(id: 'ph', name: 'Phone', platform: 'android'),
  ];
  final d17 = DateTime(2026, 11, 17);

  test('totals and device split', () {
    final s = summarize(
      [row('pc', d17, 'chrome.exe', 3600), row('ph', d17, 'YouTube', 1800)],
      devices,
      from: d17,
      to: d17,
    );
    expect(s.totalSeconds, 5400);
    expect(s.secondsByDevice, {'pc': 3600, 'ph': 1800});
  });

  test('same app on two devices stays separate', () {
    final s = summarize(
      [
        row('pc', d17, 'chrome.exe', 100),
        row('ph', d17, 'com.android.chrome', 50),
      ],
      devices,
      from: d17,
      to: d17,
    );
    expect(s.topApps.length, 2);
    expect(s.topApps[0].platform, 'windows');
    expect(s.topApps[1].platform, 'android');
  });

  test('top apps sorted desc, ties by name', () {
    final s = summarize(
      [
        row('pc', d17, 'b', 10),
        row('pc', d17, 'a', 10),
        row('pc', d17, 'c', 99),
      ],
      devices,
      from: d17,
      to: d17,
    );
    expect(s.topApps.map((e) => e.appId).toList(), ['c', 'a', 'b']);
  });

  test('week range fills empty days', () {
    final s = summarize(
      [row('pc', d17, 'x', 5)],
      devices,
      from: DateTime(2026, 11, 11),
      to: d17,
    );
    expect(s.secondsByDayByDevice.length, 7);
    expect(s.secondsByDayByDevice[DateTime(2026, 11, 11)], {});
    expect(s.secondsByDayByDevice[d17], {'pc': 5});
  });

  test('rows outside range ignored', () {
    final s = summarize(
      [row('pc', DateTime(2026, 11, 10), 'x', 5), row('pc', d17, 'y', 7)],
      devices,
      from: d17,
      to: d17,
    );
    expect(s.totalSeconds, 7);
    expect(s.topApps.length, 1);
  });

  test('unknown device gets platform unknown', () {
    final s = summarize([row('zz', d17, 'x', 5)], devices, from: d17, to: d17);
    expect(s.topApps.single.platform, 'unknown');
  });
}
