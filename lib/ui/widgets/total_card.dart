import 'package:flutter/material.dart';

String formatDuration(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  if (h >= 1) return '${h}h ${m.toString().padLeft(2, '0')}m';
  if (m >= 1) return '${m}m';
  return '<1m';
}

class TotalCard extends StatelessWidget {
  final int totalSeconds;
  const TotalCard({super.key, required this.totalSeconds});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(formatDuration(totalSeconds), style: t.headlineLarge),
            const SizedBox(width: 8),
            Text('total', style: t.bodyLarge),
          ],
        ),
      ),
    );
  }
}
