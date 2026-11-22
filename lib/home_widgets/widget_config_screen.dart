import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/error_capture.dart';
import 'widget_bridge.dart';
import 'widget_config.dart';
import 'widget_preview.dart';

/// Per-widget settings, opened by WidgetConfigActivity on placement and from
/// the widget's ⚙. Save writes `widget_config_<id>`; Back writes nothing.
class WidgetConfigScreen extends StatefulWidget {
  final int id;

  /// `small` (2×2) or `wide` (2×4).
  final String size;
  final WidgetBridge bridge;
  final Future<void> Function(bool saved) onDone;

  const WidgetConfigScreen({
    super.key,
    required this.id,
    required this.size,
    required this.bridge,
    required this.onDone,
  });

  @override
  State<WidgetConfigScreen> createState() => _WidgetConfigScreenState();
}

class _WidgetConfigScreenState extends State<WidgetConfigScreen> {
  WidgetConfig? _config;
  Map<String, dynamic>? _snapshot;
  bool _finished = false;

  String get _key => 'widget_config_${widget.id}';

  @override
  void initState() {
    super.initState();
    fireAndForget('Loading widget config', _load);
  }

  Future<void> _load() async {
    final config = _decode(await _read(_key));
    final snapshot = _decode(await _read('widget_snapshot'));
    if (!mounted) return;
    setState(() {
      _config = WidgetConfig.fromJson(config);
      _snapshot = snapshot;
    });
  }

  Future<String?> _read(String key) async {
    try {
      return await widget.bridge.read(key);
    } catch (e) {
      debugPrint('Reading $key failed: $e');
      return null;
    }
  }

  static Map<String, dynamic>? _decode(String? raw) {
    if (raw == null) return null;
    try {
      final v = jsonDecode(raw);
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  /// Applies [edit] to the current config, so handlers never act on a stale copy.
  void _update(WidgetConfig Function(WidgetConfig c) edit) {
    final c = _config;
    if (c != null) setState(() => _config = edit(c));
  }

  Future<void> _save() async {
    final config = _config;
    if (config == null || _finished) return;
    _finished = true;
    try {
      await widget.bridge.write(_key, jsonEncode(config.toJson()));
      await widget.bridge.updateAll();
    } catch (e) {
      _finished = false;
      debugPrint('Saving widget config failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text("Couldn't save")));
      }
      return;
    }
    await widget.onDone(true);
  }

  Future<void> _cancel() async {
    if (_finished) return;
    _finished = true;
    await widget.onDone(false);
  }

  /// Snapshot devices as (id, label), or empty when there is no usable snapshot.
  List<(String, String)> get _devices {
    final list = _snapshot?['devices'];
    if (list is! List) return const [];
    return [
      for (final d in list)
        if (d is Map && d['id'] is String)
          (
            d['id'] as String,
            '${_emoji(d['platform'])} ${d['name'] is String ? d['name'] : ''}',
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Cancel',
            onPressed: _cancel,
          ),
          title: const Text('Widget settings'),
        ),
        body: config == null
            ? const Center(child: CircularProgressIndicator())
            : _form(context, config),
      ),
    );
  }

  Widget _form(BuildContext context, WidgetConfig config) {
    final t = Theme.of(context).textTheme;
    Widget heading(String s) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(s, style: t.titleSmall),
    );

