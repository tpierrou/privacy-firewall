import 'package:flutter/material.dart';

import '../../domain/blocking/protection_status.dart';
import '../../platform/filtering/filtering_service.dart';
import 'dashboard_controller.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.filteringService});

  final FilteringService filteringService;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  late final DashboardController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = DashboardController(widget.filteringService)
      ..addListener(_onChanged)
      ..initialize();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller.refresh();
    }
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller
      ..removeListener(_onChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = _controller.status;
    final enabled = status?.isEnabled ?? false;
    final stateColor = enabled
        ? const Color(0xFF13795B)
        : const Color(0xFF775A16);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _controller.refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 40),
            children: [
              const Text(
                'PRIVACY FIREWALL',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.2,
                  color: Color(0xFF49635B),
                ),
              ),
              const SizedBox(height: 36),
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: const Color(0xFFDDE7E2)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: stateColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _statusLabel(status?.state),
                          style: TextStyle(
                            color: stateColor,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Text(
                      enabled ? 'Protection ON' : 'Protection needs attention',
                      style: const TextStyle(
                        fontSize: 34,
                        height: 1.05,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.1,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      status?.detail ??
                          'Checking Safari content blocker status…',
                      style: const TextStyle(
                        fontSize: 16,
                        height: 1.45,
                        color: Color(0xFF49635B),
                      ),
                    ),
                    const SizedBox(height: 22),
                    _ScopeChip(label: status?.scope ?? 'Safari only'),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: const Color(0xFF0C1B18),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'BLOCKED TODAY',
                            style: TextStyle(
                              color: Color(0xFF9EB5AD),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.6,
                            ),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Not available',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _showStatsExplanation(context),
                      color: const Color(0xFF9AF5C7),
                      icon: const Icon(Icons.info_outline_rounded),
                      tooltip: 'Why no count?',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: _controller.isBusy ? null : _controller.enable,
                icon: const Icon(Icons.shield_outlined),
                label: const Text('Enable in Safari Settings'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _controller.isBusy ? null : _controller.disable,
                icon: const Icon(Icons.shield_moon_outlined),
                label: const Text('Disable in Safari Settings'),
              ),
              if (_controller.isBusy) ...[
                const SizedBox(height: 20),
                const LinearProgressIndicator(minHeight: 2),
              ],
              if (_controller.message case final message?) ...[
                const SizedBox(height: 18),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF49635B)),
                ),
              ],
              const SizedBox(height: 34),
              const Text(
                'Technical proof of concept',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'This build uses Apple’s declarative Safari content blocker. It does not inspect traffic, upload browsing history, run a VPN, or claim system-wide coverage.',
                style: TextStyle(color: Color(0xFF49635B), height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _statusLabel(ProtectionState? state) => switch (state) {
    ProtectionState.enabled => 'ACTIVE',
    ProtectionState.disabled => 'INACTIVE',
    ProtectionState.unsupported => 'UNSUPPORTED',
    ProtectionState.error => 'STATUS ERROR',
    null => 'CHECKING',
  };

  void _showStatsExplanation(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 36),
        child: Text(
          _controller.stats?.explanation ??
              'The selected filtering API does not expose match events.',
          style: const TextStyle(fontSize: 17, height: 1.5),
        ),
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFE8F1ED),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Text(
          label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
