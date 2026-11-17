import 'dart:async';

import '../../core/models.dart';
import 'accumulator.dart';
import 'foreground_probe.dart';

/// Samples the foreground app every 5 s and flushes deltas every 30 s.
class WinTracker {
  static const _tickEvery = Duration(seconds: 5);
  static const _flushEvery = Duration(seconds: 30);

  final ForegroundSample Function() probe;
  final Future<void> Function(List<DayAppDelta>) flush;
  final UsageAccumulator _acc = UsageAccumulator();

  Timer? _tickTimer;
  Timer? _flushTimer;
  Future<void> _flushing = Future.value();

  WinTracker({required this.probe, required this.flush});

  void start() {
    if (_tickTimer != null) return;
    _tick();
    _tickTimer = Timer.periodic(_tickEvery, (_) => _tick());
    _flushTimer = Timer.periodic(_flushEvery, (_) => _flushNow());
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
      _acc.tick(DateTime.now(), probe());
    } catch (_) {
      // A failed probe must not kill the timer; the gap is simply not counted.
    }
  }

  /// Serialized so overlapping flushes cannot reorder.
  Future<void> _flushNow() {
    return _flushing = _flushing.then((_) async {
      final deltas = _acc.drain();
      if (deltas.isEmpty) return;
      try {
        await flush(deltas);
      } catch (_) {
        // Flush failure loses this batch; tracking continues.
      }
    });
  }
}
