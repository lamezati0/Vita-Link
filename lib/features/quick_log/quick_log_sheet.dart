import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/event.dart';
import '../../theme/app_theme.dart';

/// The low-friction quick-log flow described in the product plan:
/// a handful of preset chips + one confirm tap, not a long form.
/// The full-detail path (exact grams, photos, notes) can be added later
/// as an optional "log more detail" expansion — this is deliberately the
/// fast path first.
///
/// Returns the created [Event], or null if the user cancelled.
Future<Event?> showQuickLogSheet(
  BuildContext context, {
  required EventType initialType,
}) {
  return showModalBottomSheet<Event>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => _QuickLogSheet(initialType: initialType),
  );
}

class _QuickLogSheet extends StatefulWidget {
  final EventType initialType;
  const _QuickLogSheet({required this.initialType});

  @override
  State<_QuickLogSheet> createState() => _QuickLogSheetState();
}

class _QuickLogSheetState extends State<_QuickLogSheet> {
  late EventType _type;
  double? _carbsGrams;
  double? _insulinUnits;
  int? _exerciseMinutes;
  String? _symptomLabel;
  final _descriptionController = TextEditingController();
  LoggedBy _loggedBy = LoggedBy.patient;
  Duration _timeOffset = Duration.zero;

  static const _carbPresets = [15.0, 30.0, 45.0, 60.0];
  static const _insulinPresets = [2.0, 4.0, 6.0, 8.0, 10.0];
  static const _exercisePresets = [15, 30, 45, 60];
  static const _symptomPresets = [
    'Shaky',
    'Dizzy',
    'Sweating',
    'Confused',
    'Nauseous',
    'Tired',
  ];

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  DateTime get _effectiveTime => DateTime.now().add(_timeOffset);

  bool get _canSave {
    switch (_type) {
      case EventType.meal:
        return _carbsGrams != null;
      case EventType.insulinDose:
        return _insulinUnits != null;
      case EventType.exercise:
        return _exerciseMinutes != null;
      case EventType.symptom:
        return _symptomLabel != null ||
            _descriptionController.text.trim().isNotEmpty;
      case EventType.note:
        return _descriptionController.text.trim().isNotEmpty;
    }
  }

  void _save() {
    final event = Event(
      type: _type,
      description: _type == EventType.symptom
          ? (_symptomLabel ?? _descriptionController.text.trim())
          : (_descriptionController.text.trim().isEmpty
                ? null
                : _descriptionController.text.trim()),
      carbsGrams: _type == EventType.meal ? _carbsGrams : null,
      insulinUnits: _type == EventType.insulinDose ? _insulinUnits : null,
      exerciseMinutes: _type == EventType.exercise ? _exerciseMinutes : null,
      loggedAt: _effectiveTime,
      loggedBy: _loggedBy,
    );
    Navigator.of(context).pop(event);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          _typeSelector(),
          const SizedBox(height: 20),
          _contentForType(),
          const SizedBox(height: 20),
          _loggedByAndTimeRow(),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _canSave ? _save : null,
              child: const Text('Save', style: TextStyle(fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _typeSelector() {
    final types = [
      (EventType.meal, 'Meal', Icons.restaurant),
      (EventType.insulinDose, 'Insulin', Icons.medication_liquid),
      (EventType.exercise, 'Exercise', Icons.directions_run),
      (EventType.symptom, 'Symptom', Icons.warning_amber_rounded),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: types.map((t) {
          final selected = _type == t.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(t.$3, size: 18),
                  const SizedBox(width: 6),
                  Text(t.$2),
                ],
              ),
              selected: selected,
              onSelected: (_) => setState(() => _type = t.$1),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _contentForType() {
    switch (_type) {
      case EventType.meal:
        return _presetChipGroup<double>(
          label: 'Carbs',
          presets: _carbPresets,
          selected: _carbsGrams,
          onSelected: (v) => setState(() => _carbsGrams = v),
          formatter: (v) => '${v.toInt()}g',
          descriptionHint: 'What did they eat? (optional)',
        );
      case EventType.insulinDose:
        return _presetChipGroup<double>(
          label: 'Units',
          presets: _insulinPresets,
          selected: _insulinUnits,
          onSelected: (v) => setState(() => _insulinUnits = v),
          formatter: (v) => '${v.toInt()}u',
          descriptionHint: 'Bolus / correction / basal? (optional)',
        );
      case EventType.exercise:
        return _presetChipGroup<int>(
          label: 'Duration',
          presets: _exercisePresets,
          selected: _exerciseMinutes,
          onSelected: (v) => setState(() => _exerciseMinutes = v),
          formatter: (v) => '${v}min',
          descriptionHint: 'What kind of activity? (optional)',
        );
      case EventType.symptom:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'What are they feeling?',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _symptomPresets.map((s) {
                return ChoiceChip(
                  label: Text(s),
                  selected: _symptomLabel == s,
                  onSelected: (sel) =>
                      setState(() => _symptomLabel = sel ? s : null),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descriptionController,
              decoration: const InputDecoration(
                hintText: 'Add a note (optional)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        );
      case EventType.note:
        return TextField(
          controller: _descriptionController,
          decoration: const InputDecoration(
            hintText: 'Note',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
          minLines: 2,
          maxLines: 4,
        );
    }
  }

  Widget _presetChipGroup<T>({
    required String label,
    required List<T> presets,
    required T? selected,
    required ValueChanged<T> onSelected,
    required String Function(T) formatter,
    required String descriptionHint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: presets.map((p) {
            return ChoiceChip(
              label: Text(formatter(p)),
              selected: selected == p,
              onSelected: (sel) => onSelected(p),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _descriptionController,
          decoration: InputDecoration(
            hintText: descriptionHint,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      ],
    );
  }

  Widget _loggedByAndTimeRow() {
    return Row(
      children: [
        Expanded(
          child: SegmentedButton<LoggedBy>(
            segments: const [
              ButtonSegment(value: LoggedBy.patient, label: Text('Patient')),
              ButtonSegment(
                value: LoggedBy.caregiver,
                label: Text('Caregiver'),
              ),
            ],
            selected: {_loggedBy},
            onSelectionChanged: (s) => setState(() => _loggedBy = s.first),
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              DateFormat.jm().format(_effectiveTime),
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: AppTheme.primary,
              ),
            ),
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                  onPressed: () =>
                      setState(() => _timeOffset -= const Duration(minutes: 5)),
                ),
                const Text('5m', style: TextStyle(fontSize: 12)),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add_circle_outline, size: 20),
                  onPressed: _timeOffset >= Duration.zero
                      ? null
                      : () => setState(
                          () => _timeOffset += const Duration(minutes: 5),
                        ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
