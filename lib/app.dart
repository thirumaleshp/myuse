import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'data/session_refresh.dart';
import 'home_widgets/widget_bridge.dart';
import 'home_widgets/widget_publisher.dart';
import 'ui/dashboard_data.dart';
import 'ui/dashboard_screen.dart';
import 'ui/permission_screen.dart';
import 'ui/providers.dart';
import 'ui/sign_in_screen.dart';
import 'ui/theme.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');

class MissingConfigApp extends StatelessWidget {
  final String message;
  const MissingConfigApp({
    super.key,
    this.message = 'Missing Supabase config — run with --dart-define',
  });

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: lightTheme,
    darkTheme: darkTheme,
    themeMode: ThemeMode.system,
    home: Scaffold(body: Center(child: Text(message))),
  );
}

class MyUseApp extends StatefulWidget {
  const MyUseApp({super.key});

  @override
  State<MyUseApp> createState() => _MyUseAppState();
}

class _MyUseAppState extends State<MyUseApp> {
  StreamSubscription<AuthState>? _signOutSub;

  @override
  void initState() {
    super.initState();
    // Subscribed once, so a rebuild never republishes. The widgets must stop
    // showing the previous user's numbers as soon as the session ends.
    if (Platform.isAndroid) {
      _signOutSub = Supabase.instance.client.auth.onAuthStateChange.listen((s) {
        if (s.event == AuthChangeEvent.signedOut) {
          publishSignedOut(HomeWidgetBridge());
        }
      });
    }
  }

  @override
  void dispose() {
    _signOutSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = Supabase.instance.client.auth;
    return MaterialApp(
      title: 'MyUse',
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: ThemeMode.system,
      home: StreamBuilder<AuthState>(
        stream: auth.onAuthStateChange,
        builder: (context, _) {
          if (auth.currentSession == null) {
            // Maps AuthException to its message; SignInScreen shows
            // whatever text is thrown.
            Future<void> guard(Future<void> Function() f) async {
              try {
                await f();
              } on AuthException catch (e) {
                throw e.message;
              }
            }

            return SignInScreen(
              onSignIn: (e, p) =>
                  guard(() => auth.signInWithPassword(email: e, password: p)),
              onSignUp: (e, p) => guard(() async {
                final res = await auth.signUp(email: e, password: p);
                if (res.session == null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Check your email to confirm your account, then sign in.',
                      ),
                    ),
                  );
                }
              }),
            );
          }
          return const _SignedInGate();
        },
      ),
    );
  }
}

/// Shown only while signed in: registers the device, syncs, and (on Android)
/// gates the dashboard behind usage-access permission.
class _SignedInGate extends ConsumerStatefulWidget {
  const _SignedInGate();

  @override
  ConsumerState<_SignedInGate> createState() => _SignedInGateState();
}

class _SignedInGateState extends ConsumerState<_SignedInGate>
    with WidgetsBindingObserver {
  bool? _hasPermission; // null while checking; always true off Android.

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Auto refresh is ours to run (session_refresh.dart). main() starts it,
    // but on Android a pause while signed out may have stopped it.
    _auth.startAutoRefresh();
    _checkPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  GoTrueClient get _auth => Supabase.instance.client.auth;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid) return;
    if (state == AppLifecycleState.resumed) {
      _onResume();
    } else if (state == AppLifecycleState.paused) {
      _auth.stopAutoRefresh();
    }
  }

  /// The worker may have rotated the refresh token, so adopt the persisted
  /// session before refreshing can start, and only then sync.
  Future<void> _onResume() => resumeInOrder(
    adopt: () => adoptPersistedSession(_supabaseUrl),
    startAutoRefresh: _auth.startAutoRefresh,
    sync: () async {
      if (!mounted) return;
      // Show other devices' latest data even if this device's sync fails.
      ref.invalidate(dashboardDataProvider);
      await _sync();
    },
  );

  Future<void> _checkPermission() async {
    var granted = true;
    if (Platform.isAndroid) {
      try {
        granted = await ref.read(androidCollectorProvider).hasPermission();
      } catch (e) {
        debugPrint('Permission check failed: $e');
        granted = false;
      }
    }
    if (!mounted) return;
    setState(() => _hasPermission = granted);
    if (granted) _sync();
  }

  /// Never throws: every failure is logged, so callers can fire-and-forget.
  Future<void> _sync() async {
    try {
      final service = await ref.read(syncServiceProvider.future);
      await service.syncNow();
      if (mounted) ref.invalidate(dashboardDataProvider);
    } catch (e) {
      debugPrint('Sync failed: $e');
    }
    // Also after a failed sync: publish falls back to local totals offline.
    await _publishWidgets();
  }

  /// Never throws; Android only.
  Future<void> _publishWidgets() async {
    if (!Platform.isAndroid) return;
    try {
      String? deviceId;
      try {
        deviceId = await ref.read(deviceIdProvider.future);
      } catch (_) {
        deviceId = null;
      }
      if (!mounted) return;
      await publishSnapshot(
        bridge: HomeWidgetBridge(),
        source: ref.read(dashboardSourceProvider),
        store: ref.read(localStoreProvider),
        deviceId: deviceId,
      );
    } catch (e) {
      debugPrint('Widget publish failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    // Held for the gate's lifetime so the autoDispose provider is neither
    // disposed mid-load nor rebuilt on each resume.
    ref.listen(syncServiceProvider, (_, next) {
      if (next.hasError) debugPrint('Device setup failed: ${next.error}');
    });
    final granted = _hasPermission;
    if (granted == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!granted) {
      return PermissionScreen(
        collector: ref.read(androidCollectorProvider),
        onGranted: () {
          setState(() => _hasPermission = true);
          _sync();
        },
      );
    }
    return const DashboardScreen();
  }
}
