import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/ui/dashboard_data.dart';

void main() {
  test('malformed devices and rows are skipped, good ones survive', () {
    final json = jsonEncode({
      'devices': [
        {'id': 'a', 'name': 'Phone', 'platform': 'android'},
        {'id': 5, 'name': 'Bad', 'platform': 'android'},
        'junk',
      ],
      'rows': [
        {
          'device_id': 'a',
          'day': '2026-11-17',
          'app_id': 'x',
          'app_name': 'X',
          'seconds': 10,
        },
        {
          'device_id': 'a',
          'day': 'bad',
          'app_id': 'x',
          'app_name': 'X',
          'seconds': 10,
        },
        {'device_id': 'a'},
      ],
    });
    final (devices, rows) = decodeCache(json);
    expect(devices.map((d) => d.id), ['a']);
    expect(rows, hasLength(1));
    expect(rows.single.seconds, 10);
  });

  test('invalid cache returns empty lists', () {
    for (final bad in ['not json', '[]', '{"devices": 3}', '{}']) {
      final (d, r) = decodeCache(bad);
      expect(d, isEmpty, reason: bad);
      expect(r, isEmpty, reason: bad);
    }
  });
}
