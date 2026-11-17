import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/home_widgets/widget_config.dart';

void main() {
  test('defaults', () {
    const d = WidgetConfig.defaults;
    expect(d.devices, 'all');
    expect(d.panel, WidgetPanel.graph);
    expect(d.bg, const Color(0xFF1E1E2E));
    expect(d.text, TextMode.auto);
    expect(d.opacity, 0.65);
    expect(d.useSystemColors, false);
  });

  test('fromJson null gives defaults', () {
    expect(WidgetConfig.fromJson(null), WidgetConfig.defaults);
  });

  test('fromJson is defensive about wrong types and unknown values', () {
    final c = WidgetConfig.fromJson({
      'devices': 5,
      'panel': 'nope',
      'bg': 12,
      'text': null,
      'opacity': 'x',
    });
    expect(c, WidgetConfig.defaults);
    expect(WidgetConfig.fromJson({'bg': '#ZZZZZZ'}), WidgetConfig.defaults);
  });

  test('json round-trip', () {
    const c = WidgetConfig(
      devices: 'dev-1',
      panel: WidgetPanel.apps,
      bg: Color(0xFFF5F5F5),
      text: TextMode.dark,
      opacity: 0.4,
    );
    final j = c.toJson();
    expect(j['bg'], '#F5F5F5');
    expect(j['panel'], 'apps');
    expect(WidgetConfig.fromJson(j), c);
  });

  test('json round-trip system', () {
    final c = WidgetConfig.defaults.copyWith(useSystemColors: true);
    final j = c.toJson();
    expect(j['bg'], materialYouPreset);
    final back = WidgetConfig.fromJson(j);
    expect(back.useSystemColors, true);
    expect(back.bg, WidgetConfig.defaults.bg);
    expect(back, c);
  });

  test('opacity clamped', () {
    expect(WidgetConfig.fromJson({'opacity': 3}).opacity, 1.0);
    expect(WidgetConfig.fromJson({'opacity': -1}).opacity, 0.0);
    expect(WidgetConfig.defaults.copyWith(opacity: 9).opacity, 1.0);
  });

  test('auto text is dark on light bg', () {
    final c = WidgetConfig.defaults.copyWith(bg: const Color(0xFFF5F5F5));
    expect(resolvedTextColor(c), const Color(0xFF000000));
  });

  test('auto text is light on dark bg', () {
    expect(resolvedTextColor(WidgetConfig.defaults), const Color(0xFFFFFFFF));
  });

  test('explicit light/dark text modes', () {
    expect(resolvedTextColor(WidgetConfig.defaults.copyWith(text: TextMode.dark)),
        const Color(0xFF000000));
    expect(resolvedTextColor(WidgetConfig.defaults.copyWith(text: TextMode.light)),
        const Color(0xFFFFFFFF));
  });

  test('system colors with auto text follows system (null)', () {
    final c = WidgetConfig.defaults.copyWith(useSystemColors: true);
    expect(resolvedTextColor(c), isNull);
  });

  test('contrastRatio known values', () {
    expect(contrastRatio(const Color(0xFF000000), const Color(0xFFFFFFFF)),
        closeTo(21.0, 0.01));
    expect(contrastRatio(const Color(0xFFFFFFFF), const Color(0xFFFFFFFF)),
        closeTo(1.0, 0.001));
  });

  test('auto text meets 4.5 on every preset', () {
    expect(widgetPresets.length, 8);
    expect(widgetPresets, contains(const Color(0xFF1E1E2E)));
    for (final p in widgetPresets) {
      final c = WidgetConfig.defaults.copyWith(bg: p);
      final t = resolvedTextColor(c)!;
      expect(contrastRatio(t, p), greaterThanOrEqualTo(4.5),
          reason: 'preset ${p.toARGB32().toRadixString(16)}');
    }
  });

  test('hex parsing', () {
    expect(WidgetConfig.fromJson({'bg': '#f5f5f5'}).bg, const Color(0xFFF5F5F5));
    expect(WidgetConfig.fromJson({'bg': 'F5F5F5'}).bg, WidgetConfig.defaults.bg);
    expect(WidgetConfig.fromJson({'bg': '#FFF5F5F5'}).bg,
        WidgetConfig.defaults.bg);
    expect(WidgetConfig.fromJson({'bg': '#FFF'}).bg, WidgetConfig.defaults.bg);
  });

  test('NaN and infinite opacity fall back to default', () {
    expect(
        WidgetConfig(
                devices: 'all',
                panel: WidgetPanel.graph,
                bg: WidgetConfig.defaults.bg,
                text: TextMode.auto,
                opacity: double.nan)
            .opacity,
        0.65);
    expect(WidgetConfig.defaults.copyWith(opacity: double.infinity).opacity,
        0.65);
    expect(WidgetConfig.fromJson({'opacity': double.nan}).opacity, 0.65);
  });

  test('auto text on mid-luminance backgrounds', () {
    expect(
        resolvedTextColor(
            WidgetConfig.defaults.copyWith(bg: const Color(0xFF808080))),
        const Color(0xFF000000));
    expect(
        resolvedTextColor(
            WidgetConfig.defaults.copyWith(bg: const Color(0xFF707070))),
        const Color(0xFFFFFFFF));
  });

  test('auto text is at least 4.5:1 on every grey and random colours', () {
    final backgrounds = <Color>[
      for (var v = 0; v < 256; v++) Color(0xFF000000 | (v << 16) | (v << 8) | v),
    ];
    final random = math.Random(20261117);
    for (var i = 0; i < 500; i++) {
      backgrounds.add(Color(0xFF000000 | random.nextInt(0x1000000)));
    }
    for (final bg in backgrounds) {
      final t = resolvedTextColor(WidgetConfig.defaults.copyWith(bg: bg))!;
      expect(contrastRatio(t, bg), greaterThanOrEqualTo(4.5),
          reason: 'bg ${bg.toARGB32().toRadixString(16)}');
    }
  });
}
