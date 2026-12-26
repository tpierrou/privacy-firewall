import Foundation

/// Metadata stays in bounded memory and is exposed only to the flow owner's UID.
/// The provider calls this with identities obtained from kernel audit tokens,
/// never identities supplied by a Flutter/XPC request.
public final class PerUserObservationBuffer {
  private let lock = NSLock()
  private let capacity: Int
  private var clients: [UInt32: Int] = [:]
  private var records: [(UInt32, ObservedConnection)] = []
  private struct Hint {
    let owner: Data
    let ip: String
    let hostname: String
    let expires: Double
  }
  private var hints: [UInt32: [Hint]] = [:]
  private var questions: [UInt32: [UUID: DNSAnswerHints]] = [:]
  private var clearedAt: [UInt32: Double] = [:]
  private var evictions: [UInt32: Int] = [:]

  public init(capacity: Int = 2000) {
    precondition(capacity > 0)
    self.capacity = capacity
  }

  public func hasSubscriber(uid: UInt32) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return clients[uid, default: 0] > 0
  }

  public func recordLoss(uid: UInt32) {
    lock.lock()
    defer { lock.unlock() }
    if clients[uid, default: 0] > 0 { evictions[uid, default: 0] += 1 }
  }

  public func register(uid: UInt32) {
    guard uid > 0 else { return }
    lock.lock()
    clients[uid, default: 0] += 1
    lock.unlock()
  }

  public func unregister(uid: UInt32) {
    lock.lock()
    defer { lock.unlock() }
    let remaining = max(0, (clients[uid] ?? 0) - 1)
    clients[uid] = remaining
    if remaining == 0 {
      clients.removeValue(forKey: uid)
      erase(uid)
      clearedAt.removeValue(forKey: uid)
    }
  }

  public func clear(uid: UInt32) {
    lock.withLock {
      erase(uid)
      if clients[uid] != nil { clearedAt[uid] = Date().timeIntervalSince1970 }
    }
  }

  private func erase(_ uid: UInt32) {
    records.removeAll { $0.0 == uid }
    hints.removeValue(forKey: uid)
    questions.removeValue(forKey: uid)
    evictions.removeValue(forKey: uid)
  }

  public func sent(_ message: Data, resolver: String, uid: UInt32, flow: UUID) {
    lock.withLock {
      guard clients[uid] != nil else { return }
      questions[uid, default: [:]][flow, default: DNSAnswerHints()].sent(
        message, resolver: resolver, now: ProcessInfo.processInfo.systemUptime)
    }
  }

  public func received(_ message: Data, resolver: String, owner: Data, flow: UUID) {
    guard let account = FlowAuditIdentity(token: owner) else { return }
    lock.withLock {
      guard
        let answers = questions[account.uid]?[flow]?.received(
          message, resolver: resolver, now: ProcessInfo.processInfo.systemUptime)
      else { return }
      storeHints(answers, uid: account.uid, owner: owner, now: Date().timeIntervalSince1970)
    }
  }

  public func closeFlow(_ flow: UUID, uid: UInt32) {
    lock.withLock { _ = questions[uid]?.removeValue(forKey: flow) }
  }

  public func recordAlias(uid: UInt32, recordID: String, targets: [String], refused: Bool) {
    lock.withLock {
      guard let index = records.lastIndex(where: { $0.0 == uid && $0.1.id == recordID }) else {
        return
      }
      records[index].1.aliasChain = targets
      if refused { records[index].1.state = "Refused locally" }
    }
  }

  /// Statistics and close reports carry cumulative totals. A late report
  /// cannot recreate a cleared, evicted or unsubscribed socket.
  public func report(uid: UInt32, id: String, received: Int, sent: Int, closed: Bool, now: Double) {
    lock.withLock {
      guard received >= 0, sent >= 0, clients[uid] != nil,
        let i = records.lastIndex(where: { $0.0 == uid && $0.1.id == id }),
        records[i].1.source == "networkExtension"
      else { return }
      var row = records[i].1
      guard row.state == "Connection observed" else { return }
      row.bytesIn = max(row.bytesIn ?? 0, received)
      row.bytesOut = max(row.bytesOut ?? 0, sent)
      if closed { row.state = "Connection closed" }
      row.lastSeen = max(row.lastSeen, now)
      records[i].1 = row
    }
  }

  public func append(_ connection: ObservedConnection, uid: UInt32) {
    lock.lock()
    defer { lock.unlock() }
    guard clients[uid, default: 0] > 0, connection.lastSeen >= (clearedAt[uid] ?? 0) else { return }
    records.removeAll { connection.lastSeen - $0.1.lastSeen > 1800 }
    if connection.hostnameSource == "TLS ClientHello",
      let index = records.lastIndex(where: { $0.0 == uid && $0.1.id == connection.id })
    {
      var enriched = connection
      let previous = records[index].1
      enriched.firstSeen = previous.firstSeen
      enriched.lastSeen = max(previous.lastSeen, enriched.lastSeen)
      enriched.bytesIn = previous.bytesIn
      enriched.bytesOut = previous.bytesOut
      if previous.state == "Connection closed" { enriched.state = previous.state }
      records[index] = (uid, enriched)
      return
    }
    if records.count >= capacity {
      let owner = records.removeFirst().0
      evictions[owner, default: 0] += 1
    }
    records.append((uid, connection))
  }

  public func remember(_ addresses: [DNSAnswerHints.Address], owner: Data, now: Double) {
    guard !addresses.isEmpty, let account = FlowAuditIdentity(token: owner) else { return }
    lock.withLock {
      storeHints(addresses, uid: account.uid, owner: owner, now: now)
    }
  }

  private func storeHints(
    _ addresses: [DNSAnswerHints.Address], uid: UInt32, owner: Data, now: Double
  ) {
    guard clients[uid] != nil else { return }
    var rows = (hints[uid] ?? []).filter { $0.expires > now }
    for address in addresses {
      guard let ip = canonicalIPAddress(address.ip) else { continue }
      rows.removeAll { $0.owner == owner && $0.ip == ip && $0.hostname == address.hostname }
      rows.append(
        Hint(
          owner: owner, ip: ip, hostname: address.hostname,
          expires: now + Double(address.ttl)))
    }
    hints[uid] = Array(rows.suffix(512))
  }

  public func possibleHostname(owner: Data, ip: String, now: Double) -> String? {
    guard let account = FlowAuditIdentity(token: owner) else { return nil }
    return lock.withLock {
      let rows = hints[account.uid] ?? []
      let names = Set(
        rows.lazy.filter { $0.owner == owner && $0.ip == ip && $0.expires > now }.map(\.hostname))
      return names.count == 1 ? names.first : nil
    }
  }

  public func snapshot(uid: UInt32, now: Double = Date().timeIntervalSince1970) -> ObserverBatch {
    lock.lock()
    defer { lock.unlock() }
    records.removeAll { now - $0.1.lastSeen > 1800 }
    return ObserverBatch(
      connections: records.filter { $0.0 == uid }.map(\.1), evictedRecords: evictions[uid] ?? 0)
  }
}

public struct FlowAuditIdentity {
  public let uid: UInt32
  public let pid: UInt32

  /// audit_token_t is eight native-endian uint32 values; euid is index 1 and
  /// pid is index 5 (Darwin bsm/audit.h). Reject absent/truncated tokens.
  public init?(token: Data?) {
    guard let token, token.count == 32 else { return nil }
    uid = token.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }
    pid = token.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 20, as: UInt32.self) }
  }
}
