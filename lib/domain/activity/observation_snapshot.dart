class EndpointFlag {
  const EndpointFlag({
    required this.id,
    required this.kind,
    required this.pattern,
    required this.includesSubdomains,
    required this.name,
    required this.category,
    required this.reason,
    required this.origin,
    this.sourceUrl,
  });

  factory EndpointFlag.fromMap(Map<String, Object?> map) {
    final kind = _string(map, 'kind');
    final origin = _string(map, 'origin');
    if (!['ip', 'domain'].contains(kind) ||
        !['user', 'providerDocumentation'].contains(origin) ||
        map['includesSubdomains'] is! bool) {
      throw const FormatException('Invalid flag rule.');
    }
    return EndpointFlag(
      id: _string(map, 'id'),
      kind: kind,
      pattern: _string(map, 'pattern'),
      includesSubdomains: map['includesSubdomains'] as bool,
      name: _string(map, 'name'),
      category: _string(map, 'category'),
      reason: _string(map, 'reason'),
      origin: origin,
      sourceUrl: _optionalString(map, 'sourceURL'),
    );
  }

  final String id, kind, pattern, name, category, reason, origin;
  final bool includesSubdomains;
  final String? sourceUrl;
  bool get isUserRule => origin == 'user';
}

class ObservedConnection {
  const ObservedConnection({
    required this.id,
    required this.source,
    required this.appName,
    required this.remoteAddress,
    required this.remotePort,
    required this.transport,
    required this.state,
    required this.firstSeen,
    required this.lastSeen,
    required this.flags,
    this.appIdentifier,
    this.pid,
    this.hostname,
    this.hostnameSource,
    this.possibleDNSHostname,
  });

  factory ObservedConnection.fromMap(Map<String, Object?> map) {
    final source = _string(map, 'source');
    final port = _int(map, 'remotePort');
    if (!['nettopSnapshot', 'networkExtension', 'dnsProxy'].contains(source) ||
        port < 1 ||
        port > 65535 ||
        (map['pid'] != null && map['pid'] is! int)) {
      throw const FormatException('Invalid observed connection.');
    }
    return ObservedConnection(
      id: _string(map, 'id'),
      source: source,
      appName: _string(map, 'appName'),
      appIdentifier: _optionalString(map, 'appIdentifier'),
      pid: map['pid'] as int?,
      remoteAddress: _string(map, 'remoteAddress'),
      remotePort: port,
      hostname: _optionalString(map, 'hostname'),
      hostnameSource: _optionalString(map, 'hostnameSource'),
      possibleDNSHostname: _optionalString(map, 'possibleDNSHostname'),
      transport: _string(map, 'transport'),
      state: _string(map, 'state'),
      firstSeen: _date(map['firstSeen']),
      lastSeen: _date(map['lastSeen']),
      flags: _maps(
        map['flags'],
      ).map(EndpointFlag.fromMap).toList(growable: false),
    );
  }

  final String id, source, appName, remoteAddress, transport, state;
  final String? appIdentifier, hostname, hostnameSource, possibleDNSHostname;
  bool get isDNS => source == 'dnsProxy';
  bool get refused => isDNS && state == 'Refused locally';
  final int? pid;
  final int remotePort;
  final DateTime firstSeen, lastSeen;
  final List<EndpointFlag> flags;
  bool get isFlagged => flags.isNotEmpty;
  String get destination =>
      hostname ??
      (remoteAddress.isEmpty ? 'Address unavailable' : remoteAddress);
  String get applicationKey => appIdentifier ?? appName;
}

typedef ActivityRetentionLimits = ({
  int recent,
  int recentMinutes,
  int saved,
  int savedDays,
  int savedMiB,
});

class ObservationSnapshot {
  static const defaultRecentMinutes = 360;
  static const defaultArchiveDays = 30;
  static const defaultArchiveMiB = 32;
  static const defaultRecentCapacity = 30000;
  static const maximumRecentCapacity = 60000;
  static const defaultArchiveCapacity = 10000;
  static const maximumArchiveCapacity = 30000;

  const ObservationSnapshot({
    required this.running,
    required this.mode,
    required this.connections,
    required this.rules,
    required this.catalogVersion,
    required this.evictedRecords,
    required this.observerEvictions,
    required this.retentionSeconds,
    required this.capacity,
    required this.installationStatus,
    required this.extensionBundled,
    this.archiveDays = defaultArchiveDays,
    this.archiveMiB = defaultArchiveMiB,
    this.archiveCapacity = defaultArchiveCapacity,
    this.archiveAvailable = false,
    this.dnsAvailable = false,
    this.dnsBusy = false,
    this.dnsNeedsCleanup = false,
    this.dnsReady = false,
    this.dnsStatus = '',
    this.dnsBlockingEnabled = false,
    this.blockOnly = false,
    this.lastError,
    this.lastSampleAt,
  });

