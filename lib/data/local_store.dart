import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

import '../core/day.dart';
import '../core/models.dart';

/// On-device per-day, per-app usage totals plus a per-day dirty flag that
/// tracks which days still need syncing.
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
        version: 1,
        singleInstance: false,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE usage(day TEXT, app_id TEXT, app_name TEXT, '
            'seconds INTEGER, PRIMARY KEY(day, app_id))',
          );
          await db.execute(
            'CREATE TABLE day_state(day TEXT PRIMARY KEY, dirty INTEGER)',
          );
        },
      ),
    );
    return LocalStore._(db);
  }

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

  /// Runs on Android (replaceDay, markDirty), where minSdk 24 ships SQLite
  /// 3.9-3.22, so no UPSERT. Replacing the row is equivalent: day_state has
  /// no other columns.
  @visibleForTesting
  static const markDirtySql =
      'INSERT OR REPLACE INTO day_state(day, dirty) VALUES(?, 1)';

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
        batch.rawInsert(markDirtySql, [k]);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> replaceDay(DateTime day, List<AppUsage> apps) async {
    final k = dayKey(day);
    await _db.transaction((txn) async {
      await txn.delete('usage', where: 'day = ?', whereArgs: [k]);
      for (final a in apps) {
        await txn.insert('usage', {
          'day': k,
          'app_id': a.appId,
          'app_name': a.appName,
          'seconds': a.seconds,
        });
      }
      await txn.rawInsert(markDirtySql, [k]);
    });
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

  /// Flags [day] as needing sync again.
  Future<void> markDirty(DateTime day) async {
    await _db.rawInsert(markDirtySql, [dayKey(day)]);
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
