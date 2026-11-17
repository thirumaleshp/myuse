import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/home_widgets/widget_snapshot.dart';

void main() {
  final now = DateTime(2026, 11, 17, 14, 5);
  final today = DateTime(2026, 11, 17);
  final pc = DeviceInfo(
    id: 'pc',
    name: 'PC',
    platform: 'windows',
    lastSeenAt: DateTime.utc(2026, 11, 17, 14),
  );
  const ph = DeviceInfo(id: 'ph', name: 'Phone', platform: 'android');

  UsageRow row(String dev, DateTime day, String app, int s) =>
      UsageRow(deviceId: dev, day: day, appId: app, appName: app, seconds: s);

  Map<String, dynamic> sample() => WidgetSnapshot.build(
    devices: [pc, ph],
    rows: [
      row('pc', today, 'code', 3600),
      row('ph', today, 'yt', 1800),
      row('pc', DateTime(2026, 11, 15), 'code', 600),
    ],
    now: now,
  );

  test('build totals per device today', () {
    final s = sample();
    expect(s['v'], 1);
    expect(s['day'], '2026-11-17');
    expect(s['generatedAt'], now.toUtc().toIso8601String());
    final devs = {for (final d in s['devices']) d['id']: d};
    expect(devs['pc']['todaySeconds'], 3600);
    expect(devs['ph']['todaySeconds'], 1800);
    expect(
      devs['pc']['lastSeenAt'],
      DateTime.utc(2026, 11, 17, 14).toIso8601String(),
    );
    expect(devs['ph']['lastSeenAt'], isNull);
  });

  test('build fills 7 week days with zeros', () {
    final week = sample()['week'] as List;
    expect(week.length, 7);
    expect(week.first['day'], '2026-11-11');
    expect(week.last['day'], '2026-11-17');
    expect(week[4]['byDevice']['pc'], 600);
    expect(week[0]['byDevice']['pc'], 0);
  });

  test('build top apps all and by device', () {
    final rows = [
      for (var i = 0; i < 7; i++) row('pc', today, 'a$i', 100 + i),
      row('ph', today, 'yt', 5000),
    ];
    final s = WidgetSnapshot.build(devices: [pc, ph], rows: rows, now: now);
    final all = s['topAppsAll'] as List;
    expect(all.length, 5);
    expect(all.first, {
      'deviceId': 'ph',
      'platform': 'android',
      'appName': 'yt',
      'seconds': 5000,
    });
    expect(all[1]['appName'], 'a6');
    final byDev = s['topAppsByDevice'] as Map;
    expect((byDev['pc'] as List).length, 5);
    expect(byDev['pc'].first, {'appName': 'a6', 'seconds': 106});
    expect(byDev['ph'], [
      {'appName': 'yt', 'seconds': 5000},
    ]);
  });

  test('signedOut constant', () {
    expect(WidgetSnapshot.signedOut, {'v': 1, 'signedOut': true});
  });

  test('withLocalTotals keeps others and generatedAt', () {
    final prev = sample();
    final before = prev.toString();
    final out = WidgetSnapshot.withLocalTotals(
      prev,
      deviceId: 'ph',
      localToday: const [
        AppUsage(appId: 'x', appName: 'X', seconds: 100),
        AppUsage(appId: 'y', appName: 'Y', seconds: 200),
      ],
      now: DateTime(2026, 11, 17, 15),
    );
    expect(prev.toString(), before);
    expect(out['generatedAt'], prev['generatedAt']);
    final devs = {for (final d in out['devices']) d['id']: d};
    expect(devs['ph']['todaySeconds'], 300);
    expect(devs['pc']['todaySeconds'], 3600);
    expect((out['week'] as List).last['byDevice']['ph'], 300);
    expect((out['week'] as List).last['byDevice']['pc'], 3600);
    expect(out['topAppsByDevice']['ph'].first, {
      'appName': 'Y',
      'seconds': 200,
    });
    expect(out['topAppsByDevice']['pc'].first['appName'], 'code');
    final all = out['topAppsAll'] as List;
    expect(all.first['appName'], 'code');
    expect(all[1], {
      'deviceId': 'ph',
      'platform': 'android',
      'appName': 'Y',
      'seconds': 200,
    });
  });

  test('withLocalTotals on a new day zeroes others and shifts week', () {
    final prev = sample();
    final out = WidgetSnapshot.withLocalTotals(
      prev,
      deviceId: 'ph',
      localToday: const [AppUsage(appId: 'x', appName: 'X', seconds: 50)],
      now: DateTime(2026, 11, 18, 0, 5),
    );
    expect(out['day'], '2026-11-18');
    final devs = {for (final d in out['devices']) d['id']: d};
    expect(devs['pc']['todaySeconds'], 0);
    expect(devs['ph']['todaySeconds'], 50);
    final week = out['week'] as List;
    expect(week.length, 7);
    expect(week.first['day'], '2026-11-12');
    expect(week.last['day'], '2026-11-18');
    expect(week[3]['byDevice']['pc'], 600); // 2026-11-15 carried over
    expect(week[5]['byDevice']['pc'], 3600); // old today = 11-17
    expect(week.last['byDevice']['pc'], 0);
    expect(week.last['byDevice']['ph'], 50);
    expect(out['topAppsByDevice']['pc'], isEmpty);
    expect(out['generatedAt'], prev['generatedAt']);
  });

  test('withLocalTotals returns previous when signed out or unparseable', () {
    final so = WidgetSnapshot.withLocalTotals(
      WidgetSnapshot.signedOut,
      deviceId: 'ph',
      localToday: const [],
      now: now,
    );
    expect(identical(so, WidgetSnapshot.signedOut), isTrue);
    final bad = <String, dynamic>{'v': 1, 'day': 5};
    expect(
      identical(
        WidgetSnapshot.withLocalTotals(
          bad,
          deviceId: 'ph',
          localToday: const [],
          now: now,
        ),
        bad,
      ),
      isTrue,
    );
  });

  test('malformed device entry returns previous', () {
    final bad = sample()..['devices'] = [5];
    expect(
      identical(
        WidgetSnapshot.withLocalTotals(
          bad,
          deviceId: 'ph',
          localToday: const [],
          now: now,
        ),
        bad,
      ),
      isTrue,
    );
  });

  test('malformed week entry returns previous', () {
    final bad = sample()..['week'] = [5];
    final bad2 = sample()
      ..['week'] = [
        {'day': 3, 'byDevice': 'x'},
      ];
    for (final b in [bad, bad2]) {
      expect(
        identical(
          WidgetSnapshot.withLocalTotals(
            b,
            deviceId: 'ph',
            localToday: const [],
            now: now,
          ),
          b,
        ),
        isTrue,
      );
    }
  });

  test('unknown device returns previous', () {
    final prev = sample();
    final out = WidgetSnapshot.withLocalTotals(
      prev,
      deviceId: 'zzz',
      localToday: const [AppUsage(appId: 'x', appName: 'X', seconds: 1)],
      now: now,
    );
    expect(identical(out, prev), isTrue);
  });
}
