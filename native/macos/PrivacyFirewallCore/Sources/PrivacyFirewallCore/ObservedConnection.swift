import Foundation

public struct ObservedConnection: Codable, Equatable, Sendable {
  public let id: String
  public let source: String
  public let appName: String
  public let appIdentifier: String?
  public let pid: Int?
  public let remoteAddress: String
  public let remotePort: Int
  public let hostname: String?
  public let hostnameSource: String?
  public let possibleDNSHostname: String?
  public let transport: String
  public let state: String
  public var firstSeen: Double
  public var lastSeen: Double
  public var flags: [FlagRule]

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
  public let capacity: Int
  public let retention: TimeInterval
  public private(set) var evictedRecords = 0
  private var records: [String: ObservedConnection] = [:]

  private var classifiedRules: [FlagRule] = []

  public init(capacity: Int = 1500, retention: TimeInterval = 1800) {
    precondition(capacity > 0 && retention > 0)
    self.capacity = capacity
    self.retention = retention
  }

  public mutating func ingest(_ connections: [ObservedConnection], rules: [FlagRule], now: Double) {
    records = records.filter { now - $0.value.lastSeen <= retention }
    if classifiedRules != rules { reclassify(rules: rules) }
    for var connection in connections where now - connection.lastSeen <= retention {
      let previous = records[connection.id]
      connection.firstSeen = previous?.firstSeen ?? connection.firstSeen
      if let previous, previous.source == connection.source,
        previous.hostname == connection.hostname, previous.remoteAddress == connection.remoteAddress
      {
        connection.flags = previous.flags
      } else {
        connection.flags = matchingRules(for: connection)
      }
      records[connection.id] = connection
    }
    if records.count > capacity {
      let excess = records.count - capacity
      for connection in values.prefix(excess) { records.removeValue(forKey: connection.id) }
      evictedRecords += excess
    }
  }

  public mutating func reclassify(rules: [FlagRule]) {
    classifiedRules = rules
    for (id, var connection) in records {
      connection.flags = matchingRules(for: connection)
      records[id] = connection
    }
  }

  private func matchingRules(for connection: ObservedConnection) -> [FlagRule] {
    classifiedRules.filter {
      $0.matches(
        hostname: connection.hostname,
        ipAddress: connection.source == "dnsProxy" ? "" : connection.remoteAddress)
    }
  }

  public mutating func prune(now: Double) {
    records = records.filter { now - $0.value.lastSeen <= retention }
  }

  public var values: [ObservedConnection] {
    records.values.sorted { ($0.lastSeen, $0.id) < ($1.lastSeen, $1.id) }
  }
}

@objc public protocol ObservationXPC {
  func clearHistory(withReply reply: @escaping (Bool) -> Void)
  func readDNSTrialSnapshot(withReply reply: @escaping (Data?) -> Void)
  func readSnapshot(withReply reply: @escaping (Data?) -> Void)
}

public struct ObserverBatch: Codable {
  public var dnsRelayFailures: Int?
  public var dnsReady: Bool?
  public let schemaVersion: Int
  public let connections: [ObservedConnection]
  public let evictedRecords: Int

  public init(connections: [ObservedConnection], evictedRecords: Int) {
    schemaVersion = 1
    self.connections = connections
    self.evictedRecords = evictedRecords
  }
}
