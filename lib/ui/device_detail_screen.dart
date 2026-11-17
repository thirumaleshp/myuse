import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dashboard_data.dart';
import 'widgets/app_tile.dart';
import 'widgets/total_card.dart';

/// Every app one device used in the selected range.
class DeviceDetailScreen extends ConsumerWidget {
  final String deviceId;
  final DashRange range;
  const DeviceDetailScreen({
    super.key,
    required this.deviceId,
    required this.range,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(dashboardDataProvider(range));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          async.value?.devices
                  .where((d) => d.id == deviceId)
                  .map((d) => d.name)
                  .firstOrNull ??
              'Device',
        ),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load usage: $e')),
        data: (data) {
          final summary = data.summary;
          final apps = [
            for (final a in summary.topApps)
              if (a.deviceId == deviceId) a,
          ];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TotalCard(totalSeconds: summary.secondsByDevice[deviceId] ?? 0),
              const SizedBox(height: 8),
              for (final a in apps) AppTile(app: a),
              if (apps.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No usage recorded yet'),
                ),
            ],
          );
        },
      ),
    );
  }
}
