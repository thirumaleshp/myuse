import 'package:flutter/material.dart';

import '../core/day.dart';
import '../ui/widgets/total_card.dart' show formatDuration;
import 'widget_config.dart';

/// A Flutter look-alike of the home-screen widget, used as a live guide in the
/// settings screen. It is not pixel-identical to the Glance widget.
class WidgetPreview extends StatelessWidget {
  final WidgetConfig config;
  final Map<String, dynamic>? snapshot;

  /// `small` (2×2) or `wide` (2×4).
  final String size;

  const WidgetPreview({
    super.key,
    required this.config,
    required this.snapshot,
    required this.size,
  });

  bool get _wide => size == 'wide';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The real widget draws the System background solid, whatever opacity
    // is stored.
    final bg = config.useSystemColors
        ? scheme.surface.withValues(alpha: 1)
        : config.bg.withValues(alpha: config.opacity);
    final fg = resolvedTextColor(config) ?? scheme.onSurface;
    final data = _PreviewData.from(snapshot, config.devices);

    // Never scrolls: on very small screens extra rows are clipped rather than
    // flagged as an overflow.
    final left = SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            data.header,
            style: TextStyle(color: fg, fontSize: 12),
            maxLines: 1,
          ),
          Text(
            formatDuration(data.totalSeconds),
            key: const Key('preview-total'),
            style: TextStyle(
              color: fg,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
            maxLines: 1,
          ),
          const SizedBox(height: 4),
          for (final r in data.rows.take(_wide ? 4 : 3))
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      r.$1,
                      style: TextStyle(color: fg, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    formatDuration(r.$2),
                    style: TextStyle(color: fg, fontSize: 12),
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    return AspectRatio(
      aspectRatio: _wide ? 2.2 : 1.1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: CustomPaint(
          painter: const _CheckerPainter(),
          child: Container(
            key: const Key('widget-preview-bg'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: bg),
            child: _wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: left),
                      const SizedBox(width: 12),
                      Expanded(
                        child: config.panel == WidgetPanel.apps
                            ? _AppLines(apps: data.apps, color: fg)
                            : _Bars(values: data.week, color: fg),
                      ),
                    ],
                  )
                : left,
          ),
        ),
      ),
    );
  }
}

class _PreviewData {
  final String header;
  final int totalSeconds;
  final List<(String, int)> rows;
  final List<(String, int)> apps;
  final List<int> week;

  _PreviewData(this.header, this.totalSeconds, this.rows, this.apps, this.week);

  static const _placeholderRows = [('📱 Phone', 9720), ('💻 Laptop', 8400)];
  static const _placeholderApps = [
    ('YouTube', 4200),
    ('VS Code', 3300),
    ('Chrome', 2100),
  ];
  static const _placeholderWeek = [4, 6, 3, 7, 5, 6, 8];

  /// Never throws: anything unexpected in [snap] falls back to placeholders.
  static _PreviewData from(Map<String, dynamic>? snap, String selected) {
    try {
      if (snap != null && snap['devices'] is List) {
        return _fromSnapshot(snap, selected);
      }
    } catch (_) {
      // Malformed snapshot: show placeholders instead.
    }
    final now = TimeOfDay.now();
    return _PreviewData(
      'Today · ${_two(now.hour)}:${_two(now.minute)}',
      _placeholderRows.fold(0, (s, r) => s + r.$2),
      _placeholderRows,
      _placeholderApps,
      _placeholderWeek,
    );
  }

  static _PreviewData _fromSnapshot(
    Map<String, dynamic> snap,
    String selected,
  ) {
    final devices = [
      for (final d in (snap['devices'] as List).cast<Map<String, dynamic>>())
        (
          id: d['id'] as String,
          label: '${_emoji(d['platform'])} ${d['name'] ?? ''}',
          seconds: (d['todaySeconds'] as num?)?.toInt() ?? 0,
        ),
    ];
    final single = selected != 'all' && devices.any((d) => d.id == selected);
    final shown = devices.where((d) => !single || d.id == selected).toList()
      ..sort((a, b) => b.seconds.compareTo(a.seconds));

    final generated = DateTime.tryParse(snap['generatedAt'] as String? ?? '');
    final today = dayKey(dayOf(DateTime.now()));
    final label = snap['day'] == today ? 'Today' : 'Yesterday';
    final header = generated == null
        ? label
        : '$label · ${_two(generated.toLocal().hour)}:${_two(generated.toLocal().minute)}';

    final rawApps = single
        ? ((snap['topAppsByDevice'] as Map?)?[selected] as List?)
        : snap['topAppsAll'] as List?;
    final apps = [
      for (final a in (rawApps ?? const []).cast<Map<String, dynamic>>().take(
        3,
      ))
        (a['appName'] as String, (a['seconds'] as num).toInt()),
    ];
    final week = [
      for (final e
          in (snap['week'] as List? ?? const []).cast<Map<String, dynamic>>())
        (e['byDevice'] as Map).entries
            .where((x) => !single || x.key == selected)
            .fold<int>(0, (s, x) => s + (x.value as num).toInt()),
    ];

    return _PreviewData(
      header,
      shown.fold(0, (s, d) => s + d.seconds),
      [for (final d in shown) (d.label, d.seconds)],
      apps,
      week,
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}

String _emoji(Object? platform) => switch (platform) {
  'android' => '📱',
  'windows' => '💻',
  _ => '•',
};

class _AppLines extends StatelessWidget {
  final List<(String, int)> apps;
  final Color color;

  const _AppLines({required this.apps, required this.color});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: color, fontSize: 12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        for (final a in apps)
          Row(
            children: [
              Expanded(
                child: Text(
                  a.$1,
                  style: style,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(formatDuration(a.$2), style: style),
            ],
          ),
      ],
    );
  }
}

class _Bars extends StatelessWidget {
  final List<int> values;
  final Color color;

  const _Bars({required this.values, required this.color});

  @override
  Widget build(BuildContext context) {
    final max = values.fold<int>(0, (m, v) => v > m ? v : m);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final v in values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FractionallySizedBox(
                  widthFactor: 1,
                  heightFactor: max == 0 ? 0.02 : (v / max).clamp(0.02, 1.0),
                  alignment: Alignment.bottomCenter,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Grey checkerboard so the chosen transparency is visible.
class _CheckerPainter extends CustomPainter {
  const _CheckerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 10.0;
    final light = Paint()..color = const Color(0xFFCCCCCC);
    final dark = Paint()..color = const Color(0xFF999999);
    for (var y = 0.0; y < size.height; y += cell) {
      for (var x = 0.0; x < size.width; x += cell) {
        final even = ((x / cell).floor() + (y / cell).floor()).isEven;
        canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), even ? light : dark);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerPainter oldDelegate) => false;
}
