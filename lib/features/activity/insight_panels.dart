import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../domain/activity/observation_snapshot.dart';
import '../../domain/activity/session_insights.dart';

const forest = Color(0xff143c36);
const muted = Color(0xff526860);
const hairline = Color(0xffd5dfd9);
const amber = Color(0xffe6ae62);
const mint = Color(0xff93dfb8);

String clockLabel(DateTime date, {bool seconds = false}) {
  final time = date.toLocal();
  final parts = [time.hour, time.minute, if (seconds) time.second];
  return parts.map((n) => n.toString().padLeft(2, '0')).join(':');
}

class InsightPanel extends StatelessWidget {
  const InsightPanel({
    super.key,
    required this.child,
    this.color = Colors.white,
    this.padding = 20,
  });
  final Widget child;
  final Color color;
  final double padding;
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: color,
      border: Border.all(color: hairline),
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );
}

class SessionMetric extends StatelessWidget {
  const SessionMetric({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });
  final String label, value;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: hairline),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: muted),
                const Spacer(),
                const Icon(Icons.arrow_outward, size: 14, color: muted),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: value == 'Unavailable' ? 16 : 27,
                color: forest,
              ),
            ),
            Text(label, style: const TextStyle(fontSize: 13, color: muted)),
          ],
        ),
      ),
    ),
  );
}

class ActivityTimeline extends StatelessWidget {
  const ActivityTimeline({
    super.key,
    required this.snapshot,
    required this.onInterval,
  });
  final ObservationSnapshot snapshot;
  final ValueChanged<ActivityInterval> onInterval;

  @override
  Widget build(BuildContext context) {
    final sample =
        snapshot.lastSampleAt ?? snapshot.connections.firstOrNull?.lastSeen;
    final minutes = snapshot.retentionSeconds ~/ 60;
    // A stopped session remains anchored to its most recent observation.
    final intervals = timelineIntervals(sample ?? DateTime.now(), minutes, 15);
    final counts = List.filled(intervals.length, 0);
    final blocked = List.filled(intervals.length, 0);
    final start = intervals.first.start;
    final end = intervals.last.end;
    final binWidth = intervals.first.end.difference(start).inMicroseconds;
    if (binWidth > 0) {
      for (final record in snapshot.connections) {
        final time = record.lastSeen;
        if (time.isBefore(start) || time.isAfter(end)) continue;
        final bin = math.min(
          time.difference(start).inMicroseconds ~/ binWidth,
          intervals.length - 1,
        );
        counts[bin]++;
        if (record.blocked) blocked[bin]++;
      }
    }
    final peak = counts.fold(0, math.max);
    const pale = Color(0xffcadfd5);
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 14),
      decoration: BoxDecoration(
        color: forest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Activity over time',
            style: TextStyle(
              color: Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            sample == null
                ? 'Start observation to see local activity.'
                : 'Retained records by last seen · ${minutes ~/ 15} min per bar',
            style: const TextStyle(color: pale),
          ),
          const SizedBox(height: 6),
          const Wrap(
            spacing: 16,
            children: [
              Text(
                '●  Observed without a block',
                style: TextStyle(color: mint, fontSize: 12),
              ),
              Text(
                '●  Blocked locally',
                style: TextStyle(color: amber, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 68,
            child: Stack(
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(
                    3,
                    (_) => const Divider(color: Color(0xff386157), height: 1),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(counts.length, (i) {
                    final interval = intervals[i];
                    final range =
                        '${clockLabel(interval.start, seconds: true)}–${clockLabel(interval.end, seconds: true)}';
                    final label =
                        '$range · ${counts[i]} records · ${blocked[i]} blocked';
                    return Expanded(
                      child: Tooltip(
                        message: sample == null
                            ? 'Awaiting observation'
                            : label,
                        child: Semantics(
                          button: sample != null,
                          label: sample == null
                              ? 'Awaiting observation'
                              : label,
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: sample == null
                                  ? null
                                  : () => onInterval(interval),
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: FractionallySizedBox(
                                  widthFactor: .68,
                                  child: Container(
                                    height: peak == 0 || counts[i] == 0
                                        ? 1
                                        : math.max(3, 66 * counts[i] / peak),
                                    decoration: BoxDecoration(
                                      color: counts[i] == 0
                                          ? const Color(0xff57756b)
                                          : mint,
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(4),
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Align(
                                      alignment: Alignment.bottomCenter,
                                      child: FractionallySizedBox(
                                        widthFactor: 1,
                                        heightFactor: counts[i] == 0
                                            ? 0
                                            : blocked[i] / counts[i],
                                        child: const ColoredBox(color: amber),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                sample == null
                    ? minutes % 60 == 0
                          ? '${minutes ~/ 60}-hour window'
                          : '$minutes min window'
                    : clockLabel(intervals.first.start),
                style: const TextStyle(color: pale, fontSize: 12),
              ),
              Text(
                sample == null
                    ? 'Awaiting sample'
                    : clockLabel(intervals.last.end),
                style: const TextStyle(color: pale, fontSize: 12),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class RankedRecordTile extends StatelessWidget {
  const RankedRecordTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.count,
    required this.maxCount,
    this.valueLabel,
    required this.icon,
    required this.onTap,
  });
  final String title, subtitle;
  final int count, maxCount;
  final String? valueLabel;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    leading: Icon(icon, color: muted),
    onTap: onTap,
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(subtitle),
        const SizedBox(height: 5),
        LinearProgressIndicator(
          value: maxCount == 0 ? 0 : count / maxCount,
          minHeight: 4,
          borderRadius: BorderRadius.circular(4),
          color: const Color(0xff499376),
          backgroundColor: const Color(0xffeaf0ec),
          semanticsLabel: valueLabel ?? '$count retained records',
        ),
      ],
    ),
    trailing: Text(
      '${valueLabel ?? count} ›',
      style: const TextStyle(
        color: forest,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
