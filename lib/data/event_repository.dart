import '../models/event.dart';
import 'app_database.dart';

/// CRUD access to logged `Event`s. Kept as a thin, swappable layer on
/// purpose: when the backend from the product plan exists, this is the
/// class that gains a "sync to server" step, without the UI needing to
/// change at all.
class EventRepository {
  Future<void> add(Event event) async {
    final db = await AppDatabase.instance.database;
    await db.insert('events', event.toMap());
  }

  Future<void> delete(String id) async {
    final db = await AppDatabase.instance.database;
    await db.delete('events', where: 'id = ?', whereArgs: [id]);
  }

  /// Most recent events first.
  Future<List<Event>> getRecent({int limit = 100}) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'events',
      orderBy: 'loggedAt DESC',
      limit: limit,
    );
    return rows.map(Event.fromMap).toList();
  }

  /// Events logged on the same calendar day as [day] (defaults handled by
  /// caller passing DateTime.now()).
  Future<List<Event>> getForDay(DateTime day) async {
    final db = await AppDatabase.instance.database;
    final startOfDay = DateTime(day.year, day.month, day.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));
    final rows = await db.query(
      'events',
      where: 'loggedAt >= ? AND loggedAt < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      orderBy: 'loggedAt DESC',
    );
    return rows.map(Event.fromMap).toList();
  }
}
