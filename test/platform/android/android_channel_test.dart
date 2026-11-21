import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/platform/android/android_channel.dart';
import 'package:myuse/platform/android/usage_events.dart';
import 'package:myuse_usage/myuse_usage.dart';

/// Answers the usage channel from canned data and counts the calls.
class FakeUsageChannel {
  final calls = <MethodCall>[];
  List<Object?> events = [];
  List<Object?> excluded = ['com.launcher'];
  Map<Object?, Object?> labels = {'com.yt': 'YouTube', 'com.maps': 'Maps'};

  int count(String method) => calls.where((c) => c.method == method).length;

  MethodCall only(String method) =>
      calls.singleWhere((c) => c.method == method);

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    return switch (call.method) {
      'queryEvents' => events,
      'excludedPackages' => excluded,
      'appLabels' => labels,
      'hasPermission' => true,
      _ => null,
    };
  }
}

Map<String, Object?> ev(String pkg, int type, DateTime at) => {
  'pkg': pkg,
  'type': type,
  'ts': at.millisecondsSinceEpoch,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(myuseUsageChannel);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final now = DateTime(2026, 11, 17, 12);
  final today = DateTime(2026, 11, 17);
  final yesterday = DateTime(2026, 11, 16);
  final twoAgo = DateTime(2026, 11, 15);
  late FakeUsageChannel fake;
  late AndroidCollector collector;

  setUp(() {
    fake = FakeUsageChannel();
    messenger.setMockMethodCallHandler(channel, fake.handle);
    collector = AndroidCollector(now: () => now);
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'several days take one query, one exclusion list, one label lookup',
    () async {
      fake.events = [
        // 10 min on 15 Nov.
        ev('com.maps', UsageEvent.resumed, DateTime(2026, 11, 15, 9)),
        ev('com.maps', UsageEvent.paused, DateTime(2026, 11, 15, 9, 10)),
        // Across midnight into 17 Nov: 5 min each side.
        ev('com.yt', UsageEvent.resumed, DateTime(2026, 11, 16, 23, 55)),
        ev('com.yt', UsageEvent.paused, DateTime(2026, 11, 17, 0, 5)),
        // The launcher is excluded.
        ev('com.launcher', UsageEvent.resumed, DateTime(2026, 11, 17, 1)),
        ev('com.launcher', UsageEvent.paused, DateTime(2026, 11, 17, 1, 30)),
      ];

      final result = await collector.collectDays([today, yesterday, twoAgo]);

      expect(fake.count('queryEvents'), 1);
      expect(fake.count('excludedPackages'), 1);
      expect(fake.count('appLabels'), 1);
      expect(fake.only('queryEvents').arguments, {
        'startMs': twoAgo.millisecondsSinceEpoch,
        'endMs': now.millisecondsSinceEpoch,
      });
      expect(
        (fake.only('appLabels').arguments as Map)['packages'],
        unorderedEquals(['com.yt', 'com.maps']),
      );
      expect(result[twoAgo], [
        const AppUsage(appId: 'com.maps', appName: 'Maps', seconds: 600),
      ]);
      expect(result[yesterday], [
        const AppUsage(appId: 'com.yt', appName: 'YouTube', seconds: 300),
      ]);
      expect(result[today], [
        const AppUsage(appId: 'com.yt', appName: 'YouTube', seconds: 300),
      ]);
    },
  );

  test('a PAUSED on a later day leaves an earlier empty day empty', () async {
    fake.events = [ev('com.yt', UsageEvent.paused, DateTime(2026, 11, 17, 9))];
    final result = await collector.collectDays([today, yesterday]);
    expect(result[yesterday], isEmpty);
    expect(result[today], [
      const AppUsage(appId: 'com.yt', appName: 'YouTube', seconds: 9 * 3600),
    ]);
  });

  test('a day still open ends the query at now', () async {
    await collector.collectDays([today]);
    expect(fake.only('queryEvents').arguments, {
      'startMs': today.millisecondsSinceEpoch,
      'endMs': now.millisecondsSinceEpoch,
    });
  });

  test('collectDay delegates to collectDays', () async {
    fake.events = [
      ev('com.yt', UsageEvent.resumed, DateTime(2026, 11, 17, 10)),
      ev('com.yt', UsageEvent.paused, DateTime(2026, 11, 17, 10, 1)),
    ];
    expect(await collector.collectDay(DateTime(2026, 11, 17, 8)), [
      const AppUsage(appId: 'com.yt', appName: 'YouTube', seconds: 60),
    ]);
    expect(fake.count('queryEvents'), 1);
  });

  test('no usage skips the label lookup', () async {
    final result = await collector.collectDays([today, yesterday]);
    expect(result, {today: isEmpty, yesterday: isEmpty});
    expect(fake.count('appLabels'), 0);
  });

  test('a future day needs no channel call at all', () async {
    final result = await collector.collectDays([DateTime(2026, 11, 18)]);
    expect(result, {DateTime(2026, 11, 18): isEmpty});
    expect(fake.calls, isEmpty);
  });

  test('malformed plugin data is skipped, not fatal', () async {
    fake.events = [
      'not a map',
      {'pkg': 7, 'type': 1, 'ts': 0},
      {'pkg': 'com.yt', 'type': 'resumed', 'ts': 0},
      ev('com.yt', UsageEvent.resumed, DateTime(2026, 11, 17, 10)),
      ev('com.yt', UsageEvent.paused, DateTime(2026, 11, 17, 10, 2)),
    ];
    fake.excluded = ['com.launcher', 3, null];
    fake.labels = {'com.yt': 42, 9: 'x'};
    expect(await collector.collectDays([today]), {
      today: [const AppUsage(appId: 'com.yt', appName: 'com.yt', seconds: 120)],
    });
  });
}
