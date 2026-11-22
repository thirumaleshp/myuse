import 'package:flutter/material.dart';

import '../core/error_capture.dart';
import '../platform/android/android_channel.dart';

/// Asks for Android usage access; calls [onGranted] once it is enabled.
class PermissionScreen extends StatefulWidget {
  final AndroidCollector collector;
  final VoidCallback onGranted;

  const PermissionScreen({
    super.key,
    required this.collector,
    required this.onGranted,
  });

  @override
  State<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends State<PermissionScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) fireAndForget('Check', _check);
  }

  Future<void> _check() async {
    try {
      if (await widget.collector.hasPermission() && mounted) {
        widget.onGranted();
      }
    } catch (e) {
      debugPrint('PermissionScreen: permission check failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'MyUse needs Usage access, a special Android permission you turn on in Settings.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'It only reads app names and how long each is used.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => fireAndForget(
                  'Opening usage access settings',
                  widget.collector.openPermissionSettings,
                ),
                child: const Text('Open usage access settings'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
