import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/day.dart';
import 'package:myuse/platform/windows/accumulator.dart';
import 'package:myuse/platform/windows/foreground_probe.dart';

ForegroundSample s(String? id, {int idle = 0, String? name}) =>
    ForegroundSample(appId: id, appName: name ?? id, idleMs: idle);

void main() {
  final t0 = DateTime(2026, 3, 10, 12, 0, 0);

  test('credits elapsed to current app', () {
    final a = UsageAccumulator();
    a.tick(t0, s('chrome.exe', name: 'Chrome'));
    a.tick(t0.add(const Duration(seconds: 5)), s('chrome.exe', name: 'Chrome'));
    final d = a.drain();
    expect(d, hasLength(1));
    expect(d.single.appId, 'chrome.exe');
    expect(d.single.appName, 'Chrome');
    expect(d.single.seconds, 5);
    expect(d.single.day, dayOf(t0));
  });

  test('idle not counted', () {
    final a = UsageAccumulator();
    a.tick(t0, s('chrome.exe'));
    a.tick(t0.add(const Duration(seconds: 5)), s('chrome.exe', idle: 300000));
    expect(a.drain(), isEmpty);
  });

  test('gap over 15s credits nothing', () {
    final a = UsageAccumulator();
    a.tick(t0, s('chrome.exe'));
    a.tick(t0.add(const Duration(minutes: 20)), s('chrome.exe'));
    expect(a.drain(), isEmpty);
  });

  test('locked not counted', () {
    final a = UsageAccumulator();
    a.tick(t0, s('lockapp.exe'));
    a.tick(t0.add(const Duration(seconds: 5)), s('lockapp.exe'));
    expect(a.drain(), isEmpty);
  });

  test('null appId counts as Other', () {
    final a = UsageAccumulator();
    a.tick(t0, s(null));
    a.tick(t0.add(const Duration(seconds: 5)), s(null));
    final d = a.drain();
    expect(d.single.appId, 'unknown');
    expect(d.single.appName, 'Other');
    expect(d.single.seconds, 5);
  });

  test('no foreground window credits nothing', () {
    final a = UsageAccumulator();
    a.tick(t0, ForegroundSample.none(idleMs: 0));
    a.tick(
      t0.add(const Duration(seconds: 5)),
      ForegroundSample.none(idleMs: 0),
    );
    expect(a.drain(), isEmpty);
  });

  test('tick across midnight splits seconds', () {
    final a = UsageAccumulator();
    final before = DateTime(2026, 3, 10, 23, 59, 57);
    final after = DateTime(2026, 3, 11, 0, 0, 2);
    a.tick(before, s('chrome.exe'));
    a.tick(after, s('chrome.exe'));
    final d = a.drain()..sort((x, y) => x.day.compareTo(y.day));
    expect(d, hasLength(2));
    expect(d[0].day, DateTime(2026, 3, 10));
    expect(d[0].seconds, 3);
    expect(d[1].day, DateTime(2026, 3, 11));
    expect(d[1].seconds, 2);
  });

  test('drain merges and clears', () {
    final a = UsageAccumulator();
    for (var i = 0; i < 3; i++) {
      a.tick(t0.add(Duration(seconds: 5 * i)), s('chrome.exe'));
    }
    final d = a.drain();
    expect(d, hasLength(1));
    expect(d.single.seconds, 10);
    expect(a.drain(), isEmpty);
  });
}
