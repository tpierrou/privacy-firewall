import 'package:flutter/material.dart';
import '../../domain/activity/observation_snapshot.dart';
import '../../domain/activity/session_insights.dart';
import 'insight_panels.dart';
import '../../domain/activity/traffic.dart';

enum RecordAction { flag, block, remove }

Future<RecordAction?> showRecordDetails(
  BuildContext context,
  ObservedConnection row,
  ObservationSnapshot snapshot,
) {
  final target = row.blockTarget;
  final saved = target != null && snapshot.appBlocks.contains(target);
  final label = row.isDNS
      ? 'DNS query · ${row.state}'
      : row.blocked
      ? row.state
      : 'Observed connection';
  final evidence =
      row.hostnameSource ??
      (row.hostname == null ? 'Numeric endpoint' : 'Observer hostname');
  final technical = <String, String>{
    if (row.appIdentifier != null) 'App identifier': row.appIdentifier!,
    if (row.pid != null) 'Process ID': '${row.pid}',
    if (row.remoteAddress.isNotEmpty)
      (row.isDNS ? 'Resolver IP' : 'Remote IP'): row.remoteAddress,
    'Port': '${row.remotePort} · ${row.transport.toUpperCase()}',
    'Name source': evidence,
    if (row.possibleDNSHostname != null && row.hostname == null)
      'Possible domain': '${row.possibleDNSHostname} (DNS hint only)',
    if (row.aliasTarget != null) 'DNS alias': row.aliasTarget!,
    'Source': switch (row.source) {
      'dnsProxy' => 'Local DNS proxy',
      'networkExtension' => 'App connections (macOS network filter)',
      _ => 'IP snapshot',
    },
    'First seen': clockLabel(row.firstSeen, seconds: true),
    'Last seen': clockLabel(row.lastSeen, seconds: true),
    for (final f in row.flags)
      if (f.sourceUrl != null) f.name: f.sourceUrl!,
  };
  return showDialog<RecordAction>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(label),
      content: SizedBox(
        width: 510,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(row.processLabel, style: const TextStyle(color: muted)),
              SelectableText(
                row.destination,
                style: const TextStyle(
                  color: forest,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${MaterialLocalizations.of(context).formatShortDate(row.lastSeen)} · ${clockLabel(row.lastSeen, seconds: true)}${row.isDNS || row.blocked ? "" : " · ${row.state}"}',
              ),
              if (row.measured)
                Text(
                  '↓ ${formatBytes(row.bytesIn!)} received   ↑ ${formatBytes(row.bytesOut!)} sent',
                ),
              if (row.appBlockMatch)
                const Text(
                  'Blocked by your app rule.',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              if (row.isDNS)
                const Text(
                  'A DNS lookup alone doesn’t confirm a visit.',
                  style: TextStyle(color: muted),
                ),
              if (row.hostname == null)
                const Text(
                  'Only the IP address was visible.',
                  style: TextStyle(color: muted),
                ),
              if (row.source == 'nettopSnapshot')
                Text(
                  snapshot.dnsAvailable
                      ? 'To block an IP for one app, use Protection → App connections instead of Live IP snapshots.'
                      : 'IP snapshots can’t block connections.',
                )
              else if (row.appIdentifier == null)
                const Text('An app block requires an identified app.'),
              if (row.destination == 'example.com')
                const Text('Reserved for DNS health checks.'),
              if (row.flags.isNotEmpty) ...[
                const Divider(height: 26),
                const Text(
                  'Why this was flagged',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                for (final f in row.flags) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${f.name} · ${f.category}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(f.pattern, style: const TextStyle(color: muted)),
                  if (!f.isUserRule) Text(f.reason),
                ],
              ],
              const SizedBox(height: 10),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Technical details'),
                children: [
                  for (final entry in technical.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 126,
                            child: Text(
                              entry.key,
                              style: const TextStyle(color: muted),
                            ),
                          ),
                          Expanded(child: SelectableText(entry.value)),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (row.hostname != null || row.remoteAddress.isNotEmpty)
          TextButton(
            onPressed: () => Navigator.pop(dialog, RecordAction.flag),
            child: const Text('Flag this destination'),
          ),
        if (target != null && snapshot.dnsAvailable && snapshot.lists.available)
          TextButton.icon(
            icon: Icon(saved ? Icons.undo : Icons.block),
            onPressed: () => Navigator.pop(
              dialog,
              saved ? RecordAction.remove : RecordAction.block,
            ),
            label: Text(saved ? 'Remove app block' : 'Block for this app'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
