import Foundation

public final class ConnectionMonitor {
  private let stateQueue = DispatchQueue(label: "privacy-firewall.observation-state")
  private let worker = DispatchQueue(label: "privacy-firewall.observation-sampling", qos: .utility)
  private let observer = ObserverClient()
  private var pendingPoll: UUID?  // worker queue only
  private let preferences: UserDefaults
  private var timer: DispatchSourceTimer?
  private var history = ObservationHistory()
  private var rules: [FlagRule]
  private var dnsDeadline: Date?
  private var relayFailures = 0
  public var dnsRelayFailures: Int { stateQueue.sync { relayFailures } }
  private var dnsReady = false
  private var running = false
  private var generation = UUID()
  private var mode = "nettopSnapshot"
  private var lastError: String?
  private var ruleWarning: String?
  private var lastSampleAt: Double?
  private var observerEvictions = 0
  private var earliestRetained = Date().timeIntervalSince1970
  private let preferencesKey = "privacyFirewall.userFlagRules.v1"

  public init(preferences: UserDefaults = .standard) throws {
    self.preferences = preferences
    rules = try StarterFlagCatalog.rules()
    if let stored = preferences.data(forKey: preferencesKey) {
      do {
        guard stored.count <= 1_000_000 else { throw FlagRule.FlagError.invalidRule }
        let decoded = try JSONDecoder().decode([FlagRule].self, from: stored)
        guard decoded.count <= 1000, Set(decoded.map(\.id)).count == decoded.count,
          decoded.allSatisfy({ $0.origin == "user" })
        else { throw FlagRule.FlagError.invalidRule }
        rules += try decoded.map { try $0.validated() }
      } catch {
        ruleWarning =
          "Saved user flags could not be validated. They were not overwritten; repair the saved configuration before editing flags."
      }
    }
  }

  public func start(mode requestedMode: String) throws {
    guard ["nettopSnapshot", "networkExtension"].contains(requestedMode) else {
      throw MonitorError.invalidMode
    }
    stop()
    let token = UUID()
    stateQueue.sync {
      mode = requestedMode
      generation = token
      running = true
      lastError = nil
      lastSampleAt = nil
    }
    let timer = DispatchSource.makeTimerSource(queue: worker)
    timer.schedule(deadline: .now(), repeating: .seconds(3))
    timer.setEventHandler { [weak self] in self?.sample(mode: requestedMode, token: token) }
    self.timer = timer
    timer.resume()
  }

  public var activeMode: String? { stateQueue.sync { running ? mode : nil } }
  public var dnsResponding: Bool { stateQueue.sync { dnsReady && lastError == nil } }

  public func setDNSTrial(until deadline: Date?) {
    stateQueue.sync {
      dnsDeadline = deadline
    }
  }

  public func stop() {
    timer?.cancel()
    timer = nil
    stateQueue.sync {
      dnsReady = false
      running = false
      generation = UUID()
    }
    worker.async { [observer] in observer.close() }
  }

  private func clearLocalHistory() {
    stateQueue.sync {
      history = ObservationHistory()
      observerEvictions = 0
      earliestRetained = Date().timeIntervalSince1970
    }
  }

  public func clear(completion: @escaping (Bool) -> Void) {
    clearLocalHistory()
    guard activeMode == "networkExtension" else {
      completion(true)
      return
    }
    worker.async {
      self.observer.clearHistory { cleared in
        self.clearLocalHistory()
        DispatchQueue.main.async { completion(cleared) }
      }
    }
  }

  @discardableResult public func addFlag(
    pattern: String, name: String, category: String = "User-defined"
  ) throws -> String {
    guard ["Analytics", "Advertising", "Data broker", "User-defined"].contains(category) else {
      throw FlagRule.FlagError.invalidRule
    }
    let rule = try FlagRule(pattern: pattern, name: name, category: category)
    try stateQueue.sync {
      guard rules.filter({ $0.origin == "user" }).count < 1000 else {
        throw MonitorError.tooManyRules
      }
      let replacement = rules + [rule]
      try persist(replacement)
      rules = replacement
      history.reclassify(rules: rules)
    }
    return rule.id
  }

  public func removeFlag(id: String) throws {
    try stateQueue.sync {
      let replacement = rules.filter { !($0.origin == "user" && $0.id == id) }
      try persist(replacement)
      rules = replacement
      history.reclassify(rules: rules)
    }
  }

  /// Snapshot only; reading it never enables collection or performs a lookup.
  public func snapshot() throws -> [String: Any] {
    try stateQueue.sync {
      history.prune(now: Date().timeIntervalSince1970)
      let connections = history.values.reversed()
      let data = try JSONEncoder().encode(Array(connections))
      let catalogData = try JSONEncoder().encode(rules)
      return [
        "dnsReady": dnsReady,
        "schemaVersion": 1, "running": running, "mode": mode,
        "lastError": (lastError ?? ruleWarning) as Any? ?? NSNull(),
        "lastSampleAt": lastSampleAt as Any? ?? NSNull(),
        "connections": try JSONSerialization.jsonObject(with: data),
        "rules": try JSONSerialization.jsonObject(with: catalogData),
        "catalogVersion": StarterFlagCatalog.version,
        "evictedRecords": history.evictedRecords,
        "observerEvictions": observerEvictions,
        "retentionSeconds": history.retention,
        "capacity": history.capacity,
      ]
    }
  }

  private func persist(_ replacement: [FlagRule]) throws {
    guard ruleWarning == nil else { throw MonitorError.invalidSavedRules }
    let data = try JSONEncoder().encode(replacement.filter { $0.origin == "user" })
    guard data.count <= 1_000_000 else { throw MonitorError.tooManyRules }
    preferences.set(data, forKey: preferencesKey)
  }

  private func sample(mode: String, token: UUID) {
    guard stateQueue.sync(execute: { running && generation == token }) else { return }
    if mode == "networkExtension" {
      guard pendingPoll != token else { return }
      pendingPoll = token
      let trial = stateQueue.sync { dnsDeadline.map { $0 > Date() } ?? false }
      observer.fetch(dnsTrial: trial) { [weak self] batch in
        guard let self else { return }
        self.worker.async {
          guard self.pendingPoll == token else { return }
          self.pendingPoll = nil
          if batch == nil { self.observer.close() }
          self.accept(
            batch?.connections, evictions: batch?.evictedRecords ?? 0, token: token,
            dnsReady: batch?.dnsReady == true, relayFailures: batch?.dnsRelayFailures ?? 0)
        }
      }
    } else {
      do { accept(try NettopSampler.sample(), evictions: 0, token: token) } catch {
        accept(nil, evictions: 0, token: token)
      }
    }
  }

  private func accept(
    _ connections: [ObservedConnection]?, evictions: Int, token: UUID, dnsReady: Bool = false,
    relayFailures: Int = 0
  ) {
    stateQueue.async { [weak self] in
      guard let self, self.running, self.generation == token else { return }
      self.relayFailures = relayFailures
      self.dnsReady = dnsReady
      guard let connections else {
        self.lastError =
          self.mode == "networkExtension"
          ? "No authenticated observer response. Check signed installation, macOS approval, and configuration."
          : "Apple nettop could not provide a valid snapshot. Collection is incomplete; no zero-activity claim is made."
        return
      }
      let now = Date().timeIntervalSince1970
      self.lastSampleAt = now
      self.lastError = nil
      self.observerEvictions = evictions
      self.history.ingest(
        connections.filter { $0.lastSeen >= self.earliestRetained }, rules: self.rules, now: now)
    }
  }

  public enum MonitorError: Error { case invalidMode, tooManyRules, invalidSavedRules }
}
