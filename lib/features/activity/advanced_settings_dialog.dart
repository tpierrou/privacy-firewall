import 'package:flutter/material.dart';

import '../../domain/activity/observation_snapshot.dart';

class AdvancedSettingsDialog extends StatefulWidget {
  const AdvancedSettingsDialog({super.key, required this.snapshot});

  final ObservationSnapshot snapshot;

  @override
  State<AdvancedSettingsDialog> createState() => _AdvancedSettingsDialogState();
}

class _AdvancedSettingsDialogState extends State<AdvancedSettingsDialog> {
  late int _recent = widget.snapshot.capacity;
  late int _saved = widget.snapshot.archiveCapacity;
  late int _recentMinutes = widget.snapshot.activityLimits.recentMinutes;
  late int _savedDays = widget.snapshot.archiveDays;
  late int _savedMiB = widget.snapshot.archiveMiB;

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final previous = snapshot.activityLimits;
    final limits = (
      recent: _recent,
      recentMinutes: _recentMinutes,
      saved: _saved,
      savedDays: _savedDays,
      savedMiB: _savedMiB,
    );
    final format = MaterialLocalizations.of(context).formatDecimal;
    final raisesResourceUse =
        _recent > ObservationSnapshot.defaultRecentCapacity ||
        _recentMinutes > ObservationSnapshot.defaultRecentMinutes ||
        _saved > ObservationSnapshot.defaultArchiveCapacity ||
        _savedDays > ObservationSnapshot.defaultArchiveDays ||
        _savedMiB > ObservationSnapshot.defaultArchiveMiB;
    final trimsHistory =
        _recent < previous.recent ||
        _recentMinutes < previous.recentMinutes ||
        _saved < previous.saved ||
        _savedDays < previous.savedDays ||
        _savedMiB < previous.savedMiB;

    return AlertDialog(
      title: const Text('Activity retention'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Recent activity · Memory',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              _limitPicker(
                label: 'Recent activity records',
                format: (value) => '${format(value)} records',
                value: _recent,
                options: const [
                  10000,
                  ObservationSnapshot.defaultRecentCapacity,
                  45000,
                  ObservationSnapshot.maximumRecentCapacity,
                ],
                defaultValue: ObservationSnapshot.defaultRecentCapacity,
                onChanged: (value) => setState(() => _recent = value),
              ),
              const SizedBox(height: 12),
              _limitPicker(
                label: 'Recent activity duration',
                value: _recentMinutes,
                options: const [30, 60, 180, 360, 720, 1440],
                defaultValue: ObservationSnapshot.defaultRecentMinutes,
                format: (value) => value % 60 == 0
                    ? '${value ~/ 60} ${value == 60 ? 'hour' : 'hours'}'
                    : '$value minutes',
                onChanged: (value) => setState(() => _recentMinutes = value),
              ),
              if (snapshot.archiveAvailable) ...[
                const SizedBox(height: 12),
                const Text(
                  'Flagged and blocked · On disk',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                _limitPicker(
                  label: 'Saved flagged records',
                  format: (value) => '${format(value)} records',
                  value: _saved,
                  options: const [
                    5000,
                    ObservationSnapshot.defaultArchiveCapacity,
                    20000,
                    ObservationSnapshot.maximumArchiveCapacity,
                  ],
                  defaultValue: ObservationSnapshot.defaultArchiveCapacity,
                  onChanged: (value) => setState(() => _saved = value),
                ),
                const SizedBox(height: 12),
                _limitPicker(
                  label: 'Saved history duration',
                  value: _savedDays,
                  options: const [1, 7, 14, 30, 60, 90],
                  defaultValue: ObservationSnapshot.defaultArchiveDays,
                  format: (value) => '$value ${value == 1 ? 'day' : 'days'}',
                  onChanged: (value) => setState(() => _savedDays = value),
                ),
                const SizedBox(height: 12),
                _limitPicker(
                  label: 'Saved history data size',
                  value: _savedMiB,
                  options: const [8, 16, 32, 64, 128],
                  defaultValue: ObservationSnapshot.defaultArchiveMiB,
                  format: (value) => '$value MiB',
                  onChanged: (value) => setState(() => _savedMiB = value),
                ),
              ],
              if (raisesResourceUse) ...[
                const SizedBox(height: 16),
                const Text(
                  'Higher limits use more RAM or disk space and may slow the app.',
                ),
              ],
              if (trimsHistory) ...[
                const SizedBox(height: 12),
                const Text(
                  'Applying a lower limit immediately removes the oldest records above it.',
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            _recent = ObservationSnapshot.defaultRecentCapacity;
            _recentMinutes = ObservationSnapshot.defaultRecentMinutes;
            if (snapshot.archiveAvailable) {
              _saved = ObservationSnapshot.defaultArchiveCapacity;
              _savedDays = ObservationSnapshot.defaultArchiveDays;
              _savedMiB = ObservationSnapshot.defaultArchiveMiB;
            }
          }),
          child: const Text('Restore defaults'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: limits != previous
              ? () => Navigator.pop(context, limits)
              : null,
          child: Text(trimsHistory ? 'Apply and trim' : 'Apply limits'),
        ),
      ],
    );
  }

  Widget _limitPicker({
    required String label,
    required String Function(int) format,
    required int value,
    required List<int> options,
    required int defaultValue,
    required ValueChanged<int> onChanged,
  }) {
    final choices = {...options, value}.toList()..sort();
    return DropdownButtonFormField<int>(
      key: ValueKey((label, value)),
      value: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final choice in choices)
          DropdownMenuItem(
            value: choice,
            child: Text(
              '${format(choice)}${choice == defaultValue ? ' (default)' : ''}',
            ),
          ),
      ],
      onChanged: (choice) {
        if (choice != null) onChanged(choice);
      },
    );
  }
}
