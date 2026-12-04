import 'package:flutter/material.dart';
import '../../domain/activity/observation_snapshot.dart';
import '../../domain/activity/session_insights.dart';
import 'insight_panels.dart';

Future<bool?> showRecordDetails(BuildContext context, ObservedConnection row) {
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
    'Decision or state': row.state,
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
  return showDialog<bool>(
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
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Flag this destination'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
