import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'data/local_store.dart';
import 'platform/windows/foreground_probe.dart';
import 'platform/windows/win_tracker.dart';
import 'ui/providers.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) {
    runApp(const MissingConfigApp());
    return;
  }

  // Store and tracker come up before Supabase so a Supabase failure can't
  // stop local tracking.
  final store = await LocalStore.open();
  WinTracker? tracker;
  if (Platform.isWindows) {
    // Tracking is independent of auth: signing out stops syncing only.
    tracker = WinTracker(probe: probeForeground, flush: store.addDeltas)
      ..start();
  }

  // anonKey is deprecated in favour of publishableKey, but we pass the legacy
  // anon key from SUPABASE_ANON_KEY, which is what the project provides.
  // ignore: deprecated_member_use
  await Supabase.initialize(url: _supabaseUrl, anonKey: _supabaseAnonKey);

  runApp(
    ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        winTrackerProvider.overrideWithValue(tracker),
      ],
      child: const MyUseApp(),
    ),
  );
}
