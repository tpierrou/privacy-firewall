import Foundation

public final class ConnectionMonitor {
  private let stateQueue = DispatchQueue(label: "privacy-firewall.observation-state")
  private let worker = DispatchQueue(label: "privacy-firewall.observation-sampling", qos: .utility)
  private let observer = ObserverClient()
  private var pendingPoll: UUID?  // worker queue only
  private let archiveURL: URL?
  private var archive: FlaggedActivityStore?
  private var archiveWarning: String?
  private var nextArchivePrune: Double = 0
  private let samplerSession = UUID()
  private let preferences: UserDefaults
  private var timer: DispatchSourceTimer?
  private var history: ObservationHistory
  private var archiveLimits: FlaggedActivityStore.Limits
  private static let recentMinutesRange = 30...1440
  private static let limitsKey = "privacyFirewall.activityRecordLimits.v1"
  private var rules: [FlagRule]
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

  public init(preferences: UserDefaults = .standard, archiveURL: URL? = nil) throws {
    self.archiveURL = archiveURL
    self.preferences = preferences
    let limits = preferences.dictionary(forKey: Self.limitsKey)
    let defaults = FlaggedActivityStore.Limits()
    func load(_ key: String, default fallback: Int, range: ClosedRange<Int>) -> Int {
      guard let value = limits?[key] as? Int, range.contains(value) else { return fallback }
      return value
    }
    history = ObservationHistory(
      capacity: load(
        "recent", default: ObservationHistory.defaultCapacity,
        range: 1...ObservationHistory.maximumCapacity),
      retention: Double(load("recentMinutes", default: 360, range: Self.recentMinutesRange)) * 60)
    archiveLimits = FlaggedActivityStore.Limits(
      capacity: load(
        "saved", default: defaults.capacity, range: 1...FlaggedActivityStore.Limits.maximumCapacity),
      days: load("savedDays", default: defaults.days, range: FlaggedActivityStore.Limits.daysRange),
      mebibytes: load(
        "savedMiB", default: defaults.mebibytes, range: FlaggedActivityStore.Limits.mebibytesRange))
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

  public func start(mode requestedMode: String, session: DNSProxySession.Mode = .observeOnly) throws
  {
    guard
      requestedMode == "networkExtension"
        || (requestedMode == "nettopSnapshot" && session == .observeOnly)
    else {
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
    timer.setEventHandler { [weak self] in
      self?.sample(mode: requestedMode, session: session, token: token)
    }
    self.timer = timer
    timer.resume()
  }

  public var activeMode: String? { stateQueue.sync { running ? mode : nil } }
  public var dnsResponding: Bool { stateQueue.sync { dnsReady && lastError == nil } }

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

  private func clearLocalHistory() -> Bool {
    stateQueue.sync {
      history = ObservationHistory(capacity: history.capacity, retention: history.retention)
      observerEvictions = 0
      earliestRetained = Date().timeIntervalSince1970
      do {
        try openArchive()?.clear()
        archiveWarning = nil
        return true
      } catch {
        archiveWarning = "Saved activity could not be cleared."
        return false
      }
    }
  }

  public func clear(completion: @escaping (Bool) -> Void) {
    guard activeMode == "networkExtension" else {
      completion(clearLocalHistory())
      return
    }
    worker.async {
      self.observer.clearHistory { cleared in
        let diskCleared = self.clearLocalHistory()
        DispatchQueue.main.async { completion(cleared && diskCleared) }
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
      let now = Date().timeIntervalSince1970
      history.prune(now: now)
      if now >= nextArchivePrune {
        nextArchivePrune = now + 60
        do { try openArchive()?.prune(now: now, retention: archiveLimits.retention) } catch {
          archiveWarning = "Could not maintain saved flagged activity."
        }
      }
      let connections = history.values.reversed()
      let data = try JSONEncoder().encode(Array(connections))
      let catalogData = try JSONEncoder().encode(rules)
      return [
        "archiveAvailable": archiveURL != nil,
        "archiveCapacity": archiveLimits.capacity,
        "archiveDays": archiveLimits.days,
        "archiveMiB": archiveLimits.mebibytes,
        "dnsReady": dnsReady,
        "schemaVersion": 1, "running": running, "mode": mode,
        "lastError": (lastError ?? ruleWarning ?? archiveWarning) as Any? ?? NSNull(),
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

  public func setActivityRecordLimits(
    recent: Int, saved: Int, recentMinutes: Int = 360, savedDays: Int = 30, savedMiB: Int = 32
  ) throws {
    guard (1...ObservationHistory.maximumCapacity).contains(recent),
      (1...FlaggedActivityStore.Limits.maximumCapacity).contains(saved),
      Self.recentMinutesRange.contains(recentMinutes),
      FlaggedActivityStore.Limits.daysRange.contains(savedDays),
      FlaggedActivityStore.Limits.mebibytesRange.contains(savedMiB)
    else { throw MonitorError.invalidActivityLimits }
    try stateQueue.sync {
      let now = Date().timeIntervalSince1970
      let updated = FlaggedActivityStore.Limits(
        capacity: saved, days: savedDays, mebibytes: savedMiB)
      if updated.capacity < archiveLimits.capacity || updated.days < archiveLimits.days
        || updated.mebibytes < archiveLimits.mebibytes
      {
        try openArchive()?.applyLimits(updated, now: now)
      }
      archiveLimits = updated
      history.applyLimits(capacity: recent, retention: Double(recentMinutes) * 60, now: now)
      preferences.set(
        [
          "recent": recent, "saved": saved, "recentMinutes": recentMinutes,
          "savedDays": savedDays, "savedMiB": savedMiB,
        ], forKey: Self.limitsKey)
    }
  }

  private func persist(_ replacement: [FlagRule]) throws {
    guard ruleWarning == nil else { throw MonitorError.invalidSavedRules }
    let data = try JSONEncoder().encode(replacement.filter { $0.origin == "user" })
    guard data.count <= 1_000_000 else { throw MonitorError.tooManyRules }
    preferences.set(data, forKey: preferencesKey)
  }

  private func sample(mode: String, session: DNSProxySession.Mode, token: UUID) {
    guard stateQueue.sync(execute: { running && generation == token }) else { return }
    if mode == "networkExtension" {
      guard pendingPoll != token else { return }
      pendingPoll = token
      observer.fetch(mode: session) { [weak self] batch in
        guard let self else { return }
        self.worker.async {
          guard self.pendingPoll == token else { return }
          self.pendingPoll = nil
          if batch == nil { self.observer.close() }
          self.accept(
            batch?.connections, recording: session != .blockOnly,
            evictions: batch?.evictedRecords ?? 0, token: token,
            dnsReady: batch?.dnsReady == true, relayFailures: batch?.dnsRelayFailures ?? 0)
        }
      }
    } else {
      do {
        let rows = try NettopSampler.sample().map { row in
          var row = row
          row.id = "\(samplerSession):\(row.id)"
          return row
        }
        accept(rows, evictions: 0, token: token)
      } catch {
        accept(nil, evictions: 0, token: token)
      }
    }
  }

  private func accept(
    _ connections: [ObservedConnection]?, recording: Bool = true, evictions: Int, token: UUID,
    dnsReady: Bool = false,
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
      self.lastError = nil
      // A successful lease renewal is not an activity sample.
      guard recording else { return }
      let now = Date().timeIntervalSince1970
      self.lastSampleAt = now
      self.observerEvictions = evictions
      let updated = self.history.ingest(
        connections.filter { $0.lastSeen >= self.earliestRetained }, rules: self.rules, now: now)
      self.archiveRecords(updated, now: now)
    }
  }

  private func openArchive() throws -> FlaggedActivityStore? {
    guard let archiveURL else { return nil }
    if archive == nil { archive = try FlaggedActivityStore(url: archiveURL) }
    return archive
  }

  private func archiveRecords(_ records: [ObservedConnection], now: Double) {
    guard !records.isEmpty else { return }
    do {
      try openArchive()?.save(records, now: now, limits: archiveLimits)
      archiveWarning = nil
    } catch { archiveWarning = "Flagged activity could not be saved." }
  }

  public func archivedActivity(completion: @escaping (Data?) -> Void) {
    stateQueue.async {
      let data: Data?
      do {
        let records =
          try self.openArchive()?.records(
            now: Date().timeIntervalSince1970, retention: self.archiveLimits.retention) ?? []
        data = try JSONEncoder().encode(records)
      } catch { data = nil }
      DispatchQueue.main.async { completion(data) }
    }
  }

  public enum MonitorError: Error {
    case invalidMode, tooManyRules, invalidSavedRules, invalidActivityLimits
  }
}
