import 'dart:math' as math;

import 'package:flutter/painting.dart';

enum WidgetPanel { graph, apps }

enum TextMode { auto, light, dark }

/// Stored as `bg: "system"` when the widget follows the system's dynamic
/// (Material You) colours.
const String materialYouPreset = 'system';

/// Background swatches offered in the configure screen (dark, mid, light).
const List<Color> widgetPresets = [
  Color(0xFF1E1E2E), // default, deep indigo
  Color(0xFF0F172A), // midnight
  Color(0xFF1B4332), // forest
  Color(0xFF4A1D3D), // plum
  Color(0xFF1D4ED8), // blue (mid)
  Color(0xFFB91C1C), // red (mid)
  Color(0xFFF5F5F5), // light grey
  Color(0xFFFFF1D6), // warm cream
];

const Color _textLight = Color(0xFFFFFFFF);
const Color _textDark = Color(0xFF000000);

/// Per-widget configuration, stored as JSON under `widget_config_<id>`.
class WidgetConfig {
  /// `"all"` or a device id.
  final String devices;
  final WidgetPanel panel;

  /// Background colour. When [useSystemColors] is true this keeps the default
  /// colour and is only used for previews.
  final Color bg;
  final TextMode text;

  /// Background opacity, 0..1.
  final double opacity;

  /// True when the widget follows system (Material You) colours; serialised
  /// as `bg: "system"`.
  final bool useSystemColors;

  const WidgetConfig({
    required this.devices,
    required this.panel,
    required this.bg,
    required this.text,
    required double opacity,
    this.useSystemColors = false,
  }) : opacity = (opacity - opacity) != 0
            ? 0.65 // NaN or infinite
            : (opacity < 0 ? 0 : (opacity > 1 ? 1 : opacity));

  static const WidgetConfig defaults = WidgetConfig(
    devices: 'all',
    panel: WidgetPanel.graph,
    bg: Color(0xFF1E1E2E),
    text: TextMode.auto,
    opacity: 0.65,
  );

  Map<String, dynamic> toJson() => {
        'devices': devices,
        'panel': panel.name,
        'bg': useSystemColors ? materialYouPreset : _toHex(bg),
        'text': text.name,
        'opacity': opacity,
      };

  /// Never throws: any missing or wrongly typed field falls back to its default.
  static WidgetConfig fromJson(Map<String, dynamic>? json) {
    if (json == null) return defaults;
    final devices = json['devices'];
    final bgRaw = json['bg'];
    final opacity = json['opacity'];
    final system = bgRaw == materialYouPreset;
    return WidgetConfig(
      devices: devices is String && devices.isNotEmpty
          ? devices
          : defaults.devices,
      panel: _enumByName(WidgetPanel.values, json['panel']) ?? defaults.panel,
      bg: (bgRaw is String ? _parseHex(bgRaw) : null) ?? defaults.bg,
      text: _enumByName(TextMode.values, json['text']) ?? defaults.text,
      opacity: opacity is num && opacity.isFinite
          ? opacity.toDouble()
          : defaults.opacity,
      useSystemColors: system,
    );
  }

  WidgetConfig copyWith({
    String? devices,
    WidgetPanel? panel,
    Color? bg,
    TextMode? text,
    double? opacity,
    bool? useSystemColors,
  }) =>
      WidgetConfig(
        devices: devices ?? this.devices,
        panel: panel ?? this.panel,
        bg: bg ?? this.bg,
        text: text ?? this.text,
        opacity: opacity ?? this.opacity,
        useSystemColors: useSystemColors ?? this.useSystemColors,
      );

  @override
  bool operator ==(Object other) =>
      other is WidgetConfig &&
      other.devices == devices &&
      other.panel == panel &&
      other.bg.toARGB32() == bg.toARGB32() &&
      other.text == text &&
      other.opacity == opacity &&
      other.useSystemColors == useSystemColors;

  @override
  int get hashCode =>
      Object.hash(devices, panel, bg.toARGB32(), text, opacity, useSystemColors);

  @override
  String toString() => 'WidgetConfig(${toJson()})';
}

T? _enumByName<T extends Enum>(List<T> values, Object? name) {
  if (name is! String) return null;
  for (final v in values) {
    if (v.name == name) return v;
  }
  return null;
}

String _toHex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

Color? _parseHex(String s) {
  final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(s);
  if (m == null) return null;
  return Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

double _relativeLuminance(Color c) {
  double lin(double v) => v <= 0.04045
      ? v / 12.92
      : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
}

/// WCAG 2.x contrast ratio (1..21), symmetric in its arguments.
double contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// Text colour for [c], or null meaning "follow the system theme" (only when
/// [WidgetConfig.useSystemColors] is set and text mode is auto).
///
/// Auto rule (Kotlin must match exactly): whichever of white (0xFFFFFFFF) or
/// black (0xFF000000) has the higher WCAG contrast against [WidgetConfig.bg];
/// ties go to white. Black (not near-black) keeps the result at least 4.5:1 for
/// every background; the two cross over at about 4.58:1. The explicit Dark
/// mode is black too.
Color? resolvedTextColor(WidgetConfig c) {
  switch (c.text) {
    case TextMode.light:
      return _textLight;
    case TextMode.dark:
      return _textDark;
    case TextMode.auto:
      if (c.useSystemColors) return null;
      return contrastRatio(_textLight, c.bg) >= contrastRatio(_textDark, c.bg)
          ? _textLight
          : _textDark;
  }
}
