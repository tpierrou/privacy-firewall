import 'dart:convert';

import 'package:flutter/services.dart';
import '../../domain/activity/observation_snapshot.dart';

/// Native diagnostics and pure rule evaluation, not a live collection API.
class NativeDesktopService {
  const NativeDesktopService({
    MethodChannel channel = const MethodChannel('com.privacyfirewall/desktop'),
  }) : _channel = channel;

  final MethodChannel _channel;

  Future<ObservationSnapshot> getObservationSnapshot() async {
    final payload = await _channel.invokeMapMethod<String, Object?>(
      'getObservationSnapshot',
    );
    return ObservationSnapshot.fromMap(payload ?? const {});
  }

  Future<List<ObservedConnection>> getArchivedActivity() async {
    final json = await _channel.invokeMethod<String>('getArchivedActivity');
    final records = jsonDecode(json ?? 'null');
    if (records is! List ||
        records.length > ObservationSnapshot.maximumArchiveCapacity) {
      throw const FormatException('Invalid saved activity.');
    }
    return records
        .map(
          (row) =>
              ObservedConnection.fromMap(Map<String, Object?>.from(row as Map)),
        )
        .toList(growable: false);
  }

  Future<void> setActivityRecordLimits(ActivityRetentionLimits limits) =>
      _channel.invokeMethod<void>('setActivityRecordLimits', {
        'recent': limits.recent,
        'recentMinutes': limits.recentMinutes,
        'saved': limits.saved,
        'savedDays': limits.savedDays,
        'savedMiB': limits.savedMiB,
      });

  Future<void> saveLists(Map<String, Object> options) =>
      _channel.invokeMethod<void>('saveLists', options);
  Future<void> setAppBlock(AppBlock rule, {required bool enabled}) =>
      _channel.invokeMethod<void>('setAppBlock', {
        'app': rule.app,
        'destination': rule.destination,
        'enabled': enabled,
      });
  Future<void> checkLists() => _channel.invokeMethod<void>('checkLists');

  Future<void> startObservation(String mode) =>
      _channel.invokeMethod<void>('startObservation', {'mode': mode});
  Future<void> enableDNSBlocking({required bool recordActivity}) =>
      _channel.invokeMethod<void>('enableDNSBlocking', {
        'recordActivity': recordActivity,
      });
  Future<void> stopObservation() =>
      _channel.invokeMethod<void>('stopObservation');
  Future<void> clearObservationHistory() =>
      _channel.invokeMethod<void>('clearObservationHistory');
  Future<void> activateDomainObserver() =>
      _channel.invokeMethod<void>('activateDomainObserver');
  Future<void> disableDomainObserver() =>
      _channel.invokeMethod<void>('disableDomainObserver');
  Future<String?> addFlag({
    required String pattern,
    required String name,
    String category = 'User-defined',
  }) => _channel.invokeMethod<String>('addFlag', {
    'pattern': pattern,
    'name': name,
    'category': category,
  });
  Future<void> removeFlag(String id) =>
      _channel.invokeMethod<void>('removeFlag', {'id': id});

  Future<DesktopReadiness> getReadiness() async {
    final payload = await _channel.invokeMapMethod<String, Object?>(
      'getReadiness',
    );
    return DesktopReadiness.fromMap(payload ?? const {});
  }

  Future<RulePreview> previewRule(String hostname) async {
    final payload = await _channel.invokeMapMethod<String, Object?>(
      'previewRule',
      {'hostname': hostname},
    );
    return RulePreview.fromMap(payload ?? const {});
  }
}

class DesktopReadiness {
  const DesktopReadiness({
    required this.operatingSystem,
    required this.bundleIdentifier,
    required this.ruleCount,
    required this.extensionBundled,
  });

  factory DesktopReadiness.fromMap(Map<String, Object?> payload) {
    if (payload['schemaVersion'] != 1 ||
        payload['phase'] != 'foundation' ||
        payload['operatingSystem'] is! String ||
        payload['bundleIdentifier'] is! String ||
        payload['ruleCount'] is! int ||
        (payload['ruleCount'] as int) < 0 ||
        payload['extensionBundled'] is! bool) {
      throw const FormatException('Unsupported native readiness response.');
    }
    return DesktopReadiness(
      operatingSystem: payload['operatingSystem'] as String,
      bundleIdentifier: payload['bundleIdentifier'] as String,
      ruleCount: payload['ruleCount'] as int,
      extensionBundled: payload['extensionBundled'] as bool,
    );
  }

  final String operatingSystem;
  final String bundleIdentifier;
  final int ruleCount;

  /// Bundle presence is not proof of installation, approval, or active filtering.
  final bool extensionBundled;
}

class RulePreview {
  const RulePreview({
    required this.wouldBlock,
    required this.reason,
    required this.hostname,
    required this.ruleId,
  });

  factory RulePreview.fromMap(Map<String, Object?> payload) {
    if (payload['schemaVersion'] != 1 ||
        payload['enforced'] != false ||
        !const ['allow', 'block'].contains(payload['action']) ||
        !const [
          'matchedAllowRule',
          'matchedBlockRule',
          'noMatchingRule',
          'hostnameUnavailable',
          'invalidHostname',
        ].contains(payload['reason']) ||
        (payload['hostname'] != null && payload['hostname'] is! String) ||
        (payload['ruleID'] != null && payload['ruleID'] is! String)) {
      throw const FormatException('Unsupported native rule-preview response.');
    }
    return RulePreview(
      wouldBlock: payload['action'] == 'block',
      reason: payload['reason'] as String,
      hostname: payload['hostname'] as String?,
      ruleId: payload['ruleID'] as String?,
    );
  }

  final bool wouldBlock;
  final String reason;
  final String? hostname;
  final String? ruleId;

  String get explanation => switch (reason) {
    'matchedBlockRule' => 'Matches a synthetic block rule.',
    'matchedAllowRule' => 'An explicit exception takes priority over blocking.',
    'noMatchingRule' => 'No diagnostic rule matches this hostname.',
    'hostnameUnavailable' =>
      'No hostname is available; no destination is guessed.',
    _ => 'Enter a DNS hostname, not a URL or IP address.',
  };
}
