import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/error_capture.dart';

void main() {
  late List<String> logs;
  late DebugPrintCallback oldPrint;
  late FlutterExceptionHandler? oldOnError;
  late bool Function(Object, StackTrace)? oldDispatch;

  setUp(() {
    logs = [];
    oldPrint = debugPrint;
    oldOnError = FlutterError.onError;
    oldDispatch = PlatformDispatcher.instance.onError;
    debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
  });

  tearDown(() {
    debugPrint = oldPrint;
    FlutterError.onError = oldOnError;
    PlatformDispatcher.instance.onError = oldDispatch;
  });

  test('PlatformDispatcher.onError logs error and stack and returns true', () {
    installErrorCapture('test');
    final handled = PlatformDispatcher.instance.onError!(
      StateError('boom'),
      StackTrace.current,
    );
    expect(handled, isTrue);
    expect(logs.any((l) => l.contains('boom') && l.contains('[test]')), isTrue);
    expect(logs.length, greaterThanOrEqualTo(2));
  });

  test('FlutterError.onError logs the exception', () {
    installErrorCapture('test');
    FlutterError.onError!(
      FlutterErrorDetails(exception: StateError('framework boom')),
    );
    expect(logs.any((l) => l.contains('framework boom')), isTrue);
  });

  test('guarded logs and swallows errors', () async {
    await guarded('thing', () async => throw StateError('x'));
    expect(logs.any((l) => l.contains('thing failed')), isTrue);
  });

  test('fireAndForget does not leak errors', () async {
    fireAndForget('thing', () async => throw StateError('x'));
    await Future<void>.delayed(Duration.zero);
    expect(logs.any((l) => l.contains('thing failed')), isTrue);
  });

  test('guarded runs the action on success without logging', () async {
    var ran = false;
    await guarded('ok', () async => ran = true);
    expect(ran, isTrue);
    expect(logs, isEmpty);
  });
}
