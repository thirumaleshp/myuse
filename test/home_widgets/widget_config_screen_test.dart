import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/home_widgets/widget_bridge.dart';
import 'package:myuse/home_widgets/widget_config.dart';
import 'package:myuse/home_widgets/widget_config_screen.dart';

class FakeBridge implements WidgetBridge {
  final data = <String, String>{};
  int updates = 0;

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> remove(String key) async => data.remove(key);

  @override
  Future<void> updateAll() async => updates++;
}

Map<String, dynamic> _snapshot() => {
  'v': 1,
  'generatedAt': '2026-11-17T14:05:00Z',
  'day': '2026-11-17',
  'devices': [
    {
      'id': 'ph',
      'name': 'My Phone',
      'platform': 'android',
      'todaySeconds': 9720,
    },
    {'id': 'pc', 'name': 'My PC', 'platform': 'windows', 'todaySeconds': 8400},
  ],
  'week': [],
  'topAppsAll': [],
  'topAppsByDevice': {},
};

void main() {
  late FakeBridge bridge;
  late List<bool> done;

  setUp(() {
    bridge = FakeBridge()..data['widget_snapshot'] = jsonEncode(_snapshot());
    done = [];
  });

  Future<void> pump(WidgetTester tester, {String size = 'small'}) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: WidgetConfigScreen(
          id: 7,
          size: size,
          bridge: bridge,
          onDone: (saved) async => done.add(saved),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Slider opacitySlider(WidgetTester tester) =>
      tester.widget<Slider>(find.byKey(const Key('opacity-slider')));

  BoxDecoration previewBg(WidgetTester tester) =>
      tester
              .widget<Container>(find.byKey(const Key('widget-preview-bg')))
              .decoration!
          as BoxDecoration;

  testWidgets('loads defaults when no config', (tester) async {
    await pump(tester);

    expect(find.text('All devices'), findsWidgets);
    expect(opacitySlider(tester).value, 0.65);
    final text = tester.widget<SegmentedButton<TextMode>>(
      find.byKey(const Key('text-mode')),
    );
    expect(text.selected, {TextMode.auto});
    expect(
      previewBg(tester).color,
      const Color(0xFF1E1E2E).withValues(alpha: 0.65),
    );
  });

  testWidgets('panel toggle only for wide', (tester) async {
    await pump(tester, size: 'small');
    expect(find.byKey(const Key('panel-toggle')), findsNothing);

    await pump(tester, size: 'wide');
    expect(find.byKey(const Key('panel-toggle')), findsOneWidget);
    expect(find.text('Top apps'), findsOneWidget);
  });

  testWidgets('save writes config and calls onDone true', (tester) async {
    await pump(tester, size: 'wide');

    await tester.tap(find.text('Top apps'));
    await tester.tap(find.byKey(const Key('swatch-6')));
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    opacitySlider(tester).onChanged!(0.4);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('device-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('📱 My Phone').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();

    final saved = jsonDecode(bridge.data['widget_config_7']!);
    expect(saved, {
      'devices': 'ph',
      'panel': 'apps',
      'bg': '#F5F5F5',
      'text': 'dark',
      'opacity': 0.4,
    });
    expect(bridge.updates, 1);
    expect(done, [true]);
  });

  testWidgets('cancel does not save', (tester) async {
    bridge.data['widget_config_7'] = jsonEncode(
      WidgetConfig.defaults.copyWith(opacity: 0.3).toJson(),
    );
    await pump(tester);
    expect(opacitySlider(tester).value, 0.3);

    opacitySlider(tester).onChanged!(0.9);
    await tester.tap(find.byKey(const Key('swatch-6')));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(done, [false]);
    expect(jsonDecode(bridge.data['widget_config_7']!)['opacity'], 0.3);
    expect(bridge.updates, 0);
  });

  testWidgets('preview reflects opacity and colour', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('swatch-6')));
    await tester.pumpAndSettle();
    opacitySlider(tester).onChanged!(0.25);
    await tester.pumpAndSettle();

    expect(
      previewBg(tester).color,
      const Color(0xFFF5F5F5).withValues(alpha: 0.25),
    );
    // Auto text on a light background is dark.
    final total = tester.widget<Text>(find.byKey(const Key('preview-total')));
    expect(total.style!.color, const Color(0xFF000000));
    expect(total.data, '5h 02m');
  });

  testWidgets('system background disables transparency and is opaque', (
    tester,
  ) async {
    await pump(tester);
    opacitySlider(tester).onChanged!(0.4);
    await tester.pumpAndSettle();
    expect(find.text('System background is always solid'), findsNothing);

    await tester.tap(find.byKey(const Key('swatch-system')));
    await tester.pumpAndSettle();
    expect(opacitySlider(tester).onChanged, isNull);
    expect(find.text('System background is always solid'), findsOneWidget);
    expect(previewBg(tester).color!.a, 1.0);

    // The stored opacity survives and comes back with a custom colour.
    await tester.tap(find.byKey(const Key('swatch-0')));
    await tester.pumpAndSettle();
    expect(opacitySlider(tester).onChanged, isNotNull);
    expect(find.text('System background is always solid'), findsNothing);
    expect(previewBg(tester).color!.a, closeTo(0.4, 0.001));
  });

  testWidgets('system background keeps the stored opacity on save', (
    tester,
  ) async {
    await pump(tester);
    opacitySlider(tester).onChanged!(0.4);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('swatch-system')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    final saved = jsonDecode(bridge.data['widget_config_7']!) as Map;
    expect(saved['bg'], 'system');
    expect(saved['opacity'], 0.4);
  });
}
