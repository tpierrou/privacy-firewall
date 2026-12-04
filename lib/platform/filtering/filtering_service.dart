import '../../domain/blocking/block_rule.dart';
import '../../domain/blocking/blocking_stats.dart';
import '../../domain/blocking/protection_status.dart';

abstract interface class FilteringService {
  Future<void> enable();

  Future<void> disable();

  Future<ProtectionStatus> getStatus();

  Stream<ProtectionStatus> watchStatus();

  Future<BlockingStats> getStats();

  Future<void> updateRules(Iterable<BlockRule> rules);
}
