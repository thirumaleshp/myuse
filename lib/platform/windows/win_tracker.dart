import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/models.dart';
import 'accumulator.dart';
import 'foreground_probe.dart';

/// Samples the foreground app every 5 s and flushes deltas every 30 s.
class WinTracker {
  static const _tickEvery = Duration(seconds: 5);
  static const _flushEvery = Duration(seconds: 30);

  final ForegroundSample Function() probe;
  final Future<void> Function(List<DayAppDelta>) flush;
  final DateTime Function() now;
  final UsageAccumulator _acc = UsageAccumulator();

  Timer? _tickTimer;
  Timer? _flushTimer;
  Future<void> _flushing = Future.value();
  List<DayAppDelta> _pending = [];

  /// [now] is injectable for tests.
  WinTracker({
    required this.probe,
    required this.flush,
    this.now = DateTime.now,
  });

  void start() {
    if (_tickTimer != null) return;
    _tick();
    _tickTimer = Timer.periodic(_tickEvery, (_) => _tick());
    _flushTimer = Timer.periodic(_flushEvery, (_) {
      _flushNow().catchError(
        (Object e) => debugPrint('WinTracker flush failed: $e'),
      );
    });
  }

  Future<void> stop() async {
    _tickTimer?.cancel();
    _flushTimer?.cancel();
    final wasRunning = _tickTimer != null;
    _tickTimer = null;
    _flushTimer = null;
    if (wasRunning) _tick();
    await _flushNow();
  }

  void _tick() {
    try {
      _acc.tick(now(), probe());
    } catch (e) {
      // A failed probe must not kill the timer; the gap is simply not counted.
      debugPrint('WinTracker probe failed: $e');
    }
  }

  /// Serialized so overlapping flushes cannot reorder.
  Future<void> _flushNow() {
    return _flushing = _flushing.then((_) async {
      final deltas = [..._pending, ..._acc.drain()];
      _pending = [];
      if (deltas.isEmpty) return;
      try {
        await flush(deltas);
      } catch (e) {
        // Keep the batch and retry it with the next flush.
        _pending = deltas;
        debugPrint('WinTracker flush failed, will retry: $e');
      }
    });
  }
}
