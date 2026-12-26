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
  int section = 0;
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
      setState(() {
        section = 1;
        error = e.message;
      });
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
    minLines: 3,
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
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: const Text('Blocklists'),
        content: SizedBox(
          width: 510,
          height: 435,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  for (final (index, label) in const [
                    'Lists',
                    'My rules',
                    'Data brokers',
                  ].indexed)
                    Expanded(
                      child: Semantics(
                        selected: section == index,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: section == index ? forest : hairline,
                                width: 2,
                              ),
                            ),
                          ),
                          child: TextButton(
                            onPressed: saving
                                ? null
                                : () => setState(() => section = index),
                            child: Text(
                              label,
                              style: TextStyle(
                                color: section == index ? forest : muted,
                                fontWeight: section == index
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Expanded(
                child: SingleChildScrollView(
                  key: ValueKey(section),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: switch (section) {
                      0 => [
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
                        const SizedBox(height: 10),
                        Text(
                          custom
                              ? 'Select lists individually. Some domains appear on multiple lists.'
                              : 'All three lists are on. Add exceptions in My rules if a site breaks.',
                          style: const TextStyle(color: muted),
                        ),
                        _list(
                          'HaGeZi Pro',
                          '${number(lists.proCount)} domains · Ads and tracking',
                          pro,
                          (v) => pro = v,
                        ),
                        _list(
                          'AdGuard DNS Filter',
                          '${number(lists.adguardCount)} supported domain rules',
                          adguard,
                          (v) => adguard = v,
                        ),
                        _list(
                          'Documented analytics',
                          'Google Analytics, Amplitude and Mixpanel',
                          analytics,
                          (v) => analytics = v,
                        ),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const Text('List details and licenses'),
                          children: [
                            Text(
                              'Signed version ${lists.version} · GPLv3 data. Sources and notices are in Contents/Resources/Blocklists/Sources inside the app.',
                            ),
                          ],
                        ),
                      ],
                      1 => [
                        const Text(
                          'One domain per line. Rules include subdomains in both profiles. Allow takes priority.',
                        ),
                        const SizedBox(height: 18),
                        _editor('Always allow', allow),
                        const SizedBox(height: 18),
                        _editor('Block in blocking modes', block),
                        const SizedBox(height: 8),
                        const Text(
                          'These rules apply across this Mac. To block for one app, open its record in Activity.',
                          style: TextStyle(color: muted),
                        ),
                      ],
                      _ => [
                        const Text(
                          'California Data Broker Registry',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          lists.brokerCount == 0
                              ? 'No websites imported.'
                              : '${number(lists.brokerCount)} websites stored on this Mac.',
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Flags exact website matches without blocking. A match does not prove a sale of data.',
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          decoration: const InputDecoration(
                            labelText: 'When you save',
                          ),
                          value: registry,
                          isExpanded: true,
                          items: [
                            const DropdownMenuItem(
                              value: 'keep',
                              child: Text('Leave unchanged'),
                            ),
                            DropdownMenuItem(
                              value: 'download',
                              child: Text(
                                lists.brokerCount == 0
                                    ? 'Import registry'
                                    : 'Refresh registry',
                              ),
                            ),
                            if (lists.brokerCount > 0)
                              const DropdownMenuItem(
                                value: 'remove',
                                child: Text('Remove registry'),
                              ),
                          ],
                          onChanged: saving
                              ? null
                              : (v) => setState(() => registry = v!),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          registry == 'remove'
                              ? 'Past saved records keep their labels.'
                              : 'Import contacts cppa.ca.gov, which sees your IP. Only business names and website domains are kept locally.',
                          style: const TextStyle(color: muted),
                        ),
                      ],
                    },
                  ),
                ),
              ),
              if (section != 2 && registry != 'keep')
                Text(
                  registry == 'download'
                      ? 'Registry download pending'
                      : 'Registry removal pending',
                ),
            ],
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
      ),
    );
  }
}
