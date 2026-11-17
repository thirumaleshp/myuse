import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/day.dart';
import '../data/device_identity.dart';
import '../data/local_store.dart';
import '../data/sync_repository.dart';
import '../data/sync_service.dart';
import '../platform/android/android_channel.dart';

/// The store is opened asynchronously in main(), so this provider is
/// overridden there via ProviderScope rather than being a FutureProvider.
final localStoreProvider = Provider<LocalStore>(
  (ref) => throw UnimplementedError('localStoreProvider must be overridden'),
);

final androidCollectorProvider = Provider<AndroidCollector>(
  (ref) => AndroidCollector(),
);

final syncRepositoryProvider = Provider<SyncRepository>(
  (ref) => SyncRepository(Supabase.instance.client),
);

/// autoDispose: only watched while signed in, so a sign-out (or a different
/// user) re-registers/re-reads the device id on the next sign-in.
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
