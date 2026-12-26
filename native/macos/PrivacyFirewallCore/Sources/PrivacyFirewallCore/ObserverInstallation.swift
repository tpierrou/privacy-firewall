import Foundation
import NetworkExtension
import Security
import SystemExtensions

public enum ObserverConfiguration {
  public static let bundleIdentifier = "com.privacyfirewall.privacyFirewall.macOS.Observer"
  public static let hostIdentifier = "com.privacyfirewall.privacyFirewall.macOS"

  public static func signingTeam() -> String? {
    var code: SecCode?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
    var staticCode: SecStaticCode?
    guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
      return nil
    }
    var information: CFDictionary?
    guard
      SecCodeCopySigningInformation(
        staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
      let team = (information as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
      team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil
    else { return nil }
    return team
  }

  public static func requirement(identifier: String, team: String) -> String {
    "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
  }
}

/// Called only by an explicit user action. Normal macOS approval is required;
/// no privilege escalation, SIP changes, or replacement of another filter.
public final class ObserverInstallation: NSObject, OSSystemExtensionRequestDelegate {
  private let lock = NSLock()
  private var message = ""
  private var configured: Bool?
  public var filterConfigured: Bool? { lock.withLock { configured } }

  /// A saved configuration and a running filter are separate states.
  public func readFilterConfiguration() {
    let manager = NEFilterManager.shared()
    manager.loadFromPreferences { [weak self] error in
      guard let self, error == nil else { return }
      let ours =
        manager.providerConfiguration?.filterDataProviderBundleIdentifier
        == ObserverConfiguration.bundleIdentifier
      self.lock.withLock { self.configured = ours && manager.isEnabled }
    }
  }
  private var request: OSSystemExtensionRequest?
  private var afterActivation: ((Bool) -> Void)?

  public var status: String {
    lock.lock()
    defer { lock.unlock() }
    return message
  }

  public func activate(afterApproval: ((Bool) -> Void)? = nil) throws {
    guard request == nil else { throw InstallationError.activationPending }
    let extensionURL = Bundle.main.bundleURL.appendingPathComponent(
      "Contents/Library/SystemExtensions/\(ObserverConfiguration.bundleIdentifier).systemextension")
    guard FileManager.default.fileExists(atPath: extensionURL.path),
      ObserverConfiguration.signingTeam() != nil
    else { throw InstallationError.signedBuildRequired }
    afterActivation = afterApproval
    setStatus("Requesting macOS approval for the network extension.")
    let request = OSSystemExtensionRequest.activationRequest(
      forExtensionWithIdentifier: ObserverConfiguration.bundleIdentifier, queue: .main)
    request.delegate = self
    self.request = request
    OSSystemExtensionManager.shared.submitRequest(request)
  }

  public func disable() {
    NEFilterManager.shared().loadFromPreferences { error in
      guard error == nil else {
        self.setStatus("Couldn’t read filter settings. Check System Settings.")
        return
      }
      guard
        NEFilterManager.shared().providerConfiguration?.filterDataProviderBundleIdentifier
          == ObserverConfiguration.bundleIdentifier
      else {
        self.setStatus("Privacy Firewall’s connection filter is off.", configured: false)
        return
      }
      NEFilterManager.shared().isEnabled = false
      NEFilterManager.shared().saveToPreferences { [weak self] error in
        self?.setStatus(
          error == nil
            ? "Connection filter disabled."
            : "Couldn’t disable the filter. Check System Settings.",
          configured: error == nil ? false : nil)
      }
    }
  }

  public func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
    setStatus("Approval required in System Settings. No approval is accepted automatically.")
  }

  public func request(
    _ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result
  ) {
    self.request = nil
    let completion = afterActivation
    afterActivation = nil
    if result == .willCompleteAfterReboot {
      completion?(false)
      setStatus("macOS requires a restart to finish extension installation.")
      return
    }
    if let completion {
      setStatus("")
      completion(true)
    } else {
      configure()
    }
  }

  public func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
    self.request = nil
    let completion = afterActivation
    afterActivation = nil
    completion?(false)
    let failure = error as NSError
    setStatus(
      "Extension activation failed (\(failure.domain), code \(failure.code)). \(failure.localizedDescription)"
    )
  }

  public func request(
    _ request: OSSystemExtensionRequest,
    actionForReplacingExtension existing: OSSystemExtensionProperties,
    withExtension ext: OSSystemExtensionProperties
  ) -> OSSystemExtensionRequest.ReplacementAction { .replace }

  private func configure() {
    let manager = NEFilterManager.shared()
    manager.loadFromPreferences { [weak self] error in
      guard error == nil else {
        self?.setStatus("Could not load filter preferences.")
        return
      }
      if manager.isEnabled,
        let existing = manager.providerConfiguration?.filterDataProviderBundleIdentifier,
        existing != ObserverConfiguration.bundleIdentifier
      {
        self?.setStatus("Another provider is configured. Its settings were not replaced.")
        return
      }
      let configuration = NEFilterProviderConfiguration()
      configuration.filterSockets = true
      configuration.filterDataProviderBundleIdentifier = ObserverConfiguration.bundleIdentifier
      manager.providerConfiguration = configuration
      manager.localizedDescription = "Privacy Firewall connection observer"
      manager.isEnabled = true
      manager.saveToPreferences { error in
        self?.setStatus(
          error == nil
            ? "Filter saved. Start observation to check it."
            : "Couldn’t save the filter. Check System Settings.",
          configured: error == nil ? true : nil)
      }
    }
  }

  private func setStatus(_ value: String, configured: Bool? = nil) {
    lock.lock()
    if let configured { self.configured = configured }
    message = value
    lock.unlock()
  }
  public enum InstallationError: Error { case signedBuildRequired, activationPending }
}

