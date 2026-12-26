import 'package:flutter/material.dart';

import '../../domain/activity/observation_snapshot.dart';
import 'activity_controller.dart';
import 'app_blocks.dart';
import 'blocklist_dialog.dart';
import 'insight_panels.dart';

enum ProtectionMode {
  observeOnly('Observe only', Icons.visibility_outlined),
  blockOnly('Block only', Icons.shield_outlined),
  blockAndObserve('Block & observe', Icons.verified_user_outlined);

  const ProtectionMode(this.label, this.icon);
  final String label;
  final IconData icon;
}

extension ProtectionStatus on ObservationSnapshot {
  ProtectionMode get activeMode {
    if (!dnsBlockingEnabled) return ProtectionMode.observeOnly;
    return blockOnly
        ? ProtectionMode.blockOnly
        : ProtectionMode.blockAndObserve;
  }

  String get statusLabel {
    if (needsDNSRetry) return 'DNS cleanup needed';
    if (dnsBusy) return 'Setting up DNS…';
    if (!running) return 'Stopped';
    if (lastError != null) return 'Needs attention';
    if (dnsAvailable && mode == 'networkExtension' && !dnsReady) {
      return 'Waiting for DNS…';
    }
    if (!blockOnly && !hasSample) return 'Waiting for activity…';
    return switch (activeMode) {
      ProtectionMode.observeOnly => 'Observing only',
      ProtectionMode.blockOnly => 'Blocking only',
      ProtectionMode.blockAndObserve => 'Blocking & observing',
    };
  }

  String get stopLabel {
    if (needsDNSRetry) return 'Retry cleanup';
    return dnsBusy ? 'Cancel setup' : 'Stop';
  }

  String? get dnsNotice {
    if (!dnsAvailable ||
        const {
          '',
          'DNS is off.',
          'DNS blocking is on.',
          'Observing DNS queries locally.',
        }.contains(dnsStatus)) {
      return null;
    }
    return dnsStatus;
  }
}

/// The selection describes the next session. Status always comes from macOS.
class ProtectionPanel extends StatelessWidget {
  const ProtectionPanel({
    super.key,
    required this.controller,
    required this.snapshot,
    required this.selection,
    required this.ipOnly,
    required this.onModeChanged,
    required this.onIPChanged,
    required this.openSettings,
    required this.openOverview,
  });
  final ActivityController controller;
  final ObservationSnapshot snapshot;
  final ProtectionMode selection;
  final bool ipOnly;
  final ValueChanged<ProtectionMode> onModeChanged;
  final ValueChanged<bool> onIPChanged;
  final VoidCallback openSettings, openOverview;

