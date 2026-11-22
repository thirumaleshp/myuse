import 'package:flutter/foundation.dart';

import 'local_store.dart';
import 'sync_repository.dart';

class SyncService {
  final UsageUploader repo;
  final LocalStore store;
  final String deviceId;
  final Future<void> Function()? refreshLocal;

  /// True on Android, where each local day is a whole re-collection, so the
  /// server day is replaced (apps no longer present are deleted). Windows
  /// accumulates and leaves this false.
  final bool replaceDays;

  Future<void>? _inFlight;

  SyncService({
    required this.repo,
    required this.store,
    required this.deviceId,
    this.refreshLocal,
    this.replaceDays = false,
  });

  /// Runs one sync; a call made while another is running returns that Future.
  /// Throws the original error if an upload fails (the day stays dirty).
  Future<void> syncNow() {
    return _inFlight ??= _run().whenComplete(() => _inFlight = null);
  }

  Future<void> _run() async {
    // A failed refresh (e.g. no usage channel on a background engine) must not
    // block uploading what is already stored; only upload failures throw.
    try {
      await refreshLocal?.call();
    } catch (e) {
      debugPrint('SyncService: refreshLocal failed: $e');
    }
    for (final day in await store.unsyncedDays()) {
      // Clear the flag before reading so deltas landing mid-upload re-dirty it.
      await store.markSynced(day);
      try {
        final apps = await store.dayTotals(day);
        await repo.upsertDay(deviceId, day, apps, replace: replaceDays);
      } catch (_) {
        try {
          await store.markDirty(day);
        } catch (e) {
          debugPrint('SyncService: markDirty failed: $e');
        }
        rethrow;
      }
    }
    await repo.touchDevice(deviceId);
  }
}
