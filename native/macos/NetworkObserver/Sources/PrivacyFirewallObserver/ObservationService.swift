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
  // A host can start a test at any time during a long observation session.
  // Renewing the heartbeat never extends the original two-minute window.
  private var trialLeases: [UUID: (end: DispatchTime, expires: DispatchTime)] = [:]

  private var failures = 0
  var relayFailures: Int { lock.withLock { failures } }
  func relayFailed() { lock.withLock { failures += 1 } }

  func dnsStarted() {
    lock.withLock {
      failures = 0
      dnsActive = true
      trialLeases.removeAll()
    }
  }
  func dnsStopped() {
    lock.withLock {
      dnsActive = false
      trialLeases.removeAll()
    }
  }

  func renew(_ id: UUID, blocking: Bool) -> Bool {
    lock.withLock {
      if dnsActive && blocking {
        let now = DispatchTime.now()
        let end = trialLeases[id]?.end ?? now + 120
        trialLeases[id] = (end, min(end, now + 8))
      } else {
        trialLeases.removeValue(forKey: id)
      }
      return dnsActive
    }
  }

  var blockingPermitted: Bool {
    lock.withLock {
      dnsActive && trialLeases.values.contains { $0.expires > .now() }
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
  private var registered = false
  private var closed = false

  init(uid: UInt32, buffer: PerUserObservationBuffer) {
    self.uid = uid
    self.buffer = buffer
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

  func readSnapshot(withReply reply: @escaping (Data?) -> Void) {
    snapshot(blocking: false, reply: reply)
  }

  func readDNSTrialSnapshot(withReply reply: @escaping (Data?) -> Void) {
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
    let dnsReady = ObservationService.shared.renew(id, blocking: blocking)
    lock.unlock()
    var batch = buffer.snapshot(uid: uid)
    batch.dnsReady = dnsReady
    batch.dnsRelayFailures = ObservationService.shared.relayFailures
    reply(try? JSONEncoder().encode(batch))
  }

  func close() {
    lock.lock()
    defer { lock.unlock() }
    guard !closed else { return }
    closed = true
    _ = ObservationService.shared.renew(id, blocking: false)
    if registered {
      buffer.unregister(uid: uid)
      registered = false
    }
  }
}
