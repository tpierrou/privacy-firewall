import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../domain/activity/observation_snapshot.dart';
import '../../platform/desktop/native_desktop_service.dart';

class ActivityController extends ChangeNotifier {
  ActivityController(this.service);
  final NativeDesktopService service;
  ObservationSnapshot? snapshot;
  String? message;
  String? readError;
  List<ObservedConnection> archivedRecords = const [];
  bool viewingArchive = false;
  bool loadingArchive = false;
  String? archiveError;
  int _archiveRequest = 0;
  bool busy = false;
  bool _refreshing = false;
  bool _disposed = false;
  int _generation = 0;
  Timer? _timer;

  Future<void> initialize() async {
    await refresh();
    if (_disposed) return;
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (snapshot?.running == true ||
          snapshot?.extensionBundled == true ||
          snapshot?.connections.isNotEmpty == true) {
        unawaited(refresh());
      }
    });
  }

  Future<void> refresh() async {
    if (_disposed || _refreshing || busy) return;
    _refreshing = true;
    final generation = _generation;
    try {
      final value = await service.getObservationSnapshot();
      if (!_disposed && generation == _generation) {
        snapshot = value;
        readError = null;
      }
    } catch (_) {
      if (!_disposed && generation == _generation) {
        readError =
            'Couldn’t refresh activity. Displayed records may be out of date.';
      }
    } finally {
      _refreshing = false;
      if (!_disposed) {
        notifyListeners();
        if (generation != _generation && !busy) unawaited(refresh());
      }
    }
  }

  void selectHistory(bool archive) {
    viewingArchive = archive;
    if (archive) {
      refreshArchive();
    } else {
      _archiveRequest++;
      archivedRecords = const [];
      archiveError = null;
      loadingArchive = false;
      notifyListeners();
    }
  }

  Future<void> refreshArchive() async {
    if (_disposed || !viewingArchive) return;
    final request = ++_archiveRequest;
    loadingArchive = true;
    archiveError = null;
    notifyListeners();
    try {
      final rows = await service.getArchivedActivity();
      if (!_disposed && request == _archiveRequest) archivedRecords = rows;
    } catch (_) {
      if (!_disposed && request == _archiveRequest) {
        archiveError = 'Could not load saved flagged activity.';
      }
    } finally {
      if (!_disposed && request == _archiveRequest) {
        loadingArchive = false;
        notifyListeners();
      }
    }
  }

  Future<void> saveLists(Map<String, Object> options) =>
      _execute(() => service.saveLists(options));
  Future<void> setAppBlock(AppBlock rule, {required bool enabled}) =>
      _execute(() => service.setAppBlock(rule, enabled: enabled));
  Future<void> checkLists() => _execute(service.checkLists);
  Future<void> start(String mode) =>
      _execute(() => service.startObservation(mode));
  Future<void> enableDNSBlocking({required bool recordActivity}) =>
      _execute(() => service.enableDNSBlocking(recordActivity: recordActivity));
  Future<void> stop() => _execute(service.stopObservation);
  Future<void> clear() => _execute(() async {
    _archiveRequest++;
    archivedRecords = const [];
    loadingArchive = false;
    try {
      await service.clearObservationHistory();
    } finally {
      if (viewingArchive) await refreshArchive();
    }
  });
  Future<void> updateActivityLimits(ActivityRetentionLimits limits) =>
      _execute(() async {
        await service.setActivityRecordLimits(limits);
        _archiveRequest++;
        archivedRecords = const [];
        loadingArchive = false;
        if (viewingArchive) await refreshArchive();
      });
  Future<void> activate() => _execute(service.activateDomainObserver);
  Future<void> disableObserver() => _execute(service.disableDomainObserver);
  Future<void> addFlag(
    String pattern,
    String name, {
    String category = 'User-defined',
  }) => _execute(() async {
    await service.addFlag(pattern: pattern, name: name, category: category);
  });
  Future<void> removeFlag(String id) => _execute(() => service.removeFlag(id));

  Future<void> _execute(Future<void> Function() operation) async {
    if (busy || _disposed) return;
    _generation++;
    busy = true;
    message = null;
    notifyListeners();
    try {
      await operation();
    } on PlatformException catch (error) {
      if (!_disposed) message = error.message ?? 'The native operation failed.';
    } catch (_) {
      if (!_disposed) {
        message =
            'Couldn’t complete that action. Check your settings and try again.';
      }
    } finally {
      busy = false;
      if (!_disposed) {
        // An older read can still be in flight. Its generation is invalidated;
        // the next poll will reconcile if this immediate refresh is skipped.
        await refresh();
        if (!_disposed) notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
    // The native session has an explicit Stop control and is also stopped when
    // the Mac app terminates. Widget disposal alone does not change OS settings.
    super.dispose();
  }
}
