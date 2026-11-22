import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';

void main() {
  group('DeviceInfo.tryFromJson', () {
    test('parses a good row and tolerates null last_seen_at', () {
      final d = DeviceInfo.tryFromJson({
        'id': 'a',
        'name': 'Phone',
        'platform': 'android',
        'last_seen_at': null,
      });
      expect(d!.id, 'a');
      expect(d.lastSeenAt, isNull);
    });

    test('returns null for malformed rows', () {
      expect(DeviceInfo.tryFromJson(null), isNull);
      expect(DeviceInfo.tryFromJson('x'), isNull);
      expect(
        DeviceInfo.tryFromJson({'id': 1, 'name': 'n', 'platform': 'p'}),
        isNull,
      );
      expect(DeviceInfo.tryFromJson({'id': 'a', 'platform': 'p'}), isNull);
      expect(
        DeviceInfo.tryFromJson({
          'id': 'a',
          'name': 'n',
          'platform': 'p',
          'last_seen_at': 'garbage',
        }),
        isNull,
      );
    });
  });

  group('UsageRow.tryFromJson', () {
    final good = {
      'device_id': 'd',
      'day': '2026-11-17',
      'app_id': 'a',
      'app_name': 'A',
      'seconds': 5,
    };

    test('parses good row, accepting num seconds', () {
      expect(UsageRow.tryFromJson(good)!.seconds, 5);
      expect(UsageRow.tryFromJson({...good, 'seconds': 5.0})!.seconds, 5);
    });

    test('returns null for malformed rows', () {
      expect(UsageRow.tryFromJson({...good, 'seconds': 'x'}), isNull);
      expect(UsageRow.tryFromJson({...good, 'day': 'nope'}), isNull);
      expect(UsageRow.tryFromJson({...good, 'app_id': null}), isNull);
      expect(UsageRow.tryFromJson(<String, dynamic>{}), isNull);
      expect(UsageRow.tryFromJson(3), isNull);
    });
  });
}
