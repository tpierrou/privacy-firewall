import 'package:flutter/material.dart';

import '../../domain/activity/blocklists.dart';
import 'activity_controller.dart';
import 'insight_panels.dart';

class BlocklistDialog extends StatefulWidget {
  const BlocklistDialog({
    super.key,
    required this.lists,
    required this.controller,
  });
  final Blocklists lists;
  final ActivityController controller;

  @override
  State<BlocklistDialog> createState() => _BlocklistDialogState();
}

class _BlocklistDialogState extends State<BlocklistDialog> {
  late bool custom = widget.lists.custom;
  late bool pro = widget.lists.pro;
  late bool adguard = widget.lists.adguard;
  late bool analytics = widget.lists.analytics;
  late final allow = TextEditingController(text: widget.lists.allow.join('\n'));
  late final block = TextEditingController(text: widget.lists.block.join('\n'));
  String registry = 'keep';
  String? error;
  bool saving = false;

  @override
  void dispose() {
    allow.dispose();
    block.dispose();
    super.dispose();
  }

  List<String> _domains(String text) {
    final names = <String>{};
    final label = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
    for (final line in text.split('\n')) {
      if (line.trim().isEmpty) continue;
      final host = line.trim().toLowerCase().replaceFirst(RegExp(r'\.$'), '');
      final parts = host.split('.');
      if (host.length > 253 ||
          parts.length < 2 ||
          !parts.every(label.hasMatch) ||
          parts.every((p) => int.tryParse(p) != null)) {
        throw const FormatException(
          'Enter one domain per line, without URLs, IPs or wildcards.',
        );
      }
      names.add(host);
    }
    return names.toList()..sort();
  }

  Future<void> _save() async {
    try {
      final allowed = _domains(allow.text);
      final blocked = _domains(block.text);
      if (allowed.length + blocked.length > 1000) {
        throw const FormatException(
          'Keep up to 1,000 personal rules in total.',
        );
      }
      if (blocked.contains('example.com')) {
        throw const FormatException(
          'example.com is reserved for the DNS health check.',
        );
      }
      if (blocked.any((b) => allowed.any((a) => b == a || b.endsWith('.$a')))) {
        throw const FormatException(
          'A blocked domain is also allowed. Remove the conflicting rule.',
        );
      }
      setState(() {
        saving = true;
        error = null;
      });
      await widget.controller.saveLists({
        'settings': {
          'custom': custom,
          'pro': pro,
          'adguard': adguard,
          'analytics': analytics,
          'allow': allowed,
          'block': blocked,
        },
        'registry': registry,
      });
      if (!mounted) return;
      if (widget.controller.message == null) {
        Navigator.pop(context);
      } else {
        setState(() {
          saving = false;
          error = widget.controller.message;
        });
      }
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  Widget _list(
    String name,
    String description,
    bool value,
    ValueChanged<bool> change,
  ) => CheckboxListTile(
    title: Text(name),
    subtitle: Text(description),
    value: !custom || value,
    contentPadding: EdgeInsets.zero,
    onChanged: !custom || saving ? null : (v) => setState(() => change(v!)),
  );

  Widget _editor(String label, TextEditingController controller) => TextField(
    controller: controller,
    minLines: 2,
    maxLines: 5,
    enabled: !saving,
    autocorrect: false,
    enableSuggestions: false,
    decoration: InputDecoration(
      labelText: label,
      hintText: 'domain.example',
      border: const OutlineInputBorder(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final lists = widget.lists;
    final number = MaterialLocalizations.of(context).formatDecimal;
    return AlertDialog(
      title: const Text('Blocklists'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Strict')),
                  ButtonSegment(value: true, label: Text('Custom')),
                ],
                selected: {custom},
                onSelectionChanged: saving
                    ? null
                    : (v) => setState(() => custom = v.single),
              ),
              const SizedBox(height: 12),
              Text(
                custom
                    ? 'Choose your sources. Personal rules apply in both profiles.'
                    : 'All sources are enabled. Some sites may break. Add exceptions below or choose Custom.',
              ),
              _list(
                'HaGeZi Pro',
                '${number(lists.proCount)} domains · Ads, trackers, telemetry and other unwanted traffic',
                pro,
                (v) => pro = v,
              ),
              _list(
                'AdGuard DNS Filter',
                '${number(lists.adguardCount)} supported domain rules · Ads and tracking',
                adguard,
                (v) => adguard = v,
              ),
              _list(
                'Documented analytics',
                'Five exact Google Analytics, Amplitude and Mixpanel hosts',
                analytics,
                (v) => analytics = v,
              ),
              const Text(
                'Lists overlap. A host can still match another enabled list. The local test domain is always available for testing.',
                style: TextStyle(color: muted),
              ),
              const Divider(height: 30),
              const Text(
                'Personal rules',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const Text(
                'One domain per line, including subdomains. Allow takes priority. Flags alone never block a domain.',
              ),
              const SizedBox(height: 16),
              _editor('Always allow', allow),
              const SizedBox(height: 16),
              _editor('Always block in blocking modes', block),
              const Divider(height: 30),
              const Text(
                'California Data Broker Registry',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                '${number(lists.brokerCount)} listed websites · Informational only. Exact website matches do not establish that data was sold.',
              ),
              const SizedBox(height: 6),
              const Text(
                'On save, an import downloads the public CSV from cppa.ca.gov. The site sees your IP. Only business names and website hosts are kept locally.',
              ),
              DropdownButton<String>(
                value: registry,
                isExpanded: true,
                items: [
                  const DropdownMenuItem(
                    value: 'keep',
                    child: Text('Leave unchanged'),
                  ),
                  const DropdownMenuItem(
                    value: 'download',
                    child: Text('Import or refresh on save'),
                  ),
                  if (lists.brokerCount > 0)
                    const DropdownMenuItem(
                      value: 'remove',
                      child: Text('Remove registry from future matches'),
                    ),
                ],
                onChanged: saving ? null : (v) => setState(() => registry = v!),
              ),
              const Divider(height: 30),
              Text('Signed list version ${lists.version} · GPLv3 data'),
              Text(
                lists.online
                    ? 'Checks for signed updates daily.'
                    : 'Local updates only. No online feed configured.',
              ),
              const Text(
                'Notices and original list sources are in Contents/Resources/Blocklists/Sources inside the app.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: saving ? null : _save,
          child: Text(saving ? 'Saving…' : 'Save rules'),
        ),
      ],
    );
  }
}
