import Foundation

/// The main actor owns the timer and session transitions. The worker queue
/// owns ObserverClient and pendingPoll. All other mutable state, including
/// the archive and policy, is confined to stateQueue after initialization.
public final class ConnectionMonitor: @unchecked Sendable {
  private let stateQueue = DispatchQueue(label: "privacy-firewall.observation-state")
  private let worker = DispatchQueue(label: "privacy-firewall.observation-sampling", qos: .utility)
  private let observer = ObserverClient()
  private var pendingPoll: UUID?  // worker queue only
  private let archiveURL: URL?
  private var archive: FlaggedActivityStore?
  private var archiveWarning: String?
  private var nextArchivePrune: Double = 0
  private var ipWindow = IPSampleWindow()
  private let preferences: UserDefaults
  @MainActor private var timer: DispatchSourceTimer?
  private var history: ObservationHistory
  private var archiveLimits: FlaggedActivityStore.Limits
  private static let recentMinutesRange = 30...1440
  private static let limitsKey = "privacyFirewall.activityRecordLimits.v1"
  private var rules: [FlagRule]
  private var policy = DomainPolicy()
  private var registry = BrokerRegistry()
  private var lists: ListStore?
  private var traffic = TrafficHistory()
  private var socketsActive = false
  private let appBlocksKey = "privacyFirewall.appBlocks.v1"
  private var appBlocks = AppBlocks()
  private var appBlocksWarning: String?
  private var pendingAppBlocks = false
  private var listStatus = ""
  private var needsRuleReview = false
  public var hasVerifiedLists: Bool { stateQueue.sync { lists != nil && !needsRuleReview } }
  var sessionListVersion: Int? { stateQueue.sync { policy.index?.version } }
  private let settingsKey = "privacyFirewall.listSettings.v1"
  private let registryKey = "privacyFirewall.brokerSites.v1"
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
    if let directory = archiveURL?.deletingLastPathComponent(),
      let resources = Bundle.main.resourceURL
    {
      lists = try? ListStore(
        resources: resources.appendingPathComponent("Blocklists"),
        directory: directory.appendingPathComponent("Blocklists"))
    }
    if let data = preferences.data(forKey: appBlocksKey) {
      if let loaded = try? AppBlocks(data: data) {
        appBlocks = loaded
      } else {
        appBlocksWarning =
          "Saved app blocks could not be read. App-specific blocking is unavailable."
      }
    }
    var settings = ListSettings()
    if preferences.object(forKey: settingsKey) != nil {
      do {
        guard let data = preferences.data(forKey: settingsKey), data.count <= 512_000 else {
          throw ListError.invalidSettings
        }
        settings = try JSONDecoder().decode(ListSettings.self, from: data).validated()
      } catch {
        needsRuleReview = true
        settings.custom = true
        settings.pro = false
        settings.analytics = false
        settings.adguard = false
      }
    }
    policy = DomainPolicy(index: lists?.current, settings: settings)
    if let names = preferences.dictionary(forKey: registryKey) as? [String: String],
      names.count <= 10000
    {
      registry = BrokerRegistry(names: names)
    }
    history.configure(policy: policy, registry: registry, rules: rules)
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

  public func setAppBlock(app: String, destination: String, enabled: Bool) throws {
    let rule = try AppBlock(app: app, destination: destination)
    try stateQueue.sync {
      guard appBlocksWarning == nil else { throw ListError.invalidSettings }
      var updated = appBlocks.rules.filter { $0 != rule }
      if enabled {
        guard policy.decision(rule.destination) != .allow else { throw ListError.invalidSettings }
        updated.append(rule)
      }
      let validated = try AppBlocks(updated)
      preferences.set(try JSONEncoder().encode(updated), forKey: appBlocksKey)
      appBlocks = validated
      pendingAppBlocks = running && mode == "networkExtension"
    }
  }

  public func saveLists(_ data: Data, brokers: BrokerRegistry?) throws {
    let settings = try JSONDecoder().decode(ListSettings.self, from: data).validated()
    try stateQueue.sync {
      guard !running else { throw ListError.invalidSettings }
      preferences.set(try JSONEncoder().encode(settings), forKey: settingsKey)
      if let brokers {
        registry = brokers
        preferences.set(brokers.names, forKey: registryKey)
      }
      needsRuleReview = false
      listStatus = ""
      policy = DomainPolicy(index: lists?.current, settings: settings)
      history.configure(policy: policy, registry: registry, rules: rules)
    }
  }

  public func installLists(_ data: Data) throws {
    guard let key = stateQueue.sync(execute: { lists?.key }) else { throw ListError.invalidList }
    let next = try DomainIndex(signed: data, key: key)
    try stateQueue.sync {
      let changed = try lists?.installVerified(next) == true
      listStatus = changed ? "Verified update installed." : "No newer signed update."
      if running && changed { listStatus += " Applies after stopping." }
      if !running { refreshIndex() }
    }
  }

  public func setListStatus(_ message: String) {
    stateQueue.sync { listStatus = message }
  }

