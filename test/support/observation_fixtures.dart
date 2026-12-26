// Test-only data. Never imported by the application or native collector.
Map<String, Object?> observationFixture({
  bool running = false,
  bool sampled = false,
}) => {
  'schemaVersion': 1,
  'running': running,
  'mode': 'nettopSnapshot',
  'lastError': null,
  'lastSampleAt': sampled ? 1793750400.0 : null,
  'connections': sampled ? [connectionFixture()] : <Object?>[],
  'rules': [flagFixture()],
  'catalogVersion': 'test-only',
  'evictedRecords': 0,
  'observerEvictions': 0,
  'retentionSeconds': 21600.0,
  'capacity': 30000,
  'installationStatus': 'Test fixture: no observer',
  'extensionBundled': false,
  'lists': {
    'version': 1,
    'proCount': 3,
    'adguardCount': 2,
    'brokerCount': 0,
    'status': '',
    'settings': {
      'custom': false,
      'adguard': true,
      'pro': true,
      'analytics': true,
      'allow': [],
      'block': [],
    },
  },
};

Map<String, Object?> flagFixture() => {
  'id': 'test-rule',
  'kind': 'ip',
  'pattern': '192.0.2.1',
  'includesSubdomains': false,
  'name': 'Test endpoint',
  'category': 'User-defined',
  'reason': 'Synthetic test-only rule',
  'sourceURL': null,
  'origin': 'user',
};

Map<String, Object?> connectionFixture() => {
  'id': 'test-flow',
  'source': 'nettopSnapshot',
  'appName': 'Test application',
  'appIdentifier': 'test.application',
  'pid': 42,
  'remoteAddress': '192.0.2.1',
  'remotePort': 443,
  'hostname': null,
  'transport': 'tcp4',
  'state': 'Established',
  'firstSeen': 1793750400.0,
  'lastSeen': 1793750401.0,
  'flags': [flagFixture()],
};
