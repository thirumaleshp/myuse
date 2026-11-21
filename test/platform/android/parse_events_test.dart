import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/platform/android/android_channel.dart';

void main() {
  test('malformed event maps are skipped, good ones survive', () {
    final events = parseUsageEvents([
      {'pkg': 'a', 'type': 1, 'ts': 100},
      {'pkg': null, 'type': 1, 'ts': 100},
      {'pkg': 'b', 'type': 'x', 'ts': 100},
      {'pkg': 'c', 'type': 1},
      'junk',
      {'pkg': 'd', 'type': 2.0, 'ts': 200},
    ]);
    expect(events.map((e) => e.packageName), ['a', 'd']);
    expect(events.last.timestampMs, 200);
  });
}
