import 'package:flutter/foundation.dart';

import '../../data/blocklists/poc_rules.dart';
import '../../domain/blocking/blocking_stats.dart';
import '../../domain/blocking/protection_status.dart';
import '../../platform/filtering/filtering_service.dart';

class DashboardController extends ChangeNotifier {
  DashboardController(this._filteringService);

  final FilteringService _filteringService;

  ProtectionStatus? status;
  BlockingStats? stats;
  bool isBusy = false;
  String? message;
  String? _updateError;

  Future<void> initialize() async {
    isBusy = true;
    notifyListeners();
    try {
      await _filteringService.updateRules(pocRules);
    } catch (error) {
      _updateError = 'Safari rule update failed. $error';
    }
    await refresh();
  }

  Future<void> refresh() async {
    isBusy = true;
    notifyListeners();
    status = await _filteringService.getStatus();
    if (_updateError case final error?) {
      status = ProtectionStatus(
        state: ProtectionState.error,
        scope: 'Safari only',
        detail: error,
      );
    }
    stats = await _filteringService.getStats();
    isBusy = false;
    notifyListeners();
  }

  Future<void> enable() => _openSettings(
    action: _filteringService.enable,
    prompt: 'Turn on Privacy Firewall in Safari Extensions, then return here.',
  );

  Future<void> disable() => _openSettings(
    action: _filteringService.disable,
    prompt: 'Turn off Privacy Firewall in Safari Extensions, then return here.',
  );

  Future<void> _openSettings({
    required Future<void> Function() action,
    required String prompt,
  }) async {
    message = null;
    isBusy = true;
    notifyListeners();
    try {
      await action();
      message = prompt;
    } catch (error) {
      message = 'Could not open Settings: $error';
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }
}
