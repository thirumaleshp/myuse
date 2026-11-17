import 'package:flutter/material.dart';

import '../../core/models.dart';
import 'platform_style.dart';

String formatAgo(DateTime? t, DateTime now) {
  if (t == null) return 'never';
  final d = now.difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

class DeviceStatus extends StatelessWidget {
  final List<DeviceInfo> devices;
  final void Function(DeviceInfo device)? onTap;
  const DeviceStatus({super.key, required this.devices, this.onTap});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Column(
      children: [
        for (final d in devices)
          ListTile(
            leading: Icon(platformIcon(d.platform)),
            title: Text(d.name),
            subtitle: Text(
              d.lastSeenAt == null
                  ? 'synced never'
                  : 'synced ${formatAgo(d.lastSeenAt, now)}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: onTap == null ? null : () => onTap!(d),
          ),
      ],
    );
  }
}
