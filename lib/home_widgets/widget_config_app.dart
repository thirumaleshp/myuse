import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/theme.dart';
import 'widget_bridge.dart';
import 'widget_config_screen.dart';

/// The whole app when WidgetConfigActivity starts Flutter on the
/// `/widget-config` route. It has no tracker, Supabase or shell.
class WidgetConfigApp extends StatelessWidget {
  final int id;
  final String size;
  final WidgetBridge bridge;

  /// `myuse/widget_config`: `finish({saved})` sets the activity result and
  /// closes the activity.
  final MethodChannel channel;

  const WidgetConfigApp({
    super.key,
    required this.id,
    required this.size,
    required this.bridge,
    required this.channel,
  });

  /// Parses `/widget-config?id=<id>&size=<small|wide>`. Returns null when the
  /// id is missing or not a number.
  static ({int id, String size})? parseRoute(String route) {
    final uri = Uri.tryParse(route);
    final id = int.tryParse(uri?.queryParameters['id'] ?? '');
    if (id == null) return null;
    final size = uri!.queryParameters['size'] == 'wide' ? 'wide' : 'small';
    return (id: id, size: size);
  }

  Future<void> _finish(bool saved) async {
    try {
      await channel.invokeMethod<void>('finish', {'saved': saved});
    } catch (e) {
      debugPrint('Finishing widget config failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    Route<void> screen() => MaterialPageRoute(
      builder: (_) => WidgetConfigScreen(
        id: id,
        size: size,
        bridge: bridge,
        onDone: _finish,
      ),
    );
    // The platform's initial route is `/widget-config?...`; a single route
    // stops the Navigator from splitting it into a stack of pages.
    return MaterialApp(
      title: 'MyUse widget',
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: ThemeMode.system,
      onGenerateInitialRoutes: (_) => [screen()],
      onGenerateRoute: (_) => screen(),
    );
  }
}
