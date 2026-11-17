import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/platform/android/android_channel.dart';
import 'package:myuse/ui/permission_screen.dart';

class FakeCollector extends AndroidCollector {
  bool granted = false;
  int opened = 0;

  @override
  Future<bool> hasPermission() async => granted;

  @override
  Future<void> openPermissionSettings() async => opened++;
}

void main() {
  testWidgets('button opens settings; resume with permission calls onGranted', (
    t,
  ) async {
    final c = FakeCollector();
    var granted = 0;
    await t.pumpWidget(
      MaterialApp(
        home: PermissionScreen(collector: c, onGranted: () => granted++),
      ),
    );
    expect(
      find.text(
        'MyUse needs Usage access, a special Android permission you turn on in Settings.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('It only reads app names and how long each is used.'),
      findsOneWidget,
    );

    await t.tap(find.text('Open usage access settings'));
    expect(c.opened, 1);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(granted, 0);

    c.granted = true;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(granted, 1);
  });
}
