import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/blocking/block_rule.dart';
import '../../domain/blocking/blocking_stats.dart';
import '../../domain/blocking/protection_status.dart';
import '../../domain/blocking/safari_rule_compiler.dart';
import 'filtering_service.dart';

class MethodChannelFilteringService implements FilteringService {
  MethodChannelFilteringService({
    MethodChannel? channel,
    SafariRuleCompiler compiler = const SafariRuleCompiler(),
  }) : _channel = channel ?? const MethodChannel(_channelName),
       _compiler = compiler;

  static const _channelName = 'com.privacyfirewall/filtering';
  final MethodChannel _channel;
  final SafariRuleCompiler _compiler;
  final StreamController<ProtectionStatus> _statusController =
      StreamController<ProtectionStatus>.broadcast();

  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<void> enable() => _openExtensionSettings();

  @override
  Future<void> disable() => _openExtensionSettings();

  Future<void> _openExtensionSettings() async {
    if (!_isIOS) return;
    await _channel.invokeMethod<void>('openExtensionSettings');
  }

  @override
  Future<ProtectionStatus> getStatus() async {
    if (!_isIOS) {
      return const ProtectionStatus.unsupported(
        'Android filtering is intentionally deferred until the iOS architecture is validated.',
      );
    }

    try {
      final payload = await _channel.invokeMapMethod<String, Object?>(
        'getStatus',
      );
      final status = _decodeStatus(payload ?? const {});
      _statusController.add(status);
      return status;
    } on PlatformException catch (error) {
      final status = ProtectionStatus(
        state: ProtectionState.error,
        scope: 'Safari only',
        detail: error.message ?? 'Could not read the content blocker state.',
      );
      _statusController.add(status);
      return status;
    }
  }

  @override
  Stream<ProtectionStatus> watchStatus() => _statusController.stream;

  @override
  Future<BlockingStats> getStats() async {
    return const BlockingStats.unavailable(
      'Safari content blockers do not reveal which requests matched. No count is fabricated.',
    );
  }

  @override
  Future<void> updateRules(Iterable<BlockRule> rules) async {
    if (!_isIOS) return;
    final json = _compiler.compile(rules: rules);
    await _channel.invokeMethod<void>('updateRules', {'json': json});
  }

  ProtectionStatus _decodeStatus(Map<String, Object?> payload) {
    final state = switch (payload['state']) {
      'enabled' => ProtectionState.enabled,
      'disabled' => ProtectionState.disabled,
      'unsupported' => ProtectionState.unsupported,
      _ => ProtectionState.error,
    };

    return ProtectionStatus(
      state: state,
      scope: payload['scope'] as String? ?? 'Safari only',
      detail: payload['detail'] as String? ?? 'Status unavailable.',
    );
  }
}
