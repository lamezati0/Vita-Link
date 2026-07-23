import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Thin wrapper around the local SQLite database.
///
/// Everything about the emergency/alerting design in the product plan
/// depends on the phone being able to act even if the backend is briefly
/// unreachable — so Event logging (and later, Readings/Alerts) must work
/// fully offline first, and sync to a backend second. This class is the
/// on-device source of truth for now.
class AppDatabase {
  static final AppDatabase instance = AppDatabase._internal();
  AppDatabase._internal();

  Database? _db;

  Future<Database> get database async {
    return _db ??= await _open();
  }

  Future<Database> _open() async {
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'vitalink.db');

    return openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE events (
            id TEXT PRIMARY KEY,
            type TEXT NOT NULL,
            description TEXT,
            carbsGrams REAL,
            insulinUnits REAL,
            exerciseMinutes INTEGER,
            loggedAt TEXT NOT NULL,
            loggedBy TEXT NOT NULL,
            source TEXT NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_events_loggedAt ON events (loggedAt)',
        );
      },
    );
  }
}
