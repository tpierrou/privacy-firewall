import 'package:flutter/material.dart';

import '../../domain/activity/observation_snapshot.dart';
import 'activity_controller.dart';
import 'insight_panels.dart';

Future<void> changeAppBlock(
  BuildContext context,
  ActivityController controller,
  AppBlock rule, {
  required bool enabled,
}) async {
  final ip =
      rule.destination.contains(':') ||
      RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(rule.destination);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        enabled
            ? 'Block this destination for one app?'
            : 'Remove this app block?',
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                rule.app,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              SelectableText(rule.destination),
              const SizedBox(height: 14),
              if (enabled) ...[
                Text(
                  ip
                      ? 'Blocks new connections to this exact IP on all ports. Other services sharing the IP may break. Requires the connection filter.'
                      : 'Covers this exact domain in DNS and when visible to the connection filter, on all ports. Subdomains and other app identifiers are unaffected.',
                ),
                const SizedBox(height: 10),
                const Text(
                  'Applies in blocking modes after the next sync. Existing connections can stay open. Remove this rule anytime in Protection.',
                ),
              ] else
                const Text(
                  'Other blocklists or rules can still block this destination. Changes apply after the next sync.',
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(enabled ? 'Save app block' : 'Remove block'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted || controller.busy) return;
  await controller.setAppBlock(rule, enabled: enabled);
  if (!context.mounted || controller.message != null) return;
  final active = controller.snapshot?.dnsBlockingEnabled == true;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        !enabled
            ? 'App block removed. Other rules still apply.'
            : active
            ? 'App block saved. Allow a few seconds to sync.'
            : 'Saved. Choose a blocking mode in Protection to enforce this rule.',
      ),
    ),
  );
}

class AppBlocksPanel extends StatelessWidget {
  const AppBlocksPanel({
    super.key,
    required this.snapshot,
    required this.controller,
  });
  final ObservationSnapshot snapshot;
  final ActivityController controller;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    return InsightPanel(
      padding: 8,
      child: ExpansionTile(
        leading: const Icon(Icons.block, color: forest),
        title: Text('App blocks · ${s.appBlocks.length}'),
        subtitle: Text(
          !s.dnsBlockingEnabled
              ? 'Saved for blocking modes'
              : s.appBlocksPending || !s.dnsReady
              ? 'Waiting for sync'
              : s.socketsActive
              ? 'Synced · DNS and connection filter'
              : 'DNS only · IP blocks need the connection filter',
        ),
        children: [
          for (final rule in s.appBlocks)
            ListTile(
              title: Text(rule.destination),
              subtitle: Text(rule.app),
              trailing: IconButton(
                tooltip: 'Remove block for ${rule.app} → ${rule.destination}',
                onPressed: controller.busy
                    ? null
                    : () => changeAppBlock(
                        context,
                        controller,
                        rule,
                        enabled: false,
                      ),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
        ],
      ),
    );
  }
}
