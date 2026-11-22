import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

/// The signed-in user's id, read when called (a cached value would outlive a
/// sign-out). Overridden in tests.
final currentUserIdProvider = Provider<String? Function()>(
  (ref) =>
      () => Supabase.instance.client.auth.currentUser?.id,
);

/// A provider `retry` that never retries. Riverpod 3 retries a failed
/// provider up to 10 times by default, and its `.future` stays pending until
/// they are all spent (about 38 s). Device setup must not be retried behind
/// the user's back (a failure is kept until [syncWithRecovery] re-resolves it
/// on the next sync), and the dashboard's offline fallback must not wait.
Duration? noRetry(int _, Object _) => null;

/// autoDispose: the signed-in gate listens for its whole lifetime, so this
/// lives exactly as long as the gate; after a sign-out it is disposed and the
/// next sign-in re-resolves the device id.
final deviceIdProvider = FutureProvider.autoDispose<String>((ref) {
  return DeviceIdentity.ensure(
    ref.watch(syncRepositoryProvider),
    platform: Platform.isAndroid ? 'android' : 'windows',
    defaultName: Platform.isAndroid ? 'My Phone' : 'My PC',
    store: ref.watch(localStoreProvider),
  );
}, retry: noRetry);

final syncServiceProvider = FutureProvider.autoDispose<SyncService>((
  ref,
) async {
  final deviceId = await ref.watch(deviceIdProvider.future);
  final store = ref.watch(localStoreProvider);
  Future<void> Function()? refreshLocal;
  if (Platform.isAndroid) {
    final collector = ref.watch(androidCollectorProvider);
    refreshLocal = androidRefreshLocal(store, collector, days: 7);
  }
  return SyncService(
    repo: ref.watch(syncRepositoryProvider),
    store: store,
    deviceId: deviceId,
    refreshLocal: refreshLocal,
    replaceDays: Platform.isAndroid,
  );
}, retry: noRetry);

/// `ref.read` of a WidgetRef or `read` of a ProviderContainer.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// Runs one sync through [syncServiceProvider] and rethrows its error.
///
/// A device id or sync service still holding an earlier failure (device setup
/// failed, say while offline) is invalidated first, so this sync resolves it
/// again now instead of failing on the cached error. When the sync fails
/// because the stored device turned out to be stale, the device id is
/// invalidated, and with it the sync service, so the next sync registers a
/// new device instead of reusing the forgotten id.
///
/// Call it as `syncWithRecovery(ref.read, ref.invalidate)`.
Future<void> syncWithRecovery(
  ProviderReader read,
  void Function(ProviderOrFamily provider) invalidate,
) async {
  bool failed(AsyncValue<Object?> v) => v.hasError && !v.isLoading;
  if (failed(read(deviceIdProvider))) {
    debugPrint('Re-resolving the device id after an earlier failure');
    invalidate(deviceIdProvider);
  } else if (failed(read(syncServiceProvider))) {
    debugPrint('Rebuilding the sync service after an earlier failure');
    invalidate(syncServiceProvider);
  }
  try {
    final service = await read(syncServiceProvider.future);
    await service.syncNow();
  } on StaleDeviceException catch (e) {
    debugPrint('Re-resolving the device id after: $e');
    invalidate(deviceIdProvider);
    rethrow;
  }
}