  func rollBackLists(failedVersion: Int) {
    stateQueue.sync {
      guard !running, let store = lists, store.current.version == failedVersion,
        store.current.version > store.bundled.version
      else { return }
      do {
        try lists?.rollBack()
        refreshIndex()
        listStatus = "Previous lists restored after a DNS health failure."
      } catch { listStatus = "List rollback failed. Keep protection stopped." }
    }
  }

  private func refreshIndex() {
    guard policy.index?.version != lists?.current.version else { return }
    policy = DomainPolicy(index: lists?.current, settings: policy.settings)
    history.configure(policy: policy, registry: registry, rules: rules)
  }

  @MainActor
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
    let sessionPolicy = stateQueue.sync { policy }
    let timer = DispatchSource.makeTimerSource(queue: worker)
    timer.schedule(deadline: .now(), repeating: .seconds(3))
    timer.setEventHandler { [weak self] in
      self?.sample(mode: requestedMode, session: session, policy: sessionPolicy, token: token)
    }
    self.timer = timer
    timer.resume()
  }

  public var activeMode: String? { stateQueue.sync { running ? mode : nil } }
  public var dnsResponding: Bool { stateQueue.sync { dnsReady && lastError == nil } }

  @MainActor
  public func stop() {
    timer?.cancel()
    timer = nil
    stateQueue.sync {
      dnsReady = false
      socketsActive = false
      pendingAppBlocks = false
      traffic.endSession()
      ipWindow = IPSampleWindow()
      running = false
      refreshIndex()
      generation = UUID()
    }
    worker.async { self.observer.close() }
  }

  private func clearLocalHistory() -> Bool {
    stateQueue.sync {
      history = ObservationHistory(capacity: history.capacity, retention: history.retention)
      history.configure(policy: policy, registry: registry, rules: rules)
      traffic = TrafficHistory()
      ipWindow = IPSampleWindow()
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
        "lists": [
          "version": policy.index?.version ?? 0,
          "proCount": policy.index?.proCount ?? 0,
          "adguardCount": policy.index?.adGuardCount ?? 0,
          "brokerCount": registry.names.count,
          "needsReview": needsRuleReview,
          "status": needsRuleReview
            ? "Saved rules were unreadable. Open Manage and save your rules before starting."
            : listStatus,
          "settings": try JSONSerialization.jsonObject(with: JSONEncoder().encode(policy.settings)),
        ] as [String: Any],
        "traffic": traffic.snapshot(now: now, retention: history.retention),
        "appBlocks": appBlocks.rules.map { ["app": $0.app, "destination": $0.destination] },
        "appBlocksPending": pendingAppBlocks,
        "socketsActive": socketsActive,
        "archiveAvailable": archiveURL != nil,
        "archiveCapacity": archiveLimits.capacity,
        "archiveDays": archiveLimits.days,
        "archiveMiB": archiveLimits.mebibytes,
        "dnsReady": dnsReady,
        "schemaVersion": 1, "running": running, "mode": mode,
        "lastError": (lastError ?? appBlocksWarning ?? ruleWarning ?? archiveWarning) as Any?
          ?? NSNull(),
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
      _ = traffic.snapshot(now: now, retention: Double(recentMinutes) * 60)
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

  private func sample(
    mode: String, session: DNSProxySession.Mode, policy: DomainPolicy, token: UUID
  ) {
    guard stateQueue.sync(execute: { running && generation == token }) else { return }
    if mode == "networkExtension" {
      guard pendingPoll != token else { return }
      pendingPoll = token
      let blocks = stateQueue.sync { appBlocks.rules }
      observer.fetch(mode: session, policy: policy, appBlocks: blocks) { [weak self] batch in
        guard let self else { return }
        self.worker.async {
          guard self.pendingPoll == token else { return }
          self.pendingPoll = nil
          if batch == nil { self.observer.close() }
          self.accept(
            batch?.connections, recording: session != .blockOnly,
            evictions: batch?.evictedRecords ?? 0, token: token,
            confirmedBlocks: batch == nil ? nil : blocks,
            socketsActive: batch?.socketsActive == true,
            dnsReady: batch?.dnsReady == true, relayFailures: batch?.dnsRelayFailures ?? 0)
        }
      }
    } else {
      do {
        let rows = try NettopSampler.sample()
        accept(rows, evictions: 0, token: token)
      } catch {
        accept(nil, evictions: 0, token: token)
      }
    }
  }

  private func accept(
    _ connections: [ObservedConnection]?, recording: Bool = true, evictions: Int, token: UUID,
    confirmedBlocks: [AppBlock]? = nil, socketsActive: Bool = false,
    dnsReady: Bool = false,
    relayFailures: Int = 0
  ) {
    stateQueue.async { [weak self] in
      guard let self, self.running, self.generation == token else { return }
      self.relayFailures = relayFailures
      self.dnsReady = dnsReady
      self.socketsActive = socketsActive
      if confirmedBlocks == self.appBlocks.rules { self.pendingAppBlocks = false }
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
      let fresh = connections.filter { $0.lastSeen >= self.earliestRetained }
      if !connections.isEmpty && fresh.isEmpty { return }
      let retained = self.mode == "nettopSnapshot" ? self.ipWindow.measure(fresh) : fresh
      self.traffic.ingest(retained, now: now)
      let updated = self.history.ingest(retained, rules: self.rules, now: now)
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
