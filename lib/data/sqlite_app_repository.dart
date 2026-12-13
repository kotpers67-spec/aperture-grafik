import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../domain/models.dart';
import 'app_repository.dart';

class SqliteAppRepository implements AppRepository {
  Future<Database>? _dbFuture;

  Future<void> _ensureQuarantineTable(Database db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS app_state_quarantine (id INTEGER PRIMARY KEY AUTOINCREMENT, payload TEXT NOT NULL, saved_at TEXT NOT NULL, error TEXT)',
    );
  }

  Future<Database> get _db {
    final existing = _dbFuture;
    if (existing != null) return existing;

    final opening = () async {
      final directory = await getDatabasesPath();
      return openDatabase(
        path.join(directory, 'aperture_grafik.db'),
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE app_state (id INTEGER PRIMARY KEY, payload TEXT NOT NULL)',
          );
          await _ensureQuarantineTable(db);
        },
        onOpen: (db) async {
          await _ensureQuarantineTable(db);
        },
      );
    }();
    _dbFuture = opening.catchError((Object error, StackTrace stackTrace) {
      _dbFuture = null;
      Error.throwWithStackTrace(error, stackTrace);
    });
    return _dbFuture!;
  }

  @override
  Future<AppState> load() async {
    final db = await _db;
    final rows = await db.query('app_state', where: 'id = ?', whereArgs: [1]);
    if (rows.isEmpty) return AppState.initial();
    final rawValue = rows.single['payload'];
    try {
      if (rawValue is! String) {
        throw FormatException(
          'Expected String payload, got ${rawValue.runtimeType}',
        );
      }
      return AppState.fromJson(jsonDecode(rawValue) as Map<String, dynamic>);
    } catch (error) {
      // Quarantine corrupted payload to prevent silent permanent destruction
      try {
        await db.insert('app_state_quarantine', {
          'payload': rawValue?.toString() ?? '',
          'saved_at': DateTime.now().toUtc().toIso8601String(),
          'error': error.toString(),
        });
      } catch (quarantineError) {
        debugPrint(
          'SqliteAppRepository: failed to quarantine corrupted state: $quarantineError',
        );
      }
      // Keep the original row in place and fail startup so it cannot be
      // overwritten by an initial state before the user recovers their data.
      throw FormatException('Saved app data is corrupted: $error');
    }
  }

  @override
  Future<void> save(AppState state) async {
    final db = await _db;
    final payload = jsonEncode(state.toJson());
    await db.transaction((txn) async {
      await txn.insert('app_state', {
        'id': 1,
        'payload': payload,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  @override
  Future<void> replace(AppState state) => save(state);
}