    final devices = _devices;
    final known =
        config.devices == 'all' || devices.any((d) => d.$1 == config.devices);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: widget.size == 'wide' ? 420 : 220,
            ),
            child: WidgetPreview(
              config: config,
              snapshot: _snapshot,
              size: widget.size,
            ),
          ),
        ),
        heading('Device'),
        DropdownButton<String>(
          key: const Key('device-dropdown'),
          isExpanded: true,
          value: config.devices,
          items: [
            const DropdownMenuItem(value: 'all', child: Text('All devices')),
            for (final d in devices)
              DropdownMenuItem(value: d.$1, child: Text(d.$2)),
            if (!known)
              DropdownMenuItem(
                value: config.devices,
                child: const Text('Unknown device'),
              ),
          ],
          onChanged: (v) {
            if (v != null) _update((c) => c.copyWith(devices: v));
          },
        ),
        if (widget.size == 'wide') ...[
          heading('Panel'),
          SegmentedButton<WidgetPanel>(
            key: const Key('panel-toggle'),
            segments: const [
              ButtonSegment(value: WidgetPanel.graph, label: Text('Graph')),
              ButtonSegment(value: WidgetPanel.apps, label: Text('Top apps')),
            ],
            selected: {config.panel},
            onSelectionChanged: (s) =>
                _update((c) => c.copyWith(panel: s.first)),
          ),
        ],
        heading('Background'),
        _Swatches(config: config, onChanged: _update),
        heading('Text'),
        SegmentedButton<TextMode>(
          key: const Key('text-mode'),
          segments: const [
            ButtonSegment(value: TextMode.auto, label: Text('Auto')),
            ButtonSegment(value: TextMode.light, label: Text('Light')),
            ButtonSegment(value: TextMode.dark, label: Text('Dark')),
          ],
          selected: {config.text},
          onSelectionChanged: (s) => _update((c) => c.copyWith(text: s.first)),
        ),
        heading('Transparency'),
        Row(
          children: [
            Expanded(
              child: Slider(
                key: const Key('opacity-slider'),
                value: config.opacity,
                divisions: 20,
                label: 'Opacity ${(config.opacity * 100).round()}%',
                // The System background is always solid; the stored
                // opacity is kept for when a colour is picked again.
                onChanged: config.useSystemColors
                    ? null
                    : (v) => _update(
                        (c) => c.copyWith(opacity: (v * 20).round() / 20),
                      ),
              ),
            ),
            SizedBox(
              width: 96,
              child: Text('Opacity ${(config.opacity * 100).round()}%'),
            ),
          ],
        ),
        if (config.useSystemColors)
          Text(
            'System background is always solid',
            style: t.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

String _emoji(Object? platform) => switch (platform) {
  'android' => '📱',
  'windows' => '💻',
  _ => '•',
};

class _Swatches extends StatelessWidget {
  final WidgetConfig config;
  final void Function(WidgetConfig Function(WidgetConfig c) edit) onChanged;

  const _Swatches({required this.config, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bgArgb = config.bg.toARGB32();
    final presetIndex = config.useSystemColors
        ? -1
        : widgetPresets.indexWhere((c) => c.toARGB32() == bgArgb);
    final custom = !config.useSystemColors && presetIndex < 0;

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (var i = 0; i < widgetPresets.length; i++)
          _Swatch(
            key: Key('swatch-$i'),
            color: widgetPresets[i],
            selected: presetIndex == i,
            tooltip: 'Preset ${i + 1}',
            onTap: () => onChanged(
              (c) => c.copyWith(bg: widgetPresets[i], useSystemColors: false),
            ),
          ),
        _Swatch(
          key: const Key('swatch-system'),
          color: scheme.surface,
          selected: config.useSystemColors,
          tooltip: 'System',
          label: 'Sys',
          onTap: () => onChanged((c) => c.copyWith(useSystemColors: true)),
        ),
        _Swatch(
          key: const Key('swatch-custom'),
          color: custom ? config.bg : scheme.surfaceContainerHighest,
          selected: custom,
          tooltip: 'Custom…',
          icon: custom ? null : Icons.palette_outlined,
          onTap: () async {
            final picked = await showDialog<Color>(
              context: context,
              builder: (_) => _HsvDialog(initial: config.bg),
            );
            if (picked != null) {
              onChanged((c) => c.copyWith(bg: picked, useSystemColors: false));
            }
          },
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  final Color color;
  final bool selected;
  final String tooltip;
  final String? label;
  final IconData? icon;
  final VoidCallback onTap;

  const _Swatch({
    super.key,
    required this.color,
    required this.selected,
    required this.tooltip,
    required this.onTap,
    this.label,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg =
        contrastRatio(Colors.white, color) >= contrastRatio(Colors.black, color)
        ? Colors.white
        : Colors.black;
    Widget? child;
    if (selected) {
      child = Icon(Icons.check, color: fg, size: 20);
    } else if (icon != null) {
      child = Icon(icon, color: fg, size: 20);
    } else if (label != null) {
      child = Text(label!, style: TextStyle(color: fg, fontSize: 11));
    }
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: selected ? 3 : 1,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Hue (0–360), saturation (0–1) and value (0–1) sliders with a live swatch.
class _HsvDialog extends StatefulWidget {
  final Color initial;

  const _HsvDialog({required this.initial});

  @override
  State<_HsvDialog> createState() => _HsvDialogState();
}

class _HsvDialogState extends State<_HsvDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);

  @override
  Widget build(BuildContext context) {
    Widget slider(
      String name,
      double value,
      double max,
      HSVColor Function(double) apply,
    ) => Row(
      children: [
        SizedBox(width: 84, child: Text(name)),
        Expanded(
          child: Slider(
            value: value,
            max: max,
            onChanged: (v) => setState(() => _hsv = apply(v)),
          ),
        ),
      ],
    );

    return AlertDialog(
      title: const Text('Custom colour'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            key: const Key('hsv-preview'),
            height: 56,
            decoration: BoxDecoration(
              color: _hsv.toColor(),
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          const SizedBox(height: 12),
          slider('Hue', _hsv.hue, 360, _hsv.withHue),
          slider('Saturation', _hsv.saturation, 1, _hsv.withSaturation),
          slider('Brightness', _hsv.value, 1, _hsv.withValue),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.of(context).pop(_hsv.toColor().withValues(alpha: 1)),
          child: const Text('OK'),
        ),
      ],
    );
  }
}
