import 'package:flutter/material.dart';

import '../../platform/desktop/native_desktop_service.dart';

class DesktopDashboardScreen extends StatefulWidget {
  const DesktopDashboardScreen({
    super.key,
    this.service = const NativeDesktopService(),
  });

  final NativeDesktopService service;

  @override
  State<DesktopDashboardScreen> createState() => _DesktopDashboardScreenState();
}

class _DesktopDashboardScreenState extends State<DesktopDashboardScreen> {
  final _hostname = TextEditingController(text: 'ads.example.com');
  DesktopReadiness? _readiness;
  RulePreview? _preview;
  String? _readinessError;
  String? _previewError;
  bool _checking = false;
  bool _previewing = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _hostname.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _checking = true;
      _readinessError = null;
    });
    try {
      final readiness = await widget.service.getReadiness();
      if (mounted) setState(() => _readiness = readiness);
    } catch (_) {
      if (mounted) {
        setState(() {
          _readiness = null;
          _readinessError =
              'Native diagnostics unavailable. No protection status can be inferred.';
        });
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _previewRule() async {
    if (_previewing) return;
    setState(() {
      _previewing = true;
      _preview = null;
      _previewError = null;
    });
    try {
      final preview = await widget.service.previewRule(_hostname.text);
      if (mounted) setState(() => _preview = preview);
    } catch (_) {
      if (mounted) {
        setState(
          () => _previewError =
              'Native rule evaluation failed. No decision is assumed.',
        );
      }
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: ListView(
              padding: const EdgeInsets.all(32),
              children: [
                Row(
                  children: [
                    const Icon(Icons.shield_outlined, size: 30),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Privacy Firewall',
                        style: TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _checking ? null : _refresh,
                      tooltip: 'Refresh native diagnostics',
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'macOS development foundation · Local processing · No telemetry',
                ),
                const SizedBox(height: 28),
                _panel(
                  color: const Color(0xFF0C1B18),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PROTECTION NOT ACTIVE',
                        style: TextStyle(
                          color: Color(0xFF9AF5C7),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 12),
                      Text(
                        'A transparent start.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 12),
                      Text(
                        'This build does not install or activate a network filter. The native rule engine is ready to test locally; system-wide collection is the next milestone.',
                        style: TextStyle(
                          color: Color(0xFFCBDCD4),
                          height: 1.5,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    _metric(
                      'CONNECTION ATTEMPTS',
                      'Unavailable',
                      'No live collector is integrated.',
                    ),
                    _metric(
                      'NATIVE RULES',
                      _readiness?.ruleCount.toString() ?? 'Unavailable',
                      'Synthetic test policy only; not a tracker list.',
                    ),
                    _metric(
                      'ACTIVITY HISTORY',
                      'Not recording',
                      'Rule previews stay in memory and never become events.',
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                _panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Native runtime',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_checking) const LinearProgressIndicator(),
                      if (_readinessError case final error?) Text(error),
                      if (_readiness case final readiness?) ...[
                        Text('macOS: ${readiness.operatingSystem}'),
                        const SizedBox(height: 6),
                        SelectableText('App: ${readiness.bundleIdentifier}'),
                        const SizedBox(height: 6),
                        Text(
                          readiness.extensionBundled
                              ? 'System-extension bundle found. Installation and activation are not checked by this foundation.'
                              : 'System-extension bundle: not present in this build.',
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Rule laboratory',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Evaluate a hostname using the Swift engine. No DNS query or network request is made, and nothing is blocked.',
                        style: TextStyle(height: 1.5),
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _hostname,
                        enabled: !_previewing,
                        autocorrect: false,
                        enableSuggestions: false,
                        maxLength: 253,
                        decoration: const InputDecoration(
                          labelText: 'Hostname',
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _previewRule(),
                        onChanged: (_) => setState(() {
                          _preview = null;
                          _previewError = null;
                        }),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children:
                            [
                                  'ads.example.com',
                                  'safe.example.com',
                                  'notexample.com',
                                ]
                                .map(
                                  (hostname) => ActionChip(
                                    label: Text(hostname),
                                    onPressed: _previewing
                                        ? null
                                        : () => setState(() {
                                            _hostname.text = hostname;
                                            _preview = null;
                                            _previewError = null;
                                          }),
                                  ),
                                )
                                .toList(),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _previewing ? null : _previewRule,
                        icon: const Icon(Icons.science_outlined),
                        label: Text(
                          _previewing ? 'Evaluating…' : 'Preview rule decision',
                        ),
                      ),
                      if (_previewError case final error?) ...[
                        const SizedBox(height: 16),
                        Text(error),
                      ],
                      if (_preview case final preview?) ...[
                        const SizedBox(height: 18),
                        Text(
                          preview.reason == 'invalidHostname'
                              ? 'Invalid hostname'
                              : preview.wouldBlock
                              ? 'Would block — preview only'
                              : 'Would allow — preview only',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(preview.explanation),
                        if (preview.ruleId case final ruleId?)
                          Text('Rule: $ruleId'),
                        const SizedBox(height: 8),
                        const Text(
                          'Not a connection attempt, tracker detection, or confirmed enforcement event.',
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Next milestone: signed network-extension spike',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                const Text(
                  'First observe permitted test traffic, then deny one controlled destination. Verify app attribution, reporting, recovery, and uninstall before building production statistics.',
                  style: TextStyle(height: 1.5),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Release roadmap: docs/macos-release-plan.md',
                  style: TextStyle(color: Color(0xFF49635B)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _metric(String label, String value, String detail) {
    return SizedBox(
      width: 320,
      child: _panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                letterSpacing: 1,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(detail, style: const TextStyle(height: 1.4)),
          ],
        ),
      ),
    );
  }

  Widget _panel({required Widget child, Color color = Colors.white}) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFDDE7E2)),
      ),
      child: child,
    );
  }
}
