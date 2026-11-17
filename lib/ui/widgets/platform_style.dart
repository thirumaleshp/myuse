import 'package:flutter/material.dart';

/// Fixed per-platform colour: primary for windows, tertiary for android,
/// outline for anything else.
Color platformColor(ColorScheme cs, String platform) => switch (platform) {
  'windows' => cs.primary,
  'android' => cs.tertiary,
  _ => cs.outline,
};

IconData platformIcon(String platform) => switch (platform) {
  'windows' => Icons.computer,
  'android' => Icons.phone_android,
  _ => Icons.devices_other,
};