  factory ObservationSnapshot.fromMap(Map<String, Object?> map) {
    if (map['schemaVersion'] != 1 ||
        map['running'] is! bool ||
        map['extensionBundled'] is! bool ||
        !['nettopSnapshot', 'networkExtension'].contains(map['mode'])) {
      throw const FormatException('Unsupported observation snapshot.');
    }
    final records = _maps(map['connections']);
    final rules = _maps(map['rules']);
    final capacity = _int(map, 'capacity');
    final archiveCapacity = map.containsKey('archiveCapacity')
        ? _int(map, 'archiveCapacity')
        : defaultArchiveCapacity;
    final archiveDays = map.containsKey('archiveDays')
        ? _int(map, 'archiveDays')
        : defaultArchiveDays;
    final archiveMiB = map.containsKey('archiveMiB')
        ? _int(map, 'archiveMiB')
        : defaultArchiveMiB;
    if (archiveDays < 1 ||
        archiveDays > 90 ||
        archiveMiB < 8 ||
        archiveMiB > 128 ||
        capacity < 1 ||
        capacity > maximumRecentCapacity ||
        archiveCapacity < 1 ||
        archiveCapacity > maximumArchiveCapacity ||
        records.length > capacity ||
        rules.length > 1005) {
      throw const FormatException(
        'Observation snapshot exceeds supported limits.',
      );
    }
    final counters = ['evictedRecords', 'observerEvictions', 'capacity'];
    if (counters.any((key) => _int(map, key) < 0) ||
        map['retentionSeconds'] is! num ||
        !(map['retentionSeconds'] as num).isFinite ||
        (map['retentionSeconds'] as num) <= 0) {
      throw const FormatException('Invalid observation counters.');
    }
    return ObservationSnapshot(
      running: map['running'] as bool,
      mode: map['mode'] as String,
      connections: records
          .map(ObservedConnection.fromMap)
          .toList(growable: false),
      rules: rules.map(EndpointFlag.fromMap).toList(growable: false),
      catalogVersion: _string(map, 'catalogVersion'),
      evictedRecords: _int(map, 'evictedRecords'),
      observerEvictions: _int(map, 'observerEvictions'),
      capacity: capacity,
      retentionSeconds: (map['retentionSeconds'] as num).toDouble(),
      installationStatus: _string(map, 'installationStatus'),
      extensionBundled: map['extensionBundled'] as bool,
      archiveCapacity: archiveCapacity,
      archiveDays: archiveDays,
      archiveMiB: archiveMiB,
      archiveAvailable: map['archiveAvailable'] == true,
      dnsAvailable: map['dnsAvailable'] == true,
      dnsBusy: map['dnsBusy'] == true,
      dnsNeedsCleanup: map['dnsNeedsCleanup'] == true,
      dnsReady: map['dnsReady'] == true,
      dnsStatus: _optionalString(map, 'dnsStatus') ?? '',
      dnsBlockingEnabled: map['dnsBlockingEnabled'] == true,
      blockOnly: map['blockOnly'] == true,
      lastError: _optionalString(map, 'lastError'),
      lastSampleAt: map['lastSampleAt'] == null
          ? null
          : _date(map['lastSampleAt']),
    );
  }

  final int archiveCapacity, archiveDays, archiveMiB;
  final bool archiveAvailable;
  final bool running,
      extensionBundled,
      dnsAvailable,
      dnsBusy,
      dnsReady,
      dnsNeedsCleanup;
  final bool dnsBlockingEnabled, blockOnly;
  bool get canStop =>
      running || dnsBusy || dnsNeedsCleanup || dnsBlockingEnabled;
  bool get needsDNSRetry => dnsNeedsCleanup && !running && !dnsBusy;
  final String dnsStatus;
  final String mode, catalogVersion, installationStatus;
  final String? lastError;
  final DateTime? lastSampleAt;
  final List<ObservedConnection> connections;
  final List<EndpointFlag> rules;
  final int evictedRecords, observerEvictions, capacity;
  final double retentionSeconds;

  ActivityRetentionLimits get activityLimits => (
    recent: capacity,
    recentMinutes: retentionSeconds ~/ 60,
    saved: archiveCapacity,
    savedDays: archiveDays,
    savedMiB: archiveMiB,
  );

  bool get hasSample => lastSampleAt != null;
  List<ObservedConnection> get flagged =>
      connections.where((row) => row.isFlagged).toList(growable: false);
  int get knownHostnames =>
      connections.where((row) => row.hostname != null).length;
  Map<String, List<ObservedConnection>> get applications {
    final groups = <String, List<ObservedConnection>>{};
    for (final connection in connections) {
      groups.putIfAbsent(connection.applicationKey, () => []).add(connection);
    }
    return groups;
  }
}

String _string(Map<String, Object?> map, String key) {
  if (map[key] is! String) throw FormatException('Missing string: $key');
  return map[key] as String;
}

String? _optionalString(Map<String, Object?> map, String key) {
  if (map[key] == null) return null;
  return _string(map, key);
}

int _int(Map<String, Object?> map, String key) {
  if (map[key] is! int) throw FormatException('Missing integer: $key');
  return map[key] as int;
}

DateTime _date(Object? value) {
  if (value is! num || !value.isFinite || value < 0 || value > 4102444800) {
    throw const FormatException('Invalid observation timestamp.');
  }
  return DateTime.fromMillisecondsSinceEpoch((value * 1000).round());
}

List<Map<String, Object?>> _maps(Object? value) {
  if (value is! List ||
      value.any(
        (entry) => entry is! Map || entry.keys.any((key) => key is! String),
      )) {
    throw const FormatException('Invalid observation array.');
  }
  return value
      .map((entry) => Map<String, Object?>.from(entry as Map))
      .toList(growable: false);
}
