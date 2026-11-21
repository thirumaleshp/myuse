import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

import '../core/day.dart';
import '../core/models.dart';

/// On-device per-day, per-app usage totals plus per-day flags (dirty: still
/// needs syncing; complete: collected after the day ended), and the last
/// dashboard fetch per user (shown offline).
class LocalStore {
  final Database _db;
  LocalStore._(this._db);

  static Future<LocalStore> open({String? path}) async {
    final DatabaseFactory factory;
    if (Platform.isAndroid || Platform.isIOS) {
      factory = databaseFactory;
    } else {
      sqfliteFfiInit();
      factory = databaseFactoryFfi;
    }
    final dbPath = path ?? await _defaultPath(factory);
    final db = await factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 3,
        singleInstance: false,
        onCreate: (db, _) async {
          await db.execute(_createUsageSql);
          await db.execute(_createDayStateSql);
          await db.execute(_createDashCacheSql);
        },
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) await db.execute(_createDashCacheSql);
          if (oldVersion < 3) await db.execute(_addCompleteSql);
        },
      ),
    );
    return LocalStore._(db);
  }

  Future<void> close() => _db.close();

  // The schema and every statement below except addDeltas' run on Android,
  // where minSdk 24 ships SQLite 3.9-3.22: only SQL that SQLite 3.8
  // understands (no UPSERT).

  static const _createUsageSql =
      'CREATE TABLE usage(day TEXT, app_id TEXT, app_name TEXT, '
      'seconds INTEGER, PRIMARY KEY(day, app_id))';
  static const _createDayStateSql =
      'CREATE TABLE day_state(day TEXT PRIMARY KEY, dirty INTEGER, '
      'complete INTEGER DEFAULT 0)';

  /// Version 2: the last dashboard fetch per user, as JSON.
  static const _createDashCacheSql =
      'CREATE TABLE IF NOT EXISTS dash_cache(user_id TEXT PRIMARY KEY, json TEXT)';
  static const _writeDashCacheSql =
      'INSERT OR REPLACE INTO dash_cache(user_id, json) VALUES(?, ?)';

  /// Version 3: whether a day was last collected after it ended (see
  /// [replaceDay]). Days from before the upgrade read as not complete.
  static const _addCompleteSql =
      'ALTER TABLE day_state ADD COLUMN complete INTEGER DEFAULT 0';

  /// An absolute path that doesn't depend on the working directory. Android
  /// keeps sqflite's default (the app's databases dir). Elsewhere FFI's
  /// default is relative to the CWD, which is System32 under autostart, so
  /// the app support directory is used instead.
  static Future<String> _defaultPath(DatabaseFactory factory) async {
    if (Platform.isAndroid || Platform.isIOS) {
      return p.join(await factory.getDatabasesPath(), 'myuse.db');
    }
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return p.join(dir.path, 'myuse.db');
  }

  /// Gives a day its day_state row if missing, leaving an existing one (and
  /// its flags) alone. Paired with the updates below instead of an UPSERT.
  static const _ensureDayStateSql =
      'INSERT OR IGNORE INTO day_state(day, dirty) VALUES(?, 0)';

  /// Run after [_ensureDayStateSql]. An update, not INSERT OR REPLACE, so
  /// the complete flag is kept.
  static const _markDirtySql = 'UPDATE day_state SET dirty = 1 WHERE day = ?';

  /// Args: flag, day, flag. Matches no row when the flag is already set, so
  /// an unchanged day is not written.
  static const _setCompleteSql =
      'UPDATE day_state SET complete = ? WHERE day = ? AND complete IS NOT ?';

  /// The hand-written SQL that runs on Android, for the test that runs it:
  /// a new database's schema, the upgrades in order, and the writes.
  @visibleForTesting
  static const androidSql = (
    create: [_createUsageSql, _createDayStateSql, _createDashCacheSql],
    upgrade: [_createDashCacheSql, _addCompleteSql],
    write: [
      _writeDashCacheSql,
      _ensureDayStateSql,
      _markDirtySql,
      _setCompleteSql,
    ],
  );

  /// Adds every delta's seconds (duplicates included) atomically.
  ///
  /// Windows-only (the tracker's flush), so the UPSERT below is safe: FFI
  /// bundles a modern SQLite. Android's system SQLite may predate 3.24.
  Future<void> addDeltas(List<DayAppDelta> deltas) async {
    if (deltas.isEmpty) return;
    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (final d in deltas) {
        final k = dayKey(d.day);
        batch.rawInsert(
          'INSERT INTO usage(day, app_id, app_name, seconds) '
          'VALUES(?, ?, ?, ?) '
          'ON CONFLICT(day, app_id) DO UPDATE SET '
          'seconds = seconds + excluded.seconds, '
          'app_name = excluded.app_name',
          [k, d.appId, d.appName, d.seconds],
        );
        batch.rawInsert(_ensureDayStateSql, [k]);
        batch.rawUpdate(_markDirtySql, [k]);
      }
      await batch.commit(noResult: true);
    });
  }

  /// Makes [apps] the stored totals for [day] and flags it for sync. When
  /// they equal what is stored (same app ids, names and seconds, in any
  /// order) the totals are not rewritten and the dirty flag is left alone, so
  /// an unchanged day is not uploaded again. With [neverShrink], a total below
  /// the stored one is ignored too (Android trims old events, so an old day
  /// re-collected late can come back partial). Returns whether it changed.
  ///
  /// Either way the day is recorded as collected (a day with no usage has
  /// no rows to show it) and as [complete] or not: whether [apps] was
  /// collected after the day ended, so none of it can still be missing.
  Future<bool> replaceDay(
    DateTime day,
    List<AppUsage> apps, {
    bool neverShrink = false,
    bool complete = false,
  }) async {
    final k = dayKey(day);
    final flag = complete ? 1 : 0;
    return _db.transaction((txn) async {
      await txn.rawInsert(_ensureDayStateSql, [k]);
      await txn.rawUpdate(_setCompleteSql, [flag, k, flag]);
      final existing = await txn.query(
        'usage',
        columns: ['app_id', 'app_name', 'seconds'],
        where: 'day = ?',
        whereArgs: [k],
      );
      if (_sameApps(existing, apps)) return false;
      if (neverShrink) {
        final stored = existing.fold<int>(
          0,
          (s, r) => s + (r['seconds'] as int),
        );
        final fresh = apps.fold<int>(0, (s, a) => s + a.seconds);
        if (fresh < stored) return false;
      }
      await txn.delete('usage', where: 'day = ?', whereArgs: [k]);
      for (final a in apps) {
        await txn.insert('usage', {
          'day': k,
          'app_id': a.appId,
          'app_name': a.appName,
          'seconds': a.seconds,
        });
      }
      await txn.rawUpdate(_markDirtySql, [k]);
      return true;
    });
  }

  static bool _sameApps(List<Map<String, Object?>> rows, List<AppUsage> apps) {
    if (rows.length != apps.length) return false;
    final stored = {
      for (final r in rows) r['app_id']: (r['app_name'], r['seconds']),
    };
    if (stored.length != apps.length ||
        apps.map((a) => a.appId).toSet().length != apps.length) {
      return false;
    }
    for (final a in apps) {
      if (stored[a.appId] != (a.appName, a.seconds)) return false;
    }
    return true;
  }

  Future<List<AppUsage>> dayTotals(DateTime day) async {
    final rows = await _db.query(
      'usage',
      where: 'day = ?',
      whereArgs: [dayKey(day)],
      orderBy: 'seconds DESC',
    );
    return [
      for (final r in rows)
        AppUsage(
          appId: r['app_id'] as String,
          appName: r['app_name'] as String,
          seconds: r['seconds'] as int,
        ),
    ];
  }

  Future<List<DateTime>> unsyncedDays() async {
    final rows = await _db.query(
      'day_state',
      columns: ['day'],
      where: 'dirty = 1',
      orderBy: 'day ASC',
    );
    return [for (final r in rows) parseDayKey(r['day'] as String)];
  }

  /// Every day with a record (synced or not), i.e. collected at least once.
  Future<Set<DateTime>> collectedDays() async {
    final rows = await _db.query('day_state', columns: ['day']);
    return {for (final r in rows) parseDayKey(r['day'] as String)};
  }

  /// Every day last collected after it ended (see [replaceDay]).
  Future<Set<DateTime>> completeDays() async {
    final rows = await _db.query(
      'day_state',
      columns: ['day'],
      where: 'complete = 1',
    );
    return {for (final r in rows) parseDayKey(r['day'] as String)};
  }

  /// Flags [day] as needing sync again.
  Future<void> markDirty(DateTime day) async {
    final k = dayKey(day);
    await _db.transaction((txn) async {
      await txn.rawInsert(_ensureDayStateSql, [k]);
      await txn.rawUpdate(_markDirtySql, [k]);
    });
  }

  /// The dashboard JSON last cached for [userId], or null.
  Future<String?> readDashCache(String userId) async {
    final rows = await _db.query(
      'dash_cache',
      columns: ['json'],
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    return rows.isEmpty ? null : rows.first['json'] as String?;
  }

  /// Caches [json] for [userId]. Skips the write when it is unchanged and
  /// returns whether it wrote.
  Future<bool> writeDashCache(String userId, String json) async {
    return _db.transaction((txn) async {
      final rows = await txn.query(
        'dash_cache',
        columns: ['json'],
        where: 'user_id = ?',
        whereArgs: [userId],
      );
      if (rows.isNotEmpty && rows.first['json'] == json) return false;
      await txn.rawInsert(_writeDashCacheSql, [userId, json]);
      return true;
    });
  }

  /// Deletes every day's totals and dirty flag, e.g. when another account
  /// signs in on this device, so the previous account's data never uploads
  /// under the new one.
  Future<void> clearAll() async {
    await _db.transaction((txn) async {
      await txn.delete('usage');
      await txn.delete('day_state');
    });
  }

  Future<void> markSynced(DateTime day) async {
    await _db.update(
      'day_state',
      {'dirty': 0},
      where: 'day = ?',
      whereArgs: [dayKey(day)],
    );
  }
}
