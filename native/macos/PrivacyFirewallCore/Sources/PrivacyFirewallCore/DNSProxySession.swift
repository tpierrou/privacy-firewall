import Foundation
import NetworkExtension

@MainActor
protocol DNSPreferences {
  func enable() async throws
  func disableIfOwned(markPending: () -> Void) async throws
}

@MainActor
private struct SystemDNSPreferences: DNSPreferences {
  private let manager = NEDNSProxyManager.shared()

  func enable() async throws {
    try await manager.loadFromPreferences()
    if let id = manager.providerProtocol?.providerBundleIdentifier,
      id != ObserverConfiguration.bundleIdentifier
    {
      throw NSError(
        domain: "PrivacyFirewall.DNS", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "A different DNS proxy is configured."])
    }
    let config = NEDNSProxyProviderProtocol()
    config.providerBundleIdentifier = ObserverConfiguration.bundleIdentifier
    manager.localizedDescription = "Privacy Firewall DNS"
    manager.providerProtocol = config
    manager.isEnabled = true
    try await manager.saveToPreferences()
  }

  func disableIfOwned(markPending: () -> Void) async throws {
    try await manager.loadFromPreferences()
    guard manager.isEnabled,
      manager.providerProtocol?.providerBundleIdentifier == ObserverConfiguration.bundleIdentifier
    else { return }
    markPending()
    manager.isEnabled = false
    try await manager.saveToPreferences()
    try await manager.loadFromPreferences()
    if manager.isEnabled,
      manager.providerProtocol?.providerBundleIdentifier == ObserverConfiguration.bundleIdentifier
    {
      throw NSError(
        domain: "PrivacyFirewall.DNS", code: 2,
        userInfo: [NSLocalizedDescriptionKey: "The DNS proxy is still enabled."])
    }
  }
}

/// Owns the system DNS configuration for observation and optional blocking.
@MainActor
public final class DNSProxySession {
  public private(set) var status = "DNS is off."
  public private(set) var busy = false
  public enum Mode {
    case observeOnly, blockOnly, blockAndObserve

    var status: String {
      self == .observeOnly ? "Observing DNS queries locally." : "DNS blocking is on."
    }
  }

  private enum SessionError: Error { case alreadyRunning }
  public private(set) var activeMode: Mode?
  public var blockingEnabled: Bool { activeMode == .blockOnly || activeMode == .blockAndObserve }

  public private(set) var needsCleanup = false {
    didSet { cleanupDefaults?.set(needsCleanup, forKey: Self.cleanupKey) }
  }
  private static let cleanupKey = "privacyFirewall.dnsCleanupPending"
  private let cleanupDefaults: UserDefaults?
  private let preferences: DNSPreferences
  private let probe: () async -> Bool
  private let providerHealth: () -> (ready: Bool, failures: Int)
  private var lastFailureCount = 0
  private var unhealthyChecks = 0
  private let monitor: ConnectionMonitor
  private var healthCheck: Task<Void, Never>?
  private var generation = UUID()
  private var waitingForApproval = false

  public convenience init(monitor: ConnectionMonitor) {
    self.init(
      monitor: monitor, preferences: SystemDNSPreferences(), probe: DNSCheck.resolvesExample,
      providerHealth: { (monitor.dnsResponding, monitor.dnsRelayFailures) },
      cleanupDefaults: .standard)
  }

  init(
    monitor: ConnectionMonitor, preferences: DNSPreferences,
    probe: @escaping () async -> Bool, providerHealth: @escaping () -> (Bool, Int),
    cleanupDefaults: UserDefaults? = nil
  ) {
    self.cleanupDefaults = cleanupDefaults
    needsCleanup = cleanupDefaults?.bool(forKey: Self.cleanupKey) ?? false
    self.monitor = monitor
    self.preferences = preferences
    self.probe = probe
    self.providerHealth = providerHealth
  }

  public func recover() async {
    guard !busy, activeMode == nil else { return }
    busy = true
    defer { busy = false }
    await disableIfOurs()
  }

