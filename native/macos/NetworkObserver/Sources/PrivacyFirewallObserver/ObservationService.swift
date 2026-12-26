import Foundation
import PrivacyFirewallCore

/// Both providers share a system-extension process and one authenticated Mach service.
final class ObservationService: NSObject, NSXPCListenerDelegate {
  static let shared = ObservationService()
  let buffer = PerUserObservationBuffer()
  private let lock = NSLock()
  private var providers = 0
  private var listener: NSXPCListener?

  private var dnsActive = false
  private var socketsActive = false
  var filteringSockets: Bool { lock.withLock { socketsActive } }
  func setFilteringSockets(_ active: Bool) { lock.withLock { socketsActive = active } }

  func update(_ id: UUID, blocks: AppBlocks) -> Bool {
    lock.withLock {
      guard policies[id] != nil else { return false }
      policies[id]?.appBlocks = blocks
      return true
    }
  }
  // Loss of the host heartbeat stops enforcement automatically.
  private var lease: (id: UUID, uid: UInt32, expires: DispatchTime)?

  private var policies: [UUID: DomainPolicy] = [:]

  func configure(_ id: UUID, policy: DomainPolicy?) {
    lock.withLock { policies[id] = policy }
  }

  /// DNS has one system-wide owner. Socket filtering is scoped to its UID.
  func blockingPolicy(for uid: UInt32? = nil, at now: DispatchTime = .now()) -> DomainPolicy? {
    lock.withLock {
      guard dnsActive, let lease, lease.expires > now, uid == nil || uid == lease.uid else {
        return nil
      }
      return policies[lease.id]
    }
  }

  private var failures = 0
  var relayFailures: Int { lock.withLock { failures } }
  func relayFailed() { lock.withLock { failures += 1 } }

  func dnsStarted() {
    lock.withLock {
      failures = 0
      dnsActive = true
      lease = nil
    }
  }
  func dnsStopped() {
    lock.withLock {
      dnsActive = false
      lease = nil
    }
  }

  func renew(_ id: UUID, uid: UInt32, blocking: Bool, now: DispatchTime = .now()) -> Bool {
    lock.withLock {
      if dnsActive && blocking {
        // Do not alternate two users' system-wide rules on every heartbeat.
        guard policies[id] != nil else { return false }
        if let lease, lease.id != id, lease.expires > now { return false }
        lease = (id, uid, now + 8)
      } else if lease?.id == id {
        lease = nil
      }
      return dnsActive
    }
  }

  func start() throws {
    lock.lock()
    defer { lock.unlock() }
    if listener == nil {
      guard ObserverConfiguration.signingTeam() != nil,
        let settings = Bundle.main.object(forInfoDictionaryKey: "NetworkExtension")
          as? [String: Any],
        let name = settings["NEMachServiceName"] as? String
      else { throw CocoaError(.executableLoad) }
      let listener = NSXPCListener(machServiceName: name)
      listener.delegate = self
      listener.resume()
      self.listener = listener
    }
    providers += 1
  }

  func stop() {
    lock.lock()
    defer { lock.unlock() }
    providers = max(0, providers - 1)
    if providers == 0 {
      listener?.invalidate()
      listener = nil
    }
  }

  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection)
    -> Bool
  {
    guard let team = ObserverConfiguration.signingTeam(), connection.effectiveUserIdentifier > 0
    else { return false }
    connection.setCodeSigningRequirement(
      ObserverConfiguration.requirement(
        identifier: ObserverConfiguration.hostIdentifier, team: team))
    let endpoint = ClientEndpoint(uid: connection.effectiveUserIdentifier, buffer: buffer)
    connection.exportedInterface = NSXPCInterface(with: ObservationXPC.self)
    connection.exportedObject = endpoint
    connection.invalidationHandler = { endpoint.close() }
    connection.interruptionHandler = { endpoint.close() }
    connection.resume()
    return true
  }
}

final class ClientEndpoint: NSObject, ObservationXPC {
  private let uid: UInt32
  private let buffer: PerUserObservationBuffer
  private let lock = NSLock()
  private let id = UUID()
  private let publicKey: Data?
  private var registered = false
  private var closed = false

  init(uid: UInt32, buffer: PerUserObservationBuffer, publicKey: Data? = nil) {
    self.publicKey =
      publicKey
      ?? Bundle.main.url(forResource: "public", withExtension: "key").flatMap {
        try? Data(contentsOf: $0)
      }
    self.uid = uid
    self.buffer = buffer
  }

  func configurePolicy(
    _ settings: Data, signedIndex: Data, withReply reply: @escaping (Bool) -> Void
  ) {
    do {
      guard settings.count <= 512_000, let key = publicKey else { throw ListError.invalidSettings }
      let index = try DomainIndex(signed: signedIndex, key: key)
      let options = try JSONDecoder().decode(ListSettings.self, from: settings).validated()
      let policy = DomainPolicy(index: index, settings: options)
      let accepted = lock.withLock {
        guard !closed else { return false }
        ObservationService.shared.configure(id, policy: policy)
        return true
      }
      reply(accepted)
    } catch { reply(false) }
  }

  func updateAppBlocks(_ data: Data, withReply reply: @escaping (Bool) -> Void) {
    guard let blocks = try? AppBlocks(data: data) else {
      reply(false)
      return
    }
    reply(lock.withLock { !closed && ObservationService.shared.update(id, blocks: blocks) })
  }

  func clearHistory(withReply reply: @escaping (Bool) -> Void) {
    lock.withLock {
      guard !closed else {
        reply(false)
        return
      }
      buffer.clear(uid: uid)
      reply(true)
    }
  }

  func renewBlockingLease(withReply reply: @escaping (Bool, Int, Bool) -> Void) {
    let service = ObservationService.shared
    let ready = lock.withLock {
      guard !closed else { return false }
      if registered {
        buffer.unregister(uid: uid)
        registered = false
      }
      return service.renew(id, uid: uid, blocking: true)
    }
    reply(ready, service.relayFailures, service.filteringSockets)
  }

  func readSnapshot(withReply reply: @escaping (Data?) -> Void) {
    snapshot(blocking: false, reply: reply)
  }

  func readDNSBlockingSnapshot(withReply reply: @escaping (Data?) -> Void) {
    snapshot(blocking: true, reply: reply)
  }

  private func snapshot(blocking: Bool, reply: (Data?) -> Void) {
    lock.lock()
    guard !closed else {
      lock.unlock()
      reply(nil)
      return
    }
    if !registered {
      buffer.register(uid: uid)
      registered = true
    }
    let dnsReady = ObservationService.shared.renew(id, uid: uid, blocking: blocking)
    lock.unlock()
    var batch = buffer.snapshot(uid: uid)
    batch.dnsReady = dnsReady
    batch.socketsActive = ObservationService.shared.filteringSockets
    batch.dnsRelayFailures = ObservationService.shared.relayFailures
    reply(try? JSONEncoder().encode(batch))
  }

  func close() {
    lock.lock()
    defer { lock.unlock() }
    guard !closed else { return }
    closed = true
    ObservationService.shared.configure(id, policy: nil)
    _ = ObservationService.shared.renew(id, uid: uid, blocking: false)
    if registered {
      buffer.unregister(uid: uid)
      registered = false
    }
  }
}
