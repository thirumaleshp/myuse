import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/core/models.dart';
import 'package:myuse/data/sync_repository.dart';

void main() {
  test('payload has one row per app with dayKey and ids', () {
    final rows = SyncRepository.buildUpsertPayload(
      deviceId: 'dev',
      userId: 'usr',
      day: DateTime(2026, 11, 17),
      apps: const [
        AppUsage(appId: 'a', appName: 'A', seconds: 5),
        AppUsage(appId: 'b', appName: 'B', seconds: 7),
      ],
    );
    expect(rows, hasLength(2));
    for (final r in rows) {
      expect(r.keys.toSet(), {
        'device_id',
        'user_id',
        'day',
        'app_id',
        'app_name',
        'seconds',
      });
      expect(r['day'], '2026-11-17');
      expect(r['device_id'], 'dev');
      expect(r['user_id'], 'usr');
    }
    expect(rows[1]['seconds'], 7);
  });
}