/// Long-lived, mutually code-signature-pinned connection. A running/approved
/// configuration alone is never reported as a healthy live collector.
public final class ObserverClient {
  private var connection: NSXPCConnection?
  private var sentRules: [AppBlock] = []

  public init() {}

  public func fetch(
    mode: DNSProxySession.Mode, policy: DomainPolicy, appBlocks: [AppBlock],
    completion: @escaping (ObserverBatch?) -> Void
  ) {
    guard let team = ObserverConfiguration.signingTeam() else {
      completion(nil)
      return
    }
    let needsPolicy = connection == nil
    if needsPolicy {
      let connection = NSXPCConnection(
        machServiceName: "\(team).\(ObserverConfiguration.bundleIdentifier)", options: [])
      connection.remoteObjectInterface = NSXPCInterface(with: ObservationXPC.self)
      connection.setCodeSigningRequirement(
        ObserverConfiguration.requirement(
          identifier: ObserverConfiguration.bundleIdentifier, team: team))
      connection.resume()
      self.connection = connection
    }
    // An XPC call can hang if its peer never replies. Exactly one callback wins.
    let gate = ReplyGate(completion)
    DispatchQueue.global().asyncAfter(deadline: .now() + 4) { gate.finish(nil) }
    guard
      let remote = connection?.remoteObjectProxyWithErrorHandler({ _ in gate.finish(nil) })
        as? ObservationXPC
    else {
      gate.finish(nil)
      return
    }
    // A failed exchange closes the client and resets sentRules before retry.
    let changed = sentRules != appBlocks
    sentRules = appBlocks
    func readAfterUpdate() {
      if changed {
        guard let data = try? JSONEncoder().encode(appBlocks) else {
          gate.finish(nil)
          return
        }
        remote.updateAppBlocks(data) { accepted in
          if accepted { Self.read(remote, mode: mode, gate: gate) } else { gate.finish(nil) }
        }
      } else {
        Self.read(remote, mode: mode, gate: gate)
      }
    }
    if needsPolicy {
      guard let settings = try? JSONEncoder().encode(policy.settings) else {
        gate.finish(nil)
        return
      }
      remote.configurePolicy(settings, signedIndex: policy.index?.signedData ?? Data()) {
        accepted in
        if accepted { readAfterUpdate() } else { gate.finish(nil) }
      }
    } else {
      readAfterUpdate()
    }
  }

  private static func read(
    _ remote: ObservationXPC, mode: DNSProxySession.Mode, gate: ReplyGate<ObserverBatch?>
  ) {
    // A block-only client never subscribes to activity or requests records.
    if mode == .blockOnly {
      remote.renewBlockingLease { ready, failures, socketsActive in
        var health = ObserverBatch(connections: [], evictedRecords: 0)
        health.dnsReady = ready
        health.socketsActive = socketsActive
        health.dnsRelayFailures = failures
        gate.finish(health)
      }
      return
    }
    let read = mode == .blockAndObserve ? remote.readDNSBlockingSnapshot : remote.readSnapshot
    read { data in
      // Each of the 2,000 records may now include 16 alias names of
      // up to 253 ASCII bytes in addition to the original metadata.
      guard let data, data.count <= 12_000_000,
        let batch = try? JSONDecoder().decode(ObserverBatch.self, from: data),
        batch.schemaVersion == 1, batch.connections.count <= 2000,
        batch.connections.allSatisfy({
          ["networkExtension", "dnsProxy"].contains($0.source)
            && (1...65535).contains($0.remotePort)
            && (canonicalIPAddress($0.remoteAddress) != nil
              || ($0.remoteAddress.isEmpty && $0.hostname.flatMap { try? Hostname($0) } != nil))
        })
      else {
        gate.finish(nil)
        return
      }
      gate.finish(batch)
    }
  }

  public func clearHistory(completion: @escaping (Bool) -> Void) {
    let gate = ReplyGate(completion)
    guard
      let remote = connection?.remoteObjectProxyWithErrorHandler({ _ in gate.finish(false) })
        as? ObservationXPC
    else {
      gate.finish(false)
      return
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + 4) { gate.finish(false) }
    remote.clearHistory { gate.finish($0) }
  }

  public func close() {
    sentRules = []
    connection?.invalidate()
    connection = nil
  }

  private final class ReplyGate<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var callback: ((Value) -> Void)?
    init(_ callback: @escaping (Value) -> Void) { self.callback = callback }
    func finish(_ value: Value) {
      lock.lock()
      let callback = self.callback
      self.callback = nil
      lock.unlock()
      callback?(value)
    }
  }
}
