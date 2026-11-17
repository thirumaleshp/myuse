import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/models.dart';
import 'platform_style.dart';

const _weekdayInitials = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

/// One bar per day, stacked by device.
class WeekChart extends StatelessWidget {
  final Map<DateTime, Map<String, int>> secondsByDayByDevice;
  final List<DeviceInfo> devices;
  const WeekChart({
    super.key,
    required this.secondsByDayByDevice,
    required this.devices,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.labelSmall;
    final days = secondsByDayByDevice.keys.toList()..sort();
    final groups = <BarChartGroupData>[];
    for (var i = 0; i < days.length; i++) {
      final perDevice = secondsByDayByDevice[days[i]]!;
      var acc = 0.0;
      final items = <BarChartRodStackItem>[];
      for (final d in devices) {
        final hours = (perDevice[d.id] ?? 0) / 3600;
        if (hours <= 0) continue;
        items.add(
          BarChartRodStackItem(acc, acc + hours, platformColor(cs, d.platform)),
        );
        acc += hours;
      }
      groups.add(
        BarChartGroupData(
          x: i,
          barRods: [
            BarChartRodData(
              toY: acc,
              width: 18,
              borderRadius: BorderRadius.circular(4),
              color: cs.outlineVariant,
              rodStackItems: items,
            ),
          ],
        ),
      );
    }
    return SizedBox(
      height: 200,
      child: BarChart(
        BarChartData(
          barGroups: groups,
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          barTouchData: BarTouchData(enabled: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 32,
                getTitlesWidget: (v, meta) => Text(
                  '${v.toStringAsFixed(v % 1 == 0 ? 0 : 1)}h',
                  style: labelStyle,
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (v, meta) {
                  final i = v.toInt();
                  if (i < 0 || i >= days.length) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(_weekdayInitials[days[i].weekday - 1]),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
