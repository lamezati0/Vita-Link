import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/event_repository.dart';
import '../../models/event.dart';
import '../../theme/app_theme.dart';
import '../quick_log/quick_log_sheet.dart';

/// Phase 1 home screen: today's logged Events + the fastest possible
/// quick-add entry points (see PRODUCT_PLAN.md §8 quick-log interaction
/// design). This is the in-app equivalent of the phone-widget tier —
/// an actual home-screen widget/watch complication is a follow-up task
/// once this core flow is validated.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _repository = EventRepository();
  List<Event> _todayEvents = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final events = await _repository.getForDay(DateTime.now());
    if (!mounted) return;
    setState(() {
      _todayEvents = events;
      _loading = false;
    });
  }

  Future<void> _openQuickLog(EventType type) async {
    final event = await showQuickLogSheet(context, initialType: type);
    if (event == null) return;
    await _repository.add(event);
    await _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Logged ${_typeLabel(event.type)}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('VitaLink')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text(
                DateFormat('EEEE, MMM d').format(DateTime.now()),
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(color: Colors.black54),
              ),
              const SizedBox(height: 16),
              _quickAddRow(),
              const SizedBox(height: 24),
              Text(
                "Today's log",
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_todayEvents.isEmpty)
                _emptyState()
              else
                ..._todayEvents.map(_eventCard),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickAddRow() {
    final buttons = [
      (EventType.meal, 'Meal', Icons.restaurant),
      (EventType.insulinDose, 'Insulin', Icons.medication_liquid),
      (EventType.exercise, 'Exercise', Icons.directions_run),
      (EventType.symptom, 'Symptom', Icons.warning_amber_rounded),
    ];
    return Row(
      children: buttons.map((b) {
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              children: [
                Material(
                  color: AppTheme.accent.withValues(alpha: 0.12),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => _openQuickLog(b.$1),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Icon(b.$3, color: AppTheme.accent, size: 26),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(b.$2, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _emptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          Icon(Icons.edit_note, size: 40, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(
            'Nothing logged yet today.\nTap a button above to log a meal, dose, or symptom.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }

  Widget _eventCard(Event event) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppTheme.accent.withValues(alpha: 0.12),
          child: Icon(_typeIcon(event.type), color: AppTheme.accent),
        ),
        title: Text(_eventTitle(event)),
        subtitle: event.description != null && event.description!.isNotEmpty
            ? Text(event.description!)
            : null,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(DateFormat.jm().format(event.loggedAt)),
            if (event.loggedBy == LoggedBy.caregiver)
              const Text(
                'by caregiver',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
          ],
        ),
      ),
    );
  }

  IconData _typeIcon(EventType type) {
    switch (type) {
      case EventType.meal:
        return Icons.restaurant;
      case EventType.insulinDose:
        return Icons.medication_liquid;
      case EventType.exercise:
        return Icons.directions_run;
      case EventType.symptom:
        return Icons.warning_amber_rounded;
      case EventType.note:
        return Icons.edit_note;
    }
  }

  String _typeLabel(EventType type) {
    switch (type) {
      case EventType.meal:
        return 'meal';
      case EventType.insulinDose:
        return 'insulin dose';
      case EventType.exercise:
        return 'exercise';
      case EventType.symptom:
        return 'symptom';
      case EventType.note:
        return 'note';
    }
  }

  String _eventTitle(Event event) {
    switch (event.type) {
      case EventType.meal:
        return event.carbsGrams != null
            ? 'Meal — ${event.carbsGrams!.toInt()}g carbs'
            : 'Meal';
      case EventType.insulinDose:
        return event.insulinUnits != null
            ? 'Insulin — ${event.insulinUnits!.toInt()}u'
            : 'Insulin dose';
      case EventType.exercise:
        return event.exerciseMinutes != null
            ? 'Exercise — ${event.exerciseMinutes}min'
            : 'Exercise';
      case EventType.symptom:
        return 'Symptom${event.description != null ? ": ${event.description}" : ""}';
      case EventType.note:
        return 'Note';
    }
  }
}
