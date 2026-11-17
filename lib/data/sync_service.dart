import 'local_store.dart';
import 'sync_repository.dart';

class SyncService {
  final UsageUploader repo;
  final LocalStore store;
  final String deviceId;
  final Future<void> Function()? refreshLocal;

  Future<void>? _inFlight;

  SyncService({
    required this.repo,
    required this.store,
    required this.deviceId,
    this.refreshLocal,
  });

  /// Runs one sync; a call made while another is running returns that Future.
  Future<void> syncNow() {
    return _inFlight ??= _run().whenComplete(() => _inFlight = null);
  }

  Future<void> _run() async {
    await refreshLocal?.call();
    for (final day in await store.unsyncedDays()) {
      // Clear the flag before reading so deltas landing mid-upload re-dirty it.
      await store.markSynced(day);
      final apps = await store.dayTotals(day);
      try {
        await repo.upsertDay(deviceId, day, apps);
      } catch (_) {
        await store.markDirty(day);
        return;
      }
    }
    await repo.touchDevice(deviceId);
  }
}
