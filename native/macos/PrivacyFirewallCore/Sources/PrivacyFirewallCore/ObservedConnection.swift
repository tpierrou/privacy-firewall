import Foundation

public struct ObservedConnection: Codable, Equatable, Sendable {
  public var id: String
  public let source: String
  public let appName: String
  public let appIdentifier: String?
  public let pid: Int?
  public let remoteAddress: String
  public let remotePort: Int
  public let hostname: String?
  public let hostnameSource: String?
  public var aliasChain: [String]?
  public let possibleDNSHostname: String?
  public let transport: String
  public var bytesIn: Int?
  public var bytesOut: Int?
  public var appBlockMatch: Bool?
  public var state: String
  public var firstSeen: Double
  public var lastSeen: Double
  public var flags: [FlagRule]

  var isFlaggedOrBlocked: Bool {
    !flags.isEmpty || state == "Refused locally" || state == "Connection blocked locally"
  }

  public init(
    id: String, source: String, appName: String, appIdentifier: String? = nil,
    pid: Int? = nil, remoteAddress: String, remotePort: Int, hostname: String? = nil,
    transport: String, state: String, timestamp: Double = Date().timeIntervalSince1970,
    hostnameSource: String? = nil, possibleDNSHostname: String? = nil
  ) {
    self.id = id
    self.source = source
    self.appName = appName
    self.appIdentifier = appIdentifier
    self.pid = pid
    self.remoteAddress = remoteAddress
    self.remotePort = remotePort
    self.hostname = hostname.flatMap { try? Hostname($0).value }
    self.hostnameSource = hostnameSource
    self.possibleDNSHostname = possibleDNSHostname
    self.transport = transport
    self.state = state
    firstSeen = timestamp
    lastSeen = timestamp
    flags = []
  }
}

/// Bounded, session-only history. IDs represent observed flows/socket tuples,
/// never HTTP request counts. Repeated samples update a record, not a counter.
public struct ObservationHistory {
  public static let defaultCapacity = 30_000
  public static let maximumCapacity = 60_000
  public private(set) var capacity: Int
  public private(set) var retention: TimeInterval
  public private(set) var evictedRecords = 0
  private var records: [String: ObservedConnection] = [:]

  private var policy = DomainPolicy()
  private var registry = BrokerRegistry()

  mutating func configure(policy: DomainPolicy, registry: BrokerRegistry, rules: [FlagRule]) {
    self.policy = policy
    self.registry = registry
    reclassify(rules: rules)
  }

  private var classifiedRules: [FlagRule] = []

  public init(capacity: Int = Self.defaultCapacity, retention: TimeInterval = 6 * 60 * 60) {
    precondition(capacity > 0 && retention > 0)
    self.capacity = capacity
    self.retention = retention
  }

  @discardableResult
  public mutating func ingest(_ connections: [ObservedConnection], rules: [FlagRule], now: Double)
    -> [ObservedConnection]
  {
    var updated: [ObservedConnection] = []
    prune(now: now)
    if classifiedRules != rules { reclassify(rules: rules) }
    for var connection in connections where now - connection.lastSeen <= retention {
      let previous = records[connection.id]
      connection.firstSeen = previous?.firstSeen ?? connection.firstSeen
      if let previous, previous.source == connection.source,
        previous.state == connection.state, previous.aliasChain == connection.aliasChain,
        previous.hostname == connection.hostname, previous.remoteAddress == connection.remoteAddress
      {
        connection.flags = previous.flags
      } else {
        connection.flags = matchingRules(for: connection)
      }
      if connection.isFlaggedOrBlocked && previous != connection { updated.append(connection) }
      records[connection.id] = connection
    }
    enforceCapacity()
    return updated
  }

  mutating func applyLimits(capacity: Int, retention: TimeInterval, now: Double) {
    precondition(capacity > 0 && retention > 0)
    self.capacity = capacity
    self.retention = retention
    prune(now: now)
    enforceCapacity()
  }

  private mutating func enforceCapacity() {
    let excess = records.count - capacity
    guard excess > 0 else { return }
    for connection in values.prefix(excess) { records.removeValue(forKey: connection.id) }
    evictedRecords += excess
  }

  public mutating func reclassify(rules: [FlagRule]) {
    classifiedRules = rules
    for (id, var connection) in records {
      connection.flags = matchingRules(for: connection)
      records[id] = connection
    }
  }

  private func matchingRules(for connection: ObservedConnection) -> [FlagRule] {
    var matches = classifiedRules.filter {
      $0.matches(
        hostname: connection.hostname,
        ipAddress: connection.source == "dnsProxy" ? "" : connection.remoteAddress)
    }
    if let host = connection.hostname {
      if let broker = registry.evidence(for: host) { matches.append(broker) }
      let target = policy.blockedAlias(for: host, targets: connection.aliasChain ?? [])
      if let flag = policy.evidence(for: target ?? host) { matches.append(flag) }
      if let target, DNSBlockingPolicy.domains.contains(target) {
        matches += classifiedRules.filter {
          $0.origin == "providerDocumentation" && $0.pattern == target
        }
      }
    }
    return matches
  }

  public mutating func prune(now: Double) {
    let expired = records.compactMap { id, record in
      now - record.lastSeen > retention ? id : nil
    }
    for id in expired { records.removeValue(forKey: id) }
  }

  public var values: [ObservedConnection] {
    records.values.sorted { ($0.lastSeen, $0.id) < ($1.lastSeen, $1.id) }
  }
}

@objc public protocol ObservationXPC {
  func configurePolicy(
    _ settings: Data, signedIndex: Data, withReply reply: @escaping (Bool) -> Void)
  func updateAppBlocks(_ data: Data, withReply reply: @escaping (Bool) -> Void)
  func clearHistory(withReply reply: @escaping (Bool) -> Void)
  func renewBlockingLease(withReply reply: @escaping (Bool, Int, Bool) -> Void)
  func readDNSBlockingSnapshot(withReply reply: @escaping (Data?) -> Void)
  func readSnapshot(withReply reply: @escaping (Data?) -> Void)
}

public struct ObserverBatch: Codable {
  public var dnsRelayFailures: Int?
  public var dnsReady: Bool?
  public var socketsActive: Bool?
  public let schemaVersion: Int
  public let connections: [ObservedConnection]
  public let evictedRecords: Int

  public init(connections: [ObservedConnection], evictedRecords: Int) {
    schemaVersion = 1
    self.connections = connections
    self.evictedRecords = evictedRecords
  }
}
