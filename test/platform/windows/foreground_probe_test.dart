import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/platform/windows/foreground_probe.dart';

void main() {
  test('probeForeground returns a sample without throwing', () {
    final sample = probeForeground();
    expect(sample.idleMs, greaterThanOrEqualTo(0));
    final id = sample.appId;
    if (id != null) {
      expect(id, id.toLowerCase());
      expect(id, endsWith('.exe'));
      expect(id.contains(r'\'), isFalse);
      expect(id.contains('/'), isFalse);
    }
    // A second probe of the same window takes the cached path.
    expect(probeForeground().appId, anyOf(isNull, id));
  }, skip: !Platform.isWindows);

  group('ExePathCache', () {
    test('resolves again only when the window or process changes', () {
      final cache = ExePathCache();
      var resolves = 0;
      String? resolve() => 'C:\\app${++resolves}.exe';

      expect(cache.lookup(1, 10, resolve), 'C:\\app1.exe');
      expect(cache.lookup(1, 10, resolve), 'C:\\app1.exe');
      expect(resolves, 1);
      expect(cache.lookup(2, 10, resolve), 'C:\\app2.exe');
      expect(cache.lookup(2, 11, resolve), 'C:\\app3.exe');
      expect(cache.lookup(2, 11, resolve), 'C:\\app3.exe');
      expect(resolves, 3);
    });

    test('a failed lookup is retried next time', () {
      final cache = ExePathCache();
      var resolves = 0;
      expect(
        cache.lookup(1, 10, () => resolves++ == 0 ? null : 'a.exe'),
        isNull,
      );
      expect(
        cache.lookup(1, 10, () => resolves++ == 0 ? null : 'a.exe'),
        'a.exe',
      );
      expect(resolves, 2);
    });
  });

  group('queryImagePath', () {
    test('a short path needs only the small buffer', () {
      final sizes = <int>[];
      final path = queryImagePath((capacity) {
        sizes.add(capacity);
        return (path: 'C:\\a.exe', error: 0);
      });
      expect(path, 'C:\\a.exe');
      expect(sizes, [1024]);
    });

    test('retries with the large buffer only on ERROR_INSUFFICIENT_BUFFER', () {
      final sizes = <int>[];
      final path = queryImagePath((capacity) {
        sizes.add(capacity);
        return capacity < 32768
            ? (path: null, error: 122)
            : (path: 'C:\\long.exe', error: 0);
      });
      expect(path, 'C:\\long.exe');
      expect(sizes, [1024, 32768]);
    });

    test('any other failure gives up without a retry', () {
      final sizes = <int>[];
      final path = queryImagePath((capacity) {
        sizes.add(capacity);
        return (path: null, error: 5); // ERROR_ACCESS_DENIED
      });
      expect(path, isNull);
      expect(sizes, [1024]);
    });
  });
}