  public func start(using installation: ObserverInstallation, mode: Mode) throws {
    guard !busy, activeMode == nil, !needsCleanup, monitor.activeMode == nil else {
      throw SessionError.alreadyRunning
    }
    busy = true
    waitingForApproval = true
    status = "Waiting for macOS extension approval."
    let token = UUID()
    generation = token
    do {
      try installation.activate { [weak self] approved in
        Task { @MainActor in
          guard let self, self.generation == token else { return }
          self.waitingForApproval = false
          guard approved else {
            self.busy = false
            self.status = installation.status
            return
          }
          await self.enable(mode: mode)
        }
      }
    } catch {
      waitingForApproval = false
      busy = false
      status = failure("Could not request approval", error)
      throw error
    }
  }

  func enable(mode: Mode) async {
    let token = generation
    busy = true
    defer { busy = false }
    do {
      status = "Checking the current DNS resolver."
      let healthy = await probe()
      guard generation == token else { return }
      guard healthy else {
        status = "The baseline lookup for example.com failed. Check your current DNS settings."
        return
      }
      needsCleanup = true
      try await preferences.enable()
      guard generation == token else { return }
      try monitor.start(mode: "networkExtension", session: mode)
      activeMode = mode
      status = mode.status
      lastFailureCount = 0
      unhealthyChecks = 0
      healthCheck = Task { [weak self] in
        var startup = true
        while !Task.isCancelled {
          let seconds: UInt64 = startup || self?.unhealthyChecks != 0 ? 12 : 30
          do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
          guard let self, self.generation == token else { return }
          await self.checkHealth(startup: startup)
          startup = false
          if self.generation != token { return }
        }
      }
    } catch {
      let message = failure("DNS setup failed", error)
      if needsCleanup { await disableIfOurs() }
      if !needsCleanup { status = message }
    }
  }

  func checkHealth(startup: Bool) async {
    let token = generation
    let resolves = await probe()
    guard generation == token, !Task.isCancelled else { return }
    let provider = providerHealth()
    let forwardingErrors = provider.failures > lastFailureCount
    lastFailureCount = provider.failures
    if resolves && provider.ready && !forwardingErrors {
      if unhealthyChecks > 0, let activeMode {
        status = activeMode.status
      }
      unhealthyChecks = 0
      return
    }
    unhealthyChecks += 1
    status = "DNS forwarding needs attention. Checking again."
    if startup || unhealthyChecks >= 2 {
      healthCheck = nil
      // Restore DNS first. Stop may promote a pending update, so only
      // roll back the version that was actually enforcing this session.
      let failedVersion = blockingEnabled ? monitor.sessionListVersion : nil
      await stop()
      if let failedVersion { monitor.rollBackLists(failedVersion: failedVersion) }
      if !needsCleanup { status = "DNS switched off after its health check failed." }
    }
  }

  public func stop() async {
    generation = UUID()
    if waitingForApproval {
      waitingForApproval = false
      busy = false
    }
    while busy { try? await Task.sleep(nanoseconds: 50_000_000) }
    busy = true
    defer { busy = false }
    healthCheck?.cancel()
    healthCheck = nil
    if activeMode != nil { monitor.stop() }
    activeMode = nil
    await disableIfOurs()
  }

  private func disableIfOurs() async {
    do {
      try await preferences.disableIfOwned { needsCleanup = true }
      needsCleanup = false
      status = "DNS is off."
    } catch {
      status = failure("Check Privacy Firewall DNS in System Settings", error)
    }
  }

  private func failure(_ text: String, _ error: Error) -> String {
    let details = error as NSError
    return "\(text) (\(details.domain) \(details.code)). \(details.localizedDescription)"
  }
}

private enum DNSCheck {
  /// Ask the default resolver selected by dig. A fixed name makes the check
  /// independent of the user's activity. No alternate DNS server is supplied.
  static func resolvesExample() async -> Bool {
    await Task.detached(priority: .utility) {
      let process = Process()
      let pipe = Pipe()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/dig")
      process.arguments = ["+time=2", "+tries=1", "+short", "example.com.", "A"]
      process.standardOutput = pipe
      process.standardError = FileHandle.nullDevice
      do { try process.run() } catch { return false }
      let output = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      guard process.terminationStatus == 0, let text = String(data: output, encoding: .utf8) else {
        return false
      }
      return text.split(whereSeparator: \.isNewline).contains {
        canonicalIPAddress(String($0)) != nil
      }
    }.value
  }
}
