import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/log.dart';
import 'dashboard_data.dart';
import 'providers.dart';

/// Signs out after a best-effort final [sync] capped at [timeout], so this
/// device's latest local data reaches the account being left rather than the
/// next one to sign in. A failed or slow sync never blocks signing out.
Future<void> signOutAfterSync({
  required Future<void> Function() sync,
  required Future<void> Function() signOut,
  Duration timeout = const Duration(seconds: 5),
}) async {
  try {
    await sync().timeout(timeout);
  } catch (e, st) {
    logError('Final sync before sign-out failed', e, st);
  }
  await signOut();
}

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _name = TextEditingController();
  bool? _startAtLogin; // null until loaded.
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) _loadStartup();
    _loadName();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadStartup() async {
    try {
      final on = await launchAtStartup.isEnabled();
      if (mounted) setState(() => _startAtLogin = on);
    } catch (e) {
      debugPrint('Reading launch-at-startup failed: $e');
    }
  }

  Future<void> _loadName() async {
    try {
      final id = await ref.read(deviceIdProvider.future);
      final devices = await ref.read(syncRepositoryProvider).fetchDevices();
      final mine = devices.where((d) => d.id == id).firstOrNull;
      if (mine != null && mounted && _name.text.isEmpty) {
        _name.text = mine.name;
      }
    } catch (e) {
      debugPrint('Loading device name failed: $e');
    }
  }

  Future<void> _rename() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = await ref.read(deviceIdProvider.future);
      await ref.read(syncRepositoryProvider).renameDevice(id, name);
      if (mounted) ref.invalidate(weekDataProvider);
      messenger.showSnackBar(const SnackBar(content: Text('Device renamed')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Rename failed: $e')));
    }
  }

  Future<void> _toggleStartup(bool on) async {
    setState(() => _startAtLogin = on);
    try {
      if (on) {
        await launchAtStartup.enable();
      } else {
        await launchAtStartup.disable();
      }
    } catch (e) {
      debugPrint('Updating launch-at-startup failed: $e');
      if (mounted) setState(() => _startAtLogin = !on);
    }
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await signOutAfterSync(
        sync: () async {
          final service = await ref.read(syncServiceProvider.future);
          await service.syncNow();
        },
        signOut: Supabase.instance.client.auth.signOut,
      );
    } catch (e, st) {
      logError('Sign out failed', e, st);
      if (mounted) setState(() => _signingOut = false);
      messenger.showSnackBar(const SnackBar(content: Text('Sign out failed')));
      return;
    }
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            decoration: InputDecoration(
              labelText: 'Device name',
              suffixIcon: IconButton(
                icon: const Icon(Icons.check),
                tooltip: 'Save name',
                onPressed: _rename,
              ),
            ),
            onSubmitted: (_) => _rename(),
          ),
          if (Platform.isWindows)
            SwitchListTile(
              title: const Text('Start at login'),
              value: _startAtLogin ?? false,
              onChanged: _startAtLogin == null ? null : _toggleStartup,
            ),
          const SizedBox(height: 24),
          FilledButton.tonalIcon(
            onPressed: _signingOut ? null : _signOut,
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
          ),
        ],
      ),
    );
  }
}
