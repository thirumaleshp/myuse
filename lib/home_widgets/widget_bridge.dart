import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

/// Thin seam over `home_widget` so publishing can be tested without the plugin.
abstract class WidgetBridge {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);

  /// Asks every MyUse widget to redraw. Never throws.
  Future<void> updateAll();
}

class HomeWidgetBridge implements WidgetBridge {
  static const receivers = [
    'com.myuse.myuse.widget.DevicesWidgetReceiver',
    'com.myuse.myuse.widget.DevicesPanelWidgetReceiver',
  ];

  @override
  Future<String?> read(String key) => HomeWidget.getWidgetData<String>(key);

  @override
  Future<void> write(String key, String value) async {
    await HomeWidget.saveWidgetData<String>(key, value);
  }

  @override
  Future<void> remove(String key) async {
    // home_widget removes the key when the value is null.
    await HomeWidget.saveWidgetData<String>(key, null);
  }

  @override
  Future<void> updateAll() async {
    for (final name in receivers) {
      try {
        await HomeWidget.updateWidget(qualifiedAndroidName: name);
      } catch (e) {
        debugPrint('Widget update failed for $name: $e');
      }
    }
  }
}
