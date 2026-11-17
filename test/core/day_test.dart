import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/day.dart';

void main() {
  test('dayOf strips time', () {
    expect(dayOf(DateTime(2026, 11, 17, 23, 59, 59)), DateTime(2026, 11, 17));
  });
  test('dayKey pads', () {
    expect(dayKey(DateTime(2026, 1, 5)), '2026-01-05');
  });
  test('parseDayKey round-trips', () {
    expect(parseDayKey('2026-01-05'), DateTime(2026, 1, 5));
  });
}
