import 'package:flutter/material.dart';

import '../../core/summary.dart';
import 'platform_style.dart';
import 'total_card.dart';

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'[\s._-]+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts[0][0] + parts[1][0]).toUpperCase();
}

class AppTile extends StatelessWidget {
  final RankedApp app;
  const AppTile({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      leading: CircleAvatar(child: Text(_initials(app.appName))),
      title: Text(app.appName),
      subtitle: Align(
        alignment: Alignment.centerLeft,
        child: Icon(
          platformIcon(app.platform),
          size: 16,
          color: platformColor(cs, app.platform),
        ),
      ),
      trailing: Text(formatDuration(app.seconds)),
    );
  }
}
