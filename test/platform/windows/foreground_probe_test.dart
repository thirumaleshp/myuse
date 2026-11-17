import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/platform/windows/foreground_probe.dart';

void main() {
  test(
    'probeForeground returns a sample without throwing',
    () {
      final sample = probeForeground();
      expect(sample.idleMs, greaterThanOrEqualTo(0));
    },
    skip: !Platform.isWindows,
  );
}
