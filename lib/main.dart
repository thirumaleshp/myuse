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

// Held so the tracker isn't garbage collected; it runs for the process life.
WinTracker? _tracker;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) {
    runApp(const MissingConfigApp());
    return;
  }

  await Supabase.initialize(url: _supabaseUrl, anonKey: _supabaseAnonKey);

  final store = await LocalStore.open();
  if (Platform.isWindows) {
    // Tracking is independent of auth: signing out stops syncing only.
    _tracker = WinTracker(probe: probeForeground, flush: store.addDeltas)
      ..start();
  }

  runApp(
    ProviderScope(
      overrides: [localStoreProvider.overrideWithValue(store)],
      child: const MyUseApp(),
    ),
  );
}
