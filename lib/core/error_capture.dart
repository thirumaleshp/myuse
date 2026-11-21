import 'package:flutter/foundation.dart';

/// Logs framework and uncaught async errors instead of letting them crash the
/// app. [where] names the entry point (app, widget-config, worker).
void installErrorCapture(String where) {
  FlutterError.onError = (details) {
    debugPrint('[$where] Flutter error: ${details.exceptionAsString()}');
    final stack = details.stack;
    if (stack != null) debugPrint('$stack');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[$where] Uncaught error: $error');
    debugPrint('$stack');
    return true;
  };
}

/// Runs [f] as fire-and-forget: any error is logged, never rethrown, so it
/// cannot become an unhandled async error. [what] names the operation.
void fireAndForget(String what, Future<void> Function() f) {
  guarded(what, f);
}

/// Awaitable form of [fireAndForget]: never throws.
Future<void> guarded(String what, Future<void> Function() f) async {
  try {
    await f();
  } catch (e, s) {
    debugPrint('$what failed: $e');
    debugPrint('$s');
  }
}