  ProtectionMode get mode => snapshot.running ? snapshot.activeMode : selection;
  bool get locked => snapshot.canStop || controller.busy;
  bool get usesIP => snapshot.running
      ? snapshot.mode == 'nettopSnapshot'
      : mode == ProtectionMode.observeOnly &&
            (ipOnly || !snapshot.extensionBundled);

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _controls(context),
        const SizedBox(height: 16),
        if (s.dnsAvailable && s.extensionBundled) ...[
          _blocklists(context),
          if (s.appBlocks.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppBlocksPanel(snapshot: s, controller: controller),
          ],
          const SizedBox(height: 12),
          _connectionFilter(),
          const SizedBox(height: 12),
        ],
        _advancedOptions(),
      ],
    );
  }

  Widget _controls(BuildContext context) {
    final s = snapshot;
    final stale = controller.readError != null;
    final canStart =
        !stale &&
        (usesIP ||
            !s.dnsAvailable ||
            (s.lists.available && !s.lists.needsReview));
    final status = stale ? 'Status unavailable' : s.statusLabel;
    final detail = s.needsDNSRetry
        ? 'Retry or turn off Privacy Firewall DNS in System Settings.'
        : s.dnsBusy
        ? 'Check for a macOS approval prompt.'
        : s.running
        ? 'Stop to change modes or lists.'
        : usesIP
        ? 'IP addresses only. DNS settings stay unchanged.'
        : 'Uses your current DNS resolver. Another DNS proxy may be disabled.';
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: forest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 25,
                backgroundColor: const Color(0xff28554b),
                child: Icon(
                  s.canStop ? mode.icon : Icons.power_settings_new,
                  size: 27,
                  color: mint,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        status,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.6,
                        ),
                      ),
                    ),
                    if (s.running && !s.blockOnly && s.hasSample)
                      Text(
                        'Updated ${clockLabel(s.lastSampleAt!, seconds: true)}',
                        style: const TextStyle(color: mint),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(124, 46),
                  foregroundColor: forest,
                  backgroundColor: s.canStop ? Colors.white : mint,
                ),
                onPressed: controller.busy
                    ? null
                    : s.canStop
                    ? controller.stop
                    : canStart
                    ? () => _start(context)
                    : null,
                icon: Icon(
                  s.canStop ? Icons.stop_rounded : Icons.play_arrow_rounded,
                ),
                label: Text(
                  s.canStop ? s.stopLabel : 'Start',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (!s.canStop && s.dnsAvailable)
            LayoutBuilder(
              builder: (context, c) {
                final stacked =
                    c.maxWidth < 510 ||
                    MediaQuery.textScalerOf(context).scale(14) > 17;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final value in ProtectionMode.values)
                      SizedBox(
                        width: stacked ? c.maxWidth : (c.maxWidth - 16) / 3,
                        child: _choice(value),
                      ),
                  ],
                );
              },
            )
          else if (s.running && !s.blockOnly)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: openOverview,
                icon: const Icon(Icons.arrow_forward),
                style: TextButton.styleFrom(foregroundColor: mint),
                label: const Text('View activity overview'),
              ),
            )
          else if (s.blockOnly)
            const Text(
              'No new activity is saved.',
              style: TextStyle(color: mint),
            ),
          const SizedBox(height: 10),
          Text(
            detail,
            style: const TextStyle(color: Color(0xffd5e9e1), fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _choice(ProtectionMode value) {
    final selected = mode == value;
    final color = selected ? forest : Colors.white;
    final hint = switch (value) {
      ProtectionMode.observeOnly => 'Log activity only',
      ProtectionMode.blockOnly => 'Block without logging',
      ProtectionMode.blockAndObserve => 'Block and log activity',
    };
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? mint : const Color(0xff28554b),
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: locked ? null : () => onModeChanged(value),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(value.icon, size: 19, color: color),
                    const Spacer(),
                    Icon(
                      selected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: color,
                      size: 18,
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  value.label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                Text(
                  hint,
                  style: TextStyle(
                    color: selected ? forest : const Color(0xffd5e9e1),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _blocklists(BuildContext context) {
    final lists = snapshot.lists;
    final sources = [
      if (!lists.custom || lists.pro) 'HaGeZi Pro',
      if (!lists.custom || lists.adguard) 'AdGuard DNS',
      if (!lists.custom || lists.analytics) 'Analytics',
    ];
    return InsightPanel(
      padding: 8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: const Icon(Icons.rule, color: forest),
            title: Text(
              lists.available
                  ? 'Blocklists · ${lists.level}'
                  : 'Blocklists unavailable',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              !lists.available
                  ? 'Install a signed build with verified lists.'
                  : snapshot.canStop
                  ? 'Stop to edit lists and exceptions.'
                  : sources.isEmpty
                  ? 'Personal rules only'
                  : sources.join(' · '),
            ),
            trailing: lists.available
                ? OutlinedButton(
                    onPressed: locked
                        ? null
                        : () => showDialog<void>(
                            context: context,
                            barrierDismissible: false,
                            builder: (_) => BlocklistDialog(
                              lists: lists,
                              controller: controller,
                            ),
                          ),
                    child: const Text('Manage'),
                  )
                : null,
          ),
          if (lists.status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Semantics(
                liveRegion: true,
                child: Text(lists.status, style: const TextStyle(color: muted)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _connectionFilter() {
    final s = snapshot;
    final message = s.installationStatus;
    final configured = s.filterConfigured == true;
    final description = usesIP
        ? 'Turn off Live IP snapshots to use the filter.'
        : s.running
        ? s.socketsActive
              ? 'Active · Per-app connections and IP rules'
              : !s.dnsReady
              ? 'Checking filter status…'
              : 'DNS only · Stop to set up the filter.'
        : configured
        ? 'Configured · Measures data usage when observing.'
        : 'Optional · See data usage and block IPs per app.';
    return InsightPanel(
      padding: 8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: const Icon(Icons.swap_vert, color: forest),
            title: const Text(
              'Connection filter',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(description),
            trailing: !s.canStop && !usesIP
                ? OutlinedButton(
                    onPressed: locked ? null : controller.activate,
                    child: Text(configured ? 'Set up again' : 'Set up'),
                  )
                : null,
          ),
          if (message.isNotEmpty && !s.running && !s.dnsBusy)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Semantics(
                liveRegion: true,
                child: Text(message, style: const TextStyle(color: muted)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _advancedOptions() {
    final s = snapshot;
    return InsightPanel(
      padding: 8,
      child: ExpansionTile(
        key: const PageStorageKey('protectionOptions'),
        leading: const Icon(Icons.tune, color: forest),
        title: const Text(
          'Advanced options',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        shape: const Border(),
        children: [
          if (s.extensionBundled) ...[
            SwitchListTile(
              title: const Text('Live IP snapshots'),
              subtitle: Text(
                mode != ProtectionMode.observeOnly
                    ? 'Available in Observe only.'
                    : 'Skip DNS and show IP addresses only.',
              ),
              value: usesIP,
              onChanged: locked || mode != ProtectionMode.observeOnly
                  ? null
                  : onIPChanged,
            ),
            if (s.filterConfigured != false)
              ListTile(
                title: const Text('Disable connection filter'),
                subtitle: const Text(
                  'Keep DNS rules. Stop measuring individual connections.',
                ),
                enabled: !locked,
                onTap: locked ? null : controller.disableObserver,
                trailing: const Icon(Icons.power_settings_new),
              ),
            if (s.lists.available)
              ListTile(
                title: const Text('Check for list updates'),
                subtitle: Text(
                  s.lists.online
                      ? 'Signed updates are checked daily.'
                      : 'This build accepts local updates only.',
                ),
                enabled: !locked,
                onTap: locked ? null : controller.checkLists,
                trailing: const Icon(Icons.sync),
              ),
          ],
          ListTile(
            title: const Text('Activity retention'),
            subtitle: const Text('Set time and storage limits.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: controller.busy ? null : openSettings,
          ),
        ],
      ),
    );
  }

  Future<void> _start(BuildContext context) async {
    if (mode == ProtectionMode.observeOnly) {
      await controller.start(usesIP ? 'nettopSnapshot' : 'networkExtension');
      return;
    }
    final record = mode == ProtectionMode.blockAndObserve;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn on DNS blocking?'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Text(
              'Blocking applies across this Mac and may disable another DNS proxy.\n\n'
              '${record ? "Activity will be recorded locally." : "No new activity will be recorded."} '
              'Closing the window keeps blocking on. Stop or quit to turn it off.\n\n'
              'If DNS fails, choose Stop or disable Privacy Firewall DNS in System Settings → Network → VPN & Filters.',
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
            child: const Text('Turn on blocking'),
          ),
        ],
      ),
    );
    if (confirmed == true &&
        context.mounted &&
        controller.snapshot?.canStop == false) {
      await controller.enableDNSBlocking(recordActivity: record);
    }
  }
}
