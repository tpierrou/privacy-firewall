import 'package:flutter/material.dart';

import '../../domain/activity/observation_snapshot.dart';
import 'activity_controller.dart';
import 'insight_panels.dart';

enum _Action { enable, disable }

class AppConnectionsPanel extends StatelessWidget {
  const AppConnectionsPanel({
    super.key,
    required this.snapshot,
    required this.controller,
    required this.usesIP,
    required this.blockOnly,
  });

  final ObservationSnapshot snapshot;
  final ActivityController controller;
  final bool usesIP, blockOnly;

  // Saved macOS settings don't tell us whether the filter is running.
  ({String status, String description}) get _summary {
    final s = snapshot;
    if (controller.readError != null || (s.running && s.lastError != null)) {
      return (
        status: 'Unavailable',
        description: 'Can’t verify app connections right now.',
      );
    }
    if (usesIP) {
      return (
        status: 'Not in use',
        description: 'Live IP snapshots are selected in Advanced options.',
      );
    }
    if (s.needsDNSRetry) {
      return (
        status: 'Paused',
        description: 'Finish DNS cleanup before changing settings.',
      );
    }
    if (s.dnsBusy || (s.running && !s.dnsReady && !s.socketsActive)) {
      return (
        status: 'Checking…',
        description: 'Waiting for macOS to report the connection status.',
      );
    }
    if (s.running && !s.socketsActive) {
      return (
        status: 'DNS only',
        description: blockOnly
            ? 'IP blocks are inactive. Stop protection to check setup.'
            : 'No transfer totals or IP blocking. Stop protection to check setup.',
      );
    }
    final status = s.running
        ? 'Active'
        : switch (s.filterConfigured) {
            true => 'Enabled in macOS',
            false => 'Optional',
            null => 'Status unknown',
          };
    return (
      status: status,
      description: blockOnly
          ? 'Block IP addresses for individual apps without logging activity.'
          : 'See which servers each app contacts and how much data it sends and receives.',
    );
  }

  bool get _canChange =>
      !snapshot.canStop && !usesIP && controller.readError == null;

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return InsightPanel(
      padding: 8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: const Icon(Icons.swap_vert, color: forest),
            title: Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'App connections',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Semantics(
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: summary.status == 'Active'
                          ? mint
                          : const Color(0xffedf2ef),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      summary.status,
                      style: const TextStyle(fontSize: 13, color: forest),
                    ),
                  ),
                ),
              ],
            ),
            subtitle: Text(summary.description),
            trailing: OutlinedButton(
              onPressed: () => _showDetails(context),
              child: Text(
                _canChange && snapshot.filterConfigured == false
                    ? 'Set up…'
                    : 'Details',
              ),
            ),
          ),
          if (snapshot.installationStatus.isNotEmpty && !snapshot.canStop)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  snapshot.installationStatus,
                  style: const TextStyle(color: muted),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showDetails(BuildContext context) async {
    final configured = snapshot.filterConfigured;
    final action = await showDialog<_Action>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('App connections'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Do I need it?',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Text(
                  'No. DNS alone can show domain lookups and block listed domains.',
                ),
                const SizedBox(height: 16),
                const Text(
                  'What does it add?',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Text(
                  'See direct IP connections, compare data usage by app and block an IP for just one app.',
                ),
                const SizedBox(height: 16),
                const Text(
                  'On this Mac',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Text(
                  'The macOS filter checks server names when visible. It doesn’t decrypt web traffic. Records stay on this Mac.',
                ),
                const SizedBox(height: 16),
                Text(
                  controller.readError != null
                      ? 'Refresh protection status before changing settings.'
                      : usesIP
                      ? 'Turn off Live IP snapshots in Advanced options to use this feature.'
                      : snapshot.canStop
                      ? 'Stop protection before changing these settings.'
                      : configured == true
                      ? 'Already set up. Press Start to use it. Repeat setup only if you keep seeing “DNS only”.'
                      : 'macOS may ask for approval. Setup won’t start observation or blocking.',
                  style: const TextStyle(color: muted),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (_canChange && configured != false)
            TextButton(
              onPressed: () => Navigator.pop(dialog, _Action.disable),
              child: const Text('Disable filter'),
            ),
          if (_canChange && configured == true)
            TextButton(
              onPressed: () => Navigator.pop(dialog, _Action.enable),
              child: const Text('Set up again'),
            ),
          if (_canChange && configured != true) ...[
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, _Action.enable),
              child: const Text('Enable in macOS'),
            ),
          ] else
            FilledButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
        ],
      ),
    );
    if (action == null ||
        !context.mounted ||
        controller.busy ||
        controller.readError != null) {
      return;
    }
    final current = controller.snapshot;
    if (current == null ||
        current.canStop ||
        current.filterConfigured != configured) {
      return;
    }
    if (action == _Action.enable) {
      await controller.activate();
    } else {
      await controller.disableObserver();
    }
  }
}
