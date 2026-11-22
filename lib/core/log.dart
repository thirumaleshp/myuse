import 'package:flutter/foundation.dart';

const _stackFrames = 5;

/// Logs [error] after [what], with the first few frames of [stack].
void logError(String what, Object error, [StackTrace? stack]) {
  final frames = stack
      ?.toString()
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .take(_stackFrames)
      .join('\n');
  debugPrint(
    frames == null || frames.isEmpty
        ? '$what: $error'
        : '$what: $error\n$frames',
  );
}
