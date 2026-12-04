import 'observation_snapshot.dart';

enum RecordFilter {
  all('All records'),
  flagged('Flagged'),
  blocked('Blocked'),
  dns('DNS lookups'),
  connections('Connections');

  const RecordFilter(this.label);
  final String label;

  bool includes(ObservedConnection row) => switch (this) {
    RecordFilter.all => true,
    RecordFilter.flagged => row.isFlagged,
    RecordFilter.blocked => row.blocked,
    RecordFilter.dns => row.isDNS,
    RecordFilter.connections => !row.isDNS,
  };
}

extension RecordInsights on ObservedConnection {
  bool get blocked => refused || state == 'Connection blocked locally';
  bool get flaggedOrBlocked => isFlagged || blocked;
  String get processLabel => switch (applicationKey) {
    'com.google.Chrome.helper' => 'Google Chrome Helper',
    'com.apple.Safari' => 'Safari',
    'com.apple.dig' => 'DNS lookup tool (dig)',
    _ => appName,
  };
}

/// A service may have several matched hosts. Personal labels are kept separate
/// from catalog evidence, even when a user gives them the same name.
typedef ServiceKey = ({String name, String category, String origin});
ServiceKey serviceKey(EndpointFlag flag) =>
    (name: flag.name, category: flag.category, origin: flag.origin);

class SessionInsights {
  SessionInsights(List<ObservedConnection> records) {
    for (final row in records) {
      if (row.flaggedOrBlocked) {
        flaggedOrBlockedApps.putIfAbsent(row.applicationKey, () => []).add(row);
      }
      destinations.putIfAbsent(row.destination, () => []).add(row);
      for (final key in row.flags.map(serviceKey).toSet()) {
        services.putIfAbsent(key, () => []).add(row);
      }
    }
  }
  final flaggedOrBlockedApps = <String, List<ObservedConnection>>{};
  final services = <ServiceKey, List<ObservedConnection>>{};
  final destinations = <String, List<ObservedConnection>>{};
}

List<MapEntry<K, List<ObservedConnection>>> ranked<K>(
  Map<K, List<ObservedConnection>> groups,
  String Function(K) label,
) => groups.entries.toList()
  ..sort((a, b) {
    final count = b.value.length.compareTo(a.value.length);
    return count == 0 ? label(a.key).compareTo(label(b.key)) : count;
  });

class ActivityInterval {
  const ActivityInterval(this.start, this.end, {this.includeEnd = false});
  final bool includeEnd;
  final DateTime start, end;
  bool includes(ObservedConnection row) =>
      !row.lastSeen.isBefore(start) &&
      (row.lastSeen.isBefore(end) || (includeEnd && row.lastSeen == end));
}

/// Include the last sample instant. Adjacent bins never share a record.
List<ActivityInterval> timelineIntervals(
  DateTime anchor,
  int minutes,
  int bins,
) {
  final width = Duration(milliseconds: minutes * 60000 ~/ bins);
  return List.generate(
    bins,
    (i) => ActivityInterval(
      anchor.subtract(width * (bins - i)),
      anchor.subtract(width * (bins - i - 1)),
      includeEnd: i == bins - 1,
    ),
  );
}
