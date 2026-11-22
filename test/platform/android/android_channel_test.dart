import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/platform/android/android_channel.dart';
import 'package:myuse_usage/myuse_usage.dart';

/// Answers the usage channel from canned data and records the calls.
class FakeUsageChannel {
  final calls = <MethodCall>[];

  /// The `usageByWindow` reply: one list of apps per requested window.
  List<Object?> windows = [];
  bool? unrestricted = true;

  int count(String method) => calls.where((c) => c.method == method).length;

  MethodCall only(String method) =>
      calls.singleWhere((c) => c.method == method);

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    return switch (call.method) {
      'usageByWindow' => windows,
      'hasPermission' => true,
      'ignoresBatteryOptimizations' => unrestricted,
      _ => null,
    };
  }
}

Map<String, Object?> app(String pkg, String label, int seconds) => {
  'pkg': pkg,
  'label': label,
  'seconds': seconds,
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

  int ms(DateTime t) => t.millisecondsSinceEpoch;

  setUp(() {
    fake = FakeUsageChannel();
    messenger.setMockMethodCallHandler(channel, fake.handle);
    collector = AndroidCollector(now: () => now);
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('several days take one plugin call, each with its own window', () async {
    fake.windows = [
      [app('com.yt', 'YouTube', 300)],
      [app('com.yt', 'YouTube', 300)],
      [app('com.maps', 'Maps', 600)],
    ];

    final result = await collector.collectDays([today, yesterday, twoAgo]);

    expect(fake.count('usageByWindow'), 1);
    expect(fake.only('usageByWindow').arguments, {
      'windows': [
        [ms(today), ms(now)],
        [ms(yesterday), ms(today)],
        [ms(twoAgo), ms(yesterday)],
      ],
    });
    expect(result, {
      today: [
        const AppUsage(appId: 'com.yt', appName: 'YouTube', seconds: 300),
      ],
      yesterday: [
        const AppUsage(appId: 'com.yt', appName: 'YouTube', seconds: 300),
      ],
      twoAgo: [
        const AppUsage(appId: 'com.maps', appName: 'Maps', seconds: 600),
      ],
    });
  });

  test('a day still open ends its window at now', () async {
    await collector.collectDays([today]);
    expect(fake.only('usageByWindow').arguments, {
      'windows': [
        [ms(today), ms(now)],
      ],
    });
  });

  test('collectDay delegates to collectDays', () async {
    fake.windows = [
      [app('com.yt', 'YouTube', 60)],
    ];
    expect(await collector.collectDay(DateTime(2026, 11, 17, 8)), [
      const AppUsage(appId: 'com.yt', appName: 'YouTube', seconds: 60),
    ]);
    expect(fake.count('usageByWindow'), 1);
  });

  test('a future day needs no channel call at all', () async {
    final result = await collector.collectDays([DateTime(2026, 11, 18)]);
    expect(result, {DateTime(2026, 11, 18): isEmpty});
    expect(fake.calls, isEmpty);
  });

  test('apps are sorted by seconds, highest first', () async {
    fake.windows = [
      [
        app('com.maps', 'Maps', 60),
        app('com.yt', 'YouTube', 900),
        app('com.chat', 'Chat', 300),
      ],
    ];
    final apps = (await collector.collectDays([today]))[today]!;
    expect(apps.map((a) => a.appId), ['com.yt', 'com.chat', 'com.maps']);
  });

  test('a short reply leaves the remaining days empty', () async {
    fake.windows = [
      [app('com.yt', 'YouTube', 60)],
    ];
    final result = await collector.collectDays([today, yesterday]);
    expect(result[today], hasLength(1));
    expect(result[yesterday], isEmpty);
  });

  test('malformed plugin data is skipped, not fatal', () async {
    fake.windows = [
      [
        'not a map',
        {'pkg': 7, 'label': 'x', 'seconds': 1},
        {'pkg': 'com.maps', 'label': 'Maps', 'seconds': 'many'},
        {'pkg': '', 'label': 'Blank', 'seconds': 5},
        {'pkg': 'com.zero', 'label': 'Zero', 'seconds': 0},
        {'pkg': 'com.yt', 'label': 42, 'seconds': 120},
      ],
      'not a list',
    ];
    expect(await collector.collectDays([today, yesterday]), {
      today: [const AppUsage(appId: 'com.yt', appName: 'com.yt', seconds: 120)],
      yesterday: isEmpty,
    });
  });

  group('AndroidBattery', () {
    test('reports whether MyUse is exempt', () async {
      expect(await AndroidBattery().isUnrestricted(), isTrue);
      fake.unrestricted = false;
      expect(await AndroidBattery().isUnrestricted(), isFalse);
      fake.unrestricted = null;
      expect(await AndroidBattery().isUnrestricted(), isFalse);
    });

    test('opens the battery settings', () async {
      await AndroidBattery().openSettings();
      expect(fake.count('openBatteryOptimizationSettings'), 1);
    });
  });
}
