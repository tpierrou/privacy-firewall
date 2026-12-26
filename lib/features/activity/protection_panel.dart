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

/// The selected mode is a draft. Only a native snapshot can indicate a live session.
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
    required this.openRules,
  });

  final ActivityController controller;
  final ObservationSnapshot snapshot;
  final ProtectionMode selection;
  final bool ipOnly;
  final ValueChanged<ProtectionMode> onModeChanged;
  final ValueChanged<bool> onIPChanged;
  final VoidCallback openSettings, openOverview, openRules;

  ProtectionMode get mode => snapshot.running ? snapshot.activeMode : selection;
  bool get locked => snapshot.canStop || controller.busy;
  bool get usesIP => snapshot.running
      ? snapshot.mode == 'nettopSnapshot'
      : mode == ProtectionMode.observeOnly &&
            (ipOnly || !snapshot.extensionBundled);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _controls(context),
        const SizedBox(height: 16),
        if (snapshot.dnsAvailable && snapshot.extensionBundled) ...[
          _blocklists(context),
          if (snapshot.appBlocks.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppBlocksPanel(snapshot: snapshot, controller: controller),
          ],
          const SizedBox(height: 16),
        ],
        _modeDetails(),
        const SizedBox(height: 16),
        _advancedOptions(),
      ],
    );
  }

  bool get blocking => mode != ProtectionMode.observeOnly;

  Widget _controls(BuildContext context) {
    final s = snapshot;
    final stale = controller.readError != null;
    final status = stale ? 'Status unavailable' : s.statusLabel;
    final canStart =
        !stale &&
        (!blocking || s.dnsAvailable) &&
        (usesIP ||
            !s.dnsAvailable ||
            (s.lists.available && !s.lists.needsReview));
    final detail = switch (mode) {
      ProtectionMode.observeOnly =>
        usesIP
            ? 'Review connections by IP address without changing DNS settings.'
            : 'See which apps contact flagged destinations. Blocking stays off.',
      ProtectionMode.blockOnly =>
        'Block listed domains without adding activity to your history.',
      ProtectionMode.blockAndObserve =>
        'Block listed domains and review activity on this Mac.',
    };
    return Container(
      padding: const EdgeInsets.all(24),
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
                radius: 32,
                backgroundColor: const Color(0xff28554b),
                child: Icon(
                  s.canStop ? mode.icon : Icons.power_settings_new,
                  size: 33,
                  color: mint,
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        status,
                        style: const TextStyle(
                          fontSize: 28,
                          height: 1.15,
                          letterSpacing: -.6,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.needsDNSRetry
                          ? 'Retry or turn off Privacy Firewall DNS in System Settings.'
                          : s.dnsBusy
                          ? 'Complete any macOS prompts to continue.'
                          : s.running
                          ? 'Stop to change modes.'
                          : 'Choose a mode and start when ready.',
                      style: const TextStyle(color: Color(0xffcae1d8)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Mode',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 7),
                    _modePicker(),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(144, 48),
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
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(detail, style: const TextStyle(color: Color(0xffd5e9e1))),
        ],
      ),
    );
  }

  Widget _modePicker() {
    final s = snapshot;
    return Material(
      borderRadius: BorderRadius.circular(10),
      color: Colors.white,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<ProtectionMode>(
          value: mode,
          isExpanded: true,
          borderRadius: BorderRadius.circular(12),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          icon: Icon(locked ? Icons.lock_outline : Icons.expand_more, size: 19),
          items: [
            for (final m in ProtectionMode.values)
              DropdownMenuItem(
                value: m,
                enabled: s.dnsAvailable || m == ProtectionMode.observeOnly,
                child: Row(
                  children: [
                    Icon(m.icon, size: 19),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        m.label,
                        style: const TextStyle(color: forest),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: locked || !s.dnsAvailable
              ? null
              : (value) {
                  if (value != null) onModeChanged(value);
                },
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
      padding: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  leading: const Icon(Icons.rule, color: forest),
                  title: Text(
                    lists.available
                        ? 'Blocklists · ${lists.level}'
                        : 'Signed blocklists unavailable',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    !lists.available
                        ? 'Install a build with verified lists.'
                        : snapshot.canStop
                        ? 'Stop to change lists and exceptions.'
                        : '${sources.isEmpty ? "Personal rules only" : sources.join(" · ")}'
                              '\n${lists.allow.length} exceptions · ${lists.block.length} personal blocks · ${lists.brokerCount} registry websites',
                  ),
                ),
              ),
              if (lists.available) ...[
                IconButton(
                  tooltip: 'Check for signed list updates',
                  icon: const Icon(Icons.sync),
                  onPressed: locked ? null : controller.checkLists,
                ),
                OutlinedButton(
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
                ),
              ],
            ],
          ),
          if (lists.status.isNotEmpty)
            Text(lists.status, style: const TextStyle(color: muted)),
        ],
      ),
    );
  }

  Widget _modeDetails() {
    final s = snapshot;
    final recording = mode != ProtectionMode.blockOnly;
    final usesDNS = s.dnsAvailable && !usesIP;
    return InsightPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _info(
            Icons.shield_outlined,
            'Blocking',
            blocking
                ? 'Matches to your active rules are blocked. Personal flags only highlight matches.'
                : 'Privacy Firewall allows traffic and highlights flag matches.',
            'Review rules',
            openRules,
          ),
          const Divider(height: 30, color: hairline),
          _info(
            Icons.history,
            'Activity history',
            !recording
                ? 'No new records are saved. Earlier activity remains available until it expires.'
                : s.archiveAvailable
                ? 'Recent activity stays in memory. Flagged and blocked records are saved on this Mac.'
                : 'Recent activity stays in memory. Saved history is unavailable.',
            'See overview',
            openOverview,
          ),
          if (usesDNS) ...[
            const Divider(height: 30, color: hairline),
            const Text(
              'Uses your existing DNS resolver. If you rely on another DNS proxy, use Observe only with Live IP snapshots.',
              style: TextStyle(color: muted, fontSize: 13),
            ),
          ],
          if (!s.dnsAvailable) ...[
            const Divider(height: 30, color: hairline),
            const Text(
              'DNS blocking requires the signed app with its extension on macOS 15 or later.',
              style: TextStyle(color: muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _advancedOptions() {
    final s = snapshot;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: hairline),
      ),
      child: ExpansionTile(
        key: const PageStorageKey('protectionOptions'),
        leading: const Icon(Icons.tune, color: forest),
        title: const Text(
          'Advanced options',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        shape: const Border(),
        childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.extensionBundled) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Live IP snapshots'),
              subtitle: Text(
                blocking
                    ? 'Choose Observe only to use IP snapshots.'
                    : 'Skip the network extension. Domain names are unavailable.',
              ),
              value: usesIP,
              onChanged: locked || blocking ? null : onIPChanged,
            ),
            const Divider(color: hairline),
            const Text(
              'Optional connection filter',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              'Adds per-app connections and transfer volumes. App rules cover visible destinations on any port. DNS list rules also apply to visible names on ports 80 and 443.',
            ),
            const SizedBox(height: 6),
            if (s.running && !s.blockOnly && s.mode == 'networkExtension')
              Text(
                s.socketsActive
                    ? 'Connection filter is reporting.'
                    : 'Waiting for the connection filter. DNS alone cannot measure traffic.',
              ),
            Text(s.installationStatus, style: const TextStyle(color: muted)),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: locked ? null : controller.activate,
                  child: const Text('Request macOS observer approval'),
                ),
                TextButton(
                  onPressed: locked ? null : controller.disableObserver,
                  child: const Text('Disable connection filter'),
                ),
              ],
            ),
            const Divider(color: hairline),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Activity retention'),
            subtitle: const Text(
              'Adjust how much activity you keep and for how long.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: controller.busy ? null : openSettings,
          ),
        ],
      ),
    );
  }

  Widget _info(
    IconData icon,
    String title,
    String detail,
    String action,
    VoidCallback onTap,
  ) => Row(
    children: [
      Icon(icon, color: forest),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: forest,
              ),
            ),
            const SizedBox(height: 3),
            Text(detail, style: const TextStyle(color: muted)),
          ],
        ),
      ),
      const SizedBox(width: 10),
      TextButton(onPressed: onTap, child: Text(action)),
    ],
  );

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
              'This changes DNS handling across this Mac and can switch off another DNS proxy. Allowed lookups go to your existing resolver.\n\n'
              '${record ? "Activity will be recorded locally." : "No new activity will be recorded."} '
              'Blocking continues if you close the window. Choose Stop or quit the app to end it.\n\n'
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
