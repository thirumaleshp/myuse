// The legacy 0.5.x-style API is used deliberately: it is the stable,
// documented bridge for tray_manager 0.8 / window_manager 0.6.
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tray_manager/legacy.dart';
import 'package:window_manager/legacy.dart';

import '../core/error_capture.dart';
import '../platform/windows/win_tracker.dart';

const _autostartFlag = 'autostart_initialised';
const _syncTimeout = Duration(seconds: 10);

/// True when the app was launched by autostart and should stay in the tray.
bool startHidden(List<String> args) => args.contains('--minimized');

/// True exactly once per install: the first call sets the flag and returns
/// true, so a user who later disables autostart is never overridden.
Future<bool> shouldEnableAutostartOnFirstRun(SharedPreferences prefs) async {
  if (prefs.getBool(_autostartFlag) ?? false) return false;
  await prefs.setBool(_autostartFlag, true);
  return true;
}

/// Quit order: stop the tracker (final flush), then a best-effort sync capped
/// at 10 s, then teardown. Sync failures or timeouts never skip teardown.
Future<void> quitSequence({
  required Future<void> Function() stopTracker,
  required Future<void> Function() syncNow,
  required Future<void> Function() teardown,
}) async {
  try {
    await stopTracker();
  } catch (e) {
    debugPrint('Quit: tracker stop failed: $e');
  }
  try {
    await syncNow().timeout(_syncTimeout);
  } catch (e) {
    debugPrint('Quit: final sync failed: $e');
  }
  await teardown();
}

/// Lets an action run at most once per [interval].
class Throttle {
  final Duration interval;
  final DateTime Function() _now;
  DateTime? _last;

  /// [now] is injectable for tests.
  Throttle(this.interval, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// Whether the action may run now; if so, the interval restarts. [force]
  /// always runs. A clock set backwards never blocks it.
  bool tryAcquire({bool force = false}) {
    final t = _now();
    final last = _last;
    if (!force && last != null) {
      final since = t.difference(last);
      if (!since.isNegative && since < interval) return false;
    }
    _last = t;
    return true;
  }
}

/// Sets up the Windows tray icon, hide-on-close, start at login and the
/// 5-minute periodic sync. [syncNow] must not throw. [onShown] runs when the
/// window is opened from the tray (always) or gains focus (at most once a
/// minute, since focus changes often), to reload the dashboard.
Future<void> initWindowsShell({
  required WinTracker tracker,
  required Future<void> Function() syncNow,
  void Function()? onShown,
  List<String> args = const [],
}) async {
  await windowManager.ensureInitialized();

  launchAtStartup.setup(
    appName: 'MyUse',
    appPath: Platform.resolvedExecutable,
    args: ['--minimized'],
  );
  final prefs = await SharedPreferences.getInstance();
  if (await shouldEnableAutostartOnFirstRun(prefs)) {
    try {
      await launchAtStartup.enable();
    } catch (e) {
      debugPrint('Enabling start at login failed: $e');
    }
  }

  final shell = _WindowsShell(tracker, syncNow, onShown);
  await windowManager.setPreventClose(true);
  windowManager.addListener(shell);
  trayManager.addListener(shell);
  await trayManager.setIcon('assets/tray_icon.ico');
  await trayManager.setToolTip('MyUse');
  await trayManager.setContextMenu(
    Menu(
      items: [
        MenuItem(key: 'open', label: 'Open MyUse'),
        MenuItem(key: 'quit', label: 'Quit'),
      ],
    ),
  );

  shell.timer = Timer.periodic(
    const Duration(minutes: 5),
    (_) => fireAndForget('Periodic sync', syncNow),
  );

  await windowManager.waitUntilReadyToShow(null, () async {
    // The runner shows the window on the first frame unless --minimized is set;
    // this is a safety net for the visible case and skips the hidden start.
    if (!startHidden(args)) {
      await windowManager.show();
      await windowManager.focus();
    }
  });
}

class _WindowsShell with TrayListener, WindowListener {
  final WinTracker tracker;
  final Future<void> Function() syncNow;
  final void Function()? onShown;
  Timer? timer;
  bool _quitting = false;
  final _shownThrottle = Throttle(const Duration(seconds: 60));
  _WindowsShell(this.tracker, this.syncNow, this.onShown);

  void _shown({bool force = false}) {
    if (_shownThrottle.tryAcquire(force: force)) onShown?.call();
  }

  Future<void> _open() async {
    _shown(force: true);
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  void onWindowFocus() => _shown();

  @override
  void onWindowClose() =>
      fireAndForget('Hiding window', () => windowManager.hide());

  @override
  void onTrayIconMouseDown() => fireAndForget('Opening window', _open);

  @override
  void onTrayIconRightMouseDown() => fireAndForget(
    'Showing tray menu',
    () => trayManager.popUpContextMenu(),
  );

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'open') {
      fireAndForget('Opening window', _open);
    } else if (menuItem.key == 'quit') {
      if (_quitting) return;
      _quitting = true;
      timer?.cancel();
      fireAndForget(
        'Quit',
        () => quitSequence(
          stopTracker: tracker.stop,
          syncNow: syncNow,
          teardown: () async {
            await trayManager.destroy();
            await windowManager.setPreventClose(false);
            await windowManager.destroy();
          },
        ),
      );
    }
  }
}
