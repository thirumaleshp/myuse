import 'package:flutter/material.dart';

import '../../core/models.dart';
import 'platform_style.dart';
import 'total_card.dart';

/// Stacked horizontal bar of each device's share, with a legend beneath.
class DeviceSplitBar extends StatelessWidget {
  final List<DeviceInfo> devices;
  final Map<String, int> secondsByDevice;
  const DeviceSplitBar({
    super.key,
    required this.devices,
    required this.secondsByDevice,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shown = [
      for (final d in devices)
        if ((secondsByDevice[d.id] ?? 0) > 0) d,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 12,
            child: Row(
              children: [
                for (final d in shown)
                  Expanded(
                    flex: secondsByDevice[d.id]!,
                    child: ColoredBox(color: platformColor(cs, d.platform)),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          children: [
            for (final d in shown)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.circle,
                    size: 10,
                    color: platformColor(cs, d.platform),
                  ),
                  const SizedBox(width: 4),
                  Text('${d.name}  ${formatDuration(secondsByDevice[d.id]!)}'),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
