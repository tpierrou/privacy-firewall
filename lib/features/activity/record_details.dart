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
  final fields = <String, String>{
    'Application': row.processLabel,
    if (row.appIdentifier != null) 'Process identity': row.appIdentifier!,
    'Destination': row.destination,
    'Evidence': evidence,
    if (row.aliasTarget != null) 'DNS alias (CNAME)': row.aliasTarget!,
    'Decision or state': row.state,
    if (row.appBlockMatch) 'Matched rule': 'App-specific block',
    if (row.measured) ...{
      'Received': formatBytes(row.bytesIn!),
      'Sent': formatBytes(row.bytesOut!),
    } else if (!row.isDNS)
      'Traffic': 'No byte report for this connection',
    if (row.hostname == null) 'Hostname': 'Unavailable for this record',
    if (row.possibleDNSHostname != null && row.hostname == null)
      'Possible DNS match': '${row.possibleDNSHostname} (hint only)',
    if (row.remoteAddress.isNotEmpty)
      (row.isDNS ? 'Resolver IP' : 'Remote IP'): row.remoteAddress,
    'Port and transport': '${row.remotePort} · ${row.transport}',
    if (row.pid != null) 'Process ID': '${row.pid}',
    'Observation source': switch (row.source) {
      'dnsProxy' => 'Local DNS proxy',
      'networkExtension' => 'Connection observer',
      _ => 'IP snapshot',
    },
    'First seen': clockLabel(row.firstSeen, seconds: true),
    'Last seen': clockLabel(row.lastSeen, seconds: true),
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
              for (final e in fields.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 130,
                        child: Text(
                          e.key,
                          style: const TextStyle(color: muted),
                        ),
                      ),
                      Expanded(child: SelectableText(e.value)),
                    ],
                  ),
                ),
              const Divider(),
              Text(
                row.isDNS
                    ? 'A lookup records an attempt to resolve a name. The same answer can serve multiple visits.'
                    : 'This record represents an observed socket. The initiating web page is unavailable.',
              ),
              if (row.source == 'nettopSnapshot')
                const Text(
                  'IP snapshots measure changes since sampling began and can miss short connections. App blocks require an identified app from the signed observer.',
                ),
              if (snapshot.dnsAvailable && row.appIdentifier == null)
                const Text(
                  'No app identity was available for an app-specific block.',
                ),
              if (row.destination == 'example.com')
                const Text('This domain is reserved for DNS health checks.'),
              for (final f in row.flags) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    f.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '${f.category} · ${f.isUserRule ? 'Personal flag' : 'Catalog rule'} · ${f.pattern}',
                ),
                Text(f.reason),
                if (f.sourceUrl != null) SelectableText(f.sourceUrl!),
              ],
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
