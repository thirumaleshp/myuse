import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/day.dart';
import '../data/device_identity.dart';
import '../data/local_store.dart';
import '../data/sync_repository.dart';
import '../data/sync_service.dart';
import '../platform/android/android_channel.dart';
import '../platform/windows/win_tracker.dart';

/// The store is opened asynchronously in main(), so this provider is
/// overridden there via ProviderScope rather than being a FutureProvider.
final localStoreProvider = Provider<LocalStore>(
  (ref) => throw UnimplementedError('localStoreProvider must be overridden'),
);

/// The Windows tracker (null elsewhere); overridden from main() so Task 9 can
/// stop it on quit.
final winTrackerProvider = Provider<WinTracker?>((ref) => null);

final androidCollectorProvider = Provider<AndroidCollector>(
  (ref) => AndroidCollector(),
);

final syncRepositoryProvider = Provider<SyncRepository>(
  (ref) => SyncRepository(Supabase.instance.client),
);

/// autoDispose: the signed-in gate listens for its whole lifetime, so this
/// lives exactly as long as the gate; after a sign-out it is disposed and the
/// next sign-in re-resolves the device id.
final deviceIdProvider = FutureProvider.autoDispose<String>((ref) {
  return DeviceIdentity.ensure(
    ref.watch(syncRepositoryProvider),
    platform: Platform.isAndroid ? 'android' : 'windows',
    defaultName: Platform.isAndroid ? 'My Phone' : 'My PC',
  );
});

final syncServiceProvider = FutureProvider.autoDispose<SyncService>((
  ref,
) async {
  final deviceId = await ref.watch(deviceIdProvider.future);
  final store = ref.watch(localStoreProvider);
  Future<void> Function()? refreshLocal;
  if (Platform.isAndroid) {
    final collector = ref.watch(androidCollectorProvider);
    refreshLocal = () async {
      if (!await collector.hasPermission()) return;
      final today = dayOf(DateTime.now());
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      for (final day in [today, yesterday]) {
        await store.replaceDay(day, await collector.collectDay(day));
      }
    };
  }
  return SyncService(
    repo: ref.watch(syncRepositoryProvider),
    store: store,
    deviceId: deviceId,
    refreshLocal: refreshLocal,
  );
});
