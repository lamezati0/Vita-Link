import 'package:uuid/uuid.dart';

/// The kind of thing being logged. Mirrors the `Event` entity in the
/// product plan: meals, insulin doses, exercise, and symptoms are the
/// context layer that raw glucose readings can't provide on their own.
enum EventType { meal, insulinDose, exercise, symptom, note }

/// Who created this log entry. A caregiver logging on the patient's
/// behalf is a first-class case, not an afterthought (see
/// `CaregiverAccess` in the product plan).
enum LoggedBy { patient, caregiver }

/// Where the data came from. For now everything is `manualEntry` since
/// there's no backend/Dexcom sync yet, but `aiFollowUp` is reserved for
/// Phase 4, when a caregiver's answer to the AI's clarifying question
/// ("what did he eat?") gets written back as a permanent Event.
enum EventSource { manualEntry, dexcomEvents, aiFollowUp }

class Event {
  final String id;
  final EventType type;
  final String? description;
  final double? carbsGrams;
  final double? insulinUnits;
  final int? exerciseMinutes;
  final DateTime loggedAt;
  final LoggedBy loggedBy;
  final EventSource source;

  Event({
    String? id,
    required this.type,
    this.description,
    this.carbsGrams,
    this.insulinUnits,
    this.exerciseMinutes,
    DateTime? loggedAt,
    this.loggedBy = LoggedBy.patient,
    this.source = EventSource.manualEntry,
  }) : id = id ?? const Uuid().v4(),
       loggedAt = loggedAt ?? DateTime.now();

  Event copyWith({
    EventType? type,
    String? description,
    double? carbsGrams,
    double? insulinUnits,
    int? exerciseMinutes,
    DateTime? loggedAt,
    LoggedBy? loggedBy,
  }) {
    return Event(
      id: id,
      type: type ?? this.type,
      description: description ?? this.description,
      carbsGrams: carbsGrams ?? this.carbsGrams,
      insulinUnits: insulinUnits ?? this.insulinUnits,
      exerciseMinutes: exerciseMinutes ?? this.exerciseMinutes,
      loggedAt: loggedAt ?? this.loggedAt,
      loggedBy: loggedBy ?? this.loggedBy,
      source: source,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'type': type.name,
      'description': description,
      'carbsGrams': carbsGrams,
      'insulinUnits': insulinUnits,
      'exerciseMinutes': exerciseMinutes,
      'loggedAt': loggedAt.toIso8601String(),
      'loggedBy': loggedBy.name,
      'source': source.name,
    };
  }

  factory Event.fromMap(Map<String, Object?> map) {
    return Event(
      id: map['id'] as String,
      type: EventType.values.byName(map['type'] as String),
      description: map['description'] as String?,
      carbsGrams: map['carbsGrams'] as double?,
      insulinUnits: map['insulinUnits'] as double?,
      exerciseMinutes: map['exerciseMinutes'] as int?,
      loggedAt: DateTime.parse(map['loggedAt'] as String),
      loggedBy: LoggedBy.values.byName(map['loggedBy'] as String),
      source: EventSource.values.byName(map['source'] as String),
    );
  }
}
