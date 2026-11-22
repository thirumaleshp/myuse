import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../data/sync_errors.dart';
import '../core/error_capture.dart';
import '../home_widgets/widget_providers.dart';
import 'dashboard_data.dart';
import 'device_detail_screen.dart';
import 'providers.dart';
import 'settings_screen.dart';
import 'widgets/app_tile.dart';
import 'widgets/device_split_bar.dart';
import 'widgets/device_status.dart';
import 'widgets/total_card.dart';
import 'widgets/week_chart.dart';

/// Syncs, then reloads the dashboard's shared week data once. With
/// [awaitReload] the reload is awaited so pull-to-refresh keeps its spinner
/// until the data lands. Shared by pull-to-refresh and the AppBar button
/// (RefreshIndicator ignores mouse drags, so Windows needs the button). Also
/// republishes the home-screen widget snapshot from that same reload, after a
/// failed sync too (it falls back to local totals).
Future<void> _syncAndReload(
  BuildContext context,
  WidgetRef ref, {
  bool awaitReload = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await syncWithRecovery(ref.read, ref.invalidate);
  } catch (e, st) {
    logError('Sync failed', e, st);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Sync failed: ${syncFailureReason(e)} — showing last data',
        ),
      ),
    );
  }
  // The ref is unusable once the dashboard is gone.
  if (!context.mounted) return;
  ref.invalidate(weekDataProvider);
  // Not awaited: the widgets shouldn't hold the spinner. It reuses the
  // reload above rather than fetching again. Never throws.
  fireAndForget('Widget publish', () => publishWidgetsFromRef(ref));
  if (!awaitReload) return;
  try {
    await ref.read(weekDataProvider.future);
  } catch (e, st) {
    // The error state is rendered by the provider's own consumers.
    logError('Dashboard reload failed', e, st);
  }
}

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('MyUse'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh',
              onPressed: () => _syncAndReload(context, ref),
            ),
            IconButton(
              icon: const Icon(Icons.settings),
              tooltip: 'Settings',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
              ),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Today'),
              Tab(text: 'Week'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _RangeView(range: DashRange.today),
            _RangeView(range: DashRange.week),
          ],
        ),
      ),
    );
  }
}

class _RangeView extends ConsumerWidget {
  final DashRange range;
  const _RangeView({required this.range});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(dashboardDataProvider(range));
    return RefreshIndicator(
      onRefresh: () => _syncAndReload(context, ref, awaitReload: true),
      child: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) {
          debugPrint('Dashboard load failed: $e');
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(24),
            children: [
              const Text("Couldn't load usage. Pull down or tap Retry."),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: () => ref.invalidate(weekDataProvider),
                  child: const Text('Retry'),
                ),
              ),
            ],
          );
        },
        data: (data) => _Body(data: data),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  final DashboardData data;
  const _Body({required this.data});

  @override
  Widget build(BuildContext context) {
    final summary = data.summary;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        if (data.offline)
          MaterialBanner(
            content: const Text('Offline — showing last synced data'),
            leading: const Icon(Icons.cloud_off),
            actions: const [SizedBox.shrink()],
          ),
        TotalCard(totalSeconds: summary.totalSeconds),
        const SizedBox(height: 12),
        if (data.range == DashRange.week)
          WeekChart(
            secondsByDayByDevice: summary.secondsByDayByDevice,
            devices: data.devices,
          )
        else
          DeviceSplitBar(
            devices: data.devices,
            secondsByDevice: summary.secondsByDevice,
          ),
        const SizedBox(height: 16),
        Text('Top apps', style: Theme.of(context).textTheme.titleMedium),
        for (final app in summary.topApps.take(10)) AppTile(app: app),
        if (summary.topApps.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('No usage recorded yet'),
          ),
        const SizedBox(height: 16),
        Text('Devices', style: Theme.of(context).textTheme.titleMedium),
        DeviceStatus(
          devices: data.devices,
          onTap: (d) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  DeviceDetailScreen(deviceId: d.id, range: data.range),
            ),
          ),
        ),
      ],
    );
  }
}
