import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../domain/activity/observation_snapshot.dart';
import '../../domain/activity/traffic.dart';
import 'insight_panels.dart';

class TrafficPanel extends StatelessWidget {
  const TrafficPanel({
    super.key,
    required this.snapshot,
    required this.summary,
    required this.archived,
  });
  final ObservationSnapshot snapshot;
  final TrafficSummary summary;
  final bool archived;

  String get _emptyMessage {
    final s = snapshot;
    if (archived) return 'No saved connections have transfer totals.';
    if (s.blockOnly) return 'Block only doesn’t record data usage.';
    if (s.running && (s.socketsActive || s.mode == 'nettopSnapshot')) {
      return 'Waiting for an app to send or receive data.';
    }
    if (s.dnsAvailable &&
        s.extensionBundled &&
        (s.running || s.filterConfigured != true)) {
      return 'DNS lookups don’t measure data usage. Check Protection → App connections.';
    }
    return 'Start observing to see data sent and received by apps.';
  }

  @override
  Widget build(BuildContext context) {
    final total = summary.totals;
    final samples = snapshot.traffic;
    return InsightPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Data transferred',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
          ),
          const SizedBox(height: 8),
          if (total.reports == 0)
            Text(_emptyMessage)
          else ...[
            Wrap(
              spacing: 28,
              runSpacing: 4,
              children: [
                Text(
                  '↓ ${formatBytes(total.received)} received',
                  style: const TextStyle(color: forest, fontSize: 20),
                ),
                Text(
                  '↑ ${formatBytes(total.sent)} sent',
                  style: const TextStyle(color: forest, fontSize: 20),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Measured ${total.reports} of ${summary.sockets} connections. DNS lookups excluded.',
              style: const TextStyle(color: muted),
            ),
          ],
          if (!archived && samples.isNotEmpty) ...[
            const Divider(height: 28),
            const Text(
              'Transfer changes over time',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const Text(
              'All apps · Hover over a bar for details.',
              style: TextStyle(color: muted),
            ),
            _Chart(
              samples: samples,
              end: snapshot.lastSampleAt ?? samples.last.time,
              minutes: snapshot.retentionSeconds ~/ 60,
            ),
          ],
        ],
      ),
    );
  }
}

class _Chart extends StatelessWidget {
  const _Chart({
    required this.samples,
    required this.end,
    required this.minutes,
  });
  final List<TrafficMinute> samples;
  final DateTime end;
  final int minutes;

  @override
  Widget build(BuildContext context) {
    final bins = trafficBins(samples, end, minutes: minutes);
    final peak = bins.fold(1, (n, b) => math.max(n, b.total));
    final start = DateTime.fromMillisecondsSinceEpoch(
      (end.millisecondsSinceEpoch ~/ 60000 - minutes + 1) * 60000,
    );
    String time(int i) => clockLabel(
      start.add(Duration(minutes: (i * minutes / bins.length).ceil())),
    );
    return Column(
      children: [
        const SizedBox(height: 14),
        SizedBox(
          height: 84,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(bins.length, (i) {
              final b = bins[i];
              final text = b.reports == 0
                  ? 'No report'
                  : '${formatBytes(b.received)} received · ${formatBytes(b.sent)} sent';
              final label = '${time(i)}–${time(i + 1)} · $text';
              final height = b.total == 0
                  ? 2.0
                  : math.max(4.0, 84 * b.total / peak);
              return Expanded(
                child: Tooltip(
                  message: label,
                  excludeFromSemantics: true,
                  child: Semantics(
                    label: label,
                    child: Container(
                      color: Colors.transparent,
                      alignment: Alignment.bottomCenter,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Container(
                        height: height,
                        decoration: BoxDecoration(
                          color: b.total == 0 ? hairline : forest,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        alignment: Alignment.topCenter,
                        child: FractionallySizedBox(
                          widthFactor: 1,
                          heightFactor: b.total == 0 ? 0 : b.sent / b.total,
                          child: const ColoredBox(color: Color(0xffcb772b)),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(time(0)),
            const Spacer(),
            const Text('● Received', style: TextStyle(color: forest)),
            const SizedBox(width: 14),
            const Text('● Sent', style: TextStyle(color: Color(0xff974b0b))),
            const Spacer(),
            Text(clockLabel(end)),
          ],
        ),
      ],
    );
  }
}
